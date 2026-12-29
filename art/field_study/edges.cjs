// Study VII. Run inventory.py, prepare.cjs --extract and size_catalog.py from Study VI first.
// The approved control frames include their original terrain. Keep the files byte-identical.
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const assert = require("node:assert/strict");
const { createCanvas, loadImage } = require("@napi-rs/canvas");
const sharp = require("sharp");
const { review, f, all, render, tile, refs, ink, paper, brass, label, fill, save, banner } = require("./proof.cjs");
const { crop } = require("./classic.cjs");
const { daylight, stats } = require("./light.cjs");
const { displayPass, sheets } = require("./weathered.cjs");
const writeGallery = require("./edge_gallery.cjs");

const base = review + "第六轮", dest = review + "第七轮";
const read = (...parts) => fs.readFileSync(path.join(...parts));
const sha = (data) => crypto.createHash("sha256").update(data).digest("hex");
const previous = JSON.parse(read(base, "proof.json"));
const roster = previous.units.map(u => Number(u.id) - 1);
assert.deepEqual(roster, [1, 3, 4, 7, 6]);
const captions = {
  1: "面甲与肩甲的局部反光",
  3: "飞羽长短、重叠与翼根暗面",
  4: "颈侧碎鳞与喉部大鳞的衔接",
  7: "面部轮廓、须发与胸甲亮点",
  6: "细爪、腿节与甲壳斑纹",
};
const titles = ["游戏原版参照", "I   /   上轮材质", "J   /   本轮修订"];
const keys = ["ref", "i", "j"];
const frames = [], meta = [], evidence = [], sources = {};
const exposure = {1:[1.11,1.085],3:[0.875,1.01],4:[1.085,1.09],7:[1.12,1.09],6:[0.976,0.976]};
const light = {...daylight, exposure: [...daylight.exposure], riderGain: [...daylight.riderGain]};
for (const i of roster) [light.exposure[i], light.riderGain[i]] = exposure[i];

function mask(canvas) {
  const {width:w, height:h} = canvas;
  const d = canvas.getContext("2d").getImageData(0,0,w,h).data;
  const lo = Array(w).fill(h), hi = Array(w).fill(-1);
  let count=0, clipped=0;
  for (let p=0; p<w*h; p++) if (d[p*4+3]>=128) {
    const x=p%w, y=Math.floor(p/w);
    count++;
    lo[x]=Math.min(lo[x],y);
    hi[x]=Math.max(hi[x],y);
    if (!x || x===w-1 || !y || y===h-1) clipped++;
  }
  assert(count>100 && !clipped);
  return {lo, hi, count, clipped};
}
function fit(i, z, sprite) {
  const part = isolate => mask(render(i,4,z,false,{...sprite,isolate}));
  const body=part("figure"), foot=part("pedestal");
  const l=foot.hi.findIndex(x=>x>=0), r=foot.hi.findLastIndex(x=>x>=0);
  const mid=(l+r)/2, radius=(r-l)*0.36, col=Math.floor(mid);
  let maxGap=0;
  for (let x=Math.ceil(mid-radius); x<=Math.floor(mid+radius); x++)
    maxGap=Math.max(maxGap,(foot.lo[x]-body.hi[x]-1)/z);
  const rim=(foot.hi[col]-body.hi[col])/z;
  assert.equal(maxGap,0,"Gap above pedestal");
  assert(rim>0,"Missing front rim");
  return {maxGap,rim,pixels:body.count,clipped:body.clipped};
}
async function unit(u) {
  const i=Number(u.id)-1, rect=u.I.rect, [,,w,h]=rect;
  const sheet="masters_edges/"+(i===3 ? "gryphon_plumage.png" : path.basename(u.I.sheet));
  const master=read(__dirname,sheet), md=await sharp(master).metadata();
  assert(md.hasAlpha && md.format==="png");
  const box=await crop(master,i,false);
  assert(box.width>=2*w && box.height>=2*h);
  const raw=await sharp(master).extract(box).resize(w*2,h*2,{fit:"fill",kernel:"lanczos3"}).png().toBuffer();
  const bytes=displayPass(raw,i,light).graded;
  const sprite={image:await loadImage(bytes), rect, scale:previous.scale};
  const J={sheet,source:[md.width,md.height],box,rect,hash:sha(bytes),...stats(bytes)};
  sources[sheet]=sha(master);
  all["foot"+i]=await loadImage(f("foot"+i+".png"));
  const registration=[];
  frames[i]=[];
  for (const z of [1,2]) {
    const I=u.registration[z-1].I;
    registration.push({zoom:z,I,J:fit(i,z,sprite)});
    const row=[];
    for (const [k,key] of keys.entries()) {
      const filename="frames/"+u.id+"-"+key+"-"+z+"x.png";
      const target=path.join(dest,filename);
      if(k<2) {
        const control=read(base,filename);
        assert.equal(sha(control),previous.files[filename]);
        fs.writeFileSync(target,control);
      } else {
        const c=createCanvas(304*z,202*z);
        const fg=await loadImage(render(i,4,z,false,sprite).toBuffer("image/png"));
        tile(c.getContext("2d"),fg,0,0,z);
        save(target,c);
      }
      const image=await loadImage(target);
      assert(image.width===304*z && image.height===202*z);
      row.push(image);
      evidence.push({id:u.id,i,z,k,filename});
    }
    frames[i].push(row);
  }
  meta[i]={id:u.id,name:u.name,heading:u.heading,size:u.size,reference:u.reference,
    referenceUnit:refs[i],I:u.I,J,registration};
  console.log(u.id,"I/J median, P95, P99",...[u.I,J].map(v=>[v.median,v.bright,v.peak]),
    "rim",registration.map(v=>[v.I.rim,v.J.rim]));
}
function individual(i) {
  const u=meta[i], w=1872, c=createCanvas(w,838), g=c.getContext("2d");
  fill(g,0,0,w,838,ink);
  banner(g,w,u.id+"     "+u.name,u.heading+"     /     "+captions[i],"STUDY  VII     /     1×  +  2×");
  for (let k=0;k<3;k++) {
    const x=16+616*k;
    fill(g,x,88,608,40,"#2a3531");
    label(g,k?titles[k]:refs[i],x+304,108,19,k?brass:paper,true,"center");
    const normal=frames[i][0][k];
    // Extend the empty field into the two margins, keeping the 1x image intact.
    g.save();
    g.translate(x+152,128);
    g.scale(-1,1);
    g.drawImage(all.grass,0,0,152,202,0,0,152,202);
    g.drawImage(all.grass,152,0,152,202,-456,0,152,202);
    g.restore();
    g.drawImage(normal,x+152,128);
    fill(g,x,338,608,40,"#2a3531");
    label(g,"2×",x+304,358,18,brass,true,"center","Georgia");
    g.drawImage(frames[i][1][k],x,378);
  }
  label(g,"静态样图    /    正常战场尺寸与两倍细节    ·    I 和 J 采用同一画框、底座与显示比例",20,809,16,paper);
  save(path.join(dest,"units",u.id+".png"),c);
}
// Each inset is an unscaled crop from the 2x panel. Preserve native pixel values.
const details = [
  [1, "面甲与肩甲", 177, 107],
  [3, "近侧飞羽与翼根", 42, 36],
  [4, "兽人头盔与矛尖", 114, 18],
  [4, "飞龙颈侧与下颌", 297, 68],
  [7, "面部线条与胸甲", 181, 144],
  [6, "腿节与细爪", 222, 175],
];
function closeUps() {
  const w=1072, h=888, c=createCanvas(w,h), g=c.getContext("2d");
  fill(g,0,0,w,h,ink);
  banner(g,w,"局部对照    /    两倍细节","每组左侧为 I 版，右侧为 J 版。直接截取 2× 画框，保持原始像素。","STUDY  VII");
  for (const [j,[i,caption,sx,sy]] of details.entries()) {
    const x=16+(j%2)*528, y=94+Math.floor(j/2)*260;
    fill(g,x,y,520,40,"#29352f");
    label(g,meta[i].id+"    "+caption,x+260,y+20,17,paper,true,"center");
    label(g,"I",x+20,y+20,18,brass,true,"left","Georgia");
    label(g,"J",x+500,y+20,18,brass,true,"right","Georgia");
    for(let k=0;k<2;k++)g.drawImage(frames[i][1][k+1],sx,sy,256,204,x+k*264,y+40,256,204);
  }
  save(path.join(dest,"03-details.png"),c);
}
async function verify() {
  for (const {id,i,k,z,filename} of evidence) {
    const file=z===1?"01-normal.png":"02-double.png";
    const width=304*z, height=202*z, top=173+(height+45)*roster.indexOf(i);
    const patch=(dir,png,left,top)=>sharp(path.join(dir,png)).extract({left,top,width,height}).removeAlpha().raw().toBuffer();
    const expected=await patch(dest,filename,0,0);
    assert(expected.equals(await patch(dest,file,16+(width+8)*k,top)),filename);
    assert(expected.equals(await patch(dest,"units/"+id+".png",16+616*k+(z===1?152:0),z===1?128:378)),filename);
    if (k<2) {
      assert.equal(sha(read(dest,filename)),previous.files[filename]);
      assert(expected.equals(await patch(base,file,16+(width+8)*(k===0?0:2),top)),filename);
    }
  }
}
async function main(){
  for(const folder of ["frames","units"]) fs.mkdirSync(path.join(dest,folder),{recursive:true});
  const grass=await sharp(path.join(path.dirname(review),"骑兵与飞行美术/g166_friend.jpg"))
    .extract({left:18,top:481,width:304,height:202}).png().toBuffer();
  assert.equal(sha(grass),previous.grass);
  all.grass=await loadImage(grass);
  for (const u of previous.units) await unit(u);
  const {board}=sheets({dest,head:titles,captions,meta,frames,edition:"VII",
    overview:"三列均按 94% 显示     ·     细化轮廓、保留金属亮点，调整龙鳞与羽毛的疏密"});
  board(roster,1,"01-normal");
  board(roster,2,"02-double");
  roster.forEach(individual);
  closeUps();
  await verify();
  writeGallery(dest);
  const files=["index.html","01-normal.png","02-double.png","03-details.png",...previous.units.map(u=>"units/"+u.id+".png"),...evidence.map(e=>e.filename)];
  const proof={type:"Study VII / static preview",scale:previous.scale,density:2,control:sha(read(base,"proof.json")),
    sources,grass:sha(grass),exposure,units:roster.map(i=>meta[i]),frames:evidence,
    verification:"20 original and I fields identical to study VI, 30 fields matched to both sheet and unit panels. Pedestal fit measured over the central 72 percent of the visible width at alpha >= 128.",
    files:Object.fromEntries(files.map(name=>[name,sha(read(dest,name))]))};
  fs.writeFileSync(path.join(dest,"proof.json"),JSON.stringify(proof,null,2)+"\n");
}
main().catch(error=>{console.error(error.stack?.slice(0,930));process.exitCode=1;});
