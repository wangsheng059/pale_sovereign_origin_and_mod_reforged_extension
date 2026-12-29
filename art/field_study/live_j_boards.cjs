// Render inspection boards from unscaled, unmodified Windows client captures.
const path=require('node:path'),fs=require("node:fs"),assert=require("node:assert/strict");
const {createHash}=require('node:crypto');
const sharp=require('sharp'), {createCanvas}=require('@napi-rs/canvas');
const root=path.resolve(__dirname,'../../../claude_project/验收归档/V6.0/J版分层与我方骑乘实机验收');
const file=n=>path.join(root,n+'.png'), src=(g,n)=>file(g+'_'+n);
const groups=['g172','g172f','g172n','g173'], ids=['02','04','05','08','07'];
const units=['骑士战马与板甲','皇家狮鹫骑士','兽人双足飞龙骑手','家族大元帅','暗洞巨蛛'];
const troops=['侍从 · 骑士战马','导师 · 骑士战马','冒险贵族 · 皇家狮鹫','雇佣骑士 · 双足飞龙','死亡骑士 · 骸骨战马','无头骑士 · 腐尸战马','堕落骑士（锁魂者） · 骸骨战马','尸妖王（勇士） · 骸骨战马'];
const cropFile=(g,id,z)=>file('crops/'+g+'_'+id+'_'+z+'x');
const rect=(left,top,width,height)=>({left,top,width,height});
const capture=(g,i,z)=>{
  const team=g==='g173', row=team?Math.floor(i/4):Math.floor(i/3);
  if(z===1){
    const x=team?[378,727,1077,1425][i%4]:[494,960,1426,727,1193][i];
    const y=team?222+(i%2)*39+311*row:256+310*row;
    return ['detail',rect(x-150,y,300,259)];
  }
  const p=Math.floor(i/2);
  const page=team?['01_02','03_04','05_06','07_08'][p]:['02_04','05_08','07'][p];
  // The spider is staged clear of the cursor at screen centre.
  const x=(!team&&i===4)?666:i%2?1395:516;
  return ['double_'+page,rect(x-212,246,424,400)];
};
const gold="#edc286",paper="#eeeede",muted="#b8ccbf";
const roster=g=>g==='g173'?troops.map((_,i)=>'0'+(i+1)):ids;
async function cropAll(g){
  const refs={};
  for(const [i,id] of roster(g).entries())for(const z of [1,2]){
    const [page,r]=capture(g,i,z),input=src(g,page),out=cropFile(g,id,z);
    const crop=await sharp(input).extract(r).png().toBuffer();
    const pixels=await sharp(input).extract(r).removeAlpha().raw().toBuffer();
    assert(pixels.equals(await sharp(crop).removeAlpha().raw().toBuffer()));
    fs.writeFileSync(out,crop);
    refs[path.basename(out)]={source:path.basename(input),...r};
  }
  return refs;
}
function board(w,h,title,note) {
 const c=createCanvas(w,h),g=c.getContext('2d'),images=[];
 const put=(t,x,y,s,color=paper,bold=500)=>{g.font=bold+' '+s+'px "Microsoft YaHei","Segoe UI",sans-serif';g.fillStyle=color;g.fillText(t,x,y)};
 const fill=(x,y,w,h,color)=>{g.fillStyle=color;g.fillRect(x,y,w,h)};
 fill(0,0,w,h,"#111b18");fill(16,20,4,47,gold);
 put(title,32,40,25,paper,700);put(note,32,66,15,muted);
 const place=(input,left,top)=>images.push({input,left,top});
 const save=async n=>sharp(c.toBuffer('image/png')).composite(images).png().toFile(file(n));
 return {put,fill,place,save};
}
async function fieldBoard(){
 const b=board(16+4*310+6,101+5*299,'J 版实机   /   同尺寸对照','同为 94% 的游戏画面，整枚棋子下移以避开血条。实际占格请看相邻站位图。');
 ['平原 · 上一版','平原 · 调整后','森林 · 调整后','夜战 · 调整后'].forEach((n,k)=>b.put(n,19+k*310,96,16,gold,700));
 for(const [i,id] of ids.entries()){
  const y=106+299*i;
  b.fill(16,y,1230,29,"#24332b");b.put(id+'     '+units[i],26,y+21,16);
  b.place(await sharp(src('g172','control')).extract(capture('g172',i,1)[1]).png().toBuffer(),16,y+29);
  groups.slice(0,3).forEach((g,k)=>b.place(cropFile(g,id,1),16+310*(k+1),y+29));
 }
 await b.save('01-field');
}
async function doubles(){
 const b=board(1324,105+5*440,'J 版实机   /   两倍检查','同一套游戏图层按 188% 渲染。各场景保留原始环境光，截图未提亮。');
 ['平原','森林','夜战'].forEach((n,k)=>b.put(n,19+k*434,96,16,gold,700));
 for(const [i,id] of ids.entries()){
  const y=106+440*i;b.fill(16,y,1292,29,"#24332b");b.put(id+'     '+units[i],26,y+21,16);
  groups.slice(0,3).forEach((g,k)=>b.place(cropFile(g,id,2),16+434*k,y+29));
 }
 await b.save('02-detail');
}
async function seats(){
 const b=board(1500,88+4*451,'我方骑乘   /   八组实机','左侧 94% 细节取景避开血条，右侧为两倍图。前四名用 J 版坐骑，后四名用原有亡灵马。');
 for(const [i,id] of roster("g173").entries()){
  const left=16+(i%2)*740,y=87+451*Math.floor(i/2);
  b.fill(left,y,732,35,"#23352c");b.put(id+'     '+troops[i],left+10,y+24,17,gold,700);
  b.place(cropFile("g173",id,1),left,y+104);b.place(cropFile("g173",id,2),left+308,y+35);
 }
 await b.save('03-riders');
}
async function comparison(){
 const b=board(962,108+8*287,'我方骑乘   /   同一名角色在三种装配下的实际站位','前两列用原有坐骑，第三列仅上四名换用 J 版坐骑。两条路线的单位在测试战场同屏展示。');
 ['原装配基准 · 100%','原装配 · 94%','本轮装配 · 94%'].forEach((n,k)=>b.put(n,19+k*314,96,16,gold,700));
 for(const [i,id] of roster("g173").entries()){
  const y=106+287*i;b.fill(16,y,928,29,"#24332b");b.put(id+'     '+troops[i],26,y+21,16);
  const x=[378,727,1077,1425][i%4],top=168+(i%2)*39+311*Math.floor(i/4);
  for(const [k,p] of ["original","native94","normal"].entries()){
    b.place(await sharp(src('g173',p)).extract(rect(x-150,top,300,248)).png().toBuffer(),16+k*314,y+29);
  }
 }
 await b.save('04-roster');
}
async function tailBoard(){
 const previous=path.join(root,"before","gryphon");
 const {frames}=JSON.parse(fs.readFileSync(path.join(previous,"checks.json"),"utf8"));
 const b=board(890,1251,'皇家狮鹫   /   尾部轮廓','左列为收翼后的卷尾，右列为自然下垂的狮尾。两次实拍的地面、我方骑手外貌和装备可能不同。');
 ['调整前 · 卷尾','调整后 · 尾穗外伸'].forEach((n,k)=>b.put(n,19+k*434,96,16,gold,700));
 for(const [g,i,z,y,title] of [
   ['g172',1,1,107,'皇家狮鹫骑士    /    94%'],
   ['g172',1,2,398,'皇家狮鹫骑士    /    两倍'],
   ['g173',2,2,817,'我方冒险贵族    /    两倍']]){
    const [page,r]=capture(g,i,z),name=g+'_'+page+'.png';
    b.fill(16,y,858,29,'#24332b');b.put(title,26,y+21,16);
    for(const [k,dir] of [previous,root].entries()){
      const source=fs.readFileSync(path.join(dir,name));
      if(!k)assert.equal(createHash('sha256').update(source).digest('hex'),frames[name]);
      // Keep both client renderings at a 1:1 pixel ratio.
      const box=z===2?{...r,top:r.top+10,height:378}:r;
      b.place(await sharp(source).extract(box).png().toBuffer(),16+k*434+(424-r.width)/2,y+29);
    }
 }
 await b.save('06-gryphon');
}
async function main(){
 const {frames}=JSON.parse(fs.readFileSync(path.join(root,"checks.json"),"utf8"));
 assert.equal(Object.keys(frames).length,31);
 for(const [name,hash] of Object.entries(frames)){
   const data=fs.readFileSync(path.join(root,name));
   assert.equal(createHash('sha256').update(data).digest('hex'),hash,name);
   const image=await sharp(data).metadata();
   assert.deepEqual([image.width,image.height],[1920,1080]);
 }
 fs.mkdirSync(path.join(root,"crops"),{recursive:true});
 const refs={};
 for(const g of groups)Object.assign(refs,await cropAll(g));
 fs.writeFileSync(path.join(root,'crops.json'),JSON.stringify(refs,null,2)+'\n');
 const adj=rect(600,288,720,354), input=src("g172","adjacent");
 const adjacent=await sharp(input).extract(adj).png().toBuffer();
 assert((await sharp(input).extract(adj).raw().toBuffer()).equals(await sharp(adjacent).raw().toBuffer()));
 fs.writeFileSync(file("05-adjacent"),adjacent);
 await fieldBoard();await doubles();await seats();await comparison();await tailBoard();
 require("./live_j_gallery.cjs")(root);
 console.log("Verified",Object.keys(refs).length,"native crops");
}
main().catch(e=>{console.error(e);process.exitCode=1});
