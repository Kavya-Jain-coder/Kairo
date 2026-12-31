'use strict';

// Swift owns the session. This view receives only the check's numeric summary
// and enumerated outcomes. No chat text, command replay or approval controls.
const LiveVoice = (() => {
  const get = name => document.getElementById('live-' + name);
  const sources = { talk: 'Talk', wake: 'Wake', follow: 'Follow-up' };
  const states = {
    ended: 'Turn ended', issue: 'Issue', interrupted: 'Interrupted', running: 'Working…',
    empty: 'No command', cutoff: 'Check ended early', missedWake: 'Missed wake'
  };
  let mic = false, wake = false, session;

  function request(action, more = {}) {
    send({t: 'liveCheck', action, id: session?.id || '', ...more});
  }

  function access(allowed, enabled) {
    mic = allowed;
    wake = enabled;
    get('start').disabled = !mic;
    get('miss').hidden = !(session?.running && mic && wake);
    if (!session) note(mic ? '' : 'Allow microphone access under Mac before starting.');
  }

  function note(message) {
    get('note').textContent = message;
    get('note').hidden = !message;
  }

  function control(label, action, key) {
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = label;
    button.dataset.key = key;
    button.onclick = action;
    return button;
  }

  function choices(row, compact) {
    const group = document.createElement('div');
    group.setAttribute('role', 'group');
    group.setAttribute('aria-label', 'Rate ' + sources[row.source] + ' attempt ' + row.number);
    group.className = 'lc-choices';
    const options = [['worked', 'Worked'], ['missed', 'Missed'], ['accidental', 'False wake']];
    for (const [value, label] of options) {
      if (value === 'accidental' && row.source !== 'wake') continue;
      if (value === 'worked' && row.status === 'empty') continue;
      const selected = value === row.rating;
      const rate = () => request('rate', {number: row.number, rating: selected ? 'unrated' : value});
      const key = (compact ? 'quick-' : 'row-') + row.number + '-' + value;
      const button = control(label, rate, key);
      button.setAttribute('aria-pressed', String(selected));
      button.dataset.choice = value;
      group.append(button);
    }
    return group;
  }

  function time(ms) {
    if (ms === 0) return '<1 ms';
    return ms < 1000 ? ms + ' ms' : (ms / 1000).toFixed(1) + ' s';
  }

  function item(row) {
    const li = document.createElement('li');
    const top = document.createElement('div');
    top.className = 'lc-entry';
    const name = document.createElement('strong');
    name.textContent = '#' + row.number + ' · ' + sources[row.source];
    const outcome = document.createElement('span');
    outcome.textContent = states[row.status] + (Number.isFinite(row.ms) ? ' · ' + time(row.ms) : '');
    top.append(name, outcome);
    li.append(top);
    if (row.status === 'missedWake') {
      const remove = () => request('remove', {number: row.number});
      li.append(control('Undo missed wake', remove, 'remove-' + row.number));
    } else if (row.status !== 'running') {
      li.append(choices(row, false));
    }
    return li;
  }

  function renderBar(data) {
    const last = data.rows.at(-1);
    const button = get('review');
    const lead = data.running ? 'Live' : 'View results';
    button.textContent = lead + ' · ' + data.rows.length + '/20';
    button.setAttribute('aria-label', 'View live voice check, ' + data.rows.length + ' attempts');
    get('bar').classList.toggle('lc-active', data.running);
    const quick = get('quick');
    quick.replaceChildren();
    if (!data.running) return;
    if (!last) quick.textContent = 'Try asking the time';
    else if (last.status === 'running') quick.textContent = 'Waiting for the result…';
    else if (last.status === 'missedWake') quick.textContent = 'Missed wake logged';
    else quick.append(choices(last, true));
  }

  function sourceSummary(rows) {
    const groups = [];
    for (const [key, name] of Object.entries(sources)) {
      const rated = rows.filter(row => row.source === key && ['missed', 'worked'].includes(row.rating));
      if (rated.length) groups.push(name + ' ' + rated.filter(row => row.rating === 'worked').length + '/' + rated.length);
    }
    get('sources').textContent = groups.join('  ·  ');
    get('sources').hidden = !groups.length;
  }

  function renderReport(data) {
    sourceSummary(data.rows);
    const rated = data.worked + data.missed;
    const unrated = data.rows.length - rated - data.accidental;
    get('worked').textContent = data.worked;
    get('missed').textContent = data.missed;
    get('false').textContent = data.accidental;
    get('totals').textContent = (rated ? data.worked + ' of ' + rated + ' rated tasks worked' : 'No tasks rated')
      + ' · ' + unrated + ' unrated';
    get('median').textContent = data.timed ? time(data.median) : '—';
    const count = data.timed === 1 ? '1 turn' : data.timed + ' turns';
    get('timing').textContent = count + ' timed from command acceptance to the end of processing. Includes approval waits. Excludes speech recognition and playback time.';
    get('finish').hidden = !data.running;
    get('miss').disabled = data.rows.at(-1)?.status === 'running';
    get('clear').hidden = data.running;
    get('rows').replaceChildren(...data.rows.slice().reverse().map(item));
    let hint = 'Close Settings and use Talk. Rate each result above the message box.';
    if (data.running && mic && wake) hint += ' Log a missed wake only if calling Kairo got no response.';
    if (!data.running) {
      hint = 'Checked for ' + Math.floor(data.elapsed / 1000) + ' s. Review your ratings below.';
      if (data.missed > 0) hint += ' For misses, compare your wording in Commands → Practice.';
      if (data.accidental > 0) hint += ' If wake-ups were unexpected, turn off Wake on Kairo and use Talk.';
    }
    get('help').textContent = hint;
  }

  function on(data) {
    const hadSession = !!session;
    const focused = document.activeElement?.dataset.key;
    session = data.id ? data : null;
    get('intro').hidden = !!session;
    get('report').hidden = !session;
    get('bar').hidden = !session;
    get('badge').textContent = data.running ? 'Running' : session ? 'Results' : 'Optional';
    access(mic, wake);
    if (!session) {
      get('quick').replaceChildren();
      get('rows').replaceChildren();
      for (const key of ['worked', 'missed', 'false', 'totals', 'median', 'timing', 'help', 'review', 'sources']) get(key).textContent = '';
      get('review').removeAttribute('aria-label');
      if (data.refused) note('Finish the current turn, remove attachments and check microphone access.');
      if (hadSession && get('check').open) get('start').focus({preventScroll: true});
      return;
    }
    note(data.refused ? 'Check wake access or wait for the current turn to finish.' : '');
    renderBar(data);
    renderReport(data);
    if (!hadSession && data.running && !approval) return toggleSettings(false);
    if (focused) {
      const replacement = Array.from(document.querySelectorAll('.lc-choices button, #live-rows button'))
        .find(button => button.dataset.key === focused);
      replacement?.focus({preventScroll: true});
    }
  }

  get('start').onclick = () => request('start');
  get('miss').onclick = () => request('miss');
  get('finish').onclick = () => request('finish');
  get('clear').onclick = () => request('clear');
  get('review').onclick = () => {
    if (approval || !session) return;
    get('check').open = true;
    toggleSettings(true, '#live-check summary');
    get('check').scrollIntoView({block: 'start'});
  };
  return {access, on};
})();
