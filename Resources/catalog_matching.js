/* Shared, deterministic catalog policy. No network or page access. */
(() => {
  const norm = value => String(value || '').normalize('NFC').toLowerCase().replace(/[^\p{L}\p{N}]/gu, '');
  function queries(title) {
    const original=String(title||'').trim(), result=[];
    const add=value=>{value=value.replace(/\s+/g,' ').trim();if(value&&!result.includes(value))result.push(value);};
    add(original);
    const clean=original.replace(/^[A-Za-z]{1,4}\s*:\s*/, '').replace(/[^\p{L}\p{N}\s]/gu,' ').replace(/\s+/g,' ').trim();
    add(clean);
    add(clean.replace(/^(?:the|a)\s+/i,''));
    const words=clean.split(/\s+/).filter(Boolean);
    for(let drop=1;drop<=2&&drop<words.length;drop++) add(words.slice(0,-drop).join(' '));
    return result;
  }
  function select(title, results) {
    if(!results.length)return {matches:[],reason:'No catalog results'};
    if(results.length===1)return {matches:results,matchType:norm(results[0].title)===norm(title)?'exact':'single',reason:'Only catalog result'};
    const dated=results.filter(r=>Number.isInteger(r.year)&&r.year>=1800&&r.year<=2199);
    let choices=results, newest=null;
    if(dated.length){newest=Math.max(...dated.map(r=>r.year));choices=dated.filter(r=>r.year===newest);}
    if(choices.length===1)return {matches:choices,matchType:'latest',reason:'Most recent release year: '+newest};
    const exact=choices.filter(r=>norm(r.title)===norm(title));
    if(exact.length===1)return {matches:exact,matchType:'exact',reason:newest?'Unique exact title among newest-year results':'Unique exact title (release years unavailable)'};
    const first=!/season\s*\d+/i.test(title)?choices.filter(r=>norm(r.title)===norm(title)+'season1'):[];
    if(first.length===1)return {matches:first,matchType:'season1',reason:'Unique Season 1 among tied or undated results'};
    return {matches:[],reason:newest?'Multiple results share the newest release year '+newest:'Multiple results without a unique year, exact title, or Season 1'};
  }
  const api={queries,select};
  if(typeof module!=='undefined'&&module.exports)module.exports=api;
  else globalThis.ACUCatalog=api;
})();
