# Kairo first-use study

Use **Kairo-Pilot.html** in a browser on a Mac. The file includes the participant form and a local results view. It works offline. It cannot run Kairo, stop Kairo, listen to the microphone or collect results from another computer. It does not install the app.

## Host checklist

1. Invite up to 20 volunteers who have never used Kairo. Start with two people, review any difficulties, then continue if safe. Assign **P01** through **P20** privately, once each. Use one Kairo revision for a group and note it separately. This first study targets the app at commit `ae0c947`.
2. Use a separate, non-admin test account on an Apple silicon Mac running macOS 26 or later. Close personal windows, clear sensitive clipboard contents and leave cloud providers and Claude Code signed out. Do not share accounts, API keys or your personal settings. Start each person with a clean test profile. A preinstalled Mac is fine for interaction tests. Select **Mac was already set up** so it does not count as an independent installation.
3. To study setup, use the [project installation instructions](https://github.com/Kavya-Jain-coder/Kairo#install-kairo) on a compatible Mac with the owner's permission. Never share a preview DMG or bypass Gatekeeper. Until a verified release is available, prefer a supervised source build on a prepared test Mac. Keep setup methods separate when comparing groups.
4. Explain the purpose, voluntary participation, recipients and deletion date. Ask for consent before starting. No need for screen recording, Accessibility, personal files or a cloud account. Microphone access is optional. Kairo may keep local history and process spoken input separately from the form. Allow macOS speech assets to finish downloading if needed. Keep other people's conversations out of earshot.
5. Open the HTML in Safari or Chrome. Choose **Try Kairo**, enter the assigned code and let the volunteer work through the prompts. Do not coach the first attempt. Allow one retry per task. Record a skip for an unattempted task. Record a miss if a task was attempted and did not work. Audio tasks require an audible answer. Respect the participant's decision to skip or stop.
6. If Kairo takes an unintended action, press **Control + Option + Period** in Kairo, quit the app, select **Unexpected action** in the form and pause the pilot. The form only records the incident. A completed action cannot be undone by the form. Check the outcome before resuming. For any incident outside a task, stop and review it separately.
7. At the end, review the exact report together. **Save report** downloads a small `Kairo-P01.json` file. The participant decides whether to share it privately. Keep it outside Git. Avoid group chats, identifying details and audio recordings. Close the page, quit Kairo and restore permissions between sessions. Remove downloads and local test data from the test account with the owner's consent.

## Read the results

In a separate host window open **Group results → Import reports**. Select the JSON files together or in batches. Only use files from this study and one build. Codes are pseudonyms, not proof of identity. Keep any code mapping separately. Imports reject unexpected fields, invalid answers, incompatible schemas, malformed JSON and files over 4 KiB. The first valid report per code counts. Review collisions for incidents, clear the results and reimport the intended set if needed.

- **First try** is the number who succeeded immediately divided by people who attempted the task. A dash means nobody attempted it. People who could not complete setup remain in the session count. Missing tasks count as skips.
- **Retry** means a later success. **Miss** includes a failed attempt or flagged incident. Inspect setup problems, language differences, stop failures and any unexpected actions before planning changes.
- These are self-reported task outcomes. The voice prompts also depend on audio output. Twenty volunteers and one phrase per language cannot establish general speech accuracy, false wake rate or production safety.
- **Print or save PDF** creates a local summary using the browser print dialog. Review codes and any browser-added headers before sharing. Reloading or clearing removes the in-memory dashboard. Delete response files and exported summaries on the agreed date.

## Rebuild the portable file

From the repository root with Python 3, run

```bash
python3 Pilot/pack.py
open build/pilot/Kairo-Pilot.html
```

The packer embeds the local stylesheet and script and restricts the page to those exact contents. Share only the generated HTML or a ZIP containing it. No web server or tracking service is needed. For automated checks, use the [Playwright setup](../docs/guide.md) and run `python3 Tests/pilot.py` after packaging. The test uses synthetic sessions and temporary downloads.
