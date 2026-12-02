//! 24-Core Rayon Parallel Belief-State IS-MCTS, Synchronized CRN Evaluators,
//! and Strictly-Public Perspective-Symmetric Entity-Graph Feature Extraction for RTX 4090 Training.

use crate::combat::*;
use crate::hex::{has_los, zoc_count_at};
use crate::policy::*;
use crate::procgen::generate_procedural_battle;
use crate::state::*;
use rayon::prelude::*;
use std::time::Instant;

pub const MAX_NN_ENTITIES: usize = 32;
pub const F_ENT: usize = 36;
pub const F_PAIR: usize = 8;
pub const MAX_NN_CANDS: usize = 4;
pub const F_CAND: usize = 20;
pub const F_GLOBAL: usize = 12;

/// Strictly public, perspective-normalized Entity-Graph + Candidate feature bundle.
pub struct GraphSample {
    pub ent_feats: Vec<f32>,    // [MAX_NN_ENTITIES * F_ENT]
    pub pair_feats: Vec<f32>,   // [MAX_NN_ENTITIES * MAX_NN_ENTITIES * F_PAIR]
    pub cand_feats: Vec<f32>,   // [MAX_NN_CANDS * F_CAND]
    pub global_feats: Vec<f32>, // [F_GLOBAL]
    pub n_valid_cands: usize,
    pub cands: Vec<CandidateAction>,
}

/// Extract strictly public, perspective-normalized Entity-Graph features from `state`.
/// Always runs `clone_public_belief(0, false)` first so ZERO fog-hidden enemy information can ever leak!
pub fn extract_public_graph(state: &FlatBattleState, root_uid: usize, mode_macro: bool) -> GraphSample {
    // 1. Strip ALL hidden enemies strictly outside Side-0 vision!
    let pub_s = state.clone_public_belief(0, false);

    // 2. Gather visible living actors (root actor at slot 0, allies first, then visible foes sorted by distance)
    let r_tile = if root_uid < pub_s.n_actors && pub_s.actors[root_uid].tile >= 0 {
        pub_s.actors[root_uid].tile
    } else {
        0
    };
    let rx = pub_s.map.pos_x[r_tile as usize] as f32;
    let ry = pub_s.map.pos_y[r_tile as usize] as f32;
    let rl = pub_s.map.levels[r_tile as usize] as f32;

    let mut ents: Vec<(usize, u8, i32)> = Vec::with_capacity(pub_s.n_actors);
    for i in 0..pub_s.n_actors {
        let a = &pub_s.actors[i];
        if !a.alive() || a.non_combatant() || a.tile < 0 {
            continue;
        }
        let key_group = if i == root_uid { 0 } else if a.side == 0 { 1 } else { 2 };
        let d = pub_s.map.tile_dist(r_tile, a.tile);
        ents.push((i, key_group, d));
    }
    ents.sort_by(|x, y| x.1.cmp(&y.1).then(x.2.cmp(&y.2)).then(x.0.cmp(&y.0)));
    if ents.len() > MAX_NN_ENTITIES {
        ents.truncate(MAX_NN_ENTITIES);
    }
    let n_ent = ents.len();

    let mut ent_feats = vec![0.0f32; MAX_NN_ENTITIES * F_ENT];
    let mut pair_feats = vec![0.0f32; MAX_NN_ENTITIES * MAX_NN_ENTITIES * F_PAIR];
    let mut global_feats = vec![0.0f32; F_GLOBAL];

    let mut my_alive = 0.0f32;
    let mut foe_vis = 0.0f32;
    let mut my_ranged = 0.0f32;
    let mut foe_ranged = 0.0f32;
    let mut my_hp_s = 0.0f32;
    let mut foe_hp_s = 0.0f32;
    let mut my_arm_s = 0.0f32;
    let mut foe_arm_s = 0.0f32;
    let mut min_front_d = 20.0f32;

    for (slot, &(uid, _, d_root)) in ents.iter().enumerate() {
        let a = &pub_s.actors[uid];
        let is_ally = a.side == 0;
        let hp_p = a.hp_pct();
        let ba_p = (a.body_arm as f32) / (a.body_arm_max.max(1) as f32);
        let ha_p = (a.head_arm as f32) / (a.head_arm_max.max(1) as f32);
        let fat_p = (a.fat as f32) / (a.fat_max.max(1) as f32);
        let ap_p = (a.ap as f32) / 9.0;
        let zoc_n = (zoc_count_at(&pub_s, a.tile, a.side) as f32) / 4.0;
        let lvl_n = (pub_s.map.levels[a.tile as usize] as f32 - rl) / 3.0;
        let dmg_avg = 0.5 * ((a.dmg_min + a.dmg_max) as f32) / 100.0;

        let base = slot * F_ENT;
        ent_feats[base + 0] = if uid == root_uid { 1.0 } else { 0.0 };
        ent_feats[base + 1] = if is_ally { 1.0 } else { 0.0 };
        ent_feats[base + 2] = if !is_ally { 1.0 } else { 0.0 };
        ent_feats[base + 3] = hp_p;
        ent_feats[base + 4] = ba_p.clamp(0.0, 1.0);
        ent_feats[base + 5] = ha_p.clamp(0.0, 1.0);
        ent_feats[base + 6] = fat_p.clamp(0.0, 1.0);
        ent_feats[base + 7] = ap_p.clamp(0.0, 1.5);
        ent_feats[base + 8] = (a.effective_msk() as f32) / 100.0;
        ent_feats[base + 9] = (a.effective_rsk() as f32) / 100.0;
        ent_feats[base + 10] = (a.effective_mdef(0) as f32) / 60.0;
        ent_feats[base + 11] = (a.effective_rdef(0) as f32) / 60.0;
        ent_feats[base + 12] = (a.effective_initiative() / 150.0).clamp(0.0, 2.0);
        ent_feats[base + 13] = dmg_avg.clamp(0.0, 2.0);
        ent_feats[base + 14] = if a.is_2h() { 1.0 } else { 0.0 };
        ent_feats[base + 15] = if a.is_ranged() { 1.0 } else { 0.0 };
        ent_feats[base + 16] = if a.has_shield() { 1.0 } else { 0.0 };
        ent_feats[base + 17] = if a.is_undead() { 1.0 } else { 0.0 };
        ent_feats[base + 18] = if a.is_chief() { 1.0 } else { 0.0 };
        ent_feats[base + 19] = if (a.flags & FL_HVT_CASTER) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 20] = if (a.flags & FL_HVT_ELITE) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 21] = if (a.effects & EFF_CHAMPION) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 22] = if a.is_rooted() { 1.0 } else { 0.0 };
        ent_feats[base + 23] = if a.is_stunned() { 1.0 } else { 0.0 };
        ent_feats[base + 24] = if a.disarm_turns > 0 { 1.0 } else { 0.0 };
        ent_feats[base + 25] = if (a.effects & EFF_SHIELDWALL) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 26] = if (a.effects & EFF_INDOMITABLE) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 27] = if a.morale == MORALE_FLEEING { 1.0 } else { 0.0 };
        ent_feats[base + 28] = (a.morale as f32) / 5.0;
        ent_feats[base + 29] = zoc_n;
        ent_feats[base + 30] = lvl_n;
        ent_feats[base + 31] = (d_root as f32 / 15.0).min(1.5);
        ent_feats[base + 32] = if (a.perks & PERK_BATTLE_FORGED) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 33] = if (a.perks & PERK_NIMBLE) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 34] = if (a.perks & PERK_BERSERK) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 35] = if can_use_recover(a) { 1.0 } else { 0.0 };

        if is_ally {
            my_alive += 1.0;
            if a.is_ranged() { my_ranged += 1.0; }
            my_hp_s += hp_p;
            my_arm_s += 0.5 * (ba_p + ha_p);
        } else {
            foe_vis += 1.0;
            if a.is_ranged() { foe_ranged += 1.0; }
            foe_hp_s += hp_p;
            foe_arm_s += 0.5 * (ba_p + ha_p);
            if (d_root as f32) < min_front_d {
                min_front_d = d_root as f32;
            }
        }
    }

    // Pairwise relative hex geometry / LoS / range edge tensor [N, N, F_PAIR]
    for i in 0..n_ent {
        let ui = ents[i].0;
        let ai = &pub_s.actors[ui];
        let ti = ai.tile;
        let xi = pub_s.map.pos_x[ti as usize] as f32 - rx;
        let yi = pub_s.map.pos_y[ti as usize] as f32 - ry;
        let li = pub_s.map.levels[ti as usize] as f32;
        for j in 0..n_ent {
            let uj = ents[j].0;
            let aj = &pub_s.actors[uj];
            let tj = aj.tile;
            let d = pub_s.map.tile_dist(ti, tj);
            let xj = pub_s.map.pos_x[tj as usize] as f32 - rx;
            let yj = pub_s.map.pos_y[tj as usize] as f32 - ry;
            let lj = pub_s.map.levels[tj as usize] as f32;
            let off = (i * MAX_NN_ENTITIES + j) * F_PAIR;
            pair_feats[off + 0] = (d as f32 / 15.0).min(1.5);
            pair_feats[off + 1] = ((xj - xi) / 20.0).clamp(-1.0, 1.0);
            pair_feats[off + 2] = ((yj - yi) / 20.0).clamp(-1.0, 1.0);
            pair_feats[off + 3] = ((lj - li) / 3.0).clamp(-1.0, 1.0);
            pair_feats[off + 4] = if d == 1 { 1.0 } else { 0.0 };
            pair_feats[off + 5] = if d <= 9 && has_los(&pub_s.map, ti, tj) { 1.0 } else { 0.0 };
            pair_feats[off + 6] = if ai.side == aj.side { 1.0 } else { -1.0 };
            pair_feats[off + 7] = if d >= ai.pri_min_r as i32 && d <= ai.pri_max_r as i32 { 1.0 } else { 0.0 };
        }
    }

    global_feats[0] = (pub_s.round as f32 / 15.0).min(1.5);
    global_feats[1] = if pub_s.map.is_night { 1.0 } else { 0.0 };
    global_feats[2] = my_alive / 16.0;
    global_feats[3] = foe_vis / 16.0;
    global_feats[4] = my_ranged / 8.0;
    global_feats[5] = foe_ranged / 8.0;
    global_feats[6] = my_hp_s / my_alive.max(1.0);
    global_feats[7] = foe_hp_s / foe_vis.max(1.0);
    global_feats[8] = my_arm_s / my_alive.max(1.0);
    global_feats[9] = foe_arm_s / foe_vis.max(1.0);
    global_feats[10] = (min_front_d / 15.0).min(1.5);
    global_feats[11] = ((my_alive - foe_vis) / 12.0).clamp(-1.0, 1.0);

    // Build candidates (either 4 Macro Regimes R0..R3 OR up to 4 Atomic Candidates)
    let cands: Vec<CandidateAction> = if mode_macro {
        (0..4u8)
            .map(|rg| CandidateAction { kind: 20 + rg, dest_tile: r_tile, target_uid: -1, prio_q: 100 - rg as i16 })
            .collect()
    } else {
        generate_candidates_rs(&pub_s, root_uid, MAX_NN_CANDS)
    };

    let mut cand_feats = vec![0.0f32; MAX_NN_CANDS * F_CAND];
    let n_valid = cands.len().min(MAX_NN_CANDS);
    let root_a = &pub_s.actors[root_uid.min(pub_s.n_actors.saturating_sub(1))];
    let pri = AttackProfile::primary_of(root_a);

    for ci in 0..n_valid {
        let c = &cands[ci];
        let base = ci * F_CAND;
        let bucket = match c.kind {
            0 => 0,      // default base
            1 => 1,      // wait
            2 => 2,      // recover
            3 | 4 => 3,  // indom / adren
            5 => 4,      // shieldwall
            6 => 5,      // net
            7 | 8 => 6,  // disarm / stun
            10 => 7,     // alt attack
            20 => 8,     // macro R0
            21 => 9,     // macro R1
            22 => 10,    // macro R2
            _ => 11,     // macro R3 / other
        };
        cand_feats[base + bucket] = 1.0;
        cand_feats[base + 12] = 1.0; // valid flag
        if c.target_uid >= 0 && (c.target_uid as usize) < pub_s.n_actors {
            let tu = c.target_uid as usize;
            let ta = &pub_s.actors[tu];
            let d = pub_s.map.tile_dist(root_a.tile, ta.tile);
            let hc = calc_hitchance(&pub_s, root_uid, tu, &pri) as f32 * 0.01;
            let (ehp, earm) = expected_damage_against(&pub_s, root_uid, tu, &pri);
            cand_feats[base + 13] = 1.0;
            cand_feats[base + 14] = ta.hp_pct();
            cand_feats[base + 15] = ((ta.body_arm + ta.head_arm) as f32 / 500.0).min(1.5);
            cand_feats[base + 16] = (enemy_threat_score(ta) / 100.0).min(1.5);
            cand_feats[base + 17] = (d as f32 / 10.0).min(1.5);
            cand_feats[base + 18] = hc;
            cand_feats[base + 19] = ((ehp + earm * 0.3) / (ta.hp.max(1) as f32)).min(2.0);
        }
    }

    GraphSample {
        ent_feats,
        pair_feats,
        cand_feats,
        global_feats,
        n_valid_cands: n_valid,
        cands,
    }
}

/// Evaluate all 4 coordinated regimes (`R0..R3`) using synchronized CRN across Rayon threads!
pub fn eval_regimes_crn_parallel(
    state: &FlatBattleState,
    n_rollouts: usize,
    max_rounds: u16,
    base_seed: u64,
    sample_fog_belief: bool,
) -> [f32; 4] {
    let beliefs: Vec<FlatBattleState> = (0..n_rollouts)
        .map(|ri| {
            let bseed = base_seed ^ ((ri as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
            state.clone_public_belief(bseed, sample_fog_belief)
        })
        .collect();

    let scores: Vec<f32> = (0..(4 * n_rollouts))
        .into_par_iter()
        .map(|idx| {
            let rg = (idx / n_rollouts) as u8;
            let ri = idx % n_rollouts;
            let sync_seed = base_seed ^ ((ri as u64 + 1).wrapping_mul(104_729));
            let mut b = beliefs[ri].fast_clone(sync_seed);
            let (_, sc, _) = playout_battle(&mut b, rg, REGIME_DEFAULT, max_rounds, sync_seed);
            sc
        })
        .collect();

    let mut out = [0.0f32; 4];
    for rg in 0..4 {
        let mut s = 0.0f32;
        for ri in 0..n_rollouts {
            s += scores[rg * n_rollouts + ri];
        }
        out[rg] = s / (n_rollouts.max(1) as f32);
    }
    out
}

/// Evaluate a slice of atomic candidates at `(state, root_uid)` using synchronized CRN across Rayon threads!
pub fn eval_candidates_crn_parallel(
    state: &FlatBattleState,
    root_uid: usize,
    cands: &[CandidateAction],
    fallback_regime: u8,
    n_rollouts: usize,
    max_rounds: u16,
    base_seed: u64,
    sample_fog_belief: bool,
) -> Vec<f32> {
    let k = cands.len();
    if k == 0 {
        return Vec::new();
    }
    let beliefs: Vec<FlatBattleState> = (0..n_rollouts)
        .map(|ri| {
            let bseed = base_seed ^ ((ri as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
            state.clone_public_belief(bseed, sample_fog_belief)
        })
        .collect();

    let scores: Vec<f32> = (0..(k * n_rollouts))
        .into_par_iter()
        .map(|idx| {
            let ci = idx / n_rollouts;
            let ri = idx % n_rollouts;
            let sync_seed = base_seed ^ ((ri as u64 + 1).wrapping_mul(104_729));
            let mut b = beliefs[ri].fast_clone(sync_seed);
            if root_uid < b.n_actors && b.actors[root_uid].alive() {
                let c = &cands[ci];
                let res = execute_candidate_rs(&mut b, root_uid, c, fallback_regime);
                if res == 2 {
                    wait_actor_turn(&mut b, root_uid);
                } else if res == 0 {
                    b.actors[root_uid].is_turn_done = 1;
                    on_actor_turn_end(&mut b, root_uid);
                } else {
                    // Finish remaining AP of root_uid's turn under fallback_regime
                    let mut safety = 0;
                    while b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done == 0 && b.actors[root_uid].ap >= 2 && safety < 8 {
                        safety += 1;
                        match step_actor_regime(&mut b, root_uid, fallback_regime) {
                            2 => { wait_actor_turn(&mut b, root_uid); break; }
                            0 => { b.actors[root_uid].is_turn_done = 1; break; }
                            _ => {}
                        }
                    }
                    if b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done != 0 {
                        on_actor_turn_end(&mut b, root_uid);
                    }
                }
            }
            let (_, sc, _) = playout_battle(&mut b, fallback_regime, REGIME_DEFAULT, max_rounds, sync_seed);
            sc
        })
        .collect();

    let mut out = vec![0.0f32; k];
    for ci in 0..k {
        let mut s = 0.0f32;
        for ri in 0..n_rollouts {
            s += scores[ci * n_rollouts + ri];
        }
        out[ci] = s / (n_rollouts.max(1) as f32);
    }
    out
}

/// Real-Time Belief-State IS-MCTS with PUCT selection, optional Neural Priors, and strict `<= 300ms` wall-clock cap!
pub struct ISMCTSResult {
    pub best_idx: usize,
    pub best_cand: CandidateAction,
    pub cand_q: Vec<f32>,
    pub cand_visits: Vec<u32>,
    pub total_sims: u32,
    pub elapsed_ms: f64,
}

pub fn ismcts_search(
    state: &FlatBattleState,
    root_uid: usize,
    budget_ms: u64,
    n_beliefs: usize,
    cand_priors: Option<&[f32]>,
    fallback_regime: u8,
    rng_seed: u64,
    mode_macro: bool,
) -> ISMCTSResult {
    let t0 = Instant::now();
    let hard_ms = budget_ms.clamp(5, 285); // Strict safety margin under 300ms hard cap!

    let cands: Vec<CandidateAction> = if mode_macro {
        let rt = if root_uid < state.n_actors { state.actors[root_uid].tile } else { 0 };
        (0..4u8).map(|rg| CandidateAction { kind: 20 + rg, dest_tile: rt, target_uid: -1, prio_q: 100 }).collect()
    } else {
        generate_candidates_rs(state, root_uid, MAX_NN_CANDS)
    };
    let k = cands.len().max(1);
    if k <= 1 {
        return ISMCTSResult {
            best_idx: 0,
            best_cand: cands[0],
            cand_q: vec![0.0],
            cand_visits: vec![1],
            total_sims: 0,
            elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
        };
    }

    let nb = n_beliefs.clamp(2, 8);
    let beliefs: Vec<FlatBattleState> = (0..nb)
        .map(|bi| {
            let bs = rng_seed ^ ((bi as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
            state.clone_public_belief(bs, true)
        })
        .collect();

    let priors: Vec<f32> = match cand_priors {
        Some(p) if p.len() >= k => {
            let sum: f32 = p[..k].iter().map(|x| x.max(0.01)).sum();
            p[..k].iter().map(|x| x.max(0.01) / sum).collect()
        }
        _ => vec![1.0 / (k as f32); k],
    };

    let mut q_sum = vec![0.0f64; k];
    let mut visits = vec![0u32; k];
    let mut total_sims = 0u32;
    let mut wave = 0u64;

    // Phase 1: Synchronized-CRN warm-up wave (every candidate gets identical belief + RNG seeds!)
    let warmup_n = nb.min(4);
    let warm_scores: Vec<f32> = (0..(k * warmup_n))
        .into_par_iter()
        .map(|idx| {
            let ci = idx / warmup_n;
            let ri = idx % warmup_n;
            let sync_seed = rng_seed ^ ((ri as u64 + 1).wrapping_mul(104_729));
            let mut b = beliefs[ri % nb].fast_clone(sync_seed);
            if mode_macro {
                let (_, sc, _) = playout_battle(&mut b, ci as u8, REGIME_DEFAULT, 25, sync_seed);
                sc
            } else {
                if root_uid < b.n_actors && b.actors[root_uid].alive() {
                    let res = execute_candidate_rs(&mut b, root_uid, &cands[ci], fallback_regime);
                    if res == 2 { wait_actor_turn(&mut b, root_uid); }
                    else if res == 0 { b.actors[root_uid].is_turn_done = 1; on_actor_turn_end(&mut b, root_uid); }
                    else {
                        let mut sf = 0;
                        while b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done == 0 && b.actors[root_uid].ap >= 2 && sf < 8 {
                            sf += 1;
                            match step_actor_regime(&mut b, root_uid, fallback_regime) {
                                2 => { wait_actor_turn(&mut b, root_uid); break; }
                                0 => { b.actors[root_uid].is_turn_done = 1; break; }
                                _ => {}
                            }
                        }
                        if b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done != 0 {
                            on_actor_turn_end(&mut b, root_uid);
                        }
                    }
                }
                let (_, sc, _) = playout_battle(&mut b, fallback_regime, REGIME_DEFAULT, 25, sync_seed);
                sc
            }
        })
        .collect();
    for ci in 0..k {
        for ri in 0..warmup_n {
            q_sum[ci] += warm_scores[ci * warmup_n + ri] as f64;
            visits[ci] += 1;
            total_sims += 1;
        }
    }

    // Phase 2: Adaptive PUCT waves across top candidates until `hard_ms` budget reached
    let c_puct = 65.0f64;
    while (t0.elapsed().as_millis() as u64) < hard_ms && total_sims < 256 {
        wave += 1;
        // Pick Top-2 candidates by PUCT score and evaluate them in parallel on SAME shared CRN seeds!
        let sqrt_n = (total_sims as f64).sqrt();
        let mut puct_order: Vec<(usize, f64)> = (0..k)
            .map(|ci| {
                let q = q_sum[ci] / (visits[ci].max(1) as f64);
                let u = c_puct * (priors[ci] as f64) * sqrt_n / (1.0 + visits[ci] as f64);
                (ci, q + u)
            })
            .collect();
        puct_order.sort_by(|x, y| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal));
        let top_c: Vec<usize> = puct_order.iter().take(2.min(k)).map(|x| x.0).collect();
        let batch_r = 4usize;

        let wave_scores: Vec<f32> = (0..(top_c.len() * batch_r))
            .into_par_iter()
            .map(|idx| {
                let ci = top_c[idx / batch_r];
                let ri = idx % batch_r;
                let sync_seed = rng_seed ^ ((wave * 17 + ri as u64 + 1).wrapping_mul(104_729));
                let mut b = beliefs[((wave as usize) + ri) % nb].fast_clone(sync_seed);
                if mode_macro {
                    let (_, sc, _) = playout_battle(&mut b, ci as u8, REGIME_DEFAULT, 25, sync_seed);
                    sc
                } else {
                    if root_uid < b.n_actors && b.actors[root_uid].alive() {
                        let res = execute_candidate_rs(&mut b, root_uid, &cands[ci], fallback_regime);
                        if res == 2 { wait_actor_turn(&mut b, root_uid); }
                        else if res == 0 { b.actors[root_uid].is_turn_done = 1; on_actor_turn_end(&mut b, root_uid); }
                        else {
                            let mut sf = 0;
                            while b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done == 0 && b.actors[root_uid].ap >= 2 && sf < 8 {
                                sf += 1;
                                match step_actor_regime(&mut b, root_uid, fallback_regime) {
                                    2 => { wait_actor_turn(&mut b, root_uid); break; }
                                    0 => { b.actors[root_uid].is_turn_done = 1; break; }
                                    _ => {}
                                }
                            }
                            if b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done != 0 {
                                on_actor_turn_end(&mut b, root_uid);
                            }
                        }
                    }
                    let (_, sc, _) = playout_battle(&mut b, fallback_regime, REGIME_DEFAULT, 25, sync_seed);
                    sc
                }
            })
            .collect();

        for (ti, &ci) in top_c.iter().enumerate() {
            for ri in 0..batch_r {
                q_sum[ci] += wave_scores[ti * batch_r + ri] as f64;
                visits[ci] += 1;
                total_sims += 1;
            }
        }
    }

    let mut cand_q = vec![0.0f32; k];
    let mut best_idx = 0usize;
    let mut best_q = -1e9f32;
    for ci in 0..k {
        cand_q[ci] = (q_sum[ci] / (visits[ci].max(1) as f64)) as f32;
        if cand_q[ci] > best_q {
            best_q = cand_q[ci];
            best_idx = ci;
        }
    }

    ISMCTSResult {
        best_idx,
        best_cand: cands[best_idx],
        cand_q,
        cand_visits: visits,
        total_sims,
        elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
    }
}

/// Single collected Phase D ranking training record (strictly public obs + exact CRN Q_1..K!).
pub struct RankingRecord {
    pub ent: Vec<f32>,
    pub pair: Vec<f32>,
    pub cand: Vec<f32>,
    pub glob: Vec<f32>,
    pub q_vals: [f32; MAX_NN_CANDS],
    pub n_valid: u8,
    pub is_macro: u8,
}

/// Generate thousands of strictly-public CRN-labeled ranking samples across Train snapshots + Procedural battles on 24 cores!
pub fn generate_ranking_records(
    train_states: &[FlatBattleState],
    n_procgen: usize,
    nodes_per_battle: usize,
    n_crn_rollouts: usize,
    base_seed: u64,
) -> Vec<RankingRecord> {
    let total_jobs = train_states.len() + n_procgen;
    let records: Vec<Vec<RankingRecord>> = (0..total_jobs)
        .into_par_iter()
        .map(|job_i| {
            let jseed = base_seed ^ ((job_i as u64 + 1).wrapping_mul(0x517C_C1B7_2722_0A95));
            let mut b = if job_i < train_states.len() {
                train_states[job_i].fast_clone(jseed)
            } else {
                let pi = job_i - train_states.len();
                let tier = (pi % 3) as u8;
                let p_style = ((pi / 3) % 5) as u8;
                let e_family = ((pi / 15) % 6) as u8;
                generate_procedural_battle(jseed, tier, p_style, e_family)
            };

            let mut rng = FastRng::new(jseed ^ 0x1234_5678);
            let mut local_recs = Vec::with_capacity(nodes_per_battle);
            let mut macro_done_rounds = 0u32;
            let explore_reg = (rng.next_u64() % 4) as u8;

            for _step_round in 0..10 {
                let (ended, _) = is_battle_over(&b);
                if ended || local_recs.len() >= nodes_per_battle {
                    break;
                }
                start_new_round(&mut b);
                while let Some(u16_id) = b.pop_tq() {
                    let (e2, _) = is_battle_over(&b);
                    if e2 || local_recs.len() >= nodes_per_battle {
                        break;
                    }
                    let uid = u16_id as usize;
                    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].is_turn_done != 0 {
                        continue;
                    }
                    if b.actors[uid].wait_spent == 0 {
                        if !on_actor_turn_start(&mut b, uid) {
                            continue;
                        }
                    }

                    // Sample either a Macro Regime node (once per round on first Side-0 actor) OR an Atomic Candidate node
                    if b.actors[uid].side == 0 && local_recs.len() < nodes_per_battle {
                        let r_bit = 1u32 << (b.round.min(31));
                        let do_macro = (macro_done_rounds & r_bit) == 0 && (b.round <= 4 || rng.next_f32() < 0.35);
                        if do_macro {
                            macro_done_rounds |= r_bit;
                            let g = extract_public_graph(&b, uid, true);
                            let q4 = eval_regimes_crn_single(&b, n_crn_rollouts, 24, jseed ^ (b.round as u64 * 997));
                            local_recs.push(RankingRecord {
                                ent: g.ent_feats,
                                pair: g.pair_feats,
                                cand: g.cand_feats,
                                glob: g.global_feats,
                                q_vals: q4,
                                n_valid: 4,
                                is_macro: 1,
                            });
                        } else if rng.next_f32() < 0.22 {
                            let g = extract_public_graph(&b, uid, false);
                            if g.n_valid_cands >= 2 {
                                let qs = eval_candidates_crn_single(&b, uid, &g.cands, explore_reg, n_crn_rollouts, 24, jseed ^ ((b.round as u64) * 313 + uid as u64));
                                let mut q4 = [0.0f32; MAX_NN_CANDS];
                                for ci in 0..g.n_valid_cands.min(MAX_NN_CANDS) {
                                    q4[ci] = qs[ci];
                                }
                                // Keep high-signal or random baseline records
                                let mut q_min = 1e9f32;
                                let mut q_max = -1e9f32;
                                for ci in 0..g.n_valid_cands {
                                    q_min = q_min.min(q4[ci]);
                                    q_max = q_max.max(q4[ci]);
                                }
                                if (q_max - q_min) >= 4.0 || rng.next_f32() < 0.20 {
                                    local_recs.push(RankingRecord {
                                        ent: g.ent_feats,
                                        pair: g.pair_feats,
                                        cand: g.cand_feats,
                                        glob: g.global_feats,
                                        q_vals: q4,
                                        n_valid: g.n_valid_cands as u8,
                                        is_macro: 0,
                                    });
                                }
                            }
                        }
                    }

                    let rg = if b.actors[uid].side == 0 { explore_reg } else { REGIME_DEFAULT };
                    let mut sf = 0;
                    while b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 && b.actors[uid].ap >= 2 && sf < 10 {
                        sf += 1;
                        match step_actor_regime(&mut b, uid, rg) {
                            2 => { wait_actor_turn(&mut b, uid); break; }
                            0 => { b.actors[uid].is_turn_done = 1; break; }
                            _ => {}
                        }
                    }
                    if b.actors[uid].alive() && b.actors[uid].is_turn_done != 0 {
                        on_actor_turn_end(&mut b, uid);
                    }
                }
            }
            local_recs
        })
        .collect();

    records.into_iter().flatten().collect()
}

fn eval_regimes_crn_single(state: &FlatBattleState, n_rollouts: usize, max_rounds: u16, base_seed: u64) -> [f32; 4] {
    let mut out = [0.0f32; 4];
    for ri in 0..n_rollouts {
        let bseed = base_seed ^ ((ri as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
        let sync_seed = base_seed ^ ((ri as u64 + 1).wrapping_mul(104_729));
        let bel = state.clone_public_belief(bseed, true);
        for rg in 0..4usize {
            let mut b = bel.fast_clone(sync_seed);
            let (_, sc, _) = playout_battle(&mut b, rg as u8, REGIME_DEFAULT, max_rounds, sync_seed);
            out[rg] += sc;
        }
    }
    let denom = n_rollouts.max(1) as f32;
    for rg in 0..4 {
        out[rg] /= denom;
    }
    out
}

fn eval_candidates_crn_single(
    state: &FlatBattleState,
    root_uid: usize,
    cands: &[CandidateAction],
    fallback_regime: u8,
    n_rollouts: usize,
    max_rounds: u16,
    base_seed: u64,
) -> Vec<f32> {
    let k = cands.len();
    let mut out = vec![0.0f32; k];
    for ri in 0..n_rollouts {
        let bseed = base_seed ^ ((ri as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
        let sync_seed = base_seed ^ ((ri as u64 + 1).wrapping_mul(104_729));
        let bel = state.clone_public_belief(bseed, true);
        for ci in 0..k {
            let mut b = bel.fast_clone(sync_seed);
            if root_uid < b.n_actors && b.actors[root_uid].alive() {
                let res = execute_candidate_rs(&mut b, root_uid, &cands[ci], fallback_regime);
                if res == 2 { wait_actor_turn(&mut b, root_uid); }
                else if res == 0 { b.actors[root_uid].is_turn_done = 1; on_actor_turn_end(&mut b, root_uid); }
                else {
                    let mut sf = 0;
                    while b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done == 0 && b.actors[root_uid].ap >= 2 && sf < 8 {
                        sf += 1;
                        match step_actor_regime(&mut b, root_uid, fallback_regime) {
                            2 => { wait_actor_turn(&mut b, root_uid); break; }
                            0 => { b.actors[root_uid].is_turn_done = 1; break; }
                            _ => {}
                        }
                    }
                    if b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done != 0 {
                        on_actor_turn_end(&mut b, root_uid);
                    }
                }
            }
            let (_, sc, _) = playout_battle(&mut b, fallback_regime, REGIME_DEFAULT, max_rounds, sync_seed);
            out[ci] += sc;
        }
    }
    let denom = n_rollouts.max(1) as f32;
    for v in &mut out {
        *v /= denom;
    }
    out
}
