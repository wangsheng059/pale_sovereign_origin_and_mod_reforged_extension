//! Live AC.Acquire authorization belongs to one actor and one turn. It is
//! independent of the fixed weapon slot table and of the ordinary corpse flags.
use super::*;
use serde_json::Value;

pub(crate) const TAME_SID: &str = "actives.companions_tame";

#[cfg_attr(feature = "decision-trace", derive(PartialEq))]
#[derive(Copy, Clone, Debug)]
pub(crate) struct TameOffer {
    targets: u64,
    round: u16,
    anchor: f32,
    pub ap: i16,
    pub fat: i16,
    near: i16,
    far: i16,
}

impl TameOffer {
    pub(super) fn read(row: &Value, targets: u64, round: u16) -> Option<Self> {
        if targets == 0 {
            return None;
        }
        let slot = row["skSlots"]
            .as_array()?
            .iter()
            .find(|v| v[0].as_str() == Some(TAME_SID))?;
        if slot[6].as_i64()? & 8 == 0 {
            return None;
        }
        let cost = |i: usize| i16::try_from(slot[i].as_i64()?).ok().filter(|&n| n >= 0);
        let ap = cost(1)?;
        let fat = cost(2)?;
        let near = cost(3)?;
        let far = cost(4)?;
        if near > far || far < 1 || ap == 0 && fat == 0 {
            return None;
        }
        let anchor = match row.get("tameAnchor") {
            Some(v) => v.as_u64()? as f32 / 10000.0,
            // Older exports lack the AC option and Beastmaster modifier.
            None => 50.0 * (row["brav"].as_f64()? as f32 / 100.0).clamp(0.20, 1.0),
        };
        Some(Self {
            targets,
            round,
            anchor,
            ap,
            fat,
            near,
            far,
        })
    }

    /// Squirrel succeeds on rand(1,1000) <= chancePct * 10.
    pub(crate) fn chance(self, b: &FlatBattleState, uid: usize, ti: usize) -> Option<i32> {
        if b.round != self.round
            || b.live_root_uid as usize != uid
            || uid >= b.n_actors
            || ti >= b.n_actors
            || ti >= 64
            || self.targets & (1u64 << ti) == 0
        {
            return None;
        }
        let (a, t) = (&b.actors[uid], &b.actors[ti]);
        if a.side != 0
            || a.enemy_reply
            || a.is_undead()
            || !a.alive_on_map()
            || a.tile != b.live_root_orig_tile
            || !a.has_live_step_quote()
            || a.is_stunned()
            || a.is_sleeping()
            || a.is_swallowed()
            || a.is_captive()
            || a.ap < self.ap
            || !a.can_afford_skill_fat(self.fat)
            || t.side == a.side
            || t.non_combatant()
            || !t.alive_on_map()
            || t.is_undead()
            || t.is_lindwurm_tail()
            || t.is_swallowed()
            || t.hp <= 0
            || t.hp_max <= 0
            || !b.can_pinpoint(uid, a.tile, ti)
            || !a.same_layer(t)
            || (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs() > 1
            || !(i32::from(self.near)..=i32::from(self.far))
                .contains(&b.map.tile_dist(a.tile, t.tile))
        {
            return None;
        }
        let missing = (1.0 - f32::from(t.hp) / f32::from(t.hp_max)).max(0.0);
        let pct = missing * self.anchor * if t.is_rooted() { 1.20 } else { 1.0 };
        Some((pct.clamp(0.0, 100.0) * 10.0) as i32)
    }
}
