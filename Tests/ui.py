"""Exercise the actual local settings page with an in-memory Swift bridge."""
from pathlib import Path
from playwright.sync_api import expect, sync_playwright
import os
import sys

with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=os.environ.get("CHROMIUM_BIN"), headless=True)
    for width, height in [(380, 530), (1240, 800)]:
        page = browser.new_page(viewport={"width": width, "height": height})
        errors = []
        page.on("pageerror", lambda e: errors.append(str(e)))
        page.add_init_script("""window.events = [];
            window.webkit = {messageHandlers:{kairo:{postMessage:m=>events.push(m)}}}""")
        ui = Path(__file__).resolve().parents[1] / "UI"
        page.route("https://kairo.test/**", lambda route: route.fulfill(path=ui / route.request.url.split("kairo.test/")[1]))
        page.goto("https://kairo.test/index.html")
        assert page.title() == "Kairo" and page.locator("#mark").text_content() == "Kairo"
        assert "⌃⌥K" in page.locator("#mic").get_attribute("title")
        assert page.evaluate("typeof window.KairoUI.on") == "function"
        assert page.evaluate("events.some(e => e.t === 'ready')")
        page.evaluate("""() => {
            KairoUI.on({t:'init',settings:{name:'Test',routines:[],voiceOn:false}});
            KairoUI.on({t:'view',v:'settings'});
        }""")
        page.set_default_timeout(5000)
        follow = page.locator("#s-follow")
        duration = page.locator("#s-followSeconds")
        page.evaluate("KairoUI.on({t:'settings',settings:{follow:false}})")
        assert duration.is_disabled() and not follow.is_checked()
        follow.click()
        assert page.evaluate("events.at(-1)") == {"t":"set","k":"follow","v":True}
        page.evaluate("KairoUI.on({t:'settings',settings:{follow:true}})")
        assert duration.input_value() == "20" and duration.is_enabled()
        for seconds in [8, 20, 30]:
            duration.select_option(str(seconds))
            assert page.evaluate("events.at(-1)") == {"t":"set","k":"followSeconds","v":seconds}
            page.evaluate("n => KairoUI.on({t:'settings',settings:{followSeconds:n}})", seconds)
            assert duration.input_value() == str(seconds)
        page.evaluate("KairoUI.on({t:'state',s:'listening',follow:true})")
        assert page.locator("#mode").text_content() == "Listening · No wake word"
        page.evaluate("KairoUI.on({t:'state',s:'listening',follow:false})")
        assert page.locator("#mode").text_content() == "Listening"
        page.evaluate("KairoUI.on({t:'state',s:'idle'})")
        assert not page.locator("#mode").text_content()
        switch = page.locator("#s-automatic")
        assert switch.is_disabled() and not switch.is_checked()
        page.evaluate("KairoUI.on({t:'settings',settings:{canSwitch:true,automatic:false}})")
        assert "ollama pull qwen3:1.7b" in page.locator("#auto-help").inner_text()
        switch.click()
        assert page.evaluate("events.at(-1)") == {"t":"set","k":"automatic","v":True}
        page.evaluate("KairoUI.on({t:'settings',settings:{canSwitch:true,automatic:true}})")
        assert switch.is_checked() and "Groq" in page.locator("#deep").get_attribute("title")
        switch.click()
        assert page.evaluate("events.at(-1)") == {"t":"set","k":"automatic","v":False}
        page.evaluate("KairoUI.on({t:'settings',settings:{canSwitch:false,automatic:false}})")
        assert switch.is_disabled() and not switch.is_checked()
        page.locator("#routine-add").click()
        page.locator("#routine-name").fill("Study time")
        page.locator("#routine-steps").fill("Open Notes\nVolume 25\nTimer 25 min")
        page.locator("#routine-form .primary").click()
        saved = page.evaluate("events.at(-1)")
        assert saved == {"t": "saveRoutine", "id": "", "name": "Study time", "steps": "Open Notes\nVolume 25\nTimer 25 min"}
        page.evaluate("KairoUI.on({t:'routineResult',error:'Check your steps.'})")
        assert page.locator("#routine-status").inner_text() == "Check your steps."
        assert page.locator("#routine-name").input_value() == "Study time"
        page.evaluate("""() => {
            KairoUI.on({t:'settings',settings:{routines:[events.at(-1)]}});
            KairoUI.on({t:'routineResult', saved:'Study time'});
        }""")
        assert not page.locator("#routine-form").is_visible()
        page.get_by_role("button", name="Edit Study time").click()
        assert page.locator("#routine-steps").input_value() == saved["steps"]
        assert page.evaluate("document.querySelector('#settings .body').scrollWidth <= document.querySelector('#settings .body').clientWidth")
        page.locator("#routine-cancel").click()
        page.get_by_role("button", name="Run Study time").click()
        assert page.evaluate("events.at(-1)") == {"t": "runRoutine", "id": "Study time"}
        page.evaluate("KairoUI.on({t:'view',v:'settings'})")
        page.get_by_role("button", name="Edit Study time").click()
        page.locator("#routine-delete").click()
        assert page.evaluate("events.at(-1).t") != "removeRoutine"
        page.locator("#routine-delete").click()
        assert page.evaluate("events.at(-1)") == {"t": "removeRoutine", "id": "Study time"}
        draft = "Please review  this\n" + "test " * 790 + "\n<end-of-draft>"
        page.evaluate("""draft => KairoUI.on({t:'approve',id:'one',title:'Send this to Riya?',detail:draft})""", draft)
        detail = page.locator("#ap-detail")
        once = page.locator("#approve .go")
        assert detail.input_value() == draft and once.is_disabled()
        assert detail.evaluate("el => el.readOnly && document.activeElement === el")
        assert page.get_by_role("textbox", name="Send this to Riya?").count() == 1
        assert not page.locator("[data-d=task]").is_visible()
        assert not page.locator("[data-d=always]").is_visible()
        assert detail.evaluate("p => p.scrollHeight > p.clientHeight && p.scrollWidth <= p.clientWidth")
        page.wait_for_timeout(500)
        page.keyboard.press("Enter")
        assert not page.evaluate("events.some(e => e.t === 'approve')")
        page.keyboard.press("Meta+ArrowDown" if sys.platform == "darwin" else "Control+End")
        expect(once).to_be_enabled()
        assert detail.evaluate("el => el.scrollTop > 0 && el.scrollTop + el.clientHeight + 2 >= el.scrollHeight")
        once.click()
        assert page.evaluate("events.at(-1)") == {"t":"approve","id":"one","d":"once"}
        page.evaluate("""() => {
            KairoUI.on({t:'approveGone',id:'one'});
            KairoUI.on({t:'approve',id:'two',title:'Read this file?',task:true,detail:'~/Homework.pdf'});
            KairoUI.on({t:'approveGone',id:'one'});
        }""")
        page.wait_for_timeout(500)
        assert detail.input_value() == "~/Homework.pdf" and detail.evaluate("el => el.scrollTop === 0")
        page.locator("[data-d=task]").click()
        assert page.evaluate("events.at(-1)") == {"t":"approve","id":"two","d":"task"}
        page.evaluate("""() => {
            KairoUI.on({t:'approveGone',id:'two'});
            KairoUI.on({t:'approve',id:'three',title:'Open Notes?'});
        }""")
        assert detail.is_hidden() and detail.input_value() == "" and once.is_enabled()
        page.keyboard.press("Escape")
        assert page.evaluate("events.at(-1)") == {"t":"approve","id":"three","d":"deny"}
        assert not errors, errors
        assert not page.evaluate("events.some(e => e.t === 'log')")
        print(f"Passed follow-ups, approvals, AI switching and routine editor at {width} × {height}")
        page.close()
    guide = browser.new_page()
    guide.set_content((ui.parent / "Distribution" / "Start Here.html").read_text())
    assert guide.evaluate("getComputedStyle(document.body).backgroundColor") == "rgb(7, 18, 27)"
    # Adding arbitrary inline CSS must still be blocked.
    guide.evaluate("""() => {
        const style = document.createElement('style');
        style.textContent = 'body {background-color: red !important}';
        document.head.append(style);
    }""")
    assert guide.evaluate("getComputedStyle(document.body).backgroundColor") == "rgb(7, 18, 27)"
    print("Passed offline setup guide style policy checks")
    browser.close()
