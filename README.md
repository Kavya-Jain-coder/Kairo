# Kairo for Mac

Ask **“Kya time ho raha hai?”**, open Notes or start a 25-minute study session. Kairo handles commands in English, Hindi and Hinglish. Type in its window or press **Control + Option + K** to speak from another app.

**Apple silicon · macOS 26 or later · No API key needed for built-in commands and routines**

[Install](#install-kairo) · [Try it](#your-first-command) · [Beta check](#beta-check) · [Workspaces](#save-a-workspace) · [Add AI](#add-ai) · [Study routine](#study-time) · [Troubleshooting](#troubleshooting) · [Developer guide](docs/guide.md)

![Kairo’s assistant window with Commands, Workspaces, Voice routines and Memory in the sidebar](docs/assistant.jpg)

*Interface preview with a sample greeting and simulated Mac readings.*

## Install Kairo

### Check your Mac

Choose **Apple menu → About This Mac**. Look for an **Apple M-series chip** and **macOS 26 or newer**. Intel Macs and earlier macOS versions are unsupported.

### Free setup for a first install

Start here if someone sent you this repository. You need a Mac where you can install apps in **Applications**. Kairo compiles locally with Apple's free tools. The project includes prebuilt speech libraries. Only run setup from a source you trust.

**1. Install Apple’s tools.** Open Terminal using Spotlight (⌘ Space). Run this once and finish the installer. If the tools are already installed, continue.

```bash
xcode-select --install
```

**2. Pick one setup method.** The GitHub option works directly from this repository. You can skip it if you have the source kit.

**From GitHub** · Paste this whole block. It saves a copy in `~/Kairo` for later updates.

```bash
git clone https://github.com/Kavya-Jain-coder/Kairo.git "$HOME/Kairo" &&
cd "$HOME/Kairo" &&
bash setup.sh
```

**From a [source release](https://github.com/Kavya-Jain-coder/Kairo/releases)** · Choose an asset ending in **-Source.zip** when available. Compare its SHA-256 with the release notes before extracting. Open **Start Here.html** in the extracted folder. If you have a **-Source.dmg**, mount it first. Use only the matching command.

| Where the files are | Run in Terminal |
| --- | --- |
| Extracted ZIP in Downloads | `cd "$HOME/Downloads/Kairo-Setup" && bash setup.sh` |
| Mounted source DMG | `cd "/Volumes/Kairo Setup" && bash setup.sh` |

**3. Wait for Kairo to open.** Look for `Installed /Applications/Kairo.app`. Eject the disk if you used one. Choose a language in **Quick start** and [try the clock](#your-first-command). The example needs no extra permissions. The free setup uses the macOS voice and skips the optional [Kokoro download](docs/guide.md#optional-kokoro-voice).

Setup checks the OS, SDK and bundled dependencies. It stops if Kairo is already installed. For an existing copy, see [Update Kairo](#update-kairo). If macOS blocks a file, stop and confirm its source. Keep Gatekeeper enabled.

### Install a published DMG

A **-Source.dmg** contains the free setup above. Only use drag and drop if the [release](https://github.com/Kavya-Jain-coder/Kairo/releases) explicitly identifies a signed and notarized **-arm64.dmg**. Availability depends on Apple Developer ID signing.

1. Open the verified disk image. Drag **Kairo** onto **Applications** and wait for the copy to finish.
2. Eject it and open **Kairo** from Applications. If macOS cannot verify the developer, stop and check the release with the maintainer.

### Build from source

For a test build with no installation, run `bash setup.sh check` in the project folder. Developers can also [build app and probe variants](docs/guide.md#project-layout).

### Choose your permissions

A fresh installation starts with wake listening and follow-ups off. Choose **Settings → Mac** for individual controls. Review or revoke grants in **System Settings → Privacy & Security**.

| Permission | When you need it |
| --- | --- |
| Microphone | Speaking to Kairo. macOS may download speech recognition files the first time. |
| Accessibility | Reading controls, clicking, typing, moving windows and optionally finding the current document path. |
| Screen & System Audio Recording | Letting Kairo inspect a screenshot when it can't read a window directly. Reopen Kairo if macOS asks. |
| Calendar, Reminders or Automation | Specific tasks like reading your schedule, controlling another app or importing Chrome tabs. |

> [!IMPORTANT]
> Enable **Wake on “Kairo”** only if you want the microphone to stay on while your Mac is unlocked. Upgrading keeps saved listening preferences. When using cloud AI, requests and tool results can include window text, files or screenshots. Close sensitive windows before asking about your screen. Review the recipient and message before approving a send. [Read about privacy and controls](docs/guide.md#privacy-and-controls).

### Approving a request

Check the label above the request. On a voice-enabled card, **“Yes, go ahead”**, **“Haan ji kar do”** and **“हाँ जी कर दीजिए”** allow one use. **“No”**, **“करो मत”** and **“Nahi abhi rehne do”** decline. **“Yes, but let me read it first”** leaves the card open. On cards marked **Approve on screen only**, use the buttons. Say **“Kairo, stop”** to cancel and give a corrected instruction. For long messages, choose **Review** on the widget and scroll through the entire draft.

**Sending a message** starts with an exact contact check. If two visible contacts share a name, give Kairo a unique full name or address in a new request. If the app only shows a name, check the contact in the app and approve the draft on screen. Sending needs a separate confirmation. If you cannot tell the contacts apart, choose **Not now**.

**This task** lets Kairo continue reading the displayed file version or clipboard item until the request ends. After Kairo reads outside content, check any proposed next action against what you asked for. [See permission and verification details](docs/guide.md#privacy-and-controls).

## Your first command

1. In **Quick start**, choose **English**, **हिन्दी** or **Hinglish**, then click the highlighted time question. Compare the answer with the menu bar clock. This example reads the clock directly and leaves your reply language unchanged.
2. To try your own wording, type **Kya time ho raha hai?** and press Return. The suggestions above the input fill in a question for you to edit.
3. For voice, press **Control + Option + K** and allow microphone access if prompted. Wait for **Listening**, then say **“Time kya hai?”** Try **“Kairo, Notes kholo”** after enabling wake listening.
4. To reopen the guide, choose **Show Kairo** from the menu bar, then **Settings → Quick start**. Set an optional name with **Call me**. The settings button is next to Send.

**Explore 32 commands.** Open **Commands** in the sidebar or use the books icon next to the message box in a narrow window. Choose **Hinglish** and search for **समय**. Select **Time kya hai?** to put it in the message box. Edit it or press Return to ask. If you already have a draft, you can browse without changing it.

**Check what Kairo heard.** Go to **Commands → Practice**, type **Notes kholo** and click **Check**. To compare a spoken version, choose **Record for 5 seconds** and wait for **Speak now**. Kairo shows the final words and compares the built-in meanings without opening Notes. Practice pauses wake listening. Close it to return to your previous setting. [Voice practice and privacy](docs/guide.md#voice-practice)

**Check real tasks.** In **Settings → Live voice check**, select **Start live check**. Use Talk to ask the time in your own words. Tap **Worked** or **Missed** above the message box, then select **Live → Finish check** to review results. Real commands run with your usual permissions and AI settings. The optional check adds no recording or transcript storage. It ends after 10 minutes or 20 attempts. [What the numbers mean](docs/guide.md#live-voice-check)

**Prefer the full window?** Turn on **Settings → Hands-free → Show window on launch**. Kairo will open its window next time you launch the app yourself. Automatic login stays in the background. Use **Shift + Command + P** to switch between pocket and full size.

**A still floating icon is normal.** Its animation pauses after 15 seconds at rest. Wake listening follows your settings. Say “Kairo, kya time ho raha hai?” in one go, or say “Kairo” and wait for the cue before continuing.

**To keep talking**, turn on **Settings → Hands-free → Keep listening after each answer**. When you see **Listening · No wake word**, say the next command directly. You have 20 seconds by default after each successful spoken turn. Say **“stop listening”** to end follow-ups.

Try **“Kairo, Calculator start kar dena”** followed by **“Usko close karo.”** Check the app name on the confirmation card. Say **“No”** to leave it open. After an AI answer, try **“Hindi mein samjhao”**, **“Ek aur example de sakte ho?”** or **“आगे समझाते रहो”**. Choose a default language in **Settings → Replies**. [How follow-ups and memory work](docs/guide.md#conversation-context).

**To interrupt a task**, press **Control + Option + Period** or say **“Kairo, stop.”** An action already handed to macOS can still finish.

Kairo also recognizes common commands in Devanagari, including **“समय बताओ”**, **“क्रोम खोलो”** and **“नया टैब खोलो”**. Speech recognition depends on your Mac’s installed languages. The [voice and performance guide](Benchmarks/README.md) covers the original 300 regression examples, a [90-phrase challenge](Benchmarks/README.md#phase-8-challenge) and [voice tests in your own words](Benchmarks/README.md#your-own-words). The challenge matched 46/90 before tuning, 59/90 in Phase 8, 81/90 in Phase 13 and 90/90 in Phase 15. These are known written examples used during development. Microphone accuracy and task completion need separate testing.

The [120 routing checks](Benchmarks/README.md#phase-16-routing-check) matched 91/120 on the first run, 111/120 in Phase 16 and 120/120 in Phase 18. These are repeated written tests. [Recheck 12 fixed phrases](Benchmarks/README.md#phase-18-voice-recheck) to measure how your Mac hears the latest commands and safety examples. To [compare typing with your own voice](Benchmarks/README.md#compare-typing-with-your-own-voice), quit Kairo and run `./Benchmarks/run.sh pair mix quiet` in the repository. The benchmark cannot perform Mac actions.

### Save a workspace

1. Open Calculator and TextEdit. Press **Control + Option + K** and say **“Save workspace Coding”**. With wake listening enabled, you can also say **“Kairo, save my current workspace as Coding”**. To type a name instead, open **Settings → Workspaces**.
2. Keep just those two apps checked. Choose **Save selected**. Quit Calculator.
3. Say **“Kairo, resume my Coding workspace”** or **“Coding workspace kholo”**. Review the list and choose **Resume selected**. Calculator should reopen.

App lists work without an AI key or extra permissions. Optionally include window positions, supported documents and web links. Kairo stores these lists unencrypted on your Mac. Review private paths and links before saving. [Limits, permissions and removal](docs/guide.md#workspaces).

### Teach Kairo a preference

Open **Settings → Personal memory**, or try this short conversation by typing or speaking. No AI account is needed.

1. Say **“Use Safari as my browser.”** Check the app and click **Allow once**. This sets a Kairo preference. Your Mac’s default browser stays the same.
2. To change your mind, say **“Actually, use Chrome instead”** as the very next request within a minute. Compare both choices and click **Not now** to keep Safari.
3. Say **“Mera browser kholo”** or **“Open my browser.”** Kairo looks for your chosen app on this Mac.
4. Try **“Remember my project as Kairo”** and **“Recall my project.”** Use **“Actually, my project is Atlas”** to propose a correction. Edit or forget the entry in Settings.

Kairo saves these personal entries locally and leaves them out of AI prompts. Anyone using your unlocked assistant can ask for a saved value. Keep secrets out. The separate **AI chat memories** section shows notes that can be shared in manual mode. [Details and supported apps](docs/guide.md#personal-memory).

### Dictate a line

Click in a new TextEdit document. Say **“Kairo, type the words do not disturb”** and check the app and the exact words on screen. Choose **Allow once** to insert the text. Kairo leaves Return to you.

For a message, open the intended chat and select its empty message field. Try **“Message Sam saying I can't come today”** or **“Riya ko message bhejo ki main nahi aaunga”** with the contact’s exact displayed name. Review the recipient and draft before typing, then separately decide whether to send. To test safely, choose **Not now** on the first card.

[Supported phrases, approval steps and privacy](docs/guide.md#dictation-and-messages)

### Choose where to search

| Try this | What happens |
| --- | --- |
| “Search my Downloads for budget” | Review the folder and name, then select **Allow once**. Kairo checks filenames locally. |
| “Find all PDFs in Downloads” | After approval, matches the .pdf extension, including .PDF. A text file named PDF-guide.txt stays out. |
| “Downloads mein latest 3 PDFs dikhao” | Shows up to three PDFs, most recently modified first. |
| “Find my invoices in Downloads” | Reviews a filename search for “invoice”. Use “Find named my invoices in Downloads” to keep those exact words. |
| “Show the latest PDF file in Finder” | Reviews a search for the most recently modified PDF across Downloads, Documents and Desktop. |
| “Doosri file Finder mein dikhao” | As your next command, selects result 2 in Finder after a separate on-screen review. |
| “Doosri file ka path copy karo” | After a search, review the full path for result 2 before replacing your clipboard. |
| “Nahi, teesri wali” | Switches a pending Finder or full-path review to result 3. Check the new path before approving. |
| “Uska path copy karo” | Refers to the only result of a complete search or the file you just approved for Finder. |
| “Find PDFs modified today in Documents” | Uses the local calendar day shown on the review card. |
| “Find the oldest 2 PDFs named invoice in Downloads” | Matches PDF filenames containing “invoice” and sorts by modification time. |
| “Desktop mein invoice search karo” | Searches Desktop after the same on-screen approval. |
| “Search Finder for notes” | Checks Downloads, Documents and Desktop only. |
| “Search for scholarships” | Kairo asks where to search. Repeat the full request with a destination. |
| “Search Google for scholarships” | Sends the search to Google in your browser. |
| “Search Google for why my Mac is not charging” | Review the question on screen before sending it to Google. |

After a search, click **Show in Finder** or say “Show result 2 in Finder” within two minutes, before another command. Check the path and choose **Allow once**. Kairo asks Finder to select the file. Finder may display a preview depending on your settings.

For a single file, use **Copy full path** or say “Copy path for result 2”. The review shows the exact text, which may include your Mac username. **Allow once** writes the path to this Mac’s clipboard. Other apps may read it. **Copy all relative paths** copies the displayed list immediately.

**Picked the wrong file?** Before approving, choose a different number under **Change result**, type “Result 3”, or press **Control + Option + K** and say “Nahi, teesri wali” when listening starts. Kairo shows the new path for the same action. Choose **Allow once** on the new card or say “No” to cancel.

The built-in filename search works without an AI service. Inbox and calendar searches are unsupported in this path. [Search scope and privacy](docs/guide.md#searching-by-name)

### Check where a command goes

- **Private commands** such as “Just remember that my project is Pine” and “Please, message Sam saying I’ll be late” go to a local review. Check the exact text before approving. For a dry run, open **Commands → Practice** and use sample data.
- **WhatsApp drafts** such as “WhatsApp Sam saying Meet at gate four” and “Sam ko WhatsApp pe bhejo ki main late hoon” use the local message review. Select the WhatsApp Mac app first. A reminder to message someone stays local and asks you to use Reminders. It creates no reminder or draft.
- **Playback** requires a clear destination for a named item. “Play music” controls playback on your Mac. “Play rain sounds on YouTube” sends a query to YouTube. A request for a private recording or a Spotify playlist stays on the Mac and prompts you to use its app.
- **App names** such as “Open Find My”, “Open Google Photos” and “Open Google Translate” require the matching installed app. When Kairo cannot find it, it explains what happened.

These protections cover recognized commands. Unfamiliar phrasing can still reach your configured AI service. [See examples and limits](docs/guide.md#playback-and-app-names).

## Add AI

You can skip this section for [saved routines](#study-time) and built-in commands. Kairo defaults to Claude Code for other questions. If you don't use Claude Code, right-click the floating icon and choose **AI Service…** or open **Settings → Mac → Thinks with → Change**.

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

1. Create [your own Groq API key](https://console.groq.com/keys). Enter it only in the Kairo **AI Service…** dialog after selecting **Groq**. Keep it out of GitHub and group chats.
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

The full window shows which route was selected. Routing uses keyword rules and can make mistakes. **Attachments and Deep questions normally go to Groq.** Recognized searches and dictation are checked first, including in manual mode. Type `Local:` before sensitive text or say “Ask locally” to force local chat. Remove attachments first. Use `Groq:` or “Ask Groq” to request the cloud model. [How switching handles data](docs/guide.md#automatic-mode).

## Meeting notes

Say **“Kairo, meeting notes”** or choose **Meeting notes** in the full window. Paste notes, dictate a short message or bring in a transcript from **Study files → Draft from files**.

> Decision: Run a small campus pilot.
>
> Maya will prepare the demo by Friday.
>
> Action: Test offline mode | Owner: Dev
>
> Question: Which lab is available?

Choose **Review facts**. Dev’s deadline stays blank until you supply it. Check the original lines, then create minutes, a team update, email, chat or support reply. Choose **Speak edit** and try “Replace Maya with Riya”. Compare the revisions or undo the edit.

The local editor works without an AI service. It uses templates and keeps unmatched wording in the original language. It never starts a meeting recording or sends a message. [Learn about selection, privacy and insertion](docs/guide.md#meeting-notes-and-drafts).

## Study files

Say **“Study mode”** or choose **Study files** in the full window. You can also use **Study these files** on recent search results. Check up to four PDF, PowerPoint (.pptx), Markdown or text files in the order you want to compare them, then choose **Read on this Mac**.

> Compare these two syllabi. Show changed deadlines with page numbers, then quiz me on the chapters they share.

Try that request from chat to put deadlines first and get **Quiz on shared chapters**. Open a citation to check the extracted text. In **Ask**, try “Doosre PDF ka page 2 dikhao”. For job applications, select your CV in **Compare** to check which skills from the listings appear in it.

Comparison, passage search, revision and fill-in-the-blank quizzes work locally without a model. Matching uses keywords and can miss changes. Optional model requests require a separate preview and one-time approval. [See file limits, privacy and examples](docs/guide.md#document-study).

## Run a task across apps

Try **“Open Calculator, then timer 15 min”** without an attachment. Kairo shows the steps first. To test the controls without starting a timer, choose **Skip** beside the timer and then **Resume**. Only Calculator should open.

For a longer task, save a workspace named Coding and put a sample file named project-brief.txt in Downloads. Say or type

> Coding workspace kholo, Downloads mein latest brief Finder mein dikhao aur uske baad 45 minute ka timer lagao.

Review the plan, choose which workspace items to restore and approve the folder search. Pick a file, then choose **Show in Finder**. Check the selection and return to Kairo. **Selection correct · continue** releases the timer. If the file is missing, Kairo holds the timer and keeps the completed workspace step.

[Local task plans](docs/guide.md#local-task-plans) work without a model or API key. They support up to six steps with separate reviews for workspace items and file searches.

## Study time

Go to **Settings → Voice routines → + New routine**. Name it **Study time** and paste these three lines into **Steps**.

```text
Open Notes
Volume 25
Timer 25 min
```

Click **Save**, then **Run**, or say **“Kairo, Study time routine chalao.”** Kairo opens Notes, sets the volume to 25% and starts a timer. [All supported steps and shortcuts](docs/guide.md#voice-routines).

If you save a routine named **Do Not Disturb**, you can use its **Run** button or say **“Kairo, run routine Do Not Disturb.”** The spoken request shows the saved steps for one-time review. The name alone does not change macOS Focus.

## Update Kairo

Right-click the icon and choose **Quit Kairo**. Closing the window leaves the app running. For a signed app installed by drag and drop, download the next verified DMG, drag Kairo into Applications and confirm **Replace**. Reopen Kairo and check your permissions. Switching signing identities can trigger new permission prompts.

If you installed from a source ZIP or source DMG, keep your settings and move the old app to the Trash before running the new setup. Keep the previous copy until the update works. macOS may ask for permissions again.

For a Git clone, run this in Terminal.

```bash
cd "$HOME/Kairo" &&
git pull --ff-only &&
./build.sh install &&
open /Applications/Kairo.app
```

You may need to grant permissions again after rebuilding. If Git reports conflicting local changes, save your work before updating.

## Troubleshooting

| What you see | What to try |
| --- | --- |
| `destination path ... already exists` | If it's your Kairo checkout, use [Update Kairo](#update-kairo). Keep any unrelated folder intact. |
| `xcrun` or SDK errors | Finish the Command Line Tools installer and check the SDK version in step 1. |
| Can't write to `/Applications` | From `~/Kairo`, run `./build.sh && open build/Kairo.app` to run a local copy instead. |
| No window appears | Choose **Show Kairo** from the menu bar. For future launches, enable **Settings → Hands-free → Show window on launch**. |
| Kairo asks for Claude Code | Choose Ollama or Groq under **AI Service…** for AI questions. |
| Ollama doesn't answer | Open Ollama and run `ollama list`. If the local chat model is missing, run `ollama pull qwen3:1.7b`. For a timeout, wait for the model to load and try a shorter question. Failed local chats are never retried on Groq. |
| Voice is off | Press **Control + Option + K**. If you previously denied access, use **Microphone settings** to review the permission. Typing still works. |
| Automatic switching is disabled | Select **Groq**, choose a model and click **Use This** first. |
| Voice, typing or screen access stopped working | Check **Settings → Mac** in Kairo, then re-enable the relevant macOS permission and reopen the app. |

[More help and diagnostics](docs/guide.md#diagnostics) · [Uninstall](docs/guide.md#uninstall) · [Report a problem](https://github.com/Kavya-Jain-coder/Kairo/issues)

When reporting a problem, include your chip, macOS version, the step that failed and the first error line. Redact keys, private file paths and personal information.

## Beta check

**Trying Kairo yourself?** Open **Settings → Beta check** to review microphone access, spoken answers and hands-free settings. Open **Kairo-Pilot.html** from the matching beta kit and choose **Run solo check**. Pick **Skip all voice tasks** to check typing and command drafts privately. Solo results stay in the page.

**New tester?** Use a trusted **-Beta.zip** for a first install. Extract it in Downloads, open **Kairo-Setup → Start Here.html** and follow the instructions. Apple’s tools compile the app locally. This free beta has no Apple notarization. Leave Gatekeeper enabled. Use a clean account with AI services signed out.

**Hosting a session?** The [offline guide](Pilot/README.md) covers two typing tasks and nine optional voice tasks. Start with two volunteers. Share codes privately, agree a deletion date and collect only reports people choose to share. Open **Group results** to review attempts, skips and safety flags. Keep raw JSON, recordings, screenshots and private details out of GitHub and group chats.

## Packaging Kairo

Maintainers can [create the free source kits, prepare a GitHub draft, or sign and notarize a release](docs/release.md). A preview is for testing on the build Mac only.

## Credits

Kokoro-82M, sherpa-onnx, ONNX Runtime, eSpeak NG, Silero VAD, marked, DOMPurify, KaTeX and [Open-Meteo](https://open-meteo.com). [Component licenses](docs/guide.md#credits) · [Project layout](docs/guide.md#project-layout).
