//! Deterministic policy and terminal-state signatures for bench_planb_flight.py boards.
use headless_bb_rs::{enemy_bc::*, policy::*, state::*};
use std::io::{BufWriter, Write};

fn main() {
    std::thread::Builder::new()
        .stack_size(32 << 20)
        .spawn(run)
        .unwrap()
        .join()
        .unwrap();
}

fn run() {
    let args: Vec<_> = std::env::args().collect();
    assert_eq!(args.len(), 3, "flight_replay <enemy-bc.bin> <boards.jsonl>");
    load_enemy_bc_file(&args[1]).unwrap();
    let input = std::fs::read_to_string(&args[2]).unwrap();
    let mut out = BufWriter::new(std::io::stdout().lock());
    for (i, line) in input.lines().enumerate() {
        let v: serde_json::Value = serde_json::from_str(line).unwrap();
        let (b, _) = parse_live_public_json(line, 7).unwrap();
        assert_eq!(b.n_actors, v["actors"].as_array().unwrap().len());
        if let Some(name) = v["fixture"].as_str() {
            let mut step = b.fast_clone(1001);
            let a = b.actors[1];
            let result = step_flyer(&mut step, 1);
            let after = step.actors[1];
            match name {
                "air_archer" => {
                    assert!(a.is_ranged() && a.is_airborne() && after.is_airborne());
                    assert_ne!(a.tile, after.tile);
                }
                "stunned_spit" | "wyvern_spit" => {
                    assert_eq!(a.flight.is_rider_stunned_aloft(), name == "stunned_spit");
                    assert_eq!((a.ap - after.ap, after.mount.fat - a.mount.fat), (4, 14));
                }
                "scavenge" => {
                    assert_eq!(after.mount.dur, a.mount.dur + 18);
                    assert_eq!(after.flight.scavenge_left + 1, a.flight.scavenge_left);
                    assert!(!after.flight.has_wing_injury());
                    assert_eq!(step.corpse_tile[10 * 32 + 14], 0);
                }
                "guarded_corpse" => {
                    assert_eq!(a.mount.dur, after.mount.dur);
                    assert_eq!(b.corpse_tile, step.corpse_tile);
                }
                "bone_dragon_takeoff" => assert!(!a.is_airborne() && after.is_airborne()),
                "bone_dragon_dive" | "air_duel" => {
                    let target = if name == "air_duel" { 2 } else { 0 };
                    let plan = headless_bb_rs::combat::best_charge(&b, 1, target, false)
                        .expect("flight charge candidate");
                    let value = headless_bb_rs::combat::charge_value(&b, 1, &plan);
                    writeln!(out, "{plan:?} {}", value.to_bits()).unwrap();
                }
                _ => {}
            }
            eprintln!("{name} {result:?} tile {}->{} AP {}->{} mount-fat {}->{} dur {}->{} rsa {} ranged {}",
                a.tile, after.tile, a.ap, after.ap, a.mount.fat, after.mount.fat, a.mount.dur,
                after.mount.dur, a.flight.is_rider_stunned_aloft(), a.is_ranged());
            writeln!(out, "{name} {result:?} {after:?} {}", step.rng.state).unwrap();
        }
        for k in 0..16 {
            let seed = 500001 + k * 1031 + i as u64;
            let mut state = b.fast_clone(seed);
            let (win, score, rounds) =
                playout_battle(&mut state, REGIME_DEFAULT, REGIME_ENEMY_BC, 24, seed);
            write!(
                out,
                "{i} {k} {win:?} {} {rounds:?} {}",
                score.to_bits(),
                state.rng.state
            )
            .unwrap();
            for a in &state.actors[..state.n_actors] {
                write!(
                    out,
                    " {:?} {:?} {:?} {:?}",
                    (
                        a.uid, a.tile, a.hp, a.body_arm, a.head_arm, a.fat, a.ap, a.morale,
                        a.effects, a.effects2
                    ),
                    a.flight,
                    a.mount,
                    a.kingfisher_trapped_uid
                )
                .unwrap();
            }
            writeln!(out).unwrap();
        }
    }
}
