//! Offline diagnostics only. Never use a board hash or matching Q to infer equivalence.
use super::tree::{resolve_enemy_regime, sync_actor_rng};
use crate::combat::{on_actor_turn_end, wait_actor_turn};
use crate::policy::{execute_candidate_rs, playout_battle, step_actor_regime, CandidateAction};
use crate::state::FlatBattleState;
use serde_json::{json, Value};
use rayon::prelude::*;
use std::cell::RefCell;

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct WaitTrace {
    pub round: u16,
    pub resumed: bool,
    pub spent: bool,
    pub next: bool,
    pub resume_ap: i16,
    pub hp_resume: i16,
    pub intervening: u16,
    pub hostile_between: u16,
}

thread_local! {
    static CALIBRATED: RefCell<Vec<f32>> = const { RefCell::new(Vec::new()) };
    static COUNTS: RefCell<Vec<[[u32; 5]; 2]>> = const { RefCell::new(Vec::new()) };
    static BINDING: std::cell::Cell<Option<CandidateAction>> = const { std::cell::Cell::new(None) };
}

pub fn begin_wait_trace(b: &mut FlatBattleState, uid: usize) {
    COUNTS.with(|c| c.borrow_mut().clear());
    BINDING.set(None);
    CALIBRATED.with(|v| v.borrow_mut().clear());
    b.actors[uid].wait_trace = WaitTrace { round: b.round, ..Default::default() };
}

pub(super) fn calibrated(p: &[f32]) { CALIBRATED.with(|v| v.replace(p.to_vec())); }

pub(super) fn bind_base(c: CandidateAction) { BINDING.set(Some(c)); }
pub fn base_binding() -> Option<CandidateAction> { BINDING.get() }

pub(super) fn record(arm: usize, stage: usize, b: &FlatBattleState, uid: usize) {
    let t = b.actors[uid].wait_trace;
    if t.round == 0 { return; }
    COUNTS.with(|c| {
        let mut v = c.borrow_mut();
        if v.len() <= arm { v.resize(arm + 1, [[0; 5]; 2]); }
        let row = &mut v[arm][stage];
        for (n, hit) in row.iter_mut().zip([true, t.resumed, t.spent, b.round > t.round, t.next]) {
            *n += u32::from(hit);
        }
    });
}

fn first_step(b: &mut FlatBattleState, uid: usize, c: &CandidateAction, rg: u8, seed: u64) -> u8 {
    if b.tq_head < b.tq_tail && b.turn_queue[b.tq_head] as usize == uid { b.tq_head += 1; }
    sync_actor_rng(b, seed, uid);
    execute_candidate_rs(b, uid, c, rg)
}

fn finish(b: &mut FlatBattleState, uid: usize, rg: u8, first: u8) {
    let mut step = first;
    for _ in 0..8 {
        let a = &b.actors[uid];
        if step != 1 || !a.alive() || a.is_turn_done != 0 || !a.can_continue_turn() { break; }
        step = step_actor_regime(b, uid, rg);
    }
    if step == 2 {
        wait_actor_turn(b, uid);
    } else if b.actors[uid].alive() {
        b.actors[uid].is_turn_done = 1;
        on_actor_turn_end(b, uid);
    }
}

// Explain why an identical command failed the full-state equality test.
// This is descriptive only. Unknown differences still forbid sharing.
fn differences(a: &FlatBattleState, b: &FlatBattleState) -> Vec<&'static str> {
    let mut out = vec![];
    macro_rules! compare {
        ($($field:ident),+) => { $(if a.$field != b.$field { out.push(stringify!($field)); })+ };
    }
    compare!(rng, actors, turn_queue, tq_head, tq_tail, round, active_uid, focus_targets,
        squad_focus_uid, squad_line_anchor, company_contact, cavalry_round, skill_exec_seq,
        turn_prev_tiles, n_turn_prev_tiles, occ_actor, map, field, graves, queued_shots,
        n_actors, p_dmg, e_dmg, p_kills, e_kills, oath, onslaught_used, blitzkrieg_used);
    if out.is_empty() { out.push("other"); }
    out
}

// Only enabled by the local trace replay. Never feed these scores into
// calibration, selection or the live server response of a release build.
fn holdout(root: &FlatBattleState, uid: usize, cands: &[CandidateAction], rg: u8,
           seed: u64, enemy_mode: u8) -> Value {
    let Ok(option) = std::env::var("PLANB_WAIT_HOLDOUT") else { return Value::Null; };
    let n = option.parse::<usize>().unwrap_or(0);
    if !matches!(n,32 | 64 | 128) { return Value::Null; }
    let snapshot = crate::enemy_bc::get_enemy_bc_snapshot();
    let model = snapshot.as_ref().map(|(m,t,p)| (m.as_ref(),*t,*p));
    let draws: Vec<_> = (0..n).into_par_iter().map(|i| {
        let s = seed ^ 0x0D6E_8FEB_8665_9FD9 ^ (i as u64 + 1).wrapping_mul(0xA24B_AED4_963E_E407);
        let belief = root.clone_public_belief(s,true);
        let mut state = Box::new(belief.fast_clone(s));
        let enemy = resolve_enemy_regime(enemy_mode,i);
        cands.iter().enumerate().map(|(idx,c)| {
            if idx != 0 { state.reset_from_belief(&belief,s); }
            if state.tq_head < state.tq_tail && state.turn_queue[state.tq_head] as usize == uid {
                state.tq_head += 1;
            }
            super::tree::complete_root(&mut state,uid,c,rg,s);
            let (winner,score,end) = crate::policy::playout_with_model(&mut state,rg,enemy,
                root.round.saturating_add(32),s,None,0,model);
            let (all,alive,loss,_,_,hp,_,armor_hp) = crate::plan_b_eval::calc_core_dead_rs(&state,0);
            let resolved = crate::combat::is_battle_over(&state).0;
            (if resolved { winner } else { -1 },score,all-alive,(loss*100.0).round() as i32,hp,armor_hp,end)
        }).collect::<Vec<_>>()
    }).collect();
    json!(draws)
}

pub fn wait_report(root: &FlatBattleState, uid: usize, cands: &[CandidateAction], probe: Option<CandidateAction>,
                   rg: u8, seed: u64, enemy_mode: u8) -> Value {
    let counts = COUNTS.with(|c| c.take());
    let mut windows = vec![Vec::new(); cands.len()];
    let mut same = vec![0; cands.len()];
    let mut same_first = vec![0; cands.len()];
    let mut first_wait = vec![0; cands.len()];
    let mut shared_checks = [0u32; 3];
    let mut first_delta = vec![Vec::new(); cands.len()];
    let mut order = Vec::new();
    for i in 1..=16u64 {
        let s = seed ^ i.wrapping_mul(0x9E37_79B9_7F4A_7C15);
        let belief = root.clone_public_belief(s, true);
        let mut reference = None;
        let mut immediate = None;
        for (k,c) in cands.iter().enumerate() {
            let mut b = belief.fast_clone(s);
            let first = first_step(&mut b, uid, c, rg, s);
            // Stationary primary attacks address a unit. The probe stores the target
            // tile and the generator the origin; execution never walks to either.
            let same_id = probe.is_some_and(|p| (p.kind,p.slot_idx,p.target_uid)
                == (c.kind,c.slot_idx,c.target_uid) && (p.dest_tile == c.dest_tile ||
                (p.kind == crate::policy::ATTACK_PRIMARY_KIND && c.dest_tile == root.actors[uid].tile
                 && p.target_uid >= 0 && (p.target_uid as usize) < root.n_actors
                 && p.dest_tile == root.actors[p.target_uid as usize].tile)));
            if k == 0 { immediate = Some((first,b.clone())); }
            else if same_id && immediate.as_ref().is_some_and(|(ret,r)| *ret == first && *r == b) {
                same_first[k] += 1;
            } else if same_id && first_delta[k].is_empty() {
                if let Some((ret,state)) = &immediate {
                    first_delta[k] = differences(state, &b);
                    if *ret != first { first_delta[k].push("step"); }
                }
            }
            finish(&mut b, uid, rg, first);
            if first == 2 { first_wait[k] += 1; }
            if k == 0 {
                if let Some(bound) = base_binding() {
                    let mut trial = belief.fast_clone(s);
                    let ret = first_step(&mut trial, uid, &bound, rg, s);
                    shared_checks[0] += 1;
                    shared_checks[1] += u32::from(immediate.as_ref().is_some_and(
                        |(code,snapshot)| ret == *code && trial == *snapshot));
                    finish(&mut trial, uid, rg, ret);
                    shared_checks[2] += u32::from(ret == first && trial == b);
                }
                reference = Some((first, b.clone()));
            } else if same_id
                && reference.as_ref().is_some_and(|(ret,r)| *ret == first && *r == b) {
                same[k] += 1;
            }
            let enemy = resolve_enemy_regime(enemy_mode, i as usize - 1);
            let (_,end,_) = playout_battle(&mut b, rg, enemy, root.round + 1, s);
            let a = b.actors[uid];
            let next_pos = b.turn_queue[b.tq_head..b.tq_tail].iter().position(|&u| u as usize == uid);
            let (_,next,_) = playout_battle(&mut b, rg, enemy, root.round + 2, s);
            let t = b.actors[uid].wait_trace;
            windows[k].push(json!([end, next, a.wait_trace.resumed, a.wait_trace.spent,
                a.alive(), next_pos, t.next, a.wait_trace.hp_resume, t.intervening, t.hostile_between]));
        }
    }
    for &u in &root.turn_queue[root.tq_head..root.tq_tail] { order.push(u); }
    json!({"holdout":holdout(root,uid,cands,rg,seed,enemy_mode),
           "calibrated": CALIBRATED.with(|v| v.take()),"queue":order,"completed":counts,"windows":windows,
           "same_first":same_first,"first_delta":first_delta,"same":same,"first_wait":first_wait,"shared_checks":shared_checks})
}
