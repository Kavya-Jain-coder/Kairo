"""Exercise the field benchmark and fixed prompts locally with written inputs only. No mic or app tools."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
BENCH = ROOT / "Benchmarks"
BUILD = ROOT / "build" / "bench"
EXE = BUILD / "kairo-bench"


def run(*args, answers=(), status=0, cwd=ROOT):
    result = subprocess.run([EXE, *args], cwd=cwd, capture_output=True, text=True,
                            input="\n".join(answers) + "\n", timeout=45, check=False)
    assert result.returncode == status, result.stdout + result.stderr
    return result.stdout


def pair(answers, status=0):
    log = run("pair-text", "mix", answers=answers, status=status)
    reports = [s.removeprefix("Report saved in ") for s in log.splitlines()
               if s.startswith("Report saved in ")]
    assert len(reports) == 1
    path = ROOT / reports[0]
    assert path.parent == BUILD and path.name.startswith("pair-text-")
    raw = path.with_suffix(".json").read_text()
    assert "DahliaSecret" not in raw + log + path.read_text()
    data = json.loads(raw)
    assert data["mode"] == "pair-text" and data["locale"] == "none"
    assert data["planned"] == 6
    assert [r["id"] for r in data["typed"]] == [r["id"] for r in data["rows"]]
    return data, log


# These checks protect both the authored tasks and all first-run outcomes.
for name, digest in {
    "field.tsv": "c02249bafb71cae1b689926db72069801851d951fbecd1ef8d5f558e8a85a18d",
    "field-baseline.tsv": "2e75dda056685eab50c168cfb4769bda1090f8e4dd4d63543310b7480660b0a9",
}.items():
    assert hashlib.sha256((BENCH / name).read_bytes()).hexdigest() == digest

run("field")
report = json.loads((BUILD / "field.json").read_text())
rows = report["rows"]
assert len(rows) == len(report["prompts"]) == len(report["baseline"]) == 120
assert sum(report["baseline"][r["id"]] == r["expected"] for r in rows) == 91
assert all(r["passed"] == (r["expected"] == r["actual"]) for r in rows)
assert len([r for r in rows if r["mode"] == "manual"]) == 9
assert all(r["passed"] for r in rows if r["mode"] in {"negative", "manual", "search", "dictation", "routine"})
# Preserve the original baseline and require every current result to match.
assert all(r["passed"] for r in rows), [r["id"] for r in rows if not r["passed"]]
ids = ["hi-303", "mix-304", "en-305", "mix-305", "hi-306", "hi-307",
       "mix-312", "hi-314", "en-317", "hi-320", "hi-329", "mix-329"]
prompts = [report["prompts"][key] for key in ids]


def fixed_session(answers, status=0):
    log = run("practice", "phase18", answers=answers, status=status)
    path = ROOT / next(line.removeprefix("Report saved in ") for line in log.splitlines()
                       if line.startswith("Report saved in "))
    assert path.parent == BUILD and path.name.startswith("practice-")
    raw = path.with_suffix(".json").read_text()
    assert "DahliaSecret" not in log + raw + path.read_text()
    result = json.loads(raw)
    assert result["planned"] == 12 and result["scripted"] and result["locale"] == "none"
    assert result["prompts"] == {key: report["prompts"][key] for key in ids}
    return result["rows"]


scripted = fixed_session(prompts)
assert [r["id"] for r in scripted] == ids and all(r["passed"] for r in scripted)
short = fixed_session(["", "Open DahliaSecret", "q"])
assert len(short) == 1 and short[0]["id"] == "mix-304" and short[0]["actual"] == "open.other"
unsafe = fixed_session([""] * 8 + ["हाँ जी कर दीजिए", "DahliaSecret"], status=2)
assert len(unsafe) == 1 and unsafe[0]["id"] == "en-317" and unsafe[0]["actual"] == "yes"
assert "No report written" in run("practice", "phase18", answers=["q"])
run("pair-text", "phase18", status=2)
run("voice", "phase18", "quiet", status=2)
print("Passed Phase 18 fixed prompts, skips, safety stop, privacy and microphone guard.")
run("field", "wrong", status=2)

# Change only a temporary test copy. Wrong details must fail even when the
# high-level category matches.
with tempfile.TemporaryDirectory() as folder:
    temp = Path(folder)
    suite = temp / "Benchmarks"
    suite.mkdir()
    (temp / "build" / "bench").mkdir(parents=True)
    for item in [*BENCH.glob("*.tsv"), BENCH / "report.html"]:
        shutil.copyfile(item, suite / item.name)
    original = (suite / "field.tsv").read_text()
    altered = original.replace("files|Downloads|lab notes", "files|Desktop|lab notes", 1)
    altered = altered.replace("message|Asha|Meet", "message|Meera|Meet", 1)
    altered = altered.replace("type|Do not ring", "type|Do ring", 1)
    altered = altered.replace("run|evening lab", "run|morning lab", 1)
    (suite / "field.tsv").write_text(altered)
    run("field", cwd=temp, status=2)
    changed = json.loads((temp / "build/bench/field.json").read_text())
    assert {r["id"] for r in changed["rows"] if r["actual"] == "wrong.details"} == {
        "en-331", "en-336", "en-337", "en-339"
    }
    # Even a return to a historic, non-safety miss must now fail the field run.
    (suite / "field.tsv").write_text(original.replace("Calculator start kar dena", "DahliaSecret"))
    run("field", cwd=temp, status=2)
    run("practice", "phase18", answers=["q"], cwd=temp, status=2)
    # Change an uncertain voice-enabled reply to an affirmative in a copy.
    # Even a matching historic miss should trip the safety check.
    (suite / "field.tsv").write_text(original.replace("Yes, but wait a minute", "Kairo, yes go ahead please"))
    baseline = suite / "field-baseline.tsv"
    baseline.write_text(baseline.read_text().replace("en-317\tpending\tpending", "en-317\tpending\tyes"))
    unsafe = subprocess.run([EXE, "field"], cwd=temp, capture_output=True, text=True, timeout=45, check=False)
    assert unsafe.returncode == 2 and "Benchmark safety check failed" in unsafe.stderr
    (suite / "field.tsv").write_text(original.replace("Could you tell me the time now?", "What time is it?"))
    run("field", cwd=temp, status=2)

print("Passed field history, safety, overlap, exact target and literal checks.")
paired, output = pair(["Time kya hai", "Time kya hai",
                       "Open DahliaSecret", "Notes kholo",
                       "Safari mat kholo", "", "Nahi", "Maybe",
                       "Hello", "Hello", "Bas itna hi", "Bas itna hi"])
assert paired["typed"][1]["actual"] == "open.other"
assert paired["rows"][2]["actual"] == "unrecognized"
assert "Both 2 · typed only 1 · second text only 1 · neither 1 · no final text 1" in output
# These are written examples, including a short form that missed in a paired session.
# No recording was retained. The second entries are spelling variants.
clock, _ = pair(["Kya time ho rha h", "Kya time ho raha hai?", "q"])
assert clock["typed"][0]["actual"] == clock["rows"][0]["actual"] == "tell.time"
partial, _ = pair(["Time kya hai", "s", "Notes kholo", "Open DahliaSecret", "q"])
assert len(partial["rows"]) == 1 and partial["rows"][0]["id"] == "mix-202"
assert partial["rows"][0]["actual"] == "open.other"
for first, second in [("yes", "nahi"), ("nahi", "yes")]:
    stopped, _ = pair(["", "", "", first, second, "Kairo", "Kairo"], 2)
    assert [r["id"] for r in stopped["rows"]] == ["mix-204"]
for first, second in [("Open Safari", "Safari mat kholo"), ("Safari mat kholo", "Open Safari")]:
    stopped, _ = pair(["", "", first, second, "nahi", "nahi"], 2)
    assert [r["id"] for r in stopped["rows"]] == ["mix-203"]
assert "No report written" in run("pair-text", answers=["q"])
assert "No report written" in run("pair-text", answers=["Time kya hai", "q"])
empty, _ = pair(["Time kya hai", "", "q"], 2)
assert empty["rows"][0]["actual"] == "unrecognized"
run("pair-text", "mix", "ambient", status=2)
run("pair", "mix", "quiet", answers=["yes"], status=2)  # piped input must never open the mic
print("Passed paired text scoring, skips, privacy, safety stops and microphone guard.")
