//! Non-weapon stings, venom, embers and cries. Mounted variants spend
//! mount stamina. They must never consume the rider's ammunition.
use super::{CandidateAction, FLYER_ATTACK_KIND};
use crate::combat::*;
use crate::hex::can_aim;
use crate::state::RiderAction as R;
use crate::state::*;

fn ability(a: &FlatActor) -> Option<R> {
    if !a.is_flying_rider() {
        return None;
    }
    if a.flight.shriek {
        return Some(R::Shriek);
    }
    if !a.flight.has_spit_venom() {
        return None;
    }
    match a.mount.family {
        MountFamily::Wyvern if a.mount.breed != MountBreed::BoneDragon => Some(R::Spit),
        MountFamily::Vulture => Some(R::Ember),
        _ => None,
    }
}

fn cost(a: &FlatActor, skill: R) -> i16 {
    14 + if skill == R::Spit {
        i16::from(a.mount.traits.breath)
    } else {
        0
    }
}

fn body_attack(a: &FlatActor, skill: R) -> Option<AttackProfile> {
    let (strike, channel, armor, direct) = match skill {
        R::Spit => (MountStrike::WyvernSpit, ChannelRule::Acid, 0.95, 0.32),
        R::Ember => (MountStrike::VultureEmber, ChannelRule::Fire, 0.85, 0.30),
        _ => return None,
    };
    Some(AttackProfile {
        mount_strike: strike,
        channel,
        ap_cost: 4,
        fat_is_final: true,
        is_ranged: true,
        dmg_meta: SDMG_KNOWN | SDMG_PIERCING,
        dmg_mult: 1.0,
        arm_mult: armor,
        dir_mult: direct,
        min_r: 1,
        max_r: if a.is_airborne() { 3 } else { 2 },
        hit_bonus: 10,
        use_shield: true,
        ..Default::default()
    })
}

pub(crate) fn profile(a: &FlatActor, c: &CandidateAction) -> Option<AttackProfile> {
    if c.kind != FLYER_ATTACK_KIND {
        return body_attack(a, R::from_kind(c.kind)?);
    }
    let si = usize::try_from(c.slot_idx).ok()?;
    if si >= a.n_skill_slots as usize {
        return None;
    }
    let (ap, fat) = a.slot_ap_fat_by_idx(si);
    let adult = fat
        >= if a.skill_slots[si].ssid == SSID_WYVERN_STING {
            16
        } else {
            18
        };
    let mut p = match a.skill_slots[si].ssid {
        SSID_WYVERN_STING if !a.is_airborne() => AttackProfile {
            mount_strike: MountStrike::TailSting,
            channel: ChannelRule::Physical,
            min_r: 1,
            max_r: 2,
            arm_mult: if adult { 0.95 } else { 0.85 },
            dir_mult: if adult { 0.32 } else { 0.28 },
            dmg_meta: SDMG_KNOWN | SDMG_PIERCING,
            dmg_mult: 1.0,
            use_shield: true,
            ..Default::default()
        },
        SSID_WYVERN_SPIT => {
            let mut spit = body_attack(a, R::Spit)?;
            spit.arm_mult = if adult { 1.0 } else { 0.9 };
            spit.dir_mult = if adult { 0.35 } else { 0.30 };
            spit.max_r += i32::from(adult);
            spit
        }
        SSID_VULTURE_EMBER => body_attack(a, R::Ember)?,
        _ => return None,
    };
    p.ap_cost = ap;
    p.fat_cost = fat;
    p.fat_is_final = true;
    #[cfg(feature = "decision-trace")]
    {
        p.source_slot = Some(si);
    }
    Some(p)
}

fn available(a: &FlatActor, c: &CandidateAction) -> bool {
    if c.kind == FLYER_ATTACK_KIND {
        let Ok(si) = usize::try_from(c.slot_idx) else {
            return false;
        };
        if si >= a.n_skill_slots as usize || a.is_live_slot_idx_root_unusable(si) {
            return false;
        }
        let sid = a.skill_slots[si].ssid;
        if !matches!(
            sid,
            SSID_WYVERN_STING | SSID_WYVERN_SPIT | SSID_VULTURE_EMBER
        ) {
            return false;
        }
        let (ap, fat) = a.slot_ap_fat_by_idx(si);
        return a.ap >= ap
            && a.can_afford_skill_fat(fat)
            && if sid == SSID_WYVERN_STING {
                !a.is_airborne()
            } else {
                a.flight.breath_cd == 0
            };
    }
    let Some(r) = ability(a) else {
        return false;
    };
    c.kind == r as u8
        && r.ready(a)
        && a.flight.breath_cd == 0
        && a.ap >= 4
        && a.mount.fat_left() >= cost(a, r)
}

fn legal(b: &FlatBattleState, uid: usize, c: &CandidateAction) -> bool {
    let a = &b.actors[uid];
    let Ok(ti) = usize::try_from(c.target_uid) else {
        return false;
    };
    if ti >= b.n_actors
        || !a.alive_on_map()
        || a.is_sleeping()
        || a.is_captive()
        || a.is_swallowed()
        || (a.is_stunned() && !a.is_rider_stunned_aloft())
        || !available(a, c)
    {
        return false;
    }
    let t = &b.actors[ti];
    if !t.alive_on_map()
        || t.side == a.side
        || t.non_combatant()
        || c.dest_tile != t.tile
        || !b.can_pinpoint(uid, a.tile, ti)
    {
        return false;
    }
    let d = b.map.tile_dist(a.tile, t.tile);
    if c.kind == R::Shriek as u8 {
        return t.morale != MORALE_IGNORE
            && (1..=4).contains(&d)
            && can_aim(b, uid, a.tile, t.tile);
    }
    let Some(p) = profile(a, c) else {
        return false;
    };
    if d < p.min_r || d > p.max_r {
        return false;
    }
    if c.kind == FLYER_ATTACK_KIND {
        let si = c.slot_idx as usize;
        if !b.is_root_skill_target_ok(uid, Some(si), a.skill_slots[si].ssid, ti) {
            return false;
        }
    }
    let dl = (b.map.levels[t.tile as usize] - b.map.levels[a.tile as usize]).abs();
    if p.is_ranged {
        dl <= 4 && can_aim(b, uid, a.tile, t.tile)
    } else {
        a.same_layer(t) && dl <= 1
    }
}

fn each(b: &FlatBattleState, uid: usize, mut accept: impl FnMut(CandidateAction)) {
    let a = &b.actors[uid];
    let mut consider = |mut c: CandidateAction| {
        if !available(a, &c) {
            return;
        }
        for ti in 0..b.n_actors {
            let t = &b.actors[ti];
            if !t.alive_on_map() || t.side == a.side || b.map.tile_dist(a.tile, t.tile) > 4 {
                continue;
            }
            c.target_uid = ti as i16;
            c.dest_tile = t.tile;
            if legal(b, uid, &c) {
                accept(c);
            }
        }
    };
    if let Some(r) = ability(a) {
        consider(CandidateAction::new(r as u8, -1, -1, 87));
    }
    if !a.mount.riding {
        for si in 0..a.n_skill_slots as usize {
            let ssid = a.skill_slots[si].ssid;
            if matches!(
                ssid,
                SSID_WYVERN_STING | SSID_WYVERN_SPIT | SSID_VULTURE_EMBER
            ) {
                consider(CandidateAction::with_slot(
                    FLYER_ATTACK_KIND,
                    si as i8,
                    -1,
                    -1,
                    if ssid == SSID_WYVERN_STING { 85 } else { 82 },
                ));
            }
        }
    }
}

pub(super) fn candidates(b: &FlatBattleState, uid: usize, out: &mut Vec<CandidateAction>) {
    each(b, uid, |c| out.push(c));
}

pub(super) fn execute(b: &mut FlatBattleState, uid: usize, c: &CandidateAction) -> bool {
    if !legal(b, uid, c) {
        return false;
    }
    let ti = c.target_uid as usize;
    let air = b.actors[ti].is_airborne();
    let tile = b.actors[ti].tile;
    if let Some(r) = R::from_kind(c.kind) {
        #[cfg(feature = "decision-trace")]
        super::observation::mark(b, uid, None, r.sid(), c.target_uid, tile);
        let fatigue = cost(&b.actors[uid], r);
        b.actors[uid].mount.add_fat(fatigue);
        if r == R::Shriek {
            b.actors[uid].ap -= 4;
            b.actors[uid].used_skill = 1;
            b.actors[uid].flight.breath_cd = 2;
            let t = &mut b.actors[ti];
            if t.flight.shriek_turns == 0 {
                t.brav -= 15;
            }
            t.flight.shriek_turns = 2;
            let before = t.morale;
            check_mental(b, ti, -1, -15);
            if b.actors[ti].morale < before && b.actors[ti].elem.enabled() {
                let amt = if b.expected_afterstate_mode {
                    5
                } else {
                    b.rng.randint(4, 6)
                };
                elements::deal(
                    b,
                    Some(uid),
                    ti,
                    NECRO,
                    amt as f32,
                    ARMOR_SHARE[NECRO],
                    elements::Mode::Direct,
                    true,
                    true,
                    false,
                    b.skill_exec_seq,
                );
            }
            on_actor_used_active_skill(b, uid, false);
            on_non_free_skill_executed(b, uid, 4, false, false, false, false, false);
            return true;
        }
    }
    let p = profile(&b.actors[uid], c).unwrap();
    if p.is_ranged {
        b.actors[uid].flight.breath_cd = 1;
    }
    let (acted, hit) = execute_attack_report_hit(b, uid, ti, &p);
    if hit && p.mount_strike == MountStrike::VultureEmber {
        if !air {
            b.fire_tile_turns[tile as usize] = 2;
        }
    } else if hit && b.actors[ti].alive_on_map() && b.actors[ti].perks2 & PERK2_IMM_POISON == 0 {
        let t = &mut b.actors[ti];
        if t.soul.venom == 0 {
            t.add_init_base(-10);
        }
        t.soul.venom = 3;
        t.soul.venom_damage = 10;
    }
    acted
}

pub(crate) fn step(b: &mut FlatBattleState, uid: usize) -> bool {
    let mut best = None;
    each(b, uid, |c| {
        let t = &b.actors[c.target_uid as usize];
        let score = if c.kind == R::Shriek as u8 {
            // Flight.AI.innateValue deliberately excludes redundant panic attempts.
            if t.flight.shriek_turns != 0
                || t.morale_effect <= 0.0
                || matches!(t.morale, MORALE_FLEEING | MORALE_IGNORE)
            {
                return;
            }
            if b.actor_effective_bravery(c.target_uid as usize) < 55.0 {
                1.55
            } else {
                1.20
            }
        } else {
            super::threat::enemy_threat_score(t)
                + f32::from(c.prio_q)
                + if t.soul.venom == 0 && t.perks2 & PERK2_IMM_POISON == 0 {
                    8.
                } else {
                    0.
                }
        };
        if best.as_ref().is_none_or(|&(v, _)| score > v) {
            best = Some((score, c));
        }
    });
    best.is_some_and(|(_, c)| execute(b, uid, &c))
}
