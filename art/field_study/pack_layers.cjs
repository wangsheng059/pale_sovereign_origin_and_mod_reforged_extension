// Battle Brothers v17: right-facing art, two texture pixels per world pixel.
// Input (x,y) is the top-left of an upright PNG in double-density, Y-up coordinates.
const fs = require("node:fs");
const path = require("node:path");
const assert = require("node:assert/strict");
const { PNG } = require("pngjs");

const bleed = 2,
  pad = 2 * bleed;

function sdbm(name) {
  let h = 0n;
  for (const byte of Buffer.from(name, "ascii")) h = BigInt.asUintN(64, h * 65599n + BigInt(byte));
  return h;
}

function bounds({ name, buffer, x, y }) {
  assert(typeof name === "string" && /^[a-zA-Z0-9_-]+$/.test(name), "Invalid brush name");
  assert(Number.isInteger(x) && Number.isInteger(y), "Expected double-density integer offsets: " + name);
  const img = PNG.sync.read(buffer),
    { data, width, height } = img;
  let l = width,
    t = height,
    r = 0,
    b = 0,
    count = 0;
  const mean = [0, 0, 0, 0];
  for (let j = 0; j < height; j++)
    for (let i = 0; i < width; i++) {
      const k = (j * width + i) * 4;
      if (!data[k + 3]) continue;
      l = Math.min(l, i);
      t = Math.min(t, j);
      r = Math.max(r, i + 1);
      b = Math.max(b, j + 1);
      if (data[k + 3] > 20) {
        for (let c = 0; c < 4; c++) mean[c] += data[k + c];
        count++;
      }
    }
  assert(r > l && b > t, "Empty layer: " + name);
  // Snap outwards in actor space. Even an odd original offset retains its exact registration.
  const x0 = Math.floor((x + l) / 2),
    x1 = Math.ceil((x + r) / 2);
  const y0 = Math.floor((y - b) / 2),
    y1 = Math.ceil((y - t) / 2);
  return {
    name,
    img,
    xy: [x0, x1, y0, y1],
    left: x0 * 2 - x,
    top: y - y1 * 2,
    w: (x1 - x0) * 2,
    h: (y1 - y0) * 2,
    rgba: count ? mean.map((v) => Math.floor(v / count)) : [90, 75, 65, 255],
  };
}

function layout(items) {
  const sorted = items.slice().sort((a, b) => b.h - a.h || b.w - a.w);
  let w = 256,
    h = 256;
  while (w <= 4096 && h <= 4096) {
    let x = pad,
      y = pad,
      row = 0;
    const fits = sorted.every((s) => {
      if (x + s.w + pad > w) {
        x = pad;
        y += row + pad;
        row = 0;
      }
      if (x + s.w + pad > w || y + s.h + pad > h) return false;
      s.px = x;
      s.py = h - y - s.h; // GL origin is at the bottom left.
      row = Math.max(row, s.h);
      x += s.w + pad;
      return true;
    });
    if (fits) return [w, h];
    if (w <= h) w *= 2;
    else h *= 2;
  }
  throw Error("Layer atlas exceeds 4096 pixels");
}

function copyLayer(atlas, s) {
  const { data, width, height } = s.img;
  const stride = atlas.width,
    out = atlas.data;
  const ix = (u, v) => (s.py + s.h - 1 - v) * stride + s.px + u;
  const marked = new Set();
  let edge = [];
  for (let v = 0; v < s.h; v++)
    for (let u = 0; u < s.w; u++) {
      const i = s.left + u,
        j = s.top + v;
      if (i < 0 || i >= width || j < 0 || j >= height) continue;
      const k = 4 * (j * width + i),
        a = data[k + 3];
      if (!a) continue;
      const p = ix(u, v);
      out.writeUInt32LE(data.readUInt32LE(k), 4 * p);
      if (
        !i ||
        !j ||
        i === width - 1 ||
        j === height - 1 ||
        !data[k - 1] ||
        !data[k + 7] ||
        !data[k + 3 - 4 * width] ||
        !data[k + 3 + 4 * width]
      )
        edge.push(p);
    }
  // Extend only invisible RGB, including around internal holes, to protect bilinear filtering.
  const neighbours = [-1, 1, -stride, stride, -stride - 1, -stride + 1, stride - 1, stride + 1];
  for (let step = 0; step < bleed; step++) {
    const more = [];
    for (const p of edge)
      for (const delta of neighbours) {
        const q = p + delta;
        if (out[4 * q + 3] || marked.has(q)) continue;
        out.writeUInt32LE(out.readUInt32LE(4 * p) & 0xffffff, 4 * q);
        marked.add(q);
        more.push(q);
      }
    edge = more;
  }
}

function encode(items, w, h, sheet) {
  const head = Buffer.alloc(8 + sheet.length + 26);
  head.writeUInt32LE(0xbaadfaad);
  head.writeUInt16LE(17, 4);
  head.writeUInt16LE(sheet.length, 6);
  head.write(sheet, 8, "ascii");
  const tab = head.subarray(8 + sheet.length);
  tab.writeUInt16LE(w);
  tab.writeUInt16LE(h, 2);
  tab.set([1, 0, 1, 1], 4);
  tab.writeUInt32LE(1, 8);
  tab.writeUInt32LE(1, 12);
  tab.writeUInt32LE(items.length, 16);
  tab.writeUInt32LE(1000, 22);
  const chunks = [head];
  for (const { name, px, py, w: sw, h: sh, xy, rgba } of items) {
    const file = name + ".png",
      record = Buffer.alloc(10 + name.length + 55 + 2 + file.length + 35);
    record.writeBigUInt64LE(sdbm(name));
    record.writeUInt16LE(name.length, 8);
    record.write(name, 10, "ascii");
    const body = record.subarray(10 + name.length);
    body.writeBigUInt64LE(0xbf795ef4d3fe85c5n);
    body.writeInt32LE(304, 8);
    body.writeInt32LE(202, 12);
    const mid = body.subarray(16, 55);
    mid.writeInt16LE(35, 2);
    mid[5] = 100;
    mid.set(rgba, 29);
    mid.writeFloatLE(2, 33);
    mid.writeUInt16LE(1, 37);
    body.writeUInt16LE(file.length, 55);
    body.write(file, 57, "ascii");
    const uv = [px / w, (px + sw) / w, py / h, (py + sh) / h];
    [...uv, ...xy].forEach((v, j) => body.writeFloatLE(v, 57 + file.length + j * 4));
    chunks.push(record);
  }
  return Buffer.concat(chunks);
}

// Decode both written files. Check registration and the actual alpha and visible colors
// against each input in upright order; ignore RGB only where the source is transparent.
function verify(files, items, sheet, brush) {
  const raw = fs.readFileSync(files.binary);
  const { data, width: w, height: h } = PNG.sync.read(fs.readFileSync(files.atlas));
  let pos = 0;
  const take = (n) => {
    const start = pos;
    pos += n;
    return start;
  };
  const text = () => {
    const n = raw.readUInt16LE(take(2)),
      start = take(n);
    return raw.toString("ascii", start, start + n);
  };
  assert.equal(raw.readUInt32LE(take(4)), 0xbaadfaad);
  assert.equal(raw.readUInt16LE(take(2)), 17);
  assert.equal(text(), sheet);
  assert.equal(raw.readUInt16LE(take(2)), w);
  assert.equal(raw.readUInt16LE(take(2)), h);
  take(12);
  assert.equal(raw.readUInt32LE(take(4)), items.length);
  take(6);
  const entries = Object.create(null),
    rects = [];
  for (const s of items) {
    const hash = raw.readBigUInt64LE(take(8)),
      name = text();
    assert.equal(name, s.name);
    assert.equal(hash, sdbm(name));
    assert.equal(raw.readBigUInt64LE(take(8)), 0xbf795ef4d3fe85c5n);
    assert.equal(raw.readInt32LE(take(4)), 304);
    assert.equal(raw.readInt32LE(take(4)), 202);
    take(37);
    assert.equal(raw.readUInt16LE(take(2)), 1);
    assert.equal(text(), name + ".png");
    const values = Array.from({ length: 8 }, () => raw.readFloatLE(take(4)));
    const xy = values.slice(4),
      uv = values.slice(0, 4);
    assert.deepEqual(xy, s.xy);
    assert.equal(raw.readUIntLE(take(3), 3), 0);
    const [l, r, b, t] = uv.map((v, j) => v * (j < 2 ? w : h));
    assert(l >= bleed && b >= bleed && r <= w - bleed && t <= h - bleed && r - l === s.w && t - b === s.h);
    for (const q of rects)
      assert(r + pad <= q.l || l >= q.r + pad || b >= q.t + pad || t + pad <= q.b, "Atlas overlap: " + name);
    rects.push({ l, r, b, t });
    for (let j = 0; j < s.h; j++)
      for (let i = 0; i < s.w; i++) {
        const x = i + s.left,
          y = j + s.top,
          src = 4 * (y * s.img.width + x),
          dst = 4 * ((t - 1 - j) * w + l + i);
        const a = x < 0 || y < 0 || x >= s.img.width || y >= s.img.height ? 0 : s.img.data[src + 3];
        if (data[dst + 3] !== a || (a && data.readUInt32LE(dst) !== s.img.data.readUInt32LE(src)))
          throw Error("Atlas pixel mismatch: " + name + " at " + i + "," + j);
      }
    entries[name] = { xy, uv };
  }
  assert.equal(pos, raw.length);
  return { brush, sheet, atlas_wh: [w, h], sprite_count: items.length, entries };
}

function pack(layers, outDir, stem = "pale_study_h") {
  assert(/^[a-z0-9_]+$/.test(stem));
  const sheet = "gfx/" + stem + ".png", brush = stem + ".brush";
  assert(
    layers.length && new Set(layers.map((s) => s.name)).size === layers.length,
    "Empty or duplicate layers",
  );
  const items = layers.map(bounds).sort((a, b) => (a.name < b.name ? -1 : a.name > b.name ? 1 : 0));
  const [w, h] = layout(items),
    atlas = new PNG({ width: w, height: h, fill: true });
  for (const item of items) copyLayer(atlas, item);
  const files = { binary: path.join(outDir, "brushes", brush), atlas: path.join(outDir, sheet) };
  for (const file of Object.values(files)) fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(files.binary, encode(items, w, h, sheet));
  fs.writeFileSync(files.atlas, PNG.sync.write(atlas));
  return verify(files, items, sheet, brush);
}

module.exports = { pack };
