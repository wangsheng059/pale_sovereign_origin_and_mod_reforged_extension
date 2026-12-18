//! Gen 88 Stage 2: Pure-CPU Zero-Heap Enemy Behavior Cloning (`EBC3`, `enemy_bc_v4.bin`).
//!
//! Architecture:
//! - Unified legal candidate generator `generate_enemy_bc_cands` (`K_e <= 16`, stack-allocated)
//!   covering all 11 enemy families' active skills (incl. 9 Crusader actives + Round 4-6 skills)
//!   AND composite `Step + Attack` / `Step + Shieldwall` moves.
//! - 64-dim stack-allocated tactical feature extractor `extract_ebc_features` (shared 1:1 between
//!   offline training and runtime MCTS rollouts — zero Train-Serve Skew!).
//! - Tiny L1-cache-resident FP32 MLP (`64 -> 48 ReLU -> 1` + `11x16` family-action bias = 3,345 params
//!   = 13.07 KB < 15 KB, zero heap, zero GPU usage), strictly backward-compatible with `EBC1 (48->32, 7)`
//!   and `EBC2 (56->32, 7)`.
//! - Wired into Rust playouts as 75%-80% Enemy BC (temperature-sampled) + 20%-25% `REGIME_ENEMY_AGGRO`.

mod cands;
mod exec_and_data;
mod features;
mod model;

pub use cands::*;
pub use exec_and_data::*;
pub use features::*;
pub use model::*;
