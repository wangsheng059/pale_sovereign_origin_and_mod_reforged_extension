//! Flat, zero-heap-allocation, L1-cache-resident tactical battle state (~12 KB stack memcpy clone).
//! Encodes all Battle Brothers + Reforged 0.9.3 + Pale Sovereign perks, effects, flags, and skills as `u64` bitmasks.

use serde_json::Value;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;

/// Telemetry counter tracking legacy payloads lacking explicit public `"tq"` queue field.
pub static LIVE_TQ_FALLBACK_COUNT: AtomicU64 = AtomicU64::new(0);

pub const MAX_TILES: usize = 1024;
pub const MAX_ACTORS: usize = 64;
pub const MAX_TQ: usize = 80;

// ---- Morale states ----
pub const MORALE_FLEEING: i8 = 0;
pub const MORALE_BREAKING: i8 = 1;
pub const MORALE_WAVERING: i8 = 2;
pub const MORALE_STEADY: i8 = 3;
pub const MORALE_CONFIDENT: i8 = 4;
pub const MORALE_IGNORE: i8 = 5;

// ---- Perk bitmasks (u64) ----
pub const PERK_BATTLE_FORGED: u64 = 1 << 0;
pub const PERK_NIMBLE: u64 = 1 << 1;
pub const PERK_DODGE: u64 = 1 << 2;
pub const PERK_RELENTLESS: u64 = 1 << 3;
pub const PERK_UNDERDOG: u64 = 1 << 4;
pub const PERK_BACKSTABBER: u64 = 1 << 5;
pub const PERK_BERSERK: u64 = 1 << 6;
pub const PERK_KILLING_FRENZY: u64 = 1 << 7;
pub const PERK_QUICK_HANDS: u64 = 1 << 8;
pub const PERK_DUELIST: u64 = 1 << 9;
pub const PERK_BULLSEYE: u64 = 1 << 10;
pub const PERK_STEEL_BROW: u64 = 1 << 11;
pub const PERK_INDOMITABLE: u64 = 1 << 12;
pub const PERK_ADRENALINE: u64 = 1 << 13;
pub const PERK_ROTATION: u64 = 1 << 14;
pub const PERK_RECOVER: u64 = 1 << 15;
pub const PERK_SHIELD_MASTERY: u64 = 1 << 16;
pub const PERK_SHIELD_SERGEANT: u64 = 1 << 17;
pub const PERK_PATHFINDER: u64 = 1 << 18;
pub const PERK_OVERWHELM: u64 = 1 << 19;
pub const PERK_FAST_ADAPTION: u64 = 1 << 20;
pub const PERK_COUP_DE_GRACE: u64 = 1 << 21;
pub const PERK_REACH_ADV: u64 = 1 << 22;
pub const PERK_DECISIVE: u64 = 1 << 23;
pub const PERK_POISE: u64 = 1 << 24;
pub const PERK_HEAD_HUNTER: u64 = 1 << 25;
pub const PERK_LONE_WOLF: u64 = 1 << 26;
pub const PERK_EXECUTIONER: u64 = 1 << 27;
pub const PERK_MAST_POLEARM: u64 = 1 << 28;
pub const PERK_MAST_CLEAVER: u64 = 1 << 29;
pub const PERK_MAST_MACE: u64 = 1 << 30;
pub const PERK_MAST_HAMMER: u64 = 1 << 31;
pub const PERK_MAST_SPEAR: u64 = 1 << 32;
pub const PERK_MAST_SWORD: u64 = 1 << 33;
pub const PERK_MAST_THROWING: u64 = 1 << 34;
pub const PERK_MAST_XBOW: u64 = 1 << 35;
pub const PERK_MAST_BOW: u64 = 1 << 36;
pub const PERK_HYBRIDIZATION: u64 = 1 << 37;
pub const PERK_NINE_LIVES: u64 = 1 << 38;
pub const PERK_CRIPPLING: u64 = 1 << 39;
pub const PERK_FEARSOME: u64 = 1 << 40;
pub const PERK_PALE_REGEN: u64 = 1 << 41;
pub const PERK_ANTICIPATION: u64 = 1 << 42;
pub const PERK_SWEEPING_STRIKES: u64 = 1 << 43;
pub const PERK_HOLD_OUT: u64 = 1 << 44;
pub const PERK_MAN_OF_STEEL: u64 = 1 << 45;
pub const PERK_SOFTEN_BLOWS: u64 = 1 << 46;
pub const PERK_TARGET_PRACTICE: u64 = 1 << 47;
pub const PERK_STEADY_BRACE: u64 = 1 << 48;
pub const PERK_VIGOROUS_ASSAULT: u64 = 1 << 49;
pub const PERK_FLESH_OF_IRON: u64 = 1 << 50;
pub const PERK_NECRO_GRANDMASTER: u64 = 1 << 51;
pub const PERK_SECOND_WIND: u64 = 1 << 52;
pub const PERK_EXUDE_CONFIDENCE: u64 = 1 << 53;
pub const PERK_MENACING: u64 = 1 << 54;
pub const PERK_BATTLE_FLOW: u64 = 1 << 55;
pub const PERK_PALE_UNLIFE: u64 = 1 << 56;
pub const PERK_PALE_PLAGUE: u64 = 1 << 57;
pub const PERK_PALE_ROT_STENCH: u64 = 1 << 58;
pub const PERK_PALE_SOUL_SIPHON: u64 = 1 << 59;
pub const PERK_NECRO_FLY_SWARM: u64 = 1 << 60;
pub const PERK_SURVIVAL_INSTINCT: u64 = 1 << 61;
pub const PERK_CONCUSSIVE_STRIKES: u64 = 1 << 62;
pub const PERK_TEMPO: u64 = 1 << 63;

// ---- Secondary Perk bitmasks (perks2: u64) ----
pub const PERK2_EXPLOIT_OPENING: u64 = 1 << 0;
pub const PERK2_SKIRMISHER: u64 = 1 << 1;
pub const PERK2_BOLSTER: u64 = 1 << 2;
pub const PERK2_PHALANX: u64 = 1 << 3;
pub const PERK2_RATTLE: u64 = 1 << 4;
pub const PERK2_REBUKE: u64 = 1 << 5;
pub const PERK2_VIGILANT: u64 = 1 << 6;
pub const PERK2_SANGUINARY: u64 = 1 << 7;
pub const PERK2_BLOODLUST: u64 = 1 << 8;
pub const PERK2_FROM_ALL_SIDES: u64 = 1 << 9;
pub const PERK2_WHIRLING_DEATH: u64 = 1 << 10;
pub const PERK2_LONG_REACH: u64 = 1 << 11;
pub const PERK2_NECRO_REGEN: u64 = 1 << 12;
pub const PERK2_MAST_DAGGER: u64 = 1 << 13;
pub const PERK2_MAST_AXE: u64 = 1 << 14;
pub const PERK2_JUGGERNAUT: u64 = 1 << 15;
pub const PERK2_BGP_IRON_JUGGERNAUT: u64 = 1 << 16;
pub const PERK2_BGP_SUMMON_MASTERY: u64 = 1 << 17;
pub const PERK2_THROUGH_THE_RANKS: u64 = 1 << 18;
pub const PERK2_MAST_FLAIL: u64 = 1 << 19;
pub const PERK2_EN_GARDE: u64 = 1 << 20;
pub const PERK2_ONSLAUGHT_TEMP_LB: u64 = 1 << 21;
pub const PERK2_FLY_SWARM_MINION: u64 = 1 << 22;
pub const PERK2_BLEEDER: u64 = 1 << 23;
pub const PERK2_STATUS_RES: u64 = 1 << 24;
pub const PERK2_IMM_POISON: u64 = 1 << 25;
pub const PERK2_IMM_LEG: u64 = 1 << 26;
pub const PERK2_IMM_HEAD: u64 = 1 << 27;
pub const PERK2_FRIENDLY_BEAST: u64 = 1 << 28;
pub const PERK2_BGP_DEVASTATING_BLOW: u64 = 1 << 29;
pub const PERK2_ANGLER: u64 = 1 << 30;
pub const PERK2_FOLLOW_UP: u64 = 1 << 31;
pub const PERK2_AILING: u64 = 1 << 32;
pub const PERK2_RESILIENT: u64 = 1 << 33;
pub const PERK2_GOBLIN_POISONER: u64 = 1 << 34; // racial.goblin_ambusher / effects.goblin_poison_coat
pub const PERK2_RATTLE_ANY_WEP: u64 = 1 << 35;  // Unhold perk.rf_rattle with RequiredWeaponType == null

// ---- Active status effect bitmasks (u64) ----
pub const EFF_SHIELDWALL: u64 = 1 << 0;
pub const EFF_SPEARWALL: u64 = 1 << 1;
pub const EFF_RIPOSTE: u64 = 1 << 2;
pub const EFF_INDOMITABLE: u64 = 1 << 3;
pub const EFF_ADRENALINE: u64 = 1 << 4;
pub const EFF_NET: u64 = 1 << 5;
pub const EFF_ROOTED: u64 = 1 << 6;
pub const EFF_WEB: u64 = 1 << 7;
pub const EFF_STUNNED: u64 = 1 << 8;
pub const EFF_DAZED: u64 = 1 << 9;
pub const EFF_STAGGERED: u64 = 1 << 10;
pub const EFF_DISTRACTED: u64 = 1 << 11;
pub const EFF_TAKE_AIM: u64 = 1 << 12;
pub const EFF_CHAMPION: u64 = 1 << 13;
pub const EFF_UNHOLD_RACIAL: u64 = 1 << 14;
pub const EFF_WITHERED: u64 = 1 << 15;
pub const EFF_POISONED: u64 = 1 << 16;
pub const EFF_POSSESSED: u64 = 1 << 17;
pub const EFF_INFUSED: u64 = 1 << 18;
pub const EFF_CURSED: u64 = 1 << 19;
pub const EFF_UNYIELDING: u64 = 1 << 20;
pub const EFF_PALE_DEAD_CMD: u64 = 1 << 21;
pub const EFF_GHOST_RACIAL: u64 = 1 << 22;
pub const EFF_SPECIAL_NIGHT: u64 = 1 << 23;
pub const EFF_SOFTEN_QUIRK: u64 = 1 << 24;
pub const EFF_PALE_FIRST_STRIKE: u64 = 1 << 25;
pub const EFF_PALE_FLESH_FRENZY: u64 = 1 << 26;
pub const EFF_PALE_GRAVE_BLADE: u64 = 1 << 27;
pub const EFF_PALE_LIVING_BOND: u64 = 1 << 28;
pub const EFF_PALE_PREY: u64 = 1 << 29;
pub const EFF_KNEE_ARROW: u64 = 1 << 30;
pub const EFF_COVERED_BY_ALLY: u64 = 1 << 31;
pub const EFF_GRAFT_BONE: u64 = 1 << 32;
pub const EFF_GRAFT_TENDON: u64 = 1 << 33;
pub const EFF_RATTLED: u64 = 1 << 34;
pub const EFF_HOLD_STEADY: u64 = 1 << 35;
pub const EFF_PALE_BOUND_SOUL: u64 = 1 << 36;
pub const EFF_INSECTS: u64 = 1 << 37;
pub const EFF_UNDEAD_POISON: u64 = 1 << 38;
pub const EFF_SWEEPING_ACTIVE: u64 = 1 << 39;
pub const EFF_BERSERKER_RAGE: u64 = 1 << 40;
pub const EFF_WARCRY_USED: u64 = 1 << 41;
pub const EFF_HOOKED_SHIELD: u64 = 1 << 42;
pub const EFF_BETWEEN_THE_EYES: u64 = 1 << 43;
pub const EFF_CHEAP_TRICK: u64 = 1 << 44;
pub const EFF_SPRINT: u64 = 1 << 45;
pub const EFF_ONSLAUGHT: u64 = 1 << 46;
pub const EFF_DEEP_IMPACT: u64 = 1 << 47;
pub const EFF_SLEEPING: u64 = 1 << 48;
pub const EFF_CHARMED: u64 = 1 << 49;
pub const EFF_HEX_MASTER: u64 = 1 << 50;
pub const EFF_SWALLOWED: u64 = 1 << 51;
pub const EFF_BGP_VESSEL: u64 = 1 << 52;
pub const EFF_MUSHROOMS: u64 = 1 << 53;
pub const EFF_RF_COMMANDED: u64 = 1 << 54;
pub const EFF_DENTED_ARMOR: u64 = 1 << 55;
pub const EFF_BGP_SEAL_VANGUARD: u64 = 1 << 56;
pub const EFF_BGP_SEAL_CENTER: u64 = 1 << 57;
pub const EFF_BGP_SEAL_SHADOW: u64 = 1 << 58;
pub const EFF_BGP_SEAL_ANY: u64 = EFF_BGP_SEAL_VANGUARD | EFF_BGP_SEAL_CENTER | EFF_BGP_SEAL_SHADOW;
pub const EFF_CRUS_INDICTED: u64 = 1 << 59;
pub const EFF_CRUS_WARD: u64 = 1 << 60;
pub const EFF_IJUG_CHARGED: u64 = 1 << 61;
pub const EFF_ENCOURAGE_SPENT: u64 = 1 << 62;
pub const EFF_VANGUARD_KILL_USED: u64 = 1 << 63;

// ---- Secondary active status effect bitmasks (`FlatActor::effects2: u64`) ----
pub const EFF2_COVERING_ALLY: u64 = 1 << 0;
pub const EFF2_FEINT_GUARD: u64 = 1 << 1;
pub const EFF2_FEINT_HASTE: u64 = 1 << 2;
pub const EFF2_PALE_ROT_REGEN: u64 = 1 << 3;
pub const EFF2_PALE_DEATH_BURST: u64 = 1 << 4;
pub const EFF2_HYENA_POTION: u64 = 1 << 5;
pub const EFF2_NINE_LIVES_BUFF: u64 = 1 << 6;
pub const EFF2_PALE_CORPSE_POISON: u64 = 1 << 7;
pub const EFF2_SPIDER_POISON: u64 = 1 << 8;
pub const EFF2_BEARDED_BLADE: u64 = 1 << 9;
pub const EFF2_FOLLOW_UP: u64 = 1 << 10;
pub const EFF2_STEADY_BRACE_BROKEN: u64 = 1 << 11;
pub const EFF2_ANGLER_NET_6AP: u64 = 1 << 12;
pub const EFF2_LINDWURM_FLAG: u64 = 1 << 13;
pub const EFF2_NON_PLAYER_CTRL: u64 = 1 << 14;
pub const EFF2_IMM_FIRE: u64 = 1 << 15;

// ---- Category 2-4 Tactical & Monster Capability Bitmask (`FlatActor::tac_abil_mask: u64`) ----
pub const TAC_HOOK_SHIELD: u64 = 1 << 0;
pub const TAC_SM_TACKLE: u64 = 1 << 1;
pub const TAC_SM_STANCE_HS: u64 = 1 << 2;
pub const TAC_SM_STANCE_RG: u64 = 1 << 3;
pub const TAC_SM_STANCE_MH: u64 = 1 << 4;
pub const TAC_RF_COMMAND: u64 = 1 << 5;
pub const TAC_RF_ENCOURAGE: u64 = 1 << 6;
pub const TAC_BGP_DISCERNING: u64 = 1 << 7;
pub const TAC_BGP_SEAL_VANGUARD: u64 = 1 << 8;
pub const TAC_RF_BLITZKRIEG: u64 = 1 << 9;
pub const TAC_RF_ONSLAUGHT: u64 = 1 << 10;
pub const TAC_BGP_HUNTING_HOUR: u64 = 1 << 11;
pub const TAC_VOICE_DAVKUL: u64 = 1 << 12;
pub const TAC_BETWEEN_EYES: u64 = 1 << 13;
pub const TAC_CHEAP_TRICK: u64 = 1 << 14;
pub const TAC_RF_SPRINT: u64 = 1 << 15;
pub const TAC_TAUNT: u64 = 1 << 16;
pub const TAC_FALCON: u64 = 1 << 17;
pub const TAC_MUSHROOMS: u64 = 1 << 18;
pub const TAC_ANTIDOTE: u64 = 1 << 19;
pub const TAC_ADJUST_ARMOR: u64 = 1 << 20;
pub const TAC_BREAK_ALLY_FREE: u64 = 1 << 21;
pub const TAC_WAKE_ALLY: u64 = 1 << 22;
pub const TAC_BANDAGE_ALLY: u64 = 1 << 23;
pub const TAC_MON_HEX: u64 = 1 << 24;
pub const TAC_MON_CHARM: u64 = 1 << 25;
pub const TAC_MON_FEAST: u64 = 1 << 26;
pub const TAC_MON_SWALLOW: u64 = 1 << 27;
pub const TAC_MON_SERPENT_HOOK: u64 = 1 << 28;
pub const TAC_MON_GROW_SHIELD: u64 = 1 << 29;
pub const TAC_MON_TAIL_SLAM: u64 = 1 << 30;
pub const TAC_RF_GAIN_GROUND: u64 = 1 << 31;
pub const TAC_RF_MOVE_UNDER_COVER: u64 = 1 << 32;
pub const TAC_ADJUST_ARMOR_ALLY: u64 = 1 << 33;
pub const TAC_BGP_FEINT: u64 = 1 << 34;
pub const TAC_SM_KICK: u64 = 1 << 35;
pub const TAC_BGP_SEAL_CENTER: u64 = 1 << 36;
pub const TAC_BGP_SEAL_SHADOW: u64 = 1 << 37;
pub const TAC_BGP_SEAL_ANY: u64 = TAC_BGP_SEAL_VANGUARD | TAC_BGP_SEAL_CENTER | TAC_BGP_SEAL_SHADOW;
pub const TAC_BGP_SEAL: u64 = TAC_BGP_SEAL_ANY;
pub const TAC_SB_HEAL: u64 = 1 << 38;
pub const TAC_SB_MIRACLE: u64 = 1 << 39;
pub const TAC_MARROW_PASTE: u64 = 1 << 40;
pub const TAC_ANCESTRAL_SUMMONS: u64 = 1 << 41;
pub const TAC_CRUS_SANCTIFY: u64 = 1 << 42;
pub const TAC_CRUS_HOLY_SMITE: u64 = 1 << 43;
pub const TAC_CRUS_INDICTMENT: u64 = 1 << 44;
pub const TAC_CRUS_REDEMPTION: u64 = 1 << 45;
pub const TAC_CRUS_BLESSING: u64 = 1 << 46;
pub const TAC_CRUS_INSPIRATION: u64 = 1 << 47;
pub const TAC_CRUS_MERCY: u64 = 1 << 48;
pub const TAC_CRUS_CLEANSE: u64 = 1 << 49;
pub const TAC_CRUS_FLAGELLATE: u64 = 1 << 50;
pub const TAC_RF_BEARDED_BLADE: u64 = 1 << 51;
pub const TAC_RF_FOLLOW_UP: u64 = 1 << 52;
pub const TAC_RF_NET_PULL: u64 = 1 << 53;
pub const TAC_MON_TAIL_SLAM_BIG: u64 = 1 << 54;
pub const TAC_MON_TAIL_SLAM_SPLIT: u64 = 1 << 55;
pub const TAC_MON_TAIL_SLAM_ZOC: u64 = 1 << 56;
pub const TAC_MON_TAIL_SLAM_ANY: u64 = TAC_MON_TAIL_SLAM | TAC_MON_TAIL_SLAM_BIG | TAC_MON_TAIL_SLAM_SPLIT;
pub const TAC_CRUS_ANY: u64 = TAC_CRUS_SANCTIFY
    | TAC_CRUS_HOLY_SMITE
    | TAC_CRUS_INDICTMENT
    | TAC_CRUS_REDEMPTION
    | TAC_CRUS_BLESSING
    | TAC_CRUS_INSPIRATION
    | TAC_CRUS_MERCY
    | TAC_CRUS_CLEANSE
    | TAC_CRUS_FLAGELLATE
    | TAC_ANCESTRAL_SUMMONS;

// ---- Alchemy Bomb & Flask Bitmask (`FlatActor::bomb_mask: u8`) ----
pub const BOMB_FIRE: u8 = 1 << 0;
pub const BOMB_DAZE: u8 = 1 << 1;
pub const BOMB_SMOKE: u8 = 1 << 2;
pub const BOMB_ACID: u8 = 1 << 3;
pub const BOMB_HOLY: u8 = 1 << 4;
pub const BOMB_SLING_RANGE: u8 = 1 << 5;
pub const BOMB_IN_BAG: u8 = 1 << 6;
pub const BOMB_ANY_MASK: u8 = BOMB_FIRE | BOMB_DAZE | BOMB_SMOKE | BOMB_ACID | BOMB_HOLY;

// ---- Actor skill capability bitmasks (u64) ----
pub const SK_PRIMARY_MELEE: u64 = 1 << 0;
pub const SK_PRIMARY_RANGED: u64 = 1 << 1;
pub const SK_AIMED_SHOT: u64 = 1 << 2;
pub const SK_RELOAD: u64 = 1 << 3;
pub const SK_STUN: u64 = 1 << 4;         // knock_out / strike_down
pub const SK_DISARM: u64 = 1 << 5;       // whip disarm (5 AP, r=1..3)
pub const SK_THROW_NET: u64 = 1 << 6;    // throw_net (5 AP, r=1..2)
pub const SK_KNOCK_BACK: u64 = 1 << 7;   // knock_back / repel / shield_bash / pummel
pub const SK_HOOK: u64 = 1 << 8;         // billhook pull
pub const SK_SHIELDWALL: u64 = 1 << 9;
pub const SK_SPEARWALL: u64 = 1 << 10;
pub const SK_INDOMITABLE: u64 = 1 << 11;
pub const SK_ADRENALINE: u64 = 1 << 12;
pub const SK_ROTATION: u64 = 1 << 13;
pub const SK_RECOVER: u64 = 1 << 14;
pub const SK_TAKE_AIM: u64 = 1 << 15;
pub const SK_DECAPITATE: u64 = 1 << 16;
pub const SK_AOE_SWEEP: u64 = 1 << 17;   // shatter / swing / split / sweep
pub const SK_FLING_BACK: u64 = 1 << 18;
pub const SK_WEB: u64 = 1 << 19;
pub const SK_RAISE_UNDEAD: u64 = 1 << 20;
pub const SK_SUMMON_SKEL: u64 = 1 << 21;
pub const SK_SUMMON_ZOMBIE: u64 = 1 << 22;
pub const SK_CORPSE_EXP: u64 = 1 << 23;
pub const SK_SPIDER_BITE: u64 = 1 << 24;
pub const SK_HYENA_BITE: u64 = 1 << 25;
pub const SK_PALE_WEAKEN: u64 = 1 << 26;
pub const SK_POSSESS: u64 = 1 << 27;
pub const SK_CURSE_AGES: u64 = 1 << 28;
pub const SK_INFUSE: u64 = 1 << 29;
pub const SK_FLESH_REFORGE: u64 = 1 << 30;
pub const SK_UNLEASH_LICH: u64 = 1 << 31;
pub const SK_FOOTWORK: u64 = 1 << 32;
pub const SK_ARROW_KNEE: u64 = 1 << 33;
pub const SK_COVER_ALLY: u64 = 1 << 34;
pub const SK_RIPOSTE: u64 = 1 << 35;
pub const SK_SHIELD_BASH: u64 = 1 << 36;
pub const SK_SPLIT_SHIELD: u64 = 1 << 37;
pub const SK_POCKET_SAND: u64 = 1 << 38;
pub const SK_RALLY: u64 = 1 << 39;
pub const SK_BGP_RAISE: u64 = 1 << 40;
pub const SK_THROW_DIRT: u64 = 1 << 41;
pub const SK_REPEL: u64 = 1 << 42;
pub const SK_PUMMEL: u64 = 1 << 43;
pub const SK_PASSING_STEP: u64 = 1 << 44;
pub const SK_HOLD_STEADY: u64 = 1 << 45;
pub const SK_SHAMAN_ROOT: u64 = 1 << 46;
pub const SK_INSECTS: u64 = 1 << 47;
pub const SK_GOBLIN_WHIP: u64 = 1 << 48;
pub const SK_FIRE_HANDGONNE: u64 = 1 << 49;
pub const SK_FIRE_MORTAR: u64 = 1 << 50;
pub const SK_LOAD_MORTAR: u64 = 1 << 51;
pub const SK_PALE_CORPSE_SHOT: u64 = 1 << 52;
pub const SK_PALE_SOUL_STRIKE: u64 = 1 << 53;
pub const SK_PALE_SOUL_CHAIN: u64 = 1 << 54;
pub const SK_PALE_SOUL_BIND: u64 = 1 << 55;
pub const SK_PALE_NETHER_STEP: u64 = 1 << 56;
pub const SK_PALE_BANSHEE_WAIL: u64 = 1 << 57;
pub const SK_PALE_HORRIFIC_WAIL: u64 = 1 << 58;
pub const SK_PALE_GHOST_TOUCH: u64 = 1 << 59;
pub const SK_PUNCTURE: u64 = 1 << 60;
pub const SK_AOE_SPLIT: u64 = 1 << 61;       // split / rf_cleaving_split / split_axe / ignite_firelance
pub const SK_AOE_THRESH_REAP: u64 = 1 << 62; // thresh / round_swing / reap
pub const SK_JUGGERNAUT_CHARGE: u64 = 1 << 63; // rf_swordmaster_charge
pub const SK_MENTOR_MASK: u64 = SK_SUMMON_SKEL
    | SK_SUMMON_ZOMBIE
    | SK_RAISE_UNDEAD
    | SK_BGP_RAISE
    | SK_CORPSE_EXP
    | SK_CURSE_AGES
    | SK_PALE_WEAKEN
    | SK_INFUSE
    | SK_POSSESS
    | SK_FLESH_REFORGE
    | SK_PALE_SOUL_CHAIN
    | SK_PALE_SOUL_BIND;

// ---- Actor role / flag bitmasks (u32) ----
pub const FL_ALIVE: u32 = 1 << 0;
pub const FL_NON_COMBATANT: u32 = 1 << 1;
pub const FL_SUMMON: u32 = 1 << 2;
pub const FL_LICH: u32 = 1 << 3;
pub const FL_CHIEF: u32 = 1 << 4;
pub const FL_UNDEAD: u32 = 1 << 5;
pub const FL_SKELETON: u32 = 1 << 6;
pub const FL_BEAST: u32 = 1 << 7;
pub const FL_IS_2H: u32 = 1 << 8;
pub const FL_IS_RANGED: u32 = 1 << 9;
pub const FL_IS_BOW: u32 = 1 << 10;
pub const FL_IS_XBOW: u32 = 1 << 11;
pub const FL_IS_THROW: u32 = 1 << 12;
pub const FL_HAS_SHIELD: u32 = 1 << 13;
pub const FL_IS_LOADED: u32 = 1 << 14;
pub const FL_IMM_STUN: u32 = 1 << 15;
pub const FL_IMM_KB: u32 = 1 << 16;
pub const FL_IMM_ROOT: u32 = 1 << 17;
pub const FL_IMM_DISARM: u32 = 1 << 18;
pub const FL_IMM_BLEED: u32 = 1 << 19;
pub const FL_BAG_NET: u32 = 1 << 20;
pub const FL_BAG_WHIP: u32 = 1 << 21;
pub const FL_BAG_POLEARM: u32 = 1 << 22;
pub const FL_BAG_JAVELIN: u32 = 1 << 23;
pub const FL_BAG_1H_MELEE: u32 = 1 << 24;
pub const FL_HVT_CASTER: u32 = 1 << 25;   // Necromancer / Banshee / Ghost / Shaman / Priest
pub const FL_HVT_ELITE: u32 = 1 << 26;    // Champion / Fallen Hero / Executioner / Desert Devil / Unhold / Knight
pub const FL_IS_ZOMBIE: u32 = 1 << 27;
pub const FL_IS_ARMORED_UNHOLD: u32 = 1 << 28;
pub const FL_IS_GOBLIN: u32 = 1 << 29;
pub const FL_HAS_POLEARM_WEP: u32 = 1 << 30;
pub const FL_HAS_CLEAVER_WEP: u32 = 1 << 31;

// ---- Secondary Actor flags (flags2: u32) ----
pub const FL2_IMM_DAZE: u32 = 1 << 0;
pub const FL2_HAS_MACE_WEP: u32 = 1 << 1;
pub const FL2_HAS_HAMMER_WEP: u32 = 1 << 2;
pub const FL2_HAS_SWORD_WEP: u32 = 1 << 3;
pub const FL2_HAS_SPEAR_WEP: u32 = 1 << 4;
pub const FL2_HAS_FLAIL_WEP: u32 = 1 << 5;
pub const FL2_HAS_FIREARM: u32 = 1 << 6;
pub const FL2_HAS_DAGGER_WEP: u32 = 1 << 7;
pub const FL2_ZOMBIE_KNIGHT: u32 = 1 << 8;
pub const FL2_ZOMBIE_HERO: u32 = 1 << 9;
pub const FL2_HAS_SELF_RES: u32 = 1 << 10;
pub const FL2_SOUL_COLLECTIBLE: u32 = 1 << 11;
pub const FL2_SOULBOUND_CORPSE_SRC: u32 = 1 << 12;
pub const FL2_PALE_GHOST: u32 = 1 << 13;
pub const FL2_BAG_DAGGER: u32 = 1 << 14;
pub const FL2_BAG_THROW_AXE: u32 = 1 << 15;
pub const FL2_BAG_HANDGONNE: u32 = 1 << 16;
pub const FL2_HAS_OFFHAND_NET: u32 = 1 << 17;
pub const FL2_GAINED_DOUBLE_GRIP: u32 = 1 << 18;
pub const FL2_AOE_IS_REAP: u32 = 1 << 19;
pub const FL2_FENCING_SWORD: u32 = 1 << 20;
pub const FL2_HAS_UNLEASH_PET: u32 = 1 << 21;
pub const FL2_IS_ENEMY_GHOST: u32 = 1 << 22;
pub const FL2_IS_ORC_BERSERKER: u32 = 1 << 23;
pub const FL2_PUBLIC_VIS_ROUND: u32 = 1 << 24;
pub const FL2_HAS_CHARGE: u32 = 1 << 25;
pub const FL2_HAS_LINE_BREAKER: u32 = 1 << 26;
pub const FL2_HAS_WARCRY: u32 = 1 << 27;
pub const FL2_IS_PLAYER_AVATAR: u32 = 1 << 28;
pub const FL2_HAS_BANNER: u32 = 1 << 29;
pub const FL2_LIVE_SKILLS: u32 = 1 << 30;
pub const FL2_HAS_HORRIFIC_SCREAM: u32 = 1 << 31;

// ---- Gen 87/88 Protocol Version & Fixed-Size Zero-Heap SkillSlot ([SkillSlot; 16]) + BagWeaponSlot ([BagWeaponSlot; 2]) ----
pub const GEN87_PROTOCOL_VERSION: &str = "gen87.skillslot16_bag2_ebc3.v1";
pub const GEN88_PROTOCOL_VERSION: &str = "gen88.audit44.v1";
pub const MAX_SKILL_SLOTS: usize = 16;
pub const MAX_BAG_WEAPON_SLOTS: usize = 2;

// ---- Dynamic positional buff/terrain state bitflags (`FlatActor::pos_buff_state: u8`) ----
pub const POS_SWAMP_ROOT_BAKED: u8 = 1 << 0;
pub const POS_SWAMP_IMMUNE: u8 = 1 << 1;
pub const POS_LW_ROOT_BAKED: u8 = 1 << 2;
pub const POS_LW_ROOT_KNOWN: u8 = 1 << 3;

/// Apply Battle Brothers signed attribute multiplier (`val >= 0 -> floor(val * mult)`, `val < 0 -> floor(val / mult)`).
/// Keeps identity when `mult == 1.0` and prevents a `< 1.0` penalty from buffing negative defenses.
#[inline]
pub fn apply_pos_mult_f32(val: f32, mult: f32) -> f32 {
    if (mult - 1.0).abs() <= 1e-5 {
        val
    } else if val >= 0.0 {
        (val * mult + 1e-4).floor()
    } else {
        (val / mult + 1e-4).floor()
    }
}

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
pub const SSID_GHASTLY_TOUCH: u8 = 33;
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
    pub _pad: u16,
}

/// Extract universal secondary-attack modifier bitflags (`SEC_FL_*`) from an active skill ID.
#[inline]
pub fn sec_flags_from_sid(sid: &str) -> u16 {
    match sid {
        "actives.crush_armor" | "actives.demolish_armor" => SEC_FL_MIN10_ARMOR_ONLY | SEC_FL_BLUNT_DMG,
        "actives.lash" | "actives.rf_lash_pole" => SEC_FL_FORCE_HEAD | SEC_FL_IGNORE_RIPOSTE,
        "actives.hail" => SEC_FL_FORCE_HEAD | SEC_FL_CASCADE_3HIT | SEC_FL_IGNORE_RIPOSTE,
        "actives.deathblow" => SEC_FL_DEATHBLOW,
        "actives.lunge" | "actives.pale_rending_pounce" => SEC_FL_LUNGE,
        "actives.gash" | "actives.rupture" => SEC_FL_BLEED_GASH,
        "actives.rf_gouge" => SEC_FL_GOUGE,
        "actives.cascade" => SEC_FL_CASCADE_3HIT,
        "actives.throw_spear" => SEC_FL_SHIELD_BREAK,
        "actives.bgp_devastating_blow" => SEC_FL_DEVASTATING_BLOW,
        "actives.pound" => SEC_FL_DEEP_OR_POUND | SEC_FL_BLUNT_DMG,
        "actives.rf_deep_impact" => SEC_FL_DEEP_IMPACT | SEC_FL_BLUNT_DMG,
        "actives.knock_out" | "actives.strike_down" | "actives.rf_pummel" => SEC_FL_BLUNT_DMG,
        "actives.rf_sword_thrust" => SEC_FL_SWORD_THRUST,
        "actives.rf_flaming_arrows" => SEC_FL_FLAMING_ARROWS,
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
        _ => 0,
    }
}

/// Map canonical Battle Brothers / Reforged 0.9.3 / Pale Sovereign active skill ID to `SSID_*`.
#[inline]
pub fn ssid_from_name(sid: &str) -> u8 {
    match sid {
        "actives.aimed_shot" => SSID_AIMED_SHOT,
        "actives.reload_bolt" => SSID_RELOAD,
        "actives.reload_handgonne" => SSID_RELOAD_HANDGONNE,
        "actives.shieldwall" => SSID_SHIELDWALL,
        "actives.spearwall" => SSID_SPEARWALL,
        "actives.riposte" => SSID_RIPOSTE,
        "actives.indomitable" => SSID_INDOMITABLE,
        "actives.adrenaline" => SSID_ADRENALINE,
        "actives.recover" => SSID_RECOVER,
        "actives.rotation" | "actives.rf_dynamic_duo_shuffle" | "actives.barbarian_fury" => SSID_ROTATION,
        "actives.bgp_feint" => SSID_BGP_FEINT,
        "actives.footwork" => SSID_FOOTWORK,
        "actives.rally_the_troops" => SSID_RALLY,
        "actives.knock_out" | "actives.strike_down" | "actives.pale_heavy_stomp" => SSID_STUN,
        "actives.disarm" => SSID_DISARM,
        "actives.throw_net" => SSID_THROW_NET,
        "actives.rf_pocket_sand_skill" => SSID_POCKET_SAND,
        "actives.throw_dirt" | "actives.rf_throw_dirt" => SSID_THROW_DIRT,
        "actives.rf_bearded_blade" => SSID_RF_BEARDED_BLADE,
        "actives.rf_follow_up" => SSID_RF_FOLLOW_UP,
        "actives.rf_net_pull" => SSID_RF_NET_PULL,
        "actives.knock_back" | "actives.rf_swordmaster_kick" => SSID_KNOCK_BACK,
        "actives.repel" => SSID_REPEL,
        "actives.rf_pummel" => SSID_PUMMEL,
        "actives.rf_shield_bash" => SSID_SHIELD_BASH,
        "actives.split_shield" => SSID_SPLIT_SHIELD,
        "actives.hook" => SSID_HOOK,
        "actives.decapitate" => SSID_DECAPITATE,
        "actives.puncture" => SSID_PUNCTURE,
        "actives.shatter" | "actives.swing" | "actives.rf_cleaving_swing" | "actives.sweep"
        | "actives.thresh" | "actives.round_swing" | "actives.reap"
        | "actives.pale_arrow_rain" => SSID_AOE_SWEEP,
        "actives.bgp_devastating_sweep" => SSID_DEVASTATING_SWEEP,
        "actives.split" | "actives.rf_cleaving_split" | "actives.split_axe" | "actives.ignite_firelance" => SSID_AOE_SPLIT,
        "actives.charge" | "actives.unstoppable_charge" => SSID_CHARGE,
        "actives.rf_swordmaster_charge" | "actives.juggernaut_charge" | "actives.rf_juggernaut_charge" => SSID_SWORDMASTER_CHARGE,
        "actives.line_breaker" | "actives.rf_line_breaker" | "actives.rf_line_breaker_onslaught"
        | "actives.rf_swordmaster_push_through" | "actives.rf_swordmaster_push" => SSID_LINE_BREAKER,
        "actives.warcry" => SSID_WARCRY,
        "actives.fire_handgonne" => SSID_FIRE_HANDGONNE,
        "actives.fire_mortar" => SSID_FIRE_MORTAR,
        "actives.load_mortar" => SSID_LOAD_MORTAR,
        "actives.horrific_scream" => SSID_HORRIFIC_SCREAM,
        "actives.ghastly_touch" => SSID_GHASTLY_TOUCH,
        "actives.raise_undead" | "actives.bgp_necro_raise" => SSID_RAISE_UNDEAD,
        "actives.possess_undead" => SSID_POSSESS_UNDEAD,
        "actives.bgp_corpse_explosion" => SSID_CORPSE_EXPLOSION,
        "actives.bgp_necro_curse_of_ages" | "actives.bgp_curse_of_ages" => SSID_CURSE_AGES,
        "actives.bgp_necro_infusion" => SSID_NECRO_INFUSION,
        "actives.pale_summon_skeleton" | "actives.pale_summon_zombie" => SSID_PALE_SUMMON,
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
        | "actives.lash" | "actives.rf_lash_pole" | "actives.hail" | "actives.pound"
        | "actives.gash" | "actives.rf_gouge" | "actives.rupture" | "actives.rf_halberd_sunder"
        | "actives.rf_sword_thrust" | "actives.estoc_stab" | "actives.bgp_devastating_blow"
        | "actives.rf_deep_impact" | "actives.rf_flaming_arrows" | "actives.pale_rending_pounce" => SSID_SECONDARY_ATTACK,
        "actives.split_man" => SSID_SPLIT_MAN,
        "actives.rf_hook_shield" => SSID_HOOK_SHIELD,
        "actives.rf_swordmaster_tackle" => SSID_SM_TACKLE,
        "actives.rf_swordmaster_stance_half_swording" => SSID_SM_STANCE_HS,
        "actives.rf_swordmaster_stance_reverse_grip" => SSID_SM_STANCE_RG,
        "actives.rf_swordmaster_stance_meisterhau" => SSID_SM_STANCE_MH,
        "actives.rf_command" => SSID_RF_COMMAND,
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
        | "actives.unleash_armored_wardog" | "actives.unleash_hound" => SSID_UNLEASH_PET,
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
        "actives.tail_slam_big" => SSID_TAIL_SLAM_BIG,
        "actives.tail_slam_split" => SSID_TAIL_SLAM_SPLIT,
        "actives.tail_slam_zoc" => SSID_TAIL_SLAM_ZOC,
        "actives.shoot_bolt" | "actives.quick_shot" | "actives.sling_stone"
        | "actives.throw_javelin" | "actives.throw_axe" | "actives.throw_balls"
        | "actives.throw_spear" | "actives.shoot_stake" => SSID_PRIMARY_RANGED,
        "actives.slash" | "actives.thrust" | "actives.chop" | "actives.cleave" | "actives.bash"
        | "actives.hammer" | "actives.flail" | "actives.stab"
        | "actives.strike" | "actives.impale" | "actives.prong" | "actives.overhead_strike"
        | "actives.smite" | "actives.cudgel"
        | "actives.whip" | "actives.hyena_bite" | "actives.werewolf_bite"
        | "actives.zombie_bite" | "actives.spider_bite" | "actives.webknecht_bite"
        | "actives.rf_ethereal_bite" | "actives.rf_flail_pole" | "actives.cascade" => SSID_PRIMARY_MELEE,
        s if s.starts_with("actives.pale_") || s.starts_with("actives.bgp_") => SSID_PALE_SPECIAL,
        _ => SSID_NONE,
    }
}

pub const GHOST_PHASE_SHIFT: u16 = 1 << 0;
pub const GHOST_ETHEREAL_VEIL: u16 = 1 << 1;
pub const GHOST_GHASTLY_EDGE: u16 = 1 << 2;
pub const GHOST_SOUL_FEAR: u16 = 1 << 3;
pub const GHOST_SOUL_REND: u16 = 1 << 4;
pub const GHOST_REFORM: u16 = 1 << 5;
pub const GHOST_GRIEF_ECHO: u16 = 1 << 6;
pub const GHOST_COLD_PIERCE: u16 = 1 << 7;
pub const GHOST_MIST_WARD: u16 = 1 << 8;
pub const GHOST_VOID_DUALITY: u16 = 1 << 9;
pub const GHOST_WAILING: u16 = 1 << 10;

pub const FOLLOWER_BANSHEE: u8 = 1;
pub const FOLLOWER_EMBALMER: u8 = 2;
pub const FOLLOWER_EMBALMER_MASTER: u8 = 4;
pub const FOLLOWER_WIGHT: u8 = 8;
pub const FOLLOWER_BLOOD: u8 = 16;
pub const FOLLOWER_BLOOD_FEAST: u8 = 32;

// ---- Corpse tile bitflags (u8) ----
pub const CORPSE_PRESENT: u8 = 1 << 0;
pub const CORPSE_GUARD: u8 = 1 << 1;
pub const CORPSE_PALE_SHOT: u8 = 1 << 2;
pub const CORPSE_SOULBIND: u8 = 1 << 3;
pub const CORPSE_SELF_RES: u8 = 1 << 4;
pub const CORPSE_HIGH_WEP: u8 = 1 << 5;

/// Exact `pale_sovereign/souls.nut:9-45,188-209` collectible species whitelist.
#[inline]
pub fn is_soul_species_cls(cls: &str) -> bool {
    let base = cls.rsplit('/').next().unwrap_or(cls);
    if matches!(
        base,
        "rf_skeleton_heavy_elite"
            | "rf_skeleton_heavy_elite_bodyguard"
            | "rf_skeleton_medium_elite"
            | "rf_skeleton_medium_elite_polearm"
            | "skeleton_heavy_bodyguard"
            | "rf_skeleton_centurion"
            | "rf_skeleton_decanus"
            | "zombie_knight"
            | "zombie_knight_bodyguard"
            | "rf_zombie_hero"
            | "rf_zombie_hero_bodyguard"
            | "zombie_betrayer"
            | "zombie_boss"
            | "rf_draugr_hero"
            | "rf_draugr_huskarl"
            | "rf_draugr_huskarl_bodyguard"
            | "vampire"
            | "vampire_low"
            | "rf_vampire_lord"
            | "rf_skeleton_legatus"
            | "skeleton_boss"
            | "skeleton_priest"
            | "skeleton_lich"
            | "rf_draugr_shaman"
            | "orc_warlord"
            | "orc_berserker"
            | "rf_zombie_orc_warlord"
            | "rf_zombie_orc_berserker"
            | "barbarian_chosen"
            | "barbarian_champion"
            | "lindwurm"
            | "unhold"
            | "unhold_frost"
            | "unhold_bog"
            | "unhold_armored"
            | "unhold_frost_armored"
            | "schrat"
            | "alp"
            | "hexe"
            | "ghoul_high"
            | "swordmaster"
            | "rf_fencer"
            | "gladiator"
            | "executioner"
            | "desert_devil"
            | "assassin"
            | "desert_stalker"
            | "knight"
            | "hedge_knight"
            | "rf_knight_anointed"
            | "rf_marshal"
            | "direwolf_high"
            | "rf_hollenhund"
            | "hyena_high"
            | "trickster_god"
            | "kraken"
    ) {
        return true;
    }
    base.contains("vampire")
        || base.contains("zombie_hero")
        || base.contains("zombie_knight")
        || base.contains("skeleton_heavy_elite")
        || base.contains("skeleton_medium_elite")
}

/// Exact `pale_sovereign/soulbound.nut:5-93,183-199` Soulbound elite undead corpse class whitelist.
#[inline]
pub fn is_soulbound_cls(cls: &str) -> bool {
    let base0 = cls.rsplit('/').next().unwrap_or(cls);
    let base = base0.strip_prefix("bgp_undead_").unwrap_or(base0);
    matches!(
        base,
        "skeleton_heavy"
            | "skeleton_heavy_bodyguard"
            | "skeleton_heavy_polearm"
            | "rf_skeleton_heavy_elite"
            | "rf_skeleton_heavy_elite_bodyguard"
            | "rf_skeleton_medium_elite"
            | "rf_skeleton_medium_elite_polearm"
            | "rf_skeleton_legatus"
            | "rf_skeleton_centurion"
            | "rf_skeleton_decanus"
            | "zombie_knight"
            | "zombie_knight_bodyguard"
            | "rf_zombie_hero"
            | "rf_zombie_hero_bodyguard"
            | "rf_draugr_huskarl"
            | "rf_draugr_huskarl_bodyguard"
            | "rf_draugr_hero"
            | "skeleton_priest"
            | "rf_draugr_shaman"
            | "vampire"
            | "vampire_low"
            | "rf_vampire_lord"
    )
}

/// Fast SplitMix64 / Xorshift64* deterministic RNG (64-bit, zero heap, ~1 ns/call).
#[derive(Copy, Clone, Debug)]
pub struct FastRng {
    pub state: u64,
}

impl FastRng {
    #[inline]
    pub fn new(seed: u64) -> Self {
        Self {
            state: if seed == 0 { 0x9E37_79B9_7F4A_7C15 } else { seed },
        }
    }

    #[inline]
    pub fn next_u64(&mut self) -> u64 {
        let mut z = self.state.wrapping_add(0x9E37_79B9_7F4A_7C15);
        self.state = z;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    #[inline]
    pub fn randint(&mut self, lo: i32, hi: i32) -> i32 {
        if hi <= lo {
            return lo;
        }
        let span = (hi - lo + 1) as u64;
        lo + (self.next_u64() % span) as i32
    }

    #[inline]
    pub fn next_f32(&mut self) -> f32 {
        ((self.next_u64() >> 40) as f32) * (1.0 / 16777216.0)
    }
}

/// Immutable per-map hex topology shared via `Arc<FlatMap>` (never copied on state clone!).
#[derive(Clone, Debug)]
pub struct FlatMap {
    pub width: usize,
    pub height: usize,
    pub n_tiles: usize,
    pub is_night: bool,
    pub pos_x: [i16; MAX_TILES],
    pub pos_y: [i16; MAX_TILES],
    pub levels: [i8; MAX_TILES],
    pub tile_types: [u8; MAX_TILES],
    pub bad_terrain: [u8; MAX_TILES],
    pub static_blocked: [u8; MAX_TILES],
    pub blocks_los: [u8; MAX_TILES],
    pub hides_entity: [u8; MAX_TILES],
    pub neighbors: [[i16; 6]; MAX_TILES],
    pub dist_mat: Vec<u8>, // n_tiles * n_tiles flat BFS distances
}

impl FlatMap {
    #[inline]
    pub fn tile_dist(&self, t1: i16, t2: i16) -> i32 {
        if t1 < 0 || t2 < 0 {
            return 99;
        }
        let i1 = t1 as usize;
        let i2 = t2 as usize;
        if i1 >= self.n_tiles || i2 >= self.n_tiles {
            return 99;
        }
        // Exact O(1) Battle Brothers even-q hex axial distance (0 heap, 100% bit-exact with BFS!)
        let x1 = self.pos_x[i1] as i32;
        let y1 = self.pos_y[i1] as i32;
        let x2 = self.pos_x[i2] as i32;
        let y2 = self.pos_y[i2] as i32;
        let dq = x1 - x2;
        let dr = (y1 - (x1 >> 1)) - (y2 - (x2 >> 1));
        (dq.abs() + dr.abs() + (dq + dr).abs()) >> 1
    }

    #[inline]
    pub fn precompute_dist_mat(&mut self) {
        // No-op: `tile_dist` now uses exact O(1) even-q axial distance (eliminates ~15ms 1024x1024 BFS!)
    }
}

/// Compact `Copy` actor state (~216 bytes, zero pointers/heap allocations).
#[derive(Copy, Clone, Debug)]
pub struct FlatActor {
    pub uid: u16,
    pub side: u8,
    pub orig_side: u8,
    pub tile: i16,
    pub flags: u32,
    pub flags2: u32,
    pub perks: u64,
    pub perks2: u64,
    pub effects: u64,
    pub effects2: u64,
    pub skills: u64,

    // Core combat stats
    pub hp: i16,
    pub hp_max: i16,
    pub fat: i16,
    pub fat_max: i16,
    pub fat_rec: i16,
    pub ap: i16,
    pub ap_max: i16,
    pub body_arm: i16,
    pub body_arm_max: i16,
    pub head_arm: i16,
    pub head_arm_max: i16,
    pub sh_cond: i16,
    pub sh_mdef: i16,
    pub sh_rdef: i16,

    pub msk: i16,
    pub rsk: i16,
    pub mdef: i16,
    pub rdef: i16,
    pub base_mdef: i16,
    pub base_rdef: i16,
    pub r1_msk_unbaked: f32,
    pub r1_rsk_unbaked: f32,
    pub r1_mdef_unbaked: f32,
    pub r1_rdef_unbaked: f32,
    pub r1_dodge_bonus: i16,
    pub r1_sh_mdef: i16,
    pub r1_sh_rdef: i16,
    pub r1_init_base: i16,
    pub brav: i16,
    pub init: i16,
    pub base_init: i16,
    pub dmg_min: i16,
    pub dmg_max: i16,
    pub pri_ap: i8,
    pub pri_fat: i8,
    pub pri_min_r: i8,
    pub pri_max_r: i8,
    pub pri_hit_b: i8,
    pub pri_dist_pen: i8,
    pub pri_use_sh: u8,
    pub pri_is_wep: u8,
    pub pri_is_pierce: u8,
    pub pri_is_overhead: u8,
    pub pri_is_split_man: u8,
    pub pri_is_cascade: bool,
    pub pri_is_axe_chop: u8,
    pub acc_add: i8,
    pub off_ri: i8,
    pub def_ri: i8,
    pub bonus_ra: i8,
    pub aff_reach: u8,
    pub ammo: i8,

    pub arm_mult: f32,
    pub dir_mult: f32,
    pub dmg_reg_mult: f32,
    pub dmg_tot_mult: f32,
    pub melee_mult: f32,
    pub ranged_mult: f32,
    pub dir_add: f32,
    pub dir_melee_add: f32,
    pub dir_ranged_add: f32,
    pub recv_tot: f32,
    pub recv_reg: f32,
    pub recv_arm: f32,
    pub recv_melee: f32,
    pub recv_ranged: f32,
    pub head_chance: i16,
    pub head_mult: f32,
    pub nimble_hp: f32,
    pub nimble_arm: f32,
    pub poise_hp: f32,
    pub poise_arm: f32,
    pub surr_bonus: f32,
    pub surr_def: f32,
    pub soften_blows_used: u8,
    pub turn_started: u8,

    // Dynamic turn/status counters
    pub morale: i8,
    pub vision: i8,
    pub reach: i8,
    pub ideal_range: i8,
    pub tiles_moved: i8,
    pub used_skill: u8,
    pub wait_spent: u8,
    pub waited_last_round: u8,
    pub decisive_stacks: u8,
    pub is_turn_done: u8,
    pub berserk_spent: u8,
    pub quick_hands_spent: u8,
    pub stun_turns: i8,
    pub disarm_turns: i8,
    pub distracted_turns: i8,
    pub daze_turns: i8,
    pub stagger_turns: i8,
    pub poison_turns: i8,
    pub bleed_stacks: i8,
    pub bleed_turns: i8,
    pub overwhelm_stacks: i8,
    pub fa_stacks: i8,
    pub kf_turns: i8,
    pub reach_adv_stacks: i8,
    pub nine_lives_used: u8,
    pub will: i16,
    pub possessed_turns: i8,
    pub infusion_turns: i8,
    pub curse_turns: i8,
    pub prey_turns: i8,
    pub knee_arrow_turns: i8,
    pub pale: PaleCombatState,
    pub weaken_cast_round: u16,
    pub weaken_ap: i8,
    pub weaken_fat: i8,
    pub weaken_range: i8,
    pub weaken_aoe: bool,
    pub weaken_turns: i8,
    pub weaken_penalty: i8,
    pub wight_order: bool,
    pub base_reach: i8,
    pub base_stamina: i16,
    pub tgt_attr: f32,
    pub sh_dmg: i16,
    pub bone_arm_pool: i16,
    pub bone_thorns: i16,
    pub possess_will: i16,
    pub raise_ap: i8,
    pub raise_fat: i8,
    pub raise_range: i8,
    pub reforge_ap: i8,
    pub reforge_fat: i8,
    pub reforge_range: i8,
    pub hit_enemies_mask: u64,
    pub exploit_mask: u64,
    pub injury_count: u8,
    pub unlife_used: u8,
    pub head_hunter_ready: u8,
    pub spear_mastery_spent: u8,
    pub battle_flow_spent: u8,
    pub sanguinary_uses: u8,
    pub bloodlust_stacks: u8,
    pub si_miss_stacks: u8,
    pub si_hit_stacks: u8,
    pub tempo_stacks: u8,
    pub tempo_ap_bonus: i8,
    pub vigilant_ap_bonus: i8,
    pub rattled_turns: i8,
    pub hold_steady_turns: i8,
    pub insects_turns: i8,
    pub undead_poison_turns: i8,
    pub from_all_sides_stacks: u8,
    pub whirling_death_stacks: u8,
    pub passing_step_ready: u8,
    pub bleed_added_this_turn: u8,
    pub mortar_loaded: u8,
    pub mortar_target_tile: i16,
    pub faction: u8,
    pub xp_val: i16,
    pub possess_ap: i8,
    pub possess_fat: i8,
    pub possess_range: i8,
    pub hook_ap: i8,
    pub hook_fat: i8,
    pub cshot_fat: i8,
    pub pocket_sand_uses: u8,
    pub puncture_ap: i8,
    pub puncture_fat: i8,
    pub berserk_rage_stacks: u8,
    pub skill_slots: [SkillSlot; MAX_SKILL_SLOTS],
    pub n_skill_slots: u8,
    pub bag_weapons: [BagWeaponSlot; MAX_BAG_WEAPON_SLOTS],
    pub n_bag_weapons: u8,
    pub mv_ap: [u8; 3],
    pub mv_fat: [u8; 3],
    pub live_tiles_moved_at_root: u8,
    pub live_spear_zero_baked: u8,
    pub pos_buff_state: u8,
    pub bomb_mask: u8,
    pub tac_abil_mask: u64,
    pub sm_stance: u8,
    pub hex_link_uid: i8,
    pub charm_turns: i8,
    pub nach_tier: u8,
    pub swallowed_uid: i8,
    pub discerning_uses_left: u8,
    pub sb_heal_charges: u8,
    pub ijug_dmg: u8,
    pub minion_hp_regen: u8,
    pub minion_arm_regen: u8,
    pub crus_turns: u8,
    // Gen 88 Stage 1: Exact physics, remaining turns, bidirectional links & cross-request re-search state
    pub adrenaline_turns: i8,
    pub curse_decay: i8,
    pub hex_turns: i8,
    pub charmed_by_uid: i16,
    pub onslaught_rounds: i8,
    pub cheap_trick_spent: u8,
    pub tempo_carry_over: u8,
    pub tempo_fat_stacks: u8,
    pub tempo_last_skill_seq: u32,
    pub tempo_hit_mask_seq: u64,
    pub hh_last_skill_seq: u32,
    pub sanguinary_last_seq: u32,
    pub death_burst_used: u8,
    pub bleed_ticked_round: u16,
    pub devastating_cd_until: u16,
    pub deep_impact_pct: u8,
    pub cover_ally_uid: i16,
    pub covered_by_uid: i16,
    pub move_under_cover_ready: u8,
    pub gain_ground_tiles: [i16; 8],
    pub n_gain_ground_tiles: u8,
    pub hook_last_target_uid: i16,
    pub hook_ap_refund_used: u8,
    pub feint_haste_round: u16,
    pub master_uid: i16,
    pub fly_swarm_root_k: u8,
    pub nine_lives_buff_turns: i8,
    // Gen 88 Round 2/3 & Round 4 audit fields
    pub corpse_poison_turns: i8,
    pub spider_poison_turns: i8,
    pub spider_poison_stacks: u8,
    pub spider_poison_ticked_round: u16,
    pub neg_status_dur: i8,
    pub sweeping_targets_mask: u64,
    pub follow_up_procs: u8,
    pub follow_up_proccer_seq: u32,
    pub bolster_last_seq: u32,
    pub rebuke_last_seq: u32,
    pub rattle_last_seq: u32,
    pub rattle_hit_mask_seq: u64,
    pub fas_last_seq: u32,
    pub fas_hit_mask_seq: u64,
    // Gen 88 Round 4 review-closure fields (#39, #48, #52, #60)
    pub slot_dmg_meta: [u8; MAX_SKILL_SLOTS],
    pub spider_coat_attacks: u8,
    pub spider_poison_unticked: u8,
    pub passing_step_cfg: u8,
}

impl Default for FlatActor {
    fn default() -> Self {
        Self {
            uid: 0,
            side: 0,
            orig_side: 0,
            tile: -1,
            flags: 0,
            flags2: 0,
            perks: 0,
            perks2: 0,
            effects: 0,
            effects2: 0,
            skills: 0,
            hp: 0,
            hp_max: 1,
            fat: 0,
            fat_max: 100,
            fat_rec: 15,
            ap: 9,
            ap_max: 9,
            body_arm: 0,
            body_arm_max: 0,
            head_arm: 0,
            head_arm_max: 0,
            sh_cond: 0,
            sh_mdef: 0,
            sh_rdef: 0,
            msk: 50,
            rsk: 40,
            mdef: 5,
            rdef: 5,
            base_mdef: 5,
            base_rdef: 5,
            r1_msk_unbaked: 50.0,
            r1_rsk_unbaked: 40.0,
            r1_mdef_unbaked: 5.0,
            r1_rdef_unbaked: 5.0,
            r1_dodge_bonus: 0,
            r1_sh_mdef: 0,
            r1_sh_rdef: 0,
            r1_init_base: 100,
            brav: 50,
            init: 100,
            base_init: 100,
            dmg_min: 20,
            dmg_max: 30,
            pri_ap: 4,
            pri_fat: 10,
            pri_min_r: 1,
            pri_max_r: 1,
            pri_hit_b: 0,
            pri_dist_pen: 0,
            pri_use_sh: 1,
            pri_is_wep: 1,
            pri_is_pierce: 0,
            pri_is_overhead: 0,
            pri_is_split_man: 0,
            pri_is_cascade: false,
            pri_is_axe_chop: 0,
            acc_add: 0,
            off_ri: 0,
            def_ri: 0,
            bonus_ra: 0,
            aff_reach: 1,
            ammo: 0,
            arm_mult: 1.0,
            dir_mult: 0.25,
            dmg_reg_mult: 1.0,
            dmg_tot_mult: 1.0,
            melee_mult: 1.0,
            ranged_mult: 1.0,
            dir_add: 0.0,
            dir_melee_add: 0.0,
            dir_ranged_add: 0.0,
            recv_tot: 1.0,
            recv_reg: 1.0,
            recv_arm: 1.0,
            recv_melee: 1.0,
            recv_ranged: 1.0,
            head_chance: 25,
            head_mult: 1.5,
            nimble_hp: 1.0,
            nimble_arm: 1.0,
            poise_hp: 1.0,
            poise_arm: 1.0,
            surr_bonus: 5.0,
            surr_def: 0.0,
            soften_blows_used: 0,
            turn_started: 0,
            morale: MORALE_STEADY,
            vision: 7,
            reach: 6,
            ideal_range: 1,
            tiles_moved: 0,
            used_skill: 0,
            wait_spent: 0,
            waited_last_round: 0,
            decisive_stacks: 0,
            is_turn_done: 0,
            berserk_spent: 0,
            quick_hands_spent: 0,
            stun_turns: 0,
            disarm_turns: 0,
            distracted_turns: 0,
            daze_turns: 0,
            stagger_turns: 0,
            poison_turns: 0,
            bleed_stacks: 0,
            bleed_turns: 0,
            overwhelm_stacks: 0,
            fa_stacks: 0,
            kf_turns: 0,
            reach_adv_stacks: 0,
            nine_lives_used: 0,
            will: 60,
            possessed_turns: 0,
            infusion_turns: 0,
            curse_turns: 0,
            prey_turns: 0,
            knee_arrow_turns: 0,
            pale: PaleCombatState::default(),
            weaken_cast_round: u16::MAX,
            weaken_ap: 5,
            weaken_fat: 12,
            weaken_range: 5,
            weaken_aoe: false,
            weaken_turns: 0,
            weaken_penalty: 0,
            wight_order: false,
            base_reach: 2,
            base_stamina: 100,
            tgt_attr: 1.0,
            sh_dmg: 24,
            bone_arm_pool: 0,
            bone_thorns: 0,
            possess_will: 0,
            raise_ap: 3,
            raise_fat: 14,
            raise_range: 99,
            reforge_ap: 4,
            reforge_fat: 15,
            reforge_range: 5,
            hit_enemies_mask: 0,
            exploit_mask: 0,
            injury_count: 0,
            unlife_used: 0,
            head_hunter_ready: 0,
            spear_mastery_spent: 0,
            battle_flow_spent: 0,
            sanguinary_uses: 2,
            bloodlust_stacks: 0,
            si_miss_stacks: 0,
            si_hit_stacks: 0,
            tempo_stacks: 0,
            tempo_ap_bonus: 0,
            vigilant_ap_bonus: 0,
            rattled_turns: 0,
            hold_steady_turns: 0,
            insects_turns: 0,
            undead_poison_turns: 0,
            from_all_sides_stacks: 0,
            whirling_death_stacks: 0,
            passing_step_ready: 0,
            bleed_added_this_turn: 0,
            mortar_loaded: 0,
            mortar_target_tile: -1,
            faction: 0,
            xp_val: 200,
            possess_ap: 4,
            possess_fat: 16,
            possess_range: 99,
            hook_ap: 5,
            hook_fat: 19,
            cshot_fat: 20,
            pocket_sand_uses: 0,
            puncture_ap: 4,
            puncture_fat: 20,
            berserk_rage_stacks: 0,
            skill_slots: [SkillSlot::default(); MAX_SKILL_SLOTS],
            n_skill_slots: 0,
            bag_weapons: [BagWeaponSlot::default(); MAX_BAG_WEAPON_SLOTS],
            n_bag_weapons: 0,
            mv_ap: [2, 3, 4],
            mv_fat: [4, 6, 14],
            live_tiles_moved_at_root: 0,
            live_spear_zero_baked: 0,
            pos_buff_state: 0,
            bomb_mask: 0,
            tac_abil_mask: 0,
            sm_stance: 0,
            hex_link_uid: -1,
            charm_turns: 0,
            nach_tier: 0,
            swallowed_uid: -1,
            discerning_uses_left: 0,
            sb_heal_charges: 0,
            ijug_dmg: 0,
            minion_hp_regen: 0,
            minion_arm_regen: 0,
            crus_turns: 0,
            adrenaline_turns: 0,
            curse_decay: 0,
            hex_turns: 0,
            charmed_by_uid: -1,
            onslaught_rounds: 0,
            cheap_trick_spent: 0,
            tempo_carry_over: 0,
            tempo_fat_stacks: 0,
            tempo_last_skill_seq: 0,
            tempo_hit_mask_seq: 0,
            hh_last_skill_seq: 0,
            sanguinary_last_seq: 0,
            death_burst_used: 0,
            bleed_ticked_round: 0,
            devastating_cd_until: 0,
            deep_impact_pct: 100,
            cover_ally_uid: -1,
            covered_by_uid: -1,
            move_under_cover_ready: 0,
            gain_ground_tiles: [-1; 8],
            n_gain_ground_tiles: 0,
            hook_last_target_uid: -1,
            hook_ap_refund_used: 0,
            feint_haste_round: 0,
            master_uid: -1,
            fly_swarm_root_k: 0,
            nine_lives_buff_turns: 0,
            corpse_poison_turns: 0,
            spider_poison_turns: 0,
            spider_poison_stacks: 0,
            spider_poison_ticked_round: 0,
            neg_status_dur: 0,
            sweeping_targets_mask: 0,
            follow_up_procs: 0,
            follow_up_proccer_seq: 0,
            bolster_last_seq: 0,
            rebuke_last_seq: 0,
            rattle_last_seq: 0,
            rattle_hit_mask_seq: 0,
            fas_last_seq: 0,
            fas_hit_mask_seq: 0,
            slot_dmg_meta: [0; MAX_SKILL_SLOTS],
            spider_coat_attacks: 0,
            spider_poison_unticked: 0,
            passing_step_cfg: PSCFG_DEFAULT,
        }
    }
}

#[derive(Copy, Clone, Debug, Default)]
pub struct PaleCombatState {
    pub traits: u16,
    pub ward: u8,
    pub nether_round: i16,
    pub banshee_used: bool,
    pub banshee_veil_round: i16,
    pub phase_turns: u8,
    pub phase_round: i16,
    pub ether_stacks: u8,
    pub ether_hit: bool,
    pub reform_spent: bool,
    pub mist_round: u16,
    pub shaken_stacks: u8,
    pub chill_turns: u8,
    pub malaise: bool,
    pub numb_turns: u8,
    pub followers: u8,
    pub wight_adjacency_at_capture: u8,
}

impl PaleCombatState {
    fn from_json(v: &Value) -> Self {
        let field = |name: &str| v[name].as_i64().unwrap_or(0);
        let used_round = |name: &str| v[name].as_i64().unwrap_or(-1).clamp(-1, i16::MAX.into()) as i16;
        let traits = [
            (GHOST_PHASE_SHIFT, v["gPhase"].is_number()),
            (GHOST_ETHEREAL_VEIL, v["gEther"].is_number()),
            (GHOST_GHASTLY_EDGE, field("gEdge") != 0),
            (GHOST_SOUL_FEAR, field("gFear") != 0),
            (GHOST_SOUL_REND, field("gRend") != 0),
            (GHOST_REFORM, field("gReform") != 0),
            (GHOST_GRIEF_ECHO, field("gGrief") != 0),
            (GHOST_COLD_PIERCE, field("gCold") != 0),
            (GHOST_MIST_WARD, v["gMist"].is_number()),
            (GHOST_VOID_DUALITY, field("gVoid") != 0),
            (GHOST_WAILING, field("gWailing") != 0),
        ].into_iter().fold(0, |mask, (bit, enabled)| mask | if enabled { bit } else { 0 });
        Self {
            traits,
            ward: field("gWard").clamp(0, 3) as u8,
            nether_round: used_round("gStepUsed"),
            banshee_used: field("gBansheeUsed") != 0,
            banshee_veil_round: used_round("gVeilUsed"),
            phase_turns: field("gPhase").clamp(0, 2) as u8,
            phase_round: used_round("gPhaseUsed"),
            ether_stacks: field("gEther").clamp(0, 3) as u8,
            ether_hit: field("gEtherHit") != 0,
            reform_spent: field("gReform") == 2,
            mist_round: field("gMist").clamp(1, i16::MAX.into()) as u16,
            shaken_stacks: field("gShaken").clamp(0, 64) as u8,
            chill_turns: field("gChill").clamp(0, 2) as u8,
            malaise: field("gMalaise") != 0,
            numb_turns: field("gNumb").clamp(0, 20) as u8,
            followers: field("flwFlags").clamp(0, 63) as u8,
            wight_adjacency_at_capture: 0,
        }
    }

    pub fn chill_mult(&self) -> f32 {
        1.0 - 0.15 * f32::from(self.chill_turns)
    }

    pub fn melee_defense_modifier(&self) -> f32 {
        3.0 * f32::from(self.ether_stacks) - 5.0 * f32::from(self.shaken_stacks)
    }
}

impl FlatActor {
    pub fn is_pale_ghost(&self) -> bool {
        self.flags2 & FL2_PALE_GHOST != 0
    }

    /// Indestructible siege engine (`cls == "mortar"`, 9999 HP/Armor): shoots on its own turn
    /// while allied Southern troops live, but cannot be targeted and does not keep battle alive.
    #[inline]
    pub fn is_immobile_mortar(&self) -> bool {
        (self.skills & SK_FIRE_MORTAR) != 0 && self.hp_max >= 2000
    }

    /// Units inherently unaffected by `terrain.swamp` (-25% MSk/MDef/RDef): ghosts, pale ghosts, immobile mortars.
    #[inline]
    pub fn is_natural_swamp_immune(&self) -> bool {
        (self.effects & EFF_GHOST_RACIAL) != 0
            || (self.flags2 & (FL2_PALE_GHOST | FL2_IS_ENEMY_GHOST)) != 0
            || self.is_immobile_mortar()
    }

    /// Initialize `POS_SWAMP_ROOT_BAKED` / `POS_SWAMP_IMMUNE` from root tile + optional live tags (`inSwp`, `immSwp`).
    #[inline]
    pub fn init_swamp_state(&mut self, on_swamp_tile: bool, opt_in_swp: Option<bool>, opt_imm_swp: Option<bool>) {
        self.pos_buff_state &= !(POS_SWAMP_ROOT_BAKED | POS_SWAMP_IMMUNE);
        if opt_in_swp == Some(true) {
            self.pos_buff_state |= POS_SWAMP_ROOT_BAKED;
            return;
        }
        let inferred_imm = opt_imm_swp.unwrap_or(false)
            || self.is_natural_swamp_immune()
            || (on_swamp_tile && opt_in_swp == Some(false));
        if inferred_imm {
            self.pos_buff_state |= POS_SWAMP_IMMUNE;
        } else if opt_in_swp.is_none() && on_swamp_tile {
            self.pos_buff_state |= POS_SWAMP_ROOT_BAKED;
        }
    }

    fn parse_pale_combat(&mut self, v: &Value, is_ghost: bool) {
        self.pale = PaleCombatState::from_json(v);
        if is_ghost || v["pGhost"].as_i64() == Some(1) {
            self.flags2 |= FL2_PALE_GHOST;
            self.flags |= FL_UNDEAD | FL_IMM_STUN | FL_IMM_ROOT | FL_IMM_KB | FL_IMM_DISARM | FL_IMM_BLEED;
            self.flags &= !FL_HAS_SHIELD;
            self.effects |= EFF_GHOST_RACIAL;
            self.effects &= !(EFF_SPECIAL_NIGHT | EFF_STUNNED | EFF_ROOTED | EFF_WEB | EFF_NET);
            self.morale = MORALE_IGNORE;
            self.head_arm = 0;
            self.head_arm_max = 0;
            self.body_arm = 0;
            self.body_arm_max = 0;
            if v["gWard"].is_null() {
                self.pale.ward = 1;
            }
            if v["gStep"].as_i64() == Some(1) { self.skills |= SK_PALE_NETHER_STEP; }
            if v["gBanshee"].as_i64() == Some(1) { self.skills |= SK_PALE_BANSHEE_WAIL; }
            if v["gWail"].as_i64() == Some(1) { self.skills |= SK_PALE_HORRIFIC_WAIL; }
            if v["gTouch"].as_i64() == Some(1) { self.skills |= SK_PALE_GHOST_TOUCH; }
        }
    }
    #[inline]
    pub fn alive(&self) -> bool {
        (self.flags & FL_ALIVE) != 0
    }

    /// Push or update a fixed-size `SkillSlot` (deduplicated by `ssid`, max `MAX_SKILL_SLOTS` slots).
    #[inline]
    pub fn push_skill_slot(&mut self, slot: SkillSlot) {
        self.push_skill_slot_with_meta(slot, 0);
    }

    /// Push or update a fixed-size `SkillSlot` along with its parallel `SDMG_*` metadata byte.
    #[inline]
    pub fn push_skill_slot_with_meta(&mut self, slot: SkillSlot, dmg_meta: u8) {
        if slot.ssid == SSID_NONE {
            return;
        }
        let n = (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for i in 0..n {
            if self.skill_slots[i].ssid == slot.ssid {
                // Preserve an already-usable universal secondary attack slot over trailing secondary skills.
                if slot.ssid == SSID_SECONDARY_ATTACK
                    && (self.skill_slots[i].flags & SSLOT_FL_USABLE) != 0
                {
                    return;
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

    /// Return the equipped actor's secondary single-target attack slot paired with its `SDMG_*` metadata.
    #[inline]
    pub fn secondary_attack_slot_with_meta(&self) -> Option<(SkillSlot, u8)> {
        if let Some((sl, dm)) = self.find_skill_slot_with_meta(SSID_SECONDARY_ATTACK) {
            return Some((*sl, dm));
        }
        if !self.is_ranged() && self.has_skill_slot(SSID_SPLIT_MAN) && self.has_skill_slot(SSID_PRIMARY_MELEE) {
            if let Some((sl, dm)) = self.find_skill_slot_with_meta(SSID_SPLIT_MAN) {
                return Some((*sl, dm));
            }
        }
        self.secondary_attack_slot().map(|sl| (sl, 0))
    }

    /// Return the equipped actor's universal secondary single-target attack slot (`SSID_SECONDARY_ATTACK`),
    /// or `SSID_SPLIT_MAN` when paired with a separate primary melee attack, or a legacy weapon fallback when
    /// `FL2_LIVE_SKILLS` is absent.
    #[inline]
    pub fn secondary_attack_slot(&self) -> Option<SkillSlot> {
        if let Some(sl) = self.find_skill_slot(SSID_SECONDARY_ATTACK) {
            return Some(*sl);
        }
        if !self.is_ranged() && self.has_skill_slot(SSID_SPLIT_MAN) && self.has_skill_slot(SSID_PRIMARY_MELEE) {
            if let Some(sl) = self.find_skill_slot(SSID_SPLIT_MAN) {
                return Some(*sl);
            }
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

    /// Single source of truth for skill `(ap_cost, fat_cost)`:
    /// Uses live/hydrated `SkillSlot` directly when present (avoiding double-discounting),
    /// falling back to template defaults + `active_skill_fat_cost`.
    #[inline]
    pub fn slot_ap_fat(&self, ssid: u8, def_ap: i16, def_fat: i16) -> (i16, i16) {
        if let Some(sl) = self.find_skill_slot(ssid) {
            let ap = (sl.ap_cost as i16).max(0);
            let fat = if (self.flags2 & FL2_LIVE_SKILLS) != 0 {
                (sl.fat_cost as i16).max(0)
            } else {
                self.active_skill_fat_cost((sl.fat_cost as i16).max(0))
            };
            (ap, fat)
        } else {
            (def_ap, self.active_skill_fat_cost(def_fat))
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

    /// Populate default per-actor terrain movement costs (`[flat, rough/forest, swamp]`) when `mvC` is absent.
    #[inline]
    pub fn init_default_mv_costs(&mut self) {
        if (self.perks & PERK_PATHFINDER) != 0 {
            self.mv_ap = [2, 2, 3];
            self.mv_fat = [2, 3, 7];
        } else {
            self.mv_ap = [2, 3, 4];
            self.mv_fat = [4, 6, 14];
        }
    }

    /// Compute exact single-step `(ap, fat)` cost into a neighbor tile with terrain class (`0=flat, 1=rough/forest, 2=swamp`)
    /// and elevation difference `dl = (nb_lvl - u_lvl)`.
    #[inline]
    pub fn step_ap_fat(&self, terr_bad: u8, dl: i8) -> (i16, i16) {
        let has_pf = (self.perks & PERK_PATHFINDER) != 0;
        let cls = match terr_bad {
            0 => 0usize,
            2 => 2usize,
            _ => 1usize,
        };
        let dl_abs = dl.abs();
        let base_ap = if self.is_pale_ghost() {
            2i16
        } else {
            (self.mv_ap[cls] as i16).max(1)
        };
        let mut step_ap = base_ap
            + if self.is_pale_ghost() {
                dl.max(0) as i16
            } else if dl_abs > 0 && !has_pf {
                1
            } else {
                0
            }
            + i16::from(self.pale.chill_turns);
        if self.infusion_turns > 0 || (self.effects & EFF_INFUSED) != 0 {
            step_ap -= 1;
        }
        if (self.effects & EFF_GRAFT_TENDON) != 0 {
            step_ap -= 1;
        }
        if self.knee_arrow_turns > 0 || (self.effects & EFF_KNEE_ARROW) != 0 {
            step_ap += 2;
        }
        if (self.effects & EFF_SPRINT) != 0 {
            step_ap -= 1;
        }
        step_ap = step_ap.max(1);
        let base_fat = (self.mv_fat[cls] as i16).max(0);
        let elev_fat = if dl_abs > 0 { if has_pf { 2 } else { 4 } } else { 0 };
        let mut step_fat = if self.uses_fatigue() { base_fat + elev_fat } else { 0 };
        if (self.effects & EFF_SPRINT) != 0 && self.uses_fatigue() {
            step_fat = (step_fat * 3 + 1) / 2;
        }
        (step_ap, step_fat)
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
            let need_sec = self
                .find_skill_slot(SSID_SECONDARY_ATTACK)
                .map_or(true, |ex| (ex.flags & SSLOT_FL_USABLE) == 0 && (fl & SSLOT_FL_USABLE) != 0);
            if ssid == SSID_NONE && is_aoe_atk && !self.has_skill_slot(SSID_AOE_SWEEP) {
                ssid = SSID_AOE_SWEEP;
            } else if ssid == SSID_NONE && is_non_aoe_atk {
                if !set_pri {
                    ssid = if (fl & SSLOT_FL_RANGED) != 0 {
                        SSID_PRIMARY_RANGED
                    } else {
                        SSID_PRIMARY_MELEE
                    };
                } else if need_sec {
                    ssid = SSID_SECONDARY_ATTACK;
                }
            } else if matches!(ssid, SSID_PRIMARY_MELEE | SSID_PRIMARY_RANGED) && set_pri && need_sec {
                ssid = SSID_SECONDARY_ATTACK;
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
                SSID_SECONDARY_ATTACK => {
                    if (fl & SSLOT_FL_RANGED) != 0 {
                        self.skills |= SK_PRIMARY_RANGED;
                    } else {
                        self.skills |= SK_PRIMARY_MELEE;
                    }
                    if (sec_fl & SEC_FL_LUNGE) != 0 {
                        self.flags2 |= FL2_FENCING_SWORD;
                    }
                }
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
    #[inline]
    pub fn non_combatant(&self) -> bool {
        (self.flags & FL_NON_COMBATANT) != 0
    }
    #[inline]
    pub fn is_undead(&self) -> bool {
        (self.flags & FL_UNDEAD) != 0
    }
    #[inline]
    pub fn is_summon(&self) -> bool {
        (self.flags & FL_SUMMON) != 0
    }
    #[inline]
    pub fn is_lich(&self) -> bool {
        (self.flags & FL_LICH) != 0
    }
    #[inline]
    pub fn is_chief(&self) -> bool {
        (self.flags & FL_CHIEF) != 0
    }
    #[inline]
    pub fn is_pale_mentor(&self) -> bool {
        self.is_chief() && (self.skills & SK_MENTOR_MASK) != 0
    }
    #[inline]
    pub fn is_ranged(&self) -> bool {
        (self.flags & FL_IS_RANGED) != 0
    }
    #[inline]
    pub fn is_2h(&self) -> bool {
        (self.flags & FL_IS_2H) != 0
    }
    #[inline]
    pub fn has_shield(&self) -> bool {
        (self.flags & FL_HAS_SHIELD) != 0 && self.sh_cond > 0
    }
    #[inline]
    pub fn is_rooted(&self) -> bool {
        (self.effects & (EFF_NET | EFF_ROOTED | EFF_WEB)) != 0
    }
    #[inline]
    pub fn is_stunned(&self) -> bool {
        self.stun_turns > 0 || (self.effects & EFF_STUNNED) != 0
    }
    #[inline]
    pub fn is_sleeping(&self) -> bool {
        (self.effects & EFF_SLEEPING) != 0
    }
    #[inline]
    pub fn is_swallowed(&self) -> bool {
        (self.effects & EFF_SWALLOWED) != 0
    }
    #[inline]
    pub fn uses_fatigue(&self) -> bool {
        !self.is_undead() || self.is_pale_ghost()
    }
    #[inline]
    pub fn hp_pct(&self) -> f32 {
        (self.hp.max(0) as f32) / (self.hp_max.max(1) as f32)
    }
    #[inline]
    pub fn has_zoc(&self) -> bool {
        if !self.alive() || self.non_combatant() || self.morale == MORALE_FLEEING || self.is_stunned() || self.is_sleeping() || self.is_swallowed() || self.disarm_turns > 0 {
            return false;
        }
        if self.is_ranged() {
            return false;
        }
        true
    }

    #[inline]
    pub fn morale_mult(&self) -> f32 {
        if self.is_undead() || self.morale == MORALE_IGNORE {
            return 1.0;
        }
        match self.morale {
            MORALE_CONFIDENT => 1.10,
            MORALE_WAVERING => 0.90,
            MORALE_BREAKING => 0.80,
            MORALE_FLEEING => 0.70,
            _ => 1.0,
        }
    }

    #[inline]
    pub fn champion_def_mult(&self) -> f32 {
        if (self.effects & EFF_CHAMPION) == 0 {
            return 1.0;
        }
        if self.base_mdef >= 20 || self.base_rdef >= 20 || (self.base_mdef >= 15 && self.base_rdef >= 15) {
            1.5625
        } else {
            1.25
        }
    }

    #[inline]
    pub fn shield_live_def(&self) -> (i32, i32) {
        if !self.has_shield() {
            return (0, 0);
        }
        let sm = if (self.perks & PERK_SHIELD_MASTERY) != 0 { 1.25 } else { 1.0 };
        let rf = if (self.effects & EFF_SHIELDWALL) != 0 {
            1.0
        } else {
            let pen = if (self.perks & PERK_SHIELD_MASTERY) != 0 { 0.25 } else { 0.50 };
            (1.0 - pen * (self.fat as f32) / (self.fat_max.max(1) as f32)).max(0.0)
        };
        let mut md = ((self.sh_mdef as f32 * rf).floor() * sm).floor() as i32;
        let mut rd = ((self.sh_rdef as f32 * rf).floor() * sm).floor() as i32;
        // Exact Reforged `rf_hooked_shield_effect.nut`: reduces shield MDef/RDef by floor(def * 0.75) (leaving 25%).
        if (self.effects & EFF_HOOKED_SHIELD) != 0 {
            md -= ((md as f32) * 0.75).floor() as i32;
            rd -= ((rd as f32) * 0.75).floor() as i32;
        }
        (md.max(0), rd.max(0))
    }

    /// Exact Reforged `bleeding_effect.nut` damage/debuff multiplier: Hold Out (0.5x) * Hyena Potion (0.5x) * Bleeder (2.0x).
    #[inline]
    pub fn rf_bleeding_mult(&self) -> f32 {
        let mut m = 1.0f32;
        if (self.perks & PERK_HOLD_OUT) != 0 { m *= 0.5; }
        if (self.effects2 & EFF2_HYENA_POTION) != 0 { m *= 0.5; }
        if (self.perks2 & PERK2_BLEEDER) != 0 { m *= 2.0; }
        m
    }

    #[inline]
    pub fn bleed_malus_mult(&self) -> f32 {
        if self.bleed_stacks <= 0 {
            return 1.0;
        }
        let bm = self.rf_bleeding_mult();
        let debuff = (2.0 * (self.bleed_stacks as f32) / (self.hp.max(1) as f32)).min(0.50) * bm;
        (1.0 - debuff).clamp(0.0, 1.0)
    }

    /// Dynamic `effects.rf_deep_impact` multiplier across all 5 stats (MSk, RSk, MDef, RDef, TotalDamage).
    #[inline]
    pub fn deep_impact_mult(&self) -> f32 {
        if (self.effects & EFF_DEEP_IMPACT) == 0 {
            return 1.0;
        }
        let pct = if self.deep_impact_pct == 0 || self.deep_impact_pct > 100 {
            85
        } else {
            self.deep_impact_pct.max(50)
        };
        (pct as f32) * 0.01
    }

    /// Exact Reforged `perk_rf_tempo.nut::isEnabled`: requires perk, not disarmed, sword mainhand.
    #[inline]
    pub fn is_tempo_enabled(&self) -> bool {
        (self.perks & PERK_TEMPO) != 0 && self.disarm_turns == 0 && (self.flags2 & FL2_HAS_SWORD_WEP) != 0
    }

    #[inline]
    pub fn add_gain_ground_tile(&mut self, tile: i16) {
        if tile < 0 {
            return;
        }
        let n = (self.n_gain_ground_tiles as usize).min(8);
        for i in 0..n {
            if self.gain_ground_tiles[i] == tile {
                return;
            }
        }
        if n < 8 {
            self.gain_ground_tiles[n] = tile;
            self.n_gain_ground_tiles = (n + 1) as u8;
        }
    }

    #[inline]
    pub fn clear_gain_ground_tiles(&mut self) {
        self.gain_ground_tiles = [-1; 8];
        self.n_gain_ground_tiles = 0;
    }

    #[inline]
    pub fn has_gain_ground_tile(&self, tile: i16) -> bool {
        if tile < 0 {
            return false;
        }
        let n = (self.n_gain_ground_tiles as usize).min(8);
        for i in 0..n {
            if self.gain_ground_tiles[i] == tile {
                return true;
            }
        }
        false
    }

    #[inline]
    pub fn effective_vision(&self) -> i32 {
        let g_pen = if self.poison_turns > 0 && !self.is_undead() {
            self.poison_turns as i32
        } else {
            0
        };
        ((self.vision as i32) - g_pen).max(1)
    }

    #[inline]
    pub fn effective_tgt_attr(&self) -> f32 {
        let mut t = if (self.perks & PERK_DECISIVE) != 0 && self.decisive_stacks >= 3 {
            self.tgt_attr * 1.10
        } else {
            self.tgt_attr
        };
        if (self.effects & EFF_BGP_SEAL_CENTER) != 0 {
            t *= 2.0;
        }
        t
    }

    /// Exact Reforged `rf_reach.nut`: halves effective reach when rooted (`ReachMult = 0.5`),
    /// adds `rf_sweeping_strikes` (+3), `rf_whirling_death`, `rf_phalanx`, subtracts `rf_rattled` (-3),
    /// and zeroes when disarmed or unable to AoO (ranged).
    #[inline]
    pub fn effective_reach(&self, phalanx_allies: i32) -> i32 {
        if !self.alive() || self.non_combatant() || self.disarm_turns > 0 || self.is_ranged() {
            return 0;
        }
        let mut r = (self.reach as i32) + (self.whirling_death_stacks as i32);
        if (self.effects & EFF_SWEEPING_ACTIVE) != 0 {
            r += 3;
        }
        if self.rattled_turns > 0 || (self.effects & EFF_RATTLED) != 0 {
            r -= 3;
        }
        if (self.perks2 & PERK2_PHALANX) != 0 && phalanx_allies > 0 {
            r += phalanx_allies;
        }
        if self.is_rooted() {
            r = ((r as f32) * 0.5).floor() as i32;
        }
        r.max(0)
    }

    #[inline]
    pub fn stat_initiative(&self) -> f32 {
        let mut fat_m = 1.0f32;
        if (self.perks & PERK_RELENTLESS) != 0 { fat_m *= 0.50; }
        if (self.perks2 & PERK2_SKIRMISHER) != 0 { fat_m *= 0.50; }
        let tempo_init = if self.is_tempo_enabled() { (self.tempo_stacks as f32) * 15.0 } else { 0.0 };
        let mut v = (self.r1_init_base as f32) * if self.pale.malaise { 0.5 } else { 1.0 }
            - (self.fat as f32) * fat_m * if self.pale.malaise { 1.2 } else { 1.0 }
            + tempo_init;
        if (self.perks & PERK_DECISIVE) != 0 && self.decisive_stacks >= 1 { v *= 1.15; }
        if (self.perks2 & PERK2_BLOODLUST) != 0 && self.bloodlust_stacks > 0 {
            v *= 1.0 + 0.15 * (self.bloodlust_stacks as f32);
        }
        if self.bleed_stacks > 0 { v *= self.bleed_malus_mult(); }
        if self.daze_turns > 0 { v *= 0.75; }
        if self.stagger_turns > 0 { v *= 0.50; }
        if self.is_rooted() { v *= 0.55; }
        if self.poison_turns > 0 && !self.is_undead() { v -= 10.0 * (self.poison_turns as f32); }
        if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 { v += 50.0; }
        if self.infusion_turns > 0 || (self.effects & EFF_INFUSED) != 0 { v += 75.0; }
        if self.curse_turns > 0 || (self.effects & EFF_CURSED) != 0 { v -= 50.0; }
        if (self.effects & EFF_ONSLAUGHT) != 0 { v += 20.0; }
        if (self.effects & EFF_BGP_VESSEL) != 0 { v += 10.0; }
        if (self.effects2 & EFF2_FEINT_HASTE) != 0 { v += 30.0; }
        if (self.effects2 & EFF2_NINE_LIVES_BUFF) != 0 { v += 15.0; }
        v
    }

    #[inline]
    pub fn effective_bravery(&self) -> f32 {
        let mut b = self.brav as f32;
        if self.hold_steady_turns > 0 || (self.effects & EFF_HOLD_STEADY) != 0 {
            b += 10.0;
        }
        if (self.effects2 & EFF2_NINE_LIVES_BUFF) != 0 {
            b += 15.0;
        }
        if (self.perks & PERK_DECISIVE) != 0 && self.decisive_stacks >= 1 {
            b *= 1.15;
        }
        if (self.perks2 & PERK2_BLOODLUST) != 0 && self.bloodlust_stacks > 0 {
            b *= 1.0 + 0.15 * (self.bloodlust_stacks as f32);
        }
        if self.bleed_stacks > 0 {
            b *= self.bleed_malus_mult();
        }
        b
    }

    /// Exact Reforged `perk.rf_decisive` (2+ stacks: 0.85x) & `perk.rf_tempo` (locked `tempo_fat_stacks` from turn start).
    #[inline]
    pub fn active_skill_fat_cost(&self, base_fat: i16) -> i16 {
        if base_fat <= 0 {
            return 0;
        }
        let mut mult = 1.0f32;
        if (self.perks & PERK_DECISIVE) != 0 && self.decisive_stacks >= 2 {
            mult *= 0.85;
        }
        if self.is_tempo_enabled() && self.tempo_fat_stacks > 0 {
            mult *= (1.0 - 0.05 * (self.tempo_fat_stacks as f32)).max(0.0);
        }
        if (mult - 1.0).abs() > 1e-4 {
            let raw = (base_fat as f32) * mult;
            let rounded = (raw * 10.0).round() / 10.0;
            rounded.ceil().max(0.0) as i16
        } else {
            base_fat
        }
    }

    /// Reforged `perk.rf_second_wind`: waiting recovers AP up to `min(4, dynamic_ap_max())` even when last in queue.
    #[inline]
    pub fn can_second_wind_wait(&self) -> bool {
        (self.perks & PERK_SECOND_WIND) != 0
            && self.wait_spent == 0
            && self.ap < 4i16.min(self.dynamic_ap_max())
    }

    /// Single-actor turn-loop continuation condition (decouples `ap >= 2` for unwaited Second Wind, 0-AP Passing Step / Gain Ground / Move Under Cover / Cheap Trick / Seal).
    #[inline]
    pub fn can_continue_turn(&self) -> bool {
        if self.is_sleeping() || self.is_swallowed() {
            return false;
        }
        self.ap >= 2
            || self.can_second_wind_wait()
            || (self.passing_step_ready != 0
                && (self.skills & SK_PASSING_STEP) != 0
                && !self.is_rooted()
                && !self.has_shield())
            || (self.n_gain_ground_tiles > 0
                && (self.tac_abil_mask & TAC_RF_GAIN_GROUND) != 0
                && !self.is_rooted())
            || (self.move_under_cover_ready != 0
                && (self.tac_abil_mask & TAC_RF_MOVE_UNDER_COVER) != 0
                && !self.is_rooted())
            || (self.ap >= 0 && (self.tac_abil_mask & TAC_BGP_SEAL_ANY) != 0)
    }

    #[inline]
    pub fn effective_initiative(&self) -> f32 {
        // Reforged `rf_covered_by_ally_effect.nut`: +5000 initiative for turn-order priority!
        if (self.effects & EFF_COVERED_BY_ALLY) != 0 {
            return 5000.0 + self.stat_initiative().max(0.0);
        }
        if (self.effects & EFF_ADRENALINE) != 0 {
            return 2000.0 + (self.base_init as f32);
        }
        self.stat_initiative().max(0.0)
    }

    #[inline]
    pub fn dodge_bonus(&self) -> i32 {
        if (self.perks & PERK_DODGE) == 0 || self.morale == MORALE_FLEEING || self.is_stunned() {
            return 0;
        }
        (self.stat_initiative().max(0.0) * 0.15).floor() as i32
    }

    #[inline]
    pub fn skill_mult(&self) -> f32 {
        let mut m = self.morale_mult() * self.pale.chill_mult();
        if (self.effects & EFF_CHAMPION) != 0 {
            m *= 1.15;
        }
        if self.overwhelm_stacks > 0 {
            m *= (1.0 - 0.10 * (self.overwhelm_stacks as f32)).max(0.30);
        }
        m
    }

    #[inline]
    pub fn effective_msk_float(&self) -> f32 {
        let mut v = self.r1_msk_unbaked - f32::from(self.weaken_penalty);
        if self.wight_order {
            v += 10.0;
        }
        if (self.effects & EFF_ONSLAUGHT) != 0 {
            v += 10.0;
        }
        if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 {
            v += if self.possess_will > 0 {
                (self.possess_will / 5) as f32
            } else {
                15.0
            };
        }
        if self.curse_turns > 0 || (self.effects & EFF_CURSED) != 0 {
            v -= 10.0;
        }
        if (self.effects2 & EFF2_COVERING_ALLY) != 0 {
            v -= 15.0;
        }
        v *= self.skill_mult();
        v *= self.deep_impact_mult();
        if (self.effects & EFF_DENTED_ARMOR) != 0 {
            v *= 0.90;
        }
        v
    }

    #[inline]
    pub fn effective_msk(&self) -> i32 {
        (self.effective_msk_float() + 1e-6).floor().max(5.0) as i32
    }

    #[inline]
    pub fn effective_rsk_float(&self) -> f32 {
        let mut v = self.r1_rsk_unbaked - f32::from(self.weaken_penalty);
        if self.curse_turns > 0 || (self.effects & EFF_CURSED) != 0 {
            v -= 10.0;
        }
        if (self.effects2 & EFF2_COVERING_ALLY) != 0 {
            v -= 15.0;
        }
        v *= self.skill_mult();
        v *= self.deep_impact_mult();
        if (self.effects & EFF_DENTED_ARMOR) != 0 {
            v *= 0.90;
        }
        v
    }

    #[inline]
    pub fn effective_rsk(&self) -> i32 {
        (self.effective_rsk_float() + 1e-6).floor().max(5.0) as i32
    }

    #[inline]
    pub fn effective_mdef(&self, adj_sw_allies: i32) -> i32 {
        let mut v = self.r1_mdef_unbaked + (self.reach_adv_stacks as f32) * 5.0
            - f32::from(self.weaken_penalty) + self.pale.melee_defense_modifier();
        if self.has_shield() {
            let (live_sm, _) = self.shield_live_def();
            v += (live_sm - self.r1_sh_mdef as i32) as f32;
        }
        if (self.perks & PERK_DODGE) != 0 {
            v += (self.dodge_bonus() - self.r1_dodge_bonus as i32) as f32;
        }
        if (self.perks & PERK_SURVIVAL_INSTINCT) != 0 {
            let si = (self.si_miss_stacks as f32) * 2.0 + (self.si_hit_stacks as f32) * 5.0;
            v += si * self.champion_def_mult();
        }
        if self.from_all_sides_stacks > 0 {
            v -= 5.0 * (self.from_all_sides_stacks as f32);
        }
        if (self.effects & EFF_PALE_BOUND_SOUL) != 0 {
            v -= 10.0;
        }
        if self.hold_steady_turns > 0 || (self.effects & EFF_HOLD_STEADY) != 0 {
            v += 10.0;
        }
        if (self.effects & EFF_BGP_VESSEL) != 0 {
            v += 5.0;
        }
        if (self.effects & EFF_MUSHROOMS) != 0 {
            v -= 15.0;
        }
        if (self.effects & EFF_CRUS_INDICTED) != 0 {
            v -= 20.0;
        }
        if (self.effects2 & EFF2_COVERING_ALLY) != 0 {
            v -= 15.0;
        }
        if (self.effects2 & EFF2_FEINT_GUARD) != 0 {
            v += 15.0;
        }
        if (self.effects2 & EFF2_NINE_LIVES_BUFF) != 0 {
            v += 15.0;
        }
        if self.is_sleeping() {
            return 0;
        }
        if self.is_rooted() {
            // Exact Reforged `net_effect.nut`: MeleeDefenseMult = 0.75 (roots/web remain 0.55)
            let rm = if (self.effects & EFF_NET) != 0 && (self.effects & (EFF_ROOTED | EFF_WEB)) == 0 {
                0.75
            } else {
                0.55
            };
            v *= rm;
        }
        if self.is_stunned() {
            v *= 0.50;
        }
        if (self.effects & EFF_SHIELDWALL) != 0 && self.has_shield() {
            let sm = if (self.perks & PERK_SHIELD_MASTERY) != 0 { 1.25 } else { 1.0 };
            let dm = self.champion_def_mult();
            let sw_b = (((self.sh_mdef as f32 * sm).floor() + (adj_sw_allies * 5) as f32) * dm).floor();
            v += sw_b;
        }
        v *= self.morale_mult();
        if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 {
            v += 10.0;
        }
        if self.insects_turns > 0 || (self.effects & EFF_INSECTS) != 0 {
            v *= 0.65;
        }
        v *= self.deep_impact_mult();
        (v * self.pale.chill_mult() + 1e-6).floor() as i32
    }

    #[inline]
    pub fn effective_rdef(&self, adj_sw_allies: i32) -> i32 {
        let mut v = self.r1_rdef_unbaked;
        if self.has_shield() {
            let (_, live_sr) = self.shield_live_def();
            v += (live_sr - self.r1_sh_rdef as i32) as f32;
        }
        if (self.perks & PERK_DODGE) != 0 {
            v += (self.dodge_bonus() - self.r1_dodge_bonus as i32) as f32;
        }
        if (self.perks & PERK_SURVIVAL_INSTINCT) != 0 {
            let si = (self.si_miss_stacks as f32) * 2.0 + (self.si_hit_stacks as f32) * 5.0;
            v += si * self.champion_def_mult();
        }
        if self.from_all_sides_stacks > 0 {
            v -= 5.0 * (self.from_all_sides_stacks as f32);
        }
        if self.hold_steady_turns > 0 || (self.effects & EFF_HOLD_STEADY) != 0 {
            v += 10.0;
        }
        if (self.effects & EFF_MUSHROOMS) != 0 {
            v -= 15.0;
        }
        if (self.effects & EFF_CRUS_INDICTED) != 0 {
            v -= 20.0;
        }
        if (self.effects2 & EFF2_COVERING_ALLY) != 0 {
            v -= 15.0;
        }
        if (self.effects2 & EFF2_NINE_LIVES_BUFF) != 0 {
            v += 15.0;
        }
        if (self.effects & EFF_BGP_SEAL_VANGUARD) != 0 && !self.has_shield() {
            return 0;
        }
        if self.is_sleeping() {
            return 0;
        }
        if self.is_rooted() {
            // Exact Reforged `net_effect.nut`: RangedDefenseMult = 0.55 (NOT 0.75!)
            v *= 0.55;
        }
        if (self.effects & EFF_SHIELDWALL) != 0 && self.has_shield() {
            let sm = if (self.perks & PERK_SHIELD_MASTERY) != 0 { 1.25 } else { 1.0 };
            let dm = self.champion_def_mult();
            let sw_b = (((self.sh_rdef as f32 * sm).floor() + (adj_sw_allies * 5) as f32) * dm).floor();
            v += sw_b;
        }
        v *= self.morale_mult();
        if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 {
            v += 10.0;
        }
        if self.insects_turns > 0 || (self.effects & EFF_INSECTS) != 0 {
            v *= 0.65;
        }
        v *= self.deep_impact_mult();
        (v * self.pale.chill_mult() + 1e-6).floor() as i32
    }

    #[inline]
    pub fn dynamic_ap_max(&self) -> i16 {
        let tempo_ap = if self.is_tempo_enabled() { self.tempo_ap_bonus as i16 } else { 0 };
        let mut m = self.ap_max + (self.vigilant_ap_bonus as i16) + tempo_ap;
        if (self.effects & EFF_GRAFT_TENDON) != 0 {
            m += 2;
        }
        if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 {
            m += 3;
        }
        if self.infusion_turns > 0 || (self.effects & EFF_INFUSED) != 0 {
            m += 4;
        }
        if self.curse_turns > 0 || (self.effects & EFF_CURSED) != 0 {
            m = (m - 1).max(2);
        }
        if (self.undead_poison_turns > 0 || (self.effects & EFF_UNDEAD_POISON) != 0) && !self.is_undead() {
            m = (m - 2).max(2);
        }
        if (self.corpse_poison_turns > 0 || (self.effects2 & EFF2_PALE_CORPSE_POISON) != 0) && !self.is_undead() {
            m = (m - 2).max(2);
        }
        if self.poison_turns > 0 && !self.is_undead() {
            m = (m - (self.poison_turns as i16)).max(2);
        }
        m
    }

    /// Centralized Gen 88 (#20) live-state unbaking: call ONLY AFTER every perk, effect, turn counter, and skill slot is parsed.
    /// Inverts live-baked AP max, terrain movement costs, initiative, bravery, MSk/RSk/MDef/RDef, Dodge, Vision, FatRec, Reach, and Shield baselines
    /// so `dynamic_ap_max()`, `step_ap_fat()`, `stat_initiative()`, `effective_*()` match live stats at root with ZERO double-counting.
    pub fn unbake_live_actor_stats(
        &mut self,
        has_live_ap_max: bool,
        has_live_mvc: bool,
        has_live_vis: bool,
        has_live_fat_rec: bool,
        has_live_reach: bool,
    ) {
        // 1. Unbake AP max (`getActionPointsMax()` already includes active buffs/debuffs in live payloads)
        if has_live_ap_max {
            let mut ap_u = self.ap_max;
            if self.infusion_turns > 0 || (self.effects & EFF_INFUSED) != 0 { ap_u -= 4; }
            if (self.effects & EFF_GRAFT_TENDON) != 0 { ap_u -= 2; }
            if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 { ap_u -= 3; }
            if self.curse_turns > 0 || (self.effects & EFF_CURSED) != 0 { ap_u += 1; }
            if (self.undead_poison_turns > 0 || (self.effects & EFF_UNDEAD_POISON) != 0) && !self.is_undead() {
                ap_u += 2;
            }
            if (self.corpse_poison_turns > 0 || (self.effects2 & EFF2_PALE_CORPSE_POISON) != 0) && !self.is_undead() {
                ap_u += 2;
            }
            if self.poison_turns > 0 && !self.is_undead() {
                ap_u += self.poison_turns as i16;
            }
            if self.is_tempo_enabled() && self.tempo_ap_bonus > 0 {
                ap_u -= self.tempo_ap_bonus as i16;
            }
            if self.vigilant_ap_bonus > 0 {
                ap_u -= self.vigilant_ap_bonus as i16;
            }
            self.ap_max = ap_u.max(2);
        }

        // 1b. Unbake Vision (goblin poison -n), FatRec (pale corpse poison -5), and Reach (Sweeping/WD/Rattle/Root)
        if has_live_vis && self.poison_turns > 0 && !self.is_undead() {
            self.vision = ((self.vision as i16) + (self.poison_turns as i16)).clamp(1, 16) as i8;
        }
        if has_live_fat_rec && (self.corpse_poison_turns > 0 || (self.effects2 & EFF2_PALE_CORPSE_POISON) != 0) && !self.is_undead() {
            self.fat_rec = (self.fat_rec + 5).clamp(1, 80);
        }
        if has_live_reach && self.disarm_turns == 0 && !self.is_ranged() {
            let mut r_u = self.reach as i32;
            if self.is_rooted() {
                r_u *= 2;
            }
            r_u -= self.whirling_death_stacks as i32;
            if (self.effects & EFF_SWEEPING_ACTIVE) != 0 {
                r_u -= 3;
            }
            if self.rattled_turns > 0 || (self.effects & EFF_RATTLED) != 0 {
                r_u += 3;
            }
            self.reach = r_u.clamp(0, 60) as i8;
        }

        // 2. Unbake per-terrain movement AP/Fat costs (`mvC` from `getActionPointCosts` / `getFatigueCosts`)
        if has_live_mvc {
            let has_inf = self.infusion_turns > 0 || (self.effects & EFF_INFUSED) != 0;
            let has_tend = (self.effects & EFF_GRAFT_TENDON) != 0;
            let has_knee = self.knee_arrow_turns > 0 || (self.effects & EFF_KNEE_ARROW) != 0;
            let has_spr = (self.effects & EFF_SPRINT) != 0;
            for k in 0..3 {
                let mut ap_k = self.mv_ap[k] as i16;
                if has_spr { ap_k += 1; }
                if has_knee { ap_k -= 2; }
                if has_tend { ap_k += 1; }
                if has_inf { ap_k += 1; }
                self.mv_ap[k] = ap_k.clamp(1, 8) as u8;
                if has_spr && self.uses_fatigue() {
                    self.mv_fat[k] = (((self.mv_fat[k] as f32) / 1.5).round() as i32).clamp(0, 40) as u8;
                }
            }
        }

        // 3. Unbake Initiative (`stat_initiative()` inverse)
        let mut fat_init_m = 1.0f32;
        if (self.perks & PERK_RELENTLESS) != 0 { fat_init_m *= 0.50; }
        if (self.perks2 & PERK2_SKIRMISHER) != 0 { fat_init_m *= 0.50; }
        let mut init_u = self.init as f32;
        if (self.effects2 & EFF2_NINE_LIVES_BUFF) != 0 { init_u -= 15.0; }
        if (self.effects2 & EFF2_FEINT_HASTE) != 0 { init_u -= 30.0; }
        if (self.effects & EFF_BGP_VESSEL) != 0 { init_u -= 10.0; }
        if (self.effects & EFF_ONSLAUGHT) != 0 { init_u -= 20.0; }
        if self.curse_turns > 0 || (self.effects & EFF_CURSED) != 0 { init_u += 50.0; }
        if self.infusion_turns > 0 || (self.effects & EFF_INFUSED) != 0 { init_u -= 75.0; }
        if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 { init_u -= 50.0; }
        if self.poison_turns > 0 && !self.is_undead() { init_u += 10.0 * (self.poison_turns as f32); }
        if self.is_rooted() { init_u /= 0.55; }
        if self.stagger_turns > 0 { init_u /= 0.50; }
        if self.daze_turns > 0 { init_u /= 0.75; }
        if self.bleed_stacks > 0 { init_u /= self.bleed_malus_mult().max(0.25); }
        if (self.perks2 & PERK2_BLOODLUST) != 0 && self.bloodlust_stacks > 0 {
            init_u /= 1.0 + 0.15 * (self.bloodlust_stacks as f32);
        }
        if (self.perks & PERK_DECISIVE) != 0 && self.decisive_stacks >= 1 { init_u /= 1.15; }
        if self.is_tempo_enabled() && self.tempo_stacks > 0 {
            init_u -= (self.tempo_stacks as f32) * 15.0;
        }
        init_u += (self.fat as f32) * fat_init_m * if self.pale.malaise { 1.2 } else { 1.0 };
        if self.pale.malaise { init_u /= 0.5; }
        self.r1_init_base = init_u.round().clamp(-200.0, 600.0) as i16;

        // 4. Unbake Bravery (`effective_bravery()` inverse)
        let mut br_u = self.brav as f32;
        if self.bleed_stacks > 0 { br_u /= self.bleed_malus_mult().max(0.25); }
        if (self.perks2 & PERK2_BLOODLUST) != 0 && self.bloodlust_stacks > 0 {
            br_u /= 1.0 + 0.15 * (self.bloodlust_stacks as f32);
        }
        if (self.perks & PERK_DECISIVE) != 0 && self.decisive_stacks >= 1 { br_u /= 1.15; }
        if (self.effects2 & EFF2_NINE_LIVES_BUFF) != 0 { br_u -= 15.0; }
        if self.hold_steady_turns > 0 || (self.effects & EFF_HOLD_STEADY) != 0 { br_u -= 10.0; }
        self.brav = br_u.round().clamp(1.0, 500.0) as i16;

        // 5. Record Dodge & live Shield root anchors AFTER all effects (including EFF_HOOKED_SHIELD) are known
        if (self.perks & PERK_DODGE) != 0 && self.morale != MORALE_FLEEING && !self.is_stunned() {
            self.r1_dodge_bonus = ((self.init.max(0) as f32) * 0.15).floor() as i16;
        } else {
            self.r1_dodge_bonus = 0;
        }
        if self.has_shield() {
            let (sh_m0, sh_r0) = self.shield_live_def();
            self.r1_sh_mdef = sh_m0 as i16;
            self.r1_sh_rdef = sh_r0 as i16;
        } else {
            self.r1_sh_mdef = 0;
            self.r1_sh_rdef = 0;
        }

        // 6. Unbake MSk / RSk / MDef / RDef (`effective_*()` exact inverse)
        let dent_m = if (self.effects & EFF_DENTED_ARMOR) != 0 { 0.90 } else { 1.0 };
        let di_m = self.deep_impact_mult();
        let sk_m = (self.skill_mult() * di_m * dent_m).max(0.20);
        let poss_msk = if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 {
            if self.possess_will > 0 { (self.possess_will / 5) as f32 } else { 15.0 }
        } else {
            0.0
        };
        self.r1_msk_unbaked = (self.msk as f32) / sk_m
            + f32::from(self.weaken_penalty)
            - if self.wight_order { 10.0 } else { 0.0 }
            - if (self.effects & EFF_ONSLAUGHT) != 0 { 10.0 } else { 0.0 }
            + if self.curse_turns > 0 || (self.effects & EFF_CURSED) != 0 { 10.0 } else { 0.0 }
            + if (self.effects2 & EFF2_COVERING_ALLY) != 0 { 15.0 } else { 0.0 }
            - poss_msk;
        self.r1_rsk_unbaked = (self.rsk as f32) / sk_m
            + f32::from(self.weaken_penalty)
            + if self.curse_turns > 0 || (self.effects & EFF_CURSED) != 0 { 10.0 } else { 0.0 }
            + if (self.effects2 & EFF2_COVERING_ALLY) != 0 { 15.0 } else { 0.0 };

        let mut md_u = (self.mdef as f32) / (self.pale.chill_mult() * di_m).max(0.20);
        if self.insects_turns > 0 || (self.effects & EFF_INSECTS) != 0 { md_u /= 0.65; }
        if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 { md_u -= 10.0; }
        md_u /= self.morale_mult().max(0.50);
        if (self.effects & EFF_SHIELDWALL) != 0 && self.has_shield() {
            let sm = if (self.perks & PERK_SHIELD_MASTERY) != 0 { 1.25 } else { 1.0 };
            let dm = self.champion_def_mult();
            md_u -= ((self.sh_mdef as f32 * sm).floor() * dm).floor();
        }
        if self.is_stunned() { md_u /= 0.50; }
        if self.is_rooted() {
            let rm = if (self.effects & EFF_NET) != 0 && (self.effects & (EFF_ROOTED | EFF_WEB)) == 0 { 0.75 } else { 0.55 };
            md_u /= rm;
        }
        if (self.effects2 & EFF2_NINE_LIVES_BUFF) != 0 { md_u -= 15.0; }
        if (self.effects2 & EFF2_FEINT_GUARD) != 0 { md_u -= 15.0; }
        if (self.effects2 & EFF2_COVERING_ALLY) != 0 { md_u += 15.0; }
        if (self.effects & EFF_CRUS_INDICTED) != 0 { md_u += 20.0; }
        if (self.effects & EFF_MUSHROOMS) != 0 { md_u += 15.0; }
        if (self.effects & EFF_BGP_VESSEL) != 0 { md_u -= 5.0; }
        if self.hold_steady_turns > 0 || (self.effects & EFF_HOLD_STEADY) != 0 { md_u -= 10.0; }
        if (self.effects & EFF_PALE_BOUND_SOUL) != 0 { md_u += 10.0; }
        if self.from_all_sides_stacks > 0 { md_u += 5.0 * (self.from_all_sides_stacks as f32); }
        self.r1_mdef_unbaked = md_u + f32::from(self.weaken_penalty) - self.pale.melee_defense_modifier();

        let mut rd_u = (self.rdef as f32) / (self.pale.chill_mult() * di_m).max(0.20);
        if self.insects_turns > 0 || (self.effects & EFF_INSECTS) != 0 { rd_u /= 0.65; }
        if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 { rd_u -= 10.0; }
        rd_u /= self.morale_mult().max(0.50);
        if (self.effects & EFF_SHIELDWALL) != 0 && self.has_shield() {
            let sm = if (self.perks & PERK_SHIELD_MASTERY) != 0 { 1.25 } else { 1.0 };
            let dm = self.champion_def_mult();
            rd_u -= ((self.sh_rdef as f32 * sm).floor() * dm).floor();
        }
        if self.is_rooted() { rd_u /= 0.55; }
        if (self.effects2 & EFF2_NINE_LIVES_BUFF) != 0 { rd_u -= 15.0; }
        if (self.effects2 & EFF2_COVERING_ALLY) != 0 { rd_u += 15.0; }
        if (self.effects & EFF_CRUS_INDICTED) != 0 { rd_u += 20.0; }
        if (self.effects & EFF_MUSHROOMS) != 0 { rd_u += 15.0; }
        if self.hold_steady_turns > 0 || (self.effects & EFF_HOLD_STEADY) != 0 { rd_u -= 10.0; }
        if self.from_all_sides_stacks > 0 { rd_u += 5.0 * (self.from_all_sides_stacks as f32); }
        self.r1_rdef_unbaked = rd_u;
    }
}

/// Complete mutable tactical battle state (~16 KB contiguous stack-copyable struct!).
#[derive(Clone)]
pub struct FlatBattleState {
    pub map: Arc<FlatMap>,
    pub actors: [FlatActor; MAX_ACTORS],
    pub n_actors: usize,
    pub init_actor_count: usize,
    pub occ_actor: [i16; MAX_TILES],
    pub corpse_tile: [u8; MAX_TILES],      // bit0=usable, bit1=isGuard, bit2=isPaleShot, bit3=isSoulbound
    pub corpse_max_hp: [i16; MAX_TILES],
    pub corpse_armor: [i16; MAX_TILES],
    // Head remaining, body remaining, head max, body max. -1 indicates a legacy aggregate.
    pub corpse_armor_parts: [[i16; 4]; MAX_TILES],
    pub turn_queue: [u16; MAX_TQ],
    pub tq_head: usize,
    pub tq_tail: usize,
    pub round: u16,
    pub oath: u8,
    pub gen82_living_tactics: bool,
    pub g83_tac_mask: u8,
    pub skel_free: u8,
    pub zombie_free: u8,
    pub corpse_pool: u8,
    pub cshot_rem: u8,
    pub lich_deployed: u8,
    pub rng: FastRng,
    pub p_dmg: i32,
    pub e_dmg: i32,
    pub p_kills: i16,
    pub e_kills: i16,
    pub soul_chain_marked_uid: i16,
    pub soul_bind_used: u8,
    pub hold_steady_used: [u8; 2],
    // Compact scheduled undead self-resurrection queue: (due_round, tile, orig_uid, flags: bit0=decap)
    pub self_res: [(u16, i16, i16, u8); 16],
    pub n_self_res: u8,
    // Gen 82 Squad Focus Blackboard: up to 2 public focus targets per side (`focus_targets[side]` targets `1 - side`)
    pub focus_targets: [[i16; 2]; 2],
    // Gen 83: Explicit active actor UID (`-1` when between turns), partial FoW queue marker, and mirror battle tag
    pub active_uid: i16,
    pub tq_partial: bool,
    pub is_mirror: bool,
    pub legacy_g82: bool,
    // Gen 84: PvE asymmetric utility toggle (`is_mirror` always overrides to pure Q_sym), ablation cand cap, and same-round squad coherence blackboard
    pub use_u_pve: bool,
    pub max_cands_override: u8,
    pub squad_focus_uid: i16,
    pub squad_line_anchor: i8,
    pub critical_budget_ms: u16,
    pub recent_kill_tile: i16,
    // Gen 88 Stage 1: Fire ground tiles, team-wide 1/battle trackers, Pale resource gates & per-skill dedup seq
    pub fire_tile_turns: [u8; MAX_TILES],
    pub blitzkrieg_used: [u8; 2],
    pub onslaught_used: [u8; 2],
    pub soul_chain_avail: u8,
    pub soul_chain_thr: u8,
    pub soul_bind_avail: u8,
    pub skill_exec_seq: u32,
    // Gen 88 (#31): Deferred Pale Death Burst FIFO queue: (dead_uid, tile, dead_side, flags, will, c_hp, c_arm)
    pub pending_death_bursts: [(u16, i16, u8, u8, i16, i16, i16); 8],
    pub n_pending_death_bursts: u8,
    pub death_burst_defer_depth: u8,
}

impl FlatBattleState {
    pub fn wight_adjacent_allies(&self, uid: usize) -> u8 {
        let actor = &self.actors[uid];
        if actor.pale.followers & FOLLOWER_WIGHT == 0 || actor.tile < 0 {
            return 0;
        }
        self.map.neighbors[actor.tile as usize].iter().copied().filter(|&tile| {
            if tile < 0 || self.occ_actor[tile as usize] < 0 { return false; }
            let ally = &self.actors[self.occ_actor[tile as usize] as usize];
            ally.alive() && ally.side == actor.side && ally.is_undead()
        }).take(3).count() as u8
    }

    fn capture_wight_adjacency(&mut self) {
        for uid in 0..self.n_actors {
            self.actors[uid].pale.wight_adjacency_at_capture = self.wight_adjacent_allies(uid);
        }
    }

    #[inline]
    pub fn tile_is_swamp(&self, tile: i16) -> bool {
        tile >= 0 && (tile as usize) < self.map.n_tiles && self.map.bad_terrain[tile as usize] == 2
    }

    #[inline]
    pub fn actor_has_active_swamp_penalty(&self, uid: usize) -> bool {
        let a = &self.actors[uid];
        (a.pos_buff_state & POS_SWAMP_IMMUNE) == 0 && !a.is_natural_swamp_immune() && self.tile_is_swamp(a.tile)
    }

    /// Dynamic `terrain.swamp` (`bad_terrain == 2`) delta multiplier relative to root-serialized stats:
    /// dry->swamp = `0.75`, swamp(baked)->dry = `1.0 / 0.75`, same-state or immune = `1.0`.
    #[inline]
    pub fn actor_swamp_stat_mult(&self, uid: usize) -> f32 {
        let a = &self.actors[uid];
        if (a.pos_buff_state & POS_SWAMP_IMMUNE) != 0 || a.is_natural_swamp_immune() {
            return 1.0;
        }
        let root_baked = (a.pos_buff_state & POS_SWAMP_ROOT_BAKED) != 0;
        let now_swamp = self.tile_is_swamp(a.tile);
        match (root_baked, now_swamp) {
            (false, true) => 0.75,
            (true, false) => 1.0 / 0.75,
            _ => 1.0,
        }
    }

    /// Exact Reforged 0.9.3 `lone_wolf_effect.nut::isInValidPosition`:
    /// 0 living same-faction allies at distance 1, and <= 1 living same-faction ally at distance 2 (distance >= 3 unlimited).
    #[inline]
    pub fn tile_satisfies_own_lone_wolf(&self, uid: usize, cand_tile: i16) -> bool {
        if cand_tile < 0 {
            return false;
        }
        let a = &self.actors[uid];
        let mut d2_cnt = 0u8;
        for j in 0..self.n_actors {
            if j == uid {
                continue;
            }
            let al = &self.actors[j];
            if !al.alive() || al.tile < 0 || al.side != a.side || al.faction != a.faction {
                continue;
            }
            match self.map.tile_dist(cand_tile, al.tile) {
                1 => return false,
                2 => {
                    d2_cnt += 1;
                    if d2_cnt > 1 {
                        return false;
                    }
                }
                _ => {}
            }
        }
        true
    }

    #[inline]
    pub fn actor_lone_wolf_valid_pos(&self, uid: usize) -> bool {
        let a = &self.actors[uid];
        (a.perks & PERK_LONE_WOLF) != 0 && a.alive() && a.tile >= 0 && self.tile_satisfies_own_lone_wolf(uid, a.tile)
    }

    #[inline]
    pub fn actor_has_active_lone_wolf(&self, uid: usize) -> bool {
        self.actor_lone_wolf_valid_pos(uid)
    }

    /// Dynamic Reforged `perk.lone_wolf` (`1.15x`) delta multiplier relative to root-serialized stats:
    /// broken->active = `1.15`, active(baked)->broken = `1.0 / 1.15`, same-state or no perk = `1.0`.
    #[inline]
    pub fn actor_lone_wolf_stat_mult(&self, uid: usize) -> f32 {
        let a = &self.actors[uid];
        if (a.perks & PERK_LONE_WOLF) == 0 || !a.alive() || a.tile < 0 {
            return 1.0;
        }
        let root_baked = (a.pos_buff_state & POS_LW_ROOT_BAKED) != 0;
        let now_act = self.tile_satisfies_own_lone_wolf(uid, a.tile);
        match (root_baked, now_act) {
            (false, true) => 1.15,
            (true, false) => 1.0 / 1.15,
            _ => 1.0,
        }
    }

    /// Exact BGP `perk.bgp_necro_fly_swarm` (#43): count living eligible enemy minions (NOT master!) adjacent to `uid`.
    #[inline]
    pub fn fly_swarm_adj_minions(&self, uid: usize) -> i32 {
        let a = &self.actors[uid];
        if !a.alive() || a.is_undead() || a.tile < 0 {
            return 0;
        }
        let mut cnt = 0i32;
        let tu = a.tile as usize;
        for d in 0..6 {
            let nb = self.map.neighbors[tu][d];
            if nb >= 0 && self.occ_actor[nb as usize] >= 0 {
                let ou = self.occ_actor[nb as usize] as usize;
                let oa = &self.actors[ou];
                if oa.alive() && oa.side != a.side && (oa.perks2 & PERK2_FLY_SWARM_MINION) != 0 {
                    let master_ok = if oa.master_uid < 0 {
                        true
                    } else {
                        let mu = oa.master_uid as usize;
                        mu < self.n_actors
                            && self.actors[mu].alive()
                            && (self.actors[mu].perks & PERK_NECRO_FLY_SWARM) != 0
                    };
                    if master_ok {
                        cnt += 1;
                    }
                }
            }
        }
        cnt
    }

    #[inline]
    pub fn actor_effective_bravery(&self, uid: usize) -> f32 {
        let fly_pen = (self.fly_swarm_adj_minions(uid) * 3) as f32;
        let base_b = (self.actors[uid].effective_bravery() - fly_pen).max(1.0);
        let lw_m = self.actor_lone_wolf_stat_mult(uid);
        apply_pos_mult_f32(base_b, lw_m)
    }

    /// Returns `true` if moving `mover_uid` to `cand_tile` breaks ANY currently-valid allied Lone Wolf's +15% buff.
    #[inline]
    pub fn tile_breaks_allied_lone_wolf(&self, mover_uid: usize, cand_tile: i16) -> bool {
        if cand_tile < 0 {
            return false;
        }
        let m = &self.actors[mover_uid];
        for j in 0..self.n_actors {
            if j == mover_uid {
                continue;
            }
            let lw = &self.actors[j];
            if !lw.alive() || (lw.perks & PERK_LONE_WOLF) == 0 || lw.tile < 0 || lw.side != m.side || lw.faction != m.faction {
                continue;
            }
            if !self.tile_satisfies_own_lone_wolf(j, lw.tile) {
                continue;
            }
            let new_d = self.map.tile_dist(lw.tile, cand_tile);
            if new_d == 1 {
                return true;
            }
            if new_d == 2 {
                let mut d2_other = 0u8;
                for k in 0..self.n_actors {
                    if k == j || k == mover_uid {
                        continue;
                    }
                    let al = &self.actors[k];
                    if al.alive() && al.tile >= 0 && al.side == lw.side && al.faction == lw.faction
                        && self.map.tile_dist(lw.tile, al.tile) == 2
                    {
                        d2_other += 1;
                    }
                }
                if d2_other >= 1 {
                    return true;
                }
            }
        }
        false
    }

    /// Finalize root Lone Wolf baked flags after all actors are placed on the map.
    pub fn finalize_lone_wolf_root_states(&mut self, explicit_lw: &[Option<bool>; MAX_ACTORS]) {
        for uid in 0..self.n_actors {
            if (self.actors[uid].perks & PERK_LONE_WOLF) != 0 {
                let baked = explicit_lw[uid].unwrap_or_else(|| self.actor_lone_wolf_valid_pos(uid));
                self.actors[uid].pos_buff_state &= !(POS_LW_ROOT_BAKED | POS_LW_ROOT_KNOWN);
                self.actors[uid].pos_buff_state |= POS_LW_ROOT_KNOWN | if baked { POS_LW_ROOT_BAKED } else { 0 };
            }
        }
    }

    /// Zero-heap-allocation `memcpy` state clone (only bumps 1 atomic refcount on `Arc<FlatMap>`!).
    #[inline]
    pub fn fast_clone(&self, new_seed: u64) -> Self {
        let mut c = self.clone();
        c.rng = FastRng::new(new_seed);
        c
    }

    #[inline]
    pub fn push_tq(&mut self, uid: u16) {
        if self.tq_tail < MAX_TQ {
            self.turn_queue[self.tq_tail] = uid;
            self.tq_tail += 1;
        }
    }

    #[inline]
    pub fn pop_tq(&mut self) -> Option<u16> {
        if self.tq_head < self.tq_tail {
            let u = self.turn_queue[self.tq_head];
            self.tq_head += 1;
            self.active_uid = u as i16;
            Some(u)
        } else {
            self.active_uid = -1;
            None
        }
    }

    /// Insert a fog-belief spawned enemy into `turn_queue[tq_head..tq_tail]` at a belief-sampled slot
    /// consistent with `sampled_init`, strictly preserving the relative order of all visible units!
    #[inline]
    pub fn insert_tq_belief_sampled(&mut self, uid: u16, sampled_init: f32) {
        if self.tq_tail >= MAX_TQ {
            return;
        }
        let mut ins = self.tq_tail;
        for qi in self.tq_head..self.tq_tail {
            let u = self.turn_queue[qi] as usize;
            if u < self.n_actors && self.actors[u].alive() {
                if self.actors[u].wait_spent != 0 || self.actors[u].effective_initiative() < sampled_init {
                    ins = qi;
                    break;
                }
            }
        }
        for qi in (ins..self.tq_tail).rev() {
            self.turn_queue[qi + 1] = self.turn_queue[qi];
        }
        self.turn_queue[ins] = uid;
        self.tq_tail += 1;
    }

    /// Flip Side 0 <-> Side 1 in-place for exact mirror perspective symmetry.
    pub fn flip_perspective(&mut self) {
        for i in 0..self.n_actors {
            self.actors[i].side = 1 - self.actors[i].side;
        }
        std::mem::swap(&mut self.p_dmg, &mut self.e_dmg);
        std::mem::swap(&mut self.p_kills, &mut self.e_kills);
        self.hold_steady_used.swap(0, 1);
        self.blitzkrieg_used.swap(0, 1);
        self.onslaught_used.swap(0, 1);
        self.focus_targets.swap(0, 1);
        let n_pb = (self.n_pending_death_bursts as usize).min(self.pending_death_bursts.len());
        for i in 0..n_pb {
            self.pending_death_bursts[i].2 = 1 - self.pending_death_bursts[i].2;
        }
        self.squad_focus_uid = -1;
        self.squad_line_anchor = 0;
    }

    #[inline]
    pub fn actor_is_player_controlled(&self, uid: usize) -> bool {
        let a = &self.actors[uid];
        a.side == 0 && (a.effects2 & EFF2_NON_PLAYER_CTRL) == 0
    }

    #[inline]
    pub fn clear_actor_skill_slot_usable(a: &mut FlatActor, ssid: u8) {
        let n = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for i in 0..n {
            if a.skill_slots[i].ssid == ssid {
                a.skill_slots[i].flags &= !SSLOT_FL_USABLE;
            }
        }
    }

    /// Exact Reforged `rf_hold_steady_skill.nut:507-528` `IsSpent` propagation:
    /// marks `_user`, all player-controlled roster allies (if `_user` is player-controlled),
    /// AND all non-noncombatant units of `_user.faction` (never touches another allied faction).
    pub fn mark_hold_steady_spent_for(&mut self, uid: usize) {
        if uid >= self.n_actors {
            return;
        }
        let is_pc = self.actor_is_player_controlled(uid);
        let fac = self.actors[uid].faction;
        if is_pc {
            self.hold_steady_used[(self.actors[uid].side as usize).min(1)] = 1;
        }
        for j in 0..self.n_actors {
            let aj = &mut self.actors[j];
            let same_roster = is_pc && aj.side == 0 && (aj.effects2 & EFF2_NON_PLAYER_CTRL) == 0;
            let same_fac = !aj.non_combatant() && aj.faction == fac;
            if j == uid || same_roster || same_fac {
                aj.skills &= !SK_HOLD_STEADY;
                Self::clear_actor_skill_slot_usable(aj, SSID_HOLD_STEADY);
            }
        }
    }

    /// Exact Reforged `rf_blitzkrieg_skill.nut:387-397` `IsSpent` propagation:
    /// marks `_user` and (ONLY if player-controlled) all player-controlled roster allies; AI/non-PC marks ONLY `_user`.
    pub fn mark_blitzkrieg_spent_for(&mut self, uid: usize) {
        if uid >= self.n_actors {
            return;
        }
        let is_pc = self.actor_is_player_controlled(uid);
        if is_pc {
            self.blitzkrieg_used[(self.actors[uid].side as usize).min(1)] = 1;
        }
        for j in 0..self.n_actors {
            let aj = &mut self.actors[j];
            let same_roster = is_pc && aj.side == 0 && (aj.effects2 & EFF2_NON_PLAYER_CTRL) == 0;
            if j == uid || same_roster {
                aj.tac_abil_mask &= !TAC_RF_BLITZKRIEG;
                Self::clear_actor_skill_slot_usable(aj, SSID_RF_BLITZKRIEG);
            }
        }
    }

    /// Exact Reforged `rf_onslaught_skill.nut:618-628` `IsSpent` propagation:
    /// marks `_user` and (ONLY if player-controlled) all player-controlled roster allies; AI/non-PC marks ONLY `_user`.
    pub fn mark_onslaught_spent_for(&mut self, uid: usize) {
        if uid >= self.n_actors {
            return;
        }
        let is_pc = self.actor_is_player_controlled(uid);
        if is_pc {
            self.onslaught_used[(self.actors[uid].side as usize).min(1)] = 1;
        }
        for j in 0..self.n_actors {
            let aj = &mut self.actors[j];
            let same_roster = is_pc && aj.side == 0 && (aj.effects2 & EFF2_NON_PLAYER_CTRL) == 0;
            if j == uid || same_roster {
                aj.tac_abil_mask &= !TAC_RF_ONSLAUGHT;
                Self::clear_actor_skill_slot_usable(aj, SSID_RF_ONSLAUGHT);
            }
        }
    }

    /// Build a strictly public-observation clone for search rollouts (strips all enemies outside Side-0 vision!).
    pub fn clone_public_belief(&self, rng_seed: u64, sample_fog_belief: bool) -> Self {
        let mut c = self.fast_clone(rng_seed);
        let mut vis_mask = [false; MAX_ACTORS];
        let mut n_vis_e = 0usize;
        let mut had_hidden = false;

        for ei in 0..c.n_actors {
            let e = &c.actors[ei];
            if !e.alive() || e.non_combatant() || e.side == 0 {
                continue;
            }
            let mut seen = (e.flags2 & FL2_PUBLIC_VIS_ROUND) != 0;
            if !seen {
                for ai in 0..c.n_actors {
                    let a = &c.actors[ai];
                    if !a.alive() || a.side != 0 || a.tile < 0 {
                        continue;
                    }
                    let d = c.map.tile_dist(a.tile, e.tile);
                    let lvl_b = (c.map.levels[a.tile as usize] - c.map.levels[e.tile as usize]).max(0) as i32;
                    let ev = a.effective_vision() + lvl_b;
                    if d <= ev && crate::hex::has_los(&c.map, a.tile, e.tile) {
                        if c.map.hides_entity[e.tile as usize] == 0 || d <= 1 {
                            seen = true;
                            break;
                        }
                    }
                }
            }
            if seen {
                vis_mask[ei] = true;
                n_vis_e += 1;
            } else {
                had_hidden = true;
            }
        }

        // Permanently strip every fog-hidden enemy so ZERO hidden data survives
        for ei in 0..c.n_actors {
            if c.actors[ei].side != 0 && !vis_mask[ei] && c.actors[ei].alive() {
                let t = c.actors[ei].tile;
                if t >= 0 && (t as usize) < c.map.n_tiles && c.occ_actor[t as usize] == ei as i16 {
                    c.occ_actor[t as usize] = -1;
                }
                c.actors[ei] = FlatActor::default();
                c.actors[ei].uid = ei as u16;
                c.actors[ei].side = 1;
                c.actors[ei].flags = FL_NON_COMBATANT;
            }
        }
        // Strictly strip any corpse outside Side-0 public vision (zero FoW leakage!)
        for t in 0..c.map.n_tiles {
            if c.corpse_tile[t] == 0 {
                continue;
            }
            let mut tile_vis = false;
            for ai in 0..c.n_actors {
                let a = &c.actors[ai];
                if !a.alive() || a.side != 0 || a.tile < 0 {
                    continue;
                }
                let d = c.map.tile_dist(a.tile, t as i16);
                let lvl_b = (c.map.levels[a.tile as usize] - c.map.levels[t]).max(0) as i32;
                let ev = a.effective_vision() + lvl_b;
                if d <= ev && crate::hex::has_los(&c.map, a.tile, t as i16) {
                    tile_vis = true;
                    break;
                }
            }
            if !tile_vis {
                c.corpse_tile[t] = 0;
                c.corpse_max_hp[t] = 0;
                c.corpse_armor[t] = 0;
                c.corpse_armor_parts[t] = [-1; 4];
            }
        }
        // Compact turn queue to living visible actors only
        let mut ntq = [0u16; MAX_TQ];
        let mut nt = 0usize;
        for qi in c.tq_head..c.tq_tail {
            let u = c.turn_queue[qi] as usize;
            if u < c.n_actors && c.actors[u].alive() {
                ntq[nt] = u as u16;
                nt += 1;
            }
        }
        c.turn_queue = ntq;
        c.tq_head = 0;
        c.tq_tail = nt;
        if c.active_uid >= 0 {
            let au = c.active_uid as usize;
            if au >= c.n_actors || !c.actors[au].alive() || c.actors[au].non_combatant() {
                c.active_uid = -1;
            }
        }
        crate::policy::refresh_public_focus_blackboard(&mut c);

        // Public rear-guard belief prior strictly from visible enemies (0 hidden data -> 100% FoW invariant!)
        if sample_fog_belief && had_hidden && c.round <= 4 && n_vis_e > 0 {
            let mut my_core = 0usize;
            let mut vis_e_idxs = [0usize; MAX_ACTORS];
            let mut nv = 0usize;
            let mut is_zombie_front = false;
            let mut has_necro_vis = false;
            let mut e_cx = 0.0f32;
            let mut e_cy = 0.0f32;
            for i in 0..c.n_actors {
                let a = &c.actors[i];
                if !a.alive() || a.non_combatant() {
                    continue;
                }
                if a.side == 0 && !a.is_summon() {
                    my_core += 1;
                } else if a.side == 1 {
                    vis_e_idxs[nv] = i;
                    nv += 1;
                    if (a.flags & FL_IS_ZOMBIE) != 0 {
                        is_zombie_front = true;
                    }
                    if (a.skills & SK_RAISE_UNDEAD) != 0 {
                        has_necro_vis = true;
                    }
                    e_cx += c.map.pos_x[a.tile as usize] as f32;
                    e_cy += c.map.pos_y[a.tile as usize] as f32;
                }
            }
            if nv > 0 {
                e_cx /= nv as f32;
                e_cy /= nv as f32;
                let zf = is_zombie_front && !has_necro_vis;
                let target_tot = ((my_core as f32) * if zf { 2.0 } else { 1.65 }).round() as usize;
                let n_bel = target_tot.saturating_sub(nv).clamp(2, 7).min(MAX_ACTORS - c.n_actors);
                let mut fog_ts = [0i16; 64];
                let mut nf = 0usize;
                for t in 0..c.map.n_tiles {
                    if nf >= 64 {
                        break;
                    }
                    if c.occ_actor[t] >= 0 || c.map.static_blocked[t] != 0 {
                        continue;
                    }
                    let mut out_vis = true;
                    for ai in 0..c.n_actors {
                        let a = &c.actors[ai];
                        if a.alive() && a.side == 0 && a.tile >= 0 {
                            let d = c.map.tile_dist(t as i16, a.tile);
                            if d <= a.effective_vision() + 1 {
                                out_vis = false;
                                break;
                            }
                        }
                    }
                    if out_vis {
                        let dx = (c.map.pos_x[t] as f32) - e_cx;
                        let dy = (c.map.pos_y[t] as f32) - e_cy;
                        if dx * dx + dy * dy <= 121.0 {
                            fog_ts[nf] = t as i16;
                            nf += 1;
                        }
                    }
                }
                let mut brng = FastRng::new(rng_seed ^ 0x4B1D_9F33);
                for b_i in 0..n_bel.min(nf) {
                    let pick = (brng.next_u64() as usize) % (nf - b_i);
                    let ft = fog_ts[b_i + pick];
                    fog_ts.swap(b_i, b_i + pick);
                    let proto_i = vis_e_idxs[(brng.next_u64() as usize) % nv];
                    let mut na = c.actors[proto_i];
                    let nuid = c.n_actors;
                    na.uid = nuid as u16;
                    na.tile = ft;
                    na.fat = 0;
                    na.is_turn_done = 0;
                    na.wait_spent = 0;
                    if zf && b_i == 0 {
                        na.hp_max = 95;
                        na.hp = 95;
                        na.mdef = 15;
                        na.rdef = 15;
                        na.skills |= SK_RAISE_UNDEAD;
                        na.flags |= FL_HVT_CASTER;
                    } else if zf && b_i <= 4 {
                        na.hp_max = 180;
                        na.hp = 180;
                        na.msk = na.msk.max(75);
                        na.body_arm_max = 240;
                        na.body_arm = 240;
                        na.head_arm_max = 220;
                        na.head_arm = 220;
                        na.dmg_min = 75;
                        na.dmg_max = 100;
                        na.arm_mult = 1.40;
                        na.dir_mult = 0.45;
                        na.pri_ap = 6;
                        na.flags |= FL_IS_2H | FL_HVT_ELITE;
                        na.perks |= PERK_BATTLE_FORGED;
                    } else {
                        na.hp_max = ((na.hp_max as f32) * 1.25).round() as i16;
                        na.hp = na.hp_max;
                        na.msk += 8;
                        na.mdef += 5;
                    }
                    let sampled_init = na.effective_initiative() + (brng.randint(-12, 12) as f32);
                    c.actors[nuid] = na;
                    c.occ_actor[ft as usize] = nuid as i16;
                    c.insert_tq_belief_sampled(nuid as u16, sampled_init);
                    c.n_actors += 1;
                }
                c.init_actor_count = c.n_actors;
            }
        }
        c
    }
}

fn perk_str_to_bit(s: &str) -> u64 {
    match s {
        "perk.battle_forged" => PERK_BATTLE_FORGED,
        "perk.nimble" => PERK_NIMBLE,
        "perk.dodge" => PERK_DODGE,
        "perk.relentless" => PERK_RELENTLESS,
        "perk.underdog" => PERK_UNDERDOG,
        "perk.backstabber" => PERK_BACKSTABBER,
        "perk.berserk" => PERK_BERSERK,
        "perk.killing_frenzy" => PERK_KILLING_FRENZY,
        "perk.quick_hands" => PERK_QUICK_HANDS,
        "perk.rf_hybridization" => PERK_HYBRIDIZATION,
        "perk.duelist" => PERK_DUELIST,
        "perk.bullseye" => PERK_BULLSEYE,
        "perk.steel_brow" => PERK_STEEL_BROW,
        "perk.indomitable" => PERK_INDOMITABLE,
        "perk.adrenaline" => PERK_ADRENALINE,
        "perk.rotation" => PERK_ROTATION,
        "perk.recover" => PERK_RECOVER,
        "perk.mastery.shield" => PERK_SHIELD_MASTERY,
        "perk.rf_shield_sergeant" => PERK_SHIELD_SERGEANT,
        "perk.pathfinder" => PERK_PATHFINDER,
        "perk.overwhelm" => PERK_OVERWHELM,
        "perk.fast_adaption" => PERK_FAST_ADAPTION,
        "perk.coup_de_grace" => PERK_COUP_DE_GRACE,
        "perk.reach_advantage" => PERK_REACH_ADV,
        "perk.rf_decisive" => PERK_DECISIVE,
        "perk.rf_poise" => PERK_POISE,
        "perk.head_hunter" => PERK_HEAD_HUNTER,
        "perk.lone_wolf" => PERK_LONE_WOLF,
        "perk.executioner" => PERK_EXECUTIONER,
        "perk.mastery.polearm" => PERK_MAST_POLEARM,
        "perk.mastery.cleaver" => PERK_MAST_CLEAVER,
        "perk.mastery.mace" => PERK_MAST_MACE,
        "perk.mastery.hammer" => PERK_MAST_HAMMER,
        "perk.mastery.spear" => PERK_MAST_SPEAR,
        "perk.mastery.sword" => PERK_MAST_SWORD,
        "perk.mastery.throwing" => PERK_MAST_THROWING,
        "perk.mastery.crossbow" => PERK_MAST_XBOW,
        "perk.mastery.bow" => PERK_MAST_BOW,
        "perk.nine_lives" => PERK_NINE_LIVES,
        "perk.crippling_strikes" => PERK_CRIPPLING,
        "perk.fearsome" => PERK_FEARSOME,
        "perk.pale_ud_regenerative" => PERK_PALE_REGEN,
        "perk.anticipation" => PERK_ANTICIPATION,
        "perk.rf_sweeping_strikes" => PERK_SWEEPING_STRIKES,
        "perk.hold_out" => PERK_HOLD_OUT,
        "perk.rf_man_of_steel" => PERK_MAN_OF_STEEL,
        "perk.pale_ud_soften_blows" => PERK_SOFTEN_BLOWS,
        "perk.rf_target_practice" => PERK_TARGET_PRACTICE,
        "perk.rf_steady_brace" => PERK_STEADY_BRACE,
        "perk.rf_vigorous_assault" => PERK_VIGOROUS_ASSAULT,
        "perk.bgp_necro_flesh_of_iron" => PERK_FLESH_OF_IRON,
        "perk.bgp_necro_grandmaster" => PERK_NECRO_GRANDMASTER,
        "perk.rf_second_wind" => PERK_SECOND_WIND,
        "perk.rf_exude_confidence" => PERK_EXUDE_CONFIDENCE,
        "perk.rf_menacing" => PERK_MENACING,
        "perk.battle_flow" => PERK_BATTLE_FLOW,
        "perk.pale_ud_unlife" => PERK_PALE_UNLIFE,
        "perk.pale_ud_plague" => PERK_PALE_PLAGUE,
        "perk.pale_ud_rot_stench" => PERK_PALE_ROT_STENCH,
        "perk.pale_ud_soul_siphon" => PERK_PALE_SOUL_SIPHON,
        "perk.bgp_necro_fly_swarm" => PERK_NECRO_FLY_SWARM,
        "perk.rf_survival_instinct" => PERK_SURVIVAL_INSTINCT,
        "perk.rf_concussive_strikes" => PERK_CONCUSSIVE_STRIKES,
        "perk.rf_tempo" => PERK_TEMPO,
        "perk.shield_expert" => PERK_SHIELD_MASTERY,
        _ => 0,
    }
}

fn perk2_str_to_bit(s: &str) -> u64 {
    match s {
        "perk.rf_exploit_opening" => PERK2_EXPLOIT_OPENING,
        "perk.rf_skirmisher" => PERK2_SKIRMISHER,
        "perk.rf_bolster" => PERK2_BOLSTER,
        "perk.rf_phalanx" => PERK2_PHALANX,
        "perk.rf_rattle" => PERK2_RATTLE,
        "perk.rf_rebuke" => PERK2_REBUKE,
        "perk.rf_vigilant" => PERK2_VIGILANT,
        "perk.rf_sanguinary" => PERK2_SANGUINARY,
        "perk.rf_bloodlust" => PERK2_BLOODLUST,
        "perk.rf_from_all_sides" => PERK2_FROM_ALL_SIDES,
        "perk.rf_whirling_death" => PERK2_WHIRLING_DEATH,
        "perk.rf_long_reach" => PERK2_LONG_REACH,
        "perk.bgp_necro_regeneration" => PERK2_NECRO_REGEN,
        "perk.mastery.dagger" => PERK2_MAST_DAGGER,
        "perk.mastery.axe" => PERK2_MAST_AXE,
        "perk.rf_swordmaster_juggernaut" => PERK2_JUGGERNAUT,
        "perk.bgp_iron_juggernaut" => PERK2_BGP_IRON_JUGGERNAUT,
        "perk.bgp_necro_summon_mastery" | "perk.bgp_summon_mastery" => PERK2_BGP_SUMMON_MASTERY,
        "perk.rf_through_the_ranks" => PERK2_THROUGH_THE_RANKS,
        "perk.mastery.flail" => PERK2_MAST_FLAIL,
        "perk.rf_en_garde" => PERK2_EN_GARDE,
        "perk.bgp_devastating_blow" => PERK2_BGP_DEVASTATING_BLOW,
        "perk.rf_angler" => PERK2_ANGLER,
        "perk.rf_follow_up" => PERK2_FOLLOW_UP,
        "trait.ailing" => PERK2_AILING,
        "perk.resilient" => PERK2_RESILIENT,
        "trait.bleeder" => PERK2_BLEEDER,
        "effects.rf_status_resistance" => PERK2_STATUS_RES,
        "racial.goblin_ambusher" | "effects.poison_coat" | "effects.goblin_poison_coat" | "effects.goblin_poison_potion" => PERK2_GOBLIN_POISONER,
        _ => 0,
    }
}

fn eff2_str_to_bit(s: &str) -> u64 {
    match s {
        "effects.rf_covering_ally" => EFF2_COVERING_ALLY,
        "effects.bgp_guard_stance" | "effects.bgp_feint_guard" => EFF2_FEINT_GUARD,
        "effects.bgp_feint_haste" => EFF2_FEINT_HASTE,
        "effects.pale_rot_regen" => EFF2_PALE_ROT_REGEN,
        "effects.pale_death_burst" => EFF2_PALE_DEATH_BURST,
        "effects.hyena_fur_potion" | "effects.potion_of_hyena_blood" | "effects.hyena_potion" | "effects.rf_hyena_potion" => EFF2_HYENA_POTION,
        "effects.nine_lives" => EFF2_NINE_LIVES_BUFF,
        "effects.pale_corpse_poison" => EFF2_PALE_CORPSE_POISON,
        "effects.spider_poison" => EFF2_SPIDER_POISON,
        "effects.rf_bearded_blade" => EFF2_BEARDED_BLADE,
        "effects.rf_follow_up" => EFF2_FOLLOW_UP,
        _ => 0,
    }
}

fn eff_str_to_bit(s: &str) -> u64 {
    match s {
        "effects.shieldwall" => EFF_SHIELDWALL,
        "effects.spearwall" => EFF_SPEARWALL,
        "effects.riposte" => EFF_RIPOSTE,
        "effects.indomitable" => EFF_INDOMITABLE,
        "effects.adrenaline" => EFF_ADRENALINE,
        "effects.net" => EFF_NET,
        "effects.rooted" => EFF_ROOTED,
        "effects.web" => EFF_WEB,
        "effects.stunned" => EFF_STUNNED,
        "effects.dazed" => EFF_DAZED,
        "effects.staggered" => EFF_STAGGERED,
        "effects.distracted" => EFF_DISTRACTED,
        "effects.rf_take_aim" => EFF_TAKE_AIM,
        "racial.champion" => EFF_CHAMPION,
        "racial.unhold" => EFF_UNHOLD_RACIAL,
        "effects.withered" => EFF_WITHERED,
        "effects.goblin_poison" => EFF_POISONED,
        "effects.pale_unyielding" => EFF_UNYIELDING,
        "effects.pale_dead_command_status" => EFF_PALE_DEAD_CMD,
        "racial.ghost" => EFF_GHOST_RACIAL,
        "special.night" => EFF_SPECIAL_NIGHT,
        "quirk.soften_blows" => EFF_SOFTEN_QUIRK,
        "effects.pale_first_strike" => EFF_PALE_FIRST_STRIKE,
        "effects.pale_flesh_frenzy" => EFF_PALE_FLESH_FRENZY,
        "effects.pale_grave_blade_status" => EFF_PALE_GRAVE_BLADE,
        "effects.pale_living_bond" => EFF_PALE_LIVING_BOND,
        "effects.pale_prey" => EFF_PALE_PREY,
        "effects.rf_arrow_to_the_knee" | "effects.rf_arrow_to_the_knee_debuff" => EFF_KNEE_ARROW,
        "effects.rf_covered_by_ally" => EFF_COVERED_BY_ALLY,
        "effects.bgp_graft_bone" => EFF_GRAFT_BONE,
        "effects.bgp_graft_tendon" => EFF_GRAFT_TENDON,
        "effects.possessed_undead" => EFF_POSSESSED,
        "effects.bgp_necro_infusion" => EFF_INFUSED,
        "effects.bgp_curse_of_ages" => EFF_CURSED,
        "effects.rf_rattled" => EFF_RATTLED,
        "effects.rf_hold_steady" => EFF_HOLD_STEADY,
        "effects.pale_bound_soul" => EFF_PALE_BOUND_SOUL,
        "effects.insects" | "effects.insect_swarm" => EFF_INSECTS,
        "effects.bgp_undead_poison" => EFF_UNDEAD_POISON,
        "effects.berserker_rage" => EFF_BERSERKER_RAGE,
        "warcry_used" => EFF_WARCRY_USED,
        "effects.rf_hooked_shield" => EFF_HOOKED_SHIELD,
        "effects.rf_between_the_eyes" => EFF_BETWEEN_THE_EYES,
        "effects.rf_cheap_trick" => EFF_CHEAP_TRICK,
        "effects.rf_sprint" => EFF_SPRINT,
        "effects.rf_onslaught" => EFF_ONSLAUGHT,
        "effects.rf_deep_impact" => EFF_DEEP_IMPACT,
        "effects.sleeping" => EFF_SLEEPING,
        "effects.charmed" => EFF_CHARMED,
        "effects.hex_master" => EFF_HEX_MASTER,
        "effects.swallowed_whole" => EFF_SWALLOWED,
        "effects.bgp_vessel" => EFF_BGP_VESSEL,
        "effects.bgp_seal_vanguard" => EFF_BGP_SEAL_VANGUARD,
        "effects.bgp_seal_center" => EFF_BGP_SEAL_CENTER,
        "effects.bgp_seal_shadow" => EFF_BGP_SEAL_SHADOW,
        "effects.rf_commanded" => EFF_RF_COMMANDED,
        "effects.rf_dented_armor" => EFF_DENTED_ARMOR,
        "effects.berserker_mushrooms" => EFF_MUSHROOMS,
        _ => 0,
    }
}

fn unbake_r1_stat(cur_v: i32, base_v: i32, mult_v: f32) -> f32 {
    if (mult_v - 1.0).abs() < 1e-6 {
        return cur_v as f32;
    }
    if ((base_v as f32) * mult_v + 1e-6).floor() as i32 == cur_v {
        return base_v as f32;
    }
    let cand = ((cur_v as f32) / mult_v - 1e-6).ceil() as i32;
    if ((cand as f32) * mult_v + 1e-6).floor() as i32 == cur_v {
        return cand as f32;
    }
    (cur_v as f32) / mult_v
}

/// Parse a compact live public-state JSON (3-8 KB from Squirrel Plan B client!) into `FlatBattleState`.
/// Unlike full snapshots, live JSON omits empty flat tiles and only passes `width`, `height`, `round`,
/// `isNight`, `tiles_sparse` (`[x,y,lvl,bad,blk,blos,hide]`), and visible `actors` (zero hidden FoW data!).
pub fn parse_live_public_json(json_str: &str, rng_seed: u64) -> Result<(FlatBattleState, usize), String> {
    let v: Value = serde_json::from_str(json_str).map_err(|e| format!("live JSON error: {e}"))?;
    // If full snapshot `map.tiles` exists, delegate directly!
    if v.get("map").and_then(|m| m.get("tiles")).is_some() {
        let st = parse_snapshot_json(json_str, rng_seed)?;
        let ruid = v.get("rootUid").and_then(|x| x.as_u64()).unwrap_or(0) as usize;
        return Ok((st, ruid));
    }
    let width = v.get("w").or_else(|| v.get("width")).and_then(|x| x.as_u64()).unwrap_or(28).clamp(8, 32) as usize;
    let height = v.get("h").or_else(|| v.get("height")).and_then(|x| x.as_u64()).unwrap_or(24).clamp(8, 32) as usize;
    let n_tiles = (width * height).min(MAX_TILES);
    let is_night = v.get("night").or_else(|| v.get("isNight")).and_then(|x| x.as_bool()).unwrap_or(false);

    let mut fmap = FlatMap {
        width,
        height,
        n_tiles,
        is_night,
        pos_x: [0; MAX_TILES],
        pos_y: [0; MAX_TILES],
        levels: [0; MAX_TILES],
        tile_types: [0; MAX_TILES],
        bad_terrain: [0; MAX_TILES],
        static_blocked: [0; MAX_TILES],
        blocks_los: [0; MAX_TILES],
        hides_entity: [0; MAX_TILES],
        neighbors: [[-1; 6]; MAX_TILES],
        dist_mat: Vec::new(),
    };
    // Exact Battle Brothers even-q hex neighbor topology (verified bit-exact against snapshots_multi_v3.json!)
    let even_dirs: [(i32, i32); 6] = [(0, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0)];
    let odd_dirs: [(i32, i32); 6] = [(0, 1), (1, 1), (1, 0), (0, -1), (-1, 0), (-1, 1)];
    for x in 0..width {
        let dirs = if x % 2 == 0 { &even_dirs } else { &odd_dirs };
        for y in 0..height {
            let idx = x * height + y;
            if idx >= n_tiles { continue; }
            fmap.pos_x[idx] = x as i16;
            fmap.pos_y[idx] = y as i16;
            for d in 0..6 {
                let nx = x as i32 + dirs[d].0;
                let ny = y as i32 + dirs[d].1;
                if nx >= 0 && ny >= 0 && (nx as usize) < width && (ny as usize) < height {
                    fmap.neighbors[idx][d] = ((nx as usize) * height + (ny as usize)) as i16;
                }
            }
        }
    }
    if let Some(stiles) = v.get("tiles").and_then(|x| x.as_array()) {
        for row in stiles {
            if let Some(arr) = row.as_array() {
                if arr.len() >= 3 {
                    let x = arr[0].as_i64().unwrap_or(-1);
                    let y = arr[1].as_i64().unwrap_or(-1);
                    if x >= 0 && y >= 0 && (x as usize) < width && (y as usize) < height {
                        let idx = (x as usize) * height + (y as usize);
                        if idx < n_tiles {
                            fmap.levels[idx] = arr[2].as_i64().unwrap_or(0) as i8;
                            if arr.len() >= 4 { fmap.bad_terrain[idx] = arr[3].as_i64().unwrap_or(0) as u8; }
                            if arr.len() >= 5 { fmap.static_blocked[idx] = arr[4].as_i64().unwrap_or(0) as u8; }
                            if arr.len() >= 6 { fmap.blocks_los[idx] = arr[5].as_i64().unwrap_or(0) as u8; }
                            if arr.len() >= 7 { fmap.hides_entity[idx] = arr[6].as_i64().unwrap_or(0) as u8; }
                        }
                    }
                }
            }
        }
    }
    fmap.precompute_dist_mat();

    let mut state = FlatBattleState {
        map: Arc::new(fmap),
        actors: [FlatActor::default(); MAX_ACTORS],
        n_actors: 0,
        init_actor_count: 0,
        occ_actor: [-1; MAX_TILES],
        corpse_tile: [0; MAX_TILES],
        corpse_max_hp: [0; MAX_TILES],
        corpse_armor: [0; MAX_TILES],
        corpse_armor_parts: [[-1; 4]; MAX_TILES],
        turn_queue: [0; MAX_TQ],
        tq_head: 0,
        tq_tail: 0,
        round: v.get("round").and_then(|x| x.as_u64()).unwrap_or(1) as u16,
        oath: v.get("oath").and_then(|x| x.as_u64()).unwrap_or(0) as u8,
        gen82_living_tactics: v["g82Living"].as_bool().unwrap_or(false),
        g83_tac_mask: v.get("g83Tac").and_then(|x| x.as_u64()).unwrap_or(0) as u8,
        skel_free: v.get("freeSkel").and_then(|x| x.as_u64()).unwrap_or(0) as u8,
        zombie_free: v.get("freeZomb").and_then(|x| x.as_u64()).unwrap_or(0) as u8,
        corpse_pool: v.get("cPool").and_then(|x| x.as_u64()).unwrap_or(3) as u8,
        cshot_rem: v.get("csRem").and_then(|x| x.as_u64()).unwrap_or(3) as u8,
        lich_deployed: if v.get("lichDep").and_then(|x| x.as_bool()).unwrap_or(false) { 1 } else { 0 },
        rng: FastRng::new(rng_seed),
        p_dmg: 0,
        e_dmg: 0,
        p_kills: 0,
        e_kills: 0,
        soul_chain_marked_uid: -1,
        soul_bind_used: if v.get("sbUsed").and_then(|x| x.as_bool()).unwrap_or(false) { 1 } else { 0 },
        hold_steady_used: [0, 0],
        self_res: [(0, -1, -1, 0); 16],
        n_self_res: 0,
        focus_targets: [[-1, -1], [-1, -1]],
        active_uid: -1,
        tq_partial: v.get("tqPart").and_then(|x| x.as_bool()).unwrap_or(false),
        is_mirror: v.get("is_mirror").and_then(|x| x.as_bool()).unwrap_or(false)
            || v.get("kind").and_then(|x| x.as_str()) == Some("mirror"),
        legacy_g82: v.get("legacyG82").and_then(|x| x.as_bool()).unwrap_or(false),
        use_u_pve: {
            let ism = v.get("is_mirror").and_then(|x| x.as_bool()).unwrap_or(false)
                || v.get("kind").and_then(|x| x.as_str()) == Some("mirror");
            let lg = v.get("legacyG82").and_then(|x| x.as_bool()).unwrap_or(false);
            v.get("useUPve").and_then(|x| x.as_bool()).unwrap_or(!ism && !lg)
        },
        max_cands_override: {
            let lg = v.get("legacyG82").and_then(|x| x.as_bool()).unwrap_or(false);
            if lg {
                24
            } else {
                v.get("maxCands").and_then(|x| x.as_u64()).unwrap_or(0).min(64) as u8
            }
        },
        squad_focus_uid: -1,
        squad_line_anchor: v.get("squadLine").and_then(|x| x.as_i64()).unwrap_or(0).clamp(-3, 3) as i8,
        critical_budget_ms: v.get("criticalBudgetMs").and_then(|x| x.as_u64()).unwrap_or(0).min(1050) as u16,
        recent_kill_tile: -1,
        fire_tile_turns: [0; MAX_TILES],
        blitzkrieg_used: [0, 0],
        onslaught_used: [0, 0],
        soul_chain_avail: if v.get("canSChain").and_then(|x| x.as_bool()).unwrap_or(true) { 1 } else { 0 },
        soul_chain_thr: v.get("sChainThr").and_then(|x| x.as_u64()).unwrap_or(30).clamp(1, 100) as u8,
        soul_bind_avail: if v.get("canSBind").and_then(|x| x.as_bool()).unwrap_or(true) { 1 } else { 0 },
        skill_exec_seq: 1,
        pending_death_bursts: [(0, -1, 0, 0, 0, 0, 0); 8],
        n_pending_death_bursts: 0,
        death_burst_defer_depth: 0,
    };
    if let Some(ft_arr) = v.get("fireTiles").and_then(|x| x.as_array()) {
        for row in ft_arr {
            if let Some(arr) = row.as_array() {
                if arr.len() >= 2 {
                    let fx = arr[0].as_i64().unwrap_or(-1);
                    let fy = arr[1].as_i64().unwrap_or(-1);
                    if fx >= 0 && fy >= 0 && (fx as usize) < width && (fy as usize) < height {
                        let idx = (fx as usize) * height + (fy as usize);
                        if idx < n_tiles {
                            state.fire_tile_turns[idx] = arr.get(2).and_then(|x| x.as_u64()).unwrap_or(2).clamp(1, 10) as u8;
                        }
                    }
                }
            }
        }
    }

    // Parse strictly-public corpses, including optional per-part armor and Gen 84 self-res / 2H-weapon flags.
    if let Some(corpses) = v.get("corpses").and_then(|x| x.as_array()) {
        for row in corpses {
            if let Some(arr) = row.as_array() {
                if arr.len() >= 2 {
                    let cx = arr[0].as_i64().unwrap_or(-1);
                    let cy = arr[1].as_i64().unwrap_or(-1);
                    if cx >= 0 && cy >= 0 && (cx as usize) < width && (cy as usize) < height {
                        let idx = (cx as usize) * height + (cy as usize);
                        if idx < n_tiles {
                            let is_g = if arr.len() >= 5 && arr[4].as_i64().unwrap_or(0) != 0 { CORPSE_GUARD } else { 0u8 };
                            let is_ps = if arr.len() >= 6 && arr[5].as_i64().unwrap_or(0) != 0 { CORPSE_PALE_SHOT } else { 0u8 };
                            let is_sb = if arr.len() >= 7 && arr[6].as_i64().unwrap_or(0) != 0 { CORPSE_SOULBIND } else { 0u8 };
                            let is_sr = if arr.len() >= 12 && arr[11].as_i64().unwrap_or(0) != 0 { CORPSE_SELF_RES } else { 0u8 };
                            let is_2h = if arr.len() >= 13 && arr[12].as_i64().unwrap_or(0) != 0 { CORPSE_HIGH_WEP } else { 0u8 };
                            state.corpse_tile[idx] = CORPSE_PRESENT | is_g | is_ps | is_sb | is_sr | is_2h;
                            state.corpse_max_hp[idx] = arr.get(2).and_then(|x| x.as_i64()).unwrap_or(95).clamp(1, i16::MAX.into()) as i16;
                            state.corpse_armor[idx] = arr.get(3).and_then(|x| x.as_i64()).unwrap_or(80).clamp(0, 800) as i16;
                            for (part, dst) in state.corpse_armor_parts[idx].iter_mut().enumerate() {
                                *dst = arr.get(7 + part).and_then(Value::as_i64).unwrap_or(-1).clamp(-1, i16::MAX.into()) as i16;
                            }
                        }
                    }
                }
            }
        }
    }

    let root_id_match = v.get("rootId").and_then(|x| x.as_i64()).unwrap_or(-1);
    let mut root_uid = 0usize;
    let mut ext_ids: [i64; MAX_ACTORS] = [-1; MAX_ACTORS];
    let mut explicit_lw: [Option<bool>; MAX_ACTORS] = [None; MAX_ACTORS];
    let mut has_live_reach_arr: [bool; MAX_ACTORS] = [false; MAX_ACTORS];
    if let Some(raw_a) = v.get("actors").and_then(|x| x.as_array()) {
        for av in raw_a.iter().take(MAX_ACTORS) {
            let uid = state.n_actors;
            let ext_id = av.get("id").and_then(|x| x.as_i64()).unwrap_or(-2);
            ext_ids[uid] = ext_id;
            if root_id_match >= 0 && ext_id == root_id_match {
                root_uid = uid;
            }
            let mut a = FlatActor::default();
            a.uid = uid as u16;
            a.side = if av.get("side").and_then(|x| x.as_i64()).unwrap_or(1) == 0 { 0 } else { 1 };
            a.orig_side = a.side;
            a.faction = av.get("fac").and_then(|x| x.as_u64()).unwrap_or(a.side as u64) as u8;
            a.xp_val = av.get("xp").and_then(|x| x.as_i64()).unwrap_or(200).clamp(1, 3000) as i16;
            let ax = av.get("x").and_then(|x| x.as_i64()).unwrap_or(0).clamp(0, (width - 1) as i64) as usize;
            let ay = av.get("y").and_then(|x| x.as_i64()).unwrap_or(0).clamp(0, (height - 1) as i64) as usize;
            a.tile = (ax * height + ay) as i16;
            a.flags = FL_ALIVE;
            if a.side != 0 {
                a.flags2 |= FL2_PUBLIC_VIS_ROUND;
                a.effects2 |= EFF2_NON_PLAYER_CTRL;
            }
            if let Some(npc) = av.get("nonPC").and_then(|x| x.as_bool()) {
                if npc {
                    a.effects2 |= EFF2_NON_PLAYER_CTRL;
                } else {
                    a.effects2 &= !EFF2_NON_PLAYER_CTRL;
                }
            }
            a.hp = av.get("hp").and_then(|x| x.as_i64()).unwrap_or(60) as i16;
            a.hp_max = av.get("hpMax").and_then(|x| x.as_i64()).unwrap_or(a.hp as i64).max(1) as i16;
            a.body_arm = av.get("bArm").and_then(|x| x.as_i64()).unwrap_or(0) as i16;
            a.body_arm_max = av.get("bArmMax").and_then(|x| x.as_i64()).unwrap_or(a.body_arm as i64).max(1) as i16;
            a.head_arm = av.get("hArm").and_then(|x| x.as_i64()).unwrap_or(0) as i16;
            a.head_arm_max = av.get("hArmMax").and_then(|x| x.as_i64()).unwrap_or(a.head_arm as i64).max(1) as i16;
            a.fat = av.get("fat").and_then(|x| x.as_i64()).unwrap_or(0) as i16;
            a.fat_max = av.get("fatMax").and_then(|x| x.as_i64()).unwrap_or(100).max(1) as i16;
            a.ap = av.get("ap").and_then(|x| x.as_i64()).unwrap_or(9) as i16;
            a.ap_max = av.get("apMax").and_then(|x| x.as_i64()).unwrap_or(9) as i16;
            a.msk = av.get("msk").and_then(|x| x.as_i64()).unwrap_or(65) as i16;
            a.rsk = av.get("rsk").and_then(|x| x.as_i64()).unwrap_or(45) as i16;
            a.mdef = av.get("mdef").and_then(|x| x.as_i64()).unwrap_or(10) as i16;
            a.rdef = av.get("rdef").and_then(|x| x.as_i64()).unwrap_or(10) as i16;
            a.base_mdef = a.mdef;
            a.base_rdef = a.rdef;
            a.r1_msk_unbaked = a.msk as f32;
            a.r1_rsk_unbaked = a.rsk as f32;
            a.r1_mdef_unbaked = a.mdef as f32;
            a.r1_rdef_unbaked = a.rdef as f32;
            a.init = av.get("init").and_then(|x| x.as_i64()).unwrap_or(100) as i16;
            a.base_init = a.init;
            a.r1_init_base = a.init;
            a.dmg_min = av.get("dMin").and_then(|x| x.as_i64()).unwrap_or(35) as i16;
            a.dmg_max = av.get("dMax").and_then(|x| x.as_i64()).unwrap_or(55) as i16;
            if let Some(sd) = av.get("shDmg").and_then(|x| x.as_i64()) {
                if sd > 0 { a.sh_dmg = sd.clamp(1, 200) as i16; }
            }
            a.arm_mult = av.get("armM").and_then(|x| x.as_f64()).unwrap_or(1.0) as f32;
            a.dir_mult = av.get("dirM").and_then(|x| x.as_f64()).unwrap_or(0.30) as f32;
            a.brav = av.get("brav").and_then(|x| x.as_i64()).unwrap_or(55) as i16;
            a.surr_bonus = av.get("surrB").and_then(|x| x.as_f64()).unwrap_or(5.0) as f32;
            a.surr_def = av.get("surrD").and_then(|x| x.as_f64()).unwrap_or(0.0) as f32;
            a.vision = av.get("vis").and_then(|x| x.as_i64()).unwrap_or(7) as i8;
            a.reach = av.get("reach").and_then(|x| x.as_i64()).unwrap_or(6) as i8;
            a.base_reach = av.get("bReach").and_then(|x| x.as_i64()).unwrap_or(2) as i8;
            a.fat_rec = av.get("fatRec").and_then(|x| x.as_i64()).unwrap_or(15) as i16;
            a.base_stamina = av.get("baseStam").and_then(|x| x.as_i64()).unwrap_or(a.fat_max as i64).clamp(1, 500) as i16;
            if let Some(os) = av.get("origSide").and_then(|x| x.as_i64()) {
                a.orig_side = if os == 0 { 0 } else { 1 };
            }
            a.morale = av.get("mor").and_then(|x| x.as_i64()).unwrap_or(3) as i8;
            a.pri_ap = av.get("pAp").and_then(|x| x.as_i64()).unwrap_or(4).clamp(2, 9) as i8;
            a.pri_fat = av.get("pFat").and_then(|x| x.as_i64()).unwrap_or(10).clamp(0, 40) as i8;
            a.pri_max_r = av.get("pMaxR").and_then(|x| x.as_i64()).unwrap_or(1).clamp(1, 10) as i8;
            a.pri_hit_b = av.get("pHitB").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            a.pri_dist_pen = av.get("pDistP").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            a.ideal_range = a.pri_max_r.max(1);
            a.tiles_moved = av.get("tm").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            a.used_skill = av.get("us").and_then(|x| x.as_u64()).unwrap_or(0) as u8;
            a.wait_spent = av.get("ws").and_then(|x| x.as_u64()).unwrap_or(0) as u8;
            a.is_turn_done = (av["turnDone"].as_i64() == Some(1) || av["turnDone"].as_bool() == Some(true)) as u8;
            a.pri_is_cascade = av["pCascade"].as_bool().unwrap_or(false);
            a.turn_started = (av["turnStarted"].as_i64() == Some(1)) as u8;
            a.berserk_spent = av.get("bs").and_then(|x| x.as_u64()).unwrap_or(0) as u8;
            a.quick_hands_spent = av.get("qhs").and_then(|x| x.as_u64()).unwrap_or(0) as u8;
            a.spear_mastery_spent = if av.get("spUsed").and_then(|x| x.as_bool()).unwrap_or(false) { 1 } else { 0 };
            if let Some(pp) = av.get("pPierce").and_then(|x| x.as_u64()) {
                a.pri_is_pierce = if pp != 0 { 1 } else { 0 };
            }
            if let Some(wm) = av.get("wepM").and_then(|x| x.as_u64()) {
                if (wm & (1 << 0)) != 0 { a.flags |= FL_HAS_POLEARM_WEP; }
                if (wm & (1 << 1)) != 0 { a.flags |= FL_HAS_CLEAVER_WEP; }
                if (wm & (1 << 2)) != 0 { a.flags2 |= FL2_HAS_MACE_WEP; }
                if (wm & (1 << 3)) != 0 { a.flags2 |= FL2_HAS_HAMMER_WEP; }
                if (wm & (1 << 4)) != 0 { a.flags2 |= FL2_HAS_SWORD_WEP; }
                if (wm & (1 << 5)) != 0 { a.flags2 |= FL2_HAS_SPEAR_WEP; a.pri_is_pierce = 1; }
                if (wm & (1 << 6)) != 0 { a.flags2 |= FL2_HAS_FLAIL_WEP; }
                if (wm & (1 << 7)) != 0 { a.flags2 |= FL2_HAS_FIREARM; }
                if (wm & (1 << 8)) != 0 { a.flags2 |= FL2_HAS_DAGGER_WEP; }
            }
            if av.get("isSoulCol").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_SOUL_COLLECTIBLE; }
            if av.get("isSoulBnd").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_SOULBOUND_CORPSE_SRC; }
            a.skills = SK_PRIMARY_MELEE;
            if av.get("is2H").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_2H; }
            if av.get("isRng").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.flags |= FL_IS_RANGED;
                if av.get("isLoad").and_then(|x| x.as_bool()).unwrap_or(true) { a.flags |= FL_IS_LOADED; }
                if av.get("isXbow").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_XBOW; a.skills |= SK_RELOAD; }
                if av.get("isBow").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_BOW; }
                if av.get("isThrow").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_THROW; }
                a.ammo = av.get("ammo").and_then(|x| x.as_i64()).unwrap_or(10) as i8;
                a.skills |= SK_PRIMARY_RANGED;
            }
            if av.get("isZomb").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_ZOMBIE | FL_UNDEAD; }
            if av.get("canDecap").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_DECAPITATE; }
            if av.get("canTA").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_TAKE_AIM; }
            if av.get("canAim").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_AIMED_SHOT; }
            if av.get("hasSh").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.flags |= FL_HAS_SHIELD;
                a.sh_cond = av.get("shC").and_then(|x| x.as_i64()).unwrap_or(32).clamp(1, 120) as i16;
                a.sh_mdef = av.get("shM").and_then(|x| x.as_i64()).unwrap_or(15).clamp(0, 45) as i16;
                a.sh_rdef = av.get("shR").and_then(|x| x.as_i64()).unwrap_or(15).clamp(0, 45) as i16;
                a.skills |= SK_SHIELDWALL;
            }
            if av.get("isUd").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_UNDEAD; }
            if av.get("isSkel").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_SKELETON | FL_UNDEAD; }
            if av.get("isLich").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_LICH | FL_UNDEAD; state.lich_deployed = 1; }
            if av.get("isSum").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_SUMMON; }
            if av.get("isBeast").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_BEAST; }
            if av.get("isUnhold").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.flags |= FL_BEAST | FL_HVT_ELITE | FL_IMM_KB | FL_IMM_DISARM;
                a.effects |= EFF_UNHOLD_RACIAL;
                a.perks2 |= PERK2_RATTLE_ANY_WEP;
            }
            if av.get("canWeb").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_WEB; }
            if av.get("canFling").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_FLING_BACK; }
            if av.get("canChg").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_HAS_CHARGE; }
            if av.get("canLB").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_HAS_LINE_BREAKER; }
            if av.get("canWC").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_HAS_WARCRY; }
            if av.get("wcUsed").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_WARCRY_USED; }
            if av.get("hasBan").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_HAS_BANNER; }
            if av.get("canScream").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_HAS_HORRIFIC_SCREAM; }
            if av.get("canHorror").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.push_skill_slot(SkillSlot { ssid: SSID_HORROR, ap_cost: 6, fat_cost: 0, min_r: 1, max_r: 8, hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 0, flags: SSLOT_FL_MORALE | SSLOT_FL_USABLE, dir_mult_pct: 0, sec_flags: 0 });
            }
            if av.get("canMiasma").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.push_skill_slot(SkillSlot { ssid: SSID_MIASMA, ap_cost: 6, fat_cost: 0, min_r: 1, max_r: 8, hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 0, flags: SSLOT_FL_AOE | SSLOT_FL_USABLE, dir_mult_pct: 0, sec_flags: 0 });
            }
            if av.get("isAvat").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_IS_PLAYER_AVATAR; }
            if av.get("hasLW").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_LONE_WOLF; }
            if av.get("isInd").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_INDOMITABLE; }
            if av.get("isSpw").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_SPEARWALL; }
            if let Some(rs) = av.get("rageSt").and_then(|x| x.as_u64()) {
                if rs > 0 {
                    a.effects |= EFF_BERSERKER_RAGE;
                    a.berserk_rage_stacks = rs.min(6) as u8;
                }
            }
            if av.get("immStun").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IMM_STUN; }
            if av.get("immKB").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IMM_KB; }
            if av.get("immRoot").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IMM_ROOT; }
            if av.get("immDis").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IMM_DISARM; }
            if av.get("immDaze").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_IMM_DAZE; }
            if av.get("immBleed").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IMM_BLEED; }
            if av.get("immPois").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_IMM_POISON; }
            if av.get("immLeg").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_IMM_LEG; }
            if av.get("immHead").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_IMM_HEAD; }
            if av.get("isFBeast").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_FRIENDLY_BEAST; }
            if av.get("hasFlyMinion").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_FLY_SWARM_MINION; }
            if av.get("hasHyenaP").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_HYENA_POTION; }
            if av.get("hasBleeder").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_BLEEDER; }
            if av.get("hasStRes").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_STATUS_RES; }
            if av.get("isChief").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_CHIEF; }
            if av.get("isCaster").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_HVT_CASTER; }
            if av.get("isHvt").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_HVT_ELITE; }
            if av.get("isGhost").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_GHOST_RACIAL; a.flags |= FL_HVT_CASTER; }
            if av.get("isChamp").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_CHAMPION; a.flags |= FL_HVT_ELITE; }
            if av.get("canRec").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_RECOVER; }
            if av.get("canInd").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_INDOMITABLE; }
            if av.get("canAdr").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_ADRENALINE; }
            if av.get("canNet").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_THROW_NET; }
            if av.get("canStun").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_STUN; }
            if av.get("canDis").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_DISARM; }
            if av.get("canRot").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_ROTATION; }
            if av.get("canFw").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_FOOTWORK; }
            if av.get("canSpw").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_SPEARWALL; }
            if av.get("canAoe").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_AOE_SWEEP; }
            if av.get("canSplit").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_AOE_SPLIT; }
            if av.get("canThresh").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_AOE_THRESH_REAP; }
            if av.get("canReap").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_AOE_THRESH_REAP; a.flags2 |= FL2_AOE_IS_REAP; }
            if av.get("canJug").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_JUGGERNAUT_CHARGE;
                a.perks2 |= PERK2_JUGGERNAUT;
            }
            if av.get("hasSumM").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks2 |= PERK2_BGP_SUMMON_MASTERY;
            }
            if av.get("isFenc").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_FENCING_SWORD; }
            if av.get("canKnee").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_ARROW_KNEE; }
            if av.get("canCov").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_COVER_ALLY; }
            if av["canPuncture"].as_bool().unwrap_or(false) {
                a.skills |= SK_PUNCTURE;
                a.puncture_ap = av["puAp"].as_i64().unwrap_or(4).clamp(1, 9) as i8;
                a.puncture_fat = av["puFat"].as_i64().unwrap_or(20).clamp(0, 50) as i8;
            }
            if av.get("canKB").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_KNOCK_BACK; }
            if av.get("canRepel").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_REPEL; }
            if av.get("canPummel").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_PUMMEL; }
            if av.get("canHook").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_HOOK;
                a.hook_ap = av.get("hkAp").and_then(|x| x.as_i64()).unwrap_or(5).clamp(1, 9) as i8;
                a.hook_fat = av.get("hkFat").and_then(|x| x.as_i64()).unwrap_or(19).clamp(0, 40) as i8;
            }
            if av.get("canShBash").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_SHIELD_BASH; }
            if av.get("canSplitSh").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_SPLIT_SHIELD; }
            if av.get("canSand").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_POCKET_SAND;
                a.pocket_sand_uses = av.get("sandU").and_then(|x| x.as_u64()).unwrap_or(2).min(8) as u8;
            }
            if av.get("canDirt").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_THROW_DIRT; }
            if av.get("canPass").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_PASSING_STEP; }
            if av.get("psRdy").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.passing_step_ready = 1;
            } else if av.get("psRdy").is_none()
                && av.get("passRdy").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false)
            {
                a.passing_step_ready = 1;
            }
            if av.get("mcRdy").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.move_under_cover_ready = 1;
            }
            if let Some(gg_arr) = av.get("ggTiles").and_then(|x| x.as_array()) {
                for ggt in gg_arr.iter().take(8) {
                    if let Some(xy) = ggt.as_array() {
                        if xy.len() >= 2 {
                            let gx = xy[0].as_i64().unwrap_or(-1);
                            let gy = xy[1].as_i64().unwrap_or(-1);
                            if gx >= 0 && gy >= 0 && (gx as usize) < width && (gy as usize) < height {
                                let gidx = ((gx as usize) * height + (gy as usize)) as i16;
                                a.add_gain_ground_tile(gidx);
                            }
                        }
                    }
                }
            }
            if av.get("canHold").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_HOLD_STEADY; }
            if av.get("hasGPois").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_GOBLIN_POISONER; }
            if let Some(spc) = av.get("spCoat").and_then(|x| x.as_u64()) {
                a.spider_coat_attacks = spc.min(10) as u8;
            }
            if av.get("ratNoWep").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_RATTLE_ANY_WEP; }
            if let Some(bm) = av.get("bombs").and_then(|x| x.as_u64()) {
                a.bomb_mask |= (bm & 0xFF) as u8;
            }
            if let Some(st_v) = av.get("smSt").and_then(|x| x.as_u64()) {
                a.sm_stance = st_v.min(3) as u8;
            }
            if let Some(nt) = av.get("nachT").and_then(|x| x.as_u64()) {
                a.nach_tier = nt.min(3) as u8;
            }
            if av.get("isSleep").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_SLEEPING; }
            if let Some(ct) = av.get("charmT").and_then(|x| x.as_i64()) {
                if ct > 0 {
                    a.effects |= EFF_CHARMED;
                    a.charm_turns = ct.clamp(1, 20) as i8;
                }
            } else if av.get("isCharm").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects |= EFF_CHARMED;
                a.charm_turns = 1;
            }
            if let Some(bs) = av.get("bleedSt").and_then(|x| x.as_u64()) {
                if bs > 0 {
                    a.bleed_stacks = bs.min(60) as i8;
                    a.bleed_turns = 1;
                }
            }
            if av.get("bleedTurn").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.bleed_ticked_round = state.round;
            }
            if let Some(bn) = av.get("bleedNew").and_then(|x| x.as_u64()) {
                a.bleed_added_this_turn = bn.min(60) as u8;
            }
            if av.get("canHex").and_then(|x| x.as_bool()).unwrap_or(false) { a.tac_abil_mask |= TAC_MON_HEX; }
            if av.get("canCharm").and_then(|x| x.as_bool()).unwrap_or(false) { a.tac_abil_mask |= TAC_MON_CHARM; }
            if av.get("canFeast").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.tac_abil_mask |= TAC_MON_FEAST;
                if a.nach_tier == 0 { a.nach_tier = 1; }
            }
            if av.get("canSwallow").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.tac_abil_mask |= TAC_MON_SWALLOW | TAC_MON_FEAST;
                a.nach_tier = a.nach_tier.max(3);
            }
            if av.get("canSHook").and_then(|x| x.as_bool()).unwrap_or(false) { a.tac_abil_mask |= TAC_MON_SERPENT_HOOK; }
            if av.get("canGrowSh").and_then(|x| x.as_bool()).unwrap_or(false) { a.tac_abil_mask |= TAC_MON_GROW_SHIELD; }
            if av.get("canShRoot").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_SHAMAN_ROOT; }
            if av.get("canIns").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_INSECTS; }
            if av.get("canGWhip").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_GOBLIN_WHIP; }
            if av.get("canHGon").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_FIRE_HANDGONNE; a.flags2 |= FL2_HAS_FIREARM; }
            if av.get("canMort").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_FIRE_MORTAR;
                a.mortar_loaded = if av.get("mLoad").and_then(|x| x.as_bool()).unwrap_or(true) { 1 } else { 0 };
            }
            if av.get("canLMort").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_LOAD_MORTAR; }
            if av.get("canRip").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_RIPOSTE; }
            if av.get("canRally").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_RALLY;
                if !a.is_undead() && (a.flags & FL_HAS_POLEARM_WEP) != 0 && av.get("hasBan").is_none() {
                    a.flags2 |= FL2_HAS_BANNER;
                }
            }
            if av.get("canPois").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_SPIDER_BITE; }
            if av.get("canSumS").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_SUMMON_SKEL; }
            if av.get("canSumZ").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_SUMMON_ZOMBIE; }
            if av.get("canBgpRaise").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_BGP_RAISE;
                a.raise_ap = av.get("rAp").and_then(|x| x.as_i64()).unwrap_or(3).clamp(1, 9) as i8;
                a.raise_fat = av.get("rFat").and_then(|x| x.as_i64()).unwrap_or(14).clamp(0, 40) as i8;
                a.raise_range = av.get("rRng").and_then(|x| x.as_i64()).unwrap_or(99).clamp(1, 99) as i8;
            }
            if av.get("canRaise").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_RAISE_UNDEAD; }
            if av.get("canCE").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_CORPSE_EXP; }
            if av.get("canCurse").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_CURSE_AGES; }
            if av.get("canWeaken").and_then(Value::as_bool).unwrap_or(false) {
                a.skills |= SK_PALE_WEAKEN;
                a.weaken_aoe = av["wkAOE"].as_bool().unwrap_or(state.oath == 2);
                a.weaken_ap = av["wkAp"].as_i64().unwrap_or(if a.weaken_aoe { 4 } else { 5 }).clamp(1, 9) as i8;
                a.weaken_fat = av["wkFat"].as_i64().unwrap_or(12).clamp(0, 40) as i8;
                a.weaken_range = av["wkRng"].as_i64().unwrap_or(if a.weaken_aoe { 6 } else { 5 }).clamp(2, 99) as i8;
                if av["wkUsed"].as_bool().unwrap_or(false) {
                    a.weaken_cast_round = state.round;
                }
            }
            a.weaken_turns = av["wkTurns"].as_i64().unwrap_or(0).clamp(0, 20) as i8;
            if a.weaken_turns > 0 {
                a.weaken_penalty = av["wkPenalty"].as_i64().unwrap_or(2).clamp(0, 100) as i8;
            }
            a.wight_order = av["wightOrder"].as_bool().unwrap_or(false) && state.round <= 5;
            if av.get("canCShot").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_PALE_CORPSE_SHOT;
                a.cshot_fat = av.get("csFat").and_then(|x| x.as_i64()).unwrap_or(20).clamp(0, 40) as i8;
            }
            if av.get("canSStrike").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_PALE_SOUL_STRIKE; }
            if av.get("canSChain").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_PALE_SOUL_CHAIN; }
            if av.get("canSBind").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_PALE_SOUL_BIND; }
            if av.get("canPoss").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_POSSESS;
                a.possess_ap = av.get("posAp").and_then(|x| x.as_i64()).unwrap_or(4).clamp(1, 9) as i8;
                a.possess_fat = av.get("posFat").and_then(|x| x.as_i64()).unwrap_or(16).clamp(0, 40) as i8;
                a.possess_range = av.get("posRng").and_then(|x| x.as_i64()).unwrap_or(99).clamp(1, 99) as i8;
            }
            if av.get("canInf").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_INFUSE; }
            if av.get("canReforge").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_FLESH_REFORGE;
                a.reforge_ap = av.get("rfAp").and_then(|x| x.as_i64()).unwrap_or(4).clamp(1, 9) as i8;
                a.reforge_fat = av.get("rfFat").and_then(|x| x.as_i64()).unwrap_or(15).clamp(0, 40) as i8;
                a.reforge_range = av.get("rfRng").and_then(|x| x.as_i64()).unwrap_or(5).clamp(1, 9) as i8;
            }
            if av.get("canUnlLich").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_UNLEASH_LICH; }
            if av.get("canUnlPet").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_HAS_UNLEASH_PET; }
            if av.get("isGhostCls").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_IS_ENEMY_GHOST; }
            if av.get("isBerserker").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_IS_ORC_BERSERKER; }
            if av.get("bagNet").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_BAG_NET; }
            if av.get("bagWhip").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_BAG_WHIP; }
            if av.get("bagPole").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_BAG_POLEARM; }
            if av.get("bagJav").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_BAG_JAVELIN; }
            if av.get("bagDag").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_BAG_DAGGER; }
            if av.get("bagTAxe").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_BAG_JAVELIN; a.flags2 |= FL2_BAG_THROW_AXE; }
            if av.get("bagHGon").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_BAG_HANDGONNE; }
            if let Some(bs_arr) = av.get("bagSlots").and_then(|x| x.as_array()) {
                for bitem in bs_arr.iter().take(MAX_BAG_WEAPON_SLOTS) {
                    if let Some(ba) = bitem.as_array() {
                        if ba.len() >= 10 {
                            let kind = ba[0].as_u64().unwrap_or(0).min(6) as u8;
                            let slot = BagWeaponSlot {
                                kind,
                                ap_cost: ba[1].as_i64().unwrap_or(4).clamp(1, 9) as i8,
                                fat_cost: ba[2].as_i64().unwrap_or(10).clamp(0, 40) as i8,
                                min_r: ba[3].as_u64().unwrap_or(1).clamp(1, 8) as u8,
                                max_r: ba[4].as_u64().unwrap_or(1).clamp(1, 10) as u8,
                                hit_bonus: ba[5].as_i64().unwrap_or(0).clamp(-30, 40) as i8,
                                dmg_min: ba[6].as_i64().unwrap_or(30).clamp(1, 300) as i16,
                                dmg_max: ba[7].as_i64().unwrap_or(45).clamp(1, 350) as i16,
                                arm_mult_pct: ba[8].as_u64().unwrap_or(100).clamp(10, 255) as u8,
                                dir_mult_pct: ba[9].as_u64().unwrap_or(30).clamp(0, 100) as u8,
                                ammo: ba.get(10).and_then(|x| x.as_u64()).unwrap_or(0).min(30) as u8,
                                flags: ba.get(11).and_then(|x| x.as_u64()).unwrap_or(0).min(255) as u8,
                                _pad: 0,
                            };
                            match kind {
                                BAG_WEP_REACH_2H => a.flags |= FL_BAG_POLEARM,
                                BAG_WEP_THROWING => a.flags |= FL_BAG_JAVELIN,
                                BAG_WEP_DAGGER => a.flags2 |= FL2_BAG_DAGGER,
                                BAG_WEP_HANDGONNE if (slot.flags & BAG_FL_LOADED) != 0 => a.flags2 |= FL2_BAG_HANDGONNE,
                                BAG_WEP_WHIP => a.flags |= FL_BAG_WHIP,
                                _ => {}
                            }
                            a.push_bag_weapon(slot);
                        }
                    }
                }
            }
            if av.get("offNet").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_HAS_OFFHAND_NET; }
            if av.get("hasBF").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_BATTLE_FORGED; }
            if av.get("hasNim").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks |= PERK_NIMBLE;
                a.nimble_hp = av.get("nimHp").and_then(|x| x.as_f64()).unwrap_or(0.52).clamp(0.50, 1.0) as f32;
                a.nimble_arm = av.get("nimArm").and_then(|x| x.as_f64()).unwrap_or(0.77).clamp(0.75, 1.0) as f32;
            }
            if av.get("hasQH").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_QUICK_HANDS; }
            if av.get("hasUnd").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_UNDERDOG; }
            if av.get("hasPoise").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks |= PERK_POISE;
                a.poise_hp = av.get("poiHp").and_then(|x| x.as_f64()).unwrap_or(0.72).clamp(0.70, 1.0) as f32;
                a.poise_arm = av.get("poiArm").and_then(|x| x.as_f64()).unwrap_or(0.80).clamp(0.80, 1.0) as f32;
            }
            if av.get("hasVA").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_VIGOROUS_ASSAULT; }
            if av.get("hasDuel").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_DUELIST; }
            if av.get("hasDec").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_DECISIVE; }
            if av.get("hasSWind").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_SECOND_WIND; }
            if av.get("hasBsk").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_BERSERK; }
            if av.get("hasKF").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_KILLING_FRENZY; }
            if av.get("hasDod").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_DODGE; }
            if av.get("hasRel").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_RELENTLESS; }
            if av.get("hasFear").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_FEARSOME; }
            if av.get("hasMen").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_MENACING; }
            if av.get("hasBull").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_BULLSEYE; }
            if av.get("hasTTR").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_THROUGH_THE_RANKS; }
            if av.get("hasMFl").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_MAST_FLAIL; }
            if av.get("hasCrip").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_CRIPPLING; }
            if av.get("hasCdG").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_COUP_DE_GRACE; }
            if av.get("hasBFlow").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_BATTLE_FLOW; }
            if av.get("hasExude").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_EXUDE_CONFIDENCE; }
            if av.get("hasShSgt").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_SHIELD_SERGEANT; }
            if av.get("hasHOut").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_HOLD_OUT; }
            if av.get("hasHH").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_HEAD_HUNTER; }
            if av.get("hasBStab").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_BACKSTABBER; }
            if av.get("hasLR").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_LONG_REACH; }
            if av.get("hasMSp").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_MAST_SPEAR; }
            if av.get("hasSI").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_SURVIVAL_INSTINCT; }
            if av.get("hasConc").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_CONCUSSIVE_STRIKES; }
            if av.get("hasTmp").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_TEMPO; }
            if av.get("hasExp").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_EXPLOIT_OPENING; }
            if av.get("hasSkr").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_SKIRMISHER; }
            if av.get("hasBls").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_BOLSTER; }
            if av.get("hasPhx").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_PHALANX; }
            if av.get("hasRat").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_RATTLE; }
            if av.get("hasReb").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_REBUKE; }
            if av.get("hasVig").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_VIGILANT; }
            if av.get("hasSwp").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_SWEEPING_STRIKES; }
            if av.get("swpAct").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_SWEEPING_ACTIVE; }
            if av.get("hasWD").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_WHIRLING_DEATH; }
            if let Some(wds) = av.get("wdSt").and_then(|x| x.as_u64()) {
                a.whirling_death_stacks = wds.min(60) as u8;
                if a.whirling_death_stacks > 0 { a.perks2 |= PERK2_WHIRLING_DEATH; }
            }
            if av.get("hasFAS").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_FROM_ALL_SIDES; }
            if let Some(fas) = av.get("fasSt").and_then(|x| x.as_u64()) {
                a.from_all_sides_stacks = fas.min(60) as u8;
            }
            if av.get("hasSBrc").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_STEADY_BRACE; }
            if av.get("sbrcBrk").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_STEADY_BRACE_BROKEN; }
            if av.get("hasMoS").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_MAN_OF_STEEL; }
            if av.get("hasFUp").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_FOLLOW_UP; }
            if av.get("isFUp").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_FOLLOW_UP; }
            if let Some(fup) = av.get("fUpP").and_then(|x| x.as_u64()) {
                a.follow_up_procs = fup.min(20) as u8;
            }
            if av.get("hasAng").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_ANGLER; }
            if av.get("angNet").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_ANGLER_NET_6AP; }
            if av.get("isBBlade").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_BEARDED_BLADE; }
            if av.get("isTA").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_TAKE_AIM; }
            if let Some(rt) = av.get("ratT").and_then(|x| x.as_i64()) {
                if rt > 0 {
                    a.effects |= EFF_RATTLED;
                    a.rattled_turns = rt.clamp(1, 5) as i8;
                }
            } else if av.get("isRat").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects |= EFF_RATTLED;
                a.rattled_turns = a.rattled_turns.max(1);
            }
            if av.get("isLind").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_LINDWURM_FLAG; }
            if av.get("immFire").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_IMM_FIRE; }
            if av.get("hasRes").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_RESILIENT; }
            if av.get("hasAil").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_AILING; }
            if let Some(nd) = av.get("negDur").and_then(|x| x.as_i64()) {
                a.neg_status_dur = nd.clamp(-4, 4) as i8;
            }
            if av.get("hasSng").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_SANGUINARY; }
            if av.get("hasBld").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_BLOODLUST; }
            if let Some(bs) = av.get("bldSt").and_then(|x| x.as_u64()) {
                a.bloodlust_stacks = bs.min(2) as u8;
                if a.bloodlust_stacks > 0 {
                    a.perks2 |= PERK2_BLOODLUST;
                }
            }
            if av.get("hasJug").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_JUGGERNAUT; }
            if av.get("hasIJug").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks2 |= PERK2_BGP_IRON_JUGGERNAUT;
                a.flags |= FL_IMM_KB;
                if a.ijug_dmg == 0 {
                    a.ijug_dmg = 8;
                }
            }
            if let Some(ijd) = av.get("ijDmg").and_then(|x| x.as_u64()) {
                a.ijug_dmg = ijd.min(60) as u8;
            }
            if av.get("ijChg").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_IJUG_CHARGED; }
            if av.get("hasPReg").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_PALE_REGEN; }
            if av.get("hasNReg").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_NECRO_REGEN; }
            if av.get("hasFoI").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_FLESH_OF_IRON; }
            if let Some(mr) = av.get("minReg").and_then(|x| x.as_u64()) {
                a.minion_hp_regen = mr.min(120) as u8;
            }
            if let Some(mar) = av.get("minAReg").and_then(|x| x.as_u64()) {
                a.minion_arm_regen = mar.min(120) as u8;
            }
            if av.get("hasSoft").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_SOFTEN_BLOWS; }
            if av.get("softU").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.soften_blows_used = 1;
            }
            if let Some(pks) = av.get("perks").and_then(|x| x.as_array()) {
                for pk in pks {
                    let ps = pk.as_str().unwrap_or("");
                    a.perks |= perk_str_to_bit(ps);
                    a.perks2 |= perk2_str_to_bit(ps);
                    if ps == "perk.bgp_iron_juggernaut" {
                        a.flags |= FL_IMM_KB;
                        if a.ijug_dmg == 0 {
                            a.ijug_dmg = 8;
                        }
                    } else if ps == "perk.rf_fencer" {
                        a.passing_step_cfg &= !PSCFG_REQ_CUTTING;
                    } else if ps == "perk.rf_swordmaster_blade_dancer" {
                        a.passing_step_cfg &= !PSCFG_REQ_OFFHAND_FREE;
                    }
                }
            }
            if let Some(psc) = av.get("psCfg").and_then(|x| x.as_u64()) {
                a.passing_step_cfg = (psc & 0x07) as u8;
            }
            if (a.perks2 & PERK2_RESILIENT) != 0 && av.get("negDur").is_none() {
                a.neg_status_dur = -1;
            }
            if av.get("isCmd").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_RF_COMMANDED; }
            if av.get("isDent").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_DENTED_ARMOR; }
            if let Some(st_seal) = av.get("sealT").and_then(|x| x.as_u64()) {
                match st_seal {
                    1 => a.effects |= EFF_BGP_SEAL_VANGUARD,
                    2 => a.effects |= EFF_BGP_SEAL_CENTER,
                    3 => a.effects |= EFF_BGP_SEAL_SHADOW,
                    _ => {}
                }
            }
            if av.get("hasVes").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_BGP_VESSEL; }
            if av.get("hasUnl").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks |= PERK_PALE_UNLIFE;
                if av.get("unlUsed").and_then(|x| x.as_bool()).unwrap_or(false) {
                    a.unlife_used = 1;
                }
            }
            if av.get("hasPlg").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_PALE_PLAGUE; }
            if av.get("hasRot").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_PALE_ROT_STENCH; }
            if av.get("hasSip").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_PALE_SOUL_SIPHON; }
            if av.get("hasFly").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_NECRO_FLY_SWARM; }
            if av.get("hasNGM").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_NECRO_GRANDMASTER; }
            if av.get("hasPath").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_PATHFINDER; }
            if av.get("hasOvw").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_OVERWHELM; }
            if av.get("has9L").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_NINE_LIVES; }
            if av.get("hasSB").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_STEEL_BROW; }
            if av.get("nlUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.nine_lives_used = 1;
            }
            if av.get("is9LBuff").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_NINE_LIVES_BUFF;
                a.nine_lives_buff_turns = 1;
            }
            if av.get("bfUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.battle_flow_spent = 1;
            }
            if let Some(kft) = av.get("kfT").and_then(|x| x.as_i64()) {
                a.kf_turns = kft.clamp(0, 10) as i8;
            }
            if let Some(sngu) = av.get("sngU").and_then(|x| x.as_u64()) {
                a.sanguinary_uses = sngu.min(4) as u8;
            }
            if let Some(hh) = av.get("hhSt").and_then(|x| x.as_u64()) {
                if hh > 0 { a.head_hunter_ready = 1; }
            }
            if av.get("isBtE").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_BETWEEN_THE_EYES; }
            if av.get("isCT").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_CHEAP_TRICK; }
            if av.get("ctUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.cheap_trick_spent = 1;
            }
            if av.get("isSpr").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_SPRINT; }
            if let Some(tst) = av.get("tmpSt").and_then(|x| x.as_u64()) {
                a.tempo_stacks = tst.min(20) as u8;
            }
            if av.get("tmpCarry").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.tempo_carry_over = 1;
            }
            if let Some(tap) = av.get("tmpApB").and_then(|x| x.as_i64()) {
                a.tempo_ap_bonus = tap.clamp(0, 6) as i8;
            }
            if let Some(tfat) = av.get("tmpFatSt").and_then(|x| x.as_u64()) {
                a.tempo_fat_stacks = tfat.min(20) as u8;
            } else if a.tempo_carry_over != 0 || a.tempo_ap_bonus > 0 {
                a.tempo_fat_stacks = a.tempo_stacks;
            }
            if av.get("isRotReg").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_PALE_ROT_REGEN; }
            if av.get("isDBurst").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_PALE_DEATH_BURST; }
            if av.get("dbUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.death_burst_used = 1;
            }
            if av.get("isFirstS").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_PALE_FIRST_STRIKE; }
            if av.get("isUny").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_UNYIELDING; }
            if av.get("isFleshF").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_PALE_FLESH_FRENZY; }
            if av.get("isDeadCmd").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_PALE_DEAD_CMD; }
            if let Some(dcd) = av.get("devCd").and_then(|x| x.as_u64()) {
                a.devastating_cd_until = dcd.min(u16::MAX as u64) as u16;
            }
            if let Some(dip) = av.get("diPct").and_then(|x| x.as_u64()) {
                if dip > 0 && dip < 100 {
                    a.effects |= EFF_DEEP_IMPACT;
                    a.deep_impact_pct = dip.clamp(50, 100) as u8;
                }
            } else if av.get("isDI").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects |= EFF_DEEP_IMPACT;
                a.deep_impact_pct = 85;
            }
            if av.get("isHookSh").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_HOOKED_SHIELD; }
            if av.get("hkRefUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.hook_ap_refund_used = 1;
            }
            if av.get("isCovAlly").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_COVERING_ALLY; }
            if av.get("isCovBy").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_COVERED_BY_ALLY; }
            if av.get("isFGuard").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_FEINT_GUARD; }
            if av.get("isFHaste").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_FEINT_HASTE;
                a.feint_haste_round = av.get("fHasteR").and_then(|x| x.as_u64()).unwrap_or(state.round as u64).min(u16::MAX as u64) as u16;
            }
            if av.get("tempLB").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_ONSLAUGHT_TEMP_LB; }
            if let Some(onsr) = av.get("onsR").and_then(|x| x.as_i64()) {
                if onsr > 0 {
                    a.effects |= EFF_ONSLAUGHT;
                    a.onslaught_rounds = onsr.clamp(1, 10) as i8;
                }
            } else if av.get("isOns").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects |= EFF_ONSLAUGHT;
                a.onslaught_rounds = 1;
            }
            if let Some(adr_t) = av.get("adrT").and_then(|x| x.as_i64()) {
                if adr_t > 0 {
                    a.effects |= EFF_ADRENALINE;
                    a.adrenaline_turns = adr_t.clamp(1, 3) as i8;
                }
            } else if av.get("isAdr").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects |= EFF_ADRENALINE;
                a.adrenaline_turns = 1;
            }
            if let Some(hxt) = av.get("hexT").and_then(|x| x.as_i64()) {
                a.hex_turns = hxt.clamp(0, 10) as i8;
            }
            a.decisive_stacks = av.get("decSt").and_then(|x| x.as_u64()).unwrap_or(0).min(3) as u8;
            if av.get("isNet").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_NET; }
            if av.get("isWeb").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_WEB; }
            if av.get("isRoot").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_ROOTED; }
            if av.get("isStun").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_STUNNED; a.stun_turns = 1; }
            if av.get("isSW").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_SHIELDWALL; }
            if av.get("isRip").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_RIPOSTE; }
            if av.get("hasEnG").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_EN_GARDE; }
            if let Some(hstr) = av.get("hstR").and_then(|x| x.as_i64()) {
                if hstr > 0 {
                    a.effects |= EFF_HOLD_STEADY;
                    a.hold_steady_turns = hstr.clamp(1, 10) as i8;
                }
            } else if av.get("isHoldS").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects |= EFF_HOLD_STEADY;
                a.hold_steady_turns = a.hold_steady_turns.max(2);
            }
            if av.get("gBone").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects |= EFF_GRAFT_BONE;
                a.bone_arm_pool = av.get("gBoneP").and_then(|x| x.as_i64()).unwrap_or(60).max(0) as i16;
                a.bone_thorns = if a.bone_arm_pool > 0 {
                    av.get("gBoneT").and_then(|x| x.as_i64()).unwrap_or(15).max(0) as i16
                } else {
                    0
                };
            }
            if av.get("gTend").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_GRAFT_TENDON; }
            if av.get("livBond").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_PALE_LIVING_BOND; }
            a.will = av.get("will").and_then(|x| x.as_i64()).unwrap_or(65) as i16;
            a.possessed_turns = av.get("posT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.possessed_turns > 0 {
                a.effects |= EFF_POSSESSED;
                a.possess_will = av.get("posW").and_then(|x| x.as_i64()).unwrap_or(0) as i16;
            }
            a.infusion_turns = av.get("infT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.infusion_turns > 0 { a.effects |= EFF_INFUSED; }
            a.curse_turns = av.get("curT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.curse_turns > 0 {
                a.effects |= EFF_CURSED;
                a.curse_decay = av.get("curD").and_then(|x| x.as_i64()).unwrap_or(10).clamp(0, 100) as i8;
            }
            a.prey_turns = av.get("preyT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.prey_turns > 0 { a.effects |= EFF_PALE_PREY; }
            a.knee_arrow_turns = av.get("kneeT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.knee_arrow_turns > 0 { a.effects |= EFF_KNEE_ARROW; }
            a.daze_turns = av.get("dazeT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.daze_turns > 0 { a.effects |= EFF_DAZED; }
            a.stagger_turns = av.get("stagT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.stagger_turns > 0 { a.effects |= EFF_STAGGERED; }
            a.undead_poison_turns = av.get("uPoisT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.undead_poison_turns > 0 { a.effects |= EFF_UNDEAD_POISON; }
            a.corpse_poison_turns = av.get("cPoisT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.corpse_poison_turns > 0 { a.effects2 |= EFF2_PALE_CORPSE_POISON; }
            if let Some(gp) = av.get("gPoisT").and_then(|x| x.as_i64()) {
                a.poison_turns = gp.clamp(0, 20) as i8;
                if a.poison_turns > 0 { a.effects |= EFF_POISONED; }
            } else if av.get("sPoisT").is_none() {
                a.poison_turns = av.get("poisT").and_then(|x| x.as_i64()).unwrap_or(0).clamp(0, 20) as i8;
                if a.poison_turns > 0 { a.effects |= EFF_POISONED; }
            }
            if let Some(sp) = av.get("sPoisT").and_then(|x| x.as_i64()) {
                if sp > 0 {
                    a.spider_poison_turns = sp.clamp(1, 20) as i8;
                    a.spider_poison_stacks = av.get("sPoisSt").and_then(|x| x.as_u64()).unwrap_or(1).clamp(1, 8) as u8;
                    a.effects2 |= EFF2_SPIDER_POISON;
                }
            }
            if av.get("sPoisTick").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.spider_poison_ticked_round = state.round.max(1);
            }
            if let Some(rem) = av.get("sPoisRemSt").and_then(|x| x.as_u64()) {
                a.spider_poison_unticked = rem.min(8) as u8;
            }

            a.parse_pale_combat(av, false);

            if let Some(sk_slots) = av.get("skSlots").and_then(|x| x.as_array()) {
                a.parse_live_skill_slots(sk_slots);
                if (a.effects & EFF_TAKE_AIM) != 0 {
                    for si in 0..(a.n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
                        if a.skill_slots[si].ssid == SSID_FIRE_HANDGONNE && a.skill_slots[si].max_r >= 3 {
                            a.skill_slots[si].max_r -= 1;
                        }
                    }
                }
            }
            // Gen 88 (#63): Only fall back to base `TAC_MON_TAIL_SLAM` from legacy `canTail` when `skSlots` supplied no variant.
            if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_ANY) == 0
                && av.get("canTail").and_then(|x| x.as_bool()).unwrap_or(false)
            {
                a.tac_abil_mask |= TAC_MON_TAIL_SLAM;
            }
            if let Some(dr) = av.get("discRem").and_then(|x| x.as_u64()) {
                a.discerning_uses_left = dr.min(10) as u8;
            }
            if let Some(sbh) = av.get("sbHealC").and_then(|x| x.as_u64()) {
                a.sb_heal_charges = sbh.min(10) as u8;
            }
            let has_live_ap_max = av.get("apMax").is_some();
            let has_live_vis = av.get("vis").is_some();
            let has_live_fat_rec = av.get("fatRec").is_some();
            let has_live_reach = av.get("reach").is_some();
            has_live_reach_arr[uid] = has_live_reach;
            let mut has_live_mvc = false;
            if let Some(mvc) = av.get("mvC").and_then(|x| x.as_array()) {
                if mvc.len() >= 6 {
                    has_live_mvc = true;
                    a.mv_ap = [
                        mvc[0].as_u64().unwrap_or(2).clamp(1, 8) as u8,
                        mvc[2].as_u64().unwrap_or(3).clamp(1, 8) as u8,
                        mvc[4].as_u64().unwrap_or(4).clamp(1, 8) as u8,
                    ];
                    a.mv_fat = [
                        mvc[1].as_u64().unwrap_or(4).clamp(0, 40) as u8,
                        mvc[3].as_u64().unwrap_or(6).clamp(0, 40) as u8,
                        mvc[5].as_u64().unwrap_or(14).clamp(0, 40) as u8,
                    ];
                } else {
                    a.init_default_mv_costs();
                }
            } else {
                a.init_default_mv_costs();
            }
            // Gen 88 (#20): centralized unbaking AFTER all perks, effects, turn counters, and skill slots are parsed.
            a.unbake_live_actor_stats(has_live_ap_max, has_live_mvc, has_live_vis, has_live_fat_rec, has_live_reach);
            a.hydrate_default_skill_slots();
            a.init_swamp_state(
                state.tile_is_swamp(a.tile),
                av.get("inSwp").and_then(|x| x.as_bool()),
                av.get("immSwp").and_then(|x| x.as_bool()),
            );
            explicit_lw[uid] = av.get("lwAct").and_then(|x| x.as_bool());
            state.actors[uid] = a;
            state.occ_actor[a.tile as usize] = uid as i16;
            state.n_actors += 1;
        }
        state.finalize_lone_wolf_root_states(&explicit_lw);
        if state.legacy_g82 {
            // Exact ac6a0fd Frozen Gen 82 turn-queue construction for head-to-head blind comparisons
            state.active_uid = -1;
            for j in 0..state.n_actors {
                state.push_tq(j as u16);
            }
        } else {
            state.active_uid = if root_uid < state.n_actors { root_uid as i16 } else { -1 };
            // Reconstruct remaining turn queue (`tq`) strictly from public payload when non-empty;
            // Gen 86 P0 fix: if `tq` is absent OR empty (`[]`) while other living combatants still have
            // `is_turn_done == 0`, force canonical initiative fallback and increment `LIVE_TQ_FALLBACK_COUNT`.
            let any_other_pending = (0..state.n_actors).any(|j| {
                if j == root_uid {
                    return false;
                }
                let aj = &state.actors[j];
                aj.alive() && !aj.non_combatant() && aj.is_turn_done == 0
            });
            if let Some(tq_arr) = v.get("tq").and_then(|x| x.as_array()) {
                let mut seen_tq = [false; MAX_ACTORS];
                if root_uid < MAX_ACTORS {
                    seen_tq[root_uid] = true;
                }
                for qv in tq_arr {
                    if let Some(qid) = qv.as_i64() {
                        for j in 0..state.n_actors {
                            if ext_ids[j] == qid {
                                if !seen_tq[j] && state.actors[j].alive() && state.actors[j].is_turn_done == 0 {
                                    seen_tq[j] = true;
                                    state.push_tq(j as u16);
                                }
                                break;
                            }
                        }
                    }
                }
            }
            if state.tq_head == state.tq_tail && any_other_pending {
                LIVE_TQ_FALLBACK_COUNT.fetch_add(1, Ordering::Relaxed);
                let mut pend: Vec<(u8, f32, i64, usize)> = Vec::with_capacity(state.n_actors);
                for j in 0..state.n_actors {
                    if j == root_uid {
                        continue;
                    }
                    let aj = &state.actors[j];
                    if aj.alive() && !aj.non_combatant() && aj.is_turn_done == 0 {
                        pend.push((aj.wait_spent, aj.effective_initiative(), ext_ids[j], j));
                    }
                }
                pend.sort_by(|x, y| {
                    x.0.cmp(&y.0)
                        .then_with(|| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal))
                        .then(x.2.cmp(&y.2))
                });
                for (_, _, _, j) in pend {
                    state.push_tq(j as u16);
                }
            }
        }
        // Second mini-pass: restore cross-actor external ID references (`hitIds`, `expIds`, `hexTgt`, `charmBy`, `covTgt`, `covBy`, `hkLastTgt`, `masterId`, `soulMarkId`) & unbake live Fly Swarm aura
        for (uid, av) in raw_a.iter().take(state.n_actors).enumerate() {
            let resolve_ext = |eid: i64| -> Option<usize> {
                if eid < 0 { return None; }
                (0..state.n_actors).find(|&j| ext_ids[j] == eid)
            };
            if let Some(hids) = av.get("hitIds").and_then(|x| x.as_array()) {
                for hv in hids {
                    if let Some(j) = hv.as_i64().and_then(resolve_ext) {
                        state.actors[uid].hit_enemies_mask |= 1u64 << (j.min(63));
                    }
                }
            }
            if let Some(eids) = av.get("expIds").and_then(|x| x.as_array()) {
                for ev in eids {
                    if let Some(j) = ev.as_i64().and_then(resolve_ext) {
                        state.actors[uid].exploit_mask |= 1u64 << (j.min(63));
                    }
                }
            }
            if let Some(sids) = av.get("swpIds").and_then(|x| x.as_array()) {
                for sv in sids {
                    if let Some(j) = sv.as_i64().and_then(resolve_ext) {
                        state.actors[uid].sweeping_targets_mask |= 1u64 << (j.min(63));
                    }
                }
            }
            if let Some(j) = av.get("hexTgt").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].effects |= EFF_HEX_MASTER;
                state.actors[uid].hex_link_uid = j as i8;
                if state.actors[uid].hex_turns <= 0 {
                    state.actors[uid].hex_turns = 1;
                }
            }
            if let Some(j) = av.get("charmBy").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].charmed_by_uid = j as i16;
            }
            if let Some(j) = av.get("covTgt").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                let had_cov = (state.actors[uid].effects2 & EFF2_COVERING_ALLY) != 0;
                state.actors[uid].cover_ally_uid = j as i16;
                state.actors[uid].effects2 |= EFF2_COVERING_ALLY;
                if !had_cov {
                    state.actors[uid].r1_msk_unbaked += 15.0;
                    state.actors[uid].r1_rsk_unbaked += 15.0;
                    state.actors[uid].r1_mdef_unbaked += 15.0;
                    state.actors[uid].r1_rdef_unbaked += 15.0;
                }
                state.actors[j].covered_by_uid = uid as i16;
                state.actors[j].effects |= EFF_COVERED_BY_ALLY;
            }
            if let Some(j) = av.get("covBy").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].covered_by_uid = j as i16;
                state.actors[uid].effects |= EFF_COVERED_BY_ALLY;
                if state.actors[j].cover_ally_uid < 0 {
                    state.actors[j].cover_ally_uid = uid as i16;
                    if (state.actors[j].effects2 & EFF2_COVERING_ALLY) == 0 {
                        state.actors[j].effects2 |= EFF2_COVERING_ALLY;
                        state.actors[j].r1_msk_unbaked += 15.0;
                        state.actors[j].r1_rsk_unbaked += 15.0;
                        state.actors[j].r1_mdef_unbaked += 15.0;
                        state.actors[j].r1_rdef_unbaked += 15.0;
                    }
                }
            }
            if let Some(j) = av.get("hkLastTgt").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].hook_last_target_uid = j as i16;
            }
            if let Some(j) = av.get("masterId").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].master_uid = j as i16;
                if state.actors[uid].is_undead()
                    && state.actors[j].alive()
                    && (state.actors[j].perks & PERK_NECRO_FLY_SWARM) != 0
                {
                    state.actors[uid].perks2 |= PERK2_FLY_SWARM_MINION;
                }
            }
            // Gen 88 (#16/#26): Per-actor / per-player-roster / per-faction `IsSpent` propagation AFTER `skSlots`!
            if av.get("holdUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                state.mark_hold_steady_spent_for(uid);
            }
            if av.get("blitzUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                state.mark_blitzkrieg_spent_for(uid);
            }
            if av.get("onsUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                state.mark_onslaught_spent_for(uid);
            }
        }
        // Unbake live Fly Swarm aura (-3k MSk/MDef/Bravery) and root Phalanx reach (+adj) after all actors/links are resolved
        for uid in 0..state.n_actors {
            let k = state.fly_swarm_adj_minions(uid);
            if k > 0 {
                state.actors[uid].fly_swarm_root_k = k.min(6) as u8;
                let add = (k * 3) as f32;
                state.actors[uid].r1_msk_unbaked += add;
                state.actors[uid].r1_mdef_unbaked += add;
                state.actors[uid].brav = (state.actors[uid].brav + (k * 3) as i16).min(500);
            }
            if has_live_reach_arr[uid]
                && state.actors[uid].disarm_turns == 0
                && !state.actors[uid].is_ranged()
                && (state.actors[uid].perks2 & PERK2_PHALANX) != 0
            {
                let phx = crate::hex::adj_phalanx_allies(&state, uid);
                if phx > 0 {
                    state.actors[uid].reach = ((state.actors[uid].reach as i32) - phx).clamp(0, 60) as i8;
                }
            }
        }
        if let Some(sm_id) = v.get("soulMarkId").and_then(|x| x.as_i64()) {
            if sm_id >= 0 {
                for j in 0..state.n_actors {
                    if ext_ids[j] == sm_id && state.actors[j].alive() {
                        state.soul_chain_marked_uid = j as i16;
                        if (state.actors[j].effects & EFF_PALE_BOUND_SOUL) == 0 {
                            state.actors[j].effects |= EFF_PALE_BOUND_SOUL;
                            state.actors[j].r1_mdef_unbaked += 10.0;
                        }
                        break;
                    }
                }
            }
        }
        // Resolve same-round Squad Coherence blackboard focus external ID if visible
        if let Some(sf_id) = v.get("squadFocusId").and_then(|x| x.as_i64()) {
            if sf_id >= 0 {
                for j in 0..state.n_actors {
                    if ext_ids[j] == sf_id && state.actors[j].alive() && state.actors[j].side == 1 {
                        state.squad_focus_uid = j as i16;
                        break;
                    }
                }
            }
        }
    }
    state.init_actor_count = state.n_actors;
    state.capture_wight_adjacency();
    crate::policy::refresh_public_focus_blackboard(&mut state);
    Ok((state, root_uid))
}

/// Parse a canonical Battle Brothers snapshot JSON (from `snapshots_multi_v3.json`, `track_d`, etc.) into `FlatBattleState`.
pub fn parse_snapshot_json(json_str: &str, rng_seed: u64) -> Result<FlatBattleState, String> {
    let v: Value = serde_json::from_str(json_str).map_err(|e| format!("JSON parse error: {e}"))?;
    let m = v.get("map").ok_or("missing map")?;
    let width = m["width"].as_u64().unwrap_or(32) as usize;
    let height = m["height"].as_u64().unwrap_or(32) as usize;
    let raw_tiles = m["tiles"].as_array().ok_or("missing map.tiles")?;
    let n_tiles = raw_tiles.len().min(MAX_TILES);

    let mut fmap = FlatMap {
        width,
        height,
        n_tiles,
        is_night: m.get("isNight").and_then(|x| x.as_bool()).unwrap_or(false),
        pos_x: [0; MAX_TILES],
        pos_y: [0; MAX_TILES],
        levels: [0; MAX_TILES],
        tile_types: [0; MAX_TILES],
        bad_terrain: [0; MAX_TILES],
        static_blocked: [0; MAX_TILES],
        blocks_los: [0; MAX_TILES],
        hides_entity: [0; MAX_TILES],
        neighbors: [[-1; 6]; MAX_TILES],
        dist_mat: Vec::new(),
    };

    let mut grid_lookup = vec![-1i16; width * height];
    for (idx, row) in raw_tiles.iter().take(n_tiles).enumerate() {
        let arr = row.as_array().ok_or("tile row not array")?;
        let x = arr[0].as_i64().unwrap_or(0) as usize;
        let y = arr[1].as_i64().unwrap_or(0) as usize;
        fmap.pos_x[idx] = x as i16;
        fmap.pos_y[idx] = y as i16;
        fmap.levels[idx] = arr[2].as_i64().unwrap_or(0) as i8;
        fmap.tile_types[idx] = arr[3].as_i64().unwrap_or(0).clamp(0, 15) as u8;
        let raw_bad = arr[4].as_i64().unwrap_or(0) as u8;
        fmap.bad_terrain[idx] = if matches!(fmap.tile_types[idx], 6 | 8 | 9) {
            2
        } else {
            raw_bad
        };
        fmap.static_blocked[idx] = arr[5].as_i64().unwrap_or(0) as u8;
        fmap.blocks_los[idx] = arr[6].as_i64().unwrap_or(0) as u8;
        if arr.len() >= 9 {
            fmap.hides_entity[idx] = arr[8].as_i64().unwrap_or(0) as u8;
        }
        if x < width && y < height {
            grid_lookup[x * height + y] = idx as i16;
        }
    }
    for (idx, row) in raw_tiles.iter().take(n_tiles).enumerate() {
        let arr = row.as_array().unwrap();
        if let Some(nbs) = arr.get(7).and_then(|x| x.as_array()) {
            for d in 0..6.min(nbs.len()) {
                if let Some(pair) = nbs[d].as_array() {
                    let nx = pair[0].as_i64().unwrap_or(-1);
                    let ny = pair[1].as_i64().unwrap_or(-1);
                    if nx >= 0 && ny >= 0 && (nx as usize) < width && (ny as usize) < height {
                        fmap.neighbors[idx][d] = grid_lookup[(nx as usize) * height + (ny as usize)];
                    }
                }
            }
        }
    }
    fmap.precompute_dist_mat();

    let mut state = FlatBattleState {
        map: Arc::new(fmap),
        actors: [FlatActor::default(); MAX_ACTORS],
        n_actors: 0,
        init_actor_count: 0,
        occ_actor: [-1; MAX_TILES],
        corpse_tile: [0; MAX_TILES],
        corpse_max_hp: [0; MAX_TILES],
        corpse_armor: [0; MAX_TILES],
        corpse_armor_parts: [[-1; 4]; MAX_TILES],
        turn_queue: [0; MAX_TQ],
        tq_head: 0,
        tq_tail: 0,
        round: 0,
        oath: v.get("oath").and_then(|x| x.as_u64()).unwrap_or(0) as u8,
        gen82_living_tactics: v["g82Living"].as_bool().unwrap_or(false),
        g83_tac_mask: v.get("g83Tac").and_then(|x| x.as_u64()).unwrap_or(0) as u8,
        skel_free: 0,
        zombie_free: 0,
        corpse_pool: v.get("corpsePool").and_then(|x| x.as_u64()).unwrap_or(3) as u8,
        cshot_rem: 3,
        lich_deployed: 0,
        rng: FastRng::new(rng_seed),
        p_dmg: 0,
        e_dmg: 0,
        p_kills: 0,
        e_kills: 0,
        soul_chain_marked_uid: -1,
        soul_bind_used: 0,
        hold_steady_used: [0, 0],
        self_res: [(0, -1, -1, 0); 16],
        n_self_res: 0,
        focus_targets: [[-1, -1], [-1, -1]],
        active_uid: -1,
        tq_partial: v.get("tqPart").and_then(|x| x.as_bool()).unwrap_or(false),
        is_mirror: v.get("is_mirror").and_then(|x| x.as_bool()).unwrap_or(false)
            || v.get("kind").and_then(|x| x.as_str()) == Some("mirror"),
        legacy_g82: false,
        use_u_pve: {
            let ism = v.get("is_mirror").and_then(|x| x.as_bool()).unwrap_or(false)
                || v.get("kind").and_then(|x| x.as_str()) == Some("mirror");
            v.get("useUPve").and_then(|x| x.as_bool()).unwrap_or(!ism)
        },
        max_cands_override: v.get("maxCands").and_then(|x| x.as_u64()).unwrap_or(0).min(64) as u8,
        squad_focus_uid: -1,
        squad_line_anchor: 0,
        critical_budget_ms: v.get("criticalBudgetMs").and_then(|x| x.as_u64()).unwrap_or(0).min(1050) as u16,
        recent_kill_tile: -1,
        fire_tile_turns: [0; MAX_TILES],
        blitzkrieg_used: [0, 0],
        onslaught_used: [0, 0],
        soul_chain_avail: 1,
        soul_chain_thr: 30,
        soul_bind_avail: 1,
        skill_exec_seq: 1,
        pending_death_bursts: [(0, -1, 0, 0, 0, 0, 0); 8],
        n_pending_death_bursts: 0,
        death_burst_defer_depth: 0,
    };

    let mut explicit_lw: [Option<bool>; MAX_ACTORS] = [None; MAX_ACTORS];
    if let Some(raw_actors) = v.get("actors").and_then(|x| x.as_array()) {
        for a_val in raw_actors.iter().take(MAX_ACTORS) {
            let uid = state.n_actors;
            let mut a = FlatActor::default();
            a.uid = uid as u16;
            let side_v = a_val.get("side");
            let side: u8 = match side_v {
                Some(Value::String(s)) => if s == "P" { 0 } else { 1 },
                Some(Value::Number(n)) => if n.as_i64().unwrap_or(1) == 0 { 0 } else { 1 },
                _ => 1,
            };
            a.side = side;
            a.orig_side = side;
            a.faction = a_val.get("faction").and_then(|x| x.as_u64()).unwrap_or(side as u64) as u8;
            a.xp_val = a_val.get("xp").and_then(|x| x.as_i64()).unwrap_or(200).clamp(1, 3000) as i16;
            let ax = a_val["x"].as_i64().unwrap_or(0) as usize;
            let ay = a_val["y"].as_i64().unwrap_or(0) as usize;
            let t_idx = if ax < width && ay < height {
                grid_lookup[ax * height + ay]
            } else {
                -1
            };
            a.tile = t_idx;
            a.flags = FL_ALIVE;

            let cls = a_val["cls"].as_str().unwrap_or("");
            let cls_l = cls.to_lowercase();
            if cls_l.contains("zombie") {
                a.flags |= FL_IS_ZOMBIE | FL_UNDEAD;
                if cls == "zombie_knight" { a.flags2 |= FL2_ZOMBIE_KNIGHT; }
                if cls == "rf_zombie_hero" { a.flags2 |= FL2_ZOMBIE_HERO; }
            }
            if cls_l.contains("skeleton") {
                a.flags |= FL_SKELETON | FL_UNDEAD;
            }
            if cls_l.contains("unhold") {
                a.flags |= FL_BEAST | FL_HVT_ELITE;
                a.effects |= EFF_UNHOLD_RACIAL;
                a.perks2 |= PERK2_RATTLE_ANY_WEP;
                if cls_l.contains("armored") {
                    a.flags |= FL_IS_ARMORED_UNHOLD;
                }
            }
            if cls_l.contains("goblin") {
                a.flags |= FL_IS_GOBLIN;
                if cls_l.contains("ambusher") {
                    a.perks2 |= PERK2_GOBLIN_POISONER;
                }
            }
            if cls_l.contains("assassin") || cls_l.contains("desert_devil") || cls_l.contains("goblin_fighter") {
                a.passing_step_cfg = 0;
            }
            if matches!(cls, "necromancer" | "rf_banshee" | "ghost" | "skeleton_priest" | "goblin_shaman" | "goblin_overseer" | "desert_stalker") {
                a.flags |= FL_HVT_CASTER;
            }
            if matches!(cls, "ghost" | "rf_banshee") {
                a.flags2 |= FL2_IS_ENEMY_GHOST;
            }
            if cls == "orc_berserker" {
                a.flags2 |= FL2_IS_ORC_BERSERKER;
            }
            if matches!(cls, "executioner" | "desert_devil" | "nomad_leader" | "rf_zombie_hero" | "rf_zombie_hero_bodyguard" | "barbarian_champion" | "orc_warlord" | "orc_berserker" | "knight" | "rf_knight_anointed" | "swordmaster" | "hedge_knight") {
                a.flags |= FL_HVT_ELITE;
            }
            if cls_l.contains("hexe") {
                a.flags |= FL_HVT_CASTER;
                a.tac_abil_mask |= TAC_MON_HEX | TAC_MON_CHARM;
            }
            if cls_l.contains("ghoul") || cls_l.contains("nachzehrer") {
                a.flags |= FL_BEAST;
                a.tac_abil_mask |= TAC_MON_FEAST;
                if cls_l.contains("high") {
                    a.nach_tier = 3;
                    a.tac_abil_mask |= TAC_MON_SWALLOW;
                    a.flags |= FL_HVT_ELITE;
                } else if cls_l.contains("med") {
                    a.nach_tier = 2;
                } else {
                    a.nach_tier = 1;
                }
            }
            if cls_l.contains("serpent") {
                a.flags |= FL_BEAST;
                a.tac_abil_mask |= TAC_MON_SERPENT_HOOK;
            }
            if cls_l.contains("schrat") {
                a.flags |= FL_HVT_ELITE;
                a.tac_abil_mask |= TAC_MON_GROW_SHIELD;
            }
            if cls_l.contains("lindwurm") {
                a.flags |= FL_BEAST | FL_HVT_ELITE;
                a.tac_abil_mask |= TAC_MON_TAIL_SLAM;
            }
            if cls_l.contains("assassin") {
                a.flags |= FL_HVT_ELITE;
                a.bomb_mask |= BOMB_FIRE | BOMB_DAZE;
            }
            if is_soul_species_cls(cls) {
                a.flags2 |= FL2_SOUL_COLLECTIBLE;
            }
            if is_soulbound_cls(cls) {
                a.flags2 |= FL2_SOULBOUND_CORPSE_SRC;
            }

            if let Some(fls) = a_val.get("flags").and_then(|x| x.as_array()) {
                for f in fls {
                    match f.as_str().unwrap_or("") {
                        "isChief" => a.flags |= FL_CHIEF,
                        "IsPlayerCharacter" => a.flags2 |= FL2_IS_PLAYER_AVATAR,
                        "undead" => a.flags |= FL_UNDEAD,
                        "skeleton" => a.flags |= FL_SKELETON,
                        "beast" => a.flags |= FL_BEAST,
                        "bgp_necro_minion" => a.flags |= FL_SUMMON | FL_UNDEAD,
                        _ => {}
                    }
                }
            }
            if cls_l.contains("lich") {
                a.flags |= FL_LICH | FL_UNDEAD;
                state.lich_deployed = 1;
            }
            a.will = a_val.get("will").and_then(|x| x.as_i64()).unwrap_or((a_val["props"]["brav"].as_i64().unwrap_or(50) - 20).max(0)) as i16;
            let mut has_bags_belts = false;
            if let Some(pks) = a_val.get("perks").and_then(|x| x.as_array()) {
                for pk in pks {
                    let ps = pk.as_str().unwrap_or("");
                    if ps == "perk.bags_and_belts" {
                        has_bags_belts = true;
                    }
                    a.perks |= perk_str_to_bit(ps);
                    a.perks2 |= perk2_str_to_bit(ps);
                    if ps == "perk.rf_fencer" {
                        a.passing_step_cfg &= !PSCFG_REQ_CUTTING;
                    } else if ps == "perk.rf_swordmaster_blade_dancer" {
                        a.passing_step_cfg &= !PSCFG_REQ_OFFHAND_FREE;
                    }
                }
            }
            if a_val.get("unlifeSpent").or_else(|| a_val.get("unlUsed")).and_then(|x| x.as_bool()).unwrap_or(false) {
                a.unlife_used = 1;
            }
            a.decisive_stacks = a_val
                .get("decisive")
                .or_else(|| a_val.get("decSt"))
                .and_then(|x| x.as_u64())
                .unwrap_or(0)
                .min(3) as u8;
            if let Some(efs) = a_val.get("effects").and_then(|x| x.as_array()) {
                for ef in efs {
                    let es = ef.as_str().unwrap_or("");
                    a.effects |= eff_str_to_bit(es);
                    a.effects2 |= eff2_str_to_bit(es);
                    a.perks2 |= perk2_str_to_bit(es);
                }
            }
            if (a.effects & EFF_CHAMPION) != 0 {
                a.flags |= FL_HVT_ELITE;
            }

            a.hp = a_val["hp"].as_i64().unwrap_or(60) as i16;
            a.hp_max = a_val["hpMax"].as_i64().unwrap_or(a.hp as i64).max(1) as i16;
            a.fat = a_val["fat"].as_i64().unwrap_or(0) as i16;
            a.fat_max = a_val["fatMax"].as_i64().unwrap_or(100).max(1) as i16;
            a.fat_rec = a_val["fatRec"].as_i64().unwrap_or(15) as i16;
            a.ap = a_val["ap"].as_i64().unwrap_or(9) as i16;
            a.ap_max = a_val["apMax"].as_i64().unwrap_or(9) as i16;
            a.morale = a_val["morale"].as_i64().unwrap_or(MORALE_STEADY as i64) as i8;
            a.vision = a_val["vision"].as_i64().unwrap_or(7) as i8;
            a.ideal_range = a_val["idealRange"].as_i64().unwrap_or(1) as i8;

            let props = &a_val["props"];
            let bprops = &a_val["baseProps"];
            if state.map.is_night && (a.flags & FL_UNDEAD) == 0 && (a.effects & EFF_SPECIAL_NIGHT) == 0 {
                a.effects |= EFF_SPECIAL_NIGHT;
                a.vision = (a.vision - 2).max(1);
            }
            let p_msk = props["msk"].as_i64().or_else(|| bprops["msk"].as_i64()).unwrap_or(60) as i32;
            let p_rsk = props["rsk"].as_i64().or_else(|| bprops["rsk"].as_i64()).unwrap_or(40) as i32;
            let p_mdef = props["mdef"].as_i64().or_else(|| bprops["mdef"].as_i64()).unwrap_or(5) as i32;
            let p_rdef = props["rdef"].as_i64().or_else(|| bprops["rdef"].as_i64()).unwrap_or(5) as i32;
            let b_msk = bprops["msk"].as_i64().unwrap_or(p_msk as i64) as i32;
            let b_rsk = bprops["rsk"].as_i64().unwrap_or(p_rsk as i64) as i32;
            let b_mdef = bprops["mdef"].as_i64().unwrap_or(p_mdef as i64) as i32;
            let b_rdef = bprops["rdef"].as_i64().unwrap_or(p_rdef as i64) as i32;

            a.msk = p_msk as i16;
            a.rsk = p_rsk as i16;
            a.mdef = p_mdef as i16;
            a.rdef = p_rdef as i16;
            a.base_mdef = b_mdef as i16;
            a.base_rdef = b_rdef as i16;
            a.brav = props["brav"].as_i64().unwrap_or(50) as i16;
            a.base_init = bprops["init"].as_i64().unwrap_or(100) as i16;
            a.init = props["init"].as_i64().unwrap_or((a.base_init - a.fat) as i64) as i16;
            a.dmg_min = props["dmgMin"].as_i64().unwrap_or(20) as i16;
            a.dmg_max = props["dmgMax"].as_i64().unwrap_or(35) as i16;
            a.arm_mult = props["dmgArmMult"].as_f64().unwrap_or(1.0) as f32;
            a.dmg_reg_mult = props["dmgRegMult"].as_f64().unwrap_or(1.0) as f32;
            a.dmg_tot_mult = props["dmgTotMult"].as_f64().unwrap_or(1.0) as f32;
            a.melee_mult = props["meleeMult"].as_f64().unwrap_or(1.0) as f32;
            a.ranged_mult = props["rangedMult"].as_f64().unwrap_or(1.0) as f32;
            a.dir_mult = props["dirMult"].as_f64().unwrap_or(1.0) as f32;
            a.dir_add = props["dirAdd"].as_f64().unwrap_or(0.0) as f32;
            a.dir_melee_add = props["dirMeleeAdd"].as_f64().unwrap_or(0.0) as f32;
            a.dir_ranged_add = props["dirRangedAdd"].as_f64().unwrap_or(0.0) as f32;
            a.recv_tot = props["recvTot"].as_f64().unwrap_or(1.0) as f32;
            a.recv_reg = props["recvReg"].as_f64().unwrap_or(1.0) as f32;
            a.recv_arm = props["recvArm"].as_f64().unwrap_or(1.0) as f32;
            a.recv_melee = props["recvMelee"].as_f64().unwrap_or(1.0) as f32;
            a.recv_ranged = props["recvRanged"].as_f64().unwrap_or(1.0) as f32;
            a.head_chance = props["headChance"].as_i64().unwrap_or(25) as i16;
            a.head_mult = props["headMult"].as_f64().unwrap_or(1.5) as f32;
            a.reach = props["reach"].as_i64().unwrap_or(6) as i8;
            a.base_reach = bprops["reach"].as_i64().unwrap_or(2) as i8;
            a.tgt_attr = props["tgtAttr"].as_f64().unwrap_or(1.0) as f32;
            a.off_ri = props["offRI"].as_i64().unwrap_or(0) as i8;
            a.def_ri = props["defRI"].as_i64().unwrap_or(0) as i8;
            a.bonus_ra = props["bonusRA"].as_i64().unwrap_or(0) as i8;
            a.aff_reach = if props["affReach"].as_bool().unwrap_or(true) { 1 } else { 0 };
            a.surr_bonus = props["surrBonus"].as_f64().unwrap_or(5.0) as f32;
            a.surr_def = props["surrDef"].as_f64().unwrap_or(0.0) as f32;
            if props["immStun"].as_bool().unwrap_or(false) { a.flags |= FL_IMM_STUN; }
            if props["immKB"].as_bool().unwrap_or(false) { a.flags |= FL_IMM_KB; }
            if props["immRoot"].as_bool().unwrap_or(false) { a.flags |= FL_IMM_ROOT; }
            if props["immDisarm"].as_bool().unwrap_or(false) { a.flags |= FL_IMM_DISARM; }
            if props["immBleed"].as_bool().unwrap_or(false) { a.flags |= FL_IMM_BLEED; }
            if props["immDaze"].as_bool().unwrap_or(false) { a.flags2 |= FL2_IMM_DAZE; }
            if props["specShield"].as_bool().unwrap_or(false) { a.perks |= PERK_SHIELD_MASTERY; }

            // Natural BaseProperties armor (e.g. Unhold / Graft) + equipped armor
            let nat_body = bprops["bodyArm"].as_i64().unwrap_or(0).max(0) as i16;
            let nat_head = bprops["headArm"].as_i64().unwrap_or(0).max(0) as i16;
            let nat_body_max = bprops["bodyArmMax"].as_i64().unwrap_or(nat_body as i64).max(nat_body as i64) as i16;
            let nat_head_max = bprops["headArmMax"].as_i64().unwrap_or(nat_head as i64).max(nat_head as i64) as i16;
            a.body_arm = nat_body;
            a.body_arm_max = nat_body_max;
            a.head_arm = nat_head;
            a.head_arm_max = nat_head_max;

            let items = &a_val["items"];
            let mut arm_stam = 0i32;
            let mut tot_eq_stam = 0i32;
            if let Some(bd) = items.get("body").and_then(|x| x.as_object()) {
                let c = bd.get("cond").and_then(|x| x.as_i64()).unwrap_or(0) as i16;
                let cm = bd.get("condMax").and_then(|x| x.as_i64()).unwrap_or(c as i64) as i16;
                a.body_arm += c;
                a.body_arm_max += cm;
                let sm = bd.get("stamMod").and_then(|x| x.as_i64()).unwrap_or(0).abs() as i32;
                arm_stam += sm;
                tot_eq_stam += sm;
            }
            if let Some(hd) = items.get("head").and_then(|x| x.as_object()) {
                let c = hd.get("cond").and_then(|x| x.as_i64()).unwrap_or(0) as i16;
                let cm = hd.get("condMax").and_then(|x| x.as_i64()).unwrap_or(c as i64) as i16;
                a.head_arm += c;
                a.head_arm_max += cm;
                let sm = hd.get("stamMod").and_then(|x| x.as_i64()).unwrap_or(0).abs() as i32;
                arm_stam += sm;
                tot_eq_stam += sm;
            }
            if let Some(mn) = items.get("main").and_then(|x| x.as_object()) {
                tot_eq_stam += mn.get("stamMod").and_then(|x| x.as_i64()).unwrap_or(0).abs() as i32;
                if mn.get("is2H").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_2H; }
                if mn.get("isRanged").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_RANGED; }
                if mn.get("isBow").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_BOW; }
                if mn.get("isXbow").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_XBOW; }
                if mn.get("isThrow").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_THROW; }
                if mn.get("isLoaded").and_then(|x| x.as_bool()).unwrap_or(true) { a.flags |= FL_IS_LOADED; }
                if a.dmg_min <= 1 && a.dmg_max <= 1 {
                    a.dmg_min = mn.get("dmgMin").and_then(|x| x.as_i64()).unwrap_or(20) as i16;
                    a.dmg_max = mn.get("dmgMax").and_then(|x| x.as_i64()).unwrap_or(35) as i16;
                }
                a.acc_add = mn.get("accAdd").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
                a.ammo = mn.get("ammo").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
                if let Some(sd) = mn.get("shieldDmg").and_then(|x| x.as_i64()) {
                    if sd > 0 { a.sh_dmg = sd as i16; }
                }
                if let Some(id_s) = mn.get("id").and_then(|x| x.as_str()) {
                    if id_s.contains("fencing") {
                        a.flags2 |= FL2_FENCING_SWORD;
                    }
                    if (id_s.contains("banner") || id_s.contains("standard")) && !id_s.contains("pale_battle_standard") {
                        a.flags2 |= FL2_HAS_BANNER;
                    }
                }
                if let Some(am) = mn.get("armMult").and_then(|x| x.as_f64()) {
                    if am > 0.05 { a.arm_mult = am as f32; }
                }
                if let Some(dm) = mn.get("dirMult").and_then(|x| x.as_f64()) {
                    if dm > 0.0 { a.dir_mult = dm as f32; }
                }
                if let Some(wts) = mn.get("wepTypes").and_then(|x| x.as_array()) {
                    for wt in wts {
                        match wt.as_str().unwrap_or("") {
                            "Polearm" => a.flags |= FL_HAS_POLEARM_WEP,
                            "Cleaver" => a.flags |= FL_HAS_CLEAVER_WEP,
                            "Mace" => a.flags2 |= FL2_HAS_MACE_WEP,
                            "Hammer" => a.flags2 |= FL2_HAS_HAMMER_WEP,
                            "Sword" => a.flags2 |= FL2_HAS_SWORD_WEP,
                            "Spear" => a.flags2 |= FL2_HAS_SPEAR_WEP,
                            "Flail" => a.flags2 |= FL2_HAS_FLAIL_WEP,
                            "Firearm" => a.flags2 |= FL2_HAS_FIREARM,
                            "Dagger" => a.flags2 |= FL2_HAS_DAGGER_WEP,
                            _ => {}
                        }
                    }
                }
            }
            if let Some(am_o) = items.get("ammo").and_then(|x| x.as_object()) {
                let q = am_o.get("ammo").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
                if q > a.ammo { a.ammo = q; }
            }
            let mut has_off_net_item = false;
            if let Some(of) = items.get("off").and_then(|x| x.as_object()) {
                tot_eq_stam += of.get("stamMod").and_then(|x| x.as_i64()).unwrap_or(0).abs() as i32;
                if of.get("isShield").and_then(|x| x.as_bool()).unwrap_or(false) {
                    a.flags |= FL_HAS_SHIELD;
                    a.sh_cond = of.get("cond").and_then(|x| x.as_i64()).unwrap_or(32) as i16;
                    a.sh_mdef = of.get("mdef").and_then(|x| x.as_i64()).unwrap_or(15) as i16;
                    a.sh_rdef = of.get("rdef").and_then(|x| x.as_i64()).unwrap_or(15) as i16;
                } else if of.get("id").and_then(|x| x.as_str()).is_some_and(|s| s.to_lowercase().contains("throwing_net")) {
                    has_off_net_item = true;
                }
            }
            if let Some(ac) = items.get("acc").and_then(|x| x.as_object()) {
                tot_eq_stam += ac.get("stamMod").and_then(|x| x.as_i64()).unwrap_or(0).abs() as i32;
            }
            let base_s = bprops.get("stam").and_then(|x| x.as_i64()).unwrap_or((a.fat_max as i64) + (tot_eq_stam as i64)) as f32;
            a.base_stamina = base_s.round().max(1.0) as i16;
            if (a.perks & PERK_NIMBLE) != 0 {
                let thr = (0.15 * base_s).max(15.0);
                let over = ((arm_stam as f32) - thr).max(0.0);
                a.nimble_hp = (0.50 + over.powf(1.23) * 0.01).min(1.0);
                a.nimble_arm = (0.75 + over.powf(1.23) * 0.01).min(1.0);
            }
            if (a.perks & PERK_POISE) != 0 {
                let thr = (0.30 * base_s).max(35.0);
                let over = ((arm_stam as f32) - thr).max(0.0);
                a.poise_hp = (0.70 + over.powf(1.23) * 0.01).min(1.0);
                a.poise_arm = (0.80 + over.powf(1.23) * 0.01).min(1.0);
            }

            // Exact R1 stat unbaking matching `engine.py:1312-1325, 1548-1587`!
            let stam_init_pen = tot_eq_stam.max((base_s as i32) - (a.fat_max as i32));
            let r1_init_eff = if (a.init as i32) >= (a.base_init as i32) {
                ((a.init as i32) - stam_init_pen).max(0)
            } else {
                a.init as i32
            };
            let mut fat_init_m = 1.0f32;
            if (a.perks & PERK_RELENTLESS) != 0 { fat_init_m *= 0.50; }
            if (a.perks2 & PERK2_SKIRMISHER) != 0 { fat_init_m *= 0.50; }
            a.r1_init_base = (r1_init_eff + ((a.fat as f32) * fat_init_m).round() as i32) as i16;
            a.r1_dodge_bonus = if (a.perks & PERK_DODGE) != 0 {
                ((r1_init_eff.max(0) as f32) * 0.15).floor() as i16
            } else {
                0
            };
            let (sh_m0, sh_r0) = a.shield_live_def();
            a.r1_sh_mdef = sh_m0 as i16;
            a.r1_sh_rdef = sh_r0 as i16;
            let r1_mor = a.morale_mult();
            let r1_ch = if (a.effects & EFF_CHAMPION) != 0 { 1.15 } else { 1.0 };
            a.weaken_turns = a_val["wkTurns"].as_i64().unwrap_or(0).clamp(0, 20) as i8;
            if a.weaken_turns > 0 {
                a.weaken_penalty = a_val["wkPenalty"].as_i64().unwrap_or(2).clamp(0, 100) as i8;
            }
            a.prey_turns = a_val["preyT"].as_i64().unwrap_or(0).clamp(0, 20) as i8;
            a.wight_order = a_val["effects"].as_array().is_some_and(|effects| effects.iter().any(|id| id.as_str() == Some("effects.pale_wight_order")));
            a.r1_msk_unbaked = unbake_r1_stat(p_msk, b_msk, r1_mor * r1_ch)
                + f32::from(a.weaken_penalty) - if a.wight_order { 10.0 } else { 0.0 };
            a.r1_rsk_unbaked = unbake_r1_stat(p_rsk, b_rsk, r1_mor * r1_ch) + f32::from(a.weaken_penalty);
            a.r1_mdef_unbaked = unbake_r1_stat(p_mdef, b_mdef, r1_mor) + f32::from(a.weaken_penalty);
            a.r1_rdef_unbaked = unbake_r1_stat(p_rdef, b_rdef, r1_mor);
            // Unbake R1 Shield Sergeant auto-shieldwall from `r1_mdef_unbaked`/`r1_rdef_unbaked`
            if (a.effects & EFF_SHIELDWALL) != 0 && a.has_shield() {
                let sm = if (a.perks & PERK_SHIELD_MASTERY) != 0 { 1.25 } else { 1.0 };
                let dm = a.champion_def_mult();
                let sub_m = ((a.sh_mdef as f32 * sm).floor() * dm).floor();
                let sub_r = ((a.sh_rdef as f32 * sm).floor() * dm).floor();
                a.r1_mdef_unbaked = (a.r1_mdef_unbaked - sub_m).max(a.base_mdef as f32);
                a.r1_rdef_unbaked = (a.r1_rdef_unbaked - sub_r).max(a.base_rdef as f32);
            }
            let mut bag_len: usize = 0;
            if let Some(bg) = items.get("bag").and_then(|x| x.as_array()) {
                bag_len = bg.len();
                for bi in bg {
                    let bid = bi.get("id").and_then(|x| x.as_str()).unwrap_or("").to_lowercase();
                    if bid.contains("throwing_net") { a.flags |= FL_BAG_NET; }
                    if bid.contains("whip") { a.flags |= FL_BAG_WHIP; }
                    if bid.contains("billhook") || bid.contains("pike") || bid.contains("pole") || bid.contains("warscythe") || bid.contains("halberd") { a.flags |= FL_BAG_POLEARM; }
                    if bid.contains("javelin") || bid.contains("throwing_axe") || bid.contains("throwing_spear") { a.flags |= FL_BAG_JAVELIN; }
                    if bid.contains("throwing_axe") && bi.get("ammo").and_then(|x| x.as_i64()).unwrap_or(1) > 0 { a.flags2 |= FL2_BAG_THROW_AXE; }
                    if (bid.contains("dagger") || bid.contains("rondel") || bid.contains("qatal")) && !bid.contains("shield") { a.flags2 |= FL2_BAG_DAGGER; }
                    if bid.contains("handgonne") && bi.get("isLoaded").and_then(|x| x.as_bool()).unwrap_or(true) { a.flags2 |= FL2_BAG_HANDGONNE; }
                    if bi.get("isMelee").and_then(|x| x.as_bool()).unwrap_or(false) && !bi.get("is2H").and_then(|x| x.as_bool()).unwrap_or(false) {
                        a.flags |= FL_BAG_1H_MELEE;
                    }
                    let b_kind = if bid.contains("handgonne") || bid.contains("firelance") {
                        BAG_WEP_HANDGONNE
                    } else if bid.contains("billhook") || bid.contains("pike") || bid.contains("pole") || bid.contains("warscythe") || bid.contains("halberd") {
                        BAG_WEP_REACH_2H
                    } else if bid.contains("javelin") || bid.contains("throwing_axe") || bid.contains("throwing_spear") {
                        BAG_WEP_THROWING
                    } else if (bid.contains("dagger") || bid.contains("rondel") || bid.contains("qatal")) && !bid.contains("shield") {
                        BAG_WEP_DAGGER
                    } else if bid.contains("whip") {
                        BAG_WEP_WHIP
                    } else if bi.get("isMelee").and_then(|x| x.as_bool()).unwrap_or(false) {
                        BAG_WEP_OTHER_MELEE
                    } else {
                        BAG_WEP_EMPTY
                    };
                    if b_kind != BAG_WEP_EMPTY && (a.n_bag_weapons as usize) < MAX_BAG_WEAPON_SLOTS {
                        let b_2h = bi.get("is2H").and_then(|x| x.as_bool()).unwrap_or(matches!(b_kind, BAG_WEP_REACH_2H | BAG_WEP_HANDGONNE));
                        let b_rng = bi.get("isRanged").and_then(|x| x.as_bool()).unwrap_or(matches!(b_kind, BAG_WEP_THROWING | BAG_WEP_HANDGONNE));
                        let b_ld = bi.get("isLoaded").and_then(|x| x.as_bool()).unwrap_or(b_kind == BAG_WEP_HANDGONNE);
                        let (b_ap, b_fat, b_rmin, b_rmax, b_hb, def_dmin, def_dmax, def_am, def_dm) = match b_kind {
                            BAG_WEP_REACH_2H => (5, 12, 1, 2, 5, 55, 85, 130, 30),
                            BAG_WEP_THROWING => (4, 10, 2, 4, 20, 35, 50, 95, 45),
                            BAG_WEP_DAGGER => (4, 12, 1, 1, 0, 20, 40, 70, 20),
                            BAG_WEP_HANDGONNE => (3, 4, 1, 2, 0, 35, 75, 90, 25),
                            BAG_WEP_WHIP => (4, 12, 1, 3, 0, 15, 25, 25, 10),
                            _ => (if b_2h { 6 } else { 4 }, if b_2h { 15 } else { 10 }, 1, 1, 0, 35, 55, 100, 30),
                        };
                        let dmin = bi.get("dmgMin").and_then(|x| x.as_i64()).unwrap_or(def_dmin).clamp(1, 300) as i16;
                        let dmax = bi.get("dmgMax").and_then(|x| x.as_i64()).unwrap_or(def_dmax).clamp(1, 350) as i16;
                        let am = bi.get("armMult").and_then(|x| x.as_f64()).map(|v| (v * 100.0).round() as i64).unwrap_or(def_am).clamp(10, 255) as u8;
                        let dm = bi.get("dirMult").and_then(|x| x.as_f64()).map(|v| (v * 100.0).round() as i64).unwrap_or(def_dm).clamp(0, 100) as u8;
                        let ammo = bi.get("ammo").and_then(|x| x.as_u64()).unwrap_or(if b_kind == BAG_WEP_THROWING { 5 } else { 0 }).min(30) as u8;
                        let bfl = (if b_2h { BAG_FL_2H } else { 0 })
                            | (if b_rng { BAG_FL_RANGED } else { 0 })
                            | (if b_ld { BAG_FL_LOADED } else { 0 })
                            | (if b_kind == BAG_WEP_HANDGONNE { BAG_FL_AOE } else { 0 });
                        a.push_bag_weapon(BagWeaponSlot {
                            kind: b_kind, ap_cost: b_ap, fat_cost: b_fat, min_r: b_rmin, max_r: b_rmax,
                            hit_bonus: b_hb, dmg_min: dmin, dmg_max: dmax, arm_mult_pct: am, dir_mult_pct: dm,
                            ammo, flags: bfl, _pad: 0,
                        });
                    }
                }
            }
            let max_bag_slots: usize = if has_bags_belts { 4 } else { 2 };
            if has_off_net_item && bag_len < max_bag_slots {
                a.flags2 |= FL2_HAS_OFFHAND_NET;
            }

            // Skills & primary attack profile
            let mut set_primary = false;
            if let Some(sks) = a_val.get("skills").and_then(|x| x.as_array()) {
                for sk in sks {
                    let sid = sk["id"].as_str().unwrap_or("");
                    let is_atk = sk["isAtk"].as_bool().unwrap_or(false);
                    let is_rng = sk["isRanged"].as_bool().unwrap_or(false);
                    let is_aoe = sk["isAoE"]
                        .as_bool()
                        .or_else(|| sk["isAOE"].as_bool())
                        .unwrap_or(false);
                    match sid {
                        "actives.aimed_shot" => a.skills |= SK_AIMED_SHOT,
                        "actives.reload_bolt" | "actives.reload_handgonne" => a.skills |= SK_RELOAD,
                        "actives.knock_out" | "actives.strike_down" => a.skills |= SK_STUN,
                        "actives.disarm" => a.skills |= SK_DISARM,
                        "actives.throw_net" => a.skills |= SK_THROW_NET,
                        "actives.knock_back" => a.skills |= SK_KNOCK_BACK,
                        "actives.repel" => a.skills |= SK_KNOCK_BACK | SK_REPEL,
                        "actives.rf_pummel" => a.skills |= SK_KNOCK_BACK | SK_PUMMEL,
                        "actives.rf_shield_bash" => a.skills |= SK_SHIELD_BASH,
                        "actives.split_shield" => a.skills |= SK_SPLIT_SHIELD,
                        "actives.rf_pocket_sand_skill" => {
                            a.skills |= SK_POCKET_SAND;
                            let default_u = (if has_bags_belts { 4usize } else { 2usize }).saturating_sub(bag_len).max(1) as u64;
                            a.pocket_sand_uses = sk.get("remUses").and_then(|x| x.as_u64()).unwrap_or(default_u).min(8) as u8;
                        }
                        "actives.throw_dirt" => a.skills |= SK_THROW_DIRT,
                        "actives.rf_passing_step" => a.skills |= SK_PASSING_STEP,
                        "actives.rf_hold_steady" => a.skills |= SK_HOLD_STEADY,
                        "actives.root" => a.skills |= SK_SHAMAN_ROOT,
                        "actives.insects" | "actives.insect_swarm" => a.skills |= SK_INSECTS,
                        "actives.goblin_whip" => a.skills |= SK_GOBLIN_WHIP,
                        "actives.fire_handgonne" => { a.skills |= SK_FIRE_HANDGONNE; a.flags2 |= FL2_HAS_FIREARM; },
                        "actives.fire_mortar" => { a.skills |= SK_FIRE_MORTAR; a.mortar_loaded = 1; },
                        "actives.load_mortar" => a.skills |= SK_LOAD_MORTAR,
                        "actives.hook" => {
                            a.skills |= SK_HOOK;
                            a.hook_ap = sk["ap"].as_i64().unwrap_or(5).clamp(1, 9) as i8;
                            a.hook_fat = sk["fat"].as_i64().unwrap_or(if (a.perks & PERK_MAST_POLEARM) != 0 { 19 } else { 25 }).clamp(0, 40) as i8;
                        }
                        "actives.shieldwall" => a.skills |= SK_SHIELDWALL,
                        "actives.spearwall" => a.skills |= SK_SPEARWALL,
                        "actives.indomitable" => a.skills |= SK_INDOMITABLE,
                        "actives.adrenaline" => a.skills |= SK_ADRENALINE,
                        "actives.rotation" => a.skills |= SK_ROTATION,
                        "actives.recover" => a.skills |= SK_RECOVER,
                        "actives.rf_take_aim" => a.skills |= SK_TAKE_AIM,
                        "actives.decapitate" => a.skills |= SK_DECAPITATE,
                        "actives.shatter" | "actives.swing" | "actives.rf_cleaving_swing" | "actives.sweep" => a.skills |= SK_AOE_SWEEP,
                        "actives.split" | "actives.rf_cleaving_split" | "actives.split_axe" | "actives.ignite_firelance" => a.skills |= SK_AOE_SPLIT,
                        "actives.thresh" | "actives.round_swing" => a.skills |= SK_AOE_THRESH_REAP,
                        "actives.reap" => {
                            a.skills |= SK_AOE_THRESH_REAP;
                            a.flags2 |= FL2_AOE_IS_REAP;
                        }
                        "actives.rf_swordmaster_charge" => {
                            a.skills |= SK_JUGGERNAUT_CHARGE;
                            a.perks2 |= PERK2_JUGGERNAUT;
                        }
                        "actives.fling_back" => a.skills |= SK_FLING_BACK,
                        "actives.charge" => a.flags2 |= FL2_HAS_CHARGE,
                        "actives.line_breaker" | "actives.rf_line_breaker" | "actives.rf_line_breaker_onslaught" => a.flags2 |= FL2_HAS_LINE_BREAKER,
                        "actives.warcry" => a.flags2 |= FL2_HAS_WARCRY,
                        "actives.web" => a.skills |= SK_WEB,
                        "actives.raise_undead" => a.skills |= SK_RAISE_UNDEAD,
                        "actives.bgp_necro_raise" => {
                            a.skills |= SK_BGP_RAISE;
                            a.raise_ap = sk["ap"].as_i64().unwrap_or(3).clamp(1, 9) as i8;
                            a.raise_fat = sk["fat"].as_i64().unwrap_or(14).clamp(0, 40) as i8;
                            a.raise_range = sk["maxR"].as_i64().unwrap_or(99).clamp(1, 99) as i8;
                        }
                        "actives.pale_summon_skeleton" => a.skills |= SK_SUMMON_SKEL,
                        "actives.pale_summon_zombie" => a.skills |= SK_SUMMON_ZOMBIE,
                        "actives.bgp_corpse_explosion" => a.skills |= SK_CORPSE_EXP,
                        "actives.bgp_necro_curse_of_ages" => a.skills |= SK_CURSE_AGES,
                        "actives.bgp_necro_infusion" => a.skills |= SK_INFUSE,
                        "actives.bgp_necro_flesh_reforge" => {
                            a.skills |= SK_FLESH_REFORGE;
                            a.reforge_ap = sk["ap"].as_i64().unwrap_or(4).clamp(1, 9) as i8;
                            a.reforge_fat = sk["fat"].as_i64().unwrap_or(15).clamp(0, 40) as i8;
                            a.reforge_range = sk["maxR"].as_i64().unwrap_or(5).clamp(1, 9) as i8;
                        }
                        "actives.unleash_companion" if (a.flags & FL_CHIEF) != 0 => a.skills |= SK_UNLEASH_LICH,
                        "actives.unleash_companion" => a.flags2 |= FL2_HAS_UNLEASH_PET,
                        "actives.footwork" => a.skills |= SK_FOOTWORK,
                        "actives.rf_arrow_to_the_knee" => a.skills |= SK_ARROW_KNEE,
                        "actives.rf_cover_ally" => a.skills |= SK_COVER_ALLY,
                        "actives.puncture" => {
                            a.skills |= SK_PUNCTURE;
                            a.puncture_ap = sk["ap"].as_i64().unwrap_or(4).clamp(1, 9) as i8;
                            a.puncture_fat = sk["fat"].as_i64().unwrap_or(20).clamp(0, 50) as i8;
                        }
                        "actives.riposte" => a.skills |= SK_RIPOSTE,
                        "actives.rally_the_troops" => a.skills |= SK_RALLY,
                        "actives.horrific_scream" => a.flags2 |= FL2_HAS_HORRIFIC_SCREAM,
                        "actives.horror" => a.push_skill_slot(SkillSlot {
                            ssid: SSID_HORROR,
                            ap_cost: sk["ap"].as_i64().unwrap_or(6).clamp(1, 9) as i8,
                            fat_cost: sk["fat"].as_i64().unwrap_or(0).clamp(0, 40) as i8,
                            min_r: 1,
                            max_r: sk["maxR"].as_i64().unwrap_or(8).clamp(1, 12) as i8,
                            hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 0,
                            flags: SSLOT_FL_MORALE | SSLOT_FL_USABLE, dir_mult_pct: 0, sec_flags: 0,
                        }),
                        "actives.miasma" => a.push_skill_slot(SkillSlot {
                            ssid: SSID_MIASMA,
                            ap_cost: sk["ap"].as_i64().unwrap_or(6).clamp(1, 9) as i8,
                            fat_cost: sk["fat"].as_i64().unwrap_or(0).clamp(0, 40) as i8,
                            min_r: 1,
                            max_r: sk["maxR"].as_i64().unwrap_or(8).clamp(1, 12) as i8,
                            hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 0,
                            flags: SSLOT_FL_AOE | SSLOT_FL_USABLE, dir_mult_pct: 0, sec_flags: 0,
                        }),
                        "actives.spider_bite" | "actives.webknecht_bite" => a.skills |= SK_SPIDER_BITE,
                        "actives.hyena_bite" => a.skills |= SK_HYENA_BITE,
                        "actives.pale_weaken" => {
                            a.skills |= SK_PALE_WEAKEN;
                            a.weaken_aoe = sk["scourge"].as_bool().unwrap_or(false) || sk["maxR"].as_i64() == Some(6);
                            a.weaken_ap = if a.weaken_aoe { 4 } else { 5 };
                            a.weaken_range = if a.weaken_aoe { 6 } else { 5 };
                            a.weaken_fat = sk["bFat"].as_i64().filter(|&fat| fat >= 0).unwrap_or(12).clamp(0, 40) as i8;
                            if sk["used"].as_bool().unwrap_or(false) {
                                a.weaken_cast_round = state.round.max(1);
                            }
                        }
                        "actives.pale_nether_step" => a.skills |= SK_PALE_NETHER_STEP,
                        "actives.pale_banshee_wail" => a.skills |= SK_PALE_BANSHEE_WAIL,
                        "actives.pale_horrific_wail" => a.skills |= SK_PALE_HORRIFIC_WAIL,
                        "actives.pale_ghost_touch" => a.skills |= SK_PALE_GHOST_TOUCH,
                        "actives.pale_corpse_shot" => {
                            a.skills |= SK_PALE_CORPSE_SHOT;
                            a.cshot_fat = sk["fat"].as_i64().unwrap_or(20).clamp(0, 40) as i8;
                        }
                        "actives.pale_soul_strike" => a.skills |= SK_PALE_SOUL_STRIKE,
                        "actives.pale_soul_chain" => a.skills |= SK_PALE_SOUL_CHAIN,
                        "actives.pale_soul_bind" => a.skills |= SK_PALE_SOUL_BIND,
                        "actives.possess_undead" => {
                            a.skills |= SK_POSSESS;
                            a.possess_ap = sk["ap"].as_i64().unwrap_or(4).clamp(1, 9) as i8;
                            a.possess_fat = sk["fat"].as_i64().unwrap_or(16).clamp(0, 40) as i8;
                            a.possess_range = sk["maxR"].as_i64().unwrap_or(99).clamp(1, 99) as i8;
                        }
                        _ => {}
                    }
                    let tac_b = tac_bit_from_sid(sid);
                    if tac_b != 0 {
                        a.tac_abil_mask |= tac_b;
                    }
                    let bomb_b = bomb_bit_from_sid(sid);
                    if bomb_b != 0 {
                        a.bomb_mask |= bomb_b;
                    }
                    if matches!(sid, "actives.rf_dynamic_duo_shuffle" | "actives.barbarian_fury") {
                        a.skills |= SK_ROTATION;
                    } else if sid == "actives.bgp_feint" {
                        a.tac_abil_mask |= TAC_BGP_FEINT;
                    } else if sid == "actives.rf_gain_ground" {
                        a.tac_abil_mask |= TAC_RF_GAIN_GROUND;
                    } else if sid == "actives.rf_move_under_cover" {
                        a.tac_abil_mask |= TAC_RF_MOVE_UNDER_COVER;
                    } else if sid == "actives.rf_swordmaster_kick" {
                        a.skills |= SK_KNOCK_BACK;
                    } else if sid == "actives.bgp_devastating_sweep" {
                        a.perks2 |= PERK2_BGP_DEVASTATING_BLOW;
                    } else if matches!(sid, "actives.unleash_wardog" | "actives.unleash_wolf" | "actives.unleash_direwolf" | "actives.unleash_armored_wardog" | "actives.unleash_hound") {
                        a.flags2 |= FL2_HAS_UNLEASH_PET;
                    } else if matches!(sid, "actives.rf_swordmaster_push_through" | "actives.rf_swordmaster_push") {
                        a.flags2 |= FL2_HAS_LINE_BREAKER;
                    }
                    let mut sl_ssid = ssid_from_name(sid);
                    let mut sl_sec_fl = sec_flags_from_sid(sid);
                    if sid == "actives.rf_swordmaster_kick" {
                        sl_sec_fl |= 1;
                    }
                    if matches!(sl_ssid, SSID_PRIMARY_MELEE | SSID_PRIMARY_RANGED) && set_primary && !a.has_skill_slot(SSID_SECONDARY_ATTACK) {
                        sl_ssid = SSID_SECONDARY_ATTACK;
                    }
                    if sl_ssid != SSID_NONE && sl_ssid != SSID_PRIMARY_MELEE && sl_ssid != SSID_PRIMARY_RANGED {
                        let sh_rel = sk["shieldRel"].as_bool().or_else(|| sk["useSh"].as_bool()).unwrap_or(true);
                        let sl_fl = (if is_atk { SSLOT_FL_ATK } else { 0 })
                            | (if is_aoe { SSLOT_FL_AOE } else { 0 })
                            | (if is_rng { SSLOT_FL_RANGED } else { 0 })
                            | (if !sh_rel { SSLOT_FL_IGNORE_SH } else { 0 })
                            | SSLOT_FL_USABLE;
                        let dm_p = sk["dirMult"].as_f64().map(|v| (v * 100.0).round().clamp(0.0, 255.0) as u8).unwrap_or(0);
                        a.push_skill_slot(
                            SkillSlot {
                                ssid: sl_ssid,
                                ap_cost: sk["ap"].as_i64().unwrap_or(4).clamp(0, 12) as i8,
                                fat_cost: sk["fat"].as_i64().unwrap_or(10).clamp(0, 80) as i8,
                                min_r: sk["minR"].as_i64().unwrap_or(1).clamp(0, 12) as i8,
                                max_r: sk["maxR"].as_i64().unwrap_or(1).clamp(0, 16) as i8,
                                hit_bonus: sk["hitBonus"].as_i64().or_else(|| sk["hitB"].as_i64()).unwrap_or(0).clamp(-30, 40) as i8,
                                dmg_mult_pct: if sid == "actives.bgp_devastating_blow" || sid == "actives.bgp_devastating_sweep" { 140 } else { 100 },
                                arm_mult_pct: if (sl_sec_fl & SEC_FL_MIN10_ARMOR_ONLY) != 0 { 200 } else { 0 },
                                flags: sl_fl,
                                dir_mult_pct: dm_p,
                                sec_flags: 0,
                            }
                            .with_sec_flags16(sl_sec_fl),
                        );
                    }
                    if is_atk && !is_aoe && !matches!(sid, "actives.knock_out" | "actives.strike_down" | "actives.disarm" | "actives.knock_back" | "actives.rf_swordmaster_kick" | "actives.hook" | "actives.repel" | "actives.decapitate" | "actives.aimed_shot" | "actives.split_shield" | "actives.rf_arrow_to_the_knee" | "actives.crush_armor" | "actives.demolish_armor" | "actives.deathblow" | "actives.lash" | "actives.rf_lash_pole" | "actives.hail" | "actives.pound" | "actives.gash" | "actives.rf_gouge" | "actives.rupture" | "actives.lunge" | "actives.rf_halberd_sunder" | "actives.rf_sword_thrust" | "actives.estoc_stab" | "actives.bgp_devastating_blow" | "actives.rf_deep_impact" | "actives.rf_flaming_arrows" | "actives.puncture" | "actives.rf_shield_bash" | "actives.rf_pummel") {
                        if !set_primary || (a.is_ranged() && is_rng) {
                            set_primary = true;
                            if is_rng { a.skills |= SK_PRIMARY_RANGED; } else { a.skills |= SK_PRIMARY_MELEE; }
                            a.pri_ap = sk["ap"].as_i64().unwrap_or(if a.is_2h() { 6 } else { 4 }) as i8;
                            a.pri_fat = sk["fat"].as_i64().unwrap_or(10) as i8;
                            a.pri_min_r = sk["minR"].as_i64().unwrap_or(1) as i8;
                            a.pri_max_r = sk["maxR"].as_i64().unwrap_or(1) as i8;
                            let mut hb = sk["hitBonus"].as_i64().or_else(|| sk["hitB"].as_i64()).unwrap_or(0) as i8;
                            if hb == 0 {
                                hb = match sid {
                                    "actives.thrust" | "actives.impale" | "actives.prong" => 10,
                                    "actives.slash" | "actives.strike" | "actives.overhead_strike" | "actives.gash" => 5,
                                    "actives.shoot_bolt" => 15,
                                    "actives.throw_javelin" | "actives.throw_axe" | "actives.throw_balls" | "actives.throw_spear" => 20,
                                    "actives.puncture" => -15,
                                    _ => 0,
                                };
                            }
                            let mut dp = sk["hitPerTile"].as_i64().or_else(|| sk["distPen"].as_i64()).unwrap_or(0) as i8;
                            if dp == 0 && is_rng {
                                dp = match sid {
                                    "actives.quick_shot" => -4,
                                    "actives.shoot_bolt" | "actives.shoot_stake" => -3,
                                    "actives.throw_javelin" | "actives.throw_axe" | "actives.throw_balls" | "actives.throw_spear" => -15,
                                    _ => 0,
                                };
                            }
                            a.pri_hit_b = hb;
                            a.pri_dist_pen = dp;
                            a.pri_use_sh = if sk["shieldRel"].as_bool().or_else(|| sk["useSh"].as_bool()).unwrap_or(true) { 1 } else { 0 };
                            a.pri_is_wep = if sk["isWep"].as_bool().unwrap_or(true) { 1 } else { 0 };
                            a.pri_is_pierce = if is_rng || matches!(sid, "actives.thrust" | "actives.impale" | "actives.prong" | "actives.puncture" | "actives.stab" | "actives.rf_sword_thrust" | "actives.rf_halberd_impale") { 1 } else { 0 };
                            a.pri_is_overhead = if matches!(sid, "actives.overhead_strike" | "actives.smite" | "actives.cudgel") { 1 } else { 0 };
                            a.pri_is_split_man = if sid == "actives.split_man" { 1 } else { 0 };
                            a.pri_is_cascade = sid == "actives.cascade";
                            a.pri_is_axe_chop = if matches!(sid, "actives.chop" | "actives.split_man") { 1 } else { 0 };
                            if let Some(dm) = sk["dirMult"].as_f64() {
                                if dm > 0.0 { a.dir_mult = dm as f32; }
                            } else if let Some(mn) = items.get("main").and_then(|x| x.as_object()) {
                                if let Some(dm) = mn.get("dirMult").and_then(|x| x.as_f64()) {
                                    if dm > 0.0 { a.dir_mult = dm as f32; }
                                }
                            }
                        }
                    }
                }
            }
            if !set_primary {
                // Fallback melee / sweep attack (e.g. Unhold uses sweep as primary!)
                a.skills |= SK_PRIMARY_MELEE;
                a.pri_ap = if a.is_2h() { 6 } else { 4 };
                a.pri_fat = 12;
                a.pri_min_r = 1;
                a.pri_max_r = 1;
            }
            if (a.flags & FL_CHIEF) != 0 && (a.skills & (SK_SUMMON_SKEL | SK_SUMMON_ZOMBIE)) != 0 {
                state.skel_free = 2;
                state.zombie_free = 2;
            }

            let ghost = a_val["effects"].as_array().is_some_and(|effects| effects.iter()
                .any(|id| id.as_str() == Some("racial.pale_ghost")));
            a.parse_pale_combat(&a_val["paleCombat"], ghost);
            let unchill = 1.0 / a.pale.chill_mult();
            a.r1_msk_unbaked *= unchill;
            a.r1_rsk_unbaked *= unchill;
            a.r1_mdef_unbaked = a.r1_mdef_unbaked * unchill - a.pale.melee_defense_modifier();
            a.r1_rdef_unbaked *= unchill;
            a.init_default_mv_costs();
            a.hydrate_default_skill_slots();
            let has_swamp_eff = a_val["effects"]
                .as_array()
                .is_some_and(|efs| efs.iter().any(|e| e.as_str() == Some("terrain.swamp")));
            let cls_swamp_imm = cls_l.contains("kraken") || cls_l.contains("alp");
            let opt_in_swp = a_val
                .get("inSwp")
                .and_then(|x| x.as_bool())
                .or(if has_swamp_eff { Some(true) } else { None });
            let opt_imm_swp = a_val
                .get("immSwp")
                .and_then(|x| x.as_bool())
                .or(if cls_swamp_imm { Some(true) } else { None });
            a.init_swamp_state(state.tile_is_swamp(a.tile), opt_in_swp, opt_imm_swp);
            explicit_lw[uid] = a_val.get("lwAct").and_then(|x| x.as_bool()).or_else(|| {
                if (a.perks & PERK_LONE_WOLF) != 0 {
                    let mult0 = r1_mor * r1_ch;
                    let exp_unbaked = ((b_msk as f32) * mult0 + 1e-4).floor() as i32;
                    let exp_baked = ((b_msk as f32) * mult0 * 1.15 + 1e-4).floor() as i32;
                    if (p_msk - exp_unbaked).abs() <= 1 && (p_msk - exp_baked).abs() >= 4 {
                        Some(false)
                    } else if (p_msk - exp_baked).abs() <= 2 {
                        Some(true)
                    } else {
                        None
                    }
                } else {
                    None
                }
            });
            state.actors[uid] = a;
            if t_idx >= 0 && (t_idx as usize) < n_tiles {
                state.occ_actor[t_idx as usize] = uid as i16;
            }
            state.n_actors += 1;
        }
        state.finalize_lone_wolf_root_states(&explicit_lw);
        // Resolve same-round Squad Coherence blackboard focus external ID if visible
        if let Some(sf_id) = v.get("squadFocusId").and_then(|x| x.as_i64()) {
            if sf_id >= 0 && (sf_id as usize) < state.n_actors {
                let j = sf_id as usize;
                if state.actors[j].alive() && state.actors[j].side == 1 {
                    state.squad_focus_uid = j as i16;
                }
            }
        }
    }
    state.init_actor_count = state.n_actors;
    state.capture_wight_adjacency();
    crate::policy::refresh_public_focus_blackboard(&mut state);
    Ok(state)
}
