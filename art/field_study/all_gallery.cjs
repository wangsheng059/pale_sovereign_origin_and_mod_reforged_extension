// Build the offline combat gallery directly from the logged camera, sprites and client frames.
// Run node art/field_study/all_gallery.cjs after running j_all.py --candidate.
// --plan checks the roster only. --archived rebuilds the boards without access to the client.
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const sharp = require('sharp');
const { createCanvas } = require('@napi-rs/canvas');
const {parseArgs} = require('node:util');
const {values:args}=parseArgs({options:{
  plan:{type:'boolean'},archived:{type:'boolean'},groups:{type:'string',default:'g174a,g174b'},
  verify:{type:'boolean'},out:{type:'string'},partial:{type:'boolean'},review:{type:'boolean'},heads:{type:'boolean'}
}});
const mod=path.resolve(__dirname,'../..');
const archive=path.resolve(mod,'../claude_project/验收归档/V6.0');
const dest=args.out?path.resolve(args.out):path.join(archive,'新单位J版全量实机');
const output=(...parts)=>path.join(dest,...parts);
const read=p=>fs.readFileSync(p);
const parse=p=>JSON.parse(read(p).toString('utf8').replace(/^\uFEFF/,''));
const hash=b=>crypto.createHash('sha256').update(b).digest('hex');
const groups=args.groups.split(',');
assert(groups.length && new Set(groups).size===groups.length && groups.every(g=>/^g174[a-zA-Z0-9]*$/.test(g)));
assert(!args.partial||args.out,'Use --out with --partial to keep an incomplete set separate from the gallery');
const rosterPath=args.archived?output('reports/roster.json'):path.join(mod,'tools/faction_tests/j_all_roster.json');
const sizesPath=args.archived?output('reports/sizes.json'):path.join(archive,'单位画风打样第三轮/sizes.json');
const roster=parse(rosterPath),sizes=parse(sizesPath).mounts;
const names={
  noble_pegasus_scout:'贵族飞马斥候',noble_pegasus_knight:'贵族飞马骑士',noble_gryphon_knight:'皇家狮鹫骑士',
  goblin_bat_rider:'地精暗洞蝠骑手',goblin_sky_hunter:'地精猎空蝠骑',orc_sky_raider:'兽人翼袭手',orc_wyvern_rider:'兽人飞龙骑手',
  southern_eagle_archer:'城邦巨鹰射手',goblin_infantry_sapper:'地精工兵',orc_shaman:'兽人萨满',
  noble_citadel_marshal_boss:'家族大元帅 · 纹章统帅',noble_aerie_commander_boss:'皇家飞马骑士团团长',
  southern_vizier_general_boss:'镀金大维齐尔 · 沙海督帅',southern_golden_eagle_captain_boss:'黄金巨鹰御林统领',
  goblin_king_boss:'地精国王 · 毒巢之主',goblin_arch_shaman_boss:'地精大萨满 · 暗洞蝠语者',goblin_marshal_boss:'地精元帅 · 地精潮督军',
  wild_giant_spider:'暗洞巨蛛',wild_wyvern_young:'野生双足飞龙幼龙',wild_wyvern:'野生双足飞龙',
  bp_flamewing_wyvern_boss:'炎翼双足飞龙',wild_gryphon:'野生狮鹫',wild_eagle:'野生巨鹰',frost_eagle:'野生寒岭巨鹰',
  bp_ash_vulture:'野生腐鹫',vampiric_bat:'吸血巨蝠',bp_gargoyle:'石像鬼',pale_barrow_crows:'荒坟鸦群',
  rf_draugr_frost_raven:'霜翼渡鸦',fh_temporary_bat:'蝠潮幻影',pale_siege_rf_man_at_arms:'重装兵（攻城）',
  goblin_bat_tamer:'暗洞驯蝠手',goblin_poisoner:'王庭毒匠',goblin_beast_scout:'狼蛛斥候',
  grandmaster:'圣廷大团长 · 瓦勒里安',cardinal:'红衣主教 · 塞巴斯蒂安',witch_master:'首席猎巫人 · 马尔科姆',
  bounty_hunter_ranged:'赏金猎人',desert_stalker:'沙漠追猎者',goblin_shaman:'地精萨满',knight:'骑士',
  master_archer:'射手大师',nomad_archer:'游牧弓箭手',pale_crusader_oathbringer:'圣教执誓者',pale_crusader_paladin:'圣殿骑士',
  pale_crusader_paladin_exemplar:'圣光裁决骑士',rf_draugr_hero:'墓穴勇士',rf_draugr_huskarl:'墓穴亲卫',rf_draugr_shaman:'墓穴先知',
  rf_fencer:'击剑手',rf_knight_anointed:'受膏骑士',rf_marshal:'元帅',rf_skeleton_centurion:'古代百夫长',
  rf_skeleton_legatus:'古代军团长',rf_squire:'扈从',rf_zombie_hero:'堕落英雄',rr_nomad_desert_hawk:'沙漠苍鹰',
  rr_nomad_sand_stalker:'沙地潜行者',rr_skeleton_archer:'骷髅弓箭手',rr_skeleton_ash:'灰烬骷髅',rr_skeleton_chief:'骷髅首领',
  rr_skeleton_executioner:'骷髅刽子手',militia:'民兵'
};
const revived={
  orc_shaman:'兽人萨满死灵',orc_sky_raider:'兽人翼袭手死灵',orc_wyvern_rider:'兽人飞龙骑手死灵',
  goblin_bat_rider:'地精暗洞蝠骑手死灵',goblin_sky_hunter:'地精猎空蝠骑死灵',wild_giant_spider:'亡灵暗洞巨蛛',
  wild_wyvern_young:'亡灵双足飞龙幼龙',wild_wyvern:'亡灵双足飞龙',wild_gryphon:'亡灵狮鹫',wild_eagle:'亡灵巨鹰',
  frost_eagle:'亡灵寒岭巨鹰',bp_ash_vulture:'亡灵腐鹫',bp_flamewing_wyvern_boss:'亡灵炎翼双足飞龙'
};
const categories={
  rider:['飞行骑手','Flying riders'],foot:['步行单位','On foot'],beast:['野兽与召唤','Beasts & summons'],
  hire:['地精新兵','Goblin recruits'],guard:['首领编制','Commanders'],mounted:['骑乘组合','Mounted troops'],
  trial:['我方试骑','Company trials'],pet:['亡灵宠物','Coffin pets'],raised:['死灵复活体','Reanimated']
};
const lookup=new Map();
const pad=(n,len=3)=>String(n).padStart(len,'0');
for(const [i,row] of roster.entries()){
  const {key,kind,role,mount}=row;
  const name=(kind==='pet'||kind==='raised'?revived:names)[role];
  assert(name && categories[kind] && (!mount||sizes[mount]),'Missing roster label for '+key);
  assert(!lookup.has(key),'Duplicate roster key '+key);
  lookup.set(key,{id:pad(i+1),name,...row,category:categories[kind][0],label:categories[kind][1]});
}
const pngWH=[1920,1080];
const rect=(left,top,width,height)=>({left,top,width,height});
const splitParts=rows=>rows.flatMap(row=>row.parts.split(',').filter(Boolean).map(v=>{
  const [layer,brush,scale,x,y,flip]=v.split(':');
  assert(layer&&brush&&[scale,x,y].every(s=>Number.isFinite(Number(s))),'Invalid sprite record '+v);
  return {layer,brush,scale:+scale,x:+x,y:+y,flip};
}));
function origin(row){
  const x=960+(row.worldX-row.focusX)/1.03,y=540-(row.worldY-row.focusY)/1.03;
  assert(Number.isFinite(x)&&Number.isFinite(y),'Missing camera on '+row.page+' '+row.key);
  assert(Math.abs(x-row.screenX)<1.5&&Math.abs(y-row.screenY)<1.5,'Camera mismatch on '+row.page+' '+row.key);
  return {x:Math.round(x),y:Math.round(y)};
}
function auditPage(frame,rows,parts){
  const poses=rows.sort((a,b)=>a.slot-b.slot);
  const keys=new Set(),actors=new Set();
  const seen=[];
  for(const row of poses){
    const {key,actor}=row;
    assert(lookup.has(key)&&!keys.has(key)&&!actors.has(actor),'Unexpected actor in '+frame+' '+key);
    keys.add(key); actors.add(actor);
    const layers=splitParts(parts.filter(p=>p.key===key));
    assert.equal(layers.length,Number(row.layers),'Layer segments incomplete for '+key);
    assert.equal(layers.filter(s=>/^(ja_|j7_)/.test(s.brush)).length,Number(row.artwork),'Brush segments incomplete for '+key);
    const art=[...new Set(layers.map(t=>t.brush).filter(s=>/^(ja_|j7_)/.test(s)))];
    assert(art.length,'No J sprite on '+frame+' '+key);
    const mount=['none','-','null',''].includes(row.mount)?'':row.mount;
    if(mount) assert(sizes[mount],'Unregistered mount '+mount);
    const unit=lookup.get(key);
    if(unit.mount)assert.equal(mount,unit.mount,'Mount mismatch on '+key);
    if(row.role)assert.equal(row.role,unit.role,'Role mismatch on '+key);
    assert.equal(+row.zoom,1);
    seen.push({key,actor,art,mount,center:origin(row),layers,pose:row});
  }
  assert(seen.length,'Missing pose records for '+frame);
  return seen;
}
function compareLine(first,second,page){
  assert.deepEqual(first.map(r=>r.key),second.map(r=>r.key),page+' lineup differs');
  for(const [i,u] of first.entries()){
    const alt=second[i];
    for(const field of ['actor','mount'])assert.equal(u[field],alt[field],u.key+' '+field+' changed');
    assert.deepEqual([...u.art].sort(),[...alt.art].sort(),u.key+' J artwork changed');
    if(i){
      const prev=second[i-1].pose;
      assert(Math.abs(alt.pose.worldX-prev.worldX)===120&&Math.abs(alt.pose.worldY-prev.worldY)===40,'Not adjacent '+u.key);
    }
  }
}
function compareLight(day,night,page){
  assert.deepEqual(day.map(r=>r.key),night.map(r=>r.key),page+' lighting roster changed');
  for(const [i,normal] of day.entries()){
    const alt=night[i],label=page+' '+normal.key;
    for(const key of ['actor','mount','role','worldX','worldY','focusX','focusY','weapon','shield','socket'])
      assert.equal(normal.pose[key],alt.pose[key],label+' changed '+key);
    assert.deepEqual(normal.center,alt.center,label+' camera drift');
    const layers=u=>u.layers.slice().sort((a,b)=>a.layer.localeCompare(b.layer));
    const base=layers(normal),other=layers(alt);
    assert.equal(base.length,other.length,label+' changed layer count');
    for(const [slot,layer] of base.entries()){
      const next=other[slot];
      for(const k of ['layer','brush','flip'])assert.equal(layer[k],next[k],label+' changed '+k);
      assert(Math.abs(layer.scale-next.scale)<=0.003&&Math.abs(layer.x-next.x)<=0.1&&Math.abs(layer.y-next.y)<=0.1,
        label+' offset or scale drift on '+layer.layer);
    }
  }
}
function getReports(){
  const base=args.archived?output('reports'):path.join(mod,'dist/faction_runs');
  const refs=args.archived?output('frames'):path.join(mod,'dist/faction_refs');
  const jobs=[],reports={},frames={};
  let packages=null;
  const used=new Set();
  const archived=args.archived?parse(output('checks.json')):null;
  const sourceFiles=[];
  for(const g of groups){
    const filename=archived?archived.reports[g].file:fs.readdirSync(base).filter(f=>f.endsWith('_'+g+'.json')).sort().at(-1);
    assert(filename,'No run found for '+g);
    const p=path.join(base,filename),report=parse(p),v=report.verdict;
    assert(v.rc===0&&!v.capture_errors.length&&!v.failures.length&&v.checks>0,'Failed run '+filename);
    if(!packages)packages=report.packages;
    assert.deepEqual(report.packages,packages,'Candidate changed between runs');
    assert.equal(Object.keys(packages).length,19);
    const evidence=g+'.frames.json', manifestPath=path.join(base,args.archived?'':'generated',evidence);
    const manifest=parse(manifestPath);
    assert.equal(manifest.report,filename,'Stale frame manifest for '+g);
    assert.equal(manifest.test,report.test,'Incorrect test script for '+g);
    sourceFiles.push([manifestPath,'reports/'+evidence,hash(read(manifestPath))]);
    const digest=hash(read(p));
    if(archived)assert.equal(digest,archived.reports[g].sha256,filename);
    reports[g]={file:filename,sha256:digest,checks:v.checks,test:report.test,common:report.common};
    sourceFiles.push([p,'reports/'+filename,digest]);
    assert.deepEqual(v.captures,v.pairs.filter(r=>r.scenario==='screen_capture').map(r=>r.page),'Incomplete capture list');
    for(const page of v.captures){
      assert(/^[a-zA-Z0-9_-]+$/.test(page));
      const file=g+'_'+page+'.png',src=path.join(refs,file),sha256=hash(read(src));
      assert.equal(sha256,manifest.frames[file],file);
      if(archived)assert.equal(sha256,archived.frames[file].sha256,file);
      else {
        const lag=(fs.statSync(p).mtimeMs-fs.statSync(src).mtimeMs)/1000;
        assert(lag>=-1&&lag<Math.max(320,Number(v.seconds)+20),'Mismatched capture time '+file);
      }
      assert(!Object.values(frames).some(old=>old.sha256===sha256),'Repeated client image '+file);
      frames[file]={sha256,group:g,page};
      sourceFiles.push([src,'frames/'+file,sha256]);
    }
    const audit=page=>auditPage(page,v.pairs.filter(r=>r.page===page&&r.scenario==='field_pose'),
      v.pairs.filter(r=>r.page===page&&r.scenario==='field_layers'));
    for(const page of v.captures.filter(s=>s.startsWith('normal_'))){
      const adj=page.replace(/^normal_/,'adjacent_');
      assert(v.captures.includes(adj),'Missing '+adj);
      const normal=audit(page),line=audit(adj);
      compareLine(normal,line,page);
      assert.deepEqual(normal.map(u=>u.key),manifest.pages[page],page);
      assert.deepEqual(line.map(u=>u.key),manifest.pages[adj],adj);
      const nightPage=page.replace(/^normal_/,'night_');
      const night=v.captures.includes(nightPage)?audit(nightPage):null;
      let lighting;
      if(night){
        compareLight(normal,night,nightPage);
        assert.deepEqual(night.map(u=>u.key),manifest.pages[nightPage],nightPage);
        const state=name=>v.pairs.find(r=>r.scenario==='field_light'&&r.page===name);
        lighting={day:state(page),night:state(nightPage)};
        for(const [k,record] of Object.entries(lighting)){
          assert(record && String(record.comparison)==='true' && String(record.gameplayNight)==='false',k+' lighting context');
          assert.equal(String(record.nightSample),String(k==='night'),k+' lighting state');
        }
        assert.notEqual(lighting.day.light,lighting.night.light,'Identical lighting on '+nightPage);
        for(const [i,n] of normal.entries()){
          const loadout=name=>{
            const rec=v.pairs.find(r=>r.scenario==='field_loadout'&&r.key===n.key&&r.page===name);
            assert(rec,'Missing gear on '+n.key+' '+name);
            const {page:unused,...gear}=rec;
            return gear;
          };
          n.loadout=loadout(page);
          night[i].loadout=loadout(nightPage);
          assert.deepEqual(n.loadout,night[i].loadout,'Equipment mismatch on '+n.key);
        }
      }
      const units=normal.map((n,i)=>{
        assert(!used.has(n.key),'Repeated key across pages '+n.key);
        used.add(n.key);
        const u=lookup.get(n.key);
        const mount=sizes[n.mount];
        return {...u,mount:n.mount||'',mountName:mount?.name||'',size:mount?.size||null,
          crop:'units/'+u.id+'.png',normal:n,adjacent:line[i],
          night:night?.[i],nightCrop:night?'night/'+u.id+'.png':undefined};
      });
      jobs.push({id:pad(jobs.length+1,2),normal:g+'_'+page+'.png',adjacent:g+'_'+adj+'.png',units,
        night:night?g+'_'+nightPage+'.png':undefined,lighting});
    }
  }
  if(!args.partial)assert.deepEqual([...used].sort(),[...lookup.keys()].sort(),'Incomplete roster');
  assert(jobs.length,'No field pages');
  return {jobs,packages,reports,frames,sourceFiles};
}

const CW=230,CH=264,STEP=CW+8,TILE=CH+59,WIDTH=1392,HEADER=94;
const color={bg:'#131d1a',bar:'#23322d',gold:'#eac58a',cream:'#f2ebdb',dim:'#a9c5b4'};
function createBoard(w,h,title,caption){
  const c=createCanvas(w,h),ctx=c.getContext('2d'),imgs=[];
  function fill(x,y,w,h,c){ctx.fillStyle=c;ctx.fillRect(x,y,w,h)}
  function put(t,x,y,sz=17,col=color.cream,bold=false,limit=w-42){
    ctx.font=(bold?'700 ':'400 ')+sz+'px "Microsoft YaHei","Segoe UI",sans-serif';
    ctx.fillStyle=col;
    ctx.fillText(t,x,y,limit);
  }
  function place(input,left,top){imgs.push({input,left:Math.round(left),top:Math.round(top)})}
  async function save(name){
    await sharp(c.toBuffer('image/png')).composite(imgs).png({compressionLevel:4}).toFile(output(name));
  }
  fill(0,0,w,h,color.bg);fill(22,21,4,50,color.gold);
  put(title,42,42,26,color.cream,true);put(caption,42,69,16,color.dim);
  return {fill,put,place,save};
}
function tile(b,x,y,u){
  b.fill(x,y,CW,TILE-9,color.bar);
  b.put(u.id,x+8,y+21,14,color.gold,true);
  b.put(u.name,x+47,y+21,15,color.cream,true,CW-52);
  b.place(output(u.crop),x,y+29);
  const tag=u.key.endsWith('_backup')?' · 备选':'';
  const line=u.category+tag+(u.mountName?'  /  '+u.mountName:'');
  b.put(line,x+8,y+CH+45,13,color.dim,false,CW-12);
}
function strip(b,y,job,title=true){
  const x=Math.round((WIDTH-job.lineBox.width)/2);
  b.fill(18,y,WIDTH-36,34,color.bar);
  b.put('相邻站位     /     '+job.id+'      ·      '+job.units.map(u=>u.id).join('    '),32,y+24,16,color.gold,true);
  b.place(output(job.strip),x,y+34);
  for(const u of job.units){
    const mid=x+u.adjacent.center.x-job.lineBox.left;
    b.put(u.id,mid-14,y+job.lineBox.height+55,15,color.gold,true);
    if(title){
      const label=u.name.split(' · ')[0];
      b.put(label,mid-Math.min(label.length*7,54),y+job.lineBox.height+76,14,color.cream,false,108);
    }
  }
}
async function crop(src,box,name){
  const im=sharp(src).extract(box);
  const bytes=await im.clone().png({compressionLevel:4}).toBuffer();
  const source=await im.raw().toBuffer();
  assert(source.equals(await sharp(bytes).raw().toBuffer()),'Unexpected pixel change in '+name);
  fs.writeFileSync(output(name),bytes);
  return hash(bytes);
}
async function writePages(job){
  const src=read(output('frames',job.normal)),adj=read(output('frames',job.adjacent));
  const night=job.night&&read(output('frames',job.night));
  for(const u of job.units){
    const {x,y}=u.normal.center;
    u.box=rect(x-CW/2,y-190,CW,CH);
    u.sha256=await crop(src,u.box,u.crop);
    if(night){
      u.nightSha256=await crop(night,u.box,u.nightCrop);
      assert.notEqual(u.nightSha256,u.sha256,'Identical day and night crops for '+u.key);
    }
  }
  const xs=job.units.map(u=>u.adjacent.center.x),ys=job.units.map(u=>u.adjacent.center.y);
  const l=Math.min(...xs),r=Math.max(...xs),t=Math.min(...ys),b=Math.max(...ys);
  job.lineBox=rect(l-130,t-198,r-l+260,b-t+284);
  assert(job.lineBox.width<=WIDTH-12,'Line wider than the board');
  job.strip='lines/'+job.id+'.png';
  job.sha256=await crop(adj,job.lineBox,job.strip);
  const sy=HEADER+TILE*Math.ceil(job.units.length/5)+12;
  const board=createBoard(WIDTH,sy+job.lineBox.height+104,'J 版战场实机   /   第 '+job.id+' 组',
    '上方为各单位正常站位，下方为同一队列紧邻时的画面。两组均保留游戏客户端原始像素。');
  for(const [i,u] of job.units.entries()){
    tile(board,(WIDTH-STEP*5)/2+4+i%5*STEP,HEADER+Math.floor(i/5)*TILE,u);
  }
  strip(board,sy,job);
  await board.save('boards/'+job.id+'.png');
}
async function books(jobs,units){
  const cols=Math.min(10,units.length);
  const grid=createBoard(cols*STEP+32,HEADER+Math.ceil(units.length/cols)*TILE+12,
    'J 版战场实机   /   '+units.length+' 个出场组合',
    '按清单编号展示，每格为客户端的原始像素裁图。相邻站位、原始战场和逐项记录见离线图册。');
  units.forEach((u,i)=>tile(grid,20+i%cols*STEP,HEADER+Math.floor(i/cols)*TILE,u));
  await grid.save('01-overview.png');
  const night=units.filter(u=>u.nightCrop);
  if(night.length){
    const book=createBoard(cols*STEP+32,HEADER+Math.ceil(night.length/cols)*TILE+12,
      'J 版夜光对照   /   '+night.length+' 个出场组合',
      '同一战斗中对相同单位切换游戏引擎的环境光与饱和度。截图未调色，本页未测试夜战机制。');
    night.forEach((u,i)=>tile(book,20+i%cols*STEP,HEADER+Math.floor(i/cols)*TILE,{...u,crop:u.nightCrop}));
    await book.save('03-night.png');
  }
  const height=jobs.reduce((n,j)=>n+j.lineBox.height+106,HEADER);
  const line=createBoard(WIDTH,height,'J 版战场实机   /   相邻站位',
    '每排按真实战场的相邻六边形布阵。下方编号对应单独站位图，画面未变更比例。');
  let y=HEADER;
  for(const j of jobs){
    strip(line,y,j);
    y+=j.lineBox.height+106;
  }
  await line.save('02-adjacent.png');
}
// Build a same-scale comparison only from archived game frames. No resampling or colour filters.
async function compareTails(units){
  const old=path.join(archive,'J版分层与我方骑乘实机验收');
  const base=path.join(old,'g172_normal.png');
  const rows=[['003',960,'皇家狮鹫骑士'],['007',1426,'兽人飞龙骑手']];
  if(!fs.existsSync(base)||!rows.every(([id])=>units.some(u=>u.id===id&&u.nightCrop)))return;
  const before=read(base);
  assert.equal(hash(before),parse(path.join(old,"checks.json")).frames['g172_normal.png']);
  const b=createBoard(746,648,'尾形与暗部   /   游戏实拍','三列均为战场原始像素。末列使用本轮同场夜间光照。');
  for(const [i,t] of ['上轮 J 版','本轮 · 日光','本轮 · 夜光'].entries())b.put(t,20+i*239,101,16,color.gold,true);
  for(const [i,[id,cx,title]] of rows.entries()){
    const unit=units.find(u=>u.id===id),top=113+261*i;
    b.fill(18,top,708,30,color.bar);b.put(id+'     '+title,29,top+21,15,color.cream,true);
    for(const [k,[img,x,y]] of [[before,cx,385],[read(output(unit.crop)),115,190],[read(output(unit.nightCrop)),115,190]].entries()){
      const tile=await sharp(img).extract(rect(x-115,y-150,230,222)).png().toBuffer();
      b.place(tile,18+k*239,top+30);
    }
  }
  await b.save('04-tails.png');
}
async function exportAll(){
  const {jobs,packages,reports,frames,sourceFiles}=getReports();
  const dirs=['units','lines','boards','reports','frames'];
  if(jobs.some(j=>j.night))dirs.push('night');
  for(const dir of dirs)fs.mkdirSync(output(dir),{recursive:true});
  for(const [src,file,sha] of [...sourceFiles,[rosterPath,'reports/roster.json'],[sizesPath,'reports/sizes.json']]){
    const data=read(src);
    if(sha)assert.equal(hash(data),sha,'File changed during export '+src);
    if(file.endsWith('.png')){
      const im=sharp(data),meta=await im.metadata();
      assert.deepEqual([meta.width,meta.height],pngWH,file);
      const stats=await im.stats();
      assert(stats.channels.slice(0,3).some(c=>c.stdev>9),'Blank capture '+file);
    }
    if(!args.archived)fs.writeFileSync(output(file),data);
  }
  for(const j of jobs)await writePages(j);
  const units=jobs.flatMap(j=>j.units).sort((a,b)=>a.id.localeCompare(b.id));
  await books(jobs,units);
  await compareTails(units);
  const checks={reports,frames,packages,units:units.length,
    totalChecks:Object.values(reports).reduce((n,r)=>n+Number(r.checks),0),
    jBrushes:[...new Set(units.flatMap(u=>u.normal.art))].sort(),camera:1.03,
    rosterSha256:hash(read(rosterPath)),sizesSha256:hash(read(sizesPath)),jobs};
  const compact=jobs.map(j=>({
    id:j.id,line:j.strip,width:j.lineBox.width,height:j.lineBox.height,normal:j.normal,adjacent:j.adjacent,night:j.night,
    units:j.units.map(u=>({id:u.id,key:u.key,name:u.name,label:u.label,kind:u.kind,category:u.category,
      x:u.adjacent.center.x-j.lineBox.left,art:u.normal.art,mount:u.mount,mountName:u.mountName,
      size:u.size,weapon:u.normal.pose.weapon,shield:u.normal.pose.shield,air:u.normal.pose.air,
      bodyX:u.normal.pose.bodyX,bodyY:u.normal.pose.bodyY,assisted:u.normal.pose.assisted}))
  }));
  let html=read(path.join(__dirname,'all_gallery.html')).toString('utf8')
    .replace('/*CAPTURES*/[]',JSON.stringify(compact).replace(/</g,'\\u003c'));
  if(args.review){
    assert.equal(units.length,127);
    html=html.replace('Field atlas · Study J','Study J · 127 field views')
      .replace('<nav aria-label="Downloads">','<nav aria-label="Downloads"><a href="review.html">Inspection sheets ↗</a><a href="06-071-127.png">071–127 ↗</a>')
      .replace('</header>','<nav aria-label="Focus"><a href="wyverns/index.html">Wyvern transitions</a><a href="tack/index.html">Saddles &amp; damage</a><a href="05-height.png">Health bars</a><a href="07-cluster.png">Six neighbours</a><a href="tails.png">Tail details</a><a href="08-hands.png">Weapon grips</a></nav></header>');
  }
  if(args.heads){
    assert.equal(units.length,127);
    html=html.replace('Field atlas · Study J','Head proportions · Study J')
      .replace('<nav aria-label="Downloads">','<nav aria-label="Downloads"><a href="heads/index.html">Original units and changes ↗</a><a href="07-cluster.png">Six neighbours ↗</a><a href="tails.png">Tail close-ups ↗</a>')
      .replace('<div id="id"></div>','<a id="engineDouble" href="optical/index.html">View in-game 2× ↗</a><div id="id"></div>')
      .replace("byId('id').textContent=u.key;","byId('id').textContent=u.key;byId('engineDouble').href='optical/index.html#'+u.id;");
  }
  fs.writeFileSync(output('index.html'),html,'utf8');
  fs.writeFileSync(output('checks.json'),JSON.stringify(checks,null,2)+'\n','utf8');
  console.log(JSON.stringify({dest,units:units.length,groups:Object.keys(reports),pages:jobs.length,
    frames:Object.keys(frames).length,checks:checks.totalChecks,jBrushes:checks.jBrushes.length,
    mounts:[...new Set(units.map(u=>u.mount).filter(Boolean))].sort(),assisted:units.filter(u=>u.normal.pose.assisted==='true').length}));
}

async function verify(){
  const {chromium}=require('playwright');
  const {pathToFileURL}=require('node:url');
  const meta=parse(output('checks.json'));
  const browser=await chromium.launch({channel:'msedge',headless:true});
  try{
    for(const [width,height,deviceScaleFactor] of [[1440,900,1],[390,844,2]]){
      const page=await browser.newPage({viewport:{width,height},deviceScaleFactor});
      const errors=[];
      page.on('pageerror',e=>errors.push(e.message));
      page.on('requestfailed',r=>errors.push(r.url()));
      await page.goto(pathToFileURL(output('index.html')).href);
      const {visited,links}=await page.evaluate(async()=>{
        const links=new Set(),visited=[];
        const check=async()=>{
          await Promise.all(Array.from(document.images).filter(im=>im.hasAttribute('src')).map(im=>im.decode()));
          const current=document.querySelector('#roster [aria-current=true]').dataset.id;
          if(current!==location.hash.slice(1)||current!==document.querySelector('#pick [aria-pressed=true]').textContent)
            throw Error('Selection mismatch '+current);
          if(!document.querySelector('#portrait').src.endsWith('/'+current+'.png'))
            throw Error('Wrong field view '+current);
          if(!document.querySelector('#lighting').hidden){
            if(!document.querySelector('#lit').src.endsWith('/night/'+current+'.png'))throw Error('Wrong night view '+current);
            document.querySelector('#compare').click();
            if(!document.querySelector('#lit').offsetWidth||!document.querySelector('#portrait').offsetWidth)
              throw Error('Comparison hidden '+current);
          }
          for(const a of document.links)if(!a.hidden)links.add(a.getAttribute('href'));
          if(document.documentElement.scrollWidth>innerWidth+1)throw Error('Viewport overflow '+current);
          visited.push(current);
        };
        for(const button of Array.from(document.querySelectorAll('#roster button'))){button.click();await check()}
        return {visited,links:Array.from(links)};
      });
      assert.equal(new Set(visited).size,meta.units);
      for(const link of links)assert(fs.statSync(output(link.split('#')[0])).size>0,link);
      for(const key of ['1','2','n','ArrowRight','ArrowLeft']){
        await page.keyboard.press(key);
        const pose=await page.evaluate(()=>({
          width:document.querySelector('#portrait').getBoundingClientRect().width*devicePixelRatio,
          actual:document.querySelector('#adj').getBoundingClientRect().width*devicePixelRatio,
          natural:document.querySelector('#adj').naturalWidth
        }));
        if(key==='1'||key==='2')assert.equal(Math.round(pose.width),CW*Number(key));
        if(key==='n')assert.equal(Math.round(pose.actual),pose.natural);
      }
      await page.locator('#search').fill('missing--example');
      assert(await page.locator('#empty').isVisible());
      await page.keyboard.press('Escape');
      assert.equal(await page.locator('#roster button').count(),meta.units);
      assert.deepEqual(errors,[]);
      await page.close();
      console.log('Verified at',width+'x'+height,visited.length,'entries and',links.length,'file links');
    }
  }finally{await browser.close()}
}
async function main(){
  if(args.plan){
    const html=read(path.join(__dirname,'all_gallery.html')).toString('utf8');
    new (require('node:vm').Script)(html.split('<script>')[1].split('</script>')[0]);
    console.log(lookup.size,'unique labels,',new Set(roster.map(r=>r.kind)).size,'categories,',new Set(roster.map(r=>r.mount).filter(Boolean)).size,'mounts');
    return;
  }
  if(args.verify)return verify();
  await exportAll();
}
module.exports={lookup,sizes,createBoard,output,mod,parse,hash,read};
if(require.main===module)main().catch(e=>{console.error(e);process.exitCode=1});
