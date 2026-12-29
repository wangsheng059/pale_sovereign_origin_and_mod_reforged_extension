// Archive and check four complete six-neighbour formations.
'use strict';
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict'),sharp=require('sharp');
const {lookup,mod,output,parse,read,hash,createBoard}=require('./all_gallery.cjs');
async function main(){
  const g=process.env.J_RING||'g174adense2';
  assert(/^g174a[a-zA-Z0-9]+$/.test(g));
  const meta=parse(output("checks.json"));
  const manifest=path.join(mod,'dist/faction_runs/generated',g+'.frames.json');
  const rec=parse(manifest),report=path.join(mod,'dist/faction_runs',rec.report),j=parse(report),v=j.verdict;
  assert.equal(v.rc,0);assert(!v.capture_errors.length&&!v.failures.length);
  assert.deepEqual(meta.packages,j.packages);assert.equal(rec.test,j.test);
  fs.mkdirSync(output('cluster'),{recursive:true});
  for(const p of [manifest,report])fs.copyFileSync(p,output('cluster',path.basename(p)));
  const sets=[],seen=new Set();
  const b=createBoard(1400,1292,'相邻六格实测   /   4 组，28 个单位','每组含正中、正前后、左右斜向六个相邻单位。图片由客户端原帧等比例放大，保留遮挡与状态图标。');
  for(let i=0;i<4;i++){
    let prior,keys,focus;
    const index=String(i+1).padStart(2,'0');
    for(const mode of ['normal','adjacent']){
      const page=mode+'_'+index,name=g+'_'+page+'.png',bytes=read(path.join(mod,'dist/faction_refs',name));
      assert.equal(hash(bytes),rec.frames[name]);assert(!seen.has(hash(bytes)));seen.add(hash(bytes));
      const poses=v.pairs.filter(row=>row.scenario==='field_pose'&&row.page===page);
      assert.equal(poses.length,7);assert.equal(new Set(poses.map(p=>p.tile)).size,7);
      const actors=poses.map(p=>[p.actor,p.key,p.mount]);
      fs.writeFileSync(output('cluster',name),bytes);
      if(mode==='normal'){prior=actors;continue;}
      assert.deepEqual(actors,prior);
      keys=poses.map(p=>lookup.get(p.key).id);focus=lookup.get(poses[0].key);
      const targets=poses.slice(1).map(row=>[row.worldX-poses[0].worldX,row.worldY-poses[0].worldY]);
      assert.deepEqual(targets.map(o=>o.join(',')).sort(),['0,-80','0,80','120,40','120,-40','-120,40','-120,-40'].sort());
      const box={left:Math.round(+poses[0].screenX)-209,top:Math.round(+poses[0].screenY)-250,width:420,height:350};
      const native=await sharp(bytes).extract(box).png().toBuffer();fs.writeFileSync(output('cluster',index+'.png'),native);
      const enlarged=await sharp(native).resize(658,548,{kernel:'nearest'}).png().toBuffer();
      const x=24+i%2*690,y=94+Math.floor(i/2)*593;
      b.put(index+'     '+focus.id+'  '+focus.name.split(' · ')[0]+'     /     '+keys.slice(1).join('    '),x+6,y+21,17,'#e9c187',true,652);
      b.place(enlarged,x,y+31);
      sets.push({index,keys,actors,targets,box,name});
    }
  }
  await b.save('07-cluster.png');
  fs.writeFileSync(output('cluster/measurements.json'),JSON.stringify({sets,report:rec.report,checks:v.checks},null,2)+'\n');
  console.log('Ring:',sets.length,'centres with six distinct neighbours,',seen.size,'unique frames,',v.checks,'checks.');
}
main().catch(e=>{console.error(e);process.exitCode=1});