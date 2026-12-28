"""Build a portable offline page with a policy allowing only the bundled CSS and JS."""
import base64
import hashlib
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

root = Path(__file__).resolve().parent


def policy(text):
    digest = hashlib.sha256(text.encode("utf-8")).digest()
    return "'sha256-" + base64.b64encode(digest).decode("ascii") + "'"


def build():
    page = (root / "index.html").read_text(encoding="utf-8")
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
    build()
