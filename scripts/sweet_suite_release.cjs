'use strict';
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { semver } = require('./check_version.cjs');
const appId = 'amazon-carousel-updater', name = 'Amazon Carousel Updater';
const repo = 'MichaelBrandonFalk/Amazon-Carousel-Updater';
const base = 'https://github.com/' + repo + '/releases/download/';
const identities = { macos: 'com.mbf.amazoncarouselupdater', windows: '2392c4a5-1d82-5a17-b6ce-56fed1155818', linux: appId };
const key = r => [r.os, r.arch, r.format, r.variant || ''].join('/');
const hash = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
function requireTrue(ok, reason) { if (!ok) throw Error(reason); }
function validateRecord(r) {
  requireTrue(r && semver.test(r.version) && r.version !== '0.0.0', 'Invalid canonical version');
  requireTrue(['macos','windows','linux'].includes(r.os), 'Invalid OS');
  requireTrue(['arm64','x64','universal'].includes(r.arch) && (r.arch !== 'universal' || r.os === 'macos'), 'Invalid architecture');
  requireTrue(['zip','dmg','exe','deb','appimage','tar.gz'].includes(r.format), 'Invalid format');
  requireTrue(typeof r.sha256 === 'string' && /^[a-f0-9]{64}$/.test(r.sha256), 'Invalid SHA256');
  requireTrue(r.variant === undefined || (typeof r.variant === 'string' && r.variant.trim().length > 0), 'Invalid edition');
  const u = new URL(r.url);
  requireTrue(r.url.startsWith(base) && u.protocol === 'https:' && !u.username && !u.password && !u.search && !u.hash, 'Expected direct public HTTPS release installer URL');
  requireTrue(u.pathname.endsWith('.' + r.format), 'URL format mismatch');
  return r;
}
function validateProof(build) {
  requireTrue(build && build.installed?.packageId === identities[build.os] && build.installed?.version === build.version, 'Missing verified installed metadata');
  requireTrue(typeof build.filename === 'string' && path.basename(build.filename) === build.filename && !build.filename.includes('\\'), 'Invalid artifact filename');
  requireTrue(build.filename.startsWith('Amazon-Carousel-Updater-V' + build.version + '-') && build.filename.endsWith('.' + build.format), 'Artifact version/format mismatch');
  validateRecord({ ...build, url: base + 'v' + build.version + '/' + build.filename });
}
function validateManifest(m) {
  requireTrue(m.schemaVersion === 1 && m.appId === appId && m.name === name && Array.isArray(m.downloads) && m.downloads.length > 0, 'Invalid manifest envelope');
  const seen = new Set();
  for (const record of m.downloads) { validateRecord(record); requireTrue(!seen.has(key(record)), 'Duplicate platform/edition record'); seen.add(key(record)); }
  return m;
}
function collect(directory) {
  const version = fs.readFileSync(path.join(__dirname, '../VERSION'), 'utf8').trim();
  const builds = fs.readdirSync(directory).filter(f => /^package-metadata-(macos|windows|linux)\.json$/.test(f)).map(f => JSON.parse(fs.readFileSync(path.join(directory, f), 'utf8').replace(/^\uFEFF/, '')));
  requireTrue(builds.length === 3, 'Require all three checked platform metadata reports');
  const seen = new Set();
  for (const b of builds) {
    validateProof(b); requireTrue(b.version === version && !seen.has(key(b)), 'Build version or duplicate mismatch');
    requireTrue(hash(fs.readFileSync(path.join(directory,b.filename))) === b.sha256, 'Final installer changed after package verification');
    seen.add(key(b));
  }
  for (const k of ['macos/universal/zip/', 'windows/x64/exe/', 'linux/x64/deb/']) requireTrue(seen.has(k), 'Missing tested platform: ' + k);
  const proof = { schemaVersion: 1, appId, builds };
  fs.writeFileSync(path.join(directory, 'sweet-suite-builds.json'), JSON.stringify(proof,null,2) + '\n');
  return proof;
}
function compareVersion(a,b) {
  const aa=a.split('.').map(Number), bb=b.split('.').map(Number);
  for(let i=0;i<3;i++) if(aa[i]!==bb[i]) return aa[i]-bb[i];
  return 0;
}
async function generate(releases, { loadProof, hashDownload }) {
  const latest = new Map();
  for (const release of releases.filter(r => !r.draft && !r.prerelease)) {
    const proofAsset = release.assets.find(a => a.name === 'sweet-suite-builds.json');
    if (!proofAsset) continue; // Legacy packages without installed-metadata evidence are not advertised.
    const proof = await loadProof(proofAsset);
    requireTrue(proof.schemaVersion === 1 && proof.appId === appId && Array.isArray(proof.builds), 'Invalid build verification report');
    for (const b of proof.builds) {
      validateProof(b);
      requireTrue(release.tag_name === 'v' + b.version, 'Release tag/version mismatch');
      const asset = release.assets.find(a => a.name === b.filename);
      requireTrue(asset?.state === 'uploaded' && asset.size > 0, 'Verified installer is not published');
      const record = { version:b.version, os:b.os, arch:b.arch, format:b.format, url:asset.browser_download_url, sha256:b.sha256 };
      if(b.variant) record.variant=b.variant;
      validateRecord(record);
      requireTrue(record.url === base + release.tag_name + '/' + b.filename, 'Asset URL does not match release');
      const previous=latest.get(key(record));
      if(!previous || compareVersion(record.version,previous.record.version)>0) latest.set(key(record),{record,asset});
    }
  }
  const downloads=[];
  for(const {record,asset} of latest.values()) {
    const actual=await hashDownload(record.url);
    requireTrue(actual===record.sha256 && (!asset.digest || asset.digest==='sha256:'+actual), 'Published installer checksum mismatch: '+asset.name);
    downloads.push(record);
  }
  downloads.sort((a,b)=>key(a).localeCompare(key(b)));
  return validateManifest({schemaVersion:1,appId,name,downloads});
}
async function response(url, api=false) {
  const parsed=new URL(url);
  requireTrue(parsed.protocol==='https:' && (api ? url.startsWith('https://api.github.com/repos/'+repo+'/') : url.startsWith(base)), 'Untrusted release URL');
  const headers=api ? {Accept:'application/vnd.github+json',...(process.env.GH_TOKEN ? {Authorization:'Bearer '+process.env.GH_TOKEN}: {})} : {};
  const r=await fetch(url,{headers,signal:AbortSignal.timeout(180000)});
  requireTrue(r.ok && new URL(r.url).protocol==='https:', 'Published URL is not live: '+url+' ('+r.status+')');
  return r;
}
async function published(output) {
  const releases=[];
  for(let page=1;;page++) {
    const data=await (await response('https://api.github.com/repos/'+repo+'/releases?per_page=100&page='+page,true)).json();
    requireTrue(Array.isArray(data),'Invalid release API response'); releases.push(...data);
    if(data.length<100) break;
    requireTrue(page<20,'Release history exceeds supported pagination');
  }
  const m=await generate(releases,{
    loadProof:async asset=>{
      requireTrue(asset.state==='uploaded' && asset.size<1024*1024,'Invalid verification asset');
      const bytes=Buffer.from(await (await response(asset.browser_download_url)).arrayBuffer());
      requireTrue(!asset.digest || asset.digest==='sha256:'+hash(bytes),'Verification report digest mismatch');
      return JSON.parse(bytes.toString('utf8'));
    },
    hashDownload:async url=>{
      const r=await response(url), h=crypto.createHash('sha256');
      for await(const chunk of r.body) h.update(chunk);
      return h.digest('hex');
    }
  });
  fs.mkdirSync(path.dirname(output),{recursive:true});
  fs.writeFileSync(output+'.tmp',JSON.stringify(m,null,2)+'\n'); fs.renameSync(output+'.tmp',output);
  console.log('Verified live Sweet Suite records:',m.downloads.map(r=>r.os+' '+r.arch+' '+r.version).join(', '));
}
if(require.main===module) {
  const [mode,target]=process.argv.slice(2);
  Promise.resolve().then(()=>{
    if(mode==='collect' && target) return collect(target);
    if(mode==='published' && target) return published(target);
    throw Error('Usage: sweet_suite_release.cjs collect DIRECTORY | published OUTPUT');
  }).catch(e=>{console.error(e.message);process.exitCode=1;});
}
module.exports={validateRecord,validateProof,validateManifest,collect,generate,hash,base};
