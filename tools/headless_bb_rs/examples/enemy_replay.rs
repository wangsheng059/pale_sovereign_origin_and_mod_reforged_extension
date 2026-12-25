//! Puts the engine's enemy in the place of recorded live enemies and compares what both do.
//! usage: enemy_replay <enemy_bc.bin> <seeds> <out.tsv> <records.jsonl>...
use headless_bb_rs::{enemy_bc::*, hex, state::*};
use rayon::prelude::*;
use serde_json::Value;
use std::fmt::Write;

fn nearest(b: &FlatBattleState, uid: usize, tile: i16) -> i32 {
    (0..b.n_actors).filter(|&i| b.actors[i].alive() && b.actors[i].side != b.actors[uid].side && !b.actors[i].non_combatant())
        .map(|i| b.map.tile_dist(tile, b.actors[i].tile)).min().unwrap_or(99)
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    load_enemy_bc_file(&args[1]).unwrap();
    let seeds: u64 = args[2].parse().unwrap();
    let (m, t, p) = get_enemy_bc_snapshot().unwrap();
    let pool = rayon::ThreadPoolBuilder::new().stack_size(64 << 20).num_threads(8).build().unwrap();
    let mut out = String::new();
    for f in &args[4..] {
        let text = std::fs::read_to_string(f).unwrap();
        let lines: Vec<&str> = text.lines().collect();
        let rows: Vec<String> = pool.install(|| lines.par_iter().enumerate().map(|(li, line)| {
            let v: Value = serde_json::from_str(line).unwrap();
            // Of a unit in the fog only its position and health are recorded.
            if !v["snap"]["actors"].as_array().is_some_and(|l| l.iter().any(|x| x["id"] == v["eid"])) { return String::new(); }
            let Some((b, uid, _)) = board_of_live_record(&v, 7 + li as u64) else { return String::new() };
            let n = |k: &str| v[k].as_i64().unwrap_or(0);
            let h = b.map.height as i64;
            let (from, to) = ((n("fx") * h + n("fy")) as i16, (n("ex") * h + n("ey")) as i16);
            if b.actors[uid].tile != from { return String::new(); }
            let acts = v["acts"].as_array().map_or(0, |a| a.len());
            let first = v["acts"][0]["sid"].as_str().unwrap_or("-").to_string();
            let real = if acts > 0 { "skill" } else if from != to { "move" } else if n("w") != 0 { "wait" } else { "end" };
            let zoc = hex::zoc_count_at(&b, from, b.actors[uid].side);
            let a = &b.actors[uid];
            let mut s = String::new();
            write!(s, "{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}", v["camp"].as_str().unwrap_or("?"), v["bid"].as_str().unwrap_or("?"), n("round"), n("step"), n("ap0"),
                n("fw"), u8::from(a.is_ranged()), a.pri_max_r, zoc, nearest(&b, uid, from), real, first, a.morale).unwrap();
            write!(s, "\t{}\t{}\t{}", b.map.tile_dist(from, to), nearest(&b, uid, to), hex::zoc_count_at(&b, to, a.side)).unwrap();
            for k in 0..seeds {
                let mut c = b.fast_clone(0x9E37 * (k + 1) + li as u64);
                c.actors[uid].used_skill = 0;
                let (ap, fat) = (c.actors[uid].ap, c.actors[uid].fat);
                let r = step_enemy_bc_mixed(&mut c, uid, m.as_ref(), t, p);
                let z = &c.actors[uid];
                let hit = c.p_dmg != b.p_dmg || c.e_dmg != b.e_dmg || z.used_skill != 0 || c.n_actors != b.n_actors;
                let kind = if r == 2 { "wait" } else if hit { "skill" } else if z.tile != from { "move" } else if r == 0 { "end" } else if z.ap != ap || z.fat != fat { "skill" } else { "end" };
                let dest = if z.alive_on_map() { z.tile } else { from };
                write!(s, "\t{kind},{},{},{}", b.map.tile_dist(dest, to), nearest(&b, uid, dest), hex::zoc_count_at(&b, dest, a.side)).unwrap();
            }
            s
        }).collect());
        println!("{f}: {} records, {} usable", rows.len(), rows.iter().filter(|r| !r.is_empty()).count());
        for r in rows.into_iter().filter(|r| !r.is_empty()) { out += &r; out.push('\n'); }
    }
    std::fs::write(&args[3], out).unwrap();
}
