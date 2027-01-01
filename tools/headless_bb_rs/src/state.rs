//! Shared tactical state and stable entry points for live and snapshot decoding.

use std::sync::atomic::AtomicU64;

mod actor;
mod rider;
pub use rider::{RiderAction, RIDER_FIRST, RIDER_LAST};
mod bag_weapon;
mod weapon_grants;
mod battle;
mod contacts;
mod taming;
pub(crate) use taming::TameOffer;
pub mod frontier;
mod front_actions;
pub use front_actions::{FrontSkill, FRONT_ACTIONS};
mod element_rows;
pub use element_rows::{innate, mount_innate};
mod elements;
pub use elements::*;
pub use contacts::EnemyContact;
mod beast;
mod flags;
mod flight;
mod graves;
mod hide;
mod lance;
mod live;
mod loadout;
mod map;
mod mount;
mod names;
mod posture;
mod public_view;
mod skills;
mod snapshot;
mod soul;
mod stats;
mod talents;

pub use actor::{Taste, 
    AllyRole,
    CutShort, FlatActor, PaleCombatState, PetSpawnProfile, PetTemplateKind,
    PFLAG_2H, PFLAG_BATTLE_FORGED, PFLAG_BEAST, PFLAG_CONFIDENT, PFLAG_DODGE, PFLAG_FEARSOME,
    PFLAG_GHOST, PFLAG_GOBLIN, PFLAG_IMM_KB, PFLAG_IMM_STUN, PFLAG_LICH, PFLAG_LINDWURM,
    PFLAG_NECRO_MINION, PFLAG_NECRO_REGEN, PFLAG_NIMBLE, PFLAG_NINE_LIVES, PFLAG_PATHFINDER,
    PFLAG_PLAGUE, PFLAG_RANGED, PFLAG_ROT_STENCH, PFLAG_SHIELD_EXP, PFLAG_SKELETON,
    PFLAG_SOUL_SIPHON, PFLAG_STEEL_BROW, PFLAG_UNDEAD, PFLAG_UNDERDOG, PFLAG_UNDYING_FLESH,
    PFLAG_UNHOLD_REGEN, PFLAG_UNLIFE, PFLAG_VAMPIRE, PFLAG_ZOMBIE,
    PFLAG2_JADE_SHELL, PFLAG2_SCHRAT_RANGED75, PFLAG2_TROLL_REGEN10, PFLAG2_USES_FATIGUE,
};
pub use graves::Graves;
pub use hide::{DamageKind, Hide};
pub use lance::*;
pub use battle::{ActorRoster, CavalryRound, CorpseGearInfo, FlatBattleState};
pub use beast::{BeastKind, BeastState, Brood};
pub use flags::*;
pub use flight::*;
pub use live::{
    parse_live_public_json, parse_live_public_json_with_skill_maps,
    parse_live_public_value_with_skill_maps,
};
pub use loadout::LiveActorSkillMap;
pub use map::{FastRng, FlatMap};
pub use mount::*;
pub use names::{is_soul_species_cls, is_soulbound_cls};
pub use posture::Posture;
pub use public_view::PublicBoardView;
pub use skills::*;
pub use snapshot::parse_snapshot_json;
pub use soul::*;
pub use talents::*;
pub use stats::apply_pos_mult_f32;

/// Telemetry counter tracking legacy payloads lacking explicit public `"tq"` queue field.
pub static LIVE_TQ_FALLBACK_COUNT: AtomicU64 = AtomicU64::new(0);

pub const MAX_TILES: usize = 1024;
pub const MAX_ACTORS: usize = 64;
pub const MAX_TQ: usize = 80;
