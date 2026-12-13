//! Ordered tactical decisions. A phase returns None only to continue to the next phase.

use super::actions::*;
use super::defense::{
    evaluate_spearwall_potential_rs, reach2_tile_turn_exposure, riposte_counter_risk_rs,
    shieldwall_costs, shieldwall_precontact_threat,
};
use super::necromancy::{
    can_cast_weaken, execute_corpse_explosion_skill, execute_curse_of_ages_rs,
    execute_flesh_reforge, execute_necro_infusion_rs, execute_possess_skill,
    execute_raise_undead_skill, execute_weaken, find_adj_or_self_corpse, weaken_target_score,
};
use super::focus::is_side_focus_target;
use super::geometry::{aoe_split_tiles, aoe_swing_tiles, eval_aoe_tiles, handgonne_cone_tiles};
use super::equipment::{execute_juggernaut_charge, execute_qh_swap, juggernaut_charge_info};
use super::ghost::{execute_ghost_skill, ghost_policy_action, is_morale_target};
use super::tactics::{apply_gen82_tactics, can_ally_escape_under_cover, puncture_profile};
use super::threat::{
    enemy_aoe_reach2_exposure_penalty, enemy_threat_score, is_armor_breaker_melee,
    is_unreachable_fleeing_foe, melee_formation_anchor_tile, ranged_snipe_adjust,
};
use super::control::{
    apply_angler_net_6ap_if_eligible, best_pre_rally_step_tile, execute_break_free_rs,
    execute_hold_steady_rs, execute_hook_shield_rs, has_adjacent_hostile_within_lvl1,
    has_usable_ammo, is_ranged_ammo_depleted,
};
use super::orders::execute_tactical_buff_targeted_rs;
use super::support::{execute_cover_ally_rs, execute_throw_bomb_rs};
use super::special::{
    execute_pale_soul_bind_rs, execute_pale_soul_chain_rs, execute_pale_soul_strike_rs,
    execute_rf_net_pull_rs, execute_rf_sanguine_curse_rs, execute_rf_wail_rs,
    execute_schrat_small_root_rs, execute_vampire_bite_rs,
};
use super::monsters::{
    execute_mon_charm_rs, execute_mon_feast_rs, execute_mon_grow_shield_rs, execute_mon_hex_rs,
    execute_mon_serpent_hook_rs, execute_mon_swallow_rs, execute_mon_tail_slam_sub_rs,
};
use super::crusader::execute_crusader_skill_rs;
use crate::combat::*;
use crate::hex::{compute_reachable, has_los, zoc_count_at};
use crate::state::*;

mod abilities;
mod coordination;
mod engagement;
mod movement;
mod opening;
mod specialists;

/// Read-only actor and foe data captured once at the start of the decision.
struct StepContext<'a> {
    uid: usize,
    regime: u8,
    a: FlatActor,
    side: u8,
    my_zoc: i32,
    foes: &'a [usize],
    n_active_foes: usize,
    n_ranged_foes: usize,
    has_necro: bool,
    has_engaged_heavy_armor_foe: bool,
    min_ed: i32,
}

/// Execute one step of an actor under `regime` (`0=default`, `1=cover_screen`, `2=aggressive_hvt`, `3=counter_control`).
/// Returns `0=END`, `1=ACTED_CONTINUE`, `2=WAIT`.
pub fn step_actor_regime(b: &mut FlatBattleState, uid: usize, regime: u8) -> u8 {
    let regime = if regime == REGIME_ENEMY_BC || regime == REGIME_ENEMY_AGGRO_PURE {
        REGIME_ENEMY_AGGRO
    } else {
        regime
    };
    let a = b.actors[uid];
    if !a.alive() || a.tile < 0 || a.is_swallowed() {
        return 0;
    }
    let has_0ap_ps = (a.passing_step_ready != 0
        && (a.skills & SK_PASSING_STEP) != 0
        && !a.is_rooted()
        && !a.has_shield())
        || ((a.tac_abil_mask & TAC_RF_GAIN_GROUND) != 0 && a.n_gain_ground_tiles > 0 && !a.is_rooted());
    let has_0ap_bv = (a.tac_abil_mask & TAC_RF_BESTIAL_VIGOR) != 0
        && a.bestial_vigor_spent == 0
        && !a.is_live_slot_root_unusable(SSID_RF_BESTIAL_VIGOR);
    if a.ap < 2 && !has_0ap_ps && !has_0ap_bv {
        return if a.can_second_wind_wait() { 2 } else { 0 };
    }
    let side = a.side;
    let my_zoc = zoc_count_at(b, a.tile, side);

    // 1. Break free from Net / Root / Web (exact `SSID_BREAK_FREE` costs; defer when ranged can shoot or adjacent 1-hit kill!)
    if a.is_rooted() {
        let def_bf_ap = if (a.effects2 & EFF2_ANGLER_NET_6AP) != 0 { 6 } else { 4 };
        let (bf_ap, bf_fat) = a.slot_ap_fat(SSID_BREAK_FREE, def_bf_ap, 15);
        if a.ap >= bf_ap && (!a.uses_fatigue() || a.fat + bf_fat <= a.fat_max) {
            let mut defer = my_zoc == 0 && a.is_ranged() && has_usable_ammo(&a);
            if !defer && !a.is_ranged() && a.disarm_turns == 0 {
                let pri_ap = (a.pri_ap as i16).max(3);
                if a.ap >= pri_ap && a.ap < bf_ap + pri_ap {
                    for d in 0..6 {
                        let nb = b.map.neighbors[a.tile as usize][d];
                        if nb >= 0 && b.occ_actor[nb as usize] >= 0
                            && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                        {
                            let eu = b.occ_actor[nb as usize] as usize;
                            let e = &b.actors[eu];
                            if e.alive() && !e.non_combatant() && e.side != side && e.hp <= a.dmg_min {
                                defer = true;
                                break;
                            }
                        }
                    }
                }
            }
            if !defer && execute_break_free_rs(b, uid) {
                return 1;
            }
        }
    }

    // 2. Collect visible enemies
    let mut foes = [0usize; MAX_ACTORS];
    let mut nf = 0usize;
    let mut n_active_foes = 0usize;
    let mut n_ranged_foes = 0usize;
    let mut has_necro = false;
    let mut has_engaged_heavy_armor_foe = false;
    let mut min_ed = 99i32;
    let mut min_active_ed = 99i32;
    for i in 0..b.n_actors {
        let e = &b.actors[i];
        if e.alive() && !e.non_combatant() && !e.is_immobile_mortar() && e.side != side && e.tile >= 0 {
            foes[nf] = i;
            nf += 1;
            let d = b.map.tile_dist(a.tile, e.tile);
            if d < min_ed {
                min_ed = d;
            }
            if e.morale != MORALE_FLEEING {
                n_active_foes += 1;
                if d < min_active_ed {
                    min_active_ed = d;
                }
                if e.is_ranged() {
                    n_ranged_foes += 1;
                } else if (e.body_arm + e.head_arm) >= 220 && zoc_count_at(b, e.tile, e.side) >= 1 {
                    has_engaged_heavy_armor_foe = true;
                }
            }
            if (e.skills & SK_RAISE_UNDEAD) != 0 {
                has_necro = true;
            }
        }
    }
    if nf == 0 {
        return 0;
    }
    if n_active_foes > 0 {
        min_ed = min_active_ed;
    }

    let ctx = StepContext {
        uid,
        regime,
        a,
        side,
        my_zoc,
        foes: &foes[..nf],
        n_active_foes,
        n_ranged_foes,
        has_necro,
        has_engaged_heavy_armor_foe,
        min_ed,
    };

    if let Some(result) = opening::try_equipment_and_rally(b, &ctx) {
        return result;
    }

    if let Some(result) = opening::try_creature_skills(b, &ctx) {
        return result;
    }

    if let Some(result) = abilities::try_mentor_skills(b, &ctx) {
        return result;
    }

    let living_tactics = b.gen82_living_tactics && regime != REGIME_ENEMY_AGGRO && a.faction == 1
        && !a.is_undead() && !a.is_chief() && (a.skills & SK_MENTOR_MASK) == 0;
    if living_tactics {
        if let Some(result) = apply_gen82_tactics(b, uid, &foes[..nf], my_zoc, min_ed) {
            return result;
        }
    }

    if let Some(result) = abilities::try_rescues_and_oath_skills(b, &ctx, living_tactics) {
        return result;
    }

    if let Some(result) = specialists::try_special_actions(b, &ctx) {
        return result;
    }

    if let Some(result) = specialists::try_ranged_control(b, &ctx) {
        return result;
    }

    if let Some(result) = coordination::try_coordination(b, &ctx) {
        return result;
    }

    // 7. Indomitable / Tiered Lich Shieldwall (Rule #1) survival stance when heavily surrounded, low HP, or facing adjacent Unhold Fling Back!
    let adj_unhold_fling = my_zoc >= 1 && foes[..nf].iter().any(|&fi| {
        let e = &b.actors[fi];
        (e.skills & SK_FLING_BACK) != 0 && b.map.tile_dist(a.tile, e.tile) == 1
    });
    if (my_zoc >= 2 && a.hp_pct() < 0.65 || adj_unhold_fling)
        && (a.skills & SK_INDOMITABLE) != 0 && (a.effects & EFF_INDOMITABLE) == 0
        && a.ap >= 5 && (!a.uses_fatigue() || a.fat + 25 <= a.fat_max)
    {
        b.actors[uid].ap -= 5;
        if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 25).min(b.actors[uid].fat_max); }
        b.actors[uid].used_skill = 1;
        b.actors[uid].effects |= EFF_INDOMITABLE;
        return 1;
    }
    let (sw_ap_s, sw_fat_s_raw) = shieldwall_costs(b, uid);
    let sw_fat_s = a.active_skill_fat_cost(sw_fat_s_raw);
    if a.is_lich() && a.has_shield() && (a.skills & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0 && a.ap >= sw_ap_s && (!a.uses_fatigue() || a.fat + sw_fat_s <= a.fat_max) {
        if my_zoc >= 2 || a.hp_pct() < 0.65 || (b.round <= 2 && n_ranged_foes >= 3) {
            b.actors[uid].ap -= sw_ap_s;
            if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + sw_fat_s).min(b.actors[uid].fat_max); }
            b.actors[uid].used_skill = 1;
            b.actors[uid].effects |= EFF_SHIELDWALL;
            return 1;
        }
    }

    if living_tactics {
        // P8: 0-AP Quick Hands offhand net stow when engaged (`my_zoc >= 1`) with 1H melee weapon -> Double Grip (+25% dmg)!
        if my_zoc >= 1 && !a.is_ranged() && !a.is_2h() && a.ap >= 4 && (a.flags2 & FL2_HAS_OFFHAND_NET) != 0 {
            let has_net_hvt = (a.skills & SK_THROW_NET) != 0 && a.ap >= 5 && (!a.uses_fatigue() || a.fat + 15 <= a.fat_max)
                && foes[..nf].iter().any(|&fi| {
                    let fe = &b.actors[fi];
                    !fe.is_rooted() && (fe.flags & FL_IMM_ROOT) == 0 && fe.base_reach < 9
                        && (fe.flags & (FL_HVT_ELITE | FL_HVT_CASTER)) != 0
                        && b.map.tile_dist(a.tile, fe.tile) <= 2
                });
            if !has_net_hvt && execute_qh_swap(b, uid, QH_SUB_STOW_NET) {
                return 1;
            }
        }
        // P12: Juggernaut Charge (`actives.rf_swordmaster_charge`) base policy
        if my_zoc == 0 && !a.is_rooted() && (a.skills & SK_JUGGERNAUT_CHARGE) != 0 && a.ap >= 5
            && a.hp_pct() >= 0.55 && (!a.uses_fatigue() || a.fat + 43 <= a.fat_max)
        {
            let mut best_jc: Option<(f32, i16, i16)> = None;
            for d1 in 0..6 {
                let t1 = b.map.neighbors[a.tile as usize][d1];
                if t1 >= 0 {
                    if let Some((fu, nadj)) = juggernaut_charge_info(b, uid, t1) {
                        let dz = zoc_count_at(b, t1, side);
                        if dz <= 2 {
                            let sc = 25.0 + (nadj as f32) * 12.0 + (b.map.levels[t1 as usize] as f32) * 5.0 - ((dz - 1).max(0) as f32) * 10.0;
                            if best_jc.map_or(true, |(bs, _, _)| sc > bs) {
                                best_jc = Some((sc, t1, fu as i16));
                            }
                        }
                    }
                    for d2 in 0..6 {
                        let t2 = b.map.neighbors[t1 as usize][d2];
                        if t2 >= 0 && b.map.tile_dist(a.tile, t2) == 2 {
                            if let Some((fu, nadj)) = juggernaut_charge_info(b, uid, t2) {
                                let dz = zoc_count_at(b, t2, side);
                                if dz <= 2 {
                                    let sc = 25.0 + (nadj as f32) * 12.0 + (b.map.levels[t2 as usize] as f32) * 5.0 - ((dz - 1).max(0) as f32) * 10.0;
                                    if best_jc.map_or(true, |(bs, _, _)| sc > bs) {
                                        best_jc = Some((sc, t2, fu as i16));
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if let Some((_, dt, fu)) = best_jc {
                if execute_juggernaut_charge(b, uid, dt, fu) {
                    return 1;
                }
            }
        }
        // P6: Puncture armor-bypass strike against >=125 armor living target when normal stab HP < 14
        if my_zoc >= 1 && (a.skills & SK_PUNCTURE) != 0 && a.ap >= i16::from(a.puncture_ap) {
            let punc = puncture_profile(&a);
            let pf = a.active_skill_fat_cost(punc.fat_cost);
            if !a.uses_fatigue() || a.fat + pf + 15 <= a.fat_max {
                let pri_p = AttackProfile::primary_of(&a);
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    if b.map.tile_dist(a.tile, fe.tile) == 1
                        && (b.map.levels[a.tile as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
                        && fe.body_arm >= 125 && fe.hp >= 22 && !fe.is_undead() && is_morale_target(fe)
                        && expected_damage_against(b, uid, fi, &pri_p).0 < 14.0
                        && expected_damage_against(b, uid, fi, &punc).0 >= 16.0
                        && calc_hitchance(b, uid, fi, &punc) >= 48
                    {
                        execute_attack(b, uid, fi, &punc);
                        return 1;
                    }
                }
            }
        }
    }

    // 8. Attack best target currently in range!
    let pri = AttackProfile::primary_of(&a);

    if let Some(result) = engagement::try_attacks_and_walls(b, &ctx, pri, living_tactics, adj_unhold_fling, sw_ap_s, sw_fat_s) {
        return result;
    }

    // 10. Disciplined R1 Wait + Gen 86 P1 #5 Pure-Melee Opening HoldLine + Gen 86.1 High-Ground Line Lock (`cand[0]` parity with live Plan A!)
    if b.round == 1 && a.wait_spent == 0 && my_zoc == 0 && min_ed >= 6 && (a.perks & PERK_DECISIVE) == 0
        && regime != REGIME_AGGRESSIVE_HVT && regime != REGIME_ENEMY_AGGRO && b.tq_head < b.tq_tail
    {
        return 2;
    }
    if a.side == 0 && !b.is_mirror && b.round <= 6 && my_zoc == 0 && !a.is_ranged()
        && regime != REGIME_AGGRESSIVE_HVT && regime != REGIME_ENEMY_AGGRO
    {
        let mut engaged_allies_r = 0usize;
        let mut n_ranged_allies_r = 0usize;
        let mut min_ally_lvl = 99i32;
        for j in 0..b.n_actors {
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && al.tile >= 0 {
                if al.is_ranged() { n_ranged_allies_r += 1; }
                if zoc_count_at(b, al.tile, side) >= 1 { engaged_allies_r += 1; }
                if !al.is_summon() {
                    min_ally_lvl = min_ally_lvl.min(b.map.levels[al.tile as usize] as i32);
                }
            }
        }
        // Gen 86.2: Include live foe elevation so 100% of allies climbing onto Level=1 above Level=0 foes keeps `min_ally_lvl == 0`!
        for &fi in &foes[..nf] {
            let fe = &b.actors[fi];
            if fe.tile >= 0 {
                min_ally_lvl = min_ally_lvl.min(b.map.levels[fe.tile as usize] as i32);
            }
        }
        if min_ally_lvl >= 99 { min_ally_lvl = 0; }
        let mut elev_tiles = [0i16; MAX_ACTORS];
        let mut n_elev_allies = 0usize;
        let mut elev_foe_d_sum = 0i32;
        for j in 0..b.n_actors {
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.tile >= 0 {
                if (b.map.levels[al.tile as usize] as i32) >= min_ally_lvl + 1 {
                    elev_tiles[n_elev_allies] = al.tile;
                    n_elev_allies += 1;
                    let mut ad = 99i32;
                    for &fi in &foes[..nf] { ad = ad.min(b.map.tile_dist(al.tile, b.actors[fi].tile)); }
                    elev_foe_d_sum += ad;
                }
            }
        }
        let mut n_flat_adv_melee = 0usize;
        if n_elev_allies >= 2 {
            let elev_avg_d_chk = elev_foe_d_sum / (n_elev_allies as i32);
            for j in 0..b.n_actors {
                let al = &b.actors[j];
                if al.alive() && !al.non_combatant() && al.side == side
                    && !al.is_summon() && !al.is_chief() && !al.is_ranged() && al.tile >= 0
                    && (b.map.levels[al.tile as usize] as i32) <= min_ally_lvl
                {
                    let mut ad = 99i32;
                    for &fi in &foes[..nf] { ad = ad.min(b.map.tile_dist(al.tile, b.actors[fi].tile)); }
                    if ad <= elev_avg_d_chk - 2 {
                        n_flat_adv_melee += 1;
                    }
                }
            }
        }
        let cur_lvl_h = b.map.levels[a.tile as usize] as i32;
        let holding_hg_def = n_elev_allies >= 2 && n_flat_adv_melee < 2 && engaged_allies_r == 0 && n_ranged_foes <= n_ranged_allies_r;
        // Case 1: Brother/Mentor already on elevated high ground holds ridge (never walks down onto flat ground in cand[0]!)
        if holding_hg_def && cur_lvl_h >= min_ally_lvl + 1 && min_ed > pri.max_r {
            if a.wait_spent == 0 && (a.perks & PERK_DECISIVE) == 0 && b.tq_head < b.tq_tail {
                return 2;
            }
            return 0;
        }
        // Case 2: Flat-ground brother protruding ahead of defended rear high ground regroups back onto/beside the ridge or holds!
        if holding_hg_def && cur_lvl_h <= min_ally_lvl && !a.is_chief() && min_ed >= 3 {
            let elev_avg_d = elev_foe_d_sum / (n_elev_allies as i32);
            let mut cur_dist_elev = 99i32;
            for k in 0..n_elev_allies {
                cur_dist_elev = cur_dist_elev.min(b.map.tile_dist(a.tile, elev_tiles[k]));
            }
            if !a.is_rooted() && a.ap >= 3 && (min_ed + 1 <= elev_avg_d || cur_dist_elev >= 2) {
                let rg_h = compute_reachable(b, uid, a.ap.min(6));
                let mut best_ht: i16 = -1;
                let mut best_hsc = 0.0f32;
                for ri in 0..rg_h.n_reach {
                    let t = rg_h.reachable[ri];
                    if t == a.tile || zoc_count_at(b, t, side) > 0 { continue; }
                    let tu = t as usize;
                    let tlvl = b.map.levels[tu] as i32;
                    if tlvl < cur_lvl_h { continue; }
                    let mut nm = 99i32;
                    for &fi in &foes[..nf] { nm = nm.min(b.map.tile_dist(t, b.actors[fi].tile)); }
                    let mut nd_elev = 99i32;
                    for k in 0..n_elev_allies { nd_elev = nd_elev.min(b.map.tile_dist(t, elev_tiles[k])); }
                    let climbs_hg = tlvl >= min_ally_lvl + 1;
                    if !climbs_hg && !(nd_elev < cur_dist_elev && nm > min_ed) { continue; }
                    let sc = if climbs_hg { 42.0 } else { 14.0 }
                        + ((cur_dist_elev - nd_elev) as f32) * 12.0
                        + ((nm - min_ed).max(0) as f32) * 5.0
                        - (rg_h.best_ap[tu] as f32) * 0.8;
                    if sc > best_hsc {
                        best_hsc = sc;
                        best_ht = t;
                    }
                }
                if best_ht >= 0 {
                    let bu = best_ht as usize;
                    if move_actor(b, uid, best_ht, rg_h.best_ap[bu], rg_h.best_fat[bu], rg_h.best_steps[bu]) {
                        return 1;
                    }
                }
            }
            if a.wait_spent == 0 && (a.perks & PERK_DECISIVE) == 0 && b.tq_head < b.tq_tail {
                return 2;
            }
            return 0;
        }
        // Case 3: Pure-melee pre-contact opening HoldLine (R1-R4); allow a crowded Lone Wolf to step out and activate +15%
        let lw_needs_space = (a.perks & PERK_LONE_WOLF) != 0 && !b.actor_lone_wolf_valid_pos(uid);
        if !a.is_chief() && !lw_needs_space && b.round <= 4 && min_ed >= 4 {
            let max_move_steps = ((a.ap - pri.ap_cost).max(0) / 2) as i32;
            let can_reach_and_hit = min_ed <= pri.max_r + max_move_steps;
            if n_ranged_foes <= n_ranged_allies_r && engaged_allies_r == 0 && !can_reach_and_hit && min_ed >= 5 {
                if a.wait_spent == 0 && (a.perks & PERK_DECISIVE) == 0 && b.tq_head < b.tq_tail {
                    return 2;
                }
                return 0;
            }
        }
    }

    // 10b. Turn-Order Sync Wait for unshielded Reach-2 Polearms / Bannermen (R1-R3 Phase 1):
    // Let slower heavy-armor Shieldbearers and unacted enemy frontliners move first instead of walking to unscreened dist == 2!
    let is_unsh_reach2_r = !a.has_shield() && !a.is_ranged() && !a.is_chief() && pri.max_r >= 2;
    if a.side == 0 && is_unsh_reach2_r && my_zoc == 0 && min_ed > pri.max_r
        && a.wait_spent == 0 && b.round <= 3 && (a.perks & PERK_DECISIVE) == 0 && b.tq_head < b.tq_tail
    {
        let mut has_unacted_shield_near = false;
        for j in 0..b.n_actors {
            if j == uid { continue; }
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && al.has_shield()
                && al.is_turn_done == 0 && al.tile >= 0 && b.map.tile_dist(a.tile, al.tile) <= 4
            {
                has_unacted_shield_near = true;
                break;
            }
        }
        let mut has_unacted_melee_near = false;
        for &fi in &foes[..nf] {
            let fe = &b.actors[fi];
            if !fe.is_ranged() && fe.has_zoc() && fe.morale != MORALE_FLEEING && fe.is_turn_done == 0
                && zoc_count_at(b, fe.tile, fe.side) == 0
            {
                let df = b.map.tile_dist(a.tile, fe.tile);
                if (2..=5).contains(&df) {
                    has_unacted_melee_near = true;
                    break;
                }
            }
        }
        if has_unacted_shield_near || has_unacted_melee_near {
            return 2;
        }
    }

    if let Some(result) = movement::try_movement(b, &ctx, pri, living_tactics, is_unsh_reach2_r) {
        return result;
    }

    // 12. Berserk post-kill Adrenaline follow-up (legal 1 AP!)
    let adr_fat = a.active_skill_fat_cost(20);
    if a.berserk_spent != 0 && (a.skills & SK_ADRENALINE) != 0 && (a.effects & EFF_ADRENALINE) == 0 && a.ap >= 1 && (!a.uses_fatigue() || a.fat + adr_fat <= a.fat_max) {
        b.actors[uid].ap -= 1;
        if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + adr_fat).min(b.actors[uid].fat_max); }
        b.actors[uid].used_skill = 1;
        b.actors[uid].effects |= EFF_ADRENALINE;
        return 1;
    }

    // 13. Reforged `perk.rf_second_wind`: Wait to recover AP up to `min(4, max_ap)` even when last in turn order.
    if b.actors[uid].can_second_wind_wait() {
        return 2;
    }

    0
}
