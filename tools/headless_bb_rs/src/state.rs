//! Shared tactical state and stable entry points for live and snapshot decoding.

use std::sync::atomic::AtomicU64;

mod actor;
mod battle;
mod flags;
mod live;
mod loadout;
mod map;
mod names;
mod skills;
mod snapshot;
mod stats;

pub use actor::{FlatActor, PaleCombatState};
pub use battle::FlatBattleState;
pub use flags::*;
pub use live::{parse_live_public_json, parse_live_public_json_with_skill_maps};
pub use loadout::LiveActorSkillMap;
pub use map::{FastRng, FlatMap};
pub use names::{is_soul_species_cls, is_soulbound_cls};
pub use skills::*;
pub use snapshot::parse_snapshot_json;
pub use stats::apply_pos_mult_f32;

/// Telemetry counter tracking legacy payloads lacking explicit public `"tq"` queue field.
pub static LIVE_TQ_FALLBACK_COUNT: AtomicU64 = AtomicU64::new(0);

pub const MAX_TILES: usize = 1024;
pub const MAX_ACTORS: usize = 64;
pub const MAX_TQ: usize = 80;
