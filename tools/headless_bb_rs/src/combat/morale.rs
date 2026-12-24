//! Resolve, banner effects and morale checks.

use super::effects::validate_cover_ally_links;
use crate::state::*;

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
            let bonus = (b.actor_effective_bravery(i) * 0.10).floor() as i32;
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
pub fn check_morale_dir(b: &mut FlatBattleState, uid: usize, change: i8, mod_val: i32) {
    let a = b.actors[uid];
    if !a.alive() || a.is_undead() || a.morale == MORALE_IGNORE || change == 0 {
        return;
    }
    // A single step up cannot stop a rout; it takes a rally (`change == 2`).
    if a.morale == MORALE_FLEEING && change < 2 || change > 0 && a.morale >= MORALE_CONFIDENT {
        return;
    }
    let chance = morale_chance(b, uid, change, mod_val);
    let passed = roll_with_reroll(b, uid, chance);
    if change > 0 {
        if passed {
            b.actors[uid].morale = (a.morale + change).min(MORALE_CONFIDENT);
        }
        return;
    }
    if passed {
        return;
    }
    // Round 14 (#159): Flagellate Fervor forbids Wavering/Breaking/Fleeing without forcing Confident.
    let floor_m = if a.crus_fervor_turns > 0 {
        MORALE_STEADY
    } else if (a.effects & EFF_PALE_BOUND_SOUL) != 0 {
        MORALE_BREAKING
    } else {
        MORALE_FLEEING
    };
    b.actors[uid].morale = (a.morale + change).max(floor_m);
    // Gen 88 (#82): `perk.rf_battle_fervor` loses all stacks immediately upon leaving Confident morale!
    if b.actors[uid].morale != MORALE_CONFIDENT {
        b.actors[uid].battle_fervor_stacks = 0;
    }
    if b.actors[uid].morale == MORALE_FLEEING {
        b.actors[uid].effects2 &= !(EFF2_BEARDED_BLADE | EFF2_FOLLOW_UP);
        b.actors[uid].follow_up_procs = 0;
        validate_cover_ally_links(b, uid);
    }
}

/// `check_morale_dir` for `MoraleCheckType.MentalAttack`.
pub fn check_mental(b: &mut FlatBattleState, uid: usize, change: i8, difficulty: i32) {
    let difficulty = difficulty + mental_bonus(&b.actors[uid]);
    check_morale_dir(b, uid, change, difficulty);
}

fn mental_bonus(a: &FlatActor) -> i32 {
    i32::from(a.mental_brav) + if a.crusader_aura_tier == 3 { 12 } else { 0 }
}

/// `actor.checkMorale` chance (Modular Vanilla): adjacent foes and their `Threat` count against every
/// check, adjacent allies only help when nothing is gained. Capped at 95, without a lower bound.
fn morale_chance(b: &FlatBattleState, uid: usize, change: i8, difficulty: i32) -> i32 {
    let a = &b.actors[uid];
    // `actor_effective_bravery(uid)` already includes `-3 * fly_swarm_adj_minions(uid)` (#43)
    let mut chance = b.actor_effective_bravery(uid).round() as i32 + banner_resolve_aura_bonus(b, uid) + difficulty;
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
                chance -= if menacing { 13 } else { 3 };
            }
        }
    }
    chance.min(95)
}

/// The roll itself; the T4 crusader aura sets `RerollMoraleChance` to 50.
fn roll_with_reroll(b: &mut FlatBattleState, uid: usize, chance: i32) -> bool {
    if b.expected_afterstate_mode {
        return chance >= 50;
    }
    b.rng.randint(1, 100) <= chance
        || b.actors[uid].crusader_aura_tier == 4 && b.rng.randint(1, 100) <= 50 && b.rng.randint(1, 100) <= chance
}

pub fn low_morale(a: &FlatActor) -> bool {
    a.morale != MORALE_IGNORE && a.morale < MORALE_STEADY
}

pub fn roll_morale_check(b: &mut FlatBattleState, uid: usize, difficulty: i32) -> bool {
    if b.actors[uid].morale == MORALE_IGNORE || !b.actors[uid].alive() {
        return false;
    }
    let chance = morale_chance(b, uid, 0, difficulty);
    roll_with_reroll(b, uid, chance)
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
