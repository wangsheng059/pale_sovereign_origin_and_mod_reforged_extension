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
    if !a.alive() || a.tile < 0 || (a.tile as usize) >= b.map.n_tiles || a.is_airborne() {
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
            if j != uid
                && b.map.tile_dist(a.tile, al.tile) <= 3
                && zoc_count_at(b, al.tile, side) >= 1
            {
                let same_sector = (0..b.n_actors).any(|ei| {
                    let e = &b.actors[ei];
                    if !e.alive()
                        || e.non_combatant()
                        || e.is_immobile_mortar()
                        || e.side == side
                        || e.tile < 0
                        || e.morale == MORALE_FLEEING
                    {
                        return false;
                    }
                    let da = b.map.tile_dist(a.tile, e.tile);
                    let dal = b.map.tile_dist(al.tile, e.tile);
                    (dal == 1 && da <= 4) || (!e.is_ranged() && da <= 5 && dal <= da)
                });
                if same_sector {
                    res.engaged_allies_pre += 1;
                }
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
        let is_air_diver = e.is_airborne() && !e.is_ranged() && e.flight.can_dive_on_round(b.round);
        let is_rusher = is_air_diver || is_spearwall_rusher_rs(e);
        let is_charger = is_air_diver || (e.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER)) != 0 || (e.flags & FL_BEAST) != 0;
        let max_df = if is_air_diver { 6 } else if is_charger { 5 } else { 4 };
        if df < 2 || df > max_df {
            continue;
        }
        let e_zoc = crate::hex::actor_zoc_count_at(b, i, e.tile);
        let e_pending = e.is_turn_done == 0 || b.round <= 2;
        if e_zoc > 0 || !e_pending {
            continue;
        }
        // Rule 1: Ally screening exclusion (any living melee ally within <= 4 hexes strictly closer to `e`;
        // airborne divers bypass ground frontline screens!).
        let mut screened = false;
        if !is_air_diver {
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
        }
        if screened {
            continue;
        }
        // Rule 2: Must have at least 1 open passable adjacent facing hex strictly closer to `e`
        // (or a valid hover/dive-landing hex adjacent to `a` for an airborne diver).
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
            if !is_air_diver && (b.map.levels[nbu] - a_lvl).abs() > 1 {
                continue;
            }
            if is_air_diver && !crate::combat::can_hover_at(b, nb) {
                continue;
            }
            let dn = b.map.tile_dist(nb, e.tile);
            if dn < df && (is_air_diver || dn > 1 || (b.map.levels[nbu] - b.map.levels[e.tile as usize]).abs() <= 1) {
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

#[inline]
fn enemy_melee_reach_bounds(fe: &FlatActor, fe_pri: &AttackProfile) -> (i32, i32) {
    let min_r = (fe_pri.min_r as i32).max(1);
    let mut max_r = (fe_pri.max_r as i32).max(fe.pri_max_r as i32).max(1);
    if !fe_pri.is_ranged && (fe.skills & (SK_HOOK | SK_REPEL)) != 0 && max_r < 2 {
        max_r = 2;
    }
    (min_r.min(max_r), max_r)
}

/// Check whether enemy `fe_idx` already has a substantially softer allied target inside its weapon reach
/// (`fe_min_r..=fe_max_r`, including 2-tile polearms!) or within `max_check_dist` when approaching pre-contact.
/// When true, Battle Brothers enemy AI strongly prefers striking the lower-MDef decoy rather than Shieldbearer `uid`.
fn enemy_has_softer_ally_decoy(
    b: &FlatBattleState,
    uid: usize,
    my_mdef: i32,
    fe_idx: usize,
    fe_pri: &AttackProfile,
    fe_min_r: i32,
    fe_max_r: i32,
    max_check_dist: i32,
) -> bool {
    let a = &b.actors[uid];
    let fe = &b.actors[fe_idx];
    if fe.tile < 0 {
        return false;
    }
    let fe_lvl = b.map.levels[fe.tile as usize];
    let immediate_only = max_check_dist <= fe_max_r;
    let hc_me = if immediate_only {
        calc_hitchance(b, fe_idx, uid, fe_pri)
    } else {
        99
    };
    let mut soft_1step_decoy = false;
    let check_1step = immediate_only && a.hp_pct() >= 0.80 && zoc_count_at(b, fe.tile, fe.side) <= 1;
    let my_ehp_tot = a.hp as i32 + a.body_arm as i32 + a.head_arm as i32;
    for alu in 0..b.n_actors {
        if alu == uid {
            continue;
        }
        let al = &b.actors[alu];
        if !al.alive()
            || al.non_combatant()
            || al.side != a.side
            || al.tile < 0
            || (al.effects & (EFF_SHIELDWALL | EFF_INDOMITABLE)) != 0
        {
            continue;
        }
        let ad = b.map.tile_dist(fe.tile, al.tile);
        let dl_al = (b.map.levels[al.tile as usize] - fe_lvl).abs();
        let in_env = if immediate_only {
            ad >= fe_min_r && ad <= fe_max_r && dl_al <= 1
        } else {
            ad <= max_check_dist
        };
        if !in_env {
            if check_1step
                && !al.has_shield()
                && ad == fe_max_r + 1
                && dl_al <= 1
                && al.effective_mdef(0) + 12 <= my_mdef
            {
                soft_1step_decoy = true;
            }
            continue;
        }
        let al_mdef = al.effective_mdef(0);
        if !al.has_shield() && al_mdef + 8 <= my_mdef {
            return true;
        }
        if al_mdef + 11 <= my_mdef {
            return true;
        }
        if immediate_only {
            let hc_al = calc_hitchance(b, fe_idx, alu, fe_pri);
            if hc_al >= hc_me + 10 {
                return true;
            }
            let al_ehp_tot = al.hp as i32 + al.body_arm as i32 + al.head_arm as i32;
            if !al.has_shield() && al_ehp_tot + 90 <= my_ehp_tot && hc_al >= hc_me + 6 {
                return true;
            }
        }
    }
    soft_1step_decoy
}

/// True when `fe` is a high-burst melee threat (Champion, Orc Berserker, Unhold/HVT elite, or heavy unshielded 1-tile 2H).
#[inline]
pub fn is_heavy_2h_or_burst_threat_foe(fe: &FlatActor, fe_pri: &AttackProfile) -> bool {
    (fe.effects & EFF_CHAMPION) != 0
        || (fe.flags2 & FL2_IS_ORC_BERSERKER) != 0
        || (fe.effects & EFF_BERSERKER_RAGE) != 0
        || fe.berserk_rage_stacks > 0
        || (fe.flags & (FL_HVT_ELITE | FL_IS_ARMORED_UNHOLD)) != 0
        || (fe.effects & EFF_UNHOLD_RACIAL) != 0
        || (!fe.has_shield() && fe.is_2h() && fe_pri.max_r == 1 && (fe.dmg_min + fe.dmg_max) >= 115)
}

/// Gen 90 Step 0.1(B): Suppresses anti-productive Shieldwall spam for a full-HP, well-armored shieldbearer
/// locked in a 1v1 against a single non-burst enemy with <=45% hit chance (or a softer decoy in reach).
pub fn is_healthy_1v1_nonburst_shieldwall_spam(
    b: &FlatBattleState,
    uid: usize,
    foes: &[usize],
    my_zoc: i32,
) -> bool {
    if my_zoc != 1 {
        return false;
    }
    let a = &b.actors[uid];
    if a.side != 0 || !a.has_shield() || a.tile < 0 || a.hp_pct() < 0.78 {
        return false;
    }
    let arm_ok = (a.body_arm as i32 + a.head_arm as i32) >= 180
        || (a.body_arm_max > 0 && (a.body_arm as f32) >= 0.70 * (a.body_arm_max as f32));
    if !arm_ok {
        return false;
    }
    let au = a.tile as usize;
    let a_lvl = b.map.levels[au];
    let my_mdef = a.effective_mdef(0);
    let my_init = a.effective_initiative();
    let mut imm_cnt = 0usize;
    let mut only_eu = 0usize;
    let mut seen = [false; MAX_ACTORS];
    let mut scan_foe = |eu: usize| {
        if eu >= b.n_actors || seen[eu] {
            return;
        }
        let fe = &b.actors[eu];
        if !fe.alive()
            || fe.non_combatant()
            || fe.side == a.side
            || fe.tile < 0
            || fe.morale == MORALE_FLEEING
            || fe.is_stunned()
            || fe.disarm_turns > 0
        {
            return;
        }
        if fe.is_turn_done != 0 && fe.effective_initiative() <= my_init {
            return;
        }
        let df = b.map.tile_dist(a.tile, fe.tile);
        let dl = (b.map.levels[fe.tile as usize] - a_lvl).abs();
        if dl > 1 {
            return;
        }
        let fe_pri = AttackProfile::primary_of(fe);
        let (fe_min_r, fe_max_r) = enemy_melee_reach_bounds(fe, &fe_pri);
        let can_hit_me_now = (df == 1 && (!fe.is_ranged() || fe_min_r <= 1))
            || (!fe.is_ranged() && df >= fe_min_r && df <= fe_max_r);
        if can_hit_me_now {
            seen[eu] = true;
            only_eu = eu;
            imm_cnt += 1;
        }
    };
    for d in 0..6 {
        let nb = b.map.neighbors[au][d];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
            scan_foe(b.occ_actor[nb as usize] as usize);
        }
    }
    for &fi in foes {
        scan_foe(fi);
    }
    if imm_cnt == 0 {
        return true;
    }
    if imm_cnt != 1 {
        return false;
    }
    let fe = &b.actors[only_eu];
    let fe_pri = AttackProfile::primary_of(fe);
    if is_heavy_2h_or_burst_threat_foe(fe, &fe_pri) {
        return false;
    }
    let (fe_min_r, fe_max_r) = enemy_melee_reach_bounds(fe, &fe_pri);
    let (_, in_rng_s) = shieldwall_precontact_threat(b, uid, foes);
    if in_rng_s >= 2 {
        let unsh_low_rdef_allies = (0..b.n_actors)
            .filter(|&j| {
                j != uid && {
                    let al = &b.actors[j];
                    al.alive() && !al.non_combatant() && al.side == a.side && !al.has_shield() && al.rdef < 20
                }
            })
            .count();
        if !(a.sh_rdef >= 15 && unsh_low_rdef_allies >= 2) {
            return false;
        }
    }
    let hc = calc_hitchance(b, only_eu, uid, &fe_pri);
    hc <= 45 || enemy_has_softer_ally_decoy(b, uid, my_mdef, only_eu, &fe_pri, fe_min_r, fe_max_r, fe_max_r)
}

/// Evaluate real pre-contact threats for a 0-ZoC Shieldbearer:
/// returns `(imminent_melee, in_range_shooters)` using actual enemy weapon ranges (including 2-tile polearms
/// already in ZoC at dist 2!), softer-ally decoy deflection, LoS, and turn order.
pub fn shieldwall_precontact_threat(b: &FlatBattleState, uid: usize, foes: &[usize]) -> (bool, usize) {
    let a = &b.actors[uid];
    if a.tile < 0 {
        return (false, 0);
    }
    let my_lvl = b.map.levels[a.tile as usize] as i32;
    let my_init = a.effective_initiative();
    let my_mdef = a.effective_mdef(0);
    let mut imminent_melee = false;
    let mut in_range_shooters = 0usize;
    for &fi in foes {
        let e = &b.actors[fi];
        if !e.alive() || e.tile < 0 || e.morale == MORALE_FLEEING || e.is_stunned() {
            continue;
        }
        let acts_before_next = e.is_turn_done == 0 || e.effective_initiative() > my_init;
        if !acts_before_next {
            continue;
        }
        let e_zoc = zoc_count_at(b, e.tile, e.side);
        let df = b.map.tile_dist(a.tile, e.tile);
        if e.is_ranged() {
            if e_zoc == 0 && !is_ranged_ammo_depleted(e) {
                let e_pri = AttackProfile::primary_of(e);
                let elev_b = ((b.map.levels[e.tile as usize] as i32) - my_lvl).max(0);
                let eff_rmax = (e_pri.max_r as i32) + elev_b;
                if df >= (e_pri.min_r as i32) && df <= eff_rmax && has_los(&b.map, e.tile, a.tile) {
                    in_range_shooters += 1;
                }
            }
        } else if e.disarm_turns == 0 {
            let e_pri = AttackProfile::primary_of(e);
            let (e_min_r, e_max_r) = enemy_melee_reach_bounds(e, &e_pri);
            let dl_me = ((b.map.levels[e.tile as usize] as i32) - my_lvl).abs();
            // 2-tile polearms at dist 2 can strike `uid` immediately even when engaged (`e_zoc > 0`),
            // unless a much softer allied decoy already stands inside their 2-tile reach!
            if df >= e_min_r && df <= e_max_r && dl_me <= 1 {
                if !enemy_has_softer_ally_decoy(b, uid, my_mdef, fi, &e_pri, e_min_r, e_max_r, e_max_r) {
                    imminent_melee = true;
                }
            } else if e_zoc == 0 {
                let is_fast_rusher = (e.flags2 & FL2_HAS_CHARGE) != 0 || (e.flags & FL_BEAST) != 0 || e.ap_max > 9;
                let extra_r = (e_max_r - 1).max(0);
                let max_app_d = (if b.round == 1 {
                    if is_fast_rusher { 4 } else { 2 }
                } else if is_fast_rusher {
                    4
                } else {
                    3
                }) + extra_r;
                if df <= max_app_d
                    && !enemy_has_softer_ally_decoy(b, uid, my_mdef, fi, &e_pri, e_min_r, e_max_r, df)
                {
                    imminent_melee = true;
                }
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
            // Each foe contributes at most once to any destination, even
            // when several steps or charge lanes reach the same hex.
            let mut seen = [0u64; MAX_TILES.div_ceil(64)];
            let mark_adj = |src: i16, seen_arr: &mut [u64; MAX_TILES.div_ceil(64)]| {
                if src < 0 || (src as usize) >= b.map.n_tiles {
                    return;
                }
                let su = src as usize;
                let s_lvl = b.map.levels[su];
                for d in 0..6 {
                    let nb = b.map.neighbors[su][d];
                    if nb >= 0 && (nb as usize) < b.map.n_tiles && (b.map.levels[nb as usize] - s_lvl).abs() <= 1 {
                        let i = nb as usize;
                        seen_arr[i >> 6] |= 1u64 << (i & 63);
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
            let counts = if e.is_turn_done == 0 { &mut out.unacted_pin } else { &mut out.acted_pin };
            for (word, mut bits) in seen.into_iter().enumerate() {
                while bits != 0 {
                    let tile = (word << 6) + bits.trailing_zeros() as usize;
                    counts[tile] = counts[tile].saturating_add(1);
                    bits &= bits - 1;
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
/// (2) All immediate melee/polearm threats (both adjacent 1-tile foes AND 2-tile reach weapons at dist 2!) either hit at near-floor
///     (`<= 12%..15%`) OR already have a noticeably softer ally (`ally_mdef + 15 <= my_mdef`, not in Shieldwall/Indomitable)
///     within their weapon reach (1..=2 hexes for polearms!) — enemies will strike the softer brother instead of the shieldbearer.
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
        || (b.round >= 4
            && ((n_active_foes <= 3 && n_living_allies >= (n_active_foes * 2).max(4))
                || (n_active_foes <= 4 && n_living_allies >= n_active_foes * 3)));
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
    let au = a.tile as usize;
    let a_lvl = b.map.levels[au];
    let my_init = a.effective_initiative();
    let low_hc_thr = if a.hp_pct() >= 0.70 { 15 } else { 12 };

    // Collect all distinct immediate attackers able to strike `uid` without moving (1-tile adjacent + 2-tile polearms at dist 2)
    // before `uid`'s next turn when Shieldwall expires.
    let mut imm_foes = [0usize; MAX_ACTORS];
    let mut seen_foe = [false; MAX_ACTORS];
    let mut n_imm = 0usize;
    let mut push_imm_if_threat = |eu: usize| {
        if eu >= b.n_actors || seen_foe[eu] {
            return;
        }
        let fe = &b.actors[eu];
        if !fe.alive()
            || fe.non_combatant()
            || fe.side == a.side
            || fe.tile < 0
            || fe.morale == MORALE_FLEEING
            || fe.is_stunned()
            || fe.disarm_turns > 0
            || (fe.is_turn_done != 0 && fe.effective_initiative() <= my_init)
        {
            return;
        }
        let df = b.map.tile_dist(a.tile, fe.tile);
        let dl = (b.map.levels[fe.tile as usize] - a_lvl).abs();
        if dl > 1 {
            return;
        }
        let fe_pri = AttackProfile::primary_of(fe);
        let (fe_min_r, fe_max_r) = enemy_melee_reach_bounds(fe, &fe_pri);
        let can_hit_me_now = (df == 1 && (!fe.is_ranged() || fe_min_r <= 1))
            || (!fe.is_ranged() && df >= fe_min_r && df <= fe_max_r);
        if can_hit_me_now {
            seen_foe[eu] = true;
            imm_foes[n_imm] = eu;
            n_imm += 1;
        }
    };
    for d in 0..6 {
        let nb = b.map.neighbors[au][d];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
            push_imm_if_threat(b.occ_actor[nb as usize] as usize);
        }
    }
    for &fi in foes {
        push_imm_if_threat(fi);
    }

    if n_imm >= 1 {
        let mut all_low_hc = true;
        let mut all_deflected_or_low = true;
        for &eu in &imm_foes[..n_imm] {
            let fe = &b.actors[eu];
            let fe_pri = AttackProfile::primary_of(fe);
            let (fe_min_r, fe_max_r) = enemy_melee_reach_bounds(fe, &fe_pri);
            let hc = calc_hitchance(b, eu, uid, &fe_pri);
            let is_low = hc <= low_hc_thr;
            if !is_low {
                all_low_hc = false;
            }
            let has_decoy = enemy_has_softer_ally_decoy(b, uid, my_mdef, eu, &fe_pri, fe_min_r, fe_max_r, fe_max_r);
            if !is_low && !has_decoy {
                all_deflected_or_low = false;
            }
        }
        let (_, in_rng_s) = shieldwall_precontact_threat(b, uid, foes);
        let unsh_low_rdef_allies = (0..b.n_actors)
            .filter(|&j| {
                j != uid && {
                    let al = &b.actors[j];
                    al.alive() && !al.non_combatant() && al.side == a.side && !al.has_shield() && al.rdef < 20
                }
            })
            .count();
        let ranged_focus_diverted = my_zoc >= 1 && a.hp_pct() >= 0.70 && a.sh_rdef >= 15 && unsh_low_rdef_allies >= 2;
        let rng_gate_ok = in_rng_s < 2 || ranged_focus_diverted;
        if all_low_hc && rng_gate_ok {
            return true;
        }
        let max_threat_share = if n_active_foes <= 3 || a.hp_pct() >= 0.45 { 2 } else { 1 };
        if n_imm <= max_threat_share && all_deflected_or_low && rng_gate_ok {
            return true;
        }
    } else {
        let (imm_m, in_rng_s) = shieldwall_precontact_threat(b, uid, foes);
        if !imm_m && in_rng_s < 2 {
            return true;
        }
        if imm_m && in_rng_s < 2 {
            let mut checked_app = 0usize;
            let mut max_app_hc = 0i32;
            for &fi in foes {
                let fe = &b.actors[fi];
                if !fe.alive() || fe.tile < 0 || fe.morale == MORALE_FLEEING || fe.is_stunned() || fe.is_ranged() {
                    continue;
                }
                let fe_pri = AttackProfile::primary_of(fe);
                let (fe_min_r, fe_max_r) = enemy_melee_reach_bounds(fe, &fe_pri);
                let df = b.map.tile_dist(a.tile, fe.tile);
                if df <= 4 + (fe_max_r - 1).max(0) && zoc_count_at(b, fe.tile, fe.side) == 0 {
                    if enemy_has_softer_ally_decoy(b, uid, my_mdef, fi, &fe_pri, fe_min_r, fe_max_r, df) {
                        continue;
                    }
                    checked_app += 1;
                    let hc = calc_hitchance(b, fi, uid, &fe_pri);
                    if hc > max_app_hc {
                        max_app_hc = hc;
                    }
                }
            }
            if checked_app == 0 || max_app_hc <= low_hc_thr {
                return true;
            }
        }
    }
    false
}

/// Check whether `uid` standing on `from_tile` can reliably one-shot kill `foe_uid` in a single primary melee swing,
/// using exact `expected_damage_against` (armor, Battle Forged, Nimble, Indomitable, Head crit, KF/CdG) and >=55% hit chance.
pub fn can_one_shot_kill_from_tile_rs(
    b: &FlatBattleState,
    uid: usize,
    from_tile: i16,
    foe_uid: usize,
    a_pri: &AttackProfile,
) -> bool {
    if uid >= b.n_actors || foe_uid >= b.n_actors || from_tile < 0 || (from_tile as usize) >= b.map.n_tiles {
        return false;
    }
    let a = &b.actors[uid];
    let e = &b.actors[foe_uid];
    if a.disarm_turns > 0
        || !e.alive()
        || e.tile < 0
        || ((e.perks & PERK_NINE_LIVES) != 0 && e.nine_lives_used == 0)
    {
        return false;
    }
    let d = b.map.tile_dist(from_tile, e.tile);
    let dl = (b.map.levels[from_tile as usize] - b.map.levels[e.tile as usize]).abs();
    if d < a_pri.min_r || d > a_pri.max_r || dl > 1 {
        return false;
    }
    let fe_lvl = b.map.levels[e.tile as usize];
    let mut adj_allies_on_e = 0i32;
    for d0 in 0..6 {
        let nb = b.map.neighbors[e.tile as usize][d0];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - fe_lvl).abs() <= 1 {
            let au = b.occ_actor[nb as usize] as usize;
            if au != uid && b.actors[au].alive() && !b.actors[au].non_combatant() && b.actors[au].side == a.side {
                adj_allies_on_e += 1;
            }
        }
    }
    let surr_cnt = adj_allies_on_e + if d == 1 { 1 } else { 0 };
    let surr_b = if (e.perks & PERK_UNDERDOG) != 0 { 0 } else { (surr_cnt - 1).max(0) * 5 };
    let elev_b = ((b.map.levels[from_tile as usize] - fe_lvl) as i32) * 10;
    let e_mdef = e.effective_mdef(0) - if !a_pri.use_shield { e.sh_mdef as i32 } else { 0 };
    let hc = (a.effective_msk() + a_pri.hit_bonus + surr_b + elev_b - e_mdef).clamp(5, 95);
    if hc < 55 {
        return false;
    }
    let (exp_hp_dmg, _) = expected_damage_against(b, uid, foe_uid, a_pri);
    (e.hp as f32) <= exp_hp_dmg * 0.88
}

/// Detect whether stepping onto `dest_tile` via `rf_passing_step` / `rf_gain_ground` puts an unshielded brother
/// into an enemy encirclement pocket (accounting for 2-tile polearms, non-ZoC enemy Crossbowmen/Archers,
/// unengaged 1-step flankers, remaining AP/Fatigue, adjacent allied support, and one-shot kill encirclement breakout).
pub fn is_unshielded_encirclement_pocket_rs(
    b: &FlatBattleState,
    uid: usize,
    dest_tile: i16,
    rem_ap: i16,
    rem_fat_avail: i16,
    pri_ap: i16,
    foes: &[usize],
    overwhelming_mopup: bool,
) -> bool {
    if uid >= b.n_actors || dest_tile < 0 || (dest_tile as usize) >= b.map.n_tiles || overwhelming_mopup {
        return false;
    }
    let a = &b.actors[uid];
    if a.has_shield() || a.tile < 0 {
        return false;
    }
    let a_pri = AttackProfile::primary_of(a);
    let req_ap = if a_pri.is_ranged { pri_ap } else { a_pri.ap_cost.max(1) };
    let can_swing_after = !a_pri.is_ranged
        && a.disarm_turns == 0
        && rem_ap >= req_ap
        && (!a.uses_fatigue() || rem_fat_avail >= a_pri.fat_cost);

    let eval_tile = |t: i16, check_kills: bool| -> (i32, i32, i32, bool, i32, i32, bool, bool) {
        let zoc = zoc_count_at(b, t, a.side);
        let t_lvl = b.map.levels[t as usize];
        let mut reach2_foes = 0i32;
        let mut adj_hostiles = 0i32;
        let mut adj_ranged = false;
        let mut free_step1_melee = 0i32;
        let mut killable_adj_melee = false;
        let mut killable_adj_ranged = false;
        for &fi in foes {
            let e = &b.actors[fi];
            if !e.alive() || e.tile < 0 || e.morale == MORALE_FLEEING || e.is_stunned() {
                continue;
            }
            let d = b.map.tile_dist(t, e.tile);
            let dl = (b.map.levels[e.tile as usize] - t_lvl).abs();
            let e_pri = AttackProfile::primary_of(e);
            let (_, e_max_r) = enemy_melee_reach_bounds(e, &e_pri);
            if d == 1 && dl <= 1 {
                adj_hostiles += 1;
                if e.is_ranged() {
                    adj_ranged = true;
                    if check_kills && can_one_shot_kill_from_tile_rs(b, uid, t, fi, &a_pri) {
                        killable_adj_ranged = true;
                    }
                } else if check_kills && can_one_shot_kill_from_tile_rs(b, uid, t, fi, &a_pri) {
                    killable_adj_melee = true;
                }
            } else if d == 2 && !e.is_ranged() && e.disarm_turns == 0 {
                if e_max_r >= 2 && dl <= 1 {
                    reach2_foes += 1;
                } else if zoc_count_at(b, e.tile, e.side) == 0 {
                    free_step1_melee += 1;
                }
            }
        }
        let mut adj_allies = 0i32;
        for d0 in 0..6 {
            let nb = b.map.neighbors[t as usize][d0];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - t_lvl).abs() <= 1 {
                let au = b.occ_actor[nb as usize] as usize;
                if au != uid {
                    let al = &b.actors[au];
                    if al.alive()
                        && !al.non_combatant()
                        && al.side == a.side
                        && al.morale != MORALE_FLEEING
                        && !al.is_stunned()
                    {
                        adj_allies += 1;
                    }
                }
            }
        }
        (
            zoc,
            reach2_foes,
            adj_hostiles,
            adj_ranged,
            free_step1_melee,
            adj_allies,
            killable_adj_melee,
            killable_adj_ranged,
        )
    };

    let (cur_zoc, cur_r2, _, _, _, _, _, _) = eval_tile(a.tile, false);
    let (dst_zoc, dst_r2, dst_hostiles, dst_adj_ranged, dst_step1, dst_allies, dst_kill_m, dst_kill_r) =
        eval_tile(dest_tile, can_swing_after);
    let cur_atk = cur_zoc + cur_r2;
    let dst_atk = dst_zoc + dst_r2;

    // Never block defensive escapes that strictly reduce immediate melee/polearm exposure.
    if (dst_zoc < cur_zoc && dst_atk <= cur_atk) || (dst_atk < cur_atk && dst_zoc <= cur_zoc) {
        return false;
    }

    // Lethal encirclement breakout: if we have AP+Fatigue to swing immediately after Passing Step and can
    // reliably one-shot kill an adjacent foe, check post-kill surround exposure (plus Berserk +4 AP / step refresh).
    let has_berserk_ready = (a.perks & PERK_BERSERK) != 0 && a.berserk_spent == 0;
    if can_swing_after && dst_kill_m {
        let post_zoc = (dst_zoc - 1).max(0);
        let post_atk = (dst_atk - 1).max(0);
        if post_zoc <= 1 && (post_atk <= 1 || post_atk <= cur_atk || (has_berserk_ready && post_atk <= 2)) {
            return false;
        }
    }
    if can_swing_after && dst_kill_r {
        if dst_atk <= 1 || (has_berserk_ready && dst_atk <= 2 && dst_zoc <= 2) {
            return false;
        }
    }

    if dst_zoc >= 3 {
        return true;
    }
    if dst_atk >= 3 && (dst_atk > cur_atk || !can_swing_after || dst_allies == 0) {
        return true;
    }
    if !can_swing_after {
        if dst_zoc > cur_zoc || dst_atk > cur_atk || dst_atk >= 2 {
            return true;
        }
        if dst_adj_ranged && (dst_atk >= 1 || dst_step1 >= 1) && dst_allies == 0 {
            return true;
        }
    }
    if dst_adj_ranged {
        if dst_atk >= 2 {
            return true;
        }
        if (dst_atk + dst_step1 >= 2 || (dst_atk >= 1 && dst_hostiles >= 2)) && dst_allies == 0 {
            return true;
        }
    }
    if dst_zoc >= 2
        && (dst_zoc > cur_zoc
            || dst_r2 >= 1
            || dst_allies == 0
            || ((a.perks & PERK_UNDERDOG) == 0 && a.hp_pct() < 0.80))
    {
        return true;
    }
    if dst_atk >= 2 && dst_atk > cur_atk && dst_allies == 0 && (dst_hostiles >= 2 || dst_step1 >= 1) {
        return true;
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
        && (a.can_afford_skill_fat(15) || a.sm_stance == 3)
    {
        return (false, 0.0, 0.0);
    }
    let side = a.side;
    let my_zoc = zoc_count_at(b, a.tile, side);
    let my_lvl = b.map.levels[a.tile as usize];
    let my_mdef = a.effective_mdef(0);
    let my_hp_pct = a.hp_pct();
    let my_fat_m = if (a.perks & PERK_RELENTLESS) != 0 { 0.5 } else { 1.0 };
    let my_fat_rec = (a.fat_rec as i32).max(1) as i16;
    let fat_after_rip = if a.uses_fatigue() { (a.fat + rip_fat_c).min(a.fat_max) } else { a.fat };
    let mut my_next_init = a.effective_initiative()
        - ((fat_after_rip - a.fat) as f32) * my_fat_m
        + (fat_after_rip.min(my_fat_rec) as f32) * my_fat_m;
    if a.wait_spent != 0 && (a.perks & PERK_RELENTLESS) == 0 {
        my_next_init *= 0.75;
    }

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
        let e_fat_rec = (e.fat_rec as i32).max(1) as i16;
        let mut e_next_init = e.effective_initiative()
            + (e.fat.min(e_fat_rec) as f32) * e_fat_m
            + if (e.effects & EFF_ADRENALINE) != 0 { 200.0 } else { 0.0 };
        if e.wait_spent != 0 && (e.perks & PERK_RELENTLESS) == 0 {
            e_next_init *= 0.75;
        }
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
        if !a.can_afford_skill_fat(rip_fat_c + 12) {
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
    let p_hit = (hc as f32) * 0.01;
    let p_miss = 1.0 - p_hit;
    let (ehp, earm) = expected_damage_against(b, uid, fi, prof);
    let is_safe_kill = (ehp >= (e.hp as f32) * 0.95 && hc >= 52) || (e.hp <= 12 && hc >= 42);
    let kill_bonus = if ehp >= (e.hp as f32) {
        38.0
    } else if ehp >= (e.hp as f32) * 0.60 {
        14.0
    } else {
        0.0
    };
    let cc_bonus = if prof.is_stun || prof.is_disarm {
        22.0
    } else if prof.is_pummel || prof.is_knockback || prof.is_shield_bash || prof.is_heavy_stomp {
        10.0
    } else {
        0.0
    };
    let vuln_foe_b = if e.is_2h() || !e.has_shield() { 6.0 } else { 2.5 };
    let ev_gain = p_hit * (ehp * 1.65 + earm * 0.38 + kill_bonus + cc_bonus + vuln_foe_b);

    let mut p_rip = AttackProfile::primary_of(e);
    p_rip.ap_cost = 0;
    p_rip.fat_cost = 0;
    p_rip.is_free_counter = true;
    if (e.perks & PERK_MAST_SWORD) == 0 {
        p_rip.hit_bonus -= 10;
    }
    let rip_hc = ((calc_hitchance(b, fi, uid, &p_rip) - lvl_adj).clamp(5, 95) as f32) * 0.01;
    let (rip_ehp, rip_earm) = expected_damage_against(b, fi, uid, &p_rip);

    // Pure expected-value Riposte trade (no hard hit-chance floor): weight counter loss by
    // remaining HP/armor urgency and veto only genuine negative-EV or one-shot counter-lethal trades.
    let counter_one_shot =
        rip_ehp >= (a.hp as f32) * 0.85 || (a.hp <= 22 && rip_ehp >= (a.hp as f32) * 0.60);
    let counter_dangerous =
        counter_one_shot || rip_ehp >= (a.hp as f32) * 0.40 || a.hp_pct() <= 0.45;
    let danger_mult = if counter_one_shot {
        1.85
    } else if counter_dangerous {
        1.35
    } else {
        1.0
    };
    let hp_urgency = (100.0 / (a.hp.max(25) as f32)).clamp(1.0, 2.5);
    let arm_urgency = if !a.has_shield() && a.body_arm <= 110 { 0.60 } else { 0.40 };
    let ev_pen = p_miss * rip_hc * (rip_ehp * 1.55 * hp_urgency + rip_earm * arm_urgency) * danger_mult;
    let veto = !is_safe_kill
        && ((counter_one_shot && p_miss * rip_hc >= 0.18 && ev_pen > ev_gain)
            || (ev_pen > ev_gain * 1.05));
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
        let mv_ap = a.net_move_ap(rg.best_ap[tu], rg.best_steps[tu]);
        let mv_fat = a.actor_move_fatigue(rg.best_fat[tu]);
        if mv_ap > max_walk_ap {
            continue;
        }
        if !a.can_afford_skill_fat(mv_fat + pri.fat_cost) {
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

/// Estimates next-round base initiative after fatigue recovery, stripping one-round Adrenaline/Cover spikes.
#[inline]
fn next_round_unbaked_init_est(a: &FlatActor) -> f32 {
    // start_new_round orders the queue before on_actor_turn_start recovers fatigue.
    a.effective_initiative()
}

/// Gen 90 Step 0.1(C): Strict zero-risk opening/contact surround & armor-shred synergy Wait predicate.
/// Requires all 3 conjuncts:
/// 1) Phase 1, R<=4, zero DoT/tile hazard/perk-window loss, non-lethal now;
/// 2) Zero pre-slot enemy hit risk before our Phase-2 FIFO slot and zero 0.75x next-round initiative crossover;
/// 3) Clear surround (+5%..+15%) or Hammer/Mace armor-shred gain from an unacted Phase-1 melee ally.
pub fn can_zero_risk_surround_wait_rs(
    b: &FlatBattleState,
    uid: usize,
    eval_tile: i16,
    eval_ap: i16,
    foes: &[usize],
) -> bool {
    if uid >= b.n_actors || eval_tile < 0 {
        return false;
    }
    let a = &b.actors[uid];
    if !a.alive() || a.non_combatant() || a.is_ranged() || a.is_chief() || a.wait_spent != 0 || a.disarm_turns > 0 {
        return false;
    }
    let pri = AttackProfile::primary_of(a);
    if pri.is_ranged || eval_ap < pri.ap_cost.max(2) {
        return false;
    }
    // Must have another alive unacted actor remaining in the turn queue.
    if !b.has_pending_other(uid) || !a.can_afford_skill_fat(pri.fat_cost) {
        return false;
    }
    // 1) Zero tile hazard, DoT tick, or Reforged buff/stance window loss on Wait.
    if super::frontier_skills::exposure::harmful_ground(b, a, eval_tile) {
        return false;
    }
    if a.bleed_stacks > 0
        || a.spider_poison_turns > 0
        || a.poison_turns > 0
        || a.undead_poison_turns > 0
        || a.corpse_poison_turns > 0
    {
        return false;
    }
    if (b.round >= 2 && (a.perks & PERK_DECISIVE) != 0 && a.decisive_stacks > 0)
        || a.tempo_carry_over != 0
        || a.exploit_mask != 0
        || a.passing_step_ready != 0
        || a.n_gain_ground_tiles > 0
        || a.combo_active != 0
        || a.double_strike_active != 0
        || a.opp_primed != 0
        || a.unstoppable_stacks > 0
        || (a.effects & (EFF_SHIELDWALL | EFF_SPEARWALL | EFF_INDOMITABLE | EFF_BETWEEN_THE_EYES | EFF_CHEAP_TRICK | EFF_SPRINT)) != 0
    {
        return false;
    }

    let side = a.side;
    let eval_lvl = b.map.levels[eval_tile as usize];
    let pending = b.turn_queue[b.tq_head..b.tq_tail].iter()
        .fold(0u64, |mask, &u| mask | 1u64.checked_shl(u32::from(u)).unwrap_or(0));
    let in_tq = |u: usize| pending & (1u64 << u) != 0;
    let my_next_init = next_round_unbaked_init_est(a);
    let has_relentless = (a.perks & PERK_RELENTLESS) != 0;
    let has_adr = (a.effects & EFF_ADRENALINE) != 0;
    let shield_screened_rng = a.has_shield() && a.sh_rdef >= 15;

    // 2) Zero hit risk before our Phase-2 FIFO slot, zero 0.75x initiative crossover, and not immediately lethal.
    let mut done_targets: [usize; MAX_ACTORS] = [0; MAX_ACTORS];
    let mut n_done_tgts = 0usize;
    let eval_zoc = zoc_count_at(b, eval_tile, side);
    let already_pinned_here = eval_tile == a.tile && eval_zoc >= 1 && (a.skills & SK_FOOTWORK) == 0;
    let has_unacted_p1_frontliner_near = if already_pinned_here && b.round <= 2 {
        (0..b.n_actors).any(|j| {
            if j == uid {
                return false;
            }
            let al = &b.actors[j];
            al.alive()
                && !al.non_combatant()
                && al.side == side
                && !al.is_ranged()
                && !al.is_chief()
                && al.is_turn_done == 0
                && in_tq(j) && al.wait_spent == 0
                && al.ap >= 4
                && !al.is_stunned()
                && !al.is_rooted()
                && al.tile >= 0
                && b.map.tile_dist(al.tile, eval_tile) <= 4
        })
    } else {
        false
    };
    let mut n_crossovers: usize = 0;
    let mut n_adj_crossovers: usize = 0;
    let engaged_healthy_rng_ok = eval_zoc >= 1
        && a.hp >= 60
        && a.hp_pct() >= 0.65
        && (a.body_arm as i32 + a.head_arm as i32) >= 120;
    let max_tgt_dist = if eval_zoc >= 1 { pri.max_r } else { pri.max_r + 2 };

    for &fi in foes {
        if fi >= b.n_actors {
            continue;
        }
        let fe = &b.actors[fi];
        if !fe.alive() || fe.non_combatant() || fe.tile < 0 || fe.morale == MORALE_FLEEING {
            continue;
        }
        let d = b.map.tile_dist(eval_tile, fe.tile);
        let dl = (eval_lvl - b.map.levels[fe.tile as usize]).abs();
        // Never delay an immediate lethal kill in range!
        if d >= pri.min_r && d <= pri.max_r && dl <= 1 {
            let (exp_hp, _) = expected_damage_against(b, uid, fi, &pri);
            if exp_hp >= (fe.hp as f32) {
                return false;
            }
        }
        let pre_slot = fe.is_turn_done == 0 && (in_tq(fi) || b.tq_partial);
        if !fe.is_stunned() {
            let fe_pri = AttackProfile::primary_of(fe);
            let (_, fe_max_r) = if !fe.is_ranged() {
                enemy_melee_reach_bounds(fe, &fe_pri)
            } else {
                (1, 1)
            };
            let fe_steps: i32 = if !fe.is_ranged() && fe.disarm_turns == 0 && !fe.is_rooted() {
                let fe_atk_ap = (fe_pri.ap_cost as i32).max(4);
                let fe_ap_pool = if fe.wait_spent != 0 { fe.ap } else { fe.ap.max(fe.ap_max) } as i32;
                let va_bonus = if (fe.perks & PERK_VIGOROUS_ASSAULT) != 0 && fe_atk_ap <= 4 && fe_ap_pool >= 9 {
                    1
                } else {
                    0
                };
                let chg_bonus = if (fe.flags2 & FL2_HAS_CHARGE) != 0 && fe_ap_pool >= 5 {
                    1
                } else {
                    0
                };
                (((fe_ap_pool - fe_atk_ap).max(0) / 2) + va_bonus).clamp(0, 4) + chg_bonus
            } else {
                0
            };
            if pre_slot && (fe.wait_spent == 0 || fe.ap >= fe_pri.ap_cost
                || fe.can_continue_turn() && fe.ap >= 3) {
                if fe.is_ranged() && !crate::policy::is_ranged_ammo_depleted(fe) {
                    if !shield_screened_rng && !engaged_healthy_rng_ok && d <= fe_pri.max_r + 1 {
                        return false;
                    }
                } else if !fe.is_ranged() && fe.disarm_turns == 0 {
                    if d <= fe_max_r && dl <= 1 {
                        return false;
                    }
                    if !fe.is_rooted() && zoc_count_at(b, fe.tile, fe.side) == 0 && d <= fe_steps + fe_max_r {
                        if !(already_pinned_here && b.round <= 2 && has_unacted_p1_frontliner_near) {
                            return false;
                        }
                    }
                }
            }
            if !fe.is_ranged() && d <= (fe_steps + fe_max_r).min(4) {
                if !has_adr && d <= 3 && (fe.effects & EFF_ADRENALINE) != 0 {
                    return false;
                }
                let mut fe_next_init = next_round_unbaked_init_est(fe);
                if fe.wait_spent != 0 && (fe.perks & PERK_RELENTLESS) == 0 {
                    fe_next_init *= 0.75;
                }
                if !has_relentless && my_next_init > fe_next_init && (my_next_init * 0.75) <= fe_next_init {
                    n_crossovers += 1;
                    if d == 1 {
                        n_adj_crossovers += 1;
                    }
                }
            }
        }
        if fe.is_turn_done != 0 && a.same_layer(fe) && d <= max_tgt_dist && (eval_zoc == 0 || (d >= pri.min_r && d <= pri.max_r && dl <= 1)) {
            done_targets[n_done_tgts] = fi;
            n_done_tgts += 1;
        }
    }
    if n_done_tgts == 0 {
        return false;
    }
    if n_crossovers > 0 {
        // When already pinned in ZoC in R1-R2 (after stepping in or facing only a non-adjacent crossover),
        // tolerate at most 1 next-round initiative crossover when a low-hit-chance (<=62%) 1-surround target needs ally surround.
        let post_step_pin = a.tiles_moved > 0 || a.ap < a.ap_max;
        let allow_1_crossover = already_pinned_here
            && b.round <= 2
            && n_crossovers <= 1
            && (post_step_pin || n_adj_crossovers == 0)
            && done_targets[..n_done_tgts].iter().any(|&fi| {
                let fe = &b.actors[fi];
                zoc_count_at(b, fe.tile, fe.side) == 1 && calc_hitchance(b, uid, fi, &pri) <= 62
            });
        if !allow_1_crossover {
            return false;
        }
    }

    // 3) Explicit surround or armor-shred synergy from an unacted Phase-1 melee ally.
    for &fi in &done_targets[..n_done_tgts] {
        let fe = &b.actors[fi];
        let cur_surround = zoc_count_at(b, fe.tile, fe.side);
        let hc_now = calc_hitchance(b, uid, fi, &pri);
        let need_surround = cur_surround <= 1 && hc_now < 85;
        let need_shred = fe.body_arm >= 150 && pri.arm_mult < 1.50;
        if !need_surround && !need_shred {
            continue;
        }
        let fe_lvl = b.map.levels[fe.tile as usize];
        for j in 0..b.n_actors {
            if j == uid {
                continue;
            }
            let al = &b.actors[j];
            if !al.alive()
                || al.non_combatant()
                || al.side != side
                || al.is_ranged()
                || al.is_chief()
                || al.is_turn_done != 0
                || !in_tq(j) || !al.same_layer(fe) || al.disarm_turns > 0
                || al.ap < 4
                || al.is_stunned()
                || al.is_rooted()
                || al.tile < 0
            {
                continue;
            }
            let d_al_fe = b.map.tile_dist(al.tile, fe.tile);
            let al_pri = AttackProfile::primary_of(al);
            let al_is_shredder = al_pri.arm_mult >= 1.50
                || (al.flags2 & (FL2_HAS_HAMMER_WEP | FL2_HAS_MACE_WEP)) != 0;
            // Already adjacent armor shredder ready to crack armor first
            if need_shred && al_is_shredder && d_al_fe <= al_pri.max_r
                && (b.map.levels[al.tile as usize] - fe_lvl).abs() <= 1
                && al.ap >= al_pri.ap_cost && al.can_afford_skill_fat(al_pri.fat_cost)
                && al_pri.primary_reaches(&b.map, al, al.tile, fe, d_al_fe)
            {
                return true;
            }
            // Unacted melee ally within 2..=4 hexes able to step into an empty adjacent hex of `fe`
            if (2..=4).contains(&d_al_fe) {
                let rg_al = compute_reachable(b, j, al.ap);
                for dir in 0..6 {
                    let nb = b.map.neighbors[fe.tile as usize][dir];
                    if nb < 0 || nb == eval_tile {
                        continue;
                    }
                    let nbu = nb as usize;
                    if b.occ_actor[nbu] >= 0 || b.map.static_blocked[nbu] != 0 {
                        continue;
                    }
                    if (b.map.levels[nbu] - fe_lvl).abs() > 1 {
                        continue;
                    }
                    if rg_al.best_ap[nbu] < 99 && rg_al.best_ap[nbu] <= al.ap {
                        if (need_surround && al.has_zoc()) || (need_shred && al_is_shredder
                            && al.ap - rg_al.best_ap[nbu] >= al_pri.ap_cost
                            && al.can_afford_skill_fat(rg_al.best_fat[nbu] + al_pri.fat_cost)) {
                            return true;
                        }
                    }
                }
            }
        }
    }
    false
}

/// Evaluation of Reforged `perk.inspiring_presence` (+3 AP at ally turn start) and 4-hex Banner
/// Resolve aura value for an active inspirer or Bannerman (`uid`) standing on `tile`.
#[derive(Clone, Copy, Debug, Default)]
pub struct BannerAuraEval {
    pub score: f32,
    pub inspired_allies: i32,
    pub adj_combat_allies: i32,
}

/// Score a tile for an active inspirer (`has_inspiring_presence_active()`) or Bannerman (`FL2_HAS_BANNER` / `SK_RALLY`),
/// matching Reforged `rf_inspiring_presence_buff_effect.onTurnStart` semantics:
/// - Counts all 6 adjacent same-faction living non-fleeing/non-stunned allies (no artificial 3-ally cap,
///   and includes Row-2 ranged/polearm/2H allies who stand adjacent to an engaged frontliner).
/// - Excludes allies already covered by another active same-faction inspirer.
/// - Rewards unacted allies (`is_turn_done == 0`) that gain `+3 AP` immediately later in the same round,
///   plus 4-hex Banner Resolve aura coverage and melee formation anchor cohesion.
pub fn eval_banner_aura_tile_rs(
    b: &FlatBattleState,
    uid: usize,
    tile: i16,
    foes: &[usize],
    n_active_foes: usize,
    anc_tile: i16,
    anc_cnt: usize,
) -> BannerAuraEval {
    if uid >= b.n_actors || tile < 0 || (tile as usize) >= b.map.n_tiles {
        return BannerAuraEval::default();
    }
    let a = &b.actors[uid];
    let side = a.side;
    let insp_active = a.has_inspiring_presence_active();
    let has_banner = (a.flags2 & FL2_HAS_BANNER) != 0 || (a.skills & SK_RALLY) != 0;
    if (!insp_active && !has_banner) || a.is_chief() || a.is_ranged() {
        return BannerAuraEval::default();
    }
    let tile_has_adj_hostile = |t0: i16| -> bool {
        if t0 < 0 || (t0 as usize) >= b.map.n_tiles {
            return false;
        }
        for d0 in 0..6 {
            let nb = b.map.neighbors[t0 as usize][d0];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let hu = b.occ_actor[nb as usize] as usize;
                let h = &b.actors[hu];
                if h.alive() && !h.non_combatant() && h.side != side {
                    return true;
                }
            }
        }
        false
    };
    let uid_adj_foe = tile_has_adj_hostile(tile);
    let mut out = BannerAuraEval::default();

    for j in 0..b.n_actors {
        if j == uid {
            continue;
        }
        let al = &b.actors[j];
        if !al.alive() || al.non_combatant() || al.side != side || al.is_summon() || al.tile < 0 {
            continue;
        }
        let d_al = b.map.tile_dist(tile, al.tile);
        if has_banner && d_al <= 4 {
            out.score += if !al.is_undead() { 2.2 } else { 0.4 };
            if !al.is_ranged() && !al.is_chief() {
                out.score += 0.8;
            }
            if !al.is_undead() && al.morale <= MORALE_WAVERING {
                out.score += 1.2;
            }
        }
        if d_al == 1 && al.morale != MORALE_FLEEING && !al.is_stunned() {
            out.adj_combat_allies += 1;
            let already_inspired_by_other = (0..b.n_actors).any(|k| {
                if k == uid || k == j {
                    return false;
                }
                let ak = &b.actors[k];
                ak.alive()
                    && !ak.non_combatant()
                    && ak.side == side
                    && ak.faction == al.faction
                    && ak.tile >= 0
                    && ak.has_inspiring_presence_active()
                    && b.map.tile_dist(al.tile, ak.tile) == 1
            });
            let al_has_adj_foe = tile_has_adj_hostile(al.tile);
            let al_adj_ally_has_foe = (uid_adj_foe && al.faction == a.faction)
                || (0..b.n_actors).any(|m| {
                    if m == uid || m == j {
                        return false;
                    }
                    let am = &b.actors[m];
                    am.alive()
                        && !am.non_combatant()
                        && am.side == side
                        && am.faction == al.faction
                        && am.tile >= 0
                        && b.map.tile_dist(al.tile, am.tile) == 1
                        && tile_has_adj_hostile(am.tile)
                });
            let qualifies_plus3_ap = al_has_adj_foe || al_adj_ally_has_foe;
            let mut al_foe_d = 99i32;
            for &fi in foes {
                if n_active_foes == 0 || b.actors[fi].morale != MORALE_FLEEING {
                    al_foe_d = al_foe_d.min(b.map.tile_dist(al.tile, b.actors[fi].tile));
                }
            }
            if insp_active && al.faction == a.faction && !already_inspired_by_other {
                if qualifies_plus3_ap {
                    out.inspired_allies += 1;
                    out.score += if !al.is_ranged() && !al.is_chief() { 9.0 } else { 6.5 };
                    if al.is_turn_done == 0 {
                        out.score += 2.0;
                    }
                } else if al_foe_d <= 2 {
                    out.score += 3.5;
                } else {
                    out.score += 1.2;
                }
            } else {
                out.score += if qualifies_plus3_ap { 2.0 } else { 1.0 };
            }
        }
    }
    if anc_cnt >= 2 && anc_tile >= 0 {
        let d_anc = b.map.tile_dist(tile, anc_tile);
        out.score -= ((d_anc - 1).max(0) as f32) * 1.5;
    }
    out
}

/// Side-symmetric guard preventing a healthy 1-ZoC shieldbearer from casting Shieldwall
/// when doing so consumes the last remaining Fatigue needed for an affordable melee attack
/// against an adjacent vulnerable/surrounded/2H enemy (which would otherwise end the turn with 5 AP unused).
pub fn shieldwall_starves_valuable_attack_rs(
    b: &FlatBattleState,
    uid: usize,
    foes: &[usize],
    my_zoc: i32,
    sw_ap: i16,
    sw_fat: i16,
) -> bool {
    if uid >= b.n_actors || my_zoc != 1 {
        return false;
    }
    let a = &b.actors[uid];
    if !a.alive()
        || a.tile < 0
        || !a.has_shield()
        || !a.uses_fatigue()
        || a.disarm_turns > 0
        || a.hp_pct() < 0.58
        || (a.body_arm as i32 + a.head_arm as i32) < 130
    {
        return false;
    }
    let pri = AttackProfile::primary_of(a);
    if pri.is_ranged || a.ap < pri.ap_cost || !a.can_afford_skill_fat(pri.fat_cost) {
        return false;
    }
    // Only triggers when Shieldwall would starve our primary melee attack on Fatigue (while leaving AP!).
    if a.can_afford_skill_fat(sw_fat + pri.fat_cost) && a.ap >= sw_ap + pri.ap_cost {
        return false;
    }
    if a.can_afford_skill_fat(sw_fat + pri.fat_cost) {
        return false;
    }
    let a_lvl = b.map.levels[a.tile as usize];
    let my_mdef = a.effective_mdef(0);
    let mut has_valuable_target = false;
    let mut unacted_direct_threats = 0i32;
    let mut has_adj_uphill = false;
    let mut has_reach2_pole = false;
    for &fi in foes {
        let fe = &b.actors[fi];
        if !fe.alive() || fe.tile < 0 || fe.morale == MORALE_FLEEING {
            continue;
        }
        let df = b.map.tile_dist(a.tile, fe.tile);
        let fe_lvl = b.map.levels[fe.tile as usize];
        let dl = (a_lvl - fe_lvl).abs();
        if dl > 1 {
            continue;
        }
        if df >= pri.min_r && df <= pri.max_r && !riposte_counter_risk_rs(b, uid, fi, a.tile, &pri).0 {
            let foe_surr = zoc_count_at(b, fe.tile, fe.side);
            if fe.is_2h() || !fe.has_shield() || foe_surr >= 2 || fe.hp <= 38 {
                has_valuable_target = true;
            }
        }
        if !fe.is_ranged() && !fe.is_stunned() && fe.disarm_turns == 0 {
            let fe_pri = AttackProfile::primary_of(fe);
            let (fe_min_r, fe_max_r) = enemy_melee_reach_bounds(fe, &fe_pri);
            if df == 1 && fe_lvl > a_lvl {
                has_adj_uphill = true;
            }
            if df == 2 && fe_max_r >= 2 {
                has_reach2_pole = true;
            }
            if fe.is_turn_done == 0 && df >= fe_min_r && df <= fe_max_r {
                if !enemy_has_softer_ally_decoy(b, uid, my_mdef, fi, &fe_pri, fe_min_r, fe_max_r, fe_max_r) {
                    unacted_direct_threats += 1;
                }
            }
        }
    }
    has_valuable_target && !(has_adj_uphill && has_reach2_pole) && unacted_direct_threats <= 1
}

/// Estimate expected incoming HP damage and post-swap enemy melee ZoC on `victim_uid`
/// standing at `victim_tile` after swapping positions with `partner_uid` (now at `partner_tile`).
pub fn estimate_post_swap_incoming_threat_rs(
    b: &FlatBattleState,
    victim_uid: usize,
    victim_tile: i16,
    partner_uid: usize,
    partner_tile: i16,
    foes: &[usize],
) -> (f32, i32) {
    if victim_uid >= b.n_actors || victim_tile < 0 || (victim_tile as usize) >= b.map.n_tiles {
        return (0.0, 0);
    }
    let v = &b.actors[victim_uid];
    if !v.alive() {
        return (0.0, 0);
    }
    let side = v.side;
    let v_lvl = b.map.levels[victim_tile as usize];
    let v_init = v.effective_initiative();
    let v_mdef = v.effective_mdef(0);
    let p_has_zoc = partner_uid < b.n_actors
        && partner_tile >= 0
        && b.actors[partner_uid].alive()
        && b.actors[partner_uid].has_zoc();
    let p_lvl = if partner_tile >= 0 && (partner_tile as usize) < b.map.n_tiles {
        b.map.levels[partner_tile as usize]
    } else {
        0
    };
    let mut post_zoc = 0i32;
    let mut exp_hp_dmg = 0.0f32;
    for &fi in foes {
        let fe = &b.actors[fi];
        if !fe.alive()
            || fe.non_combatant()
            || fe.side == side
            || fe.tile < 0
            || fe.morale == MORALE_FLEEING
            || fe.is_stunned()
        {
            continue;
        }
        let df = b.map.tile_dist(victim_tile, fe.tile);
        let fe_lvl = b.map.levels[fe.tile as usize];
        let dl = (v_lvl - fe_lvl).abs();
        if df == 1 && dl <= 1 && fe.has_zoc() {
            post_zoc += 1;
        }
        if fe.disarm_turns > 0 {
            continue;
        }
        let acts_before = fe.is_turn_done == 0 || fe.effective_initiative() > v_init + 2.0;
        if !acts_before {
            continue;
        }
        let fe_pri = AttackProfile::primary_of(fe);
        if !fe.is_ranged() {
            let (fe_min_r, fe_max_r) = enemy_melee_reach_bounds(fe, &fe_pri);
            let mut swings = 0.0f32;
            if df == 1 && dl <= 1 && fe_min_r <= 1 {
                swings = if fe_pri.ap_cost <= 4 && (fe.is_turn_done != 0 || fe.ap >= 8) {
                    1.35
                } else {
                    1.0
                };
            } else if df == 2 && dl <= 1 && fe_max_r >= 2 {
                swings = 1.0;
            } else if df == 2 && !fe.is_rooted() && fe_min_r <= 1 {
                // Check if `fe` is still unengaged after the swap (partner at `partner_tile` may now pin `fe`!).
                let pinned_by_partner = p_has_zoc
                    && b.map.tile_dist(partner_tile, fe.tile) == 1
                    && (p_lvl - fe_lvl).abs() <= 1;
                let mut pinned_by_other = false;
                if !pinned_by_partner {
                    for d0 in 0..6 {
                        let nb = b.map.neighbors[fe.tile as usize][d0];
                        if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - fe_lvl).abs() <= 1 {
                            let ou = b.occ_actor[nb as usize] as usize;
                            if ou != victim_uid && ou != partner_uid {
                                let o = &b.actors[ou];
                                if o.alive() && !o.non_combatant() && o.side == side && o.has_zoc() {
                                    pinned_by_other = true;
                                    break;
                                }
                            }
                        }
                    }
                }
                if !pinned_by_partner && !pinned_by_other {
                    let fe_ap_pool = if fe.is_turn_done == 0 { fe.ap.max(fe.ap_max) } else { fe.ap_max };
                    if fe_ap_pool >= fe_pri.ap_cost + 2 {
                        swings = 0.85;
                    }
                }
            }
            if swings > 0.0 {
                // Account for elevation delta at `victim_tile` relative to `v.tile`.
                let lvl_adj = if v.tile >= 0 {
                    ((v_lvl - b.map.levels[v.tile as usize]) as i32) * 10
                } else {
                    0
                };
                let hc = ((calc_hitchance(b, fi, victim_uid, &fe_pri) - lvl_adj).clamp(5, 95) as f32) * 0.01;
                let (ehp, _) = expected_damage_against(b, fi, victim_uid, &fe_pri);
                // Discount if `fe` also borders a significantly softer ally decoy at post-swap positions.
                let mut decoy_mult = 1.0f32;
                if df == 1 && v.has_shield() {
                    for d0 in 0..6 {
                        let nb = b.map.neighbors[fe.tile as usize][d0];
                        if nb >= 0 && (b.map.levels[nb as usize] - fe_lvl).abs() <= 1 {
                            let occ_u = if nb == partner_tile {
                                Some(partner_uid)
                            } else if nb == victim_tile {
                                None
                            } else if b.occ_actor[nb as usize] >= 0 {
                                let ou = b.occ_actor[nb as usize] as usize;
                                if ou == victim_uid || ou == partner_uid { None } else { Some(ou) }
                            } else {
                                None
                            };
                            if let Some(ou) = occ_u {
                                let o = &b.actors[ou];
                                if o.alive() && !o.non_combatant() && o.side == side && o.effective_mdef(0) + 12 <= v_mdef {
                                    decoy_mult = 0.40;
                                    break;
                                }
                            }
                        }
                    }
                }
                exp_hp_dmg += swings * hc * ehp * decoy_mult;
            }
        } else if !crate::policy::is_ranged_ammo_depleted(fe)
            && v.hp <= 48
            && v.body_arm <= 60
            && df <= fe_pri.max_r + 1
        {
            let hc = (calc_hitchance(b, fi, victim_uid, &fe_pri).clamp(5, 95) as f32) * 0.01;
            let (ehp, _) = expected_damage_against(b, fi, victim_uid, &fe_pri);
            exp_hp_dmg += 0.55 * hc * ehp;
        }
    }
    (exp_hp_dmg, post_zoc)
}

/// Returns `true` when rotating `uid` with adjacent ally `au` is futile, sacrificial, or a same-pair ping-pong.
/// Explicitly preserves multi-hop 2-Rotation shieldman rescues (no per-turn cap of 1 Rotation!).
pub fn is_futile_or_sacrificial_rotation_rs(
    b: &FlatBattleState,
    uid: usize,
    au: usize,
    _rot_ap: i16,
    _rot_fat: i16,
    is_self_escape: bool,
    foes: &[usize],
) -> bool {
    if uid >= b.n_actors || au >= b.n_actors || uid == au {
        return true;
    }
    let a = &b.actors[uid];
    let al = &b.actors[au];
    if !a.alive() || !al.alive() || a.tile < 0 || al.tile < 0 {
        return true;
    }
    // 1. Block exact same-partner ping-pong in the same turn (allows A<->B followed by A<->C!).
    if a.last_rot_partner_uid == au as i16
        || (a.acted_this_turn() && b.is_root_turn_prev_tile(uid, al.tile))
    {
        return true;
    }
    let (entering_uid, entering_tile, rescued_uid, rescued_from, rescued_to) = if is_self_escape {
        (au, a.tile, uid, a.tile, al.tile)
    } else {
        (uid, al.tile, au, al.tile, a.tile)
    };
    let ent = &b.actors[entering_uid];
    let resc = &b.actors[rescued_uid];
    let ent_pri = AttackProfile::primary_of(ent);
    let (ent_dmg, ent_zoc) = estimate_post_swap_incoming_threat_rs(
        b,
        entering_uid,
        entering_tile,
        rescued_uid,
        rescued_to,
        foes,
    );
    // 2. Protect unshielded Reach-2 polearms (e.g. 130-armor mail_shirt Pikemen) from frontline ZoC sacrifice.
    if !ent.has_shield() && !ent.is_ranged() && !ent.is_chief() && ent_pri.max_r >= 2 && ent_zoc >= 1 {
        let heavy_pole_emergency_ok = (resc.is_chief() || resc.is_ranged())
            && ent_zoc == 1
            && ent.hp_pct() >= 0.75
            && ent.body_arm >= 210
            && (ent.body_arm as i32 + ent.head_arm as i32) >= 380
            && ent_dmg < (ent.hp as f32) * 0.45;
        if !heavy_pole_emergency_ok {
            return true;
        }
    }
    // 3. Do not suicide a low-HP rescuer into the frontline unless saving Mentor (`is_chief`).
    if !resc.is_chief() && ent_dmg >= (ent.hp as f32) * 0.90 {
        return true;
    }
    // 4. Rescued unit must meaningfully drop threat and survive (or have a viable 2nd-hop escape this round).
    let (dmg_before, zoc_before) = estimate_post_swap_incoming_threat_rs(
        b,
        rescued_uid,
        rescued_from,
        entering_uid,
        rescued_to,
        foes,
    );
    let (dmg_after, zoc_after) = estimate_post_swap_incoming_threat_rs(
        b,
        rescued_uid,
        rescued_to,
        entering_uid,
        entering_tile,
        foes,
    );
    if zoc_after >= zoc_before && dmg_after >= dmg_before * 0.80 - 1.0 {
        return true;
    }
    if dmg_after >= (resc.hp as f32) * 0.88 {
        // Still expected lethal after 1 swap -> allow ONLY if a 2nd escape hop exists this round!
        let self_walk_out = zoc_after == 0
            && resc.is_turn_done == 0
            && !resc.is_stunned()
            && !resc.is_rooted()
            && resc.ap >= 4;
        let mut ally_second_hop = false;
        if !self_walk_out {
            let side = a.side;
            let to_lvl = b.map.levels[rescued_to as usize];
            for s2 in 0..b.n_actors {
                if s2 == uid || s2 == au {
                    continue;
                }
                let o = &b.actors[s2];
                if o.alive()
                    && !o.non_combatant()
                    && o.side == side
                    && o.is_turn_done == 0
                    && !o.is_stunned()
                    && !o.is_rooted()
                    && (o.skills & SK_ROTATION) != 0
                    && o.ap >= 4
                    && o.tile >= 0
                    && b.map.tile_dist(o.tile, rescued_to) == 1
                    && (b.map.levels[o.tile as usize] - to_lvl).abs() <= 1
                    && zoc_count_at(b, o.tile, side) == 0
                {
                    let (dmg2, _) = estimate_post_swap_incoming_threat_rs(b, rescued_uid, o.tile, s2, rescued_to, foes);
                    if dmg2 < (resc.hp as f32) * 0.65 {
                        ally_second_hop = true;
                        break;
                    }
                }
            }
        }
        if !self_walk_out && !ally_second_hop {
            return true;
        }
    }
    false
}

/// Pure Expected-Value evaluation for moving a `0-ZoC` melee actor into an enemy melee ZoC tile (`dz >= 1`).
/// Incorporates live enemy hit chance (with elevation, surround, and optional Shieldwall MDef), expected HP/Armor
/// damage, target kill discount `(1 - p_my_kill)`, smooth convex collapse hazard `p_collapse`, team surplus
/// multiplier (stays active even during `overwhelming_mopup`), exhaustion-in-ZoC risk, and same-round Rotation
/// rescue reversal cost (`rot_rescued_round == b.round`). Zero hard HP/armor cutoffs!
#[derive(Clone, Copy, Debug, Default)]
pub struct ZoCEntryTradeEv {
    pub veto: bool,
    pub net_ev: f32,
    pub ev_gain: f32,
    pub ev_cost: f32,
    pub exp_hp_loss: f32,
    pub p_collapse: f32,
}

#[allow(clippy::too_many_arguments)]
pub fn eval_zoc_entry_trade_ev_rs(
    b: &FlatBattleState,
    uid: usize,
    dest_tile: i16,
    dz: i32,
    ap_left: i16,
    mv_fat: i16,
    opt_target: Option<usize>,
    can_strike_now: bool,
    foes: &[usize],
    n_active_foes: usize,
) -> ZoCEntryTradeEv {
    let pass = ZoCEntryTradeEv::default();
    if uid >= b.n_actors || dz <= 0 || dest_tile < 0 || (dest_tile as usize) >= b.map.n_tiles {
        return pass;
    }
    let a = &b.actors[uid];
    if !a.alive() || a.is_summon() || a.is_uc_deathless() || a.is_ranged() || a.is_chief() {
        return pass;
    }
    let side = a.side;
    let du = dest_tile as usize;
    let dest_lvl = b.map.levels[du] as i32;
    let cur_lvl = if a.tile >= 0 && (a.tile as usize) < b.map.n_tiles {
        b.map.levels[a.tile as usize] as i32
    } else {
        dest_lvl
    };
    let pri = AttackProfile::primary_of(a);
    let est_steps = ((a.ap - ap_left).max(0) / 2).clamp(0, 4) as i8;
    let (pri_ap_after, pri_fat_after) = pri.cost_after_move(a, est_steps);
    let will_sw = a.has_shield()
        && (a.skills & SK_SHIELDWALL) != 0
        && (a.effects & EFF_SHIELDWALL) == 0
        && ap_left >= 4
        && a.can_afford_skill_fat(mv_fat + 20);
    let sw_mdef_b: i32 = if will_sw { a.sh_mdef.max(15) as i32 } else { 0 };
    let my_mdef_dest = a.effective_mdef(0) + sw_mdef_b;
    let my_init = a.effective_initiative();
    let hp_rem = (a.hp.max(1)) as f32;

    // 1. Offensive Expected Gain (`ev_gain`) & target kill survival discount (`target_survive_prob`)
    let mut resolved_tu: Option<usize> = None;
    let mut target_survive_prob = 1.0f32;
    let ev_gain: f32;
    if can_strike_now && a.disarm_turns == 0 {
        let mut best_tu = opt_target.filter(|&tu| {
            tu < b.n_actors
                && b.actors[tu].alive()
                && b.actors[tu].side != side
                && b.actors[tu].tile >= 0
                && {
                    let df = b.map.tile_dist(dest_tile, b.actors[tu].tile);
                    let dl = (dest_lvl - b.map.levels[b.actors[tu].tile as usize] as i32).abs();
                    df >= pri.min_r && df <= pri.max_r && dl <= 1
                }
        });
        if best_tu.is_none() {
            let mut best_sc = -1.0f32;
            for &fi in foes {
                let fe = &b.actors[fi];
                if !fe.alive() || fe.tile < 0 || fe.morale == MORALE_FLEEING {
                    continue;
                }
                let df = b.map.tile_dist(dest_tile, fe.tile);
                let dl = (dest_lvl - b.map.levels[fe.tile as usize] as i32).abs();
                if df >= pri.min_r && df <= pri.max_r && dl <= 1 {
                    let sc = super::threat::enemy_threat_score(fe) + (1.0 - fe.hp_pct()) * 30.0;
                    if sc > best_sc {
                        best_sc = sc;
                        best_tu = Some(fi);
                    }
                }
            }
        }
        if let Some(tu) = best_tu {
            resolved_tu = Some(tu);
            let tgt = &b.actors[tu];
            let tu_lvl = b.map.levels[tgt.tile as usize] as i32;
            let my_lvl_shift = ((dest_lvl - tu_lvl).clamp(-1, 1) - (cur_lvl - tu_lvl).clamp(-1, 1)) * 10;
            let my_hc = (calc_hitchance(b, uid, tu, &pri) + my_lvl_shift).clamp(5, 95);
            let p_my_hit = (my_hc as f32) * 0.01;
            let (my_ehp, my_earm) = expected_damage_against(b, uid, tu, &pri);
            let my_swings = if pri_ap_after > 0
                && ap_left >= pri_ap_after * 2
                && a.can_afford_skill_fat(mv_fat + pri_fat_after * 2)
            {
                1.85f32
            } else {
                1.0f32
            };
            let tu_hp = (tgt.hp.max(1)) as f32;
            let p_my_kill = if my_ehp >= tu_hp * 0.96 {
                if my_swings > 1.5 {
                    1.0 - (1.0 - p_my_hit) * (1.0 - p_my_hit)
                } else {
                    p_my_hit
                }
            } else if my_swings * my_ehp >= tu_hp * 1.05 {
                (p_my_hit * p_my_hit * 0.85).clamp(0.0, 0.85)
            } else if my_ehp >= tu_hp * 0.78 {
                p_my_hit * 0.45
            } else {
                0.0
            };
            target_survive_prob = (1.0 - p_my_kill).clamp(0.0, 1.0);
            let mut unacted_allies_adj_tu = 0i32;
            for d0 in 0..6 {
                let nb = b.map.neighbors[tgt.tile as usize][d0];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let au = b.occ_actor[nb as usize] as usize;
                    if au != uid {
                        let al = &b.actors[au];
                        if al.alive() && !al.non_combatant() && al.side == side && al.is_turn_done == 0 {
                            unacted_allies_adj_tu += 1;
                        }
                    }
                }
            }
            let shred_or_cc_b = if (super::threat::is_armor_breaker_melee(a)
                && (tgt.body_arm as i32 + tgt.head_arm as i32) >= 180)
                || pri.is_stun
                || pri.is_disarm
            {
                p_my_hit * 10.0
            } else {
                0.0
            };
            ev_gain = my_swings * p_my_hit * (my_ehp * 1.25 + my_earm * 0.40)
                + p_my_kill * (48.0 + super::threat::enemy_threat_score(tgt) * 0.55)
                + shred_or_cc_b
                + (unacted_allies_adj_tu as f32) * 3.5
                + 8.0;
        } else {
            ev_gain = if a.has_shield() { 26.0 + if will_sw { 12.0 } else { 0.0 } } else { 6.0 };
        }
    } else {
        let mut pins_unengaged_foe = false;
        let mut saves_backline = false;
        let mut lower_adj_melee_foes = 0i32;
        let mut unacted_allies_sharing_foe = 0i32;
        for d0 in 0..6 {
            let nb = b.map.neighbors[du][d0];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] as i32 - dest_lvl).abs() <= 1 {
                let eu = b.occ_actor[nb as usize] as usize;
                let fe = &b.actors[eu];
                if !fe.alive() || fe.side == side || fe.morale == MORALE_FLEEING || fe.is_ranged() {
                    continue;
                }
                if dest_lvl > b.map.levels[nb as usize] as i32 {
                    lower_adj_melee_foes += 1;
                }
                let e_zoc = zoc_count_at(b, fe.tile, fe.side);
                if e_zoc == 0 {
                    pins_unengaged_foe = true;
                    for j in 0..b.n_actors {
                        if j == uid {
                            continue;
                        }
                        let al = &b.actors[j];
                        if al.alive()
                            && !al.non_combatant()
                            && al.side == side
                            && al.tile >= 0
                            && (al.is_ranged() || al.is_chief())
                            && b.map.tile_dist(fe.tile, al.tile) <= 3
                        {
                            saves_backline = true;
                            break;
                        }
                    }
                }
                for d1 in 0..6 {
                    let nb2 = b.map.neighbors[fe.tile as usize][d1];
                    if nb2 >= 0 && b.occ_actor[nb2 as usize] >= 0 {
                        let au = b.occ_actor[nb2 as usize] as usize;
                        if au != uid {
                            let al = &b.actors[au];
                            if al.alive() && !al.non_combatant() && al.side == side && al.is_turn_done == 0 {
                                unacted_allies_sharing_foe += 1;
                            }
                        }
                    }
                }
            }
        }
        let hg_denial_b = if a.has_shield() && dest_lvl > cur_lvl && lower_adj_melee_foes > 0 {
            (lower_adj_melee_foes.min(3) as f32) * 5.0
        } else {
            0.0
        };
        let base_pin = if a.has_shield() {
            26.0 + if will_sw { 12.0 } else { 0.0 } + hg_denial_b
        } else if saves_backline {
            32.0
        } else if pins_unengaged_foe {
            20.0
        } else {
            6.0
        };
        ev_gain = base_pin + (unacted_allies_sharing_foe.min(3) as f32) * 3.5;
    }

    // 2. Incoming Retaliation Expected Cost (`ev_cost`) incorporating enemy hit chance & live armor
    let my_surr_pen = if (a.perks & PERK_UNDERDOG) != 0 { 0 } else { (dz - 1).max(0) * 5 };
    let my_ehp_pool = a.hp as i32 + (a.body_arm as i32) / 2;
    let mut exp_hp_loss = 0.0f32;
    let mut exp_arm_loss = 0.0f32;
    let mut peak_hit_hazard = 0.0f32;
    for &fi in foes {
        let fe = &b.actors[fi];
        if !fe.alive()
            || fe.non_combatant()
            || fe.side == side
            || fe.tile < 0
            || fe.morale == MORALE_FLEEING
            || fe.is_stunned()
            || fe.disarm_turns > 0
            || fe.is_ranged()
        {
            continue;
        }
        let df = b.map.tile_dist(dest_tile, fe.tile);
        if df > 2 {
            continue;
        }
        let fe_lvl = b.map.levels[fe.tile as usize] as i32;
        let dl = (dest_lvl - fe_lvl).abs();
        let fe_pri = AttackProfile::primary_of(fe);
        let (fe_min_r, fe_max_r) = enemy_melee_reach_bounds(fe, &fe_pri);
        let mut raw_swings = 0.0f32;
        if df == 1 && dl <= 1 && fe_min_r <= 1 {
            raw_swings = if fe_pri.ap_cost <= 4 && (fe.is_turn_done != 0 || fe.ap >= 8) {
                1.65
            } else {
                1.0
            };
        } else if df == 2 && dl <= 1 && fe_max_r >= 2 {
            raw_swings = 0.95;
        } else if df == 2
            && !fe.is_rooted()
            && fe_min_r <= 1
            && zoc_count_at(b, fe.tile, fe.side) == 0
        {
            raw_swings = 0.65;
        }
        if raw_swings <= 0.0 {
            continue;
        }
        let round_weight = if fe.is_turn_done == 0 {
            1.0f32
        } else if fe.effective_initiative() > my_init - 5.0 {
            0.85f32
        } else if (a.skills & SK_FOOTWORK) != 0 {
            0.25f32
        } else {
            0.55f32
        };
        if resolved_tu == Some(fi) {
            raw_swings *= target_survive_prob;
        }
        if raw_swings <= 0.001 {
            continue;
        }
        let lvl_shift = ((fe_lvl - dest_lvl).clamp(-1, 1) - (fe_lvl - cur_lvl).clamp(-1, 1)) * 10;
        let base_hc = calc_hitchance(b, fi, uid, &fe_pri);
        let adj_hc = (base_hc + lvl_shift + my_surr_pen - sw_mdef_b).clamp(5, 95);
        let p_enemy_hit = (adj_hc as f32) * 0.01;

        let mut target_share = 0.95f32;
        let mut has_any_other_ally = false;
        let mut all_other_strong_or_equal = true;
        for d0 in 0..6 {
            let nb = b.map.neighbors[fe.tile as usize][d0];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] as i32 - fe_lvl).abs() <= 1 {
                let ou = b.occ_actor[nb as usize] as usize;
                if ou == uid {
                    continue;
                }
                let al = &b.actors[ou];
                if al.alive() && !al.non_combatant() && al.side == side {
                    let al_mdef = al.effective_mdef(0);
                    let al_pool = al.hp as i32 + (al.body_arm as i32) / 2;
                    if al_mdef + 12 <= my_mdef_dest && al_pool <= my_ehp_pool {
                        target_share = 0.40;
                        has_any_other_ally = true;
                        all_other_strong_or_equal = false;
                        break;
                    }
                    has_any_other_ally = true;
                    if !(my_mdef_dest >= al_mdef - 6 && my_ehp_pool * 4 >= al_pool * 3) {
                        all_other_strong_or_equal = false;
                    }
                }
            }
        }
        if target_share > 0.50 && has_any_other_ally && all_other_strong_or_equal {
            target_share = 0.65;
        }
        let (fe_ehp, fe_earm) = expected_damage_against(b, fi, uid, &fe_pri);
        let second_swing_ovf = if raw_swings > 1.0 && a.body_arm > 0 && fe_earm >= (a.body_arm as f32) * 0.75 {
            (raw_swings - 1.0) * p_enemy_hit * fe_earm.min(a.body_arm as f32) * 0.45
        } else {
            0.0
        };
        exp_hp_loss += round_weight * (raw_swings * p_enemy_hit * fe_ehp + second_swing_ovf) * target_share;
        exp_arm_loss += round_weight * raw_swings * p_enemy_hit * fe_earm * target_share;
        peak_hit_hazard = peak_hit_hazard.max(round_weight * target_share * p_enemy_hit * (fe_ehp / hp_rem));
    }

    let danger_frac = exp_hp_loss / hp_rem;
    let eff_hazard = danger_frac.max(peak_hit_hazard * 0.92);
    let p_collapse = (eff_hazard * eff_hazard * (0.85 + 0.75 * eff_hazard)).clamp(0.0, 1.0);

    let mut n_living_allies = 0usize;
    let mut healthy_other_fighters = 0usize;
    for j in 0..b.n_actors {
        let al = &b.actors[j];
        if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.morale != MORALE_FLEEING {
            n_living_allies += 1;
            if j != uid && !al.is_chief() && al.hp_pct() > 0.50 {
                healthy_other_fighters += 1;
            }
        }
    }
    let force_ratio = (n_living_allies as f32) / (n_active_foes.max(1) as f32);
    let surplus_mult = if healthy_other_fighters >= 2 {
        (1.0 + 0.28 * (force_ratio - 1.1).clamp(0.0, 2.5)).min(1.65)
    } else {
        1.0
    };
    let death_value = 88.0 * surplus_mult;
    let attrition_cost = exp_hp_loss * 0.55 + exp_arm_loss * 0.12;
    let exhaust_pen = if !can_strike_now && a.uses_fatigue() && (a.fat_max - a.fat - mv_fat) < pri.fat_cost + 8 {
        exp_hp_loss * 0.45 + p_collapse * 25.0
    } else {
        0.0
    };
    let rescued_this_round = a.rot_rescued_round != 0 && a.rot_rescued_round == b.round;
    let rescue_rev_cost = if rescued_this_round { 26.0 } else { 0.0 };
    let ev_cost = p_collapse * death_value + attrition_cost + exhaust_pen + rescue_rev_cost;
    let net_ev = ev_gain - ev_cost;
    let veto = ev_cost > ev_gain * 1.05
        && (p_collapse >= 0.12 || rescued_this_round)
        && (healthy_other_fighters >= 1 || rescued_this_round);
    ZoCEntryTradeEv { veto, net_ev, ev_gain, ev_cost, exp_hp_loss, p_collapse }
}

/// Pure-EV evaluation of whether an unoccupied elevated `dz == 0` tile `t` is a worthwhile,
/// survivable forward contested crest for shielded frontliner `uid` in Rounds 1-2.
/// Returns `(qualifies_any_contester, qualifies_imminent_contester)`.
pub fn eval_precontact_contested_crest_tile_ev_rs(
    b: &FlatBattleState,
    uid: usize,
    t: i16,
    mv_ap: i16,
    mv_fat: i16,
    foes: &[usize],
) -> (bool, bool) {
    if uid >= b.n_actors || t < 0 || (t as usize) >= b.map.n_tiles {
        return (false, false);
    }
    let a = &b.actors[uid];
    if !a.alive()
        || a.non_combatant()
        || a.tile < 0
        || !a.has_shield()
        || a.is_ranged()
        || a.is_chief()
        || a.is_summon()
        || b.round > 2
        || t == a.tile
    {
        return (false, false);
    }
    let side = a.side;
    let tu = t as usize;
    let cur_lvl = b.map.levels[a.tile as usize] as i32;
    let t_lvl = b.map.levels[tu] as i32;
    if t_lvl <= cur_lvl {
        return (false, false);
    }
    if a.exposed_to_tile_fire() && b.fire_tile_turns[tu] > 0 {
        return (false, false);
    }
    if zoc_count_at(b, t, side) != 0 {
        return (false, false);
    }
    let (anc_t, anc_cnt, _) = super::threat::melee_formation_anchor_tile(b, uid, side);
    let cur_anc_d = if anc_t >= 0 { b.map.tile_dist(a.tile, anc_t) } else { 0 };
    if anc_cnt >= 2 && anc_t >= 0 && b.map.tile_dist(t, anc_t) > 4 && b.map.tile_dist(t, anc_t) > cur_anc_d {
        return (false, false);
    }
    let my_init = a.effective_initiative();
    let mut n_contesters = 0i32;
    let mut has_imminent_contester = false;
    for &fi0 in foes {
        let fe0 = &b.actors[fi0];
        if !fe0.alive()
            || fe0.non_combatant()
            || fe0.tile < 0
            || fe0.morale == MORALE_FLEEING
            || fe0.is_ranged()
        {
            continue;
        }
        if t_lvl <= b.map.levels[fe0.tile as usize] as i32 {
            continue;
        }
        let d_fe0 = b.map.tile_dist(t, fe0.tile);
        if d_fe0 >= b.map.tile_dist(a.tile, fe0.tile) {
            continue;
        }
        let fe0_ap = fe0.ap.max(if b.round == 1 && fe0.wait_spent == 0 { fe0.ap_max } else { fe0.ap });
        let fe0_free = fe0.is_turn_done == 0
            && !fe0.is_stunned()
            && !fe0.is_rooted()
            && zoc_count_at(b, fe0.tile, fe0.side) == 0;
        let in_contest = (2..=3).contains(&d_fe0) || (d_fe0 == 4 && fe0_free && fe0_ap >= 7);
        if !in_contest {
            continue;
        }
        n_contesters += 1;
        let fe0_reach_steps = ((fe0_ap / 2) as i32).clamp(2, 4);
        if fe0_free && (fe0.wait_spent == 0 || fe0.effective_initiative() >= my_init - 2.0) && d_fe0 <= fe0_reach_steps {
            has_imminent_contester = true;
        }
    }
    if n_contesters == 0 {
        return (false, false);
    }

    let (sw_ap, sw_fat) = shieldwall_costs(b, uid);
    let pri = AttackProfile::primary_of(a);
    let ap_left = a.ap - mv_ap;
    let will_sw = (a.skills & SK_SHIELDWALL) != 0
        && (a.effects & EFF_SHIELDWALL) == 0
        && ap_left >= sw_ap
        && a.can_afford_skill_fat(mv_fat + sw_fat);
    let sw_mdef_b: i32 = if will_sw { a.sh_mdef.max(15) as i32 } else { 0 };
    let my_rdef_t: i32 = a.effective_rdef(0) + if will_sw { a.sh_rdef.max(15) as i32 } else { 0 };
    let hp_rem = (a.hp.max(1)) as f32;

    let mut n_other_allies = 0usize;
    let mut n_unacted_allies = 0usize;
    for j in 0..b.n_actors {
        if j == uid {
            continue;
        }
        let al = &b.actors[j];
        if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.morale != MORALE_FLEEING {
            n_other_allies += 1;
            if al.is_turn_done == 0 {
                n_unacted_allies += 1;
            }
        }
    }

    let mut est_rushers = 0i32;
    for &fi in foes {
        let fe = &b.actors[fi];
        if !fe.alive()
            || fe.non_combatant()
            || fe.tile < 0
            || fe.morale == MORALE_FLEEING
            || fe.is_ranged()
            || fe.is_stunned()
            || fe.is_rooted()
            || fe.is_turn_done != 0
            || zoc_count_at(b, fe.tile, fe.side) > 0
        {
            continue;
        }
        let fe_ap = fe.ap.max(if b.round == 1 && fe.wait_spent == 0 { fe.ap_max } else { fe.ap });
        let d_fe = b.map.tile_dist(t, fe.tile);
        if fe_ap >= (((d_fe - 1).max(0)) * 2) as i16 {
            est_rushers += 1;
        }
    }
    let est_surr_pen = if (a.perks & PERK_UNDERDOG) != 0 {
        0
    } else {
        (est_rushers.min(3) - 1).max(0) * 5
    };

    let mut exp_hp_loss = 0.0f32;
    let mut exp_arm_loss = 0.0f32;
    let mut peak_hit_hazard = 0.0f32;
    let mut melee_threats: [(f32, f32, f32, f32); 3] = [(0.0, 0.0, 0.0, 0.0); 3];
    let r_share = if n_other_allies >= 3 { 0.45f32 } else { 0.75f32 };
    for &fi in foes {
        let fe = &b.actors[fi];
        if !fe.alive() || fe.non_combatant() || fe.tile < 0 || fe.morale == MORALE_FLEEING || fe.is_stunned() {
            continue;
        }
        if fe.is_turn_done != 0 && (fe.effective_initiative() <= my_init || n_unacted_allies >= 2) {
            continue;
        }
        let fe_ap = if fe.is_turn_done == 0 {
            fe.ap.max(if b.round == 1 && fe.wait_spent == 0 { fe.ap_max } else { fe.ap })
        } else {
            fe.ap_max
        };
        let fe_pri = AttackProfile::primary_of(fe);
        let fe_lvl = b.map.levels[fe.tile as usize] as i32;
        let d_fe = b.map.tile_dist(t, fe.tile);
        if !fe.is_ranged() {
            if fe.disarm_turns > 0 {
                continue;
            }
            let (_, fe_max_r) = enemy_melee_reach_bounds(fe, &fe_pri);
            let steps_to_rng = (d_fe - fe_max_r).max(0);
            if steps_to_rng > 0 && (fe.is_rooted() || zoc_count_at(b, fe.tile, fe.side) > 0) {
                continue;
            }
            let rem_ap = fe_ap - (steps_to_rng * 2) as i16;
            let raw_swings = if rem_ap >= fe_pri.ap_cost * 2 && fe_pri.ap_cost <= 4 {
                1.55f32
            } else if rem_ap >= fe_pri.ap_cost {
                1.0f32
            } else if fe_ap >= (((d_fe - 1).max(0)) * 2) as i16 {
                0.35f32
            } else {
                0.0f32
            };
            if raw_swings > 0.0 {
                let lvl_shift = ((fe_lvl - t_lvl).clamp(-1, 1) - (fe_lvl - cur_lvl).clamp(-1, 1)) * 10;
                let adj_hc = (calc_hitchance(b, fi, uid, &fe_pri) + lvl_shift + est_surr_pen - sw_mdef_b).clamp(5, 95);
                let p_hit = (adj_hc as f32) * 0.01;
                let (fe_ehp, fe_earm) = expected_damage_against(b, fi, uid, &fe_pri);
                let w = if fe.is_turn_done == 0 { 1.0f32 } else { 0.20f32 };
                let foe_hp = w * raw_swings * p_hit * fe_ehp;
                let foe_arm = w * raw_swings * p_hit * fe_earm;
                let foe_haz = w * p_hit * (fe_ehp / hp_rem);
                let sev = foe_hp + foe_arm * 0.22;
                // Keep only the top 3 melee threats able to physically crowd the crest's forward arc.
                if sev > melee_threats[2].0 {
                    melee_threats[2] = (sev, foe_hp, foe_arm, foe_haz);
                    if melee_threats[2].0 > melee_threats[1].0 {
                        melee_threats.swap(1, 2);
                    }
                    if melee_threats[1].0 > melee_threats[0].0 {
                        melee_threats.swap(0, 1);
                    }
                }
            }
        } else if !is_ranged_ammo_depleted(fe) && zoc_count_at(b, fe.tile, fe.side) == 0 {
            if d_fe <= (fe_pri.max_r as i32) + (fe_lvl - t_lvl).max(0) + 2 {
                let dist_pen = ((d_fe - 2).max(0)) * 2;
                let up_pen = if t_lvl > fe_lvl { 10 } else { 0 };
                let r_hc = (fe.effective_rsk() + fe_pri.hit_bonus - dist_pen - up_pen - my_rdef_t).clamp(5, 95);
                let p_rh = (r_hc as f32) * 0.01;
                let (r_ehp, r_earm) = expected_damage_against(b, fi, uid, &fe_pri);
                let w = (if fe.is_turn_done == 0 { 0.65f32 } else { 0.20f32 }) * r_share;
                exp_hp_loss += w * p_rh * r_ehp;
                exp_arm_loss += w * p_rh * r_earm;
                peak_hit_hazard = peak_hit_hazard.max(w * p_rh * (r_ehp / hp_rem));
            }
        }
    }
    for &(_, foe_hp, foe_arm, foe_haz) in &melee_threats {
        exp_hp_loss += foe_hp;
        exp_arm_loss += foe_arm;
        peak_hit_hazard = peak_hit_hazard.max(foe_haz);
    }

    let danger_frac = exp_hp_loss / hp_rem;
    let eff_hazard = danger_frac.max(peak_hit_hazard * 0.92);
    let p_collapse = (eff_hazard * eff_hazard * (0.85 + 0.75 * eff_hazard)).clamp(0.0, 1.0);
    let exhaust_pen = if a.uses_fatigue() && (a.fat_max - a.fat - mv_fat) < pri.fat_cost + 8 {
        exp_hp_loss * 0.45 + p_collapse * 25.0
    } else {
        0.0
    };
    let ev_cost = p_collapse * 125.0 + exp_hp_loss * 0.55 + exp_arm_loss * 0.12 + exhaust_pen;
    let ev_gain = 34.0 + if will_sw { 10.0 } else { 0.0 } + (n_contesters.min(3) as f32) * 6.0;
    let ok = ev_cost <= ev_gain;
    (ok, ok && has_imminent_contester)
}

/// Side-symmetric pure-EV check for whether an unengaged shielded frontliner can seize a reachable
/// forward contested high-ground crest in Rounds 1-2 (either `dz == 0` pre-contact crest or `dz >= 1`
/// hill-top strictly above all adjacent melee foes), without hard `dz <= 2` or HP%/MDef cutoffs.
pub fn can_seize_imminent_contested_crest_ev_rs(
    b: &FlatBattleState,
    uid: usize,
    foes: &[usize],
    n_active_foes: usize,
    require_imminent_contester: bool,
) -> bool {
    if uid >= b.n_actors || b.round > 2 {
        return false;
    }
    let a = &b.actors[uid];
    if !a.alive()
        || a.non_combatant()
        || a.tile < 0
        || !a.has_shield()
        || a.is_ranged()
        || a.is_chief()
        || a.is_summon()
        || a.is_rooted()
        || a.ap < 3
    {
        return false;
    }
    let side = a.side;
    if zoc_count_at(b, a.tile, side) != 0 {
        return false;
    }
    if (a.effects & (EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE | EFF_INDOMITABLE)) != 0 {
        return false;
    }
    let (anc_t, anc_cnt, _) = super::threat::melee_formation_anchor_tile(b, uid, side);
    let cur_anc_d = if anc_t >= 0 { b.map.tile_dist(a.tile, anc_t) } else { 0 };
    let cur_lvl = b.map.levels[a.tile as usize] as i32;
    let my_init = a.effective_initiative();
    let pri = AttackProfile::primary_of(a);
    let rg = compute_reachable(b, uid, a.ap);

    for ri in 0..rg.n_reach {
        let t = rg.reachable[ri];
        if t == a.tile {
            continue;
        }
        let tu = t as usize;
        let t_lvl = b.map.levels[tu] as i32;
        if t_lvl <= cur_lvl {
            continue;
        }
        if a.exposed_to_tile_fire() && b.fire_tile_turns[tu] > 0 {
            continue;
        }
        if crate::policy::is_allied_active_spearwall_killzone_hex(b, uid, t, foes)
            || crate::policy::is_pre_spearwall_forward_screen_hex(b, uid, t, foes)
        {
            continue;
        }
        if anc_cnt >= 2 && anc_t >= 0 && b.map.tile_dist(t, anc_t) > 4 && b.map.tile_dist(t, anc_t) > cur_anc_d {
            continue;
        }
        let mv_ap = a.net_move_ap(rg.best_ap[tu], rg.best_steps[tu]);
        let mv_fat = a.actor_move_fatigue(rg.best_fat[tu]);
        let ap_left = a.ap - mv_ap;
        let dz = zoc_count_at(b, t, side);
        if dz == 0 {
            let (ok_any, ok_imm) = eval_precontact_contested_crest_tile_ev_rs(b, uid, t, mv_ap, mv_fat, foes);
            if ok_any && (!require_imminent_contester || ok_imm) {
                return true;
            }
        } else {
            let mut n_lower_adj = 0i32;
            let mut any_eq_or_higher_adj = false;
            for d0 in 0..6 {
                let nb = b.map.neighbors[tu][d0];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] as i32 - t_lvl).abs() <= 1 {
                    let eu = b.occ_actor[nb as usize] as usize;
                    let ea = &b.actors[eu];
                    if ea.alive()
                        && !ea.non_combatant()
                        && ea.side != side
                        && ea.morale != MORALE_FLEEING
                        && !ea.is_ranged()
                        && ea.has_zoc()
                    {
                        if t_lvl > b.map.levels[nb as usize] as i32 {
                            n_lower_adj += 1;
                        } else {
                            any_eq_or_higher_adj = true;
                            break;
                        }
                    }
                }
            }
            if n_lower_adj == 0 || any_eq_or_higher_adj {
                continue;
            }
            if require_imminent_contester {
                let imm = foes.iter().any(|&fi0| {
                    let fe0 = &b.actors[fi0];
                    if !fe0.alive() || fe0.non_combatant() || fe0.tile < 0 || fe0.morale == MORALE_FLEEING || fe0.is_ranged() {
                        return false;
                    }
                    let d0 = b.map.tile_dist(t, fe0.tile);
                    d0 == 1
                        || (fe0.is_turn_done == 0
                            && (fe0.wait_spent == 0 || fe0.effective_initiative() >= my_init - 2.0)
                            && d0 <= 4)
                });
                if !imm {
                    continue;
                }
            }
            let (pri_ap_t, pri_fat_t) = pri.cost_after_move(a, rg.best_steps[tu]);
            let can_strike_t = !pri.is_ranged
                && a.disarm_turns == 0
                && ap_left >= pri_ap_t
                && a.can_afford_skill_fat(mv_fat + pri_fat_t)
                && 1 >= pri.min_r
                && 1 <= pri.max_r;
            let tr = eval_zoc_entry_trade_ev_rs(b, uid, t, dz, ap_left, mv_fat, None, can_strike_t, foes, n_active_foes);
            if !tr.veto && tr.net_ev >= 0.0 {
                return true;
            }
        }
    }
    false
}
