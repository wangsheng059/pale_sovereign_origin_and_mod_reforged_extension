//! usage: enemy_moves_dump <out.bin> <records.jsonl>... ; one block per recorded move:
//! kind, battle no., tiles, index of the real one (-1: not reachable here), scene, then per tile: distance to the real one, features
use headless_bb_rs::{enemy_bc::*, policy::enemy::moves::*, hex};
use rayon::prelude::*;
use serde_json::Value;
use std::io::Write;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let pool = rayon::ThreadPoolBuilder::new().stack_size(64 << 20).num_threads(12).build().unwrap();
    let mut file = std::io::BufWriter::new(std::fs::File::create(&args[1]).unwrap());
    let mut battle = 0usize; let mut last = String::new();
    let (mut n, mut lost) = (0, 0);
    for f in &args[2..] {
        let text = std::fs::read_to_string(f).unwrap();
        let lines: Vec<&str> = text.lines().collect();
        let rows: Vec<Option<(String, Vec<f32>)>> = pool.install(|| lines.par_iter().map(|line| {
            let v: Value = serde_json::from_str(line).ok()?;
            if v["acts"].as_array().map_or(0, |a| a.len()) > 0 { return None; }
            // Of a walker in the fog only its position and health are recorded.
            if !v["snap"]["actors"].as_array()?.iter().any(|x| x["id"] == v["eid"]) { return None; }
            let (b, uid, _) = board_of_live_record(&v, 7)?;
            let g = |k: &str| v[k].as_i64().unwrap_or(0);
            let h = b.map.height as i64;
            let (from, to) = ((g("fx") * h + g("fy")) as i16, (g("ex") * h + g("ey")) as i16);
            let a = &b.actors[uid];
            if from == to || a.tile != from || a.morale <= 0 { return None; }
            let grid = hex::compute_reachable(&b, uid, a.ap);
            let w = survey(&b, uid, &grid)?;
            let tiles = &grid.reachable[..grid.n_reach];
            let real = tiles.iter().position(|&t| t == to).map_or(-1.0, |i| i as f32);
            let mut out = vec![walker_kind(a) as f32, 0.0, tiles.len() as f32, real];
            out.extend(w.scene);
            for &t in tiles {
                out.push(b.map.tile_dist(t, to) as f32);
                out.extend(tile_feats(&b, uid, &w, &grid, t));
            }
            Some((v["bid"].as_str().unwrap_or("?").to_string(), out))
        }).collect());
        for (bid, mut r) in rows.into_iter().flatten() {
            if bid != last { battle += 1; last = bid; }
            r[1] = battle as f32;
            n += 1; if r[3] < 0.0 { lost += 1; }
            for x in r { file.write_all(&x.to_le_bytes()).unwrap(); }
        }
    }
    println!("{n} moves, {lost} with a destination the engine cannot reach");
}
