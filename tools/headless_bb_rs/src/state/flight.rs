//! Compact flight state (`actor.m.PaleFlightState`) and rules for `pale_sovereign/flight.nut` (V4.0 §7.6).

use serde_json::Value;

pub const FL_FLIGHT_CAN_FLY: u16 = 1 << 0;
pub const FL_FLIGHT_AIRBORNE: u16 = 1 << 1;
pub const FL_FLIGHT_SOLO: u16 = 1 << 2;
pub const FL_FLIGHT_WING_INJ: u16 = 1 << 3;
pub const FL_FLIGHT_RSA: u16 = 1 << 4;
pub const FL_FLIGHT_OBSIDIAN_PLATE: u16 = 1 << 5;
pub const FL_FLIGHT_EAGLE_MARKED: u16 = 1 << 6;
pub const FL_FLIGHT_CAN_EAGLE_MARK: u16 = 1 << 7;
pub const FL_FLIGHT_CAN_WING_BUFFET: u16 = 1 << 8;
pub const FL_FLIGHT_HEAVY_BARDING: u16 = 1 << 9;
pub const FL_FLIGHT_CAN_SCAVENGE: u16 = 1 << 10;
pub const FL_FLIGHT_SPIT_VENOM: u16 = 1 << 11;
pub const FL_FLIGHT_GIANT_NET_IMM: u16 = 1 << 12;
pub const FL_FLIGHT_HOV_QUOTED: u16 = 1 << 13;
pub const FL_FLIGHT_BONE_DRAGON_BREATH: u16 = 1 << 14;
pub const FL_FLIGHT_GIANT_BAT: u16 = 1 << 15;

/// Compact 18-byte `Copy` flight state stored inline on `FlatActor` (zero heap allocations).
#[repr(C)]
#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub struct FlightState {
    pub flags: u16,
    /// Round in which the unit actively took off (`-1` if battle-start / unleashed airborne or never took off).
    pub takeoff_round: i16,
    /// Round until which active `pale_take_off` / `pale_land` is locked (`b.round < stance_lock_until` -> locked).
    pub stance_lock_until: u16,
    /// Round in which hover fatigue upkeep was last settled (`wait` / resume never double-charges).
    pub last_upkeep_round: u16,
    /// Base hover fatigue cost WITHOUT the `+5` wing injury penalty (added dynamically by `effective_hover_fat`).
    pub hover_fat: i8,
    /// Active `pale_take_off` fatigue cost (mount fatigue for riders, self fatigue for solo flyers).
    pub takeoff_fat: i8,
    /// Air-to-ground dive ram multiplier in percent (`100..=130`, e.g. `130` = `1.30x`).
    pub dive_mult_pct: u8,
    /// Grounded flyer ram multiplier in percent (`50..=100`, e.g. `75` = `0.75x`).
    pub ground_ram_pct: u8,
    /// `SizeValue + SelfWeight` (§2.4 table: `3, 5, 7, 9, 11`, or `19` for stone gargoyle).
    pub body_weight: u8,
    /// `SizeValue` (`3, 5, 7, 9, 11`; `>= 9` grants giant net/web immunity).
    pub size_value: u8,
    /// Remaining turns of `effects.pale_forced_landing` (`-2 AP` on current & next turn).
    pub forced_land_turns: i8,
    /// Consecutive airborne turns without a melee attack for solo flyer anti-kite rule (§2.4 / §7.4).
    pub no_melee_turns: u8,
    /// Actor index currently marked by this unit's `pale_eagle_mark` (`-1` if none).
    pub marked_target_uid: i8,
    /// Remaining or spent uses of `pale_vulture_scavenge` (`0..=2` uses left when `FL_FLIGHT_CAN_SCAVENGE` is set).
    pub scavenge_left: u8,
    /// Per-race rider self-weight (`0` spectral, `3` goblin/skeleton/mummy/Lich, `4` human/zombie/vampire/default,
    /// `5` orc/draugr/bloated, `6` corpse_colossus/flesh_golem; Spec Addendum 3 `#139`).
    pub rider_self_weight: i32,
    /// Root `base_hover_weight` captured at parse time when `hov` was quoted, so mid-rollout load/saddle/`rsw` changes update `hover_cost`.
    pub root_hover_w: i16,
    /// Remaining cooldown turns (`0..=2`) of T5 `actives.pale_mount_bone_dragon_breath` (`冥焰龙息`).
    pub breath_cd: u8,
    pub shriek: bool,
    pub shriek_turns: u8,
    /// Remaining cooldown turns (`0..=3`) of `actives.pale_wing_buffet_takeoff` (`振翼起飞`).
    pub wing_buffet_cd: u8,
    /// Mounted injury threshold, crash multiplier and additive shooting angle bonus.
    pub wing_pct: u8,
    pub fall_pct: u8,
    pub angle_mod: i8,
}

impl Default for FlightState {
    #[inline]
    fn default() -> Self {
        Self {
            flags: 0,
            takeoff_round: -1,
            stance_lock_until: 0,
            last_upkeep_round: 0,
            hover_fat: 0,
            takeoff_fat: 12,
            dive_mult_pct: 100,
            ground_ram_pct: 100,
            body_weight: 5,
            size_value: 5,
            forced_land_turns: 0,
            no_melee_turns: 0,
            marked_target_uid: -1,
            scavenge_left: 0,
            rider_self_weight: 4,
            root_hover_w: 0,
            breath_cd: 0,
            shriek: false,
            shriek_turns: 0,
            wing_buffet_cd: 0,
            wing_pct: 35,
            fall_pct: 100,
            angle_mod: 0,
        }
    }
}

impl FlightState {
    #[inline]
    pub const fn giant_bat(&self) -> bool {
        self.flags & FL_FLIGHT_GIANT_BAT != 0
    }

    #[inline]
    pub const fn stance_dive_pct(&self) -> u8 {
        if self.giant_bat() || self.size_value <= 3 { 100 } else { 120 }
    }

    #[inline]
    pub const fn stance_ground_pct(&self, pegasus: bool) -> u8 {
        if pegasus && !self.is_solo() && self.ground_ram_pct == 72 { 72 } else { 65 }
    }

    pub fn from_json(v: &Value) -> Self {
        let mut s = Self::default();
        if !v.is_object() {
            return s;
        }
        let b_of = |k: &str| v.get(k).and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false);
        let i_of = |k: &str, def: i64| v.get(k).and_then(|x| x.as_i64()).unwrap_or(def);
        let f_of = |k: &str, def: f64| v.get(k).and_then(|x| x.as_f64()).unwrap_or(def);

        let mark_only = b_of("markOnly");
        if !mark_only
            && (v.get("air").is_some()
                || v.get("hov").is_some()
                || v.get("solo").is_some()
                || v.get("dvm").is_some()
                || b_of("fly"))
        {
            s.flags |= FL_FLIGHT_CAN_FLY;
        }
        if b_of("air") {
            s.flags |= FL_FLIGHT_CAN_FLY | FL_FLIGHT_AIRBORNE;
        }
        if b_of("solo") {
            s.flags |= FL_FLIGHT_CAN_FLY | FL_FLIGHT_SOLO;
        }
        let wng = b_of("wng");
        if wng {
            s.flags |= FL_FLIGHT_WING_INJ;
        }
        if b_of("rsa") {
            s.flags |= FL_FLIGHT_RSA;
        }
        if b_of("obsP") {
            s.flags |= FL_FLIGHT_OBSIDIAN_PLATE;
        }
        if b_of("eMark") {
            s.flags |= FL_FLIGHT_EAGLE_MARKED;
        }
        if b_of("canEMark") {
            s.flags |= FL_FLIGHT_CAN_EAGLE_MARK;
        }
        if b_of("canWBuf") {
            s.flags |= FL_FLIGHT_CAN_WING_BUFFET;
        }
        if b_of("hBard") {
            s.flags |= FL_FLIGHT_HEAVY_BARDING;
        }
        if b_of("canScav") {
            s.flags |= FL_FLIGHT_CAN_SCAVENGE;
        }
        if b_of("spitV") {
            s.flags |= FL_FLIGHT_SPIT_VENOM;
        }
        if b_of("gbat") {
            s.flags |= FL_FLIGHT_GIANT_BAT;
        }
        if b_of("bdb") {
            s.flags |= FL_FLIGHT_BONE_DRAGON_BREATH;
        }

        s.takeoff_round = i_of("tko", -1).clamp(-1, 9999) as i16;
        s.stance_lock_until = i_of("stl", 0).clamp(0, 9999) as u16;
        s.last_upkeep_round = i_of("lup", 0).clamp(0, 9999) as u16;

        if v.get("hov").is_some() {
            s.flags |= FL_FLIGHT_HOV_QUOTED;
        }
        let raw_hov = i_of("hov", 0).clamp(0, 100) as i8;
        // `F.getHoverFatigue` in Squirrel includes `+5` when wing-injured; store uninjured base so
        // mid-rollout wing injury or scavenge heal never double-adds or under-subtracts `+5`.
        let hov_has_wng = wng && !b_of("hovBase");
        s.hover_fat = if hov_has_wng { (raw_hov - 5).max(0) } else { raw_hov };
        s.takeoff_fat = i_of("tkoFat", if (s.flags & FL_FLIGHT_SOLO) != 0 { 14 } else { 12 }).clamp(0, 100) as i8;

        s.wing_pct = i_of("wingPct", 35).clamp(1, 100) as u8;
        s.fall_pct = i_of("fallPct", 100).clamp(1, 200) as u8;
        s.angle_mod = i_of("angleMod", 0).clamp(-50, 50) as i8;
        let dvm = f_of("dvm", 1.0);
        s.dive_mult_pct = if dvm > 3.0 {
            (dvm.round() as i64).clamp(50, 200) as u8
        } else {
            ((dvm * 100.0).round() as i64).clamp(50, 200) as u8
        };
        let grm = f_of("grm", if (s.flags & FL_FLIGHT_CAN_FLY) != 0 && (s.flags & FL_FLIGHT_SOLO) == 0 { 0.75 } else { 1.0 });
        s.ground_ram_pct = if grm > 3.0 {
            (grm.round() as i64).clamp(25, 150) as u8
        } else {
            ((grm * 100.0).round() as i64).clamp(25, 150) as u8
        };

        let bw = v
            .get("w")
            .or_else(|| v.get("bw"))
            .and_then(Value::as_i64)
            .unwrap_or(5)
            .clamp(1, 60) as u8;
        s.body_weight = bw;
        s.size_value = i_of("sz", i64::from(bw.min(11))).clamp(1, 20) as u8;
        if b_of("netImm") || s.size_value >= 9 {
            s.flags |= FL_FLIGHT_GIANT_NET_IMM;
        }
        s.forced_land_turns = i_of("fl", 0).clamp(0, 10) as i8;
        s.no_melee_turns = i_of("noMel", 0).clamp(0, 20) as u8;
        s.scavenge_left = i_of("scavL", if (s.flags & FL_FLIGHT_CAN_SCAVENGE) != 0 { 2 } else { 0 }).clamp(0, 4) as u8;
        s.rider_self_weight = i_of("rsw", 4).clamp(0, 20) as i32;
        s.breath_cd = i_of("bdbCd", 0).max(i_of("spitCd", 0)).clamp(0, 10) as u8;
        s.wing_buffet_cd = i_of("wBufCd", 0).clamp(0, 10) as u8;
        s
    }

    #[inline]
    pub const fn can_fly(&self) -> bool {
        (self.flags & FL_FLIGHT_CAN_FLY) != 0
    }

    #[inline]
    pub const fn is_airborne(&self) -> bool {
        (self.flags & FL_FLIGHT_AIRBORNE) != 0
    }

    #[inline]
    pub const fn is_solo(&self) -> bool {
        (self.flags & FL_FLIGHT_SOLO) != 0
    }

    #[inline]
    pub const fn has_wing_injury(&self) -> bool {
        (self.flags & FL_FLIGHT_WING_INJ) != 0
    }

    #[inline]
    pub const fn is_rider_stunned_aloft(&self) -> bool {
        (self.flags & FL_FLIGHT_RSA) != 0
    }

    #[inline]
    pub const fn has_obsidian_plate(&self) -> bool {
        (self.flags & FL_FLIGHT_OBSIDIAN_PLATE) != 0
    }

    #[inline]
    pub const fn is_eagle_marked(&self) -> bool {
        (self.flags & FL_FLIGHT_EAGLE_MARKED) != 0
    }

    #[inline]
    pub const fn has_heavy_barding(&self) -> bool {
        (self.flags & FL_FLIGHT_HEAVY_BARDING) != 0
    }

    #[inline]
    pub const fn can_eagle_mark(&self) -> bool {
        (self.flags & FL_FLIGHT_CAN_EAGLE_MARK) != 0
    }

    #[inline]
    pub const fn can_vulture_scavenge(&self) -> bool {
        (self.flags & FL_FLIGHT_CAN_SCAVENGE) != 0 && self.scavenge_left > 0
    }

    #[inline]
    pub const fn has_spit_venom(&self) -> bool {
        (self.flags & FL_FLIGHT_SPIT_VENOM) != 0
    }

    #[inline]
    pub const fn has_bone_dragon_breath(&self) -> bool {
        (self.flags & FL_FLIGHT_BONE_DRAGON_BREATH) != 0
    }

    #[inline]
    pub const fn can_wing_buffet(&self) -> bool {
        (self.flags & FL_FLIGHT_CAN_WING_BUFFET) != 0
    }

    #[inline]
    pub const fn has_giant_net_imm_flag(&self) -> bool {
        (self.flags & FL_FLIGHT_GIANT_NET_IMM) != 0
    }

    /// Effective hover fatigue per round, including `+5` when wing-injured.
    #[inline]
    pub const fn effective_hover_fat(&self) -> i16 {
        let add = if self.has_wing_injury() { 5 } else { 0 };
        let v = (self.hover_fat as i16) + add;
        if v < 0 { 0 } else { v }
    }

    /// True if air-to-ground dive is unlocked on `round` (`takeoff_round < round`, §2.3 / §2.5).
    #[inline]
    pub const fn can_dive_on_round(&self, round: u16) -> bool {
        self.is_airborne() && (self.takeoff_round < 0 || (self.takeoff_round as i32) < (round as i32))
    }

    /// True if active stance switch (`pale_take_off` or `pale_land`) is off cooldown on `round`.
    #[inline]
    pub const fn stance_unlocked(&self, round: u16) -> bool {
        round >= self.stance_lock_until
    }

    /// True if active `pale_land` is unlocked on `round` (both stance cooldown and 2-turn post-takeoff land lock, `flight.nut:1381,1510`).
    #[inline]
    pub const fn land_unlocked(&self, round: u16) -> bool {
        self.stance_unlocked(round)
            && (self.takeoff_round < 0 || (round as i32) >= (self.takeoff_round as i32) + 2)
    }

    #[inline]
    pub fn dive_ram_mult(&self) -> f32 {
        f32::from(self.dive_mult_pct) * 0.01
    }

    #[inline]
    pub fn ground_ram_mult(&self) -> f32 {
        f32::from(self.ground_ram_pct) * 0.01
    }
}
