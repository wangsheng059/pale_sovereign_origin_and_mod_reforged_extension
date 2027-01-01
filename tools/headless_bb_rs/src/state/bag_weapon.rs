//! An enemy trades the weapon in hand for one in the bag. The skills of the stowed weapon stay in their slots,
//! hidden under `SSID_NONE`, until it is drawn again.

use super::lance::{AXE_BIT, CLEAVER_BIT, TYPE_FLAGS2, WEAPON_SKILLS};
use super::*;

/// `BagWeaponSlot::make`: weapon types as in `wepM` with 9 = axe, and above them the reach plus one.
const TYPE_BITS: u16 = 0x3FF;
const REACH_SHIFT: u16 = 10;
/// Reach of a weapon the client told nothing about: daggers have 1, most one-handed weapons 3.
const DAGGER_REACH: i8 = 1;
const SIDEARM_REACH: i8 = 3;

const HAND_SKILLS: u64 = WEAPON_SKILLS | SK_KNOCK_BACK | SK_PRIMARY_MELEE | SK_PRIMARY_RANGED | SK_FIRE_HANDGONNE | SK_RELOAD
    | SK_AIMED_SHOT | SK_TAKE_AIM | SK_ARROW_KNEE;

const SKILL_OF_SLOT: [(u8, u64); 22] = [
    (SSID_PRIMARY_MELEE, SK_PRIMARY_MELEE),
    (SSID_SPLIT_MAN, SK_PRIMARY_MELEE),
    (SSID_PRIMARY_RANGED, SK_PRIMARY_RANGED),
    (SSID_FIRE_HANDGONNE, SK_FIRE_HANDGONNE),
    (SSID_RELOAD, SK_RELOAD),
    (SSID_RELOAD_HANDGONNE, SK_RELOAD),
    (SSID_AIMED_SHOT, SK_AIMED_SHOT),
    (SSID_TAKE_AIM, SK_TAKE_AIM),
    (SSID_ARROW_KNEE, SK_ARROW_KNEE),
    (SSID_STUN, SK_STUN),
    (SSID_SPLIT_SHIELD, SK_SPLIT_SHIELD),
    (SSID_RIPOSTE, SK_RIPOSTE),
    (SSID_SPEARWALL, SK_SPEARWALL),
    (SSID_DECAPITATE, SK_DECAPITATE),
    (SSID_PUNCTURE, SK_PUNCTURE),
    (SSID_HOOK, SK_HOOK),
    (SSID_DISARM, SK_DISARM),
    (SSID_KNOCK_BACK, SK_KNOCK_BACK),
    (SSID_REPEL, SK_KNOCK_BACK | SK_REPEL),
    (SSID_PUMMEL, SK_KNOCK_BACK | SK_PUMMEL),
    (SSID_AOE_SWEEP, SK_AOE_SWEEP),
    (SSID_AOE_SPLIT, SK_AOE_SPLIT),
];

impl BagWeaponSlot {
    pub fn make_of(types: u16, reach: Option<i8>) -> u16 {
        types & TYPE_BITS | reach.map_or(0, |r| (r.clamp(0, 62) as u16 + 1) << REACH_SHIFT)
    }

    fn types(&self) -> u16 {
        let told = self.make & TYPE_BITS;
        if told != 0 {
            return told;
        }
        match self.kind {
            BAG_WEP_REACH_2H => 1,
            BAG_WEP_WHIP => 1 << 1,
            BAG_WEP_HANDGONNE => 1 << 7,
            BAG_WEP_DAGGER => 1 << 8,
            _ => 0,
        }
    }

    fn reach(&self) -> i8 {
        match self.make >> REACH_SHIFT {
            0 if self.flags & BAG_FL_RANGED != 0 => 0,
            0 if self.kind == BAG_WEP_DAGGER => DAGGER_REACH,
            0 => SIDEARM_REACH,
            told => (told - 1) as i8,
        }
    }

    pub(crate) fn damage_meta(&self) -> u8 {
        const BLUNT_TYPES: u16 = 1 << 2 | 1 << 3 | 1 << 6;
        const PIERCING_TYPES: u16 = 1 << 5 | 1 << 7 | 1 << 8;
        let types = self.types();
        let kind = if types & BLUNT_TYPES != 0 {
            SDMG_BLUNT
        } else if types & PIERCING_TYPES != 0 || self.kind == BAG_WEP_THROWING && types & AXE_BIT == 0 {
            SDMG_PIERCING
        } else {
            SDMG_CUTTING
        };
        let family = if types & 1 << 4 != 0 { SDMG_WEP_SWORD } else { 0 } | if types & 1 << 3 != 0 { SDMG_WEP_HAMMER } else { 0 };
        SDMG_KNOWN | SDMG_IS_WEAPON | kind | family
    }

    /// `AdditionalAccuracy` of throwing weapons, which the client does not quote for a bag.
    pub(crate) fn hit(&self) -> i8 {
        match self.kind {
            BAG_WEP_THROWING if self.hit_bonus == 0 => if self.types() & AXE_BIT != 0 { 15 } else { 20 },
            _ => self.hit_bonus,
        }
    }

    pub fn can_shoot(&self) -> bool {
        self.flags & BAG_FL_RANGED != 0 && self.ammo > 0
    }

    pub fn is_melee(&self) -> bool {
        self.kind != BAG_WEP_EMPTY && self.flags & BAG_FL_RANGED == 0
    }

    #[inline]
    pub fn is_throwing_spear(&self) -> bool {
        self.kind == BAG_WEP_THROWING && (self.flags & BAG_FL_SHIELD_BREAK) != 0
    }

    #[inline]
    pub fn is_anti_cav_throwing(&self) -> bool {
        self.kind == BAG_WEP_THROWING && (self.is_throwing_spear() || (self.damage_meta() & SDMG_PIERCING) != 0)
    }
}

impl FlatActor {
    #[inline]
    pub fn has_equipped_throw_spear(&self) -> bool {
        (0..usize::from(self.n_skill_slots).min(MAX_SKILL_SLOTS))
            .any(|i| self.skill_slots[i].ssid != SSID_NONE && (self.skill_slots[i].sec_flags16() & SEC_FL_SHIELD_BREAK) != 0)
    }

    pub(super) fn weapon_in_hand(&self) -> BagWeaponSlot {
        let ranged = self.is_ranged();
        let sh_break = self.has_equipped_throw_spear();
        let has = |flag: u32, bit: u8| if self.flags & flag != 0 { bit } else { 0 };
        BagWeaponSlot {
            kind: if self.flags2 & FL2_HAS_FIREARM != 0 {
                BAG_WEP_HANDGONNE
            } else if self.flags & FL_IS_THROW != 0 || sh_break {
                BAG_WEP_THROWING
            } else if self.flags2 & FL2_HAS_DAGGER_WEP != 0 {
                BAG_WEP_DAGGER
            } else if self.flags & FL_HAS_POLEARM_WEP != 0 {
                BAG_WEP_REACH_2H
            } else {
                BAG_WEP_OTHER_MELEE
            },
            ap_cost: self.pri_ap,
            fat_cost: self.pri_fat,
            min_r: self.pri_min_r.max(1) as u8,
            max_r: self.pri_max_r.max(1) as u8,
            hit_bonus: self.pri_hit_b,
            dmg_min: self.dmg_min,
            dmg_max: self.dmg_max,
            arm_mult_pct: (self.arm_mult * 100.0).round().clamp(0.0, 255.0) as u8,
            dir_mult_pct: (self.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
            ammo: self.ammo.max(0) as u8,
            flags: has(FL_IS_2H, BAG_FL_2H) | has(FL_IS_LOADED, BAG_FL_LOADED) | has(FL_IS_BOW, BAG_FL_BOW)
                | has(FL_IS_XBOW, BAG_FL_XBOW) | if ranged { BAG_FL_RANGED } else { 0 }
                | if sh_break { BAG_FL_SHIELD_BREAK } else { 0 },
            make: BagWeaponSlot::make_of(self.weapon_types(), Some(self.wep_reach)),
        }
    }

    /// Hides the skills of the weapon in hand and shows those of the stowed one; `false` if there were none.
    fn trade_skills(&mut self) -> bool {
        let mut shown = false;
        for i in 0..usize::from(self.n_skill_slots).min(MAX_SKILL_SLOTS) {
            let slot = &mut self.skill_slots[i];
            if slot.ssid == SSID_NONE {
                if slot.flags & SSLOT_FL_LIVE_CHECKED != 0 {
                    slot.ssid = self.slot_base_ap[i] as u8;
                    self.slot_base_ap[i] = slot.ap_cost;
                    shown = true;
                }
            } else if self.hand_skill(i) {
                let slot = &mut self.skill_slots[i];
                self.slot_base_ap[i] = slot.ssid as i8;
                slot.ssid = SSID_NONE;
                slot.flags |= SSLOT_FL_LIVE_CHECKED | SSLOT_FL_USABLE;
            }
        }
        shown
    }

    fn push_only_attack(&mut self, w: &BagWeaponSlot) {
        let ranged = w.flags & BAG_FL_RANGED != 0;
        let n = usize::from(self.n_skill_slots);
        // An actor with every slot in use gives up the last of the stowed ones.
        let i = if n < MAX_SKILL_SLOTS {
            self.n_skill_slots += 1;
            n
        } else {
            (0..MAX_SKILL_SLOTS).rev().find(|&i| self.skill_slots[i].ssid == SSID_NONE).unwrap_or(MAX_SKILL_SLOTS - 1)
        };
        self.skill_slots[i] = SkillSlot {
            ssid: if w.kind == BAG_WEP_HANDGONNE { SSID_FIRE_HANDGONNE }
                else if ranged { SSID_PRIMARY_RANGED } else { SSID_PRIMARY_MELEE },
            ap_cost: w.ap_cost,
            fat_cost: w.fat_cost,
            min_r: w.min_r as i8,
            max_r: w.max_r as i8,
            hit_bonus: w.hit(),
            dmg_mult_pct: 100,
            arm_mult_pct: 0,
            flags: SSLOT_FL_ATK | SSLOT_FL_USABLE | SSLOT_FL_LIVE_CHECKED | if ranged { SSLOT_FL_RANGED } else { 0 }
                | if w.kind == BAG_WEP_HANDGONNE { SSLOT_FL_AOE } else { 0 },
            dir_mult_pct: w.dir_mult_pct,
            sec_flags: 0,
        }.with_sec_flags16(if w.is_throwing_spear() { SEC_FL_SHIELD_BREAK } else { 0 });
        self.elem.skills[i] = super::ChannelRule::Physical;
        self.slot_dmg_meta[i] = w.damage_meta();
        let types = w.types();
        self.slot_wep_meta[i] = types >> 9 & 1 | (types >> 1 & 1) << 1;
        self.slot_base_ap[i] = w.ap_cost;
        self.slot_fat_add[i] = self.skill_fat_add;
        self.slot_fat_raw[i] = -1.0;
        self.slot_dist[i] = DIST_UNKNOWN;
    }

    /// Weapon in hand and bag weapon `i` trade places. The caller pays the action points.
    pub fn draw_from_bag(&mut self, i: usize) {
        let (new, old) = (self.bag_weapons[i], self.weapon_in_hand());
        self.set_double_grip(false);
        // Only this one stays within reach: its hidden skills mark what a second trade brings back.
        let old_channels = self.elem.weapon;
        self.elem.weapon = self.elem.bag[i];
        self.elem.bag[0] = if self.pri_is_wep != 0 { old_channels } else { Default::default() };
        self.elem.oil_used = false;
        self.bag_weapons[0] = if self.pri_is_wep != 0 { old } else { BagWeaponSlot::default() };
        self.n_bag_weapons = u8::from(self.pri_is_wep != 0);
        self.pri_is_wep = 1;
        self.change_hand_grant(i);
        self.bag_grants[0] = self.bag_grants[i];
        let restored = self.trade_skills();
        if !restored {
            self.push_only_attack(&new);
        }
        self.take_in_hand(&new, old.reach());
        self.finish_hand_grant(restored);
        self.skills = self.skills & !HAND_SKILLS | self.shown_skills();
        if self.flags2 & FL2_HAS_FIREARM != 0 || self.flags & FL_IS_XBOW != 0 {
            self.skills |= SK_RELOAD;
        }
        self.set_double_grip(true);
        self.quick_hands_spent = 1;
        self.sim_swapped_in_turn = 1;
        self.talents.empty_hands();
        self.passing_step_ready = 0;
        self.double_strike_active = 0;
        self.break_rhythm();
        self.deep_cuts_target_uid = -1;
        self.opp_primed = 0;
        self.effects2 = self.effects2 & !EFF2_BEARDED_BLADE | EFF2_STEADY_BRACE_BROKEN;
        self.whirling_death_stacks = 0;
    }

    fn shown_skills(&self) -> u64 {
        self.skill_slots[..usize::from(self.n_skill_slots).min(MAX_SKILL_SLOTS)].iter().fold(0, |all, slot| {
            let thresh = if matches!(slot.ssid, SSID_AOE_THRESH | SSID_AOE_REAP) { SK_AOE_THRESH_REAP } else { 0 };
            all | thresh | SKILL_OF_SLOT.iter().find(|(ssid, _)| *ssid == slot.ssid).map_or(0, |(_, bits)| *bits)
        })
    }

    fn take_in_hand(&mut self, w: &BagWeaponSlot, old_reach: i8) {
        let set = |flags: &mut u32, flag: u32, on: bool| if on { *flags |= flag } else { *flags &= !flag };
        let types = w.types();
        for (bit, flag) in TYPE_FLAGS2 {
            set(&mut self.flags2, flag, types & bit != 0);
        }
        self.flags2 &= !FL2_FENCING_SWORD;
        for (flag, bit) in [
            (FL_IS_2H, BAG_FL_2H), (FL_IS_RANGED, BAG_FL_RANGED), (FL_IS_LOADED, BAG_FL_LOADED), (FL_IS_BOW, BAG_FL_BOW),
            (FL_IS_XBOW, BAG_FL_XBOW),
        ] {
            set(&mut self.flags, flag, w.flags & bit != 0);
        }
        set(&mut self.flags, FL_IS_THROW, w.kind == BAG_WEP_THROWING);
        set(&mut self.flags, FL_HAS_POLEARM_WEP, types & 1 != 0);
        set(&mut self.flags, FL_HAS_CLEAVER_WEP, types & CLEAVER_BIT != 0);
        self.wep_is_axe = u8::from(types & AXE_BIT != 0);
        self.pri_is_axe_chop = self.wep_is_axe;
        self.pri_is_pierce = u8::from(w.damage_meta() & SDMG_PIERCING != 0);
        (self.pri_is_overhead, self.pri_is_split_man, self.pri_is_quick_shot, self.pri_is_cascade) = (0, 0, 0, false);
        (self.dmg_min, self.dmg_max) = (w.dmg_min, w.dmg_max.max(w.dmg_min));
        self.arm_mult = f32::from(w.arm_mult_pct) * 0.01;
        self.dir_mult = f32::from(w.dir_mult_pct) * 0.01;
        self.ammo = w.ammo as i8;
        (self.pri_ap, self.pri_fat, self.pri_hit_b) = (w.ap_cost, w.fat_cost, w.hit());
        (self.pri_min_r, self.pri_max_r) = (w.min_r as i8, w.max_r as i8);
        self.wep_max_r = w.max_r;
        self.ideal_range = self.pri_max_r;
        if w.kind == BAG_WEP_THROWING {
            // `AdditionalHitChance`, per tile.
            self.pri_dist_pen = -15;
            self.sh_dmg = if w.is_throwing_spear() { 32 } else { 24 };
        }
        let gain = w.reach() - old_reach;
        self.reach += gain;
        self.wep_reach = w.reach();
        if self.raw_reach >= 0 {
            self.raw_reach = (self.raw_reach + gain).max(0);
        }
        self.live_spear_zero_baked = 0;
    }
}
