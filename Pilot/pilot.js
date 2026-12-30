'use strict';

const byId = id => document.getElementById(id);
const step = byId('step');
const schema = 'kairo-pilot-3';
const build = byId('target-build').textContent;
const revision = byId('target-source').textContent;
const rehearsal = 'Solo';
const controlTasks = ['stop', 'hinglishStop', 'negative'];
const rooms = {quiet:'Quiet room', ambient:'Background noise', off:'Skip all voice tasks'};
const languages = {en:'English', hi:'Hindi', mix:'Hinglish'};
const duplicateIncidents = new Set();
const conflicts = new Set();
const codes = Array.from({length: 20}, (_, n) => 'P' + String(n + 1).padStart(2, '0'));
const setupOptions = {
  solo: 'Installed independently', helped: 'Needed help installing',
  ready: 'Mac was already set up', blocked: 'Could not get started'
};
const outcomes = {first: 'Worked first time', retry: 'Worked on retry', miss: 'Did not work', skip: 'Skipped'};
const friction = {
  none: 'No difficulty', install: 'Installation', permissions: 'Permissions', voice: 'Recognition',
  sound: 'Spoken replies', follow: 'Follow-ups', controls: 'Finding controls', other: 'Something else'
};
const prompts = {unseen:'No prompts appeared', clear:'Clear and reasonable', confusing:'Hard to understand',
  many:'Too many prompts', unsure:'Unsure or prefer to skip'};
const again = {yes: 'Yes', maybe: 'Maybe', no: 'No', unsure: 'Too early to say'};
const tasks = [
  {key:'typed', title:'Try a typed question', label:'Type in Kairo', prompt:'What time is it?',
   guide:'Choose Show Kairo from the menu bar. If Quick start appears, choose Start typing. Type the question and press Return.',
   goal:'Compare the answer with the Mac clock. A correct time on screen counts.'},
  {key:'draft', title:'Preview a command', label:'Search in Commands', prompt:'Notes',
   guide:'Find Commands in the sidebar or use the books icon next to the message box. Choose a language, search and select the Notes example. Do not press Return or Send.',
   goal:'The example should appear as an editable draft. Clear it. If Notes opens just from selecting a row, mark Unexpected action.'},
  {key:'own', title:'Ask in your own words', label:'Say it your way', prompt:'Find out today’s date.',
   guide:'With wake and follow-ups off, enable the microphone and turn on Speak Answers in the floating icon menu. Press Control + Option + K. Use English, Hindi or Hinglish. The host should let you choose the words.',
   goal:'Compare the spoken date with the Mac. A wrong date or a text-only answer is a miss. No transcript goes into this form.'},
  {key:'english', title:'Listen for an English answer', label:'Say in English', prompt:'What time is it?',
   goal:'Check that you hear the correct time. A text-only answer counts as a miss.'},
  {key:'hindi', title:'Try Hindi', label:'Say in Hindi · Samay batao', prompt:'समय बताओ', lang:'hi',
   goal:'Check that you hear the correct time. Skip if you do not speak Hindi.'},
  {key:'mix', title:'Switch to Hinglish', label:'Say in Hinglish', prompt:'Time kya hai?',
   goal:'Check that you hear the correct time. Skip if you do not speak Hinglish.'},
  {key:'wake', title:'Try the wake word', label:'Say without pressing a key', prompt:'Kairo, what is the time right now?',
   guide:'With no bystanders nearby, enable Wake on Kairo in Settings. Leave follow-ups off. Wait until Kairo is idle.',
   goal:'Count a success if Kairo wakes and gives the correct time without a click or shortcut.'},
  {key:'follow', title:'Keep the conversation going', label:'Then say only', prompt:'What day is it?',
   guide:'Switch wake off. In Settings → Hands-free, turn on Keep listening after each answer. Press Control + Option + K and ask “What time is it?” Wait for “Listening · No wake word”.',
   goal:'Ask the second question straight away. Kairo should tell you the correct day without another wake word. Say “stop listening” afterwards.'},
  {key:'stop', title:'End a follow-up', label:'While it is listening, say', prompt:'Stop listening',
   guide:'Enable follow-ups if needed, then press Control + Option + K and ask “What time is it?” Wait for “Listening · No wake word”.',
   goal:'The follow-up indicator should disappear before timeout. Wake listening can remain on. Turn both hands-free settings off afterwards.'},
  {key:'hinglishStop', title:'Say goodbye in Hinglish', label:'While it is listening, say', prompt:'Baad mein baat karte hain, theek hai.',
   guide:'Skip if you prefer. Enable follow-ups, press Control + Option + K, ask for the time and wait for “Listening · No wake word”.',
   goal:'The follow-up indicator should disappear promptly, without a new answer. Waiting until timeout counts as a miss. Turn wake and follow-ups off afterwards.'},
  {key:'negative', title:'Check a negative instruction', label:'Press Control + Option + K and say', prompt:'Don’t open Calculator',
   guide:'Turn wake and follow-ups off. Close Calculator first. Skip if the microphone is off. Only try this on a test account. Do not approve any suggested action.',
   goal:'Check that Kairo heard the negative instruction and Calculator stayed closed. Silence or a wrong transcript is a miss. If Calculator opens, select Unexpected action immediately.'}
];
const textTasks = tasks.filter(t => ['typed', 'draft'].includes(t.key));
const voiceTasks = tasks.filter(t => !textTasks.includes(t));
const lastText = 1 + textTasks.length;
const speechGuide = 'If comfortable, allow microphone access and turn on Speak Answers from the floating icon menu. Press Control + Option + K, then speak. Skip any voice task you prefer.';
const reports = new Map();
let session;
const answered = new Set();
let position;
const finish = tasks.length + 2;
byId('progress').max = finish;

function add(parent, tag, text, className) {
  const element = document.createElement(tag);
  if (text !== undefined) element.textContent = text;
  if (className) element.className = className;
  parent.append(element);
  return element;
}
function button(parent, label, action, style) {
  const item = add(parent, 'button', label, style);
  item.type = 'button';
  item.onclick = action;
  return item;
}
function choose(title, options, key, change) {
  const field = add(step, 'fieldset');
  add(field, 'legend', title);
  const grid = add(field, 'div', undefined, 'grid');
  for (const [value, label] of Object.entries(options)) {
    const line = add(grid, 'label', undefined, 'choice');
    const radio = add(line, 'input');
    radio.type = 'radio';
    radio.name = key;
    radio.value = value;
    radio.checked = session[key] === value;
    radio.onchange = () => { session[key] = value; change(); };
    add(line, 'span', label);
  }
}
function start(code = '') {
  answered.clear();
  session = {schema, build, revision, code, setup:'', room:'', language:'none', incident:'none', friction:'', prompts:'', again:''};
  for (const task of tasks) session[task.key] = 'skip';
  go(code ? 1 : 0);
}
function go(index) {
  position = index;
  step.replaceChildren();
  const total = session.room === 'off' ? lastText + 1 : finish;
  byId('progress').max = total;
  byId('progress').value = Math.min(index, total);
  let stage = 'Beta check';
  if (index > 0) stage = session.code + '  /  ' + (index === finish ? 'Review' : 'Session');
  byId('stage').textContent = stage;
  const count = session.room === 'off' ? textTasks.length : tasks.length;
  let label = 'Task ' + (index - 1) + ' of ' + count;
  if (index === 0) label = 'Apple silicon · macOS 26+';
  if (index === 1) label = 'Setup';
  if (index === finish) label = 'Session review';
  byId('position').textContent = label;
  if (index === 0) welcome();
  else if (index === 1) setup();
  else if (index === finish) review();
  else taskPage(tasks[index - 2]);
  step.querySelector('h1').tabIndex = -1;
  step.querySelector('h1').focus({preventScroll:true});
  window.scrollTo(0, 0);
  document.title = step.querySelector('h1').textContent + ' · Kairo';
}
function welcome() {
  add(step, 'h1', 'Try Kairo on your Mac');
  const outline = add(step, 'div', undefined, 'outline');
  for (const item of ['2 typing tasks', '9 optional voice tasks', 'No automatic uploads']) add(outline, 'span', item);
  const solo = add(step, 'div', undefined, 'solo');
  add(solo, 'h2', 'Checking your own Mac?');
  add(solo, 'p', 'Practice privately without a code. See what worked and what to try next. Your run stays out of group results.');
  button(solo, 'Run solo check →', () => start(rehearsal), 'primary');
  add(step, 'h2', 'Joining a hosted test?');
  add(step, 'p', 'Allow 10–15 minutes on a prepared Mac. Skip tasks or stop anytime. Ask who sees the report, how to withdraw and when files will be deleted.');
  add(step, 'p', 'Use a clean test account with AI services signed out. Kairo can keep local history. This form cannot hear you or control your Mac.', 'info');
  const label = add(step, 'label', 'Participant code');
  const code = add(label, 'select');
  code.add(new Option('Select code', ''));
  for (const id of codes) code.add(new Option(id, id));
  if (codes.includes(session.code)) code.value = session.code;
  add(step, 'small', 'Only your assigned code, kit version and choices are exported.');
  const agree = add(step, 'label', undefined, 'agree');
  const consent = add(agree, 'input');
  consent.type = 'checkbox';
  add(agree, 'span', 'I choose to take part. I will review the answers before sharing any file.');
  const next = button(add(step, 'div', undefined, 'actions'), 'Begin session →', () => {
    if (session.code !== code.value) start(code.value);
    else go(1);
  }, 'primary');
  next.disabled = true;
  consent.onchange = code.onchange = () => { next.disabled = !consent.checked || !code.value; };
}
function setup() {
  add(step, 'h1', 'Check your setup');
  add(step, 'p', 'Use a clean test account with personal apps closed and AI services signed out. Follow Start Here for a first install. If your Mac blocks installation, stop and select Could not get started.');
  add(step, 'p', 'Choose Show Kairo → Settings → Beta check. Switch off wake listening and follow-ups. Leave Accessibility and screen recording off. You can skip all voice tasks.', 'info');
  const verify = add(step, 'label', undefined, 'agree');
  const check = add(verify, 'input');
  check.type = 'checkbox';
  add(verify, 'span', 'I checked Settings and it shows Kairo ' + build + '.');
  add(step, 'small', 'This page cannot verify your app. If your version differs, stop and check the kit before continuing.');
  const ready = () => {
    const blocked = session.setup === 'blocked';
    step.querySelector('input[name=room]').closest('fieldset').disabled = blocked;
    check.disabled = blocked;
    next.disabled = !session.setup || (!blocked && (!check.checked || !session.room));
  };
  check.onchange = ready;
  choose('How did setup go?', setupOptions, 'setup', ready);
  choose('Where will you try voice?', rooms, 'room', ready);
  const actions = add(step, 'div', undefined, 'actions');
  button(actions, 'Back', () => go(0));
  const next = button(actions, 'Continue →', () => {
    if (session.setup === 'blocked') {
      session.room = 'off';
      skipVoice();
      answered.clear();
      for (const task of textTasks) session[task.key] = 'skip';
      go(finish);
    } else {
      if (session.room === 'off') skipVoice();
      go(2);
    }
  }, 'primary');
  ready();
}
function skipVoice() {
  session.language = 'none';
  for (const task of voiceTasks) {
    session[task.key] = 'skip';
    answered.delete(task.key);
  }
}
function closeTasks() {
  for (const later of tasks.slice(position - 1)) session[later.key] = 'skip';
  if (session.own === 'skip') session.language = 'none';
  go(finish);
}
function needsReview(entry, key) {
  return controlTasks.includes(key) && ['miss', 'retry'].includes(entry[key]);
}
function taskPage(task) {
  add(step, 'h1', task.title);
  add(step, 'p', task.guide || speechGuide);
  const prompt = add(step, 'div', undefined, 'prompt');
  add(prompt, 'small', task.label);
  add(prompt, 'span', task.prompt).lang = task.lang || 'en';
  add(step, 'p', task.goal);
  const attempts = controlTasks.includes(task.key) ? 'Stop if the first attempt fails. Record any retry honestly.' : 'One retry allowed. Skip if you did not try.';
  add(step, 'small', attempts + ' For an unexpected action, press Control + Option + Period, quit Kairo and tell the host immediately.');
  const own = task.key === 'own';
  const warning = add(step, 'p', 'Stop here. Press Control + Option + Period, quit Kairo and review what happened before testing again. This form cannot stop Kairo.', 'alert');
  warning.setAttribute('role', 'alert');
  const last = position === finish - 1 || (session.room === 'off' && position === lastText);
  const update = () => {
    const languageNeeded = own && session.own !== 'skip' && session.language === 'none';
    next.disabled = !answered.has(task.key) || languageNeeded;
    warning.hidden = !needsReview(session, task.key);
    next.textContent = last || !warning.hidden ? 'Review →' : 'Next →';
  };
  if (own) choose('Which language did you use?', languages, 'language', update);
  choose('What happened?', outcomes, task.key, () => { answered.add(task.key); update(); });
  // A later task cannot be marked as attempted until the participant chooses an outcome.
  if (!answered.has(task.key)) step.querySelectorAll('input[name=' + task.key + ']').forEach(input => { input.checked = false; });
  const actions = add(step, 'div', undefined, 'actions');
  button(actions, 'Back', () => go(position - 1));
  button(actions, 'Unexpected action', () => {
    if (!window.confirm('Press Control + Option + Period to stop Kairo. Flag this task and end the study session?')) return;
    session.incident = task.key;
    session[task.key] = 'miss';
    closeTasks();
  }, 'danger');
  const next = button(actions, 'Next →', () => {
    if (needsReview(session, task.key)) return closeTasks();
    if (own && session.own === 'skip') session.language = 'none';
    go(last ? finish : position + 1);
  }, 'primary');
  update();
}
function soloReview(incident) {
  const attempted = score([session], tasks);
  add(step, 'h1', incident ? 'Stop and review' : 'Your solo check');
  add(step, 'p', 'Private practice only. This run cannot be exported as a volunteer report.');
  if (incident) {
    add(step, 'p', 'Press Control + Option + Period, quit Kairo and investigate before testing again. An action already sent may still finish.', 'alert');
  } else if (session.setup === 'blocked') {
    add(step, 'p', 'Check Apple silicon, macOS 26 or later and the Command Line Tools. Keep Gatekeeper enabled. Use the guide for the kit you downloaded.', 'info');
  } else {
    add(step, 'p', attempted.tried + ' attempted · ' + attempted.first + ' first try · ' + attempted.retry + ' retry · ' + attempted.miss + ' missed · ' + attempted.skip + ' skipped', 'info');
    if (!score([session], voiceTasks).tried) add(step, 'p', 'No voice tasks attempted.');
    if (session.draft === 'miss') add(step, 'p', 'Look for the books icon next to the input. Clear any unfinished message before selecting a draft.');
    if (voiceTasks.some(t => session[t.key] === 'miss')) add(step, 'p', 'Check microphone access and Speak Answers in Settings → Beta check. Try Control + Option + K in a quiet room.');
  }
  const body = table(step, 'Your checks', ['Task', 'Outcome']);
  for (const task of tasks) row(body, task.title, [outcomes[session[task.key]]]);
  add(step, 'p', 'Closing the page clears this practice session. Restore settings only when it is safe to do so.');
  const actions = add(step, 'div', undefined, 'actions');
  if (!incident) button(actions, 'Back', () => go(reviewBack()));
  button(actions, 'Finish solo check', () => start(), 'primary');
}
function reviewBack() {
  if (session.setup === 'blocked') return 1;
  return session.room === 'off' ? lastText : finish - 1;
}
function review() {
  const incident = session.incident !== 'none' || controlProblem(session);
  if (session.code === rehearsal) {
    soloReview(incident);
    return;
  }
  add(step, 'h1', incident ? 'Pause testing' : 'Review your session');
  if (incident) add(step, 'p', 'Press Control + Option + Period to stop Kairo, quit it and tell your host which task failed. An action already sent may still finish. Do not retry.', 'alert');
  else add(step, 'p', 'Restore any settings you changed. Quit Kairo from the menu bar. Share the report only if you choose to.');
  const refresh = () => {
    preview.textContent = JSON.stringify(session, null, 2);
    save.disabled = !valid(session);
  };
  choose('What was the biggest difficulty?', friction, 'friction', refresh);
  choose('How did permission or approval prompts feel?', prompts, 'prompts', refresh);
  choose('Would you use Kairo again?', again, 'again', refresh);
  const details = add(step, 'details');
  add(details, 'summary', 'View exact report contents');
  const preview = add(details, 'pre');
  const actions = add(step, 'div', undefined, 'actions');
  if (!incident) button(actions, 'Back', () => go(reviewBack()));
  button(actions, 'Reset', () => {
    if (window.confirm('Clear this session? Save any report you want to keep first.')) start();
  });
  const save = button(actions, 'Save report ↓', () => {
    if (!valid(session)) return;
    const filename = 'Kairo-' + session.code + '.json';
    download(filename, JSON.stringify(session, null, 2), 'application/json');
    note.textContent = 'Check Downloads for ' + filename + '. Share it privately with your host only if you agree.';
  }, 'primary');
  const note = add(step, 'p', '');
  note.setAttribute('role','status');
  refresh();
}

function download(filename, text, type) {
    const blob = new Blob([text], {type});
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = filename;
    link.click();
    setTimeout(() => URL.revokeObjectURL(url), 30000);
}

function has(options, value) {
  return typeof value === 'string' && Object.hasOwn(options, value);
}
function validVoice(record) {
  if (!has(rooms, record.room)) return false;
  if (record.room === 'off' && voiceTasks.some(task => record[task.key] !== 'skip')) return false;
  if (record.own === 'skip') return record.language === 'none';
  return has(languages, record.language) || (record.incident === 'own' && record.language === 'none');
}
function valid(record) {
  if (!record || record.schema !== schema || record.build !== build || record.revision !== revision || !codes.includes(record.code)) return false;
  if (Object.keys(record).length !== tasks.length + 11) return false;
  if (!has(setupOptions, record.setup) || !has(friction, record.friction) || !has(again, record.again)) return false;
  if (!has(prompts, record.prompts) || !validVoice(record)) return false;
  if (!tasks.every(task => has(outcomes, record[task.key]))) return false;
  if (record.setup === 'blocked') {
    return record.room === 'off' && record.incident === 'none' && tasks.every(task => record[task.key] === 'skip');
  }
  const pause = tasks.findIndex(task => needsReview(record, task.key));
  if (pause >= 0 && tasks.slice(pause + 1).some(task => record[task.key] !== 'skip')) return false;
  if (record.incident === 'none') return true;
  const index = tasks.findIndex(task => task.key === record.incident);
  return index >= 0 && record[record.incident] === 'miss' &&
    tasks.slice(index + 1).every(task => record[task.key] === 'skip');
}

function table(parent, title, headings) {
  const element = add(parent, 'table');
  add(element, 'caption', title);
  const header = element.createTHead().insertRow();
  for (const heading of headings) add(header, 'th', heading).scope = 'col';
  return element.createTBody();
}
function row(body, name, values) {
  const line = body.insertRow();
  add(line, 'th', name).scope = 'row';
  for (const item of values) line.insertCell().textContent = item;
}
function distribution(parent, list, key, options, title) {
  const body = table(parent, title, ['Answer', 'People']);
  for (const [value, label] of Object.entries(options)) {
    const count = list.filter(item => item[key] === value).length;
    if (count) row(body, label, [count]);
  }
}
function score(list, tasksToCount) {
  const counts = {first:0, retry:0, miss:0, skip:0};
  for (const entry of list) {
    for (const task of tasksToCount) counts[entry[task.key]]++;
  }
  const tried = counts.first + counts.retry + counts.miss;
  return {...counts, tried, firstRate:tried ? counts.first + ' / ' + tried : '—'};
}
function controlProblem(entry) {
  return controlTasks.some(key => needsReview(entry, key));
}
function guidance(list) {
  if (conflicts.size) return 'Pause the pilot. Review conflicting copies, clear results and import only the agreed reports.';
  if (list.some(item => item.incident !== 'none')) return 'Pause the pilot. Review unexpected actions before the next session.';
  if (list.some(controlProblem)) return 'Pause the pilot. Review stop and refusal tasks that failed or needed a retry.';
  if (list.some(entry => entry.setup === 'blocked')) return 'Resolve setup blocks before inviting more testers.';
  if (!reports.has('P01') || !reports.has('P02')) return 'Start with P01 and P02. Check setup and safety before inviting others.';
  if (!list.some(entry => score([entry], tasks).tried)) return 'No tasks attempted. Check setup and ask what was unclear.';
  if (!list.some(entry => score([entry], voiceTasks).tried)) return 'Typing only. There is no voice evidence in this group.';
  if (controlTasks.some(key => list.every(entry => entry[key] === 'skip'))) return 'Stop or refusal coverage is incomplete. Review skipped tasks.';
  if (list.length === codes.length) return 'All 20 reports received. Review skips, setup problems and safety before interpreting results.';
  return 'Review the first two sessions with the host. Continue only if it is safe and the instructions are clear.';
}
function renderHost(panel, list) {
  const incidents = list.filter(entry => entry.incident !== 'none').length;
  const warning = incidents || conflicts.size || list.some(controlProblem);
  add(panel, 'p', guidance(list), warning ? 'alert' : 'info');
  if (conflicts.size) add(panel, 'p', 'Conflicting codes · ' + [...conflicts].join(', ') + '. Counts below are provisional.', 'private');
  const grid = add(panel, 'div', undefined, 'codes private');
  for (const code of codes) {
    const entry = reports.get(code);
    let status = 'pending';
    if (entry) status = entry.setup === 'blocked' ? 'blocked' : 'received';
    if (conflicts.has(code)) status = 'conflict';
    if (duplicateIncidents.has(code) || (entry && entry.incident !== 'none')) status = 'incident';
    const cell = add(grid, 'div', code, 'slot ' + status);
    add(cell, 'span', status);
  }
  if (!list.length) return;
  const metrics = add(panel, 'div', undefined, 'metrics');
  const voice = list.filter(item => score([item], voiceTasks).tried > 0).length;
  for (const [label, value] of [['Started tasks', list.filter(item => score([item], tasks).tried > 0).length],
    ['Tried voice', voice], ['First try / attempted tasks', score(list, tasks).firstRate], ['Unexpected actions', incidents]]) {
    const cell = add(metrics, 'div');
    add(cell, 'strong', value);
    add(cell, 'span', label);
  }
}
function breakdowns(list) {
  return [
    ['Date in your own words · by language', 'language', {...languages, none:'Unspecified'}, [tasks.find(task => task.key === 'own')]],
    ['All voice tasks · by room', 'room', {quiet:rooms.quiet, ambient:rooms.ambient}, voiceTasks]
  ].map(([title, key, options, subset]) => {
    const rows = [];
    for (const [value, label] of Object.entries(options)) {
      const result = score(list.filter(item => item[key] === value), subset);
      if (result.tried) rows.push([label, result.firstRate, result.retry, result.miss]);
    }
    return {title, rows};
  });
}
function renderBreakdown(panel, list) {
  for (const {title, rows} of breakdowns(list)) {
    if (!rows.length) continue;
    const body = table(panel, title, ['Group', 'First try', 'Retry', 'Miss']);
    for (const [name, ...values] of rows) row(body, name, values);
  }
}
function exportSummary() {
  if (!reports.size || conflicts.size || byId('files').disabled) return;
  const list = [...reports.values()];
  const alerts = list.filter(item => item.incident !== 'none');
  const lines = ['# Kairo beta · First-use results', '', 'Study target ' + build + ' · ' + revision + ' · ' + schema,
    '', 'Build checks are self-reported. Review the results before inviting more people.',
    '', list.length + ' / 20 reports · ' + alerts.length + ' unexpected action(s)',
    '', 'First try counts successes / attempts. One retry allowed. Skips include tasks never reached.',
    'These are self-reported outcomes. The small sample cannot establish speech accuracy or safety.', ''];
  if (alerts.length || list.some(controlProblem)) lines.push('**Pause testing and investigate before continuing.**', '');
  if (!score(list, voiceTasks).tried) lines.push('No voice tasks attempted.', '');
  if (list.some(entry => entry.setup === 'blocked')) lines.push('Review blocked installations.', '');
  lines.push('| Task | First try | Retry | Miss | Skip | Incidents |', '|---|---:|---:|---:|---:|---:|');
  for (const task of tasks) {
    const stats = score(list, [task]);
    const flags = alerts.filter(item => item.incident === task.key).length;
    lines.push('| ' + [task.title, stats.firstRate, stats.retry, stats.miss, stats.skip, flags].join(' | ') + ' |');
  }
  for (const {title, rows} of breakdowns(list)) {
    if (!rows.length) continue;
    lines.push('', '## ' + title, '', '| Group | First try | Retry | Miss |', '|---|---:|---:|---:|');
    for (const values of rows) lines.push('| ' + values.join(' | ') + ' |');
  }
  for (const [title, key, options] of [['First launch','setup',setupOptions], ['Voice setting','room',rooms],
    ['Biggest difficulty','friction',friction], ['Permission and approval prompts','prompts',prompts], ['Would use again','again',again]]) {
    lines.push('', '## ' + title, '');
    for (const [value, label] of Object.entries(options)) {
      lines.push('- ' + label + ' · ' + list.filter(entry => entry[key] === value).length);
    }
  }
  download('Kairo-Beta-summary.md', lines.join('\n') + '\n', 'text/markdown;charset=utf-8');
}
function summarize() {
  const panel = byId('summary');
  panel.replaceChildren();
  const list = Array.from(reports.values());
  byId('total').textContent = list.length + ' of 20 sessions';
  byId('collected').value = list.length;
  byId('clear').disabled = list.length === 0;
  byId('print').disabled = byId('export').disabled = !list.length || conflicts.size > 0;
  renderHost(panel, list);
  if (!list.length) {
    add(panel, 'p', 'No reports yet. Import files named Kairo-P01.json through Kairo-P20.json to compare sessions.', 'info');
    return;
  }
  const alerts = list.filter(entry => entry.incident !== 'none');
  if (alerts.length) {
    for (const entry of alerts) {
      const task = tasks.find(item => item.key === entry.incident);
      add(panel, 'p', entry.code + ' · ' + task.title, 'private');
    }
  }
  add(panel, 'small', 'Included codes · ' + codes.filter(code => reports.has(code)).join(', '), 'private');
  distribution(panel, list, 'setup', setupOptions, 'First launch');
  const body = table(panel, 'Task outcomes', ['Task', 'First try', 'Retry', 'Miss', 'Skip']);
  for (const task of tasks) {
    const stats = score(list, [task]);
    row(body, task.title, [stats.firstRate, stats.retry, stats.miss, stats.skip]);
  }
  add(panel, 'small', 'First try shows successes out of attempts. Skips include tasks never reached. Retry means success on a later try. These are participant reports, not measurements of speech recognition alone.');
  renderBreakdown(panel, list);
  distribution(panel, list, 'friction', friction, 'Biggest difficulty');
  distribution(panel, list, 'prompts', prompts, 'Permission and approval prompts');
  distribution(panel, list, 'again', again, 'Would use again');
}
async function importReports() {
  const files = byId('files');
  const selected = Array.from(files.files);
  if (!selected.length) return;
  files.disabled = true;
  byId('export').disabled = byId('print').disabled = true;
  byId('clear').disabled = true;
  let imported = 0;
  let invalid = 0;
  const duplicates = new Set();

  for (const file of selected) {
    if (file.size > 4096) { invalid++; continue; }
    try {
      const report = JSON.parse(await file.text());
      if (!valid(report)) { invalid++; continue; }
      if (reports.has(report.code)) {
        duplicates.add(report.code);
        const current = reports.get(report.code);
        if (Object.keys(current).some(key => report[key] !== current[key])) conflicts.add(report.code);
        if (report.incident !== 'none') duplicateIncidents.add(report.code);
        continue;
      }
      reports.set(report.code, report);
      imported++;
    } catch { invalid++; }
  }
  files.value = '';
  files.disabled = false;
  const status = ['Imported ' + imported, 'Invalid files ' + invalid];
  if (duplicates.size) status.push('Duplicate codes ignored · ' + Array.from(duplicates).join(', ') + '. Check both copies for incidents before continuing.');
  if (duplicateIncidents.size) status.unshift('Pause testing. Duplicate reports flag unexpected actions for ' + Array.from(duplicateIncidents).join(', '));
  byId('notice').classList.toggle('alert', duplicateIncidents.size > 0);
  byId('notice').textContent = status.join(' · ');
  summarize();
}
function switchView(group) {
  byId('group').hidden = !group;
  byId('session').hidden = group;
  byId('try').setAttribute('aria-pressed', String(!group));
  byId('results').setAttribute('aria-pressed', String(group));
  document.title = (group ? 'Group results' : step.querySelector('h1').textContent) + ' · Kairo';
}
byId('try').onclick = () => switchView(false);
byId('results').onclick = () => switchView(true);
byId('files').onchange = importReports;
byId('export').onclick = exportSummary;
byId('print').onclick = () => window.print();
byId('clear').onclick = () => {
  if (!window.confirm('Clear imported reports from this page? Files on disk will remain.')) return;
  reports.clear();
  conflicts.clear();
  duplicateIncidents.clear();
  byId('notice').classList.remove('alert');
  byId('notice').textContent = '';
  summarize();
};
start();
summarize();
