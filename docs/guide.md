# Using and developing Jarvis

[Install and try Jarvis](../README.md#install-jarvis) · [AI setup](../README.md#add-ai) · [Troubleshooting](../README.md#troubleshooting)

## Everyday controls

| Action | How |
| --- | --- |
| Talk | Click the floating icon, press **Control + Option + J**, or say “Jarvis” when wake listening is on. |
| Type | Hover over the icon and choose **Type**. In the full window, Return sends and Shift + Return adds a line. |
| Move the icon | Drag it. Right-click for settings, AI service, voice controls and quit. |
| Interrupt a task | Press **Control + Option + Period** from any app. In the full window you can also use Escape or Command + Period. |
| Ask about a document | Drop a file into the full window or paste a screenshot. Check the selected AI service first. |
| Switch window size | Shift + Command + P |
| New conversation | Command + N |
| Show or hide answers | Command + L |
| Settings | Command + Comma |

**Keep listening after each answer** leaves an eight-second window for another command without the wake word. If your speakers drown out your voice, use the keyboard shortcut or headphones. With a Bluetooth headset selected, Jarvis uses the Mac's built-in microphone to avoid switching the headset to telephone audio quality.

Built-in commands cover common actions such as opening apps, navigating tabs, scrolling, changing volume and telling the time. Try “naya tab”, “peeche jao” or “volume up”. Searches and video playback may contact websites even when they skip the AI model.

With a suitable model and permissions, Jarvis can read a window, click controls, check a calendar, draft email, read files or run a Shortcut. Review actions in unfamiliar apps. Model accuracy varies by language and task.

## Voice routines

Follow the [Study time example](../README.md#study-time). Choose a name up to 40 characters long without the wake word. Enter one to eight steps, one per line.

| Example | Meaning |
| --- | --- |
| `Open Notes` | Open an installed app by name |
| `Volume 25` | Set volume from 0 to 100 percent |
| `Mute` or `Unmute` | Change audio output |
| `Timer 25 min` | Start a timer from 1 to 180 minutes |

Say “Jarvis, run routine Study time” or “Jarvis, Study time routine chalao”. The routine name becomes the timer label and may appear in later timer queries. Jarvis checks the plan before running it and stops on the first failure. Completed steps stay in effect. Locking the screen also interrupts a task.

## Optional Kokoro voice

The default build uses macOS speech when the Kokoro model is missing. To add Kokoro, quit Jarvis and run the following from a Mac with internet access.

```bash
cd "$HOME/Jarvis" &&
./build.sh model &&
./build.sh install &&
open /Applications/Jarvis.app
```

The script downloads about 310 MiB from the [project release](https://github.com/Kavya-Jain-coder/Jarvis_for_everything/releases/tag/v1.0.0) and verifies the SHA-256 checksum. It leaves an existing file in place. If the check fails, inspect `Vendor/models/kokoro/model.onnx` before rebuilding. The model is ignored by Git. Keep a copy of any custom model you choose to replace.

## Other services

Open **AI Service…** from the floating icon. [Ollama and Groq instructions](../README.md#add-ai) cover the two options used in automatic mode.

| Service | Setup |
| --- | --- |
| Claude Code | Install the Claude Code CLI, sign in and verify it works in Terminal. Choose **Claude, on your Claude plan**. |
| Anthropic, OpenAI, Gemini, OpenRouter, Mistral, DeepSeek, xAI or Together | Choose the matching preset. Paste your own provider key into the native dialog. Click **Find models**, select one and choose **Use This**. |
| Another service | Enter an OpenAI-compatible base address ending in `/v1` and the key for that endpoint. Remote addresses require HTTPS. HTTP is allowed on loopback. |

Choose a model with tool calling for app control and vision for screenshot questions. A text-only model may answer a question but be unable to perform the requested action. The list returned by **Find models** reflects your provider account. Model capabilities, availability and prices can change.

A ChatGPT or Claude subscription does not include prepaid API credit. Check your provider's billing and limits if you see a credit or rate error. Jarvis can trim prompts, offer fewer tools at first and retry after a short wait. On the Anthropic API path, a request can also be retried on another Anthropic model. Live services may differ from the offline tests.

## Automatic mode

[Enable automatic switching](../README.md#automatic-ai-switching) with Ollama running and Groq selected. Built-in commands and routines run first unless you explicitly request a model. The full window shows **On Mac · Command**, **On Mac · Ollama** or **Cloud · Groq** for the selected route.

- The local chat path uses `qwen3:1.7b` at `127.0.0.1:11434` with a 2,048-token context, up to three short prior exchanges and no Mac tools. The standalone Ollama service is separate and can offer tools.
- Tasks, attachments, Deep questions and some short follow-ups within one minute of a cloud answer use Groq. The request can include the front app's name, file paths and tool results. Automatic mode omits the saved memory list and the record of instant commands from cloud prompts.
- Use `Local: Explain this sentence` for text-only local chat. If an attachment is present, Jarvis asks you to remove it. Use `Groq: Compare these options` to explicitly use Groq.
- Each model has its own history. A failed request stays with the selected service. A new conversation clears both histories. Switching away from Groq disables automatic mode.

## Privacy and controls

**Microphone.** Speech recognition runs on the Mac. Jarvis doesn't save the audio. While wake listening is enabled, macOS shows the orange microphone indicator. Jarvis stops listening when the screen locks. A transcript can still go to the selected AI service.

**Screen and files.** With a single AI service, model prompts can include your request, saved memories and the contents Jarvis reads. A cloud model can receive window text or a screenshot after you grant macOS access. The app filters its own windows and known restricted apps, but other visible information can appear. Numbered targets expire after 30 seconds and belong to the same turn, app and window. Screenshot coordinates expire after 30 seconds and are single use.

**Approvals.** Jarvis asks before reading the clipboard, searching or reading files and running Shortcuts. Review persistent grants under Settings. Treat instructions inside documents and websites as untrusted. The app has safeguards for sensitive controls, but button names and on-screen content can be misleading. Stay present for important tasks.

**Messages.** Confirm the recipient and the full draft. Jarvis checks the chat heading and text before sending. When verification fails or an unrelated draft exists, send manually. The messaging tools share one send attempt per request. A cleared draft doesn't prove delivery.

**Network and storage.** Web tools can contact DuckDuckGo and the pages you request. Weather lookups send the place name to [Open-Meteo](https://open-meteo.com). Settings, memories and timers live in `~/Library/Application Support/Jarvis`. Claude Code can keep conversations in `~/.claude/projects`. System logs record timing and activity.

**Keys.** Provider keys are saved in the macOS login Keychain under `local.jarvis.assistant.api`. Custom keys are tied to their server address. Older installations may have `~/Library/Application Support/Jarvis/keys.json`. Jarvis migrates preset keys when used and removes each migrated entry after verifying the Keychain write. Re-enter older custom keys for the correct endpoint. Keep unmatched entries private. Never commit keys, signing files, personal settings or logs.

## Diagnostics

If a task fails, first check which model is selected and whether the needed permission is enabled. Quit Jarvis before running its self-check.

```bash
open -n /Applications/Jarvis.app --args --check "$HOME/Desktop/jarvis-check.txt"
```

The report includes permissions and timing information for reading open apps. To inspect recent activity locally, use this command.

```bash
log show --last 10m --predicate 'subsystem == "local.jarvis.assistant"'
```

Review any output for personal information before sharing it.

## Development

From the repository root, run `./build.sh` to build and verify `build/Jarvis.app` or `./build.sh probe` for a separate test app. Read [Probe.swift](../Sources/Probe.swift) before launching the probe. Use `./build.sh install` only when ready to replace the installed app.

**Signing.** By default, a rebuild can require new macOS permission grants. The optional `./build.sh key` creates a local signing identity in `signing/` for future builds. Software running as your user could use that identity to sign a look-alike app. Keep this folder private. The first install with a new key still resets permissions.

**Tests.** With Swift 6.2 or newer and Node.js installed, run `./Tests/run.sh`. It parses the regular and probe builds, runs offline Swift checks and checks the JavaScript syntax. For the interface suite, use Python 3.12 and Chromium in a virtual environment outside the repository.

```bash
python3 -m venv "$HOME/.venvs/jarvis-tests" &&
source "$HOME/.venvs/jarvis-tests/bin/activate" &&
python -m pip install playwright==1.56.0 &&
python -m playwright install chromium &&
python Tests/ui.py
```

[GitHub Actions](../.github/workflows/check.yml) also builds the app and probe on macOS. For a live check, run the study routine, stop it and verify pending steps don't start. Use a test conversation with a consenting contact to check that declining a send leaves the draft intact. Verify that locking the screen ends a pending approval.

### Project layout

| Area | Main files |
| --- | --- |
| Request routing and local chat | [Jarvis.swift](../Sources/Jarvis.swift), [AutoRoute.swift](../Sources/AutoRoute.swift), [LocalChat.swift](../Sources/LocalChat.swift) |
| Speech, language and commands | [Mic.swift](../Sources/Mic.swift), [Ears.swift](../Sources/Ears.swift), [Voice.swift](../Sources/Voice.swift), [Text.swift](../Sources/Text.swift), [Commands.swift](../Sources/Commands.swift) |
| Routines, tools and app control | [Routine.swift](../Sources/Routine.swift), [MacTools.swift](../Sources/MacTools.swift), [Hands.swift](../Sources/Hands.swift), [AppTools.swift](../Sources/AppTools.swift), [ActionScope.swift](../Sources/ActionScope.swift) |
| Models and credentials | [Service.swift](../Sources/Service.swift), [BrainPanel.swift](../Sources/BrainPanel.swift), [Keys.swift](../Sources/Keys.swift), [Endpoint.swift](../Sources/Endpoint.swift), [Remote.swift](../Sources/Remote.swift) |
| Claude Code, web tools and instructions | [Brain.swift](../Sources/Brain.swift), [MCP.swift](../Sources/MCP.swift), [WebTools.swift](../Sources/WebTools.swift), [Prompt.swift](../Sources/Prompt.swift) |
| Windows and interface | [App.swift](../Sources/App.swift), [Widget.swift](../Sources/Widget.swift), [UI](../UI) |
| Diagnostic tools | [Check.swift](../Sources/Check.swift), [Trace.swift](../Sources/Trace.swift) |

## Uninstall

Quit Jarvis. Move `/Applications/Jarvis.app` to the Trash and remove its permissions in System Settings. If you used a local build, remove that app copy too. To erase stored data, first back up anything you want to keep. Remove Jarvis entries under `local.jarvis.assistant.api` in Keychain Access and the Jarvis folder in `~/Library/Application Support`. Check for older Claude Code sessions in the folder ending in `Jarvis-brain` under `~/.claude/projects`. Remove the cloned repository only after saving any edits and signing material you intend to keep. Ollama and its downloaded models are managed separately.

## Credits

Kokoro-82M voice (Apache 2.0), sherpa-onnx (Apache 2.0), ONNX Runtime (MIT), eSpeak NG (GPL 3), Silero VAD (MIT), marked (MIT), DOMPurify (Apache 2.0 / MPL 2.0), KaTeX (MIT), weather by [Open-Meteo](https://open-meteo.com) (CC BY 4.0).
