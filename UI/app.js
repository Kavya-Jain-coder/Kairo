'use strict';
/* HUD behaviour. Swift owns the truth and pushes events into KairoUI.on(); this file only draws them. */
const $ = s => document.querySelector(s), body = document.body;
const el = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text != null) n.textContent = text; return n; };
const send = m => { try { webkit.messageHandlers.kairo.postMessage(m); } catch { console.warn('Kairo bridge unavailable'); } };

let S = { name: '', voiceOn: true }, state = 'idle', followUp = false, busy = false, ex = null, approval = null, timers = [], tools = new Map(), view = 'core', pinned = false;

/* ---------- layout: CSS places an invisible slot, the core glides to it ---------- */
function place(snap) {
  const r = $('#slot').getBoundingClientRect(), R = r.width / 2 / 1.56, x = r.left + r.width / 2, y = r.top + r.height / 2;
  Core.place(x, y, R, snap); body.style.setProperty('--cx', x + 'px'); body.style.setProperty('--cy', y + 'px');
  const voiceTop = y + R * (R < 92 ? 1.42 : 1.57) + 8;
  $('#voice').style.top = voiceTop + 'px';
  body.style.setProperty('--voice-top', voiceTop + 'px');
  const wide = innerWidth > 760 && view === 'dossier' && guide.hidden, d = $('#dossier');
  Core.leader(wide ? { x: d.offsetLeft + 20, y: d.offsetTop + 36 } : null);
}
addEventListener('resize', () => place(false));
function show(v) {
  if (view === v) return;
  view = v;
  body.dataset.view = v;
  $('#nav-home').setAttribute('aria-current', v === 'core' ? 'page' : 'false');
  $('#nav-chat').setAttribute('aria-current', v === 'dossier' ? 'page' : 'false');
  $('#dossier').inert = v !== 'dossier' || !$('#settings').inert;
  place(false);
}

/* ---------- modes ---------- */
const LABEL = { idle: '', listening: 'Listening', thinking: 'Thinking', speaking: '', working: 'Working', waiting: 'Needs your OK', error: '' };
function setMode(s) {
  state = s; const running = [...tools.values()].pop();
  const shown = approval || deskDraft ? 'waiting' : s === 'thinking' && running ? 'working' : s;
  body.dataset.state = shown; Core.mode(shown);
  const m = $('#mode'), t = shown === 'listening' && followUp ? 'Listening · No wake word' : shown === 'working' ? running.label : LABEL[shown]; m.textContent = t || '';
  // while a tool runs, say what it is doing where the question was, so nothing jumps
  if (shown === 'working' && running.detail && /\b(was|doing)\b/.test($('#caption').className)) capPlain(running.detail, 'doing');
  $('#input').placeholder = shown === 'listening' ? 'Listening…' : 'Ask anything';
  updateComposer();
  updateNavigation();
}

/* ---------- caption: words light up as they are spoken ---------- */
const cap = { words: [], text: '', next: 0, timed: [] };
const wordsIn = t => t.split(/\s+/).filter(Boolean);
function capLen(n) { $('#caption').dataset.len = n > 210 ? 'l' : n > 92 ? 'm' : 's'; }
function capPlain(text, cls) { const c = $('#caption'); c.className = cls || ''; c.textContent = text; capLen(text.length); cap.words = []; cap.text = ''; cap.next = 0; cap.timed = []; }
function capAdd(delta) {
  if (!cap.text) { capPlain(''); if (ex) ex.lead.textContent = ''; }
  cap.text += delta; const list = wordsIn(cap.text), lit = !S.voiceOn;
  // the last word may still be growing; update it in place, then append the rest
  for (let i = Math.max(0, cap.words.length - 1); i < list.length; i++) {
    if (cap.words[i]) { for (const n of cap.words[i]) n.textContent = list[i]; continue; }
    cap.words[i] = [$('#caption'), ex && ex.lead].filter(Boolean).map(box => { if (i) box.append(' '); const w = el('span', lit ? 'w lit' : 'w', list[i]); box.append(w); return w; });
  }
  capLen(cap.text.length);
}
function lightAll() { for (const w of cap.words) for (const n of w) { n.classList.add('lit'); n.classList.remove('now'); } cap.timed = []; cap.next = cap.words.length; }
function spoken(text, dur) {
  const t0 = performance.now(), ws = wordsIn(text), wt = ws.map(w => w.length + 2 + (/[.!?…]$/.test(w) ? 5 : /[,;:]$/.test(w) ? 3 : 0)), sum = wt.reduce((a, b) => a + b, 0) || 1; let acc = 0;
  for (const w of wt) { cap.timed.push([t0 + dur * 1000 * acc / sum, cap.next++]); acc += w; }
  requestAnimationFrame(tick);
}
let nowW = null;
function tick() {
  const t = performance.now(); while (cap.timed.length && cap.timed[0][0] <= t) { const [, i] = cap.timed.shift(); const w = cap.words[i]; if (!w) continue; if (nowW) nowW.forEach(n => n.classList.remove('now')); w.forEach(n => n.classList.add('lit', 'now')); nowW = w; }
  if (cap.timed.length) requestAnimationFrame(tick);
}

/* ---------- conversation ---------- */
function ask(text) {
  expireFileButtons();
  leaveGuide(); $('#recover').hidden = true;
  finish(); capPlain(text, 'you was'); $('#tips').replaceChildren();
  const box = el('article', 'ex'), q = el('p', 'q', text), lead = el('p', 'lead'), doc = el('div', 'doc'), meta = el('div', 'meta'); box.append(q, lead, doc, meta); $('#log').append(box);
  $('#nav-chat').disabled = false;
  ex = { box, lead, doc, meta, show: '', q: text, dirty: false, live: true, t0: performance.now() }; cap.text = ''; tools.clear();
  const d = $('#dossier'); requestAnimationFrame(() => d.scrollTo({ top: box.offsetTop - 20, behavior: view === 'dossier' ? 'smooth' : 'instant' }));
}
function finish() { if (ex) ex.live = false; }
function paint() { if (!ex || !ex.dirty) return; ex.dirty = false; Doc.render(ex.doc, ex.show, ex.live); }
function showMore(delta) { if (!ex) return; ex.show += delta; if (ex.show.trim()) { if (view !== 'dossier') show('dossier'); if (!ex.dirty) { ex.dirty = true; requestAnimationFrame(paint); } } }

function reviewOptions(event) {
  const panel = $('#ap-results'), options = $('#ap-options');
  options.replaceChildren();
  panel.hidden = !event?.manual || !Array.isArray(event.choices) || event.choices.length < 2;
  if (panel.hidden) return;
  for (const number of event.choices) {
    const button = el('button', '', String(number));
    button.type = 'button';
    button.setAttribute('aria-label', 'Result ' + number);
    button.setAttribute('aria-pressed', String(number === event.resultNumber));
    button.disabled = number === event.resultNumber;
    button.onclick = () => {
      if (approval === event && button.isConnected) {
        send({ t: 'changeResult', id: event.id, number: String(number) });
      }
    };
    options.append(button);
  }
}

// History contains literal display text only. A fresh search can also
// include opaque row IDs. Never construct a file URL from a displayed name.
function expireFileButtons() {
  for (const node of document.querySelectorAll('#log .file-actions, #log .file-hint, #log .sd-start')) node.remove();
}
function fileActions(id, position) {
  const actions = el('div', 'file-actions');
  function action(label, type) {
    const button = el('button', '', label);
    button.type = 'button';
    button.setAttribute('aria-label', label + ', result ' + position);
    button.onclick = () => {
      if (!busy && !approval && button.isConnected) send({ t: type, id });
    };
    actions.append(button);
  }
  action('Show in Finder', 'revealResult');
  action('Copy full path', 'copyResultPath');
  return actions;
}
function showFileMatches(rows, buttons = []) {
  if (!ex || !Array.isArray(rows) || !rows.length) return;
  const list = el('ol', 'file-results');
  list.setAttribute('aria-label', 'Matching files');
  for (const [index, { path, modified }] of rows.entries()) {
    const cut = path.lastIndexOf('/');
    const item = el('li', 'file-match');
    const info = el('div', 'file-info');
    info.append(el('bdi', 'file-name', path.slice(cut + 1)), el('bdi', 'file-folder', path.slice(0, cut)));
    if (modified) info.append(el('span', 'file-date', 'Modified ' + modified));
    item.append(el('span', 'file-number', String(index + 1)), info);
    if (buttons[index]) item.append(fileActions(buttons[index], index + 1));
    list.append(item);
  }
  ex.hasFiles = true;
  ex.show = rows.map(row => row.path).join('\n');
  ex.doc.replaceChildren(list);
  const example = buttons.findIndex(Boolean);
  if (example >= 0) ex.doc.append(el('p', 'file-hint', 'Next, try “Copy path for result ' + (example + 1) + '” within 2 minutes. Review the path before allowing.'));

  const eligible = rows.findIndex((r,i) => buttons[i] && /\.(?:pdf|pptx|md|txt)$/iu.test(r.path));
  if (eligible >= 0) {
    const study = el('button','sd-start','Study these files');
    study.type='button';
    study.onclick=()=>{ if (study.isConnected && !busy) send({t:'studyAction', action:'open', result:buttons[eligible]}); };
    ex.doc.append(study);
  }
  show('dossier');
}

/* ---------- activity ---------- */
function feed(id, text, cls) { let li = id && $('#feed').querySelector(`[data-id="${CSS.escape(id)}"]`); if (!li) { li = el('li'); if (id) li.dataset.id = id; li.append(el('span')); $('#feed').append(li); while ($('#feed').children.length > 5) $('#feed').firstChild.remove(); } li.className = cls || ''; if (text) li.firstChild.textContent = text; }

function onTimers() {
  const now = Date.now(); $('#timers').replaceChildren(...timers.map(t => {
    const s = Math.max(0, Math.ceil((t.at - now) / 1000)), h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, li = el('li', '', `${t.label ? t.label + ' ' : ''}${h ? h + ':' + String(m).padStart(2, '0') : m}:${String(s % 60).padStart(2, '0')}`);
    const x = el('button', '', '×'); x.setAttribute('aria-label', 'Cancel timer'); x.onclick = () => send({ t: 'cancelTimer', id: t.id }); li.append(x); return li;
  }));
  const r = $('#timers').getBoundingClientRect(), hole = timers.length ? [Math.floor(r.left), Math.ceil(r.right)] : [0, 0];
  if (hole.join() !== onTimers.hole) { onTimers.hole = hole.join(); send({ t: 'hole', x0: hole[0], x1: hole[1] }); }
}
let clockTick, hudVisible = true;
function clock() {
  clearTimeout(clockTick);
  clockTick = undefined;
  if (!hudVisible) return;
  const d = new Date();
  $('#clock').textContent = d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', hour12: false });
  $('#date').textContent = d.toLocaleDateString([], { weekday: 'short', day: 'numeric', month: 'short' });
  if (timers.length) onTimers();
  // Countdown labels show seconds. The normal clock only shows minutes.
  const period = timers.length ? 1000 : 60000;
  clockTick = setTimeout(clock, period - d.getTime() % period);
}

function insertExample(text) {
  if (input.value || !guideAvailable()) return;
  CommandLibrary.close();
  input.value = text;
  $('#tips').hidden = true;
  fit();
  input.focus();
}
function tips() {
  $('#tips').hidden = !!input.value;
  const suggestions = CommandLibrary.suggestions(choice);
  $('#tips').replaceChildren(...suggestions.map(t => {
    const b = el('button', '', t);
    b.type = 'button';
    b.lang = choice === 'hi' ? 'hi' : 'en';
    b.onclick = () => insertExample(t);
    return b;
  }));
}

const examples = { en: 'What time is it?', hi: 'समय बताओ', mix: 'Kya time ho raha hai?' };
const guide = $('#welcome');
const shortWindow = matchMedia('(max-width: 760px) and (max-height: 580px)');
function syncOrb() {
  Core.rest(away || !guide.hidden);
  Core.pause(!hudVisible || (!guide.hidden && shortWindow.matches));
}
shortWindow.addEventListener('change', syncOrb);
let choice = 'en', away = false;
function guideAvailable() { return !busy && !approval && !deskDialog.open && state !== 'listening' && !$('#files').childElementCount; }
function displayGuide(open) {
  CommandLibrary.close();
  guide.hidden = !open;
  body.classList.toggle('welcoming', open);
  syncOrb();
  place(true);
  (open ? $('#try-clock') : input).focus({ preventScroll: true });
}
function leaveGuide() {
  if (guide.hidden) return;
  displayGuide(false);
  if (S.welcomePending) {
    S.welcomePending = false;
    send({ t: 'set', k: 'welcomePending', v: false });
  }
}
function chooseExample(button) {
  choice = button.dataset.example;
  CommandLibrary.language(choice);
  for (const item of document.querySelectorAll('#examples button')) item.setAttribute('aria-pressed', item === button);
  const label = $('#try-clock span');
  label.lang = choice === 'hi' ? 'hi' : 'en';
  label.textContent = examples[choice];
  if (!ex) tips();
}
for (const button of document.querySelectorAll('#examples button')) button.onclick = () => chooseExample(button);
$('#try-clock').onclick = () => {
  if (!guideAvailable()) return;
  leaveGuide();
  show('core');
  send({ t: 'tryClock', id: choice });
};
$('#start-typing').onclick = () => {
  leaveGuide();
  if (!ex && !$('#caption').textContent) capPlain('What can I help with?');
};
$('#voice-setup').onclick = () => { leaveGuide(); toggleSettings(true, '#s-wake'); };
$('#quick-start').onclick = () => {
  if (!guideAvailable()) return;
  toggleSettings(false);
  displayGuide(true);
};

/* Personal memory. The native side validates each typed change against the
   revision opened by this editor. Never render saved text as Markdown. */
const panel = $('#personal'), editor = $('#memory-editor');
const memoryLabel = $('#memory-label'), memoryValue = $('#memory-value'), appMenu = $('#memory-app');
const memoryStatus = $('#memory-feedback');
function memoryPage(open) {
  panel.hidden = !open;
  $('#settings-main').hidden = open;
  $('#memory-back').hidden = !open;
  $('#settings-title').textContent = open ? 'Personal memory' : 'Settings';
  $('#memory-link').setAttribute('aria-expanded', String(open));
  memoryHome();
  if (open) {
    panel.scrollTop = 0;
    $('#memory-back').focus();
  }
}
function memoryHome() {
  editor.hidden = true;
  panel.prepend(memoryStatus);
  editor.reset();
  $('#memory-home').hidden = false;
  memoryStatus.textContent = S.personal?.unavailable ? 'Cannot read local memory safely. Check personal.json before trying again.' : '';
  memoryStatus.classList.toggle('error', !!S.personal?.unavailable);
}
function memoryRow(label, entry, role) {
  const li = el('li'), button = el('button', 'memory-row');
  button.type = 'button';
  const words = el('span');
  words.append(el('strong', '', label), el('small', '', entry?.value || 'Choose an app'));
  button.append(words, el('span', '', entry ? 'Edit' : 'Set'));
  button.disabled = !!S.personal.unavailable;
  button.onclick = () => editMemory(entry, role);
  li.append(button);
  return li;
}
function drawMemory(book) {
  const roles = new Set(book.apps.map(app => app.role));
  const facts = book.entries.filter(entry => !roles.has(entry.label));
  $('#personal-apps').replaceChildren(...Array.from(roles, role =>
    memoryRow(role[0].toUpperCase() + role.slice(1), book.entries.find(e => e.label === role), role)));
  $('#personal-facts').replaceChildren(...facts.map(entry => memoryRow(entry.label, entry, '')));
  $('#fact-count').textContent = String(facts.length);
  $('#new-fact').disabled = !!book.unavailable;
  if (book.unavailable) memoryHome();
}
function editMemory(entry, role) {
  const isApp = !!role;
  editor.reset();
  editor.dataset.revision = S.personal.revision;
  editor.dataset.id = entry?.label || '';
  editor.dataset.role = role;
  editor.hidden = false;
  editor.append(memoryStatus);
  $('#memory-home').hidden = true;
  $('#edit-heading').textContent = isApp ? 'My ' + role : entry ? 'Edit fact' : 'New fact';
  $('#label-field').hidden = $('#value-field').hidden = isApp;
  memoryLabel.disabled = memoryValue.disabled = isApp;
  $('#app-field').hidden = appMenu.disabled = !isApp;
  memoryLabel.value = entry?.label || '';
  memoryValue.value = entry?.value || '';
  appMenu.replaceChildren(new Option('Choose an installed app', ''),
    ...S.personal.apps.filter(app => app.role === role).map(app => new Option(app.name, app.name)));
  if (isApp) appMenu.value = entry?.value || '';
  $('#forget-fact').hidden = !entry;
  $('#forget-fact').textContent = 'Forget';
  memoryStatus.textContent = '';
  memoryExample();
  panel.scrollTop = 0;
  (isApp ? appMenu : memoryLabel).focus();
}
function memoryExample() {
  const role = editor.dataset.role;
  $('#memory-example').textContent = role ? 'Say “Open my ' + role + '”.' :
    'Say “Recall my ' + (memoryLabel.value.trim() || 'project') + '”.';
}
function submitMemory(action) {
  const {id, role, revision} = editor.dataset;
  const edit = {t: 'personalEdit', id, revision, action};
  if (action === 'save') {
    if (role) edit.action = 'saveApp';
    edit.label = role || memoryLabel.value.trim();
    edit.value = role ? appMenu.value : memoryValue.value.trim();
  }
  send(edit);
}
$('#memory-link').onclick = () => memoryPage(true);
$('#memory-back').onclick = () => {
  memoryPage(false);
  $('#memory-link').focus();
};
$('#new-fact').onclick = () => editMemory(null, '');
$('#cancel-fact').onclick = () => {
  memoryHome();
  $('#new-fact').focus();
};
editor.oninput = () => {
  $('#forget-fact').textContent = 'Forget';
  memoryExample();
};
editor.onsubmit = event => {
  event.preventDefault();
  submitMemory('save');
};
$('#forget-fact').onclick = event => {
  const button = event.currentTarget;
  if (button.textContent === 'Forget') { button.textContent = 'Confirm forget'; return; }
  submitMemory('forget');
};
function aiMemoryRow(memory) {
  const row = el('li'), button = el('button', '', 'Forget');
  button.type = 'button';
  button.onclick = () => {
    if (button.textContent === 'Forget') { button.textContent = 'Confirm forget'; return; }
    send({t: 'forget', id: memory.id});
  };
  row.append(el('span', '', memory.text), button);
  return row;
}

/* ---------- settings ---------- */
const routineForm = $('#routine-form'), routineStatus = $('#routine-status');
function editRoutine(r) {
  routineForm.hidden = !r;
  $('#routine-add').hidden = !!r;
  routineStatus.textContent = '';
  if (!r) return;
  routineForm.dataset.id = r.name;
  $('#routine-name').value = r.name;
  $('#routine-steps').value = r.steps;
  $('#routine-delete').hidden = !r.name;
  $('#routine-delete').textContent = 'Delete';
  $('#routine-name').focus();
  routineForm.scrollIntoView({ block: 'nearest' });
}
function showRoutines(routines) {
  $('#routine-list').replaceChildren(...routines.map(r => {
    const li = el('li'), text = el('div'), edit = el('button', '', 'Edit'), run = el('button', '', 'Run');
    text.append(el('strong', '', r.name), el('p', '', r.steps.split('\n').join(' · ')));
    edit.setAttribute('aria-label', 'Edit ' + r.name);
    run.setAttribute('aria-label', 'Run ' + r.name);
    edit.onclick = () => editRoutine(r);
    run.onclick = () => { toggleSettings(false); send({ t: 'runRoutine', id: r.name }); };
    li.append(text, edit, run);
    return li;
  }));
}
$('#routine-add').onclick = () => editRoutine({ name: '', steps: '' });
$('#routine-cancel').onclick = () => editRoutine(null);
$('#routine-delete').onclick = e => {
  if (e.target.textContent === 'Delete') { e.target.textContent = 'Confirm delete'; return; }
  send({ t: 'removeRoutine', id: routineForm.dataset.id });
  editRoutine(null);
};
routineForm.onsubmit = e => {
  e.preventDefault();
  send({ t: 'saveRoutine', id: routineForm.dataset.id, name: $('#routine-name').value.trim(), steps: $('#routine-steps').value });
};
/* Workspaces. Every change is reviewed from a fresh native snapshot. */
const deskDialog = $('#desk-dialog'), deskList = $('#desk-list'), deskActions = $('#desk-actions');
const deskOK = $('#desk-confirm'), deskCancel = $('#desk-cancel');
let deskDraft = null, deskReady = false, deskTimer;
function clearDesk() {
  clearTimeout(deskTimer);
  deskDraft = null;
  deskReady = false;
  deskDialog.close();
  setMode(state);
  deskList.replaceChildren();
  deskActions.replaceChildren();
  for (const id of ['title', 'hint', 'note', 'stat']) $('#desk-' + id).textContent = '';
}
function cancelDesk() {
  if (deskDraft) send({ t:'deskAction', id:deskDraft.id, action:'cancel' });
  clearDesk();
}
deskCancel.onclick = cancelDesk;
deskDialog.oncancel = e => { e.preventDefault(); cancelDesk(); };

function deskButton(label, action) {
  const button = el('button', '', label);
  button.type = 'button';
  button.onclick = action;
  return button;
}
function deskInput(label, example, length) {
  const field = el('input');
  field.setAttribute('aria-label', label);
  field.placeholder = example;
  field.autocomplete = 'off';
  field.spellcheck = false;
  field.maxLength = length;
  return field;
}
function deskStart(action, name) {
  send({ t:'deskStart', action, name });
}
function deskHome() {
  if (deskDraft || approval) return;
  toggleSettings(false);
  clearDesk();
  const saved = S.workspaces || [];
  $('#desk-title').textContent = 'Your workspaces';
  $('#desk-hint').textContent = 'Save a set of open apps. Later, say “Resume my Coding workspace” to review it.';
  deskCancel.textContent = 'Done';
  deskOK.hidden = true;
  $('#desk-stat').textContent = saved.length + ' of 12 saved';
  if (S.deskUnavailable) {
    $('#desk-note').textContent = 'Could not read workspaces.json safely. Check the file and restart Kairo.';
  } else {
    const name = deskInput('Workspace name', 'Name, e.g. Coding', 36);
    name.id = 'desk-name';
    const save = deskButton('Review apps', () => deskStart('capture', name.value.trim()));
    save.className = 'desk-primary';
    save.disabled = true;
    name.oninput = () => { save.disabled = !name.value.trim(); };
    name.onkeydown = e => { if (e.key === 'Enter' && !e.isComposing) save.click(); };
    deskActions.append(name, save);
    if (saved.length) deskList.append(el('h3', '', 'Saved on this Mac'));
    for (const entry of saved) {
      const row = el('div', 'desk-card desk-saved'), text = el('div', '', entry.name);
      text.append(el('small', '', entry.apps + (entry.apps === 1 ? ' app' : ' apps') + ' · ' + entry.items + ' total'));
      row.append(text, deskButton('Resume', () => deskStart('resume', entry.name)),
        deskButton('Forget', () => deskStart('remove', entry.name)));
      deskList.append(row);
    }
    $('#desk-note').textContent = 'Use an existing name to review a replacement. Only the items you select are saved.';
  }
  deskDialog.showModal();
  ($('#desk-name') || deskCancel).focus();
}
$('#desk-link').onclick = deskHome;

function deskChoice(item, child, selected, removing) {
  const line = el('label', child ? 'desk-child' : 'desk-app');
  const box = el('input');
  box.type = 'checkbox';
  box.value = item.id;
  box.checked = selected.includes(item.id);
  box.disabled = removing;
  box.onchange = updateDesk;
  const text = el('span', '', child ? item.kind : item.name);
  text.append(el('small', '', child ? item.value : item.path));
  line.append(box, text);
  return line;
}
function deskKeys() {
  return Array.from(deskList.querySelectorAll('input:checked:enabled'), box => box.value);
}
function postDesk(action, extra = {}) {
  if (!deskDraft || !deskReady) return;
  const selected = deskKeys();
  deskReady = false;
  updateDesk();
  send({ t:'deskAction', id:deskDraft.id, action, selected, ...extra });
}
deskOK.onclick = () => postDesk('confirm');

function updateDesk() {
  const removing = deskDraft.mode === 'remove';
  let count = 0;
  for (const row of deskList.children) {
    const app = row.querySelector('.desk-app input');
    if (app.checked) count++;
    for (const child of row.querySelectorAll('.desk-child input')) child.disabled = removing || !app.checked;
  }
  const selected = deskKeys();
  const invalid = !deskReady || count < 1 || count > 16;
  deskOK.disabled = invalid;
  $('#desk-stat').textContent = removing ? 'Saved list only' : count + (count === 1 ? ' app' : ' apps') +
    (count > 16 ? ' · Max 16' : ' · ' + selected.length + ' total');
  if (deskDraft.mode !== 'capture') return;
  $('#desk-windows').disabled = invalid;
  const chrome = $('#desk-chrome');
  if (chrome) chrome.disabled = invalid || !deskDraft.rows.some(r => r.chrome && selected.includes(r.id));
  const browser = $('#desk-browser');
  if (!browser) return;
  for (const option of browser.options) option.disabled = !selected.includes(option.value);
  const first = Array.from(browser.options).find(option => !option.disabled);
  if (first && !selected.includes(browser.value)) browser.value = first.value;
  $('#desk-add').disabled = invalid || !first || !$('#desk-url').value.trim();
}
function deskOptions(rows) {
  const positions = deskButton('Positions & documents', () => postDesk('windows'));
  positions.id = 'desk-windows';
  deskActions.append(positions);
  if (rows.some(row => row.chrome)) {
    const tabs = deskButton('Import Chrome tabs', () => postDesk('chrome'));
    tabs.id = 'desk-chrome';
    deskActions.append(tabs);
  }
  const browsers = rows.filter(row => row.browser);
  if (!browsers.length) return;
  const manual = el('details'), select = el('select'), line = el('div', 'desk-bar');
  select.id = 'desk-browser';
  select.setAttribute('aria-label', 'Browser');
  for (const row of browsers) select.add(new Option(row.name, row.id));
  const url = deskInput('HTTPS link without query or fragment', 'https://example.com/docs', 1024);
  url.id = 'desk-url';
  url.oninput = updateDesk;
  const add = deskButton('Add', () => postDesk('link', { target:select.value, url:url.value.trim() }));
  add.id = 'desk-add';
  line.append(select, url, add);
  manual.append(el('summary', '', 'Add a link manually'), line);
  deskActions.append(manual);
}
function reviewDesk(draft) {
  clearTimeout(deskTimer);
  leaveGuide();
  toggleSettings(false);
  deskDraft = draft;
  deskReady = false;
  const capture = draft.mode === 'capture', removing = draft.mode === 'remove';
  const title = capture ? 'Save' : removing ? 'Forget' : 'Resume';
  $('#desk-title').textContent = title + ' “' + draft.name + '”';
  $('#desk-hint').textContent = capture
    ? 'Select up to 16 apps. Optionally read selected windows with Accessibility or import links from the front regular Chrome window.'
    : removing ? 'This removes the saved list. Files and open windows stay where they are.'
      : 'Check what to open or reposition. Links contact websites and may reopen tabs. Existing windows stay open.';
  $('#desk-note').textContent = draft.message || (capture ? 'Paths and links are stored locally, unencrypted. Check them for private information.' : '');
  deskActions.replaceChildren();
  if (capture) deskOptions(draft.rows);
  deskList.replaceChildren();
  for (const app of draft.rows) {
    const row = el('div', 'desk-card');
    row.append(deskChoice(app, false, draft.selected, removing));
    for (const item of app.items) row.append(deskChoice(item, true, draft.selected, removing));
    deskList.append(row);
  }
  deskCancel.textContent = 'Cancel';
  deskOK.hidden = false;
  deskOK.textContent = removing || draft.replacing ? 'Continue' : title + ' selected';
  deskList.inert = draft.loading;
  updateDesk();
  if (!deskDialog.open) deskDialog.showModal();
  deskCancel.focus({preventScroll:true});
  $('#desk-scroll').scrollTop = 0;
  setMode(state);
  if (!deskDialog.open || !deskDialog.getClientRects().length) return;
  send({ t:'deskPresented', id:draft.id });
  if (!draft.loading) deskTimer = setTimeout(() => {
    if (deskDraft?.id !== draft.id) return;
    deskReady = true;
    updateDesk();
  }, 550);
}

function settings(s) {
  if (s.routines) showRoutines(s.routines);
  S = { ...S, ...s };
  $('#space-count').textContent = S.workspaces?.length || '';
  updateAccess();
  updateBetaCheck();
  LiveVoice.access(!!S.mic, !!S.wake);
  if (S.workspaces) $('#desk-count').textContent = S.workspaces.length + ' saved · Review apps, windows and links';
  $('#build').textContent = S.version && S.build ? S.version + ' · Build ' + S.build : '';
  $('#wake-hint').textContent = S.micDenied
    ? 'Microphone access is off. Enable Kairo in System Settings → Privacy & Security → Microphone first.'
    : 'The microphone stays on while listening for “Kairo”. Wake detection runs on this Mac.';
  $('#s-automatic').disabled = !S.canSwitch;
  $('#s-automatic').checked = !!S.automatic;
  $('#auto-help').textContent = S.canSwitch
    ? 'Chats use Ollama on this Mac (ollama pull qwen3:1.7b). Tasks, attachments, screen requests and Deep questions go to Groq. Say “Ask locally” for private text or “Ask Groq” for cloud help. Switching starts a new conversation.'
    : 'Choose Groq above to use Ollama for chats and Groq for tasks.';
  $('#deep').title = S.automatic ? 'Send questions to Groq. Ask locally overrides Deep.' : 'Think harder before answering. Slower, better on hard problems';
  $('#mute').setAttribute('aria-pressed', S.voiceOn); $('#deep').setAttribute('aria-pressed', !!S.deep);
  for (const [id, k] of [['name', 'name'], ['sound', 'sound']]) if (document.activeElement !== $('#s-' + id)) $('#s-' + id).value = S[k] || '';
  $('#s-replyLanguage').value = S.replyLanguage || 'auto';
  $('#s-briefReplies').checked = !!S.briefReplies;
  $('#s-followSeconds').value = String(S.followSeconds || 20);
  $('#s-followSeconds').disabled = !S.follow;
  $('#s-showWindowOnLaunch').checked = !S.widget || !!S.showWindowOnLaunch;
  $('#s-showWindowOnLaunch').disabled = !S.widget;
  $('#s-speed').value = S.speed || 1; $('#s-wake').checked = !!S.wake; $('#s-follow').checked = !!S.follow; $('#s-widget').checked = !!S.widget; for (const k of ['mic', 'hands', 'screen']) { $('#p-' + k).classList.toggle('on', !!S[k]); $('#p-' + k + ' button').textContent = S[k] ? 'On' : 'Turn on'; $('#p-' + k + ' button').disabled = !!S[k]; } $('#s-login').checked = !!S.login; $('#brain-now').textContent = S.brain || '';
  if (S.voices) $('#s-voices').replaceChildren(...S.voices.map(v => { const b = el('button'); b.type = 'button'; b.setAttribute('role', 'radio'); b.setAttribute('aria-checked', v.id === S.voice); b.append(el('span', '', v.name), el('small', '', v.note)); b.onclick = () => send({ t: 'set', k: 'voice', v: v.id }); return b; }));
  if (s.personal) drawMemory(s.personal);
  if (s.memory) $('#s-memory').replaceChildren(...(s.memory.length ? s.memory.map(aiMemoryRow) : [el('li', 'none', 'No AI chat memories.')]));
  if (S.allowed) { const box = $('#s-allow'); box.replaceChildren(); if (S.allowed.length) { const ul = el('ul'); for (const a of S.allowed) { const li = el('li'), b = el('button', '', 'Ask again'); b.onclick = () => send({ t: 'revoke', id: a.id }); li.append(el('span', '', 'Always allowed: ' + a.title), b); ul.append(li); } box.append(ul); } }
  if (S.about) $('#s-about').textContent = S.about;
}
function toggleSettings(on, target) {
  const p = $('#settings'), open = on ?? !p.classList.contains('open');
  if (open && (approval || deskDialog.open)) return;
  if (open) CommandLibrary.close();
  memoryPage(false);
  p.classList.toggle('open', open);
  p.inert = !open;
  for (const node of [guide, $('#dock'), $('#top')]) node.inert = open;
  $('#dossier').inert = open || view !== 'dossier';
  updateNavigation();
  $('#open-settings').setAttribute('aria-expanded', open);
  if (!open) return (guide.hidden ? input : $('#try-clock')).focus();
  $('#quick-start').disabled = !guideAvailable();
  const focus = target ? $(target) : $('#set-close');
  if (target) focus.scrollIntoView({block: 'center'});
  else $('#settings .body').scrollTop = 0;
  focus.focus({preventScroll: true});
}
$('#open-settings').onclick = () => toggleSettings(true);

/* Sidebar shortcuts use the same views and permissions as Settings. */
// This view only reads the settings already sent by the app. Never request access.
function updateBetaCheck() {
  for (const [row, key] of Object.entries({wake:'wake', follow:'follow', sound:'voiceOn', hands:'hands', screen:'screen'})) {
    const field = $('#beta-' + row);
    field.textContent = 'Unknown';
    if (typeof S[key] === 'boolean') field.textContent = S[key] ? 'On' : 'Off';
  }
  let mic = 'Not granted';
  if (S.micDenied) mic = 'Blocked';
  else if (S.mic) mic = 'Allowed';
  $('#beta-mic').textContent = mic;
  const note = $('#beta-note');
  note.textContent = 'Try the clock in Quick start. Microphone access is optional.';
  if (S.wake || S.follow) note.textContent = 'Before testing, turn off wake listening and follow-ups in Hands-free.';
  else if (S.hands || S.screen) note.textContent = 'Use a separate test account without Accessibility or screen recording access.';
  else if (S.micDenied) note.textContent = 'Typing still works. You can skip the voice tasks.';
  else if (!S.voiceOn) note.textContent = 'Speak Answers is off. Turn it on before testing spoken replies.';
}
function updateAccess() {
  const wake = S.wake && S.mic;
  let status = 'Wake word off';
  let title = 'Prefer to speak?';
  if (S.micDenied) {
    status = 'Mic access blocked';
    title = 'Microphone off';
  } else if (wake) {
    status = 'Wake word on';
    title = status;
  } else if (S.wake) {
    status = 'Mic access needed';
  }
  $('#wake-status').textContent = status;
  $('#access-title').textContent = title;
  let help = 'Press Control + Option + K to talk. Allow microphone access when prompted.';
  if (S.micDenied) help = 'Allow Kairo in System Settings → Privacy & Security → Microphone. You can keep typing.';
  else if (wake) help = 'Say “Kairo” before a request. Wake listening uses your microphone in the background.';
  else if (S.mic) help = 'Press Control + Option + K to talk. Wait for Listening, then ask your question.';
  $('#access-note').textContent = help;
}
function updateNavigation() {
  const unavailable = !guideAvailable();
  $('#quick-start').disabled = unavailable;
  $('#nav-start').disabled = unavailable;
  $('#nav-library').disabled = unavailable;
  $('#nav-study').disabled = unavailable;
  $('#nav-notes').disabled = unavailable;
  $('#compact-library').disabled = unavailable;
  $('#rail').inert = !$('#settings').inert || !!approval;
  $('#tips').inert = unavailable || !['idle', 'speaking'].includes(state);
}
function openLibrary() {
  if (guideAvailable() && guide.hidden && $('#settings').inert) CommandLibrary.open(insertExample);
}
$('#nav-home').onclick = () => { show('core'); input.focus(); };
$('#nav-chat').onclick = () => show('dossier');
$('#nav-start').onclick = () => displayGuide(true);
$('#nav-library').onclick = openLibrary;
$('#nav-notes').onclick = () => send({t:'studyAction',action:'write'});
$('#nav-study').onclick = () => send({t:'studyAction',action:'pick'});
$('#library-practice').onclick = () => {
  if (!CommandLibrary.visible) return;
  CommandLibrary.close();
  VoicePractice.open(CommandLibrary.examples());
};
$('#compact-library').onclick = openLibrary;
$('#nav-desks').onclick = deskHome;
$('#nav-memory').onclick = () => { toggleSettings(true); memoryPage(true); };
$('#nav-routines').onclick = () => toggleSettings(true, routineForm.hidden ? '#routine-add' : '#routine-name');
$('#nav-access').onclick = () => toggleSettings(true, S.micDenied ? '#p-mic button' : '#s-wake');

function notice(e) {
  feed('', e.text, e.bad ? 'bad' : '');
  if (!e.caption) return;
  leaveGuide();
  capPlain(e.text);
  const button = $('#recover');
  const mic = e.recovery === 'mic' && !S.mic;
  button.hidden = !!approval || !(mic || e.recovery === 'ai');
  if (!button.hidden) {
    $('#tips').replaceChildren();
    button.textContent = mic ? 'Microphone settings' : 'AI settings';
    button.onclick = () => toggleSettings(true, mic ? '#p-mic button' : '#p-brain button');
  }
  if (e.bad) {
    setMode('error');
    setTimeout(() => state === 'error' && setMode('idle'), 2600);
  }
}

/* ---------- events from Swift ---------- */
const H = {
  practice: VoicePractice.on,
  liveCheck: LiveVoice.on,
  notesOpen: StudyPanel.writing, notesEvent: WritingDesk.receive,
  studyReview: StudyPanel.review, studyReady: StudyPanel.ready, studyWait: StudyPanel.wait,
  studyQuestion: StudyPanel.speech, studyGone: StudyPanel.close, studyPacket: StudyPanel.packet,
  studyAnswer: StudyPanel.answer, studyWarning(e) { StudyPanel.note(e.text); },
  taskPlan: TaskReview.show,
  taskGone: TaskReview.close,
  deskReview: reviewDesk,
  deskGone: clearDesk,
  deskError(e) { $('#desk-note').textContent = e.text; },
  personalResult(e) {
    if (!e.error) {
      memoryHome();
      $('#memory-back').focus();
      panel.scrollTop = 0;
    }
    memoryStatus.classList.toggle('error', !!e.error);
    memoryStatus.textContent = e.error || e.message;
    if (e.error) memoryStatus.scrollIntoView({block: 'nearest'});
  },
  routineResult(e) {
    if (e.saved) editRoutine(null);
    routineStatus.classList.toggle('error', !!e.error);
    routineStatus.textContent = e.error || 'Saved. Say “Run routine ' + e.saved + '”.';
    routineStatus.scrollIntoView({ block: 'nearest' });
  },
  init(e) {
    settings(e.settings);
    body.classList.remove('off');
    Core.boot();
    setMode('idle');
    tips();
    capPlain('');
    capAdd(e.greet || '');
    if (!S.voiceOn || !e.speaking) lightAll();
    cap.text = '';
    displayGuide(!!S.welcomePending && guideAvailable());
  },
  link(e) { $('#link').dataset.s = e.s; $('#link span').textContent = e.text; },
  state(e) {
    if (e.busy || e.s === 'listening') { leaveGuide(); $('#recover').hidden = true; }
    followUp = e.s === 'listening' && !!e.follow; if (e.s === 'listening' && (!followUp || $('#caption').classList.contains('you'))) capPlain('', 'you'); if (e.busy != null) busy = e.busy; setMode(e.s); if (e.s === 'idle' && !busy && $('#caption').classList.contains('you') && !$('#caption').classList.contains('was')) capPlain(''); },
  partial(e) { capPlain(e.text, 'you'); },
  ask(e) { if (deskDialog.open) clearDesk(); busy = true; ask(e.text); updateNavigation(); updateComposer(); },
  say(e) { capAdd(e.d); }, show(e) { showMore(e.d); }, fileMatches(e) { showFileMatches(e.rows, e.buttons); },
  filesExpired() { expireFileButtons(); },
  tool(e) { if (e.done) { tools.delete(e.id); feed(e.id, e.text, e.error ? 'bad' : ''); } else { tools.set(e.id, e); feed(e.id, e.detail ? `${e.label}: ${e.detail}` : e.label, 'run'); } setMode(state); },
  end(e) { busy = false; tools.clear(); for (const li of $('#feed').querySelectorAll('.run')) li.className = ''; if (!ex) return; if (!cap.text && !ex.show.trim() && e.stopped) capPlain(''); paint(); finish(); if (e.stopped) lightAll();
    ex.meta.replaceChildren(el('span', '', e.stopped ? 'Stopped' : (e.ms / 1000).toFixed(1) + ' s'));
    if (ex.show.trim()) {
      const src = ex, label = src.hasFiles ? 'Copy all relative paths' : 'Copy answer';
      const b = el('button', '', label);
      b.onclick = () => {
        send({ t: 'copy', text: src.hasFiles ? src.show : src.show.trim() });
        b.textContent = 'Copied';
        setTimeout(() => b.textContent = label, 1400);
      };
      ex.meta.append(b);
    }
    ex.meta.classList.add('in');
    setMode(state);
  },
  spoken(e) { spoken(e.text, e.dur); }, quiet() { lightAll(); },
  // a line Kairo says on its own (greeting, timer), outside any exchange
  line(e) { leaveGuide(); $('#recover').hidden = true; capPlain(''); const keep = ex; ex = null; cap.text = ''; capAdd(e.text); ex = keep; if (!e.speaking) lightAll(); cap.text = ''; if (e.text && view === 'dossier' && e.alert) show('core'); },
  level(e) { Core.audio(e.l, e.b); },
  tele(e) { Core.gauges(e); $('#tele').replaceChildren(...e.rows.flatMap(([k, v]) => [el('dt', '', k), el('dd', '', v)])); },
  approve(e) {
    if (deskDialog.open) clearDesk();
    leaveGuide();
    $('#recover').hidden = true;
    approval = e;
    toggleSettings(false);
    const detail = $('#ap-detail'), box = $('#approve');
    $('#ap-guidance').textContent = e.manual ? 'Approve on screen only' : 'Voice approval applies once';
    if (e.changed) $('#ap-guidance').textContent = 'Result changed · Approve on screen only';
    reviewOptions(e);
    $('#ap-title').textContent = e.title;
    detail.value = e.detail || '';
    detail.hidden = !detail.value;
    detail.setSelectionRange(0, 0);
    $('#approve [data-d=always]').hidden = !e.always;
    $('#approve [data-d=task]').hidden = !e.task;
    box.hidden = false;
    box.scrollTop = 0;
    approval.at = performance.now();
    detail.style.height = 'auto';
    detail.style.height = detail.scrollHeight + 'px';
    detail.scrollTop = 0;
    $('#ap-title').scrollTop = 0;
    // Never focus a positive action. Require the full text to be reachable first.
    const check = () => {
      if (approval !== e) return;
      const remaining = [detail, $('#ap-title')].some(p => p.scrollTop + p.clientHeight + 2 < p.scrollHeight);
      for (const button of box.querySelectorAll('button[data-d]:not([data-d=deny])')) button.disabled = remaining;
      box.querySelector('.go').textContent = remaining ? 'Scroll to review' : 'Allow once';
    };
    detail.onscroll = $('#ap-title').onscroll = check;
    check();
    requestAnimationFrame(check);
    if (!detail.hidden && !$('#input').value.trim()) detail.focus();
    setMode(state);
  },
  approveGone(e) { if (approval && approval.id === e.id) { approval = null; reviewOptions(null); $('#ap-detail').value = ''; $('#approve').hidden = true; $('#input').focus(); setMode(state); } },
  timers(e) { timers = e.list; if (!timers.length) onTimers(); clock(); }, settings(e) { settings(e.settings); },
  notice,
  view(e) { if (e.v === 'settings') toggleSettings(); if (e.v === 'history' && ($('#log').children.length || view === 'dossier')) show(view === 'dossier' ? 'core' : 'dossier'); if (e.v === 'focus' && $('#settings').inert) (guide.hidden ? input : $('#try-clock')).focus(); },
  cleared() { $('#nav-chat').disabled = true; $('#recover').hidden = true; ex = null; $('#log').replaceChildren(); $('#feed').replaceChildren(); capPlain(''); show('core'); tips(); setMode('idle'); },
  files(e) {
    if (e.list.length) leaveGuide();
    $('#files').replaceChildren(...e.list.map((n, i) => { const li = el('li'), x = el('button', '', '×'); x.type = 'button'; x.setAttribute('aria-label', 'Remove ' + n); x.onclick = () => send({ t: 'detach', i }); li.append(el('span', '', n), x); return li; })); updateNavigation(); if (!busy) input.placeholder = e.list.length ? 'Ask about ' + (e.list.length > 1 ? 'these files' : 'this file') : 'Ask anything'; },
  power(e) { Core.power(e.saving); },
  visible(e) { hudVisible = e.on; syncOrb(); clock(); }, away(e) { away = e.on; Core.rest(away || !guide.hidden); }
};
window.KairoUI = {
  on(e) {
    const f = H[e.t];
    if (!f) return;
    try {
      // A pending approval, new turn or attachment must never sit behind the library.
      if (['init', 'approve', 'ask', 'cleared', 'deskReview', 'taskPlan', 'notesOpen', 'studyReview', 'line'].includes(e.t)
        || (e.t === 'files' && e.list.length) || (e.t === 'state' && (e.busy || e.s === 'listening'))) {
        CommandLibrary.close();
        VoicePractice.close();
      }
      if ((e.t === 'visible' && !e.on) || (e.t === 'view' && e.v !== 'focus')) VoicePractice.close();
      if (['init', 'cleared', 'end', 'deskReview'].includes(e.t)) TaskReview.close();
      if (['init','cleared'].includes(e.t)) StudyPanel.close();
      if (e.t === 'state') WritingDesk.state(e.s);
      if (e.t === 'state') StudyPanel.listening(e.s === 'listening');
      if (e.t === 'state') TaskReview.listening(e.s === 'listening');
      f(e);
    } catch (x) {
      console.error(e.t, x);
      send({ t: 'log', text: `${e.t}: ${x.message}` });
    }
  }
};

/* ---------- input ---------- */
const input = $('#input');
function updateComposer() {
  const stop = (busy || state === 'speaking' || state === 'listening') && !input.value.trim();
  body.classList.toggle('busy', stop);
  $('#send').setAttribute('aria-label', stop ? 'Stop' : 'Send');
}
function fit() { updateComposer(); input.style.height = '38px'; input.style.height = Math.min(148, input.scrollHeight) + 'px'; }
function submit(text) {
  text = text.trim(); if (!text) return; input.value = ''; $('#tips').hidden = false; fit();
  if (approval?.resultNumber) return send({ t: 'fileReply', id: approval.id, text });
  send({ t: 'ask', text });
}
const active = () => busy || state === 'speaking' || state === 'listening';
$('#cmd').onsubmit = e => { e.preventDefault(); if (!input.value.trim() && active()) return send({ t: 'stop' }); submit(input.value); };
input.oninput = () => { $('#tips').hidden = !!input.value; fit(); if (input.value.length === 1 && state === 'speaking') send({ t: 'hush' }); if (input.value && state === 'listening') send({ t: 'hush' }); };
input.onkeydown = e => { if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) { e.preventDefault(); if (input.value.trim()) submit(input.value); } };
$('#send').addEventListener('click', e => { if ((busy || state === 'speaking') && !input.value.trim()) { e.preventDefault(); send({ t: 'stop' }); } });
$('#mic').onclick = () => send({ t: 'talk' });
$('#deep').onclick = () => send({ t: 'set', k: 'deep', v: !S.deep }); $('#mute').onclick = () => send({ t: 'set', k: 'voiceOn', v: !S.voiceOn });
for (const b of document.querySelectorAll('#approve button[data-d]')) {
  // Never let a press begun on an older path approve a replacement.
  let pressed;
  b.onpointerdown = () => { pressed = approval?.id; };
  b.onclick = e => {
    if (!approval || (e.detail && pressed && pressed !== approval.id)) return;
    if (b.dataset.d !== 'deny' && performance.now() - approval.at < 450) return;
    send({ t: 'approve', id: approval.id, d: b.dataset.d });
  };
}
addEventListener('keydown', e => {
  if (e.key !== 'Escape') return; e.preventDefault();
  if (StudyPanel.visible()) return StudyPanel.exit();
  if (TaskReview.visible()) return TaskReview.stop();
  if (VoicePractice.visible) return VoicePractice.close();
  if (CommandLibrary.visible) return CommandLibrary.close();
  if (deskDialog.open) return cancelDesk();
  if (approval) return send({ t: 'approve', id: approval.id, d: 'deny' });
  if (!panel.hidden) return (editor.hidden ? $('#memory-back') : $('#cancel-fact')).click();
  if ($('#settings').classList.contains('open')) return toggleSettings(false);
  if (!guide.hidden) return leaveGuide();
  if (active()) return send({ t: 'stop' }); if (view === 'dossier') return show('core'); send({ t: 'hide' });
});
document.addEventListener('click', e => {
  const c = e.target.closest('.copy'); if (c) { send({ t: 'copy', text: c.dataset.copy }); c.textContent = 'Copied'; setTimeout(() => c.textContent = 'Copy', 1400); return; }
  const a = e.target.closest('a[data-url]'); if (a) { e.preventDefault(); send({ t: 'open', url: a.dataset.url }); }
});
$('#dossier').addEventListener('keydown', e => { if (e.key === 'Enter' && e.target.dataset.url) send({ t: 'open', url: e.target.dataset.url }); });
$('#set-close').onclick = () => toggleSettings(false);
for (const [id, k] of [['name', 'name'], ['sound', 'sound']]) $('#s-' + id).onchange = e => send({ t: 'set', k, v: e.target.value.trim() });
$('#s-speed').onchange = e => send({ t: 'set', k: 'speed', v: +e.target.value });
for (const k of ['mic', 'hands', 'screen']) $('#p-' + k + ' button').onclick = () => send({ t: 'permit', k });
$('#p-brain button').onclick = () => send({ t: 'brain' });
$('#s-replyLanguage').onchange = e => send({ t: 'set', k: 'replyLanguage', v: e.target.value });
$('#s-followSeconds').onchange = e => send({ t: 'set', k: 'followSeconds', v: Number(e.target.value) });
for (const k of ['widget', 'showWindowOnLaunch', 'wake', 'follow', 'login', 'automatic', 'briefReplies']) $('#s-' + k).onchange = e => send({ t: 'set', k, v: e.target.checked });
// a pasted screenshot becomes an attachment
input.addEventListener('paste', e => { const f = [...(e.clipboardData?.files || [])].find(f => f.type.startsWith('image/')); if (!f) return; e.preventDefault(); const r = new FileReader(); r.onload = () => send({ t: 'image', data: String(r.result).split(',')[1] }); r.readAsDataURL(f); });
addEventListener('dragover', e => e.preventDefault()); addEventListener('drop', e => e.preventDefault());

$('#dossier').inert = true;
new ResizeObserver(() => {
  const dock = $('#dock');
  if (dock.offsetHeight) body.style.setProperty('--dock-height', dock.offsetHeight + 'px');
}).observe($('#dock'));
body.classList.add('off'); Core.init($('#gl'), $('#bezel')); place(true); clock(); send({ t: 'ready', gl: Core.ok });
