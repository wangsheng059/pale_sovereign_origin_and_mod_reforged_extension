// Run inventory.py, prepare.cjs --extract and size_catalog.py first.
// All new artwork is generated from the archived reference studies. This exporter only
// separates the two transparent subjects, calibrates display response and places the plates.
const fs = require("node:fs"),
  path = require("node:path"),
  crypto = require("node:crypto"),
  assert = require("node:assert/strict");
const { createCanvas, loadImage } = require("@napi-rs/canvas"),
  sharp = require("sharp");
const { review, all, f, sampleNames, render, unitWidth, unitHeight } = require("./proof.cjs");
const { sheets, displayPass } = require("./weathered.cjs");
const dest = review + "第三轮",
  prior = review + "第二轮";
const read = (...a) => fs.readFileSync(path.join(...a)),
  digest = (b) => crypto.createHash("sha256").update(b).digest("hex");
const before = JSON.parse(read(prior, "proof.json")),
  page = read(prior, "index.html");
assert.equal(digest(page), before.files["index.html"]);
const prev = JSON.parse(page.toString().match(/const frames = (\[.*?\]),\s*sizes = /s)[1]);
const ids = [null, "armour", null, "gryphon", "wyvern", "bat", "spider", "armour"];
const roster = ids.map((_, i) => i),
  meta = {},
  hashes = {},
  frames = [],
  data = [];
const head = ["原版参照", "E   上轮画册版", "F   旧版坐骑画风"];
const captions = [
  "保留认可的军马原稿",
  "马面甲、颈甲搭接与锁甲",
  "保留认可的飞马原稿",
  "白羽、鹰首与喙形",
  "双獠牙、长颈、尾刺与暗铁甲",
  "深色护甲、毛领与翼膜支撑",
  "高腹、绒毛、复眼与足节",
  "暗钢、纹章与底座接合",
];
const recipe = {
  ...JSON.parse(read(__dirname, "masters_volume", "registration.json")),
  exposure: [1, 0.94, 1, 0.88, 0.96, 0.94, 0.96, 0.87],
  riderGain: [1, 0.93, 1, 0.93, 0.87, 0.87, 1, 0.9],
  soften: [0, 0.34, 0, 0.45, 0.35, 0.36, 0.4, 0.32],
};
async function crop(bytes, i, splitPair = ids[i] === "armour") {
  const {
    data,
    info: { width: w, height: h },
  } = await sharp(bytes).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
  const cols = new Int32Array(w);
  let left = w,
    top = h,
    right = -1,
    bottom = -1;
  for (let j = 3; j < data.length; j += 4) if (data[j] >= 70) cols[(j >> 2) % w]++;
  let cut = Math.floor(w / 2);
  if (splitPair) {
    let gap = 0;
    for (let a = 0; a < w; a++) {
      if (cols[a]) continue;
      let b = a;
      while (b < w && !cols[b]) b++;
      if (a > w * 0.26 && b < w * 0.78 && b - a > gap) {
        gap = b - a;
        cut = Math.floor((a + b) / 2);
      }
      a = b;
    }
    assert.ok(gap >= 4, "Missing space between figures");
  }
  for (let y = 0; y < h; y++)
    for (let x = splitPair && i === 7 ? cut : 0; x < (splitPair && i === 1 ? cut : w); x++) {
      if (data[(y * w + x) * 4 + 3] < 70) continue;
      left = Math.min(left, x);
      top = Math.min(top, y);
      right = Math.max(right, x);
      bottom = Math.max(bottom, y);
    }
  assert.ok(right > left && bottom > top);
  return { left, top, width: right - left + 1, height: bottom - top + 1 };
}
async function prepare(i, stage, rect) {
  const name = "masters_" + stage + "/" + ids[i] + ".png",
    bytes = read(__dirname, name);
  hashes[name] = digest(bytes);
  const box = await crop(bytes, i);
  const b = await sharp(bytes)
    .extract(box)
    .resize(rect[2] * 2, rect[3] * 2, { fit: "fill", kernel: "lanczos3" })
    .png()
    .toBuffer();
  const { graded, light } = displayPass(b, i, recipe);
  return { image: await loadImage(graded), rect, info: { name, box, light, texture: digest(graded) } };
}
async function main() {
  fs.mkdirSync(path.join(dest, "units"), { recursive: true });
  const sizes = JSON.parse(read(f("sizes.json"))).mounts;
  const grass = await sharp(path.join(path.dirname(review), "骑兵与飞行美术", "g166_friend.jpg"))
    .extract({ left: 18, top: 481, width: unitWidth, height: unitHeight })
    .png()
    .toBuffer();
  all.grass = await loadImage(grass);
  for (const i of roster) {
    const priorUnit = before.units[i],
      rect = i === 7 ? [-47, -46, 94, 106] : priorUnit.rect;
    const { reference, heading } = priorUnit;
    if (reference) assert.equal(sizes[reference.id].size, reference.size);
    meta[i] = {
      name: sampleNames[i],
      heading,
      rect,
      reference: reference?.id,
      size: reference?.size,
      approved: !ids[i],
    };
    all["foot" + i] = await loadImage(f("foot" + i + ".png"));
    frames[i] = [];
    data[i] = [];
    const newer = ids[i] && (await prepare(i, "classic", rect)),
      other = ids[i] && (await prepare(i, "detail", rect));
    if (newer) Object.assign(meta[i], { classic: newer.info, detail: other.info });
    for (let z of [1, 2]) {
      const [vanilla, , e] = prev[i][z - 1];
      const r = [vanilla, e, e, null, null];
      if (newer) {
        r[2] = render(i, 4, z, false, newer).toDataURL("image/png");
        if ([3, 4, 5].includes(i))
          r[3] = render(i, 4, z, false, {
            ...newer,
            rect: [rect[0], rect[1] - 6, ...rect.slice(2)],
          }).toDataURL("image/png");
        r[4] = render(i, 4, z, false, other).toDataURL("image/png");
      } else assert.equal(r[1], r[2]);
      data[i].push(r);
      frames[i].push(
        await Promise.all(r.slice(0, 3).map((uri) => loadImage(Buffer.from(uri.split(",")[1], "base64")))),
      );
    }
  }
  const { board, individual } = sheets({
    dest,
    head,
    captions,
    meta,
    frames,
    edition: "III",
    overview: "沿用体型表和上一轮坐姿基准。军马、飞马原稿不变。两版均用双倍纹理。",
  });
  board(roster, 1, "01-normal");
  board(roster, 2, "02-double");
  for (const i of roster) individual(i);
  const styles = read(__dirname, "viewer.html")
    .toString()
    .match(/<style>([\s\S]*?)<\/style>/)[1];
  const page3 = read(__dirname, "classic.html")
    .toString()
    .replace("/*SHARED_STYLES*/", styles)
    .replace("__SIZES__", JSON.stringify(roster.map((i) => meta[i].size ?? null)))
    .replace("__GRASS__", "data:image/png;base64," + grass.toString("base64"))
    .replace("__DATA__", JSON.stringify(data));
  fs.writeFileSync(path.join(dest, "index.html"), page3);
  const names = [
    "index.html",
    "01-normal.png",
    "02-double.png",
    ...roster.map((i) => "units/0" + (i + 1) + ".png"),
  ];
  const checks = {
    type: "Static preview only",
    referenceSHA256: digest(page),
    unchanged: [1, 3],
    seatReferencePx: 14,
    flightOffsetPx: -6,
  };
  const manifest = {
    checks,
    masters: hashes,
    units: meta,
    files: Object.fromEntries(names.map((k) => [k, digest(read(dest, k))])),
  };
  fs.writeFileSync(path.join(dest, "proof.json"), JSON.stringify(manifest, null, 2));
  fs.copyFileSync(f("sizes.json"), path.join(dest, "sizes.json"));
  console.log(checks, Object.keys(hashes).length);
}
module.exports = { crop, ids, recipe };
if (require.main === module) main().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});
