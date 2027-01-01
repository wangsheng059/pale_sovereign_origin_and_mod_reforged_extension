//! Skill slots, bag weapons and the fallback costs for generated actors.

use super::flags::*;
use super::skills::*;
use super::lance::{LANCE_POKE_SID, LANCE_THRUST_SID};
use super::actor::FlatActor;
use super::beast::BeastKind;
use crate::policy::{
    CandidateAction, BOMB_SUB_ACID, BOMB_SUB_DAZE, BOMB_SUB_FIRE, BOMB_SUB_GRAVE_CHILL,
    BOMB_SUB_HOLY, BOMB_SUB_SMOKE, BUFF_SUB_ADJUST_ARMOR, BUFF_SUB_ANTIDOTE,
    BUFF_SUB_BEARDED_BLADE, BUFF_SUB_BESTIAL_VIGOR, BUFF_SUB_BETWEEN_EYES, BUFF_SUB_CHEAP_TRICK,
    BUFF_SUB_COAT_POISON, BUFF_SUB_COAT_SPIDER_POISON, BUFF_SUB_FALCON, BUFF_SUB_FOLLOW_UP,
    BUFF_SUB_MUSHROOMS, BUFF_SUB_SPRINT, BUFF_SUB_TAUNT,
    CRUS_SUB_ANCESTRAL_SUMMONS, CRUS_SUB_BLESSING, CRUS_SUB_CLEANSE, CRUS_SUB_FLAGELLATE,
    CRUS_SUB_HOLY_SMITE, CRUS_SUB_INDICTMENT, CRUS_SUB_INSPIRATION, CRUS_SUB_MERCY,
    CRUS_SUB_REDEMPTION, CRUS_SUB_SANCTIFY, OFF_SUB_BGP_DISCERNING, OFF_SUB_BGP_SEAL_CENTER,
    OFF_SUB_BGP_SEAL_SHADOW, OFF_SUB_BGP_SEAL_VANGUARD, OFF_SUB_COMMAND, OFF_SUB_ENCOURAGE,
    ORD_SUB_BLITZKRIEG, ORD_SUB_HUNTING_HOUR, ORD_SUB_ONSLAUGHT, ORD_SUB_SB_MIRACLE,
    ORD_SUB_VOICE_DAVKUL, RESC_SUB_ADJUST_ARMOR_ALLY, RESC_SUB_BANDAGE, RESC_SUB_BREAK_FREE,
    RESC_SUB_MARROW_PASTE, RESC_SUB_SB_HEAL, RESC_SUB_WAKE_ALLY, SLOT_IDX_BAG,
    SM_STANCE_HALF_SWORD, SM_STANCE_MEISTERHAU, SM_STANCE_REVERSE_GRIP,
};
use serde_json::Value;

/// Per-actor mapping preserved at live JSON parse time so server responses look up exact
/// post-deduplication / post-promotion `"actives.*"` skill IDs directly by slot index
/// instead of re-scanning raw JSON rows.
#[derive(Clone, Debug)]
pub struct LiveActorSkillMap {
    pub sidearm_id: Option<i64>,
    /// The identity of the primary attack changes with the quoted spare weapon.
    pub root_lance: bool,
    pub spare_primary: &'static str,
    /// Exact original `"actives.*"` skill ID stored at each `FlatActor::skill_slots[i]`.
    pub slot_sids: [String; MAX_SKILL_SLOTS],
    /// Original raw JSON row index in `skSlots` for each packed `FlatActor::skill_slots[i]` (`-1` if unused).
    pub raw_row_idx: [i8; MAX_SKILL_SLOTS],
    /// Raw `(sid, ap, fat, flags_col6)` rows captured during `parse_live_skill_slots_with_map`
    /// for `TAC_*` / `BOMB_*` skills that set bitmasks without occupying a `SkillSlot`.
    pub raw_rows: Vec<(String, i8, i8, u16)>,
}

impl Default for LiveActorSkillMap {
    fn default() -> Self {
        Self {
            sidearm_id: None,
            root_lance: false,
            spare_primary: "",
            slot_sids: std::array::from_fn(|_| String::new()),
            raw_row_idx: [-1; MAX_SKILL_SLOTS],
            raw_rows: Vec::new(),
        }
    }
}

impl LiveActorSkillMap {
    #[inline]
    fn slot_sid_for_ssids(&self, a: &FlatActor, ssids: &[u8]) -> Option<String> {
        let n = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for &want in ssids {
            for i in 0..n {
                if a.skill_slots[i].ssid == want
                    && (a.skill_slots[i].flags & SSLOT_FL_USABLE) != 0
                    && !self.slot_sids[i].is_empty()
                {
                    return Some(self.slot_sids[i].clone());
                }
            }
        }
        for &want in ssids {
            for i in 0..n {
                if a.skill_slots[i].ssid == want && !self.slot_sids[i].is_empty() {
                    return Some(self.slot_sids[i].clone());
                }
            }
        }
        None
    }

    #[inline]
    fn usable_slot_sid_for_ssids(&self, a: &FlatActor, ssids: &[u8]) -> Option<String> {
        let n = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for &want in ssids {
            for i in 0..n {
                if a.skill_slots[i].ssid == want
                    && (a.skill_slots[i].flags & SSLOT_FL_USABLE) != 0
                    && !self.slot_sids[i].is_empty()
                {
                    return Some(self.slot_sids[i].clone());
                }
            }
        }
        None
    }

    #[inline]
    fn usable_affordable_slot_sid_for_ssids(&self, a: &FlatActor, ssids: &[u8]) -> Option<String> {
        let n = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for &want in ssids {
            for i in 0..n {
                if a.skill_slots[i].ssid == want
                    && (a.skill_slots[i].flags & SSLOT_FL_USABLE) != 0
                    && !a.is_live_slot_idx_root_unusable(i)
                    && !self.slot_sids[i].is_empty()
                {
                    let (ap_c, fat_c) = a.slot_ap_fat_by_idx(i);
                    if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                        return Some(self.slot_sids[i].clone());
                    }
                }
            }
        }
        None
    }

    /// Return a skill ID from `self.raw_rows` ONLY if present AND flagged `SSLOT_FL_USABLE`.
    fn usable_equipped_raw(&self, a: &FlatActor, cands: &[&str]) -> Option<String> {
        let mut best_aff: Option<(i8, i8, &str)> = None;
        for &cid in cands {
            for (sid, ap, fat, fl) in &self.raw_rows {
                if sid == cid
                    && (*fl & SSLOT_FL_USABLE) != 0
                    && a.ap >= (*ap as i16)
                    && a.can_afford_skill_fat(*fat as i16)
                {
                    if best_aff.map_or(true, |(bap, bfat, _)| (*ap, *fat) < (bap, bfat)) {
                        best_aff = Some((*ap, *fat, cid));
                    }
                }
            }
        }
        if let Some((_, _, cid)) = best_aff {
            return Some(cid.to_string());
        }
        for &cid in cands {
            if self
                .raw_rows
                .iter()
                .any(|(sid, _, _, fl)| sid == cid && (*fl & SSLOT_FL_USABLE) != 0)
            {
                return Some(cid.to_string());
            }
        }
        None
    }

    fn pick_raw(&self, a: &FlatActor, cands: &[&str]) -> String {
        let mut best_aff: Option<(i8, i8, &str)> = None;
        for &cid in cands {
            for (sid, ap, fat, fl) in &self.raw_rows {
                if sid == cid
                    && (*fl & SSLOT_FL_USABLE) != 0
                    && a.ap >= (*ap as i16)
                    && a.can_afford_skill_fat(*fat as i16)
                {
                    let key = (*ap, *fat);
                    if best_aff.map_or(true, |(bap, bfat, _)| key < (bap, bfat)) {
                        best_aff = Some((*ap, *fat, cid));
                    }
                }
            }
        }
        if let Some((_, _, cid)) = best_aff {
            return cid.to_string();
        }
        for &cid in cands {
            if self
                .raw_rows
                .iter()
                .any(|(sid, _, _, fl)| sid == cid && (*fl & SSLOT_FL_USABLE) != 0)
            {
                return cid.to_string();
            }
        }
        for &cid in cands {
            if self.raw_rows.iter().any(|(sid, _, _, _)| sid == cid) {
                return cid.to_string();
            }
        }
        cands.first().copied().unwrap_or("").to_string()
    }

    /// Return an equipped skill ID from `self.raw_rows` ONLY if actually present on the actor
    /// (returns `None` when the item/skill is not equipped, e.g. still inside the bag!).
    fn equipped_raw(&self, a: &FlatActor, cands: &[&str]) -> Option<String> {
        let mut best_aff: Option<(i8, i8, &str)> = None;
        for &cid in cands {
            for (sid, ap, fat, fl) in &self.raw_rows {
                if sid == cid
                    && (*fl & SSLOT_FL_USABLE) != 0
                    && a.ap >= (*ap as i16)
                    && a.can_afford_skill_fat(*fat as i16)
                {
                    if best_aff.map_or(true, |(bap, bfat, _)| (*ap, *fat) < (bap, bfat)) {
                        best_aff = Some((*ap, *fat, cid));
                    }
                }
            }
        }
        if let Some((_, _, cid)) = best_aff {
            return Some(cid.to_string());
        }
        for &cid in cands {
            if self
                .raw_rows
                .iter()
                .any(|(sid, _, _, fl)| sid == cid && (*fl & SSLOT_FL_USABLE) != 0)
            {
                return Some(cid.to_string());
            }
        }
        for &cid in cands {
            if self.raw_rows.iter().any(|(sid, _, _, _)| sid == cid) {
                return Some(cid.to_string());
            }
        }
        None
    }

    /// Resolve the exact original Battle Brothers `"actives.*"` skill ID for a selected `CandidateAction`
    /// directly from the parser-preserved `slot_sids` mapping (and col-6 `raw_rows` for bitmask-only actions).
    pub fn resolve_selected_skill_id(&self, a: &FlatActor, cand: &CandidateAction) -> String {
        if cand.kind == crate::policy::QH_SWAP_KIND && cand.dest_tile == crate::policy::QH_SUB_SIDEARM {
            return self.sidearm_id.map_or_else(String::new, |id| format!("bag:melee/{id}"));
        }
        if cand.kind == crate::policy::QH_SWAP_KIND && cand.dest_tile == crate::policy::QH_SUB_LANCE {
            return "switch_lance".into();
        }
        if a.swapped_round != 0 && a.spare.known && self.root_lance != a.lance.held {
            let slot = usize::try_from(cand.slot_idx).ok();
            if slot.is_some() && slot == a.lance_poke_slot() {return LANCE_POKE_SID.into();}
            if slot.is_some() && slot == a.lance_thrust_slot() {return LANCE_THRUST_SID.into();}
            if cand.kind == crate::policy::ATTACK_PRIMARY_KIND || slot.is_some() && slot == a.primary_attack_slot_idx() {
                return if a.lance.held { LANCE_THRUST_SID } else { self.spare_primary }.into();
            }
        }
        if cand.kind == crate::policy::TAME_KIND { return "actives.companions_tame".into(); }
        if cand.kind == crate::policy::FISTS_KIND { return "actives.hand_to_hand".into(); }
        if let Some(action)=super::RiderAction::from_kind(cand.kind) {
            return if action.ready(a) { action.sid().to_owned() } else { String::new() };
        }
        if cand.slot_idx >= 0 {
            let si = cand.slot_idx as usize;
            let n = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
            if si < n && !self.slot_sids[si].is_empty() {
                if cand.kind == 71 && (a.skill_slots[si].flags & SSLOT_FL_USABLE) == 0 {
                    return String::new();
                }
                return self.slot_sids[si].clone();
            }
        }
        match cand.kind {
            10 => {
                // Direct O(1) lookup by `dest_tile == slot_idx` into parser-preserved `slot_sids`.
                let n = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
                if cand.dest_tile >= 0 && (cand.dest_tile as usize) < n {
                    let idx = cand.dest_tile as usize;
                    if !self.slot_sids[idx].is_empty() {
                        return self.slot_sids[idx].clone();
                    }
                    if a.skill_slots[idx].ssid == SSID_RUPTURE {
                        return "actives.rupture".to_string();
                    }
                    if a.skill_slots[idx].ssid == SSID_ZOMBIE_ORC_BITE {
                        return "actives.rf_zombie_orc_bite".to_string();
                    }
                    if a.skill_slots[idx].ssid == SSID_RF_HEAVY_CLEAVE {
                        return "actives.rf_heavy_cleave".to_string();
                    }
                    if a.skill_slots[idx].ssid == SSID_RF_GREAT_CLEAVE {
                        return "actives.rf_great_cleave".to_string();
                    }
                }
                let (sec_idxs, sec_cnt) = a.secondary_attack_slot_indices();
                if sec_cnt > 0 {
                    let idx = sec_idxs[0];
                    if !self.slot_sids[idx].is_empty() {
                        return self.slot_sids[idx].clone();
                    }
                    if a.skill_slots[idx].ssid == SSID_RUPTURE {
                        return "actives.rupture".to_string();
                    }
                    if a.skill_slots[idx].ssid == SSID_ZOMBIE_ORC_BITE {
                        return "actives.rf_zombie_orc_bite".to_string();
                    }
                    if a.skill_slots[idx].ssid == SSID_RF_HEAVY_CLEAVE {
                        return "actives.rf_heavy_cleave".to_string();
                    }
                    if a.skill_slots[idx].ssid == SSID_RF_GREAT_CLEAVE {
                        return "actives.rf_great_cleave".to_string();
                    }
                }
                String::new()
            }
            53 | 54 => {
                let order: &[u8] = if a.is_ranged() {
                    &[SSID_PRIMARY_RANGED, SSID_PRIMARY_MELEE, SSID_SPLIT_MAN, SSID_RF_GREAT_CLEAVE, SSID_RF_HEAVY_CLEAVE, SSID_ZOMBIE_ORC_BITE]
                } else {
                    &[SSID_PRIMARY_MELEE, SSID_SPLIT_MAN, SSID_RF_GREAT_CLEAVE, SSID_RF_HEAVY_CLEAVE, SSID_ZOMBIE_ORC_BITE, SSID_PRIMARY_RANGED]
                };
                self.slot_sid_for_ssids(a, order).unwrap_or_default()
            }
            2 => self.slot_sid_for_ssids(a, &[SSID_RECOVER]).unwrap_or_else(|| "actives.recover".to_string()),
            3 => self.slot_sid_for_ssids(a, &[SSID_INDOMITABLE]).unwrap_or_else(|| "actives.indomitable".to_string()),
            4 => self.slot_sid_for_ssids(a, &[SSID_ADRENALINE]).unwrap_or_else(|| "actives.adrenaline".to_string()),
            5 => self.slot_sid_for_ssids(a, &[SSID_SHIELDWALL]).unwrap_or_else(|| "actives.shieldwall".to_string()),
            6 => self
                .slot_sid_for_ssids(a, &[SSID_THROW_NET])
                .or_else(|| self.equipped_raw(a, &["actives.throw_net"]))
                .unwrap_or_else(|| {
                    if (a.flags & FL_BAG_NET) != 0 && (a.skills & SK_THROW_NET) == 0 {
                        "bag:throw_net".to_string()
                    } else {
                        "actives.throw_net".to_string()
                    }
                }),
            7 => self
                .slot_sid_for_ssids(a, &[SSID_DISARM])
                .or_else(|| self.equipped_raw(a, &["actives.disarm"]))
                .unwrap_or_else(|| {
                    if (a.flags & FL_BAG_WHIP) != 0 && (a.skills & SK_DISARM) == 0 {
                        "bag:disarm".to_string()
                    } else {
                        "actives.disarm".to_string()
                    }
                }),
            8 => self
                .slot_sid_for_ssids(a, &[SSID_STUN, SSID_PALE_HEAVY_STOMP])
                .unwrap_or_else(|| self.pick_raw(a, &["actives.strike_down", "actives.knock_out", "actives.pale_heavy_stomp"])),
            9 => {
                let pref = if (a.skills & SK_PUMMEL) != 0 {
                    [SSID_PUMMEL, SSID_REPEL, SSID_KNOCK_BACK, SSID_SHIELD_BASH]
                } else if (a.skills & SK_REPEL) != 0 {
                    [SSID_REPEL, SSID_PUMMEL, SSID_KNOCK_BACK, SSID_SHIELD_BASH]
                } else {
                    [SSID_KNOCK_BACK, SSID_PUMMEL, SSID_REPEL, SSID_SHIELD_BASH]
                };
                self.slot_sid_for_ssids(a, &pref).unwrap_or_else(|| {
                    self.pick_raw(
                        a,
                        &[
                            "actives.rf_pummel",
                            "actives.repel",
                            "actives.knock_back",
                            "actives.rf_swordmaster_kick",
                            "actives.rf_shield_bash",
                        ],
                    )
                })
            }
            11 => self.slot_sid_for_ssids(a, &[SSID_DECAPITATE]).unwrap_or_else(|| "actives.decapitate".to_string()),
            12 => self.slot_sid_for_ssids(a, &[SSID_TAKE_AIM]).unwrap_or_else(|| "actives.rf_take_aim".to_string()),
            13 => self.slot_sid_for_ssids(a, &[SSID_AIMED_SHOT]).unwrap_or_else(|| "actives.aimed_shot".to_string()),
            14 => self.slot_sid_for_ssids(a, &[SSID_ROTATION]).unwrap_or_else(|| self.pick_raw(a, &["actives.rotation", "actives.barbarian_fury"])),
            17 => self.slot_sid_for_ssids(a, &[SSID_ARROW_KNEE]).unwrap_or_else(|| "actives.rf_arrow_to_the_knee".to_string()),
            18 => self.slot_sid_for_ssids(a, &[SSID_COVER_ALLY]).unwrap_or_else(|| "actives.rf_cover_ally".to_string()),
            19 => self.slot_sid_for_ssids(a, &[SSID_FOOTWORK]).unwrap_or_else(|| "actives.footwork".to_string()),
            24 => {
                let slot_want_zombie = if cand.slot_idx >= 0 {
                    let si = cand.slot_idx as usize;
                    if si < (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
                        match a.skill_slots[si].ssid {
                            SSID_PALE_SUMMON_ZOMBIE => Some(true),
                            SSID_PALE_SUMMON => Some(false),
                            _ => None,
                        }
                    } else {
                        None
                    }
                } else {
                    None
                };
                let want_zombie = slot_want_zombie.or(match cand.target_uid {
                    SUMMON_SUB_ZOMBIE => Some(true),
                    SUMMON_SUB_SKELETON => {
                        // Legacy/unslotted `target_uid = -1`: prefer skeleton if present, else fallback below.
                        if (a.skills & SK_SUMMON_SKEL) != 0 && a.find_skill_slot(SSID_PALE_SUMMON).is_some() {
                            Some(false)
                        } else {
                            None
                        }
                    }
                    _ => None,
                });
                match want_zombie {
                    Some(true) => self.slot_sid_for_ssids(a, &[SSID_PALE_SUMMON_ZOMBIE]).unwrap_or_else(|| {
                        self.pick_raw(a, &["actives.pale_summon_zombie"])
                    }),
                    Some(false) => self.slot_sid_for_ssids(a, &[SSID_PALE_SUMMON]).unwrap_or_else(|| {
                        self.pick_raw(a, &["actives.pale_summon_skeleton"])
                    }),
                    None => self.slot_sid_for_ssids(a, &[SSID_PALE_SUMMON, SSID_PALE_SUMMON_ZOMBIE]).unwrap_or_else(|| {
                        self.pick_raw(a, &["actives.pale_summon_skeleton", "actives.pale_summon_zombie", "actives.unleash_companion", "actives.unleash_wardog"])
                    }),
                }
            }
            25 => self.slot_sid_for_ssids(a, &[SSID_RAISE_UNDEAD]).unwrap_or_else(|| {
                self.pick_raw(a, &["actives.bgp_necro_raise", "actives.raise_undead"])
            }),
            26 => self.slot_sid_for_ssids(a, &[SSID_CORPSE_EXPLOSION]).unwrap_or_else(|| "actives.bgp_corpse_explosion".to_string()),
            27 => self.slot_sid_for_ssids(a, &[SSID_CURSE_AGES]).unwrap_or_else(|| {
                self.pick_raw(a, &["actives.bgp_necro_curse_of_ages", "actives.bgp_curse_of_ages"])
            }),
            28 => "actives.pale_weaken".to_string(),
            29 => self.slot_sid_for_ssids(a, &[SSID_NECRO_INFUSION]).unwrap_or_else(|| "actives.bgp_necro_infusion".to_string()),
            30 => self.slot_sid_for_ssids(a, &[SSID_POSSESS_UNDEAD]).unwrap_or_else(|| "actives.possess_undead".to_string()),
            31 => self.slot_sid_for_ssids(a, &[SSID_FLESH_REFORGE]).unwrap_or_else(|| "actives.bgp_necro_flesh_reforge".to_string()),
            32 => self.slot_sid_for_ssids(a, &[SSID_SHIELD_BASH]).unwrap_or_else(|| "actives.rf_shield_bash".to_string()),
            33 => self.slot_sid_for_ssids(a, &[SSID_SPLIT_SHIELD]).unwrap_or_else(|| "actives.split_shield".to_string()),
            34 => self
                .slot_sid_for_ssids(a, &[SSID_POCKET_SAND, SSID_THROW_DIRT])
                .unwrap_or_else(|| self.pick_raw(a, &["actives.rf_pocket_sand_skill", "actives.throw_dirt"])),
            35 => self.slot_sid_for_ssids(a, &[SSID_SPEARWALL]).unwrap_or_else(|| "actives.spearwall".to_string()),
            37 => self.slot_sid_for_ssids(a, &[SSID_HOOK]).unwrap_or_else(|| "actives.hook".to_string()),
            38 => self.slot_sid_for_ssids(a, &[SSID_AOE_SWEEP]).unwrap_or_else(|| {
                self.pick_raw(a, &["actives.swing", "actives.rf_cleaving_swing", "actives.shatter", "actives.sweep", "actives.censer_castigate"])
            }),
            39 => self.slot_sid_for_ssids(a, &[SSID_AOE_SPLIT]).unwrap_or_else(|| {
                self.pick_raw(a, &["actives.split", "actives.rf_cleaving_split", "actives.split_axe", "actives.ignite_firelance"])
            }),
            40 => self
                .slot_sid_for_ssids(a, &[SSID_AOE_REAP])
                .unwrap_or_else(|| self.pick_raw(a, &["actives.reap"])),
            41 => self.slot_sid_for_ssids(a, &[SSID_FIRE_HANDGONNE]).unwrap_or_else(|| "actives.fire_handgonne".to_string()),
            42 => self.slot_sid_for_ssids(a, &[SSID_PUNCTURE]).unwrap_or_else(|| "actives.puncture".to_string()),
            43 => self.slot_sid_for_ssids(a, &[SSID_RIPOSTE]).unwrap_or_else(|| "actives.riposte".to_string()),
            44 => self.slot_sid_for_ssids(a, &[SSID_SWORDMASTER_CHARGE]).unwrap_or_else(|| "actives.rf_swordmaster_charge".to_string()),
            49 => "actives.pale_nether_step".to_string(),
            50 => "actives.pale_banshee_wail".to_string(),
            51 => "actives.pale_horrific_wail".to_string(),
            52 => "actives.pale_ghost_touch".to_string(),
            58 if a.flags2 & FL2_HAS_FIREARM != 0 => "actives.reload_handgonne".into(),
            58 => "actives.reload_bolt".into(),
            59 => self
                .slot_sid_for_ssids(a, &[SSID_GAIN_GROUND, SSID_PASSING_STEP, SSID_MOVE_UNDER_COVER])
                .unwrap_or_else(|| {
                    self.pick_raw(
                        a,
                        &[
                            "actives.rf_gain_ground",
                            "actives.rf_passing_step",
                            "actives.rf_move_under_cover",
                        ],
                    )
                }),
            60 => self.slot_sid_for_ssids(a, &[SSID_HOLD_STEADY]).unwrap_or_else(|| "actives.rf_hold_steady".to_string()),
            61 => self.slot_sid_for_ssids(a, &[SSID_BREAK_FREE]).unwrap_or_else(|| "actives.break_free".to_string()),
            62 => self.slot_sid_for_ssids(a, &[SSID_HOOK_SHIELD]).unwrap_or_else(|| "actives.rf_hook_shield".to_string()),
            63 => self.slot_sid_for_ssids(a, &[SSID_LINE_BREAKER]).unwrap_or_else(|| {
                self.pick_raw(
                    a,
                    &[
                        "actives.rf_line_breaker",
                        "actives.line_breaker",
                        "actives.rf_line_breaker_onslaught",
                        "actives.rf_swordmaster_push_through",
                    ],
                )
            }),
            64 => self.slot_sid_for_ssids(a, &[SSID_SM_TACKLE]).unwrap_or_else(|| "actives.rf_swordmaster_tackle".to_string()),
            65 => match cand.dest_tile {
                SM_STANCE_HALF_SWORD => "actives.rf_swordmaster_stance_half_swording".to_string(),
                SM_STANCE_REVERSE_GRIP => "actives.rf_swordmaster_stance_reverse_grip".to_string(),
                SM_STANCE_MEISTERHAU => "actives.rf_swordmaster_stance_meisterhau".to_string(),
                _ => String::new(),
            },
            66 => match cand.dest_tile {
                OFF_SUB_COMMAND => "actives.rf_command".to_string(),
                OFF_SUB_ENCOURAGE => "actives.rf_encourage".to_string(),
                OFF_SUB_BGP_DISCERNING => "actives.bgp_discerning".to_string(),
                OFF_SUB_BGP_SEAL_VANGUARD => "actives.bgp_seal_vanguard".to_string(),
                OFF_SUB_BGP_SEAL_CENTER => "actives.bgp_seal_center".to_string(),
                OFF_SUB_BGP_SEAL_SHADOW => "actives.bgp_seal_shadow".to_string(),
                _ => String::new(),
            },
            67 => match cand.dest_tile {
                ORD_SUB_BLITZKRIEG => "actives.rf_blitzkrieg".to_string(),
                ORD_SUB_ONSLAUGHT => "actives.rf_onslaught".to_string(),
                ORD_SUB_HUNTING_HOUR => "actives.bgp_hunting_hour".to_string(),
                ORD_SUB_VOICE_DAVKUL => "actives.voice_of_davkul".to_string(),
                ORD_SUB_SB_MIRACLE => "actives.sb_miracle_skill".to_string(),
                _ => String::new(),
            },
            68 => match cand.dest_tile {
                BUFF_SUB_TAUNT => "actives.taunt".to_string(),
                BUFF_SUB_BESTIAL_VIGOR => "actives.rf_bestial_vigor".to_string(),
                BUFF_SUB_BETWEEN_EYES => "actives.rf_between_the_eyes".to_string(),
                BUFF_SUB_CHEAP_TRICK => "actives.rf_cheap_trick".to_string(),
                BUFF_SUB_SPRINT => "actives.rf_sprint".to_string(),
                BUFF_SUB_FALCON => "actives.release_falcon".to_string(),
                BUFF_SUB_MUSHROOMS => self.pick_raw(a, &["actives.berserker_mushrooms", "actives.eat_mushrooms"]),
                BUFF_SUB_ANTIDOTE => "actives.drink_antidote".to_string(),
                BUFF_SUB_ADJUST_ARMOR => "actives.rf_adjust_dented_armor".to_string(),
                BUFF_SUB_BEARDED_BLADE => "actives.rf_bearded_blade".to_string(),
                BUFF_SUB_FOLLOW_UP => "actives.rf_follow_up".to_string(),
                BUFF_SUB_COAT_POISON => "actives.coat_poison".to_string(),
                BUFF_SUB_COAT_SPIDER_POISON => "actives.coat_spider_poison".to_string(),
                _ => String::new(),
            },
            69 => match cand.dest_tile {
                RESC_SUB_BREAK_FREE => self.pick_raw(a, &["actives.break_ally_free", "actives.break_free"]),
                RESC_SUB_WAKE_ALLY => "actives.wake_ally".to_string(),
                RESC_SUB_BANDAGE => self.pick_raw(a, &["actives.bandage_ally", "actives.bandage"]),
                RESC_SUB_ADJUST_ARMOR_ALLY => {
                    self.pick_raw(a, &["actives.rf_adjust_dented_armor_ally", "actives.rf_adjust_dented_armor"])
                }
                RESC_SUB_SB_HEAL => "actives.sb_heal_skill".to_string(),
                RESC_SUB_MARROW_PASTE => "actives.pale_marrow_paste".to_string(),
                _ => String::new(),
            },
            70 => {
                let bomb_res = |ssid: u8, eq_cands: &[&str], bit: u8, bag_cmd: &str, def_sid: &str| -> String {
                    if cand.slot_idx == SLOT_IDX_BAG && (a.bag_bomb_mask & bit) != 0 {
                        return bag_cmd.to_string();
                    }
                    if let Some(sid) = self
                        .usable_affordable_slot_sid_for_ssids(a, &[ssid])
                        .or_else(|| self.usable_equipped_raw(a, eq_cands))
                    {
                        sid
                    } else if (a.bag_bomb_mask & bit) != 0 {
                        bag_cmd.to_string()
                    } else {
                        self.slot_sid_for_ssids(a, &[ssid])
                            .or_else(|| self.equipped_raw(a, eq_cands))
                            .unwrap_or_else(|| def_sid.to_string())
                    }
                };
                match cand.target_uid {
                    BOMB_SUB_FIRE => bomb_res(
                        SSID_BOMB_FIRE,
                        &["actives.throw_fire_bomb", "actives.sling_fire_bomb", "actives.rf_sling_fire_bomb"],
                        BOMB_FIRE,
                        "bag:fire_bomb",
                        "actives.throw_fire_bomb",
                    ),
                    BOMB_SUB_DAZE => bomb_res(
                        SSID_BOMB_DAZE,
                        &["actives.throw_daze_bomb", "actives.sling_daze_bomb", "actives.rf_sling_daze_bomb"],
                        BOMB_DAZE,
                        "bag:daze_bomb",
                        "actives.throw_daze_bomb",
                    ),
                    BOMB_SUB_SMOKE => bomb_res(
                        SSID_BOMB_SMOKE,
                        &["actives.throw_smoke_bomb", "actives.sling_smoke_bomb", "actives.rf_sling_smoke_bomb"],
                        BOMB_SMOKE,
                        "bag:smoke_bomb",
                        "actives.throw_smoke_bomb",
                    ),
                    BOMB_SUB_ACID => bomb_res(
                        SSID_BOMB_ACID,
                        &["actives.throw_acid_flask", "actives.sling_acid_flask", "actives.rf_sling_acid_flask"],
                        BOMB_ACID,
                        "bag:acid_flask",
                        "actives.throw_acid_flask",
                    ),
                    BOMB_SUB_HOLY => bomb_res(
                        SSID_BOMB_HOLY,
                        &["actives.throw_holy_water", "actives.sling_holy_water", "actives.rf_sling_holy_water"],
                        BOMB_HOLY,
                        "bag:holy_water",
                        "actives.throw_holy_water",
                    ),
                    BOMB_SUB_GRAVE_CHILL => bomb_res(
                        SSID_BOMB_GRAVE_CHILL,
                        &["actives.rf_throw_grave_chill_bomb"],
                        BOMB_GRAVE_CHILL,
                        "bag:grave_chill_bomb",
                        "actives.rf_throw_grave_chill_bomb",
                    ),
                    _ => String::new(),
                }
            }
            71 => {
                if let Some(sid) = self
                    .usable_slot_sid_for_ssids(a, &[SSID_UNLEASH_PET])
                    .or_else(|| {
                        self.usable_equipped_raw(
                            a,
                            &[
                                "actives.unleash_companion",
                                "actives.unleash_wardog",
                                "actives.unleash_armored_wardog",
                                "actives.unleash_heavy_wardog",
                                "actives.unleash_heavily_armored_wardog",
                                "actives.unleash_hound",
                                "actives.unleash_warhound",
                                "actives.unleash_armored_warhound",
                                "actives.unleash_heavy_warhound",
                                "actives.unleash_heavily_armored_warhound",
                                "actives.unleash_wolf",
                                "actives.unleash_warwolf",
                                "actives.unleash_wolfhound",
                                "actives.unleash_direwolf",
                                "actives.unleash_hyena",
                            ],
                        )
                    })
                {
                    sid
                } else if (a.flags2 & FL2_LIVE_SKILLS) == 0
                    && self.raw_rows.is_empty()
                    && (a.flags2 & FL2_HAS_UNLEASH_PET) != 0
                {
                    "actives.unleash_wardog".to_string()
                } else {
                    String::new()
                }
            }
            79 => match cand.dest_tile {
                CRUS_SUB_SANCTIFY => "actives.pale_crusader_sanctify".to_string(),
                CRUS_SUB_HOLY_SMITE => "actives.pale_crusader_holy_smite".to_string(),
                CRUS_SUB_INDICTMENT => "actives.pale_crusader_indictment".to_string(),
                CRUS_SUB_REDEMPTION => "actives.pale_crusader_redemption".to_string(),
                CRUS_SUB_BLESSING => "actives.pale_crusader_blessing".to_string(),
                CRUS_SUB_INSPIRATION => "actives.pale_crusader_inspiration".to_string(),
                CRUS_SUB_MERCY => "actives.pale_crusader_mercy".to_string(),
                CRUS_SUB_CLEANSE => self
                    .slot_sid_for_ssids(a, &[SSID_CRUS_CLEANSE])
                    .unwrap_or_else(|| self.pick_raw(a, &["actives.sb_puri_skill", "actives.pale_crusader_cleanse_ally"])),
                CRUS_SUB_FLAGELLATE => "actives.pale_crusader_flagellate".to_string(),
                CRUS_SUB_ANCESTRAL_SUMMONS => "actives.rf_ancestral_summons".to_string(),
                _ => String::new(),
            },
            95 => "actives.pale_corpse_shot".to_string(),
            96 => "actives.grant_night_vision".to_string(),
            97 => self
                .slot_sid_for_ssids(a, &[SSID_UC_BLOOD_FLIGHT])
                .unwrap_or_else(|| "actives.uc_blood_flight".to_string()),
            98 => self
                .slot_sid_for_ssids(a, &[SSID_UC_CONSUME_LIFE])
                .unwrap_or_else(|| "actives.uc_consume_life".to_string()),
            99 => self
                .slot_sid_for_ssids(a, &[SSID_UC_FUNERAL_SHROUDS])
                .unwrap_or_else(|| "actives.uc_funeral_shrouds".to_string()),
            100 => self
                .slot_sid_for_ssids(a, &[SSID_UC_INFECT_CORPSE])
                .unwrap_or_else(|| "actives.uc_infect_corpse".to_string()),
            101 => self
                .slot_sid_for_ssids(a, &[SSID_UC_NECROSAVANT_BITE])
                .unwrap_or_else(|| "actives.uc_necrosavant_bite".to_string()),
            102 => self
                .slot_sid_for_ssids(a, &[SSID_UC_RAISE_DEAD])
                .unwrap_or_else(|| "actives.uc_raise_dead".to_string()),
            103 => self
                .slot_sid_for_ssids(a, &[SSID_UC_SUMMON_MINION])
                .unwrap_or_else(|| "actives.uc_summon_minion".to_string()),
            104 => self
                .slot_sid_for_ssids(a, &[SSID_UC_WAVE_OF_TERROR])
                .unwrap_or_else(|| "actives.uc_wave_of_terror".to_string()),
            105 => "actives.pale_pass_under".to_string(),
            80 => "actives.pale_soul_strike".to_string(),
            81 => "actives.pale_soul_chain".to_string(),
            82 => "actives.pale_soul_bind".to_string(),
            83 => "actives.bgp_devastating_sweep".to_string(),
            84 => "actives.bgp_feint".to_string(),
            85 => "actives.rf_net_pull".to_string(),
            86 => "actives.rf_sanguine_curse".to_string(),
            87 => "actives.rf_wail".to_string(),
            88 => "actives.rf_schrat_small_root".to_string(),
            89 => "actives.rf_vampire_bite".to_string(),
            90 => "actives.rf_dynamic_duo_shuffle".to_string(),
            91 => "actives.rf_dynamic_duo_select_partner".to_string(),
            92 => self
                .slot_sid_for_ssids(a, &[SSID_PALE_ARROW_RAIN])
                .unwrap_or_else(|| "actives.pale_arrow_rain".to_string()),
            93 => self
                .slot_sid_for_ssids(a, &[SSID_RALLY])
                .unwrap_or_else(|| "actives.rally_the_troops".to_string()),
            94 => self
                .slot_sid_for_ssids(a, &[SSID_AOE_THRESH])
                .unwrap_or_else(|| self.pick_raw(a, &["actives.thresh", "actives.round_swing"])),
            _ => String::new(),
        }
    }
}

/// `actives.gorge`, as probed in the game: damage and percent of it that armor takes.
const GORGE_DAMAGE: [i16; 2] = [80, 140];
const GORGE_ARMOR_PCT: u8 = 150;

impl FlatActor {
    /// Bites from two tiles away. The skill brings its own damage, so the body's alone is none.
    pub(super) fn set_gorge(&mut self) {
        self.ideal_range = 2;
        if self.dmg_max <= 1 {
            [self.dmg_min, self.dmg_max] = GORGE_DAMAGE;
        }
    }

    /// Push or update a fixed-size `SkillSlot` (deduplicated by `ssid`, max `MAX_SKILL_SLOTS` slots).
    #[inline]
    pub fn push_skill_slot(&mut self, slot: SkillSlot) {
        self.push_skill_slot_with_meta(slot, 0);
    }

    /// Push or update a fixed-size `SkillSlot` along with its parallel `SDMG_*` metadata byte.
    /// A3: Allows multiple distinct `SSID_SECONDARY_ATTACK` slots (differentiated by `sec_flags16`, AP, fatigue, range, hit bonus).
    #[inline]
    pub fn push_skill_slot_with_meta(&mut self, slot: SkillSlot, dmg_meta: u8) {
        let _ = self.push_skill_slot_with_meta_and_sid(slot, dmg_meta, "", None);
    }

    /// Push or update a fixed-size `SkillSlot`, preserving its exact original `"actives.*"` ID in `slot_sids`
    /// so post-deduplication / post-promotion indices map 1:1 back to the original client skill ID.
    pub fn push_skill_slot_with_meta_and_sid(
        &mut self,
        slot: SkillSlot,
        dmg_meta: u8,
        sid: &str,
        mut slot_sids: Option<&mut [String; MAX_SKILL_SLOTS]>,
    ) -> Option<usize> {
        if slot.ssid == SSID_NONE {
            return None;
        }
        let n = (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for i in 0..n {
            if self.skill_slots[i].ssid == slot.ssid {
                let is_bomb_ssid = matches!(
                    slot.ssid,
                    SSID_BOMB_FIRE
                        | SSID_BOMB_DAZE
                        | SSID_BOMB_SMOKE
                        | SSID_BOMB_ACID
                        | SSID_BOMB_HOLY
                        | SSID_BOMB_GRAVE_CHILL
                );
                // Keep hand-thrown (1-3) and sling-launched (2-6) bombs of the same subtype as distinct slots!
                if is_bomb_ssid
                    && ((self.skill_slots[i].sec_flags & BOMB_SLOT_FL_SLING)
                        != (slot.sec_flags & BOMB_SLOT_FL_SLING))
                {
                    continue;
                }
                if slot.ssid == SSID_SECONDARY_ATTACK {
                    let same_sec = if let Some(ref sids) = slot_sids {
                        if !sid.is_empty() && !sids[i].is_empty() {
                            sids[i] == sid
                        } else {
                            self.skill_slots[i].sec_flags16() == slot.sec_flags16()
                                && self.skill_slots[i].ap_cost == slot.ap_cost
                                && self.skill_slots[i].fat_cost == slot.fat_cost
                                && self.skill_slots[i].min_r == slot.min_r
                                && self.skill_slots[i].max_r == slot.max_r
                                && self.skill_slots[i].hit_bonus == slot.hit_bonus
                                && self.skill_slots[i].dmg_mult_pct == slot.dmg_mult_pct
                                && self.skill_slots[i].arm_mult_pct == slot.arm_mult_pct
                                && self.skill_slots[i].dir_mult_pct == slot.dir_mult_pct
                                && self.slot_dmg_meta[i] == dmg_meta
                        }
                    } else {
                        self.skill_slots[i].sec_flags16() == slot.sec_flags16()
                            && self.skill_slots[i].ap_cost == slot.ap_cost
                            && self.skill_slots[i].fat_cost == slot.fat_cost
                            && self.skill_slots[i].min_r == slot.min_r
                            && self.skill_slots[i].max_r == slot.max_r
                            && self.skill_slots[i].hit_bonus == slot.hit_bonus
                            && self.skill_slots[i].dmg_mult_pct == slot.dmg_mult_pct
                            && self.skill_slots[i].arm_mult_pct == slot.arm_mult_pct
                            && self.skill_slots[i].dir_mult_pct == slot.dir_mult_pct
                            && self.slot_dmg_meta[i] == dmg_meta
                    };
                    if !same_sec {
                        continue;
                    }
                    if (self.skill_slots[i].flags & SSLOT_FL_USABLE) != 0 {
                        return Some(i);
                    }
                } else if let Some(ref sids) = slot_sids {
                    let old_u = (self.skill_slots[i].flags & SSLOT_FL_USABLE) != 0;
                    let new_u = (slot.flags & SSLOT_FL_USABLE) != 0;
                    if old_u && !new_u {
                        return Some(i);
                    }
                    if old_u && new_u {
                        // Preserve distinct usable concrete skill IDs sharing the same SSID (e.g. knock_out vs strike_down),
                        // while same-delivery-mode bomb duplicates deduplicate cleanly (hand vs sling are already separated above).
                        if !is_bomb_ssid && !sid.is_empty() && !sids[i].is_empty() && sids[i] != sid {
                            continue;
                        }
                        let old_aff = self.ap >= (self.skill_slots[i].ap_cost as i16)
                            && self.can_afford_skill_fat(self.skill_slots[i].fat_cost as i16);
                        let new_aff = self.ap >= (slot.ap_cost as i16)
                            && self.can_afford_skill_fat(slot.fat_cost as i16);
                        let keep_old = (old_aff && !new_aff)
                            || (old_aff == new_aff
                                && (self.skill_slots[i].ap_cost, self.skill_slots[i].fat_cost)
                                    <= (slot.ap_cost, slot.fat_cost));
                        if keep_old {
                            return Some(i);
                        }
                    }
                }
                self.skill_slots[i] = slot;
                self.slot_dmg_meta[i] = dmg_meta;
                if let Some(ref mut sids) = slot_sids {
                    if !sid.is_empty() {
                        sids[i] = sid.to_string();
                    }
                }
                return Some(i);
            }
        }
        if n < MAX_SKILL_SLOTS {
            self.skill_slots[n] = slot;
            self.slot_dmg_meta[n] = dmg_meta;
            if let Some(ref mut sids) = slot_sids {
                if !sid.is_empty() {
                    sids[n] = sid.to_string();
                }
            }
            self.n_skill_slots = (n + 1) as u8;
            return Some(n);
        }
        None
    }

    #[inline]
    pub fn find_skill_slot_idx(&self, ssid: u8) -> Option<usize> {
        let n = (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for i in 0..n {
            if self.skill_slots[i].ssid == ssid {
                return Some(i);
            }
        }
        None
    }

    #[inline]
    pub fn find_skill_slot(&self, ssid: u8) -> Option<&SkillSlot> {
        let n = (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for i in 0..n {
            if self.skill_slots[i].ssid == ssid {
                return Some(&self.skill_slots[i]);
            }
        }
        None
    }

    #[inline]
    pub fn find_skill_slot_with_meta(&self, ssid: u8) -> Option<(&SkillSlot, u8)> {
        let n = (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for i in 0..n {
            if self.skill_slots[i].ssid == ssid {
                return Some((&self.skill_slots[i], self.slot_dmg_meta[i]));
            }
        }
        None
    }

    #[inline]
    pub fn has_skill_slot(&self, ssid: u8) -> bool {
        self.find_skill_slot(ssid).is_some()
    }

    /// Return all concrete slot indices whose `ssid` matches any entry in `ssids`.
    #[inline]
    pub fn matching_skill_slot_indices(&self, ssids: &[u8]) -> ([usize; MAX_SKILL_SLOTS], usize) {
        let mut out = [0usize; MAX_SKILL_SLOTS];
        let mut cnt = 0usize;
        let n = (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for i in 0..n {
            if ssids.contains(&self.skill_slots[i].ssid) {
                out[cnt] = i;
                cnt += 1;
            }
        }
        (out, cnt)
    }

    /// Return `(min_r, max_r)` for an explicit slot index, falling back to `(def_min, def_max)`.
    #[inline]
    pub fn slot_range_by_idx(&self, idx: usize, def_min: i32, def_max: i32) -> (i32, i32) {
        let n = (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        if idx < n {
            let sl = &self.skill_slots[idx];
            ((sl.min_r as i32).max(0), (sl.max_r as i32).max(0))
        } else {
            (def_min, def_max)
        }
    }

    /// Canonical primary melee attack SSID priority order shared by `AttackProfile::primary_of`,
    /// `ATTACK_PRIMARY_KIND (53)`, `STEP_AND_ATTACK_KIND (54)`, `resolve_selected_skill_id`, and client `primaryRolloutSkill`.
    /// When both `actives.rf_great_cleave` and `actives.rf_heavy_cleave` exist, Great Cleave strictly precedes Heavy Cleave.
    pub const PRIMARY_MELEE_SSID_ORDER: [u8; 5] = [
        SSID_PRIMARY_MELEE,
        SSID_SPLIT_MAN,
        SSID_RF_GREAT_CLEAVE,
        SSID_RF_HEAVY_CLEAVE,
        SSID_ZOMBIE_ORC_BITE,
    ];

    /// Resolve the canonical primary attack `SkillSlot` index using the unified priority order.
    #[inline]
    pub fn primary_attack_slot_idx(&self) -> Option<usize> {
        let n = (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        if self.is_ranged() {
            return (0..n)
                .find(|&i| self.skill_slots[i].ssid == SSID_PRIMARY_RANGED && (self.skill_slots[i].flags & SSLOT_FL_USABLE) != 0)
                .or_else(|| (0..n).find(|&i| self.skill_slots[i].ssid == SSID_PRIMARY_RANGED));
        }
        // Pass 1: usable slots in exact canonical priority order
        for &want in &Self::PRIMARY_MELEE_SSID_ORDER {
            if let Some(i) = (0..n).find(|&i| {
                self.skill_slots[i].ssid == want && (self.skill_slots[i].flags & SSLOT_FL_USABLE) != 0
            }) {
                return Some(i);
            }
        }
        // Pass 2: fallback to any matching slot in exact canonical priority order
        for &want in &Self::PRIMARY_MELEE_SSID_ORDER {
            if let Some(i) = (0..n).find(|&i| self.skill_slots[i].ssid == want) {
                return Some(i);
            }
        }
        self.only_weapon_attack_slot_idx()
    }

    /// The plain blow of an enemy whose weapon has none under a primary id: the thrust of a fencing sword,
    /// the pound of a two-handed flail, the rupture of a goblin's spear.
    fn only_weapon_attack_slot_idx(&self) -> Option<usize> {
        if self.side == 0 || self.flags2 & FL2_LIVE_SKILLS == 0 {
            return None;
        }
        let fits = |i: usize| {
            let sl = &self.skill_slots[i];
            matches!(sl.ssid, SSID_SECONDARY_ATTACK | SSID_RUPTURE)
                && sl.flags & SSLOT_FL_RANGED == 0
                && sl.sec_flags16() & SEC_FL_LUNGE == 0
                && self.slot_wep_meta[i] & SWEP_SLAY_MOUNT == 0
        };
        let n = (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        (0..n).filter(|&i| fits(i)).min_by_key(|&i| self.skill_slots[i].flags & SSLOT_FL_USABLE == 0)
    }

    /// Return all equipped secondary attack slot indices (`SSID_SECONDARY_ATTACK`, `SSID_RUPTURE`,
    /// `SSID_ZOMBIE_ORC_BITE`, or non-primary `SSID_SPLIT_MAN` / `SSID_RF_HEAVY_CLEAVE` / `SSID_RF_GREAT_CLEAVE`).
    #[inline]
    pub fn secondary_attack_slot_indices(&self) -> ([usize; MAX_SKILL_SLOTS], usize) {
        let mut out = [0usize; MAX_SKILL_SLOTS];
        let mut cnt = 0usize;
        let pri_idx = self.primary_attack_slot_idx();
        let has_other_melee = self.has_skill_slot(SSID_PRIMARY_MELEE)
            || self.has_skill_slot(SSID_SPLIT_MAN)
            || self.has_skill_slot(SSID_RF_HEAVY_CLEAVE)
            || self.has_skill_slot(SSID_RF_GREAT_CLEAVE);
        let n = (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for i in 0..n {
            let ssid = self.skill_slots[i].ssid;
            if self.slot_wep_meta[i] & SWEP_SLAY_MOUNT != 0 {
                continue;
            }
            if (matches!(ssid, SSID_SECONDARY_ATTACK | SSID_RUPTURE) && pri_idx != Some(i))
                || ssid == SSID_PALE_RENDING_POUNCE
                || (!self.is_ranged()
                    && matches!(ssid, SSID_SPLIT_MAN | SSID_RF_HEAVY_CLEAVE | SSID_RF_GREAT_CLEAVE)
                    && pri_idx.is_some()
                    && pri_idx != Some(i))
                || (ssid == SSID_ZOMBIE_ORC_BITE && (has_other_melee || self.disarm_turns > 0))
            {
                out[cnt] = i;
                cnt += 1;
            }
        }
        (out, cnt)
    }

    /// Quoted hit chance change of a slot: a melee one against an adjacent target, a ranged one per tile.
    pub fn dist_of(&self, idx: Option<usize>) -> Option<i8> {
        idx.and_then(|i| self.slot_dist.get(i).copied()).filter(|&v| v != DIST_UNKNOWN)
    }

    /// `dist_of` a ranged skill, `fallback` when it was not quoted.
    pub fn quoted_dist(&self, ssid: u8, fallback: i32) -> i32 {
        self.dist_of(self.find_skill_slot_idx(ssid)).map_or(fallback, i32::from)
    }

    /// Slot of `actives.pale_slay_mount`, for walkers only. It is no general attack: only solid mounts can be slain.
    pub fn slay_mount_slot_idx(&self) -> Option<usize> {
        if self.mount.is_cavalry() {
            return None;
        }
        let n = usize::from(self.n_skill_slots).min(MAX_SKILL_SLOTS);
        (0..n).find(|&i| self.skill_slots[i].ssid != SSID_NONE
            && self.slot_wep_meta[i] & (SWEP_SLAY_MOUNT | SWEP_OFFHAND_ITEM) == SWEP_SLAY_MOUNT)
    }

    /// Return the equipped actor's secondary single-target attack slot paired with its `SDMG_*` metadata.
    #[inline]
    pub fn secondary_attack_slot_with_meta(&self) -> Option<(SkillSlot, u8)> {
        let (idxs, cnt) = self.secondary_attack_slot_indices();
        if cnt > 0 {
            let i = idxs[0];
            return Some((self.skill_slots[i], self.slot_dmg_meta[i]));
        }
        self.secondary_attack_slot().map(|sl| (sl, 0))
    }

    /// Return the equipped actor's universal secondary single-target attack slot (`SSID_SECONDARY_ATTACK`,
    /// `SSID_RUPTURE`), or `SSID_SPLIT_MAN` when paired with a separate primary melee attack, or a legacy weapon fallback.
    #[inline]
    pub fn secondary_attack_slot(&self) -> Option<SkillSlot> {
        let (idxs, cnt) = self.secondary_attack_slot_indices();
        if cnt > 0 {
            return Some(self.skill_slots[idxs[0]]);
        }
        if (self.flags2 & FL2_LIVE_SKILLS) == 0 && !self.is_ranged() {
            if (self.flags2 & FL2_FENCING_SWORD) != 0 {
                return Some(SkillSlot {
                    ssid: SSID_SECONDARY_ATTACK,
                    ap_cost: 4,
                    fat_cost: 25,
                    min_r: 2,
                    max_r: 2,
                    hit_bonus: if self.side == 0 { 0 } else { -20 },
                    dmg_mult_pct: 100,
                    arm_mult_pct: 0,
                    flags: SSLOT_FL_ATK | SSLOT_FL_USABLE,
                    dir_mult_pct: 0,
                    sec_flags: SEC_FL_LUNGE as u8,
                });
            }
            if (self.flags2 & FL2_HAS_HAMMER_WEP) != 0 {
                return Some(SkillSlot {
                    ssid: SSID_SECONDARY_ATTACK,
                    ap_cost: if self.is_2h() { 6 } else { 4 },
                    fat_cost: if self.is_2h() { 25 } else { 20 },
                    min_r: 1,
                    max_r: 1,
                    hit_bonus: 0,
                    dmg_mult_pct: 100,
                    arm_mult_pct: 200,
                    flags: SSLOT_FL_ATK | SSLOT_FL_USABLE,
                    dir_mult_pct: 0,
                    sec_flags: SEC_FL_MIN10_ARMOR_ONLY as u8,
                });
            }
            if (self.flags2 & FL2_HAS_FLAIL_WEP) != 0 && !self.is_2h() {
                return Some(SkillSlot {
                    ssid: SSID_SECONDARY_ATTACK,
                    ap_cost: 4,
                    fat_cost: 25,
                    min_r: 1,
                    max_r: 1,
                    hit_bonus: 0,
                    dmg_mult_pct: 100,
                    arm_mult_pct: 0,
                    flags: SSLOT_FL_ATK | SSLOT_FL_USABLE,
                    dir_mult_pct: 0,
                    sec_flags: SEC_FL_FORCE_HEAD as u8,
                });
            }
            if (self.flags2 & FL2_HAS_SWORD_WEP) != 0 && (self.flags2 & FL2_FENCING_SWORD) == 0 {
                return Some(SkillSlot {
                    ssid: SSID_SECONDARY_ATTACK,
                    ap_cost: if self.is_2h() { 5 } else { 4 },
                    fat_cost: if self.is_2h() { 22 } else { 18 },
                    min_r: 1,
                    max_r: 1,
                    hit_bonus: 5,
                    dmg_mult_pct: 100,
                    arm_mult_pct: 0,
                    flags: SSLOT_FL_ATK | SSLOT_FL_USABLE,
                    dir_mult_pct: 0,
                    sec_flags: SEC_FL_BLEED_GASH as u8,
                });
            }
        }
        None
    }

    /// Root-only live usability guard: returns true iff the live client explicitly reported (`SSLOT_FL_LIVE_CHECKED`)
    /// that `ssid` is NOT usable/affordable at the unmodified root state (prevents `PlanBFb` rejections!).
    /// Distinguishes a snapshot that already arrived with `quick_hands_spent == 1` (`live_qhs_at_root`)
    /// from a NEW item swap performed inside search (`quick_hands_spent != live_qhs_at_root || sim_swapped_in_turn != 0`).
    #[inline]
    pub fn is_live_slot_root_unusable(&self, ssid: u8) -> bool {
        if (self.flags2 & FL2_LIVE_SKILLS) == 0
            || self.used_skill != 0
            || self.quick_hands_spent != self.live_qhs_at_root
            || self.sim_swapped_in_turn != 0
            || self.tiles_moved != (self.live_tiles_moved_at_root as i8)
        {
            return false;
        }
        if let Some(sl) = self.find_skill_slot(ssid) {
            self.live_slot_blocked(sl)
        } else {
            false
        }
    }

    /// A fire lance burns once (`ignite_firelance_skill.consumeAmmo`); its thrust stays.
    pub fn burn_out_lance(&mut self) {
        for i in 0..usize::from(self.n_skill_slots).min(MAX_SKILL_SLOTS) {
            if self.slot_wep_meta[i] & SWEP_FLAMES != 0 {
                self.skill_slots[i] = SkillSlot::default();
                self.slot_wep_meta[i] = 0;
                self.skills &= !SK_AOE_SPLIT;
            }
        }
    }

    /// Root-only live usability guard for an explicit slot index.
    #[inline]
    pub fn is_live_slot_idx_root_unusable(&self, idx: usize) -> bool {
        if (self.flags2 & FL2_LIVE_SKILLS) == 0
            || self.used_skill != 0
            || self.quick_hands_spent != self.live_qhs_at_root
            || self.sim_swapped_in_turn != 0
            || self.tiles_moved != (self.live_tiles_moved_at_root as i8)
            || idx >= (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS)
        {
            return false;
        }
        self.live_slot_blocked(&self.skill_slots[idx])
    }

    /// Signature of multiplicative fatigue modifiers (`Worn Down`, `Decisive 2+`, `Tempo`) for `#117`.
    #[inline]
    pub fn current_necro_fat_sig(&self) -> u8 {
        let mut sig = 0u8;
        if (self.effects2 & EFF2_WORN_DOWN) != 0 {
            sig |= 1;
        }
        if (self.perks & PERK_DECISIVE) != 0 && self.decisive_stacks >= 2 {
            sig |= 2;
        }
        if self.is_tempo_enabled() {
            sig |= (self.tempo_fat_stacks.min(15)) << 2;
        }
        if self.pale.malaise {
            sig |= 1 << 6;
        }
        sig
    }

    #[inline]
    fn necro_fat_mult_from_sig(sig: u8) -> f32 {
        let mut mult = 1.0f32;
        if (sig & 2) != 0 {
            mult *= 0.85;
        }
        let tst = (sig >> 2) & 15;
        if tst > 0 {
            mult *= (1.0 - 0.05 * (tst as f32)).max(0.0);
        }
        if (sig & 1) != 0 {
            mult *= 1.1;
        }
        if (sig & (1 << 6)) != 0 {
            mult *= 1.2;
        }
        mult
    }

    /// `#117`: Single-pass final fatigue resolution for Raise Undead (`quote_bit=1`), Possess (`quote_bit=2`),
    /// and Flesh Reforge (`quote_bit=4`). Never double-applies `Worn Down` or flat `skill_fat_add` onto
    /// client `getFatigueCost()` quotes; if state changes mid-search, recovers raw base and recomputes ONCE.
    #[inline]
    pub fn necro_spell_ap_fat(&self, ssid: u8, quote_bit: u8, field_ap: i8, field_fat: i8) -> (i16, i16) {
        if (self.flags2 & FL2_LIVE_SKILLS) != 0 {
            if let Some(si) = self.find_skill_slot_idx(ssid) {
                if (self.skill_slots[si].flags & SSLOT_FL_LIVE_CHECKED) != 0 {
                    return self.slot_ap_fat_by_idx(si);
                }
            }
        }
        let ap = i16::from(field_ap).clamp(1, 9);
        if !self.uses_fatigue() {
            return (ap, 0);
        }
        let raw_q = i16::from(field_fat).max(0);
        if (self.live_necro_quotes & quote_bit) != 0 {
            let cur_sig = self.current_necro_fat_sig();
            if cur_sig == self.root_necro_fat_sig && self.skill_fat_add == self.root_necro_fat_add {
                return (ap, raw_q);
            }
            let root_mult = Self::necro_fat_mult_from_sig(self.root_necro_fat_sig).max(0.1);
            let est_base = (((raw_q - i16::from(self.root_necro_fat_add)).max(0) as f32) / root_mult)
                .round()
                .max(0.0) as i16;
            return (ap, self.active_skill_fat_cost(est_base));
        }
        (ap, self.active_skill_fat_cost(raw_q))
    }

    /// Unified bag Throw Net cost `(swap_ap, skill_ap, skill_fat)`: prefers exact live client quote `bagNetC`
    /// at unmodified root, otherwise applies exact Reforged rules (`25` base fat, `19` with Throwing Mastery,
    /// `quick_hands_swap_ap` strictly for `PERK_QUICK_HANDS`, and `perk.rf_offhand_training` 0 AP for light net).
    #[inline]
    pub fn bag_net_ap_fat(&self) -> (i16, i16, i16) {
        let unmodified_root = self.used_skill == 0
            && self.sim_swapped_in_turn == 0
            && self.quick_hands_spent == self.live_qhs_at_root;
        if unmodified_root && self.bag_net_cost[0] == -2 {
            return (99, 99, 99);
        }
        if unmodified_root && self.bag_net_cost[0] >= 0 {
            let sw = i16::from(self.bag_net_cost[0]);
            let ap = i16::from(self.bag_net_cost[1]);
            let fat = if self.uses_fatigue() { i16::from(self.bag_net_cost[2]) } else { 0 };
            return (sw, ap, fat);
        }
        // Legacy fallback (`bag_net_cost[0] == -1`): equipping an offhand net while wielding a 2H weapon
        // requires unequipping the 2H weapon, which is NOT free under Quick Hands (4 AP swap).
        let sw_ap = if self.is_2h() {
            4
        } else {
            crate::combat::quick_hands_swap_ap(self, false, false)
        };
        let base_fat = if (self.perks & PERK_MAST_THROWING) != 0 { 19 } else { 25 };
        let (mut net_ap, mut net_fat) =
            self.adjust_dynamic_skill_ap_fat(None, SSID_THROW_NET, 5, base_fat);
        if (self.perks2 & PERK2_OFFHAND_TRAINING) != 0
            && self.offhand_train_spent == 0
            && self.bag_net_light != 0
            && !self.is_2h()
            && !self.has_shield()
        {
            net_ap = 0;
        }
        if !self.uses_fatigue() {
            net_fat = 0;
        }
        (sw_ap, net_ap, net_fat)
    }

    /// Unified bag Disarm (whip) cost `(swap_ap, skill_ap, skill_fat)`: prefers exact live client quote `bagDisC`
    /// at unmodified root, otherwise applies exact Reforged rules (`30` base fat, `23` with Cleaver Mastery).
    #[inline]
    pub fn bag_disarm_ap_fat(&self) -> (i16, i16, i16) {
        let unmodified_root = self.used_skill == 0
            && self.sim_swapped_in_turn == 0
            && self.quick_hands_spent == self.live_qhs_at_root;
        if unmodified_root && self.bag_dis_cost[0] == -2 {
            return (99, 99, 99);
        }
        if unmodified_root && self.bag_dis_cost[0] >= 0 {
            let sw = i16::from(self.bag_dis_cost[0]);
            let ap = i16::from(self.bag_dis_cost[1]);
            let fat = if self.uses_fatigue() { i16::from(self.bag_dis_cost[2]) } else { 0 };
            return (sw, ap, fat);
        }
        let sw_ap = crate::combat::quick_hands_swap_ap(self, false, false);
        let base_fat = if (self.perks & PERK_MAST_CLEAVER) != 0 { 23 } else { 30 };
        let (dis_ap, mut dis_fat) =
            self.adjust_dynamic_skill_ap_fat(None, SSID_DISARM, 5, base_fat);
        if !self.uses_fatigue() {
            dis_fat = 0;
        }
        (sw_ap, dis_ap, dis_fat)
    }

    /// Unified bag hand-thrown bomb cost `(swap_ap, skill_ap, skill_fat)`: prefers exact per-subtype
    /// live client quote `bagBombCM[sub]` at unmodified root (never sharing one item's quote across other
    /// bomb types!), otherwise applies exact Reforged rules (`20` base fat, `15` for Grave Chill + Throwing Mastery).
    #[inline]
    pub fn bag_bomb_ap_fat(&self, sub: i16, bit: u8, ssid: u8) -> (i16, i16, i16) {
        let unmodified_root = self.used_skill == 0
            && self.sim_swapped_in_turn == 0
            && self.quick_hands_spent == self.live_qhs_at_root;
        if unmodified_root && (0..6).contains(&sub) {
            let q = self.bag_bomb_costs[sub as usize];
            if q[0] >= 0 {
                let sw = i16::from(q[0]);
                let ap = i16::from(q[1]);
                let fat = if self.uses_fatigue() { i16::from(q[2]) } else { 0 };
                return (sw, ap, fat);
            }
            // Explicit `bagBombCM` present on new client packet: an omitted subtype means the bomb
            // is currently unswappable/unaffordable at unmodified root (never fall back to legacy formula).
            if self.has_live_bag_bomb_map != 0 {
                return (99, 99, 99);
            }
        }
        let sw_ap = crate::combat::quick_hands_swap_ap(self, false, false);
        let def_fat = if sub == BOMB_SUB_GRAVE_CHILL && (self.perks & PERK_MAST_THROWING) != 0 {
            15
        } else {
            20
        };
        let (mut ap_c, fat_c) = self.adjust_dynamic_skill_ap_fat(None, ssid, 5, def_fat);
        if (self.perks2 & PERK2_OFFHAND_TRAINING) != 0
            && self.offhand_train_spent == 0
            && !self.is_2h()
            && !self.has_shield()
            && (self.bag_bomb_light_mask & bit) != 0
        {
            ap_c = 0;
        }
        (sw_ap, ap_c, fat_c)
    }

    /// A new turn opens the skills the client called unusable, except those used up for the battle.
    /// Enemies are captured on somebody else's turn, mostly with too few action points left.
    pub fn unlock_skills(&mut self) {
        for slot in &mut self.skill_slots[..usize::from(self.n_skill_slots).min(MAX_SKILL_SLOTS)] {
            if !is_used_up_for_good(slot.ssid) {
                slot.flags |= SSLOT_FL_USABLE;
            }
        }
    }

    #[inline]
    fn live_slot_blocked(&self, sl: &SkillSlot) -> bool {
        // An unusable pounce slot captured after spending it must not lock the next turn.
        // The explicit round test still blocks every same-round attempt.
        if sl.ssid == SSID_PALE_RENDING_POUNCE && self.pounce_used_round != 0 && self.live_step_tile < 0 {
            return false;
        }
        if matches!(sl.ssid, SSID_PASSING_STEP | SSID_GAIN_GROUND | SSID_MOVE_UNDER_COVER)
            && !self.has_live_step_quote()
        {
            return false;
        }
        (sl.flags & SSLOT_FL_LIVE_CHECKED) != 0 && (sl.flags & SSLOT_FL_USABLE) == 0
    }

    /// True when the given `(slot_idx, ssid)` is granted by an equipped offhand item (`perk.rf_offhand_training` #90).
    #[inline]
    pub fn is_offhand_skill_slot(&self, slot_idx: Option<usize>, ssid: u8) -> bool {
        if let Some(idx) = slot_idx {
            if idx < MAX_SKILL_SLOTS && (self.slot_wep_meta[idx] & SWEP_OFFHAND_ITEM) != 0 {
                return true;
            }
        }
        match ssid {
            SSID_THROW_NET | SSID_RF_NET_PULL => (self.skills & SK_THROW_NET) != 0 || (self.flags2 & FL2_HAS_OFFHAND_NET) != 0,
            SSID_SHIELDWALL | SSID_SHIELD_BASH | SSID_COVER_ALLY => self.has_shield(),
            SSID_KNOCK_BACK => {
                self.has_shield()
                    && slot_idx.map_or(true, |idx| {
                        idx >= MAX_SKILL_SLOTS || (self.skill_slots[idx].sec_flags & 1) == 0
                    })
            }
            SSID_BOMB_FIRE | SSID_BOMB_DAZE | SSID_BOMB_SMOKE | SSID_BOMB_ACID | SSID_BOMB_HOLY => {
                if let Some(idx) = slot_idx {
                    if idx < MAX_SKILL_SLOTS {
                        return (self.skill_slots[idx].sec_flags & BOMB_SLOT_FL_SLING) == 0;
                    }
                }
                let bit = match ssid {
                    SSID_BOMB_FIRE => BOMB_FIRE,
                    SSID_BOMB_DAZE => BOMB_DAZE,
                    SSID_BOMB_SMOKE => BOMB_SMOKE,
                    SSID_BOMB_ACID => BOMB_ACID,
                    _ => BOMB_HOLY,
                };
                (self.bomb_mask & bit) != 0 && (self.sling_bomb_mask & bit) == 0 && (self.bag_bomb_mask & bit) == 0
            }
            SSID_BOMB_GRAVE_CHILL => (self.bomb_mask & BOMB_GRAVE_CHILL) != 0 && (self.bag_bomb_mask & BOMB_GRAVE_CHILL) == 0,
            _ => false,
        }
    }

    #[inline]
    pub fn has_free_offhand_skill_ready(&self) -> bool {
        (self.perks2 & PERK2_OFFHAND_TRAINING) != 0
            && self.offhand_train_spent == 0
            && self.offhand_stam_mod > -10
    }

    /// Centralized dynamic AP/Fatigue pricing for #73 Combo, #75 Hip Shooter, #77 Opportunist,
    /// #90 Offhand Training, and #95 Worn Down fatigue multiplier.
    /// An attack that `perk.rf_swift_stabs` makes cheaper.
    fn is_dagger_thrust(&self, slot: usize) -> bool {
        slot < MAX_SKILL_SLOTS && self.flags2 & FL2_HAS_DAGGER_WEP != 0 && self.skill_slots[slot].flags & SSLOT_FL_RANGED == 0
            && self.is_main_attack(slot) && self.slot_dmg_meta[slot] & SDMG_PIERCING != 0
    }

    /// Takes the discounts of `perk.rf_swift_stabs` and `perk.rf_vanquisher` out of the live prices;
    /// `adjust_dynamic_skill_ap_fat` grants them while they hold.
    pub(super) fn restore_skill_prices(&mut self) {
        let drive = self.talents.drive;
        for i in 0..usize::from(self.n_skill_slots).min(MAX_SKILL_SLOTS) {
            let (quoted, base) = (self.skill_slots[i].ap_cost, self.slot_base_ap[i]);
            if quoted <= 0 {
                continue;
            }
            if drive.vanquishing {
                self.skill_slots[i].ap_cost = if base > 0 && base / 2 == quoted { base } else { 2 * quoted };
            }
            if drive.stabbing && self.is_dagger_thrust(i) {
                let full = base - i8::from(self.perks2 & PERK2_MAST_DAGGER != 0);
                self.skill_slots[i].ap_cost = if quoted > 2 || base <= 0 { quoted + 2 } else { full.clamp(2, 4) };
            }
        }
    }

    /// First unbakes root dynamic discounts from live slots, then applies current rollout perk state.
    #[inline]
    pub fn adjust_dynamic_skill_ap_fat(&self, slot_idx: Option<usize>, ssid: u8, raw_ap: i16, raw_fat: i16) -> (i16, i16) {
        let is_live = (self.flags2 & FL2_LIVE_SKILLS) != 0 && slot_idx.is_some();
        let fat_add = slot_idx
            .and_then(|idx| (idx < MAX_SKILL_SLOTS).then_some(self.slot_fat_add[idx] as i16))
            .unwrap_or(self.skill_fat_add as i16);
        // A live 0 AP quote only covers removing the active wraps.
        if ssid == SSID_UC_FUNERAL_SHROUDS {
            let price = if self.effects2 & EFF2_UC_FUNERAL_SHROUDS != 0 {
                0
            } else if raw_ap > 0 {
                raw_ap
            } else {
                slot_idx.and_then(|i| self.slot_base_ap.get(i)).copied().filter(|&v| v > 0).map_or(3, i16::from)
            };
            return (price, 0);
        }
        let mut ap = raw_ap.max(0);
        let mut fat = if is_live {
            raw_fat.max(0)
        } else {
            self.active_skill_fat_cost_with_add(raw_fat.max(0), fat_add)
        };
        let is_quick_shot = ssid == SSID_PRIMARY_RANGED
            && (self.flags & FL_IS_BOW) != 0
            && (self.pri_is_quick_shot != 0 || (!is_live && (self.perks2 & PERK2_HIP_SHOOTER) != 0));
        let is_throw_atk = (self.flags & FL_IS_THROW) != 0
            && matches!(ssid, SSID_PRIMARY_RANGED | SSID_SECONDARY_ATTACK);

        // Step 1: Unbake root dynamic perk/effect modifiers from live slots so mid-turn state flips stay exact.
        // Flat fatigue adjustments (`FatigueOnSkillUse + SkillCostAdjustments.FatigueAdjust`) sit OUTSIDE the
        // multiplicative `FatigueEffectMult` term (`base * 1.1 + flat_add`, never `(base + flat_add) * 1.1`).
        // When `slot_fat_raw[idx] >= 0.0` is provided (`skFatRaw`, 4-decimal f32), compute from exact unrounded
        // pre-Worn-Down base so fractional products match live `skill.getFatigueCost()`
        // (`12.75 * 1.1 = 14.025 -> 14`, `18.225 * 1.1 = 20.0475 -> 20`).
        if is_live {
            let raw_mult_opt = slot_idx
                .filter(|&idx| idx < MAX_SKILL_SLOTS && self.slot_fat_raw[idx] >= 0.0)
                .map(|idx| self.slot_fat_raw[idx] as f64);
            let (now, root) = (self.skill_fat_mult(), self.root_fat_effect);
            if (now - root).abs() > 1e-4 && (fat > 0 || raw_mult_opt.is_some()) {
                let base = raw_mult_opt.unwrap_or_else(|| f64::from((f32::from((fat - fat_add).max(0)) / root).floor()));
                let raw = base * f64::from(now) + (fat_add as f64);
                fat = ((raw * 10.0).round() / 10.0).ceil().max(0.0) as i16;
            }
            if (self.perks2 & PERK2_OFFHAND_TRAINING) != 0 {
                if let Some(idx) = slot_idx {
                    if idx < MAX_SKILL_SLOTS && (self.root_offhand_train_disc_mask & (1u32 << idx)) != 0 {
                        let base_ap = if self.slot_base_ap[idx] > 0 {
                            self.slot_base_ap[idx] as i16
                        } else {
                            match ssid {
                                SSID_THROW_NET => if (self.effects2 & EFF2_ANGLER_NET_6AP) != 0 { 6 } else { 4 },
                                SSID_RF_NET_PULL => 6,
                                SSID_BOMB_FIRE | SSID_BOMB_DAZE | SSID_BOMB_SMOKE | SSID_BOMB_ACID | SSID_BOMB_HOLY | SSID_BOMB_GRAVE_CHILL => 5,
                                SSID_COVER_ALLY => 4,
                                _ => 4,
                            }
                        };
                        ap = base_ap;
                    }
                }
            }
            if (self.perks2 & PERK2_OPPORTUNIST) != 0 && is_throw_atk {
                if self.root_opp_state == 2 {
                    ap = (self.pri_ap as i16).max(4);
                    fat = (fat * 2).max(self.pri_fat as i16);
                } else if self.root_opp_state == 1 {
                    ap = (ap * 2).max(self.pri_ap as i16);
                }
            }
            if (self.perks2 & PERK2_HIP_SHOOTER) != 0 && is_quick_shot {
                ap += 1;
                if self.root_hip_cnt > 0 {
                    let hm0 = 1.0 + 0.10 * (self.root_hip_cnt as f32);
                    fat = ((fat as f32) / hm0).round() as i16;
                }
            }
            if (self.perks2 & PERK2_COMBO) != 0 && self.root_combo_active != 0 {
                let was_disc = if self.root_combo_disc_mask != 0 {
                    slot_idx.map_or(false, |idx| idx < MAX_SKILL_SLOTS && (self.root_combo_disc_mask & (1u32 << idx)) != 0)
                } else {
                    ap >= 3
                };
                if was_disc {
                    ap += 1;
                }
            }
        }

        // Step 2: Apply current dynamic rollout modifiers (#75 Hip Shooter -> #73 Combo -> #77 Opportunist -> #90 Offhand Training).
        if (self.perks2 & PERK2_HIP_SHOOTER) != 0 && is_quick_shot {
            ap = (ap - 1).max(0);
            if self.hip_shooter_cnt > 0 {
                fat = ((fat as f32) * (1.0 + 0.10 * (self.hip_shooter_cnt as f32))).floor() as i16;
            }
        }
        if (self.perks2 & PERK2_COMBO) != 0 && self.combo_active != 0 && ap > 3 {
            ap -= 1;
        }
        if (self.perks2 & PERK2_OPPORTUNIST) != 0 && is_throw_atk {
            if self.opp_primed != 0 {
                ap = 0;
                fat = ((fat as f32) * 0.5).floor() as i16;
            } else if self.opp_attacks_rem > 0 && self.opp_turns_rem > 0 && ap > 1 {
                ap /= 2;
            }
        }
        if self.has_free_offhand_skill_ready() && self.is_offhand_skill_slot(slot_idx, ssid) {
            ap = 0;
        }
        let drive = &self.talents.drive;
        if drive.stabbing && ap > 2 && slot_idx.is_some_and(|i| self.is_dagger_thrust(i)) {
            ap = (ap - 2).max(2);
        }
        if drive.vanquishing && ap > 1 {
            ap /= 2;
        }
        (ap, fat)
    }

    #[inline]
    pub fn slot_ap_fat_by_idx(&self, idx: usize) -> (i16, i16) {
        if idx < (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
            let sl = &self.skill_slots[idx];
            self.adjust_dynamic_skill_ap_fat(Some(idx), sl.ssid, sl.ap_cost as i16, sl.fat_cost as i16)
        } else {
            (4, 10)
        }
    }

    /// Single source of truth for skill `(ap_cost, fat_cost)`:
    /// Uses live/hydrated `SkillSlot` directly when present (avoiding double-discounting),
    /// falling back to template defaults + dynamic perk pricing (#73/#75/#77).
    #[inline]
    pub fn reload_quote(&self) -> Option<(i16, i16)> {
        let gun = self.flags2 & FL2_HAS_FIREARM != 0;
        let sid = if gun { SSID_RELOAD_HANDGONNE } else { SSID_RELOAD };
        // Procedural crossbow actors can have only the weapon flags. A live
        // slot list, when present, still controls the root decision.
        if self.skills & SK_RELOAD == 0 && self.flags2 & FL2_LIVE_SKILLS != 0
            || !gun && self.flags & FL_IS_XBOW == 0
            || self.flags & FL_IS_LOADED != 0 || self.ammo <= 0 || self.cannot_reload_in_saddle()
            || self.is_live_slot_root_unusable(sid) {
            return None;
        }
        Some(if gun {
            let trained = !self.crossbow_mastery_known || self.perks & PERK_MAST_XBOW != 0;
            self.slot_ap_fat(sid, if trained { 6 } else { 9 }, if trained { 15 } else { 20 })
        } else { self.bolt_reload_cost() })
    }

    #[inline]
    pub fn bolt_reload_cost(&self) -> (i16, i16) {
        // A loaded crossbow adds the reload skill only after the shot.
        // Prefer a live quote. Earlier packets did not encode the mastery separately.
        let trained = self.perks & PERK_MAST_XBOW != 0
            || !self.crossbow_mastery_known && (self.enemy_reply || self.side != 0);
        self.slot_ap_fat(SSID_RELOAD, 4, if trained { 15 } else { 20 })
    }

    #[inline]
    pub fn slot_ap_fat(&self, ssid: u8, def_ap: i16, def_fat: i16) -> (i16, i16) {
        if let Some(idx) = self.find_skill_slot_idx(ssid) {
            let sl = &self.skill_slots[idx];
            self.adjust_dynamic_skill_ap_fat(Some(idx), ssid, sl.ap_cost as i16, sl.fat_cost as i16)
        } else {
            self.adjust_dynamic_skill_ap_fat(None, ssid, def_ap, def_fat)
        }
    }

    #[inline]
    pub(crate) fn raise_terms(&self, bgp: bool) -> (i16, i16, i32, i32) {
        if bgp {
            let (ap, fat) = self.necro_spell_ap_fat(SSID_RAISE_UNDEAD, 1, self.raise_ap, self.raise_fat);
            (ap, fat, 1, i32::from(self.raise_range))
        } else {
            // Vanilla raise_undead costs 3/10 at 1..=99. A narrower
            // explicitly quoted spell must stay narrow throughout the search.
            let (ap, fat) = self.slot_ap_fat(SSID_RAISE_UNDEAD, 3, 10);
            let (near, far) = self.slot_range(SSID_RAISE_UNDEAD, 1, 99);
            (ap, fat, near, far)
        }
    }

    #[inline]
    pub fn slot_range(&self, ssid: u8, def_min: i32, def_max: i32) -> (i32, i32) {
        if let Some(sl) = self.find_skill_slot(ssid) {
            ((sl.min_r as i32).max(0), (sl.max_r as i32).max(0))
        } else {
            (def_min, def_max)
        }
    }

    /// Push a swappable bag weapon slot (capped at `MAX_BAG_WEAPON_SLOTS = 2`).
    #[inline]
    pub fn push_bag_weapon(&mut self, slot: BagWeaponSlot) {
        if slot.kind == BAG_WEP_EMPTY {
            return;
        }
        let n = (self.n_bag_weapons as usize).min(MAX_BAG_WEAPON_SLOTS);
        if n < MAX_BAG_WEAPON_SLOTS {
            self.bag_weapons[n] = slot;
            self.n_bag_weapons = (n + 1) as u8;
        }
    }

    /// Hydrate `[SkillSlot; 16]` directly from live Squirrel `skSlots` payload.
    /// Backward-compatible with 7-tuple (Gen 85/86), 10-tuple (Gen 87), and 11-tuple (Gen 88 `dmg_meta`) formats:
    /// `[sid_str, ap, fat, rmin, rmax, hitb, flags, dmgPct?, armPct?, dirPct?, dmgMeta?]`.
    pub fn parse_live_skill_slots(&mut self, arr: &[Value]) {
        let mut tmp_map = LiveActorSkillMap::default();
        self.parse_live_skill_slots_with_map(arr, &mut tmp_map);
    }

    /// Hydrate `[SkillSlot; 16]` from live Squirrel `skSlots` and record the exact slot->`"actives.*"`
    /// mapping (`map.slot_sids`) plus raw col-6 flags (`map.raw_rows`) in a single pass.
    pub fn parse_live_skill_slots_with_map(&mut self, arr: &[Value], map: &mut LiveActorSkillMap) {
        self.n_skill_slots = 0;
        self.skill_slots = [SkillSlot::default(); MAX_SKILL_SLOTS];
        self.slot_dmg_meta = [0; MAX_SKILL_SLOTS];
        self.slot_fat_add = [self.skill_fat_add; MAX_SKILL_SLOTS];
        self.slot_dist = [DIST_UNKNOWN; MAX_SKILL_SLOTS];
        self.live_spear_zero_baked = 0;
        self.live_rider_actions = 0;
        *map = LiveActorSkillMap::default();
        let mut set_pri = false;
        for (raw_i, item) in arr.iter().enumerate() {
            let Some(a) = item.as_array() else { continue; };
            if a.len() < 5 { continue; }
            let sid = a[0].as_str().unwrap_or("");
            if let Some(action)=super::RiderAction::from_sid(sid) {
                let flags=a.get(6).and_then(|x|x.as_u64()).unwrap_or(8) as u16;
                action.store(self,flags & SSLOT_FL_USABLE != 0);
                if action==super::RiderAction::Shriek {self.flight.shriek=true;}
                continue;
            }
            if self.mount.riding && is_barred_in_saddle(sid) {
                self.mount.foot.spearwall |= sid == "actives.spearwall";
                continue;
            }
            // The wolf under a goblin; a wolf on its own pays for its bite.
            if sid == "actives.wolf_bite" && a[1].as_i64() == Some(0) {
                self.beast.steed_bites = true;
                self.beast.uses = u8::from(a.get(6).and_then(|x| x.as_i64()).unwrap_or(8) & 8 == 0);
                continue;
            }
            let mut ssid = ssid_from_name(sid);
            if sid == "actives.hand_to_hand" && self.disarm_turns > 0 { ssid = SSID_DISARMED_FISTS; }
            let tac_b = tac_bit_from_sid(sid);
            let bomb_b = bomb_bit_from_sid(sid);
            let mut sec_fl = sec_flags_from_sid(sid);
            let raw_ap = a[1].as_i64().unwrap_or(4);
            let ap = if is_zoc_strike(ssid) {
                raw_ap.clamp(0, 99) as i8
            } else {
                raw_ap.clamp(0, 12) as i8
            };
            let fat = a[2].as_i64().unwrap_or(10).clamp(0, 80) as i8;
            let rmin = a[3].as_i64().unwrap_or(1).clamp(0, 12) as i8;
            // Global spells use 99 or 999. Both cover the entire tactical map.
            let rmax = a[4].as_i64().unwrap_or(1).clamp(0, 99) as i8;
            let hitb = a.get(5).and_then(|x| x.as_i64()).unwrap_or(0).clamp(-30, 40) as i8;
            let fl = ((a.get(6).and_then(|x| x.as_u64()).unwrap_or(0) as u16) & SSLOT_FL_BASE_MASK) | SSLOT_FL_LIVE_CHECKED;
            if !sid.is_empty() {
                map.raw_rows.push((sid.to_string(), ap, fat, fl));
            }
            let dmg_pct: u8 = a
                .get(7)
                .and_then(|x| x.as_u64())
                .filter(|&v| v > 0)
                .map(|v| v.min(255) as u8)
                .unwrap_or_else(|| match sid {
                    "actives.aimed_shot" => 110,
                    "actives.bgp_devastating_blow" | "actives.bgp_devastating_sweep" => 140,
                    _ => 100,
                });
            let mut arm_pct: u8 = a
                .get(8)
                .and_then(|x| x.as_u64())
                .map(|v| v.min(255) as u8)
                .unwrap_or(0);
            let dir_pct: u8 = a
                .get(9)
                .and_then(|x| x.as_u64())
                .map(|v| v.min(255) as u8)
                .unwrap_or(0);
            let dmg_meta: u8 = a
                .get(10)
                .and_then(|x| x.as_u64())
                .map(|v| (v & 0xFF) as u8)
                .unwrap_or(0);
            if sid == "actives.gorge" {
                let had_damage = self.dmg_max > 1;
                self.set_gorge();
                if arm_pct == 0 || !had_damage {
                    arm_pct = GORGE_ARMOR_PCT;
                }
            }
            if tac_b != 0 {
                self.tac_abil_mask |= tac_b;
                if (tac_b & TAC_BGP_DISCERNING) != 0 && self.discerning_uses_left == 0 {
                    self.discerning_uses_left = 3;
                }
                if (tac_b & TAC_SB_HEAL) != 0 && self.sb_heal_charges == 0 {
                    self.sb_heal_charges = 3;
                }
            }
            if bomb_b != 0 {
                self.bomb_mask |= bomb_b;
            }
            let is_non_aoe_atk = (fl & SSLOT_FL_ATK) != 0 && (fl & SSLOT_FL_AOE) == 0;
            let is_aoe_atk = (fl & (SSLOT_FL_ATK | SSLOT_FL_AOE)) == (SSLOT_FL_ATK | SSLOT_FL_AOE);
            if ssid == SSID_NONE && is_aoe_atk && !self.has_skill_slot(SSID_AOE_SWEEP) {
                ssid = SSID_AOE_SWEEP;
            } else if ssid == SSID_NONE && is_non_aoe_atk && raw_ap <= 12 {
                if !set_pri {
                    ssid = if (fl & SSLOT_FL_RANGED) != 0 {
                        SSID_PRIMARY_RANGED
                    } else {
                        SSID_PRIMARY_MELEE
                    };
                } else {
                    ssid = SSID_SECONDARY_ATTACK;
                }
            } else if matches!(ssid, SSID_PRIMARY_MELEE | SSID_PRIMARY_RANGED) && set_pri {
                ssid = SSID_SECONDARY_ATTACK;
            }
            if sid == "actives.quick_shot" {
                self.pri_is_quick_shot = 1;
            }
            if ssid == SSID_NONE { continue; }
            if sid == "actives.rf_swordmaster_kick" {
                sec_fl |= 1;
            }
            if (bomb_b & BOMB_SLING_RANGE) != 0 {
                sec_fl |= BOMB_SLOT_FL_SLING as u16;
            }
            let selected = self.push_skill_slot_with_meta_and_sid(
                SkillSlot {
                    ssid,
                    ap_cost: ap,
                    fat_cost: fat,
                    min_r: rmin,
                    max_r: rmax,
                    hit_bonus: hitb,
                    dmg_mult_pct: dmg_pct,
                    arm_mult_pct: arm_pct,
                    flags: fl,
                    dir_mult_pct: dir_pct,
                    sec_flags: 0,
                }
                .with_sec_flags16(sec_fl),
                dmg_meta,
                sid,
                Some(&mut map.slot_sids),
            );
            if let Some(idx) = selected {
                if idx < MAX_SKILL_SLOTS {
                    if ssid == SSID_SECONDARY_ATTACK && matches!(sid, "actives.overhead_strike" | "actives.smite") && self.pri_is_overhead == 0 {
                        self.pri_is_overhead = 2 + idx as u8;
                    }
                    map.raw_row_idx[idx] = raw_i.min(127) as i8;
                    if let Some(v_fa) = a.get(11).and_then(|x| x.as_i64()) {
                        self.slot_fat_add[idx] = v_fa.clamp(-40, 40) as i8;
                    }
                }
            }
            // Track live bomb slots cleanly: hand-thrown (1-3) and sling-launched (2-6) coexist as separate slots,
            // so seeing a hand bomb must NEVER clear `sling_bomb_mask` for a coexisting sling bomb of the same subtype.
            if bomb_b != 0 {
                let bit = bomb_b & BOMB_ANY_MASK;
                self.bomb_mask |= bit;
                if (bomb_b & BOMB_SLING_RANGE) != 0 {
                    self.sling_bomb_mask |= bit;
                    self.bomb_mask |= BOMB_SLING_RANGE;
                }
            }
            match ssid {
                SSID_SHIELDWALL => self.skills |= SK_SHIELDWALL,
                SSID_SPEARWALL => self.skills |= SK_SPEARWALL,
                SSID_RIPOSTE => self.skills |= SK_RIPOSTE,
                SSID_INDOMITABLE => self.skills |= SK_INDOMITABLE,
                SSID_ADRENALINE => self.skills |= SK_ADRENALINE,
                SSID_RECOVER => self.skills |= SK_RECOVER,
                SSID_ROTATION => self.skills |= SK_ROTATION,
                SSID_FOOTWORK => self.skills |= SK_FOOTWORK,
                SSID_RALLY => self.skills |= SK_RALLY,
                SSID_STUN | SSID_PALE_HEAVY_STOMP => self.skills |= SK_STUN,
                SSID_DISARM => self.skills |= SK_DISARM,
                SSID_THROW_NET => self.skills |= SK_THROW_NET,
                SSID_POCKET_SAND => {
                    self.skills |= SK_POCKET_SAND;
                    if (fl & SSLOT_FL_USABLE) != 0 && self.pocket_sand_uses == 0 {
                        self.pocket_sand_uses = 1;
                    }
                }
                SSID_THROW_DIRT => self.skills |= SK_THROW_DIRT,
                SSID_RF_BEARDED_BLADE => self.tac_abil_mask |= TAC_RF_BEARDED_BLADE,
                SSID_RF_FOLLOW_UP => self.tac_abil_mask |= TAC_RF_FOLLOW_UP,
                SSID_RF_NET_PULL => self.tac_abil_mask |= TAC_RF_NET_PULL,
                SSID_TAIL_SLAM => self.tac_abil_mask |= TAC_MON_TAIL_SLAM,
                SSID_TAIL_SLAM_BIG => self.tac_abil_mask |= TAC_MON_TAIL_SLAM_BIG,
                SSID_TAIL_SLAM_SPLIT => self.tac_abil_mask |= TAC_MON_TAIL_SLAM_SPLIT,
                SSID_TAIL_SLAM_ZOC => self.tac_abil_mask |= TAC_MON_TAIL_SLAM_ZOC,
                SSID_SWEEP_ZOC
                | SSID_UC_BLOOD_FLIGHT
                | SSID_UC_CONSUME_LIFE
                | SSID_UC_FUNERAL_SHROUDS
                | SSID_UC_INFECT_CORPSE
                | SSID_UC_NECROSAVANT_BITE
                | SSID_UC_RAISE_DEAD
                | SSID_UC_SUMMON_MINION
                | SSID_UC_WAVE_OF_TERROR => {}
                SSID_KNOCK_BACK => self.skills |= SK_KNOCK_BACK,
                SSID_REPEL => self.skills |= SK_KNOCK_BACK | SK_REPEL,
                SSID_PUMMEL => self.skills |= SK_KNOCK_BACK | SK_PUMMEL,
                SSID_SHIELD_BASH => self.skills |= SK_SHIELD_BASH,
                SSID_SPLIT_SHIELD => self.skills |= SK_SPLIT_SHIELD,
                SSID_HOOK => { self.skills |= SK_HOOK; self.hook_ap = ap; self.hook_fat = fat; }
                SSID_DECAPITATE => self.skills |= SK_DECAPITATE,
                SSID_PUNCTURE => { self.skills |= SK_PUNCTURE; self.puncture_ap = ap; self.puncture_fat = fat; }
                SSID_AOE_SWEEP => self.skills |= SK_AOE_SWEEP,
                SSID_AOE_REAP => {
                    self.skills |= SK_AOE_THRESH_REAP;
                    self.flags2 |= FL2_AOE_IS_REAP;
                }
                SSID_AOE_THRESH => self.skills |= SK_AOE_THRESH_REAP,
                SSID_PALE_ARROW_RAIN => {}
                SSID_AOE_SPLIT => self.skills |= SK_AOE_SPLIT,
                SSID_CHARGE => self.flags2 |= FL2_HAS_CHARGE,
                SSID_SWORDMASTER_CHARGE => { self.skills |= SK_JUGGERNAUT_CHARGE; self.perks2 |= PERK2_JUGGERNAUT; }
                SSID_LINE_BREAKER => {
                    if sid == "actives.rf_line_breaker_onslaught" {
                        self.perks2 |= PERK2_ONSLAUGHT_TEMP_LB;
                    } else {
                        self.flags2 |= FL2_HAS_LINE_BREAKER;
                    }
                }
                SSID_WARCRY => self.flags2 |= FL2_HAS_WARCRY,
                SSID_FIRE_HANDGONNE => { self.skills |= SK_FIRE_HANDGONNE | SK_RELOAD; self.flags2 |= FL2_HAS_FIREARM; }
                SSID_RELOAD | SSID_RELOAD_HANDGONNE => self.skills |= SK_RELOAD,
                SSID_FIRE_MORTAR => self.skills |= SK_FIRE_MORTAR,
                SSID_LOAD_MORTAR => self.skills |= SK_LOAD_MORTAR,
                SSID_HORRIFIC_SCREAM => self.flags2 |= FL2_HAS_HORRIFIC_SCREAM,
                SSID_FLING_BACK => self.skills |= SK_FLING_BACK,
                SSID_WEB => self.skills |= SK_WEB,
                SSID_SHAMAN_ROOT => self.skills |= SK_SHAMAN_ROOT,
                SSID_INSECTS => self.skills |= SK_INSECTS,
                SSID_GOBLIN_WHIP => self.skills |= SK_GOBLIN_WHIP,
                SSID_PASSING_STEP => {
                    self.skills |= SK_PASSING_STEP;
                    if (fl & SSLOT_FL_USABLE) != 0 {
                        self.passing_step_ready = 1;
                    }
                }
                SSID_GAIN_GROUND => {
                    self.tac_abil_mask |= TAC_RF_GAIN_GROUND;
                }
                SSID_MOVE_UNDER_COVER => {
                    self.tac_abil_mask |= TAC_RF_MOVE_UNDER_COVER;
                    if (fl & SSLOT_FL_USABLE) != 0 {
                        self.move_under_cover_ready = 1;
                    }
                }
                SSID_BGP_FEINT => {
                    self.tac_abil_mask |= TAC_BGP_FEINT;
                }
                SSID_DEVASTATING_SWEEP => {
                    self.perks2 |= PERK2_BGP_DEVASTATING_BLOW;
                }
                SSID_PALE_CORPSE_SHOT => self.skills |= SK_PALE_CORPSE_SHOT,
                SSID_PALE_SOUL_STRIKE => {
                    self.skills |= SK_PALE_SOUL_STRIKE;
                }
                SSID_PALE_SOUL_CHAIN => {
                    self.skills |= SK_PALE_SOUL_CHAIN;
                }
                SSID_PALE_SOUL_BIND => {
                    self.skills |= SK_PALE_SOUL_BIND;
                }
                SSID_COVER_ALLY => self.skills |= SK_COVER_ALLY,
                SSID_HOLD_STEADY => self.skills |= SK_HOLD_STEADY,
                SSID_TAKE_AIM => self.skills |= SK_TAKE_AIM,
                SSID_AIMED_SHOT => self.skills |= SK_AIMED_SHOT,
                SSID_CORPSE_EXPLOSION => self.skills |= SK_CORPSE_EXP,
                SSID_CURSE_AGES => self.skills |= SK_CURSE_AGES,
                SSID_PALE_WEAKEN => self.skills |= SK_PALE_WEAKEN,
                SSID_NECRO_INFUSION => self.skills |= SK_INFUSE,
                SSID_ARROW_KNEE => self.skills |= SK_ARROW_KNEE,
                SSID_UNLEASH_PET => {
                    if (fl & SSLOT_FL_USABLE) != 0 && !self.is_chief() {
                        self.flags2 |= FL2_HAS_UNLEASH_PET;
                    }
                }
                SSID_ZOMBIE_ORC_BITE => {
                    self.skills |= SK_PRIMARY_MELEE;
                }
                SSID_RF_HEAVY_CLEAVE | SSID_RF_GREAT_CLEAVE => {
                    self.skills |= SK_PRIMARY_MELEE;
                    self.flags |= FL_HAS_CLEAVER_WEP;
                    if !set_pri && !self.is_ranged() {
                        set_pri = true;
                        if ap > 0 {
                            self.pri_ap = ap.max(2);
                        }
                        self.pri_fat = fat.max(0);
                        self.pri_min_r = rmin.max(1);
                        self.pri_max_r = rmax.max(1);
                        if hitb != 0 { self.pri_hit_b = hitb; }
                    }
                }
                SSID_SECONDARY_ATTACK | SSID_RUPTURE => {
                    if (fl & SSLOT_FL_RANGED) != 0 {
                        self.skills |= SK_PRIMARY_RANGED;
                    } else {
                        self.skills |= SK_PRIMARY_MELEE;
                    }
                    if (sec_fl & SEC_FL_LUNGE) != 0 {
                        self.flags2 |= FL2_FENCING_SWORD;
                    }
                }
                SSID_RF_BESTIAL_VIGOR => self.tac_abil_mask |= TAC_RF_BESTIAL_VIGOR,
                SSID_RF_SANGUINE_CURSE => self.tac_abil_mask |= TAC_RF_SANGUINE_CURSE,
                SSID_RF_WAIL => self.tac_abil_mask |= TAC_RF_WAIL,
                SSID_SCHRAT_SMALL_ROOT => self.tac_abil_mask |= TAC_SCHRAT_SMALL_ROOT,
                SSID_VAMPIRE_BITE => self.tac_abil_mask |= TAC_VAMPIRE_BITE,
                SSID_DYNAMIC_DUO_SHUFFLE => self.tac_abil_mask |= TAC_DYNAMIC_DUO_SHUFFLE,
                SSID_DYNAMIC_DUO_SELECT => self.tac_abil_mask |= TAC_DYNAMIC_DUO_SELECT,
                SSID_BOMB_GRAVE_CHILL => self.bomb_mask |= BOMB_GRAVE_CHILL,
                SSID_SPLIT_MAN => {
                    self.skills |= SK_PRIMARY_MELEE;
                    self.pri_is_split_man = 1;
                    if !set_pri && !self.is_ranged() {
                        set_pri = true;
                        if ap > 0 {
                            self.pri_ap = ap.max(2);
                        }
                        self.pri_fat = fat.max(0);
                        self.pri_min_r = rmin.max(1);
                        self.pri_max_r = rmax.max(1);
                        if hitb != 0 { self.pri_hit_b = hitb; }
                    }
                }
                SSID_PRIMARY_RANGED => {
                    self.skills |= SK_PRIMARY_RANGED;
                    if !set_pri || self.is_ranged() {
                        set_pri = true;
                        self.pri_ap = ap.max(2);
                        self.pri_fat = fat.max(0);
                        self.pri_min_r = rmin.max(1);
                        self.pri_max_r = rmax.max(1);
                        if hitb != 0 { self.pri_hit_b = hitb; }
                    }
                }
                SSID_PRIMARY_MELEE => {
                    self.skills |= SK_PRIMARY_MELEE;
                    if sid == "actives.hyena_bite" {
                        self.skills |= SK_HYENA_BITE;
                    } else if sid == "actives.rf_ethereal_bite" {
                        self.beast.kind = BeastKind::Hollenhund;
                    } else if sid == "actives.overhead_strike" || sid == "actives.smite" {
                        self.pri_is_overhead = 1;
                    } else if sid == "actives.chop" {
                        self.pri_is_axe_chop = 1;
                    }
                    if ap == 0 && (self.flags2 & FL2_HAS_SPEAR_WEP) != 0 {
                        self.live_spear_zero_baked = 1;
                    }
                    if !set_pri && !self.is_ranged() {
                        set_pri = true;
                        if ap > 0 {
                            self.pri_ap = ap.max(2);
                        }
                        self.pri_fat = fat.max(0);
                        self.pri_min_r = rmin.max(1);
                        self.pri_max_r = rmax.max(1);
                        if hitb != 0 { self.pri_hit_b = hitb; }
                    }
                }
                _ => {}
            }
        }
        // Round 8 (#105): Explicit `"skSlots"` array presence (even when empty `[]` or all unmapped)
        // marks this actor as live-collected (`FL2_LIVE_SKILLS`) so `hydrate_default_skill_slots`
        // never fabricates phantom slots; legacy payloads omitting `"skSlots"` never enter here.
        self.flags2 |= FL2_LIVE_SKILLS;
        if let Some(sl) = self.only_weapon_attack_slot_idx().filter(|_| !set_pri && !self.is_ranged()).map(|i| self.skill_slots[i]) {
            self.skills |= SK_PRIMARY_MELEE;
            (self.pri_ap, self.pri_fat, self.pri_hit_b) = (sl.ap_cost.max(2), sl.fat_cost, sl.hit_bonus);
            (self.pri_min_r, self.pri_max_r) = (sl.min_r.max(1), sl.max_r.max(1));
        }
        self.live_tiles_moved_at_root = self.tiles_moved.max(0) as u8;
        self.live_step_tile = self.tile;
        if self.n_skill_slots > 0 {
            // Reconcile `sling_bomb_mask` strictly from retained live bomb slots when live bomb slots exist.
            let n_fin = (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
            let mut seen_live_bomb_bits = 0u8;
            let mut live_sling_bits = 0u8;
            for i in 0..n_fin {
                let bit = match self.skill_slots[i].ssid {
                    SSID_BOMB_FIRE => BOMB_FIRE,
                    SSID_BOMB_DAZE => BOMB_DAZE,
                    SSID_BOMB_SMOKE => BOMB_SMOKE,
                    SSID_BOMB_ACID => BOMB_ACID,
                    SSID_BOMB_HOLY => BOMB_HOLY,
                    _ => 0,
                };
                if bit != 0 {
                    seen_live_bomb_bits |= bit;
                    if (self.skill_slots[i].sec_flags & BOMB_SLOT_FL_SLING) != 0 {
                        live_sling_bits |= bit;
                    }
                }
            }
            if seen_live_bomb_bits != 0 {
                self.sling_bomb_mask = (self.sling_bomb_mask & !seen_live_bomb_bits) | live_sling_bits;
                if self.sling_bomb_mask != 0 {
                    self.bomb_mask |= BOMB_SLING_RANGE;
                } else {
                    self.bomb_mask &= !BOMB_SLING_RANGE;
                }
            }
        }
    }

    /// Single-source-of-truth filler used by `procgen.rs`, `parse_snapshot_json`, and legacy live payloads:
    /// populates missing `[SkillSlot; 16]` slots from bitmasks with authentic Reforged 0.9.3 AP/Fat defaults.
    /// Round 8 (#105): Never synthesize phantom usable slots onto actors that already supplied live `skSlots`!
    pub fn hydrate_default_skill_slots(&mut self) {
        if (self.flags2 & FL2_LIVE_SKILLS) != 0 {
            return;
        }
        let is_enemy = self.side == 1;
        let pri_ssid = if self.is_ranged() { SSID_PRIMARY_RANGED } else { SSID_PRIMARY_MELEE };
        let has_split_man_pri = !self.is_ranged()
            && (self.has_skill_slot(SSID_SPLIT_MAN)
                || self.has_skill_slot(SSID_RF_HEAVY_CLEAVE)
                || self.has_skill_slot(SSID_RF_GREAT_CLEAVE)
                || self.has_skill_slot(SSID_ZOMBIE_ORC_BITE));
        if !self.has_skill_slot(pri_ssid) && !has_split_man_pri {
            let def_fat = if is_enemy && (self.flags & FL_BEAST) == 0 {
                self.pri_fat.min(if self.is_2h() { 15 } else { 11 })
            } else if is_enemy && (self.skills & SK_HYENA_BITE) != 0 {
                6
            } else {
                self.pri_fat
            };
            self.push_skill_slot(SkillSlot {
                ssid: pri_ssid,
                ap_cost: self.pri_ap.max(2),
                fat_cost: def_fat.max(0),
                min_r: self.pri_min_r.max(1),
                max_r: self.pri_max_r.max(1),
                hit_bonus: self.pri_hit_b,
                dmg_mult_pct: 100,
                arm_mult_pct: 0,
                flags: SSLOT_FL_ATK | SSLOT_FL_USABLE | if self.is_ranged() { SSLOT_FL_RANGED } else { 0 },
                dir_mult_pct: 0,
                sec_flags: 0,
            });
        }
        let is_rt = self.is_rooted();
        let tac = self.tac_abil_mask;
        let (pk2, ef2) = (self.perks2, self.effects2);
        let (sk, fl, fl2, pk, pri_ap, is_2h, r_ap, r_fat, r_rng, p_ap, p_fat, p_rng) = (
            self.skills, self.flags, self.flags2, self.perks, self.pri_ap, self.is_2h(),
            self.raise_ap, self.raise_fat, self.raise_range,
            self.possess_ap, self.possess_fat, self.possess_range,
        );
        let mut add_if = |cond: bool, ssid: u8, ap: i8, fat: i8, rmin: i8, rmax: i8, sfl: u16| {
            if cond && !self.has_skill_slot(ssid) {
                self.push_skill_slot(SkillSlot {
                    ssid,
                    ap_cost: ap,
                    fat_cost: fat,
                    min_r: rmin,
                    max_r: rmax,
                    hit_bonus: 0,
                    dmg_mult_pct: 100,
                    arm_mult_pct: 0,
                    flags: sfl | SSLOT_FL_USABLE,
                    dir_mult_pct: 0,
                    sec_flags: 0,
                });
            }
        };
        add_if((sk & SK_FIRE_HANDGONNE) != 0, SSID_FIRE_HANDGONNE, 3, if is_enemy { 4 } else { 5 }, 1, 2, SSLOT_FL_ATK | SSLOT_FL_AOE | SSLOT_FL_RANGED);
        add_if((fl2 & FL2_HAS_FIREARM) != 0 && (sk & SK_RELOAD) != 0, SSID_RELOAD_HANDGONNE, 6, 15, 0, 0, 0);
        add_if((fl2 & FL2_HAS_CHARGE) != 0, SSID_CHARGE, 4, 25, 1, 2, SSLOT_FL_MOVE | SSLOT_FL_STUN);
        add_if((fl2 & FL2_HAS_LINE_BREAKER) != 0, SSID_LINE_BREAKER, 4, 30, 1, 1, SSLOT_FL_MOVE);
        add_if((fl2 & FL2_HAS_WARCRY) != 0, SSID_WARCRY, 6, 30, 0, 0, SSLOT_FL_MORALE);
        add_if((fl2 & FL2_HAS_HORRIFIC_SCREAM) != 0 || (fl2 & FL2_IS_ENEMY_GHOST) != 0, SSID_HORRIFIC_SCREAM, 6, 0, 1, 3, SSLOT_FL_MORALE);
        add_if((sk & SK_RALLY) != 0, SSID_RALLY, 5, 25, 0, 4, SSLOT_FL_MORALE);
        add_if((sk & SK_THROW_DIRT) != 0, SSID_THROW_DIRT, 3, 5, 1, 1, 0);
        add_if((sk & SK_POCKET_SAND) != 0, SSID_POCKET_SAND, 3, 5, 1, 1, 0);
        let net_max_r = if (pk2 & PERK2_ANGLER) != 0 { 3 } else { 2 };
        add_if((sk & SK_THROW_NET) != 0, SSID_THROW_NET, 5, 15, 1, net_max_r, 0);
        add_if((sk & SK_FLING_BACK) != 0, SSID_FLING_BACK, 4, 20, 1, 1, SSLOT_FL_MOVE);
        add_if((sk & SK_SHIELDWALL) != 0, SSID_SHIELDWALL, 4, if is_enemy { 12 } else { 20 }, 0, 0, 0);
        add_if((sk & SK_SPEARWALL) != 0, SSID_SPEARWALL, 4, 30, 0, 0, 0);
        let (ra_ap, ra_fat, ra_rng) = if (sk & SK_BGP_RAISE) != 0 {
            (r_ap.max(3), r_fat.max(10), r_rng.max(6))
        } else {
            (3i8, 10i8, 99i8)
        };
        add_if((sk & SK_RAISE_UNDEAD) != 0 || (sk & SK_BGP_RAISE) != 0, SSID_RAISE_UNDEAD, ra_ap, ra_fat, 1, ra_rng, 0);
        let (po_ap, po_fat, po_rng) = if (fl & FL_CHIEF) != 0 {
            (p_ap.max(3), p_fat.max(10), p_rng.max(8))
        } else {
            (3i8, 10i8, 99i8)
        };
        add_if((sk & SK_POSSESS) != 0, SSID_POSSESS_UNDEAD, po_ap, po_fat, 1, po_rng, 0);
        add_if((sk & SK_RELOAD) != 0 && (fl2 & FL2_HAS_FIREARM) == 0, SSID_RELOAD, 4, if is_enemy { 15 } else { 20 }, 0, 0, 0);
        add_if((sk & SK_AOE_SWEEP) != 0, SSID_AOE_SWEEP, if is_2h { 6 } else { 4 }, if (fl & FL_BEAST) != 0 { 20 } else { 30 }, 1, 1, SSLOT_FL_ATK | SSLOT_FL_AOE);
        add_if((sk & SK_AOE_THRESH_REAP) != 0 && (fl2 & FL2_AOE_IS_REAP) != 0, SSID_AOE_REAP, 6, 30, 1, 2, SSLOT_FL_ATK | SSLOT_FL_AOE);
        add_if((sk & SK_AOE_THRESH_REAP) != 0 && (fl2 & FL2_AOE_IS_REAP) == 0, SSID_AOE_THRESH, 6, 30, 1, 1, SSLOT_FL_ATK | SSLOT_FL_AOE);
        add_if((sk & SK_AOE_SPLIT) != 0, SSID_AOE_SPLIT, 6, 30, 1, 2, SSLOT_FL_ATK | SSLOT_FL_AOE);
        add_if((sk & SK_SPLIT_SHIELD) != 0, SSID_SPLIT_SHIELD, if is_2h { 6 } else { 4 }, 18, 1, 1, 0);
        add_if((sk & SK_STUN) != 0, SSID_STUN, if is_2h { 6 } else { 4 }, 25, 1, 1, SSLOT_FL_ATK | SSLOT_FL_STUN);
        add_if((sk & SK_ROTATION) != 0, SSID_ROTATION, 4, 25, 1, 1, SSLOT_FL_MOVE);
        add_if((sk & SK_FOOTWORK) != 0, SSID_FOOTWORK, 3, 20, 1, 1, SSLOT_FL_MOVE);
        add_if((sk & SK_DISARM) != 0, SSID_DISARM, 5, 20, 1, 3, SSLOT_FL_ATK);
        add_if((sk & SK_REPEL) != 0, SSID_REPEL, 5, 20, 2, 2, SSLOT_FL_ATK | SSLOT_FL_MOVE);
        add_if((sk & SK_PUMMEL) != 0, SSID_PUMMEL, 6, 25, 1, 1, SSLOT_FL_ATK | SSLOT_FL_MOVE);
        add_if((sk & SK_KNOCK_BACK) != 0 && (sk & (SK_REPEL | SK_PUMMEL)) == 0, SSID_KNOCK_BACK, 4, 20, 1, 1, SSLOT_FL_MOVE);
        let sb_def_fat = if (pk & PERK_SHIELD_MASTERY) != 0 { 11 } else { 15 };
        add_if((sk & SK_SHIELD_BASH) != 0, SSID_SHIELD_BASH, 4, sb_def_fat, 1, 1, SSLOT_FL_ATK);
        add_if((sk & SK_DECAPITATE) != 0, SSID_DECAPITATE, pri_ap.max(4), 20, 1, 1, SSLOT_FL_ATK);
        add_if((sk & SK_TAKE_AIM) != 0, SSID_TAKE_AIM, 2, 25, 0, 0, 0);
        add_if((sk & SK_AIMED_SHOT) != 0, SSID_AIMED_SHOT, 7, 20, 2, 8, SSLOT_FL_ATK | SSLOT_FL_RANGED);
        add_if((sk & SK_CORPSE_EXP) != 0, SSID_CORPSE_EXPLOSION, 4, 12, 1, 6, SSLOT_FL_ATK | SSLOT_FL_AOE);
        add_if((sk & SK_CURSE_AGES) != 0, SSID_CURSE_AGES, 6, 24, 1, 7, 0);
        add_if((sk & SK_INFUSE) != 0, SSID_NECRO_INFUSION, 4, 16, 1, 8, 0);
        add_if((sk & SK_SUMMON_SKEL) != 0, SSID_PALE_SUMMON, 4, 20, 1, 1, 0);
        add_if((sk & SK_SUMMON_ZOMBIE) != 0, SSID_PALE_SUMMON_ZOMBIE, 4, 20, 1, 1, 0);
        add_if((sk & SK_PALE_SOUL_STRIKE) != 0, SSID_PALE_SOUL_STRIKE, 6, 16, 1, 2, SSLOT_FL_ATK);
        add_if((sk & SK_PALE_SOUL_CHAIN) != 0, SSID_PALE_SOUL_CHAIN, 4, 16, 1, 6, 0);
        add_if((sk & SK_PALE_SOUL_BIND) != 0, SSID_PALE_SOUL_BIND, 4, 20, 1, 99, 0);
        add_if((tac & TAC_BGP_FEINT) != 0, SSID_BGP_FEINT, 3, 15, 1, 2, SSLOT_FL_MOVE);
        add_if((tac & TAC_RF_BEARDED_BLADE) != 0, SSID_RF_BEARDED_BLADE, 3, 15, 0, 0, 0);
        add_if((tac & TAC_RF_FOLLOW_UP) != 0, SSID_RF_FOLLOW_UP, 4, 30, 0, 0, 0);
        add_if((tac & TAC_RF_NET_PULL) != 0, SSID_RF_NET_PULL, 6, 25, 2, 2, SSLOT_FL_ATK | SSLOT_FL_MOVE);
        add_if((tac & TAC_RF_BESTIAL_VIGOR) != 0, SSID_RF_BESTIAL_VIGOR, 0, 0, 0, 0, 0);
        add_if((tac & TAC_RF_SANGUINE_CURSE) != 0, SSID_RF_SANGUINE_CURSE, 3, 0, 1, 7, 0);
        add_if((tac & TAC_RF_WAIL) != 0, SSID_RF_WAIL, 6, 0, 1, 6, SSLOT_FL_MORALE);
        add_if((tac & TAC_SCHRAT_SMALL_ROOT) != 0, SSID_SCHRAT_SMALL_ROOT, 6, 25, 1, 1, 0);
        add_if((tac & TAC_VAMPIRE_BITE) != 0, SSID_VAMPIRE_BITE, 4, 10, 1, 1, SSLOT_FL_ATK);
        add_if((tac & TAC_DYNAMIC_DUO_SHUFFLE) != 0, SSID_DYNAMIC_DUO_SHUFFLE, 3, 6, 1, 1, SSLOT_FL_MOVE);
        add_if((tac & TAC_DYNAMIC_DUO_SELECT) != 0, SSID_DYNAMIC_DUO_SELECT, 0, 0, 1, 99, 0);
        add_if((tac & TAC_MON_SWALLOW) != 0, SSID_SWALLOW_WHOLE, 9, 25, 1, 1, SSLOT_FL_ATK);
        add_if((tac & TAC_MON_SERPENT_HOOK) != 0, SSID_SERPENT_HOOK, 6, 20, 1, 3, SSLOT_FL_ATK | SSLOT_FL_MOVE);
        add_if((tac & TAC_MON_GROW_SHIELD) != 0, SSID_GROW_SHIELD, 5, 50, 0, 0, 0);
        add_if((tac & TAC_MON_TAIL_SLAM) != 0, SSID_TAIL_SLAM, 4, 20, 1, 1, SSLOT_FL_ATK | SSLOT_FL_AOE);
        add_if((tac & TAC_MON_TAIL_SLAM_BIG) != 0, SSID_TAIL_SLAM_BIG, 4, 25, 1, 1, SSLOT_FL_ATK | SSLOT_FL_AOE);
        add_if((tac & TAC_MON_TAIL_SLAM_SPLIT) != 0, SSID_TAIL_SLAM_SPLIT, 4, 25, 1, 2, SSLOT_FL_ATK | SSLOT_FL_AOE);
        add_if((tac & TAC_MON_TAIL_SLAM_ZOC) != 0, SSID_TAIL_SLAM_ZOC, 4, 10, 1, 1, SSLOT_FL_ATK);
        add_if((sk & SK_ARROW_KNEE) != 0, SSID_ARROW_KNEE, 4, 20, 2, 7, SSLOT_FL_ATK | SSLOT_FL_RANGED);
        add_if((sk & SK_JUGGERNAUT_CHARGE) != 0, SSID_SWORDMASTER_CHARGE, 5, 25, 1, 2, SSLOT_FL_MOVE);
        add_if((sk & SK_HOLD_STEADY) != 0, SSID_HOLD_STEADY, 7, 30, 0, 4, SSLOT_FL_MORALE);
        let bf_ap = if (ef2 & EFF2_ANGLER_NET_6AP) != 0 { 6 } else { 4 };
        add_if(is_rt, SSID_BREAK_FREE, bf_ap, 15, 0, 0, 0);
        add_if((sk & SK_RECOVER) != 0, SSID_RECOVER, 9, 0, 0, 0, 0);
    }
}
