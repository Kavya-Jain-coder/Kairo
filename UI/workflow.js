'use strict';
// Swift owns the plan. The page may request a revision or send a button
// decision for the displayed revision. No filesystem paths cross back.
const TaskReview = (() => {
  const get = id => document.getElementById('task-' + id);
  const dialog = get('plan');
  const titles = {
    preview: 'Review plan', paused: 'Plan paused', running: 'Running plan',
    folder: 'Review file search', results: 'Review matches', checking: 'Check Finder'
  };
  let current = null;
  let delay;
  let recording = false;

  function button(label, callback, description) {
    const node = el('button', '', label);
    node.type = 'button';
    if (description) node.setAttribute('aria-label', description);
    node.onclick = callback;
    return node;
  }

  function post(event, action, number, text) {
    if (event !== current || !dialog.open) return;
    const message = { t: 'taskAction', id: event.id, action };
    if (number != null) message.number = number;
    if (text != null) message.text = text;
    send(message);
  }

  function editor(row, event, n) {
    const old = dialog.querySelector('.task-editor');
    if (old) old.remove();
    const form = el('form', 'task-editor');
    const input = document.createElement('input');
    input.maxLength = 120;
    input.placeholder = 'One step, e.g. Timer 20 min';
    input.setAttribute('aria-label', 'Replace step ' + n);
    const apply = el('button', '', 'Apply');
    apply.type = 'submit';
    form.onsubmit = e => {
      e.preventDefault();
      if (input.value.trim()) post(event, 'edit', n, input.value.trim());
    };
    form.append(input, apply, button('Back', () => form.remove()));
    row.append(form);
    input.focus();
  }

  function stepRow(event, item, index) {
    const row = el('li', 'task-step');
    row.classList.toggle('omitted', !!item.skip);
    if (index === event.index && event.stage !== 'preview') row.setAttribute('aria-current', 'step');
    const top = el('div', 'task-row');
    const n = index + 1;
    const text = el('div', 'task-copy');
    text.append(el('strong', '', item.title), el('small', '', item.detail));
    if (item.status !== 'Pending') text.append(el('span', 'task-status', item.status));
    top.append(el('span', 'task-number', String(n)), text);
    if (item.edit) {
      const tools = el('div', 'task-edit');
      const action = item.skip ? 'Restore' : 'Skip';
      tools.append(button('Edit', () => editor(row, event, n), 'Edit step ' + n),
        button(action, () => post(event, 'skip', n), action + ' step ' + n));
      top.append(tools);
    }
    row.append(top);
    return row;
  }

  function matches(event) {
    const review = get('review');
    review.replaceChildren();
    if (event.scope) review.append(el('p', 'task-info', event.scope));
    if (event.path) review.append(el('p', 'task-info', 'Selected file\n' + event.path));
    for (const [index, match] of event.choices.entries()) {
      const number = index + 1;
      const title = number + '. ' + match.path;
      const row = event.finder ? button(title, () => post(event, 'choose', number)) : el('p', '', title);
      row.className = 'task-file';
      if (event.finder) row.setAttribute('aria-pressed', String(event.selected === number));
      if (match.modified) row.append(el('small', '', match.modified));
      review.append(row);
    }
  }

  function listening(on) {
    recording = on;
    if (!current) return;
    const mic = get('talk');
    if (mic) mic.textContent = on ? 'Listening…' : 'Speak';
    const confirm = get('confirm');
    if (confirm) confirm.disabled = recording || !current.enabled || !confirm.dataset.ready;
  }

  function controls(event) {
    const bar = get('controls');
    const cancel = button('Stop', stop);
    bar.replaceChildren(cancel);
    if (event.stage !== 'paused' && !event.pausing) bar.append(button('Pause', () => post(event, 'pause')));
    if (event.stage !== 'running') {
      const talk = button('Speak', () => post(event, 'listen'), 'Speak a correction or stop');
      talk.id = 'task-talk';
      bar.append(talk);
    }
    if (event.action) {
      const confirm = button(event.action, () => post(event, 'confirm'));
      confirm.id = 'task-confirm';
      confirm.disabled = true;
      bar.append(confirm);
      delay = setTimeout(() => {
        if (event !== current) return;
        confirm.dataset.ready = 'yes';
        listening(recording);
      }, 500);
    }
    listening(recording);
    return cancel;
  }

  function show(event) {
    clearTimeout(delay);
    current = event;
    get('title').textContent = titles[event.stage] || 'Task plan';
    get('note').textContent = event.note;
    get('count').textContent = event.items.length + ' STEPS';
    matches(event);
    get('steps').replaceChildren(...event.items.map((step, i) => stepRow(event, step, i)));
    get('hint').textContent = event.stage === 'results' && event.finder
      ? 'Speak a correction like “Nahi, doosri file”. Confirm the path on screen.'
      : 'Stop ends the plan. Completed changes stay in effect.';
    const safe = controls(event);
    if (!dialog.open) dialog.showModal();
    safe.focus({ preventScroll: true });
    get('body').scrollTop = 0;
  }

  function close() {
    clearTimeout(delay);
    current = null;
    recording = false;
    dialog.close();
    for (const id of ['steps', 'controls', 'review', 'note', 'hint']) get(id).replaceChildren();
  }

  function stop() { if (current) post(current, 'cancel'); }
  dialog.oncancel = event => { event.preventDefault(); stop(); };
  return { show, close, stop, listening, visible: () => dialog.open };
})();
