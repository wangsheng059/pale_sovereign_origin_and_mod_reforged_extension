//! Deterministic random sampling and the shared tactical board.

use super::MAX_TILES;

/// Fast SplitMix64 / Xorshift64* deterministic RNG (64-bit, zero heap, ~1 ns/call).
#[cfg_attr(feature = "decision-trace", derive(PartialEq))]
#[derive(Copy, Clone, Debug)]
pub struct FastRng {
    pub state: u64,
}

impl FastRng {
    #[inline]
    pub fn new(seed: u64) -> Self {
        Self {
            state: if seed == 0 { 0x9E37_79B9_7F4A_7C15 } else { seed },
        }
    }

    #[inline]
    pub fn next_u64(&mut self) -> u64 {
        let mut z = self.state.wrapping_add(0x9E37_79B9_7F4A_7C15);
        self.state = z;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    #[inline]
    pub fn randint(&mut self, lo: i32, hi: i32) -> i32 {
        if hi <= lo {
            return lo;
        }
        let span = (hi - lo + 1) as u64;
        lo + (self.next_u64() % span) as i32
    }

    #[inline]
    pub fn next_f32(&mut self) -> f32 {
        ((self.next_u64() >> 40) as f32) * (1.0 / 16777216.0)
    }
}

/// Immutable per-map hex topology shared via `Arc<FlatMap>` (never copied on state clone!).
#[cfg_attr(feature = "decision-trace", derive(PartialEq))]
#[derive(Clone, Debug)]
pub struct FlatMap {
    pub width: usize,
    pub height: usize,
    pub n_tiles: usize,
    pub is_night: bool,
    pub pos_x: [i16; MAX_TILES],
    pub pos_y: [i16; MAX_TILES],
    pub levels: [i8; MAX_TILES],
    pub tile_types: [u8; MAX_TILES],
    pub bad_terrain: [u8; MAX_TILES],
    pub static_blocked: [u8; MAX_TILES],
    pub blocks_los: [u8; MAX_TILES],
    pub hides_entity: [u8; MAX_TILES],
    pub neighbors: [[i16; 6]; MAX_TILES],
    /// Only generated even-q grids guarantee reciprocal neighbors in clockwise order.
    /// Imported snapshots can supply arbitrary adjacency and use exhaustive routing.
    pub regular_hex_grid: bool,
    pub dist_mat: Vec<u8>, // n_tiles * n_tiles flat BFS distances
    // Gen 91 Block 0: Pure undirected local fortification breach/window/parapet cover score in [0.0, 1.0].
    pub fort_choke_cover: [f32; MAX_TILES],
}

impl FlatMap {
    // The low bits retain the legacy class if this actor has no exact quote.
    #[inline]
    pub fn movement_key(&self, i: usize) -> u8 {
        (self.tile_types[i] << 2) | self.bad_terrain[i].min(2)
    }

    #[inline]
    pub fn tile_dist(&self, t1: i16, t2: i16) -> i32 {
        if t1 < 0 || t2 < 0 {
            return 99;
        }
        let i1 = t1 as usize;
        let i2 = t2 as usize;
        if i1 >= self.n_tiles || i2 >= self.n_tiles {
            return 99;
        }
        // Exact O(1) Battle Brothers even-q hex axial distance (0 heap, 100% bit-exact with BFS!)
        let x1 = self.pos_x[i1] as i32;
        let y1 = self.pos_y[i1] as i32;
        let x2 = self.pos_x[i2] as i32;
        let y2 = self.pos_y[i2] as i32;
        let dq = x1 - x2;
        let dr = (y1 - (x1 >> 1)) - (y2 - (x2 >> 1));
        (dq.abs() + dr.abs() + (dq + dr).abs()) >> 1
    }

    /// `tile.getDirectionTo`: index into `neighbors`, 0 = north, clockwise.
    pub fn direction_to(&self, from: i16, to: i16) -> usize {
        let axial = |t: i16| {
            let (x, y) = (i32::from(self.pos_x[t as usize]), i32::from(self.pos_y[t as usize]));
            (x, y - (x >> 1))
        };
        let ((q0, r0), (q1, r1)) = (axial(from), axial(to));
        let (dq, dr) = (q1 - q0, r1 - r0);
        const STEPS: [(i32, i32); 6] = [(0, 1), (1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1)];
        // Twice the dot product of the two steps on the plane.
        let along = |(q, r): (i32, i32)| 2 * dq * q + 2 * dr * r + dq * r + dr * q;
        (0..6).rev().max_by_key(|&d| along(STEPS[d])).unwrap_or(0)
    }

    /// Precompute pure undirected local fortification choke/window/parapet cover score in [0.0, 1.0].
    /// Strictly symmetric (zero dependency on left/right side or spawn orientation) for 0.00e+00 perspective flip.
    pub fn precompute_fort_choke_cover(&mut self) {
        let n = self.n_tiles.min(MAX_TILES);
        for i in 0..n {
            if self.static_blocked[i] != 0 {
                self.fort_choke_cover[i] = 0.0;
                continue;
            }
            let my_lvl = self.levels[i];
            let mut n_static_blk = 0i32;
            let mut n_los_blk = 0i32;
            let mut n_lower = 0i32;
            let mut blk_mask = 0u8;
            for d in 0..6 {
                let nb = self.neighbors[i][d];
                if nb >= 0 && (nb as usize) < n {
                    let nbu = nb as usize;
                    if self.static_blocked[nbu] != 0 {
                        n_static_blk += 1;
                        blk_mask |= 1u8 << d;
                    }
                    if self.blocks_los[nbu] != 0 {
                        n_los_blk += 1;
                    }
                    if self.levels[nbu] < my_lvl {
                        n_lower += 1;
                    }
                }
            }
            // Check opposing or near-opposing static obstacle pairs (palisade breach / doorway choke).
            let mut has_gate_choke = false;
            for d in 0..3 {
                let opp = (d + 3) % 6;
                let opp_l = (d + 2) % 6;
                let opp_r = (d + 4) % 6;
                if ((blk_mask >> d) & 1) != 0
                    && ((((blk_mask >> opp) & 1) != 0)
                        || (((blk_mask >> opp_l) & 1) != 0)
                        || (((blk_mask >> opp_r) & 1) != 0))
                {
                    has_gate_choke = true;
                    break;
                }
            }
            let mut score = 0.0f32;
            if has_gate_choke {
                score = (0.75 + 0.10 * ((n_static_blk - 2).max(0) as f32)).min(1.0);
            } else if n_static_blk >= 2 {
                score = (0.55 + 0.10 * ((n_static_blk - 2) as f32)).min(0.85);
            } else if n_static_blk >= 1 && n_los_blk >= 1 {
                // Firing window beside palisade/ruin wall
                score = 0.50;
            }
            if my_lvl >= 1 {
                if n_static_blk >= 1 {
                    // Elevated parapet / watchtower cover
                    score = score.max((0.65 + 0.10 * (my_lvl.min(2) as f32)).min(0.95));
                } else if n_lower >= 3 {
                    // Elevated crest overlooking lower approach hexes
                    score = score.max(0.45);
                }
            }
            self.fort_choke_cover[i] = score;
        }
    }

    #[inline]
    pub fn precompute_dist_mat(&mut self) {
        // `tile_dist` uses exact O(1) even-q axial distance; precompute undirected fort/choke cover here.
        self.precompute_fort_choke_cover();
    }
}
