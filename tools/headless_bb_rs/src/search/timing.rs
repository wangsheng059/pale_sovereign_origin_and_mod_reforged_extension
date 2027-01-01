//! Compare all arms at the same round boundary before allocating search.
//! Horizons and noise estimates do not depend on which arm defers its turn.
use super::tree::{complete_root, resolve_enemy_regime};
use crate::policy::{playout_with_model, CandidateAction};
use crate::state::FlatBattleState;
use rayon::prelude::*;

#[allow(clippy::too_many_arguments)]
pub(super) fn measure(
    beliefs: &[FlatBattleState], samples: usize, uid: usize, cands: &[CandidateAction],
    regime: u8, enemy_mode: u8, seed: u64,
) -> Vec<f32> {
    let clock = super::profile::start();
    let snapshot = crate::enemy_bc::get_enemy_bc_snapshot();
    let model = snapshot.as_ref().map(|(m,t,p)| (m.as_ref(),*t,*p));
    let k = cands.len();
    let end = beliefs[0].round.saturating_add(2);
    let scores: Vec<f32> = (0..samples*k).into_par_iter().map_init(
        || None::<Box<FlatBattleState>>,
        |slot, index| {
            let row = index / k;
            let s = seed ^ (row as u64 + 1).wrapping_mul(0xD1B5_4A32_D192_ED03);
            let source = &beliefs[row % beliefs.len()];
            let b = match slot {
                Some(b) => { b.reset_from_belief(source, s); b }
                None => slot.insert(Box::new(source.fast_clone(s))),
            };
            if b.tq_head < b.tq_tail && b.turn_queue[b.tq_head] as usize == uid { b.tq_head += 1; }
            complete_root(b, uid, &cands[index % k], regime, s);
            let enemy = resolve_enemy_regime(enemy_mode, row);
            playout_with_model(b, regime, enemy, end, s, None, 0, model).1
        },
    ).collect();
    super::profile::record(super::profile::Phase::Window, clock, scores.len());
    scores
}

pub(super) fn reweight(priors: &mut [f32], scores: &[f32]) {
    let k = priors.len();
    let n = scores.len() / k;
    if n < 2 || !scores.iter().all(|s| s.is_finite()) { return; }
    // Center within each shared seed, so a lucky enemy miss common to all
    // plans does not enter the estimated uncertainty of their differences.
    let mut sums = vec![(0.0f64,0.0f64); k];
    for row in scores.chunks_exact(k) {
        let center = row.iter().map(|&s| f64::from(s)).sum::<f64>() / k as f64;
        for (s,&v) in sums.iter_mut().zip(row) {
            let delta = f64::from(v) - center;
            s.0 += delta;
            s.1 += delta * delta;
        }
    }
    let count = n as f64;
    for (p,(sum,sq)) in priors.iter_mut().zip(sums) {
        let mean = sum / count;
        let variance = (sq - sum*mean).max(0.0) / (count-1.0);
        // Bounded evidence: the short window can steer exploration, never
        // veto an action or override a measured final Q or execution gate.
        let signal = mean / (variance/count + 16.0).sqrt();
        *p *= (0.8 * signal.tanh()).exp() as f32;
    }
    let total = priors.iter().sum::<f32>().max(1e-6);
    for p in priors { *p /= total; }
}

#[test]
fn timing_evidence_is_symmetric_and_ignores_shared_noise() {
    let mut a = [0.5, 0.5];
    reweight(&mut a, &[10.0,10.0,-100.0,-100.0]);
    assert_eq!(a,[0.5,0.5]);
    let mut b = a;
    reweight(&mut a, &[8.0,4.0,100.0,96.0]);
    reweight(&mut b, &[0.0,4.0,-100.0,-96.0]);
    assert_eq!(a,[b[1],b[0]]);
    assert!(a[0] > a[1] && a[1] > 0.0);
}
