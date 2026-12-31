//! Attack selection, approach tiles and action costs.

use crate::state::*;

/// Attacks of the mount itself; the rider's weapon adds nothing to them.
#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub enum MountStrike {
    #[default]
    None,
    Bite,
    Venom,
    DragonBreath,
    WyvernSpit,
    VultureEmber,
    TailSting,
}

#[derive(Copy, Clone, Debug, Default)]
pub struct AttackProfile {
    #[cfg(feature = "decision-trace")]
    pub source_slot: Option<usize>,
    pub channel: ChannelRule,
    pub front_id: u8,
    pub is_ranged: bool,
    pub is_aoe: bool,
    pub is_stun: bool,
    pub is_heavy_stomp: bool,
    pub is_rending_pounce: bool,
    pub is_disarm: bool,
    pub is_decap: bool,
    pub is_knockback: bool,
    pub is_repel: bool,
    pub is_pummel: bool,
    pub is_puncture: bool,
    pub is_hook: bool,
    pub is_aimed: bool,
    pub is_spider_bite: bool,
    /// `actives.sling_heavy_stone`: whoever is hit is dazed.
    pub dazes: bool,
    pub is_hyena_bite: bool,
    pub is_knee_arrow: bool,
    pub is_shield_bash: bool,
    pub is_soul_strike: bool,
    pub is_corpse_shot: bool,
    pub is_handgonne: bool,
    pub is_free_counter: bool,
    pub is_crush_armor: bool,
    pub is_lash: bool,
    pub is_gash: bool,
    pub is_rupture: bool,
    pub is_gouge: bool,
    pub is_devastating: bool,
    pub is_lunge: bool,
    pub is_split_man: bool,
    pub is_vampire_bite: bool,
    pub is_zombie_orc_bite: bool,
    pub is_heavy_cleave: bool,
    pub is_great_cleave: bool,
    pub is_quick_shot: bool,
    pub sec_flags: u16,
    pub slot_wep_meta: u16,
    pub ghost_touch: bool,
    pub bypasses_ghost_ward: bool,
    pub nether_step: bool,
    pub later_hit: bool,
    pub cascade: bool,
    pub is_whirl_extra: bool,
    pub is_flail_spin_extra: bool,
    pub is_follow_up: bool,
    pub defer_aoe_retrib_clear: bool,
    pub no_hitchance: bool,
    pub dmg_meta: u8,
    pub ap_cost: i16,
    pub fat_cost: i16,
    pub fat_is_final: bool,
    pub min_r: i32,
    pub max_r: i32,
    pub hit_bonus: i32,
    /// Live quote of the adjacent-target penalty; `None` falls back to the weapon rules.
    pub near: Option<i8>,
    pub dist_pen: i32,
    pub dir_mult: f32,
    pub arm_mult: f32,
    pub dmg_mult: f32,
    pub use_shield: bool,
    pub mount_strike: MountStrike,
    /// `M.Battle.Reaction`: the free thrust of a braced spear, or of a spearwall.
    pub brace: bool,
    pub spearwall_reaction: bool,
    pub dive_reaction: bool,
    /// Rear-charge tier (0..=2) of a charge's weapon stage.
    pub pincer: u8,
    /// Tiles run up by the charge behind a lance, at least 2; 0 = no charge.
    pub couched: u8,
    /// Flat damage of a spectral charge.
    pub charge_bonus: u8,
    /// A second attack of the weapon that is an `overhead_strike` or a `smite`.
    pub is_overhead: bool,
    /// A shot that already left its mark: blocked by cover or missed. It strays no further.
    pub astray: bool,
}

#[inline]
fn unbake_great_cleave_dmg_mult(a: &FlatActor, dmg_mult_pct: u8) -> f32 {
    if dmg_mult_pct == 0 || dmg_mult_pct == 100 {
        return 1.0;
    }
    let avg = 0.5 * ((a.dmg_min + a.dmg_max) as f32);
    if avg > 1.0 {
        let baked_pct = ((avg + 20.0) / avg * 100.0).round();
        if ((dmg_mult_pct as f32) - baked_pct).abs() <= 2.5 {
            return 1.0;
        }
    }
    (dmg_mult_pct as f32) * 0.01
}

// Reprice only the multiplicative part. The snapshot quote already includes the root stacks.
fn va_cost(a: &FlatActor, slot: Option<usize>, ap: i16, fat: i16, from: u8, to: u8) -> (i16, i16) {
    let stacks = |n: u8| (n / 2) as i16;
    let mult = |n: u8| (1.0 - stacks(n) as f64 * 0.1).max(0.0);
    let delta = stacks(to) - stacks(from);
    if delta == 0 { return (ap, fat); }
    let new_ap = if ap == 0 { 0 } else { (ap - delta).max(1) };
    if !a.uses_fatigue() || a.is_uc_deathless() { return (new_ap, 0); }
    let idx = slot.filter(|&i| i < MAX_SKILL_SLOTS);
    let add = idx.map_or(a.skill_fat_add, |i| a.slot_fat_add[i]) as f64;
    let quoted = idx.filter(|&i| a.slot_fat_raw[i] >= 0.0 && a.flags2 & FL2_LIVE_SKILLS != 0);
    let base = if let Some(i) = quoted {
        a.slot_fat_raw[i] as f64 * f64::from(a.skill_fat_mult()) / mult(a.va_root_tiles).max(0.1)
    } else {
        (fat as f64 - add).max(0.0) / mult(from).max(0.1)
    };
    let raw = base * mult(to) + add;
    (new_ap, ((raw * 10.0 + 1e-6).round() / 10.0).ceil().max(0.0) as i16)
}

impl FlatActor {
    /// Price of skill `slot` now, blows cheaper by the tiles walked (`perk.rf_vigorous_assault`).
    pub fn blow_cost(&self, slot: usize) -> (i16, i16) {
        let (ap, fat) = self.slot_ap_fat_by_idx(slot);
        let flags = self.skill_slots[slot].flags;
        let cheaper = self.perks & PERK_VIGOROUS_ASSAULT != 0 && flags & SSLOT_FL_ATK != 0
            && (flags & SSLOT_FL_RANGED == 0 || self.flags & FL_IS_THROW != 0);
        if cheaper { va_cost(self, Some(slot), ap, fat, self.va_root_tiles, self.va_tiles) } else { (ap, fat) }
    }

    /// Action points `perk.rf_vigorous_assault` takes off a blow after `steps` more tiles.
    pub fn vigor(&self, steps: i8) -> i16 {
        if self.perks & PERK_VIGOROUS_ASSAULT == 0 || (self.is_ranged() && self.flags & FL_IS_THROW == 0) { return 0; }
        i16::from(self.va_tiles.saturating_add(steps.max(0) as u8) / 2) - i16::from(self.va_root_tiles / 2)
    }
}

impl FlatActor {
    fn paid_spear_ap(&self) -> i16 {
        // Mounted racial applies the one-point melee tax only to nonzero attacks.
        let base = self.primary_attack_slot_idx()
            .map(|i| i16::from(self.slot_base_ap[i])).unwrap_or(4).max(4);
        let tax = i16::from(self.mount.riding && !self.mount.has_perk(HORSE_COMBAT));
        i16::from(self.pri_ap).max(base + tax)
    }
}

impl AttackProfile {
    /// Geometry only. A primary strike must reach on the same layer in
    /// scoring, policy probes, tree continuations and actual execution.
    /// Ground elevation does not confer extra range between two flyers.
    #[inline]
    pub(crate) fn primary_reaches(&self, map: &FlatMap, a: &FlatActor, from: i16, t: &FlatActor, distance: i32) -> bool {
        if distance < self.min_r || (!self.is_ranged && !a.same_layer(t)) {
            return false;
        }
        let rise = if a.is_airborne() && t.is_airborne() {
            0
        } else {
            i32::from(map.levels[from as usize]) - i32::from(map.levels[t.tile as usize])
        };
        if self.is_ranged {
            distance <= self.max_r + rise.max(0)
        } else {
            distance <= self.max_r && rise.abs() <= 1
        }
    }

    /// V4.1 Rule 3 (`flight.nut::isGhostWardPhysicalHit`): `effects.pale_ghost_ward` ONLY blocks
    /// non-spell physical attacks (physical melee, physical ranged, beast physical attacks).
    /// Spells, mental/soul/holy/necromancy skills, Orc Shaman `skull_crack`/`totem_gaze`,
    /// `pale_corpse_shot`, `ghastly_touch`, fire/breath attacks, flasks, explosions, and DoTs
    /// pass straight through without consuming charges.
    #[inline]
    pub const fn is_physical_for_ghost_ward(&self) -> bool {
        if self.bypasses_ghost_ward
            || self.is_soul_strike
            || self.is_corpse_shot
            || self.ghost_touch
            || matches!(self.mount_strike, MountStrike::DragonBreath)
            || (self.slot_wep_meta & (SWEP_GHASTLY | SWEP_FLAMES)) != 0
        {
            return false;
        }
        if (self.dmg_meta & SDMG_KNOWN) != 0
            && (self.dmg_meta & (SDMG_CUTTING | SDMG_BLUNT | SDMG_PIERCING)) == 0
            && !self.is_crush_armor
        {
            return false;
        }
        true
    }

    /// `FatigueDealtPerHitMult` of this attack.
    #[inline]
    pub fn fatigue_dealt(&self, user: &FlatActor) -> f32 {
        user.fat_dealt_mult
            + if self.slot_wep_meta & SWEP_EXHAUSTING != 0 {
                4.0
            } else if self.slot_wep_meta & SWEP_TIRING != 0 {
                2.0
            } else {
                0.0
            }
    }

    /// Body attacks take the weapon's damage, direct damage and head chance back out.
    #[inline]
    pub fn is_body_attack(&self) -> bool {
        self.is_heavy_stomp || self.is_rending_pounce || self.mount_strike != MountStrike::None
    }

    /// The bite of a mount keeps the bonus of the rider's two-handed grip.
    pub fn drops_double_grip(&self) -> bool {
        self.is_heavy_stomp || self.is_rending_pounce
    }

    /// Nothing but flames (`actives.ignite_firelance`): mounts take it as fire, not as a blow.
    pub fn is_flames(&self) -> bool {
        self.slot_wep_meta & SWEP_FLAMES != 0
    }

    /// `actives.pale_slay_mount` copies range and costs of the main skill, not its own damage bonus.
    pub fn is_slay_mount(&self) -> bool {
        self.slot_wep_meta & SWEP_SLAY_MOUNT != 0
    }

    pub fn is_lance_thrust(&self) -> bool {
        self.slot_wep_meta & SWEP_LANCE_THRUST != 0
    }

    /// `getAttackOfOpportunity`: a man on foot answers with the clumsy thrust of his lance, never with the poke.
    pub fn reaction_of(a: &FlatActor) -> Self {
        match a.lance_thrust_slot() {
            Some(thrust) => Self::primary_slot_of(a, thrust as i8),
            None => Self::primary_of(a),
        }
    }

    /// A charge of `tiles` puts its run behind the lance.
    pub fn couch(&mut self, rules: &LanceRules, tiles: usize, smites: bool) {
        let run = tiles.max(2);
        let [damage, direct, armor] = rules.per_tile.map(|gain| gain * run as f32);
        self.couched = run as u8;
        self.dmg_mult *= (1.0 + damage) * if smites { 1.15 } else { 1.0 };
        self.dir_mult += direct;
        self.arm_mult *= 1.0 + armor;
    }

    /// A dedicated skill, independent of main-hand ammo, damage and on-hit flags.
    pub fn corpse_shot(a: &FlatActor) -> Self {
        let (ap_cost, fat_cost) = a.slot_ap_fat(SSID_PALE_CORPSE_SHOT, 4, a.cshot_fat as i16);
        let (min_r, max_r) = a.slot_range(SSID_PALE_CORPSE_SHOT, 1, 3);
        Self {
            is_ranged: true, is_corpse_shot: true, ap_cost, fat_cost, fat_is_final: true,
            min_r, max_r, use_shield: true, dmg_meta: SDMG_KNOWN | SDMG_BLUNT,
            arm_mult: 1.0, dir_mult: 0.15, dmg_mult: 1.0,
            ..Self::default()
        }
    }

    pub fn primary_of(a: &FlatActor) -> Self {
        Self::primary_slot_of(a, -1)
    }

    /// Build a primary attack profile bound to an explicit `slot_idx >= 0`, or resolve via the
    /// canonical `FlatActor::primary_attack_slot_idx()` priority when `slot_idx < 0`.
    pub fn primary_slot_of(a: &FlatActor, slot_idx: i8) -> Self {
        let n_sl = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        let bound_idx = if slot_idx >= 0 && (slot_idx as usize) < n_sl {
            Some(slot_idx as usize)
        } else {
            a.primary_attack_slot_idx()
        };
        let (pri_idx, pri_ssid, is_r) = if let Some(idx) = bound_idx {
            let sl = a.skill_slots[idx];
            let sl_r = sl.ssid == SSID_PRIMARY_RANGED
                || ((sl.flags & SSLOT_FL_RANGED) != 0 && sl.ssid != SSID_PRIMARY_MELEE);
            (Some(idx), sl.ssid, sl_r)
        } else {
            let is_r_def = a.is_ranged();
            let def_ssid = if is_r_def { SSID_PRIMARY_RANGED } else { SSID_PRIMARY_MELEE };
            (None, def_ssid, is_r_def)
        };
        let pri_is_sm = !is_r && (pri_ssid == SSID_SPLIT_MAN || (pri_idx.is_none() && a.pri_is_split_man != 0));
        let pri_is_zob = !is_r && pri_ssid == SSID_ZOMBIE_ORC_BITE;
        let pri_is_hc = !is_r && pri_ssid == SSID_RF_HEAVY_CLEAVE;
        let pri_is_gc = !is_r && pri_ssid == SSID_RF_GREAT_CLEAVE;
        let (mut ap_c, mut fat_c) = if let Some(idx) = pri_idx {
            a.slot_ap_fat_by_idx(idx)
        } else {
            a.slot_ap_fat(pri_ssid, a.pri_ap as i16, a.pri_fat as i16)
        };
        let (min_r_v, max_r_v) = if let Some(idx) = pri_idx {
            a.slot_range_by_idx(idx, a.pri_min_r as i32, a.pri_max_r as i32)
        } else {
            a.slot_range(pri_ssid, a.pri_min_r as i32, a.pri_max_r as i32)
        };
        let (pri_sl, pri_dm, pri_wmeta) = match pri_idx {
            Some(idx) => (Some(&a.skill_slots[idx]), a.slot_dmg_meta[idx], a.slot_wep_meta[idx]),
            None => (None, 0, 0),
        };
        let slot_dmg_mult = if pri_is_zob {
            1.0
        } else if pri_is_gc {
            pri_sl.map(|sl| unbake_great_cleave_dmg_mult(a, sl.dmg_mult_pct)).unwrap_or(1.0)
        } else {
            pri_sl
                .map(|sl| if sl.dmg_mult_pct > 0 { (sl.dmg_mult_pct as f32) * 0.01 } else { 1.0 })
                .unwrap_or(1.0)
        };
        let touches = pri_wmeta & SWEP_GHASTLY != 0;
        let slot_arm_mult = if touches {
            0.0
        } else if pri_is_zob {
            0.70
        } else {
            pri_sl
                .and_then(|sl| if sl.arm_mult_pct > 0 { Some(a.arm_mult * (sl.arm_mult_pct as f32) * 0.01) } else { None })
                .unwrap_or(a.arm_mult)
        };
        let slot_dir_mult = if touches {
            1.0
        } else if pri_is_zob {
            0.30
        } else {
            pri_sl
                .and_then(|sl| if sl.dir_mult_pct > 0 { Some((sl.dir_mult_pct as f32) * 0.01) } else { None })
                .unwrap_or(a.dir_mult)
        };
        let is_live = (a.flags2 & FL2_LIVE_SKILLS) != 0;
        let own_blow = pri_sl.filter(|_| matches!(pri_ssid, SSID_SECONDARY_ATTACK | SSID_RUPTURE) && a.primary_attack_slot_idx() == pri_idx);
        // Gen 87 Pillar 1: Zero Double-Discounting for Spear Mastery & Vigorous Assault when `FL2_LIVE_SKILLS` is active!
        if !is_r && (a.perks & PERK_MAST_SPEAR) != 0 && (a.flags2 & FL2_HAS_SPEAR_WEP) != 0 {
            let max_sp_mv = if a.is_2h() { 0 } else { 1 };
            if is_live && a.live_spear_zero_baked != 0 {
                // Live slot already carries 0 AP & half fatigue; un-bake on 2nd swing or excess movement inside MCTS.
                if a.spear_mastery_spent != 0 || a.tiles_moved > max_sp_mv {
                    ap_c = a.paid_spear_ap();
                    fat_c = (fat_c * 2).max(a.pri_fat as i16);
                }
            } else if !is_live && a.spear_mastery_spent == 0 && a.tiles_moved <= max_sp_mv {
                ap_c = 0;
                fat_c /= 2;
            }
        }
        if a.perks & PERK_VIGOROUS_ASSAULT != 0 && (!is_r || a.flags & FL_IS_THROW != 0) {
            (ap_c, fat_c) = va_cost(a, pri_idx, ap_c, fat_c, a.va_root_tiles, a.va_tiles);
        }
        let mut p = Self {
            front_id: 0,
            channel: pri_idx.map_or(ChannelRule::Physical, |i| a.elem.skills[i]),
            is_ranged: is_r,
            is_aoe: false,
            is_stun: false,
            is_heavy_stomp: false,
            is_rending_pounce: false,
            is_disarm: false,
            is_decap: false,
            is_knockback: false,
            is_repel: false,
            is_pummel: false,
            is_puncture: false,
            is_hook: false,
            is_aimed: false,
            is_spider_bite: (a.skills & SK_SPIDER_BITE) != 0,
            dazes: false,
            is_hyena_bite: (a.skills & SK_HYENA_BITE) != 0,
            is_knee_arrow: false,
            is_shield_bash: false,
            is_soul_strike: false,
            is_corpse_shot: false,
            is_handgonne: false,
            is_free_counter: false,
            is_crush_armor: false,
            is_lash: false,
            is_gash: false,
            is_rupture: false,
            is_gouge: false,
            is_devastating: false,
            is_lunge: false,
            is_split_man: pri_is_sm,
            is_vampire_bite: false,
            is_zombie_orc_bite: pri_is_zob,
            is_heavy_cleave: pri_is_hc,
            is_great_cleave: pri_is_gc,
            is_quick_shot: is_r
                && (a.flags & FL_IS_BOW) != 0
                && (a.pri_is_quick_shot != 0
                    || (!is_live && (a.perks2 & PERK2_HIP_SHOOTER) != 0)),
            sec_flags: pri_sl.map(|s| s.sec_flags16()).unwrap_or(0),
            #[cfg(feature = "decision-trace")]
            source_slot: pri_idx,
            slot_wep_meta: pri_wmeta,
            ghost_touch: touches,
            bypasses_ghost_ward: false,
            nether_step: false,
            later_hit: false,
            cascade: a.pri_is_cascade,
            is_whirl_extra: false,
            is_flail_spin_extra: false,
            is_follow_up: false,
            defer_aoe_retrib_clear: false,
            no_hitchance: (pri_dm & SDMG_NO_HITCHANCE) != 0,
            dmg_meta: pri_dm,
            ap_cost: ap_c,
            fat_cost: fat_c,
            fat_is_final: true,
            min_r: min_r_v,
            max_r: max_r_v,
            hit_bonus: pri_sl.map(|s| s.hit_bonus as i32).unwrap_or(a.pri_hit_b as i32),
            near: a.dist_of(pri_idx).filter(|_| !is_r),
            dist_pen: a.dist_of(pri_idx).filter(|_| is_r).unwrap_or(a.pri_dist_pen).into(),
            dir_mult: slot_dir_mult,
            arm_mult: slot_arm_mult,
            dmg_mult: slot_dmg_mult,
            use_shield: pri_sl.map(|s| (s.flags & SSLOT_FL_IGNORE_SH) == 0).unwrap_or(a.pri_use_sh != 0),
            mount_strike: MountStrike::None,
            brace: false,
            spearwall_reaction: false,
            dive_reaction: false,
            pincer: 0,
            couched: 0,
            charge_bonus: 0,
            is_overhead: false,
            astray: false,
        };
        if let Some(sl) = own_blow {
            p.take_secondary_traits(sl);
            if p.is_rupture && sl.dir_mult_pct == 0 {
                p.dir_mult = 0.25;
            }
            if p.is_crush_armor && sl.arm_mult_pct == 0 {
                p.arm_mult = a.arm_mult * 2.0;
            }
        }
        p
    }

    /// A plain blow in the unit's own turn with the weapon in hand.
    pub fn is_sword_blow(&self) -> bool {
        !self.is_ranged && !self.is_aoe && self.sec_flags == 0 && self.ap_cost > 0 && !self.is_body_attack()
    }

    /// What sets a rupture, a pound or a gash apart from a plain blow.
    fn take_secondary_traits(&mut self, sl: &SkillSlot) {
        let sf = sl.sec_flags16();
        self.is_rupture = sl.ssid == SSID_RUPTURE;
        self.is_crush_armor = sf & SEC_FL_MIN10_ARMOR_ONLY != 0;
        self.is_lash = sf & SEC_FL_FORCE_HEAD != 0;
        self.is_gash = sf & SEC_FL_BLEED_GASH != 0;
        self.is_gouge = sf & SEC_FL_GOUGE != 0;
        self.is_devastating = sf & SEC_FL_DEVASTATING_BLOW != 0;
        self.is_lunge = !self.is_rending_pounce && sf & SEC_FL_LUNGE != 0;
        self.cascade = sf & SEC_FL_CASCADE_3HIT != 0;
        if (self.is_gash && !self.is_gouge || self.is_rupture) && self.hit_bonus == 0 {
            self.hit_bonus = 5;
        }
    }

    /// Exact `pale_heavy_stomp.nut` profile:
    /// `6 AP / 25 Fat / r=1..1`, base dmg = `floor(hpMax / 4) + armorWeight` (weaponless, strips weapon direct/head/duelist),
    /// `ArmorEfficiency = 1.4`, `DirectDamageMult = 0.45`, Blunt, ignores half of target's shield MDef,
    /// Stuns primary target for 1 turn, and deals 50% Body Blunt splash + Stagger to 1 adjacent enemy!
    pub fn pale_heavy_stomp_of(a: &FlatActor, slot_idx: i8) -> Self {
        let n_sl = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        let sl_opt = if slot_idx >= 0 && (slot_idx as usize) < n_sl && a.skill_slots[slot_idx as usize].ssid == SSID_PALE_HEAVY_STOMP {
            Some(slot_idx as usize)
        } else {
            a.find_skill_slot_idx(SSID_PALE_HEAVY_STOMP)
        };
        let (ap_c, fat_c) = match sl_opt {
            Some(idx) => a.slot_ap_fat_by_idx(idx),
            None => a.slot_ap_fat(SSID_PALE_HEAVY_STOMP, 6, 25),
        };
        let (min_r_v, max_r_v) = match sl_opt {
            Some(idx) => a.slot_range_by_idx(idx, 1, 1),
            None => a.slot_range(SSID_PALE_HEAVY_STOMP, 1, 1),
        };
        let hit_b = sl_opt.map(|idx| a.skill_slots[idx].hit_bonus as i32).unwrap_or(0);
        let dm_raw = sl_opt.map(|idx| a.slot_dmg_meta[idx]).unwrap_or(0);
        let mut p = Self::primary_of(a);
        p.is_ranged = false;
        p.is_aoe = false;
        p.is_stun = true;
        #[cfg(feature = "decision-trace")]
        {p.source_slot=sl_opt;}
        p.is_heavy_stomp = true;
        p.is_quick_shot = false;
        p.is_split_man = false;
        p.is_vampire_bite = false;
        p.is_zombie_orc_bite = false;
        p.is_heavy_cleave = false;
        p.is_great_cleave = false;
        p.cascade = false;
        p.sec_flags = 0;
        p.slot_wep_meta = 0;
        p.dmg_meta = (dm_raw & !SDMG_IS_WEAPON) | SDMG_KNOWN | SDMG_BLUNT;
        p.no_hitchance = (dm_raw & SDMG_NO_HITCHANCE) != 0;
        p.ap_cost = ap_c;
        p.fat_cost = fat_c;
        p.fat_is_final = true;
        p.min_r = min_r_v;
        p.max_r = max_r_v;
        p.hit_bonus = hit_b;
        p.dist_pen = 0;
        p.dir_mult = 0.45;
        p.arm_mult = 1.40;
        p.dmg_mult = 1.0;
        p.use_shield = true;
        p
    }

    /// Gen 88 (#70): `actives.rf_vampire_bite` (weaponless/disarmed 4 AP / 10 Fat, 20-35 base dmg, 0.5 arm/dir, +15 MSk, +35 head).
    pub fn vampire_bite_of(a: &FlatActor) -> Self {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_VAMPIRE_BITE, 4, 10);
        let (min_r_v, max_r_v) = a.slot_range(SSID_VAMPIRE_BITE, 1, 1);
        let mut p = Self::primary_of(a);
        p.is_ranged = false;
        p.is_aoe = false;
        p.is_quick_shot = false;
        p.is_split_man = false;
        #[cfg(feature = "decision-trace")]
        {p.source_slot=a.find_skill_slot_idx(SSID_VAMPIRE_BITE);}
        p.is_vampire_bite = true;
        p.is_zombie_orc_bite = false;
        p.is_heavy_cleave = false;
        p.is_great_cleave = false;
        p.cascade = false;
        p.sec_flags = 0;
        p.slot_wep_meta = 0;
        p.dmg_meta = SDMG_KNOWN | SDMG_PIERCING;
        p.no_hitchance = false;
        p.ap_cost = ap_c;
        p.fat_cost = fat_c;
        p.fat_is_final = true;
        p.min_r = min_r_v;
        p.max_r = max_r_v;
        p.hit_bonus = 15;
        p.dist_pen = 0;
        p.dir_mult = 0.50;
        p.arm_mult = 0.50;
        p.dmg_mult = 1.0;
        p.use_shield = true;
        p
    }

    /// `actives.hand_to_hand`: what a disarmed fighter has left.
    pub fn fists_of(a: &FlatActor) -> Self {
        const MEAN_DAMAGE: f32 = 7.5;
        let mut p = Self::vampire_bite_of(a);
        #[cfg(feature = "decision-trace")]
        {p.source_slot=a.find_skill_slot_idx(SSID_DISARMED_FISTS);}
        p.is_vampire_bite = false;
        p.channel = ChannelRule::Physical;
        p.dmg_meta = SDMG_KNOWN | SDMG_BLUNT;
        (p.ap_cost, p.fat_cost) = a.slot_ap_fat(SSID_DISARMED_FISTS, 4, 5);
        (p.min_r, p.max_r) = (1, 1);
        p.fat_is_final = true;
        p.hit_bonus = 0;
        p.dir_mult = 0.1;
        p.dmg_mult = 2.0 * MEAN_DAMAGE / f32::from((a.dmg_min + a.dmg_max).max(1));
        p
    }

    /// `actives.throw_spear` at a bearer of a shield always lodges there: no roll, and no wound.
    pub fn lodges_in_shield_of(&self, target: &FlatActor) -> bool {
        self.sec_flags & SEC_FL_SHIELD_BREAK != 0 && target.has_shield()
    }

    /// `isDuelistValid`: a single blow at arm's length, and the lunge.
    pub fn is_duel_blow(&self) -> bool {
        !self.is_zombie_orc_bite && !self.is_body_attack() && !self.is_puncture && !self.is_ranged && !self.is_aoe && (self.max_r == 1 || self.is_lunge)
    }

    /// `overhead_strike` and `smite` add 20 to their own roll; pummel and deep impact of the same mace do not.
    pub fn falls_from_above(&self, a: &FlatActor) -> bool {
        let own = match a.pri_is_overhead {
            0 => false,
            1 => !self.is_pummel && self.sec_flags & SEC_FL_DEEP_IMPACT == 0,
            _ => self.is_overhead,
        };
        own && !self.ghost_touch && !self.nether_step && !self.is_vampire_bite && !self.is_zombie_orc_bite && !self.is_body_attack()
            && !self.is_slay_mount() && !self.is_ranged && !self.is_stun && !self.is_aoe && !self.is_crush_armor
    }

    /// Keep the aim-specific range, distance falloff, direct damage and raw charge.
    /// In particular, an aimed shot cannot advance Hip Shooter's quick-shot counter.
    pub fn aimed_slot(a: &FlatActor, slot: Option<usize>) -> Option<Self> {
        if let Some(i) = slot.or_else(|| a.find_skill_slot_idx(SSID_AIMED_SHOT)) {
            if i >= usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS)
                || a.skill_slots[i].ssid != SSID_AIMED_SHOT
            {
                return None;
            }
            let mut p = Self::from_secondary_slot(a, a.skill_slots[i], a.slot_dmg_meta[i], Some(i));
            p.is_aimed = true;
            p.is_ranged = true;
            if a.dist_of(Some(i)).is_none() {
                p.dist_pen = -2;
            }
            return Some(p);
        }
        if a.skills & SK_AIMED_SHOT == 0 || a.flags2 & FL2_LIVE_SKILLS != 0 {
            return None;
        }
        let mut p = Self::primary_of(a);
        p.is_aimed = true;
        p.is_quick_shot = false;
        p.is_ranged = true;
        p.hit_bonus = 10;
        p.dist_pen = -2;
        p.dmg_mult = 1.10;
        (p.min_r, p.max_r) = (2, 8);
        (p.ap_cost, p.fat_cost) = a.slot_ap_fat(SSID_AIMED_SHOT, 7, 20);
        p.fat_is_final = true;
        Some(p)
    }

    #[inline]
    pub fn priced_fatigue(&self, a: &FlatActor) -> i16 {
        if self.fat_is_final {
            self.fat_cost
        } else {
            a.active_skill_fat_cost(self.fat_cost)
        }
    }

    /// Build a secondary single-target attack profile from a specific `(SkillSlot, dmg_meta)` + optional slot index (A3).
    pub fn from_secondary_slot(a: &FlatActor, sl: SkillSlot, sec_dm: u8, slot_idx: Option<usize>) -> Self {
        let mut p = Self::primary_of(a);
        let is_r = (sl.flags & SSLOT_FL_RANGED) != 0;
        #[cfg(feature = "decision-trace")]
        {p.source_slot=slot_idx;}
        p.channel = slot_idx.map_or(ChannelRule::Physical, |i| a.elem.skills[i]);
        p.is_ranged = is_r;
        p.is_aoe = false;
        p.is_quick_shot = false;
        p.is_overhead = a.pri_is_overhead > 1 && slot_idx == Some(usize::from(a.pri_is_overhead) - 2);
        p.is_split_man = sl.ssid == SSID_SPLIT_MAN;
        p.is_zombie_orc_bite = sl.ssid == SSID_ZOMBIE_ORC_BITE;
        p.is_rending_pounce = sl.ssid == SSID_PALE_RENDING_POUNCE;
        p.is_heavy_cleave = sl.ssid == SSID_RF_HEAVY_CLEAVE;
        p.is_great_cleave = sl.ssid == SSID_RF_GREAT_CLEAVE;
        p.sec_flags = sl.sec_flags16();
        p.slot_wep_meta = slot_idx
            .filter(|&i| i < MAX_SKILL_SLOTS)
            .map(|i| a.slot_wep_meta[i])
            .unwrap_or(0);
        p.dmg_meta = if p.is_rending_pounce {
            (sec_dm & !SDMG_IS_WEAPON) | SDMG_KNOWN | SDMG_CUTTING
        } else {
            sec_dm
        };
        p.no_hitchance = (sec_dm & SDMG_NO_HITCHANCE) != 0;
        p.fat_is_final = true;

        let (mut ap_c, mut fat_c) = if let Some(idx) = slot_idx {
            a.slot_ap_fat_by_idx(idx)
        } else {
            a.slot_ap_fat(sl.ssid, sl.ap_cost as i16, sl.fat_cost as i16)
        };
        if a.perks & PERK_VIGOROUS_ASSAULT != 0 && (!is_r || a.flags & FL_IS_THROW != 0) {
            (ap_c, fat_c) = va_cost(a, slot_idx, ap_c, fat_c, a.va_root_tiles, a.va_tiles);
        }
        p.ap_cost = ap_c;
        p.fat_cost = fat_c;
        p.min_r = (sl.min_r as i32).max(0);
        p.max_r = (sl.max_r as i32).max(0);
        p.hit_bonus = sl.hit_bonus as i32;
        p.near = a.dist_of(slot_idx).filter(|_| !is_r);
        if let Some(per_tile) = a.dist_of(slot_idx).filter(|_| is_r) {
            p.dist_pen = per_tile.into();
        }
        p.take_secondary_traits(&sl);
        p.dmg_mult = if p.is_zombie_orc_bite || p.is_rending_pounce {
            1.0
        } else if p.is_great_cleave {
            unbake_great_cleave_dmg_mult(a, sl.dmg_mult_pct)
        } else if p.is_lunge {
            (a.stat_initiative() / 87.5).clamp(0.35, 2.0)
        } else if sl.dmg_mult_pct > 0 {
            (sl.dmg_mult_pct as f32) * 0.01
        } else if p.is_devastating {
            1.40
        } else {
            1.0
        };
        p.dazes = is_r && sl.ssid == SSID_SECONDARY_ATTACK && a.talents.has(Talent::HeavyStone);
        if p.dazes {
            let usual = 0.5 * f32::from(a.dmg_min + a.dmg_max);
            p.dmg_mult = (usual + 20.0) / usual.max(1.0);
        }
        p.arm_mult = if p.is_zombie_orc_bite {
            0.70
        } else if p.is_rending_pounce {
            1.10
        } else if sl.arm_mult_pct > 0 {
            a.arm_mult * (sl.arm_mult_pct as f32) * 0.01
        } else if p.is_crush_armor {
            a.arm_mult * 2.0
        } else {
            a.arm_mult
        };
        p.dir_mult = if p.is_zombie_orc_bite {
            0.30
        } else if p.is_rending_pounce {
            0.25
        } else if sl.dir_mult_pct > 0 {
            (sl.dir_mult_pct as f32) * 0.01
        } else if p.is_devastating {
            (a.dir_mult + 0.30).min(1.0)
        } else if p.is_rupture {
            0.25
        } else {
            a.dir_mult
        };
        p.use_shield = p.is_zombie_orc_bite || sl.flags & SSLOT_FL_IGNORE_SH == 0;
        p
    }

    /// A3: Resolve an explicit secondary slot index (`dest_tile >= 0`) or fallback to default `secondary_of(a)`.
    pub fn secondary_slot_of(a: &FlatActor, slot_idx: i16) -> Option<Self> {
        if slot_idx >= 0 {
            let idx = slot_idx as usize;
            if idx < (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
                let sl = a.skill_slots[idx];
                if matches!(
                    sl.ssid,
                    SSID_SECONDARY_ATTACK
                        | SSID_RUPTURE
                        | SSID_PALE_RENDING_POUNCE
                        | SSID_SPLIT_MAN
                        | SSID_ZOMBIE_ORC_BITE
                        | SSID_RF_HEAVY_CLEAVE
                        | SSID_RF_GREAT_CLEAVE
                ) || matches!(FrontSkill::from_ssid(sl.ssid),
                    Some(FrontSkill::OrcShamanSkullCrack | FrontSkill::OrcShamanTotemGaze)) {
                    return Some(Self::from_secondary_slot(a, sl, a.slot_dmg_meta[idx], Some(idx)));
                }
            }
        }
        Self::secondary_of(a)
    }

    /// Universal secondary single-target attack profile (`SSID_SECONDARY_ATTACK`, `SSID_RUPTURE`, or paired `SSID_SPLIT_MAN`),
    /// driven dynamically by `SkillSlot` cost, range, hit bonus, dmg/armor/direct multipliers, and `SEC_FL_*` flags.
    pub fn secondary_of(a: &FlatActor) -> Option<Self> {
        let (idxs, cnt) = a.secondary_attack_slot_indices();
        if cnt > 0 {
            let idx = idxs[0];
            return Some(Self::from_secondary_slot(a, a.skill_slots[idx], a.slot_dmg_meta[idx], Some(idx)));
        }
        let (sl, sec_dm) = a.secondary_attack_slot_with_meta()?;
        Some(Self::from_secondary_slot(a, sl, sec_dm, None))
    }

    /// Exact post-movement `(ap_cost, fat_cost)` after walking `add_steps` additional hexes this turn,
    /// accounting for Reforged `perk.rf_vigorous_assault` (`-1 AP` & `-10% Fat` per 2 tiles moved since the last reset)
    /// and Spear Mastery 0-AP un-baking once total movement exceeds `max_sp_mv` (`0` for 2H spears, `1` for 1H spears).
    #[inline]
    pub fn cost_after_move(&self, a: &FlatActor, add_steps: i8) -> (i16, i16) {
        let mut ap_c = self.ap_cost;
        let mut fat_c = self.fat_cost;
        if add_steps <= 0 {
            return (ap_c, fat_c);
        }
        let new_tiles_moved = a.tiles_moved.saturating_add(add_steps);
        if !self.is_ranged && (a.perks & PERK_MAST_SPEAR) != 0 && (a.flags2 & FL2_HAS_SPEAR_WEP) != 0 {
            let max_sp_mv = if a.is_2h() { 0 } else { 1 };
            if ap_c == 0 && a.spear_mastery_spent == 0 && a.tiles_moved <= max_sp_mv && new_tiles_moved > max_sp_mv {
                ap_c = a.paid_spear_ap();
                fat_c = (fat_c * 2).max(a.pri_fat as i16);
            }
        }
        if a.perks & PERK_VIGOROUS_ASSAULT != 0 && (!self.is_ranged || a.flags & FL_IS_THROW != 0) {
            let future = a.va_tiles.saturating_add(add_steps as u8);
            return va_cost(a, a.primary_attack_slot_idx(), ap_c, fat_c, a.va_tiles, future);
        }
        (ap_c, fat_c)
    }
}

#[inline]
pub fn deathblow_applies(tgt: &FlatActor) -> bool {
    tgt.daze_turns > 0
        || tgt.stun_turns > 0
        || tgt.distracted_turns > 0
        || tgt.is_rooted()
        || (tgt.effects & (EFF_DAZED | EFF_STUNNED | EFF_NET | EFF_WEB | EFF_ROOTED | EFF_DISTRACTED | EFF_SLEEPING)) != 0
}

/// Find a legal landing tile for `actives.pale_rending_pounce` (empty unblocked neighbor of `tgt_tile`
/// within distance < 4 of `atk_tile` and `|ΔLevel| <= 1` to `tgt_tile`, preferring closest to `atk_tile`).
#[inline]
pub fn find_pounce_dest(b: &FlatBattleState, atk_tile: i16, tgt_tile: i16) -> i16 {
    if atk_tile < 0 || tgt_tile < 0 {
        return -1;
    }
    let d_at = b.map.tile_dist(atk_tile, tgt_tile);
    if d_at < 1 || d_at > 2 {
        return -1;
    }
    let tl = b.map.levels[tgt_tile as usize];
    let mut best: i16 = -1;
    let mut best_d: i32 = 99;
    for dir in 0..6 {
        let nb = b.map.neighbors[tgt_tile as usize][dir];
        if nb >= 0
            && (nb as usize) < b.map.n_tiles
            && b.occ_actor[nb as usize] < 0
            && b.map.static_blocked[nb as usize] == 0
        {
            let d_nb = b.map.tile_dist(atk_tile, nb);
            if d_nb < 4 && (b.map.levels[nb as usize] - tl).abs() <= 1 && d_nb < best_d {
                best_d = d_nb;
                best = nb;
            }
        }
    }
    best
}

/// `lunge_skill.getDestinationTile`: next to the target and one step away, or, with a reach of three, two steps away
/// over a clear tile without a second change of height. -1 without one.
pub fn find_lunge_dest(b: &FlatBattleState, atk_tile: i16, tgt_tile: i16, reach: i32) -> i16 {
    if atk_tile < 0 || tgt_tile < 0 || !(2..=reach.clamp(2, 3)).contains(&b.map.tile_dist(atk_tile, tgt_tile)) {
        return -1;
    }
    let free = |t: i16| t >= 0 && (t as usize) < b.map.n_tiles && b.occ_actor[t as usize] < 0 && b.map.static_blocked[t as usize] == 0;
    let rise = |x: i16, y: i16| (b.map.levels[x as usize] - b.map.levels[y as usize]).abs();
    let mut far = -1;
    for next in b.map.neighbors[tgt_tile as usize] {
        if !free(next) || rise(next, tgt_tile) > 1 {
            continue;
        }
        match b.map.tile_dist(atk_tile, next) {
            1 if rise(atk_tile, next) <= 1 => return next,
            2 if reach > 2 && far < 0 => {
                let is_clear = |&t: &i16| free(t) && b.map.tile_dist(atk_tile, t) == 1 && rise(atk_tile, t) + rise(t, next) <= 1;
                if b.map.neighbors[next as usize].iter().any(is_clear) {
                    far = next;
                }
            }
            _ => {}
        }
    }
    far
}

/// Find an intervening actor adjacent to `tgt_uid` strictly closer to `at` (ranged cover blocker).
/// Exact Battle Brothers shooting-over-shoulder rule: friendly units directly adjacent to the shooter
/// (`tile_dist(at, nb) <= 1 && bu.side == atk.side`) never provide cover or trigger stray-shot diversion.
/// Matches Reforged 0.9.3 `perk_rf_through_the_ranks.nut`: Through the Ranks does NOT exempt non-adjacent
/// allied cover diversion, it halves `RangedSkillMult *= 0.50` when rolling to hit the diverted ally.
#[inline]
pub fn find_ranged_cover_blocker_from(
    b: &FlatBattleState,
    atk_uid: usize,
    at: i16,
    tgt_uid: usize,
) -> Option<usize> {
    ranged_cover_blockers(b, atk_uid, at, tgt_uid).next()
}

/// Every such blocker; the game picks one of them at random.
pub(super) fn ranged_cover_blockers(
    b: &FlatBattleState,
    atk_uid: usize,
    at: i16,
    tgt_uid: usize,
) -> impl Iterator<Item = usize> + '_ {
    let tgt_air = b.actors[tgt_uid].is_airborne();
    let tt = b.actors[tgt_uid].tile;
    let d = if at < 0 || tt < 0 || tgt_air { 0 } else { b.map.tile_dist(at, tt) };
    let side = b.actors[atk_uid].side;
    let around = if d < 2 { [-1; 6] } else { b.map.neighbors[tt as usize] };
    around.into_iter().filter_map(move |nb| {
        if nb < 0 || b.occ_actor[nb as usize] < 0 {
            return None;
        }
        let near = b.map.tile_dist(at, nb);
        let uid = b.occ_actor[nb as usize] as usize;
        let shoulder = near <= 1 && b.actors[uid].side == side;
        (near < d && uid != atk_uid && b.actors[uid].alive() && !b.actors[uid].is_airborne() && !shoulder).then_some(uid)
    })
}

/// Find an intervening ranged cover blocker from `atk_uid`'s current tile toward `tgt_uid`.
#[inline]
pub fn find_ranged_cover_blocker(b: &FlatBattleState, atk_uid: usize, tgt_uid: usize) -> Option<usize> {
    find_ranged_cover_blocker_from(b, atk_uid, b.actors[atk_uid].tile, tgt_uid)
}

/// Strictly-public `PublicBoardView` mirror of `find_ranged_cover_blocker_from` (zero FoW leak).
#[inline]
pub fn find_ranged_cover_blocker_from_view(
    view: &crate::state::PublicBoardView<'_>,
    atk_uid: usize,
    at: i16,
    tgt_uid: usize,
) -> Option<usize> {
    let b = view.raw;
    if atk_uid >= b.n_actors || tgt_uid >= b.n_actors || !view.is_alive_public(tgt_uid) || b.actors[tgt_uid].is_airborne() {
        return None;
    }
    let tt = b.actors[tgt_uid].tile;
    if at < 0 || tt < 0 {
        return None;
    }
    let d = b.map.tile_dist(at, tt);
    if d < 2 {
        return None;
    }
    let atk_side = b.actors[atk_uid].side;
    for dir in 0..6 {
        let nb = b.map.neighbors[tt as usize][dir];
        if nb >= 0 {
            let occ = view.occ_actor_at(nb as usize);
            if occ >= 0 {
                let d_nb = b.map.tile_dist(at, nb);
                if d_nb < d {
                    let bu = occ as usize;
                    if bu != atk_uid && view.is_alive_public(bu) && !b.actors[bu].is_airborne() {
                        if d_nb <= 1 && b.actors[bu].side == atk_side {
                            continue;
                        }
                        return Some(bu);
                    }
                }
            }
        }
    }
    None
}

/// Exact Reforged 0.9.3 `actives.recover` Hard Constraint:
/// Legal iff `tiles_moved == 0 && used_skill == 0 && ap >= req_ap` (where `req_ap` is the live
/// `SSID_RECOVER` slot AP cost — typically 9 — so 7/7 AP units never emit invalid Recover candidates,
/// and root live `usable == 0` is strictly respected until next turn resets `SSLOT_FL_LIVE_CHECKED`).
#[inline]
pub fn can_use_recover(a: &FlatActor) -> bool {
    if (a.skills & SK_RECOVER) == 0 || !a.uses_fatigue() || a.is_uc_deathless() {
        return false;
    }
    if a.is_rider_stunned_aloft() || (a.is_solo_flyer() && a.is_airborne()) {
        return false;
    }
    if a.is_live_slot_root_unusable(SSID_RECOVER) {
        return false;
    }
    if (a.flags2 & FL2_LIVE_SKILLS) != 0 && !a.has_skill_slot(SSID_RECOVER) {
        return false;
    }
    let req_ap = a
        .find_skill_slot(SSID_RECOVER)
        .filter(|sl| sl.ap_cost > 0)
        .map_or(a.ap_max.min(9), |sl| sl.ap_cost as i16);
    a.tiles_moved == 0 && a.used_skill == 0 && a.ap >= req_ap
}

#[inline]
pub fn execute_recover(a: &mut FlatActor) -> bool {
    if !can_use_recover(a) {
        return false;
    }
    a.va_tiles = 0;
    a.fat /= 2;
    if a.mount.riding && !a.is_airborne() {
        a.mount.fat /= 2;
    }
    a.ap = 0;
    a.used_skill = 1;
    a.unstoppable_stacks = 0;
    a.unstoppable_gaining = 0;
    a.faf_req_recover = 0;
    a.faf_spent = 1;
    a.deep_cuts_target_uid = -1;
    a.is_turn_done = 1;
    true
}

/// Exact Reforged 0.9.3 `perk_quick_hands` + `perk_rf_hybridization` + BGP Command Link (`Count >= 3`) swap AP cost:
/// - `perk_quick_hands`: 1 free swap/turn (`quick_hands_spent == 0`, NEVER Shields, NEVER 2H melee <-> 2H melee,
///   NEVER when dropping an offhand shield for a 2H weapon).
/// - `perk_rf_hybridization`: 1 free swap/turn ONLY when swapping to or from a Throwing Weapon (`involves_throwing`),
///   NEVER for Nets, Whips, Bombs, or non-throwing swaps!
/// - Command Link (`cmd_link_count >= 3 && cmd_swap_spent == 0`): 1 free swap/turn.
#[inline]
pub fn item_swap_ap(
    a: &FlatActor,
    new_is_shield: bool,
    new_is_2h_melee: bool,
    involves_throwing: bool,
) -> i16 {
    let has_qh = (a.perks & PERK_QUICK_HANDS) != 0
        || (involves_throwing && (a.perks & PERK_HYBRIDIZATION) != 0);
    let old_is_2h_melee = a.is_2h() && !a.is_ranged();
    let both_2h_melee = old_is_2h_melee && new_is_2h_melee;
    let need_drop_off = new_is_2h_melee && a.has_shield();
    if has_qh && a.quick_hands_spent == 0 && !new_is_shield && !both_2h_melee && !need_drop_off {
        0
    } else if a.cmd_link_count >= 3 && a.cmd_swap_spent == 0 {
        0
    } else {
        4
    }
}

#[inline]
pub fn quick_hands_swap_ap(a: &FlatActor, new_is_shield: bool, new_is_2h_melee: bool) -> i16 {
    item_swap_ap(a, new_is_shield, new_is_2h_melee, false)
}

/// Consume whichever 0-AP swap charge (`quick_hands_spent` or `cmd_swap_spent`) funded an item swap,
/// and mark `sim_swapped_in_turn = 1` so search-time swaps invalidate pre-swap root slot quotes.
#[inline]
pub fn consume_free_item_swap(a: &mut FlatActor, new_is_shield: bool, new_is_2h_melee: bool) {
    let has_qh = (a.perks & PERK_QUICK_HANDS) != 0;
    let old_is_2h_melee = a.is_2h() && !a.is_ranged();
    let both_2h_melee = old_is_2h_melee && new_is_2h_melee;
    let need_drop_off = new_is_2h_melee && a.has_shield();
    if has_qh && a.quick_hands_spent == 0 && !new_is_shield && !both_2h_melee && !need_drop_off {
        a.quick_hands_spent = 1;
    } else if a.cmd_link_count >= 3 && a.cmd_swap_spent == 0 {
        a.cmd_swap_spent = 1;
    }
    a.sim_swapped_in_turn = 1;
}
