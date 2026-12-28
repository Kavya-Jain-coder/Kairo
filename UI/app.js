'use strict';
/* HUD behaviour. Swift owns the truth and pushes events into KairoUI.on(); this file only draws them. */
const $ = s => document.querySelector(s), body = document.body;
const el = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text != null) n.textContent = text; return n; };
const send = m => { try { webkit.messageHandlers.kairo.postMessage(m); } catch { console.log('→', JSON.stringify(m)); } };

let S = { name: '', voiceOn: true }, state = 'idle', followUp = false, busy = false, ex = null, naming = false, approval = null, timers = [], tools = new Map(), view = 'core', pinned = false;

/* ---------- layout: CSS places an invisible slot, the core glides to it ---------- */
function place(snap) {
  const r = $('#slot').getBoundingClientRect(), R = r.width / 2 / 1.56, x = r.left + r.width / 2, y = r.top + r.height / 2;
  Core.place(x, y, R, snap); body.style.setProperty('--cx', x + 'px'); body.style.setProperty('--cy', y + 'px');
  $('#voice').style.top = y + R * (R < 92 ? 1.42 : 1.60) + 12 + 'px';
  const wide = innerWidth > 760 && view === 'dossier', d = $('#dossier');
  Core.leader(wide ? { x: d.offsetLeft + 20, y: d.offsetTop + 36 } : null);
}
addEventListener('resize', () => place(false));
function show(v) { if (view === v) return; view = v; body.dataset.view = v; place(false); }

/* ---------- modes ---------- */
const LABEL = { idle: '', listening: 'Listening', thinking: 'Thinking', speaking: '', working: 'Working', waiting: 'Needs your OK', error: '' };
function setMode(s) {
  state = s; const running = [...tools.values()].pop();
  const shown = approval ? 'waiting' : s === 'thinking' && running ? 'working' : s;
  body.dataset.state = shown; Core.mode(shown);
  const m = $('#mode'), t = shown === 'listening' && followUp ? 'Listening · No wake word' : shown === 'working' ? running.label : LABEL[shown]; m.textContent = t || '';
  // while a tool runs, say what it is doing where the question was, so nothing jumps
  if (shown === 'working' && running.detail && /\b(was|doing)\b/.test($('#caption').className)) capPlain(running.detail, 'doing');
  $('#input').placeholder = shown === 'listening' ? 'Listening…' : naming ? 'Type your name' : 'Ask anything';
  body.classList.toggle('busy', busy || s === 'speaking'); $('#send').setAttribute('aria-label', busy || s === 'speaking' ? 'Stop' : 'Send');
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
  finish(); capPlain(text, 'you was'); $('#tips').replaceChildren();
  const box = el('article', 'ex'), q = el('p', 'q', text), lead = el('p', 'lead'), doc = el('div', 'doc'), meta = el('div', 'meta'); box.append(q, lead, doc, meta); $('#log').append(box);
  ex = { box, lead, doc, meta, show: '', q: text, dirty: false, live: true, t0: performance.now() }; cap.text = ''; tools.clear();
  const d = $('#dossier'); requestAnimationFrame(() => d.scrollTo({ top: box.offsetTop - 20, behavior: view === 'dossier' ? 'smooth' : 'instant' }));
}
function finish() { if (ex) ex.live = false; }
function paint() { if (!ex || !ex.dirty) return; ex.dirty = false; Doc.render(ex.doc, ex.show, ex.live); }
function showMore(delta) { if (!ex) return; ex.show += delta; if (ex.show.trim()) { if (view !== 'dossier') show('dossier'); if (!ex.dirty) { ex.dirty = true; requestAnimationFrame(paint); } } }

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

const TIPS = ['What can you do?', 'Brief me on today’s top news', 'How is my Mac doing?', 'What’s on my screen?'];
function tips() { $('#tips').replaceChildren(...TIPS.map(t => { const b = el('button', '', t); b.type = 'button'; b.onclick = () => submit(t); return b; })); }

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
function settings(s) {
  if (s.routines) showRoutines(s.routines);
  S = { ...S, ...s };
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
  $('#s-speed').value = S.speed || 1; $('#s-wake').checked = !!S.wake; $('#s-follow').checked = !!S.follow; $('#s-widget').checked = !!S.widget; for (const k of ['mic', 'hands', 'screen']) { $('#p-' + k).classList.toggle('on', !!S[k]); $('#p-' + k + ' button').textContent = S[k] ? 'On' : 'Turn on'; $('#p-' + k + ' button').disabled = !!S[k]; } $('#s-login').checked = !!S.login; $('#brain-now').textContent = S.brain || '';
  if (S.voices) $('#s-voices').replaceChildren(...S.voices.map(v => { const b = el('button'); b.type = 'button'; b.setAttribute('role', 'radio'); b.setAttribute('aria-checked', v.id === S.voice); b.append(el('span', '', v.name), el('small', '', v.note)); b.onclick = () => send({ t: 'set', k: 'voice', v: v.id }); return b; }));
  if (S.memory) $('#s-memory').replaceChildren(...(S.memory.length ? S.memory.map(m => { const li = el('li'), b = el('button', '', 'Forget'); b.onclick = () => send({ t: 'forget', id: m.id }); li.append(el('span', '', m.text), b); return li; }) : [el('li', 'none', 'Nothing yet. Say “remember that…” and review the request.')]));
  if (S.allowed) { const box = $('#s-allow'); box.replaceChildren(); if (S.allowed.length) { const ul = el('ul'); for (const a of S.allowed) { const li = el('li'), b = el('button', '', 'Ask again'); b.onclick = () => send({ t: 'revoke', id: a.id }); li.append(el('span', '', 'Always allowed: ' + a.title), b); ul.append(li); } box.append(ul); } }
  if (S.about) $('#s-about').textContent = S.about;
}
function toggleSettings(on) { const p = $('#settings'), open = on ?? !p.classList.contains('open'); p.classList.toggle('open', open); p.inert = !open; if (!open) $('#input').focus(); }

/* ---------- events from Swift ---------- */
const H = {
  routineResult(e) {
    if (e.saved) editRoutine(null);
    routineStatus.classList.toggle('error', !!e.error);
    routineStatus.textContent = e.error || 'Saved. Say “Run routine ' + e.saved + '”.';
    routineStatus.scrollIntoView({ block: 'nearest' });
  },
  init(e) { settings(e.settings); naming = !S.name; body.classList.remove('off'); Core.boot(); setMode('idle'); if (!naming) tips(); capPlain(e.greet || ''); cap.text = e.greet || ''; capPlain(''); capAdd(e.greet || ''); if (!S.voiceOn || !e.speaking) lightAll(); cap.text = ''; $('#input').focus(); },
  link(e) { $('#link').dataset.s = e.s; $('#link span').textContent = e.text; },
  state(e) { followUp = e.s === 'listening' && !!e.follow; if (e.s === 'listening' && (!followUp || $('#caption').classList.contains('you'))) capPlain('', 'you'); if (e.busy != null) busy = e.busy; setMode(e.s); if (e.s === 'idle' && !busy && $('#caption').classList.contains('you') && !$('#caption').classList.contains('was')) capPlain(''); },
  partial(e) { capPlain(e.text, 'you'); },
  ask(e) { busy = true; ask(e.text); },
  say(e) { capAdd(e.d); }, show(e) { showMore(e.d); },
  tool(e) { if (e.done) { tools.delete(e.id); feed(e.id, e.text, e.error ? 'bad' : ''); } else { tools.set(e.id, e); feed(e.id, e.detail ? `${e.label}: ${e.detail}` : e.label, 'run'); } setMode(state); },
  end(e) { busy = false; tools.clear(); for (const li of $('#feed').querySelectorAll('.run')) li.className = ''; if (!ex) return; if (!cap.text && !ex.show.trim() && e.stopped) capPlain(''); paint(); finish(); if (e.stopped) lightAll();
    ex.meta.replaceChildren(el('span', '', e.stopped ? 'Stopped' : `${(e.ms / 1000).toFixed(1)} s`)); if (ex.show.trim()) { const src = ex, b = el('button', '', 'Copy answer'); b.onclick = () => { send({ t: 'copy', text: src.show.trim() }); b.textContent = 'Copied'; setTimeout(() => b.textContent = 'Copy answer', 1400); }; ex.meta.append(b); } ex.meta.classList.add('in'); setMode(state); },
  spoken(e) { spoken(e.text, e.dur); }, quiet() { lightAll(); },
  // a line Kairo says on its own (greeting, timer), outside any exchange
  line(e) { capPlain(''); const keep = ex; ex = null; cap.text = ''; capAdd(e.text); ex = keep; if (!e.speaking) lightAll(); cap.text = ''; if (e.text && view === 'dossier' && e.alert) show('core'); },
  level(e) { Core.audio(e.l, e.b); },
  tele(e) { Core.gauges(e); $('#tele').replaceChildren(...e.rows.flatMap(([k, v]) => [el('dt', '', k), el('dd', '', v)])); },
  approve(e) {
    approval = e;
    toggleSettings(false);
    const detail = $('#ap-detail'), box = $('#approve');
    $('#ap-guidance').textContent = e.manual ? 'Approve on screen only' : 'Voice approval applies once';
    $('#ap-title').textContent = e.title;
    detail.value = e.detail || '';
    detail.hidden = !detail.value;
    detail.setSelectionRange(0, 0);
    $('#approve [data-d=always]').hidden = !e.always;
    $('#approve [data-d=task]').hidden = !e.task;
    box.hidden = false;
    approval.at = performance.now();
    detail.style.height = 'auto';
    detail.style.height = detail.scrollHeight + 'px';
    detail.scrollTop = 0;
    $('#ap-title').scrollTop = 0;
    // Never focus a positive action. Require the full text to be reachable first.
    const check = () => {
      if (approval !== e) return;
      const remaining = [detail, $('#ap-title')].some(p => p.scrollTop + p.clientHeight + 2 < p.scrollHeight);
      for (const button of box.querySelectorAll('button:not([data-d=deny])')) button.disabled = remaining;
      box.querySelector('.go').textContent = remaining ? 'Scroll to review' : 'Allow once';
    };
    detail.onscroll = $('#ap-title').onscroll = check;
    check();
    requestAnimationFrame(check);
    if (!detail.hidden && !$('#input').value.trim()) detail.focus();
    setMode(state);
  },
  approveGone(e) { if (approval && approval.id === e.id) { approval = null; $('#approve').hidden = true; $('#input').focus(); setMode(state); } },
  timers(e) { timers = e.list; if (!timers.length) onTimers(); clock(); }, settings(e) { settings(e.settings); if (naming && S.name) { naming = false; setMode(state); if (!ex) tips(); } },
  notice(e) { feed('', e.text, e.bad ? 'bad' : ''); if (e.caption) { capPlain(e.text); if (e.bad) { setMode('error'); setTimeout(() => state === 'error' && setMode('idle'), 2600); } } },
  view(e) { if (e.v === 'settings') toggleSettings(); if (e.v === 'history' && ($('#log').children.length || view === 'dossier')) show(view === 'dossier' ? 'core' : 'dossier'); if (e.v === 'focus') $('#input').focus(); },
  cleared() { ex = null; $('#log').replaceChildren(); $('#feed').replaceChildren(); capPlain(''); show('core'); tips(); setMode('idle'); },
  files(e) { $('#files').replaceChildren(...e.list.map((n, i) => { const li = el('li'), x = el('button', '', '×'); x.type = 'button'; x.setAttribute('aria-label', 'Remove ' + n); x.onclick = () => send({ t: 'detach', i }); li.append(el('span', '', n), x); return li; })); if (!busy && !naming) input.placeholder = e.list.length ? 'Ask about ' + (e.list.length > 1 ? 'these files' : 'this file') : 'Ask anything'; },
  power(e) { Core.power(e.saving); },
  visible(e) { hudVisible = e.on; Core.pause(!e.on); clock(); }, away(e) { Core.rest(e.on); }
};
window.KairoUI = { on(e) { const f = H[e.t]; if (!f) return; try { f(e); } catch (x) { console.error(e.t, x); send({ t: 'log', text: `${e.t}: ${x.message}` }); } } };

/* ---------- input ---------- */
const input = $('#input');
function fit() { input.style.height = '38px'; input.style.height = Math.min(148, input.scrollHeight) + 'px'; }
// The reply to "What should I call you?". Only a clear name is taken here; anything else goes to Claude, who
// knows what was asked. "Priya", "I'm Priya", "call me boss" are clear; "latest news" and "i'm tired" are not.
const NOTNAME = /^(?:hi|hello|hey|yo|kairo|yes|yeah|no|nope|ok|okay|sure|thanks|thank|please|test|testing|skip|later|nothing|none|there|what|who|why|how|when|where|which|can|could|do|does|is|are|will|would|should|tell|show|open|play|pause|set|start|stop|search|find|give|write|explain|help|good|not|weather|news|time|date|today|tomorrow|calendar|reminders?|timer|alarm|music|spotify|safari|chrome|youtube|google|gmail|email|notes?|battery|volume|settings|summari[sz]e|translate|define|calculate|convert|compare|draft|brief|joke|quit|exit|cancel|mute|screen|clipboard|maths?|code)$/i;
function nameIn(t) {
  // Strip sentence punctuation once, before testing individual name words.
  // A period may also belong to an initial, as in "A. P. Singh".
  let end = t.length;
  while (end && /[\s.!]/u.test(t[end - 1])) end--;
  let name = t.slice(0, end);
  const greeting = /^(?:hi|hello|hey)\b[\s,!.]*/i.exec(name);
  if (greeting) name = name.slice(greeting[0].length).replace(/^kairo\b[\s,!.]*/i, '');
  const explicit = /^(?:(?:you can |please |just )*call me|my name(?:['’]?s| is)|the name['’]?s)\s+/i.exec(name);
  const intro = explicit || /^(?:it['’]?s|i['’]?m|i am|this is)\s+/i.exec(name);
  if (intro) name = name.slice(intro[0].length);
  const words = name.split(/\s+/, 4);
  if (words.length > 3 || NOTNAME.test(words[0])) return '';
  if (!words.every(w => /^\p{L}[\p{L}\p{M}'’.-]*$/u.test(w))) return '';
  if (!explicit && (intro || words.length > 1) && words.some(w => /^\p{Ll}/u.test(w))) return '';
  const lowercase = name === name.toLowerCase();
  return words.map(w => lowercase ? w[0].toUpperCase() + w.slice(1) : w).join(' ');
}
function submit(text) {
  text = text.trim(); if (!text) return; input.value = ''; fit();
  if (naming) { naming = false; setMode('idle'); const name = $('#files').children.length ? '' : nameIn(text); if (name) { send({ t: 'set', k: 'name', v: name, first: true }); tips(); return; } }
  send({ t: 'ask', text });
}
const active = () => busy || state === 'speaking' || state === 'listening';
$('#cmd').onsubmit = e => { e.preventDefault(); if (!input.value.trim() && active()) return send({ t: 'stop' }); submit(input.value); };
input.oninput = () => { fit(); if (input.value.length === 1 && state === 'speaking') send({ t: 'hush' }); if (input.value && state === 'listening') send({ t: 'hush' }); };
input.onkeydown = e => { if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) { e.preventDefault(); if (input.value.trim()) submit(input.value); } };
$('#send').addEventListener('click', e => { if ((busy || state === 'speaking') && !input.value.trim()) { e.preventDefault(); send({ t: 'stop' }); } });
$('#mic').onclick = () => send({ t: 'talk' });
$('#deep').onclick = () => send({ t: 'set', k: 'deep', v: !S.deep }); $('#mute').onclick = () => send({ t: 'set', k: 'voiceOn', v: !S.voiceOn });
for (const b of document.querySelectorAll('#approve button')) b.onclick = () => { if (!approval || (b.dataset.d !== 'deny' && performance.now() - approval.at < 450)) return; send({ t: 'approve', id: approval.id, d: b.dataset.d }); };
addEventListener('keydown', e => {
  if (e.key !== 'Escape') return; e.preventDefault();
  if (approval) return send({ t: 'approve', id: approval.id, d: 'deny' }); if ($('#settings').classList.contains('open')) return toggleSettings(false);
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
for (const k of ['widget', 'wake', 'follow', 'login', 'automatic', 'briefReplies']) $('#s-' + k).onchange = e => send({ t: 'set', k, v: e.target.checked });
// a pasted screenshot becomes an attachment
input.addEventListener('paste', e => { const f = [...(e.clipboardData?.files || [])].find(f => f.type.startsWith('image/')); if (!f) return; e.preventDefault(); const r = new FileReader(); r.onload = () => send({ t: 'image', data: String(r.result).split(',')[1] }); r.readAsDataURL(f); });
addEventListener('dragover', e => e.preventDefault()); addEventListener('drop', e => e.preventDefault());

body.classList.add('off'); Core.init($('#gl'), $('#bezel')); place(true); clock(); send({ t: 'ready', gl: Core.ok });
