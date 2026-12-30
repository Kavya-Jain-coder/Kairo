"""Exercise the portable pilot as a tester and host, with synthetic in-memory data."""
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from playwright.sync_api import expect, sync_playwright

page_file = Path(__file__).resolve().parents[1] / "build/pilot/Kairo-Pilot.html"


def click(page, name):
    page.get_by_role("button", name=name, exact=True).click()


def choose(page, name, value):
    page.locator(f'input[name="{name}"][value="{value}"]').check()


def begin(page, code, setup, room="quiet"):
    expect(page.get_by_role("button", name="Begin session →")).to_be_disabled()
    page.get_by_role("combobox").select_option(code)
    page.get_by_role("checkbox").check()
    click(page, "Begin session →")
    setup_page(page, setup, room)


def setup_page(page, setup, room):
    choose(page, "setup", setup)
    if setup != "blocked":
        expect(page.get_by_role("button", name="Continue →")).to_be_disabled()
        choose(page, "room", room)
        expect(page.get_by_role("button", name="Continue →")).to_be_disabled()
        page.get_by_role("checkbox", name="I checked Settings").check()
    click(page, "Continue →")


def save(page, folder, expected):
    choose(page, "friction", "voice")
    choose(page, "prompts", "clear")
    choose(page, "again", "maybe")
    with page.expect_download() as download:
        click(page, "Save report ↓")
    file = download.value
    assert file.suggested_filename == "Kairo-" + expected + ".json"
    path = folder / file.suggested_filename
    file.save_as(path)
    record = json.loads(path.read_text())
    assert record["code"] == expected and len(record) == 22
    assert record["schema"] == "kairo-pilot-3" and record["build"] == "2.5 · Build 20"
    assert record["revision"] == page.locator("#target-source").text_content()
    assert json.loads(page.locator("pre").text_content()) == record
    return record


def local_file(value):
    return {"name": "sample.json", "mimeType": "application/json",
            "buffer": json.dumps(value).encode()}


def summary(page, folder):
    with page.expect_download() as download:
        click(page, "Save summary ↓")
    file = download.value
    assert file.suggested_filename == "Kairo-Beta-summary.md"
    path = folder / file.suggested_filename
    file.save_as(path)
    text = path.read_text()
    assert all(f"P{i:02}" not in text for i in range(1, 21))
    return text


def try_solo(page):
    click(page, "Run solo check →")
    setup_page(page, "ready", "off")
    choose(page, "typed", "first")
    click(page, "Next →")
    expect(page.locator("#position")).to_have_text("Task 2 of 2")
    choose(page, "draft", "miss")
    click(page, "Review →")
    expect(page.locator("#step")).to_contain_text("No voice tasks attempted")
    expect(page.locator("#step")).to_contain_text("2 attempted")
    expect(page.locator("#step")).to_contain_text("books icon")
    expect(page.get_by_role("button", name="Save report ↓")).to_have_count(0)
    assert not page.evaluate("valid(session)")
    click(page, "Group results")
    expect(page.locator("#total")).to_have_text("0 of 20 sessions")
    expect(page.locator("#export")).to_be_disabled()
    click(page, "Try Kairo")
    click(page, "Back")
    choose(page, "draft", "first")
    click(page, "Review →")
    expect(page.locator("#step")).to_contain_text("2 first try")
    click(page, "Finish solo check")
    click(page, "Run solo check →")
    setup_page(page, "blocked", "off")
    expect(page.locator("#step")).to_contain_text("Keep Gatekeeper enabled")
    click(page, "Finish solo check")
    click(page, "Run solo check →")
    setup_page(page, "ready", "quiet")
    click(page, "Unexpected action")
    expect(page.locator("#step")).to_contain_text("Stop and review")
    expect(page.get_by_role("button", name="Back")).to_have_count(0)
    click(page, "Finish solo check")


def run(browser, folder, width):
    page = browser.new_page(viewport={"width": width, "height": 840})
    page.set_default_timeout(4000)
    errors = []
    requests = []
    page.on("pageerror", lambda exc: errors.append(str(exc)))
    page.on("dialog", lambda dialog: dialog.accept())
    page.on("request", lambda request: requests.append(request.url))
    page.goto(page_file.as_uri())
    assert page.evaluate("document.styleSheets.length") == 1
    assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
    try_solo(page)
    begin(page, "P01", "ready")
    answers = dict(typed="first", draft="first", own="first", english="retry", hindi="skip", mix="miss", wake="first",
                   follow="first", stop="first", hinglishStop="first", negative="first")
    for field, outcome in answers.items():
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
        name = "Review →" if field == "negative" else "Next →"
        expect(page.get_by_role("button", name=name)).to_be_disabled()
        choose(page, field, outcome)
        if field == "own":
            expect(page.get_by_role("button", name=name)).to_be_disabled()
            choose(page, "language", "mix")
        click(page, name)
    good = save(page, folder, "P01")
    assert answers.items() <= good.items()
    click(page, "Reset")
    begin(page, "P05", "ready")
    for field in ("typed", "draft", "own", "english", "hindi", "mix", "wake", "follow"):
        choose(page, field, "skip")
        click(page, "Next →")
    choose(page, "stop", "retry")
    expect(page.get_by_role("alert")).to_contain_text("Stop here")
    click(page, "Review →")
    expect(page.get_by_role("heading", name="Pause testing")).to_be_visible()
    pause = save(page, folder, "P05")
    assert pause["stop"] == "retry" and pause["hinglishStop"] == pause["negative"] == "skip"
    assert pause["incident"] == "none"
    click(page, "Reset")
    begin(page, "P02", "blocked")
    blocked = save(page, folder, "P02")
    assert all(blocked[key] == "skip" for key in answers)
    click(page, "Reset")
    begin(page, "P04", "ready", "off")
    choose(page, "typed", "first")
    click(page, "Next →")
    choose(page, "draft", "retry")
    click(page, "Review →")
    typed = save(page, folder, "P04")
    assert typed["language"] == "none" and typed["room"] == "off"
    assert all(typed[key] == "skip" for key in answers if key not in ("typed", "draft"))
    click(page, "Reset")
    begin(page, "P03", "solo", "ambient")
    choose(page, "typed", "first")
    click(page, "Next →")
    choose(page, "draft", "first")
    click(page, "Next →")
    choose(page, "own", "skip")
    click(page, "Next →")
    click(page, "Unexpected action")
    expect(page.get_by_role("heading", name="Pause testing")).to_be_visible()
    alert = save(page, folder, "P03")
    assert alert["incident"] == "english" and alert["english"] == "miss"
    click(page, "Group results")
    picker = page.locator("#files")
    picker.set_input_files([local_file(report) for report in (
        alert, good, blocked, good, None, dict(good, code="P04", email="invalid"),
        dict(good, code="P05", typed="wrong"), dict(good, code="P06", schema="old"),
        dict(alert, code="P07", stop="first"), dict(good, code="P08", setup="blocked"),
        dict(good, code="P09", room="off"), dict(good, code="P10", language="none"),
        dict(good, code="P11", build="ae0c947"), dict(good, code="P12", room="unknown"),
        dict(good, code="P13", revision="stale"), dict(good, code="Solo"),
        dict(good, code="P14", draft="ok"), dict(blocked, code="P15", draft="first"),
        dict(good, code="P16", stop="retry"), "x" * 4200,
    )] + [{"name": "broken.json", "mimeType": "application/json", "buffer": b"{"}])
    expect(page.locator("#total")).to_have_text("3 of 20 sessions")
    expect(page.locator("#notice")).to_contain_text("Invalid files 17")
    expect(page.locator("#notice")).to_contain_text("Duplicate codes ignored")
    expect(page.locator("#summary")).to_contain_text("Pause the pilot")
    included = page.locator("#summary small").filter(has_text="Included codes")
    expect(included).to_have_text("Included codes · P01, P02, P03")
    row = page.get_by_role("row", name="Listen for an English answer")
    assert row.locator("td").all_text_contents() == ["0 / 2", "1", "1", "1"]
    assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
    output = summary(page, folder)
    assert "Pause testing" in output and "3 / 20 reports · 1 unexpected action(s)" in output
    assert "| Listen for an English answer | 0 / 2 | 1 | 1 | 1 | 1 |" in output
    assert "| Background noise | 0 / 1 | 0 | 1 |" in output
    assert "| Hinglish | 1 / 1 | 0 | 0 |" in output
    click(page, "Clear results")
    expect(page.locator("#total")).to_have_text("0 of 20 sessions")
    picker.set_input_files([local_file(pause), local_file(dict(good, code="P02"))])
    expect(page.locator("#summary")).to_contain_text("Review stop and refusal tasks")
    assert "Pause testing" in summary(page, folder)
    click(page, "Clear results")
    picker.set_input_files([local_file(dict(typed, code=code)) for code in ["P01", "P02"]])
    expect(page.locator("#summary")).to_contain_text("Typing only")
    assert "No voice tasks attempted" in summary(page, folder)
    click(page, "Clear results")
    codes = [f"P{i:02}" for i in range(1, 21)]
    picker.set_input_files([local_file(dict(good, code=code)) for code in reversed(codes)])
    expect(page.locator("#total")).to_have_text("20 of 20 sessions")
    expect(included).to_have_text("Included codes · " + ", ".join(codes))
    expect(page.locator("#summary")).to_contain_text("20 / 20")
    output = summary(page, folder)
    assert "Clear and reasonable · 20" in output
    assert "| Quiet room | 120 / 160 | 20 | 20 |" in output
    assert "| Hinglish | 20 / 20 | 0 | 0 |" in output
    assert "All 20 reports received" in page.locator("#summary").text_content()
    picker.set_input_files([local_file(alert)])
    expect(page.locator("#notice")).to_contain_text("Pause testing")
    expect(page.locator("#total")).to_have_text("20 of 20 sessions")
    picker.set_input_files([local_file(good)])
    expect(page.locator("#notice")).to_contain_text("Pause testing")
    expect(page.locator("#summary")).to_contain_text("Conflicting codes · P03")
    expect(page.locator("#export")).to_be_disabled()
    expect(page.locator("#print")).to_be_disabled()
    click(page, "Clear results")
    picker.set_input_files([local_file(typed)])
    expect(page.locator("#export")).to_be_enabled()
    expect(page.locator("#summary")).to_contain_text("Start with P01 and P02")
    assert "by room" not in summary(page, folder)
    click(page, "Try Kairo")
    expect(page.get_by_role("heading", name="Pause testing")).to_be_visible()
    page.reload()
    click(page, "Group results")
    expect(page.locator("#total")).to_have_text("0 of 20 sessions")
    assert not errors, errors
    assert all(url == page_file.as_uri() or url.startswith("blob:") for url in requests)
    page.close()
    print(f"Passed solo, voice opt-out, incident, privacy, build isolation and 20-report checks at {width}px")


with ZipFile(page_file.with_name("Kairo-Volunteer.zip")) as kit:
    assert set(kit.namelist()) == {"Kairo-Volunteer/Start-Here.txt", "Kairo-Volunteer/Kairo-Pilot.html"}
    assert kit.read("Kairo-Volunteer/Kairo-Pilot.html") == page_file.read_bytes()

with TemporaryDirectory() as temporary, sync_playwright() as playwright:
    chromium = playwright.chromium.launch(executable_path=os.environ.get("CHROMIUM_BIN"))
    for layout in (375, 1100):
        run(chromium, Path(temporary), layout)
    chromium.close()
