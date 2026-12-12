//! Gen 88 Stage 2 unit tests:
//! - Deterministic `expected_afterstate` prior mode (zero 0/1 miss lottery, lethal/Berserk boundary, Riposte risk)
//! - `EBC3` (64 -> 48 -> 1, 11 family bias slots) backward compatibility, 11-family routing & active skill dual-channel execution

use crate::combat::*;
use crate::policy::*;
use crate::procgen::generate_procedural_battle;
use crate::search::{compute_afterstate_rs, effective_expected_afterstate_prior, set_expected_afterstate_prior};
use crate::state::*;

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
