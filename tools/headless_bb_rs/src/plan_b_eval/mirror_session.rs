use super::battle_runner::calc_core_dead_rs;
use super::config_and_gates::*;
use super::decide::decide_plan_b_on_state;
use super::triggers::*;
use crate::combat::*;
use crate::ort_eval;
use crate::policy::*;
use crate::search::has_afterstate_scorer;
use crate::state::*;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::time::Instant;

/// Per-side step state for two-process isolated serial-GPU mirror matches (`MirrorArenaSession`).
#[derive(Clone, Debug, Default)]
struct MirrorSideRuntime {
    active_regime: usize,
    squad_round: u16,
    squad_focus_uid: i16,
    squad_line_anchor: i8,
    seg_state: HashMap<(u16, usize, u8, u8), (u8, i16, i16, u8, u64, u32)>,
}

/// Serializable decision packet returned by one isolated arm process and applied identically by both.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct MirrorStepDecision {
    pub acting_side: u8,
    pub uid: usize,
    pub use_override: bool,
    pub kind: u8,
    pub slot_idx: i8,
    pub dest_tile: i16,
    pub target_uid: i16,
    pub prio_q: i16,
    pub regime: u8,
    pub squad_focus_uid: i16,
    pub squad_line_anchor: i8,
    pub searched: bool,
    pub fast_screened: bool,
    pub elapsed_ms: f64,
    pub total_sims: u32,
    pub max_depth: u8,
}

/// Serializable status snapshot returned before/after each lockstep action in `MirrorArenaSession`.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct MirrorSessionStatus {
    pub done: bool,
    pub acting_side: i8,
    pub uid: i32,
    pub round: u16,
    pub state_hash: u64,
}

/// Step-by-step deterministic mirror battle session enabling two isolated OS processes / TCP ports
/// to alternate exclusive GPU search while asserting bit-identical battle-state progression.
pub struct MirrorArenaSession {
    b: FlatBattleState,
    seed: u64,
    max_rounds: u16,
    side_rt: [MirrorSideRuntime; 2],
    cur_uid: Option<usize>,
    cur_safety: u8,
    cur_did_wait: bool,
    done: bool,
    t_battle: Instant,
    nodes: [usize; 2],
    fast_screen_skips: [usize; 2],
    overrides: [usize; 2],
    atomic_fallbacks: [usize; 2],
    second_action_searches: [usize; 2],
    max_depth: [u8; 2],
    latencies_ms: [Vec<f64>; 2],
    sims_per_node: [Vec<u32>; 2],
}

impl MirrorArenaSession {
    pub fn new(snap_json: &str, seed: u64, max_rounds: u16) -> Result<Self, String> {
        let mut b = parse_snapshot_json(snap_json, seed)?;
        b.is_mirror = true;
        b.gen82_living_tactics = true;
        b.g83_tac_mask = 0;
        b.use_u_pve = false;
        let mut sess = Self {
            b,
            seed,
            max_rounds: max_rounds.max(1),
            side_rt: [MirrorSideRuntime::default(), MirrorSideRuntime::default()],
            cur_uid: None,
            cur_safety: 0,
            cur_did_wait: false,
            done: false,
            t_battle: Instant::now(),
            nodes: [0, 0],
            fast_screen_skips: [0, 0],
            overrides: [0, 0],
            atomic_fallbacks: [0, 0],
            second_action_searches: [0, 0],
            max_depth: [0, 0],
            latencies_ms: [Vec::with_capacity(128), Vec::with_capacity(128)],
            sims_per_node: [Vec::with_capacity(128), Vec::with_capacity(128)],
        };
        sess.advance_to_next_step();
        Ok(sess)
    }

    /// Deterministic FNV-1a checksum across core state & RNG for strict two-process lockstep auditing.
    pub fn state_checksum(&self) -> u64 {
        let mut h: u64 = 0xcbf2_9ce4_8422_2325;
        let mix = |h: &mut u64, v: u64| {
            *h ^= v;
            *h = h.wrapping_mul(0x0000_0100_0000_01B3);
        };
        mix(&mut h, self.b.round as u64);
        mix(&mut h, self.b.n_actors as u64);
        mix(&mut h, self.b.rng.state);
        mix(&mut h, self.b.tq_head as u64);
        mix(&mut h, self.b.tq_tail as u64);
        mix(&mut h, self.b.active_uid as u64);
        mix(&mut h, self.cur_uid.map(|u| u as u64).unwrap_or(u64::MAX));
        mix(&mut h, self.cur_safety as u64);
        for i in 0..self.b.n_actors {
            let a = &self.b.actors[i];
            mix(&mut h, ((a.side as u64) << 48) | ((a.hp as u16 as u64) << 32) | ((a.fat as u16 as u64) << 16) | (a.ap as u16 as u64));
            mix(&mut h, ((a.tile as u16 as u64) << 48) | ((a.body_arm as u16 as u64) << 32) | ((a.head_arm as u16 as u64) << 16) | (a.is_turn_done as u64));
            mix(&mut h, a.flags as u64);
            mix(&mut h, a.effects);
        }
        h
    }

    fn finish_current_actor_turn(&mut self) {
        if let Some(uid) = self.cur_uid.take() {
            if !self.cur_did_wait && self.b.actors[uid].alive() && self.b.actors[uid].is_turn_done == 0 {
                self.b.actors[uid].is_turn_done = 1;
            }
            if self.b.actors[uid].alive() && self.b.actors[uid].is_turn_done != 0 {
                on_actor_turn_end(&mut self.b, uid);
            }
            self.b.active_uid = -1;
            self.cur_safety = 0;
            self.cur_did_wait = false;
        }
    }

    fn advance_to_next_step(&mut self) {
        loop {
            let (ended, _) = is_battle_over(&self.b);
            if ended {
                self.finish_current_actor_turn();
                self.done = true;
                return;
            }
            if let Some(uid) = self.cur_uid {
                if self.b.actors[uid].alive()
                    && self.b.actors[uid].is_turn_done == 0
                    && self.b.actors[uid].can_continue_turn()
                    && self.cur_safety < 10
                {
                    return;
                }
                self.finish_current_actor_turn();
            }
            if self.b.tq_head >= self.b.tq_tail {
                if self.b.round >= self.max_rounds {
                    self.done = true;
                    return;
                }
                start_new_round(&mut self.b);
                refresh_public_focus_blackboard(&mut self.b);
                continue;
            }
            while let Some(u16_id) = self.b.pop_tq() {
                let (e2, _) = is_battle_over(&self.b);
                if e2 {
                    self.done = true;
                    return;
                }
                let uid = u16_id as usize;
                if uid >= self.b.n_actors || !self.b.actors[uid].alive() || self.b.actors[uid].is_turn_done != 0 {
                    continue;
                }
                if self.b.actors[uid].wait_spent == 0 {
                    if !on_actor_turn_start(&mut self.b, uid) {
                        continue;
                    }
                }
                self.b.active_uid = uid as i16;
                self.cur_uid = Some(uid);
                self.cur_safety = 0;
                self.cur_did_wait = false;
                if self.b.actors[uid].alive()
                    && self.b.actors[uid].is_turn_done == 0
                    && self.b.actors[uid].can_continue_turn()
                {
                    return;
                }
                self.finish_current_actor_turn();
            }
        }
    }

    pub fn status(&self) -> MirrorSessionStatus {
        let (acting_side, uid) = if let Some(u) = self.cur_uid {
            (self.b.actors[u].side as i8, u as i32)
        } else {
            (-1, -1)
        };
        MirrorSessionStatus {
            done: self.done,
            acting_side,
            uid,
            round: self.b.round,
            state_hash: self.state_checksum(),
        }
    }

    /// Decide the next single action using THIS process's binary, loaded ORT/Head/EBC, and `cfg`.
    /// Leaves battle state untouched (perspective flips are cleanly undone before returning).
    pub fn decide_current_step(&mut self, cfg: &BattleEvalConfig) -> Result<MirrorStepDecision, String> {
        let uid = self.cur_uid.ok_or_else(|| "MirrorArenaSession already finished".to_string())?;
        let acting_side = (self.b.actors[uid].side as usize).min(1);
        let is_planb = cfg.arm.eq_ignore_ascii_case("planb") || cfg.arm.to_ascii_lowercase().starts_with("planb");
        let flipped = acting_side == 1;
        if flipped {
            self.b.flip_perspective();
        }
        self.b.max_cands_override = cfg.max_cands;
        let ranker_ready = is_planb && has_afterstate_scorer() && ort_eval::has_afterstate_model();

        let rt = &mut self.side_rt[acting_side];
        if self.b.round != rt.squad_round {
            rt.squad_round = self.b.round;
            rt.squad_focus_uid = -1;
            rt.squad_line_anchor = 0;
        }
        self.b.squad_focus_uid = rt.squad_focus_uid;
        self.b.squad_line_anchor = rt.squad_line_anchor;

        let out = if !is_planb {
            MirrorStepDecision {
                acting_side: acting_side as u8,
                uid,
                use_override: false,
                kind: 0,
                slot_idx: -1,
                dest_tile: -1,
                target_uid: -1,
                prio_q: 0,
                regime: rt.active_regime as u8,
                squad_focus_uid: rt.squad_focus_uid,
                squad_line_anchor: rt.squad_line_anchor,
                searched: false,
                fast_screened: false,
                elapsed_ms: 0.0,
                total_sims: 0,
                max_depth: 0,
            }
        } else {
            let (do_atomic, is_crisis) = is_atomic_puct_trigger_rs(&self.b, uid, cfg, &rt.seg_state);
            if !do_atomic {
                MirrorStepDecision {
                    acting_side: acting_side as u8,
                    uid,
                    use_override: false,
                    kind: 0,
                    slot_idx: -1,
                    dest_tile: -1,
                    target_uid: -1,
                    prio_q: 0,
                    regime: rt.active_regime as u8,
                    squad_focus_uid: rt.squad_focus_uid,
                    squad_line_anchor: rt.squad_line_anchor,
                    searched: false,
                    fast_screened: false,
                    elapsed_ms: 0.0,
                    total_sims: 0,
                    max_depth: 0,
                }
            } else {
                let a_snap = self.b.actors[uid];
                let skey = (self.b.round, uid, a_snap.wait_spent, a_snap.berserk_spent);
                let new_cnt = rt.seg_state.get(&skey).map(|x| x.0 + 1).unwrap_or(1);
                if new_cnt >= 2 {
                    self.second_action_searches[acting_side] += 1;
                }
                rt.seg_state.insert(
                    skey,
                    (new_cnt, a_snap.ap, a_snap.tile, a_snap.quick_hands_spent, a_snap.effects, a_snap.flags),
                );
                let is_pale_co = is_pale_company_rs(&self.b, 0);
                let eff_margin = if is_pale_co { cfg.pale_accept_margin } else { cfg.atomic_accept_margin };
                let rem_q = self.b.tq_tail.saturating_sub(self.b.tq_head);
                let d_seed = decision_seed_mix(
                    self.seed ^ ((acting_side as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15)),
                    self.b.round,
                    uid,
                    a_snap.ap,
                    rem_q,
                    0xC3C3_8603,
                );
                let d_cfg = PlanBDecisionConfig {
                    budget_ms: cfg.rust_budget_ms,
                    max_sims: cfg.max_sims,
                    n_beliefs: cfg.n_beliefs,
                    mode_macro: false,
                    fallback_regime: rt.active_regime,
                    rng_seed: d_seed,
                    pure_plan_b_mode: cfg.pure_plan_b_mode,
                    tie_eps: cfg.tie_eps,
                    accept_margin: eff_margin,
                    non_pale_macro_mode: "off".to_string(),
                    leaf_mode: cfg.leaf_mode,
                    leaf_blend_w: cfg.leaf_blend_w,
                    leaf_horizon: cfg.leaf_horizon,
                    puct_max_depth: cfg.puct_max_depth,
                    use_internal_nn_priors: true,
                    enable_enemy_min_nodes: true,
                    enemy_aggro_mode: 0,
                    mentor_k_mult: cfg.mentor_k_mult,
                    ranker_ready,
                    scale_dynamic_budget: cfg.scale_dynamic_budget,
                    is_crisis_override: is_crisis,
                    enable_fast_screen: cfg.enable_fast_screen,
                    fast_screen_p0: cfg.fast_screen_p0,
                    fast_screen_p2_max: cfg.fast_screen_p2_max,
                    fast_screen_v_win: cfg.fast_screen_v_win,
                    gate_mode: cfg.gate_mode.clone(),
                    eb_z: cfg.eb_z,
                    eb_min_adv: cfg.eb_min_adv,
                    s2_brake_slot: cfg.s2_brake_slot,
                    s2_halving: cfg.s2_halving,
                    s2_contact_coverage: cfg.s2_contact_coverage,
                    s2_sym_crn: cfg.s2_sym_crn,
                    s2_var_ucb: cfg.s2_var_ucb,
                    core_tiebreak: cfg.core_tiebreak,
                    phase_eb: cfg.phase_eb,
                    wide_budget: cfg.wide_budget,
                    capture_4table: false,
                    expected_afterstate: cfg.expected_afterstate,
                };
                let dec = decide_plan_b_on_state(&self.b, uid, &d_cfg);
                if dec.best_cand.target_uid >= 0
                    && (dec.best_cand.target_uid as usize) < self.b.n_actors
                    && self.b.actors[dec.best_cand.target_uid as usize].side == 1
                {
                    rt.squad_focus_uid = dec.best_cand.target_uid;
                }
                if dec.best_cand.dest_tile >= 0
                    && (dec.best_cand.dest_tile as usize) < self.b.map.n_tiles
                    && matches!(dec.best_cand.kind, 15 | 16 | 46 | 47 | 48 | 55 | 56)
                {
                    rt.squad_line_anchor = self.b.map.pos_x[dec.best_cand.dest_tile as usize].clamp(-127, 127) as i8;
                }
                MirrorStepDecision {
                    acting_side: acting_side as u8,
                    uid,
                    use_override: dec.override_active && dec.best_cand.kind != 0,
                    kind: dec.best_cand.kind,
                    slot_idx: dec.best_cand.slot_idx,
                    dest_tile: dec.best_cand.dest_tile,
                    target_uid: dec.best_cand.target_uid,
                    prio_q: dec.best_cand.prio_q,
                    regime: rt.active_regime as u8,
                    squad_focus_uid: rt.squad_focus_uid,
                    squad_line_anchor: rt.squad_line_anchor,
                    searched: true,
                    fast_screened: dec.fast_screened,
                    elapsed_ms: dec.elapsed_ms,
                    total_sims: dec.total_sims,
                    max_depth: dec.max_depth_reached,
                }
            }
        };

        if flipped {
            self.b.flip_perspective();
        }
        Ok(out)
    }

    /// Apply a previously decided action in lockstep across both isolated arm processes.
    pub fn apply_current_step(&mut self, dec: &MirrorStepDecision) -> Result<MirrorSessionStatus, String> {
        let uid = self.cur_uid.ok_or_else(|| "MirrorArenaSession already finished".to_string())?;
        if uid != dec.uid {
            return Err(format!("MirrorArenaSession uid mismatch: expected {}, got {}", uid, dec.uid));
        }
        let acting_side = (self.b.actors[uid].side as usize).min(1);
        if acting_side as u8 != dec.acting_side {
            return Err(format!("MirrorArenaSession side mismatch: expected {}, got {}", acting_side, dec.acting_side));
        }

        if dec.searched {
            self.nodes[acting_side] += 1;
            if dec.fast_screened {
                self.fast_screen_skips[acting_side] += 1;
            }
            self.latencies_ms[acting_side].push(dec.elapsed_ms);
            self.sims_per_node[acting_side].push(dec.total_sims);
            self.max_depth[acting_side] = self.max_depth[acting_side].max(dec.max_depth);
        }

        let flipped = acting_side == 1;
        if flipped {
            self.b.flip_perspective();
        }
        let rt = &mut self.side_rt[acting_side];
        rt.squad_round = self.b.round;
        rt.squad_focus_uid = dec.squad_focus_uid;
        rt.squad_line_anchor = dec.squad_line_anchor;
        self.b.squad_focus_uid = dec.squad_focus_uid;
        self.b.squad_line_anchor = dec.squad_line_anchor;
        self.cur_safety += 1;

        let step_res = if dec.use_override && dec.kind != 0 {
            self.overrides[acting_side] += 1;
            let prev_ap = self.b.actors[uid].ap;
            let prev_tile = self.b.actors[uid].tile;
            let prev_used = self.b.actors[uid].used_skill;
            let cand = CandidateAction {
                kind: dec.kind,
                slot_idx: dec.slot_idx,
                dest_tile: dec.dest_tile,
                target_uid: dec.target_uid,
                prio_q: dec.prio_q,
            };
            let r_exec = execute_candidate_rs(&mut self.b, uid, &cand, dec.regime);
            if r_exec == 0
                && self.b.actors[uid].ap == prev_ap
                && self.b.actors[uid].tile == prev_tile
                && self.b.actors[uid].used_skill == prev_used
            {
                self.atomic_fallbacks[acting_side] += 1;
            }
            r_exec
        } else {
            step_actor_regime(&mut self.b, uid, dec.regime)
        };

        let mut end_actor = false;
        match step_res {
            2 => {
                wait_actor_turn(&mut self.b, uid);
                self.cur_did_wait = true;
                end_actor = true;
            }
            0 => {
                self.b.actors[uid].is_turn_done = 1;
                end_actor = true;
            }
            _ => {}
        }
        if flipped {
            self.b.flip_perspective();
        }
        if end_actor {
            self.finish_current_actor_turn();
        }
        self.advance_to_next_step();
        Ok(self.status())
    }

    pub fn finish_result(&self) -> serde_json::Value {
        let (ended, winner) = is_battle_over(&self.b);
        let timed_out = if ended { 0 } else { 1 };
        let nat_win = if ended && winner == 0 { 1 } else { 0 };
        let nat_loss = if ended && winner == 1 { 1 } else { 0 };
        let draw = if ended && winner == 2 { 1 } else { 0 };

        let (p_start, p_alive, core_dead, chief_alive, p_hp_s, p_hp_r, p_vit_s, p_vit_r) = calc_core_dead_rs(&self.b, 0);
        let (e_start, e_alive, e_core_dead, _, e_hp_s, e_hp_r, e_vit_s, e_vit_r) = calc_core_dead_rs(&self.b, 1);
        let (won, legacy_won) = if nat_win == 1 {
            (1.0, 1.0)
        } else if nat_loss == 1 {
            (0.0, 0.0)
        } else if draw == 1 {
            (0.5, 0.5)
        } else {
            let lw = if p_vit_r > e_vit_r {
                1.0
            } else if p_vit_r < e_vit_r {
                0.0
            } else {
                0.5
            };
            (0.5, lw)
        };

        serde_json::json!({
            "won": won,
            "legacy_won": legacy_won,
            "nat_win": nat_win,
            "nat_loss": nat_loss,
            "draw": draw,
            "timed_out": timed_out,
            "rounds": self.b.round,
            "p_init_start": p_start,
            "e_init_start": e_start,
            "p_alive": p_alive,
            "p_dead": p_start.saturating_sub(p_alive),
            "core_dead": core_dead,
            "e_core_dead": e_core_dead,
            "chief_alive": chief_alive,
            "p_hp_frac": (p_hp_r as f64) / (p_hp_s.max(1) as f64),
            "e_hp_frac": (e_hp_r as f64) / (e_hp_s.max(1) as f64),
            "p_vital_frac": (p_vit_r as f64) / (p_vit_s.max(1) as f64),
            "e_vital_frac": (e_vit_r as f64) / (e_vit_s.max(1) as f64),
            "e_alive": e_alive,
            "e_killed": e_start.saturating_sub(e_alive),
            "wall_sec": self.t_battle.elapsed().as_secs_f64(),
            "side0": {
                "nodes": self.nodes[0],
                "fast_screen_skips": self.fast_screen_skips[0],
                "overrides": self.overrides[0],
                "atomic_fallbacks": self.atomic_fallbacks[0],
                "second_action_searches": self.second_action_searches[0],
                "max_depth": self.max_depth[0],
                "latencies_ms": self.latencies_ms[0],
                "sims_per_node": self.sims_per_node[0],
            },
            "side1": {
                "nodes": self.nodes[1],
                "fast_screen_skips": self.fast_screen_skips[1],
                "overrides": self.overrides[1],
                "atomic_fallbacks": self.atomic_fallbacks[1],
                "second_action_searches": self.second_action_searches[1],
                "max_depth": self.max_depth[1],
                "latencies_ms": self.latencies_ms[1],
                "sims_per_node": self.sims_per_node[1],
            }
        })
    }
}
