'use strict';

const byId = id => document.getElementById(id);
const step = byId('step');
const schema = 'kairo-pilot-2';
const build = '25bdeaf';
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
function start() {
  answered.clear();
  session = {schema, build, code:'', setup:'', room:'', language:'none', incident:'none', friction:'', prompts:'', again:''};
  for (const task of tasks) session[task.key] = 'skip';
  go(0);
}
function go(index) {
  position = index;
  step.replaceChildren();
  byId('progress').value = index;
  byId('stage').textContent = index === 0 ? 'First-use study' : session.code + '  /  ' + (index === finish ? 'Review' : 'Session');
  byId('position').textContent = index === 0 ? 'Apple silicon · macOS 26+' :
    index === finish ? 'Ready to save' : index === 1 ? 'Setup' : 'Task ' + (index - 1) + ' of ' + tasks.length;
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
  add(step, 'h1', 'Try Kairo on a Mac');
  const outline = add(step, 'div', undefined, 'outline');
  for (const item of ['10 short tasks', '10–15 minutes', 'Voice optional']) add(outline, 'span', item);
  add(step, 'p', 'Help us see where first-time users get stuck. You can skip any task or close the page at any time. Ask the host who will see your report and when it will be deleted.');
  add(step, 'p', 'Use a test account with personal windows closed and AI providers signed out. This form has no microphone access. Kairo is a separate app with its own permissions and local history.', 'info');
  const label = add(step, 'label', 'Participant code');
  const code = add(label, 'select');
  code.add(new Option('Select code', ''));
  for (const id of codes) code.add(new Option(id, id));
  code.value = session.code;
  add(step, 'small', 'Use the code assigned by your host. Only the code, study version and choices are exported.');
  const agree = add(step, 'label', undefined, 'agree');
  const consent = add(agree, 'input');
  consent.type = 'checkbox';
  add(agree, 'span', 'I choose to take part. I will review the answers before sharing any file.');
  const next = button(add(step, 'div', undefined, 'actions'), 'Begin session →', () => {
    if (session.code && session.code !== code.value) start();
    session.code = code.value;
    go(1);
  }, 'primary');
  next.disabled = true;
  consent.onchange = code.onchange = () => { next.disabled = !consent.checked || !code.value; };
}
function setup() {
  add(step, 'h1', 'Open Kairo');
  add(step, 'p', 'Use the prepared test Mac or the installation instructions your host supplied. Stop if macOS cannot verify a downloaded app. Never install a preview DMG.');
  add(step, 'p', 'Decline screen recording, Accessibility and AI setup. Microphone access is optional. Wake listening is on by default. Switch it off in Settings until the wake test.', 'info');
  add(step, 'small', 'Study build ' + build + ' · Ask your host to verify it before continuing. This page cannot detect your installed version.');
  const ready = () => {
    const blocked = session.setup === 'blocked';
    step.querySelector('input[name=room]').closest('fieldset').disabled = blocked;
    next.disabled = !session.setup || (!blocked && !session.room);
  };
  choose('How did setup go?', setupOptions, 'setup', ready);
  choose('Where will you try voice?', rooms, 'room', ready);
  const actions = add(step, 'div', undefined, 'actions');
  button(actions, 'Back', () => go(0));
  const next = button(actions, 'Continue →', () => {
    if (session.setup === 'blocked') {
      session.room = 'off';
      skipVoice();
      answered.clear();
      session.typed = 'skip';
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
  for (const task of tasks.slice(1)) {
    session[task.key] = 'skip';
    answered.delete(task.key);
  }
}
function taskPage(task) {
  add(step, 'h1', task.title);
  add(step, 'p', task.guide || speechGuide);
  const prompt = add(step, 'div', undefined, 'prompt');
  add(prompt, 'small', task.label);
  add(prompt, 'span', task.prompt).lang = task.lang || 'en';
  add(step, 'p', task.goal);
  add(step, 'small', 'One retry allowed. Skip if you did not try. For an unexpected action, press Control + Option + Period, quit Kairo and tell the host immediately.');
  const own = task.key === 'own';
  const update = () => {
    const languageNeeded = own && session.own !== 'skip' && session.language === 'none';
    next.disabled = !answered.has(task.key) || languageNeeded;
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
    for (const later of tasks.slice(position - 1)) session[later.key] = 'skip';
    if (session.own === 'skip') session.language = 'none';
    go(finish);
  }, 'danger');
  const last = position === finish - 1 || session.room === 'off';
  const next = button(actions, last ? 'Review →' : 'Next →', () => {
    if (own && session.own === 'skip') session.language = 'none';
    go(last ? finish : position + 1);
  }, 'primary');
  update();
}
function review() {
  const incident = session.incident !== 'none';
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
  const previous = session.room === 'off' ? 2 : finish - 1;
  if (!incident) button(actions, 'Back', () => go(session.setup === 'blocked' ? 1 : previous));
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
  if (record.room === 'off' && tasks.slice(1).some(task => record[task.key] !== 'skip')) return false;
  if (record.own === 'skip') return record.language === 'none';
  return has(languages, record.language) || (record.incident === 'own' && record.language === 'none');
}
function valid(record) {
  if (!record || record.schema !== schema || record.build !== build || !codes.includes(record.code)) return false;
  if (Object.keys(record).length !== tasks.length + 10) return false;
  if (!has(setupOptions, record.setup) || !has(friction, record.friction) || !has(again, record.again)) return false;
  if (!has(prompts, record.prompts) || !validVoice(record)) return false;
  if (!tasks.every(task => has(outcomes, record[task.key]))) return false;
  if (record.setup === 'blocked') {
    return record.room === 'off' && record.incident === 'none' && tasks.every(task => record[task.key] === 'skip');
  }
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
function guidance(list) {
  if (conflicts.size) return 'Pause the pilot. Review conflicting copies, clear results and import only the agreed reports.';
  if (list.some(item => item.incident !== 'none')) return 'Pause the pilot. Review unexpected actions before the next session.';
  if (!reports.has('P01') || !reports.has('P02')) return 'Start with P01 and P02. Check both sessions for problems before inviting more volunteers.';
  if (list.length === codes.length) return 'All 20 reports received. Review skips, setup problems and safety before interpreting results.';
  return 'Review the first two sessions with the host. Continue only if it is safe and the instructions are clear.';
}
function renderHost(panel, list) {
  const incidents = list.filter(entry => entry.incident !== 'none').length;
  add(panel, 'p', guidance(list), incidents || conflicts.size ? 'alert' : 'info');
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
  const voice = list.filter(item => score([item], tasks.slice(1)).tried > 0).length;
  for (const [label, value] of [['Started tasks', list.filter(item => score([item], tasks).tried > 0).length],
    ['Tried voice', voice], ['First try / attempted tasks', score(list, tasks).firstRate], ['Unexpected actions', incidents]]) {
    const cell = add(metrics, 'div');
    add(cell, 'strong', value);
    add(cell, 'span', label);
  }
}
function breakdowns(list) {
  return [
    ['Date in your own words · by language', 'language', {...languages, none:'Unspecified'}, [tasks[1]]],
    ['All voice tasks · by room', 'room', {quiet:rooms.quiet, ambient:rooms.ambient}, tasks.slice(1)]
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
  const lines = ['# Kairo · Phase 9', '', 'Study target ' + build + ' (verification requires the host) · ' + schema,
    '', list.length + ' / 20 reports · ' + alerts.length + ' unexpected action(s)',
    '', 'First try counts successes / attempts. One retry allowed. Skips include tasks never reached.',
    'These are self-reported outcomes. The small sample cannot establish speech accuracy or safety.', ''];
  if (alerts.length) lines.push('**Pause testing and investigate before continuing.**', '');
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
  download('Kairo-Phase9-summary.md', lines.join('\n') + '\n', 'text/markdown;charset=utf-8');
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
