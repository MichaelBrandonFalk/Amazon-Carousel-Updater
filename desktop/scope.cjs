const { normalize } = require('./workbook.cjs');
function selectRails(rails, scope = { mode: 'all' }) {
  if (scope.mode === 'all') return rails;
  if (scope.mode === 'one') {
    const matches = rails.filter(r => normalize(r.name) === normalize(scope.name || ''));
    if (matches.length !== 1) throw Error('Choose one carousel from the worksheet.');
    return matches;
  }
  if (scope.mode !== 'positions') throw Error('Choose a valid update scope.');
  const tokens = String(scope.positions || '').replace(/[–—]/g, '-').split(',').map(s => s.trim());
  if (!tokens.length || tokens.some(s => !/^\d+(?:\s*-\s*\d+)?$/.test(s))) throw Error('Enter Column A positions such as 5-10 or 5,7,10.');
  const selected = new Set();
  for (const token of tokens) {
    const [low, end] = token.split('-').map(Number), high = end ?? low;
    if (!Number.isSafeInteger(low) || !Number.isSafeInteger(high) || low < 1 || high < low) throw Error('Use positive positions and ascending ranges.');
    const matches = rails.filter(r => r.position >= low && r.position <= high);
    if (!matches.length) throw Error(`No worksheet carousel matches position ${token}.`);
    matches.forEach(r => selected.add(r));
  }
  return rails.filter(r => selected.has(r));
}
function selectedOrder(existing, rails) {
  const keys = new Set(rails.map(r => normalize(r.name)));
  for (const rail of rails) {
    if (rail.position < 2 || rail.position > existing.length || existing.filter(n => normalize(n) === normalize(rail.name)).length !== 1) throw Error(`Cannot safely place ${rail.name} at position ${rail.position}.`);
  }
  const result = existing.filter(name => !keys.has(normalize(name)));
  for (const rail of [...rails].sort((a, b) => a.position - b.position)) result.splice(rail.position - 1, 0, existing.find(n => normalize(n) === normalize(rail.name)));
  return result;
}
module.exports = { selectRails, selectedOrder };

// Plan adjacent swaps while moving only the selected rails. Unselected duplicates
// retain their relative order. Fixing each prefix avoids bottom-of-list detours.
function railMoves(existing, expected, allowedNames) {
  const allowed = new Set(allowedNames.map(normalize)), current = existing.slice(), moves = [];
  const pinned = normalize('Top 10 in the U.S.');
  if (normalize(current[0] || '') !== pinned || normalize(expected[0] || '') !== pinned || allowed.has(pinned)) throw Error('Top 10 must remain uniquely at position 1.');
  const counts = a => JSON.stringify([...a.reduce((m,n)=>m.set(normalize(n),(m.get(normalize(n))||0)+1),new Map())].sort());
  if (counts(existing) !== counts(expected) || existing.filter(n=>normalize(n)===pinned).length !== 1) throw Error('Carousel inventory changed.');
  for (const n of allowed) if (current.filter(v=>normalize(v)===n).length!==1) throw Error('Selected carousel is missing or ambiguous.');
  const extras = a => a.filter(n=>!allowed.has(normalize(n))).map(normalize);
  if (JSON.stringify(extras(current))!==JSON.stringify(extras(expected))) throw Error('Unselected carousel order changed.');
  const swap = (source, destination) => {
    const name = current[source];
    if (!allowed.has(normalize(name)) || source < 1 || destination < 1) throw Error('Unsafe carousel move.');
    [current[source], current[destination]] = [current[destination], current[source]];
    moves.push({ name, position: destination, direction: destination > source ? 'down' : 'up' });
  };
  for (let i=1;i<expected.length;i++) {
    if (normalize(current[i])===normalize(expected[i])) continue;
    if (allowed.has(normalize(expected[i]))) {
      let source=current.findIndex((n,j)=>j>=i && normalize(n)===normalize(expected[i]));
      if (source<0) throw Error('Cannot find the target carousel.');
      while(source>i){swap(source,source-1);source--;}
    } else {
      let source=current.findIndex((n,j)=>j>=i && !allowed.has(normalize(n)));
      if(source<0 || normalize(current[source])!==normalize(expected[i])) throw Error('Unselected carousel order changed.');
      while(source>i){swap(source-1,source);source--;}
    }
  }
  if(JSON.stringify(current.map(normalize))!==JSON.stringify(expected.map(normalize))) throw Error('Carousel plan did not converge.');
  return moves;
}
function fullOrder(existing, names) {
  const wanted=new Set(names.map(normalize));
  if(wanted.size!==names.length) throw Error('Duplicate target carousel.');
  for(const n of names) if(existing.filter(v=>normalize(v)===normalize(n)).length!==1) throw Error('Carousel is missing or ambiguous: '+n);
  return [...names.map(n=>existing.find(v=>normalize(v)===normalize(n))),...existing.filter(n=>!wanted.has(normalize(n)))];
}
module.exports.railMoves=railMoves;
module.exports.fullOrder=fullOrder;
