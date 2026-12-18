//! Gen 90 Block 1 unit tests: EBC5 MoE serialization, L1 footprint, base_z parity,
//! ranged-regime context features (`base_f_v5[14..15]`), macro execution safety, and outer EBC override.

use crate::enemy_bc::*;
use crate::procgen::generate_procedural_battle;
use crate::state::*;

#[test]
fn test_g90_ebc5_binary_roundtrip_and_base_z_parity() {
    assert!(
        std::mem::size_of::<EbcExpertV5>() <= 16_384,
        "EbcExpertV5 must stay L1d-resident (<=16KB), got {} bytes",
        std::mem::size_of::<EbcExpertV5>()
    );
    let mut experts: Box<[EbcExpertV5; EBC_NUM_FAMILIES]> = Box::new(std::array::from_fn(|fi| {
        let mut e = EbcExpertV5::default();
        for h in 0..EBC5_HIDDEN_DIM {
            for j in 0..EBC_FEAT_DIM {
                e.w1[h][j] = (((fi * 131 + h * 17 + j * 7) % 97) as f32 - 48.0) * 0.02;
            }
            e.b1[h] = ((fi + h) as f32 - 15.0) * 0.03;
            e.w2[h] = (((fi * 23 + h * 11) % 41) as f32 - 20.0) * 0.05;
        }
        e.b2 = (fi as f32 - 5.0) * 0.1;
        for a in 0..EBC_NUM_ACT_TYPES {
            e.act_bias[a] = ((fi * 7 + a * 3) as f32 - 20.0) * 0.04;
        }
        for s in 0..EBC5_NUM_SUB_OPS {
            e.sub_bias[s] = (((fi * 13 + s * 5) % 29) as f32 - 14.0) * 0.03;
        }
        e.temp_calib = 0.48 + (fi as f32) * 0.015;
        e.aggro_prob_calib = 0.13;
        e
    }));
    for e in experts.iter_mut() {
        for h in 0..EBC5_HIDDEN_DIM {
            e.w1_tail[h][..27].copy_from_slice(&e.w1[h][37..64]);
            e.w1_tail[h][27] = 0.0;
        }
    }
    let m = EnemyBcModel {
        feat_dim: EBC_FEAT_DIM,
        hidden_dim: EBC5_HIDDEN_DIM,
        num_families: EBC_NUM_FAMILIES,
        is_v5_moe: true,
        experts_v5: Some(experts),
        ..EnemyBcModel::default()
    };
    let bytes = m.to_bytes();
    assert_eq!(&bytes[0..4], EBC5_MAGIC);
    let m2 = EnemyBcModel::from_bytes(&bytes).expect("EBC5 from_bytes must succeed");
    assert!(m2.is_v5_moe);
    assert_eq!(m2.hidden_dim, EBC5_HIDDEN_DIM);
    assert_eq!(m2.num_families, EBC_NUM_FAMILIES);

    let mut max_diff = 0.0f32;
    for fam in 0..EBC_NUM_FAMILIES {
        let (tc, ac) = m2.expert_v5_runtime_params(fam).expect("runtime params");
        assert!((tc - (0.48 + fam as f32 * 0.015)).abs() < 1e-6);
        assert!((ac - 0.13).abs() < 1e-6);

        let mut base_f = [0.0f32; 21];
        for j in 0..21 {
            base_f[j] = ((fam * 19 + j * 7) % 31) as f32 * 0.05 - 0.5;
        }
        let bz = m2.precompute_turn_hidden_v5(&base_f, fam);
        for act in 0..EBC_NUM_ACT_TYPES {
            let sub = (fam * 7 + act * 5) % EBC5_NUM_SUB_OPS;
            let mut feat = [0.0f32; EBC_FEAT_DIM];
            feat[..21].copy_from_slice(&base_f);
            feat[21 + act] = 1.0;
            for j in 37..EBC_FEAT_DIM {
                feat[j] = ((fam * 11 + act * 13 + j * 3) % 23) as f32 * 0.06 - 0.4;
            }
            let s_direct = m2.score_cand_v5(fam, act, sub, &feat);
            let s_fast = m2.score_cand_with_base_v5(fam, act, sub, &bz, &feat);
            let diff = (s_direct - s_fast).abs();
            if diff > max_diff {
                max_diff = diff;
            }
        }
    }
    assert!(
        max_diff < 1e-5,
        "EBC5 direct vs precomputed base_z mismatch: max_diff={max_diff}"
    );
}

#[test]
fn test_g90_ebc5_ranged_superiority_context_feature() {
    let mut b_gunline = generate_procedural_battle(90_101, 2, 0, 3);
    // Turn all side==0 players into strong shooters with ammo
    for i in 0..b_gunline.n_actors {
        if b_gunline.actors[i].side == 0 {
            b_gunline.actors[i].flags |= FL_IS_RANGED | FL_IS_LOADED;
            b_gunline.actors[i].ammo = 20;
            b_gunline.actors[i].rsk = 95;
        } else {
            b_gunline.actors[i].flags &= !FL_IS_RANGED;
            b_gunline.actors[i].flags2 &= !FL2_HAS_FIREARM;
            b_gunline.actors[i].ammo = 0;
        }
    }
    let mut b_melee = b_gunline.fast_clone(90_102);
    for i in 0..b_melee.n_actors {
        if b_melee.actors[i].side == 0 {
            b_melee.actors[i].flags &= !FL_IS_RANGED;
            b_melee.actors[i].flags2 &= !FL2_HAS_FIREARM;
            b_melee.actors[i].ammo = 0;
        }
    }
    let e_uid = (0..b_gunline.n_actors)
        .find(|&i| b_gunline.actors[i].alive() && b_gunline.actors[i].side == 1)
        .expect("enemy actor");
    let ctx_gun = EbcTurnCtx::build(&b_gunline, e_uid, Some(EFAM_ORCS));
    let ctx_mel = EbcTurnCtx::build(&b_melee, e_uid, Some(EFAM_ORCS));
    assert!(
        ctx_gun.base_f_v5[15] > 0.7 && ctx_mel.base_f_v5[15] < 0.01,
        "player_ranged_power must reflect gunline vs pure melee: gun={}, mel={}",
        ctx_gun.base_f_v5[15],
        ctx_mel.base_f_v5[15]
    );
    assert!(
        ctx_gun.base_f_v5[14] < ctx_mel.base_f_v5[14] - 0.5,
        "net_ranged_advantage must be strongly negative vs gunline: gun={}, mel={}",
        ctx_gun.base_f_v5[14],
        ctx_mel.base_f_v5[14]
    );
}

#[test]
fn test_g90_ebc5_macro_cands_and_execution_safe() {
    for fam_id in [0u8, 1, 2, 3, 4, 8, 10] {
        let mut b = generate_procedural_battle(90_200 + fam_id as u64, 2, 1, fam_id);
        let e_uid = (0..b.n_actors)
            .find(|&i| b.actors[i].alive() && b.actors[i].side == 1)
            .expect("enemy");
        b.actors[e_uid].ap = 9;
        b.actors[e_uid].fat = 0;
        let (cands, nc) = generate_enemy_bc_cands(&b, e_uid);
        assert!(nc >= 1 && nc <= MAX_EBC_CANDS);
        for ci in 0..nc {
            let mut cl = b.fast_clone(90_300 + ci as u64);
            let _res = execute_enemy_bc_cand(&mut cl, e_uid, &cands[ci]);
        }
    }
}

#[test]
fn test_g90_ebc5_reload_shoot_and_atk_retreat_macros() {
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

#[test]
#[ignore = "heavy throughput/full-battle benchmark; run with cargo test --release -- --ignored"]
fn test_g90_ebc5_single_core_throughput_under_gate() {
    let mut m = EnemyBcModel::new_v5();
    let exps = m.experts_v5.as_mut().unwrap();
    for fi in 0..EBC_NUM_FAMILIES {
        let e = &mut exps[fi];
        for h in 0..EBC5_HIDDEN_DIM {
            e.b1[h] = ((h as f32) - 16.0) * 0.01;
            e.w2[h] = if h % 2 == 0 { 0.12 } else { -0.10 };
            for j in 0..EBC_FEAT_DIM {
                e.w1[h][j] = ((fi * 7 + h * 11 + j * 13) % 19) as f32 * 0.005 - 0.045;
            }
            e.w1_tail[h][..27].copy_from_slice(&e.w1[h][37..64]);
        }
        e.temp_calib = 0.55;
        e.aggro_prob_calib = 0.13;
    }
    let bytes = m.to_bytes();
    assert_eq!(bytes.len(), 8 + EBC_NUM_FAMILIES * EBC5_EXPERT_FLOATS * 4);
    load_enemy_bc_bytes(&bytes).expect("load synthetic EBC5");
    let rep_str = bench_ebc_single_core_throughput(24, 88012);
    clear_enemy_bc_model();
    let rep: serde_json::Value = serde_json::from_str(&rep_str).expect("parse EBC5 bench json");
    let ns = rep["ns_per_cand"].as_f64().unwrap_or(9999.0);
    let deg = rep["degradation_pct"].as_f64().unwrap_or(99.0);
    assert!(ns < 650.0, "EBC5 ns_per_cand must be < 650, got {:.1} ({})", ns, rep_str);
    assert!(deg < 10.0, "EBC5 synthetic single-core overhead should stay < 10%, got {:.2}% ({})", deg, rep_str);
}
