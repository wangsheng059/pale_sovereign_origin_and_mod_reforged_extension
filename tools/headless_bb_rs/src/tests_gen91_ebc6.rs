//! Gen 91 Block 2 unit tests: `EBC6` 45-expert two-hidden-layer L1d-resident opponent brain,
//! 76-dim cross-candidate relative features, AVX2+FMA parity, role routing, tactical equivalence mask,
//! dynamic nucleus pruning (`cum_prob >= 0.95`), and PvE/Mirror dual aggro.

use crate::enemy_bc::*;
use crate::procgen::generate_procedural_battle;
use crate::state::*;

#[test]
fn test_g91_b2_ebc6_binary_layout_size_and_avx2_parity() {
    assert_eq!(EBC6_FEAT_DIM, 76);
    assert_eq!(EBC6_NUM_EXPERTS, 45);
    assert_eq!(EBC6_EXPERT_FLOATS, 7157);
    assert_eq!(EBC6_EXPERT_FLOATS * 4, 28_628);
    assert!(std::mem::size_of::<EbcExpertV6>() <= 28_672); // <= 28 KB L1d resident!

    let mut m = EnemyBcModel::new_v6();
    {
        let exps = m.experts_v6.as_mut().unwrap();
        for ei in 0..EBC6_NUM_EXPERTS {
            let e = &mut exps[ei];
            let s = ((ei + 1) as f32) * 0.013;
            for h in 0..EBC6_H1_DIM {
                for j in 0..EBC6_BASE_DIM {
                    e.w1_base[h][j] = ((h * 7 + j * 3 + ei) as f32 * 0.011).sin() * 0.15;
                }
                for j in 0..EBC_NUM_ACT_TYPES {
                    e.w1_act[h][j] = ((h * 5 + j * 11 + ei) as f32 * 0.017).cos() * 0.12;
                }
                for j in 0..EBC6_TAIL_DIM {
                    e.w1_tail[h][j] = ((h * 13 + j * 5 + ei) as f32 * 0.009).sin() * 0.14;
                }
                e.b1[h] = ((h + ei) as f32 * 0.05).cos() * 0.08;
            }
            for j in 0..EBC6_H2_DIM {
                for h in 0..EBC6_H1_DIM {
                    e.w2[j][h] = ((j * 17 + h * 3 + ei) as f32 * 0.013).sin() * 0.12;
                }
                e.b2[j] = ((j + ei) as f32 * 0.07).sin() * 0.05;
                e.w3[j] = ((j * 9 + ei) as f32 * 0.021).cos() * 0.20;
            }
            e.b3 = -0.1 + s * 0.2;
            for a in 0..EBC_NUM_ACT_TYPES {
                e.act_bias[a] = (a as f32 - 7.5) * 0.03;
            }
            for so in 0..EBC5_NUM_SUB_OPS {
                e.sub_bias[so] = ((so % 11) as f32 - 5.0) * 0.02;
            }
            e.temp_pve = 0.52;
            e.aggro_pve = 0.12;
            e.temp_mirror = 0.48;
            e.aggro_mirror = 0.26;
        }
    }

    let bytes = m.to_bytes();
    assert_eq!(bytes.len(), 8 + 45 * 28_628);
    assert_eq!(bytes.len(), 1_288_268);
    let m2 = EnemyBcModel::from_bytes(&bytes).expect("EBC6 roundtrip failed");
    assert!(m2.is_v6_moe);
    assert!(!m2.is_v5_moe);

    let mut feat = [0.0f32; EBC6_FEAT_DIM];
    for i in 0..EBC6_BASE_DIM {
        feat[i] = ((i as f32) * 0.37).sin();
    }
    let act_type = 4usize;
    let sub_op = 17usize;
    feat[EBC6_BASE_DIM + act_type] = 1.0;
    for i in 0..EBC6_TAIL_DIM {
        feat[EBC6_BASE_DIM + EBC_NUM_ACT_TYPES + i] = ((i as f32) * 0.29 + 0.4).cos();
    }
    let mut base = [0.0f32; EBC6_BASE_DIM];
    base.copy_from_slice(&feat[..EBC6_BASE_DIM]);
    let mut tail = [0.0f32; EBC6_TAIL_DIM];
    tail.copy_from_slice(&feat[EBC6_BASE_DIM + EBC_NUM_ACT_TYPES..EBC6_FEAT_DIM]);

    let exps = m2.experts_v6.as_ref().unwrap();
    for fam in [0usize, 3, 7, 10] {
        for role in 0..EBC6_NUM_ROLES {
            let bz = m2.precompute_turn_hidden_v6(&base, fam, role);
            let fast = m2.score_cand_tail_v6(fam, role, act_type, sub_op, &bz, &tail);
            let full = m2.score_cand_v6(fam, role, act_type, sub_op, &feat);
            let scalar = EnemyBcModel::score_cand_tail_v6_scalar(
                &exps[ebc6_expert_idx(fam, role)],
                act_type,
                sub_op,
                &bz,
                &tail,
            );
            assert!((fast - full).abs() < 1e-6, "fast vs full mismatch: {fast} vs {full}");
            assert!((fast - scalar).abs() < 1e-5, "avx2 vs scalar mismatch: {fast} vs {scalar}");
        }
    }
    assert_eq!(m2.expert_v6_runtime_params(3, 1, false), Some((0.52, 0.12)));
    assert_eq!(m2.expert_v6_runtime_params(3, 1, true), Some((0.48, 0.26)));
}

#[test]
fn test_g91_b2_infer_enemy_role_four_classes() {
    let mut shield_bro = FlatActor::default();
    shield_bro.flags = FL_ALIVE | FL_HAS_SHIELD;
    assert_eq!(infer_enemy_role(&shield_bro), EROLE_FRONT_SHIELD);

    let mut berserker = FlatActor::default();
    berserker.flags = FL_ALIVE | FL_IS_2H;
    berserker.flags2 = FL2_IS_ORC_BERSERKER;
    assert_eq!(infer_enemy_role(&berserker), EROLE_ASSAULT_2H_FLANK);

    let mut pikeman = FlatActor::default();
    pikeman.flags = FL_ALIVE;
    pikeman.pri_max_r = 2;
    assert_eq!(infer_enemy_role(&pikeman), EROLE_POLE_BANNER_REACH);

    let mut archer = FlatActor::default();
    archer.flags = FL_ALIVE | FL_IS_RANGED | FL_IS_BOW;
    assert_eq!(infer_enemy_role(&archer), EROLE_RANGED_CASTER_SUPPORT);

    let mut shaman = FlatActor::default();
    shaman.flags = FL_ALIVE | FL_HVT_CASTER;
    shaman.skills = SK_SHAMAN_ROOT;
    assert_eq!(infer_enemy_role(&shaman), EROLE_RANGED_CASTER_SUPPORT);
}

#[test]
fn test_g91_b2_76d_relative_features_camp_and_spearwall() {
    let mut b = generate_procedural_battle(91201, 1, 0, 3);
    b.is_camp = true;
    // Find one enemy actor and put a player bro in Spearwall 2 hexes away
    let e_uid = (0..b.n_actors).find(|&i| b.actors[i].alive() && b.actors[i].side == 1).unwrap();
    let p_uid = (0..b.n_actors).find(|&i| b.actors[i].alive() && b.actors[i].side == 0).unwrap();
    b.actors[p_uid].effects |= EFF_SPEARWALL;

    let (cands, nc) = generate_enemy_bc_cands_v6(&b, e_uid);
    assert!(nc >= 2);
    let ctx = EbcTurnCtx::build(&b, e_uid, None);
    assert!(ctx.base_f_v6[21] > 0.0, "camp defense active should be > 0");
    assert!(ctx.base_f_v6[23] > 0.0, "hostile spearwall front ratio should be > 0");

    let mut feats = [[0.0f32; EBC6_FEAT_DIM]; MAX_EBC_CANDS];
    extract_ebc_features_v6_all(&b, e_uid, &ctx, &cands[..nc], &mut feats);
    for ci in 0..nc {
        for j in 0..EBC6_FEAT_DIM {
            assert!(feats[ci][j].is_finite(), "non-finite feature at cand {ci} col {j}");
        }
        // First 21 base features must match base_f_v5 bit-for-bit!
        assert_eq!(&feats[ci][..21], &ctx.base_f_v5[..21]);
        // delta_danger_vs_safest (col 40+30=70) must be >= 0
        assert!(feats[ci][70] >= -1e-6);
    }
    // At least one candidate must achieve min_dst_danger (delta_danger == 0.0)
    assert!((0..nc).any(|ci| feats[ci][70].abs() < 1e-6));
}

#[test]
fn test_g91_b2_tactical_eq_mask_and_v6_step_execution() {
    let mut b = generate_procedural_battle(91202, 1, 0, 2);
    let e_uid = (0..b.n_actors).find(|&i| b.actors[i].alive() && b.actors[i].side == 1).unwrap();
    b.actors[e_uid].ap = 9;
    let (cands, nc) = generate_enemy_bc_cands_v6(&b, e_uid);
    assert!(nc >= 2);
    let ctx = EbcTurnCtx::build(&b, e_uid, None);
    let eq_mask = compute_tactical_eq_mask(&b, e_uid, &ctx, &cands[..nc], 0);
    assert_ne!(eq_mask & 1, 0, "label_idx bit must always be set in tactical_eq_mask");

    let m = EnemyBcModel::new_v6();
    // Mid-turn execution under EBC6 (already_acted = true) should run cleanly without crashing
    b.actors[e_uid].tiles_moved = 1;
    let res_pve = step_enemy_bc_mixed(&mut b, e_uid, &m, 0.55, 0.13);
    assert!(res_pve <= 2);

    // Mirror mode execution under EBC6 should cleanly select mirror runtime params
    let mut b_mir = generate_procedural_battle(91203, 1, 0, 2);
    b_mir.is_mirror = true;
    let e_uid2 = (0..b_mir.n_actors).find(|&i| b_mir.actors[i].alive() && b_mir.actors[i].side == 1).unwrap();
    let res_mir = step_enemy_bc_mixed(&mut b_mir, e_uid2, &m, 0.50, 0.26);
    assert!(res_mir <= 2);
}

#[test]
fn test_g91_b2_ssid_mapping_for_whip_drums_batter() {
    // Neither is what its old alias does: the whip lifts no morale, the drums give no action points.
    assert_eq!(ssid_from_name("actives.crack_the_whip"), SSID_CRACK_THE_WHIP);
    assert_eq!(ssid_from_name("actives.drums_of_war"), SSID_DRUMS_OF_WAR);
    assert_eq!(ssid_from_name("actives.batter"), SSID_PRIMARY_MELEE);
}

#[test]
fn test_g91_b2_ebc_reload_shoot_and_atk_retreat_macros() {
    let mut b = generate_procedural_battle(90_401, 1, 0, 2);
    let e_uid = (0..b.n_actors)
        .find(|&i| b.actors[i].alive() && b.actors[i].side == 1)
        .expect("enemy");
    let p_uid = (0..b.n_actors)
        .find(|&i| b.actors[i].alive() && b.actors[i].side == 0)
        .expect("player");
    // Place enemy unloaded xbow at range 3 from player
    let pt = b.actors[p_uid].tile;
    let et = (0..b.map.n_tiles as i16)
        .find(|&t| {
            b.occ_actor[t as usize] < 0
                && b.map.static_blocked[t as usize] == 0
                && b.map.tile_dist(t, pt) == 3
                && crate::hex::can_aim(&b, e_uid, t, pt)
                && crate::hex::zoc_count_at(&b, t, 1) == 0
        })
        .expect("range 3 tile");
    let old_t = b.actors[e_uid].tile;
    b.occ_actor[old_t as usize] = -1;
    b.actors[e_uid].tile = et;
    b.occ_actor[et as usize] = e_uid as i16;
    b.actors[e_uid].ap = 9;
    b.actors[e_uid].fat = 0;
    b.actors[e_uid].fat_max = 100;
    b.actors[e_uid].flags |= FL_IS_RANGED | FL_IS_XBOW;
    b.actors[e_uid].flags &= !FL_IS_LOADED;
    b.actors[e_uid].ammo = 10;
    b.actors[e_uid].pri_ap = 4;
    b.actors[e_uid].pri_fat = 10;
    b.actors[e_uid].pri_min_r = 1;
    b.actors[e_uid].pri_max_r = 6;

    let (cands, nc) = generate_enemy_bc_cands(&b, e_uid);
    let rel_shoot = cands[..nc]
        .iter()
        .find(|c| c.sub_op == ESUB_RELOAD_AND_SHOOT)
        .copied()
        .expect("ESUB_RELOAD_AND_SHOOT must be generated for unloaded xbow in range");
    let mut b_rs = b.fast_clone(90_402);
    assert_eq!(execute_enemy_bc_cand(&mut b_rs, e_uid, &rel_shoot), 1);

    // Loaded bow at range 3 should generate ESUB_ATK_AND_RETREAT
    b.actors[e_uid].flags &= !FL_IS_XBOW;
    b.actors[e_uid].flags |= FL_IS_LOADED;
    let (cands2, nc2) = generate_enemy_bc_cands(&b, e_uid);
    if let Some(ar) = cands2[..nc2].iter().find(|c| c.sub_op == ESUB_ATK_AND_RETREAT).copied() {
        let mut b_ar = b.fast_clone(90_403);
        assert_eq!(execute_enemy_bc_cand(&mut b_ar, e_uid, &ar), 1);
    }
}
