// Build the offline viewer from the capture names, without transforming any image.
const fs = require("node:fs");
const path = require("node:path");

function writeGallery(dest) {
  const grids = [
    ["06-gryphon.png", "Gryphon tail ↗"],
    ["01-field.png", "Field comparison ↗"],
    ["02-detail.png", "2× scenes ↗"],
    ["03-riders.png", "Riders ↗"],
    ["04-roster.png", "100% vs 94% ↗"],
    ["05-adjacent.png", "Adjacent lineup ↗"],
    ["g172_grid.png", "J · Highlighted adjacent hexes ↗"],
    ["g173_grid.png", "Company · Highlighted adjacent hexes ↗"],
  ].filter(([name]) => fs.existsSync(path.join(dest, name)))
    .map(([name, label]) => `<a href="${name}" target="_blank" rel="noopener">${label}</a>`)
    .join("");
  const adjacent = fs.existsSync(path.join(dest, "g172_adjacent.png"));

  const html = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>J · Combat gallery · Battle Brothers</title>
<style>
:root{color-scheme:dark;--bg:#121c18;--panel:#1d2e26;--line:#3b5144;--paper:#f1ead9;--gold:#f0ce91;--quiet:#b3c7bb}
*{box-sizing:border-box}
body{margin:auto;max-width:2020px;padding:22px clamp(14px,3vw,42px);color:var(--paper);background:var(--bg);font:15px/1.5 "Segoe UI",sans-serif}
header,.bar,nav,.tools,.links{display:flex;flex-wrap:wrap;gap:7px;align-items:center}
header,.bar{justify-content:space-between}
header{border-bottom:1px solid var(--line);padding-bottom:14px}
small{color:var(--gold);font-weight:600;letter-spacing:2px}
h1,h2{font:normal 34px/1.2 Georgia,serif;margin:2px 0}
h2{font-size:23px}
a{color:var(--gold);text-underline-offset:4px}
a:hover{color:#fff3d3}
.links{gap:15px}
nav{margin-top:11px}
button{border:1px solid var(--line);padding:7px 12px;min-height:38px;border-radius:4px;background:var(--panel);color:inherit;font:inherit;cursor:pointer}
button:hover{border-color:var(--gold)}
button[aria-pressed=true]{color:#19211d;background:var(--gold);border-color:var(--gold)}
#views button[aria-pressed=true],#units button[aria-pressed=true]{color:#ffdfa3;background:#34493d;border-color:#b49b6e}
button:focus-visible,a:focus-visible{outline:2px solid var(--gold);outline-offset:2px}
.bar{margin:18px 0 9px}
.tools{gap:12px;font-size:14px}
#resolution,p,footer{color:var(--quiet)}
#stage{background:#0c1410;overflow:auto;max-height:73vh;scrollbar-color:#93805c #263b30}
#stage img{display:block;margin:auto}
#stage.fit img{max-width:100%;height:auto;max-height:72vh}
#stage.pair{display:flex;align-items:stretch;gap:8px}
figure{margin:0;flex:1 0 auto;background:var(--panel);display:flex;flex-direction:column}
.fit figure{flex:1 1 auto;min-width:0}
figcaption{text-align:center;padding:9px 5px;color:var(--gold)}
figure a{display:flex;align-items:center;flex:1}
#stage.pair.fit img{max-height:62vh}
p{margin:9px 0 14px}
footer{border-top:1px solid var(--line);padding-top:12px;font-size:14px}
footer p{margin:4px 0}
kbd{background:#263a31;color:var(--paper);padding:1px 5px;border-radius:3px;font:inherit}
[hidden]{display:none!important}
@media(max-width:760px){
 body{padding:13px;font-size:14px}h1{font-size:28px}h2{font-size:20px}
 header{padding-bottom:9px}.tools,.links{gap:8px}
 nav{gap:5px}button{padding:7px 9px;font-size:13px}
 .bar{margin:12px 0 8px}#stage.pair{flex-direction:column;max-height:none}
 figure{overflow:auto}.pair figure a{min-width:fit-content}
 .pair.fit figure a{min-width:0}
}
</style>
</head>
<body>
<header><div><small>BATTLE BROTHERS &nbsp; / &nbsp; STUDY J</small><h1>Combat gallery</h1></div>
<div class="links">${grids}</div></header>
<main>
<nav id="groups" aria-label="Scenario"></nav>
<nav id="views" aria-label="Capture"></nav>
<nav id="units" aria-label="Unit" hidden></nav>
<div class="bar"><h2 id="heading" aria-live="polite"></h2>
<div class="tools"><span id="resolution"></span><button id="scale">Native pixels</button>
<a id="open" target="_blank" rel="noopener">Open PNG ↗</a></div></div>
<div id="stage" tabindex="0" aria-label="In-game screenshots"></div>
<p id="caption"></p>
</main>
<footer>
<p>Screenshots from controlled campaign battles. The 2× views use the same sprites rendered at twice the field scale by the game client. Detail views reposition the whole piece to clear the health bars. The company includes two mutually exclusive oaths for this test. Only its first four riders use the new mounts.</p>
<p><kbd>←</kbd> <kbd>→</kbd> Browse captures or units &nbsp; · &nbsp; <kbd>A</kbd> Baseline &nbsp; <kbd>B</kbd> Revision &nbsp; · &nbsp; <kbd>N</kbd> Native pixels / Fit</p>
</footer>
<script>
const el = id => document.getElementById(id);
const stage = el("stage");
const groups = {g172:"Open ground",g172f:"Forest",g172n:"Night",g173:"Company riders"};
const study = {
  "02":["Plate knight","Armoured warhorse"],
  "04":["Gryphon knight","Royal gryphon"],
  "05":["Orc rider","Wyvern"],
  "08":["House marshal",""],
  "07":["Cave spider",""]
};
const riders = {
  "01":["Squire","Knight's warhorse"],
  "02":["Necromancer mentor","Knight's warhorse"],
  "03":["Adventurous noble","Royal gryphon"],
  "04":["Hedge knight","Wyvern"],
  "05":["Death knight","Skeletal warhorse"],
  "06":["Headless rider","Rotten warhorse"],
  "07":["Soulbound fallen knight","Skeletal warhorse"],
  "08":["Wight king from the sarcophagus","Skeletal warhorse"]
};
const field = ["Field · 94%", "Natural battlefield positions with overhead health bars."];
const previous = ["Previous J · 94%", "Earlier colours and fully spread wings. Switch to Revised J to compare the same positions."];
const revised = ["Revised J · 94%", "Folded wings, a gently extended tail and stronger reflections on the wyvern scales."];
const state = {group:"g172",view:"normal",hero:"02",fullNative:false,cropNative:true};
const company = () => state.group==="g173";
const roster = () => company()?riders:study;
const byUnit = () => state.view==="unit";
const native = () => byUnit()?state.cropNative:state.fullNative;
const idList = () => Object.keys(roster());
const unitName = id => id+" "+roster()[id].filter(Boolean).join(" · ");
function pages(){
  const entries = company()?{
    normal:["J · 94%","Updated J assembly in natural battlefield positions with overhead health bars."],
    original:["Original · 100%","Previous rider and mount assembly at full size."],
    native94:["Original · 94%","The same original assembly with only the rider and mount scaled down to 94%."],
    detail:["Detail · 94%","The same company riders at 94% with room to inspect the bases."]
  }:{normal:field,control:previous,detail:revised};
  if(state.group==="g172"){
    ${adjacent ? 'entries.adjacent=["Side by side","Adjacent units in their actual battlefield positions."];' : ""}
    entries.mirror=["Opposite side","Check the reverse facing and weapon direction."];
    entries.equip=["Equipment","Check the hand slots with alternate equipment."];
  }
  const ids=idList();
  for(let i=0;i<ids.length;i+=2){
    const pair=ids.slice(i,i+2);
    entries["double_"+pair.join("_")]=["2× · "+pair.join(" / "),pair.map(unitName).join("   /   ")];
  }
  entries.unit=["By unit","Direct crops from the 94% detail and 2× screenshots. Select either image to open its PNG."];
  return entries;
}
function navigation(node,labels,selected,choose){
  node.replaceChildren();
  for(const [key,label] of Object.entries(labels)){
    const b=document.createElement("button");
    b.textContent=label;
    b.dataset.value=key;
    b.setAttribute("aria-pressed",String(key===selected));
    b.onclick=()=>choose(key);
    node.append(b);
  }
}
function layout(center=false){
  const images=[...stage.querySelectorAll("img")];
  stage.classList.toggle("fit",!native());
  for(const im of images)if(im.naturalWidth)im.style.width=native()?im.naturalWidth/window.devicePixelRatio+"px":"";
  if(!images.every(im=>im.complete&&im.naturalWidth))return;
  el("resolution").textContent=images.map(im=>im.naturalWidth+" × "+im.naturalHeight).join("  /  ")+" px";
  if(center){
    stage.scrollLeft=(stage.scrollWidth-stage.clientWidth)/2;
    stage.scrollTop=(stage.scrollHeight-stage.clientHeight)/2;
    for(const f of stage.querySelectorAll("figure"))f.scrollLeft=(f.scrollWidth-f.clientWidth)/2;
  }
}
function render(){
  const menu=pages(), ids=idList();
  if(!Object.hasOwn(menu,state.view))state.view="normal";
  if(!ids.includes(state.hero))state.hero=ids[0];
  const single=byUnit(), prefix=state.group+"_";
  navigation(el("groups"),groups,state.group,key=>{
    if(company()!==(key==="g173")){
      state.hero="";
      if(!single)state.view="normal";
    }
    state.group=key;
    render();
  });
  navigation(el("views"),Object.fromEntries(Object.entries(menu).map(([k,v])=>[k,v[0]])),state.view,key=>{
    if(key==="unit"&&state.view.startsWith("double_"))state.hero=state.view.split("_")[1];
    state.view=key;render();
  });
  el("units").hidden=!single;
  if(single)navigation(el("units"),Object.fromEntries(ids.map(id=>[id,id+" "+roster()[id][0]])),state.hero,id=>{
    state.hero=id;render();
  });
  const [title,note]=menu[state.view];
  el("heading").textContent=single?unitName(state.hero):groups[state.group]+" / "+title;
  el("caption").textContent=note;
  el("open").hidden=single;
  el("scale").textContent=native()?"Fit view":"Native pixels";
  el("resolution").textContent="";
  stage.className=(single?"pair ":"")+(native()?"":"fit");
  stage.replaceChildren();
  for(const size of single?[1,2]:[0]){
    const file=single?"crops/"+prefix+state.hero+"_"+size+"x.png":prefix+state.view+".png";
    const link=document.createElement("a"), img=new Image();
    link.href=file;link.target="_blank";link.rel="noopener";
    img.alt=el("heading").textContent+(single?" · "+size+"×":"");
    img.onload=()=>{if(img.isConnected)layout(true)};
    img.onerror=()=>{if(img.isConnected)el("resolution").textContent="Missing "+file};
    link.append(img);
    if(single){
      const fig=document.createElement("figure"), label=document.createElement("figcaption");
      label.textContent=size===1?"1× · Field size":"2× · Detail";
      fig.append(label,link);stage.append(fig);
    }else{el("open").href=file;stage.append(link)}
    img.src=file;
  }
  layout(true);
  const hash="#"+state.group+"/"+(single?"unit-"+state.hero:state.view);
  if(location.hash!==hash)history.replaceState(null,"",hash);
}
function loadRoute(){
  const [id,view="normal"]=location.hash.slice(1).split("/");
  if(Object.hasOwn(groups,id))state.group=id;
  state.view=view.startsWith("unit-")?"unit":view;
  if(byUnit())state.hero=view.slice(5);
  render();
}
el("scale").onclick=()=>{
  if(byUnit())state.cropNative=!state.cropNative;
  else state.fullNative=!state.fullNative;
  el("scale").textContent=native()?"Fit view":"Native pixels";
  layout(true);
};
document.addEventListener("keydown",event=>{
  if(event.altKey||event.ctrlKey||event.metaKey)return;
  const key=event.key.toLowerCase();
  if(key==="n"){el("scale").click();return}
  if(key==="a")state.view=company()?"original":"control";
  else if(key==="b")state.view=company()?"normal":"detail";
  else if(key==="arrowleft"||key==="arrowright"){
    const ids=byUnit()?idList():Object.keys(pages()).filter(v=>v!=="unit");
    const slot=byUnit()?"hero":"view", d=key==="arrowright"?1:-1;
    state[slot]=ids[(ids.indexOf(state[slot])+d+ids.length)%ids.length];
  }else return;
  event.preventDefault();render();
});
window.addEventListener("resize",()=>layout(true));
window.addEventListener("hashchange",loadRoute);
loadRoute();
</script>
</body></html>\n`;
  fs.mkdirSync(dest, { recursive: true });
  fs.writeFileSync(path.join(dest, "index.html"), html, "utf8");
}

module.exports = writeGallery;
