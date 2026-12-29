// Run inventory.py, prepare.cjs --extract and size_catalog.py before this script.
// The archived first study must still be present for the baseline comparison.
// This proof reuses the original D exporter, source density, lighting and anchor coordinates.
const fs = require("node:fs"),
  path = require("node:path"),
  crypto = require("node:crypto"),
  assert = require("node:assert/strict");
const { createCanvas, loadImage } = require("@napi-rs/canvas"),
  sharp = require("sharp");
const {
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
} = require("./proof.cjs");
const dest = review + "第二轮",
  masterDir = path.join(__dirname, "masters_volume");
const recipe = JSON.parse(fs.readFileSync(path.join(masterDir, "registration.json")));
const baseRecipe = recipe;
const hashes = {},
  meta = {},
  frames = [],
  digest = (b) => crypto.createHash("sha256").update(b).digest("hex");
const head = ["原版参照", "D   上轮高清版", "E   画册参考版"];
const captions = [
  "锁甲、旧剑与鞍具",
  "头盔、罩袍与马面甲",
  "羽毛、马眼与枪尖",
  "铜盔、盾沿与喙",
  "保持高坐姿，延长龙颈并抬高龙头",
  "面具、耳缘与翼膜",
  "后腹部加高，比较头部与前足比例",
  "眉骨、眼袋、胡须与纹章",
];

// Linear dimensions come from a target projected body area proportional to SizeClass.
// Each pair of X landmarks measures the animal's torso, excluding its wings, tail and rider.
const sizeBook = JSON.parse(fs.readFileSync(f("sizes.json")));
function position(i, box, prior) {
  const [id, lo, hi, h, cx] = recipe.subjects[i];
  if (!id) return { reference: null, pose: prior.slice(), heading: "人物胸像" };
  const entry = sizeBook.mounts[id];
  const width = Math.round(recipe.bodyReference * Math.sqrt(entry.size / 7));
  const outW = Math.round((width * box.width) / (hi - lo));
  const pose = [Math.round(cx - outW / 2), prior[1] + prior[3] - h, outW, h];
  // The orc's original raised envelope stays fixed to safeguard the saddle reference.
  if (i === 4) assert.deepEqual(pose, prior);
  return {
    reference: { id, ...entry, atWidth: width, marks: [lo, hi], projected: ((hi - lo) * outW) / box.width },
    pose,
    heading: entry.name + "   ·   体型 " + entry.size,
  };
}
// Preview shader. Keep the alpha channel and ink edges; reduce high-frequency contrast
// within materials. A feathered window keeps the rider's metal and face more reflective.
const { PNG } = require("pngjs");
const clamp = (x) => Math.max(0, Math.min(1, x));
function displayPass(buf, i, recipe = baseRecipe) {
  const png = PNG.sync.read(buf),
    { width: w, height: h, data: d } = png,
    o = Buffer.from(d),
    window = recipe.riderWindows[i];
  const Y = (p) => 0.2126 * d[p] + 0.7152 * d[p + 1] + 0.0722 * d[p + 2];
  let sumBefore = 0,
    sumAfter = 0,
    px = 0;
  const weights = [1, 4, 6, 4, 1];
  for (let y = 0; y < h; y++)
    for (let x = 0; x < w; x++) {
      const p = 4 * (y * w + x);
      if (!d[p + 3]) continue;
      let r = 0;
      if (window) {
        const [cx, cy, rx, ry] = window;
        r = clamp((1.24 - Math.hypot((x / w - cx) / rx, (y / h - cy) / ry)) / 0.54);
      }
      const l = Y(p);
      let mean = 0,
        total = 0;
      for (let dy = -2; dy <= 2; dy++)
        for (let dx = -2; dx <= 2; dx++) {
          if (x + dx < 0 || y + dy < 0 || x + dx >= w || y + dy >= h) continue;
          const j = p + 4 * (dy * w + dx),
            v = Y(j);
          const a = d[j + 3] * weights[dx + 2] * weights[dy + 2] * Math.exp(-((v - l) ** 2) / (2 * 46 * 46));
          total += a;
          mean += v * a;
        }
      const strength = recipe.soften[i] * (1 - 0.53 * r);
      const lit = l + strength * (mean / total - l);
      const gain = recipe.exposure[i] + ((recipe.riderGain?.[i] ?? 0.965) - recipe.exposure[i]) * r;
      const intensity =
        lit * (1 - (1 - gain) * clamp((lit - 13) / 80)) -
        Math.max(0, lit - 170) * (1 - r) * (i === 7 ? 0.08 : 0.19);
      const chroma = (0.94 + 0.04 * r) * Math.min(1, intensity / Math.max(l, 1));
      for (let k = 0; k < 3; k++)
        o[p + k] = Math.round(255 * clamp((intensity + (d[p + k] - l) * chroma) / 255));
      if (d[p + 3] >= 240 && r < 0.1) {
        sumBefore += l;
        sumAfter += 0.2126 * o[p] + 0.7152 * o[p + 1] + 0.0722 * o[p + 2];
        px++;
      }
    }
  for (let p = 3; p < o.length; p += 4) assert.equal(o[p], d[p]);
  return {
    graded: PNG.sync.write({ ...png, data: o }),
    light: [+(sumBefore / px).toFixed(1), +(sumAfter / px).toFixed(1)],
  };
}

async function unpack() {
  for (const [key, ids] of Object.entries(rows)) {
    const filename = path.join(masterDir, key + ".png"),
      bytes = fs.readFileSync(filename);
    hashes[key] = digest(bytes);
    const {
      data,
      info: { width: W, height: H },
    } = await sharp(bytes).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
    const { column, splitY } = recipe[key];
    for (const [j, i] of ids.entries()) {
      let low = j >= 2,
        right = j % 2,
        mid = column[+low];
      const cell = [right ? mid : 0, low ? splitY : 0, right ? W : mid, low ? H : splitY];
      const crop = isolate(data, W, H, cell);
      const oldRect = layout[i === 4 ? "raised" : "a" + i].rect;
      const { reference, pose: original, heading } = position(i, crop, oldRect),
        rect = original.slice(),
        flying = recipe.flight.includes(i);
      if (flying) rect[1] += recipe.lower;
      const [x, y, w, h] = rect;
      assert(crop.width >= 2 * w && crop.height >= 2 * h, "Insufficient source resolution for " + i);
      const buffer = await sharp(bytes)
        .extract(crop)
        .resize(2 * w, 2 * h, { kernel: "lanczos3", fit: "fill" })
        .png()
        .toBuffer();
      const { graded, light } = displayPass(buffer, i),
        image = await loadImage(graded),
        raw = await loadImage(buffer);
      meta[i] = {
        name: sampleNames[i],
        sheet: key,
        crop,
        oldRect,
        rect,
        reference,
        heading,
        light,
        density: 2,
        texture: [image.width, image.height],
        sha256: digest(graded),
      };
      console.log(
        i,
        heading,
        light,
        rect,
        "aspect",
        Math.round((crop.width / crop.height / (w / h)) * 100) + "%",
      );
      const pair = [];
      for (const z of [1, 2]) {
        const a = render(i, 0, z),
          d = render(i, 4, z),
          e = render(i, 4, z, false, { image, rect });
        const plain = render(i, 4, z, false, { image: raw, rect });
        pair.push(
          flying
            ? [a, d, e, render(i, 4, z, false, { image, rect: original }), plain]
            : [a, d, e, null, plain],
        );
      }
      frames[i] = pair;
    }
  }
}
function comparePrior() {
  const earlier = JSON.parse(fs.readFileSync(path.join(review, "proof.json")));
  const page = fs.readFileSync(path.join(review, "index.html"));
  assert.equal(digest(page), earlier.files["index.html"]);
  const old = JSON.parse(page.toString().match(/const frames = (\[.*?\]),\s*names = /s)[1]);
  let count = 0;
  for (let i = 0; i < 8; i++)
    for (let j = 0; j < 2; j++)
      for (const k of [0, 1]) {
        const now = frames[i][j][k].toDataURL("image/png"),
          prev = old[i][j][k ? 4 : 0];
        assert.ok(now === prev, "Preceding plate differs at " + [i, j, k]);
        count++;
      }
  const { raised, a4 } = layout;
  raised.stack.forEach((item, j) =>
    assert.deepEqual(item, {
      ...a4.stack[j],
      y: a4.stack[j].y + (item.n.startsWith("pale_mount_") ? 0 : 14),
    }),
  );
  for (const i of recipe.flight) {
    const [x, y, w, h] = meta[i].rect;
    assert.equal(y + h, meta[i].oldRect[1] + meta[i].oldRect[3] + recipe.lower);
  }
  console.log(count, "previous PNG frames match exactly. Orc reference lift = 14.");
  return { matched: count, referenceSHA256: digest(page), orcLift: 14, flightLower: recipe.lower };
}
function sheets({ dest, head, captions, meta, frames, edition, overview }) {
  function titleStrip(g, w, y, s, first = head[0]) {
    for (let col = 0; col < 3; col++) {
      const left = 16 + (s * unitWidth + 8) * col,
        cw = s * unitWidth;
      fill(g, left, y, cw, 42, "#2a3531");
      label(
        g,
        col ? head[col] : first,
        left + cw / 2,
        y + 21,
        s === 1 ? 17 : 19,
        col === 0 ? sub : brass,
        true,
        "center",
      );
    }
  }
  function board(group, z, name) {
    const cw = unitWidth * z,
      h = unitHeight * z,
      W = cw * 3 + 48,
      pitch = h + 45,
      H = 136 + pitch * group.length + 42;
    const c = createCanvas(W, H),
      g = c.getContext("2d");
    fill(g, 0, 0, W, H, ink);
    banner(
      g,
      W,
      "战场单位画风    /    " + (z === 1 ? "正常尺寸" : "放大两倍"),
      overview,
      "STUDY  " + edition + "     /     " + z + "×",
    );
    titleStrip(g, W, 88, z);
    group.forEach((i, n) => {
      const y = 136 + pitch * n;
      fill(g, 16, y, W - 32, 37, "#202a26");
      label(g, "0" + (i + 1), 31, y + 18, 16, brass, true, "left", "Georgia");
      label(g, sampleNames[i], 65, y + 18, 17, paper, true);
      label(g, captions[i], W / 2, y + 18, 15, sub, false, "center");
      label(g, meta[i].heading, W - 28, y + 18, 15, sub, false, "right");
      frames[i][z - 1].slice(0, 3).forEach((sprite, k) => tile(g, sprite, 16 + (cw + 8) * k, y + 37, z));
    });
    label(g, "静态预览    /    请以原图 100% 查看像素细节", 20, H - 22, 14, sub);
    save(path.join(dest, name + ".png"), c);
  }
  function individual(i) {
    const W = 1872,
      H = 832,
      c = createCanvas(W, H),
      g = c.getContext("2d");
    fill(g, 0, 0, W, H, ink);
    banner(
      g,
      W,
      "0" + (i + 1) + "    /    " + sampleNames[i],
      meta[i].heading +
        "    /    " +
        captions[i] +
        (edition === "V"
          ? "。三列统一按 94% 显示。"
          : edition === "IV"
          ? "。F 与 G 采用同一底座和 94% 显示比例。"
          : i === 4 ? "。两版都使用上提 14 像素的兽人坐姿。" : "。两版采用相同纹理密度。"),
      "STUDY  " + edition + "    /    1×   +   2×",
    );
    titleStrip(g, W, 88, 2, refs[i]);
    for (let k = 0; k < 3; k++) {
      const x = 16 + 616 * k;
      for (let j = 0; j < 2; j++) g.drawImage(all.grass, x + j * 304, 130);
      g.drawImage(frames[i][0][k], x + 152, 130);
      fill(g, x, 340, 608, 40, "#2a3531");
      label(g, head[k], x + 16, 360, 17, k ? brass : sub, true);
      label(g, "2×", x + 590, 360, 17, paper, true, "right", "Georgia");
      tile(g, frames[i][1][k], x, 380, 2);
    }
    label(g, "静态预览    /    上排为正常尺寸，下排放大两倍。", 20, 807, 15, sub);
    save(path.join(dest, "units", "0" + (i + 1) + ".png"), c);
  }

  return { board, individual };
}
const { board, individual } = sheets({
  dest,
  head,
  captions,
  meta,
  frames,
  edition: "II",
  overview: "两版均使用双倍纹理。兽人保持上提 14 像素，E 版飞骑整体降低 6 像素。",
});
function elevation() {
  const W = 1256,
    H = 90 + 4 * 454 + 28,
    c = createCanvas(W, H),
    g = c.getContext("2d");
  fill(g, 0, 0, W, H, ink);
  banner(
    g,
    W,
    "飞行高度    /    固定底座",
    "同一套 E 版贴图。右列整体降低 6 个战场像素，放大两倍后相差 12 个图像像素。",
    "2×",
  );
  for (const [j, i] of recipe.flight.entries()) {
    const y = 90 + 454 * j;
    for (const [k, idx] of [3, 2].entries()) {
      const x = 16 + 616 * k;
      fill(g, x, y, 608, 42, "#29332f");
      label(g, sampleNames[i], x + 16, y + 21, 18, paper, true);
      label(g, k ? "降低 6 像素" : "原高度", x + 592, y + 21, 18, brass, true, "right");
      tile(g, frames[i][1][idx], x, y + 42, 2);
    }
  }
  save(path.join(dest, "03-flight.png"), c);
}

function sizes() {
  const c = createCanvas(1280, 922),
    g = c.getContext("2d");
  fill(g, 0, 0, 1280, 922, ink);
  banner(
    g,
    1280,
    "七种坐骑    /    体型档位",
    "以军马躯干宽度为参照，翼展、尾部和骑手不计入标尺。图中保留各自的底座与飞行高度。",
    "E     /     1×",
  );
  const order = [[5], [0, 1, 2, 6], [3, 4]];
  order.forEach((row, r) => {
    const v = meta[row[0]].reference,
      y = 88 + 265 * r;
    fill(g, 16, y, 1248, 37, "#29332f");
    label(g, "体型 " + v.size + "    /    " + ["中型", "大型", "巨型"][r], 32, y + 18, 17, brass, true);
    label(g, "躯干参考宽度  " + v.atWidth + " px", 1246, y + 18, 15, paper, false, "right");
    const left = (1280 - 312 * row.length) / 2;
    row.forEach((i, j) => {
      const x = left + 312 * j + 4;
      tile(g, frames[i][0][2], x, y + 37, 1);
      label(g, meta[i].reference.name, x + 152, y + 250, 15, paper, true, "center");
    });
  });
  label(g, "体型取自正式包。像素换算用于本轮打样。", 20, 902, 14, sub);
  save(path.join(dest, "04-sizes.png"), c);
}
function lighting() {
  const W = 1256,
    H = 90 + 4 * 454 + 28,
    c = createCanvas(W, H),
    g = c.getContext("2d");
  fill(g, 0, 0, W, H, ink);
  banner(
    g,
    W,
    "坐骑反光与锐度    /    同图对照",
    "保持体型、位置与纹理尺寸相同。右列降低亮斑和细纹对比，骑手区域减弱处理。",
    "E     /     2×",
  );
  for (const [j, i] of recipe.flight.entries()) {
    const y = 90 + 454 * j;
    for (const [k, idx] of [4, 2].entries()) {
      const x = 16 + 616 * k;
      fill(g, x, y, 608, 42, "#29332f");
      label(g, sampleNames[i], x + 16, y + 21, 18, paper, true);
      label(g, k ? "E   调整后" : "调整前", x + 592, y + 21, 18, brass, true, "right");
      tile(g, frames[i][1][idx], x, y + 42, 2);
    }
  }
  save(path.join(dest, "05-light.png"), c);
}

async function main() {
  fs.mkdirSync(path.join(dest, "units"), { recursive: true });
  for (const name of Object.keys(rows)) await split(name);
  await loadSprites();
  await unpack();
  const checks = comparePrior();
  fs.copyFileSync(f("sizes.json"), path.join(dest, "sizes.json"));
  elevation();
  sizes();
  lighting();
  const roster = Array.from({ length: 8 }, (_, i) => i);
  board(roster, 1, "01-normal");
  board(roster, 2, "02-double");
  for (let i of roster) individual(i);
  if (fs.existsSync(path.join(__dirname, "weathered.html"))) {
    const data = frames.map((s) => s.map((row) => row.map((c) => c?.toDataURL("image/png"))));
    const grass = createCanvas(unitWidth, unitHeight);
    grass.getContext("2d").drawImage(all.grass, 0, 0);
    const styles = fs
      .readFileSync(path.join(__dirname, "viewer.html"), "utf8")
      .match(/<style>([\s\S]*?)<\/style>/)[1];
    const page = fs
      .readFileSync(path.join(__dirname, "weathered.html"), "utf8")
      .replace("/*SHARED_STYLES*/", styles)
      .replace("__SIZES__", JSON.stringify(roster.map((i) => meta[i].reference?.size || null)))
      .replace("__GRASS__", grass.toDataURL("image/png"))
      .replace("__DATA__", JSON.stringify(data));
    fs.writeFileSync(path.join(dest, "index.html"), page);
  }
  const outputs = fs.readdirSync(dest, { recursive: true }).filter((n) => /\.(png|html)$/.test(n));
  fs.writeFileSync(
    path.join(dest, "proof.json"),
    JSON.stringify(
      {
        type: "Static preview, no game changes",
        checks,
        masters: hashes,
        units: meta,
        files: Object.fromEntries(outputs.map((k) => [k, digest(fs.readFileSync(path.join(dest, k)))])),
      },
      null,
      2,
    ),
  );
}
module.exports = { sheets, displayPass };
if (require.main === module)
  main().catch((e) => {
    console.error(e);
    process.exitCode = 1;
  });
