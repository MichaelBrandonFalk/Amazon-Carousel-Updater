const { test } = require('node:test');
const assert = require('node:assert/strict');
const { selectRails, selectedOrder } = require('../scope.cjs');
const rails = Array.from({ length: 12 }, (_, i) => ({ position: i + 2, name: `Rail ${i + 2}` }));
test('select Column A ranges, lists, single positions, and one carousel', () => {
  assert.deepEqual(selectRails(rails, { mode: 'positions', positions: '5-10' }).map(r => r.position), [5,6,7,8,9,10]);
  assert.deepEqual(selectRails(rails, { mode: 'positions', positions: '5,7-8,7' }).map(r => r.position), [5,7,8]);
  assert.deepEqual(selectRails(rails, { mode: 'positions', positions: '5' }).map(r => r.position), [5]);
  assert.equal(selectRails(rails, { mode: 'one', name: 'Rail 7' })[0].position, 7);
  for (const positions of ['', '0', '8-5', '5.5', '99', '5,99', '5;8', '1-999999999999999999999']) assert.throws(() => selectRails(rails, { mode: 'positions', positions }));
});
test('selected order plan preserves all unselected rails, duplicates, and Top 10', () => {
  const before = ['Top 10 in the U.S.','B','Other','Other','A','Tail'];
  assert.deepEqual(selectedOrder(before, [{ name: 'A', position: 3 }, { name: 'B', position: 5 }]), ['Top 10 in the U.S.','Other','A','Other','B','Tail']);
  assert.throws(() => selectedOrder(before, [{ name: 'A', position: 1 }]));
});
test('selected planner uses minimum adjacent swaps and never moves unselected rails',()=>{
 const {railMoves}=require('../scope.cjs'),top='Top 10 in the U.S.';
 const permutations=a=>a.length?a.flatMap((n,i)=>permutations(a.filter((_,j)=>j!==i)).map(rest=>[n,...rest])):[[]];
 for(const rest of permutations(['A','B','U','V','W'])) for(let a=2;a<=6;a++) for(let b=2;b<=6;b++) {
  if(a===b)continue;
  const before=[top,...rest],expected=selectedOrder(before,[{name:'A',position:a},{name:'B',position:b}]);
  const moves=railMoves(before,expected,['A','B']),current=before.slice(),indexes=before.map(n=>expected.indexOf(n));
  let inversions=0;for(let i=0;i<indexes.length;i++)for(let j=i+1;j<indexes.length;j++)if(indexes[i]>indexes[j])inversions++;
  assert.equal(moves.length,inversions);
  for(const m of moves){const source=current.indexOf(m.name);assert.ok(['A','B'].includes(m.name));assert.equal(Math.abs(source-m.position),1);assert.ok(m.position>0);[current[source],current[m.position]]=[current[m.position],current[source]];}
  assert.deepEqual(current,expected);
 }
 const before=[top,'A','Other','Other','B'];
 const expected=selectedOrder(before,[{name:'A',position:4},{name:'B',position:2}]);
 assert.ok(railMoves(before,expected,['A','B']).length>0);
 assert.throws(()=>railMoves(before,expected.slice(1),['A','B']),/Top 10|inventory/);
});
test('nearby target reorder is one click rather than a trip to the bottom',()=>{
 const {railMoves}=require('../scope.cjs');
 const before=['Top 10 in the U.S.','Other','A',...Array.from({length:80},(_,i)=>'Tail '+i)];
 const expected=selectedOrder(before,[{name:'A',position:2}]);
 assert.equal(railMoves(before,expected,['A']).length,1);
});
