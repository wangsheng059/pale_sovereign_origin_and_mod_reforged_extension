//! The mentor keeps a screen in front of the company and budgets for the champion's next activation.
use super::necromancy::*;
use crate::{combat::*, hex::zoc_count_at_layer, state::*};

fn offense(a: &FlatActor) -> f32 {
    let mut damage = f32::from(a.dmg_min + a.dmg_max) * 0.5;
    if damage <= 0.0 {
        damage = 35.0;
    }
    let ranged = a.is_ranged();
    let skill = a
        .effective_msk()
        .max(if ranged { a.effective_rsk() } else { 0 });
    let mut value = damage / 55.0 * (skill as f32 / 68.0);
    if a.is_2h() && !a.has_shield() {
        value *= 1.28;
    }
    if ranged {
        value *= 1.24;
    }
    if a.perks & (PERK_BERSERK | PERK_KILLING_FRENZY) != 0 {
        value *= 1.14;
    }
    if a.flags2 & FL2_HAS_FIREARM != 0 {
        value *= 1.38;
    } else if a.bomb_mask & (BOMB_DAZE | BOMB_FIRE) != 0 {
        value *= 1.28;
    } else if a.skills & (SK_SHAMAN_ROOT | SK_INSECTS) != 0
        || a.has_skill_slot(SSID_HORROR)
        || a.has_skill_slot(SSID_MIASMA)
    {
        value *= 1.25;
    }
    if a.effects & EFF_SHIELDWALL != 0 && a.has_shield() {
        value *= 0.58;
    }
    value.clamp(0.35, 2.4)
        + if a.effects & EFF_CHAMPION != 0 {
            0.75
        } else {
            0.0
        }
}

pub(super) struct Screen {
    hot: i16,
    near: i32,
    shooter: Option<(i16, i32)>,
    melee: Option<(i16, i32)>,
    lanes: [f32; 6],
    crisis: bool,
    count: usize,
}

fn distance(b: &FlatBattleState, tile: i16, foes: &[usize]) -> i32 {
    foes.iter()
        .map(|&fi| b.map.tile_dist(tile, b.actors[fi].tile))
        .min()
        .unwrap_or(99)
}

fn sheltered(b: &FlatBattleState, uid: usize, threat: i16) -> bool {
    let a = &b.actors[uid];
    let dist = b.map.tile_dist(a.tile, threat);
    b.map.neighbors[a.tile as usize].iter().any(|&tile| {
        if tile < 0 || b.map.tile_dist(tile, threat) >= dist {
            return false;
        }
        let n = b.occ_actor[tile as usize];
        n >= 0 && b.actors[n as usize].side == a.side && !b.actors[n as usize].is_airborne()
    })
}

impl Screen {
    pub(super) fn new(b: &FlatBattleState, uid: usize, foes: &[usize]) -> Self {
        let a = &b.actors[uid];
        let mut s = Screen {
            hot: -1,
            near: distance(b, a.tile, foes),
            shooter: None,
            melee: None,
            lanes: [0.0; 6],
            crisis: false,
            count: b.actors[..b.n_actors]
                .iter()
                .filter(|o| {
                    o.side == a.side
                        && o.alive_on_map()
                        && o.is_undead()
                        && (o.is_summon() || o.master_uid >= 0 || o.is_pale_exclusive_champion())
                })
                .count(),
        };
        if a.skills & (SK_SUMMON_SKEL | SK_SUMMON_ZOMBIE) == 0
            || b.actor_skel_free(uid) == 0
                && b.actor_zombie_free(uid) == 0
                && !b.can_extra_summon(uid)
            || b.n_actors == MAX_ACTORS
            || cost(a, SSID_PALE_SUMMON).is_none() && cost(a, SSID_PALE_SUMMON_ZOMBIE).is_none()
        {
            return s;
        }
        let mut best = -1.0;
        let lane = |s: &mut Screen, tile: i16, weight: f32| {
            if let Some(i) = b.map.neighbors[a.tile as usize]
                .iter()
                .position(|&t| t == tile)
            {
                s.lanes[i] = s.lanes[i].max(weight);
            }
        };
        for &fi in foes {
            let f = &b.actors[fi];
            if f.morale == MORALE_FLEEING || !f.alive_on_map() || !b.tracks_foe(uid, fi) {
                continue;
            }
            let d = b.map.tile_dist(a.tile, f.tile);
            if f.is_ranged() && s.shooter.is_none_or(|(_, n)| d < n) {
                s.shooter = Some((f.tile, d));
            }
            if !f.is_airborne()
                && !f.is_ranged()
                && !f.is_stunned()
                && s.melee.is_none_or(|(_, n)| d < n)
            {
                s.melee = Some((f.tile, d));
            }
            if f.is_turn_done == 0 && !f.is_airborne() {
                if (2..=9).contains(&d) && f.mount.riding && can_charge(b, fi, false) {
                    let from = Launch {
                        tile: f.tile,
                        ap: 0,
                        fat: 0,
                    };
                    each_charge(b, fi, &from, uid, false, |plan| {
                        if !plan.brace {
                            lane(
                                &mut s,
                                plan.landing(),
                                (5.0 + plan.ram.total as f32 * 0.07).min(11.0),
                            );
                        }
                    });
                }
                if d == 2 {
                    if let Some(end) = super::frontier_skills::rush_at(b, fi, uid) {
                        lane(&mut s, end, 9.0);
                    }
                }
            }
            let mut pressure = 0.0;
            let mut rear = 99;
            let mut front = 99;
            for friend in &b.actors[..b.n_actors] {
                if friend.side != a.side
                    || !friend.alive_on_map()
                    || friend.is_summon()
                    || friend.non_combatant()
                {
                    continue;
                }
                let dist = b.map.tile_dist(friend.tile, f.tile);
                if friend.is_ranged() || friend.is_chief() || friend.flags & FL_HVT_CASTER != 0 {
                    rear = rear.min(dist);
                } else {
                    front = front.min(dist);
                    if dist <= 2 {
                        let crowd =
                            zoc_count_at_layer(b, friend.tile, a.side, friend.is_airborne());
                        pressure +=
                            1.2 + (crowd - 1).max(0) as f32 * 1.25 + (1.0 - friend.hp_pct()) * 2.0;
                    }
                }
            }
            if rear <= 5 {
                pressure += (6 - rear) as f32 * 1.5;
            }
            let clump = foes
                .iter()
                .filter(|&&i| i != fi && b.map.tile_dist(f.tile, b.actors[i].tile) <= 2)
                .count() as f32
                * 0.4;
            let score = (offense(f) * 1.5 + clump + pressure) * 6.0
                / (2.5 + front.min((d - 2).max(1)) as f32 * 1.05);
            if score > best {
                s.hot = f.tile;
                best = score;
            }
        }
        let close = s
            .melee
            .is_some_and(|(tile, d)| d <= 2 || d == 3 && !sheltered(b, uid, tile));
        let exposed = s
            .shooter
            .is_some_and(|(tile, d)| d <= 8 && !sheltered(b, uid, tile));
        let hurt = (a.hp_pct() < 0.65 || a.poison_turns > 0 || a.effects & EFF_CRUS_INDICTED != 0)
            && (s.melee.is_some_and(|(_, d)| d <= 4) || s.shooter.is_some_and(|(_, d)| d <= 8));
        s.crisis = close
            || exposed
            || hurt
            || (b.round >= 4 && s.count <= 3)
            || s.lanes.iter().any(|&w| w > 0.0)
            || zoc_count_at_layer(b, a.tile, a.side, a.is_airborne()) > 0;
        if !exposed {
            s.shooter = None;
        }
        s
    }

    pub(super) fn value(
        &self,
        b: &FlatBattleState,
        uid: usize,
        foes: &[usize],
        dest: i16,
        zombie: bool,
    ) -> f32 {
        let a = &b.actors[uid];
        let u = dest as usize;
        if b.fire_tile_turns[u] > 0 || b.field.muddy(dest, b.round) {
            return 0.0;
        }
        let near = distance(b, dest, foes);
        let mut score = 4.85 + (self.near - near) as f32 * 1.65;
        if self.hot >= 0 {
            let d = b.map.tile_dist(self.hot, dest);
            let open = d <= 1
                || b.map.neighbors[u].iter().any(|&nb| {
                    nb >= 0
                        && b.is_tile_free(nb)
                        && (b.map.levels[u] - b.map.levels[nb as usize]).abs() <= 1
                        && b.map.tile_dist(self.hot, nb) < d
                });
            score += (b.map.tile_dist(self.hot, a.tile) - d) as f32 * 1.10
                + if open { 0.55 } else { -0.25 };
        }
        let zones = zoc_count_at_layer(b, dest, a.side, false);
        if zombie && near == 1 && zones <= 2 {
            score += if a.skills & SK_CORPSE_EXP != 0 {
                1.25
            } else {
                0.65
            };
        }
        score += 0.13 * f32::from(b.map.levels[u] - b.map.levels[a.tile as usize])
            - 0.45 * (zones - 1).max(0) as f32;
        if b.map.bad_terrain[u] != 0 {
            score -= 0.32;
        }
        score = score.max(2.6);
        if self
            .melee
            .is_some_and(|(t, d)| d <= 4 && b.map.tile_dist(t, dest) < d)
        {
            score += if self.crisis { 7.5 } else { 4.2 };
        }
        if self
            .shooter
            .is_some_and(|(t, d)| b.map.tile_dist(t, dest) < d)
        {
            score += 8.0;
        }
        if let Some(i) = b.map.neighbors[a.tile as usize]
            .iter()
            .position(|&t| t == dest)
        {
            score += self.lanes[i];
        }
        score
    }
}

#[derive(Clone, Copy)]
enum Pick {
    Raise(i16),
    Summon(i16, bool, Option<usize>),
    Possess(usize),
    Infuse(usize),
    Graft(usize),
    Weaken(usize),
    Mark(usize),
}

fn cost(a: &FlatActor, id: u8) -> Option<(i16, i16)> {
    let i = a.find_skill_slot_idx(id)?;
    if a.is_live_slot_idx_root_unusable(i) {
        return None;
    }
    let (ap, fat) = a.slot_ap_fat_by_idx(i);
    (a.ap >= ap && a.can_afford_skill_fat(fat)).then_some((ap, fat))
}

fn eligible(b: &FlatBattleState, uid: usize, ti: usize, sid: u8, r: i32) -> bool {
    let a = &b.actors[uid];
    let (min, max) = a.slot_range(sid, 1, r);
    (min..=max).contains(&b.map.tile_dist(a.tile, b.actors[ti].tile))
        && b.is_root_skill_target_ok(uid, a.find_skill_slot_idx(sid), sid, ti)
}

fn kill_chance(b: &FlatBattleState, uid: usize, ti: usize, splash: bool) -> f32 {
    let t = &b.actors[ti];
    let hp = f32::from(t.hp);
    let amount = |p: i32| {
        let raw = if splash { p / 2 } else { p } as f32;
        if b.actors[uid].elem.enabled() || t.elem.enabled() {
            crate::combat::elements::forecast_element(b, uid, ti, NECRO, raw, 0, false).0
        } else {
            raw
        }
    };
    if amount(20) < hp {
        return 0.0;
    }
    if amount(12) >= hp {
        return 1.0;
    }
    (13..=20).filter(|&n| amount(n) >= hp).count() as f32 / 9.0
}

/// Evaluate actual free charges, not the boolean state of the old single-use spell.
pub(super) fn step(b: &mut FlatBattleState, uid: usize, foes: &[usize]) -> Option<u8> {
    let a = &b.actors[uid];
    if !b.auto_mentor(uid)
        || foes.is_empty()
        || a.is_stunned()
        || a.is_sleeping()
        || a.is_swallowed()
        || a.morale == MORALE_FLEEING
    {
        return None;
    }
    let screen = Screen::new(b, uid, foes);
    let mut best: Option<(f32, Pick)> = None;
    let mut offer = |s: f32, p: Pick| {
        if s > 0.0 && best.is_none_or(|(old, _)| s > old) {
            best = Some((s, p));
        }
    };
    let mut reserve = 0;
    let mut reserve_fat = 0;
    let ally = (0..b.n_actors).find(|&i| {
        let t = &b.actors[i];
        i != uid
            && t.alive_on_map()
            && t.side == a.side
            && t.is_undead()
            && (t.is_pale_exclusive_champion() || t.is_lich())
    });
    if let Some(ti) = ally {
        let target = &b.actors[ti];
        let close = distance(b, target.tile, foes);
        let reserve_aid = |total: &mut i16, fatigue: &mut i16, ap: i16, fat: i16| {
            *total = (*total + ap).min(6);
            *fatigue = (*fatigue).max(fat);
        };
        if let Some((ap, fat)) = cost(a, SSID_POSSESS_UNDEAD) {
            if a.skills & SK_POSSESS != 0
                && !b.holds_possession(uid)
                && target.possessed_turns == 0
                && target.effects & EFF_POSSESSED == 0
                && eligible(b, uid, ti, SSID_POSSESS_UNDEAD, 99)
            {
                offer(13.2, Pick::Possess(ti));
                reserve_aid(&mut reserve, &mut reserve_fat, ap, fat);
            }
        }
        if let Some((ap, fat)) = cost(a, SSID_NECRO_INFUSION) {
            if a.skills & SK_INFUSE != 0
                && target.infusion_turns == 0
                && target.effects & EFF_INFUSED == 0
                && (close <= 6 || b.round >= 2)
                && eligible(b, uid, ti, SSID_NECRO_INFUSION, 8)
            {
                let score = if target.hp_pct() <= 0.60 {
                    13.1
                } else if target.is_turn_done == 0 {
                    13.0
                } else {
                    12.4
                };
                offer(score, Pick::Infuse(ti));
                if b.round == 2 {
                    reserve_aid(&mut reserve, &mut reserve_fat, ap, fat);
                }
            }
        }
        if let Some((ap, fat)) = cost(a, SSID_FLESH_REFORGE) {
            if a.skills & SK_FLESH_REFORGE != 0
                && b.can_graft_to(uid, ti)
                && eligible(b, uid, ti, SSID_FLESH_REFORGE, i32::from(a.reforge_range))
                && find_adj_or_self_corpse(b, target.tile) >= 0
            {
                let bone = target.effects & EFF_GRAFT_BONE == 0;
                let score = if bone {
                    if close <= 3 {
                        13.30
                    } else {
                        12.85
                    }
                } else if screen.count >= 4 {
                    12.95
                } else {
                    7.0
                };
                offer(score, Pick::Graft(ti));
                if bone && b.round == 3 && screen.count >= 4 {
                    reserve_aid(&mut reserve, &mut reserve_fat, ap, fat);
                }
            }
        }
    }
    if b.n_actors < MAX_ACTORS {
        let sk = b.actor_skel_free(uid);
        let zb = b.actor_zombie_free(uid);
        let uses = u16::from(sk) + u16::from(zb);
        for (zombie, bit, sid, left) in [
            (true, SK_SUMMON_ZOMBIE, SSID_PALE_SUMMON_ZOMBIE, zb),
            (false, SK_SUMMON_SKEL, SSID_PALE_SUMMON, sk),
        ] {
            if a.skills & bit == 0 || left == 0 && !b.can_extra_summon(uid) {
                continue;
            }
            if left > 0 && !screen.crisis && (uses <= 1 || !zombie && sk <= 1 && zb > 0) {
                continue;
            }
            let Some((ap, fat)) = cost(a, sid) else {
                continue;
            };
            let protects_aid = !screen.crisis
                && (b.round == 2 && a.ap <= 5
                    || (2..=3).contains(&b.round)
                        && a.skills & SK_CORPSE_EXP == 0
                        && reserve > 0
                        && (a.ap >= reserve && a.ap - ap < reserve
                            || !a.can_afford_skill_fat(fat + reserve_fat)));
            for &tile in &b.map.neighbors[a.tile as usize] {
                if tile < 0 || !b.is_tile_free(tile) || !b.is_root_skill_tile_ok(uid, sid, tile) {
                    continue;
                }
                let value = screen.value(b, uid, foes, tile, zombie);
                if value <= 0.0 {
                    continue;
                }
                let score = if left == 0 {
                    value
                } else if uses == 1 {
                    value + 20.0
                } else if protects_aid {
                    (value + 5.0).min(11.5)
                } else if b.round <= 3 {
                    value + if zombie { 18.0 } else { 17.0 }
                } else {
                    value + 10.0
                };
                offer(
                    score,
                    Pick::Summon(tile, zombie, a.find_skill_slot_idx(sid)),
                );
            }
        }

        if a.skills & SK_BGP_RAISE != 0 && !a.is_live_slot_root_unusable(SSID_RAISE_UNDEAD) {
            let (ap, fat) = a.necro_spell_ap_fat(SSID_RAISE_UNDEAD, 1, a.raise_ap, a.raise_fat);
            if a.ap >= ap && a.can_afford_skill_fat(fat) {
                for t in 0..b.map.n_tiles {
                    let f = b.corpse_tile[t];
                    if f & (CORPSE_PRESENT | CORPSE_GUARD) != CORPSE_PRESENT
                        || b.occ_actor[t] >= 0
                        || !can_raise_corpse(b.corpse_raise_info(t).0, true)
                        || !b.is_root_skill_tile_ok(uid, SSID_RAISE_UNDEAD, t as i16)
                        || b.map.tile_dist(a.tile, t as i16) > i32::from(a.raise_range)
                    {
                        continue;
                    }
                    let near = distance(b, t as i16, foes);
                    let mut score = if near <= 1 {
                        10.5
                    } else if near <= 3 {
                        9.0
                    } else {
                        6.0
                    };
                    score +=
                        f32::from(b.corpse_max_hp[t] + b.corpse_armor[t] / 2).min(280.0) * 0.011;
                    if f & (CORPSE_SELF_RES | CORPSE_HIGH_WEP) != 0 {
                        score += 1.8;
                    }
                    if f & CORPSE_PALE_SHOT != 0 || screen.count < 3 {
                        score += 1.0;
                    }
                    offer(score, Pick::Raise(t as i16));
                }
            }
        }
    }
    if a.skills & SK_PALE_SOUL_CHAIN != 0
        && b.soul_chain_avail > 0
        && b.soul_chain_marked_uid < 0
        && cost(a, SSID_PALE_SOUL_CHAIN).is_some()
    {
        for &fi in foes {
            let t = &b.actors[fi];
            if b.may_chain_soul(t) && eligible(b, uid, fi, SSID_PALE_SOUL_CHAIN, 6) {
                offer(
                    if t.effects & EFF_CHAMPION != 0 {
                        9.5
                    } else {
                        8.5
                    },
                    Pick::Mark(fi),
                );
            }
        }
    }
    if can_cast_weaken(a, b.round) {
        for &ti in foes {
            let t = &b.actors[ti];
            if weaken_target_score(b, uid, ti) <= 0.0 {
                continue;
            }
            let kills = kill_chance(b, uid, ti, false);
            let mut score = if t.weaken_turns > 0 { 2.2 } else { 3.0 };
            if t.morale == MORALE_FLEEING {
                score *= 0.6;
            }
            score += 9.5 * kills;
            if kills >= 0.40
                && a.skills & SK_BGP_RAISE != 0
                && !t.is_summon()
                && !t.front.no_raise
                && t.flags & FL_SKELETON == 0
                && b.corpse_tile[t.tile as usize] == 0
                && b.map.tile_dist(a.tile, t.tile) <= i32::from(a.raise_range)
            {
                let (ap, fat) = a.necro_spell_ap_fat(SSID_RAISE_UNDEAD, 1, a.raise_ap, a.raise_fat);
                if a.ap >= i16::from(a.weaken_ap) + ap
                    && a.can_afford_skill_fat(
                        fat + a.active_skill_fat_cost(i16::from(a.weaken_fat)),
                    )
                {
                    score += 5.0 * kills;
                }
            }
            if a.weaken_aoe {
                for &other in foes {
                    if other != ti && b.map.tile_dist(t.tile, b.actors[other].tile) == 1 {
                        score += 0.85 + 4.0 * kill_chance(b, uid, other, true);
                        if b.actors[other].is_turn_done == 0 && b.actors[other].weaken_turns == 0 {
                            score += 0.32;
                        }
                    }
                }
            }
            if score >= 8.0 {
                offer(score, Pick::Weaken(ti));
            }
        }
    }
    let (_, chosen) = best?;
    let done = match chosen {
        Pick::Raise(t) => execute_raise_undead_skill(b, uid, t, true),
        Pick::Possess(i) => execute_possess_skill(b, uid, i),
        Pick::Infuse(i) => execute_necro_infusion_rs(b, uid, i),
        Pick::Graft(i) => execute_flesh_reforge(b, uid, i),
        Pick::Summon(t, z, slot) => execute_pale_summon_rs(b, uid, t, Some(z), slot),
        Pick::Weaken(i) => execute_weaken(b, uid, i),
        Pick::Mark(i) => super::execute_pale_soul_chain_rs(b, uid, i),
    };
    done.then_some(1)
}
