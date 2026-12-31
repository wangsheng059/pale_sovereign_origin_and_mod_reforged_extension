//! Resolve, banner effects and morale checks.

use super::effects::validate_cover_ally_links;
use crate::hex::zoc_count_at;
use crate::state::*;

/// `Const.Morale.AllyFleeing*`.
const FLEEING_BASE: f32 = 30.0;
const FLEEING_XP: f32 = 0.035;
const FLEEING_POW: f32 = 3.0;

/// `actor.getBravery`: one decimal kept, then floored.
pub fn resolve(b: &FlatBattleState, uid: usize) -> i32 {
    ((b.actor_effective_bravery(uid) * 10.0).round() * 0.1 + 1e-3).floor() as i32
}

/// Difficulty of the check after a wound; a fearsome attacker adds a fifth of its Resolve.
fn struck_difficulty(b: &FlatBattleState, attacker: Option<usize>, victim: usize) -> f32 {
    let threat = attacker
        .filter(|&u| b.actors[u].perks & PERK_FEARSOME != 0)
        .map_or(0.0, |u| (resolve(b, u) as f32 * 0.20).max(0.0));
    -40.0 * (1.0 - b.actors[victim].hp_pct()) - threat
}

/// The check after a wound.
pub(super) fn check_struck(b: &mut FlatBattleState, attacker: Option<usize>, victim: usize) {
    let difficulty = struck_difficulty(b, attacker, victim);
    check(b, victim, -1, difficulty, false);
}

/// Vanilla/Reforged 4-hex Standard/Banner Passive Resolve Aura:
/// Living allies within 4 tiles of an alive, non-fleeing banner bearer (`FL2_HAS_BANNER`)
/// gain `+floor(0.10 * bearer.effective_bravery())` Resolve on morale checks
/// (bearer does not buff self; multiple banners do not stack — takes max).
#[inline]
pub fn banner_resolve_aura_bonus(b: &FlatBattleState, uid: usize) -> i32 {
    let a = &b.actors[uid];
    if !a.alive() || a.is_undead() || a.morale == MORALE_IGNORE || a.tile < 0 {
        return 0;
    }
    let mut best = 0i32;
    for i in 0..b.n_actors {
        if i == uid { continue; }
        let o = &b.actors[i];
        if !o.alive() || o.side != a.side || o.morale == MORALE_FLEEING || o.tile < 0 {
            continue;
        }
        if (o.flags2 & FL2_HAS_BANNER) != 0 && b.map.tile_dist(a.tile, o.tile) <= 4 {
            let bonus = (resolve(b, i) as f32 * 0.10).floor() as i32;
            if bonus > best {
                best = bonus;
            }
        }
    }
    best
}

/// Full directional morale check on `uid` (`change = -1` drop, `+1` boost; accounts for 4-hex Banner
/// `+10% Resolve` passive aura, adjacent allies/foes, `perk.rf_menacing`, `perk.bgp_necro_fly_swarm`,
/// `effects.rf_hold_steady`, and `effects.pale_bound_soul`).
pub fn check_morale_dir(b: &mut FlatBattleState, uid: usize, change: i8, difficulty: i32) {
    check(b, uid, change, difficulty as f32, false);
}

/// `check_morale_dir` for `MoraleCheckType.MentalAttack`.
pub fn check_mental(b: &mut FlatBattleState, uid: usize, change: i8, difficulty: i32) {
    check(b, uid, change, difficulty as f32, true);
}

pub(super) fn check(b: &mut FlatBattleState, uid: usize, change: i8, difficulty: f32, mental: bool) {
    let a = b.actors[uid];
    if !a.alive() || a.is_undead() || a.morale == MORALE_IGNORE || change == 0 {
        return;
    }
    // `effects.bgp_hunting_hour`: nothing shakes them.
    if change < 0 && a.talents.drive.hunt > 0 {
        return;
    }
    // A single step up cannot stop a rout; it takes a rally (`change == 2`).
    if a.morale == MORALE_FLEEING && change < 2 || change > 0 && a.morale >= b.top_morale(a.side) {
        return;
    }
    let chance = morale_chance(b, uid, change, difficulty, mental);
    let passed = roll_with_reroll(b, uid, chance);
    if change > 0 {
        if passed {
            b.actors[uid].morale = (a.morale + change).min(b.top_morale(a.side));
            b.actors[uid].flee_rounds = 0;
        }
        return;
    }
    if passed {
        return;
    }
    // Round 14 (#159): Flagellate Fervor forbids Wavering/Breaking/Fleeing without forcing Confident.
    let floor_m = if a.crus_fervor_turns > 0 {
        MORALE_STEADY
    } else if (a.effects & EFF_PALE_BOUND_SOUL) != 0 || never_flees(&a) || b.has_druid_beast_aura(uid) {
        MORALE_BREAKING
    } else {
        MORALE_FLEEING
    };
    b.actors[uid].morale = (a.morale + change + 1).max(floor_m + 1);
    drop_morale(b, uid, floor_m);
    super::beasts::share_mind(b, uid);
}

/// `MV_ForbiddenMoraleStates` of the valiant and of the penitent in his agony.
fn never_flees(a: &FlatActor) -> bool {
    a.talents.has(Talent::OathValor) || a.talents.has(Talent::Penitent) && a.hp_pct() < 0.5
}

/// One step down, not below `floor`, and what comes of leaving Confident or of a rout.
pub(super) fn drop_morale(b: &mut FlatBattleState, uid: usize, floor: i8) {
    let a = &mut b.actors[uid];
    let old=a.morale;
    a.morale = (a.morale - 1).max(floor);
    if a.front.has(crate::state::frontier::ANCESTOR) && !a.front.defied &&
        a.morale<old && a.morale!=MORALE_FLEEING && a.morale_effect>0.0 {
        a.morale+=1;
        a.front.defied=true;
    }
    // Gen 88 (#82): `perk.rf_battle_fervor` loses all stacks immediately upon leaving Confident morale!
    if a.morale != MORALE_CONFIDENT {
        a.battle_fervor_stacks = 0;
    }
    if a.morale == MORALE_FLEEING {
        a.flee_rounds = 0;
        a.effects2 &= !(EFF2_BEARDED_BLADE | EFF2_FOLLOW_UP);
        a.follow_up_procs = 0;
        validate_cover_ally_links(b, uid);
        b.push_back_tq(uid);
        shake_allies(b, uid);
    }
}

/// `actor.onTurnStart`: out of every enemy's reach a runner may rally, sooner the longer it ran.
pub(super) fn try_rally(b: &mut FlatBattleState, uid: usize) {
    let a = &b.actors[uid];
    if a.morale != MORALE_FLEEING || a.tile < 0 {
        return;
    }
    let (tile, side, ran) = (a.tile as usize, a.side, i32::from(a.flee_rounds));
    // The player's men do not stop at the edge of the field.
    let edge = side == 0 && b.map.neighbors[tile].iter().any(|&next| next < 0);
    if !edge && zoc_count_at(b, a.tile, side) == 0 {
        check_morale_dir(b, uid, MORALE_WAVERING - MORALE_FLEEING, 2 * ran);
    }
    let a = &mut b.actors[uid];
    if a.morale == MORALE_FLEEING {
        a.flee_rounds = a.flee_rounds.saturating_add(1);
    }
}

/// `onOtherActorFleeing` of the whole faction; unbroken allies on the field steady it.
fn shake_allies(b: &mut FlatBattleState, runner: usize) {
    let (tile, side, faction, xp) = {
        let a = &b.actors[runner];
        (a.tile, a.side, a.faction, f32::from(a.xp_val))
    };
    if tile < 0 {
        return;
    }
    for i in 0..b.n_actors {
        let a = &b.actors[i];
        if i == runner || !a.alive() || a.tile < 0 || a.side != side || a.faction != faction || a.unmoved_by & 2 != 0 {
            continue;
        }
        let steady = b.actors[..b.n_actors].iter().filter(|o| o.alive_on_map() && o.side == side && o.morale != MORALE_FLEEING).count();
        let ratio = xp / f32::from(a.xp_val.max(1));
        let difficulty = FLEEING_BASE - xp * FLEEING_XP * ratio + (b.map.tile_dist(a.tile, tile) as f32).powf(FLEEING_POW) + steady as f32 - 1.0;
        check(b, i, -1, difficulty, false);
    }
}

/// What resists mental attacks only.
fn mental_bonus(a: &FlatActor) -> i32 {
    i32::from(a.mental_brav) + if a.crusader_aura_tier == 3 { 12 } else { 0 }
}

/// `perk.rf_bulwark`: 5% of the armor left, except against mental attacks; Reforged counts it twice on the way down.
fn bulwark(a: &FlatActor, change: i8) -> i32 {
    if !a.talents.has(Talent::Bulwark) {
        return 0;
    }
    (i32::from(a.head_arm) + i32::from(a.body_arm)) / 20 * if change < 0 { 2 } else { 1 }
}

/// `actor.checkMorale` chance (Modular Vanilla): adjacent foes and their `Threat` count against every
/// check, adjacent allies only help when nothing is gained. Capped at 95, without a lower bound.
/// More than 500 resolve needs no roll: nothing changes, and a plain check passes.
fn morale_chance(b: &FlatBattleState, uid: usize, change: i8, difficulty: f32, mental: bool) -> i32 {
    let a = &b.actors[uid];
    // `actor_effective_bravery(uid)` already includes `-3 * fly_swarm_adj_minions(uid)` (#43)
    let mut bravery = (resolve(b, uid) + banner_resolve_aura_bonus(b, uid) + if mental { mental_bonus(a) } else { bulwark(a, change) }) as f32;
    // `perk.rf_family_pride`: half as much again against losing heart.
    if change < 0 && a.talents.has(Talent::FamilyPride) {
        bravery *= 1.5;
    }
    if bravery > 500.0 {
        return if change > 0 { 0 } else { 100 };
    }
    let mut chance = (bravery + difficulty * a.morale_effect).floor() as i32;
    if a.tile >= 0 && (a.tile as usize) < b.map.n_tiles {
        for tile in b.map.neighbors[a.tile as usize] {
            if tile < 0 || b.occ_actor[tile as usize] < 0 {
                continue;
            }
            let other = &b.actors[b.occ_actor[tile as usize] as usize];
            if !other.alive() || other.non_combatant() || other.morale == MORALE_FLEEING {
                continue;
            }
            if other.side == a.side {
                chance += if change > 0 { 0 } else { 3 };
            } else {
                let menacing = (other.perks & PERK_MENACING) != 0
                    || ((other.uc_perks & UCPERK_HORRIFYING_PRESENCE) != 0 && (other.effects2 & EFF2_UC_BONE_PILE) == 0);
                chance -= (if menacing { 13 } else { 3 }) + if other.beast.rite > 0 { 10 } else { 0 };
            }
        }
    }
    chance.min(95)
}

/// The roll itself; the T4 crusader aura lifts `RerollMoraleChance` to 50.
fn roll_with_reroll(b: &mut FlatBattleState, uid: usize, chance: i32) -> bool {
    if b.expected_afterstate_mode {
        return chance >= 50;
    }
    let a = &b.actors[uid];
    let again = i32::from(a.morale_reroll).max(if a.crusader_aura_tier == 4 { 50 } else { 0 });
    b.rng.randint(1, 100) <= chance || again > 0 && b.rng.randint(1, 100) <= again && b.rng.randint(1, 100) <= chance
}

pub fn low_morale(a: &FlatActor) -> bool {
    a.morale != MORALE_IGNORE && a.morale < MORALE_STEADY
}

/// Chance to pass `tries` of the checks below in a row.
pub(super) fn passing_streak(b: &FlatBattleState, uid: usize, difficulty: i32, tries: i32) -> f32 {
    (morale_chance(b, uid, 0, difficulty as f32, false).clamp(0, 100) as f32 * 0.01).powi(tries)
}

pub fn roll_morale_check(b: &mut FlatBattleState, uid: usize, difficulty: i32) -> bool {
    passes(b, uid, difficulty, false)
}

/// The same against a `MoraleCheckType.MentalAttack`. Whoever knows no morale always fails.
pub fn roll_mental_check(b: &mut FlatBattleState, uid: usize, difficulty: i32) -> bool {
    passes(b, uid, difficulty, true)
}

fn passes(b: &mut FlatBattleState, uid: usize, difficulty: i32, mental: bool) -> bool {
    if b.actors[uid].morale == MORALE_IGNORE || !b.actors[uid].alive() {
        return false;
    }
    let chance = morale_chance(b, uid, 0, difficulty as f32, mental);
    roll_with_reroll(b, uid, chance)
}

/// `checkMorale(0, difficulty, MentalAttack)` failed. Those without morale have none to fail with.
pub(super) fn fails_mental_check(b: &mut FlatBattleState, uid: usize, difficulty: i32) -> bool {
    if b.actors[uid].morale == MORALE_IGNORE || !b.actors[uid].alive() {
        return false;
    }
    let chance = morale_chance(b, uid, 0, difficulty as f32, true);
    !roll_with_reroll(b, uid, chance)
}

/// Gen 88 (#67): Run a negative morale check and return `true` iff target's morale state strictly dropped.
#[inline]
pub fn check_morale_drop_did_drop(b: &mut FlatBattleState, uid: usize, mod_val: i32) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].is_undead() || b.actors[uid].morale == MORALE_IGNORE {
        return false;
    }
    let before = b.actors[uid].morale;
    check_mental(b, uid, -1, mod_val);
    b.actors[uid].morale < before
}
