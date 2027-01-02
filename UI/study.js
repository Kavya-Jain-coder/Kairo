'use strict';

const StudyPanel = (() => {
  const get = name => document.getElementById('study-' + name);
  const dialog = get('panel'), body = get('body'), tabs = get('tabs'), sources = get('sources');
  let id, docs, rows, mode, question, selected, ai, cv, shared, lang, session, timer, round, reader;
  const note = text => { get('status').textContent = text; };
  const post = (action, fields = {}) => send({t:'studyAction', id, action, ...fields});
  const block = (text, cls='') => el('p', cls, text);
  function button(text, perform, cls='') {
    const b = el('button', cls, text);
    b.type = 'button';
    const revision = id;
    b.onclick = () => { if (b.isConnected && id === revision) perform(); };
    return b;
  }
  function row(...nodes) {
    const r = el('div','sd-row');
    r.append(...nodes);
    return r;
  }
  function select(label, options, current, change) {
    const input = el('select');
    input.setAttribute('aria-label',label);
    for (const [key,text] of options) {
      const option = el('option','',text);
      option.value = String(key);
      input.append(option);
    }
    input.value = String(current);
    input.onchange = () => change(input.value);
    return input;
  }
  function checkbox(label, on, change) {
    const box = el('input'), wrap = el('label','sd-check');
    box.type = 'checkbox';
    box.checked = on;
    box.onchange = () => change(box.checked);
    wrap.append(box, el('span','',label));
    return wrap;
  }
  function primary(label, perform) {
    const b = button(label, () => { b.disabled = true; perform(); }, 'sd-main');
    b.disabled = true;
    clearTimeout(timer);
    timer = setTimeout(() => { if (b.isConnected) b.disabled = false; }, 650);
    return b;
  }
  function clear() {
    clearTimeout(timer);
    [tabs, sources, body].forEach(node => node.replaceChildren());
    note('');
    reader = null;
    body.scrollTop = 0;
  }
  function close() {
    WritingDesk.reset();
    clear();
    dialog.close();
    id = ''; selected = []; docs = []; rows = []; question = ''; ai = null; round = null;
    session = null;
  }
  function exit() { if (id) post('close'); }
  function review(event) {
    close();
    id = event.id;
    session = 'review';
    get('title').textContent = 'Choose study files';
    const chosen = new Set();
    let ocr = false;
    const submit = primary('Read on this Mac', () => {
      if (chosen.size) post('read',{indexes:[...chosen],ocr});
    });
    const list = el('div','sd-stack');
    const count = el('span','sd-caption','0 of 4 selected');
    function update() {
      count.textContent = chosen.size + ' of 4 selected';
      for (const [i, label] of [...list.children].entries()) {
        const input = label.querySelector('input');
        input.disabled = !input.checked && chosen.size >= 4;
        label.querySelector('.sd-order').textContent = chosen.has(i) ? [...chosen].indexOf(i)+1 : '';
      }
      submit.hidden = !chosen.size;
    }
    event.names.forEach((name,i) => {
      const label = checkbox(name,false, checked => {
        if (checked) chosen.add(i); else chosen.delete(i);
        update();
      });
      label.append(el('span','sd-order'));
      list.append(label);
    });
    body.append(block('Pick up to four files in the order you want to cite them. Only selected content will be read.','sd-note'),list,
      checkbox('Use on-device OCR on image-only PDF pages (up to 12 per PDF)',false,v => { ocr=v; }),
      block('PDF, PPTX, TXT or Markdown. Slide images and speaker notes are excluded. Closing clears the study session.','sd-note'));
    tabs.append(count,submit);
    update();
    note('No model requests. File selection expires in two minutes.');
    dialog.showModal();
    get('close').focus();
  }
  function citation(r) {
    const b = button(r.citation, () => inspect(r.source,r.part,r.line),'sd-link');
    b.title = docs[r.source].name;
    return b;
  }
  function quote(r) {
    const card = el('div','sd-quote');
    card.append(citation(r),block(r.text));
    if (r.label) card.append(block(r.label,'sd-flag'));
    return card;
  }
  function inspect(source,part,line=-1) {
    const doc = docs[source], page = doc.pages[part];
    if (!reader) reader = {nodes:[...body.childNodes], top:body.scrollTop, focus:document.activeElement};
    const back = button('← Back', () => {
      body.replaceChildren(...reader.nodes);
      body.scrollTop = reader.top;
      reader.focus?.focus({preventScroll:true});
      reader = null;
    });
    const chooser = select('Source location',doc.pages.map((p,i) => [i,doc.kind + ' ' + p.n]),part,n => inspect(source,Number(n)));
    body.replaceChildren(row(back,chooser),el('h3','',doc.name),block(doc.kind+' '+page.n+' · Extracted text','sd-caption'));
    if (doc.note) body.append(block(doc.note,'sd-note'));
    if (page.label) body.append(block(page.label,'sd-flag'));
    for (const [i,text] of page.lines.entries()) body.append(block(text,i===line?'sd-highlight':'sd-original'));
    body.scrollTop = 0;
    back.focus({preventScroll:true});
    body.querySelector('.sd-highlight')?.scrollIntoView({block:'center'});
  }

  function compare() {
    const selectCV = select('CV source',[[-1,'Compare versions'],...docs.map((d,i) => [i,'CV · '+(i+1)+' · '+d.name])],cv,key => {
      cv = Number(key);
      render('Compare');
    });
    const list = StudyEvidence.compare(rows,docs.length,cv);
    body.append(row(el('h3','','Evidence by topic'),selectCV),
      block(cv < 0 ? 'Matching words group related excerpts. Different wording may describe the same rule. Check flagged values in context.'
        : 'Skill matches use a limited vocabulary. A mention is not proof of experience. Check the exact role and CV wording.','sd-note'));
    if (session.guided) {
      const deadlines = list.findIndex(item => item.topic === 'Deadline');
      if (deadlines >= 0) list.unshift(...list.splice(deadlines,1));
      else body.append(block('No deadline wording found in the extracted text.','sd-flag'));
      body.append(button('Quiz on shared chapters',() => { shared=true; round=null; render('Quiz'); },'sd-main'));
    }
    if (!list.length) body.append(block('No matching fields. Browse the sources or use Ask for a specific term.','sd-flag'));
    for (const item of list) {
      const group = el('section','sd-group');
      group.append(row(el('h4','',item.topic),el('span',item.possible?'sd-flag':'sd-caption',item.status)));
      const grid = el('div','sd-grid');
      for (const [i,cell] of item.cells.entries()) {
        const col = el('div','sd-cell');
        col.append(el('h5','', (i+1)+' · '+docs[i].name));
        if (!cell.length) col.append(block(docs[i].pages.some(p => p.lines.length) ? 'No matching passage' : 'Source unavailable','sd-note'));
        for (const r of cell.slice(0,3)) col.append(quote(r));
        if (cell.length > 3) {
          const more = button('Show '+(cell.length-3)+' more', () => {
            more.replaceWith(...cell.slice(3).map(quote));
          });
          col.append(more);
        }
        grid.append(col);
      }
      group.append(grid);
      body.append(group);
    }
  }
  function ask() {
    const form = el('form','sd-row');
    const input = el('input');
    input.type='text';
    input.placeholder='Ask about deadlines or “doosre PDF ka page 7”';
    input.setAttribute('aria-label','Question about these files');
    input.maxLength=400;
    input.value=question;
    input.spellcheck=false;
    input.autocomplete='off';
    const submit = el('button','sd-main','Find');
    submit.type='submit';
    form.append(input,submit);
    form.onsubmit = e => { e.preventDefault(); query(input.value); };
    body.append(form,block('Local search shows matching passages. Preview an optional model request after finding evidence.','sd-note'));
    if (!question) { input.focus(); return; }
    const result = StudyEvidence.find(question,docs,rows);
    if (result.pages) {
      if (result.pages.length === 1) {
        question = '';
        return inspect(result.pages[0].source,result.pages[0].part);
      }
      if (!result.pages.length) body.append(block('That source or page is unavailable.','sd-flag'));
      for (const target of result.pages) {
        const doc = docs[target.source];
        body.append(button(doc.name+' · '+doc.kind+' '+doc.pages[target.part].n, () => inspect(target.source,target.part)));
      }
      return;
    }
    if (!result.hits.length) {
      body.append(block('No supporting passage found. Try a term from the original document.','sd-flag'));
      return;
    }
    selected = result.hits.slice(0,6);
    const preview = cloud => post('preview',{question,language:lang,rows:selected.map(r => r.coords),cloud});
    const buttons = row(button('Preview Ollama',() => preview(false)));
    if (session.cloud) buttons.append(button('Preview Groq',() => preview(true)));
    body.append(buttons,block('Preview uses the first '+selected.length+' passages. These requests have no Mac tools.','sd-note'));
    if (ai?.error) body.append(block(ai.error,'sd-flag'));
    if (ai?.lines?.length) {
      body.append(el('h3','','Model interpretation'),block('Unverified. Check every claim against the cited passage.','sd-flag'));
      for (const line of ai.lines) {
        const match = selected[line.n-1];
        if (match) body.append(row(citation(match),block(line.text)));
      }
    }
    body.append(el('h3','','Local matches · '+result.hits.length+' of '+result.total));
    for (const r of result.hits) body.append(quote(r));
  }

  function sheet(quiz) {
    const material = StudyEvidence.sheet(rows,docs.length,shared);
    if (docs.length > 1) body.append(checkbox('Shared chapter titles or matching keywords across all files',shared,value => {
      shared=value; round=null; render(mode);
    }));
    if (quiz) return practice(material);
    body.append(el('h3','','Revision sheet'),block('Distinct excerpts, alternating between sources. Up to 60 per file.','sd-note'));
    if (!material.length) body.append(block('No shared material found. Try all sources.'));
    for (const r of material) body.append(quote(r));
  }
  function practice(material) {
    if (!round) round = {list:StudyEvidence.quiz(material), missed:[], i:0};
    const {list,missed,i} = round;
    if (!list.length) { body.append(block('Not enough readable material for a quiz. Try more text.')); return; }
    const hindi = lang === 'Hindi', mixed = lang === 'Hinglish';
    if (i === list.length) {
      body.append(el('h3','',(list.length-missed.length)+' / '+list.length+' correct'));
      if (missed.length) body.append(button(hindi?'गलत सवाल दोहराएँ':mixed?'Galat sawaal phir se':'Retry missed only',() => {
        round={list:missed,missed:[],i:0}; render('Quiz');
      },'sd-main'));
      body.append(button('Restart quiz',() => { round=null; render('Quiz'); }));
      return;
    }
    const item = list[i];
    const input = el('input');
    input.type='text';
    input.autocomplete='off';
    input.spellcheck=false;
    input.setAttribute('aria-label','Quiz answer');
    input.placeholder=hindi?'अपना जवाब लिखें':mixed?'Apna jawab likho':'Type the missing word or number';
    const form = el('form','sd-row'), check = el('button','sd-main',hindi?'जाँचें':mixed?'Check karo':'Check');
    check.type='submit';
    form.append(input,check);
    body.append(block((hindi?'प्रश्न':mixed?'Sawaal':'Question')+' '+(i+1)+' / '+list.length,'sd-caption'),
      el('h3','',item.prompt),form);
    if (!round.checked) {
      form.onsubmit = e => {
        e.preventDefault();
        round.checked = {value:input.value.trim()};
        render('Quiz');
      };
      return;
    }
    const clean = s => s.normalize('NFC').toLowerCase().replace(/[०-९]/gu,c => String(c.codePointAt(0)-2406));
    const right = clean(round.checked.value) === clean(item.answer);
    form.remove();
    const intro = right ? (hindi?'सही':mixed?'Sahi':'Correct') : (hindi?'फिर से देखें':mixed?'Phir se dekho':'Review this answer');
    const explanation = hindi?'इस अंश में खाली जगह पर लिखा है':mixed?'Is line mein khaali jagah par likha hai':'The source fills this blank with';
    body.append(el('h4','',intro+' · '+(round.checked.value || '—')),block(explanation+' “'+item.answer+'”.'),quote(item.row));
    body.append(button(hindi?'आगे':mixed?'Aage':'Next',() => {
      if (!right) missed.push(item);
      round.i++; round.checked=null; render('Quiz');
    },'sd-main'));
  }
  function render(tab) {
    clear();
    mode=tab;
    get('title').textContent='Document study';
    const titles = ['Compare','Ask','Revision','Quiz'];
    for (const label of titles) {
      const b=button(label,()=>render(label));
      b.setAttribute('aria-pressed',String(label===mode));
      tabs.append(b);
    }
    tabs.append(select('Study language',['English','Hindi','Hinglish'].map(l => [l,l]),lang,value => {
      lang=value; ai=null; render(mode);
    }));
    const speak=button('Speak',()=>post('listen'));
    speak.id='study-speak';
    tabs.append(speak);
    tabs.append(button('Draft from files',()=>post('notes')));
    for (const [i,doc] of docs.entries()) {
      const warnings = doc.pages.filter(p => p.label);
      const b = button((i+1)+' · '+doc.name,()=>inspect(i,0),'sd-source');
      b.disabled = !doc.pages.length;
      b.title = doc.name;
      sources.append(b);
      if (!doc.pages.length || !doc.pages.some(p=>p.lines.length)) {
        sources.append(block(!doc.pages.length ? doc.note : 'No readable text','sd-flag'));
      }
      if (warnings.length) {
        const warning = warnings[0];
        sources.append(button(warning.label+(warnings.length>1?' +'+(warnings.length-1):''),()=>inspect(i,doc.pages.indexOf(warning)),'sd-warn'));
      }
    }
    note('Local session · 15 min maximum · Close to clear');
    if (tab === 'Compare') compare();
    else if (tab === 'Ask') ask();
    else sheet(tab==='Quiz');
  }
  function query(value) {
    question=value.trim();
    ai=null;
    render('Ask');
  }
  function speech(event) {
    if (event.id !== id || !session?.docs) return;
    const text=event.text.trim().toLowerCase().replace(/[.!।]$/u,'');
    if (['quiz me','quiz','quiz lo','क्विज़ लो'].includes(text)) return render('Quiz');
    if (['compare','compare karo','तुलना करो'].includes(text)) return render('Compare');
    if (['revision','revision sheet','रिवीजन'].includes(text)) return render('Revision');
    query(event.text);
  }
  function wait(event) {
    clear();
    id=event.id;
    body.append(block(event.text,'sd-note'));
    if (event.sending) body.append(button('Cancel request',()=>post('back')));
    note(event.sending?'Cancelling cannot recall data already sent.':'Close to cancel.');
  }
  function packet(event) {
    clear();
    id=event.id;
    get('title').textContent=event.cloud?'Review cloud request':'Review local request';
    body.append(block(event.url,'sd-highlight'),block(event.cloud?'Groq receives this content. Your saved API key authenticates the request.':'Only this Mac’s Ollama endpoint receives the request.','sd-note'),el('pre','',event.body));
    tabs.append(button('Back',()=>post('back')),primary(event.cloud?'Send once to Groq':'Send once to Ollama',()=>post('send')));
    note('Exact request body · No automatic fallback');
  }
  function writing(event) {
    close();
    id=event.id;
    session='writing';
    WritingDesk.open(event);
  }
  function ready(event) {
    id=event.id; session=event; docs=event.docs;
    rows=StudyEvidence.index(docs);
    cv=-1; lang='English'; shared=false; question=''; ai=null; round=null;
    render(docs.length>1?'Compare':'Revision');
  }
  function answer(event) { id=event.id; ai=event; render('Ask'); }
  function listening(on) {
    if (get('speak')) get('speak').textContent=on?'Listening…':'Speak';
  }
  get('close').onclick=exit;
  dialog.oncancel=e=>{ e.preventDefault(); exit(); };
  return {writing,review,ready,packet,answer,wait,speech,close,exit,listening,note,visible:()=>dialog.open};
})();
