// Run the shipped Coherent draft and selection functions with a minimal panel.
"use strict";
const fs = require("fs");
const path = require("path");
const vm = require("vm");
const assert = require("assert").strict;
const js = "integration/pale_sovereign/ui/mods/pale_mounts.js";
const raw = fs.readFileSync(process.argv[2] || path.join(__dirname, "../..", js), "utf8");
const ctx = { WorldEventScreen: function () {}, Path: { GFX: "" }, $: { extend: Object.assign } };
vm.runInNewContext(raw.split("P.PaleMountsExt =")[0] +
  "P.expose = {model:model, payload:payload, dirty:dirty, giveArmor:giveArmor, giveMount:giveMount, changes:changes, armorPicks:armorPicks, mountPicks:mountPicks}; }());", ctx);
const screen = new ctx.WorldEventScreen(), f = screen.expose;
screen.drawPalePicks = (ui, label, list) => { ui.options = list; };
screen.fillPaleMountsCard = (ui, data) => { ui.card = data; };
const rec = (uid, armor = "") => ({
  uid, name: uid, mountID:"bone_warhorse", tier:2, dur:50, durMax:50,
  armorID:armor ? "mail" : "", armorUID:armor, armorName:armor, armorMax:75, armorVal:41
});
function model(parked) {
  const who = {name:"尸妖王", coffinKey:"k", canRide:true, rides:!parked,
    boundMount:parked ? null : rec("lich","iron"), parkedMount:parked ? rec("lich","iron") : null,
    rideChecks:{lich:{ok:true}}, originalMountLocked:!parked};
  const ui = {snapshot:{coffins:[who], brothers:[], stashMounts:[rec("free")],
    stashArmors:[{uid:"bone",armorID:"bone",name:"骸骨马甲",maxVal:65,val:37}],
    armorCatalog:{bone:{traits:[],families:["horse"],minTier:2,undeadOnly:true},mail:{traits:[],families:["horse"],minTier:2}},
    mountCatalog:{bone_warhorse:{family:"horse",undead:true,tier:2}}, families:[],epoch:10},
    draft:{bros:{},coffins:{},stash:{},gear:{}}};
  ui.now = ui.m = f.model(ui,ui.draft);
  return ui;
}
const refresh = ui => {ui.m = f.model(ui,ui.draft);return f.payload(ui);};
for (const parked of [false,true]) {
  const ui = model(parked);
  screen.drawPaleArmor(ui, "bone");
  const pick = ui.options.find(row => row.id === "lich");
  assert.ok(pick && !pick.block, "armor-first must list the actual steed");
  pick.go();
  let tx = refresh(ui);
  assert.equal(ui.m.armorOf.lich,"bone");
  assert.equal(tx.StashMounts.length,0);
  assert.equal(tx.Coffins[0].ArmorUID,"bone");
  assert.equal(tx.Coffins[0].Slot,parked?"lich":"active");
  assert.ok(f.dirty(ui));
  assert.ok(f.changes(ui).length);
  if (parked) {
    const activate=f.mountPicks(ui,ui.m.byKey["cof:k"]).find(r=>r.id==="lich");
    assert.ok(activate && !activate.block);
    activate.go();
    tx=refresh(ui);
    assert.equal(ui.m.fit["cof:k"].armor,"bone");
    assert.ok(tx.Coffins.some(e=>e.Action==="activate_lich"));
    assert.ok(tx.Coffins.some(e=>e.ArmorUID==="bone" && e.TargetUID==="lich"));
  }
  f.giveArmor(ui,"lich","iron"); refresh(ui);
  f.giveArmor(ui,"free","iron"); tx=refresh(ui);
  assert.equal(ui.m.armorOf.lich,"");
  assert.equal(ui.m.armorOf.free,"iron");
  assert.equal(tx.StashMounts.length,1);
  assert.ok(tx.Coffins.some(e=>e.ArmorUID==="" && e.TargetUID==="lich"));
  f.giveArmor(ui,"lich","iron"); tx=refresh(ui);
  assert.equal(tx.StashMounts.length,0);
  if (!parked) assert.ok(!f.dirty(ui));
}
console.log("Active and parked armor-first, mount-first, activation, transfer and undo passed");
