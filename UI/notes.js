'use strict';
// Local extraction is deliberately conservative. Only source lines are
// evidence. A quoted instruction has no access to tools or approvals.
const MeetingNotes = (() => {
  const formats = ['Team update','Minutes','Formal email','Short chat','Support reply','Verbatim'];
  const languages = ['English','Hindi','Hinglish'];
  const labels = {
    English:['Decisions','Next steps','Open questions','Notes','Hello team,','Thank you for your time. Here is the meeting summary.','Please confirm any outstanding details.','Thanks for reaching out.','Please let us know if you have any questions.','Owner','Due','Unconfirmed'],
    Hindi:['फैसले','अगले कदम','खुले सवाल','नोट्स','नमस्कार टीम,','आपके समय के लिए धन्यवाद। बैठक का सारांश नीचे है।','कृपया बाकी जानकारी की पुष्टि करें।','नमस्कार, संपर्क करने के लिए धन्यवाद।','यदि आपका कोई सवाल है, तो कृपया हमें बताएं।','ज़िम्मेदारी','समय सीमा','पुष्टि बाकी है'],
    Hinglish:['Faisle','Agla kaam','Khule sawaal','Notes','Hello team,','Aapke time ke liye shukriya. Meeting ka summary yeh hai.','Baaki details please confirm karein.','Namaste, contact karne ke liye shukriya.','Koi sawaal ho toh please batayein.','Owner','Due','Confirm karna hai']
  };
  const kinds = ['Decision','Action','Question','Note'];
  const markers = [
    /^(?:decisions?|agreed|approved|we decided(?: to)?|we agreed(?: to)?|decided|faisla|tay hua|फैसला|निर्णय|तय हुआ)(?=$|[\s:–-])[\s:–-]*/iu,
    /^(?:action(?: items?)?|tasks?|to[- ]?do|next steps?|follow[- ]?up|kaam|अगला कदम|काम|कार्य)(?=$|[\s:–-])[\s:–-]*/iu,
    /^(?:open questions?|questions?|pending questions?|sawaal|sawal|खुले सवाल|सवाल|प्रश्न)(?=$|[\s:–-])[\s:–-]*/iu
  ];
  const ownerField = /^(?:owner|assigned to|responsible|ज़िम्मेदार|जिम्मेदार)\s*[:=]\s*(.+)$/iu;
  const dueField = /^(?:by|due(?: date)?|deadline|तारीख|समय सीमा)\s*[:=]\s*(.+)$/iu;
  const missing = /^(?:tbd|tbc|unknown|none|n\/a|not set|unassigned|pending|not decided|बाकी|—|-|\?)$/iu;
  const person = /^([\p{L}\p{M}.'’-]+(?: [\p{L}\p{M}.'’-]+){0,2})\s+(?:will|shall|karega|karegi|करेंगे|करेगी|करेगा)\s+(.+)$/iu;
  const date = /\s+(?:by|before|due|तक)\s+((?:today|tomorrow|(?:next )?(?:mon|tues?|wed|thu(?:rs)?|fri|sat|sun)(?:day)?|[0-9०-९]{1,4}(?:[./-][0-9०-९]{1,4}){1,2}|(?:[0-9०-९]{1,2} )?(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b(?: [0-9]{1,2})?(?:,? [0-9]{4})?)(?: at \d{1,2}(?::\d\d)?(?: ?[ap]m)?)?)[.!।]?$/iu;
  const uncertain = /\b(?:might|could|may need|tentative|proposed|possibly|perhaps|maybe|if|won't|not|never|should|don't|no longer|shayad|nahi|mat)\b|शायद|नहीं|मत भेज/iu;
  const cleanField = v => missing.test(v.trim()) ? '' : v.trim();
  function fact(source, group) {
    let text = source.text.replace(/^(?:[-*•] |\d+[.)] )/u,'').trim();
    const marker = markers.findIndex(rx => rx.test(text));
    if (marker >= 0) text=text.replace(markers[marker],'');
    if (marker >= 0 && !text) return marker;
    const fields = text.split(/\s*[|;]\s*/u);
    const details = {owner:[],due:[]}, keep = [];
    for (const field of fields) {
      const owner = field.match(ownerField), due = field.match(dueField);
      if (owner) details.owner.push(cleanField(owner[1]));
      else if (due) details.due.push(cleanField(due[1]));
      else keep.push(field);
    }
    const task = keep.join(' · ');
    const assignment = task.match(person);
    const spoken = task.match(/^([\p{L}\p{M}'’-]+):\s+I(?: will|'ll) (.+)$/iu);
    const hindi = task.match(/^([\p{Script=Devanagari}\p{M}]+) (.+(?:करेगा|करेगी|करेंगे|भेजेगा|भेजेगी|भेजेंगे))[।.]?$/u);
    const commitment=spoken||assignment||hindi;
    let kind = marker >= 0 ? marker : group;
    if (kind === null) kind = commitment || details.owner.length || details.due.length ? 1 : 3;
    const quoted = /^["“'‘>]|^[^:]{1,36}:\s*["“]/u.test(text);
    if (/[?？]$/u.test(task) || /^(?:who|when|what|where|kya|कौन|क्या|कब)\s/iu.test(task)) kind = 2;
    if (quoted || (kind !== 2 && uncertain.test(task))) kind = 3;
    let owner = '', due = '', body = text;
    if (kind === 1 && task) {
      const implied = commitment?.[1] || '';
      const generic=/^(?:i|we|they|you|he|she|someone|team|it|this|that|the|an?|koi|हम|मैं|वे|वह|कोई|टीम|यह)(?: |$)/iu;
      const named = !generic.test(implied) && (hindi||spoken||/^\p{Lu}/u.test(implied)) ? implied : '';
      const time = task.match(date) || task.match(/\s+([^ ]+(?: [0-9]{4})?)\s+तक[।.]?$/u);
      const conflicts = details.owner.length > 1 || details.due.length > 1 ||
        (named && details.owner.length && details.owner[0] !== named) ||
        (time && details.due.length && details.due[0] !== time[1]);
      if (conflicts) kind=3;
      else {
        owner = details.owner[0] || named;
        due = details.due[0] || time?.[1] || '';
        body = named ? commitment[2] : task;
        if (time && /\sby\s/iu.test(time[0]) && body.endsWith(time[0])) body=body.slice(0,-time[0].length).trim() || task;
      }
    }
    return {source,kind,body:body || source.text,owner,due,include:true};
  }
  function extract(lines) {
    const result = [];
    let group = null, last;
    for (const source of lines) {
      if (source.ref !== last || !source.text.trim()) group=null;
      last=source.ref;
      if (!source.text.trim()) continue;
      const item = fact(source,group);
      if (typeof item === 'number') group = item;
      else result.push(item);
    }
    return result;
  }
  function gaps(items) {
    return items.filter(f => f.include && f.kind === 1 && (!f.owner || !f.due)).map(f =>
      ({item:f,missing:[!f.owner && 'owner',!f.due && 'date'].filter(Boolean).join(' and ')}));
  }
  function detail(f,l) {
    const parts=[f.body];
    if (f.kind === 1) {
      if (f.owner) parts.push(l[9]+' · '+f.owner);
      if (f.due && !f.body.includes(f.due)) parts.push(l[10]+' · '+f.due);
    }
    return parts.join('  /  ');
  }
  function polite(line,lang) {
    if (lang==='English') return line;
    const hindi = lang === 'Hindi';
    // Translate complete, bounded support statements. Anything outside the
    // grammar stays quoted in the original language, including identifiers.
    const order = line.match(/^order\s+([#A-Z0-9_-]+)\s+(?:is|was)\s+(confirmed|cancelled|shipped|delayed|pending)[.!]?$/iu);
    if (order) {
      const words = {confirmed:['की पुष्टि हो गई है','confirm ho gaya hai'],cancelled:['रद्द हो गया है','cancel ho gaya hai'],shipped:['भेज दिया गया है','bhej diya gaya hai'],delayed:['में देरी हुई है','mein deri hui hai'],pending:['लंबित है','pending hai']};
      return (hindi?'ऑर्डर ':'Order ')+order[1]+' '+words[order[2].toLowerCase()][hindi?0:1]+(hindi?'।':'.');
    }
    const refund = line.match(/^(?:your )?refund(?: of)? ((?:₹|INR ?|\$|€|£)[0-9.,]+)(?: for order ([#A-Z0-9_-]+))? (?:is|was) (pending|processed|approved)[.!]?$/iu);
    if (!refund) return line;
    const states = {pending:['लंबित है','pending hai'],processed:['प्रोसेस हो गया है','process ho gaya hai'],approved:['स्वीकृत हो गया है','approve ho gaya hai']};
    const prefix = refund[2] ? (hindi?'ऑर्डर ':'Order ')+refund[2]+(hindi?' के लिए ':' ke liye ') : '';
    return prefix+refund[1]+(hindi?' का रिफ़ंड ':' ka refund ')+states[refund[3].toLowerCase()][hindi?0:1]+(hindi?'।':'.');
  }
  function compose(facts,format,lang) {
    const chosen=facts.filter(f=>f.include), l=labels[lang];
    if (!chosen.length) return '';
    if (format==='Verbatim') return chosen.map(f=>f.source.text).join('\n');
    if (format==='Support reply') return [l[7],...chosen.map(f=>polite(detail(f,l),lang)),l[8]].join('\n\n');
    const out=[];
    if (format==='Formal email') out.push(l[4],l[5]);
    for (let kind=0;kind<4;kind++) {
      const list=chosen.filter(f=>f.kind===kind);
      if (!list.length) continue;
      const lines=list.map(f=>detail(f,l));
      if (format==='Short chat') out.push(l[kind]+' · '+lines.join(' / '));
      else if (format==='Team update') out.push(l[kind]+' — '+lines.join(' • '));
      else out.push(l[kind]+'\n'+lines.map(v=>'• '+v).join('\n'));
    }
    if (format==='Minutes' && gaps(chosen).length) out.push(l[11]+'\n'+gaps(chosen).map(g=>'• '+g.item.body+' — '+[!g.item.owner && l[9],!g.item.due && l[10]].filter(Boolean).join(' / ')).join('\n'));
    if (format==='Formal email') out.push(l[6]);
    return out.join('\n\n');
  }
  const literals = text=>text.match(/(?:[A-Za-z#]+[-_])?[₹$€£#]?[0-9०-९]+(?:[.,:/-][0-9०-९]+)*/gu)||[];
  function changes(before,after) {
    const counts=new Map();
    for (const item of literals(before)) counts.set(item,(counts.get(item)||0)+1);
    for (const item of literals(after)) counts.set(item,(counts.get(item)||0)-1);
    return [...counts.keys()].filter(item=>counts.get(item)!==0);
  }
  function relanguage(text,from,to) {
    return text.split('\n').map(line=>{
      let out=line;
      labels[from].forEach((label,i)=>{
        if (line===label) out=labels[to][i];
        if (line.startsWith(label+' — ')||line.startsWith(label+' · ')) out=labels[to][i]+line.slice(label.length);
        if (i===9 || i===10) out=out.replaceAll('  /  '+label+' · ','  /  '+labels[to][i]+' · ');
      });
      return out;
    }).join('\n');
  }
  function edit(text,command) {
    const cmd=command.trim().replace(/[.!।]$/u,'');
    if (/^(?:undo(?: last (?:change|edit))?|undo karo|वापस करो)$/iu.test(cmd)) return {undo:true};
    const switchTo=cmd.toLowerCase().replace(/^switch to /u,'').replace(/ mein(?: karo)?$/u,'');
    const lang=languages.find(item=>item.toLowerCase()===switchTo);
    if (lang) return {lang};
    const paragraph=cmd.match(/^(?:change|replace|rewrite)\s+(?:the )?(?:(first|second|third|fourth|fifth|\d+) paragraph|paragraph (\d+)) (?:to|with|saying) (.+)$/iu) || cmd.match(/^paragraph (\d+) ko (.+) karo$/iu);
    if (paragraph) {
      const number=paragraph[1]||paragraph[2];
      const n=Number(number)||['first','second','third','fourth','fifth'].indexOf(number.toLowerCase())+1;
      const parts=text.split('\n\n');
      if (!parts[n-1]) return {};
      parts[n-1]=paragraph[3] || paragraph[2];
      return {body:parts.join('\n\n')};
    }
    const name=cmd.match(/^(?:replace|change|rename|correct)\s+(.{1,64}?)\s+(?:with|to)\s+(.{1,64})$/iu) || cmd.match(/^(.{1,64}?) (?:ki jagah|ko) (.{1,64}) (?:likho|karo)$/iu);
    if (!name || /\bparagraph\b/iu.test(name[1])) return {};
    const escaped=name[1].replace(/[.*+?^$()|[\]{}\\]/gu,'\\$&');
    const pattern=new RegExp('(?<![\\p{L}\\p{M}\\p{N}_])'+escaped+'(?![\\p{L}\\p{M}\\p{N}_])','giu');
    const body=text.replace(pattern,()=>name[2]);
    return body===text?{}:{body};
  }
  return {formats,languages,kinds,extract,gaps,compose,edit,changes,relanguage};
})();
if (typeof module !== 'undefined') module.exports = MeetingNotes;
