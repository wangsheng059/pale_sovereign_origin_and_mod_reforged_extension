//! Candidate construction, deterministic ordering and enemy response selection.

use super::actions::*;
use super::defense::{
    aoe_has_unsafe_riposte_rs, can_one_shot_kill_from_tile_rs, can_walk_and_match_rotation_swings,
    evaluate_riposte_window_rs, evaluate_spearwall_potential_rs,
    is_unshielded_encirclement_pocket_rs, reach2_tile_turn_exposure, riposte_counter_risk_rs,
    shield_bash_fat, shieldwall_costs, shieldwall_precontact_threat,
};
use super::necromancy::{can_cast_weaken, find_adj_or_self_corpse, weaken_target_score};
use super::focus::is_side_focus_target;
use super::geometry::{
    aoe_reap_or_thresh_tiles, aoe_split_tiles, aoe_swing_tiles, eval_aoe_tiles,
    eval_aoe_tiles_layer, handgonne_cone_tiles,
};
use super::equipment::juggernaut_charge_info;
use super::ghost::{ghost_can_act, ghost_wail_targets, is_morale_target, nether_landing};
use super::tactics::{can_ally_escape_under_cover, puncture_profile};
use super::threat::{
    enemy_aoe_reach2_exposure_penalty, enemy_threat_score, is_armor_breaker_melee,
    is_unreachable_fleeing_foe, melee_1tile_needs_footwork_escape, melee_formation_anchor_tile,
    ranged_snipe_adjust, throw_spear_shield_worth,
};
use super::control::{
    best_pre_rally_step_tile, has_adjacent_hostile_within_lvl1, has_linked_shieldwall,
    has_usable_ammo, has_valid_knockback_dest, is_ranged_ammo_depleted,
};
use crate::combat::*;
use crate::hex::{compute_reachable, has_los, has_los_actors, zoc_count_at};
use crate::state::*;

mod attacks;
mod control;
mod mentor;
mod movement;
mod support;
mod utility;

/// Precomputed information shared across candidate families for one actor.
struct CandidateContext<'a> {
    b: &'a FlatBattleState,
    uid: usize,
    a: FlatActor,
    side: u8,
    my_zoc: i32,
    foes: &'a [usize],
    n_active_foes: usize,
    n_ranged_foes: i32,
    has_necro: bool,
    has_active_heavy_melee_foe: bool,
    all_flee_unreach: bool,
    min_foe_d_pre: i32,
    has_orc_charger_threat: bool,
    has_beast_rush_threat: bool,
    min_charger_d: i32,
    has_unacted_melee_2_4: bool,
    engaged_allies_pre: i32,
    is_wide_enum: bool,
    is_unpruned_audit: bool,
}

/// Insert candidate into `alts`, deduplicating by `(kind, slot_idx, dest_tile, target_uid)` and keeping highest `prio_q`.
#[inline]
fn push_cand_dedup(alts: &mut Vec<CandidateAction>, cand: CandidateAction) {
    for existing in alts.iter_mut() {
        let slot_compatible = existing.slot_idx == cand.slot_idx
            || (existing.slot_idx == -1 && cand.slot_idx >= 0)
            || (existing.slot_idx >= 0 && cand.slot_idx == -1);
        if existing.kind == cand.kind
            && slot_compatible
            && existing.dest_tile == cand.dest_tile
            && existing.target_uid == cand.target_uid
        {
            if existing.slot_idx == -1 && cand.slot_idx >= 0 {
                existing.slot_idx = cand.slot_idx;
            }
            if cand.prio_q > existing.prio_q {
                existing.prio_q = cand.prio_q;
            }
            return;
        }
    }
    alts.push(cand);
}

/// A sparse root still needs a concrete response to a pending strike.
/// Keep legal emergency defenses without forcing a stance on quiet turns.
fn sparse_defense(ctx: &CandidateContext<'_>, options: &mut Vec<CandidateAction>) {
    let CandidateContext { b, a, uid, my_zoc, foes, .. } = *ctx;
    if !ctx.is_wide_enum || !options.iter().all(|c| matches!(c.kind, 1 | HOLD_PASS_KIND))
        || !options.iter().any(|c| c.kind == 1) { return; }
    let poised = foes.iter().any(|&i| {
        let e = &b.actors[i];
        if e.is_turn_done != 0 || e.is_stunned() || e.disarm_turns > 0 || e.morale == MORALE_FLEEING
            || !b.turn_queue[b.tq_head..b.tq_tail].contains(&(i as u16)) { return false; }
        let p = AttackProfile::primary_of(e);
        let dist = b.map.tile_dist(e.tile, a.tile);
        (e.wait_spent == 0 || e.ap >= p.ap_cost && e.can_afford_skill_fat(p.fat_cost))
            && p.primary_reaches(&b.map,e,e.tile,&a,dist)
            && (!p.is_ranged || has_usable_ammo(e) && crate::hex::can_aim(b,i,e.tile,a.tile))
    });
    if poised && a.has_shield() && a.skills & SK_SHIELDWALL != 0 && a.effects & EFF_SHIELDWALL == 0
        && !a.is_live_slot_root_unusable(SSID_SHIELDWALL) {
        let (ap,fat) = shieldwall_costs(b,uid);
        if a.ap >= ap && a.can_afford_skill_fat(fat) {
            let slot = a.find_skill_slot_idx(SSID_SHIELDWALL).map_or(-1, |i| i as i8);
            options.push(CandidateAction::with_slot(5,slot,a.tile,-1,48));
        }
    }
    if !poised && my_zoc == 0 && can_use_recover(&a) && a.fat > a.fat_rec.max(0) {
        let slot = a.find_skill_slot_idx(SSID_RECOVER).map_or(-1, |i| i as i8);
        options.push(CandidateAction::with_slot(2,slot,a.tile,-1,40));
    }
}

/// Sort scored `(score, target_uid)` pairs descending and push up to `cap` candidates bound to `slot_idx`.
fn push_top_targets_slot(
    alts: &mut Vec<CandidateAction>,
    items: &mut Vec<(f32, i16)>,
    cap: usize,
    kind: u8,
    slot_idx: i8,
    dest_tile: i16,
    base_prio: i16,
    step_drop: i16,
) {
    items.sort_by(|x, y| {
        y.0.partial_cmp(&x.0)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then(x.1.cmp(&y.1))
    });
    for (idx, &(_, tgt)) in items.iter().take(cap).enumerate() {
        let p = base_prio - (idx as i16) * step_drop;
        push_cand_dedup(alts, CandidateAction { kind, slot_idx, dest_tile, target_uid: tgt, prio_q: p });
    }
}

/// Sort scored `(score, target_uid)` pairs descending and push up to `cap` candidates with `slot_idx = -1`.
fn push_top_targets(
    alts: &mut Vec<CandidateAction>,
    items: &mut Vec<(f32, i16)>,
    cap: usize,
    kind: u8,
    dest_tile: i16,
    base_prio: i16,
    step_drop: i16,
) {
    push_top_targets_slot(alts, items, cap, kind, -1, dest_tile, base_prio, step_drop);
}

/// Sort scored `(score, tile)` pairs descending and push up to `cap` distinct tile candidates bound to `slot_idx`.
fn push_top_tiles_slot(
    alts: &mut Vec<CandidateAction>,
    items: &mut Vec<(f32, i16)>,
    cap: usize,
    kind: u8,
    slot_idx: i8,
    base_prio: i16,
    step_drop: i16,
) {
    items.sort_by(|x, y| {
        y.0.partial_cmp(&x.0)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then(x.1.cmp(&y.1))
    });
    for (idx, &(_, tile)) in items.iter().take(cap).enumerate() {
        let p = base_prio - (idx as i16) * step_drop;
        push_cand_dedup(alts, CandidateAction { kind, slot_idx, dest_tile: tile, target_uid: -1, prio_q: p });
    }
}

/// Sort scored `(score, tile)` pairs descending and push up to `cap` distinct tile candidates with `slot_idx = -1`.
fn push_top_tiles(
    alts: &mut Vec<CandidateAction>,
    items: &mut Vec<(f32, i16)>,
    cap: usize,
    kind: u8,
    base_prio: i16,
    step_drop: i16,
) {
    push_top_tiles_slot(alts, items, cap, kind, -1, base_prio, step_drop);
}

fn finish_candidates<const EXISTS: bool>(
    mut out: Vec<CandidateAction>,
    mut alts: Vec<CandidateAction>,
    max_k: usize,
) -> Vec<CandidateAction> {
    if EXISTS {
        return alts;
    }
    alts.sort_by(|x, y| {
        y.prio_q
            .cmp(&x.prio_q)
            .then(x.kind.cmp(&y.kind))
            .then(x.slot_idx.cmp(&y.slot_idx))
            .then(x.target_uid.cmp(&y.target_uid))
            .then(x.dest_tile.cmp(&y.dest_tile))
    });
    for c in alts {
        if out.len() >= max_k {
            break;
        }
        out.push(c);
    }
    out
}

/// Strict overwhelming endgame mop-up detector:
/// NEVER fires in Rounds 1-3 while active foes remain (protects all early/mid high-ground defense).
/// Fires ONLY when:
/// - zero non-fleeing foes remain (`n_active_foes == 0`), OR
/// - `round >= 4`, `<= 3` non-fleeing foes remain, and `>= 2x` living non-fleeing non-summon allies (min 4), OR
/// - `round >= 4`, only fleeing + pure-ranged kiting foes (`<= 4` active) remain, and `>= n_active_foes + 2` living allies.
pub(super) fn is_overwhelming_endgame_mopup(
    b: &FlatBattleState,
    side: u8,
    foes: &[usize],
    n_active_foes: usize,
) -> bool {
    if foes.is_empty() {
        return false;
    }
    if n_active_foes == 0 {
        return true;
    }
    if b.round < 4 {
        return false;
    }
    let mut n_living_allies = 0usize;
    for j in 0..b.n_actors {
        let al = &b.actors[j];
        if al.alive()
            && !al.non_combatant()
            && al.side == side
            && !al.is_summon()
            && al.morale != MORALE_FLEEING
            && al.tile >= 0
        {
            n_living_allies += 1;
        }
    }
    if n_active_foes <= 3 && n_living_allies >= (n_active_foes * 2).max(4) {
        return true;
    }
    let all_active_ranged = foes.iter().all(|&fi| {
        let fe = &b.actors[fi];
        fe.morale == MORALE_FLEEING || (fe.is_ranged() && (fe.flags & FL_HVT_CASTER) == 0)
    });
    all_active_ranged && n_active_foes <= 4 && n_living_allies >= n_active_foes + 2
}

/// Generate up to `max_k` strictly Reforged-0.9.3-legal atomic candidates at a decision node.
/// Gen 79 Phase 1: supports `K <= 32` root multi-target / multi-tile competition AND `K = 6` diverse internal nodes.
pub fn generate_candidates_rs(b: &FlatBattleState, uid: usize, max_k: usize) -> Vec<CandidateAction> {
    generate_candidates_inner::<false>(b, uid, max_k, max_k > 6)
}

/// Root search uses dynamic vectors. Preserve every ranked slot and append
/// Wait if a large set of legal landing/flight tiles filled the NN tensor.
pub(crate) fn search_root_candidates(b: &FlatBattleState, uid: usize, cap: usize) -> Vec<CandidateAction> {
    let mut choices = generate_candidates_inner::<false>(b, uid, usize::MAX - 1, cap > 6);
    if choices.len() > cap {
        let tail_wait = choices[cap..].iter().find(|c| c.kind == 1).copied();
        choices.truncate(cap);
        choices.extend(tail_wait);
    }
    choices
}

/// Gen 88 Round 5.2 (4-Table Alignment): Generate all wide-enumerated candidates BEFORE `max_k` truncation (`Table 2`).
pub fn generate_candidates_unpruned_rs(b: &FlatBattleState, uid: usize) -> Vec<CandidateAction> {
    generate_candidates_inner::<false>(b, uid, usize::MAX, true)
}

/// Exact existence check for a fork in the narrow policy. Never use the
/// result as a ranked candidate list. The real expansion still requests
/// its own width, including the wide rules when applicable.
pub fn has_turn_choice(b: &FlatBattleState, uid: usize) -> bool {
    !generate_candidates_inner::<true>(b, uid, 2, false).is_empty()
}

// EXISTS skips the base entry and may return as soon as any alternative
// exists. Candidate generators can deduplicate or replace actions, never
// delete the last alternative without offering a replacement.
fn generate_candidates_inner<const EXISTS: bool>(b: &FlatBattleState, uid: usize, max_k: usize, is_wide_enum: bool) -> Vec<CandidateAction> {
    let mut out = if EXISTS { Vec::new() } else { Vec::with_capacity(max_k.min(64).max(4)) };
    if uid >= b.actors.len() || uid >= b.n_actors {
        if !EXISTS { out.push(CandidateAction::new(0, -1, -1, 1000)); }
        return out;
    }
    let a = b.actors[uid];
    if !EXISTS { out.push(CandidateAction::new(0, a.tile, -1, 1000)); }
    if !a.alive() || a.tile < 0 || a.ap_max==0 {
        return out;
    }
    if a.is_captive() {
        out.extend(control::break_free_candidate(&a));
        return out;
    }
    let side = a.side;
    let my_zoc = crate::hex::actor_zoc_count_at(b,uid,a.tile);
    let mut alts = Vec::with_capacity(if EXISTS { 4 } else { 28 });
    if is_wide_enum && my_zoc > 0 && a.side == 0 && uid == b.live_root_uid as usize
        && !b.is_mirror && super::equipment::can_draw_sidearm(&a) {
        alts.push(CandidateAction::new(QH_SWAP_KIND, QH_SUB_SIDEARM, -1, 84));
    }

    // Collect living visible enemies once
    let mut foes = [0usize; MAX_ACTORS];
    let mut nf = 0usize;
    let mut n_active_foes = 0usize;
    let mut has_necro = false;
    let mut n_ranged_foes = 0i32;
    let mut has_active_heavy_melee_foe = false;
    for i in 0..b.n_actors {
        let e = &b.actors[i];
        if e.alive() && !e.non_combatant() && !e.is_immobile_mortar() && e.side != side && e.tile >= 0 && b.tracks_foe(uid, i) {
            foes[nf] = i;
            nf += 1;
            if (e.skills & SK_RAISE_UNDEAD) != 0 { has_necro = true; }
            if e.morale != MORALE_FLEEING {
                n_active_foes += 1;
                if e.is_ranged() {
                    n_ranged_foes += 1;
                } else if (e.body_arm + e.head_arm) >= 220 {
                    has_active_heavy_melee_foe = true;
                }
            }
        }
    }
    if a.spare.known && super::cavalry::switch_cost(b,uid).is_some() {
        alts.push(CandidateAction::new(QH_SWAP_KIND, QH_SUB_LANCE, -1, 95));
    }
    if EXISTS && !alts.is_empty() { return alts; }
    if a.disarm_turns > 0 {
        super::assault::fists(b, uid, &foes[..nf], &mut alts);
    }
    if b.live_tame.is_some() {
        super::taming::candidates(b, uid, &foes[..nf], &mut alts, max_k == usize::MAX);
    }
    if EXISTS && !alts.is_empty() { return alts; }
    if a.front.has_actions { super::frontier_skills::candidates(b, uid, &mut alts); }
    if EXISTS && !alts.is_empty() { return alts; }
    if a.skills & (SK_SHAMAN_ROOT | SK_INSECTS | SK_GOBLIN_WHIP | SK_RAISE_UNDEAD) != 0
        || a.has_skill_slot(SSID_HORROR) || a.has_skill_slot(SSID_MIASMA) || a.has_skill_slot(SSID_DRUMS_OF_WAR) {
        super::incantations::candidates(b,uid,&mut alts);
    }
    if EXISTS && !alts.is_empty() { return alts; }
    if a.mount.riding || a.is_flyer() {
        super::rider_actions::candidates(b,uid,&foes[..nf],&mut alts);
        super::innate::candidates(b,uid,&mut alts);
    }
    if (a.flags2 & (FL2_HAS_WARCRY | FL2_HAS_CHARGE) != 0 || a.beast.kind == BeastKind::Unhold)
        && !a.is_stunned() && !a.is_sleeping() && !a.is_swallowed() {
        super::assault::candidates(b,uid,&foes[..nf],&mut alts);
    }
    if EXISTS && !alts.is_empty() { return alts; }
    if nf == 0 {
        return finish_candidates::<EXISTS>(out,alts,max_k);
    }
    let all_flee_unreach = n_active_foes == 0
        && foes[..nf].iter().all(|&fi| is_unreachable_fleeing_foe(b, uid, fi));
    if all_flee_unreach && my_zoc == 0 {
        let pri_chk = AttackProfile::primary_of(&a);
        let has_shot_now = a.is_ranged()
            && has_usable_ammo(&a)
            && foes[..nf].iter().any(|&fi| {
                let fe = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, fe.tile);
                let dl = ((b.map.levels[a.tile as usize] - b.map.levels[fe.tile as usize]) as i32).max(0);
                d >= pri_chk.min_r && d <= pri_chk.max_r + dl && has_los_actors(b, uid, a.tile, fi, fe.tile)
            });
        if !has_shot_now {
            push_cand_dedup(&mut alts, CandidateAction::new(HOLD_PASS_KIND, a.tile, -1, 96));
        }
    }

    if let Some(profile) = super::field_skills::shot_ready(b, uid) {
        let mut shots = Vec::new();
        for &ti in &foes[..nf] {
            if super::field_skills::shot_target(b, uid, ti, &profile) {
                let target = &b.actors[ti];
                let fresh = b.corpse_tile[target.tile as usize] == 0;
                shots.push((enemy_threat_score(target) + if fresh { 25.0 } else { 0.0 }, ti as i16));
            }
        }
        let slot = a.find_skill_slot_idx(SSID_PALE_CORPSE_SHOT).map_or(-1, |i| i as i8);
        push_top_targets_slot(&mut alts, &mut shots, if is_wide_enum {usize::MAX} else {2},
            PALE_CORPSE_SHOT_KIND, slot, a.tile, 92, 2);
    }
    if b.map.is_night && side != 0 && a.has_skill_slot(SSID_GRANT_NIGHT_VISION) {
        if let Some(tile) = super::field_skills::best_night_tile(b, uid) {
            push_cand_dedup(&mut alts, CandidateAction::new(GRANT_NIGHT_VISION_KIND, tile, -1, 99));
        }
    }
    if EXISTS && !alts.is_empty() { return alts; }
    // === A. Pale Sovereign Mentor Atomic Spell Forks (Kinds 24..31, Multi-Target/Multi-Tile!) ===
    if a.is_pale_mentor() {
        mentor::add_mentor_actions(b, uid, &foes[..nf], my_zoc, &mut alts, is_wide_enum);
        if is_wide_enum {
            let mut min_foe_d_m = 99i32;
            for &fi in &foes[..nf] {
                if n_active_foes == 0 || b.actors[fi].morale != MORALE_FLEEING {
                    min_foe_d_m = min_foe_d_m.min(b.map.tile_dist(a.tile, b.actors[fi].tile));
                }
            }
            if !a.is_uc_deathless() && can_use_recover(&a) && a.fat > 0 {
                let ov_m = is_overwhelming_endgame_mopup(b, side, &foes[..nf], n_active_foes);
                let rec_min_m = if ov_m && my_zoc == 0 && a.hp_pct() > 0.45 {
                    0.85f32
                } else if my_zoc >= 1 {
                    0.65f32
                } else {
                    0.45f32
                };
                let rec_p = if (a.fat as f32) >= (a.fat_max as f32) * rec_min_m {
                    80 + ((a.fat * 20) / a.fat_max.max(1))
                } else {
                    28
                };
                let rec_slot = a.find_skill_slot_idx(SSID_RECOVER).map_or(-1, |i| i as i8);
                push_cand_dedup(&mut alts, CandidateAction::with_slot(2, rec_slot, a.tile, -1, rec_p));
            }
            let ctx_m = CandidateContext {
                b,
                uid,
                a,
                side,
                my_zoc,
                foes: &foes[..nf],
                n_active_foes,
                n_ranged_foes,
                has_necro,
                has_active_heavy_melee_foe,
                all_flee_unreach,
                min_foe_d_pre: min_foe_d_m,
                has_orc_charger_threat: false,
                has_beast_rush_threat: false,
                min_charger_d: 99,
                has_unacted_melee_2_4: false,
                engaged_allies_pre: 0,
                is_wide_enum,
                is_unpruned_audit: max_k == usize::MAX,
            };
            // Include Mentor's legal support items (`pale_marrow_paste`, bandages, etc.), UC actives, Wait, and explicit weapon/attack slots (e.g. `pale_corpse_shot` or staff)
            support::add_support_and_items(&ctx_m, &mut alts);
            support::add_uc_actions(&ctx_m, &mut alts);
            let has_explicit_atk_slot = (0..(a.n_skill_slots as usize).min(MAX_SKILL_SLOTS)).any(|si| {
                let sl = &a.skill_slots[si];
                (sl.flags & SSLOT_FL_ATK) != 0 && !a.is_live_slot_idx_root_unusable(si)
            });
            if has_explicit_atk_slot {
                let pri_m = AttackProfile::primary_of(&a);
                let _ = attacks::add_weapon_attacks(&ctx_m, &mut alts, pri_m, false);
            }
            utility::add_wait_and_stances(&ctx_m, &mut alts, min_foe_d_m);
        }
        return finish_candidates::<EXISTS>(out, alts, max_k);
    }

    // === A2. V1.8.0 Unrooted Ghost Active Skills (`49..52`: Nether Step, Banshee Wail, Horrific Wail, Ghost Touch) ===
    if (a.flags2 & FL2_PALE_GHOST) != 0
        || (a.skills & (SK_PALE_NETHER_STEP | SK_PALE_BANSHEE_WAIL | SK_PALE_HORRIFIC_WAIL | SK_PALE_GHOST_TOUCH)) != 0
    {
        if !a.pale.banshee_used && ghost_can_act(&a, SK_PALE_BANSHEE_WAIL, 6, 22) {
            let n_wail = ghost_wail_targets(b, uid, 4).take(4).count();
            if n_wail >= 2 {
                push_cand_dedup(&mut alts, CandidateAction::new(
                    BANSHEE_WAIL_KIND,
                    a.tile,
                    -1,
                    92 + (n_wail as i16) * 4,
                ));
            }
        }
        if ghost_can_act(&a, SK_PALE_NETHER_STEP, 4, 18) && !a.is_rooted() && a.pale.nether_round != b.round as i16 {
            let mut ns_items: Vec<(f32, i16, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 {
                    if let Some(land) = nether_landing(b, a.tile, e.tile) {
                        let s = enemy_threat_score(e)
                            + if e.hp <= 28 { 45.0 } else { 0.0 }
                            + if e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0 { 30.0 } else { 0.0 }
                            + if a.pale.ward == 0 { 20.0 } else { 0.0 };
                        ns_items.push((s, land, fi as i16));
                    }
                }
            }
            ns_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.2.cmp(&y.2)));
            for (idx, &(_, land, fu)) in ns_items.iter().take(2).enumerate() {
                push_cand_dedup(&mut alts, CandidateAction::new(
                    NETHER_STEP_KIND,
                    land,
                    fu,
                    96 - (idx as i16) * 8,
                ));
            }
        }
        if ghost_can_act(&a, SK_PALE_HORRIFIC_WAIL, 5, 18) {
            let mut hw_items: Vec<(f32, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs();
                if is_morale_target(e) && (1..=3).contains(&d) && dl <= 4 {
                    let s = enemy_threat_score(e) + (e.mdef.max(0) as f32) * 1.2 + if e.morale <= MORALE_WAVERING { 25.0 } else { 0.0 };
                    hw_items.push((s, fi as i16));
                }
            }
            push_top_targets(&mut alts, &mut hw_items, 2, HORRIFIC_WAIL_KIND, a.tile, 91, 8);
        }
        if ghost_can_act(&a, SK_PALE_GHOST_TOUCH, 4, 10) {
            let mut gt_items: Vec<(f32, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1 && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 {
                    let s = enemy_threat_score(e) + ((e.body_arm + e.head_arm) as f32) * 0.25 + if e.hp <= 28 { 40.0 } else { 0.0 };
                    gt_items.push((s, fi as i16));
                }
            }
            push_top_targets(&mut alts, &mut gt_items, 2, GHOST_TOUCH_KIND, a.tile, 88, 7);
        }
    }

    // === B. Standard Frontline / Flanker / Ranged / Hybrid Atomic Forks (Kinds 1..19, 32..48, Multi-Target/Multi-Tile!) ===
    // Scan incoming Orc charge / Line Breaker / Beast rush envelope & squad engagement state first so Recover knows `min_foe_d_pre`.
    let overwhelming_mopup = is_overwhelming_endgame_mopup(b, side, &foes[..nf], n_active_foes);
    let mut min_foe_d_pre = 99i32;
    let mut has_orc_charger_threat = false;
    let mut has_beast_rush_threat = false;
    let mut min_charger_d = 99i32;
    let mut has_unacted_melee_2_4 = false;
    for &fi in &foes[..nf] {
        let e = &b.actors[fi];
        let df = b.map.tile_dist(a.tile, e.tile);
        if (n_active_foes == 0 || e.morale != MORALE_FLEEING) && df < min_foe_d_pre {
            min_foe_d_pre = df;
        }
        let e_zoc = zoc_count_at(b, e.tile, e.side);
        let e_pending = e.is_turn_done == 0 || b.round <= 2;
        if !e.is_ranged() && e_zoc == 0 && e_pending && (2..=4).contains(&df) {
            has_unacted_melee_2_4 = true;
        }
        if (e.flags2 & FL2_HAS_CHARGE) != 0 && df <= 8 {
            has_orc_charger_threat = true;
            if e_zoc == 0 && df < min_charger_d { min_charger_d = df; }
        } else if e.is_airborne() && !e.is_ranged() && e.flight.can_dive_on_round(b.round) && df <= 6 {
            has_orc_charger_threat = true;
            if e_zoc == 0 && df < min_charger_d { min_charger_d = df; }
        } else if (e.flags2 & FL2_HAS_LINE_BREAKER) != 0 && df <= 3 {
            // Line Breaker has 1-tile range (4 AP): max 1-turn envelope is 3 hexes, never a 5-hex Orc leap.
            if e_zoc == 0 && df < min_charger_d { min_charger_d = df; }
        }
        if (e.flags & FL_BEAST) != 0 && df <= 6 {
            has_beast_rush_threat = true;
        }
    }
    // 1. Legal Reforged Recover (HARD CONSTRAINT: never after move/skill/Berserk; higher bar inside melee ZoC or strict overwhelming mop-up!)
    // Also suppress far-endgame Recover (`overwhelming_mopup && my_zoc == 0 && min_foe_d_pre >= 3 && fat_rem >= 18`)
    // and gate low-fatigue wide Recover strictly behind `is_unpruned_audit` (never leak into live K=32 root search!).
    let is_unpruned_audit = max_k == usize::MAX;
    let rec_min_frac = if overwhelming_mopup && my_zoc == 0 && a.hp_pct() > 0.45 {
        0.85f32
    } else if my_zoc >= 1 {
        0.65f32
    } else {
        0.45f32
    };
    let mopup_far_chase_no_rec = overwhelming_mopup
        && !all_flee_unreach
        && my_zoc == 0
        && min_foe_d_pre >= 3
        && (a.fat_max - a.fat) >= 18
        && a.hp_pct() > 0.60
        && !(a.rot_rescued_round != 0 && a.rot_rescued_round == b.round);
    if !a.is_uc_deathless() && can_use_recover(&a) {
        let rec_slot = a.find_skill_slot_idx(SSID_RECOVER).map_or(-1, |i| i as i8);
        if !mopup_far_chase_no_rec && (a.fat as f32) >= (a.fat_max as f32) * rec_min_frac {
            push_cand_dedup(&mut alts, CandidateAction::with_slot(2, rec_slot, a.tile, -1, 80 + ((a.fat * 20) / a.fat_max.max(1))));
        } else if is_unpruned_audit && a.fat > 0 {
            push_cand_dedup(&mut alts, CandidateAction::with_slot(2, rec_slot, a.tile, -1, 28));
        }
    }
    let mut engaged_allies_pre = 0i32;
    for j in 0..b.n_actors {
        let al = &b.actors[j];
        if al.alive() && !al.non_combatant() && al.side == side {
            if zoc_count_at(b, al.tile, side) >= 1 {
                engaged_allies_pre += 1;
            }
        }
    }
    let ctx = CandidateContext {
        b,
        uid,
        a,
        side,
        my_zoc,
        foes: &foes[..nf],
        n_active_foes,
        n_ranged_foes,
        has_necro,
        has_active_heavy_melee_foe,
        all_flee_unreach,
        min_foe_d_pre,
        has_orc_charger_threat,
        has_beast_rush_threat,
        min_charger_d,
        has_unacted_melee_2_4,
        engaged_allies_pre,
        is_wide_enum,
        is_unpruned_audit: max_k == usize::MAX,
    };
    if EXISTS && !alts.is_empty() { return alts; }
    let sw_ap_c = control::add_defensive_actions(&ctx, &mut alts);
    if EXISTS && !alts.is_empty() { return alts; }
    control::add_control_actions(&ctx, &mut alts);
    attacks::add_special_attacks(&ctx, &mut alts);
    if EXISTS && !alts.is_empty() { return alts; }
    utility::add_rescues(&ctx, &mut alts);
    if EXISTS && !alts.is_empty() { return alts; }
    // 7. Widened Tactical Wait (`kind = 1`: engaged melee waiting for ally armor-shred/kill/surround, or ranged/thrower/handgonner waiting for sweet-spot/clustering!)
    let mut min_foe_d = 99i32;
    for &fi in &foes[..nf] {
        if n_active_foes == 0 || b.actors[fi].morale != MORALE_FLEEING {
            min_foe_d = min_foe_d.min(b.map.tile_dist(a.tile, b.actors[fi].tile));
        }
    }
    utility::add_wait_and_stances(&ctx, &mut alts, min_foe_d);
    if EXISTS && !alts.is_empty() { return alts; }
    // 8. Multi-Target Primary Focus-Fire Competition (Top-3 melee / Top-4 ranged with guaranteed 2H & ranged HVT seats!)
    let pri = AttackProfile::primary_of(&a);
    let arm_breaker_c = is_armor_breaker_melee(&a);
    let has_ranged_shot_now = attacks::add_weapon_attacks(&ctx, &mut alts, pri, arm_breaker_c);
    if EXISTS && !alts.is_empty() { return alts; }
    support::add_support_and_items(&ctx, &mut alts);
    support::add_uc_actions(&ctx, &mut alts);
    if EXISTS && !alts.is_empty() { return alts; }
    let flank_strikes = movement::add_movement_actions(
        &ctx, &mut alts, pri, arm_breaker_c, has_ranged_shot_now, sw_ap_c, min_foe_d,
    );
    sparse_defense(&ctx, &mut alts);
    for c in flank_strikes { push_cand_dedup(&mut alts, c); }
    finish_candidates::<EXISTS>(out, alts, max_k)
}

/// Gen 79 Phase 2: Generate authentic offensive / lethal / CC counter-actions for an Enemy HVT Min node!
/// Excludes passive player-only maneuvers (`Wait`, `Recover`, `Shieldwall`, `Move Cover`) so Min nodes
/// strictly model real burst-kill / CC / caster traps (Champions, Unholds, Necromancers, 2H Elites).
pub fn generate_enemy_min_cands_rs(b: &FlatBattleState, uid: usize, max_cands: usize) -> Vec<CandidateAction> {
    let lim = max_cands.clamp(1, 12);
    let raw = generate_candidates_rs(b, uid, lim.max(8));
    let mut out = Vec::with_capacity(lim);
    for c in raw {
        let staging = c.kind == MOVE_ENGAGE_KIND && c.target_uid < 0
            && (b.actors[uid].is_solo_flyer() || super::frontier_skills::position::role(&b.actors[uid]));
        let keep = staging || (c.kind == QH_SWAP_KIND && c.dest_tile == QH_SUB_LANCE) || matches!(
            c.kind,
            RIDER_FIRST..=RIDER_LAST | FISTS_KIND | INCANTATION_KIND | FLYER_ATTACK_KIND | FRONTIER_KIND | FOOT_CHARGE_KIND | WARCRY_KIND | AOE_THRESH_KIND | PASSING_STEP_KIND | 14 | 0 | 4 | 6 | 7 | 8 | 9 | 10 | 11 | 13 | 17 | 25 | 26 | 27 | 28 | 32 | 33 | 34 | 36 | 37
                | 38 | 39 | 40 | 41 | 42 | 44 | 49 | 50 | 51 | 52 | 53 | 54 | 62 | 63 | 64 | 70
                | GRANT_NIGHT_VISION_KIND | PALE_CORPSE_SHOT_KIND | PALE_SOUL_STRIKE_KIND | PALE_SOUL_CHAIN_KIND | PALE_SOUL_BIND_KIND | DEVASTATING_SWEEP_KIND
                | UC_BLOOD_FLIGHT_KIND | UC_NECROSAVANT_BITE_KIND | UC_WAVE_OF_TERROR_KIND
        );
        if keep {
            out.push(c);
            if out.len() >= lim {
                break;
            }
        }
    }
    // Inject authentic Enemy Monster adversarial Min-node counter-play (Unhold Fling Back, Hexe Hex/Charm,
    // Nachzehrer Feast/Swallow, Serpent Hook, Schrat Grow Shield, Lindwurm Tail Slam)!
    if uid < b.n_actors && out.len() < lim {
        let a = b.actors[uid];
        if a.alive() && (a.skills & SK_FLING_BACK) != 0 && !a.is_rooted() && a.ap >= 4
            && a.can_afford_skill_fat(a.active_skill_fat_cost(20))
        {
            for fi in 0..b.n_actors {
                let e = &b.actors[fi];
                if e.alive() && !e.non_combatant() && e.side != a.side
                    && b.map.tile_dist(a.tile, e.tile) == 1
                    && (e.flags & FL_IMM_KB) == 0 && !e.is_rooted() && (e.effects & EFF_INDOMITABLE) == 0
                    && find_fling_dest(b, a.tile, e.tile) >= 0
                {
                    push_cand_dedup(&mut out, CandidateAction { kind: 36, slot_idx: -1, dest_tile: a.tile, target_uid: fi as i16, prio_q: 98 });
                    if out.len() >= lim { break; }
                }
            }
        }
        if a.alive() && (a.tac_abil_mask & TAC_MON_GROW_SHIELD) != 0 && !a.has_shield() && a.ap >= 5 && out.len() < lim {
            push_cand_dedup(&mut out, CandidateAction { kind: MON_GROW_SHIELD_KIND, slot_idx: -1, dest_tile: a.tile, target_uid: -1, prio_q: 98 });
        }
        if a.alive() && (a.tac_abil_mask & TAC_MON_HEX) != 0 && (a.effects & EFF_HEX_MASTER) == 0 && a.ap >= 4 && out.len() < lim {
            for fi in 0..b.n_actors {
                let e = &b.actors[fi];
                if e.alive() && !e.non_combatant() && e.side != a.side && (1..=8).contains(&b.map.tile_dist(a.tile, e.tile)) {
                    push_cand_dedup(&mut out, CandidateAction { kind: MON_HEX_KIND, slot_idx: -1, dest_tile: a.tile, target_uid: fi as i16, prio_q: 97 });
                    if out.len() >= lim { break; }
                }
            }
        }
        if a.alive() && (a.tac_abil_mask & TAC_MON_CHARM) != 0 && a.ap >= 5 && out.len() < lim {
            for fi in 0..b.n_actors {
                let e = &b.actors[fi];
                if e.alive() && !e.non_combatant() && e.side != a.side && !e.is_undead() && (e.effects & EFF_CHARMED) == 0 && (1..=7).contains(&b.map.tile_dist(a.tile, e.tile)) {
                    push_cand_dedup(&mut out, CandidateAction { kind: MON_CHARM_KIND, slot_idx: -1, dest_tile: a.tile, target_uid: fi as i16, prio_q: 97 });
                    if out.len() >= lim { break; }
                }
            }
        }
        if a.alive() && (a.tac_abil_mask & TAC_MON_SWALLOW) != 0 && a.nach_tier >= 3 && a.swallowed_uid < 0 && out.len() < lim {
            let (sw_ap_m, _) = a.slot_ap_fat(SSID_SWALLOW_WHOLE, 9, 25);
            if a.ap >= sw_ap_m {
                for fi in 0..b.n_actors {
                    let e = &b.actors[fi];
                    if e.alive() && !e.non_combatant() && e.side != a.side
                        && (a.side != 1 || (e.effects2 & EFF2_NON_PLAYER_CTRL) == 0)
                        && b.map.tile_dist(a.tile, e.tile) == 1
                        && !e.is_rooted() && e.base_reach < 9 && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                    {
                        push_cand_dedup(&mut out, CandidateAction { kind: MON_SWALLOW_KIND, slot_idx: -1, dest_tile: a.tile, target_uid: fi as i16, prio_q: 98 });
                        if out.len() >= lim { break; }
                    }
                }
            }
        }
        if a.alive() && (a.tac_abil_mask & TAC_MON_FEAST) != 0 && a.ap >= 4 && out.len() < lim {
            if a.tile >= 0 && (b.corpse_tile[a.tile as usize] & CORPSE_PRESENT) != 0 {
                push_cand_dedup(&mut out, CandidateAction { kind: MON_FEAST_KIND, slot_idx: -1, dest_tile: a.tile, target_uid: -1, prio_q: 97 });
            }
        }
        if a.alive() && (a.tac_abil_mask & TAC_MON_SERPENT_HOOK) != 0 && !a.is_rooted() && a.ap >= 6 && out.len() < lim {
            let (sh_rmin_m, sh_rmax_m) = a.slot_range(SSID_SERPENT_HOOK, 1, 3);
            for fi in 0..b.n_actors {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if e.alive() && !e.non_combatant() && e.side != a.side && d >= sh_rmin_m && d <= sh_rmax_m
                    && !e.resists_pull() && !e.is_rooted() && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                {
                    push_cand_dedup(&mut out, CandidateAction { kind: MON_SERPENT_HOOK_KIND, slot_idx: -1, dest_tile: a.tile, target_uid: fi as i16, prio_q: 96 });
                    if out.len() >= lim { break; }
                }
            }
        }
        if a.alive() && (a.tac_abil_mask & TAC_MON_TAIL_SLAM_ANY) != 0 && a.ap >= 4 && out.len() < lim {
            if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_BIG) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM_BIG) {
                let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM_BIG, 4, 25);
                if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                    let mut n_ring_m = 0usize;
                    for dir in 0..6 {
                        let nb = b.map.neighbors[a.tile as usize][dir];
                        if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                            let u = b.occ_actor[nb as usize] as usize;
                            if b.actors[u].alive() && b.actors[u].side != a.side && (b.actors[u].effects2 & EFF2_LINDWURM_FLAG) == 0 {
                                n_ring_m += 1;
                            }
                        }
                    }
                    if n_ring_m >= 2 {
                        push_cand_dedup(&mut out, CandidateAction { kind: MON_TAIL_SLAM_KIND, slot_idx: -1, dest_tile: a.tile, target_uid: TAIL_SUB_BIG, prio_q: 97 });
                    }
                }
            }
            if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_SPLIT) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM_SPLIT) && out.len() < lim {
                let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM_SPLIT, 4, 25);
                if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                    for dir in 0..6 {
                        let aim = b.map.neighbors[a.tile as usize][dir];
                        if aim < 0 { continue; }
                        let (ln, nl) = aoe_split_tiles(&b.map, a.tile, aim);
                        if eval_aoe_tiles(b, a.side, &ln[..nl]).0 >= 2 {
                            push_cand_dedup(&mut out, CandidateAction { kind: MON_TAIL_SLAM_KIND, slot_idx: -1, dest_tile: aim, target_uid: TAIL_SUB_SPLIT, prio_q: 97 });
                            if out.len() >= lim { break; }
                        }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_MON_TAIL_SLAM) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM) && out.len() < lim {
                let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM, 4, 20);
                if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                    for dir in 0..6 {
                        let aim = b.map.neighbors[a.tile as usize][dir];
                        if aim < 0 { continue; }
                        let (arc, na) = aoe_swing_tiles(&b.map, a.tile, aim);
                        if eval_aoe_tiles(b, a.side, &arc[..na]).0 >= 2 {
                            push_cand_dedup(&mut out, CandidateAction { kind: MON_TAIL_SLAM_KIND, slot_idx: -1, dest_tile: aim, target_uid: TAIL_SUB_STD, prio_q: 97 });
                            if out.len() >= lim { break; }
                        }
                    }
                }
            }
        }
        // Single-bitmask gate so non-Crusader units incur zero extra overhead (<15% EBC2 hot-path budget)
        if a.alive() && (a.tac_abil_mask & TAC_CRUS_ANY) != 0 && out.len() < lim {
            if (a.tac_abil_mask & TAC_CRUS_SANCTIFY) != 0
                && a.crus_sanctify_cd == 0
                && !a.is_live_slot_root_unusable(SSID_CRUS_SANCTIFY)
            {
                let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_SANCTIFY, 5, 22);
                let (rmin, rmax) = a.slot_range(SSID_CRUS_SANCTIFY, 2, 6);
                if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                    for fi in 0..b.n_actors {
                        let e = &b.actors[fi];
                        if e.alive() && !e.non_combatant() && e.side != a.side
                            && (rmin..=rmax).contains(&b.map.tile_dist(a.tile, e.tile))
                            && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                        {
                            push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, slot_idx: -1, dest_tile: CRUS_SUB_SANCTIFY, target_uid: fi as i16, prio_q: 97 });
                            if out.len() >= lim { break; }
                        }
                    }
                    if out.len() < lim {
                        for t in 0..b.map.n_tiles {
                            if b.occ_actor[t] >= 0 || !b.can_sanctify_corpse_tile(t) { continue; }
                            let ct = t as i16;
                            if (rmin..=rmax).contains(&b.map.tile_dist(a.tile, ct))
                                && (b.map.levels[a.tile as usize] - b.map.levels[t]).abs() <= 4
                            {
                                push_cand_dedup(&mut out, CandidateAction {
                                    kind: MON_CRUSADER_KIND,
                                    slot_idx: -1,
                                    dest_tile: CRUS_SUB_SANCTIFY,
                                    target_uid: crate::policy::crusader::encode_sanctify_corpse_target(ct),
                                    prio_q: 94,
                                });
                                if out.len() >= lim { break; }
                            }
                        }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_INDICTMENT) != 0
                && a.crus_indict_uses > 0
                && a.crus_indict_last_round != b.round as i16
                && (!a.is_crusader_indict_xbow() || a.hp > 4)
                && ((a.crus_indict_last_round >= 0 && a.crus_indict_last_round != b.round as i16)
                    || !a.is_live_slot_root_unusable(SSID_CRUS_INDICTMENT))
                && out.len() < lim
            {
                let def_fat = if a.is_crusader_indict_xbow() { 20 } else { 8 };
                let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_INDICTMENT, 0, def_fat);
                let (rmin, rmax) = a.slot_range(SSID_CRUS_INDICTMENT, 1, 8);
                if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                    for fi in 0..b.n_actors {
                        let e = &b.actors[fi];
                        if e.alive() && !e.non_combatant() && e.side != a.side
                            && (rmin..=rmax).contains(&b.map.tile_dist(a.tile, e.tile))
                            && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                        {
                            let pq = if e.crus_indicted_turns == 0 && (e.effects & EFF_CRUS_INDICTED) == 0 { 96 } else { 88 };
                            push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, slot_idx: -1, dest_tile: CRUS_SUB_INDICTMENT, target_uid: fi as i16, prio_q: pq });
                            if out.len() >= lim { break; }
                        }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_HOLY_SMITE) != 0
                && a.disarm_turns == 0
                && a.can_use_holy_smite_wrath()
                && (a.holy_wrath_known || !a.is_live_slot_root_unusable(SSID_CRUS_HOLY_SMITE))
                && out.len() < lim
            {
                let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_HOLY_SMITE, 4, 18);
                let (rmin, rmax) = a.slot_range(SSID_CRUS_HOLY_SMITE, 1, 1);
                if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                    for fi in 0..b.n_actors {
                        let e = &b.actors[fi];
                        if e.alive() && !e.non_combatant() && e.side != a.side
                            && (rmin..=rmax).contains(&b.map.tile_dist(a.tile, e.tile))
                            && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                        {
                            push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, slot_idx: -1, dest_tile: CRUS_SUB_HOLY_SMITE, target_uid: fi as i16, prio_q: 96 });
                            if out.len() >= lim { break; }
                        }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_MERCY) != 0
                && a.crus_mercy_cd == 0
                && !a.is_live_slot_root_unusable(SSID_CRUS_MERCY)
                && out.len() < lim
            {
                let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_MERCY, 4, 18);
                let (rmin, rmax) = a.slot_range(SSID_CRUS_MERCY, 1, 2);
                if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                    for fi in 0..b.n_actors {
                        let e = &b.actors[fi];
                        if e.alive() && !e.non_combatant() && e.side != a.side
                            && e.is_crusader_undead_target()
                            && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, e.tile))
                            && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                        {
                            push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, slot_idx: -1, dest_tile: CRUS_SUB_MERCY, target_uid: fi as i16, prio_q: 98 });
                            if out.len() >= lim { break; }
                        }
                    }
                    if out.len() < lim {
                        for ai in 0..b.n_actors {
                            if ai == uid { continue; }
                            let al = &b.actors[ai];
                            if al.alive() && !al.non_combatant() && al.side == a.side
                                && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                                && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                                && (crate::policy::crusader::has_crusader_mercy_debuff(al) || al.crus_light_shield_turns == 0)
                            {
                                let pq = if crate::policy::crusader::has_crusader_mercy_debuff(al) { 97 } else { 91 };
                                push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, slot_idx: -1, dest_tile: CRUS_SUB_MERCY, target_uid: ai as i16, prio_q: pq });
                                if out.len() >= lim { break; }
                            }
                        }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_REDEMPTION) != 0
                && a.crus_redemption_cd == 0
                && a.crus_redemption_uses > 0
                && !a.is_live_slot_root_unusable(SSID_CRUS_REDEMPTION)
                && out.len() < lim
            {
                let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_REDEMPTION, 5, 25);
                let (rmin, rmax) = a.slot_range(SSID_CRUS_REDEMPTION, 1, 5);
                if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                    for ai in 0..b.n_actors {
                        let al = &b.actors[ai];
                        if ai != uid && al.alive() && al.side == a.side && al.hp_max > 0
                            && (al.hp as i32) * 100 < (al.hp_max as i32) * 65
                            && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                            && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                        {
                            push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, slot_idx: -1, dest_tile: CRUS_SUB_REDEMPTION, target_uid: ai as i16, prio_q: 95 });
                            if out.len() >= lim { break; }
                        }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_CLEANSE) != 0
                && a.crus_cleanse_cd == 0
                && !a.is_live_slot_root_unusable(SSID_CRUS_CLEANSE)
                && out.len() < lim
            {
                let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_CLEANSE, 4, 14);
                let (rmin, rmax) = a.slot_range(SSID_CRUS_CLEANSE, 1, 1);
                if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                    let self_dirty = crate::policy::crusader::has_crusader_cleanse_ally_debuff(&a);
                    for ai in 0..b.n_actors {
                        if ai == uid { continue; }
                        let al = &b.actors[ai];
                        if al.alive() && al.side == a.side
                            && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                            && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                            && (self_dirty || crate::policy::crusader::has_crusader_cleanse_ally_debuff(al))
                        {
                            push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, slot_idx: -1, dest_tile: CRUS_SUB_CLEANSE, target_uid: ai as i16, prio_q: 96 });
                            if out.len() >= lim { break; }
                        }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_INSPIRATION) != 0
                && a.crus_inspiration_uses > 0
                && !a.is_live_slot_root_unusable(SSID_CRUS_INSPIRATION)
                && out.len() < lim
            {
                let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_INSPIRATION, 4, 20);
                let (rmin, rmax) = a.slot_range(SSID_CRUS_INSPIRATION, 1, 2);
                if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                    for ai in 0..b.n_actors {
                        let al = &b.actors[ai];
                        if ai != uid && al.alive() && !al.non_combatant() && al.side == a.side
                            && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                            && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                        {
                            push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, slot_idx: -1, dest_tile: CRUS_SUB_INSPIRATION, target_uid: ai as i16, prio_q: 94 });
                            if out.len() >= lim { break; }
                        }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_BLESSING) != 0
                && a.crus_blessing_cd == 0
                && !a.is_live_slot_root_unusable(SSID_CRUS_BLESSING)
                && out.len() < lim
            {
                let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_BLESSING, 4, 18);
                let (rmin, rmax) = a.slot_range(SSID_CRUS_BLESSING, 1, 5);
                let my_msk = if a.is_crusader_high_priest() { 20i16 } else { 15i16 };
                if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                    for ai in 0..b.n_actors {
                        if ai == uid { continue; }
                        let al = &b.actors[ai];
                        if al.alive() && !al.non_combatant() && al.side == a.side
                            && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                            && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                            && (al.crus_blessed_turns == 0
                                || al.effective_blessed_msk() < my_msk
                                || crate::policy::crusader::has_crusader_blessing_debuff(al))
                        {
                            push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, slot_idx: -1, dest_tile: CRUS_SUB_BLESSING, target_uid: ai as i16, prio_q: 93 });
                            if out.len() >= lim { break; }
                        }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_FLAGELLATE) != 0
                && a.crus_flagellate_cd == 0
                && a.hp > 15
                && !a.is_live_slot_root_unusable(SSID_CRUS_FLAGELLATE)
                && out.len() < lim
            {
                let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_FLAGELLATE, 2, 0);
                if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                    push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, slot_idx: -1, dest_tile: CRUS_SUB_FLAGELLATE, target_uid: -1, prio_q: 92 });
                }
            }
        }
        if a.alive() && (a.tac_abil_mask & TAC_MARROW_PASTE) != 0 && !a.is_live_slot_root_unusable(SSID_MARROW_PASTE) && out.len() < lim {
            let (mp_ap, mp_fat) = a.slot_ap_fat(
                SSID_MARROW_PASTE,
                if a.is_pale_necro_handler() { 3 } else { 4 },
                10,
            );
            if a.ap >= mp_ap && a.can_afford_skill_fat(mp_fat) {
                for dir in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][dir];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let au = b.occ_actor[nb as usize] as usize;
                        if b.actors[au].alive() && b.actors[au].side == a.side && b.actors[au].can_receive_marrow_paste() {
                            push_cand_dedup(&mut out, CandidateAction { kind: ALLY_RESCUE_KIND, slot_idx: -1, dest_tile: RESC_SUB_MARROW_PASTE, target_uid: au as i16, prio_q: 94 });
                            break;
                        }
                    }
                }
            }
        }
    }
    if uid < b.n_actors && !b.is_mirror && b.has_own_ai(uid) {
        let a = &b.actors[uid];
        out.retain(|c| {
            let t = c.target_uid as usize;
            if t >= b.n_actors || b.actors[t].side == a.side || !b.actors[t].alive_on_map() {
                return true;
            }
            let from = if c.dest_tile >= 0 && c.dest_tile != b.actors[t].tile { c.dest_tile } else { a.tile };
            b.tracks_foe(uid, t) && b.can_pinpoint(uid, from, t)
        });
    }
    if out.is_empty() {
        let rt = if uid < b.n_actors { b.actors[uid].tile } else { 0 };
        out.push(CandidateAction { kind: 0, slot_idx: -1, dest_tile: rt, target_uid: -1, prio_q: 100 });
    }
    out
}
