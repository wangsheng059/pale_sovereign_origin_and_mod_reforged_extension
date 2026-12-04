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
pub const MAX_NN_ENTITIES: usize = 64; // Gen 78 v3: 48 balanced actors + 8 corpses + 8 terrain anchors
pub const F_ENT: usize = 40;
pub const F_PAIR: usize = 8;
pub const MAX_NN_CANDS: usize = 6;
pub const F_CAND: usize = 32; // Gen 78 v3: +target_token_slot, has_target, dest_dx/dy, dest_adj_allies, corpse_adj_foes, dest_free_nbs, is_corpse_target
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

/// Extract strictly public, perspective-normalized Entity-Graph features from `state` (Gen 78 v3).
/// Always runs `clone_public_belief(0, false)` first so ZERO fog-hidden enemy OR corpse data can ever leak!
/// Uses balanced two-sided quotas (`MAX_NN_ACTORS=48`) with enemy HVT caster/Champion slot preservation so
/// enemy backline Necromancers/Shamans/Archers are NEVER truncated in huge 40+ unit summon battles.
pub fn extract_public_graph(state: &FlatBattleState, root_uid: usize, mode_macro: bool) -> GraphSample {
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

    // 6. Build candidates (either 4 Macro Regimes R0..R3 OR up to 6 Atomic Candidates)
    let cands: Vec<CandidateAction> = if mode_macro {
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

        if c.target_uid >= 0 && (c.target_uid as usize) < pub_s.n_actors {
            let tu = c.target_uid as usize;
            let ta = &pub_s.actors[tu];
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
    pub elapsed_ms: f64,
}

/// Arena-indexed PUCT tree node for 2-4 ply multi-unit search.
struct PuctNode {
    actor_uid: usize,
    cands: Vec<CandidateAction>,
    priors: Vec<f32>,
    q_sum: Vec<f64>,
    visits: Vec<u32>,
    children: Vec<Option<usize>>,
    total_visits: u32,
}

impl PuctNode {
    fn new(actor_uid: usize, cands: Vec<CandidateAction>, priors_opt: Option<&[f32]>) -> Self {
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
            cands,
            priors,
            q_sum: vec![0.0; k],
            visits: vec![0; k],
            children: vec![None; k],
            total_visits: 0,
        }
    }

    #[inline]
    fn select_puct(&self, c_puct: f64) -> usize {
        let k = self.cands.len();
        // Visit unvisited arms in order first (ensures CRN warm coverage!)
        for i in 0..k {
            if self.visits[i] == 0 {
                return i;
            }
        }
        let sqrt_n = (self.total_visits.max(1) as f64).sqrt();
        let mut best_i = 0usize;
        let mut best_u = -1e18f64;
        for i in 0..k {
            let q = self.q_sum[i] / (self.visits[i] as f64);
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

/// Execute `cand` for `uid`, finish `uid`'s remaining AP under `fallback_regime`, then step intervening
/// enemy counterattacks and trivial allies until the next meaningful Side-0 decision actor arrives!
fn step_and_advance_to_next_ally(
    b: &mut FlatBattleState,
    uid: usize,
    cand: &CandidateAction,
    fallback_regime: u8,
    t0: Instant,
    wall_cap_ms: u64,
) -> Option<usize> {
    if uid < b.n_actors && b.actors[uid].alive() {
        let res = execute_candidate_rs(b, uid, cand, fallback_regime);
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
                match step_actor_regime(b, uid, fallback_regime) {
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

    // Advance turn queue across enemy counterattacks (and single-option allies) until next allied fork!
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
        if b.actors[nu].wait_spent == 0 {
            if !on_actor_turn_start(b, nu) {
                continue;
            }
        }
        if b.actors[nu].side == 0 && (b.actors[nu].ap >= 4 || b.actors[nu].can_second_wind_wait()) {
            // Stop at the next Side-0 actor that has a genuine tactical fork (>= 2 candidates)
            let cc = generate_candidates_rs(b, nu, 3);
            if cc.len() >= 2 {
                return Some(nu);
            }
        }
        // Resolve enemy counterattack (or trivial ally) cleanly
        let rg = if b.actors[nu].side == 0 { fallback_regime } else { REGIME_DEFAULT };
        let mut sf = 0;
        let mut did_wait_n = false;
        while b.actors[nu].alive() && b.actors[nu].is_turn_done == 0 && b.actors[nu].can_continue_turn() && sf < 10 {
            sf += 1;
            let (e2, _) = is_battle_over(b);
            if e2 {
                return None;
            }
            match step_actor_regime(b, nu, rg) {
                2 => { wait_actor_turn(b, nu); did_wait_n = true; break; }
                0 => { b.actors[nu].is_turn_done = 1; break; }
                _ => {}
            }
        }
        if !did_wait_n && b.actors[nu].alive() && b.actors[nu].is_turn_done == 0 {
            b.actors[nu].is_turn_done = 1;
        }
        if b.actors[nu].alive() && b.actors[nu].is_turn_done != 0 {
            on_actor_turn_end(b, nu);
        }
    }
    None
}

/// Helper to traverse & expand one PUCT trajectory starting from root arm `forced_root_arm` on `sync_seed`.
fn eval_puct_arm_trajectory(
    arena: &mut Vec<PuctNode>,
    belief_state: &FlatBattleState,
    forced_root_arm: usize,
    fallback_regime: u8,
    sync_seed: u64,
    c_puct: f64,
    max_depth: u8,
    t0: Instant,
    wall_cap_ms: u64,
) -> (f64, u8) {
    let mut b = belief_state.fast_clone(sync_seed);
    let root_uid = arena[0].actor_uid;
    if b.tq_head < b.tq_tail && (b.turn_queue[b.tq_head] as usize) == root_uid {
        b.tq_head += 1;
    }

    let mut path: Vec<(usize, usize)> = Vec::with_capacity(max_depth as usize + 1);
    let mut cur_node = 0usize;
    let mut depth = 0u8;

    loop {
        let act_idx = if cur_node == 0 {
            forced_root_arm
        } else {
            arena[cur_node].select_puct(c_puct)
        };
        let act_uid = arena[cur_node].actor_uid;
        let act_cand = arena[cur_node].cands[act_idx];
        path.push((cur_node, act_idx));
        depth += 1;

        let next_ally = step_and_advance_to_next_ally(&mut b, act_uid, &act_cand, fallback_regime, t0, wall_cap_ms);
        if depth >= max_depth || next_ally.is_none() {
            break;
        }
        let next_uid = next_ally.unwrap();
        if let Some(child_idx) = arena[cur_node].children[act_idx] {
            if arena[child_idx].actor_uid == next_uid {
                cur_node = child_idx;
                continue;
            }
        }
        if arena.len() < 128 {
            let child_cands = generate_candidates_rs(&b, next_uid, 3);
            if child_cands.len() >= 2 {
                let child_idx = arena.len();
                arena.push(PuctNode::new(next_uid, child_cands, None));
                arena[cur_node].children[act_idx] = Some(child_idx);
                cur_node = child_idx;
                let c_arm = arena[cur_node].select_puct(c_puct);
                let c_cand = arena[cur_node].cands[c_arm];
                path.push((cur_node, c_arm));
                depth += 1;
                let _ = step_and_advance_to_next_ally(&mut b, next_uid, &c_cand, fallback_regime, t0, wall_cap_ms);
            }
        }
        break;
    }

    let (_, leaf_val, _) = playout_battle_with_deadline(&mut b, fallback_regime, REGIME_DEFAULT, 24, sync_seed, Some(t0), wall_cap_ms);
    let v = leaf_val as f64;
    for &(ni, ai) in &path {
        arena[ni].q_sum[ai] += v;
        arena[ni].visits[ai] += 1;
        arena[ni].total_visits += 1;
    }
    (v, depth)
}

/// Run one independent 3-ply Multi-Unit Belief-State PUCT tree with EXACT Paired-CRN deltas against arm 0!
fn run_multi_unit_puct_tree(
    belief_state: &FlatBattleState,
    root_uid: usize,
    root_cands: &[CandidateAction],
    root_priors: &[f32],
    fallback_regime: u8,
    tree_seed: u64,
    tree_idx: usize,
    t0: Instant,
    hard_ms: u64,
    max_iters: u32,
    max_depth: u8,
) -> (Vec<f64>, Vec<f64>, Vec<f64>, Vec<u32>, u32, u8) {
    let k = root_cands.len();
    let mut arena: Vec<PuctNode> = Vec::with_capacity(64);
    arena.push(PuctNode::new(root_uid, root_cands.to_vec(), Some(root_priors)));

    let mut diff_sum = vec![0.0f64; k];
    let mut diff_sq = vec![0.0f64; k];
    let mut pair_n = vec![0u32; k];
    let c_puct = 65.0f64;
    let wall_cap_ms = if hard_ms <= 200 {
        (hard_ms + 75).min(230)
    } else {
        (hard_ms + 65).min(440)
    };
    let mut sims = 0u32;
    let mut deepest = 1u8;

    // 1. Synchronized CRN warm-up sweep: arm 0 + every arm 1..k-1 share EXACT SAME `warm_seed`!
    //    Discard any half-truncated arm that hits `wall_cap_ms` so paired deltas are NEVER asymmetrically biased!
    let warm_seed = tree_seed ^ 0xA5A5_1337;
    let (v0_warm, d0) = eval_puct_arm_trajectory(&mut arena, belief_state, 0, fallback_regime, warm_seed, c_puct, max_depth, t0, wall_cap_ms);
    sims += 1;
    deepest = deepest.max(d0);
    if (t0.elapsed().as_millis() as u64) >= wall_cap_ms {
        return (arena[0].q_sum.clone(), diff_sum, diff_sq, pair_n, sims, deepest);
    }
    pair_n[0] += 1;
    let n_alt = k.saturating_sub(1);
    for j in 0..n_alt {
        if (j > 0 && (t0.elapsed().as_millis() as u64) >= hard_ms) || (t0.elapsed().as_millis() as u64) >= wall_cap_ms {
            break;
        }
        let a = 1 + ((tree_idx + j) % n_alt);
        let (va, da) = eval_puct_arm_trajectory(&mut arena, belief_state, a, fallback_regime, warm_seed, c_puct, max_depth, t0, wall_cap_ms);
        sims += 1;
        deepest = deepest.max(da);
        if (t0.elapsed().as_millis() as u64) >= wall_cap_ms {
            break;
        }
        let diff = va - v0_warm;
        diff_sum[a] += diff;
        diff_sq[a] += diff * diff;
        pair_n[a] += 1;
    }

    // 2. Paired-CRN PUCT iterations: select top promising alt arm `a` via PUCT on paired deltas,
    //    and evaluate BOTH `(a, sync_seed)` and `(0, sync_seed)` on identical RNG stream!
    let mut iter = 1u32;
    while iter < max_iters && (t0.elapsed().as_millis() as u64) < hard_ms {
        iter += 1;
        let sync_seed = tree_seed ^ ((iter as u64).wrapping_mul(104_729));
        // PUCT over non-baseline arms (1..k) using paired advantage `diff_sum / pair_n`
        let sqrt_n = (sims.max(1) as f64).sqrt();
        let mut best_a = 1usize;
        let mut best_u = -1e18f64;
        for a in 1..k {
            let qd = diff_sum[a] / (pair_n[a].max(1) as f64);
            let u = c_puct * (arena[0].priors[a] as f64) * sqrt_n / (1.0 + pair_n[a] as f64);
            if qd + u > best_u {
                best_u = qd + u;
                best_a = a;
            }
        }
        let (v0, d0) = eval_puct_arm_trajectory(&mut arena, belief_state, 0, fallback_regime, sync_seed, c_puct, max_depth, t0, wall_cap_ms);
        sims += 1;
        deepest = deepest.max(d0);
        if (t0.elapsed().as_millis() as u64) >= wall_cap_ms {
            break;
        }
        let (va, da) = eval_puct_arm_trajectory(&mut arena, belief_state, best_a, fallback_regime, sync_seed, c_puct, max_depth, t0, wall_cap_ms);
        sims += 1;
        deepest = deepest.max(da);
        if (t0.elapsed().as_millis() as u64) >= wall_cap_ms {
            break;
        }
        let diff = va - v0;
        diff_sum[best_a] += diff;
        diff_sq[best_a] += diff * diff;
        pair_n[best_a] += 1;
        pair_n[0] += 1;
        // Live high-budget early-stop for clearly dominated/clear steps so simple turns finish rapidly
        if hard_ms >= 250 && iter >= 14 && (iter % 4 == 0) {
            let mut all_cov = true;
            let mut best_md = -1e9f64;
            for a in 1..k {
                if pair_n[a] < 2 {
                    all_cov = false;
                    break;
                }
                let md = diff_sum[a] / (pair_n[a] as f64);
                if md > best_md { best_md = md; }
            }
            if all_cov && best_md < -14.0 {
                break;
            }
        }
    }

    (arena[0].q_sum.clone(), diff_sum, diff_sq, pair_n, sims, deepest)
}

/// Traverse a single PUCT path up to `max_depth` allied decision plies (stopping at leaf without full 24-round playout).
/// Returns `(leaf_state, path, depth_reached, is_terminal, short_score)`.
fn expand_puct_path_to_leaf(
    arena: &mut Vec<PuctNode>,
    belief_state: &FlatBattleState,
    forced_root_arm: usize,
    fallback_regime: u8,
    sync_seed: u64,
    c_puct: f64,
    max_depth: u8,
    leaf_horizon: u16,
    t0: Instant,
    wall_cap_ms: u64,
) -> (FlatBattleState, Vec<(usize, usize)>, u8, bool, f32) {
    let mut b = belief_state.fast_clone(sync_seed);
    let root_uid = arena[0].actor_uid;
    if b.tq_head < b.tq_tail && (b.turn_queue[b.tq_head] as usize) == root_uid {
        b.tq_head += 1;
    }

    let mut path: Vec<(usize, usize)> = Vec::with_capacity(max_depth as usize + 1);
    let mut cur_node = 0usize;
    let mut depth = 0u8;

    loop {
        let act_idx = if cur_node == 0 {
            forced_root_arm
        } else {
            arena[cur_node].select_puct(c_puct)
        };
        let act_uid = arena[cur_node].actor_uid;
        let act_cand = arena[cur_node].cands[act_idx];
        path.push((cur_node, act_idx));
        depth += 1;

        let next_ally = step_and_advance_to_next_ally(&mut b, act_uid, &act_cand, fallback_regime, t0, wall_cap_ms);
        if depth >= max_depth || next_ally.is_none() {
            break;
        }
        let next_uid = next_ally.unwrap();
        if let Some(child_idx) = arena[cur_node].children[act_idx] {
            if arena[child_idx].actor_uid == next_uid {
                cur_node = child_idx;
                continue;
            }
        }
        if arena.len() < 160 {
            let child_cands = generate_candidates_rs(&b, next_uid, 3);
            if child_cands.len() >= 2 {
                let child_idx = arena.len();
                arena.push(PuctNode::new(next_uid, child_cands, None));
                arena[cur_node].children[act_idx] = Some(child_idx);
                cur_node = child_idx;
                let c_arm = arena[cur_node].select_puct(c_puct);
                let c_cand = arena[cur_node].cands[c_arm];
                path.push((cur_node, c_arm));
                depth += 1;
                let _ = step_and_advance_to_next_ally(&mut b, next_uid, &c_cand, fallback_regime, t0, wall_cap_ms);
                if depth < max_depth {
                    continue;
                }
            }
        }
        break;
    }

    let (ended0, _) = is_battle_over(&b);
    if ended0 {
        let sc = eval_endgame_score(&b);
        return (b, path, depth, true, sc);
    }

    if leaf_horizon > 0 {
        let target_r = (b.round + leaf_horizon).min(24);
        let (_, sc_h, _) = playout_battle_with_deadline(&mut b, fallback_regime, REGIME_DEFAULT, target_r, sync_seed, Some(t0), wall_cap_ms);
        let (ended1, _) = is_battle_over(&b);
        return (b, path, depth, ended1, sc_h);
    }

    let sc_now = eval_endgame_score(&b);
    (b, path, depth, false, sc_now)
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

/// Wave-Batched Multi-Unit PUCT Forest with 4-6 Ply Expansion & Rust `ort` Value Leaf Cutoff!
fn run_wave_batched_puct_value_cutoff(
    beliefs: &[FlatBattleState],
    root_uid: usize,
    cands: &[CandidateAction],
    priors: &[f32],
    fallback_regime: u8,
    rng_seed: u64,
    t0: Instant,
    hard_ms: u64,
    leaf_blend_w: f32,
    leaf_horizon: u16,
    puct_max_depth: u8,
) -> ISMCTSResult {
    let k = cands.len();
    let nb = beliefs.len().max(1);
    let n_trees = if beliefs[0].n_actors >= 24 { 10usize } else { 12usize };
    let max_depth = puct_max_depth.clamp(3, 6);
    let wall_cap_ms = (hard_ms + 30).min(195);
    let c_puct = 65.0f64;

    struct TreeState {
        arena: Vec<PuctNode>,
        diff_sum: Vec<f64>,
        diff_sq: Vec<f64>,
        pair_n: Vec<u32>,
        seed: u64,
        belief_idx: usize,
        sims: u32,
        deepest: u8,
    }

    let mut trees: Vec<TreeState> = (0..n_trees)
        .map(|ti| {
            let mut arena = Vec::with_capacity(96);
            arena.push(PuctNode::new(root_uid, cands.to_vec(), Some(priors)));
            TreeState {
                arena,
                diff_sum: vec![0.0f64; k],
                diff_sq: vec![0.0f64; k],
                pair_n: vec![0u32; k],
                seed: rng_seed ^ ((ti as u64 + 1).wrapping_mul(0x517C_C1B7_2722_0A95)),
                belief_idx: ti % nb,
                sims: 0,
                deepest: 1,
            }
        })
        .collect();

    let n_alt = k.saturating_sub(1);
    let max_waves: u32 = if hard_ms >= 130 { 8 } else if hard_ms >= 85 { 7 } else { 5 };

    // Wave 0..n_alt: Warmup paired coverage across all arms, followed by PUCT-guided paired waves!
    for wave in 0..max_waves {
        if (t0.elapsed().as_millis() as u64) >= hard_ms {
            break;
        }
        // Choose one paired `(arm_0, alt_arm)` per tree
        let chosen_alts: Vec<usize> = trees
            .iter()
            .enumerate()
            .map(|(ti, tr)| {
                if (wave as usize) < n_alt {
                    1 + ((ti + wave as usize) % n_alt)
                } else {
                    let sqrt_n = (tr.sims.max(1) as f64).sqrt();
                    let mut best_a = 1usize;
                    let mut best_u = -1e18f64;
                    for a in 1..k {
                        let qd = tr.diff_sum[a] / (tr.pair_n[a].max(1) as f64);
                        let u = c_puct * (tr.arena[0].priors[a] as f64) * sqrt_n / (1.0 + tr.pair_n[a] as f64);
                        if qd + u > best_u {
                            best_u = qd + u;
                            best_a = a;
                        }
                    }
                    best_a
                }
            })
            .collect();

        // Phase A: Expand `n_trees` paired `(arm 0, alt_arm)` trajectories to 4-6 ply leaves in parallel!
        let mut expanded: Vec<(
            (FlatBattleState, Vec<(usize, usize)>, u8, bool, f32),
            (FlatBattleState, Vec<(usize, usize)>, u8, bool, f32),
        )> = trees
            .par_iter_mut()
            .enumerate()
            .map(|(ti, tr)| {
                let sync_seed = tr.seed ^ (((wave as u64) + 1).wrapping_mul(104_729));
                let bel = &beliefs[tr.belief_idx];
                let r0 = expand_puct_path_to_leaf(
                    &mut tr.arena,
                    bel,
                    0,
                    fallback_regime,
                    sync_seed,
                    c_puct,
                    max_depth,
                    leaf_horizon,
                    t0,
                    wall_cap_ms,
                );
                let ra = expand_puct_path_to_leaf(
                    &mut tr.arena,
                    bel,
                    chosen_alts[ti],
                    fallback_regime,
                    sync_seed,
                    c_puct,
                    max_depth,
                    leaf_horizon,
                    t0,
                    wall_cap_ms,
                );
                (r0, ra)
            })
            .collect();

        // Guard before GPU/CPU batch inference so last wave NEVER overshoots the 250ms/300ms hard cap!
        if (t0.elapsed().as_millis() as u64) >= hard_ms.saturating_sub(15) && wave >= n_alt as u32 {
            break;
        }
        if (t0.elapsed().as_millis() as u64) >= wall_cap_ms {
            break;
        }

        // Phase B: Single batched Rust `ort` CUDA/CPU Value-Head evaluation for all non-terminal leaves!
        let mut nonterm_refs: Vec<&FlatBattleState> = Vec::with_capacity(n_trees * 2);
        let mut nonterm_map: Vec<(usize, u8)> = Vec::with_capacity(n_trees * 2);
        for (ti, (r0, ra)) in expanded.iter().enumerate() {
            if !r0.3 {
                nonterm_refs.push(&r0.0);
                nonterm_map.push((ti, 0));
            }
            if !ra.3 {
                nonterm_refs.push(&ra.0);
                nonterm_map.push((ti, 1));
            }
        }

        let mut nn_v0 = vec![None::<f32>; n_trees];
        let mut nn_va = vec![None::<f32>; n_trees];
        if !nonterm_refs.is_empty() {
            if let Some(vals) = batch_eval_leaf_values_ort(&nonterm_refs) {
                for (idx, &(ti, slot)) in nonterm_map.iter().enumerate() {
                    if idx < vals.len() {
                        if slot == 0 {
                            nn_v0[ti] = Some(vals[idx]);
                        } else {
                            nn_va[ti] = Some(vals[idx]);
                        }
                    }
                }
            }
        }

        if (t0.elapsed().as_millis() as u64) >= wall_cap_ms {
            break;
        }

        // Phase C: Backpropagate blended leaf values & update Paired-CRN statistics!
        let w = leaf_blend_w.clamp(0.0, 1.0);
        for (ti, (r0, ra)) in expanded.drain(..).enumerate() {
            let tr = &mut trees[ti];
            let alt = chosen_alts[ti];
            let v0 = if r0.3 {
                r0.4 as f64
            } else if let Some(nv) = nn_v0[ti] {
                ((1.0 - w) * r0.4 + w * value_to_bb_score(nv)) as f64
            } else {
                r0.4 as f64
            };
            let va = if ra.3 {
                ra.4 as f64
            } else if let Some(nv) = nn_va[ti] {
                ((1.0 - w) * ra.4 + w * value_to_bb_score(nv)) as f64
            } else {
                ra.4 as f64
            };

            for &(ni, ai) in &r0.1 {
                tr.arena[ni].q_sum[ai] += v0;
                tr.arena[ni].visits[ai] += 1;
                tr.arena[ni].total_visits += 1;
            }
            for &(ni, ai) in &ra.1 {
                tr.arena[ni].q_sum[ai] += va;
                tr.arena[ni].visits[ai] += 1;
                tr.arena[ni].total_visits += 1;
            }
            let diff = va - v0;
            tr.diff_sum[alt] += diff;
            tr.diff_sq[alt] += diff * diff;
            tr.pair_n[alt] += 1;
            tr.pair_n[0] += 1;
            tr.sims += 2;
            tr.deepest = tr.deepest.max(r0.2).max(ra.2);
        }
    }

    let mut q_sum = vec![0.0f64; k];
    let mut diff_sum = vec![0.0f64; k];
    let mut diff_sq = vec![0.0f64; k];
    let mut visits = vec![0u32; k];
    let mut total_sims = 0u32;
    let mut max_d = 1u8;
    for tr in &trees {
        for ci in 0..k {
            q_sum[ci] += tr.arena[0].q_sum[ci];
            diff_sum[ci] += tr.diff_sum[ci];
            diff_sq[ci] += tr.diff_sq[ci];
            visits[ci] += tr.pair_n[ci];
        }
        total_sims += tr.sims;
        if tr.deepest > max_d { max_d = tr.deepest; }
    }

    let mut cand_q = vec![0.0f32; k];
    let mut cand_diff = vec![0.0f32; k];
    let mut cand_se = vec![0.0f32; k];
    let mut cand_lcb = vec![0.0f32; k];
    let mut best_idx = 0usize;
    let mut best_lcb = 0.0f32;
    let q0 = (q_sum[0] / (visits[0].max(1) as f64)) as f32;
    cand_q[0] = q0;
    for ci in 1..k {
        let n = visits[ci].max(1) as f64;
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
        cand_q[ci] = q0 + (mean_d as f32);
        if lcb > best_lcb {
            best_lcb = lcb;
            best_idx = ci;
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
) -> ISMCTSResult {
    let t0 = Instant::now();
    let hard_ms = budget_ms.clamp(5, 400); // Offline <= 165ms fast mode; live <= 400ms under 550ms HTTP timeout

    let cands: Vec<CandidateAction> = if mode_macro {
        let rt = if root_uid < state.n_actors { state.actors[root_uid].tile } else { 0 };
        (0..4u8).map(|rg| CandidateAction { kind: 20 + rg, dest_tile: rt, target_uid: -1, prio_q: 100 }).collect()
    } else {
        // Phase 3: expand up to 6 atomic candidates at root!
        generate_candidates_rs(state, root_uid, 6)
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
        Some(p) if !p.is_empty() => {
            let mut v = Vec::with_capacity(k);
            let mut s = 0.0f32;
            for i in 0..k {
                let pv = if i < p.len() {
                    p[i].max(0.02)
                } else {
                    ((cands[i].prio_q as f32 - 60.0).max(5.0) / 100.0).clamp(0.05, 0.30)
                };
                v.push(pv);
                s += pv;
            }
            for x in &mut v { *x /= s.max(1e-6); }
            v
        }
        _ => vec![1.0 / (k as f32); k],
    };

    // === ATOMIC MODE: Wave-Batched 4-6 Ply PUCT + Rust `ort` Value Leaf Cutoff when loaded & enabled! ===
    if !mode_macro && leaf_blend_w > 0.0 && ort_eval::has_value_model() {
        return run_wave_batched_puct_value_cutoff(
            &beliefs,
            root_uid,
            &cands,
            &priors,
            fallback_regime,
            rng_seed,
            t0,
            hard_ms,
            leaf_blend_w,
            leaf_horizon,
            puct_max_depth,
        );
    }

    // === ATOMIC MODE (Classic full-playout fallback): Paired-CRN 3-Ply Multi-Unit Belief-State PUCT Forest! ===
    if !mode_macro {
        let n_trees = if state.n_actors >= 28 { 16usize } else { 22usize };
        let max_iters_per_tree: u32 = if hard_ms >= 280 { 42 } else if hard_ms >= 150 { 28 } else if hard_ms >= 100 { 24 } else { 14 };
        let tree_results: Vec<(Vec<f64>, Vec<f64>, Vec<f64>, Vec<u32>, u32, u8)> = (0..n_trees)
            .into_par_iter()
            .map(|ti| {
                let tseed = rng_seed ^ ((ti as u64 + 1).wrapping_mul(0x517C_C1B7_2722_0A95));
                run_multi_unit_puct_tree(
                    &beliefs[ti % nb],
                    root_uid,
                    &cands,
                    &priors,
                    fallback_regime,
                    tseed,
                    ti,
                    t0,
                    hard_ms,
                    max_iters_per_tree,
                    3, // 3 allied decision plies (+ intervening enemy counterattacks = 3-6 total plies!)
                )
            })
            .collect();

        let mut q_sum = vec![0.0f64; k];
        let mut diff_sum = vec![0.0f64; k];
        let mut diff_sq = vec![0.0f64; k];
        let mut visits = vec![0u32; k];
        let mut total_sims = 0u32;
        let mut max_d = 1u8;
        for (qs, ds, dsq, vs, ns, md) in tree_results {
            for ci in 0..k {
                q_sum[ci] += qs[ci];
                diff_sum[ci] += ds[ci];
                diff_sq[ci] += dsq[ci];
                visits[ci] += vs[ci];
            }
            total_sims += ns;
            if md > max_d { max_d = md; }
        }
        let mut cand_q = vec![0.0f32; k];
        let mut cand_diff = vec![0.0f32; k];
        let mut cand_se = vec![0.0f32; k];
        let mut cand_lcb = vec![0.0f32; k];
        let mut best_idx = 0usize;
        let mut best_lcb = 0.0f32;
        let q0 = (q_sum[0] / (visits[0].max(1) as f64)) as f32;
        cand_q[0] = q0;
        for ci in 1..k {
            let n = visits[ci].max(1) as f64;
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
            cand_q[ci] = q0 + (mean_d as f32);
            if lcb > best_lcb {
                best_lcb = lcb;
                best_idx = ci;
            }
        }
        return ISMCTSResult {
            best_idx,
            best_cand: cands[best_idx],
            cands,
            cand_q,
            cand_diff,
            cand_se,
            cand_lcb,
            cand_visits: visits,
            total_sims,
            max_depth_reached: max_d,
            elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
        };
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
        (hard_ms + 70).min(235)
    } else {
        (hard_ms + 60).min(440)
    };
    let warmup_n = if state.n_actors >= 24 { nb.min(4) } else { nb.min(6) };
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
