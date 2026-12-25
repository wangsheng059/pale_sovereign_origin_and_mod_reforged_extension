use super::model::*;
use crate::combat::*;
use crate::hex::{has_los, zoc_count_at};
use crate::policy::*;
use crate::state::*;

#[inline]
fn push_ebc_dedup_cap(buf: &mut [EnemyBcCand; MAX_EBC_CANDS], n: &mut usize, cap: usize, c: EnemyBcCand) {
    if *n >= cap {
        return;
    }
    for i in 0..*n {
        if buf[i].act_type == c.act_type
            && buf[i].sub_op == c.sub_op
            && buf[i].dest_tile == c.dest_tile
            && buf[i].target_uid == c.target_uid
            && buf[i].aux_tile == c.aux_tile
        {
            return;
        }
    }
    buf[*n] = c;
    *n += 1;
}

/// Generate up to `MAX_EBC_CANDS = 24` legal, diverse tactical actions for enemy `uid` (EBC5 macro space, zero heap!).
pub fn generate_enemy_bc_cands(b: &FlatBattleState, uid: usize) -> ([EnemyBcCand; MAX_EBC_CANDS], usize) {
    generate_enemy_bc_cands_mode(b, uid, 1)
}

/// Generate up to `MAX_EBC_CANDS = 24` legal microstep candidates for Gen 91 `EBC6` (zero heap!).
pub fn generate_enemy_bc_cands_v6(b: &FlatBattleState, uid: usize) -> ([EnemyBcCand; MAX_EBC_CANDS], usize) {
    generate_enemy_bc_cands_mode(b, uid, 2)
}

/// Generate legal enemy candidates (`cap = 24` with EBC5 turn macros when `enable_v5_macros`, or legacy `cap = 16` for EBC1/2/3).
pub fn generate_enemy_bc_cands_ext(
    b: &FlatBattleState,
    uid: usize,
    enable_v5_macros: bool,
) -> ([EnemyBcCand; MAX_EBC_CANDS], usize) {
    generate_enemy_bc_cands_mode(b, uid, if enable_v5_macros { 1 } else { 0 })
}

/// Unified zero-heap enemy candidate generator (`mode`: 0=legacy EBC1..3, 1=EBC5 macros, 2=EBC6 microsteps).
pub fn generate_enemy_bc_cands_mode(
    b: &FlatBattleState,
    uid: usize,
    mode: u8,
) -> ([EnemyBcCand; MAX_EBC_CANDS], usize) {
    let enable_v5_macros = mode >= 1;
    let is_v6 = mode >= 2;
    // Reserve 1 slot for guaranteed Wait/Pass fallback in v6 mode so it is never evicted at cap=24.
    let cap = if is_v6 { MAX_EBC_CANDS - 1 } else if enable_v5_macros { MAX_EBC_CANDS } else { 16 };
    let push_ebc_dedup = |buf: &mut [EnemyBcCand; MAX_EBC_CANDS], n: &mut usize, c: EnemyBcCand| {
        push_ebc_dedup_cap(buf, n, cap, c);
    };
    let mut out = [EnemyBcCand::default(); MAX_EBC_CANDS];
    let mut n = 0usize;
    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].tile < 0 || b.actors[uid].is_stunned() {
        return (out, 0);
    }
    let a = &b.actors[uid];
    let side = a.side;
    let my_zoc = zoc_count_at(b, a.tile, side);

    let mut foes = [0usize; MAX_ACTORS];
    let mut nf = 0usize;
    let mut min_ed = 99i32;
    let mut nearest_foe: usize = 0;
    for i in 0..b.n_actors {
        let o = &b.actors[i];
        if o.alive() && !o.non_combatant() && o.side != side && o.tile >= 0 {
            foes[nf] = i;
            nf += 1;
            let d = b.map.tile_dist(a.tile, o.tile);
            if d < min_ed {
                min_ed = d;
                nearest_foe = i;
            }
        }
    }
    if nf == 0 {
        return (out, 0);
    }

    // 1. Break Free if netted/webbed/rooted
    if a.is_rooted() && a.ap >= 4 && (!a.uses_fatigue() || a.fat + 15 <= a.fat_max) {
        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
            act_type: EACT_RECOVER_OR_BREAK,
            sub_op: ESUB_BREAK_FREE,
            dest_tile: a.tile,
            target_uid: -1,
            ap_cost: 4,
            fat_cost: 15,
            aux_tile: -1,
        });
    }

    // 2. Reload crossbow / handgonne when unloaded & safe
    if (((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0)
        && (a.flags & FL_IS_LOADED) == 0
        && (a.skills & SK_RELOAD) != 0)
        && my_zoc == 0
    {
        let is_fa = (a.flags2 & FL2_HAS_FIREARM) != 0;
        let (rl_ap, rl_fat) = a.slot_ap_fat(
            if is_fa { SSID_RELOAD_HANDGONNE } else { SSID_RELOAD },
            if is_fa { 6 } else { 4 },
            15,
        );
        if a.ap >= rl_ap && (!a.uses_fatigue() || a.fat + rl_fat <= a.fat_max) {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_HANDGONNE_MORTAR,
                sub_op: ESUB_RELOAD,
                dest_tile: a.tile,
                target_uid: -1,
                ap_cost: rl_ap as i8,
                fat_cost: rl_fat as i8,
                aux_tile: -1,
            });
        }
    }

    // 3. Family-specific high-value special actions (Fire Handgonne, Mortar, Necro Raise/Possess,
    //    Ghost Scream, Ancient Priest Horror/Miasma, Officer Rally, Orc Warcry/Charge/LineBreaker,
    //    Nomad ThrowDirt/Net, Unhold Fling/Sweep, Goblin Shaman Root/Insects, SplitShield, Stun)
    // 3a. Handgonne Fire
    let (hg_ap, hg_fat) = a.slot_ap_fat(SSID_FIRE_HANDGONNE, 3, 4);
    if (a.skills & SK_FIRE_HANDGONNE) != 0 && (a.flags & FL_IS_LOADED) != 0 && my_zoc == 0
        && a.ap >= hg_ap && (!a.uses_fatigue() || a.fat + hg_fat <= a.fat_max)
    {
        let has_ta = (a.effects & EFF_TAKE_AIM) != 0;
        let mut best_aim = -1i16;
        let mut best_hits = 0i32;
        for d in 0..6 {
            let mid = b.map.neighbors[a.tile as usize][d];
            if mid < 0 { continue; }
            for &aim in &[b.map.neighbors[mid as usize][d], b.map.neighbors[mid as usize][(d + 1) % 6]] {
                if aim < 0 || b.map.tile_dist(a.tile, aim) != 2 { continue; }
                let (cone, nc) = handgonne_cone_tiles(&b.map, a.tile, aim, has_ta);
                let mut f_hits = 0i32;
                let mut a_hits = 0i32;
                for &ct in &cone[..nc] {
                    let occ = b.occ_actor[ct as usize];
                    if occ >= 0 && b.actors[occ as usize].alive() {
                        if b.actors[occ as usize].side == side { a_hits += 1; } else { f_hits += 1; }
                    }
                }
                if a_hits == 0 && f_hits > best_hits {
                    best_hits = f_hits;
                    best_aim = aim;
                }
            }
        }
        if best_aim >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_HANDGONNE_MORTAR,
                sub_op: ESUB_FIRE_HANDGONNE,
                dest_tile: a.tile,
                target_uid: -1,
                ap_cost: hg_ap as i8,
                fat_cost: hg_fat as i8,
                aux_tile: best_aim,
            });
        }
    }

    // 3a-2. Southern Mortar Fire (delayed 1-turn impact) & Engineer Adjacent Mortar Reload
    if (a.skills & SK_FIRE_MORTAR) != 0 && a.mortar_loaded != 0 && a.mortar_target_tile < 0 && my_zoc == 0 && a.ap >= 5 {
        let (mt_ap, mt_fat) = a.slot_ap_fat(SSID_FIRE_MORTAR, 5, 0);
        if a.ap >= mt_ap {
            let mut best_mt: i16 = -1;
            let mut best_mc = 0i32;
            for &fi in &foes[..nf] {
                let ft = b.actors[fi].tile;
                let d = b.map.tile_dist(a.tile, ft);
                if (3..=16).contains(&d) {
                    let mut c = 0i32;
                    for &fj in &foes[..nf] {
                        if b.map.tile_dist(ft, b.actors[fj].tile) <= 1 { c += 1; }
                    }
                    if c > best_mc { best_mc = c; best_mt = ft; }
                }
            }
            if best_mt >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_HANDGONNE_MORTAR,
                    sub_op: ESUB_FIRE_MORTAR,
                    dest_tile: a.tile,
                    target_uid: -1,
                    ap_cost: mt_ap as i8,
                    fat_cost: mt_fat as i8,
                    aux_tile: best_mt,
                });
            }
        }
    }
    if (a.skills & SK_LOAD_MORTAR) != 0 && my_zoc == 0 && a.ap >= 4 {
        let (lm_ap, lm_fat) = a.slot_ap_fat(SSID_LOAD_MORTAR, 4, 15);
        if a.ap >= lm_ap && (!a.uses_fatigue() || a.fat + lm_fat <= a.fat_max) {
            for i in 0..b.n_actors {
                let al = &b.actors[i];
                if i != uid && al.alive() && al.side == side && (al.skills & SK_FIRE_MORTAR) != 0
                    && al.mortar_loaded == 0 && b.map.tile_dist(a.tile, al.tile) == 1
                {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_HANDGONNE_MORTAR,
                        sub_op: ESUB_LOAD_MORTAR,
                        dest_tile: a.tile,
                        target_uid: i as i16,
                        ap_cost: lm_ap as i8,
                        fat_cost: lm_fat as i8,
                        aux_tile: al.tile,
                    });
                    break;
                }
            }
        }
    }

    // 3b. Necro Raise Undead & Possess Undead
    if (a.skills & SK_RAISE_UNDEAD) != 0 {
        let (ra_ap, ra_fat) = a.slot_ap_fat(SSID_RAISE_UNDEAD, 3, 10);
        let (_, ra_rng) = a.slot_range(SSID_RAISE_UNDEAD, 1, 9);
        if a.ap >= ra_ap && (!a.uses_fatigue() || a.fat + ra_fat <= a.fat_max) && b.n_actors < MAX_ACTORS {
            let mut best_ct = -1i16;
            let mut best_d = 99i32;
            for t in 0..b.map.n_tiles {
                if (b.corpse_tile[t] & CORPSE_PRESENT) != 0
                    && (b.corpse_tile[t] & CORPSE_GUARD) == 0
                    && (b.corpse_raise_info(t).0 & CORPSE_RFLAG_UNRAISABLE) == 0
                    && b.occ_actor[t] < 0
                    && b.map.tile_dist(a.tile, t as i16) <= ra_rng.max(9)
                {
                    let mut df = 99i32;
                    for &fi in &foes[..nf] { df = df.min(b.map.tile_dist(t as i16, b.actors[fi].tile)); }
                    if df < best_d { best_d = df; best_ct = t as i16; }
                }
            }
            if best_ct >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_NECRO_SUMMON,
                    sub_op: ESUB_RAISE_UNDEAD,
                    dest_tile: a.tile,
                    target_uid: -1,
                    ap_cost: ra_ap as i8,
                    fat_cost: ra_fat as i8,
                    aux_tile: best_ct,
                });
            }
        }
    }
    if (a.skills & SK_POSSESS) != 0 {
        let (po_ap, po_fat) = a.slot_ap_fat(SSID_POSSESS_UNDEAD, 3, 10);
        if a.ap >= po_ap && (!a.uses_fatigue() || a.fat + po_fat <= a.fat_max) {
            let mut best_z: i16 = -1;
            let mut best_sc = -1e9f32;
            for i in 0..b.n_actors {
                let z = &b.actors[i];
                if i != uid && z.alive() && z.side == side && (z.flags & FL_IS_ZOMBIE) != 0 && (z.effects & EFF_POSSESSED) == 0 {
                    let mut df = 99i32;
                    for &fi in &foes[..nf] { df = df.min(b.map.tile_dist(z.tile, b.actors[fi].tile)); }
                    let sc = (z.dmg_max as f32) + (z.hp as f32) * 0.2 - (df as f32) * 12.0;
                    if sc > best_sc { best_sc = sc; best_z = i as i16; }
                }
            }
            if best_z >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_NECRO_SUMMON,
                    sub_op: ESUB_POSSESS,
                    dest_tile: a.tile,
                    target_uid: best_z,
                    ap_cost: po_ap as i8,
                    fat_cost: po_fat as i8,
                    aux_tile: -1,
                });
            }
        }
    }

    // 3c. Ghost Horrific Scream / Ancient Priest Horror & Miasma / Officer Rally / Orc Warcry
    if ((a.flags2 & FL2_HAS_HORRIFIC_SCREAM) != 0 || a.has_skill_slot(SSID_HORRIFIC_SCREAM))
        && (a.flags2 & FL2_PALE_GHOST) == 0
    {
        let (sc_ap, sc_fat) = a.slot_ap_fat(SSID_HORRIFIC_SCREAM, 6, 0);
        let (sc_rmin, sc_rmax) = a.slot_range(SSID_HORRIFIC_SCREAM, 1, 4);
        if a.ap >= sc_ap {
            let mut best_ti: i16 = -1;
            let mut best_sc = -1e9f32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, fe.tile);
                if !fe.is_undead() && fe.morale != MORALE_IGNORE && fe.morale != MORALE_FLEEING && d >= sc_rmin && d <= sc_rmax {
                    let sc = (70.0 - fe.effective_bravery()) + (4 - fe.morale as i32) as f32 * 10.0 - d as f32 * 2.0;
                    if sc > best_sc { best_sc = sc; best_ti = fi as i16; }
                }
            }
            if best_ti >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_MORALE_CASTER,
                    sub_op: ESUB_HORRIFIC_SCREAM,
                    dest_tile: a.tile,
                    target_uid: best_ti,
                    ap_cost: sc_ap as i8,
                    fat_cost: sc_fat as i8,
                    aux_tile: -1,
                });
            }
        }
    }
    if a.has_skill_slot(SSID_HORROR) && a.ap >= 6 {
        let mut best_t = -1i16;
        let mut best_c = 0i32;
        for &fi in &foes[..nf] {
            let fe = &b.actors[fi];
            if fe.is_undead() || b.map.tile_dist(a.tile, fe.tile) > 8 { continue; }
            let mut c = 0;
            for &fj in &foes[..nf] {
                if !b.actors[fj].is_undead() && b.map.tile_dist(fe.tile, b.actors[fj].tile) <= 1 { c += 1; }
            }
            if c > best_c { best_c = c; best_t = fe.tile; }
        }
        if best_t >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_MORALE_CASTER, sub_op: ESUB_HORROR, dest_tile: a.tile, target_uid: -1, ap_cost: 6, fat_cost: 0, aux_tile: best_t,
            });
        }
    }
    if a.has_skill_slot(SSID_MIASMA) && a.ap >= 6 {
        let mut best_t = -1i16;
        let mut best_c = 0i32;
        for &fi in &foes[..nf] {
            let fe = &b.actors[fi];
            if fe.is_undead() || b.map.tile_dist(a.tile, fe.tile) > 8 { continue; }
            let mut c = 0;
            for &fj in &foes[..nf] {
                if !b.actors[fj].is_undead() && b.map.tile_dist(fe.tile, b.actors[fj].tile) <= 1 { c += 1; }
            }
            if c > best_c { best_c = c; best_t = fe.tile; }
        }
        if best_t >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_NECRO_SUMMON, sub_op: ESUB_MIASMA, dest_tile: a.tile, target_uid: -1, ap_cost: 6, fat_cost: 0, aux_tile: best_t,
            });
        }
    }
    if (a.skills & SK_RALLY) != 0 {
        let (ral_ap, ral_fat) = a.slot_ap_fat(SSID_RALLY, 5, 25);
        if a.ap >= ral_ap && (!a.uses_fatigue() || a.fat + ral_fat <= a.fat_max) {
            let mut n_low = 0i32;
            for i in 0..b.n_actors {
                let al = &b.actors[i];
                if i != uid && al.alive() && al.side == side && !al.is_undead() && al.morale < MORALE_STEADY && b.map.tile_dist(a.tile, al.tile) <= 4 {
                    n_low += 1;
                }
            }
            if n_low >= 1 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_MORALE_CASTER, sub_op: ESUB_RALLY, dest_tile: a.tile, target_uid: -1, ap_cost: ral_ap as i8, fat_cost: ral_fat as i8, aux_tile: -1,
                });
            }
        }
    }
    let scripted = |ssid: u8| crate::policy::is_scripted(b, a, ssid);
    if (a.flags2 & FL2_HAS_WARCRY) != 0 && !scripted(SSID_WARCRY) && (a.effects & EFF_WARCRY_USED) == 0 && my_zoc == 0 && b.round <= 3 {
        let (wc_ap, wc_fat) = a.slot_ap_fat(SSID_WARCRY, 6, 30);
        if a.ap >= wc_ap && (!a.uses_fatigue() || a.fat + wc_fat <= a.fat_max) {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_MORALE_CASTER, sub_op: ESUB_WARCRY, dest_tile: a.tile, target_uid: -1, ap_cost: wc_ap as i8, fat_cost: wc_fat as i8, aux_tile: -1,
            });
        }
    }

    // 3d. Orc Charge & Line Breaker
    if !a.is_rooted() && (a.flags2 & FL2_HAS_CHARGE) != 0 && my_zoc == 0 {
        let (chg_ap, chg_fat) = a.slot_ap_fat(SSID_CHARGE, 4, 25);
        let (_, chg_rmax) = a.slot_range(SSID_CHARGE, 1, 2);
        let cmax = if enable_v5_macros { chg_rmax.clamp(2, 5) } else { chg_rmax.clamp(2, 3) };
        if a.ap >= chg_ap && (!a.uses_fatigue() || a.fat + chg_fat <= a.fat_max) {
            let max_chg_cands = if is_v6 { 2usize } else { 1usize };
            let mut chg_emitted = 0usize;
            'chg: for &fi in &foes[..nf] {
                let ft = b.actors[fi].tile;
                let df = b.map.tile_dist(a.tile, ft);
                if (2..=(cmax + 1)).contains(&df) {
                    for d in 0..6 {
                        let nb = b.map.neighbors[ft as usize][d];
                        if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                            let dn = b.map.tile_dist(a.tile, nb);
                            if (1..=cmax).contains(&dn) && ((a.flags & FL_BEAST) != 0 || crate::policy::can_charge_to(b, uid, nb))
                                && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                                && (b.map.levels[nb as usize] - b.map.levels[ft as usize]).abs() <= 1
                            {
                                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                                    act_type: EACT_CHARGE_OR_LB, sub_op: ESUB_CHARGE, dest_tile: nb, target_uid: fi as i16,
                                    ap_cost: chg_ap as i8, fat_cost: chg_fat as i8, aux_tile: -1,
                                });
                                chg_emitted += 1;
                                if chg_emitted >= max_chg_cands {
                                    break 'chg;
                                }
                                break;
                            }
                        }
                    }
                }
            }
        }
    }
    if !a.is_rooted() && (a.flags2 & FL2_HAS_LINE_BREAKER) != 0 && my_zoc >= 1 && !scripted(SSID_LINE_BREAKER) {
        let (lb_ap, lb_fat) = a.slot_ap_fat(SSID_LINE_BREAKER, 4, 30);
        if a.ap >= lb_ap && (!a.uses_fatigue() || a.fat + lb_fat <= a.fat_max) {
            'lb: for d in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][d];
                if nb < 0 || b.occ_actor[nb as usize] < 0 { continue; }
                let bu = b.occ_actor[nb as usize] as usize;
                let blk = &b.actors[bu];
                if !blk.alive() || blk.side == side || (blk.flags & FL_IMM_KB) != 0 || blk.is_rooted() || (blk.effects & EFF_INDOMITABLE) != 0 {
                    continue;
                }
                for pdir in 0..6 {
                    let pnb = b.map.neighbors[nb as usize][pdir];
                    if pnb >= 0 && b.occ_actor[pnb as usize] < 0 && b.map.static_blocked[pnb as usize] == 0
                        && b.map.tile_dist(a.tile, pnb) > b.map.tile_dist(a.tile, nb)
                        && (b.map.levels[pnb as usize] - b.map.levels[nb as usize]).abs() <= 1
                    {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_CHARGE_OR_LB, sub_op: ESUB_LINE_BREAKER, dest_tile: nb, target_uid: bu as i16,
                            ap_cost: lb_ap as i8, fat_cost: lb_fat as i8, aux_tile: pnb,
                        });
                        break 'lb;
                    }
                }
            }
        }
    }

    // 3e. Nomad Throw Dirt / Throw Net / Unhold Fling / Split Shield / Goblin Shaman Root / AoE Sweep
    let (td_ap, td_fat) = a.slot_ap_fat(SSID_THROW_DIRT, 3, 5);
    if ((a.skills & SK_THROW_DIRT) != 0 || ((a.skills & SK_POCKET_SAND) != 0 && a.pocket_sand_uses > 0))
        && my_zoc >= 1 && a.ap >= td_ap && (!a.uses_fatigue() || a.fat + td_fat <= a.fat_max)
    {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_stunned() && (e.effects & EFF_DISTRACTED) == 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_THROW_DIRT, dest_tile: a.tile, target_uid: fi as i16,
                    ap_cost: td_ap as i8, fat_cost: td_fat as i8, aux_tile: -1,
                });
                break;
            }
        }
    }
    if (a.skills & SK_FLING_BACK) != 0 && my_zoc >= 1 && !a.is_rooted() && a.ap >= 4 {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) == 1 && (e.flags & FL_IMM_KB) == 0 && !e.is_rooted() && (e.effects & EFF_INDOMITABLE) == 0 {
                let fd = find_fling_dest(b, a.tile, e.tile);
                if fd >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_FLING_BACK, dest_tile: e.tile, target_uid: fi as i16,
                        ap_cost: 4, fat_cost: 20, aux_tile: fd,
                    });
                    break;
                }
            }
        }
    }
    if (a.skills & SK_SHAMAN_ROOT) != 0 && !scripted(SSID_SHAMAN_ROOT) && my_zoc == 0 && a.ap >= 6 {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0 && b.map.tile_dist(a.tile, e.tile) <= 6 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_SHAMAN_ROOT, dest_tile: a.tile, target_uid: fi as i16,
                    ap_cost: 6, fat_cost: 15, aux_tile: -1,
                });
                break;
            }
        }
    }
    // 3f. Gen 86 v2 Missing High-Threat Enemy Skills: Throw Net, Shaman Insects, Spider Web, AoE Sweep, Stun
    if ((a.skills & SK_THROW_NET) != 0 || (a.flags2 & FL2_HAS_OFFHAND_NET) != 0) && a.ap >= 4 {
        let (tn_ap, tn_fat) = a.slot_ap_fat(SSID_THROW_NET, 5, 25);
        let net_range = { let (min, max) = a.slot_range(SSID_THROW_NET, 1, 2); min..=max };
        if a.ap >= tn_ap && (!a.uses_fatigue() || a.fat + tn_fat <= a.fat_max) {
            let mut best_nt: i16 = -1;
            let mut best_ns = -1e9f32;
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if net_range.contains(&d) && !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0 && e.base_reach < 9 && e.hp > 15 {
                    let sc = (if e.is_2h() || e.is_chief() { 40.0 } else { 15.0 }) + (e.mdef as f32) - (d as f32) * 5.0;
                    if sc > best_ns { best_ns = sc; best_nt = fi as i16; }
                }
            }
            if best_nt >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_THROW_NET, dest_tile: a.tile, target_uid: best_nt,
                    ap_cost: tn_ap as i8, fat_cost: tn_fat as i8, aux_tile: -1,
                });
            }
        }
    }
    if (a.skills & SK_INSECTS) != 0 && !scripted(SSID_INSECTS) && my_zoc == 0 && a.ap >= 6 {
        let (ins_ap, ins_fat) = a.slot_ap_fat(SSID_INSECTS, 6, 15);
        if a.ap >= ins_ap && (!a.uses_fatigue() || a.fat + ins_fat <= a.fat_max) {
            let mut best_it: i16 = -1;
            let mut best_is = -1e9f32;
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (2..=7).contains(&d) && e.insects_turns == 0 && (e.effects & EFF_INSECTS) == 0 {
                    let sc = (e.msk.max(e.rsk) as f32) + (if e.is_ranged() || e.is_2h() { 25.0 } else { 0.0 });
                    if sc > best_is { best_is = sc; best_it = fi as i16; }
                }
            }
            if best_it >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_INSECTS, dest_tile: a.tile, target_uid: best_it,
                    ap_cost: ins_ap as i8, fat_cost: ins_fat as i8, aux_tile: -1,
                });
            }
        }
    }
    if (a.skills & SK_WEB) != 0 && my_zoc >= 1 && a.ap >= 4 {
        let (wb_ap, wb_fat) = a.slot_ap_fat(SSID_WEB, 4, 15);
        if a.ap >= wb_ap && (!a.uses_fatigue() || a.fat + wb_fat <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_CC_DEBUFF, sub_op: ESUB_WEB, dest_tile: a.tile, target_uid: fi as i16,
                        ap_cost: wb_ap as i8, fat_cost: wb_fat as i8, aux_tile: -1,
                    });
                    break;
                }
            }
        }
    }
    // A script has already looked at the tiles each area attack of a live unit would strike.
    let swept = (a.flags2 & FL2_LIVE_SKILLS) != 0 && !b.is_mirror && a.primary_attack_slot_idx().is_some();
    if (a.skills & (SK_AOE_SWEEP | SK_AOE_SPLIT | SK_AOE_THRESH_REAP)) != 0 && !swept && my_zoc >= 1 && a.ap >= 4 {
        let (swp_ap, swp_fat) = if a.has_skill_slot(SSID_AOE_THRESH) {
            a.slot_ap_fat(SSID_AOE_THRESH, if a.is_2h() { 6 } else { 4 }, 25)
        } else if a.has_skill_slot(SSID_AOE_REAP) {
            a.slot_ap_fat(SSID_AOE_REAP, 6, 25)
        } else {
            a.slot_ap_fat(SSID_AOE_SWEEP, if a.is_2h() { 6 } else { 4 }, 25)
        };
        if a.ap >= swp_ap && (!a.uses_fatigue() || a.fat + swp_fat <= a.fat_max) {
            let mut adj_foes = 0i32;
            let mut first_foe: i16 = -1;
            let mut adj_allies_near = 0i32;
            for dir in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if b.actors[ou].alive() {
                        if b.actors[ou].side != side && (b.map.levels[a.tile as usize] - b.map.levels[nb as usize]).abs() <= 1 {
                            adj_foes += 1;
                            if first_foe < 0 { first_foe = ou as i16; }
                        } else if b.actors[ou].side == side {
                            adj_allies_near += 1;
                        }
                    }
                }
            }
            let min_swp_foes = if enable_v5_macros && (a.flags & FL_BEAST) != 0 && a.has_skill_slot(SSID_AOE_SWEEP) {
                1
            } else {
                2
            };
            if adj_foes >= min_swp_foes && (adj_allies_near == 0 || (a.flags & FL_BEAST) != 0) && first_foe >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_AOE_SWEEP, dest_tile: a.tile, target_uid: first_foe,
                    ap_cost: swp_ap as i8, fat_cost: swp_fat as i8, aux_tile: -1,
                });
            }
        }
    }
    if (a.skills & SK_AOE_SPLIT) != 0 && !swept && a.disarm_turns == 0 && my_zoc >= 1 && a.ap >= 6 {
        let (sp_ap, sp_fat) = a.slot_ap_fat(SSID_AOE_SPLIT, 6, 30);
        if a.ap >= sp_ap && (!a.uses_fatigue() || a.fat + sp_fat <= a.fat_max) {
            let mut best_aim = -1i16;
            let mut best_hits = 0i32;
            for dir in 0..6 {
                let aim = b.map.neighbors[a.tile as usize][dir];
                if aim < 0 { continue; }
                let (ln, nl) = aoe_split_tiles(&b.map, a.tile, aim);
                let (nf_h, na_h, _, _) = eval_aoe_tiles(b, side, &ln[..nl]);
                if na_h == 0 && (nf_h as i32) >= 2 && (nf_h as i32) > best_hits {
                    best_hits = nf_h as i32;
                    best_aim = aim;
                }
            }
            if best_aim >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_AOE_SPLIT, dest_tile: a.tile, target_uid: b.occ_actor[best_aim as usize],
                    ap_cost: sp_ap as i8, fat_cost: sp_fat as i8, aux_tile: best_aim,
                });
            }
        }
    }
    if (a.skills & SK_STUN) != 0 && my_zoc >= 1 && a.ap >= 4 {
        let (st_ap, st_fat) = a.slot_ap_fat(SSID_STUN, if a.is_2h() { 6 } else { 4 }, 25);
        if a.ap >= st_ap && (!a.uses_fatigue() || a.fat + st_fat <= a.fat_max) {
            let mut best_st: i16 = -1;
            let mut best_ss = -1e9f32;
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_stunned()
                    && (e.flags & FL_IMM_STUN) == 0 && (e.effects & EFF_INDOMITABLE) == 0
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    let sc = (if e.is_2h() || e.is_chief() { 35.0 } else { 10.0 }) + (e.msk as f32) * 0.5;
                    if sc > best_ss { best_ss = sc; best_st = fi as i16; }
                }
            }
            if best_st >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_STUN, dest_tile: a.tile, target_uid: best_st,
                    ap_cost: st_ap as i8, fat_cost: st_fat as i8, aux_tile: -1,
                });
            }
        }
    }

    // 3g. Gen 88 EBC3 Dual-Channel Enemy Active Skills:
    //     - All 9 Crusader actives + Ancestral Summons
    //     - Round 4: rf_net_pull, rf_bearded_blade, rf_follow_up, Lindwurm 3 variants (STD/BIG/SPLIT)
    //     - Round 5: #65 Bestial Vigor, #66 Sanguine Curse, #67 Wail, #68 Schrat Small Root,
    //                #69 Grave Chill + all 5 alchemy flasks, #70 Vampire Bite, A5 targeted Taunt
    //     - Round 6: #87 rf_zombie_orc_bite (disarm-safe), #88 rf_heavy_cleave / rf_great_cleave
    //     - Plus Riposte, Hook Shield, Split Shield, AOE Split, Goblin Whip, Hexe/Serpent/Schrat/Ghoul
    if (a.tac_abil_mask & TAC_CRUS_ANY) != 0 {
        if (a.tac_abil_mask & TAC_CRUS_CLEANSE) != 0
            && a.crus_cleanse_cd == 0
            && !a.is_live_slot_root_unusable(SSID_CRUS_CLEANSE)
        {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_CLEANSE, 4, 14);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_CLEANSE, 1, 1);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                let self_dirty = crate::policy::crusader::has_crusader_cleanse_ally_debuff(a);
                let mut best_au: i16 = -1;
                let mut best_sc = -1e9f32;
                for i in 0..b.n_actors {
                    if i == uid { continue; }
                    let al = &b.actors[i];
                    let d = b.map.tile_dist(a.tile, al.tile);
                    if al.alive() && !al.non_combatant() && al.side == side && al.tile >= 0
                        && (rmin.max(1)..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                    {
                        let tgt_dirty = crate::policy::crusader::has_crusader_cleanse_ally_debuff(al);
                        if self_dirty || tgt_dirty {
                            let sc = (if tgt_dirty { 40.0 } else { 0.0 })
                                + (if self_dirty { 25.0 } else { 0.0 })
                                + (1.0 - al.hp_pct()) * 10.0;
                            if sc > best_sc { best_sc = sc; best_au = i as i16; }
                        }
                    }
                }
                if best_au >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_MORALE_CASTER, sub_op: ESUB_CRUS_CLEANSE, dest_tile: a.tile, target_uid: best_au,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: b.actors[best_au as usize].tile,
                    });
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_SANCTIFY) != 0
            && a.crus_sanctify_cd == 0
            && !a.is_live_slot_root_unusable(SSID_CRUS_SANCTIFY)
        {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_SANCTIFY, 5, 22);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_SANCTIFY, 2, 6);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                let is_hp = a.is_crusader_high_priest();
                let mut best_ti: i16 = -1;
                let mut best_sc = -1e9f32;
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (rmin..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                    {
                        let ud_b = if e.is_crusader_undead_target() { 25.0 } else { 0.0 };
                        let corpse_b = if b.can_sanctify_corpse_tile(e.tile as usize) { 12.0 } else { 0.0 };
                        let sc = 40.0 + ud_b + corpse_b + (1.0 - e.hp_pct()) * 20.0;
                        if sc > best_sc { best_sc = sc; best_ti = fi as i16; }
                    }
                }
                if best_ti >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_CRUS_SANCTIFY, dest_tile: a.tile, target_uid: best_ti,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: b.actors[best_ti as usize].tile,
                    });
                }
                let mut best_ct: i16 = -1;
                let mut best_csc = -1e9f32;
                for t in 0..b.map.n_tiles {
                    if b.occ_actor[t] >= 0 || !b.can_sanctify_corpse_tile(t) {
                        continue;
                    }
                    let ct = t as i16;
                    let d = b.map.tile_dist(a.tile, ct);
                    if (rmin..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[t]).abs() <= 4
                    {
                        let mut cnt = 1.0f32;
                        if is_hp {
                            for dir in 0..6 {
                                let nb = b.map.neighbors[t][dir];
                                if nb >= 0 && b.can_sanctify_corpse_tile(nb as usize) {
                                    cnt = 2.0;
                                    break;
                                }
                            }
                        }
                        let sc = cnt * 25.0 + (b.corpse_max_hp[t] as f32) * 0.1 - (d as f32);
                        if sc > best_csc { best_csc = sc; best_ct = ct; }
                    }
                }
                if best_ct >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_CRUS_SANCTIFY, dest_tile: a.tile, target_uid: -1,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: best_ct,
                    });
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_HOLY_SMITE) != 0
            && a.disarm_turns == 0
            && a.can_use_holy_smite_wrath()
            && (a.holy_wrath_known || !a.is_live_slot_root_unusable(SSID_CRUS_HOLY_SMITE))
        {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_HOLY_SMITE, 4, 18);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_HOLY_SMITE, 1, 1);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                let mut best_ti: i16 = -1;
                let mut best_sc = -1e9f32;
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (rmin..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                    {
                        let sc = (if e.is_crusader_undead_target() { 25.0 } else { 0.0 })
                            + (1.0 - e.hp_pct()) * 30.0
                            - (e.mdef as f32) * 0.4;
                        if sc > best_sc { best_sc = sc; best_ti = fi as i16; }
                    }
                }
                if best_ti >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_CRUS_HOLY_SMITE, dest_tile: a.tile, target_uid: best_ti,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                    });
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_MERCY) != 0
            && a.crus_mercy_cd == 0
            && !a.is_live_slot_root_unusable(SSID_CRUS_MERCY)
        {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_MERCY, 4, 18);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_MERCY, 1, 2);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                let mut best_foe: i16 = -1;
                let mut best_fsc = -1e9f32;
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if e.is_crusader_undead_target()
                        && (rmin.max(1)..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                    {
                        let sc = (1.0 - e.hp_pct()) * 30.0 + if e.crus_baptism_burn_turns == 0 { 20.0 } else { 0.0 };
                        if sc > best_fsc { best_fsc = sc; best_foe = fi as i16; }
                    }
                }
                if best_foe >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_CRUS_MERCY, dest_tile: a.tile, target_uid: best_foe,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                    });
                }
                let mut best_ally: i16 = -1;
                let mut best_asc = -1e9f32;
                for i in 0..b.n_actors {
                    if i == uid { continue; }
                    let al = &b.actors[i];
                    let d = b.map.tile_dist(a.tile, al.tile);
                    if al.alive() && !al.non_combatant() && al.side == side && al.tile >= 0
                        && (rmin.max(1)..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                    {
                        let dirty = crate::policy::crusader::has_crusader_mercy_debuff(al);
                        if dirty || al.crus_light_shield_turns == 0 {
                            let sc = (if dirty { 40.0 } else { 0.0 }) + (1.0 - al.hp_pct()) * 25.0;
                            if sc > best_asc { best_asc = sc; best_ally = i as i16; }
                        }
                    }
                }
                if best_ally >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_CRUS_MERCY, dest_tile: a.tile, target_uid: best_ally,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                    });
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_INDICTMENT) != 0
            && a.crus_indict_uses > 0
            && a.crus_indict_last_round != b.round as i16
            && (!a.is_crusader_indict_xbow() || a.hp > 4)
            && ((a.crus_indict_last_round >= 0 && a.crus_indict_last_round != b.round as i16)
                || !a.is_live_slot_root_unusable(SSID_CRUS_INDICTMENT))
        {
            let def_fat = if a.is_crusader_indict_xbow() { 20 } else { 8 };
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_INDICTMENT, 0, def_fat);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_INDICTMENT, 1, 8);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                let mut best_ti: i16 = -1;
                let mut best_sc = -1e9f32;
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (rmin..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                    {
                        let fresh = if e.crus_indicted_turns == 0 && (e.effects & EFF_CRUS_INDICTED) == 0 { 40.0 } else { 0.0 };
                        let sc = fresh + (e.mdef as f32) * 0.5 + (e.rdef as f32) * 0.5;
                        if sc > best_sc { best_sc = sc; best_ti = fi as i16; }
                    }
                }
                if best_ti >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_CC_DEBUFF, sub_op: ESUB_CRUS_INDICTMENT, dest_tile: a.tile, target_uid: best_ti,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                    });
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_REDEMPTION) != 0
            && a.crus_redemption_cd == 0
            && a.crus_redemption_uses > 0
            && !a.is_live_slot_root_unusable(SSID_CRUS_REDEMPTION)
        {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_REDEMPTION, 5, 25);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_REDEMPTION, 1, 5);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for i in 0..b.n_actors {
                    let al = &b.actors[i];
                    let d = b.map.tile_dist(a.tile, al.tile);
                    if i != uid && al.alive() && al.side == side && al.hp_max > 0
                        && (al.hp as i32) * 100 < (al.hp_max as i32) * 65
                        && (rmin.max(1)..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                    {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_MORALE_CASTER, sub_op: ESUB_CRUS_REDEMPTION, dest_tile: a.tile, target_uid: i as i16,
                            ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                        });
                        break;
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_BLESSING) != 0
            && a.crus_blessing_cd == 0
            && !a.is_live_slot_root_unusable(SSID_CRUS_BLESSING)
        {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_BLESSING, 4, 18);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_BLESSING, 1, 5);
            let my_msk = if a.is_crusader_high_priest() { 20i16 } else { 15i16 };
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for i in 0..b.n_actors {
                    if i == uid { continue; }
                    let al = &b.actors[i];
                    let d = b.map.tile_dist(a.tile, al.tile);
                    if al.alive() && !al.non_combatant() && al.side == side && al.tile >= 0
                        && (rmin.max(1)..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                        && (al.crus_blessed_turns == 0
                            || al.effective_blessed_msk() < my_msk
                            || crate::policy::crusader::has_crusader_blessing_debuff(al))
                    {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_MORALE_CASTER, sub_op: ESUB_CRUS_BLESSING, dest_tile: a.tile, target_uid: i as i16,
                            ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                        });
                        break;
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_INSPIRATION) != 0
            && a.crus_inspiration_uses > 0
            && !a.is_live_slot_root_unusable(SSID_CRUS_INSPIRATION)
        {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_INSPIRATION, 4, 20);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_INSPIRATION, 1, 2);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for i in 0..b.n_actors {
                    let al = &b.actors[i];
                    let d = b.map.tile_dist(a.tile, al.tile);
                    if i != uid && al.alive() && !al.non_combatant() && al.side == side && !al.is_stunned()
                        && (rmin.max(1)..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                    {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_MORALE_CASTER, sub_op: ESUB_CRUS_INSPIRATION, dest_tile: a.tile, target_uid: i as i16,
                            ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                        });
                        break;
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_FLAGELLATE) != 0
            && a.crus_flagellate_cd == 0
            && !a.is_live_slot_root_unusable(SSID_CRUS_FLAGELLATE)
            && a.hp > 15
        {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_FLAGELLATE, 2, 0);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_RECOVER_OR_BREAK, sub_op: ESUB_CRUS_FLAGELLATE, dest_tile: a.tile, target_uid: -1,
                    ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                });
            }
        }
        if (a.tac_abil_mask & TAC_ANCESTRAL_SUMMONS) != 0 && !a.is_live_slot_root_unusable(SSID_ANCESTRAL_SUMMONS) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_ANCESTRAL_SUMMONS, 5, 10);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_NECRO_SUMMON, sub_op: ESUB_CRUS_ANCESTRAL, dest_tile: a.tile, target_uid: -1,
                    ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                });
            }
        }
    }

    // Round 4: rf_net_pull, rf_bearded_blade, rf_follow_up, Lindwurm 3 tail slam variants (STD/BIG/SPLIT)
    if (a.tac_abil_mask & TAC_RF_NET_PULL) != 0 && !a.is_live_slot_root_unusable(SSID_RF_NET_PULL) {
        let (np_ap, np_fat) = a.slot_ap_fat(SSID_RF_NET_PULL, 6, 25);
        if a.ap >= np_ap && (!a.uses_fatigue() || a.fat + np_fat <= a.fat_max) {
            let user_lvl = b.map.levels[a.tile as usize];
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 2 && !e.is_rooted()
                    && (e.flags & FL_IMM_ROOT) == 0 && !e.resists_pull()
                    && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                    && e.base_reach < 9
                    && (user_lvl - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    let mut pull_ok = false;
                    for dir in 0..6 {
                        let nb = b.map.neighbors[a.tile as usize][dir];
                        if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                            && b.map.levels[nb as usize] <= user_lvl && b.map.tile_dist(nb, e.tile) == 1
                        {
                            pull_ok = true;
                            break;
                        }
                    }
                    if pull_ok {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_CC_DEBUFF, sub_op: ESUB_RF_NET_PULL, dest_tile: a.tile, target_uid: fi as i16,
                            ap_cost: np_ap as i8, fat_cost: np_fat as i8, aux_tile: -1,
                        });
                        break;
                    }
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_RF_BEARDED_BLADE) != 0
        && (a.effects2 & EFF2_BEARDED_BLADE) == 0
        && a.disarm_turns == 0
        && !a.is_live_slot_root_unusable(SSID_RF_BEARDED_BLADE)
    {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_BEARDED_BLADE, 3, 15);
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_RF_BEARDED_BLADE, dest_tile: a.tile, target_uid: -1,
                ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
            });
        }
    }
    if (a.tac_abil_mask & TAC_RF_FOLLOW_UP) != 0
        && (a.effects2 & EFF2_FOLLOW_UP) == 0
        && a.disarm_turns == 0
        && a.is_2h()
        && !a.is_ranged()
        && a.pri_is_wep != 0
        && my_zoc == 0
        && !a.is_live_slot_root_unusable(SSID_RF_FOLLOW_UP)
    {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_FOLLOW_UP, 4, 30);
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_RF_FOLLOW_UP, dest_tile: a.tile, target_uid: -1,
                ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
            });
        }
    }
    if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_ANY) != 0 && a.ap >= 4 {
        if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_BIG) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM_BIG) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM_BIG, 4, 25);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                let mut nf_r = 0i32;
                for dir in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][dir];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let u = b.occ_actor[nb as usize] as usize;
                        if b.actors[u].alive() && b.actors[u].side != side && (b.actors[u].effects2 & EFF2_LINDWURM_FLAG) == 0 {
                            nf_r += 1;
                        }
                    }
                }
                if nf_r >= 1 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_TAIL_SLAM_BIG, dest_tile: a.tile, target_uid: -1,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: a.tile,
                    });
                }
            }
        }
        if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_SPLIT) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM_SPLIT) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM_SPLIT, 4, 25);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                let mut best_aim = -1i16;
                let mut best_h = 0i32;
                for dir in 0..6 {
                    let aim = b.map.neighbors[a.tile as usize][dir];
                    if aim < 0 { continue; }
                    let (ln, nl) = aoe_split_tiles(&b.map, a.tile, aim);
                    let h = eval_aoe_tiles(b, side, &ln[..nl]).0 as i32;
                    if h > best_h { best_h = h; best_aim = aim; }
                }
                if best_aim >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_TAIL_SLAM_SPLIT, dest_tile: a.tile, target_uid: -1,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: best_aim,
                    });
                }
            }
        }
        if (a.tac_abil_mask & TAC_MON_TAIL_SLAM) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM, 4, 20);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                let mut best_aim = -1i16;
                let mut best_h = 0i32;
                for dir in 0..6 {
                    let aim = b.map.neighbors[a.tile as usize][dir];
                    if aim < 0 { continue; }
                    let (arc, na) = aoe_swing_tiles(&b.map, a.tile, aim);
                    let h = eval_aoe_tiles(b, side, &arc[..na]).0 as i32;
                    if h > best_h { best_h = h; best_aim = aim; }
                }
                if best_aim >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_TAIL_SLAM_STD, dest_tile: a.tile, target_uid: -1,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: best_aim,
                    });
                }
            }
        }
    }

    // Round 5: #65 Bestial Vigor, #66 Sanguine Curse, #67 Wail, #68 Schrat Small Root,
    //          #69 Grave Chill + all 5 alchemy flasks, #70 Vampire Bite, A5 targeted Taunt
    if (a.tac_abil_mask & TAC_RF_BESTIAL_VIGOR) != 0
        && a.bestial_vigor_spent == 0
        && !a.is_live_slot_root_unusable(SSID_RF_BESTIAL_VIGOR)
    {
        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
            act_type: EACT_RECOVER_OR_BREAK, sub_op: ESUB_RF_BESTIAL_VIGOR, dest_tile: a.tile, target_uid: -1,
            ap_cost: 0, fat_cost: 0, aux_tile: -1,
        });
    }
    if (a.tac_abil_mask & TAC_RF_SANGUINE_CURSE) != 0 && !a.is_live_slot_root_unusable(SSID_RF_SANGUINE_CURSE) {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_SANGUINE_CURSE, 3, 0);
        let (rmin, rmax) = a.slot_range(SSID_RF_SANGUINE_CURSE, 1, 7);
        let has_live_victim = a.sanguine_victim_uid >= 0
            && (a.sanguine_victim_uid as usize) < b.n_actors
            && b.actors[a.sanguine_victim_uid as usize].alive()
            && ((b.actors[a.sanguine_victim_uid as usize].effects2 & EFF2_SANGUINE_CURSE) != 0
                || b.actors[a.sanguine_victim_uid as usize].sanguine_turns > 0);
        if !has_live_victim && a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (rmin..=rmax).contains(&d) && (e.effects2 & EFF2_SANGUINE_CURSE) == 0 && e.sanguine_turns == 0
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_CC_DEBUFF, sub_op: ESUB_RF_SANGUINE_CURSE, dest_tile: a.tile, target_uid: fi as i16,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                    });
                    break;
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_RF_WAIL) != 0 && !a.is_live_slot_root_unusable(SSID_RF_WAIL) {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_WAIL, 6, 0);
        let (rmin, rmax) = a.slot_range(SSID_RF_WAIL, 1, 6);
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (rmin..=rmax).contains(&d) && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_MORALE_CASTER, sub_op: ESUB_RF_WAIL, dest_tile: a.tile, target_uid: fi as i16,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                    });
                    break;
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_SCHRAT_SMALL_ROOT) != 0 && !a.is_live_slot_root_unusable(SSID_SCHRAT_SMALL_ROOT) {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_SCHRAT_SMALL_ROOT, 6, 25);
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_CC_DEBUFF, sub_op: ESUB_SCHRAT_SMALL_ROOT, dest_tile: a.tile, target_uid: fi as i16,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                    });
                    break;
                }
            }
        }
    }
    if (a.bomb_mask & (BOMB_GRAVE_CHILL | BOMB_DAZE | BOMB_FIRE | BOMB_ACID | BOMB_HOLY)) != 0 && a.ap >= 5 {
        for &(bit, sub_op, ssid_b) in &[
            (BOMB_GRAVE_CHILL, ESUB_BOMB_GRAVE_CHILL, SSID_BOMB_GRAVE_CHILL),
            (BOMB_DAZE, ESUB_BOMB_DAZE, SSID_BOMB_DAZE),
            (BOMB_FIRE, ESUB_BOMB_FIRE, SSID_BOMB_FIRE),
            (BOMB_ACID, ESUB_BOMB_ACID, SSID_BOMB_ACID),
            (BOMB_HOLY, ESUB_BOMB_HOLY, SSID_BOMB_HOLY),
        ] {
            if (a.bomb_mask & bit) == 0 || a.is_live_slot_root_unusable(ssid_b) { continue; }
            let is_sling = (a.sling_bomb_mask & bit) != 0 && sub_op != ESUB_BOMB_GRAVE_CHILL;
            if is_sling && my_zoc > 0 { continue; }
            let (ap_c, fat_c) = a.slot_ap_fat(ssid_b, 5, if is_sling { 25 } else { 20 });
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) { continue; }
            let (rmin, rmax) = a.slot_range(ssid_b, if is_sling { 2 } else { 1 }, if is_sling { 6 } else { 3 });
            let mut best_ti: i16 = -1;
            let mut best_sc = -1e9f32;
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let ft = e.tile;
                let d = b.map.tile_dist(a.tile, ft);
                let delta = b.map.levels[a.tile as usize] - b.map.levels[ft as usize];
                if sub_op == ESUB_BOMB_GRAVE_CHILL && !(0..=3).contains(&delta) { continue; }
                if d < rmin || d > rmax + if is_sling { delta.max(0) as i32 } else { 0 } || !has_los(&b.map, a.tile, ft) {
                    continue;
                }
                let mut f_cnt = 0i32;
                let mut a_cnt = 0i32;
                for i in 0..b.n_actors {
                    if b.actors[i].alive() && b.actors[i].tile >= 0 && b.map.tile_dist(ft, b.actors[i].tile) <= 1 {
                        if b.actors[i].side == side { a_cnt += 1; } else { f_cnt += 1; }
                    }
                }
                let sc = (f_cnt as f32) * 25.0 - (a_cnt as f32) * 35.0;
                if sc > best_sc { best_sc = sc; best_ti = fi as i16; }
            }
            if best_ti >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_AOE_OR_SPECIAL, sub_op, dest_tile: a.tile, target_uid: best_ti,
                    ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: b.actors[best_ti as usize].tile,
                });
            }
        }
    }
    if (a.tac_abil_mask & TAC_VAMPIRE_BITE) != 0
        && (a.pri_is_wep == 0 || a.disarm_turns > 0)
        && !a.is_live_slot_root_unusable(SSID_VAMPIRE_BITE)
    {
        let vp = AttackProfile::vampire_bite_of(a);
        if a.ap >= vp.ap_cost && (!a.uses_fatigue() || a.fat + vp.fat_cost <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1 && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_ATTACK_MELEE, sub_op: ESUB_VAMPIRE_BITE, dest_tile: a.tile, target_uid: fi as i16,
                        ap_cost: vp.ap_cost as i8, fat_cost: vp.fat_cost as i8, aux_tile: -1,
                    });
                    break;
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_TAUNT) != 0 && !a.is_live_slot_root_unusable(SSID_TAUNT) {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAUNT, 4, 15);
        let (rmin, rmax) = a.slot_range(SSID_TAUNT, 1, 3);
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            let mut best_ti: i16 = -1;
            let mut best_sc = -1e9f32;
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (rmin..=rmax).contains(&d) && (e.effects2 & EFF2_TAUNTED) == 0 && !e.is_stunned()
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                {
                    let sc = (if e.is_2h() || (e.flags & FL_HVT_ELITE) != 0 { 35.0 } else { 10.0 }) + if d == 1 { 20.0 } else { 0.0 };
                    if sc > best_sc { best_sc = sc; best_ti = fi as i16; }
                }
            }
            if best_ti >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_TAUNT, dest_tile: a.tile, target_uid: best_ti,
                    ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                });
            }
        }
    }

    // Round 6 (#87 rf_zombie_orc_bite & #88 rf_heavy_cleave / rf_great_cleave) + Hook Shield / Split Shield / Riposte / Monster actives
    if a.n_skill_slots > 0 && min_ed <= 2 {
        let mut z_slot: Option<usize> = None;
        let mut gc_slot: Option<usize> = None;
        let mut hc_slot: Option<usize> = None;
        let ns = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for si in 0..ns {
            match a.skill_slots[si].ssid {
                SSID_ZOMBIE_ORC_BITE => if z_slot.is_none() { z_slot = Some(si); },
                SSID_RF_GREAT_CLEAVE => if gc_slot.is_none() { gc_slot = Some(si); },
                SSID_RF_HEAVY_CLEAVE => if hc_slot.is_none() { hc_slot = Some(si); },
                _ => {}
            }
        }
        if let Some(zidx) = z_slot {
            if !a.is_live_slot_root_unusable(SSID_ZOMBIE_ORC_BITE) {
                let zp = AttackProfile::from_secondary_slot(a, a.skill_slots[zidx], a.slot_dmg_meta[zidx], Some(zidx));
                if a.ap >= zp.ap_cost && (!a.uses_fatigue() || a.fat + zp.fat_cost <= a.fat_max) {
                    for &fi in &foes[..nf] {
                        let e = &b.actors[fi];
                        if b.map.tile_dist(a.tile, e.tile) == 1 && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 {
                            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                                act_type: EACT_ATTACK_MELEE, sub_op: ESUB_ZOMBIE_ORC_BITE, dest_tile: a.tile, target_uid: fi as i16,
                                ap_cost: zp.ap_cost as i8, fat_cost: zp.fat_cost as i8, aux_tile: -1,
                            });
                            break;
                        }
                    }
                }
            }
        }
        if a.disarm_turns == 0 {
            for &(opt_idx, clv_ssid, clv_sub) in &[(gc_slot, SSID_RF_GREAT_CLEAVE, ESUB_GREAT_CLEAVE), (hc_slot, SSID_RF_HEAVY_CLEAVE, ESUB_HEAVY_CLEAVE)] {
                if let Some(cidx) = opt_idx {
                    if !a.is_live_slot_root_unusable(clv_ssid) {
                        let cp = AttackProfile::from_secondary_slot(a, a.skill_slots[cidx], a.slot_dmg_meta[cidx], Some(cidx));
                        if a.ap >= cp.ap_cost && (!a.uses_fatigue() || a.fat + cp.fat_cost <= a.fat_max) {
                            for &fi in &foes[..nf] {
                                let e = &b.actors[fi];
                                let d = b.map.tile_dist(a.tile, e.tile);
                                if d >= cp.min_r && d <= cp.max_r && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 {
                                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                                        act_type: EACT_ATTACK_MELEE, sub_op: clv_sub, dest_tile: a.tile, target_uid: fi as i16,
                                        ap_cost: cp.ap_cost as i8, fat_cost: cp.fat_cost as i8, aux_tile: -1,
                                    });
                                    break;
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_HOOK_SHIELD) != 0 && a.disarm_turns == 0 && !a.is_live_slot_root_unusable(SSID_HOOK_SHIELD) {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_HOOK_SHIELD, 3, 25);
        let (rmin, rmax) = a.slot_range(SSID_HOOK_SHIELD, 1, (a.pri_max_r as i32).clamp(1, 2));
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (rmin..=rmax).contains(&d) && e.has_shield() && (e.effects & EFF_HOOKED_SHIELD) == 0 && !has_linked_shieldwall(b, fi)
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_CC_DEBUFF, sub_op: ESUB_HOOK_SHIELD, dest_tile: a.tile, target_uid: fi as i16,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                    });
                    break;
                }
            }
        }
    }
    if (a.skills & SK_SPLIT_SHIELD) != 0 && a.disarm_turns == 0 && my_zoc >= 1 && a.ap >= 4 {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_SPLIT_SHIELD, 4, 18);
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1 && e.has_shield() && e.sh_cond > 0
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_SPLIT_SHIELD, dest_tile: a.tile, target_uid: fi as i16,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                    });
                    break;
                }
            }
        }
    }
    if (a.skills & SK_RIPOSTE) != 0 && (a.effects & EFF_RIPOSTE) == 0 && (a.perks2 & PERK2_EN_GARDE) == 0 && a.disarm_turns == 0 {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_RIPOSTE, 4, 25);
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) && (my_zoc >= 1 || min_ed <= 2) {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_SHIELDWALL, sub_op: ESUB_RIPOSTE, dest_tile: a.tile, target_uid: -1,
                ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
            });
        }
    }
    if ((a.skills & SK_GOBLIN_WHIP) != 0 || (is_v6 && a.has_skill_slot(SSID_GOBLIN_WHIP))) && !scripted(SSID_GOBLIN_WHIP) && a.ap >= 3 {
        let (gw_ap, gw_fat) = a.slot_ap_fat(SSID_GOBLIN_WHIP, 3, 5);
        let (_, gw_rmax) = if is_v6 { a.slot_range(SSID_GOBLIN_WHIP, 1, 4) } else { (1, 1) };
        if a.ap >= gw_ap && (!a.uses_fatigue() || a.fat + gw_fat <= a.fat_max) {
            for i in 0..b.n_actors {
                let al = &b.actors[i];
                if i != uid && al.alive() && al.side == side && al.tile >= 0 && al.morale < MORALE_CONFIDENT {
                    let d = b.map.tile_dist(a.tile, al.tile);
                    if (1..=gw_rmax).contains(&d) {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_MORALE_CASTER, sub_op: ESUB_GOBLIN_WHIP, dest_tile: a.tile, target_uid: i as i16,
                            ap_cost: gw_ap as i8, fat_cost: gw_fat as i8, aux_tile: -1,
                        });
                        break;
                    }
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_HEX) != 0 && (a.effects & EFF_HEX_MASTER) == 0 && a.ap >= 4 {
        for &fi in &foes[..nf] {
            if (1..=8).contains(&b.map.tile_dist(a.tile, b.actors[fi].tile)) {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_MON_HEX, dest_tile: a.tile, target_uid: fi as i16,
                    ap_cost: 4, fat_cost: 15, aux_tile: -1,
                });
                break;
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_CHARM) != 0 && a.ap >= 5 {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if !e.is_undead() && (e.effects & EFF_CHARMED) == 0 && (1..=7).contains(&b.map.tile_dist(a.tile, e.tile)) {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_MON_CHARM, dest_tile: a.tile, target_uid: fi as i16,
                    ap_cost: 5, fat_cost: 20, aux_tile: -1,
                });
                break;
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_SERPENT_HOOK) != 0 && !a.is_rooted() && a.ap >= 6 {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if (1..=3).contains(&d) && !e.is_rooted() && !e.resists_pull() {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_MON_SERPENT_HOOK, dest_tile: a.tile, target_uid: fi as i16,
                    ap_cost: 6, fat_cost: 20, aux_tile: -1,
                });
                break;
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_GROW_SHIELD) != 0 && !a.has_shield() && a.ap >= 5 {
        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
            act_type: EACT_SHIELDWALL, sub_op: ESUB_MON_GROW_SHIELD, dest_tile: a.tile, target_uid: -1,
            ap_cost: 5, fat_cost: 50, aux_tile: -1,
        });
    }
    if (a.tac_abil_mask & TAC_MON_FEAST) != 0 && a.ap >= 4 && (b.corpse_tile[a.tile as usize] & CORPSE_PRESENT) != 0 {
        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
            act_type: EACT_RECOVER_OR_BREAK, sub_op: ESUB_MON_FEAST, dest_tile: a.tile, target_uid: -1,
            ap_cost: 4, fat_cost: 15, aux_tile: a.tile,
        });
    }
    if (a.tac_abil_mask & TAC_MON_SWALLOW) != 0 && a.nach_tier >= 3 && a.swallowed_uid < 0 && a.ap >= 9 {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_rooted() && (e.flags & FL_IMM_KB) == 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_MON_SWALLOW, dest_tile: a.tile, target_uid: fi as i16,
                    ap_cost: 9, fat_cost: 25, aux_tile: -1,
                });
                break;
            }
        }
    }

    // 4. Primary Attack in place (v5 & v6: top 2 diverse targets; v6 scores with vanilla Shieldwall/Riposte/Indomitable avoidance)
    let pri = AttackProfile::primary_of(&a);
    let can_pri = (a.disarm_turns == 0 || pri.is_zombie_orc_bite)
        && a.ap >= pri.ap_cost
        && (!a.uses_fatigue() || a.fat + pri.fat_cost <= a.fat_max)
        && (!pri.is_ranged || (my_zoc == 0 && has_usable_ammo(&a)));
    if can_pri {
        let mut best_t1: i16 = -1;
        let mut best_s1 = -1e9f32;
        let mut best_t2: i16 = -1;
        let mut best_s2 = -1e9f32;
        for &fi in &foes[..nf] {
            let fe = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, fe.tile);
            if d < pri.min_r || d > pri.max_r { continue; }
            if !pri.is_ranged && (b.map.levels[a.tile as usize] - b.map.levels[fe.tile as usize]).abs() > 1 {
                continue;
            }
            let (ehp, earm) = expected_damage_against(b, uid, fi, &pri);
            if ehp <= 0.0 && earm <= 0.0 { continue; }
            let kill_b = if ehp >= fe.hp as f32 { 60.0 } else { 0.0 };
            let mut sc = ehp * 1.4 + earm * 0.45 + kill_b + if fe.is_ranged() || fe.is_chief() { 18.0 } else { 0.0 };
            if is_v6 {
                if (fe.effects & EFF_SHIELDWALL) != 0 { sc *= 0.72; }
                if (fe.effects & EFF_RIPOSTE) != 0 && !pri.is_ranged { sc *= 0.55; }
                if (fe.effects & EFF_INDOMITABLE) != 0 { sc *= 0.58; }
            }
            if sc > best_s1 {
                best_s2 = best_s1; best_t2 = best_t1;
                best_s1 = sc; best_t1 = fi as i16;
            } else if sc > best_s2 {
                best_s2 = sc; best_t2 = fi as i16;
            }
        }
        let atk_type = if pri.is_ranged { EACT_ATTACK_RANGED } else { EACT_ATTACK_MELEE };
        if best_t1 >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: atk_type, sub_op: ESUB_NONE, dest_tile: a.tile, target_uid: best_t1,
                ap_cost: pri.ap_cost as i8, fat_cost: pri.fat_cost as i8, aux_tile: -1,
            });
        }
        if best_t2 >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: atk_type, sub_op: ESUB_NONE, dest_tile: a.tile, target_uid: best_t2,
                ap_cost: pri.ap_cost as i8, fat_cost: pri.fat_cost as i8, aux_tile: -1,
            });
        }
        // Aimed Shot option for archers (EBC5 respects live skill slots, usability, fatigue & range!)
        if pri.is_ranged && (best_t1 >= 0 || a.has_skill_slot(SSID_AIMED_SHOT)) {
            if enable_v5_macros {
                let has_as = (a.has_skill_slot(SSID_AIMED_SHOT)
                    || ((a.skills & SK_AIMED_SHOT) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0))
                    && !a.is_live_slot_root_unusable(SSID_AIMED_SHOT);
                if has_as {
                    let (as_ap, as_fat) = a.slot_ap_fat(SSID_AIMED_SHOT, 7, 20);
                    let (as_rmin, as_rmax) = a.slot_range(SSID_AIMED_SHOT, 2, 8);
                    // An aimed shot flies farther than the usual one.
                    let aim = if best_t1 >= 0 { best_t1 } else {
                        foes[..nf].iter().filter(|&&fi| has_los(&b.map, a.tile, b.actors[fi].tile))
                            .min_by_key(|&&fi| b.map.tile_dist(a.tile, b.actors[fi].tile)).map_or(-1, |&fi| fi as i16)
                    };
                    let d_bt1 = if aim >= 0 { b.map.tile_dist(a.tile, b.actors[aim as usize].tile) } else { 99 };
                    if a.ap >= as_ap
                        && (!a.uses_fatigue() || a.fat + as_fat <= a.fat_max)
                        && d_bt1 >= as_rmin
                        && d_bt1 <= as_rmax
                    {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_ATTACK_RANGED, sub_op: ESUB_AIMED_SHOT, dest_tile: a.tile, target_uid: aim,
                            ap_cost: as_ap as i8, fat_cost: as_fat as i8, aux_tile: -1,
                        });
                    }
                }
            } else if best_t1 >= 0 && (a.skills & SK_AIMED_SHOT) != 0 && a.ap >= 7 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_ATTACK_RANGED, sub_op: ESUB_AIMED_SHOT, dest_tile: a.tile, target_uid: best_t1,
                    ap_cost: 7, fat_cost: 14, aux_tile: -1,
                });
            }
        }
    }

    // 5. Shieldwall in place
    let (sw_ap, sw_fat) = shieldwall_costs(b, uid);
    let can_sw = a.has_shield()
        && (a.skills & SK_SHIELDWALL) != 0
        && (a.effects & EFF_SHIELDWALL) == 0
        && a.ap >= sw_ap
        && (!a.uses_fatigue() || a.fat + sw_fat <= a.fat_max);
    if can_sw {
        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
            act_type: EACT_SHIELDWALL, sub_op: ESUB_NONE, dest_tile: a.tile, target_uid: -1,
            ap_cost: sw_ap as i8, fat_cost: sw_fat as i8, aux_tile: -1,
        });
    }

    // 5b. Gen 90 EBC5 ①: ZoC Tactical Disengage / Reposition (Footwork, Rotation, Darkflight)
    if enable_v5_macros && !a.is_rooted() && a.ap >= 3 {
        let can_step_z = |from_t: i16, to_t: i16| -> bool {
            to_t >= 0
                && b.occ_actor[to_t as usize] < 0
                && b.map.static_blocked[to_t as usize] == 0
                && (b.map.levels[to_t as usize] - b.map.levels[from_t as usize]).abs() <= 1
        };
        if my_zoc > 0 && ((a.skills & SK_FOOTWORK) != 0 || a.has_skill_slot(SSID_FOOTWORK)) {
            let (fw_ap, fw_fat) = a.slot_ap_fat(SSID_FOOTWORK, 3, 20);
            if a.ap >= fw_ap && (!a.uses_fatigue() || a.fat + fw_fat <= a.fat_max) {
                let mut best_fw = [-1i16; 2];
                let mut best_fw_sc = [-1e9f32; 2];
                for dir in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][dir];
                    if !can_step_z(a.tile, nb) { continue; }
                    let nz = zoc_count_at(b, nb, side);
                    let mut d_min = 99i32;
                    for &fi in &foes[..nf] { d_min = d_min.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                    let sc = ((my_zoc - nz) as f32) * 30.0 + (d_min as f32) * 8.0 + (b.map.levels[nb as usize] as f32) * 4.0;
                    if sc > best_fw_sc[0] {
                        best_fw_sc[1] = best_fw_sc[0];
                        best_fw[1] = best_fw[0];
                        best_fw_sc[0] = sc;
                        best_fw[0] = nb;
                    } else if sc > best_fw_sc[1] {
                        best_fw_sc[1] = sc;
                        best_fw[1] = nb;
                    }
                }
                for &t in &best_fw {
                    if t >= 0 {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_MOVE_RETREAT, sub_op: ESUB_FOOTWORK, dest_tile: t, target_uid: -1,
                            ap_cost: fw_ap as i8, fat_cost: fw_fat as i8, aux_tile: -1,
                        });
                    }
                }
            }
        }
        if ((a.skills & SK_ROTATION) != 0 || a.has_skill_slot(SSID_ROTATION)) && my_zoc > 0 {
            let (rot_ap, rot_fat) = a.slot_ap_fat(SSID_ROTATION, 3, 25);
            if a.ap >= rot_ap && (!a.uses_fatigue() || a.fat + rot_fat <= a.fat_max) {
                let mut best_al: i16 = -1;
                let mut best_al_t: i16 = -1;
                let mut best_al_sc = -1e9f32;
                for dir in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][dir];
                    if nb < 0 || b.occ_actor[nb as usize] < 0 { continue; }
                    let au = b.occ_actor[nb as usize] as usize;
                    if au == uid || !b.actors[au].alive() || b.actors[au].side != side || b.actors[au].is_rooted() { continue; }
                    let al = &b.actors[au];
                    let al_zoc = zoc_count_at(b, al.tile, side);
                    let sc = (1.0 - al.hp_pct()) * 40.0 + if al.is_ranged() || (al.flags & FL_HVT_CASTER) != 0 { 25.0 } else { 0.0 }
                        + (al_zoc - my_zoc) as f32 * 8.0 + if a.has_shield() { 10.0 } else { 0.0 };
                    if sc > best_al_sc {
                        best_al_sc = sc;
                        best_al = au as i16;
                        best_al_t = al.tile;
                    }
                }
                if best_al >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_MOVE_FLANK, sub_op: ESUB_ROTATION, dest_tile: best_al_t, target_uid: best_al,
                        ap_cost: rot_ap as i8, fat_cost: rot_fat as i8, aux_tile: -1,
                    });
                }
            }
        }
        if a.has_skill_slot(SSID_UC_BLOOD_FLIGHT) {
            let (df_ap, df_fat) = a.slot_ap_fat(SSID_UC_BLOOD_FLIGHT, 3, 15);
            if a.ap >= df_ap && (!a.uses_fatigue() || a.fat + df_fat <= a.fat_max) {
                let mut best_df_t = -1i16;
                let mut best_df_sc = -1e9f32;
                let mut best_df_tgt = -1i16;
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    if b.map.tile_dist(a.tile, fe.tile) > 10 { continue; }
                    for dir in 0..6 {
                        let nb = b.map.neighbors[fe.tile as usize][dir];
                        if nb < 0 || b.occ_actor[nb as usize] >= 0 || b.map.static_blocked[nb as usize] != 0 { continue; }
                        if b.map.tile_dist(a.tile, nb) > 9 || (b.map.levels[nb as usize] - b.map.levels[fe.tile as usize]).abs() > 1 { continue; }
                        let sc = if fe.is_ranged() || fe.is_chief() { 55.0 } else { 20.0 }
                            + (1.0 - fe.hp_pct()) * 30.0 - (zoc_count_at(b, nb, side) as f32) * 8.0;
                        if sc > best_df_sc {
                            best_df_sc = sc;
                            best_df_t = nb;
                            best_df_tgt = fi as i16;
                        }
                    }
                }
                if best_df_t >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_MOVE_FLANK, sub_op: ESUB_DARKFLIGHT, dest_tile: best_df_t, target_uid: best_df_tgt,
                        ap_cost: df_ap as i8, fat_cost: df_fat as i8, aux_tile: -1,
                    });
                }
            }
        }
    }

    // 5c. Gen 90 EBC5 ②: Bag Swap + Throw / Net / Bomb / Whip Disarm Macros (v5 only; v6 captures atomic post-swap microsteps directly)
    if enable_v5_macros && !is_v6 && (a.n_bag_weapons > 0 || a.bag_bomb_mask != 0 || (a.flags & (FL_BAG_NET | FL_BAG_WHIP)) != 0) {
        let swap_ap: i16 = quick_hands_swap_ap(&a, false, false);
        if (a.flags & FL_BAG_NET) != 0 && a.ap >= swap_ap + 4 && (!a.uses_fatigue() || a.fat + 15 <= a.fat_max) {
            let mut best_t = -1i16;
            let mut best_sc = -1e9f32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                if (fe.effects & EFF_NET) != 0 { continue; }
                let d = b.map.tile_dist(a.tile, fe.tile);
                if d >= 1 && d <= 3 {
                    let sc = (fe.mdef as f32) + if fe.is_2h() || fe.is_chief() { 25.0 } else { 0.0 } - (d as f32) * 4.0;
                    if sc > best_sc { best_sc = sc; best_t = fi as i16; }
                }
            }
            if best_t >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_SWAP_NET, dest_tile: a.tile, target_uid: best_t,
                    ap_cost: (swap_ap + 4) as i8, fat_cost: 15, aux_tile: -1,
                });
            }
        }
        if a.bag_bomb_mask != 0 && a.ap >= swap_ap + 3 && (!a.uses_fatigue() || a.fat + 18 <= a.fat_max) {
            let mut best_t = -1i16;
            let mut best_tile = -1i16;
            let mut best_sc = -1e9f32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, fe.tile);
                if d >= 1 && d <= 3 {
                    let mut adj_f = 1i32;
                    for &fj in &foes[..nf] {
                        if fj != fi && b.map.tile_dist(fe.tile, b.actors[fj].tile) == 1 { adj_f += 1; }
                    }
                    let sc = (adj_f as f32) * 20.0 + (1.0 - fe.hp_pct()) * 10.0;
                    if sc > best_sc { best_sc = sc; best_t = fi as i16; best_tile = fe.tile; }
                }
            }
            if best_t >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_SWAP_BOMB, dest_tile: a.tile, target_uid: best_t,
                    ap_cost: (swap_ap + 3) as i8, fat_cost: 18, aux_tile: best_tile,
                });
            }
        }
        if (a.flags & FL_BAG_WHIP) != 0 && a.ap >= swap_ap + 5 && (!a.uses_fatigue() || a.fat + 20 <= a.fat_max) {
            let mut best_t = -1i16;
            let mut best_sc = -1e9f32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                if fe.disarm_turns > 0 { continue; }
                let d = b.map.tile_dist(a.tile, fe.tile);
                if d >= 1 && d <= 3 {
                    let sc = (fe.dmg_max as f32) + if fe.is_2h() { 25.0 } else { 0.0 };
                    if sc > best_sc { best_sc = sc; best_t = fi as i16; }
                }
            }
            if best_t >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_SWAP_WHIP_DISARM, dest_tile: a.tile, target_uid: best_t,
                    ap_cost: (swap_ap + 5) as i8, fat_cost: 20, aux_tile: -1,
                });
            }
        }
        if a.n_bag_weapons > 0 && a.ap >= swap_ap + 4 && !a.is_ranged() && my_zoc == 0 {
            let mut has_bag_throw = false;
            for bi in 0..(a.n_bag_weapons as usize).min(MAX_BAG_WEAPON_SLOTS) {
                let bw = &a.bag_weapons[bi];
                if ((bw.flags & BAG_FL_RANGED) != 0 || bw.kind == BAG_WEP_THROWING) && bw.ammo > 0 {
                    has_bag_throw = true;
                    break;
                }
            }
            if has_bag_throw {
                let mut best_t = -1i16;
                let mut best_sc = -1e9f32;
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, fe.tile);
                    if d >= 2 && d <= 4 {
                        let sc = 100.0 - (fe.hp as f32) * 0.4 - (d as f32) * 8.0;
                        if sc > best_sc { best_sc = sc; best_t = fi as i16; }
                    }
                }
                if best_t >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_ATTACK_RANGED, sub_op: ESUB_SWAP_THROW, dest_tile: a.tile, target_uid: best_t,
                        ap_cost: (swap_ap + 4) as i8, fat_cost: 12, aux_tile: -1,
                    });
                }
            }
        }
    }

    // 5d. Gen 90 EBC5 ④: Secondary Weapon, Stance & Monster Skills from `skill_slots`
    if enable_v5_macros {
    for si in 0..(a.n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
        let sl = a.skill_slots[si];
        if (sl.flags & SSLOT_FL_LIVE_CHECKED) != 0 && (sl.flags & SSLOT_FL_USABLE) == 0 {
            continue;
        }
        let sap = sl.ap_cost as i16;
        let sfat = sl.fat_cost as i16;
        if sap <= 0 || a.ap < sap || (a.uses_fatigue() && a.fat + sfat > a.fat_max) {
            continue;
        }
        match sl.ssid {
            SSID_SPEARWALL if my_zoc == 0 && (a.effects & EFF_SPEARWALL) == 0 && min_ed <= 5 => {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_SHIELDWALL, sub_op: ESUB_SPEARWALL, dest_tile: a.tile, target_uid: -1,
                    ap_cost: sap as i8, fat_cost: sfat as i8, aux_tile: -1,
                });
            }
            SSID_INDOMITABLE if (a.effects & EFF_INDOMITABLE) == 0 && (my_zoc > 0 || min_ed <= 3) => {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_SHIELDWALL, sub_op: ESUB_INDOMITABLE, dest_tile: a.tile, target_uid: -1,
                    ap_cost: sap as i8, fat_cost: sfat as i8, aux_tile: -1,
                });
            }
            SSID_ADRENALINE if (a.effects & EFF_ADRENALINE) == 0 && min_ed <= 6 => {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_RECOVER_OR_BREAK, sub_op: ESUB_ADRENALINE, dest_tile: a.tile, target_uid: -1,
                    ap_cost: sap as i8, fat_cost: sfat as i8, aux_tile: -1,
                });
            }
            SSID_PUNCTURE | SSID_DECAPITATE | SSID_KNOCK_BACK | SSID_SHIELD_BASH | SSID_HOOK | SSID_REPEL | SSID_DISARM => {
                let (eact, esub) = match sl.ssid {
                    SSID_PUNCTURE => (EACT_ATTACK_MELEE, ESUB_PUNCTURE),
                    SSID_DECAPITATE => (EACT_ATTACK_MELEE, ESUB_DECAPITATE),
                    SSID_KNOCK_BACK | SSID_SHIELD_BASH => (EACT_CC_DEBUFF, ESUB_KNOCK_BACK),
                    SSID_HOOK => (EACT_CC_DEBUFF, ESUB_HOOK),
                    SSID_REPEL => (EACT_CC_DEBUFF, ESUB_REPEL),
                    _ => (EACT_CC_DEBUFF, ESUB_DISARM),
                };
                let rmin = (sl.min_r as i32).max(1);
                let rmax = (sl.max_r as i32).max(rmin);
                if min_ed > rmax {
                    continue;
                }
                let mut bt = -1i16;
                let mut bsc = -1e9f32;
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, fe.tile);
                    if d >= rmin && d <= rmax && (b.map.levels[a.tile as usize] - b.map.levels[fe.tile as usize]).abs() <= 1 {
                        // A swordmaster's kick has its own script.
                        if sl.ssid == SSID_KNOCK_BACK && !a.has_shield() && scripted(SSID_SM_TACKLE) {
                            continue;
                        }
                        if sl.ssid == SSID_SHIELD_BASH && (fe.daze_turns > 0 || (fe.flags2 & FL2_IMM_DAZE) != 0) {
                            continue;
                        }
                        let sc = match sl.ssid {
                            SSID_PUNCTURE => (fe.body_arm as f32) - (fe.hp as f32) * 0.5,
                            SSID_DECAPITATE => (1.0 - fe.hp_pct()) * 100.0,
                            SSID_DISARM => if fe.disarm_turns == 0 { fe.dmg_max as f32 } else { -100.0 },
                            _ => 50.0 - (fe.mdef as f32),
                        };
                        if sc > bsc { bsc = sc; bt = fi as i16; }
                    }
                }
                if bt >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: eact, sub_op: esub, dest_tile: a.tile, target_uid: bt,
                        ap_cost: sap as i8, fat_cost: sfat as i8, aux_tile: if eact == EACT_CC_DEBUFF { si as i16 } else { -1 },
                    });
                }
            }
            SSID_SECONDARY_ATTACK if (sl.sec_flags as u16 & SEC_FL_LUNGE) != 0 && my_zoc == 0 && min_ed <= 2 && !a.is_rooted() => {
                // 2-hex gap-close Lunge
                let mut bt = -1i16;
                let mut bdst = -1i16;
                let mut bsc = -1e9f32;
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    if b.map.tile_dist(a.tile, fe.tile) == 2 {
                        for dir in 0..6 {
                            let mid = b.map.neighbors[a.tile as usize][dir];
                            if mid >= 0 && b.occ_actor[mid as usize] < 0 && b.map.static_blocked[mid as usize] == 0
                                && b.map.tile_dist(mid, fe.tile) == 1
                                && (b.map.levels[mid as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                                && (b.map.levels[mid as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
                            {
                                let sc = 80.0 - (fe.hp as f32) * 0.4;
                                if sc > bsc { bsc = sc; bt = fi as i16; bdst = mid; }
                            }
                        }
                    }
                }
                if bt >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_STEP_AND_ATTACK, sub_op: ESUB_LUNGE, dest_tile: bdst, target_uid: bt,
                        ap_cost: sap as i8, fat_cost: sfat as i8, aux_tile: -1,
                    });
                }
            }
            _ => {}
        }
    }
    }

    // 5e. Gen 90 EBC5 ③: Ranged & Goblin Turn-Level Combos (`Reload -> Shoot` & `Attack -> Retreat`, v5 whole-turn only!)
    if enable_v5_macros && !is_v6
        && ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0)
        && (a.flags & FL_IS_LOADED) == 0
        && a.ammo > 0
        && a.ap >= 7
        && my_zoc == 0
    {
        let is_gun = (a.flags2 & FL2_HAS_FIREARM) != 0;
        let rel_ap: i16 = if is_gun { 4 } else { 4 };
        let fire_ap: i16 = if is_gun { 3 } else { 3 };
        let rel_fat: i16 = if is_gun { 15 } else { 15 };
        let max_r = if is_gun { 2 } else { a.pri_max_r.max(6) as i32 };
        if a.ap >= rel_ap + fire_ap && (!a.uses_fatigue() || a.fat + rel_fat + 5 <= a.fat_max) {
            let mut bt = -1i16;
            let mut bsc = -1e9f32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, fe.tile);
                if d >= 1 && d <= max_r {
                    let sc = 90.0 - (fe.hp as f32) * 0.35 - (d as f32) * 5.0;
                    if sc > bsc { bsc = sc; bt = fi as i16; }
                }
            }
            if bt >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_ATTACK_RANGED, sub_op: ESUB_RELOAD_AND_SHOOT, dest_tile: a.tile, target_uid: bt,
                    ap_cost: (rel_ap + fire_ap) as i8, fat_cost: (rel_fat + 5) as i8, aux_tile: -1,
                });
            }
        }
    }
    if enable_v5_macros && !is_v6 && pri.is_ranged && has_usable_ammo(&a) && my_zoc == 0 && !a.is_rooted() && a.ap >= pri.ap_cost + 2 && min_ed <= 6 {
        let mut best_shot_t = -1i16;
        let mut best_shot_sc = -1e9f32;
        for &fi in &foes[..nf] {
            let fe = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, fe.tile);
            if d >= pri.min_r && d <= pri.max_r {
                let sc = 100.0 - (fe.hp as f32) * 0.35 - (fe.rdef as f32) * 1.1;
                if sc > best_shot_sc { best_shot_sc = sc; best_shot_t = fi as i16; }
            }
        }
        if best_shot_t >= 0 {
            let mut ret_t = a.tile;
            let mut rem_ap = a.ap - pri.ap_cost;
            let mut m_ap_tot = 0i16;
            let mut m_fat_tot = 0i16;
            let mut cur_d = min_ed;
            for _ in 0..2 {
                if rem_ap < 2 { break; }
                let mut nxt = -1i16;
                let mut nxt_ap = 0i16;
                let mut nxt_fat = 0i16;
                let mut nxt_d = cur_d;
                for dir in 0..6 {
                    let nb = b.map.neighbors[ret_t as usize][dir];
                    if nb < 0 || b.occ_actor[nb as usize] >= 0 || b.map.static_blocked[nb as usize] != 0 { continue; }
                    let dl = b.map.levels[nb as usize] - b.map.levels[ret_t as usize];
                    if dl.abs() > 1 { continue; }
                    let (sa, sf) = a.step_ap_fat(b.map.movement_key(nb as usize), dl);
                    if sa > rem_ap || (a.uses_fatigue() && a.fat + pri.fat_cost + m_fat_tot + sf > a.fat_max) { continue; }
                    if zoc_count_at(b, nb, side) > 0 { continue; }
                    let mut d = 99i32;
                    for &fi in &foes[..nf] { d = d.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                    if d > nxt_d {
                        nxt = nb; nxt_ap = sa; nxt_fat = sf; nxt_d = d;
                    }
                }
                if nxt < 0 { break; }
                ret_t = nxt;
                rem_ap -= nxt_ap;
                m_ap_tot += nxt_ap;
                m_fat_tot += nxt_fat;
                cur_d = nxt_d;
            }
            if ret_t != a.tile {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_STEP_AND_ATTACK, sub_op: ESUB_ATK_AND_RETREAT, dest_tile: ret_t, target_uid: best_shot_t,
                    ap_cost: (pri.ap_cost + m_ap_tot).min(120) as i8,
                    fat_cost: (pri.fat_cost + m_fat_tot).min(120) as i8,
                    aux_tile: a.tile,
                });
            }
        }
    }

    // 6. Zero-Dijkstra Fast Movement & Composite `Step + Attack` / `Step + Shieldwall` + Gen 90 Full-AP Flank & Retreat!
    if my_zoc == 0 && !a.is_rooted() && (a.effects & (EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE)) == 0 && a.ap >= 2 {
        let step_ap_fat_of = |from_t: i16, to_t: i16| -> (i16, i16) {
            let dl = b.map.levels[to_t as usize] - b.map.levels[from_t as usize];
            a.step_ap_fat(b.map.movement_key(to_t as usize), dl)
        };
        let can_step = |from_t: i16, to_t: i16| -> bool {
            to_t >= 0
                && b.occ_actor[to_t as usize] < 0
                && b.map.static_blocked[to_t as usize] == 0
                && (b.map.levels[to_t as usize] - b.map.levels[from_t as usize]).abs() <= 1
        };

        let mut best_adv_t = -1i16;
        let mut best_adv_ap = 0i16;
        let mut best_adv_fat = 0i16;
        let mut best_flank_t = -1i16;
        let mut best_flank_sc = -1e9f32;
        let mut best_flank_ap = 0i16;
        let mut best_flank_fat = 0i16;
        let mut best_ret_t = -1i16;
        let mut best_ret_ap = 0i16;
        let mut best_ret_fat = 0i16;
        let mut best_sa_t = -1i16;
        let mut best_sa_tgt = -1i16;
        let mut best_sa_sc = -1e9f32;
        let mut best_sa_ap = 0i8;
        let mut best_sa_fat = 0i8;
        let mut best_ssw_t = -1i16;
        let mut best_ssw_sc = -1e9f32;
        let mut best_ssw_ap = 0i8;
        let mut best_ssw_fat = 0i8;

        // Gen 87 Pillar 2: Ancient Skeleton phalanx / rear-pike formation prototype
        let is_skel = (a.flags & FL_SKELETON) != 0;
        let mut skel_form_t = -1i16;
        let mut skel_form_sc = -1e9f32;
        let mut skel_form_ap = 0i16;
        let mut skel_form_fat = 0i16;
        let mut best_srel_t = -1i16;
        let mut best_srel_ap = 0i8;
        let mut best_srel_fat = 0i8;
        let want_srel = enable_v5_macros
            && ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0)
            && (a.flags & FL_IS_LOADED) == 0
            && a.ammo > 0
            && a.ap >= 6;

        let nearest_foe_tile = b.actors[nearest_foe].tile;
        let has_hostile_spw = !crate::policy::is_spearwall_rusher_rs(&a)
            && foes[..nf].iter().any(|&fi| (b.actors[fi].effects & EFF_SPEARWALL) != 0);
        let want_sa = a.ap >= pri.ap_cost + 2 && (!pri.is_ranged || has_usable_ammo(&a));
        let want_ssw = can_sw && a.ap >= sw_ap + 2 && min_ed <= 6;

        // 6a. Fast 1-ring (+ best 1-tile 2-ring & 3-ring ranged expansion) evaluation for Step+Attack, Step+Reload, Step+Shieldwall, and Flank
        let mut cand_tiles = [-1i16; 18];
        let mut cand_aps = [0i16; 18];
        let mut cand_fats = [0i16; 18];
        let mut n_ct = 0usize;
        let mut ring1_best = -1i16;
        let mut ring1_ap = 0i16;
        let mut ring1_fat = 0i16;
        let mut ring1_d = 99i32;
        for dir in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][dir];
            if !can_step(a.tile, nb) { continue; }
            let (m_ap, m_fat) = step_ap_fat_of(a.tile, nb);
            if m_ap > a.ap || (a.uses_fatigue() && a.fat + m_fat > a.fat_max) { continue; }
            cand_tiles[n_ct] = nb;
            cand_aps[n_ct] = m_ap;
            cand_fats[n_ct] = m_fat;
            n_ct += 1;
            if a.ap - m_ap >= 2 && zoc_count_at(b, nb, side) == 0 {
                let spw_d_pen = if has_hostile_spw && crate::policy::adj_hostile_spearwall_count(b, nb, side) > 0 { 6 } else { 0 };
                let dn = b.map.tile_dist(nb, nearest_foe_tile) + spw_d_pen;
                if dn < ring1_d {
                    ring1_d = dn;
                    ring1_best = nb;
                    ring1_ap = m_ap;
                    ring1_fat = m_fat;
                }
            }
        }
        if (min_ed <= 5 || pri.is_ranged || want_srel) && a.ap >= 4 && ring1_best >= 0 {
            let mut ring2_best = -1i16;
            let mut ring2_ap = 0i16;
            let mut ring2_fat = 0i16;
            let mut ring2_d = ring1_d;
            for dir in 0..6 {
                if n_ct >= 14 { break; }
                let nb2 = b.map.neighbors[ring1_best as usize][dir];
                if nb2 == a.tile || !can_step(ring1_best, nb2) { continue; }
                let (s_ap, s_fat) = step_ap_fat_of(ring1_best, nb2);
                let ap2 = ring1_ap + s_ap;
                let fat2 = ring1_fat + s_fat;
                if ap2 > a.ap || (a.uses_fatigue() && a.fat + fat2 > a.fat_max) { continue; }
                let mut dup = false;
                for j in 0..n_ct { if cand_tiles[j] == nb2 { dup = true; break; } }
                if !dup {
                    cand_tiles[n_ct] = nb2;
                    cand_aps[n_ct] = ap2;
                    cand_fats[n_ct] = fat2;
                    n_ct += 1;
                    if pri.is_ranged && a.ap - ap2 >= pri.ap_cost + 2 && zoc_count_at(b, nb2, side) == 0 {
                        let d2 = b.map.tile_dist(nb2, nearest_foe_tile);
                        if d2 < ring2_d {
                            ring2_d = d2; ring2_best = nb2; ring2_ap = ap2; ring2_fat = fat2;
                        }
                    }
                }
            }
            // 3-step ranged perch expansion (covers 3-step Step + QuickShot / FireHandgonne / SlingStone!)
            if enable_v5_macros && pri.is_ranged && ring2_best >= 0 && n_ct < 18 {
                for dir in 0..6 {
                    if n_ct >= 18 { break; }
                    let nb3 = b.map.neighbors[ring2_best as usize][dir];
                    if nb3 == a.tile || !can_step(ring2_best, nb3) { continue; }
                    let (s_ap, s_fat) = step_ap_fat_of(ring2_best, nb3);
                    let ap3 = ring2_ap + s_ap;
                    let fat3 = ring2_fat + s_fat;
                    if ap3 + pri.ap_cost > a.ap || (a.uses_fatigue() && a.fat + fat3 + pri.fat_cost > a.fat_max) { continue; }
                    let mut dup = false;
                    for j in 0..n_ct { if cand_tiles[j] == nb3 { dup = true; break; } }
                    if !dup {
                        cand_tiles[n_ct] = nb3;
                        cand_aps[n_ct] = ap3;
                        cand_fats[n_ct] = fat3;
                        n_ct += 1;
                    }
                }
            }
        }

        for ci in 0..n_ct {
            let t = cand_tiles[ci];
            let m_ap = cand_aps[ci];
            let m_fat = cand_fats[ci];
            let ap_rem = a.ap - m_ap;
            let mut d_near = b.map.tile_dist(t, nearest_foe_tile);
            let mut near_ft_t = nearest_foe_tile;
            let mut best_local_foe: i16 = -1;
            let mut best_local_sc = -1e9f32;
            if min_ed <= 6 || pri.is_ranged || is_skel {
                d_near = 99;
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    let d = b.map.tile_dist(t, fe.tile);
                    if d < d_near {
                        d_near = d;
                        near_ft_t = fe.tile;
                    }
                    if want_sa && ap_rem >= pri.ap_cost
                        && (!a.uses_fatigue() || a.fat + m_fat + pri.fat_cost <= a.fat_max)
                        && d >= pri.min_r && d <= pri.max_r
                        && (pri.is_ranged || (b.map.levels[t as usize] - b.map.levels[fe.tile as usize]).abs() <= 1)
                    {
                        let sc = 100.0 - (fe.hp as f32) * 0.4 + if fe.is_ranged() || fe.is_chief() { 25.0 } else { 0.0 };
                        if sc > best_local_sc {
                            best_local_sc = sc;
                            best_local_foe = fi as i16;
                        }
                    }
                }
            }
            let elev = b.map.levels[t as usize] as f32;
            let dz = zoc_count_at(b, t, side) as f32;
            let spw_pen = if has_hostile_spw {
                (crate::policy::adj_hostile_spearwall_count(b, t, side) as f32) * 52.0
            } else {
                0.0
            };
            let mut adj_al = 0i32;
            let mut adj_sh_al = 0i32;
            let mut sh_in_front = false;
            for dir in 0..6 {
                let nb = b.map.neighbors[t as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if ou != uid && b.actors[ou].alive() && b.actors[ou].side == side {
                        adj_al += 1;
                        if b.actors[ou].has_shield() {
                            adj_sh_al += 1;
                            if is_skel && b.map.tile_dist(b.actors[ou].tile, near_ft_t) < d_near {
                                sh_in_front = true;
                            }
                        }
                    }
                }
            }
            if best_local_foe >= 0 && (!pri.is_ranged || dz == 0.0) {
                let pike_screen_b = if is_skel && !a.has_shield() && a.pri_max_r >= 2 && sh_in_front && dz == 0.0 { 28.0 } else { 0.0 };
                let sc = best_local_sc + elev * 10.0 - dz * 8.0 - spw_pen + (adj_al as f32) * 3.0 + pike_screen_b;
                if sc > best_sa_sc {
                    best_sa_sc = sc;
                    best_sa_t = t;
                    best_sa_tgt = best_local_foe;
                    best_sa_ap = (m_ap + pri.ap_cost).min(120) as i8;
                    best_sa_fat = (m_fat + pri.fat_cost).min(120) as i8;
                }
            }
            if want_srel && ap_rem >= 4 && dz == 0.0 && (!a.uses_fatigue() || a.fat + m_fat + 15 <= a.fat_max) {
                if best_srel_t < 0 || elev > b.map.levels[best_srel_t as usize] as f32 {
                    best_srel_t = t;
                    best_srel_ap = (m_ap + 4).min(120) as i8;
                    best_srel_fat = (m_fat + 15).min(120) as i8;
                }
            }
            if want_ssw && ap_rem >= sw_ap && d_near <= 4
                && (!a.uses_fatigue() || a.fat + m_fat + sw_fat <= a.fat_max)
            {
                let phalanx_b = if is_skel { (adj_sh_al as f32) * 18.0 } else { (adj_sh_al as f32) * 6.0 };
                let sc = (5 - d_near) as f32 * 12.0 + (adj_al as f32) * 8.0 + phalanx_b + elev * 8.0 - dz * 3.0 - spw_pen;
                if sc > best_ssw_sc {
                    best_ssw_sc = sc;
                    best_ssw_t = t;
                    best_ssw_ap = (m_ap + sw_ap).min(120) as i8;
                    best_ssw_fat = (m_fat + sw_fat).min(120) as i8;
                }
            }
            // Gen 87 Pillar 2: Ancient Skeleton phalanx shield-line & rear-pike 1-hex-behind-shield formation prototype
            if is_skel {
                let sf_sc = if a.has_shield() && adj_sh_al >= 1 && d_near <= 4 {
                    (adj_sh_al as f32) * 24.0 + (5 - d_near) as f32 * 8.0 + elev * 6.0 - spw_pen
                        + if ap_rem >= sw_ap { 10.0 } else { 0.0 }
                } else if !a.has_shield() && a.pri_max_r >= 2 && sh_in_front && dz == 0.0 && (2..=3).contains(&d_near) {
                    55.0 + if d_near == 2 { 25.0 } else { 0.0 } + elev * 6.0 - spw_pen
                } else {
                    -1e9
                };
                if sf_sc > skel_form_sc {
                    skel_form_sc = sf_sc;
                    skel_form_t = t;
                    skel_form_ap = m_ap;
                    skel_form_fat = m_fat;
                }
            }
            let flank_sc = elev * 14.0
                - spw_pen
                + if a.is_ranged() {
                    (6 - (d_near - 4).abs()) as f32 * 8.0 - dz * 25.0
                } else {
                    (if d_near == 1 { 18.0 } else { (4 - d_near) as f32 * 6.0 }) - dz * 8.0 + (adj_al as f32) * 3.0
                };
            if flank_sc > best_flank_sc {
                best_flank_sc = flank_sc;
                best_flank_t = t;
                best_flank_ap = m_ap;
                best_flank_fat = m_fat;
            }
        }

        // 6a-2. Gen 90/91 Wide Flank & Camp Cover / Short-Step Microsteps
        let mut wide_flank_t = -1i16;
        let mut wide_flank_ap = 0i16;
        let mut wide_flank_fat = 0i16;
        let mut wide_flank2_t = -1i16;
        let mut wide_flank2_ap = 0i16;
        let mut wide_flank2_fat = 0i16;
        let mut short_step_t = -1i16;
        let mut short_step_ap = 0i16;
        let mut short_step_fat = 0i16;
        let mut camp_cover_t = -1i16;
        let mut camp_cover_ap = 0i16;
        let mut camp_cover_fat = 0i16;
        if is_v6 {
            let mut best_short_sc = -1e9f32;
            let mut best_camp_sc = -1e9f32;
            for ci in 0..n_ct {
                let t = cand_tiles[ci];
                let dm = b.map.tile_dist(a.tile, t);
                let elev = b.map.levels[t as usize] as f32;
                let fc = if (t as usize) < b.map.fort_choke_cover.len() { b.map.fort_choke_cover[t as usize] } else { 0.0 };
                let dz = zoc_count_at(b, t, side) as f32;
                let dn = b.map.tile_dist(t, nearest_foe_tile);
                if dm <= 2 {
                    let spw_p = if has_hostile_spw { (crate::policy::adj_hostile_spearwall_count(b, t, side) as f32) * 45.0 } else { 0.0 };
                    let s_sc = ((min_ed - dn) as f32) * 14.0 + elev * 10.0 + fc * 18.0 - dz * 6.0 - spw_p;
                    if s_sc > best_short_sc {
                        best_short_sc = s_sc;
                        short_step_t = t;
                        short_step_ap = cand_aps[ci];
                        short_step_fat = cand_fats[ci];
                    }
                }
                if (b.is_camp || fc >= 0.40) && (fc >= 0.35 || elev > b.map.levels[a.tile as usize] as f32) {
                    let c_sc = fc * 45.0 + elev * 18.0 - dz * 12.0 - ((dn - 3).abs() as f32) * 3.0;
                    if c_sc > best_camp_sc {
                        best_camp_sc = c_sc;
                        camp_cover_t = t;
                        camp_cover_ap = cand_aps[ci];
                        camp_cover_fat = cand_fats[ci];
                    }
                }
            }
        }
        let max_walk_steps = if enable_v5_macros { ((a.ap / 2) as usize).clamp(2, 6) } else { 4 };
        let is_beast_flank = (a.flags & FL_BEAST) != 0;
        if enable_v5_macros
            && a.ap >= 4
            && nf > 0
            && (is_v6 || (is_beast_flank && (2..=8).contains(&min_ed)) || (3..=7).contains(&min_ed))
            && !a.is_ranged()
            && (a.flags & FL_HVT_CASTER) == 0
        {
            let mut frag_t: i16 = -1;
            let mut frag_best = -1e9f32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                let arm = fe.body_arm + fe.head_arm;
                let sc = if fe.is_ranged() || fe.is_chief() { 60.0 } else { 0.0 }
                    + (250 - arm.min(250)) as f32 * 0.25
                    - (b.map.tile_dist(a.tile, fe.tile) as f32) * 4.0;
                if sc > frag_best {
                    frag_best = sc;
                    frag_t = fe.tile;
                }
            }
            if frag_t >= 0 {
                let fx = b.map.pos_x[frag_t as usize] as f32;
                let fy = b.map.pos_y[frag_t as usize] as f32;
                let ax = b.map.pos_x[a.tile as usize] as f32;
                let ay = b.map.pos_y[a.tile as usize] as f32;
                let vx = fx - ax;
                let vy = fy - ay;
                let flank_steps = max_walk_steps.min(if is_v6 { 6 } else { 5 });
                let primary_sign = if (uid & 1) == 0 { 1.0f32 } else { -1.0f32 };
                for &side_sign in &[primary_sign, -primary_sign] {
                    let mut cur = a.tile;
                    let mut prev_f = -1i16;
                    let mut ap_u = 0i16;
                    let mut fat_u = 0i16;
                    for st in 0..flank_steps {
                        let check_zoc = (st as i32) + 2 >= min_ed;
                        if check_zoc && cur != a.tile && zoc_count_at(b, cur, side) > 0 { break; }
                        let cur_df = b.map.tile_dist(cur, frag_t);
                        let mut nxt = -1i16;
                        let mut nxt_ap = 0i16;
                        let mut nxt_fat = 0i16;
                        let mut nxt_sc = -1e9f32;
                        for dir in 0..6 {
                            let nb = b.map.neighbors[cur as usize][dir];
                            if nb == a.tile || nb == prev_f || !can_step(cur, nb) { continue; }
                            let (sa, sf) = step_ap_fat_of(cur, nb);
                            if ap_u + sa > a.ap || (a.uses_fatigue() && a.fat + fat_u + sf > a.fat_max) { continue; }
                            let df = b.map.tile_dist(nb, frag_t);
                            let nz = if check_zoc || df <= 2 { zoc_count_at(b, nb, side) } else { 0 };
                            if nz > 0 && df > 1 { continue; }
                            let nx = b.map.pos_x[nb as usize] as f32;
                            let ny = b.map.pos_y[nb as usize] as f32;
                            let cross = vx * (ny - ay) - vy * (nx - ax);
                            let side_b = (cross * side_sign).clamp(-8.0, 8.0) * 1.6;
                            let spw_p = if is_v6 && has_hostile_spw {
                                (crate::policy::adj_hostile_spearwall_count(b, nb, side) as f32) * 35.0
                            } else {
                                0.0
                            };
                            let sc = (cur_df - df) as f32 * 12.0 + side_b - (nz as f32) * 12.0 - spw_p + (b.map.levels[nb as usize] as f32) * 4.0 - (sa as f32) * 1.0;
                            if sc > nxt_sc {
                                nxt_sc = sc;
                                nxt = nb;
                                nxt_ap = sa;
                                nxt_fat = sf;
                            }
                        }
                        if nxt < 0 { break; }
                        prev_f = cur;
                        cur = nxt;
                        ap_u += nxt_ap;
                        fat_u += nxt_fat;
                    }
                    if cur != a.tile {
                        if wide_flank_t < 0 {
                            wide_flank_t = cur;
                            wide_flank_ap = ap_u;
                            wide_flank_fat = fat_u;
                            if !is_v6 {
                                break;
                            }
                        } else if cur != wide_flank_t {
                            wide_flank2_t = cur;
                            wide_flank2_ap = ap_u;
                            wide_flank2_fat = fat_u;
                        }
                    }
                }
            }
        }

        // 6b. Fast greedy multi-step Advance walk toward nearest foe (up to full AP `max_walk_steps`)
        let is_caster_or_ghost = (a.flags & FL_HVT_CASTER) != 0 || (a.flags2 & FL2_IS_ENEMY_GHOST) != 0;
        let is_ammo_ranged_or_caster = (a.is_ranged() && has_usable_ammo(&a)) || is_caster_or_ghost;
        let allow_adv_walk = !enable_v5_macros
            || !is_ammo_ranged_or_caster
            || min_ed > (pri.max_r.max(5) as i32)
            || (is_v6 && min_ed >= 3);
        let adv_stop_d = if enable_v5_macros && is_ammo_ranged_or_caster {
            pri.max_r.max(4) as i32
        } else {
            1
        };
        if allow_adv_walk {
            let mut adv_tgt_tile = nearest_foe_tile;
            if has_hostile_spw && (b.actors[nearest_foe].effects & EFF_SPEARWALL) != 0 {
                let mut best_non_spw_d = min_ed + 4;
                for &fi in &foes[..nf] {
                    if (b.actors[fi].effects & EFF_SPEARWALL) == 0 {
                        let d_ns = b.map.tile_dist(a.tile, b.actors[fi].tile);
                        if d_ns < best_non_spw_d {
                            best_non_spw_d = d_ns;
                            adv_tgt_tile = b.actors[fi].tile;
                        }
                    }
                }
            }
            let mut cur = a.tile;
            let mut prev_t = -1i16;
            let mut ap_used = 0i16;
            let mut fat_used = 0i16;
            let mut cur_d = b.map.tile_dist(cur, adv_tgt_tile);
            for _ in 0..max_walk_steps {
                if cur_d <= adv_stop_d { break; }
                if zoc_count_at(b, cur, side) > 0 && cur != a.tile { break; }
                let mut nxt = -1i16;
                let mut nxt_ap = 0i16;
                let mut nxt_fat = 0i16;
                let mut nxt_sc = -1e9f32;
                let mut nxt_d = cur_d;
                for dir in 0..6 {
                    let nb = b.map.neighbors[cur as usize][dir];
                    if nb == a.tile || nb == prev_t || !can_step(cur, nb) { continue; }
                    let (sa, sf) = step_ap_fat_of(cur, nb);
                    if ap_used + sa > a.ap || (a.uses_fatigue() && a.fat + fat_used + sf > a.fat_max) { continue; }
                    let d = b.map.tile_dist(nb, adv_tgt_tile);
                    if d >= cur_d && !has_hostile_spw { continue; }
                    if d > cur_d { continue; }
                    let adv_spw_pen = if has_hostile_spw {
                        (crate::policy::adj_hostile_spearwall_count(b, nb, side) as f32) * 52.0
                    } else {
                        0.0
                    };
                    if has_hostile_spw && d == cur_d && adv_spw_pen > 0.0 { continue; }
                    let sc = (cur_d - d) as f32 * 14.0 + (b.map.levels[nb as usize] as f32) * 4.0 - adv_spw_pen - (sa as f32) * 1.5;
                    if sc > nxt_sc {
                        nxt_sc = sc;
                        nxt = nb;
                        nxt_ap = sa;
                        nxt_fat = sf;
                        nxt_d = d;
                    }
                }
                if nxt < 0 { break; }
                prev_t = cur;
                cur = nxt;
                ap_used += nxt_ap;
                fat_used += nxt_fat;
                cur_d = nxt_d;
            }
            if cur != a.tile {
                best_adv_t = cur;
                best_adv_ap = ap_used;
                best_adv_fat = fat_used;
            }
        }

        // 6c. Full-AP Retreat / Caster-Ranged-Fleeing Safe Escape (`up to max_walk_steps`)
        let has_melee_allies = (0..b.n_actors).any(|j| {
            j != uid && b.actors[j].alive() && !b.actors[j].non_combatant()
                && b.actors[j].side == side && !b.actors[j].is_ranged()
                && (b.actors[j].flags & FL_HVT_CASTER) == 0 && (b.actors[j].flags2 & FL2_IS_ENEMY_GHOST) == 0
        });
        let allow_kite = a.hp_pct() < 0.55 || a.morale <= MORALE_BREAKING
            || ((a.is_ranged() || is_caster_or_ghost) && (has_melee_allies || b.round <= 18))
            || (is_v6 && (b.is_camp || a.hp_pct() < 0.78));
        if allow_kite {
            let mut cur = a.tile;
            let mut prev_r = -1i16;
            let mut ap_used = 0i16;
            let mut fat_used = 0i16;
            let mut cur_d = min_ed;
            let want_band = (is_caster_or_ghost || a.is_ranged()) && a.morale > MORALE_BREAKING;
            let target_band_lo = if (a.flags2 & FL2_IS_ENEMY_GHOST) != 0 { 3 } else { 4 };
            let target_band_hi = if (a.flags2 & FL2_IS_ENEMY_GHOST) != 0 { 4 } else { 6 };
            let ret_steps = if a.morale <= MORALE_BREAKING { max_walk_steps } else { max_walk_steps.min(4) };
            for _ in 0..ret_steps {
                let mut nxt = -1i16;
                let mut nxt_ap = 0i16;
                let mut nxt_fat = 0i16;
                let mut nxt_sc = -1e9f32;
                let mut nxt_d = cur_d;
                for dir in 0..6 {
                    let nb = b.map.neighbors[cur as usize][dir];
                    if nb == a.tile || nb == prev_r || !can_step(cur, nb) { continue; }
                    let (sa, sf) = step_ap_fat_of(cur, nb);
                    if ap_used + sa > a.ap || (a.uses_fatigue() && a.fat + fat_used + sf > a.fat_max) { continue; }
                    if cur_d <= 3 && zoc_count_at(b, nb, side) > 0 { continue; }
                    let d = if nf <= 4 {
                        let mut dm = 99i32;
                        for &fi in &foes[..nf] { dm = dm.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                        dm
                    } else {
                        b.map.tile_dist(nb, nearest_foe_tile)
                    };
                    let sc = if want_band {
                        let dist_pen = if d < target_band_lo {
                            (target_band_lo - d) as f32 * 14.0
                        } else if d > target_band_hi {
                            (d - target_band_hi) as f32 * 7.0
                        } else {
                            0.0
                        };
                        let cur_pen = if cur_d < target_band_lo {
                            (target_band_lo - cur_d) as f32 * 14.0
                        } else if cur_d > target_band_hi {
                            (cur_d - target_band_hi) as f32 * 7.0
                        } else {
                            0.0
                        };
                        if dist_pen > cur_pen && d <= cur_d { continue; }
                        (cur_pen - dist_pen) + (b.map.levels[nb as usize] as f32) * 4.0
                    } else {
                        if d <= cur_d { continue; }
                        (d - cur_d) as f32 * 10.0 + (b.map.levels[nb as usize] as f32) * 4.0
                    };
                    if sc > nxt_sc {
                        nxt_sc = sc;
                        nxt = nb;
                        nxt_ap = sa;
                        nxt_fat = sf;
                        nxt_d = d;
                    }
                }
                if nxt < 0 { break; }
                prev_r = cur;
                cur = nxt;
                ap_used += nxt_ap;
                fat_used += nxt_fat;
                cur_d = nxt_d;
            }
            if cur != a.tile {
                best_ret_t = cur;
                best_ret_ap = ap_used;
                best_ret_fat = fat_used;
            }
        }

        if !is_v6 {
            if best_sa_t >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_STEP_AND_ATTACK, sub_op: ESUB_NONE, dest_tile: best_sa_t, target_uid: best_sa_tgt,
                    ap_cost: best_sa_ap, fat_cost: best_sa_fat, aux_tile: -1,
                });
            }
            if best_srel_t >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_HANDGONNE_MORTAR, sub_op: ESUB_STEP_AND_RELOAD, dest_tile: best_srel_t, target_uid: -1,
                    ap_cost: best_srel_ap, fat_cost: best_srel_fat, aux_tile: -1,
                });
            }
            if best_ssw_t >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_STEP_AND_SHIELDWALL, sub_op: ESUB_NONE, dest_tile: best_ssw_t, target_uid: -1,
                    ap_cost: best_ssw_ap, fat_cost: best_ssw_fat, aux_tile: -1,
                });
            }
        }
        let mut skel_emitted_as_ssw = false;
        if !is_v6
            && skel_form_t >= 0
            && a.has_shield()
            && can_sw
            && skel_form_ap + sw_ap <= a.ap
            && (!a.uses_fatigue() || a.fat + skel_form_fat + sw_fat <= a.fat_max)
        {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_STEP_AND_SHIELDWALL, sub_op: ESUB_NONE, dest_tile: skel_form_t, target_uid: -1,
                ap_cost: (skel_form_ap + sw_ap).min(120) as i8, fat_cost: (skel_form_fat + sw_fat).min(120) as i8, aux_tile: -1,
            });
            skel_emitted_as_ssw = true;
        }
        // Pure movement pool:
        // - v5: lean (1 Adv + <=1 Flank + <=1 Ret)
        // - v6: spatially separated (tile_dist >= 2) canonical <=3 pure moves (Advance + 1 distinct Flank/CampCover + Retreat)
        if is_v6 {
            let (adv_t, adv_ap, adv_fat) = if best_adv_t >= 0 {
                (best_adv_t, best_adv_ap, best_adv_fat)
            } else if best_sa_t >= 0 {
                (best_sa_t, (best_sa_ap as i16 - pri.ap_cost).max(2), (best_sa_fat as i16 - pri.fat_cost).max(0))
            } else {
                (short_step_t, short_step_ap, short_step_fat)
            };
            if adv_t >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_MOVE_ADVANCE, sub_op: ESUB_NONE, dest_tile: adv_t, target_uid: nearest_foe as i16,
                    ap_cost: adv_ap.min(120) as i8, fat_cost: adv_fat.min(120) as i8, aux_tile: -1,
                });
            }
            let sep_from = |t: i16, ref_t: i16, min_sep: i32| -> bool {
                t >= 0 && (ref_t < 0 || b.map.tile_dist(t, ref_t) >= min_sep)
            };
            let flk_candidates: [(i16, i16, i16); 5] = [
                (if b.is_camp { camp_cover_t } else { -1 }, camp_cover_ap, camp_cover_fat),
                (if is_skel { skel_form_t } else { -1 }, skel_form_ap, skel_form_fat),
                (wide_flank_t, wide_flank_ap, wide_flank_fat),
                (wide_flank2_t, wide_flank2_ap, wide_flank2_fat),
                (best_flank_t, best_flank_ap, best_flank_fat),
            ];
            let mut flk_t = -1i16;
            let mut flk_ap = 0i16;
            let mut flk_fat = 0i16;
            for &(ct, cap_m, cfat_m) in &flk_candidates {
                if sep_from(ct, adv_t, 2) {
                    flk_t = ct;
                    flk_ap = cap_m;
                    flk_fat = cfat_m;
                    break;
                }
            }
            if flk_t >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_MOVE_FLANK, sub_op: ESUB_NONE, dest_tile: flk_t, target_uid: nearest_foe as i16,
                    ap_cost: flk_ap.min(120) as i8, fat_cost: flk_fat.min(120) as i8, aux_tile: -1,
                });
            }
            if best_ret_t >= 0 && sep_from(best_ret_t, adv_t, 2) && sep_from(best_ret_t, flk_t, 2) {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_MOVE_RETREAT, sub_op: ESUB_NONE, dest_tile: best_ret_t, target_uid: -1,
                    ap_cost: best_ret_ap.min(120) as i8, fat_cost: best_ret_fat.min(120) as i8, aux_tile: -1,
                });
            }
        } else {
            if best_adv_t >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_MOVE_ADVANCE, sub_op: ESUB_NONE, dest_tile: best_adv_t, target_uid: nearest_foe as i16,
                    ap_cost: best_adv_ap.min(120) as i8, fat_cost: best_adv_fat.min(120) as i8, aux_tile: -1,
                });
            }
            let (flank_t, flank_ap, flank_fat) = if enable_v5_macros {
                if skel_form_t >= 0 && !skel_emitted_as_ssw && skel_form_t != best_adv_t {
                    (skel_form_t, skel_form_ap, skel_form_fat)
                } else if a.is_ranged()
                    && best_flank_t >= 0
                    && best_flank_t != best_adv_t
                    && best_flank_t != best_ret_t
                {
                    (best_flank_t, best_flank_ap, best_flank_fat)
                } else if (a.flags & FL_BEAST) != 0
                    && wide_flank_t >= 0
                    && wide_flank_t != best_adv_t
                {
                    (wide_flank_t, wide_flank_ap, wide_flank_fat)
                } else {
                    (-1i16, 0i16, 0i16)
                }
            } else if skel_form_t >= 0 && !skel_emitted_as_ssw && skel_form_t != best_adv_t {
                (skel_form_t, skel_form_ap, skel_form_fat)
            } else if best_flank_t >= 0 && best_flank_t != best_adv_t {
                (best_flank_t, best_flank_ap, best_flank_fat)
            } else {
                (-1i16, 0i16, 0i16)
            };
            if flank_t >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_MOVE_FLANK, sub_op: ESUB_NONE, dest_tile: flank_t, target_uid: nearest_foe as i16,
                    ap_cost: flank_ap.min(120) as i8, fat_cost: flank_fat.min(120) as i8, aux_tile: -1,
                });
            }
            if best_ret_t >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_MOVE_RETREAT, sub_op: ESUB_NONE, dest_tile: best_ret_t, target_uid: -1,
                    ap_cost: best_ret_ap.min(120) as i8, fat_cost: best_ret_fat.min(120) as i8, aux_tile: -1,
                });
            }
        }
    }

    // 7. Recover if legal and fatigued
    if can_use_recover(&a) && a.fat * 2 >= a.fat_max {
        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
            act_type: EACT_RECOVER_OR_BREAK, sub_op: ESUB_RECOVER, dest_tile: a.tile, target_uid: -1,
            ap_cost: a.ap as i8, fat_cost: 0, aux_tile: -1,
        });
    }

    // 8. Wait / End Turn always available as fallback (uses full MAX_EBC_CANDS cap in v6 so it is guaranteed present!)
    push_ebc_dedup_cap(&mut out, &mut n, if enable_v5_macros { MAX_EBC_CANDS } else { 16 }, EnemyBcCand {
        act_type: EACT_WAIT_OR_PASS,
        sub_op: if a.wait_spent == 0 { ESUB_WAIT } else { ESUB_NONE },
        dest_tile: a.tile,
        target_uid: -1,
        ap_cost: 0,
        fat_cost: 0,
        aux_tile: -1,
    });

    (out, n)
}
