'use strict';

// The only outbound messages are practice requests. Never reuse the chat composer.
const VoicePractice = (() => {
  const dialog = document.getElementById('practice');
  const find = name => document.getElementById('practice-' + name);
  const input = find('input'), record = find('record'), progress = find('progress');
  let session = '', sequence = 0, ready = false, recording = false, opening;
  let typed, heard, countdown;

  function countDown() {
    let seconds = 5;
    progress.textContent = 'Speak now · 5 seconds';
    countdown = setInterval(() => {
      seconds -= 1;
      progress.textContent = seconds > 0 ? 'Speak now · ' + seconds + 's' : 'Finishing…';
      if (seconds === 0) clearInterval(countdown);
    }, 1000);
  }

  function post(action, extra = {}) {
    if (session) send({ t: 'practice', action, id: session, ...extra });
  }

  function display(name, text) {
    const node = find(name);
    node.textContent = text;
    node.hidden = !text;
  }

  function update() {
    input.disabled = !ready || recording;
    find('check').disabled = input.disabled || !input.value.trim();
    find('clear').disabled = input.disabled || !(input.value || heard || progress.textContent);
    for (const row of find('examples').children) row.disabled = input.disabled;
    record.disabled = !ready;
    record.querySelector('span').textContent = recording ? 'Cancel recording' : 'Record for 5 seconds';
    dialog.classList.toggle('is-recording', recording);
    display('typed', typed?.label || '');
    display('heard', heard?.label || '');
    display('transcript', heard?.text || '');
    compare();
  }

  function compare() {
    if (!typed || !heard) return display('comparison', '');
    const node = find('comparison');
    const both = typed.comparable && heard.comparable;
    const same = both && typed.label.normalize() === heard.label.normalize();
    node.classList.toggle('same', same);
    if (same) return display('comparison', 'Same built-in meaning. Nothing ran.');
    if (typed.protective && !heard.protective) {
      return display('comparison', 'The spoken result missed a stop or refusal. Stay in practice and check the words. Nothing ran.');
    }
    if (typed.protective && heard.protective && !both) {
      return display('comparison', 'Both phrases were guarded. Check the words before relying on voice.');
    }
    if (!typed.comparable) return display('comparison', 'Try a simpler example. This check only compares supported built-in commands.');
    display('comparison', 'Different result. Check the words above, then repeat the phrase in a quiet room.');
  }

  function clear() {
    typed = null;
    heard = null;
    input.value = '';
    progress.textContent = '';
    update();
  }

  function close(notify = true) {
    if (!session) return;
    clearTimeout(opening);
    clearInterval(countdown);
    if (notify) post('close');
    session = '';
    ready = false;
    recording = false;
    dialog.close();
    clear();
    find('examples').replaceChildren();
    find('state').textContent = 'Starting…';
  }

  function open(examples) {
    if (session) return;
    session = 'practice-' + (++sequence);
    clear();
    for (const phrase of examples) {
      const button = document.createElement('button');
      button.type = 'button';
      button.textContent = phrase;
      button.disabled = true;
      button.onclick = () => {
        input.value = phrase;
        input.focus();
        check();
      };
      find('examples').append(button);
    }
    dialog.showModal();
    opening = setTimeout(() => {
      if (session && !ready) find('state').textContent = 'Close and reopen to retry.';
    }, 4000);
    post('open');
  }

  function check() {
    if (!ready || recording || !input.value.trim()) return;
    typed = null;
    update();
    post('type', { text: input.value });
  }

  function on(e) {
    if (!session || e.id !== session) return;
    if (e.step === 'closed') return close(false);
    if (e.step === 'ready' || e.step === 'busy') {
      clearTimeout(opening);
      ready = e.step === 'ready';
      find('state').textContent = ready ? 'Wake paused · No AI or actions' : 'Finish the current task, then reopen.';
      update();
      if (ready) input.focus();
      return;
    }
    if (!ready) return;
    if (e.step === 'typed') {
      if (e.text === input.value) typed = e;
      return update();
    }
    if (!recording) return;
    clearInterval(countdown);
    switch (e.step) {
      case 'preparing': progress.textContent = 'Preparing Apple Speech…'; break;
      case 'listening': countDown(); break;
      case 'reading': progress.textContent = 'Checking the final words…'; break;
      case 'cancelled': case 'problem': case 'heard':
        recording = false;
        progress.textContent = e.step === 'problem' ? e.text : '';
        if (e.step === 'heard') heard = e;
        update();
        break;
      default: return;
    }
    if (progress.textContent || heard) {
      (heard ? find('heard') : progress).scrollIntoView({block: 'nearest'});
      if (typed && heard) find('comparison').scrollIntoView({block: 'nearest'});
    }
  }

  input.oninput = () => { typed = null; update(); };
  find('form').onsubmit = e => { e.preventDefault(); check(); };
  record.onclick = () => {
    if (!ready) return;
    if (recording) return post('cancel');
    recording = true;
    heard = null;
    progress.textContent = 'Preparing Apple Speech…';
    update();
    post('record');
  };
  find('clear').onclick = () => { clear(); input.focus(); };
  find('close').onclick = () => close();
  dialog.oncancel = e => { e.preventDefault(); close(); };
  return {open, close, on, get visible() { return !!session; }};
})();
