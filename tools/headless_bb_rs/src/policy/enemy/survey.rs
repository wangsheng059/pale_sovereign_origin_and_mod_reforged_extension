//! What a rider knows of the field when he plans his turn (`openCache` and `profileFoes` of `mounts_ai_tactics.nut`).

use super::strike::{can_couch_a_charge, hurt, is_backliner, target_value};
use crate::combat::{charge_price, AttackProfile};
use crate::hex::zoc_count_at_layer;
use crate::state::*;

/// Chance that a free fighter walks up to the rider; with another target closer to him; after standing still.
pub(super) const PURSUE: f32 = 0.90;
pub(super) const PURSUE_OTHER: f32 = 0.35;
pub(super) const PURSUE_IDLE: f32 = 0.12;

#[derive(Clone, Debug)]
pub(super) struct Foe {
    pub uid: usize,
    pub tile: i16,
    pub fleeing: bool,
    pub ranged: bool,
    /// Tied down by someone other than the rider.
    pub held: bool,
    /// Can walk where he likes and hold who he meets.
    pub free: bool,
    /// Chance that he comes for the rider before the rider's next turn.
    pub pursue: f32,
    pub nearest_ally: i32,
    pub walk: i32,
    pub reach: i32,
    pub swing_ap: i16,
    weight: std::cell::OnceCell<f32>,
    pub backliner: bool,
}

impl Foe {
    // A survey belongs to just one decision. Ranged riders, an immediate
    // blow and paths rejected on geometry often need no approach weights.
    pub fn weight(&self, b: &FlatBattleState, uid: usize) -> f32 {
        *self.weight.get_or_init(|| {
            let swing = AttackProfile::reaction_of(&b.actors[uid]);
            let hit = hurt(b, uid, self.uid, &swing);
            let mut weight = (0.45 + target_value(b, self.uid, &hit) * 0.5).clamp(0.25, 1.2);
            if self.backliner { weight += 0.25; }
            if self.fleeing { weight *= 0.4; }
            if !self.held && is_bracing(&b.actors[self.uid]) { weight *= 0.7; }
            weight
        })
    }
}

#[derive(Copy, Clone, Debug)]
pub(super) struct Ally {
    pub uid: usize,
    pub tile: i16,
    pub walker: bool,
    pub ranged: bool,
}

pub(super) struct Survey {
    pub foes: Vec<Foe>,
    pub allies: Vec<Ally>,
    /// Allies are fighting already.
    pub contact: bool,
    /// The line on foot stands, has not met the enemy, and the rider can still afford to wait for it.
    pub line_holds: bool,
}

/// `AI.actsBeforeNextTurn`.
pub(super) fn acts_before(b: &FlatBattleState, foe: usize, uid: usize) -> bool {
    let (t, a) = (&b.actors[foe], &b.actors[uid]);
    t.is_turn_done == 0 || t.effective_initiative() > a.effective_initiative()
}

/// `AI.isHeldByOthers`.
pub(super) fn is_held(b: &FlatBattleState, foe: usize, uid: usize) -> bool {
    let t = &b.actors[foe];
    let air = t.is_airborne();
    b.map.neighbors[t.tile as usize].iter().filter(|&&n| n >= 0).any(|&n| {
        let o = b.occ_actor[n as usize];
        o >= 0
            && o as usize != uid
            && b.actors[o as usize].side != t.side
            && b.actors[o as usize].is_airborne() == air
            && b.actors[o as usize].has_zoc()
            && (air || (b.map.levels[n as usize] - b.map.levels[t.tile as usize]).abs() <= 1)
    })
}

/// `AI.getWalkTiles`: level tiles he can cover in one turn.
fn walk_tiles(a: &FlatActor) -> i32 {
    let rested = |max: i16, used: i16, back: i16| max - (used - back).max(0);
    let fatigue = if a.mount.riding {
        rested(a.mount.fat_max, a.mount.fat, a.mount.fat_rec)
    } else if a.uses_fatigue() {
        rested(a.fat_max, a.fat, a.fat_rec)
    } else {
        i16::MAX
    };
    i32::from((a.ap_max / 2).min(fatigue / 2).max(0))
}

impl Survey {
    pub fn of(b: &FlatBattleState, uid: usize) -> Self {
        let me = &b.actors[uid];
        let allies: Vec<Ally> = (0..b.n_actors).filter(|&o| o != uid).filter_map(|o| {
            let a = &b.actors[o];
            (a.side == me.side && a.alive_on_map() && !a.non_combatant())
                .then(|| Ally { uid: o, tile: a.tile, walker: !a.mount.is_cavalry(), ranged: a.is_ranged() })
        }).collect();
        let mut foes = Vec::new();
        for o in 0..b.n_actors {
            let t = &b.actors[o];
            if t.side == me.side || !t.alive_on_map() || t.non_combatant() || !b.tracks_foe(uid, o) {
                continue;
            }
            foes.push(profile(b, uid, o, &allies));
        }
        let mut out = Self { foes, allies, contact: false, line_holds: false };
        out.read_line(b, uid);
        out
    }

    /// `AI.openCache` for the contact, `AI.isLineHolding` for the rest.
    fn read_line(&mut self, b: &FlatBattleState, uid: usize) {
        let stands = |a: &&Ally| !a.ranged && b.actors[a.uid].morale != MORALE_FLEEING;
        // Fighters on foot reach over a tile, so two tiles already are a fight for them.
        let meets = |a: &Ally| self.foes.iter().any(|f| b.map.tile_dist(a.tile, f.tile) <= if a.walker { 2 } else { 1 });
        let walkers_meet = self.allies.iter().filter(stands).any(|a| a.walker && meets(a));
        self.contact = walkers_meet || self.allies.iter().filter(stands).any(meets);
        let line = self.allies.iter().filter(stands).filter(|a| a.walker).count();
        if line < 2 || walkers_meet {
            return;
        }
        let fighters = || self.foes.iter().filter(|f| !f.ranged && !f.fleeing);
        let total = fighters().count();
        let moving = fighters().filter(|f| !b.actors[f.uid].stood_still).count();
        let patience = if total > 0 && moving * 2 >= total { 4 } else { 2 };
        self.line_holds = b.actors[uid].mount.idle_rounds(b.round) < patience;
    }

    /// `AI.getLineGap`: how far a tile lies ahead of the waiting line.
    pub fn line_gap(&self, b: &FlatBattleState, tile: i16) -> f32 {
        if !self.line_holds {
            return 0.0;
        }
        let nearest = self.allies.iter().filter(|a| a.walker && !a.ranged).map(|a| b.map.tile_dist(a.tile, tile)).min().unwrap_or(99);
        (nearest - 3).clamp(0, 4) as f32
    }

    pub fn ally_distance(&self, b: &FlatBattleState, tile: i16) -> i32 {
        self.allies.iter().map(|a| b.map.tile_dist(a.tile, tile)).min().unwrap_or(99)
    }

    /// `AI.countUnsupported`: fighters around a landing tile whom nobody of ours could take off the rider.
    pub fn unsupported(&self, b: &FlatBattleState, tile: i16) -> f32 {
        let threats = self.foes.iter()
            .filter(|f| !f.fleeing && !f.ranged && !f.held && b.map.tile_dist(tile, f.tile) <= 2).count() as i32;
        let support = self.allies.iter()
            .filter(|a| b.map.tile_dist(a.tile, tile) <= 2 || can_follow(b, a.uid, tile)).count() as i32;
        (threats - 1 - support).max(0) as f32
    }
}

/// Another rider who can still charge to about this place this round.
pub(super) fn can_follow(b: &FlatBattleState, rider: usize, tile: i16) -> bool {
    let a = &b.actors[rider];
    can_couch_a_charge(a) && a.is_turn_done == 0 && a.mount.cooldown == 0
        && b.map.tile_dist(a.tile, tile) <= i32::from(a.mount.charge.range) + 2
        && zoc_count_at_layer(b, a.tile, a.side, a.is_airborne()) == 0
}

/// `M.isBracing` for the weight of a target.
pub(super) fn is_bracing(a: &FlatActor) -> bool {
    !a.mount.is_cavalry() && !a.is_ranged() && !a.lance.held && a.disarm_turns == 0
        && (a.flags2 & FL2_HAS_SPEAR_WEP != 0 || a.flags & FL_HAS_POLEARM_WEP != 0)
}

fn profile(b: &FlatBattleState, uid: usize, foe: usize, allies: &[Ally]) -> Foe {
    let t = &b.actors[foe];
    let fleeing = t.morale == MORALE_FLEEING;
    let ranged = t.is_ranged();
    let held = is_held(b, foe, uid);
    let free = !fleeing && !ranged && !held && !t.is_rooted() && !t.is_stunned() && t.has_zoc();
    let pursue = match () {
        _ if !free || !acts_before(b, foe, uid) => 0.0,
        _ if t.stood_still => PURSUE_IDLE,
        _ => PURSUE,
    };
    let backliner = is_backliner(t);
    // `AI.getTargetWeight`.
    Foe {
        uid: foe, tile: t.tile, fleeing, ranged, held, free, pursue, weight: std::cell::OnceCell::new(), backliner,
        nearest_ally: allies.iter().map(|a| b.map.tile_dist(a.tile, t.tile)).min().unwrap_or(99),
        walk: if free { walk_tiles(t) } else { 0 },
        reach: if !ranged && t.pri_max_r >= 2 { 2 } else { 1 },
        swing_ap: AttackProfile::reaction_of(t).ap_cost.max(1),
    }
}

/// `AI.getChargeOutlook`: whether and how far he can charge on his next turn.
#[derive(Copy, Clone, Debug, Default)]
pub(super) struct Outlook {
    pub ready: bool,
    pub range: i32,
    /// Steps he could still take before that charge.
    pub steps: i32,
    /// Rider action points, rider fatigue, mount fatigue.
    pub cost: (i16, i16, i16),
}

impl Outlook {
    /// `fatigue` and `mount_fatigue`: what this turn is still going to cost.
    pub fn of(b: &FlatBattleState, uid: usize, fatigue: i16, mount_fatigue: i16) -> Self {
        let a = &b.actors[uid];
        let m = &a.mount;
        let none = Self::default();
        if !m.riding || a.is_ranged() || m.cooldown > 1 {
            return none;
        }
        let Some(cost) = charge_price(b, uid, false) else { return none };
        let rested = (a.fat + fatigue - a.fat_rec).max(0);
        let mount_left = m.fat_max - (m.fat + mount_fatigue - m.fat_rec).max(0) - cost.2;
        if a.uses_fatigue() && a.fat_max - rested < cost.1 || mount_left < 0 || a.ap_max < cost.0 {
            return none;
        }
        let mut budget = a.ap_max - cost.0;
        if m.light {
            budget += (budget / 2).min(2);
        }
        Self { ready: true, range: m.charge.range.into(), steps: i32::from((budget / 2).min(mount_left / 2).clamp(0, 3)), cost }
    }

    /// `AI.getBandValue`: how good a run `distance` tiles away from the target will be (1 = the longest).
    pub fn band(&self, distance: i32) -> f32 {
        if distance < 3 || distance > self.range + 1 + self.steps {
            return 0.0;
        }
        let len = self.range.min(distance - 1);
        0.45 + 0.55 * (len - 1) as f32 / (self.range - 1).max(1) as f32
    }
}

/// `AI.hasNegativeTile`.
pub(super) fn is_bad_tile(b: &FlatBattleState, uid: usize, tile: i16) -> bool {
    let a = &b.actors[uid];
    crate::policy::frontier_skills::exposure::harmful_ground(b, a, tile)
        || !a.is_airborne() && !a.front.has(crate::state::frontier::BOG) && b.field.muddy(tile,b.round)
}
