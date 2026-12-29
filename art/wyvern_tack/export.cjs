// Rebuild the small tack atlas from two transparent 3 x 2 equipment masters.
// All anchors are in actor coordinates. No source body, wing, head or jaw enters the atlas.
'use strict';
const fs=require('node:fs'), path=require('node:path'), assert=require('node:assert/strict');
const {createHash}=require('node:crypto');
const sharp=require('sharp'), {PNG}=require('pngjs');
const {pack}=require('../field_study/pack_layers.cjs');
const {applyShade}=require('../field_study/field_shadows.cjs');
const game=path.resolve(__dirname,'../../integration/pale_sovereign');
const target=process.argv.includes('--stage')?path.resolve(__dirname,'../../dist/wyvern_probe/export'):game;
const gear=['wyvern_hide_saddle','crude_wyvern_barding','bone_wyvern_barding','nether_wyvern_barding'];
const sha=data=>createHash('sha256').update(data).digest('hex');

// Width and leading edge of the chest band follow the measured girth of the native body.
// A stance has [saddle, breastband], each specified as [left, top, width, height].
const fits={
  wyvern_young:{ids:[0,1],poses:[
    [[-28,10,44,34],[4,-13,46,32]], [[-26,7,41,28],[5,-15,44,31]],
    [[-26,22,47,31],[-2,4,62,35]]]},
  undead_wyvern_young:{ids:[0,1,2],poses:[
    [[-29,12,45,34],[3,-10,50,34]], [[-28,13,44,29],[5,-11,47,33]],
    [[-26,22,47,31],[-2,4,62,35]]]},
  // Keep adult bardings on their original host. Only cross-species sets need neutral equipment.
  undead_wyvern:{ids:[0,1],poses:[
    [[-66,37,72,57],[-9,1,68,44]], [[-60,37,66,53],[-8,1,67,44]]]},
  nether_bone_wyvern:{ids:[0,1,2],poses:[
    [[-66,37,72,57],[-9,2,69,44]], [[-60,37,66,53],[-8,2,68,44]]]},
  bone_dragon:{ids:[0,1,2,3],poses:[
    [[-52,25,62,39],[-4,-2,62,45]], [[-45,25,55,37],[-4,-2,62,45]]]}
};
const poseTags=['folded','spread','study'],sides=['back','front'];
const data={masters:{},fits,gear,previews:{},rows:[],samples:{}};
const write=(rel,bin)=>{
  const f=path.join(target,rel);
  fs.mkdirSync(path.dirname(f),{recursive:true});
  fs.writeFileSync(f,bin);
};
// Reuse the four equipment palettes, preserving the local highlights and authored damage.
const grades=[
  [[1,1,1],[.90,.94,1.02],[1.10,.96,.86],[.77,.81,.96]],
  [[1,1,1],[.91,.95,1.08],[1.09,.96,.85],[.74,.81,.93]],
  [[1,1,1],[.90,1.02,1.17],[.95,.84,.77],[.87,.87,1.06]],
  [[.49,.69,.87],[.50,.83,.78],[.75,.56,.63],[.62,.56,.84]]
];
async function parts(){
  const assets=[];
  for(const state of ['juvenile','juvenile_damaged']){
    const src=fs.readFileSync(path.join(__dirname,'masters',state+'.png'));
    const prompt=JSON.parse(fs.readFileSync(path.join(__dirname,'masters',state+'.json'),'utf8').replace(/^\uFEFF/,''));
    assert.equal(prompt.name,state);
    const master=PNG.sync.read(src);
    assert.deepEqual([master.width,master.height],[1536,1024]);
    data.masters[state]={hash:sha(src),file:prompt.result,boxes:[]};
    const pieces=[];
    for(let slot=0;slot<6;slot++){
      const x=slot%3*512,y=Math.floor(slot/3)*512;
      let l=512,t=512,r=0,b=0;
      for(let j=0;j<512;j++)for(let i=0;i<512;i++){
        if(master.data[((y+j)*1536+x+i)*4+3]<4)continue;
        l=Math.min(l,i);t=Math.min(t,j);r=Math.max(r,i+1);b=Math.max(b,j+1);
      }
      assert(l>8&&t>8&&r<504&&b<504&&r-l>320&&b-t>185,'Unexpected source cell '+slot);
      const box={left:x+l,top:y+t,width:r-l,height:b-t};data.masters[state].boxes.push(box);
      pieces.push(await sharp(src).extract(box).png().toBuffer());
    }
    assets.push(pieces);
  }
  return assets;
}
// Preview layers are rendered at the same fitted scale as their native host.
// UV bounds are read from the game atlas. This also checks the legacy face copies.
function nativeBrushes(){
  const rows={};
  for(const atlas of ['pale_mounts_wyvern','pale_mounts_bats_endgame','pale_mounts_t5_dragon']){
    const raw=fs.readFileSync(path.join(game,'brushes',atlas+'.brush'));
    let p=0;
    const take=n=>{const i=p;p+=n;return i;};
    const str=()=>{const n=raw.readUInt16LE(take(2));return raw.toString('ascii',take(n),p);};
    assert.equal(raw.readUInt32LE(take(4)),0xbaadfaad);assert.equal(raw.readUInt16LE(take(2)),17);
    const texture=PNG.sync.read(fs.readFileSync(path.join(game,str())));
    const w=raw.readUInt16LE(take(2)),h=raw.readUInt16LE(take(2));
    assert.deepEqual([w,h],[texture.width,texture.height]);take(12);
    const count=raw.readUInt32LE(take(4));take(6);
    for(let i=0;i<count;i++){
      take(8);const name=str();take(55);str();
      const [l,r,b,t,x0,x1,y0,y1]=Array.from({length:8},(_,j)=>Math.round(raw.readFloatLE(take(4))*[w,w,h,h,1,1,1,1][j]));
      take(3);
      const digest=createHash('sha256');
      for(let y=b;y<t;y++) digest.update(texture.data.subarray(4*(y*w+l),4*(y*w+r)));
      rows[name]={xy:[x0,x1,y0,y1],hash:digest.digest('hex'),scale:Math.min(1,77/Math.max(1,-x0),89/Math.max(1,x1),71/Math.max(1,-y0,y1))};
    }
    assert.equal(p,raw.length);
  }
  data.duplicateFrontLayers=[];
  for(const m of ['wyvern_tamed',...Object.keys(fits)]){
    for(const suffix of ['','_v1','_v2','_v3','_air','_inj']){
      const layer=suffix==='_air'||suffix==='_inj'?'pale_mount_inj_':'pale_tack_';
      const tag=suffix==='_inj'?'':suffix;
      const a=layer+m+tag,b='pale_mount_front_'+m+tag;
      assert.deepEqual(rows[a],rows[b],a+' is no longer a full front duplicate');
      data.duplicateFrontLayers.push([a,b]);
    }
  }
  return rows;
}
async function main(){
  const orig=nativeBrushes(),assets=await parts(),layers=[],cells=[[],[],[],[]],palette=new Map();
  const cw=172,ch=148,cols=8;
  for(const [mount,f] of Object.entries(fits))for(const k of f.ids){
    const armor=gear[k],row=data.rows.length;
    data.rows.push([mount,armor]);
    for(let stage=0;stage<f.poses.length;stage++)for(let side=0;side<2;side++){
      const [x,y,w,h]=f.poses[stage][side];
      for(let broken=0;broken<2;broken++)for(let v=0;v<4;v++){
        const name='wt_'+mount+'_'+armor+'_'+sides[side]+'_v'+v+(broken?'_damaged':'')+'_'+poseTags[stage];
        const key=[w,h,k,side,v,broken,stage===2].join('/');
        if(!palette.has(key)){
          const src=assets[broken][3*side+(k===3?1:k)];
          const buf=await sharp(src).resize(w*2,h*2,{fit:'fill',kernel:'lanczos3'}).png().toBuffer();
          const layer=PNG.sync.read(buf),d=layer.data;
          const gain=grades[k][v];
          for(let i=0;i<d.length;i+=4){
            if(d[i+3]<4){d[i+3]=0;continue;}
            const spec=Math.min(1,Math.max(0,((d[i]+d[i+1]+d[i+2])/3-115)/105));
            for(let j=0;j<3;j++)d[i+j]=Math.min(255,Math.round(d[i+j]*(spec+(1-spec)*gain[j])));
          }
          if(stage===2)applyShade(layer,'wyvern_tack');
          palette.set(key,PNG.sync.write(layer));
        }
        const img=palette.get(key);
        layers.push({name,x:x*2,y:y*2,buffer:img});
        if(!v)data.samples[name]={x,y,w,h,sha:sha(img)};
        if(stage===2)continue;
        const scale=orig['pale_mount_'+sides[side]+'_'+mount+(stage?'_air':'')].scale;
        const width=Math.round(w*scale),height=Math.round(h*scale);
        const left=80+Math.round(x*scale),top=74-Math.round(y*scale);
        assert(left>0&&top>0&&left+width<cw&&top+height<ch);
        const col=stage*4+broken*2+side;
        cells[v].push({input:await sharp(img).resize(width,height,{fit:'fill'}).png().toBuffer(),left:cw*col+left,top:ch*row+top});
      }
    }
  }
  for(const [v,work] of cells.entries()){
    const file='gfx/ui/mounts/preview/wyvern_tack_v'+v+'.png';
    const sheet=await sharp({create:{width:cols*cw,height:data.rows.length*ch,channels:4,background:{r:0,g:0,b:0,alpha:0}}})
      .composite(work).png().toBuffer();
    assert.equal(work.length,cols*data.rows.length);
    write(file,sheet);data.previews[file]=sha(sheet);
  }
  const proof=pack(layers,target,'pale_wyvern_tack');
  for(const s of layers){
    const peer=s.name.replace('_damaged_','_');
    assert.deepEqual(proof.entries[s.name].xy,proof.entries[peer].xy,'Anchor shift for '+s.name);
  }
  data.atlas={w:proof.atlas_wh[0],h:proof.atlas_wh[1],sprites:proof.sprite_count,
    sheet:sha(fs.readFileSync(path.join(target,proof.sheet))),brush:sha(fs.readFileSync(path.join(target,'brushes',proof.brush)))};
  console.log('Checked',data.duplicateFrontLayers.length,'duplicate layers and',data.rows.length*32,'camp cells',data.atlas);
  write('ui/mods/pale_wyvern_tack.js',getUI(data.rows));
  const report=path.join(__dirname,'registration.json');
  fs.writeFileSync(process.argv.includes('--stage')?path.join(target,'registration.json'):report,JSON.stringify(data,null,2)+'\n');
}
function getUI(rows){
 return '// Generated by art/wyvern_tack/export.cjs. The flight sheet keeps its native family.\n'+
 'var PaleWyvernTack = (function () {\n    "use strict";\n    var rows = '+JSON.stringify(rows)+';\n'+
 '    return function (mount, armor, variant, air, damaged) {\n'+
 '        for (var i = 0; i < rows.length; ++i) {\n'+
 '            if (rows[i][0] !== mount || rows[i][1] !== armor) continue;\n'+
 '            var v = (variant >= 0 && variant <= 3) ? variant : 0;\n'+
 '            return { file: "wyvern_tack_v" + v + ".png", row: i, rows: rows.length, col: (air ? 4 : 0) + (damaged ? 2 : 0) };\n'+
 '        }\n        return null;\n    };\n}());\n';
}
main().catch(e=>{console.error(e);process.exitCode=1;});
