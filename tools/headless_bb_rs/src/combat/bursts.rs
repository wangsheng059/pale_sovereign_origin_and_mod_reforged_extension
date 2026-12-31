//! Explosions: the flying skull, the cultists' `corpse_explosion` and the corpse a greater flesh golem hurls.

use super::death::on_actor_killed;
use super::mount::blast;
use super::uc_cloud;
use crate::state::*;

/// unmeasured: `Tactical.State.spawnMiasmaOnTile`; the miasma skill leaves its cloud for 3 rounds.
const CORPSE_CLOUD_ROUNDS: u8 = 3;

/// Damage as `HitInfo` has it: a range, the share that reaches armor and the share that ignores it.
struct Blast {
    low: i32,
    high: i32,
    armor: f32,
    direct: f32,
}

const LIGHTNING: Blast = Blast { low: 25, high: 50, armor: 1.0, direct: 0.75 };
const SKULL: Blast = Blast { low: 20, high: 40, armor: 0.75, direct: 0.3 };
const CORPSE: Blast = Blast { low: 25, high: 50, armor: 0.75, direct: 0.2 };
const HURLED_CORPSE: Blast = Blast { low: 20, high: 40, armor: 0.5, direct: 0.25 };

/// Hit whoever stands on `center` or next to it; `ally_mult` is what the source's own side suffers.
fn explode(b: &mut FlatBattleState, source: usize, center: i16, blow: &Blast, ally_mult: f32, ground_only: bool) {
    let side = b.actors[source].side;
    for tile in std::iter::once(center).chain(b.map.neighbors[center as usize]) {
        let hit = if tile >= 0 { b.occ_actor[tile as usize] } else { -1 };
        if hit < 0 || hit as usize == source {
            continue;
        }
        let hit = hit as usize;
        if ground_only && b.actors[hit].is_airborne() {
            continue;
        }
        let roll = if b.expected_afterstate_mode { (blow.low + blow.high) as f32 * 0.5 } else { b.rng.randint(blow.low, blow.high) as f32 };
        let raw = roll * if b.actors[hit].side == side { ally_mult } else { 1.0 };
        blast(b, source, hit, [raw, raw * blow.armor], blow.direct);
    }
}

/// `lightning_storm_skill.onImpact` on one man of the marked column.
pub(crate) fn strike_by_storm(b: &mut FlatBattleState, lich: usize, man: usize) {
    let roll = if b.expected_afterstate_mode { 37 } else { b.rng.randint(LIGHTNING.low, LIGHTNING.high) } as f32;
    if b.actors[man].elem.enabled() || b.actors[lich].elem.enabled() {
        let seq=super::elements::begin_action(b);
        super::elements::direct(b,lich,man,crate::state::THUNDER,roll,seq);
    } else {
        blast(b, lich, man, [roll, roll * LIGHTNING.armor], LIGHTNING.direct);
    }
}

/// `onDeath` of a flying skull. Its own side suffers half.
pub(super) fn skull_bursts(b: &mut FlatBattleState, skull: usize, tile: i16) {
    let skull_air = b.actors[skull].is_airborne();
    if tile >= 0 && b.actors[skull].has_skill_slot(SSID_EXPLODE) {
        explode(b, skull, tile, &SKULL, 0.5, !skull_air);
    }
}

/// `actives.explode`: the skull dies of it.
pub(crate) fn blow_up(b: &mut FlatBattleState, uid: usize) {
    b.actors[uid].hp = 0;
    on_actor_killed(b, None, uid, false);
}

/// `actives.corpse_explosion`: friend and foe suffer alike, and miasma stays.
pub(crate) fn burst_corpse(b: &mut FlatBattleState, uid: usize, tile: i16) {
    b.consume_corpse(tile as usize);
    explode(b, uid, tile, &CORPSE, 1.0, true);
    uc_cloud::spawn(b, tile, CORPSE_CLOUD_ROUNDS, -1);
}

/// `onUse` of `actives.censer_strike`, whether it hits or not.
pub(super) fn swing_censer(b: &mut FlatBattleState, tile: i16) {
    if tile >= 0 {
        uc_cloud::settle(b, tile, CORPSE_CLOUD_ROUNDS, -1);
    }
}

/// `onRelease` of `actives.corpse_hurl_skill`.
pub(crate) fn corpse_lands(b: &mut FlatBattleState, uid: usize, tile: i16) {
    explode(b, uid, tile, &HURLED_CORPSE, 1.0, true);
}
