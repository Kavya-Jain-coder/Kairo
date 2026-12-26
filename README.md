# Jarvis

A personal assistant for this Mac that floats above every app, listens, and works in your apps for you. Claude Opus 5.6 does the thinking, or any AI service you have a key for; listening and speaking happen on the Mac itself. It understands English, Hindi and the two mixed.

## The floating icon

| Do this | To |
|---|---|
| Say **“Jarvis, WhatsApp kholo”** | Give a command from anywhere. For eight seconds after each one you can give the next without “Jarvis” |
| Click the icon, or press **⌃⌥J** | Talk without saying “Jarvis” |
| Rest the pointer on it, then **Type** | Write a command instead |
| Drag it | Put it anywhere; it stays there |
| Right-click it | Open the full window, change settings, hide it, quit |
| Say **“Jarvis, stop”** or press **⌃⌥.** | Interrupt the current task from any app |
| Say **“Jarvis, run routine Study time”** | Run a routine saved in Settings |

**Done at once, without Claude:** opening and closing apps and sites (“ek kaam karo, Chrome kholo” works too), tabs and windows (“naya tab”, “tab band karo”, “agla tab”, “peeche jao”, “refresh karo”), scrolling, copy, paste, undo, volume, music, searching (“Google par … search karo”), playing on YouTube (“YouTube par lofi music chalao”), the time and the date.

**Through the selected AI service** “Mummy ko WhatsApp par message karo ki main raste mein hoon” (one step: it finds the chat, types and asks before sending), “type karo …” (so that a misheard word is put right before it is typed), “pehla video kholo”, “is page ka summary batao”, and any question.

**Three switches only you can turn on**, all in System Settings > Privacy & Security: *Microphone*, to hear you; *Accessibility*, to type and click in other apps; *Screen & System Audio Recording*, to see pages and apps it cannot read any other way. Jarvis asks for them once, and its Settings show whether they are on.

**What it asks first.** Only what cannot be taken back: before it sends, posts, submits, deletes or calls, it shows you what and to whom. Say “haan” or “nahi”, or what to change, or click. Reading your clipboard or your files asks once each time Jarvis is started. Working in the app in front and looking at the screen do not ask: the macOS switches above are your yes. **What it never does:** pay, type passwords, or touch terminals, System Settings and password managers.

## Voice routines

Open **Settings → Voice routines → New routine**. Name it **Study time** and enter one step per line.

```text
Open Notes
Volume 25
Timer 25 min
```

Save and choose **Run** or say **“Jarvis, run routine Study time”** or **“Jarvis, Study time routine chalao”**. The steps run locally without a model call. The activity feed shows progress. The routine name becomes the timer label, so it can appear in later timer queries.

You can use up to eight steps. Use **Open** with an installed app name, **Volume** with a percentage from 0 to 100, **Mute**, **Unmute**, or **Timer** with 1 to 180 minutes. Jarvis checks the whole plan before starting. It stops on the first failure. It does not undo completed steps. Press **Control–Option–Period** to stop pending work. A step already handed to macOS may still complete. Locking the screen also interrupts the current task.

## Messaging and screen controls

Jarvis checks the chat heading and the full draft before sending. If the app does not expose enough information or there is an unrelated draft, it leaves sending to you. Review the recipient before confirming, especially when two people share a name. The message and send tools share one send attempt per request. A cleared draft does not prove delivery.

Numbered items expire after 30 seconds and must come from the same turn, app and window. Screenshot coordinates expire after 30 seconds and are single use. Jarvis filters its own windows and known restricted apps from screenshots. Other visible information can still appear in the image.

## Who does the thinking

Right-click the icon and choose **AI Service…**, or use **Thinks with** in Settings.

| Choice | Needs |
|---|---|
| **Claude, on your Claude plan** | Claude Code installed and signed in. Nothing to enter. This is what Jarvis was built and tested with |
| **Claude, with an Anthropic API key** | A key from platform.claude.com. Claude Opus 5.6 needs an account that keeps data for 30 days |
| **OpenAI, Google Gemini, Groq, OpenRouter, Mistral, DeepSeek, xAI, Together** | That service's key. Paste it, press *Find models*, pick one |
| **Ollama, on this Mac** | Ollama on a loopback address. No API key. Web and weather tools still use the internet |
| **Another service** | Its address (the part ending in `/v1`) and key, if it speaks the "chat completions" format |

*Find models* asks the service which models your key may use. Pick one that can use tools; with one that cannot, Jarvis still answers but cannot act, and says so. Keys are stored in your macOS login Keychain under `local.jarvis.assistant.api`. Custom keys are specific to their full server address. Remote endpoints require HTTPS. HTTP is allowed for loopback servers. Model requests do not follow redirects.

Jarvis moves a saved preset key from `~/Library/Application Support/Jarvis/keys.json` to Keychain when first needed and removes the matching legacy entry after verifying the write. Old custom keys had no saved server association, so re-enter yours for the correct address. Unused or unmatched entries may remain in the old file. Keep it until you have checked your services. To remove a saved key, use Keychain Access and check for a matching legacy entry as well.

What you ask, and what Jarvis reads to answer, goes to the service you chose and is charged to your key there.

Things to know:
- How well Jarvis follows commands, speaks Hindi and resists text that tries to trick it depends on the model. Small models are noticeably worse at all three. What cannot be taken back is still asked about first, whatever the model.
- With a key, Jarvis searches the web through DuckDuckGo and reads pages itself. On the Claude plan, Claude Code does both.
- For an Anthropic key a refused request is retried by Anthropic on another Claude model (its "server-side fallback").
- Free plans often allow a key only a few thousand tokens a minute (Groq's, for one), and a full Jarvis request is about 6,000. Jarvis reads the allowance from the service's replies and then asks in a short form: brief instructions, the everyday tools, and the rest loaded only when a request needs them (about 2,200 tokens). When the service asks for a short wait, Jarvis waits and asks again; for a longer one it says how long. It cannot do more in a minute than the plan allows.
- “This account has no credit” means exactly that. OpenAI's and Anthropic's APIs are paid for separately from a ChatGPT or Claude subscription, and a usage page showing 0% only says that nothing has been spent yet.
- Ollama gets the short form too, which fits the room it gives a model by default. Large local models need a Mac with memory to spare: on an 8 GB Mac a 4-billion-parameter model did not answer within three minutes.
- Only the Claude plan and the request formats were tested here; no paid key was at hand. If a service turns a request down, Jarvis says what the service answered.

### Automatic AI switching on an 8 GB Mac

This optional mode keeps everyday chat on the Mac and uses your selected Groq model for tasks. Leave **Deep** off for day-to-day use. Switching modes starts a new conversation.

1. Install and open [Ollama for macOS](https://ollama.com/download/mac). In Terminal run `ollama pull qwen3:1.7b`. Keep Ollama running.
2. In Jarvis open **Settings → Thinks with → Change**. Select Groq, enter your [Groq key](https://console.groq.com/keys) in the native dialog and click **Find models**. Choose a model with tool calling and vision, such as `qwen/qwen3.8-27b` if available on your account. Click **Use This**.
3. Turn on **Automatic AI switching**. The full window shows the route for each request.

| Try saying | What happens |
|---|---|
| “Jarvis, Chrome kholo” or “Run routine Study time” | Jarvis runs a recognized command or saved routine without an AI request. Searches and websites can still use the internet. |
| “Explain recursion in Hindi” | Local Ollama answers using a 2,048-token context and up to three short previous exchanges. The local model has no Mac tools. |
| “What's on my screen?” or “Check my calendar” | Groq gets the request, the active app name, and the tool results needed to answer. A task can require multiple API calls. |
| “Ask locally, what is a screenshot?” | Forces text chat on this Mac, even with Deep turned on. You can also type `Local:` before the question. Remove attachments first. |
| “Ask Groq, compare these options” | Forces a cloud request. You can also type `Groq:` before the question. |

Routing uses keyword rules in English, Hindi and Hinglish, so it can misclassify a request. Attachments, Deep questions, recognized multi-step tasks and some short continuations of a Groq answer within one minute go to Groq. Use the typed local prefix for sensitive text. If a provider fails, Jarvis does not forward that request to the other one. If Ollama is unavailable, check that the app is running and that `ollama list` includes `qwen3:1.7b`. Groq quotas and charges depend on your account.

The two models keep separate histories. Automatic mode omits the saved memory list and the log of instant commands from cloud prompts. Groq can still see information visible in a requested screenshot, file or window. Starting a new conversation clears both histories. Selecting a different service disables this mode.

## The full window

| Do this | To |
|---|---|
| Type and press Return | Ask in writing. ⇧Return adds a line |
| **Esc** or **⌘.** | Stop it speaking or thinking. Esc again puts the small window away |
| Drop a file, or paste a screenshot | Ask about it (PDF, Word, PowerPoint, Excel, images, code) |
| **Deep** | Slower, harder thinking for difficult problems |
| **⇧⌘P** | Switch between the full window and the small floating one |
| **⌘N**, **⌘L**, **⌘,** | New conversation, show or hide answers, settings |

Closing the window leaves the icon and the menu bar item. Settings has the voice, the pace, the floating icon, hands-free “Jarvis” and what it remembers.

To cut in while it is talking, say “Jarvis”. That works with headphones; through speakers it often cannot hear you over itself, so click the icon or press ⌃⌥J.

## What it can do

Open apps and sites, read the window in front, click, type, scroll, press shortcuts and send messages in it, search and read the web, check the weather, do exact calculations, open and quit apps, control volume, brightness, dark mode, Spotify and Apple Music, set timers, read and add calendar events and reminders, write notes, draft emails, find and read files, look at the screen, and run Shortcuts you have made.

It has no tool for deleting files, running terminal commands or paying. Clicking could reach some of that inside an app, so buttons that delete are asked about and buttons that pay are refused, by their names. That check is good, not perfect: watch it when something matters.

## Privacy

- **With a single AI service selected** Jarvis sends the following to that service — what you ask, what Jarvis remembers about you, and anything it reads to answer. Working in an app sends what its window shows, and when a window cannot be read, one picture of the screen; the icon says “Looking at your screen” while that happens. Reading the clipboard, searching files, reading files and running a shortcut each ask first. “Always allow” can be undone in Settings. A web page or file can contain text written to trick an assistant; Jarvis is told to ignore it, and the card is your second line of defence, so keep it on for anything sensitive.
- **Stays here:** your voice. It is turned into text on the Mac and never stored. While “Wake on Jarvis” is on, which it is at first, the microphone stays open to catch the name and macOS shows its orange dot. Turn it off by right-clicking the icon; then it listens only when you click. It never listens while the screen is locked. If your chosen microphone is a Bluetooth headset, Jarvis uses the Mac’s own instead, because opening the headset’s turns its music into telephone sound.
- **Weather:** the place name goes to Open-Meteo.
- **Stored on this Mac:** settings, memories and timers in `~/Library/Application Support/Jarvis`; conversations, which Claude Code keeps under `~/.claude/projects`; and, in the Mac's own log, which steps ran and how long each took, never what was said or read.

## Needs

macOS 26 or later on Apple silicon, and one way to think: Claude Code installed and signed in (Jarvis then runs the `claude` command and uses that plan's limits, which suits personal use on your own account), or a key for any of the services above. Anyone you give Jarvis to can enter their own key.

## Changing it

On an Apple silicon Mac running macOS 26 or newer with Xcode Command Line Tools installed, run these commands in the project folder.

```bash
./build.sh model
./build.sh
```

The first command downloads the 310 MiB Kokoro model from [the project release](https://github.com/Kavya-Jain-coder/Jarvis_for_everything/releases/tag/v1.0.0) and checks its SHA-256 digest. An existing model is checked and left in place. Without this model, the voice falls back to macOS speech. The second command builds and verifies `build/Jarvis.app`. Quit the running copy before trying this build. Use `./build.sh install` when ready to replace the installed app.

### Checks

Run `./Tests/run.sh` with Swift 6.2 and Node.js installed. It parses both Swift build configurations, runs the offline routing, Ollama request, command, routine, settings, consent, cancellation, draft and endpoint checks, and checks the UI scripts. Run `python3 Tests/ui.py` with Python Playwright and its Chromium browser installed to test the settings editor. The GitHub Actions workflow also builds and verifies both the app and the probe on macOS.

For a live Mac check, run the Study time example, stop it, and verify that pending steps do not start. Try a test draft with a consenting contact and decline the confirmation. Check that a second draft cannot overwrite the first. Verify that a locked screen ends a pending approval. For a previously saved API key, use **Find models** and confirm the new Keychain item before retiring any old credentials.

macOS ties permissions to who signed an app. `./build.sh key` makes a signing key that stays on this Mac, in `signing/`; every build after that is signed with it and keeps its permissions. Without that folder each build is a stranger to macOS, so the install clears the old permissions and macOS asks again. The price of the key: anything running as you on this Mac could sign a look-alike with it and get the same permissions. Delete `signing/` to go back.

| File | What it holds |
|---|---|
| `Sources/Routine.swift` | Local voice routine grammar and validation |
| `Sources/ActionScope.swift` | Cancellation, screen target freshness and draft checks |
| `Sources/Keys.swift`, `Endpoint.swift` | Keychain storage and provider address checks |
| `Sources/Prompt.swift` | Personality and rules |
| `Sources/MacTools.swift` | Everything it can do on the Mac |
| `Sources/Hands.swift`, `AppTools.swift` | Reading windows, clicking, typing, sending; what is asked and what is refused |
| `Sources/Widget.swift` | The floating icon and its bubble |
| `Sources/Text.swift`, `Commands.swift` | Wake word, Hindi, what counts as a yes; the commands done at once |
| `Sources/Check.swift`, `Trace.swift` | The self-check and the timing log, both without any content |
| `Sources/Jarvis.swift` | Turn-taking, permission cards, timers, memory |
| `Sources/Brain.swift`, `MCP.swift` | The link to Claude Code, and the local tool server it uses |
| `Sources/Service.swift`, `Remote.swift`, `BrainPanel.swift` | The other services: the list, the conversation with them, the window for choosing one |
| `Sources/WebTools.swift` | Searching and reading the web when the service has no such tools |
| `Sources/Mic.swift`, `Ears.swift`, `Voice.swift` | The microphone, listening and speaking |
| `Sources/App.swift` | The two windows, menus and the ⌃⌥J shortcut |
| `UI/core.js`, `style.css`, `app.js` | The particle core, the look, the behaviour |

If it feels slow or cannot work in an app: `open -n /Applications/Jarvis.app --args --check ~/Desktop/jarvis-check.txt` writes whether the three switches are on and how long reading each open app takes (counts and times only), and `log show --last 10m --predicate 'subsystem == "local.jarvis.assistant"'` shows which steps ran and how long each took.

To uninstall, remove Jarvis entries under `local.jarvis.assistant.api` from Keychain Access, then delete `/Applications/Jarvis.app`, `~/Library/Application Support/Jarvis` and this folder. Past conversations are in the folder ending `Jarvis-brain` in `~/.claude/projects`.

## Credits

Kokoro-82M voice (Apache 2.0), sherpa-onnx (Apache 2.0), ONNX Runtime (MIT), eSpeak NG (GPL 3), Silero VAD (MIT), marked (MIT), DOMPurify (Apache 2.0 / MPL 2.0), KaTeX (MIT), weather by [Open-Meteo.com](https://open-meteo.com) (CC BY 4.0).
