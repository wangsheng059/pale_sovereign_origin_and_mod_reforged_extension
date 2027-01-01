//! Cavalry lances (`pale_lance_thrust`, `pale_lance_poke`) and the weapon their bearer keeps in the bag.
//!
//! The live packet quotes both skills as they are at the root. `FlatActor::grip_lance` turns those quotes
//! between saddle and foot, so the rest of the engine reads plain skill slots.

use super::*;
use serde_json::Value;

pub const LANCE_THRUST_SID: &str = "actives.pale_lance_thrust";
pub const LANCE_POKE_SID: &str = "actives.pale_lance_poke";

/// `M.Lance*` of `pale_sovereign/mounts.nut` (`lncR` in the packet).
#[derive(Copy, Clone, Debug, PartialEq)]
pub struct LanceRules {
    /// Gained per tile of a charge: damage, armor penetration, damage to armor.
    pub per_tile: [f32; 3],
    /// Thrust from the saddle at an adjacent enemy.
    pub close_hit: f32,
    pub close_damage: f32,
    /// Thrust and poke on foot.
    pub foot_ap: i8,
    pub foot_hit: i8,
    pub foot_damage: f32,
    pub foot_poke: f32,
}

impl Default for LanceRules {
    fn default() -> Self {
        Self {
            per_tile: [0.15, 0.05, 0.10],
            close_hit: -10.0,
            close_damage: 0.85,
            foot_ap: 1,
            foot_hit: -15,
            foot_damage: 0.65,
            foot_poke: 0.85,
        }
    }
}

impl LanceRules {
    pub fn from_json(v: &Value) -> Self {
        let base = Self::default();
        let at = |i: usize, default: f32| v[i].as_f64().map_or(default, |x| x as f32);
        Self {
            per_tile: std::array::from_fn(|i| at(i, base.per_tile[i])),
            close_hit: at(3, base.close_hit),
            close_damage: at(4, base.close_damage),
            foot_ap: at(5, base.foot_ap.into()) as i8,
            foot_hit: at(6, base.foot_hit.into()) as i8,
            foot_damage: at(7, base.foot_damage),
            foot_poke: at(8, base.foot_poke),
        }
    }
}

#[derive(Copy, Clone, Debug, Default, PartialEq)]
pub struct Lance {
    pub held: bool,
    /// Consecrated: its charge strikes the undead harder.
    pub holy: bool,
    /// Nether iron: its charge chills.
    pub nether: bool,
    /// Durability one charge costs.
    pub wear: u8,
    /// What a charge does to the shield that stops it.
    pub shield_damage: [u8; 2],
    pub condition: f32,
}

impl Lance {
    pub fn from_json(v: &Value) -> Self {
        let n = |x: &Value| x.as_f64().unwrap_or(0.0);
        Self {
            held: v.is_object(),
            holy: n(&v["h"]) != 0.0,
            nether: n(&v["n"]) != 0.0,
            wear: n(&v["w"]) as u8,
            shield_damage: [n(&v["s"][0]) as u8, n(&v["s"][1]) as u8],
            condition: n(&v["c"]) as f32,
        }
    }

    #[inline]
    pub fn is_broken(&self) -> bool {
        self.held && self.condition <= 0.0
    }
}

/// Main-hand attack of a weapon in the bag, without the saddle's action point tax.
#[derive(Copy, Clone, Debug, Default, PartialEq)]
pub struct SpareSkill {
    pub ap: i8,
    /// Unrounded, before `FatigueEffectMult` and flat extras (`skFatRaw`).
    pub fatigue: f32,
    pub hit: i8,
    pub max_r: i8,
    pub direct_pct: u8,
    pub damage_meta: u8,
    pub ignores_shield: bool,
}

/// The weapon in the bag, as the difference to the one in hand.
#[derive(Copy, Clone, Debug, Default, PartialEq)]
pub struct SpareWeapon {
    pub known: bool,
    /// Index of the same weapon in the general bag table, if present.
    pub bag_slot: Option<u8>,
    pub friendly: Option<bool>,
    pub main_damage_sum: i16,
    pub lance: Lance,
    pub damage: [i16; 2],
    pub armor_ratio: f32,
    pub direct_pct: i8,
    pub reach: i8,
    pub head: i8,
    /// Maximum fatigue: in hand a weapon weighs in full, in the bag by half.
    pub stamina: i8,
    /// Resolve of a consecrated lance.
    pub resolve: i8,
    /// Same bits as `wepM`; 9 = axe.
    pub types: u16,
    pub two_handed: bool,
    /// One attack; a lance has thrust and poke.
    pub skills: [SpareSkill; 2],
}

impl SpareWeapon {
    pub fn from_json(v: &Value) -> Self {
        let Some(gains) = v["g"].as_array() else { return Self::default() };
        let gain = |i: usize| gains.get(i).and_then(Value::as_f64).unwrap_or(0.0);
        let mut skills = [SpareSkill::default(); 2];
        for (slot, row) in skills.iter_mut().zip(v["sk"].as_array().map_or(&[][..], |a| a)) {
            let n = |i: usize| row[i].as_i64().unwrap_or(0);
            *slot = SpareSkill {
                ap: n(0) as i8,
                fatigue: row[1].as_f64().unwrap_or(0.0) as f32,
                hit: n(2) as i8,
                max_r: n(3) as i8,
                direct_pct: n(4) as u8,
                damage_meta: n(5) as u8,
                ignores_shield: n(6) != 0,
            };
        }
        Self {
            known: true,
            bag_slot: None,
            friendly: v["friendly"].as_u64().map(|f| f != 0),
            main_damage_sum: v["dmg"].as_i64().unwrap_or(0).clamp(0,2000) as i16,
            lance: Lance::from_json(&v["l"]),
            damage: [gain(0) as i16, gain(1) as i16],
            armor_ratio: gain(2) as f32,
            direct_pct: gain(3).round() as i8,
            reach: gain(4) as i8,
            head: gain(5) as i8,
            stamina: gain(6) as i8,
            resolve: gain(7) as i8,
            types: v["t"].as_u64().unwrap_or(0) as u16,
            two_handed: v["h2"].as_i64() == Some(1),
            skills,
        }
    }

    /// `AI.weaponAvgDamage` of the spare minus that of the weapon in hand.
    pub fn damage_gain(&self) -> f32 {
        f32::from(self.damage[0] + self.damage[1]) * 0.5
    }
}

const TYPE_FLAGS: [(u16, u32); 1] = [(1 << 0, FL_HAS_POLEARM_WEP)];
pub(super) const CLEAVER_BIT: u16 = 1 << 1;
pub(super) const AXE_BIT: u16 = 1 << 9;
pub(super) const TYPE_FLAGS2: [(u16, u32); 7] = [
    (1 << 2, FL2_HAS_MACE_WEP),
    (1 << 3, FL2_HAS_HAMMER_WEP),
    (1 << 4, FL2_HAS_SWORD_WEP),
    (1 << 5, FL2_HAS_SPEAR_WEP),
    (1 << 6, FL2_HAS_FLAIL_WEP),
    (1 << 7, FL2_HAS_FIREARM),
    (1 << 8, FL2_HAS_DAGGER_WEP),
];
/// Skills of a melee weapon that leave with it.
pub(super) const WEAPON_SKILLS: u64 = SK_STUN | SK_SPLIT_SHIELD | SK_RIPOSTE | SK_SPEARWALL | SK_DECAPITATE | SK_PUNCTURE | SK_HOOK
    | SK_DISARM | SK_REPEL | SK_PUMMEL | SK_AOE_SWEEP | SK_AOE_THRESH_REAP | SK_AOE_SPLIT;

fn slot_flags(skill: &SpareSkill) -> u16 {
    SSLOT_FL_ATK | SSLOT_FL_USABLE | if skill.ignores_shield { SSLOT_FL_IGNORE_SH } else { 0 }
}

impl FlatActor {
    #[inline]
    fn slot_with_meta(&self, bit: u16) -> Option<usize> {
        (0..usize::from(self.n_skill_slots).min(MAX_SKILL_SLOTS)).find(|&i| self.slot_wep_meta[i] & bit != 0)
    }

    /// Slot of the thrust; `None` without a sound lance in hand.
    #[inline]
    pub fn lance_thrust_slot(&self) -> Option<usize> {
        if self.lance.held { self.slot_with_meta(SWEP_LANCE_THRUST) } else { None }
    }

    pub fn lance_poke_slot(&self) -> Option<usize> {
        if self.lance.held { self.slot_with_meta(SWEP_LANCE_POKE) } else { None }
    }

    /// The saddle carries the thrust, a man on foot has to poke: exactly one of them is the main attack.
    fn rank_lance_skills(&mut self) {
        let riding = self.mount.riding;
        for (slot, is_main) in [(self.lance_thrust_slot(), riding), (self.lance_poke_slot(), !riding)] {
            let Some(i) = slot else { continue };
            self.skill_slots[i].ssid = if is_main { SSID_PRIMARY_MELEE } else { SSID_SECONDARY_ATTACK };
            if is_main {
                self.quote_primary(i);
            }
        }
    }

    fn quote_primary(&mut self, i: usize) {
        let slot = self.skill_slots[i];
        self.pri_ap = (slot.ap_cost as i8).max(2);
        self.pri_fat = slot.fat_cost as i8;
        self.pri_min_r = (slot.min_r as i8).max(1);
        self.pri_max_r = (slot.max_r as i8).max(1);
        self.pri_hit_b = slot.hit_bonus;
        self.ideal_range = self.pri_max_r;
    }

    /// Reprices thrust and poke for a rider who just lost or regained his mount.
    pub fn grip_lance(&mut self, rules: &LanceRules, riding: bool) {
        let scale = |pct: u8, mult: f32| (f32::from(pct) * if riding { 1.0 / mult } else { mult }).round() as u8;
        if let Some(i) = self.lance_thrust_slot() {
            let slot = &mut self.skill_slots[i];
            let sign = if riding { -1 } else { 1 };
            slot.ap_cost += sign * rules.foot_ap;
            slot.hit_bonus += sign * rules.foot_hit;
            slot.dmg_mult_pct = scale(slot.dmg_mult_pct, rules.foot_damage);
            slot.max_r = if riding { 2 } else { 1 };
        }
        if let Some(i) = self.lance_poke_slot() {
            let slot = &mut self.skill_slots[i];
            slot.dmg_mult_pct = scale(slot.dmg_mult_pct, rules.foot_poke);
        }
        self.rank_lance_skills();
    }

    /// A lance worn down to nothing stays in hand, but neither strikes nor controls the ground around it.
    pub fn wear_lance(&mut self, amount: f32) {
        if !self.lance.held || self.lance.condition <= 0.0 || amount <= 0.0 {
            return;
        }
        self.lance.condition = (self.lance.condition - amount).max(0.0);
        if self.lance.condition <= 0.0 {
            self.drop_main_attacks();
        }
    }

    /// Reads `lnc` and `spr`, after the skill slots are known.
    pub fn load_lance(&mut self, v: &Value) {
        self.lance = Lance::from_json(&v["lnc"]);
        self.spare = SpareWeapon::from_json(&v["spr"]);
        if self.spare.known {
            // Old boards lack instance IDs. Only infer a slot when its family is unique.
            let instance = &v["spr"]["id"];
            let id = instance.as_i64().or_else(|| instance.as_str()?.parse::<i64>().ok());
            let mut matching = self.bag_weapons[..usize::from(self.n_bag_weapons)].iter().enumerate()
                .filter(|(i,w)| id.map_or_else(
                    || w.is_melee() && self.spare.types != 0 && w.make & 0x3ff == self.spare.types,
                    |n| v["bagSlots"][*i][15].as_i64() == Some(n)));
            if let Some((i,_)) = matching.next() {
                if matching.next().is_none() { self.spare.bag_slot = Some(i as u8); }
            }
        }
        self.swapped_round = v["lncSw"].as_u64().unwrap_or(0) as u16;
        if self.lance.is_broken() {
            self.drop_main_attacks();
        } else if self.lance.held {
            self.rank_lance_skills();
        }
    }

    fn drop_main_attacks(&mut self) {
        for i in 0..usize::from(self.n_skill_slots).min(MAX_SKILL_SLOTS) {
            if self.hand_skill(i) {
                self.skill_slots[i] = SkillSlot::default();
                self.slot_dmg_meta[i] = 0;
                self.slot_wep_meta[i] = 0;
            }
        }
        self.skills &= !(SK_PRIMARY_MELEE | WEAPON_SKILLS);
        self.live_spear_zero_baked = 0;
    }

    /// Another weapon comes out of the bag by the general swap rules, which know no way back to the lance.
    pub fn stow_lance(&mut self) {
        if self.lance.held {
            self.drop_main_attacks();
            self.lance = Lance::default();
            self.spare = SpareWeapon::default();
        }
    }

    pub(crate) fn is_main_attack(&self, i: usize) -> bool {
        self.skill_slots[i].flags & SSLOT_FL_ATK != 0 && self.slot_dmg_meta[i] & SDMG_IS_WEAPON != 0
            && self.slot_wep_meta[i] & SWEP_OFFHAND_ITEM == 0
    }

    pub(crate) fn weapon_types(&self) -> u16 {
        let mut out = TYPE_FLAGS2.iter().filter(|(_, flag)| self.flags2 & flag != 0).fold(0, |m, (bit, _)| m | bit);
        out |= TYPE_FLAGS.iter().filter(|(_, flag)| self.flags & flag != 0).fold(0, |m, (bit, _)| m | bit);
        if self.flags & FL_HAS_CLEAVER_WEP != 0 { out |= CLEAVER_BIT; }
        if self.wep_is_axe != 0 { out |= AXE_BIT; }
        out
    }

    /// Weapon in hand and weapon in the bag trade places. The caller pays the action points.
    pub fn draw_spare(&mut self, rules: &LanceRules) {
        let new = self.spare;
        if !new.known {
            return;
        }
        let riding = self.mount.riding;
        let tax = i8::from(riding && !self.mount.has_perk(HORSE_COMBAT));
        self.set_double_grip(false);
        if self.lance.held && !riding {
            self.grip_lance(rules, true);
        }
        let old_slots = if self.lance.held {
            [self.lance_thrust_slot(), self.lance_poke_slot()]
        } else {
            [self.primary_attack_slot_idx(), None]
        };
        let mut old = SpareWeapon {
            known: true,
            bag_slot: new.bag_slot,
            friendly: new.friendly,
            main_damage_sum: if new.main_damage_sum > 0 {
                new.main_damage_sum.saturating_add(new.damage[0]).saturating_add(new.damage[1])
            } else {0},
            lance: self.lance,
            damage: [-new.damage[0], -new.damage[1]],
            armor_ratio: 1.0 / new.armor_ratio.max(0.01),
            direct_pct: -new.direct_pct,
            reach: -new.reach,
            head: -new.head,
            stamina: -new.stamina,
            resolve: -new.resolve,
            types: self.weapon_types(),
            two_handed: self.is_2h(),
            skills: [SpareSkill::default(); 2],
        };
        for (skill, i) in old.skills.iter_mut().zip(old_slots) {
            let Some(i) = i else { continue };
            let slot = self.skill_slots[i];
            *skill = SpareSkill {
                ap: slot.ap_cost as i8 - tax,
                fatigue: if self.slot_fat_raw[i] >= 0.0 { self.slot_fat_raw[i] } else { slot.fat_cost.into() },
                hit: slot.hit_bonus,
                max_r: slot.max_r as i8,
                direct_pct: slot.dir_mult_pct,
                damage_meta: self.slot_dmg_meta[i],
                ignores_shield: slot.flags & SSLOT_FL_IGNORE_SH != 0,
            };
        }
        if let Some(j) = new.bag_slot.map(usize::from).filter(|&j| j < usize::from(self.n_bag_weapons)) {
            self.change_hand_grant(j);
            self.bag_weapons[j] = self.weapon_in_hand();
            std::mem::swap(&mut self.elem.weapon, &mut self.elem.bag[j]);
        } else {
            // A legacy pair may not have a matching entry among the two general slots.
            self.elem.weapon = ChannelWeapon::default();
        }
        self.elem.oil_used = false;
        self.drop_main_attacks();
        self.spare = old;
        self.lance = new.lance;
        for (bit, flag) in TYPE_FLAGS2 {
            if new.types & bit != 0 { self.flags2 |= flag } else { self.flags2 &= !flag }
        }
        self.flags &= !(FL_HAS_POLEARM_WEP | FL_HAS_CLEAVER_WEP | FL_IS_2H);
        if new.types & 1 != 0 { self.flags |= FL_HAS_POLEARM_WEP; }
        if new.types & CLEAVER_BIT != 0 { self.flags |= FL_HAS_CLEAVER_WEP; }
        if new.two_handed { self.flags |= FL_IS_2H; }
        self.flags2 &= !FL2_FENCING_SWORD;
        self.wep_is_axe = u8::from(new.types & AXE_BIT != 0);
        self.dmg_min = (self.dmg_min + new.damage[0]).max(1);
        self.dmg_max = (self.dmg_max + new.damage[1]).max(self.dmg_min);
        self.arm_mult *= new.armor_ratio;
        self.dir_add += f32::from(new.direct_pct) * 0.01;
        self.wep_dir_add_pct += new.direct_pct;
        self.reach += new.reach;
        self.wep_reach += new.reach;
        if self.raw_reach >= 0 { self.raw_reach += new.reach; }
        self.head_chance += i16::from(new.head);
        self.wep_head_add += new.head;
        self.shift_stamina(new.stamina.into());
        self.brav += i16::from(new.resolve);
        self.pri_is_pierce = u8::from(new.skills[0].damage_meta & SDMG_PIERCING != 0);
        self.pri_is_axe_chop = self.wep_is_axe;
        self.pri_is_overhead = 0;
        self.pri_is_split_man = 0;
        self.pri_is_cascade = false;
        let roles = if new.lance.held { [SWEP_LANCE_THRUST, SWEP_LANCE_POKE] } else { [0, 0] };
        let family = new.types >> 9 & 1 | (new.types >> 1 & 1) << 1; // SWEP_AXE, SWEP_CLEAVER
        for (n, (skill, role)) in new.skills.iter().zip(roles).enumerate() {
            if skill.ap <= 0 {
                continue;
            }
            let Some(i) = self.free_slot() else { continue };
            self.skill_slots[i] = SkillSlot {
                ssid: if n == 0 { SSID_PRIMARY_MELEE } else { SSID_SECONDARY_ATTACK },
                ap_cost: skill.ap + tax,
                fat_cost: 0,
                min_r: 1,
                max_r: skill.max_r,
                hit_bonus: skill.hit,
                dmg_mult_pct: 100,
                arm_mult_pct: 0,
                flags: slot_flags(skill),
                dir_mult_pct: skill.direct_pct,
                sec_flags: 0,
            };
            self.elem.skills[i] = ChannelRule::Physical;
            self.slot_dmg_meta[i] = skill.damage_meta;
            // The first blow of a one-handed hammer or of a polehammer.
            let heavy = n == 0 && skill.damage_meta & SDMG_WEP_HAMMER != 0 && (!new.two_handed || new.types & 1 != 0);
            self.slot_wep_meta[i] = role | family | if heavy { SWEP_MIN_TEN } else { 0 };
            self.slot_base_ap[i] = skill.ap;
            self.slot_fat_add[i] = self.skill_fat_add;
            self.slot_fat_raw[i] = skill.fatigue;
            self.price_fatigue(i);
            self.slot_dist[i] = 0;
            if n == 0 {
                self.quote_primary(i);
                self.dir_mult = f32::from(skill.direct_pct) * 0.01;
            }
        }
        self.skills |= SK_PRIMARY_MELEE;
        if new.bag_slot.is_some_and(|j| j < self.n_bag_weapons) {
            self.finish_hand_grant(false);
        } else {
            self.tac_abil_mask &= !(TAC_RF_BEARDED_BLADE | TAC_HOOK_SHIELD);
        }
        if self.lance.held && !riding {
            self.grip_lance(rules, false);
        }
        self.set_double_grip(true);
        if self.perks & PERK_QUICK_HANDS != 0 {
            self.quick_hands_spent = 1;
        }
        self.talents.empty_hands();
        self.sim_swapped_in_turn = 1;
        self.passing_step_ready = 0;
        self.double_strike_active = 0;
        self.break_rhythm();
        self.deep_cuts_target_uid = -1;
        self.effects2 &= !EFF2_BEARDED_BLADE;
        self.whirling_death_stacks = 0;
    }

    fn free_slot(&mut self) -> Option<usize> {
        let n = usize::from(self.n_skill_slots).min(MAX_SKILL_SLOTS);
        if let Some(i) = (0..n).find(|&i| self.skill_slots[i].ssid == SSID_NONE) {
            return Some(i);
        }
        (n < MAX_SKILL_SLOTS).then(|| {
            self.n_skill_slots += 1;
            n
        })
    }

    /// `special.double_grip`: a one-handed melee weapon and an empty off hand. Lances never have it.
    pub fn set_double_grip(&mut self, on: bool) {
        let gained = self.flags2 & FL2_GAINED_DOUBLE_GRIP != 0;
        if on {
            if gained || self.lance.held || self.has_offhand() || self.is_2h() || self.is_ranged() || self.pri_is_wep == 0 {
                return;
            }
            self.flags2 |= FL2_GAINED_DOUBLE_GRIP;
            let (mult, direct, head) = self.double_grip_of_weapon();
            self.melee_mult *= mult;
            self.dir_add += direct;
            self.head_chance += head as i16;
            let (reach, ease) = self.double_grip_handling();
            self.reach += reach;
            self.ease_weapon_skills(ease);
        } else {
            let (mult, direct, head) = self.double_grip_bonuses();
            self.melee_mult /= mult;
            self.dir_add -= direct;
            self.head_chance -= head as i16;
            if gained || mult != 1.0 || direct != 0.0 {
                let (reach, ease) = self.double_grip_handling();
                self.reach -= reach;
                self.ease_weapon_skills(1.0 / ease);
            }
            self.flags2 &= !FL2_GAINED_DOUBLE_GRIP;
        }
    }

    /// `getFatigueCost` of a slot with a known unrounded price, at the root's fatigue effects.
    pub(crate) fn price_fatigue(&mut self, i: usize) {
        let raw = f64::from(self.slot_fat_raw[i]) * f64::from(self.root_fat_effect) + f64::from(self.slot_fat_add[i]);
        self.skill_slots[i].fat_cost = ((raw * 10.0).round() / 10.0).ceil().max(0.0) as _;
    }

    /// Double-gripped swords, hammers and cleavers tire less.
    fn ease_weapon_skills(&mut self, factor: f32) {
        if factor == 1.0 {
            return;
        }
        for i in 0..usize::from(self.n_skill_slots).min(MAX_SKILL_SLOTS) {
            if self.is_main_attack(i) && self.slot_fat_raw[i] >= 0.0 {
                self.slot_fat_raw[i] *= factor;
                self.price_fatigue(i);
                if self.skill_slots[i].ssid == SSID_PRIMARY_MELEE {
                    self.pri_fat = self.skill_slots[i].fat_cost as i8;
                }
            }
        }
    }

    /// Weight taken off (positive) or put on the bearer.
    fn shift_stamina(&mut self, gain: i16) {
        self.init_loss = (self.init_loss - f32::from(gain)).max(0.0);
        if !self.has_fixed_stamina() {
            let before = self.whole_stamina();
            self.stamina += f32::from(gain);
            self.fat_max += self.whole_stamina() - before;
        }
    }

    pub fn has_offhand(&self) -> bool {
        self.has_shield() || self.flags2 & FL2_HAS_OFFHAND_NET != 0
    }

    /// The net leaves the hand, and with it the reach that `perk.rf_trip_artist` makes of it.
    pub fn let_go_of_net(&mut self) {
        if self.flags2 & FL2_HAS_OFFHAND_NET != 0 && self.talents.has(Talent::TripArtist) {
            self.reach -= (4 - self.wep_reach).max(0);
        }
        self.flags2 &= !FL2_HAS_OFFHAND_NET;
        self.skills &= !SK_THROW_NET;
        self.tac_abil_mask &= !TAC_RF_NET_PULL;
        // Keep all other slot numbers stable for the live target masks.
        for i in 0..usize::from(self.n_skill_slots).min(MAX_SKILL_SLOTS) {
            if matches!(self.skill_slots[i].ssid, SSID_THROW_NET | SSID_RF_NET_PULL) {
                self.skill_slots[i] = SkillSlot::default();
                self.slot_wep_meta[i] = 0;
                self.slot_dmg_meta[i] = 0;
            }
        }
    }

    /// The shield broke or the net flew: its weight is off the rider and his mount.
    pub fn lose_offhand(&mut self) {
        let weight = -i16::from(self.offhand_stam_mod.min(0));
        self.offhand_stam_mod = 0;
        self.shift_stamina(weight);
        self.mount.carry(-weight);
        self.set_double_grip(true);
    }
}
