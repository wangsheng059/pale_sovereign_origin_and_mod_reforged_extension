// Contact sheet of original game pixels only. Run after all_gallery.cjs:
// node tail_review.cjs --gallery <new archive> [--prior <earlier archive>] [--out <directory>]
'use strict';
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const assert=require('node:assert/strict'),{parseArgs}=require('node:util');
const sharp=require('sharp'),{createCanvas}=require('@napi-rs/canvas');
const {values:opts}=parseArgs({options:{gallery:{type:'string'},prior:{type:'string'},out:{type:'string'}}});
const hash=bytes=>crypto.createHash('sha256').update(bytes).digest('hex');
const read=file=>fs.readFileSync(file);
function archive(folder){
  const root=path.resolve(folder);
  const checks=JSON.parse(read(path.join(root,'checks.json')).toString('utf8'));
  const records=new Map(),frames=new Map();
  for(const job of checks.jobs)for(const u of job.units){
    const kind=u.mount||u.role;
    if(!/(wyvern|dragon|gryphon)/.test(kind)||(!u.mount&&/(_rider|_knight)$/.test(kind)))continue;
    assert(!records.has(u.key),'Duplicate unit '+u.key);
    records.set(u.key,{u,job});
  }
  assert(records.size,'No dragon or gryphon poses');
  function frame(file){
    if(!frames.has(file)){
      const bytes=read(path.join(root,'frames',file));
      assert.equal(hash(bytes),checks.frames[file].sha256,'Changed capture '+file);
      frames.set(file,bytes);
    }
    return frames.get(file);
  }
  return {root,records,frame,checks};
}
const width=96,height=60,gap=6,step=width*2+gap,stride=height*2+gap;
async function main(){
  assert(opts.gallery,'Missing --gallery');
  const current=archive(opts.gallery),prior=opts.prior&&archive(opts.prior);
  const out=opts.out?path.resolve(opts.out):current.root;
  const poses=[...current.records.values()].sort((a,b)=>a.u.id.localeCompare(b.u.id));
  const columns=[];
  if(prior)columns.push(['上轮日光',prior,'normal']);
  columns.push(['本轮日光',current,'normal']);
  if(poses.every(({u})=>u.night))columns.push(['本轮夜光',current,'night']);
  columns.push(['本轮相邻站位',current,'adjacent']);
  const cols=columns.length,banner=122,labels=243;
  const canvas=createCanvas(labels+step*cols+12,banner+stride*poses.length+14),ctx=canvas.getContext('2d');
  const text=(s,x,y,size,color,bold=false,limit=canvas.width-40)=>{
    ctx.font=(bold?'700 ':'400 ')+size+'px "Microsoft YaHei","Segoe UI",sans-serif';
    ctx.fillStyle=color;ctx.fillText(s,x,y,limit);
  };
  const gold='#e9c187',pale='#f0eadb',muted='#afc4b4';
  ctx.fillStyle='#101916';ctx.fillRect(0,0,canvas.width,canvas.height);
  text('狮鹫与飞龙  /  实机尾部 2×',19,39,26,pale,true);
  text('同一格心取景，保留地形、草丛和前排单位遮挡。放大原始像素，未补画。'+(prior?'横线表示没有可比的旧版原图。':''),20,70,15,muted);
  text(poses.length+' 项外观及骑乘组合',19,106,16,gold,true);
  columns.forEach(([label],i)=>text(label,labels+i*step,106,16,gold,true));
  const images=[],entries=[];
  for(const [index,{u}] of poses.entries()){
    const top=banner+index*stride,notes={id:u.id,key:u.key,views:[]};
    ctx.fillStyle=index%2?'#192822':'#20322b';ctx.fillRect(14,top,labels-20,height*2);
    text(u.id,24,top+31,16,gold,true);
    text(u.name.split(' · ')[0],24,top+61,17,pale,true,labels-34);
    text(u.mountName||u.category,24,top+92,15,muted,false,labels-34);
    for(const [i,[label,source,phase]] of columns.entries()){
      const rec=source.records.get(u.key),left=labels+step*i;
      if(!rec){text('—',left+84,top+66,20,muted);continue}
      const file=rec.job[phase],pose=rec.u[phase];
      assert(pose&&file,label+' unavailable for '+u.key);
      const active=pose.layers.find(layer=>layer.layer===(u.mount?'pale_mount_front':'body'));
      assert(active,pose.key+' missing mount layer');
      const flipped=String(active.flip)==='1';
      const box={left:pose.center.x+(flipped?12:-108),top:pose.center.y-24,width,height};
      const input=await sharp(source.frame(file)).extract(box).resize(width*2,height*2,{kernel:'nearest'}).png().toBuffer();
      images.push({input,left,top});
      notes.views.push({phase,prior:source!==current,file,sha256:source.checks.frames[file].sha256,box,flipped});
    }
    entries.push(notes);
  }
  const sheet=await sharp(canvas.toBuffer('image/png')).composite(images).png().toBuffer();
  fs.mkdirSync(out,{recursive:true});
  fs.writeFileSync(path.join(out,'tails.png'),sheet);
  fs.writeFileSync(path.join(out,'tails.json'),JSON.stringify({sha256:hash(sheet),entries},null,2)+'\n');
  console.log(entries.length,'entries;',images.length,'field details:',path.join(out,'tails.png'));
}
main().catch(e=>{console.error(e);process.exitCode=1});
