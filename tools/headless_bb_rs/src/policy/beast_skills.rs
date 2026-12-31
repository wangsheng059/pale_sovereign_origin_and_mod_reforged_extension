//! Skills of monsters that the trained model has no number for. The scripts of `enemy` decide when to use them.

use super::geometry::{aoe_split_tiles, aoe_swing_tiles};
use crate::combat::{
    apply_direct_hp_damage, blink, check_morale_dir, execute_attack_report_hit, flush_pending_death_bursts, free_neighbors,
    held_in_saddle, on_actor_killed, pick_tile, roll_mental_check, settle_push, spawn_enemy, spawn_golem, validate_cover_ally_links,
    AttackProfile,
};
use crate::state::*;

/// Slot of a skill that can be paid for right now.
pub(super) fn affordable(a: &FlatActor, ssid: u8) -> Option<usize> {
    let slot = a.find_skill_slot_idx(ssid)?;
    let (ap, fat) = a.slot_ap_fat_by_idx(slot);
    (!a.is_live_slot_idx_root_unusable(slot) && a.ap >= ap && a.can_afford_skill_fat(fat)).then_some(slot)
}

pub(super) fn pay(b: &mut FlatBattleState, uid: usize, slot: usize) {
    let a = &mut b.actors[uid];
    let (ap, fat) = a.slot_ap_fat_by_idx(slot);
    a.ap -= ap;
    a.pay_action_fatigue(fat);
    a.used_skill = 1;
}

/// Whether `target` stands in range, and no further up or down than `levels`.
pub(super) fn in_reach(b: &FlatBattleState, uid: usize, target: usize, slot: usize, levels: i8) -> bool {
    let (a, t) = (&b.actors[uid], &b.actors[target]);
    let (min, max) = a.slot_range_by_idx(slot, 1, 1);
    t.alive_on_map() && (min..=max).contains(&b.map.tile_dist(a.tile, t.tile))
        && (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs() <= levels
}

/// Everybody a blow at these tiles would hit, up to one level away from the striker.
fn standing_on(b: &FlatBattleState, uid: usize, tiles: &[i16], spared: impl Fn(&FlatActor) -> bool) -> ([usize; 6], usize) {
    let own = b.map.levels[b.actors[uid].tile as usize];
    let uid_air = b.actors[uid].is_airborne();
    let (mut found, mut n) = ([0; 6], 0);
    for &tile in tiles.iter().filter(|&&t| t >= 0 && (uid_air || (b.map.levels[t as usize] - own).abs() <= 1)) {
        if let Ok(other) = usize::try_from(b.occ_actor[tile as usize]) {
            let t = &b.actors[other];
            if other != uid && t.alive() && t.is_airborne() == uid_air && !t.non_combatant() && !spared(t) {
                found[n] = other;
                n += 1;
            }
        }
    }
    (found, n)
}

/// One use of a skill against all of `targets`: paid once, rolled for each. `after` meets those hit and alive.
fn strike(b: &mut FlatBattleState, uid: usize, slot: usize, targets: &[usize], after: impl Fn(&mut FlatBattleState, usize)) {
    let mut p = AttackProfile::primary_slot_of(&b.actors[uid], slot as i8);
    p.is_aoe = b.actors[uid].skill_slots[slot].flags & SSLOT_FL_AOE != 0;
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
    for &target in targets {
        if !b.actors[uid].alive() || !b.actors[target].alive_on_map() {
            continue;
        }
        let (_, hit) = execute_attack_report_hit(b, uid, target, &p);
        if hit && b.actors[uid].alive() && b.actors[target].alive_on_map() {
            after(b, target);
        }
        (p.ap_cost, p.fat_cost, p.later_hit) = (0, 0, true);
    }
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
    if b.death_burst_defer_depth == 0 {
        flush_pending_death_bursts(b);
    }
}

fn stands_firm(t: &FlatActor) -> bool {
    t.flags & FL_IMM_KB != 0
        || t.is_rooted()
        || t.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY) != 0
        || t.effects2 & EFF2_UC_FUNERAL_SHROUDS != 0 && t.uc_mummy_wraps_intact()
}

/// `findTileToKnockBackTo`: straight back, else to one side; no more than a level up.
fn push_tile(b: &FlatBattleState, from: i16, at: i16) -> Option<i16> {
    let dir = b.map.direction_to(from, at);
    [dir, (dir + 5) % 6, (dir + 1) % 6].into_iter()
        .map(|d| b.map.neighbors[at as usize][d])
        .find(|&t| b.is_tile_free(t) && b.map.levels[t as usize] - b.map.levels[at as usize] <= 1)
}

/// Pushes `target` a tile away from `uid`, off its guard and down a cliff if there is one.
fn shove(b: &mut FlatBattleState, uid: usize, target: usize) {
    let at = b.actors[target].tile;
    let Some(dest) = push_tile(b, b.actors[uid].tile, at) else { return };
    b.actors[target].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    if held_in_saddle(b, target) {
        return;
    }
    blink(b, target, dest);
    let fall = (b.map.levels[dest as usize] - b.map.levels[at as usize]).abs() - 1;
    if fall > 0 {
        apply_direct_hp_damage(b, uid, target, i16::from(fall) * 10);
    }
    if b.actors[target].alive_on_map() {
        settle_push(b, target);
    }
}

/// `actives.sweep`: everybody hit is pushed back, or staggers if he cannot be.
pub(super) fn is_sweep(a: &FlatActor, slot: usize) -> bool {
    a.beast.kind == BeastKind::Unhold && slot < a.n_skill_slots as usize
        && a.skill_slots[slot].ssid == SSID_AOE_SWEEP && a.slot_dmg_meta[slot] & SDMG_IS_WEAPON == 0
}

pub(super) fn sweep(b: &mut FlatBattleState, uid: usize, slot: usize, aim: i16) {
    #[cfg(feature = "decision-trace")]
    super::observation::by_slot(b,uid,slot,aim);
    let (tiles, n) = aoe_swing_tiles(&b.map, b.actors[uid].tile, aim);
    let side = b.actors[uid].side;
    let (hit, n) = standing_on(b, uid, &tiles[..n], |t| t.side == side);
    strike(b, uid, slot, &hit[..n], |b, target| {
        if stands_firm(&b.actors[target]) { b.stagger(target) } else { shove(b, uid, target) }
    });
}

/// Tiles in a line of three from the one aimed at.
pub(super) fn line_of_three(b: &FlatBattleState, from: i16, aim: i16) -> [i16; 3] {
    let (two, n) = aoe_split_tiles(&b.map, from, aim);
    let dir = b.map.direction_to(from, aim);
    let last = if n == 2 { b.map.neighbors[two[1] as usize][dir] } else { -1 };
    [aim, if n == 2 { two[1] } else { -1 }, last]
}

/// `actives.uproot`: roots strike along a line, whoever stands there, and stagger him.
pub(super) fn uproot(b: &mut FlatBattleState, uid: usize, slot: usize, aim: i16) {
    #[cfg(feature = "decision-trace")]
    super::observation::by_slot(b,uid,slot,aim);
    let tiles = line_of_three(b, b.actors[uid].tile, aim);
    let (hit, n) = standing_on(b, uid, &tiles, |t| matches!(t.beast.kind, BeastKind::Schrat | BeastKind::Sapling));
    strike(b, uid, slot, &hit[..n], |b, target| b.stagger(target));
}

/// Whether a charge from `from` may end on `dest`: a straight run without obstacles or enemies next to it.
pub(super) fn is_charge_lane(b: &FlatBattleState, side: u8, from: i16, dest: i16) -> bool {
    if from < 0 || dest < 0 || from as usize >= b.map.n_tiles || dest as usize >= b.map.n_tiles
        || !b.is_tile_free(dest) || crate::hex::zoc_count_at(b,from,side) > 0 { return false; }
    let dist=b.map.tile_dist(from,dest);
    let level=b.map.levels[from as usize];
    let legal=|tile:i16| tile>=0 && b.map.static_blocked[tile as usize]==0
        && (b.map.levels[tile as usize]-level).abs()<=1 && crate::hex::zoc_count_at(b,tile,side)==0;
    if !(1..=3).contains(&dist) || (b.map.levels[dest as usize]-level).abs()>1 {return false;}
    // Both charge skills sample the line at interior steps. A unit can
    // be crossed. A solid obstacle, hostile zone or cliff blocks the run.
    if dist==1 {return true;}
    let first=b.map.neighbors[from as usize][b.map.direction_to(from,dest)];
    if dist==2 {
        return b.map.neighbors[from as usize].iter().any(|&t|legal(t) && b.map.tile_dist(t,dest)==1);
    }
    let last=b.map.neighbors[dest as usize][b.map.direction_to(dest,from)];
    legal(first) && legal(last) && b.map.tile_dist(first,last)==1

}

/// `actives.unstoppable_charge`: who stands around the landing is stunned or thrown back.
pub(super) fn unstoppable_charge(b: &mut FlatBattleState, uid: usize, slot: usize, dest: i16) {
    #[cfg(feature = "decision-trace")]
    super::observation::by_slot(b,uid,slot,dest);
    pay(b, uid, slot);
    b.actors[uid].beast.uses += 1;
    blink(b, uid, dest);
    settle_push(b, uid);
    let side = b.actors[uid].side;
    let (hit, n) = standing_on(b, uid, &b.map.neighbors[dest as usize], |t| t.side == side || t.is_stunned());
    for (i, &target) in hit[..n].iter().enumerate() {
        let firm = stands_firm(&b.actors[target]);
        // Without luck every other one is stunned.
        let stun = if b.expected_afterstate_mode { i % 2 == 0 } else { b.rng.randint(1, 2) == 1 };
        if stun && b.actors[target].flags & FL_IMM_STUN == 0 {
            b.stun(target, 1);
        } else {
            b.stagger(target);
            if !stun && !firm {
                shove(b, uid, target);
            }
        }
    }
}

/// `actives.sleep`: one test of resolve, harder the closer the alp.
pub(super) fn sleep(b: &mut FlatBattleState, uid: usize, slot: usize, target: usize) {
    pay(b, uid, slot);
    let near = 3 - b.map.tile_dist(b.actors[uid].tile, b.actors[target].tile);
    if roll_mental_check(b, target, -35 * near) || b.resists_status(target, false) {
        return;
    }
    let t = &mut b.actors[target];
    t.effects = t.effects & !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE) | EFF_SLEEPING;
    t.beast.sleep_turns = (3 + t.neg_status_dur).max(1);
    b.push_back_tq(target);
    validate_cover_ally_links(b, target);
    crate::combat::on_sleep_applied_to_flyer(b, Some(uid), target);
}

/// Least damage of `actives.nightmare`; it may do up to five more.
pub fn nightmare_damage(b: &FlatBattleState, target: usize) -> i32 {
    (25 - (b.actor_effective_bravery(target).max(0.0) * 0.25) as i32).max(5)
}

/// `actives.nightmare`: hurts a sleeper past his armor, which wakes him.
pub(super) fn nightmare(b: &mut FlatBattleState, uid: usize, slot: usize, target: usize) {
    pay(b, uid, slot);
    let more = if b.expected_afterstate_mode { 2 } else { b.rng.randint(0, 5) };
    let damage = (nightmare_damage(b, target) + more) as f32 * b.actors[target].taken_mult();
    apply_direct_hp_damage(b, uid, target, damage.round() as i16);
}

/// Whether a spider can web this neighbour now.
pub fn can_spin_web(b: &FlatBattleState, uid: usize, target: usize) -> bool {
    let (a, t) = (&b.actors[uid], &b.actors[target]);
    let (ap, fat) = a.slot_ap_fat(SSID_WEB, 6, 25);
    !a.is_airborne() && !t.is_airborne()
        && a.skills & SK_WEB != 0 && a.is_ready(b.round) && a.ap >= ap && a.can_afford_skill_fat(fat)
        && t.alive_on_map() && !t.is_rooted() && t.flags & FL_IMM_ROOT == 0
        && b.map.tile_dist(a.tile, t.tile) == 1
        && (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs() <= 1
}

/// `actives.web` of a spider: always sticks, and is ready again on the third turn from now.
pub fn execute_spider_web(b: &mut FlatBattleState, uid: usize, target: usize) -> bool {
    if target >= b.n_actors || !can_spin_web(b, uid, target) {
        return false;
    }
    let a = &mut b.actors[uid];
    let (ap, fat) = a.slot_ap_fat(SSID_WEB, 6, 25);
    a.ap -= ap;
    a.pay_action_fatigue(fat);
    a.used_skill = 1;
    a.beast.ready_round = (b.round + 3).min(255) as u8;
    b.actors[target].effects |= EFF_WEB;
    validate_cover_ally_links(b, target);
    true
}

/// `actives.merge_golem`: swallows two neighbours of its size and is whole again, a size bigger.
pub(super) fn merge_golem(b: &mut FlatBattleState, uid: usize, slot: usize) {
    pay(b, uid, slot);
    let size = b.actors[uid].beast.size;
    let mut left = 2;
    for tile in b.map.neighbors[b.actors[uid].tile as usize] {
        if left > 0 && is_golem_at(b, tile, size) {
            let other = b.occ_actor[tile as usize] as usize;
            b.occ_actor[tile as usize] = -1;
            let o = &mut b.actors[other];
            o.flags &= !FL_ALIVE;
            (o.hp, o.is_turn_done) = (0, 1);
            left -= 1;
        }
    }
    b.actors[uid].resize_golem(size + 1);
    b.refresh_dynamic_auras();
}

pub(super) fn is_golem_at(b: &FlatBattleState, tile: i16, size: u8) -> bool {
    tile >= 0 && b.occ_actor[tile as usize] >= 0 && {
        let o = &b.actors[b.occ_actor[tile as usize] as usize];
        o.beast.kind == BeastKind::Golem && o.beast.size == size && o.alive()
    }
}

/// Golems of this size next to `tile`, not counting `uid`.
pub(super) fn golems_around(b: &FlatBattleState, uid: usize, tile: i16, size: u8) -> usize {
    b.map.neighbors[tile as usize].iter()
        .filter(|&&t| is_golem_at(b, t, size) && b.occ_actor[t as usize] != uid as i16)
        .count()
}

/// Whether `actives.throw_golem` has the size and the room it needs.
pub(super) fn can_throw_golem(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let room = b.map.neighbors[a.tile as usize].iter().filter(|&&t| b.is_tile_free(t)).count();
    match a.beast.size {
        2 => room >= 1,
        3 => room >= 3,
        _ => false,
    }
}

/// `actives.throw_golem`: a small golem flies at the target and lands next to it; the thrower falls a size apart.
pub(super) fn throw_golem(b: &mut FlatBattleState, uid: usize, slot: usize, target: usize) {
    let at = b.actors[target].tile;
    let (tiles, n) = free_neighbors(b, at, 1, i8::MAX);
    let lucky = !b.expected_afterstate_mode && b.rng.randint(1, 100) <= 20;
    let landing = if lucky {
        tiles[..n].iter().copied().rev().max_by_key(|&t| golems_around(b, uid, t, 1))
    } else {
        pick_tile(b, &tiles[..n])
    };
    let size = b.actors[uid].beast.size;
    strike(b, uid, slot, &[target], |b, target| b.daze(target, 1));
    if let Some(tile) = landing.filter(|&t| b.is_tile_free(t)) {
        spawn_golem(b, uid, 1, tile);
    }
    let (tiles, n) = free_neighbors(b, b.actors[uid].tile, 1, i8::MAX);
    if n == 0 || !b.actors[uid].alive() {
        return;
    }
    b.actors[uid].resize_golem(size - 1);
    let beside = [Some(1), Some(1), Some(2)];
    let mut free = tiles[..n].to_vec();
    // One of its new size if that is not the smallest, then small ones; first where others of their size stand.
    for part in beside.into_iter().rev().flatten().filter(|&part| part < size).take(if size == 3 { 3 } else { 1 }) {
        if free.is_empty() {
            break;
        }
        let best = (0..free.len()).rev().max_by_key(|&i| golems_around(b, uid, free[i], size - 1)).unwrap_or(0);
        spawn_golem(b, uid, part, free.remove(best));
    }
}

/// `actives.move_tail`: the tail comes out of the ground elsewhere.
pub(super) fn move_tail(b: &mut FlatBattleState, uid: usize, slot: usize, dest: i16) {
    pay(b, uid, slot);
    b.actors[uid].beast.uses += 1;
    blink(b, uid, dest);
}

/// `actives.spider_boss_web_spawn`: one or two little spiders, at the end of her life big ones.
pub(super) fn lay_spiders(b: &mut FlatBattleState, uid: usize, slot: usize) {
    pay(b, uid, slot);
    let boss = b.actors[uid];
    let brood = if is_dying_matriarch(&boss) { Brood::Elite } else { Brood::Spiderling };
    let left = if brood == Brood::Elite { ELITES_PER_BATTLE - boss.beast.size.min(ELITES_PER_BATTLE) } else { 2 };
    let roll = if b.expected_afterstate_mode { 1 } else { b.rng.randint(1, 2) as u8 };
    for _ in 0..roll.min(2 - boss.beast.uses.min(2)).min(left) {
        let (tiles, n) = free_neighbors(b, boss.tile, 1, 1);
        let Some(tile) = pick_tile(b, &tiles[..n]) else { return };
        spawn_enemy(b, FlatActor::spider(&boss, brood), tile);
        let own = &mut b.actors[uid].beast;
        own.uses += 1;
        own.size += u8::from(brood == Brood::Elite);
    }
}

const ELITES_PER_BATTLE: u8 = 6;

/// Second phase of `spider_boss_phases`: at 60% of its life and below.
fn is_dying_matriarch(boss: &FlatActor) -> bool {
    f32::from(boss.hp) <= 0.6 * f32::from(boss.hp_max)
}

pub(super) fn can_lay_spiders(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    a.beast.uses < 2 && !a.is_rooted() && free_neighbors(b, a.tile, 1, 1).1 > 0
        && (!is_dying_matriarch(a) || a.beast.size < ELITES_PER_BATTLE)
}

/// `actives.serpent_boss_spit`: a shot that poisons.
pub(super) fn boss_spit(b: &mut FlatBattleState, uid: usize, slot: usize, target: usize) {
    b.actors[uid].beast.uses += 1;
    let before = b.actors[target].hp;
    strike(b, uid, slot, &[target], |b, target| {
        let t = &mut b.actors[target];
        if before - t.hp >= 5 && t.perks2 & PERK2_IMM_POISON == 0 && !t.is_undead() {
            t.effects2 |= EFF2_SPIDER_POISON;
            t.spider_poison_turns = t.spider_poison_turns.max(3);
            t.spider_poison_stacks = t.spider_poison_stacks.max(1);
        }
    });
}

/// `actives.ghoul_boss_devour_ally`: a ghoul of its own pack makes it whole.
pub(super) fn devour_ally(b: &mut FlatBattleState, uid: usize, slot: usize, victim: usize) {
    pay(b, uid, slot);
    b.actors[victim].hp = 0;
    on_actor_killed(b, Some(uid), victim, false);
    b.actors[uid].hp = b.actors[uid].hp_max;
    check_morale_dir(b, uid, 1, 20);
}

/// `actives.kraken_devour`: everybody around it goes, not only the target, and nothing is left of them.
pub(super) fn kraken_devour(b: &mut FlatBattleState, uid: usize, slot: usize) {
    pay(b, uid, slot);
    let (from, side) = (b.actors[uid].tile, b.actors[uid].side);
    for tile in b.map.neighbors[from as usize] {
        let Some(man) = usize::try_from(tile).ok().and_then(|t| usize::try_from(b.occ_actor[t]).ok()) else { continue };
        if b.actors[man].side == side || !b.actors[man].alive() || b.actors[man].is_airborne() {
            continue;
        }
        let corpse = b.corpse_tile[tile as usize];
        b.actors[man].hp = 0;
        on_actor_killed(b, Some(uid), man, false);
        b.corpse_tile[tile as usize] = corpse;
    }
}

/// `actives.kraken_ensnare`: the arm wraps around the man and is no longer there to be struck.
pub(super) fn ensnare(b: &mut FlatBattleState, uid: usize, slot: usize, target: usize) {
    pay(b, uid, slot);
    let from = b.actors[uid].tile;
    b.occ_actor[from as usize] = -1;
    let arm = &mut b.actors[uid];
    arm.tile = -1;
    arm.beast.other_half = target as i8;
    let man = &mut b.actors[target];
    man.effects |= EFF_ROOTED;
    man.ensnared = true;
    // He is to act once more before the kraken does.
    b.push_back_tq(target);
    if let Some(kraken) = (0..b.n_actors).find(|&k| b.actors[k].beast.kind == BeastKind::Kraken && b.actors[k].alive()) {
        b.push_back_tq(kraken);
    }
    validate_cover_ally_links(b, target);
    b.refresh_dynamic_auras();
    crate::combat::on_kraken_ensnare_flyer(b, uid, target);
}

/// `actives.kraken_bite` of a tentacle, or the bite of its like: one blow with whatever the slot says.
pub(super) fn bite(b: &mut FlatBattleState, uid: usize, slot: usize, target: usize) {
    strike(b, uid, slot, &[target], |_, _| {});
}

/// Moves under or above the ground (`kraken_move`, `teleport`). The god of tricks brings the cold with him.
pub(super) fn surface(b: &mut FlatBattleState, uid: usize, slot: usize, dest: i16) {
    pay(b, uid, slot);
    b.actors[uid].beast.uses += 1;
    blink(b, uid, dest);
    if b.actors[uid].beast.kind == BeastKind::Trickster {
        let side = b.actors[uid].side;
        let (near, n) = standing_on(b, uid, &b.map.neighbors[dest as usize], |t| t.side == side);
        for &man in &near[..n] {
            if !b.resists_status(man, false) {
                b.actors[man].chill();
            }
        }
    }
}

/// Whether `actives.gore` can run from one tile to the other: men are no obstacle, trees are.
pub(super) fn is_gore_lane(b: &FlatBattleState, from: i16, dest: i16, reach: i32) -> bool {
    if !(3..=reach).contains(&b.map.tile_dist(from, dest)) || (b.map.levels[from as usize] - b.map.levels[dest as usize]).abs() > 3 {
        return false;
    }
    let mut at = from;
    while at != dest {
        at = b.map.neighbors[at as usize][b.map.direction_to(at, dest)];
        if at < 0 || b.map.static_blocked[at as usize] != 0 {
            return false;
        }
    }
    b.is_tile_free(dest)
}

/// `actives.gore`: runs into them and strikes all around; they are thrown back even if he misses.
pub(super) fn gore(b: &mut FlatBattleState, uid: usize, slot: usize, dest: i16) {
    let (tile, side) = (b.actors[uid].tile, b.actors[uid].side);
    debug_assert!(tile != dest);
    blink(b, uid, dest);
    let (near, n) = standing_on(b, uid, &b.map.neighbors[dest as usize], |t| t.side == side);
    if n == 0 {
        pay(b, uid, slot);
    }
    strike(b, uid, slot, &near[..n], |_, _| {});
    for &man in &near[..n] {
        if b.actors[uid].alive() && b.actors[man].alive_on_map() {
            b.stagger(man);
            if !stands_firm(&b.actors[man]) {
                shove(b, uid, man);
            }
        }
    }
}

/// Whether the target may be hexed or charmed at all (`isViableTarget`).
pub fn is_charmable(t: &FlatActor) -> bool {
    t.morale != MORALE_IGNORE && t.morale != MORALE_FLEEING && t.effects & EFF_CHARMED == 0 && !t.is_undead()
}

/// `actives.charm`: resolve is tested twice, and one success is enough to stay free.
pub(super) fn charm_takes(b: &mut FlatBattleState, uid: usize, target: usize) -> bool {
    let close = b.map.tile_dist(b.actors[uid].tile, b.actors[target].tile) == 1;
    let difficulty = if close { -40 } else { -35 };
    !roll_mental_check(b, target, difficulty) && !roll_mental_check(b, target, difficulty) && !b.resists_status(target, false)
}
