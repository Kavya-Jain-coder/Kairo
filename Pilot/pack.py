"""Build a portable offline page with a policy allowing only the bundled CSS and JS."""
import argparse
import base64
import hashlib
import plistlib
import re
import subprocess
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

root = Path(__file__).resolve().parent


def policy(text):
    digest = hashlib.sha256(text.encode("utf-8")).digest()
    return "'sha256-" + base64.b64encode(digest).decode("ascii") + "'"


def target(revision):
    info = plistlib.loads((root.parent / "Info.plist").read_bytes())
    version, number = info["CFBundleShortVersionString"], info["CFBundleVersion"]
    if not re.fullmatch(r"[0-9]+(?:[.][0-9]+){1,2}", version) or not re.fullmatch(r"[0-9]+", number):
        raise ValueError("Invalid app version")
    if revision is None and (root.parent / ".git").exists():
        revision = subprocess.check_output(
            ["git", "rev-parse", "HEAD"], cwd=root.parent, text=True).strip()
        # Mark local edits as practice builds. Never pool them with the release kit.
        if subprocess.check_output(["git", "status", "--porcelain"], cwd=root.parent):
            revision = None
    if revision is not None and not re.fullmatch(r"[0-9a-f]{40}", revision):
        raise ValueError("Invalid source revision")
    return version + " · Build " + number, revision[:12] if revision else "development"


def build(revision=None):
    page = (root / "index.html").read_text(encoding="utf-8")
    label, source_id = target(revision)
    page = page.replace(">Local preview<", ">" + label + "<").replace(">development<", ">" + source_id + "<")
    for tag, source, marker in [
        ("style", "pilot.css", '<link rel="stylesheet" href="pilot.css">'),
        ("script", "pilot.js", '<script src="pilot.js"></script>'),
    ]:
        content = (root / source).read_text(encoding="utf-8")
        directive = tag + "-src 'self'"
        if page.count(marker) != 1 or directive not in page or "</" + tag in content.lower():
            raise ValueError("Unexpected template or asset for " + source)
        page = page.replace(directive, tag + "-src " + policy(content))
        page = page.replace(marker, f"<{tag}>{content}</{tag}>")
    out = root.parent / "build" / "pilot" / "Kairo-Pilot.html"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(page, encoding="utf-8")
    print(out)
    kit = out.with_name("Kairo-Volunteer.zip")
    with ZipFile(kit, "w", compression=ZIP_DEFLATED) as archive:
        for source in [out, root / "Start-Here.txt"]:
            archive.write(source, "Kairo-Volunteer/" + source.name)
    print(kit)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--revision", help="Full commit ID when building from a Git archive")
    build(parser.parse_args().revision)
