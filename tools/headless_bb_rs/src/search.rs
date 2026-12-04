//! 24-Core Rayon Parallel Belief-State IS-MCTS, Synchronized CRN Evaluators,
//! and Strictly-Public Perspective-Symmetric Entity-Graph Feature Extraction for RTX 4090 Training.

use crate::combat::*;
use crate::hex::{has_los, zoc_count_at};
use crate::ort_eval;
use crate::policy::*;
use crate::procgen::generate_procedural_battle;
use crate::state::*;
use rayon::prelude::*;
use std::time::Instant;

pub const MAX_NN_ACTORS: usize = 48;
pub const MAX_NN_CORPSES: usize = 8;
pub const MAX_NN_TERRAIN: usize = 8;
pub const MAX_NN_ENTITIES: usize = 64; // Gen 79: 48 balanced actors + 8 corpses + 8 terrain anchors
pub const F_ENT: usize = 40;
pub const F_PAIR: usize = 8;
pub const MAX_NN_CANDS: usize = 12;   // Gen 79 Phase 1: K_root = 12 multi-target / multi-tile root candidates
pub const INTERNAL_K_CHILD: usize = 5; // Gen 79 Phase 1: K_child = 5 internal 2-6 ply PUCT candidates
pub const F_CAND: usize = 32;
pub const F_GLOBAL: usize = 16;

/// Strictly public, perspective-normalized Entity-Graph + Corpse/Terrain + Candidate feature bundle (Gen 78 v3).
pub struct GraphSample {
    pub ent_feats: Vec<f32>,    // [MAX_NN_ENTITIES * F_ENT]
    pub pair_feats: Vec<f32>,   // [MAX_NN_ENTITIES * MAX_NN_ENTITIES * F_PAIR]
    pub cand_feats: Vec<f32>,   // [MAX_NN_CANDS * F_CAND]
    pub global_feats: Vec<f32>, // [F_GLOBAL]
    pub n_valid_ent: usize,     // Active non-padding token count (1..=64) for dynamic-N ONNX inference!
    pub n_valid_cands: usize,
    pub cands: Vec<CandidateAction>,
}

impl GraphSample {
    /// Pack active `[n_ent, F_ENT]` and `[n_ent, n_ent, F_PAIR]` tightly for dynamic-N ONNX inference.
    pub fn pack_dynamic_n(&self, target_n: usize) -> (Vec<f32>, Vec<f32>) {
        let n = target_n.clamp(1, MAX_NN_ENTITIES);
        let mut ent_c = vec![0.0f32; n * F_ENT];
        let copy_n = self.n_valid_ent.min(n);
        ent_c[..copy_n * F_ENT].copy_from_slice(&self.ent_feats[..copy_n * F_ENT]);

        let mut pair_c = vec![0.0f32; n * n * F_PAIR];
        for i in 0..copy_n {
            let src_row = (i * MAX_NN_ENTITIES) * F_PAIR;
            let dst_row = (i * n) * F_PAIR;
            pair_c[dst_row..dst_row + copy_n * F_PAIR]
                .copy_from_slice(&self.pair_feats[src_row..src_row + copy_n * F_PAIR]);
        }
        (ent_c, pair_c)
    }
}

/// Extract strictly public, perspective-normalized Entity-Graph features from `state`.
/// Always runs `clone_public_belief(0, false)` first so ZERO fog-hidden enemy OR corpse data can ever leak!
pub fn extract_public_graph(state: &FlatBattleState, root_uid: usize, mode_macro: bool) -> GraphSample {
    extract_public_graph_with_cands(state, root_uid, None, mode_macro)
}

/// Same as `extract_public_graph`, optionally reusing pre-generated `cands_override` (e.g., `K=5` internal PUCT nodes).
pub fn extract_public_graph_with_cands(
    state: &FlatBattleState,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    mode_macro: bool,
) -> GraphSample {
    // 1. Strip ALL hidden enemies & hidden corpses strictly outside Side-0 vision!
    let pub_s = state.clone_public_belief(0, false);

    // 2. Gather visible living actors with balanced two-sided quota & Enemy HVT priority!
    let mut eff_root = root_uid;
    if eff_root >= pub_s.n_actors || !pub_s.actors[eff_root].alive() || pub_s.actors[eff_root].tile < 0 {
        eff_root = 0;
        for i in 0..pub_s.n_actors {
            if pub_s.actors[i].alive() && !pub_s.actors[i].non_combatant() && pub_s.actors[i].side == 0 && pub_s.actors[i].tile >= 0 {
                eff_root = i;
                break;
            }
        }
    }
    let r_tile = if eff_root < pub_s.n_actors && pub_s.actors[eff_root].tile >= 0 {
        pub_s.actors[eff_root].tile
    } else {
        0
    };
    let rx = pub_s.map.pos_x[r_tile as usize] as f32;
    let ry = pub_s.map.pos_y[r_tile as usize] as f32;
    let rl = pub_s.map.levels[r_tile as usize] as f32;

    let mut has_root = false;
    let mut ally_pool: Vec<(usize, u8, i32)> = Vec::with_capacity(pub_s.n_actors);
    let mut foe_pool: Vec<(usize, u8, i32)> = Vec::with_capacity(pub_s.n_actors);
    for i in 0..pub_s.n_actors {
        let a = &pub_s.actors[i];
        if !a.alive() || a.non_combatant() || a.tile < 0 {
            continue;
        }
        let d = pub_s.map.tile_dist(r_tile, a.tile);
        if i == eff_root {
            has_root = true;
        } else if a.side == 0 {
            // Preserve Chief (0), core living/permanent units (1), then closest summons (2)
            let prio = if a.is_chief() { 0u8 } else if (a.flags & FL_SUMMON) == 0 { 1u8 } else { 2u8 };
            ally_pool.push((i, prio, d));
        } else {
            // Preserve enemy HVT casters & Champions FIRST (0), then HVT elites & ranged (1), then melee by dist (2)
            let prio = if (a.flags & FL_HVT_CASTER) != 0 || (a.effects & EFF_CHAMPION) != 0 {
                0u8
            } else if (a.flags & FL_HVT_ELITE) != 0 || a.is_ranged() {
                1u8
            } else {
                2u8
            };
            foe_pool.push((i, prio, d));
        }
    }
    ally_pool.sort_by(|x, y| x.1.cmp(&y.1).then(x.2.cmp(&y.2)).then(x.0.cmp(&y.0)));
    foe_pool.sort_by(|x, y| x.1.cmp(&y.1).then(x.2.cmp(&y.2)).then(x.0.cmp(&y.0)));

    let rem_slots = MAX_NN_ACTORS.saturating_sub(if has_root { 1 } else { 0 });
    let half_foe = 24usize;
    let mut take_foe = foe_pool.len().min(half_foe);
    let mut take_ally = ally_pool.len().min(rem_slots.saturating_sub(take_foe));
    let leftover = rem_slots.saturating_sub(take_foe + take_ally);
    if leftover > 0 {
        if foe_pool.len() > take_foe {
            let add_f = (foe_pool.len() - take_foe).min(leftover);
            take_foe += add_f;
        }
        let leftover2 = rem_slots.saturating_sub(take_foe + take_ally);
        if leftover2 > 0 && ally_pool.len() > take_ally {
            take_ally += (ally_pool.len() - take_ally).min(leftover2);
        }
    }

    let mut ents: Vec<(usize, i32)> = Vec::with_capacity(MAX_NN_ACTORS);
    if has_root {
        ents.push((eff_root, 0));
    }
    for &(uid, _, d) in ally_pool.iter().take(take_ally) {
        ents.push((uid, d));
    }
    for &(uid, _, d) in foe_pool.iter().take(take_foe) {
        ents.push((uid, d));
    }
    let n_actors_tok = ents.len();

    let mut uid_to_slot = [-1i16; MAX_ACTORS];
    let mut ent_feats = vec![0.0f32; MAX_NN_ENTITIES * F_ENT];
    let mut pair_feats = vec![0.0f32; MAX_NN_ENTITIES * MAX_NN_ENTITIES * F_PAIR];
    let mut global_feats = vec![0.0f32; F_GLOBAL];

    // Parallel metadata arrays for unified pairwise hex-edge computation across Actors + Corpses + Terrain!
    // (tile_idx, side_code: 0=ally, 1=foe, 2=neutral, min_r, max_r)
    let mut tok_meta: Vec<(i16, u8, i32, i32)> = Vec::with_capacity(MAX_NN_ENTITIES);

    let mut my_alive = 0.0f32;
    let mut foe_vis = 0.0f32;
    let mut my_ranged = 0.0f32;
    let mut foe_ranged = 0.0f32;
    let mut my_hp_s = 0.0f32;
    let mut foe_hp_s = 0.0f32;
    let mut my_arm_s = 0.0f32;
    let mut foe_arm_s = 0.0f32;
    let mut my_hg_n = 0.0f32;
    let mut foe_hg_n = 0.0f32;
    let mut min_front_d = 20.0f32;
    let mut cx_sum = 0.0f32;
    let mut cy_sum = 0.0f32;

    for (slot, &(uid, d_root)) in ents.iter().enumerate() {
        if uid < MAX_ACTORS {
            uid_to_slot[uid] = slot as i16;
        }
        let a = &pub_s.actors[uid];
        let is_ally = a.side == 0;
        let hp_p = a.hp_pct();
        let ba_p = (a.body_arm as f32) / (a.body_arm_max.max(1) as f32);
        let ha_p = (a.head_arm as f32) / (a.head_arm_max.max(1) as f32);
        let fat_p = (a.fat as f32) / (a.fat_max.max(1) as f32);
        let ap_p = (a.ap as f32) / 9.0;
        let zoc_n = (zoc_count_at(&pub_s, a.tile, a.side) as f32) / 4.0;
        let a_lvl = pub_s.map.levels[a.tile as usize] as f32;
        let lvl_n = (a_lvl - rl) / 3.0;
        let dmg_avg = 0.5 * ((a.dmg_min + a.dmg_max) as f32) / 100.0;

        let base = slot * F_ENT;
        ent_feats[base + 0] = if uid == eff_root { 1.0 } else { 0.0 };
        ent_feats[base + 1] = if is_ally { 1.0 } else { 0.0 };
        ent_feats[base + 2] = if !is_ally { 1.0 } else { 0.0 };
        ent_feats[base + 3] = hp_p.clamp(0.0, 2.0);
        ent_feats[base + 4] = ba_p.clamp(0.0, 1.0);
        ent_feats[base + 5] = ha_p.clamp(0.0, 1.0);
        ent_feats[base + 6] = fat_p.clamp(0.0, 1.0);
        ent_feats[base + 7] = ap_p.clamp(0.0, 1.5);
        ent_feats[base + 8] = (a.effective_msk() as f32 / 100.0).clamp(-0.5, 2.5);
        ent_feats[base + 9] = (a.effective_rsk() as f32 / 100.0).clamp(-0.5, 2.5);
        ent_feats[base + 10] = (a.effective_mdef(0) as f32 / 60.0).clamp(-1.0, 2.5);
        ent_feats[base + 11] = (a.effective_rdef(0) as f32 / 60.0).clamp(-1.0, 2.5);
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
        ent_feats[base + 36] = 0.0; // is_corpse_token
        ent_feats[base + 37] = 0.0; // is_terrain_token
        ent_feats[base + 38] = if a.possessed_turns > 0 || a.infusion_turns > 0 || a.is_lich() || (a.effects & (EFF_POSSESSED | EFF_INFUSED | EFF_PALE_DEAD_CMD)) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 39] = if a.curse_turns > 0 || a.prey_turns > 0 || a.knee_arrow_turns > 0 || a.daze_turns > 0 || a.stagger_turns > 0 || a.poison_turns > 0 || (a.effects & EFF_DISTRACTED) != 0 { 1.0 } else { 0.0 };

        tok_meta.push((a.tile, a.side, a.pri_min_r as i32, a.pri_max_r as i32));
        cx_sum += pub_s.map.pos_x[a.tile as usize] as f32;
        cy_sum += pub_s.map.pos_y[a.tile as usize] as f32;

        if is_ally {
            my_alive += 1.0;
            if a.is_ranged() { my_ranged += 1.0; }
            if a_lvl >= 1.0 { my_hg_n += 1.0; }
            my_hp_s += hp_p;
            my_arm_s += 0.5 * (ba_p + ha_p);
        } else {
            foe_vis += 1.0;
            if a.is_ranged() { foe_ranged += 1.0; }
            if a_lvl >= 1.0 { foe_hg_n += 1.0; }
            foe_hp_s += hp_p;
            foe_arm_s += 0.5 * (ba_p + ha_p);
            if (d_root as f32) < min_front_d {
                min_front_d = d_root as f32;
            }
        }
    }

    // 3. Gen 78 v3: Append up to `MAX_NN_CORPSES = 8` strictly-visible highest-value corpse tokens (side-neutral!)
    //    Prioritize corpses with nearby enemies (high CE/Raise leverage) + high HP/armor.
    let mut vis_corpses: Vec<(i16, i32)> = Vec::new();
    for t in 0..pub_s.map.n_tiles {
        if pub_s.corpse_tile[t] != 0 {
            let mut adj_any = 0i32;
            if pub_s.occ_actor[t] >= 0 { adj_any += 1; }
            for dir in 0..6 {
                let nb = pub_s.map.neighbors[t][dir];
                if nb >= 0 && pub_s.occ_actor[nb as usize] >= 0 {
                    adj_any += 1;
                }
            }
            let val = adj_any * 120 + (pub_s.corpse_max_hp[t] as i32) + (pub_s.corpse_armor[t] as i32) / 2;
            vis_corpses.push((t as i16, val));
        }
    }
    let n_vis_corpses_total = vis_corpses.len() as f32;
    vis_corpses.sort_by(|x, y| y.1.cmp(&x.1).then(x.0.cmp(&y.0)));
    let mut corpse_slots: Vec<(i16, i16)> = Vec::with_capacity(MAX_NN_CORPSES);
    for &(ct, _) in vis_corpses.iter().take(MAX_NN_CORPSES) {
        if tok_meta.len() >= MAX_NN_ENTITIES { break; }
        let slot = tok_meta.len();
        corpse_slots.push((ct, slot as i16));
        let base = slot * F_ENT;
        let ctu = ct as usize;
        let d_root = pub_s.map.tile_dist(r_tile, ct);
        ent_feats[base + 3] = (pub_s.corpse_max_hp[ctu] as f32 / 200.0).clamp(0.0, 2.0);
        ent_feats[base + 4] = (pub_s.corpse_armor[ctu] as f32 / 300.0).clamp(0.0, 2.0);
        ent_feats[base + 29] = if pub_s.occ_actor[ctu] >= 0 { 1.0 } else { 0.0 }; // occupied/camped flag
        ent_feats[base + 30] = (pub_s.map.levels[ctu] as f32 - rl) / 3.0;
        ent_feats[base + 31] = (d_root as f32 / 15.0).min(1.5);
        ent_feats[base + 36] = 1.0; // is_corpse_token!
        tok_meta.push((ct, 2, 0, 0));
    }

    // 4. Gen 78 v3: Append up to `MAX_NN_TERRAIN = 8` key High-Ground / Chokepoint terrain tokens near combat center (side-neutral!)
    let n_tot_act = (n_actors_tok.max(1)) as f32;
    let cx = cx_sum / n_tot_act;
    let cy = cy_sum / n_tot_act;
    let mut key_tiles: Vec<(i16, f32, u8)> = Vec::new();
    for t in 0..pub_s.map.n_tiles {
        if pub_s.map.static_blocked[t] != 0 { continue; }
        let tx = pub_s.map.pos_x[t] as f32;
        let ty = pub_s.map.pos_y[t] as f32;
        let d2 = (tx - cx) * (tx - cx) + (ty - cy) * (ty - cy);
        if d2 > 81.0 { continue; }
        let lvl = pub_s.map.levels[t];
        let mut adj_blk = 0u8;
        for dir in 0..6 {
            let nb = pub_s.map.neighbors[t][dir];
            if nb < 0 || pub_s.map.static_blocked[nb as usize] != 0 {
                adj_blk += 1;
            }
        }
        if lvl >= 1 || adj_blk >= 2 {
            let score = (lvl as f32) * 10.0 + (adj_blk as f32) * 3.5 - d2 * 0.12;
            key_tiles.push((t as i16, score, adj_blk));
        }
    }
    key_tiles.sort_by(|x, y| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal).then(x.0.cmp(&y.0)));
    let mut picked_terrain: Vec<i16> = Vec::with_capacity(MAX_NN_TERRAIN);
    for &(tt, _, adj_blk) in &key_tiles {
        if picked_terrain.len() >= MAX_NN_TERRAIN || tok_meta.len() >= MAX_NN_ENTITIES { break; }
        if picked_terrain.iter().any(|&pt| pub_s.map.tile_dist(pt, tt) <= 1) {
            continue;
        }
        picked_terrain.push(tt);
        let slot = tok_meta.len();
        let base = slot * F_ENT;
        let ttu = tt as usize;
        let d_root = pub_s.map.tile_dist(r_tile, tt);
        ent_feats[base + 29] = (adj_blk as f32) / 4.0;
        ent_feats[base + 30] = (pub_s.map.levels[ttu] as f32 - rl) / 3.0;
        ent_feats[base + 31] = (d_root as f32 / 15.0).min(1.5);
        ent_feats[base + 32] = if pub_s.map.bad_terrain[ttu] != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 33] = if pub_s.map.hides_entity[ttu] != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 37] = 1.0; // is_terrain_token!
        tok_meta.push((tt, 2, 0, 0));
    }
    let n_ent = tok_meta.len().max(1);

    // 5. Pairwise relative hex geometry / LoS / range edge tensor [N, N, F_PAIR] across ALL tokens (Actors + Corpses + Terrain!)
    for i in 0..tok_meta.len() {
        let (ti, si, min_ri, max_ri) = tok_meta[i];
        let xi = pub_s.map.pos_x[ti as usize] as f32 - rx;
        let yi = pub_s.map.pos_y[ti as usize] as f32 - ry;
        let li = pub_s.map.levels[ti as usize] as f32;
        for j in 0..tok_meta.len() {
            let (tj, sj, _, _) = tok_meta[j];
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
            pair_feats[off + 6] = if si == 2 || sj == 2 { 0.0 } else if si == sj { 1.0 } else { -1.0 };
            pair_feats[off + 7] = if si < 2 && sj < 2 && d >= min_ri && d <= max_ri { 1.0 } else { 0.0 };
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
    global_feats[12] = (n_vis_corpses_total / 8.0).min(2.0);
    global_feats[13] = (pub_s.oath as f32) / 2.0;
    global_feats[14] = my_hg_n / my_alive.max(1.0);
    global_feats[15] = foe_hg_n / foe_vis.max(1.0);

    // 6. Build candidates (either pre-supplied internal cands, 4 Macro Regimes R0..R3, or up to K=12 Atomic Candidates)
    let cands: Vec<CandidateAction> = if let Some(co) = cands_override {
        co.iter().copied().take(MAX_NN_CANDS).collect()
    } else if mode_macro {
        (0..4u8)
            .map(|rg| CandidateAction { kind: 20 + rg, dest_tile: r_tile, target_uid: -1, prio_q: 100 - rg as i16 })
            .collect()
    } else {
        generate_candidates_rs(&pub_s, eff_root, MAX_NN_CANDS)
    };

    let mut cand_feats = vec![0.0f32; MAX_NN_CANDS * F_CAND];
    let n_valid = cands.len().min(MAX_NN_CANDS);
    let root_a = &pub_s.actors[eff_root.min(pub_s.n_actors.saturating_sub(1))];
    let pri = AttackProfile::primary_of(root_a);

    for ci in 0..n_valid {
        let c = &cands[ci];
        let base = ci * F_CAND;
        let bucket = match c.kind {
            0 => 0,                  // default base
            1 => 1,                  // wait
            2 => 2,                  // recover
            3 | 4 => 3,              // indom / adren
            5 | 14 | 18 | 19 => 4,   // shieldwall / rotation / cover_ally / footwork
            6 | 17 | 34 => 5,        // net / arrow_knee / pocket_sand
            7 | 8 | 9 | 32 | 33 => 6,// disarm / stun / push / shield_bash / split_shield
            10 | 11 | 12 | 13 => 7,  // alt attack / decap / take_aim / aimed_shot
            20 => 8,                 // macro R0
            21 => 9,                 // macro R1
            22 => 10,                // macro R2
            23 => 11,                // macro R3
            15 | 16 => 4,            // move_cover / move_flank
            24 | 25 | 26 => 7,       // mentor summon / raise / CE
            _ => 6,                  // mentor curse / weaken / infuse / possess / reforge
        };
        cand_feats[base + bucket] = 1.0;
        cand_feats[base + 12] = 1.0; // valid flag

        let mut tgt_slot: i16 = -1;
        let mut is_corpse_tgt: f32 = 0.0;
        let mut geom_tile: i16 = c.dest_tile;

        if c.target_uid >= 0 && (c.target_uid as usize) < pub_s.n_actors && root_a.tile >= 0 {
            let tu = c.target_uid as usize;
            let ta = &pub_s.actors[tu];
            if ta.alive() && ta.tile >= 0 {
                let d = pub_s.map.tile_dist(root_a.tile, ta.tile);
                let hc = calc_hitchance(&pub_s, eff_root, tu, &pri) as f32 * 0.01;
                let (ehp, earm) = expected_damage_against(&pub_s, eff_root, tu, &pri);
                cand_feats[base + 13] = 1.0;
                cand_feats[base + 14] = ta.hp_pct().clamp(0.0, 2.0);
                cand_feats[base + 15] = ((ta.body_arm + ta.head_arm) as f32 / 500.0).clamp(0.0, 1.5);
                cand_feats[base + 16] = (enemy_threat_score(ta) / 100.0).clamp(0.0, 1.5);
                cand_feats[base + 17] = (d as f32 / 10.0).clamp(0.0, 1.5);
                cand_feats[base + 18] = hc.clamp(0.0, 1.0);
                cand_feats[base + 19] = ((ehp + earm * 0.3) / (ta.hp.max(1) as f32)).clamp(0.0, 2.0);
                if tu < MAX_ACTORS && uid_to_slot[tu] >= 0 {
                    tgt_slot = uid_to_slot[tu];
                }
                if geom_tile < 0 || geom_tile == root_a.tile {
                    geom_tile = ta.tile;
                }
            }
        }
        if c.dest_tile >= 0 && (c.dest_tile as usize) < pub_s.map.n_tiles {
            let dtu = c.dest_tile as usize;
            cand_feats[base + 20] = ((pub_s.map.levels[dtu] as f32 - rl) / 3.0).clamp(-1.5, 1.5);
            cand_feats[base + 21] = ((zoc_count_at(&pub_s, c.dest_tile, root_a.side) as f32) / 4.0).clamp(0.0, 2.0);
            cand_feats[base + 22] = if pub_s.corpse_tile[dtu] != 0 {
                ((pub_s.corpse_max_hp[dtu] as f32) / 200.0).clamp(0.2, 2.0)
            } else {
                0.0
            };
            // For corpse-targeted actions (mentor_raise=25, mentor_ce=26), bind exact corpse token slot!
            if tgt_slot < 0 && (c.kind == 25 || c.kind == 26) {
                for &(ct, sl) in &corpse_slots {
                    if ct == c.dest_tile {
                        tgt_slot = sl;
                        is_corpse_tgt = 1.0;
                        break;
                    }
                }
            }
        }
        cand_feats[base + 23] = ((c.kind.min(35)) as f32) / 36.0;
        // Gen 78 v3: Exact Target Token Gather index + Destination Geometry features!
        cand_feats[base + 24] = if tgt_slot >= 0 { (tgt_slot as f32) / 64.0 } else { 0.0 };
        cand_feats[base + 25] = if tgt_slot >= 0 { 1.0 } else { 0.0 };
        if geom_tile >= 0 && (geom_tile as usize) < pub_s.map.n_tiles {
            let gtu = geom_tile as usize;
            let gx = pub_s.map.pos_x[gtu] as f32;
            let gy = pub_s.map.pos_y[gtu] as f32;
            cand_feats[base + 26] = ((gx - rx) / 15.0).clamp(-1.5, 1.5);
            cand_feats[base + 27] = ((gy - ry) / 15.0).clamp(-1.5, 1.5);
            let mut adj_allies = 0i32;
            let mut adj_foes = 0i32;
            let mut free_nbs = 0i32;
            if pub_s.occ_actor[gtu] >= 0 {
                let ou = pub_s.occ_actor[gtu] as usize;
                if pub_s.actors[ou].alive() && pub_s.actors[ou].side != root_a.side {
                    adj_foes += 1;
                }
            }
            for dir in 0..6 {
                let nb = pub_s.map.neighbors[gtu][dir];
                if nb < 0 { continue; }
                let nbu = nb as usize;
                if pub_s.occ_actor[nbu] >= 0 {
                    let ou = pub_s.occ_actor[nbu] as usize;
                    if pub_s.actors[ou].alive() {
                        if pub_s.actors[ou].side == root_a.side {
                            if ou != eff_root { adj_allies += 1; }
                        } else {
                            adj_foes += 1;
                        }
                    }
                } else if pub_s.map.static_blocked[nbu] == 0 {
                    free_nbs += 1;
                }
            }
            cand_feats[base + 28] = (adj_allies as f32 / 4.0).clamp(0.0, 1.5);
            cand_feats[base + 29] = (adj_foes as f32 / 4.0).clamp(0.0, 2.0);
            cand_feats[base + 30] = (free_nbs as f32 / 6.0).clamp(0.0, 1.0);
        }
        cand_feats[base + 31] = is_corpse_tgt;
    }

    GraphSample {
        ent_feats,
        pair_feats,
        cand_feats,
        global_feats,
        n_valid_ent: n_ent,
        n_valid_cands: n_valid,
        cands,
    }
}

/// Fast value-only public graph extraction (skips candidate generation for Wave-Batched ONNX Value Leaf Cutoff!).
pub fn extract_public_value_compact(state: &FlatBattleState) -> (Vec<f32>, Vec<f32>, [f32; F_GLOBAL], usize) {
    let g = extract_public_graph(state, 0, true);
    let n = g.n_valid_ent;
    let (mut ent_c, pair_c) = g.pack_dynamic_n(n);
    // Zero out root indicator & oath to match antisymmetric value head training distribution
    for s in 0..n {
        ent_c[s * F_ENT] = 0.0;
    }
    let mut glob = [0.0f32; F_GLOBAL];
    glob.copy_from_slice(&g.global_feats);
    glob[13] = 0.0;
    (ent_c, pair_c, glob, n)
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
                    let mut did_wait = false;
                    while b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done == 0 && b.actors[root_uid].can_continue_turn() && safety < 8 {
                        safety += 1;
                        match step_actor_regime(&mut b, root_uid, fallback_regime) {
                            2 => { wait_actor_turn(&mut b, root_uid); did_wait = true; break; }
                            0 => { b.actors[root_uid].is_turn_done = 1; break; }
                            _ => {}
                        }
                    }
                    if !did_wait && b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done == 0 {
                        b.actors[root_uid].is_turn_done = 1;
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

/// Real-Time Multi-Unit Belief-State PUCT IS-MCTS with Paired-CRN LCB gating and strict `<= 300ms` cap!
pub struct ISMCTSResult {
    pub best_idx: usize,
    pub best_cand: CandidateAction,
    pub cands: Vec<CandidateAction>,
    pub cand_q: Vec<f32>,
    pub cand_diff: Vec<f32>,
    pub cand_se: Vec<f32>,
    pub cand_lcb: Vec<f32>,
    pub cand_visits: Vec<u32>,
    pub total_sims: u32,
    pub max_depth_reached: u8,
    pub min_nodes_expanded: u32,
    pub min_counter_activations: u32,
    pub elapsed_ms: f64,
}

/// Strictly-public, faction-agnostic predicate identifying actively threatening Enemy High-Value Threat (HVT) units
/// that warrant adversarial Min-node branching (Champions, Assassins/Desert Devils, Necromancers,
/// Goblin Shamans, heavy 2H elites >=75 dmg, Unholds/Lindwurms/Schrats within strike/spell threat range).
#[inline]
pub fn is_enemy_min_hvt_in_state(b: &FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    let a = &b.actors[uid];
    if !a.alive() || a.non_combatant() || a.is_summon() || a.is_stunned() || a.morale == MORALE_FLEEING {
        return false;
    }
    let is_caster = (a.flags & FL_HVT_CASTER) != 0;
    let is_hvt = is_caster
        || (a.effects & (EFF_CHAMPION | EFF_UNHOLD_RACIAL)) != 0
        || (a.flags & FL_HVT_ELITE) != 0
        || (a.is_2h() && !a.is_ranged() && a.dmg_max >= 75);
    if !is_hvt {
        return false;
    }
    let max_threat_r = if is_caster { 8 } else { (a.pri_max_r as i32) + 3 };
    for i in 0..b.n_actors {
        let al = &b.actors[i];
        if al.alive() && !al.non_combatant() && al.side != a.side {
            if b.map.tile_dist(a.tile, al.tile) <= max_threat_r {
                return true;
            }
        }
    }
    false
}

/// Arena-indexed adversarial PUCT tree node for 2-6 ply multi-unit search with variance tracking (`q_sq`).
/// Supports both Side-0 Max nodes (`is_min_node == false`) and Side-1 Enemy HVT Min nodes (`is_min_node == true`).
struct PuctNode {
    actor_uid: usize,
    is_min_node: bool,
    cands: Vec<CandidateAction>,
    priors: Vec<f32>,
    q_sum: Vec<f64>,
    q_sq: Vec<f64>,
    visits: Vec<u32>,
    children: Vec<Option<usize>>,
    total_visits: u32,
}

impl PuctNode {
    fn new(actor_uid: usize, cands: Vec<CandidateAction>, priors_opt: Option<&[f32]>) -> Self {
        Self::new_with_side(actor_uid, cands, priors_opt, false)
    }

    fn new_with_side(actor_uid: usize, cands: Vec<CandidateAction>, priors_opt: Option<&[f32]>, is_min_node: bool) -> Self {
        let k = cands.len().max(1);
        let priors: Vec<f32> = match priors_opt {
            Some(p) if !p.is_empty() => {
                let mut v = Vec::with_capacity(k);
                let mut s = 0.0f32;
                for i in 0..k {
                    let pv = if i < p.len() {
                        p[i].max(0.02)
                    } else {
                        ((cands[i].prio_q as f32 - 60.0).max(5.0) / 100.0).clamp(0.05, 0.35)
                    };
                    v.push(pv);
                    s += pv;
                }
                for x in &mut v { *x /= s.max(1e-6); }
                v
            }
            _ => {
                let mut v = Vec::with_capacity(k);
                let mut s = 0.0f32;
                for c in &cands {
                    let w = if c.kind == 0 { 1.35 } else { ((c.prio_q as f32 - 55.0).max(10.0) / 40.0).clamp(0.25, 1.50) };
                    v.push(w);
                    s += w;
                }
                for x in &mut v { *x /= s.max(1e-6); }
                v
            }
        };
        Self {
            actor_uid,
            is_min_node,
            cands,
            priors,
            q_sum: vec![0.0; k],
            q_sq: vec![0.0; k],
            visits: vec![0; k],
            children: vec![None; k],
            total_visits: 0,
        }
    }

    #[inline]
    fn select_puct(&self, c_puct: f64) -> usize {
        let k = self.cands.len();
        if self.total_visits == 0 {
            let mut best_i = 0usize;
            let mut best_p = self.priors[0];
            for i in 1..k {
                if self.priors[i] > best_p {
                    best_p = self.priors[i];
                    best_i = i;
                }
            }
            return best_i;
        }
        // AlphaZero First Play Urgency (FPU): Max maximizes Q+U (FPU = parent_q - 14); Min minimizes Q-U (FPU = parent_q + 10).
        let mut tot_q = 0.0f64;
        for i in 0..k {
            tot_q += self.q_sum[i];
        }
        let parent_q = tot_q / (self.total_visits as f64);
        let sqrt_n = (self.total_visits as f64).sqrt();
        if self.is_min_node {
            let fpu_q = parent_q + 10.0;
            let mut best_i = 0usize;
            let mut best_l = f64::INFINITY;
            for i in 0..k {
                let q = if self.visits[i] > 0 {
                    self.q_sum[i] / (self.visits[i] as f64)
                } else {
                    fpu_q
                };
                let u = c_puct * (self.priors[i] as f64) * sqrt_n / (1.0 + self.visits[i] as f64);
                let sc = q - u;
                if sc < best_l {
                    best_l = sc;
                    best_i = i;
                }
            }
            best_i
        } else {
            let fpu_q = parent_q - 14.0;
            let mut best_i = 0usize;
            let mut best_u = f64::NEG_INFINITY;
            for i in 0..k {
                let q = if self.visits[i] > 0 {
                    self.q_sum[i] / (self.visits[i] as f64)
                } else {
                    fpu_q
                };
                let u = c_puct * (self.priors[i] as f64) * sqrt_n / (1.0 + self.visits[i] as f64);
                let sc = q + u;
                if sc > best_u {
                    best_u = sc;
                    best_i = i;
                }
            }
            best_i
        }
    }

    /// Statistically-gated pure exploit selector for Stage 2 Paired-CRN verification!
    /// - Max node: deviates from internal `arm 0` only when `(mi - m0) - 1.25 * comb_se >= 8.0` (`visits >= 8`).
    /// - Min node (Enemy HVT): chooses worst-case lethal counter-action when `(m0 - mi) - 1.10 * comb_se >= 10.0` (`visits >= 3`).
    #[inline]
    fn select_exploit(&self) -> usize {
        let k = self.cands.len();
        let min_tot = if self.is_min_node { 6 } else { 12 };
        let min_n0 = if self.is_min_node { 2 } else { 4 };
        if self.total_visits < min_tot || self.visits[0] < min_n0 {
            return 0;
        }
        let n0 = self.visits[0] as f64;
        let m0 = self.q_sum[0] / n0;
        let v0 = ((self.q_sq[0] - n0 * m0 * m0) / (n0 - 1.0)).max(0.0);
        let se0_sq = v0 / n0;

        let mut best_i = 0usize;
        let mut best_lcb = 0.0f64;
        let min_ni = if self.is_min_node { 3 } else { 8 };
        let z_req = if self.is_min_node { 1.10 } else { 1.25 };
        let m_req = if self.is_min_node { 10.0 } else { 8.0 };
        for i in 1..k {
            if self.visits[i] < min_ni {
                continue;
            }
            let ni = self.visits[i] as f64;
            let mi = self.q_sum[i] / ni;
            let vi = ((self.q_sq[i] - ni * mi * mi) / (ni - 1.0)).max(0.0);
            let sei_sq = vi / ni;
            let comb_se = (se0_sq + sei_sq).sqrt();
            let raw_adv = if self.is_min_node { m0 - mi } else { mi - m0 };
            let lcb_adv = raw_adv - z_req * comb_se;
            if lcb_adv >= m_req && lcb_adv > best_lcb {
                best_lcb = lcb_adv;
                best_i = i;
            }
        }
        best_i
    }

    /// Stage-2 Enemy HVT Min-node selector with rapid 2-visit probing + zero-bias symmetry guard!
    #[inline]
    fn select_min_stage2(&self, allow_exploit: bool, allow_probe: bool) -> usize {
        if allow_probe {
            let mut min_v = u32::MAX;
            let mut pick = 0usize;
            for i in 0..self.cands.len() {
                if self.visits[i] < min_v {
                    min_v = self.visits[i];
                    pick = i;
                }
            }
            if min_v < 2 {
                return pick;
            }
        }
        if !allow_exploit {
            return 0;
        }
        self.select_exploit()
    }
}

/// Sync `b.rng` per `(round, uid, wait_spent)` identically to `playout_battle_with_deadline`
/// so CRN trajectories NEVER desynchronize when stopping at different tree depths!
#[inline]
fn sync_actor_rng(b: &mut FlatBattleState, sync_seed: u64, uid: usize) {
    if sync_seed != 0 && uid < b.n_actors {
        let s = sync_seed
            ^ ((b.round as u64).wrapping_mul(1_000_003))
            ^ ((uid as u64).wrapping_mul(9176))
            ^ ((b.actors[uid].wait_spent as u64).wrapping_mul(31337));
        b.rng = FastRng::new(s);
    }
}

/// Complete an already-popped, already-started actor's full turn cleanly under `regime`
/// so stopping PUCT descent at `max_depth` or unexpanded edges NEVER drops a popped ally's turn!
#[inline]
fn finish_popped_actor_turn(b: &mut FlatBattleState, uid: usize, regime: u8, sync_seed: u64) {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].is_turn_done != 0 {
        return;
    }
    sync_actor_rng(b, sync_seed, uid);
    let mut sf = 0;
    let mut did_wait = false;
    while b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 && b.actors[uid].can_continue_turn() && sf < 10 {
        sf += 1;
        let (e2, _) = is_battle_over(b);
        if e2 {
            return;
        }
        match step_actor_regime(b, uid, regime) {
            2 => { wait_actor_turn(b, uid); did_wait = true; break; }
            0 => { b.actors[uid].is_turn_done = 1; break; }
            _ => {}
        }
    }
    if !did_wait && b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 {
        b.actors[uid].is_turn_done = 1;
    }
    if b.actors[uid].alive() && b.actors[uid].is_turn_done != 0 {
        on_actor_turn_end(b, uid);
    }
}

/// Execute `cand` for `uid`, finish `uid`'s remaining AP under its side's regime, then step intervening
/// actors until the next meaningful Side-0 decision fork OR Side-1 Enemy HVT Min-node fork arrives!
/// Returns `Some((next_uid, is_min_node))`.
fn step_and_advance_to_next_decision(
    b: &mut FlatBattleState,
    uid: usize,
    cand: &CandidateAction,
    fallback_regime: u8,
    sync_seed: u64,
    enable_enemy_min_nodes: bool,
    t0: Instant,
    wall_cap_ms: u64,
) -> Option<(usize, bool)> {
    if uid < b.n_actors && b.actors[uid].alive() {
        let act_rg = if b.actors[uid].side == 0 { fallback_regime } else { REGIME_DEFAULT };
        sync_actor_rng(b, sync_seed, uid);
        let res = execute_candidate_rs(b, uid, cand, act_rg);
        if res == 2 {
            wait_actor_turn(b, uid);
        } else if res == 0 {
            b.actors[uid].is_turn_done = 1;
            on_actor_turn_end(b, uid);
        } else {
            let mut sf = 0;
            let mut did_wait = false;
            while b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 && b.actors[uid].can_continue_turn() && sf < 8 {
                sf += 1;
                match step_actor_regime(b, uid, act_rg) {
                    2 => { wait_actor_turn(b, uid); did_wait = true; break; }
                    0 => { b.actors[uid].is_turn_done = 1; break; }
                    _ => {}
                }
            }
            if !did_wait && b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 {
                b.actors[uid].is_turn_done = 1;
            }
            if b.actors[uid].alive() && b.actors[uid].is_turn_done != 0 {
                on_actor_turn_end(b, uid);
            }
        }
    }

    // Advance turn queue until next Side-0 tactical fork OR Side-1 Enemy HVT Min-node fork!
    let mut actors_stepped = 0usize;
    while actors_stepped < 36 {
        if (t0.elapsed().as_millis() as u64) >= wall_cap_ms {
            return None;
        }
        let (ended, _) = is_battle_over(b);
        if ended || b.round >= 25 {
            return None;
        }
        if b.tq_head >= b.tq_tail {
            if sync_seed != 0 {
                b.rng = FastRng::new(sync_seed ^ ((b.round as u64 + 1).wrapping_mul(1_000_003)) ^ 0x5A5A5A);
            }
            start_new_round(b);
            continue;
        }
        let u16_id = match b.pop_tq() {
            Some(x) => x,
            None => continue,
        };
        let nu = u16_id as usize;
        if nu >= b.n_actors || !b.actors[nu].alive() || b.actors[nu].is_turn_done != 0 {
            continue;
        }
        actors_stepped += 1;
        sync_actor_rng(b, sync_seed, nu);
        if b.actors[nu].wait_spent == 0 {
            if !on_actor_turn_start(b, nu) {
                continue;
            }
        }
        if b.actors[nu].side == 0 && (b.actors[nu].ap >= 4 || b.actors[nu].can_second_wind_wait()) {
            let cc = generate_candidates_rs(b, nu, 2);
            if cc.len() >= 2 {
                return Some((nu, false));
            }
        } else if enable_enemy_min_nodes && b.actors[nu].side == 1 && b.actors[nu].ap >= 4 && is_enemy_min_hvt_in_state(b, nu) {
            let cc = generate_enemy_min_cands_rs(b, nu, 2);
            if cc.len() >= 2 {
                return Some((nu, true));
            }
        }
        // Resolve non-HVT enemy (or trivial ally) cleanly
        let rg = if b.actors[nu].side == 0 { fallback_regime } else { REGIME_DEFAULT };
        finish_popped_actor_turn(b, nu, rg, sync_seed);
    }
    None
}

/// Batch-evaluate 4090 GPU FP16 Policy Priors for newly expanded internal Max (`K <= 5`) and perspective-flipped
/// Enemy HVT Min (`K <= 6 -> pruned to base + Top-2`) PUCT nodes in ONE single GPU batch (~1.1 ms!).
fn batch_eval_policy_priors_ort(
    reqs: &[(&FlatBattleState, usize, &[CandidateAction], bool)],
) -> Option<Vec<Vec<f32>>> {
    let bsz = reqs.len();
    if bsz == 0 {
        return Some(Vec::new());
    }
    let samples: Vec<(Vec<f32>, Vec<f32>, Vec<f32>, Vec<f32>, usize, usize)> = reqs
        .par_iter()
        .map(|&(st, uid, cands, is_min)| {
            let g = if is_min {
                let mut fl = st.fast_clone(0);
                fl.flip_perspective();
                extract_public_graph_with_cands(&fl, uid, Some(cands), false)
            } else {
                extract_public_graph_with_cands(st, uid, Some(cands), false)
            };
            let n = g.n_valid_ent.clamp(1, MAX_NN_ENTITIES);
            let (ec, pc) = g.pack_dynamic_n(n);
            (ec, pc, g.cand_feats, g.global_feats, n, cands.len().min(MAX_NN_CANDS))
        })
        .collect();

    let n_max = samples.iter().map(|x| x.4).max().unwrap_or(1).clamp(1, MAX_NN_ENTITIES);
    let mut ent_batch = vec![0.0f32; bsz * n_max * F_ENT];
    let mut pair_batch = vec![0.0f32; bsz * n_max * n_max * F_PAIR];
    let mut cand_batch = vec![0.0f32; bsz * MAX_NN_CANDS * F_CAND];
    let mut glob_batch = vec![0.0f32; bsz * F_GLOBAL];

    for (bi, (e, p, c, g, ni, _)) in samples.iter().enumerate() {
        let n_copy = (*ni).min(n_max);
        let e_off = bi * n_max * F_ENT;
        ent_batch[e_off..e_off + n_copy * F_ENT].copy_from_slice(&e[..n_copy * F_ENT]);

        let p_off = bi * n_max * n_max * F_PAIR;
        for row in 0..n_copy {
            let sr = row * (*ni) * F_PAIR;
            let dr = p_off + row * n_max * F_PAIR;
            pair_batch[dr..dr + n_copy * F_PAIR].copy_from_slice(&p[sr..sr + n_copy * F_PAIR]);
        }

        let c_off = bi * MAX_NN_CANDS * F_CAND;
        cand_batch[c_off..c_off + MAX_NN_CANDS * F_CAND].copy_from_slice(&c[..MAX_NN_CANDS * F_CAND]);

        let g_off = bi * F_GLOBAL;
        glob_batch[g_off..g_off + F_GLOBAL].copy_from_slice(&g[..F_GLOBAL]);
    }

    let (logits_all, _) =
        ort_eval::eval_policy_batch(&ent_batch, &pair_batch, &cand_batch, &glob_batch, bsz, n_max, MAX_NN_CANDS).ok()?;

    let temp = 1.25f32;
    let mut out = Vec::with_capacity(bsz);
    for (bi, (_, _, _, _, _, ki)) in samples.iter().enumerate() {
        let k = (*ki).max(1);
        let base = bi * MAX_NN_CANDS;
        let mut mx = f32::NEG_INFINITY;
        for j in 0..k {
            let v = logits_all[base + j] / temp;
            if v > mx { mx = v; }
        }
        let mut probs = Vec::with_capacity(k);
        let mut s = 0.0f32;
        for j in 0..k {
            let e = ((logits_all[base + j] / temp) - mx).exp();
            probs.push(e);
            s += e;
        }
        for p in &mut probs { *p /= s.max(1e-9); }
        // Apply mild safety floor so baseline arm 0 and legal alternatives are never starved
        let mut s2 = 0.0f32;
        for (j, p) in probs.iter_mut().enumerate() {
            let fl = if j == 0 { 0.12f32 } else { 0.03f32 };
            *p = p.max(fl);
            s2 += *p;
        }
        for p in &mut probs { *p /= s2.max(1e-9); }
        out.push(probs);
    }
    Some(out)
}

/// Evaluate a batch of non-terminal leaf states using Rust `ort` antisymmetric Value-Only ONNX model (dynamic-N).
fn batch_eval_leaf_values_ort(leaf_states: &[&FlatBattleState]) -> Option<Vec<f32>> {
    let bsz = leaf_states.len();
    if bsz == 0 {
        return Some(Vec::new());
    }
    // Extract compact public graphs in parallel across 24 Rayon cores
    let extracted: Vec<(Vec<f32>, Vec<f32>, [f32; F_GLOBAL], usize)> = leaf_states
        .par_iter()
        .map(|st| extract_public_value_compact(st))
        .collect();
    let n_max = extracted.iter().map(|x| x.3).max().unwrap_or(1).clamp(1, MAX_NN_ENTITIES);

    let mut ent_batch = vec![0.0f32; bsz * n_max * F_ENT];
    let mut pair_batch = vec![0.0f32; bsz * n_max * n_max * F_PAIR];
    let mut glob_batch = vec![0.0f32; bsz * F_GLOBAL];

    for (bi, (e, p, g, n_i)) in extracted.iter().enumerate() {
        let ni = (*n_i).min(n_max);
        let e_off = bi * n_max * F_ENT;
        ent_batch[e_off..e_off + ni * F_ENT].copy_from_slice(&e[..ni * F_ENT]);

        let p_off = bi * n_max * n_max * F_PAIR;
        for row in 0..ni {
            let src_r = row * ni * F_PAIR;
            let dst_r = p_off + row * n_max * F_PAIR;
            pair_batch[dst_r..dst_r + ni * F_PAIR].copy_from_slice(&p[src_r..src_r + ni * F_PAIR]);
        }
        let g_off = bi * F_GLOBAL;
        glob_batch[g_off..g_off + F_GLOBAL].copy_from_slice(g);
    }

    ort_eval::eval_value_batch(&ent_batch, &pair_batch, &glob_batch, bsz, n_max).ok()
}

/// Convert antisymmetric `v in [-1, 1]` back to Battle Brothers score scale matching `tanh(Q / 150.0)`.
#[inline]
fn value_to_bb_score(v: f32) -> f32 {
    let vc = (v * 0.94).clamp(-0.94, 0.94);
    150.0 * vc.atanh()
}

/// Result of descending one trajectory through an existing adversarial PUCT arena until hitting a frontier/terminal/max-depth.
struct DescendResult {
    state: FlatBattleState,
    path: Vec<(usize, usize)>,
    depth: u8,
    is_terminal: bool,
    term_score: f32,
    pending_expand: Option<(usize, usize, usize, bool, Vec<CandidateAction>)>, // (parent_node, parent_arm, next_uid, is_min_node, child_cands)
}

/// Descend through existing Max/Min PUCT nodes up to `max_depth`, stopping at the first unexpanded fork
/// so ALL newly created Max (`K=5`) and Enemy HVT Min (`K=6 -> base+Top-2`) nodes across the wave are prior-scored
/// in ONE 4090 FP16 GPU batch!
fn descend_puct_to_frontier(
    arena: &[PuctNode],
    belief_state: &FlatBattleState,
    forced_root_arm: usize,
    fallback_regime: u8,
    sync_seed: u64,
    c_puct_internal: f64,
    max_depth: u8,
    exploit_only: bool,
    enable_enemy_min_nodes: bool,
    allow_min_exploit: bool,
    allow_min_probe: bool,
    t0: Instant,
    wall_cap_ms: u64,
) -> DescendResult {
    let mut b = belief_state.fast_clone(sync_seed);
    let root_uid = arena[0].actor_uid;
    if b.tq_head < b.tq_tail && (b.turn_queue[b.tq_head] as usize) == root_uid {
        b.tq_head += 1;
    }

    let mut path: Vec<(usize, usize)> = Vec::with_capacity(max_depth as usize + 1);
    let mut cur_node = 0usize;
    let mut depth = 0u8;
    let mut pending_expand: Option<(usize, usize, usize, bool, Vec<CandidateAction>)> = None;

    loop {
        let act_idx = if cur_node == 0 {
            forced_root_arm
        } else if exploit_only {
            if arena[cur_node].is_min_node {
                arena[cur_node].select_min_stage2(allow_min_exploit, allow_min_probe)
            } else {
                arena[cur_node].select_exploit()
            }
        } else {
            arena[cur_node].select_puct(c_puct_internal)
        };
        let act_uid = arena[cur_node].actor_uid;
        let act_cand = arena[cur_node].cands[act_idx];
        path.push((cur_node, act_idx));
        depth += 1;

        let next_dec = step_and_advance_to_next_decision(
            &mut b, act_uid, &act_cand, fallback_regime, sync_seed, enable_enemy_min_nodes, t0, wall_cap_ms,
        );
        if depth >= max_depth || next_dec.is_none() {
            if let Some((nu, is_min)) = next_dec {
                let rg = if is_min { REGIME_DEFAULT } else { fallback_regime };
                finish_popped_actor_turn(&mut b, nu, rg, sync_seed);
            }
            break;
        }
        let (next_uid, is_min) = next_dec.unwrap();
        if let Some(child_idx) = arena[cur_node].children[act_idx] {
            if arena[child_idx].actor_uid == next_uid && arena[child_idx].is_min_node == is_min {
                cur_node = child_idx;
                continue;
            }
        }
        if (!exploit_only || (is_min && allow_min_probe)) && arena.len() < 448 {
            // For Enemy HVT Min nodes, generate offensive/lethal K=6 pool for perspective-flipped 4090 Top-2 selection!
            let child_cands = if is_min {
                generate_enemy_min_cands_rs(&b, next_uid, 6)
            } else {
                generate_candidates_rs(&b, next_uid, INTERNAL_K_CHILD)
            };
            if child_cands.len() >= 2 {
                pending_expand = Some((cur_node, act_idx, next_uid, is_min, child_cands));
                break;
            }
        }
        // CRITICAL: Never drop the popped `next_uid`! Finish its turn cleanly under its own side's regime!
        let rg = if is_min { REGIME_DEFAULT } else { fallback_regime };
        finish_popped_actor_turn(&mut b, next_uid, rg, sync_seed);
        break;
    }

    let (ended, _) = is_battle_over(&b);
    let term_score = if ended { eval_endgame_score(&b) } else { 0.0 };
    DescendResult {
        state: b,
        path,
        depth,
        is_terminal: ended,
        term_score,
        pending_expand,
    }
}

/// Gen 79 Phase 1 Shared-Arena Two-Phase Strictly-Symmetric Wave-Batched Multi-Unit 4090-Prior PUCT Engine!
/// - ONE shared `arena` aggregates ALL 24 Rayon workers' visits & variance (`q_sq`) across `12..16` belief particles
///   (12x higher sample count per internal 2-6 ply node than fragmented forests -> real statistical signal, zero 2-visit overfitting!).
/// - Stage 1 (Symmetric Multi-Ply Discovery): treats `arm 0` and `1..K-1` 100% symmetrically using
///   AlphaZero FPU + batched 4090 FP16 internal Policy Priors (`K_root <= 12`, `K_child = 5`, `2..6 ply`).
/// - Stage 2 (Exact Zero-Bias Paired-CRN Verification): verifies `arm 0` vs Top-M contenders on identical
///   `(belief, sync_seed)` where BOTH sides follow statistically-gated `select_exploit()` (0% exploration noise!).
/// - Strict Leaf Modes (ZERO bare non-terminal `eval_endgame_score` ever mixed in!):
///   - `leaf_mode = 0`: Full 24-round terminal playout + 4090 internal Policy Priors.
///   - `leaf_mode = 1`: 100% pure calibrated antisymmetric `V(s_leaf)` on non-terminal leaves.
///   - `leaf_mode = 2`: Full 24-round terminal playout + `V(s_depth)` variance-reduction blend.
fn run_wave_batched_puct_gen79(
    beliefs: &[FlatBattleState],
    root_uid: usize,
    cands: &[CandidateAction],
    priors: &[f32],
    fallback_regime: u8,
    rng_seed: u64,
    t0: Instant,
    hard_ms: u64,
    leaf_mode: u8,
    leaf_blend_w: f32,
    leaf_horizon: u16,
    puct_max_depth: u8,
    use_internal_nn_priors: bool,
    enable_enemy_min_nodes: bool,
) -> ISMCTSResult {
    let k = cands.len();
    let nb = beliefs.len().max(1);
    let n_pairs = if hard_ms >= 200 {
        if beliefs[0].n_actors >= 28 { 12usize } else { 14usize }
    } else if beliefs[0].n_actors >= 28 {
        10usize
    } else {
        12usize
    };
    let batch_w = n_pairs * 2; // 20..28 parallel trajectories saturating all 24 CPU cores!
    let max_depth = puct_max_depth.clamp(1, 6);
    let wall_cap_ms = if hard_ms <= 200 {
        (hard_ms + 32).min(235)
    } else {
        (hard_ms + 22).min(388)
    };
    let c_puct_root = 55.0f64;

    // Resolve effective leaf mode safely: NEVER substitute bare `eval_endgame_score` on non-terminal states!
    let has_val = ort_eval::has_value_model();
    let has_pol = use_internal_nn_priors && ort_eval::has_policy_model();
    let eff_leaf_mode: u8 = match leaf_mode {
        1 if has_val => 1,
        2 if has_val && leaf_blend_w > 0.0 => 2,
        _ => 0,
    };
    let w_blend = leaf_blend_w.clamp(0.0, 0.50);

    // ONE Shared Arena across all 24 Rayon workers (Max Side-0 nodes + Enemy HVT Min Side-1 nodes!)
    let mut arena: Vec<PuctNode> = Vec::with_capacity(256);
    arena.push(PuctNode::new_with_side(root_uid, cands.to_vec(), Some(priors), false));
    let mut total_sims = 0u32;
    let mut max_d = 1u8;
    let mut min_nodes_expanded = 0u32;
    let mut min_counter_activations = 0u32;

    struct LeafJob {
        root_arm: usize,
        sync_seed: u64,
        state: FlatBattleState,
        path: Vec<(usize, usize)>,
        depth: u8,
        is_terminal: bool,
        term_score: f32,
        extra_step: Option<(usize, CandidateAction)>,
        nn_val_opt: Option<f32>,
        final_score: f32,
        truncated: bool,
    }

    let eval_leaf_jobs = |jobs: &mut Vec<LeafJob>| -> bool {
        jobs.par_iter_mut().for_each(|jb| {
            if jb.is_terminal {
                return;
            }
            if let Some((nu, ref cand)) = jb.extra_step {
                let next_d = step_and_advance_to_next_decision(&mut jb.state, nu, cand, fallback_regime, jb.sync_seed, false, t0, wall_cap_ms);
                if let Some((na, na_min)) = next_d {
                    let rg = if na_min { REGIME_DEFAULT } else { fallback_regime };
                    finish_popped_actor_turn(&mut jb.state, na, rg, jb.sync_seed);
                }
                let (e1, _) = is_battle_over(&jb.state);
                if e1 {
                    jb.is_terminal = true;
                    jb.term_score = eval_endgame_score(&jb.state);
                    jb.final_score = jb.term_score;
                    return;
                }
            }
            if eff_leaf_mode == 1 && leaf_horizon > 0 {
                let target_r = (jb.state.round + leaf_horizon).min(24);
                let (_, sc_h, _) = playout_battle_with_deadline(
                    &mut jb.state,
                    fallback_regime,
                    REGIME_DEFAULT,
                    target_r,
                    jb.sync_seed,
                    Some(t0),
                    wall_cap_ms,
                );
                let (e2, _) = is_battle_over(&jb.state);
                if e2 {
                    jb.is_terminal = true;
                    jb.term_score = sc_h;
                    jb.final_score = sc_h;
                } else if jb.state.round < target_r && (t0.elapsed().as_millis() as u64) >= wall_cap_ms {
                    jb.truncated = true;
                }
            }
        });

        if (t0.elapsed().as_millis() as u64) >= wall_cap_ms {
            return false;
        }

        if eff_leaf_mode == 1 || eff_leaf_mode == 2 {
            let mut refs: Vec<&FlatBattleState> = Vec::with_capacity(jobs.len());
            let mut idxs: Vec<usize> = Vec::with_capacity(jobs.len());
            for (ji, jb) in jobs.iter().enumerate() {
                if !jb.is_terminal && !jb.truncated {
                    refs.push(&jb.state);
                    idxs.push(ji);
                }
            }
            if !refs.is_empty() {
                if let Some(vals) = batch_eval_leaf_values_ort(&refs) {
                    for (vi, &ji) in idxs.iter().enumerate() {
                        if vi < vals.len() {
                            jobs[ji].nn_val_opt = Some(vals[vi]);
                        }
                    }
                }
            }
        }

        jobs.par_iter_mut().for_each(|jb| {
            if jb.is_terminal {
                jb.final_score = jb.term_score;
                return;
            }
            if jb.truncated {
                return;
            }
            if eff_leaf_mode == 1 {
                if let Some(nv) = jb.nn_val_opt {
                    jb.final_score = value_to_bb_score(nv);
                } else {
                    jb.truncated = true;
                }
                return;
            }
            let (_, sc_full, _) = playout_battle_with_deadline(
                &mut jb.state,
                fallback_regime,
                REGIME_DEFAULT,
                24,
                jb.sync_seed,
                Some(t0),
                wall_cap_ms,
            );
            let (ended_f, _) = is_battle_over(&jb.state);
            if !ended_f && jb.state.round < 24 && (t0.elapsed().as_millis() as u64) >= wall_cap_ms {
                jb.truncated = true;
                return;
            }
            if eff_leaf_mode == 2 {
                if let Some(nv) = jb.nn_val_opt {
                    jb.final_score = (1.0 - w_blend) * sc_full + w_blend * value_to_bb_score(nv);
                } else {
                    jb.final_score = sc_full;
                }
            } else {
                jb.final_score = sc_full;
            }
        });
        true
    };

    // =========================================================================
    // STAGE 1: SHARED-ARENA SYMMETRIC MULTI-PLY 4090-PRIOR TREE DISCOVERY
    // =========================================================================
    let mut s1_q_sum = vec![0.0f64; k];
    let mut s1_q_sq = vec![0.0f64; k];
    let mut s1_n = vec![0u32; k];
    let mut s1_tot = 0u32;

    let stage1_budget_ms = if max_depth <= 1 { 0u64 } else { (hard_ms * 46 / 100).max(20) };
    let s1_max_waves: u32 = if max_depth <= 1 { 0 } else if hard_ms >= 250 { 24 } else { 10 };
    let s1_warm_waves: u32 = (((2 * k) + batch_w - 1) / batch_w).max(1) as u32;

    for wave in 0..s1_max_waves {
        let elapsed_now = t0.elapsed().as_millis() as u64;
        if wave >= s1_warm_waves && elapsed_now >= stage1_budget_ms {
            break;
        }
        if elapsed_now >= hard_ms {
            break;
        }

        // Assign `batch_w` workers symmetrically across ALL `0..k` arms (treating `arm 0` identically!)
        let mut chosen_arms: Vec<usize> = Vec::with_capacity(batch_w);
        let mut vloss = vec![0u32; k];
        for wi in 0..batch_w {
            let a = if wave < s1_warm_waves {
                ((wave as usize) * batch_w + wi) % k
            } else {
                let tot_s = (s1_tot.max(1) as f64 + wi as f64).sqrt();
                let mut best_a = 0usize;
                let mut best_u = f64::NEG_INFINITY;
                let q_fb = if s1_n[0] > 0 { s1_q_sum[0] / (s1_n[0] as f64) } else { 0.0 };
                for arm in 0..k {
                    let na = s1_n[arm];
                    let eff_n = (na + vloss[arm]) as f64;
                    let qa = if na > 0 { s1_q_sum[arm] / (na as f64) } else { q_fb };
                    let u = c_puct_root * (priors[arm] as f64) * tot_s / (1.0 + eff_n);
                    if qa + u > best_u {
                        best_u = qa + u;
                        best_a = arm;
                    }
                }
                vloss[best_a] += 1;
                best_a
            };
            chosen_arms.push(a);
        }

        // Parallel Rayon descent through shared `&arena` with worker-diversified internal c_puct (`20 / 32 / 48`)!
        let mut descended: Vec<DescendResult> = (0..batch_w)
            .into_par_iter()
            .map(|wi| {
                let sync_seed = rng_seed
                    ^ (((wave as u64) * (batch_w as u64) + wi as u64 + 1).wrapping_mul(0x517C_C1B7_2722_0A95));
                let bel = &beliefs[((wave as usize) * batch_w + wi) % nb];
                let c_int = match wi % 3 {
                    0 => 20.0f64,
                    1 => 32.0f64,
                    _ => 48.0f64,
                };
                descend_puct_to_frontier(&arena, bel, chosen_arms[wi], fallback_regime, sync_seed, c_int, max_depth, false, enable_enemy_min_nodes, true, false, t0, wall_cap_ms)
            })
            .collect();

        if (t0.elapsed().as_millis() as u64) >= wall_cap_ms {
            break;
        }

        // Deduplicate newly discovered `(parent_node, parent_arm, next_uid, is_min)` edges & batch-eval 4090 Policy Priors ONCE!
        let mut uniq_edges: Vec<(usize, usize, usize, bool, usize)> = Vec::with_capacity(batch_w); // (p_node, p_arm, next_uid, is_min, first_wi)
        for (wi, d) in descended.iter().enumerate() {
            if !d.is_terminal {
                if let Some((pn, pa, nu, is_min, _)) = d.pending_expand {
                    if !uniq_edges.iter().any(|&(epn, epa, enu, emin, _)| epn == pn && epa == pa && enu == nu && emin == is_min) {
                        uniq_edges.push((pn, pa, nu, is_min, wi));
                    }
                }
            }
        }
        let mut edge_priors: Vec<Option<Vec<f32>>> = vec![None; uniq_edges.len()];
        if has_pol && !uniq_edges.is_empty() && (t0.elapsed().as_millis() as u64) + 12 < wall_cap_ms {
            let prior_reqs: Vec<(&FlatBattleState, usize, &[CandidateAction], bool)> = uniq_edges
                .iter()
                .map(|&(_, _, nu, is_min, wi)| {
                    let cc = descended[wi].pending_expand.as_ref().unwrap().4.as_slice();
                    (&descended[wi].state, nu, cc, is_min)
                })
                .collect();
            if let Some(mut gp) = batch_eval_policy_priors_ort(&prior_reqs) {
                for (ei, p) in gp.drain(..).enumerate() {
                    if ei < edge_priors.len() {
                        edge_priors[ei] = Some(p);
                    }
                }
            }
        }

        // Install unique new Max (`K <= 5`) and Enemy HVT Min (`base + Top-2 NN counter-actions`) `PuctNode`s into shared `arena`
        let mut edge_child_idx: Vec<usize> = Vec::with_capacity(uniq_edges.len());
        for (ei, &(pn, pa, nu, is_min, wi)) in uniq_edges.iter().enumerate() {
            let child_idx = if let Some(ex) = arena[pn].children[pa] {
                if arena[ex].actor_uid == nu && arena[ex].is_min_node == is_min {
                    ex
                } else if arena.len() < 448 {
                    let idx = arena.len();
                    let raw_cc = descended[wi].pending_expand.as_ref().unwrap().4.clone();
                    let (cc_use, pr_use) = if is_min && raw_cc.len() > 3 {
                        // Select enemy baseline `arm 0` + Top-2 deadliest counter-actions ranked by perspective-flipped 4090 NN!
                        let mut scored: Vec<(f32, usize)> = (1..raw_cc.len())
                            .map(|ci| {
                                let p_sc = edge_priors[ei]
                                    .as_ref()
                                    .and_then(|pv| pv.get(ci).copied())
                                    .unwrap_or_else(|| (raw_cc[ci].prio_q as f32) * 0.01);
                                (p_sc, ci)
                            })
                            .collect();
                        scored.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap_or(std::cmp::Ordering::Equal).then(a.1.cmp(&b.1)));
                        let mut c_out = Vec::with_capacity(3);
                        let mut p_out = Vec::with_capacity(3);
                        c_out.push(raw_cc[0]);
                        p_out.push(edge_priors[ei].as_ref().and_then(|pv| pv.first().copied()).unwrap_or(0.40));
                        for &(_, ci) in scored.iter().take(2) {
                            c_out.push(raw_cc[ci]);
                            p_out.push(edge_priors[ei].as_ref().and_then(|pv| pv.get(ci).copied()).unwrap_or(0.30));
                        }
                        (c_out, Some(p_out))
                    } else {
                        (raw_cc, edge_priors[ei].clone())
                    };
                    arena.push(PuctNode::new_with_side(nu, cc_use, pr_use.as_deref(), is_min));
                    if is_min { min_nodes_expanded += 1; }
                    arena[pn].children[pa] = Some(idx);
                    idx
                } else {
                    ex
                }
            } else if arena.len() < 448 {
                let idx = arena.len();
                let raw_cc = descended[wi].pending_expand.as_ref().unwrap().4.clone();
                let (cc_use, pr_use) = if is_min && raw_cc.len() > 3 {
                    let mut scored: Vec<(f32, usize)> = (1..raw_cc.len())
                        .map(|ci| {
                            let p_sc = edge_priors[ei]
                                .as_ref()
                                .and_then(|pv| pv.get(ci).copied())
                                .unwrap_or_else(|| (raw_cc[ci].prio_q as f32) * 0.01);
                            (p_sc, ci)
                        })
                        .collect();
                    scored.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap_or(std::cmp::Ordering::Equal).then(a.1.cmp(&b.1)));
                    let mut c_out = Vec::with_capacity(3);
                    let mut p_out = Vec::with_capacity(3);
                    c_out.push(raw_cc[0]);
                    p_out.push(edge_priors[ei].as_ref().and_then(|pv| pv.first().copied()).unwrap_or(0.40));
                    for &(_, ci) in scored.iter().take(2) {
                        c_out.push(raw_cc[ci]);
                        p_out.push(edge_priors[ei].as_ref().and_then(|pv| pv.get(ci).copied()).unwrap_or(0.30));
                    }
                    (c_out, Some(p_out))
                } else {
                    (raw_cc, edge_priors[ei].clone())
                };
                arena.push(PuctNode::new_with_side(nu, cc_use, pr_use.as_deref(), is_min));
                if is_min { min_nodes_expanded += 1; }
                arena[pn].children[pa] = Some(idx);
                idx
            } else {
                0
            };
            edge_child_idx.push(child_idx);
        }

        let mut jobs: Vec<LeafJob> = Vec::with_capacity(batch_w);
        for (wi, mut d) in descended.drain(..).enumerate() {
            let sync_seed = rng_seed
                ^ (((wave as u64) * (batch_w as u64) + wi as u64 + 1).wrapping_mul(0x517C_C1B7_2722_0A95));
            let mut extra_step: Option<(usize, CandidateAction)> = None;
            if !d.is_terminal {
                if let Some((pn, pa, nu, is_min, _)) = d.pending_expand.take() {
                    if let Some(pos) = uniq_edges.iter().position(|&(epn, epa, enu, emin, _)| epn == pn && epa == pa && enu == nu && emin == is_min) {
                        let cidx = edge_child_idx[pos];
                        if cidx > 0 && cidx < arena.len() {
                            let c_arm = if wi % 2 == 0 {
                                arena[cidx].select_puct(28.0)
                            } else {
                                (wi / 2) % arena[cidx].cands.len()
                            };
                            let c_cand = arena[cidx].cands[c_arm];
                            d.path.push((cidx, c_arm));
                            d.depth += 1;
                            extra_step = Some((nu, c_cand));
                        }
                    }
                    if extra_step.is_none() {
                        let rg = if is_min { REGIME_DEFAULT } else { fallback_regime };
                        finish_popped_actor_turn(&mut d.state, nu, rg, sync_seed);
                    }
                }
            }
            jobs.push(LeafJob {
                root_arm: chosen_arms[wi],
                sync_seed,
                state: d.state,
                path: d.path,
                depth: d.depth,
                is_terminal: d.is_terminal,
                term_score: d.term_score,
                extra_step,
                nn_val_opt: None,
                final_score: d.term_score,
                truncated: false,
            });
        }

        if !eval_leaf_jobs(&mut jobs) {
            break;
        }

        for jb in &jobs {
            if jb.truncated {
                continue;
            }
            let v = jb.final_score as f64;
            for &(ni, ai) in &jb.path {
                arena[ni].q_sum[ai] += v;
                arena[ni].q_sq[ai] += v * v;
                arena[ni].visits[ai] += 1;
                arena[ni].total_visits += 1;
            }
            total_sims += 1;
            max_d = max_d.max(jb.depth);
            s1_q_sum[jb.root_arm] += v;
            s1_q_sq[jb.root_arm] += v * v;
            s1_n[jb.root_arm] += 1;
            s1_tot += 1;
        }
    }

    // =========================================================================
    // STAGE 2: EXACT ZERO-BIAS PAIRED-CRN VERIFICATION (STAT-GATED EXPLOIT!)
    // =========================================================================
    let n_alt = k.saturating_sub(1);
    let max_contenders = n_alt.min(if hard_ms >= 220 { 6 } else { 5 });
    let mut scored_alts: Vec<(f64, usize)> = (1..k)
        .map(|a| {
            let na = s1_n[a];
            let sc = if na > 0 {
                let m = s1_q_sum[a] / (na as f64);
                let se = if na > 1 {
                    (((s1_q_sq[a] - (na as f64) * m * m) / ((na - 1) as f64)).max(0.0) / (na as f64)).sqrt()
                } else {
                    25.0
                };
                m + 0.90 * se + 20.0 * (priors[a] as f64)
            } else {
                100.0 * (priors[a] as f64)
            };
            (sc, a)
        })
        .collect();
    scored_alts.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
    let contenders: Vec<usize> = scored_alts.into_iter().take(max_contenders).map(|x| x.1).collect();
    let n_cont = contenders.len().max(1);

    let mut g_diff_sum = vec![0.0f64; k];
    let mut g_diff_sq = vec![0.0f64; k];
    let mut g_pair_n = vec![0u32; k];
    let mut g_q0_sum = 0.0f64;
    let mut g_total_pairs = 0u32;

    let s2_max_waves: u32 = if hard_ms >= 250 { 36 } else if hard_ms >= 130 { 16 } else { 10 };
    let s2_warm_waves: u32 = (((3 * n_cont) + n_pairs - 1) / n_pairs).max(1) as u32;

    for wave in 0..s2_max_waves {
        let elapsed_now = t0.elapsed().as_millis() as u64;
        if wave > 0 && elapsed_now >= hard_ms {
            break;
        }

        // Statistical Simple-Step Early Stop (60-100ms on routine steps, full budget on contested tactical forks!)
        if wave >= s2_warm_waves && hard_ms >= 145 && elapsed_now >= 62 {
            let mut min_cn = u32::MAX;
            let mut max_ucb = f64::NEG_INFINITY;
            let mut best_a1 = contenders[0];
            let mut best_m1 = f64::NEG_INFINITY;
            let mut best_se1 = 999.0f64;
            let mut best_m2 = f64::NEG_INFINITY;
            let mut best_se2 = 999.0f64;
            for &a in &contenders {
                let na = g_pair_n[a];
                if na < min_cn { min_cn = na; }
                if na >= 3 {
                    let nf = na as f64;
                    let md = g_diff_sum[a] / nf;
                    let vd = ((g_diff_sq[a] - nf * md * md) / (nf - 1.0)).max(0.0);
                    let se = (vd / nf).sqrt();
                    let ucb = md + 1.15 * se;
                    if ucb > max_ucb { max_ucb = ucb; }
                    if md > best_m1 {
                        best_m2 = best_m1;
                        best_se2 = best_se1;
                        best_m1 = md;
                        best_se1 = se;
                        best_a1 = a;
                    } else if md > best_m2 {
                        best_m2 = md;
                        best_se2 = se;
                    }
                }
            }
            if min_cn >= 4 && max_ucb < 2.5 {
                break;
            }
            if elapsed_now >= 82 && min_cn >= 3 && g_pair_n[best_a1] >= 10 && (best_m1 - 1.65 * best_se1) >= 18.0 {
                let beats_second = if n_cont <= 1 {
                    true
                } else {
                    let comb_se = (best_se1 * best_se1 + best_se2 * best_se2).sqrt();
                    (best_m1 - best_m2) >= 1.50 * comb_se + 4.0
                };
                if beats_second {
                    break;
                }
            }
        }

        let mut chosen_alts = Vec::with_capacity(n_pairs);
        let mut vloss = vec![0u32; k];
        for pi in 0..n_pairs {
            let alt = if wave < s2_warm_waves {
                contenders[((wave as usize) * n_pairs + pi) % n_cont]
            } else {
                let tot_s = (g_total_pairs.max(1) as f64 + pi as f64).sqrt();
                let mut best_a = contenders[0];
                let mut best_u = f64::NEG_INFINITY;
                for &a in &contenders {
                    let gn = g_pair_n[a];
                    let eff_n = (gn + vloss[a]) as f64;
                    let qd = if gn > 0 { g_diff_sum[a] / (gn as f64) } else { 0.0 };
                    let u = 45.0 * (priors[a] as f64) * tot_s / (1.0 + eff_n);
                    if qd + u > best_u {
                        best_u = qd + u;
                        best_a = a;
                    }
                }
                vloss[best_a] += 1;
                best_a
            };
            chosen_alts.push(alt);
        }

        // Parallel Rayon paired `(arm 0 [EXPLOIT], alt [EXPLOIT])` descent on IDENTICAL `(belief, sync_seed)`
        // WITH Zero-Bias Symmetric Enemy HVT Min-Node Guard (arm 0 NEVER faces a stronger Min-node adversary on
        // the same HVT than alt does due to visit imbalance; alt's new Min nodes are probed & updated live!).
        let s2_allow_probe = enable_enemy_min_nodes && wave < s2_warm_waves;
        let mut descended: Vec<(DescendResult, DescendResult)> = (0..n_pairs)
            .into_par_iter()
            .map(|pi| {
                let sync_seed = rng_seed
                    ^ (((wave as u64) * (n_pairs as u64) + pi as u64 + 10001).wrapping_mul(104_729));
                let bel = &beliefs[((wave as usize) * n_pairs + pi) % nb];
                let alt = chosen_alts[pi];
                // Symmetry Guard: if arm 0 and alt both lead to the SAME Enemy HVT Min node, hold arm 0's Min-node
                // deviation until alt's matching Min node is also matured (`total_visits >= 6`).
                let mut d0_allow_min = enable_enemy_min_nodes;
                if enable_enemy_min_nodes {
                    if let (Some(c0), Some(ca)) = (arena[0].children[0], arena[0].children[alt]) {
                        if arena[c0].is_min_node && arena[ca].is_min_node
                            && arena[c0].actor_uid == arena[ca].actor_uid
                            && arena[ca].total_visits < 6
                        {
                            d0_allow_min = false;
                        }
                    }
                }
                let d0 = descend_puct_to_frontier(
                    &arena, bel, 0, fallback_regime, sync_seed, 0.0, max_depth, true,
                    enable_enemy_min_nodes, d0_allow_min, s2_allow_probe, t0, wall_cap_ms,
                );
                let da = descend_puct_to_frontier(
                    &arena, bel, alt, fallback_regime, sync_seed, 0.0, max_depth, true,
                    enable_enemy_min_nodes, enable_enemy_min_nodes, s2_allow_probe, t0, wall_cap_ms,
                );
                (d0, da)
            })
            .collect();

        if (t0.elapsed().as_millis() as u64) >= wall_cap_ms {
            break;
        }

        // Install any newly discovered Enemy HVT Min nodes during Stage-2 warmup (using perspective-flipped 4090 Top-2!)
        if s2_allow_probe {
            let mut uniq_min: Vec<(usize, usize, usize, usize, bool)> = Vec::new(); // (pn, pa, nu, pi, is_alt)
            for (pi, (d0, da)) in descended.iter().enumerate() {
                for (is_alt, d) in [(false, d0), (true, da)] {
                    if !d.is_terminal {
                        if let Some((pn, pa, nu, true, _)) = d.pending_expand {
                            if !uniq_min.iter().any(|&(epn, epa, enu, _, _)| epn == pn && epa == pa && enu == nu) {
                                uniq_min.push((pn, pa, nu, pi, is_alt));
                            }
                        }
                    }
                }
            }
            if !uniq_min.is_empty() {
                let mut m_priors: Vec<Option<Vec<f32>>> = vec![None; uniq_min.len()];
                if has_pol && (t0.elapsed().as_millis() as u64) + 12 < wall_cap_ms {
                    let reqs: Vec<(&FlatBattleState, usize, &[CandidateAction], bool)> = uniq_min
                        .iter()
                        .map(|&(_, _, nu, pi, is_alt)| {
                            let d_ref = if is_alt { &descended[pi].1 } else { &descended[pi].0 };
                            let cc = d_ref.pending_expand.as_ref().unwrap().4.as_slice();
                            (&d_ref.state, nu, cc, true)
                        })
                        .collect();
                    if let Some(mut gp) = batch_eval_policy_priors_ort(&reqs) {
                        for (ei, p) in gp.drain(..).enumerate() {
                            if ei < m_priors.len() { m_priors[ei] = Some(p); }
                        }
                    }
                }
                for (ei, &(pn, pa, nu, pi, is_alt)) in uniq_min.iter().enumerate() {
                    if arena.len() < 448 && arena[pn].children[pa].is_none() {
                        let d_ref = if is_alt { &descended[pi].1 } else { &descended[pi].0 };
                        let raw_cc = d_ref.pending_expand.as_ref().unwrap().4.clone();
                        let (cc_use, pr_use) = if raw_cc.len() > 3 {
                            let mut scored: Vec<(f32, usize)> = (1..raw_cc.len())
                                .map(|ci| {
                                    let p_sc = m_priors[ei].as_ref().and_then(|pv| pv.get(ci).copied())
                                        .unwrap_or_else(|| (raw_cc[ci].prio_q as f32) * 0.01);
                                    (p_sc, ci)
                                })
                                .collect();
                            scored.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap_or(std::cmp::Ordering::Equal).then(a.1.cmp(&b.1)));
                            let mut c_out = Vec::with_capacity(3);
                            let mut p_out = Vec::with_capacity(3);
                            c_out.push(raw_cc[0]);
                            p_out.push(m_priors[ei].as_ref().and_then(|pv| pv.first().copied()).unwrap_or(0.40));
                            for &(_, ci) in scored.iter().take(2) {
                                c_out.push(raw_cc[ci]);
                                p_out.push(m_priors[ei].as_ref().and_then(|pv| pv.get(ci).copied()).unwrap_or(0.30));
                            }
                            (c_out, Some(p_out))
                        } else {
                            (raw_cc, m_priors[ei].clone())
                        };
                        let idx = arena.len();
                        arena.push(PuctNode::new_with_side(nu, cc_use, pr_use.as_deref(), true));
                        min_nodes_expanded += 1;
                        arena[pn].children[pa] = Some(idx);
                    }
                }
            }
        }

        let mut jobs: Vec<LeafJob> = Vec::with_capacity(n_pairs * 2);
        for (pi, (d0, da)) in descended.drain(..).enumerate() {
            let sync_seed = rng_seed
                ^ (((wave as u64) * (n_pairs as u64) + pi as u64 + 10001).wrapping_mul(104_729));
            for (ra, mut d) in [(0usize, d0), (chosen_alts[pi], da)] {
                let mut extra_step: Option<(usize, CandidateAction)> = None;
                if !d.is_terminal {
                    if let Some((pn, pa, nu, true, _)) = d.pending_expand.take() {
                        if let Some(cidx) = arena[pn].children[pa] {
                            let c_arm = arena[cidx].select_min_stage2(false, true);
                            d.path.push((cidx, c_arm));
                            d.depth += 1;
                            extra_step = Some((nu, arena[cidx].cands[c_arm]));
                        } else {
                            finish_popped_actor_turn(&mut d.state, nu, REGIME_DEFAULT, sync_seed);
                        }
                    }
                }
                jobs.push(LeafJob {
                    root_arm: ra,
                    sync_seed,
                    state: d.state,
                    path: d.path,
                    depth: d.depth,
                    is_terminal: d.is_terminal,
                    term_score: d.term_score,
                    extra_step,
                    nn_val_opt: None,
                    final_score: d.term_score,
                    truncated: false,
                });
            }
        }

        if !eval_leaf_jobs(&mut jobs) {
            break;
        }

        for pi in 0..n_pairs {
            let j0 = &jobs[pi * 2];
            let ja = &jobs[pi * 2 + 1];
            if j0.truncated || ja.truncated {
                continue;
            }
            let alt = chosen_alts[pi];
            let v0 = j0.final_score as f64;
            let va = ja.final_score as f64;
            // Live-update visited Enemy HVT Min nodes symmetrically so both arm 0 and alt reach mature counter-play!
            for (jb, val) in [(j0, v0), (ja, va)] {
                for &(ni, ai) in &jb.path {
                    if ni > 0 && arena[ni].is_min_node {
                        arena[ni].q_sum[ai] += val;
                        arena[ni].q_sq[ai] += val * val;
                        arena[ni].visits[ai] += 1;
                        arena[ni].total_visits += 1;
                        if ai != 0 {
                            min_counter_activations += 1;
                        }
                    }
                }
            }
            let diff = va - v0;
            g_q0_sum += v0;
            g_diff_sum[alt] += diff;
            g_diff_sq[alt] += diff * diff;
            g_pair_n[alt] += 1;
            g_pair_n[0] += 1;
            g_total_pairs += 1;
            total_sims += 2;
            max_d = max_d.max(j0.depth).max(ja.depth);
        }
    }

    let mut cand_q = vec![0.0f32; k];
    let mut cand_diff = vec![0.0f32; k];
    let mut cand_se = vec![0.0f32; k];
    let mut cand_lcb = vec![0.0f32; k];
    let mut visits = vec![0u32; k];
    let mut best_idx = 0usize;
    let mut best_lcb = 0.0f32;
    let q0 = if g_pair_n[0] > 0 {
        (g_q0_sum / (g_pair_n[0] as f64)) as f32
    } else if s1_n[0] > 0 {
        (s1_q_sum[0] / (s1_n[0] as f64)) as f32
    } else {
        0.0f32
    };
    cand_q[0] = q0;
    visits[0] = g_pair_n[0].max(s1_n[0]);

    for ci in 1..k {
        if g_pair_n[ci] >= 2 {
            let n = g_pair_n[ci] as f64;
            let mean_d = g_diff_sum[ci] / n;
            let var_d = ((g_diff_sq[ci] - n * mean_d * mean_d) / (n - 1.0)).max(0.0);
            let se_d = (var_d / n).sqrt();
            let lcb = (mean_d - 0.85 * se_d) as f32;
            cand_diff[ci] = mean_d as f32;
            cand_se[ci] = se_d as f32;
            cand_lcb[ci] = lcb;
            cand_q[ci] = q0 + (mean_d as f32);
            visits[ci] = g_pair_n[ci];
            if lcb > best_lcb {
                best_lcb = lcb;
                best_idx = ci;
            }
        } else {
            let q_s1 = if s1_n[ci] > 0 { (s1_q_sum[ci] / (s1_n[ci] as f64)) as f32 } else { q0 - 25.0 };
            let md = (q_s1 - q0).min(-1.0);
            cand_diff[ci] = md;
            cand_se[ci] = 45.0;
            cand_lcb[ci] = md - 45.0;
            cand_q[ci] = q_s1;
            visits[ci] = s1_n[ci];
        }
    }

    ISMCTSResult {
        best_idx,
        best_cand: cands[best_idx],
        cands: cands.to_vec(),
        cand_q,
        cand_diff,
        cand_se,
        cand_lcb,
        cand_visits: visits,
        total_sims,
        max_depth_reached: max_d,
        min_nodes_expanded,
        min_counter_activations,
        elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
    }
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
    leaf_blend_w: f32,
    leaf_horizon: u16,
    puct_max_depth: u8,
    leaf_mode: u8,
    use_internal_nn_priors: bool,
    enable_enemy_min_nodes: bool,
) -> ISMCTSResult {
    let t0 = Instant::now();
    let hard_ms = budget_ms.clamp(5, 400); // Offline fast mode <= 165ms; live <= 400ms under 550ms HTTP timeout

    let cands: Vec<CandidateAction> = if mode_macro {
        let rt = if root_uid < state.n_actors { state.actors[root_uid].tile } else { 0 };
        (0..4u8).map(|rg| CandidateAction { kind: 20 + rg, dest_tile: rt, target_uid: -1, prio_q: 100 }).collect()
    } else {
        // Gen 79 Phase 1/2: expand up to K=12 multi-target / multi-tile atomic candidates at root!
        generate_candidates_rs(state, root_uid, MAX_NN_CANDS)
    };
    let k = cands.len().max(1);
    if k <= 1 {
        return ISMCTSResult {
            best_idx: 0,
            best_cand: cands[0],
            cands,
            cand_q: vec![0.0],
            cand_diff: vec![0.0],
            cand_se: vec![0.0],
            cand_lcb: vec![0.0],
            cand_visits: vec![1],
            total_sims: 0,
            max_depth_reached: 0,
            min_nodes_expanded: 0,
            min_counter_activations: 0,
            elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
        };
    }

    let nb = n_beliefs.clamp(2, 16);
    let beliefs: Vec<FlatBattleState> = (0..nb)
        .map(|bi| {
            let bs = rng_seed ^ ((bi as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
            state.clone_public_belief(bs, true)
        })
        .collect();

    let priors: Vec<f32> = match cand_priors {
        Some(p) if !p.is_empty() => {
            let mut v = Vec::with_capacity(k);
            let mut s = 0.0f32;
            for i in 0..k {
                let pv = if i < p.len() {
                    p[i].max(0.02)
                } else {
                    ((cands[i].prio_q as f32 - 60.0).max(5.0) / 100.0).clamp(0.04, 0.25)
                };
                v.push(pv);
                s += pv;
            }
            for x in &mut v { *x /= s.max(1e-6); }
            v
        }
        _ => {
            let mut v = Vec::with_capacity(k);
            let mut s = 0.0f32;
            for c in &cands {
                let w = if c.kind == 0 { 1.35 } else { ((c.prio_q as f32 - 55.0).max(10.0) / 40.0).clamp(0.25, 1.50) };
                v.push(w);
                s += w;
            }
            for x in &mut v { *x /= s.max(1e-6); }
            v
        }
    };

    // === ATOMIC MODE: Gen 79 Wave-Batched Multi-Unit 4090-Prior Adversarial PUCT (K_root=12, K_child=5, 2-6 ply, Enemy HVT Min Nodes!) ===
    if !mode_macro {
        return run_wave_batched_puct_gen79(
            &beliefs,
            root_uid,
            &cands,
            &priors,
            fallback_regime,
            rng_seed,
            t0,
            hard_ms,
            leaf_mode,
            leaf_blend_w,
            leaf_horizon,
            puct_max_depth,
            use_internal_nn_priors,
            enable_enemy_min_nodes,
        );
    }

    // === MACRO MODE (Gen 78 Phase 1): Synchronized Paired-CRN 4-Regime Belief-State PUCT Waves with Exact LCB ===
    let cur_rg = (fallback_regime as usize).min(k - 1);
    let mut q_sum = vec![0.0f64; k];
    let mut diff_sum = vec![0.0f64; k];
    let mut diff_sq = vec![0.0f64; k];
    let mut pair_n = vec![0u32; k];
    let mut visits = vec![0u32; k];
    let mut total_sims = 0u32;
    let mut wave = 0u64;

    // 1. Synchronized warmup across all k=4 regimes on identical (belief, sync_seed)
    let wall_cap_ms = if hard_ms <= 200 {
        (hard_ms + 32).min(235)
    } else {
        (hard_ms + 22).min(388)
    };
    let warmup_n = if state.n_actors >= 24 { nb.min(6) } else { nb.min(8) };
    let warm_scores: Vec<f32> = (0..(k * warmup_n))
        .into_par_iter()
        .map(|idx| {
            let ci = idx / warmup_n;
            let ri = idx % warmup_n;
            let sync_seed = rng_seed ^ ((ri as u64 + 1).wrapping_mul(104_729));
            let mut b = beliefs[ri % nb].fast_clone(sync_seed);
            let (_, sc, _) = playout_battle_with_deadline(&mut b, ci as u8, REGIME_DEFAULT, 25, sync_seed, Some(t0), wall_cap_ms);
            sc
        })
        .collect();
    for ri in 0..warmup_n {
        let sc_cur = warm_scores[cur_rg * warmup_n + ri] as f64;
        for ci in 0..k {
            let sc = warm_scores[ci * warmup_n + ri] as f64;
            q_sum[ci] += sc;
            visits[ci] += 1;
            total_sims += 1;
            if ci == cur_rg {
                pair_n[cur_rg] += 1;
            } else {
                let d = sc - sc_cur;
                diff_sum[ci] += d;
                diff_sq[ci] += d * d;
                pair_n[ci] += 1;
            }
        }
    }

    // 2. Paired-CRN PUCT waves: always pair `cur_rg` with the top UCB alternative on identical RNG & beliefs!
    let c_puct = 65.0f64;
    let batch_r = 12usize;
    let max_macro_sims: u32 = if hard_ms >= 280 { 960 } else { 576 };
    while (t0.elapsed().as_millis() as u64) < hard_ms && total_sims < max_macro_sims {
        wave += 1;
        let sqrt_n = (total_sims as f64).sqrt();
        let mut best_alt = (cur_rg + 1) % k;
        let mut best_u = -1e18f64;
        for ci in 0..k {
            if ci == cur_rg {
                continue;
            }
            let n_p = pair_n[ci].max(1) as f64;
            let qd = diff_sum[ci] / n_p;
            let u = c_puct * (priors[ci] as f64) * sqrt_n / (1.0 + n_p);
            if qd + u > best_u {
                best_u = qd + u;
                best_alt = ci;
            }
        }
        let pair_arms = [cur_rg, best_alt];
        let wave_scores: Vec<f32> = (0..(2 * batch_r))
            .into_par_iter()
            .map(|idx| {
                let ci = pair_arms[idx / batch_r];
                let ri = idx % batch_r;
                let sync_seed = rng_seed ^ ((wave * 29 + ri as u64 + 1).wrapping_mul(104_729));
                let mut b = beliefs[((wave as usize) * 3 + ri) % nb].fast_clone(sync_seed);
                let (_, sc, _) = playout_battle_with_deadline(&mut b, ci as u8, REGIME_DEFAULT, 25, sync_seed, Some(t0), wall_cap_ms);
                sc
            })
            .collect();

        for ri in 0..batch_r {
            let sc_cur = wave_scores[ri] as f64;
            let sc_alt = wave_scores[batch_r + ri] as f64;
            q_sum[cur_rg] += sc_cur;
            visits[cur_rg] += 1;
            pair_n[cur_rg] += 1;
            q_sum[best_alt] += sc_alt;
            visits[best_alt] += 1;
            let d = sc_alt - sc_cur;
            diff_sum[best_alt] += d;
            diff_sq[best_alt] += d * d;
            pair_n[best_alt] += 1;
            total_sims += 2;
        }
    }

    let q_cur = (q_sum[cur_rg] / (visits[cur_rg].max(1) as f64)) as f32;
    let mut cand_q = vec![0.0f32; k];
    let mut cand_diff = vec![0.0f32; k];
    let mut cand_se = vec![0.0f32; k];
    let mut cand_lcb = vec![0.0f32; k];
    cand_q[cur_rg] = q_cur;
    let mut best_idx = cur_rg;
    let mut best_lcb = 0.0f32;
    for ci in 0..k {
        if ci == cur_rg {
            continue;
        }
        let n = pair_n[ci].max(1) as f64;
        let mean_d = diff_sum[ci] / n;
        let var_d = if n > 1.0 {
            ((diff_sq[ci] - n * mean_d * mean_d) / (n - 1.0)).max(0.0)
        } else {
            0.0
        };
        let se_d = (var_d / n).sqrt();
        let lcb = (mean_d - 0.85 * se_d) as f32;
        cand_diff[ci] = mean_d as f32;
        cand_se[ci] = se_d as f32;
        cand_lcb[ci] = lcb;
        cand_q[ci] = q_cur + (mean_d as f32);
        if lcb > best_lcb {
            best_lcb = lcb;
            best_idx = ci;
        }
    }

    ISMCTSResult {
        best_idx,
        best_cand: cands[best_idx],
        cands,
        cand_q,
        cand_diff,
        cand_se,
        cand_lcb,
        cand_visits: visits,
        total_sims,
        max_depth_reached: 1,
        min_nodes_expanded: 0,
        min_counter_activations: 0,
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
    pub n_valid_ent: u8,
}

/// Generate strictly-public CRN-labeled ranking samples across Train snapshots + Multi-Ecosystem ProcGen on 24 cores!
/// When `use_puct_policy` is true (Iter 3/4 Expert Iteration), advances trajectories via argmax-CRN decisions!
pub fn generate_ranking_records(
    train_states: &[FlatBattleState],
    n_procgen: usize,
    nodes_per_battle: usize,
    n_crn_rollouts: usize,
    base_seed: u64,
    use_puct_policy: bool,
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
                let p_style = ((pi / 3) % 6) as u8; // 0..3 PureLiving, 4 Full Pale Mentor, 5 True Mirror!
                let e_family = ((pi / 18) % 6) as u8;
                generate_procedural_battle(jseed, tier, p_style, e_family)
            };

            let mut rng = FastRng::new(jseed ^ 0x1234_5678);
            let mut local_recs = Vec::with_capacity(nodes_per_battle);
            let mut macro_done_rounds = 0u32;
            let mut explore_reg = (rng.next_u64() % 4) as u8;

            for _step_round in 0..14 {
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

                    let mut expert_cand_override: Option<CandidateAction> = None;

                    // Sample either a Macro Regime node OR an Atomic Candidate node (up to 6 arms, incl. Mentor!)
                    if b.actors[uid].side == 0 && local_recs.len() < nodes_per_battle {
                        let r_bit = 1u32 << (b.round.min(31));
                        let do_macro = (macro_done_rounds & r_bit) == 0 && (b.round <= 4 || b.round == 6 || b.round == 8 || rng.next_f32() < 0.25);
                        if do_macro {
                            macro_done_rounds |= r_bit;
                            let g = extract_public_graph(&b, uid, true);
                            let q4 = eval_regimes_crn_single(&b, n_crn_rollouts, 24, jseed ^ (b.round as u64 * 997));
                            let mut q6 = [0.0f32; MAX_NN_CANDS];
                            for ci in 0..4 { q6[ci] = q4[ci]; }
                            if use_puct_policy {
                                // Expert Iteration: shift active regime to CRN-optimal regime!
                                let mut best_r = 0usize;
                                for r in 1..4 { if q4[r] > q4[best_r] { best_r = r; } }
                                explore_reg = best_r as u8;
                            }
                            local_recs.push(RankingRecord {
                                ent: g.ent_feats,
                                pair: g.pair_feats,
                                cand: g.cand_feats,
                                glob: g.global_feats,
                                q_vals: q6,
                                n_valid: 4,
                                is_macro: 1,
                                n_valid_ent: g.n_valid_ent as u8,
                            });
                        } else if b.actors[uid].is_chief() || rng.next_f32() < 0.30 {
                            let g = extract_public_graph(&b, uid, false);
                            if g.n_valid_cands >= 2 {
                                let qs = eval_candidates_crn_single(&b, uid, &g.cands, explore_reg, n_crn_rollouts, 24, jseed ^ ((b.round as u64) * 313 + uid as u64));
                                let mut q6 = [0.0f32; MAX_NN_CANDS];
                                let mut best_ci = 0usize;
                                let mut q_min = 1e9f32;
                                let mut q_max = -1e9f32;
                                for ci in 0..g.n_valid_cands.min(MAX_NN_CANDS) {
                                    q6[ci] = qs[ci];
                                    if qs[ci] < q_min { q_min = qs[ci]; }
                                    if qs[ci] > q_max { q_max = qs[ci]; best_ci = ci; }
                                }
                                if use_puct_policy && best_ci != 0 && (q6[best_ci] - q6[0]) >= 8.0 {
                                    expert_cand_override = Some(g.cands[best_ci]);
                                }
                                if (q_max - q_min) >= 3.0 || rng.next_f32() < 0.25 {
                                    local_recs.push(RankingRecord {
                                        ent: g.ent_feats,
                                        pair: g.pair_feats,
                                        cand: g.cand_feats,
                                        glob: g.global_feats,
                                        q_vals: q6,
                                        n_valid: g.n_valid_cands as u8,
                                        is_macro: 0,
                                        n_valid_ent: g.n_valid_ent as u8,
                                    });
                                }
                            }
                        }
                    }

                    let rg = if b.actors[uid].side == 0 { explore_reg } else { REGIME_DEFAULT };
                    if let Some(ec) = expert_cand_override {
                        match execute_candidate_rs(&mut b, uid, &ec, rg) {
                            2 => { wait_actor_turn(&mut b, uid); continue; }
                            0 => { b.actors[uid].is_turn_done = 1; on_actor_turn_end(&mut b, uid); continue; }
                            _ => {}
                        }
                    }
                    let mut sf = 0;
                    let mut did_wait = false;
                    while b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 && b.actors[uid].can_continue_turn() && sf < 10 {
                        sf += 1;
                        match step_actor_regime(&mut b, uid, rg) {
                            2 => { wait_actor_turn(&mut b, uid); did_wait = true; break; }
                            0 => { b.actors[uid].is_turn_done = 1; break; }
                            _ => {}
                        }
                    }
                    if !did_wait && b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 {
                        b.actors[uid].is_turn_done = 1;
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
                    let mut did_wait = false;
                    while b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done == 0 && b.actors[root_uid].can_continue_turn() && sf < 8 {
                        sf += 1;
                        match step_actor_regime(&mut b, root_uid, fallback_regime) {
                            2 => { wait_actor_turn(&mut b, root_uid); did_wait = true; break; }
                            0 => { b.actors[root_uid].is_turn_done = 1; break; }
                            _ => {}
                        }
                    }
                    if !did_wait && b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done == 0 {
                        b.actors[root_uid].is_turn_done = 1;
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
