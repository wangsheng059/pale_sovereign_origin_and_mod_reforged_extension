//! `ai_rf_follow_up`: a man with a long weapon behind his friends gets ready to strike along with them.

use super::{blows, pay, payable, wins_draw};
use crate::combat::{forecast_damage, AttackProfile};
use crate::hex::zoc_count_at;
use crate::state::*;

/// How much more it is worth than a plain attack for every friend at hand, by recorded scores.
const PER_FRIEND: f32 = 4.0;

pub(super) fn act(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let Some(price) = payable(a, SSID_RF_FOLLOW_UP) else { return false };
    if a.effects2 & EFF2_FOLLOW_UP != 0 || a.disarm_turns > 0 || !a.is_2h() || a.is_ranged() || zoc_count_at(b, a.tile, a.side) > 0 {
        return false;
    }
    let plain = AttackProfile::primary_of(a);
    let within = |from: &FlatActor, foe: &FlatActor, (near, far): (i32, i32)| {
        (near..=far).contains(&b.map.tile_dist(from.tile, foe.tile))
            && (b.map.levels[from.tile as usize] - b.map.levels[foe.tile as usize]).abs() <= 1
    };
    let standing = |o: &&FlatActor| o.alive_on_map() && !o.non_combatant();
    let foes: Vec<&FlatActor> = b.actors[..b.n_actors].iter().filter(standing)
        .filter(|o| o.side != a.side && within(a, o, (plain.min_r, plain.max_r))).collect();
    let held = foes.iter().filter(|o| zoc_count_at(b, o.tile, o.side) > 0);
    let friends: usize = held.clone().map(|foe| {
        b.actors[..b.n_actors].iter().filter(standing).filter(|o| {
            o.side == a.side && o.uid != a.uid && o.has_zoc() && within(o, foe, (o.pri_min_r.into(), o.pri_max_r.into()))
        }).count()
    }).sum();
    let count = held.count();
    if friends * count == 0 {
        return false;
    }
    // Whoever falls to the next blow gets that.
    if foes.iter().any(|o| forecast_damage(b, uid, usize::from(o.uid), &plain).0 >= f32::from(o.hp)) {
        return false;
    }
    let Some((all, best)) = blows::attack_scores(b, uid) else { return false };
    if !wins_draw(b, best * PER_FRIEND * (friends * count) as f32, all) {
        return false;
    }
    pay(b, uid, price);
    b.actors[uid].effects2 |= EFF2_FOLLOW_UP;
    b.actors[uid].follow_up_procs = 0;
    true
}
