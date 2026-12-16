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
    if !a.alive() || a.is_undead() || a.morale == MORALE_IGNORE {
        return;
    }
    let banner_b = banner_resolve_aura_bonus(b, uid);
    if change < 0 {
        // Gen 88 (#26): Hold Steady grants +10 Bravery (via effective_bravery) but does NOT grant negative morale immunity!
        if a.morale <= MORALE_FLEEING {
            return;
        }
        let mut adj_allies = 0i32;
        let mut adj_foes = 0i32;
        let mut adj_menacing = 0i32;
        let mut uc_ally_dread = false;
        if a.tile >= 0 && (a.tile as usize) < b.map.n_tiles {
            for d in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][d];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    let oa = &b.actors[ou];
                    if !oa.alive() || oa.non_combatant() { continue; }
                    if oa.side == a.side {
                        if oa.morale != MORALE_FLEEING { adj_allies += 1; }
                        if (oa.uc_perks & UCPERK_HORRIFYING_PRESENCE) != 0
                            && (oa.uc_perks & UCPERK_ROT_RESTRAINT) == 0
                            && (oa.effects2 & EFF2_UC_BONE_PILE) == 0
                        {
                            uc_ally_dread = true;
                        }
                    } else if oa.morale != MORALE_FLEEING {
                        adj_foes += 1;
                        if (oa.perks & PERK_MENACING) != 0
                            || ((oa.uc_perks & UCPERK_HORRIFYING_PRESENCE) != 0
                                && (oa.effects2 & EFF2_UC_BONE_PILE) == 0)
                        {
                            adj_menacing += 1;
                        }
                    }
                }
            }
        }
        // `actor_effective_bravery(uid)` already includes `-3 * fly_swarm_adj_minions(uid)` (#43)
        let uc_dread_pen = if uc_ally_dread { 10 } else { 0 };
        let brav = (b.actor_effective_bravery(uid).round() as i32 + banner_b + adj_allies * 3 - adj_foes * 3 - adj_menacing * 10 - uc_dread_pen + mod_val).clamp(5, 95);
        let failed = if b.expected_afterstate_mode { brav < 50 } else { b.rng.randint(1, 100) > brav };
        if failed {
            let floor_m = if (a.effects & EFF_PALE_BOUND_SOUL) != 0 { MORALE_BREAKING } else { MORALE_FLEEING };
            b.actors[uid].morale = (b.actors[uid].morale - 1).max(floor_m);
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
    } else if change > 0 {
        if a.morale >= MORALE_CONFIDENT {
            return;
        }
        let brav = (b.actor_effective_bravery(uid).round() as i32 + banner_b + mod_val).clamp(15, 95);
        let passed = if b.expected_afterstate_mode { brav >= 50 } else { b.rng.randint(1, 100) <= brav };
        if passed {
            b.actors[uid].morale = (b.actors[uid].morale + 1).min(MORALE_CONFIDENT);
        }
    }
}

pub fn low_morale(a: &FlatActor) -> bool {
    a.morale != MORALE_IGNORE && a.morale < MORALE_STEADY
}

pub fn roll_morale_check(b: &mut FlatBattleState, uid: usize, difficulty: i32) -> bool {
    let a = &b.actors[uid];
    if a.morale == MORALE_IGNORE || !a.alive() {
        return false;
    }
    let mut threshold = b.actor_effective_bravery(uid) as i32 + banner_resolve_aura_bonus(b, uid) + difficulty;
    if a.tile >= 0 && (a.tile as usize) < b.map.n_tiles {
        for tile in b.map.neighbors[a.tile as usize] {
            if tile < 0 || b.occ_actor[tile as usize] < 0 { continue; }
            let other = &b.actors[b.occ_actor[tile as usize] as usize];
            if other.alive() && other.morale != MORALE_FLEEING {
                threshold += if other.side == a.side { 3 } else { -3 };
            }
        }
    }
    let thr = threshold.clamp(5, 95);
    if b.expected_afterstate_mode {
        thr >= 50
    } else {
        b.rng.randint(1, 100) <= thr
    }
}

/// Gen 88 (#67): Run a negative morale check and return `true` iff target's morale state strictly dropped.
#[inline]
pub fn check_morale_drop_did_drop(b: &mut FlatBattleState, uid: usize, mod_val: i32) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].is_undead() || b.actors[uid].morale == MORALE_IGNORE {
        return false;
    }
    let before = b.actors[uid].morale;
    check_morale_dir(b, uid, -1, mod_val);
    b.actors[uid].morale < before
}
