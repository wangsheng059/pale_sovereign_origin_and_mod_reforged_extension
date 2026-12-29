// Read the paired g174 client captures and produce a local, pixel-preserving head-size review.
// Run with no arguments after both captures. --plan checks labels and template only.
// --audit checks both sets without writing. --archived rebuilds from saved evidence.
// --verify opens only the existing offline gallery in headless Edge.
'use strict';
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const assert=require('node:assert/strict'),sharp=require('sharp');
const {createCanvas}=require('@napi-rs/canvas');
const {values:opt}=require('node:util').parseArgs({options:{
  old:{type:'string',default:'g174agobold'},new:{type:'string',default:'g174agobfinal'},
  out:{type:'string'},archived:{type:'boolean'},plan:{type:'boolean'},audit:{type:'boolean'},verify:{type:'boolean'}
}});
const mod=path.resolve(__dirname,'../..');
const root=path.resolve(mod,'../claude_project/验收归档/V6.0/J版全量复验');
const out=path.resolve(opt.out||path.join(root,'goblins')),dest=(...s)=>path.join(out,...s);
const read=file=>fs.readFileSync(file),parse=bytes=>JSON.parse(bytes.toString('utf8').replace(/^\uFEFF/,''));
const sha=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
const idx=n=>String(n).padStart(2,'0');
const current=parse(read(fs.existsSync(dest('provenance.json'))?dest('provenance.json'):path.join(root,'provenance.json')));
const priorPath=path.join(root,'previous_goblin.json'),hasPrior=fs.existsSync(priorPath);
const original=hasPrior?parse(read(priorPath)):current;
assert.match(original.candidate.commit,/^c6ce9c6e/,'Expected the c6ce9c6e baseline');
const input=read(opt.archived?dest('reports/goblin_trials.json'):path.join(mod,'tools/faction_tests/goblin_trials.json'));
const roster=parse(input);
const template=read(path.join(__dirname,'goblin_review.html')).toString('utf8');
const names={
  goblin_fighter:'地精散兵',goblin_ambusher:'地精伏击者',goblin_fighter_low:'地精散兵',goblin_ambusher_low:'地精伏击者',
  goblin_leader:'地精督军',goblin_shaman:'地精萨满',goblin_infantry_sapper:'地精工兵',
  goblin_bat_tamer:'暗洞驯蝠手',goblin_poisoner:'王庭毒匠',goblin_beast_scout:'狼蛛斥候',
  goblin_king_boss:'地精国王',goblin_arch_shaman_boss:'地精大萨满',goblin_marshal_boss:'地精元帅',
  goblin_bat_rider:'地精暗洞蝠骑手',goblin_sky_hunter:'地精猎空蝠骑'
};
const refRole={goblin_king_boss:'goblin_leader',goblin_marshal_boss:'goblin_leader',
  goblin_arch_shaman_boss:'goblin_shaman',goblin_infantry_sapper:'goblin_fighter',
  goblin_bat_tamer:'goblin_fighter',goblin_poisoner:'goblin_ambusher',goblin_beast_scout:'goblin_fighter',
  goblin_bat_rider:'goblin_ambusher',goblin_sky_hunter:'goblin_fighter'};
const mounts={sky_hunter_bat:'猎空巨蝠',cave_bat:'暗洞巨蝠',giant_spider:'暗洞巨蛛',
  venomfang_spider:'毒牙蛛魔',frenzied_direwolf:'狂暴恐狼'};
const rows=roster.map((r,i)=>{
  assert(names[r.role]&&(!r.mount||mounts[r.mount]),'Unknown roster row '+r.key);
  const bare=r.key.startsWith('bare_'),vanilla=!refRole[r.role];
  const reference=(bare?'bare_':'')+(refRole[r.role]||r.role);
  return {...r,id:idx(i+1),batch:idx(Math.floor(i/8)+1),bare,vanilla,reference,
    name:names[r.role]+(r.role.endsWith('_low')?' · Low':'')+(r.mount?' / '+mounts[r.mount]:'')};
});
const byKey=new Map(rows.map(r=>[r.key,r]));
assert.equal(rows.length,32);assert.equal(byKey.size,rows.length);
for(const r of rows)assert(byKey.get(r.reference)?.vanilla,'Missing counterpart for '+r.key);
const manifest={version:1,oldCommit:original.candidate.commit,rosterSha256:sha(input),reports:{},frames:{},rows,
  sheets:[],checks:0,observations:0,layers:0};
const files=new Map([['reports/goblin_trials.json',input]]),sourceFiles=new Map();
const groupNames=[opt.old,opt.new],tags=['before','after'];
assert(groupNames.every(n=>/^g174a[A-Za-z0-9]+$/.test(n))&&new Set(groupNames).size===2);
const near=(actual,expected,tolerance,label)=>assert(Number.isFinite(+actual)&&Math.abs(+actual-expected)<=tolerance,
  label+' observed '+actual+', expected '+expected);
function source(file,target){
  const bytes=read(file);
  sourceFiles.set(target,{file,digest:sha(bytes)});
  return bytes;
}
function pages(){
  const result={};
  for(let i=0;i<rows.length;i+=8){
    const members=rows.slice(i,i+8).map(r=>r.key),n=rows[i].batch;
    for(const type of ['normal','night','adjacent'])result[type+'_'+n]=members;
    result['double_'+n+'_01']=members.slice(0,4);
    result['double_'+n+'_02']=members.slice(4);
  }
  return result;
}
function loadRun(group,tag){
  const runs=opt.archived?dest('reports'):path.join(mod,'dist/faction_runs');
  const generated=opt.archived?runs:path.join(runs,'generated');
  const info=group+'.frames.json',record=parse(source(path.join(generated,info),'reports/'+info));
  const filename=record.report;
  assert.match(filename,new RegExp('^\\d{8}_\\d{6}_'+group+'\\.json$'));
  if(!opt.archived)assert.equal(filename,fs.readdirSync(runs).filter(f=>f.endsWith('_'+group+'.json')).sort().at(-1),
    'The latest probe is missing valid captures for '+group);
  const report=parse(source(path.join(runs,filename),'reports/'+filename)),v=report.verdict;
  const script=source(path.join(generated,group+'.nut'),'reports/'+group+'.nut');
  assert.equal(record.test,report.test);assert.equal(sha(script),report.test);
  assert.match(script.toString('utf8'),/local explicitJ = false;/,'The review must use native, equipped units');
  assert.equal(Object.keys(report.packages).length,19);
  if(tag==='before')assert.deepEqual(report.packages,original.gamePackages,'Wrong previous build');
  if(tag==='after'&&hasPrior){
    assert.deepEqual(report.packages,current.gamePackages,'New capture differs from the current gallery build');
    manifest.newCommit=current.candidate.commit;
  }
  assert(v.rc===0&&v.checks>0&&!v.failures.length&&!v.capture_errors.length,filename);
  const expected=pages(),sequence=Object.keys(expected);
  assert.deepEqual(record.pages,expected);
  assert.deepEqual(v.captures,sequence);
  for(const kind of ['field_light','screen_capture'])assert.deepEqual(v.pairs.filter(r=>r.scenario===kind).map(r=>r.page),sequence);
  for(const kind of ['field_pose','field_loadout'])assert.equal(v.pairs.filter(r=>r.scenario===kind).length,rows.length*4);
  assert.equal(Object.keys(record.frames).length,sequence.length);
  manifest.reports[tag]={group,filename,sha256:sourceFiles.get('reports/'+filename).digest,
    framesManifest:info,manifestSha256:sourceFiles.get('reports/'+info).digest,
    test:report.test,common:report.common,checks:v.checks,packages:report.packages};
  manifest.checks+=v.checks;
  return {group,tag,records:v.pairs,expected,record,seen:new Set()};
}
function layersFor(rows,pose,label){
  const parts=rows.filter(r=>r.scenario==='field_layers'&&r.key===pose.key).sort((a,b)=>a.segment-b.segment);
  const layers={};
  for(const [j,r] of parts.entries()){
    assert.equal(+r.segment,j,label);
    for(const s of r.parts.split(',').filter(Boolean)){
      const a=s.split(':'),[id,brush,k,x,y,flip]=a;
      assert(a.length===6&&id&&brush&&!Object.hasOwn(layers,id)&&['0','1'].includes(flip),label+' '+s);
      assert([k,x,y].every(n=>n!==''&&Number.isFinite(+n))&&+k>0,label);
      layers[id]={brush,scale:+k,x:+x,y:+y,flip:+flip};
    }
  }
  assert.equal(Object.keys(layers).length,+pose.layers,label);
  assert(layers.body&&layers.socket&&layers.head,label+' missing visible head, torso or base');
  assert(!Object.values(layers).some(l=>/^(j7_|ja_)/.test(l.brush))&&+pose.artwork===0,label+' study art active');
  for(const [name,id] of Object.entries({body:'body',head:'head',socket:'socket',weapon:'arms_icon',shield:'shield_icon',
    front:'pale_mount_front',back:'pale_mount_back',saddle:'pale_mount_saddle'}))assert.equal(pose[name],layers[id]?.brush||'none',label+' '+name);
  manifest.layers+=Object.keys(layers).length;
  return layers;
}
function observe(run,page){
  const keys=run.expected[page],items=run.records.filter(r=>r.page===page),poses=items.filter(r=>r.scenario==='field_pose');
  const light=items.find(r=>r.scenario==='field_light'),night=page.startsWith('night_'),zoom=page.startsWith('double_')?2:1;
  assert(light.comparison==='true'&&light.gameplayNight==='false'&&light.nightSample===String(night));
  assert.equal(+light.saturation,night?.5:1);
  assert.deepEqual(poses.map(r=>r.key),keys);
  assert.equal(new Set(poses.map(r=>r.actor)).size,keys.length);
  assert.equal(new Set(poses.map(r=>r.tile)).size,keys.length);
  const records=poses.map((p,i)=>{
    const u=byKey.get(p.key),tag=run.group+'/'+page+'/'+p.key;
    assert.equal(+p.zoom,zoom);assert.equal(+p.slot,i);
    assert.equal(p.kind,u.kind);assert.equal(p.script,u.path);assert.equal(p.role,u.role);assert.equal(p.mount,u.mount||'none',tag);
    assert(+p.actor>0&&p.tile,tag);
    const loads=items.filter(r=>r.scenario==='field_loadout'&&r.key===u.key);
    assert.equal(loads.length,1);
    const {page:unused,key,scenario,...gear}=loads[0];
    assert(gear.Head&&gear.Body&&gear.Mainhand&&gear.Offhand,tag);
    const layers=layersFor(items,p,tag);
    if(u.bare)assert(gear.Head==='none'&&!layers.helmet,tag+' requested a bare head');
    if(u.vanilla)assert(/^bust_goblin_/.test(layers.head.brush),tag+' reference head changed');
    const dx=zoom===2?(i-(keys.length-1)*.5)*430:(p.worldX-p.focusX)/1.03;
    const dy=zoom===2?35:(p.focusY-p.worldY)/1.03;
    near(p.screenX,960+dx,.035,tag);near(p.screenY,540+dy,.035,tag);
    ++manifest.observations;
    return {tag,actor:p.actor,x:Math.round(960+dx),y:Math.round(540+dy),zoom,gear,layers,
      shift:zoom===2?[p.focusX-p.worldX+dx*1.03,p.focusY-p.worldY-dy*1.03]:[0,0],pose:p};
  });
  return {page,light,records};
}
async function loadPage(run,page){
  const file=run.group+'_'+page+'.png',folder=opt.archived?dest('frames'):path.join(mod,'dist/faction_refs');
  const data=source(path.join(folder,file),'frames/'+file),digest=sha(data);
  assert.equal(digest,run.record.frames[file],file);
  assert(!run.seen.has(digest),'Repeated client frame '+file);run.seen.add(digest);
  const {data:raw,info}=await sharp(data).ensureAlpha().raw().toBuffer({resolveWithObject:true});
  assert.deepEqual([info.width,info.height,info.channels],[1920,1080,4]);
  const observed=observe(run,page);
  manifest.frames[file]={group:run.group,page,sha256:digest,light:observed.light};
  return {...observed,file,raw};
}
function compare(a,b){
  const p=a.pose,q=b.pose,z=b.zoom;
  for(const k of ['actor','key','role','kind','script','mount','initial','allied','air','focusX','focusY'])assert.equal(p[k],q[k],b.tag+' '+k);
  assert.deepEqual(a.gear,b.gear,b.tag+' loadout changed');
  assert.deepEqual(Object.keys(a.layers).sort(),Object.keys(b.layers).sort(),b.tag);
  for(const [id,base] of Object.entries(a.layers)){
    const l=b.layers[id],label=b.tag+' '+id;
    assert.equal(l.brush,base.brush,label);assert.equal(l.flip,base.flip,label);
    near(l.scale,base.scale*z,.005,label+' scale');
    near(l.x,base.x*z+b.shift[0],.16,label+' x');near(l.y,base.y*z+b.shift[1],.16,label+' y');
  }
}
// Independently check the observed body in the two camera frames. Small fractional
// offsets are expected from the rasterizer. Never align, transform or sharpen a saved crop.
function centralMatch(day,zoom,a,z){
  const readLuma=(img,p)=>img[p]*.25+img[p+1]*.625+img[p+2]*.125;
  let best=-1;
  for(let oy=-4;oy<=4;oy+=2)for(let ox=-4;ox<=4;ox+=2){
    let sx=0,sy=0,xx=0,yy=0,xy=0,n=0;
    for(let j=-51;j<=12;j+=2)for(let i=-30;i<=30;i+=2){
      const ix=4*((a.y+j)*1920+a.x+i),iz=4*((z.y+j*2+oy)*1920+z.x+i*2+ox);
      const x=readLuma(day,ix),y=(readLuma(zoom,iz)+readLuma(zoom,iz+4)+readLuma(zoom,iz+7680)+readLuma(zoom,iz+7684))/4;
      sx+=x;sy+=y;xx+=x*x;yy+=y*y;xy+=x*y;n++;
    }
    best=Math.max(best,(n*xy-sx*sy)/Math.sqrt(Math.max(1,(n*xx-sx*sx)*(n*yy-sy*sy))));
  }
  return +best.toFixed(3);
}
const size={one:[208,222],night:[208,222],two:[416,444],face:[220,238]};
async function crop(frame,left,top,width,height,file){
  const box={left:Math.round(left),top:Math.round(top),width,height};
  const bytes=await sharp(frame.raw,{raw:{width:1920,height:1080,channels:4}}).extract(box).png({compressionLevel:3}).toBuffer();
  const check=await sharp(bytes).ensureAlpha().raw().toBuffer();
  for(let j=0;j<height;j++){
    const src=4*((box.top+j)*1920+box.left),dst=j*width*4;
    assert(frame.raw.subarray(src,src+width*4).equals(check.subarray(dst,dst+width*4)),file+' changed pixels');
  }
  files.set(file,bytes);
  return {file,frame:frame.file,box,sha256:sha(bytes)};
}
async function batch(run,n){
  const batch=idx(n),tag=run.tag;
  const [day,night,adj,...details]=await Promise.all(['normal_'+batch,'night_'+batch,'adjacent_'+batch,
    'double_'+batch+'_01','double_'+batch+'_02'].map(page=>loadPage(run,page)));
  const xs=adj.records.map(v=>v.x),ys=adj.records.map(v=>v.y);
  const start=Math.min(...xs)-115;
  const strip=await crop(adj,start,Math.min(...ys)-170,Math.max(...xs)-start+115,
    Math.max(...ys)-Math.min(...ys)+230,'lines/'+tag+'-'+batch+'.png');
  for(const [i,a] of day.records.entries()){
    const b=night.records[i],c=adj.records[i],zoom=details[Math.floor(i/4)],z=zoom.records[i%4];
    const row=byKey.get(a.pose.key);
    assert.equal(row.batch,batch);
    const similarity=centralMatch(day.raw,zoom.raw,a,z);
    assert(similarity>=.25,'Inspect the actual double frame for '+a.tag+' (core similarity '+similarity+')');
    for(const other of [b,c,z])compare(a,other);
    assert.equal(a.pose.tile,b.pose.tile);assert.equal(a.x,b.x);assert.equal(a.y,b.y);
    if(i){
      const prev=adj.records[i-1].pose;
      assert.equal(Math.abs(c.pose.worldX-prev.worldX),120);
      assert.equal(Math.abs(c.pose.worldY-prev.worldY),40);
    }
    const result=row[tag]={group:run.group,actor:a.actor,similarity,sets:{normal:a,night:b,adjacent:c,double:z},
      gear:a.gear,helmet:a.layers.helmet?.brush||'none',head:a.layers.head.brush,
      status:a.layers.helmet?'Helmet':a.gear.Head==='none'?'Bare':'Equipped · hidden',
      line:strip,lineX:c.x-start};
    const focalX=z.x+2*a.layers.body.x/1.03,focalY=z.y-2*a.layers.body.y/1.03;
    const locations={one:[day,a.x-104,a.y-166],night:[night,b.x-104,b.y-166],two:[zoom,z.x-208,z.y-332],
      face:[zoom,focalX-110,focalY-205]};
    for(const [type,[frame,x,y]] of Object.entries(locations))
      result[type]=await crop(frame,x,y,...size[type],type+'/'+tag+'-'+row.id+'.png');
  }
}
function columns(u){
  // Controls have their own subjects in both builds. Do not repeat the after crop as a third independent sample.
  const ref=byKey.get(u.reference),src=u.vanilla?null:ref.after;
  return [src,u.before,u.after];
}
async function sheet(page){
  const captions=['VANILLA REFERENCE','BEFORE','AFTER'];
  const margin=18,col=228,panel=col*3+10,height=346,top=95;
  const width=panel*2+margin*3;
  const c=createCanvas(width,top+4*height+12),ctx=c.getContext('2d'),tiles=[];
  const text=(t,x,y,pt,color='#eee9db',bold=false,max=width-50)=>{
    ctx.font=(bold?'700 ':'400 ')+pt+'px "Segoe UI","Microsoft YaHei",sans-serif';
    ctx.fillStyle=color;ctx.fillText(t,x,y,max);
  };
  const bg=(x,y,w,h,color)=>{ctx.fillStyle=color;ctx.fillRect(x,y,w,h)};
  bg(0,0,width,c.height,'#101b18');bg(18,19,4,52,'#efbe80');
  text('Goblin heads    /    '+page[0].id+' – '+page.at(-1).id,38,39,26,'#f1eadb',true);
  text('Engine 2× captures at native pixel size. Each build and each bare-head trial has its own actors.',38,68,16,'#abc4b4');
  text('SET  '+page[0].batch+'    /    04',width-164,43,16,'#efbe80',true);
  for(const [j,u] of page.entries()){
    const x=margin+(j%2)*(panel+margin),y=top+Math.floor(j/2)*height;
    bg(x,y,panel,333,'#1a2b25');bg(x,y,panel,34,'#243932');
    text(u.id,x+10,y+24,16,'#efbe80',true);text(u.name,x+52,y+24,16,'#fff3dd',true,410);
    text(u.bare?'BARE TRIAL':u.vanilla?'CONTROL':'FIELD KIT',x+panel-112,y+23,13,'#adc4b4',true);
    for(const [k,d] of columns(u).entries()){
      const sx=x+9+col*k;
      text(captions[k],sx,y+55,13,'#efbe80',true);
      if(d){
        tiles.push({input:files.get(d.face.file),left:sx,top:y+63});
        text((k===0?byKey.get(u.reference).name+' · ':'')+d.status+'  /  '+d.actor,sx,y+322,13,'#cddece',false,218);
      }else{
        text('Vanilla control',sx+11,y+147,17,'#efbe80',true);
        text('Compare the two runs',sx+11,y+171,14,'#abc4b4');
        text('of this reference role.',sx+11,y+190,14,'#abc4b4');
      }
    }
  }
  const result=await sharp(c.toBuffer('image/png')).composite(tiles).png().toBuffer(),file='boards/'+page[0].batch+'.png';
  files.set(file,result);manifest.sheets.push({file,sha256:sha(result),ids:page.map(u=>u.id)});
}
function viewData(){
  const simplify=record=>{
    if(!record)return null;
    const {group,actor,gear,head,helmet,status,one,two,face,night,line,lineX}=record;
    return {group,actor,gear,head,helmet,status,one,two,face,night,line,lineX};
  };
  return rows.map(u=>({id:u.id,key:u.key,name:u.name,role:u.role,mount:u.mount||'',bare:u.bare,batch:u.batch,
    vanilla:u.vanilla,reference:byKey.get(u.reference).id,columns:columns(u).map(simplify)}));
}
function html(){
  const data=JSON.stringify({rows:viewData(),reports:manifest.reports,sizes:size}).replace(/</g,'\\u003c');
  return template.replace('/*CAPTURES*/null',()=>data);
}
async function verify(){
  const {chromium}=require('playwright'),{pathToFileURL}=require('node:url');
  const browser=await chromium.launch({channel:'msedge',headless:true});
  try{
    for(const width of [1500,390]){
      const pg=await browser.newPage({viewport:{width,height:930}}),errors=[];
      pg.on('pageerror',e=>errors.push(e.message));pg.on('requestfailed',r=>errors.push(r.url()));
      await pg.goto(pathToFileURL(dest('index.html')).href);
      const result=await pg.evaluate(async()=>{
        const seen=[],hrefs=new Set();
        for(const btn of document.querySelectorAll('#roster button')){
          btn.click();
          for(const b of document.querySelectorAll('#modes button')){
            b.click();
            await Promise.all(Array.from(document.images,im=>im.decode()));
            if(document.documentElement.scrollWidth>innerWidth+1)throw Error('Overflow at '+btn.dataset.id);
            if(location.hash!=='#'+btn.dataset.id)throw Error('Wrong row '+btn.dataset.id);
            for(const a of document.links)hrefs.add(a.getAttribute('href'));
            for(const im of document.querySelectorAll('img.native'))
              if(im.offsetWidth!==im.naturalWidth||im.offsetHeight!==im.naturalHeight)throw Error('Scaled '+im.src);
          }
          seen.push(btn.dataset.id);
        }
        return {seen,hrefs:Array.from(hrefs)};
      });
      assert.deepEqual(result.seen,rows.map(r=>r.id));
      for(const file of result.hrefs)assert(fs.statSync(dest(file)).size>0,file);
      assert.deepEqual(errors,[]);console.log(width+'px',result.seen.length,'entries,',result.hrefs.length,'links');await pg.close();
    }
  }finally{await browser.close()}
}
async function main(){
  assert(template.includes('/*CAPTURES*/null'));
  new (require('node:vm').Script)(template.split('<script>')[1].split('</script>')[0]);
  if(opt.verify)return verify();
  if(opt.plan){
    console.log(rows.length,'subjects;',rows.filter(u=>u.bare).length,'bare-head trials;',rows.filter(u=>u.vanilla).length,'controls;',Object.keys(pages()).length,'frames per build');
    return;
  }
  for(const [i,g] of groupNames.entries()){
    const run=loadRun(g,tags[i]);
    for(let n=1;n<=4;n++)await batch(run,n);
  }
  const packages=manifest.reports.after.packages;
  manifest.changed=Object.keys(packages).filter(name=>packages[name]!==original.gamePackages[name]);
  assert(manifest.changed.length>0,'No changed package in second capture');
  assert.equal(manifest.observations,rows.length*8);
  for(const u of rows){
    u.equipmentChanges=Object.keys(u.before.gear).filter(k=>u.before.gear[k]!==u.after.gear[k]);
    u.referenceId=byKey.get(u.reference).id;
  }
  for(let i=0;i<rows.length;i+=8)await sheet(rows.slice(i,i+8));
  files.set('index.html',Buffer.from(html()));
  files.set('checks.json',Buffer.from(JSON.stringify(manifest,null,2)+'\n'));
  if(!opt.audit){
    for(const [file,{file:src,digest}] of sourceFiles){
      const buf=read(src);assert.equal(sha(buf),digest,'Source changed '+src);
      if(path.resolve(src)!==dest(file))files.set(file,buf);
    }
    for(const [file,buf] of files){
      const output=dest(file);fs.mkdirSync(path.dirname(output),{recursive:true});
      fs.writeFileSync(output,buf);
      assert.equal(sha(read(output)),sha(buf),'Save mismatch '+file);
    }
  }
  console.log(opt.audit?'Validated':'Saved',out,rows.length,'roles in two runs,',Object.keys(manifest.frames).length,
    'originals,',manifest.observations,'poses,',manifest.layers,'layers,',manifest.checks,'in-game checks');
}
main().catch(e=>{console.error(e);process.exitCode=1});
