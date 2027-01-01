//! Extra wall time and transition counters for the existing PLANB_PROFILE
//! opt-in. The prior preparation intervals are subsets of the parent timers.
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::time::Instant;

#[derive(Copy, Clone)]
pub(super) enum Phase {
    RootCandidates,
    RootInputs,
    InternalInputs,
    Window,
}

pub(super) enum Stop {
    Deadline,
    Battle,
    Round,
    Player,
    Enemy,
    ActorLimit,
}

static WALL: [AtomicU64; 4] = [const { AtomicU64::new(0) }; 4];
static ITEMS: [AtomicU64; 4] = [const { AtomicU64::new(0) }; 4];
static EVENTS: [AtomicU64; 6] = [const { AtomicU64::new(0) }; 6];
static ACTORS: AtomicU64 = AtomicU64::new(0);

pub(super) fn reset() {
    for x in WALL.iter().chain(&ITEMS).chain(&EVENTS).chain([&ACTORS]) {
        x.store(0, Relaxed);
    }
}

#[inline]
pub(super) fn start() -> Option<Instant> {
    super::planb_profile_enabled().then(Instant::now)
}

pub(super) fn record(phase: Phase, start: Option<Instant>, items: usize) {
    if let Some(t) = start {
        WALL[phase as usize].fetch_add(t.elapsed().as_nanos() as u64, Relaxed);
        ITEMS[phase as usize].fetch_add(items as u64, Relaxed);
    }
}

#[inline]
pub(super) fn stop(reason: Stop, actors: usize) {
    if super::planb_profile_enabled() {
        EVENTS[reason as usize].fetch_add(1, Relaxed);
        ACTORS.fetch_add(actors as u64, Relaxed);
    }
}

pub(super) fn summary() -> serde_json::Value {
    let row = |p: Phase| {
        serde_json::json!({
            "wall_ms": WALL[p as usize].load(Relaxed) as f64 / 1e6,
            "items": ITEMS[p as usize].load(Relaxed),
        })
    };
    serde_json::json!({
        "root_candidates": row(Phase::RootCandidates),
        "window": row(Phase::Window),
        "root_prior_inputs": row(Phase::RootInputs),
        "tree_prior_inputs": row(Phase::InternalInputs),
        "next": {
            "deadline": EVENTS[Stop::Deadline as usize].load(Relaxed),
            "battle_over": EVENTS[Stop::Battle as usize].load(Relaxed),
            "round_limit": EVENTS[Stop::Round as usize].load(Relaxed),
            "friendly_choice": EVENTS[Stop::Player as usize].load(Relaxed),
            "enemy_choice": EVENTS[Stop::Enemy as usize].load(Relaxed),
            "actor_limit": EVENTS[Stop::ActorLimit as usize].load(Relaxed),
            "actors_visited": ACTORS.load(Relaxed),
        }
    })
}
