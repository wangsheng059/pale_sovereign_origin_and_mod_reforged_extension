//! PyO3 Python extension module `headless_bb_rs` & shared Rust core engine for Battle Brothers Gen 81 Plan B.
#![allow(dead_code)]
#![recursion_limit = "256"]

pub mod combat;
pub mod enemy_bc;
pub mod hex;
pub mod ort_eval;
pub mod plan_b_eval;
pub mod policy;
pub mod procgen;
pub mod search;
pub mod state;

#[cfg(test)]
mod tests_gen85;
#[cfg(test)]
mod tests_gen86;
#[cfg(test)]
mod tests_gen87;
#[cfg(test)]
mod tests_gen88_stage1;
#[cfg(test)]
mod tests_gen88_round4;
#[cfg(test)]
mod tests_gen88_round5;
#[cfg(test)]
mod tests_gen88_round5_4;
#[cfg(test)]
mod tests_gen88_round6;
#[cfg(test)]
mod tests_gen88_stage2;

#[cfg(feature = "python")]
include!("py_bindings.rs");

#[cfg(test)]
mod tests_gen88_field_skills;
#[cfg(test)]
mod tests_gen88_round10;
#[cfg(test)]
mod tests_gen89_block0;
#[cfg(test)]
mod tests_gen89_round12;
#[cfg(test)]
mod tests_gen90_block0;
#[cfg(test)]
mod tests_round13;
#[cfg(test)]
mod tests_gen90_block2;
#[cfg(test)]
mod tests_gen91_step01;
#[cfg(test)]
mod tests_gen91_ebc6;
#[cfg(test)]
mod tests_round14_pale;
#[cfg(test)]
mod tests_round14_crusader;
#[cfg(test)]
mod tests_enemy;
#[cfg(test)]
mod tests_talents;
#[cfg(test)]
mod tests_flight;
#[cfg(test)]
mod tests_v63;
