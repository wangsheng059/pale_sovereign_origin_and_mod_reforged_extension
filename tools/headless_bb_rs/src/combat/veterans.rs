//! Perks that grow with the fight: Reforged's veterans and the local gladiators, nobles and cultists.
//!
//! Mirrors `perk_rf_through_the_gaps`, `perk_rf_king_of_all_weapons`, `perk_rf_formidable_approach`,
//! `perk_rf_pattern_recognition`, `perk_rf_the_rush_of_battle`, `perk_rf_vengeful_spite`, `perk_rf_feral_rage`,
//! `perk_rf_nailed_it`, `perk_rf_swift_stabs`, `perk_rf_dismemberment`, `perk_rf_entrenched`, `perk_rf_terrifying_visage`,
//! `perk_rf_soul_link`, `perk_rf_vanquisher`, `rf_draugr_racial`, `perk_bgp_crowd_favorite`, `perk_bgp_graceful_evasion`,
//! `perk_bgp_blood_sacrifice`, `perk_bgp_reward_punish`, `perk_bgp_vanish`, `perk_rf_trip_artist`, `bgp_necro_hunger_effect` and the timed company orders.
//! What place and company give is in `state/posture.rs`.

use super::morale::{check_morale_dir, check_morale_drop_did_drop};
use super::mount::{fire_chance, pierce};
use super::accuracy::calc_hitchance;
use super::profile::{find_ranged_cover_blocker, AttackProfile};
use super::soul::is_marked_prey;
use crate::state::*;

/// No opponent: damage over time and the like.
const NOBODY: usize = 254;

/// A melee attack with the weapon in hand that deals damage of this kind.
fn weapon_blow(prof: &AttackProfile, kind: u8) -> bool {
    !prof.is_ranged && (prof.dmg_meta & SDMG_KNOWN == 0 || prof.dmg_meta & SDMG_IS_WEAPON != 0 && prof.dmg_meta & kind != 0)
}

fn spear_thrust(a: &FlatActor, prof: &AttackProfile) -> bool {
    a.flags2 & FL2_HAS_SPEAR_WEP != 0 && weapon_blow(prof, SDMG_PIERCING)
}

/// `hasNecroDebuff`.
fn is_cursed(t: &FlatActor) -> bool {
    t.weaken_turns > 0 || t.curse_turns > 0 || t.effects & (EFF_CURSED | EFF_UNDEAD_POISON) != 0
        || t.corpse_poison_turns > 0 || t.undead_poison_turns > 0 || is_marked_prey(t)
}

/// `trait.pale_crusader_heretic_bane` against the indicted, the chief and necromancers.
fn hunts_heretic(a: &FlatActor, t: &FlatActor) -> bool {
    a.talents.has(Talent::HereticBane) && (t.soul.heretic || t.effects & EFF_CRUS_INDICTED != 0)
}

/// `DamageDirectAdd`: the middle of what a spear finds between the plates, and undead smelling a curse.
pub(super) fn direct_bonus(a: &FlatActor, t: &FlatActor, prof: &AttackProfile) -> f32 {
    let own = &a.talents;
    let gap = if own.has(Talent::ThroughTheGaps) && spear_thrust(a, prof) { 0.175 } else { 0.0 };
    let bane = if prof.is_ranged && hunts_heretic(a, t) { 0.15 } else { 0.0 };
    let seal = if prof.is_ranged && own.has(Talent::InquisitorSeal) { 0.11 } else { 0.0 };
    let bones = if t.talents.has(Talent::RiteArmor) { 0.15 } else { 0.0 };
    gap + bane + seal - bones + if own.has(Talent::NecroHunger) && a.side != t.side && is_cursed(t) { 0.10 } else { 0.0 }
}

/// How far one thrust strays from that middle.
pub(super) fn gap_spread(b: &mut FlatBattleState, atk: usize, prof: &AttackProfile) -> f32 {
    let a = &b.actors[atk];
    if a.talents.has(Talent::ThroughTheGaps) && spear_thrust(a, prof) { (b.rng.next_f32() - 0.5) * 0.15 } else { 0.0 }
}

/// Head chance once `perk.rf_king_of_all_weapons` has looked for the thinner armor.
pub(super) fn steer(b: &FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile, chance: i32) -> i32 {
    let (a, t) = (&b.actors[atk], &b.actors[tgt]);
    if !a.talents.has(Talent::KingOfSpears) || t.head_arm == t.body_arm || !spear_thrust(a, prof) {
        return chance;
    }
    let sure = ((a.effective_msk() as f32 * 0.66 + 1e-4).floor() - 1.0).clamp(0.0, 100.0) * 0.01;
    let at_head = if t.head_arm < t.body_arm { sure * 100.0 } else { 0.0 };
    (at_head + (1.0 - sure) * chance as f32).round() as i32
}

/// Head chance of `perk.rf_nailed_it`.
pub(super) fn head_bonus(b: &FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile) -> i32 {
    let a = &b.actors[atk];
    if !prof.is_ranged || !a.talents.has(Talent::NailedIt) {
        return 0;
    }
    (25 - 5 * (b.map.tile_dist(a.tile, b.actors[tgt].tile) - 2)).max(0)
}

/// Share of the shots at `tgt` that whoever stands in the way takes.
pub fn blocked_share(b: &FlatBattleState, atk: usize, tgt: usize) -> f32 {
    let a = &b.actors[atk];
    let share = if a.perks & PERK_BULLSEYE != 0 { 0.50 } else { 0.75 };
    let nailed = a.talents.has(Talent::NailedIt) && b.map.tile_dist(a.tile, b.actors[tgt].tile) == 2;
    let share = if nailed { share * 0.5 } else { share };
    if hunts_heretic(a, &b.actors[tgt]) { share * 0.85 } else { share }
}

/// `MV_getHitchance` as the AI reads it, from 0 to 1: with somebody in the way of the shot his share is off already.
pub fn ai_hitchance(b: &FlatBattleState, uid: usize, foe: usize, p: &AttackProfile) -> f32 {
    let hit = calc_hitchance(b, uid, foe, p) as f32 * 0.01;
    let a = &b.actors[uid];
    let takes_aim = a.effects & EFF_TAKE_AIM != 0 && a.flags & FL_IS_XBOW != 0;
    if p.is_ranged && !p.is_aoe && !takes_aim && find_ranged_cover_blocker(b, uid, foe).is_some() {
        (hit * (1.0 - blocked_share(b, uid, foe))).max(0.05)
    } else {
        hit
    }
}

/// `BonusPerReachAdvantage` against an enemy that `perk.rf_formidable_approach` holds at bay.
pub(super) fn reach_edge(a: &FlatActor, other: &FlatActor) -> i32 {
    let held = a.talents.has(Talent::FormidableApproach) && a.talents.drive.at_bay & bit(other) != 0
        && !a.is_rooted() && a.has_zoc();
    i32::from(held)
}

/// `DamageReceivedRegularMult` of the draugr: the faint-hearted hurt them less, fire hurts them more.
pub(super) fn draugr_mult(t: &FlatActor, a: &FlatActor, prof: &AttackProfile) -> f32 {
    if !t.talents.has(Talent::Draugr) {
        return 1.0;
    }
    let burning = if prof.is_flames() { 1.0 } else { fire_chance(prof) };
    let daunted = if prof.is_ranged || a.morale == MORALE_IGNORE { 0 } else { (MORALE_STEADY - a.morale).max(0) };
    (1.0 + 0.5 * burning) * (1.0 - 0.1 * f32::from(daunted))
}

fn bit(target: &FlatActor) -> u64 {
    1 << target.uid.min(63)
}

fn set_rush(a: &mut FlatActor, rush: [u8; 2]) {
    let before = a.talents.drive.rush_stacks();
    a.talents.drive.rush = rush;
    let after = a.talents.drive.rush_stacks();
    if after != before {
        a.add_init_base(5 * (i16::from(after) - i16::from(before)));
    }
}

fn hurry(a: &mut FlatActor) {
    let [new, old] = a.talents.drive.rush;
    set_rush(a, [(new + 1).min(5), old]);
}

fn enrage(a: &mut FlatActor, change: i16) {
    let old = i16::from(a.talents.drive.feral);
    let new = (old + change).clamp(0, 99);
    a.talents.drive.feral = new as u8;
    let gain = new - old;
    if gain != 0 {
        a.brav += 2 * gain;
        a.add_init_base(2 * gain);
        a.add_flat_defense(-gain, 0);
    }
}

fn please_crowd(a: &mut FlatActor) {
    if a.talents.drive.crowd < 5 {
        a.talents.drive.crowd += 1;
        a.brav += 5;
        a.fat_rec += 1;
    }
}

/// Damage that no blow dealt still feeds the rage.
pub(super) fn on_hurt(a: &mut FlatActor, skill_use: u32) {
    if a.talents.has(Talent::FeralRage) && is_new_blow(&mut a.talents.drive.bruised, skill_use, NOBODY) {
        enrage(a, 1);
    }
}

/// One resolved blow, for both sides. `lost`: hitpoints it took; `injured`: it left a new injury.
pub(super) fn exchange(b: &mut FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile, landed: bool, lost: i32, injured: bool) {
    let (skill_use, melee) = (b.skill_exec_seq, !prof.is_ranged);
    let hostile = b.actors[atk].side != b.actors[tgt].side;
    let alive = b.actors[tgt].alive() && b.actors[tgt].hp > 0;
    let own = b.actors[atk].talents;
    if own.any() {
        let adjacent = b.map.tile_dist(b.actors[atk].tile, b.actors[tgt].tile) == 1;
        let a = &mut b.actors[atk];
        a.talents.drive.vanquishing = false;
        if own.has(Talent::RushOfBattle) && own.drive.swung[0] != skill_use as u16 {
            hurry(a);
        }
        let new = is_new_blow(&mut a.talents.drive.swung, skill_use, tgt);
        if own.has(Talent::PatternRecognition) && new && hostile && melee && (alive || !landed) && a.morale != MORALE_FLEEING {
            a.talents.drive.study(tgt);
        }
        if own.has(Talent::SwiftStabs) {
            a.talents.drive.stabbing = landed && alive && a.flags2 & FL2_HAS_DAGGER_WEP != 0 && weapon_blow(prof, SDMG_PIERCING);
        }
        if landed && alive {
            if hostile && own.has(Talent::CrowdFavorite) {
                please_crowd(a);
            }
            if own.has(Talent::FeralRage) && melee && adjacent && is_new_blow(&mut a.talents.drive.landed, skill_use, tgt) {
                enrage(a, 2);
            }
            if own.has(Talent::Dismemberment) && injured && b.actors[atk].wep_is_axe != 0 && weapon_blow(prof, SDMG_CUTTING)
                && is_new_blow(&mut b.actors[atk].talents.drive.landed, skill_use, tgt)
            {
                dismember(b, tgt, lost);
            }
            if own.has(Talent::TripArtist) && own.drive.tripping && melee && adjacent && b.actors[atk].flags2 & FL2_HAS_OFFHAND_NET != 0 {
                b.actors[atk].talents.drive.tripping = false;
                b.stagger(tgt);
            }
            if own.has(Talent::TerrifyingVisage) && lost >= 1 && b.actors[tgt].unmoved_by & 1 == 0
                && is_new_blow(&mut b.actors[atk].talents.drive.landed, skill_use, tgt)
                && check_morale_drop_did_drop(b, tgt, 0) && b.actors[tgt].flags & FL_IMM_STUN == 0
            {
                b.stun(tgt, 1);
            }
        }
    }
    if landed && alive && hostile && own.has_any(&[Talent::RitePoison, Talent::RiteInfusion]) {
        perform_rites(b, atk, tgt);
    }
    // `effects.bgp_necro_hunger` has `SkillOrder.Last`: it feeds on the poison of this very blow.
    if landed && alive && hostile && own.has(Talent::NecroHunger) && is_cursed(&b.actors[tgt]) {
        b.actors[tgt].add_fatigue(6);
    }
    let theirs = b.actors[tgt].talents;
    if !theirs.any() {
        return;
    }
    let foe = bit(&b.actors[atk]);
    let t = &mut b.actors[tgt];
    let new = is_new_blow(&mut t.talents.drive.struck, skill_use, atk);
    if theirs.has(Talent::RushOfBattle) && new {
        hurry(t);
    }
    if theirs.has(Talent::PatternRecognition) && new && hostile && melee && t.morale != MORALE_FLEEING {
        t.talents.drive.study(atk);
    }
    if landed {
        if melee && alive {
            t.talents.drive.at_bay &= !foe;
        }
        if theirs.has(Talent::FeralRage) && is_new_blow(&mut t.talents.drive.bruised, skill_use, atk) {
            enrage(t, 1);
        }
    } else if theirs.has(Talent::GracefulEvasion) && hostile {
        let taken_back = melee && t.talents.drive.evades_first && t.perks & PERK_SHIELD_MASTERY != 0;
        t.shed_fatigue(if taken_back { 1 } else { 3 });
        t.talents.drive.evasion = t.talents.drive.evasion.saturating_add(1);
        t.add_init_base(5);
    }
}

/// `effects.pale_lich_ward`: with a lich at hand, the first hostile blow of a round loses 20 points.
pub(super) fn blunt_blow(b: &mut FlatBattleState, atk: usize, tgt: usize, reg: &mut f32, arm: &mut f32) {
    let (round, side) = (b.round, b.actors[tgt].side);
    let own = &b.actors[tgt].talents;
    if !own.has(Talent::LichWard) || own.drive.warded == round || b.actors[atk].side == side || *reg <= 0.0 && *arm <= 0.0
        || !b.actors[..b.n_actors].iter().any(|o| o.is_lich() && o.side == side && o.alive_on_map())
    {
        return;
    }
    b.actors[tgt].talents.drive.warded = round;
    if *reg > 0.0 { *reg = (*reg - 20.0).max(1.0); }
    if *arm > 0.0 { *arm = (*arm - 20.0).max(0.0); }
}

/// What the rites of the embalmers add to a hit.
fn perform_rites(b: &mut FlatBattleState, atk: usize, tgt: usize) {
    let own = b.actors[atk].talents;
    let t = &mut b.actors[tgt];
    if own.has(Talent::RitePoison) && !t.is_undead() {
        t.corpse_poison_turns = 2;
        t.effects2 |= EFF2_PALE_CORPSE_POISON;
    }
    let [charges, damage] = own.drive.infusion;
    if !own.has(Talent::RiteInfusion) || charges == 0 {
        return;
    }
    b.actors[atk].talents.drive.infusion[0] -= 1;
    let damage = super::mount::tick_damage(b, tgt, damage.into());
    super::effects::apply_direct_hp_damage(b, atk, tgt, damage);
    if b.actors[tgt].alive() {
        b.actors[tgt].add_fatigue(10);
        check_morale_dir(b, tgt, -1, 20);
    }
}

/// `perk.rf_dismemberment`: an injury that cost much shakes up to three times.
fn dismember(b: &mut FlatBattleState, tgt: usize, lost: i32) {
    let t = &b.actors[tgt];
    if t.morale == MORALE_IGNORE || t.morale == MORALE_FLEEING {
        return;
    }
    let difficulty = (-40.0 * (1.0 - t.hp_pct())).floor() as i32;
    let checks = (lost as f32 / f32::from(t.hp.max(1)) / 0.33).floor() as i32 + 1;
    for _ in 0..checks.min(3) {
        check_morale_dir(b, tgt, -1, difficulty);
    }
}

/// `perk.rf_soul_link` once its bearer lost hitpoints: a friend beside him bears two thirds as much.
pub(super) fn share_pain(b: &mut FlatBattleState, uid: usize, lost: i32) {
    let a = &b.actors[uid];
    if a.tile < 0 {
        return;
    }
    let (side, tile) = (a.side, a.tile as usize);
    let mut links = [0usize; 6];
    let mut n = 0;
    for next in b.map.neighbors[tile] {
        if next < 0 || b.occ_actor[next as usize] < 0 {
            continue;
        }
        let o = &b.actors[b.occ_actor[next as usize] as usize];
        if o.alive() && o.side == side && !o.talents.has(Talent::SoulLink) {
            links[n] = o.uid.into();
            n += 1;
        }
    }
    if n == 0 {
        return;
    }
    let link = links[if n > 1 && !b.expected_afterstate_mode { b.rng.randint(0, n as i32 - 1) as usize } else { 0 }];
    let active = usize::try_from(b.active_uid).ok().filter(|&i| i < b.n_actors && b.actors[i].side != side);
    pierce(b, active.unwrap_or(uid), link, (lost as f32 * (1.0 / 0.6 - 1.0)).ceil() as i32, false);
}

/// `onTargetKilled`, then `onOtherActorDeath` of the nobles around.
pub(super) fn after_kill(b: &mut FlatBattleState, killer: usize, hostile: bool) {
    let (own, round) = (b.actors[killer].talents, b.round);
    let a = &mut b.actors[killer];
    if own.has(Talent::HereticBane) && a.flags & FL_IS_XBOW != 0 && a.flags & FL_IS_LOADED == 0 && own.drive.rewound != round {
        a.flags |= FL_IS_LOADED;
        a.talents.drive.rewound = round;
    }
    if own.has(Talent::FeralRage) && !a.is_ranged() {
        enrage(a, 3);
    }
    if !hostile {
        return;
    }
    if own.has(Talent::CrowdFavorite) {
        please_crowd(a);
    }
    if own.has(Talent::BloodSacrifice) {
        a.talents.drive.sacrifice = own.drive.sacrifice.saturating_add(1);
    }
    if own.has(Talent::Vanish) {
        a.talents.drive.hidden = [true, true];
        b.refresh_postures();
    }
    let a = &b.actors[killer];
    let (side, tile, faction) = (a.side, a.tile, a.faction);
    if faction != 1 {
        return;
    }
    for i in 0..b.n_actors {
        let o = &b.actors[i];
        if o.talents.has(Talent::RewardPunish) && o.side == side && o.alive_on_map() && b.map.tile_dist(o.tile, tile) <= 4 {
            b.actors[killer].shed_fatigue(8);
            check_morale_dir(b, killer, 1, 15);
        }
    }
}

/// `onOtherActorDeath` of `perk.rf_vengeful_spite`.
pub(super) fn after_fall(b: &mut FlatBattleState, victim: usize, tile: i16) {
    if tile < 0 {
        return;
    }
    let (faction, side) = (b.actors[victim].faction, b.actors[victim].side);
    for i in 0..b.n_actors {
        let a = &b.actors[i];
        if i != victim && a.talents.has(Talent::VengefulSpite) && a.faction == faction && a.side == side
            && a.alive_on_map() && b.map.tile_dist(a.tile, tile) == 1
        {
            let stacks = &mut b.actors[i].talents.drive.spite;
            *stacks = stacks.saturating_add(1);
        }
    }
}

/// `perk.rf_vanquisher` as a walk ends: once per turn the ground of a fallen enemy halves the next skill's price.
pub fn take_ground(a: &mut FlatActor, conquered: bool) {
    let drive = &mut a.talents.drive;
    drive.vanquishing = conquered && !drive.vanquished;
    drive.vanquished |= conquered;
}

pub(super) fn turn_start(b: &mut FlatBattleState, uid: usize) {
    let round = b.round;
    let own = b.actors[uid].talents;
    if !own.any() && own.drive.hunt == 0 {
        return;
    }
    let top = b.top_morale(b.actors[uid].side);
    let a = &mut b.actors[uid];
    if own.has(Talent::RushOfBattle) && round != 1 {
        set_rush(a, [0, own.drive.rush[0]]);
    }
    if own.has(Talent::FeralRage) {
        enrage(a, -3);
    }
    a.talents.drive.vanquished = false;
    a.talents.drive.tripping = true;
    a.talents.drive.vanquishing = false;
    if own.drive.hunt > 0 && a.morale != MORALE_IGNORE {
        a.morale = top;
    }
    if own.has(Talent::FormidableApproach) && (a.is_stunned() || a.is_rooted() || !a.has_zoc()) {
        a.talents.drive.at_bay = 0;
    }
    if own.drive.hidden[0] {
        a.talents.drive.hidden[0] = false;
        b.refresh_postures();
    }
    if own.has(Talent::Entrenched) {
        b.actors[uid].talents.drive.dug_in = if b.holds_trench(uid) { (own.drive.dug_in + 1).min(5) } else { 0 };
        b.refresh_postures();
    }
}

pub(super) fn turn_end(a: &mut FlatActor, round: u16) {
    let drive = a.talents.drive;
    if drive.rush[1] > 0 {
        set_rush(a, [drive.rush[0], 0]);
    }
    a.break_rhythm();
    if drive.orders > 0 && round >= drive.orders {
        a.talents.drive.orders = 0;
        a.add_init_base(-25);
        a.add_flat_skill(-5, -5);
    }
    if drive.hunt > 0 && round >= drive.hunt {
        a.talents.drive.hunt = 0;
        a.add_init_base(-50);
        // The live value contains the thousand points that keep every check from failing.
        if a.mental_brav > 500 {
            a.mental_brav -= 1000;
        }
    }
}
