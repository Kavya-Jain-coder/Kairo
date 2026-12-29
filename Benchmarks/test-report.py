"""Exercise generated reports entirely from local files."""
import json
import os
import subprocess
from pathlib import Path
from playwright.sync_api import sync_playwright

base = Path(__file__).resolve().parents[1] / "build" / "bench"
results = json.loads((base / "text.json").read_text())
assert len(results["rows"]) == 300
assert len({r['id'] for r in results['rows']}) == 300
assert all(r["passed"] and r["actual"] == r["expected"] for r in results["rows"])
assert not any("transcript" in r or "text" in r for r in results["rows"])
# Construct a synthetic pair report in which the second input passes
# but the first one fails. Filtering must keep the whole pair visible.
run = subprocess.run([base / "kairo-bench", "pair-text", "mix"], cwd=base.parents[1],
                     input="Time kya hai\nTime kya hai\nOpen Maps\nNotes kholo\nq\n",
                     capture_output=True, text=True, check=True, timeout=30)
pair = next(base.parents[1] / line.removeprefix("Report saved in ")
            for line in run.stdout.splitlines() if line.startswith("Report saved in "))
field = json.loads((base / "field.json").read_text())
retest = subprocess.run([base / "kairo-bench", "practice", "phase18"], cwd=base.parents[1],
                        input="\n" * 9 + "हाँ जी कर दीजिए\nq\n", capture_output=True, text=True, check=True, timeout=30)
fixed = next(base.parents[1] / line.removeprefix("Report saved in ")
             for line in retest.stdout.splitlines() if line.startswith("Report saved in "))
with sync_playwright() as p:
    browser = p.chromium.launch(executable_path=os.environ.get("CHROMIUM_BIN"))
    for width in (380, 1200):
        page = browser.new_page(viewport={"width": width, "height": 800})
        errors = []
        page.on("pageerror", lambda e: errors.append(str(e)))
        page.set_content((base / "text.html").read_text())
        assert page.get_by_role("heading", level=1, name="Transcript checks").count() == 1
        summary = page.get_by_role("table", name="Results by language")
        details = page.get_by_role("table", name="Individual checks")
        assert summary.get_by_role("columnheader").count() == 7
        assert summary.get_by_role("rowheader").count() == 3
        assert details.get_by_role("columnheader").count() == 5
        assert details.get_by_role("rowheader").count() == 300
        assert page.locator("#details tr").count() == 301
        assert "300 / 300" in page.locator("#stats").text_content()
        assert page.evaluate('document.body.scrollWidth <= innerWidth')
        page.locator("#language").select_option("hi")
        assert page.locator("#details tr").count() == 101
        page.locator("#group").select_option("consent")
        assert page.locator("#details tr").count() == 17
        page.locator("#miss").check()
        assert "No matching rows" in page.locator("#details").text_content()
        assert details.get_by_role("columnheader").count() == 5
        assert details.get_by_role("rowheader").count() == 0
        page.set_content((base / "challenge.html").read_text())
        assert page.locator("#details tr.improved").count() == 44
        assert "Phase 7" in page.locator("#details thead").text_content()
        page.set_content((base / "field.html").read_text())
        assert page.get_by_role("table", name="Results by scenario").count() == 1
        assert page.locator("#summary .total").count() == 1
        assert page.locator("#details tbody tr").count() == 120
        assert "91 / 120" in page.locator("#stats").text_content()
        assert "0 / 24" in page.locator("#stats").text_content()
        assert page.evaluate("document.body.scrollWidth <= innerWidth")
        page.locator("#miss").check()
        assert page.locator("#details tbody th").count() == sum(not r["passed"] for r in field["rows"])
        page.locator("#language").select_option("hi")
        page.locator("#group").select_option("manual")
        assert "No matching rows" in page.locator("#details").text_content()
        page.locator("#miss").uncheck()
        assert page.locator("#details tbody th").count() == 3
        assert "120 / 120" in page.locator("#stats").text_content()
        page.set_content(fixed.read_text())
        assert "Phase 18" in page.title() and "fixed prompts" in page.locator("#note").text_content()
        assert "1 of 12 goals" in page.locator("#note").text_content()
        page.locator("#group").select_option("manual")
        assert "Screen only" in page.locator("#details").text_content()
        page.set_content(pair.read_text())
        assert page.locator("#details tbody th").count() == 2
        assert "No microphone" in page.locator("#note").text_content()
        assert "Second text only 1" in page.locator("#change").text_content()
        assert page.evaluate("document.body.scrollWidth <= innerWidth")
        page.locator("#miss").check()
        assert page.locator("#details tbody th").count() == 1
        assert "mix-202" in page.locator("#details tbody th").text_content()
        assert not errors, errors
        page.close()
    browser.close()
print("Passed report checks at both widths")
