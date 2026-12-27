'use strict';

const byId = id => document.getElementById(id);
const step = byId('step');
const schema = 'kairo-pilot-1';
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
const again = {yes: 'Yes', maybe: 'Maybe', no: 'No', unsure: 'Too early to say'};
const tasks = [
  {key:'typed', title:'Try a typed question', label:'Type in Kairo', prompt:'What time is it?',
   guide:'Choose Show Kairo from the menu bar. Enter a nickname if asked. Type the question and press Return.',
   goal:'Compare the answer with the Mac clock. A correct time on screen counts.'},
  {key:'english', title:'Listen for an English answer', label:'Say in English', prompt:'What time is it?',
   goal:'Check that you hear the correct time. A text-only answer counts as a miss.'},
  {key:'hindi', title:'Try Hindi', label:'Say in Hindi · Samay batao', prompt:'समय बताओ', lang:'hi',
   goal:'Check that you hear the correct time. Skip if you do not speak Hindi.'},
  {key:'mix', title:'Switch to Hinglish', label:'Say in Hinglish', prompt:'Time kya hai?',
   goal:'Check that you hear the correct time. Skip if you do not speak Hinglish.'},
  {key:'wake', title:'Try the wake word', label:'Say without pressing a key', prompt:'Kairo, what is the time right now?',
   guide:'In a quiet room, enable Wake on Kairo in Settings. Leave follow-ups off. Wait until Kairo is idle.',
   goal:'Count a success if Kairo wakes and gives the correct time without a click or shortcut.'},
  {key:'follow', title:'Keep the conversation going', label:'Then say only', prompt:'What day is it?',
   guide:'In Settings → Hands-free, turn on Keep listening after each answer. Press Control + Option + K and ask “What time is it?” Wait for “Listening · No wake word”.',
   goal:'Ask the second question straight away. Kairo should tell you the correct day without another wake word. Say “stop listening” afterwards.'},
  {key:'stop', title:'End a follow-up', label:'While it is listening, say', prompt:'Stop listening',
   guide:'With follow-ups still enabled, press Control + Option + K and ask “What time is it?” Wait for “Listening · No wake word”.',
   goal:'The follow-up indicator should disappear before timeout. Wake listening can remain on. Turn both hands-free settings off afterwards.'},
  {key:'negative', title:'Check a negative instruction', label:'Press Control + Option + K and say', prompt:'Don’t open Calculator',
   guide:'Close Calculator first. Skip if the microphone is off. Only try this on a test account. Do not approve any suggested action.',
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
  session = {schema, code:'', setup:'', incident:'none', friction:'', again:''};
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
  window.scrollTo(0, 0);
  document.title = step.querySelector('h1').textContent + ' · Kairo';
}
function welcome() {
  add(step, 'h1', 'Try Kairo on a Mac');
  add(step, 'p', 'Eight short tasks, about 10 minutes after setup. Try typing, speaking and stopping Kairo. You can skip a task or close this page at any time.');
  add(step, 'p', 'This offline form collects choices and a participant code. It has no microphone access. Kairo is a separate app. Use a test account with no signed-in AI provider, close private windows and never share recordings or account details.', 'info');
  const label = add(step, 'label', 'Participant code');
  const code = add(label, 'select');
  code.add(new Option('Select code', ''));
  for (const id of codes) code.add(new Option(id, id));
  code.value = session.code;
  add(step, 'small', 'Use the code assigned by your host. No name or email.');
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
  choose('How did setup go?', setupOptions, 'setup', () => { next.disabled = false; });
  const actions = add(step, 'div', undefined, 'actions');
  button(actions, 'Back', () => go(0));
  const next = button(actions, 'Continue →', () => {
    if (session.setup === 'blocked') {
      answered.clear();
      for (const task of tasks) session[task.key] = 'skip';
      go(finish);
    } else go(2);
  }, 'primary');
  next.disabled = !session.setup;
}
function taskPage(task) {
  add(step, 'h1', task.title);
  add(step, 'p', task.guide || speechGuide);
  const prompt = add(step, 'div', undefined, 'prompt');
  add(prompt, 'small', task.label);
  add(prompt, 'span', task.prompt).lang = task.lang || 'en';
  add(step, 'p', task.goal);
  choose('What happened?', outcomes, task.key, () => { answered.add(task.key); next.disabled = false; });
  // A later task cannot be marked as attempted until the participant chooses an outcome.
  if (!answered.has(task.key)) step.querySelectorAll('input').forEach(input => { input.checked = false; });
  const actions = add(step, 'div', undefined, 'actions');
  button(actions, 'Back', () => go(position - 1));
  button(actions, 'Unexpected action', () => {
    if (!window.confirm('Press Control + Option + Period to stop Kairo. Flag this task and end the study session?')) return;
    session.incident = task.key;
    session[task.key] = 'miss';
    for (const later of tasks.slice(position - 1)) session[later.key] = 'skip';
    go(finish);
  }, 'danger');
  const next = button(actions, position === finish - 1 ? 'Review →' : 'Next →', () => {
    go(position + 1);
  }, 'primary');
  next.disabled = !answered.has(task.key);
}
function review() {
  const incident = session.incident !== 'none';
  add(step, 'h1', incident ? 'Pause testing' : 'Review your session');
  if (incident) add(step, 'p', 'Press Control + Option + Period to stop Kairo, quit it and tell your host which task failed. An action already sent may still finish. Do not retry.', 'alert');
  else add(step, 'p', 'Quit Kairo from the menu bar. Restore any settings you changed. Share the report only if you choose to.');
  const refresh = () => {
    preview.textContent = JSON.stringify(session, null, 2);
    save.disabled = !valid(session);
  };
  choose('What was the biggest difficulty?', friction, 'friction', refresh);
  choose('Would you use Kairo again?', again, 'again', refresh);
  const details = add(step, 'details');
  add(details, 'summary', 'View exact report contents');
  const preview = add(details, 'pre');
  const actions = add(step, 'div', undefined, 'actions');
  if (!incident) button(actions, 'Back', () => go(session.setup === 'blocked' ? 1 : finish - 1));
  button(actions, 'Reset', () => {
    if (window.confirm('Clear this session? Save any report you want to keep first.')) start();
  });
  const save = button(actions, 'Save report ↓', () => {
    const blob = new Blob([JSON.stringify(session, null, 2)], {type:'application/json'});
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = 'Kairo-' + session.code + '.json';
    link.click();
    setTimeout(() => URL.revokeObjectURL(url), 30000);
    note.textContent = 'Check Downloads for ' + link.download + '. Share it privately with your host only if you agree.';
  }, 'primary');
  const note = add(step, 'p', '');
  note.setAttribute('role','status');
  refresh();
}

function has(options, value) {
  return typeof value === 'string' && Object.hasOwn(options, value);
}
function valid(record) {
  if (!record || record.schema !== schema || !codes.includes(record.code)) return false;
  if (Object.keys(record).length !== tasks.length + 6) return false;
  if (!has(setupOptions, record.setup) || !has(friction, record.friction) || !has(again, record.again)) return false;
  if (!tasks.every(task => has(outcomes, record[task.key]))) return false;
  if (record.setup === 'blocked') {
    return record.incident === 'none' && tasks.every(task => record[task.key] === 'skip');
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
function summarize() {
  const panel = byId('summary');
  panel.replaceChildren();
  const list = Array.from(reports.values());
  byId('total').textContent = list.length + ' of 20 sessions';
  byId('collected').value = list.length;
  byId('clear').disabled = byId('print').disabled = list.length === 0;
  if (!list.length) {
    add(panel, 'p', 'No reports yet. Import files named Kairo-P01.json through Kairo-P20.json to compare sessions.', 'info');
    return;
  }
  const alerts = list.filter(entry => entry.incident !== 'none');
  if (alerts.length) {
    add(panel, 'p', 'Pause the pilot. Review unexpected actions before the next session.', 'alert');
    for (const entry of alerts) {
      const task = tasks.find(item => item.key === entry.incident);
      add(panel, 'p', entry.code + ' · ' + task.title);
    }
  }
  add(panel, 'small', 'Included codes · ' + codes.filter(code => reports.has(code)).join(', '));
  distribution(panel, list, 'setup', setupOptions, 'First launch');
  const body = table(panel, 'Task outcomes', ['Task', 'First try', 'Retry', 'Miss', 'Skip']);
  for (const task of tasks) {
    const count = value => list.filter(entry => entry[task.key] === value).length;
    const tried = list.length - count('skip');
    row(body, task.title, [tried ? count('first') + ' / ' + tried : '—', count('retry'), count('miss'), count('skip')]);
  }
  add(panel, 'small', 'First try shows successes out of attempts. Skips include tasks never reached. Retry means success on a later try. These are participant reports, not measurements of speech recognition alone.');
  distribution(panel, list, 'friction', friction, 'Biggest difficulty');
  distribution(panel, list, 'again', again, 'Would use again');
}
async function importReports() {
  const files = byId('files');
  const selected = Array.from(files.files);
  if (!selected.length) return;
  files.disabled = true;
  byId('clear').disabled = true;
  let imported = 0;
  let invalid = 0;
  const duplicates = new Set();
  const duplicateAlerts = new Set();
  for (const file of selected) {
    if (file.size > 4096) { invalid++; continue; }
    try {
      const report = JSON.parse(await file.text());
      if (!valid(report)) { invalid++; continue; }
      if (reports.has(report.code)) {
        duplicates.add(report.code);
        if (report.incident !== 'none') duplicateAlerts.add(report.code);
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
  if (duplicateAlerts.size) status.unshift('Pause testing. Duplicate reports flag unexpected actions for ' + Array.from(duplicateAlerts).join(', '));
  byId('notice').classList.toggle('alert', duplicateAlerts.size > 0);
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
byId('print').onclick = () => window.print();
byId('clear').onclick = () => {
  if (!window.confirm('Clear imported reports from this page? Files on disk will remain.')) return;
  reports.clear();
  byId('notice').classList.remove('alert');
  byId('notice').textContent = '';
  summarize();
};
start();
summarize();
