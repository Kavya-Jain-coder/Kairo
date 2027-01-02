'use strict';
// Source coordinates are stable within one read. Text is data, never markup,
// a URL, a tool call or permission to execute a command.
const StudyEvidence = (() => {
  const topics = [
    ['Deadline', 'deadline deadlines due submission submit तारीख अंतिम जमा डेडलाइन'],
    ['Fee', 'fee fees tuition charges price cost शुल्क फीस लागत'],
    ['Limit', 'cap caps limit limits maximum allowance reimbursement ceiling सीमा भत्ता अधिकतम'],
    ['Requirement', 'requirements requirement required require requires mandatory must eligibility qualifications जरूरी ज़रूरी अनिवार्य पात्रता'],
    ['Date', 'date dates start starts effective begins तारीख दिनांक'],
    ['Chapter', 'chapter chapters unit units module modules अध्याय पाठ'],
    ['Duration', 'duration length weeks months अवधि महीने सप्ताह'],
    ['Salary', 'salary stipend compensation pay वेतन स्टाइपेंड'],
    ['Policy', 'policy policies नियम नीति'],
    ['Syllabus', 'syllabus syllabi curriculum पाठ्यक्रम']
  ];
  const words = text => text.normalize('NFC').toLowerCase().match(/[\p{L}\p{M}\p{N}]+/gu) || [];
  const markers = topics.map(([label, terms]) => [label, new Set(terms.split(' '))]);
  const ignored = new Set(words('the this that those these was are how why where when what which who is of for and to in with from has have between an or on a it at me my states state explain tell show give list find about two both changed change changes compare last first second third fourth document documents file pdf page slide section us ka ki ke ko kya hai hain batao bata do mein me dikhao dono doosre dusre pehle aur se kitna kitni kab kaha kya hua hui btao पेज का के की से में है क्या और दो मुझे बताओ दिखाओ कब पहले दूसरे दोनों कितना'));
  const skills = ['Python','JavaScript','TypeScript','Java','Swift','React','Node.js','SQL','PostgreSQL','Excel','Power BI','Tableau','AWS','Azure','Docker','Kubernetes','Git','Linux','Figma','HTML','CSS','C++','C#','Go','Rust','TensorFlow','PyTorch','Machine learning','Data analysis','Communication','Leadership'];
  const simple = s => s.toLowerCase().replace(/[^\p{L}\p{M}\p{N}+#]+/gu, ' ').trim();
  const digit = s => s.replace(/[०-९]/gu, c => String(c.codePointAt(0)-2406));
  const valuePattern = /(?:[₹$€£]\s*)?[0-9०-९]+(?:[.,:/-][0-9०-९]+)*(?:%|[kK])?/gu;
  const indicator = /^(?:[*†‡\d.) ]*)?(?:footnote|note|अपवाद|टिप्पणी)\b|^[*†‡]/iu;
  function groups(row) {
    const checklist = row.tokens.includes('checklist');
    return markers.filter(([,terms]) => row.tokens.some(t => terms.has(t) && !(checklist && t === 'submission'))).map(([label]) => label);
  }
  function index(docs) {
    const rows = [];
    for (const [source, doc] of docs.entries()) {
      for (const [part, page] of doc.pages.entries()) {
        for (const [line, text] of page.lines.entries()) {
          const row = {source, part, line, text, tokens: words(text), label:page.label,
            citation: (source+1) + ' · ' + doc.kind + ' ' + page.n, coords:[source,part,line]};
          row.groups = groups(row);
          rows.push(row);
        }
      }
    }
    return rows;
  }

  function compare(rows, count, cv = -1) {
    const table = new Map();
    const prior = new Map();
    function add(key,row) {
      if (!table.has(key)) table.set(key, Array.from({length:count}, () => []));
      const cell = table.get(key)[row.source];
      if (!cell.includes(row)) cell.push(row);
    }
    for (const row of rows) {
      for (const topic of row.groups) add(topic,row);
      if (row.groups.length) prior.set(row.source,row.groups);
      else if (indicator.test(row.text)) {
        const candidates = prior.get(row.source) || ['Footnote'];
        for (const topic of candidates) add(topic,row);
      }
      const heading = row.text.split(/[:：]/u, 1)[0].trim();
      if (!indicator.test(row.text) && row.text.length > heading.length && heading.length <= 48 && /[:：]/u.test(row.text)
          && !groups({tokens:words(heading)}).length && table.size < 100) add(simple(heading),row);
      if (cv >= 0) {
        const clean = ' ' + simple(row.text) + ' ';
        for (const skill of skills) {
          if (clean.includes(' ' + simple(skill) + ' ')) add('Skill · ' + skill,row);
        }
      }
    }
    const result = [];
    for (const [topic,cells] of table) {
      if (!topic) continue;
      const skill = topic.startsWith('Skill · ');
      if (skill && !cells.some((cell,i) => i !== cv && cell.length > 0)) continue;
      const signatures = cells.map(cell => [...new Set(cell.map(r => r.text.toLowerCase()))].join('\n'));
      const conflicting = topic !== 'Chapter' && cells.some(cell => {
        const values = new Set(cell.map(r => (r.text.match(valuePattern) || []).join(' ')).filter(Boolean));
        return values.size > 1 && cell.length > 1;
      });
      const possible = conflicting || cells.some(cell => cell.some(r => indicator.test(r.text)));
      let status = 'Same wording';
      if (new Set(signatures.filter(Boolean)).size > 1) status = 'Different wording';
      if (cells.some(cell => cell.length === 0)) status = 'Not found in all sources';
      if (possible) status = 'Check possible conflict';
      if (skill) status = cells[cv].length ? 'Mentioned in CV' : 'No CV mention found';
      result.push({topic,cells,status,skill,possible});
    }
    const rank = item => {
      if (item.skill) return 0;
      if (item.possible) return 1;
      if (item.status === 'Different wording') return 2;
      return item.status === 'Same wording' ? 4 : 3;
    };
    return result.sort((a,b) => rank(a)-rank(b));
  }

  function location(text, docs) {
    const q = digit(text.toLowerCase());
    const at = q.match(/(?:page|slide|section|पेज|स्लाइड|भाग|पृष्ठ)\s*(?:number|no\.?|नंबर)?\s*(\d+)/u);
    const doc = q.match(/(?:document|source|pdf|deck|file|पीडीएफ|फ़ाइल|फाइल)\s*(\d+)/u);
    const numbers = [
      ['first','pehle','pehli','pahle','पहले','पहली'],
      ['second','dusre','doosre','dusri','doosri','दूसरे','दूसरी'],
      ['third','teesre','teesri','तीसरे','तीसरी'],
      ['fourth','chauthe','chauthi','चौथे','चौथी']
    ];
    const tokens = words(q);
    const ordinal = numbers.findIndex(set => set.some(term => tokens.includes(term)));
    const pdf = tokens.includes('pdf') || tokens.includes('पीडीएफ');
    const deck = tokens.includes('deck');
    const all = docs.map((_,i) => i).filter(i => (!pdf || docs[i].kind === 'Page') && (!deck || docs[i].kind === 'Slide'));
    const source = doc ? Number(doc[1])-1 : ordinal;
    const explicit = !!doc || ordinal !== -1;
    const choices = explicit ? [all[source]].filter(i => i !== undefined) : all;
    const page = at ? Number(at[1]) : null;
    const selected = choices.flatMap(i => docs[i].pages.filter(p => p.n === page).map(p => ({source:i,part:docs[i].pages.indexOf(p)})));
    return {choices, selected, page, explicit};
  }

  function find(question,docs,rows) {
    const loc = location(question,docs);
    if (loc.page !== null) return {pages:loc.selected, hits:[]};
    const tokens = words(question);
    const terms = new Set(tokens.filter(t => !ignored.has(t) && t.length >= 2));
    const categories = groups({tokens});
    const scored = [];
    for (const row of rows) {
      if (!loc.choices.includes(row.source)) continue;
      let score = row.groups.filter(g => categories.includes(g)).length * 3;
      for (const t of terms) if (row.tokens.includes(t)) score += 4;
      if (score > 0) scored.push({row,score});
    }
    scored.sort((a,b) => b.score-a.score);
    const hits = scored.slice(0,60).map(item => item.row);
    const best = loc.choices.map(s => scored.find(item => item.row.source === s)?.row).filter(Boolean);
    return {hits:[...new Set([...best,...hits])].slice(0,24), total:scored.length};
  }

  function sheet(rows, count, shared) {
    const sources = new Map(), keep = new Set();
    if (shared) {
      const chapters = new Map();
      const generic = new Set(words('chapter chapters topic topics course module unit lecture lesson syllabus content introduction notes अध्याय पाठ'));
      const headings = rows.filter(r => r.groups.includes('Chapter'));
      const structural = new Set(headings.map(r => r.source)).size === count;
      const candidates = structural ? headings : rows;
      for (const row of candidates) {
        const significant = row.tokens.filter(t => t.length >= 3 && !ignored.has(t) && !generic.has(t) && !/^\d+$/u.test(t));
        for (const term of significant) {
          if (!sources.has(term)) sources.set(term,new Set());
          sources.get(term).add(row.source);
        }
      }
      for (const row of rows) {
        if (!structural || row.groups.includes('Chapter')) {
          chapters.set(row.source,row.tokens.some(t => sources.get(t)?.size === count));
        }
        if (chapters.get(row.source)) keep.add(row);
      }
    }
    const seen = new Set(), buckets = Array.from({length:count}, () => []);
    for (const row of rows) {
      if (shared && !keep.has(row)) continue;
      const key = simple(row.text);
      if (key.length < 4 || seen.has(key)) continue;
      seen.add(key);
      buckets[row.source].push(row);
    }
    const result = [];
    for (let i = 0; i < 60; i++) {
      for (const list of buckets) if (list[i]) result.push(list[i]);
    }
    return result;
  }

  function quiz(rows) {
    const questions = [];
    for (const row of rows) {
      if (/low confidence/u.test(row.label) || row.text.length > 280) continue;
      if (row.groups.includes('Chapter') || /^(?:\d+\s*\/\s*\d+|page \d+|fictional course\b)/iu.test(row.text)) continue;
      const numbers = [...row.text.matchAll(valuePattern)].filter(m => !/[\p{L}\p{M}]/u.test(row.text.charAt(m.index-1)));
      const pick = numbers.at(-1) || [...row.text.matchAll(/[\p{L}\p{M}]{3,}/gu)].filter(m => !ignored.has(m[0].toLowerCase())).at(-1);
      if (!pick || row.tokens.length < 2) continue;
      const answer = pick[0];
      const prompt = row.text.slice(0,pick.index) + '_____' + row.text.slice(pick.index+answer.length);
      questions.push({row,answer,prompt});
      if (questions.length === 5) break;
    }
    return questions;
  }
  return {index,compare,find,sheet,quiz};
})();

if (typeof module !== 'undefined') module.exports = StudyEvidence;
