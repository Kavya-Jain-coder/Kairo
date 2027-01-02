# Using and developing Kairo

[Install and try Kairo](../README.md#install-kairo) · [AI setup](../README.md#add-ai) · [Troubleshooting](../README.md#troubleshooting)

## First session

Open **Quick start** on a new installation or choose **Settings → Quick start** later. Select a language and click the clock question. Kairo reads the system clock locally. The button does not send chat text, call a model, request a permission or change the default reply language. The regular message box sends what you type when you press Return. Use **Settings → Call me** if you want a personalized greeting.

**Start typing** and Escape leave the guide. **Voice settings** opens the hands-free controls without granting access. The guide also yields to an incoming approval, an attachment or a new request. Finish a request or remove attachments before reopening it.

Wake and follow-up listening are off on fresh installations. Press **Control + Option + K** to try one voice command. If microphone access was denied, open **System Settings → Privacy & Security → Microphone** and enable Kairo. Restart it if macOS asks. Accessibility and screen recording are separate choices. Enabling one does not request the other.

A failed automatic local chat stays local. For a connection error, start Ollama. For a missing model, run `ollama pull qwen3:1.7b`. After a timeout, wait for the model to load. **AI settings** lets you inspect the selected service before sending a new question.

## Find a command

In a wide window, use **Assistant** for the main view or **Conversation** to revisit an exchange. **Workspaces**, **Voice routines** and **Memory** open the same controls you can reach in Settings. **Voice settings** shows the current microphone or wake-word status.

Open **Commands** in the sidebar. In a smaller window, use the books icon beside the message box. Search by category or by words in English, Hindi or Hinglish. The language buttons change the examples you see. For instance, choose **English** and search for **नोट्स** to find **Open Notes**.

- Select a phrase to copy it into the empty message box. Edit it, then use Return or Send when ready. Normal permission checks apply.
- Search and browsing stay inside Kairo. With a draft open, you can browse and press Escape to go back. Finish the draft or clear it before choosing a command.
- Attachments, listening and active requests temporarily disable insertion. Incoming approval and workspace reviews take precedence over the command list.

## Voice practice

If Kairo understands a typed phrase but seems to miss it out loud, compare the two in **Commands → Practice**. In a small window, open Commands with the books icon. The practice sheet keeps your existing chat draft separate.

1. Finish any ongoing task or review. Pick a language in Commands to change the two example buttons. Open **Practice** and wait for **Wake paused**.
2. Type **Kya time ho rha h** and press Return or choose **Check**. You should see **Read time**. Try **Save my current workspace as Coding** for a workspace example. No app, file or workspace is opened or saved.
3. To try speech, use a quiet room and record only yourself. Stick to sample phrases. If needed, first turn on microphone access in **Settings → Mac**. Choose **Record for 5 seconds**. The first time, Apple may need to download language files. Wait for **Speak now** and say the phrase once. The five seconds include silence. The selected command language does not change the Mac's speech recognizer.
4. Read the final words and meaning. If the words differ, check Sound → Input and try again. If the words are right but the meaning is wrong, try a shorter command from the library. If a refusal or stop is missed, keep testing in Practice. Do not rely on live voice for that action.
5. **Clear** removes both examples. **Cancel recording** discards the take. Press Escape or close the sheet to clear the session and return to your previous wake setting. Moving focus to another window cancels an active take. Locking or hiding the window ends practice.

Practice uses a fixed recording window and the same on-device speech engine as Kairo. It does not exercise live wake timing, turn detection, speech output, app availability or control. It recognizes a subset of built-in meanings. A matching result says nothing about whether a task will finish. The app does not run these commands, approve requests, contact an AI provider or add practice words to history or beta reports. It keeps the current take in memory and displays words on screen. Practice and the separate volunteer form are independent.

## Live voice check

**Date check.** Ask “What’s the date of today?” or “Aaj ki date kya hai?” with no attachment or model prefix. Kairo reads the date and year from the Mac in its local time zone. Compare the answer with the date in System Settings → General → Date & Time. Practice shows **Read date** for these questions. Questions about events, documents or other time zones use separate routing.

Use this for a short personal trial on your Mac. It observes normal commands while you use Kairo. **Real actions can run and requests can reach your configured AI service.** Start with the built-in clock. Use **Commands → Practice** for an isolated preview before trying an unfamiliar command.

1. Allow the microphone in **Settings → Mac** if needed. Finish the current conversation turn and remove attachments. Open **Settings → Live voice check** and click **Start live check**. This leaves microphone, wake and follow-up preferences unchanged.
2. Press **Control + Option + K**. When Listening appears, ask the time naturally. Check the answer against your clock. If you expect speech, also listen for the first reply. Mark **Worked** only if the result met your goal. Otherwise choose **Missed**. A reply alone never earns a success.
3. Try the date in a different language. If follow-ups are enabled, speak while **Listening · No wake word** is visible. With wake listening enabled, try a question beginning with “Kairo” after the follow-up window closes.
4. Choose **False wake** on a wake attempt if you did not call Kairo. If you did call Kairo and nothing appeared, choose **Live → Log missed wake** once, after waiting for any delayed result. Do this only when wake listening was available and there is no existing row for that attempt. An empty attempt can be marked **Missed** directly.
5. Select **Live** to review the latest attempt first. You can change a rating, select it again to undo, or remove a manually logged missed wake. **Finish check** stops measurement and lets any active command continue. Use the usual Stop control to interrupt a command. The check finishes automatically after 10 minutes or 20 attempts. A running twentieth attempt can finish within the time limit.

**Reading the results**

- Worked divided by Worked plus Missed is your own task score. Manual missed wakes count as misses. Unrated attempts and false wakes stay outside the denominator. The breakdown separates Talk, Wake and Follow-up. False wakes are a count you marked, with no estimate of wake accuracy per hour.
- Median turn time covers processing from an accepted command to an ordinary turn end, including any time waiting on review. It excludes recognition before acceptance and does not wait for speech playback to finish. Issues, interruptions, unfinished turns, empty attempts and marked false wakes are excluded. An ended turn may still be rated Missed.
- If the AI returns no answer and no tool reports success, Kairo warns you to check the app before repeating an action. The turn appears as **Issue** and stays out of the median. Kairo does not retry or start a follow-up window. A successful action alone can finish a turn.
- Typing, practice, approval replies, quiet follow-up timeouts and ignored background speech are outside this check. A Talk or Wake attempt without a submitted command can appear as **No command**. A stopped check cannot capture later results.
- The check holds only session counters, sources, turn status, timers and your ratings in memory. It adds no audio capture, transcript storage, upload or export. Normal conversation history and AI handling still apply. **Clear results**, New Conversation, screen lock, an interface reload or quitting clears the check. Hiding the window leaves it running. A personal run cannot establish reliability for other speakers.

## Choose what opens at launch

The first manual launch opens **Quick start**. Later launches can start with just the floating icon. To see the window as well, choose **Show Kairo** in the menu bar and enable **Settings → Hands-free → Show window on launch**. Quit and open Kairo again to test it. With the floating icon off, manual launches always show a window. Automatic launch at login stays in the background. Your listening preferences are independent of this choice.

## Everyday controls

| Action | How |
| --- | --- |
| Talk | Click the floating icon, press **Control + Option + K**, or say “Kairo” when wake listening is on. |
| Type | Hover over the icon and choose **Type**. In the full window, Return sends and Shift + Return adds a line. |
| Move the icon | Drag it. Right-click for settings, AI service, voice controls and quit. |
| Interrupt a task | Press **Control + Option + Period** from any app. In the full window you can also use Escape or Command + Period. |
| Ask about a document | Drop a file into the full window or paste a screenshot. Check the selected AI service first. |
| Switch window size | Shift + Command + P |
| New conversation | Command + N |
| Show or hide answers | Command + L |
| Settings | Command + Comma |

With **Wake on Kairo** enabled, say the name and request together, for example “Kairo, kya time ho raha hai?” When waiting in the background, Kairo checks the final recognition result before accepting the request. If you say only “Kairo”, wait for the cue and then ask your question. **Control + Option + K** still lets you speak without a wake word.

If audio overlaps a spoken reply, the speaker may stop early. A revised transcript that loses the wake word cannot submit the request. If Kairo hears a call after another sentence, it discards the mixed audio and listens for a fresh question. When the active microphone changes, repeat an interrupted request on the new input.

The floating icon becomes still after 15 seconds of settled idle time. Hover over it or press the talk shortcut to see it move again. The orange microphone indicator in macOS shows when the microphone is active.

Under **Settings → Hands-free**, turn on **Keep listening after each answer**. When you see **Listening · No wake word**, give the next command directly. Try “Kairo, Notes kholo”, then “What time is it?” and then “What day is it?” Wait for the listening indicator between steps.

**Follow-up time** gives you 8, 20 (default), or 30 seconds to start speaking. Each successful spoken turn starts a fresh window. A filler like “okay” uses the time left. Say “stop listening” or “bas” to end the conversation. Kairo returns to waiting for its name if **Wake on Kairo** is enabled. Switch both settings off for push-to-talk only.

Follow-ups are separate requests. Kairo still asks for permissions and confirmations, and speech that sounds like a command can reach the selected AI service. Turn follow-ups off in a shared space. If your speakers drown out your voice, use the keyboard shortcut or headphones. With a Bluetooth headset selected, Kairo uses the Mac's built-in microphone to avoid switching the headset to telephone audio quality.

Built-in commands cover common actions such as opening apps, navigating tabs, scrolling, changing volume and telling the time. Try “naya tab”, “peeche jao” or “volume up”. “Kya time ho rha h”, “Kya time ho raha hai?” and “क्या टाइम हो रहा है?” use the Mac clock. Searches and video playback may contact websites even when they skip the AI model.

With a suitable model and permissions, Kairo can read a window, click controls, check a calendar, draft email, read files or run a Shortcut. Review actions in unfamiliar apps. Model accuracy varies by language and task.

## Dictation and messages

Kairo separates an instruction from the words you want to type. Try a non-sensitive example first. Apple Speech can mishear names and negatives, so read the whole preview. Each approval here requires an on-screen choice. A spoken “yes” cannot authorize it.

| Say or type | Expected result |
| --- | --- |
| “Type the words do not disturb” | Preview `do not disturb` for the selected field. |
| “लिखो कि आज छुट्टी नहीं है।” | Preview `आज छुट्टी नहीं है।` |
| “Message Sam saying I can't come today” | Check Sam and preview `I can't come today`. |
| “WhatsApp Sam saying Meet at gate four” | Review Sam and the draft in the WhatsApp Mac app. |
| “Send Sam a WhatsApp saying Meet at gate four” | Same review with the app name after the recipient. |
| “Sam ko WhatsApp pe bhejo ki main late hoon” | Review the draft even when the word “message” is absent. |
| “Send Riya a message saying I will not be late” | Keep `not` in the draft for Riya. |
| “Riya ko message bhejo ki main nahi aaunga” | Keep `main nahi aaunga` in Roman script. |
| “रिया को मैसेज भेजो कि मैं आज नहीं आऊँगा।” | Keep the Hindi message in Devanagari. |
| “Don't message Sam” or “Riya ko message mat bhejo” | Stop without typing or sending. |

**Before trying it live.** Use a made-up name in **Commands → Practice**. The expected label is **Message needs a review**. In a live conversation, leave the first review unapproved if you only want to check recognition. An incomplete request such as “WhatsApp Sam” should ask for clarification. A request such as “Remind me to message Sam at six” stays on this Mac. Kairo asks you to add it in Reminders and creates no reminder, draft or message.

**Typing.** Put the cursor in an editable field such as a blank TextEdit document. Check that you have no text selected, since typing can replace a selection. Kairo requires macOS Accessibility permission and avoids password, terminal and search fields. Choose **Allow once** for this insertion. Kairo leaves Return to you. In a recognized chat composer, typing requires an empty draft and a verified recipient.

If you say “Send a message to Asha”, “Asha ko message kar do” or “आशा को मैसेज भेज दो” without the message itself, Kairo asks you to repeat the complete request locally. Include the recipient and body together on the next try. Kairo does not carry over the recipient from the incomplete request. Other phrasings may still use your configured AI service.

**Messaging.** Select the intended messaging app first. Use the exact name displayed in the chat. A service in a phrase such as “Message Sam on Slack saying I'm late” must match the selected app. For web chat, open the exact conversation and focus its empty message field first. Omit the service name when using a browser.

1. If Kairo needs to find and open a chat, it first asks permission. Searching can share the name with that app. Opening a chat can mark messages as read.
2. Check the conversation in the app and review the full draft. Choose **Not now** to stop before typing. An existing draft or an ambiguous match stops this request. Some apps expose too little information to verify a chat.
3. After typing, review the separate send request. Declining at this point leaves the draft in the app, which might sync it across devices. A send attempt does not guarantee delivery. Check the chat before retrying.

**Limits and privacy.** Use one line of up to 4,000 characters. For typed input, a pair of double quotes can delimit literal text, for example `Type "stop"`. For a correction, cancel and repeat the whole request. Kairo keeps recognized dictation out of AI prompts even in manual mode or with Deep enabled. Remove attachments and omit model prefixes. The request stays visible in the current conversation. Other phrasing can reach the selected AI service, and later screen access can expose visible text. Avoid dictating secrets.

## Searching by name

Try “Search Downloads for invoice”, “Find budget.xlsx in Documents”, “Desktop mein report search karo” or “डाउनलोड्स में रसीद खोजो”. Select **Allow once** on the permission card to search the displayed folders. A spoken “yes” cannot approve this search. macOS may also ask for folder access.

- **Scope.** Choose Downloads, Desktop or Documents. “Search Finder for budget” checks those three folders under your home directory. For a name such as “Project A.pdf”, Kairo looks for the text anywhere in the filename, ignoring case and accents. It skips hidden entries, symlinks, application bundles, package contents and common key files.
- **Possessive wording.** “Find all my PDFs in Downloads” filters by extension. “Find my invoices in Downloads” looks for “invoice” anywhere in a filename. The same singular substring rule applies to receipts, reports, assignments and screenshots after “my”. Use “Find named my invoices in Downloads” to preserve the full phrase. “Show the latest PDF file in Finder” starts a new search. “Show file 2 in Finder” refers to a previous search.
- **Types.** “Find PDF in Downloads”, “Find PDFs in Downloads” and “Find all the PDF files in Downloads” all show the same extension filter. It also recognizes CSV, ZIP, TXT, DOCX, XLSX and PPTX. Check the extension or name on the review card. “All” keeps the same limits.
- **Sort by modification time.** Try “Show me the latest 3 PDFs in Downloads”, “Downloads mein sabse nayi PDF dikhao” or “डाउनलोड्स में सबसे नई तीन पीडीएफ दिखाओ”. The date comes from the file’s last modification, which can be earlier than the download. Choose 1 to 12 matches. With no number, “latest PDF” returns one and “latest PDFs” returns up to 12. “Oldest” reverses the order.
- **Choose a day.** “Find PDFs modified today in Documents”, “Documents mein aaj ki PDFs dhundo” and “डॉक्यूमेंट्स में आज की पीडीएफ खोजो” use your Mac’s local calendar. “Yesterday” or “kal ki” means the previous calendar day. The review specifies the date, which stays fixed if midnight passes while you decide.
- **Combine filters.** “Find the latest 2 PDFs named budget in Downloads” checks the filename for “budget” and the extension for PDF. To search for a literal phrase starting with a filter word, say “Find named latest plan.pdf in Documents”. You can check the interpretation first in **Commands → Practice**.
- **Results.** Kairo speaks a count and shows filenames with their parent folders. Date and sort requests also show modification times. **Copy all relative paths** immediately copies the displayed list as text, one path per line. Names with control characters or backticks use replacement characters. The search reads no file contents and grants no permission to open or share matches.
- **Show one match in Finder.** Click **Show in Finder** beside an eligible result, or make “Show result 2 in Finder”, “Doosri file Finder mein dikhao” or “दूसरी फ़ाइल फाइंडर में दिखाओ” your next command. Use the wake word if follow-up listening has ended. Check the number and path from your home folder. Choose **Allow once** on screen or **Not now**. A voice reply cannot grant access. Kairo requests a selection without opening the file. Finder may show a preview.
- **Copy one full path.** Select **Copy full path** or say “Copy path for result 2”, “Doosri file ka path copy karo” or “दूसरी फ़ाइल का पाथ कॉपी करो”. Review the full path, including your Mac username, then click **Allow once** on screen. Kairo copies the exact path as plain text. It does not open the file, read the clipboard, paste the path, or send the path to an AI service. The copy requests this Mac only. Other apps and clipboard managers on this Mac may still see the path. If the clipboard changes during review, Kairo skips the copy.
- **Change the result before approving.** While reviewing a Finder selection or full path, choose an available number under **Change result** or type “Result 3”. For voice, press **Control + Option + K** if Kairo is not listening. Say “No, the third one”, “Nahi, teesri wali” or “नहीं, तीसरी वाली”. The old card expires immediately. Read the new path and click **Allow once** on the new card. A spoken “yes” cannot approve it. “No” or “Nahi” alone cancels. To switch actions, cancel and search again.
- **Time and clipboard limits.** A correction keeps the original search order. The review expires 90 seconds after it first appeared or two minutes after the results arrived, whichever comes first. Changing the result never restarts either timer. If you copy other text at any point during a full-path review, including before you change your choice, Kairo skips the write.
- **Which file does “it” mean?** “Copy its path” or “Uska path copy karo” works as the next command after a complete search showing exactly one file. With several matches, use a number. If you just approved **Show in Finder**, you can also ask for that file’s path as your very next command. This uses the previously reviewed result even if you change the selection in Finder. A second on-screen approval is required. The original two-minute limit still applies.
- **When to search again.** The selection expires after two minutes, including time on the review card. The next command consumes the list. Reloading, stopping, attaching a file or starting a new chat clears the selection. Old rows remain display-only in history. Names with replaced characters are ineligible. Kairo checks the path, file identity, size and timestamps again after approval. If a check fails, repeat the search.
- **Limits.** A ranked search keeps the best matches across the selected folders. Unsorted searches stop at 12 matches. Both stop at 12,000 entries or about three seconds of scanning. An incomplete result covers only the entries Kairo could check. A macOS permission prompt or a slow filesystem can extend the wait.
- **Privacy.** For recognized filename searches, Kairo keeps the query and results out of model prompts and web requests. They remain visible in the current conversation. Search is checked before Deep, AI switching, or a model prefix. Remove attachments and repeat the full search without a provider prefix. Stop or deny to cancel.
- **Other destinations.** “Search for budget” asks for the destination. Kairo does not remember the missing search terms for you. Say the whole request again. Conflicting destinations and unsupported private searches such as “Search my inbox for invoices” stay on the Mac. “Search YouTube for Swift tutorials” and “Search Google for Swift tutorials” contact the named website.

A troubleshooting question such as “Search Google for why my Mac is not charging” shows a one-time preview. Check the query and choose **Allow once** to send it to Google or **Not now** to cancel. This review applies to a limited set of questions with a negative such as “not” or “won’t”. Ordinary explicit web searches can open immediately.

These rules recognize specific phrasing. Other AI tasks, including “Check my calendar”, file reads and requests about your screen, can send information to your chosen service. Keep sensitive content out of general AI requests.

## Playback and app names

“Play music”, “Music chalao” and “Next song” use Mac playback controls. For public videos say “Play rain sounds on YouTube” or “YouTube par rain sounds chalao”. The query goes to YouTube, which can return a first video or search results. Check the wording in **Commands → Practice** to preview the route without sending the query.

For “Play my voice memo”, open the recording in its own app. For “Play rain sounds on Spotify”, use Spotify. Kairo has no direct playback integration for a named Spotify track. When the destination is unclear, repeat the complete request with the intended service.

“Open Find My”, “Open Google Photos” and “Open Google Translate” look for that exact app name in the usual Mac app folders. If it is missing, Kairo stops. “Find my photos” is a separate request and remains subject to private search restrictions.

## Private command wording

You can begin with “Just”, “Please,”, “Could you” or “Zara”. For example, “Just message Sam saying Please, wait here” keeps “Please, wait here” as the draft. No words in the draft count as approval. A recognized private command still uses its local flow when Deep is active. For an incomplete request, remove any attachment or AI prefix and say the full command again. Unrecognized speech can still be interpreted as an AI request. Use sample names and avoid sensitive data when trying new phrases.

## Local command examples

| Try this | What to expect |
| --- | --- |
| “Calculator start kar dena” or “नोट्स ऐप खोल दीजिए” | Opens the named app if Kairo can find it. |
| “Can you turn the sound down a bit?” or “Volume thoda neeche karo” | Lowers the volume by one step on an adjustable output. |
| “पन्ने के एकदम नीचे जाओ” | Scrolls to the bottom of the current page. Use “ऊपर” to go back to the top. |
| “एक नया टैब खोल दीजिए” | Requests a new tab in a browser or Finder. |

For voice, wait until Kairo is listening or use the wake name if enabled. If Kairo recognizes one of these local commands but cannot find the app, read the output volume or use Accessibility, it explains the issue locally. You can leave Accessibility off if you do not want Kairo to scroll or type in other apps.

## Conversation context

Wait for the listening indicator between spoken steps. These shortcuts also work when typed.

| First request | Follow-up | What Kairo does |
| --- | --- | --- |
| “Kairo, open Calculator” | “Usko close karo” or “उसे बंद करो” | Asks whether to quit that whole app. Say “No” to leave it open. |
| “What time is it?” | “Repeat that” or “Phir se bolo” | Replays the previous answer locally, including the original time. Ask for the time again to update it. |
| “Explain recursion” | “Hindi mein samjhao”, “Make it shorter” or “Ek example do” | Asks the same AI to rephrase its answer using that service’s history. |
| “Explain recursion” | “Ek aur example de sakte ho?” or “एक और उदाहरण दे सकते हो?” | Asks the same AI for a different example. A clock answer or an expired reference prompts Kairo to ask for the full question again. |
| “Explain recursion” | “Please continue with the explanation”, “आगे समझाते रहो” or “Aage samjhao” | Continues the explanation with the same AI. The follow-up grants no permission to act on the Mac. |

**App references** work for the next request within 60 seconds of an exact built-in app launch. Kairo checks the running app again after your one-time approval. Switching to another app, relaunching the target, or waiting too long invalidates the reference. Websites, Finder, routines and model launches do not establish one. A normal quit can still show a save dialog. Check the app before retrying.

**Answer references** work for the previous completed answer for up to two minutes. Replay uses only the spoken portion, up to 4,096 UTF-8 bytes. It cannot run a command again. Asking for a rewrite or continuing an explanation keeps local Ollama answers local even with Deep selected. An AI can lose older context or miss a preference. Explicit model requests use the normal routing rules. Remove any attachments before using a shortcut.

**Stop**, screen lock, a new conversation or changing the AI service clears these shortcuts. Say “stop listening” to end a spoken interaction. Use **Command + N** to start fresh with both AI histories cleared. The shortcuts do not extend the microphone timer.

**Settings → Replies** lets you choose Match me, English, Hindi or Hinglish and request shorter AI answers. Kairo saves those choices on the Mac and includes selected preferences in AI requests. Built-in replies use the English or Hindi version available for that command. Choose **Match me** and turn off **Prefer short answers** to restore defaults.

## Workspaces

A workspace is a named list you can reopen. It takes a snapshot only when asked. Use **Settings → Workspaces** for the keyboard and mouse controls. The workspace commands run locally, including when Automatic is off. No AI account or API key is required.

| Goal | Try saying |
| --- | --- |
| Review open apps | “Save my current workspace as Coding” or “Coding workspace save karo” |
| Reopen a selection | “Resume my Coding workspace” or “Mera Coding workspace kholo” |
| Work in Hindi | “पढ़ाई वर्कस्पेस सेव करो” then “पढ़ाई वर्कस्पेस खोलो” |
| Delete the saved list | “Forget workspace Coding” |

Choose a short name such as **Coding** or **Study Group**. Names can contain letters, numbers, spaces and hyphens, up to 36 characters. Avoid command words. Names match exactly, ignoring case and extra spaces. Use the same script each time. If speech recognition changes the name, open the saved list in Settings.

### If a spoken workspace request seems silent

Open Calculator. Press **Control + Option + K**, wait for Listening and say **“Save workspace Coding”**. With **Speak Answers** enabled, you should hear a prompt to choose apps when the review appears. If another window covers the review, use **Review** in the floating bubble. Click **Save selected** to save, or **Cancel** to leave everything unchanged.

If push-to-talk works but speaking from idle does not, check **Settings → Wake on “Kairo”** and microphone access. If neither works, type **“Save my current workspace as Coding”** in the main window. If typing works, the workspace feature is available and you can use **Settings → Workspaces** while troubleshooting speech input. If the review fails to display, Kairo cancels it and reports the problem.

### Choose what to keep

- **Apps** starts with up to 16 non-hidden apps selected. Uncheck any you want left out. Apps must be installed in a supported Applications folder or be Finder. Kairo skips itself, known communication apps and its restricted apps, including terminals and password managers.
- **Positions & documents** uses Accessibility to check selected apps. Give each app a single standard window with no sheets. Full-screen, minimized and ambiguous windows are skipped. Eligible positions start checked. Document paths start unchecked. Kairo looks for an existing regular file in supported apps such as TextEdit, Preview, VS Code, Xcode, Pages, Numbers and Keynote. Some apps do not expose the path. Unsaved work, document contents, cursor position and edits are never captured by this feature.
- **Import Chrome tabs** checks up to 40 tabs in Chrome’s front regular window after you choose it. macOS may ask for Automation permission. Only eligible links are offered, initially unchecked. If the window is incognito or its mode cannot be verified, no tabs are imported. **Add a link manually** works with a selected Safari or Google Chrome app. The limit is 12 links per browser. Use a full HTTPS link without credentials, a port, query string or fragment. Some paths and hosts are rejected. A link can still contain private information or perform an action. Check the full address.
- **Save selected** stores just the checked items. The limit is 12 workspaces. Reusing a name asks for a second on-screen confirmation before replacing the saved list. Use **Cancel** or **Escape** to discard a review. Each preview expires in three minutes. No spoken “yes” can save, resume or forget a workspace.

### Resume and forget

Review the items each time. **Resume selected** asks macOS to open the selected apps, documents and links. Unchecking an app also skips its child items. This leaves the saved list unchanged. Kairo does not close windows or tabs. An app may bring back its own session. A browser may open duplicate tabs, use its current profile and contact websites. Kairo reports requests accepted by macOS and positions it could verify. It cannot confirm that a site loaded or that a document rendered successfully.

Positions scale to the usable part of the display. If the saved display is missing, Kairo uses the primary display. A selected position applies to the app’s single eligible window, even when you did not save a document. With a selected document, Kairo checks its identity and the window’s document path. An editor that replaces a file while saving can cause the document to be skipped. Review the results and save a fresh copy of the workspace if necessary. Stop cancels remaining requests. Already opened or moved windows stay as they are.

**Settings → Workspaces → Forget** removes the list after review and a second confirmation. Your files and apps stay intact. Lists are separate from conversation history, routines and AI memory. They are stored in the owner-only, unencrypted file `~/Library/Application Support/Kairo/workspaces.json`. Kairo does not add this data to AI prompts. Anyone using your unlocked session can inspect the list. Backups or screenshots can expose it. If the file changes outside Kairo, quit and reopen Kairo before trying again. If the file is damaged, preserve a copy before restoring from a known backup.

## Personal memory

**Settings → Personal memory** has two local sections, **Preferred apps** and **Saved facts**, followed by the separate **AI chat memories** list. Personal entries work offline with typed commands. Voice input uses the usual microphone and Apple Speech setup. Kairo learns from requests you confirm. It does not build a profile by watching your activity.

| Try typing or saying | What happens |
| --- | --- |
| “Use Safari as my browser” | A screen-only card proposes a preference for Kairo. Saving it does not launch the app. |
| “Actually, use Chrome instead” | Immediately after saving an app by command, the next turn can correct the same role for 60 seconds. Compare the old and new values. Choose **Not now** to keep Safari. |
| “Change my browser to Firefox” | Requests an update to an existing preference by name. |
| “Open my browser”, “Mera editor kholo”, “मेरा ब्राउज़र खोलो” | Opens the preferred installed app for that role. |
| “Remember my project as Kairo”, “Yaad rakho mera project Kairo hai”, “याद रखो मेरा प्रोजेक्ट काइरो है” | Proposes a fact named project. |
| “Recall my project”, “Mera project kya hai?”, “मेरा प्रोजेक्ट क्या है?” | Returns the saved value. Use **Recall my** with a label to stay local even if there is no match. |
| “Actually, my project is Atlas” | Proposes replacing an existing value. |
| “Remember that I like board games” | Proposes a numbered note. You can rename it in Settings. |
| “Forget my project” | Shows the current entry before removal. |

**Review and control.** For typed or spoken changes, check the exact value and click **Allow once**. Voice approval is disabled. Declining, timing out or stopping leaves the entry unchanged. In Settings use **Set**, **Edit**, **Save** or **Forget → Confirm forget**. If a newer edit arrives first, cancel and reopen the editor. Starting a new conversation clears the short correction window and leaves saved entries in place. Hands-free follow-ups have a separate timer. Use push-to-talk again or type when listening ends.

**App choices.** Choose an installed application. The list includes Safari, Chrome, Firefox, Edge, Brave and Arc for the browser, VS Code, Cursor, TextEdit, Xcode and Zed for the editor, and Notes, Obsidian, Notion and Bear for the notes app. These roles do not change macOS defaults, website links, explicit app names or existing routines. If the chosen app cannot be resolved by its bundle ID, Kairo asks you to check the installation. No other app is substituted. Saved fact values never run as commands.

**Storage and privacy.** Up to 32 entries including app choices live in `~/Library/Application Support/Kairo/personal.json`. It is an owner-only, unencrypted file. Labels can contain up to 32 characters and values up to 120 on one line. The app rejects common secret patterns but cannot detect every secret. Do not store passwords, account numbers or confidential information. Anyone using the unlocked app can open Settings or request a spoken answer. A recalled value may remain visible in the current conversation until you start a new one with **Command + N**. Screenshots, manually shared files and backups can contain information you see on the Mac.

Recognized personal commands skip AI calls. Remove attachments and leave off the AI prefix. Other wording can still go through ordinary chat, so use the examples or Settings. When the file is unreadable, Kairo leaves it in place. Quit the app before restoring a known good copy.

**AI chat memories** retain the existing `memory.json` data. These notes can be included in manual AI prompts. Automatic mode omits the list. Review any AI request to save or delete a note on screen. To remove one yourself, use **Settings → Personal memory → AI chat memories → Forget → Confirm forget**, then start a new conversation. This cannot retract information already sent to a provider.

## Meeting notes and drafts

### Bring in the source

Choose **Meeting notes**, say “Meeting notes kholo” or type “Open draft studio”. Remove chat attachments first. You can paste a transcript, dictate a short passage using **Dictate notes**, or highlight text in an Apple Notes or TextEdit text area, return directly to Kairo and choose **Use selected text → Read selection**. The latter needs Accessibility access. Paste manually if the app does not expose the selection.

For a local file, open **Study files**, check the transcript and choose **Read on this Mac → Draft from files**. Check OCR warnings and incomplete pages first. This switches to a private draft. The existing time limit and file checks still apply.

Use up to 24,000 characters, 300 lines and 1,500 characters per line. Split long transcripts into smaller sections. Use one item per line. Editing the source clears prior suggestions and draft revisions and replaces page references with line numbers. Copy any text you want to keep before closing. Kairo clears the session on close, lock, reload or expiry, at most 15 minutes from starting or approving the files. Copying puts text on the system clipboard. The receiving app may sync a draft after insertion.

### Review decisions and commitments

Try “Ye meeting notes se decisions aur open questions nikalo. Team ke liye short English update banao, abhi bhejna mat.” Paste your notes into the local editor.

- **Review facts** proposes a category for each line. Expand the source line to check the wording, then edit, reclassify or exclude the item. A line in a document cannot run a command.
- **Needs confirmation** lists actions with missing owners or dates. For example, “Action: Verify the report | Owner: Riya” has no date. A line such as “Aman will share the slides by Friday” keeps the relative date. Kairo does not schedule it.
- Use markers such as “Decision”, “Action”, “Question”, “फैसला”, “काम” or “सवाल”. Add fields after a vertical bar, for example “Owner: Dev | Due: 19 March 2027”. These are local suggestions based on wording. Check for indirect statements, ambiguous names and conflicting dates.

### Edit and hear a draft

Choose **Team update**, **Minutes**, **Formal email**, **Short chat**, **Support reply** or **Verbatim**. Verbatim uses included source lines. **Use exact wording** keeps the original input. English, Hindi and Hinglish change the structure and polite framing. Common order and refund status sentences have local language templates. Other content stays in its original wording. Check names, amounts and commitments. No model or key is required.

Edit with the keyboard, or press **Speak edit** and wait for **Listening**. Try “Change the second paragraph to Testing starts Friday”, “Replace Maya with Riya”, “Switch to Hindi” and “Undo”. Separate paragraphs with a blank line. **Compare edits** shows the previous and current drafts and flags changed numbers. Undo keeps up to 20 earlier versions. Rebuilding starts from the reviewed facts, so make lasting corrections there. A voice correction to the draft does not change the source.

**Read aloud** plays the current text. Check your output device before reading private information. **Aa** enlarges text and captions. **Stop** interrupts playback or discards the current take. A new microphone request revokes any pending insertion. The panel does not record meetings in the background.

### Keep delivery under your control

**Copy draft** is available for manual use. For insertion, focus a blank TextEdit document or a blank composer in Messages or WhatsApp, then return directly to Kairo. Choose **Review insertion**, enter the exact visible chat name for a message or leave it blank for TextEdit, and select **Check destination**. This reads the accessible field and, for chats, the window and contact information. Check the app, exact address or name, and full wording. Decline if the identity is unclear. A display name may belong to more than one person.

**Insert once** is a separate click with a 30-second approval window. The app, focus, window, empty field and chat identity are checked again. Unsupported or ambiguous fields can fail. There are no simulated Return keys or automatic retries. Check the receiving app after any attempted insertion, even on error. To cancel, press **Cancel**, or choose **Speak instead** and say “Mat bhejo”. Sending is your own action in the destination app.

## Document study

### Choose the material

Open **Study files** in the full window for a fresh picker, or say “Study mode”, “Dono files compare karo” or “इन दस्तावेजों की तुलना करो”. These phrases use eligible recent search results when available. You can also choose **Study these files** under those results. Remove chat attachments first.

Select up to four files. The order you check them in sets the citation numbers. Choose **Read on this Mac** to read their contents. Review expires after two minutes or sooner if the search expires. To change sources, close Study and start again.

- **PDF** uses physical page numbers starting at 1. For a scan, opt in to on-device OCR for up to 12 pages per PDF that have no selectable text. Check the original for recognition errors. Pages with any recognized line below 80% confidence are flagged and excluded from the quiz. A locked PDF needs an unlocked copy.
- **PowerPoint** reads text in standard PPTX slide order. Images, charts stored separately and speaker notes are excluded.
- **Text and Markdown** must be UTF-8, at most 1 MiB and 3,200 lines. Each section covers 40 source lines.
- Choose regular files up to 20 MiB each, with up to 80 pages or slides. An excerpt can contain up to 150 lines, 900 characters per line and 12,000 characters in total per page, slide or section. Check warnings for unavailable or shortened text. Layout and reading order can differ from the original, especially in tables or columns.

### Work with the sources

**Compare** groups deadlines, fees, limits, requirements and other matching labels side by side. Choose a page, slide or section reference to inspect its extracted text. **← Back** returns to the same place. A missing match can mean a different phrase or unreadable text. A flagged footnote or differing numbers deserve a check against the original.

For two internship descriptions and a CV, select the CV from the **Compare versions** menu. Kairo checks a fixed list of skill names and shows the source excerpts. A matching word alone cannot establish experience or eligibility.

**Ask** finds relevant passages locally. Try “Fees kitni hain?” or “दूसरे पीडीएफ का पेज ७”. In Study use **Speak** for each spoken question. Wake listening pauses while the panel is open. Speech here stays within the study controls and document search. Close Study to return to regular Mac commands.

**Revision** alternates distinct excerpts across files, up to 60 per file. The shared-material option matches words in chapter headings or falls back to keywords if some files lack headings. **Quiz** hides a word or number in up to five excerpts. Type the missing text, check the cited original, and choose **Retry missed only** at the end. English, Hindi and Hinglish change the feedback language. Quoted evidence stays in the source language.

For a guided comparison, start from chat with “Compare these two syllabi. Show changed deadlines with page numbers, then quiz me on the chapters they share.” Check both deadlines, then choose **Quiz on shared chapters**.

### Optional model help and privacy

The reading session works without a key. Under **Ask**, **Preview Ollama** prepares a request for local `qwen3:1.7b` on port 11434. **Preview Groq** is available with the standard Groq service selected. Check the destination and exact request body before choosing **Send once**. The request includes your question, language instructions and up to six excerpts of up to 360 characters each. File paths and earlier chat are omitted unless included in the text itself. A Groq request uses your saved key for authentication. Excerpts may contain personal information. Choose **Back** to avoid sending them.

There is no automatic model fallback. A model reply must cite a supplied excerpt to appear. Check its interpretation yourself. Neither the documents nor the model can authorize Mac actions in this flow. Closing the panel clears the study view and cancels pending work. A send already in progress cannot be recalled. The session also ends after 15 minutes, when Kairo locks, or when a source change is detected. PowerPoint processing uses a temporary private copy removed after parsing.

## Local task plans

Give Kairo two or more instructions in order. Use the text box or press **Control + Option + K**, wait for **Listening** and speak. For hands-free wake, start with “Kairo”. Leave attachments out. To explicitly request the local planner in the text box, start with **Plan:**. An unsupported explicit plan stops before any step runs. You can also try a phrase in **Commands → Practice** without performing it.

| Try this | What to check |
| --- | --- |
| Open Calculator, then timer 15 min | Edit the second step to “Timer 10 min” or skip it. |
| नोट्स खोलो फिर वॉल्यूम 25 करो और 15 मिनट का टाइमर लगाओ | Check the app, output volume and delay before running. |
| Resume my Study workspace, find all PDFs in Downloads, show result 2 in Finder, then start a 25-minute timer | Choose the workspace items and verify the second PDF before starting the timer. |
| Coding workspace kholo, Downloads mein latest brief Finder mein dikhao aur uske baad 45 minute ka timer lagao | Check the filename and modification date. Select a different brief if needed. |

**What fits in one plan.** Combine up to six steps. Restore a saved workspace, launch one uniquely matched app per step, change volume from 0 to 100, mute or unmute, search local filenames, reveal a search result in Finder and set up to one 1–180 minute timer. Positive volume settings also unmute the current output. A search followed by its Finder selection counts as one step. A timer starts at its turn in the sequence. Put it last if it should wait for everything else. Plans use Kairo’s built-in commands. An app or website you choose to open can still use the network.

1. **Review plan.** Check the order, app identity and proposed changes. **Edit** accepts one supported command. **Skip** removes a step from the run and **Restore** puts it back. Correct or skip any unavailable targets. Choose **Run plan**, or **Resume** after an edit. An approval applies only to the displayed revision.
2. **Review each source.** A workspace has its own review. **Allow search** authorizes one search of the displayed folder. The search checks filenames and metadata. “Latest brief” shows up to three matches containing “brief”, newest modification first. Use a narrower query if the search is incomplete.
3. **Choose a result.** Click a row or press **Speak** and say “Nahi, teesri wali”. Recheck the selected path. Spoken agreement cannot approve a step. A list-only search waits for **Continue**. To reveal a file, choose **Show in Finder**. Finder can display a preview. Return to Kairo and choose **Selection correct · continue** only if Finder selected the right item. macOS gives Kairo no selection receipt. Kairo checks the file identity again before proceeding.
4. **Recover or stop.** A missing or changed file before reveal pauses the plan. Correct it and choose **Resume** to approve a fresh search. Completed steps stay complete. You can also deliberately skip a missing step and review what remains. Say “timer hata do” with **Speak** to skip a pending timer. **Pause** waits for an action already in progress. **Stop** or Escape cancels remaining work. Actions already started may finish. Check the step summary before repeating anything.

The plan lives in this unlocked session. Each stage has up to three minutes. File choice and Finder verification share 90 seconds from the search result. The whole plan expires after ten minutes. A screen lock, cancellation or an uncertain effect ends the run. Kairo does not retry an unverified action automatically. **Stop** leaves any already started timer running. Cancel that timer separately.

## Voice routines

Follow the [Study time example](../README.md#study-time). Choose a name up to 40 characters long without the wake word. Enter one to eight steps, one per line.

| Example | Meaning |
| --- | --- |
| `Open Notes` | Open an installed app by name |
| `Volume 25` | Set volume from 0 to 100 percent |
| `Mute` or `Unmute` | Change audio output |
| `Timer 25 min` | Start a timer from 1 to 180 minutes |

Say “Kairo, run routine Study time” or “Kairo, Study time routine chalao”. The routine name becomes the timer label and may appear in later timer queries. Kairo checks the plan before running it and stops on the first failure. Completed steps stay in effect. Locking the screen also interrupts a task.

**Run** uses the saved entry directly. For names like “Do Not Disturb”, commands such as “Run routine Do Not Disturb” and “Do Not Disturb routine chalao” show the exact saved steps for on-screen review. Check the list before choosing **Allow once**. “Don’t run routine Do Not Disturb” leaves it alone. If the steps change while you review them, Kairo stops. If a name sounds like a refusal or a question, use the Run button. A name cannot add new steps or toggle macOS Focus.

## Optional Kokoro voice

The default build uses macOS speech when the Kokoro model is missing. To add Kokoro, quit Kairo and run the following from a Mac with internet access.

```bash
cd "$HOME/Kairo" &&
./build.sh model &&
./build.sh install &&
open /Applications/Kairo.app
```

The script downloads about 310 MiB from the [project release](https://github.com/Kavya-Jain-coder/Kairo/releases/tag/v1.0.0) and verifies the SHA-256 checksum. It leaves an existing file in place. If the check fails, inspect `Vendor/models/kokoro/model.onnx` before rebuilding. The model is ignored by Git. Keep a copy of any custom model you choose to replace.

## Other services

Open **AI Service…** from the floating icon. [Ollama and Groq instructions](../README.md#add-ai) cover the two options used in automatic mode.

| Service | Setup |
| --- | --- |
| Claude Code | Install the Claude Code CLI, sign in and verify it works in Terminal. Choose **Claude, on your Claude plan**. |
| Anthropic, OpenAI, Gemini, OpenRouter, Mistral, DeepSeek, xAI or Together | Choose the matching preset. Paste your own provider key into the native dialog. Click **Find models**, select one and choose **Use This**. |
| Another service | Enter an OpenAI-compatible base address ending in `/v1` and the key for that endpoint. Remote addresses require HTTPS. HTTP is allowed on loopback. |

Choose a model with tool calling for app control and vision for screenshot questions. A text-only model may answer a question but be unable to perform the requested action. The list returned by **Find models** reflects your provider account. Model capabilities, availability and prices can change.

A ChatGPT or Claude subscription does not include prepaid API credit. Check your provider's billing and limits if you see a credit or rate error. Kairo can trim prompts, offer fewer tools at first and retry after a short wait. On the Anthropic API path, a request can also be retried on another Anthropic model. Live services may differ from the offline tests.

## Automatic mode

[Enable automatic switching](../README.md#automatic-ai-switching) with Ollama running and Groq selected. Built-in commands and routines run first unless you explicitly request a model. If a single app, scrolling, volume or playback command is unclear or unavailable, Kairo can ask you to rephrase it on the Mac. The full window shows **On Mac · Command**, **On Mac · Ollama** or **Cloud · Groq** for the selected route.

- The local chat path uses `qwen3:1.7b` at `127.0.0.1:11434` with a 2,048-token context, up to three short prior exchanges and no Mac tools. The standalone Ollama service is separate and can offer tools.
- Outside built-in search and dictation, tasks, attachments, Deep questions and some short follow-ups within one minute of a cloud answer use Groq. The request can include the front app's name, file paths and tool results. Automatic mode omits the saved memory list and the record of instant commands from cloud prompts.
- Use `Local: Explain this sentence` for text-only local chat. If an attachment is present, Kairo asks you to remove it. Use `Groq: Compare these options` to explicitly use Groq.
- Each model has its own history. A failed request stays with the selected service. A new conversation clears both histories. Switching away from Groq disables automatic mode.

## Privacy and controls

**Microphone.** Speech recognition runs on the Mac. Kairo doesn't save the audio. While wake listening is enabled, macOS shows the orange microphone indicator. Kairo stops listening when the screen locks. A transcript can still go to the selected AI service.

**Screen and files.** With a single AI service, model prompts can include your request, saved memories and the contents Kairo reads. A cloud model can receive window text or a screenshot after you grant macOS access. The app filters its own windows and known restricted apps, but other visible information can appear. Numbered targets expire after 30 seconds and belong to the same turn, app and window. Screenshot coordinates expire after 30 seconds and are single use.

**Approvals.** Wait for the permission card and the listening indicator. Each voice reply applies to the current card. For a low-risk test, open Calculator through Kairo, then ask “Usko close karo”. Check that the card names Calculator before replying.

| Say while Kairo listens | Result |
| --- | --- |
| “Yes, go ahead”, “Haan ji kar do”, “हाँ कर दीजिए”, “हाँ जी कर दीजिए” | Allow once on a voice-enabled card. |
| “No, leave that draft alone”, “Nahi abhi rehne do”, “नहीं रहने दो”, “करो मत”, “Message mat bhejo” | Decline. A draft already typed stays in the app. |
| “Yes?”, “Yes, but let me read it first”, “Haan, ek minute” | Keep the request pending. |
| “Kairo, stop” | Cancel the current task. |

**Approve on screen only** means a spoken “yes” cannot approve the operation. Typing “yes” in the chat cannot approve a card either. Use the appropriate button. A request expires after 90 seconds. Choose **Not now** to decline, or stop and give a fresh instruction to change the task. During a follow-up, “Baad mein baat karte hain” ends the conversation.

- **Allow once** authorizes the displayed operation. A file search is a separate operation from reading a result.
- **This task** covers only the displayed file version or current clipboard item. Each new request starts fresh. Attaching a file grants access for the request that includes it. Replacing a file or copying another item can trigger a new prompt.
- **Always allow** is available for a named Shortcut. Revoke it in Settings. Earlier broad grants for file search, file reads and clipboard reads are ignored. Revoking future access cannot remove data already sent to an AI service or present in the conversation.

**Outside content.** Treat text in files, websites, and screenshots as untrusted. After a tool reads outside content, Kairo can show a second, on-screen review for a proposed action in that request. Only approve steps you requested. This check cannot identify every misleading label or instruction, including information remembered from earlier exchanges.

**Messages.** Give the exact displayed name, handle or address. If two visible rows say “Rahul Sharma”, Kairo stops even when one of those chats is open. Text following a comma on a row may be a message preview. Kairo ignores it when matching names. If the chat list is incomplete or the match is unclear, start a new request with a distinct name or finish manually.

1. Check the contact or group in the target app. For a display name, a reply in the open chat, or a browser conversation, approve the draft on screen. For AI-assisted messages, a matching explicit email or international phone number in a native chat header and its corresponding address link can skip this first card.
2. Review the full message before sending. For an existing draft, the send card includes the contact check when required. Use **Review** on the widget and scroll to the end to enable approval. Declining a send leaves the draft in place.
3. Kairo rechecks the window, composer, header, available contact identifiers and draft. If the check fails, inspect the conversation before trying again. A cleared draft does not prove delivery.

**Limits.** Kairo sees only the controls the app exposes through macOS Accessibility. It cannot see every off-screen contact. Apps can reuse controls and identifiers or hide addresses. A switch between indistinguishable chats can go undetected. Some apps and layouts may prevent verification entirely. Keep the window steady and finish sensitive messages yourself when identity is unclear.

**Interruptions.** If a window changes, Kairo cannot read a field back, or a write has an uncertain outcome, check the app before asking again. Repeated model requests for the same write can be blocked. A command already accepted by macOS may still complete after you stop. Some apps expose too little information for Kairo to verify a control. Complete those steps yourself.

**Network and storage.** Web tools can contact DuckDuckGo and the pages you request. Weather lookups send the place name to [Open-Meteo](https://open-meteo.com). Settings, memories and timers live in `~/Library/Application Support/Kairo`. Claude Code can keep conversations in `~/.claude/projects`. System logs record timing and activity.

**Keys.** Provider keys are saved in the macOS login Keychain under `local.kairo.assistant.api`. Custom keys are tied to their server address. Older installations may have `~/Library/Application Support/Kairo/keys.json`. Kairo migrates preset keys when used and removes each migrated entry after verifying the Keychain write. Re-enter older custom keys for the correct endpoint. Keep unmatched entries private. Never commit keys, signing files, personal settings or logs.

## Diagnostics

If a task fails, first check which model is selected and whether the needed permission is enabled. Quit Kairo before running its self-check.

```bash
open -n /Applications/Kairo.app --args --check "$HOME/Desktop/kairo-check.txt"
```

The report includes permissions and timing information for reading open apps. To inspect recent activity locally, use this command.

```bash
log show --last 10m --predicate 'subsystem == "local.kairo.assistant"'
```

Review any output for personal information before sharing it.

## Development

From the repository root, run `./build.sh` to build and verify `build/Kairo.app` or `./build.sh probe` for a separate test app. Read [Probe.swift](../Sources/Probe.swift) before launching the probe. Use `./build.sh install` only when ready to replace the installed app.

**Signing.** By default, a rebuild can require new macOS permission grants. The optional `./build.sh key` creates a local signing identity in `signing/` for future builds. Software running as your user could use that identity to sign a look-alike app. Keep this folder private. The developer installer stages the new bundle and keeps the previous copy until signature verification at the destination succeeds. It leaves macOS privacy grants alone. After an identity change, you may need to remove and re-add Kairo under Privacy & Security.

**Tests.** With Swift 6.2 or newer and Node.js installed, run `./Tests/run.sh`. It parses the regular and probe builds, runs offline Swift checks and checks the JavaScript syntax. Use `./Tests/run.sh --swift-only` if Node.js is unavailable. For the interface suite, use Python 3.12 and Chromium in a virtual environment outside the repository.

```bash
python3 -m venv "$HOME/.venvs/kairo-tests" &&
source "$HOME/.venvs/kairo-tests/bin/activate" &&
python -m pip install --only-binary :all: playwright==1.56.0 &&
python -m playwright install chromium &&
python Tests/ui.py
```

[GitHub Actions](../.github/workflows/check.yml) also builds the app and probe on macOS. For a live check, run the study routine, stop it and verify pending steps don't start. Use a test conversation with a consenting contact to check that declining a send leaves the draft intact. Verify that locking the screen ends a pending approval.

### Stability checks on a Mac

CI runs both native builds with Swift warnings treated as errors. To reproduce those builds locally, use `KAIRO_STRICT_BUILD=1 ./build.sh` and `KAIRO_STRICT_BUILD=1 ./build.sh probe`. Neither command replaces the installed app.

1. With **Speak Answers** enabled, ask “Kairo, what is the time right now?” and “Samay batao”. Each should use the Mac clock.
2. Stop a question before the transcript settles. Immediately ask for the time. Check that the abandoned question does not come back or replace the time.
3. Switch from headphones to speakers while a long answer plays. The current sentence can restart. The remaining sentences should play, and the microphone should only resume if follow-ups are enabled. If the audio engine fails to start, look for an output warning in the activity feed.
4. Disconnect the active microphone while listening. Reconnect it, then try push-to-talk. Check that a late result from the previous input does not submit a command.

### Recipient safety checks on a Mac

Run `./Tests/run.sh` for the offline cases. For a supervised check, use test conversations you control and harmless text. Keep all real contact data out of reports.

1. Put two contacts with the same visible name in the list. Request that name with one of their chats open. Expect a stop with no draft typed.
2. Use a unique display name. Decline the on-screen draft review and verify the message box is unchanged.
3. In a fresh request, approve only typing. Decline the send card. Confirm the draft remains and the chat has no new outgoing message.

### Project layout

| Area | Main files |
| --- | --- |
| Meeting notes | [NoteSession.swift](../Sources/NoteSession.swift), [KairoNotes.swift](../Sources/KairoNotes.swift), [notes.js](../UI/notes.js), [writing.js](../UI/writing.js) |
| Document study | [StudyReader.swift](../Sources/StudyReader.swift), [StudySession.swift](../Sources/StudySession.swift), [KairoStudy.swift](../Sources/KairoStudy.swift), [evidence.js](../UI/evidence.js), [study.js](../UI/study.js) |
| Local task plans | [CommandPlan.swift](../Sources/CommandPlan.swift), [WorkflowPlan.swift](../Sources/WorkflowPlan.swift), [WorkflowRun.swift](../Sources/WorkflowRun.swift), [KairoWorkflow.swift](../Sources/KairoWorkflow.swift), [workflow.js](../UI/workflow.js) |
| Conversation and execution | [KairoListening.swift](../Sources/KairoListening.swift), [KairoConversation.swift](../Sources/KairoConversation.swift), [KairoExecution.swift](../Sources/KairoExecution.swift) |
| Action reviews | [KairoApprovals.swift](../Sources/KairoApprovals.swift), [KairoFileReview.swift](../Sources/KairoFileReview.swift), [KairoWorkspace.swift](../Sources/KairoWorkspace.swift), [KairoPersonal.swift](../Sources/KairoPersonal.swift) |
| Request routing and local chat | [Kairo.swift](../Sources/Kairo.swift), [AutoRoute.swift](../Sources/AutoRoute.swift), [LocalChat.swift](../Sources/LocalChat.swift) |
| Speech, language and commands | [Mic.swift](../Sources/Mic.swift), [Ears.swift](../Sources/Ears.swift), [Voice.swift](../Sources/Voice.swift), [Text.swift](../Sources/Text.swift), [Commands.swift](../Sources/Commands.swift) |
| Recognition and playback state | [RecognitionTurn.swift](../Sources/RecognitionTurn.swift), [VoiceGeneration.swift](../Sources/VoiceGeneration.swift), [SingleUse.swift](../Sources/SingleUse.swift) |
| Routines and settings | [Routine.swift](../Sources/Routine.swift), [KairoRoutines.swift](../Sources/KairoRoutines.swift), [KairoSettings.swift](../Sources/KairoSettings.swift) |
| Tool registration and permissions | [MacTools.swift](../Sources/MacTools.swift), [ActionScope.swift](../Sources/ActionScope.swift), [ActivityLabel.swift](../Sources/ActivityLabel.swift) |
| App control | [Hands.swift](../Sources/Hands.swift), [TargetPolicy.swift](../Sources/TargetPolicy.swift), [RecipientPolicy.swift](../Sources/RecipientPolicy.swift), [AccessibilitySessions.swift](../Sources/AccessibilitySessions.swift), [AppTools.swift](../Sources/AppTools.swift) |
| Built-in tools | [LaunchTools.swift](../Sources/LaunchTools.swift), [InformationTools.swift](../Sources/InformationTools.swift), [FileTools.swift](../Sources/FileTools.swift), [SystemTools.swift](../Sources/SystemTools.swift) |
| Models and credentials | [Service.swift](../Sources/Service.swift), [BrainPanel.swift](../Sources/BrainPanel.swift), [Keys.swift](../Sources/Keys.swift), [Endpoint.swift](../Sources/Endpoint.swift), [Remote.swift](../Sources/Remote.swift) |
| Claude Code, web tools and instructions | [Brain.swift](../Sources/Brain.swift), [MCP.swift](../Sources/MCP.swift), [WebTools.swift](../Sources/WebTools.swift), [Prompt.swift](../Sources/Prompt.swift) |
| Windows and interface | [App.swift](../Sources/App.swift), [Widget.swift](../Sources/Widget.swift), [UI](../UI) |
| Diagnostic tools | [Check.swift](../Sources/Check.swift), [Trace.swift](../Sources/Trace.swift) |

## Uninstall

Quit Kairo. Move `/Applications/Kairo.app` to the Trash and remove its permissions in System Settings. If you used a local build, remove that app copy too. To erase stored data, first back up anything you want to keep. Remove Kairo entries under `local.kairo.assistant.api` in Keychain Access and the Kairo folder in `~/Library/Application Support`. Check for older Claude Code sessions in the folder ending in `Kairo-brain` under `~/.claude/projects`. Remove the cloned repository only after saving any edits and signing material you intend to keep. Ollama and its downloaded models are managed separately.

## Credits

Kokoro-82M voice (Apache 2.0), sherpa-onnx (Apache 2.0), ONNX Runtime (MIT), eSpeak NG (GPL 3), Silero VAD (MIT), marked (MIT), DOMPurify (Apache 2.0 / MPL 2.0), KaTeX (MIT), weather by [Open-Meteo](https://open-meteo.com) (CC BY 4.0).


## First reply and ending a conversation

With **Speak Answers** enabled, try “Kairo, what is the time right now?” on a fresh launch. If only text appears, check the output device in System Settings → Sound. To isolate playback, quit Kairo and run this optional test at a comfortable speaker volume.

```bash
/Applications/Kairo.app/Contents/MacOS/Kairo --check-voice
```

Listen for “This is the first reply” followed by “This is the second reply.” The test starts a fresh voice engine with the default voice, without opening the microphone, reading chat history or contacting an AI service. A completed callback alone cannot confirm audible sound. Note which replies you heard and whether the output used speakers or headphones.

“Baad mein baat karte hain” ends the current interaction locally from Talk, a wake request or a follow-up. It also works as a standalone typed command. No Ollama or Groq connection is needed. The wake setting stays unchanged. A question or message containing the phrase is still treated as a request.
