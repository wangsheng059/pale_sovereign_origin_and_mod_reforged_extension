// Local samples only. Requires Node.js, @napi-rs/canvas, sharp and pngjs.
// Run python -B inventory.py, node prepare.cjs --extract, then node proof.cjs.
const fs = require("node:fs"),
  path = require("node:path"),
  cp = require("node:child_process");
const { createCanvas, loadImage } = require("@napi-rs/canvas");
const w = path.resolve(__dirname, "../../dist/field_study"),
  f = (k) => path.join(w, k);
const map = JSON.parse(fs.readFileSync(f("map.json")));
const layer = (n, x = 0, y = 0, s = 1, flip = false) => ({ n, x, y, s, flip });
const human = (x, y, a, h, hat, extra = [], s = 0.94) => [
  layer("bust_naked_body_01", x, y, s),
  layer(a, x, y, s),
  ...extra.map((n) => layer(n, x, y, s)),
  ...(/winged_helm|gryphon_helm|helmet_18|faction_helmet/.test(hat) ? [] : [layer(h, x, y)]),
  ...(hat ? [layer(hat, x, y)] : []),
];
const green = (kind, x, y, a, h, t, extra = [], s = 1) => [
  layer("bust_" + kind + "_body", x, y, s, true),
  layer("bust_" + kind + "_armor_" + a, x, y, s, true),
  ...extra.map((n) => layer(n, x, y, s, true)),
  layer("bust_" + kind + "_head_" + h, x, y, 1, true),
  layer("bust_" + kind + "_helmet_" + t, x, y, 1, true),
];
const mount = (id, s, rider, hands, plate = false) => {
  const m = (k) => layer("pale_mount_" + k + "_" + id, 0, 0, s),
    b = (k) => (plate ? [layer("pale_marmor_" + k + "_knight_barding", 0, 0, s)] : []);
  return [m("back"), m("saddle"), ...b("back"), ...rider, m("front"), ...b("front"), ...hands];
};
const gear = (n, x, y) => layer(n, x, y);
const kits = [
  mount("warhorse", 1, human(-2, 22, "bust_body_22", "bust_head_01", "bust_helmet_15"), [
    gear("shield_kite_01", -5, 9),
    gear("icon_sword_03", -15, 14),
  ]),
  mount(
    "knight_warhorse",
    1.032,
    human(-2, 23, "bust_body_38", "bust_head_17", "faction_helmet_01", ["surcoat_01"]),
    [gear("faction_shield_heater_01_01", -2, 20), gear("icon_warhammer_01", -17, 14)],
    true,
  ),
  mount(
    "royal_pegasus_air",
    1.016,
    human(-2, 24, "bust_rf_breastplate_01", "bust_head_17", "bust_noble_pegasus_winged_helm_02", [
      "surcoat_01",
      "pale_rider_noble_pegasus_knight_02",
    ]),
    [gear("faction_shield_heater_01_01", -3, 18), gear("icon_pale_war_lance", -24, 12)],
  ),
  mount(
    "royal_gryphon_air",
    1.024,
    human(-7, 23, "bust_rf_brigandine_harness_01", "bust_head_17", "bust_noble_gryphon_helm_03", [
      "surcoat_01",
      "pale_rider_noble_gryphon_knight_03",
    ]),
    [gear("faction_shield_kite_01_02", -5, 8), gear("icon_sword_03", -18, 16)],
  ),
  mount(
    "wyvern_tamed_air",
    1.04,
    green("orc_03", -10, 27, "01", "02", "04", ["pale_rider_orc_wyvern_rider_02"], 0.9),
    [gear("icon_wyvern_bone_javelin", -62, 8)],
  ),
  mount(
    "cave_bat_air",
    0.98,
    [
      ...green("goblin_01", -8, 20, "01", "01", "03", ["pale_rider_goblin_bat_rider_04"], 0.94),
      layer("pale_rider_goblin_bat_rider_mask_04", -8, 20, 1, true),
    ],
    [gear("icon_goblin_bow_01", -18, 12)],
  ),
  [layer("bust_fh_giant_spider_v0")],
  human(0, 0, "bust_fh_marshal_mail", "bust_fh_face_3", null, [], 1).slice(1),
];
const low = kits[4];
const raised = low.map((b) => (b.n.startsWith("pale_mount_") ? b : { ...b, y: b.y + 14 }));
const refs = [
  [
    ...human(0, 0, "bust_body_22", "bust_head_01", "bust_helmet_15", [], 1),
    gear("shield_kite_01", 0, -5),
    gear("icon_sword_03", -14, 0),
  ],
  [
    ...human(0, 0, "bust_body_38", "bust_head_17", "faction_helmet_01", ["surcoat_01"], 1),
    gear("faction_shield_heater_01_01", 0, 0),
    gear("icon_warhammer_01", -14, 0),
  ],
  [
    ...human(0, 0, "bust_body_87", "bust_head_17", "bust_helmet_30", [], 1),
    gear("faction_shield_heater_01_01", 0, 0),
    gear("icon_spear_03", -16, 0),
  ],
  [
    ...human(0, 0, "bust_body_38", "bust_head_13", "bust_helmet_18", [], 1),
    gear("faction_shield_kite_01_02", 0, 0),
    gear("icon_sword_03", -14, 0),
  ],
  [
    ...green("orc_03", 0, 0, "01", "02", "04"),
    gear("shield_orc_02", 0, 0),
    gear("icon_orc_weapon_02", -16, 0),
  ],
  [...green("goblin_01", 0, 0, "01", "01", "03"), gear("icon_goblin_bow_01", -15, 0)],
  ["legs_back", "body_01", "head_01", "legs_front"].map((n) => layer("bust_spider_" + n, 0, 0, 1, true)),
  [...human(0, 0, "bust_body_38", "bust_head_09", null, [], 1), layer("beard_grey_10")],
];
const bases = ["military", "military", "military", "military", "orcs", "goblins", "beasts", "military"].map(
  (n) => layer("bust_base_" + n),
);
const used = [...new Set([...kits.flat(), ...refs.flat(), ...bases].map((b) => b.n))];
const missing = used.filter((k) => !map[k]);
if (missing.length) throw Error(missing);
if (refs.flat().some((b) => map[b.n].src !== "base")) throw Error("non-vanilla reference");
fs.writeFileSync(f("used.json"), JSON.stringify(used));
if (process.argv.includes("--extract"))
  cp.execFileSync("python", ["-B", path.join(__dirname, "inventory.py")]);
const save = (c, k) => fs.writeFileSync(f(k + ".png"), c.toBuffer("image/png"));
const raw = {},
  all = {};
function draw(g, b, x0, y0) {
  const sp = raw[b.n],
    [l, r, d, t] = map[b.n].xy;
  const x = x0 + b.x + Math.round((b.flip ? -r : l) * b.s),
    y = y0 - b.y - Math.round(t * b.s);
  g.save();
  g.translate(x, y);
  if (b.flip) {
    g.translate(Math.round((r - l) * b.s), 0);
    g.scale(-1, 1);
  }
  g.drawImage(sp, 0, 0, Math.round((r - l) * b.s), Math.round((t - d) * b.s));
  g.restore();
}
const pack = (c, clip = 3) => {
  const pix = c.getContext("2d").getImageData(0, 0, c.width, c.height).data;
  let l = c.width,
    t = c.height,
    r = 0,
    b = 0;
  for (let j = 0; j < c.height; j++)
    for (let i = 0; i < c.width; i++)
      if (pix[(j * c.width + i) * 4 + 3] >= clip) {
        l = Math.min(i, l);
        r = Math.max(i, r);
        t = Math.min(t, j);
        b = Math.max(b, j);
      }
  const z = createCanvas(r - l + 1, b - t + 1);
  z.getContext("2d").drawImage(c, -l, -t);
  return { z, rect: [l - 160, t - 114, z.width, z.height] };
};
async function main() {
  for (const p of new Set(used.map((k) => f(map[k].src + "_" + path.basename(map[k].path))))) {
    const a = await loadImage(p);
    for (const k of used) {
      const m = map[k];
      if (f(m.src + "_" + path.basename(m.path)) !== p) continue;
      const [u, v, s, t] = m.uv.map((n, i) => Math.round(n * (i < 2 ? a.width : a.height))),
        c = createCanvas(v - u, t - s);
      const g = c.getContext("2d");
      g.translate(0, c.height);
      g.scale(1, -1);
      g.imageSmoothingEnabled = false;
      g.drawImage(a, -u, -s);
      raw[k] = c;
    }
  }
  for (const [tag, group] of [
    ["ref", refs],
    ["a", kits],
    ["foot", bases.map((b) => [b])],
  ]) {
    for (const [i, stack] of group.entries()) {
      const c = createCanvas(320, 210),
        g = c.getContext("2d");
      for (const b of stack) draw(g, b, 160, 114);
      const { z, rect } = pack(c);
      save(z, tag + i);
      all[tag + i] = { rect, stack };
      if (tag === "a") console.log(i, rect);
    }
  }
  const { z: lifted, rect: highRect } = (() => {
    const c = createCanvas(320, 210);
    for (const b of raised) draw(c.getContext("2d"), b, 160, 114);
    return pack(c);
  })();
  save(lifted, "raised");
  all.raised = { rect: highRect, stack: raised };
  fs.writeFileSync(f("layout.json"), JSON.stringify(all, null, 1));
  const sets = { highAir: [2, 3, 4, 5], ground: [0, 1, 6, 7], air: [2, 3, 4, 5], style: [0, 1, 4, 5, 6, 7] };
  for (const [name, ids] of Object.entries(sets)) {
    let a = name === "air" || name === "highAir",
      style = name === "style",
      cw = a ? 620 : 420,
      ch = 390,
      cols = style ? 3 : 2;
    const sheet = createCanvas(cw * cols, ch * 2),
      g = sheet.getContext("2d");
    for (const [j, i] of ids.entries()) {
      const u = await loadImage(
          f(name === "highAir" && i === 4 ? "raised.png" : (style ? "ref" : "a") + i + ".png"),
        ),
        s = Math.min((cw - 60) / u.width, (ch - 64) / u.height);
      const x = ((j % cols) + 0.5) * cw,
        y = (Math.floor(j / cols) + 0.5) * ch;
      g.drawImage(u, x - (u.width * s) / 2, y - (u.height * s) / 2, u.width * s, u.height * s);
    }
    save(sheet, name);
  }
}
main().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});
