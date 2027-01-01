//! Charges (`mounts_charge.nut`, spectral ones from `mounts_content.nut`) and the skills of the mounts.

use super::accuracy::calc_hitchance;
use super::attack::{execute_attack_report_hit, raw_shield_defense};
use super::effects::{clear_cover_ally_link, try_apply_grave_chill};
use super::morale::check_morale_dir;
use super::effects::{on_actor_used_active_skill, on_non_free_skill_executed};
use super::mount::{
    fixed_hit, has_mainhand_melee, hostiles_around, hostiles_around_layer,
    is_startled_at_layer, neighbors, pierce, resolve_pull,
};
use super::movement::{opportunity_attack, settle_arrival, settle_push, spearwall_ready};
use super::profile::{AttackProfile, MountStrike};
use crate::hex::{zoc_count_at, zoc_count_at_layer};
use crate::state::*;

const MAX_PATH: usize = 6;

#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub enum ChargeMode {
    #[default]
    Ground,
    Dive,
    Air,
}

impl ChargeMode {
    /// Landing happens before the wall strike, so use the original charge mode.
    pub fn ignores_pushback(self, a: &FlatActor) -> bool {
        a.mount.charge.flags & CHARGE_IGNORE_PUSHBACK != 0
            || (self != Self::Air && a.is_flyer() && a.flight.size_value >= 8)
    }
}

#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub struct ChargePlan {
    pub target: usize,
    pub path: [i16; MAX_PATH],
    pub len: usize,
    /// Step that takes the new direction, if any.
    pub turn_at: Option<usize>,
    pub startled: bool,
    pub zones: i32,
    /// Spearwalls around the landing tile.
    pub hazard: i32,
    pub brace: bool,
    pub pincer: u8,
    pub ram: RamOutput,
    pub score: i32,
    pub spectral: bool,
    /// Enemies a spectral charge phases through.
    pub passed: i32,
    pub mode: ChargeMode,
}

impl ChargePlan {
    pub fn landing(&self) -> i16 {
        self.path[self.len - 1]
    }
}

fn direction(b: &FlatBattleState, from: i16, to: i16) -> Option<usize> {
    b.map.neighbors[from as usize].iter().position(|&t| t == to)
}

fn level_gap(b: &FlatBattleState, from: i16, to: i16) -> i32 {
    i32::from(b.map.levels[to as usize]) - i32::from(b.map.levels[from as usize])
}

/// Vanilla `Const.Tactical.TerrainType`; `None` when the snapshot does not know it.
fn terrain(b: &FlatBattleState, tile: i16) -> Option<u8> {
    b.map.tile_types[tile as usize].checked_sub(1)
}

fn is_empty(b: &FlatBattleState, tile: i16) -> bool {
    b.occ_actor[tile as usize] < 0 && b.map.static_blocked[tile as usize] == 0
}

/// Ground charge midpoint occupancy check: allows passing underneath an airborne actor on an unblocked tile (§2.1.2).
fn is_ground_charge_passable(b: &FlatBattleState, tile: i16, allow_airborne_occ: bool) -> bool {
    let tu = tile as usize;
    if b.map.static_blocked[tu] != 0 {
        return false;
    }
    let occ = b.occ_actor[tu];
    occ < 0 || (allow_airborne_occ && b.actors[occ as usize].alive() && b.actors[occ as usize].is_airborne())
}

/// `M.canChargeInto`.
fn can_enter_step(b: &FlatBattleState, rules: &ChargeRules, from: i16, to: i16, allow_airborne_occ: bool) -> bool {
    if !is_ground_charge_passable(b, to, allow_airborne_occ) || level_gap(b, from, to).abs() > 1 {
        return false;
    }
    if rules.flags & CHARGE_MAMMOTH != 0 && b.field.snow_charge(to) {return true;}
    match terrain(b, to) {
        Some(1 | 2 | 3 | 7) => true,
        Some(4) => rules.flags & CHARGE_FOREST != 0,
        Some(6) => rules.flags & CHARGE_SWAMP != 0,
        Some(_) => false,
        None => b.map.bad_terrain[to as usize] < 2,
    }
}

fn can_enter(b: &FlatBattleState, rules: &ChargeRules, from: i16, to: i16) -> bool {
    can_enter_step(b, rules, from, to, false)
}

/// `MC.canSpectralTraverse`, without the target check.
fn can_phase(b: &FlatBattleState, from: i16, to: i16) -> bool {
    level_gap(b, from, to).abs() <= 3 && !matches!(terrain(b, to), Some(0 | 9))
        && (b.map.static_blocked[to as usize] == 0 || b.occ_actor[to as usize] >= 0)
}

/// Effective `ChargeRules` for `a` in its current stance (`Grounded` vs `Airborne`, §2.5).
fn effective_charge_rules(a: &FlatActor, airborne: bool) -> ChargeRules {
    if !a.is_flyer() {
        return a.mount.charge;
    }
    let mut r = a.mount.charge;
    if r.armor_mult <= 0.0 {
        r.armor_mult = 1.0;
    }
    if r.cooldown == 0 {
        r.cooldown = if a.mount.has_perk(HORSE_COMBAT) { 2 } else { 3 };
    }
    if r.turn == ChargeTurn::None && !a.is_solo_flyer() {
        r.turn = ChargeTurn::Last;
    } else if a.is_solo_flyer() && r.turn == ChargeTurn::None {
        r.turn = ChargeTurn::Last;
    }
    if a.mount.family == MountFamily::Pegasus && airborne {
        r.flags |= CHARGE_STAGGER;
        if r.push == 0 {
            r.push = 1;
        }
    }
    let saddle_fat = if let Some(delta) = a.mount.saddle_charge {
        if a.mount.saddle > 0 || delta > 0 { i16::from(delta) } else { 0 }
    } else if a.mount.saddle <= 0 {
        0
    } else if a.mount.saddle_weight >= 12 {
        6
    } else if a.mount.saddle_weight >= 6 {
        3
    } else {
        2
    };
    if airborne {
        r.ram = [0, 0, 6, 11, 16];
        r.ram_len = 5;
        r.extra_ram = 20;
        let mut rng: i32 = if a.mount.riding
            && matches!(a.mount.breed, MountBreed::RoyalPegasus | MountBreed::SanctumPegasus)
        {
            5
        } else {
            4
        };
        if a.flight.has_heavy_barding() {
            rng -= 1;
        }
        if a.flight.has_wing_injury() {
            rng -= 1;
        }
        r.range = rng.clamp(2, 5) as u8;
        r.min_ap = if a.is_solo_flyer() { 7 } else { 6 };
        r.mount_fat = if a.is_solo_flyer() { 0 } else { (20 + saddle_fat + i16::from(a.mount.traits.charge)).max(0) };
    } else {
        r.ram = [0, 0, 2, 5, 0];
        r.ram_len = 4;
        r.extra_ram = 0;
        let mut rng: i32 = 3;
        if a.flight.has_heavy_barding() {
            rng -= 1;
        }
        r.range = rng.clamp(2, 3) as u8;
        r.min_ap = if a.is_solo_flyer() { 6 } else { 5 };
        r.mount_fat = if a.is_solo_flyer() {
            0
        } else {
            let base = if (a.mount.family == MountFamily::Gryphon && a.mount.tier >= 4) || !a.mount.light { 29 } else { 25 };
            (base + saddle_fat + i16::from(a.mount.traits.charge)).max(0)
        };
    }
    r
}

/// Bind the live target at prediction and again after reactions.
fn collision(a: &FlatActor, target: &FlatActor, m: &MountState, mode: ChargeMode, mut input: RamInput) -> RamOutput {
    if !input.spectral {
        input.mass = a.mass;
        if mode == ChargeMode::Dive && a.mount.riding {
            input.mass = input.mass.saturating_add(i16::from(m.traits.dive_mass));
        }
        input.target_mass = target.mass;
        if a.mount.riding {
            let rider = a.mount.traits.rider;
            input.rider_bonus = 5 * i8::from(rider & MountTraits::TIGHT_REIN != 0)
                + 6 * i8::from(rider & MountTraits::OLD_STEED != 0);
        }
        input.resist_impact = target.mount.traits.rider & MountTraits::BULWARK != 0
            || (!target.mount.riding && target.mount.traits.rider & MountTraits::OLD_STEED != 0);
        input.stance = target.effects & (EFF_SHIELDWALL | EFF_HOLD_STEADY) != 0;
        input.stance_pct = match mode {
            ChargeMode::Ground if a.is_flyer() => i32::from(a.flight.stance_ground_pct(a.mount.family == MountFamily::Pegasus)),
            ChargeMode::Dive => a.flight.stance_dive_pct() as _,
            _ => 100,
        };
        if a.is_solo_flyer() {
            input.beast_size = a.flight.size_value;
            input.distance = (input.distance - i32::from(input.turned)).max(2);
            input.turned = false;
        }
    }
    let mut result = ram(m, &input);
    if !input.spectral && a.mount.riding {
        let pct = m.traits.impact_pct(input.turned, mode != ChargeMode::Ground, mode == ChargeMode::Dive);
        if pct != 100 {
            result.total = (result.total * pct / 100).max(0);
            result.braced_total = (result.braced_total * pct / 100).max(0);
        }
        if m.mammoth_trait(MountState::SPIKES) {
            result.total=result.total*115/100;
            result.braced_total=result.braced_total*115/100;
        }
        let mut bonuses = a.soul;
        bonuses.strides = bonuses.strides.saturating_add(input.distance.max(0) as u8).min(4);
        let factor = (1.0 + bonuses.steps_bonus()) * if a.soul.has(SOUL_ROYAL_GRYPHON) { 1.15 } else { 1.0 };
        result.total = (result.total as f32 * factor).floor() as i32;
        result.braced_total = (result.braced_total as f32 * factor).floor() as i32;
    }
    result
}

/// The free weapon attack of a charge (`M.getChargeAttack`, or primary melee attack for solo flyers).
fn charge_attack(b: &FlatBattleState, uid: usize) -> Option<AttackProfile> {
    let a = &b.actors[uid];
    if a.is_solo_flyer() {
        if a.is_ranged() || a.disarm_turns > 0 {
            return None;
        }
        let mut p = AttackProfile::primary_of(a);
        p.is_free_counter = false;
        return (!p.is_ranged && p.min_r <= 1).then_some(p);
    }
    if !has_mainhand_melee(a) || a.lance.is_broken() {
        return None;
    }
    let mut p = AttackProfile::reaction_of(a);
    p.is_free_counter = false;
    (!p.is_ranged && p.min_r <= 1).then_some(p)
}

/// Maximum path length in the current stance, before tile and target checks.
pub fn charge_range(a: &FlatActor) -> u8 {
    effective_charge_rules(a, a.is_airborne()).range
}

/// Returns (rider AP, rider fatigue, mount fatigue), or None without an attack.
pub fn charge_price(b: &FlatBattleState, uid: usize, spectral: bool) -> Option<(i16, i16, i16)> {
    charge_price_at(b, uid, spectral, b.actors[uid].tile)
}

pub(crate) fn charge_price_at(b: &FlatBattleState, uid: usize, spectral: bool, tile: i16) -> Option<(i16, i16, i16)> {
    let a = &b.actors[uid];
    if !a.is_flyer() && a.mount.charge.ram_len == 0 {
        return None;
    }
    let (ap, fatigue, _, mount_fat) = charge_cost(b, uid, &charge_attack(b, uid)?, spectral, tile);
    Some((ap, fatigue, mount_fat))
}

/// `(rider AP, rider fatigue, weapon part of it, mount fatigue)`.
fn charge_cost(b: &FlatBattleState, uid: usize, attack: &AttackProfile, spectral: bool, origin: i16) -> (i16, i16, i16, i16) {
    let a = &b.actors[uid];
    let air = a.is_airborne();
    if a.is_solo_flyer() {
        let ap = if air { 7 } else { 6 };
        let fat = if a.uses_fatigue() || a.is_uc_deathless() {
            (20.0 * a.fatigue_effect_mult()).round() as i16
        } else {
            0
        };
        return (ap, fat, 0, 0);
    }
    let rules = effective_charge_rules(a, air);
    // `M.getSwingAP`: a free swing still counts at its full price.
    let untaxed = if attack.ap_cost <= 0 {
        a.mount.swing_ap.into()
    } else if a.mount.has_perk(HORSE_COMBAT) || attack.is_soul_strike {
        attack.ap_cost
    } else {
        attack.ap_cost - 1
    };
    let ground_ap = (untaxed + 1).clamp(a.mount.charge.min_ap.max(5), 7);
    let ap = if air { (ground_ap + 1).clamp(6, 8) } else { ground_ap };
    let weapon = if attack.fat_is_final { attack.fat_cost } else { a.active_skill_fat_cost(attack.fat_cost) };
    let mount = if spectral { FAT_SPECTRAL_CHARGE }
        else if a.mount.mammoth_trait(MountState::SNOW_HARNESS) && b.field.snow(origin) {
            rules.mount_fat*4/5
        } else { rules.mount_fat };
    let own = if a.uses_fatigue() || a.is_uc_deathless() { (10.0 * a.fatigue_effect_mult()).round() as i16 } else { 0 };
    (ap, (own + weapon + i16::from(a.mount.traits.rider_charge)).max(0), weapon, mount)
}

/// `M.getChargeBlock` / `MC.getSpectralChargeBlock` plus the price. A spectral rider has both charges.
pub fn can_charge(b: &FlatBattleState, uid: usize, spectral: bool) -> bool {
    let a = &b.actors[uid];
    a.tile >= 0 && can_charge_from(b, uid, &Launch { tile: a.tile, ap: 0, fat: 0 }, spectral)
}

/// Where a charge would start, and what the way there takes off the rider's action points and the mount's fatigue.
#[derive(Copy, Clone, Debug, PartialEq)]
pub(crate) struct Launch {
    pub tile: i16,
    pub ap: i16,
    pub fat: i16,
}

pub(crate) fn can_charge_from(b: &FlatBattleState, uid: usize, start: &Launch, spectral: bool) -> bool {
    let a = &b.actors[uid];
    let m = &a.mount;
    let air = a.is_airborne();
    if a.is_solo_flyer() {
        if spectral || m.cooldown > 0 || m.charged || m.wheeled || m.disengaged || a.is_rooted() || a.is_stunned() {
            return false;
        }
        let Some(attack) = charge_attack(b, uid) else { return false };
        let (ap, fat, _, _) = charge_cost(b, uid, &attack, false, start.tile);
        return a.ap - start.ap >= ap
            && a.can_afford_skill_fat(fat + start.fat)
            && zoc_count_at_layer(b, start.tile, a.side, air) == 0;
    }
    if !m.riding
        || (!a.is_flyer() && m.charge.ram_len == 0)
        || m.cooldown > 0
        || m.charged
        || m.wheeled
        || m.disengaged
        || a.is_rooted()
        || a.is_stunned()
        || spectral && m.rider != RiderKind::Spectral
    {
        return false;
    }
    let Some(attack) = charge_attack(b, uid) else { return false };
    let (ap, fat, _, mount_fat) = charge_cost(b, uid, &attack, spectral, start.tile);
    a.ap - start.ap >= ap
        && a.can_afford_skill_fat(fat)
        && m.fat_left() - start.fat >= mount_fat
        && (spectral || (zoc_count_at_layer(b, start.tile, a.side, air) == 0 && !is_startled_at_layer(b, uid, start.tile, air)))
}

/// Whether a mount can run the first two tiles from `tile` in this direction.
pub(crate) fn lane_open(b: &FlatBattleState, uid: usize, tile: i16, dir: usize) -> bool {
    let a = &b.actors[uid];
    if a.is_airborne() {
        let mut from = tile;
        for i in 0..2 {
            let next = b.map.neighbors[from as usize][dir];
            if next < 0 || !super::flight::can_fly_through(b, uid, next) {
                return false;
            }
            if i == 1 && !super::flight::can_hover_at(b, next) {
                return false;
            }
            from = next;
        }
        return true;
    }
    let rules = effective_charge_rules(a, false);
    let mut from = tile;
    for i in 0..2 {
        let next = b.map.neighbors[from as usize][dir];
        if next < 0 || !can_enter_step(b, &rules, from, next, i == 0) {
            return false;
        }
        from = next;
    }
    true
}

/// `M.canPin`: same-layer ground allies pin ground targets (including for air-to-ground dive pincers, §2.8).
fn can_pin(b: &FlatBattleState, ally: usize, target: usize) -> bool {
    let (a, t) = (&b.actors[ally], &b.actors[target]);
    a.alive_on_map()
        && a.same_layer(t)
        && a.has_zoc_on_layer(t.is_airborne())
        && b.map.tile_dist(a.tile, t.tile) == 1
        && (t.is_airborne() || level_gap(b, a.tile, t.tile).abs() <= 1)
}

fn pincer_walkers(b: &FlatBattleState, rider: usize, target: usize) -> u64 {
    neighbors(b, b.actors[target].tile)
        .filter(|&o| o != rider && b.actors[o].side == b.actors[rider].side && can_pin(b, o, target))
        .fold(0, |mask, o| mask | 1 << o.min(63))
}

/// `M.getPincerTier`: 1 for a flank (120°), 2 for the back (180°).
fn pincer_tier(b: &FlatBattleState, walkers: u64, target: usize, landing: i16) -> u8 {
    if b.cavalry_round.pincered >> target.min(63) & 1 != 0 {
        return 0;
    }
    let tile = b.actors[target].tile;
    let Some(mine) = direction(b, tile, landing) else { return 0 };
    let gap = (0..b.n_actors).filter(|&o| walkers >> o.min(63) & 1 != 0 && can_pin(b, o, target))
        .filter_map(|o| direction(b, tile, b.actors[o].tile))
        .map(|d| d.abs_diff(mine).min(6 - d.abs_diff(mine)))
        .max().unwrap_or(0);
    match gap {
        0 | 1 => 0,
        2 => 1,
        _ => 2,
    }
}

/// The braced thrust of a defender on foot (`M.canBrace`, `M.getBraceSkill`).
fn brace_attack(b: &FlatBattleState, defender: usize, charger: usize) -> Option<AttackProfile> {
    let d = &b.actors[defender];
    if d.is_airborne()
        || d.mount.is_cavalry()
        || !has_mainhand_melee(d)
        || d.flags2 & FL2_HAS_SPEAR_WEP == 0
        || d.lance.held
        || !d.has_ground_zoc()
        || b.cavalry_round.braced >> defender.min(63) & 1 != 0
    {
        return None;
    }
    let crowded = neighbors(b, d.tile)
        .any(|o| o != charger && !b.actors[o].is_airborne() && b.actors[o].side != d.side && level_gap(b, d.tile, b.actors[o].tile).abs() <= 1);
    let mut p = AttackProfile::primary_of(d);
    let piercing = if p.dmg_meta & SDMG_KNOWN != 0 { p.dmg_meta & SDMG_PIERCING != 0 } else { d.pri_is_pierce != 0 };
    if crowded || !piercing || p.is_ranged || p.is_aoe || p.min_r > 1 {
        return None;
    }
    free(&mut p);
    p.brace = true;
    Some(p)
}

fn free(p: &mut AttackProfile) {
    p.ap_cost = 0;
    p.fat_cost = 0;
    p.fat_is_final = true;
    p.is_free_counter = true;
}

fn spearwalls_around(b: &FlatBattleState, side: u8, tile: i16) -> i32 {
    neighbors(b, tile)
        .filter(|&o| !b.actors[o].is_airborne() && b.actors[o].side != side && b.actors[o].effects & EFF_SPEARWALL != 0)
        .count() as i32
}

/// Rider initiative once the charge's own fatigue is paid.
fn charge_initiative(a: &FlatActor, fatigue: i16) -> i32 {
    a.initiative_at_fatigue(a.fat + fatigue) as i32
}

/// Every legal line to one target, best first as `M.planCharge` ranks them; only the best is returned.
pub fn best_charge(b: &FlatBattleState, uid: usize, target: usize, spectral: bool) -> Option<ChargePlan> {
    let start = Launch { tile: b.actors[uid].tile, ap: 0, fat: 0 };
    let mut best: Option<ChargePlan> = None;
    each_charge(b, uid, &start, target, spectral, |plan| {
        if best.as_ref().is_none_or(|p| plan.score > p.score) {
            best = Some(plan);
        }
    });
    best
}

// A route has at most one 60-degree turn. Index the shapes by the axial
// displacement from launch to target, including the last adjacent attack step.
// No occupancy, terrain, actor state or charge price is cached.
#[derive(Clone, Copy)]
struct Route {
    dir: u8,
    len: u8,
    turn: u8, // zero is straight
    last: u8,
    landing_from_target: u8,
}

const RADIUS: i32 = MAX_PATH as i32 + 1;
const WIDTH: usize = (2 * RADIUS + 1) as usize;
const ALL_ROUTES: usize = WIDTH * WIDTH;

fn route_index(q: i32, r: i32) -> usize {
    (q + RADIUS) as usize * WIDTH + (r + RADIUS) as usize
}

fn routes(map: &FlatMap, from: i16, target: i16) -> &'static [Route] {
    static TABLE: std::sync::LazyLock<[Vec<Route>; ALL_ROUTES + 1]> = std::sync::LazyLock::new(|| {
        let mut table = std::array::from_fn(|_| Vec::new());
        const DELTA: [(i32, i32); 6] = [(0, 1), (1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1)];
        // Preserve the original dir/length/turn order, including ties for best score.
        for dir in 0..6 {
            for len in 2..=MAX_PATH {
                let bends = (1..len).flat_map(|at| [(at, (dir + 1) % 6), (at, (dir + 5) % 6)]);
                for (turn, last) in std::iter::once((0, dir)).chain(bends) {
                    let shape = Route {
                        dir: dir as u8, len: len as u8, turn: turn as u8, last: last as u8,
                        landing_from_target: 0,
                    };
                    table[ALL_ROUTES].push(shape);
                    let n = turn as i32;
                    let m = len as i32 - n;
                    let q = n * DELTA[dir].0 + m * DELTA[last].0;
                    let r = n * DELTA[dir].1 + m * DELTA[last].1;
                    for facing in [last, (last + 1) % 6, (last + 5) % 6] {
                        let (dq, dr) = DELTA[facing];
                        table[route_index(q + dq, r + dr)].push(Route {
                            landing_from_target: ((facing + 3) % 6) as u8, ..shape
                        });
                    }
                }
            }
        }
        table
    });
    if !map.regular_hex_grid {
        return &TABLE[ALL_ROUTES];
    }
    // The caller has already checked distance <= MAX_PATH + 1.
    let axial = |tile: i16| {
        let q = i32::from(map.pos_x[tile as usize]);
        (q, i32::from(map.pos_y[tile as usize]) - (q >> 1))
    };
    let (q, r) = axial(from);
    let (tq, tr) = axial(target);
    &TABLE[route_index(tq - q, tr - r)]
}

/// Hands every legal line from `start` to one target over to `visit`.
pub(crate) fn each_charge(
    b: &FlatBattleState, uid: usize, start: &Launch, target: usize, spectral: bool, mut visit: impl FnMut(ChargePlan),
) {
    let (a, t) = (&b.actors[uid], &b.actors[target]);
    if start.tile == a.tile && start.ap == 0 && start.fat == 0
        && !b.live_charge_allowed(uid, target, spectral) { return; }
    let a_air = a.is_airborne();
    let t_air = t.is_airborne();
    // Quadrant 3 (§2.5): Ground -> Air is strictly forbidden for all ground & grounded-flyer chargers!
    if !a_air && t_air {
        return;
    }
    let mode = match (a_air, t_air) {
        (false, false) => ChargeMode::Ground,
        (true, false) => {
            // Quadrant 4 (§2.3 / §2.5): Air -> Ground dive requires having spent >= 1 turn start airborne!
            if !a.flight.can_dive_on_round(b.round) {
                return;
            }
            ChargeMode::Dive
        }
        (true, true) => ChargeMode::Air,
        (false, true) => unreachable!(),
    };
    let m = &a.mount;
    let rules = effective_charge_rules(a, a_air);
    let range = usize::from(rules.range).min(MAX_PATH);
    let distance = b.map.tile_dist(start.tile, t.tile) as usize;
    if range < 2 || distance > range + 1 || !t.alive_on_map() || t.side == a.side
        || !b.tracks_foe(uid, target) || !b.can_pinpoint(uid, start.tile, target) {
        return;
    }
    let Some(attack) = charge_attack(b, uid) else { return };
    let (_, fatigue, _, _) = charge_cost(b, uid, &attack, spectral, start.tile);
    let ignores_zones = spectral || mode == ChargeMode::Dive || rules.flags & CHARGE_IGNORE_ZOC != 0;
    let walkers = pincer_walkers(b, uid, target);
    let mut input = RamInput {
        wheel_bonus: m.wheel_rounds > 0,
        initiative: charge_initiative(a, fatigue),
        mount_fat: if a.is_solo_flyer() { 0 } else { (m.fat + start.fat).into() },
        spectral,
        ..RamInput::default()
    };
    let started_calm = !is_startled_at_layer(b, uid, start.tile, a_air);
    let brace = mode != ChargeMode::Air && brace_attack(b, target, uid).is_some();
    let soul = spectral_damage(b, uid);
    let lengths = if spectral || a_air {
        2..=range
    } else {
        distance.saturating_sub(1).max(2)..=range.min(distance)
    };
    let max_landing_gap = if mode == ChargeMode::Air { 3 } else { 1 };
    let end_air = mode == ChargeMode::Air;
    let mut synth_mount = *m;
    synth_mount.charge = rules;
    for route in routes(&b.map, start.tile, t.tile) {
        let len = usize::from(route.len);
        if !lengths.contains(&len) {
            continue;
        }
        let turn_at = (route.turn != 0).then_some(usize::from(route.turn));
        if let Some(at) = turn_at {
            if !spectral && (rules.turn == ChargeTurn::None || (rules.turn == ChargeTurn::Last && at != len - 1)) {
                continue;
            }
        }
        if b.map.regular_hex_grid {
            let end = b.map.neighbors[t.tile as usize][usize::from(route.landing_from_target)];
            if end < 0 || level_gap(b, end, t.tile).abs() > max_landing_gap {
                continue;
            }
        }
        let dir = usize::from(route.dir);
        let last = usize::from(route.last);
        let Some((path, passed)) = trace(b, uid, start.tile, target, dir, len, turn_at, last, spectral, mode, &rules) else { continue };
        let landing = path[len - 1];
        if !b.map.regular_hex_grid {
            let Some(d) = direction(b, landing, t.tile) else { continue };
            if level_gap(b, landing, t.tile).abs() > max_landing_gap || !matches!((d + 6 - last) % 6, 0 | 1 | 5) {
                continue;
            }
        }
        let zones = if ignores_zones {
            0
        } else {
            path[..len - 1].iter().filter(|&&p| zoc_count_at_layer(b, p, a.side, a_air) > 0).count() as i32
        };
        if zones > i32::from(rules.zones) {
            continue;
        }
        let startled = !end_air && started_calm && is_startled_at_layer(b, uid, landing, false);
        let pincer = pincer_tier(b, walkers, target, landing);
        let hazard = if end_air || rules.flags & CHARGE_IGNORE_SPEARWALL != 0 {
            0
        } else {
            spearwalls_around(b, a.side, landing)
        };
        input.distance = len as i32;
        input.turned = turn_at.is_some() && !spectral;
        input.startled = startled;
        input.pincer = if spectral { 0 } else { pincer };
        let hit = collision(a, &b.actors[target], &synth_mount, mode, input);
        let damage = if spectral { hit.distance + hit.tier + soul.1 + passed * soul.0 } else { hit.total };
        let sw_pen = if mode == ChargeMode::Dive { 180 } else { 150 };
        let score = damage * 10 + [0, 30, 60][usize::from(pincer)] - hazard * sw_pen - zones * 80
            - hostiles_around_layer(b, a.side, landing, end_air) * 15 - len as i32;
        visit(ChargePlan {
            target, path, len, turn_at, startled, zones, hazard, brace, pincer, ram: hit, score, spectral, passed, mode,
        });
    }
}

/// Walks one line; returns its tiles and the enemies it phases through.
#[allow(clippy::too_many_arguments)]
fn trace(
    b: &FlatBattleState, uid: usize, from: i16, target: usize, dir: usize, len: usize, turn_at: Option<usize>, turned: usize,
    spectral: bool, mode: ChargeMode, rules: &ChargeRules,
) -> Option<([i16; MAX_PATH], i32)> {
    let a = &b.actors[uid];
    let mut path = [-1i16; MAX_PATH];
    let (mut tile, mut way, mut passed) = (from, dir, 0);
    for (i, slot) in path[..len].iter_mut().enumerate() {
        if turn_at == Some(i) {
            way = turned;
        }
        let next = b.map.neighbors[tile as usize][way];
        if next < 0 {
            return None;
        }
        let is_landing = i + 1 == len;
        match mode {
            ChargeMode::Ground => {
                if spectral {
                    if !can_phase(b, tile, next) || next == b.actors[target].tile || is_landing && !is_empty(b, next) {
                        return None;
                    }
                    let occupant = b.occ_actor[next as usize];
                    if occupant >= 0 {
                        let oa = &b.actors[occupant as usize];
                        if oa.alive() && !oa.is_airborne() && oa.side != a.side {
                            passed += 1;
                            if passed > 2 {
                                return None;
                            }
                        }
                    }
                } else if !can_enter_step(b, rules, tile, next, !is_landing) {
                    return None;
                }
            }
            ChargeMode::Dive => {
                if is_landing {
                    if !super::flight::can_hover_at(b, next) {
                        return None;
                    }
                } else if next == b.actors[target].tile || !super::flight::can_fly_through(b, uid, next) {
                    return None;
                }
                // Spectral dive (`Air -> Ground`) strictly has `passed == 0` (§2.5).
            }
            ChargeMode::Air => {
                if is_landing {
                    if !super::flight::can_hover_at(b, next) {
                        return None;
                    }
                } else if spectral {
                    if matches!(terrain(b, next), Some(0)) || next == b.actors[target].tile {
                        return None;
                    }
                    let occupant = b.occ_actor[next as usize];
                    if occupant >= 0 {
                        let oa = &b.actors[occupant as usize];
                        if oa.alive() && oa.is_airborne() && oa.side != a.side {
                            passed += 1;
                            if passed > 2 {
                                return None;
                            }
                        }
                    }
                } else if next == b.actors[target].tile || !super::flight::can_fly_through(b, uid, next) {
                    return None;
                }
            }
        }
        *slot = next;
        tile = next;
    }
    Some((path, passed))
}

/// `(per passed enemy, on the target)` soul damage of a spectral charge.
pub(crate) fn spectral_damage(b: &FlatBattleState, uid: usize) -> (i32, i32) {
    let resolve = b.actor_effective_bravery(uid);
    let impact = if b.actors[uid].mount.has_perk(HORSE_HOOVES) { 0.20 } else { 0.15 };
    let m = &b.actors[uid].mount;
    let phase = if m.riding && m.traits.rider & MountTraits::PHASE_RIDE != 0 { 1.05 } else { 1.0 };
    (mount_floor(resolve * 0.15 * phase).max(0), mount_floor(resolve * impact * phase).max(0))
}

pub(super) fn place(b: &mut FlatBattleState, uid: usize, tile: i16) {
    let old = b.actors[uid].tile;
    if old == tile {
        return;
    }
    if old >= 0 && b.occ_actor[old as usize] == uid as i16 {
        b.occ_actor[old as usize] = -1;
    }
    b.occ_actor[tile as usize] = uid as i16;
    let a = &mut b.actors[uid];
    a.tile = tile;
    // Spear mastery counts the distance of a teleport.
    a.tiles_moved = a.tiles_moved.saturating_add(b.map.tile_dist(old, tile) as i8);
    b.refresh_dynamic_auras();
}

struct Charge {
    rider: usize,
    target: usize,
    reacted: u64,
    weapon_fatigue: i16,
    ap_after: i16,
    walkers: u64,
    weapon_rolled: bool,
    ram_done: bool,
    mode: ChargeMode,
    rules: ChargeRules,
}

impl Charge {
    /// `M.isChargerFit`.
    fn rider_fit(&self, b: &FlatBattleState) -> bool {
        let a = &b.actors[self.rider];
        if !a.alive_on_map() || a.is_stunned() || a.is_rooted() {
            return false;
        }
        if a.is_solo_flyer() {
            !a.is_ranged() && a.disarm_turns == 0
        } else {
            a.mount.riding && has_mainhand_melee(a)
        }
    }

    /// `M.isTargetFit`.
    fn target_fit(&self, b: &FlatBattleState) -> bool {
        let t = &b.actors[self.target];
        t.alive_on_map() && t.side != b.actors[self.rider].side
            && b.map.tile_dist(b.actors[self.rider].tile, t.tile) == 1
    }

    /// Reactions at a stop. `Err(true)` = thrown back, `Err(false)` = out of action.
    fn react(&mut self, b: &mut FlatBattleState, is_last: bool) -> Result<(), bool> {
        let rules = self.rules;
        let side = b.actors[self.rider].side;
        let is_dive = self.mode == ChargeMode::Dive;
        let is_air = self.mode == ChargeMode::Air;
        let around = |b: &FlatBattleState, tile, air_layer: bool| -> Vec<usize> {
            neighbors(b, tile)
                .filter(|&o| b.actors[o].side != side && b.actors[o].is_airborne() == air_layer)
                .collect()
        };
        let tile = b.actors[self.rider].tile;
        if !is_air && rules.flags & CHARGE_IGNORE_SPEARWALL == 0 {
            for enemy in around(b, tile, false) {
                let e = &b.actors[enemy];
                if self.reacted >> enemy.min(63) & 1 != 0
                    || level_gap(b, tile, e.tile).abs() > 1
                {
                    continue;
                }
                // For dive landings, charger is still airborne at reaction check so check ground spearwall readiness directly!
                let sw_ok = if is_dive {
                    e.effects & EFF_SPEARWALL != 0
                        && e.has_ground_zoc()
                        && (e.perks & PERK_MAST_SPEAR != 0
                            || b.map.neighbors[e.tile as usize].iter().filter(|&&t| {
                                t >= 0
                                    && (b.map.levels[t as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                                    && usize::try_from(b.occ_actor[t as usize]).is_ok_and(|o| {
                                        o != self.rider && b.actors[o].side != e.side && b.actors[o].has_ground_zoc()
                                    })
                            }).count() == 0)
                } else {
                    spearwall_ready(b, enemy, self.rider)
                };
                if !sw_ok {
                    continue;
                }
                self.reacted |= 1 << enemy.min(63);
                // Temporarily align layer if diving so melee spearwall attack resolves on the landing rider!
                if is_dive {
                    b.actors[self.rider].flight.flags &= !FL_FLIGHT_AIRBORNE;
                }
                let mut p = AttackProfile::primary_of(&b.actors[enemy]);
                free(&mut p);
                p.spearwall_reaction = true;
                p.dive_reaction = is_dive;
                let (_, hit) = execute_attack_report_hit(b, enemy, self.rider, &p);
                if is_dive && b.actors[self.rider].alive() && b.actors[self.rider].mount.riding {
                    b.actors[self.rider].flight.flags |= FL_FLIGHT_AIRBORNE;
                }
                if !self.rider_fit(b) {
                    return Err(false);
                }
                if hit && !self.mode.ignores_pushback(&b.actors[self.rider]) {
                    return Err(true);
                }
            }
        }
        if !is_last && !is_dive && rules.flags & CHARGE_IGNORE_ZOC == 0 {
            for enemy in around(b, tile, is_air) {
                let e = &b.actors[enemy];
                let lvl_ok = is_air || level_gap(b, tile, e.tile).abs() <= 1;
                if self.reacted >> enemy.min(63) & 1 != 0 || !e.has_zoc_on_layer(is_air) || !lvl_ok {
                    continue;
                }
                self.reacted |= 1 << enemy.min(63);
                opportunity_attack(b, enemy, self.rider);
                if !self.rider_fit(b) {
                    return Err(false);
                }
            }
        }
        Ok(())
    }

    /// `M.braceCharge`: `true` when the thrust landed.
    fn brace(&self, b: &mut FlatBattleState) -> bool {
        if self.mode == ChargeMode::Air || self.reacted >> self.target.min(63) & 1 != 0 {
            return false;
        }
        let Some(mut p) = brace_attack(b, self.target, self.rider) else { return false };
        let is_dive = self.mode == ChargeMode::Dive;
        p.dive_reaction = is_dive;
        b.cavalry_round.braced |= 1 << self.target.min(63);
        if is_dive {
            b.actors[self.rider].flight.flags &= !FL_FLIGHT_AIRBORNE;
        }
        let hit = execute_attack_report_hit(b, self.target, self.rider, &p).1;
        if is_dive && b.actors[self.rider].alive() && (b.actors[self.rider].mount.riding || b.actors[self.rider].is_solo_flyer()) {
            b.actors[self.rider].flight.flags |= FL_FLIGHT_AIRBORNE;
        }
        hit
    }

    /// Hits, hooves and rear charges against morale (`M.checkChargeMorale`).
    fn shake(&self, b: &mut FlatBattleState, pincer: u8, death_ride: bool, spread: bool) {
        let hooves = b.actors[self.rider].mount.has_perk(HORSE_HOOVES);
        let ready = |b: &FlatBattleState, o: usize| {
            hooves && b.cavalry_round.shaken >> o.min(63) & 1 == 0 && b.actors[o].crus_blessed_turns <= 0
        };
        let mut queue: Vec<(usize, i32, bool)> = Vec::new();
        if self.target_fit(b) {
            let iron = ready(b, self.target);
            let penalty = match (pincer, iron) {
                (0, true) => -10,
                (0, false) => if death_ride { -10 } else { 0 },
                (1, false) => -10,
                (1, true) => -18,
                (_, false) => -15,
                (_, true) => -22,
            };
            if penalty != 0 {
                queue.push((self.target, penalty, iron));
            }
        }
        if hooves && spread {
            let side = b.actors[self.rider].side;
            for o in neighbors(b, b.actors[self.rider].tile) {
                if o != self.target && b.actors[o].side != side && ready(b, o) {
                    queue.push((o, -10, true));
                }
            }
        }
        for (o, penalty, iron) in queue {
            if iron {
                b.cavalry_round.shaken |= 1 << o.min(63);
            }
            check_morale_dir(b, o, -1, penalty);
        }
    }

    fn finish(&self, b: &mut FlatBattleState) {
        if self.ram_done || self.weapon_rolled { b.actors[self.rider].soul.strides = 0; }
        let killed = !b.actors[self.target].alive();
        let fit = self.rider_fit(b);
        if self.mode == ChargeMode::Dive && b.actors[self.rider].alive() {
            // Mandatory dive landing + 2-turn takeoff cooldown regardless of hit, miss, kill, or spearwall repel (§2.5)!
            b.actors[self.rider].flight.stance_lock_until = b.round.saturating_add(2);
            if b.actors[self.rider].is_airborne() {
                super::flight::set_airborne(b, self.rider, false);
            }
        }
        let a = &mut b.actors[self.rider];
        if !a.alive() {
            return;
        }
        if !self.weapon_rolled {
            a.fat = (a.fat - self.weapon_fatigue).max(0);
        }
        if killed && self.ram_done && fit && a.mount.has_perk(HORSE_TRAMPLE) {
            let gained = (a.ap - self.ap_after).max(0);
            if gained < 2 {
                a.ap = (a.ap + 2 - gained).min(a.dynamic_ap_max());
            }
        }
        b.refresh_dynamic_auras();
    }
}

/// Carries out a planned charge. `false` when it could not be paid for.
pub fn execute_charge(b: &mut FlatBattleState, uid: usize, plan: &ChargePlan) -> bool {
    if !b.live_charge_allowed(uid, plan.target, plan.spectral) { return false; }
    let Some(attack) = charge_attack(b, uid) else { return false };
    let (ap, fatigue, weapon_fatigue, mount_fat) = charge_cost(b, uid, &attack, plan.spectral, b.actors[uid].tile);
    let mut approach = b.actors[uid].soul;
    approach.step(plan.len as u8, b.round);
    let fatigue = approach.attack_fatigue(fatigue);
    let weapon_fatigue = approach.attack_fatigue(weapon_fatigue);
    if !can_charge(b, uid, plan.spectral) {
        return false;
    }
    if plan.mode == ChargeMode::Dive && !b.actors[uid].flight.can_dive_on_round(b.round) {
        return false;
    }
    if plan.mode == ChargeMode::Ground && !b.actors[uid].is_airborne() && b.actors[plan.target].is_airborne() {
        return false;
    }
    let rules = effective_charge_rules(&b.actors[uid], b.actors[uid].is_airborne());
    #[cfg(feature = "decision-trace")]
    crate::policy::observation::mark(b,uid,None,if plan.spectral {"actives.pale_spectral_charge"} else if b.actors[uid].is_solo_flyer() {"actives.pale_beast_charge"} else {"actives.pale_mounted_charge"},
        plan.target as i16,b.actors[plan.target].tile);
    let mut input = RamInput {
        distance: plan.len as i32,
        turned: plan.turn_at.is_some() && !plan.spectral,
        startled: plan.startled,
        wheel_bonus: b.actors[uid].mount.wheel_rounds > 0,
        mount_fat: if b.actors[uid].is_solo_flyer() { 0 } else { b.actors[uid].mount.fat.into() },
        spectral: plan.spectral,
        ..RamInput::default()
    };
    let start = b.actors[uid].tile;
    clear_cover_ally_link(b, uid);
    let a = &mut b.actors[uid];
    a.ap -= ap;
    a.spend_skill_fat(fatigue);
    a.used_skill = 1;
    a.faf_spent = 1;
    a.effects &= !EFF_IJUG_CHARGED;
    a.effects2 |= EFF2_STEADY_BRACE_BROKEN;
    let m = &mut a.mount;
    if mount_fat > 0 {
        m.add_fat(mount_fat);
    }
    m.cooldown = rules.cooldown;
    m.wheel_rounds = 0;
    m.charged = true;
    m.exposed = true;
    m.moved = true;
    on_actor_used_active_skill(b, uid, false);
    on_non_free_skill_executed(b, uid, ap, true, false, false, false, false);
    let mut charge = Charge {
        rider: uid,
        target: plan.target,
        reacted: 0,
        weapon_fatigue,
        ap_after: b.actors[uid].ap,
        walkers: pincer_walkers(b, uid, plan.target),
        weapon_rolled: false,
        ram_done: false,
        mode: plan.mode,
        rules,
    };
    let last = plan.len - 1;
    let is_dive = plan.mode == ChargeMode::Dive;
    let is_air = plan.mode == ChargeMode::Air;
    for i in 0..plan.len {
        let tile = plan.path[i];
        let stops = if is_dive {
            // Air-to-ground dive teleports straight over obstacles/ground units to `landing` (`i == last`),
            // and spectral dive deals 0 transit hits (§2.5)!
            i == last
        } else if plan.spectral {
            pass_through_layer(b, uid, tile, is_air);
            i == last
        } else {
            let zoc_here = rules.flags & CHARGE_IGNORE_ZOC == 0
                && zoc_count_at_layer(b, tile, b.actors[uid].side, is_air) > 0;
            // Cannot stop on an occupied fly-through / airborne-occupied midpoint tile; only stop if `is_empty(b, tile)`.
            i == last || ((plan.turn_at == Some(i + 1) || zoc_here) && is_empty(b, tile))
        };
        if !stops {
            continue;
        }
        let tile_ok = if is_dive || is_air {
            super::flight::can_hover_at(b, tile)
        } else {
            is_empty(b, tile)
        };
        if !tile_ok {
            charge.finish(b);
            return true;
        }
        place(b, uid, tile);
        settle_arrival(b, uid);
        if !charge.rider_fit(b) {
            charge.finish(b);
            return true;
        }
        if let Err(thrown_back) = charge.react(b, i == last) {
            if thrown_back {
                let back = if is_dive || is_air {
                    plan.path[..i]
                        .iter()
                        .rev()
                        .copied()
                        .find(|&t| super::flight::can_hover_at(b, t))
                        .unwrap_or(start)
                } else {
                    plan.path[..i].iter().rev().copied().find(|&t| is_empty(b, t)).unwrap_or(start)
                };
                if back == start || (if is_dive || is_air { super::flight::can_hover_at(b, back) } else { is_empty(b, back) }) {
                    if back == start || is_empty(b, back) {
                        place(b, uid, back);
                        settle_arrival(b, uid);
                    }
                }
            }
            charge.finish(b);
            return true;
        }
    }
    if !charge.target_fit(b) {
        charge.finish(b);
        return true;
    }
    input.braced = charge.brace(b);
    // Once dive reaches the impact/weapon stage at `landing`, land immediately so melee strike & target layers match!
    if is_dive && b.actors[uid].alive() && b.actors[uid].is_airborne() {
        b.actors[uid].flight.stance_lock_until = b.round.saturating_add(2);
        super::flight::set_airborne(b, uid, false);
    }
    if !charge.rider_fit(b) || !charge.target_fit(b) {
        charge.finish(b);
        return true;
    }
    // The rider's speed counts at the moment of impact.
    input.initiative = b.actors[uid].stat_initiative() as i32;
    let landing = b.actors[uid].tile;
    let pincer = if input.braced && !plan.spectral { 0 } else { pincer_tier(b, charge.walkers, plan.target, landing) };
    let mut strike = attack;
    free(&mut strike);
    strike.is_free_counter = false;
    strike.pincer = pincer;
    let mut synth_mount = b.actors[uid].mount;
    synth_mount.charge = rules;
    if plan.spectral {
        let hit = ram(&synth_mount, &input);
        strike.charge_bonus = if input.braced { 0 } else { (hit.distance + hit.tier).clamp(0, 255) as u8 };
        charge.weapon_rolled = true;
        if pincer > 0 {
            b.cavalry_round.pincered |= 1 << plan.target.min(63);
        }
        let (_, hit) = execute_attack_report_hit(b, uid, plan.target, &strike);
        if hit && charge.rider_fit(b) && b.actors[plan.target].alive() {
            let soul = spectral_damage(b, uid).1;
            pierce(b, uid, plan.target, soul, true);
            if pincer > 0 && b.actors[plan.target].alive() {
                charge.shake(b, pincer, false, false);
            }
        }
        charge.finish(b);
        return true;
    }
    if pincer > 0 {
        b.cavalry_round.pincered |= 1 << plan.target.min(63);
    }
    input.pincer = pincer;
    let impact = collision(&b.actors[uid], &b.actors[plan.target], &synth_mount, plan.mode, input);
    let was_staggered = b.actors[plan.target].stagger_turns > 0;
    b.actors[uid].soul.step(plan.len as u8, b.round);
    charge.ram_done = true;
    super::mount::ram_hit(b,uid,plan.target,impact.total,is_dive);
    if charge.rider_fit(b) && charge.target_fit(b) {
        strike.arm_mult *= rules.armor_mult;
        if is_dive {
            let a_ref = &b.actors[uid];
            if a_ref.mount.breed == MountBreed::BoneDragon
                || (a_ref.mount.family == MountFamily::Wyvern && a_ref.mount.tier >= 5)
            {
                strike.arm_mult += 0.20;
            } else if a_ref.mount.family == MountFamily::Gryphon
                || (a_ref.mount.family == MountFamily::Wyvern && a_ref.mount.tier == 4)
            {
                strike.arm_mult *= 1.15;
            }
            if a_ref.mount.breed == MountBreed::SanctumPegasus
                && b.actors[plan.target].is_crusader_undead_target()
            {
                strike.dmg_mult *= 1.10;
            }
        }
        couch(b, uid, plan, &mut strike);
        let death_ride = b.actors[uid].mount.death_ride_ready;
        let death_charge = b.actors[uid].mount.death_charge_ready;
        charge.weapon_rolled = true;
        let chance = calc_hitchance(b, uid, plan.target, &strike) as f32 * 0.01;
        let (_, hit) = execute_attack_report_hit(b, uid, plan.target, &strike);
        wear_couched(b, uid, &strike, if b.expected_afterstate_mode { chance } else { f32::from(u8::from(hit)) });
        if hit && charge.rider_fit(b) {
            apply_effects(b, &charge, plan, &rules, pincer, was_staggered, death_ride, death_charge, impact.total);
        }
    }
    unicorn_landing(b, uid, is_dive);
    if !b.actors[plan.target].alive() {
        super::mount::grant_free_bite(&mut b.actors[uid]);
    }
    charge.finish(b);
    true
}

/// The weapon stage of a charge with the lance (airborne & dive cap couched run at 4 tiles, §2.5 / §3.5).
fn couch(b: &FlatBattleState, uid: usize, plan: &ChargePlan, strike: &mut AttackProfile) {
    let lance = &b.actors[uid].lance;
    if lance.held && !plan.spectral {
        let run = if plan.mode == ChargeMode::Ground { plan.len } else { plan.len.min(4) };
        strike.couch(&b.lance_rules, run, lance.holy && b.actors[plan.target].is_crusader_undead_target());
    }
}

/// A charge that lands wears the lance; one the shield stops did so already.
fn wear_couched(b: &mut FlatBattleState, uid: usize, strike: &AttackProfile, landed: f32) {
    if strike.couched == 0 {
        return;
    }
    let wear = f32::from(b.actors[uid].lance.wear);
    b.actors[uid].wear_lance(wear * landed);
}

/// A spectral charge drains same-layer enemies it crosses before it lands (§2.5).
fn pass_through_layer(b: &mut FlatBattleState, uid: usize, tile: i16, air_layer: bool) {
    let occupant = b.occ_actor[tile as usize];
    if occupant < 0
        || b.actors[occupant as usize].side == b.actors[uid].side
        || b.actors[occupant as usize].is_airborne() != air_layer
    {
        return;
    }
    let enemy = occupant as usize;
    let damage = spectral_damage(b, uid).0;
    pierce(b, uid, enemy, damage, true);
    if b.actors[enemy].alive() {
        check_morale_dir(b, enemy, -1, 0);
    }
}

/// `M.applyChargeEffects`.
fn apply_effects(
    b: &mut FlatBattleState, charge: &Charge, plan: &ChargePlan, rules: &ChargeRules, pincer: u8,
    was_staggered: bool, death_ride: bool, death_charge: bool, ram_power:i32,
) {
    let (uid, target) = (charge.rider, charge.target);
    let tier = usize::from(b.actors[uid].mount.tier).min(5);
    let mut push = None;
    let mut blocked = false;
    if b.actors[target].alive() {
        if rules.flags & CHARGE_STAGGER != 0 {
            b.stagger(target);
        }
        for chills in [b.actors[uid].lance.nether, rules.flags & CHARGE_CHILL != 0] {
            if chills {
                try_apply_grave_chill(b, target);
            }
        }
        if rules.flags & CHARGE_BLEED != 0 {
            bleed(&mut b.actors[target], WOLF_BLEED[tier]);
        }
        if rules.push > 0 {
            if rules.flags & CHARGE_MAMMOTH != 0 {
                blocked = super::mammoth::push(b, uid, target, ram_power);
            } else {
                (push, blocked) = plan_push(b, uid, target, rules.push);
            }
        }
    }
    let mut trampled = false;
    if b.actors[target].alive() && b.actors[uid].mount.has_perk(HORSE_TRAMPLE) && plan.len >= usize::from(rules.trample_min) {
        let (lo, hi) = TRAMPLE_DAMAGE[tier];
        let damage = b.rng.randint(lo, hi);
        fixed_hit(b, uid, target, damage, 0.3, false);
        trampled = true;
    }
    let t = &b.actors[target];
    if t.alive() {
        let stun = blocked && rules.flags & CHARGE_STUN_ON_BLOCK != 0 || death_charge && (was_staggered || blocked);
        if stun && t.flags & FL_IMM_STUN == 0 {
            b.stun(target, 1);
        } else if trampled && blocked && !t.is_stunned() && t.daze_turns == 0 && t.flags2 & FL2_IMM_DAZE == 0 {
            b.daze(target, 1);
        }
        match b.actors[uid].mount.breed {
            MountBreed::Nightmare => haunt(&mut b.actors[target]),
            MountBreed::FrenziedHyena => bleed(&mut b.actors[target], 10),
            _ => {}
        }
    }
    if b.actors[target].alive() {
        let spiked = b.actors[uid].mount;
        if spiked.ironmane_armor && spiked.saddle > 0 && blocked {
            let damage = b.rng.randint(20, 35);
            fixed_hit(b, uid, target, damage, 0.2, true);
        }
    }
    let spread_terror = charge.mode == ChargeMode::Ground;
    if charge.mode != ChargeMode::Ground {
        // T3–T4 Wyvern dive/airborne impact poison, T5 Bone Dragon dive `-15` non-undead morale check (`龙威震慑`),
        // & Vampiric Bat dive +10 HP heal (§3.2 / Spec Addendum 4).
        let a_mount = b.actors[uid].mount;
        let is_bone_dragon = a_mount.breed == MountBreed::BoneDragon
            || (a_mount.family == MountFamily::Wyvern && a_mount.tier >= 5);
        if is_bone_dragon {
            if charge.mode == ChargeMode::Dive && b.actors[target].alive() && !b.actors[target].is_undead() {
                check_morale_dir(b, target, -1, -15);
            }
        } else if a_mount.family == MountFamily::Wyvern && a_mount.tier >= 3 && b.actors[target].alive() {
            let t = &mut b.actors[target];
            if t.perks2 & PERK2_IMM_POISON == 0 && !t.is_undead() {
                if t.mount.venom_turns == 0 {
                    t.add_init_base(-15);
                }
                t.mount.venom_turns = 2;
            }
        }
        if charge.mode == ChargeMode::Dive
            && a_mount.family == MountFamily::GiantBat
            && a_mount.undead
            && b.actors[uid].alive()
        {
            b.actors[uid].heal_hp_uc_aware(10);
        }
    }
    charge.shake(b, pincer, death_ride, spread_terror);
    if let Some(tile) = push {
        let tgt_air = b.actors[target].is_airborne();
        let tile_ok = if tgt_air { super::flight::can_hover_at(b, tile) } else { is_empty(b, tile) };
        if b.actors[target].alive() && tile_ok {
            let fall = if tgt_air {
                0
            } else {
                (level_gap(b, b.actors[target].tile, tile).abs() - 1).max(0) * 10
            };
            b.actors[target].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
            place(b, target, tile);
            settle_push(b, target);
            if fall > 0 {
                pierce(b, uid, target, fall, false);
            }
        }
    }
}

/// `effects.pale_mounted_bleed`: a second one only starts the two turns over.
fn bleed(t: &mut FlatActor, damage: u8) {
    if t.flags & FL_IMM_BLEED != 0 {
        return;
    }
    if t.mount.mounted_bleed_ticks == 0 {
        t.mount.mounted_bleed = damage;
        t.mount.mounted_bleed_round = 0;
    }
    t.mount.mounted_bleed_ticks = 2;
}

/// `effects.pale_mount_nightmare_haunt_status`.
fn haunt(t: &mut FlatActor) {
    if t.morale == MORALE_IGNORE || t.crus_blessed_turns > 0 {
        return;
    }
    if t.mount.nightmare_turns == 0 {
        t.brav -= 15;
    }
    t.mount.nightmare_turns = 2;
}

/// `M.planChargePush`: `(tile, blocked)`.
fn plan_push(b: &mut FlatBattleState, uid: usize, target: usize, tiles: u8) -> (Option<i16>, bool) {
    let t = &mut b.actors[target];
    if t.is_rooted() {
        t.add_fatigue(10);
        return (None, false);
    }
    let tgt_air = b.actors[target].is_airborne();
    if !tgt_air && resolve_pull(b, target) {
        return (None, false);
    }
    let t = &mut b.actors[target];
    if t.flags & FL_IMM_KB != 0 {
        t.add_fatigue(10);
        return (None, false);
    }
    let start = t.tile;
    let Some(dir) = direction(b, b.actors[uid].tile, start) else { return (None, false) };
    let open = |b: &FlatBattleState, from: i16, way: usize| {
        let next = b.map.neighbors[from as usize][way];
        let ok = if tgt_air {
            next >= 0 && super::flight::can_hover_at(b, next)
        } else {
            next >= 0 && is_empty(b, next) && level_gap(b, from, next) <= 1
        };
        ok.then_some(next)
    };
    if tiles == 1 {
        let free = [0, 5, 1].into_iter().find_map(|turn| open(b, start, (dir + turn) % 6));
        if free.is_none() {
            b.actors[target].add_fatigue(10);
        }
        return (free, free.is_none());
    }
    let mut tile = start;
    for _ in 0..tiles {
        match open(b, tile, dir) {
            Some(next) => tile = next,
            None => return ((tile != start).then_some(tile), true),
        }
    }
    (Some(tile), false)
}

/// Unicorn / Sanctum Gryphon dive light: adjacent same-layer enemy undead lose 10 melee skill until the end of their turn.
fn unicorn_landing(b: &mut FlatBattleState, uid: usize, is_dive: bool) {
    let a = &b.actors[uid];
    let triggers = a.mount.breed == MountBreed::Unicorn
        || (is_dive && a.mount.breed == MountBreed::SanctumGryphon);
    if !a.alive_on_map() || !a.mount.riding || !triggers {
        return;
    }
    let side = a.side;
    let air = a.is_airborne();
    let undead: Vec<usize> = neighbors(b, a.tile)
        .filter(|&o| b.actors[o].is_airborne() == air && b.actors[o].side != side && b.actors[o].is_undead())
        .collect();
    for o in undead {
        let t = &mut b.actors[o];
        if t.mount.unicorn_turns == 0 {
            t.msk -= 10;
            t.r1_msk_unbaked -= 10.0;
        }
        t.mount.unicorn_turns = 1;
    }
}

// ───────────────────────── wheel about and mount skills ─────────────────────────

/// Tiles `actives.pale_wheel_about` can reach (including airborne obstacle-bypass wheeling, §2.5).
pub fn wheel_tiles(b: &FlatBattleState, uid: usize) -> Vec<i16> {
    let a = &b.actors[uid];
    let (ap, _) = a.mount.wheel_cost();
    if !a.mount.can_wheel() || a.ap < ap || a.is_rooted() || a.is_stunned() || hostiles_around(b, uid, a.tile) >= 4 {
        return Vec::new();
    }
    let range = if a.stagger_turns > 0 { 1 } else { a.mount.wheel_range };
    if a.is_airborne() {
        let mut out = Vec::new();
        for mid in b.map.neighbors[a.tile as usize] {
            if mid < 0 || !super::flight::can_fly_through(b, uid, mid) {
                continue;
            }
            if super::flight::can_hover_at(b, mid)
                && level_gap(b, a.tile, mid).abs() <= 3
                && zoc_count_at_layer(b, mid, a.side, true) == 0
                && !out.contains(&mid)
            {
                out.push(mid);
            }
            if range >= 2 {
                for dst in b.map.neighbors[mid as usize] {
                    if dst < 0
                        || dst == a.tile
                        || b.map.tile_dist(a.tile, dst) < 2
                        || !super::flight::can_hover_at(b, dst)
                        || level_gap(b, a.tile, dst).abs() > 3
                        || zoc_count_at_layer(b, dst, a.side, true) != 0
                    {
                        continue;
                    }
                    if !out.contains(&dst) {
                        out.push(dst);
                    }
                }
            }
        }
        return out;
    }
    // The leap itself: at the first step any empty tile, farther out only what the mount's own step reaches.
    let climb = i32::from(a.climb());
    let open = |from: i16, to: i16| {
        is_empty(b, to) && !matches!(terrain(b, to), Some(0 | 9)) && level_gap(b, from, to).abs() <= climb
    };
    let mut seen = vec![a.tile];
    let mut edge = vec![a.tile];
    for _ in 0..range {
        let mut next_edge = Vec::new();
        for &tile in &edge {
            for next in b.map.neighbors[tile as usize] {
                if next < 0 || seen.contains(&next) || tile != a.tile && b.map.tile_dist(a.tile, next) < 2 {
                    continue;
                }
                if open(tile, next) {
                    seen.push(next);
                    next_edge.push(next);
                }
            }
        }
        edge = next_edge;
    }
    seen.retain(|&t| t != a.tile && zoc_count_at(b, t, a.side) == 0);
    seen
}

pub fn execute_wheel(b: &mut FlatBattleState, uid: usize, tile: i16) -> bool {
    if !wheel_tiles(b, uid).contains(&tile) {
        return false;
    }
    #[cfg(feature = "decision-trace")]
    crate::policy::observation::mark(b,uid,None,"actives.pale_wheel_about",-1,tile);
    clear_cover_ally_link(b, uid);
    let a = &mut b.actors[uid];
    let (ap, fat) = a.mount.wheel_cost();
    a.ap -= ap;
    a.used_skill = 1;
    a.mount.add_fat(fat);
    a.mount.wheeled = true;
    a.mount.wheel_rounds = 2;
    a.mount.moved = true;
    a.mount.own_tile = tile;
    place(b, uid, tile);
    settle_arrival(b, uid);
    after_mount_skill(b, uid, ap, false);
    true
}

/// Perks of the rider that count the active skills he uses.
fn after_mount_skill(b: &mut FlatBattleState, uid: usize, ap: i16, is_attack: bool) {
    if b.actors[uid].alive() {
        on_actor_used_active_skill(b, uid, false);
        on_non_free_skill_executed(b, uid, ap, is_attack, false, false, false, false);
    }
}

/// The bite a wolf or serpent can deliver now.
pub fn mount_strike(a: &FlatActor) -> Option<AttackProfile> {
    let m = &a.mount;
    if !m.riding || m.bites_left == 0 && !m.free_bite {
        return None;
    }
    let (kind, max_r, arm_mult, dir_mult, dmg_meta, fat) = match m.family {
        MountFamily::Wolf => (MountStrike::Bite, 1, 0.7, 0.25, SDMG_CUTTING | SDMG_PIERCING, FAT_BITE),
        MountFamily::Serpent => (MountStrike::Venom, 2, 0.9, 0.35, SDMG_PIERCING, FAT_SERPENT_BITE),
        _ => return None,
    };
    let ap_cost = if m.free_bite { 0 } else { 3 };
    (a.ap >= ap_cost && m.fat_left() >= fat && !a.is_stunned()).then_some(AttackProfile {
        mount_strike: kind,
        ap_cost,
        fat_is_final: true,
        min_r: 1,
        max_r,
        arm_mult,
        dir_mult,
        dmg_mult: 1.0,
        use_shield: true,
        dmg_meta: SDMG_KNOWN | dmg_meta,
        ..AttackProfile::default()
    })
}

pub fn execute_strike(b: &mut FlatBattleState, uid: usize, target: usize) -> bool {
    let Some(p) = mount_strike(&b.actors[uid]) else { return false };
    if !b.actors[uid].same_layer(&b.actors[target]) {
        return false;
    }
    let (from, to) = (b.actors[uid].tile, b.actors[target].tile);
    let max_lvl = if b.actors[uid].is_airborne() { 99 } else { 1 };
    if to < 0 || b.map.tile_dist(from, to) > p.max_r || level_gap(b, from, to).abs() > max_lvl {
        return false;
    }
    #[cfg(feature = "decision-trace")]
    crate::policy::observation::mark(b,uid,None,if p.mount_strike==MountStrike::Bite {"actives.pale_mount_bite"} else {"actives.pale_mount_serpent_bite"},target as i16,to);
    let m = &mut b.actors[uid].mount;
    if m.free_bite {
        m.free_bite = false;
    } else {
        m.bites_left -= 1;
    }
    m.add_fat(if p.mount_strike == MountStrike::Bite { FAT_BITE } else { FAT_SERPENT_BITE });
    execute_attack_report_hit(b, uid, target, &p).0
}

/// `actives.pale_mount_web` against a target it would accept (§2.2, §2.8).
pub fn can_web(b: &FlatBattleState, uid: usize, target: usize) -> bool {
    let (a, t) = (&b.actors[uid], &b.actors[target]);
    let max_lvl = if t.is_airborne() { 2 } else { 4 };
    a.mount.riding
        && a.mount.family == MountFamily::Spider
        && a.mount.webs_left > 0
        && a.mount.web_cooldown == 0
        && !a.is_rider_stunned_aloft()
        && a.ap >= 4
        && a.mount.fat_left() >= FAT_WEB
        && super::flight::can_net_target(t)
        && t.side != a.side
        && b.map.tile_dist(a.tile, t.tile) <= 3
        && level_gap(b, a.tile, t.tile).abs() <= max_lvl
}

pub fn execute_web(b: &mut FlatBattleState, uid: usize, target: usize) -> bool {
    if !can_web(b, uid, target) {
        return false;
    }
    #[cfg(feature = "decision-trace")]
    crate::policy::observation::mark(b,uid,None,"actives.pale_mount_web",target as i16,b.actors[target].tile);
    let venom = {
        let a = &mut b.actors[uid];
        a.ap -= 4;
        a.used_skill = 1;
        a.mount.add_fat(FAT_WEB);
        a.mount.webs_left -= 1;
        a.mount.web_cooldown = 2;
        a.mount.web_poison || a.mount.breed == MountBreed::VenomfangSpider
    };
    let hit = super::flight::resolve_net_or_web_hit(b, uid, target, true);
    if hit && venom && b.actors[target].alive() {
        let t = &mut b.actors[target];
        if t.perks2 & PERK2_IMM_POISON == 0 && !t.is_undead() {
            t.effects2 |= EFF2_SPIDER_POISON;
            t.spider_poison_turns = t.spider_poison_turns.max(3);
            t.spider_poison_stacks = t.spider_poison_stacks.saturating_add(1);
        }
    }
    after_mount_skill(b, uid, 4, true);
    true
}

/// The corpse `actives.pale_mount_devour` would eat: at the hyena's feet or next to it.
pub(crate) fn corpse_to_devour(b: &FlatBattleState, uid: usize) -> Option<i16> {
    let a = &b.actors[uid];
    if !a.mount.riding || a.is_airborne() || a.mount.family != MountFamily::Hyena || a.ap < 3 || a.is_stunned() {
        return None;
    }
    let tile = a.tile;
    std::iter::once(tile).chain(b.map.neighbors[tile as usize]).find(|&t| {
        t >= 0 && b.corpse_tile[t as usize] & (CORPSE_PRESENT | CORPSE_SELF_RES | CORPSE_GUARD) == CORPSE_PRESENT
            && level_gap(b, tile, t).abs() <= 1
    })
}

pub fn execute_devour(b: &mut FlatBattleState, uid: usize) -> bool {
    let Some(corpse) = corpse_to_devour(b, uid) else { return false };
    b.consume_corpse(corpse as usize);
    let a = &mut b.actors[uid];
    a.ap -= 3;
    a.used_skill = 1;
    a.mount.dur = (a.mount.dur + 20 + 10 * i16::from(a.mount.tier)).min(a.mount.dur_max);
    if a.mount.breed == MountBreed::FrenziedRottenHyena {
        a.heal_hp_uc_aware(15);
    }
    after_mount_skill(b, uid, 3, false);
    true
}

/// The weapon stage of this charge, as the scorers weigh it.
pub(crate) fn charge_strike(b: &FlatBattleState, uid: usize, plan: &ChargePlan) -> Option<AttackProfile> {
    let mut p = charge_attack(b, uid)?;
    p.pincer = plan.pincer;
    if plan.spectral {
        p.charge_bonus = if plan.brace { 0 } else { (plan.ram.distance + plan.ram.tier).clamp(0, 255) as u8 };
    } else {
        p.arm_mult *= b.actors[uid].mount.charge.armor_mult;
        if plan.mode == ChargeMode::Dive {
            let a_ref = &b.actors[uid];
            if a_ref.mount.breed == MountBreed::BoneDragon
                || (a_ref.mount.family == MountFamily::Wyvern && a_ref.mount.tier >= 5)
            {
                p.arm_mult += 0.20;
            } else if a_ref.mount.family == MountFamily::Gryphon
                || (a_ref.mount.family == MountFamily::Wyvern && a_ref.mount.tier == 4)
            {
                p.arm_mult *= 1.15;
            }
            if a_ref.mount.breed == MountBreed::SanctumPegasus
                && b.actors[plan.target].is_crusader_undead_target()
            {
                p.dmg_mult *= 1.10;
            }
        }
    }
    couch(b, uid, plan, &mut p);
    Some(p)
}

/// Expected quality of the charge for the scripted rider: landing chance times damage, less the risk.
pub fn charge_value(b: &FlatBattleState, uid: usize, plan: &ChargePlan) -> f32 {
    let Some(mut p) = charge_attack(b, uid) else { return 0.0 };
    p.pincer = plan.pincer;
    if plan.mode == ChargeMode::Dive {
        let a_ref = &b.actors[uid];
        if a_ref.mount.breed == MountBreed::BoneDragon
            || (a_ref.mount.family == MountFamily::Wyvern && a_ref.mount.tier >= 5)
        {
            p.arm_mult += 0.20;
        } else if a_ref.mount.family == MountFamily::Gryphon
            || (a_ref.mount.family == MountFamily::Wyvern && a_ref.mount.tier == 4)
        {
            p.arm_mult *= 1.15;
        }
        if a_ref.mount.breed == MountBreed::SanctumPegasus
            && b.actors[plan.target].is_crusader_undead_target()
        {
            p.dmg_mult *= 1.10;
        }
    }
    couch(b, uid, plan, &mut p);
    let hit = calc_hitchance(b, uid, plan.target, &p) as f32 * 0.01;
    let weapon = super::damage::expected_damage_against(b, uid, plan.target, &p);
    let impact = if plan.brace { plan.ram.total as f32 * 0.6 } else { plan.ram.total as f32 };
    let end_air = plan.mode == ChargeMode::Air;
    let crowd = (hostiles_around_layer(b, b.actors[uid].side, plan.landing(), end_air) - 1).max(0) as f32;
    let sw_pen = if plan.mode == ChargeMode::Dive { 24.0 } else { 18.0 };
    impact + hit * (weapon.0 + weapon.1 * 0.5) + smashed_shield(b, uid, plan.target, &p, hit) + f32::from(plan.pincer) * 6.0
        - plan.hazard as f32 * sw_pen - plan.zones as f32 * 8.0 - crowd * 6.0
}

/// What the lance is worth when the shield stops it (`AI.estimateChargeOutcome`).
pub(crate) fn smashed_shield(b: &FlatBattleState, uid: usize, target: usize, p: &AttackProfile, hit: f32) -> f32 {
    let t = &b.actors[target];
    if p.couched == 0 || !t.has_shield() {
        return 0.0;
    }
    let [low, high] = b.actors[uid].lance.shield_damage.map(f32::from);
    let damage = (low + high) * 0.5;
    let caught = (raw_shield_defense(t, false) * 0.02).min(1.0 - hit).max(0.0);
    caught * damage * 0.45 * if f32::from(t.sh_cond) <= damage { 1.35 } else { 0.85 }
}


#[cfg(test)]
mod mass_tests {
    use super::*;

    #[test]
    fn flight_stances_and_effects_use_the_same_collision() {
        let mut rider = FlatActor { mass: 152, ..Default::default() };
        let mut target = FlatActor { mass: 106, ..Default::default() };
        let mut m = MountState { tier: 3, ..Default::default() };
        m.charge.ram = [0,0,6,12,18];
        m.charge.ram_len = 5;
        m.charge.range = 4;
        let input = RamInput { distance: 4, initiative: 40, ..Default::default() };
        // The client already included the armor bonus in mass on both sides.
        let light = FlatActor { mass: 40, ..Default::default() };
        let direct = collision(&rider, &light, &m, ChargeMode::Ground, input);
        assert_eq!((direct.mass_mod_pct, direct.base_impact, direct.total, direct.braced_total), (-21, 76, 60, 13));
        let back = collision(&rider, &light, &m, ChargeMode::Ground, RamInput { pincer: 2, ..input });
        assert_eq!((back.mass_mod_pct, back.total), (0, 114));
        let plain = collision(&rider, &target, &m, ChargeMode::Ground, input);
        target.perks |= PERK_BATTLE_FORGED;
        assert_eq!(collision(&rider, &target, &m, ChargeMode::Ground, input), plain);
        let knight = FlatActor { mass: 170, perks: PERK_BATTLE_FORGED, ..Default::default() };
        let same = collision(&knight, &knight, &m, ChargeMode::Ground, input);
        assert_eq!((same.weight, same.mass_mod_pct), (39, -50));
        for stance in [EFF_SHIELDWALL, EFF_HOLD_STEADY, EFF_SHIELDWALL | EFF_HOLD_STEADY] {
            target.effects = stance;
            assert_eq!(collision(&rider,&target,&m,ChargeMode::Ground,input).total,38);
        }
        rider.flight.flags |= FL_FLIGHT_CAN_FLY;
        for size in [3,5,7,8,9,11] {
            rider.flight.size_value = size;
            assert_eq!(ChargeMode::Dive.ignores_pushback(&rider), size >= 8);
            assert_eq!(ChargeMode::Ground.ignores_pushback(&rider), size >= 8);
            assert!(!ChargeMode::Air.ignores_pushback(&rider));
        }
        rider.flight.size_value = 7;
        assert_eq!(collision(&rider,&target,&m,ChargeMode::Air,input).base_impact,76);
        assert_eq!(collision(&rider,&target,&m,ChargeMode::Dive,input).base_impact,91);
        assert_eq!(collision(&rider,&target,&m,ChargeMode::Ground,input).base_impact,49);
        rider.flight.size_value = 3;
        assert_eq!(collision(&rider,&target,&m,ChargeMode::Dive,input).base_impact,76);
        rider.flight.size_value = 5;
        rider.flight.flags |= FL_FLIGHT_SOLO;
        rider.mass = 72;
        m.charge.ram[4] = 16;
        target.mass = 0;
        assert_eq!(collision(&rider,&target,&m,ChargeMode::Dive,RamInput { initiative: 100, ..input }).total,68);
    }
}
