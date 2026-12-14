//! Monster actions, including the individual tail attack variants.

use super::actions::{TAIL_SUB_AUTO, TAIL_SUB_BIG, TAIL_SUB_SPLIT, TAIL_SUB_STD};
use super::geometry::{aoe_split_tiles, aoe_swing_tiles};
use super::control::find_knockback_dest;
use crate::combat::{
    AttackProfile, apply_direct_hp_damage, apply_fly_swarm_action_fatigue,
    banner_resolve_aura_bonus, execute_attack, flush_pending_death_bursts, move_actor,
    validate_cover_ally_links,
};
use crate::hex::{compute_reachable, zoc_count_at};
use crate::state::*;

/// Category 4 Monster: Hexe `actives.hex` (4 AP, r=1..8, links Hexe HP damage onto cursed target).
pub fn execute_mon_hex_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[ti].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_MON_HEX) == 0 || (a.effects & EFF_HEX_MASTER) != 0 {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_HEX, 4, 15);
    let d = b.map.tile_dist(a.tile, b.actors[ti].tile);
    if !(1..=8).contains(&d) || a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.actors[uid].effects |= EFF_HEX_MASTER;
    b.actors[uid].hex_link_uid = ti as i8;
    // Gen 88 (#22): Hexe Hex Master lasts 1 turn and expires at caster's next turn start
    b.actors[uid].hex_turns = 1;
    true
}

/// Category 4 Monster: Hexe `actives.charm` (5 AP, r=1..7, 2 morale checks vs Bravery -> temporary side flip!).
pub fn execute_mon_charm_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[ti].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_MON_CHARM) == 0 || b.actors[ti].is_undead() || (b.actors[ti].effects & EFF_CHARMED) != 0 {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_CHARM, 5, 20);
    let d = b.map.tile_dist(a.tile, b.actors[ti].tile);
    if !(1..=7).contains(&d) || a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    let brv = (b.actor_effective_bravery(ti).round() as i32 + banner_resolve_aura_bonus(b, ti)).clamp(15, 95);
    let fail1 = b.rng.randint(1, 100) > brv;
    let fail2 = b.rng.randint(1, 100) > brv;
    if fail1 || fail2 {
        b.actors[ti].effects |= EFF_CHARMED;
        b.actors[ti].charm_turns = 2;
        // Gen 88 (#23): track exact charming Hexe for multi-Hexe death uncharm & preserve original side
        b.actors[ti].charmed_by_uid = uid as i16;
        b.actors[ti].side = a.side;
    }
    true
}

/// Category 4 Monster: Nachzehrer `actives.gruesome_feast` (consumes corpse -> full heal + tier 1->2->3 evolution).
pub fn execute_mon_feast_rs(b: &mut FlatBattleState, uid: usize, corpse_t: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() || corpse_t < 0 || (corpse_t as usize) >= b.map.n_tiles {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_MON_FEAST) == 0 || (b.corpse_tile[corpse_t as usize] & CORPSE_PRESENT) == 0 {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_GRUESOME_FEAST, 4, 15);
    if corpse_t != a.tile {
        if a.is_rooted() || b.occ_actor[corpse_t as usize] >= 0 {
            return false;
        }
        let rg = compute_reachable(b, uid, a.ap - ap_c);
        if rg.best_ap[corpse_t as usize] >= 99 {
            return false;
        }
        if !move_actor(b, uid, corpse_t, rg.best_ap[corpse_t as usize], rg.best_fat[corpse_t as usize], rg.best_steps[corpse_t as usize]) {
            return false;
        }
    }
    if b.actors[uid].ap < ap_c || (b.actors[uid].uses_fatigue() && b.actors[uid].fat + fat_c > b.actors[uid].fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.corpse_tile[corpse_t as usize] = 0;
    b.corpse_max_hp[corpse_t as usize] = 0;
    b.corpse_armor[corpse_t as usize] = 0;
    b.corpse_armor_parts[corpse_t as usize] = [-1; 4];
    if b.actors[uid].nach_tier < 3 {
        b.actors[uid].nach_tier = (b.actors[uid].nach_tier + 1).min(3);
        b.actors[uid].hp_max += 45;
        b.actors[uid].dmg_min += 8;
        b.actors[uid].dmg_max += 12;
        if b.actors[uid].nach_tier >= 3 {
            b.actors[uid].tac_abil_mask |= TAC_MON_SWALLOW;
            b.actors[uid].flags |= FL_HVT_ELITE;
        }
    }
    b.actors[uid].hp = b.actors[uid].hp_max;
    true
}

/// Category 4 Monster: Tier-3 Nachzehrer `actives.swallow_whole` (9 AP / 25 Fat, r=1; 10..=20 HP damage leaving min 5 HP, detaches target until Nachzehrer dies).
pub fn execute_mon_swallow_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[ti].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_MON_SWALLOW) == 0 || a.nach_tier < 3 || a.swallowed_uid >= 0 {
        return false;
    }
    // Gen 88 (#61): Hostile target, and enemy Nachzehrer can only swallow player-controlled units!
    if b.actors[ti].side == a.side || (a.side == 1 && (b.actors[ti].effects2 & EFF2_NON_PLAYER_CTRL) != 0) {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_SWALLOW_WHOLE, 9, 25);
    let tt = b.actors[ti].tile;
    if b.map.tile_dist(a.tile, tt) != 1 || (b.map.levels[a.tile as usize] - b.map.levels[tt as usize]).abs() > 1 {
        return false;
    }
    if b.actors[ti].is_rooted()
        || b.actors[ti].base_reach >= 9
        || (b.actors[ti].flags & FL_IMM_KB) != 0
        || (b.actors[ti].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) != 0
    {
        return false;
    }
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    apply_fly_swarm_action_fatigue(b, uid);
    b.actors[uid].swallowed_uid = ti as i8;
    if tt >= 0 && (tt as usize) < b.map.n_tiles && b.occ_actor[tt as usize] == ti as i16 {
        b.occ_actor[tt as usize] = -1;
    }
    for occ in &mut b.occ_actor[..b.map.n_tiles] {
        if *occ == ti as i16 {
            *occ = -1;
        }
    }
    b.actors[ti].tile = -1;
    b.actors[ti].effects |= EFF_SWALLOWED;
    b.actors[ti].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    // Gen 88 (#61): Swallow deals 10..=20 HP damage leaving min 5 HP!
    if b.actors[ti].hp > 5 {
        let dmg = b.rng.randint(10, 20) as i16;
        let nhp = (b.actors[ti].hp - dmg).max(5);
        let lost = (b.actors[ti].hp - nhp) as i32;
        b.actors[ti].hp = nhp;
        if a.side == 0 { b.p_dmg += lost; } else { b.e_dmg += lost; }
    }
    if !b.actors[ti].is_undead() && b.actors[ti].morale != MORALE_IGNORE {
        b.actors[ti].morale = MORALE_BREAKING;
    }
    true
}

/// Category 4 Monster: Serpent `actives.serpent_hook` (6 AP / 20 Fat, r=1..3, unrooted caster, pull_lvl <= user_lvl & dist(nb, orig_tgt) <= 2, falling dmg + Stagger).
pub fn execute_mon_serpent_hook_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[ti].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_MON_SERPENT_HOOK) == 0 || a.is_rooted() {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_SERPENT_HOOK, 6, 20);
    let (rmin, rmax) = a.slot_range(SSID_SERPENT_HOOK, 1, 3);
    let at = a.tile;
    let tt = b.actors[ti].tile;
    let d = b.map.tile_dist(at, tt);
    if d < rmin
        || d > rmax
        || (b.actors[ti].flags & FL_IMM_KB) != 0
        || b.actors[ti].is_rooted()
        || (b.actors[ti].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) != 0
        || a.ap < ap_c
        || (a.uses_fatigue() && a.fat + fat_c > a.fat_max)
    {
        return false;
    }
    let user_lvl = b.map.levels[at as usize];
    let mut pull_t: i16 = -1;
    let mut best_adj = -1i32;
    for dir in 0..6 {
        let nb = b.map.neighbors[at as usize][dir];
        if nb >= 0
            && b.occ_actor[nb as usize] < 0
            && b.map.static_blocked[nb as usize] == 0
            && b.map.levels[nb as usize] <= user_lvl
            && b.map.tile_dist(nb, tt) <= 2
        {
            let adj_s = zoc_count_at(b, nb, b.actors[ti].side);
            if adj_s > best_adj {
                best_adj = adj_s;
                pull_t = nb;
            }
        }
    }
    if pull_t < 0 {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    apply_fly_swarm_action_fatigue(b, uid);
    let orig_tgt_lvl = b.map.levels[tt as usize];
    let pull_lvl = b.map.levels[pull_t as usize];
    b.occ_actor[tt as usize] = -1;
    b.occ_actor[pull_t as usize] = ti as i16;
    b.actors[ti].tile = pull_t;
    b.actors[ti].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    validate_cover_ally_links(b, ti);
    let lvl_drop = (orig_tgt_lvl as i32 - pull_lvl as i32).abs();
    if lvl_drop >= 2 {
        let fdmg = ((lvl_drop - 1) * 10) as i16;
        apply_direct_hp_damage(b, uid, ti, fdmg);
        if b.actors[ti].alive() && b.actors[ti].uses_fatigue() {
            b.actors[ti].fat = (b.actors[ti].fat + 5).min(b.actors[ti].fat_max);
        }
    }
    if b.actors[ti].alive() {
        b.actors[ti].stagger_turns = b.actors[ti].stagger_turns.max(2);
        b.actors[ti].effects |= EFF_STAGGERED;
    }
    true
}

/// Category 4 Monster: Schrat `actives.grow_shield` (5 AP / 50 Fat; regrows 32-durability `schrat_shield`, mdef=20, rdef=20).
pub fn execute_mon_grow_shield_rs(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_MON_GROW_SHIELD) == 0 || a.has_shield() {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_GROW_SHIELD, 5, 50);
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.actors[uid].flags |= FL_HAS_SHIELD;
    b.actors[uid].sh_cond = 32;
    b.actors[uid].sh_mdef = 20;
    b.actors[uid].sh_rdef = 20;
    true
}

/// Category 4 Monster: Lindwurm `actives.tail_slam` / `tail_slam_big` / `tail_slam_split` (4 AP; 3-arc / 6-ring / 2-line;
/// 60..120 dmg / 0.35 dir / 1.5 arm fallback; mutually-exclusive 1=Daze 2T, 2=Knockback [non-split], 3=Stun 1T).
/// Supports coexisting variants via `sub` (`TAIL_SUB_AUTO = -1`, `TAIL_SUB_STD = 0`, `TAIL_SUB_BIG = 1`, `TAIL_SUB_SPLIT = 2`).
pub fn execute_mon_tail_slam_sub_rs(b: &mut FlatBattleState, uid: usize, aim_t: i16, sub: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() || aim_t < 0 {
        return false;
    }
    let a = b.actors[uid];
    let own_t = a.tile;
    if own_t < 0 || (own_t as usize) >= b.map.n_tiles {
        return false;
    }
    let own_lvl = b.map.levels[own_t as usize];
    let side = a.side;

    let eval_variant = |v_sub: i16| -> Option<(u8, i16, i16, bool, bool, [usize; 6], usize, i32)> {
        let (req_bit, ts_ssid, def_fat, is_big, is_split) = match v_sub {
            TAIL_SUB_STD => (TAC_MON_TAIL_SLAM, SSID_TAIL_SLAM, 20i16, false, false),
            TAIL_SUB_BIG => (TAC_MON_TAIL_SLAM_BIG, SSID_TAIL_SLAM_BIG, 25i16, true, false),
            TAIL_SUB_SPLIT => (TAC_MON_TAIL_SLAM_SPLIT, SSID_TAIL_SLAM_SPLIT, 25i16, false, true),
            _ => return None,
        };
        if (a.tac_abil_mask & req_bit) == 0 || a.is_live_slot_root_unusable(ts_ssid) {
            return None;
        }
        let (ap_c, fat_c) = a.slot_ap_fat(ts_ssid, 4, def_fat);
        if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
            return None;
        }
        let mut tile_buf = [-1i16; 6];
        let mut nt_tiles = 0usize;
        if is_big {
            for dir in 0..6 {
                let nb = b.map.neighbors[own_t as usize][dir];
                if nb >= 0 {
                    tile_buf[nt_tiles] = nb;
                    nt_tiles += 1;
                }
            }
        } else if is_split {
            if b.map.tile_dist(own_t, aim_t) != 1 {
                return None;
            }
            let (ln, nl) = aoe_split_tiles(&b.map, own_t, aim_t);
            for k in 0..nl.min(6) {
                tile_buf[k] = ln[k];
            }
            nt_tiles = nl.min(6);
        } else {
            if b.map.tile_dist(own_t, aim_t) != 1 {
                return None;
            }
            let (arc, na) = aoe_swing_tiles(&b.map, own_t, aim_t);
            for k in 0..na.min(6) {
                tile_buf[k] = arc[k];
            }
            nt_tiles = na.min(6);
        }
        let mut tgts = [0usize; 6];
        let mut nt = 0usize;
        let mut n_foes = 0i32;
        let mut n_allies = 0i32;
        for &t in &tile_buf[..nt_tiles] {
            if t >= 0
                && (t as usize) < b.map.n_tiles
                && (b.map.levels[t as usize] - own_lvl).abs() <= 1
                && b.occ_actor[t as usize] >= 0
            {
                let u = b.occ_actor[t as usize] as usize;
                let hit_ok = if is_big {
                    (b.actors[u].effects2 & EFF2_LINDWURM_FLAG) == 0
                } else {
                    b.actors[u].side != side && (b.actors[u].effects2 & EFF2_LINDWURM_FLAG) == 0
                };
                if u != uid && b.actors[u].alive() && !b.actors[u].non_combatant() && hit_ok {
                    tgts[nt] = u;
                    nt += 1;
                    if b.actors[u].side != side {
                        n_foes += 1;
                    } else {
                        n_allies += 1;
                    }
                }
            }
        }
        if nt == 0 || (sub == TAIL_SUB_AUTO && n_foes == 0) {
            return None;
        }
        let score = n_foes * 100 - n_allies * 120 - (fat_c as i32);
        Some((ts_ssid, ap_c, fat_c, is_big, is_split, tgts, nt, score))
    };

    let chosen = if sub == TAIL_SUB_AUTO {
        let mut best: Option<(u8, i16, i16, bool, bool, [usize; 6], usize, i32)> = None;
        for v in [TAIL_SUB_STD, TAIL_SUB_BIG, TAIL_SUB_SPLIT] {
            if let Some(cand) = eval_variant(v) {
                if best.map_or(true, |b_cur| cand.7 > b_cur.7) {
                    best = Some(cand);
                }
            }
        }
        best
    } else {
        eval_variant(sub)
    };
    let Some((ts_ssid, ap_c, fat_c, _is_big, is_split, tgts, nt, _)) = chosen else {
        return false;
    };
    let saved_dmin = b.actors[uid].dmg_min;
    let saved_dmax = b.actors[uid].dmg_max;
    let use_tail_fallback = saved_dmin < 60;
    if use_tail_fallback {
        b.actors[uid].dmg_min = 60;
        b.actors[uid].dmg_max = 120;
    }
    let mut p = AttackProfile::primary_of(&b.actors[uid]);
    p.is_ranged = false;
    p.is_aoe = true;
    p.ap_cost = ap_c;
    p.fat_cost = fat_c;
    p.fat_is_final = true;
    p.dmg_mult = 1.0;
    p.dir_mult = 0.35;
    p.arm_mult = 1.5;
    if let Some((sl, dm)) = a.find_skill_slot_with_meta(ts_ssid) {
        p.hit_bonus = sl.hit_bonus as i32;
        if sl.dir_mult_pct > 0 {
            p.dir_mult = (sl.dir_mult_pct as f32) * 0.01;
        }
        if sl.arm_mult_pct > 0 {
            p.arm_mult = (sl.arm_mult_pct as f32) * 0.01;
        }
        p.dmg_meta = dm;
        p.no_hitchance = (dm & SDMG_NO_HITCHANCE) != 0;
    } else if !is_split {
        p.hit_bonus = -5;
    }
    let mut used_kb_tiles = [-1i16; 6];
    let mut n_kb_used = 0usize;
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
    for (idx, &tu) in tgts[..nt].iter().enumerate() {
        if !b.actors[uid].alive() || !b.actors[tu].alive() {
            continue;
        }
        let mut pi = p;
        if idx > 0 {
            pi.ap_cost = 0;
            pi.fat_cost = 0;
            pi.later_hit = true;
        }
        let hp_before = b.actors[tu].hp;
        let arm_before = b.actors[tu].body_arm + b.actors[tu].head_arm;
        execute_attack(b, uid, tu, &pi);
        if b.actors[tu].alive() && (b.actors[tu].hp < hp_before || b.actors[tu].body_arm + b.actors[tu].head_arm < arm_before) {
            // Gen 88 (#63): Vanilla Lindwurm Tail Slam rolls 1..=3 mutually exclusive CC!
            let cc_roll = b.rng.randint(1, 3);
            match cc_roll {
                1 => {
                    if (b.actors[tu].flags2 & FL2_IMM_DAZE) == 0 {
                        b.actors[tu].daze_turns = b.actors[tu].daze_turns.max(2);
                        b.actors[tu].effects |= EFF_DAZED;
                    }
                }
                2 => {
                    if !is_split
                        && (b.actors[tu].flags & FL_IMM_KB) == 0
                        && !b.actors[tu].is_rooted()
                        && (b.actors[tu].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                    {
                        let tt = b.actors[tu].tile;
                        let push_t = find_knockback_dest(b, b.actors[uid].tile, tt);
                        if push_t >= 0 && !used_kb_tiles[..n_kb_used].contains(&push_t) {
                            if n_kb_used < 6 {
                                used_kb_tiles[n_kb_used] = push_t;
                                n_kb_used += 1;
                            }
                            b.occ_actor[tt as usize] = -1;
                            b.occ_actor[push_t as usize] = tu as i16;
                            b.actors[tu].tile = push_t;
                            b.actors[tu].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                            validate_cover_ally_links(b, tu);
                        }
                    }
                }
                _ => {
                    if (b.actors[tu].flags & FL_IMM_STUN) == 0
                        && (b.actors[tu].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                    {
                        b.actors[tu].stun_turns = b.actors[tu].stun_turns.max(1);
                        b.actors[tu].effects |= EFF_STUNNED;
                        b.actors[tu].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                        b.actors[tu].effects2 &= !EFF2_BEARDED_BLADE;
                        validate_cover_ally_links(b, tu);
                    }
                }
            }
        }
    }
    if use_tail_fallback {
        b.actors[uid].dmg_min = saved_dmin;
        b.actors[uid].dmg_max = saved_dmax;
    }
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
    if b.death_burst_defer_depth == 0 {
        flush_pending_death_bursts(b);
    }
    true
}

/// Backward-compatible wrapper selecting the best affordable Lindwurm Tail Slam variant (`TAIL_SUB_AUTO`).
#[inline]
pub fn execute_mon_tail_slam_rs(b: &mut FlatBattleState, uid: usize, aim_t: i16) -> bool {
    execute_mon_tail_slam_sub_rs(b, uid, aim_t, TAIL_SUB_AUTO)
}
