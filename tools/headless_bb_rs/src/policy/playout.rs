//! Battle simulation with optional wall-clock deadline.

use super::actions::{REGIME_ENEMY_AGGRO, REGIME_ENEMY_AGGRO_PURE, REGIME_ENEMY_BC};
use super::regime::step_actor_regime;
use crate::combat::{
    eval_battle_utility, is_battle_over, on_actor_turn_end, on_actor_turn_start, start_new_round,
    wait_actor_turn,
};
use crate::state::{FastRng, FlatBattleState};

/// Play out a complete battle (or from mid-state) under `(p_regime, e_regime)` to `max_rounds`.
pub fn playout_battle(b: &mut FlatBattleState, p_regime: u8, e_regime: u8, max_rounds: u16, sync_seed: u64) -> (i8, f32, u16) {
    playout_battle_with_deadline(b, p_regime, e_regime, max_rounds, sync_seed, None, 0)
}

/// Same as `playout_battle`, with an optional emergency wall-clock safety deadline (checked once per round)
/// so OS/scheduler jitter on huge 28+ actor battles can NEVER breach the 300ms hard cap!
pub fn playout_battle_with_deadline(
    b: &mut FlatBattleState,
    p_regime: u8,
    e_regime: u8,
    max_rounds: u16,
    sync_seed: u64,
    t0_opt: Option<std::time::Instant>,
    max_wall_ms: u64,
) -> (i8, f32, u16) {
    let ebc_arc = if !b.is_mirror && e_regime == REGIME_ENEMY_BC {
        crate::enemy_bc::get_enemy_bc_model()
    } else {
        None
    };
    let eff_e_rg = if e_regime == REGIME_ENEMY_AGGRO_PURE || e_regime == REGIME_ENEMY_BC { REGIME_ENEMY_AGGRO } else { e_regime };
    while b.round < max_rounds {
        if let Some(t0) = t0_opt {
            if (t0.elapsed().as_millis() as u64) >= max_wall_ms {
                break;
            }
        }
        let (ended, winner) = is_battle_over(b);
        if ended {
            return (winner, eval_battle_utility(b, false), b.round);
        }
        if b.tq_head >= b.tq_tail {
            if sync_seed != 0 {
                b.rng = FastRng::new(sync_seed ^ ((b.round as u64 + 1).wrapping_mul(1_000_003)) ^ 0x5A5A5A);
            }
            start_new_round(b);
            continue;
        }
        while let Some(u16_id) = b.pop_tq() {
            let (ended, winner) = is_battle_over(b);
            if ended {
                return (winner, eval_battle_utility(b, false), b.round);
            }
            let uid = u16_id as usize;
            if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].is_turn_done != 0 {
                continue;
            }
            if sync_seed != 0 {
                let s = sync_seed
                    ^ ((b.round as u64).wrapping_mul(1_000_003))
                    ^ ((uid as u64).wrapping_mul(9176))
                    ^ ((b.actors[uid].wait_spent as u64).wrapping_mul(31337));
                b.rng = FastRng::new(s);
            }
            if b.actors[uid].wait_spent == 0 {
                if !on_actor_turn_start(b, uid) {
                    continue;
                }
            }
            let is_enemy_side = b.actors[uid].side == 1;
            let rg = if !is_enemy_side { p_regime } else { eff_e_rg };
            let mut safety = 0;
            let mut did_wait = false;
            while b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 && b.actors[uid].can_continue_turn() && safety < 10 {
                safety += 1;
                let (e2, w2) = is_battle_over(b);
                if e2 {
                    return (w2, eval_battle_utility(b, false), b.round);
                }
                let step_res = if is_enemy_side {
                    if let Some(ref ebc) = ebc_arc {
                        crate::enemy_bc::step_enemy_bc_mixed(
                            b,
                            uid,
                            ebc,
                            crate::enemy_bc::get_ebc_temp(),
                            crate::enemy_bc::get_ebc_aggro_prob(),
                        )
                    } else {
                        step_actor_regime(b, uid, rg)
                    }
                } else {
                    step_actor_regime(b, uid, rg)
                };
                match step_res {
                    2 => {
                        wait_actor_turn(b, uid);
                        did_wait = true;
                        break;
                    }
                    0 => {
                        b.actors[uid].is_turn_done = 1;
                        break;
                    }
                    _ => {}
                }
            }
            if !did_wait && b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 {
                b.actors[uid].is_turn_done = 1;
            }
            if b.actors[uid].alive() && b.actors[uid].is_turn_done != 0 {
                on_actor_turn_end(b, uid);
            }
        }
    }
    let (ended, w) = is_battle_over(b);
    let timed_out = !ended && b.round >= max_rounds && max_rounds >= 32;
    (w, eval_battle_utility(b, timed_out), b.round)
}
