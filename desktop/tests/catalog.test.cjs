const {test}=require('node:test');const assert=require('node:assert/strict');
const {queries,select}=require('../../Resources/catalog_matching.js');
test('fallback queries follow the requested order, are nonempty, deduplicated, and bounded',()=>{
 assert.deepEqual(queries('VT: Little Ones Can Do Big Things Too!'),['VT: Little Ones Can Do Big Things Too!','Little Ones Can Do Big Things Too','Little Ones Can Do Big Things','Little Ones Can Do Big']);
 assert.deepEqual(queries('The Two Thieves'),['The Two Thieves','Two Thieves','The Two','The']);
 assert.deepEqual(queries('A'),['A']);assert.deepEqual(queries('  '),[]);
 assert.equal(queries('The Redemption of Hnery Myers').at(-1),'The Redemption of');
});
test('single nonexact result is accepted, multiple results select newest displayed year',()=>{
 assert.equal(select('Model Maker',[{title:'The Model Maker Story'}]).matchType,'single');
 const rows=[{title:'Superbook',year:2011},{title:'Superbook',year:2025},{title:'Superbook',year:2013}];
 assert.equal(select('Superbook',rows).matches[0].year,2025);
 assert.equal(select('Older exact',[{title:'Older exact',year:2011},{title:'Newer result',year:2025}]).matches[0].title,'Newer result');
 assert.equal(select('None',[]).matches.length,0);
});
test('tied and missing years never cause arbitrary first-result selection',()=>{
 assert.equal(select('Example',[{title:'Choice A',year:2025},{title:'Choice B',year:2025}]).matches.length,0);
 assert.equal(select('Example',[{title:'Example - Season 1'},{title:'Example - Season 2'}]).matchType,'season1');
 assert.equal(select('Example',[{title:'Example',year:9999},{title:'Other',year:2020}]).matches[0].title,'Other');
});
