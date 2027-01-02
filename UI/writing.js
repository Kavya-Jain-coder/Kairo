'use strict';
// The desk lives in the local study dialog. No history, localStorage,
// Markdown renderer, chat submission, links or command dispatch.
const WritingDesk = (() => {
  const engine = MeetingNotes;
  const node = key=>document.getElementById('study-'+key);
  const content=node('body'), panel=node('panel'), tabs=node('tabs'), status=node('status');
  const label=(text,cls='sd-note')=>el('p',cls,text);
  const stack=(...children)=>{const r=el('div','sd-row');r.append(...children);return r;};
  const info=text=>{ status.textContent=text; };
  const idle='On this Mac · Clears on close or session expiry · Nothing sent';
  let session, timer;
  function reset() {
    clearTimeout(timer);
    if (!session) return;
    session=null;
    panel.classList.remove('nw-open','nw-big');
    node('close').setAttribute('aria-label','Close and clear study');
    panel.querySelector('.sd-heading p').textContent='STUDY · KAIRO';
    node('sources').replaceChildren();
    tabs.replaceChildren();
    content.replaceChildren();
    info('');
  }
  function post(action,fields={}) {
    if (session) send({t:'studyAction',id:session.id,action,...fields});
  }
  function button(name,fn,cls='') {
    const b=el('button',cls,name), owner=session;
    b.type='button';
    b.onclick=()=>{ if (b.isConnected && owner===session) fn(); };
    return b;
  }
  function input(name,value='',multi=false) {
    const field=el(multi?'textarea':'input','nw-input');
    if (!multi) field.type='text';
    field.value=value; field.spellcheck=false; field.autocomplete='off';
    field.setAttribute('aria-label',name);
    field.maxLength=multi?24000:180;
    return field;
  }
  function select(name,choices,value,change) {
    const field=el('select');
    field.setAttribute('aria-label',name);
    for (const option of choices) field.append(el('option','',option));
    field.value=value;
    field.onchange=()=>change(field.value);
    return field;
  }
  function importDocs(docs) {
    const lines=[];
    for (const doc of docs) for (const page of doc.pages) {
      if (!page.lines.length) continue;
      const ref=doc.name+' · '+doc.kind+' '+page.n+(page.label?' · '+page.label:'');
      for (const text of page.lines) lines.push({ref,text});
    }
    return lines;
  }
  function open(event) {
    reset();
    const lines=importDocs(event.docs||[]);
    const source=lines.map(x=>x.text).join('\n');
    session={id:event.id,lines,source,original:source,stage:'Notes',facts:[],history:[],lang:'English',format:'Team update',draft:'',recipient:'',mic:'',audio:false,attempted:false};
    panel.classList.add('nw-open');
    panel.querySelector('.sd-heading p').textContent='KAIRO  /  PRIVATE DRAFT';
    node('title').textContent='Meeting notes';
    node('close').setAttribute('aria-label','Close and clear draft');
    node('sources').replaceChildren();
    if (!panel.open) panel.showModal();
    render('Notes');
    if (event.docs?.length) info('Review OCR, shortened pages and gaps before drafting. Edits replace page references with line numbers.');
    content.querySelector('textarea').focus();
  }
  function remember() {
    const {draft,lang,format}=session;
    session.history.push({draft,lang,format});
    if (session.history.length>20) session.history.shift();
  }
  function revise(draft,format=session.format,lang=session.lang) {
    if (!draft.trim() || draft.length>24000) {info('Use between 1 and 24,000 characters.');return false;}
    if (session.draft && (draft!==session.draft || format!==session.format || lang!==session.lang)) remember();
    Object.assign(session,{draft,format,lang});
    render('Draft');
    return true;
  }
  function undo() {
    const old=session.history.pop();
    if (!old) return info('No earlier revision.');
    Object.assign(session,old);
    render('Draft'); info('Last edit undone.');
  }
  function generate(format=session.format,lang=session.lang) {
    const draft=engine.compose(session.facts,format,lang);
    if (revise(draft,format,lang)) info('Generated from included lines. Review names, dates and wording.');
  }
  function edit(words) {
    const result=engine.edit(session.draft,words);
    if (result.undo) return undo();
    if (result.lang) {
      const original=engine.compose(session.facts,session.format,session.lang);
      if (original===session.draft) return generate(session.format,result.lang);
      return revise(engine.relanguage(session.draft,session.lang,result.lang),session.format,result.lang);
    }
    if (result.body) return revise(result.body);
    info('No change. Try “Replace Maya with Riya” or edit the draft directly.');
  }
  function cancel() {
    const s=session;
    s.mic=''; s.audio=false;
    post('cancelNote');
    render(s.draft?'Draft':'Notes');
    info(s.attempted?'Check the app before retrying. Nothing was sent.':'Stopped. No insertion is pending.');
  }
  function listen(mode) {
    if (session.mic) { post('listen'); return; }
    session.mic=mode;
    post('listen');
    info('Waiting for microphone access…');
  }
  function render(stage) {
    const s=session;
    if (s.audio) { s.audio=false; post('cancelNote'); }
    clearTimeout(timer);
    s.stage=stage;
    content.replaceChildren(); tabs.replaceChildren(); node('sources').replaceChildren();
    content.scrollTop=0;
    info(idle);
    if (['Pending','Review'].includes(stage)) return;
    for (const [i,title] of ['Notes','Review facts','Draft'].entries()) {
      const tab=button((i+1)+'  '+title,()=>render(title));
      tab.disabled=(i===1&&!s.facts.length)||(i===2&&!s.draft);
      tab.setAttribute('aria-pressed',String(stage===title));
      tabs.append(tab);
    }
    const zoom=button('Aa',()=>{panel.classList.toggle('nw-big'); zoom.setAttribute('aria-pressed',String(panel.classList.contains('nw-big')));});
    zoom.setAttribute('aria-label','Large captions and text');
    zoom.setAttribute('aria-pressed',String(panel.classList.contains('nw-big')));
    tabs.append(zoom);
    if (stage==='Notes') notes();
    if (stage==='Review facts') facts();
    if (stage==='Draft') editor();
    if (stage==='Changes') changes();
    if (stage==='Destination') destination();
    if (s.mic) banner();
  }
  function notes() {
    const s=session;
    const area=input('Source notes',s.source,true);
    area.placeholder='Decision: Keep the pilot small.\nMaya will share the brief by Friday.\nAction: Test the new build | Owner: Riya\nWho will check accessibility?';
    const count=label('','sd-caption');
    const update=()=>{count.textContent=s.source.length.toLocaleString()+' characters';};
    area.oninput=()=>{
      s.source=area.value;
      s.facts=[];s.history=[];s.draft='';
      for (const tab of [...tabs.children].slice(1,3)) tab.disabled=true;
      update();
    };
    update();
    const extract=()=>{
      if (!s.source.trim() || s.source.length>24000) return info('Enter 1–24,000 characters. Trim long transcripts first.');
      const lines=s.source===s.original && s.lines.length?s.lines:s.source.split('\n').map(text=>({text,ref:'Notes'}));
      if (lines.length>300 || lines.some(x=>x.text.length>1500)) return info('Use up to 300 lines, each at most 1,500 characters.');
      const result=engine.extract(lines.map((x,i)=>({...x,line:i+1})));
      if (!result.length) return info('Add at least one line of content.');
      if (!s.facts.length) s.facts=result;
      render('Review facts');
    };
    const pick=button('Use selected text',()=>{
      render('Pending');
      content.append(el('h3','','Read the selection once?'),label('Only highlighted text in the last active TextEdit or Apple Notes text area will be appended here. Requires Accessibility.'),
        stack(button('Cancel',cancel),button('Read selection',()=>wait('selection','Checking selection…'),'sd-main')));
    });
    content.append(el('h3','','What happened?'),label('Paste a transcript, type one point per line or dictate a single take. You can also open Study files and choose Draft from files.'),
      area,stack(button('Dictate notes',()=>listen('append')),pick,count),
      label('Editing the source starts a new draft and clears its revisions. Explicit labels such as “Owner: Riya” and “Due: Friday” work best.'),
      stack(button('Review facts',extract,'sd-main'),button('Use exact wording',()=>{
        if (!s.source.trim() || s.source.length>24000) return info('Enter 1–24,000 characters.');
        extract();
        if (s.stage==='Review facts') revise(s.source,'Verbatim');
      })));
  }
  function facts() {
    const s=session;
    const summary=el('div','nw-overview'), missing=el('div','nw-missing');
    const refresh=()=>{
      const included=s.facts.filter(f=>f.include);
      const gaps=engine.gaps(included);
      summary.replaceChildren();
      for (const [i,title] of engine.kinds.entries()) {
        const count=included.filter(f=>f.kind===i).length;
        summary.append(stack(el('strong','',String(count)),label(title+(count===1?'':'s'))));
      }
      missing.replaceChildren();
      missing.hidden=!gaps.length;
      if (gaps.length) missing.append(el('h4','','Needs confirmation'),...gaps.map(g=>label(g.item.body+' · Missing '+g.missing,'sd-flag')));
    };
    const bar=stack(select('Draft style',engine.formats,s.format,v=>{s.nextStyle=v;}),
      select('Language',engine.languages,s.lang,v=>{s.nextLang=v;}),
      button('Create draft',()=>generate(s.nextStyle,s.nextLang),'sd-main'));
    s.nextStyle=s.format;s.nextLang=s.lang;
    content.append(summary,missing,bar,label('Check each suggestion against its source. Exclude irrelevant lines. Rebuilding uses your reviewed facts and keeps the last draft in revisions.'));
    refresh();
    for (const f of s.facts) {
      const card=el('section','nw-card'), include=el('input');
      include.type='checkbox';include.checked=f.include; include.setAttribute('aria-label','Include line '+f.source.line);
      include.onchange=()=>{ f.include=include.checked;refresh(); };
      const loc=f.source.ref+' · '+f.source.line;
      const kind=select('Type for line '+f.source.line,engine.kinds,engine.kinds[f.kind],v=>{
        f.kind=engine.kinds.indexOf(v); draw();refresh();
      });
      const controls=el('div','nw-controls');
      function draw() {
        controls.replaceChildren();
        if (f.kind!==1) return;
        for (const key of ['owner','due']) {
          const field=input(key+' for line '+f.source.line,f[key]);
          field.placeholder=key==='owner'?'Owner unknown':'No date stated';
          field.oninput=()=>{ f[key]=field.value.trim();refresh(); };
          const tag=el('label','nw-meta',key==='owner'?'Owner':'Due date');
          tag.append(field);
          controls.append(tag);
        }
      }
      draw();
      const source=el('details','nw-source');
      source.append(el('summary','',loc),label(f.source.text));
      const body=input('Fact for line '+f.source.line,f.body);
      body.maxLength=1500;
      body.oninput=()=>{f.body=body.value;refresh();};
      card.append(stack(include,kind,source),body,controls);
      content.append(card);
    }
    content.append(button('Create draft from selected lines',()=>generate(s.nextStyle,s.nextLang),'sd-main'));
  }
  function editor() {
    const s=session;
    let style=s.format, language=s.lang;
    const bar=stack(select('Draft style',engine.formats,style,v=>{style=v;}),
      select('Language',engine.languages,language,v=>{language=v;}),
      button('Rebuild from facts',()=>generate(style,language)));
    const area=input('Draft text',s.draft,true);
    area.oninput=()=>{s.draft=area.value; if(s.audio) {s.audio=false;post('cancelNote');node('sources').replaceChildren();}};
    area.onfocus=()=>{s.before=s.draft;};
    area.onblur=()=>{
      if (s.before!==s.draft) {
        const current=s.draft; s.draft=s.before; remember();s.draft=current;
      }
    };
    const field=input('Edit instruction');
    field.placeholder='Replace Maya with Riya';
    field.onkeydown=e=>{if (e.key==='Enter'&&!e.isComposing) {e.preventDefault();edit(field.value);}};
    content.append(bar,label('Rebuilding uses the reviewed facts. Local language templates keep unmatched text in its original language.'),
      area,stack(button('Speak edit',()=>listen('edit')),button('Read aloud',()=>{
        if (!s.draft.trim()||new TextEncoder().encode(s.draft).length>12000) return info('Read up to 12,000 bytes at a time.');
        s.audio=true;post('readDraft',{body:s.draft});banner();
      }),button('Undo',undo),button('Compare edits',()=>render('Changes'))),
      stack(field,button('Apply edit',()=>edit(field.value))),
      label('Try “Change the second paragraph to Testing starts Friday”, “Switch to Hindi” or “Undo”. Say “Mat bhejo” to cancel a review.'),
      stack(button('Copy draft',()=>{ if (s.draft.trim()) {send({t:'copy',text:s.draft});info('Copy requested. Check the clipboard before pasting.');}}),
        button('Review insertion',()=>render('Destination'),'sd-main')));
    if (s.attempted) content.append(label('One insertion was attempted. Check the destination before starting another session.','sd-flag'));
  }
  function changes() {
    const s=session, old=s.history.at(-1);
    content.append(stack(button('← Back to draft',()=>render('Draft')),button('Undo last edit',undo)));
    if (!old) {content.append(label('No changes to compare.'));return;}
    const delta=engine.changes(old.draft,s.draft);
    if (delta.length) content.append(label('Check changed numbers or identifiers · '+delta.slice(0,20).join(', '),'sd-flag'));
    const cols=el('div','nw-columns');
    for (const [name,entry] of [['Previous',old],['Current',s]]) {
      const col=el('section','nw-card');
      col.append(el('h4','',name+' · '+entry.lang),el('p','nw-original',entry.draft));cols.append(col);
    }
    content.append(cols);
  }
  function destination() {
    const s=session;
    const name=input('Exact chat name',s.recipient);
    name.placeholder='Chat name · blank for TextEdit'; name.maxLength=160;
    name.oninput=()=>{s.recipient=name.value;};
    const check=button('Check destination',()=>{
      if (s.attempted) return info('Already attempted. Check the destination app.');
      if (!s.draft.trim()) return info('Draft is empty.');
      wait('reviewNote','Checking the field and contact…',{body:s.draft,recipient:s.recipient});
    },'sd-main');
    check.disabled=s.attempted;
    content.append(el('h3','','Insert an unsent draft'),label('Focus an empty TextEdit document or a blank message box in Messages or WhatsApp, then return here. Checking a chat reads its accessible window to verify the header and contact.'),
      name,stack(button('Cancel',cancel),check),el('p','nw-original',s.draft));
  }
  function wait(action,message,fields={}) {
    render('Pending'); content.append(label(message),button('Cancel',cancel));post(action,fields);
  }
  function review(event) {
    const s=session;
    if (s.stage!=='Pending'||event.body!==s.draft||s.mic) return cancel();
    render('Review');
    const approve=button('Insert once',()=>{
      if (s.attempted||s.stage!=='Review') return;
      s.attempted=true;wait('insertNote','Inserting once…',{ticket:event.ticket});
    },'sd-main');
    approve.disabled=true;
    timer=setTimeout(()=>{ if (approve.isConnected) approve.disabled=false; },800);
    content.append(el('h3','','Check the destination'),el('p','nw-original',event.destination),
      label('Verify the exact person or group. Cancel if uncertain. No Send or Return key will be pressed.','sd-flag'),
      el('p','nw-original',s.draft),stack(button('Cancel',cancel),button('Speak instead',()=>{cancel();listen('edit');}),approve));
    info('One use · Expires in 30 seconds');
  }
  function banner() {
    const line=node('sources');
    line.replaceChildren(button('Stop',cancel),label(session.mic?'Waiting for microphone…':'Preparing playback…','nw-caption'));
  }
  function state(value) {
    const s=session;
    if (!s) return;
    if (value==='listening') {
      banner();
      info('Speak once. Use Stop to discard this take.');
      node('sources').lastChild.textContent='● Listening · '+(s.mic==='append'?'Dictating notes':'Editing the draft');
    } else if (value==='idle' && s.audio) {
      s.audio=false;node('sources').replaceChildren();
    }
  }
  function append(text) {
    const s=session;
    if (s.source.length+text.length+1>24000) {
      render('Notes'); return info('Selection is too long. Keep the notes under 24,000 characters.');
    }
    s.source=[s.source,text].filter(Boolean).join('\n');
    s.facts=[];s.history=[];s.draft='';
    render('Notes');
  }
  function receive(e) {
    const s=session;
    if (!s||e.id!==s.id) return;
    if (e.interrupted) {
      s.audio=false;
      if (!s.mic) s.mic=s.draft?'edit':'append';
      if (!['Notes','Draft'].includes(s.stage)) render(s.draft?'Draft':'Notes');
      banner();return;
    }
    if (e.caption) {
      if (s.audio && node('sources').lastChild) node('sources').lastChild.textContent=e.caption;
      return;
    }
    if (Object.hasOwn(e,'words')) {
      const mode=s.mic; s.mic='';s.audio=false;node('sources').replaceChildren();
      const words=e.words.trim();
      if (!words) return info('No final speech. Try again.');
      if (/^(?:stop|cancel|no|do not send|don['’]?t send|(?:message )?mat bhejo|bhejna mat|मत भेजो|रुको)[.!।]?$/iu.test(words)) return cancel();
      info(idle);
      if (mode==='append') append(words);
      else if (mode==='edit') edit(words);
      return;
    }
    if (e.ticket) return review(e);
    if (e.selection && s.stage==='Pending') return append(e.selection);
    if (e.done || e.error) {
      s.audio=false;s.mic='';
      render(s.draft?'Draft':'Notes');info(e.done||e.error);
    }
  }
  return {open,reset,state,receive};
})();
