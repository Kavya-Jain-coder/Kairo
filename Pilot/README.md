# Kairo beta · First-use check

Start with a private rehearsal. The offline form is a checklist you fill in while using Kairo. It cannot control the app, verify the installed version or capture a microphone sample.

## Try it yourself

1. In Kairo, open **Settings → Beta check**. Check the displayed version and review your listening settings. The panel only reads settings. Turn off wake listening and follow-ups for the first tasks.
2. Open **Kairo-Pilot.html** from the matching beta kit. Choose **Run solo check**. No participant code is needed. Select **Mac was already set up** if the app was already installed.
3. Choose **Skip all voice tasks** for a short check. Ask the time by typing, then find Notes in Commands. Selecting an example should produce an editable draft. Clear it without sending.
4. Optionally repeat in a quiet room with voice. Record only outcomes, never personal prompts. Review misses and retries, restore settings and quit Kairo. No solo report is exported. Closing the form clears your practice answers.

## Prepare a hosted test

Start with two first-time volunteers and review their feedback before inviting more. Allow 10–15 minutes each plus setup and reset time. The dashboard accepts up to 20 participants per group.

1. Use a prepared Apple silicon Mac with macOS 26 or later, or [make a beta ZIP](../docs/release.md#beta-handoff) for a first install. Compare **Settings → Beta check** with the target build printed on the form. Use the host and volunteer forms from the same kit. Different source revisions must stay separate.
2. Use a clean test profile with personal apps closed, AI providers and Claude Code signed out, the clipboard cleared and no bystanders nearby. Keep Accessibility, Screen Recording, contacts and automation off. Wake and follow-ups start off on fresh installs. Check them again between sessions. Allow microphone access only if the volunteer opts in. Kairo can retain local history.
3. Use **Kairo-Pilot.html** in a browser. The small **Kairo-Volunteer.zip** is for a prepared Mac. It contains only the form and a short guide. Keep imported host results away from participants.
4. Adapt [Invite.txt](Invite.txt) for your class. Explain who can see the answers, the withdrawal contact and deadline, and a specific deletion date before asking for consent. Assign **P01** and **P02** privately. Keep any contact list separate. Never publish raw files.

## Run a session

- Open **Try Kairo** in Safari or Chrome. Let the volunteer read the consent text and choose their code. They can skip tasks, decline voice, withdraw or close the page without saving. Choose **Mac was already set up** on a prepared machine. For a separate installation study, follow the [project instructions](https://github.com/Kavya-Jain-coder/Kairo#install-kairo) with the owner’s permission and verify the same app revision. Never distribute a preview DMG or bypass Gatekeeper.
- Choose the actual voice environment. Use only non-speech background noise if present. Do not record anyone. The eleven tasks cover typing, previewing a draft, an unscripted date question, English, Hindi, Hinglish, wake, follow-up, two ways to stop and a negative instruction. Let participants choose their own words for the date. Do not suggest a phrase or correct the first attempt.
- Allow one retry for ordinary tasks. End the session if a stop or refusal fails or takes a retry. The form skips later tasks and cannot stop Kairo itself. Score **first** for immediate success, **retry** for success on the second try, **miss** for an unsuccessful attempt and **skip** for no attempt. For a spoken-answer task a text-only reply is a miss. A silent negative test is inconclusive and counts as a miss. Never approve an action or send a real message.
- **Unexpected action** — Press **Control + Option + Period**, quit Kairo and pause all sessions. An action already handed to macOS may finish. Flag the task in the form. The form records a miss and skips the remaining tasks. Investigate even if no report is shared. Stop for any incident outside a task too. Keep different app revisions in separate studies.
- Review the exact JSON together. The participant decides whether to save and privately share it. It contains the code, study version, target build, kit revision and fixed choices. Close the form, quit the app and reset the test profile between people. With permission, remove temporary downloads and app history from the test account. Store consented files outside the repository.

## Decide whether to continue

Review P01 and P02 for setup blocks and confusing prompts. A failed stop or refusal, even one that succeeds on retry, should pause recruitment until reviewed. A skipped voice task provides no evidence about voice reliability. Pause on unexpected actions, privacy concerns or difficulty ending listening. If safe and clear, continue with P03–P20. A withdrawn volunteer does not need to provide a report to continue the study. If the instructions or app change, begin a separate group and keep earlier outcomes separate.

## Review results privately

Open **Group results → Import reports**. Select one or more JSON files. Reopen and reimport the approved set after a reload. Codes are pseudonyms. A report count includes blocked sessions and cannot establish how many people completed every task. Imports reject malformed or oversized files (over 4 KiB), unexpected fields, inconsistent answers, old study versions and different target builds or kit revisions. The revision identifies the form. The person running the session still needs to compare it with the installed build.

- One code contributes once. Identical repeats are ignored. Conflicting copies make counts provisional and disable summary and print buttons. Check both copies for incidents, resolve which report was intended, clear results and reimport the agreed set. Clearing the view leaves files on disk.
- First-try ratios exclude skips. A dash means zero attempts. Each row counts one outcome per person per task. Room totals pool voice tasks, so one person may contribute up to nine outcomes. Language groups cover only the unscripted date task. Permission feedback is subjective. Separate preinstalled and independent setup by importing those groups separately.
- **Save summary** downloads a Markdown report without codes. Review small groups for identification risk before sharing. **Print or save PDF** omits the code grid. Check browser headers and file paths. For withdrawals, remove the matching report, reimport the remaining files and replace prior summaries. Delete raw files, code mappings and summaries on the agreed date.
- These self-reports describe a small first-use sample. They cannot establish speech recognition accuracy, general safety or population-wide success rates. Share counts, skipped tasks, limitations and what you will change. Never count synthetic test fixtures as real participants.

## Build from the repository root

```bash
python3 Pilot/pack.py
open build/pilot/Kairo-Pilot.html
```

Pack from a clean Git checkout for a revision label. An uncommitted working copy produces a development form for practice. The packer also creates `build/pilot/Kairo-Volunteer.zip`. The page restricts scripts and styles to the embedded contents. No web server is needed. With [Playwright installed](https://github.com/Kavya-Jain-coder/Kairo/blob/main/docs/guide.md), run `python3 Tests/pilot.py` to exercise the form with temporary synthetic data.
