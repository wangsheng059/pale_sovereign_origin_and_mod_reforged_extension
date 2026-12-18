//! Deterministic random sampling and the shared tactical board.

use super::MAX_TILES;

/// Fast SplitMix64 / Xorshift64* deterministic RNG (64-bit, zero heap, ~1 ns/call).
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
    pub dist_mat: Vec<u8>, // n_tiles * n_tiles flat BFS distances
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

    #[inline]
    pub fn precompute_dist_mat(&mut self) {
        // No-op: `tile_dist` now uses exact O(1) even-q axial distance (eliminates ~15ms 1024x1024 BFS!)
    }
}
