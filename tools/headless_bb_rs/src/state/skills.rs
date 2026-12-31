//! Wire skill identifiers, compact slot layouts and skill-name mappings.

use super::flags::*;

pub const SSID_NONE: u8 = 0;
pub const SSID_PRIMARY_MELEE: u8 = 1;
pub const SSID_PRIMARY_RANGED: u8 = 2;
pub const SSID_AIMED_SHOT: u8 = 3;
pub const SSID_RELOAD: u8 = 4;
pub const SSID_SHIELDWALL: u8 = 5;
pub const SSID_SPEARWALL: u8 = 6;
pub const SSID_RIPOSTE: u8 = 7;
pub const SSID_INDOMITABLE: u8 = 8;
pub const SSID_ADRENALINE: u8 = 9;
pub const SSID_RECOVER: u8 = 10;
pub const SSID_ROTATION: u8 = 11;
pub const SSID_FOOTWORK: u8 = 12;
pub const SSID_RALLY: u8 = 13;
pub const SSID_STUN: u8 = 14;
pub const SSID_DISARM: u8 = 15;
pub const SSID_THROW_NET: u8 = 16;
pub const SSID_THROW_DIRT: u8 = 17;
pub const SSID_KNOCK_BACK: u8 = 18;
pub const SSID_SPLIT_SHIELD: u8 = 19;
pub const SSID_HOOK: u8 = 20;
pub const SSID_DECAPITATE: u8 = 21;
pub const SSID_PUNCTURE: u8 = 22;
pub const SSID_AOE_SWEEP: u8 = 23;
pub const SSID_AOE_SPLIT: u8 = 24;
pub const SSID_CHARGE: u8 = 25;
pub const SSID_LINE_BREAKER: u8 = 26;
pub const SSID_WARCRY: u8 = 27;
pub const SSID_FIRE_HANDGONNE: u8 = 28;
pub const SSID_RELOAD_HANDGONNE: u8 = 29;
pub const SSID_FIRE_MORTAR: u8 = 30;
pub const SSID_LOAD_MORTAR: u8 = 31;
pub const SSID_HORRIFIC_SCREAM: u8 = 32;
pub const SSID_RAISE_UNDEAD: u8 = 34;
pub const SSID_POSSESS_UNDEAD: u8 = 35;
pub const SSID_HORROR: u8 = 36;
pub const SSID_MIASMA: u8 = 37;
pub const SSID_FLING_BACK: u8 = 38;
pub const SSID_WEB: u8 = 39;
pub const SSID_SHAMAN_ROOT: u8 = 40;
pub const SSID_INSECTS: u8 = 41;
pub const SSID_GOBLIN_WHIP: u8 = 42;
pub const SSID_PASSING_STEP: u8 = 43;
pub const SSID_COVER_ALLY: u8 = 44;
pub const SSID_HOLD_STEADY: u8 = 45;
pub const SSID_TAKE_AIM: u8 = 46;
pub const SSID_BREAK_FREE: u8 = 47;
pub const SSID_PALE_SPECIAL: u8 = 48;
pub const SSID_REPEL: u8 = 49;
pub const SSID_PUMMEL: u8 = 50;
pub const SSID_SHIELD_BASH: u8 = 51;
pub const SSID_CORPSE_EXPLOSION: u8 = 52;
pub const SSID_CURSE_AGES: u8 = 53;
pub const SSID_NECRO_INFUSION: u8 = 54;
pub const SSID_PALE_SUMMON: u8 = 55;
pub const SSID_ARROW_KNEE: u8 = 56;
pub const SSID_SWORDMASTER_CHARGE: u8 = 57;
pub const SSID_SECONDARY_ATTACK: u8 = 58;
pub const SSID_SPLIT_MAN: u8 = 59;
pub const SSID_HOOK_SHIELD: u8 = 60;
pub const SSID_SM_TACKLE: u8 = 61;
pub const SSID_SM_STANCE_HS: u8 = 62;
pub const SSID_RF_COMMAND: u8 = 63;
pub const SSID_RF_BLITZKRIEG: u8 = 64;
pub const SSID_BETWEEN_EYES: u8 = 65;
pub const SSID_BREAK_ALLY_FREE: u8 = 66;
pub const SSID_BOMB_FIRE: u8 = 67;
pub const SSID_UNLEASH_PET: u8 = 68;
pub const SSID_HEX: u8 = 69;
pub const SSID_CHARM: u8 = 70;
pub const SSID_GRUESOME_FEAST: u8 = 71;
pub const SSID_SWALLOW_WHOLE: u8 = 72;
pub const SSID_SERPENT_HOOK: u8 = 73;
pub const SSID_GROW_SHIELD: u8 = 74;
pub const SSID_TAIL_SLAM: u8 = 75;
// Dedicated per-subskill SSIDs (prevents push_skill_slot overwriting AP/Fat/range/usability across shared categories)
pub const SSID_RF_ENCOURAGE: u8 = 76;
pub const SSID_BGP_DISCERNING: u8 = 77;
pub const SSID_BGP_SEAL_VANGUARD: u8 = 78;
pub const SSID_BGP_SEAL_CENTER: u8 = 79;
pub const SSID_BGP_SEAL_SHADOW: u8 = 80;
pub const SSID_RF_ONSLAUGHT: u8 = 81;
pub const SSID_BGP_HUNTING_HOUR: u8 = 82;
pub const SSID_VOICE_DAVKUL: u8 = 83;
pub const SSID_SM_STANCE_RG: u8 = 84;
pub const SSID_SM_STANCE_MH: u8 = 85;
pub const SSID_CHEAP_TRICK: u8 = 86;
pub const SSID_RF_SPRINT: u8 = 87;
pub const SSID_TAUNT: u8 = 88;
pub const SSID_FALCON: u8 = 89;
pub const SSID_MUSHROOMS: u8 = 90;
pub const SSID_ANTIDOTE: u8 = 91;
pub const SSID_ADJUST_ARMOR: u8 = 92;
pub const SSID_WAKE_ALLY: u8 = 93;
pub const SSID_BANDAGE_ALLY: u8 = 94;
pub const SSID_ADJUST_ARMOR_ALLY: u8 = 95;
pub const SSID_SB_HEAL: u8 = 96;
pub const SSID_MARROW_PASTE: u8 = 97;
pub const SSID_SB_MIRACLE: u8 = 98;
pub const SSID_BOMB_DAZE: u8 = 99;
pub const SSID_BOMB_SMOKE: u8 = 100;
pub const SSID_BOMB_ACID: u8 = 101;
pub const SSID_BOMB_HOLY: u8 = 102;
pub const SSID_CRUS_SANCTIFY: u8 = 103;
pub const SSID_CRUS_HOLY_SMITE: u8 = 104;
pub const SSID_CRUS_INDICTMENT: u8 = 105;
pub const SSID_CRUS_REDEMPTION: u8 = 106;
pub const SSID_CRUS_BLESSING: u8 = 107;
pub const SSID_CRUS_INSPIRATION: u8 = 108;
pub const SSID_CRUS_MERCY: u8 = 109;
pub const SSID_CRUS_CLEANSE: u8 = 110;
pub const SSID_CRUS_FLAGELLATE: u8 = 111;
pub const SSID_ANCESTRAL_SUMMONS: u8 = 112;
pub const SSID_PALE_SOUL_STRIKE: u8 = 113;
pub const SSID_PALE_SOUL_CHAIN: u8 = 114;
pub const SSID_PALE_SOUL_BIND: u8 = 115;
pub const SSID_DEVASTATING_SWEEP: u8 = 116;
pub const SSID_BGP_FEINT: u8 = 117;
pub const SSID_GAIN_GROUND: u8 = 118;
pub const SSID_MOVE_UNDER_COVER: u8 = 119;
pub const SSID_POCKET_SAND: u8 = 120;
pub const SSID_RF_BEARDED_BLADE: u8 = 121;
pub const SSID_RF_FOLLOW_UP: u8 = 122;
pub const SSID_RF_NET_PULL: u8 = 123;
pub const SSID_TAIL_SLAM_BIG: u8 = 124;
pub const SSID_TAIL_SLAM_SPLIT: u8 = 125;
pub const SSID_TAIL_SLAM_ZOC: u8 = 126;
// Gen 88 Round 5 (#65-#72) dedicated SSIDs (size_of::<SkillSlot>() == 12 preserved!)
pub const SSID_RF_BESTIAL_VIGOR: u8 = 127;
pub const SSID_RF_SANGUINE_CURSE: u8 = 128;
pub const SSID_RF_WAIL: u8 = 129;
pub const SSID_SCHRAT_SMALL_ROOT: u8 = 130;
pub const SSID_BOMB_GRAVE_CHILL: u8 = 131;
pub const SSID_VAMPIRE_BITE: u8 = 132;
pub const SSID_DYNAMIC_DUO_SHUFFLE: u8 = 133;
pub const SSID_DYNAMIC_DUO_SELECT: u8 = 134;
pub const SSID_RUPTURE: u8 = 135;
// Gen 88 Round 5.2: Separate AoE shape slots so swing/reap/thresh/arrow_rain never collide!
pub const SSID_AOE_REAP: u8 = 136;
pub const SSID_AOE_THRESH: u8 = 137;
pub const SSID_PALE_ARROW_RAIN: u8 = 138;
// Gen 88 Round 6 (#87-#88): Independent zombie orc bite & heavy/great cleave slots
pub const SSID_ZOMBIE_ORC_BITE: u8 = 139;
pub const SSID_RF_HEAVY_CLEAVE: u8 = 140;
pub const SSID_RF_GREAT_CLEAVE: u8 = 141;
// Gen 88 alignment: Independent Pale Heavy Stomp slot (hpMax/4 + armorWeight + 50% adjacent splash + stagger)
pub const SSID_PALE_HEAVY_STOMP: u8 = 142;
// Gen 88 alignment: Vanilla poison coatings (bound via concrete SkillSlot; no TAC_* bit needed)
pub const SSID_COAT_POISON: u8 = 143;
pub const SSID_PALE_CORPSE_SHOT: u8 = 145;
pub const SSID_GRANT_NIGHT_VISION: u8 = 146;
pub const SSID_PALE_SUMMON_ZOMBIE: u8 = 147;
pub const SSID_COAT_SPIDER_POISON: u8 = 144;
pub const SSID_FLESH_REFORGE: u8 = 148;
pub const SSID_SWEEP_ZOC: u8 = 149;
pub const SSID_UC_BLOOD_FLIGHT: u8 = 150;
pub const SSID_UC_CONSUME_LIFE: u8 = 151;
pub const SSID_UC_FUNERAL_SHROUDS: u8 = 152;
pub const SSID_UC_INFECT_CORPSE: u8 = 153;
pub const SSID_UC_NECROSAVANT_BITE: u8 = 154;
pub const SSID_UC_RAISE_DEAD: u8 = 155;
pub const SSID_UC_SUMMON_MINION: u8 = 156;
pub const SSID_UC_WAVE_OF_TERROR: u8 = 157;
pub const SSID_PALE_RENDING_POUNCE: u8 = 158;
pub const SSID_UPROOT: u8 = 159;
/// Free strike at whoever leaves, by a schrat or a sapling. No action.
pub const SSID_UPROOT_ZOC: u8 = 160;
pub const SSID_UNSTOPPABLE_CHARGE: u8 = 161;
pub const SSID_SLEEP: u8 = 162;
pub const SSID_NIGHTMARE: u8 = 163;
pub const SSID_ALP_TELEPORT: u8 = 164;
pub const SSID_MOVE_TAIL: u8 = 165;
pub const SSID_THROW_GOLEM: u8 = 166;
pub const SSID_MERGE_GOLEM: u8 = 167;
pub const SSID_GORE: u8 = 168;
/// Free strike of the trickster god. No action.
pub const SSID_GORE_ZOC: u8 = 169;
pub const SSID_TELEPORT: u8 = 170;
pub const SSID_KRAKEN_DEVOUR: u8 = 171;
pub const SSID_KRAKEN_ENSNARE: u8 = 172;
pub const SSID_KRAKEN_MOVE: u8 = 173;
pub const SSID_WEB_SPAWN: u8 = 174;
pub const SSID_BOSS_SPIT: u8 = 175;
pub const SSID_BOSS_SWALLOW: u8 = 176;
pub const SSID_BOSS_DEVOUR_ALLY: u8 = 177;
pub const SSID_KRAKEN_BITE: u8 = 178;
pub const SSID_PALE_PASS_UNDER: u8 = 179;

// Reserved for the enemy scripts of `policy::enemy`: beasts 159-179, undead 180-199, humans 200-209, crusaders 210-219.
pub const SSID_DRUMS_OF_WAR: u8 = 180;
pub const SSID_CRACK_THE_WHIP: u8 = 181;
/// `actives.corpse_explosion` of the cultists; `SSID_CORPSE_EXPLOSION` is the necromancer company's.
pub const SSID_BURST_CORPSE: u8 = 182;
pub const SSID_FLESH_PULL: u8 = 183;
pub const SSID_EXPLODE: u8 = 184;
pub const SSID_WITHER: u8 = 185;
pub const SSID_CORPSE_HURL: u8 = 186;
pub const SSID_FLESH_FLURRY: u8 = 187;
pub const SSID_BONE_SPIKE: u8 = 188;
// Cultists, monks and the lich (`policy/enemy/cult.rs`, `policy/enemy/undead/lich.rs`).
pub const SSID_SUMMON_CULT: u8 = 189;
pub const SSID_SACRIFICE: u8 = 190;
pub const SSID_RATTLE: u8 = 191;
pub const SSID_CATCH: u8 = 192;
pub const SSID_DARK_CHANT: u8 = 193;
pub const SSID_LAY_HANDS: u8 = 194;
pub const SSID_MONK_KICK: u8 = 195;
pub const SSID_LIGHTNING_STORM: u8 = 196;
pub const SSID_FLYING_SKULLS: u8 = 197;
pub const SSID_RAISE_ALL: u8 = 198;
/// The champion direwolf of the black pyramid (`policy/enemy/beasts.rs`).
pub const SSID_WOLF_HOWL: u8 = 199;
/// More of the lich: he lifts and sinks the ground his phylacteries stand on, and calls images of himself.
pub const SSID_GEOMANCY: u8 = 200;
pub const SSID_GEOMANCY_ONCE: u8 = 201;
pub const SSID_MIRROR_IMAGE: u8 = 202;

/// Strikes that only answer a mover. They are no action, and their price may be out of anyone's reach.
pub const fn is_zoc_strike(ssid: u8) -> bool {
    matches!(ssid, SSID_SWEEP_ZOC | SSID_TAIL_SLAM_ZOC | SSID_UPROOT_ZOC | SSID_GORE_ZOC)
}

/// Skills with one use per battle, or that use up an item.
pub const fn is_used_up_for_good(ssid: u8) -> bool {
    matches!(
        ssid,
        SSID_THROW_NET | SSID_HOLD_STEADY | SSID_RF_BLITZKRIEG | SSID_RF_ONSLAUGHT | SSID_RF_BESTIAL_VIGOR
            | SSID_UNLEASH_PET | SSID_POCKET_SAND | SSID_COAT_POISON | SSID_COAT_SPIDER_POISON | SSID_BOMB_FIRE | SSID_BOMB_DAZE
            | SSID_BOMB_SMOKE | SSID_BOMB_ACID | SSID_BOMB_HOLY | SSID_BOMB_GRAVE_CHILL | SSID_BGP_DISCERNING
            | SSID_BGP_SEAL_VANGUARD | SSID_BGP_SEAL_CENTER | SSID_BGP_SEAL_SHADOW | SSID_BGP_HUNTING_HOUR | SSID_VOICE_DAVKUL
            | SSID_MUSHROOMS | SSID_ANTIDOTE | SSID_SB_HEAL | SSID_SB_MIRACLE | SSID_MARROW_PASTE
            | SSID_PALE_SUMMON | SSID_PALE_SUMMON_ZOMBIE | SSID_PALE_SOUL_CHAIN | SSID_PALE_SOUL_BIND | SSID_PALE_RENDING_POUNCE
    )
}

/// Delivery mode bit in `SkillSlot::sec_flags` for `SSID_BOMB_*` slots so hand-thrown (1-3)
/// and sling-launched (2-6) bombs of the same subtype coexist cleanly without colliding.
pub const BOMB_SLOT_FL_SLING: u8 = 1 << 0;
// Backward-compatible group aliases
pub const SSID_SM_STANCE: u8 = SSID_SM_STANCE_HS;
pub const SSID_OFFICER_CMD: u8 = SSID_RF_COMMAND;
pub const SSID_COMPANY_ORDER: u8 = SSID_RF_BLITZKRIEG;
pub const SSID_TACTICAL_BUFF: u8 = SSID_BETWEEN_EYES;
pub const SSID_ALLY_RESCUE: u8 = SSID_BREAK_ALLY_FREE;
pub const SSID_THROW_BOMB: u8 = SSID_BOMB_FIRE;

// ---- Universal secondary attack modifier flags (`u16`; low 8 in `SkillSlot::sec_flags`, high 7 in `SkillSlot::flags >> 9`) ----
pub const SEC_FL_MIN10_ARMOR_ONLY: u16 = 1 << 0; // crush_armor / demolish_armor
pub const SEC_FL_FORCE_HEAD: u16 = 1 << 1;       // lash / rf_lash_pole / hail
pub const SEC_FL_DEATHBLOW: u16 = 1 << 2;        // qatal deathblow (+33% dmg & +0.20 direct vs CC'd)
pub const SEC_FL_LUNGE: u16 = 1 << 3;            // fencing lunge (2-hex teleport + Init mult)
pub const SEC_FL_BLEED_GASH: u16 = 1 << 4;       // gash / rupture
pub const SEC_FL_CASCADE_3HIT: u16 = 1 << 5;     // hail / cascade 3-hit
pub const SEC_FL_SHIELD_BREAK: u16 = 1 << 6;     // throw_spear (32 shield damage; detached from bgp_devastating_blow)
pub const SEC_FL_DEEP_OR_POUND: u16 = 1 << 7;    // pound (detached from rf_deep_impact & rf_flaming_arrows)
pub const SEC_FL_GOUGE: u16 = 1 << 8;            // actives.rf_gouge
pub const SEC_FL_DEEP_IMPACT: u16 = 1 << 9;      // actives.rf_deep_impact
pub const SEC_FL_FLAMING_ARROWS: u16 = 1 << 10;  // actives.rf_flaming_arrows
pub const SEC_FL_DEVASTATING_BLOW: u16 = 1 << 11;// actives.bgp_devastating_blow
pub const SEC_FL_SWORD_THRUST: u16 = 1 << 12;    // actives.rf_sword_thrust (piercing, non-cutting, -20 MSk if non-player-ctrl)
pub const SEC_FL_IGNORE_RIPOSTE: u16 = 1 << 13;  // actives.lash / rf_lash_pole / hail
pub const SEC_FL_BLUNT_DMG: u16 = 1 << 14;       // explicit blunt secondary skills (hammer rattle gate / passing step exclusion)

pub const SSLOT_FL_ATK: u16 = 1 << 0;
pub const SSLOT_FL_AOE: u16 = 1 << 1;
pub const SSLOT_FL_RANGED: u16 = 1 << 2;
pub const SSLOT_FL_USABLE: u16 = 1 << 3;
pub const SSLOT_FL_IGNORE_SH: u16 = 1 << 4;
pub const SSLOT_FL_STUN: u16 = 1 << 5;
pub const SSLOT_FL_MORALE: u16 = 1 << 6;
pub const SSLOT_FL_MOVE: u16 = 1 << 7;
pub const SSLOT_FL_LIVE_CHECKED: u16 = 1 << 8;
pub const SSLOT_FL_BASE_MASK: u16 = 0x01FF;

// ---- Per-slot live damage / weapon-type / hitchance metadata (`FlatActor::slot_dmg_meta`) ----
// Stored parallel to `skill_slots` so `size_of::<SkillSlot>() == 12` stays strictly invariant.
pub const SDMG_KNOWN: u8 = 1 << 0;
pub const SDMG_CUTTING: u8 = 1 << 1;
pub const SDMG_BLUNT: u8 = 1 << 2;
pub const SDMG_PIERCING: u8 = 1 << 3;
pub const SDMG_NO_HITCHANCE: u8 = 1 << 4;
pub const SDMG_WEP_SWORD: u8 = 1 << 5;
pub const SDMG_WEP_HAMMER: u8 = 1 << 6;
pub const SDMG_IS_WEAPON: u8 = 1 << 7;

// ---- Per-slot weapon/offhand item metadata (`FlatActor::slot_wep_meta`) ----
// Keeps `size_of::<SkillSlot>() == 12` strictly invariant.
pub const SWEP_AXE: u16 = 1 << 0;
pub const SWEP_CLEAVER: u16 = 1 << 1;
pub const SWEP_OFFHAND_ITEM: u16 = 1 << 2;
pub const SWEP_LIVE_USABLE_ONLY: u16 = 1 << 3;
pub const SWEP_LIVE_AFFORDABLE: u16 = 1 << 4;
/// `actives.pale_slay_mount`: only against solid mounts, always on the body.
pub const SWEP_SLAY_MOUNT: u16 = 1 << 6;
/// `actives.ignite_firelance`: pure fire from the tip of a spear.
pub const SWEP_FLAMES: u16 = 1 << 7;
pub const SWEP_LIVE_UA_SPLIT: u16 = 1 << 5;
/// Blunt blows that add 2 or 4 to `FatigueDealtPerHitMult`.
pub const SWEP_TIRING: u16 = 1 << 8;
pub const SWEP_EXHAUSTING: u16 = 1 << 9;
pub const SWEP_LANCE_THRUST: u16 = 1 << 10;
pub const SWEP_LANCE_POKE: u16 = 1 << 11;
/// `actives.hammer` and `actives.batter`: `DamageMinimum` 10.
pub const SWEP_MIN_TEN: u16 = 1 << 12;
/// `actives.ghastly_touch`: 15 to 25 damage straight to the hitpoints, none to the armor.
pub const SWEP_GHASTLY: u16 = 1 << 13;
/// `actives.greater_flesh_golem_attack`: every hit stuns for a turn.
pub const SWEP_STUNS: u16 = 1 << 14;
/// `actives.censer_strike` leaves miasma on the tile it strikes.
pub const SWEP_CENSER: u16 = 1 << 15;

/// `FlatActor::slot_dist` of a slot the client did not probe.
pub const DIST_UNKNOWN: i8 = i8::MIN;

// ---- Per-actor `actives.rf_passing_step` trigger config (`FlatActor::passing_step_cfg`) ----
pub const PSCFG_REQ_SWORD: u8 = 1 << 0;
pub const PSCFG_REQ_CUTTING: u8 = 1 << 1;
pub const PSCFG_REQ_OFFHAND_FREE: u8 = 1 << 2;
pub const PSCFG_DEFAULT: u8 = PSCFG_REQ_SWORD | PSCFG_REQ_CUTTING | PSCFG_REQ_OFFHAND_FREE;

/// Fixed-size 12-byte zero-heap active skill descriptor (`Copy`, L1/L2 cache-resident).
#[repr(C)]
#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub struct SkillSlot {
    pub ssid: u8,
    pub ap_cost: i8,
    pub fat_cost: i8,
    pub min_r: i8,
    pub max_r: i8,
    pub hit_bonus: i8,
    pub dmg_mult_pct: u8,
    pub arm_mult_pct: u8,
    pub flags: u16,
    pub dir_mult_pct: u8,
    pub sec_flags: u8,
}

impl SkillSlot {
    /// Reconstruct full 15-bit `SEC_FL_*` mask packed across `sec_flags` (bits 0..=7) and `flags` (bits 9..=15).
    #[inline]
    pub const fn sec_flags16(&self) -> u16 {
        (self.sec_flags as u16) | (((self.flags >> 9) & 0x7F) << 8)
    }

    /// Store full 15-bit `SEC_FL_*` mask while preserving exact 12-byte `SkillSlot` layout.
    #[inline]
    pub const fn with_sec_flags16(mut self, sf: u16) -> Self {
        self.sec_flags = (sf & 0xFF) as u8;
        self.flags = (self.flags & SSLOT_FL_BASE_MASK) | (((sf >> 8) & 0x7F) << 9);
        self
    }
}

pub const BAG_WEP_EMPTY: u8 = 0;
pub const BAG_WEP_REACH_2H: u8 = 1;
pub const BAG_WEP_THROWING: u8 = 2;
pub const BAG_WEP_DAGGER: u8 = 3;
pub const BAG_WEP_HANDGONNE: u8 = 4;
pub const BAG_WEP_WHIP: u8 = 5;
pub const BAG_WEP_OTHER_MELEE: u8 = 6;

pub const BAG_FL_2H: u8 = 1 << 0;
pub const BAG_FL_RANGED: u8 = 1 << 1;
pub const BAG_FL_LOADED: u8 = 1 << 2;
pub const BAG_FL_AOE: u8 = 1 << 3;
pub const BAG_FL_BOW: u8 = 1 << 4;
pub const BAG_FL_XBOW: u8 = 1 << 5;
pub const BAG_FL_SHIELD_BREAK: u8 = 1 << 6;

/// Fixed-size 16-byte zero-heap swappable bag weapon descriptor (`Copy`, replaces hardcoded white-weapon swap stats).
#[repr(C)]
#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub struct BagWeaponSlot {
    pub kind: u8,
    pub ap_cost: i8,
    pub fat_cost: i8,
    pub min_r: u8,
    pub max_r: u8,
    pub hit_bonus: i8,
    pub dmg_min: i16,
    pub dmg_max: i16,
    pub arm_mult_pct: u8,
    pub dir_mult_pct: u8,
    pub ammo: u8,
    pub flags: u8,
    /// Weapon types and reach, see `BagWeaponSlot::make_of`.
    pub make: u16,
}

/// Extract universal secondary-attack modifier bitflags (`SEC_FL_*`) from an active skill ID.
#[inline]
pub fn sec_flags_from_sid(sid: &str) -> u16 {
    match sid {
        "actives.crush_armor" | "actives.demolish_armor" => SEC_FL_MIN10_ARMOR_ONLY | SEC_FL_BLUNT_DMG,
        "actives.lash" | "actives.rf_lash_pole" | "actives.golem_lash" => SEC_FL_FORCE_HEAD | SEC_FL_IGNORE_RIPOSTE,
        "actives.hail" => SEC_FL_FORCE_HEAD | SEC_FL_CASCADE_3HIT | SEC_FL_IGNORE_RIPOSTE,
        "actives.deathblow" => SEC_FL_DEATHBLOW,
        "actives.lunge" => SEC_FL_LUNGE,
        "actives.gash" => SEC_FL_BLEED_GASH,
        "actives.rupture" => 0,
        "actives.rf_gouge" => SEC_FL_GOUGE,
        "actives.cascade" => SEC_FL_CASCADE_3HIT,
        "actives.throw_spear" => SEC_FL_SHIELD_BREAK,
        "actives.bgp_devastating_blow" => SEC_FL_DEVASTATING_BLOW,
        "actives.pound" => SEC_FL_DEEP_OR_POUND | SEC_FL_BLUNT_DMG,
        "actives.rf_deep_impact" => SEC_FL_DEEP_IMPACT | SEC_FL_BLUNT_DMG,
        "actives.knock_out" | "actives.strike_down" | "actives.rf_pummel" => SEC_FL_BLUNT_DMG,
        "actives.rf_sword_thrust" => SEC_FL_SWORD_THRUST,
        "actives.rf_flaming_arrows" => SEC_FL_FLAMING_ARROWS,
        "actives.sling_heavy_stone" => SEC_FL_BLUNT_DMG,
        _ => 0,
    }
}

/// Map Category 2-4 tactical / monster active skill IDs to `TAC_*` capability bitflags.
#[inline]
pub fn tac_bit_from_sid(sid: &str) -> u64 {
    match sid {
        "actives.rf_hook_shield" => TAC_HOOK_SHIELD,
        "actives.rf_swordmaster_tackle" => TAC_SM_TACKLE,
        "actives.rf_swordmaster_stance_half_swording" => TAC_SM_STANCE_HS,
        "actives.rf_swordmaster_stance_reverse_grip" => TAC_SM_STANCE_RG,
        "actives.rf_swordmaster_stance_meisterhau" => TAC_SM_STANCE_MH,
        "actives.rf_command" => TAC_RF_COMMAND,
        "actives.rf_encourage" => TAC_RF_ENCOURAGE,
        "actives.bgp_discerning" => TAC_BGP_DISCERNING,
        "actives.bgp_seal_vanguard" => TAC_BGP_SEAL_VANGUARD,
        "actives.bgp_seal_center" => TAC_BGP_SEAL_CENTER,
        "actives.bgp_seal_shadow" => TAC_BGP_SEAL_SHADOW,
        "actives.rf_blitzkrieg" => TAC_RF_BLITZKRIEG,
        "actives.rf_onslaught" => TAC_RF_ONSLAUGHT,
        "actives.bgp_hunting_hour" => TAC_BGP_HUNTING_HOUR,
        "actives.voice_of_davkul" => TAC_VOICE_DAVKUL,
        "actives.sb_miracle_skill" => TAC_SB_MIRACLE,
        "actives.rf_between_the_eyes" => TAC_BETWEEN_EYES,
        "actives.rf_cheap_trick" => TAC_CHEAP_TRICK,
        "actives.rf_sprint" => TAC_RF_SPRINT,
        "actives.taunt" => TAC_TAUNT,
        "actives.release_falcon" => TAC_FALCON,
        "actives.berserker_mushrooms" | "actives.eat_mushrooms" => TAC_MUSHROOMS,
        "actives.drink_antidote" => TAC_ANTIDOTE,
        "actives.rf_adjust_dented_armor" => TAC_ADJUST_ARMOR,
        "actives.rf_adjust_dented_armor_ally" => TAC_ADJUST_ARMOR_ALLY,
        "actives.break_ally_free" => TAC_BREAK_ALLY_FREE,
        "actives.wake_ally" => TAC_WAKE_ALLY,
        "actives.bandage_ally" | "actives.bandage" => TAC_BANDAGE_ALLY,
        "actives.sb_heal_skill" => TAC_SB_HEAL,
        "actives.pale_marrow_paste" => TAC_MARROW_PASTE,
        "actives.rf_ancestral_summons" => TAC_ANCESTRAL_SUMMONS,
        "actives.pale_crusader_sanctify" => TAC_CRUS_SANCTIFY,
        "actives.pale_crusader_holy_smite" => TAC_CRUS_HOLY_SMITE,
        "actives.pale_crusader_indictment" => TAC_CRUS_INDICTMENT,
        "actives.pale_crusader_redemption" => TAC_CRUS_REDEMPTION,
        "actives.pale_crusader_blessing" => TAC_CRUS_BLESSING,
        "actives.pale_crusader_inspiration" => TAC_CRUS_INSPIRATION,
        "actives.pale_crusader_mercy" => TAC_CRUS_MERCY,
        "actives.pale_crusader_cleanse_ally" | "actives.sb_puri_skill" => TAC_CRUS_CLEANSE,
        "actives.pale_crusader_flagellate" => TAC_CRUS_FLAGELLATE,
        "actives.hex" => TAC_MON_HEX,
        "actives.charm" => TAC_MON_CHARM,
        "actives.gruesome_feast" => TAC_MON_FEAST,
        "actives.swallow_whole" => TAC_MON_SWALLOW,
        "actives.serpent_hook" => TAC_MON_SERPENT_HOOK,
        "actives.grow_shield" => TAC_MON_GROW_SHIELD,
        "actives.tail_slam" => TAC_MON_TAIL_SLAM,
        "actives.tail_slam_big" => TAC_MON_TAIL_SLAM_BIG,
        "actives.tail_slam_split" => TAC_MON_TAIL_SLAM_SPLIT,
        "actives.tail_slam_zoc" => TAC_MON_TAIL_SLAM_ZOC,
        "actives.rf_gain_ground" => TAC_RF_GAIN_GROUND,
        "actives.rf_move_under_cover" => TAC_RF_MOVE_UNDER_COVER,
        "actives.bgp_feint" => TAC_BGP_FEINT,
        "actives.rf_swordmaster_kick" => TAC_SM_KICK,
        "actives.rf_bearded_blade" => TAC_RF_BEARDED_BLADE,
        "actives.rf_follow_up" => TAC_RF_FOLLOW_UP,
        "actives.rf_net_pull" => TAC_RF_NET_PULL,
        "actives.rf_bestial_vigor" => TAC_RF_BESTIAL_VIGOR,
        "actives.rf_sanguine_curse" => TAC_RF_SANGUINE_CURSE,
        "actives.rf_wail" => TAC_RF_WAIL,
        "actives.rf_schrat_small_root" => TAC_SCHRAT_SMALL_ROOT,
        "actives.rf_vampire_bite" => TAC_VAMPIRE_BITE,
        "actives.rf_dynamic_duo_shuffle" => TAC_DYNAMIC_DUO_SHUFFLE,
        "actives.rf_dynamic_duo_select_partner" => TAC_DYNAMIC_DUO_SELECT,
        _ => 0,
    }
}

/// Map alchemy bomb / flask active skill IDs (equipped or sling-launched) to `BOMB_*` bitflags.
#[inline]
pub fn bomb_bit_from_sid(sid: &str) -> u8 {
    match sid {
        "actives.throw_fire_bomb" => BOMB_FIRE,
        "actives.sling_fire_bomb" | "actives.rf_sling_fire_bomb" => BOMB_FIRE | BOMB_SLING_RANGE,
        "actives.throw_daze_bomb" => BOMB_DAZE,
        "actives.sling_daze_bomb" | "actives.rf_sling_daze_bomb" => BOMB_DAZE | BOMB_SLING_RANGE,
        "actives.throw_smoke_bomb" => BOMB_SMOKE,
        "actives.sling_smoke_bomb" | "actives.rf_sling_smoke_bomb" => BOMB_SMOKE | BOMB_SLING_RANGE,
        "actives.throw_acid_flask" => BOMB_ACID,
        "actives.sling_acid_flask" | "actives.rf_sling_acid_flask" => BOMB_ACID | BOMB_SLING_RANGE,
        "actives.throw_holy_water" => BOMB_HOLY,
        "actives.sling_holy_water" | "actives.rf_sling_holy_water" => BOMB_HOLY | BOMB_SLING_RANGE,
        "actives.rf_throw_grave_chill_bomb" => BOMB_GRAVE_CHILL,
        _ => 0,
    }
}

pub const SLAY_MOUNT_SID: &str = "actives.pale_slay_mount";

/// `M.SkillRules` entries with `Mounted`: unusable while riding.
#[inline]
pub fn is_barred_in_saddle(sid: &str) -> bool {
    matches!(
        sid,
        "actives.spearwall" | "actives.rf_swordmaster_charge" | "actives.rf_sprint" | "actives.darkflight"
            | "actives.pale_rending_pounce" | "actives.pale_nether_step"
    )
}

/// Skills only a rider or flyer has. `policy::cavalry` / `policy::flight` plays them from mount/flight state, never from a slot.
#[inline]
pub fn is_rider_skill(sid: &str) -> bool {
    matches!(
        sid,
        "actives.pale_mounted_charge" | "actives.pale_spectral_charge" | "actives.pale_wheel_about"
            | "actives.pale_mount_bite" | "actives.pale_mount_serpent_bite" | "actives.pale_mount_web"
            | "actives.pale_mount_devour" | "actives.pale_take_off" | "actives.pale_land"
            | "actives.pale_wing_buffet_takeoff" | "actives.pale_fly_over" | "actives.pale_eagle_mark"
            | "actives.pale_vulture_scavenge" | "actives.pale_beast_charge"
            | "actives.pale_mount_bone_dragon_breath" | "actives.pale_mount_wyvern_spit"
            | "actives.pale_mount_vulture_ember" | "actives.pale_mount_bat_shriek"
    )
}

/// Map canonical Battle Brothers / Reforged 0.9.3 / Pale Sovereign active skill ID to `SSID_*`.
#[inline]
pub fn ssid_from_name(sid: &str) -> u8 {
    if let Some(id) = super::FrontSkill::from_name(sid) { return id as u8; }
    match sid {
        "actives.aimed_shot" => SSID_AIMED_SHOT,
        SLAY_MOUNT_SID => SSID_SECONDARY_ATTACK,
        super::LANCE_THRUST_SID => SSID_PRIMARY_MELEE,
        super::LANCE_POKE_SID => SSID_SECONDARY_ATTACK,
        "actives.reload_bolt" => SSID_RELOAD,
        "actives.reload_handgonne" => SSID_RELOAD_HANDGONNE,
        "actives.shieldwall" => SSID_SHIELDWALL,
        "actives.spearwall" => SSID_SPEARWALL,
        "actives.riposte" => SSID_RIPOSTE,
        "actives.indomitable" => SSID_INDOMITABLE,
        "actives.adrenaline" => SSID_ADRENALINE,
        "actives.recover" => SSID_RECOVER,
        "actives.rotation" | "actives.barbarian_fury" | "actives.serpent_boss_rotation" => SSID_ROTATION,
        "actives.rf_dynamic_duo_shuffle" => SSID_DYNAMIC_DUO_SHUFFLE,
        "actives.rf_dynamic_duo_select_partner" => SSID_DYNAMIC_DUO_SELECT,
        "actives.rf_bestial_vigor" => SSID_RF_BESTIAL_VIGOR,
        "actives.rf_sanguine_curse" => SSID_RF_SANGUINE_CURSE,
        "actives.rf_wail" => SSID_RF_WAIL,
        "actives.rf_schrat_small_root" => SSID_SCHRAT_SMALL_ROOT,
        "actives.rf_vampire_bite" => SSID_VAMPIRE_BITE,
        "actives.rf_throw_grave_chill_bomb" => SSID_BOMB_GRAVE_CHILL,
        "actives.rupture" => SSID_RUPTURE,
        "actives.bgp_feint" => SSID_BGP_FEINT,
        "actives.footwork" => SSID_FOOTWORK,
        "actives.rally_the_troops" => SSID_RALLY,
        "actives.knock_out" | "actives.strike_down" | "actives.golem_knock_out" => SSID_STUN,
        "actives.pale_heavy_stomp" => SSID_PALE_HEAVY_STOMP,
        "actives.disarm" | "actives.golem_grapple" => SSID_DISARM,
        "actives.throw_net" => SSID_THROW_NET,
        "actives.rf_pocket_sand_skill" => SSID_POCKET_SAND,
        "actives.throw_dirt" | "actives.rf_throw_dirt" => SSID_THROW_DIRT,
        "actives.rf_bearded_blade" => SSID_RF_BEARDED_BLADE,
        "actives.rf_follow_up" => SSID_RF_FOLLOW_UP,
        "actives.rf_net_pull" => SSID_RF_NET_PULL,
        "actives.knock_back" | "actives.rf_swordmaster_kick" | "actives.knock_over" => SSID_KNOCK_BACK,
        "actives.repel" => SSID_REPEL,
        "actives.rf_pummel" => SSID_PUMMEL,
        "actives.rf_shield_bash" => SSID_SHIELD_BASH,
        "actives.split_shield" => SSID_SPLIT_SHIELD,
        "actives.hook" => SSID_HOOK,
        "actives.decapitate" | "actives.golem_decapitate" | "actives.exesword_decapitate" => SSID_DECAPITATE,
        "actives.puncture" => SSID_PUNCTURE,
        "actives.shatter" | "actives.swing" | "actives.rf_cleaving_swing" | "actives.sweep"
        | "actives.censer_castigate" => SSID_AOE_SWEEP,
        "actives.reap" => SSID_AOE_REAP,
        "actives.thresh" | "actives.round_swing" => SSID_AOE_THRESH,
        "actives.pale_arrow_rain" => SSID_PALE_ARROW_RAIN,
        "actives.bgp_devastating_sweep" => SSID_DEVASTATING_SWEEP,
        "actives.split" | "actives.rf_cleaving_split" | "actives.split_axe" | "actives.ignite_firelance" => SSID_AOE_SPLIT,
        "actives.uproot" => SSID_UPROOT,
        "actives.uproot_zoc" | "actives.uproot_small_zoc" => SSID_UPROOT_ZOC,
        "actives.charge" => SSID_CHARGE,
        "actives.unstoppable_charge" => SSID_UNSTOPPABLE_CHARGE,
        "actives.sleep" => SSID_SLEEP,
        "actives.nightmare" => SSID_NIGHTMARE,
        "actives.alp_teleport" => SSID_ALP_TELEPORT,
        "actives.throw_golem" => SSID_THROW_GOLEM,
        "actives.merge_golem" => SSID_MERGE_GOLEM,
        "actives.gore" => SSID_GORE,
        "actives.rf_gore_zoc_skill" => SSID_GORE_ZOC,
        "actives.teleport" => SSID_TELEPORT,
        "actives.kraken_devour" => SSID_KRAKEN_DEVOUR,
        "actives.kraken_ensnare" => SSID_KRAKEN_ENSNARE,
        "actives.kraken_move" => SSID_KRAKEN_MOVE,
        "actives.spider_boss_web_spawn" => SSID_WEB_SPAWN,
        "actives.serpent_boss_spit" => SSID_BOSS_SPIT,
        "actives.ghoul_boss_swallow" => SSID_BOSS_SWALLOW,
        "actives.ghoul_boss_devour_ally" => SSID_BOSS_DEVOUR_ALLY,
        "actives.kraken_bite" => SSID_KRAKEN_BITE,
        "actives.rf_swordmaster_charge" | "actives.juggernaut_charge" | "actives.rf_juggernaut_charge" => SSID_SWORDMASTER_CHARGE,
        "actives.line_breaker" | "actives.direwolf_line_breaker" | "actives.rf_line_breaker" | "actives.rf_line_breaker_onslaught"
        | "actives.rf_swordmaster_push_through" | "actives.rf_swordmaster_push" => SSID_LINE_BREAKER,
        "actives.warcry" => SSID_WARCRY,
        "actives.direwolf_warcry" => SSID_WOLF_HOWL,
        "actives.fire_handgonne" => SSID_FIRE_HANDGONNE,
        "actives.fire_mortar" => SSID_FIRE_MORTAR,
        "actives.load_mortar" => SSID_LOAD_MORTAR,
        "actives.horrific_scream" | "actives.ph_champ_horrific_scream" => SSID_HORRIFIC_SCREAM,
        "actives.raise_undead" | "actives.bgp_necro_raise" => SSID_RAISE_UNDEAD,
        "actives.possess_undead" | "actives.bgp_necro_possess" => SSID_POSSESS_UNDEAD,
        "actives.bgp_necro_flesh_reforge" => SSID_FLESH_REFORGE,
        "actives.bgp_corpse_explosion" => SSID_CORPSE_EXPLOSION,
        "actives.bgp_necro_curse_of_ages" | "actives.bgp_curse_of_ages" => SSID_CURSE_AGES,
        "actives.bgp_necro_infusion" => SSID_NECRO_INFUSION,
        "actives.pale_summon_skeleton" => SSID_PALE_SUMMON,
        "actives.pale_summon_zombie" => SSID_PALE_SUMMON_ZOMBIE,
        "actives.pale_corpse_shot" => SSID_PALE_CORPSE_SHOT,
        "actives.grant_night_vision" => SSID_GRANT_NIGHT_VISION,
        "actives.pale_soul_strike" => SSID_PALE_SOUL_STRIKE,
        "actives.pale_soul_chain" => SSID_PALE_SOUL_CHAIN,
        "actives.pale_soul_bind" => SSID_PALE_SOUL_BIND,
        "actives.rf_arrow_to_the_knee" => SSID_ARROW_KNEE,
        "actives.horror" => SSID_HORROR,
        "actives.miasma" => SSID_MIASMA,
        "actives.fling_back" => SSID_FLING_BACK,
        "actives.web" => SSID_WEB,
        "actives.root" => SSID_SHAMAN_ROOT,
        "actives.insects" | "actives.insect_swarm" => SSID_INSECTS,
        "actives.goblin_whip" => SSID_GOBLIN_WHIP,
        "actives.rf_passing_step" => SSID_PASSING_STEP,
        "actives.rf_gain_ground" => SSID_GAIN_GROUND,
        "actives.rf_move_under_cover" => SSID_MOVE_UNDER_COVER,
        "actives.rf_cover_ally" => SSID_COVER_ALLY,
        "actives.rf_hold_steady" => SSID_HOLD_STEADY,
        "actives.rf_take_aim" => SSID_TAKE_AIM,
        "actives.break_free" => SSID_BREAK_FREE,
        "actives.crush_armor" | "actives.demolish_armor" | "actives.deathblow" | "actives.lunge"
        | "actives.lash" | "actives.rf_lash_pole" | "actives.golem_lash" | "actives.hail" | "actives.pound"
        | "actives.gash" | "actives.rf_gouge" | "actives.rf_halberd_sunder"
        | "actives.rf_sword_thrust" | "actives.estoc_stab" | "actives.bgp_devastating_blow"
        | "actives.rf_deep_impact" | "actives.rf_flaming_arrows" | "actives.sling_heavy_stone" => SSID_SECONDARY_ATTACK,
        "actives.pale_rending_pounce" => SSID_PALE_RENDING_POUNCE,
        "actives.split_man" => SSID_SPLIT_MAN,
        "actives.rf_hook_shield" => SSID_HOOK_SHIELD,
        "actives.rf_swordmaster_tackle" => SSID_SM_TACKLE,
        "actives.rf_swordmaster_stance_half_swording" => SSID_SM_STANCE_HS,
        "actives.rf_swordmaster_stance_reverse_grip" => SSID_SM_STANCE_RG,
        "actives.rf_swordmaster_stance_meisterhau" => SSID_SM_STANCE_MH,
        "actives.rf_command" => SSID_RF_COMMAND,
        "actives.drums_of_war" => SSID_DRUMS_OF_WAR,
        "actives.crack_the_whip" => SSID_CRACK_THE_WHIP,
        "actives.corpse_explosion" => SSID_BURST_CORPSE,
        "actives.flesh_pull" => SSID_FLESH_PULL,
        "actives.explode" => SSID_EXPLODE,
        "actives.wither" => SSID_WITHER,
        "actives.corpse_hurl_skill" => SSID_CORPSE_HURL,
        "actives.flurry_skill" => SSID_FLESH_FLURRY,
        "actives.spike_skill" => SSID_BONE_SPIKE,
        "actives.summon_reinforcements" => SSID_SUMMON_CULT,
        "actives.sacrifice_ally" => SSID_SACRIFICE,
        "actives.rattle" => SSID_RATTLE,
        "actives.catch_enemy" => SSID_CATCH,
        "actives.mod_dark_chant" => SSID_DARK_CHANT,
        "actives.bp_aug.laying_on_hands" => SSID_LAY_HANDS,
        "actives.bp_aug.monk_kick" => SSID_MONK_KICK,
        "actives.lightning_storm" => SSID_LIGHTNING_STORM,
        "actives.flying_skulls" => SSID_FLYING_SKULLS,
        "actives.raise_all_undead" => SSID_RAISE_ALL,
        "actives.geomancy" => SSID_GEOMANCY,
        "actives.geomancy_once" => SSID_GEOMANCY_ONCE,
        "actives.mirror_image" => SSID_MIRROR_IMAGE,
        "actives.rf_encourage" => SSID_RF_ENCOURAGE,
        "actives.bgp_discerning" => SSID_BGP_DISCERNING,
        "actives.bgp_seal_vanguard" => SSID_BGP_SEAL_VANGUARD,
        "actives.bgp_seal_center" => SSID_BGP_SEAL_CENTER,
        "actives.bgp_seal_shadow" => SSID_BGP_SEAL_SHADOW,
        "actives.rf_blitzkrieg" => SSID_RF_BLITZKRIEG,
        "actives.rf_onslaught" => SSID_RF_ONSLAUGHT,
        "actives.bgp_hunting_hour" => SSID_BGP_HUNTING_HOUR,
        "actives.voice_of_davkul" => SSID_VOICE_DAVKUL,
        "actives.sb_miracle_skill" => SSID_SB_MIRACLE,
        "actives.rf_between_the_eyes" => SSID_BETWEEN_EYES,
        "actives.rf_cheap_trick" => SSID_CHEAP_TRICK,
        "actives.rf_sprint" => SSID_RF_SPRINT,
        "actives.taunt" => SSID_TAUNT,
        "actives.release_falcon" => SSID_FALCON,
        "actives.berserker_mushrooms" | "actives.eat_mushrooms" => SSID_MUSHROOMS,
        "actives.drink_antidote" => SSID_ANTIDOTE,
        "actives.coat_poison" => SSID_COAT_POISON,
        "actives.coat_spider_poison" => SSID_COAT_SPIDER_POISON,
        "actives.rf_adjust_dented_armor" => SSID_ADJUST_ARMOR,
        "actives.break_ally_free" => SSID_BREAK_ALLY_FREE,
        "actives.wake_ally" => SSID_WAKE_ALLY,
        "actives.bandage_ally" | "actives.bandage" => SSID_BANDAGE_ALLY,
        "actives.rf_adjust_dented_armor_ally" => SSID_ADJUST_ARMOR_ALLY,
        "actives.sb_heal_skill" => SSID_SB_HEAL,
        "actives.pale_marrow_paste" => SSID_MARROW_PASTE,
        "actives.throw_fire_bomb" | "actives.sling_fire_bomb" | "actives.rf_sling_fire_bomb" => SSID_BOMB_FIRE,
        "actives.throw_daze_bomb" | "actives.sling_daze_bomb" | "actives.rf_sling_daze_bomb" => SSID_BOMB_DAZE,
        "actives.throw_smoke_bomb" | "actives.sling_smoke_bomb" | "actives.rf_sling_smoke_bomb" => SSID_BOMB_SMOKE,
        "actives.throw_acid_flask" | "actives.sling_acid_flask" | "actives.rf_sling_acid_flask" => SSID_BOMB_ACID,
        "actives.throw_holy_water" | "actives.sling_holy_water" | "actives.rf_sling_holy_water" => SSID_BOMB_HOLY,
        "actives.unleash_wardog" | "actives.unleash_wolf" | "actives.unleash_direwolf"
        | "actives.unleash_armored_wardog" | "actives.unleash_heavy_wardog"
        | "actives.unleash_heavily_armored_wardog" | "actives.unleash_hound"
        | "actives.unleash_warhound" | "actives.unleash_armored_warhound"
        | "actives.unleash_heavy_warhound" | "actives.unleash_heavily_armored_warhound"
        | "actives.unleash_warwolf" | "actives.unleash_wolfhound" | "actives.unleash_hyena"
        | "actives.unleash_companion" => SSID_UNLEASH_PET,
        "actives.pale_crusader_sanctify" => SSID_CRUS_SANCTIFY,
        "actives.pale_crusader_holy_smite" => SSID_CRUS_HOLY_SMITE,
        "actives.pale_crusader_indictment" => SSID_CRUS_INDICTMENT,
        "actives.pale_crusader_redemption" => SSID_CRUS_REDEMPTION,
        "actives.pale_crusader_blessing" => SSID_CRUS_BLESSING,
        "actives.pale_crusader_inspiration" => SSID_CRUS_INSPIRATION,
        "actives.pale_crusader_mercy" => SSID_CRUS_MERCY,
        "actives.pale_crusader_cleanse_ally" | "actives.sb_puri_skill" => SSID_CRUS_CLEANSE,
        "actives.pale_crusader_flagellate" => SSID_CRUS_FLAGELLATE,
        "actives.rf_ancestral_summons" => SSID_ANCESTRAL_SUMMONS,
        "actives.hex" => SSID_HEX,
        "actives.charm" => SSID_CHARM,
        "actives.gruesome_feast" => SSID_GRUESOME_FEAST,
        "actives.swallow_whole" => SSID_SWALLOW_WHOLE,
        "actives.serpent_hook" => SSID_SERPENT_HOOK,
        "actives.grow_shield" => SSID_GROW_SHIELD,
        "actives.tail_slam" => SSID_TAIL_SLAM,
        "actives.move_tail" => SSID_MOVE_TAIL,
        "actives.tail_slam_big" => SSID_TAIL_SLAM_BIG,
        "actives.tail_slam_split" => SSID_TAIL_SLAM_SPLIT,
        "actives.tail_slam_zoc" => SSID_TAIL_SLAM_ZOC,
        "actives.sweep_zoc" => SSID_SWEEP_ZOC,
        "actives.uc_blood_flight" | "actives.darkflight" => SSID_UC_BLOOD_FLIGHT,
        "actives.uc_consume_life" => SSID_UC_CONSUME_LIFE,
        "actives.uc_funeral_shrouds" => SSID_UC_FUNERAL_SHROUDS,
        "actives.uc_infect_corpse" => SSID_UC_INFECT_CORPSE,
        "actives.uc_necrosavant_bite" => SSID_UC_NECROSAVANT_BITE,
        "actives.uc_raise_dead" => SSID_UC_RAISE_DEAD,
        "actives.uc_summon_minion" => SSID_UC_SUMMON_MINION,
        "actives.uc_wave_of_terror" => SSID_UC_WAVE_OF_TERROR,
        "actives.shoot_bolt" | "actives.quick_shot" | "actives.sling_stone"
        | "actives.throw_javelin" | "actives.throw_axe" | "actives.throw_balls"
        | "actives.throw_spear" | "actives.shoot_stake" => SSID_PRIMARY_RANGED,
        "actives.slash" | "actives.thrust" | "actives.chop" | "actives.rf_voulge_cleave" | "actives.cleave" | "actives.bash"
        | "actives.hammer" | "actives.flail" | "actives.stab"
        | "actives.strike" | "actives.impale" | "actives.prong" | "actives.overhead_strike"
        | "actives.smite" | "actives.cudgel" | "actives.batter"
        | "actives.whip" | "actives.hyena_bite" | "actives.werewolf_bite" | "actives.wolf_bite"
        | "actives.ghoul_claws" | "actives.serpent_bite" | "actives.crumble"
        | "actives.wardog_bite" | "actives.warhound_bite"
        | "actives.zombie_bite" | "actives.spider_bite" | "actives.webknecht_bite"
        | "actives.rf_ethereal_bite" | "actives.rf_flail_pole" | "actives.cascade" | "actives.hand_to_hand"
        | "actives.slash_lightning" | "actives.execute" | "actives.greater_flesh_golem_attack" | "actives.ghastly_touch" | "actives.ph_champ_ghastly_touch" | "actives.gorge" | "actives.headbutt" => SSID_PRIMARY_MELEE,
        "actives.rf_zombie_orc_bite" => SSID_ZOMBIE_ORC_BITE,
        "actives.rf_heavy_cleave" => SSID_RF_HEAVY_CLEAVE,
        "actives.rf_great_cleave" => SSID_RF_GREAT_CLEAVE,
        "actives.pale_pass_under" => SSID_PALE_PASS_UNDER,
        s if s.starts_with("actives.uc_summon_minion_") => SSID_UC_SUMMON_MINION,
        s if s.starts_with("actives.pale_") || s.starts_with("actives.bgp_") => SSID_PALE_SPECIAL,
        _ => SSID_NONE,
    }
}
