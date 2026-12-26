//! Flight combat mechanics (`pale_sovereign/flight.nut` V4.0 §2.1–§2.9, §7.6):
//! stance transitions, hover upkeep & forced landing, wing injury, crash falls,
//! `pale_fly_over`, `pale_pass_under`, and airborne net/web hit resolution.

use super::accuracy::calc_hitchance;
use super::effects::{apply_direct_hp_damage, apply_fire_tile_damage, apply_unowned_damage, clear_cover_ally_link, on_actor_used_active_skill, on_non_free_skill_executed, validate_cover_ally_links};
use super::movement::{opportunity_attack, settle_arrival, spearwall_ready};
use super::profile::AttackProfile;
use crate::hex::{slips_away, zoc_count_at, zoc_count_at_layer};
use crate::state::*;

/// Vanilla `Const.Tactical.TerrainType` (`None` when unknown): `0` = Impassable border, `9` = DeepWater.
#[inline]
pub fn terrain_type(b: &FlatBattleState, tile: i16) -> Option<u8> {
    if tile < 0 || (tile as usize) >= b.map.n_tiles {
        return Some(0);
    }
    b.map.tile_types[tile as usize].checked_sub(1)
}

/// `F.canHoverAt(tile)` (§2.1.1): empty, unblocked, and neither `Impassable` (`0`) nor `DeepWater` (`9`).
#[inline]
pub fn can_hover_at(b: &FlatBattleState, tile: i16) -> bool {
    if tile < 0 || (tile as usize) >= b.map.n_tiles {
        return false;
    }
    let tu = tile as usize;
    b.occ_actor[tu] < 0
        && b.map.static_blocked[tu] == 0
        && !matches!(terrain_type(b, tile), Some(0 | 9))
}

/// `F.canFlyThrough(actor, tile)` (§2.1.1): any non-border (`!= Impassable`) tile not occupied by a hostile airborne unit.
/// Allows flying over trees, walls, boulders, deep water, ground enemies, and allied units.
#[inline]
pub fn can_fly_through(b: &FlatBattleState, uid: usize, tile: i16) -> bool {
    if tile < 0 || (tile as usize) >= b.map.n_tiles {
        return false;
    }
    if matches!(terrain_type(b, tile), Some(0)) {
        return false;
    }
    let occ = b.occ_actor[tile as usize];
    if occ >= 0 && (occ as usize) != uid {
        let oa = &b.actors[occ as usize];
        if oa.alive() && oa.is_airborne() && oa.side != b.actors[uid].side {
            return false;
        }
    }
    true
}

/// Clear any active `effects.pale_eagle_marked` maintained by `caster_uid` (on land, crash, or death, §2.7).
pub fn clear_eagle_mark_owned_by(b: &mut FlatBattleState, caster_uid: usize) {
    if caster_uid >= b.n_actors {
        return;
    }
    let prev = b.actors[caster_uid].flight.marked_target_uid;
    b.actors[caster_uid].flight.marked_target_uid = -1;
    if prev >= 0 && (prev as usize) < b.n_actors {
        let still_marked = (0..b.n_actors).any(|u| {
            u != caster_uid
                && b.actors[u].alive()
                && b.actors[u].is_airborne()
                && b.actors[u].flight.marked_target_uid == prev
        });
        if !still_marked {
            b.actors[prev as usize].flight.flags &= !FL_FLIGHT_EAGLE_MARKED;
        }
    }
}

/// Switch `uid` between `Grounded` (`false`) and `Airborne` (`true`), updating RDef (`-20` total aloft vs `-10` mounted / `0` solo),
/// Vision (`+3` aloft), stances, `FL_FLIGHT_RSA` conversion on landing, dynamic auras, and immediate ground fire (§2.1, §2.3, §2.6).
pub fn set_airborne(b: &mut FlatBattleState, uid: usize, airborne: bool) {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].is_airborne() == airborne {
        return;
    }
    if airborne {
        clear_cover_ally_link(b, uid);
        let a = &mut b.actors[uid];
        a.flight.flags |= FL_FLIGHT_CAN_FLY | FL_FLIGHT_AIRBORNE;
        let rdef_delta = if a.mount.riding { -10 } else { -20 };
        a.add_flat_defense(0, rdef_delta);
        a.vision = (a.vision + 3).min(20);
        a.effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
        b.refresh_dynamic_auras();
    } else {
        clear_eagle_mark_owned_by(b, uid);
        let had_rsa = b.actors[uid].is_rider_stunned_aloft();
        {
            let a = &mut b.actors[uid];
            a.flight.flags &= !(FL_FLIGHT_AIRBORNE | FL_FLIGHT_RSA);
            let rdef_delta = if a.mount.riding { 10 } else { 20 };
            a.add_flat_defense(0, rdef_delta);
            a.vision = (a.vision - 3).max(1);
            if had_rsa {
                a.stun_turns = a.stun_turns.max(1);
                a.effects |= EFF_STUNNED;
                a.ap = 0;
            }
        }
        b.refresh_dynamic_auras();
        let tile = b.actors[uid].tile;
        if tile >= 0 && (tile as usize) < b.map.n_tiles && b.fire_tile_turns[tile as usize] > 0 {
            apply_fire_tile_damage(b, uid);
        }
    }
}

/// Passive wing injury check (`<= 35%` mount durability or `<= 30%` solo flyer HP; pure ghost flyers exempt, §2.7).
#[inline]
pub fn check_wing_injury(b: &mut FlatBattleState, uid: usize) {
    if uid >= b.n_actors || !b.actors[uid].alive() || !b.actors[uid].is_flyer() {
        return;
    }
    let a = &mut b.actors[uid];
    if a.is_flying_rider() {
        if a.mount.rider != RiderKind::Spectral
            && i32::from(a.mount.dur) * 100 <= i32::from(a.mount.dur_max.max(1)) * 35
        {
            a.flight.flags |= FL_FLIGHT_WING_INJ;
        }
    } else if a.is_solo_flyer() && (a.effects & EFF_GHOST_RACIAL) == 0 {
        if i32::from(a.hp) * 100 <= i32::from(a.hp_max.max(1)) * 30 {
            a.flight.flags |= FL_FLIGHT_WING_INJ;
        }
    }
}

/// Clear wing injury when healed strictly above threshold (e.g. `pale_vulture_scavenge`, §2.7).
#[inline]
pub fn refresh_wing_injury_after_heal(a: &mut FlatActor) {
    if !a.flight.has_wing_injury() {
        return;
    }
    if a.is_flying_rider() {
        if i32::from(a.mount.dur) * 100 > i32::from(a.mount.dur_max.max(1)) * 35 {
            a.flight.flags &= !FL_FLIGHT_WING_INJ;
        }
    } else if a.is_solo_flyer() {
        if i32::from(a.hp) * 100 > i32::from(a.hp_max.max(1)) * 30 {
            a.flight.flags &= !FL_FLIGHT_WING_INJ;
        }
    }
}

/// Base `100% Full` crash fall damage (§2.6):
/// - Flying rider: `30 + floor(LoadWeight * 0.50)`
/// - Solo flyer: `24 + (SizeValue + SelfWeight) * 2`
#[inline]
pub fn full_crash_fall_base(a: &FlatActor) -> i32 {
    if a.is_solo_flyer() || !a.mount.riding {
        24 + i32::from(a.flight.body_weight) * 2
    } else {
        30 + (i32::from(a.mount.load.max(0)) / 2)
    }
}

/// Apply shared crash fall (`full_share == true` -> `100% Full` 50/50 split for net/web/tentacle;
/// `full_share == false` -> `50% Full` 25/25 split for body stun / Alp sleep), strictly enforcing
/// the Anti-Double-Dismount Iron Law (`set_airborne(false)` BEFORE mount durability subtraction & `settle`, §2.6).
pub fn apply_shared_crash_fall(
    b: &mut FlatBattleState,
    attacker: Option<usize>,
    target: usize,
    full_share: bool,
    preserve_sleep: bool,
) {
    if target >= b.n_actors || !b.actors[target].alive() || !b.actors[target].is_airborne() {
        return;
    }
    let saved_sleep = preserve_sleep && b.actors[target].is_sleeping();
    let saved_sleep_turns = b.actors[target].beast.sleep_turns;

    let full = full_crash_fall_base(&b.actors[target]);
    let pool = if full_share { full } else { full / 2 };
    let is_rider = b.actors[target].is_flying_rider();
    let (mut actor_dmg, mount_dmg) = if is_rider {
        let r = pool / 2;
        (r, pool - r)
    } else {
        (pool, 0)
    };
    if b.actors[target].flight.has_obsidian_plate() {
        actor_dmg = mount_floor(actor_dmg as f32 * 0.80);
    }

    // 1. Switch to grounded FIRST and start 2-turn takeoff lock so lethal mount share never triggers a 2nd aerial fall!
    b.actors[target].flight.stance_lock_until = b.round.saturating_add(2);
    set_airborne(b, target, false);
    if !b.actors[target].alive() {
        return;
    }

    // 2. Deduct mount share directly from durability (bypasses barding/saddle!) + check wing injury.
    if is_rider && mount_dmg > 0 {
        b.actors[target].mount.dur = (b.actors[target].mount.dur - mount_dmg as i16).max(0);
        check_wing_injury(b, target);
    }

    // 3. Apply +5 impact fatigue and direct rider/solo HP damage (bypasses armor!).
    b.actors[target].add_fatigue(5);
    if actor_dmg > 0 {
        match attacker {
            Some(atk) => apply_direct_hp_damage(b, atk, target, actor_dmg as i16),
            None => apply_unowned_damage(b, target, actor_dmg as i16),
        }
    }
    check_wing_injury(b, target);

    // 4. Restore sleep if Alp sleep triggered the crash (`on_hurt` wakes sleepers on normal hits, §2.6).
    if saved_sleep && b.actors[target].alive() {
        b.actors[target].effects |= EFF_SLEEPING;
        b.actors[target].beast.sleep_turns = saved_sleep_turns.max(1);
    }

    // 5. If mount durability hit 0 from the 50%/25% fall share, settle performs standard ground dismount ONLY.
    if b.actors[target].alive() {
        super::mount::settle(b, target);
        if saved_sleep && b.actors[target].alive() {
            b.actors[target].effects |= EFF_SLEEPING;
            b.actors[target].beast.sleep_turns = saved_sleep_turns.max(1);
        }
    }
}

/// Apply `100% Full` rider-only crash fall when the mount's durability drops to `<= 0` while airborne (§2.6).
/// Caller (`mount::settle`) then runs standard `dismount(b, uid)`.
pub fn apply_aerial_mount_death_fall(b: &mut FlatBattleState, uid: usize) {
    if uid >= b.n_actors || !b.actors[uid].alive() || !b.actors[uid].is_airborne() {
        return;
    }
    let mut rider_dmg = full_crash_fall_base(&b.actors[uid]);
    if b.actors[uid].flight.has_obsidian_plate() {
        rider_dmg = mount_floor(rider_dmg as f32 * 0.80);
    }
    b.actors[uid].flight.stance_lock_until = b.round.saturating_add(2);
    set_airborne(b, uid, false);
    if !b.actors[uid].alive() {
        return;
    }
    b.actors[uid].add_fatigue(5);
    if rider_dmg > 0 {
        apply_unowned_damage(b, uid, rider_dmg as i16);
    }
}

/// Called when Alp `actives.sleep` lands on `target`: forces crash landing + `50% Full` while staying asleep (§2.6).
pub fn on_sleep_applied_to_flyer(b: &mut FlatBattleState, caster: Option<usize>, target: usize) {
    if target < b.n_actors && b.actors[target].alive() && b.actors[target].is_airborne() {
        apply_shared_crash_fall(b, caster, target, false, true);
    }
}

/// Called when Kraken `actives.kraken_ensnare` grabs an airborne target (ignores `base_reach >= 9`, §2.9.4 #3).
pub fn on_kraken_ensnare_flyer(b: &mut FlatBattleState, tentacle: usize, target: usize) {
    if target < b.n_actors && b.actors[target].alive() && b.actors[target].is_airborne() {
        apply_shared_crash_fall(b, Some(tentacle), target, true, false);
    }
}

/// Ranged hit chance `[5, 95]` for `throw_net` / `pale_mount_web` against an airborne target (§2.2, §2.8).
pub fn net_hitchance_vs_airborne(b: &FlatBattleState, atk_uid: usize, tgt_uid: usize) -> i32 {
    let prof = AttackProfile {
        is_ranged: true,
        min_r: 1,
        max_r: 3,
        hit_bonus: 0,
        dist_pen: -4,
        use_shield: true,
        dmg_mult: 1.0,
        arm_mult: 1.0,
        ..AttackProfile::default()
    };
    calc_hitchance(b, atk_uid, tgt_uid, &prof)
}

/// True if `tgt` can be targeted by `throw_net` or `pale_mount_web` (including `base_reach < 9` giant immunity, §2.8 / §2.9.3).
#[inline]
pub fn can_net_target(t: &FlatActor) -> bool {
    t.alive_on_map()
        && !t.is_rooted()
        && (t.flags & FL_IMM_ROOT) == 0
        && (t.effects & EFF_GHOST_RACIAL) == 0
        && t.base_reach < 9
}

/// Resolve `throw_net` or `pale_mount_web` effect against `tgt_uid` (after AP/fatigue/item consumption).
/// Grounded targets are auto-hit (100%); airborne targets roll `RangedSkill` hit check (`net_hitchance_vs_airborne`)
/// and on hit crash to ground with `100% Full` 50/50 fall damage + root + 2T takeoff lock (§2.6, §2.8).
/// Returns `true` if the net/web hit and rooted the target.
pub fn resolve_net_or_web_hit(b: &mut FlatBattleState, atk_uid: usize, tgt_uid: usize, is_web: bool) -> bool {
    if tgt_uid >= b.n_actors || !can_net_target(&b.actors[tgt_uid]) {
        return false;
    }
    let eff_bit = if is_web { EFF_WEB } else { EFF_NET };
    if !b.actors[tgt_uid].is_airborne() {
        b.actors[tgt_uid].effects |= eff_bit;
        b.actors[tgt_uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
        validate_cover_ally_links(b, tgt_uid);
        return true;
    }
    let hc = net_hitchance_vs_airborne(b, atk_uid, tgt_uid);
    let hit = if b.expected_afterstate_mode {
        hc >= 50
    } else {
        b.rng.randint(1, 100) <= hc
    };
    if !hit {
        return false;
    }
    b.actors[tgt_uid].effects |= eff_bit;
    b.actors[tgt_uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    validate_cover_ally_links(b, tgt_uid);
    apply_shared_crash_fall(b, Some(atk_uid), tgt_uid, true, false);
    true
}

/// Turn-start flight lifecycle (§2.4):
/// - Flying rider aloft: 0 natural mount fatigue recovery (undoes `mount.start_turn` recovery), deducts `hov` once per round,
///   and if unable to pay (`mount.fat + hov > mount.fat_max`), triggers forced landing (`mount.fat = mount.fat_max`,
///   `forced_land_turns = 2`, `stance_lock_until = round + 2`).
/// - Applies `-2 AP` while `forced_land_turns > 0` (current & next turn).
pub fn on_turn_start_flight(b: &mut FlatBattleState, uid: usize) {
    if uid >= b.n_actors || !b.actors[uid].alive() || !b.actors[uid].is_flyer() {
        return;
    }
    let round = b.round.max(1);
    if b.actors[uid].is_flying_rider() && b.actors[uid].is_airborne() && b.actors[uid].wait_spent == 0 {
        if b.actors[uid].flight.last_upkeep_round != round {
            b.actors[uid].flight.last_upkeep_round = round;
            let hov = b.actors[uid].flight.effective_hover_fat();
            let cur_fat = b.actors[uid].mount.fat;
            let max_fat = b.actors[uid].mount.fat_max;
            if cur_fat + hov > max_fat {
                b.actors[uid].mount.fat = max_fat;
                b.actors[uid].flight.stance_lock_until = round.saturating_add(2);
                b.actors[uid].flight.forced_land_turns = 2;
                set_airborne(b, uid, false);
            } else {
                b.actors[uid].mount.fat = (cur_fat + hov).clamp(0, max_fat);
            }
        }
    }
    if b.actors[uid].alive() && b.actors[uid].flight.forced_land_turns > 0 && b.actors[uid].wait_spent == 0 {
        b.actors[uid].ap = (b.actors[uid].ap - 2).max(0);
    }
}

/// Turn-end flight lifecycle: decrements `forced_land_turns`, `FL_FLIGHT_RSA` stun turns, and updates solo `no_melee_turns`.
pub fn on_turn_end_flight(b: &mut FlatBattleState, uid: usize) {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return;
    }
    let a = &mut b.actors[uid];
    if a.flight.forced_land_turns > 0 {
        a.flight.forced_land_turns -= 1;
    }
    if a.is_rider_stunned_aloft() {
        if a.stun_turns > 0 {
            a.stun_turns -= 1;
        }
        if a.stun_turns <= 0 {
            a.stun_turns = 0;
            a.flight.flags &= !FL_FLIGHT_RSA;
        }
    }
    if a.is_solo_flyer() && a.is_airborne() {
        if a.hit_enemies_mask != 0 {
            a.flight.no_melee_turns = 0;
        } else {
            a.flight.no_melee_turns = a.flight.no_melee_turns.saturating_add(1);
        }
    } else {
        a.flight.no_melee_turns = 0;
    }
}

/// Check if `actives.pale_take_off` (`2 AP`) is legal right now (§2.3).
pub fn can_take_off(b: &FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    let a = &b.actors[uid];
    if !a.alive_on_map()
        || !a.is_flyer()
        || a.is_airborne()
        || a.is_rooted()
        || a.is_stunned()
        || a.flight.has_wing_injury()
        || !a.flight.stance_unlocked(b.round)
        || a.ap < 2
    {
        return false;
    }
    if a.is_flying_rider() && !a.mount.riding {
        return false;
    }
    let tko_fat = i16::from(a.flight.takeoff_fat.max(0));
    if a.is_flying_rider() {
        if a.mount.fat_left() < tko_fat {
            return false;
        }
    } else if !a.can_afford_skill_fat(tko_fat) {
        return false;
    }
    // Blocked when surrounded by >= 3 adjacent ground enemies (§2.3).
    let adj_ground_foes = b.map.neighbors[a.tile as usize]
        .into_iter()
        .filter(|&nb| {
            nb >= 0 && b.occ_actor[nb as usize] >= 0 && {
                let oa = &b.actors[b.occ_actor[nb as usize] as usize];
                oa.alive() && !oa.is_airborne() && oa.side != a.side && !oa.non_combatant()
            }
        })
        .count();
    adj_ground_foes < 3
}

/// Execute `actives.pale_take_off` (`2 AP`, triggers up to 1 ground OA if 1–2 ground ZoC enemies adjacent, §2.3).
pub fn execute_take_off(b: &mut FlatBattleState, uid: usize) -> bool {
    if !can_take_off(b, uid) {
        return false;
    }
    let tko_fat = i16::from(b.actors[uid].flight.takeoff_fat.max(0));
    b.actors[uid].ap -= 2;
    b.actors[uid].used_skill = 1;
    if b.actors[uid].is_flying_rider() {
        b.actors[uid].mount.add_fat(tko_fat);
    } else {
        b.actors[uid].spend_skill_fat(tko_fat);
    }
    let tile = b.actors[uid].tile;
    let side = b.actors[uid].side;
    // If 1–2 ground ZoC enemies are adjacent, taking off provokes 1 opportunity attack before lifting off (§2.3).
    if !slips_away(b, uid, tile) && zoc_count_at_layer(b, tile, side, false) > 0 {
        let my_lvl = b.map.levels[tile as usize];
        let mut attacker = None;
        for nb in b.map.neighbors[tile as usize] {
            if nb >= 0 && (b.map.levels[nb as usize] - my_lvl).abs() <= 1 && b.occ_actor[nb as usize] >= 0 {
                let eu = b.occ_actor[nb as usize] as usize;
                if b.actors[eu].side != side && b.actors[eu].has_ground_zoc() {
                    attacker = Some(eu);
                    break;
                }
            }
        }
        if let Some(eu) = attacker {
            let _ = opportunity_attack(b, eu, uid);
            if !b.actors[uid].alive()
                || b.actors[uid].is_stunned()
                || b.actors[uid].is_rooted()
                || (b.actors[uid].flight.flags & FL_FLIGHT_SOLO == 0 && !b.actors[uid].mount.riding)
            {
                return true;
            }
        }
    }
    b.actors[uid].flight.takeoff_round = b.round as i16;
    b.actors[uid].flight.stance_lock_until = b.round.saturating_add(2);
    set_airborne(b, uid, true);
    on_actor_used_active_skill(b, uid, false);
    on_non_free_skill_executed(b, uid, 2, false, false, false, false, false);
    true
}

/// Check if `actives.pale_land` (`2 AP`, `0` fatigue, allowed even while `FL_FLIGHT_RSA` is active!) is legal (§2.3, §2.6).
pub fn can_land(b: &FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    let a = &b.actors[uid];
    if !a.alive_on_map() || !a.is_airborne() || a.ap < 2 || !a.flight.land_unlocked(b.round) {
        return false;
    }
    // Normal stun blocks landing, whereas rider-head-stun-aloft (`FL_FLIGHT_RSA`) explicitly permits `pale_land` (§2.6)!
    if (a.stun_turns > 0 || (a.effects & EFF_STUNNED) != 0) && !a.is_rider_stunned_aloft() {
        return false;
    }
    can_hover_at_or_occupied_by_self(b, uid, a.tile)
}

#[inline]
fn can_hover_at_or_occupied_by_self(b: &FlatBattleState, uid: usize, tile: i16) -> bool {
    if tile < 0 || (tile as usize) >= b.map.n_tiles {
        return false;
    }
    let tu = tile as usize;
    (b.occ_actor[tu] < 0 || b.occ_actor[tu] == uid as i16)
        && b.map.static_blocked[tu] == 0
        && !matches!(terrain_type(b, tile), Some(0 | 9))
}

/// Execute `actives.pale_land` (`2 AP`, `0` fatigue, sets 2-turn takeoff cooldown, §2.3).
pub fn execute_land(b: &mut FlatBattleState, uid: usize) -> bool {
    if !can_land(b, uid) {
        return false;
    }
    b.actors[uid].ap -= 2;
    b.actors[uid].used_skill = 1;
    b.actors[uid].flight.stance_lock_until = b.round.saturating_add(2);
    set_airborne(b, uid, false);
    if b.actors[uid].alive() {
        on_actor_used_active_skill(b, uid, false);
        on_non_free_skill_executed(b, uid, 2, false, false, false, false, false);
    }
    true
}

/// Compute straight-line `actives.pale_pass_under` plans for a grounded unit (`(dest_tile, total_ap, total_fat, steps)`):
/// crosses 1 or 2 consecutive airborne units (friend or foe) in the same hex direction `d` onto an empty passable tile,
/// paying normal terrain/elevation step costs per crossed tile (§2.1.2).
pub fn find_pass_under_plans(b: &FlatBattleState, uid: usize) -> Vec<(i16, i16, i16, i8)> {
    let mut out = Vec::new();
    if uid >= b.n_actors {
        return out;
    }
    let a = &b.actors[uid];
    if !a.alive_on_map() || a.is_airborne() || a.is_rooted() || a.is_stunned() || a.ap < 2 {
        return out;
    }
    let avail_fat = a.move_fatigue_left();
    let start = a.tile;
    let climb = a.climb();
    let base_refund = if a.mount.riding && a.mount.light {
        (2 - i16::from(a.mount.refunded.min(2))).max(0)
    } else {
        0
    };
    for dir in 0..6 {
        let mut cur = start;
        let mut tot_ap = 0i16;
        let mut tot_fat = 0i16;
        let mut steps = 0i8;
        let mut refund_left = base_refund;
        let valid_air_chain = true;
        // Up to 2 consecutive airborne tiles, followed by 1 empty landing tile (2 or 3 steps total).
        for hop in 1..=3 {
            let next = b.map.neighbors[cur as usize][dir];
            if next < 0 || (next as usize) >= b.map.n_tiles {
                break;
            }
            let nu = next as usize;
            let occ = b.occ_actor[nu];
            if matches!(terrain_type(b, next), Some(0 | 9)) || (occ < 0 && b.map.static_blocked[nu] != 0) {
                break;
            }
            let dl = b.map.levels[nu] - b.map.levels[cur as usize];
            if dl.abs() > climb {
                break;
            }
            let (mut sap, sfat) = a.step_ap_fat(b.map.movement_key(nu), dl);
            if refund_left > 0 {
                sap = (sap - 1).max(1);
                refund_left -= 1;
            }
            tot_ap += sap;
            tot_fat += sfat;
            steps += 1;
            if tot_ap > a.ap || tot_fat > avail_fat {
                break;
            }
            if occ >= 0 {
                let oa = &b.actors[occ as usize];
                if hop <= 2 && oa.alive() && oa.is_airborne() {
                    cur = next;
                    continue;
                }
                break;
            } else {
                // Empty destination tile: legal iff we crossed at least 1 airborne unit (`hop >= 2`).
                if hop >= 2 && valid_air_chain {
                    out.push((next, tot_ap, tot_fat, steps));
                }
                break;
            }
        }
    }
    out
}

/// Public-view mirror of `find_pass_under_plans` (strictly zero FoW leakage).
pub fn find_pass_under_plans_view(view: &PublicBoardView<'_>, uid: usize) -> Vec<(i16, i16, i16, i8)> {
    let mut out = Vec::new();
    let b = view.raw;
    if uid >= b.n_actors || !view.is_alive_public(uid) {
        return out;
    }
    let a = &b.actors[uid];
    if a.tile < 0 || a.is_airborne() || a.is_rooted() || a.is_stunned() || a.ap < 2 {
        return out;
    }
    let avail_fat = a.move_fatigue_left();
    let start = a.tile;
    let climb = a.climb();
    let base_refund = if a.mount.riding && a.mount.light {
        (2 - i16::from(a.mount.refunded.min(2))).max(0)
    } else {
        0
    };
    for dir in 0..6 {
        let mut cur = start;
        let mut tot_ap = 0i16;
        let mut tot_fat = 0i16;
        let mut steps = 0i8;
        let mut refund_left = base_refund;
        for hop in 1..=3 {
            let next = b.map.neighbors[cur as usize][dir];
            if next < 0 || (next as usize) >= b.map.n_tiles {
                break;
            }
            let nu = next as usize;
            let occ = view.occ_actor_at(nu);
            if matches!(terrain_type(b, next), Some(0 | 9)) || (occ < 0 && b.map.static_blocked[nu] != 0) {
                break;
            }
            let dl = b.map.levels[nu] - b.map.levels[cur as usize];
            if dl.abs() > climb {
                break;
            }
            let (mut sap, sfat) = a.step_ap_fat(b.map.movement_key(nu), dl);
            if refund_left > 0 {
                sap = (sap - 1).max(1);
                refund_left -= 1;
            }
            tot_ap += sap;
            tot_fat += sfat;
            steps += 1;
            if tot_ap > a.ap || tot_fat > avail_fat {
                break;
            }
            if occ >= 0 {
                let ou = occ as usize;
                if hop <= 2 && view.is_alive_public(ou) && b.actors[ou].is_airborne() {
                    cur = next;
                    continue;
                }
                break;
            } else {
                if hop >= 2 {
                    out.push((next, tot_ap, tot_fat, steps));
                }
                break;
            }
        }
    }
    out
}

/// Execute `actives.pale_pass_under` to `dest` (§2.1.2 & §2.9.5 ②: pays sum of step AP/Fat, triggers ground OA on leaving ZoC,
/// records `tiles_moved` & `va_tiles` & `EFF_IJUG_CHARGED`, and checks spearwall at `dest`).
pub fn execute_pass_under(b: &mut FlatBattleState, uid: usize, dest: i16) -> bool {
    let Some((_, ap_cost, fat_cost, steps)) = find_pass_under_plans(b, uid).into_iter().find(|p| p.0 == dest) else {
        return false;
    };
    let old_t = b.actors[uid].tile;
    let side = b.actors[uid].side;
    let covered = (b.actors[uid].effects & EFF_COVERED_BY_ALLY) != 0;
    b.actors[uid].clear_gain_ground_tiles();

    // Pay full traversal AP & fatigue before leaving ground ZoC (`flight.nut:1844-1865`).
    b.actors[uid].ap = (b.actors[uid].ap - ap_cost).max(0);
    b.actors[uid].spend_move_fatigue(fat_cost);
    b.actors[uid].used_skill = 1;

    // Leaving ground ZoC provokes ground opportunity attacks; unlike step-by-step walking,
    // `pass_under` continues unless the actor dies, is rooted, or is stunned (`flight.nut:1688,1862`).
    if !covered && !slips_away(b, uid, old_t) && zoc_count_at(b, old_t, side) > 0 {
        let old_lvl = b.map.levels[old_t as usize];
        let mut attackers = [0usize; 6];
        let mut na = 0usize;
        for nb in b.map.neighbors[old_t as usize] {
            if nb >= 0 && (b.map.levels[nb as usize] - old_lvl).abs() <= 1 && b.occ_actor[nb as usize] >= 0 {
                let eu = b.occ_actor[nb as usize] as usize;
                if b.actors[eu].side != side && b.actors[eu].has_ground_zoc() {
                    attackers[na] = eu;
                    na += 1;
                }
            }
        }
        for &eu in &attackers[..na] {
            if !b.actors[uid].alive() || b.actors[uid].is_rooted() || b.actors[uid].is_stunned() {
                return true;
            }
            let _ = opportunity_attack(b, eu, uid);
            if !b.actors[uid].alive() || b.actors[uid].is_rooted() || b.actors[uid].is_stunned() {
                return true;
            }
        }
    }
    if !b.actors[uid].alive() || b.occ_actor[dest as usize] >= 0 {
        return false;
    }

    b.occ_actor[old_t as usize] = -1;
    b.occ_actor[dest as usize] = uid as i16;
    b.actors[uid].tile = dest;
    b.actors[uid].tiles_moved = b.actors[uid].tiles_moved.saturating_add(steps);
    b.actors[uid].va_tiles = b.actors[uid].va_tiles.saturating_add(steps.max(0) as u8);
    if steps >= 2 && (b.actors[uid].perks2 & PERK2_BGP_IRON_JUGGERNAUT) != 0 {
        b.actors[uid].effects |= EFF_IJUG_CHARGED;
    }
    b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    super::mount::after_move(&mut b.actors[uid], steps, ap_cost);
    clear_cover_ally_link(b, uid);
    b.refresh_dynamic_auras();
    settle_arrival(b, uid);

    // Check ground spearwall adjacent to `dest`.
    if b.actors[uid].alive() && !covered {
        let dest_lvl = b.map.levels[dest as usize];
        for nb in b.map.neighbors[dest as usize] {
            if nb >= 0 && (b.map.levels[nb as usize] - dest_lvl).abs() <= 1 && b.occ_actor[nb as usize] >= 0 {
                let eu = b.occ_actor[nb as usize] as usize;
                if b.actors[eu].side != side && spearwall_ready(b, eu, uid) {
                    let mut p_sw = AttackProfile::primary_of(&b.actors[eu]);
                    p_sw.ap_cost = 0;
                    p_sw.fat_cost = 0;
                    p_sw.fat_is_final = true;
                    p_sw.is_free_counter = true;
                    p_sw.spearwall_reaction = true;
                    let (_, hit) = super::attack::execute_attack_report_hit(b, eu, uid, &p_sw);
                    if hit && b.actors[uid].alive() && b.occ_actor[old_t as usize] < 0 {
                        b.occ_actor[dest as usize] = -1;
                        b.occ_actor[old_t as usize] = uid as i16;
                        b.actors[uid].tile = old_t;
                        b.refresh_dynamic_auras();
                        break;
                    }
                }
            }
        }
    }
    if b.actors[uid].alive() {
        on_actor_used_active_skill(b, uid, false);
        on_non_free_skill_executed(b, uid, ap_cost, false, false, false, false, false);
    }
    true
}
