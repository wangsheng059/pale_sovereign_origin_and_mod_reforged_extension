// Directional light study, rendered from the source art and the same archived pedestal as study III.
// Run the same inventory, prepare --extract, and size_catalog steps as classic.cjs first.
const fs = require("node:fs"),
  path = require("node:path"),
  assert = require("node:assert/strict"),
  crypto = require("node:crypto");
const sharp = require("sharp"),
  { PNG } = require("pngjs"),
  { loadImage } = require("@napi-rs/canvas");
const { review, f, all, render, unitWidth, unitHeight, sampleNames, layout } = require("./proof.cjs");
const { ids, crop, recipe } = require("./classic.cjs"),
  { displayPass, sheets } = require("./weathered.cjs");
// Keep distinct cast shadows from the new masters. Roll off intense reflections when
// reducing them to tactical pixel density so that adjacent scales do not merge into white.
const daylight = {
  ...recipe,
  exposure: [0.9, 0.88, 0.82, 0.84, 0.78, 0.9, 0.825, 0.97],
  riderGain: [0.92, 0.9, 0.93, 0.915, 0.825, 0.9, 1, 0.98],
  soften: [0.41, 0.4, 0.47, 0.45, 0.47, 0.48, 0.47, 0.41],
};
const dest = review + "第四轮",
  previous = review + "第三轮";
const read = (...parts) => fs.readFileSync(path.join(...parts)),
  sha = (b) => crypto.createHash("sha256").update(b).digest("hex");
const E = JSON.parse(read(review + "第二轮", "proof.json")),
  F = JSON.parse(read(previous, "proof.json")),
  prior = read(previous, "index.html");
assert.equal(sha(prior), F.files["index.html"]);
const old = JSON.parse(prior.toString().match(/const frames = (\[.*?\]),\s*sizes = /s)[1]);
const captions = [
  "军马转头与骑手视线",
  "面甲、锁甲领口与胸衣",
  "盔缝、马眼与翼羽转折",
  "近翼受光，远翼与翼根背光",
  "颊甲与鳞片反光，颌下投影",
  "近侧翼骨、耳廓与面具受光",
  "后腹弧面、足节与遮蔽阴影",
  "肩腰比例、侧向视线与胸甲",
];
const head = ["原版参照", "F   上一轮", "G   左上方来光"];
const roster = ids.map((_, i) => i),
  meta = [],
  frames = [],
  data = [],
  sources = {};
function stats(b) {
  const { data: d } = PNG.sync.read(b),
    y = [];
  for (let i = 0; i < d.length; i += 4)
    if (d[i + 3] > 240) y.push(0.2126 * d[i] + 0.7152 * d[i + 1] + 0.0722 * d[i + 2]);
  y.sort((a, b) => a - b);
  const q = (n) => Math.round(y[Math.floor(((y.length - 1) * n) / 100)]);
  return {
    dark: q(5),
    median: q(50),
    bright: q(95),
    span: q(95) - q(5),
    peak: q(99),
    mean: Math.round(y.reduce((a, b) => a + b, 0) / y.length),
  };
}
const choices = [
  "gaze/horse",
  "gaze/knight",
  "gaze/pegasus",
  "turn/gryphon",
  "gaze/wyvern",
  "gaze/bat",
  "light/spider",
  "final/marshal",
];
const rects = [
  [-56, -77, 139, 148],
  [-55, -104, 128, 177],
  [-99, -70, 216, 147],
  [-128, -88, 259, 162],
  [-145, -102, 268, 179],
  [-103, -50, 196, 117],
  [-80, -79, 165, 144],
  [-44, -54, 88, 114],
];
async function unit(i, stage) {
  const original = F.units[i],
    held = !ids[i] && stage === "classic";
  const key =
    stage === "latest"
      ? choices[i]
      : stage === "slim"
        ? "turn/" + (i === 7 ? "slimMarshal" : "slimKnight")
        : stage + "/" + ids[i];
  const rect =
    stage === "latest"
      ? rects[i]
      : stage === "slim"
        ? i === 7
          ? [-33, -67, 66, 127]
          : [-48, -110, 104, 183]
        : original.rect;
  const sheet = held ? "masters_volume/" + E.units[i].sheet + ".png" : "masters_" + key + ".png";
  const master = read(__dirname, sheet);
  sources[sheet] = sha(master);
  const box = held ? E.units[i].crop : await crop(master, i, sheet.endsWith("/armour.png"));
  assert(box.width >= rect[2] * 2 && box.height >= rect[3] * 2);
  const raw = await sharp(master)
    .extract(box)
    .resize(rect[2] * 2, rect[3] * 2, { fit: "fill", kernel: "lanczos3" })
    .png()
    .toBuffer();
  const output = held
    ? displayPass(raw, i).graded
    : stage === "classic"
      ? displayPass(raw, i, recipe).graded
      : displayPass(raw, i, daylight).graded;
  if (held || stage === "classic")
    assert.equal(sha(output), held ? E.units[i].sha256 : original.classic.texture);
  return {
    image: await loadImage(output),
    raw: await loadImage(raw),
    rect,
    info: { sheet, box, rect, hash: sha(output), ...stats(output) },
  };
}
async function main() {
  fs.mkdirSync(path.join(dest, "units"), { recursive: true });
  const grass = await sharp(path.join(path.dirname(review), "骑兵与飞行美术/g166_friend.jpg"))
    .extract({ left: 18, top: 481, width: unitWidth, height: unitHeight })
    .png()
    .toBuffer();
  all.grass = await loadImage(grass);
  const book = JSON.parse(read(f("sizes.json")));
  for (let i of roster) {
    let { heading, reference, size, rect } = F.units[i];
    if (reference) assert.equal(book.mounts[reference].size, size);
    const ref = read(f("ref" + i + ".png"));
    all["foot" + i] = await loadImage(f("foot" + i + ".png"));
    const vanilla = { image: await loadImage(ref), rect: layout["ref" + i].rect };
    const a = await unit(i, "classic"),
      b = await unit(i, "latest"),
      early = ids[i] ? await unit(i, "light") : a,
      slim = [1, 7].includes(i) ? await unit(i, "slim") : null;
    meta[i] = {
      name: sampleNames[i],
      heading,
      reference,
      size,
      rect,
      vanilla: stats(ref),
      F: a.info,
      G: b.info,
    };
    console.log(
      i + 1,
      ...[meta[i].vanilla, a.info, b.info].map((v) =>
        [v.dark, v.median, v.bright, v.span, v.peak, v.mean].join("/"),
      ),
    );
    frames[i] = [];
    data[i] = [];
    for (const z of [1, 2]) {
      const take = (scale) =>
        [vanilla, a, b].map((src, j) => render(i, j ? 4 : 0, z, false, { ...src, scale }));
      const reduced = take(0.94),
        normal = take(1);
      const strong = (scale) => render(i, 4, z, false, { ...b, image: b.raw, scale });
      const row = [
        ...reduced,
        ...normal,
        strong(0.94),
        strong(1),
        render(i, 4, z, false, { ...early, scale: 0.94 }),
        ...(slim ? [render(i, 4, z, false, { ...slim, scale: 0.94 })] : []),
      ].map((c) => c.toDataURL("image/png"));
      for (let j = 0; j < 2; j++)
        assert.equal(row[3 + j], old[i][z - 1][j ? 2 : 0], "Baseline drift " + [i, z, j]);

      data[i].push(row);
      frames[i].push(reduced);
    }
  }
  const { board, individual } = sheets({
    dest,
    head,
    captions,
    meta,
    frames,
    edition: "IV",
    overview: "三列都按 94% 显示。底座大小不变。原稿保留在 F 列。",
  });
  board(roster, 1, "01-normal");
  board(roster, 2, "02-double");
  roster.forEach(individual);
  const names = ["01-normal.png", "02-double.png", ...roster.map((i) => "units/0" + (i + 1) + ".png")];
  if (fs.existsSync(path.join(__dirname, "light.html"))) {
    const page = read(__dirname, "light.html")
      .toString()
      .replace("__GRASS__", "data:image/png;base64," + grass.toString("base64"))
      .replace("__DATA__", JSON.stringify(data))
      .replace("__INFO__", JSON.stringify(meta));
    fs.writeFileSync(path.join(dest, "index.html"), page);
    names.push("index.html");
  }
  await require("./proportions.cjs")(data);
  names.push("03-proportions.png");
  const report = {
    type: "Static study, 94% scale with 100% control. No deployed changes.",
    prior: sha(prior),
    sourceZip: book.sha256,
    statistics:
      "Rec.709 luma on gamma-encoded opaque sprite pixels (alpha >240) before compositing. Dark and bright are P05 and P95, peak P99.",
    sources,
    units: meta,
    files: Object.fromEntries(names.map((k) => [k, sha(read(dest, k))])),
  };
  fs.writeFileSync(path.join(dest, "proof.json"), JSON.stringify(report, null, 2));
}
module.exports = { daylight, unit, stats };
if (require.main === module) main().catch((e) => {
  console.error(e.message?.slice(0, 130), e.stack?.split("\n").slice(-3));
  process.exitCode = 1;
});
