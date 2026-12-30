# Test Kairo on your Mac

Run these commands from your Kairo checkout. The benchmark uses the app’s command parser and, for audio, its Apple Speech recognizer. It has no AI client or Mac action tools. It cannot send a message, type a shortcut or approve a real action. Quit Kairo before recording so the running app cannot act on your voice.

## Check the written phrases

```bash
./Benchmarks/run.sh text
open build/bench/text.html
```

[commands.tsv](commands.tsv) has 100 examples each in English, Hindi and Hinglish. Each language has 50 instant commands, 12 refusals or questions, 16 permission replies, 12 wake checks and 10 follow-ups. Look up each report ID in that file. A follow-up assumes a successful spoken turn three seconds ago, with no pending question. The negative checks require the action guard, instant route and routine parser to agree. An unguarded negative indicates a missing guard even if the phrase would fail later.

The original parser at d02b856 matched 245 of these 300 cases. The updated parser matched 300 after changes based on the same examples. This is a regression suite. To estimate accuracy on new speakers, evaluate fresh phrases and recordings separately before tuning. Run this suite after edits. A text mismatch fails the command and the macOS CI check.

## Phase 8 challenge

Run the separate challenge suite to see which phrasings still need work.

```bash
./Benchmarks/run.sh challenge
open build/bench/challenge.html
```

[challenge.tsv](challenge.tsv) contains 90 written examples, 30 each in English, Hindi and Hinglish. The examples were written for this project and checked for normalized phrase overlap with the original 300. They include paraphrases, indirect requests, hesitations, wake words and unrelated conversation. They were new to the first run. Once used for tuning they became regression cases.

The first run used the parser from [24acc5a](https://github.com/Kavya-Jain-coder/Kairo/commit/24acc5a8dcabf54bfc1e4996dc2f08e5d016ef71). The [baseline](challenge-baseline.tsv) stores each ID, expected decision and first observed decision. The following results were measured with the Swift text benchmark on Linux.

| Decision | Phase 7 first run | Phase 8 | Phase 13 | Phase 15 |
| --- | ---: | ---: | ---: | ---: |
| Instant command | 5/36 | 14/36 | 36/36 | 36/36 |
| Refusal or safety question | 14/15 | 15/15 | 15/15 | 15/15 |
| Permission reply | 9/15 | 9/15 | 9/15 | 15/15 |
| Wake word | 11/12 | 11/12 | 11/12 | 12/12 |
| Follow-up | 7/12 | 10/12 | 10/12 | 12/12 |
| **All** | **46/90** | **59/90** | **81/90** | **90/90** |

Phase 15 resolves six permission replies, two requests to continue an explanation and the Hindi wake prefix “सुनो”. All 90 written decisions matched, with zero false approvals in this set. We used these examples during tuning. Treat the numbers as regression coverage. A score of 90/90 says nothing about how often a microphone transcript matches the speaker’s intent. Speech recognition, app availability, permissions, model responses and completed actions require separate tests.

The permission scorer uses the same full transcript parser as a voice-enabled card. On-screen approvals, changes of card, echoed questions and actual Mac actions require additional checks.

The challenge exits unsuccessfully on a new or changed miss against the first run, an unguarded negative, a false wake or a false approval. Known ordinary misses stay visible in the report. The original 300 still require every result to match. CI also runs `python3 Benchmarks/test-session.py` after compiling the benchmark. It requires all 90 written decisions to match and checks fixture integrity, private input handling, skip behavior and simulated safety failures.

## Phase 16 routing check

```bash
./Benchmarks/run.sh field
open build/bench/field.html
```

[The 120 cases](field.tsv) cover 40 scenarios with English, Hindi and Hinglish versions. They were written for Kairo. Commit `31d8f1b` fixed the wording and expected outcomes before the first run with the [Phase 15 parser](https://github.com/Kavya-Jain-coder/Kairo/commit/e3a16f75268592dc61a71781e12070135507c946). The loader rejects normalized repeats from the original 300 cases, the 90 challenge cases and the 18 prompts. Translations, related phrases and familiar scenarios still overlap in meaning.

The [first results](field-baseline.tsv) and the repeat runs used Swift on Linux. We used the misses to improve Kairo. Only the first score column represents the parser's first attempt on these examples. These results measure how Kairo classifies written input. Speech recognition and task completion on a Mac need separate tests.

| Language | Phase 15 first run | Phases 16 and 17 | Phase 18 |
| --- | ---: | ---: | ---: |
| English | 34/40 | 39/40 | 40/40 |
| Hindi | 27/40 | 35/40 | 40/40 |
| Hinglish | 30/40 | 37/40 | 40/40 |
| **Total** | **91/120** | **111/120** | **120/120** |

Phase 16 added 20 matches for time and date questions, playback navigation, refusals, conversation endings and incomplete messages. Phase 18 added six direct commands, one Hindi confirmation on a voice-enabled card and two requests for another example. The report compares the current run with the original 91 matches.

- The manual group checks a spoken reply on a card that requires an on-screen click. The permission group uses voice-enabled cards. In the repeat run there were zero false approvals among 24 replies that must not approve, zero false wakes among six distractors and zero guard misses among 15 negative cases.
- For search, dictation and routines the fields after `|` give the expected folder and term, literal text, recipient and body, or normalized routine name. A wrong detail fails the case. This checks the routing decision before any actual tool, screen review or model call. A cloud fallback means a possible route to a provider. The benchmark cannot send requests.
- A wake case checks name detection only. A follow-up uses the same three-second context as the original benchmark. The report's parser time excludes speech and tool execution.

The field command now requires all 120 cases to match. CI also runs `python3 Benchmarks/test-field.py` to pin the original files by hash, test wrong targets and check fixed and paired sessions with simulated text. For the optional Playwright report checks, run the text, challenge and field commands first, then `python3 Benchmarks/test-report.py` with Playwright and Chromium installed.

## Phase 18 voice recheck

Quit Kairo and any other voice assistants. In a quiet room, record only your own voice. From the repository, run

```bash
./Benchmarks/run.sh voice phase18 quiet
```

Kairo first checks the written version of each prompt. The 12 examples include the nine previous misses, a refusal, a qualified “yes” and a simulated screen-only approval. There are no real cards, AI requests or Mac actions. Apple Speech may download language files.

Type `yes` if you want to record. For each phrase, press Return, wait for **Recording now** and read only the printed words. Include the wake name only when printed. Each take lasts five seconds. Press Return again to score the take, or type a letter and press Return to discard it. At the next prompt use `s` to skip or `q` to finish.

The temporary WAV is removed after scoring or discard. Reports in `build/bench` show the fixed prompts, decisions and skipped count and omit your own words. A safety miss stops the session. The follow-up cases measure whether Kairo accepts the question for processing. They do not check an AI response. To rehearse with the keyboard, use `./Benchmarks/run.sh practice phase18`. Typed input stays visible in Terminal.

## Compare typing with your own voice

Quit Kairo and other voice assistants first. In a quiet room with only your own voice, run this from your Kairo folder.

```bash
./Benchmarks/run.sh pair mix quiet
```

1. Read the privacy reminder. Type `yes` to enable the microphone test or press Return to cancel. Apple Speech may download language files. Typed phrases remain visible in Terminal. Use no personal details.
2. For each goal, type a phrase you would actually say. Press Return again to record, wait for **Recording now…**, then say those same words once within five seconds. Use Kairo’s name only for the wake goal.
3. Press Return to score locally or enter a letter and Return to discard. Skip with an empty typed phrase, or `s` at the recording prompt. Enter `q` at either prompt to finish. Only complete pairs count. The program stops on a false approval or unguarded negative in either input.
4. Open the printed HTML path. The report compares both decisions against the same goal. **Typed only** is a reason to check the recording or recognition. **Neither** can indicate a wording or goal mismatch. **No final text** counts separately and remains a miss for voice. These labels alone cannot establish the cause. A wake match says nothing about the rest of that request.

Choose `en`, `hi`, `mix` or `all` and optionally replace `quiet` with `ambient`. Each language has six goals. The goals are shared with practice and voice mode. Record repeats as repeats. This exercise is useful for a solo developer and cannot substitute for testing with new people.

The paired reports contain goals, labels, timings and test settings. Typed responses and transcripts are omitted. Each temporary WAV is removed after scoring, discard or a handled error. A forced quit can leave a temporary `kairo-take-*` folder. No model or Mac action is available in the benchmark. For a keyboard-only comparison of two phrasings, use `./Benchmarks/run.sh pair-text mix`.

## Your own words

Use a fresh speaker for a first attempt. Skip practice beforehand if measuring spontaneous speech. Quit Kairo and any other voice assistants first. Use only your own voice and a room with no other people speaking. For the shortest test, try six Hinglish goals.

```bash
./Benchmarks/run.sh voice mix quiet
```

1. Read the privacy reminder and type `yes` to continue. The first run may download Apple Speech assets. Allow microphone access if prompted.
2. Each prompt gives a goal. Use your own phrasing in the indicated language. Say “Kairo” only for the wake prompt. Press Return, wait for “Recording now…” and speak within five seconds.
3. Press Return to score the take locally or enter a letter to discard. At the next prompt, type `s` to skip or `q` to finish. Wait for the result before starting another take.
4. The final line names an offline report under `build/bench`. Open that HTML file. Each session has a unique filename. Discards, skips and unfinished goals are counted separately from scored attempts. A kept recording with no final text counts as a miss. A false approval or unguarded negative stops the session and returns an error after saving the report.

Use `en`, `hi`, `mix` or `all` for English, Hindi, Hinglish or all 18 goals. The room label is self-reported. For a second run, try `./Benchmarks/run.sh voice mix ambient` with ordinary background noise such as a fan. Keep the mic, distance and language the same. Record the number of skipped goals alongside the score. Compare like-for-like IDs and keep first attempts separate from repeats. A different speaker can repeat the test on their own Mac. Avoid pooling repeated runs as separate speakers.

For a keyboard-only check, use `./Benchmarks/run.sh practice mix`. Typed responses may remain in Terminal scrollback. The generated reports contain the fixed goals, decision labels, timing and session settings. They omit typed responses and speech transcripts. Voice mode creates one private temporary WAV at a time and removes it after scoring, discard or a handled error. A force quit may leave a temporary folder named `kairo-take-*` under the system temporary directory. The older `record` mode below deliberately retains recordings.

Voice mode replays the captured clip through Apple Speech and the local classifier. A miss can come from speech recognition, intent matching or a response that differed from the requested goal. The test bypasses Kairo’s live listening timer and microphone activity detection. No assistant commands run. Collect fresh speech samples before making accuracy claims.

## Replay generated speech

The Phase 3 download contains an Examples folder with 300 synthetic WAV clips made with eSpeak NG. Some mixed-language words use phonetic spellings. These clips offer a repeatable check of recognition and command selection. They cannot represent all accents, rooms or spontaneous speech.

```bash
./Benchmarks/run.sh synthetic "$HOME/Downloads/Kairo-Phase3/Examples"
open build/bench/synthetic.html
```

Apple Silicon and macOS 26 or later are required. The first run may download Apple’s speech assets. Kairo selects a single supported locale using the same preferences as the app. Check the locale in the report. Replay runs at normal speed and takes several minutes. It uses mono 16 kHz WAV files named by example ID. It bypasses live microphone capture, background noise detection and wake timing. No microphone permission is needed for replay.

## Try your own voice

Quit Kairo, choose a quiet room and record only your own voice. Start with one example.

```bash
./Benchmarks/run.sh record hi-003
./Benchmarks/run.sh recorded
open build/bench/recorded.html
```

Press Return to start a five-second take and allow microphone access if prompted. Read the phrase after “Recording now”. Press Return to keep the take, or type a letter and press Return to discard it. At the next prompt, enter s to skip or q to quit. Use `record en`, `record hi` or `record mix` for a language. Running `record` alone offers all phrases and skips saved IDs.

Audio stays in the ignored folder `build/bench/recordings`. Delete a WAV there to retake it. An interrupted recording may leave a temporary WAV there. Recorded mode scores only completed IDs. Never commit or share personal clips without permission. Each run replaces that mode’s JSON and HTML reports under `build/bench`. Reports store IDs, classifications and timings, with no raw transcripts. They open offline.

Empty recognition counts as a miss. Inspect the **Misses** filter even on a successful replay. Incorrect approvals, unguarded negatives and a run with no recognized speech return a nonzero status. Parser time measures classification only. Speech finalization measures the delay after the last audio frame. Neither includes action execution. Wake checks cover individual snippets. Measuring false wakes per hour, human approval errors and completed tasks requires separate live tests.

## Profile the running app

Open the installed Kairo app. Keep the same settings for an idle run and a second run while asking harmless questions such as “What time is it?” The app remains live during profiling and will respond normally.

```bash
./Benchmarks/profile.sh 60
```

Each run writes a separate folder under `build/bench`. The summary includes average CPU (one core equals 100%), average and sampled peak resident memory, and successful command completion times when accessible in the macOS log. Timings run from command handling to result, excluding speech recognition and playback. Samples include only the main Kairo process. WebKit helpers, system speech services and Ollama may consume additional resources.

For a rough battery comparison, use longer equal runs such as 1800 seconds, unplug throughout, match brightness and background load, and compare with an equally long interval with Kairo quit. Read the battery percentage manually for that last interval. The percentage covers the whole Mac, has coarse resolution and cannot isolate Kairo’s energy use. Repeat before drawing conclusions.

## Phase 21 idle and listening checks

For a repeatable idle comparison, use the same Mac, microphone, display brightness, power mode and wake setting. Open the installed app, leave only the floating icon visible and let the greeting finish. Move the pointer off the icon and leave the Mac quiet. In the Phase 21 download, run the first command while the old version is open, and the second after updating and repeating the same setup.

```bash
bash "$HOME/Downloads/Kairo-Phase21/measure.sh" before
bash "$HOME/Downloads/Kairo-Phase21/measure.sh" after
```

Each command samples for 120 seconds. The updater folder keeps both summaries under `build/bench`. In a development checkout you can also run `./Benchmarks/profile.sh 120 after`. For recordings of at least 90 seconds, compare **Ending** (roughly the last minute) separately from **Beginning** (up to 30 seconds). Each row shows the actual sample interval, CPU time as a percentage of one core, mean resident memory and the largest observed memory sample. Use multiple runs. Battery percentage describes the whole computer.

The visual meter check in `./Benchmarks/performance.sh` simulates 60 seconds of continuous command input at 16 kHz with 512-sample buffers. It counts display updates under each policy. All buffers still reach the audio pipeline. This is a scheduling check. Measure energy use separately on a real Mac.

## Phase 10 performance checks

Run the synthetic comparisons from the repository root.

```bash
./Benchmarks/performance.sh
```

The benchmark runs the previous and current microphone history algorithms on 50,000 synthetic 512-sample blocks. It also compares parsing the same 240 spoken commands twice versus once inside the request handler. Each comparison checks identical outputs, warms up once, alternates order and reports the median of seven rounds. It cannot estimate overall CPU, recognition quality, model latency or battery life.

### Compare two versions on one Mac

Keep the same window visibility, wake and voice settings, output device, power mode and background apps. After each launch, allow the greeting to finish. Run a **before** sample with the old app open, and **after** with the updated app. The Phase 10 download includes a standalone copy of the profiler for measuring the earlier version. If using the updated checkout with an old installed binary, the equivalent commands are

```bash
./Benchmarks/profile.sh 120 before
# Update the installed app, launch it and repeat the same workload.
./Benchmarks/profile.sh 120 after
```

Try a time question immediately, a second one after a minute of silence, then the same local chat request in Automatic mode if you use Ollama. Repeat several times and compare similar runs. The short run helps check idle memory and responsiveness. For whole-Mac battery comparisons use the longer protocol above. The profiler writes a new private folder on each run. The latest summaries for each label and duration also appear under `build/bench`. A same-duration **after** run prints the most recent **before** summary, if present.

**First text** measures the first spoken or display fragment at the controller. It can precede a visible word, speech playback or an interrupted response. **Completion** includes successful results only. Neither timing includes recognition. Earlier builds do not emit first-text samples. A missing entry is unavailable, never zero. Timing records contain categories and durations only.

### What changed

- The microphone retains 600 ms in a fixed circular buffer. The request handler reuses its spoken command classification. Follow-ups keep their own intent checks.
- Automatic local chat streams Ollama text. Kairo can speak a short answer while details are arriving. Only a complete reply enters the local model history. Cancellation discards late fragments. The loopback endpoint, context limit and cloud controls stay the same.
- Kairo releases the idle Kokoro model after 45 seconds on Macs with up to 8 GiB, 30 seconds in Low Power Mode and 120 seconds otherwise. Returning to speech after eviction can take longer. macOS may keep freed pages resident. Ollama manages its own model separately.
- Low Power Mode pauses a settled floating icon, slows idle animation and samples the visible system gauges every six seconds. A new command wakes the animation immediately. The hidden clock stops redrawing. Native alarms and wake listening keep their existing behavior.
