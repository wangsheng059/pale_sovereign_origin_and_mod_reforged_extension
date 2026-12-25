//! What AI allies of recorded battles did in one turn, against what the engine lets them do from the same board.
//! usage: ally_turns <enemy_bc.bin> <ally_rounds.jsonl> <seeds>
//! A line holds the board at the first enemy step of a round (`live`) and where everybody stood one round later (`after`).
use headless_bb_rs::{combat::*, enemy_bc::*, policy::*, state::*};

/// False: as the engine played them before, by the player's plan.
const OWN_AI: bool = true;

fn turn(b: &mut FlatBattleState, u: usize) {
    let (m, t, p) = get_enemy_bc_snapshot().unwrap();
    let a = &mut b.actors[u];
    (a.is_turn_done, a.wait_spent, a.turn_started) = (0, 0, 0);
    if !on_actor_turn_start(b, u) {
        return;
    }
    for _ in 0..10 {
        if !b.actors[u].alive() || !b.actors[u].can_continue_turn() {
            return;
        }
        match if OWN_AI { step_enemy_bc_mixed(b, u, &m, t, p) } else { step_actor_regime(b, u, REGIME_DEFAULT) } {
            0 => return,
            // Its second go comes at the end of the round.
            2 if b.actors[u].wait_spent != 0 => return,
            2 => b.actors[u].wait_spent = 1,
            _ => {}
        }
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    load_enemy_bc_file(&args[1]).unwrap();
    std::thread::Builder::new().stack_size(64 << 20).spawn(move || run(&args)).unwrap().join().unwrap();
}

fn run(args: &[String]) {
    // Per distance to the nearest foe: turns, tiles walked, who walked, tiles to the nearest foe and brother after it, in contact.
    let mut sums = [[[0f64; 6]; 2]; 3];
    for l in std::fs::read_to_string(&args[2]).unwrap().lines() {
        let v: serde_json::Value = serde_json::from_str(l).unwrap();
        let Ok((root, _)) = parse_live_public_json(&v["live"].to_string(), 1) else { continue };
        let actors = v["live"]["actors"].as_array().unwrap();
        let near = |tile: i16, u: usize, foes: bool| (0..root.n_actors)
            .filter(|&i| i != u && root.actors[i].tile >= 0 && if foes { root.actors[i].side == 1 } else { root.actor_is_player_controlled(i) })
            .map(|i| root.map.tile_dist(tile, root.actors[i].tile)).min().unwrap_or(20);
        for u in 0..actors.len().min(root.n_actors) {
            let a = &root.actors[u];
            if a.side != 0 || root.actor_is_player_controlled(u) || a.tile < 0 {
                continue;
            }
            let after = v["after"].as_array().unwrap().iter().find(|x| x[0] == actors[u]["id"]);
            let Some(after) = after else { continue };
            let tile = (after[2].as_i64().unwrap() * root.map.height as i64 + after[3].as_i64().unwrap()) as i16;
            let group = match near(a.tile, u, true) { 0..=1 => 0, 2..=4 => 1, _ => 2 };
            let mut note = |who: usize, t: i16, weight: f64| {
                let walked = f64::from(root.map.tile_dist(a.tile, t));
                let foe = near(t, u, true);
                let row = [1.0, walked, f64::from(walked > 0.0), f64::from(foe), f64::from(near(t, u, false)), f64::from(foe <= 1)];
                for (s, x) in sums[group][who].iter_mut().zip(row) { *s += x * weight; }
            };
            note(0, tile, 1.0);
            let seeds: u64 = args[3].parse().unwrap();
            for s in 0..seeds {
                let mut b = root.fast_clone(0x9E37 * (s + 1));
                turn(&mut b, u);
                if b.actors[u].alive_on_map() { note(1, b.actors[u].tile, 1.0 / seeds as f64); }
            }
        }
    }
    println!("{:20}{:>7}{:>9}{:>9}{:>9}{:>9}{:>9}", "", "turns", "tiles", "walks", "to foe", "to bro", "contact");
    for (g, name) in ["in contact", "2-4 tiles away", "further"].iter().enumerate() {
        for (w, who) in ["live", "engine"].iter().enumerate() {
            let s = sums[g][w];
            println!("{name:14}{who:6}{:7.0}{:9.2}{:9.2}{:9.2}{:9.2}{:9.2}", s[0], s[1] / s[0], s[2] / s[0], s[3] / s[0], s[4] / s[0], s[5] / s[0]);
        }
    }
}
