// Finalize this mixed-evidence review without treating earlier pictures as verified current captures.
// Run after all_gallery.cjs --groups g174a --partial --out <archive>. Pass --archived to rebuild.
'use strict';
const fs=require('node:fs'),path=require('node:path'),sharp=require('sharp');
const assert=require('node:assert/strict');
const {lookup,sizes,createBoard,output,mod,parse,hash,read}=require('./all_gallery.cjs');
const temp=name=>path.join(mod,'dist/field_study',name);
const previous='013235',current='013740';
const report=t=>'20261229_'+t+'_g174b.json';
const roster=Array.from(lookup.values()).slice(70);
const boardId=i=>String(i).padStart(2,'0');
const archiveMode=process.argv.includes('--archived');
const source=(from,to)=>{
  const out=output(to);
  if(!archiveMode)fs.copyFileSync(from,out);
  return read(out);
};
function poseRows(rec,page){
  return rec.verdict.pairs.filter(p=>p.scenario==='field_pose'&&p.page===page).sort((a,b)=>+a.slot-Number(b.slot));
}
function layers(rec,key,page){
  const rows=rec.verdict.pairs.filter(p=>p.scenario==='field_layers'&&p.key===key&&p.page===page);
  assert(rows.length);
  return Object.fromEntries(rows.flatMap(r=>r.parts.split(',')).filter(Boolean).map(v=>[v.split(':')[0],v.slice(v.indexOf(':')+1)]));
}
async function tails(){
  const b=createBoard(842,1392,'尾尖显示不全   /   三个实拍示例','左侧为分层工作图，右侧为游戏日光截图放大两倍。工作图和截图的比例、亮度不同。');
  b.put('导出前的完整尾形',27,105,17,'#eac58a',true);
  b.put('实拍 · 注意左下尾尖',411,105,17,'#eac58a',true);
  for(const [i,[id,file]] of [['003','jlayers/04/assembled.png'],['007','jlayers/05/assembled.png'],['020','ja/wild_wyvern.png']].entries()){
    const y=117+i*422,u=Array.from(lookup.values())[Number(id)-1];
    const data=source(temp(file),'reference/work-'+id+'.png');
    const pic=await sharp(data).resize({width:318,height:295,fit:'inside'}).png().toBuffer({resolveWithObject:true});
    b.fill(18,y,806,33,'#23322d');
    b.put(id+'     '+u.name,30,y+23,16,'#f2ebdb',true);
    b.place(pic.data,18+(367-pic.info.width)/2,y+36+(372-pic.info.height)/2);
    const detail=await sharp(output('units/'+id+'.png')).extract({left:0,top:44,width:208,height:186})
      .resize(416,372,{kernel:'nearest'}).png().toBuffer();
    b.place(detail,408,y+36);
  }
  await b.save('05-tips.png');
}
async function main(){
  for(const dir of ['reference','reports'])fs.mkdirSync(output(dir),{recursive:true});
  const a=parse(output('checks.json')),proof=parse(output('provenance.json'));
  assert.equal(a.units,70);assert.deepEqual(a.packages,proof.gamePackages);
  const history={},reports={},tiles=[],changes=[],unique=new Set();
  for(const t of [previous,current,'014054','014302','014708']){
    const file=report(t),name='reports/'+file;
    const data=source(path.join(mod,'dist/faction_runs',file),name);
    const r=parse(output(name));history[t]=r;
    if(t!==previous)assert.deepEqual(proof.gamePackages,r.packages);
    const v=r.verdict;
    reports[t]={name,sha256:hash(data),checks:v.checks,errors:v.failures,captureErrors:v.capture_errors.length,
      pictures:({[previous]:'Earlier resized review panels only',[current]:'Partial day/night detail 071-080 only. Repeated frames rejected.',
      '014054':'Stalled before capture','014302':'Blank frames rejected','014708':'Blank frames rejected at capture'})[t]};
  }
  assert.equal(history[current].verdict.rc,0);assert.equal(reports['014708'].captureErrors,18);
  const old=history[previous],cur=history[current];
  const panels=[];
  for(let index=1;index<=6;index++){
    const group=roster.slice(10*(index-1),10*index),suffix=boardId(index),start=group[0].id,end=group.at(-1).id;
    const figures=[];
    for(const [phase,label] of [['normal','Day'],['night','Night lighting'],['adjacent','Adjacent tiles']]){
      const page=phase+'_'+suffix,filename='reference/'+page+'.png';
      for(const rec of [old,cur,history['014708']]){
        const positions=poseRows(rec,page);
        assert.deepEqual(positions.map(r=>r.key),group.map(r=>r.key));
      }
      for(const u of group){
        const before=layers(old,u.key,page),after=layers(cur,u.key,page);
        const diff=Array.from(new Set([...Object.keys(before),...Object.keys(after)])).filter(k=>before[k]!==after[k]);
        if(diff.length)changes.push({id:u.id,page,key:u.key,changed:diff.map(k=>({layer:k,before:before[k]||null,after:after[k]||null}))});
      }
      const data=source(temp('vlook_g174b_'+page+'.png'),filename);
      const {width,height}=await sharp(data).metadata(),sha256=hash(data);
      assert.deepEqual([width,height],phase==='adjacent'?[1160,278]:[1000,482]);
      assert(!unique.has(sha256));unique.add(sha256);
      tiles.push({page,filename,width,height,sha256,source:previous,from:start,to:end});
      figures.push('<figure><figcaption>'+label+' · '+width+' × '+height+' · Earlier capture</figcaption><a href="'+filename+'"><img src="'+filename+'" width="'+width+'" height="'+height+'" alt="'+label+' '+start+'–'+end+'"></a></figure>');
    }
    const names=group.map(u=>'<li id="u'+u.id+'"><b>'+u.id+'</b> '+u.name+(u.mount?' · '+sizes[u.mount].name:'')+'</li>').join('');
    panels.push('<section id="p'+index+'"><h2>'+start+' – '+end+'</h2><ul lang="zh-Hans">'+names+'</ul>'+figures.join('')+'<a href="#top">↑ Back to top</a></section>');
  }
  const f='reference/final-071-080.png';
  if(!archiveMode){
    const plate=read(temp('vplateb1.png'));
    const {width,height}=await sharp(plate).metadata();
    assert.deepEqual([width,height],[985,889]);
    await sharp(plate).extract({left:0,top:0,width,height:653}).png().toFile(output(f));
  }
  await tails();
  const summary={candidate:proof.candidate,installed:proof.installed,fullFrameCount:Object.keys(a.frames).length,
    currentCompleteVisuals:a.units,currentScriptOnlyGroup:roster.length,
    checks:a.totalChecks+reports[current].checks,unresolvedTipExamples:['003','007','020'],
    additionalPartialEvidence:{file:f,sha256:hash(read(output(f))),source:current,dayAndNightOnly:'071-080'},
    reports,tiles,changes};
  fs.writeFileSync(output('review.json'),JSON.stringify(summary,null,2)+'\n','utf8');
  const page=`<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Study J · Earlier captures · 071–127</title>
<style>
:root{color-scheme:dark;background:#101916;color:#f0eadb;font:16px/1.55 "Segoe UI","Microsoft YaHei",sans-serif}
body{max-width:1160px;margin:32px auto;padding:0 18px} a,b,small{color:#e9c187;text-underline-offset:.2em}
h1,h2{font:normal clamp(26px,4vw,40px)/1.16 Georgia,serif;margin:.5em 0}
h2{font-size:30px}nav{display:flex;flex-wrap:wrap;gap:8px 22px}
section{border-top:1px solid #425a4d;margin:30px 0;padding:12px 0}
article{border-left:3px solid #e9c187;padding:0 1em;color:#d5e1d7;max-width:80ch}
figure{margin:22px auto 32px;text-align:center}img{display:block;max-width:100%;height:auto;margin:0 auto}figcaption{margin-bottom:.6em;color:#afc4b4}
ul{list-style:none;display:grid;grid-template-columns:repeat(auto-fit,minmax(min(335px,100%),1fr));padding:0;gap:6px 12px}
li{background:#1a2922;padding:6px 12px}b{margin-right:.4em}
</style></head><body id="top">
<small>BATTLE BROTHERS &nbsp; / &nbsp; V5.0 + V6.0 &nbsp; / &nbsp; STUDY J</small>
<h1>Earlier field captures · 071–127</h1>
<nav><a href="index.html">← Current fields · 001–070</a><a href="05-tips.png">Tail visibility</a><a href="review.json">Run records &amp; layer changes</a></nav>
<article><p>Six groups of earlier, resized client captures are preserved below. The final build passed placement checks for all 57 entries. Repeated and blank frames prevented a full visual recheck. Shield movement and weapon grips changed after these views, and equipment rolls vary between runs.</p>
<p>Each field reads left to right, top row first. The night view uses the same battle with the engine’s night lighting. Select an image to see the saved panel at its original size.</p></article>
<nav>${panels.map((_,i)=>'<a href="#p'+(i+1)+'">'+roster[i*10].id+'–'+roster[Math.min(56,i*10+9)].id+'</a>').join('')}<a href="#supplement">Current detail · 071–080</a></nav>
<section id="supplement"><h2>Current detail · 071–080</h2>
<p>Only day and night details survived from the first group. Rows 1 and 2 show 071–075. Rows 3 and 4 show 076–080. The adjacent view was a duplicate and has been excluded.</p>
<a href="${f}"><img width="985" height="653" alt="Partial current details, day and night" src="${f}"></a></section>
${panels.join('')}</body></html>`;
  fs.writeFileSync(output('reference.html'),page,'utf8');
  let index=read(output('index.html')).toString('utf8');
  if(!index.includes('href="reference.html"')){
    index=index.replace('Field atlas · Study J','Field atlas · 001–070').replace('All units ↗','Daylight ↗')
      .replace('<nav aria-label="Downloads">','<nav aria-label="Downloads"><a href="reference.html">071–127 · Earlier captures ↗</a><a href="04-tails.png">Before &amp; after ↗</a><a href="05-tips.png">Tail visibility ↗</a>')
      .replace('</header>','<p>Current build · 21 original frames. Examples of incomplete tail tips include 003, 007 and 020. The remaining 57 entries have separate records and earlier reference pictures.</p></header>');
    fs.writeFileSync(output('index.html'),index,'utf8');
  }
  console.log('Client panels:',tiles.length,' / distinct entries:',roster.length,' / total checks:',summary.checks);
  for(const phase of ['normal','night','adjacent'])console.log(phase,changes.filter(r=>r.page.startsWith(phase)).map(r=>r.id).join(' '));
}
main().catch(e=>{console.error(e);process.exitCode=1});
