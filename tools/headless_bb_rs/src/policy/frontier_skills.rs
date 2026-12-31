//! Typed V6.3 actions shared by root search, scripted turns and enemy replies.
//! Orders and multi-hit skills are paid once. Always revalidate on execution.
use super::actions::{CandidateAction, FRONTIER_KIND};
use crate::combat::{self, frontier as effects, *};
use crate::hex::{can_aim, zoc_count_at_layer};
use crate::state::{frontier::*, *};
use FrontSkill::*;
mod decision;
pub(crate) mod exposure;
pub(crate) mod position;
pub(crate) use decision::finish;

#[derive(Clone, Copy)]
struct Move {
    slot: usize,
    id: FrontSkill,
    ap: i16,
    fat: i16,
    min: i32,
    max: i32,
}

#[derive(Default, Clone, Copy)]
struct Targets {
    mask: u64,
    main: Option<usize>,
    landing: Option<i16>,
    object: Option<usize>,
}
impl Targets {
    #[inline]
    fn add(&mut self, i: usize) {
        self.mask |= 1u64 << i;
    }
    fn indices(&self) -> impl Iterator<Item = usize> {
        let mut m = self.mask;
        std::iter::from_fn(move || {
            if m == 0 {
                return None;
            }
            let i = m.trailing_zeros() as usize;
            m &= m - 1;
            Some(i)
        })
    }
}

fn weapon(id: FrontSkill) -> bool {
    matches!(
        id,
        AncestorChop
            | OrcScarPounce
            | OrcFlayerRend
            | OrcIronscarSlam
            | OrcReaverHookSlash
            | SkullCrush
            | ConquerorObeliskCleave
    )
}
fn able(b: &FlatBattleState, uid: usize, slot: usize) -> Option<Move> {
    let a = &b.actors[uid];
    if !a.alive_on_map()
        || a.is_stunned()
        || a.is_sleeping()
        || a.is_captive()
        || a.morale == MORALE_FLEEING
        || slot >= a.n_skill_slots as usize
        || a.front.locked[slot] > 0
    {
        return None;
    }
    let sl = a.skill_slots[slot];
    let id = FrontSkill::from_ssid(sl.ssid)?;
    let def = id.data();
    if b.round == a.front.loaded_round && a.is_live_slot_idx_root_unusable(slot) {
        return None;
    }
    if weapon(id)
        && (a.disarm_turns > 0 || a.pri_is_wep == 0 || a.is_ranged() || a.lance.is_broken())
    {
        return None;
    }
    let mut range = (def.min, def.max);
    let (mut ap, mut fat) = a.blow_cost(slot);
    match id {
        MountMammothSweep
            if !a.mount.riding
                || a.mount.family != MountFamily::Mammoth
                || a.mount.fat_left() < 18 =>
        {
            return None
        }
        ConquerorImperialEdict if a.front.phase == 2 => return None,
        ConquerorAwakenGuard if !can_awaken(b, uid) => return None,
        AncestorChop
            if a.flags & FL_IS_2H == 0 || !(a.front.has(CARRIES_AXE) || a.wep_is_axe != 0) =>
        {
            return None
        }
        OrcFlayerRend if !a.front.has(DUAL_CLEAVER) || a.sim_swapped_in_turn != 0 => return None,
        OrcReaverHookSlash if !a.mount.riding || a.front.reaver_steps < 2 => return None,
        WolfHowl if !a.mount.riding || !effects::is_wolf(a) => return None,
        EagleDive => {
            if !a.mount.riding
                || a.mount.breed != MountBreed::FrostEagle
                || !a.is_airborne()
                || !a.is_ranged()
                || a.flags & FL_IS_THROW == 0
                || a.ammo <= 0
                || a.disarm_turns > 0
            {
                return None;
            }
            let attack = AttackProfile::primary_of(a);
            ap = attack.ap_cost;
            fat = if attack.fat_is_final {
                attack.fat_cost
            } else {
                a.active_skill_fat_cost(attack.fat_cost)
            };
            range = (def.min.max(attack.min_r), def.max.min(attack.max_r));
        }
        _ => {}
    }
    if ap <= 0 || a.ap < ap || !a.can_afford_skill_fat(fat) {
        return None;
    }
    Some(Move {
        slot,
        id,
        ap,
        fat,
        min: range.0,
        max: range.1,
    })
}

fn rush_landing(
    b: &FlatBattleState,
    uid: usize,
    origin: i16,
    dest: i16,
    jump: bool,
) -> Option<i16> {
    rush_route(b, uid, origin, dest, jump, -1)
}

fn rush_route(
    b: &FlatBattleState,
    uid: usize,
    origin: i16,
    dest: i16,
    jump: bool,
    vacated: i16,
) -> Option<i16> {
    let d = b.map.tile_dist(origin, dest);
    if d == 1 {
        return Some(origin);
    }
    let a = &b.actors[uid];
    let leaving_zoc = vacated >= 0
        && b.occ_actor[vacated as usize] >= 0
        && b.map.tile_dist(origin, vacated) == 1
        && (b.map.levels[origin as usize] - b.map.levels[vacated as usize]).abs() <= 1
        && b.actors[b.occ_actor[vacated as usize] as usize].has_zoc_on_layer(a.is_airborne());
    if a.is_rooted()
        || zoc_count_at_layer(b, origin, a.side, a.is_airborne()) > i32::from(leaving_zoc)
    {
        return None;
    }
    let close = |x: i16, y: i16| {
        (i32::from(b.map.levels[x as usize]) - i32::from(b.map.levels[y as usize])).abs() <= 1
    };
    for i in 0..6 {
        let stop = b.map.neighbors[dest as usize][i];
        if !effects::open_except(b, stop, vacated)
            || !close(stop, dest)
            || b.map.tile_dist(stop, origin) != if jump { 2 } else { d - 1 }
        {
            continue;
        }
        if jump {
            if close(origin, stop) {
                return Some(stop);
            }
            continue;
        }
        let mut here = origin;
        for _ in 1..d {
            let next = b.map.neighbors[here as usize][(i + 3) % 6];
            if !effects::open_except(b, next, vacated) || !close(here, next) {
                break;
            }
            here = next;
        }
        if here == stop {
            return Some(stop);
        }
    }
    None
}

fn call_status(id: FrontSkill) -> usize {
    match id {
        SkaldSong => SONG,
        WolfHowl => HOWL,
        KhanWarcry => WARCRY,
        BloodRoar => BLOOD_ROAR,
        WyvernHowl => WYVERN_HOWL,
        ScarRoar => BOILING,
        ConquerorImperialEdict => EDICT,
        MarshalRally => RALLY,
        VizierDecree => DECREE,
        OrcShamanEreWeGo => ERE_WE_GO,
        _ => BOILING,
    }
}
fn friends(b: &FlatBattleState, a: usize, id: FrontSkill) -> Targets {
    let source = &b.actors[a];
    let radius = match id {
        ConquerorImperialEdict | VizierDecree => 4,
        SkaldSong | KhanWarcry | WolfHowl => 2,
        _ => 3,
    };
    let mut out = Targets::default();
    for k in 0..b.n_actors {
        let t = &b.actors[k];
        if !t.alive_on_map()
            || source.side != t.side
            || b.map.tile_dist(source.tile, t.tile) > radius
        {
            continue;
        }
        let ok = match id {
            SkaldSong | KhanWarcry => t.front.has(BARBARIAN) || a == k,
            ConquerorImperialEdict => t.front.has(SKEL_GUARD) && t.has_shield() && t.is_undead(),
            WolfHowl => effects::is_wolf(t),
            WyvernHowl => {
                t.front.has(WYVERN_OR_UNHOLD)
                    || (t.mount.riding && t.mount.family == MountFamily::Wyvern)
            }
            VizierDecree | MarshalRally => {
                k != a
                    && !t.is_undead()
                    && source.faction == t.faction
                    && t.front.has(if id == MarshalRally { NORTH } else { SOUTH })
            }
            _ => t.front.has(ORC),
        };
        if ok {
            out.add(k);
        }
    }
    out
}
fn hostile(b: &FlatBattleState, a: usize, t: usize) -> bool {
    let target = &b.actors[t];
    target.alive_on_map()
        && !target.non_combatant()
        && b.actors[a].side != target.side
        && b.tracks_foe(a, t)
        && b.can_pinpoint(a, b.actors[a].tile, t)
}
fn area(b: &FlatBattleState, uid: usize, tile: i16, mode: FrontMode, out: &mut Targets) {
    let a = &b.actors[uid];
    let here = a.tile;
    let forward = effects::direction(b, here, tile).unwrap_or(0);
    if mode == FrontMode::Line && b.map.tile_dist(here, tile) > 1 {
        if let Some(t) = out.main {
            out.add(t);
        }
        let mid = b.map.neighbors[here as usize][forward];
        if mid >= 0 {
            if let Ok(i) = usize::try_from(b.occ_actor[mid as usize]) {
                if hostile(b, uid, i) && !b.actors[i].is_airborne() {
                    out.add(i);
                }
            }
        }
        return;
    }
    let dirs: &[usize] = if mode == FrontMode::Pulse {
        &[0, 1, 2, 3, 4, 5]
    } else {
        &[5, 0, 1]
    };
    for &d in dirs {
        let near = b.map.neighbors[here as usize][(forward + d) % 6];
        if near < 0 || (b.map.levels[near as usize] - b.map.levels[here as usize]).abs() > 1 {
            continue;
        }
        if let Ok(i) = usize::try_from(b.occ_actor[near as usize]) {
            if hostile(b, uid, i) && !b.actors[i].is_airborne() {
                out.add(i);
            }
        }
    }
}
fn targets(b: &FlatBattleState, uid: usize, mv: Move, tile: i16, who: i16) -> Option<Targets> {
    let a = &b.actors[uid];
    let id = mv.id;
    let mode = id.data().mode;
    if tile < 0 || tile as usize >= b.map.n_tiles {
        return None;
    }
    let distance = b.map.tile_dist(a.tile, tile);
    let levels =
        (i32::from(b.map.levels[a.tile as usize]) - i32::from(b.map.levels[tile as usize])).abs();
    let mut out = Targets::default();
    if !(mv.min..=mv.max).contains(&distance) {
        return None;
    }
    if mode == FrontMode::Sabotage {
        let idx = b
            .field
            .goals
            .iter()
            .position(|o| o.tile == tile && o.hp > 0 && o.team != a.side)?;
        let kind = b.field.goals[idx].kind;
        let adjacent = distance == 1 && levels <= 1;
        let air = kind == ObjectiveKind::Totem && a.is_airborne() && distance <= 2;
        let ranged = matches!(kind, ObjectiveKind::Mushroom | ObjectiveKind::Totem)
            && distance >= 2
            && a.front.bow
            && a.ammo > 0
            && zoc_count_at_layer(b, a.tile, a.side, a.is_airborne()) == 0;
        if who != -1
            || !(adjacent || air || ranged)
            || !b.is_root_skill_tile_ok(uid, id as u8, tile)
        {
            return None;
        }
        out.object = Some(idx);
        return Some(out);
    }
    if mv.max == 0 {
        if tile != a.tile || who != -1 {
            return None;
        }
        match mode {
            FrontMode::Wake => return Some(out),
            FrontMode::Pulse => area(b, uid, tile, mode, &mut out),
            _ => out = friends(b, uid, id),
        }
        return (out.mask != 0).then_some(out);
    }
    let t = usize::try_from(who).ok().filter(|&k| k < b.n_actors)?;
    let other = &b.actors[t];
    if other.tile != tile
        || !other.alive_on_map()
        || !b.is_root_skill_target_ok(uid, Some(mv.slot), id as u8, t)
    {
        return None;
    }
    out.main = Some(t);
    if matches!(mode, FrontMode::Bless | FrontMode::Chant) {
        if a.side != other.side {
            return None;
        }
        if mode == FrontMode::Bless {
            if !other.front.has(SCAR) || other.hp <= 12 {
                return None;
            }
            out.add(t);
        } else {
            if levels > 4 {
                return None;
            }
            for k in 0..b.n_actors {
                let ally = &b.actors[k];
                if ally.alive_on_map()
                    && ally.side == a.side
                    && b.map.tile_dist(tile, ally.tile) <= 1
                {
                    out.add(k);
                }
            }
        }
        return Some(out);
    }
    if !hostile(b, uid, t) {
        return None;
    }
    match mode {
        FrontMode::Throw if !other.is_airborne() && can_aim(b, uid, a.tile, tile) => out.add(t),
        FrontMode::Rush if !other.is_airborne() && !a.is_airborne() => {
            out.landing = Some(rush_landing(b, uid, a.tile, tile, id == OrcScarPounce)?);
            out.add(t);
        }
        FrontMode::Gaze if levels <= 4 && can_aim(b, uid, a.tile, tile) => out.add(t),
        FrontMode::Crack if levels <= 4 => out.add(t),
        FrontMode::Spell => out.add(t),
        FrontMode::Hit
            if levels <= 1
                && a.same_layer(other)
                && !(id.data().damage[1] > 0 && other.is_airborne()) =>
        {
            out.add(t)
        }
        FrontMode::Arc | FrontMode::Line
            if levels <= 1 && !other.is_airborne() && !a.is_airborne() =>
        {
            area(b, uid, tile, mode, &mut out)
        }
        _ => return None,
    }
    (out.mask != 0).then_some(out)
}

fn profile(a: &FlatActor, mv: Move) -> AttackProfile {
    let id = mv.id;
    let def = id.data();
    if id == EagleDive {
        let mut p = AttackProfile::primary_of(a);
        p.front_id = id as u8;
        return p;
    }
    let hand = weapon(id);
    let blunt = !hand || matches!(id, OrcIronscarSlam | SkullCrush);
    let mut p = AttackProfile {
        front_id: id as u8,
        channel: a.elem.skills[mv.slot],
        ap_cost: mv.ap,
        fat_cost: mv.fat,
        fat_is_final: true,
        min_r: mv.min.max(1),
        max_r: mv.max.max(1),
        is_aoe: matches!(
            def.mode,
            FrontMode::Pulse | FrontMode::Arc | FrontMode::Line
        ),
        dmg_meta: SDMG_KNOWN
            | if hand { SDMG_IS_WEAPON } else { 0 }
            | if blunt { SDMG_BLUNT } else { SDMG_CUTTING },
        slot_wep_meta: if hand { a.slot_wep_meta[mv.slot] } else { 0 },
        dir_mult: if hand { a.dir_mult } else { def.direct },
        arm_mult: if hand { a.arm_mult } else { def.wear },
        dmg_mult: 1.,
        use_shield: true,
        ..Default::default()
    };
    if p.channel == ChannelRule::Physical {
        p.channel = ChannelRule::for_skill(def.id, "");
    }
    if def.mode == FrontMode::Rush {
        p.min_r = 1;
        p.max_r = 1;
    }
    match id {
        OrcShamanTotemGaze => {
            p.hit_bonus = 5;
            p.dist_pen = -2;
            p.is_ranged = true;
            p.bypasses_ghost_ward = true;
            p.arm_mult = 1.;
            p.dir_mult = 0.4;
        }
        MountMammothSweep if a.mount.mammoth_trait(MountState::WORN_TUSKS) => p.arm_mult *= 0.85,
        AncestorChop => p.arm_mult *= 1.20,
        OrcIronscarSlam => p.arm_mult *= 1.25,
        OrcScarPounce => p.hit_bonus = 8,
        OrcReaverHookSlash => p.dmg_mult = 1.15,
        OrcFlayerRend => {
            p.dmg_mult = 0.70;
            if a.front.main_direct > 0 {
                p.dir_mult = f32::from(a.front.main_direct) * 0.01;
            }
        }
        _ => {}
    }
    p
}

fn choose_guards(b: &FlatBattleState, uid: usize) -> Option<[i16; 2]> {
    let a = &b.actors[uid];
    if a.front.phase != 2 || a.front.wakes_left == 0 {
        return None;
    }
    let mut count = 0;
    let mut best = [(-1i32, -1i16); 2];
    for &tile in &b.field.guards {
        if b.map.tile_dist(tile, a.tile) > 3 {
            continue;
        }
        count += 1;
        if !effects::open(b, tile) {
            continue;
        }
        let adjacent = b.map.neighbors[tile as usize]
            .iter()
            .filter(|&&x| {
                x >= 0 && usize::try_from(b.occ_actor[x as usize]).is_ok_and(|t| hostile(b, uid, t))
            })
            .count();
        let score = 10 + 3 * adjacent as i32 - b.map.tile_dist(tile, a.tile);
        if score > best[0].0 {
            best[1] = best[0];
            best[0] = (score, tile);
        } else if score > best[1].0 && best[0].1 != tile {
            best[1] = (score, tile);
        }
    }
    if count < 2 {
        return None;
    }
    if b.field.seat_limit
        || b.n_actors + 2 > MAX_ACTORS
        || b.actors[..b.n_actors]
            .iter()
            .filter(|t| t.alive_on_map())
            .count()
            >= 54
    {
        return Some([-1, -1]);
    }
    (best[1].1 >= 0).then_some([best[0].1, best[1].1])
}
fn can_awaken(b: &FlatBattleState, uid: usize) -> bool {
    choose_guards(b, uid).is_some()
}

fn awaken(b: &mut FlatBattleState, uid: usize) -> bool {
    let Some(tiles) = choose_guards(b, uid) else {
        return false;
    };
    b.actors[uid].front.wakes_left -= 1;
    if tiles[0] < 0 {
        let a = &mut b.actors[uid];
        a.body_arm = (a.body_arm + 40).min(a.body_arm_max);
        a.head_arm = (a.head_arm + 40).min(a.head_arm_max);
        a.heal_hp_uc_aware(30);
        return true;
    }
    for (i, t) in tiles.into_iter().enumerate() {
        let k = b.n_actors;
        let source = &b.actors[uid];
        // An offline summon uses the captured non-champion guard profile.
        // Never copy the emperor's role, phase, skill locks or action points.
        let mut g = guard_profile(i);
        g.root_turn_started_guard = false;
        g.flags2 &= !FL2_LIVE_SKILLS;
        g.uid = k as u16;
        g.side = source.side;
        g.orig_side = g.side;
        g.faction = source.faction;
        g.tile = t;
        g.front.no_raise = true;
        g.ap = 0;
        g.is_turn_done = 1;
        g.turn_started = 2;
        g.flags2 |= FL2_PUBLIC_VIS_ROUND;
        b.consume_corpse(t as usize);
        b.occ_actor[t as usize] = k as i16;
        b.actors[k] = g;
        b.n_actors += 1;
    }
    b.refresh_dynamic_auras();
    true
}

fn cast_on_allies(b: &mut FlatBattleState, uid: usize, mv: Move, list: Targets) {
    let mut chosen = 0;
    let id = mv.id;
    let k = call_status(id);
    for j in list.indices() {
        let adjacent = b.map.tile_dist(b.actors[uid].tile, b.actors[j].tile) == 1;
        let t = &mut b.actors[j];
        match id {
            SkaldSong if !t.front.active(SONG) => t.fat = (t.fat - 6).max(0),
            KhanWarcry => {
                if uid == j {
                    t.front_buff(PRIORITY, 2);
                } else if chosen < 2 && adjacent && t.front.has(NORD_CHOSEN) {
                    t.front_buff(PRIORITY, 2);
                    chosen += 1;
                }
            }
            ConquerorImperialEdict => t.effects |= EFF_SHIELDWALL,
            OrcScarBloodboil => t.hp -= 12,
            _ => {}
        }
        t.front_buff(
            k,
            if matches!(id, SkaldSong | MarshalRally) {
                1
            } else {
                2
            },
        );
        if id == MarshalRally && t.morale != MORALE_IGNORE {
            check_morale_dir(b, j, 1, 15);
        }
    }
    if id == SkaldSong {
        b.actors[uid].front_buff(AXE_CHILL, u8::MAX);
    }
    if id == ScarRoar {
        b.actors[uid].front.crush_ready = true;
    }
}

fn sabotage(b: &mut FlatBattleState, uid: usize, idx: usize) {
    let goal = &b.field.goals[idx];
    let tile = goal.tile;
    let kind = goal.kind;
    let a = &b.actors[uid];
    let air = a.is_airborne();
    let side = a.side;
    let ranged = !air && b.map.tile_dist(a.tile, tile) > 1;
    let heavy = air || a.flags & FL_IS_2H != 0 && (a.front.has(CARRIES_AXE) || a.wep_is_axe != 0);
    if ranged {
        b.actors[uid].ammo -= 1;
    }
    if kind == ObjectiveKind::Totem {
        let a = &b.actors[uid];
        let mut amount = if a.pri_is_wep == 0 {
            24
        } else if b.expected_afterstate_mode {
            (a.dmg_min + a.dmg_max) / 2
        } else {
            b.rng.randint(a.dmg_min.into(), a.dmg_max.into()) as i16
        };
        if air {
            amount += 45;
        }
        for row in &a.elem.weapon.active {
            if row.col == FIRE as u8 {
                let raw = if b.expected_afterstate_mode {
                    (i32::from(row.lo) + i32::from(row.hi)) / 2
                } else {
                    b.rng.randint(row.lo.into(), row.hi.into())
                };
                amount += ((raw * 14 + 5) / 10) as i16;
            }
        }
        b.field.goals[idx].hp -= amount;
        if b.field.goals[idx].hp > 0 {
            return;
        }
        for i in 0..b.n_actors {
            let t = &b.actors[i];
            if t.side == side || !t.alive_on_map() || !t.front.greenskin {
                continue;
            }
            let stun = heavy && t.front.has(SHAMAN) && t.flags & FL_IMM_STUN == 0;
            check_morale_dir(b, i, -1, if heavy { -12 } else { -8 });
            if stun {
                b.stun(i, 1);
            }
        }
    } else if kind == ObjectiveKind::Mushroom && ranged {
        for i in 0..b.n_actors {
            let t = &b.actors[i];
            if t.alive_on_map()
                && t.front.tribe
                && b.map.tile_dist(t.tile, tile) <= 1
                && (if b.expected_afterstate_mode {
                    50
                } else {
                    b.rng.randint(1, 100)
                }) > i32::from(t.brav)
            {
                b.actors[i].front_buff(RED_EYE, 1);
                wild_swing(b, i);
            }
        }
    }
    effects::remove_objective(b, idx);
}

fn support(b: &mut FlatBattleState, uid: usize, mv: Move, list: Targets) -> bool {
    let d = mv.id.data();
    if d.mode == FrontMode::Wake && !can_awaken(b, uid) {
        return false;
    }
    b.skill_exec_seq = b.skill_exec_seq.wrapping_add(1).max(1);
    b.actors[uid].ap -= mv.ap;
    b.actors[uid].spend_skill_fat(mv.fat);
    b.actors[uid].used_skill = 1;
    on_actor_used_active_skill(b, uid, false);
    match d.mode {
        FrontMode::Call | FrontMode::Order | FrontMode::Bless | FrontMode::Chant => {
            cast_on_allies(b, uid, mv, list)
        }
        FrontMode::Wake => {
            awaken(b, uid);
        }
        FrontMode::Spell | FrontMode::Crack => {
            let t = list.main.unwrap();
            let crack = d.mode == FrontMode::Crack;
            let (lo, hi) = if crack { (28, 42) } else { (18, 28) };
            let raw = if b.expected_afterstate_mode {
                (lo + hi) / 2
            } else {
                b.rng.randint(lo, hi)
            };
            let amount = if crack {
                let mult = (1.2 - 0.007 * b.actor_effective_bravery(t)).clamp(0.5, 1.);
                (raw as f32 * mult).floor().max(10.)
            } else {
                raw as f32
            };
            if b.actors[uid].elem.enabled() || b.actors[t].elem.enabled() {
                elements::deal(
                    b,
                    Some(uid),
                    t,
                    NECRO,
                    amount,
                    ARMOR_SHARE[NECRO],
                    elements::Mode::Direct,
                    true,
                    true,
                    crack,
                    b.skill_exec_seq,
                );
            } else {
                apply_direct_hp_damage(b, uid, t, amount as i16);
            }
            if b.actors[t].alive_on_map() {
                if crack {
                    if b.actors[t].flags2 & FL2_IMM_DAZE == 0 {
                        b.daze(t, 1);
                    }
                    check_mental(b, t, -1, -10);
                } else {
                    effects::shard_wound(b, t);
                }
            }
        }
        FrontMode::Sabotage => sabotage(b, uid, list.object.unwrap()),
        _ => unreachable!(),
    }
    let attack = matches!(d.mode, FrontMode::Spell | FrontMode::Crack);
    on_non_free_skill_executed(
        b,
        uid,
        mv.ap,
        attack,
        attack,
        d.mode == FrontMode::Chant,
        false,
        false,
    );
    true
}

fn second_bolt(b: &FlatBattleState, uid: usize, t: usize, old: i16, range: i32) -> Option<usize> {
    let origin = b.actors[uid].tile;
    if b.actors[t].alive_on_map() {
        return (hostile(b, uid, t) && b.map.tile_dist(origin, b.actors[t].tile) <= range)
            .then_some(t);
    }
    let d = effects::direction(b, origin, old)?;
    let mut tile = old;
    for _ in 0..range {
        tile = b.map.neighbors[tile as usize][d];
        if tile < 0
            || b.map.tile_dist(origin, tile) > range
            || b.map.static_blocked[tile as usize] != 0
        {
            break;
        }
        if let Ok(j) = usize::try_from(b.occ_actor[tile as usize]) {
            return hostile(b, uid, j).then_some(j);
        }
    }
    None
}

fn run_attack(b: &mut FlatBattleState, uid: usize, mv: Move, list: Targets) -> bool {
    let mut p = profile(&b.actors[uid], mv);
    let mut order = [usize::MAX; 6];
    let mut count = 0;
    let here = b.actors[uid].tile;
    let mode = mv.id.data().mode;
    if matches!(mode, FrontMode::Arc | FrontMode::Pulse)
        || mode == FrontMode::Line
            && list
                .main
                .is_some_and(|j| b.map.tile_dist(here, b.actors[j].tile) <= 1)
    {
        let d = list
            .main
            .and_then(|t| effects::direction(b, here, b.actors[t].tile))
            .unwrap_or(0);
        let indices: &[usize] = if mode == FrontMode::Pulse {
            &[0, 1, 2, 3, 4, 5]
        } else {
            &[5, 0, 1]
        };
        for &turn in indices {
            let tile = b.map.neighbors[here as usize][(d + turn) % 6];
            if tile < 0 {
                continue;
            }
            if let Ok(i) = usize::try_from(b.occ_actor[tile as usize]) {
                if list.mask & (1 << i) != 0 {
                    order[count] = i;
                    count += 1;
                }
            }
        }
    } else {
        if let Some(t) = list.main {
            order[0] = t;
            count = 1;
        }
        for j in list.indices().filter(|&j| Some(j) != list.main) {
            order[count] = j;
            count += 1;
        }
    }
    if count == 0 {
        return false;
    }
    if let Some(tile) = list.landing.filter(|&x| x != here) {
        effects::rush(b, uid, tile);
    }
    let mut paid = false;
    for &t in &order[..count] {
        if !b.actors[uid].alive_on_map() || !b.actors[t].alive_on_map() {
            continue;
        }
        let old = b.actors[t].tile;
        let (done, _) = execute_attack_report_hit(b, uid, t, &p);
        if !done {
            continue;
        }
        if !paid && mv.id == MountMammothSweep {
            b.actors[uid].mount.add_fat(18);
        }
        paid = true;
        p.ap_cost = 0;
        p.fat_cost = 0;
        p.later_hit = true;
        if !b.actors[uid].alive_on_map() {
            break;
        }
        if mv.id == OrcFlayerRend
            && b.actors[uid].front.has(DUAL_CLEAVER)
            && b.actors[uid].disarm_turns == 0
            && b.actors[t].alive_on_map()
            && b.map.tile_dist(b.actors[uid].tile, b.actors[t].tile) == 1
        {
            p.slot_wep_meta |= SWEP_OFFHAND_ITEM;
            let f = &b.actors[uid].front;
            if f.off_wear > 0 {
                p.arm_mult *= f32::from(f.off_wear) * 0.01;
                p.dir_mult = f32::from(f.off_direct) * 0.01;
                p.hit_bonus += i32::from(f.off_delta[4]);
            }
            if b.actors[t].bleed_stacks > 0 || b.actors[t].body_arm <= 0 {
                p.dir_mult += 0.2;
            }
            execute_attack_report_hit(b, uid, t, &p);
        }
        if mv.id == OrcShamanTotemGaze {
            if let Some(t2) = second_bolt(b, uid, t, old, mv.max) {
                execute_attack_report_hit(b, uid, t2, &p);
            }
        }
    }
    paid
}

pub(super) fn execute(b: &mut FlatBattleState, uid: usize, c: &CandidateAction) -> bool {
    let Ok(slot) = usize::try_from(c.slot_idx) else {
        return false;
    };
    let Some(mv) = able(b, uid, slot) else {
        return false;
    };
    let Some(list) = targets(b, uid, mv, c.dest_tile, c.target_uid) else {
        return false;
    };
    let def = mv.id.data();
    let done = match def.mode {
        FrontMode::Call
        | FrontMode::Order
        | FrontMode::Bless
        | FrontMode::Chant
        | FrontMode::Spell
        | FrontMode::Crack
        | FrontMode::Wake
        | FrontMode::Sabotage => support(b, uid, mv, list),
        _ => run_attack(b, uid, mv, list),
    };
    if done {
        b.actors[uid].front.locked[slot] = def.cooldown;
        b.refresh_dynamic_auras();
    }
    done
}

fn score(b: &FlatBattleState, uid: usize, mv: Move, list: Targets) -> i16 {
    let id = mv.id;
    let a = &b.actors[uid];
    let mode = id.data().mode;
    if mode == FrontMode::Wake {
        if choose_guards(b, uid) == Some([-1, -1]) {
            return if a.hp < a.hp_max || a.body_arm < a.body_arm_max || a.head_arm < a.head_arm_max
            {
                108
            } else {
                15
            };
        }
        return 119;
    }
    if let Some(i) = list.object {
        return match b.field.goals[i].kind {
            ObjectiveKind::Totem => {
                if b.field.goals[i].hp <= a.dmg_min {
                    109
                } else {
                    78
                }
            }
            ObjectiveKind::Mushroom => 86,
            _ => 63,
        };
    }
    match mode {
        FrontMode::Call | FrontMode::Order => {
            return decision::rank(decision::call(b, uid, mv, list))
        }
        FrontMode::Bless => return decision::rank(decision::bless(b, uid, list.main.unwrap())),
        FrontMode::Chant => return decision::rank(decision::chant(b, uid, list)),
        FrontMode::Crack | FrontMode::Gaze => {
            return decision::rank(decision::shaman(b, uid, mv, list.main.unwrap()))
        }
        _ => {}
    }
    let mut result = 0.;
    let p = profile(a, mv);
    for t in list.indices() {
        let enemy = &b.actors[t];
        let ready =
            enemy.is_turn_done == 0 && !enemy.is_stunned() && enemy.morale != MORALE_FLEEING;
        let exposed = enemy.is_stunned() || enemy.stagger_turns > 0;
        let (hp, wear, extra, hit) = match mode {
            FrontMode::Spell | FrontMode::Crack => {
                let (hp,wear)=exposure::spell_damage(b,uid,t,mode==FrontMode::Crack);
                if hp<=0.0 && wear<=0.0 && enemy.elem.immune & (1 << NECRO) != 0 {continue;}
                (hp,wear,if mode==FrontMode::Crack {9.0} else {7.0},1.0)
            }
            _ => {
                let (loss, wear, extra) = scored_damage(b, uid, t, &p);
                let chance = calc_hitchance(b, uid, t, &p) as f32 * 0.01;
                let n = if matches!(id, OrcFlayerRend | OrcShamanTotemGaze) {
                    2.
                } else {
                    1.
                };
                (loss * n, wear * n, extra, chance)
            }
        };
        let effect = match id {
            MammothWildCharge => {
                combat::mammoth::line(b, uid, t, list.landing.unwrap_or(a.tile), true).bonus(b, uid)
                    * 20.
            }
            RockUnholdShoulderRam => {
                if enemy.flags & FL_IMM_STUN == 0 && !enemy.is_stunned() {
                    24.
                } else {
                    11.
                }
            }
            MountMammothSweep | MammothWildSweep if enemy.has_shield() => {
                if enemy.sh_cond <= 25 {
                    22.
                } else {
                    11.
                }
            }
            MammothStomp | RockUnholdQuake | OrcScarPounce | OrcIronscarSlam if !exposed => 12.,
            BogUnholdMireSlam if !enemy.front.has(BOG) && !enemy.front.thick_mud => 12.,
            RockUnholdSmash => 7.,
            _ => 0.,
        };
        let kill = ((hp / enemy.hp.max(1) as f32 - 0.72) * 1.85).clamp(0., 1.)
            * if ready { 70. } else { 50. };
        let pressure = if ready { 12. } else { 0. }
            + if enemy.is_ranged() || enemy.flags & FL_HVT_CASTER != 0 {
                16.
            } else {
                0.
            }
            + if enemy.mount.riding { 7. } else { 0. };
        result += hit
            * (hp.min(enemy.hp as f32)
                + wear.min((enemy.head_arm + enemy.body_arm) as f32) * 0.35
                + extra
                + effect
                + pressure
                + kill)
            * if enemy.morale == MORALE_FLEEING {
                0.38
            } else {
                1.
            };
    }
    let count = list.mask.count_ones();
    let left = a.ap - mv.ap;
    let fatigue = a.fat_max - a.fat;
    if let Some(tile) = list.landing.filter(|&t| t != a.tile) {
        let mut cost = 0.;
        for &t in &b.map.neighbors[tile as usize] {
            if t < 0 || b.occ_actor[t as usize] < 0 {
                continue;
            }
            let f = &b.actors[b.occ_actor[t as usize] as usize];
            if f.side != a.side
                && f.alive_on_map()
                && !f.is_airborne()
                && f.effects & EFF_SPEARWALL != 0
            {
                cost = 180.;
                break;
            }
        }
        if b.fire_tile_turns[tile as usize] > 0 && a.effects2 & EFF2_IMM_FIRE == 0 {
            cost += 180.;
        }
        let threats = decision::hostile_count(b, uid, tile).saturating_sub(1);
        result += 24.0 - cost - threats as f32 * if a.hp_pct() < 0.55 { 37. } else { 16. };
    }
    result += match id {
        MammothStomp
            if count >= 2
                && left >= 4
                && fatigue >= 40
                && a.find_skill_slot_idx(MammothWildSweep as u8)
                    .is_some_and(|s| able(b, uid, s).is_some()) =>
        {
            45.
        }
        RockUnholdSmash if left >= 4 && fatigue >= 32 => 24.,
        RockUnholdShoulderRam if list.landing == Some(a.tile) => -19.,
        RockUnholdQuake if count < 2 && a.ap >= 8 => -26.,
        OrcScarBoneShard if left >= 4 && fatigue >= 34 => 13.,
        _ => 0.,
    };
    (62. + result * 0.55 + (count.saturating_sub(1) * 6) as f32).clamp(1., 122.) as i16
}

fn each(b: &FlatBattleState, uid: usize, mut visit: impl FnMut(CandidateAction)) {
    let a = &b.actors[uid];
    if !a.front.has_actions {
        return;
    }
    for slot in 0..a.n_skill_slots as usize {
        let Some(mv) = able(b, uid, slot) else {
            continue;
        };
        let mut emit = |who: i16, tile: i16| {
            if let Some(list) = targets(b, uid, mv, tile, who) {
                let key = score(b, uid, mv, list);
                visit(CandidateAction::with_slot(
                    FRONTIER_KIND,
                    slot as i8,
                    tile,
                    who,
                    key,
                ));
            }
        };
        if mv.id == Sabotage {
            for ob in &b.field.goals {
                emit(-1, ob.tile);
            }
        } else if mv.max == 0 {
            emit(-1, a.tile);
        } else {
            for j in 0..b.n_actors {
                emit(j as i16, b.actors[j].tile);
            }
        }
    }
}
pub(super) fn candidates(b: &FlatBattleState, uid: usize, out: &mut Vec<CandidateAction>) {
    each(b, uid, |c| out.push(c));
}
pub(super) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if !a.front.has_actions || !a.alive_on_map() {
        return None;
    }
    let mut selected = None;
    each(b, uid, |c| {
        if selected.is_none_or(|prior: CandidateAction| prior.prio_q < c.prio_q) {
            selected = Some(c);
        }
    });
    let c = selected?;
    if c.prio_q < 73 || decision::defer(b, uid, &c) {
        return None;
    }
    #[cfg(feature = "decision-trace")]
    super::observation::mark(
        b,
        uid,
        usize::try_from(c.slot_idx).ok(),
        "",
        c.target_uid,
        c.dest_tile,
    );
    super::regime::record_regime_probe(c);
    execute(b, uid, &c).then_some(1)
}

fn guard_profile(index: usize) -> FlatActor {
    use std::sync::OnceLock;
    static CAPTURE: OnceLock<[FlatActor; 2]> = OnceLock::new();
    CAPTURE.get_or_init(|| {
        let (board, _) = parse_live_public_json(include_str!("../state/front_guards.json"), 63)
            .expect("validated imperial guard capture");
        [board.actors[0], board.actors[1]]
    })[index]
}

// Keep the existing model dimensions; only assign established action classes.
pub(crate) fn feature_id(a: &FlatActor, c: &CandidateAction) -> Option<FrontSkill> {
    if c.kind != FRONTIER_KIND || c.slot_idx < 0 || c.slot_idx >= a.n_skill_slots as i8 {
        return None;
    }
    FrontSkill::from_ssid(a.skill_slots[c.slot_idx as usize].ssid)
}
pub(crate) fn feature_bucket(a: &FlatActor, c: &CandidateAction) -> usize {
    match feature_id(a, c).map(|s| s.data().mode) {
        Some(FrontMode::Call | FrontMode::Order) => 3,
        Some(FrontMode::Bless | FrontMode::Chant | FrontMode::Wake | FrontMode::Sabotage) => 5,
        _ => 7,
    }
}
pub(crate) fn feature_profile(a: &FlatActor, c: &CandidateAction) -> Option<AttackProfile> {
    let id = feature_id(a, c)?;
    let d = id.data();
    if matches!(
        d.mode,
        FrontMode::Call
            | FrontMode::Order
            | FrontMode::Bless
            | FrontMode::Chant
            | FrontMode::Wake
            | FrontMode::Sabotage
            | FrontMode::Spell
            | FrontMode::Crack
    ) {
        return None;
    }
    let slot = c.slot_idx as usize;
    let (ap, fat) = a.slot_ap_fat_by_idx(slot);
    let mut p = profile(
        a,
        Move {
            id,
            slot,
            ap,
            fat,
            min: d.min,
            max: d.max,
        },
    );
    if d.mode == FrontMode::Rush {
        p.max_r = d.max;
    }
    Some(p)
}
pub(crate) fn projected_landing(
    b: &FlatBattleState,
    uid: usize,
    c: &CandidateAction,
) -> Option<i16> {
    let a = &b.actors[uid];
    let id = feature_id(a, c)?;
    if id.data().mode != FrontMode::Rush || c.dest_tile < 0 || c.dest_tile as usize >= b.map.n_tiles
    {
        return None;
    }
    rush_landing(b, uid, a.tile, c.dest_tile, id == OrcScarPounce)
}

fn wild_swing(b: &mut FlatBattleState, i: usize) {
    let a = &b.actors[i];
    if a.is_airborne() || a.pri_is_wep == 0 || a.is_ranged() || a.disarm_turns > 0 {
        return;
    }
    let mut p = AttackProfile::primary_of(a);
    let mut pool = [0usize; 6];
    let mut n = 0;
    for &tile in &b.map.neighbors[a.tile as usize] {
        if tile < 0 {
            continue;
        }
        let Ok(t) = usize::try_from(b.occ_actor[tile as usize]) else {
            continue;
        };
        if b.actors[t].alive_on_map() && !b.actors[t].is_airborne() {
            pool[n] = t;
            n += 1;
        }
    }
    if n == 0 {
        return;
    }
    let k = if b.expected_afterstate_mode {
        0
    } else {
        b.rng.randint(0, n as i32 - 1) as usize
    };
    p.is_free_counter = true;
    p.ap_cost = 0;
    p.fat_cost = 0;
    p.fat_is_final = true;
    execute_attack(b, i, pool[k], &p);
}

/// Predict a legal enemy rush before the mentor places a blocker.
pub(super) fn rush_at(b: &FlatBattleState, uid: usize, foe: usize) -> Option<i16> {
    let a = &b.actors[uid];
    if !a.front.has_actions || a.is_turn_done != 0 || b.actors[foe].is_airborne() {
        return None;
    }
    [MammothWildCharge, RockUnholdShoulderRam, OrcScarPounce].into_iter().find_map(|id| {
        let mv = able(b, uid, a.find_skill_slot_idx(id as u8)?)?;
        targets(b, uid, mv, b.actors[foe].tile, foe as i16)?.landing
    })
}
