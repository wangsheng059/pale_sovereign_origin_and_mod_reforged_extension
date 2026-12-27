//! Terrain, elevation, obstacles and deployment lanes.

use crate::state::*;

/// Build a randomized Battle Brothers axial/offset hex map (`width x height`) with hills, obstacles, and bushes.
pub fn generate_procedural_map(rng: &mut FastRng, width: usize, height: usize, night_prob: f32) -> FlatMap {
    let n_tiles = (width * height).min(MAX_TILES);
    let mut fmap = FlatMap {
        width,
        height,
        n_tiles,
        is_night: rng.next_f32() < night_prob,
        pos_x: [0; MAX_TILES],
        pos_y: [0; MAX_TILES],
        levels: [0; MAX_TILES],
        tile_types: [0; MAX_TILES],
        bad_terrain: [0; MAX_TILES],
        static_blocked: [0; MAX_TILES],
        blocks_los: [0; MAX_TILES],
        hides_entity: [0; MAX_TILES],
        neighbors: [[-1; 6]; MAX_TILES],
        regular_hex_grid: true,
        dist_mat: Vec::new(),
        fort_choke_cover: [0.0; MAX_TILES],
    };

    let n_hills = rng.randint(1, 3) as usize;
    let mut hill_x = [0i32; 3];
    let mut hill_y = [0i32; 3];
    let mut hill_r = [0i32; 3];
    let mut hill_h = [1i8; 3];
    for h in 0..n_hills {
        hill_x[h] = rng.randint(4, (width as i32) - 5);
        hill_y[h] = rng.randint(3, (height as i32) - 4);
        hill_r[h] = rng.randint(2, 4);
        hill_h[h] = rng.randint(1, 2) as i8;
    }

    let terrain_theme = rng.randint(0, 4); // 0=plains, 1=desert_hills, 2=forest_chokepoint, 3=swamp_ridge, 4=rocky_pass
    let choke_y1 = rng.randint(4, (height as i32) - 5);
    let choke_y2 = rng.randint(4, (height as i32) - 5);
    for x in 0..width {
        for y in 0..height {
            let idx = x * height + y;
            if idx >= n_tiles {
                continue;
            }
            fmap.pos_x[idx] = x as i16;
            fmap.pos_y[idx] = y as i16;
            let mut lvl = 0i8;
            for h in 0..n_hills {
                let d2 = (x as i32 - hill_x[h]).pow(2) + (y as i32 - hill_y[h]).pow(2);
                if d2 <= hill_r[h] * hill_r[h] {
                    lvl = lvl.max(hill_h[h]);
                } else if d2 <= (hill_r[h] + 2) * (hill_r[h] + 2) && hill_h[h] > 1 {
                    lvl = lvl.max(1);
                }
            }
            fmap.levels[idx] = lvl;

            let in_mid = x >= 8 && x <= width.saturating_sub(9) && y >= 2 && y <= height.saturating_sub(3);
            let r = rng.next_f32();
            if in_mid {
                let mid_band = x >= (width / 2).saturating_sub(2) && x <= (width / 2) + 2;
                let in_gap = ((y as i32 - choke_y1).abs() <= 1) || ((y as i32 - choke_y2).abs() <= 1);
                match terrain_theme {
                    1 => {
                        if r < 0.14 { fmap.bad_terrain[idx] = 1; }
                        else if r < 0.18 { fmap.static_blocked[idx] = 1; fmap.blocks_los[idx] = 1; }
                    }
                    2 => {
                        // Forest chokepoint: dense mid-band trees leaving 2-3 tile narrow passes + hiding bushes
                        if mid_band && !in_gap && r < 0.34 {
                            fmap.static_blocked[idx] = 1;
                            fmap.blocks_los[idx] = 1;
                        } else if r < 0.09 {
                            fmap.static_blocked[idx] = 1;
                            fmap.blocks_los[idx] = 1;
                        } else if r < 0.22 {
                            fmap.hides_entity[idx] = 1;
                            fmap.bad_terrain[idx] = 1;
                        }
                    }
                    3 => {
                        // Swamp ridge: heavy mud with dry hill/ridge paths
                        if lvl == 0 && r < 0.32 { fmap.bad_terrain[idx] = 1; }
                        else if r < 0.06 { fmap.static_blocked[idx] = 1; }
                    }
                    4 => {
                        // Rocky ridge pass with narrow chokepoints
                        if mid_band && !in_gap && r < 0.26 {
                            fmap.static_blocked[idx] = 1;
                            fmap.blocks_los[idx] = 1;
                        } else if r < 0.10 {
                            fmap.bad_terrain[idx] = 1;
                        }
                    }
                    _ => {
                        if r < 0.05 { fmap.bad_terrain[idx] = 1; }
                        else if r < 0.08 { fmap.static_blocked[idx] = 1; fmap.blocks_los[idx] = 1; }
                        else if r < 0.11 { fmap.hides_entity[idx] = 1; }
                    }
                }
            }
        }
    }

    let even_dirs: [(i32, i32); 6] = [(0, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0)];
    let odd_dirs: [(i32, i32); 6] = [(0, 1), (1, 1), (1, 0), (0, -1), (-1, 0), (-1, 1)];
    for x in 0..width {
        let dirs = if x % 2 == 0 { &even_dirs } else { &odd_dirs };
        for y in 0..height {
            let idx = x * height + y;
            if idx >= n_tiles { continue; }
            for d in 0..6 {
                let nx = (x as i32) + dirs[d].0;
                let ny = (y as i32) + dirs[d].1;
                if nx >= 0 && ny >= 0 && (nx as usize) < width && (ny as usize) < height {
                    fmap.neighbors[idx][d] = ((nx as usize) * height + (ny as usize)) as i16;
                }
            }
        }
    }
    fmap.precompute_dist_mat();
    fmap
}
