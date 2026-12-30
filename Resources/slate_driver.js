(() => {
  'use strict';
  const norm = text => String(text || '').normalize('NFC').toLowerCase().replace(/[^\p{L}\p{N}]/gu, '');
  const text = el => (el?.innerText || el?.textContent || '').trim();
  const visible = el => !!el && el.getClientRects().length > 0 && getComputedStyle(el).visibility !== 'hidden';
  const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
  const check = () => { if (window.ACUCancelled) throw Error('Stopped by operator.'); };
  const wait = async (fn, timeout = 15000) => {
    const deadline = Date.now() + timeout;
    while (Date.now() < deadline) {
      check();
      const value = fn();
      if (value) return value;
      await sleep(120);
    }
    throw Error('Slate did not reach the expected page state.');
  };
  const hasLabel = (el, name) => [text(el), el.getAttribute('aria-label'), el.value].some(value => String(value || '').replace(/\s+/g, ' ').trim() === name);
  const button = (scope, name) => Array.from(scope.querySelectorAll('button,a,[role="button"],input[type="button"],input[type="submit"]')).find(el => visible(el) && hasLabel(el, name) && !el.disabled && el.getAttribute('aria-disabled') !== 'true');
  const overviewControl = () => Array.from(document.querySelectorAll('a,button,[role="button"]')).find(el => visible(el) && hasLabel(el, 'Overview'));
  const click = el => {
    if (!el || el.disabled) throw Error('The expected Slate control is unavailable.');
    el.scrollIntoView({ block: 'center', inline: 'nearest' });
    el.click();
  };
  const sections = () => Array.from(document.querySelectorAll('.carousel-section.title-pinnings,.carousel-section.title-collection')).filter(visible);
  const section = () => {
    const matches = sections();
    if (matches.length !== 1) throw Error('Cannot identify one safe Title pinnings / Title collection section.');
    return matches[0];
  };
  const rows = () => Array.from(section().querySelectorAll('.title-pinning-draggable'));
  const rowTitle = el => {
    // Read the rendered row: detached clones expose hidden textContent and status
    // decorations. Neither availability warnings nor controls identify a title.
    const rendered = el.innerText;
    if (typeof rendered !== 'string' || !rendered.trim()) throw Error('Cannot read the rendered pinned title. No carousel was saved.');
    const value = rendered.replace(/\s+/g, ' ').trim();
    const ordinalNode = Array.from(el.querySelectorAll('*')).find(child => visible(child) && !child.children.length && /^\d+$/.test(text(child)) && value.startsWith(text(child)));
    const ordinal = ordinalNode ? text(ordinalNode) : '';
    if (!ordinal) throw Error('Cannot identify the pinned-title ordinal. No carousel was saved.');
    // CSS spacing is not a text separator: real Slate can render "8Title".
    // Remove exactly the row ordinal, preserving titles that begin with digits.
    return value.slice(ordinal.length).trim()
      .replace(/\s*Note:\s*This title is currently out of window for this territory\.\s*/gi, ' ')
      .replace(/\s*Remove\s*$/, '').trim();
  };
  const pins = () => rows().map(rowTitle);
  const rowKey = row => {
    const handle = row.matches('[data-rbd-draggable-id],[data-rbd-drag-handle-draggable-id]') ? row : row.querySelector('[data-rbd-draggable-id],[data-rbd-drag-handle-draggable-id],[data-rfd-drag-handle-draggable-id]');
    const raw = row.getAttribute('data-catalog-key') || handle?.getAttribute('data-rbd-draggable-id') || handle?.getAttribute('data-rbd-drag-handle-draggable-id') || handle?.getAttribute('data-rfd-drag-handle-draggable-id') || '';
    return raw.match(/amzn1\.dv\.gti\.[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i)?.[0] || raw;
  };
  const pinKeys = () => rows().map(rowKey);
  if (!window.ACUInputGuard) {
    const guard = event => {
      if (!window.ACUTitleMove || (event.type === 'click' && event.detail === 0)) return;
      event.preventDefault(); event.stopImmediatePropagation();
    };
    for (const type of ['pointerdown', 'mousedown', 'click', 'wheel', 'touchstart']) document.addEventListener(type, guard, { capture: true, passive: false });
    window.ACUInputGuard = true;
  }
  const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
  const listDifference = (expected, current) => {
    const index = expected.findIndex((title, i) => current[i] !== title);
    const slot = index >= 0 ? index : Math.min(expected.length, current.length);
    return `Expected ${expected.length} rows, found ${current.length}; first difference at slot ${slot + 1}: expected "${expected[slot] ?? '(end of list)'}", found "${current[slot] ?? '(end of list)'}"`;
  };
  const settledPins = async () => {
    let previous = pins(), since = Date.now();
    await wait(() => {
      const current = pins();
      if (!same(current, previous)) { previous = current; since = Date.now(); }
      return Date.now() - since >= 600;
    }, 8000);
    return previous;
  };
  const titleCheck = async ({ before, targets, additions = [], beforeKeys, targetKeys, additionKeys = [] }) => {
    const current = await settledPins();
    const counts = values => values.reduce((map, value) => map.set(value, (map.get(value) || 0) + 1), new Map());
    const expectedCounts = counts(before.concat(additions)), actualCounts = counts(current);
    const missing = [], unexpected = [];
    for (const [title, count] of expectedCounts) if ((actualCounts.get(title) || 0) < count) missing.push(title);
    for (const [title, count] of actualCounts) if ((expectedCounts.get(title) || 0) < count) unexpected.push(title);
    const extras = values => values.filter(title => !targets.includes(title));
    const wantedExtras = extras(before), actualExtras = extras(current);
    const mismatch = wantedExtras.findIndex((title, i) => actualExtras[i] !== title);
    const problems = [];
    const slot = targets.findIndex((title, i) => current[i] !== title);
    if (slot >= 0) problems.push(`slot ${slot + 1}: expected "${targets[slot]}", found "${current[slot] || '(empty)'}"`);
    if (missing.length) problems.push('missing titles/copies: ' + missing.join('; '));
    if (unexpected.length) problems.push('unexpected titles/copies: ' + unexpected.join('; '));
    if (mismatch >= 0) problems.push(`remaining title ${mismatch + 1}: expected "${wantedExtras[mismatch]}", found "${actualExtras[mismatch] || '(empty)'}"`);
    if (beforeKeys) {
      const keys = pinKeys(), expectedKeys = beforeKeys.concat(additionKeys);
      if (keys.some(key=>!key) || new Set(keys).size!==keys.length || !same([...keys].sort(), [...expectedKeys].sort())) problems.push('Complete catalog identity inventory did not verify');
      if (!same(keys.slice(0,targetKeys.length),targetKeys)) problems.push('Selected catalog edition order did not verify');
      if (!same(beforeKeys.filter(k=>!targetKeys.includes(k)),keys.filter(k=>!targetKeys.includes(k)))) problems.push('Remaining catalog edition order did not verify');
    }
    return { ok: problems.length === 0, detail: problems.join('. '), pins: current, keys: pinKeys() };
  };
  const railRows = () => Array.from(document.querySelectorAll('.storefront-carousel'));
  const order = () => railRows().map(el => {
    const header = el.querySelector('.storefront-carousel-header');
    const copy = header.cloneNode(true);
    copy.querySelectorAll('button,.storefront-carousel-action-bar,style').forEach(child => child.remove());
    return text(copy).replace(/^\d+\s*:\s*/, '').trim();
  });
  const setValue = (input, value) => {
    if (!input) throw Error('The expected search/position field is unavailable.');
    const prototype = input.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
    Object.getOwnPropertyDescriptor(prototype, 'value').set.call(input, value);
    input.dispatchEvent(new Event('input', { bubbles: true }));
    input.dispatchEvent(new Event('change', { bubbles: true }));
  };
  const editorName = () => {
    const crumbs = text(document.querySelector('nav[aria-label="breadcrumb"]')).replace(/^Overview\s*>?\s*/, '');
    return crumbs.trim();
  };
  const state = () => ({
    documentID: window.ACUDocumentID ||= String(Date.now()) + Math.random(),
    host: location.hostname,
    url: location.href,
    overview: railRows().length > 0,
    editor: sections().length === 1,
    editorName: editorName(),
    navigationReady: !Array.from(document.querySelectorAll('[role="dialog"],.modal')).some(visible) && (railRows().length > 0 || !!overviewControl()),
    hasOverviewLink: !!overviewControl(),
    dialog: !!Array.from(document.querySelectorAll('[role="dialog"],.modal')).find(visible),
    order: railRows().length ? order() : [],
    dragAnnouncement: Array.from(document.querySelectorAll('[id^="rbd-announcement-"],[id^="rfd-announcement-"]')).map(text).join(' '),
    publishEnabled: !!button(document, 'Publish changes')
  });
  const waitEditor = async ({ name }) => {
    let latest;
    try {
      await wait(() => { latest = state(); return !latest.overview && latest.editor && norm(latest.editorName) === norm(name); }, 30000);
      await settledPins();
      latest = state();
      if (!latest.overview && latest.editor && norm(latest.editorName) === norm(name)) return latest;
    } catch { check(); }
    throw Error('Editor did not finish loading for ' + name + '; visible editor: ' + (latest?.editorName || '(not ready)') + '. No carousel was saved.');
  };
  const overviewSnapshot = async ({ names = [], minimumRows = 0 } = {}) => {
    if (!Number.isSafeInteger(minimumRows) || minimumRows < 0) throw Error('Invalid expected carousel count.');
    try {
      await wait(() => {
        const current = order(), counts = new Map();
        for (const name of current) counts.set(norm(name), (counts.get(norm(name)) || 0) + 1);
        return current.length > 0 && current.length >= minimumRows && names.every(name => counts.get(norm(name)) === 1);
      }, 5000);
    } catch { check(); }
    let last = order(), since = Date.now();
    await wait(() => { const current = order(); if (!same(current, last)) { last = current; since = Date.now(); } return current.length > 0 && Date.now() - since >= 700; }, 10000);
    if (last.length < minimumRows) throw Error('Incomplete storefront list: expected at least ' + minimumRows + ' rows, found ' + last.length + '.');
    return { order: last };
  };
  const verifySavedOrder = async ({ expected }) => {
    let since = Date.now();
    try {
      await wait(() => {
        const current = order();
        if (!same(current.map(norm), expected.map(norm))) { since = Date.now(); return false; }
        return Date.now() - since >= 600;
      }, 5000);
    } catch { check(); throw Error('Saved storefront order mismatch. ' + listDifference(expected, order())); }
    return { order: order() };
  };
  const publishStorefront = async () => {
    const successNodes = () => Array.from(document.querySelectorAll('*')).filter(el => visible(el) && text(el).length < 200 && /successfully\s+re[- ]?ordered\s+carousels/i.test(text(el)) && !Array.from(el.children).some(child => /successfully\s+re[- ]?ordered\s+carousels/i.test(text(child))));
    let acknowledged = false;
    const observer = new MutationObserver(records => {
      acknowledged ||= successNodes().some(el => records.some(record => el === record.target || el.contains(record.target) || Array.from(record.addedNodes).some(node => node === el || node.contains?.(el))));
    });
    observer.observe(document.body, { subtree: true, childList: true, characterData: true });
    try {
      click(button(document, 'Publish changes'));
      try { await wait(() => acknowledged, 90000); }
      catch { check(); throw Error('Slate did not confirm the publish request. Its outcome is unknown; no second publish or automatic reload was attempted.'); }
      return { submitted: true, acknowledged: true };
    } finally { observer.disconnect(); }
  };
  const candidates = () => {
    const scope = section().querySelector('.title-search');
    if (!scope) throw Error('Title search is not available in the safe section.');
    return Array.from(scope.querySelectorAll('[data-testid="title-search-result"],.title-search-result-option')).filter(visible).map(el=>{
      const title=text(el.querySelector('.title-search-result-option-title-name'));
      const detail=text(el.querySelector('.title-search-result-option-metadata'));
      const year=detail.match(/(?:^|[•\s])((?:18|19|20|21)\d{2})(?=$|[•\s])/);
      return {el,title,detail,asin:el.getAttribute('data-asin')||'',year:year?Number(year[1]):null};
    }).filter(r=>r.title);
  };
  const search = async ({ title }) => {
    const input = section().querySelector('input.title-search-input');
    if (!input || !globalThis.ACUCatalog) throw Error('Title search policy is unavailable.');
    const attempts=[];
    for(const query of globalThis.ACUCatalog.queries(title)) {
      setValue(input, query);
      await sleep(1000); check();
      let found=candidates(), last=JSON.stringify(found.map(({title,asin,year})=>({title,asin,year}))), since=Date.now();
      const deadline=Date.now()+7000;
      while(Date.now()<deadline){
        check();
        const current=candidates(), signature=JSON.stringify(current.map(({title,asin,year})=>({title,asin,year})));
        if(signature!==last){last=signature;since=Date.now();}
        found=current;
        const panel=section().querySelector('[data-testid="title-search-results"],.title-search-select');
        if(Date.now()-since>=500 && (found.length || /no (?:matching )?(?:titles|results)|not found/i.test(text(panel))))break;
        await sleep(150);
      }
      attempts.push({query,count:found.length});
      if(!found.length)continue;
      const result=globalThis.ACUCatalog.select(title,found.map(({el,...record})=>record));
      return {...result,query,attempts};
    }
    return {matches:[],reason:'No catalog results after all search fallbacks',attempts};
  };
  const choose = async ({ title, asin = '' }) => {
    const matches = candidates().filter(r => asin ? r.asin===asin : norm(r.title)===norm(title));
    if (matches.length !== 1 || norm(matches[0].title)!==norm(title)) throw Error('The selected catalog result is no longer unique: ' + title);
    const before=pins();
    click(matches[0].el);
    await wait(()=>pins().length>before.length || section().querySelector('input.title-search-input')?.value==='');
    const current=await settledPins();
    return {pins:current,alreadyPresent:same(current,before)};
  };
  const prepareTitleMove = ({ title, position, key = '' }) => {
    const current = rows(), matching=current.filter(el=>key ? rowKey(el)===key : rowTitle(el)===title);
    if(matching.length!==1) throw Error('Cannot identify one pinned catalog edition: '+title);
    const source = current.indexOf(matching[0]);
    if(rowTitle(matching[0])!==title)throw Error('Pinned catalog identity has an unexpected display name.');
    if (source < 0 || !Number.isInteger(position) || position < 0 || position >= current.length) throw Error('Pinned title or target position is unavailable.');
    const row = current[source];
    if (source === position) { window.ACUTitleMove = null; return { source, position }; }
    const handleSelector = '[data-rbd-drag-handle-draggable-id],[data-rfd-drag-handle-draggable-id]';
    const handle = row.matches(handleSelector) ? row : row.querySelector(handleSelector) || (row.matches('[role="button"][tabindex]') ? row : null);
    if (!handle || hasLabel(handle, 'Remove')) throw Error('Cannot identify a safe title drag handle. No carousel was saved.');
    row.scrollIntoView({ block: 'center' }); handle.focus({ preventScroll: true });
    if (source !== position && document.activeElement !== handle) throw Error('Cannot focus the title drag handle. No carousel was saved.');
    const expected = current.map(rowTitle);
    expected.splice(position, 0, expected.splice(source, 1)[0]);
    const expectedKeys = current.map(rowKey);
    expectedKeys.splice(position,0,expectedKeys.splice(source,1)[0]);
    window.ACUTitleMove = { title, key, position, expected, expectedKeys, handle, handleId: handle.getAttribute('data-rbd-drag-handle-draggable-id') || handle.getAttribute('data-rfd-drag-handle-draggable-id') };
    return { source, position };
  };
  const titleKeyTarget = () => {
    const move = window.ACUTitleMove, active = document.activeElement;
    if (!move || !active || hasLabel(active, 'Remove') || hasLabel(active, 'Delete')) return { safe: false };
    const id = active.getAttribute('data-rbd-drag-handle-draggable-id') || active.getAttribute('data-rfd-drag-handle-draggable-id');
    // React may replace the handle while lifting; accept only the same draggable ID, never a child Remove control.
    if (move.handleId && id === move.handleId) move.handle = active;
    return { safe: move.handle.isConnected && active === move.handle };
  };
  const titleDragState = () => {
    titleKeyTarget();
    const move = window.ACUTitleMove;
    if (!move) throw Error('No title move is active.');
    return { index: move.key ? pinKeys().indexOf(move.key) : pins().indexOf(move.title), top: move.handle.getBoundingClientRect().top,
      announcement: Array.from(document.querySelectorAll('[id^="rbd-announcement-"],[id^="rfd-announcement-"]')).map(text).join(' ') };
  };
  const waitTitleStep = async ({ previous, position }) => {
    await wait(() => {
      const now = titleDragState();
      if (/cancelled/i.test(now.announcement)) throw Error('Slate cancelled the title drag. No carousel was saved.');
      const destination = now.announcement.match(/(?:to|in) position\s+(\d+)\s*$/i);
      // Scrolling and animation are not evidence that an arrow moved an item.
      return now.announcement !== previous.announcement && destination && Number(destination[1]) === position + 1;
    }, 3000);
    // React drag sensors reject movement while the previous step is animating.
    await sleep(300); check();
    return titleDragState();
  };
  const readyTitleDrop = async () => {
    let previous='',since=Date.now();
    await wait(()=>{
      if(!titleKeyTarget().safe)throw Error('Focus left the title drag handle before drop.');
      const handle=window.ACUTitleMove.handle,rect=handle.getBoundingClientRect(),scroll=[];
      for(let el=handle.parentElement;el;el=el.parentElement)scroll.push(el.scrollTop,el.scrollLeft);
      const current=JSON.stringify([Math.round(rect.top*10),Math.round(rect.left*10),...scroll]);
      if(current!==previous){previous=current;since=Date.now();}
      return Date.now()-since>=450;
    },8000);
    return {ready:true};
  };
  const verifyTitleMove = async ({ title, position }) => {
    const {expected, expectedKeys, handle} = window.ACUTitleMove;
    // A clipped WebKit drop animation can miss transitionend. A real scroll is
    // the library's supported way to finish the animation; never fake a drop
    // event or alter the DOM order. The complete inventory check still gates saves.
    await sleep(700); check();
    if(!same(pins(),expected) || !same(pinKeys(),expectedKeys)){
      for(let el=handle.parentElement;el;el=el.parentElement){
        if(el.scrollHeight>el.clientHeight+1)el.scrollTop+=el.scrollTop>0?-1:1;
      }
      window.scrollBy(0,window.scrollY>0?-1:1);
    }
    try { await wait(() => same(pins(), expected) && same(pinKeys(),expectedKeys), 8000); }
    catch {
      check();
      throw Error('Complete list did not verify after moving ' + title + ' to slot ' + (position + 1) + '. ' + listDifference(expected, pins()) + '. Slate drag message: ' + titleDragState().announcement + '. No carousel was saved.');
    }
    const current = await settledPins();
    if (!same(current, expected) || !same(pinKeys(), expectedKeys)) throw Error('Title list changed after the drop settled. ' + listDifference(expected, current) + '. No carousel was saved.');
    window.ACUTitleMove = null;
    return { pins: current };
  };
  const dialog = () => Array.from(document.querySelectorAll('[role="dialog"],.modal')).find(el => visible(el) && text(el).includes('Schedule carousel'));
  const schedule = async ({ position }) => {
    const modal = dialog();
    if (!modal) throw Error('Schedule carousel dialog was not found.');
    const radios = Array.from(modal.querySelectorAll('input[type="radio"]'));
    if (radios.length !== 4 || !radios[0].checked || !radios[2].checked) throw Error('Scheduling dates are not both open-ended. Check the dialog manually.');
    const fields = Array.from(modal.querySelectorAll('input[type="number"]')).filter(el => !el.disabled);
    if (fields.length !== 1 || !Number.isInteger(position) || position < 2 || position > 1000) throw Error('Cannot identify one valid Position field.');
    setValue(fields[0], String(position));
    if (Number(fields[0].value) !== position) throw Error('Position did not verify.');
    click(button(modal, 'Schedule'));
    return { submitted: true };
  };
  const catalogLookup = async ({ asin }) => {
    if(!/^B[A-Z0-9]{9}$/.test(asin))throw Error('Invalid catalog ASIN.');
    const input=await wait(()=>document.querySelector('input[placeholder="Search for..."]'),30000);
    const previous=location.href;
    setValue(input,asin);
    for(const type of ['keydown','keypress','keyup'])input.dispatchEvent(new KeyboardEvent(type,{key:'Enter',code:'Enter',keyCode:13,charCode:type==='keypress'?13:0,which:13,bubbles:true,cancelable:true}));
    await wait(()=>location.href!==previous && input.value==='',15000);
    let last='',since=Date.now(), found=[];
    await wait(()=>{
      found=Array.from(document.querySelectorAll('table tbody tr')).map(row=>({title:text(row.querySelector('td')),key:text(row).match(/amzn1\.dv\.gti\.[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i)?.[0]})).filter(row=>row.key);
      const signature=JSON.stringify(found);if(signature!==last){last=signature;since=Date.now();}
      return found.length===1 && Date.now()-since>=800;
    },20000);
    return {...found[0],asin};
  };
  const renderedCatalogIdentity = ({asin}) => {
    const found=candidates().filter(r=>r.asin===asin),key=found.length===1 ? found[0].el.getAttribute('data-catalog-key') : '';
    if(!key)throw Error('No rendered fixture catalog identity.');
    return {key,asin};
  };
  window.ACU = {
    state, waitEditor, overviewSnapshot, verifySavedOrder, titleCheck, endTitleMove: () => { window.ACUTitleMove = null; return {}; }, order: () => ({ order: order() }), pins: async () => ({ pins: await settledPins(), keys: pinKeys(), editorName: editorName() }),
    resume: () => { window.ACUCancelled = false; return {}; },
    cancel: () => { window.ACUCancelled = true; return {}; },
    open: ({ name }) => {
      const list = railRows();
      const matching = list.filter((_, i) => norm(order()[i]) === norm(name));
      if (matching.length !== 1) throw Error('Cannot identify one carousel: ' + name);
      click(button(matching[0], 'Edit'));
      return { opened: true };
    },
    overview: () => {
      const el = overviewControl();
      click(el);
      return {};
    },
    moveRail: async ({ name, position, direction = 'up' }) => {
      const before = order(), source = before.findIndex(value => norm(value) === norm(name));
      if (!['up','down'].includes(direction) || !Number.isInteger(position) || position < 1 || position >= before.length) throw Error('Invalid carousel move.');
      const step = direction === 'down' ? 1 : -1;
      if (before.filter(value => norm(value) === norm(name)).length !== 1 || source < 1 || (step < 0 ? source <= position : source >= position)) throw Error('Unexpected carousel source position.');
      const expected = before.slice(); [expected[source],expected[source+step]]=[expected[source+step],expected[source]];
      const caret = railRows()[source].querySelectorAll('button.storefront-carousel-action-caret-button');
      if (caret.length !== 2) throw Error('Expected two carousel arrow controls.');
      click(caret[step < 0 ? 1 : 0]);
      await wait(() => same(order().map(norm), expected.map(norm)));
      return { order: order() };
    },
    search, choose, catalogLookup, renderedCatalogIdentity, prepareTitleMove, titleDragState, titleKeyTarget, waitTitleStep, readyTitleDrop, verifyTitleMove,
    clearSearch: () => { setValue(section().querySelector('input.title-search-input'), ''); return {}; },
    publishCarousel: async () => {
      section();
      if (railRows().length) throw Error('Not in a carousel editor. No carousel was saved.');
      const control = await wait(() => button(document, 'Publish') || button(document, 'Publish changes') || button(document, 'Publish carousel'), 10000);
      click(control); return {};
    },
    schedule,
    publishStorefront
  };
})();
