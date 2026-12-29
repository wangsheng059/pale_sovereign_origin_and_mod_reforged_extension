// Build the linked acceptance page only after the independently captured groups agree.
'use strict';
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {hash,parse,read,output}=require('./all_gallery.cjs');
const get=n=>parse(output(n));
const proof=get('provenance.json'),eyes=get('eyes/eyes.json'),bars=get('overhead.json'),book=get('checks.json');
const tails=get('tails.json'),cluster=get('cluster/measurements.json'),wy=get('wyverns/checks.json'),tack=get('tack/checks.json');
const runs=[],pictures=new Map();
function accept(base,slug,report,checks,files,old=false){
  const live=get(base+'/'+report);
  assert.equal(live.verdict.rc,0);
  assert(!live.verdict.capture_errors.length&&!live.verdict.failures.length);
  assert.equal(live.verdict.checks,checks);
  if(!old)assert.deepEqual(live.packages,proof.gamePackages,slug);
  else assert.notDeepEqual(live.packages,proof.gamePackages);
  for(const [name,detail] of Object.entries(files)){
    const digest=typeof detail==='string'?detail:detail.sha256;
    const img=output(base==='reports'?'frames':base==='cluster'?'cluster':base.split('/')[0]+'/frames',name);
    const b=read(img);assert.equal(hash(b),digest,name);
    assert.equal(b.readUInt32BE(16),1920);assert.equal(b.readUInt32BE(20),1080);
    assert(!pictures.has(digest),'Reused image in '+name);
    pictures.set(digest,name);
  }
  runs.push({group:slug,report:base+'/'+report,old,checks,frames:Object.keys(files).length,sha256:hash(read(output(base,report)))});
}
for(const [key,r] of Object.entries(book.reports)){
  const mark=get('reports/'+key+'.frames.json');
  assert.equal(mark.report,r.file);
  accept('reports',key,r.file,r.checks,mark.frames);
}
for(const [i,r] of wy.runs.entries()){
  const g=r.group,m=get('wyverns/reports/'+g+'.frames.json');
  accept('wyverns/reports',g,r.report,r.checks,m.frames,i===0);
}
for(const [key,run] of Object.entries(tack.runs)){
  const match=wy.runs.find(r=>r.group===run.group);
  if(match){assert.equal(match.report,run.report);continue}
  const m=get('tack/records/'+key+'.frames.json');
  assert.equal(m.report,run.report);
  const saved=Object.fromEntries(Object.entries(run.frames).map(([k,v])=>[path.basename(k),v]));
  assert.deepEqual(Object.values(saved).sort(),Object.values(m.frames).sort());
  accept('tack/records',run.group,key+'.json',run.checks,saved);
}
const group=cluster.report.slice(16,-5);
accept('cluster',group,cluster.report,cluster.checks,get('cluster/'+group+'.frames.json').frames);
assert.equal(pictures.size,79);
const enlarged=new Set();
for(const g of ['g174aoptical','g174boptical']){
  const m=get('optical/reports/'+g+'.frames.json'),r=get('optical/reports/'+m.report);
  assert.equal(m.test,r.test);
  assert.equal(Object.keys(m.frames).length,40);
  for(const p of r.verdict.pairs.filter(p=>p.scenario==='field_pose'&&p.page.startsWith('double_'))){
    assert.equal(+p.zoom,2);
    assert(!enlarged.has(p.key));enlarged.add(p.key);
  }
  accept('optical/reports',g,m.report,r.verdict.checks,m.frames);
}
assert.deepEqual(enlarged,new Set(book.jobs.flatMap(j=>j.units.map(u=>u.key))));
assert.equal(pictures.size,159);
assert.equal(book.units,127);assert.equal(eyes.entries,book.units);
assert.equal(eyes.galleryHash,hash(read(output('checks.json'))));
assert.equal(bars.bar.filter(u=>u.now).length,127);
const measured=bars.bar.filter(u=>u.dy!==null);
assert.equal(measured.length,70);
assert(measured.every(r=>[10,11].includes(r.dy)));
const active=runs.filter(r=>!r.old),checks=active.reduce((sum,r)=>sum+r.checks,0),frames=active.reduce((sum,r)=>sum+r.frames,0);
assert.equal(frames,153);
const flight=wy.runs.map(x=>x.group);
const record={commit:proof.candidate.commit,checks,frames,previous:pictures.size-frames,runs,flight,
  overhead:bars.deltas,ground:proof.groundConfirmed,units:book.units,adjacent:cluster.sets.length,tailRecords:tails.entries.length,engineDouble:enlarged.size};
const sheet=(name,title,description)=>'<a class="sheet" href="'+name+'"><strong>'+title+' ↗</strong><span>'+description+'</span></a>';
const links=[
 ['optical/index.html','1× and 2× in game','127 subjects rendered at both sizes in the client'],
 ['index.html','Field atlas','Daylight, night lighting and adjacent lineups with pixel zoom'],
 ['index.html#071','071–127','Start at the mounted fencer'],
 ['06-071-127.png','The last 57','All six groups in daylight'],
 ['wyverns/index.html','Wyverns','Entry, reversal, landing, takeoff, injuries and phase two'],
 ['tack/index.html','Saddles and armour','Five juvenile combinations and five adult controls'],
 ['05-height.png','Overhead placement','Same camera, measured before and after'],
 ['07-cluster.png','Six neighbours','Four occupied central hexes and their six neighbours'],
 ['08-hands.png','Weapon grips','Greatswords, bows and the royal gryphon'],
 ['tails.png','Tail visibility',tails.entries.length+' flying silhouettes in original game crops'],
 ['02-adjacent.png','Adjacent lineups','Every row, in roster order'],
 ['01-overview.png','Daylight','Complete contact sheet'],
 ['03-night.png','Night lighting','Identical camera and equipment']
];
if(fs.existsSync(output('goblins/index.html')))
  links.unshift(['goblins/index.html','Goblin heads in regular play','Original units, prior equipment and the resized faces and helmets']);
const cols=eyes.boards.map((e,i)=>{
  const a=e.entries[0].id,z=e.entries.at(-1).id,img='eyes/'+e.file;
  assert.equal(hash(read(output(img))),e.sha256);
  return '<div><a href="'+img+'"><span>'+a+'–'+z+' · 2× ↗</span></a><a href="index.html#'+a+'">Browse ↗</a></div>';
});
const rows=runs.map(r=>'<tr><td><a href="'+r.report+'">'+r.group+'</a></td><td>'+(r.old?'Baseline':'Current')+'</td><td>'+r.frames+'</td><td>'+r.checks.toLocaleString('en-US')+'</td></tr>');
const html=`<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Field study J · Inspection sheets</title>
<style>
:root{color-scheme:dark;background:#101916;color:#f2ebdb;font:16px/1.6 "Segoe UI","Microsoft YaHei",sans-serif}
*{box-sizing:border-box}body{margin:0 auto;padding:32px clamp(15px,4vw,54px) 72px;max-width:1430px}small{color:#f0c98a;letter-spacing:.16em;font-size:11px;font-weight:bold}
h1,h2{font:normal clamp(28px,4vw,50px)/1.2 Georgia,serif;margin:12px 0}
h2{font-size:29px;margin:36px 0 12px}a{color:#eac58a;text-underline-offset:4px}a:hover{color:white}
p{max-width:90ch;color:#b8cbbf}nav{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(265px,100%),1fr));gap:9px}
.sheet{text-decoration:none;background:#1d3027;padding:16px 18px;min-height:100px;border-top:2px solid #52725f}
.sheet:hover{background:#263d31;border-color:#eac58a}span{display:block;color:#bdd0c4;font-size:14px}
strong{font:600 18px/1.32 "Segoe UI",sans-serif}img{width:100%;display:block}
.rows{display:grid;grid-template-columns:repeat(auto-fill,minmax(min(208px,100%),1fr));gap:6px}
.rows div{display:flex;align-items:center;justify-content:space-between;padding:10px;background:#1d3027;font-size:13px}.rows span{color:inherit}
table{border-collapse:collapse;font-size:14px}td,th{padding:7px clamp(4px,1.8vw,30px);border-bottom:1px solid #374c42;text-align:right}td:first-child,th:first-child{text-align:left;padding-left:0;overflow-wrap:anywhere}
code{color:#eac58a}.scroll{max-width:100%;overflow:auto}
</style></head><body>
<small>BATTLE BROTHERS &nbsp; / &nbsp; V5.0 + V6.0</small><h1>Study J · Inspection sheets</h1>
<p>These 127 appearances precede head calibration. The ${frames} frames on build <code>${record.commit.slice(0,8)}</code> include 39 roster views, 80 paired size and lighting views, 8 formation views, 12 wyvern transitions and 14 saddle tests. Six earlier wyvern frames and a separate two-build goblin study provide comparisons.</p>
<nav>${links.map(x=>sheet(...x)).join('')}</nav>
<h2>What the pictures show</h2>
<p>Game Capture recorded the local game renderer at 1920 × 1080. Each size comparison follows the same actor. The client draws the unit at the 94% field scale, then doubles the sprite layers and base for detail, moving the bars out of the way. The field atlas also offers pixel zoom on the first run. Night views change ambient lighting without applying combat penalties.</p>
<p>Regular play keeps the character's equipment, injury layers and wing poses. The J study fixes some heads, armour and wing silhouettes for comparison. Its eyes and low tails appear in controlled encounters. The six mount trials share one infantry portrait. Gear can differ across runs. A tall crest, a weapon tip or grass may cross a silhouette in dense formations.</p>
<h2>Eyes and visors</h2>
<p>These sheets pair daylight and night details from the same run. Iron visors and deep shadows make an exact three-quarter measurement unreliable. Inspect the <a href="optical/index.html#007">orc and wyvern</a>, <a href="optical/index.html#040">bat rider</a>, <a href="optical/index.html#020">wild wyvern</a> and <a href="optical/index.html#072">royal gryphon</a> at double size. The <a href="goblins/index.html">goblin comparison</a> shows actual equipment and the original game heads as controls.</p><div class="rows">${cols.join('')}</div>
<p>For comparison, these are details of the source illustrations before game scaling. <a href="masters/special.png">Named units</a> · <a href="masters/people-1.png">People I</a> · <a href="masters/people-2.png">People II</a> · <a href="masters/mounts.png">Mounts</a> · <a href="masters/beasts.png">Beasts</a></p>
<h2>Six neighbours</h2><a href="07-cluster.png"><img src="07-cluster.png" alt="Four groups of seven units in adjacent hexes"></a>
<h2>Capture records</h2>
<p>The current build passed ${checks.toLocaleString('en-US')} checks in the runs below. Repeated pictures, blank frames, changing actors and mixed builds fail the archive checks. Individual links open the original test reports.</p>
<div class="scroll"><table><thead><tr><th>Run</th><th>Build</th><th>Frames</th><th>Checks</th></tr></thead><tbody>${rows.join('')}</tbody></table></div>
<p><a href="provenance.json">Source verification</a> · <a href="overhead.json">Overhead measurements</a> · <a href="cluster/measurements.json">Formation geometry</a> · <a href="review.json">Audit summary</a></p>
</body></html>`;
fs.writeFileSync(output('review.json'),JSON.stringify(record,null,2)+'\n');
for(const m of html.matchAll(/(?:src|href)="([^"]+)"/g))assert(fs.statSync(output(m[1].split('#')[0])).size>0,m[1]);
fs.writeFileSync(output('review.html'),html,'utf8');
// Link the selected actor directly to its separate in-engine close-up.
const atlas=output('index.html'),source=read(atlas).toString('utf8');
if(!source.includes('id="engineDouble"')){
  const linked=source.replace('<div id="id"></div>','<a id="engineDouble" href="optical/index.html">View in-game 2× ↗</a><div id="id"></div>')
    .replace("byId('id').textContent=u.key;", "byId('id').textContent=u.key;byId('engineDouble').href='optical/index.html#'+u.id;");
  assert(linked.includes('id="engineDouble"')&&linked.includes("optical/index.html#'+u.id"));
  fs.writeFileSync(atlas,linked,'utf8');
}
console.log('Verified',record.commit,checks,frames,'current frames,',record.previous,'older frames');
