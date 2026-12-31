//! Cavalry in battle: hit and damage modifiers, shared body hits, falling off, turn hooks.
//!
//! Mirrors `pale_sovereign/mounts.nut`, `mounts_hooks.nut` and the traits of `mounts_content.nut`.
//! Charges and the mounts' own skills live in `charge.rs`.

use super::damage::{receive_hit, resolve_hit, ReceivedHit};
use super::death::check_morale;
use super::effects::{apply_direct_hp_damage, apply_unowned_damage};
use super::morale::check_morale_dir;
use super::profile::{AttackProfile, MountStrike};
use super::soul::soul_received_mult;
use crate::state::*;

/// `M.describeAttack` for a weapon skill.
#[derive(Copy, Clone)]
struct WeaponUse {
    main: bool,
    spear: bool,
    polearm: bool,
    long: bool,
    piercing: bool,
}

fn weapon_use(a: &FlatActor, p: &AttackProfile) -> Option<WeaponUse> {
    if p.is_body_attack() || p.ghost_touch || p.is_corpse_shot || p.is_vampire_bite || p.is_zombie_orc_bite
        || p.is_shield_bash || p.is_spider_bite || p.is_hyena_bite || p.is_flames()
    {
        return None;
    }
    let known = p.dmg_meta & SDMG_KNOWN != 0;
    let is_weapon = if known { p.dmg_meta & SDMG_IS_WEAPON != 0 } else { a.pri_is_wep != 0 };
    if !is_weapon {
        return None;
    }
    let main = p.slot_wep_meta & SWEP_OFFHAND_ITEM == 0;
    Some(WeaponUse {
        main,
        spear: main && a.flags2 & FL2_HAS_SPEAR_WEP != 0,
        polearm: main && a.flags & FL_HAS_POLEARM_WEP != 0,
        long: main && !p.is_ranged && is_long(a),
        piercing: if known { p.dmg_meta & SDMG_PIERCING != 0 } else { a.pri_is_pierce != 0 || p.is_puncture },
    })
}

/// `M.antiCavalryMult` / `M.ThrowingAntiCavMult` of a weapon skill, and whether the weapon is a melee polearm.
pub(crate) fn anti_cavalry(a: &FlatActor, p: &AttackProfile) -> (f32, bool) {
    weapon_use(a, p).map_or((1.0, false), |w| {
        let mult = if p.is_ranged {
            if is_anti_cav_throwing(a, p, w) { 1.25 } else { 1.0 }
        } else {
            anti_cavalry_mult(w.spear || w.polearm, w.piercing, w.long)
        };
        (mult, !p.is_ranged && w.polearm)
    })
}

/// `M.isLong`: a two-handed melee weapon that reaches two tiles.
fn is_long(a: &FlatActor) -> bool {
    let range = if a.wep_max_r > 0 { i32::from(a.wep_max_r) } else { i32::from(a.pri_max_r) };
    a.is_2h() && range == 2
}

/// `M.getMainhandMelee(a) != null`.
pub(super) fn mainhand_hit(a:&FlatActor,p:&AttackProfile)->bool {
    weapon_use(a,p).is_some_and(|w| w.main)
}

pub(super) fn has_mainhand_melee(a: &FlatActor) -> bool {
    a.pri_is_wep != 0 && !a.is_ranged() && a.disarm_turns == 0
}

/// `M.isBracing`: on foot behind a spear or a polearm. Lances do not count.
fn is_bracing(a: &FlatActor) -> bool {
    !a.mount.is_cavalry() && has_mainhand_melee(a) && !a.lance.held
        && (a.flags2 & FL2_HAS_SPEAR_WEP != 0 || a.flags & FL_HAS_POLEARM_WEP != 0)
}

/// Living same-layer enemies around a tile; height and control zones do not matter.
pub(crate) fn hostiles_around(b: &FlatBattleState, uid: usize, tile: i16) -> i32 {
    hostiles_around_layer(b, b.actors[uid].side, tile, b.actors[uid].is_airborne())
}

/// Living enemies on `airborne` layer around `tile`.
pub(crate) fn hostiles_around_layer(b: &FlatBattleState, side: u8, tile: i16, airborne: bool) -> i32 {
    neighbors(b, tile)
        .filter(|&o| b.actors[o].side != side && b.actors[o].is_airborne() == airborne)
        .count() as i32
}

/// Living actors next to `tile`, in direction order.
pub(super) fn neighbors(b: &FlatBattleState, tile: i16) -> impl Iterator<Item = usize> + '_ {
    let row = if tile >= 0 { b.map.neighbors[tile as usize] } else { [-1; 6] };
    row.into_iter().filter(|&t| t >= 0).map(|t| b.occ_actor[t as usize]).filter(|&o| o >= 0)
        .map(|o| o as usize).filter(|&o| b.actors[o].alive())
}

/// `M.isStartledAt`: a grounded horse or Pegasus within two tiles of an enemy grounded camel (§2.8).
pub(crate) fn is_startled_at(b: &FlatBattleState, uid: usize, tile: i16) -> bool {
    is_startled_at_layer(b, uid, tile, b.actors[uid].is_airborne())
}

pub(crate) fn is_startled_at_layer(b: &FlatBattleState, uid: usize, tile: i16, airborne: bool) -> bool {
    let a = &b.actors[uid];
    !airborne
        && matches!(a.mount.family, MountFamily::Horse | MountFamily::Pegasus)
        && b.actors[..b.n_actors].iter().any(|o| {
            o.mount.riding
                && !o.is_airborne()
                && o.mount.family == MountFamily::Camel
                && o.side != a.side
                && o.alive_on_map()
                && b.map.tile_dist(o.tile, tile) <= 2
        })
}

/// `M.getMountedBonus` at a tile: `(reach, melee defense)`.
pub(super) fn mounted_bonus_at(b: &FlatBattleState, uid: usize, tile: i16) -> (i32, i32) {
    let (mut reach, defense) = b.actors[uid].mount.bog(hostiles_around(b, uid, tile));
    if reach > 0 && is_startled_at(b, uid, tile) {
        reach -= 1;
    }
    (reach, defense)
}

/// Riding reach right now minus what the live stats already hold.
pub(super) fn reach_delta(b: &FlatBattleState, uid: usize) -> i32 {
    let a = &b.actors[uid];
    if !a.mount.riding {
        return 0;
    }
    let reach = if has_mainhand_melee(a) { mounted_bonus_at(b, uid, a.tile).0 } else { 0 };
    reach - i32::from(a.mount.baked_reach)
}

/// Corrections to a melee attack in which either side rides.
#[derive(Copy, Clone, Default)]
pub(super) struct DuelMods {
    pub atk_reach: i32,
    pub tgt_reach: i32,
    /// Flat melee defense of the target.
    pub defense: i32,
    /// Melee skill of the attacker.
    pub skill: f32,
    /// Hit chance in percentage points, outside the attacker's multipliers: spear, interception, hunt and pincer.
    pub hit: [f32; 4],
}

pub(super) fn duel_mods(b: &FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile) -> DuelMods {
    let (a, t) = (&b.actors[atk], &b.actors[tgt]);
    let mut out = DuelMods::default();
    if !a.mount.is_cavalry() && !t.mount.is_cavalry() && !a.mount.grave_ride {
        return out;
    }
    let weapon = weapon_use(a, prof);
    let braced = is_bracing(t);
    let ignored = braced || weapon.is_some_and(|w| w.spear) && t.mount.is_cavalry();
    let main_melee = weapon.is_some_and(|w| w.main) && !prof.is_ranged;
    if a.mount.riding {
        let reach = if main_melee && !ignored { mounted_bonus_at(b, atk, a.tile).0 } else { 0 };
        out.atk_reach = reach - i32::from(a.mount.baked_reach);
    } else if a.mount.wolfrider && ignored {
        out.atk_reach = -1;
    }
    if t.mount.riding {
        let (reach, defense) = mounted_bonus_at(b, tgt, t.tile);
        let reach = if has_mainhand_melee(t) && !is_bracing(a) { reach } else { 0 };
        out.tgt_reach = reach - i32::from(t.mount.baked_reach);
        out.defense = defense - i32::from(t.mount.baked_def);
    } else if t.mount.wolfrider && is_bracing(a) {
        out.tgt_reach = -1;
    }
    if t.mount.is_cavalry() {
        if let Some(w) = weapon {
            if w.spear && w.piercing {
                out.hit[0] = 5.0;
            }
            if w.polearm && t.mount.exposed && !a.mount.is_cavalry() {
                out.hit[1] = 10.0;
            }
        }
    }
    if a.mount.riding {
        if pokes_too_close(b, atk, tgt, prof) {
            out.skill += b.lance_rules.close_hit;
        }
        out.hit[2] = hunt_bonus(a, t);
        if prof.pincer > 0 {
            let (hit, ignore) = if prof.pincer >= 2 { (10, 50) } else { (5, 25) };
            let shield = if prof.use_shield { t.shield_live_def().0 } else { 0 }
                + t.shield_wall_bonus(crate::hex::adj_shieldwall_allies(b, tgt));
            out.hit[3] = (hit + shield.max(0) * ignore / 100) as f32;
        }
    }
    if a.mount.grave_ride && is_poisoned(t) {
        out.skill += 5.0;
    }
    out
}

/// From the saddle a lance is too long for the enemy next to the horse, unless a charge drives it.
fn pokes_too_close(b: &FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile) -> bool {
    prof.is_lance_thrust() && prof.couched == 0 && b.map.tile_dist(b.actors[atk].tile, b.actors[tgt].tile) == 1
}

/// The first attack of a turn against a routed enemy.
fn hunt_bonus(a: &FlatActor, t: &FlatActor) -> f32 {
    if !a.mount.hunt_used && t.morale == MORALE_FLEEING { 5.0 } else { 0.0 }
}

/// Hit chance points of a shot from the saddle.
pub(super) fn shot_hit(b: &FlatBattleState, atk: usize, tgt: usize) -> [f32; 3] {
    let a = &b.actors[atk];
    if !a.mount.riding {
        return [0.0; 3];
    }
    let [jolt, archery] = a.mount.shot_modifiers_for_layer(a.is_airborne());
    [jolt, archery, hunt_bonus(a, &b.actors[tgt])]
}

fn is_poisoned(t: &FlatActor) -> bool {
    t.poison_turns > 0 || t.spider_poison_turns > 0 || t.corpse_poison_turns > 0 || t.undead_poison_turns > 0
        || t.mount.venom_turns > 0 || t.soul.venom > 0
}

fn is_bleeding(t: &FlatActor) -> bool {
    t.bleed_stacks > 0 || t.mount.mounted_bleed_ticks > 0
}

/// `M.isAntiCavalryThrowing`: `actives.throw_javelin` and `actives.throw_spear` (+25% vs cavalry).
fn is_anti_cav_throwing(a: &FlatActor, p: &AttackProfile, w: WeaponUse) -> bool {
    if !p.is_ranged || !w.main {
        return false;
    }
    if p.sec_flags & SEC_FL_SHIELD_BREAK != 0 {
        return true;
    }
    if a.flags & FL_IS_THROW == 0 {
        return false;
    }
    if p.dmg_meta & SDMG_KNOWN != 0 {
        p.dmg_meta & SDMG_PIERCING != 0
    } else {
        a.pri_is_pierce != 0 && p.sec_flags & SEC_FL_BLUNT_DMG == 0
    }
}

/// `DamageTotalMult` factors of cavalry, stances and first blows.
pub(super) fn mount_attack_mult(b: &FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile) -> f32 {
    let (a, t) = (&b.actors[atk], &b.actors[tgt]);
    let mut mult = 1.0;
    // `effects.spearwall` halves every attack outside the owner's turn; bracing and spearwall vs cavalry pay that back.
    if a.effects & EFF_SPEARWALL != 0 && !prof.brace
        && !(prof.spearwall_reaction && t.mount.is_cavalry())
        && if b.active_uid >= 0 { b.active_uid != atk as i16 } else { prof.is_free_counter || prof.spearwall_reaction }
    {
        mult *= 0.5;
    }
    if a.side != t.side {
        if a.mount.death_ride_ready { mult *= 1.3; }
        if a.mount.death_charge_ready { mult *= 1.3; }
    }
    let weapon = weapon_use(a, prof);
    let cavalry = t.mount.is_cavalry();
    if cavalry {
        if !prof.is_ranged {
            if let Some(w) = weapon {
                mult *= anti_cavalry_mult(w.spear || w.polearm, w.piercing, w.long);
                if prof.dive_reaction && is_bracing(a) {
                    if prof.spearwall_reaction {
                        mult *= DIVE_SPEARWALL_MULT / SPEARWALL_MULT;
                    } else if prof.brace {
                        mult *= DIVE_BRACE_MULT / BRACE_MULT;
                    }
                }
                if (prof.brace || prof.spearwall_reaction) && t.mount.riding && t.mount.blocks_spears && t.mount.saddle > 0 {
                    mult *= 0.75;
                }
            }
        } else if let Some(w) = weapon {
            if is_anti_cav_throwing(a, prof, w) {
                mult *= 1.25;
            }
        }
    }
    if a.mount.grave_ride && a.side != t.side {
        if weapon.is_some_and(|w| w.spear || w.polearm) && (cavalry || t.mount.large_monster) {
            mult *= 1.15;
        }
        if !prof.is_ranged && is_poisoned(t) {
            mult *= 1.10;
        }
    }
    if a.mount.riding {
        if pokes_too_close(b, atk, tgt, prof) {
            mult *= b.lance_rules.close_damage;
        }
        if prof.is_ranged && weapon.is_some() {
            if is_running_shot(b, a) {
                mult *= RUNNING_SHOT_MULT;
            }
            if a.mount.family == MountFamily::Raptor && (a.flags & (FL_IS_BOW | FL_IS_THROW)) != 0 {
                mult *= 1.05;
            }
        }
        if prof.mount_strike != MountStrike::None {
            if a.mount.breed == MountBreed::TamedDirewolf && is_bleeding(t) { mult *= 1.25; }
        } else if a.mount.breed == MountBreed::IronmaneBoar && !prof.is_ranged
            && i32::from(a.mount.dur) * 2 < i32::from(a.mount.dur_max)
        {
            mult *= 1.10;
        }
    }
    mult
}

/// `M.isRunningShot`: the rider covered two tiles and stands two tiles from the start.
fn is_running_shot(b: &FlatBattleState, a: &FlatActor) -> bool {
    let m = &a.mount;
    m.has_perk(HORSE_ARCHERY) && !m.shot_used && a.flags & (FL_IS_BOW | FL_IS_XBOW | FL_IS_THROW) != 0
        && m.start_tile >= 0 && m.own_tile >= 0
        && b.map.tile_dist(m.start_tile, m.own_tile) >= 2 && b.map.tile_dist(m.start_tile, a.tile) >= 2
}

/// What one attack roll carries over to its hit.
#[derive(Copy, Clone, Default)]
pub(super) struct FirstBlows {
    pub death_ride: bool,
    pub death_charge: bool,
    /// A body hit makes the target's hellfire destrier burn the attacker.
    pub burned: bool,
}

fn is_hellfire(a: &FlatActor) -> bool {
    a.mount.riding && a.mount.breed == MountBreed::HellfireDestrier
}

/// Everything a rolled attack uses up, hit or miss.
pub(super) fn spend_first_blows(b: &mut FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile) -> FirstBlows {
    let hostile = b.actors[atk].side != b.actors[tgt].side;
    let fleeing = b.actors[tgt].morale == MORALE_FLEEING;
    let mut first = FirstBlows { burned: is_hellfire(&b.actors[tgt]) && !prof.is_ranged && atk != tgt, ..FirstBlows::default() };
    let m = &mut b.actors[atk].mount;
    if m.riding {
        m.hunt_used |= fleeing;
        m.shot_used |= prof.is_ranged;
    }
    if hostile {
        first.death_ride = std::mem::take(&mut m.death_ride_ready);
        first.death_charge = std::mem::take(&mut m.death_charge_ready);
    }
    first
}

/// Effects of a landed attack that belong to riders, mounts and first blows.
pub(super) fn after_hit(b: &mut FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile, is_head: bool, first: FirstBlows) {
    if prof.is_handgonne {
        singe_spider(b, tgt);
    }
    if b.actors[tgt].alive() && b.actors[tgt].hp > 0 {
        let breed = b.actors[atk].mount.breed;
        let t = &mut b.actors[tgt];
        if first.death_ride && t.morale != MORALE_IGNORE && t.morale > MORALE_FLEEING {
            super::morale::drop_morale(b, tgt, MORALE_FLEEING);
        }
        if first.death_charge {
            b.stagger(tgt);
        }
        let t = &mut b.actors[tgt];
        match (prof.mount_strike, breed) {
            (MountStrike::Bite, MountBreed::UndeadDirewolf) => {
                if t.mount.direwolf_turns == 0 { t.add_init_base(-20); }
                t.mount.direwolf_turns = 1;
            }
            (MountStrike::Venom, _) if t.perks2 & PERK2_IMM_POISON == 0 && !t.is_undead() => {
                if t.mount.venom_turns == 0 { t.add_init_base(-15); }
                t.mount.venom_turns = 2;
            }
            _ => {}
        }
    } else if prof.mount_strike == MountStrike::Bite && prof.ap_cost > 0 {
        grant_free_bite(&mut b.actors[atk]);
    }
    if first.burned && !is_head {
        reflect_hellfire(b, tgt, atk);
    }
}

fn reflect_hellfire(b: &mut FlatBattleState, rider: usize, attacker: usize) {
    let a = &b.actors[attacker];
    if a.alive() && a.effects2 & EFF2_IMM_FIRE == 0 {
        let damage = if b.expected_afterstate_mode { 14 } else { b.rng.randint(10, 18) };
        burn(b, rider, attacker, damage, 0.25);
    }
}

pub(super) fn grant_free_bite(a: &mut FlatActor) {
    let m = &mut a.mount;
    if m.riding && m.breed == MountBreed::FrenziedHellwolf && !m.free_bite_used {
        m.free_bite = true;
        m.free_bite_used = true;
    }
}

/// `MSU.Class.WeightedContainerDamageType` of a handgonne: burning against piercing.
const HANDGONNE_FIRE: f32 = 0.25;

/// Chance that a hit counts as fire (`M.isFireHit`): a handgonne rolls one of its two damage types.
pub(super) fn fire_chance(prof: &AttackProfile) -> f32 {
    if prof.is_handgonne { HANDGONNE_FIRE } else { 0.0 }
}

/// `M.getHolyMountMult`: consecrated weapons and crusaders hurt an undead mount more. What they gain against an
/// undead rider is in the hit already.
fn holy_loss(a: &FlatActor, t: &FlatActor, prof: &AttackProfile, main_weapon: bool) -> f32 {
    if !t.mount.undead {
        return 1.0;
    }
    let counted = t.is_crusader_undead_target();
    let blessed = main_weapon && a.soul.consecrated_weapon;
    let bane = a.effects2 & EFF2_CRUS_BANE_UNDEAD != 0;
    let mult = if if bane { !counted } else { blessed } { 1.25 } else { 1.0 };
    if counted {
        return mult;
    }
    let aura = match a.crusader_aura_tier { 0 => 1.0, 4 => 1.15, _ => 1.10 };
    mult * aura * if blessed && prof.couched > 0 && a.lance.holy { 1.15 } else { 1.0 }
}

/// `M.getUnperkedHit` + `M.split` for a hit on a rider's body. `burning`: how much of it counts as fire.
pub(super) fn share_hit(
    b: &FlatBattleState, attacker: usize, target: usize, prof: &AttackProfile, hit: &ReceivedHit,
    hp: i32, wear: i32, fixed: bool, burning: f32,
) -> Option<SplitOutput> {
    let m = &b.actors[target].mount;
    if !m.riding
        || m.dur <= 0
        || prof.ghost_touch
        || prof.is_soul_strike
        || prof.is_flames()
        || prof.mount_strike == MountStrike::DragonBreath
    {
        return None;
    }
    let a = &b.actors[attacker];
    let weapon = weapon_use(a, prof).filter(|_| !fixed);
    let kind = if prof.is_slay_mount() {
        HitKind::Slay
    } else if !prof.is_ranged && weapon.is_some_and(|w| w.main && (w.spear || w.polearm)) && is_bracing(a) {
        if prof.spearwall_reaction {
            if prof.dive_reaction { HitKind::DiveSpearwall } else { HitKind::Spearwall }
        } else if prof.dive_reaction {
            HitKind::DiveBrace
        } else {
            HitKind::Brace
        }
    } else {
        HitKind::Normal
    };
    let type_mult = if !fixed && prof.is_handgonne {
        let p_mult = if m.skeletal_piercing { 0.33 } else { 1.0 };
        burning * m.fire_loss + (1.0 - burning) * p_mult
    } else {
        let sk_mult = if m.skeletal_piercing && !fixed {
            let is_piercing = if prof.dmg_meta & SDMG_KNOWN != 0 {
                (prof.dmg_meta & SDMG_PIERCING) != 0
            } else {
                a.pri_is_pierce != 0 || prof.is_puncture
            };
            if is_piercing {
                if prof.is_ranged { 0.33 } else { 0.50 }
            } else {
                1.0
            }
        } else {
            1.0
        };
        sk_mult * (1.0 + burning * (m.fire_loss - 1.0))
    };
    let holy = if fixed { 1.0 } else { holy_loss(a, &b.actors[target], prof, weapon.is_some_and(|w| w.main)) };
    let (raw_hp, raw_wear) = hit.unperked(hp, wear, fixed);
    let wing_exposed = b.actors[target].is_airborne() && prof.is_ranged && !fixed;
    let wing_floor = if wing_exposed {
        mount_floor(raw_hp as f32 * m.share * 0.01 * 1.25)
            .max(mount_floor(hit.raw * m.share * 0.01 * 0.75))
            .max(0)
    } else {
        0
    };
    let loss_mult = if wing_exposed {
        type_mult * holy
    } else {
        (if prof.is_ranged && !fixed { m.ranged_loss } else { 1.0 }) * type_mult * holy
    };
    let mut loss_pct = 100 + i32::from(m.traits.physical);
    if prof.dmg_meta & (SDMG_CUTTING | SDMG_PIERCING) != 0 || prof.is_puncture {
        loss_pct += i32::from(m.traits.slash);
    }
    if matches!(kind, HitKind::Brace | HitKind::Spearwall | HitKind::DiveBrace | HitKind::DiveSpearwall) {
        loss_pct += i32::from(m.traits.intercept);
    }
    let mut out = split(&SplitInput {
        hp, wear, raw_hp, raw_wear,
        share: m.share,
        durability: m.dur.into(),
        saddle: m.saddle.into(),
        direct: hit.direct,
        kind,
        loss_mult: loss_mult * (loss_pct as f32 * 0.01),
        wing_floor,
    });
    m.traits.wear_after_split(&mut out, i32::from(m.dur));
    Some(out)
}

/// Takes the mount's part out of a body hit and returns the rider's `(hitpoints, armor wear)`.
/// `scale` is the chance that the hit happens (expected play), else 1.
pub(super) fn absorb(
    b: &mut FlatBattleState, attacker: usize, target: usize, prof: &AttackProfile, hit: &ReceivedHit,
    hp: i32, wear: i32, fixed: bool, scale: f32,
) -> (i32, i32) {
    if prof.is_flames() {
        scorch(b, target, hit.raw, hit.direct, hp + wear);
        return (hp, wear);
    }
    let burning = match fire_chance(prof) {
        chance if chance <= 0.0 || scale < 1.0 || b.expected_afterstate_mode => chance,
        chance => f32::from(b.rng.randint(1, 100) as f32 <= chance * 100.0),
    };
    let Some(out) = share_hit(b, attacker, target, prof, hit, hp, wear, fixed, burning) else { return (hp, wear) };
    let scale = if b.actors[target].soul.has(SOUL_ROYAL_GRYPHON) { scale * 0.90 } else { scale };
    wear_mount(&mut b.actors[target].mount, out.durability_loss, out.saddle_share + out.saddle_block, scale);
    super::flight::check_wing_injury(b, target);
    (out.rider_hp, out.rider_wear)
}

/// Damage range of the mount's own bite.
pub(super) fn strike_damage(a: &FlatActor, prof: &AttackProfile) -> Option<(i32, i32)> {
    let tier = i32::from(a.mount.tier);
    if let Some(skill)=FrontSkill::from_ssid(prof.front_id) {
        let bounds=match skill {
            FrontSkill::OrcShamanTotemGaze=>[24,36],
            FrontSkill::OrcFlayerRend if prof.later_hit=>[
                (a.dmg_min+i16::from(a.front.off_delta[0])).max(0),
                (a.dmg_max+i16::from(a.front.off_delta[1])).max(0)],
            FrontSkill::MountMammothSweep if tier==4=>[38,54],
            _=>skill.data().damage,
        };
        if bounds[1]>0 {return Some((bounds[0].into(),bounds[1].into()));}
    }
    match prof.mount_strike {
        MountStrike::None => None,
        MountStrike::Bite => Some((20 + 10 * tier, 40 + 10 * tier)),
        MountStrike::Venom if tier >= 3 => Some((45, 65)),
        MountStrike::Venom => Some((35, 55)),
        MountStrike::DragonBreath => Some((42, 58)),
        MountStrike::WyvernSpit if a.mount.riding => Some(match tier {4..=i32::MAX=>(38,52),3=>(32,44),_=>(26,36)}),
        MountStrike::WyvernSpit => Some(if prof.dir_mult>0.32 {(34,50)} else {(24,36)}),
        MountStrike::VultureEmber => Some((24,36)),
        MountStrike::TailSting => Some(if prof.dir_mult>0.30 {(48,68)}else{(34,50)}),
    }
}

fn wear_mount(m: &mut MountState, durability: i32, saddle: i32, scale: f32) {
    let scaled = |v: i32| if scale >= 1.0 { v } else { (v as f32 * scale).round() as i32 } as i16;
    m.dur = (m.dur - scaled(durability)).max(0);
    if m.saddle > 0 {
        m.saddle = (m.saddle - scaled(saddle)).max(0);
        if m.saddle == 0 {
            m.saddle_broke();
        }
    }
}

/// After the rider's own damage settled: a dead mount throws its rider off (with 100% Full fall damage if airborne, §2.6).
pub(super) fn settle(b: &mut FlatBattleState, uid: usize) {
    let a = &mut b.actors[uid];
    if a.mount.baked_brav > 0 && a.mount.saddle <= 0 {
        a.brav -= i16::from(a.mount.baked_brav);
        a.mount.baked_brav = 0;
    }
    let a = &b.actors[uid];
    if a.mount.riding && a.mount.dur <= 0 && a.alive() && a.hp > 0 {
        if a.is_airborne() {
            super::flight::apply_aerial_mount_death_fall(b, uid);
        }
        if b.actors[uid].alive() && b.actors[uid].hp > 0 && b.actors[uid].mount.riding {
            dismount(b, uid);
        }
    }
}

/// A hit without an attack roll (`M.makeHit`): impact, trample, armor spikes.
pub(super) fn fixed_hit(b: &mut FlatBattleState, attacker: usize, target: usize, damage: i32, direct: f32, injures: bool) {
    if damage <= 0 || !b.actors[target].alive() {
        return;
    }
    let prof = AttackProfile { max_r: 1, min_r: 1, dmg_meta: SDMG_KNOWN | SDMG_BLUNT, ..AttackProfile::default() };
    strike_body(b, attacker, target, [damage as f32; 2], direct, &prof, injures, None);
}

pub(super) fn ram_hit(b:&mut FlatBattleState,attacker:usize,target:usize,damage:i32,dive:bool) {
    if damage<=0 || !b.actors[target].alive(){return;}
    let holy=matches!((b.actors[attacker].mount.breed,dive),
        (MountBreed::Unicorn,false)|(MountBreed::SanctumGryphon,true));
    let prof=AttackProfile{max_r:1,min_r:1,dmg_meta:SDMG_KNOWN|SDMG_BLUNT,..Default::default()};
    let mount=&b.actors[attacker].mount;
    let mut armor=damage as f32;
    if mount.family==MountFamily::Mammoth {
        armor*=1.40;
        if mount.mammoth_trait(MountState::SIEGE_TUSKS) {armor*=1.15;}
        if mount.mammoth_trait(MountState::SPIKES) {
            super::elements::strip(b,Some(attacker),target,false,20);
        }
    }
    strike_body(b,attacker,target,[damage as f32,armor],0.2,&prof,true,Some(holy));
}

/// `HitInfo` of an explosion: `damage` to hitpoints and to armor, on the body.
pub(super) fn blast(b: &mut FlatBattleState, attacker: usize, target: usize, damage: [f32; 2], direct: f32) {
    if b.actors[target].alive() {
        strike_body(b, attacker, target, damage, direct, &untyped(), true, None);
    }
}

fn strike_body(b: &mut FlatBattleState, attacker: usize, target: usize, damage: [f32; 2], direct: f32, prof: &AttackProfile, injures: bool, ram:Option<bool>) {
    let extra = b.doom_guidance_mult(target, Some(attacker), false) * soul_received_mult(b, target, attacker);
    let (hit, mut hp, wear) = {
        let (t, a) = (&b.actors[target], &b.actors[attacker]);
        let hit = receive_hit(t, a, prof, false, damage[0], damage[1], direct, extra);
        let (hp, wear) = resolve_hit(t, a, prof, false, &hit);
        (hit, hp, wear)
    };
    let remaining = i32::from(b.actors[target].body_arm) - wear;
    if remaining <= 0 && hit.pierce < 1.0 {
        // `restoreFraction`
        let whole = hit.reg * hit.pierce + (hit.reg * (1.0 - hit.pierce) - wear as f32).max(0.0);
        hp = hp.max(mount_floor(whole));
    }
    let (hp, wear) = absorb(b, attacker, target, prof, &hit, hp, wear, true, 1.0);
    let burned = is_hellfire(&b.actors[target]);
    if b.actors[attacker].elem.enabled() || b.actors[target].elem.enabled() {
        let seq=super::elements::begin_action(b);
        let (hp,wear,loss)=super::elements::fixed_packet(b,attacker,target,damage[0],(hp,wear),ram);
        land_direct(b,attacker,target,hp,wear,injures);
        super::elements::after(b,super::elements::Impact::strike(attacker,target,false,prof),&loss,seq);
    } else {
        land_direct(b, attacker, target, hp, wear, injures);
    }
    if burned {
        reflect_hellfire(b, target, attacker);
    }
}

/// Damage that ignores armor and mount: soul damage and falls. `from_skill`: it belongs to an attack skill.
pub(super) fn pierce(b: &mut FlatBattleState, attacker: usize, target: usize, amount: i32, from_skill: bool) {
    if amount <= 0 || !b.actors[target].alive() {
        return;
    }
    let (t, a) = (&b.actors[target], &b.actors[attacker]);
    let extra = b.doom_guidance_mult(target, Some(attacker), false) * soul_received_mult(b, target, attacker);
    let taken = receive_hit(t, a, &untyped(), false, amount as f32, 0.0, 1.0, extra).reg;
    let burned = from_skill && is_hellfire(t);
    land_direct(b, attacker, target, taken.round() as i32, 0, false);
    if burned {
        reflect_hellfire(b, target, attacker);
    }
}

/// A melee hit without a damage type.
fn untyped() -> AttackProfile {
    AttackProfile { max_r: 1, min_r: 1, dmg_meta: SDMG_KNOWN, ..AttackProfile::default() }
}

/// The target as a hit sees it that these perks do not answer to.
fn without_perks(t: &FlatActor, perks: u64) -> FlatActor {
    let mut bare = *t;
    bare.perks &= !perks;
    bare.mount.perk_recv = [1.0; 3];
    bare
}

/// `HitInfo` of pure fire on one body, which no skill deals: Nimble, Poise and Man of Steel do not answer to it,
/// nor does the melee damage multiplier. The rider keeps the whole burn, the mount suffers beside him.
pub(super) fn burn(b: &mut FlatBattleState, source: usize, target: usize, damage: i32, direct: f32) {
    let extra = b.doom_guidance_mult(target, Some(source), false) * soul_received_mult(b, target, source);
    let mut bare = without_perks(&b.actors[target], PERK_NIMBLE | PERK_POISE | PERK_MAN_OF_STEEL);
    bare.recv_melee = 1.0;
    let raw = damage as f32 * bare.recv_fire;
    let a = &b.actors[source];
    let regular = raw * bare.hide().factor(DamageKind::Burning, false);
    let hit = receive_hit(&bare, a, &untyped(), false, regular, damage as f32, direct, extra);
    let (hp, wear) = resolve_hit(&bare, a, &untyped(), false, &hit);
    scorch(b, target, raw, direct, hp + wear);
    land_direct(b, source, target, hp, wear, false);
}

/// The mount's side of a hit that is nothing but fire.
pub(super) fn scorch(b: &mut FlatBattleState, target: usize, regular: f32, direct: f32, lost: i32) {
    let m = b.actors[target].mount;
    if !m.riding || m.dur <= 0 {
        return;
    }
    let shell = m.obsidian_shell && m.saddle > 0;
    if (m.giant_spider || (m.fire_loss > 0.0 && m.fire_loss != 1.0)) && m.rider != RiderKind::Spectral {
        let raw = regular.round() as i32;
        let mut out = split(&SplitInput {
            hp: 0, wear: 0, raw_hp: raw, raw_wear: 0, share: m.share, durability: m.dur.into(),
            saddle: m.saddle.into(), direct, kind: HitKind::Normal, loss_mult: m.fire_loss, wing_floor: 0,
        });
        m.traits.wear_after_split(&mut out, i32::from(m.dur));
        let dur_loss = if shell { out.durability_loss * 3 / 4 } else { out.durability_loss };
        let share = if b.actors[target].soul.has(SOUL_ROYAL_GRYPHON) { 0.9 } else { 1.0 };
        wear_mount(&mut b.actors[target].mount, dur_loss, out.saddle_share + out.saddle_block, share);
        super::flight::check_wing_injury(b, target);
    }
    if lost > 0 && !shell {
        singe_spider(b, target);
    }
}

/// Spiders shy from fire: any burn that hurts costs five more points of durability.
pub(super) fn singe_spider(b: &mut FlatBattleState, target: usize) {
    let a = &mut b.actors[target];
    if a.mount.riding && a.mount.dur > 0 && a.mount.family == MountFamily::Spider && !(a.mount.obsidian_shell && a.mount.saddle > 0) && a.effects2 & EFF2_IMM_FIRE == 0 {
        wear_mount(&mut a.mount, 5, 0, 1.0);
    }
}

fn land_direct(b: &mut FlatBattleState, attacker: usize, target: usize, hp: i32, wear: i32, injures: bool) {
    let before = b.actors[target].hp;
    b.actors[target].body_arm = (b.actors[target].body_arm - wear as i16).max(0);
    if b.actors[attacker].side == 0 { b.p_dmg += wear } else { b.e_dmg += wear }
    apply_direct_hp_damage(b, attacker, target, hp as i16);
    let t = &mut b.actors[target];
    if !t.alive() || t.hp <= 0 {
        return;
    }
    if injures && hp >= 10 && before > 0 && t.effects & EFF_GHOST_RACIAL == 0 && t.perks2 & PERK2_IMM_INJURY == 0
        && t.injury_count < 3 && hp as f32 / f32::from(before) >= 0.25
    {
        t.consume_blunt_injury(false);
    }
    if hp >= 15 {
        let difficulty = (-40.0 * (1.0 - t.hp_pct())).round() as i32;
        check_morale(b, target, difficulty);
    }
    settle(b, target);
}

/// Hook, repel and other forced movement. `true` when the target rides: the rider stays on his tile.
pub(super) fn resolve_pull(b: &mut FlatBattleState, uid: usize) -> bool {
    let m = &mut b.actors[uid].mount;
    if !m.is_solid() {
        return false;
    }
    if i32::from(m.dur) * 100 >= i32::from(m.pull_threshold) * i32::from(m.dur_max) {
        m.dur -= m.dur.min(m.pull_loss);
        if m.dur > 0 {
            return true;
        }
    }
    dismount(b, uid);
    true
}

/// A push or pull that has somewhere to go. `true`: the target rides and keeps his tile.
pub fn held_in_saddle(b: &mut FlatBattleState, uid: usize) -> bool {
    if !b.actors[uid].mount.is_solid() {
        return false;
    }
    b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    resolve_pull(b, uid)
}

/// Weapon skills cost one more action point in the saddle, shots a quarter more fatigue.
fn tax_weapons(a: &mut FlatActor, riding: bool) {
    let combat = a.mount.has_perk(HORSE_COMBAT);
    let archery = a.mount.has_perk(HORSE_ARCHERY) || a.mount.ranged_tax_free;
    let reprice = |ap: i8| if ap <= 0 { ap } else if riding { ap + 1 } else { (ap - 1).max(1) };
    let share = if a.mount.foot.shot_share > 0.0 { a.mount.foot.shot_share } else { 0.8 };
    let share = if riding { 1.0 / share } else { share };
    let shot = |fat: i8| (f32::from(fat) * share - 0.01).ceil().max(0.0) as i8;
    let primary = a.primary_attack_slot_idx();
    for i in 0..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS) {
        let slot = a.skill_slots[i];
        if matches!(slot.ssid, SSID_THROW_NET | SSID_RF_NET_PULL)
            || slot.ssid == SSID_RIPOSTE && !combat
            || matches!(slot.ssid, SSID_RELOAD | SSID_RELOAD_HANDGONNE) && !archery
        {
            a.skill_slots[i].ap_cost = reprice(slot.ap_cost as i8) as _;
            continue;
        }
        // The mentor's staff is exempt.
        if slot.flags & SSLOT_FL_ATK == 0 || a.slot_dmg_meta[i] & SDMG_IS_WEAPON == 0 || slot.ssid == SSID_PALE_SOUL_STRIKE {
            continue;
        }
        let main = a.slot_wep_meta[i] & SWEP_OFFHAND_ITEM == 0;
        let ranged = slot.flags & SSLOT_FL_RANGED != 0;
        if !main || !(if ranged { archery } else { combat }) {
            a.skill_slots[i].ap_cost = reprice(slot.ap_cost as i8) as _;
        }
        if main && ranged {
            if a.slot_fat_raw[i] >= 0.0 {
                a.slot_fat_raw[i] *= share;
                a.price_fatigue(i);
            } else {
                a.skill_slots[i].fat_cost = shot(slot.fat_cost as i8) as _;
            }
        }
    }
    if a.pri_is_wep != 0 {
        if !(if a.is_ranged() { archery } else { combat }) {
            a.pri_ap = reprice(a.pri_ap);
        }
        if a.is_ranged() {
            a.pri_fat = match primary {
                Some(i) => a.skill_slots[i].fat_cost as i8,
                None => shot(a.pri_fat),
            };
        }
    }
}

/// Swaps the movement table in use with the one kept in `mount.foot`.
fn swap_movement(a: &mut FlatActor) {
    if !a.mount.foot.known {
        return;
    }
    let mut foot = a.mount.foot;
    std::mem::swap(&mut a.mv_ap, &mut foot.mv_ap);
    std::mem::swap(&mut a.mv_fat, &mut foot.mv_fat);
    std::mem::swap(&mut a.level_fat_cost, &mut foot.level_fat);
    let n = foot.mv_by_type.len();
    a.mv_by_type[..n].swap_with_slice(&mut foot.mv_by_type);
    a.mount.foot = foot;
}

/// `M.dismount`, or the dissolution of a spectral mount.
pub(super) fn dismount(b: &mut FlatBattleState, uid: usize) {
    let rules = b.lance_rules;
    let a = &mut b.actors[uid];
    if !a.mount.riding {
        return;
    }
    let m = a.mount;
    a.reach = (a.reach - m.baked_reach).max(0);
    if a.raw_reach >= 0 {
        a.raw_reach = (a.raw_reach - m.baked_reach).max(0);
    }
    let ranged=if m.family==MountFamily::Mammoth {5}else{10};
    a.add_flat_defense(-i16::from(m.baked_def) - m.blood[1], ranged - m.blood[2]);
    a.add_flat_skill(-m.blood[0], 0);
    a.brav -= m.blood[3];
    a.brav -= i16::from(m.baked_brav);
    a.add_init_base(-m.foot.initiative);
    tax_weapons(a, false);
    swap_movement(a);
    std::mem::swap(&mut a.mass, &mut a.alternate_mass);
    a.mount.riding = false;
    a.grip_lance(&rules, false);
    a.mount.dur = 0;
    if a.mount.foot.spearwall {
        a.skills |= SK_SPEARWALL;
    }
    a.mount.baked_reach = 0;
    a.mount.baked_def = 0;
    a.mount.baked_brav = 0;
    if m.rider == RiderKind::Spectral {
        if !m.temporary {
            a.mount.reform_turns = 3;
        }
    } else {
        if !m.keep_ap {
            a.ap = 0;
            a.unhorsed = true;
        }
    }
    if m.rider != RiderKind::Spectral && !m.no_daze && !m.has_perk(HORSE_HOOVES) && b.actors[uid].flags2 & FL2_IMM_DAZE == 0 {
        b.daze(uid, 2);
    }
    let a = &mut b.actors[uid];
    a.fat = a.fat.min(a.fat_max);
    if a.front.has(frontier::EMPEROR) {super::frontier::check_emperor(b,uid);}
    b.refresh_dynamic_auras();
}

/// The spectral mount gathers again with 30% durability, once.
fn reform(a: &mut FlatActor, rules: &LanceRules) {
    tax_weapons(a, true);
    swap_movement(a);
    let blood = a.mount.blood;
    a.add_flat_defense(blood[1], -10 + blood[2]);
    a.add_flat_skill(blood[0], 0);
    a.brav += blood[3];
    a.add_init_base(a.mount.foot.initiative);
    std::mem::swap(&mut a.mass, &mut a.alternate_mass);
    a.mount.riding = true;
    a.grip_lance(rules, true);
    let m = &mut a.mount;
    m.temporary = true;
    m.dur = mount_floor(f32::from(m.dur_max) * 0.3).max(1) as i16;
    m.fat = 0;
    m.webs_left = if m.web_max > 0 { m.web_max } else if m.tier >= 2 { 2 } else { 1 };
    m.web_cooldown = 0;
}

/// What is left of damage over time after `onDamageReceived` with full armor penetration.
pub(super) fn tick_damage(b: &FlatBattleState, uid: usize, damage: i16) -> i16 {
    let bare = without_perks(&b.actors[uid], PERK_NIMBLE | PERK_POISE);
    receive_hit(&bare, &bare, &untyped(), false, damage.into(), 0.0, 1.0, soul_received_mult(b, uid, uid)).reg.round() as i16
}

fn status_tick(b: &mut FlatBattleState, uid: usize, damage: u8) -> bool {
    apply_unowned_damage(b, uid, tick_damage(b, uid, damage.into()));
    b.actors[uid].alive()
}

/// Wolf bleeding and serpent venom: once per round, on waiting or at the end of the turn.
pub(super) fn tick_statuses(b: &mut FlatBattleState, uid: usize) -> bool {
    let round = b.round;
    let a = &mut b.actors[uid];
    if a.soul.venom > 0 && a.soul.venom_round != round {
        a.soul.venom_round = round;
        let damage = a.soul.venom_damage;
        let immune = a.perks2 & PERK2_IMM_POISON != 0;
        a.soul.venom = if immune { 0 } else { a.soul.venom - 1 };
        if a.soul.venom == 0 { a.add_init_base(10); }
        if !immune && !status_tick(b, uid, damage) { return false; }
    }
    let m = &mut b.actors[uid].mount;
    if m.mounted_bleed_ticks > 0 && m.mounted_bleed_round != round {
        m.mounted_bleed_round = round;
        m.mounted_bleed_ticks -= 1;
        let damage = m.mounted_bleed;
        if !status_tick(b, uid, damage) {
            return false;
        }
    }
    let m = &mut b.actors[uid].mount;
    if m.venom_turns > 0 && m.venom_round != round {
        m.venom_round = round;
        return status_tick(b, uid, 10);
    }
    true
}

pub(super) fn on_turn_start(b: &mut FlatBattleState, uid: usize) {
    let rules = b.lance_rules;
    let a = &mut b.actors[uid];
    if a.mount.reform_turns > 0 {
        a.mount.reform_turns -= 1;
        if a.mount.reform_turns == 0 {
            reform(a, &rules);
        }
    }
    let air = a.is_airborne();
    a.mount.start_turn_for_layer(a.tile, air);
    if a.mount.nightmare_turns > 0 && a.crus_blessed_turns <= 0 {
        check_morale_dir(b, uid, -1, 0);
    }
    if b.actors[uid].mount.riding && b.actors[uid].mount.breed == MountBreed::Unicorn {
        unicorn_cleanse(b, uid);
    }
}

pub(super) fn on_turn_end(b: &mut FlatBattleState, uid: usize) -> bool {
    if !tick_statuses(b, uid) {
        return false;
    }
    let a = &mut b.actors[uid];
    let mut m = a.mount;
    if expires(&mut a.flight.shriek_turns) { a.brav += 15; }
    if expires(&mut m.nightmare_turns) { a.brav += 15; }
    if expires(&mut m.venom_turns) { a.add_init_base(15); }
    if expires(&mut m.direwolf_turns) { a.add_init_base(20); }
    if expires(&mut m.unicorn_turns) {
        a.msk += 10;
        a.r1_msk_unbaked += 10.0;
    }
    a.mount = m;
    true
}

/// Counts a status down; `true` when this ended it.
fn expires(turns: &mut u8) -> bool {
    let running = *turns > 0;
    *turns = turns.saturating_sub(1);
    running && *turns == 0
}

/// Bookkeeping of the rider's own movement. `ap_cost` was already paid.
pub(super) fn after_move(a: &mut FlatActor, steps: i8, ap_cost: i16) {
    let air = a.is_airborne();
    let m = &mut a.mount;
    if !m.riding {
        return;
    }
    m.moved = true;
    m.own_tile = a.tile;
    if m.light && m.refunded < 2 {
        let tiles = i16::from(steps.max(0)).min(2 - i16::from(m.refunded));
        m.refunded += tiles as u8;
        // Fly-over already charged the discounted amount before movement.
        if !air { a.ap += tiles.min((ap_cost - i16::from(steps)).max(0)); }
    }
}

/// Leaving contact by a skill of the rider: no step of the mount.
pub(super) fn after_escape(b: &mut FlatBattleState, uid: usize, from: i16) {
    let a = &b.actors[uid];
    let tile = a.tile;
    let escaped = crate::hex::zoc_count_at(b, from, a.side) > 0;
    b.actors[uid].mount.displaced(tile, escaped);
}

/// Removes the worst affliction of the unicorn rider and of one adjacent ally.
fn unicorn_cleanse(b: &mut FlatBattleState, uid: usize) {
    cleanse(&mut b.actors[uid]);
    let side = b.actors[uid].side;
    let tile = b.actors[uid].tile;
    let air = b.actors[uid].is_airborne();
    let best = neighbors(b, tile).filter(|&o| b.actors[o].side == side && b.actors[o].is_airborne() == air).filter_map(|o| {
        let a = &b.actors[o];
        affliction(a).map(|rank| (rank, (a.hp_pct() * 1000.0) as i32, o))
    }).min();
    if let Some((_, _, ally)) = best {
        cleanse(&mut b.actors[ally]);
    }
}

fn affliction(a: &FlatActor) -> Option<u8> {
    [
        a.is_stunned(),
        a.is_rooted(),
        a.daze_turns > 0,
        a.stagger_turns > 0,
        is_bleeding(a),
        a.spider_poison_turns > 0 || a.poison_turns > 0 || a.corpse_poison_turns > 0 || a.mount.venom_turns > 0,
    ].iter().position(|&on| on).map(|i| i as u8)
}

fn cleanse(a: &mut FlatActor) {
    match affliction(a) {
        Some(0) => { a.stun_turns = 0; a.effects &= !EFF_STUNNED; }
        Some(1) => a.effects &= !(EFF_NET | EFF_WEB | EFF_ROOTED),
        Some(2) => a.undaze(),
        Some(3) => { a.stagger_turns = 0; a.effects &= !EFF_STAGGERED; }
        Some(4) if a.bleed_stacks > 0 => a.bleed_stacks = 0,
        Some(4) => a.mount.mounted_bleed_ticks = 0,
        Some(5) if a.spider_poison_turns > 0 => {
            a.spider_poison_turns = 0;
            a.spider_poison_stacks = 0;
            a.spider_poison_unticked = 0;
            a.effects2 &= !EFF2_SPIDER_POISON;
        }
        Some(5) if a.poison_turns > 0 => { a.poison_turns = 0; a.effects &= !EFF_POISONED; }
        Some(5) if a.corpse_poison_turns > 0 => { a.corpse_poison_turns = 0; a.effects2 &= !EFF2_PALE_CORPSE_POISON; }
        Some(5) => { a.mount.venom_turns = 0; a.add_init_base(15); }
        _ => {}
    }
}
