# Packaging Kairo for Mac

## Free setup without a developer membership

[First install](../README.md#free-setup-for-a-first-install) works directly from the repository. Friends need Apple silicon, macOS 26 or later, Command Line Tools with SDK 26 or later and write access to Applications. The free kit compiles the app on their Mac. The local signature has no Developer ID or notarization.

From a clean commit, use one of these commands.

| Command | Output |
| --- | --- |
| `./release.sh beta` | Local source ZIP with a linked, offline beta check, checksum and release notes |
| `./release.sh beta-draft` | Builds that kit and uploads it as an unpublished GitHub prerelease draft after checking the main commit and workflow |
| `./release.sh source` | Portable source ZIP, SHA-256, release notes and source revision |
| `./release.sh setup` | Same files plus a source DMG and its SHA-256. Mounts read-only and runs a strict build without launching the app |
| `./release.sh preview` | Private ad hoc app DMG for packaging tests on the build Mac |
| `./release.sh draft` | Regenerates a source ZIP and uploads it, its checksum and SOURCE.txt to a **draft** GitHub prerelease |

Results stay under `build/distribution/` in unique folders. Python 3 and Git are required to package the source kit. The kit includes committed build files, UI, native dependencies, notices and a script-free guide. It excludes local signing data, personal settings, recordings, optional Kokoro data and Git history. The macOS voice handles replies. Once Apple tools are installed the kit can build without downloading Kairo dependencies.

For a download in the current folder, run `shasum -a 256 Kairo-2.5-33-Source.zip` before extraction. Compare with the digest on the trusted release page. A matching hash alone does not identify the publisher. ZIP and DMG checksums differ. Do not distribute a Preview, the developer updater or any signing data.

## Beta handoff

Run `./release.sh beta` from a clean checkout. The result folder contains `Kairo-2.5-33-Beta.zip`, its checksum, `SOURCE.txt` and release notes. This command makes no network requests. The ZIP contains the local build files, the setup guide and a separate, optional HTML form. Neither a signed binary nor a paid membership is required for this path.

- Verify the ZIP with `shasum -a 256 -c Kairo-2.5-33-Beta.zip.sha256` in its output folder. Compare the digest with an independently trusted value when receiving a download. Keep the kit, host form and results tied to this revision.
- Test the extracted copy under a clean Mac account. The first-install command refuses an existing installation. For a prepared Mac, share only the form from this kit and use the installed matching build. See [the pilot guide](../Pilot/README.md).
- Use the [invitation](../Pilot/Invite.txt) to recruit two people privately. Pause for any unexpected action, failure to stop or privacy concern. Record what changed before broadening the group. Report only real self-reported attempts and include skips and limitations.
- When ready to stage a release, check the exact main commit, review all CI results and use `./release.sh beta-draft` with an authenticated GitHub CLI. This uploads the kit as a **draft**. Verify the newly generated checksum, download and test the draft artifact before making a separate publication decision. If a release needs to be withdrawn, stop distribution, mark the affected revision and tell testers to quit the app. Review the [uninstall guide](guide.md#uninstall).

## Build 33 preflight

Run `./Tests/run.sh` first. The command flow test exercises routing, both clock reply languages, file selection changes, cancellation and live timing. It uses a temporary directory and a simulated clipboard. Run the following checks separately on a Mac to verify speech, permissions and the interface.

### Meeting notes and speaker checks

1. Paste the README example. Check the missing date, source references and wording. Correct a name, change only paragraph two, undo, and verify what remains. Use the editor with Tab and Return and check larger text.
2. Try “Refund of ₹1,450.50 for order #K-442 is pending.” in Hindi support mode. Verify the amount, identifier and pending status. Paste a quoted instruction and confirm it stays text.
3. With a blank TextEdit document, change windows during review or choose **Speak instead** and say “Mat bhejo”. Check that no text appears. Repeat with disposable contacts, including lookalike names. Decline any uncertain match. Confirm one valid insertion and check that one draft appears and no send occurs.
4. Quit Kairo and set a comfortable volume. Optionally run `bash Benchmarks/speaker-check.sh 1 switch` and disconnect the headset during reply one. Use `bash Benchmarks/speaker-check.sh 100` for the longer listening study. This launches a fresh speaker-only process for each pair and asks which replies you actually heard. Scheduling latency and completion counters cannot establish audibility. Record device and observed issues separately. No microphone is used. Stop with q between pairs.

### Document study checks

1. Use two disposable syllabi with different dates and a common chapter. Try the [guided comparison](guide.md#document-study). Check both page references against the originals. Miss one question, open its supporting page and retry only the missed question.
2. Select a scan with OCR off, repeat with it on and verify the page labels. Check a locked PDF and a reordered PowerPoint deck. Verify that a missing or edited file invalidates the selection.
3. Open Study from recent results. Say “Us doosre PDF ka page 2” using **Speak**. Check the matching source. Try “Open Calculator” inside Study and verify no app opens. Lock the Mac and verify the material is gone on return.
4. Use sample text only. Preview a model request, check the destination and cited excerpts, then go back. Verify no network request on preview or cancellation. If testing local Ollama with the service offline, check that nothing goes to the cloud.

### Supervised task plan checks

Use a disposable Mac account or sample folders without private files. Quit Ollama and leave cloud services unconfigured. Use workspaces that contain only Calculator or TextEdit. Record observed app states, paths and timer counts separately from written benchmark results. Cancel test timers and restore the original sound setting afterwards.

- **Study setup.** Save Study. Put syllabus.pdf in Downloads. Say “Resume my Study workspace, show the latest syllabus in Downloads in Finder, then timer 25 min”. Check that the preview changes nothing. Run it and approve the workspace and folder separately. Check Finder, return to Kairo and verify there is no timer yet. Confirm once and verify exactly one new 25-minute timer and three completed steps.
- **Presentation prep.** Use two sample PDFs with “deck” in their names. Type “Show the latest deck in Downloads in Finder, then mute”. Select the first match, then use **Speak** and say “Nahi, doosri file”. Verify that only the corrected path is sent to Finder. Check that mute waits for selection confirmation. Separately replace the selected file before reveal and check the plan pauses without muting.
- **Client work.** Save Client. Use an empty Downloads folder. Type “Resume my Client workspace, show the latest brief in Downloads in Finder, then timer 45 min”. Confirm the workspace stays open when no file matches. Add client-brief.txt, resume and confirm a new search without repeating the workspace. Use “timer hata do” at the Finder check and verify no timer starts.
- **Interruptions.** Repeat with a paused plan, a denied workspace, a locked screen and an expired search. Check for stale controls and unexpected timers. Verify a different foreground app cannot approve a plan. Compare typed and spoken runs. Treat microphone failures separately.

### Existing command checks

- Compare the result of `date "+%A, %d %B %Y"` with a fresh “What's the date of today?” question in Talk and in the text box. Check the weekday, day, month and year. Use no attachment or provider override. Repeat during follow-up listening. No AI service should be needed.
- Start **Settings → Live voice check**. Ask the time, then the date, then the time again. Wait for each reply and rate the first. Confirm three completed rows with timings, one saved rating and no row stuck on **Working**. Interrupt a fourth request and confirm the next request can still finish.
- Use **Commands → Practice** for “WhatsApp Sam saying Meet at gate four” and “Sam ko WhatsApp pe bhejo ki main late hoon”. Both should show **Message needs a review**. No message needs to be sent.
- In Automatic mode with Deep off, try “What type of laptop should I buy?” and “Make me a workout routine”. Expect chat. Check that “Find all my PDFs in Downloads” and “Show the latest PDF file in Finder” request folder approval.
- Search for three sample PDFs. Choose **Show in Finder** on result 2, press **Control + Option + K** and say “Nahi, teesri wali”. Verify the new path and number. Say “yes” using the same shortcut. Check that Finder stays put until you click **Allow once**, then verify that Finder selects only result 3.
- Repeat with **Copy full path**. Copy new text in another app before changing the result using the number buttons. Approve the new path and verify the clipboard still holds the newer text. Repeat with a typed “Result 3” and cancel with “Nahi”. Check that no path is copied.
- Start a review near the end of the two-minute search window. Change results and wait for expiry. Confirm no file action runs and a new search is required.
- Use sample files and a disposable clipboard value. With two search results, ask “Uska path copy karo”. Check that no write occurs. Repeat the search and say “Doosri file ka path copy karo”. Verify the full path on screen. Select **Not now** and check the old text is intact.
- Try **Copy full path** again and copy different text in another app while the review is visible. Approve once. Check that the newer clipboard text survives. Separately, approve an unchanged path and paste into a blank TextEdit document. Verify the exact path and spaces.
- Approve **Show in Finder** on the second result, then ask “Copy its path”. Confirm a separate manual review for the same file. Do not paste file paths into a shell.

- Search for two sample files. Say “Doosri file Finder mein dikhao” as the next command. Verify the second path, say “yes” and confirm the card still requires a click. Choose **Not now**. Repeat the search, click **Show in Finder** for the second result and choose **Allow once**. Check Finder selects that file without opening it.
- Rename a sample before approval, then separately let a result expire for two minutes. Both attempts should require a fresh search. Check that an unrelated question removes old buttons and that a new search starts again at 1.

- In **Commands → Practice**, try “Downloads mein latest 3 PDFs dikhao”. Check the extension, order and count without running a search. Submit the same command in chat, review the filters and decline it. No results should appear.
- In a test folder with sample PDFs, repeat and select **Allow once**. Compare the top three with Finder sorted by Date Modified. Check **Copy all relative paths** on sample data, deny the next request and confirm that no file opened. Try “Find PDFs modified today in Documents” and check the date on the card.

- With microphone access off, check that **Settings → Live voice check** stays disabled. Opening the panel must leave wake, microphone and follow-up preferences unchanged.
- With access, start the check and ask the time via Talk. Confirm there is no automatic success. Rate it and test an edit. Verify the next typed request, a Practice take, a silent follow-up window and an approval reply add no extra attempts. A pending card must take priority over ratings.
- With wake enabled, try the date via wake and verify the source. Test changing the rating to False wake and back. Log a missed wake manually and remove it. Confirm the turn count and median reflect the corrections. End the check during a turn and verify the command continues. Check New Conversation and screen lock clear the report.

- With sample data, try “Just remember that my project is Pine” and “Please, message Sam saying I’ll be late”. Confirm each shows a local review. Cancel both. Repeat with Deep enabled.
- Try “Play my voice memo” and “Play rain sounds on Spotify”. Confirm neither opens a website. Use Practice to preview “Play rain sounds on YouTube”.
- Check “Open Find My” and one of the supported app names missing on the test Mac. Confirm no web search or similar app opens. Test “Find all PDFs in Downloads” with mixed-case extensions and a text file named PDF-guide.txt. Review the extension before approving.

- In Commands → Practice, type “Notes kholo” with the microphone off. Confirm “Open Notes” appears, Notes stays closed and the chat draft is intact. Test denied microphone access, Escape and a normal chat after closing.
- With microphone access, say the same phrase after “Speak now”. Check the final transcript and compare it to the typed phrase. Cancel a second take. Switch away, lock and reopen, then confirm no late transcript appears. With wake enabled before practice, verify that commands containing “Kairo” do nothing inside the sheet and normal wake returns on exit. Use only sample phrases and a quiet test account.

- Check that **Settings → Beta check** matches the current permissions without requesting any new ones. Try the solo route and a hosted practice session. Verify that solo runs, previous builds and invalid files cannot enter the hosted results.


- Open **Start Here.html** in each free kit. Check that the ZIP points to Downloads and the mounted DMG points to its volume. Confirm the command library works after installation.
- In the full window and pocket mode, choose Hinglish in Commands and search for “समय”. Select “Time kya hai?” and confirm Kairo waits for Return. Reopen Commands with the draft intact. Test Escape and an incoming permission review.
- Quit and relaunch manually with **Show window on launch** both off and on. Verify that a login launch stays in the background. Check Voice settings with microphone access denied.

- With wake listening on, ask for the time, then say just “Kairo” and wait for the cue before asking again. Stop a spoken answer, wait two seconds and try another question. Test the keyboard shortcut with wake listening off.
- Switch inputs mid-question. Confirm that the interrupted request is discarded and the next request works. Verify the floating icon settles while idle and wakes on hover. Repeat with Low Power Mode enabled.

- With AI and Accessibility off, save Calculator and TextEdit as Coding. Quit Calculator, relaunch Kairo and cancel a resume. Check that Calculator stays closed. Resume again and approve just Calculator. Confirm that a declined replacement and a declined deletion leave the saved list intact.
- With Accessibility enabled, try one saved TextEdit document and a window position. Check a missing display, two open windows and a replaced file. Verify the results for skipped items. Test Stop while resuming several apps.
- In a test browser profile, check Chrome import with Automation denied, a regular window and an incognito front window. Check that URL parameters and private tabs stay out. Try a manual link in Safari. Verify that only checked links are requested after a fresh review.

- In a test account, save a project name, verify recall after relaunch and decline a correction. Check that editing or forgetting a fact from Settings persists after another relaunch. Confirm the older AI chat list is unchanged.
- Choose an installed browser, approve the preference, then decline “Actually, use Chrome instead”. Check that “Open my browser” opens the approved app. Try a missing app and a stale correction. Check that no fallback app opens.

- Verify the app and probe with strict Swift builds. Run the offline checks, interface tests and the written benchmarks. Require 300/300, 90/90 and 120/120 written matches. To check microphone input separately, quit Kairo and run the [12 fixed prompts](../Benchmarks/README.md#phase-18-voice-recheck) with a consenting speaker.
- On a new macOS account, check that Quick start opens without microphone, Accessibility or screen recording requests. Compare each example with the menu bar clock, including the first spoken response. Deny the microphone once and verify that typing still works. Review **Voice settings** and try push-to-talk.
- On upgrade, verify that waking, follow-ups, AI selection and saved routines retain their values. Verify the guide can be reopened in Settings and that a real approval takes priority. Quit and relaunch.
- Test an offline local chat, then open Ollama and retry explicitly. Check that no automatic request goes to Groq. Keep private prompts, recordings, device identifiers and credentials out of reports.
- The installer tests simulate rollback on failed verification. A real installation, microphone test and first-use feedback still require a Mac. Do not count a synthetic session as an independent user.

## Prepare a GitHub source draft

1. Run the tests and `./release.sh setup`. Test the free kit on another account or Mac when available. Review the [component notices](../Distribution/Notices/Components.txt), including redistribution obligations and corresponding source for any GPL-covered code in the prebuilt speech libraries. The kit contains Swift source and prebuilt dependencies. Verify matching upstream versions and provide required source and notices before distributing. A link to the Git repository alone does not settle these obligations.
2. Push the intended commit to `Kavya-Jain-coder/Kairo` on `main`. Check GitHub Actions and SonarCloud. With GitHub CLI installed and signed in to the correct account, run `./release.sh draft` to upload a draft. This is the only source command that contacts GitHub. It checks the remote main commit and the latest push run of `check.yml`. Review third-party checks separately.
3. In GitHub Releases, verify the draft target, tag, checksum, required source materials and notes. If you add the optional source DMG, use the same SOURCE.txt revision and include the matching checksum. Keep it a draft until you finish reviewing. Publishing is a separate manual action. If a draft already exists, review it before changing the build number or retrying.

## Optional Developer ID distribution

The following sections cover an app you can drag into Applications. A Developer ID Application certificate and Apple notarization are required for this release path.

## Test the installer locally

From a clean Kairo Git checkout on your Mac, with the macOS 26 SDK or later, run

```bash
cd "$HOME/Kairo" &&
./release.sh preview
```

The script builds a separate copy of the committed project. It checks the Kokoro model against the pinned SHA-256 hash, downloading about 310 MB into staging if necessary. Allow several GB of temporary disk space. The preview signs with an ad hoc identity and enables the hardened runtime. It mounts the image read-only, checks the Applications link, app signature and model, then ejects the image. Look in `build/distribution/` for the folder ending in `Preview-…`.

Open the DMG to inspect **Start Here.html**, the app and the Applications shortcut. Eject it. **Keep this preview private.** Replacing a locally signed app with a preview can invalidate existing permissions. The local key generated by `./build.sh key` stays outside the packaging process. The preview never contacts Apple's notary service.

## Prepare Developer ID once

1. Use an [Apple Developer Program](https://developer.apple.com/programs/) membership with access to a [Developer ID Application certificate](https://developer.apple.com/developer-id/). Install the certificate and its private key in your Mac's Keychain. In Xcode, check Settings → Accounts → your team → Manage Certificates. Choose **Developer ID Application** for apps distributed outside the App Store.
2. Install current Xcode and select it in Xcode → Settings → Locations → Command Line Tools. Check that `xcrun --find notarytool` and `xcrun --find stapler` work.
3. Store your Apple notarization credentials interactively on your Mac. Use the matching team ID, Apple Account and an [app-specific password](https://support.apple.com/en-us/102654). Keep passwords, API keys and signing files out of chat, Git and shell history.

```bash
xcrun notarytool store-credentials Kairo-Notary
./release.sh doctor
```

The doctor checks the SDK, valid signing identities and access to Apple's notary history. It submits no app. If multiple certificates match, run `security find-identity -v -p codesigning` locally and set `KAIRO_DEVELOPER_ID` to the desired 40-character certificate fingerprint. To reuse another Keychain profile, set `KAIRO_NOTARY_PROFILE` to its name.

## Create the release

Review the committed version and increment the build number in Info.plist for each new release. Save the changes in Git first. From the Kairo checkout, run

```bash
./Tests/run.sh --swift-only &&
./Benchmarks/run.sh text &&
./release.sh release
```

**The last command uploads the signed app and DMG to Apple for notarization.** It signs both native libraries first, then the app with hardened runtime and entitlements for microphone input, calendars and Apple events. Users still control permissions. The script checks Apple's acceptance, staples and validates both tickets, runs Gatekeeper assessments and inspects the mounted DMG. A failed check stops the release. It never pushes to GitHub.

If Apple rejects a submission, use the printed submission ID with `xcrun notarytool log SUBMISSION_ID --keychain-profile Kairo-Notary`. Check [Apple's notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) for troubleshooting. Keep the log private until you have reviewed it.

## Before sharing

- Open the release folder in `build/distribution/`. The DMG, its SHA-256 file and SOURCE.txt must match the intended build and commit. Run `shasum -a 256 -c *.sha256` inside that folder.
- Review the [component notices](../Distribution/Notices/Components.txt) and redistribution requirements, including corresponding source for eSpeak NG and any GPL-covered portions of the bundled speech library. Verify the source matches the shipped binaries and supply required licenses, notices and source alongside the release. Generic upstream links alone do not establish compliance.
- Test an actual browser download on a clean Mac or separate account. Check Gatekeeper, installation, first launch without AI credentials and a typed time question. Then check voice input, spoken answers, follow-ups and stop. Test the permissions you use, including denial. Check that declining a proposed action leaves its target unchanged.
- Once verified, create a GitHub Release for the exact commit in SOURCE.txt. Attach the public DMG, checksum and required source materials. Include supported Macs, permission notes and known limitations. Test the download link before sharing it with your group. Keep the upgrade ZIP, previews, credentials and personal settings private.
