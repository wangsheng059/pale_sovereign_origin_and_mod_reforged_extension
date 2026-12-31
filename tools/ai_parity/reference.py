"""Build the stage 4 reference with the same action observer as the new policy.

This only writes inside the Rust target tree. All instrumentation reads the
already chosen action. Never feed observed labels or future outcomes to Rust.
"""
import io
import shutil
import subprocess
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ENGINE = ROOT / "tools/headless_bb_rs"
SOURCE = ENGINE / "target/ai_reference"
REV = "33c0cc3bb5d05d56034deb7d68d5ec013c69d04e"
MARKS = [
    ("policy/special.rs", "b.actors[uid].ap -= w_ap;\n    b.actors[uid].spend_skill_fat(w_fat);",
     'a.find_skill_slot_idx(SSID_RF_WAIL),"actives.rf_wail",ti as i16,t.tile'),
    ("policy/necromancy.rs", "b.consume_corpse(cu);",
     'b.actors[uid].find_skill_slot_idx(SSID_FLESH_REFORGE),"actives.bgp_necro_flesh_reforge",ti as i16,b.actors[ti].tile'),
    ("policy/necromancy.rs", "b.actors[uid].ap -= inf_ap;",
     'b.actors[uid].find_skill_slot_idx(SSID_NECRO_INFUSION),"actives.bgp_necro_infusion",ti as i16,b.actors[ti].tile'),
    ("policy/necromancy.rs", "b.actors[uid].ap -= ps_ap;",
     'eff_slot,if is_skel {"actives.pale_summon_skeleton"} else {"actives.pale_summon_zombie"},-1,st'),
    ("policy/execution.rs", "b.actors[uid].ap -= ss_ap;",
     'None,"actives.split_shield",ti as i16,b.actors[ti].tile'),
    ("policy/execution.rs", "b.actors[uid].ap -= sw_ap;\n                b.actors[uid].spend_skill_fat(fc);\n                b.actors[uid].used_skill = 1;\n                b.actors[uid].effects |= EFF_SHIELDWALL;",
     'None,"actives.shieldwall",uid as i16,b.actors[uid].tile'),
    ("policy/execution.rs", "b.actors[uid].let_go_of_net();",
     'None,"actives.throw_net",ti as i16,b.actors[ti].tile'),
    ("policy/control.rs", "let saved_sw = b.actors[ti].effects & EFF_SHIELDWALL;",
     'None,"actives.rf_hook_shield",ti as i16,b.actors[ti].tile'),
    ("policy/control.rs", "b.actors[uid].ap -= bf_ap;",
     'None,"actives.break_free",uid as i16,b.actors[uid].tile'),
    ("policy/necromancy.rs", "if !b.actors[uid].is_chief() {\n        b.actors[uid].ap -= ap_c;\n        b.actors[uid].pay_action_fatigue(fc);\n        b.actors[uid].used_skill = 1;\n        possess(b, uid, ti);",
     'pos_slot_opt,"actives.possess_undead",ti as i16,b.actors[ti].tile'),
    ("policy/enemy/humans/greenskins.rs", "whipped(&mut b.actors[goblin]);",
     'None,"actives.goblin_whip",goblin as i16,b.actors[goblin].tile'),
    ("policy/enemy/humans/greenskins.rs", "take_root(b, uid, target);",
     'None,"actives.root",target as i16,b.actors[target].tile'),
    ("policy/enemy/humans/greenskins.rs", "b.swarm(target);",
     'None,"actives.insects",target as i16,b.actors[target].tile'),
    ("combat/dread.rs", "let side = b.actors[uid].side;\n    for t in 0..b.n_actors {\n        let foe = &b.actors[t];\n        if foe.side == side || !can_be_scared(foe) || b.map.tile_dist(center, foe.tile) > 1 {",
     'None,"actives.horror",b.occ_actor[center as usize],center'),
    ("combat/dread.rs", "uc_cloud::spawn(b, center, MIASMA_ROUNDS, -1);",
     'None,"actives.miasma",b.occ_actor[center as usize],center'),
    ("policy/necromancy.rs", "rise_from_corpse(b, uid, rt, is_bgp);",
     'b.actors[uid].find_skill_slot_idx(SSID_RAISE_UNDEAD),if is_bgp {"actives.bgp_necro_raise"} else {"actives.raise_undead"},-1,rt'),
    ("policy/flight.rs", "b.actors[uid].flight.marked_target_uid = (ti as i8).max(-1);",
     'None,"actives.pale_eagle_mark",ti as i16,b.actors[ti].tile'),
    ("policy/flight.rs", "b.actors[uid].mount.fat = (b.actors[uid].mount.fat + 14).min(b.actors[uid].mount.fat_max);",
     'None,if variant==2 {"actives.pale_mount_wyvern_spit"}else{"actives.pale_mount_vulture_ember"},ti as i16,b.actors[ti].tile'),
    ("combat/flight.rs", "b.actors[uid].flight.breath_cd = 2;",
     'None,"actives.pale_mount_bone_dragon_breath",b.occ_actor[target_tile as usize],target_tile'),
    ("policy/flight.rs", "b.actors[uid].flight.scavenge_left = b.actors[uid].flight.scavenge_left.saturating_sub(1);",
     'None,"actives.pale_vulture_scavenge",-1,ct as i16'),
]


def replace(where, needle, update):
    path = SOURCE / "src" / where
    old = path.read_text(encoding="utf-8")
    if old.count(needle) != 1:
        raise ValueError(f"Expected one observation site in {path}: {needle}")
    path.write_text(old.replace(needle, update), encoding="utf-8", newline="\n")


def prepare():
    data = subprocess.check_output(["git", "archive", "--format=zip", REV + ":tools/headless_bb_rs",
                                    "src", "Cargo.toml", "build.rs"], cwd=ROOT)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        archive.extractall(SOURCE)
    shutil.copyfile(ENGINE / "Cargo.lock", SOURCE / "Cargo.lock")
    (SOURCE / "examples").mkdir(exist_ok=True)
    for example in ("ai_decisions.rs", "ai_sequences.rs"):
        shutil.copyfile(ENGINE / "examples" / example, SOURCE / "examples" / example)
    for file, needle, receipt in MARKS:
        mark = '#[cfg(feature="decision-trace")]\ncrate::policy::observation::mark(b,uid,' + receipt + ');\n'
        replace(file, needle, mark + needle)
    replace("combat/charge.rs", 'else {"actives.pale_mounted_charge"}',
            'else if b.actors[uid].is_solo_flyer() {"actives.pale_beast_charge"} else {"actives.pale_mounted_charge"}')
    replace("policy/enemy/archers.rs", "p.is_aimed = true;",
            'p.is_aimed = true;\n#[cfg(feature="decision-trace")] { p.source_slot = Some(i); }')
    print("Reference ready", REV)


if __name__ == "__main__":
    prepare()
    subprocess.run(["cargo", "build", "--offline", "--locked", "--no-default-features",
                    "--features", "decision-trace", "--example", "ai_decisions", "--example", "ai_sequences"], check=True, cwd=SOURCE)
