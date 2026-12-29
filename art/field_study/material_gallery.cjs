// The gallery references the exported PNGs directly. It has no network dependencies.
const fs = require("node:fs");
const path = require("node:path");

module.exports = function writeGallery(dest) {
  const units = [
    ["02", "Knight in plate", "Armoured warhorse", "Knight"],
    ["04", "Royal gryphon knight", "Feather groups and bronze", "Heavy swordsman"],
    ["05", "Orc wyvern rider", "Worn iron and scales", "Orc warrior"],
    ["08", "House marshal", "Skin, beard and cloak", "Northerner"],
    ["07", "Giant cave spider", "Supplement · finer claws", "Webknecht"],
  ];
  const rows = units.map(([id, name, note, ref]) => {
    const cells = [["ref", "Original · " + ref], ["h", "H · Previous"], ["i", "I · Material study"]]
      .map(([key, title]) => {
        const file = "frames/" + id + "-" + key;
        return `<a class="cell ${key}" data-file="${file}" href="${file}-1x.png" target="_blank" rel="noopener">
          <span>${title}</span><img alt="${name} / ${title}" src="${file}-1x.png"></a>`;
      }).join("");
    return `<section id="unit-${id}" aria-label="${name}">
      <div class="title"><h2><small>${id}</small>${name}</h2><span>${note}</span>
        <a href="units/${id}.png" target="_blank" rel="noopener">Both sizes ↗</a></div>
      <div class="grid">${cells}</div></section>`;
  }).join("\n");
  const html = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Material study I · Battle Brothers</title>
<style>
*{box-sizing:border-box}
:root{color-scheme:dark;--ink:#f1ecdc;--muted:#b4c2b9;--edge:#39483e;--accent:#edc78a;--cols:3;--gap:8px}
body{margin:0;background:#121b18;color:var(--ink);font:14px/1.45 "Segoe UI",Arial,sans-serif}
main{max-width:1980px;margin:auto;padding:24px clamp(12px,3vw,36px)}
header,.tools,.title,nav,.group{display:flex;align-items:center;gap:10px;flex-wrap:wrap}
header,.tools{justify-content:space-between}
.top,.tools,footer,.sheet{width:min(100%,var(--layout,980px));margin:auto}
.top,.tools,footer{min-width:min(100%,950px)}
.kicker,small{font:600 12px "Segoe UI",sans-serif;letter-spacing:1.8px;color:var(--accent)}
h1,h2{font:normal 34px/1.2 Georgia,serif;margin:4px 0}
h2{font-size:21px;margin:0}small{margin-right:10px}
a{color:var(--accent);text-decoration-thickness:1px;text-underline-offset:4px}
a:hover{color:#fff0cf}nav{gap:16px}
p{color:var(--muted);margin:6px 0 12px}
.tools{position:sticky;top:0;background:#121b18;z-index:2;border-block:1px solid var(--edge);padding:10px 0}
.group{gap:3px}
button{cursor:pointer;font:inherit;line-height:1.2;padding:8px 12px;border:1px solid transparent;background:#24332b;color:var(--ink);border-radius:4px}
button:hover{border-color:var(--accent)}
button[aria-pressed=true]{background:var(--accent);color:#1a211b}
button:focus-visible,a:focus-visible{outline:2px solid white;outline-offset:2px}
#readout{color:var(--muted);font-variant-numeric:tabular-nums;font-size:13px}
.sheet{overflow-x:auto;overscroll-behavior-x:contain;scrollbar-color:#8e7955 #23332b}
section{width:100%;scroll-margin-top:120px;padding:17px 0 15px;border-bottom:1px solid var(--edge)}
.title{margin:0 0 8px;gap:5px 14px}.title span{color:var(--muted);font-size:13px}
.title a{margin-left:auto;font-size:13px}
.grid{display:grid;grid-template-columns:repeat(var(--cols),minmax(0,1fr));width:var(--natural,100%);gap:var(--gap)}
body.fit .grid{width:100%}
.cell{display:flex;flex-direction:column;justify-content:flex-end;min-width:0;background:#1c2b25;text-decoration:none;color:var(--muted)}
.cell span{display:block;padding:5px 8px;line-height:1.3;font-size:13px}
.cell.i span{color:var(--accent)}
.cell img{display:block;width:100%;height:auto;aspect-ratio:304/202;background:#394831}
.cell:hover img{outline:1px solid var(--accent);outline-offset:-1px}
body[data-mode=h] .i,body[data-mode=i] .h{display:none}
footer{padding:15px 0;color:var(--muted);font-size:13px}
kbd{font:inherit;color:var(--ink);background:#26382f;padding:2px 5px;border-radius:3px}
@media(max-width:760px){
 main{padding-top:14px}h1{font-size:28px}h2{font-size:18px}
 .tools{gap:5px 8px;padding:7px 0}
 button{padding:7px 9px;font-size:13px}
 #readout{font-size:12px}
 .title span{order:3;width:100%}
 .cell span{font-size:12px;padding:4px}
 section{scroll-margin-top:156px}
}
</style>
</head>
<body data-mode="a">
<main>
<div class="top">
<header><div><div class="kicker">BATTLE BROTHERS &nbsp; / &nbsp; FIELD STUDY</div><h1>Material study I</h1></div>
<nav aria-label="Full comparison sheets"><a href="01-normal.png" target="_blank" rel="noopener">1× sheet ↗</a>
<a href="02-double.png" target="_blank" rel="noopener">2× sheet ↗</a></nav></header>
<p>Static previews. All three columns use 94% at field size and 188% for detail.
H and I share the same frame and base. Select an image to open its PNG.</p></div>
<div class="tools" aria-label="View controls">
<div class="group" role="group" aria-label="Render size">
<button data-key="1" aria-pressed="true">1× Field</button>
<button data-key="2" aria-pressed="false">2× Detail</button></div>
<div class="group" role="group" aria-label="Switch H and I in place">
<button data-key="a" aria-pressed="true">All three</button>
<button data-key="h" aria-pressed="false">H</button>
<button data-key="i" aria-pressed="false">I</button></div>
<div class="group" role="group" aria-label="Display scale">
<button data-key="n" aria-pressed="true">Native pixels</button>
<button data-key="f" aria-pressed="false">Fit width</button></div>
<span id="readout" role="status"></span></div>
<div class="sheet" tabindex="0" aria-label="Comparison frames">${rows}</div>
<footer>Use <kbd>1</kbd> or <kbd>2</kbd> for size, <kbd>H</kbd> and <kbd>I</kbd> to flip in place,
<kbd>A</kbd> for all three, and <kbd>N</kbd> or <kbd>F</kbd> for native pixels or fit.
On narrow screens, swipe across the frames or select Fit width.</footer>
</main>
<script>
const root=document.documentElement, sheet=document.querySelector(".sheet");
const controls=[...document.querySelectorAll("button[data-key]")];
const frames=[...document.querySelectorAll(".cell")];
const state={size:"1",mode:"a",scale:"n"};
const group={1:"size",2:"size",a:"mode",h:"mode",i:"mode",n:"scale",f:"scale"};
function layout(){
  const first=frames[0].querySelector("img"), count=state.mode==="a"?3:2;
  const w=first.naturalWidth||304*Number(state.size), h=first.naturalHeight||202*Number(state.size);
  const gap=parseFloat(getComputedStyle(root).getPropertyValue("--gap"));
  const width=w*count/window.devicePixelRatio+gap*(count-1);
  root.style.setProperty("--cols",count);
  root.style.setProperty("--natural",width+"px");
  root.style.setProperty("--layout",width+"px");
  document.getElementById("readout").textContent=w+" × "+h+" px"+(sheet.scrollWidth>sheet.clientWidth?"   ↔":"");
}
function choose(key){
  const prop=group[key];
  if(!prop)return;
  const prior=state[prop], pane=document.querySelector(".tools").getBoundingClientRect().bottom;
  const row=[...sheet.children].find(el=>el.getBoundingClientRect().bottom>pane);
  const top=row&&row.getBoundingClientRect().top;
  state[prop]=key;
  document.body.dataset.mode=state.mode;
  document.body.classList.toggle("fit",state.scale==="f");
  for(const b of controls)b.setAttribute("aria-pressed",String(state[group[b.dataset.key]]===b.dataset.key));
  if(prop==="size"&&key!==prior){
    for(const a of frames){
      const file=a.dataset.file+"-"+key+"x.png";
      a.href=file;
      a.querySelector("img").src=file;
    }
  }
  layout();
  if(row&&top<pane+1)window.scrollBy(0,row.getBoundingClientRect().top-top);
}
controls.forEach(b=>b.onclick=()=>choose(b.dataset.key));
document.addEventListener("keydown",e=>{
  if(e.altKey||e.metaKey||e.ctrlKey)return;
  const key=e.key.toLowerCase();
  if(Object.hasOwn(group,key)){e.preventDefault();choose(key)}
});
frames[0].querySelector("img").addEventListener("load",layout);
window.addEventListener("resize",layout);
layout();
</script>
</body></html>\n`;
  fs.mkdirSync(dest, { recursive: true });
  fs.writeFileSync(path.join(dest, "index.html"), html, "utf8");
};
