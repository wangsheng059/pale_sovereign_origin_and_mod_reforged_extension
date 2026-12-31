//! Zero-Copy Read-Only Public Observation View (`PublicBoardView<'a>`, Gen 88.5 Item 1).
//!
//! Replaces redundant ~55 KiB `FlatBattleState::clone_public_belief(0, false)` copies on feature
//! encoding, leaf evaluation, internal PUCT prior, and candidate-generation paths with stack-resident
//! visibility bitmasks (`~192 bytes` total, zero heap allocation).
//!
//! Strictly bit-for-bit equivalent to `FlatBattleState::clone_public_belief(0, false)`:
//!   - Fog-hidden Side-1 actors are masked via `stripped_enemy_mask` (`occ_actor_at` returns `-1`,
//!     `is_alive_public` / `is_actor_visible` return `false`, `active_uid` masks hidden actors).
//!   - Fog-hidden corpses are masked via a full 1024-bit `vis_corpse_bits` bitmap (zero truncation
//!     across `0..MAX_TILES`).
//!   - Public Lone Wolf adjacency, ZoC counts, turn-queue presence, and public focus-fire targets
//!     are computed strictly over publicly visible actors without mutating or cloning `raw`.

use std::borrow::Cow;

use super::battle::FlatBattleState;
use super::flags::*;
use super::{MAX_ACTORS, MAX_TILES};

/// Stack-resident zero-copy read-only public view over `&'a FlatBattleState`.
pub struct PublicBoardView<'a> {
    pub raw: &'a FlatBattleState,
    /// Bit `i` is 1 iff actor `i` is a Side-1 actor stripped by Fog of War (`clone_public_belief` lines 831-841).
    pub stripped_enemy_mask: u64,
    /// Bit `i` is 1 iff actor `i` is alive and NOT stripped by Fog of War.
    pub alive_vis_mask: u64,
    /// Bit `i` is 1 iff actor `i` is alive, NOT `FL_NON_COMBATANT`, has `tile >= 0`, and is NOT stripped.
    pub actor_vis_mask: u64,
    /// Full 1024-bit bitmap of publicly visible corpses (covers all `0..MAX_TILES`, zero truncation).
    pub vis_corpse_bits: [u64; 16],
    /// Number of visible corpses (`0` allows instant O(1) skip of corpse scans).
    pub n_vis_corpses: u16,
    /// True iff at least one living combat Side-1 actor is hidden outside Side-0 vision (exact `had_hidden`).
    pub had_hidden_combat_enemy: bool,
    /// Number of visible combat Side-1 actors (exact `n_vis_e`).
    pub n_vis_enemies: u16,
    /// True iff zero hidden enemies, zero hidden corpses, and `raw.active_uid == self.active_uid`.
    pub all_public: bool,
    /// True iff at least one visible alive actor exists in `raw.turn_queue[tq_head..tq_tail]`.
    pub has_visible_tq: bool,
    /// Public active actor UID (`-1` if dead, non-combatant, or fog-hidden).
    pub active_uid: i16,
    /// Public focus-fire blackboard computed strictly from visible actors (`focus_targets[0..2]`).
    pub focus_targets: [[i16; 2]; 2],
}

impl<'a> PublicBoardView<'a> {
    /// Construct a full zero-copy public view (including public focus-fire blackboard).
    pub fn from_state(raw: &'a FlatBattleState) -> Self {
        Self::build(raw, true)
    }

    /// Construct a lightweight zero-copy public view skipping focus-fire blackboard computation
    /// (for callers like `is_atomic_puct_trigger_rs` that never inspect `focus_targets`).
    pub fn from_state_no_focus(raw: &'a FlatBattleState) -> Self {
        Self::build(raw, false)
    }

    fn build(raw: &'a FlatBattleState, compute_focus: bool) -> Self {
        let n_act = raw.n_actors.min(MAX_ACTORS);
        let n_tiles = raw.map.n_tiles.min(MAX_TILES);

        // 1. Collect Side-0 living observers once on the stack for O(n_obs) visibility checks.
        let mut s0_obs = [(0i16, 0i8, 0i32, false); MAX_ACTORS];
        let mut n_obs = 0usize;
        for ai in 0..n_act {
            let a = &raw.actors[ai];
            if a.alive() && a.side == 0 && a.tile >= 0 {
                let tu = a.tile as usize;
                s0_obs[n_obs] = (a.tile, raw.map.levels[tu], a.effective_vision(), a.is_airborne());
                n_obs += 1;
            }
        }

        // 2. Exact mirror of `clone_public_belief` lines 799-842 actor visibility & stripping.
        let mut stripped_enemy_mask = 0u64;
        let mut alive_vis_mask = 0u64;
        let mut actor_vis_mask = 0u64;
        let mut had_hidden_combat_enemy = false;
        let mut n_vis_enemies = 0u16;

        for i in 0..n_act {
            let e = &raw.actors[i];
            let bit = 1u64 << i;
            if !e.alive() {
                continue;
            }
            if e.side == 0 {
                alive_vis_mask |= bit;
                if !e.non_combatant() && e.tile >= 0 {
                    actor_vis_mask |= bit;
                }
                continue;
            }
            // Side != 0 living actor
            if e.tile < 0 {
                // Swallowed / off-board actor: not stripped by line 832 (`e.tile >= 0`)
                alive_vis_mask |= bit;
                continue;
            }
            let is_non_comb = e.non_combatant();
            let seen = if is_non_comb {
                false
            } else if (e.flags2 & FL2_PUBLIC_VIS_ROUND) != 0 {
                true
            } else if e.enemy_reply && e.enemy_contact == super::EnemyContact::Undetected && raw.concealed(i) {
                false
            } else {
                let et = e.tile;
                let e_lvl = raw.map.levels[et as usize];
                let e_air = e.is_airborne();
                let e_hides = !e_air && raw.map.hides_entity[et as usize] != 0;
                let mut found = false;
                for oi in 0..n_obs {
                    let (at, alvl, aev, a_air) = s0_obs[oi];
                    let d = raw.map.tile_dist(at, et);
                    let lvl_b = (alvl - e_lvl).max(0) as i32;
                    let los_ok = a_air || e_air || crate::hex::has_los(&raw.map, at, et);
                    if d <= aev + lvl_b && los_ok {
                        if !e_hides || d <= 1 {
                            found = true;
                            break;
                        }
                    }
                }
                found
            };
            if seen {
                alive_vis_mask |= bit;
                actor_vis_mask |= bit;
                n_vis_enemies += 1;
            } else {
                stripped_enemy_mask |= bit;
                if !is_non_comb {
                    had_hidden_combat_enemy = true;
                }
            }
        }

        // 3. Exact mirror of `clone_public_belief` lines 844-868 corpse visibility bitmap.
        let mut vis_corpse_bits = [0u64; 16];
        let mut n_vis_corpses = 0u16;
        let mut had_hidden_corpse = false;
        for t in 0..n_tiles {
            if raw.corpse_tile[t] == 0 {
                continue;
            }
            let t_lvl = raw.map.levels[t];
            let ti = t as i16;
            let mut tile_vis = false;
            for oi in 0..n_obs {
                let (at, alvl, aev, a_air) = s0_obs[oi];
                let d = raw.map.tile_dist(at, ti);
                let lvl_b = (alvl - t_lvl).max(0) as i32;
                if d <= aev + lvl_b && (a_air || crate::hex::has_los(&raw.map, at, ti)) {
                    tile_vis = true;
                    break;
                }
            }
            if tile_vis {
                vis_corpse_bits[t >> 6] |= 1u64 << (t & 63);
                n_vis_corpses += 1;
            } else {
                had_hidden_corpse = true;
            }
        }

        // 4. Exact mirror of `clone_public_belief` lines 870-888 turn queue & active_uid masking.
        let mut has_visible_tq = false;
        for qi in raw.tq_head..raw.tq_tail {
            let u = raw.turn_queue[qi] as usize;
            if u < n_act && ((alive_vis_mask >> u) & 1) != 0 {
                has_visible_tq = true;
                break;
            }
        }
        let active_uid = if raw.active_uid >= 0 {
            let au = raw.active_uid as usize;
            if au < n_act
                && ((alive_vis_mask >> au) & 1) != 0
                && !raw.actors[au].non_combatant()
            {
                raw.active_uid
            } else {
                -1
            }
        } else {
            -1
        };

        let all_public = stripped_enemy_mask == 0
            && !had_hidden_corpse
            && raw.active_uid == active_uid;

        let mut view = Self {
            raw,
            stripped_enemy_mask,
            alive_vis_mask,
            actor_vis_mask,
            vis_corpse_bits,
            n_vis_corpses,
            had_hidden_combat_enemy,
            n_vis_enemies,
            all_public,
            has_visible_tq,
            active_uid,
            focus_targets: raw.focus_targets,
        };
        if compute_focus {
            view.focus_targets = view.compute_public_focus_blackboard();
        }
        view
    }

    /// True iff `clone_public_belief(bs, true)` would stochastically sample fog rear-guard beliefs.
    #[inline]
    pub fn needs_fog_belief_sampling(&self) -> bool {
        self.had_hidden_combat_enemy && self.raw.round <= 4 && self.n_vis_enemies > 0
    }

    #[inline]
    pub fn is_alive_public(&self, uid: usize) -> bool {
        uid < MAX_ACTORS && ((self.alive_vis_mask >> uid) & 1) != 0
    }

    #[inline]
    pub fn is_actor_visible(&self, uid: usize) -> bool {
        uid < MAX_ACTORS && ((self.actor_vis_mask >> uid) & 1) != 0
    }

    #[inline]
    pub fn is_stripped_enemy(&self, uid: usize) -> bool {
        uid < MAX_ACTORS && ((self.stripped_enemy_mask >> uid) & 1) != 0
    }

    /// Exact mirror of `pub_s.occ_actor[tile]`: returns `-1` if the occupant is a fog-hidden enemy.
    #[inline]
    pub fn occ_actor_at(&self, tile: usize) -> i16 {
        let u = self.raw.occ_actor[tile];
        if u >= 0 && self.is_stripped_enemy(u as usize) {
            -1
        } else {
            u
        }
    }

    /// Exact mirror of `pub_s.corpse_tile[tile]`: returns `0` if outside Side-0 public vision.
    #[inline]
    pub fn corpse_tile_at(&self, tile: usize) -> u8 {
        if tile < MAX_TILES && ((self.vis_corpse_bits[tile >> 6] >> (tile & 63)) & 1) != 0 {
            self.raw.corpse_tile[tile]
        } else {
            0
        }
    }

    /// Iterate over every publicly visible corpse tile index in ascending order (skips empty 64-tile words).
    #[inline]
    pub fn for_each_visible_corpse<F: FnMut(usize)>(&self, mut f: F) {
        if self.n_vis_corpses == 0 {
            return;
        }
        for (wi, &word) in self.vis_corpse_bits.iter().enumerate() {
            let mut w = word;
            while w != 0 {
                let tz = w.trailing_zeros() as usize;
                f((wi << 6) + tz);
                w &= w - 1;
            }
        }
    }

    /// Exact mirror of `hex::zoc_count_at(&pub_s, tile, side)` without cloning `FlatBattleState`.
    #[inline]
    pub fn zoc_count_at(&self, tile: i16, side: u8) -> i32 {
        self.zoc_count_at_layer(tile, side, false)
    }

    #[inline]
    pub fn zoc_count_at_layer(&self, tile: i16, side: u8, airborne: bool) -> i32 {
        if tile < 0 || (tile as usize) >= self.raw.map.n_tiles {
            return 0;
        }
        let tu = tile as usize;
        let t_lvl = self.raw.map.levels[tu];
        let mut cnt = 0i32;
        for d in 0..6 {
            let nb = self.raw.map.neighbors[tu][d];
            if nb < 0 {
                continue;
            }
            let nu = nb as usize;
            if !airborne && (self.raw.map.levels[nu] - t_lvl).abs() > 1 {
                continue;
            }
            let oid = self.occ_actor_at(nu);
            if oid >= 0 {
                let oa = &self.raw.actors[oid as usize];
                if oa.side != side && oa.has_zoc_on_layer(airborne) {
                    cnt += 1;
                }
            }
        }
        cnt
    }

    /// Exact mirror of `pub_s.actor_lone_wolf_stat_mult(uid)` filtering out fog-hidden same-side allies.
    #[inline]
    pub fn actor_lone_wolf_stat_mult(&self, uid: usize) -> f32 {
        let a = &self.raw.actors[uid];
        if (a.perks & PERK_LONE_WOLF) == 0 || !self.is_alive_public(uid) || a.tile < 0 {
            return 1.0;
        }
        let root_baked = (a.pos_buff_state & POS_LW_ROOT_BAKED) != 0;
        let mut d2_cnt = 0u8;
        let mut now_act = true;
        for j in 0..self.raw.n_actors {
            if j == uid || !self.is_alive_public(j) {
                continue;
            }
            let al = &self.raw.actors[j];
            if al.tile < 0 || al.side != a.side || al.faction != a.faction || !a.same_layer(al) {
                continue;
            }
            match self.raw.map.tile_dist(a.tile, al.tile) {
                1 => {
                    now_act = false;
                    break;
                }
                2 => {
                    d2_cnt += 1;
                    if d2_cnt > 1 {
                        now_act = false;
                        break;
                    }
                }
                _ => {}
            }
        }
        match (root_baked, now_act) {
            (false, true) => 1.15,
            (true, false) => 1.0 / 1.15,
            _ => 1.0,
        }
    }

    #[inline]
    pub fn is_side_focus_target(&self, atk_side: u8, foe_uid: usize) -> bool {
        let ft = self.focus_targets[(atk_side.min(1)) as usize];
        let fu = foe_uid as i16;
        ft[0] == fu || ft[1] == fu
    }

    /// Exact mirror of `policy::focus::compute_public_focus_targets_for_side` strictly over visible actors.
    fn compute_focus_targets_for_side(&self, atk_side: u8) -> [i16; 2] {
        let tgt_side = 1 - atk_side.min(1);
        let mut scored = [(0.0f32, 0usize); MAX_ACTORS];
        let mut n_sc = 0usize;
        for i in 0..self.raw.n_actors {
            if !self.is_actor_visible(i) {
                continue;
            }
            let e = &self.raw.actors[i];
            if e.is_immobile_mortar() || e.side != tgt_side || e.morale == MORALE_FLEEING {
                continue;
            }
            let mut near_atk = 0i32;
            let mut min_d = 20i32;
            for j in 0..self.raw.n_actors {
                if !self.is_actor_visible(j) {
                    continue;
                }
                let al = &self.raw.actors[j];
                if al.side == atk_side {
                    let d = self.raw.map.tile_dist(al.tile, e.tile);
                    if d < min_d {
                        min_d = d;
                    }
                    if !al.is_chief() && d <= 3 {
                        near_atk += 1;
                    }
                }
            }
            let threat = crate::policy::enemy_threat_score(e);
            let miss_hp = (1.0 - e.hp_pct().clamp(0.0, 1.0)) * 75.0;
            let ba_frac = if e.body_arm_max > 0 { (e.body_arm as f32) / (e.body_arm_max as f32) } else { 1.0 };
            let ha_frac = if e.head_arm_max > 0 { (e.head_arm as f32) / (e.head_arm_max as f32) } else { 1.0 };
            let cracked = (1.0 - ba_frac.clamp(0.0, 1.0)) * 38.0 + (1.0 - ha_frac.clamp(0.0, 1.0)) * 18.0;
            let shaken = if !e.is_undead() && (e.morale == MORALE_WAVERING || e.morale == MORALE_BREAKING) {
                26.0
            } else {
                0.0
            };
            let prox = (near_atk.min(4) as f32) * 14.0 - (min_d.min(12) as f32) * 3.5;
            scored[n_sc] = (threat + miss_hp + cracked + shaken + prox, i);
            n_sc += 1;
        }
        let pos_key = |u: usize| -> (i16, i16) {
            let t = self.raw.actors[u].tile;
            if t >= 0 && (t as usize) < self.raw.map.n_tiles {
                (self.raw.map.pos_x[t as usize], self.raw.map.pos_y[t as usize])
            } else {
                (i16::MAX, i16::MAX)
            }
        };
        let sc_slice = &mut scored[..n_sc];
        sc_slice.sort_by(|x, y| {
            y.0.partial_cmp(&x.0)
                .unwrap_or(std::cmp::Ordering::Equal)
                .then_with(|| pos_key(x.1).cmp(&pos_key(y.1)))
                .then(x.1.cmp(&y.1))
        });
        let t0 = sc_slice.first().map(|x| x.1 as i16).unwrap_or(-1);
        let t1 = sc_slice.get(1).map(|x| x.1 as i16).unwrap_or(-1);
        [t0, t1]
    }

    fn compute_public_focus_blackboard(&self) -> [[i16; 2]; 2] {
        let mut ft0 = self.compute_focus_targets_for_side(0);
        if !self.raw.is_mirror && self.raw.squad_focus_uid >= 0 {
            let sf = self.raw.squad_focus_uid as usize;
            if sf < self.raw.n_actors
                && self.is_alive_public(sf)
                && !self.raw.actors[sf].non_combatant()
                && self.raw.actors[sf].side == 1
                && self.raw.actors[sf].morale != MORALE_FLEEING
            {
                let sfi = sf as i16;
                if ft0[0] != sfi {
                    ft0[1] = ft0[0];
                    ft0[0] = sfi;
                }
            }
        }
        [ft0, self.compute_focus_targets_for_side(1)]
    }

    /// Borrow `raw` zero-copy when zero fog-hidden entities/corpses exist (combat/hit-chance path,
    /// which never depends on `focus_targets` or `turn_queue`), otherwise fall back to `clone_public_belief`.
    #[inline]
    pub fn as_public_state_for_combat(&self) -> Cow<'a, FlatBattleState> {
        if self.all_public {
            Cow::Borrowed(self.raw)
        } else {
            Cow::Owned(self.raw.clone_public_belief(0, false))
        }
    }

    /// Borrow `raw` zero-copy when zero fog-hidden entities/corpses exist AND `focus_targets` match,
    /// otherwise materialize a masked public copy (candidate-generation / Scheme A write path).
    #[inline]
    pub fn as_public_state_for_cands(&self) -> Cow<'a, FlatBattleState> {
        if self.all_public && self.raw.focus_targets == self.focus_targets {
            Cow::Borrowed(self.raw)
        } else {
            Cow::Owned(self.raw.clone_public_belief(0, false))
        }
    }
}
