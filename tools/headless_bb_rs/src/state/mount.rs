//! Cavalry state (`actor.m.PaleMountState`) and the pure rules of `pale_sovereign/mounts.nut`.
//!
//! Tunable numbers (charge tables, ranges, saddle costs, fatigue pools) arrive with the live packet
//! (`mt`, written by `F.serializeMountJson`). Only the formulas live here.

use serde_json::Value;

pub const CHARGE_MAMMOTH: u16 = 1 << 10;
pub const CHARGE_IGNORE_SPEARWALL: u16 = 1 << 0;
pub const CHARGE_IGNORE_ZOC: u16 = 1 << 1;
pub const CHARGE_IGNORE_PUSHBACK: u16 = 1 << 2;
pub const CHARGE_FOREST: u16 = 1 << 3;
pub const CHARGE_SWAMP: u16 = 1 << 4;
pub const CHARGE_STAGGER: u16 = 1 << 5;
pub const CHARGE_BLEED: u16 = 1 << 6;
pub const CHARGE_CHILL: u16 = 1 << 7;
pub const CHARGE_STUN_ON_BLOCK: u16 = 1 << 8;
pub const CHARGE_TURN_DOWNGRADES: u16 = 1 << 9;

pub const HORSE_COMBAT: u8 = 1 << 0;
pub const HORSE_ARCHERY: u8 = 1 << 1;
pub const HORSE_TRAMPLE: u8 = 1 << 2;
pub const HORSE_WHEEL: u8 = 1 << 3;
pub const HORSE_HOOVES: u8 = 1 << 4;

const RAM_MASS_PCT: [i32; 2] = [23, 33];
const RAM_INIT_PCT: i32 = 15;
pub const RAM_TIERS: [i32; 6] = [0, 5, 10, 18, 28, 38];
const ARMOR_SHARE_CAP: f32 = 35.0;
pub const BRACE_MULT: f32 = 1.35;
pub const SPEARWALL_MULT: f32 = 1.70;
pub const DIVE_BRACE_MULT: f32 = 1.60;
pub const DIVE_SPEARWALL_MULT: f32 = 2.00;
const SLAY_MULT: f32 = 2.0;
const SLAY_DIRECT_MIN: f32 = 0.5;
pub const TRAMPLE_DAMAGE: [(i32, i32); 6] = [(0, 0), (15, 22), (18, 28), (22, 34), (28, 40), (34, 48)];
pub const WOLF_BLEED: [u8; 6] = [0, 8, 10, 13, 16, 16];
pub const STILL_JOLT: f32 = -10.0;
pub const ARCHERY_HIT: f32 = 5.0;
pub const RUNNING_SHOT_MULT: f32 = 1.20;
/// `M.pullRule` without a saddle that changes it: durability percent to hold the seat, durability it costs.
pub const PULL_THRESHOLD: i16 = 50;
pub const PULL_LOSS: i16 = 10;
pub const FAT_BITE: i16 = 10;
pub const FAT_SERPENT_BITE: i16 = 12;
pub const FAT_WEB: i16 = 15;
pub const FAT_SPECTRAL_CHARGE: i16 = 25;

/// `M.floor`: rounds down, absorbing 32-bit float error.
#[inline]
pub fn mount_floor(v: f32) -> i32 {
    (v + 0.001).floor() as i32
}

#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub enum MountFamily {
    #[default]
    Other,
    Horse,
    Wolf,
    Hyena,
    Boar,
    Camel,
    Spider,
    Hellhound,
    Serpent,
    Wyvern,
    Pegasus,
    Gryphon,
    Raptor,
    Vulture,
    GiantBat,
    Mammoth,
}

impl MountFamily {
    #[inline]
    pub const fn is_flying_family(self) -> bool {
        matches!(
            self,
            Self::Wyvern | Self::Pegasus | Self::Gryphon | Self::Raptor | Self::Vulture | Self::GiantBat
        )
    }

    #[inline]
    pub const fn default_dive_ram_pct(self) -> u8 {
        if self.is_flying_family() && !matches!(self, Self::GiantBat) { 120 } else { 100 }
    }

    #[inline]
    pub const fn default_ground_ram_pct(self) -> u8 {
        if self.is_flying_family() { 65 } else { 100 }
    }
}

/// Mounts whose own traits change a battle rule by ID.
#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub enum MountBreed {
    #[default]
    Plain,
    Nightmare,
    HellfireDestrier,
    UndeadDirewolf,
    TamedDirewolf,
    FrenziedDirewolf,
    FrenziedHellwolf,
    HellwolfKing,
    FrenziedHyena,
    FrenziedRottenHyena,
    IronmaneBoar,
    VenomfangSpider,
    SanctumWarhorse,
    Unicorn,
    CaveBat,
    RoyalPegasus,
    SanctumPegasus,
    SanctumGryphon,
    GoldenEagle,
    BoneEagle,
    BoneDragon,
    TundraMammoth,
    WarMammoth,
    UndeadMammoth,
    DreadWarMammoth,
    FrostEagle,
    HunterBat,
}

#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub enum RiderKind {
    #[default]
    Normal,
    Ghost,
    Spectral,
}

#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub enum ChargeTurn {
    #[default]
    None,
    Last,
    Any,
}

/// `Family.Charge` merged with the mount, saddle and perk modifiers that never change in battle.
#[derive(Copy, Clone, Debug, Default, PartialEq)]
pub struct ChargeRules {
    pub ram: [i16; 5],
    /// Length of the family table; 0 means the family cannot charge.
    pub ram_len: u8,
    /// Value one step past the table (nightmare); 0 means none.
    pub extra_ram: i16,
    /// `M.chargeRange`.
    pub range: u8,
    pub turn: ChargeTurn,
    pub flags: u16,
    /// Hostile zone-of-control tiles the path may cross.
    pub zones: u8,
    pub trample_min: u8,
    pub push: u8,
    pub armor_mult: f32,
    pub min_ap: i16,
    pub mount_fat: i16,
    /// `range` and `mount_fat` once the saddle has no armor left.
    pub broken_range: u8,
    pub broken_mount_fat: i16,
    pub cooldown: u8,
}

/// What a dismounted rider goes back to.
#[derive(Copy, Clone, Debug, Default, PartialEq)]
pub struct FootState {
    pub known: bool,
    /// Rider initiative while mounted minus on foot (family + saddle).
    pub initiative: i16,
    pub mv_ap: [u8; 3],
    pub mv_fat: [u8; 3],
    pub mv_by_type: [[u8; 2]; 12],
    pub level_fat: u8,
    /// Spearwall, which the saddle forbids.
    pub spearwall: bool,
    /// Crossbows light enough to reload after riding.
    pub light_crossbow: bool,
    /// Fatigue of a shot on foot, as a share of the same shot in the saddle.
    pub shot_share: f32,
}

/// Per-animal deltas that cannot be folded into a single root stat.
/// Ground charge fatigue and moving jolt arrive with their deltas already applied.
#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub struct MountTraits {
    /// Undead rider traits. These can affect an unmounted defender as well.
    pub rider: u8,
    pub still_jolt: i8,
    pub charge: i8,
    pub rider_charge: i8,
    pub breath: i8,
    pub ram: i8,
    pub straight: i8,
    pub air_ram: i8,
    pub dive: i8,
    pub dive_mass: i8,
    pub physical: i8,
    pub slash: i8,
    pub intercept: i8,
    pub wear: i8,
    pub direct: i8,
    pub pull: i8,
    pub pull_loss: i8,
}

impl MountTraits {
    pub const TIGHT_REIN: u8 = 1;
    pub const OLD_STEED: u8 = 2;
    pub const BULWARK: u8 = 4;
    pub const PHASE_RIDE: u8 = 8;

    fn from_json(v: &Value) -> Self {
        let delta = |k: &str| v.get(k).and_then(Value::as_i64).unwrap_or(0).clamp(-100, 100) as i8;
        Self {
            rider: v.get("uRide").and_then(Value::as_u64).unwrap_or(0) as u8,
            still_jolt: delta("tJolt"),
            breath: delta("tBreath"),
            charge: delta("tCharge"),
            rider_charge: delta("tRiderCharge"),
            ram: delta("tRam"),
            straight: delta("tStraight"),
            air_ram: delta("tAirRam"),
            dive: delta("tDive"),
            dive_mass: delta("tDiveMass"),
            physical: delta("tPhysical"),
            slash: delta("tSlash"),
            intercept: delta("tIntercept"),
            wear: delta("tWear"),
            direct: delta("tDirect"),
            pull: delta("tPull"),
            pull_loss: delta("tPullLoss"),
        }
    }

    #[inline]
    pub fn impact_pct(&self, turned: bool, airborne: bool, dive: bool) -> i32 {
        100 + i32::from(self.ram)
            + if turned { 0 } else { i32::from(self.straight) }
            + if airborne { i32::from(self.air_ram) } else { 0 }
            + if dive { i32::from(self.dive) } else { 0 }
    }

    #[inline]
    pub fn wear_after_split(&self, out: &mut SplitOutput, durability: i32) {
        if self.wear != 0 {
            let pct = 100 + i32::from(self.wear);
            out.saddle_share = out.saddle_share * pct / 100;
            out.saddle_block = out.saddle_block * pct / 100;
        }
        if self.direct > 0 && out.pierce > 0 {
            out.durability_loss = durability.min(out.durability_loss + (out.pierce * i32::from(self.direct) + 50) / 100);
        }
    }
}

/// One-shot intent created by a successful simulated approach only. Never
/// sourced from the next live frame, and never carries a precomputed hit.
#[derive(Copy, Clone, Debug, PartialEq)]
pub struct PendingCharge {
    pub target: u16,
    pub target_tile: i16,
    pub origin: i16,
    pub landing: i16,
    pub sequence: u32,
}

#[derive(Copy, Clone, Debug, Default, PartialEq)]
pub struct MountState {
    pub traits: MountTraits,
    pub riding: bool,
    pub family: MountFamily,
    pub breed: MountBreed,
    pub tier: u8,
    /// Unified `SizeClass` (`3, 5, 7, 9`; `0` = unset -> inferred via `effective_size_value()`).
    pub size_value: u8,
    /// Optional explicit ground ram size multiplier in percent (`80, 90, 100, 110`; `0` = unset -> formula from `effective_size_value()`).
    pub ground_ram_pct: u8,
    pub undead: bool,
    pub rider: RiderKind,
    pub light: bool,
    pub perks: u8,

    pub dur: i16,
    pub dur_max: i16,
    pub saddle: i16,
    /// `ArmorClasses[Class].MountFatPenalty`, which is also the saddle weight in the ram formula.
    pub saddle_weight: i16,
    /// Signed armor charge delta. Broken saddles retain their positive costs.
    pub saddle_charge: Option<i8>,
    pub blocks_spears: bool,
    pub ironmane_armor: bool,
    pub mammoth_gear: u8,
    pub pull_threshold: i16,
    pub pull_loss: i16,
    pub load: i16,
    /// `M.calcMountFatigueMax` of an unladen rider, and what each point of his load takes off.
    pub fat_base: i16,
    pub fat_per_load: f32,
    pub fat_floor: i16,
    /// Full action point price of the main weapon skill (`M.getSwingAP` while a swing is free).
    pub swing_ap: u8,

    pub fat: i16,
    pub fat_max: i16,
    pub fat_rec: i16,

    /// Percent of a body hit carried by the mount (`M.shareOf`).
    pub share: f32,
    pub ranged_loss: f32,
    pub skeletal_piercing: bool,
    pub fire_loss: f32,
    pub reach: i8,
    pub jolt: i8,
    pub ranged_tax_free: bool,
    pub bog_tolerance: bool,
    pub wheel_range: u8,
    pub no_daze: bool,
    pub keep_ap: bool,
    pub charge: ChargeRules,
    pub foot: FootState,

    // Battle-time state.
    pub cooldown: u8,
    /// Rounds the wheel-about bonus still covers, the current one included.
    pub wheel_rounds: u8,
    pub exposed: bool,
    pub moved: bool,
    pub refunded: u8,
    pub disengaged: bool,
    pub wheeled: bool,
    pub charged: bool,
    pub pending_charge: Option<PendingCharge>,
    pub hunt_used: bool,
    pub shot_used: bool,
    pub start_tile: i16,
    /// Where the rider's own movement last ended this turn; -1 = has not moved.
    pub own_tile: i16,
    pub bites_left: u8,
    pub free_bite: bool,
    pub free_bite_used: bool,
    pub webs_left: u8,
    pub web_max: u8,
    pub web_poison: bool,
    pub obsidian_shell: bool,
    pub giant_spider: bool,
    pub blood: [i16; 4],
    pub web_cooldown: u8,
    /// Spectral mount dissolved: own turns left until it forms again (0 = never).
    pub reform_turns: u8,
    pub temporary: bool,
    /// Last round in which the rider held back for a charge (0 = never), and how many rounds in a row before it.
    pub stage_round: u16,
    pub stage_count: u8,

    /// Reach and melee defense already inside the live stats (`racial.m.Applied*`).
    pub baked_reach: i8,
    pub baked_def: i8,
    /// `[armor, hitpoints, direct]` received multipliers of the rider's own reduction perks.
    pub perk_recv: [f32; 3],
    /// Reforged's goblin wolf rider: counts as cavalry, but has no mount state.
    pub wolfrider: bool,
    /// Blessed barding Resolve inside the live stats.
    pub baked_brav: i8,
    /// `effects.pale_necropolis_ride` of a grave knight.
    pub grave_ride: bool,
    /// `isLargeMonster` of that effect, as a target.
    pub large_monster: bool,
    pub death_ride_ready: bool,
    pub death_charge_ready: bool,

    /// Inside the presence of an enemy sanctum warhorse.
    pub holy_presence: bool,

    // Statuses left by mounts.
    pub mounted_bleed: u8,
    pub mounted_bleed_ticks: u8,
    pub mounted_bleed_round: u16,
    pub venom_turns: u8,
    pub venom_round: u16,
    pub nightmare_turns: u8,
    /// `effects.pale_unicorn_light`: melee skill −10 until the end of the turn.
    pub unicorn_turns: u8,
    pub direwolf_turns: u8,
}

impl MountState {
    pub const SIEGE_TUSKS:u8=1;
    pub const WORN_TUSKS:u8=2;
    pub const WINTER_FLEECE:u8=4;
    pub const OLD_KNEE:u8=8;
    pub const SNOW_HARNESS:u8=16;
    pub const SPIKES:u8=32;
    pub fn mammoth_trait(&self, bit:u8) -> bool {
        self.riding && self.family == MountFamily::Mammoth && self.mammoth_gear & bit != 0
            && (bit < Self::SNOW_HARNESS || self.saddle > 0)
    }

    pub fn from_json(v: &Value) -> Self {
        let n = |k: &str| v[k].as_i64().unwrap_or(0);
        let i16_of = |k: &str| n(k).clamp(i16::MIN.into(), i16::MAX.into()) as i16;
        let u8_of = |k: &str| n(k).clamp(0, 255) as u8;
        let on = |k: &str| n(k) != 0 || v[k].as_bool().unwrap_or(false);
        let mult = |k: &str| v[k].as_f64().unwrap_or(1.0) as f32;
        let mut charge = ChargeRules::default();
        if let Some(table) = v["ram"].as_array() {
            charge.ram_len = table.len().min(5) as u8;
            for (slot, value) in charge.ram.iter_mut().zip(table) {
                *slot = value.as_i64().unwrap_or(0) as i16;
            }
            charge.extra_ram = i16_of("ramX");
            charge.range = u8_of("cR");
            charge.turn = match n("cT") { 1 => ChargeTurn::Last, 2 => ChargeTurn::Any, _ => ChargeTurn::None };
            charge.flags = n("cF") as u16;
            charge.zones = u8_of("cZ");
            charge.trample_min = u8_of("cTr");
            charge.push = u8_of("cP");
            charge.armor_mult = mult("cA");
            charge.min_ap = i16_of("cAp");
            charge.mount_fat = i16_of("cMf");
            charge.broken_range = v["cRb"].as_u64().map_or(charge.range, |r| r.min(255) as u8);
            charge.broken_mount_fat = v["cMfb"].as_i64().map_or(charge.mount_fat, |f| f as i16);
            charge.cooldown = u8_of("cCd");
        }
        if v["fam"].as_str() == Some("mammoth") {
            if charge.ram_len == 0 {
                charge.ram = [0,0,10,18,26];
                charge.ram_len = 5;
                charge.range = 3;
                charge.broken_range = 3;
                charge.mount_fat = (28 + i16_of("tCharge")).max(0);
                charge.broken_mount_fat = charge.mount_fat;
                charge.min_ap = 5;
                charge.armor_mult = 1.4;
                charge.cooldown = if u8_of("pk") & HORSE_COMBAT != 0 {2} else {3};
                charge.push = 3;
            }
            charge.flags |= CHARGE_MAMMOTH | CHARGE_IGNORE_PUSHBACK;
        }
        let mut foot = FootState::default();
        if let Some(cost) = v["ftMv"].as_array().filter(|c| c.len() >= 6) {
            let at = |i: usize| cost[i].as_u64().unwrap_or(0).min(40) as u8;
            foot.known = true;
            foot.mv_ap = [at(0).max(1), at(2).max(1), at(4).max(1)];
            foot.mv_fat = [at(1), at(3), at(5)];
            foot.level_fat = v["ftLv"].as_u64().unwrap_or(4).min(20) as u8;
            if let Some(rows) = v["ftTy"].as_array() {
                for (dst, pair) in foot.mv_by_type.iter_mut().zip(rows.chunks_exact(2)) {
                    *dst = [pair[0].as_u64().unwrap_or(0).min(40) as u8, pair[1].as_u64().unwrap_or(0).min(40) as u8];
                }
            }
        }
        foot.initiative = i16_of("ini");
        foot.light_crossbow = on("lxb");
        foot.shot_share = v["shR"].as_f64().unwrap_or(0.8).clamp(0.5, 1.0) as f32;
        Self {
            riding: on("on"),
            traits: MountTraits::from_json(v),
            family: match v["fam"].as_str().unwrap_or("") {
                "horse" => MountFamily::Horse,
                "wolf" => MountFamily::Wolf,
                "hyena" => MountFamily::Hyena,
                "boar" => MountFamily::Boar,
                "mammoth" => MountFamily::Mammoth,
                "camel" => MountFamily::Camel,
                "spider" => MountFamily::Spider,
                "hellhound" => MountFamily::Hellhound,
                "serpent" => MountFamily::Serpent,
                "wyvern" => MountFamily::Wyvern,
                "pegasus" => MountFamily::Pegasus,
                "gryphon" => MountFamily::Gryphon,
                "raptor" | "eagle" => MountFamily::Raptor,
                "vulture" => MountFamily::Vulture,
                "bat" | "giant_bat" => MountFamily::GiantBat,
                _ => MountFamily::Other,
            },
            breed: match v["id"].as_str().unwrap_or("") {
                "nightmare" => MountBreed::Nightmare,
                "hellfire_destrier" => MountBreed::HellfireDestrier,
                "undead_direwolf" => MountBreed::UndeadDirewolf,
                "tamed_direwolf" => MountBreed::TamedDirewolf,
                "frenzied_direwolf" => MountBreed::FrenziedDirewolf,
                "frenzied_hellwolf" => MountBreed::FrenziedHellwolf,
                "hellwolf_king" => MountBreed::HellwolfKing,
                "frenzied_hyena" => MountBreed::FrenziedHyena,
                "frenzied_rotten_hyena" => MountBreed::FrenziedRottenHyena,
                "ironmane_boar" | "ironmane_rotten_boar" => MountBreed::IronmaneBoar,
                "venomfang_spider" => MountBreed::VenomfangSpider,
                "sanctum_warhorse" => MountBreed::SanctumWarhorse,
                "unicorn" => MountBreed::Unicorn,
                "cave_bat" => MountBreed::CaveBat,
                "sky_hunter_bat" => MountBreed::HunterBat,
                "royal_pegasus" | "bone_pegasus" => MountBreed::RoyalPegasus,
                "sanctum_pegasus" => MountBreed::SanctumPegasus,
                "sanctum_gryphon" => MountBreed::SanctumGryphon,
                "golden_eagle" => MountBreed::GoldenEagle,
                "bone_eagle" => MountBreed::BoneEagle,
                "frost_eagle_mount" => MountBreed::FrostEagle,
                "bone_dragon" => MountBreed::BoneDragon,
                "tundra_mammoth" => MountBreed::TundraMammoth,
                "war_mammoth" => MountBreed::WarMammoth,
                "undead_mammoth" => MountBreed::UndeadMammoth,
                "dread_war_mammoth" => MountBreed::DreadWarMammoth,
                _ => MountBreed::Plain,
            },
            tier: if v["id"].as_str() == Some("bone_dragon") && v.get("tier").is_none() {
                5
            } else {
                n("tier").clamp(1, 5) as u8
            },
            size_value: if let Some(sz) = v.get("sz").and_then(Value::as_i64).filter(|&s| s > 0) {
                sz.clamp(1, 20) as u8
            } else if v["id"].as_str() == Some("bone_dragon") {
                11
            } else if v["id"].as_str() == Some("wyvern_young") {
                7
            } else {
                0
            },
            ground_ram_pct: v
                .get("grm")
                .and_then(Value::as_f64)
                .filter(|&g| g > 0.0 && g.is_finite())
                .map_or(0, |g| {
                    let pct = if g > 3.0 { g.round() } else { (g * 100.0).round() };
                    pct.clamp(25.0, 200.0) as u8
                }),
            undead: on("und"),
            rider: match n("rk") { 1 => RiderKind::Ghost, 2 => RiderKind::Spectral, _ => RiderKind::Normal },
            light: on("lt"),
            perks: u8_of("pk"),
            dur: i16_of("dur"),
            dur_max: i16_of("durM").max(1),
            saddle: i16_of("sad"),
            saddle_weight: i16_of("sadW"),
            saddle_charge: v["sdCharge"].as_i64().map(|x|x.clamp(-100,100) as i8),
            blocks_spears: on("blk"),
            ironmane_armor: on("imA"),
            mammoth_gear: u8_of("mmG"),
            pull_threshold: v["pT"].as_i64().map_or(PULL_THRESHOLD, |t| t as i16),
            pull_loss: v["pL"].as_i64().map_or(PULL_LOSS, |l| l as i16),
            load: i16_of("load"),
            fat_base: v["fatB"][0].as_i64().unwrap_or(0) as i16,
            fat_per_load: v["fatB"][1].as_f64().unwrap_or(0.0) as f32,
            fat_floor: v["fatB"][2].as_i64().unwrap_or(0) as i16,
            swing_ap: v["swA"].as_u64().map_or(4, |ap| ap.min(9) as u8),
            fat: i16_of("fat"),
            fat_max: i16_of("fatM"),
            fat_rec: i16_of("fatR"),
            share: if let Some(sh) = v.get("sh").and_then(Value::as_f64) {
                sh as f32
            } else if v["id"].as_str() == Some("bone_dragon") {
                match n("rk") {
                    1 => 20.0,
                    2 => 30.0,
                    _ => 40.0,
                }
            } else {
                0.0
            },
            ranged_loss: mult("rL"),
            skeletal_piercing: on("skP"),
            fire_loss: mult("fL"),
            reach: n("rch").clamp(0, 20) as i8,
            jolt: n("jolt").clamp(-100, 0) as i8,
            ranged_tax_free: on("rtf"),
            bog_tolerance: on("bog"),
            wheel_range: u8_of("wR"),
            no_daze: on("noD"),
            keep_ap: on("kAp"),
            charge,
            foot,
            cooldown: u8_of("cd"),
            wheel_rounds: u8_of("wh"),
            exposed: on("exp"),
            moved: on("mov"),
            refunded: u8_of("ref"),
            disengaged: on("dis"),
            wheeled: on("whl"),
            charged: on("chg"),
            pending_charge: None,
            hunt_used: on("hnt"),
            shot_used: on("sht"),
            start_tile: v["st"].as_i64().unwrap_or(-1) as i16,
            own_tile: v["ot"].as_i64().unwrap_or(-1) as i16,
            bites_left: u8_of("bit"),
            free_bite: on("fb"),
            free_bite_used: on("fbU"),
            webs_left: u8_of("web"),
            web_max: v["webMax"].as_u64().map(|n| n.min(3) as u8)
                .unwrap_or(if u8_of("tier") >= 2 { 2 } else { 1 }),
            web_poison: on("webPoison") || v["id"] == "venomfang_spider",
            obsidian_shell: on("shell"),
            giant_spider: matches!(v["id"].as_str(), Some("giant_spider" | "undead_giant_spider")),
            blood: std::array::from_fn(|i| v["mountBlood"][i].as_i64().unwrap_or(0).clamp(0, 5) as i16),
            web_cooldown: u8_of("webC"),
            reform_turns: u8_of("rfT"),
            temporary: on("tmp"),
            stage_round: 0,
            stage_count: 0,
            baked_reach: n("bR").clamp(0, 20) as i8,
            baked_def: n("bD").clamp(-100, 100) as i8,
            perk_recv: [mult("pA"), mult("pH"), mult("pD")],
            wolfrider: on("wlf"),
            baked_brav: if on("bls") { 10 } else { 0 },
            grave_ride: on("nec"),
            large_monster: on("big"),
            death_ride_ready: on("dR"),
            death_charge_ready: on("dC"),
            holy_presence: on("hol"),
            mounted_bleed: u8_of("bl"),
            mounted_bleed_ticks: u8_of("blT"),
            mounted_bleed_round: u8_of("blR").into(),
            venom_turns: u8_of("vn"),
            venom_round: u8_of("vnR").into(),
            nightmare_turns: u8_of("nm"),
            unicorn_turns: u8_of("uni"),
            direwolf_turns: u8_of("dw"),
        }
    }

    #[inline]
    pub fn has_perk(&self, perk: u8) -> bool {
        self.perks & perk != 0
    }

    /// Unified `SizeClass` across all 14 mount families (37 ground + 26 flying; Spec Addendum 2):
    /// - `3`: `spider`
    /// - `5`: `giant_bat`, `wolf` (except `hellwolf_king`!), `hyena`, `hellhound`, `vulture`
    /// - `7`: `horse`, `camel`, `boar`, `serpent`, `hellwolf_king`, `pegasus`, `raptor`, `wyvern_young` (and unset `Other`)
    /// - `9`: adult `wyvern`, `gryphon`
    #[inline]
    pub const fn effective_size_value(&self) -> u8 {
        if self.size_value > 0 {
            return self.size_value;
        }
        match self.family {
            MountFamily::Spider => 3,
            MountFamily::Wolf => match self.breed {
                MountBreed::HellwolfKing => 7,
                _ => 5,
            },
            MountFamily::Hyena | MountFamily::Hellhound | MountFamily::Vulture | MountFamily::GiantBat => 5,
            MountFamily::Horse
            | MountFamily::Camel
            | MountFamily::Boar
            | MountFamily::Serpent
            | MountFamily::Pegasus
            | MountFamily::Raptor
            | MountFamily::Other => 7,
            MountFamily::Wyvern => match self.breed {
                MountBreed::BoneDragon => 11,
                _ => 9,
            },
            MountFamily::Gryphon => 9,
            MountFamily::Mammoth => if self.tier >= 4 {11} else {9},
        }
    }

    /// Moved by something other than its own steps (`M.onMoved`). `escaped`: the rider left contact on purpose.
    pub fn displaced(&mut self, tile: i16, escaped: bool) {
        if self.own_tile < 0 {
            self.start_tile = tile;
        }
        self.disengaged |= escaped;
    }

    /// `M.isCavalry`.
    #[inline]
    pub fn is_cavalry(&self) -> bool {
        self.riding || self.wolfrider
    }

    /// `M.hasPhysicalMount`: a solid mount that is still standing.
    #[inline]
    pub fn is_solid(&self) -> bool {
        self.riding && self.dur > 0 && self.rider != RiderKind::Spectral
    }

    #[inline]
    pub fn fat_left(&self) -> i16 {
        (self.fat_max - self.fat).max(0)
    }

    pub fn add_fat(&mut self, amount: i16) {
        self.fat = (self.fat + amount).clamp(0, self.fat_max);
    }

    /// `M.refreshMountFatigue` once the rider's equipment weighs more or less than before.
    pub fn carry(&mut self, weight: i16) {
        self.load = (self.load + weight).max(0);
        if self.fat_base > 0 {
            let burden = mount_floor(f32::from(self.load) * self.fat_per_load) as i16;
            self.fat_max = (self.fat_base - burden).max(self.fat_floor);
            self.fat = self.fat.min(self.fat_max);
        }
    }

    /// `(AP, mount fatigue)` of `actives.pale_wheel_about`.
    #[inline]
    pub fn wheel_cost(&self) -> (i16, i16) {
        if self.light { (3, 18) } else { (4, 22) }
    }

    pub fn can_wheel(&self) -> bool {
        self.riding && self.has_perk(HORSE_WHEEL) && !self.charged && !self.wheeled && !self.disengaged
            && self.fat_left() >= self.wheel_cost().1
    }

    /// Hit modifier of a shot from the saddle, `onAnySkillUsed` included.
    pub fn shot_modifiers(&self) -> [f32; 2] {
        self.shot_modifiers_for_layer(false)
    }

    /// Hit modifier of a shot from the saddle, accounting for Raptor's airborne-only `-15` moving jolt (`-20` grounded).
    pub fn shot_modifiers_for_layer(&self, airborne: bool) -> [f32; 2] {
        let move_jolt = if self.family == MountFamily::Raptor {
            if airborne {
                -15.0 + f32::from(self.traits.still_jolt)
            } else {
                // Grounded Raptor loses airborne `-15` stabilization and reverts to standard `-20` (unless `HORSE_ARCHERY` / better).
                if self.jolt == -15 || self.jolt == 0 { -20.0 } else { f32::from(self.jolt) }
            }
        } else {
            f32::from(self.jolt)
        };
        [
            if self.moved { move_jolt } else { STILL_JOLT + f32::from(self.traits.still_jolt) },
            if self.has_perk(HORSE_ARCHERY) { ARCHERY_HIT } else { 0.0 },
        ]
    }

    pub fn start_turn(&mut self, tile: i16) {
        self.start_turn_for_layer(tile, false);
    }

    pub fn start_turn_for_layer(&mut self, tile: i16, airborne: bool) {
        self.moved = false;
        self.refunded = 0;
        self.disengaged = false;
        self.wheeled = false;
        self.charged = false;
        self.pending_charge = None;
        self.hunt_used = false;
        self.shot_used = false;
        self.exposed = false;
        self.start_tile = tile;
        self.own_tile = -1;
        self.free_bite = false;
        self.bites_left = match self.family {
            MountFamily::Wolf if self.breed == MountBreed::FrenziedDirewolf => 2,
            MountFamily::Wolf | MountFamily::Serpent => 1,
            _ => 0,
        };
        if self.riding && !airborne {
            self.fat = (self.fat - self.fat_rec).max(0);
        }
    }

    /// Rounds in a row the rider has been waiting for a charge (`state.AIStage`).
    pub fn idle_rounds(&self, round: u16) -> u8 {
        if self.stage_round > 0 && self.stage_round + 1 >= round { self.stage_count } else { 0 }
    }

    pub fn note_idle(&mut self, round: u16) {
        if self.stage_round != round {
            self.stage_count = if self.stage_round > 0 && self.stage_round + 1 == round { self.stage_count.saturating_add(1) } else { 0 };
            self.stage_round = round;
        }
    }

    pub fn start_round(&mut self) {
        self.cooldown = self.cooldown.saturating_sub(1);
        self.wheel_rounds = self.wheel_rounds.saturating_sub(1);
        self.web_cooldown = self.web_cooldown.saturating_sub(1);
        self.free_bite_used = false;
    }

    /// `M.getActiveArmor` ran out: saddles that waived a penalty while whole no longer do.
    pub fn saddle_broke(&mut self) {
        self.charge.range = self.charge.broken_range;
        self.charge.mount_fat = self.charge.broken_mount_fat;
        self.pull_threshold = (PULL_THRESHOLD + i16::from(self.traits.pull)).max(0);
        self.pull_loss = (PULL_LOSS + i16::from(self.traits.pull_loss)).max(0);
    }

    /// `M.bog`: riding reach and melee defense with `enemies` adjacent.
    pub fn bog(&self, enemies: i32) -> (i32, i32) {
        bog(i32::from(self.reach), enemies, self.bog_tolerance, self.has_perk(HORSE_COMBAT))
    }
}

/// `M.bog`, returning `(reach, melee defense)`.
pub fn bog(reach: i32, enemies: i32, tolerant: bool, mounted_combat: bool) -> (i32, i32) {
    let count = if tolerant && enemies == 2 { 1 } else { enemies };
    let penalty = if count <= 1 { 0 } else { 5 * (count - 1) };
    let defense = match (penalty, mounted_combat) {
        (0, true) => 3,
        (0, false) => 0,
        (_, true) => -((penalty + 1) / 2),
        (_, false) => -penalty,
    };
    let reach = match count {
        ..=1 => reach,
        2 => reach / 2,
        _ => 0,
    };
    (reach, defense)
}

/// `M.antiCavalryMult` for a melee attack on a rider.
#[inline]
pub fn anti_cavalry_mult(spear_or_polearm: bool, piercing: bool, long: bool) -> f32 {
    if spear_or_polearm {
        if piercing { 1.5 } else { 1.25 }
    } else if long {
        1.25
    } else {
        1.0
    }
}

#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub enum HitKind {
    #[default]
    Normal,
    Brace,
    Spearwall,
    DiveBrace,
    DiveSpearwall,
    Slay,
}

#[derive(Copy, Clone, Debug, Default)]
pub struct SplitInput {
    /// Rider's hitpoint loss and armor wear of this hit.
    pub hp: i32,
    pub wear: i32,
    /// The same without the rider's damage-reduction perks.
    pub raw_hp: i32,
    pub raw_wear: i32,
    pub share: f32,
    pub durability: i32,
    pub saddle: i32,
    pub direct: f32,
    pub kind: HitKind,
    pub loss_mult: f32,
    /// Airborne Wingspan Exposure pre-loss mount damage floor (`0` when grounded or non-ranged).
    pub wing_floor: i32,
}

#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub struct SplitOutput {
    pub rider_hp: i32,
    pub rider_wear: i32,
    pub share: i32,
    pub saddle_share: i32,
    pub saddle_block: i32,
    pub mount_damage: i32,
    pub pierce: i32,
    pub durability_loss: i32,
}

/// `M.split`: divides a body hit between rider, saddle and mount.
pub fn split(hit: &SplitInput) -> SplitOutput {
    let mut out = SplitOutput { rider_hp: hit.hp, rider_wear: hit.wear, ..SplitOutput::default() };
    if hit.raw_hp <= 0 && hit.raw_wear <= 0 && hit.wing_floor <= 0 {
        return out;
    }
    out.share = hit.durability.min(mount_floor(hit.hp as f32 * hit.share * 0.01));
    out.rider_hp = hit.hp - out.share;
    if hit.kind == HitKind::Slay {
        out.rider_hp = mount_floor(out.rider_hp as f32 * 0.5);
    }
    if hit.saddle > 0 && hit.raw_wear > 0 {
        let share = hit.share.min(ARMOR_SHARE_CAP);
        out.rider_wear = hit.wear - hit.saddle.min(mount_floor(hit.wear as f32 * share * 0.01));
        out.saddle_share = hit.saddle.min(mount_floor(hit.raw_wear as f32 * share * 0.01));
    }
    let mult = match hit.kind {
        HitKind::Slay => SLAY_MULT,
        HitKind::DiveSpearwall => DIVE_SPEARWALL_MULT,
        HitKind::Spearwall => SPEARWALL_MULT,
        HitKind::DiveBrace => DIVE_BRACE_MULT,
        HitKind::Brace => BRACE_MULT,
        HitKind::Normal => 1.0,
    };
    if hit.wing_floor > 0 {
        let carried = hit.durability.min(hit.wing_floor);
        out.mount_damage = mount_floor(carried as f32 * mult * hit.loss_mult);
    } else {
        let carried = hit.durability.min(mount_floor(hit.raw_hp as f32 * hit.share * 0.01));
        out.mount_damage = mount_floor(carried as f32 * mult * hit.loss_mult);
    }
    let mut direct = hit.direct.clamp(0.0, 1.0);
    if hit.kind == HitKind::Slay {
        direct = direct.max(SLAY_DIRECT_MIN);
    }
    if out.mount_damage > 0 && direct > 0.0 {
        out.pierce = out.mount_damage.min(mount_floor(out.mount_damage as f32 * direct).max(1));
    }
    out.saddle_block = (hit.saddle - out.saddle_share).min(out.mount_damage - out.pierce);
    out.durability_loss = hit.durability.min(out.mount_damage - out.saddle_block);
    out
}

#[derive(Copy, Clone, Debug, Default)]
pub struct RamInput {
    pub mass: i16,
    pub target_mass: i16,
    pub stance: bool,
    pub stance_pct: i32,
    pub rider_bonus: i8,
    pub resist_impact: bool,
    pub beast_size: u8,
    /// A spectral charge: no body behind the impact.
    pub spectral: bool,
    pub distance: i32,
    pub turned: bool,
    pub startled: bool,
    pub wheel_bonus: bool,
    pub braced: bool,
    /// Rider initiative after paying the charge fatigue.
    pub initiative: i32,
    /// Mount fatigue before the charge.
    pub mount_fat: i32,
    pub pincer: u8,
}

#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub struct RamOutput {
    pub braced_total: i32,
    pub base_impact: i32,
    pub mass_mod_pct: i32,
    pub after_mass: i32,
    pub distance: i32,
    pub tier: i32,
    pub weight: i32,
    pub speed: i32,
    pub total: i32,
}

pub fn mass_collision_mod(atk: i16, def: i16, stance: bool, pincer: u8) -> i32 {
    if def <= 0 { return 0; }
    let effective = if stance { i32::from(def) * 135 / 100 } else { i32::from(def) };
    let atk = i32::from(atk.max(0));
    let pct = 100 * atk / (atk + effective) - 100;
    match pincer {
        1 => pct / 2,
        2 => 0,
        _ => pct,
    }
}

/// `M.ram`: impact damage of a charge.
pub fn ram(m: &MountState, charge: &RamInput) -> RamOutput {
    let mut out = RamOutput::default();
    let rules = &m.charge;
    if rules.ram_len == 0 {
        return out;
    }
    let len = i32::from(rules.ram_len);
    let last = len - 1 + i32::from(rules.extra_ram != 0);
    let mut step = (charge.distance + i32::from(charge.wheel_bonus)).min(last);
    if charge.turned && rules.flags & CHARGE_TURN_DOWNGRADES != 0 {
        step -= 1;
    }
    if step >= 2 {
        out.distance = i32::from(if step < len { rules.ram[step as usize] } else { rules.extra_ram });
    }
    if charge.startled && matches!(m.family, MountFamily::Horse | MountFamily::Pegasus) {
        out.distance /= 2;
    }
    out.tier = RAM_TIERS[usize::from(m.tier).min(5)];
    let range = i32::from(rules.range).max(1);
    let run = charge.distance.min(range);
    if charge.beast_size > 0 {
        out.tier = (i32::from(charge.beast_size) * 2).max(4);
    }
    if !charge.spectral {
        let pct = RAM_MASS_PCT[usize::from(m.has_perk(HORSE_HOOVES))];
        out.weight = i32::from(charge.mass) * pct * run / (100 * range);
    }
    out.speed = (charge.initiative - charge.mount_fat).max(0) * RAM_INIT_PCT * run / (100 * range);
    if charge.braced {
        out.distance = 0;
        out.tier = 0;
        out.speed = 0;
        out.weight /= 2;
    }
    let pincer = if charge.braced || charge.spectral { 0 } else { charge.pincer.min(2) };
    let stance = if charge.stance_pct <= 0 || charge.spectral { 100 } else { charge.stance_pct };
    out.base_impact = (out.distance + out.tier + out.weight + out.speed) * stance / 100;
    if !charge.spectral {
        out.mass_mod_pct = mass_collision_mod(charge.mass, charge.target_mass, charge.stance, pincer);
    }
    if out.base_impact > 0 {
        out.after_mass = (out.base_impact * (100 + out.mass_mod_pct) / 100).max(1);
    }
    let rider_impact = |amount: i32| {
        let boosted = if charge.rider_bonus != 0 { amount * (100 + i32::from(charge.rider_bonus)) / 100 } else { amount };
        if charge.resist_impact { boosted * 90 / 100 } else { boosted }
    };
    out.after_mass = rider_impact(out.after_mass);
    out.total = out.after_mass * (4 + i32::from(pincer)) / 4;
    if charge.braced {
        out.braced_total = out.total;
    } else if !charge.spectral {
        let residual = out.weight / 2 * stance / 100;
        if residual > 0 {
            let pct = mass_collision_mod(charge.mass, charge.target_mass, charge.stance, 0);
            out.braced_total = rider_impact((residual * (100 + pct) / 100).max(1));
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn published_mass_matrix() {
        let defenders = [26, 40, 60, 88, 106, 106, 105, 120, 125, 170, 180, 280];
        for (atk, base, expected) in [
            (43, 38, [23, 19, 15, 12, 10, 8, 11, 9, 9, 7, 7, 4]),
            (97, 58, [45, 40, 35, 30, 27, 23, 27, 25, 24, 20, 20, 14]),
            (74, 53, [39, 33, 29, 23, 21, 18, 21, 20, 19, 15, 15, 10]),
            (101, 75, [59, 53, 46, 39, 36, 30, 36, 33, 33, 27, 26, 19]),
            (126, 64, [52, 48, 42, 37, 34, 29, 34, 32, 32, 26, 26, 19]),
            (152, 76, [64, 60, 53, 47, 44, 38, 44, 41, 41, 35, 34, 26]),
            (152, 92, [78, 72, 65, 57, 53, 46, 54, 50, 49, 43, 41, 32]),
            (222, 130, [115, 109, 101, 92, 87, 78, 87, 83, 81, 72, 71, 57]),
            (280, 158, [143, 137, 129, 120, 113, 104, 113, 110, 109, 97, 94, 79]),
            (72, 56, [40, 35, 30, 25, 22, 18, 22, 20, 20, 16, 15, 11]),
            (125, 106, [86, 79, 71, 61, 57, 48, 57, 54, 53, 44, 42, 31]),
        ] {
            for (j, def) in defenders.into_iter().enumerate() {
                let pct = mass_collision_mod(atk, def, j == 5, 0);
                assert_eq!(base * (100 + pct) / 100, expected[j], "mass={atk}, defender={j}");
            }
        }
    }

    #[test]
    fn collision_integer_order_and_exemptions() {
        let mut m = MountState { tier: 3, ..Default::default() };
        m.charge.ram = [0, 0, 6, 12, 18];
        m.charge.ram_len = 5;
        m.charge.range = 4;
        let mut input = RamInput {
            mass: 152, target_mass: 106, stance: true, distance: 4, initiative: 40, ..Default::default()
        };
        let hit = ram(&m, &input);
        assert_eq!((hit.weight, hit.base_impact, hit.mass_mod_pct, hit.total), (34,76,-49,38));
        input.pincer = 1;
        assert_eq!(ram(&m, &input).total, 71);
        input.pincer = 2;
        assert_eq!(ram(&m, &input).total, 114);
        assert_eq!(ram(&m, &input).braced_total, 8);
        input.braced = true;
        assert_eq!(ram(&m, &input).total, 8);
        input.braced = false;
        input.pincer = 0;
        m.perks |= HORSE_HOOVES;
        assert_eq!(ram(&m, &input).total, 46);
        input.spectral = true;
        let ghost = ram(&m, &input);
        assert_eq!((ghost.weight,ghost.mass_mod_pct,ghost.distance + ghost.tier),(0,0,36));
        for (atk, def, wall, pincer, pct) in [
            (43, 280, false, 0, -87), (152, 40, false, 2, 0), (152, 106, false, 0, -42),
            (152, 88, true, 0, -44), (152, 106, true, 1, -24), (152, 106, true, 2, 0),
            (152, 40, false, 0, -21), (100, 41, false, 0, -30), (100, 41, false, 1, -15),
            (170, 170, false, 0, -50), (100, 0, true, 0, 0), (100, 40, false, 0, -29),
        ] {
            assert_eq!(mass_collision_mod(atk, def, wall, pincer), pct);
        }
    }

    fn hit(hp: i32, wear: i32, share: f32) -> SplitInput {
        SplitInput {
            hp, wear, raw_hp: hp, raw_wear: wear, share, durability: 50, saddle: 0, direct: 0.3,
            kind: HitKind::Normal, loss_mult: 1.0, wing_floor: 0,
        }
    }

    #[test]
    fn split_shares_the_hit_and_keeps_float_error_out() {
        let out = split(&hit(40, 0, 35.0));
        assert_eq!((out.rider_hp, out.share, out.durability_loss), (26, 14, 14));
        let out = split(&SplitInput { kind: HitKind::Slay, saddle: 40, ..hit(40, 20, 35.0) });
        // Slay: rider half, mount double, at least half of it through the saddle.
        assert_eq!((out.rider_hp, out.mount_damage, out.pierce), (13, 28, 14));
        assert_eq!((out.saddle_share, out.rider_wear, out.saddle_block, out.durability_loss), (7, 13, 14, 14));
        let sw = split(&SplitInput { kind: HitKind::Spearwall, ..hit(40, 0, 35.0) });
        assert_eq!(sw.mount_damage, 23); // floor(14 * 1.70) = 23
    }

    #[test]
    fn bog_matches_the_adjacent_enemy_table() {
        assert_eq!(bog(2, 1, false, false), (2, 0));
        assert_eq!(bog(2, 2, false, false), (1, -5));
        assert_eq!(bog(2, 2, true, true), (2, 3));
        assert_eq!(bog(2, 4, false, true), (0, -8));
        assert_eq!(bog(1, 2, false, false), (0, -5));
    }
}
