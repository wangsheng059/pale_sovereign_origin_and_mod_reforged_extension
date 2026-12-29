// Study V. Run inventory.py, prepare.cjs --extract and size_catalog.py as in Study IV.
// The subject and the base are rendered separately for fit measurements only.
const fs = require("node:fs"),
  path = require("node:path"),
  crypto = require("node:crypto"),
  assert = require("node:assert/strict");
const sharp = require("sharp"),
  { loadImage, createCanvas } = require("@napi-rs/canvas");
const {
  review,
  all,
  f,
  render,
  sampleNames,
  save,
  fill,
  label,
  ink,
  brass,
  paper,
  sub,
} = require("./proof.cjs");
const { crop } = require("./classic.cjs"),
  { stats, unit, daylight } = require("./light.cjs");
const { sheets, displayPass } = require("./weathered.cjs");
const prior = review + "第四轮",
  dest = review + "第五轮";
const read = (...a) => fs.readFileSync(path.join(...a)),
  sha = (b) => crypto.createHash("sha256").update(b).digest("hex");
const book = JSON.parse(read(prior, "proof.json")),
  priorHTML = read(prior, "index.html");
assert.equal(sha(priorHTML), book.files["index.html"]);
const original = JSON.parse(priorHTML.toString().match(/const frames\s*=\s*(\[.*?\]),\s*meta\s*=/s)[1]);
const src = ["horse", "knight", "pegasus", "gryphon", "wyvern", "bat", null, "marshal"];
const roster = src.map((_, i) => i);
const heads = ["原版参照", "G    上轮", "H    本轮"];
const captions = [
  "锁甲护颈与鼻甲",
  "盔下锁甲与马铠下弧",
  "颈甲层次与盔缝",
  "肩甲上缘与鹰首视线",
  "下颌、短颈与龙颈的前后关系",
  "骨面具、颈侧与肩甲",
  "保留 G 版，作为光影参照",
  "耳下颈侧与椭圆形甲摆",
];
const rects = [
  [-56, -77, 139, 148],
  [-65, -100, 139, 173],
  [-99, -70, 216, 147],
  [-128, -88, 259, 162],
  [-145, -102, 268, 179],
  [-103, -50, 196, 117],
  null,
  [-46, -48, 92, 108],
];
const frames = [],
  data = [],
  meta = [],
  sources = {};
function limits(c) {
  const { width: w, height: h } = c,
    d = c.getContext("2d").getImageData(0, 0, w, h).data;
  const lo = Array(w).fill(h),
    hi = Array(w).fill(-1);
  for (let p = 0; p < w * h; p++)
    if (d[p * 4 + 3] >= 128) {
      const x = p % w,
        y = Math.floor(p / w);
      lo[x] = Math.min(lo[x], y);
      hi[x] = y;
    }
  return { lo, hi };
}
function measure(i, src, z, scale = 0.94) {
  const base = limits(render(i, 4, z, false, { ...src, scale, isolate: "pedestal" })),
    item = limits(render(i, 4, z, false, { ...src, scale, isolate: "figure" }));
  const l = base.hi.findIndex((v) => v >= 0),
    r = base.hi.findLastIndex((v) => v >= 0);
  const mid = (l + r) / 2,
    R = (r - l) / 2,
    band = [];
  let maxGap = 0;
  // The outermost tips are not part of the contact region.
  for (let x = Math.ceil(mid - 0.72 * R); x <= mid + 0.72 * R; x++) {
    band.push((base.hi[x] - item.hi[x]) / z);
    maxGap = Math.max(maxGap, (base.lo[x] - item.hi[x] - 1) / z);
  }
  const front = i === 7 ? 6 : 10;
  return {
    z,
    columns: band.length,
    rim: band[Math.floor(band.length / 2)],
    min: Math.min(...band),
    max: Math.max(...band),
    maxGap,
    sideDifference: +(band[0] - band.at(-1)).toFixed(2),
    rmse: +Math.sqrt(band.reduce((s, v) => s + (v - front) ** 2, 0) / band.length).toFixed(3),
  };
}
function place(i, subject) {
  // Only translate the intact artwork; never paint or trim a contour to fit the socket.
  const [x, y, w, h] = subject.rect;
  let best = null;
  for (let u = -16; u <= 16; u++)
    for (let v = -4; v <= 4; v++) {
      const rect = [x + u, y + v, w, h],
        a = { ...subject, rect };
      const state = measure(i, a, 1);
      const cost =
        state.rmse + state.maxGap * 10 + Math.max(0, 2 - state.min) + 0.05 * Math.abs(state.sideDifference);
      if (!best || cost < best.cost) best = { cost, rect };
    }
  return { ...subject, rect: best.rect };
}
const toImg = (uri) => loadImage(Buffer.from(uri.split(",")[1], "base64"));
async function study(i) {
  const record = book.units[i],
    [one, two] = original[i];
  all["foot" + i] = await loadImage(f("foot" + i + ".png"));
  const info = {
    name: sampleNames[i],
    heading: record.heading,
    size: record.size,
    reference: record.reference,
  };
  const g = await unit(i, "latest");
  const early = [1, 7].includes(i) ? await unit(i, "light") : null;
  let h = g;
  if (src[i]) {
    const name = "masters_fit/" + src[i] + ".png",
      bytes = read(__dirname, name),
      rect = rects[i],
      box = await crop(bytes, i, false);
    sources[name] = sha(bytes);
    assert.ok(box.width >= rect[2] * 2 && box.height >= rect[3] * 2);
    const raw = await sharp(bytes)
      .extract(box)
      .resize(rect[2] * 2, rect[3] * 2, { fit: "fill", kernel: "lanczos3" })
      .png()
      .toBuffer();
    const calibrated = displayPass(raw, i, daylight).graded;
    h = {
      image: await loadImage(calibrated),
      rect,
      info: { sheet: name, hash: sha(calibrated), box, ...stats(calibrated) },
    };
    if (early) h = place(i, h);
  }
  info.G = record.G;
  info.H = { ...h.info, rect: h.rect };
  if (early) {
    info.early = early.rect;
    info.fit = Object.fromEntries(
      Object.entries({ initial: early, G: g, H: h }).map(([stage, s]) => [
        stage,
        [1, 2].map((z) => measure(i, s, z)),
      ]),
    );
    console.log(sampleNames[i], JSON.stringify(h.rect), JSON.stringify(info.fit));
  }
  meta[i] = info;
  frames[i] = [];
  data[i] = [];
  for (const z of [1, 2]) {
    const old = z === 1 ? one : two;
    const renderUnit = (s, scale) => render(i, 4, z, false, { ...s, scale }).toDataURL("image/png");
    assert.equal(renderUnit(g, 0.94), old[2], "G control " + i);
    if (early) assert.equal(renderUnit(early, 0.94), old[8], "first draft " + i);
    const row = [old[0], old[2], renderUnit(h, 0.94), old[3], old[5], renderUnit(h, 1)];
    if (early) row.push(old[8], renderUnit(early, 1));
    if (i === 6) assert.equal(row[1], row[2]);
    data[i].push(row);
    frames[i].push(await Promise.all(row.slice(0, 3).map(toImg)));
  }
}
async function groups() {
  const destCanvas = createCanvas(1232, 900),
    g = destCanvas.getContext("2d");
  fill(g, 0, 0, 1232, 900, ink);
  label(g, "肩颈与底座    /    两倍细节", 20, 29, 23, paper, true);
  label(g, "94%    ·    同一底座    /    静态样稿", 1210, 29, 16, sub, false, "right");
  for (let [col, j] of [6, 1, 2].entries()) {
    const x = 16 + 402 * col;
    label(
      g,
      ["初稿    /    宽度基准", "G    /    上轮修订", "H    /    本轮修订"][col],
      x + 196,
      75,
      19,
      col === 2 ? brass : sub,
      true,
      "center",
    );
    for (let [m, i] of [7, 1].entries()) {
      let sprite = await toImg(data[i][1][j]),
        y = m ? 417 : 98,
        h = m ? 404 : 307,
        top = m ? 0 : 97;
      g.drawImage(all.grass, 56, top / 2, 196, h / 2, x, y, 392, h);
      g.drawImage(sprite, 112, top, 392, h, x, y, 392, h);
    }
  }
  label(g, "上排看耳下、下颌与护领的距离，下排看头盔下方的锁甲和马铠下缘。", 20, 859, 16, sub);
  save(path.join(dest, "03-fit.png"), destCanvas);
}

// Inspection crops only. The face centres and eye lines are measured on the untrimmed study masters.
// These detail panels are independent of the field-sized and two-density proofs.
async function collars() {
  const canvas = createCanvas(1424, 884),
    p = canvas.getContext("2d");
  fill(p, 0, 0, 1424, 884, ink);
  label(p, "下颌、护颈与肩线    /    母图对照", 20, 31, 24, paper, true);
  label(p, "局部等眼线排列    ·    非战场比例", 1404, 31, 16, sub, false, "right");
  // x and y of the eye line, and width of the crop relative to the subject's bounds.
  const eyes = [
    [7, "人类    /    家族大元帅", [0.515, 0.177, 0.88], [0.515, 0.17, 0.81]],
    [1, "人类    /    板甲骑士", [0.407, 0.28, 0.745], [0.382, 0.317, 0.715]],
    [4, "兽人    /    飞龙骑手", [0.484, 0.17, 0.372], [0.49, 0.162, 0.37]],
    [5, "地精    /    暗洞蝠骑手", [0.476, 0.19, 0.344], [0.476, 0.186, 0.344]],
  ];
  for (const [c, [i, title, gref, href]] of eyes.entries()) {
    const x = 56 + c * 342;
    label(p, title, x + 161, 78, 17, brass, true, "center");
    for (const [j, pt] of [gref, href].entries()) {
      const y = 103 + 355 * j;
      if (!c) label(p, j ? "H" : "G", 22, y + 151, 24, brass, true, "left", "Georgia");
      const rec = meta[i][j ? "H" : "G"],
        b = rec.box;
      const img = await loadImage(await sharp(read(__dirname, rec.sheet)).png().toBuffer());
      const scale = 328 / (pt[2] * b.width);
      fill(p, x, y, 328, 340, "#343934");
      p.save();
      p.beginPath();
      p.rect(x, y, 328, 340);
      p.clip();
      p.drawImage(
        img,
        x + 164 - (b.left + pt[0] * b.width) * scale,
        y + 117 - (b.top + pt[1] * b.height) * scale,
        img.width * scale,
        img.height * scale,
      );
      p.restore();
    }
  }
  label(
    p,
    "G    上轮    /    H    本轮      ·      看耳下的颈侧、盔下的锁甲和下颌投影。人物体型与底座另见战场尺寸对照。",
    20,
    842,
    16,
    sub,
  );
  save(path.join(dest, "04-collars.png"), canvas);
}

async function main() {
  fs.mkdirSync(path.join(dest, "units"), { recursive: true });
  const grass = await sharp(path.join(path.dirname(review), "骑兵与飞行美术/g166_friend.jpg"))
    .extract({ left: 18, top: 481, width: 304, height: 202 })
    .png()
    .toBuffer();
  all.grass = await loadImage(grass);
  for (let i of roster) await study(i);
  const { board, individual } = sheets({
    dest,
    head: heads,
    captions,
    meta,
    frames,
    edition: "V",
    overview: "按 94% 显示，底座保持原尺寸。对照下颌、护颈与肩甲之间的距离。",
  });
  board(roster, 1, "01-normal");
  board(roster, 2, "02-double");
  roster.forEach(individual);
  await groups();
  await collars();
  const names = [
    "01-normal.png",
    "02-double.png",
    "03-fit.png",
    "04-collars.png",
    ...roster.map((i) => "units/0" + (i + 1) + ".png"),
  ];
  if (fs.existsSync(path.join(__dirname, "fit.html"))) {
    const style = read(__dirname, "light.html")
      .toString()
      .match(/<style>([\s\S]*?)<\/style>/)[1];
    const out = read(__dirname, "fit.html")
      .toString()
      .replace("/*BASE*/", style)
      .replace("__GRASS__", "data:image/png;base64," + grass.toString("base64"))
      .replace("__DATA__", JSON.stringify(data))
      .replace("__INFO__", JSON.stringify(meta));
    fs.writeFileSync(path.join(dest, "index.html"), out);
    names.push("index.html");
  }
  fs.writeFileSync(
    path.join(dest, "proof.json"),
    JSON.stringify(
      {
        type: "Study V / static proof only",
        control: sha(priorHTML),
        sources,
        registration:
          "At 94%, alpha >= 128, central 72 percent of the visible socket width. Gap and visible front rim in field pixels. Target rim 10 for 02, 6 for 08.",
        units: meta,
        files: Object.fromEntries(names.map((n) => [n, sha(read(dest, n))])),
      },
      null,
      2,
    ),
  );
}
main().catch((e) => {
  console.error(e.message.slice(0, 180), e.stack?.split("\n").slice(-3));
  process.exitCode = 1;
});
