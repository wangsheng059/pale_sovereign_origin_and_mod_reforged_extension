//! The cultists of `mod_cultists` and the monks of `mod_reforged_rogues`.

use super::moves;
use super::strike::{hurt, target_value};
use crate::combat::{
    check_mental, check_morale_dir, execute_attack, execute_attack_report_hit, move_actor, on_actor_killed, on_non_free_skill_executed, spawn_enemy, AttackProfile,
};
use crate::hex::{compute_reachable, has_los, zoc_count_at};
use crate::policy::{can_be_moved, find_knockback_dest, shove_and_follow};
use crate::state::*;

/// `ai_dark_chant`: 20 points for each point of worth, against 130 for a good blow.
const CHANT: f32 = 20.0;
const BLOW: f32 = 130.0;
/// `TargetAttractionMult` of a `Cultist_Sacrifice`. Nobody else is that dull a target.
const SACRIFICE_LURE: f32 = 0.15;
/// Fanatics who answer the high priest, less one for each of up to two ritual sites the company has cleansed.
const CALLED: usize = 4;
/// `HealResolveCoeff` of `actives.bp_aug.laying_on_hands`.
const HEAL_PER_RESOLVE: f32 = 0.2;
/// `Score.RRHeal`, and what a kick or a walk is worth beside it, as recorded.
const HEAL: f32 = 1500.0;
const OTHERWISE: f32 = 240.0;

pub(super) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    if b.actors[uid].tgt_attr <= SACRIFICE_LURE && b.has_own_ai(uid) && !b.is_mirror {
        return Some(keep_to_priest(b, uid));
    }
    for slot in 0..usize::from(b.actors[uid].n_skill_slots).min(MAX_SKILL_SLOTS) {
        let act = match b.actors[uid].skill_slots[slot].ssid {
            SSID_SUMMON_CULT => reinforce,
            SSID_SACRIFICE => sacrifice,
            SSID_RATTLE => rattle,
            SSID_CATCH => catch,
            SSID_DARK_CHANT => chant,
            SSID_LAY_HANDS => lay_hands,
            SSID_MONK_KICK => kick,
            SSID_SECONDARY_ATTACK if b.actors[uid].talents.has(Talent::HeavyStone) => heavy_stone,
            _ => continue,
        };
        let a = &b.actors[uid];
        let (ap, fat) = a.slot_ap_fat_by_idx(slot);
        if a.ap >= ap && a.can_afford_skill_fat(fat) && !a.is_live_slot_idx_root_unusable(slot) && act(b, uid, slot) {
            return Some(1);
        }
    }
    None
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
        worth -= if distance(b, o) <= 2 && b.actors[o].is_2h() { 20 } else { 0 };
    }
    let score = CHANT * worth as f32;
    if score <= 0.0 || b.rng.next_f32() * (score + BLOW) >= score {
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

/// `actives.sacrifice_ally`: one of their own dies next to the priest. It drives the others on and blinds the enemy.
fn sacrifice(b: &mut FlatBattleState, uid: usize, slot: usize) -> bool {
    if !b.actors[uid].is_ready(b.round) || !is_free(b, uid) {
        return false;
    }
    let here = b.actors[uid].tile;
    let victim = others(b, uid, true).find(|&o| b.actors[o].tgt_attr <= SACRIFICE_LURE && b.map.tile_dist(here, b.actors[o].tile) == 1);
    let Some(victim) = victim else { return false };
    pay(b, uid, slot);
    // The high priest, who alone calls others, waits a turn less.
    let wait = if b.actors[uid].has_skill_slot(SSID_SUMMON_CULT) { 2 } else { 3 };
    b.actors[uid].beast.ready_round = (b.round + wait).min(255) as u8;
    b.actors[victim].hp = 0;
    on_actor_killed(b, Some(uid), victim, false);
    let (side, faction, round) = (b.actors[uid].side, b.actors[uid].faction, round_mark(b.round));
    for a in b.actors[..b.n_actors].iter_mut().filter(|a| a.alive_on_map()) {
        if a.side != side {
            (a.beast.rite, a.beast.rite_round) = (-1, round);
        } else if a.faction == faction {
            (a.beast.rite, a.beast.rite_round) = (1, round);
        }
    }
    true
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
        let pushed = if can_be_moved(t) && find_knockback_dest(b, here, t.tile) >= 0 { flies(t) as f32 } else { 0.0 };
        if gap <= 0.0 && !(surrounded && pushed > 0.0) {
            return 0.0;
        }
        let hit = hurt(b, uid, o, &AttackProfile::primary_of(&b.actors[uid])).hit.max(0.2);
        (gap / 20.0 + if surrounded { 0.6 } else { 0.25 } * pushed + 0.5 * (1.0 - t.hp_pct())) * hit
    };
    let Some((target, best)) = near.iter().map(|&o| (o, worth(o))).max_by(|x, y| x.1.total_cmp(&y.1)) else { return false };
    let score = 150.0 * best * (1.0 + 0.5 * (near.len() - 1) as f32);
    if score <= 0.0 || b.rng.next_f32() * (score + BLOW * 0.5) >= score {
        return false;
    }
    let a = &b.actors[uid];
    let mut p = AttackProfile::from_secondary_slot(a, a.skill_slots[slot], a.slot_dmg_meta[slot], Some(slot));
    let gap = (resolve - b.actor_effective_bravery(target)).max(0.0);
    // Neither the monk's staff nor his strength counts.
    let own = 0.5 * f32::from(a.dmg_min + a.dmg_max) * a.dmg_tot_mult * a.dmg_reg_mult * a.melee_mult;
    (p.dmg_mult, p.arm_mult) = (gap / own.max(1.0), 1.0);
    let (struck, hit) = execute_attack_report_hit(b, uid, target, &p);
    if hit {
        for _ in 0..flies(&b.actors[target]) {
            if b.actors[target].alive_on_map() {
                shove_and_follow(b, uid, target, false);
            }
        }
    }
    struck
}

/// `getKnockBackDistance`: two tiles for a man in light armor, none for one behind heavy armor.
fn flies(t: &FlatActor) -> i32 {
    match t.body_arm_max {
        301.. => 0,
        131.. => 1,
        _ if t.has_shield() => 1,
        _ => 2,
    }
}
