// Register the five approved J sprites. Run the field-study inventory and edges.cjs prerequisites first.
// Only hand occlusions use the clean replacement plates. The alternate saddle assemblies are rider-free.
const fs = require("node:fs"), path = require("node:path"), crypto = require("node:crypto");
const assert = require("node:assert/strict");
const { PNG } = require("pngjs");
const sharp = require("sharp");
const {applyShade,stats}=require("./field_shadows.cjs");
const {fitTail}=require("./tail_fit.cjs");
const { getMask, sourceAt } = require("./export_layers.cjs");
const { pack } = require("./pack_layers.cjs");
const { daylight } = require("./light.cjs");
const { displayPass } = require("./weathered.cjs");
const { crop } = require("./classic.cjs");
const { review } = require("./proof.cjs");
const cuts = require("./j_contours.cjs");
const seats = require("./j_saddles.cjs");
const out = path.resolve(__dirname,"../../integration/pale_sovereign");
const temp = path.resolve(__dirname,"../../dist/field_study/jlayers");
const book = JSON.parse(fs.readFileSync(path.join(review+"第七轮","proof.json"),"utf8"));
const light = {...daylight, exposure:[...daylight.exposure],riderGain:[...daylight.riderGain]};
const sha = b=>crypto.createHash("sha256").update(b).digest("hex");
const encode=PNG.sync.write, decode=PNG.sync.read;
const lift = [0,0,15,17,9,15,0,0];
// Display calibration in the atlas only. Leave the undisturbed masters and controls available.
// Contrast is centred on the body midtones with highlight and shadow roll-off.
const display = {
  1:{saturation:1.20,contrast:1.14,pivot:64},
  3:{saturation:1.18,contrast:1.16,pivot:83},
  4:{saturation:1.14,contrast:1.10,pivot:59}
};
function mountLayer(i,img) {
  const {saturation,contrast,pivot}=display[i];
  const out=decode(encode(img)), d=out.data;
  for(let p=0;p<d.length;p+=4) {
    if(!d[p+3])continue;
    const y=0.2126*d[p]+0.7152*d[p+1]+0.0722*d[p+2];
    const roll=Math.min(1,y/40,(255-y)/115);
    const brightness=y+(y-pivot)*(contrast-1)*roll;
    const chroma=1+(saturation-1)*Math.min(1,y/32,(255-y)/60);
    for(let k=p;k<p+3;k++)d[k]=Math.max(0,Math.min(255,Math.round(brightness+(d[k]-y)*chroma)));
  }
  return out;
}
const layers=[], units=[], sources={}, lines=Array(8).fill("    null");
function load(file) {
  const data=fs.readFileSync(path.join(__dirname,file));
  sources[file]=sha(data);
  return data;
}
async function prepare(i,b,box,w,h,wing=0) {
  // Register the empty left margin independently of the body. The only visible
  // pixels left of the first wing are the newly authored horizontal tail.
  if(wing>0){
    const target=new PNG({width:w,height:h,fill:true});
    const stop=44;
    const source=Math.round(wing*box.width);
    for(const [sx,dx,srcW,outW] of [[0,0,source,stop],[source,stop,box.width-source,w-stop]]){
      const f=decode(await sharp(b).extract({...box,left:box.left+sx,width:srcW}).resize(outW,h,{kernel:"lanczos3",fit:"fill"}).png().toBuffer());
      PNG.bitblt(f,target,0,0,outW,h,dx,0);
    }
    return displayPass(encode(target),i,light).graded;
  }
  const raw=await sharp(b).extract(box).resize(w,h,{kernel:"lanczos3",fit:"fill"}).png().toBuffer();
  return displayPass(raw,i,light).graded;
}
async function run(row){
  const i=+row.id-1, prefix="j7_"+row.id+"_", dir=path.join(temp,row.id);
  fs.mkdirSync(dir,{recursive:true});
  [light.exposure[i],light.riderGain[i]]=book.exposure[i];
  // Keep the seat baseline constant when the wings fold and the tail extends.
  // Register the low horizontal tails at the left. Keep the right edge and the saddle centre fixed.
  const compact={3:[-97,-84,172,158],4:[-91,-94,165,171],6:[-76,-69,154,134]};
  const {sheet,rect:oldRect,box}=row.J, [cx,cy,cw,ch]=oldRect;
  const rect=compact[i]||oldRect, [x,y,W,H]=rect, w=2*W,h=2*H;
  const folded=i===3||i===4;
  const dx=Math.round((W-Math.round(0.94*W))/2)+x*0.06;
  const dy=-(H-Math.round(0.94*H))+(-y+lift[i])*0.06;
  const tails={};
  function registered(buffer,pose){
    if(!folded)return buffer;
    const img=decode(buffer);
    tails[pose]=fitTail(img,prefix+pose,x,-y+lift[i]-H+img.height/2,dx,dy);
    return encode(img);
  }
  const control=await prepare(i,load(sheet),box,2*cw,2*ch);
  assert.equal(sha(control),row.J.hash,"Changed J master: "+sheet);
  const extension=i===4?68:i===3?88:0;
  const prefixPath=folded?(i===3?"masters_j_all/iris_":"masters_j_all/gaze_"):"masters_j_layers/";
  const revised=folded?load(prefixPath+"compact"+i+".png"):i===7?load("masters_j_all/gaze_marshal.png"):null;
  const bytes=revised?registered(await prepare(i,revised,await crop(revised,i,false),w,h,i===3?.199:0),"rider"):
    (i===6?await prepare(i,load(sheet),box,w,h):control);
  const hash=sha(bytes);
  if(revised)fs.writeFileSync(path.join(dir,"prior.png"),control);
  const master=decode(bytes).data;
  async function variant(key, prior=false) {
    const b=load((prior?"masters_j_layers/":prefixPath)+key+i+".png");
    const buf=await prepare(i,b,await crop(b,i,false),prior?2*cw:w,prior?2*ch:h,i===3&&!prior?.199:0);
    return decode(!prior&&key==="bare"?registered(buf,key):buf).data;
  }
  const bare=i<6?await variant("bare"):null;
  const off=(i===1||i===3)?await variant("off"):null;
  const masks=Object.fromEntries((folded?cuts.compact[i]:cuts[i]).map(([id,d])=>
    [id,getMask(w,h,d,i===6?cw/W:1,i===6?ch/H:1,extension)]));
  const split=sourceAt(i,masks,bare,off,master,w,h);
  const oldMasks=Object.fromEntries(cuts[i].map(([id,d])=>[id,getMask(2*cw,2*ch,d)]));
  const old=compact[i]?sourceAt(i,oldMasks,folded?await variant("bare",true):null,
    i===3?await variant("off",true):null,decode(control).data,2*cw,2*ch):split;
  const free=bare?sourceAt(i,Object.fromEntries(Object.entries(masks).filter(([id])=>!id.endsWith("_icon"))),
                           null,null,bare,w,h,true):null;
  const slots={}, mount={};
  const add=(key,img,top=2*(-y+lift[i]),left=2*x)=>{
    if(!key.endsWith("_control"))applyShade(img,prefix+key);
    const buffer=encode(img),name=prefix+key;
    let opaque=0;
    for(let k=3;k<img.data.length;k+=4)opaque+=+(img.data[k]>127);
    assert(opaque>0,"Empty layer: "+name);
    layers.push({name,buffer,x:left,y:top});
    fs.writeFileSync(path.join(dir,key+".png"),buffer);
    return {name,opaque,sha256:sha(buffer)};
  };
  for (const [id,img] of Object.entries(split.part)){
    const paint=img=>id.startsWith("pale_mount_")?mountLayer(i,img):img;
    slots[id]=add(id,paint(img));
    if(i<=6) slots[id].control=add(id+"_control",old.part[id],2*(-cy+lift[i]),2*cx).name;
    if(free&&!id.endsWith("_icon")) slots[id].swap=add(id+"_free",paint(free.part[id])).name;
  }
  fs.writeFileSync(path.join(dir,"assembled.png"),encode(split.whole));
  if(free)fs.writeFileSync(path.join(dir,"swap.png"),encode(free.whole));
  if(i<6){
    const seat=seats[i];
    const b=load(prefixPath+"seat"+i+".png"),bounds=await crop(b,i,false);
    const height=seat.height*2;
    const p=decode(registered(await prepare(i,b,bounds,w,height,i===3?.045:0),"seat"));
    const m=Object.fromEntries(seat.cuts.map(([key,d])=>[key,getMask(w,height,d,1,1,extension)]));
    const parts=sourceAt(i,m,null,null,p.data,w,height,true);
    for(const [id,img] of Object.entries(parts.part))
      mount[id]=add("seat_"+id,mountLayer(i,img),2*(-y+lift[i]-H)+height);
    fs.writeFileSync(path.join(dir,"empty.png"),encode(parts.whole));
    mount.height=height; mount.box=bounds; mount.difference=parts.difference;
  }
  const oldX=Math.round((cw-Math.round(0.94*cw))/2)+cx*0.06;
  const oldY=-(ch-Math.round(0.94*ch))+(-cy+lift[i])*0.06;
  lines[i]="    { X = "+dx.toFixed(2)+", Y = "+dy.toFixed(2)+", OldX = "+oldX.toFixed(2)+", OldY = "+oldY.toFixed(2)+", Slots = "+JSON.stringify(Object.keys(slots))+" }";
  units.push({id:row.id,i,hash,priorHash:row.J.hash,rect,slots,mount,tails:folded?tails:undefined,visible:split.visible,difference:split.difference,opened:split.opened});
  console.log(row.id,Object.keys(slots).length,split.visible,split.difference,split.opened);
}
async function main(){
  for(const row of book.units) await run(row);
  const proof=pack(layers,out,"pale_study_j");
  fs.writeFileSync(path.join(out,"pale_sovereign/field_study_j_slots.nut"),
    "// Generated by art/field_study/export_j.cjs from the approved J masters.\n::PaleSovereign.FieldStudyJ.Rows <- [\n"+lines.join(",\n")+"\n];\n");
  const audit={sources,units,display,proof,shade:stats,atlasSHA256:sha(fs.readFileSync(path.join(out,proof.sheet))),
    brushSHA256:sha(fs.readFileSync(path.join(out,"brushes",proof.brush)))};
  fs.writeFileSync(path.join(__dirname,"j_layers.json"),JSON.stringify(audit,null,2)+"\n");
  console.log("Verified atlas",proof.sprite_count,proof.atlas_wh);
}
main().catch(e=>{console.error(e.stack||e);process.exitCode=1});
