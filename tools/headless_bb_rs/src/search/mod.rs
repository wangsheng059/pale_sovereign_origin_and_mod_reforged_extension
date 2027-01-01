//! 24-Core Rayon Parallel Belief-State IS-MCTS, Synchronized CRN Evaluators,
//! and Strictly-Public Perspective-Symmetric Entity-Graph Feature Extraction for RTX 4090 Training.

mod afterstate;
mod board_features;
mod cand_features;
mod compact;
mod config;
mod doctrine_router;
mod g92_head;
mod profile;
mod tree;
mod timing;
#[cfg(feature = "decision-trace")]
mod wait_trace;
#[cfg(feature = "decision-trace")]
pub use wait_trace::*;

pub use afterstate::*;
pub use board_features::*;
pub use cand_features::*;
pub use compact::*;
pub use config::*;
pub use doctrine_router::*;
pub use g92_head::*;
pub use tree::*;

#[cfg(test)]
pub(crate) use board_features::battle_has_corpse_mechanics;
pub(crate) use tree::MIN_EB_PAIRS;
