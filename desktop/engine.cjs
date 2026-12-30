const { normalize } = require('./workbook.cjs');
const { selectRails, selectedOrder, railMoves, fullOrder } = require('./scope.cjs');
const reservedRail = 'Top 10 in the U.S.';
const aliases = { whc: 'When Hope Calls', iggyandmrkrik: 'Iggy and Mr. Kirk', acindereallachristmasball: 'A Cinderella Christmas Ball', watchmaker: 'Ainsley McGregor Mysteries: A Case for the Watchmaker', athousandtomorrows: 'Karen Kingsburys A Thousand Tomorrows' };
const skipContent = rail => rail.dynamic || !rail.titles.length || normalize(rail.name) === 'leavingsoon';
function resolveExisting(target, pins) {
  const canonical = aliases[normalize(target)] || target;
  const exact = pins.filter(pin => normalize(pin) === normalize(canonical));
  if (exact.length > 1) throw Error('Ambiguous pinned title: ' + target);
  if (exact.length === 1) return exact[0];
  if (/season\s*\d+/i.test(canonical)) return undefined;
  const seasons = pins.filter(pin => normalize(pin.replace(/[\s:,-]+season\s*\d+.*$/i, '')) === normalize(canonical));
  if (seasons.length === 1) return seasons[0];
  const first = seasons.filter(pin => normalize(pin) === normalize(canonical) + 'season1');
  if (first.length === 1) return first[0];
  if (first.length > 1) throw Error('Ambiguous pinned Season 1: ' + target);
  return undefined;
}
function preservesExtras(before, after, targets) {
  const counts = new Map();
  after.forEach(title => counts.set(title, (counts.get(title) || 0) + 1));
  for (const title of before) { counts.set(title, (counts.get(title) || 0) - 1); if (counts.get(title) < 0) return false; }
  return JSON.stringify(before.filter(t => !targets.includes(t))) === JSON.stringify(after.filter(t => !targets.includes(t)));
}
const sameOrder = (a, b) => a.length === b.length && a.every((name, i) => normalize(name) === normalize(b[i]));

class Engine {
  constructor(adapter, changed = () => {}) {
    this.adapter = adapter; this.changed = changed; this.busy = false; this.cancelled = false;
    this.logs = []; this.entries = []; this.activeCarousel = ''; this.phase = ''; this.statuses = {}; this.completed = 0; this.unresolved = []; this.staged = null; this.progress = 0; this.status = 'Select your weekly workbook';
  }
  emit() { this.changed(); }
  log(message) { this.logs.push(message); this.emit(); }
  reset() { this.logs = []; this.runScope = 'All carousels'; this.phase = ''; this.activeTitle = ''; this.positionIssue = false; this.entries = []; this.activeCarousel = ''; this.statuses = {}; this.completed = 0; this.unresolved = []; this.staged = null; this.progress = 0; this.emit(); }
  check() { if (this.cancelled) throw Error('Stopped. Saves already submitted to Amazon remain applied.'); }
  async pause(ms) { this.check(); await new Promise(resolve => setTimeout(resolve, ms)); this.check(); }
  async call(command, input = {}) { this.check(); return this.adapter.call(command, input); }
  async wait(flag, timeout = 30000) {
    const deadline = Date.now() + timeout;
    while (Date.now() < deadline) {
      this.check();
      try { const state = await this.call('state'); if (state[flag]) return state; } catch (error) { if (this.cancelled) throw error; }
      await this.pause(250);
    }
    throw Error(`Slate did not finish loading ${flag}. Check the browser and retry.`);
  }
  async stop() {
    this.cancelled = true; this.status = 'Stopping after current action'; this.emit();
    await this.adapter.call('cancel').catch(() => {});
  }
  verifyNames(rails, existing) {
    if (existing.filter(n => normalize(n) === normalize(reservedRail)).length !== 1 || normalize(existing[0]) !== normalize(reservedRail)) throw Error('Cannot verify Top 10 uniquely at position 1. No content has been changed.');
    return rails.filter(rail => {
      const count = existing.filter(n => normalize(n) === normalize(rail.name)).length;
      if (count === 1) return true;
      const status = count ? 'Skipped: ambiguous carousel' : 'Skipped: missing carousel';
      if (this.statuses[rail.name] !== status) {
        this.statuses[rail.name] = status;
        const reason = count ? 'Multiple existing carousels match this name. Carousel skipped; remaining carousels will continue.' : 'No existing carousel matches this name. Carousel skipped; remaining carousels will continue.';
        this.entries.push({ kind: 'issue', carousel: rail.name, position: rail.position, reason }); this.log(`${rail.name}: ${reason}`);
      }
      return false;
    });
  }
  async availableRails(rails) {
    const snapshot = await this.call('overviewSnapshot', { names: [reservedRail, ...rails.map(r => r.name)] });
    return this.verifyNames(rails, snapshot.order);
  }
  async recoverCarousel(rail, error) {
    this.check();
    const uncertain = ['publish', 'schedule', 'verify saved'].includes(this.phase);
    const completed = this.phase === 'complete';
    this.statuses[rail.name] = completed ? 'Saved; follow-up issue' : (uncertain ? 'Save not verified' : 'Not saved: error');
    const reason = `${error.message} ${completed ? 'Content was saved and verified; returning to a fresh Overview.' : (uncertain ? 'Save outcome not verified; it will not be resubmitted.' : 'This carousel was not saved.')} Continuing with remaining carousels.`;
    this.entries.push({ kind: 'issue', carousel: rail.name, position: rail.position, title: this.activeTitle || '', reason }); this.log(`${rail.name}: ${reason}`);
    // Reload before the next rail, never carrying a failed drag or draft forward.
    if (!this.adapter.freshOverview) throw Error('Cannot safely discard the failed carousel draft. Stopped before further changes.');
    await this.adapter.freshOverview(); await this.wait('overview');
    const state = await this.call('state');
    if (state.dialog) throw Error('Unable to recover a clean Overview. Stopped before further changes.');
    this.phase = '';
  }
  async open(rail, prepared = false) {
    await this.wait('overview');
    if (!prepared) await this.call('overviewSnapshot', { names: [reservedRail, rail.name] }); await this.call('open', { name: rail.name });
    const state = await this.call('waitEditor', { name: rail.name });
    if (normalize(state.editorName) !== normalize(rail.name)) throw Error(`Opened ${state.editorName}, expected ${rail.name}.`);
    await this.call('resume');
  }
  async overview() {
    if ((await this.call('state')).dialog) throw Error('A Slate dialog is still open. Finish or cancel it before retrying.');
    const state = await this.wait('navigationReady', 60000);
    if (state.overview) return;
    await this.call('overview'); await this.wait('overview');
  }
  async unresolvedTitle(rail, title, detail = '') {
    const message = `${rail.name}: skipped title ${title}${detail ? ' (' + detail + ')' : ''}; continuing with other titles in this carousel.`;
    this.unresolved.push(message); this.log(message);
    this.entries.push({ kind: 'not_added', position: rail.position, carousel: rail.name, title, reason: detail || 'No unique match' });
    try { await this.call('clearSearch'); } catch { this.check(); }
  }
  async updateContent(rail) {
    this.phase = 'open'; this.activeTitle = '';
    const orderBefore = this.preservePositions ? (await this.call('overviewSnapshot', { names: [reservedRail, rail.name] })).order : null;
    const savePosition = orderBefore ? orderBefore.findIndex(n => normalize(n) === normalize(rail.name)) + 1 : rail.position;
    if (!Number.isInteger(savePosition) || savePosition < 2 || savePosition > 1000) throw Error('Position 1 is reserved for Top 10; use a valid carousel position from 2 to 1000.');
    this.statuses[rail.name] = 'Checking'; this.emit(); await this.open(rail, !!orderBefore);
    const snapshot = await this.call('pins'), before = snapshot.pins, targets = [], additions = [];
    const beforeKeys = Array.isArray(snapshot.keys) && snapshot.keys.length===before.length && snapshot.keys.every(Boolean) && new Set(snapshot.keys).size===before.length ? snapshot.keys : null;
    let workingKeys=beforeKeys?.slice(); const targetKeys=[], additionKeys=[];
    let working = before.slice(); const warningStart = this.unresolved.length;
    for (const title of rail.titles) {
      let existing, existingProblem = "";
      try { existing = resolveExisting(title, working); }
      catch (error) { existingProblem = error.message; }
      if (existing) {
        if (targets.includes(existing)) { await this.unresolvedTitle(rail, title, 'duplicates an already matched title'); continue; }
        targets.push(existing); if(workingKeys)targetKeys.push(workingKeys[working.indexOf(existing)]);
        if (normalize(existing) !== normalize(title)) this.log(`${rail.name}: ${title} -> ${existing}`);
      } else {
        let result;
        try { result = await this.call('search', { title: aliases[normalize(title)] || title }); }
        catch (error) { this.check(); await this.unresolvedTitle(rail, title, error.message); continue; }
        if (result.matches.length !== 1) {
          await this.unresolvedTitle(rail, title, [existingProblem, result.reason || 'no unique catalog match'].filter(Boolean).join('; ')); continue;
        }
        const match = result.matches[0].title;
        const record = result.matches[0];
        if (result.query) {
          this.entries.push({kind:'selection',position:rail.position,carousel:rail.name,title,resolved:match,query:result.query,year:record.year||'',asin:record.asin||'',reason:result.reason||result.matchType});
          this.log(`${rail.name}: catalog selected ${match}${record.year ? ' ('+record.year+')' : ''} using “${result.query}” — ${result.reason||result.matchType}.`);
        }
        const pinned=working.map((name,index)=>({name,index})).filter(pin=>normalize(pin.name)===normalize(match));
        let selectedKey='';
        if(pinned.length>1){
          try {
            if(!workingKeys)throw Error('Pinned catalog identities are unavailable');
            const identity=await this.call('lookupCatalogIdentity',{asin:record.asin});
            selectedKey=identity.key;
            if(!selectedKey)throw Error('Catalog did not identify the selected ASIN');
          } catch(error){this.check();await this.unresolvedTitle(rail,title,error.message);continue;}
        }
        const resolvedIndex=selectedKey ? workingKeys.indexOf(selectedKey) : pinned.length===1 ? pinned[0].index : -1;
        if(resolvedIndex>=0){
          const resolved=working[resolvedIndex];
          if(workingKeys ? targetKeys.includes(workingKeys[resolvedIndex]) : targets.includes(resolved)){await this.unresolvedTitle(rail,title,'duplicates an already matched title');continue;}
          targets.push(resolved);if(workingKeys)targetKeys.push(workingKeys[resolvedIndex]);continue;
        }
        if (targets.includes(match)) { await this.unresolvedTitle(rail, title, 'duplicates an already matched title'); continue; }
        try { await this.call('choose', { title: match, ...(record.asin ? {asin:record.asin} : {}) }); }
        catch (error) {
          this.check();
          const observed = (await this.call('pins')).pins;
          if (JSON.stringify(observed) === JSON.stringify(working)) { await this.unresolvedTitle(rail, title, error.message); continue; }
          if (JSON.stringify(observed) !== JSON.stringify([...working, match])) throw Error(`${rail.name}: uncertain title addition; no carousel was saved.`);
        }
        const observedSnapshot=await this.call('pins'), observed = observedSnapshot.pins;
        if (JSON.stringify(observed) !== JSON.stringify([...working, match])) throw Error(`${rail.name}: added title inventory did not verify; no carousel was saved.`);
        if(workingKeys){
          const keys=observedSnapshot.keys;
          if(!Array.isArray(keys)||JSON.stringify(keys.slice(0,-1))!==JSON.stringify(workingKeys)||!keys.at(-1)||workingKeys.includes(keys.at(-1))||(selectedKey&&keys.at(-1)!==selectedKey))throw Error('Added catalog identity did not verify; no carousel was saved.');
          workingKeys=keys;targetKeys.push(keys.at(-1));additionKeys.push(keys.at(-1));
        }
        working = observed; targets.push(match); additions.push(match);
        this.log(`${rail.name}: added ${match}.`);
        if (result.matchType === 'season1') {
          this.entries.push({ kind: 'season1', position: rail.position, carousel: rail.name, title, resolved: match });
          this.log(`${rail.name}: Season 1 fallback ${title} -> ${match}.`);
        }
      }
    }
    const partial = this.unresolved.length > warningStart;
    if (!targets.length) {
      this.statuses[rail.name] = 'No matched titles'; this.log(`${rail.name}: no titles matched; carousel unchanged.`);
      await this.call('clearSearch'); await this.overview(); return;
    }
    if (!additions.length && JSON.stringify(before.slice(0, targets.length)) === JSON.stringify(targets) && (!beforeKeys || JSON.stringify(beforeKeys.slice(0,targetKeys.length))===JSON.stringify(targetKeys))) {
      this.statuses[rail.name] = partial ? 'Correct (partial)' : 'Already correct'; this.log(`${rail.name}: matched titles already correct${partial ? '; unresolved titles reported' : ''}.`);
      await this.call('clearSearch'); await this.overview(); return;
    }
    if (new Set(beforeKeys ? targetKeys : targets.map(normalize)).size !== targets.length) throw Error(`Two workbook titles resolve to the same catalog title on ${rail.name}.`);
    this.statuses[rail.name] = 'Updating'; this.emit();
    await this.call('clearSearch');
    this.phase = 'reorder';
    for (const [position, title] of targets.entries()) {
      const source = workingKeys ? workingKeys.indexOf(targetKeys[position]) : working.indexOf(title);
      if (source < 0) throw Error('Target title disappeared before reordering.');
      if (source === position) continue;
      this.activeTitle = title;
      await this.call('moveTitle', { title, position, ...(workingKeys?{key:targetKeys[position]}:{}) });
      working.splice(position, 0, working.splice(source, 1)[0]);
      if(workingKeys)workingKeys.splice(position,0,workingKeys.splice(source,1)[0]);
    }
    const validation = { before, targets, additions, ...(beforeKeys?{beforeKeys,targetKeys,additionKeys}:{}) };
    const checked = await this.call('titleCheck', validation);
    if (!checked.ok) throw Error(`${rail.name}: ${checked.detail}. No carousel was saved.`);
    if (checked.pins.length < 5) {
      this.statuses[rail.name] = 'Too few titles'; this.log(`${rail.name}: fewer than five total titles; carousel not saved.`);
      this.entries.push({ kind: 'issue', carousel: rail.name, reason: 'Fewer than five total titles; carousel not saved.' });
      await this.overview(); return;
    }
    this.phase = 'publish'; await this.call('publishCarousel'); await this.wait('dialog');
    this.phase = 'schedule'; await this.call('schedule', { position: savePosition });
    await this.wait('navigationReady', 60000); await this.pause(800); await this.overview(); await this.open(rail);
    this.phase = 'verify saved'; const saved = await this.call('titleCheck', validation);
    if (!saved.ok) throw Error(`Saved titles did not verify on ${rail.name}: ${saved.detail}. Check Slate.`);
    this.completed++; this.statuses[rail.name] = partial ? 'Saved (partial)' : 'Saved'; this.log(`${rail.name}: saved and verified ${targets.length}/${rail.titles.length} matched titles (storefront position ${savePosition}, Column A ${rail.position}); all existing titles preserved.`);
    this.phase = 'complete'; await this.overview();
    if (orderBefore && !sameOrder((await this.call('overviewSnapshot', { names: [reservedRail, rail.name], minimumRows: orderBefore.length })).order, orderBefore)) { this.positionIssue = true; throw Error('Content saved, but storefront order changed during the targeted update. Review it before publishing.'); }
  }
  async applyOrder(order, expected, names) {
    for (const move of railMoves(order, expected, names)) {
      const source=order.findIndex(n=>normalize(n)===normalize(move.name));
      const predicted=order.slice(); [predicted[source],predicted[move.position]]=[predicted[move.position],predicted[source]];
      order=(await this.call('moveRail',move)).order;
      if(!sameOrder(order,predicted)) throw Error('Carousel inventory/order changed during reordering. Nothing was published.');
    }
    if(!sameOrder(order,expected)) throw Error('Complete carousel order did not verify.');
    return expected;
  }
  async stage(target) {
    const order=(await this.call('order')).order;
    const expected=fullOrder(order,target);
    await this.applyOrder(order,expected,target.slice(1));
    this.log('Complete storefront order verified; extra rails preserved.');
    return expected;
  }
  async stageSelected(rails) {
    const order=(await this.call('order')).order;
    return this.applyOrder(order,selectedOrder(order,rails),rails.map(r=>r.name));
  }
  async run(sheet, full, options = {}) {
    if (this.busy) throw Error('An update is already running.');
    const selected = selectRails(sheet.rails, options.scope);
    const targeted = options.scope && options.scope.mode !== 'all';
    this.preservePositions = !!targeted && full && options.moveSelected === false;
    const runScope = targeted ? (options.scope.mode === 'one' ? `Carousel: ${selected[0].name}` : `Column A: ${options.scope.positions}`) : 'All carousels';
    this.busy = true; this.cancelled = false; this.reset(); this.runScope = runScope;
    for (const rail of sheet.rails) if (!selected.includes(rail)) this.statuses[rail.name] = 'Not selected';
    try {
      await this.call('resume');
      if (this.adapter.freshOverview) await this.adapter.freshOverview();
      await this.overview();
      const available = await this.availableRails(selected);
      if (full) for (const [index, rail] of selected.entries()) {
        this.check(); this.activeCarousel = rail.name; this.status = `${index + 1}/${selected.length}: ${rail.name}`; this.emit();
        if (!available.includes(rail)) { /* Recorded missing/ambiguous rail; leave it untouched. */ }
        else if (skipContent(rail)) { this.statuses[rail.name] = 'Order only'; this.log(`${rail.name}: content skipped.`); }
        else { try { await this.updateContent(rail); } catch (error) { await this.recoverCarousel(rail, error); } }
        this.progress = (index + 1) / selected.length * 85; this.emit();
      }
      await this.overview(); const remaining = await this.availableRails(available);
      let target;
      if (this.preservePositions) { target = null; this.staged = null; }
      else {
        target = await this.stageSelected(remaining);
        this.staged = (await this.call('state')).publishEnabled ? target : null;
      }
      this.progress = 100; this.status = this.preservePositions ? (this.positionIssue ? 'Selected content complete - review changed storefront order' : 'Selected content updates complete - storefront order preserved') : (this.staged ? 'Order verified - ready to publish' : 'Complete - order already matches');
      const issues = this.entries.filter(e => e.kind === 'issue').length;
      if (issues) this.status += ` - ${issues} carousel issues`;
      if (this.unresolved.length) this.status += ` - ${this.unresolved.length} unresolved`;
      this.log(this.staged ? 'Click Publish Order to apply the verified draft.' : (this.positionIssue ? 'Storefront order changed unexpectedly; review the report.' : 'No storefront order changes needed.'));
    } catch (error) { this.staged = null; this.status = this.cancelled ? 'Stopped' : 'Needs attention'; this.entries.push({ kind: 'issue', carousel: this.activeCarousel || 'Run', reason: error.message }); this.log(error.message); throw error; }
    finally { this.busy = false; this.emit(); }
  }
  async publish() {
    if (this.busy || !this.staged) throw Error('Run the update before publishing.');
    const target = this.staged.slice(); this.busy = true; this.cancelled = false; this.emit();
    try {
      const expected = (await this.call('order')).order;
      if (!sameOrder(expected, target)) throw Error('Order changed since verification. Run the update again.');
      this.staged = null;
      this.status = 'Publishing - waiting for Slate confirmation'; this.emit();
      await this.call('publishStorefront');
      let verified = false, lastError;
      for (let attempt = 0; attempt < 3; attempt++) {
        if (attempt) await this.pause(this.adapter.verificationPause ?? 3000);
        await this.adapter.reload(); await this.wait('overview');
        try { await this.call('verifySavedOrder', { expected }); verified = true; break; }
        catch (error) { this.check(); lastError = error; this.log(`Publish verification observation ${attempt + 1}: ${error.message}`); }
      }
      if (!verified) throw Error(`${lastError.message}. No second publish was submitted.`);
      this.status = 'Published and verified'; this.log('Published storefront order verified after reload.');
    } catch (error) { this.status = 'Needs attention'; this.entries.push({ kind: 'issue', carousel: 'Storefront order', reason: error.message }); this.log(error.message); throw error; }
    finally { this.staged = null; this.busy = false; this.emit(); }
  }
}
module.exports = { Engine, reservedRail, resolveExisting, preservesExtras, sameOrder, skipContent };
