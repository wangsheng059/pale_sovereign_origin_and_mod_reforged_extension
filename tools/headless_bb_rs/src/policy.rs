//! Fast Rust tactical policies (VanillaReforged enemy + Gen75 + R1/R2/R3 Coordinated Regimes + Atomic Candidates).

use crate::combat::*;
use crate::hex::{compute_reachable, has_los, zoc_count_at};
use crate::state::*;

pub const REGIME_DEFAULT: u8 = 0;
pub const REGIME_COVER_SCREEN: u8 = 1;
pub const REGIME_AGGRESSIVE_HVT: u8 = 2;
pub const REGIME_COUNTER_CONTROL: u8 = 3;

/// Atomic candidate action representation for Phase D Ranking Network & Plan B IS-MCTS.
#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub struct CandidateAction {
    pub kind: u8, // 0=base, 1=wait, 2=recover, 3=indom, 4=adren, 5=shieldwall, 6=net, 7=disarm, 8=stun, 9=push, 10=attack_alt, 11=decap, 12=take_aim, 13=aimed_shot, 14=rotation, 15=move_cover, 16=move_adv
    pub dest_tile: i16,
    pub target_uid: i16,
    pub prio_q: i16,
}

#[inline]
pub fn enemy_threat_score(e: &FlatActor) -> f32 {
    let mut sc = 10.0f32;
    if (e.effects & EFF_CHAMPION) != 0 { sc += 45.0; }
    if (e.flags & FL_HVT_CASTER) != 0 { sc += 55.0; }
    else if e.is_ranged() { sc += 30.0; }
    else if (e.flags & FL_HVT_ELITE) != 0 { sc += 42.0; }
    else if e.is_2h() { sc += 24.0; }
    if e.morale == MORALE_FLEEING { sc *= 0.25; }
    if e.is_stunned() || e.disarm_turns > 0 { sc *= 0.45; }
    sc
}

#[inline]
pub fn has_usable_ammo(a: &FlatActor) -> bool {
    if !a.is_ranged() {
        return true;
    }
    if (a.flags & FL_IS_XBOW) != 0 {
        (a.flags & FL_IS_LOADED) != 0
    } else {
        a.ammo > 0
    }
}

/// Execute one step of an actor under `regime` (`0=default`, `1=cover_screen`, `2=aggressive_hvt`, `3=counter_control`).
/// Returns `0=END`, `1=ACTED_CONTINUE`, `2=WAIT`.
pub fn step_actor_regime(b: &mut FlatBattleState, uid: usize, regime: u8) -> u8 {
    let a = b.actors[uid];
    if !a.alive() || a.ap < 2 {
        return 0;
    }
    let side = a.side;
    let my_zoc = zoc_count_at(b, a.tile, side);

    // 1. Break free from Net / Root / Web
    if a.is_rooted() && a.ap >= 4 && (!a.uses_fatigue() || a.fat + 15 <= a.fat_max) {
        // Defer break_free if adjacent melee enemy can be killed or ranged can shoot safely
        let defer = my_zoc == 0 && a.is_ranged() && has_usable_ammo(&a);
        if !defer {
            b.actors[uid].ap -= 4;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + 15).min(b.actors[uid].fat_max);
            }
            let mut adj_h = 0i32;
            for d in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][d];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if b.actors[ou].alive() && b.actors[ou].side == side && !b.actors[ou].is_rooted() && !b.actors[ou].is_stunned() {
                        adj_h += 15;
                    }
                }
            }
            let chance = (a.effective_msk() - 10 + adj_h).clamp(15, 95);
            if b.rng.randint(1, 100) <= chance {
                b.actors[uid].effects &= !(EFF_NET | EFF_ROOTED | EFF_WEB);
            }
            return 1;
        }
    }

    // 2. Collect visible enemies
    let mut foes = [0usize; MAX_ACTORS];
    let mut nf = 0usize;
    let mut n_ranged_foes = 0usize;
    let mut has_necro = false;
    let mut min_ed = 99i32;
    for i in 0..b.n_actors {
        let e = &b.actors[i];
        if e.alive() && !e.non_combatant() && e.side != side {
            foes[nf] = i;
            nf += 1;
            if e.is_ranged() && e.morale != MORALE_FLEEING {
                n_ranged_foes += 1;
            }
            if (e.skills & SK_RAISE_UNDEAD) != 0 {
                has_necro = true;
            }
            let d = b.map.tile_dist(a.tile, e.tile);
            if d < min_ed {
                min_ed = d;
            }
        }
    }
    if nf == 0 {
        return 0;
    }

    // 3. Reload crossbow when unloaded & safe
    if (a.flags & FL_IS_XBOW) != 0 && (a.flags & FL_IS_LOADED) == 0 && (a.skills & SK_RELOAD) != 0 && my_zoc == 0 {
        if a.ap >= 4 && (!a.uses_fatigue() || a.fat + 15 <= a.fat_max) {
            b.actors[uid].ap -= 4;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + 15).min(b.actors[uid].fat_max);
            }
            b.actors[uid].flags |= FL_IS_LOADED;
            b.actors[uid].used_skill = 1;
            return 1;
        }
    }

    // 4. Legal Reforged Recover at high fatigue (>= 62%) on non-default regimes (or >= 72% default)
    let rec_thr = if regime == REGIME_DEFAULT { 0.72 } else { 0.62 };
    if can_use_recover(&a) && (a.fat as f32) >= (a.fat_max as f32) * rec_thr && !a.is_chief() {
        if execute_recover(&mut b.actors[uid]) {
            return 0;
        }
    }

    // 5. Special beast / caster skills (Webknecht web, Unhold fling_back, Necromancer raise_undead)
    if (a.skills & SK_WEB) != 0 && my_zoc >= 1 && a.ap >= 4 {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0 {
                b.actors[uid].ap -= 4;
                b.actors[uid].used_skill = 1;
                b.actors[fi].effects |= EFF_WEB;
                return 1;
            }
        }
    }
    if (a.skills & SK_RAISE_UNDEAD) != 0 && a.ap >= 5 && b.n_actors < MAX_ACTORS {
        for t in 0..b.map.n_tiles {
            if b.corpse_tile[t] != 0 && b.occ_actor[t] < 0 && b.map.tile_dist(a.tile, t as i16) <= 9 {
                b.corpse_tile[t] = 0;
                b.actors[uid].ap -= 5;
                b.actors[uid].used_skill = 1;
                let nu = b.n_actors;
                let mut z = FlatActor::default();
                z.uid = nu as u16;
                z.side = side;
                z.orig_side = side;
                z.tile = t as i16;
                z.flags = FL_ALIVE | FL_UNDEAD | FL_IS_ZOMBIE | FL_SUMMON;
                z.skills = SK_PRIMARY_MELEE;
                z.hp_max = 95;
                z.hp = 95;
                z.msk = 58;
                z.r1_msk_unbaked = 58.0;
                z.mdef = 4;
                z.r1_mdef_unbaked = 4.0;
                z.dmg_min = 35;
                z.dmg_max = 50;
                z.pri_ap = 4;
                z.pri_fat = 8;
                b.actors[nu] = z;
                b.occ_actor[t] = nu as i16;
                b.push_tq(nu as u16);
                b.n_actors += 1;
                return 1;
            }
        }
    }
    // Pale Chief adjacent summon (strictly MaxRange == 1 per pale_summon_undead.nut!)
    if a.is_chief() && b.n_actors < MAX_ACTORS && a.ap >= 4 && ((a.skills & SK_SUMMON_SKEL) != 0 && b.skel_free > 0 || (a.skills & SK_SUMMON_ZOMBIE) != 0 && b.zombie_free > 0) {
        let mut best_st: i16 = -1;
        let mut best_ed = 99i32;
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                let mut nd = 99;
                for &fi in &foes[..nf] {
                    nd = nd.min(b.map.tile_dist(nb, b.actors[fi].tile));
                }
                if nd < best_ed {
                    best_ed = nd;
                    best_st = nb;
                }
            }
        }
        if best_st >= 0 {
            let is_skel = (a.skills & SK_SUMMON_SKEL) != 0 && b.skel_free > 0;
            if is_skel { b.skel_free -= 1; } else { b.zombie_free -= 1; }
            b.actors[uid].ap -= 4;
            b.actors[uid].used_skill = 1;
            let nu = b.n_actors;
            let mut m = FlatActor::default();
            m.uid = nu as u16;
            m.side = side;
            m.orig_side = side;
            m.tile = best_st;
            m.flags = FL_ALIVE | FL_UNDEAD | FL_SUMMON | if is_skel { FL_SKELETON | FL_HAS_SHIELD } else { FL_IS_ZOMBIE };
            m.morale = MORALE_IGNORE;
            m.hp_max = if is_skel { 75 } else { 115 };
            m.hp = m.hp_max;
            m.body_arm_max = if is_skel { 120 } else { 70 };
            m.body_arm = m.body_arm_max;
            m.head_arm_max = if is_skel { 105 } else { 60 };
            m.head_arm = m.head_arm_max;
            m.msk = 60;
            m.r1_msk_unbaked = 60.0;
            m.mdef = if is_skel { 14 } else { 6 };
            m.r1_mdef_unbaked = m.mdef as f32;
            m.rdef = 10;
            m.r1_rdef_unbaked = 10.0;
            if is_skel { m.sh_cond = 32; m.sh_mdef = 15; m.sh_rdef = 15; m.r1_sh_mdef = 15; m.r1_sh_rdef = 15; m.r1_mdef_unbaked += 15.0; }
            m.dmg_min = 34;
            m.dmg_max = 50;
            m.pri_ap = 4;
            m.pri_fat = 8;
            m.skills = SK_PRIMARY_MELEE | if is_skel { SK_SHIELDWALL } else { 0 };
            b.actors[nu] = m;
            b.occ_actor[best_st as usize] = nu as i16;
            b.push_tq(nu as u16);
            b.n_actors += 1;
            return 1;
        }
    }
    // Pale Corpse Explosion on corpse adjacent to >= 1 enemy
    if (a.skills & SK_CORPSE_EXP) != 0 && a.ap >= 5 && (!a.uses_fatigue() || a.fat + 22 <= a.fat_max) {
        let mut best_ct: i16 = -1;
        let mut best_hits = 0i32;
        for t in 0..b.map.n_tiles {
            if b.corpse_tile[t] != 0 && b.map.tile_dist(a.tile, t as i16) <= 6 {
                let mut eh = 0i32;
                let mut ah = 0i32;
                for i in 0..b.n_actors {
                    if b.actors[i].alive() && b.map.tile_dist(t as i16, b.actors[i].tile) <= 1 {
                        if b.actors[i].side != side { eh += 1; } else if !b.actors[i].is_summon() { ah += 1; }
                    }
                }
                if eh >= 2 && ah == 0 && eh > best_hits {
                    best_hits = eh;
                    best_ct = t as i16;
                }
            }
        }
        if best_ct >= 0 {
            b.corpse_tile[best_ct as usize] = 0;
            b.actors[uid].ap -= 5;
            if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 22).min(b.actors[uid].fat_max); }
            b.actors[uid].used_skill = 1;
            for i in 0..b.n_actors {
                if b.actors[i].alive() && b.actors[i].side != side && b.map.tile_dist(best_ct, b.actors[i].tile) <= 1 {
                    let dmg = b.rng.randint(32, 48);
                    b.actors[i].hp -= dmg as i16;
                    b.p_dmg += dmg;
                    if b.actors[i].hp <= 0 {
                        on_actor_killed(b, Some(uid), i, false);
                    }
                }
            }
            return 1;
        }
    }

    // 6. Regime-specific high-leverage coordination (100% public, faction-agnostic!)
    if side == 0 && regime == REGIME_COVER_SCREEN && b.round <= 2 && n_ranged_foes >= 2 {
        // Unshielded melee/backliners pull back out of R1 bow kill box; Shieldbearers Shieldwall!
        if b.round == 1 && !a.has_shield() && !a.is_lich() && my_zoc == 0 && !a.is_rooted() && a.tiles_moved == 0 {
            let mut cur_min_r = 99;
            for &fi in &foes[..nf] {
                if b.actors[fi].is_ranged() {
                    cur_min_r = cur_min_r.min(b.map.tile_dist(a.tile, b.actors[fi].tile));
                }
            }
            if cur_min_r <= 9 {
                let ap_bud = if a.is_ranged() { (a.ap - 4).max(0) } else { a.ap };
                let rg = compute_reachable(b, uid, ap_bud);
                let mut best_t: i16 = -1;
                let mut best_sc = -1e9f32;
                for ri in 0..rg.n_reach {
                    let t = rg.reachable[ri];
                    if zoc_count_at(b, t, side) > 0 { continue; }
                    let mut nr = 99;
                    for &fi in &foes[..nf] {
                        if b.actors[fi].is_ranged() {
                            nr = nr.min(b.map.tile_dist(t, b.actors[fi].tile));
                        }
                    }
                    if nr >= cur_min_r + 2 {
                        let sc = ((nr - cur_min_r) as f32) * 20.0 + (b.map.levels[t as usize] as f32) * 6.0;
                        if sc > best_sc {
                            best_sc = sc;
                            best_t = t;
                        }
                    }
                }
                if best_t >= 0 {
                    let bu = best_t as usize;
                    if move_actor(b, uid, best_t, rg.best_ap[bu], rg.best_fat[bu], rg.best_steps[bu]) {
                        return 1;
                    }
                }
            }
        }
        if a.has_shield() && (a.skills & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0 && a.ap >= 4 && (!a.uses_fatigue() || a.fat + 20 <= a.fat_max) {
            b.actors[uid].ap -= 4;
            if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 20).min(b.actors[uid].fat_max); }
            b.actors[uid].used_skill = 1;
            b.actors[uid].effects |= EFF_SHIELDWALL;
            return 1;
        }
    }

    if side == 0 && regime == REGIME_COUNTER_CONTROL {
        // (a) Proactive Throw Net on high-threat melee within range 1..2 (Reforged 5 AP, r<=2)
        if (a.skills & SK_THROW_NET) != 0 || (a.flags & FL_BAG_NET) != 0 {
            let sw_ap = if (a.skills & SK_THROW_NET) != 0 { 0 } else { quick_hands_swap_ap(&a, false, false) };
            if a.ap >= sw_ap + 5 && (!a.uses_fatigue() || a.fat + 15 <= a.fat_max) {
                let mut best_nt: Option<usize> = None;
                let mut best_ns = 0.0f32;
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    if !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0 && (e.flags & FL_HVT_ELITE) != 0 && !e.is_ranged() {
                        let d = b.map.tile_dist(a.tile, e.tile);
                        if d >= 1 && d <= 2 {
                            let s = enemy_threat_score(e);
                            if s > best_ns { best_ns = s; best_nt = Some(fi); }
                        }
                    }
                }
                if let Some(ti) = best_nt {
                    if sw_ap == 0 && (a.skills & SK_THROW_NET) == 0 {
                        b.actors[uid].quick_hands_spent = 1;
                    }
                    b.actors[uid].ap -= sw_ap + 5;
                    if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 15).min(b.actors[uid].fat_max); }
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].skills &= !SK_THROW_NET;
                    b.actors[uid].flags &= !FL_BAG_NET;
                    b.actors[ti].effects |= EFF_NET;
                    return 1;
                }
            }
        }
        // (b) Proactive Stun (`strike_down`/`knock_out`) or Whip `disarm` on high-threat melee
        if (a.skills & SK_STUN) != 0 {
            let ap_st = if a.is_2h() { 6 } else { 4 };
            if a.ap >= ap_st && (!a.uses_fatigue() || a.fat + 25 <= a.fat_max) {
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    if (e.flags & FL_HVT_ELITE) != 0 && !e.is_stunned() && (e.flags & FL_IMM_STUN) == 0 && (e.effects & EFF_INDOMITABLE) == 0 && b.map.tile_dist(a.tile, e.tile) == 1 {
                        let mut p = AttackProfile::primary_of(&a);
                        p.is_stun = true;
                        p.ap_cost = ap_st;
                        p.fat_cost = 25;
                        p.dmg_mult = 0.50;
                        execute_attack(b, uid, fi, &p);
                        return 1;
                    }
                }
            }
        }
        // (c) Disciplined R1-R2 counter-charge `Wait` for unengaged heavy melee (`is_2h` or heavy armor >= 140)
        if b.round <= 2 && a.wait_spent == 0 && my_zoc == 0 && !a.is_ranged() && !a.is_chief() && !a.has_shield()
            && (a.is_2h() || a.body_arm_max >= 140 || (a.perks & PERK_BATTLE_FORGED) != 0)
            && (a.perks & PERK_DECISIVE) == 0 && min_ed >= 3 && min_ed <= 5 && b.tq_head < b.tq_tail
        {
            return 2;
        }
    }

    if side == 0 && regime == REGIME_AGGRESSIVE_HVT {
        // Crossbow `rf_take_aim` before shooting HVT
        if (a.skills & SK_TAKE_AIM) != 0 && (a.effects & EFF_TAKE_AIM) == 0 && (a.flags & FL_IS_XBOW) != 0 && (a.flags & FL_IS_LOADED) != 0 && my_zoc == 0 && a.ap >= 5 {
            if foes[..nf].iter().any(|&fi| (b.actors[fi].flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 && b.map.tile_dist(a.tile, b.actors[fi].tile) <= 6) {
                b.actors[uid].ap -= 2;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 10).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_TAKE_AIM;
                return 1;
            }
        }
        // Cleaver `decapitate` vs wounded undead when Necromancer present
        if has_necro && (a.skills & SK_DECAPITATE) != 0 && a.ap >= a.pri_ap as i16 && (!a.uses_fatigue() || a.fat + 18 <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if e.is_undead() && (e.flags & FL_SKELETON) == 0 && e.hp_pct() <= 0.72 && b.map.tile_dist(a.tile, e.tile) == 1 {
                    let mut p = AttackProfile::primary_of(&a);
                    p.is_decap = true;
                    p.fat_cost = 18;
                    execute_attack(b, uid, fi, &p);
                    return 1;
                }
            }
        }
    }

    // 7. Indomitable / Shieldwall survival stance when heavily surrounded or low HP
    if my_zoc >= 2 && a.hp_pct() < 0.65 && (a.skills & SK_INDOMITABLE) != 0 && (a.effects & EFF_INDOMITABLE) == 0 && a.ap >= 5 && (!a.uses_fatigue() || a.fat + 25 <= a.fat_max) {
        b.actors[uid].ap -= 5;
        if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 25).min(b.actors[uid].fat_max); }
        b.actors[uid].used_skill = 1;
        b.actors[uid].effects |= EFF_INDOMITABLE;
        return 1;
    }

    // 8. Attack best target currently in range!
    let pri = AttackProfile::primary_of(&a);
    let can_use_pri = a.ap >= pri.ap_cost && (!a.uses_fatigue() || a.fat + pri.fat_cost <= a.fat_max) && (!pri.is_ranged || (my_zoc == 0 && has_usable_ammo(&a)));
    if can_use_pri {
        let mut best_ti: Option<usize> = None;
        let mut best_ev = -1e9f32;
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]) as i32;
            let max_r_eff = pri.max_r + if pri.is_ranged { dl.max(0) } else { 0 };
            if d < pri.min_r || d > max_r_eff || (!pri.is_ranged && dl.abs() > 1) {
                continue;
            }
            if pri.is_ranged && !has_los(&b.map, a.tile, e.tile) {
                continue;
            }
            let hc = calc_hitchance(b, uid, fi, &pri) as f32 * 0.01;
            let (ehp, earm) = expected_damage_against(b, uid, fi, &pri);
            let kill_b = if ehp * 1.15 >= (e.hp as f32) { 55.0 } else { 0.0 };
            let hvt_m = if regime == REGIME_AGGRESSIVE_HVT && (e.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 { 1.45 } else { 1.0 };
            let net_m = if e.is_rooted() { 1.30 } else { 1.0 };
            let ev = (ehp + earm * 0.32 + kill_b) * hc * hvt_m * net_m + enemy_threat_score(e) * 0.45;
            if ev > best_ev {
                best_ev = ev;
                best_ti = Some(fi);
            }
        }
        if let Some(ti) = best_ti {
            // Check 3-tile AoE sweep for Unholds / 2H Hammer when >=2 adjacent foes
            if (a.skills & SK_AOE_SWEEP) != 0 && !pri.is_ranged && a.ap >= pri.ap_cost {
                let mut adj_foes = [0usize; 6];
                let mut na = 0usize;
                for &fi in &foes[..nf] {
                    if b.map.tile_dist(a.tile, b.actors[fi].tile) == 1 && (b.map.levels[a.tile as usize] - b.map.levels[b.actors[fi].tile as usize]).abs() <= 1 {
                        adj_foes[na] = fi;
                        na += 1;
                        if na >= 3 { break; }
                    }
                }
                if na >= 2 && (!a.uses_fatigue() || a.fat + 25 <= a.fat_max) {
                    let mut p_aoe = pri;
                    p_aoe.is_aoe = true;
                    p_aoe.fat_cost = 25;
                    execute_attack(b, uid, adj_foes[0], &p_aoe);
                    for &extra_fi in &adj_foes[1..na] {
                        if b.actors[uid].alive() && b.actors[extra_fi].alive() {
                            let mut p_free = p_aoe;
                            p_free.ap_cost = 0;
                            p_free.fat_cost = 0;
                            execute_attack(b, uid, extra_fi, &p_free);
                        }
                    }
                    return 1;
                }
            }
            execute_attack(b, uid, ti, &pri);
            return 1;
        }
    }

    // 9. Shieldwall with leftover AP if engaged or facing ranged
    if a.has_shield() && (a.skills & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0 && a.ap >= 4 && (!a.uses_fatigue() || a.fat + 20 <= a.fat_max) {
        if my_zoc >= 1 || (b.round <= 2 && n_ranged_foes >= 3) {
            b.actors[uid].ap -= 4;
            if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 20).min(b.actors[uid].fat_max); }
            b.actors[uid].used_skill = 1;
            b.actors[uid].effects |= EFF_SHIELDWALL;
            return 1;
        }
    }

    // 10. Disciplined R1 Wait when far out (unless Aggressive HVT or enemy side)
    if side == 0 && b.round == 1 && a.wait_spent == 0 && my_zoc == 0 && min_ed >= 6 && (a.perks & PERK_DECISIVE) == 0 && regime != REGIME_AGGRESSIVE_HVT && b.tq_head < b.tq_tail {
        return 2;
    }

    // 11. Tactical Movement (move toward best attack / engagement / high-ground tile)
    if my_zoc == 0 && !a.is_rooted() && a.ap >= 2 && !a.is_chief() {
        let rg = compute_reachable(b, uid, a.ap);
        let mut best_t: i16 = -1;
        let mut best_sc = -1e9f32;
        let ideal = a.ideal_range.max(1) as i32;
        let cur_lvl = b.map.levels[a.tile as usize] as i32;
        let cur_score = -((min_ed - ideal).abs() as f32) * 10.0 + (cur_lvl as f32) * 8.0;

        for ri in 0..rg.n_reach {
            let t = rg.reachable[ri];
            let tu = t as usize;
            let ap_left = a.ap - rg.best_ap[tu];
            let dz = zoc_count_at(b, t, side);
            if a.is_ranged() && dz > 0 {
                continue;
            }
            if !a.has_shield() && dz >= 3 {
                continue;
            }
            let mut nm = 99i32;
            let mut can_hit_after = false;
            for &fi in &foes[..nf] {
                let d = b.map.tile_dist(t, b.actors[fi].tile);
                if d < nm { nm = d; }
                if ap_left >= pri.ap_cost && d >= pri.min_r && d <= pri.max_r {
                    can_hit_after = true;
                }
            }
            let lvl_b = (b.map.levels[tu] as f32) * 8.0;
            let hit_b = if can_hit_after { 32.0 } else { 0.0 };
            let zoc_pen = if a.has_shield() { (dz as f32) * 3.0 } else { (dz as f32) * 11.0 };
            let sc = -((nm - ideal).abs() as f32) * 10.0 + lvl_b + hit_b - zoc_pen - (rg.best_ap[tu] as f32) * 0.5;
            if sc > cur_score + 1.0 && sc > best_sc {
                best_sc = sc;
                best_t = t;
            }
        }
        if best_t >= 0 {
            let bu = best_t as usize;
            if move_actor(b, uid, best_t, rg.best_ap[bu], rg.best_fat[bu], rg.best_steps[bu]) {
                return 1;
            }
        }
    }

    // 12. Berserk post-kill Adrenaline follow-up (legal 1 AP!)
    if a.berserk_spent != 0 && (a.skills & SK_ADRENALINE) != 0 && (a.effects & EFF_ADRENALINE) == 0 && a.ap >= 1 && (!a.uses_fatigue() || a.fat + 20 <= a.fat_max) {
        b.actors[uid].ap -= 1;
        if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 20).min(b.actors[uid].fat_max); }
        b.actors[uid].used_skill = 1;
        b.actors[uid].effects |= EFF_ADRENALINE;
        return 1;
    }

    0
}

/// Generate up to `max_k` strictly Reforged-0.9.3-legal atomic candidates at a decision node.
pub fn generate_candidates_rs(b: &FlatBattleState, uid: usize, max_k: usize) -> Vec<CandidateAction> {
    let mut out = Vec::with_capacity(max_k.max(4));
    let a = b.actors[uid];
    out.push(CandidateAction { kind: 0, dest_tile: a.tile, target_uid: -1, prio_q: 1000 });
    if !a.alive() || a.ap < 2 {
        return out;
    }
    let side = a.side;
    let my_zoc = zoc_count_at(b, a.tile, side);
    let mut alts = Vec::with_capacity(8);

    // 1. Legal Reforged Recover (HARD CONSTRAINT: never after move/skill/Berserk!)
    if can_use_recover(&a) && (a.fat as f32) >= (a.fat_max as f32) * 0.45 {
        alts.push(CandidateAction { kind: 2, dest_tile: a.tile, target_uid: -1, prio_q: 80 + ((a.fat * 20) / a.fat_max.max(1)) });
    }
    // 2. Indomitable / Adrenaline / Shieldwall (including legal Berserk post-kill follow-ups!)
    if (a.skills & SK_INDOMITABLE) != 0 && (a.effects & EFF_INDOMITABLE) == 0 && a.ap >= 5 && (!a.uses_fatigue() || a.fat + 25 <= a.fat_max) {
        if my_zoc >= 1 || a.berserk_spent != 0 || a.hp_pct() < 0.75 {
            alts.push(CandidateAction { kind: 3, dest_tile: a.tile, target_uid: -1, prio_q: if a.berserk_spent != 0 || my_zoc >= 2 { 92 } else { 70 } });
        }
    }
    if (a.skills & SK_ADRENALINE) != 0 && (a.effects & EFF_ADRENALINE) == 0 && a.ap >= 1 && (!a.uses_fatigue() || a.fat + 20 <= a.fat_max) {
        if a.berserk_spent != 0 || my_zoc >= 1 {
            alts.push(CandidateAction { kind: 4, dest_tile: a.tile, target_uid: -1, prio_q: if a.berserk_spent != 0 { 86 } else { 66 } });
        }
    }
    if a.has_shield() && (a.skills & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0 && a.ap >= 4 && (!a.uses_fatigue() || a.fat + 20 <= a.fat_max) {
        alts.push(CandidateAction { kind: 5, dest_tile: a.tile, target_uid: -1, prio_q: if my_zoc >= 1 { 88 } else { 72 } });
    }
    // 3. Throw Net (5 AP, r=1..2)
    if (a.skills & SK_THROW_NET) != 0 || (a.flags & FL_BAG_NET) != 0 {
        let sw_ap = if (a.skills & SK_THROW_NET) != 0 { 0 } else { quick_hands_swap_ap(&a, false, false) };
        if a.ap >= sw_ap + 5 && (!a.uses_fatigue() || a.fat + 15 <= a.fat_max) {
            let mut best_u = -1i16;
            let mut best_s = 0.0f32;
            for i in 0..b.n_actors {
                let e = &b.actors[i];
                if e.alive() && !e.non_combatant() && e.side != side && !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0 {
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if d >= 1 && d <= 2 {
                        let s = enemy_threat_score(e);
                        if s > best_s { best_s = s; best_u = i as i16; }
                    }
                }
            }
            if best_u >= 0 {
                alts.push(CandidateAction { kind: 6, dest_tile: a.tile, target_uid: best_u, prio_q: 95 });
            }
        }
    }
    // 4. Stun (`strike_down`/`knock_out`) / Disarm (`5 AP, r=1..3`)
    if (a.skills & SK_STUN) != 0 {
        let ap_st = if a.is_2h() { 6 } else { 4 };
        if a.ap >= ap_st && (!a.uses_fatigue() || a.fat + 25 <= a.fat_max) {
            for i in 0..b.n_actors {
                let e = &b.actors[i];
                if e.alive() && !e.non_combatant() && e.side != side && !e.is_stunned() && (e.flags & FL_IMM_STUN) == 0 && b.map.tile_dist(a.tile, e.tile) == 1 {
                    alts.push(CandidateAction { kind: 8, dest_tile: a.tile, target_uid: i as i16, prio_q: 90 });
                    break;
                }
            }
        }
    }
    if (a.skills & SK_DISARM) != 0 || (a.flags & FL_BAG_WHIP) != 0 {
        let sw_ap = if (a.skills & SK_DISARM) != 0 { 0 } else { quick_hands_swap_ap(&a, false, false) };
        if a.ap >= sw_ap + 5 && (!a.uses_fatigue() || a.fat + 20 <= a.fat_max) {
            for i in 0..b.n_actors {
                let e = &b.actors[i];
                if e.alive() && !e.non_combatant() && e.side != side && e.disarm_turns == 0 && (e.flags & FL_IMM_DISARM) == 0 && !e.is_ranged() {
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if d >= 1 && d <= 3 {
                        alts.push(CandidateAction { kind: 7, dest_tile: a.tile, target_uid: i as i16, prio_q: 93 });
                        break;
                    }
                }
            }
        }
    }
    // 5. Explicit Wait
    if a.wait_spent == 0 && (a.perks & PERK_DECISIVE) == 0 && b.tq_head < b.tq_tail {
        alts.push(CandidateAction { kind: 1, dest_tile: a.tile, target_uid: -1, prio_q: 78 });
    }
    // 6. Alternative high-value target attack
    let pri = AttackProfile::primary_of(&a);
    if a.ap >= pri.ap_cost && (!pri.is_ranged || (my_zoc == 0 && has_usable_ammo(&a))) {
        let mut best_u = -1i16;
        let mut best_s = 0.0f32;
        for i in 0..b.n_actors {
            let e = &b.actors[i];
            if e.alive() && !e.non_combatant() && e.side != side {
                let d = b.map.tile_dist(a.tile, e.tile);
                if d >= pri.min_r && d <= pri.max_r {
                    let s = enemy_threat_score(e);
                    if s > best_s { best_s = s; best_u = i as i16; }
                }
            }
        }
        if best_u >= 0 {
            alts.push(CandidateAction { kind: 10, dest_tile: a.tile, target_uid: best_u, prio_q: 84 });
        }
    }

    alts.sort_by(|x, y| y.prio_q.cmp(&x.prio_q));
    for c in alts {
        if out.len() >= max_k {
            break;
        }
        out.push(c);
    }
    out
}

/// Apply one atomic `CandidateAction` on `b` (`0=END`, `1=ACTED`, `2=WAIT`).
pub fn execute_candidate_rs(b: &mut FlatBattleState, uid: usize, cand: &CandidateAction, fallback_regime: u8) -> u8 {
    match cand.kind {
        0 => step_actor_regime(b, uid, fallback_regime),
        1 => if b.actors[uid].wait_spent == 0 { 2 } else { 0 },
        2 => if execute_recover(&mut b.actors[uid]) { 0 } else { 0 },
        3 => {
            if b.actors[uid].ap >= 5 {
                b.actors[uid].ap -= 5;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 25).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_INDOMITABLE;
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        4 => {
            if b.actors[uid].ap >= 1 {
                b.actors[uid].ap -= 1;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 20).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_ADRENALINE;
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        5 => {
            if b.actors[uid].ap >= 4 && b.actors[uid].has_shield() {
                b.actors[uid].ap -= 4;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 20).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_SHIELDWALL;
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        6 => {
            let ti = cand.target_uid as usize;
            let sw_ap = if (b.actors[uid].skills & SK_THROW_NET) != 0 { 0 } else { quick_hands_swap_ap(&b.actors[uid], false, false) };
            if ti < b.n_actors && b.actors[ti].alive() && b.actors[uid].ap >= sw_ap + 5 {
                if sw_ap == 0 && (b.actors[uid].skills & SK_THROW_NET) == 0 {
                    b.actors[uid].quick_hands_spent = 1;
                }
                b.actors[uid].ap -= sw_ap + 5;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 15).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                b.actors[uid].skills &= !SK_THROW_NET;
                b.actors[uid].flags &= !FL_BAG_NET;
                b.actors[ti].effects |= EFF_NET;
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        7 => {
            let ti = cand.target_uid as usize;
            let sw_ap = if (b.actors[uid].skills & SK_DISARM) != 0 { 0 } else { quick_hands_swap_ap(&b.actors[uid], false, false) };
            if ti < b.n_actors && b.actors[ti].alive() && b.actors[uid].ap >= sw_ap + 5 {
                if sw_ap == 0 && (b.actors[uid].skills & SK_DISARM) == 0 {
                    b.actors[uid].quick_hands_spent = 1;
                }
                b.actors[uid].ap -= sw_ap;
                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                p.is_disarm = true;
                p.ap_cost = 5;
                p.fat_cost = 20;
                p.hit_bonus = if (b.actors[uid].perks & PERK_MAST_CLEAVER) != 0 { -10 } else { -20 };
                execute_attack(b, uid, ti, &p);
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        8 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive() {
                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                p.is_stun = true;
                p.ap_cost = if b.actors[uid].is_2h() { 6 } else { 4 };
                p.fat_cost = 25;
                p.dmg_mult = 0.50;
                if execute_attack(b, uid, ti, &p) {
                    return 1;
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        10 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive() {
                let p = AttackProfile::primary_of(&b.actors[uid]);
                if execute_attack(b, uid, ti, &p) {
                    return 1;
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        _ => step_actor_regime(b, uid, fallback_regime),
    }
}

/// Play out a complete battle (or from mid-state) under `(p_regime, e_regime)` to `max_rounds`.
pub fn playout_battle(b: &mut FlatBattleState, p_regime: u8, e_regime: u8, max_rounds: u16, sync_seed: u64) -> (i8, f32, u16) {
    while b.round < max_rounds {
        let (ended, winner) = is_battle_over(b);
        if ended {
            return (winner, eval_endgame_score(b), b.round);
        }
        if b.tq_head >= b.tq_tail {
            if sync_seed != 0 {
                b.rng = FastRng::new(sync_seed ^ ((b.round as u64 + 1).wrapping_mul(1_000_003)) ^ 0x5A5A5A);
            }
            start_new_round(b);
            continue;
        }
        while let Some(u16_id) = b.pop_tq() {
            let (ended, winner) = is_battle_over(b);
            if ended {
                return (winner, eval_endgame_score(b), b.round);
            }
            let uid = u16_id as usize;
            if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].is_turn_done != 0 {
                continue;
            }
            if sync_seed != 0 {
                let s = sync_seed
                    ^ ((b.round as u64).wrapping_mul(1_000_003))
                    ^ ((uid as u64).wrapping_mul(9176))
                    ^ ((b.actors[uid].wait_spent as u64).wrapping_mul(31337));
                b.rng = FastRng::new(s);
            }
            if b.actors[uid].wait_spent == 0 {
                if !on_actor_turn_start(b, uid) {
                    continue;
                }
            }
            let rg = if b.actors[uid].side == 0 { p_regime } else { e_regime };
            let mut safety = 0;
            while b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 && b.actors[uid].ap >= 2 && safety < 10 {
                safety += 1;
                let (e2, w2) = is_battle_over(b);
                if e2 {
                    return (w2, eval_endgame_score(b), b.round);
                }
                match step_actor_regime(b, uid, rg) {
                    2 => {
                        wait_actor_turn(b, uid);
                        break;
                    }
                    0 => {
                        b.actors[uid].is_turn_done = 1;
                        break;
                    }
                    _ => {}
                }
            }
            if b.actors[uid].alive() && b.actors[uid].is_turn_done != 0 {
                on_actor_turn_end(b, uid);
            }
        }
    }
    let (_, w) = is_battle_over(b);
    (w, eval_endgame_score(b), b.round)
}
