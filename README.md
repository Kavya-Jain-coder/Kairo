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
| Say **“bas”** or **“stop”** | End what it is doing |

**Done at once, without Claude:** opening and closing apps and sites (“ek kaam karo, Chrome kholo” works too), tabs and windows (“naya tab”, “tab band karo”, “agla tab”, “peeche jao”, “refresh karo”), scrolling, copy, paste, undo, volume, music, searching (“Google par … search karo”), playing on YouTube (“YouTube par lofi music chalao”), the time and the date.

**Through Claude, a few seconds:** “Mummy ko WhatsApp par message karo ki main raste mein hoon” (one step: it finds the chat, types and asks before sending), “type karo …” (so that a misheard word is put right before it is typed), “pehla video kholo”, “is page ka summary batao”, and any question.

**Three switches only you can turn on**, all in System Settings > Privacy & Security: *Microphone*, to hear you; *Accessibility*, to type and click in other apps; *Screen & System Audio Recording*, to see pages and apps it cannot read any other way. Jarvis asks for them once, and its Settings show whether they are on.

**What it asks first.** Only what cannot be taken back: before it sends, posts, submits, deletes or calls, it shows you what and to whom. Say “haan” or “nahi”, or what to change, or click. Reading your clipboard or your files asks once each time Jarvis is started. Working in the app in front and looking at the screen do not ask: the macOS switches above are your yes. **What it never does:** pay, type passwords, or touch terminals, System Settings and password managers.

## Who does the thinking

Right-click the icon and choose **AI Service…**, or use **Thinks with** in Settings.

| Choice | Needs |
|---|---|
| **Claude, on your Claude plan** | Claude Code installed and signed in. Nothing to enter. This is what Jarvis was built and tested with |
| **Claude, with an Anthropic API key** | A key from platform.claude.com. Claude Opus 5.6 needs an account that keeps data for 30 days |
| **OpenAI, Google Gemini, Groq, OpenRouter, Mistral, DeepSeek, xAI, Together** | That service's key. Paste it, press *Find models*, pick one |
| **Ollama, on this Mac** | Ollama running. No key, nothing leaves the Mac |
| **Another service** | Its address (the part ending in `/v1`) and key, if it speaks the "chat completions" format |

Model names are never guessed: *Find models* asks the service which ones your key may use. Pick one that can use tools; with one that cannot, Jarvis still answers but cannot act, and says so. A key is kept in `~/Library/Application Support/Jarvis/keys.json`, a file only your account can read, and is sent only to the service it belongs to. What you ask, and what Jarvis reads to answer, goes to the service you chose and is charged to your key there.

Things to know:
- How well Jarvis follows commands, speaks Hindi and resists text that tries to trick it depends on the model. Small models are noticeably worse at all three. What cannot be taken back is still asked about first, whatever the model.
- With a key, Jarvis searches the web through DuckDuckGo and reads pages itself. On the Claude plan, Claude Code does both.
- For an Anthropic key a refused request is retried by Anthropic on another Claude model (its "server-side fallback").
- Free plans often allow a key only a few thousand tokens a minute (Groq's, for one), and a full Jarvis request is about 6,000. Jarvis reads the allowance from the service's replies and then asks in a short form: brief instructions, the everyday tools, and the rest loaded only when a request needs them (about 2,200 tokens). When the service asks for a short wait, Jarvis waits and asks again; for a longer one it says how long. It cannot do more in a minute than the plan allows.
- “This account has no credit” means exactly that. OpenAI's and Anthropic's APIs are paid for separately from a ChatGPT or Claude subscription, and a usage page showing 0% only says that nothing has been spent yet.
- Ollama gets the short form too, which fits the room it gives a model by default. Large local models need a Mac with memory to spare: on an 8 GB Mac a 4-billion-parameter model did not answer within three minutes.
- Only the Claude plan and the request formats were tested here; no paid key was at hand. If a service turns a request down, Jarvis says what the service answered.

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

- **Sent to Claude, or to the service you chose:** what you ask, what Jarvis remembers about you, and anything it reads to answer. Working in an app sends what its window shows, and when a window cannot be read, one picture of the screen; the icon says “Looking at your screen” while that happens. Reading the clipboard, searching files, reading files and running a shortcut each ask first. “Always allow” can be undone in Settings. A web page or file can contain text written to trick an assistant; Jarvis is told to ignore it, and the card is your second line of defence, so keep it on for anything sensitive.
- **Stays here:** your voice. It is turned into text on the Mac and never stored. While “Wake on Jarvis” is on, which it is at first, the microphone stays open to catch the name and macOS shows its orange dot. Turn it off by right-clicking the icon; then it listens only when you click. It never listens while the screen is locked. If your chosen microphone is a Bluetooth headset, Jarvis uses the Mac’s own instead, because opening the headset’s turns its music into telephone sound.
- **Weather:** the place name goes to Open-Meteo.
- **Stored on this Mac:** settings, memories and timers in `~/Library/Application Support/Jarvis`; conversations, which Claude Code keeps under `~/.claude/projects`; and, in the Mac's own log, which steps ran and how long each took, never what was said or read.

## Needs

macOS 26 or later on Apple silicon, and one way to think: Claude Code installed and signed in (Jarvis then runs the `claude` command and uses that plan's limits, which suits personal use on your own account), or a key for any of the services above. Anyone you give Jarvis to can enter their own key.

## Changing it

After cloning, download the Kokoro voice model (too large for git) from the [v1.0.0 release](https://github.com/Kavya-Jain-coder/Jarvis_for_everything/releases/tag/v1.0.0) into `Vendor/models/kokoro/model.onnx`:

```bash
curl -L -o Vendor/models/kokoro/model.onnx \
  https://github.com/Kavya-Jain-coder/Jarvis_for_everything/releases/download/v1.0.0/model.onnx
```

Then `./build.sh install` rebuilds and installs (Xcode Command Line Tools are enough; quit Jarvis first).

macOS ties permissions to who signed an app. `./build.sh key` makes a signing key that stays on this Mac, in `signing/`; every build after that is signed with it and keeps its permissions. Without that folder each build is a stranger to macOS, so the install clears the old permissions and macOS asks again. The price of the key: anything running as you on this Mac could sign a look-alike with it and get the same permissions. Delete `signing/` to go back.

| File | What it holds |
|---|---|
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

To uninstall, delete `/Applications/Jarvis.app`, `~/Library/Application Support/Jarvis` and this folder. Past conversations are in the folder ending `Jarvis-brain` in `~/.claude/projects`.

## Credits

Kokoro-82M voice (Apache 2.0), sherpa-onnx (Apache 2.0), ONNX Runtime (MIT), eSpeak NG (GPL 3), Silero VAD (MIT), marked (MIT), DOMPurify (Apache 2.0 / MPL 2.0), KaTeX (MIT), weather by [Open-Meteo.com](https://open-meteo.com) (CC BY 4.0).
