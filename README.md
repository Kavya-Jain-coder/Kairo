# Jarvis for Mac

Say **“Jarvis, Notes kholo”** to open Notes, or start a 25-minute study session with one command. Jarvis understands English, Hindi and Hinglish. You can speak from any app or type in the Jarvis window.

**Apple silicon · macOS 26 or later · No API key needed for built-in commands and routines**

[Install](#install-jarvis) · [Try it](#your-first-command) · [Add AI](#add-ai) · [Study routine](#study-time) · [Troubleshooting](#troubleshooting) · [Developer guide](docs/guide.md)

![Jarvis listening for “Run routine Study time” in the full window](docs/study-time.png)
*Interface preview with a sample voice command.*

## Install Jarvis

### 1. Check your Mac

Choose **Apple menu → About This Mac**. Look for an **Apple M-series chip** and **macOS 26 or newer**. Intel Macs and earlier macOS versions are unsupported.

Open **Terminal** using Spotlight (⌘ Space). If you haven't installed Apple's Command Line Tools, run this once and finish the installer before continuing.

```bash
xcode-select --install
```

If macOS says they're already installed, continue. You need a current toolchain with the macOS 26 SDK. You can check it with `xcrun --sdk macosx --show-sdk-version`. If it prints a version below 26, update the tools in **System Settings → General → Software Update**.

### 2. Download, build and open

For your **first install**, paste this whole block into Terminal. It creates `~/Jarvis` and builds the app on your Mac. The [build script](build.sh) replaces any existing `/Applications/Jarvis.app`. If you already have this project, use [Update Jarvis](#update-jarvis) instead.

```bash
git clone https://github.com/Kavya-Jain-coder/Jarvis_for_everything.git "$HOME/Jarvis" &&
cd "$HOME/Jarvis" &&
./build.sh install &&
open /Applications/Jarvis.app
```

Look for `Installed /Applications/Jarvis.app` in Terminal. Keep the `Jarvis` folder for updates. The app can speak using a built-in macOS voice. [Kokoro](docs/guide.md#optional-kokoro-voice) is an optional voice download.

### 3. Choose your permissions

Jarvis may ask for access on first launch. **You can skip these prompts for the first typed test.** Enable only what you want in **System Settings → Privacy & Security**.

| Permission | When you need it |
| --- | --- |
| Microphone | Speaking to Jarvis. macOS may download speech recognition files the first time. |
| Accessibility | Reading controls in other apps, clicking, typing and pressing keys. |
| Screen & System Audio Recording | Letting Jarvis inspect a screenshot when it can't read a window directly. Reopen Jarvis if macOS asks. |
| Calendar, Reminders or Automation | Specific tasks like reading your schedule or controlling another app. |

> [!IMPORTANT]
> **Wake on “Jarvis”** is on by default. Turn it off in Jarvis Settings for push-to-talk. When using cloud AI, requests and tool results can include window text, files or screenshots. Close sensitive windows before asking about your screen. Review the recipient and message before approving a send. [Read about privacy and controls](docs/guide.md#privacy-and-controls).

## Your first command

1. Right-click the floating icon and select **Open Jarvis**. You can also choose **Show Jarvis** from the menu bar.
2. When Jarvis asks what to call you, type a name and press Return.
3. Type **What time is it?** and press Return. You should see the current time. This works without an AI account.
4. With microphone access enabled, click the icon or press **Control + Option + J** and say **“Time kya hai?”**. With wake listening on, try **“Jarvis, Notes kholo.”**

**To interrupt a task**, press **Control + Option + Period** or say **“Jarvis, stop.”** An action already handed to macOS can still finish.

## Add AI

You can skip this section for [saved routines](#study-time) and built-in commands. Jarvis defaults to Claude Code for other questions. If you don't use Claude Code, right-click the floating icon and choose **AI Service…** or open **Settings → Mac → Thinks with → Change**.

| What you want | Choose |
| --- | --- |
| Chat on your Mac without an API key | [Ollama](#local-chat-with-ollama) |
| Use a cloud model for chat and Mac tasks | [Groq](#cloud-ai-with-groq) |
| Chat locally and use Groq for more complex tasks | [Automatic AI switching](#automatic-ai-switching) |
| Use an existing Claude Code login, another provider or your own endpoint | [Other services](docs/guide.md#other-services) |

### Local chat with Ollama

1. Install and open [Ollama for macOS](https://ollama.com/download/mac). Keep it running.
2. In Terminal, download a small model suitable for trying on an 8 GB Mac.

```bash
ollama pull qwen3:1.7b
```

3. In **AI Service…**, choose **Ollama, on this Mac (no key)**. Keep the default address, click **Find models**, select `qwen3:1.7b` and click **Use This**.
4. Try **“Explain recursion in two sentences.”** Small models can struggle with multi-step actions. Web searches and weather still use the internet.

### Cloud AI with Groq

1. Create [your own Groq API key](https://console.groq.com/keys). Enter it only in the Jarvis **AI Service…** dialog after selecting **Groq**. Keep it out of GitHub and group chats.
2. Click **Find models**. Choose a model that supports tool calling and, for screenshots, vision. Click **Use This**.
3. Try **“Explain binary search with an example.”** Your provider's quotas and pricing apply. One task may use several API requests.

### Automatic AI switching

Complete both setups above, leaving **Groq** selected. In **Settings → Mac**, turn on **Automatic AI switching**. Leave **Deep** off for ordinary chat. Changing modes starts a new conversation.

| Try this | Expected route |
| --- | --- |
| “Open Notes” | Built-in command on the Mac |
| “Explain recursion in Hindi” | Ollama on the Mac |
| “Check my calendar” | Groq, with calendar access |
| “What's on my screen?” | Groq, with any window text or screenshot needed for the request |

The full window shows which route was selected. Routing uses keyword rules and can make mistakes. **Attachments and Deep questions go to Groq.** Type `Local:` before sensitive text or say “Ask locally” to force local chat. Remove attachments first. Use `Groq:` or “Ask Groq” to request the cloud model. [How switching handles data](docs/guide.md#automatic-mode).

## Study time

Go to **Settings → Voice routines → + New routine**. Name it **Study time** and paste these three lines into **Steps**.

```text
Open Notes
Volume 25
Timer 25 min
```

Click **Save**, then **Run**, or say **“Jarvis, Study time routine chalao.”** Jarvis opens Notes, sets the volume to 25% and starts a timer. [All supported steps and shortcuts](docs/guide.md#voice-routines).

## Update Jarvis

Right-click the icon and choose **Quit Jarvis**. Closing the window leaves the app running. If you used the install commands above, run this in Terminal.

```bash
cd "$HOME/Jarvis" &&
git pull --ff-only &&
./build.sh install &&
open /Applications/Jarvis.app
```

You may need to grant permissions again after rebuilding. If Git reports conflicting local changes, save your work before updating.

## Troubleshooting

| What you see | What to try |
| --- | --- |
| `destination path ... already exists` | If it's your Jarvis checkout, use [Update Jarvis](#update-jarvis). Keep any unrelated folder intact. |
| `xcrun` or SDK errors | Finish the Command Line Tools installer and check the SDK version in step 1. |
| Can't write to `/Applications` | From `~/Jarvis`, run `./build.sh && open build/Jarvis.app` to run a local copy instead. |
| No window appears | Choose **Show Jarvis** from the menu bar. Look for the floating icon. |
| Jarvis asks for Claude Code | Choose Ollama or Groq under **AI Service…** for AI questions. |
| Ollama doesn't answer | Open Ollama, run `ollama list` and check for `qwen3:1.7b`. Reopen Terminal if the `ollama` command is missing. |
| Automatic switching is disabled | Select **Groq**, choose a model and click **Use This** first. |
| Voice, typing or screen access stopped working | Check **Settings → Mac** in Jarvis, then re-enable the relevant macOS permission and reopen the app. |

[More help and diagnostics](docs/guide.md#diagnostics) · [Uninstall](docs/guide.md#uninstall) · [Report a problem](https://github.com/Kavya-Jain-coder/Jarvis_for_everything/issues)

When reporting a problem, include your chip, macOS version, the step that failed and the first error line. Redact keys, private file paths and personal information.

## Credits

Kokoro-82M, sherpa-onnx, ONNX Runtime, eSpeak NG, Silero VAD, marked, DOMPurify, KaTeX and [Open-Meteo](https://open-meteo.com). [Component licenses](docs/guide.md#credits) · [Project layout](docs/guide.md#project-layout).
