//! A read-only projection for both movement scoring paths. Store only skills that
//! can be paid now. Multiple options of one opponent are alternatives, not a combo.
use super::*;

pub(super) fn spell_damage(b: &FlatBattleState, uid: usize, t: usize, crack: bool) -> (f32, f32) {
    let raw = if crack {
        (35.0 * (1.2 - 0.007 * b.actor_effective_bravery(t)).clamp(0.5, 1.0))
            .floor()
            .max(10.0)
    } else {
        23.0
    };
    if !b.actors[uid].elem.enabled() && !b.actors[t].elem.enabled() {
        return (raw, 0.0);
    }
    let (loss, wear, _) =
        elements::forecast_element(b, uid, t, NECRO, raw, ARMOR_SHARE[NECRO], true);
    (loss, wear)
}

#[inline]
pub(crate) fn harmful_ground(b: &FlatBattleState, a: &FlatActor, tile: i16) -> bool {
    if tile < 0 || tile as usize >= b.map.n_tiles || a.is_airborne() {
        return false;
    }
    if b.fire_tile_turns[tile as usize] > 0
        && a.effects2 & EFF2_IMM_FIRE == 0
        && a.elem.immune & (1 << FIRE) == 0
    {
        return true;
    }
    !b.miasma.is_empty()
        && !a.is_undead()
        && a.perks2 & PERK2_IMM_POISON == 0
        && a.miasma_mult > 0.0
        && a.elem.immune & (1 << NECRO) == 0
        && b.miasma
            .iter()
            .any(|&(t, n, exempt)| t == tile && n > 0 && exempt != i16::from(a.faction))
}

struct Exposure {
    source: usize,
    skill: FrontSkill,
    min: i32,
    max: i32,
    value: f32,
}
#[derive(Default)]
pub(crate) struct LandingRisk(Vec<Exposure>);

impl LandingRisk {
    pub(crate) fn new(b: &FlatBattleState, uid: usize, foes: &[usize]) -> Self {
        let mut out = Self::default();
        if !b.field.active {
            return out;
        }
        let a = &b.actors[uid];
        for &fi in foes {
            let f = &b.actors[fi];
            if !f.front.has_actions
                || f.is_turn_done != 0
                || f.side == a.side
                || !f.alive_on_map()
                || f.is_swallowed()
                || !b.tracks_foe(uid, fi)
            {
                continue;
            }
            let dist = b.map.tile_dist(f.tile, a.tile);
            for si in 0..usize::from(f.n_skill_slots).min(MAX_SKILL_SLOTS) {
                let Some(mv) = able(b, fi, si) else {
                    continue;
                };
                let id = mv.id;
                let mode = id.data().mode;
                let (min, max) = match mode {
                    FrontMode::Pulse if !a.is_airborne() && !f.is_airborne() => (1, 1),
                    FrontMode::Arc | FrontMode::Line | FrontMode::Rush
                        if !a.is_airborne() && !f.is_airborne() =>
                    {
                        (mv.min, mv.max)
                    }
                    FrontMode::Gaze | FrontMode::Spell | FrontMode::Crack => (mv.min, mv.max),
                    FrontMode::Hit
                        if a.same_layer(f) && (!a.is_airborne() || id.data().damage[1] == 0) =>
                    {
                        (mv.min, mv.max)
                    }
                    _ => continue,
                };
                if dist > max + i32::from(a.ap) + 2 {
                    continue;
                }
                let (loss, wear, extra) = if matches!(mode, FrontMode::Spell | FrontMode::Crack) {
                    let (hp, wear) = spell_damage(b, fi, uid, mode == FrontMode::Crack);
                    (hp, wear, 0.0)
                } else {
                    scored_damage(b, fi, uid, &profile(f, mv))
                };
                let vulnerable = !a.is_stunned() && a.stagger_turns == 0;
                let control = match id {
                    RockUnholdShoulderRam if vulnerable && a.flags & FL_IMM_STUN == 0 => 20.0,
                    MammothWildCharge | OrcScarPounce | RockUnholdQuake | MammothStomp
                    | OrcIronscarSlam
                        if vulnerable =>
                    {
                        12.0
                    }
                    BogUnholdMireSlam if !a.front.has(BOG) && !a.front.thick_mud => 12.0,
                    _ => 0.0,
                };
                // Track the immediate kill separately from bonus value that arrives later.
                let lethal = if loss >= f32::from(a.hp) { 36.0 } else { 0.0 };
                let value = (loss * 0.32 + wear * 0.06 + extra.max(0.0) * 0.12 + control + lethal)
                    .min(65.0);
                if value > 0.0 {
                    out.0.push(Exposure {
                        source: fi,
                        skill: id,
                        min,
                        max,
                        value,
                    });
                }
            }
        }
        out
    }

    pub(crate) fn penalty(&self, b: &FlatBattleState, uid: usize, tile: i16, ground: f32) -> f32 {
        let a = &b.actors[uid];
        let mut terrain = if ground > 0.0 && harmful_ground(b, a, tile) {
            ground
        } else {
            0.0
        };
        if !a.is_airborne() && !a.front.has(BOG) && b.field.muddy(tile, b.round) {
            terrain += 12.0;
        }
        if self.0.is_empty() {
            return terrain;
        }
        let mut total = 0.0;
        let mut source = usize::MAX;
        let mut largest = 0.0_f32;
        let mut d = 0;
        let mut dz = 0;
        for x in &self.0 {
            let f = &b.actors[x.source];
            if x.source != source {
                total += largest;
                largest = 0.0;
                source = x.source;
                d = b.map.tile_dist(f.tile, tile);
                dz = (b.map.levels[f.tile as usize] - b.map.levels[tile as usize]).abs();
            }
            if d < x.min || d > x.max {
                continue;
            }
            let mode = x.skill.data().mode;
            let ok = match mode {
                FrontMode::Spell => true,
                FrontMode::Crack => dz <= 4,
                FrontMode::Gaze => dz <= 4 && can_aim(b, source, f.tile, tile),
                FrontMode::Rush => {
                    rush_route(b, source, f.tile, tile, x.skill == OrcScarPounce, a.tile).is_some()
                }
                _ => dz <= 1,
            };
            if !ok {
                continue;
            }
            let grouped = matches!(mode, FrontMode::Arc | FrontMode::Line | FrontMode::Pulse)
                && in_group(b, uid, source, tile, mode);
            largest = largest.max(x.value + if grouped { 18.0 } else { 0.0 });
        }
        terrain + (total + largest).min(85.0)
    }
}

fn in_group(b: &FlatBattleState, uid: usize, source: usize, tile: i16, mode: FrontMode) -> bool {
    let origin = b.actors[source].tile;
    let ally = |t: i16| {
        if t < 0 || t == tile {
            return false;
        }
        let Ok(i) = usize::try_from(b.occ_actor[t as usize]) else {
            return false;
        };
        i != uid
            && b.actors[i].alive_on_map()
            && !b.actors[i].is_airborne()
            && b.actors[i].side == b.actors[uid].side
            && !b.actors[i].non_combatant()
    };
    let around = &b.map.neighbors[origin as usize];
    if mode == FrontMode::Line && b.map.tile_dist(origin, tile) > 1 {
        return effects::direction(b, origin, tile).is_some_and(|dir| ally(around[dir]));
    }
    let forward = effects::direction(b, origin, tile).unwrap_or(0);
    let dirs: &[usize] = if mode == FrontMode::Pulse {
        &[0, 1, 2, 3, 4, 5]
    } else {
        &[5, 1]
    };
    dirs.iter().any(|&k| {
        let n = around[(forward + k) % 6];
        ally(n) && (b.map.levels[n as usize] - b.map.levels[origin as usize]).abs() <= 1
    })
}

/// One cache per movement decision. A spell already covering the origin must
/// not suppress every move. Value leaving its reach, but never waive fire damage.
pub(crate) struct MovementRisk<'a> {
    uid: usize,
    foes: &'a [usize],
    prepared: std::cell::OnceCell<(LandingRisk, f32)>,
}

impl<'a> MovementRisk<'a> {
    pub(crate) fn new(uid: usize, foes: &'a [usize]) -> Self {
        Self {
            uid,
            foes,
            prepared: Default::default(),
        }
    }

    #[inline]
    pub(crate) fn cost(&self, b: &FlatBattleState, tile: i16, ground: f32) -> f32 {
        let a = &b.actors[self.uid];
        let hazard = if harmful_ground(b, a, tile) {
            ground
        } else {
            0.0
        };
        if !b.field.active {
            return hazard;
        }
        let (risk, here) = self.prepared.get_or_init(|| {
            let current = LandingRisk::new(b, self.uid, self.foes);
            let here = current.penalty(b, self.uid, a.tile, 0.0);
            (current, here)
        });
        let lower = if hazard > 0.0 { 0.0 } else { -18.0 };
        hazard + (risk.penalty(b, self.uid, tile, 0.0) - here).max(lower)
    }
}
