//! Gen 88 Round 6 regressions:
//! - Live `unleash_companion` -> zero phantom `actives.unleash_wardog` fallback
//! - All 9 Round 6 perks in `"perks"` array + raw->packed `skSlots` index remapping (`skBaseAp`/`skWep`/`cmbMask`/`offTrMask`)
//! - #87 `actives.rf_zombie_orc_bite`
//! - #88 `actives.rf_heavy_cleave` & `actives.rf_great_cleave`
//! - #89 `perk.rf_fresh_and_furious`
//! - #90 `perk.rf_offhand_training` & `effects.rf_trip_artist`
//! - #91 `perk.rf_deep_cuts`
//! - #92 `perk.rf_strength_in_numbers`
//! - #93 `perk.rf_retribution`
//! - #94 `perk.rf_leverage`
//! - #95 `perk.rf_wear_them_down` & `effects.rf_worn_down`
//! - #96 `perk.rf_mauler`
//! - #97 `perk.rf_dismantle` & `effects.rf_dismantled`
//! - #98 Command Link `Count >= 7` (`shareFatigue` & `try_command_link_share_death`)

use crate::combat::*;
use crate::policy::*;
use crate::search::{F_CAND, F_ENT};
use crate::state::*;
use serde_json::{json, Value};

fn base_actor(id: i32, side: i32, x: i32, y: i32) -> Value {
    json!({
        "id": id, "side": side, "fac": side + 1, "x": x, "y": y,
        "hp": 120, "hpMax": 120,
        "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0,
        "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
        "msk": 95, "rsk": 75, "mdef": 0, "rdef": 0, "init": 100, "brav": 70,
        "dMin": 40, "dMax": 40, "armM": 1.0, "dirM": 0.25,
        "mor": 3, "pAp": 4, "pFat": 10, "pMaxR": 1, "turnDone": 0
    })
}

fn scene_json(actors: Vec<Value>) -> String {
    json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0,
        "rootId": actors[0]["id"].clone(),
        "tiles": [],
        "tq": actors.iter().map(|a| a["id"].clone()).collect::<Vec<_>>(),
        "actors": actors
    })
    .to_string()
}

fn parse_with_maps(actors: Vec<Value>, seed: u64) -> (FlatBattleState, usize, Vec<LiveActorSkillMap>) {
    parse_live_public_json_with_skill_maps(&scene_json(actors), seed).expect("parse Round 6 scene")
}

#[test]
fn test_r6_unleash_companion_no_wardog_fallback() {
    // 1. Live actor with usable `actives.unleash_companion` -> candidate generated & resolves to exact `actives.unleash_companion`
    let mut a0 = base_actor(10, 0, 5, 6);
    a0["canUnlPet"] = json!(true);
    a0["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
        ["actives.unleash_companion", 3, 15, 1, 1, 0, 8, 100, 0, 0, 0]
    ]);
    // Engaged at dist 1 so Plan A/B surround-assist unleash window is legitimately open.
    let e0 = base_actor(20, 1, 6, 6);
    let (st1, ruid1, maps1) = parse_with_maps(vec![a0.clone(), e0.clone()], 6001);
    let cands1 = generate_candidates_unpruned_rs(&st1, ruid1);
    let pet_c1 = cands1.iter().find(|c| c.kind == UNLEASH_PET_KIND).expect("usable unleash_companion candidate");
    assert_eq!(
        maps1[ruid1].resolve_selected_skill_id(&st1.actors[ruid1], pet_c1),
        "actives.unleash_companion"
    );

    // 2. After companion is already unleashed: `skSlots` has NO usable pet skill, even if stale `canUnlPet: true` was sent!
    let mut a_spent = base_actor(10, 0, 5, 6);
    a_spent["canUnlPet"] = json!(true);
    a_spent["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
        ["actives.unleash_companion", 3, 15, 1, 1, 0, 0, 100, 0, 0, 0]
    ]);
    let (st2, ruid2, maps2) = parse_with_maps(vec![a_spent, e0.clone()], 6002);
    assert_eq!(st2.actors[ruid2].flags2 & FL2_HAS_UNLEASH_PET, 0, "stale canUnlPet must be stripped when skSlots has no usable pet");
    let cands2 = generate_candidates_unpruned_rs(&st2, ruid2);
    assert!(
        cands2.iter().all(|c| c.kind != UNLEASH_PET_KIND),
        "spent unleash_companion must generate 0 UNLEASH_PET candidates"
    );
    // Even if `resolve_selected_skill_id` is invoked directly on a synthetic kind=71 candidate, it MUST return "" (never unleash_wardog)!
    let dummy_pet = CandidateAction { kind: UNLEASH_PET_KIND, slot_idx: -1, target_uid: -1, dest_tile: 0, prio_q: 0 };
    assert_eq!(
        maps2[ruid2].resolve_selected_skill_id(&st2.actors[ruid2], &dummy_pet),
        "",
        "must NEVER fall back to actives.unleash_wardog when no live usable pet skill exists"
    );

    // 3. No pet skill in `skSlots` at all + stale `canUnlPet: true` -> 0 candidates & empty resolved ID
    let mut a_absent = base_actor(10, 0, 5, 6);
    a_absent["canUnlPet"] = json!(true);
    a_absent["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131]
    ]);
    let (st3, ruid3, maps3) = parse_with_maps(vec![a_absent, e0], 6003);
    assert!(generate_candidates_unpruned_rs(&st3, ruid3).iter().all(|c| c.kind != UNLEASH_PET_KIND));
    assert_eq!(maps3[ruid3].resolve_selected_skill_id(&st3.actors[ruid3], &dummy_pet), "");
}

#[test]
fn test_r6_perks_array_all_9_recognized_and_slot_remap() {
    assert_eq!(F_ENT, 68);
    assert_eq!(F_CAND, 36);
    assert_eq!(std::mem::size_of::<SkillSlot>(), 12);
    assert_eq!(std::mem::size_of::<BagWeaponSlot>(), 16);
    assert_eq!(GEN88_PROTOCOL_VERSION, "gen88.round6.v1");

    let mut a0 = base_actor(10, 0, 5, 6);
    a0["perks"] = json!([
        "perk.rf_fresh_and_furious",
        "perk.rf_offhand_training",
        "perk.rf_deep_cuts",
        "perk.rf_strength_in_numbers",
        "perk.rf_retribution",
        "perk.rf_leverage",
        "perk.rf_wear_them_down",
        "perk.rf_mauler",
        "perk.rf_dismantle"
    ]);
    a0["hasCmb"] = json!(true);
    a0["cmbAct"] = json!(true);
    // Row 0 is an unmapped non-attack active skill (`SSID_NONE`) so packed slot 0 comes from raw row 1,
    // and packed slot 1 comes from raw row 2! Verify `skBaseAp`, `skWep`, `cmbMask`, `offTrMask` remap cleanly.
    a0["skSlots"] = json!([
        ["actives.companions_tame", 4, 0, 1, 1, 0, 8, 100, 0, 0, 0],
        ["actives.throw_net", 0, 15, 1, 2, 0, 8, 100, 0, 0, 0],
        ["actives.chop", 3, 12, 1, 1, 0, 9, 100, 0, 25, 131]
    ]);
    a0["skBaseAp"] = json!([4, 4, 4]);
    a0["skWep"] = json!([0, 4, 1]);
    a0["offTrMask"] = json!(1 << 1); // raw row 1 (`throw_net`)
    a0["cmbMask"] = json!(1 << 2);   // raw row 2 (`chop`)
    let e0 = base_actor(20, 1, 6, 6);
    let (st, ruid, _) = parse_with_maps(vec![a0, e0], 6004);
    let a = &st.actors[ruid];
    let want_perks = PERK2_FRESH_AND_FURIOUS
        | PERK2_OFFHAND_TRAINING
        | PERK2_DEEP_CUTS
        | PERK2_STRENGTH_IN_NUMBERS
        | PERK2_RETRIBUTION
        | PERK2_LEVERAGE
        | PERK2_WEAR_THEM_DOWN
        | PERK2_MAULER
        | PERK2_DISMANTLE;
    assert_eq!(a.perks2 & want_perks, want_perks, "all 9 Round 6 perks must be parsed from `perks` array");
    assert_ne!(a.effects2 & EFF2_TRIP_ARTIST, 0, "perk.rf_offhand_training must grant EFF2_TRIP_ARTIST");

    let net_idx = a.find_skill_slot_idx(SSID_THROW_NET).expect("throw_net slot");
    let chop_idx = a.find_skill_slot_idx(SSID_PRIMARY_MELEE).expect("chop slot");
    assert_eq!(net_idx, 0, "row 0 unmapped skill must be skipped so throw_net packs into slot 0");
    assert_eq!(chop_idx, 1, "chop must pack into slot 1");
    assert_eq!(a.slot_base_ap[net_idx], 4);
    assert_eq!(a.slot_wep_meta[net_idx] & SWEP_OFFHAND_ITEM, SWEP_OFFHAND_ITEM);
    assert_eq!(a.slot_wep_meta[chop_idx] & SWEP_AXE, SWEP_AXE);
    assert_ne!(a.root_offhand_train_disc_mask & (1u32 << net_idx), 0, "offTrMask must remap raw row 1 -> packed slot 0");
    assert_ne!(a.root_combo_disc_mask & (1u32 << chop_idx), 0, "cmbMask must remap raw row 2 -> packed slot 1");
}

#[test]
fn test_r6_87_zombie_orc_bite() {
    // Disarmed orc zombie with high-damage weapon metadata (`dMin=100, dMax=120, wepHead=50, wepDirAdd=40, hasDuel=true`):
    // `actives.rf_zombie_orc_bite` must ignore weapon stats, use independent 25..=50 dmg, 0.7 arm, 0.3 dir (no Duelist/wepDirAdd),
    // +15 head chance (stripping wepHead), and remain usable while disarmed!
    let mut a0 = base_actor(10, 0, 5, 6);
    a0["isDis"] = json!(true);
    a0["hasDuel"] = json!(true);
    a0["dMin"] = json!(100);
    a0["dMax"] = json!(120);
    a0["armM"] = json!(2.0);
    a0["dirM"] = json!(0.80);
    a0["wepHead"] = json!(50);
    a0["wepDirAdd"] = json!(40);
    a0["msk"] = json!(150);
    a0["skSlots"] = json!([
        ["actives.rf_zombie_orc_bite", 4, 5, 1, 1, 0, 9, 100, 0, 30, 1]
    ]);
    let mut e0 = base_actor(20, 1, 6, 6);
    e0["hp"] = json!(500);
    e0["hpMax"] = json!(500);
    e0["bArm"] = json!(200);
    e0["bArmMax"] = json!(200);
    e0["hArm"] = json!(200);
    e0["hArmMax"] = json!(200);

    let (base_st, ruid, _) = parse_with_maps(vec![a0, e0], 6087);
    let cands = generate_candidates_unpruned_rs(&base_st, ruid);
    assert!(
        cands.iter().any(|c| c.kind == 10 && c.target_uid == 1),
        "rf_zombie_orc_bite must remain legal even while disarmed"
    );

    let prof = AttackProfile::secondary_of(&base_st.actors[ruid]).expect("bite secondary profile");
    assert!(prof.is_zombie_orc_bite);
    assert!((prof.arm_mult - 0.70).abs() < 1e-4);
    assert!((prof.dir_mult - 0.30).abs() < 1e-4);

    let mut head_hits = 0usize;
    let mut total_hits = 0usize;
    for sd in 1u64..=300 {
        let mut st = base_st.fast_clone(608700 + sd);
        let pre_b = st.actors[1].body_arm;
        let pre_h = st.actors[1].head_arm;
        let pre_hp = st.actors[1].hp;
        if execute_attack(&mut st, 0, 1, &prof) {
            let arm_dmg = (pre_b - st.actors[1].body_arm) + (pre_h - st.actors[1].head_arm);
            let hp_dmg = pre_hp - st.actors[1].hp;
            if arm_dmg == 0 && hp_dmg == 0 {
                continue; // 5% natural miss
            }
            total_hits += 1;
            if pre_h > st.actors[1].head_arm {
                head_hits += 1;
            }
            // Independent base 25..=50 * 0.70 armor = 17..=35 armor dmg (NEVER weapon 100..120 * 2.0 = 200+!)
            assert!(arm_dmg >= 17 && arm_dmg <= 36, "unexpected armor dmg {arm_dmg} (should be 25..50 * 0.7)");
            // Direct mult 0.30 on 25..50 with 200 armor -> hp_dmg must be small (<= 18, never Duelist/wepDirAdd 80+!)
            assert!(hp_dmg <= 18, "unexpected direct hp dmg {hp_dmg} (Duelist/wepDirAdd leaked!)");
        }
    }
    assert!(total_hits >= 250);
    // Head chance should be ~25% + 15% = 40% (NOT 25% + 50% + 15% = 90%!)
    let head_rate = (head_hits as f32) / (total_hits as f32);
    assert!(
        head_rate > 0.28 && head_rate < 0.55,
        "head hit rate {head_rate:.3} should reflect ~40% (+15 bite only, stripping +50 weapon head)"
    );
}

#[test]
fn test_r6_88_heavy_and_great_cleave() {
    // 1. `rf_great_cleave`: flat +20..+20 damage on 20-60 weapon (even when legacy dmgPct=150 was baked!)
    let mut a0 = base_actor(10, 0, 5, 6);
    a0["dMin"] = json!(20);
    a0["dMax"] = json!(60);
    a0["wepM"] = json!(2); // Cleaver
    a0["msk"] = json!(150);
    a0["skSlots"] = json!([
        ["actives.rf_great_cleave", 4, 15, 1, 1, 0, 9, 150, 0, 25, 131]
    ]);
    let mut e0 = base_actor(20, 1, 6, 6);
    e0["hp"] = json!(400);
    e0["hpMax"] = json!(400);

    let (base_st, ruid, _) = parse_with_maps(vec![a0.clone(), e0.clone()], 6088);
    let slot = base_st.actors[ruid].find_skill_slot(SSID_RF_GREAT_CLEAVE).expect("great cleave dedicated slot");
    let prof = AttackProfile::primary_of(&base_st.actors[ruid]);
    assert!(prof.is_great_cleave);
    assert!((prof.dmg_mult - 1.0).abs() < 1e-4, "baked 150% ratio on 20-60 weapon must unbake to 1.0x + flat +20");
    let _ = slot;

    let mut min_body = i16::MAX;
    let mut max_body = 0i16;
    let mut saw_bleed2 = false;
    for sd in 1u64..=200 {
        let mut st = base_st.fast_clone(608800 + sd);
        let pre_hp = st.actors[1].hp;
        if execute_attack(&mut st, 0, 1, &prof) {
            let dmg = pre_hp - st.actors[1].hp;
            if dmg == 0 { continue; } // skip 5% natural miss
            if dmg <= 80 {
                min_body = min_body.min(dmg);
                max_body = max_body.max(dmg);
            }
            if st.actors[1].bleed_stacks == 2 {
                saw_bleed2 = true;
            }
            assert_eq!(st.actors[1].bleed_stacks, 2, "without Cleaver Mastery, rf_great_cleave must apply 2 bleed stacks");
        }
    }
    assert!(min_body >= 40 && max_body <= 80, "body dmg range [{min_body}, {max_body}] must match 40..=80 (20..60 + 20)");
    assert!(saw_bleed2);

    // 2. With Cleaver Mastery: `rf_heavy_cleave` applies 3 bleed stacks!
    let mut a_m = a0;
    a_m["perks"] = json!(["perk.mastery.cleaver"]);
    a_m["skSlots"] = json!([
        ["actives.rf_heavy_cleave", 4, 15, 1, 1, 0, 9, 100, 0, 25, 131]
    ]);
    let (base_m, _, _) = parse_with_maps(vec![a_m, e0], 6089);
    let prof_m = AttackProfile::primary_of(&base_m.actors[0]);
    assert!(prof_m.is_heavy_cleave);
    let mut landed_m = false;
    for sd in 1u64..=20 {
        let mut st_m = base_m.fast_clone(608900 + sd);
        let pre = st_m.actors[1].hp;
        if execute_attack(&mut st_m, 0, 1, &prof_m) && st_m.actors[1].hp < pre {
            assert_eq!(st_m.actors[1].bleed_stacks, 3, "with Cleaver Mastery, rf_heavy_cleave must apply 3 bleed stacks");
            landed_m = true;
            break;
        }
    }
    assert!(landed_m);
}

#[test]
fn test_r6_89_fresh_and_furious() {
    let mut a0 = base_actor(10, 0, 5, 6);
    a0["hasFaF"] = json!(true);
    a0["canRec"] = json!(true);
    a0["fat"] = json!(20);
    a0["fatMax"] = json!(100);
    a0["msk"] = json!(150);
    a0["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
        ["actives.recover", 9, 0, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    let mut e0 = base_actor(20, 1, 6, 6);
    e0["hp"] = json!(500);
    e0["hpMax"] = json!(500);
    let (mut st, _, _) = parse_with_maps(vec![a0, e0], 6089);

    // Turn start with 20/100 fat (after 15 rec -> 5/100 < 30%): FaF active!
    assert!(on_actor_turn_start(&mut st, 0));
    assert_eq!(st.actors[0].faf_spent, 0);
    assert_eq!(st.actors[0].faf_req_recover, 0);
    assert_eq!(st.actors[0].ap, 9);

    // 0-AP skill must NOT consume FaF!
    on_non_free_skill_executed(&mut st, 0, 0, false, false, false, false, false);
    assert_eq!(st.actors[0].faf_spent, 0, "0-AP skill must not consume Fresh & Furious");

    // 1st 4-AP attack: 9 - 4 + floor(4*0.5)=2 -> 7 AP, faf_spent becomes 1
    let prof = AttackProfile::primary_of(&st.actors[0]);
    let _ = execute_attack(&mut st, 0, 1, &prof);
    assert_eq!(st.actors[0].ap, 7, "1st 4-AP attack must refund +2 AP (9 -> 7)");
    assert_eq!(st.actors[0].faf_spent, 1);

    // 2nd 4-AP attack: 7 - 4 -> 3 AP (no second refund!)
    let _ = execute_attack(&mut st, 0, 1, &prof);
    assert_eq!(st.actors[0].ap, 3, "2nd 4-AP attack must NOT refund AP (7 -> 3)");

    // Next turn with post-recovery fatigue = 29/100 (29% < 30%) -> stays enabled
    st.actors[0].fat = 44; // 44 - 15 = 29
    st.actors[0].faf_req_recover = 0;
    assert!(on_actor_turn_start(&mut st, 0));
    assert_eq!(st.actors[0].faf_req_recover, 0, "29% post-recovery fatigue must remain enabled");

    // Wait must consume FaF for the remainder of the turn
    wait_actor_turn(&mut st, 0);
    assert_eq!(st.actors[0].faf_spent, 1, "Wait must mark Fresh & Furious spent");

    // Next turn with post-recovery fatigue = 30/100 (30% >= 30%) -> sets faf_req_recover=1
    st.actors[0].fat = 45; // 45 - 15 = 30
    st.actors[0].wait_spent = 0;
    assert!(on_actor_turn_start(&mut st, 0));
    assert_eq!(st.actors[0].faf_req_recover, 1, "30% post-recovery fatigue must disable FaF until Recover");

    // Dropping below 30% on a later turn WITHOUT Recover must NOT clear faf_req_recover!
    st.actors[0].fat = 10;
    assert!(on_actor_turn_start(&mut st, 0));
    assert_eq!(st.actors[0].faf_req_recover, 1, "dropping below 30% without Recover must keep FaF disabled");

    // Executing Recover clears faf_req_recover=0 and sets faf_spent=1 for current turn
    st.actors[0].fat = 40;
    st.actors[0].ap = 9;
    assert!(execute_recover(&mut st.actors[0]));
    assert_eq!(st.actors[0].faf_req_recover, 0, "Recover must clear faf_req_recover");
    assert_eq!(st.actors[0].faf_spent, 1, "Recover must mark faf_spent=1 on the recover turn");
}

#[test]
fn test_r6_90_offhand_training_and_trip_artist() {
    // 1. Light offhand (`offStam = -9 > -10`): 0 AP on offhand skill; `offStam = -10`: normal 4 AP!
    let mut a_light = base_actor(10, 0, 5, 6);
    a_light["hasOffTr"] = json!(true);
    a_light["hasSh"] = json!(true);
    a_light["offStam"] = json!(-9);
    a_light["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
        ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    a_light["skBaseAp"] = json!([4, 4]);
    a_light["skWep"] = json!([0, 4]);

    let mut a_heavy = a_light.clone();
    a_heavy["offStam"] = json!(-10);

    let e0 = base_actor(20, 1, 6, 6);
    let (st_l, _, _) = parse_with_maps(vec![a_light, e0.clone()], 6090);
    let (mut st_h, _, _) = parse_with_maps(vec![a_heavy, e0.clone()], 6091);

    assert_eq!(st_l.actors[0].slot_ap_fat(SSID_SHIELDWALL, 4, 20).0, 0, "offStam=-9 (> -10) must zero offhand AP");
    assert_eq!(st_h.actors[0].slot_ap_fat(SSID_SHIELDWALL, 4, 20).0, 4, "offStam=-10 must NOT zero offhand AP");

    // Using ANY non-free offhand skill on own turn flips offhand_train_spent=1 even when offStam == -10!
    st_h.active_uid = 0;
    consume_offhand_training_if_active(&mut st_h, 0);
    assert_eq!(st_h.actors[0].offhand_train_spent, 1, "using offhand skill even at offStam=-10 must consume offhand training");

    // Light bag net (`bagNetLight: true`) gets 0 AP throw pricing (total AP = equip cost only, e.g., 4 AP instead of 8 AP)
    let mut a_bag = base_actor(10, 0, 5, 6);
    a_bag["hasOffTr"] = json!(true);
    a_bag["bagNet"] = json!(true);
    a_bag["bagNetLight"] = json!(true);
    a_bag["ap"] = json!(4);
    a_bag["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131]]);
    let (st_bag, _, _) = parse_with_maps(vec![a_bag, e0.clone()], 6092);
    let cands_bag = generate_candidates_unpruned_rs(&st_bag, 0);
    assert!(
        cands_bag.iter().any(|c| c.kind == 6 && c.target_uid == 1),
        "light bag net with unspent Offhand Training must be affordable at 4 AP (4 equip + 0 throw)"
    );

    // 2. Trip Artist: melee Reach delta (`4 - wepReach`), NOT throw-net range, and staggers on first adjacent melee hit while holding net
    let mut a_trip = base_actor(10, 0, 5, 6);
    a_trip["hasOffTr"] = json!(true);
    a_trip["offNet"] = json!(true);
    a_trip["canNet"] = json!(true);
    a_trip["wepReach"] = json!(2);
    a_trip["reach"] = json!(4); // live reach includes +2 Trip Artist bonus
    a_trip["msk"] = json!(150);
    a_trip["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
        ["actives.throw_net", 0, 15, 1, 2, 0, 8, 100, 0, 0, 0]
    ]);
    let mut e_trip = base_actor(20, 1, 6, 6);
    e_trip["hp"] = json!(300);
    e_trip["hpMax"] = json!(300);
    let (mut st_tr, _, _) = parse_with_maps(vec![a_trip, e_trip], 6093);
    assert_eq!(st_tr.actors[0].effective_reach(0), 4, "Trip Artist with net active must keep Reach 4");
    let prof_tr = AttackProfile::primary_of(&st_tr.actors[0]);
    assert!(execute_attack(&mut st_tr, 0, 1, &prof_tr));
    assert_ne!(st_tr.actors[1].effects & EFF_STAGGERED, 0, "Trip Artist must stagger target on first adjacent melee hit");
    assert_eq!(st_tr.actors[0].trip_artist_spent, 1, "Trip Artist must mark spent after proc");
    // Once net is gone (`SK_THROW_NET` & `FL2_HAS_OFFHAND_NET` cleared), effective Reach drops by `4 - wep_reach = 2` (4 -> 2)!
    st_tr.actors[0].skills &= !SK_THROW_NET;
    st_tr.actors[0].flags2 &= !FL2_HAS_OFFHAND_NET;
    assert_eq!(st_tr.actors[0].effective_reach(0), 2, "losing throw_net must unbake Trip Artist melee Reach bonus");
}

#[test]
fn test_r6_91_deep_cuts() {
    let mut a0 = base_actor(10, 0, 5, 6);
    a0["hasDCut"] = json!(true);
    a0["wepM"] = json!(16); // Sword (cutting)
    a0["dMin"] = json!(25);
    a0["dMax"] = json!(25);
    a0["msk"] = json!(150);
    a0["ap"] = json!(12);
    a0["apMax"] = json!(12);
    a0["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131]
    ]);
    // 1000-HP enemy -> 25 dmg is 2.5% HP (zero normal injury), isolating +1 Deep Cuts bleed
    let mut e0 = base_actor(20, 1, 6, 6);
    e0["hp"] = json!(1000);
    e0["hpMax"] = json!(1000);
    let mut e1 = base_actor(21, 1, 5, 7);
    e1["hp"] = json!(1000);
    e1["hpMax"] = json!(1000);

    let (mut st, _, _) = parse_with_maps(vec![a0, e0, e1], 6091);
    st.active_uid = 0;
    let prof = AttackProfile::primary_of(&st.actors[0]);

    // 1st cutting hit primes target 1 (no Deep Cuts bleed yet)
    assert!(execute_attack(&mut st, 0, 1, &prof));
    assert_eq!(st.actors[0].deep_cuts_target_uid, 1);
    assert_eq!(st.actors[1].bleed_stacks, 0, "1st hit only primes Deep Cuts");

    // 2nd consecutive cutting hit on same target -> +1 bleed
    assert!(execute_attack(&mut st, 0, 1, &prof));
    assert_eq!(st.actors[1].bleed_stacks, 1, "2nd consecutive cutting hit must apply +1 bleed");

    // Switching target resets priming to new target 2 (no bleed on 1st hit against target 2)
    assert!(execute_attack(&mut st, 0, 2, &prof));
    assert_eq!(st.actors[0].deep_cuts_target_uid, 2);
    assert_eq!(st.actors[2].bleed_stacks, 0, "switching target must reset Deep Cuts priming");

    // Moving resets priming to -1
    let empty_nb = st.map.neighbors[st.actors[0].tile as usize]
        .iter()
        .copied()
        .find(|&t| t >= 0 && st.occ_actor[t as usize] < 0)
        .unwrap();
    st.actors[0].ap = 9;
    assert!(move_actor_opts(&mut st, 0, empty_nb, 2, 4, 1, true), "no blow in passing stops him");
    assert_eq!(st.actors[0].deep_cuts_target_uid, -1, "movement must clear Deep Cuts target");

    // Wait / turn end also clears priming
    st.actors[0].deep_cuts_target_uid = 1;
    wait_actor_turn(&mut st, 0);
    assert_eq!(st.actors[0].deep_cuts_target_uid, -1, "Wait must clear Deep Cuts target");
}

#[test]
fn test_r6_92_strength_in_numbers() {
    // Actor 0 at (5,6) surrounded by 3 true hex-adjacent allies at (5,5), (6,6), (6,7) and 1 adjacent enemy at (4,6)
    let mut a0 = base_actor(10, 0, 5, 6);
    a0["hasSiN"] = json!(true);
    a0["sinAdj"] = json!(3);
    a0["msk"] = json!(86);  // base 80 + 3*2
    a0["rsk"] = json!(56);
    a0["mdef"] = json!(26);
    a0["rdef"] = json!(16);
    a0["brav"] = json!(75); // base 60 + 3*5
    let ally1 = base_actor(11, 0, 5, 5);
    let ally2 = base_actor(12, 0, 6, 6);
    let ally3 = base_actor(13, 0, 6, 7);
    let enemy = base_actor(20, 1, 4, 6);

    let (mut st, _, _) = parse_with_maps(vec![a0, ally1, ally2, ally3, enemy], 6092);
    assert_eq!(st.sin_stat_delta(0), 0, "at root with 3 adjacent allies == sinAdj(3), delta must be 0");
    assert!((st.actor_effective_bravery(0) - 75.0).abs() < 0.1);
    let hc_before = calc_hitchance(&st, 0, 4, &AttackProfile::primary_of(&st.actors[0]));

    // Move ally3 at (6,7) away (dist 2 from enemy (4,6) -> zero surround change; now 2 adjacent allies -> delta = -1 -> -2 MSk/RSk/MDef/RDef, -5 Bravery)
    let far_tile = (1 * st.map.width + 1) as i16;
    let old_t = st.actors[3].tile;
    st.occ_actor[old_t as usize] = -1;
    st.actors[3].tile = far_tile;
    st.occ_actor[far_tile as usize] = 3;

    assert_eq!(st.sin_stat_delta(0), -1, "1 ally stepping away must produce -1 SiN delta (enemy must NOT count)");
    assert!((st.actor_effective_bravery(0) - 70.0).abs() < 0.1, "Bravery must drop by -5");
    let hc_after = calc_hitchance(&st, 0, 4, &AttackProfile::primary_of(&st.actors[0]));
    assert_eq!(hc_after, hc_before - 2, "MSk must drop by -2 when 1 adjacent ally steps away");
}

#[test]
fn test_r6_93_retribution() {
    // Actor 0 has `perk.rf_retribution` (`retrSt: 0`), gets hit by enemy 1 (multi-hit same skill -> 1 stack)
    // and enemy 2 (new skill -> 2 stacks = +50% outgoing dmg).
    let mut a0 = base_actor(10, 0, 5, 6);
    a0["hasRetr"] = json!(true);
    a0["hp"] = json!(500);
    a0["hpMax"] = json!(500);
    a0["dMin"] = json!(40);
    a0["dMax"] = json!(40);
    a0["msk"] = json!(150);
    a0["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131]
    ]);
    let mut e1 = base_actor(20, 1, 6, 6);
    e1["hp"] = json!(400);
    e1["hpMax"] = json!(400);
    e1["dMin"] = json!(10);
    e1["dMax"] = json!(10);
    e1["msk"] = json!(150);
    let mut e2 = base_actor(21, 1, 5, 7);
    e2["hp"] = json!(400);
    e2["hpMax"] = json!(400);
    e2["dMin"] = json!(10);
    e2["dMax"] = json!(10);
    e2["msk"] = json!(150);

    let (mut st, _, _) = parse_with_maps(vec![a0, e1, e2], 6093);
    // Enemy 1 hits twice in the SAME skill execution (cascade/later_hit) -> deduped to 1 stack!
    let mut p_e1 = AttackProfile::primary_of(&st.actors[1]);
    p_e1.later_hit = false;
    assert!(execute_attack(&mut st, 1, 0, &p_e1));
    assert_eq!(st.actors[0].retribution_stacks, 1);
    p_e1.later_hit = true;
    assert!(execute_attack(&mut st, 1, 0, &p_e1));
    assert_eq!(st.actors[0].retribution_stacks, 1, "same skill_exec_seq multi-hit must stay at 1 Retribution stack");

    // Enemy 2 hits in a new skill execution -> 2 stacks (+50% dmg)!
    let p_e2 = AttackProfile::primary_of(&st.actors[2]);
    assert!(execute_attack(&mut st, 2, 0, &p_e2));
    assert_eq!(st.actors[0].retribution_stacks, 2, "2nd hostile skill must raise Retribution to 2 stacks");

    // Multi-target AoE with `defer_aoe_retrib_clear = true`: BOTH hits get +50% (40 -> 60 body or 90 head), then clear!
    let mut p_aoe = AttackProfile::primary_of(&st.actors[0]);
    p_aoe.defer_aoe_retrib_clear = true;
    let pre1 = st.actors[1].hp;
    let pre2 = st.actors[2].hp;
    assert!(execute_attack(&mut st, 0, 1, &p_aoe));
    assert_eq!(st.actors[0].retribution_stacks, 2, "deferred AoE must retain Retribution stacks across all AoE targets");
    assert!(execute_attack(&mut st, 0, 2, &p_aoe));
    st.actors[0].retribution_stacks = 0;
    let d1 = pre1 - st.actors[1].hp;
    let d2 = pre2 - st.actors[2].hp;
    assert!(d1 >= 58, "AoE target 1 must receive +50% Retribution bonus (got {d1})");
    assert!(d2 >= 58, "AoE target 2 must receive +50% Retribution bonus (got {d2})");

    // Miss must ALSO clear Retribution stacks!
    st.actors[0].ap = 9;
    st.actors[0].fat = 0;
    st.actors[0].retribution_stacks = 3;
    st.actors[0].msk = -100;
    st.actors[1].mdef = 100;
    let p_miss = AttackProfile::primary_of(&st.actors[0]);
    let mut verified_miss = false;
    for sd in 1u64..=50 {
        let mut s_m = st.fast_clone(609350 + sd);
        let pre_e = s_m.actors[1].hp;
        if execute_attack(&mut s_m, 0, 1, &p_miss) && s_m.actors[1].hp == pre_e {
            assert_eq!(s_m.actors[0].retribution_stacks, 0, "miss must clear Retribution stacks");
            verified_miss = true;
            break;
        }
    }
    assert!(verified_miss, "must observe at least one executed miss to verify Retribution clear");

    // Live baked `retrSt: 2` (`root_retrib_stacks == 2`, dMin/dMax already 60 = 40*1.5) must NOT double-count!
    let mut a_live = base_actor(10, 0, 5, 6);
    a_live["hasRetr"] = json!(true);
    a_live["retrSt"] = json!(2);
    a_live["dMin"] = json!(60);
    a_live["dMax"] = json!(60);
    a_live["msk"] = json!(150);
    let mut e_live = base_actor(20, 1, 6, 6);
    e_live["hp"] = json!(500);
    e_live["hpMax"] = json!(500);
    let (mut st_l, _, _) = parse_with_maps(vec![a_live, e_live], 6094);
    assert_eq!(st_l.actors[0].root_retrib_stacks, 2);
    let p_l = AttackProfile::primary_of(&st_l.actors[0]);
    let pre_hp = st_l.actors[1].hp;
    assert!(execute_attack(&mut st_l, 0, 1, &p_l));
    let dmg_first = pre_hp - st_l.actors[1].hp;
    // 60 body or 90 head (NEVER 60 * 1.5 = 90 body / 135 head!)
    assert!(dmg_first == 60 || dmg_first == 90, "live retrSt=2 must not double-count (got {dmg_first})");
    assert_eq!(st_l.actors[0].retribution_stacks, 0);
    // Subsequent hit unbakes down to 60 / 1.5 = 40 body (or 60 head)
    let pre_hp2 = st_l.actors[1].hp;
    assert!(execute_attack(&mut st_l, 0, 1, &p_l));
    let dmg_second = pre_hp2 - st_l.actors[1].hp;
    assert!(dmg_second == 40 || dmg_second == 60, "after Retribution clears, live baked damage must unbake to 40/60 (got {dmg_second})");
}

#[test]
fn test_r6_94_leverage() {
    let mut a0 = base_actor(10, 0, 5, 6);
    a0["hasLev"] = json!(true);
    a0["is2H"] = json!(true);
    a0["wepRMax"] = json!(2);
    a0["pMaxR"] = json!(2);
    a0["skSlots"] = json!([
        ["actives.impale", 5, 15, 1, 2, 0, 9, 100, 0, 30, 137]
    ]);
    let e_adj = base_actor(20, 1, 6, 6); // dist 1
    let e_d2 = base_actor(21, 1, 7, 6);  // dist 2

    let (mut st, _, _) = parse_with_maps(vec![a0, e_adj, e_d2], 6094);
    let prof = AttackProfile::primary_of(&st.actors[0]);
    assert!(!leverage_applies(&st, 0, 1, &prof), "Leverage must NOT apply at dist == 1");
    assert!(leverage_applies(&st, 0, 2, &prof), "Leverage MUST apply at dist == 2 with 2H wepRMax==2");

    // Disarmed disables Leverage unless `levForce` is set
    st.actors[0].disarm_turns = 1;
    assert!(!leverage_applies(&st, 0, 2, &prof), "Disarmed must disable normal Leverage");
    st.actors[0].effects2 |= EFF2_LEVERAGE_FORCED;
    assert!(leverage_applies(&st, 0, 2, &prof), "levForce must override weapon/disarm check at dist == 2");
}

#[test]
fn test_r6_95_wear_them_down_and_worn_down() {
    let mut a0 = base_actor(10, 0, 5, 6);
    a0["hasWtD"] = json!(true);
    a0["msk"] = json!(150);
    let mut e0 = base_actor(20, 1, 6, 6);
    e0["hp"] = json!(300);
    e0["hpMax"] = json!(300);
    e0["init"] = json!(100);
    e0["skSlots"] = json!([
        ["actives.slash", 4, 20, 1, 1, 0, 9, 100, 0, 25, 131]
    ]);

    let (mut st, _, _) = parse_with_maps(vec![a0, e0], 6095);
    // Offensive melee hit applies EFF2_WORN_DOWN
    let p_atk = AttackProfile::primary_of(&st.actors[0]);
    assert!(execute_attack(&mut st, 0, 1, &p_atk));
    assert_ne!(st.actors[1].effects2 & EFF2_WORN_DOWN, 0, "Wear Them Down melee hit must apply Worn Down");

    // Worn Down: 0.9x effective init (reset hit-fatigue to 0 so 100 -> 90 cleanly) & 1.1x fatigue cost
    st.actors[1].fat = 0;
    assert!((st.actors[1].effective_initiative() - 90.0).abs() < 0.5, "Worn Down must apply 0.9x initiative (100 -> 90)");
    let fat_cost = st.actors[1].slot_ap_fat(SSID_PRIMARY_MELEE, 4, 20).1;
    assert_eq!(fat_cost, 22, "Worn Down must apply 1.1x fatigue cost (20 -> 22)");

    // Defensive reroll chance: 20% * count across 9 statuses (Worn Down + Dazed = 2 -> 40%)
    st.actors[1].effects |= EFF_DAZED;
    assert_eq!(wear_them_down_reroll_chance(&st.actors[1], &st.actors[0]), 40);
    // Without Wear Them Down perk on defender -> 0%
    assert_eq!(wear_them_down_reroll_chance(&st.actors[0], &st.actors[1]), 0);

    // Clears at afflicted target's turn end
    st.actors[1].is_turn_done = 1;
    on_actor_turn_end(&mut st, 1);
    assert_eq!(st.actors[1].effects2 & EFF2_WORN_DOWN, 0, "Worn Down must clear at target turn end");
}

#[test]
fn test_r6_96_mauler() {
    let mut a0 = base_actor(10, 0, 5, 6);
    a0["hasMaul"] = json!(true);
    a0["wepM"] = json!(2); // Cleaver
    a0["dMin"] = json!(15);
    a0["dMax"] = json!(15);
    a0["msk"] = json!(150);
    a0["skSlots"] = json!([
        ["actives.cleave", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131]
    ]);
    a0["skWep"] = json!([2]); // SWEP_CLEAVER

    // 1000-HP enemy (15 dmg is 1.5% HP, cannot trigger normal injury) with `cutInj = 0x55` (5 head, 5 body)
    let mut e_two = base_actor(20, 1, 6, 6);
    e_two["hp"] = json!(1000);
    e_two["hpMax"] = json!(1000);
    e_two["bleedSt"] = json!(2);
    e_two["cutInj"] = json!(0x55);

    let mut e_three = e_two.clone();
    e_three["bleedSt"] = json!(3);

    // Pre-hit bleed == 2 (becomes 3+ AFTER hit): must NEVER trigger Mauler injury across 100 seeds!
    let (base_two, _, _) = parse_with_maps(vec![a0.clone(), e_two], 6096);
    let prof = AttackProfile::primary_of(&base_two.actors[0]);
    let mut landed_two = 0usize;
    for sd in 1u64..=100 {
        let mut st = base_two.fast_clone(609600 + sd);
        let pre = st.actors[1].hp;
        assert!(execute_attack(&mut st, 0, 1, &prof));
        assert_eq!(st.actors[1].injury_count, 0, "pre-hit bleed==2 must NEVER proc Mauler injury");
        if st.actors[1].hp < pre {
            landed_two += 1;
            assert!(st.actors[1].bleed_stacks >= 3, "Mauler cutting cleaver hit must add +1 bleed");
        }
    }
    assert!(landed_two >= 80);

    // Pre-hit bleed == 3: 33% chance to inflict cutting injury & decrement cut_inj_avail!
    let (base_three, _, _) = parse_with_maps(vec![a0, e_three], 6097);
    let mut inj_procs = 0usize;
    for sd in 1u64..=200 {
        let mut st = base_three.fast_clone(609700 + sd);
        let pre_pool = st.actors[1].cut_inj_avail;
        assert!(execute_attack(&mut st, 0, 1, &prof));
        if st.actors[1].injury_count > 0 {
            inj_procs += 1;
            assert_ne!(st.actors[1].cut_inj_avail, pre_pool, "Mauler injury must consume cutting injury pool");
        }
    }
    assert!(inj_procs >= 40 && inj_procs <= 95, "Mauler 33% injury proc count {inj_procs}/200 out of expected range");
}

#[test]
fn test_r6_97_dismantle() {
    let mut a0 = base_actor(10, 0, 5, 6);
    a0["hasDism"] = json!(true);
    a0["isAxe"] = json!(true);
    a0["dMin"] = json!(50);
    a0["dMax"] = json!(50);
    a0["armM"] = json!(1.0);
    a0["dirM"] = json!(0.30);
    a0["msk"] = json!(150);
    a0["skSlots"] = json!([
        ["actives.chop", 4, 12, 1, 1, 0, 9, 100, 0, 30, 131]
    ]);
    a0["skWep"] = json!([1]); // SWEP_AXE

    // Armor = 40 -> 50 armor dmg breaks armor to 0 -> 100% dismantle proc on hit body part!
    let mut e0 = base_actor(20, 1, 6, 6);
    e0["hp"] = json!(500);
    e0["hpMax"] = json!(500);
    e0["bArm"] = json!(40);
    e0["bArmMax"] = json!(40);
    e0["hArm"] = json!(40);
    e0["hArmMax"] = json!(40);

    let (mut st, _, _) = parse_with_maps(vec![a0, e0], 6097);
    let prof = AttackProfile::primary_of(&st.actors[0]);
    assert!(execute_attack(&mut st, 0, 1, &prof));
    assert_eq!(
        st.actors[1].dismantled_head + st.actors[1].dismantled_body,
        1,
        "armor break to 0 must 100% apply 1 Dismantled stack on the hit body part"
    );

    // External direct damage boost: +20% per stack on matching body part (head vs body separate!), self-hit excluded
    st.actors[1].dismantled_body = 2; // 1.4x direct mult
    st.actors[1].dismantled_head = 0; // 1.0x direct mult
    st.actors[1].body_arm = 200;
    st.actors[1].head_arm = 200;
    let (hp_body_ext, _) = calc_hit_damage_received(&st.actors[1], &st.actors[0], &prof, false, 100.0, 0.0, 0.30);
    let (hp_head_0, _) = calc_hit_damage_received(&st.actors[1], &st.actors[0], &prof, true, 100.0, 0.0, 0.30);
    st.actors[1].dismantled_body = 0;
    let (hp_body_0, _) = calc_hit_damage_received(&st.actors[1], &st.actors[0], &prof, false, 100.0, 0.0, 0.30);
    st.actors[1].dismantled_head = 2;
    let (hp_head_2, _) = calc_hit_damage_received(&st.actors[1], &st.actors[0], &prof, true, 100.0, 0.0, 0.30);
    // Body: 0 stacks -> 10 HP, 2 stacks -> 22 HP; Head: 0 stacks unaffected by body stacks, 2 head stacks strictly higher!
    assert_eq!(hp_body_0, 10, "0 body Dismantled stacks baseline direct damage (got {hp_body_0})");
    assert_eq!(hp_body_ext, 22, "2 body Dismantled stacks must scale body direct damage 10 -> 22 (got {hp_body_ext})");
    assert!(hp_head_2 > hp_head_0, "2 head Dismantled stacks ({hp_head_2}) must strictly exceed 0 head stacks ({hp_head_0})");
}

#[test]
fn test_r6_98_command_link_tier7() {
    // 1. Turn-start `shareFatigue` when `cmdCnt >= 7` and fatigue > floor(0.8 * fat_max):
    // Actor 0 at 200/200 -> post-recovery 185/200 (`limit = 160`, excess = 25);
    // Ally 1 at 192/200 (`spare = 8`) within 4 hexes -> transfers 8 fat (185 -> 177, ally 192 -> 200)!
    let mut a0 = base_actor(10, 0, 5, 6);
    a0["cmdCnt"] = json!(7);
    a0["fat"] = json!(200);
    a0["fatMax"] = json!(200);
    a0["fatRec"] = json!(15);
    let mut a1 = base_actor(11, 0, 6, 6);
    a1["cmdCnt"] = json!(7);
    a1["cultT"] = json!(4);
    a1["fat"] = json!(192);
    a1["fatMax"] = json!(200);
    a1["hp"] = json!(100);
    a1["hpMax"] = json!(100);
    let mut a2_half = base_actor(12, 0, 5, 5);
    a2_half["cmdCnt"] = json!(7);
    a2_half["hp"] = json!(50); // exactly 50% (NOT strictly > 50%)
    a2_half["hpMax"] = json!(100);
    a2_half["fat"] = json!(200);
    a2_half["fatMax"] = json!(200);
    let e0 = base_actor(20, 1, 8, 6);

    let (mut st, _, _) = parse_with_maps(vec![a0, a1, a2_half, e0], 6098);
    assert!(on_actor_turn_start(&mut st, 0));
    assert_eq!(st.actors[0].fat, 177, "shareFatigue must offload 8 fatigue (185 -> 177)");
    assert_eq!(st.actors[1].fat, 200, "lowest-ratio ally within 4 hexes must receive +8 fatigue (192 -> 200)");

    // 2. `try_command_link_share_death`:
    // First remove a1 (>50%) by dropping it to 50% -> NO adjacent ally strictly >50%, save fails!
    st.actors[0].hp = 10;
    st.actors[1].hp = 50; // exactly 50% -> ineligible!
    assert!(!try_command_link_share_death(&mut st, 0, 30), "50% HP ally must NOT satisfy strictly > 50% share-death check");

    // Raise a1 to 80/100 (> 50%) and deal lethal 31 dmg to a0 via `apply_direct_hp_damage` (with attacker e0):
    // Victim saved at 1 HP, a1 takes ceil(31 * 0.5) = 16 dmg (80 -> 64), cmd_share_used = 1,
    // and BOTH death/Frenzy AND <25% pain trigger are skipped on the saved hit!
    st.actors[1].hp = 80;
    st.actors[0].hp = 10;
    st.actors[0].cmd_share_used = 0;
    st.actors[0].cmd_pain_done = 0;
    st.actors[1].frenzy_stacks = 0;
    apply_direct_hp_damage(&mut st, 3, 0, 31);
    assert!(st.actors[0].alive(), "adjacent >50% ally must save Command Link 7 victim from lethal hit");
    assert_eq!(st.actors[0].hp, 1, "saved victim must stand at 1 HP");
    assert_eq!(st.actors[1].hp, 64, "sharer must absorb ceil(31 * 0.5) = 16 HP (80 -> 64)");
    assert_eq!(st.actors[0].cmd_share_used, 1, "cmd_share_used must flip to 1");
    assert_eq!(st.actors[0].cmd_pain_done, 0, "saved lethal hit must skip <25% pain Frenzy trigger");
    assert_eq!(st.actors[1].frenzy_stacks, 0, "saved lethal hit must NOT grant ally death Frenzy stacks");

    // Second lethal hit MUST kill because `cmd_share_used == 1`, and triggers Command Link ally Frenzy!
    apply_direct_hp_damage(&mut st, 3, 0, 20);
    assert!(!st.actors[0].alive(), "second lethal hit after cmd_share_used==1 must kill victim");
    assert!(st.actors[1].frenzy_stacks >= 1, "actual death must grant Command Link Frenzy to living linked allies");
}

#[test]
fn test_r6_2_same_category_stun_and_push_never_cross_pollinate_targets_or_costs() {
    // Verify size_of::<CandidateAction>() ABI invariant stays 8 bytes with `slot_idx: i8`!
    assert_eq!(std::mem::size_of::<CandidateAction>(), 8, "CandidateAction must stay 8 bytes");
    assert_eq!(F_ENT, 68);
    assert_eq!(F_CAND, 36);

    // 1. Same-category stun skills: `knock_out` (4 AP / 25 Fat, legal ONLY on enemy A=20)
    //    and `strike_down` (6 AP / 30 Fat, legal ONLY on enemy B=21).
    let mut a0 = base_actor(10, 0, 5, 6);
    a0["ap"] = json!(9);
    a0["apMax"] = json!(9);
    a0["canStun"] = json!(true);
    a0["skSlots"] = json!([
        ["actives.bash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
        ["actives.knock_out", 4, 25, 1, 1, 0, 9, 50, 0, 25, 131],
        ["actives.strike_down", 6, 30, 1, 1, 0, 9, 50, 0, 25, 131]
    ]);
    a0["skTgtOk"] = json!({
        "actives.bash": [20, 21],
        "actives.knock_out": [20],
        "actives.strike_down": [21]
    });
    let e_a = base_actor(20, 1, 6, 6); // uid 1
    let e_b = base_actor(21, 1, 5, 5); // uid 2

    let (st, ruid, maps) = parse_with_maps(vec![a0, e_a, e_b], 6201);
    let cands = generate_candidates_unpruned_rs(&st, ruid);
    let stun_cands: Vec<&CandidateAction> = cands.iter().filter(|c| c.kind == 8).collect();
    assert_eq!(stun_cands.len(), 2, "must emit exactly 1 concrete stun candidate per legal target: {stun_cands:?}");

    let mut seen_a = false;
    let mut seen_b = false;
    for c in &stun_cands {
        assert!(c.slot_idx >= 0, "stun candidate must carry concrete slot_idx: {c:?}");
        let sid = maps[ruid].resolve_selected_skill_id(&st.actors[ruid], c);
        if c.target_uid == 1 {
            assert_eq!(sid, "actives.knock_out", "enemy A must ONLY get actives.knock_out");
            let mut st_a = st.clone();
            execute_candidate_rs(&mut st_a, ruid, c, 0);
            assert_eq!(st_a.actors[ruid].ap, 5, "knock_out must spend 4 AP (9 -> 5)");
            assert_eq!(st_a.actors[ruid].fat, 25, "knock_out must spend 25 Fat");
            seen_a = true;
        } else if c.target_uid == 2 {
            assert_eq!(sid, "actives.strike_down", "enemy B must ONLY get actives.strike_down");
            let mut st_b = st.clone();
            execute_candidate_rs(&mut st_b, ruid, c, 0);
            assert_eq!(st_b.actors[ruid].ap, 3, "strike_down must spend 6 AP (9 -> 3)");
            assert_eq!(st_b.actors[ruid].fat, 30, "strike_down must spend 30 Fat");
            seen_b = true;
        } else {
            panic!("unexpected stun target_uid {}", c.target_uid);
        }
    }
    assert!(seen_a && seen_b, "both enemy A (knock_out) and enemy B (strike_down) must be generated");

    // 2. Same-category knockback skills: `knock_back` (4 AP / 20 Fat, only A) vs `rf_swordmaster_kick` (3 AP / 15 Fat, only B).
    let mut k0 = base_actor(10, 0, 5, 6);
    k0["canKB"] = json!(true);
    k0["hasSh"] = json!(true);
    k0["shC"] = json!(32);
    k0["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
        ["actives.knock_back", 4, 20, 1, 1, 0, 8, 0, 0, 0, 0],
        ["actives.rf_swordmaster_kick", 3, 15, 1, 1, 0, 8, 0, 0, 0, 0]
    ]);
    k0["skTgtOk"] = json!({
        "actives.slash": [20, 21],
        "actives.knock_back": [20],
        "actives.rf_swordmaster_kick": [21]
    });
    let kb_a = base_actor(20, 1, 6, 6);
    let kb_b = base_actor(21, 1, 5, 5);
    let (st_kb, ruid_kb, maps_kb) = parse_with_maps(vec![k0, kb_a, kb_b], 6202);
    let kb_cands: Vec<CandidateAction> = generate_candidates_unpruned_rs(&st_kb, ruid_kb)
        .into_iter()
        .filter(|c| c.kind == 9)
        .collect();
    assert_eq!(kb_cands.len(), 2, "must emit separate knock_back (A) and rf_swordmaster_kick (B) candidates");
    for c in &kb_cands {
        let sid = maps_kb[ruid_kb].resolve_selected_skill_id(&st_kb.actors[ruid_kb], c);
        if c.target_uid == 1 {
            assert_eq!(sid, "actives.knock_back");
        } else {
            assert_eq!(c.target_uid, 2);
            assert_eq!(sid, "actives.rf_swordmaster_kick");
        }
    }
}

#[test]
fn test_r6_2_worn_down_flat_fatigue_adjust_20_base_plus_5_flat_is_27() {
    // 1. Direct formula: 20 base + 5 flat under Worn Down (1.1x base only!) = ceil(20 * 1.1 + 5) = 27 (NOT ceil(25 * 1.1) = 28).
    let mut a = FlatActor::default();
    a.effects2 |= EFF2_WORN_DOWN;
    assert_eq!(a.active_skill_fat_cost_with_add(20, 5), 27, "20*1.1 + 5 under Worn Down must be 27, not 28");
    a.effects2 &= !EFF2_WORN_DOWN;
    assert_eq!(a.active_skill_fat_cost_with_add(20, 5), 25, "without Worn Down, 20 + 5 must be 25");

    // 2. Live packet with Worn Down baked into `skSlots` (27) and `skFatAdd: [5]` -> unbakes cleanly to 25 when cleared,
    //    and rebakes back to 27 when Worn Down is re-applied!
    let mut a0 = base_actor(10, 0, 5, 6);
    a0["isWorn"] = json!(true);
    a0["fatOnSk"] = json!(5);
    a0["skSlots"] = json!([
        ["actives.slash", 4, 27, 1, 1, 0, 9, 100, 0, 25, 131]
    ]);
    a0["skFatAdd"] = json!([5]);
    let e0 = base_actor(20, 1, 6, 6);
    let (mut st, ruid, _) = parse_with_maps(vec![a0, e0], 6203);
    assert_eq!(st.actors[ruid].slot_fat_add[0], 5, "per-slot flat fat add must parse as 5");
    assert_eq!(st.actors[ruid].slot_ap_fat_by_idx(0).1, 27, "root baked Worn Down cost stays 27");

    // Clear Worn Down -> unbakes 27 -> 25 (`(27 - 5) / 1.1 + 5 = 25`), NOT 24!
    st.actors[ruid].effects2 &= !EFF2_WORN_DOWN;
    assert_eq!(st.actors[ruid].slot_ap_fat_by_idx(0).1, 25, "clearing Worn Down must unbake 27 -> 25");

    // Re-apply Worn Down on an unbaked root packet (`isWornD: false`, slot fat = 25, skFatAdd = 5) -> rebakes 25 -> 27!
    let mut a_clean = base_actor(10, 0, 5, 6);
    a_clean["fatOnSk"] = json!(5);
    a_clean["skSlots"] = json!([
        ["actives.slash", 4, 25, 1, 1, 0, 9, 100, 0, 25, 131]
    ]);
    a_clean["skFatAdd"] = json!([5]);
    let (mut st2, ruid2, _) = parse_with_maps(vec![a_clean, base_actor(20, 1, 6, 6)], 6204);
    assert_eq!(st2.actors[ruid2].slot_ap_fat_by_idx(0).1, 25);
    st2.actors[ruid2].effects2 |= EFF2_WORN_DOWN;
    assert_eq!(st2.actors[ruid2].slot_ap_fat_by_idx(0).1, 27, "applying Worn Down to 20 base + 5 flat must yield 27, not 28");
}

#[test]
fn test_r6_2_unleash_pet_distinct_living_and_undead_templates_and_live_pet_stats() {
    let e0 = base_actor(20, 1, 8, 6);

    // 1. Living templates (#115 calibrated): plain Wardog (50 HP / 0 arm / 12 AP) vs Heavy Warhound (70 HP / 70 arm / 11 AP) vs Direwolf (130 HP / 30 arm / 12 AP) vs Hyena (120 HP / 14 AP)
    let cases_living = [
        ("actives.unleash_wardog", None, 50i16, 0i16, 12i16),
        ("actives.unleash_heavy_warhound", None, 70, 70, 11),
        ("actives.unleash_direwolf", None, 130, 30, 12),
        ("actives.unleash_companion", Some("companions_hyena"), 120, 0, 14),
    ];
    for (idx, (sid, ptype, exp_hp, exp_barm, exp_ap)) in cases_living.iter().enumerate() {
        let mut a = base_actor(10, 0, 5, 6);
        a["canUnlPet"] = json!(true);
        if let Some(pt) = ptype {
            a["petType"] = json!(pt);
        }
        a["skSlots"] = json!([
            ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
            [*sid, 3, 15, 1, 1, 0, 8, 0, 0, 0, 0]
        ]);
        let (mut st, ruid, _) = parse_with_maps(vec![a, e0.clone()], 6210 + idx as u64);
        let nb = st.map.neighbors[st.actors[ruid].tile as usize][0];
        assert!(execute_unleash_pet_rs(&mut st, ruid, nb), "unleash {sid} must succeed");
        let pet = &st.actors[st.n_actors - 1];
        assert_eq!(pet.hp_max, *exp_hp, "{sid} hp_max mismatch");
        assert_eq!(pet.body_arm_max, *exp_barm, "{sid} body_arm_max mismatch");
        assert_eq!(pet.ap_max, *exp_ap, "{sid} ap_max mismatch");
        assert!(!pet.is_undead(), "living pet {sid} must not be undead");
    }

    // 2. Undead pet templates (`necromancy_companions` bgp_pet_* + Pale Sovereign):
    //    - `bgp_pet_skeleton_light`: 45 HP, 45/35 arm, 9 AP, FL_UNDEAD | FL_SKELETON, MORALE_IGNORE
    //    - `bgp_pet_zombie_knight`: 115 HP, 230/210 arm, 7 AP, FL_UNDEAD | FL_IS_ZOMBIE | FL_IS_2H, PERK_FEARSOME | PERK_BATTLE_FORGED
    //    - `bgp_pet_goblin_ambusher`: 36 HP, ranged bow (FL_IS_RANGED | FL_IS_BOW, pri_max_r == 6, FL_UNDEAD)
    //    - `bgp_pet_rf_vampire_lord`: 90 HP, PERK2_SANGUINARY | PERK_NINE_LIVES, FL_UNDEAD
    //    - `bgp_pet_unhold_frost_armored`: 330 HP, FL_IMM_STUN | FL_IMM_KB, FL_UNDEAD
    let cases_undead = [
        ("bgp_pet_skeleton_light", 45i16, 45i16, 35i16, 9i16, FL_UNDEAD | FL_SKELETON, 0u64, false),
        ("bgp_pet_zombie_knight", 115, 230, 210, 7, FL_UNDEAD | FL_IS_ZOMBIE | FL_IS_2H, PERK_FEARSOME | PERK_BATTLE_FORGED, false),
        ("bgp_pet_goblin_ambusher", 36, 45, 35, 9, FL_UNDEAD | FL_IS_GOBLIN | FL_IS_RANGED | FL_IS_BOW, 0, true),
        ("bgp_pet_rf_vampire_lord", 90, 60, 45, 9, FL_UNDEAD, PERK_NINE_LIVES | PERK_FEARSOME, false),
        ("bgp_pet_unhold_frost_armored", 330, 150, 80, 9, FL_UNDEAD | FL_BEAST | FL_IS_2H | FL_IMM_STUN | FL_IMM_KB, 0, false),
    ];
    for (idx, (pt, exp_hp, exp_barm, exp_harm, exp_ap, exp_fl, exp_perks, exp_ranged)) in cases_undead.iter().enumerate() {
        let mut a = base_actor(10, 0, 5, 6);
        a["canUnlPet"] = json!(true);
        a["petType"] = json!(pt);
        a["skSlots"] = json!([
            ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
            ["actives.unleash_companion", 3, 15, 1, 1, 0, 8, 0, 0, 0, 0]
        ]);
        let (mut st, ruid, _) = parse_with_maps(vec![a, e0.clone()], 6220 + idx as u64);
        let nb = st.map.neighbors[st.actors[ruid].tile as usize][0];
        assert!(execute_unleash_pet_rs(&mut st, ruid, nb), "unleash undead {pt} must succeed");
        let pet = &st.actors[st.n_actors - 1];
        assert_eq!(pet.hp_max, *exp_hp, "{pt} hp_max mismatch");
        assert_eq!(pet.body_arm_max, *exp_barm, "{pt} body_arm_max mismatch");
        assert_eq!(pet.head_arm_max, *exp_harm, "{pt} head_arm_max mismatch");
        assert_eq!(pet.ap_max, *exp_ap, "{pt} ap_max mismatch");
        assert_eq!(pet.flags & *exp_fl, *exp_fl, "{pt} flags missing bits");
        assert_eq!(pet.perks & *exp_perks, *exp_perks, "{pt} perks missing bits");
        assert_eq!(pet.morale, MORALE_IGNORE, "{pt} undead pet must have MORALE_IGNORE");
        assert_eq!(pet.is_ranged(), *exp_ranged, "{pt} ranged flag mismatch");
        if *exp_ranged {
            assert_eq!(pet.pri_max_r, 6, "undead goblin ambusher must have bow max_r == 6");
        }
        assert_eq!(pet.master_uid, ruid as i16, "{pt} undead pet must link master_uid to owner");
    }

    // 3. Necromancer (`isChief: true`) with `perk.bgp_necro_flesh_of_iron` (Will 60 -> +35 armor) + `bgp_pet_skeleton_heavy`:
    //    must generate `UNLEASH_PET_KIND` root candidate resolving to `"actives.unleash_companion"` and spawn with Flesh of Iron bonus!
    let mut necro = base_actor(10, 0, 5, 6);
    necro["isChief"] = json!(true);
    necro["will"] = json!(60);
    necro["brav"] = json!(80);
    necro["canUnlPet"] = json!(true);
    necro["canUnlLich"] = json!(true);
    necro["canBgpRaise"] = json!(true);
    necro["perks"] = json!(["perk.bgp_necro_flesh_of_iron", "perk.bgp_necro_fly_swarm"]);
    necro["petType"] = json!("bgp_pet_skeleton_heavy");
    necro["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
        ["actives.unleash_companion", 3, 15, 1, 1, 0, 8, 0, 0, 0, 0]
    ]);
    let (mut st_n, ruid_n, maps_n) = parse_with_maps(vec![necro, e0.clone()], 6230);
    let cands_n = generate_candidates_unpruned_rs(&st_n, ruid_n);
    let pet_cand_n = cands_n
        .iter()
        .find(|c| c.kind == UNLEASH_PET_KIND)
        .expect("Necromancer chief must generate UNLEASH_PET_KIND root candidate");
    assert_eq!(
        maps_n[ruid_n].resolve_selected_skill_id(&st_n.actors[ruid_n], pet_cand_n),
        "actives.unleash_companion"
    );
    execute_candidate_rs(&mut st_n, ruid_n, pet_cand_n, 0);
    let n_pet = &st_n.actors[st_n.n_actors - 1];
    assert_eq!(n_pet.hp_max, 80, "skeleton_heavy base HP 80");
    assert_eq!(n_pet.body_arm_max, 210 + 35, "Flesh of Iron (W=60 -> +35) must add to skeleton_heavy body armor");
    assert_eq!(n_pet.head_arm_max, 190 + 35, "Flesh of Iron (W=60 -> +35) must add to skeleton_heavy head armor");
    assert_ne!(n_pet.perks2 & PERK2_FLY_SWARM_MINION, 0, "Fly Swarm owner must tag unleashed undead pet");

    // 4. Live 19-int `"petStats"` overrides template values 1:1 (wounded HP, custom gear, quirks Undying Flesh + Unlife)!
    let mut live_u = base_actor(10, 0, 5, 6);
    live_u["canUnlPet"] = json!(true);
    live_u["petType"] = json!("bgp_pet_skeleton_light");
    let custom_pf = (PFLAG_UNDEAD | PFLAG_SKELETON | PFLAG_NECRO_MINION | PFLAG_UNDYING_FLESH | PFLAG_UNLIFE) as i64;
    live_u["petStats"] = json!([
        72, 96, 185, 165, 9, 120, 78, 0, 19, 14, 88, 99, 48, 66, 4, 10, 2, 0, custom_pf
    ]);
    live_u["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
        ["actives.unleash_companion", 3, 15, 1, 1, 0, 8, 0, 0, 0, 0]
    ]);
    let (mut st_l, ruid_l, _) = parse_with_maps(vec![live_u, e0], 6231);
    let nb_l = st_l.map.neighbors[st_l.actors[ruid_l].tile as usize][0];
    assert!(execute_unleash_pet_rs(&mut st_l, ruid_l, nb_l));
    let lp = &st_l.actors[st_l.n_actors - 1];
    assert_eq!(lp.hp, 72);
    assert_eq!(lp.hp_max, 96);
    assert_eq!(lp.body_arm_max, 185);
    assert_eq!(lp.head_arm_max, 165);
    assert_eq!(lp.msk, 78);
    assert_eq!(lp.dmg_min, 48);
    assert_eq!(lp.dmg_max, 66);
    assert_eq!(lp.pri_max_r, 2);
    assert_ne!(lp.perks & PERK_PALE_UNLIFE, 0, "PFLAG_UNLIFE must grant PERK_PALE_UNLIFE");
    assert!((lp.recv_tot - 0.9).abs() < 1e-4, "PFLAG_UNDYING_FLESH must set recv_tot *= 0.9");
}

#[test]
fn test_r6_2_gods_gaze_all_four_kill_branches_and_stun_charge() {
    // 1. Live packet preserves `apMax > 20` (e.g. 23 after God's Gaze stacks) & parses `hasGG` + `ggStun`.
    let mut a0 = base_actor(10, 0, 5, 6);
    a0["ap"] = json!(9);
    a0["apMax"] = json!(23);
    a0["baseApMax"] = json!(23);
    a0["hp"] = json!(80);
    a0["hpMax"] = json!(100);
    a0["bArm"] = json!(120);
    a0["bArmMax"] = json!(150);
    a0["hArm"] = json!(0);
    a0["hArmMax"] = json!(0); // unequipped head -> Shell must NOT grant head armor!
    a0["hasGG"] = json!(true);
    a0["ggStun"] = json!(1);
    let mut e0 = base_actor(20, 1, 6, 6);
    e0["hp"] = json!(200);
    e0["hpMax"] = json!(200);
    e0["mdef"] = json!(-50); // guarantee hit
    let (mut st, ruid, _) = parse_with_maps(vec![a0, e0], 6240);
    assert_ne!(st.actors[ruid].effects2 & EFF2_GODS_GAZE, 0);
    assert_eq!(st.actors[ruid].ap_max, 23, "apMax > 20 from God's Gaze must not clamp to 20");
    assert_eq!(st.actors[ruid].gods_gaze_stun_charges, 1);

    // 2. Branch 1: +2 ap_max without refilling current AP.
    apply_gods_gaze_on_kill(&mut st, ruid, 1);
    assert_eq!(st.actors[ruid].ap_max, 25);
    assert_eq!(st.actors[ruid].ap, 9, "Branch 1 must not refill current-turn AP");

    // 3. Branch 2: +1 MoveStack -> flat step (2 AP / 4 Fat) drops to (1 AP / 2 Fat); 2nd stack -> (1 AP / 1 Fat).
    let (ap0, fat0) = st.actors[ruid].step_ap_fat(0, 0);
    assert_eq!((ap0, fat0), (2, 4));
    apply_gods_gaze_on_kill(&mut st, ruid, 2);
    assert_eq!(st.actors[ruid].step_ap_fat(0, 0), (1, 2));
    apply_gods_gaze_on_kill(&mut st, ruid, 2);
    assert_eq!(st.actors[ruid].step_ap_fat(0, 0), (1, 1), "move AP/Fat clamped at >= 1");

    // 4. Branch 3: +20 HP / HP Max and +20 equipped Body armor/max, leaving unequipped 0-max Head armor at 0!
    apply_gods_gaze_on_kill(&mut st, ruid, 3);
    assert_eq!(st.actors[ruid].hp, 100);
    assert_eq!(st.actors[ruid].hp_max, 120);
    assert_eq!(st.actors[ruid].body_arm, 140);
    assert_eq!(st.actors[ruid].body_arm_max, 170);
    assert_eq!(st.actors[ruid].head_arm, 0);
    assert!(st.actors[ruid].head_arm_max <= 1, "unequipped head armor must stay unbuffed");

    // 5. Branch 4: +1 stun charge (1 -> 2), then a normal non-stun attack hit consumes 1 charge and stuns enemy!
    apply_gods_gaze_on_kill(&mut st, ruid, 4);
    assert_eq!(st.actors[ruid].gods_gaze_stun_charges, 2);
    let mut prof = AttackProfile::primary_of(&st.actors[ruid]);
    prof.is_stun = false;
    prof.hit_bonus = 100;
    assert!(execute_attack(&mut st, ruid, 1, &prof));
    assert_eq!(st.actors[ruid].gods_gaze_stun_charges, 1, "hit must consume 1 God's Gaze stun charge");
    assert!(st.actors[1].is_stunned(), "God's Gaze stun charge must stun non-immune living target");
    assert_eq!(st.actors[1].stun_turns, 1);

    // 6. Real kill through `on_actor_killed_ext` fires one of the 4 branches automatically!
    let mut st_k = st.clone();
    st_k.actors[ruid].ap_max = 9;
    st_k.actors[ruid].hp_max = 100;
    st_k.actors[ruid].gods_gaze_new_move_stacks = 0;
    st_k.actors[ruid].gods_gaze_stun_charges = 0;
    on_actor_killed(&mut st_k, Some(ruid), 1, false);
    let progressed = st_k.actors[ruid].ap_max == 11
        || st_k.actors[ruid].gods_gaze_new_move_stacks == 1
        || st_k.actors[ruid].hp_max == 120
        || st_k.actors[ruid].gods_gaze_stun_charges == 1;
    assert!(progressed, "on_actor_killed must automatically trigger one of the 4 God's Gaze branches");
}

#[test]
fn test_r6_2_sanguine_curse_research_preserves_101_fat_max() {
    // Live re-search packet under Sanguine Curse: current fatMax == 80, exact pre-curse sCurseFatMax == 101.
    // Without sCurseFatMax, (80 / 0.80).round() == 100; WITH sCurseFatMax == 101, expiry restores exact 101!
    let mut victim = base_actor(10, 0, 5, 6);
    victim["fat"] = json!(20);
    victim["fatMax"] = json!(80);
    victim["sCurseT"] = json!(1);
    victim["sCurseFatMax"] = json!(101);
    victim["sCurseBy"] = json!(20);
    let caster = base_actor(20, 1, 7, 6);

    let (mut st, ruid, _) = parse_with_maps(vec![victim, caster], 6250);
    assert_eq!(st.actors[ruid].fat_max, 80);
    assert_eq!(st.actors[ruid].sanguine_saved_fat_max, 101, "live re-search must store exact pre-curse 101");

    // On caster death (`clear_sanguine_curse_link`), victim's fat_max must recover to exact 101 (NOT 100)!
    clear_sanguine_curse_link(&mut st, 1);
    assert_eq!(st.actors[ruid].fat_max, 101, "Sanguine Curse removal must restore exact 101 fat_max");
    assert_eq!(st.actors[ruid].effects2 & EFF2_SANGUINE_CURSE, 0);
}
