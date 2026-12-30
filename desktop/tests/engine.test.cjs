const { test } = require('node:test');
const assert = require('node:assert/strict');
const { Engine, resolveExisting, preservesExtras, skipContent, reservedRail } = require('../engine.cjs');
test('preserve existing titles, duplicates and non-target relative order', () => {
  assert.ok(preservesExtras(['A', 'B', 'B'], ['C', 'A', 'B', 'B'], ['C']));
  assert.equal(preservesExtras(['A', 'B', 'B'], ['C', 'A', 'B'], ['C']), false);
  assert.equal(preservesExtras(['A', 'B'], ['C', 'B', 'A'], ['C']), false);
});
test('known aliases and existing seasons; no fuzzy new matches', () => {
  assert.equal(resolveExisting('WHC', ['When Hope Calls: Season 2']), 'When Hope Calls: Season 2');
  assert.equal(resolveExisting('Apostle Peter', ['Apostle Paul']), undefined);
  assert.equal(skipContent({ name: 'Leaving Soon', titles: ['Anything'] }), true);
  assert.equal(skipContent({ name: 'Dynamic', titles: [], dynamic: true }), true);
});
function fakeAdapter(rejectPublish = false) {
  let saved = [reservedRail, 'Extras', 'Romance'], order = saved.slice(); const calls = [];
  return { calls, verificationPause: 0, async freshOverview() { calls.push('freshOverview'); order = saved.slice(); }, async reload() { order = saved.slice(); }, async call(command, input) {
    calls.push(command);
    if (command === 'state') return { overview: true, navigationReady: true, order: order.slice(), publishEnabled: JSON.stringify(order) !== JSON.stringify(saved) };
    if (command === 'order' || command === 'overviewSnapshot') return { order: order.slice() };
    if (command === 'moveRail') { const source = order.indexOf(input.name), next = source + (input.direction === 'down' ? 1 : -1); [order[source], order[next]] = [order[next], order[source]]; return { order: order.slice() }; }
    if (command === 'publishStorefront' && !rejectPublish) saved = order.slice();
    if (command === 'verifySavedOrder' && JSON.stringify(order) !== JSON.stringify(input.expected)) throw Error('Saved storefront order differs after reload');
    return {};
  } };
}
const sheet = { name: 'Week', rails: [{ name: 'Romance', position: 2, titles: ['Title'], dynamic: false }] };
test('order-only keeps Top 10, preserves extra rails and waits for separate publish', async () => {
  const adapter = fakeAdapter(), engine = new Engine(adapter);
  await engine.run(sheet, false);
  assert.deepEqual(engine.staged, [reservedRail, 'Romance', 'Extras']);
  assert.deepEqual(adapter.calls.filter(c => !['resume', 'state', 'order', 'moveRail', 'overviewSnapshot', 'freshOverview'].includes(c)), []);
  await engine.publish(); assert.equal(engine.status, 'Published and verified');
  await engine.run(sheet, false); assert.equal(engine.staged, null);
});
test('a publish toast without persisted order is a failure', async () => {
  const engine = new Engine(fakeAdapter(true)); await engine.run(sheet, false);
  await assert.rejects(engine.publish(), /differs after reload/);
  assert.equal(engine.status, 'Needs attention'); assert.equal(engine.staged, null);
});
test('missing rails are logged and remaining identified carousels still run', async () => {
  const adapter = fakeAdapter(), engine = new Engine(adapter);
  const processed = []; engine.updateContent = async rail => processed.push(rail.name);
  await engine.run({ name: 'Week', rails: [{ name: 'Missing', position: 2, titles: ['Title'] }, ...sheet.rails] }, true);
  assert.deepEqual(processed, ['Romance']); assert.equal(engine.statuses.Missing, 'Skipped: missing carousel'); assert.equal(engine.busy, false);
  assert.deepEqual(engine.staged, [reservedRail, 'Romance', 'Extras']); assert.equal(engine.entries.filter(e => e.carousel === 'Missing').length, 1);
});
test('stop is honored before the next operation', async () => {
  const engine = new Engine(fakeAdapter()); await engine.stop();
  await assert.rejects(engine.call('moveRail', { name: 'Romance', position: 1 }), /Stopped/);
});
test('catalog lookup exceptions are reported and later carousels still run', async () => {
  const adapter = fakeAdapter(), originalCall = adapter.call;
  adapter.call = async (command, input) => {
    if (command === 'pins') return { pins: ['Existing title'] };
    if (command === 'search') throw Error('Catalog temporarily unavailable');
    return originalCall(command, input);
  };
  const engine = new Engine(adapter), update = engine.updateContent.bind(engine);
  let laterProcessed = false;
  engine.open = async () => {};
  engine.updateContent = async rail => {
    if (rail.name === 'Extras') { laterProcessed = true; return; }
    return update(rail);
  };
  await engine.run({ name: 'Week', rails: [sheet.rails[0], { name: 'Extras', position: 2, titles: ['Another title'] }] }, true);
  assert.equal(laterProcessed, true); assert.equal(engine.unresolved.length, 1);
  assert.match(engine.logs.join('\n'), /Title.*Catalog temporarily unavailable/);
  assert.equal(adapter.calls.includes('publishCarousel'), false);
});
test('retry from an editor returns to Overview instead of waiting on the wrong page', async () => {
  const adapter = fakeAdapter(), originalCall = adapter.call;
  let inEditor = true;
  adapter.call = async (command, input) => {
    if (command === 'overview') { inEditor = false; return {}; }
    const result = await originalCall(command, input);
    if (command === 'state' && inEditor) return { ...result, overview: false, editor: true, navigationReady: true };
    return result;
  };
  const engine = new Engine(adapter);
  await engine.run(sheet, false);
  assert.equal(inEditor, false); assert.ok(engine.staged);
});

function contentEngine({ chooseFailure = false, unsafeAddition = false, seasonFallback = false, initialPins = null } = {}) {
  const original = initialPins || ['Keep', 'Found B', 'Keep', 'Found A', 'Tail']; let pins = original.slice();
  const writes = [], positions = [];
  const adapter = { async call(command, input) {
    if (command === 'pins') return { pins: pins.slice() };
    if (command === 'search') return { matchType: seasonFallback ? 'season1' : 'exact', matches: input.title === 'New Title' ? [{ title: seasonFallback ? 'New Title - Season 1' : 'New Title' }] : [] };
    if (command === 'choose') {
      if (unsafeAddition) { pins.push(input.title, 'Unexpected'); throw Error('Interrupted'); }
      if (chooseFailure) throw Error('No addition occurred');
      pins.push(input.title); return { pins: pins.slice() };
    }
    if (command === 'moveTitle') { const from = pins.indexOf(input.title); pins.splice(input.position, 0, pins.splice(from, 1)[0]); }
    if (command === 'titleCheck') return { pins: pins.slice(), ok: JSON.stringify(pins.slice(0, input.targets.length)) === JSON.stringify(input.targets) && preservesExtras(input.before, pins, input.targets) };
    if (command === 'state') return { navigationReady: true };
    if (command === 'order' || command === 'overviewSnapshot') return { order: [reservedRail, 'Other rail', 'Synthetic'] };
    if (command === 'schedule') { positions.push(input.position); writes.push(pins.slice()); }
    return {};
  } };
  const engine = new Engine(adapter); engine.open = async () => {}; engine.overview = async () => {}; engine.wait = async () => ({}); engine.pause = async () => {};
  return { engine, original, writes, positions, pins: () => pins.slice() };
}
for (const missingPosition of [0, 1, 3]) test(`missing title at slot ${missingPosition + 1} still saves other matched titles`, async () => {
  const run = contentEngine(); const titles = ['Found A', 'New Title', 'Found B']; titles.splice(missingPosition, 0, 'Missing');
  await run.engine.updateContent({ name: 'Synthetic', titles, position: 4 });
  assert.equal(run.writes.length, 1); assert.equal(run.engine.statuses.Synthetic, 'Saved (partial)');
  assert.deepEqual(run.pins().slice(0, 3), ['Found A', 'New Title', 'Found B']);
  assert.ok(preservesExtras(run.original, run.pins(), ['Found A', 'New Title', 'Found B']));
  assert.equal(run.engine.unresolved.length, 1);
});
test('failed addition with unchanged inventory skips that title and saves other matches', async () => {
  const run = contentEngine({ chooseFailure: true });
  await run.engine.updateContent({ name: 'Synthetic', titles: ['Found A', 'New Title', 'Found B'], position: 4 });
  assert.equal(run.writes.length, 1); assert.deepEqual(run.pins().slice(0, 2), ['Found A', 'Found B']);
  assert.equal(run.engine.unresolved.length, 1);
});
test('uncertain partial mutation never saves the carousel', async () => {
  const run = contentEngine({ unsafeAddition: true });
  await assert.rejects(run.engine.updateContent({ name: 'Synthetic', titles: ['New Title'], position: 4 }), /uncertain title addition/);
  assert.equal(run.writes.length, 0);
});
test('no matches leaves the whole carousel unchanged without reporting a save', async () => {
  const run = contentEngine(); await run.engine.updateContent({ name: 'Synthetic', titles: ['Missing'], position: 4 });
  assert.deepEqual(run.pins(), run.original); assert.equal(run.writes.length, 0); assert.equal(run.engine.statuses.Synthetic, 'No matched titles');
});
test('Season 1 fallback records the requested and selected title separately from skips', async () => {
  const run = contentEngine({ seasonFallback: true });
  await run.engine.updateContent({ name: 'Synthetic', titles: ['New Title', 'Missing', 'Found A'], position: 4 });
  assert.deepEqual(run.pins().slice(0, 2), ['New Title - Season 1', 'Found A']);
  assert.deepEqual(run.engine.entries.map(e => [e.kind, e.title]), [['season1', 'New Title'], ['not_added', 'Missing']]);
  assert.equal(run.engine.entries[0].resolved, 'New Title - Season 1'); assert.equal(run.engine.entries[1].position, 4);
  assert.equal(run.engine.statuses.Synthetic, 'Saved (partial)');
});
test('unknown publish outcome does not reload or submit another publish', async () => {
  const adapter = fakeAdapter(), original = adapter.call; let reloads = 0;
  adapter.reload = async () => { reloads++; };
  adapter.call = async (command, input) => { if (command === 'publishStorefront') { adapter.calls.push(command); throw Error('Unknown outcome'); } return original(command, input); };
  const engine = new Engine(adapter); await engine.run(sheet, false);
  await assert.rejects(engine.publish(), /Unknown outcome/);
  assert.equal(reloads, 0); assert.equal(adapter.calls.filter(c => c === 'publishStorefront').length, 1); assert.equal(engine.staged, null);
});
test('stale first reload is rechecked without publishing again', async () => {
  const adapter = fakeAdapter(), original = adapter.call; let observations = 0;
  adapter.call = async (command, input) => { if (command === 'verifySavedOrder' && ++observations === 1) throw Error('Stale read'); return original(command, input); };
  const engine = new Engine(adapter); await engine.run(sheet, false); await engine.publish();
  assert.equal(engine.status, 'Published and verified'); assert.equal(observations, 2);
  assert.equal(adapter.calls.filter(c => c === 'publishStorefront').length, 1);
});
for (const failure of ['verifyTitleMove: Complete list did not verify', 'waitTitleStep: Slate did not reach the expected page state']) test(`${failure}: recover draft and continue without retrying the failed carousel`, async () => {
  const adapter = fakeAdapter(), engine = new Engine(adapter), processed = [];
  engine.updateContent = async rail => { engine.phase = 'reorder'; engine.activeTitle = 'Synthetic title'; processed.push(rail.name); if (rail.name === 'Romance') throw Error(failure); engine.statuses[rail.name] = 'Saved'; };
  await engine.run({ name: 'Week', rails: [sheet.rails[0], { name: 'Extras', position: 2, titles: ['Other'] }] }, true);
  assert.deepEqual(processed, ['Romance', 'Extras']); assert.equal(engine.statuses.Romance, 'Not saved: error');
  assert.equal(adapter.calls.filter(c => c === 'freshOverview').length, 2); assert.equal(engine.entries[0].title, 'Synthetic title');
  assert.equal(adapter.calls.includes('publishCarousel'), false); assert.match(engine.status, /carousel issues/);
});
test('a failure after save submission is reported as unverified, never retried, and later rails continue', async () => {
  const engine = new Engine(fakeAdapter()), processed = [];
  engine.updateContent = async rail => { processed.push(rail.name); engine.phase = 'schedule'; if (rail.name === 'Romance') throw Error('Connection interrupted'); };
  await engine.run({ name: 'Week', rails: [sheet.rails[0], { name: 'Extras', position: 2, titles: ['Other'] }] }, true);
  assert.deepEqual(processed, ['Romance', 'Extras']); assert.equal(engine.statuses.Romance, 'Save not verified'); assert.match(engine.entries[0].reason, /will not be resubmitted/);
});
test('failed recovery stops the run instead of touching another carousel in a dirty browser', async () => {
  const adapter = fakeAdapter(), engine = new Engine(adapter); let resets = 0, processed = [];
  adapter.freshOverview = async () => { if (++resets > 1) throw Error('Sign-in required'); };
  engine.updateContent = async rail => { processed.push(rail.name); engine.phase = 'reorder'; throw Error('Bad drag'); };
  await assert.rejects(engine.run({ name: 'Week', rails: [sheet.rails[0], { name: 'Extras', titles: ['Other'] }] }, true), /Sign-in required/);
  assert.deepEqual(processed, ['Romance']); assert.equal(engine.staged, null);
});
test('Stop during a failed carousel is never swallowed by continuation', async () => {
  const engine = new Engine(fakeAdapter()), processed = [];
  engine.updateContent = async rail => { processed.push(rail.name); engine.cancelled = true; throw Error('Interrupted'); };
  await assert.rejects(engine.run({ name: 'Week', rails: [sheet.rails[0], { name: 'Extras', titles: ['Other'] }] }, true), /Stopped/);
  assert.deepEqual(processed, ['Romance']); assert.equal(engine.status, 'Stopped');
});
test('ambiguous carousels are skipped without selecting either copy', () => {
  const engine = new Engine(fakeAdapter());
  const selected = engine.verifyNames([{ name: 'Romance', position: 2 }, { name: 'Extras', position: 3 }], [reservedRail, 'Romance', 'Romance', 'Extras']);
  assert.deepEqual(selected.map(r => r.name), ['Extras']); assert.match(engine.statuses.Romance, /ambiguous/);
  assert.throws(() => engine.verifyNames([], ['Romance', reservedRail]), /Top 10/);
});
test('targeted titles-only run processes only selected carousels and does not stage a global reorder', async () => {
  const adapter = fakeAdapter(), engine = new Engine(adapter), processed = [];
  engine.updateContent = async rail => processed.push(rail.name);
  await engine.run({ name: 'Week', rails: [{ name: 'Romance', position: 8, titles: ['A'] }, { name: 'Extras', position: 3, titles: ['B'] }] }, true, { scope: { mode: 'positions', positions: '8' }, moveSelected: false });
  assert.deepEqual(processed, ['Romance']); assert.equal(engine.statuses.Extras, 'Not selected'); assert.equal(engine.staged, null); assert.equal(engine.preservePositions, true);
  assert.equal(adapter.calls.includes('moveRail'), false);
});
test('targeted order-only run moves selected rails while retaining unselected relative order', async () => {
  const engine = new Engine(fakeAdapter());
  await engine.run({ name: 'Week', rails: [{ name: 'Romance', position: 2, titles: [] }, { name: 'Extras', position: 3, titles: [] }] }, false, { scope: { mode: 'one', name: 'Romance' } });
  assert.deepEqual(engine.staged, [reservedRail, 'Romance', 'Extras']);
});
test('targeted title save retains the actual position instead of using a different Column A value', async () => {
  const run = contentEngine(); run.engine.preservePositions = true;
  await run.engine.updateContent({ name: 'Synthetic', position: 8, titles: ['Found A'] });
  assert.deepEqual(run.positions, [3]); assert.equal(run.writes.length, 1);
});
test('selected-only downward moves preserve Top 10 and unselected relative order', async () => {
  const engine = new Engine(fakeAdapter());
  await engine.run({ name: 'Week', rails: [{ name: 'Extras', position: 3, titles: [] }] }, false, { scope: { mode: 'one', name: 'Extras' } });
  assert.deepEqual(engine.staged, [reservedRail, 'Romance', 'Extras']);
});

test('targeted full update includes selected sheet positions unless titles-only is explicitly chosen', async () => {
  const engine = new Engine(fakeAdapter()), processed = [];
  engine.updateContent = async rail => processed.push(rail.name);
  await engine.run({ name: 'Week', rails: [{ name: 'Romance', position: 2, titles: ['A'] }] }, true, { scope: { mode: 'one', name: 'Romance' } });
  assert.deepEqual(processed, ['Romance']); assert.equal(engine.preservePositions, false);
  assert.deepEqual(engine.staged, [reservedRail, 'Romance', 'Extras']);
});
test('publishing blocks changes to extra rails after staging the leading workbook rows',async()=>{
 const adapter=fakeAdapter(),original=adapter.call,engine=new Engine(adapter);
 await engine.run(sheet,false);
 adapter.call=async(cmd,input)=>cmd==='order'?{order:[...engine.staged,'Unexpected rail']}:original(cmd,input);
 await assert.rejects(engine.publish(),/Order changed since verification/);
 assert.equal(adapter.calls.includes('publishStorefront'),false);
});
test('unexpected whole-list mutation during an arrow click blocks staging',async()=>{
 const adapter=fakeAdapter(),original=adapter.call,engine=new Engine(adapter);
 adapter.call=async(cmd,input)=>{const result=await original(cmd,input);return cmd==='moveRail'?{order:[...result.order,'Unexpected rail']}:result;};
 await assert.rejects(engine.run(sheet,false),/inventory\/order changed/);
 assert.equal(engine.staged,null);assert.equal(adapter.calls.includes('publishStorefront'),false);
});
test('known workbook aliases are expanded for catalog search when not pinned yet',async()=>{
 const run=contentEngine(),original=run.engine.adapter.call;
 run.engine.adapter.call=async(cmd,input)=>{
  if(cmd==='search'){assert.equal(input.title,'When Hope Calls');return{matchType:'season1',matches:[{title:'When Hope Calls - Season 1'}]};}
  return original(cmd,input);
 };
 await run.engine.updateContent({name:'Synthetic',position:4,titles:['WHC']});
 assert.equal(run.pins()[0],'When Hope Calls - Season 1');assert.equal(run.writes.length,1);
 assert.equal(run.engine.entries[0].title,'WHC');
});
test('titles-only run never claims order was preserved after a verified save changes it',async()=>{
 const engine=new Engine(fakeAdapter());
 engine.updateContent=async rail=>{engine.phase='complete';engine.positionIssue=true;engine.completed++;throw Error('Content saved, but storefront order changed');};
 await engine.run({name:'Week',rails:[{name:'Romance',position:2,titles:['Title']}]},true,{scope:{mode:'one',name:'Romance'},moveSelected:false});
 assert.match(engine.status,/review changed storefront order/);assert.doesNotMatch(engine.status,/order preserved/);
 assert.equal(engine.statuses.Romance,'Saved; follow-up issue');
});
test('a sheet position of 1 is rejected before opening or saving a content editor',async()=>{
 const run=contentEngine();let opened=false;run.engine.open=async()=>{opened=true;};
 await assert.rejects(run.engine.updateContent({name:'Synthetic',position:1,titles:['Found A']}),/reserved for Top 10/);
 assert.equal(opened,false);assert.equal(run.writes.length,0);
});

test('titles-only scheduling uses a settled complete overview rather than a partial first render',async()=>{
 const run=contentEngine(),original=run.engine.adapter.call;
 run.engine.preservePositions=true;
 run.engine.adapter.call=async(cmd,input)=>cmd==='order'?{order:[reservedRail]}:original(cmd,input);
 await run.engine.updateContent({name:'Synthetic',position:8,titles:['Found A']});
 assert.deepEqual(run.positions,[3]);assert.equal(run.writes.length,1);
});

test('multiple pinned seasons select unique Season 1, never whichever season appears first', () => {
  assert.equal(resolveExisting('WHC', ['When Hope Calls - Season 3', 'When Hope Calls - Season 1']), 'When Hope Calls - Season 1');
  assert.equal(resolveExisting('WHC', ['When Hope Calls - Season 3', 'When Hope Calls - Season 2']), undefined);
  assert.throws(() => resolveExisting('WHC', ['When Hope Calls', 'When Hope Calls']), /ambiguous/i);
  assert.equal(resolveExisting('WHC Season 4', ['When Hope Calls - Season 1']), undefined);
});
test('ambiguous pinned series skips that request but still saves other titles', async () => {
  const run=contentEngine({initialPins:['Keep','Found B','When Hope Calls','Found A','When Hope Calls']});
  await run.engine.updateContent({name:'Synthetic',position:4,titles:['WHC','Found A']});
  assert.equal(run.writes.length,1); assert.equal(run.engine.unresolved.length,1);
  assert.match(run.engine.unresolved[0],/ambiguous/i);
});
test('title promotion omits already correct slots without omitting the final validation',async()=>{
 const run=contentEngine({initialPins:['Start','Found B','Keep','Found A','Tail']}),original=run.engine.adapter.call,moves=[];let checks=0;
 run.engine.adapter.call=async(cmd,input)=>{if(cmd==='moveTitle')moves.push(input);if(cmd==='titleCheck')checks++;return original(cmd,input);};
 await run.engine.updateContent({name:'Synthetic',position:4,titles:['Start','Found A','Found B']});
 assert.deepEqual(moves,[{title:'Found A',position:1}]);assert.equal(checks,2);assert.equal(run.writes.length,1);
});

test('ambiguous later seasons still allow a new unique Season 1 catalog match',async()=>{
 const run=contentEngine({initialPins:['Keep','Found B','When Hope Calls - Season 2','Found A','When Hope Calls - Season 3']}),original=run.engine.adapter.call;
 run.engine.adapter.call=async(cmd,input)=>cmd==='search'&&input.title==='When Hope Calls'?{matchType:'season1',matches:[{title:'When Hope Calls - Season 1'}]}:original(cmd,input);
 await run.engine.updateContent({name:'Synthetic',position:4,titles:['WHC','Found A']});
 assert.equal(run.writes.length,1);assert.equal(run.engine.unresolved.length,0);assert.equal(run.pins()[0],'When Hope Calls - Season 1');
});

test('new workbook or worksheet reset clears prior logs, scope, results, and publish authorization',()=>{
 const engine=new Engine(fakeAdapter());
 Object.assign(engine,{logs:['Old workbook secret title'],runScope:'Column A: 5-10',entries:[{kind:'issue',carousel:'Old'}],statuses:{Old:'Saved'},progress:100,completed:1,staged:['Old draft']});
 engine.reset();
 assert.deepEqual(engine.logs,[]);assert.equal(engine.runScope,'All carousels');assert.deepEqual(engine.entries,[]);assert.deepEqual(engine.statuses,{});assert.equal(engine.progress,0);assert.equal(engine.completed,0);assert.equal(engine.staged,null);
});
test('starting a targeted run retains its own scope after clearing the previous report',async()=>{
 const engine=new Engine(fakeAdapter());engine.logs=['Previous workbook'];
 await engine.run(sheet,false,{scope:{mode:'one',name:'Romance'}});
 assert.equal(engine.runScope,'Carousel: Romance');assert.equal(engine.logs.includes('Previous workbook'),false);
});

test('duplicate display names use selected ASIN identity, preserve older edition, and save other matches despite a missing title',async()=>{
 let pins=['Example Book','Keep','Example Book','Found','Tail'];let keys=['old','keep','new','found','tail'];let saves=0,lookups=0;
 const adapter={async call(command,input){
  if(command==='pins')return {pins:pins.slice(),keys:keys.slice()};
  if(command==='search')return input.title==='Example Book'?{matches:[{title:'Example Book',asin:'B000000123',year:2025}],query:'Example Book',reason:'Most recent release year: 2025'}:{matches:[],reason:'No results'};
  if(command==='lookupCatalogIdentity'){lookups++;return {key:'new'};}
  if(command==='moveTitle'){const source=keys.indexOf(input.key);assert.ok(source>=0);pins.splice(input.position,0,pins.splice(source,1)[0]);keys.splice(input.position,0,keys.splice(source,1)[0]);}
  if(command==='titleCheck'){assert.deepEqual(input.targetKeys,['new','found']);assert.deepEqual(keys,['new','found','old','keep','tail']);return {ok:true,pins:pins.slice()};}
  if(command==='schedule')saves++;
  return {};
 }};
 const engine=new Engine(adapter);engine.open=engine.overview=engine.pause=async()=>{};engine.wait=async()=>({});
 await engine.updateContent({name:'Example',position:2,titles:['Example Book','Missing','Found']});
 assert.equal(lookups,1);assert.equal(saves,1);assert.equal(engine.statuses.Example,'Saved (partial)');
 assert.deepEqual(engine.entries.filter(e=>e.kind==='not_added').map(e=>e.title),['Missing']);
});
test('an appended title must be saved even when the old list was already its prefix',async()=>{
 const run=contentEngine({initialPins:['Found A','Found B','Keep','Tail','Other']});
 await run.engine.updateContent({name:'Synthetic',position:2,titles:['Found A','New Title']});
 assert.equal(run.writes.length,1);
});

test('all-carousel staging honors actual sheet positions and leaves extras in position gaps',async()=>{
 const adapter=fakeAdapter(),engine=new Engine(adapter);
 await engine.run({name:'Gapped sheet',rails:[{name:'Romance',position:3,titles:[]}]},false);
 assert.equal(engine.staged,null,'Romance already at position 3; preserve the extra rail in gap 2');
 assert.equal(adapter.calls.includes('moveRail'),false);
});
