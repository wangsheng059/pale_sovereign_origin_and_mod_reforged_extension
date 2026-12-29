// Study VI. Run inventory.py, prepare.cjs --extract and size_catalog.py before this script.
// This exporter registers complete transparent originals. No game atlas or script is changed.
const fs = require("node:fs"), path = require("node:path"), crypto = require("node:crypto");
const assert = require("node:assert/strict");
const { createCanvas, loadImage } = require("@napi-rs/canvas");
const sharp = require("sharp");
const { review, f, all, render, tile, sampleNames, refs, ink, paper, sub, brass, label, fill, save, banner } = require("./proof.cjs");
const { crop } = require("./classic.cjs");
const { daylight, stats } = require("./light.cjs");
const { displayPass, sheets } = require("./weathered.cjs");
const base = review + "第五轮", dest = review + "第六轮";
const read = (...p) => fs.readFileSync(path.join(...p));
const sha = (b) => crypto.createHash("sha256").update(b).digest("hex");
const previous = JSON.parse(read(base,"proof.json")), oldPage = read(base,"index.html");
assert.equal(sha(oldPage), previous.files["index.html"]);
const stored = JSON.parse(oldPage.toString().match(/const frames\s*=\s*(\[.*?\]),\s*meta\s*=/s)[1]);
const frames = [], meta = [], sources = {}, evidence = [];
const roster = [1,3,4,7,6];
// The new masters omit the broad reflections already. Match the G lighting range
// without applying its old highlight suppression a second time.
const exposure = {1:[1.11,1.085],3:[0.96,0.99],4:[1.085,1.09],7:[1.045,1.045],6:[0.976,0.976]};
const fieldLight = {...daylight,exposure:[...daylight.exposure],riderGain:[...daylight.riderGain]};
for (const i of roster) [fieldLight.exposure[i],fieldLight.riderGain[i]]=exposure[i];
const names = {1:"knight",3:"gryphon",4:"wyvern",7:"marshal",6:"spider"};
const captions = {
  1:"钢甲反光、红布与皮带",
  3:"翼根阴影、羽片分组与铜盔",
  4:"旧铁甲、龙鳞与翼膜",
  7:"皮肤、胡须与披风",
  6:"补样   /   腿节、爪尖与后腹",
};
const headers = ["游戏原版参照", "H   /   上轮造型", "I   /   材质重绘"];
const decode = (u) => Buffer.from(u.split(",")[1],"base64");
const id = i => String(i+1).padStart(2,"0");
const rawPixels = c => c.getContext("2d").getImageData(0,0,c.width,c.height).data;
function inspect(i, sprite, z) {
  const isolate = layer => render(i,4,z,false,{...sprite,scale:0.94,isolate:layer});
  const body = isolate("figure"), base = isolate("pedestal");
  const w=body.width,h=body.height, parts = [rawPixels(body),rawPixels(base)].map(d=>{
    const lo=Array(w).fill(h),hi=Array(w).fill(-1);
    let count=0, border=0;
    for(let p=0;p<w*h;p++)if (d[4*p+3]>=128){
      const x=p%w,y=Math.floor(p/w);
      lo[x]=Math.min(lo[x],y);hi[x]=Math.max(hi[x],y);
      count++;
      if(!x || !y || x===w-1 || y===h-1)border++;
    }
    return {lo,hi,count,border};
  });
  const [a,b]=parts;
  assert(!a.border && !b.border && a.count>200 && b.count>100);
  const left=b.hi.findIndex(v=>v>=0),right=b.hi.findLastIndex(v=>v>=0);
  const mid=(left+right)/2, r=(right-left)*0.36;
  let maxGap=0;
  for(let x=Math.ceil(mid-r);x<=Math.floor(mid+r);x++)
    maxGap=Math.max(maxGap,(b.lo[x]-a.hi[x]-1)/z);
  const rim=(b.hi[Math.floor(mid)]-a.hi[Math.floor(mid)])/z;
  return {maxGap,rim,pixels:a.count,clipped:a.border};
}
async function register(i) {
  const row=previous.units[i], ref=row.H, [x,y,w,h]=ref.rect;
  const file="masters_material/"+names[i]+".png", bytes=read(__dirname,file);
  const md=await sharp(bytes).metadata();
  assert(md.hasAlpha && md.format==="png",file+" needs transparency");
  const box=await crop(bytes,i,false);
  assert(box.width>=2*w && box.height>=2*h);
  const raw=await sharp(bytes).extract(box).resize(w*2,h*2,{fit:"fill",kernel:"lanczos3"}).png().toBuffer();
  const pixels=displayPass(raw,i,fieldLight).graded;
  const sprite={image:await loadImage(pixels),rect:[x,y,w,h],scale:0.94};
  sources[file]=sha(bytes);
  all["foot"+i]=await loadImage(f("foot"+i+".png"));
  const I={sheet:file,source:[md.width,md.height],box,rect:sprite.rect,hash:sha(pixels),...stats(pixels)};
  const hBytes=read(__dirname,ref.sheet);
  const old=await sharp(hBytes).extract(ref.box).resize(w*2,h*2,{fit:"fill",kernel:"lanczos3"}).png().toBuffer();
  const control=displayPass(old,i,daylight).graded;
  assert.equal(sha(control),ref.hash,"Archived H source mismatch");
  const subject={image:await loadImage(control),rect:ref.rect,scale:0.94};
  const registration=[];
  frames[i]=[];
  for(const z of [1,2]){
    const reference=decode(stored[i][z-1][0]), original=decode(stored[i][z-1][2]);
    assert.equal(sha(render(i,4,z,false,subject).toBuffer("image/png")),sha(original),"H anchor drift");
    const fresh=render(i,4,z,false,sprite).toBuffer("image/png");
    const Hfit=inspect(i,subject,z),Ifit=inspect(i,sprite,z);
    registration.push({zoom:z,H:Hfit,I:Ifit});
    const arr=[reference,original,fresh],series=["ref","h","i"];
    frames[i].push(await Promise.all(arr.map(b=>loadImage(b))));
    for (let k=0;k<3;k++) {
      const c=createCanvas(304*z,202*z);
      tile(c.getContext("2d"),frames[i][z-1][k],0,0,z);
      const filename="frames/"+id(i)+"-"+series[k]+"-"+z+"x.png";
      save(path.join(dest,filename),c);
      evidence.push({i,z,k,filename,sourceHash:sha(arr[k])});
    }
  }
  meta[i]={id:id(i),name:row.name,heading:row.heading,size:row.size,reference:row.reference,
    referenceUnit:refs[i],H:ref,I,registration};
  console.log(id(i),names[i],box.width,box.height,ref.median,I.median,JSON.stringify(registration));
}
function detail(i) {
  const w=1872,h=838,c=createCanvas(w,h),g=c.getContext("2d");
  fill(g,0,0,w,h,ink);
  banner(g,w,id(i)+"     "+sampleNames[i],meta[i].heading+"     /     "+captions[i]+"     ·     三列按 94% 显示","STUDY  VI     /     1×  +  2×");
  for(let k=0;k<3;k++){
    const x=16+616*k;
    fill(g,x,88,608,40,"#2a3531");
    label(g,k?headers[k]:refs[i],x+304,108,19,k?brass:paper,true,"center");
    // Reflect only the empty terrain in the margins. The centre uses the exact 1x field.
    g.save();
    g.translate(x+152,128);
    g.scale(-1,1);
    g.drawImage(all.grass,0,0,152,202,0,0,152,202);
    g.drawImage(all.grass,152,0,152,202,-456,0,152,202);
    g.restore();
    tile(g,frames[i][0][k],x+152,128,1);
    fill(g,x,338,608,40,"#2a3531");
    label(g,"2×",x+304,358,18,sub,true,"center","Georgia");
    tile(g,frames[i][1][k],x,378,2);
  }
  label(g,"静态样图    /    正常战场尺寸与两倍细节    ·    H 和 I 沿用同一底座、坐姿和画框",20,809,16,sub);
  save(path.join(dest,"units",id(i)+".png"),c);
}
async function verifyPanels(){
  const raster=async(file,rect)=>sharp(file).extract(rect).removeAlpha().raw().toBuffer();
  for (const r of evidence){
    const {i,k,z,filename}=r, width=304*z,height=202*z;
    const file=z===1?"01-normal.png":"02-double.png";
    const expected=await sharp(path.join(dest,filename)).removeAlpha().raw().toBuffer();
    const rect=(j,col)=>({left:16+(width+8)*col,top:173+(height+45)*j,width,height});
    const actual=await raster(path.join(dest,file),rect(roster.indexOf(i),k));
    assert(actual.equals(expected),"Board mismatch "+filename);
    if(k!==2){
      const historical=await raster(path.join(base,file),rect(i,k===0?0:2));
      assert(historical.equals(expected),"Previous comparison column mismatch "+filename);
    }
  }
}
async function main(){
  fs.mkdirSync(path.join(dest,"frames"),{recursive:true});
  fs.mkdirSync(path.join(dest,"units"),{recursive:true});
  const grass=await sharp(path.join(path.dirname(review),"骑兵与飞行美术/g166_friend.jpg"))
    .extract({left:18,top:481,width:304,height:202}).png().toBuffer();
  all.grass=await loadImage(grass);
  for(const i of roster) await register(i);
  const {board}=sheets({dest,head:headers,captions,meta,frames,edition:"VI",
    overview:"三列均按 94% 显示     ·     G 版光照，H 版轮廓     /     四组主样与巨蛛细爪补样"});
  board(roster,1,"01-normal");
  board(roster,2,"02-double");
  roster.forEach(detail);
  await verifyPanels();
  require("./material_gallery.cjs")(dest);
  const files=["index.html","01-normal.png","02-double.png",...roster.map(i=>"units/"+id(i)+".png"),...evidence.map(e=>e.filename)];
  const check={type:"Study VI / static preview",scale:0.94,density:2,
    control:sha(oldPage),sources,grass:sha(grass),exposure,units:roster.map(i=>meta[i]),
    verification:"Compared every exported cell against both boards and 20 original and H fields from the previous study. Registration uses alpha >=128 over the central 72 percent of each socket.",
    frames:evidence,files:Object.fromEntries(files.map(s=>[s,sha(read(dest,s))]))};
  fs.writeFileSync(path.join(dest,"proof.json"),JSON.stringify(check,null,2)+"\n");
}
main().catch(e=>{console.error(e.stack?.slice(0,980));process.exitCode=1});
