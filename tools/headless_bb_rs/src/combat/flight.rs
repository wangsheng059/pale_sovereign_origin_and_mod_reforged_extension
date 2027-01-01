//! Flight combat mechanics (`pale_sovereign/flight.nut` V4.0 §2.1–§2.9, §7.6):
//! stance transitions, hover upkeep & forced landing, wing injury, crash falls,
//! `pale_fly_over`, `pale_pass_under`, and airborne net/web hit resolution.

use super::attack::execute_attack_report_hit;
use super::effects::{apply_direct_hp_damage, apply_fire_tile_damage, apply_unowned_damage, clear_cover_ally_link, on_actor_used_active_skill, on_non_free_skill_executed, validate_cover_ally_links};
use super::morale::check_mental;
use super::movement::{opportunity_attack, settle_arrival, settle_push, spearwall_ready};
use super::profile::{AttackProfile, MountStrike};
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

#[derive(Clone, Copy, PartialEq, Eq)]
pub(crate) enum AirAccess {
    Blocked,
    Transit,
    Hover,
}

// The caller has excluded borders and Impassable tiles.
#[inline]
fn hover_space(b: &FlatBattleState, tile: usize, terrain: Option<u8>) -> bool {
    b.occ_actor[tile] < 0 && b.map.static_blocked[tile] == 0 && terrain != Some(9)
}

/// Hover requires free space and excludes deep water; flying over it is legal.
#[inline]
pub fn can_hover_at(b: &FlatBattleState, tile: i16) -> bool {
    let terrain = terrain_type(b, tile);
    terrain != Some(0) && hover_space(b, tile as usize, terrain)
}

/// Classify a neighbor only once during air movement. Unknown terrain remains passable.
#[inline]
pub(crate) fn air_access(b: &FlatBattleState, uid: usize, tile: i16) -> AirAccess {
    let terrain = terrain_type(b, tile);
    if terrain == Some(0) {
        return AirAccess::Blocked;
    }
    let tu = tile as usize;
    let occ = b.occ_actor[tu];
    if occ >= 0 && (occ as usize) != uid {
        let oa = &b.actors[occ as usize];
        if oa.alive() && oa.is_airborne() && oa.side != b.actors[uid].side {
            return AirAccess::Blocked;
        }
    }
    if hover_space(b, tu, terrain) { AirAccess::Hover } else { AirAccess::Transit }
}

/// Flight through occupied tiles is blocked only by a live hostile flyer.
#[inline]
pub fn can_fly_through(b: &FlatBattleState, uid: usize, tile: i16) -> bool {
    air_access(b, uid, tile) != AirAccess::Blocked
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
        validate_kingfisher_links(b);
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
        validate_kingfisher_links(b);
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
            && i32::from(a.mount.dur) * 100 <= i32::from(a.mount.dur_max.max(1)) * i32::from(a.flight.wing_pct)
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
        if i32::from(a.mount.dur) * 100 > i32::from(a.mount.dur_max.max(1)) * i32::from(a.flight.wing_pct) {
            a.flight.flags &= !FL_FLIGHT_WING_INJ;
        }
    } else if a.is_solo_flyer() {
        if i32::from(a.hp) * 100 > i32::from(a.hp_max.max(1)) * 30 {
            a.flight.flags &= !FL_FLIGHT_WING_INJ;
        }
    }
}

/// V4.1 Rule 1 + Spec Addendum 3 (`#139`): Unified base hover weight `W`
/// (excluding `+5` wing injury and `-3` bat night discount):
/// - Solo flyer: `W = SizeValue + SelfWeight` (`3, 5, 7, 9, 11`, Gargoyle `19`)
/// - Flying rider: `W = MountSizeValue + MountSelfWeight + RiderSelfWeight + floor((TotalLoad + SaddleWeight) * 0.15)`
///   where `RiderSelfWeight` (`fl.rider_self_weight`, default `4`) is `0 / 3 / 4 / 5 / 6` per race.
#[inline]
pub fn base_hover_weight(a: &FlatActor) -> i32 {
    if a.is_solo_flyer() || !a.mount.riding {
        i32::from(a.flight.body_weight)
    } else {
        let sad_w = if a.mount.saddle > 0 {
            i32::from(a.mount.saddle_weight.max(0))
        } else {
            0
        };
        let load_w = i32::from(a.mount.load.max(0));
        let sz = i32::from(a.flight.size_value);
        let rsw = a.flight.rider_self_weight.max(0);
        (sz + rsw + mount_floor((load_w + sad_w) as f32 * 0.15)).max(0)
    }
}

/// Dynamic per-round hover fatigue cost (`W + (wing ? 5 : 0) - (night_bat ? 3 : 0)`),
/// tracking live `fl.hov` quotes AND mid-rollout changes to `mount.load`, `mount.saddle`, or `flight.rider_self_weight`.
#[inline]
pub fn hover_cost(a: &FlatActor, is_night: bool) -> i16 {
    let wing_add = if a.flight.has_wing_injury() { 5 } else { 0 };
    if a.is_solo_flyer() || !a.mount.riding {
        if (a.flight.flags & FL_FLIGHT_HOV_QUOTED) != 0 {
            return a.flight.effective_hover_fat();
        }
        let night_disc = if is_night && a.flight.giant_bat() { 3 } else { 0 };
        return (base_hover_weight(a) + wing_add - night_disc).max(0) as i16;
    }
    let cur_w = base_hover_weight(a);
    let base_hov = if (a.flight.flags & FL_FLIGHT_HOV_QUOTED) != 0 {
        (i32::from(a.flight.hover_fat) + (cur_w - i32::from(a.flight.root_hover_w))).max(0)
    } else {
        let night_disc = if is_night && a.mount.family == MountFamily::GiantBat { 3 } else { 0 };
        (cur_w - night_disc).max(0)
    };
    (base_hov + wing_add).max(0) as i16
}

/// V4.1 Rule 1: Unified `100% Full` crash fall damage (`Full = 24 + W * 2`, `Half = 12 + W`)
/// shared identically by solo flyers and flying riders (§2.6).
#[inline]
pub fn full_crash_fall_base(a: &FlatActor) -> i32 {
    let raw = 24 + base_hover_weight(a) * 2;
    raw * i32::from(a.flight.fall_pct) / 100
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
    let (a, t) = (&b.actors[atk_uid], &b.actors[tgt_uid]);
    if !can_net_target(t) || !a.alive_on_map() { return 0; }
    if !t.is_airborne() { return 100; }
    // F.getNetHitchance bypasses the normal projectile, cover and elevation modifiers.
    air_net_chance(a, t, b.map.tile_dist(a.tile, t.tile))
}

/// Also used when comparing future throwing positions before committing to a step.
#[inline]
pub(crate) fn air_net_chance(a: &FlatActor, t: &FlatActor, distance: i32) -> i32 {
    let penalty = 10 * (distance - 1).max(0);
    let ranged = a.effective_rsk_float().round() as i32;
    (ranged - t.effective_rdef(0) - penalty + 5 * i32::from(a.net_trophy)).clamp(5, 95)
}

/// V4.1 Rule 2: True if `tgt` can be targeted by `throw_net`, `bag:throw_net`, `pale_mount_web`,
/// or `perk.rf_kingfisher` (blocks `is_giant_net_immune()` — `Reach >= 9` monsters/solo flyers AND
/// riders mounted on `Size >= 9` giant flying mounts in BOTH Airborne and Grounded stances, §2.8 / §2.9.3).
#[inline]
pub fn can_net_target(t: &FlatActor) -> bool {
    t.alive_on_map()
        && !t.is_rooted()
        && (t.flags & FL_IMM_ROOT) == 0
        && (t.effects & EFF_GHOST_RACIAL) == 0
        && !t.is_giant_net_immune()
}

/// Validate and release any active `perk.rf_kingfisher` adjacent-net tether when the holder or trapped
/// target dies, breaks free (`EFF_NET` cleared), changes elevation layer, or moves beyond `dist == 1`.
pub fn validate_kingfisher_links(b: &mut FlatBattleState) {
    for u in 0..b.n_actors {
        let tu_i8 = b.actors[u].kingfisher_trapped_uid;
        if tu_i8 < 0 {
            continue;
        }
        let tu = tu_i8 as usize;
        if tu >= b.n_actors {
            b.actors[u].kingfisher_trapped_uid = -1;
            continue;
        }
        let holder_alive = b.actors[u].alive_on_map();
        let tgt_alive = b.actors[tu].alive_on_map();
        let tgt_still_netted = (b.actors[tu].effects & EFF_NET) != 0;
        let still_adj = holder_alive
            && tgt_alive
            && b.actors[u].same_layer(&b.actors[tu])
            && b.map.tile_dist(b.actors[u].tile, b.actors[tu].tile) == 1;
        if !holder_alive || !tgt_alive || !tgt_still_netted || !still_adj {
            // If the target still had the Kingfisher net when the holder moved away or died,
            // Reforged `perk_rf_kingfisher` releases the net from `TrappedEntity`.
            if tgt_still_netted && (!holder_alive || !still_adj) {
                b.actors[tu].effects &= !EFF_NET;
            }
            b.actors[u].kingfisher_trapped_uid = -1;
            if holder_alive {
                if (b.actors[u].flags2 & FL2_HAS_OFFHAND_NET) != 0 {
                    b.actors[u].skills |= SK_THROW_NET;
                }
                b.actors[u].reach = b.actors[u].reach.saturating_add(2);
            }
        }
    }
}

/// Reforged `perk.rf_kingfisher` (`perk_rf_kingfisher.nut` + `flight_hooks.nut:1605`):
/// On own-turn landed melee hit (`!prof.is_ranged`, `!prof.later_hit`, `dist == 1`, same layer) while
/// holding an offhand net and `!IsSpent`, rolls `ChanceToHit` to trap `tgt_uid` in `EFF_NET`
/// (pulling down airborne targets with `100% Full` 50/50 crash fall, and respecting `can_net_target`
/// so `Size >= 9` giant monsters AND `Size >= 9` giant flying mount riders in BOTH stances are immune!).
pub fn apply_kingfisher_melee_net(
    b: &mut FlatBattleState,
    atk_uid: usize,
    tgt_uid: usize,
    prof: &AttackProfile,
    chance_to_hit: i32,
) -> bool {
    if atk_uid >= b.n_actors
        || tgt_uid >= b.n_actors
        || atk_uid == tgt_uid
        || prof.is_ranged
        || prof.later_hit
        || b.active_uid != atk_uid as i16
    {
        return false;
    }
    let atk = &b.actors[atk_uid];
    if !atk.alive_on_map()
        || !atk.talents.has(Talent::Kingfisher)
        || atk.kingfisher_trapped_uid != -1
        || ((atk.flags2 & FL2_HAS_OFFHAND_NET) == 0 && (atk.skills & SK_THROW_NET) == 0)
    {
        return false;
    }
    let tgt = &b.actors[tgt_uid];
    if !atk.same_layer(tgt)
        || b.map.tile_dist(atk.tile, tgt.tile) != 1
        || !can_net_target(tgt)
    {
        return false;
    }
    let hc = chance_to_hit.clamp(5, 95);
    let proc_ok = if b.expected_afterstate_mode {
        hc >= 50
    } else {
        b.rng.randint(1, 100) <= hc
    };
    if !proc_ok {
        return false;
    }
    b.actors[atk_uid].kingfisher_trapped_uid = tgt_uid as i8;
    b.actors[atk_uid].skills &= !SK_THROW_NET;
    b.actors[atk_uid].reach = (b.actors[atk_uid].reach - 2).max(0);
    b.actors[tgt_uid].effects |= EFF_NET;
    b.actors[tgt_uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    validate_cover_ally_links(b, tgt_uid);
    if b.actors[tgt_uid].is_airborne() {
        apply_shared_crash_fall(b, Some(atk_uid), tgt_uid, true, false);
        validate_kingfisher_links(b);
    }
    true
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
    if b.actors[uid].wait_spent == 0 {
        b.actors[uid].flight.breath_cd = b.actors[uid].flight.breath_cd.saturating_sub(1);
        b.actors[uid].flight.wing_buffet_cd = b.actors[uid].flight.wing_buffet_cd.saturating_sub(1);
    }
    if b.actors[uid].is_flying_rider() && b.actors[uid].is_airborne() && b.actors[uid].wait_spent == 0 {
        if b.actors[uid].flight.last_upkeep_round != round {
            b.actors[uid].flight.last_upkeep_round = round;
            let hov = hover_cost(&b.actors[uid], b.map.is_night);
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
            let (mut sap, sfat) = b.step_price(a,a.tile,next,dl);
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
            let (mut sap, sfat) = b.step_price(a,a.tile,next,dl);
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
    b.actors[uid].soul.step(steps.max(0) as u8, b.round);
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
                    let (_, hit) = execute_attack_report_hit(b, eu, uid, &p_sw);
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

/// Spec Addendum 4 (`#152`): Check if `actives.pale_wing_buffet_takeoff` (`振翼起飞`) is legal right now.
/// - Grounded `bone_dragon` rider: `4 AP` + `26` mount fatigue (`0` rider fatigue) / `3`-turn cooldown.
/// - Grounded giant solo flyer: `4 AP` + `26` actor skill fatigue / `3`-turn cooldown.
/// - Ignores `>= 3` adjacent ground enemies block and provokes `0` ground Opportunity Attacks,
///   while still blocked by airborne stance, wing injury, root, stun, stance cooldown, or skill cooldown.
pub fn can_wing_buffet_takeoff(b: &FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    let a = &b.actors[uid];
    let has_wb = a.flight.can_wing_buffet()
        || (a.mount.riding && a.mount.breed == MountBreed::BoneDragon);
    if !a.alive_on_map()
        || !a.is_flyer()
        || a.is_airborne()
        || !has_wb
        || a.is_rooted()
        || a.is_stunned()
        || a.flight.has_wing_injury()
        || a.flight.wing_buffet_cd > 0
        || !a.flight.stance_unlocked(b.round)
        || a.ap < 4
        || !can_hover_at_or_occupied_by_self(b, uid, a.tile)
    {
        return false;
    }
    if a.is_flying_rider() {
        a.mount.riding && a.mount.fat_left() >= 26
    } else {
        a.can_afford_skill_fat(26)
    }
}

/// Spec Addendum 4 (`#152`): Execute `actives.pale_wing_buffet_takeoff` (`振翼起飞`).
/// Pushes adjacent `1`-tile grounded enemies back `1` tile (`0` damage) + applies `effects.staggered`,
/// ignores `>= 3` adjacent ground enemies block, and lifts off with `0` ground Opportunity Attacks
/// (`takeoff_round = round`, `stance_lock_until = round + 2`, `wing_buffet_cd = 3`).
pub fn execute_wing_buffet_takeoff(b: &mut FlatBattleState, uid: usize) -> bool {
    if !can_wing_buffet_takeoff(b, uid) {
        return false;
    }
    b.actors[uid].ap -= 4;
    b.actors[uid].used_skill = 1;
    if b.actors[uid].is_flying_rider() {
        b.actors[uid].mount.add_fat(26);
    } else {
        b.actors[uid].spend_skill_fat(26);
    }

    let origin = b.actors[uid].tile;
    let orig_lvl = b.map.levels[origin as usize];
    let side = b.actors[uid].side;
    let mut hostiles = [(0usize, -1i16, 0usize); 6];
    let mut nh = 0usize;
    for dir in 0..6 {
        let nb = b.map.neighbors[origin as usize][dir];
        if nb < 0 || b.occ_actor[nb as usize] < 0 {
            continue;
        }
        let eu = b.occ_actor[nb as usize] as usize;
        let e = &b.actors[eu];
        if !e.alive() || e.side == side || e.is_airborne() || (b.map.levels[nb as usize] - orig_lvl).abs() > 1 {
            continue;
        }
        hostiles[nh] = (eu, nb, dir);
        nh += 1;
    }

    for &(eu, et, dir) in &hostiles[..nh] {
        if !b.actors[eu].alive() {
            continue;
        }
        let push_t = b.map.neighbors[et as usize][dir];
        if push_t >= 0
            && (b.actors[eu].flags & FL_IMM_KB) == 0
            && !b.actors[eu].is_rooted()
            && b.occ_actor[push_t as usize] < 0
            && b.map.static_blocked[push_t as usize] == 0
            && !matches!(terrain_type(b, push_t), Some(0 | 9))
            && (b.map.levels[push_t as usize] - b.map.levels[et as usize]).abs() <= 1
        {
            b.actors[eu].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
            b.occ_actor[et as usize] = -1;
            b.occ_actor[push_t as usize] = eu as i16;
            b.actors[eu].tile = push_t;
            b.refresh_dynamic_auras();
            settle_push(b, eu);
        }
        if b.actors[eu].alive() {
            b.stagger(eu);
        }
    }

    b.actors[uid].flight.takeoff_round = b.round as i16;
    b.actors[uid].flight.stance_lock_until = b.round.saturating_add(2);
    b.actors[uid].flight.wing_buffet_cd = 3;
    set_airborne(b, uid, true);
    if b.actors[uid].alive() {
        on_actor_used_active_skill(b, uid, false);
        on_non_free_skill_executed(b, uid, 4, false, false, false, false, false);
    }
    true
}

/// Exact Battle Brothers `originTile.getDirectionTo(targetTile)` (`0..6`) for `dist in 1..=3`
/// with odd-q cube-coordinate dot-product fallback for map edges.
fn hex_direction_to(map: &FlatMap, origin: i16, target: i16) -> Option<usize> {
    if origin < 0 || target < 0 || origin == target || (origin as usize) >= map.n_tiles || (target as usize) >= map.n_tiles {
        return None;
    }
    let ou = origin as usize;
    let dist = map.tile_dist(origin, target);
    if dist == 1 {
        if let Some(d) = (0..6).find(|&d| map.neighbors[ou][d] == target) {
            return Some(d);
        }
    } else if dist == 2 {
        for d in 0..6 {
            let mid = map.neighbors[ou][d];
            if mid >= 0 {
                let mu = mid as usize;
                if map.neighbors[mu][d] == target || map.neighbors[mu][(d + 1) % 6] == target {
                    return Some(d);
                }
            }
        }
    } else if dist == 3 {
        for d in 0..6 {
            let mid1 = map.neighbors[ou][d];
            if mid1 < 0 {
                continue;
            }
            let m1u = mid1 as usize;
            let mid2a = map.neighbors[m1u][d];
            if mid2a >= 0 {
                let m2au = mid2a as usize;
                if map.neighbors[m2au][d] == target || map.neighbors[m2au][(d + 1) % 6] == target {
                    return Some(d);
                }
            }
            let mid2b = map.neighbors[m1u][(d + 1) % 6];
            if mid2b >= 0 && map.neighbors[mid2b as usize][(d + 1) % 6] == target {
                return Some(d);
            }
        }
    }
    let cube = |t: usize| -> (i32, i32, i32) {
        let x = i32::from(map.pos_x[t]);
        let y = i32::from(map.pos_y[t]);
        let q = x;
        let r = y - ((x - (x & 1)) / 2);
        (q, r, -q - r)
    };
    let (q0, r0, s0) = cube(ou);
    let (qt, rt, st) = cube(target as usize);
    let (dq, dr, ds) = (qt - q0, rt - r0, st - s0);
    let mut best: Option<(i32, usize)> = None;
    for d in 0..6 {
        let nb = map.neighbors[ou][d];
        if nb >= 0 {
            let (qn, rn, sn) = cube(nb as usize);
            let dot = dq * (qn - q0) + dr * (rn - r0) + ds * (sn - s0);
            if best.is_none_or(|(bd, _)| dot > bd) {
                best = Some((dot, d));
            }
        }
    }
    best.map(|(_, d)| d)
}

/// Exact 3-tile cone (`[targetTile, targetTile.next((dir+5)%6), targetTile.next((dir+1)%6)]`)
/// of `actives.pale_mount_bone_dragon_breath` (`pale_mount_bone_dragon_breath.nut:218-230`).
pub fn bone_dragon_cone_tiles(map: &FlatMap, origin: i16, target_tile: i16) -> ([i16; 3], usize) {
    let mut out = [-1i16; 3];
    if origin < 0 || target_tile < 0 || (origin as usize) >= map.n_tiles || (target_tile as usize) >= map.n_tiles {
        return (out, 0);
    }
    out[0] = target_tile;
    let mut n = 1usize;
    if let Some(dir) = hex_direction_to(map, origin, target_tile) {
        for side_dir in [(dir + 5) % 6, (dir + 1) % 6] {
            let adj = map.neighbors[target_tile as usize][side_dir];
            if adj >= 0 && !out[..n].contains(&adj) {
                out[n] = adj;
                n += 1;
            }
        }
    }
    (out, n)
}

/// Spec Addendum 4 (`#152`): Check if T5 `actives.pale_mount_bone_dragon_breath` (`冥焰龙息`) is ready to fire.
/// Allowed while head-stunned aloft (`FL_FLIGHT_RSA`, in `F.MountInnateSkills`)!
pub fn can_bone_dragon_breath(b: &FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    let a = &b.actors[uid];
    if !a.alive_on_map()
        || !a.mount.riding
        || (a.mount.breed != MountBreed::BoneDragon && !a.flight.has_bone_dragon_breath())
        || a.flight.breath_cd > 0
        || a.ap < 4
        || a.mount.fat_left() < 20 + i16::from(a.mount.traits.breath)
    {
        return false;
    }
    if (a.stun_turns > 0 || (a.effects & EFF_STUNNED) != 0) && !a.is_rider_stunned_aloft() {
        return false;
    }
    true
}

/// Spec Addendum 4 (`#152`): Execute T5 `actives.pale_mount_bone_dragon_breath` (`冥焰龙息`) aimed at `target_tile`.
/// - Costs `4 AP` + `20` mount fatigue (`0` rider fatigue), sets `2`-turn cooldown (`breath_cd = 2`).
/// - Range `1..=3` Airborne, `1..=2` Grounded (`|Δlevel| <= 4`).
/// - Hits same-height-layer actors in the 3-tile cone, sparing friendly undead (`!(side == user_side && is_undead())`).
/// - `42..=58` Blunt damage (`40%` direct, `115%` armor, `RangedSkill + 15`, no `+5` high-angle, bypasses ghost ward,
///   poison immunity, and fire immunity).
/// - On hit against any alive non-undead target: triggers `-10` MentalAttack morale check and applies `2` turns of
///   `effects.pale_weaken` (`Penalty = 2, Turns = 2`).
pub fn execute_bone_dragon_breath(b: &mut FlatBattleState, uid: usize, target_tile: i16) -> bool {
    if !can_bone_dragon_breath(b, uid) || target_tile < 0 || (target_tile as usize) >= b.map.n_tiles {
        return false;
    }
    let origin = b.actors[uid].tile;
    let user_air = b.actors[uid].is_airborne();
    let max_r = if user_air { 3 } else { 2 };
    let dist = b.map.tile_dist(origin, target_tile);
    if !(1..=max_r).contains(&dist) {
        return false;
    }
    let occupant=b.occ_actor[target_tile as usize];
    if occupant>=0 && b.actors[occupant as usize].is_airborne()!=user_air {return false;}
    if !user_air && (b.map.levels[target_tile as usize] - b.map.levels[origin as usize]).abs() > 4 {
        return false;
    }

    b.actors[uid].ap -= 4;
    b.actors[uid].used_skill = 1;
    #[cfg(feature="decision-trace")]
    crate::policy::observation::mark(b,uid,None,RiderAction::Bone.sid(),occupant,target_tile);
    let cost=20 + i16::from(b.actors[uid].mount.traits.breath);
    b.actors[uid].mount.add_fat(cost);
    b.actors[uid].flight.breath_cd = 2;

    let (cone, nc) = bone_dragon_cone_tiles(&b.map, origin, target_tile);
    let user_side = b.actors[uid].side;
    let prof = AttackProfile {
        is_ranged: true,
        is_aoe: true,
        bypasses_ghost_ward: true,
        dmg_meta: SDMG_KNOWN | SDMG_BLUNT,
        ap_cost: 0,
        fat_cost: 0,
        fat_is_final: true,
        min_r: 1,
        max_r,
        hit_bonus: 15,
        dist_pen: 0,
        dir_mult: 0.40,
        arm_mult: 1.15,
        dmg_mult: 1.0,
        use_shield: true,
        mount_strike: MountStrike::DragonBreath,
        ..AttackProfile::default()
    };

    let locked=cone.map(|ct|if ct>=0 {b.occ_actor[ct as usize]}else{-1});
    for (&ct,&occ) in cone[..nc].iter().zip(&locked) {
        if ct < 0 || !b.actors[uid].alive() {
            continue;
        }
        if occ < 0 || (occ as usize) == uid || b.occ_actor[ct as usize]!=occ {
            continue;
        }
        let tu = occ as usize;
        if !b.actors[tu].alive() || b.actors[tu].is_airborne() != user_air {
            continue;
        }
        if b.actors[tu].side == user_side && b.actors[tu].is_undead() {
            continue;
        }
        let (_, landed) = execute_attack_report_hit(b, uid, tu, &prof);
        if landed && b.actors[tu].alive() && !b.actors[tu].is_undead() {
            check_mental(b, tu, -1, -10);
            if b.actors[tu].alive() {
                b.actors[tu].weaken_turns = b.actors[tu].weaken_turns.max(2);
                if b.actors[tu].weaken_penalty < 2 {
                    b.actors[tu].weaken_penalty = 2;
                }
            }
        }
    }

    if b.actors[uid].alive() {
        on_actor_used_active_skill(b, uid, false);
        on_non_free_skill_executed(b, uid, 4, true, false, false, false, false);
    }
    true
}
