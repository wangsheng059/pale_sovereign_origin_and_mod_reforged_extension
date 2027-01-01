//! Verify the tree's narrow fork predicate against the full two-entry
//! generator for every candidate actor on each recorded board.
//! Usage: ai_forks capture.board [...]. Output is one JSON object per file.
use headless_bb_rs::{policy::*, state::*};
use serde_json::{json, Value};
use std::{hint::black_box, time::Instant};

fn count(b: &FlatBattleState, test: impl Fn(&FlatBattleState, usize) -> bool) -> u64 {
    let mut bits = 0;
    for i in 0..b.n_actors {
        if test(black_box(b), i) {
            bits |= 1u64 << i;
        }
    }
    bits
}

fn verify() {
    for path in std::env::args().skip(1) {
        let doc: Value = serde_json::from_slice(&std::fs::read(&path).unwrap()).unwrap();
        let frames = doc["frames"].as_array().unwrap();
        let (mut full, mut probe, mut actors, mut forks) = (0u128, 0u128, 0usize, 0u64);
        for (index, frame) in frames.iter().enumerate() {
            let (mut b, _, _) =
                parse_live_public_value_with_skill_maps(&frame["state"], 63017).unwrap();
            let id = frame["observed"]["actor"]
                .as_str()
                .unwrap()
                .parse::<i64>()
                .unwrap();
            b.active_uid = frame["state"]["actors"]
                .as_array()
                .unwrap()
                .iter()
                .position(|a| a["id"] == id)
                .unwrap() as i16;
            actors += b.n_actors;
            let baseline = |b: &FlatBattleState, i| generate_candidates_rs(b, i, 2).len() >= 2;
            assert!(!has_turn_choice(&b, b.n_actors));
            let now = Instant::now();
            let (a, t, c) = if index % 2 == 0 {
                let a = count(&b, baseline);
                let t = now.elapsed().as_nanos();
                (a, t, count(&b, has_turn_choice))
            } else {
                let c = count(&b, has_turn_choice);
                let t = now.elapsed().as_nanos();
                (count(&b, baseline), t, c)
            };
            let total = now.elapsed().as_nanos();
            assert_eq!(a, c, "fork mismatch in {path} at frame {index}");
            full += if index % 2 == 0 { t } else { total - t };
            probe += if index % 2 == 0 { total - t } else { t };
            forks += u64::from(a.count_ones());
        }
        println!(
            "{}",
            json!({"source":path,"frames":frames.len(),"actors":actors,"forks":forks,
            "fullNs":full as u64,"probeNs":probe as u64})
        );
    }
}

fn main() {
    std::thread::Builder::new()
        .stack_size(32 << 20)
        .spawn(verify)
        .unwrap()
        .join()
        .unwrap();
}
