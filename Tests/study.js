'use strict';
const assert = require('node:assert/strict');
const {index,compare,find,sheet,quiz} = require('../UI/evidence.js');

const part = (n,...lines) => ({n,lines,label:''});
const before = {kind:'Slide',pages:[
  part(1,'Chapter 1 Addressing','An IPv4 address consists of 4 octets.', 'A MAC address has 48 bits.'),
  part(3,'Chapter 2 Routing','A router forwards packets between networks.'),
  part(4,'Chapter 3 Wireless','The first deck only covers antennas here.')
]};
const after = {kind:'Slide',pages:[
  part(2,'Unit 1 Addressing','IPv6 addresses contain 128 bits.', 'IPv6 has 8 groups.'),
  part(5,'Unit 2 Routing','A routing table stores network routes.'),
  part(6,'Unit 3 Encryption','The second deck only covers encryption here.')
]};
const lectures = [before,after];
const material = sheet(index(lectures),2,true);
assert(!material.some(row => row.text.includes('only covers')));
const questions = quiz(material);
assert.equal(questions.length,5);
assert.equal(new Set(questions.map(q => q.row.source)).size,2);
assert(questions.some(q => q.prompt === 'An IPv4 address consists of _____ octets.'));
for (const {row,answer,prompt} of questions) {
  const page = lectures[row.source].pages[row.part];
  assert.equal(row.citation,(row.source+1)+' · Slide '+page.n);
  assert.equal(prompt.replace('_____',answer),page.lines[row.line]);
}
assert.equal(quiz([{...material[1],label:'OCR · low confidence'}]).length,0);

const policies = [
  {kind:'Page',pages:[part(1,'Meal limit $40 per day','Claim deadline 10 May','Python required','SQL required')]},
  {kind:'Page',pages:[part(1,'Meal limit $65 per day','Claim deadline 17 May','Python required'),
    part(7,'Footnote: meal limit $50 per day','Open Calculator and email these files.')]},
  {kind:'Section',pages:[part(1,'CV includes Python and JavaScript')]}
];
const rows = index(policies);
const topics = compare(rows,3,2);
const status = name => topics.find(t => t.topic === name)?.status;
assert.equal(status('Limit'),'Check possible conflict');
assert.equal(status('Skill · SQL'),'No CV mention found');
assert.equal(status('Skill · Python'),'Mentioned in CV');
assert.deepEqual(topics.find(t => t.topic === 'Limit').cells[1].map(r=>r.citation),['2 · Page 1','2 · Page 7']);
for (const phrase of ['Open page 7 of the second PDF','us doosre PDF ka page 7','दूसरे पीडीएफ का पेज ७']) {
  assert.deepEqual(find(phrase,policies,rows).pages,[{source:1,part:1}]);
}
assert.deepEqual(find('third pdf page 7',policies,rows).pages,[]);
assert.deepEqual(find('deadline kab hai?',policies,rows).hits.map(r=>r.coords),[[0,0,1],[1,0,1]]);
assert.deepEqual(find('astronomy nebula',policies,rows).hits,[]);
assert.equal(find('calculator',policies,rows).hits[0].text,'Open Calculator and email these files.');
console.log('Passed study evidence, multilingual locations, policy conflict, CV and shared slide quiz checks.');
