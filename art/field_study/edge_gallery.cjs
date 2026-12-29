// Keep the published study VI renderer intact. Reuse its offline layout and
// change only the labels, controls and frame keys in the new study's output.
const fs = require("node:fs");
const path = require("node:path");
const materialGallery = require("./material_gallery.cjs");

module.exports = function writeGallery(dest) {
  materialGallery(dest);
  const index = path.join(dest, "index.html");
  const source = fs.readFileSync(index, "utf8");
  const changes = new Map([
    ["FIELD STUDY", "FIELD STUDY VII"],
    ["Material study I", "Edge study J"],
    ["</nav></header>", '<a href="03-details.png" target="_blank" rel="noopener">Detail pairs ↗</a></nav></header>'],
    ["Armoured warhorse", "Broken highlights on steel"],
    ["Feather groups and bronze", "Uneven feather groups and bronze glints"],
    ["Worn iron and scales", "Selective outlines and irregular scales"],
    ["Skin, beard and cloak", "Facial contours and bright metal accents"],
    ["Supplement · finer claws", "Fine claws and shell markings"],
    ["H and I", "I and J"],
    ["H · Previous", "I · Material study"],
    ["I · Material study", "J · Edge study"],
    ['class="cell h"', 'class="cell i"'],
    ['class="cell i"', 'class="cell j"'],
    [".cell.i span", ".cell.j span"],
    ["body[data-mode=h] .i,body[data-mode=i] .h", "body[data-mode=i] .j,body[data-mode=j] .i"],
    ['data-key="h" aria-pressed="false">H', 'data-key="i" aria-pressed="false">I'],
    ['data-key="i" aria-pressed="false">I', 'data-key="j" aria-pressed="false">J'],
    ["<kbd>H</kbd> and <kbd>I</kbd>", "<kbd>I</kbd> and <kbd>J</kbd>"],
    ['h:"mode",i:"mode"', 'i:"mode",j:"mode"'],
    ["button{padding:7px 9px", "button{min-height:38px;padding:7px 10px"],
    // In narrow native-pixel views, keep the changing frame in view beside the reference.
    ["  if(row&&top<pane+1)", `  if(prop==="mode"&&prior==="a"&&key!=="a"&&sheet.scrollWidth>sheet.clientWidth){
    const frame=sheet.querySelector(".cell."+key);
    sheet.scrollLeft=sheet.scrollWidth-(frame.getBoundingClientRect().width+sheet.clientWidth)/2;
  }
  if(row&&top<pane+1)`],
  ]);
  for (const id of ["02", "04", "05", "08", "07"]) {
    changes.set("frames/" + id + "-h", "frames/" + id + "-i");
    changes.set("frames/" + id + "-i", "frames/" + id + "-j");
  }
  // A single pass keeps the new I labels and file paths from becoming J.
  const keys = [...changes.keys()];
  const escape = (key) => key.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const pattern = new RegExp(keys.map(escape).join("|"), "g");
  const seen = new Set();
  const html = source.replace(pattern, (key) => {
    seen.add(key);
    return changes.get(key);
  });
  const missing = keys.filter((key) => !seen.has(key));
  if (missing.length) throw new Error("Study VI layout changed: " + missing.join(", "));
  fs.writeFileSync(index, html, "utf8");
};
