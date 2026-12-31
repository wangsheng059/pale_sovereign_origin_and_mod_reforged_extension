//! Public, sparse Undead Curse tile effects. All tile keys use Rust square indices.
use super::effects::apply_unowned_damage;
use crate::state::*;

pub(crate) fn release(b: &mut FlatBattleState, owner: usize, center: i16, on_hit: bool) {
    if center < 0 || center as usize >= b.map.n_tiles {
        return;
    }
    let a = &b.actors[owner];
    let duration = 2
        + u8::from(a.uc_perks & UCPERK_NECROTIC_RESONANCE != 0)
        + u8::from(on_hit && a.uc_soul_charges >= 3);
    let exempt = if a.uc_perks & UCPERK_ROT_RESTRAINT != 0 {
        i16::from(a.faction)
    } else {
        -1
    };
    spawn(b, center, duration, exempt);
}

/// Miasma on a tile and its neighbours; `exempt` is the faction it spares, or -1.
pub(crate) fn spawn(b: &mut FlatBattleState, center: i16, duration: u8, exempt: i16) {
    for tile in std::iter::once(center).chain(b.map.neighbors[center as usize]) {
        if tile >= 0 {
            settle(b, tile, duration, exempt);
        }
    }
}

/// Miasma on one tile.
pub(crate) fn settle(b: &mut FlatBattleState, tile: i16, duration: u8, exempt: i16) {
    if let Some(existing) = b.miasma.iter_mut().find(|e| e.0 == tile) {
        // A refreshed cloud keeps the first caster's applicability rule.
        existing.1 = existing.1.max(duration);
    } else {
        b.fire_tile_turns[tile as usize] = 0;
        b.miasma.push((tile, duration, exempt));
    }
}

pub(crate) fn on_hit(b: &mut FlatBattleState, uid: usize, damage: i32) {
    let a = &b.actors[uid];
    if damage <= 0 || a.uc_form != 2 || !a.is_uc_deathless() || !a.alive_on_map() || a.hp <= 0 {
        return;
    }
    let pct = if a.uc_perks & UCPERK_GRAVE_MIASMA != 0 {
        20
    } else {
        10
    };
    let tile = a.tile;
    if b.rng.randint(1, 100) <= pct {
        release(b, uid, tile, true);
    }
}

pub(crate) fn detonate(b: &mut FlatBattleState, uid: usize) {
    if b.uc_infections.is_empty() || b.actors[uid].uc_form != 2 || !b.actors[uid].is_uc_deathless()
    {
        return;
    }
    let mut i = 0;
    while i < b.uc_infections.len() {
        if b.uc_infections[i].1 == uid as i16 {
            let (tile, _) = b.uc_infections.remove(i);
            release(b, uid, tile, false);
        } else {
            i += 1;
        }
    }
}

pub(crate) fn end_turn(b: &mut FlatBattleState, uid: usize) {
    if b.miasma.is_empty() {
        return;
    }
    let a = &b.actors[uid];
    if !a.alive_on_map()
        || a.is_airborne()
        || a.is_undead()
        || a.perks2 & PERK2_IMM_POISON != 0
        || a.miasma_mult <= 0.0
    {
        return;
    }
    if b.miasma
        .iter()
        .any(|&(tile, turns, exempt)| tile == a.tile && turns > 0 && exempt != i16::from(a.faction))
    {
        let roll = if b.expected_afterstate_mode {
            7.5
        } else {
            b.rng.randint(5, 10) as f32
        };
        if a.elem.enabled() {
            super::elements::deal(b,None,uid,NECRO,roll,0,super::elements::Mode::Ground,false,false,false,b.skill_exec_seq);
        } else {
            apply_unowned_damage(b, uid, (roll * a.miasma_mult).round() as i16);
        }
    }
}
