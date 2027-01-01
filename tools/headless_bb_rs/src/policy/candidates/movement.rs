//! Movement options and their follow-up attack opportunities.

use super::*;
use crate::policy::frontier_skills::exposure::{harmful_ground, MovementRisk};

#[inline]
fn free_melee_near(b: &FlatBattleState, dest: i16, foe: &FlatActor) -> bool {
    !foe.is_ranged() && foe.morale != MORALE_FLEEING
        && b.map.tile_dist(dest, foe.tile) <= 3
        && zoc_count_at(b, foe.tile, foe.side) == 0
}

#[inline]
fn count_adj_same_side_allies_c(
    b: &FlatBattleState,
    uid: usize,
    side: u8,
    center_tile: i16,
) -> i32 {
    if center_tile < 0 {
        return 0;
    }
    let c_lvl = b.map.levels[center_tile as usize];
    let mut cnt = 0i32;
    for d in 0..6 {
        let nb = b.map.neighbors[center_tile as usize][d];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - c_lvl).abs() <= 1 {
            let au = b.occ_actor[nb as usize] as usize;
            if au != uid && b.actors[au].alive() && !b.actors[au].non_combatant() && b.actors[au].side == side {
                cnt += 1;
            }
        }
    }
    cnt
}

#[inline]
fn is_uphill_enemy_outclassed_c(
    a: &FlatActor,
    pri: &AttackProfile,
    ea: &FlatActor,
    ally_surr_ea: i32,
) -> (bool, i32) {
    let hc_us_up = (a.effective_msk() + pri.hit_bonus + ally_surr_ea * 5 - 10 - ea.effective_mdef(0)).clamp(5, 95);
    let ea_pri = AttackProfile::primary_of(ea);
    let hc_foe_down = (ea.effective_msk() + ea_pri.hit_bonus + 10 - a.effective_mdef(0)).clamp(5, 95);
    let outclassed = (hc_us_up >= 68 && hc_foe_down <= 28) || (hc_us_up - hc_foe_down >= 35);
    (outclassed, hc_foe_down)
}

#[inline]
fn is_easy_uphill_or_descent_kill_c(
    b: &FlatBattleState,
    uid: usize,
    pri: &AttackProfile,
    fi: usize,
    can_strike_fi: bool,
) -> bool {
    let fe = &b.actors[fi];
    fe.hp <= 28
        || fe.hp_pct() <= 0.45
        || fe.is_stunned()
        || fe.disarm_turns > 0
        || (!fe.is_undead()
            && (fe.morale == MORALE_WAVERING
                || fe.morale == MORALE_BREAKING
                || fe.morale == MORALE_FLEEING))
        || (can_strike_fi && expected_damage_against(b, uid, fi, pri).0 * 0.88 >= (fe.hp as f32) * 0.85)
}

fn eval_uphill_melee_zoc_c(
    b: &FlatBattleState,
    uid: usize,
    a: &FlatActor,
    pri: &AttackProfile,
    side: u8,
    t: i16,
    ap_left: i16,
    mv_fat: i16,
    n_active_foes: usize,
    overwhelming_mopup: bool,
    can_strike_adj_pri: bool,
) -> (i32, i32, bool, bool) {
    let tu = t as usize;
    let t_lvl = b.map.levels[tu] as i32;
    let mut dz_uphill_melee = 0i32;
    let mut max_ally_surr_uphill = 0i32;
    let mut kb_self_any = false;
    let mut kb_ally_any = false;
    for d in 0..6 {
        let nb = b.map.neighbors[tu][d];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
            let eu = b.occ_actor[nb as usize] as usize;
            let ea = &b.actors[eu];
            if ea.alive()
                && ea.side != side
                && !ea.is_ranged()
                && (ea.flags & FL_HVT_CASTER) == 0
                && !ea.is_chief()
                && ea.has_zoc()
                && (b.map.levels[nb as usize] as i32 - t_lvl) == 1
            {
                let (kb_ok, kb_self, kb_ally) = crate::policy::eval_shield_uphill_dislodge_and_seize_rs(
                    b,
                    uid,
                    t,
                    ap_left,
                    mv_fat,
                    eu,
                    n_active_foes,
                    overwhelming_mopup,
                );
                if kb_ok && (kb_self || kb_ally) {
                    kb_self_any |= kb_self;
                    kb_ally_any |= kb_ally;
                } else if !is_easy_uphill_or_descent_kill_c(b, uid, pri, eu, can_strike_adj_pri) {
                    let ally_surr_ea = count_adj_same_side_allies_c(b, uid, side, nb);
                    let (outclassed, hc_foe_down) = is_uphill_enemy_outclassed_c(a, pri, ea, ally_surr_ea);
                    if !(outclassed && (can_strike_adj_pri || a.has_shield() || hc_foe_down <= 20)) {
                        dz_uphill_melee += 1;
                        max_ally_surr_uphill = max_ally_surr_uphill.max(ally_surr_ea);
                    }
                }
            }
        }
    }
    (dz_uphill_melee, max_ally_surr_uphill, kb_self_any, kb_ally_any)
}

fn can_hit_any_active_foe_from_c(
    b: &FlatBattleState,
    a: &FlatActor,
    pri: &AttackProfile,
    foes: &[usize],
    n_active_foes: usize,
    t: i16,
    ap_left: i16,
    mv_fat: i16,
    pri_ap_t: i16,
    pri_fat_t: i16,
    can_pri_atk: bool,
) -> bool {
    if !can_pri_atk || ap_left < pri_ap_t || !a.can_afford_skill_fat(mv_fat + pri_fat_t) {
        return false;
    }
    for &fi in foes {
        let fe = &b.actors[fi];
        if (n_active_foes > 0 && fe.morale == MORALE_FLEEING) || fe.tile < 0 {
            continue;
        }
        let d = b.map.tile_dist(t, fe.tile);
        if pri.primary_reaches(&b.map, a, t, fe, d)
            && b.can_pinpoint(a.uid as usize, t, fi) {
            return true;
        }
    }
    false
}

fn is_empty_hill_uphill_trap_c(
    b: &FlatBattleState,
    foes: &[usize],
    t: i16,
    can_hit_after_t: bool,
) -> bool {
    if can_hit_after_t || t < 0 {
        return false;
    }
    let tu = t as usize;
    let t_lvl = b.map.levels[tu] as i32;
    for d in 0..6 {
        let nb = b.map.neighbors[tu][d];
        if nb >= 0
            && b.occ_actor[nb as usize] < 0
            && b.map.static_blocked[nb as usize] == 0
            && (b.map.levels[nb as usize] as i32) == t_lvl + 1
        {
            for &fi in foes {
                let fe = &b.actors[fi];
                if fe.alive()
                    && fe.tile >= 0
                    && fe.morale != MORALE_FLEEING
                    && !fe.is_stunned()
                    && fe.disarm_turns == 0
                    && !fe.is_ranged()
                    && (fe.flags & FL_HVT_CASTER) == 0
                    && !fe.is_chief()
                    && zoc_count_at(b, fe.tile, fe.side) == 0
                    && {
                        let reach_nb = if fe.is_turn_done == 0 && fe.ap >= 7 { 3 } else { 2 };
                        b.map.tile_dist(nb, fe.tile) <= reach_nb
                    }
                    && (b.map.levels[nb as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
                {
                    return true;
                }
            }
        }
    }
    false
}

/// Returns true when standing on `t` leaves an empty adjacent hill `nb` (`t_lvl + 1`) reachable by
/// both `_actor` this turn (without active spearwall killzone/fire) and an unengaged active melee foe.
fn is_ceding_reachable_hill_c(
    b: &FlatBattleState,
    uid: usize,
    a: &FlatActor,
    foes: &[usize],
    rg: &crate::hex::ReachGrid,
    t: i16,
) -> bool {
    if t < 0 {
        return false;
    }
    let tu = t as usize;
    let t_lvl = b.map.levels[tu] as i32;
    let imm_fire = !a.exposed_to_tile_fire();
    for d in 0..6 {
        let nb = b.map.neighbors[tu][d];
        if nb >= 0
            && b.occ_actor[nb as usize] < 0
            && b.map.static_blocked[nb as usize] == 0
            && (b.map.levels[nb as usize] as i32) == t_lvl + 1
            && rg.best_ap[nb as usize] <= a.ap
            && (imm_fire || b.fire_tile_turns[nb as usize] == 0)
            && !crate::policy::is_allied_active_spearwall_killzone_hex(b, uid, nb, foes)
        {
            for &fi in foes {
                let fe = &b.actors[fi];
                if fe.alive()
                    && fe.tile >= 0
                    && fe.morale != MORALE_FLEEING
                    && !fe.is_stunned()
                    && fe.disarm_turns == 0
                    && !fe.is_ranged()
                    && (fe.flags & FL_HVT_CASTER) == 0
                    && !fe.is_chief()
                    && zoc_count_at(b, fe.tile, fe.side) == 0
                {
                    let reach_nb = if fe.is_turn_done == 0 && fe.ap >= 7 { 3 } else { 2 };
                    if b.map.tile_dist(nb, fe.tile) <= reach_nb
                        && (b.map.levels[nb as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
                    {
                        return true;
                    }
                }
            }
        }
    }
    false
}

#[inline]
fn is_valid_descent_focus_c(
    b: &FlatBattleState,
    uid: usize,
    a: &FlatActor,
    pri: &AttackProfile,
    t_lvl: i8,
    fi: usize,
    ally_surr: i32,
    can_strike_fe_pri: bool,
) -> bool {
    let fe = &b.actors[fi];
    if fe.tile < 0 {
        return false;
    }
    let fe_lvl = b.map.levels[fe.tile as usize];
    if fe.is_ranged() || (fe.flags & FL_HVT_CASTER) != 0 || fe.is_chief() {
        return true;
    }
    if fe_lvl <= t_lvl && (ally_surr >= 1 || fe.hp_pct() < 0.65 || fe.body_arm < 45) {
        return true;
    }
    if is_easy_uphill_or_descent_kill_c(b, uid, pri, fi, can_strike_fe_pri) {
        return true;
    }
    if can_strike_fe_pri && (fe_lvl as i32) == (t_lvl as i32) + 1 {
        let (outclassed, _) = is_uphill_enemy_outclassed_c(a, pri, fe, ally_surr);
        if outclassed {
            return true;
        }
    }
    false
}

#[test]
fn ranged_step_tests_destination_not_charge_reach() {
    let mut b = crate::tests_round13::board(serde_json::json!({}), serde_json::json!({"x":11}), serde_json::json!({}));
    let dest = 8 * 20 + 5;
    assert_eq!(b.map.tile_dist(dest, b.actors[1].tile), 3);
    assert!(free_melee_near(&b, dest, &b.actors[1]));
    assert!(!free_melee_near(&b, 7 * 20 + 5, &b.actors[1]));
    b.actors[1].morale = MORALE_FLEEING;
    assert!(!free_melee_near(&b, dest, &b.actors[1]));
}


#[inline(never)]
pub(super) fn add_movement_actions(
    ctx: &CandidateContext<'_>,
    alts: &mut Vec<CandidateAction>,
    pri: AttackProfile,
    arm_breaker_c: bool,
    has_ranged_shot_now: bool,
    sw_ap_c: i16,
    min_foe_d: i32,
) -> Vec<CandidateAction> {
    let CandidateContext {
        b,
        uid,
        a,
        side,
        my_zoc,
        foes,
        n_active_foes,
        n_ranged_foes,
        has_active_heavy_melee_foe,
        all_flee_unreach,
        has_orc_charger_threat,
        engaged_allies_pre,
        ..
    } = *ctx;
    // Return conditional alternatives separately, so existing defenses and
    // holding position remain eligible on otherwise passive player roots.
    let mut flank_strikes = Vec::new();

    let enemy_has_corpse_user = foes.iter().any(|&fi| {
        let e = &b.actors[fi];
        (e.skills & (SK_RAISE_UNDEAD | SK_BGP_RAISE)) != 0
            || (e.tac_abil_mask & TAC_MON_FEAST) != 0
            || e.has_skill_slot(SSID_RAISE_UNDEAD)
            || e.has_skill_slot(SSID_GRUESOME_FEAST)
    });
    let enemy_corpse_threat = |cf: u8| -> bool {
        (cf & CORPSE_PRESENT) != 0
            && (cf & CORPSE_GUARD) == 0
            && ((cf & CORPSE_SELF_RES) != 0 || enemy_has_corpse_user)
    };
    let ally_has_necro = (0..b.n_actors).any(|j| {
        let al = &b.actors[j];
        al.alive()
            && !al.non_combatant()
            && al.side == side
            && al.tile >= 0
            && (al.is_pale_mentor()
                || (al.skills & (SK_RAISE_UNDEAD | SK_BGP_RAISE | SK_CORPSE_EXP | SK_FLESH_REFORGE)) != 0)
    });
    // Pure tie-breaker only: check admission thresholds BEFORE subtracting 1.5!
    let ally_corpse_tiebreak = |cf: u8| -> f32 {
        if ally_has_necro
            && !enemy_corpse_threat(cf)
            && (cf & CORPSE_PRESENT) != 0
            && (cf & (CORPSE_GUARD | CORPSE_SELF_RES)) == 0
        {
            1.5
        } else {
            0.0
        }
    };

    // 9. Tactical Movement Forks (Top-2 distinct tiles each):
    //    (15) Defensive / High-Ground / Cramped-Dodge Escape Cover Tile (NEVER flat-plains drift!)
    //    (16) Offensive Flank-Archer / Safe 2-Tile Polearm Reach / Corpse-Camp Tile
    let standing_in_fire = harmful_ground(b, &a, a.tile);
    let risk = MovementRisk::new(uid, foes);
    let has_active_stance = (a.effects & (EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE)) != 0;
    let active_stance_lock = has_active_stance && !standing_in_fire;
    let has_adj_engaged_front_ally = |tile: i16| -> bool {
        if tile < 0 {
            return false;
        }
        for d0 in 0..6 {
            let nb = b.map.neighbors[tile as usize][d0];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                if au != uid {
                    let al = &b.actors[au];
                    if al.alive()
                        && !al.non_combatant()
                        && al.side == side
                        && !al.is_ranged()
                        && !al.is_chief()
                        && al.morale != MORALE_FLEEING
                        && zoc_count_at(b, al.tile, al.side) > 0
                    {
                        return true;
                    }
                }
            }
        }
        false
    };
    let cur_lvl_top = if a.tile >= 0 { b.map.levels[a.tile as usize] } else { 0 };
    let cur_adj_eng_ally = if a.is_ranged() && !a.is_chief() {
        has_adj_engaged_front_ally(a.tile)
    } else {
        false
    };
    let mut cur_any_m_c = 99i32;
    let mut cur_free_m_c = 99i32;
    if a.is_ranged() && !a.is_chief() && a.tile >= 0 {
        for &fi in foes {
            let fe = &b.actors[fi];
            if fe.tile < 0 || fe.morale == MORALE_FLEEING || fe.is_ranged() {
                continue;
            }
            let dm = b.map.tile_dist(a.tile, fe.tile);
            cur_any_m_c = cur_any_m_c.min(dm);
            if zoc_count_at(b, fe.tile, fe.side) == 0 {
                cur_free_m_c = cur_free_m_c.min(dm);
            }
        }
    }
    let unloaded_rl_ap_c = if a.is_ranged()
        && !a.is_chief()
        && ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0)
        && (a.flags & FL_IS_LOADED) == 0
        && (a.skills & SK_RELOAD) != 0
        && a.ammo > 0
    {
        let is_fa = (a.flags2 & FL2_HAS_FIREARM) != 0;
        let rl_ssid = if is_fa { SSID_RELOAD_HANDGONNE } else { SSID_RELOAD };
        let (rl_ap, rl_fat) = a.slot_ap_fat(rl_ssid, if is_fa { 6 } else { 4 }, 15);
        if !a.is_live_slot_root_unusable(rl_ssid)
            && a.ap >= rl_ap
            && a.can_afford_skill_fat(rl_fat)
        {
            rl_ap
        } else {
            0
        }
    } else {
        0
    };
    let client_rejects_ranged_cov_or_ret = |t: i16, best_ap_t: i16, is_cov: bool, allow_obstructed_bridge: bool| -> bool {
        if side == 0
            && a.is_ranged()
            && !a.is_chief()
            && my_zoc == 0
            && !standing_in_fire
            && a.hp_pct() > 0.50
            && t >= 0
            && b.map.levels[t as usize] <= cur_lvl_top
            && cur_any_m_c >= 3
            && cur_free_m_c > 3
        {
            let starves_rel = unloaded_rl_ap_c > 0
                && (a.ap - (b.map.tile_dist(a.tile, t) as i16) * 2 < unloaded_rl_ap_c
                    || a.ap - best_ap_t < unloaded_rl_ap_c);
            let is_row2_adv = is_cov
                && !starves_rel
                && !cur_adj_eng_ally
                && (has_adj_engaged_front_ally(t) || allow_obstructed_bridge);
            return (has_ranged_shot_now && !is_row2_adv) || starves_rel;
        }
        false
    };
    let screen = crate::policy::frontier_skills::position::role(&a);
    if screen && my_zoc == 0 && !a.is_rooted() && !active_stance_lock && (2..4).contains(&a.ap) {
        let grid = compute_reachable(b, uid, a.ap);
        if let Some(step) = crate::policy::frontier_skills::position::candidate(b, uid, &grid) {
            push_cand_dedup(alts, step);
        }
    }
    if my_zoc == 0 && !a.is_rooted() && !active_stance_lock && a.ap >= 4 {
        let rg = compute_reachable(b, uid, a.ap);
        if a.mount.riding {
            if let Some(tile) = crate::policy::enemy::riders::party_launch(b, uid, &rg) {
                // Reuse the reach grid, keeping immediate attacks as separate alternatives.
                push_cand_dedup(alts, CandidateAction::new(MOVE_ENGAGE_KIND, tile, -1, 108));
            }
        }
        if a.is_solo_flyer() && a.ap >= 8 {
            if let Some(tile) = crate::policy::flight::launch_tile(b, uid, &rg, a.flight.no_melee_turns >= 2) {
                push_cand_dedup(alts, CandidateAction::new(MOVE_ENGAGE_KIND, tile, -1, 108));
            }
        }
        if screen {
            if let Some(step) = crate::policy::frontier_skills::position::candidate(b, uid, &rg) {
                push_cand_dedup(alts, step);
            }
        }
        let cur_lvl = b.map.levels[a.tile as usize];
        let is_dodge_nim = (a.perks & (PERK_DODGE | PERK_NIMBLE)) != 0 && !a.has_shield();
        let mut cur_free_nbs = 0i32;
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                cur_free_nbs += 1;
            }
        }
        let dodge_cramped = is_dodge_nim && cur_free_nbs <= 1;
        let lw_cramped = (a.perks & PERK_LONE_WOLF) != 0 && !b.actor_lone_wolf_valid_pos(uid);
        let mut min_ally_lvl_c = 99i32;
        for j in 0..b.n_actors {
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.tile >= 0 {
                min_ally_lvl_c = min_ally_lvl_c.min(b.map.levels[al.tile as usize] as i32);
            }
        }
        for &fi in foes {
            let fe = &b.actors[fi];
            if fe.tile >= 0 {
                min_ally_lvl_c = min_ally_lvl_c.min(b.map.levels[fe.tile as usize] as i32);
            }
        }
        if min_ally_lvl_c >= 99 { min_ally_lvl_c = 0; }
        let mut n_elev_c = 0usize;
        let mut elev_foe_d_sum_c = 0i32;
        for j in 0..b.n_actors {
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.tile >= 0
                && (b.map.levels[al.tile as usize] as i32) >= min_ally_lvl_c + 1
            {
                n_elev_c += 1;
                let mut ad = 99i32;
                for &fi in foes { ad = ad.min(b.map.tile_dist(al.tile, b.actors[fi].tile)); }
                elev_foe_d_sum_c += ad;
            }
        }
        let mut n_flat_adv_melee_c = 0usize;
        if n_elev_c >= 2 {
            let elev_avg_dc = elev_foe_d_sum_c / (n_elev_c as i32);
            for j in 0..b.n_actors {
                let al = &b.actors[j];
                if al.alive() && !al.non_combatant() && al.side == side
                    && !al.is_summon() && !al.is_chief() && !al.is_ranged() && al.tile >= 0
                    && (b.map.levels[al.tile as usize] as i32) <= min_ally_lvl_c
                {
                    let mut ad = 99i32;
                    for &fi in foes { ad = ad.min(b.map.tile_dist(al.tile, b.actors[fi].tile)); }
                    if ad <= elev_avg_dc - 2 {
                        n_flat_adv_melee_c += 1;
                    }
                }
            }
        }
        let is_unsh_reach2_c = !a.has_shield() && !a.is_ranged() && !a.is_chief() && pri.max_r >= 2;
        let mut n_ranged_allies_c = 0i32;
        let mut n_unengaged_shields_c = 0i32;
        let mut front_ally_melee_d = 99i32;
        let mut n_front1_allies_c = 0usize;
        let mut front1_melee_d_c = 99i32;
        let mut cur_min_melee_f_c = 99i32;
        for &fi in foes {
            let fe = &b.actors[fi];
            if fe.tile >= 0 && !fe.is_ranged() && !(n_active_foes > 0 && fe.morale == MORALE_FLEEING) {
                cur_min_melee_f_c = cur_min_melee_f_c.min(b.map.tile_dist(a.tile, fe.tile));
            }
        }
        for j in 0..b.n_actors {
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.tile >= 0 {
                if al.is_ranged() {
                    n_ranged_allies_c += 1;
                } else if !al.is_chief() {
                    if al.has_shield() && zoc_count_at(b, al.tile, side) == 0 {
                        n_unengaged_shields_c += 1;
                    }
                    let mut ad = 99i32;
                    let mut ad_melee = 99i32;
                    for &fi in foes {
                        let fe = &b.actors[fi];
                        if fe.tile < 0 {
                            continue;
                        }
                        let d_al_f = b.map.tile_dist(al.tile, fe.tile);
                        ad = ad.min(d_al_f);
                        if !fe.is_ranged() && !(n_active_foes > 0 && fe.morale == MORALE_FLEEING) {
                            ad_melee = ad_melee.min(d_al_f);
                        }
                    }
                    front_ally_melee_d = front_ally_melee_d.min(ad);
                    if j != uid && (al.has_shield() || AttackProfile::primary_of(al).max_r <= 1) {
                        n_front1_allies_c += 1;
                        front1_melee_d_c = front1_melee_d_c.min(ad_melee);
                    }
                }
            }
        }
        let rng_threat_c = if (a.is_ranged() && !is_ranged_ammo_depleted(&a))
            || (is_unsh_reach2_c && engaged_allies_pre == 0)
        {
            Some(crate::policy::RangedPinThreatMap::compute(b, uid, foes))
        } else {
            None
        };
        let cur_rng_threat_w = rng_threat_c.as_ref().map_or(0.0, |tm| tm.weighted_penalty(a.tile));
        let mut n_priest_foes_c = 0usize;
        for &fi in foes {
            let fe = &b.actors[fi];
            if fe.tile < 0 {
                continue;
            }
            let df_me = b.map.tile_dist(a.tile, fe.tile);
            if (fe.has_skill_slot(SSID_MIASMA) || fe.has_skill_slot(SSID_HORROR)) && df_me <= 7 {
                n_priest_foes_c += 1;
            }
        }
        let has_ranged_target_from = |tile: i16| -> bool {
            let tl = b.map.levels[tile as usize];
            for &fi in foes {
                let fe = &b.actors[fi];
                let d = b.map.tile_dist(tile, fe.tile);
                let dl = ((tl - b.map.levels[fe.tile as usize]) as i32).max(0);
                if d >= pri.min_r && d <= pri.max_r + dl && has_los_actors(b, uid, tile, fi, fe.tile) {
                    return true;
                }
            }
            false
        };
        let ranged_shot_breakdown = |tile: i16| -> (usize, usize, i32, i32) {
            let tl = b.map.levels[tile as usize];
            let mut clear_cnt = 0usize;
            let mut ally_blk_cnt = 0usize;
            let mut best_clear_d = 99i32;
            let mut best_any_d = 99i32;
            for &fi in foes {
                let fe = &b.actors[fi];
                if n_active_foes > 0 && fe.morale == MORALE_FLEEING {
                    continue;
                }
                let d = b.map.tile_dist(tile, fe.tile);
                let dl = ((tl - b.map.levels[fe.tile as usize]) as i32).max(0);
                if d >= pri.min_r && d <= pri.max_r + dl && has_los_actors(b, uid, tile, fi, fe.tile) {
                    best_any_d = best_any_d.min(d);
                    match find_ranged_cover_blocker_from(b, uid, tile, fi) {
                        None => {
                            clear_cnt += 1;
                            best_clear_d = best_clear_d.min(d);
                        }
                        Some(bu) if b.actors[bu].side == side => {
                            ally_blk_cnt += 1;
                        }
                        Some(_) => {}
                    }
                }
            }
            (clear_cnt, ally_blk_cnt, best_clear_d, best_any_d)
        };
        let min_eng_front_ally_d = |tile: i16| -> i32 {
            if tile < 0 {
                return 99;
            }
            let mut best_d = 99i32;
            for j in 0..b.n_actors {
                if j == uid {
                    continue;
                }
                let al = &b.actors[j];
                if al.alive()
                    && !al.non_combatant()
                    && al.side == side
                    && !al.is_ranged()
                    && !al.is_chief()
                    && al.morale != MORALE_FLEEING
                    && al.tile >= 0
                    && zoc_count_at(b, al.tile, al.side) > 0
                {
                    best_d = best_d.min(b.map.tile_dist(tile, al.tile));
                }
            }
            best_d
        };
        let ranged_tile_safe_row2 = |tile: i16| -> bool {
            if tile < 0 || zoc_count_at(b, tile, side) > 0 || !has_adj_engaged_front_ally(tile) {
                return false;
            }
            if rng_threat_c.as_ref().map_or(false, |tm| tm.any_threat(tile)) {
                return false;
            }
            // True reachability via `RangedPinThreatMap` already accounts for enemy AP, charge, Footwork,
            // and frontline ZoC/body-blocking; only reject direct adjacency (dm <= 1), Line Breaker at 2,
            // or a live 2-tile polearm enemy that can strike over our frontline at dm <= 2.
            for &fi in foes {
                let fe = &b.actors[fi];
                if !fe.is_ranged() && !fe.is_stunned() && fe.morale != MORALE_FLEEING {
                    let dm = b.map.tile_dist(tile, fe.tile);
                    if dm <= 1 {
                        return false;
                    }
                    if dm == 2 && ((fe.flags2 & FL2_HAS_LINE_BREAKER) != 0 || (fe.pri_max_r >= 2 && fe.disarm_turns == 0)) {
                        return false;
                    }
                }
            }
            true
        };
        let (cur_clear_cnt_c, cur_ally_blk_cnt_c, cur_best_clear_dc, cur_best_any_dc) =
            if a.is_ranged() && !a.is_chief() && !is_ranged_ammo_depleted(&a) {
                ranged_shot_breakdown(a.tile)
            } else {
                (0, 0, 99, 99)
            };
        let cur_ranged_best = if cur_clear_cnt_c > 0 {
            (true, cur_best_clear_dc)
        } else {
            (false, cur_best_any_dc)
        };
        let cur_eng_front_d_c = if a.is_ranged() && !a.is_chief() && engaged_allies_pre >= 1 {
            min_eng_front_ally_d(a.tile)
        } else {
            99
        };
        let overwhelming_mopup = is_overwhelming_endgame_mopup(b, side, foes, n_active_foes);
        let uphill_guard_active_c = !a.is_ranged()
            && !a.is_chief()
            && !overwhelming_mopup
            && n_active_foes >= 3
            && (n_ranged_foes as i32) <= n_ranged_allies_c + 1;
        let pri_slot_idx = a.primary_attack_slot_idx();
        let can_pri_atk = (a.skills & (SK_PRIMARY_MELEE | SK_PRIMARY_RANGED)) != 0
            && ((a.flags2 & FL2_LIVE_SKILLS) == 0 || pri_slot_idx.is_some())
            && pri_slot_idx.map_or(true, |si| !a.is_live_slot_idx_root_unusable(si))
            && a.disarm_turns == 0
            && (!pri.is_ranged || has_usable_ammo(&a));
        let is_bannerman_c = (a.flags2 & FL2_HAS_BANNER) != 0 || (a.skills & SK_RALLY) != 0;
        let is_super_tank_c = a.has_shield()
            && a.hp_pct() >= 0.70
            && (a.body_arm + a.head_arm) >= 350
            && (a.effective_mdef(0) >= 30
                || (a.effective_mdef(0) >= 25 && (a.perks & PERK_UNDERDOG) != 0));
        let is_main_shield_tank = a.has_shield()
            && !a.is_ranged()
            && !a.is_chief()
            && (a.effective_mdef(0) >= 24
                || (a.effective_mdef(0) >= 22 && (a.body_arm as i32 + a.head_arm as i32) >= 220))
            && a.hp_pct() >= 0.72;
        let n_unacted_p1_shields_near_c: i32 = if b.round == 1 && a.wait_spent == 0 && my_zoc == 0 && engaged_allies_pre == 0 {
            let mut cnt = 0i32;
            for j in 0..b.n_actors {
                if j == uid { continue; }
                let al = &b.actors[j];
                if al.alive()
                    && !al.non_combatant()
                    && al.side == side
                    && al.has_shield()
                    && !al.is_ranged()
                    && !al.is_chief()
                    && al.is_turn_done == 0
                    && al.wait_spent == 0
                    && al.ap >= 6
                    && !al.is_stunned()
                    && !al.is_rooted()
                    && al.tile >= 0
                    && zoc_count_at(b, al.tile, side) == 0
                    && b.map.tile_dist(a.tile, al.tile) <= 4
                {
                    cnt += 1;
                }
            }
            cnt
        } else {
            0
        };
        let r1_p1_defer_to_shields_c = b.round == 1
            && a.wait_spent == 0
            && !overwhelming_mopup
            && !a.has_shield()
            && !a.is_ranged()
            && !a.is_chief()
            && pri.max_r == 1
            && (a.perks & PERK_LONE_WOLF) == 0
            && my_zoc == 0
            && engaged_allies_pre == 0
            && n_unacted_p1_shields_near_c >= 1;
        // Side-symmetric Enemy Melee Threat Medoid (`press_anchor_tile`) weighted by 2H/elite/heavy-armor threat,
        // anchoring Super-Tanks (`is_super_tank_c`) onto the highest-pressure enemy melee cluster!
        let mut melee_foe_idx: [usize; MAX_ACTORS] = [0; MAX_ACTORS];
        let mut melee_foe_w: [f32; MAX_ACTORS] = [0.0; MAX_ACTORS];
        let mut n_active_melee_foes_c: usize = 0;
        for &fi in foes {
            let fe = &b.actors[fi];
            if fe.alive() && fe.tile >= 0 && !fe.is_ranged() && fe.morale != MORALE_FLEEING {
                let w = 1.0
                    + if fe.is_2h() { 0.8 } else { 0.0 }
                    + if (fe.flags & FL_HVT_ELITE) != 0 { 0.7 } else { 0.0 }
                    + if (fe.body_arm as i32 + fe.head_arm as i32) >= 300 { 0.5 } else { 0.0 };
                melee_foe_idx[n_active_melee_foes_c] = fi;
                melee_foe_w[n_active_melee_foes_c] = w;
                n_active_melee_foes_c += 1;
            }
        }
        let mut press_anchor_tile: i16 = -1;
        if n_active_melee_foes_c >= 2 {
            let mut best_cost = f32::MAX;
            for i in 0..n_active_melee_foes_c {
                let ti_m = b.actors[melee_foe_idx[i]].tile;
                let mut c_sum = 0.0f32;
                for j in 0..n_active_melee_foes_c {
                    let tj_m = b.actors[melee_foe_idx[j]].tile;
                    c_sum += melee_foe_w[j] * (b.map.tile_dist(ti_m, tj_m) as f32);
                }
                // Deterministic tie-break by tile index
                if c_sum < best_cost - 1e-4 || ((c_sum - best_cost).abs() <= 1e-4 && (press_anchor_tile < 0 || ti_m < press_anchor_tile)) {
                    best_cost = c_sum;
                    press_anchor_tile = ti_m;
                }
            }
        } else if n_active_melee_foes_c == 1 {
            press_anchor_tile = b.actors[melee_foe_idx[0]].tile;
        }
        let cur_press_d_c: i32 = if press_anchor_tile >= 0 {
            b.map.tile_dist(a.tile, press_anchor_tile)
        } else {
            99
        };
        let has_unacted_supertank_near_press_c = b.round == 1
            && press_anchor_tile >= 0
            && !is_super_tank_c
            && (a.body_arm as i32 + a.head_arm as i32) < 350
            && (0..b.n_actors).any(|j| {
                if j == uid { return false; }
                let al = &b.actors[j];
                al.alive()
                    && !al.non_combatant()
                    && al.side == side
                    && al.has_shield()
                    && al.is_turn_done == 0
                    && !al.is_stunned()
                    && !al.is_rooted()
                    && al.tile >= 0
                    && al.hp_pct() >= 0.70
                    && (al.body_arm + al.head_arm) >= 350
                    && (al.effective_mdef(0) >= 30 || (al.effective_mdef(0) >= 25 && (al.perks & PERK_UNDERDOG) != 0))
                    && b.map.tile_dist(al.tile, press_anchor_tile) <= 5
            });
        // Forbid unshielded 1-range melee DPS (e.g. 2H Greatsword) from diving solo into an enemy high-ground foot,
        // multi-foe unacted pocket while our shield line is still unengaged, or an isolated midgame backline encirclement pocket.
        let is_unshielded_solo_dive = |t: i16, fi_tgt: usize, dz_t: i32, can_strike_now: bool| -> bool {
            let fe = &b.actors[fi_tgt];
            if overwhelming_mopup
                || a.has_shield()
                || a.is_ranged()
                || a.is_chief()
                || pri.max_r > 1
                || my_zoc > 0
                || (a.perks & PERK_LONE_WOLF) != 0
            {
                return false;
            }
            let one_shot_lethal = can_strike_now
                && (fe.hp <= 25
                    || (fe.body_arm <= 30 && fe.hp_pct() <= 0.40)
                    || can_one_shot_kill_from_tile_rs(b, uid, t, fi_tgt, &pri));
            let t_lvl = b.map.levels[t as usize];
            let mut adj_allies_at_t = 0i32;
            for d0 in 0..6 {
                let nb = b.map.neighbors[t as usize][d0];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if ou != uid {
                        let o = &b.actors[ou];
                        if o.alive()
                            && !o.non_combatant()
                            && o.side == side
                            && (b.map.levels[nb as usize] - t_lvl).abs() <= 1
                        {
                            adj_allies_at_t += 1;
                        }
                    }
                }
            }
            if adj_allies_at_t > 0 {
                return false;
            }
            let mut ally_surr_fe = 0i32;
            if fe.tile >= 0 {
                let fe_lvl = b.map.levels[fe.tile as usize];
                for d0 in 0..6 {
                    let nb = b.map.neighbors[fe.tile as usize][d0];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - fe_lvl).abs() <= 1 {
                        let ou = b.occ_actor[nb as usize] as usize;
                        if ou != uid && b.actors[ou].alive() && !b.actors[ou].non_combatant() && b.actors[ou].side == side {
                            ally_surr_fe += 1;
                        }
                    }
                }
            }
            let mut max_adj_foe_lvl = t_lvl;
            let mut unacted_reach_at_t = 0i32;
            let mut reach2_at_t = 0i32;
            let mut free_step1_melee_at_t = 0i32;
            for &fi2 in foes {
                let e2 = &b.actors[fi2];
                if !e2.alive() || e2.tile < 0 || e2.morale == MORALE_FLEEING || e2.is_stunned() {
                    continue;
                }
                let d2 = b.map.tile_dist(t, e2.tile);
                let dl2 = (b.map.levels[e2.tile as usize] - t_lvl).abs();
                if d2 == 1 {
                    max_adj_foe_lvl = max_adj_foe_lvl.max(b.map.levels[e2.tile as usize]);
                } else if d2 == 2 && !e2.is_ranged() && e2.disarm_turns == 0 {
                    if (e2.pri_max_r >= 2 || (e2.skills & (SK_HOOK | SK_REPEL)) != 0) && dl2 <= 1 {
                        reach2_at_t += 1;
                    } else if zoc_count_at(b, e2.tile, e2.side) == 0 {
                        free_step1_melee_at_t += 1;
                    }
                }
                if e2.is_turn_done == 0 && !e2.is_ranged() {
                    let reach_lim = if e2.pri_max_r >= 2 { 3 } else { 2 };
                    if d2 <= reach_lim {
                        unacted_reach_at_t += 1;
                    }
                }
            }
            let atk_at_t = dz_t + reach2_at_t;
            if one_shot_lethal {
                let post_atk = (atk_at_t - if fe.is_ranged() { 0 } else { 1 }).max(0);
                let has_bsk_rdy = (a.perks & PERK_BERSERK) != 0 && a.berserk_spent == 0;
                if post_atk <= 1 || (has_bsk_rdy && post_atk <= 2 && dz_t <= 2) {
                    return false;
                }
            }
            // Midgame anti-encirclement guard: never dive solo (0 adjacent allies) into an enemy backline pocket
            // next to an enemy Crossbowman/Archer covered by >=2 melee/polearms/flankers, or walk into >=2 attackers with 0 swings left.
            if fe.is_ranged() && (atk_at_t >= 2 || (atk_at_t >= 1 && atk_at_t + free_step1_melee_at_t >= 2)) {
                return true;
            }
            if !can_strike_now && atk_at_t >= 2 {
                return true;
            }
            // Pre-shield R1 protrusion guard for low-MDef unshielded melee while >=2 shield allies remain unengaged.
            if b.round == 1
                && engaged_allies_pre == 0
                && n_unengaged_shields_c >= 2
                && a.effective_mdef(0) < 22
                && adj_allies_at_t == 0
                && unacted_reach_at_t >= 2
                && !one_shot_lethal
            {
                return true;
            }
            if n_unengaged_shields_c < 1 {
                return false;
            }
            let is_low_ground_pocket = max_adj_foe_lvl > t_lvl;
            if can_strike_now && ally_surr_fe >= 1 && dz_t <= 1 && !is_low_ground_pocket && unacted_reach_at_t <= 1 {
                return false;
            }
            if engaged_allies_pre == 0 {
                is_low_ground_pocket || dz_t >= 2 || unacted_reach_at_t >= 2
            } else if b.round <= 3 && n_unengaged_shields_c >= 2 {
                is_low_ground_pocket && unacted_reach_at_t >= 2
            } else {
                false
            }
        };
        let holding_hg_c = !overwhelming_mopup
            && side == 0 && b.round <= 6
            && engaged_allies_pre == 0
            && n_ranged_foes <= n_ranged_allies_c
            && n_priest_foes_c == 0
            && !has_orc_charger_threat
            && n_elev_c >= 2
            && n_flat_adv_melee_c < 2;
        // Bannerman Pre-Rally Approach (`move_cover`, kind=15): offer stepping closer to distressed allies before Rally.
        if (a.skills & SK_RALLY) != 0 {
            let (ral_ap_c, ral_fat_c) = a.slot_ap_fat(SSID_RALLY, 5, 25);
            let (_, ral_rng_c) = a.slot_range(SSID_RALLY, 0, 4);
            if let Some((rt, _, _, _)) = best_pre_rally_step_tile(b, uid, ral_ap_c, ral_fat_c, ral_rng_c) {
                if rt == a.tile
                    || (!crate::policy::is_allied_active_spearwall_killzone_hex(b, uid, rt, foes)
                        && !crate::policy::is_pre_spearwall_forward_screen_hex(b, uid, rt, foes))
                {
                    push_cand_dedup(alts, CandidateAction { kind: 15, slot_idx: -1, dest_tile: rt, target_uid: -1, prio_q: 94 });
                }
            }
        }
        // Gen 86.3: Precompute melee-pack follow anchor for Pale Mentor (`is_chief`) when squad is advancing off the ridge.
        let mut chief_pack_tile: i16 = -1;
        let mut chief_cur_pack_d = 0i32;
        let mut chief_front_melee_d = 99i32;
        if a.is_chief() && !holding_hg_c && min_foe_d > 5 {
            let mut all_m: Vec<i16> = Vec::new();
            let mut adv_m: Vec<i16> = Vec::new();
            for j in 0..b.n_actors {
                if j == uid { continue; }
                let al = &b.actors[j];
                if al.alive() && !al.non_combatant() && al.side == side
                    && !al.is_summon() && !al.is_chief() && !al.is_ranged() && al.tile >= 0
                {
                    let mut ad = 99i32;
                    for &fi in foes { ad = ad.min(b.map.tile_dist(al.tile, b.actors[fi].tile)); }
                    chief_front_melee_d = chief_front_melee_d.min(ad);
                    all_m.push(al.tile);
                    if b.map.tile_dist(a.tile, al.tile) >= 3 && ad <= min_foe_d - 2 {
                        adv_m.push(al.tile);
                    }
                }
            }
            let pack = if adv_m.len() >= 2 { &adv_m } else { &all_m };
            if !pack.is_empty() && chief_front_melee_d < 99 && min_foe_d >= chief_front_melee_d + 2 {
                let mut sx = 0.0f32;
                let mut sy = 0.0f32;
                for &pt in pack {
                    sx += b.map.pos_x[pt as usize] as f32;
                    sy += b.map.pos_y[pt as usize] as f32;
                }
                let cx = sx / (pack.len() as f32);
                let cy = sy / (pack.len() as f32);
                let mut best_sq = 1e9f32;
                for &pt in pack {
                    let dx = b.map.pos_x[pt as usize] as f32 - cx;
                    let dy = b.map.pos_y[pt as usize] as f32 - cy;
                    let d2 = dx * dx + dy * dy;
                    if d2 < best_sq {
                        best_sq = d2;
                        chief_pack_tile = pt;
                    }
                }
                if chief_pack_tile >= 0 {
                    chief_cur_pack_d = b.map.tile_dist(a.tile, chief_pack_tile);
                }
            }
        }
        let (anc_tile_c, anc_cnt_c, min_backline_foe_d_c) = melee_formation_anchor_tile(b, uid, side);
        let cur_anc_d_c = if anc_tile_c >= 0 { b.map.tile_dist(a.tile, anc_tile_c) } else { 0 };
        // B1: Keep heavy high-MDef super-tanks free to pin flanks, while forbidding non-super-tank / injured
        // shieldbearers from making isolated R1-R2 pre-contact dives into >= 3 enemy ZoC far from the squad anchor.
        let is_reckless_shield_dive = |t: i16, fe: &FlatActor, dz_t: i32, can_strike_now: bool| -> bool {
            if overwhelming_mopup
                || !a.has_shield()
                || is_super_tank_c
                || a.is_ranged()
                || a.is_chief()
                || my_zoc > 0
                || b.round > 2
                || engaged_allies_pre > 0
                || dz_t < 3
            {
                return false;
            }
            if can_strike_now && (fe.hp <= 25 || (fe.body_arm <= 30 && fe.hp_pct() <= 0.40)) {
                return false;
            }
            if anc_cnt_c < 2 || anc_tile_c < 0 || b.map.tile_dist(t, anc_tile_c) <= 4 {
                return false;
            }
            for j in 0..b.n_actors {
                if j == uid {
                    continue;
                }
                let al = &b.actors[j];
                if al.alive()
                    && !al.non_combatant()
                    && al.side == side
                    && !al.is_summon()
                    && al.tile >= 0
                    && b.map.tile_dist(t, al.tile) <= 2
                {
                    return false;
                }
            }
            true
        };
        let mut n_non_summon_allies_c = 0usize;
        for j in 0..b.n_actors {
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.tile >= 0 {
                n_non_summon_allies_c += 1;
            }
        }
        let non_lw_melee_c = !a.is_ranged() && !a.is_chief() && (a.perks & PERK_LONE_WOLF) == 0;
        let is_banner_or_insp_c = (is_bannerman_c || a.has_inspiring_presence_active()) && !a.is_chief() && !a.is_ranged();
        // Proactive safe Bannerman Row-2 centering & Reforged `perk.inspiring_presence` (+3 AP) aura evaluation:
        // counts all 6 adjacent qualifying same-faction allies (including Row-2 ranged/polearm allies next to engaged
        // frontliners, excluding allies already covered by another active inspirer) plus 4-hex Resolve aura & anchor cohesion.
        let eval_banner_aura = |tile: i16| -> crate::policy::BannerAuraEval {
            crate::policy::eval_banner_aura_tile_rs(b, uid, tile, foes, n_active_foes, anc_tile_c, anc_cnt_c)
        };
        let cur_ban_c = if is_banner_or_insp_c {
            eval_banner_aura(a.tile)
        } else {
            crate::policy::BannerAuraEval::default()
        };
        let cur_banner_sc = cur_ban_c.score;
        let banner_cur_exposed_c = is_banner_or_insp_c
            && (standing_in_fire
                || my_zoc > 0
                || {
                    let (u2_cur, _) = reach2_tile_turn_exposure(b, uid, a.tile, foes);
                    u2_cur > 0
                }
                || enemy_aoe_reach2_exposure_penalty(b, uid, a.tile, foes) > 0.0);
        let can_stand_strike_active_c = !pri.is_ranged
            && can_pri_atk
            && n_active_foes > 0
            && a.ap >= pri.ap_cost
            && a.can_afford_skill_fat(pri.fat_cost)
            && foes.iter().any(|&fi_s| {
                let fe_s = &b.actors[fi_s];
                fe_s.morale != MORALE_FLEEING
                    && {
                        let ds = b.map.tile_dist(a.tile, fe_s.tile);
                        ds >= pri.min_r
                            && ds <= pri.max_r
                            && (cur_lvl - b.map.levels[fe_s.tile as usize]).abs() <= 1
                            && !riposte_counter_risk_rs(b, uid, fi_s, a.tile, &pri).0
                    }
            });
        // B3: Precompute open-flank active enemies & direct-melee reachability so blocked rear 1-range melee
        // units (e.g. second-row shieldbearers stuck behind the frontline) get explicit wrap-around advance candidates.
        let mut open_foe_tiles_c: Vec<i16> = Vec::new();
        let mut cur_open_ed_c = 99i32;
        let mut can_reach_direct_melee_c = false;
        let check_wraparound_c = (engaged_allies_pre >= 1 || b.round >= 2)
            && !all_flee_unreach
            && !a.is_ranged()
            && !a.is_chief()
            && !is_bannerman_c
            && pri.max_r <= 1
            && my_zoc == 0
            && !holding_hg_c;
        if check_wraparound_c {
            for &fi in foes {
                let fe = &b.actors[fi];
                if !fe.alive() || fe.tile < 0 || (n_active_foes > 0 && fe.morale == MORALE_FLEEING) {
                    continue;
                }
                let feu = fe.tile as usize;
                let fe_lvl = b.map.levels[feu];
                let mut has_open_nb = false;
                for d0 in 0..6 {
                    let nb = b.map.neighbors[feu][d0];
                    if nb >= 0
                        && b.occ_actor[nb as usize] < 0
                        && b.map.static_blocked[nb as usize] == 0
                        && (b.map.levels[nb as usize] - fe_lvl).abs() <= 1
                    {
                        has_open_nb = true;
                        break;
                    }
                }
                if has_open_nb {
                    open_foe_tiles_c.push(fe.tile);
                    cur_open_ed_c = cur_open_ed_c.min(b.map.tile_dist(a.tile, fe.tile));
                }
            }
            if !open_foe_tiles_c.is_empty() {
                'chk_dir_m: for ri in 0..rg.n_reach {
                    let t = rg.reachable[ri];
                    if t == a.tile {
                        continue;
                    }
                    let tu_chk = t as usize;
                    let tl = b.map.levels[tu_chk];
                    let ap_l_chk = a.ap - a.net_move_ap(rg.best_ap[tu_chk], rg.best_steps[tu_chk]);
                    let (pri_ap_chk, pri_fat_chk) = pri.cost_after_move(&a, rg.best_steps[tu_chk]);
                    let can_strike_chk = can_pri_atk
                        && ap_l_chk >= pri_ap_chk
                        && a.can_afford_skill_fat(a.actor_move_fatigue(rg.best_fat[tu_chk]) + pri_fat_chk);
                    let dz_chk = zoc_count_at(b, t, side);
                    let pruned_unsh_0atk_chk = !overwhelming_mopup
                        && !a.has_shield()
                        && !a.is_ranged()
                        && !a.is_chief()
                        && pri.max_r == 1
                        && (a.perks & PERK_LONE_WOLF) == 0
                        && my_zoc == 0
                        && !can_strike_chk
                        && dz_chk >= 1
                        && (dz_chk >= 2 || tl < cur_lvl || (b.round <= 2 && pri_ap_chk >= 6));
                    if pruned_unsh_0atk_chk {
                        continue;
                    }
                    for &fi in foes {
                        let fe = &b.actors[fi];
                        if !fe.alive() || fe.tile < 0 || (n_active_foes > 0 && fe.morale == MORALE_FLEEING) {
                            continue;
                        }
                        if b.map.tile_dist(t, fe.tile) == 1 && (tl - b.map.levels[fe.tile as usize]).abs() <= 1 {
                            can_reach_direct_melee_c = true;
                            break 'chk_dir_m;
                        }
                    }
                }
            }
        }
        let need_wraparound_c = check_wraparound_c && !can_reach_direct_melee_c && cur_open_ed_c < 99;
        let any_direct_row2_reachable_c = if a.is_ranged()
            && !a.is_chief()
            && !is_ranged_ammo_depleted(&a)
            && engaged_allies_pre >= 1
            && !cur_adj_eng_ally
        {
            let rl_ap_chk = if (a.flags & FL_IS_XBOW) != 0 && (a.skills & SK_RELOAD) != 0 && a.ammo > 0 {
                a.bolt_reload_cost().0
            } else {
                0
            };
            (0..rg.n_reach).any(|ri2| {
                let t2 = rg.reachable[ri2];
                if t2 == a.tile || b.is_root_turn_prev_tile(uid, t2) {
                    return false;
                }
                let ap_l2 = a.ap - a.net_move_ap(rg.best_ap[t2 as usize], rg.best_steps[t2 as usize]);
                let ap_ok2 = if (a.flags & FL_IS_XBOW) != 0 && (a.skills & SK_RELOAD) != 0 && a.ammo > 0 {
                    if (a.flags & FL_IS_LOADED) != 0 {
                        if cur_ranged_best.0 && a.ap >= pri.ap_cost + rl_ap_chk {
                            ap_l2 >= pri.ap_cost + rl_ap_chk
                        } else {
                            ap_l2 >= pri.ap_cost
                        }
                    } else {
                        ap_l2 >= rl_ap_chk
                    }
                } else {
                    !has_ranged_shot_now || ap_l2 >= pri.ap_cost
                };
                ap_ok2 && ranged_tile_safe_row2(t2) && has_ranged_target_from(t2)
            })
        } else {
            false
        };
        let exempt_hg_lock_engaged = engaged_allies_pre >= 1
            && min_foe_d > pri.max_r
            && !a.is_ranged()
            && !a.is_chief();
        let mut cov_items: Vec<(f32, i16, i16)> = Vec::new();
        let mut flk_items: Vec<(f32, i16)> = Vec::new();
        for ri in 0..rg.n_reach {
            let t = rg.reachable[ri];
            if b.is_root_turn_prev_tile(uid, t) {
                continue;
            }
            if t != a.tile
                && (crate::policy::is_allied_active_spearwall_killzone_hex(b, uid, t, foes)
                    || crate::policy::is_pre_spearwall_forward_screen_hex(b, uid, t, foes))
            {
                continue;
            }
            let tu = t as usize;
            let ap_left = a.ap - a.net_move_ap(rg.best_ap[tu], rg.best_steps[tu]);
            let dz = zoc_count_at(b, t, side);
            let lvl_gain = (b.map.levels[tu] - cur_lvl) as f32;
            // Proactive safe (`dz == 0`) Bannerman aura & Inspiring Presence centering candidate (`move_cover`, kind=15)
            if is_banner_or_insp_c
                && dz == 0
                && t != a.tile
                && !(holding_hg_c && (b.map.levels[tu] as i32) <= min_ally_lvl_c)
            {
                let mut ban_t_min_f = 99i32;
                for &fi in foes {
                    if n_active_foes > 0 && b.actors[fi].morale == MORALE_FLEEING {
                        continue;
                    }
                    ban_t_min_f = ban_t_min_f.min(b.map.tile_dist(t, b.actors[fi].tile));
                }
                let ban_rear_camp = (!banner_cur_exposed_c && ban_t_min_f > min_foe_d.max(pri.max_r))
                    || (engaged_allies_pre >= 1 && ban_t_min_f > min_foe_d.max(pri.max_r))
                    || (b.round == 1 && front1_melee_d_c < 99 && ban_t_min_f > front1_melee_d_c + 2);
                let low_ap_exposed = a.ap < pri.ap_cost
                    && ({
                        let (u2_bc, p2_bc) = reach2_tile_turn_exposure(b, uid, t, foes);
                        u2_bc + p2_bc > 0
                    } || enemy_aoe_reach2_exposure_penalty(b, uid, t, foes) > 0.0);
                if !ban_rear_camp && !low_ap_exposed {
                    let t_ban = eval_banner_aura(t);
                    let r1_p1_premature_drift = b.round == 1
                        && a.wait_spent == 0
                        && engaged_allies_pre == 0
                        && !banner_cur_exposed_c
                        && t_ban.inspired_allies <= cur_ban_c.inspired_allies;
                    let ban_gain = t_ban.score - cur_banner_sc;
                    if !r1_p1_premature_drift && ban_gain > 2.0 {
                        let landing_pen_b = risk.cost(b, t, 18.0);
                        let ban_cand_sc = 18.0 + ban_gain * 3.5 + lvl_gain * 3.0 - (rg.best_ap[tu] as f32) * 0.4 - landing_pen_b;
                        if ban_cand_sc > 16.0 {
                            let ban_prio_ov: i16 = if (a.ap < pri.ap_cost || engaged_allies_pre >= 1)
                                && t_ban.inspired_allies > cur_ban_c.inspired_allies
                            {
                                91
                            } else {
                                0
                            };
                            cov_items.push((ban_cand_sc - ally_corpse_tiebreak(b.corpse_tile[tu]), t, ban_prio_ov));
                        }
                    }
                }
            }
            // Gen 86.3: Safe Mentor squad-cohesion follow candidate (`move_cover`, kind=15) when squad advances ahead of Mentor!
            if a.is_chief() && !holding_hg_c && dz == 0 && chief_pack_tile >= 0
                && chief_cur_pack_d >= 3 && min_foe_d >= chief_front_melee_d + 2 && t != a.tile
            {
                let nd_pack = b.map.tile_dist(t, chief_pack_tile);
                if nd_pack <= chief_cur_pack_d - 2 && nd_pack >= 1 {
                    let mut nm = 99i32;
                    for &fi in foes { nm = nm.min(b.map.tile_dist(t, b.actors[fi].tile)); }
                    if nm >= 5.max(chief_front_melee_d + 1) {
                        let follow_sc = ((chief_cur_pack_d - nd_pack) as f32) * 16.0
                            + if nd_pack >= 2 { 4.0 } else { 0.0 }
                            + (b.map.levels[tu] as f32) * 2.0
                            - (rg.best_ap[tu] as f32) * 0.4;
                        cov_items.push((follow_sc - ally_corpse_tiebreak(b.corpse_tile[tu]), t, 0));
                    }
                }
            }
            // Proactive safe Row-2 shooting-over-shoulder advance (`move_cover`, kind=15) for ranged units:
            // Stepping directly behind an engaged friendly melee brother (`dist == 1`) exempts adjacent-ally cover
            // in Battle Brothers and reduces ranged distance penalty while staying out of enemy reach.
            if a.is_ranged()
                && !a.is_chief()
                && !is_ranged_ammo_depleted(&a)
                && engaged_allies_pre >= 1
                && !cur_adj_eng_ally
                && t != a.tile
                && !(holding_hg_c && (b.map.levels[tu] as i32) < (cur_lvl as i32))
                && !client_rejects_ranged_cov_or_ret(t, rg.best_ap[tu], true, false)
                && ranged_tile_safe_row2(t)
                && has_ranged_target_from(t)
            {
                let xbow_row2_ap_ok = if (a.flags & FL_IS_XBOW) != 0 && (a.skills & SK_RELOAD) != 0 && a.ammo > 0 {
                    let (rl_ap_r2, _) = a.bolt_reload_cost();
                    if (a.flags & FL_IS_LOADED) != 0 {
                        // Preserve 4-AP same-turn Reload whenever an unobstructed shot already exists;
                        // only spend >2 AP sacrificing same-turn Reload when all current shots are obstructed or out of range!
                        if cur_ranged_best.0 && a.ap >= pri.ap_cost + rl_ap_r2 {
                            ap_left >= pri.ap_cost + rl_ap_r2
                        } else {
                            ap_left >= pri.ap_cost
                        }
                    } else {
                        ap_left >= rl_ap_r2
                    }
                } else {
                    !has_ranged_shot_now || ap_left >= pri.ap_cost
                };
                if xbow_row2_ap_ok {
                    let (dst_cc, dst_ab, dst_bcd, dst_bad) = ranged_shot_breakdown(t);
                    let dst_r2_best = if dst_cc > 0 { (true, dst_bcd) } else { (false, dst_bad) };
                    let clears_cov = (!cur_ranged_best.0 && dst_r2_best.0)
                        || (cur_ally_blk_cnt_c > 0 && (dst_cc > cur_clear_cnt_c || dst_ab < cur_ally_blk_cnt_c));
                    let dist_gain = (cur_ranged_best.1 - dst_r2_best.1).clamp(0, 4);
                    if clears_cov || dist_gain >= 1 || !has_ranged_shot_now {
                        let landing_pen_r2 = risk.cost(b, t, 24.0);
                        let row2_sc = 32.0
                            + if clears_cov { 30.0 } else { 0.0 }
                            + (dist_gain as f32) * 7.5
                            + lvl_gain.max(0.0) * 8.0
                            - landing_pen_r2
                            - (rg.best_ap[tu] as f32) * 0.5;
                        if row2_sc > 12.0 {
                            cov_items.push((row2_sc - ally_corpse_tiebreak(b.corpse_tile[tu]), t, 0));
                        }
                    }
                }
            } else if a.is_ranged()
                && !a.is_chief()
                && !is_ranged_ammo_depleted(&a)
                && engaged_allies_pre >= 1
                && !cur_adj_eng_ally
                && !any_direct_row2_reachable_c
                && cur_eng_front_d_c >= 3
                && dz == 0
                && t != a.tile
                && !client_rejects_ranged_cov_or_ret(t, rg.best_ap[tu], true, cur_clear_cnt_c == 0)
                && (cur_clear_cnt_c == 0 || !has_ranged_shot_now || cur_ranged_best.1 >= 5)
                && !rng_threat_c.as_ref().map_or(false, |tm| tm.any_threat(t))
                && (!a.exposed_to_tile_fire() || b.fire_tile_turns[tu] == 0)
            {
                // Multi-turn Row-2 approach bridge off distant rear hills (`>= 3` hexes behind engaged allies):
                // when direct adjacency to an engaged ally is beyond 1-turn move budget, step safely forward
                // behind our frontline toward Row-2 instead of staying camped on a rear hill shooting through teammates.
                let dst_eng_d = min_eng_front_ally_d(t);
                if dst_eng_d < cur_eng_front_d_c {
                    let mut safe_app = true;
                    let mut t_min_m = 99i32;
                    for &fi in foes {
                        let fe = &b.actors[fi];
                        if !fe.is_ranged() && !fe.is_stunned() && fe.morale != MORALE_FLEEING {
                            let dm = b.map.tile_dist(t, fe.tile);
                            t_min_m = t_min_m.min(dm);
                            if dm <= 2 {
                                safe_app = false;
                                break;
                            }
                        }
                    }
                    if safe_app && (front_ally_melee_d >= 99 || t_min_m > front_ally_melee_d) {
                        let app_ap_ok = if ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0)
                            && (a.flags & FL_IS_LOADED) == 0
                            && (a.skills & SK_RELOAD) != 0
                            && a.ammo > 0
                        {
                            let is_fa_app = (a.flags2 & FL2_HAS_FIREARM) != 0;
                            let (rl_ap_app, _) = a.slot_ap_fat(
                                if is_fa_app { SSID_RELOAD_HANDGONNE } else { SSID_RELOAD },
                                if is_fa_app { 6 } else { 4 },
                                15,
                            );
                            ap_left >= rl_ap_app
                        } else if has_ranged_shot_now && cur_clear_cnt_c > 0 {
                            ap_left >= pri.ap_cost && has_ranged_target_from(t)
                        } else if has_ranged_shot_now {
                            (ap_left >= pri.ap_cost && has_ranged_target_from(t)) || cur_eng_front_d_c >= 4
                        } else {
                            true
                        };
                        if app_ap_ok {
                            let (dst_cc_a, _, _, _) = ranged_shot_breakdown(t);
                            let app_sc = 22.0
                                + ((cur_eng_front_d_c - dst_eng_d) as f32) * 10.0
                                + if cur_clear_cnt_c == 0 && dst_cc_a > 0 { 18.0 } else { 0.0 }
                                + if !has_ranged_shot_now && has_ranged_target_from(t) { 16.0 } else { 0.0 }
                                + lvl_gain.max(0.0) * 4.0
                                - (rg.best_ap[tu] as f32) * 0.5;
                            if app_sc > 14.0 {
                                cov_items.push((app_sc - ally_corpse_tiebreak(b.corpse_tile[tu]), t, 0));
                            }
                        }
                    }
                }
            }
            // Defensive / high-ground / out-of-bow-box / cramped-Dodge / crowded Lone Wolf spacing escape ONLY (zero flat-plains drift!)
            // Also enforce High-Ground Line Lock (`holding_hg_c`), melee formation cohesion cap, and forbid armed ranged drift into dead zones!
            let armed_ranged_safe = a.is_ranged()
                && !is_ranged_ammo_depleted(&a)
                && cur_rng_threat_w <= 0.0;
            let xbow_cov_reload_ok = if armed_ranged_safe
                && (a.flags & FL_IS_XBOW) != 0
                && (a.skills & SK_RELOAD) != 0
                && a.ammo > 0
            {
                let (rl_ap_mc, _) = a.bolt_reload_cost();
                if (a.flags & FL_IS_LOADED) != 0 {
                    !(has_ranged_shot_now && a.ap >= pri.ap_cost + rl_ap_mc && b.map.levels[tu] <= cur_lvl && ap_left < pri.ap_cost + rl_ap_mc)
                } else {
                    !(a.ap >= rl_ap_mc && ap_left < rl_ap_mc)
                }
            } else {
                true
            };
            let t_lvl_cov = b.map.levels[tu];
            let is_precontact_contested_crest = a.has_shield()
                && !a.is_ranged()
                && !a.is_chief()
                && !a.is_summon()
                && b.round <= 2
                && my_zoc == 0
                && dz == 0
                && t_lvl_cov > cur_lvl
                && crate::policy::eval_precontact_contested_crest_tile_ev_rs(
                    b,
                    uid,
                    t,
                    rg.best_ap[tu],
                    a.actor_move_fatigue(rg.best_fat[tu]),
                    foes,
                ).0;
            if dz == 0
                && (!(holding_hg_c && (t_lvl_cov as i32) <= min_ally_lvl_c) || is_precontact_contested_crest)
                && (n_ranged_foes >= 2 || a.is_ranged() || lvl_gain >= 1.0 || dodge_cramped || lw_cramped)
                && (!has_ranged_shot_now || ap_left >= pri.ap_cost)
                && xbow_cov_reload_ok
                && !client_rejects_ranged_cov_or_ret(t, rg.best_ap[tu], true, false)
                && (!(armed_ranged_safe && has_ranged_shot_now) || has_ranged_target_from(t))
            {
                let mut nr = 99;
                let mut t_min_f = 99i32;
                let mut t_min_melee_f = 99i32;
                for &fi in foes {
                    if n_active_foes > 0 && b.actors[fi].morale == MORALE_FLEEING {
                        continue;
                    }
                    let df = b.map.tile_dist(t, b.actors[fi].tile);
                    t_min_f = t_min_f.min(df);
                    if b.actors[fi].is_ranged() {
                        nr = nr.min(df);
                    } else {
                        t_min_melee_f = t_min_melee_f.min(df);
                    }
                }
                let mut cov_cohesion_ok = true;
                let mut cov_coh_pen = 0.0f32;
                if !is_precontact_contested_crest {
                if uphill_guard_active_c && !standing_in_fire {
                    let (pri_ap_cov, pri_fat_cov) = pri.cost_after_move(&a, rg.best_steps[tu]);
                    let can_hit_cov = can_hit_any_active_foe_from_c(
                        b, &a, &pri, foes, n_active_foes, t, ap_left, a.actor_move_fatigue(rg.best_fat[tu]), pri_ap_cov, pri_fat_cov, can_pri_atk,
                    );
                    if is_empty_hill_uphill_trap_c(b, foes, t, can_hit_cov) {
                        cov_cohesion_ok = false;
                    }
                }
                if cov_cohesion_ok
                    && (is_bannerman_c || is_unsh_reach2_c)
                    && !a.is_ranged()
                    && !a.is_chief()
                    && ((engaged_allies_pre >= 1 && t_min_f > min_foe_d)
                        || (b.round == 1 && front1_melee_d_c < 99 && t_min_f > front1_melee_d_c + 2))
                {
                    cov_cohesion_ok = false;
                }
                if cov_cohesion_ok && is_banner_or_insp_c && !banner_cur_exposed_c {
                    if t_min_f > min_foe_d.max(pri.max_r)
                        || (b.round == 1 && a.wait_spent == 0 && engaged_allies_pre == 0)
                    {
                        cov_cohesion_ok = false;
                    } else if engaged_allies_pre >= 1 {
                        let t_ban_cov = eval_banner_aura(t);
                        if t_ban_cov.inspired_allies < cur_ban_c.inspired_allies
                            || (t_ban_cov.inspired_allies == 0 && t_min_f >= min_foe_d)
                        {
                            cov_cohesion_ok = false;
                        }
                    }
                }
                if cov_cohesion_ok && non_lw_melee_c {
                    // Gen 90 Step 0.1(A): Pre-contact unshielded reach-2 polearms must leave uncovered front high ground
                    // for 1-tile frontline tanks/2H strikers instead of rushing ahead and getting pinned in R1/R2.
                    if is_unsh_reach2_c && engaged_allies_pre == 0 && n_front1_allies_c >= 2 && t_min_melee_f < 99 {
                        let screened_by_front1 = (0..b.n_actors).any(|j| {
                            if j == uid { return false; }
                            let al = &b.actors[j];
                            if !al.alive() || al.non_combatant() || al.side != side || al.is_summon()
                                || al.is_ranged() || al.is_chief() || al.tile < 0
                                || !(al.has_shield() || AttackProfile::primary_of(al).max_r <= 1)
                            {
                                return false;
                            }
                            if b.map.tile_dist(t, al.tile) != 1 {
                                return false;
                            }
                            let mut al_m_d = 99i32;
                            for &fi in foes {
                                let fe = &b.actors[fi];
                                if fe.tile >= 0 && !fe.is_ranged() && !(n_active_foes > 0 && fe.morale == MORALE_FLEEING) {
                                    al_m_d = al_m_d.min(b.map.tile_dist(al.tile, fe.tile));
                                }
                            }
                            al_m_d < t_min_melee_f
                        });
                        let pinned_next = rng_threat_c.as_ref().is_some_and(|pm| pm.any_threat(t))
                            || {
                                let (u2, p2) = reach2_tile_turn_exposure(b, uid, t, foes);
                                u2 + p2 > 0
                            };
                        if !screened_by_front1
                            && ((t_min_melee_f <= front1_melee_d_c && t_min_melee_f < cur_min_melee_f_c) || pinned_next)
                        {
                            cov_cohesion_ok = false;
                        }
                    }
                    let mut has_ally_near2 = false;
                    if cov_cohesion_ok && n_non_summon_allies_c >= 3 {
                        for j in 0..b.n_actors {
                            if j == uid { continue; }
                            let al = &b.actors[j];
                            if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.tile >= 0
                                && b.map.tile_dist(t, al.tile) <= 2
                            {
                                has_ally_near2 = true;
                                break;
                            }
                        }
                        if !has_ally_near2 {
                            cov_cohesion_ok = false;
                        }
                    }
                    if cov_cohesion_ok && anc_cnt_c >= 2 {
                        let dst_anc_d = b.map.tile_dist(t, anc_tile_c);
                        if dst_anc_d > 4 && dst_anc_d > cur_anc_d_c {
                            cov_cohesion_ok = false;
                        }
                        if !a.is_ranged()
                            && !a.is_chief()
                            && !standing_in_fire
                            && t_min_f > min_foe_d
                            && t_min_f > pri.max_r
                            && (engaged_allies_pre > 0
                                || (a.hp_pct() >= 0.55 && min_backline_foe_d_c < 99 && t_min_f > min_backline_foe_d_c))
                        {
                            cov_cohesion_ok = false;
                        }
                        cov_coh_pen = ((dst_anc_d - 3).max(0) as f32) * 8.0;
                    }
                    // Mid/late-battle anti-dead-rear-hill guard: once melee is joined (or Round >= 3),
                    // non-Lone-Wolf melee must never waste AP climbing an uncontested lateral/rear hill
                    // (`t_min_melee_f >= cur_min_melee_f_c`) where no unpinned enemy melee is within 2 hexes.
                    if cov_cohesion_ok
                        && !standing_in_fire
                        && !holding_hg_c
                        && !is_banner_or_insp_c
                        && (engaged_allies_pre >= 1 || b.round >= 3)
                        && (t_lvl_cov as i32) > (cur_lvl as i32)
                        && t_min_melee_f >= cur_min_melee_f_c
                    {
                        let has_unpinned_melee_near2 = foes.iter().any(|&fi_c| {
                            let fe_c = &b.actors[fi_c];
                            fe_c.alive()
                                && fe_c.tile >= 0
                                && fe_c.morale != MORALE_FLEEING
                                && !fe_c.is_ranged()
                                && !fe_c.is_stunned()
                                && !fe_c.is_rooted()
                                && zoc_count_at(b, fe_c.tile, fe_c.side) == 0
                                && b.map.tile_dist(t, fe_c.tile) <= 2
                        });
                        if !has_unpinned_melee_near2
                            || (a.has_shield() && engaged_allies_pre >= 1 && (can_reach_direct_melee_c || can_stand_strike_active_c))
                        {
                            cov_cohesion_ok = false;
                        }
                    }
                } else if armed_ranged_safe && !a.is_chief() {
                    // Formation cohesion & anti-over-retreat cap for armed ranged units:
                    // (1) stay connected to the squad (<= 3 hexes of an ally);
                    // (2) never detach onto a far rear hill (>3 hexes behind melee anchor for Crossbows/Throwers, >4 for Bows);
                    // (3) never walk backward onto a rear hill once melee is joined or out of Crossbow R1/R2 firing range.
                    if n_non_summon_allies_c >= 3 {
                        let mut has_ally_near3 = false;
                        for j in 0..b.n_actors {
                            if j == uid { continue; }
                            let al = &b.actors[j];
                            if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.tile >= 0
                                && b.map.tile_dist(t, al.tile) <= 3
                            {
                                has_ally_near3 = true;
                                break;
                            }
                        }
                        if !has_ally_near3 {
                            cov_cohesion_ok = false;
                        }
                    }
                    if cov_cohesion_ok && anc_cnt_c >= 2 && anc_tile_c >= 0 {
                        let dst_anc_d = b.map.tile_dist(t, anc_tile_c);
                        let max_rng_anc = if pri.max_r <= 6 { 3 } else { 4 };
                        if dst_anc_d > max_rng_anc && dst_anc_d > cur_anc_d_c {
                            cov_cohesion_ok = false;
                        }
                        cov_coh_pen = ((dst_anc_d - 2).max(0) as f32) * 6.0;
                    }
                    if cov_cohesion_ok && t_min_f > min_foe_d {
                        if engaged_allies_pre > 0 {
                            cov_cohesion_ok = false;
                        } else if pri.max_r <= 6
                            && (t_min_f > pri.max_r + 1
                                || (front_ally_melee_d < min_foe_d && t_min_f > min_foe_d + 1))
                        {
                            cov_cohesion_ok = false;
                        }
                    }
                } else if a.is_ranged() && !a.is_chief() && !is_ranged_ammo_depleted(&a) {
                    if anc_cnt_c >= 2 && anc_tile_c >= 0 {
                        let dst_anc_d = b.map.tile_dist(t, anc_tile_c);
                        if dst_anc_d > 4 && dst_anc_d > cur_anc_d_c {
                            cov_cohesion_ok = false;
                        }
                    }
                    if cov_cohesion_ok && engaged_allies_pre > 0 && t_min_f > min_foe_d && min_foe_d >= 4 {
                        cov_cohesion_ok = false;
                    }
                }
                }
                if cov_cohesion_ok {
                    let mut free_nbs = 0i32;
                    if dodge_cramped {
                        for d in 0..6 {
                            let nb = b.map.neighbors[tu][d];
                            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                                free_nbs += 1;
                            }
                        }
                    }
                    let dodge_b = if dodge_cramped && free_nbs >= 3 { 14.0 } else { 0.0 };
                    let lw_space_b = if lw_cramped && t != a.tile
                        && !(holding_hg_c && (b.map.levels[tu] as i32) <= min_ally_lvl_c)
                        && b.tile_satisfies_own_lone_wolf(uid, t)
                    {
                        26.0 - ((t_min_f - min_foe_d).max(1) - 1) as f32 * 3.0
                    } else {
                        0.0
                    };
                    let lw_crowd_pen = if (a.perks & PERK_LONE_WOLF) == 0 && b.tile_breaks_allied_lone_wolf(uid, t) { 22.0 } else { 0.0 };
                    let out_of_bow_b = if n_ranged_foes >= 2
                        && nr >= 9
                        && !(a.is_ranged() && !is_ranged_ammo_depleted(&a))
                        && !(is_banner_or_insp_c && !banner_cur_exposed_c)
                        && !(a.has_shield() && (engaged_allies_pre >= 1 || a.hp_pct() > 0.60))
                    {
                        18.0
                    } else {
                        0.0
                    };
                    let crest_b = if is_precontact_contested_crest { 32.0 } else { 0.0 };
                    let cov_sc = lvl_gain * 22.0 + crest_b + out_of_bow_b + dodge_b + lw_space_b - lw_crowd_pen - cov_coh_pen - (rg.best_ap[tu] as f32) * 0.4;
                    if cov_sc > 12.0 {
                        cov_items.push((cov_sc - ally_corpse_tiebreak(b.corpse_tile[tu]), t, if is_precontact_contested_crest { 93 } else { 0 }));
                    }
                }
            }
            // Offensive flank into enemy ranged/caster, corpse-camp, OR safe 2-tile Polearm strike tile
            // Gen 86.2: Never treat Pale Mentor (`is_chief`) 2-tile Staff as a frontline polearm flanker, and never step down off high ground under `holding_hg_c`!
            if !all_flee_unreach && !a.is_ranged() && !a.is_chief() && ap_left >= pri.ap_cost
                && (!(holding_hg_c && (b.map.levels[tu] as i32) <= min_ally_lvl_c) || exempt_hg_lock_engaged)
            {
                let mut dz_m = 0;
                let mut dz_r = 0;
                for d in 0..6 {
                    let nb = b.map.neighbors[tu][d];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let eu = b.occ_actor[nb as usize] as usize;
                        let ea = &b.actors[eu];
                        if ea.alive() && ea.side != side {
                            if n_active_foes > 0 && ea.morale == MORALE_FLEEING {
                                continue;
                            }
                            if ea.is_ranged() || (ea.flags & FL_HVT_CASTER) != 0 { dz_r += 1; }
                            else if ea.has_zoc() { dz_m += 1; }
                        }
                    }
                }
                if arm_breaker_c && has_active_heavy_melee_foe {
                    dz_r = 0;
                }
                let corpse_b = if enemy_corpse_threat(b.corpse_tile[tu]) && dz_m <= 1 { 26.0 } else { 0.0 };
                let mut pole_reach_b = 0.0f32;
                let is_unsh_reach2_f = !a.has_shield() && !a.is_ranged() && !a.is_chief() && pri.max_r >= 2;
                if pri.max_r >= 2 && dz_m == 0 {
                    let (unact2_f, pend2_f) = if is_unsh_reach2_f {
                        reach2_tile_turn_exposure(b, uid, t, foes)
                    } else {
                        (0, 0)
                    };
                    let mut can_hit_2 = false;
                    if unact2_f == 0 && !(b.round <= 2 && engaged_allies_pre == 0 && pend2_f > 0) {
                        for &fi in foes {
                            if n_active_foes == 0 && is_unreachable_fleeing_foe(b, uid, fi) {
                                continue;
                            }
                            let df = b.map.tile_dist(t, b.actors[fi].tile);
                            if df >= pri.min_r && df <= pri.max_r && (b.map.levels[tu] - b.map.levels[b.actors[fi].tile as usize]).abs() <= 1 {
                                can_hit_2 = true;
                                break;
                            }
                        }
                    }
                    if can_hit_2 {
                        let aoe_pen_f = if is_unsh_reach2_f {
                            enemy_aoe_reach2_exposure_penalty(b, uid, t, foes)
                        } else {
                            0.0
                        };
                        pole_reach_b = 24.0 + ((b.map.levels[tu] - cur_lvl) as f32) * 10.0 - aoe_pen_f;
                    }
                }
                let lw_flk_d = if (a.perks & PERK_LONE_WOLF) != 0 {
                    if b.tile_satisfies_own_lone_wolf(uid, t) { 16.0 } else { -16.0 }
                } else if b.tile_breaks_allied_lone_wolf(uid, t) {
                    -22.0
                } else {
                    0.0
                };
                let t_ban_f = if is_banner_or_insp_c {
                    eval_banner_aura(t)
                } else {
                    crate::policy::BannerAuraEval::default()
                };
                let ban_flk_redundant = is_banner_or_insp_c
                    && can_stand_strike_active_c
                    && dz_r == 0
                    && corpse_b <= 0.0
                    && t_ban_f.inspired_allies <= cur_ban_c.inspired_allies
                    && b.map.levels[tu] <= cur_lvl;
                let ban_flk_d = if is_banner_or_insp_c {
                    (t_ban_f.score - cur_ban_c.score) * 1.6
                } else {
                    0.0
                };
                let flank_sc = if dz_r > 0 && dz_m <= 1 { (dz_r as f32) * 30.0 } else { 0.0 } + corpse_b + pole_reach_b + lw_flk_d + ban_flk_d - (rg.best_ap[tu] as f32) * 0.4;
                let banner_flank_drift = is_bannerman_c
                    && anc_cnt_c >= 2
                    && anc_tile_c >= 0
                    && b.map.tile_dist(t, anc_tile_c) > 4
                    && b.map.tile_dist(t, anc_tile_c) > cur_anc_d_c;
                let r1_defer_front_flk = r1_p1_defer_to_shields_c && dz >= 1 && {
                    let mut m_near = 0i32;
                    for &fi_n in foes {
                        let fe_n = &b.actors[fi_n];
                        if fe_n.alive() && !fe_n.is_ranged() && fe_n.morale != MORALE_FLEEING && !fe_n.is_stunned()
                            && b.map.tile_dist(t, fe_n.tile) <= 5
                        {
                            m_near += 1;
                        }
                    }
                    m_near >= 2
                };
                let flk_ev_veto = !standing_in_fire
                    && my_zoc == 0
                    && dz >= 1
                    && {
                        let can_hit_flk = !a.is_ranged()
                            && a.disarm_turns == 0
                            && ap_left >= pri.ap_cost
                            && a.can_afford_skill_fat(a.actor_move_fatigue(rg.best_fat[tu]) + pri.fat_cost)
                            && foes.iter().any(|&fi_f| {
                                let fe_f = &b.actors[fi_f];
                                fe_f.alive()
                                    && fe_f.morale != MORALE_FLEEING
                                    && {
                                        let df_f = b.map.tile_dist(t, fe_f.tile);
                                        df_f >= pri.min_r
                                            && df_f <= pri.max_r
                                            && (b.map.levels[tu] - b.map.levels[fe_f.tile as usize]).abs() <= 1
                                    }
                            });
                        crate::policy::eval_zoc_entry_trade_ev_rs(
                            b, uid, t, dz, ap_left, a.actor_move_fatigue(rg.best_fat[tu]), None, can_hit_flk, foes, n_active_foes,
                        ).veto
                    };
                if !banner_flank_drift && !ban_flk_redundant && !r1_defer_front_flk && !flk_ev_veto && flank_sc > 12.0 {
                    flk_items.push((flank_sc - ally_corpse_tiebreak(b.corpse_tile[tu]), t));
                }
            }
            // B3: Blocked rear 1-range melee wrap-around / flank advance into `MOVE_FLANK_KIND (16)` even when using >5 AP.
            let wrap_dz_cap = if !overwhelming_mopup
                && !a.has_shield()
                && !a.is_ranged()
                && !a.is_chief()
                && pri.max_r == 1
                && (a.perks & PERK_LONE_WOLF) == 0
            {
                if b.round <= 2 && pri.ap_cost >= 6 { 0 } else { 1 }
            } else {
                2
            };
            if need_wraparound_c && t != a.tile && dz <= wrap_dz_cap {
                let mut dst_open_ed = 99i32;
                for &ft in &open_foe_tiles_c {
                    dst_open_ed = dst_open_ed.min(b.map.tile_dist(t, ft));
                }
                if dst_open_ed < cur_open_ed_c {
                    let mut has_ally_near_wrap = false;
                    for j in 0..b.n_actors {
                        if j == uid {
                            continue;
                        }
                        let al = &b.actors[j];
                        if al.alive()
                            && !al.non_combatant()
                            && al.side == side
                            && !al.is_summon()
                            && al.tile >= 0
                            && b.map.tile_dist(t, al.tile) <= 2
                        {
                            has_ally_near_wrap = true;
                            break;
                        }
                    }
                    if has_ally_near_wrap {
                        let lw_wrap_d = if (a.perks & PERK_LONE_WOLF) != 0 {
                            if b.tile_satisfies_own_lone_wolf(uid, t) { 16.0 } else { -16.0 }
                        } else if b.tile_breaks_allied_lone_wolf(uid, t) {
                            -22.0
                        } else {
                            0.0
                        };
                        let landing_pen_w = risk.cost(b, t, 18.0);
                        let wrap_sc = 18.0
                            + ((cur_open_ed_c - dst_open_ed) as f32) * 14.0
                            + lvl_gain * 8.0
                            + lw_wrap_d
                            - landing_pen_w
                            - (dz as f32) * if a.has_shield() { 3.0 } else { 8.0 }
                            - (rg.best_ap[tu] as f32) * 0.6;
                        let wrap_ev_veto = !standing_in_fire
                            && my_zoc == 0
                            && dz >= 1
                            && {
                                let can_hit_wrap = !a.is_ranged()
                                    && a.disarm_turns == 0
                                    && ap_left >= pri.ap_cost
                                    && a.can_afford_skill_fat(a.actor_move_fatigue(rg.best_fat[tu]) + pri.fat_cost)
                                    && foes.iter().any(|&fi_w| {
                                        let fe_w = &b.actors[fi_w];
                                        fe_w.alive()
                                            && fe_w.morale != MORALE_FLEEING
                                            && {
                                                let df_w = b.map.tile_dist(t, fe_w.tile);
                                                df_w >= pri.min_r
                                                    && df_w <= pri.max_r
                                                    && (b.map.levels[tu] - b.map.levels[fe_w.tile as usize]).abs() <= 1
                                            }
                                    });
                                crate::policy::eval_zoc_entry_trade_ev_rs(
                                    b, uid, t, dz, ap_left, a.actor_move_fatigue(rg.best_fat[tu]), None, can_hit_wrap, foes, n_active_foes,
                                ).veto
                            };
                        if !wrap_ev_veto && wrap_sc > 12.0 && !flk_items.iter().any(|&(_, ft)| ft == t) {
                            flk_items.push((wrap_sc - ally_corpse_tiebreak(b.corpse_tile[tu]), t));
                        }
                    }
                }
            }
        }
        // Pick up to 2 spatially distinct cover tiles & 2 distinct flank/reach tiles (min spacing 2 when possible)
        cov_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        let boost_rng_row2_cov = a.is_ranged()
            && !a.is_chief()
            && !is_ranged_ammo_depleted(&a)
            && engaged_allies_pre >= 1
            && !cur_adj_eng_ally
            && (cur_clear_cnt_c == 0 || !has_ranged_shot_now || cur_ally_blk_cnt_c > 0);
        let cov_base_prio: i16 = if boost_rng_row2_cov { 89 } else { 79 };
        let mut cov_picked: Vec<i16> = Vec::with_capacity(2);
        for &(_, t, prio_ov) in &cov_items {
            if cov_picked.len() >= 2 { break; }
            if cov_picked.is_empty() || b.map.tile_dist(cov_picked[0], t) >= 2 {
                let prio_q: i16 = if prio_ov > 0 { prio_ov } else { cov_base_prio - (cov_picked.len() as i16) * 8 };
                push_cand_dedup(alts, CandidateAction { kind: 15, slot_idx: -1, dest_tile: t, target_uid: -1, prio_q });
                cov_picked.push(t);
            }
        }
        flk_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        let mut flk_picked: Vec<i16> = Vec::with_capacity(2);
        for &(_, t) in &flk_items {
            if flk_picked.len() >= 2 { break; }
            if flk_picked.is_empty() || b.map.tile_dist(flk_picked[0], t) >= 2 {
                push_cand_dedup(alts, CandidateAction { kind: 16, slot_idx: -1, dest_tile: t, target_uid: -1, prio_q: 85 - (flk_picked.len() as i16) * 8 });
                flk_picked.push(t);
            }
        }

        // Gen 82 Pure Tactical Movement Intents (`46`: engage/surround focus target; `47`: retreat/downhill-lure/chokepoint; `48`: shieldwall line/screen)
        let mut used_mv_tiles: Vec<i16> = Vec::with_capacity(8);
        used_mv_tiles.extend_from_slice(&cov_picked);
        used_mv_tiles.extend_from_slice(&flk_picked);
        let mut eng_items: Vec<(f32, i16, i16, i16)> = Vec::new();
        let mut ret_items: Vec<(f32, i16)> = Vec::new();
        let mut scr_items: Vec<(f32, i16, i16)> = Vec::new();
        let mut step_atk_items: Vec<(f32, i16, i16, bool)> = Vec::new();
        let mut anti_chg_items: Vec<(f32, i16)> = Vec::new();
        let mut occ_corpse_items: Vec<(f32, i16)> = Vec::new();
        let cur_reach2_aoe_pen = if !a.has_shield() && !pri.is_ranged && !a.is_chief() && pri.max_r >= 2 {
            enemy_aoe_reach2_exposure_penalty(b, uid, a.tile, foes)
        } else {
            0.0
        };
        // Precompute whether any non-fleeing (active) enemy is melee-strikeable this turn (standing or via a reachable tile)
        // plus current distance to nearest active enemy, so 1-step opportunistic strikes on ZoC-pinned fleeing roadblocks
        // are allowed strictly when no active foe is reachable to hit this turn.
        let mut cur_min_active_d = 99i32;
        if n_active_foes > 0 {
            for &fi_a in foes {
                if b.actors[fi_a].morale != MORALE_FLEEING {
                    cur_min_active_d = cur_min_active_d.min(b.map.tile_dist(a.tile, b.actors[fi_a].tile));
                }
            }
        }
        let can_melee_strike_active_now = if !pri.is_ranged && can_pri_atk && n_active_foes > 0 {
            let is_unsh_r2_chk = !a.has_shield() && !a.is_chief() && pri.max_r >= 2;
            let mut found_act = false;
            if a.ap >= pri.ap_cost && a.can_afford_skill_fat(pri.fat_cost) {
                for &fi_a in foes {
                    let fe_a = &b.actors[fi_a];
                    if fe_a.morale == MORALE_FLEEING {
                        continue;
                    }
                    let d_a = b.map.tile_dist(a.tile, fe_a.tile);
                    if pri.primary_reaches(&b.map, &a, a.tile, fe_a, d_a) && b.can_pinpoint(uid, a.tile, fi_a) && !riposte_counter_risk_rs(b, uid, fi_a, a.tile, &pri).0 {
                        found_act = true;
                        break;
                    }
                }
            }
            if !found_act {
                'chk_tiles: for ri_c in 0..rg.n_reach {
                    let tc = rg.reachable[ri_c];
                    if tc == a.tile {
                        continue;
                    }
                    let tcu = tc as usize;
                    if b.occ_actor[tcu] >= 0 {
                        continue;
                    }
                    let mv_ap_c = a.net_move_ap(rg.best_ap[tcu], rg.best_steps[tcu]);
                    let mv_fat_c = a.actor_move_fatigue(rg.best_fat[tcu]);
                    let (pri_ap_c, pri_fat_c) = pri.cost_after_move(&a, rg.best_steps[tcu]);
                    if a.ap - mv_ap_c < pri_ap_c || !a.can_afford_skill_fat(mv_fat_c + pri_fat_c) {
                        continue;
                    }
                    let dz_c = zoc_count_at(b, tc, side);
                    if !a.has_shield() && dz_c > 2 {
                        continue;
                    }
                    if is_unsh_r2_chk && dz_c > 0 {
                        continue;
                    }
                    for &fi_a in foes {
                        let fe_a = &b.actors[fi_a];
                        if fe_a.morale == MORALE_FLEEING {
                            continue;
                        }
                        let d_a = b.map.tile_dist(tc, fe_a.tile);
                        if pri.primary_reaches(&b.map, &a, tc, fe_a, d_a) && b.can_pinpoint(uid, tc, fi_a) && !riposte_counter_risk_rs(b, uid, fi_a, tc, &pri).0 {
                            found_act = true;
                            break 'chk_tiles;
                        }
                    }
                }
            }
            found_act
        } else {
            false
        };
        for ri in 0..rg.n_reach {
            let t = rg.reachable[ri];
            if t == a.tile {
                continue;
            }
            let tu = t as usize;
            let is_prev_turn_tile = b.is_root_turn_prev_tile(uid, t);
            let mv_ap = a.net_move_ap(rg.best_ap[tu], rg.best_steps[tu]);
            let mv_fat = a.actor_move_fatigue(rg.best_fat[tu]);
            let ap_left = a.ap - mv_ap;
            let (pri_ap_t, pri_fat_t) = pri.cost_after_move(&a, rg.best_steps[tu]);
            let dz = zoc_count_at(b, t, side);
            let t_lvl = b.map.levels[tu];
            if crate::policy::is_allied_active_spearwall_killzone_hex(b, uid, t, foes) {
                continue;
            }
            let pre_spw_screen_t = crate::policy::is_pre_spearwall_forward_screen_hex(b, uid, t, foes);
            let can_strike_adj_pri_t = !pri.is_ranged
                && can_pri_atk
                && ap_left >= pri_ap_t
                && a.can_afford_skill_fat(mv_fat + pri_fat_t)
                && 1 >= pri.min_r
                && 1 <= pri.max_r;
            let (dz_uphill_melee_t, max_ally_surr_uphill_t, kb_self_t, kb_ally_t) = if uphill_guard_active_c {
                eval_uphill_melee_zoc_c(
                    b,
                    uid,
                    &a,
                    &pri,
                    side,
                    t,
                    ap_left,
                    mv_fat,
                    n_active_foes,
                    overwhelming_mopup,
                    can_strike_adj_pri_t,
                )
            } else {
                (0, 0, false, false)
            };
            let empty_hill_trap_t = if uphill_guard_active_c && dz == 0 && !standing_in_fire {
                let can_hit_t = can_hit_any_active_foe_from_c(
                    b, &a, &pri, foes, n_active_foes, t, ap_left, mv_fat, pri_ap_t, pri_fat_t, can_pri_atk,
                );
                is_empty_hill_uphill_trap_c(b, foes, t, can_hit_t)
            } else {
                false
            };
            let ceding_reachable_hill_t = if !a.is_ranged()
                && !a.is_chief()
                && my_zoc == 0
                && !standing_in_fire
                && !overwhelming_mopup
            {
                is_ceding_reachable_hill_c(b, uid, &a, foes, &rg, t)
            } else {
                false
            };

            // (54) Gen 84 Pillar 2: Explicit `step_and_attack` (`dest_tile`, `target_uid`) when remaining AP/Fat supports primary strike!
            // Gen 86.2: Exclude Pale Mentor (`is_chief`) outside late endgame cleanup (`foes.len() <= 2 && round >= 6 && dz == 0`)
            // and enforce `holding_hg_c` High-Ground Line Lock so elevated brothers never step down to poke healthy enemies!
            if !has_active_stance && can_pri_atk && ap_left >= pri_ap_t
                && (!a.is_chief() || (foes.len() <= 2 && b.round >= 6 && dz == 0))
                && a.can_afford_skill_fat(mv_fat + pri_fat_t)
                && (!pri.is_ranged || dz == 0)
                && (a.has_shield() || dz <= 2)
            {
                let mut ranged_sa_safe = true;
                let t_has_adj_eng_ally = if pri.is_ranged { has_adj_engaged_front_ally(t) } else { false };
                if pri.is_ranged {
                    let mut t_min_any_m = 99i32;
                    for &fi in foes {
                        let fe = &b.actors[fi];
                        // The client rejects even a non-charging free melee enemy at distance 3.
                        if side == 0 && !a.is_chief() && my_zoc == 0 && free_melee_near(b, t, fe)
                        {
                            ranged_sa_safe = false;
                            break;
                        }
                        if !fe.is_ranged() && !fe.is_stunned() && fe.morale != MORALE_FLEEING {
                            let dm = b.map.tile_dist(t, fe.tile);
                            if side == 0 && !a.is_chief() && my_zoc == 0 {
                                let row2_blocked = dm <= 1
                                    || (dm == 2
                                        && (!t_has_adj_eng_ally
                                            || zoc_count_at(b, fe.tile, fe.side) == 0
                                            || (fe.flags2 & FL2_HAS_LINE_BREAKER) != 0
                                            || (fe.skills & SK_FOOTWORK) != 0
                                            || (fe.pri_max_r >= 2 && fe.disarm_turns == 0)));
                                if row2_blocked {
                                    ranged_sa_safe = false;
                                    break;
                                }
                            }
                            if fe.has_zoc() {
                                t_min_any_m = t_min_any_m.min(dm);
                            }
                        }
                    }
                    let dst_pinned_next = rng_threat_c.as_ref().map_or(false, |tm| tm.any_threat(t));
                    if dst_pinned_next
                        || (front_ally_melee_d < 99 && t_min_any_m <= front_ally_melee_d)
                    {
                        ranged_sa_safe = false;
                    }
                    // Loaded Crossbow already in firing range: never burn >2 AP stepping sideways and starving same-turn 4-AP Reload,
                    // UNLESS stepping up into safe Row 2 (up to 6 AP including downhill descent) or stepping off an ally-obstructed rear perch!
                    if ranged_sa_safe
                        && (a.flags & FL_IS_XBOW) != 0
                        && has_ranged_shot_now
                        && a.ammo > 0
                        && mv_ap > 2
                        && ap_left < pri.ap_cost + 4
                    {
                        let (dst_cc_sa, _, dst_bcd_sa, dst_bad_sa) = ranged_shot_breakdown(t);
                        let dst_r2_sa = if dst_cc_sa > 0 { (true, dst_bcd_sa) } else { (false, dst_bad_sa) };
                        let descending_from_hill_sa = cur_lvl > t_lvl;
                        let max_r2_sa_ap: i16 = if descending_from_hill_sa { 6 } else { 4 };
                        let row2_upgrade = t_has_adj_eng_ally
                            && !cur_adj_eng_ally
                            && mv_ap <= max_r2_sa_ap
                            && !cur_ranged_best.0
                            && dst_r2_sa.0;
                        let clears_all_ally_ff = descending_from_hill_sa
                            && !any_direct_row2_reachable_c
                            && cur_clear_cnt_c == 0
                            && cur_ally_blk_cnt_c > 0
                            && dst_cc_sa > 0
                            && mv_ap <= 5
                            && (engaged_allies_pre == 0 || min_eng_front_ally_d(t) <= cur_eng_front_d_c);
                        if !row2_upgrade && !clears_all_ally_ff {
                            ranged_sa_safe = false;
                        }
                    }
                }
                if ranged_sa_safe {
                let any_unsh_or_hvt_sa = pri.is_ranged
                    && foes.iter().any(|&fi2| {
                        let fe2 = &b.actors[fi2];
                        if fe2.morale == MORALE_FLEEING {
                            return false;
                        }
                        let df2 = b.map.tile_dist(t, fe2.tile);
                        let dl2 = (t_lvl - b.map.levels[fe2.tile as usize]) as i32;
                        df2 >= pri.min_r
                            && df2 <= pri.max_r + dl2.max(0)
                            && has_los(&b.map, t, fe2.tile)
                            && (!fe2.has_shield() || fe2.is_ranged() || (fe2.flags & FL_HVT_CASTER) != 0)
                    });
                for &fi in foes {
                    let fe = &b.actors[fi];
                    let mut is_pinned_flee_roadblock = false;
                    if n_active_foes > 0 && fe.morale == MORALE_FLEEING {
                        let allow_pinned_flee = !pri.is_ranged
                            && !can_melee_strike_active_now
                            && rg.best_steps[tu] <= 1
                            && zoc_count_at(b, fe.tile, fe.side) >= 1
                            && {
                                let mut dst_min_act = 99i32;
                                for &fi_a in foes {
                                    if b.actors[fi_a].morale != MORALE_FLEEING {
                                        dst_min_act = dst_min_act.min(b.map.tile_dist(t, b.actors[fi_a].tile));
                                    }
                                }
                                dst_min_act <= cur_min_active_d
                            };
                        if !allow_pinned_flee {
                            continue;
                        }
                        is_pinned_flee_roadblock = true;
                    } else if n_active_foes == 0 && is_unreachable_fleeing_foe(b, uid, fi) {
                        continue;
                    }
                    let df = b.map.tile_dist(t, fe.tile);
                    let dl = (t_lvl - b.map.levels[fe.tile as usize]) as i32;
                    let lvl_ok = !pri.is_ranged || a.is_airborne() || fe.is_airborne() || dl.abs() <= 4;
                    if pri.primary_reaches(&b.map, &a, t, fe, df)
                        && lvl_ok && b.can_pinpoint(uid, t, fi)
                        && has_los_actors(b, uid, t, fi, fe.tile)
                        && (!pri.is_ranged || a.is_airborne() || fe.is_airborne() || b.is_root_step_ranged_los_ok(uid, t, fi))
                    {
                        // Safe Row-2 anchor lock: once a ranged shooter is already in safe Row-2 (`cur_adj_eng_ally`, 0 pin threat)
                        // with an unobstructed shot on `fi`, never step backward off Row-2 or to longer range on flat/lower ground
                        // to shoot that same target (which wastes 2 AP, drops Steady Brace +10% armor ignore, and risks Row-3 oscillation).
                        if pri.is_ranged
                            && cur_adj_eng_ally
                            && cur_rng_threat_w <= 0.0
                            && !standing_in_fire
                            && t_lvl <= cur_lvl
                            && (!t_has_adj_eng_ally || df > b.map.tile_dist(a.tile, fe.tile))
                        {
                            let cur_df0 = b.map.tile_dist(a.tile, fe.tile);
                            let cur_dl0 = ((cur_lvl - b.map.levels[fe.tile as usize]) as i32).max(0);
                            if cur_df0 >= pri.min_r
                                && cur_df0 <= pri.max_r + cur_dl0
                                && has_los(&b.map, a.tile, fe.tile)
                                && find_ranged_cover_blocker_from(b, uid, a.tile, fi).is_none()
                            {
                                continue;
                            }
                        }
                        if ((holding_hg_c && (t_lvl as i32) <= min_ally_lvl_c)
                            || (!pri.is_ranged && my_zoc == 0 && t_lvl <= a.live_step_floor))
                            && !(fe.hp <= 25 || fe.hp_pct() <= 0.40)
                        {
                            continue;
                        }
                        let is_bsk = (fe.flags2 & FL2_IS_ORC_BERSERKER) != 0;
                        let is_mv = !fe.is_undead() && (fe.morale == MORALE_WAVERING || fe.morale == MORALE_BREAKING);
                        let is_foc = is_side_focus_target(b, side, fi);
                        let is_leth = (fe.hp as f32) <= 0.75 * ((a.dmg_min + a.dmg_max) as f32);
                        let is_imm_lethal_sa = || -> bool {
                            fe.hp <= 22 || expected_damage_against(b, uid, fi, &pri).0 >= fe.hp as f32
                        };
                        let flank = pre_spw_screen_t && !is_imm_lethal_sa();
                        if flank {
                            // A screened two-tile blow on an already acted foe can be
                            // compared with yielding. Do not step into the spear lane,
                            // leave high ground, or occupy a foe's control zone.
                            if !ctx.is_wide_enum || b.is_mirror || uid != b.live_root_uid as usize
                                || side != 0 || a.enemy_reply || a.is_chief() || a.is_airborne()
                                || pri.is_ranged || pri.max_r != 2 || df != 2 || fe.is_turn_done == 0
                                || fe.morale == MORALE_FLEEING || dz > 0 || t_lvl < cur_lvl
                                || harmful_ground(b, &a, t) || b.tile_breaks_allied_lone_wolf(uid, t)
                                || crate::policy::spearwall::in_reserved_spearwall_lane(b, uid, t, foes)
                                || !b.map.neighbors[tu].iter().any(|&n| {
                                    if n < 0 || (b.map.levels[n as usize] - t_lvl).abs() > 1 { return false; }
                                    let j = b.occ_actor[n as usize];
                                    if j < 0 || j as usize == uid { return false; }
                                    let ally = &b.actors[j as usize];
                                    ally.side == side && ally.alive_on_map() && !ally.non_combatant()
                                        && !ally.is_ranged() && !ally.is_stunned() && a.same_layer(ally)
                                        && ally.morale != MORALE_FLEEING
                                }) {
                                continue;
                            }
                        }
                        let sa_ev_adj = if !pri.is_ranged && my_zoc == 0 && dz >= 1 && !standing_in_fire {
                            let tr_sa = crate::policy::eval_zoc_entry_trade_ev_rs(
                                b, uid, t, dz, ap_left, mv_fat, Some(fi), true, foes, n_active_foes,
                            );
                            if tr_sa.veto {
                                continue;
                            }
                            (tr_sa.net_ev * 0.18).clamp(-22.0, 10.0)
                        } else {
                            0.0
                        };
                        if !pri.is_ranged
                            && dz >= 1
                            && crate::policy::is_spearwall_funnel_prey(b, uid, fi, foes)
                            && !is_imm_lethal_sa()
                        {
                            continue;
                        }
                        if is_prev_turn_tile && !(is_leth && fe.hp <= 28) {
                            continue;
                        }
                        if !pri.is_ranged && (is_unshielded_solo_dive(t, fi, dz, true) || is_reckless_shield_dive(t, fe, dz, true)) {
                            continue;
                        }
                        let is_true_leth_r2 = is_leth && (fe.hp <= 28 || (fe.body_arm <= 40 && fe.hp_pct() <= 0.55));
                        let is_unsh_reach2_sa = !a.has_shield() && !pri.is_ranged && !a.is_chief() && pri.max_r >= 2;
                        let mut reach2_sa_pen = 0.0f32;
                        let mut aoe_dodge_b = 0.0f32;
                        if is_unsh_reach2_sa && !is_true_leth_r2 {
                            if dz > 0 && !fe.is_ranged() {
                                continue;
                            }
                            let (unact2_sa, pend2_sa) = reach2_tile_turn_exposure(b, uid, t, foes);
                            if (flank || b.round <= 2 && engaged_allies_pre == 0) && unact2_sa > 0 {
                                continue;
                            }
                            let dst_aoe_sa = enemy_aoe_reach2_exposure_penalty(b, uid, t, foes);
                            reach2_sa_pen = (unact2_sa as f32) * 38.0
                                + ((pend2_sa.saturating_sub(unact2_sa)) as f32) * 16.0
                                + dst_aoe_sa;
                            aoe_dodge_b = (cur_reach2_aoe_pen - dst_aoe_sa).max(0.0) * 0.90;
                        }
                        let rng_sa_adj = if pri.is_ranged {
                            let lodges_sa = pri.lodges_in_shield_of(fe);
                            let raw_adj = ranged_snipe_adjust(&a, fe, is_leth && !lodges_sa, any_unsh_or_hvt_sa).2;
                            let base_adj = if lodges_sa {
                                raw_adj.max(0.0) + throw_spear_shield_worth(&a, fe) * 0.45
                            } else {
                                raw_adj
                            } + if fe.mount.is_cavalry() && crate::combat::anti_cavalry(&a, &pri).0 >= 1.25 {
                                14.0
                            } else {
                                0.0
                            };
                            let cur_blk_opt = find_ranged_cover_blocker_from(b, uid, a.tile, fi);
                            let cur_blk = cur_blk_opt.is_some();
                            let cur_blk_ally = cur_blk_opt.map_or(false, |bu| b.actors[bu].side == side);
                            let dst_blk = find_ranged_cover_blocker_from(b, uid, t, fi).is_some();
                            let cur_df_fe = b.map.tile_dist(a.tile, fe.tile);
                            let cover_d = if cur_blk && !dst_blk {
                                if cur_blk_ally { 48.0 } else { 34.0 }
                            } else if dst_blk {
                                -18.0
                            } else {
                                0.0
                            };
                            let range_d = if !dst_blk && df < cur_df_fe {
                                ((cur_df_fe - df).min(4) as f32) * 8.5
                            } else {
                                0.0
                            };
                            let row2_d = if !cur_adj_eng_ally && t_has_adj_eng_ally && !dst_blk {
                                26.0
                            } else {
                                0.0
                            };
                            let xbow_same_turn_rl_d = if (a.flags & FL_IS_XBOW) != 0
                                && (a.flags & FL_IS_LOADED) != 0
                                && (a.skills & SK_RELOAD) != 0
                                && a.ammo > 0
                            {
                                let (rl_ap_sa, rl_fat_sa) = a.bolt_reload_cost();
                                if ap_left >= pri_ap_t + rl_ap_sa && a.can_afford_skill_fat(mv_fat + pri_fat_t + rl_fat_sa) {
                                    24.0
                                } else {
                                    0.0
                                }
                            } else {
                                0.0
                            };
                            base_adj + cover_d + range_d + row2_d + xbow_same_turn_rl_d
                        } else {
                            0.0
                        };
                        let arm_sa_b = if !pri.is_ranged && arm_breaker_c && !fe.is_ranged() && (fe.body_arm + fe.head_arm) >= 200 {
                            32.0
                        } else {
                            0.0
                        };
                        let lw_sa_d = if (a.perks & PERK_LONE_WOLF) != 0 {
                            if b.tile_satisfies_own_lone_wolf(uid, t) { 16.0 } else { -16.0 }
                        } else if b.tile_breaks_allied_lone_wolf(uid, t) {
                            -22.0
                        } else {
                            0.0
                        };
                        let (rip_veto_sa, rip_pen_sa) = riposte_counter_risk_rs(b, uid, fi, t, &pri);
                        if rip_veto_sa {
                            continue;
                        }
                        let ally_surr_sa = if !pri.is_ranged {
                            count_adj_same_side_allies_c(b, uid, side, fe.tile)
                        } else {
                            0
                        };
                        if r1_p1_defer_to_shields_c
                            && !pri.is_ranged
                            && dz >= 1
                            && ally_surr_sa == 0
                            && !fe.is_ranged()
                            && !is_leth
                        {
                            let mut melee_near_sa = 0i32;
                            for &fi_n in foes {
                                let fe_n = &b.actors[fi_n];
                                if fe_n.alive() && !fe_n.is_ranged() && fe_n.morale != MORALE_FLEEING && !fe_n.is_stunned()
                                    && b.map.tile_dist(t, fe_n.tile) <= 5
                                {
                                    melee_near_sa += 1;
                                }
                            }
                            if melee_near_sa >= 2 {
                                continue;
                            }
                        }
                        let surr_sa_b = (ally_surr_sa.min(3) as f32) * 10.0;
                        let valid_descent_focus_sa = if !pri.is_ranged {
                            is_valid_descent_focus_c(b, uid, &a, &pri, t_lvl, fi, ally_surr_sa, true)
                        } else {
                            true
                        };
                        if uphill_guard_active_c
                            && !pri.is_ranged
                            && !standing_in_fire
                            && dz_uphill_melee_t >= 1
                            && max_ally_surr_uphill_t == 0
                            && t_lvl < cur_lvl
                            && !valid_descent_focus_sa
                        {
                            continue;
                        }
                        let uphill_sa_pen = if uphill_guard_active_c
                            && !pri.is_ranged
                            && !standing_in_fire
                            && dz_uphill_melee_t >= 1
                        {
                            (dz_uphill_melee_t as f32)
                                * if max_ally_surr_uphill_t == 0 {
                                    if a.has_shield() { 16.0 } else { 22.0 }
                                } else if a.has_shield() {
                                    8.0
                                } else {
                                    12.0
                                }
                        } else {
                            0.0
                        };
                        let descent_sa_pen = if !a.is_ranged()
                            && !a.is_chief()
                            && my_zoc == 0
                            && !overwhelming_mopup
                            && n_active_foes >= 3
                            && !standing_in_fire
                            && t_lvl < cur_lvl
                            && min_foe_d <= 4
                            && surr_sa_b == 0.0
                            && !valid_descent_focus_sa
                            && fe.hp_pct() > 0.55
                        {
                            14.0
                        } else {
                            0.0
                        };
                        let premature_wait_sa = !pri.is_ranged
                            && !is_leth
                            && (fe.body_arm + fe.head_arm) >= 160
                            && dz >= 1
                            && surr_sa_b == 0.0
                            && crate::policy::can_zero_risk_surround_wait_rs(b, uid, t, ap_left, foes);
                        let cede_hill_sa_pen = if ceding_reachable_hill_t
                            && !pri.is_ranged
                            && !(df == 1 && is_imm_lethal_sa())
                        {
                            36.0
                        } else {
                            0.0
                        };
                        let ban_sa_d = if is_banner_or_insp_c && !pri.is_ranged {
                            let t_ban_sa = eval_banner_aura(t);
                            let cur_df_fe_sa = b.map.tile_dist(a.tile, fe.tile);
                            let cur_can_hit_fe = cur_df_fe_sa >= pri.min_r
                                && cur_df_fe_sa <= pri.max_r
                                && (cur_lvl - b.map.levels[fe.tile as usize]).abs() <= 1;
                            if cur_can_hit_fe
                                && !standing_in_fire
                                && aoe_dodge_b <= 0.0
                                && t_lvl <= cur_lvl
                                && t_ban_sa.inspired_allies < cur_ban_c.inspired_allies
                            {
                                continue;
                            }
                            (t_ban_sa.score - cur_ban_c.score) * 1.6
                        } else {
                            0.0
                        };
                        let supertank_press_sa_d = if is_super_tank_c
                            && !pri.is_ranged
                            && press_anchor_tile >= 0
                            && n_active_melee_foes_c >= 3
                        {
                            let dst_pd = b.map.tile_dist(t, press_anchor_tile);
                            ((cur_press_d_c - dst_pd).clamp(-3, 3) as f32) * 8.5
                                + if dst_pd <= 2 {
                                    14.0
                                } else if dst_pd >= 4 {
                                    -((dst_pd - 3) as f32) * 11.0
                                } else {
                                    0.0
                                }
                        } else if has_unacted_supertank_near_press_c
                            && !pri.is_ranged
                            && dz >= 2
                            && b.map.tile_dist(t, press_anchor_tile) <= 1
                        {
                            -12.0
                        } else {
                            0.0
                        };
                        let sc_sa = enemy_threat_score(fe)
                            + if is_leth { 65.0 } else { 0.0 }
                            + if is_bsk { 40.0 } else { 0.0 }
                            + if is_mv { 28.0 } else { 0.0 }
                            + if is_foc { 30.0 } else { 0.0 }
                            + rng_sa_adj
                            + arm_sa_b
                            + surr_sa_b
                            + aoe_dodge_b
                            + ban_sa_d
                            + supertank_press_sa_d
                            + sa_ev_adj
                            + (1.0 - fe.hp_pct()) * 35.0
                            + if pri.is_ranged && (t_has_adj_eng_ally || cur_clear_cnt_c == 0) {
                                ((t_lvl - b.map.levels[fe.tile as usize]).max(0) as f32) * 6.0
                            } else {
                                ((t_lvl - b.map.levels[fe.tile as usize]) as f32) * 10.0
                            }
                            + lw_sa_d
                            - uphill_sa_pen
                            - cede_hill_sa_pen
                            - descent_sa_pen
                            - reach2_sa_pen
                            - rip_pen_sa
                            - if premature_wait_sa { 20.0 } else { 0.0 }
                            - if is_pinned_flee_roadblock { 18.0 } else { 0.0 }
                            - (dz as f32) * if a.has_shield() { 3.0 } else { 10.0 }
                            - (mv_ap as f32) * 1.5;
                        let score = sc_sa - ally_corpse_tiebreak(b.corpse_tile[tu]);
                        if flank {
                            flank_strikes.push((score, t, fi as i16, pri_slot_idx));
                        } else {
                            step_atk_items.push((score, t, fi as i16, premature_wait_sa));
                        }
                    }
                }
                }
            }

            // (55) Gen 84 Pillar 1: Anti-Charge Spacing & Rear-Backing (`move_anti_charge`) vs Orc Young/Berserker/Warrior!
            // Ranged units only need anti-charge backing when `RangedPinThreatMap` shows an actual reachable charger (`cur_rng_threat_w > 0`).
            if dz == 0 && !pre_spw_screen_t && (has_orc_charger_threat || b.squad_line_anchor == 3) && (!a.is_ranged() || cur_rng_threat_w > 0.0) {
                let mut tile_min_chg_d = 99i32;
                let mut escapes_chg_box = false;
                let mut backs_front_ally = false;
                for &fi in foes {
                    let fe = &b.actors[fi];
                    if (fe.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER)) != 0 {
                        let df = b.map.tile_dist(t, fe.tile);
                        let e_zoc = zoc_count_at(b, fe.tile, fe.side);
                        if e_zoc == 0 && df < tile_min_chg_d {
                            tile_min_chg_d = df;
                        }
                        if (fe.flags2 & FL2_HAS_CHARGE) != 0 && e_zoc == 0 {
                            let cur_df = b.map.tile_dist(a.tile, fe.tile);
                            if ((2..=4).contains(&cur_df) && (df >= 5 || (t_lvl - b.map.levels[fe.tile as usize]).abs() >= 2))
                                || ((5..=7).contains(&cur_df) && df > cur_df && b.round <= 2)
                            {
                                escapes_chg_box = true;
                            }
                        }
                    }
                }
                for d0 in 0..6 {
                    let nb = b.map.neighbors[tu][d0];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let au = b.occ_actor[nb as usize] as usize;
                        if au != uid && b.actors[au].alive() && b.actors[au].side == side
                            && (b.actors[au].has_shield() || (b.actors[au].effects & (EFF_INDOMITABLE | EFF_SPEARWALL)) != 0)
                        {
                            backs_front_ally = true;
                            break;
                        }
                    }
                }
                if escapes_chg_box || (tile_min_chg_d >= 5 && tile_min_chg_d <= 9 && (t_lvl > cur_lvl || backs_front_ally || b.squad_line_anchor == 3)) {
                    let sc_ac = if escapes_chg_box { 42.0 } else { 18.0 }
                        + ((t_lvl - cur_lvl) as f32) * 16.0
                        + if backs_front_ally { 18.0 } else { 0.0 }
                        + if ap_left >= 4 && ((a.skills & (SK_SPEARWALL | SK_SHIELDWALL)) != 0 || a.is_ranged()) { 14.0 } else { 0.0 }
                        - (mv_ap as f32) * 1.2;
                    anti_chg_items.push((sc_ac, t));
                }
            }

            // (56) Gen 84 Pillar 1 + Gen 89 Step 0.1(B): Corpse & 2H-Weapon Denial (`move_occupy_corpse`)
            // Strictly gated on real enemy corpse threat (`CORPSE_SELF_RES` or live enemy Necromancer/Nachzehrer),
            // never triggered merely by friendly necromancers or non-raising undead foes.
            if !pre_spw_screen_t && !a.is_ranged() && !a.is_chief() && (a.has_shield() || dz <= 2) {
                let cf = b.corpse_tile[tu];
                let corpse_ev_veto = !standing_in_fire
                    && my_zoc == 0
                    && dz >= 1
                    && crate::policy::eval_zoc_entry_trade_ev_rs(
                        b, uid, t, dz, ap_left, mv_fat, None, false, foes, n_active_foes,
                    ).veto;
                if n_active_foes > 0 && enemy_corpse_threat(cf) && !corpse_ev_veto {
                    let sc_oc = if (cf & (CORPSE_SELF_RES | CORPSE_HIGH_WEP)) == (CORPSE_SELF_RES | CORPSE_HIGH_WEP) {
                        65.0
                    } else if (cf & CORPSE_SELF_RES) != 0 {
                        48.0
                    } else if (cf & CORPSE_HIGH_WEP) != 0 {
                        36.0
                    } else {
                        24.0
                    } + ((b.corpse_max_hp[tu] as f32) * 0.12)
                        + if ap_left >= pri_ap_t { 14.0 } else { 0.0 }
                        - (dz as f32) * if a.has_shield() { 2.0 } else { 8.0 }
                        - (mv_ap as f32) * 1.0;
                    occ_corpse_items.push((sc_oc, t));
                }
            }

            let (all_adj_melee_lower_t, hg_tile_ev_ok) = if a.has_shield()
                && !a.is_ranged()
                && !a.is_chief()
                && t_lvl > cur_lvl
                && dz >= 1
            {
                let mut n_low_t = 0i32;
                let mut any_eq_hi_t = false;
                for d0 in 0..6 {
                    let nb = b.map.neighbors[tu][d0];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - t_lvl).abs() <= 1 {
                        let eu = b.occ_actor[nb as usize] as usize;
                        let ea = &b.actors[eu];
                        if ea.alive()
                            && !ea.non_combatant()
                            && ea.side != side
                            && ea.morale != MORALE_FLEEING
                            && !ea.is_ranged()
                            && ea.has_zoc()
                        {
                            if t_lvl > b.map.levels[nb as usize] {
                                n_low_t += 1;
                            } else {
                                any_eq_hi_t = true;
                                break;
                            }
                        }
                    }
                }
                let ev_ok = !crate::policy::eval_zoc_entry_trade_ev_rs(
                    b,
                    uid,
                    t,
                    dz,
                    ap_left,
                    mv_fat,
                    None,
                    can_strike_adj_pri_t,
                    foes,
                    n_active_foes,
                ).veto;
                (n_low_t > 0 && !any_eq_hi_t, ev_ok)
            } else {
                (false, false)
            };
            let is_contested_tank_hg_tile = a.has_shield()
                && !a.is_ranged()
                && !a.is_chief()
                && t_lvl > cur_lvl
                && hg_tile_ev_ok
                && (all_adj_melee_lower_t
                    || (dz <= 2
                        && foes.iter().any(|&fi0| {
                            let fe0 = &b.actors[fi0];
                            fe0.alive()
                                && fe0.tile >= 0
                                && fe0.morale != MORALE_FLEEING
                                && !fe0.is_ranged()
                                && b.map.tile_dist(t, fe0.tile) == 1
                                && t_lvl > b.map.levels[fe0.tile as usize]
                        })));
            if used_mv_tiles.contains(&t) && !is_contested_tank_hg_tile && !(kb_self_t || kb_ally_t) {
                continue;
            }

            // (46) Engage / Surround Focus Target or Wounded HVT (prefers <=4 AP step so 2nd-action re-search can strike!)
            if !is_prev_turn_tile && !all_flee_unreach && !a.is_ranged() && !a.is_chief() && (a.has_shield() || dz <= 2) {
                for &fi in foes {
                    let fe = &b.actors[fi];
                    if (n_active_foes > 0 && fe.morale == MORALE_FLEEING)
                        || (n_active_foes == 0 && is_unreachable_fleeing_foe(b, uid, fi))
                    {
                        continue;
                    }
                    let arm_brk_heavy = arm_breaker_c && !fe.is_ranged() && (fe.body_arm + fe.head_arm) >= 200;
                    let df = b.map.tile_dist(t, fe.tile);
                    let cur_df_stage = b.map.tile_dist(a.tile, fe.tile);
                    let allow_engaged_2h_descent_stage = engaged_allies_pre >= 1
                        && (b.round == 2 || (b.round == 1 && a.wait_spent != 0))
                        && !holding_hg_c;
                    let is_r1_2h_dist2_stage = !overwhelming_mopup
                        && (b.round == 1 || allow_engaged_2h_descent_stage)
                        && my_zoc == 0
                        && dz == 0
                        && (t_lvl >= cur_lvl || allow_engaged_2h_descent_stage)
                        && !can_melee_strike_active_now
                        && !a.has_shield()
                        && !a.is_ranged()
                        && !a.is_chief()
                        && pri.max_r == 1
                        && pri_ap_t >= 6
                        && (a.perks & PERK_LONE_WOLF) == 0
                        && mv_ap <= if allow_engaged_2h_descent_stage { 6 } else { 4 }
                        && df == 2
                        && df < cur_df_stage;
                    let is_disarmed_body_chase = a.disarm_turns > 0
                        && df == 1
                        && ((a.has_skill_slot(SSID_PALE_HEAVY_STOMP) && !a.is_live_slot_root_unusable(SSID_PALE_HEAVY_STOMP))
                            || (a.has_skill_slot(SSID_PALE_RENDING_POUNCE) && !a.is_live_slot_root_unusable(SSID_PALE_RENDING_POUNCE)));
                    let is_contested_tank_hg = a.has_shield()
                        && !a.is_ranged()
                        && !a.is_chief()
                        && df == 1
                        && dz >= 1
                        && t_lvl > cur_lvl
                        && t_lvl > b.map.levels[fe.tile as usize]
                        && hg_tile_ev_ok
                        && (all_adj_melee_lower_t || dz <= 2);
                    let (kb_dislodge_fi, kb_self_fi, kb_ally_fi) = if df == 1 && a.has_shield() {
                        crate::policy::eval_shield_uphill_dislodge_and_seize_rs(
                            b,
                            uid,
                            t,
                            ap_left,
                            mv_fat,
                            fi,
                            n_active_foes,
                            overwhelming_mopup,
                        )
                    } else {
                        (false, false, false)
                    };
                    let is_kb_seize_fi = kb_dislodge_fi && (kb_self_fi || kb_ally_fi);
                    let is_foc = overwhelming_mopup
                        || is_side_focus_target(b, side, fi)
                        || fe.hp_pct() <= 0.60
                        || (fe.flags & FL_HVT_CASTER) != 0
                        || arm_brk_heavy
                        || is_r1_2h_dist2_stage
                        || is_disarmed_body_chase
                        || is_contested_tank_hg
                        || is_kb_seize_fi;
                    if !is_foc {
                        continue;
                    }
                    if ((df >= pri.min_r && df <= pri.max_r) || is_r1_2h_dist2_stage || is_disarmed_body_chase)
                        && (t_lvl - b.map.levels[fe.tile as usize]).abs() <= 1
                    {
                        let mut ally_surr = 0i32;
                        for d0 in 0..6 {
                            let nb = b.map.neighbors[fe.tile as usize][d0];
                            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                                let au = b.occ_actor[nb as usize] as usize;
                                if au != uid && b.actors[au].alive() && b.actors[au].side == side {
                                    ally_surr += 1;
                                }
                            }
                        }
                        let can_stomp_after = a.has_skill_slot(SSID_PALE_HEAVY_STOMP)
                            && !a.is_live_slot_root_unusable(SSID_PALE_HEAVY_STOMP)
                            && df == 1
                            && {
                                let (st_ap, st_fat) = a.slot_ap_fat(SSID_PALE_HEAVY_STOMP, 6, 25);
                                ap_left >= st_ap && a.can_afford_skill_fat(mv_fat + st_fat)
                            };
                        let can_pounce_after = a.has_skill_slot(SSID_PALE_RENDING_POUNCE)
                            && !a.is_live_slot_root_unusable(SSID_PALE_RENDING_POUNCE)
                            && !a.is_rooted()
                            && b.round != a.pounce_used_round
                            && df >= 1 && df <= 2
                            && {
                                let (pn_ap, pn_fat) = a.slot_ap_fat(SSID_PALE_RENDING_POUNCE, 5, 20);
                                ap_left >= pn_ap && a.can_afford_skill_fat(mv_fat + pn_fat)
                            };
                        let can_strike_now = (can_pri_atk
                            && ap_left >= pri_ap_t
                            && a.can_afford_skill_fat(mv_fat + pri_fat_t))
                            || can_stomp_after
                            || can_pounce_after;
                        let can_strike_fe_pri = can_pri_atk
                            && ap_left >= pri_ap_t
                            && a.can_afford_skill_fat(mv_fat + pri_fat_t)
                            && !pri.is_ranged
                            && df >= pri.min_r
                            && df <= pri.max_r
                            && (t_lvl - b.map.levels[fe.tile as usize]).abs() <= 1;
                        let valid_descent_focus_eng = is_kb_seize_fi
                            || is_valid_descent_focus_c(
                                b, uid, &a, &pri, t_lvl, fi, ally_surr, can_strike_fe_pri,
                            );
                        if uphill_guard_active_c && !standing_in_fire && dz_uphill_melee_t >= 1 {
                            if !can_strike_now
                                && !is_kb_seize_fi
                                && !(is_main_shield_tank && ap_left >= sw_ap_c && max_ally_surr_uphill_t >= 1)
                            {
                                continue;
                            }
                            if max_ally_surr_uphill_t == 0
                                && t_lvl < cur_lvl
                                && !((can_strike_now || is_kb_seize_fi) && valid_descent_focus_eng)
                            {
                                continue;
                            }
                        }
                        let is_imm_lethal_eng = || -> bool {
                            can_strike_now
                                && df >= pri.min_r
                                && df <= pri.max_r
                                && (fe.hp <= 22 || expected_damage_against(b, uid, fi, &pri).0 >= fe.hp as f32)
                        };
                        if pre_spw_screen_t && !is_imm_lethal_eng() {
                            continue;
                        }
                        if dz >= 1
                            && crate::policy::is_spearwall_funnel_prey(b, uid, fi, foes)
                            && !is_imm_lethal_eng()
                        {
                            continue;
                        }
                        let eng_ev_adj = if my_zoc == 0 && dz >= 1 && !standing_in_fire {
                            let tr_eng = crate::policy::eval_zoc_entry_trade_ev_rs(
                                b,
                                uid,
                                t,
                                dz,
                                ap_left,
                                mv_fat,
                                if can_strike_fe_pri { Some(fi) } else { None },
                                can_strike_now,
                                foes,
                                n_active_foes,
                            );
                            if tr_eng.veto {
                                continue;
                            }
                            (tr_eng.net_ev * 0.18).clamp(-22.0, 10.0)
                        } else {
                            0.0
                        };
                        let mut supertank_max_hc = 0i32;
                        let supertank_pin_b = if is_super_tank_c && dz >= 2 {
                            let surr_b = if (a.perks & PERK_UNDERDOG) != 0 { 0 } else { (dz - 1).max(0) * 5 };
                            let my_mdef_t = a.effective_mdef(0);
                            for d0 in 0..6 {
                                let nb = b.map.neighbors[tu][d0];
                                if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - t_lvl).abs() <= 1 {
                                    let eu = b.occ_actor[nb as usize] as usize;
                                    let ea = &b.actors[eu];
                                    if ea.alive()
                                        && ea.side != side
                                        && ea.morale != MORALE_FLEEING
                                        && !ea.is_stunned()
                                        && !ea.is_ranged()
                                    {
                                        let e_pri = AttackProfile::primary_of(ea);
                                        let lvl_b = ((b.map.levels[nb as usize] - t_lvl) as i32) * 10;
                                        let hc_est = (ea.effective_msk() + e_pri.hit_bonus + surr_b + lvl_b - my_mdef_t).clamp(5, 95);
                                        supertank_max_hc = supertank_max_hc.max(hc_est);
                                    }
                                }
                            }
                            if supertank_max_hc <= 48 {
                                (if dz >= 3 { 32.0 } else { 24.0 })
                                    + if ap_left >= sw_ap_c { 10.0 } else { 0.0 }
                            } else if ap_left >= sw_ap_c {
                                12.0
                            } else {
                                0.0
                            }
                        } else {
                            0.0
                        };
                        let supertank_press_eng_d = if is_super_tank_c
                            && press_anchor_tile >= 0
                            && n_active_melee_foes_c >= 3
                        {
                            let dst_pd = b.map.tile_dist(t, press_anchor_tile);
                            ((cur_press_d_c - dst_pd).clamp(-3, 3) as f32) * 8.5
                                + if dst_pd <= 2 {
                                    14.0
                                } else if dst_pd >= 4 {
                                    -((dst_pd - 3) as f32) * 11.0
                                } else {
                                    0.0
                                }
                        } else if has_unacted_supertank_near_press_c
                            && dz >= 2
                            && b.map.tile_dist(t, press_anchor_tile) <= 1
                        {
                            -12.0
                        } else {
                            0.0
                        };
                        // Gen 86 P0 #3: Forbid unengaged pure-melee 0-AP solo suicide rushes when no allies are engaged!
                        if my_zoc == 0 && engaged_allies_pre == 0 && n_ranged_foes == 0
                            && !can_strike_now
                            && !is_contested_tank_hg
                            && !is_kb_seize_fi
                            && !(a.has_shield() && (ap_left >= sw_ap_c || (is_super_tank_c && dz >= 2 && supertank_max_hc <= 35)))
                        {
                            continue;
                        }
                        // Round 1 Phase 1 Shield-First Defer Guard: unshielded 1-tile melee (including 4-AP 1H Hammer/Cleaver!)
                        // waits for nearby unacted Phase-1 shield tanks instead of solo-charging into an enemy melee line (>=2 foes within 5 hexes).
                        if r1_p1_defer_to_shields_c
                            && dz >= 1
                            && ally_surr == 0
                            && !fe.is_ranged()
                            && !is_imm_lethal_eng()
                        {
                            let mut melee_near_eng = 0i32;
                            for &fi_n in foes {
                                let fe_n = &b.actors[fi_n];
                                if fe_n.alive() && !fe_n.is_ranged() && fe_n.morale != MORALE_FLEEING && !fe_n.is_stunned()
                                    && b.map.tile_dist(t, fe_n.tile) <= 5
                                {
                                    melee_near_eng += 1;
                                }
                            }
                            if melee_near_eng >= 2 {
                                continue;
                            }
                        }
                        // Unshielded 1-range melee (e.g. 2H Greatsword with 6-AP attack after walking 2 tiles -> 5 AP left):
                        // in Round 1 when 0 attacks remain this turn (`!can_strike_now`), hold at `dist == 2, dz == 0` instead of
                        // stepping into `dz >= 1` for free enemy Round-2 swings; and in all rounds forbid 0-attack `dz >= 2` walks.
                        if !overwhelming_mopup
                            && !a.has_shield()
                            && !a.is_ranged()
                            && !a.is_chief()
                            && pri.max_r == 1
                            && (a.perks & PERK_LONE_WOLF) == 0
                            && my_zoc == 0
                            && !can_strike_now
                            && dz >= 1
                            && (dz >= 2
                                || t_lvl < cur_lvl
                                || dz_uphill_melee_t >= 1
                                || (b.round <= 2 && pri_ap_t >= 6)
                                || (b.round <= 2 && ally_surr == 0 && n_unengaged_shields_c >= 1))
                        {
                            continue;
                        }
                        if is_unshielded_solo_dive(t, fi, dz, can_strike_now)
                            || is_reckless_shield_dive(t, fe, dz, can_strike_now)
                        {
                            continue;
                        }
                        // Gen 86.1 High-Ground Line Lock: forbid solo downhill/flat charges ahead of our defended ridge unless executing a same-turn lethal!
                        if holding_hg_c && (t_lvl as i32) <= min_ally_lvl_c
                            && !exempt_hg_lock_engaged
                            && !is_kb_seize_fi
                            && !(can_strike_now && (fe.hp <= 25 || fe.hp_pct() <= 0.40))
                        {
                            continue;
                        }
                        // Bannerman flank-drift & late-game orbit guard: never chase a lone flank enemy >4 hexes
                        // from the melee anchor, and when already in strike range (or on post-attack leftover AP),
                        // prune 0-attack / aura-degrading orbit moves that abandon +3 AP teammate clusters.
                        let ban_eng_d = if is_banner_or_insp_c {
                            if anc_cnt_c >= 2
                                && anc_tile_c >= 0
                                && b.map.tile_dist(t, anc_tile_c) > 4
                                && b.map.tile_dist(t, anc_tile_c) > cur_anc_d_c
                                && !(can_strike_now && fe.hp <= 25)
                            {
                                continue;
                            }
                            let t_ban_e = eval_banner_aura(t);
                            if !standing_in_fire && can_melee_strike_active_now {
                                if !can_strike_now && t_ban_e.inspired_allies <= cur_ban_c.inspired_allies + 1 {
                                    continue;
                                }
                                if t_ban_e.inspired_allies < cur_ban_c.inspired_allies && t_lvl <= cur_lvl {
                                    continue;
                                }
                            }
                            if !standing_in_fire
                                && a.ap < pri.ap_cost
                                && min_foe_d <= pri.max_r
                                && t_ban_e.inspired_allies <= cur_ban_c.inspired_allies
                            {
                                continue;
                            }
                            (t_ban_e.score - cur_ban_c.score) * 1.6
                        } else {
                            0.0
                        };
                        // Reach-2 Polearm/Bannerman turn-order discipline: forbid non-lethal ZoC dives and unscreened dist-2 parking vs unacted enemy melee!
                        let is_unsh_reach2_e = !a.has_shield() && !a.is_ranged() && !a.is_chief() && pri.max_r >= 2;
                        let mut reach2_eng_pen = 0.0f32;
                        if is_unsh_reach2_e {
                            if dz > 0 && !(can_strike_now && fe.hp <= 25) {
                                continue;
                            }
                            let (unact2_e, pend2_e) = reach2_tile_turn_exposure(b, uid, t, foes);
                            if !can_strike_now && pend2_e > 0 {
                                continue;
                            }
                            if b.round <= 2 && engaged_allies_pre == 0 && unact2_e > 0 && fe.hp > 25 {
                                continue;
                            }
                            if unact2_e > 0 {
                                reach2_eng_pen = (unact2_e as f32) * 36.0;
                            }
                            if !(can_strike_now && fe.hp <= 25) {
                                reach2_eng_pen += enemy_aoe_reach2_exposure_penalty(b, uid, t, foes);
                            }
                        }
                        let lw_eng_d = if (a.perks & PERK_LONE_WOLF) != 0 {
                            if b.tile_satisfies_own_lone_wolf(uid, t) { 16.0 } else { -16.0 }
                        } else if b.tile_breaks_allied_lone_wolf(uid, t) {
                            -22.0
                        } else {
                            0.0
                        };
                        let step4_b = if mv_ap <= 4 && ap_left >= 4 { 18.0 } else { 0.0 };
                        let r1_stage_lane_b = if is_r1_2h_dist2_stage {
                            let mut open_bridges = 0i32;
                            for d0 in 0..6 {
                                let nb_b = b.map.neighbors[tu][d0];
                                if nb_b >= 0
                                    && b.occ_actor[nb_b as usize] < 0
                                    && b.map.static_blocked[nb_b as usize] == 0
                                    && b.map.tile_dist(nb_b, fe.tile) == 1
                                    && (b.map.levels[nb_b as usize] - t_lvl).abs() <= 1
                                    && (b.map.levels[nb_b as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
                                {
                                    open_bridges += 1;
                                }
                            }
                            if open_bridges == 0 {
                                continue;
                            }
                            12.0 + (open_bridges.min(2) as f32) * 8.0
                        } else {
                            0.0
                        };
                        let arm_eng_b = if arm_brk_heavy { 34.0 + if ally_surr >= 1 { 14.0 } else { 0.0 } } else { 0.0 };
                        let pin_wait_synergy = dz >= 1
                            && ally_surr == 0
                            && !a.is_ranged()
                            && !a.is_chief()
                            && crate::policy::can_zero_risk_surround_wait_rs(b, uid, t, ap_left, foes);
                        let landing_pen_e = risk.cost(b, t, 18.0);
                        let uphill_eng_pen = if uphill_guard_active_c && !standing_in_fire && dz_uphill_melee_t >= 1 {
                            (dz_uphill_melee_t as f32)
                                * if max_ally_surr_uphill_t == 0 {
                                    if a.has_shield() { 20.0 } else { 26.0 }
                                } else if a.has_shield() {
                                    10.0
                                } else {
                                    14.0
                                }
                        } else {
                            0.0
                        };
                        let descent_eng_pen = if !a.is_ranged()
                            && !a.is_chief()
                            && my_zoc == 0
                            && !overwhelming_mopup
                            && n_active_foes >= 3
                            && !standing_in_fire
                            && t_lvl < cur_lvl
                            && min_foe_d <= 4
                            && ally_surr == 0
                            && !valid_descent_focus_eng
                            && !is_r1_2h_dist2_stage
                        {
                            16.0
                        } else {
                            0.0
                        };
                        let kb_seize_eng_b = if kb_dislodge_fi && kb_self_fi {
                            26.0
                        } else if kb_dislodge_fi && kb_ally_fi {
                            18.0
                        } else {
                            0.0
                        };
                        let cede_hill_eng_pen = if ceding_reachable_hill_t && !(df == 1 && is_imm_lethal_eng()) {
                            36.0
                        } else {
                            0.0
                        };
                        let sc = (if is_side_focus_target(b, side, fi) { 30.0 } else { 16.0 })
                            + (ally_surr as f32) * 12.0
                            + (if can_strike_now { 24.0 } else { 0.0 })
                            + (if pin_wait_synergy { 22.0 } else { 0.0 })
                            + (if is_contested_tank_hg { 48.0 } else { 0.0 })
                            + kb_seize_eng_b
                            + step4_b
                            + r1_stage_lane_b
                            + arm_eng_b
                            + supertank_pin_b
                            + supertank_press_eng_d
                            + lw_eng_d
                            + ban_eng_d
                            + eng_ev_adj
                            - uphill_eng_pen
                            - cede_hill_eng_pen
                            - descent_eng_pen
                            - reach2_eng_pen
                            - landing_pen_e
                            + ((t_lvl - b.map.levels[fe.tile as usize]) as f32) * 8.0
                            - (mv_ap as f32) * 1.2;
                        if sc > 18.0 {
                            let eng_base_prio: i16 = if pin_wait_synergy || is_contested_tank_hg {
                                93
                            } else if is_kb_seize_fi {
                                92
                            } else {
                                84
                            };
                            eng_items.push((sc - ally_corpse_tiebreak(b.corpse_tile[tu]), t, fi as i16, eng_base_prio));
                        }
                    }
                }
            }

            // (47) Tactical Retreat / Downhill-Lure Perimeter / Chokepoint
            // Reload/Shot AP discipline for Crossbows & Handgonnes: when not under immediate <=2-hex melee breach,
            // never propose a full-AP retreat that starves same-turn Reload (when unloaded) or Shot (when loaded)!
            let xbow_ret_ap_ok = if ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0) && a.ammo > 0 {
                if (a.flags & FL_IS_LOADED) == 0 && (a.skills & SK_RELOAD) != 0 {
                    let is_fa_r = (a.flags2 & FL2_HAS_FIREARM) != 0;
                    let (rl_ap_r, _) = a.slot_ap_fat(
                        if is_fa_r { SSID_RELOAD_HANDGONNE } else { SSID_RELOAD },
                        if is_fa_r { 6 } else { 4 },
                        15,
                    );
                    cur_rng_threat_w > 0.0 || ap_left >= rl_ap_r
                } else if (a.flags & FL_IS_LOADED) != 0 {
                    cur_rng_threat_w > 0.0 || ap_left >= pri.ap_cost
                } else {
                    true
                }
            } else {
                true
            };
            let has_fast_rusher_pin = cur_rng_threat_w > 0.0
                && foes.iter().any(|&fi| {
                    let fe = &b.actors[fi];
                    !fe.is_ranged()
                        && fe.morale != MORALE_FLEEING
                        && (fe.ap_max >= 10 || (fe.flags & FL_BEAST) != 0)
                        && zoc_count_at(b, fe.tile, fe.side) == 0
                });
            if dz == 0
                && !pre_spw_screen_t
                && xbow_ret_ap_ok
                && !(!has_fast_rusher_pin && client_rejects_ranged_cov_or_ret(t, rg.best_ap[tu], false, false))
            {
                let mut nm = 99i32;
                let mut exact_uphill_bait = false;
                let mut inside_uphill_trap = false;
                for &fi in foes {
                    let fe = &b.actors[fi];
                    let df = b.map.tile_dist(t, fe.tile);
                    nm = nm.min(df);
                    if !fe.is_ranged() && b.map.levels[fe.tile as usize] > t_lvl {
                        let req = if fe.pri_max_r >= 2 { 3 } else { 2 };
                        if df < req {
                            inside_uphill_trap = true;
                        } else if df == req
                            && !a.is_ranged()
                            && !a.is_chief()
                            && !fe.is_stunned()
                            && !fe.is_rooted()
                            && zoc_count_at(b, fe.tile, fe.side) == 0
                        {
                            exact_uphill_bait = true;
                        }
                    }
                }
                if engaged_allies_pre >= 1 && nm > min_foe_d {
                    exact_uphill_bait = false;
                }
                if !inside_uphill_trap && !empty_hill_trap_t {
                    let mut adj_blk = 0i32;
                    for d0 in 0..6 {
                        let nb = b.map.neighbors[tu][d0];
                        if nb < 0 || b.map.static_blocked[nb as usize] != 0 {
                            adj_blk += 1;
                        }
                    }
                    let mut has_ally_within_2 = false;
                    let mut has_elev_ally_within_2 = false;
                    for j in 0..b.n_actors {
                        if j == uid { continue; }
                        let al = &b.actors[j];
                        if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.tile >= 0 {
                            if b.map.tile_dist(t, al.tile) <= 2 {
                                has_ally_within_2 = true;
                                if (b.map.levels[al.tile as usize] as i32) >= min_ally_lvl_c + 1 {
                                    has_elev_ally_within_2 = true;
                                }
                            }
                        }
                    }
                    let dst_rng_threat_w = rng_threat_c.as_ref().map_or(0.0, |tm| tm.weighted_penalty(t));
                    let ranged_safe_row2_now = a.is_ranged()
                        && !a.is_chief()
                        && cur_adj_eng_ally
                        && cur_rng_threat_w <= 0.0;
                    let ranged_threat_kite = a.is_ranged()
                        && !ranged_safe_row2_now
                        && ((cur_rng_threat_w > 0.0 && dst_rng_threat_w < cur_rng_threat_w)
                            || (a.hp_pct() <= 0.50 && n_ranged_foes > 0 && nm > min_foe_d));
                    let ranged_keep_shot_ok = !(a.is_ranged()
                        && !is_ranged_ammo_depleted(&a)
                        && has_ranged_shot_now
                        && cur_rng_threat_w <= 0.0)
                        || has_ranged_target_from(t);
                    let banner_safe_hold_no_kite = is_banner_or_insp_c
                        && my_zoc == 0
                        && (overwhelming_mopup
                            || (a.body_arm >= 90 && a.hp_pct() >= 0.45 && cur_rng_threat_w <= 0.0));
                    let cur_melee_ret_th = if !a.is_ranged() && !a.is_chief() && my_zoc == 0 {
                        crate::policy::estimate_post_swap_incoming_threat_rs(b, uid, a.tile, usize::MAX, -1, foes).0
                    } else {
                        0.0
                    };
                    let melee_ev_kite_need = if a.is_chief() {
                        a.hp_pct() <= 0.62
                    } else if !a.is_ranged() {
                        let eff_cur_th = cur_melee_ret_th
                            + if n_ranged_foes > 0 && !a.has_shield() && a.body_arm <= 70 {
                                (n_ranged_foes.min(3) as f32) * 8.0
                            } else {
                                0.0
                            };
                        if eff_cur_th >= (a.hp as f32) * 0.35 {
                            let dst_melee_ret_th = crate::policy::estimate_post_swap_incoming_threat_rs(
                                b, uid, t, usize::MAX, -1, foes,
                            ).0;
                            dst_melee_ret_th < cur_melee_ret_th * 0.70 - 1.5
                                || (cur_melee_ret_th <= 0.0 && nm > min_foe_d)
                        } else {
                            false
                        }
                    } else {
                        false
                    };
                    let low_hp_kite = ((!a.is_ranged()
                        && !banner_safe_hold_no_kite
                        && melee_ev_kite_need
                        && nm > min_foe_d
                        && nm <= 8)
                        || (ranged_threat_kite && nm <= 9))
                        && ranged_keep_shot_ok;
                    let flat_retreat_breaks_line = !holding_hg_c
                        && t_lvl <= cur_lvl
                        && (front_ally_melee_d < min_foe_d
                            || (anc_cnt_c >= 2 && anc_tile_c >= 0 && b.map.tile_dist(t, anc_tile_c) > cur_anc_d_c));
                    let healthy_melee_kite = !a.is_ranged() && !is_bannerman_c && a.hp_pct() > 0.62
                        && b.round <= 2 && n_ranged_foes == 0 && engaged_allies_pre == 0
                        && (3..=6).contains(&min_foe_d) && nm > min_foe_d && nm <= min_foe_d + 2
                        && (t_lvl > cur_lvl || has_ally_within_2)
                        && !flat_retreat_breaks_line
                        && !(is_unsh_reach2_c
                            && n_front1_allies_c >= 2
                            && anc_cnt_c >= 2
                            && anc_tile_c >= 0
                            && b.map.tile_dist(t, anc_tile_c) > 3);
                    let hg_regroup = holding_hg_c && engaged_allies_pre == 0 && (cur_lvl as i32) <= min_ally_lvl_c
                        && nm > min_foe_d && (t_lvl > cur_lvl || has_elev_ally_within_2);
                    let choke_or_lure = exact_uphill_bait
                        || (!a.is_ranged()
                            && engaged_allies_pre == 0
                            && nm <= min_foe_d
                            && adj_blk >= 2
                            && t_lvl >= cur_lvl
                            && (2..=4).contains(&nm));
                    let ret_cohesion_ok = !(non_lw_melee_c
                        && a.hp_pct() > 0.62
                        && anc_cnt_c >= 2
                        && ((b.map.tile_dist(t, anc_tile_c) > 4 && b.map.tile_dist(t, anc_tile_c) > cur_anc_d_c)
                            || (a.has_shield() && min_backline_foe_d_c < 99 && nm > min_foe_d && nm > min_backline_foe_d_c)));
                    let fire_escape_r = a.exposed_to_tile_fire()
                        && a.tile >= 0
                        && b.fire_tile_turns[a.tile as usize] > 0
                        && b.fire_tile_turns[t as usize] == 0;
                    let rescued_now_r = a.rot_rescued_round != 0 && a.rot_rescued_round == b.round;
                    let post_rescue_stepback_b = if !a.is_ranged()
                        && !a.is_chief()
                        && !a.is_summon()
                        && my_zoc == 0
                        && (rescued_now_r || a.hp_pct() <= 0.62)
                    {
                        let cur_th = crate::policy::estimate_post_swap_incoming_threat_rs(
                            b, uid, a.tile, usize::MAX, -1, foes,
                        ).0;
                        if rescued_now_r || cur_th >= (a.hp as f32) * 0.40 {
                            let dst_th = crate::policy::estimate_post_swap_incoming_threat_rs(
                                b, uid, t, usize::MAX, -1, foes,
                            ).0;
                            if dst_th < cur_th * 0.60 - 2.0 { 28.0 } else { 0.0 }
                        } else {
                            0.0
                        }
                    } else {
                        0.0
                    };
                    if fire_escape_r || post_rescue_stepback_b > 0.0 || (!is_prev_turn_tile && ret_cohesion_ok && (low_hp_kite || healthy_melee_kite || hg_regroup || choke_or_lure)) {
                        let landing_pen_r = risk.cost(b, t, 18.0);
                        let ranged_ret_b = if a.is_ranged() && ranged_threat_kite {
                            (cur_rng_threat_w - dst_rng_threat_w).max(0.0)
                                + if has_ranged_target_from(t) { 18.0 } else { 0.0 }
                                - ((nm - pri.max_r).max(0) as f32) * 5.0
                        } else if low_hp_kite {
                            ((nm - min_foe_d) as f32) * 16.0
                        } else if healthy_melee_kite {
                            ((nm - min_foe_d) as f32) * 14.0
                        } else {
                            0.0
                        };
                        let sc = (if fire_escape_r { 26.0 } else { 0.0 })
                            + post_rescue_stepback_b
                            + (if exact_uphill_bait { 28.0 } else { 0.0 })
                            + ranged_ret_b
                            + (if hg_regroup { 24.0 + ((nm - min_foe_d) as f32) * 6.0 } else { 0.0 })
                            + (if adj_blk >= 2 { 14.0 } else { 0.0 })
                            + ((t_lvl - cur_lvl) as f32) * 10.0
                            - (mv_ap as f32) * 0.8
                            - landing_pen_r;
                        if sc > 14.0 {
                            ret_items.push((sc - ally_corpse_tiebreak(b.corpse_tile[tu]), t));
                        }
                    }
                }
            }

            // (48) Shieldwall Line Adjacency / Fragile-Ally Screen (respects High-Ground Line Lock & anchors high-ground crest!)
            let scr_uphill_blocked = uphill_guard_active_c
                && !standing_in_fire
                && (empty_hill_trap_t
                    || (dz_uphill_melee_t >= 1 && (ap_left < sw_ap_c || (!a.has_shield() && ap_left < pri_ap_t))));
            let scr_ev_veto = !standing_in_fire
                && my_zoc == 0
                && dz >= 1
                && crate::policy::eval_zoc_entry_trade_ev_rs(
                    b,
                    uid,
                    t,
                    dz,
                    ap_left,
                    mv_fat,
                    None,
                    ap_left >= pri_ap_t && a.can_afford_skill_fat(mv_fat + pri_fat_t),
                    foes,
                    n_active_foes,
                ).veto;
            if !is_prev_turn_tile
                && !pre_spw_screen_t
                && !scr_uphill_blocked
                && !scr_ev_veto
                && !a.is_ranged()
                && dz <= 1
                && !(holding_hg_c && (t_lvl as i32) <= min_ally_lvl_c)
            {
                let mut adj_sw_ally = 0i32;
                let mut screens_fragile: i16 = -1;
                for d0 in 0..6 {
                    let nb = b.map.neighbors[tu][d0];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let au = b.occ_actor[nb as usize] as usize;
                        if au != uid && b.actors[au].alive() && b.actors[au].side == side {
                            let al = &b.actors[au];
                            if al.has_shield() && (al.effects & EFF_SHIELDWALL) != 0 {
                                let sw_line_ok = if dz == 0 && engaged_allies_pre >= 1 {
                                    let mut t_md = 99i32;
                                    let mut al_md = 99i32;
                                    for &fi_sw in foes {
                                        let fe_sw = &b.actors[fi_sw];
                                        if fe_sw.tile >= 0 && !fe_sw.is_ranged() && !(n_active_foes > 0 && fe_sw.morale == MORALE_FLEEING) {
                                            t_md = t_md.min(b.map.tile_dist(t, fe_sw.tile));
                                            al_md = al_md.min(b.map.tile_dist(al.tile, fe_sw.tile));
                                        }
                                    }
                                    t_md <= al_md
                                } else {
                                    true
                                };
                                if sw_line_ok {
                                    adj_sw_ally += 1;
                                }
                            }
                            if (a.has_shield() || pri.max_r <= 1)
                                && (al.is_chief() || al.is_ranged() || al.hp_pct() <= 0.55 || (holding_hg_c && !al.has_shield()))
                                && ((al.perks & PERK_LONE_WOLF) == 0 || al.hp_pct() <= 0.30)
                                && screens_fragile < 0
                            {
                                // Must stand strictly closer to nearest foe than the fragile ally AND `al` must face a genuine unscreened threat!
                                let mut d_me = 99i32;
                                let mut d_al = 99i32;
                                let mut has_unscreened_melee_threat_al = zoc_count_at(b, al.tile, side) >= 1;
                                for &fi in foes {
                                    let fe_s = &b.actors[fi];
                                    let d_t_fe = b.map.tile_dist(t, fe_s.tile);
                                    let d_al_fe = b.map.tile_dist(al.tile, fe_s.tile);
                                    d_me = d_me.min(d_t_fe);
                                    d_al = d_al.min(d_al_fe);
                                    if !has_unscreened_melee_threat_al
                                        && !fe_s.is_ranged()
                                        && fe_s.morale != MORALE_FLEEING
                                        && !fe_s.is_stunned()
                                        && d_al_fe <= 3
                                    {
                                        let other_closer_melee = (0..b.n_actors).any(|k| {
                                            if k == uid || k == au { return false; }
                                            let ak = &b.actors[k];
                                            ak.alive()
                                                && !ak.non_combatant()
                                                && ak.side == side
                                                && !ak.is_ranged()
                                                && !ak.is_chief()
                                                && ak.hp_pct() >= 0.45
                                                && ak.tile >= 0
                                                && b.map.tile_dist(ak.tile, fe_s.tile) < d_al_fe
                                                && b.map.tile_dist(ak.tile, al.tile) <= 3
                                        });
                                        if !other_closer_melee {
                                            has_unscreened_melee_threat_al = true;
                                        }
                                    }
                                }
                                let rng_screen_need = a.has_shield() && n_ranged_foes > 0 && al.hp_pct() <= 0.55;
                                let crest_screen_ok = holding_hg_c && a.has_shield() && (t_lvl as i32) >= min_ally_lvl_c + 1 && d_me <= 7;
                                if d_me < d_al
                                    && ((d_me <= 3 && (has_unscreened_melee_threat_al || rng_screen_need || al.is_chief()))
                                        || crest_screen_ok)
                                {
                                    screens_fragile = au as i16;
                                }
                            }
                        }
                    }
                }
                let heavy_tank_backtrack_screen = ((is_super_tank_c
                    || (a.has_shield() && a.hp_pct() >= 0.70 && (a.body_arm as i32 + a.head_arm as i32) >= 260))
                    && press_anchor_tile >= 0
                    && dz == 0
                    && b.map.tile_dist(t, press_anchor_tile) > cur_press_d_c
                    && !(screens_fragile >= 0 && b.actors[screens_fragile as usize].is_chief()))
                    || (a.has_shield()
                        && engaged_allies_pre >= 1
                        && press_anchor_tile >= 0
                        && dz == 0
                        && b.map.tile_dist(t, press_anchor_tile) >= cur_press_d_c
                        && screens_fragile < 0);
                if !heavy_tank_backtrack_screen && ((a.has_shield() && adj_sw_ally >= 1) || screens_fragile >= 0) {
                    let hg_crest_b = if holding_hg_c && (t_lvl as i32) >= min_ally_lvl_c + 1 { 14.0 } else { 0.0 };
                    let landing_pen_s = risk.cost(b, t, 18.0);
                    let sc = (adj_sw_ally as f32) * 18.0
                        + (if screens_fragile >= 0 { 26.0 } else { 0.0 })
                        + (if a.has_shield() && ap_left >= 4 { 12.0 } else { 0.0 })
                        + hg_crest_b
                        + ((t_lvl - cur_lvl) as f32) * 8.0
                        - (mv_ap as f32) * 0.8
                        - landing_pen_s;
                    if sc > 16.0 {
                        scr_items.push((sc - ally_corpse_tiebreak(b.corpse_tile[tu]), t, screens_fragile));
                    }
                }
            }
        }
        // B4: In overwhelming endgame mop-up, emit a full-AP distance-closing chase candidate into `eng_items`
        // when no immediate engagement tile is in reach (and ranged units don't already have a shot).
        // Preserve early/mid pre-contact high-ground ridge holds (`test_g86_hotfix_davkul_high_ground_line_lock`).
        let pre_contact_ridge_hold_b4 = b.round <= 6
            && engaged_allies_pre == 0
            && n_elev_c >= 2
            && n_active_foes >= 2
            && n_ranged_foes <= n_ranged_allies_c
            && n_priest_foes_c == 0
            && !has_orc_charger_threat;
        if overwhelming_mopup
            && !pre_contact_ridge_hold_b4
            && !all_flee_unreach
            && my_zoc == 0
            && !a.is_chief()
            && eng_items.is_empty()
            && !(a.is_ranged() && has_ranged_shot_now)
        {
            let mut cur_chase_d = 99i32;
            for &fi in foes {
                let fe = &b.actors[fi];
                if !fe.alive()
                    || fe.tile < 0
                    || (n_active_foes > 0 && fe.morale == MORALE_FLEEING)
                    || (n_active_foes == 0 && is_unreachable_fleeing_foe(b, uid, fi))
                {
                    continue;
                }
                cur_chase_d = cur_chase_d.min(b.map.tile_dist(a.tile, fe.tile));
            }
            if cur_chase_d < 99 {
                let mut best_chase: Option<(f32, i16, i16, i16)> = None;
                for ri in 0..rg.n_reach {
                    let t = rg.reachable[ri];
                    if t == a.tile
                        || b.is_root_turn_prev_tile(uid, t)
                        || used_mv_tiles.contains(&t)
                        || crate::policy::is_allied_active_spearwall_killzone_hex(b, uid, t, foes)
                        || crate::policy::is_pre_spearwall_forward_screen_hex(b, uid, t, foes)
                    {
                        continue;
                    }
                    let tu = t as usize;
                    if a.exposed_to_tile_fire() && b.fire_tile_turns[tu] > 0 {
                        continue;
                    }
                    if is_bannerman_c
                        && anc_cnt_c >= 2
                        && anc_tile_c >= 0
                        && b.map.tile_dist(t, anc_tile_c) > 4
                        && b.map.tile_dist(t, anc_tile_c) > cur_anc_d_c
                    {
                        continue;
                    }
                    let dz = zoc_count_at(b, t, side);
                    if a.is_ranged() || pri.max_r >= 2 {
                        if dz > 0 {
                            continue;
                        }
                    } else if !a.has_shield() && dz > 2 {
                        continue;
                    }
                    let mut dst_chase_d = 99i32;
                    let mut near_fi: i16 = -1;
                    for &fi in foes {
                        let fe = &b.actors[fi];
                        if !fe.alive()
                            || fe.tile < 0
                            || (n_active_foes > 0 && fe.morale == MORALE_FLEEING)
                            || (n_active_foes == 0 && is_unreachable_fleeing_foe(b, uid, fi))
                        {
                            continue;
                        }
                        let d_fe = b.map.tile_dist(t, fe.tile);
                        if d_fe < dst_chase_d {
                            dst_chase_d = d_fe;
                            near_fi = fi as i16;
                        }
                    }
                    let gain_d = cur_chase_d - dst_chase_d;
                    let rng_gains_shot = a.is_ranged() && !is_ranged_ammo_depleted(&a) && has_ranged_target_from(t);
                    if near_fi < 0 || (gain_d <= 0 && !rng_gains_shot) {
                        continue;
                    }
                    let mv_ap = a.net_move_ap(rg.best_ap[tu], rg.best_steps[tu]);
                    let ap_left = a.ap - mv_ap;
                    if dz >= 1 && !standing_in_fire {
                        let can_strike_ch = !a.is_ranged()
                            && a.disarm_turns == 0
                            && ap_left >= pri.ap_cost
                            && a.can_afford_skill_fat(a.actor_move_fatigue(rg.best_fat[tu]) + pri.fat_cost)
                            && dst_chase_d >= pri.min_r
                            && dst_chase_d <= pri.max_r;
                        if crate::policy::eval_zoc_entry_trade_ev_rs(
                            b,
                            uid,
                            t,
                            dz,
                            ap_left,
                            a.actor_move_fatigue(rg.best_fat[tu]),
                            if can_strike_ch && near_fi >= 0 { Some(near_fi as usize) } else { None },
                            can_strike_ch,
                            foes,
                            n_active_foes,
                        ).veto {
                            continue;
                        }
                    }
                    let sc_ch = if a.is_ranged() {
                        (gain_d.max(0) as f32) * 14.0
                            + if rng_gains_shot {
                                30.0 + if ap_left >= pri.ap_cost { 20.0 } else { 0.0 }
                            } else {
                                0.0
                            }
                            - (mv_ap as f32) * 0.5
                    } else {
                        (gain_d as f32) * 16.0
                            + if dst_chase_d <= pri.max_r { 18.0 } else { 0.0 }
                            + if ap_left >= pri.ap_cost { 10.0 } else { 0.0 }
                            - (mv_ap as f32) * 0.4
                    } - ally_corpse_tiebreak(b.corpse_tile[tu]);
                    if best_chase.map_or(true, |bc| sc_ch > bc.0) {
                        best_chase = Some((sc_ch, t, near_fi, 84));
                    }
                }
                if let Some(bc) = best_chase {
                    eng_items.push(bc);
                }
            }
        }
        eng_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        let mut n_eng = 0usize;
        for &(_, t, fu, eng_base_prio) in &eng_items {
            if n_eng >= 2 { break; }
            let tile_free = !used_mv_tiles.contains(&t);
            if tile_free || eng_base_prio >= 92 {
                if !tile_free {
                    alts.retain(|c| !((c.kind == 15 || c.kind == 16) && c.dest_tile == t));
                }
                push_cand_dedup(alts, CandidateAction { kind: MOVE_ENGAGE_KIND, slot_idx: -1, dest_tile: t, target_uid: fu, prio_q: eng_base_prio - (n_eng as i16) * 6 });
                if tile_free {
                    used_mv_tiles.push(t);
                }
                n_eng += 1;
            }
        }
        ret_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        let mut n_ret = 0usize;
        for &(_, t) in &ret_items {
            if n_ret >= 2 { break; }
            if !used_mv_tiles.contains(&t) {
                push_cand_dedup(alts, CandidateAction { kind: MOVE_RETREAT_KIND, slot_idx: -1, dest_tile: t, target_uid: -1, prio_q: 80 - (n_ret as i16) * 6 });
                used_mv_tiles.push(t);
                n_ret += 1;
            }
        }
        scr_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        let mut n_scr = 0usize;
        for &(_, t, au) in &scr_items {
            if n_scr >= 2 { break; }
            if !used_mv_tiles.contains(&t) {
                push_cand_dedup(alts, CandidateAction { kind: MOVE_SCREEN_KIND, slot_idx: -1, dest_tile: t, target_uid: au, prio_q: 81 - (n_scr as i16) * 6 });
                used_mv_tiles.push(t);
                n_scr += 1;
            }
        }
        step_atk_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)).then(x.2.cmp(&y.2)));
        let sa_pri_slot = pri_slot_idx.map_or(-1, |i| i as i8);
        let sa_base_prio: i16 = if pri.is_ranged && engaged_allies_pre >= 1 && !cur_adj_eng_ally && cur_ally_blk_cnt_c > 0 {
            95
        } else {
            92
        };
        let mut sa_seen: Vec<(i16, i16)> = Vec::with_capacity(2);
        for &(_, t, fu, premature_sa) in &step_atk_items {
            if sa_seen.len() >= 2 { break; }
            if !sa_seen.iter().any(|&(st, sf)| st == t && sf == fu) {
                let mut pq = sa_base_prio - (sa_seen.len() as i16) * 6;
                if premature_sa {
                    pq = pq.min(84);
                }
                push_cand_dedup(alts, CandidateAction { kind: STEP_AND_ATTACK_KIND, slot_idx: sa_pri_slot, dest_tile: t, target_uid: fu, prio_q: pq });
                sa_seen.push((t, fu));
            }
        }
        anti_chg_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        let mut ac_picked: Vec<i16> = Vec::with_capacity(2);
        for &(_, t) in &anti_chg_items {
            if ac_picked.len() >= 2 { break; }
            if ac_picked.is_empty() || b.map.tile_dist(ac_picked[0], t) >= 2 {
                push_cand_dedup(alts, CandidateAction { kind: MOVE_ANTI_CHARGE_KIND, slot_idx: -1, dest_tile: t, target_uid: -1, prio_q: 90 - (ac_picked.len() as i16) * 6 });
                ac_picked.push(t);
            }
        }
        occ_corpse_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        let mut oc_picked: Vec<i16> = Vec::with_capacity(2);
        for &(_, t) in &occ_corpse_items {
            if oc_picked.len() >= 2 { break; }
            if !oc_picked.contains(&t) {
                push_cand_dedup(alts, CandidateAction { kind: MOVE_OCCUPY_CORPSE_KIND, slot_idx: -1, dest_tile: t, target_uid: -1, prio_q: 91 - (oc_picked.len() as i16) * 6 });
                oc_picked.push(t);
            }
        }
    } else if standing_in_fire && my_zoc == 0 && !a.is_rooted() && a.ap >= 1 {
        // Low-AP (`1..=3 AP`) exception strictly for evacuating an active fire tile:
        // let `compute_reachable` judge actual path AP/fatigue cost (including 1-AP reduced-cost
        // stepping and ally pass-through), without unlocking generic low-AP moves or inflating K.
        let rg = compute_reachable(b, uid, a.ap);
        let cur_lvl = b.map.levels[a.tile as usize];
        let mut safe_fire_ret: Vec<(f32, i16)> = Vec::new();
        let mut zoc_fire_ret: Vec<(f32, i16)> = Vec::new();
        for ri in 0..rg.n_reach {
            let t = rg.reachable[ri];
            let tu = t as usize;
            if t == a.tile || harmful_ground(b, &a, t) {
                continue;
            }
            let dz = zoc_count_at(b, t, side);
            if dz > 0 && (a.is_ranged() || a.is_chief() || (!a.has_shield() && dz > 1) || dz > 2) {
                continue;
            }
            let t_lvl = b.map.levels[tu];
            let mv_ap = a.net_move_ap(rg.best_ap[tu], rg.best_steps[tu]);
            let mut nm = 99i32;
            for &fi in foes {
                nm = nm.min(b.map.tile_dist(t, b.actors[fi].tile));
            }
            let sc = 26.0
                + ((t_lvl - cur_lvl) as f32) * 10.0
                - (mv_ap as f32) * 0.8
                - (dz as f32) * 12.0
                + if a.is_ranged() || a.is_chief() { ((nm - min_foe_d).clamp(-2, 3) as f32) * 3.0 } else { 0.0 }
                - ally_corpse_tiebreak(b.corpse_tile[tu]);
            if dz == 0 {
                safe_fire_ret.push((sc, t));
            } else {
                zoc_fire_ret.push((sc, t));
            }
        }
        // Keep a safe high-ground exit when available. Emergency descent is permitted only off fire.
        if safe_fire_ret.iter().any(|&(_, t)| b.map.levels[t as usize] >= cur_lvl) {
            safe_fire_ret.retain(|&(_, t)| b.map.levels[t as usize] >= cur_lvl);
        }
        let chosen = if !safe_fire_ret.is_empty() { &mut safe_fire_ret } else { &mut zoc_fire_ret };
        chosen.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        let mut n_ret = 0usize;
        for &(_, t) in chosen.iter() {
            if n_ret >= 2 { break; }
            push_cand_dedup(
                alts,
                CandidateAction {
                    kind: MOVE_RETREAT_KIND,
                    slot_idx: -1,
                    dest_tile: t,
                    target_uid: -1,
                    prio_q: 84 - (n_ret as i16) * 6,
                },
            );
            n_ret += 1;
        }
    } else if my_zoc == 0
        && !a.is_rooted()
        && !active_stance_lock
        && a.is_ranged()
        && !a.is_chief()
        && !is_ranged_ammo_depleted(&a)
        && engaged_allies_pre >= 1
        && (2..=3).contains(&a.ap)
    {
        // Post-shot+reload free 2-3 AP Row-2 approach exception:
        // After a Crossbowman fires (3 AP) + reloads (4 AP) = 7 AP, 2 AP remain (too little to shoot or reload again,
        // but enough for 1 flat step forward toward an engaged frontline ally's Row-2 shoulder-shoot pocket).
        let is_unloaded_rl = ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0)
            && (a.flags & FL_IS_LOADED) == 0
            && (a.skills & SK_RELOAD) != 0
            && a.ammo > 0;
        let rl_req = if is_unloaded_rl {
            let is_fa_l = (a.flags2 & FL2_HAS_FIREARM) != 0;
            a.slot_ap_fat(
                if is_fa_l { SSID_RELOAD_HANDGONNE } else { SSID_RELOAD },
                if is_fa_l { 6 } else { 4 },
                15,
            )
            .0
        } else {
            99
        };
        let cannot_shoot_or_rl_now = if is_unloaded_rl {
            a.ap < rl_req
        } else {
            a.ap < pri.ap_cost || !has_ranged_shot_now
        };
        if cannot_shoot_or_rl_now {
            let mut eng_front_tiles: Vec<i16> = Vec::new();
            let mut front_melee_d_l = 99i32;
            for j in 0..b.n_actors {
                if j == uid { continue; }
                let al = &b.actors[j];
                if al.alive()
                    && !al.non_combatant()
                    && al.side == side
                    && !al.is_summon()
                    && !al.is_ranged()
                    && !al.is_chief()
                    && al.tile >= 0
                {
                    for &fi in foes {
                        front_melee_d_l = front_melee_d_l.min(b.map.tile_dist(al.tile, b.actors[fi].tile));
                    }
                    if al.morale != MORALE_FLEEING && zoc_count_at(b, al.tile, side) > 0 {
                        eng_front_tiles.push(al.tile);
                    }
                }
            }
            let cur_eng_d = eng_front_tiles
                .iter()
                .map(|&et| b.map.tile_dist(a.tile, et))
                .min()
                .unwrap_or(99);
            if cur_eng_d >= 2 {
                let rng_tm_l = crate::policy::RangedPinThreatMap::compute(b, uid, foes);
                let rg = compute_reachable(b, uid, a.ap);
                let mut best_step: Option<(f32, i16)> = None;
                for ri in 0..rg.n_reach {
                    let t = rg.reachable[ri];
                    let tu = t as usize;
                    if t == a.tile
                        || b.is_root_turn_prev_tile(uid, t)
                        || zoc_count_at(b, t, side) > 0
                        || rng_tm_l.any_threat(t)
                        || crate::policy::is_allied_active_spearwall_killzone_hex(b, uid, t, foes)
                        || client_rejects_ranged_cov_or_ret(t, rg.best_ap[tu], true, false)
                    {
                        continue;
                    }
                    if a.exposed_to_tile_fire() && b.fire_tile_turns[tu] > 0 {
                        continue;
                    }
                    let dst_eng_d = eng_front_tiles
                        .iter()
                        .map(|&et| b.map.tile_dist(t, et))
                        .min()
                        .unwrap_or(99);
                    if dst_eng_d >= cur_eng_d {
                        continue;
                    }
                    let is_r2 = dst_eng_d == 1;
                    let mut safe_l = true;
                    let mut t_min_m = 99i32;
                    for &fi in foes {
                        let fe = &b.actors[fi];
                        if !fe.is_ranged() && !fe.is_stunned() && fe.morale != MORALE_FLEEING {
                            let dm = b.map.tile_dist(t, fe.tile);
                            t_min_m = t_min_m.min(dm);
                            if dm <= 1
                                || (dm == 2
                                    && (!is_r2
                                        || (fe.flags2 & FL2_HAS_LINE_BREAKER) != 0
                                        || (fe.pri_max_r >= 2 && fe.disarm_turns == 0)))
                            {
                                safe_l = false;
                                break;
                            }
                        }
                    }
                    if !safe_l || (front_melee_d_l < 99 && t_min_m <= front_melee_d_l) {
                        continue;
                    }
                    let sc = (if is_r2 { 34.0 } else { 20.0 })
                        + ((cur_eng_d - dst_eng_d) as f32) * 10.0
                        - (rg.best_ap[tu] as f32) * 0.5
                        - ally_corpse_tiebreak(b.corpse_tile[tu]);
                    if best_step.map_or(true, |(bs, _)| sc > bs) {
                        best_step = Some((sc, t));
                    }
                }
                if let Some((_, bt)) = best_step {
                    push_cand_dedup(
                        alts,
                        CandidateAction {
                            kind: 15,
                            slot_idx: -1,
                            dest_tile: bt,
                            target_uid: -1,
                            prio_q: 88,
                        },
                    );
                }
            }
        }
    } else if my_zoc == 0
        && !a.is_rooted()
        && !active_stance_lock
        && !a.is_ranged()
        && !a.is_chief()
        && (2..=3).contains(&a.ap)
    {
        // Stage 3a: 2..=3 AP post-attack Bannerman/Inspirer safe +3 AP pocket tuck (`move_cover`, kind=15)
        // when stepping 1 hex strictly increases qualifying adjacent +3 AP teammates without leaving range/safety.
        let rg = compute_reachable(b, uid, a.ap);
        let cur_lvl = b.map.levels[a.tile as usize];
        let is_banner_or_insp_l = (a.flags2 & FL2_HAS_BANNER) != 0
            || (a.skills & SK_RALLY) != 0
            || a.has_inspiring_presence_active();
        let (anc_tile_l, anc_cnt_l, _) = if is_banner_or_insp_l {
            melee_formation_anchor_tile(b, uid, side)
        } else {
            (-1, 0, 99)
        };
        let cur_ban_l = if is_banner_or_insp_l {
            crate::policy::eval_banner_aura_tile_rs(b, uid, a.tile, foes, n_active_foes, anc_tile_l, anc_cnt_l)
        } else {
            crate::policy::BannerAuraEval::default()
        };
        if is_banner_or_insp_l && engaged_allies_pre >= 1 && a.ap < pri.ap_cost {
            let mut best_tuck: Option<(f32, i16)> = None;
            for ri in 0..rg.n_reach {
                let t = rg.reachable[ri];
                let tu = t as usize;
                if t == a.tile
                    || b.is_root_turn_prev_tile(uid, t)
                    || zoc_count_at(b, t, side) > 0
                    || crate::policy::is_allied_active_spearwall_killzone_hex(b, uid, t, foes)
                {
                    continue;
                }
                if a.exposed_to_tile_fire() && b.fire_tile_turns[tu] > 0 {
                    continue;
                }
                let mut nm = 99i32;
                for &fi in foes {
                    let fe = &b.actors[fi];
                    if fe.alive() && fe.tile >= 0 && !(n_active_foes > 0 && fe.morale == MORALE_FLEEING) {
                        nm = nm.min(b.map.tile_dist(t, fe.tile));
                    }
                }
                if nm > min_foe_d.max(pri.max_r) {
                    continue;
                }
                let (u2_l, p2_l) = reach2_tile_turn_exposure(b, uid, t, foes);
                if u2_l + p2_l > 0 || enemy_aoe_reach2_exposure_penalty(b, uid, t, foes) > 0.0 {
                    continue;
                }
                let dst_ban_l = crate::policy::eval_banner_aura_tile_rs(b, uid, t, foes, n_active_foes, anc_tile_l, anc_cnt_l);
                if dst_ban_l.inspired_allies <= cur_ban_l.inspired_allies {
                    continue;
                }
                let sc_tk = (dst_ban_l.score - cur_ban_l.score) * 3.0
                    + ((b.map.levels[tu] - cur_lvl) as f32) * 3.0
                    - (rg.best_ap[tu] as f32) * 0.5
                    - ally_corpse_tiebreak(b.corpse_tile[tu]);
                if best_tuck.map_or(true, |(bs, _)| sc_tk > bs) {
                    best_tuck = Some((sc_tk, t));
                }
            }
            if let Some((_, bt)) = best_tuck {
                push_cand_dedup(
                    alts,
                    CandidateAction {
                        kind: 15,
                        slot_idx: -1,
                        dest_tile: bt,
                        target_uid: -1,
                        prio_q: 91,
                    },
                );
            }
        }
        // Stage 3b: 2..=3 AP 1-hex high-ground seizure (e.g. Shieldbearer climbing vacated L1 hex right after Knock Back).
        let max_dz = if a.has_shield() { 2 } else { 1 };
        let mut best_climb: Option<(f32, i16, i32)> = None;
        for ri in 0..rg.n_reach {
            let t = rg.reachable[ri];
            let tu = t as usize;
            if t == a.tile
                || b.is_root_turn_prev_tile(uid, t)
                || crate::policy::is_allied_active_spearwall_killzone_hex(b, uid, t, foes)
            {
                continue;
            }
            if a.exposed_to_tile_fire() && b.fire_tile_turns[tu] > 0 {
                continue;
            }
            let t_lvl = b.map.levels[tu];
            if t_lvl <= cur_lvl {
                continue;
            }
            let dz = zoc_count_at(b, t, side);
            if dz > max_dz {
                continue;
            }
            if dz >= 1
                && crate::policy::eval_zoc_entry_trade_ev_rs(
                    b,
                    uid,
                    t,
                    dz,
                    a.ap - a.net_move_ap(rg.best_ap[tu], rg.best_steps[tu]),
                    a.actor_move_fatigue(rg.best_fat[tu]),
                    None,
                    false,
                    foes,
                    n_active_foes,
                ).veto
            {
                continue;
            }
            let mut nm = 99i32;
            for &fi in foes {
                let fe = &b.actors[fi];
                if fe.alive() && fe.tile >= 0 && !(n_active_foes > 0 && fe.morale == MORALE_FLEEING) {
                    nm = nm.min(b.map.tile_dist(t, fe.tile));
                }
            }
            if !a.has_shield() && min_foe_d <= pri.max_r && nm > pri.max_r {
                continue;
            }
            if is_banner_or_insp_l
                && crate::policy::eval_banner_aura_tile_rs(b, uid, t, foes, n_active_foes, anc_tile_l, anc_cnt_l)
                    .inspired_allies
                    < cur_ban_l.inspired_allies
            {
                continue;
            }
            let sc = ((t_lvl - cur_lvl) as f32) * 28.0
                - (dz as f32) * if a.has_shield() { 3.0 } else { 10.0 }
                - (nm.min(8) as f32) * 1.5
                - (rg.best_ap[tu] as f32) * 0.5
                - ally_corpse_tiebreak(b.corpse_tile[tu]);
            if best_climb.map_or(true, |(bs, _, _)| sc > bs) {
                best_climb = Some((sc, t, dz));
            }
        }
        if let Some((_, bt, bdz)) = best_climb {
            let kind = if bdz == 0 { 15 } else { MOVE_ENGAGE_KIND };
            let tgt_u = if bdz >= 1 {
                foes.iter()
                    .copied()
                    .find(|&fi| b.actors[fi].tile >= 0 && b.map.tile_dist(bt, b.actors[fi].tile) == 1)
                    .map_or(-1, |fi| fi as i16)
            } else {
                -1
            };
            push_cand_dedup(
                alts,
                CandidateAction {
                    kind,
                    slot_idx: -1,
                    dest_tile: bt,
                    target_uid: tgt_u,
                    prio_q: 92,
                },
            );
        }
    }

    // Pass-under airborne units (`PASS_UNDER_KIND = 105`, up to 2 consecutive airborne tiles, normal step AP/Fat + ground OA).
    // Fast-exits with zero allocations and zero candidates when no adjacent tile holds an airborne unit!
    if !a.is_airborne() && !a.is_rooted() {
        let pu_plans = find_pass_under_plans(b, uid);
        if !pu_plans.is_empty() {
            let mut pu_items: Vec<(f32, i16)> = Vec::with_capacity(pu_plans.len());
            let cur_lvl_pu = b.map.levels[a.tile as usize];
            for &(dt, total_ap, _total_fat, _steps) in &pu_plans {
                let dtu = dt as usize;
                let dz = zoc_count_at(b, dt, side);
                if !ctx.is_wide_enum {
                    if a.exposed_to_tile_fire() && b.fire_tile_turns[dtu] > 0 {
                        continue;
                    }
                    if !a.has_shield() && dz >= 3 {
                        continue;
                    }
                }
                let mut best_foe_gain = -99.0f32;
                for &fi in foes {
                    let fe = &b.actors[fi];
                    if !fe.alive() || fe.tile < 0 || fe.is_airborne() {
                        continue;
                    }
                    let d_before = b.map.tile_dist(a.tile, fe.tile);
                    let d_after = b.map.tile_dist(dt, fe.tile);
                    let gain = (d_before - d_after) as f32 * 16.0
                        + if d_after <= pri.max_r && (a.ap - total_ap) >= pri.ap_cost {
                            28.0 + enemy_threat_score(fe) * 0.25
                        } else {
                            0.0
                        };
                    if gain > best_foe_gain {
                        best_foe_gain = gain;
                    }
                }
                let esc_bonus = if my_zoc >= 2 && dz < my_zoc {
                    ((my_zoc - dz) as f32) * 26.0
                } else {
                    0.0
                };
                let sc = best_foe_gain.max(0.0)
                    + esc_bonus
                    + ((b.map.levels[dtu] - cur_lvl_pu) as f32) * 8.0
                    - (total_ap as f32) * 1.2
                    - (dz as f32) * if a.has_shield() { 3.0 } else { 9.0 };
                pu_items.push((sc, dt));
            }
            let pu_slot = a.find_skill_slot_idx(SSID_PALE_PASS_UNDER).map_or(-1, |i| i as i8);
            push_top_tiles_slot(
                alts,
                &mut pu_items,
                if ctx.is_wide_enum { usize::MAX } else { 2 },
                PASS_UNDER_KIND,
                pu_slot,
                86,
                6,
            );
        }
    }
    // A partial turn often has enough left for one useful step, but no
    // attack. Do not fabricate an attack or expose the unit to a free hit.
    if ctx.is_wide_enum && my_zoc == 0 && !a.is_rooted() && !active_stance_lock
        && !standing_in_fire && !a.is_solo_flyer() && (2..4).contains(&a.ap) && n_active_foes > 0 && !all_flee_unreach
        && alts.iter().all(|c| matches!(c.kind, 1 | HOLD_PASS_KIND))
    {
        let grid = compute_reachable(b, uid, a.ap);
        let mut advance = Vec::new();
        let mut screen = Vec::new();
        let range = pri.max_r.max(1);
        let before = (min_foe_d - range).abs();
        let exposed = risk.cost(b, a.tile, 0.0);
        for &t in &b.map.neighbors[a.tile as usize] {
            if t < 0 || b.is_root_turn_prev_tile(uid, t) || b.occ_actor[t as usize] >= 0
                || grid.best_steps[t as usize] != 1 || grid.best_ap[t as usize] > a.ap
                || harmful_ground(b, &a, t) || crate::hex::actor_zoc_count_at(b, uid, t) > 0 { continue; }
            let nearest = foes.iter().map(|&i| b.map.tile_dist(t, b.actors[i].tile)).min().unwrap_or(99);
            let climb = b.map.levels[t as usize] - b.map.levels[a.tile as usize];
            let safer = exposed - risk.cost(b, t, 0.0);
            let gain = before - (nearest - range).abs();
            if safer < 0.0 || climb < 0 || (nearest < min_foe_d && a.is_ranged() && nearest < range) { continue; }
            let score = safer + f32::from(climb)*4.0 + gain as f32;
            if gain > 0 && nearest < min_foe_d {
                advance.push((score, t));
            } else if score > 0.0 {
                screen.push((score, t));
            }
        }
        push_top_tiles(alts, &mut advance, 1, MOVE_ENGAGE_KIND, 52, 0);
        push_top_tiles(alts, &mut screen, 1, 15, 52, 0);
    }
    if ctx.is_wide_enum && my_zoc == 0 && !standing_in_fire && !alts.is_empty()
        && alts.iter().all(|c| c.kind == 1)
    {
        push_cand_dedup(alts, CandidateAction::new(HOLD_PASS_KIND, a.tile, -1, 36));
    }
    if flank_strikes.is_empty() || alts.iter().any(|c| !matches!(c.kind, 1 | HOLD_PASS_KIND)) {
        return Vec::new();
    }
    flank_strikes.sort_by(|x,y| y.0.total_cmp(&x.0).then(x.1.cmp(&y.1)).then(x.2.cmp(&y.2)));
    flank_strikes.into_iter().take(2).map(|(_, tile, foe, slot)| {
        CandidateAction::with_slot(STEP_AND_ATTACK_KIND, slot.map_or(-1, |i| i as i8), tile, foe, 70)
    }).collect()
}
