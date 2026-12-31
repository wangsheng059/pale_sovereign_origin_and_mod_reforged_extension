//! Forced movement, movement costs and reaction attacks.

use super::profile::AttackProfile;
use super::morale::{check_morale_dir, check_struck};
use super::effects::{
    apply_fire_tile_damage, apply_fly_swarm_action_fatigue, clear_cover_ally_link,
    trigger_nine_lives_if_eligible, try_uc_deferred_death, try_uc_rise_from_bones,
    validate_cover_ally_links,
};
use super::death::{on_actor_killed, try_command_link_share_death};
use super::attack::{execute_attack, execute_attack_report_hit};
use crate::hex::{slips_away, zoc_count_at_layer, ReachGrid};
use crate::state::*;

/// Find legal Unhold `actives.fling_back` destination BEHIND THE UNHOLD (`u_tile`), NOT behind the target!
/// Exact `fling_back_skill.nut`: `d_back = (dir(unhold -> target) + 3) % 6`; tries straight-rear `d_back` then
/// side-rear `(d_back+1)%6` and `(d_back+5)%6` around `u_tile` (`|dest.lvl - unhold.lvl| <= 1`, empty/unblocked).
#[inline]
pub fn find_fling_dest(b: &FlatBattleState, u_tile: i16, t_tile: i16) -> i16 {
    if u_tile < 0 || t_tile < 0 {
        return -1;
    }
    let uu = u_tile as usize;
    let tu = t_tile as usize;
    if uu >= b.map.n_tiles || tu >= b.map.n_tiles {
        return -1;
    }
    if (b.map.levels[tu] - b.map.levels[uu]).abs() > 1 {
        return -1;
    }
    let mut dir_ut: Option<usize> = None;
    for d in 0..6 {
        if b.map.neighbors[uu][d] == t_tile {
            dir_ut = Some(d);
            break;
        }
    }
    let d0 = match dir_ut {
        Some(d) => d,
        None => return -1,
    };
    let d_back = (d0 + 3) % 6;
    let cand_dirs = [d_back, (d_back + 1) % 6, (d_back + 5) % 6];
    for &cd in &cand_dirs {
        let dest = b.map.neighbors[uu][cd];
        if dest < 0 {
            continue;
        }
        let du = dest as usize;
        if du < b.map.n_tiles
            && b.occ_actor[du] < 0
            && b.map.static_blocked[du] == 0
            && (b.map.levels[du] - b.map.levels[uu]).abs() <= 1
        {
            return dest;
        }
    }
    -1
}

/// Exact Battle Brothers + Reforged 0.9.3 Unhold `actives.fling_back` execution:
/// - Auto-hits (completely bypasses MDef & Shieldwall!);
/// - Flings adjacent defender behind the Unhold (`u_tile`'s rear or side-rear tile), stripping Shieldwall/Spearwall/Riposte;
/// - Unhold immediately steps into defender's vacated tile ignoring ZoC;
/// - Applies +10 Fatigue, Stagger, and base `10 + drop_lvl * 10` HP damage through `DamageReceivedTotalMult`.
pub fn execute_fling_back(b: &mut FlatBattleState, atk_uid: usize, tgt_uid: usize) -> bool {
    if atk_uid >= b.n_actors || tgt_uid >= b.n_actors || atk_uid == tgt_uid {
        return false;
    }
    if !b.actors[atk_uid].alive() || !b.actors[tgt_uid].alive() || !b.actors[atk_uid].same_layer(&b.actors[tgt_uid]) {
        return false;
    }
    if (b.actors[atk_uid].skills & SK_FLING_BACK) == 0 || b.actors[atk_uid].is_rooted() || b.actors[atk_uid].ap < 4 {
        return false;
    }
    let eff_fat = b.actors[atk_uid].active_skill_fat_cost(20);
    if !b.actors[atk_uid].can_afford_skill_fat(eff_fat) {
        return false;
    }
    if (b.actors[tgt_uid].flags & FL_IMM_KB) != 0
        || b.actors[tgt_uid].is_rooted()
        || (b.actors[tgt_uid].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) != 0
        || ((b.actors[tgt_uid].effects2 & EFF2_UC_FUNERAL_SHROUDS) != 0 && b.actors[tgt_uid].uc_mummy_wraps_intact())
    {
        return false;
    }
    let u_tile = b.actors[atk_uid].tile;
    let t_tile = b.actors[tgt_uid].tile;
    let dest = find_fling_dest(b, u_tile, t_tile);
    if dest < 0 {
        return false;
    }

    // Spend Unhold AP & Fatigue
    b.actors[atk_uid].ap -= 4;
    b.actors[atk_uid].pay_action_fatigue(eff_fat);
    b.actors[atk_uid].used_skill = 1;

    if b.actors[tgt_uid].mount.is_solid() {
        b.actors[tgt_uid].add_fatigue(10);
        super::mount::held_in_saddle(b, tgt_uid);
        return true;
    }

    // Displace defender behind Unhold & Unhold steps into vacated tile ignoring ZoC
    let lvl_diff = (b.map.levels[dest as usize] - b.map.levels[t_tile as usize]).abs() as i32;
    b.occ_actor[u_tile as usize] = -1;
    b.occ_actor[t_tile as usize] = atk_uid as i16;
    b.occ_actor[dest as usize] = tgt_uid as i16;
    b.actors[tgt_uid].tile = dest;
    b.actors[atk_uid].tile = t_tile;
    b.actors[atk_uid].tiles_moved += 1;
    b.actors[atk_uid].deep_cuts_target_uid = -1;
    b.refresh_dynamic_auras();

    // Strip target defensive stances & add +10 Fatigue (vanilla `fling_back_skill.nut` does NOT apply Stagger!)
    b.actors[tgt_uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    if !b.actors[tgt_uid].is_uc_deathless() && b.actors[tgt_uid].uses_fatigue() {
        b.actors[tgt_uid].fat = (b.actors[tgt_uid].fat + 10).min(b.actors[tgt_uid].fat_max);
    }

    // Exact vanilla `fling_back_skill.nut:143` + `config/character.nut:80`: `10 + 10 * max(0, |dest_lvl - src_lvl| - 1)`
    let raw_dmg = 10 + (lvl_diff - 1).max(0) * 10;
    let mut recv_m = b.actors[tgt_uid].taken_mult() * super::talents::company_mult(&b.actors[tgt_uid]) * super::talents::pact_mult(&b.actors[tgt_uid]);
    if (b.actors[tgt_uid].effects & EFF_UNYIELDING) != 0 && b.actors[tgt_uid].hp_pct() < 0.5 {
        recv_m *= 0.85;
    }
    let hp_dmg = ((raw_dmg as f32) * recv_m).floor().max(1.0) as i32;
    b.actors[tgt_uid].apply_hp_damage_uc_aware(hp_dmg as i16);
    super::talents::on_wounded(b, tgt_uid, hp_dmg);
    if b.actors[atk_uid].side == 0 {
        b.p_dmg += hp_dmg;
    } else {
        b.e_dmg += hp_dmg;
    }

    if b.actors[tgt_uid].hp <= 0
        && (b.actors[tgt_uid].perks & PERK_PALE_UNLIFE) != 0
        && b.actors[tgt_uid].unlife_used == 0
    {
        b.actors[tgt_uid].unlife_used = 1;
        if b.actors[tgt_uid].is_uc_deathless() {
            b.actors[tgt_uid].set_uc_pool_pct(0.30);
        } else {
            b.actors[tgt_uid].hp = ((b.actors[tgt_uid].hp_max as f32) * 0.30).floor().max(1.0) as i16;
        }
        b.actors[tgt_uid].bleed_stacks = 0;
        b.actors[tgt_uid].poison_turns = 0;
    } else if trigger_nine_lives_if_eligible(b, tgt_uid) {
    } else if try_uc_rise_from_bones(b, tgt_uid) {
    } else if try_uc_deferred_death(b, tgt_uid) {
    }
    if b.actors[tgt_uid].hp <= 0 {
        let _ = try_command_link_share_death(b, tgt_uid, hp_dmg);
    }
    if b.actors[tgt_uid].hp <= 0 {
        on_actor_killed(b, Some(atk_uid), tgt_uid, false);
        return true;
    }
    if hp_dmg >= 15 {
        if super::talents::feels_wound(&b.actors[tgt_uid], hp_dmg) {
            check_struck(b, Some(atk_uid), tgt_uid);
        }
    }
    true
}

/// Free melee attack of `eu` on a mover (`actor.onAttackOfOpportunity`), nothing when it has none; whether it landed.
pub(super) fn opportunity_attack(b: &mut FlatBattleState, eu: usize, uid: usize) -> bool {
    let e = &b.actors[eu];
    let own = e.skill_slots[..(e.n_skill_slots as usize).min(MAX_SKILL_SLOTS)].iter().position(|sl| is_zoc_strike(sl.ssid));
    let p = if let Some(si) = own {
        let sl = e.skill_slots[si];
        AttackProfile {
            is_free_counter: true,
            ap_cost: 0,
            fat_cost: 0,
            fat_is_final: true,
            min_r: 1,
            max_r: (sl.max_r as i32).max(1),
            hit_bonus: sl.hit_bonus as i32,
            dir_mult: if sl.dir_mult_pct > 0 { (sl.dir_mult_pct as f32) * 0.01 } else { zoc_strike_direct(sl.ssid) },
            arm_mult: if sl.arm_mult_pct > 0 { (sl.arm_mult_pct as f32) * 0.01 } else { e.arm_mult },
            dmg_mult: if sl.dmg_mult_pct > 0 { (sl.dmg_mult_pct as f32) * 0.01 } else { 1.0 },
            use_shield: (sl.flags & SSLOT_FL_IGNORE_SH) == 0,
            dmg_meta: e.slot_dmg_meta[si],
            slot_wep_meta: e.slot_wep_meta[si],
            sec_flags: sl.sec_flags16(),
            ..AttackProfile::default()
        }
    } else if (e.flags2 & FL2_LIVE_SKILLS) != 0 && e.primary_attack_slot_idx().is_none() {
        return false;
    } else {
        AttackProfile { is_free_counter: true, ap_cost: 0, fat_cost: 0, ..AttackProfile::reaction_of(e) }
    };
    let own = own.map(|si| e.skill_slots[si].ssid);
    let harmless = e.dmg_max <= 0;
    let hit = if own.is_some() && harmless {
        // A sapling only grabs.
        b.rng.randint(1, 100) <= super::calc_hitchance(b, eu, uid, &p)
    } else {
        execute_attack_report_hit(b, eu, uid, &p).1
    };
    if !hit || !b.actors[uid].alive() {
        return hit;
    }
    match own {
        Some(SSID_TAIL_SLAM_ZOC) => {
            let t = &b.actors[uid];
            let stun = t.flags & FL_IMM_STUN == 0 && !t.is_stunned() && !b.expected_afterstate_mode && b.rng.randint(1, 2) == 1;
            if stun {
                b.stun(uid, 1);
            } else {
                b.daze(uid, 2);
            }
        }
        Some(strike) => {
            b.stagger(uid);
            if strike == SSID_UPROOT_ZOC && b.actors[eu].beast.kind == BeastKind::Schrat {
                super::beasts::entangle(b, uid);
            }
        }
        None => {}
    }
    hit
}

/// Direct share of a free strike whose client sent none.
fn zoc_strike_direct(ssid: u8) -> f32 {
    match ssid {
        SSID_UPROOT_ZOC => 0.50,
        SSID_TAIL_SLAM_ZOC => 0.35,
        _ => 0.40,
    }
}

/// Whether `eu`'s spearwall meets `mover` (`actor.onMovementInZoneOfControl`): without spear mastery it is
/// spent as soon as another enemy stands in contact.
pub(super) fn spearwall_ready(b: &FlatBattleState, eu: usize, mover: usize) -> bool {
    let e = &b.actors[eu];
    if e.is_airborne() || b.actors[mover].is_airborne() || e.effects & EFF_SPEARWALL == 0 || !e.has_ground_zoc() || e.tile < 0 {
        return false;
    }
    if e.perks & PERK_MAST_SPEAR != 0 {
        return true;
    }
    let others = b.map.neighbors[e.tile as usize].iter().filter(|&&t| {
        t >= 0 && (b.map.levels[t as usize] - b.map.levels[e.tile as usize]).abs() <= 1
            && usize::try_from(b.occ_actor[t as usize])
                .is_ok_and(|o| o != mover && b.actors[o].side != e.side && b.actors[o].has_ground_zoc())
    }).count();
    others + usize::from(b.actors[mover].has_ground_zoc()) <= 1
}

/// `actor.onMovementFinish` after a move, leap or charge of its own: whoever faces more enemies than before
/// this turn may lose heart, and burning ground burns.
pub(super) fn settle_arrival(b: &mut FlatBattleState, uid: usize) {
    let a = &b.actors[uid];
    let (tile, side, air) = (a.tile, a.side, a.is_airborne());
    if a.morale != MORALE_FLEEING {
        let difficulty = (50 - i32::from(a.xp_val) / 10).max(10);
        for next in b.map.neighbors[tile as usize] {
            let Some(other) = (next >= 0).then(|| b.occ_actor[next as usize]).filter(|&o| o >= 0) else { continue };
            let other = other as usize;
            if b.actors[other].side == side || !b.actors[other].alive() || b.actors[other].is_airborne() != air {
                continue;
            }
            let foes = zoc_count_at_layer(b, next, b.actors[other].side, air) as i8;
            if b.actors[other].max_foes < foes {
                check_morale_dir(b, other, -1, difficulty);
                b.actors[other].max_foes = foes;
            }
        }
    }
    b.actors[uid].max_foes = zoc_count_at_layer(b, tile, side, air).max(1) as i8;
    if !air && b.fire_tile_turns[tile as usize] > 0 {
        apply_fire_tile_damage(b, uid);
    }
    super::flight::validate_kingfisher_links(b);
}

/// The same after a push or pull: the victim itself may lose heart among more enemies.
pub fn settle_push(b: &mut FlatBattleState, uid: usize) {
    let a = &b.actors[uid];
    let air = a.is_airborne();
    let (tile, foes) = (a.tile, zoc_count_at_layer(b, a.tile, a.side, air) as i8);
    if a.max_foes < foes {
        check_morale_dir(b, uid, -1, 40);
    }
    b.actors[uid].max_foes = foes.max(1);
    if !air && b.fire_tile_turns[tile as usize] > 0 {
        apply_fire_tile_damage(b, uid);
    }
    super::flight::validate_kingfisher_links(b);
}

/// What `rf_line_breaker` leaves behind once both have moved.
pub fn line_broken(b: &mut FlatBattleState, uid: usize, shoved: usize) {
    if b.actors[uid].talents.has(Talent::OathFortified) {
        b.stagger(shoved);
    }
    b.refresh_dynamic_auras();
    settle_push(b, shoved);
}

/// Move actor to reachable tile `dest` (costs AP/Fatigue; clears stances; triggers enemy ZoC AoOs unless covered/footwork).
pub fn move_actor_opts(b: &mut FlatBattleState, uid: usize, dest: i16, ap_cost: i16, fat_cost: i16, steps: i8, ignore_zoc: bool) -> bool {
    if dest < 0 || (dest as usize) >= b.map.n_tiles || b.occ_actor[dest as usize] >= 0 {
        return false;
    }
    let old_t = b.actors[uid].tile;
    if old_t == dest {
        return false;
    }
    let covered = (b.actors[uid].effects & EFF_COVERED_BY_ALLY) != 0;
    // Gen 88 (#43): Fly Swarm +4 Fatigue upon starting movement
    apply_fly_swarm_action_fatigue(b, uid);
    let conquered = b.actors[uid].talents.has(Talent::Vanquisher) && b.actors[uid].has_gain_ground_tile(dest);
    // Gen 88 (#39): Moving clears Gain Ground tiles
    b.actors[uid].clear_gain_ground_tiles();
    let mover_air = b.actors[uid].is_airborne();
    // Check ZoC AoO if leaving hostile same-layer ZoC (bypassed by Footwork or `rf_cover_ally`)
    if !ignore_zoc && !covered && !slips_away(b, uid, old_t) && zoc_count_at_layer(b, old_t, b.actors[uid].side, mover_air) > 0 {
        let side = b.actors[uid].side;
        for d in 0..6 {
            let nb = b.map.neighbors[old_t as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let eu = b.occ_actor[nb as usize] as usize;
                let lvl_ok = mover_air || (b.map.levels[nb as usize] - b.map.levels[old_t as usize]).abs() <= 1;
                if b.actors[eu].side != side && b.actors[eu].has_zoc_on_layer(mover_air) && lvl_ok
                {
                    let rode = b.actors[uid].mount.riding;
                    let hit = opportunity_attack(b, eu, uid);
                    // Thrown off his mount he has no action points left to walk on.
                    if !b.actors[uid].alive() || rode && !b.actors[uid].mount.riding && b.actors[uid].ap <= 0 {
                        return false;
                    }
                    if hit && !b.expected_afterstate_mode {
                        // The first blow that lands ends the walk (measured in the game): nobody strikes after it,
                        // the walker keeps its tile and has paid for the first step.
                        let steps = i16::from(steps.max(1));
                        let a = &mut b.actors[uid];
                        a.ap = (a.ap - (ap_cost / steps).max(1)).max(0);
                        a.spend_move_fatigue(fat_cost / steps);
                        a.zoc_pass = false;
                        return false;
                    }
                }
            }
        }
    }
    // Check hostile Spearwall trigger upon stepping adjacent to a Spearwall unit (grounded movers only)
    let side = b.actors[uid].side;
    if !b.actors[uid].is_airborne() {
        for d in 0..6 {
            let nb = b.map.neighbors[dest as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let eu = b.occ_actor[nb as usize] as usize;
                if b.actors[eu].side != side && spearwall_ready(b, eu, uid)
                    && (b.map.levels[nb as usize] - b.map.levels[dest as usize]).abs() <= 1
                {
                    let mut p = AttackProfile::primary_of(&b.actors[eu]);
                    p.ap_cost = 0;
                    p.fat_cost = 0;
                    p.spearwall_reaction = true;
                    let hp_before = b.actors[uid].hp;
                    let arm_before = b.actors[uid].body_arm + b.actors[uid].head_arm;
                    let sh_before = b.actors[uid].uc_mummy_shell[0] + b.actors[uid].uc_mummy_shell[1];
                    execute_attack(b, eu, uid, &p);
                    if !b.actors[uid].alive() {
                        return false;
                    }
                    // Spearwall hit repels the stepping actor back to `old_t` (still spends AP/fat)!
                    if b.actors[uid].hp < hp_before
                        || (b.actors[uid].body_arm + b.actors[uid].head_arm) < arm_before
                        || (b.actors[uid].uc_mummy_shell[0] + b.actors[uid].uc_mummy_shell[1]) < sh_before
                    {
                        b.actors[uid].ap = (b.actors[uid].ap - ap_cost).max(0);
                        b.actors[uid].spend_move_fatigue(fat_cost);
                        b.actors[uid].effects &= !EFF_COVERED_BY_ALLY;
                        return false;
                    }
                }
            }
        }
    }
    let cur_t = b.actors[uid].tile;
    if !b.actors[uid].alive_on_map() || b.occ_actor[dest as usize] >= 0 || cur_t == dest {
        return false;
    }
    if cur_t >= 0 && (cur_t as usize) < b.map.n_tiles && b.occ_actor[cur_t as usize] == uid as i16 {
        b.occ_actor[cur_t as usize] = -1;
    }
    if old_t >= 0 && old_t != cur_t && (old_t as usize) < b.map.n_tiles && b.occ_actor[old_t as usize] == uid as i16 {
        b.occ_actor[old_t as usize] = -1;
    }
    b.occ_actor[dest as usize] = uid as i16;
    let came_from_cover = b.concealed(uid);
    b.actors[uid].tile = dest;
    if !came_from_cover || !b.concealed(uid) || b.actors[uid].enemy_contact == EnemyContact::Revealed {
        b.actors[uid].enemy_contact = EnemyContact::Tracked;
    }
    b.observe_adjacent(uid);
    b.actors[uid].soul.step(steps.max(0) as u8, b.round);
    b.actors[uid].zoc_pass = false;
    b.actors[uid].ap = (b.actors[uid].ap - ap_cost).max(0);
    if ignore_zoc && b.actors[uid].mount.riding {
        // Footwork and the like: a skill of the rider, no step of the mount.
        b.actors[uid].spend_skill_fat(fat_cost);
        super::mount::after_escape(b, uid, old_t);
    } else {
        b.actors[uid].spend_move_fatigue(fat_cost);
        super::mount::after_move(&mut b.actors[uid], steps, ap_cost);
    }
    b.actors[uid].tiles_moved += steps;
    if b.actors[uid].mount.riding && b.actors[uid].front.has(frontier::REAVER) {
        b.actors[uid].front.reaver_steps=b.actors[uid].front.reaver_steps.saturating_add(steps.max(0) as u8);
    }
    if b.actors[uid].perks & PERK_VIGOROUS_ASSAULT != 0 {
        b.actors[uid].va_tiles = b.actors[uid].va_tiles.saturating_add(steps.max(0) as u8);
    }
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    b.actors[uid].passing_step_ready = 0;
    b.actors[uid].double_strike_active = 0;
    b.actors[uid].deep_cuts_target_uid = -1;
    // Gen 88 (#77): `perk.rf_opportunist` stepping onto an unused hostile corpse restores +1 throwing ammo & primes 0-AP/0.5x-Fat throw!
    if b.active_uid == uid as i16
        && (b.actors[uid].perks2 & PERK2_OPPORTUNIST) != 0
        && (b.actors[uid].flags & FL_IS_THROW) != 0
        && b.actors[uid].ammo_max > 0
    {
        let ct = b.corpse_tile[dest as usize];
        let corpse_is_ally = if b.actors[uid].side == 0 {
            (ct & CORPSE_SIDE1) == 0
        } else {
            (ct & CORPSE_SIDE1) != 0
        };
        if (ct & CORPSE_PRESENT) != 0 && (ct & CORPSE_OPPORTUNIST_USED) == 0 && !corpse_is_ally {
            b.corpse_tile[dest as usize] |= CORPSE_OPPORTUNIST_USED;
            b.actors[uid].ammo = (b.actors[uid].ammo + 1).min(b.actors[uid].ammo_max);
            b.actors[uid].opp_primed = 1;
        }
    }
    // Gen 88 (#37): Leaving tile immediately breaks covered-by-ally link; provider moving >1 breaks covering link!
    if covered || b.actors[uid].covered_by_uid >= 0 {
        clear_cover_ally_link(b, uid);
    }
    if b.actors[uid].cover_ally_uid >= 0 {
        validate_cover_ally_links(b, uid);
    }
    // Local `perk.bgp_iron_juggernaut`: straight-line movement >= 2 hexes charges next melee hit (+flat dmg & 50% stagger)
    if (b.actors[uid].perks2 & PERK2_BGP_IRON_JUGGERNAUT) != 0 {
        let mut is_straight = false;
        if steps >= 2 && old_t >= 0 {
            let max_s = (steps as usize).max(2).min(6);
            'ray: for dir in 0..6 {
                let mut cur = old_t;
                for step_i in 1..=max_s {
                    let nb = b.map.neighbors[cur as usize][dir];
                    if nb < 0 {
                        break;
                    }
                    cur = nb;
                    if cur == dest {
                        if step_i >= 2 {
                            is_straight = true;
                        }
                        break 'ray;
                    }
                }
            }
        }
        if is_straight {
            b.actors[uid].effects |= EFF_IJUG_CHARGED;
        } else {
            b.actors[uid].effects &= !EFF_IJUG_CHARGED;
        }
    }
    // Round 14 (#149/#150/#163): Recompute dynamic auras after actor displacement.
    b.refresh_dynamic_auras();
    b.sync_aura_receivers(uid);
    super::flight::validate_kingfisher_links(b);
    if b.actors[uid].beast.kind == BeastKind::LindwurmHead {
        if let Some(tail) = b.actors[uid].other_half() {
            // `lindwurm.onMovementFinish`: the tail is next.
            b.move_actor_to_tq_front(tail);
        }
    }
    super::talents::after_walk(b, uid);
    super::veterans::take_ground(&mut b.actors[uid], conquered);
    b.actors[uid].talents.drive.hidden[1] = false;
    settle_arrival(b, uid);
    if b.field.active {super::frontier::drink(b,uid);}
    true
}

#[inline]
pub fn move_actor(b: &mut FlatBattleState, uid: usize, dest: i16, ap_cost: i16, fat_cost: i16, steps: i8) -> bool {
    move_actor_opts(b, uid, dest, ap_cost, fat_cost, steps, false)
}

/// Walks to `dest` along `grid`. Also true for a unit that a blow in passing stopped or killed: it has acted.
pub fn walk_along(b: &mut FlatBattleState, uid: usize, dest: i16, grid: &ReachGrid) -> bool {
    let (t, ap) = (dest as usize, b.actors[uid].ap);
    move_actor(b, uid, dest, grid.best_ap[t], grid.best_fat[t], grid.best_steps[t]) || !b.actors[uid].alive_on_map() || b.actors[uid].ap != ap
}
