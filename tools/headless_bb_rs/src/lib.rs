//! PyO3 Python extension module `headless_bb_rs` & shared Rust core engine for Battle Brothers Gen 81 Plan B.
#![allow(dead_code)]
#![recursion_limit = "256"]

pub mod combat;
pub mod hex;
pub mod ort_eval;
pub mod policy;
pub mod procgen;
pub mod search;
pub mod state;

#[cfg(feature = "python")]
include!("py_bindings.rs");
