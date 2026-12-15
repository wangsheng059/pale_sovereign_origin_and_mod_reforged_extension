//! Shield action costs, spearwall coverage and defensive positioning.

use super::control::is_ranged_ammo_depleted;
use crate::combat::{AttackProfile, calc_hitchance, expected_damage_against};
use crate::hex::{compute_reachable, has_los, has_shield_sergeant_2tile, zoc_count_at};
use crate::state::*;

/// Exact Reforged `shieldwall.nut:453`: uses `SkillSlot` runtime AP/Fat (calibrated 12 Fat for enemies, 20 for players),
/// and 2-tile Shield Sergeant ally halves Shieldwall AP (min 2) & Fatigue!
#[inline]
pub fn shieldwall_costs(b: &FlatBattleState, uid: usize) -> (i16, i16) {
    let a = &b.actors[uid];
    let (mut ap, mut fat) = a.slot_ap_fat(SSID_SHIELDWALL, 4, if a.side == 1 { 12 } else { 20 });
    if has_shield_sergeant_2tile(b, uid) && (a.flags2 & FL2_LIVE_SKILLS) == 0 {
        ap = (ap / 2).max(2);
        fat /= 2;
    }
    (ap, fat)
}

/// Exact Reforged `rf_shield_bash_skill.nut`: 15 Fat base, 11 Fat with Shield Mastery (`floor(15 * 0.75)`).
#[inline]
pub fn shield_bash_fat(a: &FlatActor) -> i16 {
    if (a.perks & PERK_SHIELD_MASTERY) != 0 { 11 } else { 15 }
}

/// Returns `true` if `e` is a mindless rusher / beast / charger that walks into Spearwall in live Battle Brothers
/// (Zombies, Beasts, Orc Young/Berserker chargers), as opposed to disciplined humanoids/skeletons that route around it.
#[inline]
pub fn is_spearwall_rusher_rs(e: &FlatActor) -> bool {
    (e.flags & FL_BEAST) != 0
        || (e.flags2 & FL2_HAS_CHARGE) != 0
        || ((e.flags & FL_UNDEAD) != 0
            && (e.flags & FL_SKELETON) == 0
            && (e.flags & FL_HVT_CASTER) == 0
            && (e.flags2 & FL2_IS_ENEMY_GHOST) == 0)
}

/// Count active hostile Spearwall actors adjacent (within level diff <= 1) to `tile`.
#[inline]
pub fn adj_hostile_spearwall_count(b: &FlatBattleState, tile: i16, my_side: u8) -> i32 {
    if tile < 0 {
        return 0;
    }
    let tu = tile as usize;
    let t_lvl = b.map.levels[tu];
    let mut cnt = 0i32;
    for d in 0..6 {
        let nb = b.map.neighbors[tu][d];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
            let eu = b.occ_actor[nb as usize] as usize;
            let ea = &b.actors[eu];
            if ea.alive()
                && ea.side != my_side
                && (ea.effects & EFF_SPEARWALL) != 0
                && (t_lvl - b.map.levels[nb as usize]).abs() <= 1
            {
                cnt += 1;
            }
        }
    }
    cnt
}

/// Gen 87 Pillar 0 #5: 1:1 Rust geometric mirror of Squirrel `evaluateSpearwallPotential`
/// (`battle_assessment.nut:1670-1801`). Enforces ally screening exclusion, open facing neighbor,
/// and post-contact tightening (`engaged_allies_pre > 0` requires `d == 2` or unscreened charger `d <= 3`).
#[derive(Copy, Clone, Debug, Default)]
pub struct SpearwallPotentialRs {
    pub open_facing_hexes: i32,
    pub unscreened_total: i32,
    pub unscreened_dist2: i32,
    pub unscreened_charger_dist3: i32,
    pub unscreened_rusher_total: i32,
    pub engaged_allies_pre: i32,
    pub n_allies_within_2: i32,
    pub n_living_allies: i32,
    pub has_charger_or_beast_threat: bool,
    pub on_choke_or_high_ground: bool,
    pub valid_for_cand: bool,
}

pub fn evaluate_spearwall_potential_rs(b: &FlatBattleState, uid: usize) -> SpearwallPotentialRs {
    let mut res = SpearwallPotentialRs::default();
    if uid >= b.n_actors {
        return res;
    }
    let a = &b.actors[uid];
    if !a.alive() || a.tile < 0 || (a.tile as usize) >= b.map.n_tiles {
        return res;
    }
    let side = a.side;
    let au = a.tile as usize;
    let a_lvl = b.map.levels[au];

    for j in 0..b.n_actors {
        let al = &b.actors[j];
        if al.alive() && !al.non_combatant() && al.side == side && al.tile >= 0 {
            res.n_living_allies += 1;
            if j != uid && b.map.tile_dist(a.tile, al.tile) <= 2 {
                res.n_allies_within_2 += 1;
            }
            if zoc_count_at(b, al.tile, side) >= 1 {
                res.engaged_allies_pre += 1;
            }
        }
    }

    let mut adj_blk_self = 0i32;
    for d in 0..6 {
        let nb = b.map.neighbors[au][d];
        if nb < 0 || b.map.static_blocked[nb as usize] != 0 {
            adj_blk_self += 1;
        }
    }
    let mut min_unscr_foe_lvl: i8 = 99;

    for i in 0..b.n_actors {
        let e = &b.actors[i];
        if !e.alive() || e.non_combatant() || e.is_immobile_mortar() || e.side == side || e.tile < 0 || e.morale == MORALE_FLEEING {
            continue;
        }
        if e.is_ranged() {
            continue;
        }
        let df = b.map.tile_dist(a.tile, e.tile);
        let is_rusher = is_spearwall_rusher_rs(e);
        let is_charger = (e.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER)) != 0 || (e.flags & FL_BEAST) != 0;
        let max_df = if is_charger { 5 } else { 4 };
        if df < 2 || df > max_df {
            continue;
        }
        let e_zoc = zoc_count_at(b, e.tile, e.side);
        let e_pending = e.is_turn_done == 0 || b.round <= 2;
        if e_zoc > 0 || !e_pending {
            continue;
        }
        // Rule 1: Ally screening exclusion (any living melee ally within <= 4 hexes strictly closer to `e`).
        let mut screened = false;
        for j in 0..b.n_actors {
            if j == uid {
                continue;
            }
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && !al.is_ranged() && al.tile >= 0
                && b.map.tile_dist(a.tile, al.tile) <= 4
                && b.map.tile_dist(al.tile, e.tile) < df
            {
                screened = true;
                break;
            }
        }
        if screened {
            continue;
        }
        // Rule 2: Must have at least 1 open passable adjacent facing hex strictly closer to `e`.
        let mut open_for_e = 0i32;
        for d in 0..6 {
            let nb = b.map.neighbors[au][d];
            if nb < 0 || (nb as usize) >= b.map.n_tiles {
                continue;
            }
            let nbu = nb as usize;
            if b.occ_actor[nbu] >= 0 || b.map.static_blocked[nbu] != 0 {
                continue;
            }
            if (b.map.levels[nbu] - a_lvl).abs() > 1 {
                continue;
            }
            let dn = b.map.tile_dist(nb, e.tile);
            if dn < df && (dn > 1 || (b.map.levels[nbu] - b.map.levels[e.tile as usize]).abs() <= 1) {
                open_for_e += 1;
            }
        }
        if open_for_e == 0 {
            continue;
        }
        res.open_facing_hexes = res.open_facing_hexes.max(open_for_e);
        res.unscreened_total += 1;
        min_unscr_foe_lvl = min_unscr_foe_lvl.min(b.map.levels[e.tile as usize]);
        if df == 2 {
            res.unscreened_dist2 += 1;
        }
        if is_rusher {
            res.unscreened_rusher_total += 1;
        }
        if is_charger {
            res.has_charger_or_beast_threat = true;
            if df <= 3 {
                res.unscreened_charger_dist3 += 1;
            }
        }
    }

    res.on_choke_or_high_ground = adj_blk_self >= 2 || (min_unscr_foe_lvl < 99 && a_lvl > min_unscr_foe_lvl);

    // Rule 3: Line cohesion & post-contact tightening (`engaged_allies_pre > 0` forbids backrow d>=3 non-charger Spearwall).
    let line_ok = res.n_allies_within_2 >= 1 || res.n_living_allies <= 2;
    let post_contact_ok = if res.engaged_allies_pre > 0 {
        res.unscreened_dist2 >= 1 || res.unscreened_charger_dist3 >= 1
    } else {
        res.unscreened_total >= 1
    };
    res.valid_for_cand = line_ok && res.open_facing_hexes >= 1 && post_contact_ok;
    res
}

/// Evaluate real pre-contact threats for a 0-ZoC Shieldbearer:
/// returns `(imminent_melee, in_range_shooters)` using actual enemy weapon ranges,
/// LoS, engagement state, and turn order (`is_turn_done == 0` or higher initiative).
pub fn shieldwall_precontact_threat(b: &FlatBattleState, uid: usize, foes: &[usize]) -> (bool, usize) {
    let a = &b.actors[uid];
    if a.tile < 0 {
        return (false, 0);
    }
    let my_lvl = b.map.levels[a.tile as usize] as i32;
    let my_init = a.effective_initiative();
    let mut imminent_melee = false;
    let mut in_range_shooters = 0usize;
    for &fi in foes {
        let e = &b.actors[fi];
        if !e.alive() || e.tile < 0 || e.morale == MORALE_FLEEING || e.is_stunned() {
            continue;
        }
        let e_zoc = zoc_count_at(b, e.tile, e.side);
        if e_zoc > 0 {
            continue;
        }
        let acts_before_next = e.is_turn_done == 0 || e.effective_initiative() > my_init;
        if !acts_before_next {
            continue;
        }
        let df = b.map.tile_dist(a.tile, e.tile);
        if e.is_ranged() {
            if !is_ranged_ammo_depleted(e) {
                let e_pri = AttackProfile::primary_of(e);
                let elev_b = ((b.map.levels[e.tile as usize] as i32) - my_lvl).max(0);
                let eff_rmax = (e_pri.max_r as i32) + elev_b;
                if df >= (e_pri.min_r as i32) && df <= eff_rmax && has_los(&b.map, e.tile, a.tile) {
                    in_range_shooters += 1;
                }
            }
        } else {
            let is_fast_rusher = (e.flags2 & FL2_HAS_CHARGE) != 0 || (e.flags & FL_BEAST) != 0 || e.ap_max > 9;
            let melee_reach_ok = if b.round == 1 {
                df <= 2 || (df <= 4 && is_fast_rusher)
            } else {
                df <= 3 || (df == 4 && is_fast_rusher)
            };
            if melee_reach_ok {
                imminent_melee = true;
            }
        }
    }
    (imminent_melee, in_range_shooters)
}

/// Zero-allocation map of whether any active melee foe can actually walk adjacent to a given tile on its next move,
/// using each enemy's real AP budget (`ap` if unacted, `ap_max` if acted), Pathfinder/terrain/elevation costs,
/// Orc Charge leap bonus, and frontline ZoC blocking via `compute_reachable`.
pub struct RangedPinThreatMap {
    pub unacted_pin: [u8; MAX_TILES],
    pub acted_pin: [u8; MAX_TILES],
}

impl RangedPinThreatMap {
    pub fn compute(b: &FlatBattleState, uid: usize, foes: &[usize]) -> Self {
        let mut out = Self {
            unacted_pin: [0; MAX_TILES],
            acted_pin: [0; MAX_TILES],
        };
        if uid >= b.n_actors {
            return out;
        }
        let a = &b.actors[uid];
        if a.tile < 0 {
            return out;
        }
        let my_tile = a.tile;
        for &fi in foes {
            let e = &b.actors[fi];
            if !e.alive()
                || e.tile < 0
                || e.morale == MORALE_FLEEING
                || e.is_stunned()
                || e.is_rooted()
                || e.is_ranged()
                || !e.has_zoc()
            {
                continue;
            }
            let e_zoc = zoc_count_at(b, e.tile, e.side);
            let has_fw = (e.skills & SK_FOOTWORK) != 0;
            // ZoC-pinned enemies without Footwork cannot walk off our frontline to pin a backline ranged unit;
            // only tiles directly adjacent to them remain ZoC-threatened.
            if e_zoc > 0 && !has_fw {
                let eu = e.tile as usize;
                let e_lvl = b.map.levels[eu];
                for d in 0..6 {
                    let nb = b.map.neighbors[eu][d];
                    if nb >= 0 && (nb as usize) < b.map.n_tiles && (b.map.levels[nb as usize] - e_lvl).abs() <= 1 {
                        if e.is_turn_done == 0 {
                            out.unacted_pin[nb as usize] = out.unacted_pin[nb as usize].saturating_add(1);
                        } else {
                            out.acted_pin[nb as usize] = out.acted_pin[nb as usize].saturating_add(1);
                        }
                    }
                }
                continue;
            }
            let raw_ap = if e.is_turn_done == 0 {
                e.ap.max(if b.round == 1 { e.ap_max } else { e.ap })
            } else {
                e.ap_max.max(2)
            };
            let move_ap = if e_zoc > 0 && has_fw { (raw_ap - 3).max(0) } else { raw_ap };
            if move_ap < 2 {
                continue;
            }
            let max_steps = (move_ap / 2) as i32 + if (e.flags2 & FL2_HAS_CHARGE) != 0 { 1 } else { 0 };
            if b.map.tile_dist(my_tile, e.tile) > max_steps + 6 {
                continue;
            }
            let rg_e = compute_reachable(b, fi, move_ap);
            let mut seen = [false; MAX_TILES];
            let mark_adj = |src: i16, seen_arr: &mut [bool; MAX_TILES]| {
                if src < 0 || (src as usize) >= b.map.n_tiles {
                    return;
                }
                let su = src as usize;
                let s_lvl = b.map.levels[su];
                for d in 0..6 {
                    let nb = b.map.neighbors[su][d];
                    if nb >= 0 && (nb as usize) < b.map.n_tiles && (b.map.levels[nb as usize] - s_lvl).abs() <= 1 {
                        seen_arr[nb as usize] = true;
                    }
                }
            };
            mark_adj(e.tile, &mut seen);
            for ri in 0..rg_e.n_reach {
                let rt = rg_e.reachable[ri];
                if rt < 0 {
                    continue;
                }
                mark_adj(rt, &mut seen);
                // If `e` can step adjacent to `my_tile` with >=2 AP left, it can also step onto `my_tile` once `uid` vacates it.
                if b.map.tile_dist(rt, my_tile) == 1
                    && (b.map.levels[rt as usize] - b.map.levels[my_tile as usize]).abs() <= 1
                    && move_ap - rg_e.best_ap[rt as usize] >= 2
                {
                    mark_adj(my_tile, &mut seen);
                }
            }
            if (e.flags2 & FL2_HAS_CHARGE) != 0 && move_ap >= 4 {
                for ri in 0..=rg_e.n_reach {
                    let base_t = if ri == 0 { e.tile } else { rg_e.reachable[ri - 1] };
                    if base_t < 0 {
                        continue;
                    }
                    let used_ap = if ri == 0 { 0 } else { rg_e.best_ap[base_t as usize] };
                    if move_ap - used_ap < 4 || (ri > 0 && zoc_count_at(b, base_t, e.side) > 0) {
                        continue;
                    }
                    for dir in 0..6 {
                        let m1 = b.map.neighbors[base_t as usize][dir];
                        if m1 < 0 || b.map.static_blocked[m1 as usize] != 0 || b.occ_actor[m1 as usize] >= 0 {
                            continue;
                        }
                        if (b.map.levels[m1 as usize] - b.map.levels[base_t as usize]).abs() > 1 {
                            continue;
                        }
                        let m2 = b.map.neighbors[m1 as usize][dir];
                        if m2 >= 0
                            && b.map.static_blocked[m2 as usize] == 0
                            && (b.occ_actor[m2 as usize] < 0 || m2 == my_tile)
                            && (b.map.levels[m2 as usize] - b.map.levels[m1 as usize]).abs() <= 1
                        {
                            mark_adj(m2, &mut seen);
                        }
                    }
                }
            }
            for t_idx in 0..b.map.n_tiles {
                if seen[t_idx] {
                    if e.is_turn_done == 0 {
                        out.unacted_pin[t_idx] = out.unacted_pin[t_idx].saturating_add(1);
                    } else {
                        out.acted_pin[t_idx] = out.acted_pin[t_idx].saturating_add(1);
                    }
                }
            }
        }
        out
    }

    #[inline]
    pub fn unacted(&self, tile: i16) -> u8 {
        if tile >= 0 && (tile as usize) < MAX_TILES { self.unacted_pin[tile as usize] } else { 0 }
    }

    #[inline]
    pub fn acted(&self, tile: i16) -> u8 {
        if tile >= 0 && (tile as usize) < MAX_TILES { self.acted_pin[tile as usize] } else { 0 }
    }

    #[inline]
    pub fn any_threat(&self, tile: i16) -> bool {
        self.unacted(tile) > 0 || self.acted(tile) > 0
    }

    #[inline]
    pub fn weighted_penalty(&self, tile: i16) -> f32 {
        (self.unacted(tile) as f32) * 48.0 + (self.acted(tile) as f32) * 26.0
    }
}

/// Returns `true` when raising Shieldwall on player Shieldbearer `uid` has negligible tactical value:
/// (1) Overwhelming endgame mop-up (`n_active_foes <= 2`, living allies >= 2x active foes, healthy >= 65% HP, `my_zoc <= 1`), OR
/// (2) Even if wounded or moderate MDef (`my_zoc == 1`, or `<= 2` in late cleanup `n_active_foes <= 3`), every adjacent active
///     enemy is ALSO engaged by a noticeably softer ally (`ally_mdef + 15 <= my_mdef`, not in Shieldwall/Indomitable) —
///     enemies will strike the softer brother instead of the shieldbearer, so attacking/stunning/pushing dominates Shieldwall.
pub fn is_low_value_shieldwall_rs(
    b: &FlatBattleState,
    uid: usize,
    foes: &[usize],
    my_zoc: i32,
) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    let a = &b.actors[uid];
    if a.side != 0 || !a.alive() || a.tile < 0 || !a.has_shield() {
        return false;
    }
    let mut n_active_foes = 0usize;
    for &fi in foes {
        if b.actors[fi].morale != MORALE_FLEEING {
            n_active_foes += 1;
        }
    }
    let mut n_living_allies = 0usize;
    for j in 0..b.n_actors {
        let al = &b.actors[j];
        if al.alive() && !al.non_combatant() && al.side == a.side && !al.is_summon() {
            n_living_allies += 1;
        }
    }
    let overwhelming_mopup = n_active_foes == 0
        || (n_active_foes <= 2 && n_living_allies >= n_active_foes * 2 && b.round >= 4);
    if overwhelming_mopup && a.hp_pct() >= 0.65 && my_zoc <= 1 {
        let (_, in_rng_s) = if my_zoc == 0 {
            shieldwall_precontact_threat(b, uid, foes)
        } else {
            (false, 0)
        };
        if in_rng_s < 3 {
            return true;
        }
    }
    let my_mdef = a.effective_mdef(0);
    // Low enemy hitchance guard: if all adjacent active melee foes already hit at near-floor (`<= 12%`,
    // or `<= 15%` when healthy >= 70% HP without heavy ranged pressure), spending 4 AP + 20 Fat on
    // Shieldwall yields minimal damage reduction compared to attacking/controlling.
    if my_zoc >= 1 {
        let au = a.tile as usize;
        let a_lvl = b.map.levels[au];
        let mut checked_foes = 0usize;
        let mut max_adj_hc = 0i32;
        for d in 0..6 {
            let nb = b.map.neighbors[au][d];
            if nb < 0 || b.occ_actor[nb as usize] < 0 || (b.map.levels[nb as usize] - a_lvl).abs() > 1 {
                continue;
            }
            let eu = b.occ_actor[nb as usize] as usize;
            let fe = &b.actors[eu];
            if !fe.alive() || fe.side == a.side || fe.morale == MORALE_FLEEING || fe.is_stunned() {
                continue;
            }
            checked_foes += 1;
            let fe_pri = AttackProfile::primary_of(fe);
            let hc = calc_hitchance(b, eu, uid, &fe_pri);
            if hc > max_adj_hc {
                max_adj_hc = hc;
            }
        }
        let low_hc_thr = if a.hp_pct() >= 0.70 { 15 } else { 12 };
        if checked_foes >= 1 && max_adj_hc <= low_hc_thr {
            let (_, in_rng_s) = shieldwall_precontact_threat(b, uid, foes);
            if in_rng_s < 2 {
                return true;
            }
        }
    } else {
        let (imm_m, in_rng_s) = shieldwall_precontact_threat(b, uid, foes);
        if imm_m && in_rng_s < 2 {
            let mut checked_app = 0usize;
            let mut max_app_hc = 0i32;
            for &fi in foes {
                let fe = &b.actors[fi];
                if !fe.alive() || fe.tile < 0 || fe.morale == MORALE_FLEEING || fe.is_stunned() || fe.is_ranged() {
                    continue;
                }
                let df = b.map.tile_dist(a.tile, fe.tile);
                if df <= 4 && zoc_count_at(b, fe.tile, fe.side) == 0 {
                    checked_app += 1;
                    let fe_pri = AttackProfile::primary_of(fe);
                    let hc = calc_hitchance(b, fi, uid, &fe_pri);
                    if hc > max_app_hc {
                        max_app_hc = hc;
                    }
                }
            }
            let low_hc_thr = if a.hp_pct() >= 0.70 { 15 } else { 12 };
            if checked_app >= 1 && max_app_hc <= low_hc_thr {
                return true;
            }
        }
    }
    let max_zoc_share = if n_active_foes <= 3 { 2 } else { 1 };
    if my_zoc >= 1 && my_zoc <= max_zoc_share {
        let au = a.tile as usize;
        let a_lvl = b.map.levels[au];
        let mut checked_foes = 0usize;
        let mut all_shared_with_softer = true;
        for d in 0..6 {
            let nb = b.map.neighbors[au][d];
            if nb < 0 || b.occ_actor[nb as usize] < 0 || (b.map.levels[nb as usize] - a_lvl).abs() > 1 {
                continue;
            }
            let eu = b.occ_actor[nb as usize] as usize;
            let fe = &b.actors[eu];
            if !fe.alive() || fe.side == a.side || fe.morale == MORALE_FLEEING || fe.is_stunned() {
                continue;
            }
            checked_foes += 1;
            let feu = fe.tile as usize;
            let fe_lvl = b.map.levels[feu];
            let mut has_softer_ally = false;
            for d2 in 0..6 {
                let nb2 = b.map.neighbors[feu][d2];
                if nb2 < 0 || b.occ_actor[nb2 as usize] < 0 || (b.map.levels[nb2 as usize] - fe_lvl).abs() > 1 {
                    continue;
                }
                let alu = b.occ_actor[nb2 as usize] as usize;
                if alu == uid {
                    continue;
                }
                let al = &b.actors[alu];
                if al.alive()
                    && !al.non_combatant()
                    && al.side == a.side
                    && (al.effects & (EFF_SHIELDWALL | EFF_INDOMITABLE)) == 0
                    && al.effective_mdef(0) + 15 <= my_mdef
                {
                    has_softer_ally = true;
                    break;
                }
            }
            if !has_softer_ally {
                all_shared_with_softer = false;
                break;
            }
        }
        if checked_foes >= 1 && all_shared_with_softer {
            return true;
        }
    }
    false
}

/// Predict whether enemies will actually make 1-tile melee swings against `uid` before `uid`'s next turn,
/// preventing Sword-and-Shield tanks from wasting 4 AP + 25 Fatigue on Riposte when:
/// - `perk.rf_en_garde` already grants free Riposte on turn end (>= 15 Fatigue remaining or Meisterhau),
/// - nearby enemies already acted this round and act AFTER `uid` next round,
/// - enemies at dist 2 are 2-tile polearms that strike from dist 2 without triggering Riposte, or
/// - adjacent enemies also border a softer unshielded/low-MDef ally decoy they will focus instead.
/// Returns `(allow_riposte, expected_swings, expected_misses)`.
pub fn evaluate_riposte_window_rs(b: &FlatBattleState, uid: usize, foes: &[usize]) -> (bool, f32, f32) {
    let a = &b.actors[uid];
    if !a.alive() || a.tile < 0 || a.disarm_turns > 0 {
        return (false, 0.0, 0.0);
    }
    let (rip_ap_c, rip_fat_c) = a.slot_ap_fat(SSID_RIPOSTE, 4, 25);
    // Reforged `perk.rf_en_garde`: auto-triggers free Riposte at turn end when >= 15 Fatigue remains (or Meisterhau).
    if (a.perks2 & PERK2_EN_GARDE) != 0
        && ((a.flags2 & FL2_HAS_SWORD_WEP) != 0 || (a.flags2 & FL2_HAS_SPEAR_WEP) == 0)
        && (!a.uses_fatigue() || (a.fat_max - a.fat) >= 15 || a.sm_stance == 3)
    {
        return (false, 0.0, 0.0);
    }
    let side = a.side;
    let my_zoc = zoc_count_at(b, a.tile, side);
    let my_lvl = b.map.levels[a.tile as usize];
    let my_mdef = a.effective_mdef(0);
    let my_hp_pct = a.hp_pct();
    let my_fat_m = if (a.perks & PERK_RELENTLESS) != 0 { 0.5 } else { 1.0 };
    let fat_after_rip = if a.uses_fatigue() { (a.fat + rip_fat_c).min(a.fat_max) } else { a.fat };
    let my_next_init = a.effective_initiative()
        - ((fat_after_rip - a.fat) as f32) * my_fat_m
        + (fat_after_rip.min(15) as f32) * my_fat_m;

    let mut expected_swings = 0.0f32;
    let mut expected_misses = 0.0f32;
    let mut max_ded_e_hc = 0.0f32;

    for &fi in foes {
        let e = &b.actors[fi];
        if !e.alive() || e.tile < 0 || e.morale == MORALE_FLEEING || e.is_stunned()
            || e.disarm_turns > 0 || e.is_ranged() || !e.has_zoc()
        {
            continue;
        }
        let e_fat_m = if (e.perks & PERK_RELENTLESS) != 0 { 0.5 } else { 1.0 };
        let e_next_init = e.effective_initiative()
            + (e.fat.min(15) as f32) * e_fat_m
            + if (e.effects & EFF_ADRENALINE) != 0 { 200.0 } else { 0.0 };
        let acts_before_next = e.is_turn_done == 0 || e_next_init > my_next_init + 2.0;
        if !acts_before_next {
            continue;
        }
        let e_pri = AttackProfile::primary_of(e);
        let df = b.map.tile_dist(a.tile, e.tile);
        let dl = (my_lvl - b.map.levels[e.tile as usize]).abs();
        if df == 1 && dl <= 1 {
            if e_pri.min_r > 1 {
                continue;
            }
            let e_lvl = b.map.levels[e.tile as usize];
            let mut has_softer_decoy = false;
            for d in 0..6 {
                let nb = b.map.neighbors[e.tile as usize][d];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - e_lvl).abs() <= 1 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if ou != uid && b.actors[ou].alive() && !b.actors[ou].non_combatant() && b.actors[ou].side == side {
                        let al = &b.actors[ou];
                        if (a.has_shield() && !al.has_shield())
                            || al.effective_mdef(0) <= my_mdef - 12
                            || al.hp_pct() + 0.25 < my_hp_pct
                        {
                            has_softer_decoy = true;
                            break;
                        }
                    }
                }
            }
            let swings = if a.has_shield() && has_softer_decoy {
                0.20
            } else if e_pri.ap_cost <= 4 && (e.is_turn_done != 0 || e.ap >= 8) {
                1.35
            } else {
                1.0
            };
            let e_hc = (calc_hitchance(b, fi, uid, &e_pri) as f32 * 0.01).clamp(0.05, 0.95);
            expected_swings += swings;
            expected_misses += swings * (1.0 - e_hc);
            if !has_softer_decoy && e_hc > max_ded_e_hc {
                max_ded_e_hc = e_hc;
            }
        } else if my_zoc == 0
            && df == 2
            && e.is_turn_done == 0
            && zoc_count_at(b, e.tile, e.side) == 0
            && e_pri.max_r == 1
        {
            // Only count unengaged 1-tile melee foes at dist 2 when `uid` is their closest target
            // and no softer ally is also within dist 2 to divert them.
            let mut closer_or_softer_ally = false;
            for j in 0..b.n_actors {
                if j == uid { continue; }
                let al = &b.actors[j];
                if !al.alive() || al.non_combatant() || al.side != side || al.tile < 0 { continue; }
                let da = b.map.tile_dist(al.tile, e.tile);
                if da <= 1 {
                    closer_or_softer_ally = true;
                    break;
                }
                if da == 2 && a.has_shield() && (!al.has_shield() || al.effective_mdef(0) <= my_mdef - 12) {
                    closer_or_softer_ally = true;
                    break;
                }
            }
            if !closer_or_softer_ally {
                let e_hc = (calc_hitchance(b, fi, uid, &e_pri) as f32 * 0.01).clamp(0.05, 0.95);
                expected_swings += 0.75;
                expected_misses += 0.75 * (1.0 - e_hc);
                if e_hc > max_ded_e_hc {
                    max_ded_e_hc = e_hc;
                }
            }
        }
    }

    let min_swings = if a.has_shield() { 0.95 } else { 0.70 };
    let min_misses = if a.has_shield() { 0.35 } else { 0.30 };
    if expected_swings < min_swings || expected_misses < min_misses {
        return (false, expected_swings, expected_misses);
    }

    // Shielded 1v1 stamina & attack-first discipline: avoid gassing out or skipping a solid sword swing
    // when facing only 1 attacker who still has > 38% hit chance on us.
    if a.has_shield() && my_zoc == 1 && expected_swings < 1.5 {
        if a.uses_fatigue() && (a.fat_max - a.fat) < rip_fat_c + 12 {
            return (false, expected_swings, expected_misses);
        }
        let pri = AttackProfile::primary_of(a);
        if a.ap < rip_ap_c + pri.ap_cost && my_hp_pct >= 0.60 && max_ded_e_hc > 0.38 {
            let mut has_good_swing = false;
            for &fi in foes {
                let e = &b.actors[fi];
                if !e.alive() || e.tile < 0 { continue; }
                if b.map.tile_dist(a.tile, e.tile) == 1 && (my_lvl - b.map.levels[e.tile as usize]).abs() <= 1 {
                    let (rv, _) = riposte_counter_risk_rs(b, uid, fi, a.tile, &pri);
                    if rv { continue; }
                    let hc = calc_hitchance(b, uid, fi, &pri);
                    let (ehp, _) = expected_damage_against(b, uid, fi, &pri);
                    if hc >= 52 || (ehp >= (e.hp as f32) * 0.90 && hc >= 40) {
                        has_good_swing = true;
                        break;
                    }
                }
            }
            if has_good_swing {
                return (false, expected_swings, expected_misses);
            }
        }
    }
    (true, expected_swings, expected_misses)
}

/// Evaluate enemy Riposte counterattack risk for a melee attack from `atk_tile` against `fi`.
/// Returns `(veto_low_hit, expected_counter_loss_penalty)`.
pub fn riposte_counter_risk_rs(
    b: &FlatBattleState,
    uid: usize,
    fi: usize,
    atk_tile: i16,
    prof: &AttackProfile,
) -> (bool, f32) {
    if !super::soft_guardrails_enabled() {
        return (false, 0.0);
    }
    if prof.is_ranged || (prof.sec_flags & SEC_FL_SHIELD_BREAK) != 0 {
        return (false, 0.0);
    }
    let a = &b.actors[uid];
    let e = &b.actors[fi];
    if !a.alive() || !e.alive() || atk_tile < 0 || e.tile < 0 {
        return (false, 0.0);
    }
    if (e.effects & EFF_RIPOSTE) == 0 || !e.has_zoc() || b.map.tile_dist(atk_tile, e.tile) != 1 {
        return (false, 0.0);
    }
    let lvl_adj = if a.tile >= 0 && atk_tile != a.tile {
        ((b.map.levels[atk_tile as usize] - b.map.levels[a.tile as usize]) as i32) * 10
    } else {
        0
    };
    let hc = (calc_hitchance(b, uid, fi, prof) + lvl_adj).clamp(5, 95);
    let (ehp, _) = expected_damage_against(b, uid, fi, prof);
    let is_safe_kill = (ehp >= (e.hp as f32) * 0.95 && hc >= 52) || (e.hp <= 12 && hc >= 42);

    let mut p_rip = AttackProfile::primary_of(e);
    p_rip.ap_cost = 0;
    p_rip.fat_cost = 0;
    p_rip.is_free_counter = true;
    if (e.perks & PERK_MAST_SWORD) == 0 {
        p_rip.hit_bonus -= 10;
    }
    let rip_hc = ((calc_hitchance(b, fi, uid, &p_rip) - lvl_adj).clamp(5, 95) as f32) * 0.01;
    let (rip_ehp, rip_earm) = expected_damage_against(b, fi, uid, &p_rip);

    let counter_lethal = rip_ehp >= (a.hp as f32) * 0.65 || a.hp <= 28;
    let counter_dangerous = counter_lethal
        || rip_ehp >= (a.hp as f32) * 0.35
        || a.hp_pct() <= 0.58
        || (!a.has_shield() && rip_hc >= 0.50);
    let min_hc = if counter_lethal {
        68
    } else if counter_dangerous {
        58
    } else {
        48
    };
    let veto = !is_safe_kill && hc < min_hc;
    let danger_mult = if counter_lethal { 1.85 } else if counter_dangerous { 1.45 } else { 1.0 };
    let ev_pen = (1.0 - (hc as f32) * 0.01) * rip_hc * (rip_ehp * 1.55 + rip_earm * 0.45) * danger_mult;
    (veto, ev_pen)
}

pub(super) fn aoe_has_unsafe_riposte_rs(b: &FlatBattleState, uid: usize, tiles: &[i16], ap_cost: i16, fat_cost: i16) -> bool {
    let a = &b.actors[uid];
    if a.tile < 0 {
        return false;
    }
    let mut aoe_p = AttackProfile::primary_of(a);
    aoe_p.is_aoe = true;
    aoe_p.ap_cost = ap_cost;
    aoe_p.fat_cost = fat_cost;
    for &t in tiles {
        if t < 0 || b.map.tile_dist(a.tile, t) != 1 {
            continue;
        }
        let oid = b.occ_actor[t as usize];
        if oid >= 0 {
            let fi = oid as usize;
            if b.actors[fi].alive() && b.actors[fi].side != a.side {
                if riposte_counter_risk_rs(b, uid, fi, a.tile, &aoe_p).0 {
                    return true;
                }
            }
        }
    }
    false
}

/// Count unengaged dangerous enemy melee units at `dist == 2` from `dest` that are NOT screened
/// by an allied non-ranged/non-chief unit on any shared adjacent hex between `dest` and `e.tile`.
/// Returns `(unscreened_unacted_now, unscreened_acts_before_next)`.
pub fn reach2_tile_turn_exposure(b: &FlatBattleState, uid: usize, dest: i16, foes: &[usize]) -> (usize, usize) {
    let a = &b.actors[uid];
    if dest < 0 {
        return (0, 0);
    }
    let side = a.side;
    let d_lvl = b.map.levels[dest as usize];
    let my_init = a.effective_initiative();
    let mut unacted_now = 0usize;
    let mut acts_before_next = 0usize;
    for &fi in foes {
        let e = &b.actors[fi];
        if !e.alive() || e.tile < 0 || e.morale == MORALE_FLEEING || e.is_stunned()
            || e.is_ranged() || !e.has_zoc()
        {
            continue;
        }
        if b.map.tile_dist(dest, e.tile) != 2 || (d_lvl - b.map.levels[e.tile as usize]).abs() > 1 {
            continue;
        }
        if zoc_count_at(b, e.tile, e.side) > 0 {
            continue;
        }
        let mut screened = false;
        for dir in 0..6 {
            let nb = b.map.neighbors[dest as usize][dir];
            if nb >= 0 && b.map.tile_dist(nb, e.tile) == 1 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                if au != uid {
                    let al = &b.actors[au];
                    if al.alive() && al.side == side && !al.is_ranged() && !al.is_chief() {
                        screened = true;
                        break;
                    }
                }
            }
        }
        if screened {
            continue;
        }
        if e.is_turn_done == 0 {
            unacted_now += 1;
            acts_before_next += 1;
        } else if e.effective_initiative() > my_init {
            acts_before_next += 1;
        }
    }
    (unacted_now, acts_before_next)
}

/// Returns true when `uid` (at `my_zoc == 0`) can directly walk <= 4 AP (e.g. 2 flat hexes)
/// into attack range of an enemy adjacent to `ally_uid` and deliver at least as many swings
/// as rotating (`rot_ap`) onto `ally_uid`'s tile — saving ~17 Fatigue without displacing `ally_uid`.
pub fn can_walk_and_match_rotation_swings(
    b: &FlatBattleState,
    uid: usize,
    ally_uid: usize,
    pri: &AttackProfile,
    rot_ap: i16,
) -> bool {
    let a = &b.actors[uid];
    let al = &b.actors[ally_uid];
    if a.tile < 0 || al.tile < 0 || a.is_ranged() || a.is_rooted() || a.disarm_turns > 0
        || (a.skills & SK_PRIMARY_MELEE) == 0
    {
        return false;
    }
    let side = a.side;
    if zoc_count_at(b, a.tile, side) > 0 {
        return false;
    }
    let mut adj_foes = [0usize; 6];
    let mut n_af = 0usize;
    for d in 0..6 {
        let nb = b.map.neighbors[al.tile as usize][d];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
            let eu = b.occ_actor[nb as usize] as usize;
            let fe = &b.actors[eu];
            if fe.alive() && fe.side != side && fe.morale != MORALE_FLEEING
                && (b.map.levels[al.tile as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
            {
                adj_foes[n_af] = eu;
                n_af += 1;
            }
        }
    }
    if n_af == 0 {
        return false;
    }
    let atk_ap = pri.ap_cost.max(1);
    let rot_swings = if a.ap >= rot_ap + atk_ap {
        ((a.ap - rot_ap) / atk_ap).min(2)
    } else {
        0
    };
    let need_swings = rot_swings.max(1);
    let max_walk_ap = (a.ap - atk_ap).min(4);
    if max_walk_ap < 2 {
        return false;
    }
    let rg = compute_reachable(b, uid, max_walk_ap);
    for ri in 0..rg.n_reach {
        let t = rg.reachable[ri];
        if t == a.tile {
            continue;
        }
        let tu = t as usize;
        let mv_ap = rg.best_ap[tu];
        let mv_fat = rg.best_fat[tu];
        if mv_ap > max_walk_ap {
            continue;
        }
        if a.uses_fatigue() && a.fat + mv_fat + pri.fat_cost > a.fat_max {
            continue;
        }
        let walk_swings = ((a.ap - mv_ap) / atk_ap).min(2);
        if walk_swings < need_swings {
            continue;
        }
        if !a.has_shield() && zoc_count_at(b, t, side) > 2 {
            continue;
        }
        let t_lvl = b.map.levels[tu];
        for &eu in &adj_foes[..n_af] {
            let fe = &b.actors[eu];
            let df = b.map.tile_dist(t, fe.tile);
            if df >= pri.min_r && df <= pri.max_r && (t_lvl - b.map.levels[fe.tile as usize]).abs() <= 1 {
                return true;
            }
        }
    }
    false
}
