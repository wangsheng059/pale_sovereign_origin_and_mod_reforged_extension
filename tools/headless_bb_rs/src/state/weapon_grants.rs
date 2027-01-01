//! Per-hand state for Reforged Weapon Master. Item grants are separate
//! from learned perks and never originate from the second hand.
use super::*;
use serde_json::Value;

const IDS: &[&str] = &[
    "perk.mastery.axe",
    "perk.mastery.hammer",
    "perk.mastery.crossbow",
    "perk.mastery.bow",
    "perk.mastery.cleaver",
    "perk.mastery.dagger",
    "perk.mastery.flail",
    "perk.mastery.mace",
    "perk.mastery.polearm",
    "perk.mastery.spear",
    "perk.mastery.sword",
    "perk.mastery.throwing",
    "perk.rf_rattle",
    "perk.rf_target_practice",
    "perk.rf_steady_brace",
    "perk.rf_iron_sights",
    "perk.rf_dismantle",
    "perk.rf_sanguinary",
    "perk.rf_mauler",
    "perk.rf_en_garde",
    "perk.rf_leverage",
    "perk.rf_long_reach",
    "perk.rf_tempo",
    "perk.rf_concussive_strikes",
    "perk.rf_bone_breaker",
    "perk.rf_opportunist",
    "perk.rf_hybridization",
    "perk.rf_flail_spinner",
    "perk.rf_whirling_death",
    "perk.rf_between_the_ribs",
];
const KNOWN: u32 = 1 << 31;
const AIM: u32 = 1 << 30;

#[cfg_attr(feature = "decision-trace", derive(PartialEq))]
#[derive(Default, Copy, Clone, Debug)]
pub(crate) struct HandGrant {
    perks: u32,
    slay: [u8; 4],
    own: i8,
    discount: i8,
    percent: bool,
}

impl HandGrant {
    fn decode(row: &Value) -> Self {
        if !row.is_object() {
            return Self::default();
        }
        let mut perks = KNOWN;
        if row["aim"].as_i64() == Some(1) {
            perks |= AIM;
        }
        if let Some(add) = row["grants"].as_array() {
            for name in add.iter().filter_map(Value::as_str) {
                if let Some(i) = IDS.iter().position(|&id| id == name) {
                    perks |= 1 << i;
                }
            }
        }
        let slay = std::array::from_fn(|i| row["slay"][i].as_u64().unwrap_or(0).min(255) as u8);
        let own = row["own"].as_i64().unwrap_or(0).clamp(-120, 120) as i8;
        let discount = row["discount"].as_i64().unwrap_or(0).clamp(-100, 100) as i8;
        let percent = row["pct"].as_i64() == Some(1);
        Self {
            perks,
            slay,
            own,
            discount,
            percent,
        }
    }

    // The client already discounts the primary attack. Only synthesized
    // mastery and slay actions need the post-rounding item modifier here.
    fn net_fatigue(self, cost: i16) -> i16 {
        let mut delta = i16::from(self.discount);
        if cost <= 0 || delta == 0 {
            return cost;
        }
        if self.percent {
            delta = delta.signum() * ((cost * delta.abs() + 50) / 100).max(1);
        }
        (cost - delta).max(0)
    }
}

impl FlatActor {
    pub(super) fn load_hand_grants(&mut self, row: &Value) {
        if let Some(trained) = row["hasCrossbowMastery"].as_bool() {
            self.crossbow_mastery_known = true;
            if trained {
                self.perks |= PERK_MAST_XBOW;
            }
        }
        self.hand_grant = HandGrant::decode(&row["handGrant"]);
        self.bag_grants = std::array::from_fn(|i| HandGrant::decode(&row["bagSlots"][i][16]));
        self.update_granted_perks(0, self.hand_grant.perks);
    }

    fn update_granted_perks(&mut self, old: u32, new: u32) {
        let mut changes = (old ^ new) & !(KNOWN | AIM);
        while changes != 0 {
            let i = changes.trailing_zeros() as usize;
            changes &= changes - 1;
            let p = names::perk_str_to_bit(IDS[i]);
            let q = names::perk2_str_to_bit(IDS[i]);
            if new & (1 << i) != 0 {
                self.perks |= p;
                self.perks2 |= q;
            } else {
                self.perks &= !p;
                self.perks2 &= !q;
            }
        }
        if (old ^ new) & (1 << 1) != 0 {
            self.elem.hammer_mastery = self.perks & PERK_MAST_HAMMER != 0;
        }
    }

    pub(super) fn change_hand_grant(&mut self, slot: usize) {
        let from = self.hand_grant;
        let to = self.bag_grants[slot];
        self.bag_grants[slot] = from;
        self.hand_grant = to;
        self.update_granted_perks(from.perks, to.perks);
    }

    pub(super) fn hand_skill(&self, i: usize) -> bool {
        if self.slot_wep_meta[i] & SWEP_OFFHAND_ITEM != 0 {
            return false;
        }
        self.is_main_attack(i)
            || self.slot_wep_meta[i] & SWEP_SLAY_MOUNT != 0
            || matches!(
                self.skill_slots[i].ssid,
                SSID_RF_BEARDED_BLADE
                    | SSID_HOOK_SHIELD
                    | SSID_PUMMEL
                    | SSID_ARROW_KNEE
                    | SSID_TAKE_AIM
                    | SSID_SPEARWALL
                    | SSID_RIPOSTE
                    | SSID_RELOAD
                    | SSID_RELOAD_HANDGONNE
            )
    }

    fn add_weapon_action(
        &mut self,
        id: u8,
        ap: u8,
        fat: u8,
        range: i8,
        meta: u16,
        flags: u16,
        direct: u8,
    ) {
        // Empty lance slots are reusable. Hidden bag slots must survive the return swap.
        let count = usize::from(self.n_skill_slots).min(MAX_SKILL_SLOTS);
        let n = match (0..count).find(|&i| {
            self.skill_slots[i].ssid == SSID_NONE
                && self.skill_slots[i].flags & SSLOT_FL_LIVE_CHECKED == 0
        }) {
            Some(i) => i,
            None if count < MAX_SKILL_SLOTS => {
                self.n_skill_slots += 1;
                count
            }
            None => return,
        };
        let fatigue = if meta & SWEP_SLAY_MOUNT != 0 {
            i16::from(fat)
        } else {
            let scale = if matches!(
                id,
                SSID_RF_BEARDED_BLADE | SSID_HOOK_SHIELD | SSID_PUMMEL | SSID_ARROW_KNEE
            ) {
                0.75
            } else {
                1.0
            };
            self.active_skill_fat_cost_f32_with_add(
                (f32::from(fat) + f32::from(self.hand_grant.own)).max(0.0) * scale,
                self.skill_fat_add.into(),
            )
        };
        self.skill_slots[n] = SkillSlot {
            ssid: id,
            ap_cost: ap.min(12) as i8,
            fat_cost: self.hand_grant.net_fatigue(fatigue).min(120) as i8,
            min_r: i8::from(range > 0),
            max_r: range,
            hit_bonus: 0,
            dmg_mult_pct: 100,
            arm_mult_pct: 0,
            flags: SSLOT_FL_USABLE | flags,
            dir_mult_pct: direct,
            sec_flags: 0,
        };
        self.slot_wep_meta[n] = meta;
        self.slot_dmg_meta[n] = SDMG_KNOWN
            | SDMG_IS_WEAPON
            | if id == SSID_PUMMEL {
                SDMG_BLUNT | SDMG_WEP_HAMMER
            } else if id == SSID_ARROW_KNEE {
                SDMG_PIERCING
            } else {
                SDMG_CUTTING
            };
        self.slot_base_ap[n] = ap as i8;
        self.slot_fat_raw[n] = -1.0;
        self.slot_fat_add[n] = self.skill_fat_add;
        self.slot_dist[n] = DIST_UNKNOWN;
        self.elem.skills[n] = ChannelRule::Physical;
    }

    pub(super) fn finish_hand_grant(&mut self, restored: bool) {
        let g = self.hand_grant;
        if !restored && g.perks & KNOWN != 0 {
            let [ap, fat, r, direct] = g.slay;
            if ap > 0 && r > 0 {
                self.add_weapon_action(
                    SSID_SECONDARY_ATTACK,
                    ap,
                    fat,
                    r.min(8) as i8,
                    SWEP_SLAY_MOUNT | u16::from(self.wep_is_axe != 0),
                    SSLOT_FL_ATK,
                    direct,
                );
            }
            if self.wep_is_axe != 0 && self.perks2 & PERK2_MAST_AXE != 0 {
                self.add_weapon_action(SSID_RF_BEARDED_BLADE, 3, 15, 0, SWEP_AXE, 0, 0);
                self.add_weapon_action(
                    SSID_HOOK_SHIELD,
                    3,
                    25,
                    self.pri_max_r.max(1),
                    SWEP_AXE,
                    0,
                    0,
                );
            }
            if self.is_2h()
                && self.flags2 & FL2_HAS_HAMMER_WEP != 0
                && self.perks & PERK_MAST_HAMMER != 0
            {
                self.add_weapon_action(
                    SSID_PUMMEL,
                    6,
                    25,
                    1,
                    0,
                    SSLOT_FL_ATK | SSLOT_FL_MOVE,
                    (self.dir_mult * 100.).round() as u8,
                );
            }
            if self.flags & FL_IS_BOW != 0 && self.perks & PERK_MAST_BOW != 0 {
                self.add_weapon_action(
                    SSID_ARROW_KNEE,
                    4,
                    20,
                    self.pri_max_r,
                    0,
                    SSLOT_FL_ATK | SSLOT_FL_RANGED,
                    0,
                );
            }
            if g.perks & AIM != 0 && self.perks & PERK_MAST_XBOW != 0 {
                self.add_weapon_action(SSID_TAKE_AIM, 2, 25, 0, 0, 0, 0);
            }
        }
        self.tac_abil_mask &= !(TAC_RF_BEARDED_BLADE | TAC_HOOK_SHIELD);
        for i in 0..usize::from(self.n_skill_slots).min(MAX_SKILL_SLOTS) {
            let id = self.skill_slots[i].ssid;
            if self.slot_wep_meta[i] & SWEP_OFFHAND_ITEM != 0 && g.perks & KNOWN != 0 {
                let lost = match id {
                    SSID_RF_BEARDED_BLADE | SSID_HOOK_SHIELD => self.perks2 & PERK2_MAST_AXE == 0,
                    SSID_PUMMEL => self.perks & PERK_MAST_HAMMER == 0,
                    SSID_TAKE_AIM => self.perks & PERK_MAST_XBOW == 0,
                    SSID_ARROW_KNEE => self.perks & PERK_MAST_BOW == 0,
                    _ => false,
                };
                if lost {
                    self.skill_slots[i].ssid = SSID_NONE;
                    self.skill_slots[i].flags = 0;
                    continue;
                }
            }
            match id {
                SSID_RF_BEARDED_BLADE => self.tac_abil_mask |= TAC_RF_BEARDED_BLADE,
                SSID_HOOK_SHIELD => self.tac_abil_mask |= TAC_HOOK_SHIELD,
                SSID_PUMMEL => self.skills |= SK_PUMMEL | SK_KNOCK_BACK,
                _ => {}
            }
        }
    }
}
