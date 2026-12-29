// Compare the real client frames from two deployments, including random loadout variants.
// Run node art/field_study/hand_review.cjs after both g174afinal and g174bfinal pass.
'use strict';
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const crypto=require('node:crypto'),{parseArgs}=require('node:util');
const sharp=require('sharp'),{createCanvas}=require('@napi-rs/canvas');
const {values:args}=parseArgs({options:{
  out:{type:'string'}, a:{type:'string',default:'g174afinal'}, b:{type:'string',default:'g174bfinal'},
  preview:{type:'boolean'}
}});
const mod=path.resolve(__dirname,'../..'),dist=path.join(mod,'dist');
const dest=args.out?path.resolve(args.out):path.resolve(mod,'../claude_project/验收归档/V6.0/J版全量复验');
const digest=b=>crypto.createHash('sha256').update(b).digest('hex');
const read=f=>fs.readFileSync(f),json=f=>JSON.parse(read(f).toString('utf8').replace(/^\ufeff/,''));
const roster=json(path.join(mod,'tools/faction_tests/j_all_roster.json'));
const grid=new Map(),runs=new Map();
const pad=i=>String(i).padStart(3,'0');
function report(group){
  if(runs.has(group))return runs.get(group);
  assert(/^g174[a-zA-Z0-9]+$/.test(group));
  const historical=group==='g174afresh'||group==='g174bend';
  const base=historical&&fs.existsSync(path.join(dest,'first','reports',group+'.frames.json'))?path.join(dest,'first'):dest;
  const saved=path.join(base,'reports',group+'.frames.json');
  const live=path.join(dist,'faction_runs/generated',group+'.frames.json');
  const archive=fs.existsSync(saved)&&(historical||!fs.existsSync(live));
  const manifest=json(archive?saved:live);
  assert.equal(path.basename(manifest.report),manifest.report);
  assert(manifest.report.endsWith('_'+group+'.json'));
  const result=json(path.join(archive?path.join(base,'reports'):path.join(dist,'faction_runs'),manifest.report));
  const v=result.verdict;
  assert(v.rc===0&&!v.failures.length&&!v.capture_errors.length&&v.checks>0,'Rejected run: '+manifest.report);
  assert.equal(result.test,manifest.test);assert.equal(Object.keys(result.packages).length,19);
  const run={manifest,archive,base,records:v.pairs,packages:result.packages};
  runs.set(group,run);
  return run;
}
function get(group,id,phase='adjacent'){
  const {manifest,archive,records,base}=report(group),key=roster[id-1].key;
  const poses=records.filter(p=>p.scenario==='field_pose'&&p.key===key&&p.page.startsWith(phase+'_'));
  assert.equal(poses.length,1,group+' '+id+' '+phase);
  const pose=poses[0],page=pose.page,file=group+'_'+page+'.png';
  assert.equal(manifest.pages[page][+pose.slot],key);
  assert.equal(+pose.zoom,1);
  if(!grid.has(file)){
    const pixels=read(path.join(archive?path.join(base,'frames'):path.join(dist,'faction_refs'),file));
    assert.equal(digest(pixels),manifest.frames[file],file);
    grid.set(file,pixels);
  }
  const layers=records.filter(p=>p.scenario==='field_layers'&&p.page===page&&p.key===key)
    .flatMap(p=>p.parts.split(',')).filter(Boolean).map(s=>s.split(':'));
  const hand=layers.find(s=>s[0]==='arms_icon');
  assert(hand&&hand[1]===pose.weapon,'Missing equipped brush '+id);
  const outfit=records.find(p=>p.scenario==='field_loadout'&&p.page===page&&p.key===key);
  assert(outfit);
  return {id,file,key,x:Math.round(+pose.screenX),y:Math.round(+pose.screenY),bodyY:+pose.bodyY,
    weapon:hand[1],scale:+hand[2],grip:[+hand[3],+hand[4]],gear:[pose.weapon,pose.shield,outfit.Head,outfit.Body,outfit.Barding]};
}
function weapon(slot){
  const names={icon_gatssword_01:'宽刃巨剑 01',icon_gatssword_02:'宽刃巨剑 02',icon_war_bow:'战弓',
    icon_composite_bow_01:'复合弓',icon_short_bow:'短弓',icon_hunting_bow:'猎弓',
    icon_named_pale_heavy_lance:'重骑枪',icon_pale_heavy_lance:'骑枪'};
  return names[slot.weapon]||slot.weapon.replace(/^icon_/,'');
}
function buildPairs(){
  const older=['g174afresh','g174bend'],newer=[args.a,args.b];
  const pairs=[];
  for(const [index,[a,b]] of (args.preview?[older]:[older,newer]).entries()){
    assert.deepEqual(report(a).packages,report(b).packages,'Mismatched deployment between groups');
    const cfg={id:index?1:0,a,b,chief:[get(b,97),get(b,98)],bow:[get(b,89),get(b,92)],
      marshal:[get(a,35,'normal'),get(a,35)]};
    assert.equal(cfg.chief[0].file,cfg.chief[1].file);
    assert(Math.abs(cfg.chief[1].x-cfg.chief[0].x-116)<=1&&Math.abs(cfg.chief[1].y-cfg.chief[0].y-39)<=1);
    assert.deepEqual(cfg.marshal[0].gear,cfg.marshal[1].gear);
    pairs.push(cfg);
  }
  if(args.preview)return pairs;
  for(const key of ['chief','bow','marshal']){
    pairs[0][key].forEach((prev,i)=>{
      const now=pairs[1][key][i];
      assert.deepEqual([prev.key,prev.x,prev.y],[now.key,now.x,now.y],'Camera or actor mismatch '+prev.key);
      if(!args.preview)assert.notEqual(digest(grid.get(prev.file)),digest(grid.get(now.file)),'Repeated frame '+now.file);
    });
  }
  return pairs;
}
const color={bg:'#121c19',strip:'#24342e',ink:'#f3ecdc',gold:'#ebc789',muted:'#b5cbbb'};
async function main(){
  const versions=buildPairs();
  const step=624,margin=21,panel=600,width=2*margin+versions.length*step-24,height=1864;
  const c=createCanvas(width,height),ctx=c.getContext('2d'),imgs=[];
  function fill(x,y,w,h,c){ctx.fillStyle=c;ctx.fillRect(x,y,w,h);}
  function put(text,x,y,px=16,tint=color.ink,strong=false,lim=width-x-margin){
    ctx.font=(strong?'700 ':'400 ')+px+'px "Microsoft YaHei","Segoe UI",sans-serif';
    ctx.fillStyle=tint;ctx.fillText(text,x,y,lim);
  }
  async function crop(subject,left,top,w,h,x,y){
    const rect={left:subject.x+left,top:subject.y+top,width:w,height:h};
    const bytes=grid.get(subject.file);
    const m=await sharp(bytes).metadata();
    assert.deepEqual([m.width,m.height],[1920,1080]);
    const tile=await sharp(bytes).extract(rect).resize(w*2,h*2,{kernel:'nearest'}).png().toBuffer();
    imgs.push({input:tile,left:x,top:y});
  }
  function section(key,y,number,title){
    fill(margin,y,width-2*margin,40,color.strip);
    put(number,margin+10,y+27,18,color.gold,true);
    put(title,margin+53,y+27,18,color.ink,true);
    if(args.preview)return;
    const changed=versions[0][key].filter((u,i)=>JSON.stringify(u.gear)!==JSON.stringify(versions[1][key][i].gear));
    const names=[...new Set(changed.map(u=>pad(u.id)))];
    const msg=names.length?'本次实际装备有变化   /   '+names.join('、'):'两次实际装备相同';
    ctx.textAlign='right';put(msg,width-margin-12,y+26,15,color.muted,false,480);ctx.textAlign='left';
  }
  const decimal=n=>n.toFixed(2),xy=u=>'('+u.grip.map(decimal).join(', ')+')';
  fill(0,0,width,height,color.bg);fill(margin,19,4,56,color.gold);
  put('武器握点与血条   /   实机 2×'+(args.preview?'    ·    旧版排版预览':''),margin+17,42,26,color.ink,true);
  put('同一镜头下的游戏原图，按像素放大两倍。数值为战场图层偏移。',margin+17,70,16,color.muted);
  if(!args.preview)put('坐标单位为像素，向右和向上为正。',margin+step,70,16,color.muted);
  section('chief',95,'01','097 骸骨飞马与 098 亡灵双足飞龙   /   相邻站位');
  section('bow',717,'02','089 骷髅弓箭手与 092 灰烬骷髅   /   焦骨腐鹫');
  section('marshal',1270,'03','035 家族大元帅与皇家狮鹫   /   骑手头顶与血条');
  for(const {id,a,b,chief,bow,marshal} of versions){
    const x=margin+step*id,t=id?'调整后':'调整前';
    put(t+'   ·   '+b+'   /   相邻第 3 组',x,160,16,color.gold,true,panel);
    await crop(chief[0],-95,-166,300,248,x,170);
    const label=u=>pad(u.id)+'   '+weapon(u)+'   '+xy(u)+'   ×'+u.scale.toFixed(2);
    put(label(chief[0]),x,692,15,color.muted,false,293);
    put(label(chief[1]),x+304,692,15,color.muted,false,293);
    for(const [j,u] of bow.entries()){
      const ox=x+j*304;
      put(t+'   ·   '+pad(u.id)+'    '+weapon(u),ox,784,16,color.gold,true,296);
      await crop(u,-72,-150,148,207,ox,794);
      put('武器偏移   '+xy(u),ox,1236,16,color.muted,false,296);
    }
    for(const [j,u] of marshal.entries()){
      const ox=x+j*304;
      put(t+'   ·   '+(j?'相邻站位':'普通站位'),ox,1337,16,color.gold,true,296);
      await crop(u,-69,-154,148,207,ox,1347);
    }
    put(weapon(marshal[0])+'   '+xy(marshal[0])+'     /     骑手高度   '+decimal(marshal[0].bodyY),x,1788,16,color.muted,false,panel);
    put('来源     '+a+'    ·    '+b,x,1837,15,color.gold,false,panel);
  }
  fill(margin,1808,width-margin*2,1,'#475f54');
  const data=await sharp(c.toBuffer('image/png')).composite(imgs).png().toBuffer();
  if(args.preview){
    process.stdout.write((await sharp(data).resize(550).jpeg({quality:70}).toBuffer()).toString('base64'));
    return;
  }
  const target=path.join(dest,'08-hands.png');
  fs.writeFileSync(target,data);
  console.log(target,digest(data));
  for(const p of versions)console.log(p.a,p.b,[...p.chief,...p.bow,p.marshal[0]].map(label=>pad(label.id)+' '+weapon(label)+' '+xy(label)));
}
main().catch(e=>{console.error(e);process.exitCode=1});
