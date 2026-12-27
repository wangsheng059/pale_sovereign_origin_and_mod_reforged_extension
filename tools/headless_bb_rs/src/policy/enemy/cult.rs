//! The cultists of `mod_cultists` and the monks of `mod_reforged_rogues`.

use super::moves;
use super::strike::{hurt, target_value};
use crate::combat::{
    apply_direct_hp_damage,
    check_mental, check_morale_dir, execute_attack, execute_attack_report_hit, fists_daze, fists_fat_cost, kicks_again, move_actor, on_actor_killed, on_non_free_skill_executed, spawn_enemy, AttackProfile,
};
use crate::hex::{compute_reachable, has_los, zoc_count_at};
use crate::policy::{can_be_moved, find_knockback_dest, shove_and_follow};
use crate::policy::enemy::humans::{attack_scores, wins_draw};
use crate::state::*;

/// `ai_dark_chant`: 20 points for each point of worth, against 130 for a good blow.
const CHANT: f32 = 20.0;
const BLOW: f32 = 130.0;
/// `ai_engage_melee` of a priest, as recorded: he is only half as eager.
const ADVANCE: f32 = 65.0;
/// `TargetAttractionMult` of a `Cultist_Sacrifice`. Nobody else is that dull a target.
const SACRIFICE_LURE: f32 = 0.15;
/// Fanatics who answer the high priest, less one for each of up to two ritual sites the company has cleansed.
const CALLED: usize = 4;
/// `HealResolveCoeff` of `actives.bp_aug.laying_on_hands`.
const HEAL_PER_RESOLVE: f32 = 0.2;
/// `Score.RRHeal`, and what a kick or a walk is worth beside it, as recorded.
const HEAL: f32 = 1500.0;
const OTHERWISE: f32 = 240.0;

#[inline]
fn is_sacrifice_victim(a: &FlatActor) -> bool {
    (a.flags & (FL_BEAST | FL_SUMMON)) == 0 && (a.beast.cult_kind == 8 || a.tgt_attr <= SACRIFICE_LURE)
}

fn effective_cult_kind(a: &FlatActor) -> u8 {
    if a.beast.cult_kind != 0 {
        return a.beast.cult_kind;
    }
    if a.beast.enlightened {
        return 0;
    }
    if is_sacrifice_victim(a) {
        return 8;
    }
    if a.has_skill_slot(SSID_SACRIFICE) {
        return if a.has_skill_slot(SSID_SUMMON_CULT) {
            4
        } else if (a.perks & PERK_NINE_LIVES) != 0 {
            3
        } else if (a.perks & PERK_FEARSOME) != 0 {
            2
        } else {
            1
        };
    }
    if a.side == 1
        && !a.is_undead()
        && !a.is_ranged()
        && !a.has_skill_slot(SSID_CATCH)
        && (a.perks & (PERK_NIMBLE | PERK_DUELIST)) != (PERK_NIMBLE | PERK_DUELIST)
    {
        if (a.flags & FL_HAS_POLEARM_WEP) != 0 || a.pri_max_r == 2 {
            7
        } else if a.xp_val >= 200 || a.body_arm_max >= 95 {
            6
        } else {
            5
        }
    } else {
        0
    }
}

pub(super) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    if is_sacrifice_victim(&b.actors[uid]) && b.has_own_ai(uid) && !b.is_mirror {
        return Some(keep_to_priest(b, uid));
    }
    // Index only supported actions. Lower bits visit sacrifices first, then
    // the remaining slots in their original order, with no allocation or sort.
    const { assert!(MAX_SKILL_SLOTS <= 32) };
    let a = &b.actors[uid];
    let mut actions = 0u64;
    for (i, skill) in a.skill_slots[..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS)].iter().enumerate() {
        if cult_action(a, skill.ssid).is_some() {
            actions |= 1u64 << (i + if skill.ssid == SSID_SACRIFICE { 0 } else { 32 });
        }
    }
    if actions == 0 {
        return None;
    }
    while actions != 0 {
        let slot = actions.trailing_zeros() as usize % 32;
        actions &= actions - 1;
        let a = &b.actors[uid];
        let Some(act) = cult_action(a, a.skill_slots[slot].ssid) else { continue };
        let (ap, fat) = a.slot_ap_fat_by_idx(slot);
        if a.ap >= ap && a.can_afford_skill_fat(fat) && !a.is_live_slot_idx_root_unusable(slot) && act(b, uid, slot) {
            return Some(1);
        }
    }
    support(b, uid)
}

type CultAction = fn(&mut FlatBattleState, usize, usize) -> bool;

fn cult_action(a: &FlatActor, ssid: u8) -> Option<CultAction> {
    Some(match ssid {
        SSID_SUMMON_CULT => reinforce,
        SSID_SACRIFICE => sacrifice,
        SSID_RATTLE => rattle,
        SSID_CATCH => catch,
        SSID_DARK_CHANT => chant,
        SSID_LAY_HANDS => lay_hands,
        SSID_MONK_KICK => kick,
        SSID_SECONDARY_ATTACK if a.talents.has(Talent::HeavyStone) => heavy_stone,
        _ => return None,
    })
}

fn pay(b: &mut FlatBattleState, uid: usize, slot: usize) {
    let (ap, fat) = b.actors[uid].slot_ap_fat_by_idx(slot);
    let a = &mut b.actors[uid];
    a.ap -= ap;
    a.spend_skill_fat(fat);
    a.used_skill = 1;
    on_non_free_skill_executed(b, uid, ap, false, false, false, false, false);
}

fn is_free(b: &FlatBattleState, uid: usize) -> bool {
    zoc_count_at(b, b.actors[uid].tile, b.actors[uid].side) == 0
}

fn others(b: &FlatBattleState, uid: usize, friends: bool) -> impl Iterator<Item = usize> + '_ {
    let side = b.actors[uid].side;
    (0..b.n_actors).filter(move |&i| i != uid && (b.actors[i].side == side) == friends && b.actors[i].alive_on_map())
}

/// `ai_glue_to_prophet`, all that a man to be sacrificed does: he follows the most attractive of his side and stays by them.
fn keep_to_priest(b: &mut FlatBattleState, uid: usize) -> u8 {
    let a = &b.actors[uid];
    if a.is_rooted() || a.morale == MORALE_FLEEING || !is_free(b, uid) {
        return 0;
    }
    let here = a.tile;
    let leads = |&o: &usize| b.actors[o].tgt_attr > 1.0 && b.actors[o].morale != MORALE_FLEEING;
    let gap = |t: i16, o: usize| b.map.tile_dist(t, b.actors[o].tile);
    let Some(priest) = others(b, uid, true).filter(leads).min_by_key(|&o| gap(here, o)) else { return 0 };
    let p = &b.actors[priest];
    if p.is_turn_done == 0 && p.ap >= 4 && !p.is_stunned() && !p.is_rooted() && a.wait_spent == 0 {
        return 2;
    }
    let grid = compute_reachable(b, uid, a.ap);
    let best = grid.reachable[..grid.n_reach].iter().copied().min_by_key(|&t| (gap(t, priest), grid.best_ap[t as usize]));
    match best.filter(|&t| gap(t, priest) < gap(here, priest)) {
        Some(t) => u8::from(move_actor(b, uid, t, grid.best_ap[t as usize], grid.best_fat[t as usize], grid.best_steps[t as usize])),
        None => 0,
    }
}

/// `ai_move_into_support_range`: a priest who chants looks for the tile, four steps away at most, from which he reaches the
/// most of his own and of the enemies who can be frightened, out of the reach of their weapons.
fn support(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    const REACH: i32 = 4;
    /// `SkillCost`: what he saves for the chant.
    const SAVED: (i16, i16) = (5, 25);
    const IN_REACH: i32 = 6;
    const DANGER: i32 = 20;
    let a = &b.actors[uid];
    if !a.has_skill_slot(SSID_DARK_CHANT) || a.ap < 2 || a.is_rooted() || a.morale == MORALE_FLEEING || !is_free(b, uid) {
        return None;
    }
    let grid = compute_reachable(b, uid, a.ap);
    let worth = |t: i16| {
        let after = a.ap - if t == a.tile { 0 } else { grid.best_ap[t as usize] };
        let mut sum = 0;
        for o in others(b, uid, true).filter(|&o| b.actors[o].faction == a.faction && b.actors[o].tgt_attr >= 0.5 && b.actors[o].morale != MORALE_IGNORE) {
            let near = 5 - b.map.tile_dist(t, b.actors[o].tile);
            sum += if near >= 0 { IN_REACH } else { 0 };
            sum += if after >= SAVED.0 && b.actors[o].morale < MORALE_CONFIDENT { near.max(0) } else { 0 };
        }
        for o in others(b, uid, false) {
            let (e, d) = (&b.actors[o], b.map.tile_dist(t, b.actors[o].tile));
            sum -= if d == 1 || d == 2 && !e.is_ranged() && e.pri_max_r == 2 { DANGER } else { 0 };
            if after >= SAVED.0 && e.morale != MORALE_IGNORE && e.morale != MORALE_FLEEING && b.actor_effective_bravery(o) < 80.0 {
                sum += (7 - d).max(0);
            }
        }
        sum
    };
    let room = a.fat_max - a.fat - SAVED.1;
    let goals = grid.reachable[..grid.n_reach].iter().copied()
        .filter(|&t| t != a.tile && b.map.tile_dist(a.tile, t) <= REACH && grid.best_fat[t as usize] <= room && zoc_count_at(b, t, a.side) == 0);
    // His own tile is the last of the list: as good a place elsewhere is as likely to be taken.
    let places: Vec<(i32, i16)> = goals.chain([a.tile]).map(|t| (worth(t), t)).collect();
    let score = places.iter().map(|p| p.0).max()?;
    let best: Vec<i16> = places.iter().filter(|p| p.0 == score).map(|p| p.1).collect();
    let goal = best[(b.rng.next_f32() * best.len() as f32) as usize % best.len()];
    if score <= 0 || goal == a.tile {
        return None;
    }
    let (blows, _) = if engages(b, uid) { attack_scores(b, uid).unwrap_or_default() } else { (0.0, 0.0) };
    if !wins_draw(b, score as f32, if blows > 0.0 { blows } else { ADVANCE }) {
        return None;
    }
    if b.actors[uid].tiles_moved == 0 && moves::can_wait(b, uid) && !joined(b, uid) {
        return Some(2);
    }
    let t = goal as usize;
    move_actor(b, uid, goal, grid.best_ap[t], grid.best_fat[t], grid.best_steps[t]).then_some(1)
}

/// Whether somebody is within the priest's own reach.
fn engages(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    others(b, uid, false).any(|o| b.map.tile_dist(a.tile, b.actors[o].tile) <= i32::from(a.pri_max_r.max(1)))
}

/// `strategy.getStats().IsEngaged`: the lines have met.
fn joined(b: &FlatBattleState, uid: usize) -> bool {
    let side = b.actors[uid].side;
    b.actors[..b.n_actors].iter().any(|o| o.side == side && o.alive_on_map() && zoc_count_at(b, o.tile, side) > 0)
}

/// `ai_attack_heavy_sling`: the heavy stone or the plain one, whichever does more to the best target of either.
fn heavy_stone(b: &mut FlatBattleState, uid: usize, slot: usize) -> bool {
    let a = &b.actors[uid];
    let Some(heavy) = AttackProfile::secondary_slot_of(a, slot as i16).filter(|p| p.dazes) else { return false };
    // Stones lie about everywhere: a sling reports no ammunition and needs none.
    if a.disarm_turns != 0 || !is_free(b, uid) {
        return false;
    }
    if moves::shift(b, uid) {
        return true;
    }
    let a = &b.actors[uid];
    let (here, plain) = (a.tile, AttackProfile::primary_of(a));
    let best = |p: &AttackProfile| {
        let reached = |&o: &usize| {
            let there = b.actors[o].tile;
            (p.min_r.max(1)..=p.max_r).contains(&b.map.tile_dist(here, there)) && !b.actors[o].non_combatant() && has_los(&b.map, here, there)
        };
        let values = others(b, uid, false).filter(reached).map(|o| (o, target_value(b, o, &hurt(b, uid, o, p))));
        values.max_by(|x, y| x.1.total_cmp(&y.1))
    };
    let Some((target, value)) = best(&heavy) else { return false };
    let rival = if plain.is_ranged { best(&plain).map_or(0.0, |x| x.1) } else { 0.0 };
    value > rival && execute_attack(b, uid, target, &heavy)
}

/// `actives.catch_enemy`: the catcher holds a man two tiles away until he is hurt or one of them moves.
fn catch(b: &mut FlatBattleState, uid: usize, slot: usize) -> bool {
    if b.actors[uid].beast.holds >= 0 || !is_free(b, uid) {
        return false;
    }
    let here = b.actors[uid].tile;
    let plain = AttackProfile::primary_of(&b.actors[uid]);
    let may = |o: usize| {
        let t = &b.actors[o];
        b.map.tile_dist(here, t.tile) == 2 && !t.is_rooted() && t.flags & FL_IMM_ROOT == 0 && !t.non_combatant()
    };
    let worth = |o: usize| hurt(b, uid, o, &plain).dealt() * b.actors[o].effective_tgt_attr();
    let Some(man) = others(b, uid, false).filter(|&o| may(o)).max_by(|&x, &y| worth(x).total_cmp(&worth(y))) else { return false };
    pay(b, uid, slot);
    b.actors[uid].beast.holds = man as i8;
    b.actors[man].effects |= EFF_ROOTED;
    true
}

/// `actives.rattle`: a blow at the man held, which dazes him.
fn rattle(b: &mut FlatBattleState, uid: usize, slot: usize) -> bool {
    let Ok(man) = usize::try_from(b.actors[uid].beast.holds) else { return false };
    if !b.actors[man].alive_on_map() || b.map.tile_dist(b.actors[uid].tile, b.actors[man].tile) != 2 || !is_free(b, uid) {
        return false;
    }
    let a = &b.actors[uid];
    let mut p = AttackProfile::from_secondary_slot(a, a.skill_slots[slot], a.slot_dmg_meta[slot], Some(slot));
    (p.min_r, p.max_r) = (2, 2);
    p.hit_bonus = p.hit_bonus.max(10);
    p.dir_mult = 0.4;
    let (struck, hit) = execute_attack_report_hit(b, uid, man, &p);
    if hit && b.actors[man].alive() {
        b.daze(man, 2);
    }
    struck
}

/// `actives.mod_dark_chant`: heart for the cultists within five tiles, dread for their enemies.
fn chant(b: &mut FlatBattleState, uid: usize, slot: usize) -> bool {
    let a = &b.actors[uid];
    if a.beast.chant_round == round_mark(b.round) || !is_free(b, uid) {
        return false;
    }
    let (here, faction) = (a.tile, a.faction);
    let distance = |b: &FlatBattleState, o: usize| b.map.tile_dist(here, b.actors[o].tile);
    let mut worth = 0;
    for o in others(b, uid, true).filter(|&o| b.actors[o].faction == faction && (0..MORALE_CONFIDENT).contains(&b.actors[o].morale)) {
        worth += (5 - distance(b, o)).max(0);
    }
    for o in others(b, uid, false).filter(|&o| b.actors[o].morale != MORALE_IGNORE && b.actors[o].morale != MORALE_FLEEING) {
        worth += if b.actor_effective_bravery(o) < 80.0 { (7 - distance(b, o)).max(0) } else { 0 };
        worth -= if distance(b, o) <= 2 && i32::from(b.actors[o].pri_max_r) == distance(b, o) && !b.actors[o].is_ranged() { 20 } else { 0 };
    }
    let score = CHANT * worth as f32;
    let (blows, _) = if engages(b, uid) { attack_scores(b, uid).unwrap_or_default() } else { (0.0, 0.0) };
    if score <= 0.0 || !wins_draw(b, score, if blows > 0.0 { blows } else { BLOW }) {
        return false;
    }
    pay(b, uid, slot);
    b.actors[uid].beast.chant_round = round_mark(b.round);
    let resolve = b.actor_effective_bravery(uid);
    for o in 0..b.n_actors {
        if o == uid || !b.actors[o].alive_on_map() || distance(b, o) > 5 {
            continue;
        }
        if b.actors[o].side != b.actors[uid].side {
            check_mental(b, o, -1, -((resolve * 0.1).round() as i32 + distance(b, o)));
        } else if b.actors[o].faction == faction {
            let flees = b.actors[o].morale == MORALE_FLEEING;
            let (up, ease) = if flees { (MORALE_WAVERING - MORALE_FLEEING, 0) } else { (1, 10 * distance(b, o)) };
            check_morale_dir(b, o, up, (resolve * 0.4) as i32 - ease);
        }
    }
    true
}

/// Rounds as the small numbers a unit keeps; 0 means never.
fn round_mark(round: u16) -> u8 {
    round.clamp(1, 255) as u8
}

/// `actives.sacrifice_ally`: one of their own dies next to the priest. It drives the others on, blinds the enemy,
/// and enlightens a chosen cultist (`effects.sacrificed_effect_enlightened`).
fn sacrifice(b: &mut FlatBattleState, uid: usize, slot: usize) -> bool {
    if !b.actors[uid].is_ready(b.round) || !is_free(b, uid) {
        return false;
    }
    let here = b.actors[uid].tile;
    let mut victim = others(b, uid, true)
        .find(|&o| is_sacrifice_victim(&b.actors[o]) && b.map.tile_dist(here, b.actors[o].tile) == 1);
    if victim.is_none() && !b.actors[uid].is_rooted() {
        let (slot_ap, slot_fat) = b.actors[uid].slot_ap_fat_by_idx(slot);
        let side = b.actors[uid].side;
        let here_lvl = b.map.levels[here as usize];
        let mut best_step: Option<(i16, i16, i16, usize)> = None;
        for o in others(b, uid, true) {
            if !is_sacrifice_victim(&b.actors[o]) || b.map.tile_dist(here, b.actors[o].tile) != 2 {
                continue;
            }
            for step_tile in b.map.neighbors[here as usize] {
                if step_tile < 0 || !b.is_tile_free(step_tile) || b.map.tile_dist(step_tile, b.actors[o].tile) != 1 {
                    continue;
                }
                let climb = b.map.levels[step_tile as usize] - here_lvl;
                if climb.abs() > 1 || zoc_count_at(b, step_tile, side) != 0 {
                    continue;
                }
                let (step_ap, step_fat) = b.actors[uid].step_ap_fat(b.map.movement_key(step_tile as usize), climb);
                if b.actors[uid].ap >= step_ap + slot_ap && b.actors[uid].can_afford_skill_fat(step_fat + slot_fat) {
                    if best_step.map_or(true, |(ap0, ..)| step_ap < ap0) {
                        best_step = Some((step_ap, step_fat, step_tile, o));
                    }
                }
            }
        }
        if let Some((step_ap, step_fat, step_tile, o)) = best_step {
            if !move_actor(b, uid, step_tile, step_ap, step_fat, 1)
                || !b.actors[uid].alive_on_map()
                || b.actors[uid].tile != step_tile
                || !is_free(b, uid)
                || !b.actors[o].alive_on_map()
            {
                return false;
            }
            victim = Some(o);
        }
    }
    let Some(victim) = victim else { return false };
    let priest_kind = effective_cult_kind(&b.actors[uid]);
    let is_high_priest = priest_kind == 4 || b.actors[uid].has_skill_slot(SSID_SUMMON_CULT);
    pay(b, uid, slot);
    // The high priest, who alone calls others, waits a turn less.
    let wait = if is_high_priest { 2 } else { 3 };
    b.actors[uid].beast.ready_round = (b.round + wait).min(255) as u8;
    b.actors[victim].hp = 0;
    on_actor_killed(b, Some(uid), victim, false);
    let (side, faction, round) = (b.actors[uid].side, b.actors[uid].faction, round_mark(b.round));
    for a in b.actors[..b.n_actors].iter_mut().filter(|a| a.alive_on_map()) {
        if (a.side == side && a.faction == faction) || a.beast.is_cultist_bro {
            if a.beast.rite > 0 {
                a.beast.rite_turns = a.beast.rite_turns.saturating_add(1);
            } else {
                if a.beast.rite < 0 && a.beast.sac_vis_pen > 0 {
                    a.vision = (a.vision + a.beast.sac_vis_pen).clamp(1, 16);
                }
                a.beast.rite = 1;
                a.beast.rite_turns = 1;
                a.beast.sac_ap_pen = 0;
                a.beast.sac_vis_pen = 0;
            }
            a.beast.rite_round = round;
        } else if a.side != side {
            if a.beast.rite < 0 {
                a.beast.rite_turns = a.beast.rite_turns.saturating_add(1);
                if is_high_priest && a.beast.no_collar_acc {
                    a.beast.sac_ap_pen = 3;
                }
            } else {
                let old_vis = a.vision;
                let new_vis = (old_vis - 5).max(1);
                a.vision = new_vis;
                a.beast.sac_vis_pen = (old_vis - new_vis).max(0);
                a.beast.sac_ap_pen = if is_high_priest && a.beast.no_collar_acc { 3 } else { 0 };
                a.beast.rite = -1;
                a.beast.rite_turns = 1;
            }
            a.beast.rite_round = round;
        }
    }
    let (mut acolytes, mut fanatics, mut defilers) = (Vec::new(), Vec::new(), Vec::new());
    for o in 0..b.n_actors {
        let a = &b.actors[o];
        if o == uid || o == victim || !a.alive_on_map() || a.side != side || a.faction != faction {
            continue;
        }
        match effective_cult_kind(a) {
            5 => acolytes.push(o),
            6 => fanatics.push(o),
            7 => defilers.push(o),
            _ => {}
        }
    }
    let chosen = match priest_kind {
        1 => acolytes.last().copied(),
        2 => fanatics.last().or_else(|| acolytes.last()).copied(),
        3 => {
            let mut pool = fanatics;
            for &d in &defilers {
                if !b.expected_afterstate_mode && b.rng.randint(0, 100) < 10 {
                    pool.push(d);
                }
            }
            pool.last().or_else(|| acolytes.last()).copied()
        }
        4 => defilers.last().or_else(|| fanatics.last()).copied(),
        _ if is_high_priest => defilers.last().or_else(|| fanatics.last()).copied(),
        _ => None,
    };
    if let Some(cu) = chosen {
        enlighten_cultist(&mut b.actors[cu]);
    }
    true
}

fn enlighten_cultist(c: &mut FlatActor) {
    if c.beast.enlightened {
        return;
    }
    let ck = effective_cult_kind(c);
    c.beast.enlightened = true;
    match ck {
        5 | 6 => {
            c.perks |= PERK_NIMBLE | PERK_DUELIST;
            let wt = c.armor_weight.max(0);
            let base_s = f32::from(c.base_stamina.max(c.fat_max + wt));
            let thr = (0.15 * base_s).max(15.0);
            let over = (f32::from(wt) - thr).max(0.0);
            let pen = over.powf(1.23) * 0.01;
            c.nimble_hp = (0.50 + pen).min(1.0);
            c.nimble_arm = (0.75 + pen).min(1.0);
        }
        7 => {
            let had_pm = (c.perks & PERK_MAST_POLEARM) != 0;
            c.perks |= PERK_MAST_POLEARM;
            if !had_pm && ((c.flags & FL_HAS_POLEARM_WEP) != 0 || c.pri_max_r >= 2) {
                if c.pri_ap == 6 {
                    c.pri_ap = 5;
                }
                c.pri_fat = ((f32::from(c.pri_fat) * 0.75).ceil() as i8).max(0);
                for si in 0..usize::from(c.n_skill_slots).min(MAX_SKILL_SLOTS) {
                    let is_pole_sk = matches!(c.skill_slots[si].ssid, SSID_PRIMARY_MELEE | SSID_AOE_REAP | SSID_HOOK | SSID_REPEL)
                        || (c.skill_slots[si].ssid == SSID_SECONDARY_ATTACK && c.skill_slots[si].max_r >= 2);
                    if is_pole_sk {
                        if c.skill_slots[si].ap_cost == 6 {
                            c.skill_slots[si].ap_cost = 5;
                            c.slot_base_ap[si] = 5;
                        }
                        c.skill_slots[si].fat_cost = (f32::from(c.skill_slots[si].fat_cost) * 0.75).ceil().max(0.0) as i8;
                        if c.slot_fat_raw[si] > 0.0 {
                            c.slot_fat_raw[si] *= 0.75;
                        }
                    }
                }
            }
            let old_max = c.hp_max;
            let new_max = ((f32::from(old_max) * 1.25).floor() as i16).max(old_max);
            c.hp = (c.hp + (new_max - old_max)).min(new_max);
            c.hp_max = new_max;
            c.arm_mult += 0.20;
        }
        _ => {}
    }
}

/// `actives.summon_reinforcements`: fanatics at the edge of the field behind the company, out of its sight.
fn reinforce(b: &mut FlatBattleState, uid: usize, slot: usize) -> bool {
    if b.round < u16::from(b.actors[uid].beast.call_round) || !is_free(b, uid) {
        return false;
    }
    let is_fighter = |o: usize| {
        let t = &b.actors[o];
        t.tgt_attr > SACRIFICE_LURE && t.faction == b.actors[uid].faction && !t.has_skill_slot(SSID_SACRIFICE) && t.pri_max_r == 1
    };
    let same_side = (0..b.n_actors).filter(|&o| o != uid && b.actors[o].side == b.actors[uid].side);
    let Some(like) = same_side.filter(|&o| is_fighter(o)).min_by_key(|&o| b.actors[o].xp_val) else { return false };
    let seen = |t: i16| others(b, uid, false).any(|o| b.map.tile_dist(b.actors[o].tile, t) <= i32::from(b.actors[o].vision));
    let hidden = |t: i16| t >= 0 && b.is_tile_free(t) && !seen(t);
    let on_edge = |t: i16| (2..5).contains(&b.map.pos_x[t as usize]) && (10..30).contains(&b.map.pos_y[t as usize]);
    let around = |t: i16| std::iter::once(t).chain(b.map.neighbors[t as usize]).filter(|&n| hidden(n)).collect::<Vec<_>>();
    let mut places: Vec<_> = (0..b.map.n_tiles as i16).filter(|&t| on_edge(t) && hidden(t)).map(around).filter(|p| p.len() >= CALLED).collect();
    if places.is_empty() {
        return false;
    }
    let tiles = places.swap_remove(b.rng.randint(0, places.len() as i32 - 1) as usize);
    pay(b, uid, slot);
    b.actors[uid].beast.call_round = (b.round + 3).min(255) as u8;
    let mut fresh = b.actors[like].renewed();
    fresh.is_turn_done = 1;
    (fresh.body_arm, fresh.head_arm) = (fresh.body_arm_max, fresh.head_arm_max);
    fresh.beast.cult_kind = 6;
    if fresh.beast.enlightened {
        fresh.beast.enlightened = false;
        fresh.perks &= !(PERK_NIMBLE | PERK_DUELIST);
        fresh.nimble_hp = 1.0;
        fresh.nimble_arm = 1.0;
    }
    for &tile in tiles.iter().rev().take(CALLED) {
        spawn_enemy(b, fresh, tile);
    }
    true
}

/// `actives.bp_aug.laying_on_hands`, once a battle: whoever is worst off next to the monk.
fn lay_hands(b: &mut FlatBattleState, uid: usize, slot: usize) -> bool {
    let here = b.actors[uid].tile;
    let need = |o: usize| {
        let t = &b.actors[o];
        1.0 - t.hp_pct() + if t.bleed_stacks > 0 { 0.4 } else { 0.0 } + if t.effects & EFF_CHARMED != 0 { 0.6 } else { 0.0 }
    };
    let near = others(b, uid, true).filter(|&o| b.map.tile_dist(here, b.actors[o].tile) == 1 && need(o) >= 0.2);
    let Some(ally) = near.max_by(|&x, &y| need(x).total_cmp(&need(y))) else { return false };
    let urgency = (1.0 - b.actors[ally].hp_pct()).max(0.4);
    if b.actors[uid].taste.no_healer || b.rng.next_f32() * (HEAL * urgency + OTHERWISE) >= HEAL * urgency {
        return false;
    }
    pay(b, uid, slot);
    b.actors[uid].skill_slots[slot].ssid = SSID_NONE;
    let healed = (b.actor_effective_bravery(uid) * HEAL_PER_RESOLVE) as i16;
    let t = &mut b.actors[ally];
    t.hp = (t.hp + healed).min(t.hp_max);
    (t.bleed_stacks, t.bleed_turns) = (0, 0);
    true
}

/// `ai_rr_monk_kick`: the kick hurts by how much braver the monk is, and clears a space around him.
fn kick(b: &mut FlatBattleState, uid: usize, slot: usize) -> bool {
    let here = b.actors[uid].tile;
    let resolve = b.actor_effective_bravery(uid);
    let level = |o: usize| (b.map.levels[here as usize] - b.map.levels[b.actors[o].tile as usize]).abs() <= 1;
    let near: Vec<usize> = others(b, uid, false).filter(|&o| b.map.tile_dist(here, b.actors[o].tile) == 1 && level(o)).collect();
    let surrounded = near.len() >= 2;
    let worth = |o: usize| {
        let t = &b.actors[o];
        let gap = (resolve - b.actor_effective_bravery(o)).max(0.0);
        let pushed = if can_be_moved(t) && !t.mount.is_solid() && find_knockback_dest(b, here, t.tile) >= 0 { flies(t) as f32 } else { 0.0 };
        if gap <= 0.0 && !(surrounded && pushed > 0.0) {
            return 0.0;
        }
        let hit = hurt(b, uid, o, &AttackProfile::primary_of(&b.actors[uid])).hit.max(0.2);
        (gap / 20.0 + if surrounded { 0.6 } else { 0.25 } * pushed + 0.5 * (1.0 - t.hp_pct())) * hit
    };
    let Some((target, best)) = near.iter().map(|&o| (o, worth(o))).max_by(|x, y| x.1.total_cmp(&y.1)) else { return false };
    let score = 150.0 * best * (1.0 + 0.5 * (near.len() - 1) as f32);
    let fists = attack_scores(b, uid).map_or(0.0, |x| x.0);
    if score <= 0.0 || !wins_draw(b, score, fists) {
        return false;
    }
    let a = &b.actors[uid];
    let mut p = AttackProfile::from_secondary_slot(a, a.skill_slots[slot], a.slot_dmg_meta[slot], Some(slot));
    let gap = (resolve - b.actor_effective_bravery(target)).max(0.0);
    // Neither the monk's staff nor his strength counts.
    let own = 0.5 * f32::from(a.dmg_min + a.dmg_max) * a.dmg_tot_mult * a.dmg_reg_mult * a.melee_mult;
    // `perk.bp_aug.qi_energy` sends all of it past the armor.
    let qi = a.talents.has(Talent::Qi);
    let pre_ap = p.ap_cost;
    (p.dmg_mult, p.arm_mult, p.dir_mult, p.is_follow_up) = (if qi { 0.0 } else { gap / own.max(1.0) }, 1.0, 0.0, true);
    let tile = b.actors[target].tile;
    let struck = land_kick(b, uid, target, &p, gap);
    if struck {
        on_non_free_skill_executed(b, uid, pre_ap, true, false, false, false, false);
    }
    // `perk.bp_aug.monk_training` repeats it for free unless it has sent him away.
    if struck && b.actors[uid].alive_on_map() && b.actors[target].alive_on_map() && b.actors[target].tile == tile {
        if let Some(worse) = kicks_again(b, uid) {
            let cost = fists_fat_cost(&b.actors[uid], &p);
            b.actors[uid].add_fatigue(cost);
            (p.ap_cost, p.fat_cost, p.fat_is_final) = (0, 0, true);
            p.hit_bonus -= worse;
            land_kick(b, uid, target, &p, gap);
            fists_daze(b, target);
        }
    }
    struck
}

fn land_kick(b: &mut FlatBattleState, uid: usize, target: usize, p: &AttackProfile, gap: f32) -> bool {
    let (struck, hit) = execute_attack_report_hit(b, uid, target, p);
    if hit && b.actors[uid].talents.has(Talent::Qi) && b.actors[target].alive_on_map() {
        apply_direct_hp_damage(b, uid, target, gap as i16);
    }
    if hit {
        for _ in 0..flies(&b.actors[target]) {
            if b.actors[target].alive_on_map() {
                let prev = b.actors[target].tile;
                shove_and_follow(b, uid, target, false);
                if b.actors[target].tile == prev {
                    break;
                }
            }
        }
    }
    struck
}

/// `getKnockBackDistance`: two tiles for a man in light armor, none for one behind heavy armor or a heavy shield.
fn flies(t: &FlatActor) -> i32 {
    if t.body_arm_max > 300 || (t.has_shield() && i32::from(t.offhand_stam_mod).abs() >= 16) {
        return 0;
    }
    if t.body_arm_max > 130 || t.has_shield() { 1 } else { 2 }
}
