// Archive verified camera and layer observations from g174aoptical and g174boptical.
// --plan verifies the previous real 1x reports without saving anything.
// --preview checks that 1x archive in an in-memory, explicitly single-scale viewer.
// --audit checks the new captures without writing. --archived rebuilds from the archive.
// --verify opens only the local viewer in headless Edge. No game process is launched.
'use strict';
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const assert=require('node:assert/strict'),sharp=require('sharp');
const {createCanvas}=require('@napi-rs/canvas'),{parseArgs}=require('node:util');
const {values:opts}=parseArgs({options:{
  plan:{type:'boolean'}, preview:{type:'boolean'}, archived:{type:'boolean'}, audit:{type:'boolean'},
  verify:{type:'boolean'}, tag:{type:'string',default:'optical'}, root:{type:'string'}
}});
const project=path.resolve(__dirname,'../..');
const root=opts.root?path.resolve(opts.root):path.resolve(project,'../claude_project/验收归档/V6.0/J版全量复验');
const out=(...v)=>path.join(root,'optical',...v);
const read=f=>fs.readFileSync(f),parse=bytes=>JSON.parse(bytes.toString('utf8').replace(/^\uFEFF/,''));
const json=f=>parse(read(f));
const sha=b=>crypto.createHash('sha256').update(b).digest('hex');
const n2=n=>String(n).padStart(2,'0'),n3=n=>String(n).padStart(3,'0');
const plan=opts.plan||opts.preview,source=plan?root:opts.archived?out():null;
const profile=json(path.join(root,'provenance.json')),original=json(path.join(root,'checks.json'));
const names=original.jobs.flatMap(j=>j.units).sort((a,b)=>Number(a.id)-Number(b.id));
const rosterBytes=read(path.join(root,'reports/roster.json')),roster=parse(rosterBytes);
const template=read(path.join(__dirname,'optical_review.html')).toString('utf8');
assert(/^[a-zA-Z0-9]+$/.test(opts.tag));
assert.equal(sha(rosterBytes),original.rosterSha256);
assert.equal(roster.length,127); assert.equal(names.length,127);
assert.equal(Object.keys(profile.gamePackages).length,19);
assert.deepEqual(original.packages,profile.gamePackages,'Field and installation evidence differ');
for(const [i,u] of names.entries()){
  assert.equal(u.id,n3(i+1));assert.equal(u.key,roster[i].key);assert(u.name);
}
const groupNames=plan?Object.keys(original.reports).sort():['g174a'+opts.tag,'g174b'+opts.tag];
const meta={candidate:profile.candidate,packages:profile.gamePackages,rosterSha256:sha(rosterBytes),
  reports:{},frames:{},jobs:[],units:0,totalChecks:0,observations:0,layersChecked:0};
const queue=new Map(),hashes=new Set(),units=new Set();
const approx=(a,b,t,label)=>assert(Number.isFinite(+a)&&Number.isFinite(+b)&&Math.abs(a-b)<=t,
  label+' expected '+b+', observed '+a);
const readSource=(f,dest)=>{
  const bytes=read(f),digest=sha(bytes);
  queue.set(dest,{path:f,sha256:digest});
  return bytes;
};
function expectedPages(keys){
  const width=plan?10:8,pages={};
  for(let start=0;start<keys.length;start+=width){
    const i=n2(start/width+1),set=keys.slice(start,start+width);
    for(const phase of ['normal','night','adjacent'])pages[phase+'_'+i]=set;
    if(!plan){
      pages['double_'+i+'_01']=set.slice(0,4);
      pages['double_'+i+'_02']=set.slice(4);
    }
  }
  return pages;
}
function setup(group,keys){
  const reports=source?path.join(source,'reports'):path.join(project,'dist/faction_runs');
  const gen=source?reports:path.join(reports,'generated');
  const manifestName=group+'.frames.json';
  const manifest=parse(readSource(path.join(gen,manifestName),'reports/'+manifestName));
  const file=manifest.report;
  assert.match(file,new RegExp('^\\d{8}_\\d{6}_'+group+'\\.json$'));
  if(!source){
    const latest=fs.readdirSync(reports).filter(n=>n.endsWith('_'+group+'.json')).sort().at(-1);
    assert.equal(file,latest,'The latest attempt has no matching verified frame manifest');
  }
  const bytes=readSource(path.join(reports,file),'reports/'+file),report=parse(bytes),v=report.verdict;
  assert.equal(manifest.test,report.test,'Script digest on '+group);
  if(!plan){
    const script=group+'.nut',raw=readSource(path.join(gen,script),'reports/'+script);
    assert.equal(sha(raw),report.test,'Generated script changed on '+group);
  }else assert.equal(sha(bytes),original.reports[group].sha256);
  assert.deepEqual(report.packages,profile.gamePackages,'Deployment changed on '+group);
  assert(v.rc===0&&v.checks>0&&!v.capture_errors.length&&!v.failures.length,'Unsuccessful report '+file);
  const pages=expectedPages(keys),list=Object.keys(pages);
  assert.deepEqual(manifest.pages,pages,'Unexpected roster or frame boundaries on '+group);
  assert.deepEqual(v.captures,list,'Unexpected capture order on '+group);
  const forKind=kind=>v.pairs.filter(r=>r.scenario===kind);
  for(const kind of ['field_light','screen_capture'])assert.deepEqual(forKind(kind).map(r=>r.page),list,kind+' '+group);
  for(const kind of ['field_pose','field_loadout'])assert.equal(forKind(kind).length,keys.length*(plan?3:4),kind+' '+group);
  assert.deepEqual(Object.keys(manifest.frames).sort(),list.map(page=>group+'_'+page+'.png').sort());
  meta.reports[group]={file,sha256:sha(bytes),checks:v.checks,test:report.test,common:report.common,
    manifest:manifestName,manifestSha256:queue.get('reports/'+manifestName).sha256};
  meta.totalChecks+=v.checks;
  return {group,manifest,pages,records:v.pairs};
}
function parseLayers(rows,pose,tag){
  const pieces=rows.filter(r=>r.scenario==='field_layers'&&r.key===pose.key).sort((a,b)=>a.segment-b.segment);
  const layers={};
  for(const [i,part] of pieces.entries()){
    assert.equal(+part.segment,i,'Layer segment '+tag);
    for(const item of part.parts.split(',').filter(Boolean)){
      const parts=item.split(':'),[id,brush,k,x,y,flip]=parts;
      assert(parts.length===6&&id&&brush&&!Object.hasOwn(layers,id)&&['0','1'].includes(flip),'Layer '+tag+' '+item);
      assert([k,x,y].every(s=>s!==''&&Number.isFinite(+s))&&+k>0,'Geometry '+tag);
      layers[id]={brush,scale:+k,x:+x,y:+y,flip:+flip};
    }
  }
  assert.equal(Object.keys(layers).length,+pose.layers,'Incomplete layer list '+tag);
  assert.equal(Object.values(layers).filter(r=>/^(ja_|j7_)/.test(r.brush)).length,+pose.artwork);
  assert(+pose.artwork>0&&layers.body&&layers.socket,'Missing J body or pedestal '+tag);
  for(const [k,id] of Object.entries({body:'body',head:'head',weapon:'arms_icon',shield:'shield_icon',socket:'socket',
        front:'pale_mount_front',back:'pale_mount_back',saddle:'pale_mount_saddle'})){
    assert.equal(pose[k],layers[id]?.brush||'none','Brush mismatch '+k+' '+tag);
    if(!layers[id]||pose[k+'Scale']===undefined)continue;
    for(const [key,p] of [['Scale','scale'],['X','x'],['Y','y']])approx(pose[k+key],layers[id][p],.01,tag+' '+k+key);
  }
  meta.layersChecked+=Object.keys(layers).length;
  return layers;
}
function observations(run,page){
  const keys=run.pages[page],rows=run.records.filter(r=>r.page===page);
  const poses=rows.filter(r=>r.scenario==='field_pose'),light=rows.find(r=>r.scenario==='field_light');
  const zoom=page.startsWith('double_')?2:1,night=page.startsWith('night_');
  assert.deepEqual(poses.map(p=>p.key),keys,page+' actor order');
  for(const field of ['actor','tile'])assert.equal(new Set(poses.map(p=>p[field])).size,keys.length,page+' repeated '+field);
  assert(light.comparison==='true'&&light.gameplayNight==='false'&&light.nightSample===String(night));
  assert.equal(light.period!==light.worldPeriod,night,'Wrong light period '+page);
  assert.equal(+light.saturation,night ? 0.5 : 1);
  meta.observations+=keys.length;
  const actors=poses.map((p,i)=>{
    const tag=run.group+' '+page+' '+p.key;
    const row=roster.find(r=>r.key===p.key);
    assert.equal(+p.slot,i,tag);assert.equal(+p.zoom,zoom,tag);
    assert(+p.actor>0&&p.tile&&p.allied==='true',tag);
    assert.equal(p.role,row.role,tag);assert.equal(p.kind,row.kind,tag);
    assert.equal(p.script,row.path,tag);assert.equal(p.mount,row.mount||'none',tag);
    const gearRows=rows.filter(r=>r.scenario==='field_loadout'&&r.key===p.key);
    assert.equal(gearRows.length,1,'Loadout '+tag);
    const {page:ignored,key:ref,scenario,...equipment}=gearRows[0];
    for(const k of ['Mainhand','Offhand','Body','Head','NightEffect'])assert(equipment[k]!==undefined,tag+' '+k);
    const layers=parseLayers(rows,p,tag);
    approx(layers.body.scale,.94*zoom,.003,tag+' body');
    const dx=zoom===2?(i-(keys.length-1)*.5)*430:(+p.worldX-p.focusX)/1.03;
    const dy=zoom===2?35:(+p.focusY-p.worldY)/1.03;
    approx(p.screenX,960+dx,.03,tag+' horizontal origin');approx(p.screenY,540+dy,.03,tag+' vertical origin');
    return {tag,pose:p,layers,equipment,x:Math.round(960+dx),y:Math.round(540+dy),
      offsetX:zoom===2?p.focusX-p.worldX+dx*1.03:0,offsetY:zoom===2?p.focusY-p.worldY-dy*1.03:0};
  });
  return {actors,light,file:run.group+'_'+page+'.png',page};
}
function compare(base,other){
  const tag=other.tag,z=+other.pose.zoom;
  for(const key of ['actor','key','kind','role','script','focusX','focusY','air','assisted','allied','mount','initial'])
    assert.equal(other.pose[key],base.pose[key],tag+' '+key);
  if(other.pose.page.startsWith('night_')){
    for(const key of ['tile','worldX','worldY','col','row','screenX','screenY'])assert.equal(other.pose[key],base.pose[key],tag+' '+key);
  }
  assert.deepEqual(other.equipment,base.equipment,tag+' equipment changed');
  assert.deepEqual(Object.keys(other.layers).sort(),Object.keys(base.layers).sort(),tag+' layer change');
  for(const [id,sourceLayer] of Object.entries(base.layers)){
    const actual=other.layers[id],label=tag+' '+id;
    assert.equal(actual.brush,sourceLayer.brush,label+' brush');assert.equal(actual.flip,sourceLayer.flip,label+' orientation');
    approx(actual.scale,sourceLayer.scale*z,.003,label+' scale');
    approx(actual.x,sourceLayer.x*z+other.offsetX,.15,label+' x');
    approx(actual.y,sourceLayer.y*z+other.offsetY,.15,label+' y');
  }
}

// Confirm the active battlefield is visible at each observed position. Checking hashes
// alone does not catch an introduction dialog in front of a changing battle log.
const idx=(x,y)=>4*(1920*y+x);
function barRows(data,{x,y},night){
  let count=0;
  for(let r=y-119;r<y-105;r++){
    let hits=0;
    for(let k=idx(x-42,r),end=k+81*4;k<end;k+=4){
      const red=data[k],green=data[k+1],blue=data[k+2];
      if(night?(red>26&&red>1.32*green&&red>blue*1.035&&blue>green):
               (red>32&&red>green*2.5&&red>blue*1.65))hits++;
    }
    if(hits>=29)count++;
  }
  return count;
}
async function readPage(run,page){
  const frame=observations(run,page);
  const file=frame.file,folder=source?path.join(source,'frames'):path.join(project,'dist/faction_refs');
  const bytes=readSource(path.join(folder,file),'frames/'+file);
  const digest=queue.get('frames/'+file).sha256;
  assert.equal(digest,run.manifest.frames[file],file+' hash');
  assert(!hashes.has(digest),'Repeated frame '+file);hashes.add(digest);
  const {data,info}=await sharp(bytes).ensureAlpha().raw().toBuffer({resolveWithObject:true});
  assert.deepEqual([info.width,info.height,info.channels],[1920,1080,4],file);
  const record=meta.frames[file]={sha256:digest,group:run.group,page,light:frame.light};
  if(!page.startsWith('double_')){
    record.bars=frame.actors.map(a=>barRows(data,a,page.startsWith('night_')));
    assert(record.bars.every(n=>n>=2),'Missing visible bars on '+file+' '+record.bars.join(' '));
  }
  return {...frame,raw:data};
}
// A second check compares the central torso intensities in the two independent frames.
// Allow small engine rounding differences. These measurements never change a saved crop.
function centralMatch(day,detail,a,b){
  const luma=(img,i)=>img[i]*.25+img[i+1]*.625+img[i+2]*.125;
  let best=-1;
  for(let oy=-4;oy<=4;oy+=2)for(let ox=-4;ox<=4;ox+=2){
    let x=0,y=0,xx=0,yy=0,xy=0,n=0;
    for(let j=-51;j<=12;j+=2)for(let i=-30;i<=30;i+=2){
      const p=luma(day,idx(a.x+i,a.y+j)),zp=idx(b.x+2*i+ox,b.y+2*j+oy);
      const q=(luma(detail,zp)+luma(detail,zp+4)+luma(detail,zp+7680)+luma(detail,zp+7684))*.25;
      x+=p;y+=q;xx+=p*p;yy+=q*q;xy+=p*q;n++;
    }
    const score=(n*xy-x*y)/Math.sqrt(Math.max(1,(n*xx-x*x)*(n*yy-y*y)));
    best=Math.max(best,score);
  }
  return +best.toFixed(3);
}
const payload=new Map();
const cropBox=(p,k)=>({left:p.x-104*k,top:p.y-166*k,width:208*k,height:222*k});
async function crop(frame,box,file){
  const img=sharp(frame.raw,{raw:{width:1920,height:1080,channels:4}}).extract(box);
  const png=await img.png({compressionLevel:3}).toBuffer();
  const bytes=await sharp(png).ensureAlpha().raw().toBuffer();
  for(let i=0;i<box.height;i++){
    const from=idx(box.left,box.top+i),size=box.width*4;
    assert(frame.raw.subarray(from,from+size).equals(bytes.subarray(i*size,(i+1)*size)),file+' pixels');
  }
  payload.set(file,png);
  return {file,box,sha256:sha(png),frame:frame.file};
}
function poseView(p){
  return {x:p.x,y:p.y,page:p.pose.page,id:p.pose.actor,tile:p.pose.tile,scale:+p.pose.zoom,
    world:[+p.pose.worldX,+p.pose.worldY],focus:[+p.pose.focusX,+p.pose.focusY],
    offset:[+p.offsetX.toFixed(3),+p.offsetY.toFixed(3)],layers:p.layers};
}
async function processPage(run,num){
  const suffix=n2(num),id=n2(meta.jobs.length+1);
  const [day,night,adj,...double]=await Promise.all(['normal_','night_','adjacent_',...(plan?[]:['double_','double_'])]
    .map((prefix,i)=>readPage(run,prefix+suffix+(i>2?'_'+n2(i-2):''))));
  const counts=day.actors.length;
  for(const alt of [adj,...double])for(const key of ['light','saturation','period','worldPeriod'])
    assert.equal(alt.light[key],day.light[key],alt.file+' '+key);
  const job={id,group:run.group,normal:day.file,night:night.file,adjacent:adj.file,double:double.map(f=>f.file),
    board:'boards/'+id+'.png',units:[]};
  const xs=adj.actors.map(p=>p.x),ys=adj.actors.map(p=>p.y);
  const lineBox={left:Math.min(...xs)-111,top:Math.min(...ys)-169,
    width:Math.max(...xs)-Math.min(...xs)+222,height:Math.max(...ys)-Math.min(...ys)+228};
  if(!plan)job.line=await crop(adj,lineBox,'lines/'+id+'.png');
  else {
    const j=original.jobs.find(j=>j.id===id);
    job.line={file:j.strip,box:j.lineBox};
  }
  const pageActors=new Set();
  for(let i=0;i<counts;i++){
    const base=day.actors[i],moon=night.actors[i],line=adj.actors[i];
    const key=base.pose.key,u=names[units.size];
    assert.equal(u.key,key,'Wrong role order '+key);
    assert(!units.has(key)&&!pageActors.has(base.pose.actor),'Repeated identity '+key);
    units.add(key);pageActors.add(base.pose.actor);
    compare(base,moon);compare(base,line);
    if(i){
      const prev=adj.actors[i-1].pose;
      assert(Math.abs(line.pose.worldX-prev.worldX)===120&&Math.abs(line.pose.worldY-prev.worldY)===40,'Neighbour '+key);
    }
    const item={id:u.id,key,name:u.name,mount:u.mount,mountName:u.mountName,category:u.category,label:u.label,
      role:u.role,kind:u.kind,actor:base.pose.actor,equipment:base.equipment,air:base.pose.air==='true',
      normal:poseView(base),night:poseView(moon),adjacent:poseView(line)};
    if(!plan){
      const detail=double[Math.floor(i/4)],p=detail.actors[i%4];
      compare(base,p);
      assert.equal(line.pose.worldX,p.pose.worldX,'Detail row X '+key);
      assert.equal(+line.pose.worldY-Number(p.pose.worldY),640,'Detail row Y '+key);
      const match=centralMatch(day.raw,detail.raw,base,p);
      assert(match>=.25,'Inspect the actual double frame for '+u.id+' '+detail.file+' (core similarity '+match+')');
      item.double=poseView(p);item.similarity=match;
      [item.dayCrop,item.nightCrop,item.detailCrop]=await Promise.all([
        crop(day,cropBox(base,1),'one/'+u.id+'.png'),crop(night,cropBox(moon,1),'night/'+u.id+'.png'),
        crop(detail,cropBox(p,2),'two/'+u.id+'.png')]);
    }else{
      item.dayCrop={file:u.crop};item.nightCrop={file:u.nightCrop};
    }
    job.units.push(item);
  }
  meta.jobs.push(job);
  if(!plan){
    const board=await contact(job);payload.set(job.board,board);job.boardSha256=sha(board);
    console.log('Sheet',job.id,job.units[0].id+'–'+job.units.at(-1).id,'lowest core similarity',Math.min(...job.units.map(u=>u.similarity)));
  }
}
async function contact(job){
  const W=416,H=444,G=12,step=W+G,top=92,rowStep=H+64;
  const width=step*4+G,height=top+rowStep*2+8;
  const board=createCanvas(width,height),ctx=board.getContext('2d'),imgs=[];
  function paint(x,y,w,h,color){ctx.fillStyle=color;ctx.fillRect(x,y,w,h);}
  function put(text,x,y,size,color='#eeeade',weight=400,max=width-60){
    ctx.font=weight+' '+size+'px "Segoe UI","Microsoft YaHei",sans-serif';ctx.fillStyle=color;
    ctx.fillText(text,x,y,max);
  }
  paint(0,0,width,height,'#111d1b');paint(18,18,4,52,'#e3b775');
  put('Engine 2×   /   '+job.units[0].id+' – '+job.units.at(-1).id,39,39,25,'#f4eee0',700);
  put('Same actors and loadouts as the field view. Each tile preserves the original game pixels.',39,66,16,'#b6cdc0');
  put('STUDY  J     /     '+job.id+'  OF  16',width-231,46,16,'#eac185',700);
  for(const [i,u] of job.units.entries()){
    const x=G+step*(i%4),y=top+Math.floor(i/4)*rowStep;
    paint(x,y,W,43,'#233632');
    put(u.id,x+12,y+28,17,'#edc782',700,47);
    const title=u.name.split(' · ')[0]+(u.mountName?'    /    '+u.mountName:'');
    put(title,x+62,y+28,17,'#f4eee0',700,W-74);
    imgs.push({input:payload.get(u.detailCrop.file),left:x,top:y+43});
  }
  if(job.units.length===7){
    const x=G+step*3,y=top+rowStep;
    put('END OF ROSTER',x+26,y+220,18,'#eac185',700);
    put('127 appearances across 16 sheets',x+26,y+252,16,'#b6cdc0');
  }
  return sharp(board.toBuffer('image/png')).composite(imgs).png({compressionLevel:3}).toBuffer();
}
function renderPage(){
  const jobs=meta.jobs.map(job=>({
    id:job.id,group:job.group,board:job.board,line:job.line.file,lineWidth:job.line.box.width,normal:job.normal,
    adjacent:job.adjacent,night:job.night,manifest:meta.reports[job.group].manifest,report:meta.reports[job.group].file,
    units:job.units.map(u=>({
      id:u.id,name:u.name,category:u.category,key:u.key,actor:u.actor,label:u.label,mount:u.mount,mountName:u.mountName,
      air:u.air,day:u.dayCrop.file,night:u.nightCrop.file,double:u.detailCrop?.file,full:u.detailCrop?.frame,
      center:u.adjacent.x-job.line.box.left,gear:u.equipment,layers:Object.keys(u.normal.layers).length,
      scale:[u.normal,u.double].filter(Boolean).map(p=>p.layers.body.scale.toFixed(2)+'×').join(' → ')
    }))
  }));
  const data=JSON.stringify({preview:!!plan,frames:hashes.size,jobs}).replace(/</g,'\\u003c');
  assert(template.includes('/*EVIDENCE*/null'),'Missing gallery data marker');
  return template.replace('/*EVIDENCE*/null',()=>data);
}
function checkArchive(){
  const info=json(out('checks.json'));
  const verifyHash=(file,digest)=>assert.equal(sha(read(out(file))),digest,'Changed archive item '+file);
  assert.deepEqual(info.packages,profile.gamePackages);
  assert.deepEqual(json(out('reports/provenance.json')).gamePackages,info.packages);
  assert.equal(info.units,127);
  assert.equal(info.observations,508);
  assert.equal(info.jobs.length,16);
  assert.equal(Object.keys(info.frames).length,80);
  verifyHash('reports/roster.json',info.rosterSha256);
  for(const [group,report] of Object.entries(info.reports)){
    verifyHash('reports/'+report.file,report.sha256);
    verifyHash('reports/'+report.manifest,report.manifestSha256);
    verifyHash('reports/'+group+'.nut',report.test);
  }
  for(const [file,entry] of Object.entries(info.frames))verifyHash('frames/'+file,entry.sha256);
  for(const j of info.jobs){
    verifyHash(j.board,j.boardSha256);verifyHash(j.line.file,j.line.sha256);
    for(const u of j.units)for(const entry of [u.dayCrop,u.detailCrop,u.nightCrop])
      verifyHash(entry.file,entry.sha256);
  }
}
async function verify(html=null){
  if(!html)checkArchive();
  const {chromium}=require('playwright'),{pathToFileURL}=require('node:url');
  const pathTo=html?root:out(),url=pathToFileURL(path.join(pathTo,'index.html')).href;
  const browser=await chromium.launch({channel:'msedge',headless:true});
  try{
    for(const [width,height,dpr] of [[1440,960,1],[390,844,2]]){
      const page=await browser.newPage({viewport:{width,height},deviceScaleFactor:dpr});
      const errors=[];
      page.on('pageerror',err=>errors.push(err.message));
      page.on('requestfailed',r=>errors.push(r.url()));
      await page.goto(url+'#071');
      if(html)await page.setContent(html,{waitUntil:'load'});
      await page.waitForSelector('#serial');
      const first=await page.locator('#serial').textContent();
      assert.equal(first,'071','Deep link failed');
      const result=await page.evaluate(async preview=>{
        const links=new Set(),seen=[],elements=[...document.querySelectorAll('#roster button')];
        const $=id=>document.getElementById(id);
        for(const b of elements){
          b.click();
          const id=b.dataset.id;
          if(location.hash!=='#'+id||$('serial').textContent!==id||b.getAttribute('aria-current')!=='true')throw Error('selection '+id);
          const images=['day','night','line'];
          if(!preview)images.push('double');
          await Promise.all(images.map(key=>$(key).decode()));
          for(const k of images){
            const pic=$(k);
            if(!pic.naturalWidth||!pic.offsetWidth)throw Error('image '+k+' '+id);
            if(k!=='line'&&!pic.src.endsWith('/'+id+'.png'))throw Error('wrong image '+k+' '+id);
            if(Math.abs(pic.getBoundingClientRect().width*devicePixelRatio-pic.naturalWidth)>1)throw Error('size '+k+' '+id);
          }
          if(!preview&&$('double').naturalWidth!==2*$('day').naturalWidth)throw Error('detail size '+id);
          if(document.documentElement.scrollWidth>innerWidth+1)throw Error('viewport '+id);
          for(const a of document.links)links.add(a.getAttribute('href'));
          seen.push(id);
        }
        $('fit').click();
        if(document.documentElement.scrollWidth>innerWidth+1)throw Error('fit');
        $('native').click();
        return {links:[...links],seen};
      },!!html);
      assert.deepEqual(result.seen,names.map(n=>n.id));
      for(const f of result.links)assert(fs.statSync(path.join(pathTo,f)).size>0,'Missing '+f);
      await page.locator('#search').fill('飞龙');
      assert((await page.locator('#roster button').count())>0);
      await page.locator('#search').fill('071');await page.keyboard.press('Enter');
      assert.equal(await page.locator('#serial').textContent(),'071');
      await page.keyboard.press('Escape');await page.keyboard.press('ArrowRight');
      assert.equal(await page.locator('#serial').textContent(),'072');
      assert.deepEqual(errors,[]);
      console.log('Checked',width+'×'+height,result.seen.length,'identities and',result.links.length,'file links');
      await page.close();
    }
  }finally{await browser.close();}
}
async function main(){
  new (require('node:vm').Script)(template.split('<script>')[1].split('</script>')[0]);
  if(opts.verify)return verify();
  const split=plan?70:64;
  for(const [i,group] of groupNames.entries()){
    const keys=names.slice(i?split:0,i?127:split).map(v=>v.key);
    const run=setup(group,keys);
    for(let n=1;n<=Math.ceil(keys.length/(plan?10:8));n++)await processPage(run,n);
  }
  meta.units=units.size;
  assert.equal(meta.units,127);assert.equal(hashes.size,plan?39:80);
  assert.equal(meta.jobs.length,plan?13:16);assert.equal(meta.observations,plan?381:508);
  assert.equal(new Set(Object.values(meta.reports).map(r=>r.common)).size,1,'Different common test framework');
  const summary={units:meta.units,frames:hashes.size,pages:meta.jobs.length,observations:meta.observations,
    layers:meta.layersChecked,checks:meta.totalChecks};
  console.log(JSON.stringify(summary));
  const html=renderPage();
  if(opts.preview)return verify(html);
  if(plan||opts.audit)return;
  for(const d of ['reports','frames','one','two','night','lines','boards'])fs.mkdirSync(out(d),{recursive:true});
  for(const [file,item] of queue){
    const bytes=read(item.path);
    assert.equal(sha(bytes),item.sha256,'Evidence changed during export '+file);
    if(path.resolve(item.path)!==path.resolve(out(file)))fs.writeFileSync(out(file),bytes);
  }
  fs.writeFileSync(out('reports/roster.json'),rosterBytes);
  fs.writeFileSync(out('reports/provenance.json'),read(path.join(root,'provenance.json')));
  for(const [file,bytes] of payload)fs.writeFileSync(out(file),bytes);
  fs.writeFileSync(out('checks.json'),JSON.stringify(meta,null,2)+'\n','utf8');
  fs.writeFileSync(out('index.html'),html,'utf8');
  console.log('Verified game capture archive saved to',out('index.html'));
}
main().catch(err=>{console.error(err);process.exitCode=1});
