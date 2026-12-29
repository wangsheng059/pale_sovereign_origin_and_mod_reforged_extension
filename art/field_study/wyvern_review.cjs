// Verified crops of the eight g175 actors. Keep unmodified client captures alongside the boards.
'use strict';
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const assert=require('node:assert/strict'),{parseArgs}=require('node:util');
const sharp=require('sharp'),{createCanvas}=require('@napi-rs/canvas');
const mod=path.resolve(__dirname,'../..');
const {values:opt}=parseArgs({options:{
  stock:{type:'string',default:'g175stock'},native:{type:'string',default:'g175stockNative'},
  candidate:{type:'string',default:'g175candidate'},out:{type:'string'},
  archived:{type:'boolean'},plan:{type:'boolean'}
}});
const target=path.resolve(opt.out||path.join(mod,'../claude_project/验收归档/V6.0/J版全量复验/wyverns'));
const dest=(...parts)=>path.join(target,...parts);
const hash=buf=>crypto.createHash('sha256').update(buf).digest('hex');
const read=file=>fs.readFileSync(file),json=raw=>JSON.parse(raw.toString('utf8').replace(/^\uFEFF/,''));
const phases=['spawn','reverse','land','air','hurt','phase2'];
const names=['Battle entry','Opposite facing','Landing','Takeoff','47% health','Flamewing phase 2'];
const roles=['wild_wyvern_young','wild_wyvern','bp_flamewing_wyvern_boss','orc_sky_raider',
  'bgp_undead_wild_wyvern_young','bgp_undead_wild_wyvern','bgp_undead_bp_flamewing_wyvern_boss','orc_wyvern_rider'];
const colors=['#f1e9d6','#a7c3b3','#efc786'];
const labels=['修改前 · 原生','修改后 · 原生','修改后 · J 版'];
const versions=['Installed at baseline','Revised native','J artwork'];
const groups=[opt.stock,opt.native,opt.candidate];
assert(groups.every(g=>/^g175[a-zA-Z0-9]+$/.test(g))&&new Set(groups).size===3);
const pending=new Map(),digests=new Set();
async function validate(group,version){
  const manifests=group+'.frames.json',runs=path.join(mod,'dist/faction_runs');
  const source=(file,folder='reports')=>opt.archived?dest(folder,file):folder==='frames'?
    path.join(mod,'dist/faction_refs',file):path.join(runs,file===manifests?'generated':'',file);
  const bytes=read(source(manifests)),meta=json(bytes);
  assert.match(meta.report,new RegExp('^\\d{8}_\\d{6}_'+group+'\\.json$'));
  const raw=read(source(meta.report)),report=json(raw),v=report.verdict;
  assert.equal(v.rc,0,meta.report);
  assert(v.checks>0&&!v.failures.length&&!v.capture_errors.length,'Unsuccessful run '+meta.report);
  assert.equal(report.baseline,version===0,'Unexpected origin for '+group);
  assert.equal(report.test,meta.test);
  assert.equal(v.checks,meta.checks);
  assert.deepEqual(v.captures,phases);
  assert.deepEqual(meta.subjects.map(([key])=>key),roles);
  assert.equal(new Set(meta.subjects.map(([,actor])=>actor)).size,8);
  assert.equal(Object.keys(report.packages).length,19);
  pending.set('reports/'+manifests,bytes);
  pending.set('reports/'+meta.report,raw);
  const frames={},poses={};
  for(const page of phases){
    const file=group+'_'+page+'.png',image=read(source(file,'frames')),digest=hash(image);
    assert.equal(meta.frames[file],digest,'Source changed '+file);
    assert(!digests.has(digest)&&image.length>100000,'Blank or repeated capture '+file);
    digests.add(digest);
    const {width,height}=await sharp(image).metadata();
    assert.deepEqual([width,height],[1920,1080]);
    const rows=v.pairs.filter(r=>r.scenario==='wyvern_pose'&&r.page===page).sort((a,b)=>+a.slot-b.slot);
    assert.deepEqual(rows.map(r=>[r.key,r.actor]),meta.subjects,'Actor changed '+file);
    rows.forEach((r,index)=>{
      assert.equal(+r.slot,index);
      const parts=v.pairs.filter(p=>p.scenario==='wyvern_layer'&&p.page===page&&p.key===r.key);
      assert.equal(parts.length,+r.layers);
      if(version===2){
        assert(/^j7_|^ja_/.test(r.body),'Stock body visible in '+file+' / '+r.key);
        if(page==='phase2'&&(index===2||index===6))assert.equal(r.body,'ja_bp_flamewing_wyvern_boss_p2_body');
      }
      if(version>0){
        assert(!parts.some(p=>p.id==='pale_mount_tack'&&p.brush.includes('wyvern')),'Duplicate tack '+file);
        if(index===3)assert(parts.some(p=>p.id==='pale_mount_armor_front'&&p.brush.startsWith('wt_')),'Missing juvenile armour '+file);
      }
    });
    pending.set('frames/'+file,image);
    frames[page]={file,sha256:digest};
    poses[page]=rows;
  }
  return {group,report:meta.report,sha256:hash(raw),checks:v.checks,packages:report.packages,frames,poses};
}

const boards=[
  {file:'01-heads.png',title:'幼龙与成年骑乘  /  头部和鞍甲',en:'Rider, head and barding',width:212,height:198,top:158,
   rows:[[3,0,'兽人翼袭手 · 开场'],[3,1,'兽人翼袭手 · 转向'],[3,2,'兽人翼袭手 · 落地'],[3,3,'兽人翼袭手 · 起飞'],
         [3,4,'兽人翼袭手 · 受伤'],[7,0,'兽人飞龙骑手 · 开场'],[7,2,'兽人飞龙骑手 · 落地']]},
  {file:'02-landing.png',title:'野生飞龙与炎翼  /  飞行净空和落地底座',en:'Solo flight and pedestals',width:304,height:226,top:180,
   rows:[[0,0,'野生双足飞龙幼龙 · 开场'],[1,0,'野生双足飞龙 · 开场'],[2,0,'炎翼双足飞龙 · 开场'],
         [1,2,'野生双足飞龙 · 落地'],[2,2,'炎翼双足飞龙 · 落地'],[2,5,'炎翼双足飞龙 · 第二阶段']]},
  {file:'03-revival.png',title:'复生飞龙  /  底座、受伤和阶段切换',en:'Reanimated wyverns',width:304,height:226,top:180,
   rows:[[4,0,'亡灵双足飞龙幼龙 · 开场'],[5,0,'亡灵双足飞龙 · 开场'],[6,0,'亡灵炎翼双足飞龙 · 开场'],
         [4,4,'亡灵双足飞龙幼龙 · 受伤'],[5,4,'亡灵双足飞龙 · 受伤'],[6,4,'亡灵炎翼双足飞龙 · 受伤'],
         [6,5,'亡灵炎翼双足飞龙 · 第二阶段']]}
];
async function board(spec,runs){
  const {width:w,height:h,top,rows,title,file}=spec,cell=2*w+8,step=2*h+44;
  const canvas=createCanvas(3*cell+24,119+rows.length*step),ctx=canvas.getContext('2d'),tiles=[],details=[];
  function label(t,x,y,size,c=0,bold=false){
    ctx.font=(bold?'700 ':'400 ')+size+'px "Microsoft YaHei","Segoe UI",sans-serif';
    ctx.fillStyle=colors[c];ctx.fillText(t,x,y,canvas.width-42);
  }
  ctx.fillStyle='#101916';ctx.fillRect(0,0,canvas.width,canvas.height);
  label(title,20,39,25,0,true);
  label('客户端原图像素放大 2×。三列场景使用各自实拍，装备和个体颜色可能不同。',20,68,16,1);
  labels.forEach((s,i)=>label(s,20+i*cell,101,17,2,true));
  for(const [j,[slot,phase,caption]] of rows.entries()){
    const baseY=113+j*step,page=phases[phase];
    ctx.fillStyle='#24342c';ctx.fillRect(16,baseY,3*cell-8,32);
    label(caption,26,baseY+23,16,0,true);
    for(const [i,r] of runs.entries()){
      const pose=r.poses[page][slot],image=r.frames[page].file;
      const x=Math.round(+pose.screenX),y=Math.round(+pose.screenY);
      const cut={left:x-(w===212?(pose.allied==='true'?58:154):w/2),top:y-top,width:w,height:h};
      const raw=pending.get('frames/'+image);
      const input=await sharp(raw).extract(cut).resize(w*2,h*2,{kernel:'nearest'}).png().toBuffer();
      tiles.push({input,left:16+i*cell,top:baseY+32});
      details.push({image,page,key:pose.key,actor:pose.actor,cut});
    }
  }
  const result=await sharp(canvas.toBuffer('image/png')).composite(tiles).png().toBuffer();
  pending.set(file,result);
  return {file,sha256:hash(result),details};
}
function html(runs){
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Wyvern field comparison</title><style>
:root{color-scheme:dark;background:#101916;color:#f0eadb;font:16px/1.55 "Segoe UI",sans-serif}
*{box-sizing:border-box}body{max-width:1540px;margin:auto;padding:30px clamp(14px,3vw,45px)}
small,a{color:#e9c187;text-underline-offset:4px}small{letter-spacing:2px}h1,h2{font:normal clamp(30px,4vw,48px)/1.2 Georgia,serif;margin:.4em 0}
h2{font-size:27px}p{color:#b6cbbf;max-width:85ch}nav{display:flex;gap:12px 19px;flex-wrap:wrap}
section{margin:32px 0;border-top:1px solid #3f5048;padding-top:10px}img{display:block;max-width:100%;height:auto;margin-top:10px}
.grid{display:grid;gap:18px;grid-template-columns:repeat(3,1fr)}.grid a{display:block;background:#1a2922;padding:12px}
@media(max-width:850px){.grid{grid-template-columns:1fr}}
</style></head><body><small>BATTLE BROTHERS &nbsp; / &nbsp; FIELD STUDY</small>
<h1>Wyverns in combat</h1><p>Eight subjects, six stages and three builds. Each run follows the same actors through every stage. Equipment and colour variants can vary across runs.</p>
<nav>${boards.map(b=>'<a href="'+b.file+'">'+b.en+' · 2×</a>').join('')}<a href="checks.json">Capture records</a></nav>
<p>Top row, left to right — young, adult, Flamewing, mounted sky raider.<br>Bottom row — reanimated young, adult and Flamewing, then the adult wyvern rider.</p>
<p>Only the third run opts into J artwork at entry. The later frames show facing changes, landing, takeoff, a controlled health reduction, and the Flamewing phase transition. Click a frame for its 1920 × 1080 original.</p>
${phases.map((phase,i)=>'<section><h2>'+names[i]+'</h2><div class="grid">'+runs.map((r,j)=>'<a href="frames/'+r.frames[phase].file+'">'+versions[j]+'<img alt="'+names[i]+' — '+versions[j]+'" src="frames/'+r.frames[phase].file+'" width="1920" height="1080"></a>').join('')+'</div></section>').join('')}
<nav>${runs.map((r,j)=>'<a href="reports/'+r.report+'">'+versions[j]+' · '+r.checks+' checks</a>').join('')}</nav></body></html>`;
}
async function main(){
  const runs=[];
  for(const [i,group] of groups.entries())runs.push(await validate(group,i));
  assert.deepEqual(runs[1].packages,runs[2].packages,'Native and J tests used different candidates');
  assert.equal(digests.size,18);
  const results=[];
  for(const spec of boards)results.push(await board(spec,runs));
  const record={runs,boards:results};
  pending.set('checks.json',Buffer.from(JSON.stringify(record,null,2)+'\n','utf8'));
  pending.set('index.html',Buffer.from(html(runs),'utf8'));
  if(!opt.plan){
    for(const [file,data] of pending){
      fs.mkdirSync(path.dirname(dest(file)),{recursive:true});
      fs.writeFileSync(dest(file),data);
      assert(data.equals(read(dest(file))),'Output changed '+file);
    }
  }
  console.log(opt.plan?'Validated':'Saved',runs.map(r=>r.report).join(', '),digests.size,'unique captures,',results.reduce((n,b)=>n+b.details.length,0),'details',target);
}
main().catch(e=>{console.error(e);process.exitCode=1});
