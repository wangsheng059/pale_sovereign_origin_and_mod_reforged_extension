// Offline review of native wyvern rider and saddle probes. Copy only verified client images.
// Run with --native g176n --study g176j. Static comparison plates are kept in the review archive.
'use strict';
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const sharp=require('sharp'),{createCanvas}=require('@napi-rs/canvas'),{createHash}=require('node:crypto');
const {values:args}=require('node:util').parseArgs({options:{
  native:{type:'string',default:'g176n'},study:{type:'string',default:'g176j'},original:{type:'string',default:'g175stock'},
  fixed:{type:'string',default:'g175stockN2'},compact:{type:'string',default:'g175candidateJ2'},out:{type:'string'}
}});
const mod=path.resolve(__dirname,'../..'),runs=path.join(mod,'dist/faction_runs'),refs=path.join(mod,'dist/faction_refs');
const archive=path.resolve(mod,'../claude_project/验收归档/V6.0/J版全量复验/tack');
const dest=args.out?path.resolve(args.out):archive;
const out=name=>path.join(dest,name);
const digest=b=>createHash('sha256').update(b).digest('hex');
const parse=b=>JSON.parse(b.toString('utf8').replace(/^\uFEFF/,''));
const write=(name,b)=>{fs.mkdirSync(path.dirname(out(name)),{recursive:true});fs.writeFileSync(out(name),b);return digest(b)};
const names=['幼龙 · 兽皮飞翼鞍','兽人翼袭手 · 粗铁鳞翼甲','亡灵幼龙 · 兽皮飞翼鞍','亡灵幼龙 · 粗铁鳞翼甲','亡灵幼龙 · 骨鳞翼铠',
  '驯化双足飞龙 · 粗铁鳞翼甲','亡灵双足飞龙 · 骨鳞翼铠','亡灵双足飞龙 · 粗铁鳞翼甲','冥铁骸骨飞龙 · 骨鳞翼铠','冥渊骨龙 · 冥铁龙铠'];
const trials={folded:'收翼',spread:'展翼',half_air:'鞍甲半损 · 展翼',half_ground:'鞍甲半损 · 收翼',wing:'翼伤及鞍甲半损',zero:'甲值归零',repair:'修复后展翼'};
const poses={spawn:'入场',reverse:'转向',land:'落地',air:'起飞',hurt:'骑手受伤',phase2:'恢复'};
const deck={runs:{},examples:{},states:{},diagnostics:{},names,trials,poses};
for(const name of ['fit-camp.png','fit-adult.png','fit-small.png','wyvern_fit_all.png','fit_wyvern_young.png','fit_wyvern_young_air.png','fit_crude_wyvern_barding_wyvern.png']){
 const saved=fs.readFileSync(path.join(archive,'diagnostics',name));
 deck.diagnostics[name]=archive===dest?digest(saved):write('diagnostics/'+name,saved);
}
const w=346,h=254;
function board(cols,rows,title,note){
 const width=32+cols*(w+8),height=85+rows*(h+39)+14;
 const canvas=createCanvas(width,height),ctx=canvas.getContext('2d'),parts=[];
 function text(label,x,y,size=17,bold=false,color='#f2eddf'){
  ctx.fillStyle=color;ctx.font=(bold?'700 ':'400 ')+size+'px "Microsoft YaHei","Segoe UI",sans-serif';
  ctx.fillText(label,x,y);
 }
 ctx.fillStyle='#101916';ctx.fillRect(0,0,width,height);
 text(title,21,35,23,true);text(note,21,64,15,false,'#afc4b4');
 return {add(input,col,row,label){
   const x=20+col*(w+8),y=82+row*(h+39);
   ctx.fillStyle='#20352d';ctx.fillRect(x,y,w,32);
   text(label,x+11,y+22,15,true,'#e9c187');
   parts.push({input,left:x,top:y+32});
 },async save(file){await sharp(canvas.toBuffer('image/png')).composite(parts).png({compressionLevel:5}).toFile(out(file))}};
}
async function group(key,groupID,initial=false){
 assert(/^g17[56][a-zA-Z0-9]*$/.test(groupID));
 const record=fs.readFileSync(path.join(runs,'generated',groupID+'.frames.json')), meta=parse(record);
 assert(/^\d{8}_\d{6}_g17[56][A-Za-z0-9]*\.json$/.test(meta.report));
 const src=fs.readFileSync(path.join(runs,meta.report)),report=parse(src),v=report.verdict;
 assert.equal(v.rc,0,'Failed probe '+groupID);assert.equal(v.capture_errors.length,0);assert.equal(report.test,meta.test);
 assert.deepEqual(v.captures,Object.keys(initial?poses:trials));
 const logHash=write('records/'+key+'.json',src); write('records/'+key+'.frames.json',record);
 const info={group:groupID,report:meta.report,checks:v.checks,logHash,packages:report.packages,frames:{}};
 deck.runs[key]=info;
 const target=initial?deck.examples:deck.states;
 target[key]={};
 for(const page of v.captures){
  const original=groupID+'_'+page+'.png',file='frames/'+key+'_'+page+'.png';
  const frame=fs.readFileSync(path.join(refs,original));
  const check=digest(frame);assert.equal(check,meta.frames[original],original);assert.deepEqual([frame.readUInt32BE(16),frame.readUInt32BE(20)],[1920,1080]);
  assert(!Object.values(info.frames).includes(check));info.frames[file]=write(file,frame);
  const rows=v.pairs.filter(r=>r.scenario===(initial?'wyvern_pose':'tack_fit')&&r.page===page&&
    (!initial||['orc_sky_raider','orc_wyvern_rider'].includes(r.key))).sort((a,b)=>Number(a.slot)-Number(b.slot));
  assert.equal(rows.length,initial?2:10);
  const entries=[];
  for(const [idx,r]of rows.entries()){
   const box={left:Math.round(+r.screenX)-w/2-(initial?0:idx===9?14:0),top:Math.round(+r.screenY)-177,width:w,height:h};
   const crop=await sharp(frame).extract(box).png({compressionLevel:4}).toBuffer();
   const impath='units/'+key+'_'+page+'_'+idx+'.png';
   entries.push({file:impath,full:file,box,sha256:write(impath,crop),actor:r.actor,slot:r.slot,gear:r.armor||null,remaining:r.val||null,brush:r.near||null});
  }
  target[key][page]=entries;
 }
}
async function assemble(){
 await group('before',args.original,true);await group('after',args.fixed,true);await group('compact',args.compact,true);
 const card=board(3,4,'Wyvern tack   /   Full-size client crops','Original client pixels. Each column uses a separate encounter. Skin, gear finish and fog can vary.');
 for(const [row,[page,slot,label]]of [['spawn',0,'幼龙 · 入场'],['reverse',0,'幼龙 · 转向'],['land',0,'幼龙 · 落地'],['spawn',1,'成龙 · 入场']].entries()){
  for(const [col,[tag,name]]of [['before','Before'],['after','Fitted'],['compact','Study J']].entries()){
    const cell=deck.examples[tag][page][slot];card.add(out(cell.file),col,row,name+'    /    '+label);
  }
 }
 await card.save('01-comparison.png');
 for(const [type,id,title]of [['native',args.native,'Native rig'],['study',args.study,'Study J · Juveniles']]){
  if(!id)continue;
  await group(type,id);
  const b=board(4,5,title+'   /   5 saddle combinations','Original client pixels. Columns show flight state, damaged armor and no armor. Study J keeps one wing silhouette.');
  for(let row=0;row<5;row++)for(const [col,page]of ['folded','spread','half_air','zero'].entries()){
   b.add(out(deck.states[type][page][row].file),col,row,names[row]+'   /   '+(page==='half_air'?'半损':trials[page]));
  }
  await b.save(type+'.png');
 }
 for(const [name,run] of Object.entries(deck.runs))if(name!=="before")assert.deepEqual(run.packages,deck.runs.after.packages);
 write('registration.json',fs.readFileSync(path.join(__dirname,'registration.json')));
 write('checks.json',JSON.stringify(deck,null,2)+'\n');
 const html=fs.readFileSync(path.join(__dirname,'proof.html'),'utf8').replace('/*TACK_DATA*/null',JSON.stringify(deck).replace(/</g,'\\u003c'));
 write('index.html',html);
 for(const file of [...Object.values(deck.examples),...Object.values(deck.states)].flatMap(s=>Object.values(s).flat())){
  assert.equal(file.sha256,digest(fs.readFileSync(out(file.file))));
 }
 console.log(dest,Object.keys(deck.runs),'frames',Object.values(deck.runs).reduce((n,v)=>n+Object.keys(v.frames).length,0));
}
assemble().catch(e=>{console.error(e);process.exitCode=1;});
