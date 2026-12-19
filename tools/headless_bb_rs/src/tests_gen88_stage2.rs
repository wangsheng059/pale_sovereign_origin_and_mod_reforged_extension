//! Gen 88 Stage 2 unit tests:
//! - Deterministic `expected_afterstate` prior mode (zero 0/1 miss lottery, lethal/Berserk boundary, Riposte risk)
//! - `EBC3` (64 -> 48 -> 1, 11 family bias slots) backward compatibility, 11-family routing & active skill dual-channel execution

use crate::combat::*;
use crate::policy::*;
use crate::procgen::generate_procedural_battle;
use crate::search::{
    compute_afterstate_rs, compute_g_open_from_state, compute_g_open_from_view,
    compute_public_turn_order_rel, compute_public_turn_order_rel_view,
    effective_expected_afterstate_prior, extract_compact_board_cached,
    extract_compact_board_legacy_clone, extract_public_cands_meta_from_public,
    extract_public_cands_meta_only, extract_public_cands_meta_view,
    extract_public_graph_legacy_clone, extract_public_graph_with_cands,
    set_expected_afterstate_prior, MAX_NN_CANDS,
};
use crate::state::*;

fn read_micro_rollout_family(perks_root: &std::path::Path) -> String {
    let dir = perks_root.join("mod_bg_unique_perks/autopilot");
    let mut out = std::fs::read_to_string(dir.join("micro_rollout.nut"))
        .expect("read micro_rollout.nut");
    for sibling in [
        "planb_templates_and_probe.nut",
        "planb_actor_serializer.nut",
        "planb_perks_serializer.nut",
        "planb_board_serializer.nut",
        "planb_gate_and_legal.nut",
        "planb_client_and_hud.nut",
    ] {
        if let Ok(s) = std::fs::read_to_string(dir.join(sibling)) {
            out.push('\n');
            out.push_str(&s);
        }
    }
    out
}

fn read_frontline_family(perks_root: &std::path::Path) -> String {
    let mut out =
        std::fs::read_to_string(perks_root.join("scripts/ai/bgp_autopilot_frontline.nut"))
            .expect("read bgp_autopilot_frontline.nut");
    let dir = perks_root.join("mod_bg_unique_perks/autopilot");
    for sibling in [
        "frontline_planb_atomic_eval.nut",
        "frontline_opening_and_rescue_eval.nut",
        "frontline_stances_and_move_eval.nut",
        "frontline_exec_modes.nut",
    ] {
        if let Ok(s) = std::fs::read_to_string(dir.join(sibling)) {
            out.push('\n');
            out.push_str(&s);
        }
    }
    out
}

#[test]
fn test_g88_expected_afterstate_zero_miss_lottery() {
    // Build a clean 1v1 melee duel where attacker has exact 85% hit chance against an unarmored target.
    let mut b = generate_procedural_battle(88201, 1, 0, 1);
    b.n_actors = 2;
    b.occ_actor.fill(-1);
    b.corpse_tile.fill(0);
    b.fire_tile_turns.fill(0);

    let t0 = (b.map.width / 2) * b.map.height + (b.map.height / 2);
    let t1 = b.map.neighbors[t0]
        .iter()
        .copied()
        .find(|&nb| nb >= 0 && b.map.static_blocked[nb as usize] == 0)
        .expect("adjacent tile") as usize;
    b.map = {
        let mut m = (*b.map).clone();
        m.levels[t0] = 0;
        m.levels[t1] = 0;
        m.bad_terrain[t0] = 0;
        m.bad_terrain[t1] = 0;
        std::sync::Arc::new(m)
    };

    let mut atk = FlatActor::default();
    atk.uid = 0;
    atk.side = 0;
    atk.orig_side = 0;
    atk.faction = 1;
    atk.tile = t0 as i16;
    atk.hp = 100;
    atk.hp_max = 100;
    atk.ap = 4; // Exactly 1 swing
    atk.ap_max = 9;
    atk.fat = 0;
    atk.fat_max = 100;
    atk.msk = 90;
    atk.r1_msk_unbaked = 90.0;
    atk.mdef = 10;
    atk.base_mdef = 10;
    atk.r1_mdef_unbaked = 10.0;
    atk.rdef = 10;
    atk.base_rdef = 10;
    atk.r1_rdef_unbaked = 10.0;
    atk.brav = 60;
    atk.init = 100;
    atk.dmg_min = 40;
    atk.dmg_max = 60;
    atk.dir_mult = 0.35;
    atk.arm_mult = 1.0;
    atk.head_chance = 25;
    atk.head_mult = 1.5;
    atk.pri_ap = 4;
    atk.pri_fat = 10;
    atk.pri_min_r = 1;
    atk.pri_max_r = 1;
    atk.pri_is_wep = 1;
    atk.perks = PERK_BERSERK;
    atk.flags = FL_ALIVE;
    atk.morale = MORALE_STEADY;
    atk.dmg_tot_mult = 1.0;
    atk.dmg_reg_mult = 1.0;
    atk.melee_mult = 1.0;
    atk.ranged_mult = 1.0;
    atk.recv_tot = 1.0;
    atk.recv_melee = 1.0;
    atk.recv_ranged = 1.0;
    atk.recv_reg = 1.0;
    atk.recv_arm = 1.0;
    atk.vision = 7;

    let mut tgt = FlatActor::default();
    tgt.uid = 1;
    tgt.side = 1;
    tgt.orig_side = 1;
    tgt.faction = 2;
    tgt.tile = t1 as i16;
    tgt.hp = 100;
    tgt.hp_max = 100;
    tgt.body_arm = 40;
    tgt.body_arm_max = 40;
    tgt.head_arm = 40;
    tgt.head_arm_max = 40;
    tgt.ap = 9;
    tgt.ap_max = 9;
    tgt.fat = 0;
    tgt.fat_max = 100;
    tgt.msk = 70;
    tgt.r1_msk_unbaked = 70.0;
    tgt.mdef = 5; // 90 - 5 = exact 85% hitchance!
    tgt.base_mdef = 5;
    tgt.r1_mdef_unbaked = 5.0;
    tgt.rdef = 5;
    tgt.base_rdef = 5;
    tgt.r1_rdef_unbaked = 5.0;
    tgt.brav = 60;
    tgt.init = 90;
    tgt.dmg_min = 35;
    tgt.dmg_max = 45;
    tgt.dir_mult = 0.25;
    tgt.arm_mult = 1.0;
    tgt.head_chance = 25;
    tgt.head_mult = 1.5;
    tgt.pri_ap = 4;
    tgt.pri_fat = 10;
    tgt.pri_min_r = 1;
    tgt.pri_max_r = 1;
    tgt.pri_is_wep = 1;
    tgt.flags = FL_ALIVE;
    tgt.morale = MORALE_STEADY;
    tgt.dmg_tot_mult = 1.0;
    tgt.dmg_reg_mult = 1.0;
    tgt.melee_mult = 1.0;
    tgt.ranged_mult = 1.0;
    tgt.recv_tot = 1.0;
    tgt.recv_melee = 1.0;
    tgt.recv_ranged = 1.0;
    tgt.recv_arm = 1.0;
    tgt.vision = 7;

    b.actors[0] = atk;
    b.actors[1] = tgt;
    b.occ_actor[t0] = 0;
    b.occ_actor[t1] = 1;
    b.active_uid = 0;
    b.round = 2;

    let prof = AttackProfile::primary_of(&b.actors[0]);
    let hc = calc_hitchance(&b, 0, 1, &prof);
    assert_eq!(hc, 85, "Setup must yield exact 85% hit chance, got {hc}");

    let cand_atk = CandidateAction {
        kind: 10, // Primary attack on target_uid = 1
        slot_idx: -1,
        dest_tile: t0 as i16,
        target_uid: 1,
        prio_q: 0,
    };

    // 1. Expected afterstate mode: across 200 seeds, ZERO misses and 100% bit-identical damage!
    let mut ref_hp: Option<i16> = None;
    let mut ref_body: Option<i16> = None;
    let mut ref_head: Option<i16> = None;
    for seed in 1u64..=200 {
        let sp = compute_afterstate_rs(&b, 0, &cand_atk, REGIME_DEFAULT, seed * 7919, false, true);
        assert!(
            !sp.expected_afterstate_mode,
            "compute_afterstate_rs must clear expected_afterstate_mode before returning"
        );
        let d_hp = 100 - sp.actors[1].hp;
        let d_body = 40 - sp.actors[1].body_arm;
        let d_head = 40 - sp.actors[1].head_arm;
        assert!(
            d_hp > 0 && d_body > 0 && d_head > 0,
            "85% attack in expected_afterstate mode must NEVER yield 0-damage miss (seed={seed}, d_hp={d_hp}, d_body={d_body}, d_head={d_head})"
        );
        // Must NOT trigger Berserk when expected remaining HP > 0
        assert!(sp.actors[1].alive() && sp.actors[0].berserk_spent == 0);
        if let Some(rh) = ref_hp {
            assert_eq!(sp.actors[1].hp, rh, "HP must be seed-invariant in expected mode");
            assert_eq!(sp.actors[1].body_arm, ref_body.unwrap(), "Body arm must be seed-invariant");
            assert_eq!(sp.actors[1].head_arm, ref_head.unwrap(), "Head arm must be seed-invariant");
        } else {
            ref_hp = Some(sp.actors[1].hp);
            ref_body = Some(sp.actors[1].body_arm);
            ref_head = Some(sp.actors[1].head_arm);
        }
    }

    // 2. Stochastic legacy mode (expected_afterstate = false): some seeds out of 200 MUST miss (0 damage),
    // confirming Gen 87 baseline dual-track isolation!
    let mut n_stoch_miss = 0usize;
    for seed in 1u64..=200 {
        let sp = compute_afterstate_rs(&b, 0, &cand_atk, REGIME_DEFAULT, seed * 7919, false, false);
        if sp.actors[1].hp == 100 && sp.actors[1].body_arm == 40 && sp.actors[1].head_arm == 40 {
            n_stoch_miss += 1;
        }
    }
    assert!(
        n_stoch_miss >= 10 && n_stoch_miss <= 60,
        "Stochastic mode should observe ~15% misses over 200 seeds, got {n_stoch_miss}"
    );

    // 3. Expected lethal threshold: when target HP <= expected HP damage, target dies & triggers Berserk!
    let mut b_kill = b.fast_clone(1);
    b_kill.actors[1].hp = 12;
    b_kill.actors[1].body_arm = 0;
    b_kill.actors[1].head_arm = 0;
    b_kill.actors[0].ap = 4;
    let sp_kill = compute_afterstate_rs(&b_kill, 0, &cand_atk, REGIME_DEFAULT, 42, false, true);
    assert!(!sp_kill.actors[1].alive(), "Expected lethal attack must kill target");
    assert_eq!(sp_kill.actors[0].berserk_spent, 1, "Expected kill must trigger Berserk");

    // 4. Riposte risk: low-hit attack against active Riposte reflects expected counterattack damage onto attacker!
    let mut b_rip = b.fast_clone(2);
    b_rip.actors[1].effects |= EFF_RIPOSTE;
    b_rip.actors[1].mdef = 55; // 90 - 55 = 35% hit -> 65% miss -> Riposte counterattack risk!
    b_rip.actors[1].base_mdef = 55;
    b_rip.actors[1].r1_mdef_unbaked = 55.0;
    let sp_rip = compute_afterstate_rs(&b_rip, 0, &cand_atk, REGIME_DEFAULT, 123, false, true);
    assert!(
        sp_rip.actors[0].hp < 100,
        "35% attack into Riposte must reflect expected Riposte self-damage onto attacker (got hp={})",
        sp_rip.actors[0].hp
    );

    // 5. Global toggle roundtrip check
    let prev = set_expected_afterstate_prior(true);
    assert!(effective_expected_afterstate_prior());
    let _ = set_expected_afterstate_prior(prev);
}

#[test]
#[ignore = "heavy throughput/full-battle benchmark; run with cargo test --release -- --ignored"]
fn test_g88_ebc_v4_11families_and_active_skills_cand_exec() {
    use crate::enemy_bc::*;
    use std::path::Path;

    let _ebc_guard = lock_ebc_for_test();
    set_ebc_runtime_params(0.55, 0.25);

    // 1. EBC3 (64 -> 48 -> 1 + 11x16 = 3,345 params = 13,388 B < 15 KB) roundtrip & bit-exact fast path across all 11 families!
    assert_eq!(EBC_PARAM_COUNT, 3345, "EBC3 param count must equal 3,345");
    let mut m3 = EnemyBcModel::default();
    assert_eq!(m3.feat_dim, 64);
    assert_eq!(m3.hidden_dim, 48);
    assert_eq!(m3.num_families, 11);
    for h in 0..EBC_HIDDEN_DIM {
        m3.b1[h] = ((h as f32) - 24.0) * 0.01;
        m3.w2[h] = if h % 2 == 0 { 0.14 } else { -0.11 };
        for j in 0..EBC_FEAT_DIM {
            m3.w1[h][j] = (((h * 11 + j * 17) % 23) as f32) * 0.004 - 0.04;
        }
    }
    for f in 0..EBC_NUM_FAMILIES {
        for a in 0..EBC_NUM_ACT_TYPES {
            m3.fam_act_bias[f][a] = ((f as f32) * 0.03) - ((a as f32) * 0.01);
        }
    }
    let bytes3 = m3.to_bytes();
    assert_eq!(bytes3.len(), 13388, "EBC3 binary must be exact 13,388 bytes (< 15 KB L1)");
    assert!(bytes3.len() < 15 * 1024);
    let m3_dec = EnemyBcModel::from_bytes(&bytes3).expect("decode EBC3");
    assert_eq!(m3_dec.feat_dim, 64);
    assert_eq!(m3_dec.hidden_dim, 48);
    assert_eq!(m3_dec.num_families, 11);

    let mut base_f = [0.0f32; 21];
    for j in 0..14 {
        base_f[j] = 0.2 + (j as f32) * 0.04;
    }
    for fam in 0..EBC_NUM_FAMILIES {
        let mut bf = base_f;
        bf[14 + ebc_coarse_fam(fam)] = 1.0;
        let bz = m3_dec.precompute_turn_hidden(&bf, fam);
        for act in 0..EBC_NUM_ACT_TYPES {
            let mut feat = [0.0f32; EBC_FEAT_DIM];
            feat[..21].copy_from_slice(&bf);
            feat[21 + act] = 1.0;
            for j in 37..EBC_FEAT_DIM {
                feat[j] = ((j * 7 + act * 3) % 11) as f32 * 0.08 - 0.2;
            }
            let s_full = m3_dec.score_cand(fam, act, &feat);
            let s_fast = m3_dec.score_cand_with_base(fam, act, &bz, &feat);
            assert!(
                (s_full - s_fast).abs() < 1e-5,
                "EBC3 precompute_turn_hidden mismatch at fam={fam}, act={act}: {s_full} vs {s_fast}"
            );
        }
    }

    // 2. Verify EBC1 & EBC2 backward compatibility on all 11 families!
    for rel in [
        "../headless_bb/data/enemy_bc_v1.bin",
        "../headless_bb/data/enemy_bc_v2.bin",
        "../headless_bb/data/enemy_bc_v3.bin",
    ] {
        let p = Path::new(rel);
        if p.exists() {
            let raw = std::fs::read(p).expect("read legacy EBC");
            let ml = EnemyBcModel::from_bytes(&raw).expect("decode legacy EBC");
            for fam in 0..EBC_NUM_FAMILIES {
                let mut bf = base_f;
                bf[14 + ebc_coarse_fam(fam)] = 1.0;
                let bz = ml.precompute_turn_hidden(&bf, fam);
                let mut feat = [0.0f32; EBC_FEAT_DIM];
                feat[..21].copy_from_slice(&bf);
                feat[21 + 1] = 1.0;
                let s1 = ml.score_cand(fam, 1, &feat);
                let s2 = ml.score_cand_with_base(fam, 1, &bz, &feat);
                assert!((s1 - s2).abs() < 1e-5, "Legacy {rel} bit-exact failed on fam={fam}");
            }
        }
    }

    // 3. Verify all 11 independent family routings via `infer_enemy_family`!
    let mut u_orc = FlatActor::default();
    u_orc.flags2 |= FL2_HAS_CHARGE;
    assert_eq!(infer_enemy_family(&u_orc), EFAM_ORCS);

    let mut u_necro = FlatActor::default();
    u_necro.flags |= FL_UNDEAD | FL_IS_ZOMBIE;
    assert_eq!(infer_enemy_family(&u_necro), EFAM_NECRO);

    let mut u_draugr = FlatActor::default();
    u_draugr.flags |= FL_UNDEAD;
    u_draugr.bomb_mask |= BOMB_GRAVE_CHILL;
    assert_eq!(infer_enemy_family(&u_draugr), EFAM_ANCIENT);

    let mut u_noble = FlatActor::default();
    u_noble.flags2 |= FL2_HAS_BANNER;
    assert_eq!(infer_enemy_family(&u_noble), EFAM_NOBLES);

    let mut u_nomad = FlatActor::default();
    u_nomad.skills |= SK_THROW_DIRT;
    assert_eq!(infer_enemy_family(&u_nomad), EFAM_NOMADS);

    let mut u_south = FlatActor::default();
    u_south.flags2 |= FL2_HAS_FIREARM;
    assert_eq!(infer_enemy_family(&u_south), EFAM_SOUTHERN);

    let mut u_beast = FlatActor::default();
    u_beast.flags |= FL_BEAST;
    assert_eq!(infer_enemy_family(&u_beast), EFAM_BEASTS);

    let mut u_goblin = FlatActor::default();
    u_goblin.flags |= FL_IS_GOBLIN;
    assert_eq!(infer_enemy_family(&u_goblin), EFAM_GOBLINS);

    let mut u_barb = FlatActor::default();
    u_barb.tac_abil_mask |= TAC_RF_BESTIAL_VIGOR;
    assert_eq!(infer_enemy_family(&u_barb), EFAM_BARBARIANS);

    let mut u_brig = FlatActor::default();
    u_brig.flags |= FL_IS_BOW | FL_IS_RANGED;
    assert_eq!(infer_enemy_family(&u_brig), EFAM_BRIGANDS);

    let mut u_crus = FlatActor::default();
    u_crus.tac_abil_mask |= TAC_CRUS_HOLY_SMITE;
    assert_eq!(infer_enemy_family(&u_crus), EFAM_PALE_CRUSADERS);

    // Helper to build a clean flat test arena with enemy uid=0, ally uid=1, player foe uid=2 (dist 1) & uid=3 (dist 2).
    let make_arena = || -> (FlatBattleState, usize, usize, usize, usize) {
        let mut b = generate_procedural_battle(88202, 1, 0, 1);
        let t0 = (b.map.width / 2) * b.map.height + (b.map.height / 2);
        let t_adj_foe = b.map.neighbors[t0][0] as usize;
        let t_adj_ally = b.map.neighbors[t0][3] as usize;
        let t_dist2_foe = b.map.neighbors[t_adj_foe][0] as usize;
        let t_adj_foe2 = b.map.neighbors[t0][1] as usize;
        b.map = {
            let mut m = (*b.map).clone();
            for &ti in &[t0, t_adj_foe, t_adj_ally, t_dist2_foe, t_adj_foe2] {
                m.levels[ti] = 0;
                m.static_blocked[ti] = 0;
                m.bad_terrain[ti] = 0;
            }
            for dir in 0..6 {
                let nb = m.neighbors[t0][dir];
                if nb >= 0 {
                    m.levels[nb as usize] = 0;
                    m.static_blocked[nb as usize] = 0;
                }
            }
            std::sync::Arc::new(m)
        };
        b.occ_actor.fill(-1);
        b.corpse_tile.fill(0);
        b.fire_tile_turns.fill(0);

        let mk = |uid: u16, side: u8, tile: usize| -> FlatActor {
            let mut a = FlatActor::default();
            a.uid = uid;
            a.side = side;
            a.orig_side = side;
            a.faction = if side == 0 { 1 } else { 2 };
            a.tile = tile as i16;
            a.hp = 120;
            a.hp_max = 120;
            a.body_arm = 80;
            a.body_arm_max = 80;
            a.head_arm = 80;
            a.head_arm_max = 80;
            a.ap = 9;
            a.ap_max = 9;
            a.fat = 0;
            a.fat_max = 120;
            a.msk = 80;
            a.r1_msk_unbaked = 80.0;
            a.mdef = 10;
            a.base_mdef = 10;
            a.r1_mdef_unbaked = 10.0;
            a.rdef = 10;
            a.base_rdef = 10;
            a.r1_rdef_unbaked = 10.0;
            a.brav = 65;
            a.init = 100;
            a.dmg_min = 40;
            a.dmg_max = 60;
            a.arm_mult = 1.0;
            a.dir_mult = 0.30;
            a.pri_ap = 4;
            a.pri_fat = 10;
            a.pri_min_r = 1;
            a.pri_max_r = 1;
            a.pri_is_wep = 1;
            a.flags = FL_ALIVE;
            a.skills = SK_PRIMARY_MELEE;
            a.morale = MORALE_STEADY;
            a.dmg_tot_mult = 1.0;
            a.dmg_reg_mult = 1.0;
            a.melee_mult = 1.0;
            a.ranged_mult = 1.0;
            a.recv_tot = 1.0;
            a.recv_melee = 1.0;
            a.recv_ranged = 1.0;
            a.recv_reg = 1.0;
            a.recv_arm = 1.0;
            a.vision = 7;
            a
        };
        b.n_actors = 4;
        b.actors[0] = mk(0, 1, t0);
        b.actors[1] = mk(1, 1, t_adj_ally);
        b.actors[2] = mk(2, 0, t_adj_foe);
        b.actors[3] = mk(3, 0, t_dist2_foe);
        b.occ_actor[t0] = 0;
        b.occ_actor[t_adj_ally] = 1;
        b.occ_actor[t_adj_foe] = 2;
        b.occ_actor[t_dist2_foe] = 3;
        b.round = 2;
        (b, t0, t_adj_foe, t_dist2_foe, t_adj_foe2)
    };

    // 4. Test all 9 Crusader actives via BOTH `enemy_bc.rs` (gen + feat[63] + exec) AND `policy/regime`!
    let crus_cases: &[(u64, u8, &str)] = &[
        (TAC_CRUS_SANCTIFY, ESUB_CRUS_SANCTIFY, "Sanctify"),
        (TAC_CRUS_HOLY_SMITE, ESUB_CRUS_HOLY_SMITE, "HolySmite"),
        (TAC_CRUS_INDICTMENT, ESUB_CRUS_INDICTMENT, "Indictment"),
        (TAC_CRUS_REDEMPTION, ESUB_CRUS_REDEMPTION, "Redemption"),
        (TAC_CRUS_BLESSING, ESUB_CRUS_BLESSING, "Blessing"),
        (TAC_CRUS_INSPIRATION, ESUB_CRUS_INSPIRATION, "Inspiration"),
        (TAC_CRUS_MERCY, ESUB_CRUS_MERCY, "Mercy"),
        (TAC_CRUS_CLEANSE, ESUB_CRUS_CLEANSE, "Cleanse"),
        (TAC_CRUS_FLAGELLATE, ESUB_CRUS_FLAGELLATE, "Flagellate"),
    ];
    for &(mask, expected_sub, name) in crus_cases {
        let (mut b, _, _, _, _) = make_arena();
        b.actors[0].tac_abil_mask |= mask;
        b.actors[0].fat = 45;
        b.actors[1].hp = 50;
        b.actors[1].fat = 35;
        b.actors[1].bleed_stacks = 3;
        b.actors[1].morale = MORALE_WAVERING;
        b.actors[2].hp = 40; // <50% for Mercy
        let (cands, nc) = generate_enemy_bc_cands(&b, 0);
        let ci = (0..nc)
            .find(|&i| cands[i].sub_op == expected_sub)
            .unwrap_or_else(|| panic!("Crusader {name} must generate EBC candidate"));
        let feat = extract_ebc_features(&b, 0, &cands[ci]);
        assert!(feat[63] > 0.5, "Crusader {name} must light up f[63], got {}", feat[63]);
        let mut b_bc = b.fast_clone(10);
        assert_eq!(execute_enemy_bc_cand(&mut b_bc, 0, &cands[ci]), 1, "EBC exec failed for Crusader {name}");
        // Also verify `policy/regime` closes the 3 newly added Crusader heuristics (Holy Smite, Blessing, Inspiration)!
        if matches!(mask, TAC_CRUS_HOLY_SMITE | TAC_CRUS_BLESSING | TAC_CRUS_INSPIRATION) {
            let mut b_rg = b.fast_clone(11);
            b_rg.actors[0].skills = 0; // force specialist heuristic
            assert_eq!(step_actor_regime(&mut b_rg, 0, REGIME_ENEMY_AGGRO), 1, "Regime failed for Crusader {name}");
        }
    }

    // 5. Test Round 4 (`rf_net_pull`, `rf_bearded_blade`, `rf_follow_up`, Lindwurm 3 tail variants)
    {
        // rf_net_pull (need empty tile between uid=0 and foe uid=3 at d=2 -> move uid=2 aside!)
        let (mut b, _, t_adj, _, t_side) = make_arena();
        b.occ_actor[t_adj] = -1;
        b.actors[2].tile = t_side as i16;
        b.occ_actor[t_side] = 2;
        b.actors[0].tac_abil_mask |= TAC_RF_NET_PULL;
        let (cands, nc) = generate_enemy_bc_cands(&b, 0);
        let ci = (0..nc).find(|&i| cands[i].sub_op == ESUB_RF_NET_PULL).expect("rf_net_pull cand");
        let f = extract_ebc_features(&b, 0, &cands[ci]);
        assert!(f[61] > 0.8, "rf_net_pull must light up f[61]");
        let mut b_bc = b.fast_clone(20);
        assert_eq!(execute_enemy_bc_cand(&mut b_bc, 0, &cands[ci]), 1);
        assert_ne!(b_bc.actors[3].effects & EFF_NET, 0);
        let mut b_rg = b.fast_clone(21);
        assert_eq!(step_actor_regime(&mut b_rg, 0, REGIME_ENEMY_AGGRO), 1);
        assert_ne!(b_rg.actors[3].effects & EFF_NET, 0);
    }
    {
        // rf_bearded_blade & rf_follow_up
        let (mut b, _, t_adj, _, _) = make_arena();
        b.actors[0].tac_abil_mask |= TAC_RF_BEARDED_BLADE;
        let (cands, nc) = generate_enemy_bc_cands(&b, 0);
        let ci = (0..nc).find(|&i| cands[i].sub_op == ESUB_RF_BEARDED_BLADE).expect("bearded_blade cand");
        assert!(extract_ebc_features(&b, 0, &cands[ci])[56] > 0.5);
        assert_eq!(execute_enemy_bc_cand(&mut b, 0, &cands[ci]), 1);
        assert_ne!(b.actors[0].effects2 & EFF2_BEARDED_BLADE, 0);

        let (mut b2, _, _, _, _) = make_arena();
        b2.occ_actor[t_adj] = -1;
        b2.actors[2].flags &= !FL_ALIVE; // unengaged for Follow Up (my_zoc == 0)
        b2.actors[0].flags |= FL_IS_2H;
        b2.actors[0].tac_abil_mask |= TAC_RF_FOLLOW_UP;
        let (c2, n2) = generate_enemy_bc_cands(&b2, 0);
        let ci2 = (0..n2).find(|&i| c2[i].sub_op == ESUB_RF_FOLLOW_UP).expect("follow_up cand");
        assert!(extract_ebc_features(&b2, 0, &c2[ci2])[56] > 0.3);
        assert_eq!(execute_enemy_bc_cand(&mut b2, 0, &c2[ci2]), 1);
        assert_ne!(b2.actors[0].effects2 & EFF2_FOLLOW_UP, 0);
    }
    {
        // Lindwurm 3 tail variants (STD, BIG, SPLIT)
        let (mut b, _, _, _, t_side) = make_arena();
        b.actors[0].flags |= FL_BEAST;
        b.actors[0].effects2 |= EFF2_LINDWURM_FLAG;
        b.actors[0].tac_abil_mask |= TAC_MON_TAIL_SLAM | TAC_MON_TAIL_SLAM_BIG | TAC_MON_TAIL_SLAM_SPLIT;
        b.actors[1].side = 0; // put 2nd adjacent foe to guarantee BIG/STD/SPLIT hits
        b.occ_actor[t_side] = 1;
        b.actors[1].tile = t_side as i16;
        let (cands, nc) = generate_enemy_bc_cands(&b, 0);
        for &sub in &[ESUB_TAIL_SLAM_STD, ESUB_TAIL_SLAM_BIG, ESUB_TAIL_SLAM_SPLIT] {
            let ci = (0..nc).find(|&i| cands[i].sub_op == sub).unwrap_or_else(|| panic!("Lindwurm variant {sub} cand missing"));
            assert!(extract_ebc_features(&b, 0, &cands[ci])[62] > 0.5);
            let mut b_cl = b.fast_clone(30 + sub as u64);
            assert_eq!(execute_enemy_bc_cand(&mut b_cl, 0, &cands[ci]), 1);
        }
    }

    // 6. Test Round 5 (#65 Bestial Vigor, #66 Sanguine Curse, #67 Wail, #68 Schrat Small Root, #69 Grave Chill Bomb, #70 Vampire Bite, A5 Taunt)
    {
        let (mut b, _, _, _, _) = make_arena();
        b.actors[0].tac_abil_mask |= TAC_RF_BESTIAL_VIGOR;
        b.actors[0].fat = 60;
        b.actors[0].ap = 4;
        let (cands, nc) = generate_enemy_bc_cands(&b, 0);
        let ci = (0..nc).find(|&i| cands[i].sub_op == ESUB_RF_BESTIAL_VIGOR).expect("bestial vigor cand");
        assert!(extract_ebc_features(&b, 0, &cands[ci])[62] > 0.5);
        assert_eq!(execute_enemy_bc_cand(&mut b, 0, &cands[ci]), 1);
        assert_eq!(b.actors[0].ap, 7);
        assert_eq!(b.actors[0].fat, 30);
    }
    {
        let (mut b, _, _, _, _) = make_arena();
        b.actors[0].tac_abil_mask |= TAC_RF_SANGUINE_CURSE;
        let (cands, nc) = generate_enemy_bc_cands(&b, 0);
        let ci = (0..nc).find(|&i| cands[i].sub_op == ESUB_RF_SANGUINE_CURSE).expect("sanguine curse cand");
        assert!(extract_ebc_features(&b, 0, &cands[ci])[62] > 0.5);
        assert_eq!(execute_enemy_bc_cand(&mut b, 0, &cands[ci]), 1);
        assert_ne!(b.actors[2].effects2 & EFF2_SANGUINE_CURSE, 0);
    }
    {
        let (mut b, _, _, _, _) = make_arena();
        b.actors[0].tac_abil_mask |= TAC_RF_WAIL;
        let (cands, nc) = generate_enemy_bc_cands(&b, 0);
        let ci = (0..nc).find(|&i| cands[i].sub_op == ESUB_RF_WAIL).expect("rf_wail cand");
        assert!(extract_ebc_features(&b, 0, &cands[ci])[62] > 0.3);
        assert_eq!(execute_enemy_bc_cand(&mut b, 0, &cands[ci]), 1);
    }
    {
        let (mut b, _, _, _, _) = make_arena();
        b.actors[0].tac_abil_mask |= TAC_SCHRAT_SMALL_ROOT;
        let (cands, nc) = generate_enemy_bc_cands(&b, 0);
        let ci = (0..nc).find(|&i| cands[i].sub_op == ESUB_SCHRAT_SMALL_ROOT).expect("schrat small root cand");
        assert!(extract_ebc_features(&b, 0, &cands[ci])[62] > 0.5);
        assert_eq!(execute_enemy_bc_cand(&mut b, 0, &cands[ci]), 1);
        assert!(!b.actors[0].alive());
        assert_ne!(b.actors[2].effects & EFF_ROOTED, 0);
    }
    {
        let (mut b, _, _, _, _) = make_arena();
        b.actors[0].bomb_mask |= BOMB_GRAVE_CHILL;
        let (cands, nc) = generate_enemy_bc_cands(&b, 0);
        let ci = (0..nc).find(|&i| cands[i].sub_op == ESUB_BOMB_GRAVE_CHILL).expect("grave chill bomb cand");
        assert!(extract_ebc_features(&b, 0, &cands[ci])[60] > 0.0);
        assert_eq!(execute_enemy_bc_cand(&mut b, 0, &cands[ci]), 1);
        assert_eq!(b.actors[0].bomb_mask & BOMB_GRAVE_CHILL, 0);
    }
    {
        let (mut b, _, _, _, _) = make_arena();
        b.actors[0].tac_abil_mask |= TAC_VAMPIRE_BITE;
        b.actors[0].disarm_turns = 1; // Vampire bite remains legal while disarmed!
        let (cands, nc) = generate_enemy_bc_cands(&b, 0);
        let ci = (0..nc).find(|&i| cands[i].sub_op == ESUB_VAMPIRE_BITE).expect("vampire bite cand");
        assert!(extract_ebc_features(&b, 0, &cands[ci])[62] > 0.5);
        assert_eq!(execute_enemy_bc_cand(&mut b, 0, &cands[ci]), 1);
    }
    {
        let (mut b, _, _, _, _) = make_arena();
        b.actors[0].tac_abil_mask |= TAC_TAUNT;
        b.actors[0].flags |= FL_HAS_SHIELD;
        let (cands, nc) = generate_enemy_bc_cands(&b, 0);
        let ci = (0..nc).find(|&i| cands[i].sub_op == ESUB_TAUNT).expect("targeted taunt cand");
        assert!(extract_ebc_features(&b, 0, &cands[ci])[56] > 0.8);
        assert_eq!(execute_enemy_bc_cand(&mut b, 0, &cands[ci]), 1);
        assert_ne!(b.actors[cands[ci].target_uid as usize].effects2 & EFF2_TAUNTED, 0);
    }

    // 7. Test Round 6 (#87 rf_zombie_orc_bite even while disarmed, #88 rf_heavy_cleave & rf_great_cleave)
    {
        let (mut b, _, _, _, _) = make_arena();
        b.actors[0].disarm_turns = 1;
        b.actors[0].skill_slots[0] = SkillSlot {
            ssid: SSID_ZOMBIE_ORC_BITE, ap_cost: 4, fat_cost: 5, min_r: 1, max_r: 1,
            hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 70, dir_mult_pct: 30, sec_flags: 0, flags: SSLOT_FL_USABLE,
        };
        b.actors[0].n_skill_slots = 1;
        let (cands, nc) = generate_enemy_bc_cands(&b, 0);
        let ci = (0..nc).find(|&i| cands[i].sub_op == ESUB_ZOMBIE_ORC_BITE).expect("zombie orc bite cand");
        assert!(extract_ebc_features(&b, 0, &cands[ci])[58] > 0.4);
        assert_eq!(execute_enemy_bc_cand(&mut b, 0, &cands[ci]), 1);
        let mut b_rg = b.fast_clone(41);
        b_rg.actors[0].ap = 9;
        assert_eq!(step_actor_regime(&mut b_rg, 0, REGIME_ENEMY_AGGRO), 1);
    }
    {
        let (mut b, _, _, _, _) = make_arena();
        b.actors[0].skill_slots[0] = SkillSlot {
            ssid: SSID_RF_GREAT_CLEAVE, ap_cost: 4, fat_cost: 15, min_r: 1, max_r: 1,
            hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 100, dir_mult_pct: 25, sec_flags: 0, flags: SSLOT_FL_USABLE,
        };
        b.actors[0].skill_slots[1] = SkillSlot {
            ssid: SSID_RF_HEAVY_CLEAVE, ap_cost: 4, fat_cost: 15, min_r: 1, max_r: 1,
            hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 100, dir_mult_pct: 25, sec_flags: 0, flags: SSLOT_FL_USABLE,
        };
        b.actors[0].n_skill_slots = 2;
        let (cands, nc) = generate_enemy_bc_cands(&b, 0);
        let ci_gc = (0..nc).find(|&i| cands[i].sub_op == ESUB_GREAT_CLEAVE).expect("great cleave cand");
        let ci_hc = (0..nc).find(|&i| cands[i].sub_op == ESUB_HEAVY_CLEAVE).expect("heavy cleave cand");
        assert!(extract_ebc_features(&b, 0, &cands[ci_gc])[58] > 0.4);
        assert!(extract_ebc_features(&b, 0, &cands[ci_hc])[58] > 0.4);
        let mut b1 = b.fast_clone(51);
        let mut b2 = b.fast_clone(52);
        assert_eq!(execute_enemy_bc_cand(&mut b1, 0, &cands[ci_gc]), 1);
        assert_eq!(execute_enemy_bc_cand(&mut b2, 0, &cands[ci_hc]), 1);
    }

    // 8. EBC3 single-core throughput gate (< 15% degradation via 9-pair fastest-3 median!)
    load_enemy_bc_bytes(&bytes3).expect("load EBC3");
    let rep_str = bench_ebc_single_core_throughput(24, 88012);
    clear_enemy_bc_model();
    let rep: serde_json::Value = serde_json::from_str(&rep_str).expect("parse EBC3 bench json");
    let deg = rep["degradation_pct"].as_f64().unwrap_or(99.0);
    assert!(
        deg < 15.0,
        "EBC3 (64->48->1, 11 fam) single-core overhead MUST stay < 15%, got {:.2}% ({})",
        deg,
        rep_str
    );
}

#[test]
fn test_g88_f_ent_60_public_symmetric_and_zero_skew() {
    use crate::search::{extract_compact_board, extract_public_graph, F_ENT};

    assert_eq!(F_ENT, 68, "Gen 90 F_ENT must be 68");

    let mut b = generate_procedural_battle(88301, 1, 0, 1);
    b.round = 3;
    b.is_mirror = true;
    b.n_actors = 4;
    b.occ_actor.fill(-1);
    b.corpse_tile.fill(0);
    b.fire_tile_turns.fill(0);

    // Clear map & place 4 actors cleanly
    let w = b.map.width;
    let h = b.map.height;
    let t0 = ((w / 2) * h + (h / 2)) as i16;
    let t1 = b.map.neighbors[t0 as usize][0];
    let t2 = b.map.neighbors[t0 as usize][1];
    let t3 = (((w / 2) + 4).min(w - 2) * h + (h / 2)) as i16;
    b.map = {
        let mut m = (*b.map).clone();
        m.static_blocked.fill(0);
        m.blocks_los.fill(0);
        m.levels.fill(0);
        m.levels[t0 as usize] = 1;
        m.levels[t1 as usize] = 1;
        std::sync::Arc::new(m)
    };
    b.fire_tile_turns[t0 as usize] = 2;

    let mut a0 = FlatActor::default();
    a0.uid = 0; a0.side = 0; a0.orig_side = 0; a0.tile = t0;
    a0.flags = FL_ALIVE | FL_HAS_SHIELD;
    a0.hp = 90; a0.hp_max = 90; a0.ap = 9; a0.ap_max = 9; a0.fat_max = 110;
    a0.effects = EFF_RIPOSTE | EFF_SHIELDWALL | EFF_DEEP_IMPACT | EFF_DENTED_ARMOR;
    a0.deep_impact_pct = 70;
    a0.effects2 = EFF2_BEARDED_BLADE | EFF2_GRAVE_CHILL | EFF2_WORN_DOWN;
    a0.retribution_stacks = 2;
    a0.cmd_link_count = 7;
    a0.cmd_share_used = 0;
    a0.bleed_stacks = 2;
    a0.bleed_turns = 2;
    a0.spider_poison_stacks = 1;
    a0.from_all_sides_stacks = 1;
    a0.dismantled_body = 1;
    a0.morale = MORALE_STEADY;

    // Actor 1 (Side 0): Adjacent Shieldwall + Loaded Crossbow with Take Aim & Steady Brace
    let mut a1 = FlatActor::default();
    a1.uid = 1; a1.side = 0; a1.orig_side = 0; a1.tile = t1;
    a1.flags = FL_ALIVE | FL_IS_RANGED | FL_IS_XBOW | FL_IS_LOADED;
    a1.hp = 70; a1.hp_max = 70; a1.ap = 9; a1.ap_max = 9; a1.fat_max = 100;
    a1.ammo = 8; a1.ammo_max = 10; a1.pri_max_r = 6;
    a1.effects = EFF_SHIELDWALL | EFF_TAKE_AIM;
    a1.perks = PERK_STEADY_BRACE;
    a1.morale = MORALE_STEADY;

    // Actor 2 (Side 1): Unacted 2H Greatsword with Split/Swing adjacent to a0 and a1!
    let mut a2 = FlatActor::default();
    a2.uid = 2; a2.side = 1; a2.orig_side = 1; a2.tile = t2;
    a2.flags = FL_ALIVE | FL_IS_2H | FL_HVT_ELITE;
    a2.hp = 110; a2.hp_max = 110; a2.ap = 9; a2.ap_max = 9; a2.fat_max = 120;
    a2.pri_ap = 6; a2.pri_max_r = 1;
    a2.skills = SK_PRIMARY_MELEE | SK_AOE_SPLIT | SK_AOE_SWEEP;
    a2.effects2 = EFF2_TAUNTED;
    a2.morale = MORALE_STEADY;

    // Actor 3 (Side 1): Fleeing faraway unit (low catchability!)
    let mut a3 = FlatActor::default();
    a3.uid = 3; a3.side = 1; a3.orig_side = 1; a3.tile = t3;
    a3.flags = FL_ALIVE | FL_IS_RANGED | FL_IS_XBOW | FL_IS_LOADED;
    a3.hp = 60; a3.hp_max = 60; a3.ap = 9; a3.ap_max = 9; a3.fat_max = 90;
    a3.ammo = 5; a3.ammo_max = 10; a3.morale = MORALE_FLEEING;

    b.actors[0] = a0; b.occ_actor[t0 as usize] = 0;
    b.actors[1] = a1; b.occ_actor[t1 as usize] = 1;
    b.actors[2] = a2; b.occ_actor[t2 as usize] = 2;
    b.actors[3] = a3; b.occ_actor[t3 as usize] = 3;

    // 1. Verify cols 54..59 fire accurately on extract_compact_board
    let cb = extract_compact_board(&b);
    let gs = extract_public_graph(&b, 0, false);
    assert!(cb.n_ent >= 4);

    // Find slot of each actor by tile coords in cb.geom
    let find_cb_row = |st: &crate::search::CompactBoardState, tile: i16| -> Vec<f32> {
        let tx = b.map.pos_x[tile as usize] as i8;
        let ty = b.map.pos_y[tile as usize] as i8;
        for s in 0..(st.n_ent as usize) {
            if st.geom[s * 6] == tx && st.geom[s * 6 + 1] == ty && st.geom[s * 6 + 3] < 2 {
                return st.ent[s * F_ENT..(s + 1) * F_ENT].to_vec();
            }
        }
        panic!("actor at tile {tile} not found in compact board");
    };

    let r0 = find_cb_row(&cb, t0);
    let r1 = find_cb_row(&cb, t1);
    let r2 = find_cb_row(&cb, t2);
    let r3 = find_cb_row(&cb, t3);

    assert!(r0[54] > 2.0, "a0 stance/linked-SW/Bearded/Retrib/CmdLink col54={}", r0[54]);
    assert_eq!(r0[55], 0.0, "melee unit col55 must be 0");
    assert!(r1[55] > 1.2, "loaded xbow + TakeAim + SteadyBrace col55={}", r1[55]);
    assert!(r0[56] > 1.0, "unacted 2H Split ray + fire tile col56={}", r0[56]);
    assert!(r0[57] > 1.5, "bleed+DeepImpact+poison+GraveChill+Dismantle+WornDown col57={}", r0[57]);
    assert!(r0[58] > 0.4, "cohesive hill anchor col58={}", r0[58]);
    assert!(r2[54] < -0.4, "taunted col54={}", r2[54]);
    assert!(r2[59] > r3[59], "adjacent 2H HVT must have higher catchable HVT score than fleeing far unit ({} vs {})", r2[59], r3[59]);

    // 2. Verify zero train/serve skew: extract_board_features matches extract_compact_board_state on cols 54..59 for a0!
    for c in 54..60 {
        assert!(
            (gs.ent_feats[c] - r0[c]).abs() < 1e-6,
            "Train/serve skew at col {c}: gs={} vs cb={}",
            gs.ent_feats[c],
            r0[c]
        );
    }

    // 3. Verify EXACT 0.00e+00 perspective symmetry under `b.flip_perspective()` across ALL 60 columns!
    let mut b_flip = b.fast_clone(1);
    b_flip.flip_perspective();
    let cb_flip = extract_compact_board(&b_flip);
    for &t in &[t0, t1, t2, t3] {
        let ra = find_cb_row(&cb, t);
        let rb = find_cb_row(&cb_flip, t);
        assert_eq!(ra[1], rb[2], "ally/foe col1<->col2 must swap exactly");
        assert_eq!(ra[2], rb[1], "foe/ally col2<->col1 must swap exactly");
        for c in 3..F_ENT {
            assert_eq!(
                ra[c], rb[c],
                "Perspective asymmetry at tile={t} col={c}: orig={} vs flipped={}",
                ra[c], rb[c]
            );
        }
    }
}

fn align_live_actor(id: i64, side: i64, x: i64, y: i64) -> serde_json::Value {
    serde_json::json!({
        "id": id,
        "side": side,
        "fac": side + 1,
        "x": x,
        "y": y,
        "hp": 120,
        "hpMax": 120,
        "bArm": 100,
        "bArmMax": 100,
        "hArm": 100,
        "hArmMax": 100,
        "ap": 9,
        "apMax": 9,
        "fat": 0,
        "fatMax": 120,
        "msk": 95,
        "rsk": 40,
        "mdef": 5,
        "rdef": 5,
        "brav": 70,
        "init": 100,
        "dMin": 20,
        "dMax": 20,
        "pAp": 4,
        "pFat": 10,
        "pMinR": 1,
        "pMaxR": 1,
        "armM": 1.0,
        "dirM": 0.25,
        "mor": 3,
        "turnDone": 0
    })
}

fn align_parse_live(actors: Vec<serde_json::Value>, seed: u64) -> (FlatBattleState, usize, Vec<LiveActorSkillMap>) {
    let payload = serde_json::json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "round": 2,
        "w": 16,
        "h": 16,
        "night": false,
        "oath": 0,
        "rootId": actors[0]["id"],
        "tq": actors.iter().map(|a| a["id"].clone()).collect::<Vec<_>>(),
        "actors": actors,
        "tiles": [],
        "corpses": []
    });
    parse_live_public_json_with_skill_maps(&payload.to_string(), seed)
        .expect("parse live state for alignment test")
}

#[test]
fn test_gen88_align1_pale_heavy_stomp_damage_splash_and_shield_bypass() {
    // ABI invariants stay untouched across all 5 alignment fixes.
    assert_eq!(crate::search::F_ENT, 68);
    assert_eq!(crate::search::F_CAND, 36);
    assert_eq!(std::mem::size_of::<CandidateAction>(), 8);
    assert_eq!(std::mem::size_of::<SkillSlot>(), 12);
    assert_eq!(std::mem::size_of::<BagWeaponSlot>(), 16);
    assert_eq!(GEN88_PROTOCOL_VERSION, "gen88.round6.v1");
    assert_eq!(ssid_from_name("actives.pale_heavy_stomp"), SSID_PALE_HEAVY_STOMP);

    // Attacker: 120 hpMax, armWt=36 -> stomp dmg = floor(120/4) + 36 = 66 (weapon is tiny 10..10 and actor is 2H + disarmed!).
    let mut a0 = align_live_actor(10, 0, 6, 6);
    a0["hpMax"] = serde_json::json!(120);
    a0["hp"] = serde_json::json!(120);
    a0["armWt"] = serde_json::json!(36);
    a0["dMin"] = serde_json::json!(10);
    a0["dMax"] = serde_json::json!(10);
    a0["is2H"] = serde_json::json!(true);
    a0["isDis"] = serde_json::json!(true);
    a0["msk"] = serde_json::json!(95);
    a0["skSlots"] = serde_json::json!([
        ["actives.pale_heavy_stomp", 6, 25, 1, 1, 0, 9, 100, 0, 45, 5]
    ]);

    // Primary target at (7, 6) wearing a 20 MDef shield; adjacent splash enemy at (8, 6) with 0 body armor.
    let mut e1 = align_live_actor(20, 1, 7, 6);
    e1["hp"] = serde_json::json!(200);
    e1["hpMax"] = serde_json::json!(200);
    e1["bArm"] = serde_json::json!(0);
    e1["bArmMax"] = serde_json::json!(0);
    e1["hArm"] = serde_json::json!(0);
    e1["hArmMax"] = serde_json::json!(0);
    e1["mdef"] = serde_json::json!(25); // 5 base + 20 shield
    e1["hasSh"] = serde_json::json!(true);
    e1["shM"] = serde_json::json!(20);

    let mut e2 = align_live_actor(21, 1, 8, 6);
    e2["hp"] = serde_json::json!(200);
    e2["hpMax"] = serde_json::json!(200);
    e2["bArm"] = serde_json::json!(0);
    e2["bArmMax"] = serde_json::json!(0);
    e2["hArm"] = serde_json::json!(0);
    e2["hArmMax"] = serde_json::json!(0);

    let (base_st, ruid, smap) = align_parse_live(vec![a0.clone(), e1.clone(), e2.clone()], 88901);
    assert_eq!(base_st.actors[ruid].armor_weight, 36);
    assert!((base_st.actors[ruid].pale_heavy_stomp_damage() - 66.0).abs() < 1e-4);

    // Half-shield bypass: stomp gets +10 hit chance over a full-shield attack against a 20 MDef shield.
    let stomp_p = AttackProfile::pale_heavy_stomp_of(&base_st.actors[ruid], 0);
    assert!(stomp_p.is_heavy_stomp && stomp_p.is_stun);
    assert!((stomp_p.arm_mult - 1.4).abs() < 1e-4 && (stomp_p.dir_mult - 0.45).abs() < 1e-4);
    let mut norm_p = AttackProfile::primary_of(&base_st.actors[ruid]);
    norm_p.use_shield = true;
    let hc_stomp = calc_hitchance(&base_st, ruid, 1, &stomp_p);
    let hc_norm = calc_hitchance(&base_st, ruid, 1, &norm_p);
    assert_eq!(hc_stomp - hc_norm, 10, "pale_heavy_stomp must ignore half of 20 MDef shield (+10 hit)");

    // Candidate generation works even when disarmed and binds exact slot -> "actives.pale_heavy_stomp".
    let cands = generate_candidates_rs(&base_st, ruid, 32);
    let sc = cands
        .iter()
        .find(|c| c.kind == 8 && c.target_uid == 1)
        .expect("pale_heavy_stomp candidate must be generated even while disarmed");
    assert_eq!(sc.slot_idx, 0);
    assert_eq!(smap[ruid].resolve_selected_skill_id(&base_st.actors[ruid], sc), "actives.pale_heavy_stomp");

    // Stochastic execution across 20 seeds: every landed hit deals >=66 HP + 1T stun (NOT 2T!), splash foe loses 33 HP + Stagger!
    let mut landed = 0usize;
    for s in 0..20u64 {
        let mut st = base_st.fast_clone(88902 + s);
        st.actors[ruid].msk = 150;
        st.actors[ruid].r1_msk_unbaked = 150.0;
        assert_eq!(execute_candidate_rs(&mut st, ruid, sc, REGIME_ENEMY_AGGRO), 1);
        let pri_dmg = 200 - st.actors[1].hp;
        if pri_dmg > 0 {
            landed += 1;
            let spl_dmg = 200 - st.actors[2].hp;
            assert!(pri_dmg >= 66, "seed={s}: primary stomp damage must use 66 base (not 10*0.5=5), got {pri_dmg}");
            assert_eq!(st.actors[1].stun_turns, 1, "seed={s}: pale_heavy_stomp must stun for 1 turn even on 2H actor");
            assert_eq!(spl_dmg, 33, "seed={s}: adjacent enemy must take 50% Body splash (33 dmg), got {spl_dmg}");
            assert!(st.actors[2].stagger_turns >= 1 && (st.actors[2].effects & EFF_STAGGERED) != 0, "seed={s}: splash enemy must be Staggered");
        }
    }
    assert!(landed >= 15, "expected >=15/20 hits at 95% hitchance, got {landed}");

    // Deterministic expected_afterstate mode also applies stomp damage + 50% splash + Stagger!
    let mut st_exp = base_st.fast_clone(88903);
    st_exp.expected_afterstate_mode = true;
    st_exp.actors[ruid].msk = 150;
    st_exp.actors[ruid].r1_msk_unbaked = 150.0;
    assert_eq!(execute_candidate_rs(&mut st_exp, ruid, sc, REGIME_ENEMY_AGGRO), 1);
    assert!(200 - st_exp.actors[1].hp >= 60, "expected mode primary stomp dmg too low");
    assert!(200 - st_exp.actors[2].hp >= 28, "expected mode splash dmg too low: {}", 200 - st_exp.actors[2].hp);
    assert!((st_exp.actors[2].effects & EFF_STAGGERED) != 0);

    // Legacy payload without `armWt` falls back cleanly to max-armor estimate.
    let mut a_leg = a0.clone();
    a_leg.as_object_mut().unwrap().remove("armWt");
    a_leg["hArmMax"] = serde_json::json!(200);
    a_leg["bArmMax"] = serde_json::json!(200);
    let (st_leg, r_leg, _) = align_parse_live(vec![a_leg, e1, e2], 88904);
    assert_eq!(st_leg.actors[r_leg].armor_weight, -1);
    assert!((st_leg.actors[r_leg].pale_heavy_stomp_damage() - 70.0).abs() < 1e-4);
}

#[test]
fn test_gen88_align2_unleashed_pet_fatigue_recovery() {
    // Helper that unleashes a pet from live payload and returns spawned pet's `fat_rec`.
    let run_pet = |pet_type: &str, pet_stats: serde_json::Value| -> i16 {
        let mut a0 = align_live_actor(10, 0, 6, 6);
        a0["canUnlPet"] = serde_json::json!(true);
        a0["petType"] = serde_json::json!(pet_type);
        a0["petStats"] = pet_stats;
        a0["skSlots"] = serde_json::json!([
            ["actives.unleash_companion", 3, 15, 1, 1, 0, 8, 100, 0, 0, 0]
        ]);
        let e0 = align_live_actor(20, 1, 10, 10);
        let (mut st, ruid, _) = align_parse_live(vec![a0, e0], 88911);
        let spawn_tile = st.map.neighbors[st.actors[ruid].tile as usize][0];
        let n_before = st.n_actors;
        assert!(execute_unleash_pet_slot_rs(&mut st, ruid, spawn_tile, Some(0)));
        assert_eq!(st.n_actors, n_before + 1);
        st.actors[n_before].fat_rec
    };

    // 1. Explicit 20-int `petStats` with custom `fatRec = 26` overrides default.
    let ps20 = serde_json::json!([120, 120, 0, 0, 12, 160, 65, 0, 15, 15, 130, 60, 30, 50, 4, 8, 1, 0, 16, 26]);
    assert_eq!(run_pet("wardog", ps20), 26);

    // 2. Legacy 19-int `petStats` (no 20th field) falls back cleanly by `petType`!
    let ps19 = serde_json::json!([500, 500, 0, 0, 9, 300, 70, 0, 10, 5, 80, 80, 40, 80, 4, 15, 1, 0, 16]);
    assert_eq!(run_pet("companions_unhold", ps19.clone()), 30, "Unhold must default to 30 fat_rec");
    assert_eq!(run_pet("companions_spider", ps19.clone()), 20, "Spider must default to 20 fat_rec");
    assert_eq!(run_pet("companions_hyena", ps19.clone()), 20, "Hyena must default to 20 fat_rec");
    assert_eq!(run_pet("companions_direwolf", ps19.clone()), 20, "Direwolf must default to 20 fat_rec");
    assert_eq!(run_pet("wardog", ps19), 15, "Wardog must default to 15 fat_rec");
}

#[test]
fn test_gen88_align3_worn_down_fractional_fatigue_precision() {
    // 1. Clean root (`isWorn = false`), rounded live cost = 13, unrounded pre-Worn-Down base = 12.75 (`skFatRaw`).
    //    When Worn Down turns ON mid-turn: 12.75 * 1.1 = 14.025 -> roundToDec(1) = 14.0 -> ceil = 14 (NOT 13*1.1 = 15!).
    let mut a0 = align_live_actor(10, 0, 6, 6);
    a0["skSlots"] = serde_json::json!([
        ["actives.slash", 4, 13, 1, 1, 0, 9, 100, 0, 25, 131]
    ]);
    a0["skFatAdd"] = serde_json::json!([0]);
    a0["skFatRaw"] = serde_json::json!([12.75]);
    let e0 = align_live_actor(20, 1, 7, 6);
    let (mut st, ruid, _) = align_parse_live(vec![a0, e0.clone()], 88921);
    assert!((st.actors[ruid].slot_fat_raw[0] - 12.75).abs() < 1e-4);
    assert_eq!(st.actors[ruid].slot_ap_fat_by_idx(0).1, 13);
    st.actors[ruid].effects2 |= EFF2_WORN_DOWN;
    assert_eq!(st.actors[ruid].slot_ap_fat_by_idx(0).1, 14, "12.75 * 1.1 must be 14, not 15");

    // 2. Root WITH Worn Down baked (`isWorn = true`, live cost = 14, `skFatRaw = [12.75]`).
    //    Clearing Worn Down must restore exact 13 (NOT legacy floor(14 / 1.1) = 12!).
    let mut a1 = align_live_actor(10, 0, 6, 6);
    a1["isWorn"] = serde_json::json!(true);
    a1["skSlots"] = serde_json::json!([
        ["actives.slash", 4, 14, 1, 1, 0, 9, 100, 0, 25, 131]
    ]);
    a1["skFatAdd"] = serde_json::json!([0]);
    a1["skFatRaw"] = serde_json::json!([12.75]);
    let (mut st1, r1, _) = align_parse_live(vec![a1, e0.clone()], 88922);
    assert_eq!(st1.actors[r1].slot_ap_fat_by_idx(0).1, 14);
    st1.actors[r1].effects2 &= !EFF2_WORN_DOWN;
    assert_eq!(st1.actors[r1].slot_ap_fat_by_idx(0).1, 13, "clearing Worn Down on 12.75 base must restore 13");

    // 3. Flat fatigue add sits OUTSIDE the 1.1x multiplier: 12.75 * 1.1 + 5 = 19.025 -> 19!
    let mut a2 = align_live_actor(10, 0, 6, 6);
    a2["skSlots"] = serde_json::json!([
        ["actives.slash", 4, 18, 1, 1, 0, 9, 100, 0, 25, 131]
    ]);
    a2["skFatAdd"] = serde_json::json!([5]);
    a2["skFatRaw"] = serde_json::json!([12.75]);
    let (mut st2, r2, _) = align_parse_live(vec![a2, e0.clone()], 88923);
    st2.actors[r2].effects2 |= EFF2_WORN_DOWN;
    assert_eq!(st2.actors[r2].slot_ap_fat_by_idx(0).1, 19);

    // 4. Legacy payload omitting `skFatRaw` falls back identically to integer logic (`20 + 5 -> 27`).
    let mut a3 = align_live_actor(10, 0, 6, 6);
    a3["skSlots"] = serde_json::json!([
        ["actives.slash", 4, 25, 1, 1, 0, 9, 100, 0, 25, 131]
    ]);
    a3["skFatAdd"] = serde_json::json!([5]);
    let (mut st3, r3, _) = align_parse_live(vec![a3, e0], 88924);
    assert!(st3.actors[r3].slot_fat_raw[0] < 0.0);
    st3.actors[r3].effects2 |= EFF2_WORN_DOWN;
    assert_eq!(st3.actors[r3].slot_ap_fat_by_idx(0).1, 27);
}

#[test]
fn test_gen88_align4_step_and_attack_slot_binding_and_dual_cleave_priority() {
    // Actor has BOTH Heavy Cleave (slot 0) AND Great Cleave (slot 1) at 6 AP / 15 Fat, 2 tiles away from enemy.
    let mut a0 = align_live_actor(10, 0, 5, 6);
    a0["dMin"] = serde_json::json!(30);
    a0["dMax"] = serde_json::json!(30);
    a0["msk"] = serde_json::json!(150);
    a0["skSlots"] = serde_json::json!([
        ["actives.rf_heavy_cleave", 6, 15, 1, 1, 0, 9, 100, 0, 25, 131],
        ["actives.rf_great_cleave", 6, 15, 1, 1, 0, 9, 100, 0, 25, 131]
    ]);
    let mut e0 = align_live_actor(20, 1, 7, 6);
    e0["hp"] = serde_json::json!(200);
    e0["hpMax"] = serde_json::json!(200);
    e0["bArm"] = serde_json::json!(0);
    e0["bArmMax"] = serde_json::json!(0);
    e0["hArm"] = serde_json::json!(0);
    e0["hArmMax"] = serde_json::json!(0);

    let (base_st, ruid, smap) = align_parse_live(vec![a0, e0], 88931);
    assert_eq!(base_st.actors[ruid].primary_attack_slot_idx(), Some(1), "Great Cleave must strictly outrank Heavy Cleave");

    let cands = generate_candidates_rs(&base_st, ruid, 32);
    let sa = cands
        .iter()
        .find(|c| c.kind == STEP_AND_ATTACK_KIND && c.target_uid == 1)
        .expect("step_and_attack candidate must be generated");
    assert_eq!(sa.slot_idx, 1, "STEP_AND_ATTACK_KIND must bind concrete Great Cleave slot_idx=1");
    assert_eq!(
        smap[ruid].resolve_selected_skill_id(&base_st.actors[ruid], sa),
        "actives.rf_great_cleave"
    );
    // Legacy unbound `slot_idx = -1` also aligns to `actives.rf_great_cleave` (Great > Heavy)!
    let sa_unbound = CandidateAction { slot_idx: -1, ..*sa };
    assert_eq!(
        smap[ruid].resolve_selected_skill_id(&base_st.actors[ruid], &sa_unbound),
        "actives.rf_great_cleave"
    );

    // Executing bound Great Cleave (`slot_idx = 1`) deals >= 50 HP (30 + 20 flat),
    // while explicitly binding Heavy Cleave (`slot_idx = 0`) executes Heavy Cleave (30 body or 45 head, never >= 50)!
    let mut st_gc = base_st.fast_clone(88932);
    st_gc.expected_afterstate_mode = true;
    assert_eq!(execute_candidate_rs(&mut st_gc, ruid, sa, REGIME_ENEMY_AGGRO), 1);
    let dmg_gc = 200 - st_gc.actors[1].hp;

    let sa_hc = CandidateAction { slot_idx: 0, ..*sa };
    assert_eq!(
        smap[ruid].resolve_selected_skill_id(&base_st.actors[ruid], &sa_hc),
        "actives.rf_heavy_cleave"
    );
    let mut st_hc = base_st.fast_clone(88932);
    st_hc.expected_afterstate_mode = true;
    assert_eq!(execute_candidate_rs(&mut st_hc, ruid, &sa_hc, REGIME_ENEMY_AGGRO), 1);
    let dmg_hc = 200 - st_hc.actors[1].hp;

    assert!(
        dmg_gc >= dmg_hc + 15,
        "bound Great Cleave ({dmg_gc}) must deal ~+20 more expected dmg than bound Heavy Cleave ({dmg_hc})"
    );
}

#[test]
fn test_gen88_align5_hand_and_sling_same_subtype_bomb_coexistence() {
    // Test BOTH slot orders (hand-first and sling-first) so deduplication NEVER drops either delivery mode!
    for reverse in [false, true] {
        let mut a0 = align_live_actor(10, 0, 5, 6);
        a0["bombM"] = serde_json::json!(1 | 32);
        a0["slingBombM"] = serde_json::json!(1);
        a0["perks"] = serde_json::json!(["perk.rf_offhand_training"]);
        a0["offStam"] = serde_json::json!(0);
        let hand_row = serde_json::json!(["actives.throw_fire_bomb", 0, 20, 1, 3, 0, 10, 100, 0, 0, 0]);
        let sling_row = serde_json::json!(["actives.sling_fire_bomb", 5, 25, 2, 6, 0, 14, 100, 0, 0, 0]);
        a0["skSlots"] = if reverse {
            serde_json::json!([sling_row, hand_row])
        } else {
            serde_json::json!([hand_row, sling_row])
        };

        // Close cluster at dist 1-2 (within hand 1-3, note dist 1 is OUT of sling 2-6!)
        // Wait: put close cluster at dist 2 & 3? No, put close cluster at dist 1 (no ZoC? Wait: foe at dist 1 puts actor in ZoC,
        // which blocks sling! So put close pair at dist 1 (enemy1 at (6,6) and enemy2 at (7,6)) for ZoC test,
        // and ALSO test a no-ZoC setup with dist 2 close pair + dist 5 far pair!)
        // Setup A (no ZoC): close cluster at dist 2-3 `(7,6)` & `(8,6)`, far cluster at dist 5-6 `(10,6)` & `(11,6)` -> BOTH hand & sling available!
        let e_near1 = align_live_actor(20, 1, 7, 6);
        let e_near2 = align_live_actor(21, 1, 8, 6);
        let e_far1 = align_live_actor(22, 1, 10, 6);
        let e_far2 = align_live_actor(23, 1, 11, 6);

        let (base_st, ruid, smap) = align_parse_live(vec![a0.clone(), e_near1, e_near2, e_far1, e_far2], 88941);
        let (b_slots, n_bs) = base_st.actors[ruid].matching_skill_slot_indices(&[SSID_BOMB_FIRE]);
        assert_eq!(n_bs, 2, "reverse={reverse}: both hand (1-3) and sling (2-6) fire bomb slots must coexist");

        let hand_si = b_slots[..n_bs]
            .iter()
            .copied()
            .find(|&si| (base_st.actors[ruid].skill_slots[si].sec_flags & BOMB_SLOT_FL_SLING) == 0)
            .expect("hand fire bomb slot must exist");
        let sling_si = b_slots[..n_bs]
            .iter()
            .copied()
            .find(|&si| (base_st.actors[ruid].skill_slots[si].sec_flags & BOMB_SLOT_FL_SLING) != 0)
            .expect("sling fire bomb slot must exist");

        assert_eq!(base_st.actors[ruid].slot_range_by_idx(hand_si, 1, 3), (1, 3));
        assert_eq!(base_st.actors[ruid].slot_range_by_idx(sling_si, 2, 6), (2, 6));
        assert!(base_st.actors[ruid].is_offhand_skill_slot(Some(hand_si), SSID_BOMB_FIRE));
        assert!(!base_st.actors[ruid].is_offhand_skill_slot(Some(sling_si), SSID_BOMB_FIRE));

        // Verify candidate generator emits BOTH concrete slots, and exact skill ID resolution distinguishes them!
        let cands = generate_candidates_rs(&base_st, ruid, 32);
        let hand_c = cands
            .iter()
            .find(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_FIRE && c.slot_idx == hand_si as i8)
            .expect("hand fire bomb candidate must be emitted");
        let sling_c = cands
            .iter()
            .find(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_FIRE && c.slot_idx == sling_si as i8)
            .expect("sling fire bomb candidate must be emitted");
        assert_eq!(smap[ruid].resolve_selected_skill_id(&base_st.actors[ruid], hand_c), "actives.throw_fire_bomb");
        assert_eq!(smap[ruid].resolve_selected_skill_id(&base_st.actors[ruid], sling_c), "actives.sling_fire_bomb");

        // Verify range enforcement per slot:
        // - Hand slot CANNOT throw to dist 5 (`e_far1`), CAN throw to dist 2 (`e_near1`)!
        // - Sling slot CAN throw to dist 5 (`e_far1`), CANNOT throw to dist 1!
        let far_tile = base_st.actors[3].tile;
        let near_tile = base_st.actors[1].tile;
        let d1_tile = base_st.map.neighbors[base_st.actors[ruid].tile as usize][0];
        let mut st_bad_hand = base_st.fast_clone(88942);
        assert!(!execute_throw_bomb_slot_rs(&mut st_bad_hand, ruid, far_tile, BOMB_SUB_FIRE, Some(hand_si)));
        let mut st_ok_hand = base_st.fast_clone(88943);
        assert!(execute_throw_bomb_slot_rs(&mut st_ok_hand, ruid, near_tile, BOMB_SUB_FIRE, Some(hand_si)));
        assert_eq!(st_ok_hand.actors[ruid].fat, 20);

        let mut st_bad_sling = base_st.fast_clone(88944);
        assert!(!execute_throw_bomb_slot_rs(&mut st_bad_sling, ruid, d1_tile, BOMB_SUB_FIRE, Some(sling_si)));
        let mut st_ok_sling = base_st.fast_clone(88945);
        assert!(execute_throw_bomb_slot_rs(&mut st_ok_sling, ruid, far_tile, BOMB_SUB_FIRE, Some(sling_si)));
        assert_eq!(st_ok_sling.actors[ruid].fat, 25);
        assert!(st_ok_sling.fire_tile_turns[far_tile as usize] > 0);
    }
}

#[test]
fn test_gen88_swallowed_target_never_panics_in_execute_candidate() {
    // Regression test for Nachzehrer Tier-3 `swallow_whole` detaching an alive actor (`alive()==true, tile==-1`):
    // stale cached candidates targeting that actor (or executed by a swallowed actor) must never index `levels[-1]`.
    let a0 = align_live_actor(10, 0, 6, 6);
    let e0 = align_live_actor(20, 1, 7, 6);
    let e1 = align_live_actor(21, 1, 9, 6);
    let (mut base, ruid, _) = align_parse_live(vec![a0, e0, e1], 88951);
    base.actors[ruid].skills |= SK_PRIMARY_MELEE | SK_THROW_NET | SK_DISARM | SK_STUN | SK_KNOCK_BACK
        | SK_DECAPITATE | SK_AIMED_SHOT | SK_ROTATION | SK_SHIELD_BASH | SK_SPLIT_SHIELD
        | SK_THROW_DIRT | SK_HOOK | SK_PUNCTURE;
    base.actors[ruid].flags |= FL_HAS_SHIELD;
    base.actors[1].flags |= FL_HAS_SHIELD;
    // Mark enemy #1 as swallowed whole (`alive() == true`, `tile == -1`, `EFF_SWALLOWED`)
    let old_t = base.actors[1].tile;
    base.occ_actor[old_t as usize] = -1;
    base.actors[1].tile = -1;
    base.actors[1].effects |= EFF_SWALLOWED;
    assert!(base.actors[1].alive() && !base.actors[1].alive_on_map());

    let kinds_with_target: &[u8] = &[
        6, 7, 8, 9, 10, ATTACK_PRIMARY_KIND, 11, 13, 14, STEP_AND_ATTACK_KIND, 17, 32, 33, 34, 37,
        PUNCTURE_KIND,
    ];
    for &k in kinds_with_target {
        let mut st = base.fast_clone(88952 + k as u64);
        let c = CandidateAction::new(k, st.actors[ruid].tile, 1, 100);
        let _ = execute_candidate_rs(&mut st, ruid, &c, REGIME_ENEMY_AGGRO);
    }

    // Swallowed actor itself attempting to execute a candidate must return 0 cleanly.
    let mut st_sw = base.fast_clone(88999);
    let c_self = CandidateAction::new(ATTACK_PRIMARY_KIND, old_t, 0, 100);
    assert_eq!(execute_candidate_rs(&mut st_sw, 1, &c_self, REGIME_ENEMY_AGGRO), 0);
}

#[test]
fn test_gen88_pre_s5_1_bomb_chaining_single_source_only() {
    // Actor has Offhand Training (0 AP offhand fire bomb) + independent Sling Fire Bomb slot (5 AP, 2-6).
    // Throwing the 0 AP offhand fire bomb must disable ONLY the hand slot, preserving sling slot + masks!
    let mut a0 = align_live_actor(10, 0, 6, 6);
    a0["ap"] = serde_json::json!(9);
    a0["fat"] = serde_json::json!(0);
    a0["fatMax"] = serde_json::json!(120);
    a0["perks"] = serde_json::json!(["perk.rf_offhand_training"]);
    a0["skSlots"] = serde_json::json!([
        ["actives.throw_fire_bomb", 0, 20, 1, 3, 0, 9, 100, 0, 0, 0],
        ["actives.sling_fire_bomb", 5, 25, 2, 6, 0, 13, 100, 0, 0, 0]
    ]);
    a0["skBaseAp"] = serde_json::json!([5, 5]);
    a0["skWep"] = serde_json::json!([4, 0]);
    a0["offTrMask"] = serde_json::json!(1);
    let e_near = align_live_actor(20, 1, 8, 6); // dist 2
    let e_far = align_live_actor(21, 1, 11, 6); // dist 5
    let (mut st, ruid, _) = align_parse_live(vec![a0, e_near, e_far], 89001);
    let near_tile = st.actors[1].tile;
    let far_tile = st.actors[2].tile;

    let (b_slots, n_bs) = st.actors[ruid].matching_skill_slot_indices(&[SSID_BOMB_FIRE]);
    assert_eq!(n_bs, 2);
    let hand_si = b_slots[..n_bs]
        .iter()
        .copied()
        .find(|&si| (st.actors[ruid].skill_slots[si].sec_flags & BOMB_SLOT_FL_SLING) == 0)
        .unwrap();
    let sling_si = b_slots[..n_bs]
        .iter()
        .copied()
        .find(|&si| (st.actors[ruid].skill_slots[si].sec_flags & BOMB_SLOT_FL_SLING) != 0)
        .unwrap();

    // 1. Throw 0 AP offhand fire bomb at near_tile
    assert!(execute_throw_bomb_slot_rs(&mut st, ruid, near_tile, BOMB_SUB_FIRE, Some(hand_si)));
    assert_eq!(st.actors[ruid].ap, 9, "0 AP offhand fire bomb must leave 9 AP");
    assert_eq!(st.actors[ruid].skill_slots[hand_si].flags & SSLOT_FL_USABLE, 0, "hand slot must be spent");
    assert_ne!(st.actors[ruid].skill_slots[sling_si].flags & SSLOT_FL_USABLE, 0, "sling slot must stay usable");
    assert_ne!(st.actors[ruid].bomb_mask & BOMB_FIRE, 0, "bomb_mask must retain BOMB_FIRE for sling slot");
    assert_ne!(st.actors[ruid].sling_bomb_mask & BOMB_FIRE, 0, "sling_bomb_mask must retain BOMB_FIRE");
    // Re-throwing spent hand slot must fail
    assert!(!execute_throw_bomb_slot_rs(&mut st, ruid, near_tile, BOMB_SUB_FIRE, Some(hand_si)));

    // 2. Immediately chain sling fire bomb at far_tile (dist 5)
    assert!(execute_throw_bomb_slot_rs(&mut st, ruid, far_tile, BOMB_SUB_FIRE, Some(sling_si)));
    assert_eq!(st.actors[ruid].ap, 4, "sling fire bomb must spend 5 AP (9 -> 4)");
    assert_eq!(st.actors[ruid].skill_slots[sling_si].flags & SSLOT_FL_USABLE, 0, "sling slot must now be spent");
    assert_eq!(st.actors[ruid].bomb_mask & BOMB_FIRE, 0, "bomb_mask must clear after all sources spent");
    assert_eq!(st.actors[ruid].sling_bomb_mask & BOMB_FIRE, 0, "sling_bomb_mask must clear");
    assert!(st.fire_tile_turns[near_tile as usize] > 0 && st.fire_tile_turns[far_tile as usize] > 0);
}

#[test]
fn test_gen88_pre_s5_2_pet_fat_rec_schrat_warwolf_and_zero_sentinel() {
    assert_eq!(PetTemplateKind::LivingSchrat.default_fat_rec(), 25);
    assert_eq!(PetTemplateKind::UndeadSchrat.default_fat_rec(), 25);
    assert_eq!(PetTemplateKind::Warwolf.default_fat_rec(), 20);
    assert_eq!(PetTemplateKind::LivingUnhold.default_fat_rec(), 30);
    assert_eq!(PetTemplateKind::LivingFrostUnhold.default_fat_rec(), 30);
    assert_eq!(PetTemplateKind::Wardog.default_fat_rec(), 15);

    let run_pet = |pet_type: &str, pet_stats: serde_json::Value| -> i16 {
        let mut a0 = align_live_actor(10, 0, 6, 6);
        a0["skSlots"] = serde_json::json!([
            ["actives.unleash_companion", 4, 15, 1, 1, 0, 8, 100, 0, 0, 0]
        ]);
        a0["petType"] = serde_json::json!(pet_type);
        a0["petStats"] = pet_stats;
        let e0 = align_live_actor(20, 1, 10, 6);
        let (mut st, ruid, _) = align_parse_live(vec![a0, e0], 89002);
        let spawn_tile = st.map.neighbors[st.actors[ruid].tile as usize][0];
        assert!(spawn_pet_from_profile(&mut st, ruid, spawn_tile));
        let pet_u = st.occ_actor[spawn_tile as usize] as usize;
        st.actors[pet_u].fat_rec
    };

    // 20-element petStats with sentinel `0` must fall back to Rust species defaults (never overwrite with 15!).
    let ps_sentinel_0 = serde_json::json!([100, 100, 0, 0, 9, 200, 65, 0, 10, 10, 100, 60, 30, 50, 4, 10, 1, 0, 16, 0]);
    assert_eq!(run_pet("companions_schrat", ps_sentinel_0.clone()), 25, "Schrat sentinel 0 -> 25");
    assert_eq!(run_pet("bgp_pet_schrat", ps_sentinel_0.clone()), 25, "Undead Schrat sentinel 0 -> 25");
    assert_eq!(run_pet("warwolf", ps_sentinel_0.clone()), 20, "Warwolf sentinel 0 -> 20");
    assert_eq!(run_pet("companions_unhold_frost", ps_sentinel_0.clone()), 30, "Frost Unhold sentinel 0 -> 30");
    assert_eq!(run_pet("wardog", ps_sentinel_0), 15, "Wardog sentinel 0 -> 15");

    // Explicit positive 20th element overrides species default.
    let ps_override = serde_json::json!([100, 100, 0, 0, 9, 200, 65, 0, 10, 10, 100, 60, 30, 50, 4, 10, 1, 0, 16, 22]);
    assert_eq!(run_pet("companions_schrat", ps_override), 22, "Explicit positive petStats[19]=22 must override");
}

#[test]
fn test_gen88_pre_s5_3_frost_unhold_natural_head_armor_and_resolve() {
    let base_u = PetSpawnProfile::from_kind(PetTemplateKind::LivingUnhold);
    let frost_u = PetSpawnProfile::from_kind(PetTemplateKind::LivingFrostUnhold);
    let armored_frost_u = PetSpawnProfile::from_kind(PetTemplateKind::LivingArmoredFrostUnhold);

    assert_eq!(PetTemplateKind::from_tag_or_skill("companions_unhold_frost"), PetTemplateKind::LivingFrostUnhold);
    assert_eq!(
        PetTemplateKind::from_tag_or_skill("companions_unhold_frost_armored"),
        PetTemplateKind::LivingArmoredFrostUnhold
    );
    assert_eq!(frost_u.head_arm, 90, "Ordinary Frost Unhold must have natural 90 head armor");
    assert_eq!(frost_u.body_arm, 0, "Ordinary Frost Unhold must have 0 body armor");
    assert_eq!(frost_u.brav, base_u.brav + 20, "Ordinary Frost Unhold must have +20 bravery over base Unhold");
    assert_eq!(armored_frost_u.head_arm, 90);
    assert_eq!(armored_frost_u.body_arm, 190, "Armored Frost Unhold must add 190 body armor");
    assert_eq!(armored_frost_u.brav, base_u.brav + 20);
}

#[test]
fn test_gen88_pre_s5_4_worn_down_4dec_f32_18_225_precision() {
    // Boundary case: `18.225 * 1.1 = 20.0475 -> roundToDec(1) = 20.0 -> ceil = 20`.
    // Old 2-decimal truncation rounded 18.225 -> 18.23 -> 18.23 * 1.1 = 20.053 -> 20.1 -> 21 (+1 error!).
    let mut a0 = align_live_actor(10, 0, 6, 6);
    a0["skSlots"] = serde_json::json!([
        ["actives.slash", 4, 19, 1, 1, 0, 9, 100, 0, 25, 131]
    ]);
    a0["skFatAdd"] = serde_json::json!([0]);
    a0["skFatRaw"] = serde_json::json!([18.225]);
    let e0 = align_live_actor(20, 1, 7, 6);
    let (mut st, ruid, _) = align_parse_live(vec![a0, e0], 89004);
    assert!((st.actors[ruid].slot_fat_raw[0] - 18.225).abs() < 1e-4);
    assert_eq!(st.actors[ruid].slot_ap_fat_by_idx(0).1, 19);
    st.actors[ruid].effects2 |= EFF2_WORN_DOWN;
    assert_eq!(
        st.actors[ruid].slot_ap_fat_by_idx(0).1,
        20,
        "18.225 * 1.1 = 20.0475 must round to 20, NOT 21"
    );
}

#[test]
fn test_gen88_pre_s5_5_repel_keeps_unknockbackable_targets_and_staggers() {
    // Actor has `actives.repel` at (6,6); two enemies at distance 2:
    // - e_kb (8,6): knockbackable elite
    // - e_imm (4,6): FL_IMM_KB (cannot be knocked back, but still legally targeted & staggered!)
    let mut a0 = align_live_actor(10, 0, 6, 6);
    a0["msk"] = serde_json::json!(150);
    a0["ap"] = serde_json::json!(9);
    a0["skSlots"] = serde_json::json!([
        ["actives.impale", 5, 12, 1, 2, 0, 9, 100, 0, 25, 137],
        ["actives.repel", 5, 20, 2, 2, 0, 137, 100, 0, 25, 137]
    ]);
    let mut e_kb = align_live_actor(20, 1, 8, 6);
    e_kb["isHvt"] = serde_json::json!(true);
    let mut e_imm = align_live_actor(21, 1, 4, 6);
    e_imm["immKB"] = serde_json::json!(true);

    let (base_st, ruid, smap) = align_parse_live(vec![a0, e_kb, e_imm], 89005);
    assert_ne!(base_st.actors[2].flags & FL_IMM_KB, 0);

    let cands = generate_candidates_rs(&base_st, ruid, 32);
    let rep_kb = cands
        .iter()
        .find(|c| c.kind == 9 && c.target_uid == 1)
        .expect("knockbackable Repel target must enter candidates");
    let rep_imm = cands
        .iter()
        .find(|c| c.kind == 9 && c.target_uid == 2)
        .expect("unknockbackable FL_IMM_KB Repel target must still enter candidates");
    assert!(
        rep_kb.prio_q > rep_imm.prio_q,
        "knockbackable Repel target ({}) must outrank unknockbackable target ({})",
        rep_kb.prio_q,
        rep_imm.prio_q
    );
    assert_eq!(smap[ruid].resolve_selected_skill_id(&base_st.actors[ruid], rep_imm), "actives.repel");

    // Executing Repel on the unknockbackable target must succeed (no fallback) and apply EFF_STAGGERED!
    let mut st = base_st.fast_clone(89006);
    let old_tile = st.actors[2].tile;
    assert_eq!(execute_candidate_rs(&mut st, ruid, rep_imm, REGIME_ENEMY_AGGRO), 1);
    assert_eq!(st.actors[2].tile, old_tile, "FL_IMM_KB target must stay on tile");
    assert_ne!(st.actors[2].effects & EFF_STAGGERED, 0, "Repel hit on FL_IMM_KB target must still apply Staggered");
}

#[test]
fn test_gen88_pre_s5_6_aoe_slot_hit_bonus_mults_and_round_swing_no_ff() {
    // 1. Live `actives.split` with `hit_bonus = 0` and `dmg_mult_pct = 150` must honor slot hit_bonus (NOT -15!) and 1.5x dmg!
    let mut a0 = align_live_actor(10, 0, 6, 6);
    a0["msk"] = serde_json::json!(95);
    a0["dMin"] = serde_json::json!(40);
    a0["dMax"] = serde_json::json!(40);
    a0["dirM"] = serde_json::json!(1.0);
    a0["skSlots"] = serde_json::json!([
        ["actives.overhead_strike", 6, 15, 1, 1, 0, 9, 100, 100, 100, 131],
        ["actives.split", 6, 25, 1, 2, 0, 11, 150, 100, 100, 131]
    ]);
    let mut e1 = align_live_actor(20, 1, 6, 7);
    e1["mdef"] = serde_json::json!(0);
    e1["hp"] = serde_json::json!(100);
    e1["hpMax"] = serde_json::json!(100);
    e1["bArm"] = serde_json::json!(0);
    e1["hArm"] = serde_json::json!(0);
    let mut e2 = e1.clone();
    e2["id"] = serde_json::json!(21);
    e2["y"] = serde_json::json!(8);

    let (mut st, ruid, _) = align_parse_live(vec![a0, e1, e2], 89007);
    st.actors[ruid].head_chance = 0; // deterministic body hit
    let split_si = st.actors[ruid].find_skill_slot_idx(SSID_AOE_SPLIT).unwrap();
    let aim = st.actors[1].tile;
    let c_split = CandidateAction::with_slot(AOE_SPLIT_KIND, split_si as i8, aim, 1, 93);
    // Run in expected-value mode so exact hit chance (95% vs old 80%) and 1.5x dmg_mult (60 vs 40) are deterministic!
    st.expected_afterstate_mode = true;
    assert_eq!(execute_candidate_rs(&mut st, ruid, &c_split, REGIME_ENEMY_AGGRO), 1);
    let dmg_dealt = 100 - st.actors[1].hp;
    // Expected damage with hit_bonus=0 (95% hit) & dmg_mult=1.50: 40 * 1.50 * 0.95 = 57 (old -15 & 1.0x gave 40 * 0.80 = 32!)
    assert!(
        dmg_dealt >= 50,
        "AOE_SPLIT must use slot hit_bonus=0 and dmg_mult=1.50 (dealt={dmg_dealt}, expected ~57)"
    );

    // 2. `actives.round_swing` (AOE_THRESH_KIND) MUST keep the `nal_hit == 0` no-friendly-fire hard guardrail!
    let mut a_rs = align_live_actor(10, 0, 6, 6);
    a_rs["skSlots"] = serde_json::json!([
        ["actives.split_man", 6, 15, 1, 1, 0, 9, 100, 100, 40, 131],
        ["actives.round_swing", 6, 30, 1, 1, -15, 11, 100, 100, 40, 131]
    ]);
    let ally_adj = align_live_actor(11, 0, 6, 7);
    let foe_adj1 = align_live_actor(20, 1, 7, 6);
    let foe_adj2 = align_live_actor(21, 1, 5, 6);
    let (st_ff, r_ff, _) = align_parse_live(vec![a_rs, ally_adj, foe_adj1, foe_adj2], 89008);
    let cands_ff = generate_candidates_rs(&st_ff, r_ff, 32);
    assert!(
        !cands_ff.iter().any(|c| c.kind == AOE_THRESH_KIND),
        "round_swing MUST NOT enter candidates when an adjacent ally would be hit (nal_hit == 0 guardrail)"
    );
}

#[test]
fn test_gen88_pre_s5_7_aoe_aim_cliff_height_filter() {
    // Actor at (6,6) level 0; neighbor d0=0 (6,7) is a cliff (level 2); enemies sit at d0+5 and d0+4 on level 0.
    // `AOE_SWING_KIND` must NOT emit cliff `aim = (6,7)` because `|lvl(a) - lvl(aim)| == 2 > 1`!
    let mut a0 = align_live_actor(10, 0, 6, 6);
    a0["skSlots"] = serde_json::json!([
        ["actives.overhead_strike", 6, 15, 1, 1, 0, 9, 100, 100, 25, 131],
        ["actives.swing", 6, 25, 1, 1, -5, 11, 100, 100, 25, 131]
    ]);
    // For even x=6: d=0 -> (6,7), d=5 -> (5,6), d=4 -> (5,5)
    let e1 = align_live_actor(20, 1, 5, 6);
    let e2 = align_live_actor(21, 1, 5, 5);
    let payload = serde_json::json!({
        "w": 16,
        "h": 16,
        "round": 2,
        "night": false,
        "oath": 0,
        "rootId": 10,
        "tiles": [[6, 7, 2, 0, 0, 0, 0], [6, 8, 2, 0, 0, 0, 0]],
        "actors": [a0, e1, e2],
    });
    let (st, ruid, _) = parse_live_public_json_with_skill_maps(&payload.to_string(), 89009).unwrap();
    let cliff_tile = st.map.neighbors[st.actors[ruid].tile as usize][0];
    assert_eq!(st.map.levels[cliff_tile as usize], 2);

    // Geometry helper itself must reject cliff aim
    let (_, n_cliff) = aoe_swing_tiles(&st.map, st.actors[ruid].tile, cliff_tile);
    assert_eq!(n_cliff, 0, "aoe_swing_tiles must return 0 for cliff aim (|dlvl| == 2)");

    // Candidate enumeration must NOT emit cliff_tile as AOE_SWING aim, while valid level-0 aim (5,6) IS emitted!
    let cands = generate_candidates_rs(&st, ruid, 32);
    assert!(
        !cands.iter().any(|c| c.kind == AOE_SWING_KIND && c.dest_tile == cliff_tile),
        "AOE_SWING must filter out cliff aim tile"
    );
    let valid_aim = st.actors[1].tile;
    assert!(
        cands.iter().any(|c| c.kind == AOE_SWING_KIND && c.dest_tile == valid_aim),
        "AOE_SWING must still emit valid level-0 aim tile"
    );

    // Also verify `aoe_reap_or_thresh_tiles` rejects dist-2 cliff aim (`|dlvl| == 2`, tile (6,8)).
    let dist2_cliff = st.map.neighbors[cliff_tile as usize][0];
    assert_eq!(st.map.levels[dist2_cliff as usize], 2);
    let (_, n_reap_cliff) = aoe_reap_or_thresh_tiles(&st.map, st.actors[ruid].tile, dist2_cliff, true);
    assert_eq!(n_reap_cliff, 0, "reap must reject dist-2 cliff aim (|dlvl| == 2)");
}

#[test]
fn test_gen88_pre_s5_8_coat_poison_and_spider_poison_e2e() {
    // Verify ABI invariants remain untouched
    assert_eq!(std::mem::size_of::<CandidateAction>(), 8);
    assert_eq!(std::mem::size_of::<SkillSlot>(), 12);
    assert_eq!(std::mem::size_of::<BagWeaponSlot>(), 16);

    // 1. `actives.coat_poison`: live parse -> candidate -> exact skill ID -> execution -> attack poisons target!
    let mut a0 = align_live_actor(10, 0, 6, 6);
    a0["ap"] = serde_json::json!(9);
    a0["fat"] = serde_json::json!(0);
    a0["msk"] = serde_json::json!(150);
    a0["dMin"] = serde_json::json!(30);
    a0["dMax"] = serde_json::json!(30);
    a0["dirM"] = serde_json::json!(1.0);
    a0["skSlots"] = serde_json::json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 100, 100, 131],
        ["actives.coat_poison", 3, 5, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    let mut e0 = align_live_actor(20, 1, 7, 6);
    e0["bArm"] = serde_json::json!(0);
    e0["hArm"] = serde_json::json!(0);
    e0["hp"] = serde_json::json!(100);
    e0["hpMax"] = serde_json::json!(100);

    let (mut st, ruid, smap) = align_parse_live(vec![a0, e0.clone()], 89011);
    let cp_si = st.actors[ruid].find_skill_slot_idx(SSID_COAT_POISON).expect("coat_poison slot parsed");
    let cands = generate_candidates_rs(&st, ruid, 32);
    let cp_cand = cands
        .iter()
        .find(|c| c.kind == TACTICAL_BUFF_KIND && c.dest_tile == BUFF_SUB_COAT_POISON)
        .expect("actives.coat_poison must enter candidates");
    assert_eq!(cp_cand.slot_idx, cp_si as i8);
    assert_eq!(smap[ruid].resolve_selected_skill_id(&st.actors[ruid], cp_cand), "actives.coat_poison");

    assert_eq!(execute_candidate_rs(&mut st, ruid, cp_cand, REGIME_ENEMY_AGGRO), 1);
    assert_eq!(st.actors[ruid].ap, 6, "coat_poison spends 3 AP");
    assert_eq!(st.actors[ruid].fat, 5, "coat_poison spends 5 Fat");
    assert_eq!(st.actors[ruid].goblin_coat_attacks, 4);
    assert_eq!(st.actors[ruid].skill_slots[cp_si].flags & SSLOT_FL_USABLE, 0, "consumable slot must clear USABLE");
    // Cannot cast a second time
    assert!(!execute_tactical_buff_targeted_rs(&mut st, ruid, BUFF_SUB_COAT_POISON, -1));

    // Subsequent primary attack applies Goblin Poison and decrements goblin_coat_attacks 4 -> 3!
    let p_atk = AttackProfile::primary_of(&st.actors[ruid]);
    assert!(execute_attack(&mut st, ruid, 1, &p_atk));
    assert_eq!(st.actors[ruid].goblin_coat_attacks, 3);
    assert_ne!(st.actors[1].effects & EFF_POISONED, 0, "coated attack must apply EFF_POISONED");

    // 2. `actives.coat_spider_poison`: live parse -> candidate -> exact skill ID -> execution -> attack spider-poisons target!
    let mut a1 = align_live_actor(10, 0, 6, 6);
    a1["ap"] = serde_json::json!(9);
    a1["fat"] = serde_json::json!(0);
    a1["msk"] = serde_json::json!(150);
    a1["dMin"] = serde_json::json!(30);
    a1["dMax"] = serde_json::json!(30);
    a1["dirM"] = serde_json::json!(1.0);
    a1["skSlots"] = serde_json::json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 100, 100, 131],
        ["actives.coat_spider_poison", 3, 5, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    let (mut st2, r2, smap2) = align_parse_live(vec![a1, e0], 89012);
    let sp_si = st2.actors[r2].find_skill_slot_idx(SSID_COAT_SPIDER_POISON).expect("coat_spider_poison slot parsed");
    let cands2 = generate_candidates_rs(&st2, r2, 32);
    let sp_cand = cands2
        .iter()
        .find(|c| c.kind == TACTICAL_BUFF_KIND && c.dest_tile == BUFF_SUB_COAT_SPIDER_POISON)
        .expect("actives.coat_spider_poison must enter candidates");
    assert_eq!(sp_cand.slot_idx, sp_si as i8);
    assert_eq!(smap2[r2].resolve_selected_skill_id(&st2.actors[r2], sp_cand), "actives.coat_spider_poison");

    assert_eq!(execute_candidate_rs(&mut st2, r2, sp_cand, REGIME_ENEMY_AGGRO), 1);
    assert_eq!(st2.actors[r2].spider_coat_attacks, 4);
    let p_atk2 = AttackProfile::primary_of(&st2.actors[r2]);
    assert!(execute_attack(&mut st2, r2, 1, &p_atk2));
    assert_eq!(st2.actors[r2].spider_coat_attacks, 3);
    assert_ne!(st2.actors[1].effects2 & EFF2_SPIDER_POISON, 0, "spider coated attack must apply EFF2_SPIDER_POISON");
    assert_eq!(st2.actors[1].spider_poison_stacks, 1);
}

#[test]
fn test_track3_1_undead_fatigue_per_unit_rule_shieldwall_141672() {
    // 1. Live Pale Sovereign promoted undead brother (#299/#475, id=141672):
    //    `isUd=true`, `fat=20/57`, `skSlots=[["actives.shieldwall", 4, 20, ...]]` WITHOUT explicit `usesFat` key.
    //    Must infer `uses_fatigue() == true` and charge exact 4 AP, +20 Fat on Shieldwall!
    let mut bro_ud = align_live_actor(141672, 0, 15, 17);
    bro_ud["isUd"] = serde_json::json!(true);
    bro_ud["hasSh"] = serde_json::json!(true);
    bro_ud["fat"] = serde_json::json!(20);
    bro_ud["fatMax"] = serde_json::json!(57);
    bro_ud["fatRec"] = serde_json::json!(15);
    bro_ud["ap"] = serde_json::json!(7);
    bro_ud["skSlots"] = serde_json::json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 100, 25, 131],
        ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    // 2. Vanilla enemy Ancient Dead skeleton (`isUd=true`, `isSkel=true`, `fat=0`, all skSlots fat=0, `mvC` fat=0):
    //    Must remain `uses_fatigue() == false` and charge 4 AP, +0 Fat!
    let mut skel_enemy = align_live_actor(200001, 1, 16, 17);
    skel_enemy["isUd"] = serde_json::json!(true);
    skel_enemy["isSkel"] = serde_json::json!(true);
    skel_enemy["hasSh"] = serde_json::json!(true);
    skel_enemy["fat"] = serde_json::json!(0);
    skel_enemy["fatMax"] = serde_json::json!(100);
    skel_enemy["ap"] = serde_json::json!(9);
    skel_enemy["mvC"] = serde_json::json!([2, 0, 3, 0, 4, 0]);
    skel_enemy["skSlots"] = serde_json::json!([
        ["actives.thrust", 4, 0, 1, 1, 0, 9, 100, 100, 25, 131],
        ["actives.shieldwall", 4, 0, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    // 3. Round-1 fatigue-using undead at `fat=0` with explicit `"usesFat": true` from updated `micro_rollout.nut`
    let mut bro_ud_r1 = align_live_actor(141673, 0, 14, 17);
    bro_ud_r1["isUd"] = serde_json::json!(true);
    bro_ud_r1["usesFat"] = serde_json::json!(true);
    bro_ud_r1["hasSh"] = serde_json::json!(true);
    bro_ud_r1["fat"] = serde_json::json!(0);
    bro_ud_r1["fatMax"] = serde_json::json!(60);
    bro_ud_r1["ap"] = serde_json::json!(9);
    bro_ud_r1["skSlots"] = serde_json::json!([
        ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);

    let (mut st, ruid, _) = align_parse_live(vec![bro_ud, skel_enemy, bro_ud_r1], 89101);
    assert!(st.actors[ruid].uses_fatigue(), "Promoted undead brother 141672 must use fatigue");
    assert!(!st.actors[1].uses_fatigue(), "Vanilla Ancient Dead skeleton must remain fatigue-exempt");
    assert!(st.actors[2].uses_fatigue(), "Explicit usesFat=true undead must use fatigue at R1 fat=0");

    let c_sw = CandidateAction::new(5, st.actors[ruid].tile, -1, 90);
    assert_eq!(execute_candidate_rs(&mut st, ruid, &c_sw, REGIME_ENEMY_AGGRO), 1);
    assert_eq!(st.actors[ruid].ap, 3, "Shieldwall must spend 4 AP (7 -> 3)");
    assert_eq!(st.actors[ruid].fat, 40, "Promoted undead brother Shieldwall must add +20 Fat (20 -> 40)");

    let c_sw_skel = CandidateAction::new(5, st.actors[1].tile, -1, 90);
    assert_eq!(execute_candidate_rs(&mut st, 1, &c_sw_skel, REGIME_ENEMY_AGGRO), 1);
    assert_eq!(st.actors[1].ap, 5, "Skeleton Shieldwall must spend 4 AP (9 -> 5)");
    assert_eq!(st.actors[1].fat, 0, "Vanilla skeleton Shieldwall must stay +0 Fat");
}

#[test]
fn test_track3_2_passing_step_honors_live_slot_fatigue_5_not_6() {
    // Reproduces #54: Passing Step live slot reports `0 AP, +5 Fat`, while flat `mvC=[2,4,...]` + hardcoded `+2`
    // overcharged `+6 Fat`. Both candidate generation and execution must charge exact `+5 Fat` at live root tile!
    let mut a0 = align_live_actor(10, 0, 6, 6);
    a0["ap"] = serde_json::json!(4);
    a0["fat"] = serde_json::json!(10);
    a0["fatMax"] = serde_json::json!(100);
    a0["mvC"] = serde_json::json!([2, 4, 3, 6, 4, 14]);
    a0["psReady"] = serde_json::json!(true);
    a0["skSlots"] = serde_json::json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 100, 25, 131],
        ["actives.rf_passing_step", 0, 5, 1, 1, 0, 8, 100, 0, 0, 0]
    ]);
    let e0 = align_live_actor(20, 1, 7, 6);
    let (mut st, ruid, _) = align_parse_live(vec![a0, e0], 89102);

    let cands = generate_candidates_rs(&st, ruid, 32);
    let ps_cand = cands
        .iter()
        .find(|c| c.kind == PASSING_STEP_KIND)
        .copied()
        .expect("Passing Step candidate must be generated");
    assert_eq!(execute_candidate_rs(&mut st, ruid, &ps_cand, REGIME_ENEMY_AGGRO), 1);
    assert_eq!(st.actors[ruid].ap, 4, "Passing Step must spend 0 AP (4 -> 4)");
    assert_eq!(st.actors[ruid].fat, 15, "Passing Step must spend live slot +5 Fat (10 -> 15), NOT +6");
    assert_eq!(st.actors[ruid].tile, ps_cand.dest_tile);

    // Also verify rollout fallback (after moving away from live root tile) respects Athletic `mv_fat[0]=3` -> 3+2=5
    st.actors[ruid].mv_fat = [3, 6, 12];
    st.actors[ruid].tiles_moved += 1;
    assert_eq!(st.actors[ruid].passing_step_mode_ap_fat(0, 2), (0, 5));
}

#[test]
fn test_track3_3_curse_of_ages_empty_and_ally_centers_outcover_enemy_tiles() {
    assert_eq!(std::mem::size_of::<CandidateAction>(), 8);

    // Place 5 enemies around empty center tile (10,10) so empty (10,10) covers ALL 5 foes,
    // whereas every enemy tile covers at most 3 foes! (Matches live #371 `(17,16)` covering 5 vs max 4.)
    let mut mentor = align_live_actor(10, 0, 6, 10);
    mentor["isChief"] = serde_json::json!(true);
    mentor["canCurse"] = serde_json::json!(true);
    mentor["ap"] = serde_json::json!(9);
    mentor["fat"] = serde_json::json!(0);
    mentor["fatMax"] = serde_json::json!(120);
    mentor["skSlots"] = serde_json::json!([
        ["actives.bgp_necro_curse_of_ages", 6, 24, 1, 7, 0, 8, 100, 0, 0, 0]
    ]);

    // Build a 16x16 map first to read exact 6 neighbors of (10,10) cleanly
    let dummy_e = align_live_actor(20, 1, 10, 11);
    let (probe, _, _) = align_parse_live(vec![mentor.clone(), dummy_e], 89103);
    let center_t = (0..probe.map.n_tiles)
        .find(|&t| probe.map.pos_x[t] == 10 && probe.map.pos_y[t] == 10)
        .unwrap() as i16;
    let nbs: Vec<(i16, i16)> = (0..5)
        .map(|d| {
            let nt = probe.map.neighbors[center_t as usize][d] as usize;
            (probe.map.pos_x[nt], probe.map.pos_y[nt])
        })
        .collect();

    let mut actors = vec![mentor.clone()];
    for (idx, &(nx, ny)) in nbs.iter().enumerate() {
        let mut e = align_live_actor(20 + idx as i64, 1, nx as i64, ny as i64);
        e["hp"] = serde_json::json!(100);
        e["hpMax"] = serde_json::json!(100);
        actors.push(e);
    }

    // Case A: Empty tile (10,10) is optimal center (covers 5 foes, every enemy tile covers <= 3)
    let (mut st, ruid, smap) = align_parse_live(actors.clone(), 89104);
    let cands = generate_candidates_rs(&st, ruid, 32);
    let curse_cands: Vec<&CandidateAction> = cands.iter().filter(|c| c.kind == 27).collect();
    assert!(!curse_cands.is_empty(), "Curse of Ages candidates must be generated");
    let best_cu = curse_cands.iter().max_by_key(|c| c.prio_q).unwrap();
    assert_eq!(best_cu.dest_tile, center_t, "Empty center tile covering 5 foes must rank #1 for Curse of Ages");
    assert_eq!(best_cu.target_uid, -1, "Empty center tile must have target_uid == -1");
    assert_eq!(smap[ruid].resolve_selected_skill_id(&st.actors[ruid], best_cu), "actives.bgp_necro_curse_of_ages");

    // Execute candidate -> all 5 surrounding enemies receive EFF_CURSED!
    assert_eq!(execute_candidate_rs(&mut st, ruid, best_cu, REGIME_ENEMY_AGGRO), 1);
    assert_eq!(st.actors[ruid].ap, 3, "Curse of Ages spends 6 AP");
    assert_eq!(st.actors[ruid].fat, 24, "Curse of Ages spends 24 Fat");
    let cursed_foes = (1..=5).filter(|&u| (st.actors[u].effects & EFF_CURSED) != 0 && st.actors[u].curse_turns >= 3).count();
    assert_eq!(cursed_foes, 5, "Casting on empty center tile must curse ALL 5 surrounding enemies");

    // Case B: Ally-occupied center tile (10,10) is ALSO legal, friendly-safe, and covers all 5 enemies!
    let ally_center = align_live_actor(11, 0, 10, 10);
    actors.push(ally_center);
    let (mut st_ally, ruid_a, _) = align_parse_live(actors, 89105);
    let ally_uid = 6usize;
    assert_eq!(st_ally.actors[ally_uid].tile, center_t);
    let cands_a = generate_candidates_rs(&st_ally, ruid_a, 32);
    let best_cu_a = cands_a.iter().filter(|c| c.kind == 27).max_by_key(|c| c.prio_q).unwrap();
    assert_eq!(best_cu_a.dest_tile, center_t, "Ally-occupied center tile covering 5 foes must rank #1");
    assert_eq!(best_cu_a.target_uid, -1, "Ally-occupied center tile must set target_uid == -1");
    assert_eq!(execute_candidate_rs(&mut st_ally, ruid_a, best_cu_a, REGIME_ENEMY_AGGRO), 1);
    let cursed_foes_a = (1..=5).filter(|&u| (st_ally.actors[u].effects & EFF_CURSED) != 0).count();
    assert_eq!(cursed_foes_a, 5, "Casting on ally-occupied center must curse all 5 surrounding foes");
    assert_eq!(st_ally.actors[ally_uid].effects & EFF_CURSED, 0, "Curse of Ages must remain strictly friendly-safe");
}

#[test]
fn test_track3_fatigue_explicit_and_legacy_undead() {
    use serde_json::json;
    let mut skel = align_live_actor(24279, 1, 5, 5);
    skel["isUd"] = json!(true);
    skel["isSkel"] = json!(true);
    skel["mvC"] = json!([2, 4, 3, 6, 4, 14]);
    skel["skSlots"] = json!([
        ["actives.slash", 4, 0, 1, 1, 0, 9],
        ["actives.rotation", 3, 20, 1, 1, 0, 8]
    ]);
    let check = |unit, expected| {
        let (b, u, _) = align_parse_live(vec![unit, align_live_actor(900, 0, 10, 5)], 89111);
        assert_eq!(b.actors[u].uses_fatigue(), expected);
        assert_eq!(b.actors[u].step_ap_fat(0, 0), (2, if expected { 4 } else { 0 }));
    };
    check(skel.clone(), false);
    skel["skFatRaw"] = json!([0, 0]);
    check(skel.clone(), false);
    skel["fat"] = json!(20);
    check(skel.clone(), false);
    skel["usesFat"] = json!(true);
    check(skel.clone(), true);
    skel["skFatRaw"] = json!([10, 20]);
    skel["usesFat"] = json!(false);
    check(skel.clone(), false);
    skel["isUd"] = json!(false);
    skel["isSkel"] = json!(false);
    check(skel, false);

    let mut promoted = align_live_actor(141672, 0, 6, 5);
    promoted["isUd"] = json!(true);
    promoted["livBond"] = json!(true);
    promoted["skSlots"] = json!([["actives.shieldwall", 4, 20, 0, 0, 0, 8]]);
    promoted["skFatRaw"] = json!([20]);
    check(promoted.clone(), true);
    promoted["usesFat"] = json!(false);
    check(promoted, false);
}

fn step_quote_scene() -> (FlatBattleState, usize, i16) {
    use serde_json::json;
    let mut a = align_live_actor(10, 0, 6, 6);
    a["mvC"] = json!([2, 4, 3, 6, 4, 14]);
    a["psRdy"] = json!(1);
    a["skSlots"] = json!([["actives.rf_passing_step", 0, 5, 1, 1, 0, 8]]);
    let (mut b, u, _) = align_parse_live(vec![a, align_live_actor(20, 1, 7, 6)], 89112);
    let rough = b.map.neighbors[b.actors[u].tile as usize].iter().copied()
        .find(|&t| t >= 0 && b.occ_actor[t as usize] < 0 && b.map.tile_dist(t, b.actors[1].tile) == 1)
        .unwrap();
    std::sync::Arc::make_mut(&mut b.map).bad_terrain[rough as usize] = 1;
    (b, u, rough)
}

fn verify_step_price(b: &mut FlatBattleState, u: usize, cost: (i16, i16)) {
    let candidate = |s: &FlatBattleState| generate_candidates_rs(s, u, 32)
        .into_iter().find(|c| c.kind == PASSING_STEP_KIND);
    b.actors[u].passing_step_ready = 1;
    b.actors[u].ap = 4;
    b.actors[u].fat = b.actors[u].fat_max - cost.1 + 1;
    assert!(candidate(b).is_none(), "one fatigue short");
    b.actors[u].fat -= 1;
    let c = candidate(b).expect("exact fatigue budget");
    let pre = b.actors[u];
    assert_eq!(execute_candidate_rs(b, u, &c, REGIME_ENEMY_AGGRO), 1);
    assert_eq!(b.actors[u].tile, c.dest_tile);
    assert_eq!((pre.ap - b.actors[u].ap, b.actors[u].fat - pre.fat), cost);
}

#[test]
fn test_track3_passing_step_after_move_and_new_turn() {
    let (mut b, u, rough) = step_quote_scene();
    verify_step_price(&mut b.clone(), u, (0, 5));
    assert!(move_actor_opts(&mut b, u, rough, 3, 6, 1, true));
    start_new_round(&mut b);
    on_actor_turn_start(&mut b, u);
    assert_eq!(b.actors[u].tiles_moved, 0);
    verify_step_price(&mut b, u, (1, 8));
}

#[test]
fn test_track3_passing_step_displaced_without_moving() {
    let (mut b, u, rough) = step_quote_scene();
    let old = b.actors[u].tile;
    b.occ_actor.swap(old as usize, rough as usize);
    b.actors[u].tile = rough;
    assert_eq!(b.actors[u].tiles_moved, 0);
    // A negative usability flag at the old tile must expire with its price.
    let slot = b.actors[u].find_skill_slot_idx(SSID_PASSING_STEP).unwrap();
    b.actors[u].skill_slots[slot].flags &= !SSLOT_FL_USABLE;
    assert!(!b.actors[u].is_live_slot_idx_root_unusable(slot));
    verify_step_price(&mut b, u, (1, 8));
}

#[test]
fn test_track3_passing_step_stale_even_on_same_tile() {
    let (mut b, u, _) = step_quote_scene();
    let mut next_round = b.clone();
    start_new_round(&mut next_round);
    verify_step_price(&mut next_round, u, (0, 6));
    on_actor_turn_start(&mut b, u);
    verify_step_price(&mut b, u, (0, 6));
}

#[test]
fn test_track3_passing_step_regime_reprices_after_turn() {
    let (mut b, u, rough) = step_quote_scene();
    let old = b.actors[u].tile;
    assert!(move_actor_opts(&mut b, u, rough, 3, 6, 1, true));
    on_actor_turn_start(&mut b, u);
    // A second adjacent foe makes the regime use Passing Step to reduce engagement.
    let extra = b.n_actors;
    b.actors[extra] = b.actors[1];
    b.actors[extra].tile = old;
    b.occ_actor[old as usize] = extra as i16;
    b.n_actors += 1;
    b.actors[u].passing_step_ready = 1;
    let pre = b.actors[u];
    assert_eq!(step_actor_regime(&mut b, u, REGIME_ENEMY_AGGRO), 1);
    assert_ne!(b.actors[u].tile, rough);
    assert_eq!(b.actors[u].passing_step_ready, 0);
    assert_eq!((pre.ap - b.actors[u].ap, b.actors[u].fat - pre.fat), (1, 8));
}

#[test]
fn test_bag_fire_bomb_coexists_with_unusable_sling_fire_bomb() {
    // Sub-case 1: Coexisting equipped `actives.sling_fire_bomb` is flagged unusable (`SSLOT_FL_USABLE == 0`,
    // fat=25, range=2..6) while actor also carries a bag fire bomb (`bagBombs: 1`).
    // Bag candidate must resolve to `"bag:fire_bomb"` (NOT `"actives.sling_fire_bomb"`), enforce hand range 1..=3,
    // and charge hand-throw fatigue 20 (NOT sling fatigue 25).
    let payload_unusable = serde_json::json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0,
        "rootId": 100, "tq": [100, 200, 201, 300, 301], "tiles": [],
        "actors": [
            {
                "id": 100, "side": 0, "fac": 1, "x": 6, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 60, "mdef": 15, "rdef": 10, "init": 100, "brav": 65,
                "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "bombs": 1 | 32 | 64, "slingBombs": 1, "bagBombs": 1,
                "skSlots": [
                    ["actives.sling_fire_bomb", 5, 25, 2, 6, 0, 5, 100, 100, 0, 0]
                ]
            },
            {
                "id": 200, "side": 1, "fac": 2, "x": 8, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 90, "brav": 50,
                "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 201, "side": 1, "fac": 2, "x": 8, "y": 7, "hp": 90, "hpMax": 90,
                "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 89, "brav": 50,
                "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 300, "side": 1, "fac": 2, "x": 11, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 88, "brav": 50,
                "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 301, "side": 1, "fac": 2, "x": 11, "y": 7, "hp": 90, "hpMax": 90,
                "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 87, "brav": 50,
                "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st, ruid, smaps) = parse_live_public_json_with_skill_maps(&payload_unusable, 8810).expect("parse bag+unusable sling");
    let cands = generate_candidates_unpruned_rs(&st, ruid);
    let bag_cand = cands
        .iter()
        .copied()
        .find(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_FIRE)
        .expect("bag fire bomb candidate must be generated when sling slot is unusable");
    assert_eq!(bag_cand.slot_idx, SLOT_IDX_BAG, "bag fire bomb candidate must carry SLOT_IDX_BAG");
    let near_d = st.map.tile_dist(st.actors[ruid].tile, bag_cand.dest_tile);
    assert!((1..=3).contains(&near_d), "bag fire bomb target must be within hand range 1..=3, got d={near_d}");
    assert_eq!(
        smaps[ruid].resolve_selected_skill_id(&st.actors[ruid], &bag_cand),
        "bag:fire_bomb",
        "bound bag candidate must resolve to bag:fire_bomb, never actives.sling_fire_bomb"
    );
    let unbound_cand = CandidateAction { slot_idx: -1, ..bag_cand };
    assert_eq!(
        smaps[ruid].resolve_selected_skill_id(&st.actors[ruid], &unbound_cand),
        "bag:fire_bomb",
        "unbound bag candidate must also resolve to bag:fire_bomb when sling slot is unusable"
    );

    // Execute generated bag candidate: 4 AP swap + 5 AP throw = 9 AP, 20 fatigue (NOT 25!).
    let mut st_exec = st.clone();
    assert_eq!(execute_candidate_rs(&mut st_exec, ruid, &bag_cand, REGIME_DEFAULT), 1);
    assert_eq!(st_exec.actors[ruid].ap, 0, "bag fire bomb without QH must spend 4 + 5 = 9 AP");
    assert_eq!(st_exec.actors[ruid].fat, 20, "bag fire bomb must spend 20 fatigue, not sling 25");
    assert_eq!(st_exec.actors[ruid].bag_bomb_mask & BOMB_FIRE, 0, "bag fire bomb bit must be cleared");
    assert_eq!(st_exec.actors[ruid].bomb_mask & BOMB_FIRE, 0, "no usable fire bomb source remains");

    // Range checks via direct execution: d=5 (sling range) must be rejected; d=1 (hand min range) must succeed at 20 fat.
    let far_tile = st.actors[3].tile;
    assert_eq!(st.map.tile_dist(st.actors[ruid].tile, far_tile), 5);
    let mut st_far = st.clone();
    assert!(!execute_throw_bomb_rs(&mut st_far, ruid, far_tile, BOMB_SUB_FIRE));
    let d1_tile = st.map.neighbors[st.actors[ruid].tile as usize][0];
    let mut st_d1 = st.clone();
    assert!(execute_throw_bomb_rs(&mut st_d1, ruid, d1_tile, BOMB_SUB_FIRE));
    assert_eq!(st_d1.actors[ruid].fat, 20, "direct bag throw at d=1 must spend 20 fatigue");

    // Sub-case 2: Coexisting `actives.sling_fire_bomb` is flagged usable in JSON (`flags=13`) but ZoC-blocked by adjacent foe!
    let payload_zoc = serde_json::json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0,
        "rootId": 100, "tq": [100, 200, 201, 202], "tiles": [],
        "actors": [
            {
                "id": 100, "side": 0, "fac": 1, "x": 6, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 60, "mdef": 15, "rdef": 10, "init": 100, "brav": 65,
                "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "bombs": 1 | 32 | 64, "slingBombs": 1, "bagBombs": 1,
                "skSlots": [
                    ["actives.sling_fire_bomb", 5, 25, 2, 6, 0, 13, 100, 100, 0, 0]
                ]
            },
            {
                "id": 200, "side": 1, "fac": 2, "x": 5, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 91, "brav": 50,
                "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 201, "side": 1, "fac": 2, "x": 8, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 90, "brav": 50,
                "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 202, "side": 1, "fac": 2, "x": 8, "y": 7, "hp": 90, "hpMax": 90,
                "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 89, "brav": 50,
                "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st_zoc, r_zoc, sm_zoc) = parse_live_public_json_with_skill_maps(&payload_zoc, 8811).expect("parse zoc sling+bag");
    let zoc_cand = generate_candidates_unpruned_rs(&st_zoc, r_zoc)
        .into_iter()
        .find(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_FIRE)
        .expect("bag fire bomb must remain legal when sling is ZoC-blocked");
    assert_eq!(zoc_cand.slot_idx, SLOT_IDX_BAG);
    assert_eq!(
        sm_zoc[r_zoc].resolve_selected_skill_id(&st_zoc.actors[r_zoc], &zoc_cand),
        "bag:fire_bomb",
        "ZoC-blocked sling must not hijack bag:fire_bomb skill ID"
    );
    assert_eq!(execute_candidate_rs(&mut st_zoc, r_zoc, &zoc_cand, REGIME_DEFAULT), 1);
    assert_eq!(st_zoc.actors[r_zoc].fat, 20, "ZoC bag fire bomb must spend 20 fatigue, not 25");
    assert_eq!(st_zoc.actors[r_zoc].bag_bomb_mask & BOMB_FIRE, 0);
    assert_ne!(st_zoc.actors[r_zoc].sling_bomb_mask & BOMB_FIRE, 0, "unspent sling slot remains available after ZoC clears");

    // Sub-case 3: Coexisting sling fire bomb has `flags=13` and no ZoC, but actor only has 22 fatigue headroom
    // (25 fat sling unaffordable, 20 fat bag affordable): must still resolve to bag:fire_bomb and spend 20 fat.
    let mut st_fat = st.clone();
    st_fat.actors[ruid].skill_slots[0].flags |= SSLOT_FL_USABLE;
    st_fat.actors[ruid].fat = 98; // fat_max=120 -> 22 remaining
    let fat_cand = generate_candidates_unpruned_rs(&st_fat, ruid)
        .into_iter()
        .find(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_FIRE)
        .expect("bag fire bomb must be generated when 25-fat sling is unaffordable");
    assert_eq!(fat_cand.slot_idx, SLOT_IDX_BAG);
    assert_eq!(smaps[ruid].resolve_selected_skill_id(&st_fat.actors[ruid], &fat_cand), "bag:fire_bomb");
    assert_eq!(
        smaps[ruid].resolve_selected_skill_id(&st_fat.actors[ruid], &CandidateAction { slot_idx: -1, ..fat_cand }),
        "bag:fire_bomb"
    );
    assert_eq!(execute_candidate_rs(&mut st_fat, ruid, &fat_cand, REGIME_DEFAULT), 1);
    assert_eq!(st_fat.actors[ruid].fat, 118, "98 + 20 bag fire bomb fatigue = 118");
}

#[test]
fn test_scheme_a_over_64_actors_and_missing_root_fail_closed() {
    let make_actor = |id: i32, side: i32, x: i32, y: i32, hp: i32, ap: i32| {
        serde_json::json!({
            "id": id, "side": side, "fac": side + 1, "x": x, "y": y,
            "hp": hp, "hpMax": hp.max(94),
            "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
            "fat": 0, "fatMax": 110, "ap": ap, "apMax": 9,
            "msk": 75, "rsk": 45, "mdef": 15, "rdef": 10, "init": 100, "brav": 60,
            "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
        })
    };

    // Control 1 (>64 actors overflow, e.g. 65 units with an adjacent 9 HP foe at index 64):
    // Parser MUST fail-closed with `actors_overflow` instead of silently truncating index 64!
    let mut actors_65 = Vec::with_capacity(65);
    actors_65.push(make_actor(100, 0, 5, 5, 94, 9));
    for i in 1..64 {
        let side = if i < 20 { 0 } else { 1 };
        let x = 2 + (i % 12);
        let y = 2 + (i / 12) + if x == 5 && (2 + i / 12) == 5 { 8 } else { 0 };
        actors_65.push(make_actor(100 + i, side, x, y, 80, 9));
    }
    // 65th unit: adjacent 9 HP foe right next to root (5,5) at (6,5)
    actors_65.push(make_actor(900, 1, 6, 5, 9, 9));
    let payload_65 = serde_json::json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 24, "h": 24, "round": 3, "night": false, "oath": 0,
        "rootId": 100, "rootUid": 0, "tq": [100, 900], "tiles": [],
        "actors": actors_65
    })
    .to_string();
    let err_65 = parse_live_public_json_with_skill_maps(&payload_65, 8851)
        .err()
        .expect("65-actor payload must fail-closed instead of silently dropping index 64");
    assert!(
        err_65.contains("actors_overflow"),
        "expected actors_overflow error, got: {err_65}"
    );

    // Control 2 (Active actor missing from 64-actor payload while client sends bogus rootUid=0):
    // Slot 0 is 94 HP / 9 AP actor id=100, while requested rootId=999 (the 27 HP / 3 AP actor) is absent.
    // Parser MUST fail-closed with `root_actor_missing`, NEVER silently decide for slot 0!
    let actors_64_missing_root: Vec<_> = actors_65[..64].to_vec();
    let payload_missing = serde_json::json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 24, "h": 24, "round": 3, "night": false, "oath": 0,
        "rootId": 999, "rootUid": 0, "tq": [999, 100], "tiles": [],
        "actors": actors_64_missing_root
    })
    .to_string();
    let err_missing = parse_live_public_json_with_skill_maps(&payload_missing, 8852)
        .err()
        .expect("missing rootId must fail-closed instead of defaulting to slot 0");
    assert!(
        err_missing.contains("root_actor_missing"),
        "expected root_actor_missing error, got: {err_missing}"
    );

    // Control 3 (Exact 64-unit boundary with requested rootId=999 placed at slot 63):
    // Even if bogus rootUid=0 is supplied, rootId=999 resolves strictly to slot 63 (27 HP / 3 AP).
    let mut actors_64_ok = actors_65[..63].to_vec();
    actors_64_ok.push(make_actor(999, 0, 15, 15, 27, 3));
    let payload_64_ok = serde_json::json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 24, "h": 24, "round": 3, "night": false, "oath": 0,
        "rootId": 999, "rootUid": 0, "tq": [999, 100], "tiles": [],
        "actors": actors_64_ok
    })
    .to_string();
    let (st_ok, ruid_ok, _) = parse_live_public_json_with_skill_maps(&payload_64_ok, 8853)
        .expect("exact 64-actor payload containing rootId at slot 63 must succeed");
    assert_eq!(st_ok.n_actors, MAX_ACTORS);
    assert_eq!(ruid_ok, 63);
    assert_eq!(st_ok.actors[ruid_ok].hp, 27);
    assert_eq!(st_ok.actors[ruid_ok].ap, 3);

    // Control 4 (Legacy payload omitting rootId with out-of-range rootUid=-1): must fail-closed.
    let payload_bad_ruid = serde_json::json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0,
        "rootUid": -1, "tq": [], "tiles": [],
        "actors": [make_actor(100, 0, 5, 5, 94, 9), make_actor(200, 1, 8, 5, 80, 9)]
    })
    .to_string();
    let err_ruid = parse_live_public_json_with_skill_maps(&payload_bad_ruid, 8854)
        .err()
        .expect("rootUid=-1 without rootId must fail-closed");
    assert!(
        err_ruid.contains("root_uid_out_of_range"),
        "expected root_uid_out_of_range error, got: {err_ruid}"
    );

    // Control 5 (Client & server Scheme A contract parity checks):
    let nut_src = read_micro_rollout_family(std::path::Path::new("../../rules/perks"));
    assert!(nut_src.contains("local rootUid = -1;"));
    assert!(nut_src.contains("if (visActors.len() > 64 || !(rootID in visIds))"));
    assert!(nut_src.contains("if (idx >= 64) return null;"));
    assert!(nut_src.contains("if (actorParts.len() <= 1 || rootUid < 0)"));
    assert!(nut_src.contains("resolved_root_mismatch"));

    let js_src = std::fs::read_to_string(
        "../../rules/perks/ui/mods/bgp_rollout/rollout_bridge.js",
    )
    .expect("read rollout_bridge.js");
    assert!(js_src.contains("resolved_root_id:"));

    let srv_src = std::fs::read_to_string("src/bin/plan_b_server.rs")
        .expect("read plan_b_server.rs");
    assert!(srv_src.contains("actors_overflow"));
    assert!(srv_src.contains("root_actor_missing"));
    assert!(srv_src.contains("root_actor_mismatch"));
    assert!(srv_src.contains("\"resolved_root_id\": resolved_root_id"));
}

#[test]
fn test_mirror_fix1_2h_no_solo_dive_into_highground_before_shields() {
    use serde_json::json;
    assert_eq!(crate::search::F_ENT, 68);
    assert_eq!(crate::search::F_CAND, 36);
    assert_eq!(std::mem::size_of::<CandidateAction>(), 8);

    // Reproduce Noble Mirror R2: 12-AP 2H Greatsword (StandardBearer +3 AP) with two unengaged allied
    // shieldbearers behind him, enemy ranged crossbowmen present (n_ranged_foes > 0), and an unacted
    // enemy footman standing on elevated high ground (level=1) supported by an unacted enemy sergeant.
    let mut gs = align_live_actor(100, 0, 5, 6);
    gs["ap"] = json!(12);
    gs["apMax"] = json!(9);
    gs["pAp"] = json!(6);
    gs["pMaxR"] = json!(1);
    gs["is2H"] = json!(true);
    gs["hasSh"] = json!(false);
    gs["dMin"] = json!(85);
    gs["dMax"] = json!(100);
    gs["skSlots"] = json!([
        ["actives.overhead_strike", 6, 15, 1, 1, 0, 9]
    ]);

    let mut sh1 = align_live_actor(101, 0, 4, 5);
    sh1["hasSh"] = json!(true);
    sh1["shMdef"] = json!(20);
    let mut sh2 = align_live_actor(102, 0, 4, 7);
    sh2["hasSh"] = json!(true);
    sh2["shMdef"] = json!(20);

    let mut foe_hg = align_live_actor(200, 1, 8, 6);
    foe_hg["hp"] = json!(100);
    foe_hg["hpMax"] = json!(100);
    foe_hg["bArm"] = json!(150);
    foe_hg["bArmMax"] = json!(150);
    foe_hg["turnDone"] = json!(0);

    let mut foe_sup = align_live_actor(201, 1, 8, 5);
    foe_sup["turnDone"] = json!(0);

    let mut foe_xbow = align_live_actor(202, 1, 11, 6);
    foe_xbow["isRanged"] = json!(true);
    foe_xbow["pMaxR"] = json!(6);
    foe_xbow["turnDone"] = json!(0);

    let (mut st, ruid, _) = align_parse_live(
        vec![gs, sh1, sh2, foe_hg, foe_sup, foe_xbow],
        89201,
    );
    let hg_tile = st.actors[3].tile as usize;
    std::sync::Arc::make_mut(&mut st.map).levels[hg_tile] = 1;

    // Case A: Unsupported low-ground foot tile adjacent to high-ground enemy must NOT be chosen for
    // MOVE_ENGAGE_KIND (46) or STEP_AND_ATTACK_KIND (54) while shield line is unengaged.
    let cands = generate_candidates_rs(&st, ruid, 32);
    let dives_into_hg_foot = cands.iter().any(|c| {
        (c.kind == MOVE_ENGAGE_KIND || c.kind == STEP_AND_ATTACK_KIND)
            && c.dest_tile >= 0
            && st.map.tile_dist(c.dest_tile, hg_tile as i16) == 1
            && st.map.levels[c.dest_tile as usize] < st.map.levels[hg_tile]
    });
    assert!(
        !dives_into_hg_foot,
        "2H Greatsword must not dive solo into enemy high-ground foot while shieldbearers are unengaged; cands={cands:?}"
    );

    // Case B: True same-turn 1-hit lethal (enemy hp=20, armor=0) MUST still be allowed.
    let mut st_leth = st.clone();
    st_leth.actors[3].hp = 20;
    st_leth.actors[3].body_arm = 0;
    st_leth.actors[3].head_arm = 0;
    let cands_leth = generate_candidates_rs(&st_leth, ruid, 32);
    let allows_lethal_dive = cands_leth.iter().any(|c| {
        (c.kind == MOVE_ENGAGE_KIND || c.kind == STEP_AND_ATTACK_KIND)
            && c.dest_tile >= 0
            && st_leth.map.tile_dist(c.dest_tile, hg_tile as i16) == 1
    });
    assert!(
        allows_lethal_dive,
        "True same-turn 1-hit lethal should remain allowed for 2H Greatsword"
    );

    // Case C: Once a shieldbearer is already supporting adjacent to the target foot tile, 2H Greatsword
    // may step in beside the shield line and attack.
    let mut st_sup = st.clone();
    let foot_t = st_sup.map.neighbors[hg_tile]
        .iter()
        .copied()
        .find(|&nb| nb >= 0 && st_sup.occ_actor[nb as usize] < 0 && st_sup.map.tile_dist(st_sup.actors[ruid].tile, nb) <= 2)
        .expect("foot tile near high-ground enemy");
    let support_t = st_sup.map.neighbors[foot_t as usize]
        .iter()
        .copied()
        .find(|&nb| {
            nb >= 0
                && st_sup.occ_actor[nb as usize] < 0
                && nb != st_sup.actors[ruid].tile
                && st_sup.map.tile_dist(nb, hg_tile as i16) == 1
        })
        .expect("adjacent shield support tile");
    let old_sh1_t = st_sup.actors[1].tile as usize;
    st_sup.occ_actor[old_sh1_t] = -1;
    st_sup.actors[1].tile = support_t;
    st_sup.occ_actor[support_t as usize] = 1;
    let cands_sup = generate_candidates_rs(&st_sup, ruid, 32);
    let advances_with_shield = cands_sup.iter().any(|c| {
        (c.kind == MOVE_ENGAGE_KIND || c.kind == STEP_AND_ATTACK_KIND)
            && c.dest_tile == foot_t
    });
    assert!(
        advances_with_shield,
        "2H Greatsword should advance onto supported foot tile {foot_t} once allied shieldbearer is adjacent"
    );
}

#[test]
fn test_mirror_fix2_shield_knock_back_no_surround_break_or_mopup_spam() {
    use serde_json::json;

    // Shieldman (6,6) + allied melee (7,5) surrounding an FL_HVT_ELITE enemy at (7,6) on flat ground,
    // with open tile behind (7,6) and two other enemies further away so battle is mid-game.
    let mut sh = align_live_actor(100, 0, 6, 6);
    sh["hasSh"] = json!(true);
    sh["shMdef"] = json!(20);
    sh["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9],
        ["actives.knock_back", 4, 15, 1, 1, 0, 8]
    ]);

    let ally = align_live_actor(101, 0, 7, 5);
    let mut foe_sgt = align_live_actor(200, 1, 7, 6);
    foe_sgt["hvtElite"] = json!(true);
    foe_sgt["turnDone"] = json!(0);
    let foe_far1 = align_live_actor(201, 1, 12, 6);
    let foe_far2 = align_live_actor(202, 1, 12, 7);

    let (st, ruid, _) = align_parse_live(
        vec![sh, ally, foe_sgt, foe_far1, foe_far2],
        89202,
    );
    let foe_uid = 2usize;
    let push_dest = crate::policy::find_knockback_dest(&st, st.actors[ruid].tile, st.actors[foe_uid].tile);
    assert!(push_dest >= 0, "valid knockback destination behind enemy must exist");
    // Ensure ally at uid=1 is adjacent to foe_uid (so adj_allies_on_foe == 2) and NOT adjacent to push_dest.
    assert_eq!(st.map.tile_dist(st.actors[1].tile, st.actors[foe_uid].tile), 1);

    // Case A: Mid-game surrounded FL_HVT_ELITE on flat ground with no stance -> normal search must NOT emit knock_back.
    let cands_a = generate_candidates_rs(&st, ruid, 32);
    assert!(
        !cands_a.iter().any(|c| c.kind == 9 && c.target_uid == foe_uid as i16),
        "Shieldman must not knock_back a surrounded FL_HVT_ELITE enemy out of allied surround"
    );
    // Table-2 wide audit still enumerates legal knock_back via wide_items.
    let wide_a = generate_candidates_unpruned_rs(&st, ruid);
    assert!(
        wide_a.iter().any(|c| c.kind == 9 && c.target_uid == foe_uid as i16),
        "Wide Table-2 audit must still retain legal knock_back"
    );

    // Case B: Surrounded enemy holding Shieldwall whose push_dest has 0 other allied ZoC -> still suppressed!
    let mut st_sw = st.clone();
    // Move ally (uid=1) to a neighbor of foe_uid that is NOT adjacent to push_dest, so push_dest is open space.
    let open_ally_tile = st_sw.map.neighbors[st_sw.actors[foe_uid].tile as usize]
        .iter()
        .copied()
        .find(|&nb| {
            nb >= 0
                && st_sw.occ_actor[nb as usize] < 0
                && nb != push_dest
                && st_sw.map.tile_dist(nb, push_dest) > 1
        })
        .expect("ally surround tile not adjacent to push_dest");
    let old_a1 = st_sw.actors[1].tile as usize;
    st_sw.occ_actor[old_a1] = -1;
    st_sw.actors[1].tile = open_ally_tile;
    st_sw.occ_actor[open_ally_tile as usize] = 1;
    st_sw.actors[foe_uid].effects |= EFF_SHIELDWALL;
    let cands_sw = generate_candidates_rs(&st_sw, ruid, 32);
    assert!(
        !cands_sw.iter().any(|c| c.kind == 9 && c.target_uid == foe_uid as i16),
        "Must not push a surrounded Shieldwall enemy into open hexes with zero allied ZoC"
    );

    // Case C1: Enemy on high ground -> knock_back IS emitted!
    let mut st_hg = st.clone();
    let f_tile = st_hg.actors[foe_uid].tile as usize;
    std::sync::Arc::make_mut(&mut st_hg.map).levels[f_tile] = 1;
    let cands_hg = generate_candidates_rs(&st_hg, ruid, 32);
    assert!(
        cands_hg.iter().any(|c| c.kind == 9 && c.target_uid == foe_uid as i16),
        "knock_back must still be emitted to push an enemy off high ground"
    );

    // Case C2: Enemy holding Spearwall -> knock_back IS emitted to break Spearwall!
    let mut st_spw = st_sw.clone();
    st_spw.actors[foe_uid].effects = EFF_SPEARWALL;
    let cands_spw = generate_candidates_rs(&st_spw, ruid, 32);
    assert!(
        cands_spw.iter().any(|c| c.kind == 9 && c.target_uid == foe_uid as i16),
        "knock_back must still be emitted to break active Spearwall"
    );

    // Case C3: Enemy threatening adjacent ranged ally -> knock_back IS emitted to peel fragile ally!
    let mut st_peel = st.clone();
    st_peel.actors[1].flags |= FL_IS_RANGED;
    let cands_peel = generate_candidates_rs(&st_peel, ruid, 32);
    assert!(
        cands_peel.iter().any(|c| c.kind == 9 && c.target_uid == foe_uid as i16),
        "knock_back must still be emitted to peel an enemy off an adjacent ranged ally"
    );
}

#[test]
fn test_mirror_fix3_shield_bash_unblocked_for_heavy_battle_forged_tank() {
    use serde_json::json;

    // Heavy Battle Forged shieldbearer with fat_max=55, fat=35 -> fat_rem=20 (< old 40 hard gate!).
    let mut tank = align_live_actor(100, 0, 6, 6);
    tank["hasSh"] = json!(true);
    tank["shMdef"] = json!(20);
    tank["fat"] = json!(35);
    tank["fatMax"] = json!(55);
    tank["msk"] = json!(95);
    tank["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9],
        ["actives.rf_shield_bash", 4, 11, 1, 1, 0, 8]
    ]);

    let mut foe_2h = align_live_actor(200, 1, 7, 6);
    foe_2h["is2H"] = json!(true);
    foe_2h["dMin"] = json!(85);
    foe_2h["dMax"] = json!(100);
    foe_2h["mdef"] = json!(0);
    foe_2h["turnDone"] = json!(0);

    let (mut st, ruid, smaps) = align_parse_live(vec![tank, foe_2h], 89203);

    // Case A: Against high-output unacted 2H Greatsword, heavy BF tank with fat_rem=20 MUST generate
    // SHIELD_BASH_KIND (32) at high priority (>= 92) and apply 2-turn EFF_DAZED on hit.
    let cands = generate_candidates_rs(&st, ruid, 32);
    let sb = cands
        .iter()
        .copied()
        .find(|c| c.kind == 32 && c.target_uid == 1)
        .expect("Battle Forged tank with fat_rem=20 must generate SHIELD_BASH_KIND against 2H foe");
    assert!(sb.prio_q >= 92, "expected high-output Shield Bash prio >= 92, got {}", sb.prio_q);
    assert_eq!(
        smaps[ruid].resolve_selected_skill_id(&st.actors[ruid], &sb),
        "actives.rf_shield_bash"
    );
    let pre_ap = st.actors[ruid].ap;
    let pre_fat = st.actors[ruid].fat;
    assert_eq!(execute_candidate_rs(&mut st, ruid, &sb, REGIME_DEFAULT), 1);
    assert_eq!(pre_ap - st.actors[ruid].ap, 4, "Shield Bash spends 4 AP");
    assert_eq!(st.actors[ruid].fat - pre_fat, 11, "Shield Bash spends 11 Fatigue");
    assert_ne!(
        st.actors[1].effects & EFF_DAZED,
        0,
        "Shield Bash hit must apply EFF_DAZED to 2H target"
    );
    assert!(st.actors[1].daze_turns >= 2, "Shield Bash must apply 2-turn Daze");

    // Case B: Against low-output 1H fodder (dMin=20, dMax=30, not 2H/elite/champion):
    // - fat_rem=20 (< 11 + 12 = 23): skipped in normal search (conserving scarce BF stamina), kept in wide audit.
    // - fat_rem=25 (>= 11 + 12 = 23): generated in normal search at prio=84!
    let mut fodder = align_live_actor(201, 1, 7, 6);
    fodder["is2H"] = json!(false);
    fodder["dMin"] = json!(20);
    fodder["dMax"] = json!(30);
    fodder["mdef"] = json!(5);
    let mut tank_low = align_live_actor(100, 0, 6, 6);
    tank_low["hasSh"] = json!(true);
    tank_low["shMdef"] = json!(20);
    tank_low["fat"] = json!(35);
    tank_low["fatMax"] = json!(55);
    tank_low["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9],
        ["actives.rf_shield_bash", 4, 11, 1, 1, 0, 8]
    ]);
    let (mut st_fod, r_fod, _) = align_parse_live(vec![tank_low, fodder], 89204);
    let cands_low = generate_candidates_rs(&st_fod, r_fod, 32);
    assert!(
        !cands_low.iter().any(|c| c.kind == 32),
        "Normal search should skip Shield Bash on low-output fodder when fat_rem < sb_fat + 12"
    );
    assert!(
        generate_candidates_unpruned_rs(&st_fod, r_fod).iter().any(|c| c.kind == 32),
        "Wide audit must still enumerate legal Shield Bash on fodder"
    );
    st_fod.actors[r_fod].fat = 30; // fat_rem = 25 >= 11 + 12
    let cands_ok = generate_candidates_rs(&st_fod, r_fod, 32);
    let sb_std = cands_ok
        .iter()
        .copied()
        .find(|c| c.kind == 32 && c.target_uid == 1)
        .expect("Normal search should allow Shield Bash on regular foe when fat_rem >= sb_fat + 12");
    assert_eq!(sb_std.prio_q, 84);

    // Case C: Plan A Squirrel hook parity check.
    let hook_src = std::fs::read_to_string(
        "../../rules/perks/mod_bg_unique_perks/autopilot/hooks_movement_and_stance.nut",
    )
    .expect("read hooks_movement_and_stance.nut");
    assert!(!hook_src.contains("fatLeft >= 45"), "Old 45-fatigue Plan A lockout must be removed");
    assert!(hook_src.contains("fatLeft >= (sbCost + 12)"));
}

#[test]
fn test_round7_p0_free_summon_identity_per_actor_and_regime_parity() {
    use serde_json::json;

    // ABI invariants check across Round 7 + Workstream B edits.
    assert_eq!(crate::search::F_ENT, 68);
    assert_eq!(crate::search::F_CAND, 36);
    assert_eq!(std::mem::size_of::<CandidateAction>(), 8);
    assert_eq!(std::mem::size_of::<SkillSlot>(), 12);
    assert_eq!(ssid_from_name("actives.pale_summon_skeleton"), SSID_PALE_SUMMON);
    assert_eq!(ssid_from_name("actives.pale_summon_zombie"), SSID_PALE_SUMMON_ZOMBIE);

    // Caster 0 has 0 free skeleton summons and 1 free zombie summon (plus both slots).
    // Caster 1 also has 1 free zombie summon so we verify per-actor free pool isolation.
    let mut c0 = align_live_actor(10, 0, 5, 6);
    c0["isChief"] = json!(true);
    c0["canSumS"] = json!(true);
    c0["canSumZ"] = json!(true);
    c0["skFree"] = json!(0);
    c0["zbFree"] = json!(1);
    c0["hasSumM"] = json!(true);
    c0["hasFly"] = json!(true);
    c0["ap"] = json!(9);
    c0["fat"] = json!(10);
    c0["fatMax"] = json!(120);
    c0["skSlots"] = json!([
        ["actives.pale_summon_skeleton", 4, 20, 1, 3, 0, 8, 100, 0, 0, 0],
        ["actives.pale_summon_zombie", 4, 20, 1, 3, 0, 8, 100, 0, 0, 0]
    ]);

    let mut c1 = align_live_actor(11, 0, 4, 6);
    c1["isChief"] = json!(true);
    c1["canSumZ"] = json!(true);
    c1["skFree"] = json!(0);
    c1["zbFree"] = json!(1);

    let e0 = align_live_actor(20, 1, 10, 6);
    let (base_st, ruid, smaps) = align_parse_live(vec![c0, c1, e0], 89701);

    assert_eq!(base_st.actor_skel_free(ruid), 0);
    assert_eq!(base_st.actor_zombie_free(ruid), 1);
    assert_eq!(base_st.actor_zombie_free(1), 1);

    // 1. Candidate generation must ONLY emit zombie summon (target_uid=1 -> actives.pale_summon_zombie), NEVER skeleton!
    let cands = generate_candidates_rs(&base_st, ruid, 32);
    let sum_cands: Vec<CandidateAction> = cands.iter().copied().filter(|c| c.kind == 24).collect();
    assert!(!sum_cands.is_empty(), "Free zombie summon candidate must be generated");
    for sc in &sum_cands {
        assert_eq!(sc.target_uid, SUMMON_SUB_ZOMBIE, "Zombie summon must use negative sentinel (never an actor index)");
        assert_eq!(sc.slot_idx, 1, "Zombie summon must bind concrete slot 1");
        assert_eq!(
            smaps[ruid].resolve_selected_skill_id(&base_st.actors[ruid], sc),
            "actives.pale_summon_zombie"
        );
    }

    // 2. Explicit execution vs base regime (`step_actor_regime`) parity!
    let mut st_exp = base_st.fast_clone(89702);
    let n_before = st_exp.n_actors;
    assert_eq!(execute_candidate_rs(&mut st_exp, ruid, &sum_cands[0], REGIME_DEFAULT), 1);
    assert_eq!(st_exp.n_actors, n_before + 1);
    assert_eq!(st_exp.actors[ruid].ap, 5, "Explicit zombie summon must spend 4 AP (9 -> 5)");
    assert_eq!(st_exp.actors[ruid].fat, 30, "Explicit zombie summon must spend 20 Fat (10 -> 30)");
    assert_eq!(st_exp.actor_zombie_free(ruid), 0, "Caster 0 free zombie count decremented");
    assert_eq!(st_exp.actor_zombie_free(1), 1, "Caster 1 free zombie count must stay isolated");
    let z_exp = &st_exp.actors[n_before];
    assert_eq!(z_exp.hp_max, 180, "Tier-7 zombie summon (Reforged ZombieKnight) must spawn with 180 HP");
    assert_eq!(z_exp.ap_max, 7, "Tier-7 zombie summon (Reforged ZombieKnight) must spawn with 7 AP");
    assert_eq!(z_exp.master_uid, ruid as i16);
    assert_ne!(z_exp.perks2 & PERK2_FLY_SWARM_MINION, 0);

    let mut st_reg = base_st.fast_clone(89702);
    let acted = step_actor_regime(&mut st_reg, ruid, REGIME_DEFAULT);
    assert!(acted > 0, "Base regime must execute the free zombie summon");
    assert_eq!(st_reg.n_actors, n_before + 1);
    assert_eq!(st_reg.actors[ruid].ap, st_exp.actors[ruid].ap, "Regime vs explicit AP parity");
    assert_eq!(st_reg.actors[ruid].fat, st_exp.actors[ruid].fat, "Regime vs explicit Fatigue parity");
    assert_eq!(st_reg.actor_zombie_free(ruid), 0, "Regime must decrement per-actor free zombie count");
    assert_eq!(st_reg.actor_zombie_free(1), 1, "Regime must not decrement other caster's free pool");
    let z_reg = &st_reg.actors[n_before];
    assert_eq!(z_reg.hp_max, z_exp.hp_max, "Regime vs explicit zombie HP parity");
    assert_eq!(z_reg.ap_max, z_exp.ap_max, "Regime vs explicit zombie AP parity");
    assert_eq!(z_reg.body_arm_max, z_exp.body_arm_max, "Regime vs explicit zombie body armor parity");
    assert_eq!(z_reg.head_arm_max, z_exp.head_arm_max, "Regime vs explicit zombie head armor parity");

    // 3. Static Squirrel contract check: no silent fallback to paid summon in frontline autopilot!
    let front_src = read_frontline_family(std::path::Path::new("../../rules/perks"));
    assert!(
        front_src.contains("summon_no_free_uses"),
        "Frontend mentor_summon must guard free uses and never fall back to paid summon"
    );
}

#[test]
fn test_round7_p1_raise_undead_hp_ap_flesh_of_iron_and_tile_legality() {
    use serde_json::json;

    // 1. Reproduces Phase 2 #487 / PAL #63 (human corpse -> 130 HPMax / 58 HP / 6 AP + Flesh of Iron +41/+41 at Will=84)
    //    AND PAL #121 PaleShot (100/100 HP / 6 AP + Flesh of Iron +38/+38 at Will=72)
    //    AND spawn-mode 180 HP / 7 AP wrapper (NOT clamped to 6 AP)
    //    AND unraisable / skTileOk rejection (#97).
    let mut necro = align_live_actor(10, 0, 6, 6);
    necro["isChief"] = json!(true);
    necro["canBgpRaise"] = json!(true);
    necro["rAp"] = json!(3);
    necro["rFat"] = json!(14);
    necro["rRng"] = json!(99);
    necro["will"] = json!(84);
    necro["hasFoI"] = json!(true);
    necro["ap"] = json!(9);
    necro["fat"] = json!(0);
    necro["fatMax"] = json!(120);
    necro["skSlots"] = json!([
        ["actives.bgp_necro_raise", 3, 14, 1, 99, 0, 8, 100, 0, 0, 0]
    ]);
    // Legal raise tiles: (7,6) human corpse, (8,6) PaleShot corpse, (9,6) spawn-180-7AP corpse;
    // (6,8) is marked unraisable AND (6,9) is omitted from skTileOk!
    necro["skTileOk"] = json!({
        "actives.bgp_necro_raise": [[7, 6], [8, 6], [9, 6]]
    });

    let foe = align_live_actor(20, 1, 12, 6);
    let payload = json!({
        "v": 2,
        "protocol": GEN88_PROTOCOL_VERSION,
        "round": 3,
        "w": 16,
        "h": 16,
        "night": false,
        "oath": 0,
        "rootId": 10,
        "tq": [10, 20],
        "actors": [necro, foe],
        "tiles": [],
        "corpses": [
            // [x, y, maxHp, arm, isGuard, isPaleShot, isSoulbind, hCur, bCur, hMax, bMax, isSelfRes, is2H, oppUsed, isSide1, qShots, canRaise, raiseMode, raiseHpMax, raiseApMax]
            [7, 6, 130, 80, 0, 0, 0, 40, 50, 100, 120, 0, 0, 0, 1, 0, 1, 1, 130, 6],
            [8, 6, 100, 60, 0, 1, 0, 30, 80,  40, 90,  0, 0, 0, 1, 0, 1, 1, 100, 6],
            [9, 6, 180, 100, 0, 0, 0, 20, 60, 30, 80,  0, 0, 0, 1, 0, 1, 2, 180, 7],
            [6, 8, 120, 80, 0, 0, 0, 40, 100, 50, 120, 0, 0, 0, 1, 0, 0, 0, 0, 0],
            [6, 9, 120, 80, 0, 0, 0, 40, 100, 50, 120, 0, 0, 0, 1, 0, 1, 1, 130, 6]
        ]
    });
    let (base_st, ruid, _) = parse_live_public_json_with_skill_maps(&payload.to_string(), 89710)
        .expect("parse raise test state");

    let t_human = (7 * 16 + 6) as i16;
    let t_paleshot = (8 * 16 + 6) as i16;
    let t_spawn7 = (9 * 16 + 6) as i16;
    let t_unraisable = (6 * 16 + 8) as i16;
    let t_not_in_tileok = (6 * 16 + 9) as i16;

    // Candidate generation must reject both unraisable (6,8) and non-skTileOk (6,9)!
    let cands = generate_candidates_unpruned_rs(&base_st, ruid);
    let raise_tiles: Vec<i16> = cands.iter().filter(|c| c.kind == 25).map(|c| c.dest_tile).collect();
    assert!(!raise_tiles.contains(&t_unraisable), "CORPSE_RFLAG_UNRAISABLE tile must never be emitted");
    assert!(!raise_tiles.contains(&t_not_in_tileok), "Tile absent from skTileOk must be rejected at root");
    assert!(raise_tiles.contains(&t_human) || raise_tiles.contains(&t_spawn7), "Legal corpses must enter candidates");

    // Case A: Vanilla human corpse -> 130 HPMax, floor(130*0.45)=58 HP, 6 AP, Flesh of Iron +(20 + 84/4)=+41/+41 armor!
    let mut st_a = base_st.fast_clone(89711);
    let na = st_a.n_actors;
    assert!(execute_raise_undead_skill(&mut st_a, ruid, t_human, true));
    let m_a = &st_a.actors[na];
    assert_eq!(m_a.hp_max, 130);
    assert_eq!(m_a.hp, 58);
    assert_eq!(m_a.ap_max, 6);
    assert_eq!(m_a.head_arm, 40 + 41, "Flesh of Iron must add +41 flat head armor at Will 84");
    assert_eq!(m_a.body_arm, 50 + 41, "Flesh of Iron must add +41 flat body armor at Will 84");

    // Case B: PaleShot corpse at Will=72 -> 100/100 HP, 6 AP, Flesh of Iron +(20 + 72/4)=+38/+38 armor!
    let mut st_b = base_st.fast_clone(89712);
    st_b.actors[ruid].will = 72;
    let nb = st_b.n_actors;
    assert!(execute_raise_undead_skill(&mut st_b, ruid, t_paleshot, true));
    let m_b = &st_b.actors[nb];
    assert_eq!(m_b.hp_max, 100);
    assert_eq!(m_b.hp, 100);
    assert_eq!(m_b.ap_max, 6);
    assert_eq!(m_b.head_arm, 38, "PaleShot starts unarmored and gets +38 Flesh of Iron head armor at Will 72");
    assert_eq!(m_b.body_arm, 38, "PaleShot starts unarmored and gets +38 Flesh of Iron body armor at Will 72");

    // Case C: Spawn-mode 180 HP / 7 AP wrapper keeps exact 7 AP (not hardcoded to 6)!
    let mut st_c = base_st.fast_clone(89713);
    let nc = st_c.n_actors;
    assert!(execute_raise_undead_skill(&mut st_c, ruid, t_spawn7, true));
    assert_eq!(st_c.actors[nc].hp_max, 180);
    assert_eq!(st_c.actors[nc].ap_max, 7, "Spawn-mode 7-AP raised unit must keep 7 AP");

    // Case D: Direct execution also blocks unraisable and root-disallowed tiles!
    let mut st_d = base_st.fast_clone(89714);
    assert!(!execute_raise_undead_skill(&mut st_d, ruid, t_unraisable, true));
    assert!(!execute_raise_undead_skill(&mut st_d, ruid, t_not_in_tileok, true));
}

#[test]
fn test_round7_p1_aoe_swing_no_empty_aim_and_curse_sktgtok_sktileok() {
    use serde_json::json;

    // 1. Reproduces #26: actives.swing / actives.shatter must NEVER emit an empty tile as aim!
    let mut gs = align_live_actor(10, 0, 6, 6);
    gs["is2H"] = json!(true);
    gs["ap"] = json!(9);
    gs["fat"] = json!(0);
    gs["fatMax"] = json!(100);
    gs["skSlots"] = json!([
        ["actives.overhead_strike", 6, 15, 1, 1, 0, 9, 100, 100, 25, 131],
        ["actives.swing", 6, 25, 1, 1, -5, 8, 100, 100, 25, 131]
    ]);
    // Place 2 enemies on consecutive neighbors of (6,6) so empty neighbor + 2 enemies would sweep 2 foes if empty aim were allowed.
    let dummy = align_live_actor(20, 1, 7, 6);
    let (probe, _, _) = align_parse_live(vec![gs.clone(), dummy], 89720);
    let t_gs = (6 * 16 + 6) as usize;
    let nb0 = probe.map.neighbors[t_gs][0] as usize;
    let nb1 = probe.map.neighbors[t_gs][1] as usize;
    let e1 = align_live_actor(20, 1, probe.map.pos_x[nb0] as i64, probe.map.pos_y[nb0] as i64);
    let e2 = align_live_actor(21, 1, probe.map.pos_x[nb1] as i64, probe.map.pos_y[nb1] as i64);
    let (st_sw, r_sw, _) = align_parse_live(vec![gs, e1, e2], 89721);

    let cands_sw = generate_candidates_unpruned_rs(&st_sw, r_sw);
    let aoe_sw: Vec<CandidateAction> = cands_sw.iter().copied().filter(|c| c.kind == AOE_SWING_KIND).collect();
    assert!(!aoe_sw.is_empty(), "Legal occupied-tile actives.swing must still be emitted");
    for c in &aoe_sw {
        assert!(
            st_sw.occ_actor[c.dest_tile as usize] >= 0,
            "actives.swing aim tile {} must be occupied (no empty-tile aims like #26)",
            c.dest_tile
        );
    }

    // 2. Curse of Ages: enforce skTgtOk on occupied centers AND skTileOk on empty centers (root-only).
    let mut mentor = align_live_actor(10, 0, 6, 10);
    mentor["isChief"] = json!(true);
    mentor["canCurse"] = json!(true);
    mentor["ap"] = json!(9);
    mentor["fat"] = json!(0);
    mentor["fatMax"] = json!(120);
    mentor["skSlots"] = json!([
        ["actives.bgp_necro_curse_of_ages", 6, 24, 1, 7, 0, 8, 100, 0, 0, 0]
    ]);
    let center_t = (10 * 16 + 10) as usize;
    let nbs: Vec<(i16, i16)> = (0..5)
        .map(|d| {
            let nt = probe.map.neighbors[center_t][d] as usize;
            (probe.map.pos_x[nt], probe.map.pos_y[nt])
        })
        .collect();
    // Allow ONLY enemy 20 (first neighbor) in skTgtOk, and disallow empty center (10,10) in skTileOk!
    mentor["skTgtOk"] = json!({
        "actives.bgp_necro_curse_of_ages": [20]
    });
    mentor["skTileOk"] = json!({
        "actives.bgp_necro_curse_of_ages": [[nbs[0].0, nbs[0].1]]
    });
    let mut actors = vec![mentor];
    for (idx, &(nx, ny)) in nbs.iter().enumerate() {
        actors.push(align_live_actor(20 + idx as i64, 1, nx as i64, ny as i64));
    }
    let (mut st_cu, r_cu, _) = align_parse_live(actors, 89722);
    let cands_cu = generate_candidates_unpruned_rs(&st_cu, r_cu);
    let cu_tiles: Vec<i16> = cands_cu.iter().filter(|c| c.kind == 27).map(|c| c.dest_tile).collect();
    let allowed_tile = (nbs[0].0 as usize * 16 + nbs[0].1 as usize) as i16;
    assert_eq!(
        cu_tiles,
        vec![allowed_tile],
        "Root Curse of Ages must strictly intersect skTgtOk and skTileOk"
    );

    // Once root state mutates (simulated after a step), root-only skTileOk filter relaxes cleanly for deep rollouts.
    st_cu.actors[r_cu].ap -= 1;
    assert!(
        st_cu.is_root_skill_tile_ok(r_cu, SSID_CURSE_AGES, center_t as i16),
        "skTileOk must only restrict the unmutated live root state"
    );
}

#[test]
fn test_round7_p2_p3_soul_dedup_flee_cost_zero_fatrec_and_contracts() {
    use serde_json::json;

    // 1. P2-2: Pale Mentor with live pale_soul_strike + pale_soul_bind (NO pale_soul_chain in skSlots):
    //    must emit ZERO duplicate soul candidates per (kind, target_uid), bind concrete slot_idx >= 0,
    //    and emit ZERO ghost pale_soul_chain candidates!
    let mut pm = align_live_actor(10, 0, 6, 6);
    pm["isChief"] = json!(true);
    pm["isPale"] = json!(true);
    pm["ap"] = json!(9);
    pm["fat"] = json!(0);
    pm["fatMax"] = json!(120);
    pm["canSStrike"] = json!(true);
    pm["canSBind"] = json!(true);
    pm["canSChain"] = json!(true);
    pm["skSlots"] = json!([
        ["actives.pale_soul_strike", 4, 15, 1, 5, 0, 8, 100, 0, 0, 0],
        ["actives.pale_soul_bind", 4, 18, 1, 5, 0, 8, 100, 0, 0, 0]
    ]);
    let e1 = align_live_actor(20, 1, 8, 6);
    let e2 = align_live_actor(21, 1, 9, 6);
    let (mut st_pm, r_pm, _) = align_parse_live(vec![pm, e1, e2], 89730);
    // Add a soulbind-eligible corpse at (7, 7) so pale_soul_bind also has a legal tile target!
    let c_tile = (7 * 16 + 7) as usize;
    st_pm.corpse_tile[c_tile] = CORPSE_PRESENT | CORPSE_SIDE1 | CORPSE_SOULBIND;
    st_pm.corpse_max_hp[c_tile] = 100;
    let cands_pm = generate_candidates_unpruned_rs(&st_pm, r_pm);
    let mut seen_soul: std::collections::HashSet<(u8, i16, i16)> = std::collections::HashSet::new();
    for c in &cands_pm {
        if c.kind == PALE_SOUL_STRIKE_KIND || c.kind == PALE_SOUL_CHAIN_KIND || c.kind == PALE_SOUL_BIND_KIND {
            assert_ne!(
                c.kind, PALE_SOUL_CHAIN_KIND,
                "Missing live pale_soul_chain slot must not emit ghost candidate"
            );
            assert!(c.slot_idx >= 0, "Pale soul candidate kind={} must bind concrete slot_idx", c.kind);
            assert!(
                seen_soul.insert((c.kind, c.dest_tile, c.target_uid)),
                "Duplicate pale soul candidate found for kind={} dest={} target={}",
                c.kind,
                c.dest_tile,
                c.target_uid
            );
        }
    }
    assert!(
        seen_soul.iter().any(|&(k, _, t)| k == PALE_SOUL_STRIKE_KIND && t == 1),
        "pale_soul_strike must be present"
    );
    assert!(
        seen_soul.iter().any(|&(k, d, _)| k == PALE_SOUL_BIND_KIND && d == c_tile as i16),
        "pale_soul_bind must be present"
    );

    // 2. P3-1: Explicit fatRec=0 & baseFatRec=0 (e.g. Mortar 30041) must stay 0 (NOT clamped to 1).
    let mut mortar = align_live_actor(30041, 1, 10, 6);
    mortar["fat"] = json!(20);
    mortar["fatMax"] = json!(100);
    mortar["fatRec"] = json!(0);
    mortar["baseFatRec"] = json!(0);
    let hero = align_live_actor(10, 0, 6, 6);
    let (mut st_m, _, _) = align_parse_live(vec![hero, mortar], 89731);
    assert_eq!(st_m.actors[1].fat_rec, 0, "Explicit fatRec=0 / baseFatRec=0 must not be clamped to 1");
    st_m.actors[1].turn_started = 0;
    on_actor_turn_start(&mut st_m, 1);
    assert_eq!(st_m.actors[1].fat, 20, "0 fatRec unit must recover 0 fatigue at turn start");

    // 3. P2-4: Fleeing step in `on_actor_turn_start` uses real terrain `step_ap_fat` (2/4 flat, 3/6 rough, 4/14 swamp).
    for (terr_bad, exp_ap, exp_fat) in [(0u8, 2i16, 4i16), (1u8, 3i16, 6i16), (2u8, 4i16, 14i16)] {
        let mut runner = align_live_actor(10, 0, 7, 6);
        runner["mor"] = json!(MORALE_FLEEING);
        runner["ap"] = json!(9);
        runner["fat"] = json!(0);
        runner["fatRec"] = json!(0);
        runner["baseFatRec"] = json!(0);
        let chaser = align_live_actor(20, 1, 9, 6);
        let (mut st_fl, r_fl, _) = align_parse_live(vec![runner, chaser], 89732);
        std::sync::Arc::make_mut(&mut st_fl.map).bad_terrain.fill(terr_bad);
        let start_t = st_fl.actors[r_fl].tile;
        st_fl.actors[r_fl].turn_started = 0;
        let cont = on_actor_turn_start(&mut st_fl, r_fl);
        assert!(!cont, "Fleeing actor finishes turn in on_actor_turn_start");
        assert_ne!(st_fl.actors[r_fl].tile, start_t, "Fleeing actor should step away on bad_terrain={terr_bad}");
        assert_eq!(9 - st_fl.actors[r_fl].ap, exp_ap, "Flee AP on bad_terrain={terr_bad}");
        assert_eq!(st_fl.actors[r_fl].fat, exp_fat, "Flee Fat on bad_terrain={terr_bad}");
    }

    // 4. P2-3: Quick-Hands 2H brother gets `bag:throw_net` (kind=6), while 1H `bag:disarm` (kind=7) filters unarmed targets.
    let mut qh_bro = align_live_actor(10, 0, 6, 6);
    qh_bro["is2H"] = json!(true);
    qh_bro["hasQH"] = json!(true);
    qh_bro["bagNet"] = json!(true);
    qh_bro["ap"] = json!(9);
    let mut unarmed_foe = align_live_actor(20, 1, 7, 6);
    unarmed_foe["msk"] = json!(80);
    unarmed_foe["dMin"] = json!(40);
    unarmed_foe["dMax"] = json!(60);
    let (st_qh, r_qh, _) = align_parse_live(vec![qh_bro, unarmed_foe.clone()], 89733);
    let cands_qh = generate_candidates_rs(&st_qh, r_qh, 32);
    assert!(
        cands_qh.iter().any(|c| c.kind == 6 && c.target_uid == 1),
        "Quick-Hands 2H brother must be allowed to generate bag:throw_net (kind=6)"
    );
    let mut whip_bro = align_live_actor(10, 0, 6, 6);
    whip_bro["is2H"] = json!(false);
    whip_bro["hasQH"] = json!(true);
    whip_bro["bagWhip"] = json!(true);
    whip_bro["ap"] = json!(9);
    let (mut st_wh, r_wh, _) = align_parse_live(vec![whip_bro, unarmed_foe], 89734);
    st_wh.actors[1].pri_is_wep = 0;
    assert!(
        !generate_candidates_rs(&st_wh, r_wh, 32).iter().any(|c| c.kind == 7 && c.target_uid == 1),
        "bag:disarm (kind=7) must not target unarmed (pri_is_wep == 0) enemies"
    );
    st_wh.actors[1].pri_is_wep = 1;
    assert!(
        generate_candidates_rs(&st_wh, r_wh, 32).iter().any(|c| c.kind == 7 && c.target_uid == 1),
        "bag:disarm (kind=7) must still target armed (pri_is_wep == 1) enemies"
    );

    // 5. P1-7 & P2-1 Squirrel contract verification.
    let micro_src = read_micro_rollout_family(std::path::Path::new("../../rules/perks"));
    assert!(micro_src.contains("InFlightStateSig"), "micro_rollout.nut must track InFlightStateSig");
    assert!(micro_src.contains("state_sig_mismatch"), "bgpPlanBDeliver must verify full planBStateSig");
    assert!(micro_src.contains("skTileOk"), "micro_rollout.nut must emit root skTileOk");

    let front_src = read_frontline_family(std::path::Path::new("../../rules/perks"));
    assert!(front_src.contains("previewSkillCostsAfterMove"), "step_and_attack must pre-validate path + skill costs");
    assert!(
        front_src.contains("_entity.getActionPoints() < preApS || _entity.getFatigue() > preFatS"),
        "step_and_attack must not treat miss as failure"
    );
}

#[test]
fn test_mirror_b1_supertank_pin_and_low_enemy_hitchance_no_shieldwall() {
    use serde_json::json;

    // 1. High-MDef Royal Knight (mdef=50, shield, Underdog) adjacent to low-MSk footman (msk=55 -> hc=5% <= 12%)
    //    must trigger `is_low_value_shieldwall_rs == true` (skip Shieldwall!).
    //    Against high-MSk Champion (msk=95 -> hc=45% > 15%), Shieldwall stays valuable (`false`)!
    let mut knight = align_live_actor(10, 0, 6, 6);
    knight["hasSh"] = json!(true);
    knight["shM"] = json!(20);
    knight["mdef"] = json!(50);
    knight["bArm"] = json!(320);
    knight["bArmMax"] = json!(320);
    knight["hArm"] = json!(300);
    knight["hArmMax"] = json!(300);
    knight["hasUnd"] = json!(true);
    knight["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 100, 25, 131],
        ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);

    let mut weak_foe = align_live_actor(20, 1, 7, 6);
    weak_foe["msk"] = json!(55);
    let (st_low, r_low, _) = align_parse_live(vec![knight.clone(), weak_foe], 89740);
    assert!(
        is_low_value_shieldwall_rs(&st_low, r_low, &[1], 1),
        "Knight facing <=12% hit-chance foe must treat Shieldwall as low value"
    );

    let mut champ_foe = align_live_actor(21, 1, 7, 6);
    champ_foe["msk"] = json!(95);
    let (st_hi, r_hi, _) = align_parse_live(vec![knight.clone(), champ_foe], 89741);
    assert!(
        !is_low_value_shieldwall_rs(&st_hi, r_hi, &[1], 1),
        "Knight facing 45% hit-chance Champion must still allow Shieldwall"
    );

    // 2. R1 pre-contact isolated 3-ZoC flank dive:
    //    - Heavy high-MDef Super-Tank Knight IS allowed to pin the 3-foe flank (`MOVE_ENGAGE_KIND` present).
    //    - Light/injured Footman (mdef=15, hp=55%, arm=200) is BLOCKED from the same isolated R1 3-ZoC dive!
    let make_flank_test = |mut sh_bro: serde_json::Value, seed: u64| -> Vec<CandidateAction> {
        sh_bro["x"] = json!(8);
        sh_bro["y"] = json!(6);
        let mut a1 = align_live_actor(11, 0, 2, 6);
        a1["hasSh"] = json!(true);
        let mut a2 = align_live_actor(12, 0, 2, 7);
        a2["hasSh"] = json!(true);
        let mut a3 = align_live_actor(13, 0, 2, 8);
        a3["hasSh"] = json!(true);
        let (probe, _, _) = align_parse_live(vec![sh_bro.clone(), a1.clone()], seed);
        let pin_t = (10 * 16 + 6) as usize;
        let f_coords: Vec<(i64, i64)> = [0usize, 1, 2]
            .iter()
            .map(|&d| {
                let nb = probe.map.neighbors[pin_t][d] as usize;
                (probe.map.pos_x[nb] as i64, probe.map.pos_y[nb] as i64)
            })
            .collect();
        let mut e1 = align_live_actor(20, 1, f_coords[0].0, f_coords[0].1);
        let mut e2 = align_live_actor(21, 1, f_coords[1].0, f_coords[1].1);
        let mut e3 = align_live_actor(22, 1, f_coords[2].0, f_coords[2].1);
        e1["hp"] = json!(50);
        e1["hpMax"] = json!(100);
        e2["hp"] = json!(100);
        e3["hp"] = json!(100);
        let (mut st, ruid, _) = align_parse_live(vec![sh_bro, a1, a2, a3, e1, e2, e3], seed + 1);
        st.round = 1;
        generate_candidates_rs(&st, ruid, 32)
    };

    let pin_tile = (10 * 16 + 6) as i16;
    let c_knight = make_flank_test(knight, 89742);
    assert!(
        c_knight.iter().any(|c| (c.kind == MOVE_ENGAGE_KIND || c.kind == STEP_AND_ATTACK_KIND) && c.dest_tile == pin_tile),
        "Heavy super-tank Knight must remain allowed to pin the 3-foe flank"
    );

    let mut soft_sh = align_live_actor(10, 0, 8, 6);
    soft_sh["hasSh"] = json!(true);
    soft_sh["shM"] = json!(15);
    soft_sh["mdef"] = json!(15);
    soft_sh["hp"] = json!(55);
    soft_sh["hpMax"] = json!(100);
    soft_sh["bArm"] = json!(110);
    soft_sh["bArmMax"] = json!(150);
    soft_sh["hArm"] = json!(90);
    soft_sh["hArmMax"] = json!(140);
    soft_sh["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 100, 25, 131],
        ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    let c_soft = make_flank_test(soft_sh, 89744);
    assert!(
        !c_soft.iter().any(|c| (c.kind == MOVE_ENGAGE_KIND || c.kind == STEP_AND_ATTACK_KIND) && c.dest_tile == pin_tile),
        "Injured non-super-tank shieldbearer must be blocked from isolated R1 3-ZoC dive"
    );
}

#[test]
fn test_mirror_b2_ranged_ttr_stray_physics_and_conditional_ff_penalty() {
    use serde_json::json;

    // Arbalester with Through the Ranks at (3,6), non-adjacent fragile Nimble ally at (5,6) (dist 2 -> real BB cover!),
    // blocked enemy at (6,6) (dist 3), and clean-LOS identical enemy at (3,9) (dist 3).
    let mut arb = align_live_actor(10, 0, 3, 6);
    arb["isRng"] = json!(true);
    arb["isXbow"] = json!(true);
    arb["isLoad"] = json!(true);
    arb["ammo"] = json!(10);
    arb["rsk"] = json!(80);
    arb["pMinR"] = json!(1);
    arb["pMaxR"] = json!(6);
    arb["hasTTR"] = json!(true);
    arb["skSlots"] = json!([
        ["actives.shoot_bolt", 3, 5, 1, 6, 0, 9, 100, 100, 50, 204]
    ]);
    let mut ally = align_live_actor(11, 0, 5, 6);
    ally["hasNim"] = json!(true);
    ally["bArm"] = json!(95);
    ally["bArmMax"] = json!(95);
    ally["hArm"] = json!(80);
    ally["hArmMax"] = json!(80);
    let blocked_e = align_live_actor(20, 1, 6, 6);
    let clean_e = align_live_actor(21, 1, 3, 9);

    let (st_both, r_both, _) = align_parse_live(vec![arb.clone(), ally.clone(), blocked_e.clone(), clean_e], 89750);
    // 1. Exact Reforged physics: Through the Ranks retains cover blocker & halves stray RSk against ally!
    assert_eq!(find_ranged_cover_blocker(&st_both, r_both, 2), Some(1));
    let prof = AttackProfile::primary_of(&st_both.actors[r_both]);
    let hc_ally_ttr = calc_hitchance(&st_both, r_both, 1, &prof);
    let mut st_no_ttr = st_both.clone();
    st_no_ttr.actors[r_both].perks2 &= !PERK2_THROUGH_THE_RANKS;
    let hc_ally_plain = calc_hitchance(&st_no_ttr, r_both, 1, &prof);
    assert!(
        hc_ally_ttr + 25 <= hc_ally_plain,
        "Through the Ranks must halve RSk on allied stray roll ({hc_ally_ttr} vs {hc_ally_plain})"
    );

    // 2. When a clean target exists, clean target outranks ally-blocked target.
    let c_both = generate_candidates_rs(&st_both, r_both, 32);
    let p_clean = c_both.iter().find(|c| c.kind == ATTACK_PRIMARY_KIND && c.target_uid == 3).map(|c| c.prio_q).expect("clean shot");
    let p_blk = c_both.iter().find(|c| c.kind == ATTACK_PRIMARY_KIND && c.target_uid == 2).map(|c| c.prio_q).expect("blocked shot");
    assert!(p_clean > p_blk, "Clean shot ({p_clean}) must outrank ally-blocked shot ({p_blk})");

    // 3. When ONLY the ally-blocked target exists, the shot candidate is still preserved (zero output loss!).
    let (st_only, r_only, _) = align_parse_live(vec![arb, ally, blocked_e], 89751);
    let c_only = generate_candidates_rs(&st_only, r_only, 32);
    assert!(
        c_only.iter().any(|c| c.kind == ATTACK_PRIMARY_KIND && c.target_uid == 2),
        "Blocked shot must never be deleted when no clean shot exists"
    );
}

#[test]
fn test_mirror_b3_b4_blocked_rear_wraparound_and_mopup_no_recover() {
    use serde_json::json;

    // 1. B3: Blocked rear shieldbearer at (3,6) behind two rows of allies at x=4..5,
    //    facing enemies at (6,6), (6,5), (6,7) where the entire front row (5,4..7) is engaged in hostile ZoC
    //    so even with ally pass-through through unengaged row 4, rear (6 AP) cannot reach direct melee
    //    and MUST get a wrap-around `MOVE_FLANK_KIND (16)` candidate; whereas if (5,7) is unengaged
    //    (no enemy at (6,7)), ally pass-through unlocks direct melee engagement at (6,7) adjacent to e1 (6,6).
    let mut rear = align_live_actor(10, 0, 3, 6);
    rear["hasSh"] = json!(true);
    rear["ap"] = json!(6);
    let mut fl1 = align_live_actor(11, 0, 4, 6);
    fl1["hasSh"] = json!(true);
    let mut fl2 = align_live_actor(12, 0, 4, 5);
    fl2["hasSh"] = json!(true);
    let mut fl3 = align_live_actor(13, 0, 4, 7);
    fl3["hasSh"] = json!(true);
    let mut fl4 = align_live_actor(14, 0, 5, 6);
    fl4["hasSh"] = json!(true);
    let mut fl5 = align_live_actor(15, 0, 5, 5);
    fl5["hasSh"] = json!(true);
    let mut fl6 = align_live_actor(16, 0, 5, 7);
    fl6["hasSh"] = json!(true);
    let mut fl7 = align_live_actor(17, 0, 5, 4);
    fl7["hasSh"] = json!(true);
    let e1 = align_live_actor(20, 1, 6, 6);
    let e2 = align_live_actor(21, 1, 6, 5);
    let e3 = align_live_actor(22, 1, 6, 7);
    let (mut st_wrap, r_wrap, _) = align_parse_live(
        vec![rear.clone(), fl1.clone(), fl2.clone(), fl3.clone(), fl4.clone(), fl5.clone(), fl6.clone(), fl7, e1.clone(), e2.clone(), e3],
        89760,
    );
    st_wrap.round = 3;
    let c_wrap = generate_candidates_rs(&st_wrap, r_wrap, 32);
    let cur_d = st_wrap.map.tile_dist(st_wrap.actors[r_wrap].tile, st_wrap.actors[8].tile)
        .min(st_wrap.map.tile_dist(st_wrap.actors[r_wrap].tile, st_wrap.actors[9].tile))
        .min(st_wrap.map.tile_dist(st_wrap.actors[r_wrap].tile, st_wrap.actors[10].tile));
    let has_wrap = c_wrap.iter().any(|c| {
        c.kind == 16 && {
            let nd = st_wrap.map.tile_dist(c.dest_tile, st_wrap.actors[8].tile)
                .min(st_wrap.map.tile_dist(c.dest_tile, st_wrap.actors[9].tile))
                .min(st_wrap.map.tile_dist(c.dest_tile, st_wrap.actors[10].tile));
            nd < cur_d
        }
    });
    assert!(has_wrap, "Blocked rear shieldbearer must receive wrap-around MOVE_FLANK_KIND (16) candidate (cur_d={cur_d})");

    // When (4,7) is open and (5,7) is unengaged (no e3 at (6,7)), single-ally pass-through
    // `(3,6)->(4,7)->(5,7)[ally]->(6,7)` directly reaches (6,7) adjacent to e1 (6,6)
    // (live BB tactical_navigator forbids consecutive ally->ally steps like `(4,7)[ally]->(5,7)[ally]`).
    let (mut st_pass, r_pass, _) = align_parse_live(vec![rear, fl1, fl2, fl4, fl5, fl6, e1, e2], 89760);
    st_pass.round = 3;
    let c_pass = generate_candidates_rs(&st_pass, r_pass, 32);
    assert!(
        c_pass.iter().any(|c| c.kind == MOVE_ENGAGE_KIND
            && st_pass.map.tile_dist(c.dest_tile, st_pass.actors[6].tile) == 1),
        "With open (4,7) and unengaged ally at (5,7), single-ally pass-through must directly reach melee engagement adjacent to e1 (6,6)"
    );

    // 2. B4: Overwhelming endgame mop-up (Round 8, 6 allies vs 1 distant active enemy at d=6, fat=25/55 -> fat_rem=30):
    //    - `generate_candidates_rs(..., 32)` suppresses `RECOVER (19)` and emits full-AP chase `MOVE_ENGAGE_KIND (46)`!
    //    - `generate_candidates_unpruned_rs` still enumerates `RECOVER (19)` for 4-table audit!
    //    - `step_actor_regime` also skips `RECOVER` and advances instead of standing still!
    let mut sgt = align_live_actor(10, 0, 4, 6);
    sgt["ap"] = json!(9);
    sgt["fat"] = json!(36);
    sgt["fatMax"] = json!(55);
    sgt["canRec"] = json!(true);
    sgt["skSlots"] = json!([
        ["actives.hammer", 4, 13, 1, 1, 0, 9, 100, 100, 50, 131],
        ["actives.recover", 9, 0, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    let mut actors = vec![sgt];
    for idx in 0..5 {
        actors.push(align_live_actor(11 + idx, 0, 4, 7 + idx));
    }
    actors.push(align_live_actor(20, 1, 10, 6));
    let (mut st_mop, r_mop, _) = align_parse_live(actors, 89761);
    st_mop.round = 8;
    let c_mop = generate_candidates_rs(&st_mop, r_mop, 32);
    assert!(
        !c_mop.iter().any(|c| c.kind == 2),
        "Overwhelming mop-up far from enemy with fat_rem>=18 must suppress RECOVER (kind=2) in normal search"
    );
    assert!(
        c_mop.iter().any(|c| c.kind == MOVE_ENGAGE_KIND),
        "Overwhelming mop-up must emit full-AP MOVE_ENGAGE_KIND chase candidate"
    );
    assert!(
        generate_candidates_unpruned_rs(&st_mop, r_mop).iter().any(|c| c.kind == 2),
        "Unpruned audit must still retain legal RECOVER (kind=2)"
    );
    let start_tile = st_mop.actors[r_mop].tile;
    assert!(step_actor_regime(&mut st_mop, r_mop, REGIME_DEFAULT) > 0);
    assert_ne!(
        st_mop.actors[r_mop].tile, start_tile,
        "Base regime must chase instead of burning 9 AP on Recover in overwhelming endgame mop-up"
    );
}

#[test]
fn test_mirror_b5_wide_budget_high_win_le5_early_stop_invariance() {
    use crate::plan_b_eval::{decide_plan_b_on_state, PlanBDecisionConfig};
    use serde_json::json;

    // 6 full-HP elites vs 1 dying 10-HP enemy -> ~100% win prob, <= 5 foes, negligible CoreDead risk.
    let mut actors = Vec::new();
    for i in 0..6 {
        let mut a = align_live_actor(10 + i, 0, 5, 5 + i);
        a["hp"] = json!(110);
        a["hpMax"] = json!(110);
        a["bArm"] = json!(250);
        a["bArmMax"] = json!(250);
        a["hArm"] = json!(250);
        a["hArmMax"] = json!(250);
        a["msk"] = json!(90);
        a["dMin"] = json!(55);
        a["dMax"] = json!(75);
        actors.push(a);
    }
    let mut last_foe = align_live_actor(20, 1, 6, 5);
    last_foe["hp"] = json!(10);
    last_foe["hpMax"] = json!(60);
    last_foe["bArm"] = json!(0);
    last_foe["bArmMax"] = json!(0);
    last_foe["hArm"] = json!(0);
    last_foe["hArmMax"] = json!(0);
    actors.push(last_foe);

    let (mut st, ruid, _) = align_parse_live(actors, 89770);
    st.round = 6;

    // Use a 16 MiB Rayon pool matching `plan_b_server.rs` (`SERVER_THREAD_STACK_BYTES`) so Windows 1 MiB default
    // test worker threads never stack-overflow when cloning `FlatBattleState` inside parallel PUCT rollouts.
    let pool = rayon::ThreadPoolBuilder::new()
        .stack_size(16 * 1024 * 1024)
        .num_threads(2)
        .build()
        .expect("16 MiB rayon pool");
    pool.install(|| {
        // 1. Wide-budget mode must NOT trigger critical_ext and must finish rapidly on this decisive <=5-foe endgame.
        let mut cfg_wide = PlanBDecisionConfig::default();
        cfg_wide.wide_budget = true;
        cfg_wide.budget_ms = 2400;
        cfg_wide.max_sims = 0;
        cfg_wide.n_beliefs = 4;
        cfg_wide.rng_seed = 89771;
        let out_wide = decide_plan_b_on_state(&st, ruid, &cfg_wide);
        assert!(!out_wide.critical_ext, "Wide budget must not extend critically on 100%-won <=5-foe endgame");
        assert!(out_wide.total_sims > 0);

        // 2. Fixed-sim (`max_sims > 0`) determinism stays 100% identical across wide_budget=false vs true!
        let mut cfg_fix_std = PlanBDecisionConfig::default();
        cfg_fix_std.wide_budget = false;
        cfg_fix_std.scale_dynamic_budget = false;
        cfg_fix_std.budget_ms = 500;
        cfg_fix_std.max_sims = 96;
        cfg_fix_std.n_beliefs = 4;
        cfg_fix_std.rng_seed = 89772;
        let mut cfg_fix_wide = cfg_fix_std.clone();
        cfg_fix_wide.wide_budget = true;
        let out_fix_std = decide_plan_b_on_state(&st, ruid, &cfg_fix_std);
        let out_fix_wide = decide_plan_b_on_state(&st, ruid, &cfg_fix_wide);
        assert_eq!(
            out_fix_std.best_cand, out_fix_wide.best_cand,
            "Fixed-sim decision must stay invariant across standard vs wide budget"
        );
        assert_eq!(out_fix_std.total_sims, out_fix_wide.total_sims);
    });
}

#[test]
fn test_round8_102_summon_encoding_actor_order_invariance_and_no_focus_leak() {
    use serde_json::json;

    // Build two identical scenes where ONLY actors[0] and actors[1] HP/armor/order differ while caster is actors[2].
    // Summon candidate NN features (F_CAND=32) MUST be bit-for-bit identical across both actor layouts!
    let make_scene = |swap_order: bool| {
        let mut a0 = align_live_actor(101, 0, 2, 2);
        a0["hp"] = json!(if swap_order { 15 } else { 120 });
        a0["hpMax"] = json!(120);
        a0["bArm"] = json!(if swap_order { 0 } else { 250 });
        a0["bArmMax"] = json!(250);

        let mut a1 = align_live_actor(102, 0, 3, 2);
        a1["hp"] = json!(if swap_order { 110 } else { 25 });
        a1["hpMax"] = json!(110);
        a1["bArm"] = json!(if swap_order { 200 } else { 10 });
        a1["bArmMax"] = json!(200);

        let mut caster = align_live_actor(200, 0, 6, 6);
        caster["isChief"] = json!(true);
        caster["canSumS"] = json!(true);
        caster["canSumZ"] = json!(true);
        caster["skFree"] = json!(1);
        caster["zbFree"] = json!(1);
        caster["ap"] = json!(9);
        caster["fat"] = json!(0);
        caster["fatMax"] = json!(120);
        caster["skSlots"] = json!([
            ["actives.pale_summon_skeleton", 4, 20, 1, 3, 0, 8, 100, 0, 0, 0],
            ["actives.pale_summon_zombie", 4, 20, 1, 3, 0, 8, 100, 0, 0, 0]
        ]);
        let foe = align_live_actor(300, 1, 10, 6);
        let actors = if swap_order {
            vec![a1, a0, caster, foe]
        } else {
            vec![a0, a1, caster, foe]
        };
        let payload = json!({
            "v": 2,
            "protocol": GEN88_PROTOCOL_VERSION,
            "round": 2,
            "w": 16,
            "h": 16,
            "night": false,
            "oath": 0,
            "rootId": 200,
            "tq": [200, 101, 102, 300],
            "actors": actors,
            "tiles": [],
            "corpses": []
        });
        parse_live_public_value_with_skill_maps(&payload, 89801).expect("parse summon invariance scene")
    };

    let (st_a, ruid_a, smaps_a) = make_scene(false);
    let (st_b, ruid_b, _smaps_b) = make_scene(true);
    let cands_a = generate_candidates_rs(&st_a, ruid_a, 32);
    let cands_b = generate_candidates_rs(&st_b, ruid_b, 32);
    let (_, feats_a, _) = crate::search::extract_public_cands_meta_from_public(&st_a, ruid_a, Some(&cands_a), false);
    let (_, feats_b, _) = crate::search::extract_public_cands_meta_from_public(&st_b, ruid_b, Some(&cands_b), false);

    let mut saw_skel = false;
    let mut saw_zomb = false;
    for (idx_a, ca) in cands_a.iter().enumerate() {
        if ca.kind != 24 {
            continue;
        }
        assert!(
            ca.target_uid == SUMMON_SUB_SKELETON || ca.target_uid == SUMMON_SUB_ZOMBIE,
            "Summon target_uid must use negative sentinel, got {}",
            ca.target_uid
        );
        let expect_sid = if ca.target_uid == SUMMON_SUB_ZOMBIE {
            saw_zomb = true;
            "actives.pale_summon_zombie"
        } else {
            saw_skel = true;
            "actives.pale_summon_skeleton"
        };
        assert_eq!(smaps_a[ruid_a].resolve_selected_skill_id(&st_a.actors[ruid_a], ca), expect_sid);
        // Legacy/slotless fallback must also preserve exact summon subtype.
        let mut slotless = *ca;
        slotless.slot_idx = -1;
        assert_eq!(smaps_a[ruid_a].resolve_selected_skill_id(&st_a.actors[ruid_a], &slotless), expect_sid);

        let idx_b = cands_b
            .iter()
            .position(|cb| cb.kind == 24 && cb.dest_tile == ca.dest_tile && cb.target_uid == ca.target_uid)
            .expect("matching summon candidate in swapped actor order");
        let fa = &feats_a[idx_a * crate::search::F_CAND..(idx_a + 1) * crate::search::F_CAND];
        let fb = &feats_b[idx_b * crate::search::F_CAND..(idx_b + 1) * crate::search::F_CAND];
        assert_eq!(fa, fb, "Summon candidate NN features must NOT depend on actors[0]/actors[1]!");
    }
    assert!(saw_skel && saw_zomb, "Both skeleton and zombie summon candidates must be emitted");

    let srv_src = std::fs::read_to_string("src/bin/plan_b_server.rs").expect("read plan_b_server.rs");
    assert!(srv_src.contains("else if best_kind == 24"), "plan_b_server must map summon target_ext_id to -1");
    assert!(srv_src.contains("else if f_kind == 24"), "plan_b_server must map summon follow_up target_id to -1");
    assert!(srv_src.contains("!matches!(best_kind, 14 | 18 | 24 |"), "plan_b_server must never overwrite focus_target_id on summon");
}

#[test]
fn test_round8_99_grandmaster_necro_surge_pulse_dedup_unbake_and_new_round() {
    use serde_json::json;

    // 1. Reproduce Phase 2 #371 -> #372: Curse of Ages triggers Grandmaster Necro Surge once/round within 4 tiles:
    //    - injured undead within 4 tiles (169/177, MSk 89, RSk 4): heals +8 -> 177/177, MSk 89 -> 94, RSk 4 -> 9
    //    - full-HP undead within 4 tiles: still receives EFF2_NECRO_SURGE (+5/+5)
    //    - undead at dist 5: NOT affected
    //    - caster himself: NOT affected
    //    - pale_soul_strike does NOT trigger pulse
    let mut necro = align_live_actor(10, 0, 5, 5);
    necro["isChief"] = json!(true);
    necro["hasNGM"] = json!(true);
    necro["canCurse"] = json!(true);
    necro["canBgpRaise"] = json!(true);
    necro["canSStrike"] = json!(true);
    necro["rAp"] = json!(2);
    necro["rFat"] = json!(10);
    necro["rRng"] = json!(99);
    necro["will"] = json!(80);
    necro["ap"] = json!(9);
    necro["fat"] = json!(0);
    necro["fatMax"] = json!(140);
    necro["skSlots"] = json!([
        ["actives.bgp_necro_curse_of_ages", 5, 18, 1, 7, 0, 8, 100, 0, 0, 0],
        ["actives.bgp_necro_raise", 2, 10, 1, 99, 0, 8, 100, 0, 0, 0],
        ["actives.pale_soul_strike", 4, 16, 1, 2, 0, 9, 100, 0, 0, 0]
    ]);

    let mut ally_near = align_live_actor(11, 0, 7, 5); // dist 2
    ally_near["isUd"] = json!(true);
    ally_near["hp"] = json!(169);
    ally_near["hpMax"] = json!(177);
    ally_near["msk"] = json!(89);
    ally_near["rsk"] = json!(4);

    let mut ally_full = align_live_actor(12, 0, 5, 9); // dist 4
    ally_full["isUd"] = json!(true);
    ally_full["hp"] = json!(100);
    ally_full["hpMax"] = json!(100);
    ally_full["msk"] = json!(70);
    ally_full["rsk"] = json!(10);

    let mut ally_far = align_live_actor(13, 0, 10, 5); // dist 5
    ally_far["isUd"] = json!(true);
    ally_far["hp"] = json!(80);
    ally_far["hpMax"] = json!(100);
    ally_far["msk"] = json!(70);
    ally_far["rsk"] = json!(10);

    let mut foe_adj = align_live_actor(20, 1, 6, 5);
    foe_adj["hp"] = json!(150);
    foe_adj["hpMax"] = json!(150);

    let payload = json!({
        "v": 2,
        "protocol": GEN88_PROTOCOL_VERSION,
        "round": 3,
        "w": 16,
        "h": 16,
        "night": false,
        "oath": 0,
        "rootId": 10,
        "tq": [10, 11, 12, 13, 20],
        "actors": [necro, ally_near, ally_full, ally_far, foe_adj],
        "tiles": [],
        "corpses": [
            [4, 5, 130, 80, 0, 0, 0, 40, 50, 100, 120, 0, 0, 0, 1, 0, 1, 1, 130, 6],
            [5, 4, 130, 80, 0, 0, 0, 40, 50, 100, 120, 0, 0, 0, 1, 0, 1, 1, 130, 6]
        ]
    });
    let (base_st, ruid, _) = parse_live_public_value_with_skill_maps(&payload, 89810).expect("parse surge scene");

    // A. Soul Strike must NOT trigger Grandmaster pulse!
    let mut st_ss = base_st.fast_clone(89811);
    assert!(execute_pale_soul_strike_rs(&mut st_ss, ruid, 4));
    assert_eq!(st_ss.actors[ruid].ngm_pulse_round, 0, "pale_soul_strike is not in SpellIDs");
    assert_eq!(st_ss.actors[1].hp, 169);
    assert_eq!(st_ss.actors[1].effects2 & EFF2_NECRO_SURGE, 0);

    // B. Curse of Ages triggers pulse (#371 -> #372 exact values), and 2nd spell in same round (Raise) does NOT re-trigger (PAL #42 -> #43)!
    let mut st_cu = base_st.fast_clone(89812);
    let msk_before = st_cu.actors[1].effective_msk();
    assert_eq!(msk_before, 89);
    let foe_tile = st_cu.actors[4].tile;
    assert!(execute_curse_of_ages_tile_rs(&mut st_cu, ruid, foe_tile));
    assert_eq!(st_cu.actors[ruid].ngm_pulse_round, 3);
    assert_eq!(st_cu.actors[ruid].effects2 & EFF2_NECRO_SURGE, 0, "Caster must not receive own Necro Surge");
    assert_eq!(st_cu.actors[1].hp, 177, "Near injured undead heals 169 -> 177");
    assert_ne!(st_cu.actors[1].effects2 & EFF2_NECRO_SURGE, 0);
    assert_eq!(st_cu.actors[1].effective_msk(), 94, "Necro Surge adds +5 MSk (89 -> 94)");
    assert_eq!(st_cu.actors[1].effective_rsk(), 9, "Necro Surge adds +5 RSk (4 -> 9)");
    assert_ne!(st_cu.actors[2].effects2 & EFF2_NECRO_SURGE, 0, "Full-HP undead within 4 tiles still gets Surge");
    assert_eq!(st_cu.actors[2].effective_msk(), 75);
    assert_eq!(st_cu.actors[3].hp, 80, "Undead at dist 5 must NOT be healed");
    assert_eq!(st_cu.actors[3].effects2 & EFF2_NECRO_SURGE, 0, "Undead at dist 5 must NOT get Surge");
    // 2nd spell in same round: Raise corpse at (4,5) -> spawns at 58/130 (NOT 66/130!)
    let ct1 = (4 * 16 + 5) as i16;
    let n_pre = st_cu.n_actors;
    assert!(execute_raise_undead_skill(&mut st_cu, ruid, ct1, true));
    assert_eq!(st_cu.actors[n_pre].hp, 58, "2nd spell in same round must NOT re-trigger Necro Surge (PAL #42->#43)");
    assert_eq!(st_cu.actors[n_pre].effects2 & EFF2_NECRO_SURGE, 0);

    // C. First spell of round is Raise within 4 tiles (#487 -> #488): newly raised minion gets 58 + 8 = 66/130 + Surge!
    let mut st_r1 = base_st.fast_clone(89813);
    let n_pre2 = st_r1.n_actors;
    assert!(execute_raise_undead_skill(&mut st_r1, ruid, ct1, true));
    assert_eq!(st_r1.actors[n_pre2].hp, 66, "First-spell Raise within 4 tiles must immediately get +8 HP (58 -> 66/130)");
    assert_ne!(st_r1.actors[n_pre2].effects2 & EFF2_NECRO_SURGE, 0);

    // D. Live snapshot already carrying `hasNSurge: true` + `ngmPulsed: true` unbakes cleanly (0 double-count) and clears on new round!
    let mut necro2 = align_live_actor(10, 0, 5, 5);
    necro2["isChief"] = json!(true);
    necro2["hasNGM"] = json!(true);
    necro2["ngmPulsed"] = json!(true);
    necro2["canBgpRaise"] = json!(true);
    necro2["rAp"] = json!(2);
    necro2["rFat"] = json!(10);
    necro2["rRng"] = json!(99);
    necro2["skSlots"] = json!([["actives.bgp_necro_raise", 2, 10, 1, 99, 0, 8, 100, 0, 0, 0]]);
    let mut surged_ally = align_live_actor(11, 0, 6, 5);
    surged_ally["isUd"] = json!(true);
    surged_ally["hasNSurge"] = json!(true);
    surged_ally["msk"] = json!(94);
    surged_ally["rsk"] = json!(9);
    let foe2 = align_live_actor(20, 1, 10, 5);
    let payload2 = json!({
        "v": 2,
        "protocol": GEN88_PROTOCOL_VERSION,
        "round": 3,
        "w": 16,
        "h": 16,
        "night": false,
        "oath": 0,
        "rootId": 10,
        "tq": [10, 11, 20],
        "actors": [necro2, surged_ally, foe2],
        "tiles": [],
        "corpses": [[4, 5, 130, 80, 0, 0, 0, 40, 50, 100, 120, 0, 0, 0, 1, 0, 1, 1, 130, 6]]
    });
    let (mut st_live, r2, _) = parse_live_public_value_with_skill_maps(&payload2, 89814).expect("parse surged snapshot");
    assert_eq!(st_live.actors[1].effective_msk(), 94, "Already-surged snapshot must unbake cleanly with zero double-count");
    assert_eq!(st_live.actors[1].effective_rsk(), 9, "Already-surged RSk must unbake cleanly");
    assert_eq!(st_live.actors[r2].ngm_pulse_round, 3);
    // Casting Raise in same round must NOT pulse because ngmPulsed=true!
    let n_pre3 = st_live.n_actors;
    assert!(execute_raise_undead_skill(&mut st_live, r2, ct1, true));
    assert_eq!(st_live.actors[n_pre3].hp, 58, "ngmPulsed=true must block duplicate pulse in same round");
    // New round clears EFF2_NECRO_SURGE (94 -> 89, 9 -> 4) and unlocks next round's pulse.
    crate::combat::start_new_round(&mut st_live);
    assert_eq!(st_live.actors[1].effects2 & EFF2_NECRO_SURGE, 0);
    assert_eq!(st_live.actors[1].effective_msk(), 89, "start_new_round must remove +5 MSk Necro Surge");
    assert_eq!(st_live.actors[1].effective_rsk(), 5, "start_new_round must remove +5 RSk Necro Surge (clamped min 5)");
}

#[test]
fn test_round8_100_minion_regen_master_binding_and_fixed_14_armor() {
    use serde_json::json;

    // Test all 4 perk combinations on master (will = 85 -> Regen = 5 + 85/5 = 22 HP; IronRegen = fixed 14 armor ONLY with BOTH perks!)
    // AND verify unlinked regular undead (master_uid = -1) gets 0 HP / 0 armor minion regen!
    for &(has_reg, has_foi, exp_hp, exp_arm) in &[
        (false, false, 100i16, 155i16),
        (true,  false, 122i16, 155i16),
        (false, true,  100i16, 155i16), // Flesh of Iron alone MUST NOT grant armor regen!
        (true,  true,  122i16, 169i16), // Reproduces Phase 2 #144140: 155 -> 169 (+14 fixed, NOT +22 = 177!)
    ] {
        let mut master = align_live_actor(137483, 0, 4, 5);
        master["isChief"] = json!(true);
        master["will"] = json!(85);
        master["hasNReg"] = json!(has_reg);
        master["hasFoI"] = json!(has_foi);

        // Linked minion WITHOUT minReg/minAReg (legacy fallback path via masterId!)
        let mut minion = align_live_actor(144140, 0, 5, 5);
        minion["isUd"] = json!(true);
        minion["masterId"] = json!(137483);
        minion["hp"] = json!(100);
        minion["hpMax"] = json!(180);
        minion["bArm"] = json!(155);
        minion["bArmMax"] = json!(220);
        minion["hArm"] = json!(155);
        minion["hArmMax"] = json!(220);

        // Unlinked regular friendly undead (NO masterId, NO minReg/minAReg): MUST NEVER steal master's minion regen!
        let mut regular_ud = align_live_actor(144999, 0, 6, 5);
        regular_ud["isUd"] = json!(true);
        regular_ud["hp"] = json!(100);
        regular_ud["hpMax"] = json!(180);
        regular_ud["bArm"] = json!(155);
        regular_ud["bArmMax"] = json!(220);
        regular_ud["hArm"] = json!(155);
        regular_ud["hArmMax"] = json!(220);

        let foe = align_live_actor(200001, 1, 12, 5);
        let (mut st, _, _) = align_parse_live(vec![master, minion, regular_ud, foe], 89820);
        crate::combat::on_actor_turn_start(&mut st, 1);
        assert_eq!(st.actors[1].hp, exp_hp, "Minion HP regen mismatch for (reg={has_reg}, foi={has_foi})");
        assert_eq!(st.actors[1].body_arm, exp_arm, "Minion body armor regen mismatch for (reg={has_reg}, foi={has_foi})");
        assert_eq!(st.actors[1].head_arm, exp_arm, "Minion head armor regen mismatch for (reg={has_reg}, foi={has_foi})");

        crate::combat::on_actor_turn_start(&mut st, 2);
        assert_eq!(st.actors[2].hp, 100, "Unlinked regular undead must NEVER gain minion HP regen");
        assert_eq!(st.actors[2].body_arm, 155, "Unlinked regular undead must NEVER gain minion body armor regen");
        assert_eq!(st.actors[2].head_arm, 155, "Unlinked regular undead must NEVER gain minion head armor regen");
    }

    // Static contract check on micro_rollout.nut: removed nonexistent getHPRegen/getArmorRegen methods.
    let micro_src = read_micro_rollout_family(std::path::Path::new("../../rules/perks"));
    assert!(!micro_src.contains("getHPRegen()"), "micro_rollout.nut must not call nonexistent getHPRegen()");
    assert!(!micro_src.contains("getArmorRegen()"), "micro_rollout.nut must not call nonexistent getArmorRegen()");
    assert!(micro_src.contains("minEff.m.HasRegen"), "micro_rollout.nut must read minEff.m.HasRegen");
    assert!(micro_src.contains("minEff.m.HasArmorRegen"), "micro_rollout.nut must read minEff.m.HasArmorRegen");
    assert!(micro_src.contains("WillScale.IronRegen"), "micro_rollout.nut must emit WillScale.IronRegen (14)");
}

#[test]
fn test_round8_103_104_105_recover_ce_raise_and_no_phantom_live_slots() {
    use serde_json::json;

    // 1. #103 Recover: reproduce #464 (7/7 AP unit with 9-AP unusable live Recover slot)
    //    AND 9/9 AP unit with root-unusable Recover slot (re-enables on next turn!).
    let mut low_ap = align_live_actor(10, 0, 5, 5);
    low_ap["ap"] = json!(7);
    low_ap["apMax"] = json!(7);
    low_ap["fat"] = json!(70);
    low_ap["fatMax"] = json!(100);
    low_ap["canRec"] = json!(true);
    low_ap["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 0, 0],
        ["actives.recover", 9, 0, 0, 0, 0, 0, 100, 0, 0, 0]
    ]);
    let mut full_ap_unusable = align_live_actor(11, 0, 6, 5);
    full_ap_unusable["ap"] = json!(9);
    full_ap_unusable["apMax"] = json!(9);
    full_ap_unusable["fat"] = json!(65);
    full_ap_unusable["fatMax"] = json!(100);
    full_ap_unusable["canRec"] = json!(true);
    full_ap_unusable["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 0, 0],
        ["actives.recover", 9, 0, 0, 0, 0, 0, 100, 0, 0, 0]
    ]);
    let foe = align_live_actor(20, 1, 9, 5);
    let (mut st_rec, _, _) = align_parse_live(vec![low_ap, full_ap_unusable, foe], 89830);
    assert!(!crate::combat::can_use_recover(&st_rec.actors[0]), "7/7 AP with 9-AP Recover must be blocked");
    assert!(!generate_candidates_unpruned_rs(&st_rec, 0).iter().any(|c| c.kind == 2));
    assert!(!crate::combat::execute_recover(&mut st_rec.actors[0]));
    assert!(!crate::combat::can_use_recover(&st_rec.actors[1]), "9/9 AP root-unusable Recover must be blocked at root");
    assert!(!generate_candidates_unpruned_rs(&st_rec, 1).iter().any(|c| c.kind == 2));
    // Next turn clears SSLOT_FL_LIVE_CHECKED -> 9/9 AP unit can Recover, while 7/7 AP unit STILL needs 9 AP!
    crate::combat::on_actor_turn_start(&mut st_rec, 0);
    assert!(!crate::combat::can_use_recover(&st_rec.actors[0]), "7/7 AP unit still cannot afford 9-AP Recover next turn");
    crate::combat::on_actor_turn_start(&mut st_rec, 1);
    assert!(crate::combat::can_use_recover(&st_rec.actors[1]), "9/9 AP unit regains Recover once new turn clears root flag");

    // 2. #104 CE / Raise / Summon: empty skTileOk blocks candidates, base regime, AND direct execution!
    let mut necro = align_live_actor(30, 0, 5, 5);
    necro["isChief"] = json!(true);
    necro["canCE"] = json!(true);
    necro["canBgpRaise"] = json!(true);
    necro["canSumZ"] = json!(true);
    necro["zbFree"] = json!(1);
    necro["rAp"] = json!(3);
    necro["rFat"] = json!(12);
    necro["rRng"] = json!(99);
    necro["ap"] = json!(9);
    necro["fat"] = json!(0);
    necro["fatMax"] = json!(120);
    necro["skSlots"] = json!([
        ["actives.bgp_corpse_explosion", 4, 12, 1, 6, 0, 11, 100, 0, 0, 0],
        ["actives.bgp_necro_raise", 3, 12, 1, 99, 0, 8, 100, 0, 0, 0],
        ["actives.pale_summon_zombie", 4, 20, 1, 3, 0, 8, 100, 0, 0, 0]
    ]);
    necro["skTileOk"] = json!({
        "actives.bgp_corpse_explosion": [],
        "actives.bgp_necro_raise": [],
        "actives.pale_summon_zombie": []
    });
    let foe_ce1 = align_live_actor(31, 1, 7, 5);
    let foe_ce2 = align_live_actor(32, 1, 7, 6);
    let payload_ce = json!({
        "v": 2,
        "protocol": GEN88_PROTOCOL_VERSION,
        "round": 2,
        "w": 16,
        "h": 16,
        "night": false,
        "oath": 0,
        "rootId": 30,
        "tq": [30, 31, 32],
        "actors": [necro, foe_ce1, foe_ce2],
        "tiles": [],
        "corpses": [[6, 5, 130, 100, 0, 0, 0, 40, 60, 100, 120, 0, 0, 0, 1, 0, 1, 1, 130, 6]]
    });
    let (mut st_ce, r_ce, _) = parse_live_public_value_with_skill_maps(&payload_ce, 89831).expect("parse empty skTileOk");
    let cands_ce = generate_candidates_unpruned_rs(&st_ce, r_ce);
    assert!(!cands_ce.iter().any(|c| matches!(c.kind, 24 | 25 | 26)), "Empty skTileOk must block Summon/Raise/CE candidates");
    let ct_ce = (6 * 16 + 5) as i16;
    assert!(!execute_corpse_explosion_skill(&mut st_ce, r_ce, ct_ce), "Direct CE execution must honor empty skTileOk");
    assert!(!execute_raise_undead_skill(&mut st_ce, r_ce, ct_ce, true), "Direct Raise execution must honor empty skTileOk");
    assert!(!execute_pale_summon_rs(&mut st_ce, r_ce, (5 * 16 + 6) as i16, Some(true), Some(2)), "Direct Summon must honor empty skTileOk");
    let mut st_reg = st_ce.fast_clone(89832);
    let _ = step_actor_regime(&mut st_reg, r_ce, REGIME_DEFAULT);
    assert_ne!(st_reg.corpse_tile[ct_ce as usize] & CORPSE_PRESENT, 0, "Base regime must NOT detonate/raise a corpse blocked by empty skTileOk");
    assert_eq!(st_reg.n_actors, st_ce.n_actors, "Base regime must NOT spawn when summon/raise skTileOk is empty");

    // 3. #105 Pale Mentor 17610 with Thousand-Soul Staff (`actives.pale_soul_strike` ONLY, NO primary melee slot,
    //    NO `actives.pale_soul_chain` in `skSlots`, even with legacy `"canSChain": true`):
    //    MUST NOT synthesize phantom slot `SSID_PRIMARY_MELEE` or `SSID_PALE_SOUL_CHAIN`!
    let mut mentor = align_live_actor(17610, 0, 5, 5);
    mentor["isChief"] = json!(true);
    mentor["canSStrike"] = json!(true);
    mentor["canSChain"] = json!(true); // Legacy stale flag when skill is hidden/not in skSlots
    mentor["ap"] = json!(9);
    mentor["fat"] = json!(0);
    mentor["fatMax"] = json!(120);
    mentor["skSlots"] = json!([
        ["actives.pale_soul_strike", 4, 16, 1, 2, 0, 9, 100, 0, 0, 0]
    ]);
    let mut low_foe = align_live_actor(17620, 1, 6, 5);
    low_foe["hp"] = json!(20);
    low_foe["hpMax"] = json!(100);
    low_foe["soulCol"] = json!(true);
    let (st_m, rm, smaps_m) = align_parse_live(vec![mentor, low_foe], 89833);
    assert_eq!(st_m.actors[rm].n_skill_slots, 1, "FL2_LIVE_SKILLS actor must NOT gain hydrated phantom slots");
    assert!(!st_m.actors[rm].has_skill_slot(SSID_PRIMARY_MELEE), "Must NOT backfill SSID_PRIMARY_MELEE");
    assert!(!st_m.actors[rm].has_skill_slot(SSID_PALE_SOUL_CHAIN), "Must NOT backfill SSID_PALE_SOUL_CHAIN");
    let cands_m = generate_candidates_unpruned_rs(&st_m, rm);
    assert!(!cands_m.iter().any(|c| c.kind == ATTACK_PRIMARY_KIND), "No empty-skill_id attack_primary candidate");
    assert!(!cands_m.iter().any(|c| c.kind == STEP_AND_ATTACK_KIND), "No empty-skill_id step_and_attack candidate");
    assert!(!cands_m.iter().any(|c| c.kind == PALE_SOUL_CHAIN_KIND), "No phantom pale_soul_chain candidate");
    let ss_c = cands_m.iter().find(|c| c.kind == PALE_SOUL_STRIKE_KIND).expect("Real pale_soul_strike must remain");
    assert_eq!(smaps_m[rm].resolve_selected_skill_id(&st_m.actors[rm], ss_c), "actives.pale_soul_strike");

    // 4. #105 Empty live `skSlots: []` vs legacy omitted `skSlots`:
    //    - Explicit `skSlots: []` MUST mark `FL2_LIVE_SKILLS`, keep `n_skill_slots == 0`, and emit ZERO
    //      `ATTACK_PRIMARY_KIND` / `STEP_AND_ATTACK_KIND` both before and after pruning!
    //    - Omitted `skSlots` (legacy payload) MUST keep `FL2_LIVE_SKILLS == 0`, hydrate defaults, and still emit `ATTACK_PRIMARY_KIND`.
    let mut empty_live = align_live_actor(17630, 0, 5, 5);
    empty_live["ap"] = json!(9);
    empty_live["skSlots"] = json!([]);
    let foe_adj = align_live_actor(17631, 1, 6, 5);
    let (st_empty, r_empty, _) = align_parse_live(vec![empty_live, foe_adj.clone()], 89834);
    assert_ne!(st_empty.actors[r_empty].flags2 & FL2_LIVE_SKILLS, 0, "Empty skSlots:[] must mark FL2_LIVE_SKILLS");
    assert_eq!(st_empty.actors[r_empty].n_skill_slots, 0, "Empty skSlots:[] must not hydrate default slots");
    let unpruned_e = generate_candidates_unpruned_rs(&st_empty, r_empty);
    let pruned_e = generate_candidates_rs(&st_empty, r_empty, 32);
    assert!(!unpruned_e.iter().any(|c| matches!(c.kind, ATTACK_PRIMARY_KIND | STEP_AND_ATTACK_KIND)), "Unpruned empty skSlots must not emit empty-skill_id attack");
    assert!(!pruned_e.iter().any(|c| matches!(c.kind, ATTACK_PRIMARY_KIND | STEP_AND_ATTACK_KIND)), "Pruned empty skSlots must not emit empty-skill_id attack");

    let mut legacy_no_slots = align_live_actor(17632, 0, 5, 5);
    legacy_no_slots["ap"] = json!(9);
    // Deliberately omit "skSlots" key (legacy payload)
    let (st_leg, r_leg, _) = align_parse_live(vec![legacy_no_slots, foe_adj], 89835);
    assert_eq!(st_leg.actors[r_leg].flags2 & FL2_LIVE_SKILLS, 0, "Legacy payload without skSlots keeps FL2_LIVE_SKILLS=0");
    assert!(st_leg.actors[r_leg].n_skill_slots > 0, "Legacy payload without skSlots still hydrates default slots");
    assert!(generate_candidates_rs(&st_leg, r_leg, 32).iter().any(|c| c.kind == ATTACK_PRIMARY_KIND), "Legacy payload still generates attack_primary");
}

#[test]
fn test_round8_101_elite_zombie_180_7ap_and_true_zero_will() {
    use serde_json::json;

    // 1. Explicit "will": 0 AND missing "will" with brav=20 MUST both yield effective_necro_will() == 0
    //    (Flesh of Iron = +20 armor, NEVER +36 from legacy unwrap_or(65)!).
    let mut c_explicit_zero = align_live_actor(10, 0, 5, 5);
    c_explicit_zero["isChief"] = json!(true);
    c_explicit_zero["brav"] = json!(20);
    c_explicit_zero["will"] = json!(0);
    c_explicit_zero["hasFoI"] = json!(true);
    c_explicit_zero["hasSumM"] = json!(true);
    c_explicit_zero["canSumZ"] = json!(true);
    c_explicit_zero["zbFree"] = json!(1);
    c_explicit_zero["skSlots"] = json!([["actives.pale_summon_zombie", 4, 20, 1, 3, 0, 8, 100, 0, 0, 0]]);

    let mut c_omitted_low_brav = align_live_actor(11, 0, 4, 5);
    c_omitted_low_brav["isChief"] = json!(true);
    c_omitted_low_brav["brav"] = json!(20);
    c_omitted_low_brav["hasFoI"] = json!(true);

    let foe = align_live_actor(20, 1, 10, 5);
    let (mut st, ruid, _) = align_parse_live(vec![c_explicit_zero, c_omitted_low_brav, foe], 89840);
    assert_eq!(st.actors[ruid].will, 0);
    assert_eq!(st.actors[ruid].effective_necro_will(), 0);
    assert_eq!(st.actors[1].will, 0, "Missing will at brav=20 must derive 0, not 65");
    assert_eq!(st.actors[1].effective_necro_will(), 0);

    // 2. Tier-7 Zombie summon spawns at Reforged ZombieKnight 180 HP / 7 AP + Flesh of Iron (+20 at Will=0 -> 165/150 armor)!
    let n0 = st.n_actors;
    let st_tile = st.map.neighbors[st.actors[ruid].tile as usize][0];
    assert!(execute_pale_summon_rs(&mut st, ruid, st_tile, Some(true), Some(0)));
    let z = &st.actors[n0];
    assert_eq!(z.hp_max, 180, "Tier-7 zombie summon must be 180 HP (Reforged ZombieKnight)");
    assert_eq!(z.ap_max, 7, "Tier-7 zombie summon must be 7 AP (Reforged ZombieKnight)");
    assert_eq!(z.body_arm_max, 240 + 20, "Flesh of Iron at Will=0 must add +20 (not +36) to body armor");
    assert_eq!(z.head_arm_max, 230 + 20, "Flesh of Iron at Will=0 must add +20 (not +36) to head armor");
    assert_ne!(z.effects2 & EFF2_NECRO_MINION, 0);

    // 2b. Tier-4 (non-Summon-Mastery) Zombie summon MUST share the exact `ZOMBIE_YEOMAN_TEMPLATE` (130 HP / 6 AP)
    //     with vanilla human `execute_raise_undead_skill` (no 115 vs 130 drift)!
    let mut c_tier4 = align_live_actor(12, 0, 5, 5);
    c_tier4["isChief"] = json!(true);
    c_tier4["hasSumM"] = json!(false);
    c_tier4["canSumZ"] = json!(true);
    c_tier4["canBgpRaise"] = json!(true);
    c_tier4["rAp"] = json!(3);
    c_tier4["rFat"] = json!(10);
    c_tier4["rRng"] = json!(99);
    c_tier4["zbFree"] = json!(1);
    c_tier4["skSlots"] = json!([
        ["actives.pale_summon_zombie", 4, 20, 1, 1, 0, 8, 100, 0, 0, 0],
        ["actives.bgp_necro_raise", 3, 10, 1, 99, 0, 8, 100, 0, 0, 0]
    ]);
    let foe_t4 = align_live_actor(21, 1, 10, 5);
    let payload_t4 = json!({
        "v": 2,
        "protocol": GEN88_PROTOCOL_VERSION,
        "round": 2,
        "w": 16,
        "h": 16,
        "night": false,
        "oath": 0,
        "rootId": 12,
        "tq": [12, 21],
        "actors": [c_tier4, foe_t4],
        "tiles": [],
        "corpses": [[7, 5, 90, 60, 0, 0, 0, 20, 30, 60, 80, 0, 0, 0, 1, 0, 1, 1, 0, 0]]
    });
    let (mut st_t4, r_t4, _) = parse_live_public_value_with_skill_maps(&payload_t4, 89841).expect("parse tier4 summon+raise");
    let n_t4_0 = st_t4.n_actors;
    let st_tile_t4 = st_t4.map.neighbors[st_t4.actors[r_t4].tile as usize][0];
    assert!(execute_pale_summon_rs(&mut st_t4, r_t4, st_tile_t4, Some(true), Some(0)));
    let z_t4 = st_t4.actors[n_t4_0];
    assert_eq!((z_t4.hp_max, z_t4.ap_max), (130, 6), "Tier-4 zombie summon must match ZombieYeoman 130 HP / 6 AP");
    let n_t4_1 = st_t4.n_actors;
    assert!(execute_raise_undead_skill(&mut st_t4, r_t4, (7 * 16 + 5) as i16, true));
    let z_raise = st_t4.actors[n_t4_1];
    assert_eq!((z_raise.hp_max, z_raise.ap_max), (z_t4.hp_max, z_t4.ap_max), "Tier-4 zombie summon and vanilla human raise must share identical (130, 6) template");

    // 3. Static Squirrel checks for Round 8 micro_rollout.nut fixes.
    let micro_src = read_micro_rollout_family(std::path::Path::new("../../rules/perks"));
    assert!(micro_src.contains("if (wVal >= 0) s += \",\\\"will\\\":\" + wVal"), "micro_rollout.nut must emit will:0");
    assert!(micro_src.contains("if (isRaisable || isPendingSR || isGuardC || rPlan != null || isConsecratedC)"), "Corpse pre-filter must include rPlan != null and isConsecratedC");
    assert!(micro_src.contains("getRaiseTemplateStats"), "micro_rollout.nut must resolve spawn/vanilla raise template stats");
    assert!(micro_src.contains("\\\"ngmPulsed\\\":true"), "micro_rollout.nut must emit ngmPulsed");
    assert!(micro_src.contains("\\\"hasNSurge\\\":true"), "micro_rollout.nut must emit hasNSurge");
    assert!(micro_src.contains("\\\"skSlots\\\":[]"), "micro_rollout.nut must emit explicit empty skSlots:[] when collected with 0 skills");
}

#[test]
fn test_round9_106_ranged_adjacent_ally_no_cover_and_row2_positioning() {
    use serde_json::json;

    // Crossbowman at (3,6), engaged frontliner at (5,6), pinned enemy at (6,6).
    let mut xbow = align_live_actor(10, 0, 3, 6);
    xbow["isRng"] = json!(true);
    xbow["isXbow"] = json!(true);
    xbow["isLoad"] = json!(true);
    xbow["ammo"] = json!(10);
    xbow["rsk"] = json!(75);
    xbow["pMinR"] = json!(1);
    xbow["pMaxR"] = json!(6);
    xbow["skSlots"] = json!([
        ["actives.shoot_bolt", 3, 5, 1, 6, 0, 13, 100, 100, 50, 204],
        ["actives.reload_bolt", 4, 15, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    let mut front = align_live_actor(11, 0, 5, 6);
    front["hasSh"] = json!(true);
    front["shMDef"] = json!(20);
    let foe = align_live_actor(20, 1, 6, 6);
    let t_row2 = (4 * 16 + 6) as i16;

    {
        let (st_v, ruid, _) = align_parse_live(vec![xbow.clone(), front.clone(), foe.clone()], 89901);
        let mut st = Box::new(st_v);
        // 1. Shooting from (3,6) past non-adjacent ally (5,6) is blocked; shooting from Row-2 (4,6) over adjacent ally's shoulder is CLEAR!
        assert_eq!(find_ranged_cover_blocker(&st, ruid, 2), Some(1));
        assert_eq!(find_ranged_cover_blocker_from(&st, ruid, t_row2, 2), None);

        // 2. Row-2 safe advance (`move_cover` kind=15) and Row-2 `step_and_attack` (kind=54) onto (4,6) must both be legal when foe at dm==2 is ZoC-pinned!
        let cands = generate_candidates_rs(&st, ruid, 32);
        assert!(
            cands.iter().any(|c| c.kind == STEP_AND_ATTACK_KIND && c.dest_tile == t_row2 && c.target_uid == 2),
            "Crossbowman must be allowed to step_and_attack into safe Row-2 tile (4,6) behind engaged frontliner; cands={:?}",
            cands
        );
        assert!(
            cands.iter().any(|c| c.kind == 15 && c.dest_tile == t_row2),
            "Crossbowman must get proactive Row-2 move_cover candidate onto (4,6); cands={:?}",
            cands
        );

        // 3. Enemy blocker directly adjacent to shooter (e.g. stunned foe at (5,6)) STILL blocks shots at (6,6).
        st.actors[1].side = 1;
        assert_eq!(find_ranged_cover_blocker_from(&st, ruid, t_row2, 2), Some(1));
    }

    {
        // 4. If an UNPINNED enemy stands at (5,8) (dist 2 from (4,6), dist 2 from front (5,6) -> zoc==0), Row-2 stepping onto (4,6) MUST be refused!
        let free_foe = align_live_actor(21, 1, 5, 8);
        let (st_v, r_unsafe, _) = align_parse_live(vec![xbow.clone(), front.clone(), foe.clone(), free_foe], 89902);
        let st_unsafe = Box::new(st_v);
        let cands_unsafe = generate_candidates_rs(&st_unsafe, r_unsafe, 32);
        assert!(
            !cands_unsafe.iter().any(|c| (c.kind == STEP_AND_ATTACK_KIND || c.kind == 15) && c.dest_tile == t_row2),
            "Row-2 stepping onto (4,6) must be blocked when an unpinned foe is within 2-3 hexes"
        );
    }

    {
        // 5. Safe ranged unit (`cur_rng_threat_w == 0`) must NOT emit `move_anti_charge` (kind=55) even when a distant Orc charger exists.
        let mut far_orc = align_live_actor(22, 1, 13, 6);
        far_orc["hasChg"] = json!(true);
        let (st_v, r_orc, _) = align_parse_live(vec![xbow, front, foe, far_orc], 89903);
        let st_orc = Box::new(st_v);
        let cands_orc = generate_candidates_rs(&st_orc, r_orc, 32);
        assert!(
            !cands_orc.iter().any(|c| c.kind == 55),
            "Safe ranged unit with 0 reachable threat must not retreat via move_anti_charge"
        );
    }
}

#[test]
fn test_round9_108_defbad_snow_terrain_movement_ap() {
    use serde_json::json;

    let mut bro_no_pf = align_live_actor(10, 0, 5, 6);
    bro_no_pf["mvC"] = json!([2, 4, 3, 6, 4, 14]);
    bro_no_pf["skSlots"] = json!([["actives.stab", 4, 7, 1, 1, 0, 9, 100, 0, 100, 137]]);
    let foe = align_live_actor(20, 1, 8, 6); // 3 hexes away -> needs 2-hex walk (5,6)->(7,6) + 4-AP stab

    let payload_snow = json!({
        "v": 2,
        "protocol": GEN88_PROTOCOL_VERSION,
        "round": 1,
        "w": 16,
        "h": 16,
        "night": false,
        "oath": 0,
        "defBad": 1,
        "rootId": 10,
        "tq": [10, 20],
        "actors": [bro_no_pf.clone(), foe.clone()],
        "tiles": [[6, 6, 0, 0, 0, 0, 0]],
        "corpses": []
    });
    {
        let (st_v, _r_snow, _) = parse_live_public_value_with_skill_maps(&payload_snow, 89910).expect("parse defBad=1");
        let st_snow = Box::new(st_v);
        assert_eq!(st_snow.map.bad_terrain[5 * 16 + 6], 1, "Omitted tile inherits defBad=1 (Snow)");
        assert_eq!(st_snow.map.bad_terrain[7 * 16 + 6], 1, "Omitted dest tile inherits defBad=1 (Snow)");
        assert_eq!(st_snow.map.bad_terrain[6 * 16 + 6], 0, "Explicit tile entry overrides defBad=1 back to 0");
    }

    // On pure snow (all bad_terrain=1), 2-hex walk costs 3+3=6 AP leaving 3 AP < 4 AP stab -> NO step_and_attack!
    let mut payload_all_snow = payload_snow;
    payload_all_snow["tiles"] = json!([]);
    {
        let (st_v, r_all_snow, _) = parse_live_public_value_with_skill_maps(&payload_all_snow, 89911).expect("parse all snow");
        let st_all_snow = Box::new(st_v);
        let c_no_pf = generate_candidates_rs(&st_all_snow, r_all_snow, 32);
        assert!(
            !c_no_pf.iter().any(|c| c.kind == STEP_AND_ATTACK_KIND && c.dest_tile == (7 * 16 + 6) as i16),
            "Non-Pathfinder actor cannot 2-step + 4-AP stab on defBad=1 snow (6+4=10 > 9 AP)"
        );
    }

    // With Pathfinder (`mvC=[2,2,2,3,3,7]`), 2-hex snow walk costs 2+2=4 AP leaving 5 AP >= 4 AP stab -> ALLOWED!
    let mut bro_pf = bro_no_pf;
    bro_pf["hasPath"] = json!(true);
    bro_pf["mvC"] = json!([2, 2, 2, 3, 3, 7]);
    payload_all_snow["actors"] = json!([bro_pf, foe]);
    {
        let (st_v, r_pf, _) = parse_live_public_value_with_skill_maps(&payload_all_snow, 89912).expect("parse pf snow");
        let st_pf = Box::new(st_v);
        let c_pf = generate_candidates_rs(&st_pf, r_pf, 32);
        assert!(
            c_pf.iter().any(|c| c.kind == STEP_AND_ATTACK_KIND && c.dest_tile == (7 * 16 + 6) as i16),
            "Pathfinder actor must be allowed to 2-step + 4-AP stab on defBad=1 snow (4+4=8 <= 9 AP)"
        );
    }
}

#[test]
fn test_round9_109_summon_templates_crusader_t4_aura_and_squirrel_getfreeuses() {
    use serde_json::json;

    // 1. Live-verified Tier-4 & Tier-7 Skeleton/Zombie summon templates (with Flesh of Iron W=86 -> +41 temp armor).
    let make_caster = |tier7: bool| {
        let mut c = align_live_actor(10, 0, 5, 6);
        c["isChief"] = json!(true);
        c["hasNGM"] = json!(true);
        c["hasNReg"] = json!(true);
        c["hasFoI"] = json!(true);
        c["hasSumM"] = json!(tier7);
        c["will"] = json!(86);
        c["brav"] = json!(106);
        c["canSumS"] = json!(true);
        c["canSumZ"] = json!(true);
        c["skFree"] = json!(2);
        c["zbFree"] = json!(2);
        c["skSlots"] = json!([
            ["actives.pale_summon_skeleton", 4, 20, 1, 1, 0, 8, 100, 0, 0, 0],
            ["actives.pale_summon_zombie", 4, 20, 1, 1, 0, 8, 100, 0, 0, 0]
        ]);
        c
    };
    let foe = align_live_actor(20, 1, 12, 6);

    // Tier-4 (mastery only)
    {
        let (st_v, r_t4, _) = align_parse_live(vec![make_caster(false), foe.clone()], 89920);
        let mut st_t4 = Box::new(st_v);
        let nb0 = st_t4.map.neighbors[st_t4.actors[r_t4].tile as usize][0];
        let nb1 = st_t4.map.neighbors[st_t4.actors[r_t4].tile as usize][1];
        let u_sk4 = st_t4.n_actors;
        assert!(execute_pale_summon_rs(&mut st_t4, r_t4, nb0, Some(false), Some(0)));
        assert_eq!((st_t4.actors[u_sk4].hp_max, st_t4.actors[u_sk4].ap_max), (55, 9));
        assert_eq!((st_t4.actors[u_sk4].head_arm_max, st_t4.actors[u_sk4].body_arm_max), (130 + 41, 100 + 41));
        let u_zb4 = st_t4.n_actors;
        assert!(execute_pale_summon_rs(&mut st_t4, r_t4, nb1, Some(true), Some(1)));
        assert_eq!((st_t4.actors[u_zb4].hp_max, st_t4.actors[u_zb4].ap_max), (130, 6));
        assert_eq!((st_t4.actors[u_zb4].head_arm_max, st_t4.actors[u_zb4].body_arm_max), (60 + 41, 80 + 41));
    }

    // Tier-7 (summon mastery)
    {
        let (st_v, r_t7, _) = align_parse_live(vec![make_caster(true), foe], 89921);
        let mut st_t7 = Box::new(st_v);
        let nb0_7 = st_t7.map.neighbors[st_t7.actors[r_t7].tile as usize][0];
        let nb1_7 = st_t7.map.neighbors[st_t7.actors[r_t7].tile as usize][1];
        let u_sk7 = st_t7.n_actors;
        assert!(execute_pale_summon_rs(&mut st_t7, r_t7, nb0_7, Some(false), Some(0)));
        assert_eq!((st_t7.actors[u_sk7].hp_max, st_t7.actors[u_sk7].ap_max), (70, 9));
        assert_eq!((st_t7.actors[u_sk7].head_arm_max, st_t7.actors[u_sk7].body_arm_max), (130 + 41, 155 + 41));
        let u_zb7 = st_t7.n_actors;
        assert!(execute_pale_summon_rs(&mut st_t7, r_t7, nb1_7, Some(true), Some(1)));
        assert_eq!((st_t7.actors[u_zb7].hp_max, st_t7.actors[u_zb7].ap_max), (180, 7));
        assert_eq!((st_t7.actors[u_zb7].head_arm_max, st_t7.actors[u_zb7].body_arm_max), (230 + 41, 240 + 41));
    }

    // 2. Crusader T4 Sanctuary Aura (`crusAuraR: 6`) suppresses Necro Surge (+8 -> +5), Minion HP Regen (+22 -> +14),
    //    and Minion Armor Regen (+14 -> +9), matching R8_PAL_CRUS live cross-frame logs!
    {
        let mut minion = align_live_actor(11, 0, 6, 6);
        minion["isUd"] = json!(true);
        minion["isNMin"] = json!(true);
        minion["masterId"] = json!(10);
        minion["minReg"] = json!(22);
        minion["minAReg"] = json!(14);
        minion["hp"] = json!(100);
        minion["hpMax"] = json!(180);
        minion["hArm"] = json!(100);
        minion["hArmMax"] = json!(271);
        minion["bArm"] = json!(100);
        minion["bArmMax"] = json!(281);

        let mut priest = align_live_actor(30, 1, 10, 6); // dist 4 <= 6 from minion (6,6)
        priest["crusAuraR"] = json!(6);

        let (st_v, r_crus, _) = align_parse_live(vec![make_caster(true), minion, priest], 89922);
        let mut st_crus = Box::new(st_v);
        assert!(st_crus.is_suppressed_by_crusader_t4_aura(1));
        trigger_grandmaster_pulse(&mut st_crus, r_crus);
        assert_eq!(st_crus.actors[1].hp, 105, "Crusader T4 aura must suppress Necro Surge +8 -> +5 (100 -> 105)");
        on_actor_turn_start(&mut st_crus, 1);
        assert_eq!(st_crus.actors[1].hp, 119, "Crusader T4 aura must suppress Minion HP regen +22 -> +14 (105 -> 119)");
        assert_eq!(st_crus.actors[1].head_arm, 109, "Crusader T4 aura must suppress Minion Head Armor regen +14 -> +9");
        assert_eq!(st_crus.actors[1].body_arm, 109, "Crusader T4 aura must suppress Minion Body Armor regen +14 -> +9");

        // Killing the High Priest immediately restores full unsuppressed +22 HP / +14 Armor regen!
        st_crus.actors[2].hp = 0;
        st_crus.actors[2].flags &= !FL_ALIVE;
        assert!(!st_crus.is_suppressed_by_crusader_t4_aura(1));
        on_actor_turn_start(&mut st_crus, 1);
        assert_eq!(st_crus.actors[1].hp, 141, "After High Priest dies, full +22 HP regen restores (119 -> 141)");
        assert_eq!(st_crus.actors[1].head_arm, 123, "After High Priest dies, full +14 Head Armor regen restores");
        assert_eq!(st_crus.actors[1].body_arm, 123, "After High Priest dies, full +14 Body Armor regen restores");
    }

    // 3. Static Squirrel anti-regression guards for Round 9 fixes (`getFreeUses` inheritance `in` trap, `defBad`, `crusAuraR`).
    let micro_src = read_micro_rollout_family(std::path::Path::new("../../rules/perks"));
    assert!(!micro_src.contains("\"getFreeUses\" in "), "micro_rollout.nut must NEVER use `\"getFreeUses\" in` (always false on inherited method!)");
    assert!(micro_src.contains("\\\"defBad\\\":"), "micro_rollout.nut must emit defBad for majority rough/snow maps");
    assert!(micro_src.contains("\\\"crusAuraR\\\":"), "micro_rollout.nut must emit crusAuraR for Crusader T4 aura");
    let front_src = read_frontline_family(std::path::Path::new("../../rules/perks"));
    assert!(!front_src.contains("\"getFreeUses\" in "), "bgp_autopilot_frontline.nut must NEVER use `\"getFreeUses\" in`");
    let pale_ap_src = std::fs::read_to_string("../../integration/pale_sovereign/pale_sovereign/autopilot.nut")
        .expect("read pale_sovereign/autopilot.nut");
    assert!(!pale_ap_src.contains("\"getFreeUses\" in "), "pale_sovereign/autopilot.nut must NEVER use `\"getFreeUses\" in`");
}

#[test]
fn test_round9b_110_111_sort_behaviors_lock_and_consecrated_crusader_corpse() {
    // 1. Static Squirrel contract (#110): `sortBehaviors` zeroes non-BGP_Frontline behaviors whenever
    //    `fl.m.IsPlanBAtomic && fl.getScore() > 0` so BB's weighted-random `pickBehavior()` cannot pre-empt
    //    validated Plan B atomic commands; and `hasFreeUseLeft` must not use inherited-method `in` check.
    let micro_src = read_micro_rollout_family(std::path::Path::new("../../rules/perks"));
    assert!(micro_src.contains("q.sortBehaviors = @(__original)"), "micro_rollout.nut must hook agent.sortBehaviors");
    assert!(micro_src.contains("fl.m.IsPlanBAtomic && fl.getScore() > 0"), "sortBehaviors must lock validated Plan B atomic commands");
    assert!(micro_src.contains("\\\"isCrus\\\":true"), "micro_rollout.nut must serialize isCrus for Crusader units");
    let front_src = read_frontline_family(std::path::Path::new("../../rules/perks"));
    assert!(
        front_src.contains("function onEvaluate( _entity )\r\n    {\r\n        this.m.IsPlanBAtomic = false;")
            || front_src.contains("function onEvaluate( _entity )\n    {\n        this.m.IsPlanBAtomic = false;"),
        "bgp_autopilot_frontline.nut must reset IsPlanBAtomic at top of onEvaluate"
    );
    let pale_ap_src = std::fs::read_to_string("../../integration/pale_sovereign/pale_sovereign/autopilot.nut")
        .expect("read pale_sovereign/autopilot.nut");
    assert!(!pale_ap_src.contains("\"hasFreeUseLeft\" in "), "pale_sovereign/autopilot.nut must NEVER use `\"hasFreeUseLeft\" in`");

    // 2. Live JSON + Rollout parity (#111): killing an `isCrus` actor drops a consecrated corpse that stays
    //    CORPSE_PRESENT for Corpse Explosion, while carrying CORPSE_RFLAG_UNRAISABLE to block BOTH player
    //    `bgp_necro_raise` AND enemy `ESUB_RAISE_UNDEAD`.
    let raw = serde_json::json!({
        "w": 16,
        "h": 16,
        "round": 2,
        "rootId": 100,
        "tiles": [],
        "actors": [
            {
                "id": 100, "side": 0, "x": 5, "y": 5,
                "hp": 85, "hpMax": 85, "ap": 9, "apMax": 9, "fat": 0, "fatMax": 100,
                "msk": 60, "rsk": 40, "mdef": 15, "rdef": 15, "brav": 90,
                "isChief": true, "canBgpRaise": true, "canCE": true,
                "will": 80, "rAp": 2, "rFat": 11, "rRng": 99,
                "skSlots": [
                    ["actives.bgp_necro_raise", 2, 11, 1, 99, 0, 8, 100, 0, 0, 0],
                    ["actives.bgp_corpse_explosion", 3, 9, 1, 99, 0, 8, 100, 0, 0, 0]
                ]
            },
            {
                "id": 200, "side": 1, "x": 6, "y": 5,
                "hp": 10, "hpMax": 110, "bArm": 150, "bArmMax": 150, "hArm": 120, "hArmMax": 120,
                "ap": 9, "apMax": 9, "fat": 0, "fatMax": 100,
                "msk": 75, "rsk": 40, "mdef": 15, "rdef": 10, "brav": 80,
                "isCrus": true
            },
            {
                "id": 201, "side": 1, "x": 7, "y": 5,
                "hp": 100, "hpMax": 100, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                "ap": 9, "apMax": 9, "fat": 0, "fatMax": 100,
                "msk": 65, "rsk": 40, "mdef": 10, "rdef": 10, "brav": 70,
                "isCrus": true
            },
            {
                "id": 202, "side": 1, "x": 8, "y": 5,
                "hp": 60, "hpMax": 60, "ap": 9, "apMax": 9, "fat": 0, "fatMax": 100,
                "msk": 40, "rsk": 40, "mdef": 5, "rdef": 5, "brav": 60,
                "skSlots": [["actives.raise_undead", 3, 10, 1, 9, 0, 8, 100, 0, 0, 0]]
            }
        ]
    });
    let (b_raw, r_uid, _) = parse_live_public_value_with_skill_maps(&raw, 9110).expect("parse consecrated crusader state");
    let mut b = Box::new(b_raw);
    assert_eq!(r_uid, 0);
    assert_ne!(b.actors[1].effects2 & EFF2_CONSECRATED_CORPSE, 0, "isCrus actor must carry EFF2_CONSECRATED_CORPSE");
    let crus_tile = b.actors[1].tile as usize;
    b.actors[1].hp = 0;
    on_actor_killed(&mut b, Some(0), 1, false);
    assert_ne!(b.corpse_tile[crus_tile] & CORPSE_PRESENT, 0, "Dead Crusader must leave a physical corpse");
    assert_ne!(
        b.corpse_raise_info(crus_tile).0 & CORPSE_RFLAG_UNRAISABLE,
        0,
        "Dead Crusader corpse in rollout must be marked CORPSE_RFLAG_UNRAISABLE"
    );

    // Player Mentor must NOT see mentor_raise (kind=25) on the consecrated corpse, and direct execution must fail,
    // while mentor_ce (kind=26) MUST remain legal and detonate the corpse against adjacent Crusader 201!
    let cands = generate_candidates_unpruned_rs(&b, 0);
    assert!(
        !cands.iter().any(|c| c.kind == 25 && c.dest_tile == crus_tile as i16),
        "Player bgp_necro_raise must NOT target consecrated Crusader corpse"
    );
    assert!(
        !execute_raise_undead_skill(&mut b, 0, crus_tile as i16, true),
        "Direct execute_raise_undead_skill must reject consecrated Crusader corpse"
    );
    assert!(
        cands.iter().any(|c| c.kind == 26 && c.dest_tile == crus_tile as i16),
        "Player bgp_corpse_explosion MUST still be able to target consecrated Crusader corpse"
    );

    // Enemy Necromancer (actor 3) must NOT generate ESUB_RAISE_UNDEAD on the consecrated Crusader corpse!
    let (ebc_cands, n_ebc) = crate::enemy_bc::generate_enemy_bc_cands(&b, 3);
    assert!(
        !ebc_cands[..n_ebc].iter().any(|c| c.sub_op == crate::enemy_bc::ESUB_RAISE_UNDEAD && c.aux_tile == crus_tile as i16),
        "Enemy Necromancer ESUB_RAISE_UNDEAD must NOT target consecrated Crusader corpse"
    );

    // Executing Corpse Explosion on the consecrated Crusader corpse consumes it and damages adjacent Crusader 201.
    let hp_201_before = b.actors[2].hp;
    let arm_201_before = b.actors[2].body_arm;
    assert!(execute_corpse_explosion_skill(&mut b, 0, crus_tile as i16), "Corpse Explosion must succeed on consecrated corpse");
    assert_eq!(b.corpse_tile[crus_tile] & CORPSE_PRESENT, 0, "Corpse Explosion must consume consecrated corpse");
    assert!(
        b.actors[2].hp < hp_201_before || b.actors[2].body_arm < arm_201_before,
        "Corpse Explosion on consecrated corpse must deal blast damage to adjacent enemy"
    );
}

#[test]
fn test_g885_snapshot_optional_drift_fields_and_legacy_invariance() {
    let mut tiles = Vec::new();
    for x in 0..8 {
        for y in 0..8 {
            let dirs: [(i32, i32); 6] = if x % 2 == 0 {
                [(0, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0)]
            } else {
                [(0, 1), (1, 1), (1, 0), (0, -1), (-1, 0), (-1, 1)]
            };
            let nbs: Vec<[i32; 2]> = dirs.iter().map(|(dx, dy)| [x + dx, y + dy]).collect();
            tiles.push(serde_json::json!([x, y, 0, 0, 0, 0, 0, nbs, 0]));
        }
    }
    let mk_snap = |with_new: bool| -> serde_json::Value {
        let mut skel = serde_json::json!({
            "id": 0, "side": "P", "cls": "skeleton_heavy", "x": 2, "y": 3,
            "hp": 60, "hpMax": 60, "fat": 0, "fatMax": 95, "fatRec": 15, "ap": 9, "apMax": 9,
            "morale": 3, "vision": 7, "flags": ["undead", "skeleton"], "perks": [], "effects": [],
            "props": {"msk": 75, "rsk": 30, "mdef": 20, "rdef": 10, "brav": 90, "init": 95},
            "baseProps": {"msk": 75, "rsk": 30, "mdef": 20, "rdef": 10, "brav": 90, "init": 95},
            "items": {}, "skills": []
        });
        let mut hp_crus = serde_json::json!({
            "id": 1, "side": "E", "cls": "pale_crusader_high_priest", "x": 4, "y": 3,
            "hp": 142, "hpMax": 142, "fat": 0, "fatMax": 120, "fatRec": 15, "ap": 9, "apMax": 9,
            "morale": 3, "vision": 7, "flags": ["human"], "perks": [], "effects": [],
            "props": {"msk": 80, "rsk": 40, "mdef": 20, "rdef": 10, "brav": 100, "init": 100},
            "baseProps": {"msk": 80, "rsk": 40, "mdef": 20, "rdef": 10, "brav": 100, "init": 100},
            "items": {}, "skills": []
        });
        let mut oath = serde_json::json!({
            "id": 2, "side": "E", "cls": "pale_crusader_oathbringer", "x": 4, "y": 4,
            "hp": 147, "hpMax": 147, "fat": 0, "fatMax": 120, "fatRec": 15, "ap": 9, "apMax": 9,
            "morale": 3, "vision": 7, "flags": ["human"], "perks": [], "effects": [],
            "props": {"msk": 90, "rsk": 40, "mdef": 26, "rdef": 9, "brav": 140, "init": 110},
            "baseProps": {"msk": 90, "rsk": 40, "mdef": 26, "rdef": 9, "brav": 140, "init": 110},
            "items": {}, "skills": []
        });
        if with_new {
            skel["usesFat"] = serde_json::json!(true);
            hp_crus["crusAuraR"] = serde_json::json!(6);
            oath["isCrus"] = serde_json::json!(true);
        }
        let mut root = serde_json::json!({
            "map": {"width": 8, "height": 8, "isNight": false, "tiles": tiles},
            "oath": 1,
            "actors": [skel, hp_crus, oath]
        });
        if with_new {
            root["freeSkel"] = serde_json::json!(1);
            root["freeZomb"] = serde_json::json!(1);
        }
        root
    };
    let legacy = parse_snapshot_json(&mk_snap(false).to_string(), 8851).expect("legacy parse");
    assert!(!legacy.actors[0].uses_fatigue(), "legacy undead snapshot without usesFat stays fatigue-exempt");
    assert_eq!(legacy.actors[1].crusader_t4_aura_radius, 0);
    assert_eq!(legacy.actors[2].effects2 & EFF2_CONSECRATED_CORPSE, 0);

    let g885 = parse_snapshot_json(&mk_snap(true).to_string(), 8851).expect("g885 parse");
    assert!(g885.actors[0].uses_fatigue(), "g885 undead snapshot with usesFat=true must consume fatigue");
    assert_eq!(g885.actors[1].crusader_t4_aura_radius, 6);
    assert_ne!(g885.actors[1].effects2 & EFF2_CONSECRATED_CORPSE, 0);
    assert_ne!(g885.actors[2].effects2 & EFF2_CONSECRATED_CORPSE, 0);
    assert!(g885.is_suppressed_by_crusader_t4_aura(0), "undead within 6 hexes of High Priest must be heal-suppressed");
    assert_eq!(g885.skel_free, 1);
    assert_eq!(g885.zombie_free, 1);
}

#[test]
#[ignore = "heavy throughput/full-battle benchmark; run with cargo test --release -- --ignored"]
fn test_g885_mirror_arena_session_two_instance_lockstep() {
    // Verify two independent MirrorArenaSession instances stay bit-for-bit synchronized across a full battle
    // and match `run_head_to_head_mirror_rs` result.
    let _ebc_guard = crate::enemy_bc::lock_ebc_for_test();
    let mut tiles = Vec::new();
    for x in 0..14 {
        for y in 0..10 {
            let dirs: [(i32, i32); 6] = if x % 2 == 0 {
                [(0, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0)]
            } else {
                [(0, 1), (1, 1), (1, 0), (0, -1), (-1, 0), (-1, 1)]
            };
            let nbs: Vec<[i32; 2]> = dirs.iter().map(|(dx, dy)| [x + dx, y + dy]).collect();
            tiles.push(serde_json::json!([x, y, 0, 0, 0, 0, 0, nbs, 0]));
        }
    }
    let mk_bro = |id: i32, side: &str, x: i32, y: i32| {
        serde_json::json!({
            "id": id, "side": side, "cls": "player", "x": x, "y": y,
            "hp": 80, "hpMax": 80, "fat": 0, "fatMax": 110, "fatRec": 15, "ap": 9, "apMax": 9,
            "morale": 3, "vision": 7, "flags": ["human"], "perks": ["perk.battle_forged"], "effects": [],
            "props": {"msk": 78, "rsk": 35, "mdef": 18, "rdef": 8, "brav": 65, "init": 102, "dmgMin": 40, "dmgMax": 55},
            "baseProps": {"msk": 78, "rsk": 35, "mdef": 18, "rdef": 8, "brav": 65, "init": 102},
            "items": {
                "body": {"cond": 160, "condMax": 160, "stamMod": -16},
                "head": {"cond": 140, "condMax": 140, "stamMod": -8},
                "main": {"id": "weapon.noble_sword", "dmgMin": 45, "dmgMax": 50, "armMult": 0.85, "dirMult": 0.20, "wepTypes": ["Sword"]}
            },
            "skills": [{"id": "actives.slash", "ap": 4, "fat": 10, "minR": 1, "maxR": 1, "isAtk": true, "isAoE": false, "isRanged": false}]
        })
    };
    let snap = serde_json::json!({
        "map": {"width": 14, "height": 10, "isNight": false, "tiles": tiles},
        "is_mirror": true,
        "actors": [
            mk_bro(0, "P", 4, 4), mk_bro(1, "P", 4, 5),
            mk_bro(2, "E", 9, 4), mk_bro(3, "E", 9, 5)
        ]
    }).to_string();

    let mut cfg = crate::plan_b_eval::BattleEvalConfig::default();
    cfg.arm = "plana".to_string();
    cfg.max_rounds = 18;
    let mut s_a = crate::plan_b_eval::MirrorArenaSession::new(&snap, 88502, 18).expect("sess A");
    let mut s_b = crate::plan_b_eval::MirrorArenaSession::new(&snap, 88502, 18).expect("sess B");
    assert_eq!(s_a.status().state_hash, s_b.status().state_hash);
    let mut steps = 0usize;
    while !s_a.status().done {
        let st = s_a.status();
        let dec = if st.acting_side == 0 {
            s_a.decide_current_step(&cfg).expect("dec A")
        } else {
            s_b.decide_current_step(&cfg).expect("dec B")
        };
        let st_a = s_a.apply_current_step(&dec).expect("apply A");
        let st_b = s_b.apply_current_step(&dec).expect("apply B");
        assert_eq!(st_a.state_hash, st_b.state_hash, "Lockstep state hash diverged at step {}", steps);
        assert_eq!(st_a.done, st_b.done);
        steps += 1;
        assert!(steps < 2000, "infinite loop guard");
    }
    assert!(steps > 4);
    let res_sess = s_a.finish_result();
    let res_h2h = crate::plan_b_eval::run_head_to_head_mirror_rs(&snap, 88502, &cfg, &cfg, true).expect("h2h");
    assert_eq!(res_sess["won"].as_f64().unwrap(), res_h2h.won);
    assert_eq!(res_sess["rounds"].as_u64().unwrap(), res_h2h.rounds as u64);
    assert_eq!(res_sess["p_alive"].as_u64().unwrap(), res_h2h.p_alive as u64);
    assert_eq!(res_sess["e_alive"].as_u64().unwrap(), res_h2h.e_alive as u64);
}

fn assert_f32_slice_bit_exact(a: &[f32], b: &[f32], label: &str) {
    assert_eq!(a.len(), b.len(), "{label}: length mismatch ({} vs {})", a.len(), b.len());
    for (i, (&x, &y)) in a.iter().zip(b.iter()).enumerate() {
        assert_eq!(
            x.to_bits(),
            y.to_bits(),
            "{label}[{i}]: bit mismatch ({x} [0x{:08x}] vs {y} [0x{:08x}])",
            x.to_bits(),
            y.to_bits()
        );
    }
}

fn build_g885_item1_test_battle(seed: u64, with_fog_and_corpses: bool, is_night: bool) -> FlatBattleState {
    let mut b = crate::procgen::generate_procedural_battle(seed, 2, 0, if with_fog_and_corpses { 2 } else { 0 });
    std::sync::Arc::make_mut(&mut b.map).is_night = is_night;
    // Start a round so turn_queue is populated
    crate::combat::start_new_round(&mut b);
    if with_fog_and_corpses {
        // Place visible corpse near Side-0 actor 0 and hidden corpses far away (including tile index >= 512!)
        let mut s0_tile = 0usize;
        for i in 0..b.n_actors {
            if b.actors[i].alive() && b.actors[i].side == 0 && b.actors[i].tile >= 0 {
                s0_tile = b.actors[i].tile as usize;
                break;
            }
        }
        // Visible corpse adjacent to Side 0
        for &nb in &b.map.neighbors[s0_tile] {
            if nb >= 0 && b.map.static_blocked[nb as usize] == 0 {
                let nu = nb as usize;
                b.corpse_tile[nu] = CORPSE_PRESENT | CORPSE_SELF_RES | CORPSE_HIGH_WEP;
                b.corpse_max_hp[nu] = 140;
                b.corpse_armor[nu] = 210;
                break;
            }
        }
        // Hidden corpse at a far tile outside Side-0 vision
        let n_tiles = b.map.n_tiles.min(MAX_TILES);
        for t in (0..n_tiles).rev() {
            if b.map.static_blocked[t] == 0 && b.occ_actor[t] < 0 {
                let mut far_from_all = true;
                for ai in 0..b.n_actors {
                    if b.actors[ai].alive() && b.actors[ai].side == 0 && b.actors[ai].tile >= 0 {
                        if b.map.tile_dist(b.actors[ai].tile, t as i16) <= b.actors[ai].effective_vision() + 4 {
                            far_from_all = false;
                            break;
                        }
                    }
                }
                if far_from_all {
                    b.corpse_tile[t] = CORPSE_PRESENT | CORPSE_SELF_RES | CORPSE_GUARD;
                    b.corpse_max_hp[t] = 185;
                    b.corpse_armor[t] = 260;
                    break;
                }
            }
        }
        // Force at least two Side-1 actors into Fog-of-War & give visible enemy PERK_LONE_WOLF
        let mut far_tiles: Vec<usize> = Vec::new();
        for t in (0..n_tiles).rev() {
            if b.map.static_blocked[t] == 0 && b.occ_actor[t] < 0 {
                let mut far_from_all = true;
                for ai in 0..b.n_actors {
                    if b.actors[ai].alive() && b.actors[ai].side == 0 && b.actors[ai].tile >= 0 {
                        if b.map.tile_dist(b.actors[ai].tile, t as i16) <= b.actors[ai].effective_vision() + 5 {
                            far_from_all = false;
                            break;
                        }
                    }
                }
                if far_from_all {
                    far_tiles.push(t);
                    if far_tiles.len() >= 3 {
                        break;
                    }
                }
            }
        }
        let mut hidden_placed = 0usize;
        for ei in 0..b.n_actors {
            if b.actors[ei].alive() && b.actors[ei].side == 1 && !b.actors[ei].non_combatant() && b.actors[ei].tile >= 0 {
                if hidden_placed < far_tiles.len().min(2) {
                    let old_t = b.actors[ei].tile as usize;
                    let new_t = far_tiles[hidden_placed];
                    if b.occ_actor[old_t] == ei as i16 {
                        b.occ_actor[old_t] = -1;
                    }
                    b.actors[ei].tile = new_t as i16;
                    b.actors[ei].flags2 &= !FL2_PUBLIC_VIS_ROUND;
                    b.occ_actor[new_t] = ei as i16;
                    hidden_placed += 1;
                } else {
                    // Make visible enemies carry Lone Wolf + place one adjacent to verify LW parity
                    b.actors[ei].perks |= PERK_LONE_WOLF;
                }
            }
        }
    }
    b
}

#[test]
fn test_g885_item1_public_view_features_bit_exact_vs_legacy_clone() {
    let cases = [
        (885101u64, true, false, false),
        (885102u64, true, true, false),
        (885103u64, false, false, false),
        (885104u64, true, false, true), // empty turn queue fallback
        (885105u64, false, true, true),
    ];
    for &(seed, with_fog, is_night, clear_tq) in &cases {
        let mut st = build_g885_item1_test_battle(seed, with_fog, is_night);
        if clear_tq {
            st.tq_head = 0;
            st.tq_tail = 0;
            st.active_uid = -1;
        }
        // Pick a living Side-0 root actor
        let root_uid = (0..st.n_actors)
            .find(|&i| st.actors[i].alive() && !st.actors[i].non_combatant() && st.actors[i].side == 0 && st.actors[i].tile >= 0)
            .expect("living Side-0 root");
        // Also test squad_focus_uid pointing at a Side-1 actor (both visible and hidden across seeds)
        if let Some(ei) = (0..st.n_actors).find(|&i| st.actors[i].alive() && st.actors[i].side == 1) {
            st.squad_focus_uid = ei as i16;
        }

        let view = PublicBoardView::from_state(&st);
        let pub_legacy = st.clone_public_belief(0, false);

        // 1. Focus blackboard & turn order bit-exact
        assert_eq!(view.focus_targets, pub_legacy.focus_targets, "seed={seed}: focus_targets mismatch");
        let tr_view = compute_public_turn_order_rel_view(&view);
        let tr_leg = compute_public_turn_order_rel(&pub_legacy);
        assert_f32_slice_bit_exact(&tr_view, &tr_leg, &format!("seed={seed} turn_order_rel"));

        // 2. g_open & phase_eb bit-exact
        assert_eq!(
            compute_g_open_from_view(&view, 0).to_bits(),
            compute_g_open_from_state(&pub_legacy, 0).to_bits(),
            "seed={seed}: g_open mismatch"
        );
        assert_eq!(
            crate::plan_b_eval::effective_phase_eb_g_open_view(&view, root_uid).to_bits(),
            crate::plan_b_eval::effective_phase_eb_g_open(&pub_legacy, root_uid).to_bits(),
            "seed={seed}: phase_eb_g_open mismatch"
        );

        // 3. CompactBoardState bit-exact (`ent`, `geom`, `los_u64`, `glob`)
        let (cb_view, _) = extract_compact_board_cached(&st, None);
        let (cb_leg, _) = extract_compact_board_legacy_clone(&st, None);
        assert_eq!(cb_view.n_ent, cb_leg.n_ent, "seed={seed}: compact n_ent");
        assert_f32_slice_bit_exact(&cb_view.ent, &cb_leg.ent, &format!("seed={seed} compact.ent"));
        assert_eq!(cb_view.geom, cb_leg.geom, "seed={seed}: compact.geom");
        assert_eq!(cb_view.los_u64, cb_leg.los_u64, "seed={seed}: compact.los_u64");
        assert_f32_slice_bit_exact(&cb_view.glob, &cb_leg.glob, &format!("seed={seed} compact.glob"));

        // 4. Full GraphSample bit-exact (`ent_feats`, `pair_feats`, `cand_feats`, `global_feats`)
        let g_view = extract_public_graph_with_cands(&st, root_uid, None, false);
        let g_leg = extract_public_graph_legacy_clone(&st, root_uid, None, false);
        assert_eq!(g_view.n_valid_ent, g_leg.n_valid_ent, "seed={seed}: graph n_valid_ent");
        assert_eq!(g_view.n_valid_cands, g_leg.n_valid_cands, "seed={seed}: graph n_valid_cands");
        assert_f32_slice_bit_exact(&g_view.ent_feats, &g_leg.ent_feats, &format!("seed={seed} graph.ent"));
        assert_f32_slice_bit_exact(&g_view.pair_feats, &g_leg.pair_feats, &format!("seed={seed} graph.pair"));
        assert_f32_slice_bit_exact(&g_view.cand_feats, &g_leg.cand_feats, &format!("seed={seed} graph.cand"));
        assert_f32_slice_bit_exact(&g_view.global_feats, &g_leg.global_feats, &format!("seed={seed} graph.glob"));

        // 5. Fast candidate metadata extraction bit-exact
        let (mc_v, mf_v, mn_v) = extract_public_cands_meta_view(&view, root_uid, None, false);
        let (mc_l, mf_l, mn_l, _) = extract_public_cands_meta_only(&st, root_uid, None, false);
        assert_eq!(mn_v, mn_l, "seed={seed}: meta n_valid");
        assert_eq!(mc_v.len(), mc_l.len(), "seed={seed}: meta cands len");
        assert_f32_slice_bit_exact(&mf_v, &mf_l, &format!("seed={seed} meta.cand_feats"));
    }
}

#[test]
fn test_g885_item1_public_view_candidates_exact_vs_legacy_clone() {
    for &seed in &[885201u64, 885202, 885203, 885204] {
        let with_fog = (seed % 2) == 1;
        let is_night = (seed % 3) == 0;
        let st = build_g885_item1_test_battle(seed, with_fog, is_night);
        let view = PublicBoardView::from_state(&st);
        let pub_leg = st.clone_public_belief(0, false);

        for uid in 0..st.n_actors {
            let a = &st.actors[uid];
            if !a.alive() || a.non_combatant() || a.side != 0 || a.tile < 0 {
                continue;
            }
            let c_state = view.as_public_state_for_cands();
            let cands_v = generate_candidates_rs(c_state.as_ref(), uid, MAX_NN_CANDS);
            let cands_l = generate_candidates_rs(&pub_leg, uid, MAX_NN_CANDS);
            assert_eq!(cands_v.len(), cands_l.len(), "seed={seed} uid={uid}: candidate count mismatch");
            for (ci, (cv, cl)) in cands_v.iter().zip(cands_l.iter()).enumerate() {
                assert_eq!(
                    (cv.kind, cv.slot_idx, cv.dest_tile, cv.target_uid, cv.prio_q),
                    (cl.kind, cl.slot_idx, cl.dest_tile, cl.target_uid, cl.prio_q),
                    "seed={seed} uid={uid} cand[{ci}]: action mismatch"
                );
            }
            let (_, cf_v, nv_v) = extract_public_cands_meta_view(&view, uid, Some(&cands_v), false);
            let (_, cf_l, nv_l) = extract_public_cands_meta_from_public(&pub_leg, uid, Some(&cands_l), false);
            assert_eq!(nv_v, nv_l);
            assert_f32_slice_bit_exact(&cf_v, &cf_l, &format!("seed={seed} uid={uid} cands_meta"));
        }
    }
}

#[test]
fn test_g885_item1_public_view_fow_perturbation_invariance() {
    let base = build_g885_item1_test_battle(885301, true, true);
    let view0 = PublicBoardView::from_state(&base);
    assert!(
        view0.stripped_enemy_mask != 0 && !view0.all_public,
        "test setup must include fog-hidden enemies (stripped_enemy_mask={:#x})",
        view0.stripped_enemy_mask
    );
    let hidden_enemies: Vec<usize> = (0..base.n_actors)
        .filter(|&i| view0.is_stripped_enemy(i))
        .collect();
    assert!(!hidden_enemies.is_empty(), "need >=1 fog-hidden enemy");
    // Verify hidden corpse exists outside Side-0 vision
    let hidden_corpse_tile = (0..base.map.n_tiles.min(MAX_TILES))
        .rev()
        .find(|&t| base.corpse_tile[t] != 0 && view0.corpse_tile_at(t) == 0)
        .expect("test setup must include a fog-hidden corpse");

    let root_uid = (0..base.n_actors)
        .find(|&i| base.actors[i].alive() && !base.actors[i].non_combatant() && base.actors[i].side == 0 && base.actors[i].tile >= 0)
        .expect("living Side-0 root");

    let (cb0, _) = extract_compact_board_cached(&base, None);
    let g0 = extract_public_graph_with_cands(&base, root_uid, None, false);
    let (mc0, mf0, mn0) = extract_public_cands_meta_view(&view0, root_uid, None, false);
    let tr0 = compute_public_turn_order_rel_view(&view0);
    let go0 = compute_g_open_from_view(&view0, 0);

    // Aggressively perturb EVERY hidden enemy stat, perk, effect, flags, squad_focus_uid, and hidden corpse!
    let mut pert = base.fast_clone(885302);
    for &he in &hidden_enemies {
        pert.actors[he].hp = 13;
        pert.actors[he].hp_max = 999;
        pert.actors[he].body_arm = 400;
        pert.actors[he].head_arm = 350;
        pert.actors[he].msk = 145;
        pert.actors[he].rsk = 120;
        pert.actors[he].mdef = 75;
        pert.actors[he].rdef = 65;
        pert.actors[he].init = 220;
        pert.actors[he].dmg_min = 120;
        pert.actors[he].dmg_max = 180;
        pert.actors[he].perks |= PERK_LONE_WOLF | PERK_BATTLE_FORGED | PERK_BERSERK;
        pert.actors[he].effects |= EFF_CHAMPION | EFF_SHIELDWALL | EFF_RIPOSTE;
        pert.actors[he].flags |= FL_HVT_CASTER | FL_HVT_ELITE | FL_IS_2H;
        pert.actors[he].flags2 |= FL2_HAS_CHARGE | FL2_IS_ORC_BERSERKER;
        pert.actors[he].morale = MORALE_CONFIDENT;
        pert.actors[he].ap = 9;
    }
    // Point squad_focus_uid at a hidden enemy — must NOT leak into focus_targets!
    pert.squad_focus_uid = hidden_enemies[0] as i16;
    // Mutate hidden corpse at tile >= 512 (flags, HP, armor) — must NOT leak!
    pert.corpse_tile[hidden_corpse_tile] = CORPSE_PRESENT | CORPSE_SELF_RES | CORPSE_HIGH_WEP | CORPSE_PALE_SHOT;
    pert.corpse_max_hp[hidden_corpse_tile] = 450;
    pert.corpse_armor[hidden_corpse_tile] = 600;
    // Also spawn a brand-new hidden corpse on another far tile if free
    if let Some(extra_ct) = (0..pert.map.n_tiles.min(MAX_TILES)).rev().find(|&t| {
        t != hidden_corpse_tile
            && pert.corpse_tile[t] == 0
            && pert.map.static_blocked[t] == 0
            && (0..pert.n_actors).all(|ai| {
                !(pert.actors[ai].alive() && pert.actors[ai].side == 0 && pert.actors[ai].tile >= 0)
                    || pert.map.tile_dist(pert.actors[ai].tile, t as i16) > pert.actors[ai].effective_vision() + 4
            })
    }) {
        pert.corpse_tile[extra_ct] = CORPSE_PRESENT | CORPSE_SOULBIND;
        pert.corpse_max_hp[extra_ct] = 300;
        pert.corpse_armor[extra_ct] = 400;
    }

    let view1 = PublicBoardView::from_state(&pert);
    assert_eq!(view0.stripped_enemy_mask, view1.stripped_enemy_mask, "hidden enemy mask changed");
    assert_eq!(view0.vis_corpse_bits, view1.vis_corpse_bits, "visible corpse bitmap leaked hidden corpse");
    assert_eq!(view0.focus_targets, view1.focus_targets, "hidden squad_focus_uid leaked into focus_targets");

    let (cb1, _) = extract_compact_board_cached(&pert, None);
    let g1 = extract_public_graph_with_cands(&pert, root_uid, None, false);
    let (mc1, mf1, mn1) = extract_public_cands_meta_view(&view1, root_uid, None, false);
    let tr1 = compute_public_turn_order_rel_view(&view1);
    let go1 = compute_g_open_from_view(&view1, 0);

    assert_eq!(cb0.n_ent, cb1.n_ent);
    assert_f32_slice_bit_exact(&cb0.ent, &cb1.ent, "fow_pert compact.ent");
    assert_eq!(cb0.geom, cb1.geom, "fow_pert compact.geom");
    assert_eq!(cb0.los_u64, cb1.los_u64, "fow_pert compact.los_u64");
    assert_f32_slice_bit_exact(&cb0.glob, &cb1.glob, "fow_pert compact.glob");
    assert_f32_slice_bit_exact(&g0.ent_feats, &g1.ent_feats, "fow_pert graph.ent");
    assert_f32_slice_bit_exact(&g0.pair_feats, &g1.pair_feats, "fow_pert graph.pair");
    assert_f32_slice_bit_exact(&g0.cand_feats, &g1.cand_feats, "fow_pert graph.cand");
    assert_f32_slice_bit_exact(&g0.global_feats, &g1.global_feats, "fow_pert graph.glob");
    assert_f32_slice_bit_exact(&tr0, &tr1, "fow_pert turn_order_rel");
    assert_eq!(go0.to_bits(), go1.to_bits(), "fow_pert g_open");
    assert_eq!(mn0, mn1, "fow_pert meta n_valid");
    assert_eq!(mc0.len(), mc1.len(), "fow_pert meta cands len");
    assert_f32_slice_bit_exact(&mf0, &mf1, "fow_pert meta cand_feats");
    for (ci, (c0, c1)) in g0.cands.iter().zip(g1.cands.iter()).enumerate() {
        assert_eq!(
            (c0.kind, c0.slot_idx, c0.dest_tile, c0.target_uid, c0.prio_q),
            (c1.kind, c1.slot_idx, c1.dest_tile, c1.target_uid, c1.prio_q),
            "fow_pert cand[{ci}] leaked hidden state"
        );
    }

    // Explicit 32x32 (1024-tile) map check: verify full 1024-bit `vis_corpse_bits` tracks visible corpses >= 512
    // with zero truncation while hiding fog corpses >= 512 identically to `clone_public_belief(0, false)`!
    let mut big_tiles = Vec::with_capacity(1024);
    for x in 0..32i32 {
        for y in 0..32i32 {
            let dirs = if (x & 1) == 0 {
                [(0, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0)]
            } else {
                [(0, 1), (1, 1), (1, 0), (0, -1), (-1, 0), (-1, 1)]
            };
            let nbs: Vec<[i32; 2]> = dirs.iter().map(|(dx, dy)| [x + dx, y + dy]).collect();
            big_tiles.push(serde_json::json!([x, y, 0, 0, 0, 0, 0, nbs, 0]));
        }
    }
    let big_snap = serde_json::json!({
        "map": {"width": 32, "height": 32, "isNight": false, "tiles": big_tiles},
        "actors": [
            {
                "id": 0, "side": "P", "cls": "player", "x": 22, "y": 16,
                "hp": 80, "hpMax": 80, "fat": 0, "fatMax": 110, "fatRec": 15, "ap": 9, "apMax": 9,
                "morale": 3, "vision": 6, "flags": ["human"], "perks": [], "effects": [],
                "props": {"msk": 75, "rsk": 30, "mdef": 15, "rdef": 5, "brav": 60, "init": 100, "dmgMin": 40, "dmgMax": 50},
                "baseProps": {"msk": 75, "rsk": 30, "mdef": 15, "rdef": 5, "brav": 60, "init": 100},
                "items": {"body": {"cond": 150, "condMax": 150}, "head": {"cond": 120, "condMax": 120}, "main": {"id": "weapon.noble_sword", "dmgMin": 45, "dmgMax": 50}},
                "skills": [{"id": "actives.slash", "ap": 4, "fat": 10, "minR": 1, "maxR": 1, "isAtk": true}]
            },
            {
                "id": 1, "side": "E", "cls": "zombie", "x": 24, "y": 16,
                "hp": 70, "hpMax": 70, "fat": 0, "fatMax": 100, "fatRec": 15, "ap": 9, "apMax": 9,
                "morale": 3, "vision": 7, "flags": ["undead", "zombie"], "perks": [], "effects": [],
                "props": {"msk": 55, "rsk": 0, "mdef": 0, "rdef": 0, "brav": 99, "init": 60, "dmgMin": 25, "dmgMax": 35},
                "baseProps": {"msk": 55, "rsk": 0, "mdef": 0, "rdef": 0, "brav": 99, "init": 60},
                "items": {"main": {"id": "weapon.hand_axe", "dmgMin": 25, "dmgMax": 35}},
                "skills": [{"id": "actives.chop", "ap": 4, "fat": 10, "minR": 1, "maxR": 1, "isAtk": true}]
            }
        ]
    }).to_string();
    let mut big_st = parse_snapshot_json(&big_snap, 885309).expect("32x32 snap");
    assert_eq!(big_st.map.n_tiles, 1024);
    let t_vis_hi = (23 * 32 + 16) as usize; // tile 752 (>= 512, distance 1 from Side-0 actor -> visible!)
    let t_hid_hi = (31 * 32 + 31) as usize; // tile 1023 (>= 512, far outside vision -> hidden!)
    big_st.corpse_tile[t_vis_hi] = CORPSE_PRESENT | CORPSE_SELF_RES | CORPSE_HIGH_WEP;
    big_st.corpse_max_hp[t_vis_hi] = 160;
    big_st.corpse_armor[t_vis_hi] = 220;
    big_st.corpse_tile[t_hid_hi] = CORPSE_PRESENT | CORPSE_SELF_RES | CORPSE_GUARD;
    big_st.corpse_max_hp[t_hid_hi] = 190;
    big_st.corpse_armor[t_hid_hi] = 240;

    let big_view = PublicBoardView::from_state(&big_st);
    assert_eq!(big_view.corpse_tile_at(t_vis_hi), big_st.corpse_tile[t_vis_hi], "visible corpse at tile 752 must NOT be truncated");
    assert_eq!(big_view.corpse_tile_at(t_hid_hi), 0, "hidden corpse at tile 1023 must be masked");
    assert_eq!(big_view.n_vis_corpses, 1);
    let (big_cb_v, _) = extract_compact_board_cached(&big_st, None);
    let (big_cb_l, _) = extract_compact_board_legacy_clone(&big_st, None);
    assert_f32_slice_bit_exact(&big_cb_v.ent, &big_cb_l.ent, "32x32 hi-index corpse compact.ent");
    assert_f32_slice_bit_exact(&big_cb_v.glob, &big_cb_l.glob, "32x32 hi-index corpse compact.glob");
}
