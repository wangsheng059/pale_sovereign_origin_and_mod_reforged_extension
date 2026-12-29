// Compare two verified combat books by actor key. Coordinates refer to original RGB capture pixels.
'use strict';
const assert=require("node:assert/strict");
const fs=require("node:fs"), path=require("node:path"),sharp=require("sharp");
const {hash,parse,read,createBoard,output}=require("./all_gallery.cjs");
const old=path.join(path.dirname(output()),'新单位J版全量实机');
function book(root) {
  const meta=parse(path.join(root,'checks.json'));
  const units=new Map();
  for(const job of meta.jobs) for(const u of job.units){
    const get=(key,digest)=>{
      const pixels=read(path.join(root,u[key]));
      assert.equal(hash(pixels),u[digest],u.id);
      return pixels;
    };
    units.set(u.id,{...u,day:get("crop","sha256"),dark:get("nightCrop","nightSha256")});
  }
  return {units,meta};
}
async function bar(buf){
  const {data,info}=await sharp(buf).removeAlpha().raw().toBuffer({resolveWithObject:true});
  assert.deepEqual([info.width,info.height],[230,264]);
  const ys=[];
  for(let y=30;y<=105;y++){
    let count=0,left=0,right=0;
    for(let x=75;x<=152;x++){
      const k=(y*230+x)*3,r=data[k],g=data[k+1],b=data[k+2];
      if(r>=35&&g<30&&b<38&&r>3*g&&r>2*b){
        count++;
        if(x<96)left++;
        if(x>133)right++;
      }
    }
    // A transient skill badge may cover the middle of a bar. Require the two
    // separate red runs at the same height when the full centre is unavailable.
    if(count>60||(left>=18&&right>=18))ys.push(y);
  }
  const stripe=ys.filter(y=>ys.includes(y-1)||ys.includes(y+1));
  return stripe.length>=3?stripe:null;
}
const change=[['003','皇家狮鹫骑士'],['007','兽人飞龙骑手'],['020','野生双足飞龙'],['035','家族大元帅'],['042','圣廷大团长'],['061','圣教执誓者']];
async function main(){
  const before=book(old),after=book(output());
  assert.equal(after.units.size,127);assert.equal(before.units.size,70);
  const audit={before:before.meta.reports,after:after.meta.reports,unitCount:after.units.size,bar:[],deltas:{},overweightSpawns:[]};
  assert.deepEqual(after.meta.packages,parse(output('provenance.json')).gamePackages);
  for(const r of Object.values(audit.after)){
    const v=parse(output('reports',r.file)).verdict;
    audit.overweightSpawns.push(...v.pairs.filter(x=>x.scenario==='field_overweight'));
  }
  for(const [id,u]of after.units){
    const prior=before.units.get(id);
    if(prior)assert.equal(prior.key,u.key);
    const [prev,now]=await Promise.all([prior?bar(prior.day):null,bar(u.day)]);
    const dy=prev&&now?now[0]-prev[0]:null;
    if(dy!=null)audit.deltas[dy]=(audit.deltas[dy]||0)+1;
    audit.bar.push({id,key:u.key,source:u.sha256,prior:prior?.sha256,prev,now,dy});
  }
  const board=createBoard(1216,1364,'头顶信息与面部   /   同一格心实机对照','每组左侧为上轮画面，右侧为本轮。实机像素放大两倍，武器和地表可能随出场变化。');
  for(const [i,[id,label]] of change.entries()){
    const x=18+596*(i%2),y=89+422*Math.floor(i/2);
    board.fill(x,y,582,33,'#2b3d34');
    board.put(id+'   '+label,x+10,y+23,17,'#f3e7ce',true);
    for(const [k,b] of [before,after].entries()){
      const box={left:43,top:42,width:144,height:170};
      const pix=await sharp(b.units.get(id).day).extract(box).resize(288,340,{kernel:'nearest'}).png().toBuffer();
      board.place(pix,x+294*k,y+34);
      board.put(k?'本轮   +32 px':'上轮   +43 px',x+9+294*k,y+400,15,k?'#edc08b':'#aec1b8',true);
    }
  }
  await board.save('05-height.png');
  const screen=[...after.units.values()].filter(u=>+u.id>70);
  const grid=createBoard(1216,89+245*Math.ceil(screen.length/5),'071–127    /    重新拍摄的 57 项','当前候选的日光实拍。图册可切换同场夜间光照和两倍放大，查看相邻站位。');
  for(const [i,u] of screen.entries()){
    const x=16+238*(i%5),y=90+245*Math.floor(i/5);
    grid.fill(x,y,230,31,'#22352e');
    grid.put(u.id+'   '+u.name,x+8,y+22,15,'#e9c187',true,215);
    grid.place(await sharp(u.day).extract({left:0,top:25,width:230,height:205}).png().toBuffer(),x,y+31);
  }
  await grid.save('06-071-127.png');
  fs.writeFileSync(output('overhead.json'),JSON.stringify(audit,null,2)+'\n','utf8');
  console.log('Same-key overhead measurements',audit.deltas,'detectable',audit.bar.filter(e=>e.now).length,'rerolls',audit.overweightSpawns);
}
main().catch(e=>{console.error(e);process.exitCode=1});
