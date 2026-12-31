//! Enemies who shoot: when a flaming arrow beats the plain ones (`fire_ai.nut`), and the turn of a rider with a
//! bow or a crossbow (`getArcherPlan`, `findArcherRetreat`, `findBestWheelAboutOption` of `mounts_ai*.nut`).

use super::riders::could_charge;
use super::strike::{fatigue_price, hurt, mount_fatigue_price, swing_hurt, target_value, DAMAGE_VALUE};
use super::survey::{is_bad_tile, Survey, PURSUE_OTHER};
use crate::combat::{ai_hitchance, execute_attack, execute_wheel, hostiles_around, move_actor, wheel_tiles, AttackProfile};
use crate::hex::{can_aim, compute_reachable, zoc_count_at_layer, ReachGrid};
use crate::policy::{execute_candidate_rs, has_usable_ammo, is_ranged_ammo_depleted, CandidateAction, REGIME_NO_FALLBACK, RELOAD_KIND};
use crate::state::*;

/// `PaleSovereign.FireAI`.
const BURN: f32 = 22.5;
const ARMOR_WORTH: f32 = 0.35;
const STAY_ENGAGED: f32 = 0.75;
const STAY_FREE: f32 = 0.35;
const SPIDER_LOSS: f32 = 5.0;
const DURABILITY_WORTH: f32 = 1.2;
const DISMOUNT_WORTH: f32 = 30.0;
const MIN_RATIO: f32 = 0.35;
const MAX_RATIO: f32 = 2.4;
const SWITCH_GAIN: f32 = 1.25;

/// Expected damage saved that makes a retreat worth its steps, and the most a heavy crossbow puts up with to reload first.
const RETREAT_GAIN: f32 = 4.0;
const RELOAD_WORTH: f32 = 20.0;
/// How often a rider moves on after a quick shot instead of a second one, in recorded battles (4 of 7).
const MOVES_ON: f32 = 0.6;
/// What it costs an archer to be held in melee, with and without the wheel about.
const PINNED_WHEEL: f32 = 6.0;
const PINNED: f32 = 14.0;

#[derive(Copy, Clone)]
struct Shot {
    profile: AttackProfile,
    burns: bool,
}

/// The shots he can pay for right now.
/// The shot is already loaded. Native crossbowmen can spend it before
/// reaching for a sidearm. Avoid friendly cover and speculative low odds.
pub(super) fn pinned_bolt(b:&mut FlatBattleState,uid:usize)->bool {
    let a=&b.actors[uid];
    if !a.is_ranged() || a.disarm_turns>0 || a.flags & (FL_IS_LOADED | FL_IS_XBOW)!=(FL_IS_LOADED|FL_IS_XBOW)
        || a.flags2 & FL2_HAS_FIREARM!=0 || a.is_stunned() || a.is_sleeping() || a.morale==MORALE_FLEEING
        || zoc_count_at_layer(b,a.tile,a.side,a.is_airborne())==0 {return false;}
    let Some(si)=a.primary_attack_slot_idx() else {return false;};
    if a.is_live_slot_idx_root_unusable(si) {return false;}
    let p=AttackProfile::primary_slot_of(a,si as i8);
    if !p.is_ranged || a.ap<p.ap_cost || !a.can_afford_skill_fat(p.fat_cost) {return false;}
    let armed=a.bag_weapons[..usize::from(a.n_bag_weapons).min(MAX_BAG_WEAPON_SLOTS)].iter()
        .any(|w|w.is_melee() && (w.flags&BAG_FL_2H==0 || !a.has_offhand()));
    let pick=(0..b.n_actors).filter_map(|ti|{
        let f=&b.actors[ti];
        if !f.alive_on_map() || f.side==a.side || f.non_combatant() || !b.tracks_foe(uid,ti)
            || (armed && b.map.tile_dist(a.tile,f.tile)==1)
            || !in_range(b,uid,a.tile,ti,&p) || !b.is_root_skill_target_ok(uid,Some(si),a.skill_slots[si].ssid,ti)
            || crate::combat::find_ranged_cover_blocker(b,uid,ti).is_some_and(|u|b.actors[u].side==a.side){return None;}
        let damage=hurt(b,uid,ti,&p);
        (damage.hit>=0.4).then(|| (target_value(b,ti,&damage),ti))
    }).max_by(|a,b|a.0.total_cmp(&b.0));
    pick.is_some_and(|(_,ti)|execute_attack(b,uid,ti,&p))
}

fn shots(a: &FlatActor) -> Vec<Shot> {
    if !has_usable_ammo(a) || a.disarm_turns != 0 {
        return Vec::new();
    }
    let mut out = Vec::with_capacity(3);
    let primary = AttackProfile::primary_of(a);
    if primary.is_ranged {
        out.push(Shot { profile: primary, burns: false });
    }
    for i in 0..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS) {
        let slot = &a.skill_slots[i];
        if a.is_live_slot_idx_root_unusable(i) {
            continue;
        }
        if slot.ssid == SSID_AIMED_SHOT {
            let mut p = primary;
            (p.ap_cost, p.fat_cost) = a.slot_ap_fat_by_idx(i);
            (p.min_r, p.max_r) = a.slot_range_by_idx(i, 2, 8);
            p.fat_is_final = true;
            p.is_aimed = true;
            #[cfg(feature="decision-trace")]
            { p.source_slot=Some(i); }
            p.hit_bonus += 10;
            p.dmg_mult = if slot.dmg_mult_pct > 0 { f32::from(slot.dmg_mult_pct) * 0.01 } else { 1.10 };
            out.push(Shot { profile: p, burns: false });
        } else if slot.ssid == SSID_SECONDARY_ATTACK && slot.sec_flags16() & SEC_FL_FLAMING_ARROWS != 0 {
            out.extend(AttackProfile::secondary_slot_of(a, i as i16).map(|profile| Shot { profile, burns: true }));
        }
    }
    out.retain(|s| a.ap >= s.profile.ap_cost && a.can_afford_skill_fat(s.profile.fat_cost));
    out
}

fn in_range(b: &FlatBattleState, uid: usize, from: i16, foe: usize, p: &AttackProfile) -> bool {
    let to = b.actors[foe].tile;
    (p.min_r.max(1)..=p.max_r).contains(&b.map.tile_dist(from, to)) && can_aim(b, uid, from, to)
}

fn targets(b: &FlatBattleState, uid: usize) -> Vec<usize> {
    let side = b.actors[uid].side;
    (0..b.n_actors).filter(|&o| b.actors[o].side != side && b.actors[o].alive_on_map() && !b.actors[o].non_combatant() && b.tracks_foe(uid, o)).collect()
}

/// `FireAI.estimate`: what the fire adds to an arrow that hits.
fn fire_damage(b: &FlatBattleState, foe: usize) -> f32 {
    let t = &b.actors[foe];
    if t.is_airborne() || t.effects2 & EFF2_IMM_FIRE != 0 {
        return 0.0;
    }
    let mut burns = 1.0;
    if b.fire_tile_turns[t.tile as usize] == 0 {
        burns += if t.is_rooted() || zoc_count_at_layer(b, t.tile, t.side, false) > 0 { STAY_ENGAGED } else { STAY_FREE };
    }
    let raw = BURN * t.hide().factor(DamageKind::Burning, false) * t.recv_fire;
    let worn = f32::from(t.body_arm.max(0)).min(BURN);
    let mut extra = burns * (raw * 0.1 + (raw * 0.9 - worn).max(0.0) + worn * ARMOR_WORTH);
    let m = &t.mount;
    if m.is_solid() {
        let mut loss = 0.0;
        if m.fire_loss > 1.0 {
            let scorch = BURN * burns * m.share * m.fire_loss;
            let blocked = f32::from(m.saddle.max(0)).min(scorch * 0.9);
            loss += scorch - blocked;
            extra += blocked * ARMOR_WORTH;
        }
        if m.family == MountFamily::Spider {
            loss += SPIDER_LOSS * burns;
        }
        let dur = f32::from(m.dur);
        extra += loss.min(dur) * DURABILITY_WORTH + if loss >= dur { DISMOUNT_WORTH } else { 0.0 };
    }
    extra
}

/// The live score of a shot in units of a plain attack.
fn shot_value(b: &FlatBattleState, uid: usize, foe: usize, shot: &Shot) -> f32 {
    let blow = hurt(b, uid, foe, &shot.profile);
    let value = target_value(b, foe, &blow);
    if !shot.burns {
        return value;
    }
    let base = blow.damage.max(8.0);
    value * ((base + fire_damage(b, foe)) / base).clamp(MIN_RATIO, MAX_RATIO)
}

/// `ai_engage_ranged`: with somebody this near, an archer who has yet to act mostly looks for a better place first (73 of
/// 128 recorded chances). The ordinary policy finds it, and shoots where it finds none.
const CLOSE: i32 = 5;
const SHIFT: f32 = 0.75;

/// An archer on foot takes a flaming arrow where the fire makes it the best shot, at another man only if that is clearly
/// better. Plain shots stay with the ordinary policy.
pub(super) fn burn(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if !a.is_ranged() || a.mount.riding
        || !a.skill_slots[..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS)].iter().any(|s|
            s.ssid == SSID_SECONDARY_ATTACK && s.sec_flags16() & SEC_FL_FLAMING_ARROWS != 0)
        || !a.may_fire_primary(zoc_count_at_layer(b, a.tile, a.side, a.is_airborne()))
    {
        return None;
    }
    let (shots, origin, fresh) = (shots(a), a.tile, a.tiles_moved == 0 && a.used_skill == 0);
    let fire = *shots.iter().find(|s| s.burns)?;
    let foes = targets(b, uid);
    if fresh && foes.iter().any(|&o| b.map.tile_dist(origin, b.actors[o].tile) <= CLOSE) && b.rng.next_f32() < SHIFT {
        return None;
    }
    let best = |plain: bool| {
        foes.iter().flat_map(|&o| shots.iter().filter(move |s| s.burns != plain).map(move |s| (o, s)))
            .filter(|(o, s)| in_range(b, uid, origin, *o, &s.profile)).map(|(o, s)| (o, shot_value(b, uid, o, s)))
            .max_by(|x, y| x.1.total_cmp(&y.1))
    };
    let (burnt, value) = best(false)?;
    if let Some((usual, plain)) = best(true) {
        let same = if in_range(b, uid, origin, usual, &fire.profile) { shot_value(b, uid, usual, &fire) } else { 0.0 };
        if burnt != usual && value > plain.max(same) * SWITCH_GAIN {
            return execute_attack(b, uid, burnt, &fire.profile).then_some(1);
        }
        return (same > plain && execute_attack(b, uid, usual, &fire.profile)).then_some(1);
    }
    execute_attack(b, uid, burnt, &fire.profile).then_some(1)
}

/// `AI.getArcherHarm`: damage to expect if he ends the turn on this tile. Fighters who cannot reach him mostly turn on
/// somebody else, which is discounted.
fn harm(b: &FlatBattleState, uid: usize, field: &Survey, hurts: &[f32], tile: i16) -> f32 {
    let pin = if b.actors[uid].mount.has_perk(HORSE_WHEEL) { PINNED_WHEEL } else { PINNED };
    field.foes.iter().zip(hurts).filter(|(f, _)| f.free && f.pursue > 0.0).map(|(f, &hurt)| {
        let distance = b.map.tile_dist(tile, f.tile);
        let steps = (distance - f.reach).max(0);
        let ap = b.actors[f.uid].ap_max - steps as i16 * 2;
        let mut swings = if steps <= f.walk { f32::from((ap.max(0) / f.swing_ap).min(2)) } else { 0.0 };
        if distance >= 2 && could_charge(b, f, distance) {
            swings = swings.max(1.5);
        }
        if swings <= 0.0 && distance - f.walk > 1 {
            return 0.0;
        }
        let chance = if f.nearest_ally + 1 < distance { f.pursue.min(PURSUE_OTHER) } else { f.pursue };
        chance * (swings * hurt * if f.nearest_ally <= 2 { 0.40 } else { 0.85 } + pin)
    }).sum()
}

/// A tile he can still ride to and what it costs, refunds of light horse taken off.
struct Way {
    tile: i16,
    ap: i16,
    fatigue: i16,
    harm: f32,
}

fn ways(b: &FlatBattleState, uid: usize, field: &Survey, hurts: &[f32], grid: &ReachGrid) -> Vec<Way> {
    let a = &b.actors[uid];
    let refund = if a.mount.light { 2 - i16::from(a.mount.refunded.min(2)) } else { 0 };
    grid.reachable[..grid.n_reach].iter().filter(|&&t| {
        grid.best_steps[t as usize] <= 4 && zoc_count_at_layer(b, t, a.side, a.is_airborne()) == 0 && !is_bad_tile(b, uid, t)
    }).map(|&tile| {
        let t = tile as usize;
        let steps = i16::from(grid.best_steps[t]);
        let back = refund.min(steps).min((grid.best_ap[t] - steps).max(0));
        Way { tile, ap: grid.best_ap[t] - back, fatigue: grid.best_fat[t], harm: harm(b, uid, field, hurts, tile) }
    }).collect()
}

/// `AI.getExitHarm`: the least he suffers with this much left for riding away.
fn exit_harm(ways: &[Way], here: f32, ap: i16, fatigue: i16) -> f32 {
    ways.iter().filter(|w| w.ap <= ap && w.fatigue <= fatigue).map(|w| w.harm).fold(here, f32::min)
}

fn reloads_slowly(a: &FlatActor) -> bool {
    a.flags & FL_IS_XBOW != 0 && !a.mount.foot.light_crossbow || a.flags2 & FL2_HAS_FIREARM != 0
}

/// Action points of a reload he could do now.
fn reload_cost(b: &FlatBattleState, uid: usize) -> Option<i16> {
    let a = &b.actors[uid];
    if a.skills & SK_RELOAD == 0 || a.flags & FL_IS_LOADED != 0 || a.cannot_reload_in_saddle() || is_ranged_ammo_depleted(a) {
        return None;
    }
    let gun = a.flags2 & FL2_HAS_FIREARM != 0;
    let ssid = if gun { SSID_RELOAD_HANDGONNE } else { SSID_RELOAD };
    let (ap, fatigue) = a.slot_ap_fat(ssid, if gun { 6 } else { 4 }, 15);
    (a.ap >= ap && a.can_afford_skill_fat(fatigue) && !a.is_live_slot_root_unusable(ssid)).then_some(ap)
}

fn reload(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let tile = b.actors[uid].tile;
    Some(execute_candidate_rs(b, uid, &CandidateAction::new(RELOAD_KIND, tile, -1, 0), REGIME_NO_FALLBACK))
}

/// The turn of a rider who shoots; `None` leaves the step to the ordinary policy, which brings him into range.
pub(super) fn step(b: &mut FlatBattleState, uid: usize, field: &Survey) -> Option<u8> {
    let hurts: Vec<f32> = field.foes.iter().map(|f| swing_hurt(b, f.uid, uid)).collect();
    let a = &b.actors[uid];
    if zoc_count_at_layer(b, a.tile, a.side, a.is_airborne()) > 0 {
        return wheel_out(b, uid, field, &hurts);
    }
    let grid = compute_reachable(b, uid, a.ap);
    let ways = ways(b, uid, field, &hurts, &grid);
    let here = harm(b, uid, field, &hurts, a.tile);
    let room = a.mount.fat_left();
    let leave = exit_harm(&ways, here, a.ap, room);
    let plan = best_shot(b, uid, &ways, here);
    let slow = reloads_slowly(a);
    if !slow && a.mount.has_perk(HORSE_ARCHERY) && !a.mount.shot_used {
        if let Some(tile) = running_shot(b, uid, field, &ways, here) {
            return ride(b, uid, &grid, tile);
        }
    }
    // With a single kind of shot left the choice is vanilla's again (`findArcherShot`), and that mostly looks for a better place.
    let tired_of_it = a.mount.shot_used && !slow && plan.is_some() && shots(a).len() < 2;
    if let Some((shot, foe, value)) = plan {
        if !tired_of_it && (!a.mount.shot_used || value >= -leave) {
            return execute_attack(b, uid, foe, &shot.profile).then_some(1);
        }
    }
    // A heavy crossbow cannot be spanned any more once the horse has moved.
    if let Some(ap) = reload_cost(b, uid).filter(|_| slow) {
        if !a.mount.shot_used || exit_harm(&ways, here, a.ap - ap, room) - leave < RELOAD_WORTH {
            return reload(b, uid);
        }
    }
    if a.mount.shot_used && here - leave >= RETREAT_GAIN {
        if let Some(tile) = retreat(b, uid, field, &ways, here) {
            return ride(b, uid, &grid, tile);
        }
    }
    if tired_of_it && b.rng.next_f32() < MOVES_ON && super::moves::walk(b, uid) {
        return Some(1);
    }
    None
}

fn ride(b: &mut FlatBattleState, uid: usize, grid: &ReachGrid, tile: i16) -> Option<u8> {
    let t = tile as usize;
    move_actor(b, uid, tile, grid.best_ap[t], grid.best_fat[t], grid.best_steps[t]).then_some(1)
}

/// `AI.getArcherPlan`: which shot at whom, with everything the rest of the turn is worth: more shots or a safer tile.
fn best_shot(b: &FlatBattleState, uid: usize, ways: &[Way], here: f32) -> Option<(Shot, usize, f32)> {
    let a = &b.actors[uid];
    let foes = targets(b, uid);
    let single = a.flags & FL_IS_XBOW != 0 || a.flags2 & FL2_HAS_FIREARM != 0;
    let mut best: Option<(Shot, usize, f32)> = None;
    for shot in shots(a) {
        let p = &shot.profile;
        let dealt = foes.iter().filter(|&&o| in_range(b, uid, a.tile, o, p)).map(|&o| {
            let blow = hurt(b, uid, o, p);
            let fire = if shot.burns { fire_damage(b, o) } else { 0.0 };
            let lethal = blow.raw >= f32::from(b.actors[o].hp) && blow.hit >= 0.45;
            let worth = (target_value(b, o, &blow) / 0.8).clamp(0.6, 1.6);
            (o, (blow.damage + fire) * blow.hit * worth * if lethal { 1.35 } else { 1.0 })
        }).max_by(|x, y| x.1.total_cmp(&y.1));
        let Some((foe, dealt)) = dealt else { continue };
        let by_fatigue = if a.uses_fatigue() { (a.fat_max - a.fat) / p.fat_cost.max(1) } else { i16::MAX };
        let most = if single { 1 } else { (a.ap / p.ap_cost.max(1)).min(by_fatigue) };
        for count in 1..=most.max(1) {
            let value = dealt * f32::from(count) - fatigue_price(a, p.fat_cost * count)
                - exit_harm(ways, here, a.ap - p.ap_cost * count, a.mount.fat_left());
            if best.as_ref().is_none_or(|x| value > x.2) {
                best = Some((shot, foe, value));
            }
        }
    }
    best
}

/// Case C of `AI.findBestPositioningOption`: two tiles away from where he started his only shot of the turn hits harder.
fn running_shot(b: &FlatBattleState, uid: usize, field: &Survey, ways: &[Way], here: f32) -> Option<i16> {
    let a = &b.actors[uid];
    let m = &a.mount;
    let start = if m.start_tile >= 0 { m.start_tile } else { a.tile };
    if a.flags & (FL_IS_BOW | FL_IS_XBOW | FL_IS_THROW) == 0 || b.map.tile_dist(start, a.tile) >= 2 {
        return None;
    }
    let shot = AttackProfile::primary_of(a);
    if shot.ap_cost > 6 || !a.can_afford_skill_fat(shot.fat_cost) || !has_usable_ammo(a) {
        return None;
    }
    let level = |tile: i16| f32::from(b.map.levels[tile as usize]);
    let standing = targets(b, uid).into_iter().filter(|&o| !m.moved && in_range(b, uid, a.tile, o, &shot))
        .map(|o| ((ai_hitchance(b, uid, o, &shot) * 100.0) as i32, shot_value(b, uid, o, &Shot { profile: shot, burns: false })))
        .max_by(|x, y| x.1.total_cmp(&y.1)).filter(|&(hit, _)| hit >= 25);
    let mut bar = 0.0;
    if let Some((hit, value)) = standing {
        let hit = hit as f32;
        if a.ap >= shot.ap_cost * 2 || (hit + f32::from(m.jolt) - STILL_JOLT) * RUNNING_SHOT_MULT <= hit {
            return None;
        }
        bar = (value * 1.05).max(1.0);
    }
    ways.iter().filter(|w| b.map.tile_dist(start, w.tile) >= 2 && a.ap - w.ap >= shot.ap_cost).filter_map(|w| {
        let nearest = field.foes.iter().map(|f| b.map.tile_dist(w.tile, f.tile)).min()?;
        if nearest <= 1 || standing.is_some() && w.harm > here || !field.foes.iter().any(|f| in_range(b, uid, w.tile, f.uid, &shot)) {
            return None;
        }
        let value = 1.25 + (level(w.tile) - level(a.tile)) * 0.20 + if nearest >= 3 { 0.25 } else { 0.0 } - w.harm * DAMAGE_VALUE;
        (value > bar).then_some((w.tile, value))
    }).max_by(|x, y| x.1.total_cmp(&y.1)).map(|(tile, _)| tile)
}

/// `AI.findArcherRetreat`: out of reach of those who come after him, but near enough to shoot next turn.
fn retreat(b: &FlatBattleState, uid: usize, field: &Survey, ways: &[Way], here: f32) -> Option<i16> {
    let a = &b.actors[uid];
    let range = AttackProfile::primary_of(a).max_r;
    ways.iter().filter(|w| here - w.harm >= RETREAT_GAIN).map(|w| {
        let nearest = field.foes.iter().filter(|f| !f.fleeing).map(|f| b.map.tile_dist(w.tile, f.tile)).min().unwrap_or(99);
        let support = field.ally_distance(b, w.tile);
        let value = here - w.harm + f32::from(b.map.levels[w.tile as usize]) * 3.0 - (nearest - range).max(0) as f32 * 6.0
            - if support < 99 { (support - 4).max(0) as f32 * 3.0 } else { 0.0 } - f32::from(w.ap) * 0.3 - mount_fatigue_price(a, w.fatigue);
        (w.tile, value)
    }).filter(|x| x.1 > 3.0).max_by(|x, y| x.1.total_cmp(&y.1)).map(|(tile, _)| tile)
}

/// `AI.findBestWheelAboutOption` for an archer held in melee, where he cannot shoot at all.
fn wheel_out(b: &mut FlatBattleState, uid: usize, field: &Survey, hurts: &[f32]) -> Option<u8> {
    let a = &b.actors[uid];
    let around = hostiles_around(b, uid, a.tile);
    let (cost, fatigue) = a.mount.wheel_cost();
    if !a.mount.can_wheel() || !(1..4).contains(&around) || a.is_rooted() || a.ap < cost {
        return None;
    }
    let (origin, left) = (a.tile, a.ap - cost);
    let room = a.mount.fat_left() - fatigue;
    let shot = shots(a).into_iter().filter(|s| s.profile.ap_cost <= left).min_by_key(|s| s.profile.ap_cost);
    let mut best: Option<(f32, i16)> = None;
    for tile in wheel_tiles(b, uid) {
        if is_bad_tile(b, uid, tile) {
            continue;
        }
        let can_shoot = shot.as_ref().is_some_and(|s| field.foes.iter().any(|f| (2..=s.profile.max_r).contains(&b.map.tile_dist(tile, f.tile))));
        let ap = if can_shoot { left - shot.as_ref().map_or(0, |s| s.profile.ap_cost) } else { left };
        let here = harm(b, uid, field, hurts, tile);
        let after = if ap >= 2 && here > 0.0 {
            let grid = reachable_from(b, uid, tile, ap);
            exit_harm(&ways(b, uid, field, hurts, &grid), here, ap, room)
        } else {
            here
        };
        let a = &b.actors[uid];
        let runs = a.mount.has_perk(HORSE_ARCHERY) && a.mount.start_tile >= 0 && b.map.tile_dist(a.mount.start_tile, tile) >= 2 && left >= 4;
        let covered = field.allies.iter().any(|x| b.map.tile_dist(x.tile, tile) <= 2);
        let value = 1.65 + around as f32 * 0.45 - 1.2 * DAMAGE_VALUE * after + if can_shoot { 0.25 } else { 0.0 } + if runs { 0.55 } else { 0.0 }
            + f32::from(b.map.levels[tile as usize] - b.map.levels[origin as usize]) * 0.15 + if covered { 0.18 } else { 0.0 };
        if value > 0.0 && best.is_none_or(|(v, _)| value > v) {
            best = Some((value, tile));
        }
    }
    best.and_then(|(_, tile)| execute_wheel(b, uid, tile).then_some(1))
}

/// Where he could ride on from another tile. The battle is as before afterwards.
fn reachable_from(b: &mut FlatBattleState, uid: usize, tile: i16, ap: i16) -> ReachGrid {
    let old = b.actors[uid].tile;
    b.occ_actor[old as usize] = -1;
    b.actors[uid].tile = tile;
    let grid = compute_reachable(b, uid, ap);
    b.actors[uid].tile = old;
    b.occ_actor[old as usize] = uid as i16;
    grid
}
