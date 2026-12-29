// Split the approved H assets into native Battle Brothers sprite slots.
// Usage from the game root after generating the Study V inventory:
// node mod_src/art/field_study/export_layers.cjs
const fs = require("node:fs"),
  path = require("node:path"),
  crypto = require("node:crypto"),
  assert = require("node:assert/strict");
const { PNG } = require("pngjs"),
  sharp = require("sharp"),
  { Path2D, createCanvas } = require("@napi-rs/canvas");
const { pack } = require("./pack_layers.cjs"),
  cuts = require("./layer_contours.cjs");
const { daylight } = require("./light.cjs"),
  { displayPass } = require("./weathered.cjs"),
  { crop } = require("./classic.cjs"),
  { review } = require("./proof.cjs");
const out = path.resolve(__dirname, "../../integration/pale_sovereign"),
  temp = path.resolve(__dirname, "../../dist/field_study/layers");
const prior = JSON.parse(fs.readFileSync(path.join(review + "第五轮", "proof.json"), "utf8"));
const sha = (b) => crypto.createHash("sha256").update(b).digest("hex");
const decode = PNG.sync.read,
  encode = PNG.sync.write;
const sources = {},
  layers = [],
  results = [];
const lift = [0, 0, 15, 17, 9, 15, 0, 0];
const read = (f) => {
  const b = fs.readFileSync(path.join(__dirname, f));
  sources[f] = sha(b);
  return b;
};
const blank = (w, h) => new PNG({ width: w, height: h, fill: true });
async function resized(i, src, rect, box) {
  const b = read(src);
  const bounds = box || (await crop(b, i, false));
  const raw = await sharp(b)
    .extract(bounds)
    .resize(2 * rect[2], 2 * rect[3], { kernel: "lanczos3", fit: "fill" })
    .png()
    .toBuffer();
  return displayPass(raw, i, daylight).graded;
}
function getMask(w, h, d, sx = 1, sy = 1, leftExtension = 0) {
  const mask = new Uint8Array(w * h);
  if (d === "*") return mask.fill(1);
  // Point containment only, no generated line work or replacement pixels.
  const query = createCanvas(1, 1).getContext("2d"),
    shape = new Path2D(d);
  for (let y = 0; y < h; y++)
    for (let x = 0; x < w; x++)
      if (query.isPointInPath(shape, (x * 2 + 1-leftExtension)*sx, (y * 2 + 1)*sy, "evenodd")) mask[y * w + x] = 1;
  return mask;
}
function inflate(mask, w, h, r = 1) {
  const v = mask.slice();
  for (let y = 0; y < h; y++)
    for (let x = 0; x < w; x++)
      if (mask[y * w + x])
        for (let k = Math.max(0, y - r); k <= Math.min(y + r, h - 1); k++)
          v.fill(1, k * w + Math.max(0, x - r), k * w + Math.min(w, x + r + 1));
  return v;
}
function sourceAt(i, mask, under, off, master, w, h, noHands = false) {
  const weapon = mask.arms_icon || new Uint8Array(w * h),
    shield = mask.shield_icon || new Uint8Array(w * h);
  const ids = Object.keys(mask).filter((id) => !id.endsWith("_icon"));
  const part = Object.fromEntries(Object.keys(mask).map((id) => [id, blank(w, h)]));
  const whole = blank(w, h),
    unarmed = blank(w, h),
    owner = new Uint8Array(w * h);
  let difference = 0,
    visible = 0,
    opened = 0;
  for (let p = 0; p < w * h; p++) {
    const k = 4 * p;
    if (!master[k + 3]) continue;
    if (weapon[p]) part.arms_icon.data.writeUInt32LE(master.readUInt32LE(k), k);
    if (shield[p]) {
      const painted = weapon[p] ? off : master;
      part.shield_icon.data.writeUInt32LE(painted.readUInt32LE(k), k);
    }
    const masked = weapon[p] || shield[p];
    const source = masked ? under : master;
    owner[p] = ids.findIndex((id) => mask[id][p]);
    assert(owner[p] < ids.length);
    const raw = source.readUInt32LE(k);
    unarmed.data.writeUInt32LE(raw, k);
    if (masked && source[k + 3]) opened++;
  }
  // Underlap adjacent opaque cuts by a single texel to avoid bilinear cracks.
  for (let [num, id] of ids.entries()) {
    const selected = owner.map((n, j) => +(n === num && unarmed.data[j * 4 + 3] > 0));
    const expanded = inflate(selected, w, h);
    for (let p = 0; p < w * h; p++)
      if (selected[p] || (expanded[p] && unarmed.data[4 * p + 3] === 255))
        part[id].data.writeUInt32LE(unarmed.data.readUInt32LE(4 * p), 4 * p);
  }
  for (let p = 0; p < w * h; p++) {
    let k = 4 * p;
    for (let layer of Object.values(part)) {
      if (!layer.data[k + 3]) continue;
      whole.data.writeUInt32LE(layer.data.readUInt32LE(k), k);
      break;
    }
    if (master[k + 3]) {
      visible++;
      if (whole.data.readUInt32LE(k) !== master.readUInt32LE(k)) difference++;
    }
  }
  assert.equal(difference, 0, "Front-most pixel changes for " + i);
  assert.ok(noHands || i >= 6 || opened > 64);
  return { part, whole, unarmed, visible, difference, opened };
}
async function separate(i) {
  const { sheet, hash, rect, box } = prior.units[i].H,
    [x, y, W, H] = rect;
  const bytes = await resized(i, sheet, rect, box);
  assert.equal(sha(bytes), hash, "Study V source drift " + i);
  const ref = decode(bytes),
    w = ref.width,
    h = ref.height,
    dir = path.join(temp, "0" + (i + 1));
  fs.mkdirSync(dir, { recursive: true });
  const clean = i < 6 ? decode(await resized(i, "masters_layers/bare" + i + ".png", rect)).data : null;
  const shield = i < 4 ? decode(await resized(i, "masters_layers/off" + i + ".png", rect)).data : null;
  const masks = Object.fromEntries(cuts[i].map(([id, d]) => [id, getMask(w, h, d)]));
  const { part, whole, unarmed, visible, opened, difference } = sourceAt(
    i,
    masks,
    clean,
    shield,
    ref.data,
    w,
    h,
  );
  fs.writeFileSync(path.join(dir, "assembled.png"), encode(whole));
  fs.writeFileSync(path.join(dir, "unarmed.png"), encode(unarmed));
  const slots = {};
  // Newly revealed surfaces have their own complete, registered slot set. Switching away
  // from the default weapon cannot expose shadows from the old weapon on those materials.
  const loose = clean
    ? sourceAt(
        i,
        Object.fromEntries(Object.entries(masks).filter(([id]) => !id.endsWith("_icon"))),
        null,
        null,
        clean,
        w,
        h,
        true,
      )
    : null;
  if (loose) fs.writeFileSync(path.join(dir, "swap.png"), encode(loose.whole));
  for (const [id, img] of Object.entries(part)) {
    let opaque = 0;
    for (let k = 3; k < img.data.length; k += 4) opaque += +(img.data[k] > 127);
    assert(opaque > 0, "Empty slot: " + i + " " + id);
    const buffer = encode(img),
      name = "h5_0" + (i + 1) + "_" + id;
    slots[id] = { name, opaque, sha256: sha(buffer) };
    if (loose && !id.endsWith("_icon")) {
      const free = encode(loose.part[id]);
      slots[id].swap = name + "_free";
      layers.push({ name: name + "_free", buffer: free, x: 2 * x, y: 2 * (-y + lift[i]) });
    }
    fs.writeFileSync(path.join(dir, id + ".png"), buffer);
    layers.push({ name, buffer, x: 2 * x, y: 2 * (-y + lift[i]) });
  }
  console.log("0" + (i + 1), Object.keys(slots).length, visible, opened, difference);
  results.push({ i, slots, hash, visible, opened, difference, rect });
}
async function main() {
  for (let i = 0; i < 8; i++) await separate(i);
  const proof = pack(layers, out);
  const lines = results.map(({ i, slots, rect }) => {
    const [x, y, w, h] = rect;
    const dx = Math.round((w - Math.round(0.94 * w)) / 2) + x * 0.06;
    const dy = -(h - Math.round(0.94 * h)) + (-y + lift[i]) * 0.06;
    return (
      "    { X = " +
      dx.toFixed(2) +
      ", Y = " +
      dy.toFixed(2) +
      ", Slots = [" +
      Object.keys(slots)
        .map((id) => '"' + id + '"')
        .join(", ") +
      "] }"
    );
  });
  fs.writeFileSync(
    path.join(out, "pale_sovereign/field_study_h_slots.nut"),
    "// Generated by art/field_study/export_layers.cjs from the archived H sprite anchors.\n::PaleSovereign.FieldStudyH.Rows <- [\n" +
      lines.join(",\n") +
      "\n];\n",
  );
  const audit = {
    sources,
    results,
    proof,
    atlasSHA256: sha(fs.readFileSync(path.join(out, proof.sheet))),
    brushSHA256: sha(fs.readFileSync(path.join(out, "brushes", proof.brush))),
  };
  fs.writeFileSync(path.join(__dirname, "layers.json"), JSON.stringify(audit, null, 2) + "\n");
  console.log("Readback OK", proof.sprite_count, proof.atlas_wh);
}
module.exports = { getMask, sourceAt };
if (require.main === module) main().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});
