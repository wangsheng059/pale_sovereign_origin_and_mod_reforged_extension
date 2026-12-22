//! Round 14 tests for Marrow Paste candidate gates (`#152`) and Crusader skills (`#153-#161`),
//! including Plan B / EBC6 / enemy-min candidate parity and Table 05 cooldown-repeat regressions.

use crate::combat::{expected_damage_against, on_actor_turn_end, AttackProfile};
use crate::enemy_bc::{
    execute_enemy_bc_cand, generate_enemy_bc_cands_v6, ESUB_CRUS_BLESSING, ESUB_CRUS_CLEANSE,
    ESUB_CRUS_FLAGELLATE, ESUB_CRUS_INDICTMENT, ESUB_CRUS_INSPIRATION, ESUB_CRUS_MERCY,
    ESUB_CRUS_REDEMPTION, ESUB_CRUS_SANCTIFY,
};
use crate::policy::crusader::{decode_sanctify_corpse_target, encode_sanctify_corpse_target, execute_crusader_sanctify_tile_rs};
use crate::policy::*;
use crate::state::*;
use serde_json::json;

fn make_crusader_arena() -> FlatBattleState {
    let payload = json!({
        "w": 12, "h": 12, "round": 2, "night": false, "rootId": 1, "tq": [1], "tiles": [],
        "actors": [{
            "id": 1, "side": 0, "fac": 1, "x": 0, "y": 0,
            "hp": 100, "hpMax": 100, "ap": 9, "apMax": 9,
            "fat": 0, "fatMax": 120, "fatRec": 15
        }]
    });
    let (mut b, _) = parse_live_public_json(&payload.to_string(), 1).expect("parse arena");
    b.occ_actor[b.actors[0].tile as usize] = -1;
    b.actors[0] = FlatActor::default();
    b.n_actors = 0;
    b.round = 2;
    b.rng = FastRng::new(1234);
    b
}

fn add_actor(b: &mut FlatBattleState, side: u8, x: i32, y: i32) -> usize {
    let uid = b.n_actors;
    let mut a = FlatActor::default();
    a.uid = uid as u16;
    a.side = side;
    a.orig_side = side;
    a.faction = if side == 0 { 1 } else { 3 };
    let t = (x * (b.map.height as i32) + y) as i16;
    debug_assert_eq!(b.map.pos_x[t as usize] as i32, x);
    debug_assert_eq!(b.map.pos_y[t as usize] as i32, y);
    a.tile = t;
    a.flags = FL_ALIVE;
    a.hp = 100;
    a.hp_max = 100;
    a.body_arm = 0;
    a.body_arm_max = 0;
    a.head_arm = 0;
    a.head_arm_max = 0;
    a.fat = 40;
    a.fat_max = 120;
    a.base_stamina = 120;
    a.fat_rec = 15;
    a.ap = 9;
    a.ap_max = 9;
    a.msk = 70;
    a.r1_msk_unbaked = 70.0;
    a.mdef = 0;
    a.r1_mdef_unbaked = 0.0;
    a.rdef = 0;
    a.r1_rdef_unbaked = 0.0;
    a.brav = 50;
    a.morale = MORALE_STEADY;
    a.dmg_min = 30;
    a.dmg_max = 30;
    a.arm_mult = 1.0;
    a.dir_mult = 0.30;
    a.pri_ap = 4;
    a.pri_fat = 10;
    a.pri_min_r = 1;
    a.pri_max_r = 1;
    a.pri_is_wep = 1;
    a.skills = SK_PRIMARY_MELEE;
    a.hydrate_default_skill_slots();
    b.actors[uid] = a;
    b.occ_actor[t as usize] = uid as i16;
    b.n_actors += 1;
    uid
}

fn put_corpse(b: &mut FlatBattleState, x: i32, y: i32, flags: u8, rflags: u8) -> usize {
    let t = (x * (b.map.height as i32) + y) as usize;
    b.corpse_tile[t] = flags;
    b.corpse_max_hp[t] = 60;
    b.corpse_raise_meta.push((t as i16, rflags, 100, 0));
    t
}

fn set_slot(a: &mut FlatActor, ssid: u8, ap: i8, fat: i8, rmin: i8, rmax: i8, usable: bool) {
    let mut fl = SSLOT_FL_LIVE_CHECKED;
    if usable {
        fl |= SSLOT_FL_USABLE;
    }
    a.flags2 |= FL2_LIVE_SKILLS;
    let idx = a.find_skill_slot_idx(ssid).unwrap_or_else(|| {
        let i = a.n_skill_slots as usize;
        a.n_skill_slots += 1;
        i
    });
    a.skill_slots[idx] = SkillSlot {
        ssid,
        ap_cost: ap,
        fat_cost: fat,
        min_r: rmin,
        max_r: rmax,
        flags: fl,
        ..SkillSlot::default()
    };
}

#[test]
fn r14_152_marrow_paste_candidate_gate() {
    let mut b = make_crusader_arena();
    let doc = add_actor(&mut b, 0, 5, 5);
    b.actors[doc].tac_abil_mask |= TAC_MARROW_PASTE;
    b.actors[doc].effects2 |= EFF2_PALE_NECRO_HANDLER;
    b.actors[doc].ap = 3; // Caretaker 3 AP ok, normal 4 AP would fail

    let burn_only = add_actor(&mut b, 0, 6, 5);
    b.actors[burn_only].effects2 |= EFF2_PALE_PERM_UD_KNOWN | EFF2_PALE_PERM_UD;
    b.actors[burn_only].crus_baptism_burn_turns = 2; // full HP, burn-only

    let acid_only = add_actor(&mut b, 0, 5, 6);
    b.actors[acid_only].effects2 |= EFF2_PALE_PERM_UD_KNOWN | EFF2_PALE_PERM_UD;
    b.actors[acid_only].mp_dot_mask |= MP_DOT_ACID; // full HP, acid-only

    let gen_champ = add_actor(&mut b, 0, 4, 5);
    b.actors[gen_champ].hp = 50;
    b.actors[gen_champ].effects |= EFF_CHAMPION; // generic champion, NOT Pale-exclusive
    b.actors[gen_champ].effects2 |= EFF2_PALE_PERM_UD_KNOWN;

    let pale_champ = add_actor(&mut b, 0, 5, 4);
    b.actors[pale_champ].hp = 50;
    b.actors[pale_champ].effects2 |= EFF2_PALE_PERM_UD_KNOWN | EFF2_PALE_EXCLUSIVE_CHAMP;
    let _dummy_foe = add_actor(&mut b, 1, 11, 11);

    let cands = generate_candidates_unpruned_rs(&b, doc);
    let mp_tgts: Vec<i16> = cands
        .iter()
        .filter(|c| c.kind == ALLY_RESCUE_KIND && c.dest_tile == RESC_SUB_MARROW_PASTE)
        .map(|c| c.target_uid)
        .collect();
    assert!(mp_tgts.contains(&(burn_only as i16)), "full-HP burn-only must qualify");
    assert!(mp_tgts.contains(&(acid_only as i16)), "full-HP acid-only must qualify");
    assert!(mp_tgts.contains(&(pale_champ as i16)), "Pale-exclusive champion must qualify");
    assert!(!mp_tgts.contains(&(gen_champ as i16)), "generic champion must NOT qualify");

    // Non-caretaker needs 4 AP by default.
    b.actors[doc].effects2 &= !EFF2_PALE_NECRO_HANDLER;
    let cands_3ap = generate_candidates_unpruned_rs(&b, doc);
    assert!(!cands_3ap.iter().any(|c| c.kind == ALLY_RESCUE_KIND && c.dest_tile == RESC_SUB_MARROW_PASTE));

    // Enemy min-node helper uses the same gate.
    b.actors[doc].ap = 4;
    let mcands = generate_enemy_min_cands_rs(&b, doc, 16);
    assert!(mcands.iter().any(|c| c.kind == ALLY_RESCUE_KIND && c.dest_tile == RESC_SUB_MARROW_PASTE));
}

#[test]
fn r14_153_sanctify_corpses_armor_no_splash_and_cd() {
    assert_eq!(decode_sanctify_corpse_target(encode_sanctify_corpse_target(77)), Some(77));
    assert_eq!(decode_sanctify_corpse_target(-1), None);
    assert_eq!(decode_sanctify_corpse_target(0), None);

    let mut b = make_crusader_arena();
    let priest = add_actor(&mut b, 1, 2, 5);
    b.actors[priest].tac_abil_mask |= TAC_CRUS_SANCTIFY;
    let foe = add_actor(&mut b, 0, 5, 5);
    b.actors[foe].body_arm = 40;
    b.actors[foe].body_arm_max = 40;
    let adj_foe = add_actor(&mut b, 0, 6, 5);
    let c_under = put_corpse(&mut b, 5, 5, CORPSE_PRESENT, CORPSE_RFLAG_SANCT_KNOWN | CORPSE_RFLAG_SANCTIFIABLE);
    let c_pure = put_corpse(&mut b, 4, 5, CORPSE_PRESENT, CORPSE_RFLAG_SANCT_KNOWN | CORPSE_RFLAG_SANCTIFIABLE);
    let c_adj2 = put_corpse(&mut b, 4, 4, CORPSE_PRESENT, CORPSE_RFLAG_SANCT_KNOWN | CORPSE_RFLAG_SANCTIFIABLE);
    let c_guard = put_corpse(&mut b, 4, 6, CORPSE_PRESENT | CORPSE_GUARD, CORPSE_RFLAG_SANCT_KNOWN);
    let c_soul = put_corpse(&mut b, 3, 5, CORPSE_PRESENT, CORPSE_RFLAG_PALE_SOUL | CORPSE_RFLAG_SANCT_KNOWN);
    let c_uncon = put_corpse(&mut b, 3, 6, CORPSE_PRESENT, CORPSE_RFLAG_SANCT_KNOWN);

    // Candidate filters reject guard, PaleSoul, and unconscious corpse tiles.
    let cands = generate_candidates_unpruned_rs(&b, priest);
    let s_tiles: Vec<usize> = cands
        .iter()
        .filter(|c| c.kind == MON_CRUSADER_KIND && c.dest_tile == CRUS_SUB_SANCTIFY)
        .filter_map(|c| decode_sanctify_corpse_target(c.target_uid))
        .collect();
    assert!(s_tiles.contains(&c_pure));
    assert!(!s_tiles.contains(&c_guard));
    assert!(!s_tiles.contains(&c_soul));
    assert!(!s_tiles.contains(&c_uncon));
    assert!(!execute_crusader_sanctify_tile_rs(&mut b, priest, c_guard as i16));
    assert!(!execute_crusader_sanctify_tile_rs(&mut b, priest, c_soul as i16));
    assert!(!execute_crusader_sanctify_tile_rs(&mut b, priest, c_uncon as i16));

    // Normal priest targeting enemy on corpse purifies ONLY center corpse, damages armor + HP (0.70 direct), ZERO splash.
    let mut b_norm = b.fast_clone(101);
    assert!(execute_crusader_skill_rs(&mut b_norm, priest, foe as i16, CRUS_SUB_SANCTIFY));
    assert_eq!(b_norm.actors[priest].crus_sanctify_cd, 2);
    assert_eq!(b_norm.corpse_tile[c_under] & CORPSE_PRESENT, 0, "enemy-tile corpse purified");
    assert_ne!(b_norm.corpse_tile[c_pure] & CORPSE_PRESENT, 0, "normal priest caps at 1 corpse");
    assert!(b_norm.actors[foe].body_arm < 40, "sanctify damages body armor");
    assert!(b_norm.actors[foe].hp < 100 && b_norm.actors[foe].hp >= 58, "normal roll 29..42 torso");
    assert_eq!(b_norm.actors[foe].crus_sanctified_turns, 2);
    assert_eq!(b_norm.actors[adj_foe].hp, 100, "ZERO splash to adjacent enemy");
    assert!(!execute_crusader_skill_rs(&mut b_norm, priest, adj_foe as i16, CRUS_SUB_SANCTIFY), "CD=2 blocks repeat");

    // High Priest targeting pure corpse tile purifies max 2 corpses (center + 1 neighbor), leaving 3rd corpse intact.
    let mut b_hp = b.fast_clone(102);
    b_hp.actors[priest].effects2 |= EFF2_CRUS_HIGH_PRIEST;
    assert!(execute_crusader_skill_rs(
        &mut b_hp,
        priest,
        encode_sanctify_corpse_target(c_pure as i16),
        CRUS_SUB_SANCTIFY
    ));
    assert_eq!(b_hp.corpse_tile[c_pure] & CORPSE_PRESENT, 0);
    let rem = [c_under, c_adj2]
        .iter()
        .filter(|&&t| (b_hp.corpse_tile[t] & CORPSE_PRESENT) != 0)
        .count();
    assert_eq!(rem, 1, "High Priest purifies exactly 2 corpses total");
    assert_ne!(b_hp.corpse_tile[c_guard] & CORPSE_PRESENT, 0);
    assert_eq!(b_hp.actors[priest].crus_sanctify_cd, 2);

    // EBC6 emits pure corpse tile and executes it cleanly.
    let (ec, nec) = generate_enemy_bc_cands_v6(&b, priest);
    let pure_cand = ec[..nec]
        .iter()
        .copied()
        .find(|c| c.sub_op == ESUB_CRUS_SANCTIFY && c.target_uid == -1);
    assert!(pure_cand.is_some(), "EBC6 must emit pure corpse tile sanctify");
    let mut b_ebc = b.fast_clone(103);
    assert_eq!(execute_enemy_bc_cand(&mut b_ebc, priest, &pure_cand.unwrap()), 1);
    assert_eq!(b_ebc.actors[priest].crus_sanctify_cd, 2);
}

#[test]
fn r14_154_mercy_dual_branch_undead_only_and_lethal() {
    let mut b = make_crusader_arena();
    let pal = add_actor(&mut b, 1, 5, 5);
    b.actors[pal].tac_abil_mask |= TAC_CRUS_MERCY;
    let ally = add_actor(&mut b, 1, 7, 5); // 2 hexes away
    b.actors[ally].spider_poison_turns = 2;
    b.actors[ally].effects2 |= EFF2_SPIDER_POISON;
    let living_foe = add_actor(&mut b, 0, 4, 5);
    b.actors[living_foe].effects2 |= EFF2_CRUS_UD_KNOWN; // explicitly NOT undead
    let special_ud = add_actor(&mut b, 0, 3, 5); // 2 hexes away
    b.actors[special_ud].effects2 |= EFF2_CRUS_UD_KNOWN | EFF2_CRUS_UD_TARGET; // e.g. PaleSoulbound/Guard/Champ

    // Plan B & EBC6 reject living enemy, accept 2-hex ally & special undead.
    let cands = generate_candidates_unpruned_rs(&b, pal);
    let m_tgts: Vec<i16> = cands
        .iter()
        .filter(|c| c.kind == MON_CRUSADER_KIND && c.dest_tile == CRUS_SUB_MERCY)
        .map(|c| c.target_uid)
        .collect();
    assert!(m_tgts.contains(&(ally as i16)));
    assert!(m_tgts.contains(&(special_ud as i16)));
    assert!(!m_tgts.contains(&(living_foe as i16)));

    let (ec, nec) = generate_enemy_bc_cands_v6(&b, pal);
    let em_tgts: Vec<i16> = ec[..nec]
        .iter()
        .filter(|c| c.sub_op == ESUB_CRUS_MERCY)
        .map(|c| c.target_uid)
        .collect();
    assert!(em_tgts.contains(&(ally as i16)));
    assert!(em_tgts.contains(&(special_ud as i16)));
    assert!(!em_tgts.contains(&(living_foe as i16)));
    assert!(!execute_crusader_skill_rs(&mut b, pal, living_foe as i16, CRUS_SUB_MERCY));

    // Ally cleanse + 1-turn Light Shield + CD=3.
    let mut b_al = b.fast_clone(10);
    assert!(execute_crusader_skill_rs(&mut b_al, pal, ally as i16, CRUS_SUB_MERCY));
    assert_eq!(b_al.actors[ally].spider_poison_turns, 0);
    assert_eq!(b_al.actors[ally].crus_light_shield_turns, 1);
    assert_eq!(b_al.actors[pal].crus_mercy_cd, 3);
    assert!(!execute_crusader_skill_rs(&mut b_al, pal, special_ud as i16, CRUS_SUB_MERCY));

    // Undead enemy: 13 direct + 2-turn Baptism Burn.
    let mut b_ud = b.fast_clone(11);
    assert!(execute_crusader_skill_rs(&mut b_ud, pal, special_ud as i16, CRUS_SUB_MERCY));
    assert_eq!(b_ud.actors[special_ud].hp, 87);
    assert_eq!(b_ud.actors[special_ud].crus_baptism_burn_turns, 2);
    assert_eq!(b_ud.actors[pal].crus_mercy_cd, 3);

    // Lethal first hit kills target without applying burn.
    let mut b_kill = b.fast_clone(12);
    b_kill.actors[special_ud].hp = 10;
    assert!(execute_crusader_skill_rs(&mut b_kill, pal, special_ud as i16, CRUS_SUB_MERCY));
    assert!(!b_kill.actors[special_ud].alive());
    assert_eq!(b_kill.actors[special_ud].crus_baptism_burn_turns, 0);
}

#[test]
fn r14_155_redemption_hp_bands_heal_cleanse_uses_and_cd() {
    for (hp, expect_ok) in [(64, true), (65, false), (70, false), (74, false), (75, false)] {
        let mut b = make_crusader_arena();
        let hp_priest = add_actor(&mut b, 1, 5, 5);
        b.actors[hp_priest].tac_abil_mask |= TAC_CRUS_REDEMPTION;
        let ally = add_actor(&mut b, 1, 8, 5);
        b.actors[ally].hp = hp;
        b.actors[ally].hp_max = 100;
        let _dummy_foe = add_actor(&mut b, 0, 0, 0);

        let cands = generate_candidates_unpruned_rs(&b, hp_priest);
        let has_planb = cands.iter().any(|c| c.kind == MON_CRUSADER_KIND && c.dest_tile == CRUS_SUB_REDEMPTION && c.target_uid == ally as i16);
        let (ec, nec) = generate_enemy_bc_cands_v6(&b, hp_priest);
        let has_ebc = ec[..nec].iter().any(|c| c.sub_op == ESUB_CRUS_REDEMPTION && c.target_uid == ally as i16);
        assert_eq!(has_planb, expect_ok, "planB hp={}", hp);
        assert_eq!(has_ebc, expect_ok, "ebc6 hp={}", hp);
        assert_eq!(execute_crusader_skill_rs(&mut b, hp_priest, ally as i16, CRUS_SUB_REDEMPTION), expect_ok, "exec hp={}", hp);
    }

    // Table 08 exact check: 20/100 Fat 55 with bleed + poison -> HP in 75..=92, Fat 35, no generic shield.
    let mut b = make_crusader_arena();
    let hp_priest = add_actor(&mut b, 1, 5, 5);
    b.actors[hp_priest].tac_abil_mask |= TAC_CRUS_REDEMPTION;
    let ally = add_actor(&mut b, 1, 6, 5);
    b.actors[ally].hp = 20;
    b.actors[ally].hp_max = 100;
    b.actors[ally].fat = 55;
    b.actors[ally].bleed_stacks = 2;
    b.actors[ally].poison_turns = 2;
    b.actors[ally].effects |= EFF_POISONED;

    assert!(execute_crusader_skill_rs(&mut b, hp_priest, ally as i16, CRUS_SUB_REDEMPTION));
    assert!((75..=92).contains(&b.actors[ally].hp), "heal 55..=72");
    assert_eq!(b.actors[ally].fat, 35);
    assert_eq!(b.actors[ally].bleed_stacks, 0);
    assert_eq!(b.actors[ally].poison_turns, 0);
    assert_eq!(b.actors[ally].effects & EFF_CRUS_WARD, 0, "NO generic shield");
    assert_eq!(b.actors[hp_priest].crus_redemption_uses, 2);
    assert_eq!(b.actors[hp_priest].crus_redemption_cd, 3);
    assert!(!execute_crusader_skill_rs(&mut b, hp_priest, ally as i16, CRUS_SUB_REDEMPTION));

    // Heal caps cleanly at hp_max.
    b.actors[hp_priest].crus_redemption_cd = 0;
    b.actors[hp_priest].ap = 9;
    b.actors[ally].hp = 60;
    assert!(execute_crusader_skill_rs(&mut b, hp_priest, ally as i16, CRUS_SUB_REDEMPTION));
    assert_eq!(b.actors[ally].hp, 100);

    // Exhaust 3rd use -> 4th rejected even with cd=0.
    b.actors[hp_priest].crus_redemption_cd = 0;
    b.actors[hp_priest].ap = 9;
    b.actors[ally].hp = 30;
    assert!(execute_crusader_skill_rs(&mut b, hp_priest, ally as i16, CRUS_SUB_REDEMPTION));
    assert_eq!(b.actors[hp_priest].crus_redemption_uses, 0);
    b.actors[hp_priest].crus_redemption_cd = 0;
    b.actors[hp_priest].ap = 9;
    b.actors[ally].hp = 30;
    assert!(!execute_crusader_skill_rs(&mut b, hp_priest, ally as i16, CRUS_SUB_REDEMPTION));
}

#[test]
fn r14_156_blessing_cd_no_self_max_msk_and_narrow_cleanse() {
    let mut b = make_crusader_arena();
    let hp_priest = add_actor(&mut b, 1, 5, 5);
    b.actors[hp_priest].tac_abil_mask |= TAC_CRUS_BLESSING;
    b.actors[hp_priest].effects2 |= EFF2_CRUS_HIGH_PRIEST;
    let norm_priest = add_actor(&mut b, 1, 6, 5);
    b.actors[norm_priest].tac_abil_mask |= TAC_CRUS_BLESSING;
    let ally1 = add_actor(&mut b, 1, 7, 5);
    let ally2 = add_actor(&mut b, 1, 8, 5);
    b.actors[ally1].effects |= EFF_CRUS_WARD | EFF_CURSED | EFF_SLEEPING;
    b.actors[ally1].effects2 |= EFF2_HAS_FLY_SWARM;
    b.actors[ally1].bleed_stacks = 1;

    // No self target even if slot reports min_r=0.
    set_slot(&mut b.actors[hp_priest], SSID_CRUS_BLESSING, 4, 18, 0, 5, true);
    let cands = generate_candidates_unpruned_rs(&b, hp_priest);
    assert!(!cands.iter().any(|c| c.kind == MON_CRUSADER_KIND && c.dest_tile == CRUS_SUB_BLESSING && c.target_uid == hp_priest as i16));
    assert!(!execute_crusader_skill_rs(&mut b, hp_priest, hp_priest as i16, CRUS_SUB_BLESSING));

    assert!(execute_crusader_skill_rs(&mut b, hp_priest, ally1 as i16, CRUS_SUB_BLESSING));
    assert_eq!(b.actors[hp_priest].crus_blessing_cd, 2);
    assert_eq!(b.actors[hp_priest].ap, 5);
    assert_eq!(b.actors[hp_priest].fat, 58);
    assert_eq!(b.actors[ally1].crus_blessed_turns, 2);
    assert_eq!(b.actors[ally1].effective_blessed_msk(), 20);
    assert_eq!(b.actors[ally1].bleed_stacks, 0);
    assert_eq!(b.actors[ally1].effects & EFF_SLEEPING, 0);
    assert_ne!(b.actors[ally1].effects & EFF_CRUS_WARD, 0, "unrelated shield preserved");
    assert_ne!(b.actors[ally1].effects & EFF_CURSED, 0, "curse preserved");
    assert_ne!(b.actors[ally1].effects2 & EFF2_HAS_FLY_SWARM, 0, "fly swarm not stripped by blessing");

    // Switching target while on CD is blocked.
    assert!(!execute_crusader_skill_rs(&mut b, hp_priest, ally2 as i16, CRUS_SUB_BLESSING));

    // Normal priest refreshing High Priest blessed ally keeps MSk=20!
    b.actors[ally1].crus_blessed_turns = 1;
    assert!(execute_crusader_skill_rs(&mut b, norm_priest, ally1 as i16, CRUS_SUB_BLESSING));
    assert_eq!(b.actors[ally1].crus_blessed_turns, 2);
    assert_eq!(b.actors[ally1].effective_blessed_msk(), 20);
}

#[test]
fn r14_157_inspiration_grants_3ap_on_first_cast_uses_two_and_no_cooldown() {
    let mut b = make_crusader_arena();
    let pal = add_actor(&mut b, 1, 5, 5);
    b.actors[pal].tac_abil_mask |= TAC_CRUS_INSPIRATION;
    let ally = add_actor(&mut b, 1, 7, 5);
    b.actors[ally].ap = 3;
    b.actors[ally].fat = 55;
    b.actors[ally].pri_ap = 4;
    let ally_done = add_actor(&mut b, 1, 6, 5);
    b.actors[ally_done].ap = 0;
    b.actors[ally_done].is_turn_done = 1;

    assert!(execute_crusader_skill_rs(&mut b, pal, ally as i16, CRUS_SUB_INSPIRATION));
    assert_eq!(b.actors[ally].dynamic_ap_max(), 12, "Holy Prayer raises dynamic_ap_max 9 -> 12");
    assert_eq!(b.actors[ally].ap, 6, "First cast grants immediate +3 AP when !is_turn_done");
    assert_eq!(b.actors[ally].fat, 33, "Fat 55 -> 33");
    assert_eq!(b.actors[ally].crus_prayer_turns, 2);
    assert_eq!(b.actors[pal].crus_inspiration_uses, 1);

    // Ally now has 6 AP and CAN perform its 4 AP primary attack (add adjacent foe first).
    let foe = add_actor(&mut b, 0, 8, 5);
    let _ = foe;
    let ally_cands = generate_candidates_unpruned_rs(&b, ally);
    assert!(ally_cands.iter().any(|c| c.kind == ATTACK_PRIMARY_KIND));

    // 2nd cast on already-prayed ally refreshes turns without double-granting AP; 3rd is blocked.
    assert!(execute_crusader_skill_rs(&mut b, pal, ally as i16, CRUS_SUB_INSPIRATION));
    assert_eq!(b.actors[ally].ap, 6, "Refresh does not double-grant +3 AP");
    assert_eq!(b.actors[pal].crus_inspiration_uses, 0);
    b.actors[pal].ap = 9;
    assert!(!execute_crusader_skill_rs(&mut b, pal, ally as i16, CRUS_SUB_INSPIRATION));

    // Cast on an ally whose turn is already done raises dynamic_ap_max (+3) without adding current-turn AP.
    b.actors[pal].crus_inspiration_uses = 1;
    assert!(execute_crusader_skill_rs(&mut b, pal, ally_done as i16, CRUS_SUB_INSPIRATION));
    assert_eq!(b.actors[ally_done].dynamic_ap_max(), 12);
    assert_eq!(b.actors[ally_done].ap, 0);
}

#[test]
fn crusader_rebalance_dr_holy_prayer_unbake_zeal_fear_immunity_and_pale_banner() {
    let mut b = make_crusader_arena();
    let atk = add_actor(&mut b, 0, 5, 5);
    let def = add_actor(&mut b, 1, 6, 5);
    b.actors[atk].dmg_min = 100;
    b.actors[atk].dmg_max = 100;
    b.actors[atk].dir_mult = 1.0;
    b.actors[atk].arm_mult = 1.0;
    b.actors[atk].msk = 95;
    b.actors[def].mdef = 0;
    b.actors[def].body_arm = 0;
    b.actors[def].body_arm_max = 0;
    b.actors[def].head_arm = 0;
    b.actors[def].head_arm_max = 0;

    let prof = AttackProfile::primary_of(&b.actors[atk]);
    let base_dmg = expected_damage_against(&b, atk, def, &prof).0;

    // 1. Light Shield: -15% DR (0.85x)
    b.actors[def].crus_light_shield_turns = 1;
    let ls_dmg = expected_damage_against(&b, atk, def, &prof).0;
    assert!((ls_dmg / base_dmg - 0.85).abs() < 0.02, "Light Shield expected 0.85x, got {}", ls_dmg / base_dmg);
    b.actors[def].crus_light_shield_turns = 0;

    // 2. Holy Prayer: DR removed (1.0x), +3 AP in dynamic_ap_max & unbake round-trip
    b.actors[def].crus_prayer_turns = 2;
    let pr_dmg = expected_damage_against(&b, atk, def, &prof).0;
    assert!((pr_dmg / base_dmg - 1.0).abs() < 0.02, "Holy Prayer must have 1.0x DR, got {}", pr_dmg / base_dmg);
    b.actors[def].ap_max = 12; // live baked AP max with Holy Prayer active
    b.actors[def].unbake_live_actor_stats(true, false, false, false, false, false);
    assert_eq!(b.actors[def].ap_max, 9);
    assert_eq!(b.actors[def].dynamic_ap_max(), 12);
    b.actors[def].crus_prayer_turns = 0;

    // 3. Cleansed Zeal: -10% DR (0.90x), cleanses fear debuffs, blocks wail & Fearsome
    b.actors[def].crus_zeal_turns = 2;
    let zl_dmg = expected_damage_against(&b, atk, def, &prof).0;
    assert!((zl_dmg / base_dmg - 0.90).abs() < 0.02, "Cleansed Zeal expected 0.90x, got {}", zl_dmg / base_dmg);

    // Wail & Fearsome blocked while Cleansed Zeal is active
    b.expected_afterstate_mode = true;
    b.actors[def].brav = 10; // would always fail morale checks without immunity
    b.actors[def].morale = MORALE_STEADY;
    b.actors[atk].tac_abil_mask |= TAC_RF_WAIL;
    b.actors[atk].ap = 9;
    assert!(execute_rf_wail_rs(&mut b, atk, def));
    assert_eq!(b.actors[def].morale, MORALE_STEADY, "Cleansed Zeal blocks RF Wail morale drop");
    assert!(!b.actors[def].pale.malaise, "Cleansed Zeal blocks Grieving Malaise");

    // Cleanse Ally recognizes and strips malaise + wail shaken
    b.actors[def].crus_zeal_turns = 0;
    b.actors[def].pale.malaise = true;
    b.actors[def].pale.shaken_stacks = 2;
    assert!(crate::policy::crusader::has_crusader_cleanse_ally_debuff(&b.actors[def]));
    assert!(b.actors[def].cleanse_cleanse_ally());
    assert!(!b.actors[def].pale.malaise && b.actors[def].pale.shaken_stacks == 0);

    // 4. weapon.pale_battle_standard sets FL2_HAS_BANNER in snapshot parser
    let snap = json!({
        "round": 1, "activeActorId": 1,
        "map": {"width": 4, "height": 4, "tiles": [
            [1, 1, 0, 0, 0, 0, 0]
        ]},
        "actors": [{
            "id": 1, "faction": 1, "isPlayer": true, "x": 1, "y": 1,
            "hp": 80, "hpMax": 80, "ap": 9, "apMax": 9,
            "brav": 90, "msk": 70, "mdef": 15, "rdef": 10, "fat": 0, "fatMax": 100,
            "items": {"main": {"id": "weapon.pale_battle_standard", "dmgMin": 70, "dmgMax": 90}}
        }]
    });
    let st = parse_snapshot_json(&snap.to_string(), 1).expect("pale banner snap");
    assert_ne!(st.actors[0].flags2 & FL2_HAS_BANNER, 0, "weapon.pale_battle_standard must set FL2_HAS_BANNER");
}

#[test]
fn r14_158_cleanse_ally_both_sides_no_self_and_narrow_list() {
    let mut b = make_crusader_arena();
    let monk = add_actor(&mut b, 1, 5, 5);
    b.actors[monk].tac_abil_mask |= TAC_CRUS_CLEANSE;
    let ally = add_actor(&mut b, 1, 6, 5);
    b.actors[monk].bleed_stacks = 2;
    b.actors[ally].bleed_stacks = 2;
    b.actors[ally].effects2 |= EFF2_HAS_FLY_SWARM;
    b.actors[ally].effects |= EFF_CURSED | EFF_SLEEPING | EFF_CHARMED;
    b.actors[ally].curse_turns = 2;

    // No self.
    assert!(!execute_crusader_skill_rs(&mut b, monk, monk as i16, CRUS_SUB_CLEANSE));
    let cands = generate_candidates_unpruned_rs(&b, monk);
    assert!(!cands.iter().any(|c| c.kind == MON_CRUSADER_KIND && c.dest_tile == CRUS_SUB_CLEANSE && c.target_uid == monk as i16));

    let mut b_both = b.fast_clone(1);
    assert!(execute_crusader_skill_rs(&mut b_both, monk, ally as i16, CRUS_SUB_CLEANSE));
    assert_eq!(b_both.actors[monk].bleed_stacks, 0);
    assert_eq!(b_both.actors[ally].bleed_stacks, 0);
    assert_eq!(b_both.actors[ally].effects2 & EFF2_HAS_FLY_SWARM, 0);
    assert_ne!(b_both.actors[ally].effects & EFF_CURSED, 0, "curse preserved");
    assert_ne!(b_both.actors[ally].effects & EFF_CHARMED, 0, "charm preserved");
    assert_ne!(b_both.actors[ally].effects & EFF_SLEEPING, 0, "sleeping preserved");
    assert_eq!(b_both.actors[monk].crus_zeal_turns, 2);
    assert_eq!(b_both.actors[ally].crus_zeal_turns, 2);
    assert_eq!(b_both.actors[monk].crus_cleanse_cd, 3);
    assert!(!execute_crusader_skill_rs(&mut b_both, monk, ally as i16, CRUS_SUB_CLEANSE));

    // Self-only cleanse emits adjacent clean ally and cleanses caster.
    let mut b_self = make_crusader_arena();
    let m2 = add_actor(&mut b_self, 1, 5, 5);
    b_self.actors[m2].tac_abil_mask |= TAC_CRUS_CLEANSE;
    b_self.actors[m2].bleed_stacks = 1;
    let clean_ally = add_actor(&mut b_self, 1, 6, 5);
    let _dummy_foe = add_actor(&mut b_self, 0, 0, 0);
    let c_self = generate_candidates_unpruned_rs(&b_self, m2);
    assert!(c_self.iter().any(|c| c.kind == MON_CRUSADER_KIND && c.dest_tile == CRUS_SUB_CLEANSE && c.target_uid == clean_ally as i16));
    let (ec_self, nec_self) = generate_enemy_bc_cands_v6(&b_self, m2);
    assert!(ec_self[..nec_self].iter().any(|c| c.sub_op == ESUB_CRUS_CLEANSE && c.target_uid == clean_ally as i16));
    assert!(execute_crusader_skill_rs(&mut b_self, m2, clean_ally as i16, CRUS_SUB_CLEANSE));
    assert_eq!(b_self.actors[m2].bleed_stacks, 0);
    assert_eq!(b_self.actors[m2].crus_zeal_turns, 2);
    assert_eq!(b_self.actors[clean_ally].crus_zeal_turns, 2);
}

#[test]
fn r14_159_flagellate_hp_bands_fat_clamp_poison_order_and_morale() {
    for (hp, expect_ok) in [(15, false), (16, true), (25, true), (26, true)] {
        let mut b = make_crusader_arena();
        let m = add_actor(&mut b, 1, 5, 5);
        b.actors[m].tac_abil_mask |= TAC_CRUS_FLAGELLATE;
        b.actors[m].hp = hp;
        let _dummy_foe = add_actor(&mut b, 0, 0, 0);
        let cands = generate_candidates_unpruned_rs(&b, m);
        assert_eq!(cands.iter().any(|c| c.kind == MON_CRUSADER_KIND && c.dest_tile == CRUS_SUB_FLAGELLATE), expect_ok, "planB hp={}", hp);
        let (ec, nec) = generate_enemy_bc_cands_v6(&b, m);
        assert_eq!(ec[..nec].iter().any(|c| c.sub_op == ESUB_CRUS_FLAGELLATE), expect_ok, "ebc6 hp={}", hp);
        assert_eq!(execute_crusader_skill_rs(&mut b, m, -1, CRUS_SUB_FLAGELLATE), expect_ok, "exec hp={}", hp);
    }

    // Exact Table 08 values: 100/40 -> 94/20, bleed + first poison only, no Confident forced, CD=3.
    let mut b = make_crusader_arena();
    let m = add_actor(&mut b, 1, 5, 5);
    b.actors[m].tac_abil_mask |= TAC_CRUS_FLAGELLATE;
    b.actors[m].hp = 100;
    b.actors[m].fat = 40;
    b.actors[m].morale = MORALE_WAVERING;
    b.actors[m].bleed_stacks = 2;
    b.actors[m].spider_poison_turns = 2;
    b.actors[m].effects2 |= EFF2_SPIDER_POISON;
    b.actors[m].poison_turns = 2;
    b.actors[m].effects |= EFF_POISONED;

    assert!(execute_crusader_skill_rs(&mut b, m, -1, CRUS_SUB_FLAGELLATE));
    assert_eq!(b.actors[m].hp, 94);
    assert_eq!(b.actors[m].fat, 20);
    assert_eq!(b.actors[m].bleed_stacks, 0);
    assert_eq!(b.actors[m].spider_poison_turns, 0, "spider poison cleared first");
    assert_eq!(b.actors[m].poison_turns, 2, "goblin poison preserved (only 1 poison cleared)");
    assert_eq!(b.actors[m].crus_fervor_turns, 2);
    assert_eq!(b.actors[m].kf_turns, 0);
    assert_ne!(b.actors[m].morale, MORALE_CONFIDENT, "must NOT force Confident");
    assert_eq!(b.actors[m].crus_flagellate_cd, 3);
    assert!(!execute_crusader_skill_rs(&mut b, m, -1, CRUS_SUB_FLAGELLATE));

    // Fatigue < 20 clamps to 0.
    b.actors[m].crus_flagellate_cd = 0;
    b.actors[m].fat = 12;
    assert!(execute_crusader_skill_rs(&mut b, m, -1, CRUS_SUB_FLAGELLATE));
    assert_eq!(b.actors[m].fat, 0);
}

#[test]
fn r14_160_indictment_round_uses_refresh_and_xbow_single_charge() {
    let mut b = make_crusader_arena();
    b.round = 2;
    let wh = add_actor(&mut b, 1, 2, 5);
    b.actors[wh].tac_abil_mask |= TAC_CRUS_INDICTMENT;
    b.actors[wh].fat = 40;
    let e1 = add_actor(&mut b, 0, 6, 5);
    let e2 = add_actor(&mut b, 0, 7, 5);

    assert!(execute_crusader_skill_rs(&mut b, wh, e1 as i16, CRUS_SUB_INDICTMENT));
    assert_eq!(b.actors[wh].ap, 9);
    assert_eq!(b.actors[wh].fat, 48);
    assert_eq!(b.actors[wh].crus_indict_uses, 1);
    assert_eq!(b.actors[wh].crus_indict_last_round, 2);
    assert_eq!(b.actors[e1].crus_indicted_turns, 2);

    // Same-turn switch target is blocked.
    assert!(!execute_crusader_skill_rs(&mut b, wh, e2 as i16, CRUS_SUB_INDICTMENT));
    let (ec, nec) = generate_enemy_bc_cands_v6(&b, wh);
    assert!(!ec[..nec].iter().any(|c| c.sub_op == ESUB_CRUS_INDICTMENT));

    // Next round refresh on already-indicted target IS allowed; 3rd cast blocked.
    b.round = 3;
    b.actors[e1].crus_indicted_turns = 1;
    assert!(execute_crusader_skill_rs(&mut b, wh, e1 as i16, CRUS_SUB_INDICTMENT));
    assert_eq!(b.actors[e1].crus_indicted_turns, 2);
    assert_eq!(b.actors[wh].crus_indict_uses, 0);
    b.round = 4;
    assert!(!execute_crusader_skill_rs(&mut b, wh, e2 as i16, CRUS_SUB_INDICTMENT));

    // Profane Crossbow HP 4 rejected, HP 5 accepted, Fat 20 single-charged.
    let mut bx = make_crusader_arena();
    let xb = add_actor(&mut bx, 1, 2, 5);
    bx.actors[xb].tac_abil_mask |= TAC_CRUS_INDICTMENT;
    bx.actors[xb].effects2 |= EFF2_CRUS_INDICT_XBOW;
    bx.actors[xb].fat = 40;
    bx.actors[xb].hp = 4;
    set_slot(&mut bx.actors[xb], SSID_CRUS_INDICTMENT, 0, 20, 1, 8, true);
    let tgt = add_actor(&mut bx, 0, 6, 5);
    assert!(!execute_crusader_skill_rs(&mut bx, xb, tgt as i16, CRUS_SUB_INDICTMENT));

    bx.actors[xb].hp = 5;
    assert!(execute_crusader_skill_rs(&mut bx, xb, tgt as i16, CRUS_SUB_INDICTMENT));
    assert_eq!(bx.actors[xb].hp, 1);
    assert_eq!(bx.actors[xb].fat, 60, "single-charged 20 Fat, no double charge");
}

#[test]
fn r14_161_holy_smite_stacks_miss_armor_only_lethal_and_undead_bonus() {
    let mut b = make_crusader_arena();
    let pal = add_actor(&mut b, 1, 5, 5);
    b.actors[pal].tac_abil_mask |= TAC_CRUS_HOLY_SMITE;
    b.actors[pal].msk = 95;
    b.actors[pal].r1_msk_unbaked = 95.0;
    b.actors[pal].dmg_min = 10;
    b.actors[pal].dmg_max = 10;
    b.actors[pal].dir_mult = 0.0;
    b.actors[pal].holy_wrath_known = true;
    b.actors[pal].holy_wrath = 1;
    // Root slot was unusable when stacks=1; later gaining stack 2 MUST unlock it!
    set_slot(&mut b.actors[pal], SSID_CRUS_HOLY_SMITE, 4, 18, 1, 1, false);
    let living = add_actor(&mut b, 0, 6, 5);
    b.actors[living].effects2 |= EFF2_CRUS_UD_KNOWN;
    assert!(!execute_crusader_skill_rs(&mut b, pal, living as i16, CRUS_SUB_HOLY_SMITE));

    // With 2 stacks, bypasses stale !SSLOT_FL_USABLE root flag.
    b.actors[pal].holy_wrath = 2;
    let cands = generate_candidates_unpruned_rs(&b, pal);
    assert!(cands.iter().any(|c| c.kind == MON_CRUSADER_KIND && c.dest_tile == CRUS_SUB_HOLY_SMITE));

    // Miss still spends 2 stacks and applies NO bonus/burn/stagger.
    let mut b_miss = b.fast_clone(1);
    b_miss.actors[pal].msk = 5;
    b_miss.actors[pal].r1_msk_unbaked = 5.0;
    b_miss.actors[living].mdef = 100;
    b_miss.actors[living].r1_mdef_unbaked = 100.0;
    assert!(execute_crusader_skill_rs(&mut b_miss, pal, living as i16, CRUS_SUB_HOLY_SMITE));
    assert_eq!(b_miss.actors[pal].holy_wrath, 0, "miss still consumes 2 stacks");
    assert_eq!(b_miss.actors[living].hp, 100);
    assert_eq!(b_miss.actors[living].crus_baptism_burn_turns, 0);
    assert_eq!(b_miss.actors[living].stagger_turns, 0);

    // Armor-only hit vs living triggers +28 direct dmg + Baptism Burn + Stagger.
    let mut b_arm = b.fast_clone(2);
    b_arm.actors[living].body_arm = 100;
    b_arm.actors[living].body_arm_max = 100;
    b_arm.actors[living].head_arm = 100;
    b_arm.actors[living].head_arm_max = 100;
    b_arm.actors[living].crus_baptism_burn_turns = 1; // holy_smite must NOT overwrite existing burn
    assert!(execute_crusader_skill_rs(&mut b_arm, pal, living as i16, CRUS_SUB_HOLY_SMITE));
    assert_eq!(b_arm.actors[living].hp, 72, "armor-only hit + 28 direct dmg vs living");
    assert_eq!(b_arm.actors[living].crus_baptism_burn_turns, 1, "does NOT overwrite existing burn");
    assert_ne!(b_arm.actors[living].effects & EFF_STAGGERED, 0);

    // Special undead hit triggers +35 direct dmg + Baptism Burn + Stagger.
    let mut b_ud = b.fast_clone(3);
    b_ud.actors[living].effects2 |= EFF2_CRUS_UD_TARGET;
    b_ud.actors[living].body_arm = 100;
    b_ud.actors[living].body_arm_max = 100;
    b_ud.actors[living].head_arm = 100;
    b_ud.actors[living].head_arm_max = 100;
    assert!(execute_crusader_skill_rs(&mut b_ud, pal, living as i16, CRUS_SUB_HOLY_SMITE));
    assert_eq!(b_ud.actors[living].hp, 65, "armor-only hit + 35 direct dmg vs undead");
    assert_eq!(b_ud.actors[living].crus_baptism_burn_turns, 2);
    assert_ne!(b_ud.actors[living].effects & EFF_STAGGERED, 0);

    // Lethal first hit applies NO bonus burn/stagger.
    let mut b_l = b.fast_clone(4);
    b_l.actors[pal].dmg_min = 40;
    b_l.actors[pal].dmg_max = 40;
    b_l.actors[pal].dir_mult = 1.0;
    b_l.actors[living].hp = 15;
    assert!(execute_crusader_skill_rs(&mut b_l, pal, living as i16, CRUS_SUB_HOLY_SMITE));
    assert!(!b_l.actors[living].alive());
    assert_eq!(b_l.actors[living].crus_baptism_burn_turns, 0);
    assert_eq!(b_l.actors[living].stagger_turns, 0);
}

#[test]
fn r14_table05_no_illegal_same_turn_cooldown_repeats_and_inspiration_allows_second() {
    let mut b = make_crusader_arena();
    let caster = add_actor(&mut b, 1, 5, 5);
    b.actors[caster].tac_abil_mask |= TAC_CRUS_BLESSING
        | TAC_CRUS_SANCTIFY
        | TAC_CRUS_MERCY
        | TAC_CRUS_INSPIRATION;
    let ally1 = add_actor(&mut b, 1, 6, 5);
    let ally2 = add_actor(&mut b, 1, 7, 5);
    let foe_ud = add_actor(&mut b, 0, 3, 5);
    b.actors[foe_ud].effects2 |= EFF2_CRUS_UD_KNOWN | EFF2_CRUS_UD_TARGET;
    let foe2 = add_actor(&mut b, 0, 2, 5);
    b.actors[foe2].effects2 |= EFF2_CRUS_UD_KNOWN | EFF2_CRUS_UD_TARGET;

    // Cooldown skills: 0 illegal same-turn repeats even across different targets.
    for sub_op in [ESUB_CRUS_BLESSING, ESUB_CRUS_SANCTIFY, ESUB_CRUS_MERCY] {
        let mut s = b.fast_clone(50 + sub_op as u64);
        let (ec1, n1) = generate_enemy_bc_cands_v6(&s, caster);
        let c1 = ec1[..n1].iter().copied().find(|c| c.sub_op == sub_op).expect("first cast present");
        assert_eq!(execute_enemy_bc_cand(&mut s, caster, &c1), 1);
        s.actors[caster].ap = 9;
        s.actors[caster].fat = 0;
        let (ec2, n2) = generate_enemy_bc_cands_v6(&s, caster);
        assert!(
            !ec2[..n2].iter().any(|c| c.sub_op == sub_op),
            "sub_op={} must NOT regenerate on same turn while on cooldown",
            sub_op
        );
    }

    // Inspiration (UsesLeft=2, no cooldown): 2nd cast stays legal, 3rd blocked.
    let mut s_ins = b.fast_clone(99);
    let (ec1, n1) = generate_enemy_bc_cands_v6(&s_ins, caster);
    let c1 = ec1[..n1].iter().copied().find(|c| c.sub_op == ESUB_CRUS_INSPIRATION).expect("1st insp");
    assert_eq!(execute_enemy_bc_cand(&mut s_ins, caster, &c1), 1);
    s_ins.actors[caster].ap = 9;
    let (ec2, n2) = generate_enemy_bc_cands_v6(&s_ins, caster);
    let c2 = ec2[..n2].iter().copied().find(|c| c.sub_op == ESUB_CRUS_INSPIRATION).expect("2nd insp legal");
    assert_eq!(execute_enemy_bc_cand(&mut s_ins, caster, &c2), 1);
    s_ins.actors[caster].ap = 9;
    let (ec3, n3) = generate_enemy_bc_cands_v6(&s_ins, caster);
    assert!(!ec3[..n3].iter().any(|c| c.sub_op == ESUB_CRUS_INSPIRATION), "3rd insp blocked");

    // Verify on_actor_turn_end does not prematurely decrement turn-start cooldowns.
    let mut s_cd = b.fast_clone(100);
    assert!(execute_crusader_skill_rs(&mut s_cd, caster, ally1 as i16, CRUS_SUB_BLESSING));
    assert_eq!(s_cd.actors[caster].crus_blessing_cd, 2);
    on_actor_turn_end(&mut s_cd, caster);
    let _ = ally2;
    assert_eq!(s_cd.actors[caster].crus_blessing_cd, 2, "decrements on turn start, not turn end");
}
