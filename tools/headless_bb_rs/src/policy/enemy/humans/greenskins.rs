//! Orcs and goblins: warcry, charge, whip, roots and insects. The barbarians' drums and whip go with them.

use super::{blows, pay, payable, wins_draw};
use crate::combat::{calc_hitchance, check_mental, check_morale_dir, AttackProfile};
use crate::hex::zoc_count_at;
use crate::state::*;

/// `BoostStaminaBehavior` looks at allies this near and at least this tired; the drums relieve all of them.
const DRUM_AUDIENCE: i32 = 8;
const TIRED: i16 = 20;
const DRUM_RELIEF: i16 = 15;
const WARCRY_RELIEF: i16 = 20;
/// `Const.AI.Behavior.Score`. A warcry in the melee counts half (`WarCryInMeleeMult`).
const WARCRY: f32 = 50.0;
const ENGAGE: f32 = 100.0;
const ROOT: f32 = 130.0;
const INSECTS: f32 = 60.0;

pub(super) fn act(b: &mut FlatBattleState, uid: usize) -> bool {
    // Warcry and the beastmaster's whip work once a turn; nobody has both.
    let spent = b.actors[uid].effects & EFF_WARCRY_USED != 0;
    !spent && (crack(b, uid) || shout(b, uid)) || drum(b, uid) || drive(b, uid) || cast(b, uid)
}

/// A beastmaster keeps his unholds in hand first of all, every turn. Here it only costs him the points.
fn crack(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let Some(price) = payable(a, SSID_CRACK_THE_WHIP) else { return false };
    let is_unhold = |o: &FlatActor| o.alive_on_map() && o.side == a.side && o.faction == a.faction && o.skills & SK_FLING_BACK != 0;
    if !b.actors[..b.n_actors].iter().any(is_unhold) {
        return false;
    }
    pay(b, uid, price);
    b.actors[uid].effects |= EFF_WARCRY_USED;
    true
}

/// `ai_warcry`: the more allies need courage and enemies have some to lose, the likelier, each counted less by distance.
fn shout(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let Some(price) = payable(a, SSID_WARCRY) else { return false };
    let mut worth = 0.0f32;
    for (i, o) in b.actors[..b.n_actors].iter().enumerate() {
        if i == uid || !o.alive_on_map() || o.morale > MORALE_CONFIDENT || o.is_undead() {
            continue;
        }
        let distance = b.map.tile_dist(a.tile, o.tile);
        if o.side == a.side {
            worth += (i32::from(MORALE_CONFIDENT - o.morale) - distance).max(0) as f32;
        } else {
            let courage = b.actor_effective_bravery(i) / 100.0;
            worth += (i32::from(o.morale) - distance).max(0) as f32 * (1.0 - courage.min(1.0));
        }
    }
    let score = WARCRY * worth * if crate::hex::actor_zoc_count_at(b, uid, a.tile) > 0 { 0.5 } else { 1.0 };
    let attack = blows::best_attack(b, uid);
    if !wins_draw(b, score, if attack > 0.0 { attack } else { ENGAGE }) {
        return false;
    }
    pay(b, uid, price);
    b.actors[uid].effects |= EFF_WARCRY_USED;
    warcry_heard(b, uid);
    true
}

/// `actives.warcry`: courage and rest for the shouter's faction, a mental check for every enemy; both fade with distance.
pub(crate) fn warcry_heard(b: &mut FlatBattleState, uid: usize) {
    #[cfg(feature = "decision-trace")]
    crate::policy::observation::mark(b,uid,None,"actives.warcry",uid as i16,b.actors[uid].tile);
    let (tile, side, faction) = (b.actors[uid].tile, b.actors[uid].side, b.actors[uid].faction);
    for i in (0..b.n_actors).filter(|&i| i != uid) {
        let o = &b.actors[i];
        if !o.alive_on_map() {
            continue;
        }
        let distance = b.map.tile_dist(tile, o.tile) as f32;
        if o.side != side {
            check_mental(b, i, -1, (5.0 + distance.powf(2.4)) as i32);
        } else if o.faction == faction {
            let step = if o.morale == MORALE_FLEEING { MORALE_WAVERING - MORALE_FLEEING } else { 1 };
            check_morale_dir(b, i, step, (10.0 - distance.powi(3)) as i32);
            b.actors[i].fat = (b.actors[i].fat - WARCRY_RELIEF).max(0);
        }
    }
}

fn drum(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let Some(price) = payable(a, SSID_DRUMS_OF_WAR) else { return false };
    let (tile, side, faction) = (a.tile, a.side, a.faction);
    let ours = |o: &FlatActor| o.alive_on_map() && o.side == side && o.faction == faction;
    let worn = b.actors[..b.n_actors].iter().enumerate().any(|(i, o)| {
        i != uid && ours(o) && o.fat > TIRED && o.morale != MORALE_FLEEING && b.map.tile_dist(tile, o.tile) <= DRUM_AUDIENCE
    });
    if !worn {
        return false;
    }
    pay(b, uid, price);
    for o in b.actors[..b.n_actors].iter_mut().filter(|o| ours(o)) {
        o.fat = (o.fat - DRUM_RELIEF).max(0);
    }
    true
}

/// The overseer's whip. Shaken goblins come first; for one who is merely steady he does not forgo a shot.
fn drive(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let Some(_) = payable(a, SSID_GOBLIN_WHIP) else { return false };
    if crate::hex::actor_zoc_count_at(b, uid, a.tile) > 0 {
        return false;
    }
    let (min, max) = a.slot_range(SSID_GOBLIN_WHIP, 1, 5);
    let lowest = (0..b.n_actors).filter(|&i| i != uid && can_be_whipped(a, &b.actors[i]))
        .filter(|&i| (min..=max).contains(&b.map.tile_dist(a.tile, b.actors[i].tile)))
        .min_by_key(|&i| (b.actors[i].morale, zoc_count_at(b, b.actors[i].tile, a.side) == 0));
    let Some(goblin) = lowest else { return false };
    if b.actors[goblin].morale == MORALE_STEADY && has_a_shot(b, uid) {
        return false;
    }
    crate::policy::incantations::cast_at(b,uid,SSID_GOBLIN_WHIP,goblin)
}

fn can_be_whipped(a: &FlatActor, o: &FlatActor) -> bool {
    o.alive_on_map() && o.side == a.side && o.faction == a.faction && !o.non_combatant() && o.morale < MORALE_CONFIDENT
}

/// `actives.goblin_whip`: a goblin in flight steadies, any other grows confident, without a check.
pub(crate) fn whipped(goblin: &mut FlatActor) {
    goblin.morale = if goblin.morale == MORALE_FLEEING { MORALE_STEADY } else { MORALE_CONFIDENT };
    goblin.flee_rounds = 0;
}

fn has_a_shot(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let shot = AttackProfile::primary_of(a);
    let loaded = shot.is_ranged && a.ap >= shot.ap_cost && a.can_afford_skill_fat(shot.fat_cost);
    loaded && b.actors[..b.n_actors].iter().enumerate().any(|(i, o)| {
        o.side != a.side && o.alive_on_map() && b.map.tile_dist(a.tile, o.tile) <= shot.max_r && calc_hitchance(b, uid, i, &shot) >= 20
    })
}

/// Roots or insects, in the proportion of their scores.
fn cast(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if crate::hex::actor_zoc_count_at(b, uid, a.tile) > 0 {
        return false;
    }
    let root = payable(a, SSID_SHAMAN_ROOT).and_then(|price| Some((price, best_to_root(b, uid)?)));
    let insects = payable(a, SSID_INSECTS).and_then(|price| Some((price, best_to_swarm(b, uid)?)));
    let rooting = match (&root, &insects) {
        (None, None) => return false,
        (Some(_), Some(_)) => wins_draw(b, ROOT, INSECTS),
        _ => root.is_some(),
    };
    if let Some((_,target)) = root.filter(|_| rooting) {
        if crate::policy::incantations::cast_at(b,uid,SSID_SHAMAN_ROOT,target) {return true;}
    }
    insects.is_some_and(|(_,target)| crate::policy::incantations::cast_at(b,uid,SSID_INSECTS,target))
}

/// `ai_root`: those who are free to walk, and above all those who are about to arrive, weigh most.
fn best_to_root(b: &FlatBattleState, uid: usize) -> Option<usize> {
    let a = &b.actors[uid];
    let (min, max) = a.slot_range(SSID_SHAMAN_ROOT, 1, 8);
    let weight = |i: usize| {
        let o = &b.actors[i];
        let distance = b.map.tile_dist(a.tile, o.tile);
        let mut score = 0;
        if o.morale == MORALE_FLEEING {
            score += 5;
        }
        if !o.is_ranged() {
            score += 20;
        }
        if zoc_count_at(b, o.tile, o.side) == 0 {
            score += 20;
            if (distance - 1) * 2 <= i32::from(o.dynamic_ap_max()) {
                score += 150;
            }
        }
        score as f32
    };
    (0..b.n_actors).filter(|&i| {
        let o = &b.actors[i];
        crate::policy::incantations::root_reaches_foe(b,uid,i) && b.can_pinpoint(uid,a.tile,i) && (min..=max).contains(&b.map.tile_dist(a.tile, o.tile))
    }).map(|i| {
        let affected: Vec<usize> = beside(b, i).filter(|&j| can_take_root(a, &b.actors[j]) && b.tracks_foe(uid,j)).collect();
        let near = (max - b.map.tile_dist(a.tile, b.actors[i].tile)) as f32;
        let sum: f32 = affected.iter().map(|&j| near + weight(j)).sum();
        // Prefer binding a fresh center when it catches the same neighbors.
        (sum * 1.1f32.powi(affected.len() as i32 - 1) + f32::from(can_take_root(a,&b.actors[i]) as u8), i)
    }).max_by(|x, y| x.0.total_cmp(&y.0)).map(|(_, i)| i)
}

fn can_take_root(a: &FlatActor, o: &FlatActor) -> bool {
    !a.is_airborne() && !o.is_airborne() && o.side != a.side && o.alive_on_map() && !o.non_combatant() && !o.is_rooted() && o.flags & FL_IMM_ROOT == 0
}

/// The man himself and everybody next to him.
fn beside(b: &FlatBattleState, uid: usize) -> impl Iterator<Item = usize> + '_ {
    let around = b.map.neighbors[b.actors[uid].tile as usize];
    std::iter::once(uid).chain(around.into_iter().filter(|&t| t >= 0).filter_map(|t| usize::try_from(b.occ_actor[t as usize]).ok()))
}

/// `actives.root`: the target and every enemy of the shaman next to it.
pub(crate) fn take_root(b: &mut FlatBattleState, uid: usize, target: usize) {
    let a = b.actors[uid];
    let caught: Vec<usize> = beside(b, target).filter(|&i| can_take_root(&a, &b.actors[i])).collect();
    for i in caught {
        b.actors[i].effects |= EFF_ROOTED;
    }
}

/// `ai_swarm_of_insects`: strong and well defended enemies, shooters first.
fn best_to_swarm(b: &FlatBattleState, uid: usize) -> Option<usize> {
    let a = &b.actors[uid];
    let (min, max) = a.slot_range(SSID_INSECTS, 1, 7);
    (0..b.n_actors).filter(|&i| {
        let o = &b.actors[i];
        o.side != a.side && o.alive_on_map() && !o.non_combatant() && b.can_pinpoint(uid,a.tile,i) && o.morale != MORALE_FLEEING && o.insects_turns == 0
            && (min..=max).contains(&b.map.tile_dist(a.tile, o.tile))
    }).map(|i| {
        let o = &b.actors[i];
        let skill = if o.is_ranged() { o.rsk + 30 } else { o.msk };
        let base = i32::from(o.mdef + o.rdef + skill) - 2 * b.map.tile_dist(a.tile, o.tile);
        (base as f32 * if zoc_count_at(b, o.tile, o.side) > 0 { 1.25 } else { 1.0 }, i)
    }).max_by(|x, y| x.0.total_cmp(&y.0)).map(|(_, i)| i)
}

/// `actives.charge.onVerifyTarget`: a free tile, and between here and there no obstacle and nobody's zone of control.
pub(crate) fn can_charge_to(b: &FlatBattleState, uid: usize, to: i16) -> bool {
    let a = &b.actors[uid];
    let free = |t: i16| b.occ_actor[t as usize] < 0 && b.map.static_blocked[t as usize] == 0;
    let level = |t: i16| i32::from(b.map.levels[t as usize] - b.map.levels[a.tile as usize]).abs() <= 1;
    if to < 0 || to as usize >= b.map.n_tiles || a.beast.uses != 0 || a.is_rooted() || a.is_airborne()
        || a.is_live_slot_root_unusable(SSID_CHARGE) || !free(to) || !level(to) || zoc_count_at(b, a.tile, a.side) > 0 {
        return false;
    }
    match b.map.tile_dist(a.tile, to) {
        1 => true,
        2 => b.map.neighbors[a.tile as usize].iter().any(|&t| {
            t >= 0 && b.map.tile_dist(t, to) == 1 && b.map.static_blocked[t as usize] == 0 && level(t) && zoc_count_at(b, t, a.side) == 0
        }),
        _ => false,
    }
}

/// The end of an orc's charge: one of the enemies around him is stunned unless his shield catches it.
pub(crate) fn land_charge(b: &mut FlatBattleState, uid: usize) {
    #[cfg(feature = "decision-trace")]
    crate::policy::observation::mark(b,uid,None,"actives.charge",-1,b.actors[uid].tile);
    b.actors[uid].beast.uses = 1;
    let a = b.actors[uid];
    let victims: Vec<usize> = beside(b, uid).filter(|&i| {
        let o = &b.actors[i];
        o.side != a.side && o.alive() && o.same_layer(&a) && !o.is_stunned() && o.flags & FL_IMM_STUN == 0 && o.effects & EFF_INDOMITABLE == 0
    }).collect();
    if victims.is_empty() {
        return;
    }
    let victim = victims[b.rng.randint(0, victims.len() as i32 - 1) as usize];
    let o = &b.actors[victim];
    let shield = if o.has_shield() { i32::from(o.sh_mdef) } else { 0 };
    let caught = shield * if o.effects & EFF_SHIELDWALL != 0 { 2 } else { 1 };
    if b.rng.randint(1, 100) <= 100 - caught {
        b.stun(victim, 1);
    }
}
