//! Perception is asymmetric. An enemy can pursue a known opponent beyond
//! vision, but a concealed actor is not automatically a legal shot.
use super::{FlatActor, FlatBattleState, FL2_PUBLIC_VIS_ROUND};
use serde_json::Value;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum EnemyContact {
    Undetected,
    #[default]
    Tracked,
    Revealed,
}

impl FlatActor {
    /// The optional observation is from the enemy's perspective on our own
    /// actor. Never infer player knowledge of an enemy from this data.
    pub(crate) fn load_enemy_contact(&mut self, row: &Value, b: &FlatBattleState) {
        if self.side != 0
            || self.tile < 0
            || self.is_airborne()
            || b.map.hides_entity[self.tile as usize] == 0
        {
            return;
        }
        self.enemy_contact = match row.get("enemyContact").and_then(Value::as_i64) {
            Some(0) => EnemyContact::Undetected,
            Some(1) => EnemyContact::Tracked,
            Some(2) => EnemyContact::Revealed,
            _ if b.round <= 1 && self.tiles_moved == 0 => EnemyContact::Undetected,
            _ => EnemyContact::Tracked,
        };
    }
}

impl FlatBattleState {
    #[inline]
    pub fn concealed(&self, target: usize) -> bool {
        let t = &self.actors[target];
        t.tile >= 0 && self.map.hides_entity[t.tile as usize] != 0 && !t.is_airborne()
    }

    /// Applies to tactical reasoning only. The player root still comes from
    /// PublicBoardView, including player-side pets and their revealed targets.
    #[inline]
    pub fn tracks_foe(&self, uid: usize, target: usize) -> bool {
        let a = &self.actors[uid];
        let t = &self.actors[target];
        if self.is_mirror || a.side == t.side || !self.concealed(target) {
            return true;
        }
        if a.side == 0 && !a.enemy_reply {
            return !self.is_ai_ally(uid)
                || t.flags2 & FL2_PUBLIC_VIS_ROUND != 0
                || self.map.tile_dist(a.tile, t.tile) <= 1;
        }
        t.enemy_contact != EnemyContact::Undetected || self.map.tile_dist(a.tile, t.tile) <= 1
    }

    /// Test concealment from a prospective attack origin. Terrain/range,
    /// projectile cover and each skill's own checks remain independent.
    #[inline]
    pub fn can_pinpoint(&self, uid: usize, from: i16, target: usize) -> bool {
        let a = &self.actors[uid];
        let t = &self.actors[target];
        if self.is_mirror
            || a.side == t.side
            || !self.concealed(target)
            || (from >= 0 && self.map.tile_dist(from, t.tile) <= 1)
        {
            return true;
        }
        if a.side == 1 || a.enemy_reply {
            t.enemy_contact == EnemyContact::Revealed
        } else {
            !self.is_ai_ally(uid) || t.flags2 & FL2_PUBLIC_VIS_ROUND != 0
        }
    }

    /// An adjacent scout reveals the occupant when it actually observes the
    /// tile. An inactive scout's placement alone does not reveal it.
    pub(crate) fn observe_adjacent(&mut self, uid: usize) {
        let a = &self.actors[uid];
        if self.is_mirror || !a.alive_on_map() || a.non_combatant() {
            return;
        }
        let side = a.side;
        let enemy = side == 1 || a.enemy_reply;
        for &tile in &self.map.neighbors[a.tile as usize] {
            if tile < 0 || self.map.hides_entity[tile as usize] == 0 {
                continue;
            }
            let target = self.occ_actor[tile as usize];
            if target < 0 {
                continue;
            }
            let t = &mut self.actors[target as usize];
            if t.side == side || !t.alive_on_map() || t.non_combatant() || t.is_airborne() {
                continue;
            }
            if enemy {
                t.enemy_contact = EnemyContact::Revealed;
                if t.enemy_reply {
                    t.flags2 |= FL2_PUBLIC_VIS_ROUND;
                }
            } else {
                t.flags2 |= FL2_PUBLIC_VIS_ROUND;
            }
        }
    }

    /// Construct only the private, short-lived input to an enemy reply scorer.
    /// Reusing the player's own sight flags would both hide known opponents and
    /// let an enemy's observations leak back into player and mirror searches.
    pub(crate) fn enemy_reply_state(&self, uid: usize) -> Self {
        let mut out = self.fast_clone(0);
        out.flip_perspective();
        if !self.is_mirror {
            for i in 0..out.n_actors {
                let a = &mut out.actors[i];
                a.enemy_reply = true;
                if a.side == 0 {
                    continue;
                }
                a.flags2 &= !FL2_PUBLIC_VIS_ROUND;
                if a.alive_on_map()
                    && !a.non_combatant()
                    && (a.enemy_contact != EnemyContact::Undetected
                        || a.is_airborne()
                        || out.map.hides_entity[a.tile as usize] == 0)
                {
                    a.flags2 |= FL2_PUBLIC_VIS_ROUND;
                }
            }
            if uid < out.n_actors {
                out.observe_adjacent(uid);
            }
        }
        out
    }
}
