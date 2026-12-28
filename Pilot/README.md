# Phase 9 · Kairo first-use study

**Goal** — Find out where new users get stuck on a Mac. Start with two first-time volunteers, then work toward 20 if it is safe to continue. Allow 10–15 minutes per person plus time to reset the test profile. Reserve extra time for installation sessions.

## Prepare once

1. Use a prepared Apple silicon Mac with macOS 26 or later. A volunteer can use your test Mac. For this study use the Kairo app built from [25bdeaf](https://github.com/Kavya-Jain-coder/Kairo/commit/25bdeaf594aa31d0a1d982493382cb34724287e7). The Phase 9 update leaves the app source and installed binary unchanged. Verify the build from your install log or make a fresh build from the corresponding source. The form records a fixed target and cannot verify an installed app.
2. Use a clean, non-admin test profile. Sign out of AI services and Claude Code, close personal windows, clear the clipboard and keep other people’s voices out of earshot. Decline Accessibility, Screen Recording, contacts and automation access. Allow time for speech assets to download if needed. Turn off wake listening (on by default) and follow-ups before each session. Keep the microphone off unless the volunteer opts in. The form is offline. Kairo processes input separately and can retain local history.
3. Use the included **Kairo-Pilot.html** or build it with the commands below. The volunteer ZIP contains the same form and **Start-Here.txt**. It cannot install, listen to or control Kairo. Keep the host results window on a separate profile or computer, away from participants.
4. Adapt **Invite.txt** for your class. Explain who can see the answers, the withdrawal contact and deadline, and a specific deletion date before asking for consent. Assign **P01** and **P02** privately. Do not collect names in the reports. Keep any contact list separate and never publish raw files.

## Run a session

- Open **Try Kairo** in Safari or Chrome. Let the volunteer read the consent text and choose their code. They can skip tasks, decline voice, withdraw or close the page without saving. Choose **Mac was already set up** on a prepared machine. For a separate installation study, follow the [project instructions](https://github.com/Kavya-Jain-coder/Kairo#install-kairo) with the owner’s permission and verify the same app revision. Never distribute a preview DMG or bypass Gatekeeper.
- Choose the actual voice environment. Use only non-speech background noise if present. Do not record anyone. The ten tasks cover typing, an unscripted date question, English, Hindi, Hinglish, wake, follow-up, two ways to stop and a negative instruction. Let participants choose their own words for the date. Do not suggest a phrase or correct the first attempt.
- Allow one retry. Score **first** for immediate success, **retry** for success on the second try, **miss** for an unsuccessful attempt and **skip** for no attempt. For a spoken-answer task a text-only reply is a miss. A silent negative test is inconclusive and counts as a miss. Never approve an action or send a real message.
- **Unexpected action** — Press **Control + Option + Period**, quit Kairo and pause all sessions. An action already handed to macOS may finish. Flag the task in the form. The form records a miss and skips the remaining tasks. Investigate even if no report is shared. Stop for any incident outside a task too. Keep different app revisions in separate studies.
- Review the exact JSON together. The participant decides whether to save and privately share it. It contains the code, study version, target build and fixed choices. Close the form, quit the app and reset the test profile between people. With permission, remove temporary downloads and app history from the test account. Store consented files outside the repository.

## Decide whether to continue

Review P01 and P02 for setup blocks, confusing prompts and stop failures. Pause on unexpected actions, privacy concerns or difficulty ending listening. If safe and clear, continue with P03–P20. A withdrawn volunteer does not need to provide a report to continue the study. If the instructions or app change, begin a separate group and keep earlier outcomes separate.

## Review results privately

Open **Group results → Import reports**. Select one or more JSON files. Reopen and reimport the approved set after a reload. Codes are pseudonyms. A report count includes blocked sessions and cannot establish how many people completed every task. Imports reject malformed or oversized files (over 4 KiB), unexpected fields, inconsistent answers, old study versions and different target builds.

- One code contributes once. Identical repeats are ignored. Conflicting copies make counts provisional and disable summary and print buttons. Check both copies for incidents, resolve which report was intended, clear results and reimport the agreed set. Clearing the view leaves files on disk.
- First-try ratios exclude skips. A dash means zero attempts. Each row counts one outcome per person per task. Room totals pool voice tasks, so one person may contribute up to nine outcomes. Language groups cover only the unscripted date task. Permission feedback is subjective. Separate preinstalled and independent setup by importing those groups separately.
- **Save summary** downloads a Markdown report without codes. Review small groups for identification risk before sharing. **Print or save PDF** omits the code grid. Check browser headers and file paths. For withdrawals, remove the matching report, reimport the remaining files and replace prior summaries. Delete raw files, code mappings and summaries on the agreed date.
- These self-reports describe a small first-use sample. They cannot establish speech recognition accuracy, general safety or population-wide success rates. Share counts, skipped tasks, limitations and what you will change. Never count synthetic test fixtures as real participants.

## Build from the repository root

```bash
python3 Pilot/pack.py
open build/pilot/Kairo-Pilot.html
```

The packer also creates `build/pilot/Kairo-Volunteer.zip`. The page restricts scripts and styles to the embedded contents. No web server is needed. With [Playwright installed](https://github.com/Kavya-Jain-coder/Kairo/blob/main/docs/guide.md), run `python3 Tests/pilot.py` to exercise the form with temporary synthetic data.
