//! Shared Plan B Decision Gating & Pure-Rust Full-Battle Evaluation Engine (`plan_b_eval`).
//!
//! Unifies live `plan_b_server.exe` and offline Gen 85 cross-origin evaluation onto ONE
//! Rust decision core (`decide_plan_b_on_state`) and ONE in-memory `FlatBattleState` engine:
//!   - Identical Stage-1 aligned physics (`[SkillSlot; 8]`, living 4-hex Banner aura, Top-20 live fixes)
//!   - Identical Enemy AI (`enemy_bc_v1.bin` mixed/pure, plus `aggro`/`default` robustness controls)
//!   - Identical macro-regime switching, Empirical-Bayes Pure Plan B, and Universal Adaptive Margin
//!   - Zero outer Python/JSON roundtrip overhead and zero Train-Serve/Eval divergence.

mod battle_runner;
mod config_and_gates;
mod decide;
mod mirror_session;
mod triggers;

pub use battle_runner::*;
pub use config_and_gates::*;
pub use decide::*;
pub use mirror_session::*;
pub use triggers::*;

#[cfg(test)]
pub(crate) use config_and_gates::resolve_scheme_a_plan;

#[cfg(test)]
mod tests;
