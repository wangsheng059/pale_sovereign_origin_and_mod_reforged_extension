//! V6.3 character sheets. Never add the Magic column to a school twice.
//! The live protocol supplies raw columns, with transient defenses removed.
//! Actors remain Copy. No heap ownership or per-candidate JSON work.
use super::{element_rows, FlatActor, FlatBattleState, EFF_SHIELDWALL};
use serde_json::Value;

pub const PHYSICAL: usize = 0;
pub const MAGIC: usize = 1;
pub const FIRE: usize = 2;
pub const ICE: usize = 3;
pub const THUNDER: usize = 4;
pub const ACID: usize = 5;
pub const HOLY: usize = 6;
pub const NECRO: usize = 7;
pub const ARMOR_SHARE: [u8; 8] = [0, 0, 75, 35, 25, 85, 30, 20];
pub const W_HAMMER: u8 = 1;
pub const W_SUNDER: u8 = 2;
pub const W_SKULLSPLITTER: u8 = 4;
pub const W_SUN_BOW: u8 = 8;
pub const W_MOON: u8 = 16;
pub const W_TIDE: u8 = 32;
pub const W_THROWING: u8 = 64;

#[derive(Debug, Default, Copy, Clone, PartialEq, Eq)]
pub struct SchoolRoll {
    pub col: u8,
    pub lo: u8,
    pub hi: u8,
    pub undead: u8,
}

#[derive(Debug, Default, Copy, Clone, PartialEq, Eq)]
pub struct ChannelWeapon {
    pub bits: u8,
    pub oil: u8,
    pub active: [SchoolRoll; 2],
    pub clean: [SchoolRoll; 2],
}

fn byte(v: &Value) -> u8 {
    v.as_u64().unwrap_or(0).min(255) as u8
}
fn flag(v: &Value) -> bool {
    v.as_bool().unwrap_or_else(|| byte(v) != 0)
}

impl ChannelWeapon {
    pub fn from_row(v: &Value) -> Self {
        let parts = |row: &Value| -> [SchoolRoll; 2] {
            std::array::from_fn(|i| {
                let idx = 4 * i + 1;
                let col = byte(&row[idx]);
                if i >= byte(&row[0]) as usize || !(1..=7).contains(&col) {
                    return SchoolRoll::default();
                }
                let lo = byte(&row[idx + 1]);
                SchoolRoll {
                    col,
                    lo,
                    hi: byte(&row[idx + 2]).max(lo),
                    undead: byte(&row[idx + 3]),
                }
            })
        };
        Self {
            bits: byte(&v[0]),
            oil: byte(&v[1]),
            active: parts(&v[2]),
            clean: parts(&v[3]),
        }
    }
}

// Pack layer lifetimes into three two-bit cells per school, oldest first.
#[cfg_attr(feature = "decision-trace", derive(PartialEq))]
#[derive(Default, Debug, Copy, Clone)]
pub struct ElementState {
    pub skills: [ChannelRule; super::MAX_SKILL_SLOTS],
    pub is_vampire_low: bool,
    pub soul_link: bool,
    pub status_tick: bool,
    pub vial_turns: [u8; 2],
    pub vial_source: [u8; 2],
    pub vial_ticked: u8,
    pub old_scales: bool,
    pub delicate: bool,
    pub dry_shell: bool,
    pub raw: [i16; 8],
    pub bonus: [i8; 8],
    pub mount: [i8; 8],
    pub immune: u8,
    pub cap: u8,
    pub native_fire: i8,
    pub innate_fire: i8,
    pub has_native_fire: bool,
    pub minimum: bool,
    pub undead: bool,
    pub holy_target: bool,
    pub boss: bool,
    pub rock: bool,
    pub ash_vulture: bool,
    pub spider: bool,
    pub mount_undead: bool,
    pub shell: bool,
    pub metal: bool,
    pub body_metal: bool,
    pub bone_armor: bool,
    pub shield_expert: bool,
    pub bulwark: bool,
    pub master: bool,
    pub grandmaster: bool,
    pub mastery: bool,
    pub hammer_mastery: bool,
    pub warmth: bool,
    pub cloak: bool,
    pub flesh: bool,
    pub hold_out: bool,
    pub petrified: bool,
    pub light: bool,
    pub guarded: bool,
    pub soul33: bool,
    pub soul36: bool,
    pub necro_rate: u8,
    pub weapon: ChannelWeapon,
    pub bag: [ChannelWeapon; 2],
    pub racial: SchoolRoll,
    pub layers: [u8; 6],
    // Store uid+1, leaving zero for an unknown or dead source.
    pub source: [u8; 6],
    pub ticked: u8,
    pub fracture: u8,
    pub fracture_turns: u8,
    pub rock_turns: u8,
    pub dent_turns: u8,
    pub pending_freeze: u8,
    pub frozen: u8,
    pub freeze_lock: u8,
    pub frost_baked: bool,
    pub action: u32,
    pub stacked: u8,
    pub burst: bool,
    pub weapon_hit: bool,
    pub owner_action: u32,
    pub drained: u8,
    pub restored: u8,
    pub oil_used: bool,
    pub used_round: u8,
}

impl ElementState {
    #[inline]
    pub fn enabled(&self) -> bool {
        self.cap > 0
    }
    #[inline]
    pub fn count(&self, col: usize) -> u8 {
        let cell = self.layers[col - 2];
        (cell & 3 != 0) as u8 + (cell & 12 != 0) as u8 + (cell & 48 != 0) as u8
    }
    #[inline]
    pub fn physical(&self, armor: i32, pierce: i16) -> i16 {
        let mut raw = self.raw[PHYSICAL];
        if self.bulwark && armor >= 300 {
            raw += 4;
        }
        if self.rock_turns > 0 {
            raw -= 15;
        }
        (raw.min(self.cap as i16) - self.fracture as i16 - 3 * self.count(ACID) as i16 - pierce)
            .max(0)
    }
    pub fn resist(&self, col: usize, magic: i16, pierce: i16, ground: bool) -> i16 {
        self.resist_at(col, magic, pierce, ground, true)
    }
    #[inline]
    pub fn resist_at(
        &self,
        col: usize,
        magic: i16,
        pierce: i16,
        ground: bool,
        body_intact: bool,
    ) -> i16 {
        let mut n = self.raw[col] + magic - (self.raw[MAGIC] + magic).max(0).min(pierce.max(0));
        // The snapshot already includes the metal penalty. Undo it before
        // clamping, starting with the first packet after the armor breaks.
        if col == THUNDER && self.body_metal && !body_intact {
            n += 15;
        }
        if ground && col == FIRE && self.has_native_fire {
            let native = self.native_fire as i16;
            n += native - self.innate_fire as i16;
            return n.clamp((-50).min(native), 60.max(native));
        }
        n.clamp(-50, 60)
    }
    pub fn heal(&self, amount: i16) -> i16 {
        let pct = match self.count(HOLY) {
            2.. => 0,
            1 => 50,
            _ if self.count(FIRE) > 0 => 65,
            _ => 100,
        };
        ((i32::from(amount.max(0)) * pct + 50) / 100) as i16
    }
    pub fn begin_target(&mut self, action: u32) {
        if self.action != action {
            self.action = action;
            self.stacked = 0;
            self.burst = false;
            self.weapon_hit = false;
        }
    }
    pub fn begin_owner(&mut self, action: u32) {
        if self.owner_action != action {
            self.owner_action = action;
            self.drained = 0;
            self.restored = 0;
            if self.oil_used && self.weapon.oil == 0 {
                self.weapon.active = self.weapon.clean;
            }
            self.oil_used = false;
        }
    }
}

impl FlatBattleState {
    pub fn near_necro_master(&self, uid: usize) -> bool {
        let u = &self.actors[uid];
        if u.elem.master {
            return true;
        }
        if !u.elem.undead || u.tile < 0 {
            return false;
        }
        self.actors[..self.n_actors].iter().any(|a| {
            a.elem.master
                && a.side == u.side
                && a.alive_on_map()
                && self.map.tile_dist(u.tile, a.tile) <= 3
        })
    }

    #[inline]
    pub fn magic_bonus(&self, uid: usize) -> i16 {
        let a = &self.actors[uid];
        let shield = a.elem.shield_expert && a.has_shield() && a.effects & EFF_SHIELDWALL != 0;
        6 * i16::from(self.near_necro_master(uid)) + 8 * i16::from(shield)
    }
}

impl FlatActor {
    /// Ground hazards only. Hits from burning projectiles can still reach flyers.
    #[inline]
    pub(crate) fn susceptible_to_tile_fire(&self) -> bool {
        self.effects2 & super::EFF2_IMM_FIRE == 0
            && (!self.elem.enabled() || self.elem.immune & (1 << FIRE) == 0)
    }

    #[inline]
    pub(crate) fn exposed_to_tile_fire(&self) -> bool {
        !self.is_airborne() && self.susceptible_to_tile_fire()
    }

    #[inline]
    pub(crate) fn susceptible_to_miasma(&self) -> bool {
        !self.is_undead()
            && self.perks2 & super::PERK2_IMM_POISON == 0
            && self.miasma_mult > 0.0
            && (!self.elem.enabled() || self.elem.immune & (1 << NECRO) == 0)
    }

    pub(crate) fn load_elements(&mut self, row: &Value, round: u16) {
        let v = &row["el"];
        let key = v["key"]
            .as_str()
            .or_else(|| row["cls"].as_str())
            .or_else(|| row["class"].as_str())
            .unwrap_or("");
        let key = key
            .rsplit('/')
            .next()
            .unwrap_or(key)
            .trim_end_matches(".nut");
        let innate = element_rows::innate(key);
        // Full legacy snapshots often contain an old class but no applicable
        // version. An explicit el object opts into the new rules.
        if !v.is_object() && row["v63"].as_bool() != Some(true) {
            return;
        }
        let (vals, mask) = innate.unwrap_or_default();
        let mut e = ElementState::default();
        let mount = row["mt"]["id"].as_str().unwrap_or("");
        let (mount_vals, _) = element_rows::mount_innate(mount).unwrap_or_default();
        for i in 0..8 {
            e.raw[i] = v["raw"][i]
                .as_i64()
                .unwrap_or(vals[i] as i64)
                .clamp(-500, 500) as i16;
            e.bonus[i] = v["bonus"][i].as_i64().unwrap_or(0).clamp(-100, 127) as i8;
            e.mount[i] = v["mount"][i]
                .as_i64()
                .unwrap_or(mount_vals[i] as i64)
                .clamp(-128, 127) as i8;
        }
        e.cap = v["cap"].as_u64().unwrap_or(50).clamp(1, 60) as u8;
        e.immune = v["imm"].as_u64().unwrap_or(mask as u64) as u8;
        if v["nativeFire"].is_array() {
            e.has_native_fire = true;
            e.native_fire = v["nativeFire"][0].as_i64().unwrap_or(0).clamp(-128, 127) as i8;
            e.innate_fire = v["nativeFire"][1].as_i64().unwrap_or(0).clamp(-128, 127) as i8;
        }
        e.minimum = v["min"].is_null() || flag(&v["min"]);
        e.undead = if v["undead"].is_null() {
            self.is_undead()
        } else {
            flag(&v["undead"])
        };
        e.holy_target = if v["holy"].is_null() {
            e.undead
        } else {
            flag(&v["holy"])
        };
        e.boss = flag(&v["boss"]);
        e.is_vampire_low = key == "vampire_low";
        e.soul_link = flag(&v["link"]);
        e.old_scales = flag(&v["scales"]);
        e.delicate = flag(&v["delicate"]);
        e.dry_shell = flag(&v["dryShell"]);
        e.ash_vulture = key == "bp_ash_vulture";
        e.rock = matches!(key, "wild_rock_unhold" | "orc_rock_unhold");
        e.spider = matches!(mount, "giant_spider" | "undead_giant_spider");
        e.mount_undead = flag(&v["mountUndead"]) || self.mount.undead;
        e.shell = flag(&v["shell"]);
        e.metal = flag(&v["metal"]);
        e.body_metal = flag(&v["bodyMetal"]);
        e.bone_armor = flag(&v["boneArmor"]);
        e.shield_expert = flag(&v["shield"]);
        e.bulwark = flag(&v["bulwark"]);
        e.master = flag(&v["master"]);
        e.grandmaster = flag(&v["grand"]);
        e.mastery = flag(&v["mastery"]);
        e.hammer_mastery = flag(&v["hammer"]);
        e.warmth = flag(&v["warm"]);
        e.cloak = flag(&v["cloak"]);
        e.flesh = flag(&v["flesh"]);
        e.hold_out = flag(&v["hold"]);
        e.petrified = flag(&v["petrified"]);
        e.light = flag(&v["light"]);
        e.guarded = flag(&v["guarded"]);
        e.soul33 = flag(&v["soul33"]);
        e.soul36 = flag(&v["soul36"]);
        e.necro_rate = byte(&v["necroRate"]);
        e.rock_turns = byte(&v["rock"]);
        e.dent_turns = byte(&v["dent"]);
        e.fracture = byte(&v["fracture"][0]);
        e.fracture_turns = byte(&v["fracture"][1]);
        e.ticked = byte(&v["tick"]);
        e.used_round=byte(&v["used"]);
        e.vial_turns = [byte(&v["vials"][0]), byte(&v["vials"][1])];
        e.vial_ticked = byte(&v["vialTick"]);
        e.layers = std::array::from_fn(|i| byte(&v["layers"][i]) & 63);
        e.frost_baked =
            e.count(ICE) >= 2 && !self.is_airborne() && v["baked"].as_bool() != Some(false);
        if let Some(last) = v["lastFreeze"].as_u64() {
            e.freeze_lock = 2u64.saturating_sub((round as u64).saturating_sub(last)) as u8;
        }
        if byte(&v["frozen"][1]) > 0 {
            if flag(&v["frozen"][2]) {
                e.pending_freeze = byte(&v["frozen"][0]);
            } else {
                e.frozen = byte(&v["frozen"][0]);
                if v["baked"].as_bool() != Some(false) {
                    self.ap_max += e.frozen as i16;
                }
            }
        }
        e.weapon = ChannelWeapon::from_row(&v["weapon"]);
        for i in 0..2 {
            e.bag[i] = ChannelWeapon::from_row(&row["bagSlots"][i][14]);
        }
        let racial = match key {
            "rf_skeleton_legatus" | "ghost_knight" => (NECRO, 6, 9),
            "rf_draugr_huskarl" => (ICE, 4, 6),
            "rf_draugr_hero" => (ICE, 7, 10),
            "rr_skeleton_ash" if flag(&v["embers"]) => (FIRE, 6, 10),
            "rf_knight_anointed" | "oathbringer" | "oathkeeper" => (HOLY, 4, 6),
            _ => (0, 0, 0),
        };
        e.racial = SchoolRoll {
            col: racial.0 as u8,
            lo: racial.1,
            hi: racial.2,
            undead: 0,
        };
        self.elem = e;
        if v["baked"].as_bool() == Some(false) {
            self.apply_layer_change([0; 6]);
        }
    }

    /// Only apply deltas. All initial layers on a live actor are already
    /// reflected in the public properties (including fractional stat bases).
    pub fn apply_layer_change(&mut self, before: [u8; 6]) {
        let old = ElementState {
            layers: before,
            ..Default::default()
        };
        let frost = 8 * (self.elem.count(ICE) as i16 - old.count(ICE) as i16);
        self.add_init_base(-frost);
        let shock = 4.0 * (self.elem.count(THUNDER) as f32 - old.count(THUNDER) as f32);
        self.r1_msk_unbaked -= shock;
        self.r1_rsk_unbaked -= shock;
        let (x, y) = (old.count(NECRO), self.elem.count(NECRO));
        if x != y {
            self.brav -= 5 * (y as i16 - x as i16);
            self.dmg_tot_mult =
                (self.dmg_tot_mult / (1.0 - 0.04 * x as f32)) * (1.0 - 0.04 * y as f32);
        }
    }
}

/// Optional skill metadata parallel to SkillSlot. The packed 12-byte slot and
/// the legacy neural features retain their original layouts.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
#[repr(u8)]
pub enum ChannelRule {
    #[default]
    Physical,
    Fire,
    Ice,
    Thunder,
    Acid,
    Holy,
    Necro,
    PureThunder,
    PureHoly,
    PureNecro,
    AcidArmor,
    MagicSpear,
    FrostPeck,
    VampireBite,
    FlamingArrows,
    HolySmite,
    SoulStrike,
    FlameBite,
    AcidBite,
    FrostFist,
    MireSlam,
    Obelisk,
    SkullCrush,
    IronscarSlam,
}

impl ChannelRule {
    pub fn for_skill(id: &str, key: &str) -> Self {
        use ChannelRule::*;
        match id.strip_prefix("actives.").unwrap_or(id) {
            "pale_flamewing_breath"
            | "pale_vulture_ember"
            | "pale_mount_vulture_ember"
            | "ignite_firelance"
            | "fire_lance"
            | "fire_breath"
            | "throw_fire_bomb"
            | "sling_fire_bomb"
            | "rf_sling_fire_bomb"
            | "sb_fireball_skill"
            | "sb_flamewave_skill" => Fire,
            "sb_frostblast_skill" => Ice,
            "orc_shaman_totem_gaze"
            | "lightning_storm"
            | "lightning_strike"
            | "sb_electric_skill" => Thunder,
            "xxitem_mstaffaa_skill" => PureThunder,
            "pale_wyvern_spit" | "pale_mount_wyvern_spit" => Acid,
            "throw_acid_flask" | "sling_acid_flask" | "rf_sling_acid_flask" => AcidArmor,
            "pale_crusader_sanctify"
            | "throw_holy_water"
            | "sling_holy_water"
            | "rf_sling_holy_water"
            | "sb_holyspear_skill" => Holy,
            "sb_puri_skill" => PureHoly,
            "orc_shaman_skull_crack" | "pale_mount_bone_dragon_breath" | "fh_blood_curse" => Necro,
            "pale_ghost_touch"
            | "ghastly_touch"
            | "ph_champ_ghastly_touch"
            | "rf_ethereal_bite"
            | "nightmare"
            | "alp_nightmare" => PureNecro,
            "xxitem_arcanespearaa_skill" => MagicSpear,
            "pale_frost_peck" => FrostPeck,
            "rf_vampire_bite" if key != "vampire_low" => VampireBite,
            "rf_flaming_arrows" => FlamingArrows,
            "pale_crusader_holy_smite" => HolySmite,
            "pale_soul_strike" => SoulStrike,
            "pale_flamewing_bite" => FlameBite,
            "lindwurm_bite" | "lindwurm_gorge" => AcidBite,
            "sweep" | "unhold_sweep" | "smash"
                if matches!(key, "unhold_frost" | "unhold_frost_armored") =>
            {
                FrostFist
            }
            "bog_unhold_mire_slam" => MireSlam,
            "pale_conqueror_obelisk_cleave" => Obelisk,
            "fh_skull_crush" => SkullCrush,
            "orc_ironscar_slam" => IronscarSlam,
            _ => Physical,
        }
    }

    pub fn full(self) -> Option<(usize, u8)> {
        use ChannelRule::*;
        Some(match self {
            Fire => (FIRE, 75),
            Ice => (ICE, 35),
            Thunder => (THUNDER, 25),
            Acid => (ACID, 85),
            Holy => (HOLY, 30),
            Necro => (NECRO, 20),
            PureThunder => (THUNDER, 0),
            PureHoly => (HOLY, 0),
            PureNecro => (NECRO, 0),
            AcidArmor => (ACID, 100),
            MagicSpear => (MAGIC, 60),
            _ => return None,
        })
    }
}
