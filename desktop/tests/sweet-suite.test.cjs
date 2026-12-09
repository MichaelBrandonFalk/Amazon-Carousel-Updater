const {test}=require('node:test');
const assert=require('node:assert/strict');
const {generate,validateManifest,hash,base}=require('../../scripts/sweet_suite_release.cjs');
function build(os,version='1.12.0') {
 const map={macos:['universal','zip','macOS-universal.zip','com.mbf.amazoncarouselupdater'],windows:['x64','exe','Windows-x64-Setup.exe','2392c4a5-1d82-5a17-b6ce-56fed1155818'],linux:['x64','deb','Linux-amd64.deb','amazon-carousel-updater']};
 const [arch,format,suffix,packageId]=map[os];
 return {version,os,arch,format,filename:'Amazon-Carousel-Updater-V'+version+'-'+suffix,sha256:hash(os+version),installed:{packageId,version}};
}
function release(builds) {
 return {tag_name:'v'+builds[0].version,assets:[{name:'sweet-suite-builds.json',proof:{schemaVersion:1,appId:'amazon-carousel-updater',builds}},...builds.map(b=>({name:b.filename,state:'uploaded',size:10,digest:'sha256:'+b.sha256,browser_download_url:base+'v'+b.version+'/'+b.filename}))]};
}
const hooks={loadProof:async a=>a.proof,hashDownload:async url=>{const os=url.includes('macOS')?'macos':url.includes('Windows')?'windows':'linux';const version=url.split('/download/v')[1].split('/')[0];return hash(os+version);}};
test('independent platform versions survive a mac-only release; latest version wins, not release order',async()=>{
 const m=await generate([release([build('windows'),build('linux'),build('macos')]),release([build('macos','1.13.0')])],hooks);
 assert.deepEqual(m.downloads.map(r=>[r.os,r.version]),[['linux','1.12.0'],['macos','1.13.0'],['windows','1.12.0']]);
 assert.equal(m.appId,'amazon-carousel-updater');
});
test('block manifest publication on mismatched bytes, missing asset, unavailable URL, or unverified installed version',async()=>{
 const r=release([build('macos')]);
 await assert.rejects(generate([r],{...hooks,hashDownload:async()=>hash('wrong')}),/checksum mismatch/);
 await assert.rejects(generate([r],{...hooks,hashDownload:async()=>{throw Error('HTTP 404');}}),/404/);
 await assert.rejects(generate([{...r,assets:r.assets.slice(0,1)}],hooks),/not published/);
 const bad=build('macos');bad.installed.version='1.11.0';
 await assert.rejects(generate([release([bad])],hooks),/installed metadata/);
});
test('reject invalid schema records and unsafe download URLs; ignore draft and unverified releases',async()=>{
 const m=await generate([release([build('macos')])],hooks);
 for(const changes of [{version:'1.12'},{version:'0.0.0'},{sha256:'placeholder'},{os:'mint'},{arch:'amd64'},{format:'.zip'},{url:'http://example.com/app.zip'},{url:base+'v1.12.0/app.zip?token=private'}]) {
  assert.throws(()=>validateManifest({...m,downloads:[{...m.downloads[0],...changes}]}));
 }
 assert.throws(()=>validateManifest({...m,downloads:[m.downloads[0],m.downloads[0]]}),/Duplicate/);
 await assert.rejects(generate([{...release([build('macos')]),draft:true},{tag_name:'v1.11',assets:[]}],hooks),/envelope/);
});
test('release collection rejects installers changed after metadata verification',()=>{
 const fs=require('node:fs'),os=require('node:os'),path=require('node:path');
 const {collect}=require('../../scripts/sweet_suite_release.cjs');
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'carousel-proof-'));
 try {
  for(const platform of ['macos','windows','linux']) {
   const b=build(platform,require('../../package.json').version);
   fs.writeFileSync(path.join(dir,b.filename),platform+b.version);
   fs.writeFileSync(path.join(dir,'package-metadata-'+platform+'.json'),JSON.stringify(b));
  }
  assert.equal(collect(dir).builds.length,3);
  fs.appendFileSync(path.join(dir,build('windows',require('../../package.json').version).filename),'changed');
  assert.throws(()=>collect(dir),/changed after/);
 } finally {fs.rmSync(dir,{recursive:true,force:true});}
});
