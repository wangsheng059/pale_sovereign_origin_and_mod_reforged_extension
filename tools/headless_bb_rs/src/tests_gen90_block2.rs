//! Gen 90 Block 2 unit tests: `F_ENT=68`, `F_CAND=36`, FoW zero-leak, `flip_perspective` exact symmetry,
//! `AfterstateHead` `1040`/`1048` zero-init logit parity, and `.zbin v6` 20-byte header roundtrip.

use crate::policy::*;
use crate::procgen::generate_procedural_battle;
use crate::search::{
    extract_compact_board, extract_compact_board_from_public, extract_compact_board_view,
    extract_public_graph, extract_public_graph_legacy_clone, extract_public_graph_with_view,
    pack_afterstate_records_binary, AfterstateHead, AfterstateNodeRecord, AfterstateReadout,
    F_CAND, F_ENT, ZBIN_V3_MAGIC, ZBIN_V3_VERSION,
};
use crate::state::*;

#[test]
fn test_g90_b2_f_ent_68_f_cand_36_semantics_symmetry_and_view_parity() {
    assert_eq!(F_ENT, 68);
    assert_eq!(F_CAND, 36);
    assert_eq!(ZBIN_V3_VERSION, 6);
    assert_eq!(MAX_SKILL_SLOTS, 24);
    assert_eq!(GEN88_PROTOCOL_VERSION, "gen88.round6.v1");
    assert_eq!(std::mem::size_of::<SkillSlot>(), 12);
    assert_eq!(std::mem::size_of::<BagWeaponSlot>(), 16);
    assert_eq!(std::mem::size_of::<CandidateAction>(), 8);

    let mut b = generate_procedural_battle(90201, 1, 0, 1);
    b.round = 2;
    b.is_mirror = true;
    b.n_actors = 4;
    b.occ_actor.fill(-1);
    b.corpse_tile.fill(0);
    b.fire_tile_turns.fill(0);
    b.miasma.clear();
    b.uc_infections.clear();

    let w = b.map.width;
    let h = b.map.height;
    let t_melee = ((w / 2) * h + (h / 2)) as i16;
    let t_ranged = b.map.neighbors[t_melee as usize][3];
    let t_foe = b.map.neighbors[t_melee as usize][0];
    let t_foe_far = (((w / 2) + 5).min(w - 2) * h + (h / 2)) as i16;
    let t_corpse = b.map.neighbors[t_melee as usize][2];

    b.map = {
        let mut m = (*b.map).clone();
        m.static_blocked.fill(0);
        m.blocks_los.fill(0);
        m.levels.fill(0);
        m.levels[t_melee as usize] = 1;
        std::sync::Arc::new(m)
    };
    b.fire_tile_turns[t_melee as usize] = 2;
    b.miasma.push((t_melee, 2, 99));
    b.corpse_tile[t_corpse as usize] = CORPSE_PRESENT;
    b.corpse_max_hp[t_corpse as usize] = 100;
    b.uc_infections.push((t_corpse, 0));

    // Actor 0: UC Deathless with mummy wraps + bag whip + heavy armor + fire/miasma
    let mut a0 = FlatActor::default();
    a0.uid = 0; a0.side = 0; a0.orig_side = 0; a0.tile = t_melee; a0.faction = 1;
    a0.flags = FL_ALIVE | FL_HAS_SHIELD | FL_BAG_WHIP | FL_BAG_NET;
    a0.effects2 = EFF2_UC_DEATHLESS;
    a0.uc_form = 2;
    a0.uc_mummy_shell = [300, 280];
    a0.uc_soul_charges = 2;
    a0.hp = 120; a0.hp_max = 120; a0.body_arm = 0; a0.body_arm_max = 0; a0.head_arm = 0; a0.head_arm_max = 0;
    a0.ap = 9; a0.ap_max = 9; a0.fat = 30; a0.fat_max = 150; a0.init = 90; a0.r1_init_unbaked = 90.0; a0.has_r1_init_unbaked = 1;
    a0.perks = PERK_QUICK_HANDS;
    a0.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP | SK_RAISE_UNDEAD;
    a0.pri_ap = 4; a0.pri_max_r = 1; a0.morale = MORALE_STEADY; a0.vision = 99;
    a0.hydrate_default_skill_slots();

    // Actor 1: Ranged row-2 archer adjacent to engaged ally a0, zero ZoC, clear LoF
    let mut a1 = FlatActor::default();
    a1.uid = 1; a1.side = 0; a1.orig_side = 0; a1.tile = t_ranged; a1.faction = 1;
    a1.flags = FL_ALIVE | FL_IS_RANGED | FL_IS_BOW | FL_IS_LOADED;
    a1.hp = 70; a1.hp_max = 70; a1.body_arm = 80; a1.body_arm_max = 80; a1.head_arm = 60; a1.head_arm_max = 60;
    a1.ap = 9; a1.ap_max = 9; a1.fat = 10; a1.fat_max = 100; a1.fat_rec = 15; a1.init = 115; a1.ammo = 10; a1.ammo_max = 10;
    a1.pri_ap = 4; a1.pri_max_r = 7; a1.skills = SK_PRIMARY_RANGED; a1.morale = MORALE_STEADY; a1.vision = 99;
    a1.hydrate_default_skill_slots();

    // Actor 2: Unacted hostile melee adjacent to a0
    let mut a2 = FlatActor::default();
    a2.uid = 2; a2.side = 1; a2.orig_side = 1; a2.tile = t_foe; a2.faction = 2;
    a2.flags = FL_ALIVE | FL_IS_2H;
    a2.hp = 100; a2.hp_max = 100; a2.body_arm = 200; a2.body_arm_max = 200; a2.head_arm = 180; a2.head_arm_max = 180;
    a2.ap = 9; a2.ap_max = 9; a2.fat = 0; a2.fat_max = 110; a2.pri_ap = 4; a2.pri_max_r = 1;
    a2.skills = SK_PRIMARY_MELEE; a2.morale = MORALE_STEADY; a2.vision = 99;
    a2.hydrate_default_skill_slots();

    // Actor 3: Unacted hostile melee 3 hexes away
    let mut a3 = FlatActor::default();
    a3.uid = 3; a3.side = 1; a3.orig_side = 1; a3.tile = t_foe_far; a3.faction = 2;
    a3.flags = FL_ALIVE;
    a3.hp = 90; a3.hp_max = 90; a3.body_arm = 90; a3.body_arm_max = 90; a3.head_arm = 90; a3.head_arm_max = 90;
    a3.ap = 9; a3.ap_max = 9; a3.fat = 0; a3.fat_max = 100; a3.pri_ap = 4; a3.pri_max_r = 1;
    a3.skills = SK_PRIMARY_MELEE; a3.morale = MORALE_STEADY; a3.vision = 99;
    a3.hydrate_default_skill_slots();

    b.actors[0] = a0; b.occ_actor[t_melee as usize] = 0;
    b.actors[1] = a1; b.occ_actor[t_ranged as usize] = 1;
    b.actors[2] = a2; b.occ_actor[t_foe as usize] = 2;
    b.actors[3] = a3; b.occ_actor[t_foe_far as usize] = 3;
    b.turn_queue[0] = 0; b.turn_queue[1] = 1; b.turn_queue[2] = 2; b.turn_queue[3] = 3;
    b.tq_head = 0; b.tq_tail = 4;

    // 1. Verify bit-exact parity across ALL 4 extraction paths (view vs legacy clone)
    let view = PublicBoardView::from_state(&b);
    let pub_s = b.clone_public_belief(0, false);
    let (cb_v, _) = extract_compact_board_view(&view, None);
    let (cb_p, _) = extract_compact_board_from_public(&pub_s, None);
    assert_eq!(cb_v.n_ent, cb_p.n_ent);
    assert_eq!(cb_v.ent, cb_p.ent, "CompactBoard view vs public must be bit-exact across all 68 cols");

    let g_v = extract_public_graph_with_view(&view, 0, None, false);
    let g_p = extract_public_graph_legacy_clone(&b, 0, None, false);
    assert_eq!(g_v.ent_feats, g_p.ent_feats, "GraphSample ent_feats view vs legacy must be bit-exact");
    assert_eq!(g_v.cand_feats, g_p.cand_feats, "GraphSample cand_feats view vs legacy must be bit-exact");

    // 2. Verify semantic firing of new entity cols 60..67
    let find_row = |st: &crate::search::CompactBoardState, tile: i16, kind_corpse: bool| -> Vec<f32> {
        let tx = b.map.pos_x[tile as usize] as i8;
        let ty = b.map.pos_y[tile as usize] as i8;
        for s in 0..(st.n_ent as usize) {
            let row = &st.ent[s * F_ENT..(s + 1) * F_ENT];
            let is_c = row[36] > 0.5;
            if st.geom[s * 6] == tx && st.geom[s * 6 + 1] == ty && is_c == kind_corpse {
                return row.to_vec();
            }
        }
        panic!("token at tile {tile} (corpse={kind_corpse}) not found");
    };
    let r0 = find_row(&cb_v, t_melee, false);
    let r1 = find_row(&cb_v, t_ranged, false);
    let r2 = find_row(&cb_v, t_foe, false);
    let rc = find_row(&cb_v, t_corpse, true);
    assert!(r0[60] > 0.9, "UC Deathless fat pool col60={}", r0[60]);
    assert!(r0[61] > 0.9, "UC Deathless wraps + soul charges col61={}", r0[61]);
    assert_eq!(rc[61], 1.0, "Infected visible corpse token must set col61=1.0");
    assert!(r0[62] > 1.0, "Fire+Miasma hazard on actor col62={}", r0[62]);
    assert!(r0[63] > 0.5, "Unbaked next-round init col63={}", r0[63]);
    assert!(r0[64] > 0.9, "QH + bag whip + bag net col64={}", r0[64]);
    assert!(r1[65] > 0.3, "Row-2 ranged clear LoF col65={}", r1[65]);
    assert!(r0[66] > 0.3, "BFS melee pin pressure on a0 col66={}", r0[66]);
    assert!(r2[67] > 0.8 && r2[67] > r1[67], "Heavy armor total col67 ({} vs {})", r2[67], r1[67]);

    // 3. Verify EXACT 0.00e+00 perspective symmetry under `b.flip_perspective()` across ALL 68 columns
    let mut b_flip = b.fast_clone(1);
    b_flip.flip_perspective();
    let cb_flip = extract_compact_board(&b_flip);
    for &t in &[t_melee, t_ranged, t_foe, t_foe_far] {
        let ra = find_row(&cb_v, t, false);
        let rb = find_row(&cb_flip, t, false);
        assert_eq!(ra[1], rb[2]);
        assert_eq!(ra[2], rb[1]);
        for c in 3..F_ENT {
            assert_eq!(ra[c], rb[c], "Asymmetry at tile={t} col={c}: {} vs {}", ra[c], rb[c]);
        }
    }

    // 4. Verify non-trivial candidate cols 32..35 on escape-fire + AoE swing
    let c_esc = CandidateAction { kind: 16, slot_idx: -1, target_uid: -1, dest_tile: t_corpse, prio_q: 50 };
    let c_aoe = CandidateAction { kind: 38, slot_idx: -1, target_uid: 2, dest_tile: t_foe, prio_q: 80 };
    let g_c = extract_public_graph(&b, 0, false);
    assert!(g_c.n_valid_cands >= 1);
    let g_custom = extract_public_graph_with_view(&view, 0, Some(&[c_esc, c_aoe]), false);
    assert!(g_custom.cand_feats[32] > 0.5, "cand post-fat headroom col32={}", g_custom.cand_feats[32]);
    assert!(g_custom.cand_feats[33] > 0.5, "escaping fire+miasma must give positive hazard delta col33={}", g_custom.cand_feats[33]);
    assert!(g_custom.cand_feats[F_CAND + 34] > 0.0, "clean AoE swing on foe must give positive col34={}", g_custom.cand_feats[F_CAND + 34]);
}

#[test]
fn test_g90_b2_afterstate_head_1040_vs_1048_zero_init_parity_and_zbin_v6() {
    let d = 320usize;
    let u_dim = 16usize;
    let hidden = 8usize;
    let dim_in_old = 3 * d + 2 * 32 + 4 + 2 * 6; // 1040
    let dim_in_new = 3 * d + 2 * 36 + 4 + 2 * 6; // 1048
    assert_eq!(dim_in_old, 1040);
    assert_eq!(dim_in_new, 1048);

    // Deterministic synthetic 1040-dim head
    let mut w1_old = vec![0.0f32; u_dim * dim_in_old];
    for (i, v) in w1_old.iter_mut().enumerate() {
        *v = (((i * 37 + 13) % 97) as f32 - 48.0) * 0.004;
    }
    // Exact zero-init expansion into 1048-dim head matching `_warm_start_gen88`
    let mut w1_new = vec![0.0f32; u_dim * dim_in_new];
    for r in 0..u_dim {
        let s = &w1_old[r * dim_in_old..(r + 1) * dim_in_old];
        let dst = &mut w1_new[r * dim_in_new..(r + 1) * dim_in_new];
        dst[0..992].copy_from_slice(&s[0..992]);
        dst[996..1028].copy_from_slice(&s[992..1024]);
        dst[1032..1048].copy_from_slice(&s[1024..1040]);
    }

    let make_readout = || AfterstateReadout {
        w2: vec![0.02f32; hidden * u_dim * 3],
        b2: vec![0.01f32; hidden],
        ln2_w: vec![1.0f32; hidden],
        ln2_b: vec![0.0f32; hidden],
        w3: vec![0.1f32; hidden],
        b3: -0.05,
    };
    let head_old = AfterstateHead {
        d_model: d, dim_in: dim_in_old, u_dim, hidden,
        w1: w1_old, b1: vec![0.01; u_dim], ln1_w: vec![1.0; u_dim], ln1_b: vec![0.0; u_dim],
        w2: vec![0.03; hidden * u_dim * 3], b2: vec![0.02; hidden], ln2_w: vec![1.0; hidden], ln2_b: vec![0.0; hidden],
        w3: vec![0.12; hidden], b3: 0.03,
        open_readout: Some(make_readout()),
    };
    let head_new = AfterstateHead {
        d_model: d, dim_in: dim_in_new, u_dim, hidden,
        w1: w1_new, b1: vec![0.01; u_dim], ln1_w: vec![1.0; u_dim], ln1_b: vec![0.0; u_dim],
        w2: vec![0.03; hidden * u_dim * 3], b2: vec![0.02; hidden], ln2_w: vec![1.0; hidden], ln2_b: vec![0.0; hidden],
        w3: vec![0.12; hidden], b3: 0.03,
        open_readout: Some(make_readout()),
    };

    let h_pre: Vec<f32> = (0..d).map(|i| (i as f32) * 0.01 - 1.5).collect();
    let h_p0: Vec<f32> = (0..d).map(|i| (i as f32) * 0.012 - 1.4).collect();
    let h_p1: Vec<f32> = (0..d).map(|i| (i as f32) * 0.008 - 1.2).collect();
    let h_posts: [&[f32]; 2] = [&h_p0, &h_p1];
    // 36-strided cand_feats with non-zero cols 32..35!
    let mut cands_36 = vec![0.0f32; 2 * F_CAND];
    for i in 0..F_CAND {
        cands_36[i] = ((i % 7) as f32) * 0.15;
        cands_36[F_CAND + i] = (((i + 3) % 7) as f32) * 0.2 - 0.3;
    }
    let v_posts = [0.25f32, -0.15f32];
    let aux_posts = [0.6f32, 0.2, 0.3, 0.5, 0.1, 0.4, 0.4, 0.3, 0.2, 0.3, 0.2, 0.5];

    let lg_old = head_old.score_candidates_set_phase(&h_pre, &h_posts, &cands_36, 0.1, &v_posts, &aux_posts, 0.4);
    let lg_new = head_new.score_candidates_set_phase(&h_pre, &h_posts, &cands_36, 0.1, &v_posts, &aux_posts, 0.4);
    assert_eq!(lg_old.len(), 2);
    for i in 0..2 {
        assert!((lg_old[i] - lg_new[i]).abs() < 1e-6, "1040 vs 1048 logit drift at {i}: {} vs {}", lg_old[i], lg_new[i]);
    }

    // Verify `.zbin v6` 20-byte header layout `<5I (ZB82, 6, n_recs, 68, 36)`
    let raw_empty = pack_afterstate_records_binary(&Vec::<AfterstateNodeRecord>::new());
    assert_eq!(raw_empty.len(), 20);
    let u32_at = |o: usize| u32::from_le_bytes([raw_empty[o], raw_empty[o + 1], raw_empty[o + 2], raw_empty[o + 3]]);
    assert_eq!(u32_at(0), ZBIN_V3_MAGIC);
    assert_eq!(u32_at(4), 6);
    assert_eq!(u32_at(8), 0);
    assert_eq!(u32_at(12), 68);
    assert_eq!(u32_at(16), 36);
}
