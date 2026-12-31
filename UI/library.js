'use strict';
// Locally bundled examples. Tests compare every phrase against Kairo's routing suites.
// Selecting a row can only fill the text field. No bridge or network calls here.
const CommandLibrary = (() => {
  const sections = [
    ['Time and date', [
      {"en": "What time is it?", "hi": "समय बताओ", "mix": "Time kya hai?"},
      {"en": "What day is it?", "hi": "आज कौन सा दिन है", "mix": "Aaj kya din hai"},
      {"en": "What's the date today?", "hi": "आज की तारीख क्या है", "mix": "Aaj ki date kya hai"},
    ]],
    ['Apps', [
      {"en": "Open Notes", "hi": "नोट्स खोलो", "mix": "Notes kholo"},
      {"en": "Open the calculator", "hi": "कैलकुलेटर खोलिए", "mix": "Calculator khol do"},
      {"en": "Launch Safari", "hi": "सफारी खोल दो", "mix": "Safari khol do"},
      {"en": "Launch Calendar", "hi": "कैलेंडर खोलो", "mix": "Calendar kholo"},
      {"en": "Open Finder for me", "hi": "फाइंडर खोलो", "mix": "Finder khol do"},
      {"en": "Open Maps", "hi": "मैप्स खोलो", "mix": "Maps khol do"},
      {"en": "Can you open Photos?", "hi": "फ़ोटोज़ खोलो", "mix": "Photos kholo"},
      {"en": "Open Music", "hi": "म्यूज़िक खोलो", "mix": "Music khol do"},
    ]],
    ['Find files', [
      {"en": "Show me the latest 3 PDFs in Downloads", "hi": "डाउनलोड्स में सबसे नई तीन पीडीएफ दिखाओ", "mix": "Downloads mein latest 3 PDFs dikhao"},
      {"en": "Find PDFs modified today in Documents", "hi": "डॉक्यूमेंट्स में आज की पीडीएफ खोजो", "mix": "Documents mein aaj ki PDFs dhundo"},
      {"en": "Find lab notes in my Downloads", "hi": "डाउनलोड्स में प्रयोग खोजो", "mix": "Mere Downloads mein lab notes dhundo"},
      {"en": "Look through my Desktop for seminar", "hi": "डेस्कटॉप पर संगोष्ठी ढूँढो", "mix": "Desktop pe seminar search kar do"},
    ]],
    ['Sound and music', [
      {"en": "Volume up", "hi": "आवाज़ बढ़ाओ", "mix": "Volume badhao"},
      {"en": "Volume down", "hi": "आवाज़ कम करो", "mix": "Volume kam karo"},
      {"en": "Mute the sound", "hi": "आवाज़ बंद करो", "mix": "Mute kar do"},
      {"en": "Unmute", "hi": "आवाज़ चालू करो", "mix": "Unmute karo"},
      {"en": "Play music", "hi": "गाना चलाओ", "mix": "Music chalao"},
      {"en": "Pause music", "hi": "गाना रोको", "mix": "Music pause karo"},
      {"en": "Next song", "hi": "अगला गाना बजाओ", "mix": "Next song"},
      {"en": "Previous song", "hi": "पिछला गाना चलाओ", "mix": "Pichla song chalao"},
    ]],
    ['Navigation', [
      {"en": "Scroll down", "hi": "नीचे जाओ", "mix": "Neeche scroll karo"},
      {"en": "Scroll up", "hi": "ऊपर जाओ", "mix": "Upar scroll karo"},
      {"en": "Go to the top", "hi": "सबसे ऊपर जाओ", "mix": "Sabse upar scroll karo"},
      {"en": "Scroll to the bottom", "hi": "सबसे नीचे जाओ", "mix": "Sabse neeche scroll karo"},
      {"en": "Open a new tab", "hi": "नया टैब खोलो", "mix": "Naya tab kholo"},
      {"en": "Go to the next tab", "hi": "अगला टैब", "mix": "Agla tab"},
      {"en": "Previous tab", "hi": "पिछला टैब", "mix": "Pichla tab"},
      {"en": "Zoom in", "hi": "ज़ूम इन करो", "mix": "Zoom in karo"},
      {"en": "Zoom out", "hi": "ज़ूम आउट करो", "mix": "Zoom out karo"},
    ]],
  ];

  const dialog = document.getElementById('library');
  const results = document.getElementById('matches');
  const search = document.getElementById('library-search');
  const languages = dialog.querySelectorAll('[data-lang]');
  const message = document.getElementById('input');
  const note = document.getElementById('library-tip');
  let selected = 'en', fill;

  const normalize = s => s.normalize('NFC').toLowerCase().trim();
  const matches = (row, group, query) => normalize([group, ...Object.values(row)].join(' ')).includes(query);
  function close() {
    if (!dialog.open) return;
    dialog.close();
    search.value = '';
    results.replaceChildren();
    fill = null;
  }

  function render() {
    const query = normalize(search.value);
    let count = 0;
    results.replaceChildren();
    for (const button of languages) button.setAttribute('aria-pressed', String(button.dataset.lang === selected));
    for (const [name, rows] of sections) {
      const found = rows.filter(row => matches(row, name, query));
      if (!found.length) continue;
      count += found.length;
      const title = document.createElement('h3');
      title.textContent = name;
      results.append(title);
      for (const row of found) {
        const button = document.createElement('button');
        button.type = 'button';
        button.textContent = row[selected];
        button.lang = selected === 'hi' ? 'hi' : 'en';
        button.disabled = !!message.value;
        button.onclick = () => {
          if (dialog.open && !message.value) fill(row[selected]);
        };
        results.append(button);
      }
    }
    if (!count) {
      const empty = document.createElement('p');
      empty.textContent = 'No matches. Try “time”, “Notes” or “समय”.';
      results.append(empty);
    }
    results.scrollTop = 0;
    document.getElementById('match-count').textContent = count === 1 ? '1 match' : count + ' matches';
    note.textContent = message.value
      ? 'Browse only. Finish or clear your draft to insert a command.'
      : 'Choose a draft. Edit it, then press Return to send.';
  }

  for (const button of languages) button.onclick = () => {
    selected = button.dataset.lang;
    render();
  };
  search.oninput = render;
  dialog.oncancel = e => { e.preventDefault(); close(); };
  document.getElementById('library-close').onclick = close;
  return {
    examples() {
      return [sections[0][1][0], sections[1][1][0]].map(row => row[selected]);
    },
    suggestions(language) {
      return [sections[0][1][0], sections[1][1][0], sections[0][1][2]].map(row => row[language]);
    },
    language(value) { selected = value; },
    open(onPick) {
      if (dialog.open) return;
      fill = onPick;
      render();
      dialog.showModal();
      search.focus();
    },
    close,
    get visible() { return dialog.open; }
  };
})();
