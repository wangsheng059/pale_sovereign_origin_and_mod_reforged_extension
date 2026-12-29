// Compile the J roster into double-density v17 brushes. Never modify original game atlases.
// Use inventory.py, prepare.cjs --extract, size_catalog.py and export_j.cjs first.
const fs=require("node:fs"),path=require("node:path"),crypto=require("node:crypto");
const {PNG}=require('pngjs'),sharp=require("sharp"),assert=require("node:assert/strict");
const {pack}=require("./pack_layers.cjs"), {sourceAt,getMask}=require("./export_layers.cjs");
const {daylight}=require("./light.cjs"),{displayPass}=require("./weathered.cjs");
const game=path.resolve(__dirname,"../../integration/pale_sovereign");
const dir=path.join(__dirname,'masters_j_all'),temp=path.resolve(__dirname,"../../dist/field_study/ja");
const json=file=>JSON.parse(fs.readFileSync(file,"utf8").replace(/^\uFEFF/,""));
const catalog=json(path.join(__dirname,"all_sources.json")), overrides=json(path.join(__dirname,"all_fit.json"));
const size=json(path.join(temp,"../sizes.json")).mounts;
const roster=json(path.resolve(__dirname,"../../tools/faction_tests/j_all_roster.json"));
const sha=b=>crypto.createHash("sha256").update(b).digest("hex");
const {applyShade,stats}=require("./field_shadows.cjs");
const {fitTail}=require("./tail_fit.cjs");
const all=[],labels={},beasts={},seats={},actors={},report={sources:{},pieces:{},roster:{}};
const partial=process.argv.includes("--inspect");
fs.mkdirSync(temp,{recursive:true});
// Assign independent transparent components to their row and column. This permits
// the plume on row two to extend into a transparent margin of row one.
function parts(buf,key){
  const {width:w,height:h,data:d}=PNG.sync.read(buf),n=w*h;
  const marks=new Int32Array(n),stack=new Int32Array(n),chunks=[];
  for(let p=0;p<n;p++){
    if(marks[p]||d[p*4+3]<68)continue;
    let count=1,a=0,l=w,r=0,t=h,b=0,idx=chunks.length+1;
    stack[0]=p;marks[p]=idx;
    while(a<count){
      const k=stack[a++],x=k%w,y=(k/w)|0;
      l=Math.min(l,x);r=Math.max(r,x);t=Math.min(t,y);b=Math.max(b,y);
      for(let v=Math.max(y-1,0);v<=Math.min(h-1,y+1);v++)for(let u=Math.max(0,x-1);u<=Math.min(w-1,x+1);u++){
        const z=v*w+u;if(!marks[z]&&d[4*z+3]>=68){marks[z]=idx;stack[count++]=z}
      }
    }
    chunks.push({idx,count,l,r,t,b});
  }
  const pieces=chunks.filter(c=>c.count>n*.012);
  const cells=Array.from({length:6},()=>[]);
  for(let c of pieces)cells[Math.floor(3*(c.l+c.r)/2/w)+3*Math.floor((c.t+c.b)/h)].push(c);
  if(cells.some(c=>!c.length))throw Error(key+" merged or empty "+JSON.stringify(pieces));
  return cells.map((list,i)=>{
    const l=Math.max(0,Math.min(...list.map(c=>c.l))-2),t=Math.max(0,Math.min(...list.map(c=>c.t))-2);
    const r=Math.min(w-1,Math.max(...list.map(c=>c.r))+2),b=Math.min(h-1,Math.max(...list.map(c=>c.b))+2);
    assert(r-l>w*.145&&b-t>h*.23,key+" undersized "+i);
    const pixel=new PNG({width:r-l+1,height:b-t+1,fill:true}),members=new Set(list.map(c=>c.idx));
    for(let y=t;y<=b;y++)for(let x=l;x<=r;x++){
      const k=y*w+x,a=d[k*4+3];if(!a)continue;
      let yes=members.has(marks[k]);
      if(!yes&&!marks[k])for(let v=y-2;v<=y+2&&!yes;v++)for(let u=x-2;u<=x+2;u++)if(members.has(marks[v*w+u])){yes=true;break}
      if(yes)pixel.data.writeUInt32LE(d.readUInt32LE(4*k),4*((y-t)*pixel.width+x-l));
    }
    return {buffer:PNG.sync.write(pixel),box:[l,t,pixel.width,pixel.height],components:list.length};
  });
}
function add(name,img,x,y){
  const buffer=PNG.sync.write(img);all.push({name,buffer,x:x*2,y:y*2});
  return sha(buffer);
}
function fitActor(id){
  const orc=id.startsWith("orc_"),gob=id.includes("goblin"),hero=id.includes("_boss")||id.endsWith("_hero")||id==="grandmaster";
  return orc?[99,112]:gob?hero?[88,107]:[82,95]:hero?[94,113]:[88,104];
}
function fitMount(id,s){
  const f=size[id].family,w=Math.round(137*Math.sqrt(s/7));
  const v=f==="spider"?[150,131,-17,41]:f==="giant_bat"?[123,121,-18,40]:
    id==="bone_dragon"?[169,161,-21,47]:[Math.min(w+4,160),Math.min(Math.round(145*Math.sqrt(s/7)),161),-18,s>=9?49:45];
  return overrides.seats[id]||v;
}
const natural={wild_wyvern_young:[147,138],wild_wyvern:[165,158],bp_flamewing_wyvern_boss:[170,158],
 bp_flamewing_wyvern_boss_p2:[165,160],wild_gryphon:[162,151],wild_eagle:[138,133],frost_eagle:[141,136],
 bp_ash_vulture:[122,126],vampiric_bat:[121,116],bp_gargoyle:[126,135],pale_barrow_crows:[119,101],
 rf_draugr_frost_raven:[110,111],wild_giant_spider:[154,134],undead_spider:[154,134],fh_temporary_bat:[114,109]};
const rtab=new Set(["carrion_vulture","giant_spider","undead_giant_spider"]);
async function emit(sheet,id,kind,entry,i){
  if(sheet==="spiders"&&!rtab.has(id))kind="beast";
  const seat=kind==="mount",unit=kind==="rider",m=seat?size[id]:null;
  const [W,H,sx,sy]=seat?fitMount(id,m.size):unit?fitActor(id):natural[id];
  const w=2*W,h=2*H,profile=unit?7:id.includes("wyvern")||id.includes("dragon")?4:id.includes("spider")?6:3;
  const cfg={...daylight,exposure:[...daylight.exposure],riderWindows:daylight.riderWindows.map(()=>null)};
  cfg.exposure[profile]=unit?0.92:0.88;
  const src=await sharp(entry.buffer).resize(w,h,{fit:"fill",kernel:"lanczos3"}).png().toBuffer();
  const graded=PNG.sync.read(displayPass(src,profile,cfg).graded);
  // Repeat the field study's mid-tone calibration, with a rolloff at highlight and shadow extremes.
  const d=graded.data,contrast=unit?1.05:1.13,sat=unit?1.05:1.16;
  for(let p=0;p<d.length;p+=4)if(d[p+3]){
    const y=d[p]*.2126+d[p+1]*.7152+d[p+2]*.0722;
    const b=y+(y-72)*(contrast-1)*Math.min(1,y/40,(255-y)/115),ch=1+(sat-1)*Math.min(1,y/32,(255-y)/60);
    for(let k=p;k<p+3;k++)d[k]=Math.max(0,Math.min(255,Math.round(b+(d[k]-y)*ch)));
  }
  const name="ja_"+id,brace=seat?60:59;
  const x=-Math.round(W/2)-(overrides.tailOffset[id]||0),y=H-brace;
  const tail=unit?undefined:fitTail(graded,id,x,y);
  applyShade(graded,id);
  const preview=PNG.sync.write(graded);fs.writeFileSync(path.join(temp,id+".png"),preview);
  let cuts={};
  if(seat){
    const f=m.family,high=f==="spider",v=sheet==="dragons";
    const border=overrides.cuts[id]||(high?"M0 65L25 61Q39 65 50 55L72 28H100V100H0Z":
      v?"M0 54L30 56Q42 65 56 58L64 41 64 24 59 0H100V100H0Z":
      "M0 53L18 53Q37 61 49 55L53 40 55 23 55 0H100V100H0Z");
    cuts={front:border,saddle:"M17 28H67V67H17Z",back:"*"};
    seats[id]={Name:name,RX:sx,RY:sy,Size:m.size,Socket:+(m.size===5?1.055:m.size===11?1.24:f==="spider"?1.18:1.16).toFixed(3)};
  }else if(unit){
    cuts={head:"M0 0H100V55L83 52Q68 60 50 54L31 45 0 48Z",armor:"M0 56Q47 47 100 58V90H0Z",body:"*"};
    actors[id]={Name:name,H,W};
  }else{
    cuts={body:"*"};beasts[id]={Name:name,Socket:W<123?1:W>150?1.18:1.10};
  }
  const mask=Object.fromEntries(Object.entries(cuts).map(([k,v])=>[k,getMask(w,h,v,50/w,50/h)]));
  const split=sourceAt(7,mask,null,null,d,w,h,true);
  assert.equal(split.difference,0);let hashes={};
  for(const [part,piece] of Object.entries(split.part)){
    hashes[part]=add(name+"_"+part,piece,x,y);
    if(seat)fs.writeFileSync(path.join(temp,id+"_"+part+".png"),PNG.sync.write(piece));
  }
  report.pieces[id]={sheet,cell:i,kind,box:entry.box,components:entry.components,world:[x,y,W,H],size:m?.size||null,tail,sha:sha(preview),hashes};
}
async function main(){
 let failed=false;
 for(const [sheet,row] of Object.entries(catalog)){
  const source=overrides.sheets[sheet]||sheet;
  const file=path.join(dir,source+".png");
  if(partial&&!fs.existsSync(file))continue;
  const bytes=fs.readFileSync(file);
  report.sources[source]=sha(bytes);
  try{
    const pieces=parts(bytes,source);
    for(let i=0;i<6;i++)await emit(sheet,row.slots[i],row.type,pieces[i],i);
    console.log(sheet,source,pieces.map(v=>v.box.slice(2).join("x")).join(" "));
  }catch(e){failed=true;console.log(e.stack)}
 }
 if(failed)throw Error("Some sheets need correction");
 if(partial)return;
 for(const row of roster){
    const {role,kind,key}=row;
    assert(role in actors||role in beasts||role==="noble_citadel_marshal_boss"||role==="militia",key);
    labels[key]={ID:role,Kind:kind};
    report.roster[key]={role,kind,mount:row.mount||null};
 }
 const remaining=Object.entries(size).filter(([id,v])=>["wyvern","pegasus","gryphon","raptor","vulture","giant_bat"].includes(v.family)||["giant_spider","undead_giant_spider"].includes(id));
 for(let [id] of remaining)assert(id in seats||["wyvern_tamed","royal_gryphon"].includes(id),id);
 assert.equal(Object.keys(seats).length,27);
 const atlas=pack(all,game,"pale_field_j_all");
 const sq=o=>typeof o==="object"?"{"+Object.entries(o).map(([key,v])=>key+"="+sq(v)).join(",")+"}":JSON.stringify(o);
 const lines=["// Generated by art/field_study/export_all.cjs. No global equipment changes."];
 for(const [key,items] of Object.entries({Actors:actors,Seats:seats,Beasts:beasts,Rows:labels})){
   lines.push("::PaleSovereign.FieldJAll."+key+" <- {",Object.entries(items).map(([k,v])=>"    "+k+" = "+sq(v)).join(",\n"),"};");
 }
 fs.writeFileSync(path.join(game,"pale_sovereign/field_j_all_slots.nut"),lines.join("\n")+"\n");
 Object.assign(report,{shade:stats,atlas,atlasSHA:sha(fs.readFileSync(path.join(game,atlas.sheet))),brushSHA:sha(fs.readFileSync(path.join(game,'brushes',atlas.brush)))});
 fs.writeFileSync(path.join(__dirname,"all_layers.json"),JSON.stringify(report,null,2)+"\n");
 console.log("Roster",Object.keys(labels).length,"sprite count",atlas.sprite_count,atlas.atlas_wh);
}
main().catch(e=>{console.error(e.stack);process.exitCode=1});
