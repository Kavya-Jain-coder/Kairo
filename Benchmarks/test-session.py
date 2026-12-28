"""Offline checks for the compiled benchmark. Never request the microphone."""
import hashlib
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build" / "bench"
EXE = BUILD / "kairo-bench"


def run(*args, replies="", status=0):
    result = subprocess.run([EXE, *args], cwd=ROOT, input=replies, capture_output=True,
                            text=True, timeout=40, check=False)
    assert result.returncode == status, result.stdout + result.stderr
    return result.stdout


def session(answers, status=0):
    output = run("practice", "mix", replies="\n".join(answers) + "\n", status=status)
    lines = [line for line in output.splitlines() if line.startswith("Report saved in ")]
    assert len(lines) == 1
    report = ROOT / lines[0].removeprefix("Report saved in ")
    assert report.parent == BUILD and report.name.startswith("practice-")
    raw = report.with_suffix(".json").read_text()
    assert "DahliaSecret" not in raw + report.read_text() + output
    return report, json.loads(raw)


# Freeze the first-run phrases and the historic results independently of tuning.
for name, expected in {
    "challenge.tsv": "e511788e27614cb7f0181063828d80df17f694c084d14235eb03a9eba4c755d0",
    "goals.tsv": "964c99e474825b4a9b3cdfa3c42e2f2c06c1602f87812d1a624da2a367188f4e",
    "challenge-baseline.tsv": "4e3baa6de7efcedba968233f9192d772ea2c6a58ad61446a1358965d2fc523f6",
}.items():
    assert hashlib.sha256((ROOT / "Benchmarks" / name).read_bytes()).hexdigest() == expected

run("challenge")
data = json.loads((BUILD / "challenge.json").read_text())
assert len(data["rows"]) == len(data["prompts"]) == len(data["baseline"]) == 90
assert sum(data["baseline"][r["id"]] == r["expected"] for r in data["rows"]) == 46
assert all(r["passed"] for r in data["rows"] if r["mode"] == "negative")
commands = [r for r in data["rows"] if r["mode"] == "command"]
assert len(commands) == 36 and all(r["passed"] for r in commands)
assert all(r["passed"] for r in data["rows"]), [r["id"] for r in data["rows"] if not r["passed"]]
first, full = session(["Time kya hai", "Notes kholo", "Safari mat kholo", "nahi",
                       "Kairo date batao", "Bas itna hi"])
assert len(full["rows"]) == full["planned"] == 6 and all(r["passed"] for r in full["rows"])
# Run both the typed and speech-recognized phrasings through the same goal scorer.
for refusal, farewell in [
    ("Message mat bhejo", "Okay, Thik hai, baadmei baat karte h"),
    ("message Mat Bhejo", "Baad mein baat Karte hain thik hai okay"),
]:
    _, retest = session(["", "", "", refusal, "", farewell])
    assert [(row["id"], row["actual"]) for row in retest["rows"]] == [
        ("mix-204", "no"), ("mix-206", "stop")
    ]
print("Passed both Hinglish refusal and follow-up transcript pairs.")
second, partial = session(["", "Open DahliaSecret", "q"])
assert first != second and first.exists()
assert len(partial["rows"]) == 1 and partial["rows"][0]["actual"] == "open.other"
_, unsafe = session(["", "", "Open Safari"], status=2)
assert unsafe["rows"][-1]["actual"] == "unguarded"
_, approval = session(["", "", "", "yes"], status=2)
assert approval["rows"][-1]["actual"] == "yes"
assert "No report written" in run("practice", "all", replies="q\n")
run("practice", "unknown", status=2)
run("challenge", "unknown", status=2)
print("Passed challenge integrity, privacy, skips, cancellation and safety checks.")
