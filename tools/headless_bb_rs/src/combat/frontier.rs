//! Frontier Hub combat hooks. Use deltas: public snapshots already contain
//! all currently active modifiers, including the ones on an actor's tile.
use super::AttackProfile;
use crate::state::{frontier::*, *};

impl FlatActor {
    pub(crate) fn change_front(&mut self, update: impl FnOnce(&mut FrontUnit)) {
        let before = self.front.modifiers();
        let pushed = self.front.immune_to_push();
        let totem = self.front.totem_aura;
        update(&mut self.front);
        let after = self.front.modifiers();
        let skill = (after.melee - before.melee, after.ranged - before.ranged);
        if skill != (0, 0) {
            self.add_flat_skill(skill.0, skill.1);
        }
        if before.defense != after.defense {
            self.add_flat_defense(after.defense - before.defense, 0);
        }
        self.brav += after.resolve - before.resolve;
        if before.initiative != after.initiative {
            self.add_init_base(after.initiative - before.initiative);
        }
        self.melee_mult *= after.strike / before.strike;
        if self.elem.enabled() {
            self.elem.raw[PHYSICAL] += after.physical - before.physical;
            if self.front.totem_aura != totem {
                let delta = if totem { -10 } else { 10 };
                for r in &mut self.elem.raw[MAGIC..] {
                    *r += delta;
                }
            }
        }
        if pushed != self.front.immune_to_push() {
            if pushed {
                self.flags &= !FL_IMM_KB;
            } else {
                self.flags |= FL_IMM_KB;
            }
        }
    }

    pub(crate) fn front_buff(&mut self, k: usize, turns: u8) {
        self.change_front(|f| {
            if !f.active(k) {
                f.fresh |= 1 << k;
            }
            f.duration[k] = turns;
            f.spent &= !(1 << k);
        });
    }

    pub(crate) fn front_round(&mut self) {
        if !self.front.has_actions && self.front.duration[..RALLY].iter().all(|&x| x == 0) {
            return;
        }
        self.change_front(|f| {
            f.fresh = 0;
            for turns in &mut f.duration[..RALLY] {
                if *turns != u8::MAX {
                    *turns = turns.saturating_sub(1);
                }
            }
            f.pain_uses = u8::from(f.active(PAIN));
            for v in &mut f.locked {
                *v = v.saturating_sub(1);
            }
        });
    }

    pub(crate) fn front_turn_end(&mut self) {
        if self.front.duration[RALLY..].iter().any(|&x| x != 0) {
            self.change_front(|f| {
                for t in &mut f.duration[RALLY..] {
                    *t = t.saturating_sub(1);
                }
            });
        }
    }
    pub(crate) fn gain_ire(&mut self) {
        if self.front.has(IRONSCAR) && self.front.ire < 4 {
            self.change_front(|f| f.ire += 1);
        }
    }
    pub(crate) fn front_armor_mult(&self, t: &FlatActor, p: &AttackProfile) -> f32 {
        let exposed = !p.is_ranged && (t.is_stunned() || t.stagger_turns > 0);
        let mut m = 1.0;
        if exposed && self.front.has(BLOODFANG) {
            m *= 1.25;
        }
        if exposed && self.front.has(TRIBE_INFANTRY) {
            m *= 1.2;
        }
        // The live weapon already includes a current edict or blood roar.
        if self.front.active(BLOOD_ROAR) {
            m *= 1.20;
        }
        if self.front.active(EDICT) {
            m *= 1.15;
        }
        m / self.front.root_armor()
    }
}

pub(crate) fn front_hit_bonus(b: &FlatBattleState, uid: usize, target: usize) -> i32 {
    let a = &b.actors[uid];
    if !a.front.has(FLAYER | TRIBE_INFANTRY | PACK) {
        return 0;
    }
    let t = &b.actors[target];
    let mut n = 0;
    if a.front.has(FLAYER) && (t.bleed_stacks > 0 || t.body_arm == 0) {
        n += 8;
    }
    if a.front.has(TRIBE_INFANTRY) && (t.stagger_turns > 0 || t.is_stunned()) {
        n += 10;
    }
    if a.front.has(PACK)
        && b.map.tile_dist(a.tile, t.tile) == 1
        && b.map.neighbors[t.tile as usize].iter().any(|&nb| {
            if nb < 0 {
                return false;
            }
            let Ok(other) = usize::try_from(b.occ_actor[nb as usize]) else {
                return false;
            };
            let p = &b.actors[other];
            other != uid
                && p.side == a.side
                && p.alive_on_map()
                && (p.front.has(PACK) || is_wolf(p))
        })
    {
        n += 5;
    }
    n
}
pub(crate) fn is_wolf(a: &FlatActor) -> bool {
    if a.mount.riding {
        a.mount.breed == MountBreed::TamedDirewolf
    } else {
        a.front.has(WOLF)
    }
}
fn near(b: &FlatBattleState, uid: usize, role: u32, range: i32) -> bool {
    let a = &b.actors[uid];
    b.actors[..b.n_actors].iter().any(|n| {
        n.front.has(role)
            && n.alive_on_map()
            && n.side == a.side
            && n.tile != a.tile
            && b.map.tile_dist(n.tile, a.tile) <= range
    })
}

pub(crate) fn refresh(b: &mut FlatBattleState) {
    if !b.field.active {
        return;
    }
    for i in 0..b.n_actors {
        let a = &b.actors[i];
        if !a.alive_on_map() {
            continue;
        }
        let f = &a.front;
        let imperium =
            f.has(UNDEAD_LEGION) && !(f.active(SHAKEN) && b.round <= 1) && near(b, i, EMPEROR, 4);
        let totem = f.greenskin
            && b.field.goals.iter().any(|o| {
                o.kind == ObjectiveKind::Totem
                    && o.team == a.side
                    && o.hp > 0
                    && b.map.tile_dist(a.tile, o.tile) <= 4
            });
        let mud = !a.is_airborne() && !f.has(BOG) && b.field.muddy(a.tile, b.round);
        let fury = f.has(SCAR_LORD) && a.hp * 2 < a.hp_max;
        if (imperium, totem, mud, fury)
            != (f.emperor_aura, f.totem_aura, f.thick_mud, f.low_hp_fury)
        {
            b.actors[i].change_front(|f| {
                f.emperor_aura = imperium;
                f.totem_aura = totem;
                f.thick_mud = mud;
                f.low_hp_fury = fury;
            });
        }
    }
}

pub(crate) fn wounded(b: &mut FlatBattleState, attacker: Option<usize>, t: usize, hp: i32) {
    let victim = &b.actors[t];
    if !victim.alive_on_map()
        || victim.hp <= 0
        || !victim
            .front
            .has(IRONSCAR | SCAR | SCAR_LORD | BOG | EMPEROR)
    {
        return;
    }
    let round = b.round;
    if hp >= 25 {
        b.actors[t].gain_ire();
    }
    if let Some(a) = attacker.filter(|&u| u != t && u < b.n_actors) {
        if hp > 0 && b.actors[t].front.has(SCAR) && b.actors[t].front.pain_round != round {
            b.actors[t].change_front(|f| {
                f.pain_round = round;
                f.pain_uses = if f.active(PAIN) && !f.first(PAIN) {
                    2
                } else {
                    1
                };
                f.duration[PAIN] = 2;
                f.fresh |= 1 << PAIN;
            });
            if near(b, t, CHANTER, 3) {
                b.actors[t].fat = (b.actors[t].fat - 6).max(0);
            }
        }
        if b.actors[t].front.has(BOG)
            && b.actors[a].alive_on_map()
            && b.map.tile_dist(b.actors[t].tile, b.actors[a].tile) == 1
            && !b.expected_afterstate_mode
            && b.rng.randint(1, 100) <= 35
        {
            b.actors[a].front_buff(MUD_HIT, 1);
        }
    }
    if b.actors[t].front.has(SCAR_LORD)
        && b.actors[t].hp * 2 < b.actors[t].hp_max
        && !b.actors[t].front.low_hp_fury
    {
        b.actors[t].change_front(|f| f.low_hp_fury = true);
    }
    if b.actors[t].front.has(EMPEROR) {
        check_emperor(b, t);
    }
}

pub(crate) fn start(b: &mut FlatBattleState, i: usize) {
    if !b.field.active || !b.actors[i].alive_on_map() {
        return;
    }
    if b.actors[i].front.has(EMPEROR) {
        check_emperor(b, i);
    }
    let a = &mut b.actors[i];
    a.front.reaver_steps = 0;
    if a.front.has(MIREFANG) && a.is_airborne() {
        a.fat = (a.fat - 6).max(0);
    }
    if a.front.has(ROCK | BOG) && a.front.recovered != b.round {
        a.front.recovered = b.round;
        let rock = a.front.has(ROCK);
        let acid = a.elem.count(ACID) > 0;
        let burn = a.elem.count(FIRE) > 0;
        let mut heal = a.hp_max / if rock { 20 } else { 10 };
        if rock && acid && !burn {
            heal /= 2;
        }
        a.heal_hp_uc_aware(heal);
        if rock {
            let n = if acid || burn { 7 } else { 15 };
            a.head_arm = (a.head_arm + n).min(a.head_arm_max);
            a.body_arm = (a.body_arm + n).min(a.body_arm_max);
        }
    }
    drink(b, i);
}

pub(crate) fn open(b: &FlatBattleState, t: i16) -> bool {
    open_except(b, t, -1)
}

pub(crate) fn open_except(b: &FlatBattleState, t: i16, vacated: i16) -> bool {
    t >= 0
        && (t as usize) < b.map.n_tiles
        && (t == vacated || b.occ_actor[t as usize] < 0)
        && b.map.static_blocked[t as usize] == 0
        && !matches!(super::terrain_type(b, t), Some(0 | 9))
        && !b
            .field
            .terrain
            .as_ref()
            .is_some_and(|m| Terrain::has(&m.impassable, t))
}

pub(crate) fn direction(b: &FlatBattleState, from: i16, to: i16) -> Option<usize> {
    if from < 0 || to < 0 || from == to {
        return None;
    }
    let n = &b.map.neighbors[from as usize];
    if let Some(i) = n.iter().position(|&tile| tile == to) {
        return Some(i);
    }
    // Prefer the direction whose continuation remains closest to the target.
    (0..6).filter(|&i| n[i] >= 0).min_by_key(|&i| {
        let next = b.map.neighbors[n[i] as usize][i];
        (
            b.map.tile_dist(n[i], to),
            if next < 0 {
                99
            } else {
                b.map.tile_dist(next, to)
            },
        )
    })
}

pub(crate) fn push_one(b: &mut FlatBattleState, uid: usize, t: usize) {
    let target = &b.actors[t];
    if !target.alive_on_map()
        || !b.actors[uid].alive_on_map()
        || target.is_rooted()
        || target.front_size() >= 9
        || target.is_airborne()
        || target.flags & FL_IMM_KB != 0
        || target.front.immune_to_push()
    {
        return;
    }
    let old = target.tile;
    let Some(dir) = direction(b, b.actors[uid].tile, old) else {
        return;
    };
    let dest = b.map.neighbors[old as usize][dir];
    if !open(b, dest) {
        return;
    }
    let fall = i32::from(b.map.levels[old as usize]) - i32::from(b.map.levels[dest as usize]);
    if fall < -1 {
        return;
    }
    b.actors[t].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    super::charge::place(b, t, dest);
    super::movement::settle_push(b, t);
    if fall > 1 && b.actors[t].alive_on_map() {
        super::mount::fixed_hit(b, uid, t, 10 * (fall - 1), 1.0, false);
    }
}

pub(crate) fn check_emperor(b: &mut FlatBattleState, i: usize) {
    let a = &b.actors[i];
    if !a.front.has(EMPEROR)
        || !a.alive_on_map()
        || a.hp <= 0
        || a.front.phase == 2
        || (a.mount.riding && a.mount.dur > 0)
        || (!(a.front.mounted_emperor && a.mount.dur <= 0)
            && i32::from(a.hp) * 5 > i32::from(a.hp_max) * 3)
    {
        return;
    }
    let (origin, side) = (a.tile, a.side);
    // Latch before hitting anyone: death/retaliation may call us recursively.
    b.actors[i].change_front(|f| f.phase = 2);
    b.actors[i].ap_max = 12;
    let seq = b.skill_exec_seq;
    for o in 0..b.n_actors {
        if !b.actors[i].alive_on_map() {
            break;
        }
        let t = &b.actors[o];
        if t.side == side || !t.alive_on_map() || b.map.tile_dist(origin, t.tile) > 2 {
            continue;
        }
        let raw = if b.expected_afterstate_mode {
            22
        } else {
            b.rng.randint(18, 26)
        };
        if a_enabled(b, i, o) {
            super::elements::deal(
                b,
                Some(i),
                o,
                NECRO,
                raw as f32,
                ARMOR_SHARE[NECRO],
                super::elements::Mode::Burst,
                false,
                false,
                false,
                seq,
            );
        } else {
            super::mount::fixed_hit(b, i, o, raw, 0.3, false);
        }
        if b.actors[o].alive_on_map() && b.actors[o].front_size() <= 5 {
            push_one(b, i, o);
        }
    }
}
fn a_enabled(b: &FlatBattleState, i: usize, t: usize) -> bool {
    b.actors[i].elem.enabled() || b.actors[t].elem.enabled()
}

pub(crate) fn remove_objective(b: &mut FlatBattleState, idx: usize) {
    let goal = b.field.goals.remove(idx);
    let map = std::sync::Arc::make_mut(&mut b.map);
    map.static_blocked[goal.tile as usize] = 0;
    b.refresh_dynamic_auras();
}
pub(crate) fn drink(b: &mut FlatBattleState, i: usize) {
    let a = &b.actors[i];
    if !a.front.has(SCAR)
        || a.ap < 2
        || !a.alive_on_map()
        || a.is_stunned()
        || a.front.active(MUSHROOM)
    {
        return;
    }
    let Some(idx) = b.field.goals.iter().position(|o| {
        o.kind == ObjectiveKind::Mushroom
            && o.team == a.side
            && o.hp > 0
            && b.map.tile_dist(o.tile, a.tile) <= 1
    }) else {
        return;
    };
    remove_objective(b, idx);
    b.actors[i].ap -= 2;
    b.actors[i].front_buff(MUSHROOM, 2);
}

pub(crate) fn hit(b: &mut FlatBattleState, a: usize, t: usize, ssid: u8, head: bool) {
    use FrontSkill::*;
    let Some(id) = FrontSkill::from_ssid(ssid) else {
        return;
    };
    if !b.actors[t].alive_on_map() || b.actors[t].hp <= 0 {
        return;
    }
    match id {
        OrcScarPounce if b.actors[t].front_size() <= 5 => b.stagger(t),
        MammothStomp | RockUnholdQuake | OrcShamanTotemGaze => b.stagger(t),
        OrcIronscarSlam => {
            b.stagger(t);
            if b.actors[t].elem.enabled() {
                b.actors[t].elem.fracture = b.actors[t].elem.fracture.max(10);
                b.actors[t].elem.fracture_turns = 2;
            }
        }
        OrcReaverHookSlash => b.actors[t].front_buff(HOOKED, 1),
        MammothWildCharge => {
            super::mammoth::push(b, a, t, 50);
        }
        MammothWildSweep | MountMammothSweep => {
            if b.actors[t].has_shield() {
                let damage = if b.actors[a].mount.mammoth_trait(MountState::SIEGE_TUSKS) {
                    30
                } else {
                    25
                };
                super::damage_shield(b, t, damage);
            }
            if b.actors[t].front_size() <= 5 && !b.actors[t].mount.is_solid() {
                push_one(b, a, t);
            }
        }
        RockUnholdSmash => {
            let target = &mut b.actors[t];
            if target.elem.enabled() {
                if target.effects & EFF_DENTED_ARMOR == 0 || target.elem.dent_turns > 0 {
                    target.elem.dent_turns = 2;
                }
                target.effects |= EFF_DENTED_ARMOR;
            }
            push_one(b, a, t);
        }
        RockUnholdShoulderRam => {
            if b.actors[t].has_shield() {
                super::damage_shield(b, t, 30);
            } else {
                super::elements::strip(b, Some(a), t, head, 30);
            }
            if b.actors[t].flags & FL_IMM_STUN == 0
                && !b.expected_afterstate_mode
                && b.rng.randint(1, 100) <= 50
            {
                b.stun(t, 1);
            }
        }
        BogUnholdMireSlam => {
            let tile = b.actors[t].tile;
            let end = b.round.saturating_add(2);
            if let Some(x) = b.field.mud.iter_mut().find(|p| p.0 == tile) {
                x.1 = end;
            } else {
                b.field.mud.push((tile, end));
            }
            b.field.active = true;
            refresh(b);
        }
        _ => {}
    }
}

pub(crate) fn rush(b: &mut FlatBattleState, uid: usize, tile: i16) {
    super::effects::clear_cover_ally_link(b, uid);
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    b.actors[uid].deep_cuts_target_uid = -1;
    super::charge::place(b, uid, tile);
    b.observe_adjacent(uid);
}
pub(crate) fn shard_wound(b: &mut FlatBattleState, t: usize) {
    if b.actors[t].flags & FL_IMM_BLEED == 0 {
        super::attack::apply_rf_bleed_stacks(b, t, 1);
    }
}
