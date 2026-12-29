// Local preview only. No write to a game archive, and no artwork is drawn by this script.
const fs = require("node:fs"),
  path = require("node:path"),
  crypto = require("node:crypto");
const { createCanvas, loadImage } = require("@napi-rs/canvas");
const sharp = require("sharp"),
  { PNG } = require("pngjs");
const root = path.resolve(__dirname, "../../.."),
  w = path.resolve(__dirname, "../../dist/field_study");
const review = path.join(root, "claude_project/验收归档/V6.0/单位画风打样");
const source = path.join(root, "claude_project/验收归档/V6.0/骑兵与飞行美术/g166_friend.jpg");
const f = (k) => path.join(w, k),
  m = (k) => path.join(__dirname, "masters_smooth", k);
const layout = JSON.parse(fs.readFileSync(f("layout.json"))),
  all = {};
const save = (p, c) => fs.writeFileSync(p, c.toBuffer("image/png"));
const sampleNames = [
  "军马与普通骑士",
  "骑士战马与板甲",
  "贵族飞马骑士",
  "皇家狮鹫骑士",
  "兽人飞龙骑手",
  "地精暗洞蝠骑手",
  "暗洞巨蛛",
  "家族大元帅",
];
const refs = [
  "原版链甲剑盾兵",
  "原版重装骑士",
  "原版持矛士兵",
  "原版重装剑士",
  "原版兽人战士",
  "原版地精弓手",
  "原版蜘蛛",
  "原版北方人",
];
const series = ["原版参照", "A   正式版", "B   调色", "C   重绘 1×", "D   重绘 2×"];
const rows = { ground: [0, 1, 6, 7], air: [2, 3, 4, 5] };
const grade = [0.71, 0.76, 0.64, 0.72, 0.74, 0.78, 0.76, 0.8];
// A fragment-style, alpha-preserving preview correction. The tint is never written to the source.
function proofB(i) {
  const a = PNG.sync.read(fs.readFileSync(f("a" + i + ".png"))),
    { width: W, height: H, data: d } = a,
    out = Buffer.from(d);
  const luma = (p) => d[p] * 0.2126 + d[p + 1] * 0.7152 + d[p + 2] * 0.0722;
  for (let y = 0; y < H; y++)
    for (let x = 0; x < W; x++) {
      const p = 4 * (y * W + x);
      if (!d[p + 3]) continue;
      const L = luma(p);
      let sum = 0,
        weight = 0;
      for (let yy = Math.max(y - 1, 0); yy <= Math.min(y + 1, H - 1); yy++)
        for (let xx = Math.max(x - 1, 0); xx <= Math.min(x + 1, W - 1); xx++) {
          const q = (yy * W + xx) * 4,
            lv = luma(q),
            b = (Math.exp(-((lv - L) ** 2) / 2100) * d[q + 3]) / 255;
          weight += b;
          sum += (lv - L) * b;
        }
      const delta = (0.48 * sum) / weight,
        warmth = Math.min(1, Math.max(0, (d[p] - d[p + 2]) / 65)),
        neutral = L + delta + Math.min(5, L * 0.045) - Math.max(0, L - 160) * 0.13;
      for (let c = 0; c < 3; c++)
        out[p + c] = Math.round(
          Math.max(0, Math.min(255, neutral + (d[p + c] - L) * grade[i] + [-3, 0, 4][c] * warmth)),
        );
    }
  for (let n = 3; n < d.length; n += 4) if (out[n] !== d[n]) throw Error("alpha drift");
  fs.writeFileSync(f("b" + i + ".png"), PNG.sync.write({ ...a, data: out }));
}
function isolate(pixels, W, H, cell) {
  // Component analysis discards only alpha dust detached from the main token.
  const [left, top, right, bottom] = cell,
    sz = (right - left) * (bottom - top);
  let mask = new Uint8Array(W * H),
    queue = new Int32Array(sz),
    clusters = [];
  for (let y = top; y < bottom; y++)
    for (let x = left; x < right; x++) {
      const id = y * W + x;
      if (mask[id] || pixels[id * 4 + 3] < 20) continue;
      let q = 0,
        k = 1;
      queue[0] = id;
      mask[id] = 1;
      while (q < k) {
        const p = queue[q++],
          px = p % W,
          py = Math.floor(p / W);
        for (let dy = -1; dy <= 1; dy++)
          for (let dx = -1; dx <= 1; dx++) {
            const j = p + dx + dy * W;
            if (
              px + dx >= left &&
              px + dx < right &&
              py + dy >= top &&
              py + dy < bottom &&
              !mask[j] &&
              pixels[4 * j + 3] >= 20
            ) {
              queue[k++] = j;
              mask[j] = 1;
            }
          }
      }
      if (k > 40) clusters.push(queue.slice(0, k));
    }
  clusters.sort((a, b) => b.length - a.length);
  if (!clusters.length) throw Error("Empty cell");
  let x0 = right,
    y0 = bottom,
    x1 = 0,
    y1 = 0;
  for (let group of clusters.filter((g) => g.length > clusters[0].length * 0.001))
    for (let p of group) {
      if (pixels[p * 4 + 3] < 96) continue;
      const x = p % W,
        y = Math.floor(p / W);
      x0 = Math.min(x0, x);
      y0 = Math.min(y0, y);
      x1 = Math.max(x1, x);
      y1 = Math.max(y1, y);
    }
  if (Math.min(x0 - left, y0 - top, right - 1 - x1, bottom - 1 - y1) < 2)
    throw Error("Check cell margin " + JSON.stringify([x0, y0, x1, y1, cell]));
  return { left: x0 - 2, top: y0 - 2, width: x1 - x0 + 5, height: y1 - y0 + 5 };
}
async function split(group) {
  const p = m(group + ".png"),
    {
      data,
      info: { width: W, height: H, channels },
    } = await sharp(p).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
  console.log("master", group, W, H, channels);
  for (let [j, i] of rows[group].entries()) {
    let l = j % 2,
      t = Math.floor(j / 2);
    const midX = group === "ground" ? 660 : 759,
      midY = group === "ground" ? 630 : 476;
    let box = isolate(data, W, H, [l ? midX : 0, t ? midY : 0, l ? W : midX, t ? H : midY]);
    const [x, y, aw, ah] = layout[i === 4 ? "raised" : "a" + i].rect;
    console.log("unit", i, box, "aspect vs source", (box.width / box.height / (aw / ah)).toFixed(3));
    for (const s of [1, 2]) {
      const target = f((s === 1 ? "c" : "d") + i + ".png");
      await sharp(p)
        .extract(box)
        .resize(aw * s, ah * s, { fit: "fill", kernel: "lanczos3" })
        .png()
        .toFile(target);
    }
    layout["master" + i] = { sheet: group, box };
  }
}
const unitWidth = 304,
  unitHeight = 202;
function render(i, k, z, adjusted = false, replacement = null) {
  const c = createCanvas(unitWidth * z, unitHeight * z),
    g = c.getContext("2d");
  const ref = k === 0,
    lifted = i === 4 && (adjusted || k >= 3),
    unit = replacement?.image ?? (lifted && k === 1 ? all.raised : all[["ref", "a", "b", "c", "d"][k] + i]),
    base = all["foot" + i];
  const [x, y, W, H] = replacement?.rect ?? layout[lifted ? "raised" : (ref ? "ref" : "a") + i].rect;
  if (unit.width !== W * (k === 4 ? 2 : 1) || unit.height !== H * (k === 4 ? 2 : 1))
    throw Error("Source density mismatch");
  const [sx, sy, sw, sh] = layout["foot" + i].rect;
  const size = ref ? 1 : [1.26, 1.3, 1.16, 1.16, 1.15, 1.08, 1.18, 1][i];
  const dy = ref ? 0 : [4, 4, 4, 4, 4, 4, 4, 0][i],
    lift = ref ? 0 : [0, 0, 15, 17, 9, 15, 0, 0][i];
  const ax = 154,
    ay = 116,
    floorX = Math.round(ax + sx * size),
    floorY = Math.round(ay + sy * size - dy);
  g.imageSmoothingEnabled = true;
  g.imageSmoothingQuality = "low";
  if (replacement?.isolate !== "figure")
    g.drawImage(base, floorX * z, floorY * z, Math.round(sw * size) * z, Math.round(sh * size) * z);
  const ox = ax + x,
    oy = ay + y - lift;
  if (ox < 0 || oy < 0 || ox + W > unitWidth || oy + H > unitHeight) throw Error("Cut off " + i);
  // Scaling around the seat line leaves the independent pedestal untouched.
  const ratio = replacement?.scale ?? 1;
  const w = Math.round(W * ratio), h = Math.round(H * ratio);
  const dx = Math.round((W - w) / 2), dyUnit = H - h;
  if (replacement?.isolate !== "pedestal")
    g.drawImage(unit, (ox + dx) * z, (oy + dyUnit) * z, w * z, h * z);
  return c;
}
async function loadSprites() {
  for (let i = 0; i < 8; i++) {
    proofB(i);
    for (let k of ["a", "b", "c", "d", "ref", "foot"]) all[k + i] = await loadImage(f(k + i + ".png"));
  }
  all.raised = await loadImage(f("raised.png"));
  const terrain = await sharp(source)
    .extract({ left: 18, top: 481, width: unitWidth, height: unitHeight })
    .png()
    .toBuffer();
  all.grass = await loadImage(terrain);
}

async function exportViewer() {
  const data = [];
  for (let i = 0; i < 8; i++)
    data.push(
      [1, 2].map((z) =>
        Array.from({ length: i === 4 ? 6 : 5 }, (_, k) =>
          render(i, k === 5 ? 1 : k, z, k === 5).toDataURL("image/png"),
        ),
      ),
    );
  const grass = createCanvas(unitWidth, unitHeight);
  grass.getContext("2d").drawImage(all.grass, 0, 0);
  const page = fs
    .readFileSync(path.join(__dirname, "viewer.html"), "utf8")
    .replace("__DATA__", JSON.stringify(data))
    .replace("__GRASS__", grass.toDataURL("image/png"));
  fs.writeFileSync(path.join(review, "index.html"), page);
}

function doubleOverview() {
  const W = 3120,
    H = 88 + 56 + 8 * 452 + 48,
    c = createCanvas(W, H),
    g = c.getContext("2d");
  fill(g, 0, 0, W, H, ink);
  banner(
    g,
    W,
    "战场单位画风对照    /    放大两倍",
    "按 100% 查看。左列为原版参照，A、B 与 C 按普通纹理放大，D 直接显示双倍纹理。",
    "V6.0     /     2×",
  );
  for (let k = 0; k < 5; k++) {
    const x = 24 + k * 616;
    fill(g, x, 88, 608, 50, "#2b3530");
    label(g, series[k], x + 304, 113, 22, k ? brass : sub, true, "center");
  }
  for (let i = 0; i < 8; i++) {
    const y = 144 + i * 452;
    fill(g, 24, y, 3072, 40, "#202a26");
    label(g, "0" + (i + 1), 39, y + 20, 18, brass, true, "left", "Georgia");
    label(g, sampleNames[i], 83, y + 20, 21, paper, true);
    label(g, refs[i], 3082, y + 20, 18, sub, false, "right");
    for (let k = 0; k < 5; k++) tile(g, sprite(i, k, 2), 24 + k * 616, y + 40, 2);
  }
  label(
    g,
    "静态预览     /     兽人飞龙骑手的 C、D 采用较高坐姿。独立坐姿图使用原贴图，只调整骑手高度。",
    24,
    H - 26,
    17,
    sub,
  );
  save(path.join(review, "04-double.png"), c);
}

const ink = "#161e1c",
  brass = "#d8b880",
  paper = "#f3ecd9",
  sub = "#bec5b6";
function fill(g, x, y, w, h, color) {
  g.fillStyle = color;
  g.fillRect(x, y, w, h);
}
function label(g, s, x, y, size, color = paper, bold = false, align = "left", face = "Microsoft YaHei") {
  g.fillStyle = color;
  g.font = (bold ? "bold " : "") + size + 'px "' + face + '"';
  g.textAlign = align;
  g.textBaseline = "middle";
  g.fillText(s, x, y);
}
const sprite = (i, k, z, alt = false) => render(i, k, z, alt);
function tile(g, c, x, y, z) {
  g.drawImage(all.grass, x, y, unitWidth * z, unitHeight * z);
  g.drawImage(c, x, y);
}
function banner(g, W, title, note, badge) {
  fill(g, 0, 0, W, 88, ink);
  fill(g, 24, 21, 3, 44, brass);
  label(g, title, 44, 31, 26, paper, true);
  label(g, note, 45, 63, 15, sub);
  label(g, badge, W - 28, 43, 22, brass, true, "right", "Georgia");
}
function overview() {
  const W = 1600,
    H = 88 + 49 + 8 * 239 + 52,
    c = createCanvas(W, H),
    g = c.getContext("2d");
  fill(g, 0, 0, W, H, ink);
  banner(
    g,
    W,
    "战场单位画风对照    /    正常尺寸",
    "同一行使用同类原版参照。A、B 保留原坐姿，C、D 的兽人骑手采用抬高方案。",
    "V6.0     /     1×",
  );
  const start = 24,
    step = 312;
  for (let n = 0; n < 5; n++) {
    const x = start + n * step;
    fill(g, x, 88, 304, 44, "#2b3530");
    label(g, series[n], x + 152, 109, 19, n === 0 ? sub : brass, true, "center");
  }
  for (let i = 0; i < 8; i++) {
    const y = 137 + i * 239;
    fill(g, 24, y, 1552, 32, "#202a26");
    label(g, "0" + (i + 1), 36, y + 16, 15, brass, true, "left", "Georgia");
    label(g, sampleNames[i], 71, y + 16, 16, paper, true);
    label(g, refs[i], 1562, y + 16, 14, sub, false, "right");
    for (let k = 0; k < 5; k++) tile(g, sprite(i, k, 1), start + k * step, y + 32, 1);
  }
  label(
    g,
    "静态排版预览     /     按 100% 查看原始像素。双倍纹理与普通纹理在正常尺寸下可能很接近。",
    26,
    H - 25,
    15,
    sub,
  );
  label(g, "FIELD STUDY     01   —   08", W - 25, H - 25, 14, brass, false, "right", "Georgia");
  save(path.join(review, "01-normal.png"), c);
}
function detail(i) {
  const W = 1872,
    H = 1252,
    c = createCanvas(W, H),
    g = c.getContext("2d");
  fill(g, 0, 0, W, H, ink);
  const foot =
    i === 4
      ? "兽人坐姿在 C、D 中提高。独立高度对照使用同一套原贴图。"
      : i === 7
        ? "家族大元帅采用摘盔胸像，以便观察眉骨、胡须和纹章。"
        : "原版参照采用游戏原始部件。C、D 来自同一张新母图。";
  banner(g, W, "0" + (i + 1) + "    /    " + sampleNames[i], foot, "1×     &     2×");
  for (let k = 0; k < 5; k++) {
    const x = 18 + k * 369;
    fill(g, x, 88, 360, 40, "#2b3530");
    label(g, k === 0 ? refs[i] : series[k], x + 180, 108, 18, k === 0 ? sub : brass, true, "center");
    g.drawImage(all.grass, x, 128, 360, 202);
    g.drawImage(sprite(i, k, 1), x + 28, 128);
  }
  for (let j = 0; j < 2; j++)
    for (let t = 0; t < 3; t++) {
      const k = t === 0 ? 0 : t + 2 * j,
        x = 16 + t * 616,
        y = 342 + 453 * j;
      fill(g, x, y, 608, 41, "#29332f");
      label(g, k === 0 ? refs[i] : series[k], x + 18, y + 21, 18, k === 0 ? sub : brass, true);
      label(g, "2×", x + 588, y + 21, 18, paper, true, "right", "Georgia");
      tile(g, sprite(i, k, 2), x, y + 41, 2);
    }
  save(path.join(review, "units", "0" + (i + 1) + ".png"), c);
}
function heightStudy() {
  const W = 1264,
    H = 814,
    c = createCanvas(W, H),
    g = c.getContext("2d");
  fill(g, 0, 0, W, H, ink);
  banner(
    g,
    W,
    "兽人飞龙骑手    /    坐姿高度",
    "沿用同一套正式贴图，固定飞龙、鞍位和底座。头部、肩甲、上身与投枪一起上移。",
    "0     /     +14 px",
  );
  for (let n = 0; n < 2; n++) {
    const x = 20 + 616 * n;
    fill(g, x, 88, 608, 48, "#2b3530");
    label(g, n ? "上提 14 像素" : "原坐姿", x + 20, 112, 20, brass, true);
    label(g, "1×", x + 588, 112, 18, paper, true, "right", "Georgia");
    for (let j = 0; j < 2; j++) g.drawImage(all.grass, x + 304 * j, 136);
    g.drawImage(render(4, 1, 1, !!n), x + 152, 136);
    fill(g, x, 346, 608, 43, "#2b3530");
    label(g, n ? "上提 14 像素" : "原坐姿", x + 20, 368, 17, brass, true);
    label(g, "2×", x + 588, 368, 18, paper, true, "right", "Georgia");
    tile(g, render(4, 1, 2, !!n), x, 389, 2);
  }
  save(path.join(review, "02-orc-seat.png"), c);
}
function focus() {
  const W = 1256,
    H = 1032,
    c = createCanvas(W, H),
    g = c.getContext("2d");
  fill(g, 0, 0, W, H, ink);
  banner(
    g,
    W,
    "清晰度对照    /    贵族飞马骑士",
    "C、D 使用同一母图、同一显示尺寸。留意银翼盔的边线、枪尖和飞羽。",
    "2×",
  );
  for (let j = 0; j < 2; j++)
    for (let t = 0; t < 2; t++) {
      const k = t + 2 * j + 1,
        x = 16 + t * 616,
        y = 88 + 456 * j;
      fill(g, x, y, 608, 42, "#2b3530");
      label(g, series[k], x + 20, y + 21, 18, brass, true);
      tile(g, sprite(2, k, 2), x, y + 42, 2);
    }
  label(g, "静态预览     /     以原图 100% 显示比较", 20, H - 18, 14, sub);
  save(path.join(review, "03-pegasus.png"), c);
}
async function main() {
  fs.mkdirSync(path.join(review, "units"), { recursive: true });
  for (const name of Object.keys(rows)) await split(name);
  await loadSprites();
  heightStudy();
  overview();
  doubleOverview();
  focus();
  for (let i = 0; i < 8; i++) detail(i);
  if (fs.existsSync(path.join(__dirname, "viewer.html"))) await exportViewer();
  const hash = (p) => crypto.createHash("sha256").update(fs.readFileSync(p)).digest("hex");
  const fileList = fs.readdirSync(review, { recursive: true }).filter((k) => /\.(html|png)$/.test(k));
  const info = {
    method:
      "Static render from game atlases. C and D use independent Lanczos exports of the same master, not a game capture.",
    version: "c10986b3",
    density: [1, 1, 1, 1, 2],
    units: sampleNames,
    grade,
    layout,
    files: Object.fromEntries(fileList.map((k) => [k, hash(path.join(review, k))])),
    masters: Object.fromEntries(["ground", "air"].map((k) => [k, hash(m(k + ".png"))])),
  };
  fs.writeFileSync(path.join(review, "proof.json"), JSON.stringify(info, null, 2));
}
module.exports = {
  review,
  f,
  all,
  sampleNames,
  refs,
  rows,
  layout,
  save,
  isolate,
  split,
  render,
  loadSprites,
  ink,
  brass,
  sub,
  paper,
  fill,
  label,
  tile,
  banner,
  unitWidth,
  unitHeight,
};
if (require.main === module)
  main().catch((e) => {
    console.error(e);
    process.exitCode = 1;
  });
