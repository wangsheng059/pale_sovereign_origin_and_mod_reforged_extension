//! Skill slots, bag weapons and the fallback costs for generated actors.

use super::flags::*;
use super::skills::*;
use super::actor::FlatActor;
use serde_json::Value;

impl FlatActor {
    /// Push or update a fixed-size `SkillSlot` (deduplicated by `ssid`, max `MAX_SKILL_SLOTS` slots).
    #[inline]
    pub fn push_skill_slot(&mut self, slot: SkillSlot) {
        self.push_skill_slot_with_meta(slot, 0);
    }

    /// Push or update a fixed-size `SkillSlot` along with its parallel `SDMG_*` metadata byte.
    /// A3: Allows multiple distinct `SSID_SECONDARY_ATTACK` slots (differentiated by `sec_flags16`, AP, range, hit bonus).
    #[inline]
    pub fn push_skill_slot_with_meta(&mut self, slot: SkillSlot, dmg_meta: u8) {
        if slot.ssid == SSID_NONE {
            return;
        }
        let n = (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for i in 0..n {
            if self.skill_slots[i].ssid == slot.ssid {
                if slot.ssid == SSID_SECONDARY_ATTACK {
                    let same_sec = self.skill_slots[i].sec_flags16() == slot.sec_flags16()
                        && self.skill_slots[i].ap_cost == slot.ap_cost
                        && self.skill_slots[i].min_r == slot.min_r
                        && self.skill_slots[i].max_r == slot.max_r
                        && self.skill_slots[i].hit_bonus == slot.hit_bonus
                        && self.skill_slots[i].dmg_mult_pct == slot.dmg_mult_pct;
                    if !same_sec {
                        continue;
                    }
                    if (self.skill_slots[i].flags & SSLOT_FL_USABLE) != 0 {
                        return;
                    }
                }
                self.skill_slots[i] = slot;
                self.slot_dmg_meta[i] = dmg_meta;
                return;
            }
        }
        if n < MAX_SKILL_SLOTS {
            self.skill_slots[n] = slot;
            self.slot_dmg_meta[n] = dmg_meta;
            self.n_skill_slots = (n + 1) as u8;
        }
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

    /// Return all equipped secondary attack slot indices (`SSID_SECONDARY_ATTACK`, `SSID_RUPTURE`, or paired `SSID_SPLIT_MAN`).
    #[inline]
    pub fn secondary_attack_slot_indices(&self) -> ([usize; MAX_SKILL_SLOTS], usize) {
        let mut out = [0usize; MAX_SKILL_SLOTS];
        let mut cnt = 0usize;
        let has_pri_melee = self.has_skill_slot(SSID_PRIMARY_MELEE);
        let n = (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for i in 0..n {
            let ssid = self.skill_slots[i].ssid;
            if ssid == SSID_SECONDARY_ATTACK
                || ssid == SSID_RUPTURE
                || (!self.is_ranged() && ssid == SSID_SPLIT_MAN && has_pri_melee)
            {
                out[cnt] = i;
                cnt += 1;
            }
        }
        (out, cnt)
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
    #[inline]
    pub fn is_live_slot_root_unusable(&self, ssid: u8) -> bool {
        if (self.flags2 & FL2_LIVE_SKILLS) == 0
            || self.used_skill != 0
            || self.quick_hands_spent != 0
            || self.tiles_moved != (self.live_tiles_moved_at_root as i8)
        {
            return false;
        }
        if let Some(sl) = self.find_skill_slot(ssid) {
            (sl.flags & SSLOT_FL_LIVE_CHECKED) != 0 && (sl.flags & SSLOT_FL_USABLE) == 0
        } else {
            false
        }
    }

    /// Root-only live usability guard for an explicit slot index.
    #[inline]
    pub fn is_live_slot_idx_root_unusable(&self, idx: usize) -> bool {
        if (self.flags2 & FL2_LIVE_SKILLS) == 0
            || self.used_skill != 0
            || self.quick_hands_spent != 0
            || self.tiles_moved != (self.live_tiles_moved_at_root as i8)
            || idx >= (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS)
        {
            return false;
        }
        let sl = &self.skill_slots[idx];
        (sl.flags & SSLOT_FL_LIVE_CHECKED) != 0 && (sl.flags & SSLOT_FL_USABLE) == 0
    }

    /// Centralized dynamic AP/Fatigue pricing for #73 Combo, #75 Hip Shooter, and #77 Opportunist.
    /// First unbakes root dynamic discounts from live slots, then applies current rollout perk state.
    #[inline]
    pub fn adjust_dynamic_skill_ap_fat(&self, slot_idx: Option<usize>, ssid: u8, raw_ap: i16, raw_fat: i16) -> (i16, i16) {
        let is_live = (self.flags2 & FL2_LIVE_SKILLS) != 0 && slot_idx.is_some();
        let mut ap = raw_ap.max(0);
        let mut fat = if is_live {
            raw_fat.max(0)
        } else {
            self.active_skill_fat_cost(raw_fat.max(0))
        };
        let is_quick_shot = ssid == SSID_PRIMARY_RANGED
            && (self.flags & FL_IS_BOW) != 0
            && ((self.perks2 & PERK2_PRI_QUICK_SHOT) != 0 || (!is_live && (self.perks2 & PERK2_HIP_SHOOTER) != 0));
        let is_throw_atk = (self.flags & FL_IS_THROW) != 0
            && matches!(ssid, SSID_PRIMARY_RANGED | SSID_SECONDARY_ATTACK);

        // Step 1: Unbake root dynamic perk modifiers from live slots so mid-turn state flips stay exact.
        if is_live {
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
                    slot_idx.map_or(false, |idx| idx < 16 && (self.root_combo_disc_mask & (1u16 << idx)) != 0)
                } else {
                    ap >= 3
                };
                if was_disc {
                    ap += 1;
                }
            }
        }

        // Step 2: Apply current dynamic rollout modifiers (#75 Hip Shooter -> #73 Combo -> #77 Opportunist).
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
    pub fn slot_ap_fat(&self, ssid: u8, def_ap: i16, def_fat: i16) -> (i16, i16) {
        if let Some(idx) = self.find_skill_slot_idx(ssid) {
            let sl = &self.skill_slots[idx];
            self.adjust_dynamic_skill_ap_fat(Some(idx), ssid, sl.ap_cost as i16, sl.fat_cost as i16)
        } else {
            self.adjust_dynamic_skill_ap_fat(None, ssid, def_ap, def_fat)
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
        self.n_skill_slots = 0;
        self.skill_slots = [SkillSlot::default(); MAX_SKILL_SLOTS];
        self.slot_dmg_meta = [0; MAX_SKILL_SLOTS];
        self.live_spear_zero_baked = 0;
        let mut set_pri = false;
        for item in arr {
            let Some(a) = item.as_array() else { continue; };
            if a.len() < 5 { continue; }
            let sid = a[0].as_str().unwrap_or("");
            let mut ssid = ssid_from_name(sid);
            let tac_b = tac_bit_from_sid(sid);
            let bomb_b = bomb_bit_from_sid(sid);
            let mut sec_fl = sec_flags_from_sid(sid);
            let ap = a[1].as_i64().unwrap_or(4).clamp(0, 12) as i8;
            let fat = a[2].as_i64().unwrap_or(10).clamp(0, 80) as i8;
            let rmin = a[3].as_i64().unwrap_or(1).clamp(0, 12) as i8;
            let rmax = a[4].as_i64().unwrap_or(1).clamp(0, 16) as i8;
            let hitb = a.get(5).and_then(|x| x.as_i64()).unwrap_or(0).clamp(-30, 40) as i8;
            let fl = ((a.get(6).and_then(|x| x.as_u64()).unwrap_or(0) as u16) & SSLOT_FL_BASE_MASK) | SSLOT_FL_LIVE_CHECKED;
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
            let arm_pct: u8 = a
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
            } else if ssid == SSID_NONE && is_non_aoe_atk {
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
                self.perks2 |= PERK2_PRI_QUICK_SHOT;
            }
            if ssid == SSID_NONE { continue; }
            if sid == "actives.rf_swordmaster_kick" {
                sec_fl |= 1;
            }
            self.push_skill_slot_with_meta(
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
            );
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
                SSID_STUN => self.skills |= SK_STUN,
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
                SSID_KNOCK_BACK => self.skills |= SK_KNOCK_BACK,
                SSID_REPEL => self.skills |= SK_KNOCK_BACK | SK_REPEL,
                SSID_PUMMEL => self.skills |= SK_KNOCK_BACK | SK_PUMMEL,
                SSID_SHIELD_BASH => self.skills |= SK_SHIELD_BASH,
                SSID_SPLIT_SHIELD => self.skills |= SK_SPLIT_SHIELD,
                SSID_HOOK => { self.skills |= SK_HOOK; self.hook_ap = ap; self.hook_fat = fat; }
                SSID_DECAPITATE => self.skills |= SK_DECAPITATE,
                SSID_PUNCTURE => { self.skills |= SK_PUNCTURE; self.puncture_ap = ap; self.puncture_fat = fat; }
                SSID_AOE_SWEEP => self.skills |= SK_AOE_SWEEP,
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
                SSID_FIRE_HANDGONNE => { self.skills |= SK_FIRE_HANDGONNE; self.flags2 |= FL2_HAS_FIREARM; }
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
                SSID_NECRO_INFUSION => self.skills |= SK_INFUSE,
                SSID_ARROW_KNEE => self.skills |= SK_ARROW_KNEE,
                SSID_UNLEASH_PET => self.flags2 |= FL2_HAS_UNLEASH_PET,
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
                    if sid == "actives.overhead_strike" || sid == "actives.smite" {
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
        if self.n_skill_slots > 0 {
            self.flags2 |= FL2_LIVE_SKILLS;
            self.live_tiles_moved_at_root = self.tiles_moved.max(0) as u8;
        }
    }

    /// Single-source-of-truth filler used by `procgen.rs`, `parse_snapshot_json`, and legacy live payloads:
    /// populates missing `[SkillSlot; 16]` slots from bitmasks with authentic Reforged 0.9.3 AP/Fat defaults.
    pub fn hydrate_default_skill_slots(&mut self) {
        let is_enemy = self.side == 1;
        let pri_ssid = if self.is_ranged() { SSID_PRIMARY_RANGED } else { SSID_PRIMARY_MELEE };
        let has_split_man_pri = !self.is_ranged() && self.has_skill_slot(SSID_SPLIT_MAN);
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
        add_if((fl2 & FL2_HAS_HORRIFIC_SCREAM) != 0 || (fl2 & FL2_IS_ENEMY_GHOST) != 0, SSID_HORRIFIC_SCREAM, 6, 0, 1, 4, SSLOT_FL_MORALE);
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
            (3i8, 10i8, 9i8)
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
        add_if((sk & SK_INFUSE) != 0, SSID_NECRO_INFUSION, 4, 12, 1, 8, 0);
        add_if((sk & (SK_SUMMON_SKEL | SK_SUMMON_ZOMBIE)) != 0, SSID_PALE_SUMMON, 4, 0, 1, 1, 0);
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
