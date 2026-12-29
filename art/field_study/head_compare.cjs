// Compare unscaled, independently captured engine-2x views with native foot controls.
// --reference archives the completed control run before the J captures are ready.
// --archived reuses only the retained controls. --audit performs all checks in memory.
'use strict';
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const assert=require('node:assert/strict'),sharp=require('sharp');
const {createCanvas}=require('@napi-rs/canvas');
const {values:opts}=require('node:util').parseArgs({options:{
  root:{type:'string'},archived:{type:'boolean'},audit:{type:'boolean'},reference:{type:'boolean'}
}});
const mod=path.resolve(__dirname,'../..');
const root=opts.root?path.resolve(opts.root):path.resolve(mod,'../claude_project/验收归档/V6.0/J版头部校准');
const out=(...s)=>path.join(root,'heads',...s);
const runs=opts.archived?out('reports'):path.join(mod,'dist/faction_runs');
const gen=opts.archived?runs:path.join(runs,'generated');
const refs=opts.archived?out('frames'):path.join(mod,'dist/faction_refs');
const id='g174areference',p2=i=>String(i).padStart(2,'0'),p3=i=>String(i).padStart(3,'0');
const bytes=file=>fs.readFileSync(file),sha=b=>crypto.createHash('sha256').update(b).digest('hex');
const parse=b=>JSON.parse(b.toString('utf8').replace(/^\uFEFF/,''));
const archive=new Map();
function keep(src,dest){
  const b=bytes(src);archive.set(dest,b);return b;
}
const nativeNames=['强盗暴徒','游牧割喉者','佣兵','地精散兵','地精萨满','地精督军','兽人青年','兽人战士',
  '古代辅兵','古代禁卫军','古代百夫长','墓穴尸鬼','墓穴亲卫','墓穴先知','僵尸','堕落英雄'];
// Pair against the most relevant physique, not a claimed identical actor or outfit.
const groups=[
  ['01-human','人类 · 露面与头巾',[[1,1],[1,11],[1,71],[2,8],[2,13],[2,59]]],
  ['02-armour','人类 · 骑士与面甲',[[3,2],[3,3],[3,55],[3,63],[3,72],[3,35]]],
  ['03-goblin','地精 · 普通兵与首领',[[4,4],[4,5],[4,9],[5,53],[5,16],[6,15],[6,17]]],
  ['04-orc','兽人 · 骑手、萨满与死灵',[[7,6],[8,7],[7,10],[8,113]]],
  ['05-skeleton','骷髅 · 头骨与战盔',[[9,89],[9,99],[10,92],[10,97],[11,76],[11,78]]],
  ['06-draugr','墓穴族 · 勇士、亲卫与先知',[[12,64],[13,67],[14,69]]],
  ['07-zombie','僵尸 · 两个原生对照共用同一个 083 样本',[[15,83],[16,83]]]
];
const summary={group:id,frames:{},reports:{},controls:[],boards:[]};
const roster=parse(keep(opts.archived?path.join(runs,'head_controls.json'):path.join(mod,'tools/faction_tests/head_controls.json'),'reports/head_controls.json'));
const manifest=parse(keep(path.join(gen,id+'.frames.json'),'reports/'+id+'.frames.json'));
assert.match(manifest.report,/^\d{8}_\d{6}_g174areference\.json$/);
assert.equal(manifest.report,fs.readdirSync(runs).filter(n=>n.endsWith('_'+id+'.json')).sort().at(-1),'Unverified later run');
const report=parse(keep(path.join(runs,manifest.report),'reports/'+manifest.report)),v=report.verdict;
assert.equal(sha(keep(path.join(gen,id+'.nut'),'reports/'+id+'.nut')),report.test);
for(const [dest,b] of archive)summary.reports[path.basename(dest)]=sha(b);
assert.equal(manifest.test,report.test);
assert(v.rc===0&&v.checks>0&&!v.failures.length&&!v.capture_errors.length,'Control run failed');
assert.equal(roster.length,nativeNames.length);assert.equal(Object.keys(report.packages).length,19);
summary.packages=report.packages;summary.checks=v.checks;summary.report=manifest.report;
const pages={};
for(let i=0;i<roster.length;i+=8){
  const keys=roster.slice(i,i+8).map(s=>s.key),n=p2(1+i/8);
  for(const mode of ['normal','night','adjacent'])pages[mode+'_'+n]=keys;
  for(let j=0;j<2;j++)pages['double_'+n+'_'+p2(j+1)]=keys.slice(j*4,j*4+4);
}
assert.deepEqual(manifest.pages,pages);assert.deepEqual(v.captures,Object.keys(pages));
assert.deepEqual(Object.keys(manifest.frames).sort(),Object.keys(pages).map(p=>id+'_'+p+'.png').sort());
const frameName=page=>id+'_'+page+'.png';
const observations=new Map();
function records(scenario,page,key){
  return v.pairs.filter(p=>p.scenario===scenario&&p.page===page&&(key===undefined||key===p.key));
}
function observation(p,i){
  const zoom=p.page.startsWith('double_')?2:1,r=roster.find(x=>x.key===p.key);
  assert.equal(+p.slot,i);assert.equal(+p.zoom,zoom);assert.equal(p.role,r.role);assert.equal(p.script,r.path);
  assert.equal(p.kind,'foot');assert.equal(p.mount,'none');assert.equal(+p.artwork,0,p.key+' uses J layers');
  assert(+p.actor>0&&p.air==='false'&&p.allied==='true',p.key);
  const gear=records('field_loadout',p.page,p.key);assert.equal(gear.length,1);
  const {page,key,scenario,...equipment}=gear[0];
  const layers={};
  for(const row of records('field_layers',page,key)){
    for(const item of row.parts.split(',').filter(Boolean)){
      const [name,brush,k,x,y,flip]=item.split(':');
      assert(!Object.hasOwn(layers,name)&&brush&&!/^(ja_|j7_)/.test(brush)&&+k>0&&/^[01]$/.test(flip),key+' '+item);
      layers[name]={brush,scale:+k,x:+x,y:+y,flip:+flip};
    }
  }
  // Closed helmets can hide the stock head while keeping a skull or decay layer.
  const skull=key==='ref_skeleton_heavy'&&layers.face?.brush.startsWith('bust_skeleton_face_');
  const decay=key==='ref_rf_zombie_hero'&&layers.injury?.brush.startsWith('zombify_');
  assert.equal(Object.keys(layers).length,+p.layers);
  assert(layers.body&&layers.socket&&(layers.head||(layers.helmet&&(skull||decay))),key);
  const dx=zoom===2?(i-1.5)*430:(+p.worldX-p.focusX)/1.03,dy=zoom===2?35:(+p.focusY-p.worldY)/1.03;
  assert(Math.abs(+p.screenX-960-dx)<.04&&Math.abs(+p.screenY-540-dy)<.04,key+' origin');
  const x=Math.round(+p.screenX),y=Math.round(+p.screenY);
  const a={key,page,x,y,actor:p.actor,zoom,layers,equipment};
  if(!observations.has(key))observations.set(key,{});
  const set=observations.get(key),base=set.normal;
  if(base){
    assert.equal(a.actor,base.actor);assert.deepEqual(a.equipment,base.equipment,key+' loadout');
    assert.deepEqual(Object.keys(layers).sort(),Object.keys(base.layers).sort());
    for(const [name,l] of Object.entries(layers)){
      const orig=base.layers[name];
      assert.equal(l.brush,orig.brush);assert.equal(l.flip,orig.flip);assert(Math.abs(l.scale-orig.scale*zoom)<.003);
    }
  }
  set[page.split('_')[0]]=a;return a;
}
function visibleBars(raw,a,night){
  let rows=0;
  for(let y=a.y-119;y<a.y-105;y++){
    let hits=0;
    for(let x=a.x-42;x<a.x+39;x++){
      const k=4*(y*1920+x),r=raw[k],g=raw[k+1],b=raw[k+2];
      if(night?(r>26&&r>1.32*g&&r>b*1.035&&b>g):(r>32&&r>g*2.5&&r>b*1.65))hits++;
    }
    if(hits>=29)rows++;
  }
  return rows;
}
async function loadControls(){
  const hashes=new Set();
  for(const [page,keys] of Object.entries(pages)){
    const file=frameName(page),png=keep(path.join(refs,file),'frames/'+file),digest=sha(png);
    assert.equal(digest,manifest.frames[file],file);assert(!hashes.has(digest));hashes.add(digest);
    const {data,info}=await sharp(png).ensureAlpha().raw().toBuffer({resolveWithObject:true});
    assert.deepEqual([info.width,info.height,info.channels],[1920,1080,4]);
    const poses=records('field_pose',page);assert.deepEqual(poses.map(p=>p.key),keys);
    const actors=poses.map(observation);
    const record=summary.frames[file]={sha256:digest,page};
    if(!page.startsWith('double_')){
      record.bars=actors.map(a=>visibleBars(data,a,page.startsWith('night_')));
      assert(record.bars.every(n=>n>=2),'Check overlay on '+file+' '+record.bars.join(' '));
    }
    if(page.startsWith('adjacent_'))continue;
    for(const a of actors){
      const n=1+roster.findIndex(r=>r.key===a.key),z=a.zoom;
      const box={left:a.x-104*z,top:a.y-166*z,width:208*z,height:222*z};
      const dest=(z===2?'two':page.startsWith('night_')?'night':'one')+'/'+p2(n)+'.png';
      const crop=await sharp(data,{raw:{width:1920,height:1080,channels:4}}).extract(box).png({compressionLevel:3}).toBuffer();
      archive.set(dest,crop);
      a.crop={file:dest,box,frame:file,sha256:sha(crop)};
    }
  }
  for(const [i,r] of roster.entries()){
    const views=observations.get(r.key);
    assert(views.normal&&views.night&&views.adjacent&&views.double,r.key);
    summary.controls.push({...r,id:p2(i+1),name:nativeNames[i],...views});
  }
}

// The camera stays at 2x. Only the crop origin moves to follow mounted heads.
const W=300,H=238;
function readSeries(earlier){
  const dir=path.join(root,earlier?'earlier/heads':'optical'),buf=bytes(path.join(dir,'checks.json')),data=parse(buf);
  const actors=data.jobs.flatMap(j=>j.units).sort((a,b)=>+a.id-Number(b.id));
  assert.equal(actors.length,127);
  for(const [i,u] of actors.entries()){
    assert.equal(u.id,p3(i+1));assert.equal(u.double.scale,2);
    assert.equal(u.detailCrop.file,'two/'+u.id+'.png');
    const img=bytes(path.join(dir,earlier?u.id+'.png':u.detailCrop.file));
    assert.equal(sha(img),u.detailCrop.sha256,'Crop changed '+u.id);
    assert.equal(u.detailCrop.box.width,416);assert.equal(u.detailCrop.box.height,444);
    assert.equal(u.detailCrop.box.left,u.double.x-208);assert.equal(u.detailCrop.box.top,u.double.y-332);
    assert(data.frames[u.detailCrop.frame]?.sha256);
    u.png=img;
  }
  summary[earlier?'before':'after']={candidate:data.candidate,packages:data.packages,
    checksSha256:sha(buf),rosterSha256:data.rosterSha256,count:actors.length};
  return actors;
}
const gearNames={Head:'头盔',Body:'护甲',Mainhand:'主手',Offhand:'副手',Barding:'鞍甲'};
function changed(a,b){return Object.keys(gearNames).filter(k=>a[k]!==b[k]);}
function compareSeries(old,now){
  const meta=parse(bytes(path.join(root,'provenance.json')));
  assert.deepEqual(summary.after.packages,meta.gamePackages,'Candidate package hash mismatch');
  assert.deepEqual(summary.after.candidate,meta.candidate);
  assert.equal(summary.before.rosterSha256,summary.after.rosterSha256);
  summary.controlPackageDifferences=Object.keys(summary.packages).filter(k=>summary.packages[k]!==summary.after.packages[k]);
  summary.loadouts=[];
  for(const [i,b] of now.entries()){
    const a=old[i];
    for(const k of ['id','key','role','kind','mount'])assert.equal(a[k],b[k],b.id+' '+k);
    summary.loadouts.push({id:b.id,key:b.key,before:a.equipment,after:b.equipment,changed:changed(a.equipment,b.equipment)});
  }
}
async function makeBoard([name,title,pairs],old,now){
  const gap=12,step=W+gap,width=gap+3*step,top=116,pitch=H+70;
  const board=createCanvas(width,top+pitch*pairs.length+3),ctx=board.getContext('2d'),cells=[];
  function fill(x,y,w,h,color){ctx.fillStyle=color;ctx.fillRect(x,y,w,h);}
  function label(str,x,y,size,color='#ece9de',weight=400,max=width-36){
    ctx.fillStyle=color;ctx.font=weight+' '+size+'px "Microsoft YaHei","Segoe UI",sans-serif';ctx.fillText(str,x,y,max);
  }
  fill(0,0,width,board.height,'#101d1b');
  fill(15,16,4,46,'#e8bf79');
  label(title,30,34,22,'#f4efdf',700);
  label('同倍率实机裁图，保留原始像素。步兵与骑手分别取景。头盔、耳朵和饰物不计入脸宽。',30,60,15,'#b9cec0');
  label('J   /   2×     '+name.slice(0,2),width-130,34,17,'#ebc783',700);
  for(const [i,heading] of ['原版或重铸 · 独立角色','调整前 · 2×','调整后 · 2×'].entries()){
    const x=gap+i*step;fill(x,76,W,36,i===2?'#2a493c':'#203632');
    label(heading,x+12,100,16,i===0?'#edc782':'#fff4df',700);
  }
  const record={file:name+'.png',title,rows:[]};
  for(const [row,[number,which]] of pairs.entries()){
    const control=summary.controls[number-1],a=old[which-1],b=now[which-1],y=top+pitch*row;
    const changes=changed(a.equipment,b.equipment).map(key=>gearNames[key]);
    const rowMeta={control:control.id,id:b.id,changed:changes,cells:[]};
    for(const [col,u] of [control,a,b].entries()){
      const x=gap+col*step;
      const crop=col?u.detailCrop:u.double.crop;
      const raw=col?u.png:archive.get(crop.file);
      const box={left:58,top:u.mount?36:119,width:W,height:H};
      const tile=await sharp(raw).extract(box).png().toBuffer();
      const text=col?u.id+'   '+u.name.split(' · ')[0]:'R'+u.id+'   '+u.name;
      label(text,x+6,y+22,15,'#e9e8dd',700,W-10);
      cells.push({input:tile,left:x,top:y+31});
      rowMeta.cells.push({source:col===0?crop.file:col===1?'../earlier/heads/'+u.id+'.png':'../optical/'+crop.file,
        sha256:crop.sha256,frame:crop.frame,box,boardOrigin:[x,y+31],brush:u.double.layers.head?.brush||null});
    }
    label(control.role,gap+6,y+H+52,13,'#b1c8bc',400,W-9);
    const note=changes.length?'前后随机装备有差异（'+changes.join('、')+'）':'前后装备栏相同，随机外观可能不同';
    label(note,gap+step+6,y+H+52,14,changes.length?'#e9c185':'#adcfbc',400,2*step-20);
    record.rows.push(rowMeta);
  }
  const img=await sharp(board.toBuffer('image/png')).composite(cells).png({compressionLevel:4}).toBuffer();
  // Check that all displayed game pixels survived the board layout unchanged.
  const raw=await sharp(img).ensureAlpha().raw().toBuffer();
  for(const cell of cells){
    const tile=await sharp(cell.input).ensureAlpha().raw().toBuffer();
    for(let row=0;row<H;row++){
      const k=4*((cell.top+row)*width+cell.left);
      assert(raw.subarray(k,k+W*4).equals(tile.subarray(row*W*4,(row+1)*W*4)),name+' pixel mismatch');
    }
  }
  record.sha256=sha(img);archive.set(record.file,img);summary.boards.push(record);
}
function gallery(){
  const links=summary.boards.map(b=>'<a href="'+b.file+'">'+b.title+'</a>').join('');
  const cards=summary.controls.map(c=>'<article><b>R'+c.id+' · '+c.name+'</b><a href="'+c.double.crop.file+
    '"><img alt="'+c.role+'" src="'+c.double.crop.file+'"></a><small>'+c.role+'</small>'+
    [['Field',c.normal.crop.file],['Night',c.night.crop.file],['Full frame','frames/'+c.double.crop.frame]].map(([text,file])=>
      '<a href="'+file+'">'+text+'</a>').join('')+'</article>').join('');
  return '<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'+
    '<title>Head scale | Study J</title><style>body{font:16px/1.5 "Segoe UI","Microsoft YaHei",sans-serif;margin:32px auto;padding:0 20px;max-width:1170px;background:#101d1b;color:#ece9de}h1{margin-bottom:0}p,small{color:#bad0c3}nav,main{display:grid;gap:12px;grid-template-columns:repeat(auto-fit,minmax(254px,1fr))}a{color:#edcb89;margin-right:10px}nav a,article{padding:12px;background:#203632;border-radius:5px}img,small{display:block;width:100%;margin:8px 0}small{overflow-wrap:anywhere}</style>'+
    '<h1>Head scale · Study J</h1><p>Each board shows an independent native or Reforged control at left, followed by the previous and updated J captures. All three columns retain engine 2× pixels. Crops follow the head. Compare the face without ears, headgear or ornaments. Loadouts may vary between runs.</p>'+
    '<nav>'+links+'</nav><p><a href="checks.json">Checks &amp; gear</a><a href="reports/'+manifest.report+'">Control report</a><a href="reports/'+id+'.frames.json">Frame hashes</a><a href="../optical/index.html">All 127 units</a></p>'+
    '<h2>Native controls</h2><main>'+cards+'</main></html>';
}
async function main(){
  await loadControls();
  if(!opts.reference){
    const old=readSeries(true),now=readSeries(false);
    compareSeries(old,now);
    for(const group of groups)await makeBoard(group,old,now);
    archive.set('index.html',Buffer.from(gallery(),'utf8'));
  }
  archive.set(opts.reference?'controls.json':'checks.json',Buffer.from(JSON.stringify(summary,null,2)+'\n','utf8'));
  if(!opts.audit){
    for(const [file,b] of archive){
      const dest=out(file);
      if(!fs.existsSync(dest)||!bytes(dest).equals(b)){
        fs.mkdirSync(path.dirname(dest),{recursive:true});fs.writeFileSync(dest,b);
      }
      assert(bytes(dest).equals(b),file);
    }
  }
  console.log(JSON.stringify({mode:opts.audit?'audit':'saved',out:out(),controls:summary.controls.length,
    frames:Object.keys(summary.frames).length,boards:summary.boards.length,rows:summary.boards.reduce((n,b)=>n+b.rows.length,0),
    packageDifferences:summary.controlPackageDifferences,files:archive.size}));
}
main().catch(e=>{console.error(e);process.exitCode=1;});
