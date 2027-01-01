//! Ordered tactical decisions. A phase returns None only to continue to the next phase.

use super::actions::*;
use super::beast_skills::{execute_spider_web, is_charmable};
use super::defense::{
    aoe_has_unsafe_riposte_rs, evaluate_spearwall_potential_rs,
    is_unshielded_encirclement_pocket_rs, reach2_tile_turn_exposure, riposte_counter_risk_rs,
    shieldwall_costs, shieldwall_precontact_threat,
};
use super::necromancy::{
    can_cast_weaken, execute_corpse_explosion_skill, execute_curse_of_ages_tile_rs, score_curse_of_ages_centers,
    execute_flesh_reforge, execute_necro_infusion_rs, execute_pale_summon_rs, execute_possess_skill,
    execute_raise_undead_skill, execute_weaken, find_adj_or_self_corpse, weaken_target_score,
};
use super::enemy::can_raise_in_peace;
use super::focus::is_side_focus_target;
use super::geometry::{aoe_split_tiles, aoe_swing_tiles, eval_aoe_tiles, handgonne_cone_tiles};
use super::equipment::{execute_juggernaut_charge, execute_qh_swap, juggernaut_charge_info};
use super::ghost::{execute_ghost_skill, ghost_policy_action, is_morale_target};
use super::tactics::{apply_gen82_tactics, can_ally_escape_under_cover, puncture_profile};
use super::threat::{
    enemy_aoe_reach2_exposure_penalty, enemy_threat_score, is_armor_breaker_melee,
    is_unreachable_fleeing_foe, melee_formation_anchor_tile, ranged_snipe_adjust,
    throw_spear_shield_worth,
};
use super::control::{
    best_pre_rally_step_tile,
    eval_shield_uphill_dislodge_and_seize_rs, execute_break_free_rs, execute_hold_steady_rs,
    execute_hook_shield_rs, has_adjacent_hostile_within_lvl1, has_usable_ammo,
    is_ranged_ammo_depleted,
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
use crate::hex::{can_aim, compute_reachable, has_los, zoc_count_at};
use crate::state::*;

mod abilities;
mod backline;
mod coordination;
mod engagement;
mod movement;
mod opening;
mod specialists;

// Gen 88 Scheme A: Zero-overhead root-only probe hook (disabled in all rollout threads; single Cell<bool> check).
thread_local! {
    static PROBE_CAPTURE_ON: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
    static PROBE_CAPTURED: std::cell::Cell<Option<CandidateAction>> = const { std::cell::Cell::new(None) };
}

#[inline]
pub(super) fn record_regime_probe(cand: CandidateAction) {
    PROBE_CAPTURE_ON.with(|on| {
        if on.get() {
            PROBE_CAPTURED.with(|slot| {
                if slot.get().is_none() {
                    slot.set(Some(cand));
                }
            });
        }
    });
}

struct RegimeProbeGuard;
impl Drop for RegimeProbeGuard {
    fn drop(&mut self) {
        PROBE_CAPTURE_ON.with(|on| on.set(false));
        PROBE_CAPTURED.with(|slot| slot.set(None));
    }
}

/// Root-only lightweight probe that materializes `kind = 0 (base)` (`step_actor_regime`) into a concrete
/// atomic `CandidateAction` so live execution matches the Rust simulator's exact `base` move/attack/stance/wait
/// instead of diverging into Squirrel Plan A. Returns `None` for Pale Mentor, Pale Ghost, or complex/unmapped
/// behaviors so Squirrel Plan A safely handles them.
pub fn probe_regime_base_action(
    root: &FlatBattleState,
    uid: usize,
    regime: u8,
) -> Option<CandidateAction> {
    if uid >= root.n_actors {
        return None;
    }
    let before = root.actors[uid];
    if !before.alive()
        || before.tile < 0
        || before.is_swallowed()
        || before.is_pale_mentor()
        || (before.flags2 & FL2_PALE_GHOST) != 0
    {
        return None;
    }
    let mut probe = root.fast_clone(root.rng.state ^ 0xA5A5_1234_5678_9ABC);
    let _guard = RegimeProbeGuard;
    PROBE_CAPTURED.with(|slot| slot.set(None));
    PROBE_CAPTURE_ON.with(|on| on.set(true));
    let ret = step_actor_regime(&mut probe, uid, regime);
    let captured = PROBE_CAPTURED.with(|slot| slot.take());
    PROBE_CAPTURE_ON.with(|on| on.set(false));

    let after = probe.actors[uid];
    let live_skills = (before.flags2 & FL2_LIVE_SKILLS) != 0;
    let has_live_usable = |ssid: u8| -> bool {
        if before.is_live_slot_root_unusable(ssid) {
            return false;
        }
        !live_skills || before.has_skill_slot(ssid)
    };
    if ret == 2 {
        let other_in_tq = (root.tq_head..root.tq_tail).any(|i| {
            let u = root.turn_queue[i] as usize;
            u != uid && u < root.n_actors && root.actors[u].alive()
        });
        let can_wait_norm = before.wait_spent == 0 && ((before.perks & PERK_DECISIVE) == 0 || root.round == 1) && other_in_tq;
        if can_wait_norm || before.can_second_wind_wait() {
            return Some(CandidateAction::new(1, before.tile, -1, 100));
        }
        return None;
    }
    if ret == 0 {
        if after.tile == before.tile && zoc_count_at(root, before.tile, before.side) == 0 {
            return Some(CandidateAction::new(57, before.tile, -1, 100));
        }
        return None;
    }

    // 1. Direct primary attack captured before `execute_attack` (exact even when simulated roll misses!)
    if let Some(c) = captured {
        // Displacement on an executed rush is part of its skill, not a walk.
        // Preserve the explicit skill slot for callers that can replay it.
        if c.kind == FRONTIER_KIND && c.slot_idx >= 0 && (c.slot_idx as usize) < before.n_skill_slots as usize {
            let sl = before.skill_slots[c.slot_idx as usize];
            if FrontSkill::from_ssid(sl.ssid).is_some() && has_live_usable(sl.ssid) {
                return Some(c);
            }
        }
        if c.kind == PALE_CORPSE_SHOT_KIND && after.tile == before.tile && has_live_usable(SSID_PALE_CORPSE_SHOT) {
            let slot = before.find_skill_slot_idx(SSID_PALE_CORPSE_SHOT);
            return Some(CandidateAction::with_slot(
                PALE_CORPSE_SHOT_KIND, slot.map_or(-1, |i| i as i8), before.tile, c.target_uid, 100,
            ));
        }
        if c.kind == AOE_SWING_KIND && after.tile == before.tile {
            let slot_opt = if c.slot_idx >= 0 && (c.slot_idx as usize) < (before.n_skill_slots as usize) {
                Some(c.slot_idx as usize)
            } else {
                before.find_skill_slot_idx(SSID_AOE_SWEEP)
            };
            if live_skills && slot_opt.is_none() {
                return None;
            }
            if !before.is_live_slot_root_unusable(SSID_AOE_SWEEP)
                && c.dest_tile >= 0
                && (c.dest_tile as usize) < root.map.n_tiles
                && root.occ_actor[c.dest_tile as usize] >= 0
            {
                let aim_occ = root.occ_actor[c.dest_tile as usize] as usize;
                if root.is_root_skill_target_ok(uid, slot_opt, SSID_AOE_SWEEP, aim_occ) {
                    return Some(CandidateAction::with_slot(
                        AOE_SWING_KIND,
                        slot_opt.map_or(-1, |i| i as i8),
                        c.dest_tile,
                        c.target_uid,
                        100,
                    ));
                }
            }
        }
        if c.kind == ATTACK_PRIMARY_KIND && after.tile == before.tile {
            let tu = c.target_uid as usize;
            if c.target_uid >= 0 && tu < root.n_actors && root.actors[tu].alive() && root.actors[tu].side != before.side {
                let slot_opt = if c.slot_idx >= 0 && (c.slot_idx as usize) < (before.n_skill_slots as usize) {
                    Some(c.slot_idx as usize)
                } else {
                    before.primary_attack_slot_idx()
                };
                if live_skills && slot_opt.is_none() {
                    return None;
                }
                let ssid = slot_opt
                    .map(|si| before.skill_slots[si].ssid)
                    .unwrap_or(if before.is_ranged() { SSID_PRIMARY_RANGED } else { SSID_PRIMARY_MELEE });
                if !before.is_live_slot_root_unusable(ssid) && root.is_root_skill_target_ok(uid, slot_opt, ssid, tu) {
                    return Some(CandidateAction::with_slot(
                        ATTACK_PRIMARY_KIND,
                        slot_opt.map_or(-1, |i| i as i8),
                        root.actors[tu].tile,
                        c.target_uid,
                        100,
                    ));
                }
            }
        }
        if c.kind == 9 && after.tile == before.tile {
            let tu = c.target_uid as usize;
            if c.target_uid >= 0
                && tu < root.n_actors
                && root.actors[tu].alive()
                && root.actors[tu].side != before.side
                && has_live_usable(SSID_KNOCK_BACK)
            {
                let slot_opt = if c.slot_idx >= 0 && (c.slot_idx as usize) < (before.n_skill_slots as usize) {
                    Some(c.slot_idx as usize)
                } else {
                    before.find_skill_slot_idx(SSID_KNOCK_BACK)
                };
                if (!live_skills || slot_opt.is_some())
                    && root.is_root_skill_target_ok(uid, slot_opt, SSID_KNOCK_BACK, tu)
                {
                    return Some(CandidateAction::with_slot(
                        9,
                        slot_opt.map_or(-1, |i| i as i8),
                        before.tile,
                        c.target_uid,
                        100,
                    ));
                }
            }
        }
        return None;
    }

    // 2. Pure walk movement (`tiles_moved` incremented without using any skill/swap; tolerates passive positional effects like `EFF2_STEADY_BRACE_BROKEN`)
    let before_standing_in_fire = before.tile >= 0
        && (before.tile as usize) < root.map.n_tiles
        && before.exposed_to_tile_fire()
        && root.fire_tile_turns[before.tile as usize] > 0;
    if after.tile != before.tile
        && after.tile >= 0
        && (after.tile as usize) < root.map.n_tiles
        && after.tiles_moved > before.tiles_moved
        && !before.is_rooted()
        && root.occ_actor[after.tile as usize] < 0
        && after.used_skill == before.used_skill
        && (after.flags & FL_IS_RANGED) == (before.flags & FL_IS_RANGED)
        && after.is_rooted() == before.is_rooted()
        && ((before.effects & (EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE)) == 0 || before_standing_in_fire)
        && !root.is_root_turn_prev_tile(uid, after.tile)
        && (zoc_count_at(root, before.tile, before.side) == 0 || before.is_pale_ghost())
    {
        let mut d_before = 99i32;
        let mut d_after = 99i32;
        for j in 0..root.n_actors {
            let e = &root.actors[j];
            if e.alive() && !e.non_combatant() && e.side != before.side && e.tile >= 0 {
                d_before = d_before.min(root.map.tile_dist(before.tile, e.tile));
                d_after = d_after.min(root.map.tile_dist(after.tile, e.tile));
            }
        }
        let mv_kind = if d_after < d_before { MOVE_ENGAGE_KIND } else { MOVE_SCREEN_KIND };
        return Some(CandidateAction::new(mv_kind, after.tile, -1, 100));
    }

    // 2b. 1-hex Move Under Cover
    if after.tile != before.tile
        && after.tile >= 0
        && (after.tile as usize) < root.map.n_tiles
        && root.map.tile_dist(before.tile, after.tile) == 1
        && zoc_count_at(root, before.tile, before.side) > 0
        && ((before.effects & EFF_COVERED_BY_ALLY) != 0 || before.move_under_cover_ready != 0)
        && !before.is_rooted()
        && root.occ_actor[after.tile as usize] < 0
        && has_live_usable(SSID_MOVE_UNDER_COVER)
    {
        let sl = before.find_skill_slot_idx(SSID_MOVE_UNDER_COVER).map_or(-1, |i| i as i8);
        return Some(CandidateAction::with_slot(PASSING_STEP_KIND, sl, after.tile, -1, 100));
    }

    // 2c. Rotation (`kind=14`: swapped positions with an adjacent living same-side ally)
    if after.tile != before.tile
        && after.tile >= 0
        && (after.tile as usize) < root.map.n_tiles
        && after.used_skill != 0
        && after.ap < before.ap
        && root.map.tile_dist(before.tile, after.tile) == 1
        && root.occ_actor[after.tile as usize] >= 0
        && has_live_usable(SSID_ROTATION)
    {
        let au = root.occ_actor[after.tile as usize] as usize;
        if au != uid
            && au < root.n_actors
            && root.actors[au].alive()
            && root.actors[au].side == before.side
            && probe.actors[au].tile == before.tile
        {
            let sl = before.find_skill_slot_idx(SSID_ROTATION).map_or(-1, |i| i as i8);
            return Some(CandidateAction::with_slot(14, sl, after.tile, au as i16, 100));
        }
    }

    // 3. Clean in-place stances, recover, take_aim, reload
    if after.tile == before.tile {
        if after.fat < before.fat
            && before.fat > 0
            && before.used_skill == 0
            && !before.is_uc_deathless()
            && before.ap >= before.dynamic_ap_max()
            && (before.skills & SK_RECOVER) != 0
            && has_live_usable(SSID_RECOVER)
        {
            let sl = before.find_skill_slot_idx(SSID_RECOVER).map_or(-1, |i| i as i8);
            return Some(CandidateAction::with_slot(2, sl, before.tile, -1, 100));
        }
        if (before.effects & EFF_SHIELDWALL) == 0
            && (after.effects & EFF_SHIELDWALL) != 0
            && has_live_usable(SSID_SHIELDWALL)
        {
            let sl = before.find_skill_slot_idx(SSID_SHIELDWALL).map_or(-1, |i| i as i8);
            return Some(CandidateAction::with_slot(5, sl, before.tile, -1, 100));
        }
        if (before.effects & EFF_SPEARWALL) == 0
            && (after.effects & EFF_SPEARWALL) != 0
            && has_live_usable(SSID_SPEARWALL)
        {
            let sl = before.find_skill_slot_idx(SSID_SPEARWALL).map_or(-1, |i| i as i8);
            return Some(CandidateAction::with_slot(35, sl, before.tile, -1, 100));
        }
        if (before.effects & EFF_RIPOSTE) == 0
            && (after.effects & EFF_RIPOSTE) != 0
            && has_live_usable(SSID_RIPOSTE)
        {
            let sl = before.find_skill_slot_idx(SSID_RIPOSTE).map_or(-1, |i| i as i8);
            return Some(CandidateAction::with_slot(RIPOSTE_KIND, sl, before.tile, -1, 100));
        }
        if (before.effects & EFF_INDOMITABLE) == 0
            && (after.effects & EFF_INDOMITABLE) != 0
            && has_live_usable(SSID_INDOMITABLE)
        {
            let sl = before.find_skill_slot_idx(SSID_INDOMITABLE).map_or(-1, |i| i as i8);
            return Some(CandidateAction::with_slot(3, sl, before.tile, -1, 100));
        }
        if (before.effects & EFF_ADRENALINE) == 0
            && (after.effects & EFF_ADRENALINE) != 0
            && has_live_usable(SSID_ADRENALINE)
        {
            let sl = before.find_skill_slot_idx(SSID_ADRENALINE).map_or(-1, |i| i as i8);
            return Some(CandidateAction::with_slot(4, sl, before.tile, -1, 100));
        }
        if (before.effects & EFF_TAKE_AIM) == 0
            && (after.effects & EFF_TAKE_AIM) != 0
            && has_live_usable(SSID_TAKE_AIM)
        {
            let sl = before.find_skill_slot_idx(SSID_TAKE_AIM).map_or(-1, |i| i as i8);
            return Some(CandidateAction::with_slot(12, sl, before.tile, -1, 100));
        }
        if (before.flags & FL_IS_LOADED) == 0
            && (after.flags & FL_IS_LOADED) != 0
            && after.ammo <= before.ammo
            && (before.skills & SK_RELOAD) != 0
        {
            let sl = before
                .find_skill_slot_idx(SSID_RELOAD)
                .or_else(|| before.find_skill_slot_idx(SSID_RELOAD_HANDGONNE))
                .map_or(-1, |i| i as i8);
            if (!live_skills || sl >= 0) && (sl < 0 || !before.is_live_slot_idx_root_unusable(sl as usize)) {
                return Some(CandidateAction::with_slot(RELOAD_KIND, sl, before.tile, -1, 100));
            }
        }
    }

    None
}

/// A ranged attack counts every engaged frontliner. Only steady allies
/// supply cover tiles when evaluating a move.
struct FrontLine {
    nearest_foe: i32,
    engaged: bool,
    tiles: [i16; MAX_ACTORS],
    len: usize,
}

impl StepContext<'_> {
    // Cached only for this decision. A completed action returns from step_ordinary,
    // so the next skill, step or attack always starts with a fresh context.
    #[inline]
    fn actor_zoc(&self, b: &FlatBattleState, i: usize) -> i32 {
        let slot = &self.contacts[i];
        let cached = slot.get();
        if cached >= 0 {
            return i32::from(cached);
        }
        let a = &b.actors[i];
        let count = zoc_count_at(b, a.tile, a.side);
        slot.set(count as i8);
        count
    }

    fn pins(&self, b: &FlatBattleState) -> &crate::policy::RangedPinThreatMap {
        self.pins.get_or_init(|| crate::policy::RangedPinThreatMap::compute(b, self.uid, self.foes))
    }

    fn front_line(&self, b: &FlatBattleState) -> &FrontLine {
        self.front.get_or_init(|| {
            let mut line = FrontLine { nearest_foe: 99, engaged: false, tiles: [0; MAX_ACTORS], len: 0 };
            for (j, al) in b.actors[..b.n_actors].iter().enumerate() {
                if j == self.uid || !al.alive() || al.non_combatant() || al.side != self.side
                    || al.is_summon() || al.is_ranged() || al.is_chief() || al.tile < 0
                {
                    continue;
                }
                for &fi in self.foes {
                    line.nearest_foe = line.nearest_foe.min(b.map.tile_dist(al.tile, b.actors[fi].tile));
                }
                if self.actor_zoc(b, j) > 0 {
                    line.engaged = true;
                    if al.morale != MORALE_FLEEING {
                        line.tiles[line.len] = al.tile;
                        line.len += 1;
                    }
                }
            }
            line
        })
    }
}

/// Read-only actor and foe data captured once at the start of the decision.
struct StepContext<'a> {
    contacts: [std::cell::Cell<i8>; MAX_ACTORS],
    front: std::cell::OnceCell<FrontLine>,
    pins: std::cell::OnceCell<crate::policy::RangedPinThreatMap>,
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
    if regime == REGIME_NO_FALLBACK || uid >= b.n_actors || uid >= b.actors.len() {
        return 0;
    }
    match super::step_by_script(b, uid) {
        Some(result) => result,
        None => match super::tactics::maw_to_shun(b, uid) {
            Some(maw) => step_away_from_maw(b, uid, regime, maw),
            None => step_ordinary(b, uid, regime),
        },
    }
}

/// An ordinary step that does not end in the reach of a kraken.
fn step_away_from_maw(b: &mut FlatBattleState, uid: usize, regime: u8, maw: usize) -> u8 {
    if super::tactics::leave_the_maw(b, uid, maw) {
        return 1;
    }
    let before = b.clone();
    let code = step_ordinary(b, uid, regime);
    let (from, to, maw) = (before.actors[uid].tile, b.actors[uid].tile, b.actors[maw].tile);
    if to >= 0 && to != from && maw >= 0 && b.map.tile_dist(to, maw) <= 1 {
        *b = before;
        return 0;
    }
    code
}

/// The part of `step_actor_regime` after the scripts, for callers that have already asked them.
pub fn step_ordinary(b: &mut FlatBattleState, uid: usize, regime: u8) -> u8 {
    if uid >= b.n_actors || uid >= b.actors.len() {
        return 0;
    }
    let regime = if regime == REGIME_ENEMY_BC || regime == REGIME_ENEMY_AGGRO_PURE {
        REGIME_ENEMY_AGGRO
    } else {
        regime
    };
    let a = b.actors[uid];
    if !a.alive() || a.tile < 0 || a.is_swallowed() {
        return 0;
    }
    let standing_in_fire = super::frontier_skills::exposure::harmful_ground(b,&a,a.tile);
    let has_0ap_ps = (a.passing_step_ready != 0
        && (a.skills & SK_PASSING_STEP) != 0
        && !a.is_rooted()
        && !a.has_shield())
        || ((a.tac_abil_mask & TAC_RF_GAIN_GROUND) != 0 && a.n_gain_ground_tiles > 0 && !a.is_rooted());
    let has_0ap_bv = (a.tac_abil_mask & TAC_RF_BESTIAL_VIGOR) != 0
        && a.bestial_vigor_spent == 0
        && !a.is_live_slot_root_unusable(SSID_RF_BESTIAL_VIGOR);
    if a.ap < 2 && !has_0ap_ps && !has_0ap_bv && !(standing_in_fire && a.ap >= 1) {
        return if a.can_second_wind_wait() { 2 } else { 0 };
    }
    let side = a.side;
    let my_zoc = crate::hex::actor_zoc_count_at(b,uid,a.tile);

    // 1. Break free from Net / Root / Web (exact `SSID_BREAK_FREE` costs; defer when ranged can shoot or adjacent 1-hit kill!)
    if a.is_rooted() {
        let def_bf_ap = if (a.effects2 & EFF2_ANGLER_NET_6AP) != 0 { 6 } else { 4 };
        let (bf_ap, bf_fat) = a.slot_ap_fat(SSID_BREAK_FREE, def_bf_ap, 15);
        if a.ap >= bf_ap && a.can_afford_skill_fat(bf_fat) {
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

    let maw = super::tactics::maw_to_shun(b, uid);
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
        if e.alive() && !e.non_combatant() && !e.is_immobile_mortar() && e.side != side && e.tile >= 0 && b.tracks_foe(uid, i) {
            let d = b.map.tile_dist(a.tile, e.tile);
            // Its arms are to be fought, which hurts it too; whoever has to walk up to it stays away.
            if maw == Some(i) && d > 1 && a.pri_max_r <= 1 {
                continue;
            }
            foes[nf] = i;
            nf += 1;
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
        contacts: [const { std::cell::Cell::new(-1) }; MAX_ACTORS],
        front: std::cell::OnceCell::new(),
        pins: std::cell::OnceCell::new(),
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

    if b.map.is_night && b.has_own_ai(uid) && a.has_skill_slot(SSID_GRANT_NIGHT_VISION) {
        if let Some(tile) = super::field_skills::best_night_tile(b, uid) {
            if super::field_skills::grant_night(b, uid, tile) { return 1; }
        }
    }
    if a.is_ranged() && backline::reposition(b, &ctx) {
        return 1;
    }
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

    if regime == REGIME_DEFAULT && a.skills & SK_THROW_NET != 0
        && super::nets::equipped_frontline(b, uid, &foes[..nf]) {
        return 1;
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
        && a.ap >= 5 && a.can_afford_skill_fat(25)
    {
        b.actors[uid].ap -= 5;
        b.actors[uid].pay_action_fatigue(25);
        b.actors[uid].used_skill = 1;
        b.actors[uid].effects |= EFF_INDOMITABLE;
        return 1;
    }
    let (sw_ap_s, sw_fat_s_raw) = shieldwall_costs(b, uid);
    let sw_fat_s = a.active_skill_fat_cost(sw_fat_s_raw);
    if a.is_lich() && a.has_shield() && (a.skills & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0 && a.ap >= sw_ap_s && a.can_afford_skill_fat(sw_fat_s) {
        if my_zoc >= 2 || a.hp_pct() < 0.65 || (b.round <= 2 && n_ranged_foes >= 3) {
            b.actors[uid].ap -= sw_ap_s;
            b.actors[uid].pay_action_fatigue(sw_fat_s);
            b.actors[uid].used_skill = 1;
            b.actors[uid].effects |= EFF_SHIELDWALL;
            return 1;
        }
    }

    if living_tactics {
        // P8: 0-AP Quick Hands offhand net stow when engaged (`my_zoc >= 1`) with 1H melee weapon -> Double Grip (+25% dmg)!
        if my_zoc >= 1 && !a.is_ranged() && !a.is_2h() && a.ap >= 4 && (a.flags2 & FL2_HAS_OFFHAND_NET) != 0 {
            let has_net_hvt = (a.skills & SK_THROW_NET) != 0 && a.ap >= 5 && a.can_afford_skill_fat(15)
                && foes[..nf].iter().any(|&fi| {
                    let fe = &b.actors[fi];
                    crate::combat::can_net_target(fe)
                        && (fe.flags & (FL_HVT_ELITE | FL_HVT_CASTER)) != 0
                        && b.map.tile_dist(a.tile, fe.tile) <= 2
                });
            if !has_net_hvt && execute_qh_swap(b, uid, QH_SUB_STOW_NET) {
                return 1;
            }
        }
        // P12: Juggernaut Charge (`actives.rf_swordmaster_charge`) base policy
        if my_zoc == 0 && !a.is_rooted() && (a.skills & SK_JUGGERNAUT_CHARGE) != 0 && a.ap >= 5
            && a.hp_pct() >= 0.55 && a.can_afford_skill_fat(43)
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

    if a.disarm_turns > 0 && my_zoc > 0 && a.n_bag_weapons == 0 {
        let target = foes[..nf].iter().copied().filter(|&i| super::assault::can_punch(b, uid, i))
            .min_by_key(|&i| b.actors[i].hp);
        if target.is_some_and(|ti| super::assault::punch(b, uid, ti)) { return 1; }
    }
    if let Some(result) = engagement::try_attacks_and_walls(b, &ctx, pri, living_tactics, adj_unhold_fling, sw_ap_s, sw_fat_s) {
        return result;
    }

    // 10. Disciplined R1 Wait + Gen 86 P1 #5 Pure-Melee Opening HoldLine + Gen 86.1 High-Ground Line Lock (`cand[0]` parity with live Plan A!)
    let bypass_hold_for_fire = standing_in_fire && my_zoc == 0 && !a.is_rooted();
    let has_pre_spw_yield_r = regime == REGIME_DEFAULT
        && my_zoc == 0
        && a.wait_spent == 0
        && ((a.perks & PERK_DECISIVE) == 0 || b.round == 1)
        && b.tq_head < b.tq_tail
        && crate::policy::has_pre_spearwall_yield_ally(b, uid, &foes[..nf]);
    if !bypass_hold_for_fire && has_pre_spw_yield_r {
        return 2;
    }
    let is_main_shield_tank_r = a.has_shield()
        && !a.is_ranged()
        && !a.is_chief()
        && (a.effective_mdef(0) >= 24
            || (a.effective_mdef(0) >= 22 && (a.body_arm as i32 + a.head_arm as i32) >= 220))
        && a.hp_pct() >= 0.72;
    let engaged_allies_r_pre = (0..b.n_actors)
        .filter(|&j| {
            let al = &b.actors[j];
            al.alive()
                && !al.non_combatant()
                && al.side == side
                && !al.is_ranged()
                && al.tile >= 0
                && ctx.actor_zoc(b, j) >= 1
        })
        .count();
    let n_active_foes_r = foes[..nf]
        .iter()
        .filter(|&&fi| b.actors[fi].morale != MORALE_FLEEING)
        .count();
    let can_seize_precontact_crest_r = !has_pre_spw_yield_r
        && crate::policy::can_seize_imminent_contested_crest_ev_rs(
            b,
            uid,
            &foes[..nf],
            n_active_foes_r,
            false,
        );
    let suppress_tank_lag_wait = (b.round <= 2
        && a.wait_spent == 0
        && my_zoc == 0
        && can_seize_precontact_crest_r)
        || (b.round == 1
            && a.wait_spent == 0
            && my_zoc == 0
            && is_main_shield_tank_r
            && (min_ed <= 5 || engaged_allies_r_pre >= 1)
            && !has_pre_spw_yield_r
            && (0..b.n_actors).any(|j| {
                if j == uid {
                    return false;
                }
                let al = &b.actors[j];
                al.alive()
                    && !al.non_combatant()
                    && al.side == side
                    && !al.has_shield()
                    && !al.is_ranged()
                    && !al.is_chief()
                    && al.tile >= 0
                    && b.map.tile_dist(a.tile, al.tile) <= 3
                    && (al.wait_spent != 0 || al.init > a.init + 10)
            }));
    if !bypass_hold_for_fire && !suppress_tank_lag_wait && b.round == 1 && a.wait_spent == 0 && my_zoc == 0 && min_ed >= 6
        && regime != REGIME_AGGRESSIVE_HVT && regime != REGIME_ENEMY_AGGRO && b.tq_head < b.tq_tail
    {
        return 2;
    }
    // Round 1 Phase 1 Shield-First Wait: unshielded 1-tile melee (including 4-AP 1H Warhammer/Cleaver)
    // yields Phase 1 so nearby unacted shield tanks advance and establish the frontline first!
    let r1_p1_unsh1_wait_for_shields = !bypass_hold_for_fire
        && b.round == 1
        && a.wait_spent == 0
        && my_zoc == 0
        && engaged_allies_r_pre == 0
        && !a.has_shield()
        && !a.is_ranged()
        && !a.is_chief()
        && pri.max_r == 1
        && (a.perks & (PERK_LONE_WOLF | PERK_DECISIVE)) == 0
        && regime != REGIME_AGGRESSIVE_HVT
        && regime != REGIME_ENEMY_AGGRO
        && b.tq_head < b.tq_tail
        && {
            let mut near_melee_foes = 0i32;
            let mut has_imm_kill = false;
            let max_s = ((a.ap - pri.ap_cost).max(0) / 2) as i32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                if fe.alive() && fe.tile >= 0 && fe.morale != MORALE_FLEEING && !fe.is_stunned() {
                    let df = b.map.tile_dist(a.tile, fe.tile);
                    if !fe.is_ranged() && df <= 7 {
                        near_melee_foes += 1;
                    }
                    if df <= 1 + max_s && (fe.hp <= 25 || (fe.body_arm <= 30 && fe.hp_pct() <= 0.40)) {
                        has_imm_kill = true;
                    }
                }
            }
            near_melee_foes >= 2 && !has_imm_kill
        }
        && (0..b.n_actors).any(|j| {
            if j == uid { return false; }
            let al = &b.actors[j];
            al.alive()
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
                && b.map.tile_dist(a.tile, al.tile) <= 4
        });
    if r1_p1_unsh1_wait_for_shields {
        return 2;
    }
    if !bypass_hold_for_fire && !suppress_tank_lag_wait && !b.has_own_ai(uid) && !b.is_mirror && b.round <= 6 && my_zoc == 0 && !a.is_ranged()
        && regime != REGIME_AGGRESSIVE_HVT && regime != REGIME_ENEMY_AGGRO
    {
        let mut engaged_allies_r = 0usize;
        let mut n_ranged_allies_r = 0usize;
        let mut min_ally_lvl = 99i32;
        for j in 0..b.n_actors {
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && al.tile >= 0 {
                if al.is_ranged() { n_ranged_allies_r += 1; }
                if ctx.actor_zoc(b, j) >= 1 { engaged_allies_r += 1; }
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
            if !a.is_rooted()
                && (a.effects & (EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE)) == 0
                && a.ap >= 3
                && (min_ed + 1 <= elev_avg_d || cur_dist_elev >= 2)
            {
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
                    if walk_along(b, uid, best_ht, &rg_h) {
                        return 1;
                    }
                }
            }
            if a.wait_spent == 0 && (a.perks & PERK_DECISIVE) == 0 && b.tq_head < b.tq_tail {
                return 2;
            }
            return 0;
        }
        // Case 3: Pure-melee pre-contact opening HoldLine (R1-R4); allow a crowded Lone Wolf to step out and activate +15%,
        // and allow a shielded frontliner in R1-R2 to seize a reachable forward contested high-ground crest (`can_seize_precontact_crest_r`).
        let lw_needs_space = (a.perks & PERK_LONE_WOLF) != 0 && !b.actor_lone_wolf_valid_pos(uid);
        if !a.is_chief() && !lw_needs_space && !can_seize_precontact_crest_r && b.round <= 4 && min_ed >= 4 {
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
    if !bypass_hold_for_fire && !b.has_own_ai(uid) && is_unsh_reach2_r && my_zoc == 0 && min_ed > pri.max_r
        && a.wait_spent == 0 && b.round <= 3 && ((a.perks & PERK_DECISIVE) == 0 || b.round == 1) && b.tq_head < b.tq_tail
    {
        let mut has_unacted_front1_near = false;
        for j in 0..b.n_actors {
            if j == uid { continue; }
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon()
                && !al.is_ranged() && !al.is_chief()
                && (al.has_shield() || AttackProfile::primary_of(al).max_r <= 1)
                && al.is_turn_done == 0 && al.ap >= 4 && !al.is_stunned()
                && al.tile >= 0 && b.map.tile_dist(a.tile, al.tile) <= 4
            {
                has_unacted_front1_near = true;
                break;
            }
        }
        let mut has_unacted_melee_near = false;
        for &fi in &foes[..nf] {
            let fe = &b.actors[fi];
            if !fe.is_ranged() && fe.has_zoc() && fe.morale != MORALE_FLEEING && fe.is_turn_done == 0
                && ctx.actor_zoc(b, fi) == 0
            {
                let df = b.map.tile_dist(a.tile, fe.tile);
                if (2..=5).contains(&df) {
                    has_unacted_melee_near = true;
                    break;
                }
            }
        }
        if has_unacted_front1_near || has_unacted_melee_near {
            return 2;
        }
    }

    if let Some(result) = movement::try_movement(b, &ctx, pri, living_tactics, is_unsh_reach2_r) {
        return result;
    }

    // 12. Berserk post-kill Adrenaline follow-up (or d==2 snow/swamp-safe initiative tempo jump with leftover AP).
    let (adr_ap,adr_fat) = a.slot_ap_fat(SSID_ADRENALINE,1,20);
    if (a.skills & SK_ADRENALINE) != 0 && !a.is_live_slot_root_unusable(SSID_ADRENALINE) && (a.effects & EFF_ADRENALINE) == 0 && a.ap >= adr_ap && a.can_afford_skill_fat(adr_fat) {
        let mut fire_adr = a.berserk_spent != 0;
        if !fire_adr && a.ap <= 3 && a.tile >= 0 && (a.fat_max - a.fat).max(0) >= adr_fat + 18 {
            let a_lvl = b.map.levels[a.tile as usize];
            let my_next_init = a.stat_initiative() + (a.fat.min(a.fat_rec.max(0)) as f32) * if (a.perks & PERK_RELENTLESS) != 0 { 0.5 } else { 1.0 };
            for &fi in &foes {
                let fe = &b.actors[fi];
                if !fe.alive() || fe.tile < 0 || fe.morale == MORALE_FLEEING || fe.is_ranged() || b.map.tile_dist(a.tile, fe.tile) != 2 {
                    continue;
                }
                let foe_next_init = fe.stat_initiative() + (fe.fat.min(fe.fat_rec.max(0)) as f32) * if (fe.perks & PERK_RELENTLESS) != 0 { 0.5 } else { 1.0 };
                if foe_next_init < my_next_init - 5.0 {
                    continue;
                }
                let mut ok_step = false;
                for dir in 0..6 {
                    let mid = b.map.neighbors[a.tile as usize][dir];
                    if mid < 0 || b.map.static_blocked[mid as usize] != 0 || b.occ_actor[mid as usize] >= 0 {
                        continue;
                    }
                    if b.map.tile_dist(mid, fe.tile) == 1 && (b.map.levels[mid as usize] - a_lvl).abs() <= 1 && (b.map.levels[fe.tile as usize] - b.map.levels[mid as usize]).abs() <= 1 {
                        let (sap, sfat) = b.front_step_cost(&a,a.tile,mid,a.step_ap_fat(b.map.bad_terrain[mid as usize], b.map.levels[mid as usize] - a_lvl));
                        if sap + pri.ap_cost <= a.ap_max && (a.fat_max - a.fat).max(0) - adr_fat + a.fat_rec.max(0) >= sfat + pri.fat_cost {
                            ok_step = true;
                            break;
                        }
                    }
                }
                if ok_step {
                    fire_adr = true;
                    break;
                }
            }
        }
        if fire_adr {
            b.actors[uid].ap -= adr_ap;
            b.actors[uid].pay_action_fatigue(adr_fat);
            b.actors[uid].used_skill = 1;
            b.actors[uid].effects |= EFF_ADRENALINE;
            return 1;
        }
    }

    // 13. Reforged `perk.rf_second_wind`: Wait to recover AP up to `min(4, max_ap)` even when last in turn order.
    if b.actors[uid].can_second_wind_wait() {
        return 2;
    }

    0
}
