//! Bonuses that come and go with where a unit stands and who stands around it.
//!
//! The live properties contain them. `capture_postures` notes what the root position gives; from then on
//! `refresh_postures` adds the difference whenever units move, fall or lose their shield.

use super::*;
use crate::hex::zoc_count_at;

const MOVED_BY_PLACE: [Talent; 17] = [
    Talent::LegionDiscipline, Talent::FormerComrade, Talent::StormRift, Talent::ChainResonator, Talent::ShieldLock,
    Talent::OathRighteous, Talent::Sanctuary, Talent::Beast, Talent::GravePact,
    Talent::SharedHatred, Talent::Entrenched, Talent::SoulLink, Talent::FormidableApproach, Talent::Vanish,
    Talent::Decanus, Talent::Centurion, Talent::Legatus,
];

#[derive(Copy, Clone, Debug, Default, PartialEq)]
pub struct Posture {
    pub melee_skill: i16,
    pub ranged_skill: i16,
    pub defense: [i16; 2],
    pub resolve: i16,
    pub initiative: i16,
    /// Resolve against mental attacks only.
    pub mental: i16,
    /// `effects.pale_crusader_hq_sanctuary` holds: 5% less damage.
    pub sheltered: bool,
    /// `perk.bgp_shared_hatred`: master and pet side by side take 20% less damage.
    pub paired: bool,
    /// The grave pact's champion is near enough to take his share.
    pub warded: bool,
    /// `perk.rf_soul_link`: a friend beside takes his share.
    pub linked: bool,
    /// `effects.rf_legatus_command`: 10% more damage dealt, 10% less taken.
    pub inspired: bool,
    /// `effects.rf_decanus_command`: raising a shieldwall is free.
    pub drilled: bool,
}

/// Action points of a shieldwall nobody commands.
const SHIELDWALL_AP: i8 = 4;

impl Posture {
    fn add(&mut self, melee_skill: i16, defense: [i16; 2], resolve: i16) {
        self.melee_skill += melee_skill;
        self.defense[0] += defense[0];
        self.defense[1] += defense[1];
        self.resolve += resolve;
    }

    /// `DamageReceivedTotalMult`.
    pub fn received_mult(&self) -> f32 {
        if self.sheltered { 0.95 } else { 1.0 }
    }
}

impl FlatBattleState {
    fn neighbors_of(&self, uid: usize) -> impl Iterator<Item = &FlatActor> {
        let tile = self.actors[uid].tile;
        let air = self.actors[uid].is_airborne();
        let around = if tile >= 0 { self.map.neighbors[tile as usize] } else { [-1; 6] };
        around.into_iter().filter(|&t| t >= 0 && self.occ_actor[t as usize] >= 0)
            .map(|t| &self.actors[self.occ_actor[t as usize] as usize])
            .filter(move |a| a.alive() && usize::from(a.uid) != uid && a.is_airborne() == air)
    }

    /// `arePillarsAlive`: the Grandmaster or the Cardinal still stands.
    pub fn pillar_stands(&self, side: u8) -> bool {
        self.actors[..self.n_actors].iter().any(|a| a.side == side && a.alive() && a.talents.has(Talent::Pillar))
    }

    fn side_by_side(&self, a: &FlatActor, other: Option<u16>) -> bool {
        other.is_some_and(|i| {
            let o = &self.actors[usize::from(i)];
            o.alive_on_map() && a.same_layer(o) && self.map.tile_dist(a.tile, o.tile) == 1
        })
    }

    /// `perk.rf_entrenched`: a bow or crossbow in hand and an unengaged friend holding ground beside.
    pub fn holds_trench(&self, uid: usize) -> bool {
        let a = &self.actors[uid];
        a.is_ranged() && a.disarm_turns == 0 && self.neighbors_of(uid)
            .any(|o| o.side == a.side && o.faction == a.faction && o.has_zoc() && zoc_count_at(self, o.tile, o.side) == 0)
    }

    /// `special.rf_formidable_approach_manager`: whoever comes to stand beside an enemy is held at bay, whoever leaves is not.
    fn settle_approaches(&mut self) {
        for uid in 0..self.n_actors {
            let a = &self.actors[uid];
            if !a.talents.has(Talent::FormidableApproach) || !a.alive_on_map() {
                continue;
            }
            let now = self.neighbors_of(uid).filter(|o| o.side != a.side).fold(0u64, |m, o| m | 1 << o.uid.min(63));
            let holds = a.has_zoc() && !a.is_rooted();
            let drive = &mut self.actors[uid].talents.drive;
            drive.at_bay = if holds { drive.at_bay & now | now & !drive.near } else { 0 };
            drive.near = now;
        }
    }

    fn posture(&self, uid: usize) -> Posture {
        let a = &self.actors[uid];
        let own = &a.talents;
        let mut p = Posture::default();
        if !a.alive_on_map() {
            return p;
        }
        let everyone = &self.actors[..self.n_actors];
        if a.flags & FL_SKELETON != 0 {
            let led_by = |rank: Talent, reach: i32| everyone.iter()
                .any(|o| o.talents.has(rank) && o.side == a.side && o.alive_on_map() && self.map.tile_dist(a.tile, o.tile) <= reach);
            p.drilled = led_by(Talent::Decanus, 4);
            if led_by(Talent::Centurion, 6) {
                p.initiative += 30;
            }
            if led_by(Talent::Legatus, 8) {
                p.add(0, [0, 0], 30);
                p.inspired = true;
            }
        }
        if !own.any() {
            return p;
        }
        if own.has(Talent::LegionDiscipline) {
            let legion = self.neighbors_of(uid).filter(|o| o.side == a.side && o.is_undead()).count().min(3) as i16;
            p.add(0, [3 * legion, 0], 0);
        }
        if own.has(Talent::FormerComrade) && self.neighbors_of(uid).any(|o| o.side == a.side && !o.is_undead() && o.faction == 1) {
            p.add(0, [3, 0], 5);
        }
        if own.drive.hidden[0] {
            p.add(0, [15, 15], 0);
        }
        if own.has(Talent::StormRift) && a.hp_pct() < 0.75 {
            p.add(0, [-4, 0], 0);
            p.initiative -= 10;
        }
        if own.has(Talent::ChainResonator) && everyone.iter()
            .any(|o| o.is_chief() && o.side == a.side && o.alive_on_map() && self.map.tile_dist(a.tile, o.tile) <= 4)
        {
            p.add(5, [4, 0], 10);
        }
        if own.has(Talent::ShieldLock) && a.has_shield() {
            p.add(0, [4, 3], 0);
        }
        if own.has(Talent::OathRighteous) {
            if everyone.iter().any(|o| o.side != a.side && o.alive() && o.is_crusader_undead_target()) {
                p.add(10, [5, 5], 15);
            } else {
                p.add(-5, [-5, -5], -5);
            }
        }
        if own.has(Talent::Sanctuary) && self.pillar_stands(a.side) {
            p.add(0, [5, 5], 15);
            p.sheltered = true;
        }
        if own.has(Talent::Beast) {
            // The best master within 4 tiles lends a tenth of his own values.
            let led = everyone.iter()
                .filter(|o| o.talents.has(Talent::PackLeader) && o.side == a.side && o.alive_on_map() && self.map.tile_dist(a.tile, o.tile) <= 4)
                .map(|o| [o.effective_msk_float().floor(), o.effective_mdef(0) as f32, o.effective_bravery().floor()])
                .max_by(|x, y| x.iter().sum::<f32>().total_cmp(&y.iter().sum::<f32>()));
            if let Some(values) = led {
                let [skill, defense, resolve] = values.map(|v| (v * 0.1 + 1e-4).floor() as i16);
                p.add(skill, [defense, 0], resolve);
                p.mental += 15;
            }
            p.paired = own.master.is_some_and(|m| self.actors[usize::from(m)].talents.has(Talent::SharedHatred))
                && self.side_by_side(a, own.master);
        }
        if own.has(Talent::SharedHatred) {
            p.paired |= self.neighbors_of(uid).any(|o| o.talents.master == Some(a.uid));
        }
        if own.has(Talent::GravePact) {
            p.warded = own.champion.is_some_and(|i| {
                let o = &self.actors[usize::from(i)];
                o.alive_on_map() && self.map.tile_dist(a.tile, o.tile) <= 2
            });
        }
        if own.has(Talent::Entrenched) && own.drive.dug_in > 0 && self.holds_trench(uid) {
            let bonus = own.drive.trench();
            p.ranged_skill = bonus;
            p.add(0, [0, bonus], bonus);
        }
        // V6.3 transfers a share of the final combined HP loss, after armor and resistance.
        p.linked = !a.elem.enabled() && own.has(Talent::SoulLink)
            && self.neighbors_of(uid).any(|o| o.side == a.side && !o.talents.has(Talent::SoulLink));
        p
    }

    fn has_postures(&self) -> bool {
        self.actors[..self.n_actors].iter()
            .any(|a| a.talents.any() && a.talents.has_any(&MOVED_BY_PLACE) || a.talents.posture != Posture::default())
    }

    /// Notes what the root position gives. Combat applies the damage multipliers and the vengeance on its own, so
    /// they leave the live values.
    pub(super) fn capture_postures(&mut self, damage: bool) {
        if self.has_postures() {
            for uid in 0..self.n_actors {
                let posture = self.posture(uid);
                let near = self.neighbors_of(uid).filter(|o| o.side != self.actors[uid].side).fold(0u64, |m, o| m | 1 << o.uid.min(63));
                let a = &mut self.actors[uid];
                a.talents.posture = posture;
                a.talents.drive.near = near;
                if damage {
                    a.recv_tot /= posture.received_mult();
                    if posture.linked { a.recv_reg /= 0.6; }
                }
            }
        }
        for a in &mut self.actors[..self.n_actors] {
            a.unbake_vengeance();
        }
    }

    pub fn refresh_postures(&mut self) {
        if !self.has_postures() {
            return;
        }
        self.settle_approaches();
        let mut new = [Posture::default(); MAX_ACTORS];
        let n = self.n_actors.min(MAX_ACTORS);
        for (uid, slot) in new[..n].iter_mut().enumerate() {
            *slot = self.posture(uid);
        }
        for (a, new) in self.actors[..n].iter_mut().zip(new) {
            let old = a.talents.posture;
            if new == old || !a.alive_on_map() {
                continue;
            }
            a.talents.posture = new;
            a.add_flat_skill(new.melee_skill - old.melee_skill, new.ranged_skill - old.ranged_skill);
            a.add_flat_defense(new.defense[0] - old.defense[0], new.defense[1] - old.defense[1]);
            a.brav += new.resolve - old.resolve;
            a.mental_brav += new.mental - old.mental;
            if new.initiative != old.initiative {
                a.add_init_base(new.initiative - old.initiative);
            }
            if new.inspired != old.inspired {
                a.dmg_tot_mult *= if new.inspired { 1.1 } else { 1.0 / 1.1 };
                a.recv_tot *= if new.inspired { 0.9 } else { 1.0 / 0.9 };
            }
            if new.drilled != old.drilled {
                if let Some(slot) = a.find_skill_slot_idx(SSID_SHIELDWALL) {
                    a.skill_slots[slot].ap_cost = if new.drilled { 0 } else { SHIELDWALL_AP };
                }
            }
        }
    }
}
