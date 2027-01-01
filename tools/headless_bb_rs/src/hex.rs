//! Zero-allocation hex grid geometry: ZoC, Surrounded, LoS raycast, and stack-allocated Dijkstra reachability.

use crate::state::{
    FlatActor, FlatBattleState, FlatMap, EFF_SHIELDWALL, FL2_HAS_DAGGER_WEP, FL2_HAS_FIREARM,
    FL2_HAS_FLAIL_WEP, FL2_HAS_HAMMER_WEP, FL2_HAS_MACE_WEP, FL2_HAS_SPEAR_WEP, FL2_HAS_SWORD_WEP,
    FL_HAS_CLEAVER_WEP, FL_HAS_POLEARM_WEP, MAX_TILES, PERK2_LONG_REACH,
    PERK2_PHALANX, PERK_SHIELD_SERGEANT, SDMG_PIERCING, Talent,
};

/// Direct targeting from a prospective origin. Enemy tracking is global on
/// open ground, but the native skill still checks visibility before firing.
#[inline]
pub fn can_aim(b: &FlatBattleState, uid: usize, from: i16, to: i16) -> bool {
    if from < 0 || to < 0 || from as usize >= b.map.n_tiles || to as usize >= b.map.n_tiles {
        return false;
    }
    let a = &b.actors[uid];
    let target = b.occ_actor[to as usize];
    if target >= 0 && !b.can_pinpoint(uid, from, target as usize) {
        return false;
    }
    let native = !b.is_mirror && (b.has_own_ai(uid) || a.enemy_reply);
    if native {
        let dz = i32::from(b.map.levels[from as usize]) - i32::from(b.map.levels[to as usize]);
        if b.map.tile_dist(from, to) > a.effective_vision() + dz.max(0) {
            return false;
        }
    }
    a.is_airborne() || (target >= 0 && b.actors[target as usize].is_airborne()) || ray_clear(&b.map, from, to, native)
}

/// Layer-aware Line-of-Sight check: returns `true` whenever either endpoint is airborne (§2.1 / §2.8).
#[inline]
pub fn has_los_actors(b: &FlatBattleState, atk_uid: usize, atk_tile: i16, tgt_uid: usize, tgt_tile: i16) -> bool {
    b.actors[atk_uid].is_airborne()
        || b.actors[tgt_uid].is_airborne()
        || has_los(&b.map, atk_tile, tgt_tile)
}

/// Exact Battle Brothers odd-q cube-coordinate hex Line-of-Sight check (symmetric, with 3D cliff overhang slope occlusion).
#[inline]
pub fn has_los(map: &FlatMap, t1: i16, t2: i16) -> bool {
    ray_clear(map, t1, t2, false)
}

#[inline]
fn ray_clear(map: &FlatMap, t1: i16, t2: i16, native_shot: bool) -> bool {
    if t1 < 0 || t2 < 0 {
        return false;
    }
    if t1 == t2 {
        return true;
    }
    let d = map.tile_dist(t1, t2);
    if d <= 1 {
        return true;
    }
    // Canonicalize endpoint order so tie-break rounding is strictly symmetric: has_los(a, b) == has_los(b, a).
    let (ta, tb) = if t1 <= t2 { (t1, t2) } else { (t2, t1) };
    let x0 = map.pos_x[ta as usize] as i32;
    let y0 = map.pos_y[ta as usize] as i32;
    let x1 = map.pos_x[tb as usize] as i32;
    let y1 = map.pos_y[tb as usize] as i32;
    let q0 = x0 as f32;
    let r0 = (y0 - ((x0 - (x0 & 1)) / 2)) as f32;
    let s0 = -q0 - r0;
    let q1 = x1 as f32;
    let r1 = (y1 - ((x1 - (x1 & 1)) / 2)) as f32;
    let s1 = -q1 - r1;
    let l0 = map.levels[ta as usize];
    let l1 = map.levels[tb as usize];
    let max_end_lvl = l0.max(l1);
    let w = map.width as i32;
    let h = map.height as i32;

    for step in 1..d {
        let t = (step as f32) / (d as f32);
        let qf = q0 + (q1 - q0) * t + 1e-6;
        let rf = r0 + (r1 - r0) * t + 1e-6;
        let sf = s0 + (s1 - s0) * t - 2e-6;
        let mut rq = qf.round();
        let mut rr = rf.round();
        let rs = sf.round();
        let dq = (rq - qf).abs();
        let dr = (rr - rf).abs();
        let ds = (rs - sf).abs();
        if dq > dr && dq > ds {
            rq = -rr - rs;
        } else if dr > ds {
            rr = -rq - rs;
        }
        let ix = rq as i32;
        let iy = (rr as i32) + ((ix - (ix & 1)) / 2);
        if ix >= 0 && iy >= 0 && ix < w && iy < h {
            let idx = find_tile_approx(map, ix as i16, iy as i16, ta, tb);
            if idx >= 0 && idx != ta && idx != tb {
                let iu = idx as usize;
                let ml = map.levels[iu];
                // Native bows and crossbows clear a one-level bare ridge
                // between equal-height endpoints (sight: ringBow1/2).
                if native_shot && l0 == l1 && ml as i16 == l0 as i16 + 1 && map.blocks_los[iu] == 0 {
                    continue;
                }
                if ml > max_end_lvl || (map.blocks_los[iu] != 0 && ml >= max_end_lvl) {
                    return false;
                }
                // 3D cliff overhang slope occlusion (e.g. (7,13,L1)->(12,14,L3) past (8,14,L2)).
                let ray_eye = (l0 as f32) + 0.5 + ((l1 as f32) - (l0 as f32)) * t;
                let obs_top = (ml as f32) + if map.blocks_los[iu] != 0 { 1.0 } else { 0.0 };
                if obs_top > ray_eye + 1e-4 {
                    return false;
                }
            }
        }
    }
    true
}

#[inline]
fn find_tile_approx(map: &FlatMap, x: i16, y: i16, t1: i16, t2: i16) -> i16 {
    // Fast direct index for row-major / column-major BB maps; fallback neighbor check
    let cand1 = (x as usize) * map.height + (y as usize);
    if cand1 < map.n_tiles && map.pos_x[cand1] == x && map.pos_y[cand1] == y {
        return cand1 as i16;
    }
    let cand2 = (y as usize) * map.width + (x as usize);
    if cand2 < map.n_tiles && map.pos_x[cand2] == x && map.pos_y[cand2] == y {
        return cand2 as i16;
    }
    let _ = (t1, t2);
    -1
}

/// Count hostile ground Zone-of-Control enemies adjacent to `tile` (elevation diff <= 1).
/// Airborne units do not write ground ZoC (§2.1 / §2.9.5 ①).
#[inline]
pub fn zoc_count_at(b: &FlatBattleState, tile: i16, side: u8) -> i32 {
    zoc_count_at_layer(b, tile, side, false)
}

/// Count hostile Zone-of-Control enemies on `airborne` layer adjacent to `tile`
/// (ground requires `|Δlevel| <= 1`; air-to-air ignores tile elevation diff per §2.1.2).
#[inline]
pub fn zoc_count_at_layer(b: &FlatBattleState, tile: i16, side: u8, airborne: bool) -> i32 {
    if tile < 0 || (tile as usize) >= b.map.n_tiles {
        return 0;
    }
    let tu = tile as usize;
    let t_lvl = b.map.levels[tu];
    let mut cnt = 0i32;
    for d in 0..6 {
        let nb = b.map.neighbors[tu][d];
        if nb < 0 {
            continue;
        }
        let nu = nb as usize;
        if !airborne && (b.map.levels[nu] - t_lvl).abs() > 1 {
            continue;
        }
        let oid = b.occ_actor[nu];
        if oid >= 0 {
            let oa = &b.actors[oid as usize];
            if oa.side != side && oa.has_zoc_on_layer(airborne) {
                cnt += 1;
            }
        }
    }
    cnt
}

#[inline]
pub fn actor_zoc_count_at(b: &FlatBattleState, uid: usize, tile: i16) -> i32 {
    let a = &b.actors[uid];
    zoc_count_at_layer(b, tile, a.side, a.is_airborne())
}

/// Whether `uid` leaves `tile` without being struck: immune to zones of control, out of sight, or `perk.rf_ghostlike` with at
/// least as many allies as enemies around. `occ` tells who stands where.
fn slips_from(b: &FlatBattleState, uid: usize, tile: usize, occ: impl Fn(usize) -> i16) -> bool {
    let a = &b.actors[uid];
    if a.ignores_zoc() || a.talents.drive.hidden[1] {
        return true;
    }
    if !a.talents.has(Talent::Ghostlike) {
        return false;
    }
    let around = b.map.neighbors[tile].iter().filter(|&&t| t >= 0).map(|&t| occ(t as usize)).filter(|&o| o >= 0 && o as usize != uid);
    around.map(|o| if b.actors[o as usize].side == a.side { 1 } else { -1 }).sum::<i32>() >= 0
}

pub fn slips_away(b: &FlatBattleState, uid: usize, tile: i16) -> bool {
    tile >= 0 && slips_from(b, uid, tile as usize, |t| b.occ_actor[t])
}

/// Count adjacent allied units in active Shieldwall (for `+5 MDef/RDef` Shieldwall adjacency bonus).
#[inline]
pub fn adj_shieldwall_allies(b: &FlatBattleState, uid: usize) -> i32 {
    let a = &b.actors[uid];
    if a.tile < 0 {
        return 0;
    }
    let tu = a.tile as usize;
    let mut cnt = 0i32;
    for d in 0..6 {
        let nb = b.map.neighbors[tu][d];
        if nb < 0 {
            continue;
        }
        let oid = b.occ_actor[nb as usize];
        if oid >= 0 && (oid as usize) != uid {
            let oa = &b.actors[oid as usize];
            if oa.alive() && oa.side == a.side && a.same_layer(oa) && (oa.effects & EFF_SHIELDWALL) != 0 && oa.has_shield() {
                cnt += 1;
            }
        }
    }
    cnt
}

/// Check Reforged `perk_rf_phalanx.nut:121-155` actor validity:
/// 1H with non-buckler shield (`sh_mdef >= 15`), OR 2H melee whose weapon has a piercing attack.
#[inline]
fn is_phalanx_valid(oa: &FlatActor) -> bool {
    if !oa.alive() || oa.is_ranged() {
        return false;
    }
    if !oa.is_2h() {
        return oa.has_shield() && oa.sh_mdef >= 15;
    }
    oa.pri_is_pierce != 0
        || (oa.flags2 & FL2_HAS_SPEAR_WEP) != 0
        || (0..usize::from(oa.n_skill_slots)).any(|i| oa.is_main_attack(i) && oa.slot_dmg_meta[i] & SDMG_PIERCING != 0)
}

/// Count adjacent Phalanx-eligible allies (1-hex range, same side, valid shield or piercing 2H melee).
#[inline]
pub fn adj_phalanx_allies(b: &FlatBattleState, uid: usize) -> i32 {
    let a = &b.actors[uid];
    if a.tile < 0 || (a.perks2 & PERK2_PHALANX) == 0 || !is_phalanx_valid(a) {
        return 0;
    }
    let tu = a.tile as usize;
    let mut cnt = 0i32;
    for d in 0..6 {
        let nb = b.map.neighbors[tu][d];
        if nb < 0 { continue; }
        let oid = b.occ_actor[nb as usize];
        if oid >= 0 && (oid as usize) != uid {
            let oa = &b.actors[oid as usize];
            if oa.side == a.side && a.same_layer(oa) && is_phalanx_valid(oa) {
                cnt += 1;
            }
        }
    }
    cnt
}

/// Check if another same-faction ally with `perk.rf_shield_sergeant` is within 2 tiles (Reforged `shieldwall.nut:22`).
#[inline]
pub fn has_shield_sergeant_2tile(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if a.tile < 0 { return false; }
    for i in 0..b.n_actors {
        if i == uid { continue; }
        let o = &b.actors[i];
        if o.alive() && o.side == a.side && o.faction == a.faction && (o.perks & PERK_SHIELD_SERGEANT) != 0 && b.map.tile_dist(a.tile, o.tile) <= 2 {
            return true;
        }
    }
    false
}

/// Count hostile units surrounding `tgt_uid` (1-hex ZoC + Reforged `perk.rf_long_reach` 2-hex ZoC, minus `perk.rf_phalanx` StartSurroundCountAt).
#[inline]
pub fn surrounded_count(b: &FlatBattleState, tgt_uid: usize) -> i32 {
    let t = &b.actors[tgt_uid];
    if t.tile < 0 {
        return 0;
    }
    let tu = t.tile as usize;
    let t_lvl = b.map.levels[tu];
    let t_air = t.is_airborne();
    let mut cnt = 0i32;
    for d in 0..6 {
        let nb = b.map.neighbors[tu][d];
        if nb < 0 || (!t_air && (b.map.levels[nb as usize] - t_lvl).abs() > 1) {
            continue;
        }
        let oid = b.occ_actor[nb as usize];
        if oid >= 0 {
            let oa = &b.actors[oid as usize];
            if oa.side != t.side && oa.is_airborne() == t_air && oa.surrounds() {
                cnt += 1;
            }
        }
    }
    // Reforged `perk.rf_long_reach`: 2-tile hostile polearm melee with ZoC and LoS counts toward surround (ground-only / same-layer, §2.8)
    for i in 0..b.n_actors {
        let oa = &b.actors[i];
        if oa.alive() && oa.side != t.side && oa.is_airborne() == t_air && (oa.perks2 & PERK2_LONG_REACH) != 0 && oa.has_zoc() && oa.pri_max_r >= 2 && oa.tile >= 0 {
            let any_wep_t = (oa.flags & (FL_HAS_POLEARM_WEP | FL_HAS_CLEAVER_WEP)) != 0
                || (oa.flags2 & (FL2_HAS_MACE_WEP | FL2_HAS_HAMMER_WEP | FL2_HAS_SWORD_WEP | FL2_HAS_SPEAR_WEP | FL2_HAS_FLAIL_WEP | FL2_HAS_FIREARM | FL2_HAS_DAGGER_WEP)) != 0;
            let valid_lr_wep = if any_wep_t {
                (oa.flags & FL_HAS_POLEARM_WEP) != 0
            } else {
                !oa.is_ranged()
            };
            if valid_lr_wep && b.map.tile_dist(t.tile, oa.tile) == 2 && (t_air || ((b.map.levels[oa.tile as usize] - t_lvl).abs() <= 1 && has_los(&b.map, oa.tile, t.tile))) {
                cnt += 1;
            }
        }
    }
    let phx_ignore = adj_phalanx_allies(b, tgt_uid);
    (cnt - phx_ignore).max(0)
}

/// Stack-allocated reachability result (zero heap allocations!).
pub struct ReachGrid {
    pub best_ap: [i16; MAX_TILES],
    pub best_fat: [i16; MAX_TILES],
    pub best_steps: [i8; MAX_TILES],
    pub reachable: [i16; 128],
    pub n_reach: usize,
}

// For player Pathfinders the live navigator (FatigueCostFactor=1) prefers
// a level detour to a shorter climb. Compare routes before checking whether
// the chosen route can be completed, never combine AP and fatigue from two paths.
#[inline]
fn prefer_route(weighted: bool, ap: i16, fat: i16, old_ap: i16, old_fat: i16) -> bool {
    if weighted {
        (ap + fat, ap) < (old_ap + old_fat, old_ap)
    } else {
        (ap, fat) < (old_ap, old_fat)
    }
}

impl ReachGrid {
    fn drop_partial_paths(&mut self, max_ap: i16, avail_fat: i16) {
        let mut kept = 0;
        for i in 0..self.n_reach {
            let t = self.reachable[i] as usize;
            if self.best_ap[t] > max_ap || self.best_fat[t] > avail_fat {
                self.best_ap[t] = 999;
                self.best_fat[t] = 999;
                self.best_steps[t] = 0;
            } else {
                self.reachable[kept] = t as i16;
                kept += 1;
            }
        }
        self.n_reach = kept;
    }
}

// One queue per worker, shared by the movement and distance searches. It
// contains no costs or board state. Each traversal starts with an empty queue.
// The closure ends before the chosen move can trigger another actor's action.
pub(crate) fn with_path_queue<T>(search: impl FnOnce(&mut Vec<u16>) -> T) -> T {
    thread_local! {
        static QUEUE: std::cell::RefCell<Vec<u16>> = std::cell::RefCell::new(Vec::with_capacity(MAX_TILES));
    }
    QUEUE.with_borrow_mut(|queue| {
        queue.clear();
        search(queue)
    })
}

/// BFS/Dijkstra reachability with reusable worker storage: allows crossing one allied ground tile at a time
/// (matching live Battle Brothers `tactical_navigator`), while never allowing stopping on occupied tiles
/// and stopping on entering hostile ZoC on a free tile; respects elevation, Pathfinder & `level_fat_cost`.
pub fn compute_reachable(b: &FlatBattleState, uid: usize, max_ap: i16) -> ReachGrid {
    with_path_queue(|queue| reachable_with_queue(b, uid, max_ap, queue))
}

fn reachable_with_queue(b: &FlatBattleState, uid: usize, max_ap: i16, q: &mut Vec<u16>) -> ReachGrid {
    let mut out = ReachGrid {
        best_ap: [999; MAX_TILES],
        best_fat: [999; MAX_TILES],
        best_steps: [0; MAX_TILES],
        reachable: [-1; 128],
        n_reach: 0,
    };
    let a = &b.actors[uid];
    if a.tile < 0 || max_ap < 1 || a.is_rooted() || a.is_rider_stunned_aloft() {
        return out;
    }
    let a_air = a.is_airborne();
    let avail_fat = a.move_fatigue_left();
    let start = a.tile as usize;
    let climb = if a_air { 3 } else { a.climb() };
    // Step cost depends only on the actor, terrain key and whether the step changes height.
    // Keep the full key in each slot so collisions only cause recomputation.
    let mut costs = [(u16::MAX, 0i16, 0i16); 32];
    // Only mammoths have a destination-dependent modifier in front_step_cost.
    // Other actors share a full cost per terrain and elevation-change key.
    let local_snow = if a.mount.riding {
        a.mount.family == crate::state::MountFamily::Mammoth
    } else {
        a.front.has(crate::state::frontier::MAMMOTH)
    };
    let weighted = !a_air && a.side == 0 && a.uses_fatigue() && a.perks & crate::state::PERK_PATHFINDER != 0;
    out.best_ap[start] = 0;
    out.best_fat[start] = 0;

    // Record visited occupied-ally / fly-through tiles so we reset their `best_ap`/`best_fat` back to `999`
    // before returning, preserving the invariant that `best_ap[t] < 999` iff `t` is empty & reachable.
    let mut pass_ally_tiles = [0u16; 128];
    let mut n_pass_ally = 0usize;

    // Air routes touch many destinations, all on the same layer, and
    // ignore level differences for control. Build the immutable threat
    // mask once, preserving the directed neighbor test on irregular maps.
    let mut sky = [0u64; MAX_TILES.div_ceil(64)];
    let use_mask = a_air && b.map.regular_hex_grid && max_ap >= 4;
    if use_mask {
        for (i,e) in b.actors[..b.n_actors].iter().enumerate() {
            if e.side == a.side || e.tile < 0 || !e.has_zoc_on_layer(true)
                || b.occ_actor[e.tile as usize] != i as i16 { continue; }
            for &t in &b.map.neighbors[e.tile as usize] {
                if t >= 0 { sky[t as usize / 64] |= 1u64 << (t % 64); }
            }
        }
    }
    let controlled = |u: usize| if use_mask {
        sky[u / 64] & (1u64 << (u % 64)) != 0
    } else {
        zoc_count_at_layer(b, u as i16, a.side, a_air) > 0
    };
    // Small queue (512 entries accommodates re-relaxations through allied pass-through tiles).
    const { assert!(MAX_TILES <= u16::MAX as usize) };
    let mut qh = 0usize;
    q.push(start as u16);
    while qh < q.len() {
        let u = q[qh] as usize;
        qh += 1;
        let u_ap = out.best_ap[u];
        // Every step costs at least one AP. Weighted paths must still relax
        // previously reached tiles beyond this frontier (see drop_partial_paths).
        if !weighted && u_ap >= max_ap {
            continue;
        }
        let u_fat = out.best_fat[u];
        let u_st = out.best_steps[u];
        // Light flyers pay the reduced price up front, including on their last AP.
        let air_ap = if a_air { a.fly_cost(u_st + 1).0 } else { 0 };
        if a_air && (air_ap > max_ap || u_fat + 3 > avail_fat) {
            continue;
        }
        // A pinned ally is transit only. The native navigator checks ZoC when we actually stop on a tile.
        if u != start && (a_air || b.occ_actor[u] < 0)
            && controlled(u) && !slips_from(b, uid, u, |t| b.occ_actor[t]) {
            continue;
        }
        let u_lvl = b.map.levels[u];
        for d in 0..6 {
            let nb = b.map.neighbors[u][d];
            if nb < 0 {
                continue;
            }
            let nu = nb as usize;
            let is_pass_only = if a_air {
                // FIFO + uniform air costs: the first accepted route is already optimal.
                // Failed height checks do not mark a tile, so a different approach can succeed.
                if out.best_ap[nu] != 999 { continue; }
                use crate::combat::flight::{air_access, AirAccess};
                match air_access(b, uid, nb) {
                    AirAccess::Blocked => continue,
                    AirAccess::Transit => true,
                    AirAccess::Hover => false,
                }
            } else {
                if !weighted && out.best_ap[nu] <= u_ap { continue; }
                if b.map.static_blocked[nu] != 0 { continue; }
                let occ_id = b.occ_actor[nu];
                if occ_id >= 0 {
                    let oa = &b.actors[occ_id as usize];
                    // Standard navigation permits one friendly crossing on either layer (g63paths).
                    if !oa.alive() || oa.side != a.side { continue; }
                }
                occ_id >= 0
            };
            let dl = b.map.levels[nu] - u_lvl;
            if dl.abs() > climb {
                continue;
            }
            let (step_ap, step_fat) = if a_air {
                (air_ap - u_ap, 3)
            } else {
                let terrain = b.map.movement_key(nu);
                let key = (u16::from(terrain) << 1) | u16::from(dl != 0);
                let entry = &mut costs[key as usize & 31];
                if entry.0 != key {
                    let base = a.step_ap_fat(terrain, dl);
                    let (ap, fat) = if local_snow { base } else { b.front_step_cost(a, a.tile, nb, base) };
                    *entry = (key, ap, fat);
                }
                // The navigator quotes one movement command from the actor's
                // current properties. Mud crossed en route is not a new order.
                // Terrain and snow still use the destination of each edge.
                if local_snow { b.front_step_cost(a, a.tile, nb, (entry.1, entry.2)) } else { (entry.1, entry.2) }
            };
            let nap = u_ap + step_ap;
            let nfat = u_fat + step_fat;
            // A later, less tiring route can invalidate a previously reached
            // destination. Only revisit known cells beyond the budget frontier.
            if (nap > max_ap || nfat > avail_fat) && !(weighted && out.best_ap[nu] != 999) {
                continue;
            }
            if !a_air {
                // Live BB tactical_navigator forbids stepping directly from one occupied allied tile onto another.
                if is_pass_only && u != start && b.occ_actor[u] >= 0 {
                    continue;
                }
            } else if is_pass_only && controlled(nu) {
                continue;
            }
            if prefer_route(weighted, nap, nfat, out.best_ap[nu], out.best_fat[nu]) {
                let first_visit = out.best_ap[nu] == 999;
                out.best_ap[nu] = nap;
                out.best_fat[nu] = nfat;
                out.best_steps[nu] = u_st + 1;
                if is_pass_only {
                    if first_visit && n_pass_ally < pass_ally_tiles.len() {
                        pass_ally_tiles[n_pass_ally] = nu as u16;
                        n_pass_ally += 1;
                    }
                } else if first_visit && out.n_reach < 128 {
                    out.reachable[out.n_reach] = nu as i16;
                    out.n_reach += 1;
                }
                if q.len() < 512 {
                    q.push(nu as u16);
                }
            }
        }
    }
    if weighted { out.drop_partial_paths(max_ap, avail_fat); }
    for i in 0..n_pass_ally {
        let t = pass_ally_tiles[i] as usize;
        out.best_ap[t] = 999;
        out.best_fat[t] = 999;
        out.best_steps[t] = 0;
    }
    out
}

/// Strictly-public `PublicBoardView` mirror of `compute_reachable` (zero FoW leak, bit-identical to `compute_reachable(&pub_s, ...)`).
pub fn compute_reachable_view(view: &crate::state::PublicBoardView<'_>, uid: usize, max_ap: i16) -> ReachGrid {
    // The path search reads occupancy, terrain and actor state, never the
    // corpse list or team focus. Only an actual mask requires the view path.
    if view.stripped_enemy_mask == 0 && uid < view.raw.n_actors && view.is_alive_public(uid) {
        return compute_reachable(view.raw, uid, max_ap);
    }
    let mut out = ReachGrid {
        best_ap: [999; MAX_TILES],
        best_fat: [999; MAX_TILES],
        best_steps: [0; MAX_TILES],
        reachable: [-1; 128],
        n_reach: 0,
    };
    let b = view.raw;
    if uid >= b.n_actors || !view.is_alive_public(uid) {
        return out;
    }
    let a = &b.actors[uid];
    if a.tile < 0 || max_ap < 1 || a.is_rooted() || a.is_rider_stunned_aloft() {
        return out;
    }
    let a_air = a.is_airborne();
    let avail_fat = a.move_fatigue_left();
    let start = a.tile as usize;
    let weighted = !a_air && a.side == 0 && a.uses_fatigue() && a.perks & crate::state::PERK_PATHFINDER != 0;
    out.best_ap[start] = 0;
    out.best_fat[start] = 0;

    let mut pass_ally_tiles = [0usize; 128];
    let mut n_pass_ally = 0usize;
    let mut q = [0usize; 512];
    let mut qh = 0usize;
    let mut qt = 0usize;
    q[qt] = start;
    qt += 1;

    while qh < qt {
        let u = q[qh];
        qh += 1;
        let u_ap = out.best_ap[u];
        let u_fat = out.best_fat[u];
        let u_st = out.best_steps[u];
        if u != start && (a_air || view.occ_actor_at(u) < 0)
            && view.zoc_count_at_layer(u as i16, a.side, a_air) > 0 && !slips_from(b, uid, u, |t| view.occ_actor_at(t)) {
            continue;
        }
        let u_lvl = b.map.levels[u];
        for d in 0..6 {
            let nb = b.map.neighbors[u][d];
            if nb < 0 {
                continue;
            }
            let nu = nb as usize;
            let occ_id = view.occ_actor_at(nu);
            if a_air {
                if matches!(crate::combat::terrain_type(b, nb), Some(0)) {
                    continue;
                }
                if occ_id >= 0 && (occ_id as usize) != uid {
                    let ou = occ_id as usize;
                    if view.is_alive_public(ou) && b.actors[ou].is_airborne() && b.actors[ou].side != a.side {
                        continue;
                    }
                }
            } else if b.map.static_blocked[nu] != 0 {
                continue;
            }
            let is_ally_pass = if a_air {
                occ_id >= 0
                    || b.map.static_blocked[nu] != 0
                    || matches!(crate::combat::terrain_type(b, nb), Some(0 | 9))
            } else if occ_id >= 0 {
                let ou = occ_id as usize;
                if view.is_alive_public(ou) && b.actors[ou].side == a.side {
                    true
                } else {
                    continue
                }
            } else {
                false
            };
            let dl = b.map.levels[nu] - u_lvl;
            let max_climb = if a_air { 3 } else { a.climb() };
            if dl.abs() > max_climb {
                continue;
            }
            let (step_ap, step_fat) = if a_air {
                (a.fly_cost(u_st + 1).0 - u_ap, 3)
            } else {
                b.step_price(a,a.tile,nb,dl)
            };
            let nap = u_ap + step_ap;
            let nfat = u_fat + step_fat;
            // A later, less tiring route can invalidate a previously reached
            // destination. Only revisit known cells beyond the budget frontier.
            if (nap > max_ap || nfat > avail_fat) && !(weighted && out.best_ap[nu] != 999) {
                continue;
            }
            if !a_air {
                // Live BB tactical_navigator forbids stepping directly from one occupied allied tile onto another.
                if is_ally_pass && u != start && view.occ_actor_at(u) >= 0 {
                    continue;
                }
            } else if is_ally_pass && view.zoc_count_at_layer(nu as i16, a.side, true) > 0 {
                continue;
            }
            if prefer_route(weighted, nap, nfat, out.best_ap[nu], out.best_fat[nu]) {
                let first_visit = out.best_ap[nu] == 999;
                out.best_ap[nu] = nap;
                out.best_fat[nu] = nfat;
                out.best_steps[nu] = u_st + 1;
                if is_ally_pass {
                    if first_visit && n_pass_ally < pass_ally_tiles.len() {
                        pass_ally_tiles[n_pass_ally] = nu;
                        n_pass_ally += 1;
                    }
                } else if first_visit && out.n_reach < 128 {
                    out.reachable[out.n_reach] = nu as i16;
                    out.n_reach += 1;
                }
                if qt < 512 {
                    q[qt] = nu;
                    qt += 1;
                }
            }
        }
    }
    if weighted { out.drop_partial_paths(max_ap, avail_fat); }
    for i in 0..n_pass_ally {
        let t = pass_ally_tiles[i];
        out.best_ap[t] = 999;
        out.best_fat[t] = 999;
        out.best_steps[t] = 0;
    }
    out
}
