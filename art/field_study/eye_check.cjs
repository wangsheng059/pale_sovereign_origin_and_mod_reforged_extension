// Contact sheets made from the recorded master boundaries only. No sprite writes.
'use strict';
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const sharp=require('sharp'),{createCanvas}=require('@napi-rs/canvas');
const hash=bytes=>require('node:crypto').createHash('sha256').update(bytes).digest('hex');
const root=path.resolve(__dirname,'../../dist/jeyes');
const join=(...parts)=>path.join(__dirname,...parts);
const read=rel=>fs.readFileSync(join(rel));
const load=rel=>JSON.parse(read(rel).toString('utf8').replace(/^\uFEFF/,''));
const recipes=load('all_layers.json'),fit=load('all_fit.json'),original=load('j_layers.json');
const roster=load('../../tools/faction_tests/j_all_roster.json').map((r,n)=>({...r,id:String(n+1).padStart(3,'0')}));
const special={
  noble_gryphon_knight:'flat_compact3',orc_wyvern_rider:'flat_compact4',
  wild_giant_spider:'spider',noble_citadel_marshal_boss:'marshal'
};
function lookup(r){
  if(r.key in special)return [special[r.key]];
  const name=r.role==='militia'?'pale_siege_rf_man_at_arms':r.role==='noble_citadel_marshal_boss'?'marshal':
    r.kind==='raised'&&r.role==='wild_giant_spider'?'undead_spider':r.role;
  const mid=({royal_gryphon:'flat_fold_seat3',wyvern_tamed:'flat_fold_seat4'})[r.mount]||r.mount;
  return [name,mid].filter(Boolean);
}
const forRole=role=>roster.filter(r=>lookup(r).includes(role)).map(r=>r.id);
const files=new Map();
function checked(file,digest){
  if(!files.has(file)) {
    const b=read(file);
    assert.equal(hash(b),digest,'Re-export before inspection: '+file);
    files.set(file,b);
  }
  return files.get(file);
}
const areas=[
 ['people-1',['north','south','court','tribe']],
 ['people-2',['holy','soldiers','barrow','legion']],
 ['mounts',['wings','griffins','raptors','dragons']],
 ['beasts',['spiders','wild','swarm']],
 ['special',['special']]
];
async function contact(name,list){
  const cols=6,step=225,stride=247,width=step*cols,height=stride*Math.ceil(list.length/cols);
  const canvas=createCanvas(width,height),ctx=canvas.getContext('2d'),parts=[];
  ctx.fillStyle='#16211e';ctx.fillRect(0,0,width,height);
  for(const [i,item] of list.entries()){
    const {role,file,scope,box,uses,cell}=item;
    const [l,t,w,h]=box,x=i%cols*step,y=Math.floor(i/cols)*stride;
    const hero=scope==='special',rider=scope==='rider',spider=role.includes('spider');
    const left=Math.round(w*(hero||spider?0:rider?0.1:0.38)),top=spider&&!hero?Math.floor(h*.13):0;
    const rect={left:l+left,top:t+top,width:w-left,height:Math.round(h*(hero?.84:rider?.57:spider?.80:.63))};
    const pic=await sharp(files.get(file)).extract(rect).resize(step-7,stride-68,{fit:'inside'}).png().toBuffer({resolveWithObject:true});
    parts.push({input:pic.data,left:x+Math.floor((step-pic.info.width)/2),top:y+Math.floor((stride-68-pic.info.height)/2)});
    for(const [line,str] of [role,uses.length?uses.join(' '):'—',path.basename(file,'.png')+' / '+(cell+1)].entries()){
      ctx.fillStyle=['#f0eddf','#ddbc74','#98ac9d'][line];ctx.font=(line===0?'bold ':'')+'14px Segoe UI';
      ctx.fillText(str,x+8,y+stride-49+line*18,step-15);
    }
  }
  await sharp(canvas.toBuffer('image/png')).composite(parts).png().toFile(path.join(root,name+'.png'));
}
// --gallery <folder> reads all_gallery.cjs output. Optionally set --out <folder>.
// Contact sheets pair original daylight and night crops without contrast changes.
async function fieldBoards(gallery,target){
  const data=JSON.parse(fs.readFileSync(path.join(gallery,'checks.json'),'utf8'));
  const rows=data.jobs.flatMap(j=>j.units).sort((a,b)=>+a.id-Number(b.id));
  assert.equal(rows.length,data.units);
  assert.equal(new Set(rows.map(u=>u.id)).size,rows.length);
  const dark=rows.every(u=>u.nightCrop);
  assert(dark||rows.every(u=>!u.nightCrop),'Mixed day/night coverage');
  const index={scale:2,night:dark,entries:rows.length,galleryHash:hash(fs.readFileSync(path.join(gallery,'checks.json'))),boards:[]};
  const w=164,h=118,strideX=w*2+6,strideY=h*2*(dark?2:1)+45;
  fs.mkdirSync(target,{recursive:true});
  for(let start=0;start<rows.length;start+=10){
    const batch=rows.slice(start,start+10),entries=[];
    const width=strideX*5+20,height=strideY*Math.ceil(batch.length/5)+68;
    const canvas=createCanvas(width,height),ctx=canvas.getContext('2d'),parts=[];
    ctx.fillStyle='#15201d';ctx.fillRect(0,0,width,height);
    const range=batch[0].id+'–'+batch.at(-1).id;
    const label=(text,x,y,limit,font='16px "Microsoft YaHei","Segoe UI",sans-serif',color='#f2ebdb')=>{
      ctx.font=font;ctx.fillStyle=color;ctx.fillText(text,x,y,limit);
    };
    label('J 版实机  /  '+range+'     ·     头部 2×',16,35,570,'bold 23px "Microsoft YaHei","Segoe UI",sans-serif');
    label((dark?'上图日光，下图夜间光照。':'日光。')+'直接放大原始像素，未重新调色或锐化。',609,34,870,undefined,'#a5bbae');
    for(const [i,u] of batch.entries()){
      const x=12+(i%5)*strideX,y=53+Math.floor(i/5)*strideY;
      assert.equal(roster[+u.id-1].key,u.key,'Unexpected identity '+u.id);
      const spider=(u.mount||u.role).includes('spider');
      const airborne=u.normal.pose.air==='true'||u.normal.pose.air===true;
      const wildlife=recipes.pieces[u.role]?.kind==='beast';
      const top=u.mount?(airborne?57:67):spider?94:wildlife?Math.max(62,212-recipes.pieces[u.role].world[3]):102;
      const box={left:u.mount&&!airborne?45:33,top,width:w,height:h};
      const record={id:u.id,key:u.key,box};
      label(u.id,x+4,y+21,39,'bold 16px "Segoe UI",sans-serif','#efbf76');
      label(u.name.split(' · ')[0]+(u.mountName?' / '+u.mountName:''),x+45,y+21,strideX-57);
      for(const [j,phase] of (dark?['day','night']:['day']).entries()){
        const file=j?u.nightCrop:u.crop;
        assert.equal(file,(j?'night':'units')+'/'+u.id+'.png');
        const src=fs.readFileSync(path.join(gallery,file));
        const digest=hash(src);
        assert.equal(digest,j?u.nightSha256:u.sha256,'Wrong crop hash for '+file);
        const image=await sharp(src).extract(box).resize(w*2,h*2,{kernel:'nearest'}).png().toBuffer();
        parts.push({input:image,left:x,top:y+30+j*(h*2+2)});
        record[phase]={file,sha256:digest};
      }
      entries.push(record);
    }
    const file='eyes-'+batch[0].id+'-'+batch.at(-1).id+'.png';
    const sheet=await sharp(canvas.toBuffer('image/png')).composite(parts).png().toBuffer();
    fs.writeFileSync(path.join(target,file),sheet);
    index.boards.push({file,sha256:hash(sheet),entries});
  }
  fs.writeFileSync(path.join(target,'eyes.json'),JSON.stringify(index,null,2)+'\n');
  console.log(rows.length,'units,',index.boards.length,'2x boards, night:',dark,target);
}
async function main(){
  const {values}=require('node:util').parseArgs({options:{gallery:{type:'string'},out:{type:'string'}}});
  if(values.gallery)return fieldBoards(path.resolve(values.gallery),values.out?path.resolve(values.out):path.join(root,'client'));
  assert(!values.out,'--out is a gallery option');
  fs.mkdirSync(root,{recursive:true});
  const list=[];
  for(const [role,{sheet,kind:scope,cell,box}] of Object.entries(recipes.pieces)){
    const master=fit.sheets[sheet]||sheet,file='masters_j_all/'+master+'.png';
    checked(file,recipes.sources[master]);
    list.push({role,file,sheet,scope,cell,box,uses:forRole(role)});
  }
  for(const role of ['flat_compact3','flat_compact4','flat_fold_seat3','flat_fold_seat4','marshal','spider']){
    const current=({flat_compact3:'iris_compact3',flat_compact4:'gaze_compact4',flat_fold_seat3:'iris_seat3',
      flat_fold_seat4:'gaze_seat4',marshal:'gaze_marshal'})[role]||role;
    const file=Object.keys(original.sources).find(f=>path.basename(f,'.png')===current);
    const data=checked(file,original.sources[file]);
    const {width,height}=await sharp(data).metadata();
    list.push({role,file,sheet:'special',scope:'special',cell:0,box:[0,0,width,height],uses:forRole(role)});
  }
  for(const [name,names] of areas){
    const rows=list.filter(r=>names.includes(r.sheet));await contact(name,rows);
    console.log(name, rows.map(r=>r.uses.join('/')||'-').join(' '));
  }
  fs.writeFileSync(path.join(root,'source-roles.json'),JSON.stringify(list,null,2)+'\n');
}
main().catch(err=>{console.error(err);process.exitCode=1});
