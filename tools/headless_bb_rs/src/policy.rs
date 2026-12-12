//! Fast Rust tactical policies (VanillaReforged enemy + Gen75 + R1/R2/R3 Coordinated Regimes + Atomic Candidates).

use crate::combat::*;
use crate::hex::{compute_reachable, has_los, has_shield_sergeant_2tile, zoc_count_at};
use crate::state::*;

pub const REGIME_DEFAULT: u8 = 0;
pub const REGIME_COVER_SCREEN: u8 = 1;
pub const REGIME_AGGRESSIVE_HVT: u8 = 2;
pub const REGIME_COUNTER_CONTROL: u8 = 3;
pub const REGIME_ENEMY_AGGRO: u8 = 4; // Reforged Native Enemy AI alignment: high-aggression focus fire, flanking & 2-tile polearm sniping
pub const REGIME_ENEMY_BC: u8 = 5;    // Gen 85: 80% Enemy BC (pure-CPU MLP) + 20% REGIME_ENEMY_AGGRO
pub const REGIME_ENEMY_AGGRO_PURE: u8 = 6; // Explicit pure handwritten Aggro (bypassing Enemy BC for A/B benchmarks)

/// Exact Reforged `shieldwall.nut:453`: uses `SkillSlot` runtime AP/Fat (calibrated 12 Fat for enemies, 20 for players),
/// and 2-tile Shield Sergeant ally halves Shieldwall AP (min 2) & Fatigue!
#[inline]
pub fn shieldwall_costs(b: &FlatBattleState, uid: usize) -> (i16, i16) {
    let a = &b.actors[uid];
    let (mut ap, mut fat) = a.slot_ap_fat(SSID_SHIELDWALL, 4, if a.side == 1 { 12 } else { 20 });
    if has_shield_sergeant_2tile(b, uid) && (a.flags2 & FL2_LIVE_SKILLS) == 0 {
        ap = (ap / 2).max(2);
        fat /= 2;
    }
    (ap, fat)
}

/// Exact Reforged `rf_shield_bash_skill.nut`: 15 Fat base, 11 Fat with Shield Mastery (`floor(15 * 0.75)`).
#[inline]
pub fn shield_bash_fat(a: &FlatActor) -> i16 {
    if (a.perks & PERK_SHIELD_MASTERY) != 0 { 11 } else { 15 }
}

/// Gen 87 Pillar 0 #5: 1:1 Rust geometric mirror of Squirrel `evaluateSpearwallPotential`
/// (`battle_assessment.nut:1670-1801`). Enforces ally screening exclusion, open facing neighbor,
/// and post-contact tightening (`engaged_allies_pre > 0` requires `d == 2` or unscreened charger `d <= 3`).
#[derive(Copy, Clone, Debug, Default)]
pub struct SpearwallPotentialRs {
    pub open_facing_hexes: i32,
    pub unscreened_total: i32,
    pub unscreened_dist2: i32,
    pub unscreened_charger_dist3: i32,
    pub engaged_allies_pre: i32,
    pub n_allies_within_2: i32,
    pub n_living_allies: i32,
    pub has_charger_or_beast_threat: bool,
    pub valid_for_cand: bool,
}

pub fn evaluate_spearwall_potential_rs(b: &FlatBattleState, uid: usize) -> SpearwallPotentialRs {
    let mut res = SpearwallPotentialRs::default();
    if uid >= b.n_actors {
        return res;
    }
    let a = &b.actors[uid];
    if !a.alive() || a.tile < 0 || (a.tile as usize) >= b.map.n_tiles {
        return res;
    }
    let side = a.side;
    let au = a.tile as usize;
    let a_lvl = b.map.levels[au];

    for j in 0..b.n_actors {
        let al = &b.actors[j];
        if al.alive() && !al.non_combatant() && al.side == side && al.tile >= 0 {
            res.n_living_allies += 1;
            if j != uid && b.map.tile_dist(a.tile, al.tile) <= 2 {
                res.n_allies_within_2 += 1;
            }
            if zoc_count_at(b, al.tile, side) >= 1 {
                res.engaged_allies_pre += 1;
            }
        }
    }

    for i in 0..b.n_actors {
        let e = &b.actors[i];
        if !e.alive() || e.non_combatant() || e.is_immobile_mortar() || e.side == side || e.tile < 0 || e.morale == MORALE_FLEEING {
            continue;
        }
        if e.is_ranged() {
            continue;
        }
        let df = b.map.tile_dist(a.tile, e.tile);
        let is_charger = (e.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER)) != 0 || (e.flags & FL_BEAST) != 0;
        let max_df = if is_charger { 5 } else { 4 };
        if df < 2 || df > max_df {
            continue;
        }
        let e_zoc = zoc_count_at(b, e.tile, e.side);
        let e_pending = e.is_turn_done == 0 || b.round <= 2;
        if e_zoc > 0 || !e_pending {
            continue;
        }
        // Rule 1: Ally screening exclusion (any living melee ally within <= 4 hexes strictly closer to `e`).
        let mut screened = false;
        for j in 0..b.n_actors {
            if j == uid {
                continue;
            }
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && !al.is_ranged() && al.tile >= 0
                && b.map.tile_dist(a.tile, al.tile) <= 4
                && b.map.tile_dist(al.tile, e.tile) < df
            {
                screened = true;
                break;
            }
        }
        if screened {
            continue;
        }
        // Rule 2: Must have at least 1 open passable adjacent facing hex strictly closer to `e`.
        let mut open_for_e = 0i32;
        for d in 0..6 {
            let nb = b.map.neighbors[au][d];
            if nb < 0 || (nb as usize) >= b.map.n_tiles {
                continue;
            }
            let nbu = nb as usize;
            if b.occ_actor[nbu] >= 0 || b.map.static_blocked[nbu] != 0 {
                continue;
            }
            if (b.map.levels[nbu] - a_lvl).abs() > 1 {
                continue;
            }
            let dn = b.map.tile_dist(nb, e.tile);
            if dn < df && (dn > 1 || (b.map.levels[nbu] - b.map.levels[e.tile as usize]).abs() <= 1) {
                open_for_e += 1;
            }
        }
        if open_for_e == 0 {
            continue;
        }
        res.open_facing_hexes = res.open_facing_hexes.max(open_for_e);
        res.unscreened_total += 1;
        if df == 2 {
            res.unscreened_dist2 += 1;
        }
        if is_charger {
            res.has_charger_or_beast_threat = true;
            if df <= 3 {
                res.unscreened_charger_dist3 += 1;
            }
        }
    }

    // Rule 3: Line cohesion & post-contact tightening (`engaged_allies_pre > 0` forbids backrow d>=3 non-charger Spearwall).
    let line_ok = res.n_allies_within_2 >= 1 || res.n_living_allies <= 2;
    let post_contact_ok = if res.engaged_allies_pre > 0 {
        res.unscreened_dist2 >= 1 || res.unscreened_charger_dist3 >= 1
    } else {
        res.unscreened_total >= 1
    };
    res.valid_for_cand = line_ok && res.open_facing_hexes >= 1 && post_contact_ok;
    res
}

/// Apply one `::BGP.Necro.applyBlast` hit (`DamageDirect = 0.0`, `BodyDamageMult = 1.0`, 25% head / 75% body).
/// Gen 87 Pillar 1 #4 + Gen 88 (#18/#43): Exact 1:1 `bgp_corpse_explosion_skill.nut` + `necro.nut::applyBlast` execution.
/// Reads `slot_ap_fat(SSID_CORPSE_EXPLOSION, 4, 12)` & `slot_range(..., 1, 6)`, allows occupied corpses,
/// never hits allies, applies Stage-1 Blunt (`floor(max_hp * (0.20 + W/400))`, `1.0x` armor, `0.0` direct, once-per-blast Curse decay) +
/// Stage-2 Cutting (`floor(rem_armor * 0.25)`, `1.5x` armor, `0.0` direct), Staggers 2 turns, and checks morale `-W/5`.
pub fn execute_corpse_explosion_skill(b: &mut FlatBattleState, uid: usize, ct: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || (b.actors[uid].skills & SK_CORPSE_EXP) == 0 {
        return false;
    }
    if ct < 0 || (ct as usize) >= b.map.n_tiles {
        return false;
    }
    let ctu = ct as usize;
    if (b.corpse_tile[ctu] & CORPSE_PRESENT) == 0 {
        return false;
    }
    let (ce_ap, ce_fat) = b.actors[uid].slot_ap_fat(SSID_CORPSE_EXPLOSION, 4, 12);
    let (ce_rmin, ce_rmax) = b.actors[uid].slot_range(SSID_CORPSE_EXPLOSION, 1, 6);
    let d = b.map.tile_dist(b.actors[uid].tile, ct);
    if d < ce_rmin || d > ce_rmax {
        return false;
    }
    if b.actors[uid].ap < ce_ap || (b.actors[uid].uses_fatigue() && b.actors[uid].fat + ce_fat > b.actors[uid].fat_max) {
        return false;
    }
    let side = b.actors[uid].side;
    let w = if b.actors[uid].will > 0 {
        b.actors[uid].will as i32
    } else {
        (b.actors[uid].brav as i32 - 20).max(0)
    };
    let c_hp = b.corpse_max_hp[ctu].max(1) as f32;
    let c_arm = b.corpse_armor[ctu].max(0) as f32;
    let blunt_dmg = (c_hp * (0.20 + (w as f32) * 0.0025)).floor() as i32;
    let cutting_dmg = if c_arm > 0.0 { (c_arm * 0.25).floor() as i32 } else { 0 };

    b.corpse_tile[ctu] = 0;
    b.corpse_max_hp[ctu] = 0;
    b.corpse_armor[ctu] = 0;
    b.corpse_armor_parts[ctu] = [-1; 4];
    b.actors[uid].ap -= ce_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + ce_fat).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    apply_fly_swarm_action_fatigue(b, uid);

    let morale_pen = -(w / 5);
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
    for i in 0..b.n_actors {
        if b.actors[i].alive()
            && !b.actors[i].non_combatant()
            && !b.actors[i].is_immobile_mortar()
            && b.actors[i].side != side
            && b.actors[i].tile >= 0
            && b.map.tile_dist(ct, b.actors[i].tile) <= 1
        {
            apply_corpse_blast_stage(b, uid, i, blunt_dmg, 1.0, true);
            if cutting_dmg > 0 && b.actors[i].alive() {
                apply_corpse_blast_stage(b, uid, i, cutting_dmg, 1.5, false);
            }
            if b.actors[i].alive() {
                b.actors[i].effects |= EFF_STAGGERED;
                b.actors[i].stagger_turns = b.actors[i].stagger_turns.max(2);
                check_morale_dir(b, i, -1, morale_pen);
            }
        }
    }
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
    if b.death_burst_defer_depth == 0 {
        flush_pending_death_bursts(b);
    }
    true
}

/// Find a usable non-guard corpse on `tile` or any of its 6 neighbors (returns `-1` if none).
/// Exact `necro_champion.nut:794` (`isGraftableCorpse`): explicitly excludes `CORPSE_GUARD` (`isGuardCorpse`)!
#[inline]
pub fn find_adj_or_self_corpse(b: &FlatBattleState, tile: i16) -> i16 {
    if tile < 0 || (tile as usize) >= b.map.n_tiles {
        return -1;
    }
    let c0 = b.corpse_tile[tile as usize];
    if (c0 & CORPSE_PRESENT) != 0 && (c0 & CORPSE_GUARD) == 0 {
        return tile;
    }
    for dir in 0..6 {
        let nb = b.map.neighbors[tile as usize][dir];
        if nb >= 0 && (nb as usize) < b.map.n_tiles {
            let cn = b.corpse_tile[nb as usize];
            if (cn & CORPSE_PRESENT) != 0 && (cn & CORPSE_GUARD) == 0 {
                return nb;
            }
        }
    }
    -1
}

/// Exact local `bgp_necro_flesh_reforge_skill.nut` + `bgp_graft_bone_effect.nut`:
/// Uses per-actor `reforge_ap / reforge_fat / reforge_range` (base 4 AP / 15 Fat / Range 5;
/// with `perk.bgp_necro_mastery`: 3 AP / 11 Fat / Range 5). REQUIRES & consumes corpse on target or adjacent tile.
/// 1st graft: Bone Armor (`40 + floor(W/2)`) & Bone Thorns (`5 + floor(W/4)`), leaves HP & regular armor UNCHANGED!
/// 2nd graft: Tendon (`+2 AP`, `-1 AP/tile`, `+15%` head hit), leaves HP & regular armor UNCHANGED!
pub fn execute_flesh_reforge(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    if (b.actors[uid].skills & SK_FLESH_REFORGE) == 0 {
        return false;
    }
    let has_bone = (b.actors[ti].effects & EFF_GRAFT_BONE) != 0;
    let has_tendon = (b.actors[ti].effects & EFF_GRAFT_TENDON) != 0;
    if has_bone && has_tendon {
        return false;
    }
    let ap_c = (b.actors[uid].reforge_ap as i16).clamp(1, 9);
    let raw_fat = (b.actors[uid].reforge_fat as i16).max(0);
    let max_rng = (b.actors[uid].reforge_range as i32).max(1);
    if b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile) > max_rng {
        return false;
    }
    let fc = b.actors[uid].active_skill_fat_cost(raw_fat);
    if b.actors[uid].ap < ap_c || (b.actors[uid].uses_fatigue() && b.actors[uid].fat + fc > b.actors[uid].fat_max) {
        return false;
    }
    let use_ct = find_adj_or_self_corpse(b, b.actors[ti].tile);
    if use_ct < 0 {
        return false;
    }
    let cu = use_ct as usize;
    b.corpse_tile[cu] = 0;
    b.corpse_max_hp[cu] = 0;
    b.corpse_armor[cu] = 0;
    b.corpse_armor_parts[cu] = [-1; 4];
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fc).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    let w = if b.actors[uid].will > 0 { b.actors[uid].will } else { (b.actors[uid].brav - 20).max(0) };
    if !has_bone {
        b.actors[ti].effects |= EFF_GRAFT_BONE;
        b.actors[ti].bone_arm_pool = 40 + (w / 2);
        b.actors[ti].bone_thorns = 5 + (w / 4);
    } else {
        b.actors[ti].effects |= EFF_GRAFT_TENDON;
        if b.actors[ti].is_turn_done == 0 {
            b.actors[ti].ap += 2;
        }
        b.actors[ti].head_chance = (b.actors[ti].head_chance + 15).min(100);
    }
    true
}

/// Exact Raise Undead execution distinguishing local `bgp_necro_raise` (`raise_ap/fat/range`, 45% HP and remaining armor
/// on ordinary corpses, full HP on Pale Corpse Shot) vs vanilla enemy `raise_undead` (5 AP / 20 Fat / 9R).
pub fn execute_raise_undead_skill(b: &mut FlatBattleState, uid: usize, rt: i16, is_bgp: bool) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.n_actors >= MAX_ACTORS {
        return false;
    }
    if rt < 0 || (rt as usize) >= b.map.n_tiles {
        return false;
    }
    let rtu = rt as usize;
    if (b.corpse_tile[rtu] & CORPSE_PRESENT) == 0 || (b.corpse_tile[rtu] & CORPSE_GUARD) != 0 || b.occ_actor[rtu] >= 0 {
        return false;
    }
    let (ap_c, fc, max_rng) = if is_bgp {
        (b.actors[uid].raise_ap as i16, b.actors[uid].active_skill_fat_cost(b.actors[uid].raise_fat as i16), b.actors[uid].raise_range as i32)
    } else {
        let (ra, rf) = b.actors[uid].slot_ap_fat(SSID_RAISE_UNDEAD, 3, 10);
        let (_, rr) = b.actors[uid].slot_range(SSID_RAISE_UNDEAD, 1, 9);
        (ra, rf, rr.max(9))
    };
    if b.map.tile_dist(b.actors[uid].tile, rt) > max_rng {
        return false;
    }
    if b.actors[uid].ap < ap_c || (b.actors[uid].uses_fatigue() && b.actors[uid].fat + fc > b.actors[uid].fat_max) {
        return false;
    }
    let side = b.actors[uid].side;
    let is_pale_shot = b.corpse_tile[rtu] & CORPSE_PALE_SHOT != 0;
    let raw_hp = b.corpse_max_hp[rtu].max(1);
    let [head, body, head_max, body_max] = b.corpse_armor_parts[rtu];
    let legacy = b.corpse_armor[rtu].max(0);
    let (r_hp, r_hp_max, r_arm, r_arm_max, r_head, r_head_max) = if is_bgp && is_pale_shot {
        (100, 100, 0, 0, 0, 0)
    } else if is_bgp {
        let r_head = if head >= 0 { head } else { legacy * 3 / 4 };
        let r_body = if body >= 0 { body } else { legacy };
        (((i32::from(raw_hp) * 45 / 100) as i16).max(1), raw_hp,
         r_body, body_max.max(r_body), r_head, head_max.max(r_head))
    } else {
        let hp = raw_hp.clamp(85, 220);
        let body = legacy.min(260);
        (hp, hp, body, body, body * 3 / 4, body * 3 / 4)
    };
    b.corpse_tile[rtu] = 0;
    b.corpse_max_hp[rtu] = 0;
    b.corpse_armor[rtu] = 0;
    b.corpse_armor_parts[rtu] = [-1; 4];
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fc).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    let nu = b.n_actors;
    let mut z = FlatActor::default();
    z.uid = nu as u16;
    z.side = side;
    z.orig_side = side;
    z.tile = rt;
    z.flags = FL_ALIVE | FL_UNDEAD | FL_IS_ZOMBIE | FL_SUMMON;
    z.skills = SK_PRIMARY_MELEE;
    z.morale = MORALE_IGNORE;
    z.hp_max = r_hp_max;
    z.hp = r_hp;
    z.body_arm_max = r_arm_max;
    z.body_arm = r_arm;
    z.head_arm_max = r_head_max;
    z.head_arm = r_head;
    z.msk = if r_arm_max >= 120 { 66 } else { 58 };
    z.r1_msk_unbaked = z.msk as f32;
    z.mdef = if r_arm_max >= 120 { 8 } else { 4 };
    z.r1_mdef_unbaked = z.mdef as f32;
    z.dmg_min = if r_arm_max >= 120 { 45 } else { 35 };
    z.dmg_max = if r_arm_max >= 120 { 65 } else { 50 };
    z.pri_ap = 4;
    z.pri_fat = 8;
    z.master_uid = uid as i16;
    if (b.actors[uid].perks & PERK_NECRO_FLY_SWARM) != 0 {
        z.perks2 |= PERK2_FLY_SWARM_MINION;
    }
    b.actors[nu] = z;
    b.occ_actor[rtu] = nu as i16;
    b.push_tq(nu as u16);
    b.n_actors += 1;
    true
}

pub const AOE_SWING_KIND: u8 = 38;
pub const AOE_SPLIT_KIND: u8 = 39;
pub const AOE_REAP_THRESH_KIND: u8 = 40;
pub const FIRE_HANDGONNE_KIND: u8 = 41;
pub const PUNCTURE_KIND: u8 = 42;
pub const RIPOSTE_KIND: u8 = 43;
pub const JUGGERNAUT_CHARGE_KIND: u8 = 44;
pub const QH_SWAP_KIND: u8 = 45;
pub const MOVE_ENGAGE_KIND: u8 = 46;
pub const MOVE_RETREAT_KIND: u8 = 47;
pub const MOVE_SCREEN_KIND: u8 = 48;
pub const NETHER_STEP_KIND: u8 = 49;
pub const BANSHEE_WAIL_KIND: u8 = 50;
pub const HORRIFIC_WAIL_KIND: u8 = 51;
pub const GHOST_TOUCH_KIND: u8 = 52;
pub const ATTACK_PRIMARY_KIND: u8 = 53;
pub const STEP_AND_ATTACK_KIND: u8 = 54;
pub const MOVE_ANTI_CHARGE_KIND: u8 = 55;
pub const MOVE_OCCUPY_CORPSE_KIND: u8 = 56;
pub const HOLD_PASS_KIND: u8 = 57;
pub const RELOAD_KIND: u8 = 58;
pub const PASSING_STEP_KIND: u8 = 59;
pub const HOLD_STEADY_KIND: u8 = 60;
pub const BREAK_FREE_KIND: u8 = 61;
pub const HOOK_SHIELD_KIND: u8 = 62;
pub const LINE_BREAKER_KIND: u8 = 63;
pub const SM_TACKLE_KIND: u8 = 64;
pub const SM_STANCE_KIND: u8 = 65;
pub const OFFICER_CMD_KIND: u8 = 66;
pub const COMPANY_ORDER_KIND: u8 = 67;
pub const TACTICAL_BUFF_KIND: u8 = 68;
pub const ALLY_RESCUE_KIND: u8 = 69;
pub const THROW_BOMB_KIND: u8 = 70;
pub const UNLEASH_PET_KIND: u8 = 71;
// Enemy-only monster Min-node kinds (never emitted to player client)
pub const MON_HEX_KIND: u8 = 72;
pub const MON_CHARM_KIND: u8 = 73;
pub const MON_FEAST_KIND: u8 = 74;
pub const MON_SWALLOW_KIND: u8 = 75;
pub const MON_SERPENT_HOOK_KIND: u8 = 76;
pub const MON_TAIL_SLAM_KIND: u8 = 77;
pub const MON_GROW_SHIELD_KIND: u8 = 78;
pub const MON_CRUSADER_KIND: u8 = 79;
pub const PALE_SOUL_STRIKE_KIND: u8 = 80;
pub const PALE_SOUL_CHAIN_KIND: u8 = 81;
pub const PALE_SOUL_BIND_KIND: u8 = 82;
pub const DEVASTATING_SWEEP_KIND: u8 = 83;
pub const BGP_FEINT_KIND: u8 = 84;
pub const RF_NET_PULL_KIND: u8 = 85;

// Subtype constants for compact subtype-bearing kinds
pub const SM_STANCE_HALF_SWORD: i16 = 1;
pub const SM_STANCE_REVERSE_GRIP: i16 = 2;
pub const SM_STANCE_MEISTERHAU: i16 = 3;

pub const OFF_SUB_COMMAND: i16 = 1;
pub const OFF_SUB_ENCOURAGE: i16 = 2;
pub const OFF_SUB_BGP_DISCERNING: i16 = 3;
pub const OFF_SUB_BGP_SEAL_VANGUARD: i16 = 4;
pub const OFF_SUB_BGP_SEAL_CENTER: i16 = 5;
pub const OFF_SUB_BGP_SEAL_SHADOW: i16 = 6;
pub const OFF_SUB_BGP_SEAL: i16 = OFF_SUB_BGP_SEAL_VANGUARD;

pub const ORD_SUB_BLITZKRIEG: i16 = 1;
pub const ORD_SUB_ONSLAUGHT: i16 = 2;
pub const ORD_SUB_HUNTING_HOUR: i16 = 3;
pub const ORD_SUB_VOICE_DAVKUL: i16 = 4;
pub const ORD_SUB_SB_MIRACLE: i16 = 5;

pub const BUFF_SUB_BETWEEN_EYES: i16 = 1;
pub const BUFF_SUB_CHEAP_TRICK: i16 = 2;
pub const BUFF_SUB_SPRINT: i16 = 3;
pub const BUFF_SUB_TAUNT: i16 = 4;
pub const BUFF_SUB_FALCON: i16 = 5;
pub const BUFF_SUB_MUSHROOMS: i16 = 6;
pub const BUFF_SUB_ANTIDOTE: i16 = 7;
pub const BUFF_SUB_ADJUST_ARMOR: i16 = 8;
pub const BUFF_SUB_BEARDED_BLADE: i16 = 9;
pub const BUFF_SUB_FOLLOW_UP: i16 = 10;

pub const RESC_SUB_BREAK_FREE: i16 = 1;
pub const RESC_SUB_WAKE_ALLY: i16 = 2;
pub const RESC_SUB_BANDAGE: i16 = 3;
pub const RESC_SUB_ADJUST_ARMOR_ALLY: i16 = 4;
pub const RESC_SUB_SB_HEAL: i16 = 5;
pub const RESC_SUB_MARROW_PASTE: i16 = 6;

pub const BOMB_SUB_FIRE: i16 = 0;
pub const BOMB_SUB_DAZE: i16 = 1;
pub const BOMB_SUB_SMOKE: i16 = 2;
pub const BOMB_SUB_ACID: i16 = 3;
pub const BOMB_SUB_HOLY: i16 = 4;

pub const CRUS_SUB_SANCTIFY: i16 = 1;
pub const CRUS_SUB_HOLY_SMITE: i16 = 2;
pub const CRUS_SUB_INDICTMENT: i16 = 3;
pub const CRUS_SUB_REDEMPTION: i16 = 4;
pub const CRUS_SUB_BLESSING: i16 = 5;
pub const CRUS_SUB_INSPIRATION: i16 = 6;
pub const CRUS_SUB_MERCY: i16 = 7;
pub const CRUS_SUB_CLEANSE: i16 = 8;
pub const CRUS_SUB_FLAGELLATE: i16 = 9;

// Lindwurm multi-variant Tail Slam sub-modes stored in `CandidateAction::target_uid` on `MON_TAIL_SLAM_KIND = 77`
pub const TAIL_SUB_AUTO: i16 = -1;
pub const TAIL_SUB_STD: i16 = 0;
pub const TAIL_SUB_BIG: i16 = 1;
pub const TAIL_SUB_SPLIT: i16 = 2;
pub const CRUS_SUB_ANCESTRAL_SUMMONS: i16 = 10;

#[inline]
pub fn bomb_ssid_from_sub(sub: i16) -> u8 {
    match sub {
        BOMB_SUB_FIRE => SSID_BOMB_FIRE,
        BOMB_SUB_DAZE => SSID_BOMB_DAZE,
        BOMB_SUB_SMOKE => SSID_BOMB_SMOKE,
        BOMB_SUB_ACID => SSID_BOMB_ACID,
        BOMB_SUB_HOLY => SSID_BOMB_HOLY,
        _ => SSID_BOMB_FIRE,
    }
}

pub const QH_SUB_STOW_NET: i16 = -2;
pub const QH_SUB_BAG_POLEARM: i16 = -3;
pub const QH_SUB_BAG_DAGGER: i16 = -4;
pub const QH_SUB_BAG_THROW: i16 = -5;
pub const QH_SUB_BAG_HANDGONNE: i16 = -6;

/// Compute up to 2 highest-priority focus-fire targets on `1 - atk_side` strictly from public state `b`.
/// Symmetric across `atk_side in {0, 1}`: when `b` has already been masked via `clone_public_belief`,
/// zero fog-hidden units exist and `flip_perspective` swaps Side-0 / Side-1 focus blackboards identically!
pub fn compute_public_focus_targets_for_side(b: &FlatBattleState, atk_side: u8) -> [i16; 2] {
    let tgt_side = 1 - atk_side.min(1);
    let mut scored: Vec<(f32, usize)> = Vec::with_capacity(16);
    for i in 0..b.n_actors {
        let e = &b.actors[i];
        if !e.alive() || e.non_combatant() || e.is_immobile_mortar() || e.side != tgt_side || e.tile < 0 || e.morale == MORALE_FLEEING {
            continue;
        }
        let mut near_atk = 0i32;
        let mut min_d = 20i32;
        for j in 0..b.n_actors {
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == atk_side && al.tile >= 0 {
                let d = b.map.tile_dist(al.tile, e.tile);
                if d < min_d {
                    min_d = d;
                }
                if !al.is_chief() && d <= 3 {
                    near_atk += 1;
                }
            }
        }
        let threat = enemy_threat_score(e);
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
        let sc = threat + miss_hp + cracked + shaken + prox;
        scored.push((sc, i));
    }
    let pos_key = |u: usize| -> (i16, i16) {
        let t = b.actors[u].tile;
        if t >= 0 && (t as usize) < b.map.n_tiles {
            (b.map.pos_x[t as usize], b.map.pos_y[t as usize])
        } else {
            (i16::MAX, i16::MAX)
        }
    };
    scored.sort_by(|x, y| {
        y.0.partial_cmp(&x.0)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| pos_key(x.1).cmp(&pos_key(y.1)))
            .then(x.1.cmp(&y.1))
    });
    let t0 = scored.first().map(|x| x.1 as i16).unwrap_or(-1);
    let t1 = scored.get(1).map(|x| x.1 as i16).unwrap_or(-1);
    [t0, t1]
}

#[inline]
pub fn refresh_public_focus_blackboard(b: &mut FlatBattleState) {
    let mut ft0 = compute_public_focus_targets_for_side(b, 0);
    if !b.is_mirror && b.squad_focus_uid >= 0 {
        let sf = b.squad_focus_uid as usize;
        if sf < b.n_actors && b.actors[sf].alive() && !b.actors[sf].non_combatant() && b.actors[sf].side == 1 && b.actors[sf].morale != MORALE_FLEEING {
            let sfi = sf as i16;
            if ft0[0] != sfi {
                ft0[1] = ft0[0];
                ft0[0] = sfi;
            }
        }
    }
    b.focus_targets[0] = ft0;
    b.focus_targets[1] = compute_public_focus_targets_for_side(b, 1);
}

#[inline]
pub fn is_side_focus_target(b: &FlatBattleState, atk_side: u8, foe_uid: usize) -> bool {
    let ft = b.focus_targets[(atk_side.min(1)) as usize];
    let fu = foe_uid as i16;
    ft[0] == fu || ft[1] == fu
}

/// Exact Battle Brothers 3-tile counterclockwise melee arc (`swing`, `rf_cleaving_swing`, `shatter`, `sweep`).
pub fn aoe_swing_tiles(map: &FlatMap, origin: i16, aim_tile: i16) -> ([i16; 3], usize) {
    let mut out = [-1i16; 3];
    let mut n = 0usize;
    if origin < 0 || aim_tile < 0 || (origin as usize) >= map.n_tiles || map.tile_dist(origin, aim_tile) != 1 {
        return (out, 0);
    }
    let ou = origin as usize;
    let orig_lvl = map.levels[ou];
    let Some(d0) = (0..6).find(|&d| map.neighbors[ou][d] == aim_tile) else {
        return (out, 0);
    };
    for off in [0usize, 5, 4] {
        let nb = map.neighbors[ou][(d0 + off) % 6];
        if nb >= 0 && (map.levels[nb as usize] - orig_lvl).abs() <= 1 {
            out[n] = nb;
            n += 1;
        }
    }
    (out, n)
}

/// Exact Battle Brothers 2-tile melee line split (`split`, `rf_cleaving_split`, `split_axe`, `ignite_firelance`).
pub fn aoe_split_tiles(map: &FlatMap, origin: i16, aim_tile: i16) -> ([i16; 2], usize) {
    let mut out = [-1i16; 2];
    if origin < 0 || aim_tile < 0 || (origin as usize) >= map.n_tiles || map.tile_dist(origin, aim_tile) != 1 {
        return (out, 0);
    }
    let ou = origin as usize;
    let orig_lvl = map.levels[ou];
    let Some(d0) = (0..6).find(|&d| map.neighbors[ou][d] == aim_tile) else {
        return (out, 0);
    };
    if (map.levels[aim_tile as usize] - orig_lvl).abs() > 1 {
        return (out, 0);
    }
    out[0] = aim_tile;
    let mut n = 1usize;
    let t2 = map.neighbors[aim_tile as usize][d0];
    if t2 >= 0 && (map.levels[t2 as usize] - orig_lvl).abs() <= 1 {
        out[1] = t2;
        n = 2;
    }
    (out, n)
}

/// Exact Battle Brothers `reap` (dist-2 12-tile ring `[0, 11, 10]` or dist-1 arc) OR `thresh` / `round_swing` (6-tile 360).
pub fn aoe_reap_or_thresh_tiles(map: &FlatMap, origin: i16, aim_tile: i16, is_reap: bool) -> ([i16; 6], usize) {
    let mut out = [-1i16; 6];
    let mut n = 0usize;
    if origin < 0 || (origin as usize) >= map.n_tiles {
        return (out, 0);
    }
    let ou = origin as usize;
    let orig_lvl = map.levels[ou];
    if !is_reap {
        for d in 0..6 {
            let nb = map.neighbors[ou][d];
            if nb >= 0 && (map.levels[nb as usize] - orig_lvl).abs() <= 1 {
                out[n] = nb;
                n += 1;
            }
        }
        return (out, n);
    }
    if aim_tile < 0 || (aim_tile as usize) >= map.n_tiles {
        return (out, 0);
    }
    let dist = map.tile_dist(origin, aim_tile);
    if dist == 1 {
        let (arc, na) = aoe_swing_tiles(map, origin, aim_tile);
        out[..na].copy_from_slice(&arc[..na]);
        return (out, na);
    }
    if dist == 2 {
        let mut ring2 = [-1i16; 12];
        let mut hit_idx: Option<usize> = None;
        for d in 0..6 {
            let mid = map.neighbors[ou][d];
            if mid < 0 {
                continue;
            }
            let mu = mid as usize;
            let c = map.neighbors[mu][d];
            if c >= 0 {
                ring2[2 * d] = c;
                if c == aim_tile {
                    hit_idx = Some(2 * d);
                }
            }
            let e = map.neighbors[mu][(d + 1) % 6];
            if e >= 0 {
                ring2[2 * d + 1] = e;
                if e == aim_tile {
                    hit_idx = Some(2 * d + 1);
                }
            }
        }
        if let Some(hi) = hit_idx {
            for off in [0usize, 11, 10] {
                let t = ring2[(hi + off) % 12];
                if t >= 0 && (map.levels[t as usize] - orig_lvl).abs() <= 1 {
                    out[n] = t;
                    n += 1;
                }
            }
        }
    }
    (out, n)
}

/// Exact Battle Brothers + Reforged `fire_handgonne` cone geometry (6 tiles normally, 9 tiles with `EFF_TAKE_AIM`).
pub fn handgonne_cone_tiles(map: &FlatMap, origin: i16, aim_tile: i16, has_take_aim: bool) -> ([i16; 9], usize) {
    let mut out = [-1i16; 9];
    let mut n = 0usize;
    if origin < 0 || aim_tile < 0 || (origin as usize) >= map.n_tiles || (aim_tile as usize) >= map.n_tiles {
        return (out, 0);
    }
    let dist = map.tile_dist(origin, aim_tile);
    if dist != 2 {
        return (out, 0);
    }
    let ou = origin as usize;
    let orig_lvl = map.levels[ou];
    let mut dir_opt: Option<usize> = None;
    for d in 0..6 {
        let mid = map.neighbors[ou][d];
        if mid < 0 {
            continue;
        }
        let mu = mid as usize;
        if map.neighbors[mu][d] == aim_tile || map.neighbors[mu][(d + 1) % 6] == aim_tile {
            dir_opt = Some(d);
            break;
        }
    }
    let Some(dir) = dir_opt else {
        return (out, 0);
    };
    if (map.levels[aim_tile as usize] - orig_lvl).abs() <= 1 {
        out[n] = aim_tile;
        n += 1;
    }
    let mut push_unique = |t: i16| {
        if t >= 0 && (map.levels[t as usize] - orig_lvl).abs() <= 1 && !out[..n].contains(&t) && n < 9 {
            out[n] = t;
            n += 1;
        }
    };
    let mut add_ray = |start: i16, start_dir: usize, fwd_dir: usize, num: usize| {
        let mut cur = start;
        let mut cd = start_dir;
        for _ in 0..num {
            if cur < 0 {
                break;
            }
            let nxt = map.neighbors[cur as usize][cd];
            if nxt < 0 {
                break;
            }
            push_unique(nxt);
            cur = nxt;
            cd = fwd_dir;
        }
    };
    let n_fwd = if has_take_aim { 2 } else { 1 };
    let n_side = if has_take_aim { 3 } else { 2 };
    add_ray(aim_tile, dir, dir, n_fwd);
    add_ray(aim_tile, (dir + 5) % 6, dir, n_side);
    add_ray(aim_tile, (dir + 1) % 6, dir, n_side);
    (out, n)
}

/// Count `(foes_hit, non_summon_allies_hit, primary_foe_uid, total_foe_score)` on an AoE tile set.
fn eval_aoe_tiles(b: &FlatBattleState, side: u8, tiles: &[i16]) -> (usize, usize, i16, f32) {
    let mut n_foes = 0usize;
    let mut n_allies = 0usize;
    let mut best_foe: i16 = -1;
    let mut best_sc = -1e9f32;
    let mut tot_sc = 0.0f32;
    for &t in tiles {
        if t < 0 || (t as usize) >= b.map.n_tiles {
            continue;
        }
        let occ = b.occ_actor[t as usize];
        if occ < 0 {
            continue;
        }
        let u = occ as usize;
        let act = &b.actors[u];
        if !act.alive() || act.non_combatant() {
            continue;
        }
        if act.side == side {
            n_allies += 1;
        } else if act.morale != MORALE_FLEEING {
            n_foes += 1;
            let s = enemy_threat_score(act)
                + (1.0 - act.hp_pct()) * 40.0
                + if is_side_focus_target(b, side, u) { 25.0 } else { 0.0 };
            tot_sc += s;
            if s > best_sc {
                best_sc = s;
                best_foe = u as i16;
            }
        }
    }
    (n_foes, n_allies, best_foe, tot_sc)
}

/// Validate Reforged `actives.rf_swordmaster_charge` (`Juggernaut Charge`) from `uid` onto empty `dest_tile` (`dist 1..=2`).
pub fn juggernaut_charge_info(b: &FlatBattleState, uid: usize, dest_tile: i16) -> Option<(usize, usize)> {
    if uid >= b.n_actors || dest_tile < 0 || (dest_tile as usize) >= b.map.n_tiles {
        return None;
    }
    let a = &b.actors[uid];
    let (jc_ap, jc_fat) = a.slot_ap_fat(SSID_SWORDMASTER_CHARGE, 5, 25);
    let (jc_rmin, jc_rmax) = a.slot_range(SSID_SWORDMASTER_CHARGE, 1, 2);
    if !a.alive()
        || a.tile < 0
        || (a.skills & SK_JUGGERNAUT_CHARGE) == 0
        || !a.is_2h()
        || (a.flags2 & FL2_HAS_SWORD_WEP) == 0
        || (a.flags2 & FL2_FENCING_SWORD) != 0
        || a.disarm_turns > 0
        || a.is_rooted()
        || a.ap < jc_ap
        || (a.uses_fatigue() && a.fat + jc_fat > a.fat_max)
        || zoc_count_at(b, a.tile, a.side) > 0
    {
        return None;
    }
    let du = dest_tile as usize;
    if b.occ_actor[du] >= 0 || b.map.static_blocked[du] != 0 {
        return None;
    }
    let orig = a.tile;
    let dist = b.map.tile_dist(orig, dest_tile);
    if dist < jc_rmin || dist > jc_rmax || (b.map.levels[du] - b.map.levels[orig as usize]).abs() > 1 {
        return None;
    }
    if dist == 2 {
        let mut clear_mid = false;
        for d in 0..6 {
            let mid = b.map.neighbors[orig as usize][d];
            if mid < 0 || b.map.tile_dist(mid, dest_tile) != 1 {
                continue;
            }
            let mu = mid as usize;
            if b.map.static_blocked[mu] == 0
                && (b.map.levels[mu] - b.map.levels[orig as usize]).abs() <= 1
                && zoc_count_at(b, mid, a.side) == 0
            {
                clear_mid = true;
                break;
            }
        }
        if !clear_mid {
            return None;
        }
    }
    let mut best_foe: Option<usize> = None;
    let mut best_sc = -1e9f32;
    let mut n_adj = 0usize;
    for d in 0..6 {
        let nb = b.map.neighbors[du][d];
        if nb < 0 || b.occ_actor[nb as usize] < 0 {
            continue;
        }
        let eu = b.occ_actor[nb as usize] as usize;
        let e = &b.actors[eu];
        if e.alive() && !e.non_combatant() && e.side != a.side && (b.map.levels[nb as usize] - b.map.levels[du]).abs() <= 1 {
            n_adj += 1;
            let s = enemy_threat_score(e) + (1.0 - e.hp_pct()) * 35.0;
            if s > best_sc {
                best_sc = s;
                best_foe = Some(eu);
            }
        }
    }
    best_foe.map(|fu| (fu, n_adj))
}

/// Execute `actives.rf_swordmaster_charge`: grants `EFF_INDOMITABLE`, moves to `dest_tile`, staggers all adjacent enemies, and strikes at `1.5x` damage!
pub fn execute_juggernaut_charge(b: &mut FlatBattleState, uid: usize, dest_tile: i16, pref_tgt: i16) -> bool {
    let Some((fallback_foe, _)) = juggernaut_charge_info(b, uid, dest_tile) else {
        return false;
    };
    let old_tile = b.actors[uid].tile;
    let dist = b.map.tile_dist(old_tile, dest_tile).clamp(1, 2) as i8;
    let (jc_ap, jc_fat) = b.actors[uid].slot_ap_fat(SSID_SWORDMASTER_CHARGE, 5, 25);
    b.actors[uid].ap -= jc_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + jc_fat).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.actors[uid].effects = (b.actors[uid].effects & !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE | EFF_COVERED_BY_ALLY)) | EFF_INDOMITABLE;
    b.occ_actor[old_tile as usize] = -1;
    b.occ_actor[dest_tile as usize] = uid as i16;
    b.actors[uid].tile = dest_tile;
    b.actors[uid].tiles_moved = b.actors[uid].tiles_moved.saturating_add(dist);

    let side = b.actors[uid].side;
    let du = dest_tile as usize;
    let mut strike_uid = fallback_foe;
    for d in 0..6 {
        let nb = b.map.neighbors[du][d];
        if nb < 0 || b.occ_actor[nb as usize] < 0 {
            continue;
        }
        let eu = b.occ_actor[nb as usize] as usize;
        if b.actors[eu].alive() && !b.actors[eu].non_combatant() && b.actors[eu].side != side
            && (b.map.levels[nb as usize] - b.map.levels[du]).abs() <= 1
        {
            b.actors[eu].effects |= EFF_STAGGERED;
            b.actors[eu].stagger_turns = b.actors[eu].stagger_turns.max(2);
            if eu as i16 == pref_tgt {
                strike_uid = eu;
            }
        }
    }
    if b.actors[uid].alive() && b.actors[strike_uid].alive() {
        let mut p = AttackProfile::primary_of(&b.actors[uid]);
        p.ap_cost = 0;
        p.fat_cost = 0;
        p.min_r = 1;
        p.max_r = 1;
        p.dmg_mult *= 1.5;
        execute_attack(b, uid, strike_uid, &p);
    }
    true
}

/// Execute 0-AP Reforged `perk.quick_hands` tactical weapon/tool swap (`kind = 45`, sub-mode in `dest_tile`).
pub fn execute_qh_swap(b: &mut FlatBattleState, uid: usize, sub_mode: i16) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    let a = b.actors[uid];
    if !a.alive()
        || (a.perks & (PERK_QUICK_HANDS | PERK_HYBRIDIZATION)) == 0
        || a.quick_hands_spent != 0
        || a.has_shield()
    {
        return false;
    }
    match sub_mode {
        QH_SUB_STOW_NET => {
            if (a.skills & SK_THROW_NET) == 0 || (a.flags2 & FL2_HAS_OFFHAND_NET) == 0 || a.is_2h() {
                return false;
            }
            let act = &mut b.actors[uid];
            act.skills &= !SK_THROW_NET;
            act.flags |= FL_BAG_NET;
            act.flags2 &= !FL2_HAS_OFFHAND_NET;
            if (act.flags2 & FL2_GAINED_DOUBLE_GRIP) == 0 {
                act.melee_mult *= 1.25;
                act.flags2 |= FL2_GAINED_DOUBLE_GRIP;
            }
            act.quick_hands_spent = 1;
            act.passing_step_ready = 0;
            act.effects2 |= EFF2_STEADY_BRACE_BROKEN;
            true
        }
        QH_SUB_BAG_POLEARM => {
            // Reforged Quick Hands: 2H melee <-> 2H melee is 4 AP (forbidden here); 1H / 2H-ranged -> 2H Polearm is 0 AP!
            if (a.flags & FL_BAG_POLEARM) == 0 || (a.is_2h() && !a.is_ranged()) {
                return false;
            }
            let act = &mut b.actors[uid];
            let slot_idx = (0..(act.n_bag_weapons as usize).min(MAX_BAG_WEAPON_SLOTS))
                .find(|&k| act.bag_weapons[k].kind == BAG_WEP_REACH_2H);
            let old_bw = BagWeaponSlot {
                kind: if (act.flags2 & FL2_HAS_FIREARM) != 0 {
                    BAG_WEP_HANDGONNE
                } else if (act.flags & FL_IS_THROW) != 0 {
                    BAG_WEP_THROWING
                } else if (act.flags2 & FL2_HAS_DAGGER_WEP) != 0 {
                    BAG_WEP_DAGGER
                } else if (act.flags & FL_HAS_POLEARM_WEP) != 0 {
                    BAG_WEP_REACH_2H
                } else {
                    BAG_WEP_OTHER_MELEE
                },
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r.max(1) as u8,
                max_r: act.pri_max_r.max(1) as u8,
                hit_bonus: act.pri_hit_b,
                dmg_min: act.dmg_min,
                dmg_max: act.dmg_max,
                arm_mult_pct: (act.arm_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                ammo: act.ammo.max(0) as u8,
                flags: (if act.is_2h() { BAG_FL_2H } else { 0 })
                    | (if act.is_ranged() { BAG_FL_RANGED } else { 0 })
                    | (if (act.flags & FL_IS_LOADED) != 0 { BAG_FL_LOADED } else { 0 }),
                _pad: 0,
            };
            if (act.flags2 & FL2_HAS_FIREARM) != 0 && (act.flags & FL_IS_LOADED) != 0 {
                act.flags2 |= FL2_BAG_HANDGONNE;
            }
            act.flags = (act.flags
                & !(FL_BAG_POLEARM | FL_IS_RANGED | FL_IS_BOW | FL_IS_XBOW | FL_IS_THROW | FL_IS_LOADED | FL_HAS_CLEAVER_WEP))
                | FL_IS_2H
                | FL_HAS_POLEARM_WEP;
            act.flags2 &= !(FL2_HAS_FIREARM
                | FL2_HAS_DAGGER_WEP
                | FL2_HAS_SWORD_WEP
                | FL2_HAS_HAMMER_WEP
                | FL2_HAS_MACE_WEP
                | FL2_HAS_SPEAR_WEP
                | FL2_HAS_FLAIL_WEP
                | FL2_FENCING_SWORD);
            act.pri_is_axe_chop = 0;
            act.pri_is_pierce = 0;
            act.skills = (act.skills & !(SK_PRIMARY_RANGED | SK_FIRE_HANDGONNE | SK_AIMED_SHOT | SK_TAKE_AIM)) | SK_PRIMARY_MELEE;
            act.live_spear_zero_baked = 0;
            if let Some(si) = slot_idx {
                let bw = act.bag_weapons[si];
                act.bag_weapons[si] = old_bw;
                act.pri_ap = bw.ap_cost.max(3);
                act.pri_fat = bw.fat_cost.max(0);
                act.pri_min_r = bw.min_r.max(1) as i8;
                act.pri_max_r = bw.max_r.max(2) as i8;
                act.ideal_range = act.pri_max_r;
                act.pri_hit_b = bw.hit_bonus;
                act.dmg_min = bw.dmg_min.max(10);
                act.dmg_max = bw.dmg_max.max(act.dmg_min);
                act.arm_mult = if bw.arm_mult_pct > 0 { (bw.arm_mult_pct as f32) * 0.01 } else { 1.20 };
                act.dir_mult = if bw.dir_mult_pct > 0 { (bw.dir_mult_pct as f32) * 0.01 } else { 0.30 };
            } else {
                act.pri_ap = if (act.perks & PERK_MAST_POLEARM) != 0 { 5 } else { 6 };
                act.pri_fat = 14;
                act.pri_min_r = 1;
                act.pri_max_r = 2;
                act.ideal_range = 2;
                act.dmg_min = act.dmg_min.max(46);
                act.dmg_max = act.dmg_max.max(66);
                act.arm_mult = act.arm_mult.max(1.20);
                act.dir_mult = 0.30;
            }
            act.push_skill_slot(SkillSlot {
                ssid: SSID_PRIMARY_MELEE,
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r,
                max_r: act.pri_max_r,
                hit_bonus: act.pri_hit_b,
                dmg_mult_pct: 100,
                arm_mult_pct: 0,
                flags: SSLOT_FL_ATK | SSLOT_FL_USABLE,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                sec_flags: 0,
            });
            act.quick_hands_spent = 1;
            act.passing_step_ready = 0;
            act.effects2 |= EFF2_STEADY_BRACE_BROKEN;
            act.effects2 &= !EFF2_BEARDED_BLADE;
            act.whirling_death_stacks = 0;
            true
        }
        QH_SUB_BAG_DAGGER => {
            if (a.flags2 & FL2_BAG_DAGGER) == 0 {
                return false;
            }
            let act = &mut b.actors[uid];
            let slot_idx = (0..(act.n_bag_weapons as usize).min(MAX_BAG_WEAPON_SLOTS))
                .find(|&k| act.bag_weapons[k].kind == BAG_WEP_DAGGER);
            let old_bw = BagWeaponSlot {
                kind: if (act.flags & FL_HAS_POLEARM_WEP) != 0 {
                    BAG_WEP_REACH_2H
                } else if (act.flags2 & FL2_HAS_FIREARM) != 0 {
                    BAG_WEP_HANDGONNE
                } else if (act.flags & FL_IS_THROW) != 0 {
                    BAG_WEP_THROWING
                } else {
                    BAG_WEP_OTHER_MELEE
                },
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r.max(1) as u8,
                max_r: act.pri_max_r.max(1) as u8,
                hit_bonus: act.pri_hit_b,
                dmg_min: act.dmg_min,
                dmg_max: act.dmg_max,
                arm_mult_pct: (act.arm_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                ammo: act.ammo.max(0) as u8,
                flags: (if act.is_2h() { BAG_FL_2H } else { 0 })
                    | (if act.is_ranged() { BAG_FL_RANGED } else { 0 })
                    | (if (act.flags & FL_IS_LOADED) != 0 { BAG_FL_LOADED } else { 0 }),
                _pad: 0,
            };
            if act.is_2h() && !act.is_ranged() && (act.flags & FL_HAS_POLEARM_WEP) != 0 {
                act.flags |= FL_BAG_POLEARM;
            }
            act.flags &= !(FL_IS_2H | FL_IS_RANGED | FL_IS_BOW | FL_IS_XBOW | FL_IS_THROW | FL_HAS_POLEARM_WEP | FL_HAS_CLEAVER_WEP);
            act.flags2 = (act.flags2
                & !(FL2_BAG_DAGGER
                    | FL2_HAS_FIREARM
                    | FL2_HAS_SWORD_WEP
                    | FL2_HAS_HAMMER_WEP
                    | FL2_HAS_MACE_WEP
                    | FL2_HAS_SPEAR_WEP
                    | FL2_HAS_FLAIL_WEP
                    | FL2_FENCING_SWORD))
                | FL2_HAS_DAGGER_WEP;
            act.pri_is_axe_chop = 0;
            act.pri_is_pierce = 1;
            act.skills = (act.skills & !(SK_PRIMARY_RANGED | SK_FIRE_HANDGONNE)) | SK_PRIMARY_MELEE | SK_PUNCTURE;
            act.live_spear_zero_baked = 0;
            if let Some(si) = slot_idx {
                let bw = act.bag_weapons[si];
                act.bag_weapons[si] = old_bw;
                act.pri_ap = bw.ap_cost.max(3);
                act.pri_fat = bw.fat_cost.max(0);
                act.pri_min_r = bw.min_r.max(1) as i8;
                act.pri_max_r = bw.max_r.max(1) as i8;
                act.ideal_range = act.pri_max_r;
                act.pri_hit_b = bw.hit_bonus;
                act.dmg_min = bw.dmg_min.max(10);
                act.dmg_max = bw.dmg_max.max(act.dmg_min);
                act.arm_mult = if bw.arm_mult_pct > 0 { (bw.arm_mult_pct as f32) * 0.01 } else { 0.70 };
                act.dir_mult = if bw.dir_mult_pct > 0 { (bw.dir_mult_pct as f32) * 0.01 } else { 0.20 };
            } else {
                act.pri_ap = 4;
                act.pri_fat = 8;
                act.pri_min_r = 1;
                act.pri_max_r = 1;
                act.ideal_range = 1;
            }
            act.puncture_ap = if (act.perks2 & PERK2_MAST_DAGGER) != 0 { 3 } else { 4 };
            act.puncture_fat = if (act.perks2 & PERK2_MAST_DAGGER) != 0 { 15 } else { 20 };
            act.push_skill_slot(SkillSlot {
                ssid: SSID_PRIMARY_MELEE,
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r,
                max_r: act.pri_max_r,
                hit_bonus: act.pri_hit_b,
                dmg_mult_pct: 100,
                arm_mult_pct: 0,
                flags: SSLOT_FL_ATK | SSLOT_FL_USABLE,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                sec_flags: 0,
            });
            act.push_skill_slot(SkillSlot {
                ssid: SSID_PUNCTURE,
                ap_cost: act.puncture_ap,
                fat_cost: act.puncture_fat,
                min_r: 1,
                max_r: 1,
                hit_bonus: -15,
                dmg_mult_pct: 100,
                arm_mult_pct: 0,
                flags: SSLOT_FL_ATK | SSLOT_FL_USABLE,
                dir_mult_pct: 100,
                sec_flags: 0,
            });
            if (act.skills & SK_THROW_NET) == 0 && (act.flags2 & FL2_GAINED_DOUBLE_GRIP) == 0 && a.is_2h() {
                act.melee_mult *= 1.25;
                act.flags2 |= FL2_GAINED_DOUBLE_GRIP;
            }
            act.quick_hands_spent = 1;
            act.passing_step_ready = 0;
            act.effects2 |= EFF2_STEADY_BRACE_BROKEN;
            act.effects2 &= !EFF2_BEARDED_BLADE;
            act.whirling_death_stacks = 0;
            true
        }
        QH_SUB_BAG_THROW => {
            if (a.flags2 & FL2_BAG_THROW_AXE) == 0 && (a.flags & FL_BAG_JAVELIN) == 0 {
                return false;
            }
            let is_taxe = (a.flags2 & FL2_BAG_THROW_AXE) != 0;
            let act = &mut b.actors[uid];
            let slot_idx = (0..(act.n_bag_weapons as usize).min(MAX_BAG_WEAPON_SLOTS))
                .find(|&k| act.bag_weapons[k].kind == BAG_WEP_THROWING);
            let old_bw = BagWeaponSlot {
                kind: if (act.flags & FL_HAS_POLEARM_WEP) != 0 {
                    BAG_WEP_REACH_2H
                } else if (act.flags2 & FL2_HAS_FIREARM) != 0 {
                    BAG_WEP_HANDGONNE
                } else if (act.flags2 & FL2_HAS_DAGGER_WEP) != 0 {
                    BAG_WEP_DAGGER
                } else {
                    BAG_WEP_OTHER_MELEE
                },
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r.max(1) as u8,
                max_r: act.pri_max_r.max(1) as u8,
                hit_bonus: act.pri_hit_b,
                dmg_min: act.dmg_min,
                dmg_max: act.dmg_max,
                arm_mult_pct: (act.arm_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                ammo: act.ammo.max(0) as u8,
                flags: (if act.is_2h() { BAG_FL_2H } else { 0 })
                    | (if act.is_ranged() { BAG_FL_RANGED } else { 0 })
                    | (if (act.flags & FL_IS_LOADED) != 0 { BAG_FL_LOADED } else { 0 }),
                _pad: 0,
            };
            if act.is_2h() && !act.is_ranged() && (act.flags & FL_HAS_POLEARM_WEP) != 0 {
                act.flags |= FL_BAG_POLEARM;
            }
            act.flags = (act.flags
                & !(FL_IS_2H | FL_IS_BOW | FL_IS_XBOW | FL_BAG_JAVELIN | FL_HAS_POLEARM_WEP | FL_HAS_CLEAVER_WEP))
                | FL_IS_RANGED
                | FL_IS_THROW;
            act.flags2 &= !(FL2_BAG_THROW_AXE
                | FL2_HAS_FIREARM
                | FL2_HAS_DAGGER_WEP
                | FL2_HAS_SWORD_WEP
                | FL2_HAS_HAMMER_WEP
                | FL2_HAS_MACE_WEP
                | FL2_HAS_SPEAR_WEP
                | FL2_HAS_FLAIL_WEP
                | FL2_FENCING_SWORD);
            act.pri_is_axe_chop = 0;
            act.skills = (act.skills & !SK_FIRE_HANDGONNE) | SK_PRIMARY_RANGED;
            act.live_spear_zero_baked = 0;
            if let Some(si) = slot_idx {
                let bw = act.bag_weapons[si];
                act.bag_weapons[si] = old_bw;
                act.pri_ap = bw.ap_cost.max(3);
                act.pri_fat = bw.fat_cost.max(0);
                act.pri_min_r = bw.min_r.max(2) as i8;
                act.pri_max_r = bw.max_r.max(3) as i8;
                act.pri_hit_b = bw.hit_bonus;
                act.pri_dist_pen = -15;
                act.ideal_range = act.pri_max_r.min(3);
                act.dmg_min = bw.dmg_min.max(15);
                act.dmg_max = bw.dmg_max.max(act.dmg_min);
                act.ammo = if bw.ammo > 0 { bw.ammo as i8 } else { act.ammo.max(3) };
                act.pri_is_pierce = if is_taxe { 0 } else { 1 };
                act.arm_mult = if bw.arm_mult_pct > 0 { (bw.arm_mult_pct as f32) * 0.01 } else if is_taxe { 1.30 } else { 0.85 };
                act.dir_mult = if bw.dir_mult_pct > 0 { (bw.dir_mult_pct as f32) * 0.01 } else if is_taxe { 0.35 } else { 0.45 };
            } else {
                act.pri_ap = 4;
                act.pri_fat = 10;
                act.pri_min_r = 2;
                act.pri_max_r = 4;
                act.pri_hit_b = 20;
                act.pri_dist_pen = -15;
                act.ideal_range = 3;
                act.ammo = act.ammo.max(3);
                act.pri_is_pierce = if is_taxe { 0 } else { 1 };
                act.arm_mult = if is_taxe { 1.30 } else { 0.85 };
                act.dir_mult = if is_taxe { 0.35 } else { 0.45 };
            }
            act.push_skill_slot(SkillSlot {
                ssid: SSID_PRIMARY_RANGED,
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r,
                max_r: act.pri_max_r,
                hit_bonus: act.pri_hit_b,
                dmg_mult_pct: 100,
                arm_mult_pct: 0,
                flags: SSLOT_FL_ATK | SSLOT_FL_RANGED | SSLOT_FL_USABLE,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                sec_flags: 0,
            });
            act.quick_hands_spent = 1;
            act.passing_step_ready = 0;
            act.effects2 |= EFF2_STEADY_BRACE_BROKEN;
            act.effects2 &= !EFF2_BEARDED_BLADE;
            act.whirling_death_stacks = 0;
            true
        }
        QH_SUB_BAG_HANDGONNE => {
            // Reforged `perk_quick_hands`: 2H Ranged <-> 2H Ranged has `twoHandedItemsCount == 0` -> 0 AP!
            if (a.flags2 & FL2_BAG_HANDGONNE) == 0 || (a.is_2h() && !a.is_ranged()) {
                return false;
            }
            let act = &mut b.actors[uid];
            let slot_idx = (0..(act.n_bag_weapons as usize).min(MAX_BAG_WEAPON_SLOTS))
                .find(|&k| act.bag_weapons[k].kind == BAG_WEP_HANDGONNE);
            let old_bw = BagWeaponSlot {
                kind: if (act.flags2 & FL2_HAS_FIREARM) != 0 {
                    BAG_WEP_HANDGONNE
                } else if (act.flags & FL_IS_THROW) != 0 {
                    BAG_WEP_THROWING
                } else if (act.flags2 & FL2_HAS_DAGGER_WEP) != 0 {
                    BAG_WEP_DAGGER
                } else {
                    BAG_WEP_OTHER_MELEE
                },
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r.max(1) as u8,
                max_r: act.pri_max_r.max(1) as u8,
                hit_bonus: act.pri_hit_b,
                dmg_min: act.dmg_min,
                dmg_max: act.dmg_max,
                arm_mult_pct: (act.arm_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                ammo: act.ammo.max(0) as u8,
                flags: (if act.is_2h() { BAG_FL_2H } else { 0 })
                    | (if act.is_ranged() { BAG_FL_RANGED } else { 0 })
                    | (if (act.flags & FL_IS_LOADED) != 0 { BAG_FL_LOADED } else { 0 }),
                _pad: 0,
            };
            act.flags = (act.flags
                & !(FL_IS_BOW | FL_IS_XBOW | FL_IS_THROW | FL_HAS_POLEARM_WEP | FL_HAS_CLEAVER_WEP))
                | FL_IS_2H
                | FL_IS_RANGED
                | FL_IS_LOADED;
            act.flags2 = (act.flags2
                & !(FL2_BAG_HANDGONNE
                    | FL2_HAS_DAGGER_WEP
                    | FL2_HAS_SWORD_WEP
                    | FL2_HAS_HAMMER_WEP
                    | FL2_HAS_MACE_WEP
                    | FL2_HAS_SPEAR_WEP
                    | FL2_HAS_FLAIL_WEP
                    | FL2_FENCING_SWORD))
                | FL2_HAS_FIREARM;
            act.pri_is_axe_chop = 0;
            act.skills |= SK_PRIMARY_RANGED | SK_FIRE_HANDGONNE | SK_RELOAD;
            act.live_spear_zero_baked = 0;
            if let Some(si) = slot_idx {
                let bw = act.bag_weapons[si];
                act.bag_weapons[si] = old_bw;
                act.pri_ap = bw.ap_cost.max(2);
                act.pri_fat = bw.fat_cost.max(0);
                act.pri_min_r = bw.min_r.max(1) as i8;
                act.pri_max_r = bw.max_r.max(2) as i8;
                act.pri_hit_b = bw.hit_bonus;
                act.dmg_min = bw.dmg_min.max(25);
                act.dmg_max = bw.dmg_max.max(act.dmg_min);
                act.arm_mult = if bw.arm_mult_pct > 0 { (bw.arm_mult_pct as f32) * 0.01 } else { 0.90 };
                act.dir_mult = if bw.dir_mult_pct > 0 { (bw.dir_mult_pct as f32) * 0.01 } else { 0.25 };
                act.ammo = if bw.ammo > 0 { bw.ammo as i8 } else { act.ammo.max(4) };
                if (bw.flags & BAG_FL_LOADED) == 0 {
                    act.flags &= !FL_IS_LOADED;
                }
            } else {
                act.pri_ap = 3;
                act.pri_fat = if act.side == 1 { 4 } else { 5 };
                act.pri_min_r = 2;
                act.pri_max_r = 2;
                act.ammo = act.ammo.max(4);
            }
            act.push_skill_slot(SkillSlot {
                ssid: SSID_FIRE_HANDGONNE,
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r,
                max_r: act.pri_max_r,
                hit_bonus: act.pri_hit_b,
                dmg_mult_pct: 100,
                arm_mult_pct: 0,
                flags: SSLOT_FL_ATK | SSLOT_FL_AOE | SSLOT_FL_RANGED | SSLOT_FL_USABLE,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                sec_flags: 0,
            });
            act.push_skill_slot(SkillSlot {
                ssid: SSID_PRIMARY_RANGED,
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r,
                max_r: act.pri_max_r,
                hit_bonus: act.pri_hit_b,
                dmg_mult_pct: 100,
                arm_mult_pct: 0,
                flags: SSLOT_FL_ATK | SSLOT_FL_RANGED | SSLOT_FL_USABLE,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                sec_flags: 0,
            });
            act.quick_hands_spent = 1;
            act.passing_step_ready = 0;
            act.effects2 |= EFF2_STEADY_BRACE_BROKEN;
            act.effects2 &= !EFF2_BEARDED_BLADE;
            act.whirling_death_stacks = 0;
            true
        }
        _ => false,
    }
}

fn ghost_attack_profile(actor: &FlatActor, kind: u8) -> AttackProfile {
    let mut prof = AttackProfile::primary_of(actor);
    prof.min_r = 1;
    prof.max_r = 1;
    prof.is_ranged = false;
    prof.ap_cost = 4;
    prof.fat_cost = match kind {
        NETHER_STEP_KIND => { prof.nether_step = true; 18 }
        _ => {
            prof.ghost_touch = true;
            prof.dir_mult = 1.0;
            prof.arm_mult = 0.0;
            10
        }
    };
    prof
}

fn nether_landing(b: &FlatBattleState, from: i16, target: i16) -> Option<i16> {
    let distance = b.map.tile_dist(from, target);
    if distance == 1 { return Some(from); }
    if distance != 2 {
        return None;
    }
    let origin = target as usize;
    b.map.neighbors[origin].iter().copied()
        .filter(|&t| t >= 0 && b.occ_actor[t as usize] < 0 && b.map.static_blocked[t as usize] == 0
            && (b.map.levels[t as usize] - b.map.levels[origin]).abs() <= 3)
        .min_by_key(|&t| b.map.tile_dist(from, t))
}

fn ghost_can_act(a: &FlatActor, flag: u64, ap: i16, fatigue: i16) -> bool {
    a.alive() && !a.is_stunned() && a.skills & flag != 0 && a.ap >= ap
        && (!a.uses_fatigue() || a.fat + a.active_skill_fat_cost(fatigue) <= a.fat_max)
}

fn is_morale_target(a: &FlatActor) -> bool {
    a.alive() && !a.is_undead() && a.morale > MORALE_FLEEING
}

fn ghost_wail_targets(b: &FlatBattleState, caster: usize, range: i32) -> impl Iterator<Item = usize> + '_ {
    let a = &b.actors[caster];
    (0..b.n_actors).filter(move |&idx| {
        let enemy = &b.actors[idx];
        is_morale_target(enemy) && enemy.side != a.side && b.map.tile_dist(a.tile, enemy.tile) <= range
    })
}

pub fn spread_ghost_grief(b: &mut FlatBattleState, uid: usize) {
    if b.actors[uid].pale.traits & GHOST_GRIEF_ECHO == 0 {
        return;
    }
    let caster = b.actors[uid];
    for t in &mut b.actors[..b.n_actors] {
        if t.alive() && t.side != caster.side && low_morale(t) && b.map.tile_dist(caster.tile, t.tile) <= 3 {
            t.pale.malaise = true;
        }
    }
}

pub fn execute_ghost_skill(b: &mut FlatBattleState, uid: usize, kind: u8, target: usize) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    let a = b.actors[uid];
    if kind == BANSHEE_WAIL_KIND {
        if a.pale.banshee_used || !ghost_can_act(&a, SK_PALE_BANSHEE_WAIL, 6, 22) {
            return false;
        }
        b.actors[uid].pale.banshee_used = true;
        b.actors[uid].ap -= 6;
        if a.uses_fatigue() { b.actors[uid].fat += a.active_skill_fat_cost(22); }
        b.actors[uid].used_skill = 1;
        let extra = if a.perks & PERK_FEARSOME != 0 { ((b.actor_effective_bravery(uid) - 15.0) * 0.15).floor().max(0.0) as i32 } else { 0 }
            + if a.pale.traits & GHOST_WAILING != 0 { 5 } else { 0 };
        for ti in 0..b.n_actors {
            let e = b.actors[ti];
            if !is_morale_target(&e) || e.side == a.side { continue; }
            let distance = b.map.tile_dist(a.tile, e.tile);
            if distance <= 4 {
                check_morale(b, ti, -((25 - 5 * distance).max(5) + extra));
                if b.actors[ti].morale < e.morale {
                    b.actors[ti].pale.malaise = true;
                    if a.pale.traits & GHOST_GRIEF_ECHO != 0 {
                        apply_direct_hp_damage(b, uid, ti, 12);
                    }
                }
            }
        }
        spread_ghost_grief(b, uid);
        return true;
    }
    if target >= b.n_actors || !b.actors[target].alive() || b.actors[target].side == a.side {
        return false;
    }
    let t = b.actors[target];
    let distance = b.map.tile_dist(a.tile, t.tile);
    let elevation = (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs();
    match kind {
        NETHER_STEP_KIND => {
            if !ghost_can_act(&a, SK_PALE_NETHER_STEP, 4, 18) || a.is_rooted()
                || a.pale.nether_round == b.round as i16 || elevation > 1 {
                return false;
            }
            let Some(landing) = nether_landing(b, a.tile, t.tile) else { return false; };
            if landing != a.tile {
                b.occ_actor[a.tile as usize] = -1;
                b.occ_actor[landing as usize] = uid as i16;
                b.actors[uid].tile = landing;
            }
            b.actors[uid].pale.nether_round = b.round as i16;
            let prof = ghost_attack_profile(&a, kind);
            execute_attack(b, uid, target, &prof);
            if !b.actors[target].alive() {
                b.actors[uid].pale.ward = b.actors[uid].pale.ward.max(1);
            }
            true
        }
        HORRIFIC_WAIL_KIND => {
            if !ghost_can_act(&a, SK_PALE_HORRIFIC_WAIL, 5, 18) || !(1..=3).contains(&distance) || elevation > 4 {
                return false;
            }
            b.actors[uid].ap -= 5;
            if a.uses_fatigue() { b.actors[uid].fat += a.active_skill_fat_cost(18); }
            b.actors[uid].used_skill = 1;
            let brav = b.actor_effective_bravery(uid);
            let extra = if a.perks & PERK_FEARSOME != 0 {
                ((brav - 15.0) * 0.20).floor().max(0.0) as i32
            } else { ((brav - 100.0) * 0.15).floor().max(0.0) as i32 }
                + if a.pale.traits & GHOST_WAILING != 0 { 5 } else { 0 };
            for _ in 0..2 {
                if !b.actors[target].alive() { break; }
                let previous = b.actors[target].morale;
                check_morale(b, target, -extra);
                if b.actors[target].morale < previous {
                    b.actors[target].pale.shaken_stacks = b.actors[target].pale.shaken_stacks.saturating_add(1);
                    if a.pale.traits & GHOST_GRIEF_ECHO != 0 {
                        apply_direct_hp_damage(b, uid, target, 12);
                    }
                }
            }
            spread_ghost_grief(b, uid);
            true
        }
        GHOST_TOUCH_KIND => {
            if !ghost_can_act(&a, SK_PALE_GHOST_TOUCH, 4, 10) || distance != 1 || elevation > 1 {
                return false;
            }
            execute_attack(b, uid, target, &ghost_attack_profile(&a, kind));
            true
        }
        _ => false,
    }
}

fn ghost_policy_action(b: &FlatBattleState, uid: usize, foes: &[usize]) -> Option<CandidateAction> {
    let a = &b.actors[uid];
    if !a.pale.banshee_used && ghost_can_act(a, SK_PALE_BANSHEE_WAIL, 6, 22)
        && ghost_wail_targets(b, uid, 4).take(3).count() >= 3 {
        return Some(CandidateAction { kind: BANSHEE_WAIL_KIND, dest_tile: a.tile, target_uid: -1, prio_q: 135 });
    }
    let mut best: Option<CandidateAction> = None;
    for &target in foes {
        let t = &b.actors[target];
        let distance = b.map.tile_dist(a.tile, t.tile);
        let height = (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs();
        let candidate = if ghost_can_act(a, SK_PALE_NETHER_STEP, 4, 18) && !a.is_rooted()
            && a.pale.nether_round != b.round as i16 && height <= 1 && nether_landing(b, a.tile, t.tile).is_some()
            && (distance == 2 || a.pale.ward == 0 || t.hp <= 25) {
            Some((NETHER_STEP_KIND, 105 + if t.hp <= 25 { 25 } else { 0 } + if t.is_ranged() { 10 } else { 0 }))
        } else if ghost_can_act(a, SK_PALE_HORRIFIC_WAIL, 5, 18) && is_morale_target(t)
            && (1..=3).contains(&distance) && height <= 4 && (t.mdef >= 15 || t.ap_max > 8 || t.is_2h()) {
            Some((HORRIFIC_WAIL_KIND, 90 + t.mdef.clamp(0, 30)))
        } else if ghost_can_act(a, SK_PALE_GHOST_TOUCH, 4, 10) && distance == 1 && height <= 1 {
            Some((GHOST_TOUCH_KIND, 80 + if t.hp <= 25 { 20 } else { 0 }))
        } else { None };
        if let Some((kind, prio_q)) = candidate {
            if best.is_none_or(|prior| prio_q > prior.prio_q) {
                best = Some(CandidateAction { kind, dest_tile: a.tile, target_uid: target as i16, prio_q });
            }
        }
    }
    best
}

fn puncture_profile(a: &FlatActor) -> AttackProfile {
    let mut profile = AttackProfile::primary_of(a);
    let (p_ap, p_fat) = a.slot_ap_fat(SSID_PUNCTURE, i16::from(a.puncture_ap), i16::from(a.puncture_fat));
    let (p_rmin, p_rmax) = a.slot_range(SSID_PUNCTURE, 1, 1);
    profile.is_puncture = true;
    profile.is_ranged = false;
    profile.min_r = p_rmin;
    profile.max_r = p_rmax;
    profile.ap_cost = p_ap;
    profile.fat_cost = p_fat;
    profile.fat_is_final = true;
    profile.hit_bonus = -15;
    profile.dir_mult = 1.0;
    profile.arm_mult = 0.0;
    profile
}

fn can_ally_escape_under_cover(b: &FlatBattleState, au: usize) -> bool {
    let al = &b.actors[au];
    if !al.alive() || al.is_turn_done != 0 || al.is_stunned() || al.is_rooted() || al.morale == MORALE_FLEEING || al.ap < 2 {
        return false;
    }
    let (fw_ap, fw_fat) = al.slot_ap_fat(SSID_FOOTWORK, 3, 20);
    if (al.skills & SK_FOOTWORK) != 0 && al.ap >= fw_ap && (!al.uses_fatigue() || al.fat + fw_fat <= al.fat_max) {
        return false;
    }
    let nb = al.tile;
    b.map.neighbors[nb as usize].iter().any(|&escape| {
        escape >= 0
            && b.occ_actor[escape as usize] < 0
            && b.map.static_blocked[escape as usize] == 0
            && b.map.bad_terrain[escape as usize] == 0
            && (b.map.levels[escape as usize] - b.map.levels[nb as usize]).abs() <= 1
            && zoc_count_at(b, escape, al.side) == 0
    })
}

fn spawn_warhound_companion(b: &mut FlatBattleState, owner_uid: usize, tile: i16) -> bool {
    if b.n_actors >= MAX_ACTORS || tile < 0 || b.occ_actor[tile as usize] >= 0 || b.map.static_blocked[tile as usize] != 0 {
        return false;
    }
    let side = b.actors[owner_uid].side;
    let orig_side = b.actors[owner_uid].orig_side;
    let nu = b.n_actors;
    let mut m = FlatActor::default();
    m.uid = nu as u16;
    m.side = side;
    m.orig_side = orig_side;
    m.faction = 2;
    m.tile = tile;
    m.flags = FL_ALIVE | FL_SUMMON | FL_BEAST;
    m.morale = MORALE_STEADY;
    m.hp_max = 60;
    m.hp = 60;
    m.body_arm_max = 30;
    m.body_arm = 30;
    m.ap_max = 10;
    m.ap = 10;
    m.fat_max = 120;
    m.msk = 55;
    m.r1_msk_unbaked = 55.0;
    m.mdef = 20;
    m.r1_mdef_unbaked = 20.0;
    m.rdef = 15;
    m.r1_rdef_unbaked = 15.0;
    m.init = 125;
    m.dmg_min = 20;
    m.dmg_max = 35;
    m.arm_mult = 0.60;
    m.dir_mult = 0.25;
    m.pri_ap = 3;
    m.pri_fat = 6;
    m.skills = SK_PRIMARY_MELEE;
    b.actors[nu] = m;
    b.occ_actor[tile as usize] = nu as i16;
    b.push_tq(nu as u16);
    b.n_actors += 1;
    true
}

fn apply_gen82_tactics(b: &mut FlatBattleState, uid: usize, foes: &[usize], zoc: i32, _nearest: i32) -> Option<u8> {
    let a = b.actors[uid];
    if a.is_rooted() || (a.effects & EFF_COVERED_BY_ALLY) != 0 {
        return None;
    }
    // P10: Companion warhound unleash vs Ghost/Banshee (<=2 tiles) or unacted Orc Berserker threatening fragile ally!
    if (a.flags2 & FL2_HAS_UNLEASH_PET) != 0 && b.n_actors < MAX_ACTORS && a.ap >= 3 {
        let pet_fat = a.active_skill_fat_cost(15);
        if !a.uses_fatigue() || a.fat + pet_fat <= a.fat_max {
            let mut urgent_foes: [usize; 8] = [0; 8];
            let mut n_urg = 0usize;
            for &fi in foes {
                let fe = &b.actors[fi];
                if fe.morale == MORALE_FLEEING || b.map.tile_dist(a.tile, fe.tile) > 2 || n_urg >= 8 {
                    continue;
                }
                if (fe.flags2 & (FL2_IS_ENEMY_GHOST | FL2_PALE_GHOST)) != 0 {
                    urgent_foes[n_urg] = fi;
                    n_urg += 1;
                } else if (fe.flags2 & FL2_IS_ORC_BERSERKER) != 0 && fe.is_turn_done == 0 && !fe.is_rooted() {
                    let threatens_frag = (0..b.n_actors).any(|ai| {
                        let al = &b.actors[ai];
                        al.alive() && al.side == a.side && !al.has_shield() && (al.flags & FL_SUMMON) == 0
                            && (al.is_ranged() || al.hp_pct() <= 0.55)
                            && b.map.tile_dist(a.tile, al.tile) <= 2 && b.map.tile_dist(al.tile, fe.tile) <= 2
                    });
                    if threatens_frag {
                        urgent_foes[n_urg] = fi;
                        n_urg += 1;
                    }
                }
            }
            if n_urg > 0 {
                let mut best_pt: i16 = -1;
                let mut best_psc = -9999.0f32;
                for d in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][d];
                    if nb < 0 || b.occ_actor[nb as usize] >= 0 || b.map.static_blocked[nb as usize] != 0
                        || (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() > 1
                    {
                        continue;
                    }
                    let mut adj_foes = 0i32;
                    let mut adj_allies = 0i32;
                    for d2 in 0..6 {
                        let n2 = b.map.neighbors[nb as usize][d2];
                        if n2 >= 0 && b.occ_actor[n2 as usize] >= 0 && (b.map.levels[n2 as usize] - b.map.levels[nb as usize]).abs() <= 1 {
                            let occ = &b.actors[b.occ_actor[n2 as usize] as usize];
                            if occ.alive() {
                                if occ.side == a.side { adj_allies += 1; }
                                else if occ.morale != MORALE_FLEEING { adj_foes += 1; }
                            }
                        }
                    }
                    let touches_urg = urgent_foes[..n_urg].iter().any(|&ufi| {
                        let uft = b.actors[ufi].tile;
                        b.map.tile_dist(nb, uft) == 1 && (b.map.levels[nb as usize] - b.map.levels[uft as usize]).abs() <= 1
                    });
                    if !touches_urg || adj_foes >= 3 {
                        continue;
                    }
                    let sc = 60.0 + (adj_allies.min(3) as f32) * 6.0 + if adj_foes == 1 { 28.0 } else { 14.0 };
                    if sc > best_psc {
                        best_psc = sc;
                        best_pt = nb;
                    }
                }
                if best_pt >= 0 && spawn_warhound_companion(b, uid, best_pt) {
                    b.actors[uid].ap -= 3;
                    if b.actors[uid].uses_fatigue() {
                        b.actors[uid].fat = (b.actors[uid].fat + pet_fat).min(b.actors[uid].fat_max);
                    }
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].flags2 &= !FL2_HAS_UNLEASH_PET;
                    return Some(1);
                }
            }
        }
    }

    let primary = AttackProfile::primary_of(&a);
    // P4/P5: Shield Bash / Knock Back vs unacted 2H threat when `zoc == 1`, ample stamina, and not breaking allied melee DPS!
    if zoc == 1 && !a.is_ranged() && a.has_shield() && a.ap >= 4 {
        for &target in foes {
            let e = b.actors[target];
            if b.map.tile_dist(a.tile, e.tile) != 1
                || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() > 1
                || e.is_turn_done != 0 || e.is_stunned() || e.morale == MORALE_FLEEING || !e.is_2h() || e.is_ranged()
            {
                continue;
            }
            let expected_hp = expected_damage_against(b, uid, target, &primary).0;
            if expected_hp * (calc_hitchance(b, uid, target, &primary) as f32 / 100.0) >= 11.0 {
                continue;
            }
            if (a.skills & SK_SHIELD_BASH) != 0 && e.daze_turns == 0 && (e.flags2 & FL2_IMM_DAZE) == 0 {
                let mut profile = primary;
                profile.is_shield_bash = true;
                profile.fat_cost = shield_bash_fat(&a);
                profile.ap_cost = 4;
                profile.hit_bonus = 25;
                let bash_f = a.active_skill_fat_cost(profile.fat_cost);
                let ok_fat = !a.uses_fatigue() || a.fat + bash_f + 22 <= a.fat_max;
                if ok_fat && calc_hitchance(b, uid, target, &profile) >= 50 {
                    execute_attack(b, uid, target, &profile);
                    return Some(1);
                }
            } else if (a.skills & SK_KNOCK_BACK) != 0 && (e.flags & FL_IMM_KB) == 0 && !e.is_rooted() && (e.effects & EFF_INDOMITABLE) == 0 {
                let kb_f = a.active_skill_fat_cost(20);
                let ok_fat = !a.uses_fatigue() || a.fat + kb_f + 22 <= a.fat_max;
                let ally_ready = (0..b.n_actors).any(|ai| {
                    let al = &b.actors[ai];
                    ai != uid && al.alive() && al.side == a.side && al.is_turn_done == 0
                        && !al.is_stunned() && !al.is_ranged() && !al.is_chief()
                        && b.map.tile_dist(al.tile, e.tile) <= (al.pri_max_r.max(1) as i32)
                });
                if ok_fat && !ally_ready {
                    let mut has_push = false;
                    for d_p in 0..6 {
                        if b.map.neighbors[a.tile as usize][d_p] == e.tile {
                            let pt = b.map.neighbors[e.tile as usize][d_p];
                            if pt >= 0 && b.occ_actor[pt as usize] < 0 && b.map.static_blocked[pt as usize] == 0
                                && (b.map.levels[pt as usize] - b.map.levels[e.tile as usize]) <= 1
                            {
                                has_push = true;
                            }
                            break;
                        }
                    }
                    if has_push {
                        let mut profile = primary;
                        profile.is_knockback = true;
                        profile.ap_cost = 4;
                        profile.fat_cost = 20;
                        profile.hit_bonus = 25;
                        profile.dmg_mult = 0.0;
                        if calc_hitchance(b, uid, target, &profile) >= 50 {
                            execute_attack(b, uid, target, &profile);
                            return Some(1);
                        }
                    }
                }
            }
        }
    }
    None
}

fn can_cast_weaken(a: &FlatActor, round: u16) -> bool {
    a.skills & SK_PALE_WEAKEN != 0 && a.ap >= i16::from(a.weaken_ap)
        && a.weaken_cast_round != round
        && (!a.uses_fatigue() || a.fat + a.active_skill_fat_cost(i16::from(a.weaken_fat)) <= a.fat_max)
}

pub fn execute_weaken(b: &mut FlatBattleState, uid: usize, target: usize) -> bool {
    if uid >= b.n_actors || target >= b.n_actors {
        return false;
    }
    let a = &b.actors[uid];
    let t = &b.actors[target];
    if !a.alive() || !t.alive() || a.side == t.side || !can_cast_weaken(a, b.round)
        || !(2..=i32::from(a.weaken_range)).contains(&b.map.tile_dist(a.tile, t.tile)) {
        return false;
    }
    let side = a.side;
    let aoe = a.weaken_aoe;
    let duration = if a.perks & PERK_NECRO_GRANDMASTER != 0 { 3 } else { 2 };
    let will = if a.will > 0 { a.will } else { (a.brav - 20).max(0) };
    let penalty = (2 + will / 20).min(100) as i8;
    let adjacent = b.map.neighbors[t.tile as usize];
    let caster = &mut b.actors[uid];
    caster.ap -= i16::from(caster.weaken_ap);
    if caster.uses_fatigue() {
        caster.fat += caster.active_skill_fat_cost(i16::from(caster.weaken_fat));
    }
    caster.weaken_cast_round = b.round;
    caster.used_skill = 1;
    let damage = b.rng.randint(12, 20) as i16;
    apply_direct_hp_damage(b, uid, target, damage);
    if b.actors[target].alive() {
        b.actors[target].weaken_turns = duration;
        b.actors[target].weaken_penalty = penalty;
        for (i, actor) in b.actors[..b.n_actors].iter_mut().enumerate() {
            if i == target {
                actor.prey_turns = duration;
                actor.effects |= EFF_PALE_PREY;
            } else {
                actor.prey_turns = 0;
                actor.effects &= !EFF_PALE_PREY;
            }
        }
    }
    if aoe {
        for tile in adjacent.into_iter().filter(|&tile| tile >= 0) {
            let neighbor = b.occ_actor[tile as usize];
            if neighbor < 0 || b.actors[neighbor as usize].side == side {
                continue;
            }
            let neighbor = neighbor as usize;
            apply_direct_hp_damage(b, uid, neighbor, damage / 2);
            if b.actors[neighbor].alive() {
                b.actors[neighbor].weaken_turns = duration;
                b.actors[neighbor].weaken_penalty = penalty;
            }
        }
    }
    true
}

fn weaken_target_score(b: &FlatBattleState, uid: usize, target: usize) -> f32 {
    let caster = &b.actors[uid];
    let enemy = &b.actors[target];
    let dist = b.map.tile_dist(caster.tile, enemy.tile);
    if !(2..=i32::from(caster.weaken_range)).contains(&dist) {
        return 0.0;
    }
    let splash = if caster.weaken_aoe {
        b.map.neighbors[enemy.tile as usize].iter()
            .any(|&t| t >= 0 && b.occ_actor[t as usize] >= 0
                && b.actors[b.occ_actor[t as usize] as usize].side != caster.side)
    } else {
        false
    };
    if enemy.hp <= 16 || splash || enemy.prey_turns == 0 {
        enemy_threat_score(enemy) + if splash { 25.0 } else { 0.0 }
            + if enemy.hp <= 16 { 25.0 } else { 0.0 }
    } else {
        0.0
    }
}

/// Exact BGP Possess Undead execution (uses per-actor `possess_ap / possess_fat / possess_range`:
/// base 4 AP / 16 Fat / 99R; mastered 3 AP / 12 Fat / 99R; stores caster Will `possess_will`, +1 turn for Grandmaster).
pub fn execute_possess_skill(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    let (ap_c, fc) = if b.actors[uid].is_chief() {
        ((b.actors[uid].possess_ap as i16).clamp(1, 9), b.actors[uid].active_skill_fat_cost((b.actors[uid].possess_fat as i16).max(0)))
    } else {
        b.actors[uid].slot_ap_fat(SSID_POSSESS_UNDEAD, 3, 10)
    };
    let max_rng = (b.actors[uid].possess_range as i32).max(1);
    if b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile) > max_rng {
        return false;
    }
    if b.actors[uid].ap < ap_c || (b.actors[uid].uses_fatigue() && b.actors[uid].fat + fc > b.actors[uid].fat_max) {
        return false;
    }
    let dur = 2 + if (b.actors[uid].perks & PERK_NECRO_GRANDMASTER) != 0 { 1 } else { 0 };
    let caster_w = if b.actors[uid].will > 0 { b.actors[uid].will } else { (b.actors[uid].brav - 20).max(0) };
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fc).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.actors[ti].possessed_turns = dur;
    b.actors[ti].possess_will = if b.actors[uid].is_chief() { caster_w } else { 0 };
    b.actors[ti].effects |= EFF_POSSESSED;
    if b.actors[ti].is_turn_done == 0 {
        b.actors[ti].ap += 3;
    }
    true
}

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
    if (e.flags2 & FL2_IS_ORC_BERSERKER) != 0 {
        sc += 24.0 + (e.berserk_rage_stacks as f32) * 10.0;
    }
    if (e.flags2 & FL2_HAS_WARCRY) != 0 { sc += 18.0; }
    if (e.effects & EFF_SHIELDWALL) != 0 && (e.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) == 0 && (e.effects & EFF_CHAMPION) == 0 {
        sc -= 12.0;
    }
    if e.morale == MORALE_FLEEING { sc *= 0.25; }
    if e.is_stunned() || e.disarm_turns > 0 { sc *= 0.45; }
    sc
}

/// Compute allied non-Lone-Wolf melee formation centroid anchor tile, count of other non-LW melee allies,
/// and minimum distance from any allied ranged/caster backliner to any non-fleeing enemy (`99` if none).
pub fn melee_formation_anchor_tile(b: &FlatBattleState, uid: usize, side: u8) -> (i16, usize, i32) {
    let mut tiles = [0i16; MAX_ACTORS];
    let mut cnt = 0usize;
    let mut sx = 0.0f32;
    let mut sy = 0.0f32;
    let mut min_backline_foe_d = 99i32;
    for j in 0..b.n_actors {
        if j == uid {
            continue;
        }
        let al = &b.actors[j];
        if !al.alive() || al.non_combatant() || al.side != side || al.is_summon() || al.tile < 0 {
            continue;
        }
        if al.is_ranged() || al.is_chief() {
            for k in 0..b.n_actors {
                let fe = &b.actors[k];
                if fe.alive()
                    && !fe.non_combatant()
                    && !fe.is_immobile_mortar()
                    && fe.side != side
                    && fe.tile >= 0
                    && fe.morale != MORALE_FLEEING
                {
                    let d = b.map.tile_dist(al.tile, fe.tile);
                    if d < min_backline_foe_d {
                        min_backline_foe_d = d;
                    }
                }
            }
            continue;
        }
        if (al.perks & PERK_LONE_WOLF) != 0 {
            continue;
        }
        tiles[cnt] = al.tile;
        cnt += 1;
        sx += b.map.pos_x[al.tile as usize] as f32;
        sy += b.map.pos_y[al.tile as usize] as f32;
    }
    if cnt < 2 {
        return (-1, cnt, min_backline_foe_d);
    }
    let cx = sx / (cnt as f32);
    let cy = sy / (cnt as f32);
    let mut anchor: i16 = -1;
    let mut best_sq = 1e9f32;
    for &t in &tiles[..cnt] {
        let dx = b.map.pos_x[t as usize] as f32 - cx;
        let dy = b.map.pos_y[t as usize] as f32 - cy;
        let d2 = dx * dx + dy * dy;
        if d2 < best_sq {
            best_sq = d2;
            anchor = t;
        }
    }
    (anchor, cnt, min_backline_foe_d)
}

#[inline]
pub fn ranged_snipe_adjust(a: &FlatActor, e: &FlatActor, is_lethal: bool, any_unsh_or_hvt: bool) -> (bool, bool, f32) {
    let is_rng_or_caster = e.morale != MORALE_FLEEING && (e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0);
    let is_unsh_2h = e.morale != MORALE_FLEEING
        && !e.has_shield()
        && (e.is_2h() || e.pri_max_r >= 2 || (e.flags2 & FL2_IS_ORC_BERSERKER) != 0);
    let has_ta = (a.effects & EFF_TAKE_AIM) != 0;
    let bonus = if e.morale == MORALE_FLEEING && any_unsh_or_hvt {
        -40.0
    } else if is_rng_or_caster {
        40.0 + if has_ta { 12.0 } else { 0.0 }
    } else if is_unsh_2h {
        38.0 + if (a.flags & FL_IS_XBOW) != 0 { 10.0 } else { 0.0 } + if has_ta { 8.0 } else { 0.0 }
    } else if !e.has_shield() && e.morale != MORALE_FLEEING {
        14.0
    } else if e.has_shield() && !is_lethal && any_unsh_or_hvt {
        let tot_arm = (e.body_arm as i32) + (e.head_arm as i32);
        let heavy_sh_pen = if tot_arm >= 300 { 32.0 } else if tot_arm >= 200 { 16.0 } else { 0.0 };
        -30.0
            - heavy_sh_pen
            - if (e.effects & EFF_SHIELDWALL) != 0 { 22.0 } else { 0.0 }
            - if (e.flags & FL_SKELETON) != 0 && (a.flags & (FL_IS_BOW | FL_IS_XBOW)) != 0 { 18.0 } else { 0.0 }
    } else {
        0.0
    };
    (is_rng_or_caster, is_unsh_2h, bonus)
}

#[inline]
pub fn is_armor_breaker_melee(a: &FlatActor) -> bool {
    !a.is_ranged()
        && !a.is_chief()
        && (a.arm_mult >= 1.45
            || a.secondary_attack_slot()
                .map_or(false, |sl| (sl.sec_flags16() & SEC_FL_MIN10_ARMOR_ONLY) != 0))
}

/// Evaluate exposure of a candidate Reach-2 tile to active enemy melee AoE attacks:
/// (1) Collinear 2-tile `Split` ray behind an engaged frontliner (`+48.0`) or empty hex (`+20.0`);
/// (2) 2-tile `Reap` multi-ally arc (`+34.0`);
/// (3) Unengaged enemy 1-step 2H `Swing`/`Shatter`/`Thresh`/`Round Swing` hitting `tile` + >=1 ally (`+22.0`).
pub fn enemy_aoe_reach2_exposure_penalty(b: &FlatBattleState, uid: usize, tile: i16, foes: &[usize]) -> f32 {
    if tile < 0 || (tile as usize) >= b.map.n_tiles {
        return 0.0;
    }
    let a = &b.actors[uid];
    let side = a.side;
    let tl = b.map.levels[tile as usize];
    let mut pen = 0.0f32;
    for &fi in foes {
        let fe = &b.actors[fi];
        if !fe.alive() || fe.tile < 0 || fe.morale == MORALE_FLEEING || fe.is_stunned() || fe.disarm_turns > 0 {
            continue;
        }
        let d = b.map.tile_dist(fe.tile, tile);
        if d > 2 {
            continue;
        }
        let fe_lvl = b.map.levels[fe.tile as usize];
        // (1) Collinear 2-tile `Split` ray (`fe.tile --d0--> mid --d0--> tile`)
        if d == 2 && (fe.skills & SK_AOE_SPLIT) != 0 {
            for d0 in 0..6 {
                let mid = b.map.neighbors[fe.tile as usize][d0];
                if mid < 0 {
                    continue;
                }
                let (line, nl) = aoe_split_tiles(&b.map, fe.tile, mid);
                if nl == 2 && line[1] == tile {
                    let occ = b.occ_actor[mid as usize];
                    if occ >= 0 && occ as usize != uid && b.actors[occ as usize].alive() && b.actors[occ as usize].side == side {
                        pen += 48.0;
                    } else if occ < 0 && b.map.static_blocked[mid as usize] == 0 {
                        pen += 20.0;
                    }
                    break;
                }
            }
        }
        // (2) 2-tile `Reap` multi-ally arc
        if d == 2
            && (fe.skills & SK_AOE_THRESH_REAP) != 0
            && (fe.flags2 & FL2_AOE_IS_REAP) != 0
            && (tl - fe_lvl).abs() <= 1
        {
            let mut reap_multi = false;
            let check_reap_aim = |aim: i16| -> bool {
                let (tiles_r, nr) = aoe_reap_or_thresh_tiles(&b.map, fe.tile, aim, true);
                let mut hits_me = false;
                let mut hits_other_ally = false;
                for &rt in &tiles_r[..nr] {
                    if rt == tile {
                        hits_me = true;
                    } else if rt >= 0 {
                        let occ = b.occ_actor[rt as usize];
                        if occ >= 0 && occ as usize != uid && b.actors[occ as usize].alive() && b.actors[occ as usize].side == side {
                            hits_other_ally = true;
                        }
                    }
                }
                hits_me && hits_other_ally
            };
            if check_reap_aim(tile) {
                reap_multi = true;
            } else {
                for j in 0..b.n_actors {
                    if j == uid {
                        continue;
                    }
                    let al = &b.actors[j];
                    if al.alive() && al.side == side && al.tile >= 0 && b.map.tile_dist(fe.tile, al.tile) == 2 {
                        if check_reap_aim(al.tile) {
                            reap_multi = true;
                            break;
                        }
                    }
                }
            }
            if reap_multi {
                pen += 34.0;
            }
        }
        // (3) Unengaged 1-step 2H `Swing`/`Shatter`/`Thresh`/`Round Swing` hitting `tile` + >=1 ally
        if d == 2
            && fe.ap_max >= 8
            && !fe.is_rooted()
            && zoc_count_at(b, fe.tile, fe.side) == 0
            && ((fe.skills & SK_AOE_SWEEP) != 0 || ((fe.skills & SK_AOE_THRESH_REAP) != 0 && (fe.flags2 & FL2_AOE_IS_REAP) == 0))
        {
            let has_360 = (fe.skills & SK_AOE_THRESH_REAP) != 0 && (fe.flags2 & FL2_AOE_IS_REAP) == 0;
            let has_arc = (fe.skills & SK_AOE_SWEEP) != 0;
            let mut step_aoe_hit = false;
            for d0 in 0..6 {
                let st = b.map.neighbors[fe.tile as usize][d0];
                if st < 0 || b.occ_actor[st as usize] >= 0 || b.map.static_blocked[st as usize] != 0 {
                    continue;
                }
                let st_lvl = b.map.levels[st as usize];
                if (st_lvl - fe_lvl).abs() > 1 || b.map.tile_dist(st, tile) != 1 || (tl - st_lvl).abs() > 1 {
                    continue;
                }
                for d1 in 0..6 {
                    let nb = b.map.neighbors[st as usize][d1];
                    if nb < 0 || nb == tile || (b.map.levels[nb as usize] - st_lvl).abs() > 1 {
                        continue;
                    }
                    let occ = b.occ_actor[nb as usize];
                    if occ < 0 || occ as usize == uid {
                        continue;
                    }
                    let al = &b.actors[occ as usize];
                    if !al.alive() || al.side != side {
                        continue;
                    }
                    if has_360 {
                        step_aoe_hit = true;
                        break;
                    }
                    if has_arc {
                        for &aim in &[tile, nb] {
                            let (arc, na) = aoe_swing_tiles(&b.map, st, aim);
                            if arc[..na].contains(&tile) && arc[..na].contains(&nb) {
                                step_aoe_hit = true;
                                break;
                            }
                        }
                        if step_aoe_hit {
                            break;
                        }
                    }
                }
                if step_aoe_hit {
                    break;
                }
            }
            if step_aoe_hit {
                pen += 22.0;
            }
        }
    }
    pen.min(85.0)
}

/// Gate `Footwork` (`kind = 19`) ZoC disengage for healthy 1-tile melee frontliners so 2H Greatswords /
/// 1H Hammers / Shieldbearers stay in the melee line instead of retreating onto rear hills mid-battle.
#[inline]
pub fn melee_1tile_needs_footwork_escape(a: &FlatActor, my_zoc: i32) -> bool {
    if a.is_ranged() || a.is_chief() {
        return true;
    }
    let pri = AttackProfile::primary_of(a);
    if !a.has_shield() && pri.max_r >= 2 {
        return true;
    }
    a.hp_pct() < 0.55
        || (a.body_arm < 45 && a.hp_pct() < 0.72)
        || (my_zoc >= 3 && a.hp_pct() < 0.80)
        || (!a.has_shield() && my_zoc >= 2 && a.hp_pct() < 0.68)
        || (!a.is_undead() && a.morale <= MORALE_BREAKING)
}

/// Kinematic intercept check for fleeing enemies: returns true when `foe_uid` is free of ZoC/CC,
/// moving toward the nearest passable map edge, no ally is positioned to cut it off, and `uid`
/// cannot close the gap before `foe_uid` escapes off the map.
pub fn is_unreachable_fleeing_foe(b: &FlatBattleState, uid: usize, foe_uid: usize) -> bool {
    let a = &b.actors[uid];
    let fe = &b.actors[foe_uid];
    if !a.alive() || a.tile < 0 || !fe.alive() || fe.tile < 0 {
        return false;
    }
    if fe.morale != MORALE_FLEEING || fe.is_stunned() || fe.is_rooted() {
        return false;
    }
    if zoc_count_at(b, fe.tile, fe.side) > 0 {
        return false;
    }
    let d = b.map.tile_dist(a.tile, fe.tile);
    let my_step_ap = if (a.perks & PERK_PATHFINDER) != 0 {
        2
    } else if b.map.bad_terrain[a.tile as usize] != 0 {
        3
    } else {
        2
    };
    let fat_steps = if a.uses_fatigue() {
        ((a.fat_max - a.fat).max(0) / 4).max(0) as i32
    } else {
        99
    };
    let cur_steps = ((a.ap.max(0) as i32) / my_step_ap).min(fat_steps);
    let pri = AttackProfile::primary_of(a);
    let eff_reach = if a.is_ranged() && !is_ranged_ammo_depleted(a) {
        pri.max_r.max(6)
    } else {
        pri.max_r.max(1)
    };
    if d <= cur_steps + eff_reach || d <= 4 {
        return false;
    }
    let max_x = (b.map.width as i16) - 1;
    let max_y = (b.map.height as i16) - 1;
    let mut best_border: i16 = -1;
    let mut d_foe_edge = 999i32;
    for ti in 0..b.map.n_tiles {
        let px = b.map.pos_x[ti];
        let py = b.map.pos_y[ti];
        if px != 0 && px != max_x && py != 0 && py != max_y {
            continue;
        }
        if b.map.static_blocked[ti] != 0 {
            continue;
        }
        let occ = b.occ_actor[ti];
        if occ >= 0 && occ != foe_uid as i16 {
            continue;
        }
        let de = b.map.tile_dist(fe.tile, ti as i16);
        if de < d_foe_edge {
            d_foe_edge = de;
            best_border = ti as i16;
        }
    }
    if best_border < 0 {
        return false;
    }
    for j in 0..b.n_actors {
        let al = &b.actors[j];
        if al.alive() && !al.non_combatant() && al.side == a.side && al.tile >= 0
            && !al.is_stunned() && al.morale != MORALE_FLEEING
        {
            if b.map.tile_dist(al.tile, best_border) <= d_foe_edge + 1 || b.map.tile_dist(al.tile, fe.tile) <= 2 {
                return false;
            }
        }
    }
    let d_me_edge = b.map.tile_dist(a.tile, best_border);
    if d_foe_edge + 1 >= d_me_edge {
        return false;
    }
    let v_me = ((a.ap_max.max(2) as i32) / 2).max(1);
    let v_foe = ((fe.ap_max.max(4) as i32) / 2).max(2);
    let free_pre = if fe.is_turn_done != 0 && a.effective_initiative() > fe.effective_initiative() {
        1
    } else {
        0
    };
    if v_me <= v_foe && d > cur_steps + free_pre * v_me + eff_reach {
        return true;
    }
    let foe_escape_turns = if d_foe_edge <= 0 { 1 } else { (d_foe_edge + v_foe - 1) / v_foe };
    let me_int_dist = (d_me_edge - eff_reach).max(0);
    let me_int_turns = if me_int_dist <= 0 { 0 } else { (me_int_dist + v_me - 1) / v_me };
    me_int_turns > foe_escape_turns
}

/// Evaluate real pre-contact threats for a 0-ZoC Shieldbearer:
/// returns `(imminent_melee, in_range_shooters)` using actual enemy weapon ranges,
/// LoS, engagement state, and turn order (`is_turn_done == 0` or higher initiative).
pub fn shieldwall_precontact_threat(b: &FlatBattleState, uid: usize, foes: &[usize]) -> (bool, usize) {
    let a = &b.actors[uid];
    if a.tile < 0 {
        return (false, 0);
    }
    let my_lvl = b.map.levels[a.tile as usize] as i32;
    let my_init = a.effective_initiative();
    let mut imminent_melee = false;
    let mut in_range_shooters = 0usize;
    for &fi in foes {
        let e = &b.actors[fi];
        if !e.alive() || e.tile < 0 || e.morale == MORALE_FLEEING || e.is_stunned() {
            continue;
        }
        let e_zoc = zoc_count_at(b, e.tile, e.side);
        if e_zoc > 0 {
            continue;
        }
        let acts_before_next = e.is_turn_done == 0 || e.effective_initiative() > my_init;
        if !acts_before_next {
            continue;
        }
        let df = b.map.tile_dist(a.tile, e.tile);
        if e.is_ranged() {
            if !is_ranged_ammo_depleted(e) {
                let e_pri = AttackProfile::primary_of(e);
                let elev_b = ((b.map.levels[e.tile as usize] as i32) - my_lvl).max(0);
                let eff_rmax = (e_pri.max_r as i32) + elev_b;
                if df >= (e_pri.min_r as i32) && df <= eff_rmax && has_los(&b.map, e.tile, a.tile) {
                    in_range_shooters += 1;
                }
            }
        } else {
            let is_fast_rusher = (e.flags2 & FL2_HAS_CHARGE) != 0 || (e.flags & FL_BEAST) != 0 || e.ap_max > 9;
            let melee_reach_ok = if b.round == 1 {
                df <= 2 || (df <= 4 && is_fast_rusher)
            } else {
                df <= 3 || (df == 4 && is_fast_rusher)
            };
            if melee_reach_ok {
                imminent_melee = true;
            }
        }
    }
    (imminent_melee, in_range_shooters)
}

/// Predict whether enemies will actually make 1-tile melee swings against `uid` before `uid`'s next turn,
/// preventing Sword-and-Shield tanks from wasting 4 AP + 25 Fatigue on Riposte when:
/// - `perk.rf_en_garde` already grants free Riposte on turn end (>= 15 Fatigue remaining or Meisterhau),
/// - nearby enemies already acted this round and act AFTER `uid` next round,
/// - enemies at dist 2 are 2-tile polearms that strike from dist 2 without triggering Riposte, or
/// - adjacent enemies also border a softer unshielded/low-MDef ally decoy they will focus instead.
/// Returns `(allow_riposte, expected_swings, expected_misses)`.
pub fn evaluate_riposte_window_rs(b: &FlatBattleState, uid: usize, foes: &[usize]) -> (bool, f32, f32) {
    let a = &b.actors[uid];
    if !a.alive() || a.tile < 0 || a.disarm_turns > 0 {
        return (false, 0.0, 0.0);
    }
    let (rip_ap_c, rip_fat_c) = a.slot_ap_fat(SSID_RIPOSTE, 4, 25);
    // Reforged `perk.rf_en_garde`: auto-triggers free Riposte at turn end when >= 15 Fatigue remains (or Meisterhau).
    if (a.perks2 & PERK2_EN_GARDE) != 0
        && ((a.flags2 & FL2_HAS_SWORD_WEP) != 0 || (a.flags2 & FL2_HAS_SPEAR_WEP) == 0)
        && (!a.uses_fatigue() || (a.fat_max - a.fat) >= 15 || a.sm_stance == 3)
    {
        return (false, 0.0, 0.0);
    }
    let side = a.side;
    let my_zoc = zoc_count_at(b, a.tile, side);
    let my_lvl = b.map.levels[a.tile as usize];
    let my_mdef = a.effective_mdef(0);
    let my_hp_pct = a.hp_pct();
    let my_fat_m = if (a.perks & PERK_RELENTLESS) != 0 { 0.5 } else { 1.0 };
    let fat_after_rip = if a.uses_fatigue() { (a.fat + rip_fat_c).min(a.fat_max) } else { a.fat };
    let my_next_init = a.effective_initiative()
        - ((fat_after_rip - a.fat) as f32) * my_fat_m
        + (fat_after_rip.min(15) as f32) * my_fat_m;

    let mut expected_swings = 0.0f32;
    let mut expected_misses = 0.0f32;
    let mut max_ded_e_hc = 0.0f32;

    for &fi in foes {
        let e = &b.actors[fi];
        if !e.alive() || e.tile < 0 || e.morale == MORALE_FLEEING || e.is_stunned()
            || e.disarm_turns > 0 || e.is_ranged() || !e.has_zoc()
        {
            continue;
        }
        let e_fat_m = if (e.perks & PERK_RELENTLESS) != 0 { 0.5 } else { 1.0 };
        let e_next_init = e.effective_initiative()
            + (e.fat.min(15) as f32) * e_fat_m
            + if (e.effects & EFF_ADRENALINE) != 0 { 200.0 } else { 0.0 };
        let acts_before_next = e.is_turn_done == 0 || e_next_init > my_next_init + 2.0;
        if !acts_before_next {
            continue;
        }
        let e_pri = AttackProfile::primary_of(e);
        let df = b.map.tile_dist(a.tile, e.tile);
        let dl = (my_lvl - b.map.levels[e.tile as usize]).abs();
        if df == 1 && dl <= 1 {
            if e_pri.min_r > 1 {
                continue;
            }
            let e_lvl = b.map.levels[e.tile as usize];
            let mut has_softer_decoy = false;
            for d in 0..6 {
                let nb = b.map.neighbors[e.tile as usize][d];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - e_lvl).abs() <= 1 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if ou != uid && b.actors[ou].alive() && !b.actors[ou].non_combatant() && b.actors[ou].side == side {
                        let al = &b.actors[ou];
                        if (a.has_shield() && !al.has_shield())
                            || al.effective_mdef(0) <= my_mdef - 12
                            || al.hp_pct() + 0.25 < my_hp_pct
                        {
                            has_softer_decoy = true;
                            break;
                        }
                    }
                }
            }
            let swings = if a.has_shield() && has_softer_decoy {
                0.20
            } else if e_pri.ap_cost <= 4 && (e.is_turn_done != 0 || e.ap >= 8) {
                1.35
            } else {
                1.0
            };
            let e_hc = (calc_hitchance(b, fi, uid, &e_pri) as f32 * 0.01).clamp(0.05, 0.95);
            expected_swings += swings;
            expected_misses += swings * (1.0 - e_hc);
            if !has_softer_decoy && e_hc > max_ded_e_hc {
                max_ded_e_hc = e_hc;
            }
        } else if my_zoc == 0
            && df == 2
            && e.is_turn_done == 0
            && zoc_count_at(b, e.tile, e.side) == 0
            && e_pri.max_r == 1
        {
            // Only count unengaged 1-tile melee foes at dist 2 when `uid` is their closest target
            // and no softer ally is also within dist 2 to divert them.
            let mut closer_or_softer_ally = false;
            for j in 0..b.n_actors {
                if j == uid { continue; }
                let al = &b.actors[j];
                if !al.alive() || al.non_combatant() || al.side != side || al.tile < 0 { continue; }
                let da = b.map.tile_dist(al.tile, e.tile);
                if da <= 1 {
                    closer_or_softer_ally = true;
                    break;
                }
                if da == 2 && a.has_shield() && (!al.has_shield() || al.effective_mdef(0) <= my_mdef - 12) {
                    closer_or_softer_ally = true;
                    break;
                }
            }
            if !closer_or_softer_ally {
                let e_hc = (calc_hitchance(b, fi, uid, &e_pri) as f32 * 0.01).clamp(0.05, 0.95);
                expected_swings += 0.75;
                expected_misses += 0.75 * (1.0 - e_hc);
                if e_hc > max_ded_e_hc {
                    max_ded_e_hc = e_hc;
                }
            }
        }
    }

    let min_swings = if a.has_shield() { 0.95 } else { 0.70 };
    let min_misses = if a.has_shield() { 0.35 } else { 0.30 };
    if expected_swings < min_swings || expected_misses < min_misses {
        return (false, expected_swings, expected_misses);
    }

    // Shielded 1v1 stamina & attack-first discipline: avoid gassing out or skipping a solid sword swing
    // when facing only 1 attacker who still has > 38% hit chance on us.
    if a.has_shield() && my_zoc == 1 && expected_swings < 1.5 {
        if a.uses_fatigue() && (a.fat_max - a.fat) < rip_fat_c + 12 {
            return (false, expected_swings, expected_misses);
        }
        let pri = AttackProfile::primary_of(a);
        if a.ap < rip_ap_c + pri.ap_cost && my_hp_pct >= 0.60 && max_ded_e_hc > 0.38 {
            let mut has_good_swing = false;
            for &fi in foes {
                let e = &b.actors[fi];
                if !e.alive() || e.tile < 0 { continue; }
                if b.map.tile_dist(a.tile, e.tile) == 1 && (my_lvl - b.map.levels[e.tile as usize]).abs() <= 1 {
                    let (rv, _) = riposte_counter_risk_rs(b, uid, fi, a.tile, &pri);
                    if rv { continue; }
                    let hc = calc_hitchance(b, uid, fi, &pri);
                    let (ehp, _) = expected_damage_against(b, uid, fi, &pri);
                    if hc >= 52 || (ehp >= (e.hp as f32) * 0.90 && hc >= 40) {
                        has_good_swing = true;
                        break;
                    }
                }
            }
            if has_good_swing {
                return (false, expected_swings, expected_misses);
            }
        }
    }
    (true, expected_swings, expected_misses)
}

/// Evaluate enemy Riposte counterattack risk for a melee attack from `atk_tile` against `fi`.
/// Returns `(veto_low_hit, expected_counter_loss_penalty)`.
pub fn riposte_counter_risk_rs(
    b: &FlatBattleState,
    uid: usize,
    fi: usize,
    atk_tile: i16,
    prof: &AttackProfile,
) -> (bool, f32) {
    if prof.is_ranged || (prof.sec_flags & SEC_FL_SHIELD_BREAK) != 0 {
        return (false, 0.0);
    }
    let a = &b.actors[uid];
    let e = &b.actors[fi];
    if !a.alive() || !e.alive() || atk_tile < 0 || e.tile < 0 {
        return (false, 0.0);
    }
    if (e.effects & EFF_RIPOSTE) == 0 || !e.has_zoc() || b.map.tile_dist(atk_tile, e.tile) != 1 {
        return (false, 0.0);
    }
    let lvl_adj = if a.tile >= 0 && atk_tile != a.tile {
        ((b.map.levels[atk_tile as usize] - b.map.levels[a.tile as usize]) as i32) * 10
    } else {
        0
    };
    let hc = (calc_hitchance(b, uid, fi, prof) + lvl_adj).clamp(5, 95);
    let (ehp, _) = expected_damage_against(b, uid, fi, prof);
    let is_safe_kill = (ehp >= (e.hp as f32) * 0.95 && hc >= 52) || (e.hp <= 12 && hc >= 42);

    let mut p_rip = AttackProfile::primary_of(e);
    p_rip.ap_cost = 0;
    p_rip.fat_cost = 0;
    p_rip.is_free_counter = true;
    if (e.perks & PERK_MAST_SWORD) == 0 {
        p_rip.hit_bonus -= 10;
    }
    let rip_hc = ((calc_hitchance(b, fi, uid, &p_rip) - lvl_adj).clamp(5, 95) as f32) * 0.01;
    let (rip_ehp, rip_earm) = expected_damage_against(b, fi, uid, &p_rip);

    let counter_lethal = rip_ehp >= (a.hp as f32) * 0.65 || a.hp <= 28;
    let counter_dangerous = counter_lethal
        || rip_ehp >= (a.hp as f32) * 0.35
        || a.hp_pct() <= 0.58
        || (!a.has_shield() && rip_hc >= 0.50);
    let min_hc = if counter_lethal {
        68
    } else if counter_dangerous {
        58
    } else {
        48
    };
    let veto = !is_safe_kill && hc < min_hc;
    let danger_mult = if counter_lethal { 1.85 } else if counter_dangerous { 1.45 } else { 1.0 };
    let ev_pen = (1.0 - (hc as f32) * 0.01) * rip_hc * (rip_ehp * 1.55 + rip_earm * 0.45) * danger_mult;
    (veto, ev_pen)
}

fn aoe_has_unsafe_riposte_rs(b: &FlatBattleState, uid: usize, tiles: &[i16], ap_cost: i16, fat_cost: i16) -> bool {
    let a = &b.actors[uid];
    if a.tile < 0 {
        return false;
    }
    let mut aoe_p = AttackProfile::primary_of(a);
    aoe_p.is_aoe = true;
    aoe_p.ap_cost = ap_cost;
    aoe_p.fat_cost = fat_cost;
    for &t in tiles {
        if t < 0 || b.map.tile_dist(a.tile, t) != 1 {
            continue;
        }
        let oid = b.occ_actor[t as usize];
        if oid >= 0 {
            let fi = oid as usize;
            if b.actors[fi].alive() && b.actors[fi].side != a.side {
                if riposte_counter_risk_rs(b, uid, fi, a.tile, &aoe_p).0 {
                    return true;
                }
            }
        }
    }
    false
}

/// Count unengaged dangerous enemy melee units at `dist == 2` from `dest` that are NOT screened
/// by an allied non-ranged/non-chief unit on any shared adjacent hex between `dest` and `e.tile`.
/// Returns `(unscreened_unacted_now, unscreened_acts_before_next)`.
pub fn reach2_tile_turn_exposure(b: &FlatBattleState, uid: usize, dest: i16, foes: &[usize]) -> (usize, usize) {
    let a = &b.actors[uid];
    if dest < 0 {
        return (0, 0);
    }
    let side = a.side;
    let d_lvl = b.map.levels[dest as usize];
    let my_init = a.effective_initiative();
    let mut unacted_now = 0usize;
    let mut acts_before_next = 0usize;
    for &fi in foes {
        let e = &b.actors[fi];
        if !e.alive() || e.tile < 0 || e.morale == MORALE_FLEEING || e.is_stunned()
            || e.is_ranged() || !e.has_zoc()
        {
            continue;
        }
        if b.map.tile_dist(dest, e.tile) != 2 || (d_lvl - b.map.levels[e.tile as usize]).abs() > 1 {
            continue;
        }
        if zoc_count_at(b, e.tile, e.side) > 0 {
            continue;
        }
        let mut screened = false;
        for dir in 0..6 {
            let nb = b.map.neighbors[dest as usize][dir];
            if nb >= 0 && b.map.tile_dist(nb, e.tile) == 1 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                if au != uid {
                    let al = &b.actors[au];
                    if al.alive() && al.side == side && !al.is_ranged() && !al.is_chief() {
                        screened = true;
                        break;
                    }
                }
            }
        }
        if screened {
            continue;
        }
        if e.is_turn_done == 0 {
            unacted_now += 1;
            acts_before_next += 1;
        } else if e.effective_initiative() > my_init {
            acts_before_next += 1;
        }
    }
    (unacted_now, acts_before_next)
}

/// Returns true when `uid` (at `my_zoc == 0`) can directly walk <= 4 AP (e.g. 2 flat hexes)
/// into attack range of an enemy adjacent to `ally_uid` and deliver at least as many swings
/// as rotating (`rot_ap`) onto `ally_uid`'s tile — saving ~17 Fatigue without displacing `ally_uid`.
pub fn can_walk_and_match_rotation_swings(
    b: &FlatBattleState,
    uid: usize,
    ally_uid: usize,
    pri: &AttackProfile,
    rot_ap: i16,
) -> bool {
    let a = &b.actors[uid];
    let al = &b.actors[ally_uid];
    if a.tile < 0 || al.tile < 0 || a.is_ranged() || a.is_rooted() || a.disarm_turns > 0
        || (a.skills & SK_PRIMARY_MELEE) == 0
    {
        return false;
    }
    let side = a.side;
    if zoc_count_at(b, a.tile, side) > 0 {
        return false;
    }
    let mut adj_foes = [0usize; 6];
    let mut n_af = 0usize;
    for d in 0..6 {
        let nb = b.map.neighbors[al.tile as usize][d];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
            let eu = b.occ_actor[nb as usize] as usize;
            let fe = &b.actors[eu];
            if fe.alive() && fe.side != side && fe.morale != MORALE_FLEEING
                && (b.map.levels[al.tile as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
            {
                adj_foes[n_af] = eu;
                n_af += 1;
            }
        }
    }
    if n_af == 0 {
        return false;
    }
    let atk_ap = pri.ap_cost.max(1);
    let rot_swings = if a.ap >= rot_ap + atk_ap {
        ((a.ap - rot_ap) / atk_ap).min(2)
    } else {
        0
    };
    let need_swings = rot_swings.max(1);
    let max_walk_ap = (a.ap - atk_ap).min(4);
    if max_walk_ap < 2 {
        return false;
    }
    let rg = compute_reachable(b, uid, max_walk_ap);
    for ri in 0..rg.n_reach {
        let t = rg.reachable[ri];
        if t == a.tile {
            continue;
        }
        let tu = t as usize;
        let mv_ap = rg.best_ap[tu];
        let mv_fat = rg.best_fat[tu];
        if mv_ap > max_walk_ap {
            continue;
        }
        if a.uses_fatigue() && a.fat + mv_fat + pri.fat_cost > a.fat_max {
            continue;
        }
        let walk_swings = ((a.ap - mv_ap) / atk_ap).min(2);
        if walk_swings < need_swings {
            continue;
        }
        if !a.has_shield() && zoc_count_at(b, t, side) > 2 {
            continue;
        }
        let t_lvl = b.map.levels[tu];
        for &eu in &adj_foes[..n_af] {
            let fe = &b.actors[eu];
            let df = b.map.tile_dist(t, fe.tile);
            if df >= pri.min_r && df <= pri.max_r && (t_lvl - b.map.levels[fe.tile as usize]).abs() <= 1 {
                return true;
            }
        }
    }
    false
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

/// Returns true ONLY when a ranged actor has permanently exhausted ranged ammunition
/// (cannot fire now AND cannot reload a bolt/shot). An unloaded crossbow/handgonne with
/// `SK_RELOAD` and quiver `ammo > 0` is NOT depleted and must proceed to Step 3 (Reload).
#[inline]
pub fn is_ranged_ammo_depleted(a: &FlatActor) -> bool {
    if !a.is_ranged() {
        return false;
    }
    if (a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0 {
        if (a.flags & FL_IS_LOADED) != 0 {
            return false;
        }
        (a.skills & SK_RELOAD) == 0 || a.ammo <= 0
    } else {
        a.ammo <= 0
    }
}

/// Compute the optimal safe pre-rally tile within `<= (ap - ral_ap).min(4)` AP that brings more
/// distressed (`Fleeing/Breaking/Wavering`) living allies inside `ral_rng` (4 hexes) or strictly
/// reduces Battle Brothers' `-10 * dist` Resolve falloff before blowing `Rally the Troops`.
/// Returns `Some((tile, mv_ap, mv_fat, mv_steps))` when Rally utility improves by at least `+10.0`.
pub fn best_pre_rally_step_tile(
    b: &FlatBattleState,
    uid: usize,
    ral_ap: i16,
    ral_fat: i16,
    ral_rng: i32,
) -> Option<(i16, i16, i16, i8)> {
    let a = b.actors[uid];
    let side = a.side;
    if (a.skills & SK_RALLY) == 0
        || a.tile < 0
        || a.ap < ral_ap + 2
        || a.is_rooted()
        || zoc_count_at(b, a.tile, side) > 0
        || (a.uses_fatigue() && a.fat + ral_fat + 4 > a.fat_max)
    {
        return None;
    }

    let mut distressed: Vec<(usize, f32)> = Vec::new();
    for i in 0..b.n_actors {
        if i == uid {
            continue;
        }
        let al = &b.actors[i];
        if al.alive()
            && al.side == side
            && !al.is_undead()
            && al.tile >= 0
            && al.morale != MORALE_IGNORE
            && al.morale <= MORALE_WAVERING
        {
            let w = if al.morale <= MORALE_FLEEING {
                3.2f32
            } else if al.morale == MORALE_BREAKING {
                2.4f32
            } else {
                1.0f32
            };
            distressed.push((i, w));
        }
    }
    if distressed.is_empty() {
        return None;
    }

    let rally_util_at = |tile: i16| -> (f32, i32, i32) {
        let mut util = 0.0f32;
        let mut n_brk = 0i32;
        let mut n_wav = 0i32;
        for &(ai, w) in &distressed {
            let d = b.map.tile_dist(tile, b.actors[ai].tile);
            if d <= ral_rng {
                util += w * (55.0 - 10.0 * (d as f32));
                if b.actors[ai].morale <= MORALE_BREAKING {
                    n_brk += 1;
                } else {
                    n_wav += 1;
                }
            }
        }
        (util, n_brk, n_wav)
    };

    let (cur_util, _, _) = rally_util_at(a.tile);
    let max_mv_ap = (a.ap - ral_ap).min(4);
    if max_mv_ap < 2 {
        return None;
    }
    let rg = compute_reachable(b, uid, max_mv_ap);
    let cur_lvl = b.map.levels[a.tile as usize];
    let mut best: Option<(f32, i16, i16, i16, i8)> = None;
    for ri in 0..rg.n_reach {
        let t = rg.reachable[ri];
        if t == a.tile {
            continue;
        }
        let tu = t as usize;
        if zoc_count_at(b, t, side) > 0 || b.map.bad_terrain[tu] != 0 {
            continue;
        }
        let mv_ap = rg.best_ap[tu];
        let mv_fat = rg.best_fat[tu];
        if mv_ap <= 0 || mv_ap > max_mv_ap {
            continue;
        }
        if a.uses_fatigue() && a.fat + mv_fat + ral_fat > a.fat_max {
            continue;
        }
        let (new_util, n_brk, n_wav) = rally_util_at(t);
        if n_brk == 0 && n_wav < 2 {
            continue;
        }
        if new_util < cur_util + 10.0 {
            continue;
        }
        let mut min_unpinned_foe = 99i32;
        for j in 0..b.n_actors {
            let fe = &b.actors[j];
            if fe.alive()
                && !fe.non_combatant()
                && fe.side != side
                && !fe.is_ranged()
                && fe.has_zoc()
                && fe.tile >= 0
                && zoc_count_at(b, fe.tile, fe.side) == 0
            {
                min_unpinned_foe = min_unpinned_foe.min(b.map.tile_dist(t, fe.tile));
            }
        }
        let danger_pen = if min_unpinned_foe <= 2 { 8.0 } else { 0.0 };
        let sc = new_util - danger_pen + ((b.map.levels[tu] - cur_lvl) as f32) * 3.0 - (mv_ap as f32) * 0.8;
        if best.map_or(true, |(bs, _, _, _, _)| sc > bs) {
            best = Some((sc, t, mv_ap, mv_fat, rg.best_steps[tu]));
        }
    }
    best.map(|(_, t, ma, mf, ms)| (t, ma, mf, ms))
}

/// Return true iff `tile` has at least one adjacent living combatant enemy with `|ΔLevel| <= 1`
/// (exact Reforged `rf_passing_step_skill.nut::tileHasAdjacentEnemy`).
#[inline]
pub fn has_adjacent_hostile_within_lvl1(b: &FlatBattleState, tile: i16, my_side: u8) -> bool {
    if tile < 0 || (tile as usize) >= b.map.n_tiles {
        return false;
    }
    let tl = b.map.levels[tile as usize];
    for dir in 0..6 {
        let nb = b.map.neighbors[tile as usize][dir];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - tl).abs() <= 1 {
            let eu = b.occ_actor[nb as usize] as usize;
            let e = &b.actors[eu];
            if e.alive() && !e.non_combatant() && e.side != my_side {
                return true;
            }
        }
    }
    false
}

/// Return true iff there exists at least one legal empty pushback destination tile behind `tgt_tile`
/// relative to `atk_tile` (`|ΔLevel| <= 1`, matching BB `knock_back`/`repel` `findTileToKnockBackTo`).
#[inline]
pub fn has_valid_knockback_dest(b: &FlatBattleState, atk_tile: i16, tgt_tile: i16) -> bool {
    if atk_tile < 0 || tgt_tile < 0 {
        return false;
    }
    let cur_d = b.map.tile_dist(atk_tile, tgt_tile);
    let tl = b.map.levels[tgt_tile as usize];
    for dir in 0..6 {
        let nb = b.map.neighbors[tgt_tile as usize][dir];
        if nb >= 0
            && (nb as usize) < b.map.n_tiles
            && b.occ_actor[nb as usize] < 0
            && b.map.static_blocked[nb as usize] == 0
            && (b.map.levels[nb as usize] - tl).abs() <= 1
            && b.map.tile_dist(atk_tile, nb) > cur_d
        {
            return true;
        }
    }
    false
}

#[inline]
fn clear_angler_net_6ap(actor: &mut FlatActor) {
    actor.effects2 &= !EFF2_ANGLER_NET_6AP;
    for si in 0..(actor.n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
        if actor.skill_slots[si].ssid == SSID_BREAK_FREE && actor.skill_slots[si].ap_cost > 4 {
            actor.skill_slots[si].ap_cost = 4;
        }
    }
}

#[inline]
fn apply_angler_net_6ap_if_eligible(b: &mut FlatBattleState, atk_uid: usize, tgt_uid: usize, d: i32) {
    if (b.actors[atk_uid].perks2 & PERK2_ANGLER) != 0 && d <= 2 {
        b.actors[tgt_uid].effects2 |= EFF2_ANGLER_NET_6AP;
        for si in 0..(b.actors[tgt_uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
            if b.actors[tgt_uid].skill_slots[si].ssid == SSID_BREAK_FREE {
                let cur_ap = b.actors[tgt_uid].skill_slots[si].ap_cost;
                b.actors[tgt_uid].skill_slots[si].ap_cost = ((cur_ap as f32) * 1.5).floor().clamp(4.0, 9.0) as i8;
            }
        }
    }
}

/// Shared execution of `actives.break_free` (`SSID_BREAK_FREE`, 4 AP / 6 AP under Angler net, 15 Fat default).
pub fn execute_break_free_rs(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || !b.actors[uid].is_rooted() {
        return false;
    }
    let a = b.actors[uid];
    let def_bf_ap = if (a.effects2 & EFF2_ANGLER_NET_6AP) != 0 { 6 } else { 4 };
    let (bf_ap, bf_fat) = a.slot_ap_fat(SSID_BREAK_FREE, def_bf_ap, 15);
    if a.ap < bf_ap || (a.uses_fatigue() && a.fat + bf_fat > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= bf_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + bf_fat).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.actors[uid].passing_step_ready = 0;
    let mut adj_h = 0i32;
    let side = a.side;
    for d in 0..6 {
        let nb = b.map.neighbors[a.tile as usize][d];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
            let ou = b.occ_actor[nb as usize] as usize;
            if b.actors[ou].alive() && b.actors[ou].side == side && !b.actors[ou].is_rooted() && !b.actors[ou].is_stunned() {
                adj_h += 15;
            }
        }
    }
    let bf_msk = apply_pos_mult_f32(
        a.effective_msk_float(),
        b.actor_swamp_stat_mult(uid) * b.actor_lone_wolf_stat_mult(uid),
    )
    .max(5.0) as i32;
    let chance = (bf_msk - 10 + adj_h).clamp(15, 95);
    if b.rng.randint(1, 100) <= chance {
        b.actors[uid].effects &= !(EFF_NET | EFF_ROOTED | EFF_WEB);
        clear_angler_net_6ap(&mut b.actors[uid]);
    }
    true
}

/// Shared execution of Reforged `actives.rf_hold_steady` (`SSID_HOLD_STEADY`, 7 AP / 30 Fat, 4-hex aura, 1/battle per faction).
pub fn execute_hold_steady_rs(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return false;
    }
    let a = b.actors[uid];
    let side = a.side;
    let fac = a.faction;
    if (a.skills & SK_HOLD_STEADY) == 0 || a.is_live_slot_root_unusable(SSID_HOLD_STEADY) {
        return false;
    }
    let (hs_ap, hs_fat) = a.slot_ap_fat(SSID_HOLD_STEADY, 7, 30);
    if a.ap < hs_ap || (a.uses_fatigue() && a.fat + hs_fat > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= hs_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + hs_fat).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    // Gen 88 (#26): Exact `rf_hold_steady_skill.nut:507-528` spent sync (self + player roster if PC + same-faction non-noncombatants)
    b.mark_hold_steady_spent_for(uid);
    let my_tile = a.tile;
    for i in 0..b.n_actors {
        let al = &mut b.actors[i];
        if al.alive()
            && !al.non_combatant()
            && al.side == side
            && al.faction == fac
            && al.morale != MORALE_FLEEING
            && !al.is_stunned()
            && !al.is_sleeping()
            && al.tile >= 0
            && b.map.tile_dist(my_tile, al.tile) <= 4
        {
            al.hold_steady_turns = al.hold_steady_turns.max(2);
            al.effects |= EFF_HOLD_STEADY;
        }
    }
    true
}

/// Gen 88 (#40): Returns true when `ti` is in Shieldwall AND adjacent to at least one same-side living ally also in Shieldwall.
#[inline]
pub fn has_linked_shieldwall(b: &FlatBattleState, ti: usize) -> bool {
    if ti >= b.n_actors {
        return false;
    }
    let t = &b.actors[ti];
    if !t.alive() || (t.effects & EFF_SHIELDWALL) == 0 || t.tile < 0 {
        return false;
    }
    for dir in 0..6 {
        let nb = b.map.neighbors[t.tile as usize][dir];
        if nb >= 0 && (nb as usize) < b.map.n_tiles {
            let occ = b.occ_actor[nb as usize];
            if occ >= 0 && (occ as usize) != ti {
                let al = &b.actors[occ as usize];
                if al.alive() && al.side == t.side && (al.effects & EFF_SHIELDWALL) != 0 {
                    return true;
                }
            }
        }
    }
    false
}

/// Return the furthest legal knockback destination behind `tgt_tile` relative to `atk_tile`.
#[inline]
pub fn find_knockback_dest(b: &FlatBattleState, atk_tile: i16, tgt_tile: i16) -> i16 {
    if atk_tile < 0 || tgt_tile < 0 {
        return -1;
    }
    let mut push_t: i16 = -1;
    let mut best_d = b.map.tile_dist(atk_tile, tgt_tile);
    let tl = b.map.levels[tgt_tile as usize];
    for dir in 0..6 {
        let nb = b.map.neighbors[tgt_tile as usize][dir];
        if nb >= 0
            && (nb as usize) < b.map.n_tiles
            && b.occ_actor[nb as usize] < 0
            && b.map.static_blocked[nb as usize] == 0
            && (b.map.levels[nb as usize] - tl).abs() <= 1
        {
            let nd = b.map.tile_dist(atk_tile, nb);
            if nd > best_d {
                best_d = nd;
                push_t = nb;
            }
        }
    }
    push_t
}

/// Reforged `actives.rf_hook_shield` (Gen 88 #40):
/// - Range `1..=2` (polearm/longaxe `max_r > 1` applies `-15` hit at `d == 1` without Axe Mastery); no `+10` bonus;
/// - Rejects already-hooked (`EFF_HOOKED_SHIELD`) targets and linked Shieldwall formations;
/// - Solo Shieldwall strips Shieldwall only; otherwise applies `EFF_HOOKED_SHIELD` (-75% shield def, strips Riposte, suppresses Rebuke);
/// - Consecutive 2nd hit on the same target in one turn refunds `ap_c` once (capped at `dynamic_ap_max`).
pub fn execute_hook_shield_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    let a = b.actors[uid];
    let t = b.actors[ti];
    if (a.tac_abil_mask & TAC_HOOK_SHIELD) == 0
        || a.disarm_turns != 0
        || t.side == a.side
        || !t.has_shield()
        || (t.effects & EFF_HOOKED_SHIELD) != 0
        || has_linked_shieldwall(b, ti)
        || a.is_live_slot_root_unusable(SSID_HOOK_SHIELD)
    {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_HOOK_SHIELD, 3, 25);
    let def_rmax = (a.pri_max_r as i32).clamp(1, 2);
    let (rmin, rmax) = a.slot_range(SSID_HOOK_SHIELD, 1, def_rmax);
    let d = b.map.tile_dist(a.tile, t.tile);
    if d < rmin || d > rmax || (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs() > 1 {
        return false;
    }
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    let mut p = AttackProfile::primary_of(&a);
    p.is_ranged = false;
    p.use_shield = false;
    p.min_r = rmin;
    p.max_r = rmax;
    p.hit_bonus = if rmax > 1 && d == 1 && (a.perks2 & PERK2_MAST_AXE) == 0 {
        -15
    } else {
        0
    };
    let saved_sw = b.actors[ti].effects & EFF_SHIELDWALL;
    b.actors[ti].effects &= !EFF_SHIELDWALL;
    let hc = calc_hitchance(b, uid, ti, &p);
    b.actors[ti].effects |= saved_sw;
    if b.rng.randint(1, 100) <= hc {
        if saved_sw != 0 {
            b.actors[ti].effects &= !EFF_SHIELDWALL;
        } else {
            b.actors[ti].effects |= EFF_HOOKED_SHIELD;
            b.actors[ti].effects &= !EFF_RIPOSTE;
        }
        if b.actors[uid].hook_last_target_uid == ti as i16 && b.actors[uid].hook_ap_refund_used == 0 {
            let ap_cap = b.actors[uid].dynamic_ap_max();
            b.actors[uid].ap = (b.actors[uid].ap + ap_c).min(ap_cap);
            b.actors[uid].hook_ap_refund_used = 1;
        }
        b.actors[uid].hook_last_target_uid = ti as i16;
    }
    true
}

/// Player/Reforged `line_breaker` / `rf_line_breaker` / `rf_line_breaker_onslaught`: pushes enemy back 1 tile & steps into vacated tile ignoring ZoC.
pub fn execute_line_breaker_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    let a = b.actors[uid];
    let has_native_lb = (a.flags2 & FL2_HAS_LINE_BREAKER) != 0;
    let has_temp_lb = (a.perks2 & PERK2_ONSLAUGHT_TEMP_LB) != 0;
    if !has_native_lb && !has_temp_lb {
        return false;
    }
    if a.is_rooted() || a.is_live_slot_root_unusable(SSID_LINE_BREAKER) {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_LINE_BREAKER, 4, 30);
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    let at = a.tile;
    let tt = b.actors[ti].tile;
    if b.map.tile_dist(at, tt) != 1 || (b.map.levels[at as usize] - b.map.levels[tt as usize]).abs() > 1 {
        return false;
    }
    if (b.actors[ti].flags & FL_IMM_KB) != 0
        || b.actors[ti].is_rooted()
        || (b.actors[ti].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) != 0
    {
        return false;
    }
    let push_t = find_knockback_dest(b, at, tt);
    if push_t < 0 {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    apply_fly_swarm_action_fatigue(b, uid);
    // Gen 88 (#26): Onslaught's temporary Line Breaker is single-use and never removes native `FL2_HAS_LINE_BREAKER`
    if has_temp_lb {
        b.actors[uid].perks2 &= !PERK2_ONSLAUGHT_TEMP_LB;
    }
    b.occ_actor[at as usize] = -1;
    b.occ_actor[tt as usize] = uid as i16;
    b.occ_actor[push_t as usize] = ti as i16;
    b.actors[uid].tile = tt;
    b.actors[uid].tiles_moved += 1;
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    b.actors[ti].tile = push_t;
    b.actors[ti].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE | EFF_COVERED_BY_ALLY);
    clear_cover_ally_link(b, uid);
    validate_cover_ally_links(b, ti);
    true
}

/// Reforged `actives.rf_swordmaster_tackle`: 6 AP / 15 Fat, r=1, swaps tiles with enemy + free AoO strike + Stun.
pub fn execute_sm_tackle_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_SM_TACKLE) == 0 || a.is_rooted() || b.actors[ti].is_rooted() {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_SM_TACKLE, 6, 15);
    let at = a.tile;
    let tt = b.actors[ti].tile;
    if b.map.tile_dist(at, tt) != 1 || (b.map.levels[at as usize] - b.map.levels[tt as usize]).abs() > 1 {
        return false;
    }
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.actors[uid].tile = tt;
    b.actors[ti].tile = at;
    b.occ_actor[tt as usize] = uid as i16;
    b.occ_actor[at as usize] = ti as i16;
    b.actors[ti].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    if (b.actors[ti].flags & FL_IMM_STUN) == 0 && (b.actors[ti].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0 {
        b.actors[ti].stun_turns = b.actors[ti].stun_turns.max(1);
        b.actors[ti].effects |= EFF_STUNNED;
    }
    if b.actors[uid].disarm_turns == 0 {
        let mut p = AttackProfile::primary_of(&b.actors[uid]);
        p.ap_cost = 0;
        p.fat_cost = 0;
        p.fat_is_final = true;
        let _ = execute_attack(b, uid, ti, &p);
    }
    true
}

/// Reforged Swordmaster stance toggle (`1=Half-Swording`, `2=Reverse-Grip`, `3=Meisterhau`; 3 AP / 1 Fat).
pub fn execute_sm_stance_rs(b: &mut FlatBattleState, uid: usize, stance_id: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || !(1..=3).contains(&stance_id) {
        return false;
    }
    let a = b.actors[uid];
    let (want_bit, sub_ssid) = match stance_id {
        SM_STANCE_HALF_SWORD => (TAC_SM_STANCE_HS, SSID_SM_STANCE_HS),
        SM_STANCE_REVERSE_GRIP => (TAC_SM_STANCE_RG, SSID_SM_STANCE_RG),
        _ => (TAC_SM_STANCE_MH, SSID_SM_STANCE_MH),
    };
    if (a.tac_abil_mask & want_bit) == 0
        || a.sm_stance == stance_id as u8
        || a.is_live_slot_root_unusable(sub_ssid)
    {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(sub_ssid, 3, 1);
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    let prev_stance = a.sm_stance;
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.actors[uid].sm_stance = stance_id as u8;
    match stance_id {
        SM_STANCE_HALF_SWORD => {
            b.actors[uid].skills |= SK_PUNCTURE;
            b.actors[uid].puncture_ap = 4;
            b.actors[uid].puncture_fat = 20;
            b.actors[uid].skills &= !SK_STUN;
            if prev_stance == SM_STANCE_MEISTERHAU as u8 {
                b.actors[uid].tac_abil_mask &= !(TAC_SM_TACKLE | TAC_SM_KICK);
                b.actors[uid].flags2 &= !FL2_HAS_LINE_BREAKER;
            }
        }
        SM_STANCE_REVERSE_GRIP => {
            b.actors[uid].skills |= SK_STUN;
            b.actors[uid].perks |= PERK_CONCUSSIVE_STRIKES;
            b.actors[uid].skills &= !SK_PUNCTURE;
            if prev_stance == SM_STANCE_MEISTERHAU as u8 {
                b.actors[uid].tac_abil_mask &= !(TAC_SM_TACKLE | TAC_SM_KICK);
                b.actors[uid].flags2 &= !FL2_HAS_LINE_BREAKER;
            }
        }
        _ => {
            // Exact `meisterhau_skill.nut`: grants rf_swordmaster_tackle, rf_swordmaster_kick, and rf_swordmaster_push_through!
            b.actors[uid].skills &= !(SK_PUNCTURE | SK_STUN);
            b.actors[uid].tac_abil_mask |= TAC_SM_TACKLE | TAC_SM_KICK;
            b.actors[uid].skills |= SK_KNOCK_BACK;
            b.actors[uid].flags2 |= FL2_HAS_LINE_BREAKER;
        }
    }
    true
}

/// Targeted officer/BGP ally command (`1=rf_command`, `2=rf_encourage`, `3=bgp_discerning`, `4=seal_vanguard`, `5=seal_center`, `6=seal_shadow`).
pub fn execute_officer_cmd_rs(b: &mut FlatBattleState, uid: usize, au: usize, sub: i16) -> bool {
    if uid >= b.n_actors || au >= b.n_actors || uid == au || !b.actors[uid].alive() || !b.actors[au].alive() {
        return false;
    }
    let a = b.actors[uid];
    if b.actors[au].side != a.side || b.actors[au].non_combatant() {
        return false;
    }
    let d = b.map.tile_dist(a.tile, b.actors[au].tile);
    match sub {
        OFF_SUB_COMMAND => {
            let (rmin, rmax) = a.slot_range(SSID_RF_COMMAND, 1, 3);
            if (a.tac_abil_mask & TAC_RF_COMMAND) == 0
                || a.is_live_slot_root_unusable(SSID_RF_COMMAND)
                || b.actors[au].is_turn_done != 0
                || b.actors[au].is_stunned()
                || b.actors[au].morale == MORALE_FLEEING
                || (b.actors[au].effects & EFF_RF_COMMANDED) != 0
                || !(rmin..=rmax).contains(&d)
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_COMMAND, 5, 20);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            // Exact `rf_command_skill.nut`: recover at most +1 AP capped at target's dynamic AP max (never exceeds max AP!)
            let max_ap = b.actors[au].dynamic_ap_max();
            if b.actors[au].ap < max_ap {
                b.actors[au].ap = (b.actors[au].ap + 1).min(max_ap);
            }
            b.actors[au].effects |= EFF_RF_COMMANDED;
            // Promote `au` to the very front of `turn_queue`!
            let target_u16 = au as u16;
            if let Some(pos) = (b.tq_head..b.tq_tail).find(|&idx| b.turn_queue[idx] == target_u16) {
                for k in (b.tq_head..pos).rev() {
                    b.turn_queue[k + 1] = b.turn_queue[k];
                }
                b.turn_queue[b.tq_head] = target_u16;
            } else if b.tq_head > 0 {
                b.tq_head -= 1;
                b.turn_queue[b.tq_head] = target_u16;
            } else if b.tq_tail < MAX_TQ {
                for k in (b.tq_head..b.tq_tail).rev() {
                    b.turn_queue[k + 1] = b.turn_queue[k];
                }
                b.turn_queue[b.tq_head] = target_u16;
                b.tq_tail += 1;
            }
            true
        }
        OFF_SUB_ENCOURAGE => {
            let (rmin, rmax) = a.slot_range(SSID_RF_ENCOURAGE, 1, 2);
            if (a.tac_abil_mask & TAC_RF_ENCOURAGE) == 0
                || (a.effects & EFF_ENCOURAGE_SPENT) != 0
                || a.is_live_slot_root_unusable(SSID_RF_ENCOURAGE)
                || b.actors[au].is_undead()
                || b.actors[au].is_stunned()
                || b.actors[au].morale == MORALE_FLEEING
                || b.actors[au].morale == MORALE_IGNORE
                || b.actors[au].morale >= MORALE_CONFIDENT
                || !(rmin..=rmax).contains(&d)
                || (a.morale as i32) - (b.actors[au].morale as i32) < d
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_ENCOURAGE, 4, 15);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[uid].effects |= EFF_ENCOURAGE_SPENT;
            let brv_bonus = (b.actor_effective_bravery(uid) * 0.50).floor() as i32;
            check_morale_dir(b, au, 1, brv_bonus);
            true
        }
        OFF_SUB_BGP_DISCERNING => {
            let (rmin, rmax) = a.slot_range(SSID_BGP_DISCERNING, 1, 4);
            if (a.tac_abil_mask & TAC_BGP_DISCERNING) == 0
                || a.is_live_slot_root_unusable(SSID_BGP_DISCERNING)
                || ((a.flags2 & FL2_LIVE_SKILLS) != 0 && a.discerning_uses_left == 0)
                || b.actors[au].is_summon()
                || (b.actors[au].flags & FL_BEAST) != 0
                || (b.actors[au].effects & EFF_BGP_VESSEL) != 0
                || !(rmin..=rmax).contains(&d)
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_BGP_DISCERNING, 3, 8);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[au].effects |= EFF_BGP_VESSEL;
            if b.actors[uid].discerning_uses_left > 0 {
                b.actors[uid].discerning_uses_left -= 1;
                if b.actors[uid].discerning_uses_left == 0 {
                    b.actors[uid].tac_abil_mask &= !TAC_BGP_DISCERNING;
                }
            }
            true
        }
        OFF_SUB_BGP_SEAL_VANGUARD | OFF_SUB_BGP_SEAL_CENTER | OFF_SUB_BGP_SEAL_SHADOW => {
            let (tac_bit, seal_ssid, eff_bit) = match sub {
                OFF_SUB_BGP_SEAL_VANGUARD => (TAC_BGP_SEAL_VANGUARD, SSID_BGP_SEAL_VANGUARD, EFF_BGP_SEAL_VANGUARD),
                OFF_SUB_BGP_SEAL_CENTER => (TAC_BGP_SEAL_CENTER, SSID_BGP_SEAL_CENTER, EFF_BGP_SEAL_CENTER),
                _ => (TAC_BGP_SEAL_SHADOW, SSID_BGP_SEAL_SHADOW, EFF_BGP_SEAL_SHADOW),
            };
            let (rmin, rmax) = a.slot_range(seal_ssid, 1, 8);
            if (a.tac_abil_mask & tac_bit) == 0
                || b.round > 1
                || a.is_live_slot_root_unusable(seal_ssid)
                || b.actors[au].is_summon()
                || (b.actors[au].flags & FL_BEAST) != 0
                || (b.actors[au].effects & EFF_BGP_SEAL_ANY) != 0
                || !(rmin..=rmax).contains(&d)
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(seal_ssid, 0, 0);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].tac_abil_mask &= !tac_bit;
            b.actors[au].effects |= eff_bit;
            true
        }
        _ => false,
    }
}

/// Self-centered company-wide order / cry (`1=rf_blitzkrieg`, `2=rf_onslaught`, `3=bgp_hunting_hour`, `4=voice_of_davkul`, `5=sb_miracle_skill`).
pub fn execute_company_order_rs(b: &mut FlatBattleState, uid: usize, sub: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return false;
    }
    let a = b.actors[uid];
    let side = a.side;
    let fac = a.faction;
    match sub {
        ORD_SUB_BLITZKRIEG => {
            if (a.tac_abil_mask & TAC_RF_BLITZKRIEG) == 0
                || a.is_live_slot_root_unusable(SSID_RF_BLITZKRIEG)
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_BLITZKRIEG, 7, 30);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            on_actor_used_active_skill(b, uid, false);
            // Gen 88 (#16): Exact `rf_blitzkrieg_skill.nut:387-397` spent sync (player roster if PC; self-only for AI/non-PC!)
            b.mark_blitzkrieg_spent_for(uid);
            // Caster gains Adrenaline only (no extra +/-10 fatigue)
            b.actors[uid].effects |= EFF_ADRENALINE;
            b.actors[uid].adrenaline_turns = b.actors[uid].adrenaline_turns.max(1);
            // Nearby same-faction allies within 4 hexes (alive, combatant, non-fleeing, non-stunned/sleeping)
            // require `fat_max - fat >= 10` (if using fatigue), then gain +10 Fatigue and Adrenaline!
            for i in 0..b.n_actors {
                if i == uid {
                    continue;
                }
                let al = b.actors[i];
                if !al.alive()
                    || al.side != side
                    || al.faction != fac
                    || al.non_combatant()
                    || al.morale == MORALE_FLEEING
                    || al.is_stunned()
                    || al.is_sleeping()
                    || al.tile < 0
                    || b.map.tile_dist(a.tile, al.tile) > 4
                {
                    continue;
                }
                if al.uses_fatigue() {
                    if al.fat_max - al.fat < 10 {
                        continue;
                    }
                    b.actors[i].fat = (al.fat + 10).min(al.fat_max);
                }
                b.actors[i].effects |= EFF_ADRENALINE;
                let adr_t = if al.is_turn_done == 0 && al.used_skill == 0 && al.tiles_moved == 0 {
                    2
                } else {
                    1
                };
                b.actors[i].adrenaline_turns = b.actors[i].adrenaline_turns.max(adr_t);
            }
            true
        }
        ORD_SUB_ONSLAUGHT => {
            if (a.tac_abil_mask & TAC_RF_ONSLAUGHT) == 0
                || a.is_live_slot_root_unusable(SSID_RF_ONSLAUGHT)
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_ONSLAUGHT, 7, 30);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            on_actor_used_active_skill(b, uid, false);
            // Gen 88 (#26): Exact `rf_onslaught_skill.nut:618-628` spent sync (player roster if PC; self-only for AI/non-PC!), 2-round duration, temp LB
            b.mark_onslaught_spent_for(uid);
            for i in 0..b.n_actors {
                let al = b.actors[i];
                if al.alive()
                    && al.side == side
                    && al.faction == fac
                    && !al.non_combatant()
                    && al.morale != MORALE_FLEEING
                    && !al.is_stunned()
                    && !al.is_sleeping()
                    && al.tile >= 0
                    && b.map.tile_dist(a.tile, al.tile) <= 4
                {
                    b.actors[i].effects |= EFF_ONSLAUGHT;
                    b.actors[i].onslaught_rounds = b.actors[i].onslaught_rounds.max(2);
                    b.actors[i].perks2 |= PERK2_ONSLAUGHT_TEMP_LB;
                }
            }
            true
        }
        ORD_SUB_HUNTING_HOUR => {
            if (a.tac_abil_mask & TAC_BGP_HUNTING_HOUR) == 0 || a.is_live_slot_root_unusable(SSID_BGP_HUNTING_HOUR) {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_BGP_HUNTING_HOUR, 4, 25);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[uid].tac_abil_mask &= !TAC_BGP_HUNTING_HOUR;
            for i in 0..b.n_actors {
                if b.actors[i].alive() && b.actors[i].side == side && (i == uid || (b.actors[i].flags & FL_BEAST) != 0) {
                    b.actors[i].effects &= !(EFF_STUNNED | EFF_NET | EFF_WEB | EFF_DAZED | EFF_STAGGERED | EFF_DISTRACTED);
                    clear_angler_net_6ap(&mut b.actors[i]);
                    b.actors[i].stun_turns = 0;
                    b.actors[i].daze_turns = 0;
                    b.actors[i].stagger_turns = 0;
                    b.actors[i].distracted_turns = 0;
                    let rec = b.actors[i].fat_max / 2;
                    b.actors[i].fat = (b.actors[i].fat - rec).max(0);
                    b.actors[i].r1_init_base += 50;
                    if !b.actors[i].is_undead() && b.actors[i].morale != MORALE_IGNORE {
                        b.actors[i].morale = MORALE_CONFIDENT;
                    }
                }
            }
            true
        }
        ORD_SUB_VOICE_DAVKUL => {
            if (a.tac_abil_mask & TAC_VOICE_DAVKUL) == 0 || a.is_live_slot_root_unusable(SSID_VOICE_DAVKUL) {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_VOICE_DAVKUL, 5, 15);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            for i in 0..b.n_actors {
                if b.actors[i].alive() && b.actors[i].side == side && b.actors[i].uses_fatigue()
                    && b.actors[i].tile >= 0 && b.map.tile_dist(a.tile, b.actors[i].tile) <= 4
                {
                    b.actors[i].fat = (b.actors[i].fat - 20).max(0);
                }
            }
            true
        }
        ORD_SUB_SB_MIRACLE => {
            if (a.tac_abil_mask & TAC_SB_MIRACLE) == 0 || a.is_live_slot_root_unusable(SSID_SB_MIRACLE) {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_SB_MIRACLE, 4, 15);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[uid].tac_abil_mask &= !TAC_SB_MIRACLE;
            for i in 0..b.n_actors {
                if b.actors[i].alive() && b.actors[i].side == side && b.actors[i].tile >= 0 && b.map.tile_dist(a.tile, b.actors[i].tile) <= 2 {
                    b.actors[i].hp = (b.actors[i].hp + 20).min(b.actors[i].hp_max);
                    if b.actors[i].uses_fatigue() {
                        b.actors[i].fat = (b.actors[i].fat - 20).max(0);
                    }
                }
            }
            true
        }
        _ => false,
    }
}

/// Self tactical buff / toggle / consumable (`1=between_eyes`, `2=cheap_trick`, `3=sprint`, `4=taunt`, `5=falcon`, `6=mushrooms`, `7=antidote`, `8=adjust_armor`, `9=rf_bearded_blade`, `10=rf_follow_up`).
pub fn execute_tactical_buff_rs(b: &mut FlatBattleState, uid: usize, sub: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return false;
    }
    let a = b.actors[uid];
    let (req_bit, sub_ssid, def_ap, def_fat) = match sub {
        BUFF_SUB_BETWEEN_EYES => (TAC_BETWEEN_EYES, SSID_BETWEEN_EYES, 2i16, 10i16),
        BUFF_SUB_CHEAP_TRICK => (TAC_CHEAP_TRICK, SSID_CHEAP_TRICK, 0, 10),
        BUFF_SUB_SPRINT => (TAC_RF_SPRINT, SSID_RF_SPRINT, 0, 10),
        BUFF_SUB_TAUNT => (TAC_TAUNT, SSID_TAUNT, 4, 15),
        BUFF_SUB_FALCON => (TAC_FALCON, SSID_FALCON, 3, 15),
        BUFF_SUB_MUSHROOMS => (TAC_MUSHROOMS, SSID_MUSHROOMS, 3, 5),
        BUFF_SUB_ANTIDOTE => (TAC_ANTIDOTE, SSID_ANTIDOTE, 3, 5),
        BUFF_SUB_ADJUST_ARMOR => (TAC_ADJUST_ARMOR, SSID_ADJUST_ARMOR, 7, 30),
        BUFF_SUB_BEARDED_BLADE => (TAC_RF_BEARDED_BLADE, SSID_RF_BEARDED_BLADE, 3, 15),
        BUFF_SUB_FOLLOW_UP => (TAC_RF_FOLLOW_UP, SSID_RF_FOLLOW_UP, 4, 30),
        _ => return false,
    };
    if (a.tac_abil_mask & req_bit) == 0 || a.is_live_slot_root_unusable(sub_ssid) {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(sub_ssid, def_ap, def_fat);
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    match sub {
        BUFF_SUB_BETWEEN_EYES if (a.effects & EFF_BETWEEN_THE_EYES) != 0 => return false,
        BUFF_SUB_CHEAP_TRICK if (a.effects & EFF_CHEAP_TRICK) != 0 || a.cheap_trick_spent != 0 => return false,
        BUFF_SUB_SPRINT if (a.effects & EFF_SPRINT) != 0 => return false,
        BUFF_SUB_MUSHROOMS if (a.effects & EFF_MUSHROOMS) != 0 => return false,
        BUFF_SUB_ANTIDOTE
            if a.poison_turns == 0
                && (a.effects & EFF_POISONED) == 0
                && a.spider_poison_turns == 0
                && (a.effects2 & EFF2_SPIDER_POISON) == 0
                && a.undead_poison_turns == 0
                && a.corpse_poison_turns == 0 =>
        {
            return false;
        }
        BUFF_SUB_ADJUST_ARMOR if (a.effects & EFF_DENTED_ARMOR) == 0 || zoc_count_at(b, a.tile, a.side) > 0 => return false,
        BUFF_SUB_BEARDED_BLADE if (a.effects2 & EFF2_BEARDED_BLADE) != 0 || a.disarm_turns > 0 => return false,
        BUFF_SUB_FOLLOW_UP
            if (a.effects2 & EFF2_FOLLOW_UP) != 0
                || a.disarm_turns > 0
                || !a.is_2h()
                || a.is_ranged()
                || a.pri_is_wep == 0
                || zoc_count_at(b, a.tile, a.side) > 0 =>
        {
            return false;
        }
        _ => {}
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    match sub {
        BUFF_SUB_BETWEEN_EYES => b.actors[uid].effects |= EFF_BETWEEN_THE_EYES,
        BUFF_SUB_CHEAP_TRICK => {
            b.actors[uid].effects |= EFF_CHEAP_TRICK;
            b.actors[uid].cheap_trick_spent = 1;
        }
        BUFF_SUB_SPRINT => b.actors[uid].effects |= EFF_SPRINT,
        BUFF_SUB_TAUNT => b.actors[uid].tgt_attr = b.actors[uid].tgt_attr.max(3.0),
        BUFF_SUB_FALCON => {
            b.actors[uid].tac_abil_mask &= !TAC_FALCON;
            b.actors[uid].r1_init_base += 20;
        }
        BUFF_SUB_MUSHROOMS => {
            b.actors[uid].tac_abil_mask &= !TAC_MUSHROOMS;
            b.actors[uid].effects |= EFF_MUSHROOMS;
        }
        BUFF_SUB_ANTIDOTE => {
            b.actors[uid].tac_abil_mask &= !TAC_ANTIDOTE;
            b.actors[uid].poison_turns = 0;
            b.actors[uid].spider_poison_turns = 0;
            b.actors[uid].spider_poison_stacks = 0;
            b.actors[uid].spider_poison_unticked = 0;
            b.actors[uid].undead_poison_turns = 0;
            b.actors[uid].corpse_poison_turns = 0;
            b.actors[uid].effects &= !(EFF_POISONED | EFF_UNDEAD_POISON);
            b.actors[uid].effects2 &= !(EFF2_SPIDER_POISON | EFF2_PALE_CORPSE_POISON);
        }
        BUFF_SUB_ADJUST_ARMOR => {
            // Exact `rf_adjust_dented_armor_skill.nut`: ONLY removes `effects.rf_dented_armor` (-10% skill / -20% dmg); NEVER adds armor durability!
            b.actors[uid].effects &= !EFF_DENTED_ARMOR;
            b.actors[uid].tac_abil_mask &= !TAC_ADJUST_ARMOR;
        }
        BUFF_SUB_BEARDED_BLADE => {
            b.actors[uid].effects2 |= EFF2_BEARDED_BLADE;
        }
        BUFF_SUB_FOLLOW_UP => {
            b.actors[uid].effects2 |= EFF2_FOLLOW_UP;
            b.actors[uid].follow_up_procs = 0;
        }
        _ => {}
    }
    true
}

/// Ally rescue / first-aid / heals (`1=break_ally_free`, `2=wake_ally`, `3=bandage_ally`, `4=rf_adjust_dented_armor_ally`, `5=sb_heal_skill`, `6=pale_marrow_paste`).
pub fn execute_ally_rescue_rs(b: &mut FlatBattleState, uid: usize, au: usize, sub: i16) -> bool {
    if uid >= b.n_actors || au >= b.n_actors || !b.actors[uid].alive() || !b.actors[au].alive() {
        return false;
    }
    let a = b.actors[uid];
    if b.actors[au].side != a.side {
        return false;
    }
    let d = b.map.tile_dist(a.tile, b.actors[au].tile);
    if sub != RESC_SUB_SB_HEAL && (b.map.levels[a.tile as usize] - b.map.levels[b.actors[au].tile as usize]).abs() > 1 {
        return false;
    }
    match sub {
        RESC_SUB_BREAK_FREE => {
            if uid == au || d != 1 || !b.actors[au].is_rooted() || a.is_live_slot_root_unusable(SSID_BREAK_ALLY_FREE) {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_BREAK_ALLY_FREE, 4, 15);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[au].effects &= !(EFF_NET | EFF_WEB | EFF_ROOTED);
            clear_angler_net_6ap(&mut b.actors[au]);
            true
        }
        RESC_SUB_WAKE_ALLY => {
            if uid == au || d != 1 || !b.actors[au].is_sleeping() || a.is_live_slot_root_unusable(SSID_WAKE_ALLY) {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_WAKE_ALLY, 4, 10);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[au].effects &= !EFF_SLEEPING;
            true
        }
        RESC_SUB_BANDAGE => {
            if (a.tac_abil_mask & TAC_BANDAGE_ALLY) == 0 || d > 1 || b.actors[au].bleed_stacks == 0 || a.is_live_slot_root_unusable(SSID_BANDAGE_ALLY) {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_BANDAGE_ALLY, 4, 10);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[au].bleed_stacks = 0;
            b.actors[au].bleed_turns = 0;
            true
        }
        RESC_SUB_ADJUST_ARMOR_ALLY => {
            if uid == au
                || (a.tac_abil_mask & TAC_ADJUST_ARMOR_ALLY) == 0
                || a.is_live_slot_root_unusable(SSID_ADJUST_ARMOR_ALLY)
                || d != 1
                || (b.actors[au].effects & EFF_DENTED_ARMOR) == 0
                || zoc_count_at(b, a.tile, a.side) > 0
                || zoc_count_at(b, b.actors[au].tile, b.actors[au].side) > 0
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_ADJUST_ARMOR_ALLY, 7, 20);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            // Exact `rf_adjust_dented_armor_ally_skill.nut`: ONLY removes `effects.rf_dented_armor`; NEVER adds armor durability!
            b.actors[au].effects &= !EFF_DENTED_ARMOR;
            b.actors[au].tac_abil_mask &= !TAC_ADJUST_ARMOR;
            true
        }
        RESC_SUB_SB_HEAL => {
            let (rmin, rmax) = a.slot_range(SSID_SB_HEAL, 0, 5);
            if (a.tac_abil_mask & TAC_SB_HEAL) == 0
                || a.is_live_slot_root_unusable(SSID_SB_HEAL)
                || ((a.flags2 & FL2_LIVE_SKILLS) != 0 && a.sb_heal_charges == 0)
                || (d > 0 && !(rmin..=rmax).contains(&d))
                || (d == 0 && rmin > 0 && a.find_skill_slot(SSID_SB_HEAL).map_or(false, |sl| sl.min_r > 0))
            {
                return false;
            }
            let tgt = &b.actors[au];
            if tgt.hp >= tgt.hp_max && tgt.body_arm >= tgt.body_arm_max && tgt.head_arm >= tgt.head_arm_max && tgt.bleed_stacks == 0 {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_SB_HEAL, 3, 15);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            if b.actors[uid].sb_heal_charges > 0 {
                b.actors[uid].sb_heal_charges -= 1;
                if b.actors[uid].sb_heal_charges == 0 {
                    b.actors[uid].tac_abil_mask &= !TAC_SB_HEAL;
                }
            }
            // Exact `sb_heal_skill.nut`: heals `20 + floor(bravery * 0.5)` HP and repairs `80 + floor(bravery * 0.5)` head/body armor
            let brv_half = (b.actor_effective_bravery(uid).max(0.0) * 0.5).floor() as i16;
            let hp_add = 20 + brv_half;
            let arm_add = 80 + brv_half;
            b.actors[au].hp = (b.actors[au].hp + hp_add).min(b.actors[au].hp_max);
            b.actors[au].body_arm = (b.actors[au].body_arm + arm_add).min(b.actors[au].body_arm_max);
            b.actors[au].head_arm = (b.actors[au].head_arm + arm_add).min(b.actors[au].head_arm_max);
            b.actors[au].bleed_stacks = 0;
            b.actors[au].bleed_turns = 0;
            true
        }
        RESC_SUB_MARROW_PASTE => {
            if (a.tac_abil_mask & TAC_MARROW_PASTE) == 0
                || a.is_live_slot_root_unusable(SSID_MARROW_PASTE)
                || d > 1
                || !b.actors[au].is_undead()
                || (b.actors[au].hp >= b.actors[au].hp_max && b.actors[au].bleed_stacks == 0)
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_MARROW_PASTE, 4, 10);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[uid].tac_abil_mask &= !TAC_MARROW_PASTE;
            let heal = ((b.actors[au].hp_max as i32) / 4).max(10) as i16;
            b.actors[au].hp = (b.actors[au].hp + heal).min(b.actors[au].hp_max);
            b.actors[au].bleed_stacks = 0;
            b.actors[au].bleed_turns = 0;
            true
        }
        _ => false,
    }
}

/// Alchemy bombs & flasks (`0=fire`, `1=daze`, `2=smoke`, `3=acid`, `4=holy`; hand-thrown 1..3 or Sling 2..6).
/// Exact BB/Modular Vanilla legality: `acid` & `holy` require an occupied target tile; `fire`/`daze`/`smoke` accept any tile!
pub fn execute_throw_bomb_rs(b: &mut FlatBattleState, uid: usize, dest_tile: i16, bomb_sub: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || dest_tile < 0 || (dest_tile as usize) >= b.map.n_tiles {
        return false;
    }
    let bit = match bomb_sub {
        BOMB_SUB_FIRE => BOMB_FIRE,
        BOMB_SUB_DAZE => BOMB_DAZE,
        BOMB_SUB_SMOKE => BOMB_SMOKE,
        BOMB_SUB_ACID => BOMB_ACID,
        BOMB_SUB_HOLY => BOMB_HOLY,
        _ => return false,
    };
    let a = b.actors[uid];
    if (a.bomb_mask & bit) == 0 {
        return false;
    }
    let b_ssid = bomb_ssid_from_sub(bomb_sub);
    let slot_opt = a.find_skill_slot(b_ssid);
    if slot_opt.is_some() && a.is_live_slot_root_unusable(b_ssid) {
        return false;
    }
    let has_sling = (a.bomb_mask & BOMB_SLING_RANGE) != 0
        || slot_opt.map_or(false, |sl| sl.min_r >= 2 || sl.max_r >= 5);
    let in_bag = (a.bomb_mask & BOMB_IN_BAG) != 0 && slot_opt.is_none() && !has_sling;
    let sw_ap = if in_bag { quick_hands_swap_ap(&a, false, false) } else { 0 };
    let (ap_c, fat_c) = a.slot_ap_fat(b_ssid, 5, if has_sling { 25 } else { 20 });
    let (min_r, base_max_r) = a.slot_range(b_ssid, if has_sling { 2 } else { 1 }, if has_sling { 6 } else { 3 });
    if has_sling && zoc_count_at(b, a.tile, a.side) > 0 {
        return false;
    }
    let elev_b = if has_sling {
        (b.map.levels[a.tile as usize] - b.map.levels[dest_tile as usize]).max(0) as i32
    } else {
        0
    };
    let max_r = base_max_r + elev_b;
    let d = b.map.tile_dist(a.tile, dest_tile);
    if d < min_r || d > max_r || !has_los(&b.map, a.tile, dest_tile) {
        return false;
    }
    if matches!(bomb_sub, BOMB_SUB_ACID | BOMB_SUB_HOLY) && b.occ_actor[dest_tile as usize] < 0 {
        return false;
    }
    if a.ap < sw_ap + ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    if in_bag && sw_ap == 0 {
        b.actors[uid].quick_hands_spent = 1;
    }
    b.actors[uid].ap -= sw_ap + ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    apply_fly_swarm_action_fatigue(b, uid);
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    b.actors[uid].bomb_mask &= !bit;
    let side = a.side;
    let mut ring = [-1i16; 7];
    ring[0] = dest_tile;
    let mut nr = 1usize;
    for dir in 0..6 {
        let nb = b.map.neighbors[dest_tile as usize][dir];
        if nb >= 0 && (nb as usize) < b.map.n_tiles {
            ring[nr] = nb;
            nr += 1;
        }
    }
    if bomb_sub == BOMB_SUB_FIRE {
        for &t in &ring[..nr] {
            b.fire_tile_turns[t as usize] = b.fire_tile_turns[t as usize].max(2);
        }
    }
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
    for (idx, &t) in ring[..nr].iter().enumerate() {
        let occ = b.occ_actor[t as usize];
        if occ < 0 {
            continue;
        }
        let tu = occ as usize;
        if !b.actors[tu].alive() || b.actors[tu].is_immobile_mortar() {
            continue;
        }
        match bomb_sub {
            BOMB_SUB_FIRE => {
                apply_fire_tile_damage(b, tu);
            }
            BOMB_SUB_DAZE => {
                if (b.actors[tu].flags2 & FL2_IMM_DAZE) == 0 {
                    b.actors[tu].daze_turns = b.actors[tu].daze_turns.max(2);
                    b.actors[tu].effects |= EFF_DAZED;
                }
                if !b.actors[tu].is_undead() {
                    check_morale_dir(b, tu, -1, -10);
                }
            }
            BOMB_SUB_SMOKE => {
                if b.actors[tu].side == side {
                    b.actors[tu].effects |= EFF_COVERED_BY_ALLY;
                }
            }
            BOMB_SUB_ACID => {
                let frac = if idx == 0 { 0.22f32 } else { 0.12f32 };
                let min_d = if idx == 0 { 25i16 } else { 12i16 };
                let bd = ((b.actors[tu].body_arm_max as f32) * frac).round().max(min_d as f32) as i16;
                let hd = ((b.actors[tu].head_arm_max as f32) * frac).round().max((min_d / 2) as f32) as i16;
                let b_loss = bd.min(b.actors[tu].body_arm);
                let h_loss = hd.min(b.actors[tu].head_arm);
                b.actors[tu].body_arm = (b.actors[tu].body_arm - b_loss).max(0);
                b.actors[tu].head_arm = (b.actors[tu].head_arm - h_loss).max(0);
                if b.actors[tu].side != side {
                    if side == 0 { b.p_dmg += (b_loss + h_loss) as i32; } else { b.e_dmg += (b_loss + h_loss) as i32; }
                }
            }
            BOMB_SUB_HOLY => {
                if b.actors[tu].is_undead() {
                    let hp_d = if idx == 0 { b.rng.randint(45, 60) } else { b.rng.randint(20, 30) };
                    b.actors[tu].hp -= hp_d as i16;
                    if b.actors[tu].side != side {
                        if side == 0 { b.p_dmg += hp_d; } else { b.e_dmg += hp_d; }
                    }
                    if b.actors[tu].hp <= 0 {
                        on_actor_killed(b, Some(uid), tu, false);
                    }
                }
            }
            _ => {}
        }
    }
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
    if b.death_burst_defer_depth == 0 {
        flush_pending_death_bursts(b);
    }
    true
}

/// Unleash allied Wardog / Wolf / Direwolf on adjacent empty tile (`3 AP, 0 Fat, r=1`).
pub fn execute_unleash_pet_rs(b: &mut FlatBattleState, uid: usize, dest_tile: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.n_actors >= MAX_ACTORS {
        return false;
    }
    let a = b.actors[uid];
    if (a.flags2 & FL2_HAS_UNLEASH_PET) == 0 || dest_tile < 0 || (dest_tile as usize) >= b.map.n_tiles {
        return false;
    }
    if b.occ_actor[dest_tile as usize] >= 0 || b.map.static_blocked[dest_tile as usize] != 0 {
        return false;
    }
    if b.map.tile_dist(a.tile, dest_tile) != 1 || (b.map.levels[a.tile as usize] - b.map.levels[dest_tile as usize]).abs() > 1 {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_UNLEASH_PET, 3, 0);
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.actors[uid].flags2 &= !FL2_HAS_UNLEASH_PET;
    let nu = b.n_actors;
    let mut pet = FlatActor::default();
    pet.uid = nu as u16;
    pet.side = a.side;
    pet.orig_side = a.side;
    pet.faction = a.faction;
    pet.tile = dest_tile;
    pet.flags = FL_ALIVE | FL_SUMMON | FL_BEAST;
    pet.skills = SK_PRIMARY_MELEE;
    pet.hp_max = 60;
    pet.hp = 60;
    pet.body_arm_max = 35;
    pet.body_arm = 35;
    pet.head_arm_max = 25;
    pet.head_arm = 25;
    pet.ap_max = 12;
    pet.ap = 12;
    pet.msk = 65;
    pet.r1_msk_unbaked = 65.0;
    pet.mdef = 12;
    pet.r1_mdef_unbaked = 12.0;
    pet.rdef = 12;
    pet.r1_rdef_unbaked = 12.0;
    pet.init = 125;
    pet.base_init = 125;
    pet.r1_init_base = 125;
    pet.dmg_min = 25;
    pet.dmg_max = 40;
    pet.pri_ap = 4;
    pet.pri_fat = 8;
    pet.hydrate_default_skill_slots();
    b.actors[nu] = pet;
    b.occ_actor[dest_tile as usize] = nu as i16;
    b.push_tq(nu as u16);
    b.n_actors += 1;
    true
}

/// Category 4 Monster: Hexe `actives.hex` (4 AP, r=1..8, links Hexe HP damage onto cursed target).
pub fn execute_mon_hex_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_MON_HEX) == 0 || (a.effects & EFF_HEX_MASTER) != 0 {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_HEX, 4, 15);
    let d = b.map.tile_dist(a.tile, b.actors[ti].tile);
    if !(1..=8).contains(&d) || a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.actors[uid].effects |= EFF_HEX_MASTER;
    b.actors[uid].hex_link_uid = ti as i8;
    // Gen 88 (#22): Hexe Hex Master lasts 1 turn and expires at caster's next turn start
    b.actors[uid].hex_turns = 1;
    true
}

/// Category 4 Monster: Hexe `actives.charm` (5 AP, r=1..7, 2 morale checks vs Bravery -> temporary side flip!).
pub fn execute_mon_charm_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_MON_CHARM) == 0 || b.actors[ti].is_undead() || (b.actors[ti].effects & EFF_CHARMED) != 0 {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_CHARM, 5, 20);
    let d = b.map.tile_dist(a.tile, b.actors[ti].tile);
    if !(1..=7).contains(&d) || a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    let brv = (b.actor_effective_bravery(ti).round() as i32 + banner_resolve_aura_bonus(b, ti)).clamp(15, 95);
    let fail1 = b.rng.randint(1, 100) > brv;
    let fail2 = b.rng.randint(1, 100) > brv;
    if fail1 || fail2 {
        b.actors[ti].effects |= EFF_CHARMED;
        b.actors[ti].charm_turns = 2;
        // Gen 88 (#23): track exact charming Hexe for multi-Hexe death uncharm & preserve original side
        b.actors[ti].charmed_by_uid = uid as i16;
        b.actors[ti].side = a.side;
    }
    true
}

/// Gen 88 (#18): Pale/BGP Curse of Ages — 6 AP / 24 Fat (5/18 mastered), r=1..7 (8 Scourge),
/// 7-hex AoE (center + 6 neighbors), refreshable, 3/4 turns, armor decay `10 + W/4` per hit.
pub fn execute_curse_of_ages_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    let a = b.actors[uid];
    if (a.skills & SK_CURSE_AGES) == 0
        || b.actors[ti].side == a.side
        || a.is_live_slot_root_unusable(SSID_CURSE_AGES)
    {
        return false;
    }
    let (cu_ap, cu_fat) = a.slot_ap_fat(SSID_CURSE_AGES, 6, 24);
    let (cu_rmin, cu_rmax) = a.slot_range(SSID_CURSE_AGES, 1, 7);
    let ct = b.actors[ti].tile;
    let d = b.map.tile_dist(a.tile, ct);
    if d < cu_rmin || d > cu_rmax || a.ap < cu_ap || (a.uses_fatigue() && a.fat + cu_fat > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= cu_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + cu_fat).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    let dur: i8 = if (a.perks & PERK_NECRO_GRANDMASTER) != 0 { 4 } else { 3 };
    let w = if a.will > 0 { a.will as i32 } else { (a.brav as i32 - 20).max(0) };
    let decay: i8 = (10 + w / 4).clamp(1, 120) as i8;
    let mut ring = [-1i16; 7];
    ring[0] = ct;
    let mut nr = 1usize;
    for dir in 0..6 {
        let nb = b.map.neighbors[ct as usize][dir];
        if nb >= 0 && (nb as usize) < b.map.n_tiles {
            ring[nr] = nb;
            nr += 1;
        }
    }
    for &t in &ring[..nr] {
        let occ = b.occ_actor[t as usize];
        if occ < 0 {
            continue;
        }
        let tu = occ as usize;
        if b.actors[tu].alive() && !b.actors[tu].non_combatant() && b.actors[tu].side != a.side {
            b.actors[tu].curse_turns = dur;
            // Gen 88 (#18): Exact `bgp_curse_of_ages_effect.nut:40-45` directly overwrites `Decay` on refresh!
            b.actors[tu].curse_decay = decay;
            b.actors[tu].effects |= EFF_CURSED;
        }
    }
    true
}

/// Gen 88 (#19): Pale/BGP Necro Infusion — 4 AP / 12 Fat (3/9 mastered), r=1..8, 2/3 turns,
/// refreshable; heals `10 + W/4` HP & restores `10 + W/6` Fatigue every cast;
/// grants up to `+4 AP` ONLY on initial application (`!had_infusion`) when target has not ended turn.
pub fn execute_necro_infusion_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    let a = b.actors[uid];
    let al = b.actors[ti];
    if (a.skills & SK_INFUSE) == 0
        || al.side != a.side
        || !al.is_undead()
        || a.is_live_slot_root_unusable(SSID_NECRO_INFUSION)
    {
        return false;
    }
    let (inf_ap, inf_fat) = a.slot_ap_fat(SSID_NECRO_INFUSION, 4, 12);
    let (inf_rmin, inf_rmax) = a.slot_range(SSID_NECRO_INFUSION, 1, 8);
    let d = b.map.tile_dist(a.tile, al.tile);
    if d < inf_rmin || d > inf_rmax || a.ap < inf_ap || (a.uses_fatigue() && a.fat + inf_fat > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= inf_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + inf_fat).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    let had_infusion = b.actors[ti].infusion_turns > 0 || (b.actors[ti].effects & EFF_INFUSED) != 0;
    let dur: i8 = if (a.perks & PERK_NECRO_GRANDMASTER) != 0 { 3 } else { 2 };
    let w = if a.will > 0 { a.will as i32 } else { (a.brav as i32 - 20).max(0) };
    let heal_hp = (10 + w / 4) as i16;
    b.actors[ti].hp = (b.actors[ti].hp + heal_hp).min(b.actors[ti].hp_max);
    if b.actors[ti].fat > 0 {
        let rec_fat = (10 + w / 6) as i16;
        b.actors[ti].fat = (b.actors[ti].fat - rec_fat).max(0);
    }
    b.actors[ti].infusion_turns = dur;
    b.actors[ti].effects |= EFF_INFUSED;
    if !had_infusion && b.actors[ti].is_turn_done == 0 {
        let ap_cap = b.actors[ti].dynamic_ap_max();
        b.actors[ti].ap = (b.actors[ti].ap + 4).min(ap_cap);
    }
    true
}

/// Gen 88 (#37): Reforged `actives.rf_cover_ally` — bidirectional binding, provider -15 four-stat penalty,
/// ally +5000 initiative & immediate `move_under_cover_ready = 1`.
pub fn execute_cover_ally_rs(b: &mut FlatBattleState, uid: usize, au: usize) -> bool {
    if uid >= b.n_actors || au >= b.n_actors || uid == au || !b.actors[uid].alive() || !b.actors[au].alive() {
        return false;
    }
    let a = b.actors[uid];
    let al = b.actors[au];
    if (a.skills & SK_COVER_ALLY) == 0
        || al.side != a.side
        || !a.has_shield()
        || a.is_rooted()
        || al.is_rooted()
        || al.is_stunned()
        || a.is_live_slot_root_unusable(SSID_COVER_ALLY)
    {
        return false;
    }
    let (cov_ap, cov_fat) = a.slot_ap_fat(SSID_COVER_ALLY, 4, 20);
    if b.map.tile_dist(a.tile, al.tile) != 1
        || (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() > 1
        || a.ap < cov_ap
        || (a.uses_fatigue() && a.fat + cov_fat > a.fat_max)
    {
        return false;
    }
    b.actors[uid].ap -= cov_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + cov_fat).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    clear_cover_ally_link(b, uid);
    clear_cover_ally_link(b, au);
    b.actors[uid].cover_ally_uid = au as i16;
    b.actors[uid].effects2 |= EFF2_COVERING_ALLY;
    b.actors[au].covered_by_uid = uid as i16;
    b.actors[au].effects |= EFF_COVERED_BY_ALLY;
    b.actors[au].move_under_cover_ready = 1;
    true
}

/// Gen 88 (#29): Pale Soul Strike (`actives.pale_soul_strike`, r=1..2, dynamic 6/5/4 AP & 16 Fat, unique global Prey).
pub fn execute_pale_soul_strike_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    let a = b.actors[uid];
    let t = b.actors[ti];
    if (a.skills & SK_PALE_SOUL_STRIKE) == 0
        || a.disarm_turns != 0
        || t.side == a.side
        || a.is_live_slot_root_unusable(SSID_PALE_SOUL_STRIKE)
    {
        return false;
    }
    let (ss_ap, ss_fat) = a.slot_ap_fat(SSID_PALE_SOUL_STRIKE, 6, 16);
    let (ss_rmin, ss_rmax) = a.slot_range(SSID_PALE_SOUL_STRIKE, 1, 2);
    let d = b.map.tile_dist(a.tile, t.tile);
    if d < ss_rmin
        || d > ss_rmax
        || (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs() > 1
        || a.ap < ss_ap
        || (a.uses_fatigue() && a.fat + ss_fat > a.fat_max)
    {
        return false;
    }
    let mut p = AttackProfile::primary_of(&a);
    p.is_ranged = false;
    p.is_soul_strike = true;
    p.ap_cost = ss_ap;
    p.fat_cost = ss_fat;
    p.fat_is_final = true;
    p.min_r = ss_rmin;
    p.max_r = ss_rmax;
    execute_attack(b, uid, ti, &p)
}

/// Gen 88 (#30): Pale Soul Chain (`actives.pale_soul_chain`, dynamic `soul_chain_thr` & `soul_chain_avail` resource gate).
pub fn execute_pale_soul_chain_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    let a = b.actors[uid];
    let e = b.actors[ti];
    if (a.skills & SK_PALE_SOUL_CHAIN) == 0
        || b.soul_chain_avail == 0
        || b.soul_chain_marked_uid >= 0
        || e.side == a.side
        || (e.flags2 & FL2_SOUL_COLLECTIBLE) == 0
        || a.is_live_slot_root_unusable(SSID_PALE_SOUL_CHAIN)
    {
        return false;
    }
    let thr = if b.soul_chain_thr > 0 { b.soul_chain_thr as i32 } else { 30 };
    if (e.hp as i32) * 100 > (e.hp_max.max(1) as i32) * thr {
        return false;
    }
    let (sc_ap, sc_fat) = a.slot_ap_fat(SSID_PALE_SOUL_CHAIN, 4, 16);
    let (sc_rmin, sc_rmax) = a.slot_range(SSID_PALE_SOUL_CHAIN, 1, 6);
    let d = b.map.tile_dist(a.tile, e.tile);
    if d < sc_rmin || d > sc_rmax || a.ap < sc_ap || (a.uses_fatigue() && a.fat + sc_fat > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= sc_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + sc_fat).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    b.soul_chain_marked_uid = ti as i16;
    b.actors[ti].effects |= EFF_PALE_BOUND_SOUL;
    if b.actors[ti].morale == MORALE_FLEEING {
        b.actors[ti].morale = MORALE_BREAKING;
    }
    true
}

/// Gen 88 (#30): Pale Soul Bind (`actives.pale_soul_bind`, `soul_bind_avail` & 1/battle gate, spawns 9-AP Soulbinder elite).
pub fn execute_pale_soul_bind_rs(b: &mut FlatBattleState, uid: usize, bt: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.n_actors >= MAX_ACTORS {
        return false;
    }
    let a = b.actors[uid];
    if (a.skills & SK_PALE_SOUL_BIND) == 0
        || b.soul_bind_avail == 0
        || b.soul_bind_used != 0
        || bt < 0
        || (bt as usize) >= b.map.n_tiles
        || a.is_live_slot_root_unusable(SSID_PALE_SOUL_BIND)
    {
        return false;
    }
    let btu = bt as usize;
    let cf = b.corpse_tile[btu];
    if (cf & CORPSE_PRESENT) == 0 || (cf & CORPSE_GUARD) != 0 || (cf & CORPSE_SOULBIND) == 0 || b.occ_actor[btu] >= 0 {
        return false;
    }
    let (sb_ap, sb_fat) = a.slot_ap_fat(SSID_PALE_SOUL_BIND, 4, 20);
    let (sb_rmin, sb_rmax) = a.slot_range(SSID_PALE_SOUL_BIND, 1, 99);
    let d = b.map.tile_dist(a.tile, bt);
    if d < sb_rmin || d > sb_rmax || a.ap < sb_ap || (a.uses_fatigue() && a.fat + sb_fat > a.fat_max) {
        return false;
    }
    let r_hp = b.corpse_max_hp[btu].clamp(115, 280);
    let r_arm = b.corpse_armor[btu].clamp(90, 300);
    b.corpse_tile[btu] = 0;
    b.corpse_max_hp[btu] = 0;
    b.corpse_armor[btu] = 0;
    b.corpse_armor_parts[btu] = [-1; 4];
    b.actors[uid].ap -= sb_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + sb_fat).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    b.soul_bind_used = 1;
    let nu = b.n_actors;
    let mut z = FlatActor::default();
    z.uid = nu as u16;
    z.side = a.side;
    z.orig_side = a.side;
    z.faction = a.faction;
    z.tile = bt;
    z.flags = FL_ALIVE | FL_UNDEAD | FL_IS_ZOMBIE | FL_SUMMON;
    z.skills = SK_PRIMARY_MELEE;
    z.morale = MORALE_IGNORE;
    z.ap_max = 9;
    z.ap = 9;
    z.hp_max = r_hp;
    z.hp = r_hp;
    z.body_arm_max = r_arm;
    z.body_arm = r_arm;
    z.head_arm_max = ((r_arm as i32 * 4) / 5).max(80) as i16;
    z.head_arm = z.head_arm_max;
    z.fat_max = 120;
    z.init = 100;
    z.base_init = 100;
    z.r1_init_base = 100;
    z.msk = 78;
    z.r1_msk_unbaked = 78.0;
    z.mdef = 18;
    z.r1_mdef_unbaked = 18.0;
    z.rdef = 15;
    z.r1_rdef_unbaked = 15.0;
    z.dmg_min = 50;
    z.dmg_max = 75;
    z.pri_ap = 4;
    z.pri_fat = 8;
    z.master_uid = uid as i16;
    if (a.perks & PERK_NECRO_FLY_SWARM) != 0 {
        z.perks2 |= PERK2_FLY_SWARM_MINION;
    }
    z.hydrate_default_skill_slots();
    b.actors[nu] = z;
    b.occ_actor[btu] = nu as i16;
    b.push_tq(nu as u16);
    b.n_actors += 1;
    true
}

/// Gen 88 (#34): BGP Devastating Sweep (`actives.bgp_devastating_sweep`):
/// - 6 AP / 35 Fat, shared 3-round cooldown (`b.round > devastating_cd_until`, sets `b.round + 2`);
/// - Strikes primary target + adjacent 2 flank enemies ONLY (no friendly fire, NO `-15` sweep hit penalty);
/// - `1.40x` dmg, `+0.30` direct dmg, `+35` head chance, followed by 3-behind + center shockwave even on miss!
pub fn execute_devastating_sweep_rs(b: &mut FlatBattleState, uid: usize, aim_tile: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return false;
    }
    let a = b.actors[uid];
    if a.disarm_turns != 0
        || b.round <= a.devastating_cd_until
        || (a.find_skill_slot(SSID_DEVASTATING_SWEEP).is_none() && (a.perks2 & PERK2_BGP_DEVASTATING_BLOW) == 0)
        || a.is_live_slot_root_unusable(SSID_DEVASTATING_SWEEP)
    {
        return false;
    }
    if aim_tile < 0 || (aim_tile as usize) >= b.map.n_tiles {
        return false;
    }
    if b.map.tile_dist(a.tile, aim_tile) != 1
        || (b.map.levels[a.tile as usize] - b.map.levels[aim_tile as usize]).abs() > 1
    {
        return false;
    }
    let (sw_ap, sw_fat) = a.slot_ap_fat(SSID_DEVASTATING_SWEEP, 6, 35);
    if a.ap < sw_ap || (a.uses_fatigue() && a.fat + sw_fat > a.fat_max) {
        return false;
    }
    let (arc, na) = aoe_swing_tiles(&b.map, a.tile, aim_tile);
    let mut tgts = [0usize; 6];
    let mut nt = 0usize;
    let primary_occ = b.occ_actor[aim_tile as usize];
    if primary_occ >= 0 {
        let pu = primary_occ as usize;
        if b.actors[pu].alive() && !b.actors[pu].non_combatant() && b.actors[pu].side != a.side {
            tgts[nt] = pu;
            nt += 1;
        }
    }
    for &t in &arc[..na] {
        if t < 0 || t == aim_tile {
            continue;
        }
        let occ = b.occ_actor[t as usize];
        if occ >= 0 {
            let u = occ as usize;
            if b.actors[u].alive() && !b.actors[u].non_combatant() && b.actors[u].side != a.side {
                tgts[nt] = u;
                nt += 1;
            }
        }
    }
    if nt == 0 {
        return false;
    }
    let mut p = AttackProfile::primary_of(&a);
    p.is_ranged = false;
    p.is_aoe = true;
    p.is_devastating = true;
    p.sec_flags |= SEC_FL_DEVASTATING_BLOW;
    p.ap_cost = sw_ap;
    p.fat_cost = sw_fat;
    p.fat_is_final = true;
    p.min_r = 1;
    p.max_r = 1;
    p.dmg_mult = 1.40;
    p.dir_mult = (p.dir_mult + 0.30).min(1.0);
    if let Some((sl, dm)) = a.find_skill_slot_with_meta(SSID_DEVASTATING_SWEEP) {
        if sl.dmg_mult_pct > 0 {
            p.dmg_mult = (sl.dmg_mult_pct as f32) * 0.01;
        }
        p.hit_bonus += sl.hit_bonus as i32;
        p.dmg_meta = dm;
        p.no_hitchance = (dm & SDMG_NO_HITCHANCE) != 0;
    }
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
    execute_attack(b, uid, tgts[0], &p);
    for &extra_u in &tgts[1..nt] {
        if b.actors[uid].alive() && b.actors[extra_u].alive() {
            let mut p_free = p;
            p_free.ap_cost = 0;
            p_free.fat_cost = 0;
            p_free.later_hit = true;
            execute_attack(b, uid, extra_u, &p_free);
        }
    }
    if b.actors[uid].alive() {
        apply_devastating_shockwave(b, uid, aim_tile);
    }
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
    if b.death_burst_defer_depth == 0 {
        flush_pending_death_bursts(b);
    }
    true
}

/// Gen 88 (#42): BGP Feint (`actives.bgp_feint`) — 3 AP / 15 Fat, r=1..2, strictly `PERK2_FRIENDLY_BEAST` (`PlayerAnimals`) at BOTH d=1 & d=2;
/// beast gains `EFF2_FEINT_GUARD` (+15 MDef until beast turn end), caster gains `EFF2_FEINT_HASTE` (+30 Init cross-round).
pub fn execute_bgp_feint_rs(b: &mut FlatBattleState, uid: usize, au: usize) -> bool {
    if uid >= b.n_actors || au >= b.n_actors || uid == au || !b.actors[uid].alive() || !b.actors[au].alive() {
        return false;
    }
    let a = b.actors[uid];
    let al = b.actors[au];
    let is_friendly_beast = al.side == a.side && (al.perks2 & PERK2_FRIENDLY_BEAST) != 0;
    if (a.tac_abil_mask & TAC_BGP_FEINT) == 0
        || !is_friendly_beast
        || a.is_rooted()
        || al.is_rooted()
        || al.is_stunned()
        || al.is_immobile_mortar()
        || (al.effects & EFF_UNHOLD_RACIAL) != 0
        || a.is_live_slot_root_unusable(SSID_BGP_FEINT)
    {
        return false;
    }
    let (f_ap, f_fat) = a.slot_ap_fat(SSID_BGP_FEINT, 3, 15);
    let (f_rmin, f_rmax) = a.slot_range(SSID_BGP_FEINT, 1, 2);
    let t_me = a.tile;
    let t_al = al.tile;
    let d = b.map.tile_dist(t_me, t_al);
    if d < f_rmin
        || d > f_rmax
        || (b.map.levels[t_me as usize] - b.map.levels[t_al as usize]).abs() > 1
        || a.ap < f_ap
        || (a.uses_fatigue() && a.fat + f_fat > a.fat_max)
    {
        return false;
    }
    b.actors[uid].ap -= f_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + f_fat).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    apply_fly_swarm_action_fatigue(b, uid);
    b.actors[uid].tile = t_al;
    b.actors[au].tile = t_me;
    b.occ_actor[t_al as usize] = uid as i16;
    b.occ_actor[t_me as usize] = au as i16;
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    b.actors[au].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    validate_cover_ally_links(b, uid);
    validate_cover_ally_links(b, au);
    b.actors[au].effects2 |= EFF2_FEINT_GUARD;
    b.actors[uid].effects2 |= EFF2_FEINT_HASTE;
    b.actors[uid].feint_haste_round = b.round;
    true
}

/// Gen 88 (#56): Reforged `actives.rf_net_pull` — 6 AP / 25 Fat, exact range 2, auto-hit pull (`pull_lvl <= user_lvl`),
/// strips Shieldwall/Spearwall/Riposte, applies falling damage (`max(0, |Δlvl|-1)*10` HP + 5 Fat), consumes net -> Double Grip,
/// and if target survives applies Net (6 AP Angler break-free) + Staggered!
pub fn execute_rf_net_pull_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    let a = b.actors[uid];
    let t = b.actors[ti];
    if (a.tac_abil_mask & TAC_RF_NET_PULL) == 0
        || t.side == a.side
        || t.is_rooted()
        || (t.flags & (FL_IMM_ROOT | FL_IMM_KB)) != 0
        || (t.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) != 0
        || t.base_reach >= 9
        || a.is_live_slot_root_unusable(SSID_RF_NET_PULL)
    {
        return false;
    }
    let (np_ap, np_fat) = a.slot_ap_fat(SSID_RF_NET_PULL, 6, 25);
    let (np_rmin, np_rmax) = a.slot_range(SSID_RF_NET_PULL, 2, 2);
    let at = a.tile;
    let tt = t.tile;
    let d = b.map.tile_dist(at, tt);
    if d < np_rmin
        || d > np_rmax
        || (b.map.levels[at as usize] - b.map.levels[tt as usize]).abs() > 1
        || a.ap < np_ap
        || (a.uses_fatigue() && a.fat + np_fat > a.fat_max)
    {
        return false;
    }
    let mut pull_t: i16 = -1;
    let user_lvl = b.map.levels[at as usize];
    for dir in 0..6 {
        let nb = b.map.neighbors[at as usize][dir];
        if nb >= 0
            && (nb as usize) < b.map.n_tiles
            && b.occ_actor[nb as usize] < 0
            && b.map.static_blocked[nb as usize] == 0
            && b.map.levels[nb as usize] <= user_lvl
            && b.map.tile_dist(nb, tt) == 1
        {
            pull_t = nb;
            break;
        }
    }
    if pull_t < 0 {
        return false;
    }
    b.actors[uid].ap -= np_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + np_fat).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    apply_fly_swarm_action_fatigue(b, uid);
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    b.actors[uid].skills &= !SK_THROW_NET;
    b.actors[uid].flags2 &= !FL2_HAS_OFFHAND_NET;
    b.actors[uid].tac_abil_mask &= !TAC_RF_NET_PULL;
    if !b.actors[uid].is_2h() && !b.actors[uid].has_shield() && (b.actors[uid].flags2 & FL2_GAINED_DOUBLE_GRIP) == 0 {
        b.actors[uid].melee_mult *= 1.25;
        b.actors[uid].flags2 |= FL2_GAINED_DOUBLE_GRIP;
    }
    let orig_tgt_lvl = b.map.levels[tt as usize];
    let pull_lvl = b.map.levels[pull_t as usize];
    b.occ_actor[tt as usize] = -1;
    b.occ_actor[pull_t as usize] = ti as i16;
    b.actors[ti].tile = pull_t;
    b.actors[ti].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    validate_cover_ally_links(b, ti);
    let lvl_drop = (orig_tgt_lvl as i32 - pull_lvl as i32).abs();
    if lvl_drop >= 2 {
        let fdmg = ((lvl_drop - 1) * 10) as i16;
        apply_direct_hp_damage(b, uid, ti, fdmg);
        if b.actors[ti].alive() && b.actors[ti].uses_fatigue() {
            b.actors[ti].fat = (b.actors[ti].fat + 5).min(b.actors[ti].fat_max);
        }
    }
    if b.actors[ti].alive() {
        b.actors[ti].effects |= EFF_NET | EFF_STAGGERED;
        b.actors[ti].stagger_turns = b.actors[ti].stagger_turns.max(1);
        b.actors[ti].effects2 |= EFF2_ANGLER_NET_6AP;
        for si in 0..(b.actors[ti].n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
            if b.actors[ti].skill_slots[si].ssid == SSID_BREAK_FREE {
                let cur_ap = b.actors[ti].skill_slots[si].ap_cost;
                b.actors[ti].skill_slots[si].ap_cost = ((cur_ap as f32) * 1.5).floor().clamp(4.0, 9.0) as i8;
            }
        }
    }
    true
}

/// Category 4 Monster: Nachzehrer `actives.gruesome_feast` (consumes corpse -> full heal + tier 1->2->3 evolution).
pub fn execute_mon_feast_rs(b: &mut FlatBattleState, uid: usize, corpse_t: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || corpse_t < 0 || (corpse_t as usize) >= b.map.n_tiles {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_MON_FEAST) == 0 || (b.corpse_tile[corpse_t as usize] & CORPSE_PRESENT) == 0 {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_GRUESOME_FEAST, 4, 15);
    if corpse_t != a.tile {
        if a.is_rooted() || b.occ_actor[corpse_t as usize] >= 0 {
            return false;
        }
        let rg = compute_reachable(b, uid, a.ap - ap_c);
        if rg.best_ap[corpse_t as usize] >= 99 {
            return false;
        }
        if !move_actor(b, uid, corpse_t, rg.best_ap[corpse_t as usize], rg.best_fat[corpse_t as usize], rg.best_steps[corpse_t as usize]) {
            return false;
        }
    }
    if b.actors[uid].ap < ap_c || (b.actors[uid].uses_fatigue() && b.actors[uid].fat + fat_c > b.actors[uid].fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.corpse_tile[corpse_t as usize] = 0;
    b.corpse_max_hp[corpse_t as usize] = 0;
    b.corpse_armor[corpse_t as usize] = 0;
    b.corpse_armor_parts[corpse_t as usize] = [-1; 4];
    if b.actors[uid].nach_tier < 3 {
        b.actors[uid].nach_tier = (b.actors[uid].nach_tier + 1).min(3);
        b.actors[uid].hp_max += 45;
        b.actors[uid].dmg_min += 8;
        b.actors[uid].dmg_max += 12;
        if b.actors[uid].nach_tier >= 3 {
            b.actors[uid].tac_abil_mask |= TAC_MON_SWALLOW;
            b.actors[uid].flags |= FL_HVT_ELITE;
        }
    }
    b.actors[uid].hp = b.actors[uid].hp_max;
    true
}

/// Category 4 Monster: Tier-3 Nachzehrer `actives.swallow_whole` (9 AP / 25 Fat, r=1; 10..=20 HP damage leaving min 5 HP, detaches target until Nachzehrer dies).
pub fn execute_mon_swallow_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_MON_SWALLOW) == 0 || a.nach_tier < 3 || a.swallowed_uid >= 0 {
        return false;
    }
    // Gen 88 (#61): Hostile target, and enemy Nachzehrer can only swallow player-controlled units!
    if b.actors[ti].side == a.side || (a.side == 1 && (b.actors[ti].effects2 & EFF2_NON_PLAYER_CTRL) != 0) {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_SWALLOW_WHOLE, 9, 25);
    let tt = b.actors[ti].tile;
    if b.map.tile_dist(a.tile, tt) != 1 || (b.map.levels[a.tile as usize] - b.map.levels[tt as usize]).abs() > 1 {
        return false;
    }
    if b.actors[ti].is_rooted()
        || b.actors[ti].base_reach >= 9
        || (b.actors[ti].flags & FL_IMM_KB) != 0
        || (b.actors[ti].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) != 0
    {
        return false;
    }
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    apply_fly_swarm_action_fatigue(b, uid);
    b.actors[uid].swallowed_uid = ti as i8;
    if tt >= 0 && (tt as usize) < b.map.n_tiles && b.occ_actor[tt as usize] == ti as i16 {
        b.occ_actor[tt as usize] = -1;
    }
    b.actors[ti].tile = -1;
    b.actors[ti].effects |= EFF_SWALLOWED;
    b.actors[ti].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    // Gen 88 (#61): Swallow deals 10..=20 HP damage leaving min 5 HP!
    if b.actors[ti].hp > 5 {
        let dmg = b.rng.randint(10, 20) as i16;
        let nhp = (b.actors[ti].hp - dmg).max(5);
        let lost = (b.actors[ti].hp - nhp) as i32;
        b.actors[ti].hp = nhp;
        if a.side == 0 { b.p_dmg += lost; } else { b.e_dmg += lost; }
    }
    if !b.actors[ti].is_undead() && b.actors[ti].morale != MORALE_IGNORE {
        b.actors[ti].morale = MORALE_BREAKING;
    }
    true
}

/// Category 4 Monster: Serpent `actives.serpent_hook` (6 AP / 20 Fat, r=1..3, unrooted caster, pull_lvl <= user_lvl & dist(nb, orig_tgt) <= 2, falling dmg + Stagger).
pub fn execute_mon_serpent_hook_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_MON_SERPENT_HOOK) == 0 || a.is_rooted() {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_SERPENT_HOOK, 6, 20);
    let (rmin, rmax) = a.slot_range(SSID_SERPENT_HOOK, 1, 3);
    let at = a.tile;
    let tt = b.actors[ti].tile;
    let d = b.map.tile_dist(at, tt);
    if d < rmin
        || d > rmax
        || (b.actors[ti].flags & FL_IMM_KB) != 0
        || b.actors[ti].is_rooted()
        || (b.actors[ti].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) != 0
        || a.ap < ap_c
        || (a.uses_fatigue() && a.fat + fat_c > a.fat_max)
    {
        return false;
    }
    let user_lvl = b.map.levels[at as usize];
    let mut pull_t: i16 = -1;
    let mut best_adj = -1i32;
    for dir in 0..6 {
        let nb = b.map.neighbors[at as usize][dir];
        if nb >= 0
            && b.occ_actor[nb as usize] < 0
            && b.map.static_blocked[nb as usize] == 0
            && b.map.levels[nb as usize] <= user_lvl
            && b.map.tile_dist(nb, tt) <= 2
        {
            let adj_s = zoc_count_at(b, nb, b.actors[ti].side);
            if adj_s > best_adj {
                best_adj = adj_s;
                pull_t = nb;
            }
        }
    }
    if pull_t < 0 {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    apply_fly_swarm_action_fatigue(b, uid);
    let orig_tgt_lvl = b.map.levels[tt as usize];
    let pull_lvl = b.map.levels[pull_t as usize];
    b.occ_actor[tt as usize] = -1;
    b.occ_actor[pull_t as usize] = ti as i16;
    b.actors[ti].tile = pull_t;
    b.actors[ti].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    validate_cover_ally_links(b, ti);
    let lvl_drop = (orig_tgt_lvl as i32 - pull_lvl as i32).abs();
    if lvl_drop >= 2 {
        let fdmg = ((lvl_drop - 1) * 10) as i16;
        apply_direct_hp_damage(b, uid, ti, fdmg);
        if b.actors[ti].alive() && b.actors[ti].uses_fatigue() {
            b.actors[ti].fat = (b.actors[ti].fat + 5).min(b.actors[ti].fat_max);
        }
    }
    if b.actors[ti].alive() {
        b.actors[ti].stagger_turns = b.actors[ti].stagger_turns.max(2);
        b.actors[ti].effects |= EFF_STAGGERED;
    }
    true
}

/// Category 4 Monster: Schrat `actives.grow_shield` (5 AP / 50 Fat; regrows 32-durability `schrat_shield`, mdef=20, rdef=20).
pub fn execute_mon_grow_shield_rs(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_MON_GROW_SHIELD) == 0 || a.has_shield() {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_GROW_SHIELD, 5, 50);
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.actors[uid].flags |= FL_HAS_SHIELD;
    b.actors[uid].sh_cond = 32;
    b.actors[uid].sh_mdef = 20;
    b.actors[uid].sh_rdef = 20;
    true
}

/// Category 4 Monster: Lindwurm `actives.tail_slam` / `tail_slam_big` / `tail_slam_split` (4 AP; 3-arc / 6-ring / 2-line;
/// 60..120 dmg / 0.35 dir / 1.5 arm fallback; mutually-exclusive 1=Daze 2T, 2=Knockback [non-split], 3=Stun 1T).
/// Supports coexisting variants via `sub` (`TAIL_SUB_AUTO = -1`, `TAIL_SUB_STD = 0`, `TAIL_SUB_BIG = 1`, `TAIL_SUB_SPLIT = 2`).
pub fn execute_mon_tail_slam_sub_rs(b: &mut FlatBattleState, uid: usize, aim_t: i16, sub: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || aim_t < 0 {
        return false;
    }
    let a = b.actors[uid];
    let own_t = a.tile;
    if own_t < 0 || (own_t as usize) >= b.map.n_tiles {
        return false;
    }
    let own_lvl = b.map.levels[own_t as usize];
    let side = a.side;

    let eval_variant = |v_sub: i16| -> Option<(u8, i16, i16, bool, bool, [usize; 6], usize, i32)> {
        let (req_bit, ts_ssid, def_fat, is_big, is_split) = match v_sub {
            TAIL_SUB_STD => (TAC_MON_TAIL_SLAM, SSID_TAIL_SLAM, 20i16, false, false),
            TAIL_SUB_BIG => (TAC_MON_TAIL_SLAM_BIG, SSID_TAIL_SLAM_BIG, 25i16, true, false),
            TAIL_SUB_SPLIT => (TAC_MON_TAIL_SLAM_SPLIT, SSID_TAIL_SLAM_SPLIT, 25i16, false, true),
            _ => return None,
        };
        if (a.tac_abil_mask & req_bit) == 0 || a.is_live_slot_root_unusable(ts_ssid) {
            return None;
        }
        let (ap_c, fat_c) = a.slot_ap_fat(ts_ssid, 4, def_fat);
        if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
            return None;
        }
        let mut tile_buf = [-1i16; 6];
        let mut nt_tiles = 0usize;
        if is_big {
            for dir in 0..6 {
                let nb = b.map.neighbors[own_t as usize][dir];
                if nb >= 0 {
                    tile_buf[nt_tiles] = nb;
                    nt_tiles += 1;
                }
            }
        } else if is_split {
            if b.map.tile_dist(own_t, aim_t) != 1 {
                return None;
            }
            let (ln, nl) = aoe_split_tiles(&b.map, own_t, aim_t);
            for k in 0..nl.min(6) {
                tile_buf[k] = ln[k];
            }
            nt_tiles = nl.min(6);
        } else {
            if b.map.tile_dist(own_t, aim_t) != 1 {
                return None;
            }
            let (arc, na) = aoe_swing_tiles(&b.map, own_t, aim_t);
            for k in 0..na.min(6) {
                tile_buf[k] = arc[k];
            }
            nt_tiles = na.min(6);
        }
        let mut tgts = [0usize; 6];
        let mut nt = 0usize;
        let mut n_foes = 0i32;
        let mut n_allies = 0i32;
        for &t in &tile_buf[..nt_tiles] {
            if t >= 0
                && (t as usize) < b.map.n_tiles
                && (b.map.levels[t as usize] - own_lvl).abs() <= 1
                && b.occ_actor[t as usize] >= 0
            {
                let u = b.occ_actor[t as usize] as usize;
                let hit_ok = if is_big {
                    (b.actors[u].effects2 & EFF2_LINDWURM_FLAG) == 0
                } else {
                    b.actors[u].side != side && (b.actors[u].effects2 & EFF2_LINDWURM_FLAG) == 0
                };
                if u != uid && b.actors[u].alive() && !b.actors[u].non_combatant() && hit_ok {
                    tgts[nt] = u;
                    nt += 1;
                    if b.actors[u].side != side {
                        n_foes += 1;
                    } else {
                        n_allies += 1;
                    }
                }
            }
        }
        if nt == 0 || (sub == TAIL_SUB_AUTO && n_foes == 0) {
            return None;
        }
        let score = n_foes * 100 - n_allies * 120 - (fat_c as i32);
        Some((ts_ssid, ap_c, fat_c, is_big, is_split, tgts, nt, score))
    };

    let chosen = if sub == TAIL_SUB_AUTO {
        let mut best: Option<(u8, i16, i16, bool, bool, [usize; 6], usize, i32)> = None;
        for v in [TAIL_SUB_STD, TAIL_SUB_BIG, TAIL_SUB_SPLIT] {
            if let Some(cand) = eval_variant(v) {
                if best.map_or(true, |b_cur| cand.7 > b_cur.7) {
                    best = Some(cand);
                }
            }
        }
        best
    } else {
        eval_variant(sub)
    };
    let Some((ts_ssid, ap_c, fat_c, _is_big, is_split, tgts, nt, _)) = chosen else {
        return false;
    };
    let saved_dmin = b.actors[uid].dmg_min;
    let saved_dmax = b.actors[uid].dmg_max;
    let use_tail_fallback = saved_dmin < 60;
    if use_tail_fallback {
        b.actors[uid].dmg_min = 60;
        b.actors[uid].dmg_max = 120;
    }
    let mut p = AttackProfile::primary_of(&b.actors[uid]);
    p.is_ranged = false;
    p.is_aoe = true;
    p.ap_cost = ap_c;
    p.fat_cost = fat_c;
    p.fat_is_final = true;
    p.dmg_mult = 1.0;
    p.dir_mult = 0.35;
    p.arm_mult = 1.5;
    if let Some((sl, dm)) = a.find_skill_slot_with_meta(ts_ssid) {
        p.hit_bonus = sl.hit_bonus as i32;
        if sl.dir_mult_pct > 0 {
            p.dir_mult = (sl.dir_mult_pct as f32) * 0.01;
        }
        if sl.arm_mult_pct > 0 {
            p.arm_mult = (sl.arm_mult_pct as f32) * 0.01;
        }
        p.dmg_meta = dm;
        p.no_hitchance = (dm & SDMG_NO_HITCHANCE) != 0;
    } else if !is_split {
        p.hit_bonus = -5;
    }
    let mut used_kb_tiles = [-1i16; 6];
    let mut n_kb_used = 0usize;
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
    for (idx, &tu) in tgts[..nt].iter().enumerate() {
        if !b.actors[uid].alive() || !b.actors[tu].alive() {
            continue;
        }
        let mut pi = p;
        if idx > 0 {
            pi.ap_cost = 0;
            pi.fat_cost = 0;
            pi.later_hit = true;
        }
        let hp_before = b.actors[tu].hp;
        let arm_before = b.actors[tu].body_arm + b.actors[tu].head_arm;
        execute_attack(b, uid, tu, &pi);
        if b.actors[tu].alive() && (b.actors[tu].hp < hp_before || b.actors[tu].body_arm + b.actors[tu].head_arm < arm_before) {
            // Gen 88 (#63): Vanilla Lindwurm Tail Slam rolls 1..=3 mutually exclusive CC!
            let cc_roll = b.rng.randint(1, 3);
            match cc_roll {
                1 => {
                    if (b.actors[tu].flags2 & FL2_IMM_DAZE) == 0 {
                        b.actors[tu].daze_turns = b.actors[tu].daze_turns.max(2);
                        b.actors[tu].effects |= EFF_DAZED;
                    }
                }
                2 => {
                    if !is_split
                        && (b.actors[tu].flags & FL_IMM_KB) == 0
                        && !b.actors[tu].is_rooted()
                        && (b.actors[tu].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                    {
                        let tt = b.actors[tu].tile;
                        let push_t = find_knockback_dest(b, b.actors[uid].tile, tt);
                        if push_t >= 0 && !used_kb_tiles[..n_kb_used].contains(&push_t) {
                            if n_kb_used < 6 {
                                used_kb_tiles[n_kb_used] = push_t;
                                n_kb_used += 1;
                            }
                            b.occ_actor[tt as usize] = -1;
                            b.occ_actor[push_t as usize] = tu as i16;
                            b.actors[tu].tile = push_t;
                            b.actors[tu].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                            validate_cover_ally_links(b, tu);
                        }
                    }
                }
                _ => {
                    if (b.actors[tu].flags & FL_IMM_STUN) == 0
                        && (b.actors[tu].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                    {
                        b.actors[tu].stun_turns = b.actors[tu].stun_turns.max(1);
                        b.actors[tu].effects |= EFF_STUNNED;
                        b.actors[tu].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                        b.actors[tu].effects2 &= !EFF2_BEARDED_BLADE;
                        validate_cover_ally_links(b, tu);
                    }
                }
            }
        }
    }
    if use_tail_fallback {
        b.actors[uid].dmg_min = saved_dmin;
        b.actors[uid].dmg_max = saved_dmax;
    }
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
    if b.death_burst_defer_depth == 0 {
        flush_pending_death_bursts(b);
    }
    true
}

/// Backward-compatible wrapper selecting the best affordable Lindwurm Tail Slam variant (`TAIL_SUB_AUTO`).
#[inline]
pub fn execute_mon_tail_slam_rs(b: &mut FlatBattleState, uid: usize, aim_t: i16) -> bool {
    execute_mon_tail_slam_sub_rs(b, uid, aim_t, TAIL_SUB_AUTO)
}

/// Pale Crusader 9 actives + `actives.rf_ancestral_summons` / `actives.sb_puri_skill` executor.
pub fn execute_crusader_skill_rs(b: &mut FlatBattleState, uid: usize, target_uid: i16, sub: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return false;
    }
    let a = b.actors[uid];
    let (req_bit, sub_ssid, def_ap, def_fat, def_rmin, def_rmax) = match sub {
        CRUS_SUB_SANCTIFY => (TAC_CRUS_SANCTIFY, SSID_CRUS_SANCTIFY, 5i16, 20i16, 1i32, 3i32),
        CRUS_SUB_HOLY_SMITE => (TAC_CRUS_HOLY_SMITE, SSID_CRUS_HOLY_SMITE, 6, 20, 1, 2),
        CRUS_SUB_INDICTMENT => (TAC_CRUS_INDICTMENT, SSID_CRUS_INDICTMENT, 4, 15, 1, 5),
        CRUS_SUB_REDEMPTION => (TAC_CRUS_REDEMPTION, SSID_CRUS_REDEMPTION, 4, 15, 1, 4),
        CRUS_SUB_BLESSING => (TAC_CRUS_BLESSING, SSID_CRUS_BLESSING, 4, 15, 0, 3),
        CRUS_SUB_INSPIRATION => (TAC_CRUS_INSPIRATION, SSID_CRUS_INSPIRATION, 4, 15, 1, 3),
        CRUS_SUB_MERCY => (TAC_CRUS_MERCY, SSID_CRUS_MERCY, 4, 15, 1, 1),
        CRUS_SUB_CLEANSE => (TAC_CRUS_CLEANSE, SSID_CRUS_CLEANSE, 3, 10, 0, 3),
        CRUS_SUB_FLAGELLATE => (TAC_CRUS_FLAGELLATE, SSID_CRUS_FLAGELLATE, 2, 5, 0, 0),
        CRUS_SUB_ANCESTRAL_SUMMONS => (TAC_ANCESTRAL_SUMMONS, SSID_ANCESTRAL_SUMMONS, 5, 10, 0, 3),
        _ => return false,
    };
    if (a.tac_abil_mask & req_bit) == 0 || a.is_live_slot_root_unusable(sub_ssid) {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(sub_ssid, def_ap, def_fat);
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    let (rmin, rmax) = a.slot_range(sub_ssid, def_rmin, def_rmax);
    let side = a.side;
    match sub {
        CRUS_SUB_FLAGELLATE => {
            if a.hp <= 25 {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c - 25).max(0);
            }
            b.actors[uid].used_skill = 1;
            b.actors[uid].hp -= 10;
            b.actors[uid].kf_turns = b.actors[uid].kf_turns.max(2);
            if !b.actors[uid].is_undead() && b.actors[uid].morale != MORALE_IGNORE {
                b.actors[uid].morale = MORALE_CONFIDENT;
            }
            true
        }
        CRUS_SUB_ANCESTRAL_SUMMONS => {
            let mut spawn_t = -1i16;
            for dir in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                    spawn_t = nb;
                    break;
                }
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[uid].tac_abil_mask &= !TAC_ANCESTRAL_SUMMONS;
            if spawn_t >= 0 && b.n_actors < MAX_ACTORS {
                let nu = b.n_actors;
                let mut sp = FlatActor::default();
                sp.uid = nu as u16;
                sp.side = side;
                sp.orig_side = side;
                sp.faction = a.faction;
                sp.tile = spawn_t;
                sp.flags = FL_ALIVE | FL_SUMMON | FL_UNDEAD;
                sp.effects2 |= EFF2_NON_PLAYER_CTRL;
                sp.morale = MORALE_IGNORE;
                sp.brav = 90;
                sp.hp = 65;
                sp.hp_max = 65;
                sp.body_arm = 90;
                sp.body_arm_max = 90;
                sp.head_arm = 80;
                sp.head_arm_max = 80;
                sp.fat = 0;
                sp.fat_max = 100;
                sp.base_stamina = 100;
                sp.fat_rec = 15;
                sp.ap = 9;
                sp.ap_max = 9;
                sp.init = 85;
                sp.base_init = 85;
                sp.r1_init_base = 85;
                sp.msk = 70;
                sp.r1_msk_unbaked = 70.0;
                sp.mdef = 15;
                sp.base_mdef = 15;
                sp.r1_mdef_unbaked = 15.0;
                sp.rdef = 10;
                sp.base_rdef = 10;
                sp.r1_rdef_unbaked = 10.0;
                sp.dmg_min = 35;
                sp.dmg_max = 50;
                sp.arm_mult = 1.0;
                sp.dir_mult = 0.30;
                sp.reach = 6;
                sp.base_reach = 2;
                sp.vision = 7;
                sp.pri_ap = 4;
                sp.pri_fat = 0;
                sp.pri_min_r = 1;
                sp.pri_max_r = 1;
                sp.ideal_range = 1;
                sp.skills = SK_PRIMARY_MELEE;
                sp.hydrate_default_skill_slots();
                b.actors[nu] = sp;
                b.occ_actor[spawn_t as usize] = nu as i16;
                b.n_actors += 1;
                b.push_tq(nu as u16);
            } else {
                for i in 0..b.n_actors {
                    if b.actors[i].alive() && b.actors[i].side == side && b.map.tile_dist(a.tile, b.actors[i].tile) <= 3 {
                        b.actors[i].effects |= EFF_CRUS_WARD;
                        b.actors[i].crus_turns = b.actors[i].crus_turns.max(2);
                    }
                }
            }
            true
        }
        CRUS_SUB_SANCTIFY => {
            if target_uid < 0 || (target_uid as usize) >= b.n_actors {
                return false;
            }
            let tu = target_uid as usize;
            if !b.actors[tu].alive() || b.actors[tu].side == side {
                return false;
            }
            let ct = b.actors[tu].tile;
            let d = b.map.tile_dist(a.tile, ct);
            if !(rmin..=rmax).contains(&d) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            for i in 0..b.n_actors {
                if !b.actors[i].alive() || b.actors[i].side == side || b.actors[i].tile < 0 {
                    continue;
                }
                if b.map.tile_dist(ct, b.actors[i].tile) <= 1 {
                    let raw = b.rng.randint(30, 45);
                    let hp_d = if b.actors[i].is_undead() { raw } else { (raw * 2) / 3 };
                    b.actors[i].hp -= hp_d as i16;
                    if side == 0 { b.p_dmg += hp_d; } else { b.e_dmg += hp_d; }
                    if b.actors[i].hp <= 0 {
                        on_actor_killed(b, Some(uid), i, false);
                    }
                }
            }
            true
        }
        CRUS_SUB_HOLY_SMITE | CRUS_SUB_MERCY => {
            if target_uid < 0 || (target_uid as usize) >= b.n_actors {
                return false;
            }
            let tu = target_uid as usize;
            if !b.actors[tu].alive() || b.actors[tu].side == side {
                return false;
            }
            let d = b.map.tile_dist(a.tile, b.actors[tu].tile);
            if !(rmin..=rmax).contains(&d) {
                return false;
            }
            let mut p = AttackProfile::primary_of(&a);
            p.ap_cost = ap_c;
            p.fat_cost = fat_c;
            p.fat_is_final = true;
            p.max_r = rmax.max(1);
            p.dmg_mult = if sub == CRUS_SUB_MERCY && b.actors[tu].hp_pct() < 0.50 { 1.50 } else { 1.25 };
            let hp0 = b.actors[tu].hp;
            let hit = execute_attack(b, uid, tu, &p);
            if hit && sub == CRUS_SUB_HOLY_SMITE && b.actors[tu].alive() && b.actors[tu].hp < hp0 {
                if (b.actors[tu].flags2 & FL2_IMM_DAZE) == 0 {
                    b.actors[tu].daze_turns = b.actors[tu].daze_turns.max(1);
                    b.actors[tu].effects |= EFF_DAZED;
                }
            }
            true
        }
        CRUS_SUB_INDICTMENT => {
            if target_uid < 0 || (target_uid as usize) >= b.n_actors {
                return false;
            }
            let tu = target_uid as usize;
            if !b.actors[tu].alive() || b.actors[tu].side == side || (b.actors[tu].effects & EFF_CRUS_INDICTED) != 0 {
                return false;
            }
            let d = b.map.tile_dist(a.tile, b.actors[tu].tile);
            if !(rmin..=rmax).contains(&d) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[tu].effects |= EFF_CRUS_INDICTED;
            b.actors[tu].crus_turns = b.actors[tu].crus_turns.max(2);
            true
        }
        CRUS_SUB_REDEMPTION | CRUS_SUB_BLESSING | CRUS_SUB_INSPIRATION | CRUS_SUB_CLEANSE => {
            let au = if target_uid >= 0 { target_uid as usize } else { uid };
            if au >= b.n_actors || !b.actors[au].alive() || b.actors[au].side != side {
                return false;
            }
            let d = b.map.tile_dist(a.tile, b.actors[au].tile);
            if d > rmax || (d < rmin && au != uid) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            match sub {
                CRUS_SUB_REDEMPTION => {
                    b.actors[au].hp = (b.actors[au].hp + 35).min(b.actors[au].hp_max);
                    b.actors[au].effects |= EFF_CRUS_WARD;
                    b.actors[au].crus_turns = b.actors[au].crus_turns.max(2);
                }
                CRUS_SUB_BLESSING => {
                    b.actors[au].effects |= EFF_CRUS_WARD;
                    b.actors[au].crus_turns = b.actors[au].crus_turns.max(2);
                    if !b.actors[au].is_undead() && b.actors[au].morale != MORALE_IGNORE {
                        b.actors[au].morale = (b.actors[au].morale + 1).min(MORALE_CONFIDENT);
                    }
                }
                CRUS_SUB_INSPIRATION => {
                    let max_ap = b.actors[au].dynamic_ap_max();
                    b.actors[au].ap = (b.actors[au].ap + 2).min(max_ap);
                    if b.actors[au].uses_fatigue() {
                        b.actors[au].fat = (b.actors[au].fat - 15).max(0);
                    }
                }
                _ => {
                    b.actors[au].effects &= !(EFF_STUNNED | EFF_DAZED | EFF_POISONED | EFF_UNDEAD_POISON | EFF_CURSED | EFF_CHARMED | EFF_NET | EFF_ROOTED | EFF_WEB | EFF_CRUS_INDICTED);
                    b.actors[au].effects2 &= !(EFF2_SPIDER_POISON | EFF2_PALE_CORPSE_POISON);
                    clear_angler_net_6ap(&mut b.actors[au]);
                    b.actors[au].stun_turns = 0;
                    b.actors[au].daze_turns = 0;
                    b.actors[au].poison_turns = 0;
                    b.actors[au].spider_poison_turns = 0;
                    b.actors[au].spider_poison_stacks = 0;
                    b.actors[au].spider_poison_unticked = 0;
                    b.actors[au].undead_poison_turns = 0;
                    b.actors[au].corpse_poison_turns = 0;
                    b.actors[au].bleed_stacks = 0;
                    b.actors[au].bleed_turns = 0;
                    b.actors[au].curse_turns = 0;
                    b.actors[au].weaken_turns = 0;
                    b.actors[au].weaken_penalty = 0;
                }
            }
            true
        }
        _ => false,
    }
}

/// Execute one step of an actor under `regime` (`0=default`, `1=cover_screen`, `2=aggressive_hvt`, `3=counter_control`).
/// Returns `0=END`, `1=ACTED_CONTINUE`, `2=WAIT`.
pub fn step_actor_regime(b: &mut FlatBattleState, uid: usize, regime: u8) -> u8 {
    let regime = if regime == REGIME_ENEMY_BC || regime == REGIME_ENEMY_AGGRO_PURE {
        REGIME_ENEMY_AGGRO
    } else {
        regime
    };
    let a = b.actors[uid];
    if !a.alive() {
        return 0;
    }
    let has_0ap_ps = (a.passing_step_ready != 0
        && (a.skills & SK_PASSING_STEP) != 0
        && !a.is_rooted()
        && !a.has_shield())
        || ((a.tac_abil_mask & TAC_RF_GAIN_GROUND) != 0 && a.n_gain_ground_tiles > 0 && !a.is_rooted());
    if a.ap < 2 && !has_0ap_ps {
        return if a.can_second_wind_wait() { 2 } else { 0 };
    }
    let side = a.side;
    let my_zoc = zoc_count_at(b, a.tile, side);

    // 1. Break free from Net / Root / Web (exact `SSID_BREAK_FREE` costs; defer when ranged can shoot or adjacent 1-hit kill!)
    if a.is_rooted() {
        let def_bf_ap = if (a.effects2 & EFF2_ANGLER_NET_6AP) != 0 { 6 } else { 4 };
        let (bf_ap, bf_fat) = a.slot_ap_fat(SSID_BREAK_FREE, def_bf_ap, 15);
        if a.ap >= bf_ap && (!a.uses_fatigue() || a.fat + bf_fat <= a.fat_max) {
            let mut defer = my_zoc == 0 && a.is_ranged() && has_usable_ammo(&a);
            if !defer && !a.is_ranged() && a.disarm_turns == 0 {
                let pri_ap = (a.pri_ap as i16).max(3);
                if a.ap >= pri_ap && a.ap < bf_ap + pri_ap {
                    for d in 0..6 {
                        let nb = b.map.neighbors[a.tile as usize][d];
                        if nb >= 0 && b.occ_actor[nb as usize] >= 0
                            && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                        {
                            let eu = b.occ_actor[nb as usize] as usize;
                            let e = &b.actors[eu];
                            if e.alive() && !e.non_combatant() && e.side != side && e.hp <= a.dmg_min {
                                defer = true;
                                break;
                            }
                        }
                    }
                }
            }
            if !defer && execute_break_free_rs(b, uid) {
                return 1;
            }
        }
    }

    // 2. Collect visible enemies
    let mut foes = [0usize; MAX_ACTORS];
    let mut nf = 0usize;
    let mut n_active_foes = 0usize;
    let mut n_ranged_foes = 0usize;
    let mut has_necro = false;
    let mut has_engaged_heavy_armor_foe = false;
    let mut min_ed = 99i32;
    let mut min_active_ed = 99i32;
    for i in 0..b.n_actors {
        let e = &b.actors[i];
        if e.alive() && !e.non_combatant() && !e.is_immobile_mortar() && e.side != side && e.tile >= 0 {
            foes[nf] = i;
            nf += 1;
            let d = b.map.tile_dist(a.tile, e.tile);
            if d < min_ed {
                min_ed = d;
            }
            if e.morale != MORALE_FLEEING {
                n_active_foes += 1;
                if d < min_active_ed {
                    min_active_ed = d;
                }
                if e.is_ranged() {
                    n_ranged_foes += 1;
                } else if (e.body_arm + e.head_arm) >= 220 && zoc_count_at(b, e.tile, e.side) >= 1 {
                    has_engaged_heavy_armor_foe = true;
                }
            }
            if (e.skills & SK_RAISE_UNDEAD) != 0 {
                has_necro = true;
            }
        }
    }
    if nf == 0 {
        return 0;
    }
    if n_active_foes > 0 {
        min_ed = min_active_ed;
    }

    // 2b. Out-of-ammo ranged units switch to 1H melee sidearm (never hijack unloaded reloadable crossbows/handgonnes!)
    if a.is_ranged() && is_ranged_ammo_depleted(&a) {
        let qh_free = (a.perks & PERK_QUICK_HANDS) != 0 && a.quick_hands_spent == 0;
        let swap_ap: i16 = if qh_free { 0 } else { 4 };
        if a.ap >= swap_ap {
            let act = &mut b.actors[uid];
            act.ap -= swap_ap;
            if qh_free { act.quick_hands_spent = 1; }
            act.effects2 |= EFF2_STEADY_BRACE_BROKEN;
            act.effects2 &= !EFF2_BEARDED_BLADE;
            act.whirling_death_stacks = 0;
            act.flags &= !(FL_IS_RANGED | FL_IS_BOW | FL_IS_XBOW | FL_IS_THROW | FL_IS_LOADED);
            act.skills &= !SK_PRIMARY_RANGED;
            act.skills |= SK_PRIMARY_MELEE;
            act.pri_ap = 4;
            act.pri_fat = 8;
            act.pri_min_r = 1;
            act.pri_max_r = 1;
            act.pri_hit_b = 0;
            act.pri_dist_pen = 0;
            act.ideal_range = 1;
            act.dmg_min = 25;
            act.dmg_max = 40;
            act.arm_mult = 0.70;
            act.dir_mult = 0.25;
            return 1;
        }
    }

    // 3. Reload crossbow / handgonne / mortar when unloaded & safe (uses SkillSlot live AP/Fat)
    if (((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0)
        && (a.flags & FL_IS_LOADED) == 0
        && (a.skills & SK_RELOAD) != 0
        && a.ammo > 0)
        && my_zoc == 0
    {
        let is_fa = (a.flags2 & FL2_HAS_FIREARM) != 0;
        let (rl_ap, rl_fat) = a.slot_ap_fat(
            if is_fa { SSID_RELOAD_HANDGONNE } else { SSID_RELOAD },
            if is_fa { 6 } else { 4 },
            if is_fa { 15 } else if a.side == 1 { 15 } else { 20 },
        );
        if a.ap >= rl_ap && (!a.uses_fatigue() || a.fat + rl_fat <= a.fat_max) {
            b.actors[uid].ap -= rl_ap;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + rl_fat).min(b.actors[uid].fat_max);
            }
            if b.actors[uid].ammo > 0 {
                b.actors[uid].ammo -= 1;
            }
            b.actors[uid].flags |= FL_IS_LOADED;
            b.actors[uid].used_skill = 1;
            return 1;
        }
    }
    // Exact vanilla `load_mortar_skill.nut`: Engineer reloads an ADJACENT allied unloaded Mortar (`SK_FIRE_MORTAR`), NOT self!
    if (a.skills & SK_LOAD_MORTAR) != 0 && my_zoc == 0 && a.ap >= 4 {
        let mut mortar_uid: Option<usize> = None;
        for i in 0..b.n_actors {
            if i == uid { continue; }
            let al = &b.actors[i];
            if al.alive()
                && al.side == side
                && (al.skills & SK_FIRE_MORTAR) != 0
                && al.mortar_loaded == 0
                && b.map.tile_dist(a.tile, al.tile) == 1
            {
                mortar_uid = Some(i);
                break;
            }
        }
        if let Some(mu) = mortar_uid {
            b.actors[uid].ap -= 4;
            b.actors[uid].used_skill = 1;
            b.actors[mu].mortar_loaded = 1;
            return 1;
        }
    }

    // 4. Legal Reforged Recover at high fatigue (`>= 80%` default vs `>= 62%` non-default regimes, aligned with Python Gen75 vs R1/R3!)
    let rec_thr = if regime == REGIME_DEFAULT { 0.80 } else { 0.62 };
    if can_use_recover(&a) && (a.fat as f32) >= (a.fat_max as f32) * rec_thr && !a.is_chief() {
        if execute_recover(&mut b.actors[uid]) {
            return 0;
        }
    }

    // 4b. Bannerman / Enemy Officer `actives.rally_the_troops` (slot AP/Fat, default 5 AP / 25 Fat, range 4):
    // First step 1-2 hexes closer (within `ap - ral_ap`) to fleeing/breaking/wavering allies when that brings
    // out-of-range allies into 4-hex radius or reduces BB's `-10 * dist` Resolve falloff; then blow Rally!
    let (ral_ap, ral_fat) = a.slot_ap_fat(SSID_RALLY, 5, 25);
    let (_, ral_rng) = a.slot_range(SSID_RALLY, 0, 4);
    if (a.skills & SK_RALLY) != 0 && a.ap >= ral_ap && (!a.uses_fatigue() || a.fat + ral_fat <= a.fat_max) {
        if let Some((rt, mv_ap, mv_fat, mv_steps)) = best_pre_rally_step_tile(b, uid, ral_ap, ral_fat, ral_rng) {
            if move_actor(b, uid, rt, mv_ap, mv_fat, mv_steps) {
                return 1;
            }
        }
        let mut n_break = 0i32;
        let mut n_waver = 0i32;
        for i in 0..b.n_actors {
            let al = &b.actors[i];
            if al.alive() && al.side == side && !al.is_undead() && al.morale != MORALE_IGNORE && b.map.tile_dist(a.tile, al.tile) <= ral_rng {
                if al.morale <= MORALE_BREAKING { n_break += 1; }
                else if al.morale == MORALE_WAVERING { n_waver += 1; }
            }
        }
        if n_break >= 1 || n_waver >= 2 {
            b.actors[uid].ap -= ral_ap;
            if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + ral_fat).min(b.actors[uid].fat_max); }
            b.actors[uid].used_skill = 1;
            let rally_bonus = (b.actor_effective_bravery(uid) * 0.40).round() as i32;
            for i in 0..b.n_actors {
                if i == uid { continue; }
                if b.actors[i].alive() && b.actors[i].side == side && !b.actors[i].is_undead()
                    && b.actors[i].morale != MORALE_IGNORE && b.actors[i].morale < MORALE_STEADY
                    && b.map.tile_dist(a.tile, b.actors[i].tile) <= ral_rng
                {
                    let d = b.map.tile_dist(a.tile, b.actors[i].tile);
                    let ban_b = banner_resolve_aura_bonus(b, i);
                    let chance = (b.actor_effective_bravery(i).round() as i32 + ban_b + rally_bonus - d * 10).clamp(5, 95);
                    if b.rng.randint(1, 100) <= chance {
                        b.actors[i].morale = (b.actors[i].morale + 1).min(MORALE_STEADY);
                    }
                }
            }
            return 1;
        }
    }

    // 4c. Gen 85: Enemy Ghost `actives.horrific_scream` (6 AP, 0 Fat, range 1..4) & Ancient Priest `horror`/`miasma`
    if ((a.flags2 & FL2_HAS_HORRIFIC_SCREAM) != 0 || a.has_skill_slot(SSID_HORRIFIC_SCREAM))
        && (a.flags2 & FL2_PALE_GHOST) == 0
    {
        let (sc_ap, sc_fat) = a.slot_ap_fat(SSID_HORRIFIC_SCREAM, 6, 0);
        let (sc_rmin, sc_rmax) = a.slot_range(SSID_HORRIFIC_SCREAM, 1, 4);
        if a.ap >= sc_ap && (!a.uses_fatigue() || a.fat + sc_fat <= a.fat_max) {
            let mut best_ti: Option<usize> = None;
            let mut best_sc = -1e9f32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                if fe.is_undead() || fe.morale == MORALE_IGNORE || fe.morale == MORALE_FLEEING { continue; }
                let d = b.map.tile_dist(a.tile, fe.tile);
                if d < sc_rmin || d > sc_rmax { continue; }
                let sc = (60.0 - b.actor_effective_bravery(fi)) + (4 - fe.morale as i32) as f32 * 12.0 - d as f32 * 2.0;
                if sc > best_sc { best_sc = sc; best_ti = Some(fi); }
            }
            if let Some(ti) = best_ti {
                b.actors[uid].ap -= sc_ap;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + sc_fat).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                check_morale_dir(b, ti, -1, -10);
                if b.actors[ti].alive() && (b.map.tile_dist(a.tile, b.actors[ti].tile) <= 1 || (a.effects & EFF_CHAMPION) != 0) {
                    check_morale_dir(b, ti, -1, -10);
                }
                return 1;
            }
        }
    }
    if a.has_skill_slot(SSID_HORROR) {
        let (hr_ap, hr_fat) = a.slot_ap_fat(SSID_HORROR, 6, 0);
        let (_, hr_rmax) = a.slot_range(SSID_HORROR, 1, 8);
        if a.ap >= hr_ap && (!a.uses_fatigue() || a.fat + hr_fat <= a.fat_max) {
            let mut best_center: i16 = -1;
            let mut best_cnt = 0i32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                if fe.is_undead() || fe.morale == MORALE_IGNORE || fe.morale == MORALE_FLEEING { continue; }
                if b.map.tile_dist(a.tile, fe.tile) > hr_rmax { continue; }
                let mut cnt = 0i32;
                for &fj in &foes[..nf] {
                    let f2 = &b.actors[fj];
                    if !f2.is_undead() && f2.morale != MORALE_IGNORE && f2.morale != MORALE_FLEEING
                        && b.map.tile_dist(fe.tile, f2.tile) <= 1
                    {
                        cnt += 1;
                    }
                }
                if cnt > best_cnt { best_cnt = cnt; best_center = fe.tile; }
            }
            if best_center >= 0 && best_cnt >= 1 {
                b.actors[uid].ap -= hr_ap;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + hr_fat).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                for &fi in &foes[..nf] {
                    if b.actors[fi].alive() && b.map.tile_dist(best_center, b.actors[fi].tile) <= 1 {
                        check_morale_dir(b, fi, -1, -10);
                    }
                }
                return 1;
            }
        }
    }
    if a.has_skill_slot(SSID_MIASMA) {
        let (mi_ap, mi_fat) = a.slot_ap_fat(SSID_MIASMA, 6, 0);
        let (_, mi_rmax) = a.slot_range(SSID_MIASMA, 1, 8);
        if a.ap >= mi_ap && (!a.uses_fatigue() || a.fat + mi_fat <= a.fat_max) {
            let mut best_center: i16 = -1;
            let mut best_cnt = 0i32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                if fe.is_undead() || b.map.tile_dist(a.tile, fe.tile) > mi_rmax { continue; }
                let mut cnt = 0i32;
                for &fj in &foes[..nf] {
                    if !b.actors[fj].is_undead() && b.map.tile_dist(fe.tile, b.actors[fj].tile) <= 1 {
                        cnt += 1;
                    }
                }
                if cnt > best_cnt { best_cnt = cnt; best_center = fe.tile; }
            }
            if best_center >= 0 && best_cnt >= 2 {
                b.actors[uid].ap -= mi_ap;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + mi_fat).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                for &fi in &foes[..nf] {
                    if b.actors[fi].alive() && !b.actors[fi].is_undead() && b.map.tile_dist(best_center, b.actors[fi].tile) <= 1 {
                        let dmg = b.rng.randint(8, 14) as i16;
                        apply_direct_hp_damage(b, uid, fi, dmg);
                    }
                }
                return 1;
            }
        }
    }

    // 5. Special beast / Pale Mentor / Reforged tactical skills (symmetric for both sides!)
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

    // 5-unhold. Authentic Unhold `actives.fling_back`: bypasses Shieldwall, flings frontline blocker into backline
    // & steps straight into the vacated tile ignoring ZoC!
    if (a.skills & SK_FLING_BACK) != 0 && my_zoc >= 1 && !a.is_rooted() && a.ap >= 4
        && (!a.uses_fatigue() || a.fat + a.active_skill_fat_cost(20) <= a.fat_max)
    {
        let mut best_ft: Option<usize> = None;
        let mut best_fsc = 35.0f32;
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) != 1 {
                continue;
            }
            if (e.flags & FL_IMM_KB) != 0 || e.is_rooted() || (e.effects & EFF_INDOMITABLE) != 0 {
                continue;
            }
            let dest = find_fling_dest(b, a.tile, e.tile);
            if dest < 0 {
                continue;
            }
            let has_stance = (e.effects & (EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE)) != 0;
            let drop_lvl = (b.map.levels[e.tile as usize] - b.map.levels[dest as usize]).max(0);
            // Check whether stepping into `e.tile` puts the Unhold adjacent to a backline ranged/caster/wounded unit
            let mut opens_backline = false;
            for dir in 0..6 {
                let nb = b.map.neighbors[e.tile as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    let oa = &b.actors[ou];
                    if oa.alive() && oa.side != side && (oa.is_ranged() || oa.is_chief() || (oa.flags & FL_HVT_CASTER) != 0 || oa.hp_pct() < 0.55) {
                        opens_backline = true;
                        break;
                    }
                }
            }
            let sc = if has_stance { 85.0 } else { 0.0 }
                + if e.has_shield() { 38.0 } else { 0.0 }
                + if my_zoc >= 2 { 32.0 } else { 0.0 }
                + if opens_backline { 48.0 } else { 0.0 }
                + (drop_lvl as f32) * 28.0;
            if sc > best_fsc {
                best_fsc = sc;
                best_ft = Some(fi);
            }
        }
        if let Some(ti) = best_ft {
            if execute_fling_back(b, uid, ti) {
                return 1;
            }
        }
    }

    // 5a. Pale Mentor: Unleash Lich Guard (4 AP, once per battle when enemies approaching)
    if a.is_chief() && (a.skills & SK_UNLEASH_LICH) != 0 && b.lich_deployed == 0 && b.n_actors < MAX_ACTORS && a.ap >= 4 && (b.round <= 2 || min_ed <= 11) {
        let mut best_lt: i16 = -1;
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
                    best_lt = nb;
                }
            }
        }
        if best_lt >= 0 {
            b.lich_deployed = 1;
            b.actors[uid].ap -= 4;
            b.actors[uid].used_skill = 1;
            b.actors[uid].skills &= !SK_UNLEASH_LICH;
            let nu = b.n_actors;
            let mut l = FlatActor::default();
            l.uid = nu as u16;
            l.side = side;
            l.orig_side = side;
            l.tile = best_lt;
            l.flags = FL_ALIVE | FL_UNDEAD | FL_LICH | FL_HAS_SHIELD;
            l.effects = EFF_UNYIELDING;
            l.perks = PERK_BATTLE_FORGED | PERK_SHIELD_MASTERY | PERK_UNDERDOG;
            l.morale = MORALE_IGNORE;
            l.hp_max = 175;
            l.hp = 175;
            l.body_arm_max = 260;
            l.body_arm = 260;
            l.head_arm_max = 240;
            l.head_arm = 240;
            l.msk = 80;
            l.r1_msk_unbaked = 80.0;
            l.mdef = 22;
            l.r1_mdef_unbaked = 37.0;
            l.rdef = 18;
            l.r1_rdef_unbaked = 33.0;
            l.sh_cond = 60;
            l.sh_mdef = 20;
            l.sh_rdef = 20;
            l.r1_sh_mdef = 20;
            l.r1_sh_rdef = 20;
            l.dmg_min = 45;
            l.dmg_max = 65;
            l.arm_mult = 1.15;
            l.dir_mult = 0.35;
            l.pri_ap = 4;
            l.pri_fat = 10;
            l.skills = SK_PRIMARY_MELEE | SK_SHIELDWALL;
            b.actors[nu] = l;
            b.occ_actor[best_lt as usize] = nu as i16;
            b.push_tq(nu as u16);
            b.n_actors += 1;
            return 1;
        }
    }

    if a.is_pale_ghost() {
        if let Some(action) = ghost_policy_action(b, uid, &foes[..nf]) {
            if execute_ghost_skill(b, uid, action.kind, action.target_uid as usize) {
                return 1;
            }
        }
    }

    // 5b. Pale Mentor: use the equipped staff profile and prioritize finishing or splashing enemies.
    if can_cast_weaken(&a, b.round) {
        let target = foes[..nf].iter().copied()
            .map(|fi| (fi, weaken_target_score(b, uid, fi)))
            .filter(|&(_, score)| score > 0.0)
            .max_by(|x, y| x.1.total_cmp(&y.1).then(y.0.cmp(&x.0)));
        if target.is_some_and(|(ti, _)| execute_weaken(b, uid, ti)) {
            return 1;
        }
    }

    // 5c. Pale Corpse Explosion (exact `bgp_corpse_explosion_skill.nut` via `slot_ap_fat` & `execute_corpse_explosion_skill`)
    let (ce_ap_s, ce_fat_s) = a.slot_ap_fat(SSID_CORPSE_EXPLOSION, 4, 12);
    let (ce_rmin_s, ce_rmax_s) = a.slot_range(SSID_CORPSE_EXPLOSION, 1, 6);
    if (a.skills & SK_CORPSE_EXP) != 0 && a.ap >= ce_ap_s && (!a.uses_fatigue() || a.fat + ce_fat_s <= a.fat_max) {
        let w_s = if a.will > 0 { a.will as f32 } else { (a.brav as f32 - 20.0).max(0.0) };
        let mut best_ct: i16 = -1;
        let mut best_val = 0.0f32;
        for t in 0..b.map.n_tiles {
            let td = b.map.tile_dist(a.tile, t as i16);
            if (b.corpse_tile[t] & CORPSE_PRESENT) != 0 && td >= ce_rmin_s && td <= ce_rmax_s {
                let c_hp = b.corpse_max_hp[t].max(1) as f32;
                let c_arm = b.corpse_armor[t].max(0) as f32;
                let est_blunt = c_hp * (0.20 + w_s * 0.0025);
                let est_cut = c_arm * 0.25;
                let mut eh = 0i32;
                let mut val = 0.0f32;
                for i in 0..b.n_actors {
                    if b.actors[i].alive() && !b.actors[i].non_combatant() && b.actors[i].side != side
                        && b.map.tile_dist(t as i16, b.actors[i].tile) <= 1
                    {
                        eh += 1;
                        let est_d = est_blunt + est_cut;
                        val += est_d + if est_d >= (b.actors[i].hp as f32 + b.actors[i].body_arm as f32 * 0.5) { 45.0 } else { 0.0 };
                    }
                }
                if (eh >= 2 || (eh == 1 && val >= 70.0)) && val > best_val {
                    best_val = val;
                    best_ct = t as i16;
                }
            }
        }
        if best_ct >= 0 && execute_corpse_explosion_skill(b, uid, best_ct) {
            return 1;
        }
    }

    // 5d. Raise Undead: distinguish local `SK_BGP_RAISE` (2/11/99 or 3/14/99, 45% HP and remaining armor) vs vanilla `SK_RAISE_UNDEAD` (5/20/9)
    if ((a.skills & SK_BGP_RAISE) != 0 || (a.skills & SK_RAISE_UNDEAD) != 0) && b.n_actors < MAX_ACTORS {
        let is_bgp = (a.skills & SK_BGP_RAISE) != 0;
        let (r_ap, r_fat, r_rng) = if is_bgp {
            (a.raise_ap as i16, a.active_skill_fat_cost(a.raise_fat as i16), a.raise_range as i32)
        } else {
            (5i16, a.active_skill_fat_cost(20), 9i32)
        };
        if a.ap >= r_ap && (!a.uses_fatigue() || a.fat + r_fat <= a.fat_max) {
            let mut best_rt: i16 = -1;
            let mut best_rv = -1i32;
            for t in 0..b.map.n_tiles {
                if (b.corpse_tile[t] & CORPSE_PRESENT) != 0 && (b.corpse_tile[t] & CORPSE_GUARD) == 0 && b.occ_actor[t] < 0 && b.map.tile_dist(a.tile, t as i16) <= r_rng {
                    let shot_b = if (b.corpse_tile[t] & 4) != 0 { 120 } else { 0 };
                    let q = (b.corpse_max_hp[t] as i32) + (b.corpse_armor[t] as i32) / 2 + shot_b;
                    if q > best_rv {
                        best_rv = q;
                        best_rt = t as i16;
                    }
                }
            }
            if best_rt >= 0 && execute_raise_undead_skill(b, uid, best_rt, is_bgp) {
                return 1;
            }
        }
    }

    // 5e. Pale Chief adjacent summon (strictly MaxRange == 1 per pale_summon_undead.nut!)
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

    // 5f. Pale Mentor: Flesh Reforge (uses exact per-actor reforge_ap/reforge_fat/reforge_range: 4/15/5 base or 3/11/5 mastered!
    // REQUIRES corpse on/adjacent to target! 1st graft = Bone Armor & Thorns, 2nd graft = Tendon; NEVER heals HP or repairs regular armor!)
    let rf_ap = (a.reforge_ap as i16).clamp(1, 9);
    let rf_fat = a.active_skill_fat_cost((a.reforge_fat as i16).max(0));
    let rf_rng = (a.reforge_range as i32).max(1);
    if (a.skills & SK_FLESH_REFORGE) != 0 && a.ap >= rf_ap && (!a.uses_fatigue() || a.fat + rf_fat <= a.fat_max) {
        let mut best_ht: Option<usize> = None;
        let mut best_sc = -1.0f32;
        for i in 0..b.n_actors {
            let al = &b.actors[i];
            if !al.alive() || al.side != side || !al.is_undead() || al.is_summon() { continue; }
            if b.map.tile_dist(a.tile, al.tile) > rf_rng { continue; }
            let has_bone = (al.effects & EFF_GRAFT_BONE) != 0;
            let has_tendon = (al.effects & EFF_GRAFT_TENDON) != 0;
            if has_bone && has_tendon { continue; }
            if find_adj_or_self_corpse(b, al.tile) < 0 { continue; }
            let sc = (if al.is_lich() { 60.0 } else { 30.0 })
                + (if !has_bone { 40.0 } else { 20.0 })
                + (1.0 - al.hp_pct()) * 35.0;
            if sc > best_sc {
                best_sc = sc;
                best_ht = Some(i);
            }
        }
        if let Some(ti) = best_ht {
            if execute_flesh_reforge(b, uid, ti) {
                return 1;
            }
        }
    }

    // 5g. Pale Mentor: Curse of Ages (Gen 88 #18: 6/24 [5/18], r=1..7 [8], 7-hex AoE, refreshable, 3/4 turns)
    let (cu_ap_s, cu_fat_s) = a.slot_ap_fat(SSID_CURSE_AGES, 6, 24);
    let (cu_rmin_s, cu_rmax_s) = a.slot_range(SSID_CURSE_AGES, 1, 7);
    if (a.skills & SK_CURSE_AGES) != 0 && a.ap >= cu_ap_s && (!a.uses_fatigue() || a.fat + cu_fat_s <= a.fat_max) {
        let mut best_cu: Option<usize> = None;
        let mut best_cs = 24.0f32;
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if d >= cu_rmin_s && d <= cu_rmax_s {
                let mut cl_sc = 0.0f32;
                for &fj in &foes[..nf] {
                    let ej = &b.actors[fj];
                    if b.map.tile_dist(e.tile, ej.tile) <= 1 {
                        let fresh_m = if ej.curse_turns == 0 { 1.0 } else if ej.curse_turns <= 1 { 0.45 } else { 0.10 };
                        cl_sc += (enemy_threat_score(ej) + 12.0) * fresh_m;
                    }
                }
                if cl_sc > best_cs {
                    best_cs = cl_sc;
                    best_cu = Some(fi);
                }
            }
        }
        if let Some(ti) = best_cu {
            if execute_curse_of_ages_rs(b, uid, ti) {
                return 1;
            }
        }
    }

    // 5h. Pale Mentor: Necro Infusion (Gen 88 #19: 4/12 [3/9], r=1..8, heal+fat restore, refreshable) vs Possess Undead
    let (inf_ap_s, inf_fat_s) = a.slot_ap_fat(SSID_NECRO_INFUSION, 4, 12);
    let (inf_rmin_s, inf_rmax_s) = a.slot_range(SSID_NECRO_INFUSION, 1, 8);
    let can_inf_now = (a.skills & SK_INFUSE) != 0 && a.ap >= inf_ap_s && (!a.uses_fatigue() || a.fat + inf_fat_s <= a.fat_max);
    let pos_ap_s = (a.possess_ap as i16).clamp(1, 9);
    let pos_fat_s = a.active_skill_fat_cost((a.possess_fat as i16).max(0));
    let pos_rng_s = (a.possess_range as i32).max(1);
    let can_pos_now = (a.skills & SK_POSSESS) != 0 && a.ap >= pos_ap_s && (!a.uses_fatigue() || a.fat + pos_fat_s <= a.fat_max);
    if can_inf_now || can_pos_now {
        let mut best_inf: Option<usize> = None;
        let mut best_inf_sc = 0.0f32;
        let mut best_pos: Option<usize> = None;
        let mut best_pos_sc = 0.0f32;
        for i in 0..b.n_actors {
            let al = &b.actors[i];
            if !al.alive() || al.side != side || !al.is_undead() || al.is_stunned() || i == uid { continue; }
            let d_al = b.map.tile_dist(a.tile, al.tile);
            let mut al_ed = 99;
            for &fi in &foes[..nf] {
                al_ed = al_ed.min(b.map.tile_dist(al.tile, b.actors[fi].tile));
            }
            if al_ed > 5 { continue; }
            let base_dps = 0.5 * ((al.dmg_min + al.dmg_max) as f32);
            let inf_fresh = al.infusion_turns == 0 && (al.effects & EFF_INFUSED) == 0;
            let inf_need_heal = al.hp < al.hp_max && (al.hp_pct() < 0.75 || al.infusion_turns <= 1);
            if can_inf_now && d_al >= inf_rmin_s && d_al <= inf_rmax_s && (inf_fresh || inf_need_heal) && !al.is_summon() {
                let swing_bonus = if inf_fresh && al.is_turn_done == 0 && ((al.ap_max + 4) / al.pri_ap.max(4) as i16 > al.ap_max / al.pri_ap.max(4) as i16 || al_ed >= 2) { 35.0 } else { 0.0 };
                let heal_bonus = if al.hp < al.hp_max { (1.0 - al.hp_pct()) * 40.0 } else { 0.0 };
                let sc = if inf_fresh { base_dps + swing_bonus + if al.is_2h() { 25.0 } else { 0.0 } + heal_bonus } else { heal_bonus + 12.0 };
                if sc > best_inf_sc {
                    best_inf_sc = sc;
                    best_inf = Some(i);
                }
            }
            if can_pos_now && d_al <= pos_rng_s && al.possessed_turns == 0 && (al.effects & EFF_POSSESSED) == 0 {
                let sc = base_dps * 1.15 + if al_ed <= 2 { 30.0 } else { 0.0 } + if al.is_lich() { 25.0 } else { 0.0 };
                if sc > best_pos_sc {
                    best_pos_sc = sc;
                    best_pos = Some(i);
                }
            }
        }
        if best_inf.is_some() && best_inf_sc >= best_pos_sc {
            let ti = best_inf.unwrap();
            if execute_necro_infusion_rs(b, uid, ti) {
                return 1;
            }
        } else if let Some(ti) = best_pos {
            if execute_possess_skill(b, uid, ti) {
                return 1;
            }
        }
    }

    let living_tactics = b.gen82_living_tactics && regime != REGIME_ENEMY_AGGRO && a.faction == 1
        && !a.is_undead() && !a.is_chief() && (a.skills & SK_MENTOR_MASK) == 0;
    if living_tactics {
        if let Some(result) = apply_gen82_tactics(b, uid, &foes[..nf], my_zoc, min_ed) {
            return result;
        }
    }

    // 5i. Reforged tactical rescues: Covered disengage / Footwork / Rotation / Cover Ally
    if (a.effects & EFF_COVERED_BY_ALLY) != 0 && my_zoc >= 1 && !a.is_rooted() && a.ap >= 2 {
        let mut best_esc: i16 = -1;
        let mut best_ed = -1i32;
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                && zoc_count_at(b, nb, side) == 0
            {
                let mut nd = 99;
                for &fi in &foes[..nf] { nd = nd.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                if nd > best_ed { best_ed = nd; best_esc = nb; }
            }
        }
        if best_esc >= 0 && move_actor_opts(b, uid, best_esc, 2, 4, 1, true) {
            return 1;
        }
    }
    if (a.skills & SK_FOOTWORK) != 0 && my_zoc >= 1 && !a.is_rooted() && a.ap >= 3 && (!a.uses_fatigue() || a.fat + 20 <= a.fat_max) && (a.is_ranged() || a.is_chief() || (!a.has_shield() && a.hp_pct() < 0.42)) {
        let mut best_fw: i16 = -1;
        let mut best_ed = -1i32;
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                && zoc_count_at(b, nb, side) == 0
            {
                let mut nd = 99;
                for &fi in &foes[..nf] { nd = nd.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                if nd > best_ed { best_ed = nd; best_fw = nb; }
            }
        }
        if best_fw >= 0 && move_actor_opts(b, uid, best_fw, 3, 20, 1, true) {
            b.actors[uid].used_skill = 1;
            return 1;
        }
    }
    if (a.skills & SK_ROTATION) != 0 && !a.is_rooted() && a.ap >= 4 && (!a.uses_fatigue() || a.fat + 25 <= a.fat_max) && (a.has_shield() || a.hp_pct() >= 0.60) {
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                let al = &b.actors[au];
                if al.alive() && al.side == side && !al.is_rooted() && !al.is_stunned() {
                    let az = zoc_count_at(b, al.tile, side);
                    let need_rescue = az >= 1 && (al.is_chief() || al.is_ranged() || al.hp_pct() < 0.42);
                    if need_rescue && my_zoc == 0 && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 1 {
                        let t_me = a.tile;
                        let t_al = al.tile;
                        b.actors[uid].ap -= 4;
                        if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 25).min(b.actors[uid].fat_max); }
                        b.actors[uid].used_skill = 1;
                        b.actors[uid].tile = t_al;
                        b.actors[au].tile = t_me;
                        b.occ_actor[t_al as usize] = uid as i16;
                        b.occ_actor[t_me as usize] = au as i16;
                        b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                        b.actors[au].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                        return 1;
                    }
                }
            }
        }
    }
    // Self-Escape Rotation for engaged Ranged/Caster swapping onto an adjacent 0-ZoC Shieldbearer / 1-tile frontliner
    let (rot_ap_s, rot_fat_s) = a.slot_ap_fat(SSID_ROTATION, 4, 25);
    if (a.skills & SK_ROTATION) != 0 && !a.is_rooted() && !a.is_live_slot_root_unusable(SSID_ROTATION)
        && my_zoc >= 1 && (a.is_ranged() || a.is_chief())
        && a.ap >= rot_ap_s && (!a.uses_fatigue() || a.fat + rot_fat_s <= a.fat_max)
    {
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                let al = &b.actors[au];
                if al.alive() && al.side == side && !al.is_rooted() && !al.is_stunned()
                    && !al.is_ranged() && !al.is_chief()
                    && (al.has_shield() || al.ideal_range <= 1)
                    && al.hp_pct() >= 0.55
                    && (al.effects & (EFF_SHIELDWALL | EFF_SPEARWALL)) == 0
                    && zoc_count_at(b, al.tile, side) == 0
                    && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 1
                {
                    let t_me = a.tile;
                    let t_al = al.tile;
                    b.actors[uid].ap -= rot_ap_s;
                    if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + rot_fat_s).min(b.actors[uid].fat_max); }
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].tile = t_al;
                    b.actors[au].tile = t_me;
                    b.occ_actor[t_al as usize] = uid as i16;
                    b.occ_actor[t_me as usize] = au as i16;
                    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
                    b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                    b.actors[au].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                    return 1;
                }
            }
        }
    }
    let cover_fat = a.active_skill_fat_cost(20);
    if (a.skills & SK_COVER_ALLY) != 0 && a.has_shield() && a.hp_pct() >= 0.55
        && a.ap >= 4 && (!a.uses_fatigue() || a.fat + cover_fat + 15 <= a.fat_max) {
        let pri_c = AttackProfile::primary_of(&a);
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                let al = &b.actors[au];
                if al.alive() && al.side == side && (al.effects & EFF_COVERED_BY_ALLY) == 0 && can_ally_escape_under_cover(b, au) {
                    let az = zoc_count_at(b, al.tile, side);
                    let hp = al.hp_pct();
                    let torn_armor = f32::from(al.body_arm) < f32::from(al.body_arm_max.max(1)) * 0.35;
                    let old_cover = al.is_chief() || al.is_ranged() || (!al.has_shield() && hp <= 0.40);
                    let wounded = if al.has_shield() { hp <= 0.28 && az >= 2 } else { hp <= 0.55 && torn_armor };
                    let g83_cov = (b.g83_tac_mask & 2) != 0 && regime != REGIME_ENEMY_AGGRO && a.faction == 1
                        && !al.has_shield() && (al.pri_max_r >= 2 || hp <= 0.55 || (az >= 2 && hp <= 0.72));
                    if az >= 1 && (old_cover || (living_tactics && wounded) || g83_cov) {
                        let can_kill_pin = a.ap >= pri_c.ap_cost && foes[..nf].iter().any(|&fi| {
                            let fe = &b.actors[fi];
                            b.map.tile_dist(al.tile, fe.tile) == 1 && b.map.tile_dist(a.tile, fe.tile) == 1
                                && calc_hitchance(b, uid, fi, &pri_c) >= 50
                                && expected_damage_against(b, uid, fi, &pri_c).0 * 1.10 >= (fe.hp as f32)
                        });
                        if !can_kill_pin && execute_cover_ally_rs(b, uid, au) {
                            return 1;
                        }
                    }
                }
            }
        }
    }
    // 5j. Bow `rf_arrow_to_the_knee` (Gen 88 #21: 4 AP / 20 Fat, hit -10, dist_pen -4, 1.0x dmg, no stagger, leg-immune gate)
    let (ak_ap_s, ak_fat_s) = a.slot_ap_fat(SSID_ARROW_KNEE, 4, 20);
    let (ak_rmin_s, ak_rmax_s) = a.slot_range(SSID_ARROW_KNEE, 2, 7);
    if (a.skills & SK_ARROW_KNEE) != 0 && my_zoc == 0 && has_usable_ammo(&a) && a.ap >= ak_ap_s && (!a.uses_fatigue() || a.fat + ak_fat_s <= a.fat_max) {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            let elev_b = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).max(0) as i32;
            if e.uses_fatigue() && (e.perks2 & PERK2_IMM_LEG) == 0 && !e.is_ranged() && e.knee_arrow_turns == 0 && (e.effects & EFF_KNEE_ARROW) == 0
                && d >= ak_rmin_s && d <= ak_rmax_s + elev_b && ((e.flags & FL_HVT_ELITE) != 0 || e.is_2h()) && has_los(&b.map, a.tile, e.tile)
            {
                let mut p = AttackProfile::primary_of(&a);
                p.is_ranged = true;
                p.is_knee_arrow = true;
                p.ap_cost = ak_ap_s;
                p.fat_cost = ak_fat_s;
                p.fat_is_final = true;
                p.min_r = ak_rmin_s;
                p.max_r = ak_rmax_s;
                p.hit_bonus = -10;
                p.dist_pen = -4;
                p.dmg_mult = 1.0;
                execute_attack(b, uid, fi, &p);
                return 1;
            }
        }
    }

    // 5k. Pale Oath Actives (Gen 88 #29, #30):
    if (a.skills & SK_PALE_SOUL_CHAIN) != 0 && b.soul_chain_avail != 0 && b.soul_chain_marked_uid < 0 {
        let (sc_ap_s, sc_fat_s) = a.slot_ap_fat(SSID_PALE_SOUL_CHAIN, 4, 16);
        let (sc_rmin_s, sc_rmax_s) = a.slot_range(SSID_PALE_SOUL_CHAIN, 1, 6);
        let thr = if b.soul_chain_thr > 0 { b.soul_chain_thr as i32 } else { 30 };
        if a.ap >= sc_ap_s && (!a.uses_fatigue() || a.fat + sc_fat_s <= a.fat_max) {
            let mut best_sc_t: Option<usize> = None;
            let mut best_sc_v = 0.0f32;
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (e.flags2 & FL2_SOUL_COLLECTIBLE) != 0 && d >= sc_rmin_s && d <= sc_rmax_s && (e.hp as i32) * 100 <= (e.hp_max.max(1) as i32) * thr {
                    let s = enemy_threat_score(e);
                    if s > best_sc_v { best_sc_v = s; best_sc_t = Some(fi); }
                }
            }
            if let Some(ti) = best_sc_t {
                if execute_pale_soul_chain_rs(b, uid, ti) {
                    return 1;
                }
            }
        }
    }
    if (a.skills & SK_PALE_SOUL_BIND) != 0 && b.soul_bind_avail != 0 && b.soul_bind_used == 0 && b.n_actors < MAX_ACTORS {
        let (sb_ap_s, sb_fat_s) = a.slot_ap_fat(SSID_PALE_SOUL_BIND, 4, 20);
        if a.ap >= sb_ap_s && (!a.uses_fatigue() || a.fat + sb_fat_s <= a.fat_max) {
            let mut best_bt: i16 = -1;
            let mut best_bv = -1i32;
            for t in 0..b.map.n_tiles {
                let cf = b.corpse_tile[t];
                if (cf & CORPSE_PRESENT) != 0 && (cf & CORPSE_GUARD) == 0 && (cf & CORPSE_SOULBIND) != 0 && b.occ_actor[t] < 0 {
                    let q = (b.corpse_max_hp[t] as i32) + (b.corpse_armor[t] as i32);
                    if q > best_bv { best_bv = q; best_bt = t as i16; }
                }
            }
            if best_bt >= 0 && execute_pale_soul_bind_rs(b, uid, best_bt) {
                return 1;
            }
        }
    }
    let cs_fat = (a.cshot_fat as i16).max(0);
    if (a.skills & SK_PALE_CORPSE_SHOT) != 0 && b.corpse_pool > 0 && b.cshot_rem > 0 && !a.is_chief() && !a.is_ranged() && my_zoc == 0 && a.ap >= 4 && (!a.uses_fatigue() || a.fat + a.active_skill_fat_cost(cs_fat) <= a.fat_max) {
        let mut best_cs: Option<usize> = None;
        let mut best_cv = 0.0f32;
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if d >= 1 && d <= 3 && has_los(&b.map, a.tile, e.tile) && b.corpse_tile[e.tile as usize] == 0 {
                let s = enemy_threat_score(e);
                if s > best_cv { best_cv = s; best_cs = Some(fi); }
            }
        }
        if let Some(ti) = best_cs {
            let mut p = AttackProfile::primary_of(&a);
            p.is_ranged = true;
            p.is_corpse_shot = true;
            p.ap_cost = 4;
            p.fat_cost = cs_fat;
            p.min_r = 1;
            p.max_r = 3;
            p.arm_mult = 1.0;
            p.dir_mult = 0.15;
            p.dmg_mult = 1.0;
            if execute_attack(b, uid, ti, &p) {
                b.corpse_pool = b.corpse_pool.saturating_sub(1);
                b.cshot_rem = b.cshot_rem.saturating_sub(1);
                return 1;
            }
        }
    }
    if (a.skills & SK_PALE_SOUL_STRIKE) != 0 && a.disarm_turns == 0 {
        let (ss_ap_s, ss_fat_s) = a.slot_ap_fat(SSID_PALE_SOUL_STRIKE, 6, 16);
        let (ss_rmin_s, ss_rmax_s) = a.slot_range(SSID_PALE_SOUL_STRIKE, 1, 2);
        if a.ap >= ss_ap_s && (!a.uses_fatigue() || a.fat + ss_fat_s <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if d >= ss_rmin_s && d <= ss_rmax_s
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                    && (e.prey_turns == 0 || (e.flags & FL_HVT_ELITE) != 0)
                {
                    if execute_pale_soul_strike_rs(b, uid, fi) { return 1; }
                }
            }
        }
    }

    // 5l. Reforged `rf_passing_step` (Gen 88 #38: cost from standing tile `a.tile`, dl=0)
    //     & `rf_hold_steady` (1/battle company-wide 4-tile aura, exact 7 AP / 30 Fat)
    if (a.skills & SK_PASSING_STEP) != 0 && a.passing_step_ready != 0 && !a.is_rooted() && !a.has_shield() && my_zoc >= 2 {
        let (base_ap_ps, base_fat_ps) = a.step_ap_fat(b.map.bad_terrain[a.tile as usize], 0);
        let ps_ap = (base_ap_ps - 2).max(0);
        let ps_fat = if a.uses_fatigue() { base_fat_ps + 2 } else { 0 };
        if a.ap >= ps_ap && (!a.uses_fatigue() || a.fat + ps_fat <= a.fat_max) {
            for d in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][d];
                if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                    && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                    && has_adjacent_hostile_within_lvl1(b, nb, side)
                    && zoc_count_at(b, nb, side) < my_zoc
                {
                    b.actors[uid].passing_step_ready = 0;
                    if move_actor_opts(b, uid, nb, ps_ap, ps_fat, 1, true) {
                        on_actor_used_active_skill(b, uid, false);
                        return 1;
                    }
                    break;
                }
            }
        }
    }
    let (hs_ap_b, hs_fat_b) = a.slot_ap_fat(SSID_HOLD_STEADY, 7, 30);
    if (a.skills & SK_HOLD_STEADY) != 0
        && !a.is_live_slot_root_unusable(SSID_HOLD_STEADY)
        && a.ap >= hs_ap_b
        && (!a.uses_fatigue() || a.fat + hs_fat_b <= a.fat_max)
    {
        let mut n_pressured = 0i32;
        for i in 0..b.n_actors {
            let al = &b.actors[i];
            if al.alive() && !al.non_combatant() && al.side == side && al.morale != MORALE_FLEEING && !al.is_stunned()
                && b.map.tile_dist(a.tile, al.tile) <= 4
            {
                if (!al.is_undead() && al.morale <= MORALE_WAVERING) || zoc_count_at(b, al.tile, side) >= 2 {
                    n_pressured += 1;
                }
            }
        }
        if n_pressured >= 2 && execute_hold_steady_rs(b, uid) {
            return 1;
        }
    }

    // 5l-Monsters: Category 4 Special Monster Abilities (Hexe Hex/Charm, Nachzehrer Feast/Swallow, Serpent Hook, Schrat Grow Shield, Lindwurm Tail Slam, Assassin Bombs)
    if (a.tac_abil_mask & TAC_MON_GROW_SHIELD) != 0 && !a.has_shield() && execute_mon_grow_shield_rs(b, uid) {
        return 1;
    }
    if (a.tac_abil_mask & TAC_MON_HEX) != 0 && (a.effects & EFF_HEX_MASTER) == 0 && a.ap >= 4 {
        let mut best_hx: Option<(f32, usize)> = None;
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if (1..=8).contains(&d) {
                let sc = enemy_threat_score(e) + (e.dmg_max as f32) * 0.5;
                if best_hx.map_or(true, |(bs, _)| sc > bs) {
                    best_hx = Some((sc, fi));
                }
            }
        }
        if let Some((_, ti)) = best_hx {
            if execute_mon_hex_rs(b, uid, ti) {
                return 1;
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_CHARM) != 0 && a.ap >= 5 {
        let mut best_ch: Option<(f32, usize)> = None;
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if !e.is_undead() && (e.effects & EFF_CHARMED) == 0 && (1..=7).contains(&d) {
                let sc = enemy_threat_score(e) - b.actor_effective_bravery(fi) * 0.7;
                if best_ch.map_or(true, |(bs, _)| sc > bs) {
                    best_ch = Some((sc, fi));
                }
            }
        }
        if let Some((_, ti)) = best_ch {
            if execute_mon_charm_rs(b, uid, ti) {
                return 1;
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_FEAST) != 0 && a.ap >= 4 && (a.nach_tier < 3 || a.hp_pct() < 0.70) {
        if (b.corpse_tile[a.tile as usize] & CORPSE_PRESENT) != 0 && execute_mon_feast_rs(b, uid, a.tile) {
            return 1;
        }
        if my_zoc == 0 && !a.is_rooted() && a.ap >= 6 {
            let rg_f = compute_reachable(b, uid, a.ap - 4);
            for ri in 0..rg_f.n_reach {
                let ct = rg_f.reachable[ri];
                if (b.corpse_tile[ct as usize] & CORPSE_PRESENT) != 0 && execute_mon_feast_rs(b, uid, ct) {
                    return 1;
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_SWALLOW) != 0 && a.nach_tier >= 3 && a.swallowed_uid < 0 {
        let (sw_ap, _) = a.slot_ap_fat(SSID_SWALLOW_WHOLE, 9, 25);
        if a.ap >= sw_ap {
            for &fi in &foes[..nf] {
                if b.map.tile_dist(a.tile, b.actors[fi].tile) == 1 && execute_mon_swallow_rs(b, uid, fi) {
                    return 1;
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_SERPENT_HOOK) != 0 && !a.is_rooted() {
        let (sh_ap, _) = a.slot_ap_fat(SSID_SERPENT_HOOK, 6, 20);
        let (sh_rmin, sh_rmax) = a.slot_range(SSID_SERPENT_HOOK, 1, 3);
        if a.ap >= sh_ap {
            for &fi in &foes[..nf] {
                let d = b.map.tile_dist(a.tile, b.actors[fi].tile);
                if d >= sh_rmin && d <= sh_rmax && execute_mon_serpent_hook_rs(b, uid, fi) {
                    return 1;
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_ANY) != 0 && a.ap >= 4 {
        let mut best_ts: Option<(i32, i16, i16)> = None;
        if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_BIG) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM_BIG) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM_BIG, 4, 25);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                let mut nf_r = 0i32;
                let mut na_r = 0i32;
                for dir in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][dir];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let u = b.occ_actor[nb as usize] as usize;
                        if b.actors[u].alive() && !b.actors[u].non_combatant() && (b.actors[u].effects2 & EFF2_LINDWURM_FLAG) == 0 {
                            if b.actors[u].side != side { nf_r += 1; } else { na_r += 1; }
                        }
                    }
                }
                if nf_r >= 2 {
                    let sc = nf_r * 100 - na_r * 120 - (fat_c as i32);
                    if best_ts.map_or(true, |(bs, _, _)| sc > bs) {
                        best_ts = Some((sc, a.tile, TAIL_SUB_BIG));
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_SPLIT) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM_SPLIT) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM_SPLIT, 4, 25);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for dir in 0..6 {
                    let aim = b.map.neighbors[a.tile as usize][dir];
                    if aim < 0 { continue; }
                    let (ln, nl) = aoe_split_tiles(&b.map, a.tile, aim);
                    let nf_hit = eval_aoe_tiles(b, side, &ln[..nl]).0;
                    if nf_hit >= 2 {
                        let sc = (nf_hit as i32) * 100 - (fat_c as i32);
                        if best_ts.map_or(true, |(bs, _, _)| sc > bs) {
                            best_ts = Some((sc, aim, TAIL_SUB_SPLIT));
                        }
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_MON_TAIL_SLAM) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM, 4, 20);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for dir in 0..6 {
                    let aim = b.map.neighbors[a.tile as usize][dir];
                    if aim < 0 { continue; }
                    let (arc, na) = aoe_swing_tiles(&b.map, a.tile, aim);
                    let nf_hit = eval_aoe_tiles(b, side, &arc[..na]).0;
                    if nf_hit >= 2 {
                        let sc = (nf_hit as i32) * 100 - (fat_c as i32);
                        if best_ts.map_or(true, |(bs, _, _)| sc > bs) {
                            best_ts = Some((sc, aim, TAIL_SUB_STD));
                        }
                    }
                }
            }
        }
        if let Some((_, best_aim, best_sub)) = best_ts {
            if execute_mon_tail_slam_sub_rs(b, uid, best_aim, best_sub) {
                return 1;
            }
        }
    }
    if (a.tac_abil_mask & TAC_CRUS_ANY) != 0 && a.ap >= 2 {
        if (a.tac_abil_mask & TAC_CRUS_CLEANSE) != 0 && a.ap >= 3 {
            for i in 0..b.n_actors {
                let al = &b.actors[i];
                if al.alive() && al.side == side && b.map.tile_dist(a.tile, al.tile) <= 3
                    && (al.is_stunned() || al.daze_turns > 0 || al.bleed_stacks >= 2 || al.poison_turns > 0 || al.spider_poison_turns > 0 || al.corpse_poison_turns > 0 || al.curse_turns > 0)
                {
                    if execute_crusader_skill_rs(b, uid, i as i16, CRUS_SUB_CLEANSE) {
                        return 1;
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_INDICTMENT) != 0 && a.ap >= 4 {
            for &fi in &foes[..nf] {
                if (b.actors[fi].effects & EFF_CRUS_INDICTED) == 0 && (1..=5).contains(&b.map.tile_dist(a.tile, b.actors[fi].tile)) {
                    if execute_crusader_skill_rs(b, uid, fi as i16, CRUS_SUB_INDICTMENT) {
                        return 1;
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_SANCTIFY) != 0 && a.ap >= 5 {
            for &fi in &foes[..nf] {
                if (1..=3).contains(&b.map.tile_dist(a.tile, b.actors[fi].tile)) {
                    if execute_crusader_skill_rs(b, uid, fi as i16, CRUS_SUB_SANCTIFY) {
                        return 1;
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_MERCY) != 0 && a.ap >= 4 {
            for &fi in &foes[..nf] {
                if b.actors[fi].hp_pct() < 0.50 && b.map.tile_dist(a.tile, b.actors[fi].tile) == 1 {
                    if execute_crusader_skill_rs(b, uid, fi as i16, CRUS_SUB_MERCY) {
                        return 1;
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_REDEMPTION) != 0 && a.ap >= 4 {
            for i in 0..b.n_actors {
                if i != uid && b.actors[i].alive() && b.actors[i].side == side && b.actors[i].hp_pct() < 0.65 && (1..=4).contains(&b.map.tile_dist(a.tile, b.actors[i].tile)) {
                    if execute_crusader_skill_rs(b, uid, i as i16, CRUS_SUB_REDEMPTION) {
                        return 1;
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_FLAGELLATE) != 0 && a.hp > 35 && a.fat >= 40 && a.ap >= 2 {
            if execute_crusader_skill_rs(b, uid, -1, CRUS_SUB_FLAGELLATE) {
                return 1;
            }
        }
    }
    if side == 1 && (a.bomb_mask & (BOMB_DAZE | BOMB_FIRE)) != 0 && a.ap >= 5 {
        let sub_b = if (a.bomb_mask & BOMB_DAZE) != 0 { BOMB_SUB_DAZE } else { BOMB_SUB_FIRE };
        for &fi in &foes[..nf] {
            let ft = b.actors[fi].tile;
            let d = b.map.tile_dist(a.tile, ft);
            if (1..=3).contains(&d) && has_los(&b.map, a.tile, ft) {
                let mut n_hit = 0;
                let mut n_ally = 0;
                for i in 0..b.n_actors {
                    if b.actors[i].alive() && b.actors[i].tile >= 0 && b.map.tile_dist(ft, b.actors[i].tile) <= 1 {
                        if b.actors[i].side == side { n_ally += 1; } else { n_hit += 1; }
                    }
                }
                if n_hit >= 2 && n_ally == 0 && execute_throw_bomb_rs(b, uid, ft, sub_b) {
                    return 1;
                }
            }
        }
    }

    // 5m-Orc. Calibrated Orc Warlord Warcry (fix #06: only unengaged R<=3 when allies need boost),
    // Orc Young/Berserker Charge (4 AP / 25 Fat / range 1..2 from live telemetry), & Line Breaker (4 AP / 30 Fat)
    let (wc_ap, wc_fat) = a.slot_ap_fat(SSID_WARCRY, 6, 30);
    if (a.flags2 & FL2_HAS_WARCRY) != 0 && my_zoc == 0 && b.round <= 3 && (a.effects & EFF_WARCRY_USED) == 0
        && a.ap >= wc_ap && (!a.uses_fatigue() || a.fat + wc_fat <= a.fat_max)
    {
        let mut need_boost = false;
        for i in 0..b.n_actors {
            if i == uid || !b.actors[i].alive() || b.actors[i].is_undead() || b.actors[i].morale == MORALE_FLEEING {
                continue;
            }
            if b.actors[i].side == side {
                if b.actors[i].morale < MORALE_CONFIDENT {
                    need_boost = true;
                    break;
                }
            } else if b.map.tile_dist(a.tile, b.actors[i].tile) <= 8 {
                // Warcry also forces negative morale checks on living foes within range
                need_boost = true;
                break;
            }
        }
        if need_boost && min_ed <= 8 && min_ed >= 2 {
            b.actors[uid].effects |= EFF_WARCRY_USED;
            b.actors[uid].ap -= wc_ap;
            if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + wc_fat).min(b.actors[uid].fat_max); }
            b.actors[uid].used_skill = 1;
            for i in 0..b.n_actors {
                if !b.actors[i].alive() || b.actors[i].is_undead() || b.actors[i].morale == MORALE_FLEEING { continue; }
                if b.actors[i].side == side {
                    if b.actors[i].morale < MORALE_CONFIDENT {
                        check_morale_dir(b, i, 1, 15);
                    }
                } else {
                    check_morale_dir(b, i, -1, -5);
                }
            }
            return 1;
        }
    }
    if !a.is_rooted() {
        let (chg_ap, chg_fat) = a.slot_ap_fat(SSID_CHARGE, 4, 25);
        let (_, chg_rmax) = a.slot_range(SSID_CHARGE, 1, 2);
        let chg_tile_max = chg_rmax.clamp(2, 3);
        if (a.flags2 & FL2_HAS_CHARGE) != 0 && my_zoc == 0 && a.ap >= chg_ap
            && (!a.uses_fatigue() || a.fat + chg_fat <= a.fat_max)
        {
            let mut chg_plan: Option<(i16, usize, i32)> = None;
            for &fi in &foes[..nf] {
                let ft = b.actors[fi].tile;
                let dist_f = b.map.tile_dist(a.tile, ft);
                if (2..=(chg_tile_max + 1)).contains(&dist_f) {
                    for d in 0..6 {
                        let nb = b.map.neighbors[ft as usize][d];
                        if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                            let d_nb = b.map.tile_dist(a.tile, nb);
                            if (2..=chg_tile_max).contains(&d_nb)
                                && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                                && (b.map.levels[nb as usize] - b.map.levels[ft as usize]).abs() <= 1
                            {
                                chg_plan = Some((nb, fi, d_nb));
                                break;
                            }
                        }
                    }
                    if chg_plan.is_some() { break; }
                }
            }
            if let Some((nb, fi, d_nb)) = chg_plan {
                b.actors[uid].used_skill = 1;
                if move_actor_opts(b, uid, nb, chg_ap, chg_fat, d_nb as i8, true) {
                    if b.actors[uid].alive() && b.actors[fi].alive()
                        && (b.actors[fi].flags & FL_IMM_STUN) == 0
                        && (b.actors[fi].effects & EFF_INDOMITABLE) == 0
                        && b.rng.randint(1, 100) <= 65
                    {
                        b.actors[fi].stun_turns = b.actors[fi].stun_turns.max(1);
                        b.actors[fi].effects |= EFF_STUNNED;
                        b.actors[fi].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL);
                    }
                    return 1;
                } else {
                    return if b.actors[uid].alive() { 1 } else { 0 };
                }
            }
        }
        let (lb_ap, lb_fat) = a.slot_ap_fat(SSID_LINE_BREAKER, 4, 30);
        if ((a.flags2 & FL2_HAS_LINE_BREAKER) != 0 || (a.perks2 & PERK2_ONSLAUGHT_TEMP_LB) != 0) && my_zoc >= 1 && a.ap >= lb_ap
            && (!a.uses_fatigue() || a.fat + lb_fat <= a.fat_max)
        {
            let mut back_tiles = [0i16; MAX_ACTORS];
            let mut n_bl = 0usize;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                if fe.is_chief() || fe.is_ranged() {
                    back_tiles[n_bl] = fe.tile;
                    n_bl += 1;
                }
            }
            if n_bl > 0 {
                let mut cur_bd = 99i32;
                for bi in 0..n_bl { cur_bd = cur_bd.min(b.map.tile_dist(a.tile, back_tiles[bi])); }
                let mut lb_plan: Option<(usize, i16, i16)> = None;
                for d in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][d];
                    if nb < 0 || b.occ_actor[nb as usize] < 0 { continue; }
                    if (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() > 1 { continue; }
                    let bu = b.occ_actor[nb as usize] as usize;
                    let blk = &b.actors[bu];
                    if !blk.alive() || blk.side == side || (blk.flags & FL_IMM_KB) != 0 || blk.is_rooted() || (blk.effects & EFF_INDOMITABLE) != 0 {
                        continue;
                    }
                    let mut nb_bd = 99i32;
                    for bi in 0..n_bl { nb_bd = nb_bd.min(b.map.tile_dist(nb, back_tiles[bi])); }
                    if nb_bd >= cur_bd { continue; }
                    let mut push_t: i16 = -1;
                    let mut best_pd = b.map.tile_dist(a.tile, nb);
                    for pdir in 0..6 {
                        let pnb = b.map.neighbors[nb as usize][pdir];
                        if pnb >= 0 && b.occ_actor[pnb as usize] < 0 && b.map.static_blocked[pnb as usize] == 0
                            && (b.map.levels[pnb as usize] - b.map.levels[nb as usize]).abs() <= 1
                        {
                            let pd = b.map.tile_dist(a.tile, pnb);
                            if pd > best_pd {
                                best_pd = pd;
                                push_t = pnb;
                            }
                        }
                    }
                    if push_t >= 0 {
                        lb_plan = Some((bu, nb, push_t));
                        break;
                    }
                }
                if let Some((bu, vacated, push_t)) = lb_plan {
                    b.actors[uid].ap -= lb_ap;
                    if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + lb_fat).min(b.actors[uid].fat_max); }
                    b.actors[uid].used_skill = 1;
                    b.occ_actor[vacated as usize] = -1;
                    b.occ_actor[push_t as usize] = bu as i16;
                    b.actors[bu].tile = push_t;
                    b.actors[bu].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                    let old_t = b.actors[uid].tile;
                    b.occ_actor[old_t as usize] = -1;
                    b.occ_actor[vacated as usize] = uid as i16;
                    b.actors[uid].tile = vacated;
                    b.actors[uid].tiles_moved = b.actors[uid].tiles_moved.saturating_add(1);
                    return 1;
                }
            }
        }
    }

    // 5m. Enemy & Tactical Specialties: Goblin Shaman Root/Insects, Overseer Whip, Handgonne Cone, Mortar, Nomad Throw Dirt, Billhook Hook
    if (a.skills & SK_SHAMAN_ROOT) != 0 && my_zoc == 0 && a.ap >= 5 && (!a.uses_fatigue() || a.fat + a.active_skill_fat_cost(20) <= a.fat_max) {
        let mut best_rt: Option<usize> = None;
        let mut best_rc = 0i32;
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) <= 6 && !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0 {
                let mut cnt = 1;
                for dir in 0..6 {
                    let nb = b.map.neighbors[e.tile as usize][dir];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let ou = b.occ_actor[nb as usize] as usize;
                        if b.actors[ou].alive() && b.actors[ou].side != side && !b.actors[ou].is_rooted() && (b.actors[ou].flags & FL_IMM_ROOT) == 0 {
                            cnt += 1;
                        }
                    }
                }
                if cnt > best_rc { best_rc = cnt; best_rt = Some(fi); }
            }
        }
        if let Some(ti) = best_rt {
            let fc = a.active_skill_fat_cost(20);
            b.actors[uid].ap -= 5;
            if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + fc).min(b.actors[uid].fat_max); }
            b.actors[uid].used_skill = 1;
            let ct = b.actors[ti].tile;
            b.actors[ti].effects |= EFF_ROOTED;
            for dir in 0..6 {
                let nb = b.map.neighbors[ct as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if b.actors[ou].alive() && b.actors[ou].side != side && (b.actors[ou].flags & FL_IMM_ROOT) == 0 {
                        b.actors[ou].effects |= EFF_ROOTED;
                    }
                }
            }
            return 1;
        }
    }
    if (a.skills & SK_INSECTS) != 0 && my_zoc == 0 && a.ap >= 4 && (!a.uses_fatigue() || a.fat + a.active_skill_fat_cost(15) <= a.fat_max) {
        let mut best_it: Option<usize> = None;
        let mut best_iv = 0.0f32;
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) <= 6 && e.insects_turns == 0 && (e.effects & EFF_INSECTS) == 0 {
                let s = enemy_threat_score(e);
                if s > best_iv { best_iv = s; best_it = Some(fi); }
            }
        }
        if let Some(ti) = best_it {
            let fc = a.active_skill_fat_cost(15);
            b.actors[uid].ap -= 4;
            if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + fc).min(b.actors[uid].fat_max); }
            b.actors[uid].used_skill = 1;
            b.actors[ti].insects_turns = 3;
            b.actors[ti].effects |= EFF_INSECTS;
            return 1;
        }
    }
    if (a.skills & SK_GOBLIN_WHIP) != 0 && a.ap >= 3 {
        for dir in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][dir];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                if b.actors[au].alive() && b.actors[au].side == side && b.actors[au].morale < MORALE_CONFIDENT {
                    b.actors[uid].ap -= 3;
                    b.actors[uid].used_skill = 1;
                    b.actors[au].morale = (b.actors[au].morale + 1).min(MORALE_CONFIDENT);
                    if b.actors[au].is_turn_done == 0 { b.actors[au].ap = (b.actors[au].ap + 2).min(b.actors[au].dynamic_ap_max() + 2); }
                    return 1;
                }
            }
        }
    }
    let (hg_ap, hg_fat) = a.slot_ap_fat(SSID_FIRE_HANDGONNE, 3, if a.side == 1 { 4 } else { 5 });
    if (a.skills & SK_FIRE_HANDGONNE) != 0 && (a.flags & FL_IS_LOADED) != 0 && my_zoc == 0 && a.ap >= hg_ap && (!a.uses_fatigue() || a.fat + hg_fat <= a.fat_max) {
        let has_ta = (a.effects & EFF_TAKE_AIM) != 0;
        let mut best_aim: i16 = -1;
        let mut best_sc = 0.0f32;
        for d in 0..6 {
            let mid = b.map.neighbors[a.tile as usize][d];
            if mid < 0 { continue; }
            for &aim in &[b.map.neighbors[mid as usize][d], b.map.neighbors[mid as usize][(d + 1) % 6]] {
                if aim < 0 || b.map.tile_dist(a.tile, aim) != 2 { continue; }
                let (cone, nc) = handgonne_cone_tiles(&b.map, a.tile, aim, has_ta);
                let (nf_hit, na_hit, _, tsc) = eval_aoe_tiles(b, side, &cone[..nc]);
                if na_hit == 0 && (nf_hit >= 2 || (nf_hit == 1 && nf <= 2)) && tsc > best_sc {
                    best_sc = tsc;
                    best_aim = aim;
                }
            }
        }
        if best_aim >= 0 {
            let (cone, nc) = handgonne_cone_tiles(&b.map, a.tile, best_aim, has_ta);
            let mut cone_tgts = [0usize; 9];
            let mut n_hit = 0usize;
            for &ct in &cone[..nc] {
                let occ = b.occ_actor[ct as usize];
                if occ >= 0 {
                    let u = occ as usize;
                    if b.actors[u].alive() && !b.actors[u].non_combatant() && b.actors[u].side != side {
                        cone_tgts[n_hit] = u;
                        n_hit += 1;
                    }
                }
            }
            if n_hit >= 1 {
                let mut p = AttackProfile::primary_of(&a);
                p.is_ranged = true;
                p.is_aoe = true;
                p.is_handgonne = true;
                p.ap_cost = hg_ap;
                p.fat_cost = hg_fat;
                p.min_r = 2;
                p.max_r = 3;
                p.hit_bonus += 10;
                p.dist_pen = -10;
                if let Some((_, dm)) = a.find_skill_slot_with_meta(SSID_FIRE_HANDGONNE) {
                    p.dmg_meta = dm;
                    p.no_hitchance = (dm & SDMG_NO_HITCHANCE) != 0;
                }
                b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
                execute_attack(b, uid, cone_tgts[0], &p);
                b.actors[uid].flags &= !FL_IS_LOADED;
                for &extra_fi in &cone_tgts[1..n_hit] {
                    if b.actors[uid].alive() && b.actors[extra_fi].alive() {
                        let mut p_free = p;
                        p_free.ap_cost = 0;
                        p_free.fat_cost = 0;
                        p_free.later_hit = true;
                        execute_attack(b, uid, extra_fi, &p_free);
                    }
                }
                b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
                if b.death_burst_defer_depth == 0 {
                    flush_pending_death_bursts(b);
                }
                return 1;
            }
        }
    }
    // Exact Reforged `fire_mortar_skill.nut:17`: mark target tile now; shell impacts on mortar's NEXT turn!
    if (a.skills & SK_FIRE_MORTAR) != 0 && a.mortar_loaded != 0 && a.mortar_target_tile < 0 && my_zoc == 0 && a.ap >= 5 {
        let mut best_mt: i16 = -1;
        let mut best_mc = 0i32;
        for &fi in &foes[..nf] {
            let ft = b.actors[fi].tile;
            let d = b.map.tile_dist(a.tile, ft);
            if d >= 4 && d <= 16 {
                let mut c = 0;
                for &fj in &foes[..nf] {
                    if b.map.tile_dist(ft, b.actors[fj].tile) <= 1 { c += 1; }
                }
                if c > best_mc { best_mc = c; best_mt = ft; }
            }
        }
        if best_mt >= 0 {
            b.actors[uid].ap -= 5;
            b.actors[uid].used_skill = 1;
            b.actors[uid].mortar_loaded = 0;
            b.actors[uid].mortar_target_tile = best_mt;
            return 1;
        }
    }
    let use_ps_r = (a.skills & SK_POCKET_SAND) != 0 && a.pocket_sand_uses > 0 && !a.is_live_slot_root_unusable(SSID_POCKET_SAND);
    let use_td_r = !use_ps_r && (a.skills & SK_THROW_DIRT) != 0 && !a.is_live_slot_root_unusable(SSID_THROW_DIRT);
    let td_ssid_r = if use_ps_r { SSID_POCKET_SAND } else { SSID_THROW_DIRT };
    let (td_ap, td_fat) = a.slot_ap_fat(td_ssid_r, 3, 5);
    if (use_ps_r || use_td_r) && my_zoc >= 1 && a.ap >= td_ap
        && (a.side == 1 || a.ap < a.dynamic_ap_max())
        && (!a.uses_fatigue() || a.fat + td_fat <= a.fat_max)
    {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_stunned() && (e.effects & EFF_DISTRACTED) == 0 && !e.is_ranged()
                && (a.side == 1 || e.is_2h() || (e.flags & FL_HVT_ELITE) != 0 || (e.dmg_min + e.dmg_max) >= 85)
            {
                b.actors[uid].ap -= td_ap;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + td_fat).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                if use_ps_r {
                    b.actors[uid].pocket_sand_uses = b.actors[uid].pocket_sand_uses.saturating_sub(1);
                    if b.actors[uid].pocket_sand_uses == 0 {
                        b.actors[uid].skills &= !SK_POCKET_SAND;
                    }
                }
                b.actors[fi].effects |= EFF_DISTRACTED;
                b.actors[fi].distracted_turns = b.actors[fi].distracted_turns.max(1);
                return 1;
            }
        }
    }
    let hk_ap_s = (a.hook_ap as i16).clamp(1, 9);
    let hk_fat_s = (a.hook_fat as i16).max(0);
    if (a.skills & SK_HOOK) != 0 && my_zoc == 0 && a.ap >= hk_ap_s && (!a.uses_fatigue() || a.fat + a.active_skill_fat_cost(hk_fat_s) <= a.fat_max) {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) == 2 && (e.flags & FL_IMM_KB) == 0 && !e.is_rooted() && (e.effects & EFF_INDOMITABLE) == 0
                && (e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0 || b.map.levels[e.tile as usize] > b.map.levels[a.tile as usize])
            {
                let mut has_pull_t = false;
                for dir in 0..6 {
                    let nb = b.map.neighbors[e.tile as usize][dir];
                    if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                        && b.map.tile_dist(a.tile, nb) == 1 && (b.map.levels[nb as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                    {
                        has_pull_t = true; break;
                    }
                }
                if has_pull_t {
                    let mut p = AttackProfile::primary_of(&a);
                    p.is_ranged = false;
                    p.is_hook = true;
                    p.ap_cost = hk_ap_s;
                    p.fat_cost = hk_fat_s;
                    p.min_r = 2;
                    p.max_r = 2;
                    if execute_attack(b, uid, fi, &p) { return 1; }
                }
            }
        }
    }

    // 6. Regime-specific high-leverage coordination (100% public, faction-agnostic, side-symmetric!)
    if regime == REGIME_COVER_SCREEN && b.round <= 2 && n_ranged_foes >= 2 {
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
        // (1c) Shieldbearers pull 1-2 tiles back with the squad (staying in front of unshielded allies) & form Shieldwall!
        let (sw_ap_c, sw_fat_raw) = shieldwall_costs(b, uid);
        let sw_fat_c = a.active_skill_fat_cost(sw_fat_raw);
        if a.has_shield() && my_zoc == 0 && (a.skills & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0
            && a.ap >= sw_ap_c && (!a.uses_fatigue() || a.fat + sw_fat_c <= a.fat_max)
        {
            if b.round == 1 && a.tiles_moved == 0 && !a.is_rooted() && a.ap >= sw_ap_c + 2 {
                let mut cur_min_r = 99;
                for &fi in &foes[..nf] {
                    if b.actors[fi].is_ranged() { cur_min_r = cur_min_r.min(b.map.tile_dist(a.tile, b.actors[fi].tile)); }
                }
                if cur_min_r <= 8 {
                    let mv_ap = a.ap - sw_ap_c;
                    let rg = compute_reachable(b, uid, mv_ap);
                    let mut best_t: i16 = -1;
                    let mut best_sc = 10.0f32 + (b.map.levels[a.tile as usize] as f32) * 6.0;
                    for ri in 0..rg.n_reach {
                        let t = rg.reachable[ri];
                        if zoc_count_at(b, t, side) > 1 { continue; }
                        let mut nr = 99;
                        for &fi in &foes[..nf] {
                            if b.actors[fi].is_ranged() { nr = nr.min(b.map.tile_dist(t, b.actors[fi].tile)); }
                        }
                        let sc = ((nr - cur_min_r) as f32) * 14.0 + (b.map.levels[t as usize] as f32) * 8.0 - (rg.best_ap[t as usize] as f32);
                        if nr >= cur_min_r + 1 && sc > best_sc {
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
            }
            let (sw_imminent_r1, sw_shooters_r1) = shieldwall_precontact_threat(b, uid, &foes[..nf]);
            if sw_imminent_r1 || sw_shooters_r1 >= 2 {
                b.actors[uid].ap -= sw_ap_c;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + sw_fat_c).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_SHIELDWALL;
                return 1;
            }
        }
    }

    if regime == REGIME_COUNTER_CONTROL {
        // (a) Proactive Throw Net on high-threat melee within range 1..2 (Reforged 5 AP, r<=2, target base_reach < 9!)
        let can_r3_bag_net = (a.flags & FL_BAG_NET) != 0 && !a.is_2h() && !a.has_shield();
        if (a.skills & SK_THROW_NET) != 0 || can_r3_bag_net {
            let sw_ap = if (a.skills & SK_THROW_NET) != 0 { 0 } else { quick_hands_swap_ap(&a, false, false) };
            if a.ap >= sw_ap + 5 && (!a.uses_fatigue() || a.fat + 15 <= a.fat_max) {
                let mut best_nt: Option<usize> = None;
                let mut best_ns = 0.0f32;
                let def_net_rmax = if (a.perks2 & PERK2_ANGLER) != 0 { 3 } else { 2 };
                let (_, net_rmax_r) = a.slot_range(SSID_THROW_NET, 1, def_net_rmax);
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    if !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0 && e.base_reach < 9 && (e.flags & FL_HVT_ELITE) != 0 && !e.is_ranged() {
                        let d = b.map.tile_dist(a.tile, e.tile);
                        if d >= 1 && d <= net_rmax_r {
                            let s = enemy_threat_score(e);
                            if s > best_ns { best_ns = s; best_nt = Some(fi); }
                        }
                    }
                }
                if let Some(ti) = best_nt {
                    let d_net = b.map.tile_dist(a.tile, b.actors[ti].tile);
                    if sw_ap == 0 && (a.skills & SK_THROW_NET) == 0 {
                        b.actors[uid].quick_hands_spent = 1;
                    }
                    b.actors[uid].ap -= sw_ap + 5;
                    if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 15).min(b.actors[uid].fat_max); }
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
                    b.actors[uid].skills &= !SK_THROW_NET;
                    b.actors[uid].flags &= !FL_BAG_NET;
                    b.actors[ti].effects |= EFF_NET;
                    apply_angler_net_6ap_if_eligible(b, uid, ti, d_net);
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
        if (a.skills & SK_DISARM) != 0 && a.ap >= 5 && (!a.uses_fatigue() || a.fat + 20 <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (e.flags & FL_HVT_ELITE) != 0 && !e.is_ranged() && e.disarm_turns == 0 && (e.flags & FL_IMM_DISARM) == 0 && d >= 1 && d <= 3 {
                    let mut p = AttackProfile::primary_of(&a);
                    p.is_disarm = true;
                    p.ap_cost = 5;
                    p.fat_cost = 20;
                    p.hit_bonus = if (a.perks & PERK_MAST_CLEAVER) != 0 { -10 } else { -20 };
                    execute_attack(b, uid, fi, &p);
                    return 1;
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

    if regime == REGIME_AGGRESSIVE_HVT {
        // Crossbow `rf_take_aim` before shooting an obstructed HVT (AP- & Fatigue-lossless w.r.t. same-turn Reload!)
        let (ta_ap_r, ta_fat_r) = a.slot_ap_fat(SSID_TAKE_AIM, 2, 25);
        let pri_r = AttackProfile::primary_of(&a);
        let (rl_ap_r, rl_fat_r) = a.slot_ap_fat(SSID_RELOAD, 4, if a.side == 1 { 15 } else { 20 });
        let can_shoot_and_rl_r = (a.skills & SK_RELOAD) != 0
            && a.ammo > 0
            && a.ap >= pri_r.ap_cost + rl_ap_r
            && (!a.uses_fatigue() || a.fat + pri_r.fat_cost + rl_fat_r <= a.fat_max);
        let ta_lossless_r = if can_shoot_and_rl_r {
            a.ap >= ta_ap_r + pri_r.ap_cost + rl_ap_r
                && (!a.uses_fatigue() || a.fat + ta_fat_r + pri_r.fat_cost + rl_fat_r <= a.fat_max)
        } else {
            a.ap >= ta_ap_r + pri_r.ap_cost
                && (!a.uses_fatigue() || a.fat + ta_fat_r + pri_r.fat_cost + 10 <= a.fat_max)
        };
        if (a.skills & SK_TAKE_AIM) != 0
            && (a.effects & EFF_TAKE_AIM) == 0
            && (a.flags & FL_IS_XBOW) != 0
            && (a.flags & FL_IS_LOADED) != 0
            && my_zoc == 0
            && ta_lossless_r
        {
            if foes[..nf].iter().any(|&fi| {
                let d = b.map.tile_dist(a.tile, b.actors[fi].tile);
                (b.actors[fi].flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0
                    && d >= pri_r.min_r
                    && d <= pri_r.max_r
                    && has_los(&b.map, a.tile, b.actors[fi].tile)
                    && find_ranged_cover_blocker(b, uid, fi).is_some()
            }) {
                b.actors[uid].ap -= ta_ap_r;
                if b.actors[uid].uses_fatigue() {
                    b.actors[uid].fat = (b.actors[uid].fat + ta_fat_r).min(b.actors[uid].fat_max);
                }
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

    // 6d. Native Reforged Enemy AI (`REGIME_ENEMY_AGGRO`): proactive Net / Stun / Pocket Sand / Split Shield
    if regime == REGIME_ENEMY_AGGRO {
        let can_agg_net = (a.skills & SK_THROW_NET) != 0 || ((a.flags & FL_BAG_NET) != 0 && !a.is_2h() && !a.has_shield());
        if can_agg_net {
            let sw_ap = if (a.skills & SK_THROW_NET) != 0 { 0 } else { quick_hands_swap_ap(&a, false, false) };
            if a.ap >= sw_ap + 5 && (!a.uses_fatigue() || a.fat + 15 <= a.fat_max) {
                let mut best_nt: Option<usize> = None;
                let mut best_ns = 0.0f32;
                let def_net_rmax2 = if (a.perks2 & PERK2_ANGLER) != 0 { 3 } else { 2 };
                let (_, net_rmax_r2) = a.slot_range(SSID_THROW_NET, 1, def_net_rmax2);
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    if !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0 && e.base_reach < 9 && e.morale != MORALE_FLEEING {
                        let d = b.map.tile_dist(a.tile, e.tile);
                        if d >= 1 && d <= net_rmax_r2 {
                            let s = enemy_threat_score(e) + (e.effective_mdef(0) as f32) * 1.2 + if !e.has_shield() { 18.0 } else { 0.0 };
                            if s > best_ns { best_ns = s; best_nt = Some(fi); }
                        }
                    }
                }
                if let Some(ti) = best_nt {
                    let d_net = b.map.tile_dist(a.tile, b.actors[ti].tile);
                    if sw_ap == 0 && (a.skills & SK_THROW_NET) == 0 { b.actors[uid].quick_hands_spent = 1; }
                    b.actors[uid].ap -= sw_ap + 5;
                    if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 15).min(b.actors[uid].fat_max); }
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
                    b.actors[uid].skills &= !SK_THROW_NET;
                    b.actors[uid].flags &= !FL_BAG_NET;
                    b.actors[ti].effects |= EFF_NET;
                    apply_angler_net_6ap_if_eligible(b, uid, ti, d_net);
                    return 1;
                }
            }
        }
        let use_sand_now = (a.skills & SK_POCKET_SAND) != 0 && a.pocket_sand_uses > 0 && !a.is_live_slot_root_unusable(SSID_POCKET_SAND);
        let use_dirt_now = !use_sand_now && (a.skills & SK_THROW_DIRT) != 0 && !a.is_live_slot_root_unusable(SSID_THROW_DIRT);
        if (use_sand_now || use_dirt_now) && my_zoc >= 1 && a.ap >= 3 && (!a.uses_fatigue() || a.fat + 5 <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_stunned() && (e.effects & EFF_DISTRACTED) == 0 && !e.is_ranged()
                    && (e.is_2h() || (e.flags & FL_HVT_ELITE) != 0 || (e.dmg_min + e.dmg_max) >= 95)
                {
                    b.actors[uid].ap -= 3;
                    if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 5).min(b.actors[uid].fat_max); }
                    b.actors[uid].used_skill = 1;
                    if use_sand_now {
                        b.actors[uid].pocket_sand_uses = b.actors[uid].pocket_sand_uses.saturating_sub(1);
                        if b.actors[uid].pocket_sand_uses == 0 {
                            b.actors[uid].skills &= !SK_POCKET_SAND;
                        }
                    }
                    b.actors[fi].effects |= EFF_DISTRACTED;
                    b.actors[fi].distracted_turns = b.actors[fi].distracted_turns.max(1);
                    return 1;
                }
            }
        }
        if (a.skills & SK_SPLIT_SHIELD) != 0 && my_zoc >= 1 && a.ap >= 4 && (!a.uses_fatigue() || a.fat + 18 <= a.fat_max) {
            let pri_chk = AttackProfile::primary_of(&a);
            let sh_dmg: i16 = if a.sh_dmg > 0 { a.sh_dmg } else if a.is_2h() { 36 } else { 24 };
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let g83_eg_ss = (b.g83_tac_mask & 4) != 0 && regime != REGIME_ENEMY_AGGRO && a.faction == 1
                    && (nf <= 3 || (b.round >= 15 && nf <= 4)) && (e.effects & EFF_SHIELDWALL) != 0;
                let max_ss_hc = if g83_eg_ss { 48 } else { 34 };
                if b.map.tile_dist(a.tile, e.tile) == 1 && e.has_shield() && e.sh_cond > 0
                    && ((e.effects & EFF_SHIELDWALL) != 0 || e.sh_cond <= sh_dmg)
                    && calc_hitchance(b, uid, fi, &pri_chk) <= max_ss_hc
                {
                    b.actors[uid].ap -= 4;
                    if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 18).min(b.actors[uid].fat_max); }
                    b.actors[uid].used_skill = 1;
                    b.actors[fi].sh_cond = (b.actors[fi].sh_cond - sh_dmg).max(0);
                    // Exact Reforged `split_shield.nut`: deals `RF_getFatigueDamage() == sh_dmg` fatigue to living target!
                    if b.actors[fi].uses_fatigue() {
                        b.actors[fi].fat = (b.actors[fi].fat + sh_dmg).min(b.actors[fi].fat_max);
                    }
                    if b.actors[fi].sh_cond <= 0 {
                        b.actors[fi].flags &= !FL_HAS_SHIELD;
                        b.actors[fi].effects &= !EFF_SHIELDWALL;
                        b.actors[fi].sh_mdef = 0;
                        b.actors[fi].sh_rdef = 0;
                    }
                    return 1;
                }
            }
        }
        if (a.skills & SK_STUN) != 0 && my_zoc >= 1 {
            let ap_st = if a.is_2h() { 6 } else { 4 };
            if a.ap >= ap_st && (!a.uses_fatigue() || a.fat + 25 <= a.fat_max) {
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_stunned() && (e.flags & FL_IMM_STUN) == 0
                        && (e.effects & EFF_INDOMITABLE) == 0 && (e.is_2h() || e.has_shield() && (e.effects & EFF_SHIELDWALL) != 0 || (e.flags & FL_HVT_ELITE) != 0)
                    {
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
    }

    // 7. Indomitable / Tiered Lich Shieldwall (Rule #1) survival stance when heavily surrounded, low HP, or facing adjacent Unhold Fling Back!
    let adj_unhold_fling = my_zoc >= 1 && foes[..nf].iter().any(|&fi| {
        let e = &b.actors[fi];
        (e.skills & SK_FLING_BACK) != 0 && b.map.tile_dist(a.tile, e.tile) == 1
    });
    if (my_zoc >= 2 && a.hp_pct() < 0.65 || adj_unhold_fling)
        && (a.skills & SK_INDOMITABLE) != 0 && (a.effects & EFF_INDOMITABLE) == 0
        && a.ap >= 5 && (!a.uses_fatigue() || a.fat + 25 <= a.fat_max)
    {
        b.actors[uid].ap -= 5;
        if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 25).min(b.actors[uid].fat_max); }
        b.actors[uid].used_skill = 1;
        b.actors[uid].effects |= EFF_INDOMITABLE;
        return 1;
    }
    let (sw_ap_s, sw_fat_s_raw) = shieldwall_costs(b, uid);
    let sw_fat_s = a.active_skill_fat_cost(sw_fat_s_raw);
    if a.is_lich() && a.has_shield() && (a.skills & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0 && a.ap >= sw_ap_s && (!a.uses_fatigue() || a.fat + sw_fat_s <= a.fat_max) {
        if my_zoc >= 2 || a.hp_pct() < 0.65 || (b.round <= 2 && n_ranged_foes >= 3) {
            b.actors[uid].ap -= sw_ap_s;
            if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + sw_fat_s).min(b.actors[uid].fat_max); }
            b.actors[uid].used_skill = 1;
            b.actors[uid].effects |= EFF_SHIELDWALL;
            return 1;
        }
    }

    if living_tactics {
        // P8: 0-AP Quick Hands offhand net stow when engaged (`my_zoc >= 1`) with 1H melee weapon -> Double Grip (+25% dmg)!
        if my_zoc >= 1 && !a.is_ranged() && !a.is_2h() && a.ap >= 4 && (a.flags2 & FL2_HAS_OFFHAND_NET) != 0 {
            let has_net_hvt = (a.skills & SK_THROW_NET) != 0 && a.ap >= 5 && (!a.uses_fatigue() || a.fat + 15 <= a.fat_max)
                && foes[..nf].iter().any(|&fi| {
                    let fe = &b.actors[fi];
                    !fe.is_rooted() && (fe.flags & FL_IMM_ROOT) == 0 && fe.base_reach < 9
                        && (fe.flags & (FL_HVT_ELITE | FL_HVT_CASTER)) != 0
                        && b.map.tile_dist(a.tile, fe.tile) <= 2
                });
            if !has_net_hvt && execute_qh_swap(b, uid, QH_SUB_STOW_NET) {
                return 1;
            }
        }
        // P12: Juggernaut Charge (`actives.rf_swordmaster_charge`) base policy
        if my_zoc == 0 && !a.is_rooted() && (a.skills & SK_JUGGERNAUT_CHARGE) != 0 && a.ap >= 5
            && a.hp_pct() >= 0.55 && (!a.uses_fatigue() || a.fat + 43 <= a.fat_max)
        {
            let mut best_jc: Option<(f32, i16, i16)> = None;
            for d1 in 0..6 {
                let t1 = b.map.neighbors[a.tile as usize][d1];
                if t1 >= 0 {
                    if let Some((fu, nadj)) = juggernaut_charge_info(b, uid, t1) {
                        let dz = zoc_count_at(b, t1, side);
                        if dz <= 2 {
                            let sc = 25.0 + (nadj as f32) * 12.0 + (b.map.levels[t1 as usize] as f32) * 5.0 - ((dz - 1).max(0) as f32) * 10.0;
                            if best_jc.map_or(true, |(bs, _, _)| sc > bs) {
                                best_jc = Some((sc, t1, fu as i16));
                            }
                        }
                    }
                    for d2 in 0..6 {
                        let t2 = b.map.neighbors[t1 as usize][d2];
                        if t2 >= 0 && b.map.tile_dist(a.tile, t2) == 2 {
                            if let Some((fu, nadj)) = juggernaut_charge_info(b, uid, t2) {
                                let dz = zoc_count_at(b, t2, side);
                                if dz <= 2 {
                                    let sc = 25.0 + (nadj as f32) * 12.0 + (b.map.levels[t2 as usize] as f32) * 5.0 - ((dz - 1).max(0) as f32) * 10.0;
                                    if best_jc.map_or(true, |(bs, _, _)| sc > bs) {
                                        best_jc = Some((sc, t2, fu as i16));
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if let Some((_, dt, fu)) = best_jc {
                if execute_juggernaut_charge(b, uid, dt, fu) {
                    return 1;
                }
            }
        }
        // P6: Puncture armor-bypass strike against >=125 armor living target when normal stab HP < 14
        if my_zoc >= 1 && (a.skills & SK_PUNCTURE) != 0 && a.ap >= i16::from(a.puncture_ap) {
            let punc = puncture_profile(&a);
            let pf = a.active_skill_fat_cost(punc.fat_cost);
            if !a.uses_fatigue() || a.fat + pf + 15 <= a.fat_max {
                let pri_p = AttackProfile::primary_of(&a);
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    if b.map.tile_dist(a.tile, fe.tile) == 1
                        && (b.map.levels[a.tile as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
                        && fe.body_arm >= 125 && fe.hp >= 22 && !fe.is_undead() && is_morale_target(fe)
                        && expected_damage_against(b, uid, fi, &pri_p).0 < 14.0
                        && expected_damage_against(b, uid, fi, &punc).0 >= 16.0
                        && calc_hitchance(b, uid, fi, &punc) >= 48
                    {
                        execute_attack(b, uid, fi, &punc);
                        return 1;
                    }
                }
            }
        }
    }

    // 8. Attack best target currently in range!
    let pri = AttackProfile::primary_of(&a);
    let pri_eff_fat = a.active_skill_fat_cost(pri.fat_cost);
    let can_use_pri = (a.skills & (SK_PRIMARY_MELEE | SK_PRIMARY_RANGED)) != 0
        && a.disarm_turns == 0
        && a.ap >= pri.ap_cost
        && (!a.uses_fatigue() || a.fat + pri_eff_fat <= a.fat_max)
        && (!pri.is_ranged || (my_zoc == 0 && has_usable_ammo(&a)));
    // 8a-Pre. Reach-2 Polearm 1-hex zero-attack-loss AoE sidestep off an enemy Split/Reap ray before striking!
    if can_use_pri
        && !pri.is_ranged
        && !a.has_shield()
        && !a.is_chief()
        && pri.max_r >= 2
        && my_zoc == 0
        && !a.is_rooted()
        && a.ap >= pri.ap_cost + 2
    {
        let cur_aoe_p = enemy_aoe_reach2_exposure_penalty(b, uid, a.tile, &foes[..nf]);
        if cur_aoe_p >= 34.0 {
            let has_tgt_here = foes[..nf].iter().any(|&fi| {
                let fe = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, fe.tile);
                d >= pri.min_r && d <= pri.max_r && (b.map.levels[a.tile as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
            });
            if has_tgt_here {
                let rg_s = compute_reachable(b, uid, (a.ap - pri.ap_cost).min(4));
                let mut best_st: i16 = -1;
                let mut best_ssc = -1e9f32;
                for ri in 0..rg_s.n_reach {
                    let t = rg_s.reachable[ri];
                    let tu = t as usize;
                    if t == a.tile || rg_s.best_steps[tu] != 1 || zoc_count_at(b, t, side) > 0 {
                        continue;
                    }
                    if a.uses_fatigue() && a.fat + rg_s.best_fat[tu] + pri_eff_fat > a.fat_max {
                        continue;
                    }
                    let t_lvl_s = b.map.levels[tu];
                    let has_tgt_t = foes[..nf].iter().any(|&fi| {
                        let fe = &b.actors[fi];
                        if n_active_foes > 0 && fe.morale == MORALE_FLEEING {
                            return false;
                        }
                        let d = b.map.tile_dist(t, fe.tile);
                        d >= pri.min_r && d <= pri.max_r && (t_lvl_s - b.map.levels[fe.tile as usize]).abs() <= 1
                    });
                    if !has_tgt_t {
                        continue;
                    }
                    let (unact_s, _) = reach2_tile_turn_exposure(b, uid, t, &foes[..nf]);
                    if unact_s > 0 {
                        continue;
                    }
                    let dst_aoe_p = enemy_aoe_reach2_exposure_penalty(b, uid, t, &foes[..nf]);
                    if cur_aoe_p - dst_aoe_p < 25.0 {
                        continue;
                    }
                    let sc = (cur_aoe_p - dst_aoe_p) + (t_lvl_s as f32) * 6.0 - (rg_s.best_ap[tu] as f32) * 1.0;
                    if sc > best_ssc {
                        best_ssc = sc;
                        best_st = t;
                    }
                }
                if best_st >= 0 {
                    let bu = best_st as usize;
                    if move_actor(b, uid, best_st, rg_s.best_ap[bu], rg_s.best_fat[bu], rg_s.best_steps[bu]) {
                        return 1;
                    }
                }
            }
        }
    }
    if can_use_pri {
        let arm_breaker_s = is_armor_breaker_melee(&a);
        let any_unsh_or_hvt_in_rng = pri.is_ranged
            && foes[..nf].iter().any(|&fi| {
                let e = &b.actors[fi];
                if e.morale == MORALE_FLEEING {
                    return false;
                }
                let d = b.map.tile_dist(a.tile, e.tile);
                let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]) as i32;
                let max_r_eff = pri.max_r + dl.max(0);
                d >= pri.min_r
                    && d <= max_r_eff
                    && has_los(&b.map, a.tile, e.tile)
                    && (!e.has_shield() || e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0)
            });
        let mut best_ti: Option<usize> = None;
        let mut best_ev = -1e9f32;
        let mut riposte_vetoed_any_s = false;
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
            let (rip_veto_s, rip_pen_s) = riposte_counter_risk_rs(b, uid, fi, a.tile, &pri);
            if rip_veto_s {
                riposte_vetoed_any_s = true;
                continue;
            }
            let hc = calc_hitchance(b, uid, fi, &pri) as f32 * 0.01;
            let (ehp, earm) = expected_damage_against(b, uid, fi, &pri);
            let is_regen_injured = ((e.effects & EFF_UNHOLD_RACIAL) != 0 || (e.perks & PERK_PALE_REGEN) != 0) && e.hp < e.hp_max;
            let base_kill_pts = if regime == REGIME_ENEMY_AGGRO { 85.0 } else { 55.0 };
            let is_kill_s = ehp * 1.15 >= (e.hp as f32);
            let kill_b = if is_kill_s {
                base_kill_pts + if is_regen_injured { 45.0 } else { 0.0 }
            } else if is_regen_injured && ehp * 1.45 >= (e.hp as f32) {
                45.0
            } else {
                0.0
            };
            // Unhold/Troll regeneration suppression: strictly focus-fire an injured regenerative foe to prevent 15%/turn HP stall!
            let regen_focus_b = if is_regen_injured {
                (1.0 - e.hp_pct()) * 78.0 + 28.0
            } else {
                0.0
            };
            let hvt_m = if regime == REGIME_AGGRESSIVE_HVT && (e.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 { 1.45 } else { 1.0 };
            let net_m = if e.is_rooted() { 1.30 } else { 1.0 };
            let aggro_focus_b = if regime == REGIME_ENEMY_AGGRO {
                let wounded_b = (1.0 - e.hp_pct()) * 54.0;
                let cracked_b = if e.body_arm < 45 || e.head_arm < 35 { 24.0 } else { 0.0 };
                let soft_hvt_b = if e.is_ranged() || e.is_chief() || (e.flags & FL_HVT_CASTER) != 0 {
                    36.0
                } else if !e.has_shield() {
                    18.0
                } else {
                    0.0
                };
                // 2-tile polearms aggressively snipe exposed backliners / low-MDef targets behind shields!
                let pole_snipe_b = if !pri.is_ranged && pri.max_r >= 2 && (!e.has_shield() || e.hp_pct() < 0.72) {
                    36.0
                } else {
                    0.0
                };
                (wounded_b + cracked_b + soft_hvt_b + pole_snipe_b) * hc.max(0.25)
            } else {
                0.0
            };
            let ranged_hvt_b = if pri.is_ranged {
                let (_, _, adj) = ranged_snipe_adjust(&a, e, is_kill_s, any_unsh_or_hvt_in_rng);
                adj * hc.max(0.30)
            } else {
                0.0
            };
            let arm_break_b = if !pri.is_ranged && arm_breaker_s && e.morale != MORALE_FLEEING && (e.body_arm + e.head_arm) >= 180 {
                24.0 * hc.max(0.30)
            } else {
                0.0
            };
            let flee_pen = if n_active_foes > 0 && e.morale == MORALE_FLEEING && ehp < (e.hp as f32) {
                45.0
            } else {
                0.0
            };
            let focus_b = if living_tactics && is_side_focus_target(b, side, fi) {
                18.0 * hc.max(0.25)
            } else {
                0.0
            };
            let g83_crack_b = if (b.g83_tac_mask & 1) != 0 && regime != REGIME_ENEMY_AGGRO && a.faction == 1 {
                let is_crk = (e.body_arm_max > 50 && e.body_arm <= 55)
                    || (e.body_arm_max >= 130 && (e.body_arm as i32) * 100 <= (e.body_arm_max as i32) * 45);
                if is_crk {
                    (20.0 + if e.hp_pct() <= 0.80 && !e.is_stunned() { 10.0 } else { 0.0 }) * hc.max(0.25)
                } else {
                    0.0
                }
            } else {
                0.0
            };
            let ev = (ehp + earm * 0.32 + kill_b) * hc * hvt_m * net_m
                + enemy_threat_score(e) * 0.45
                + regen_focus_b * hc.max(0.25)
                + aggro_focus_b
                + ranged_hvt_b
                + arm_break_b
                + focus_b
                + g83_crack_b
                - flee_pen
                - rip_pen_s;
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
                    let aoe_rip_unsafe = adj_foes[..na].iter().any(|&efi| riposte_counter_risk_rs(b, uid, efi, a.tile, &p_aoe).0);
                    if !aoe_rip_unsafe {
                        if let Some((_, dm)) = a.find_skill_slot_with_meta(SSID_AOE_SWEEP) {
                            p_aoe.dmg_meta = dm;
                            p_aoe.no_hitchance = (dm & SDMG_NO_HITCHANCE) != 0;
                        }
                        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
                        execute_attack(b, uid, adj_foes[0], &p_aoe);
                        for &extra_fi in &adj_foes[1..na] {
                            if b.actors[uid].alive() && b.actors[extra_fi].alive() {
                                let mut p_free = p_aoe;
                                p_free.ap_cost = 0;
                                p_free.fat_cost = 0;
                                p_free.later_hit = true;
                                execute_attack(b, uid, extra_fi, &p_free);
                            }
                        }
                        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
                        if b.death_burst_defer_depth == 0 {
                            flush_pending_death_bursts(b);
                        }
                        return 1;
                    }
                }
            }
            execute_attack(b, uid, ti, &pri);
            return 1;
        }
        if my_zoc >= 1 && !pri.is_ranged && riposte_vetoed_any_s {
            // All reachable melee targets are active Riposte threats at unsafe hit chance:
            // raise Shieldwall if shielded & affordable, otherwise Wait (Phase 1) or cleanly Hold/Pass (Phase 2).
            let skip_sw_rip = adj_unhold_fling && my_zoc == 1 && (a.effects & EFF_INDOMITABLE) == 0;
            if !skip_sw_rip && a.has_shield() && (a.skills & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0
                && a.ap >= sw_ap_s && (!a.uses_fatigue() || a.fat + sw_fat_s <= a.fat_max)
            {
                b.actors[uid].ap -= sw_ap_s;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + sw_fat_s).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_SHIELDWALL;
                return 1;
            }
            if a.wait_spent == 0 && (a.perks & PERK_DECISIVE) == 0 && b.tq_head < b.tq_tail {
                return 2;
            }
            b.actors[uid].ap = 0;
            b.actors[uid].is_turn_done = 1;
            on_actor_turn_end(b, uid);
            return 0;
        }
    }

    // 9. Shieldwall / Spearwall aligned with Gen 84 Live-Replay Diff (#08/#09/#10/#11/#15):
    // - Never waste AP on Shieldwall in a 1v1 against an adjacent Unhold (SK_FLING_BACK strips Shieldwall)
    // - Enemy Ancient Undead & shielded frontline infantry proactively phalanx-Shieldwall when closing (min_ed <= 3)
    // - Player base_plan_a Spearwall uses exact 30 Fat and conservative R<=3 multi-foe trigger (eliminates 98/106 spam!)
    let skip_sw_vs_unhold = adj_unhold_fling && my_zoc == 1 && (a.effects & EFF_INDOMITABLE) == 0;
    let skip_sw_g83_eg = (b.g83_tac_mask & 4) != 0 && regime != REGIME_ENEMY_AGGRO && a.faction == 1
        && (nf <= 2 || (b.round >= 16 && nf <= 3)) && a.hp_pct() >= 0.48
        && a.uses_fatigue() && a.fat + sw_fat_s + 18 > a.fat_max;
    if !skip_sw_vs_unhold && !skip_sw_g83_eg && a.has_shield() && (a.skills & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0 && a.ap >= sw_ap_s && (!a.uses_fatigue() || a.fat + sw_fat_s <= a.fat_max) {
        let (sw_imm_m, sw_in_rng_s) = if a.side == 0 && my_zoc == 0 {
            shieldwall_precontact_threat(b, uid, &foes[..nf])
        } else {
            (false, 0)
        };
        let enemy_phalanx_sw = a.side == 1 && (
            ((a.flags & FL_SKELETON) != 0 && min_ed <= 4)
            || ((a.flags & FL_SKELETON) == 0
                && (my_zoc >= 1 || min_ed == 3 || (min_ed == 2 && a.ap < 2 + pri.ap_cost))
                && (!a.uses_fatigue() || a.fat + sw_fat_s + 12 <= a.fat_max))
        );
        let player_live_sw = a.side == 0 && (
            my_zoc >= 2
            || (my_zoc == 1 && (a.hp_pct() < 0.72 || a.ap < pri.ap_cost))
            || (my_zoc == 0
                && (sw_in_rng_s >= 3 || (b.round >= 2 && sw_imm_m && a.hp_pct() < 0.80))
                && (!a.uses_fatigue() || a.fat + sw_fat_s + 20 <= a.fat_max))
        );
        if enemy_phalanx_sw || player_live_sw || (a.side == 1 && my_zoc >= 1) {
            b.actors[uid].ap -= sw_ap_s;
            if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + sw_fat_s).min(b.actors[uid].fat_max); }
            b.actors[uid].used_skill = 1;
            b.actors[uid].effects |= EFF_SHIELDWALL;
            return 1;
        }
    }
    let (spw_ap, spw_fat) = a.slot_ap_fat(SSID_SPEARWALL, 4, 30);
    if (a.skills & SK_SPEARWALL) != 0 && (a.effects & EFF_SPEARWALL) == 0 && my_zoc == 0 && a.ap >= spw_ap
        && (!a.uses_fatigue() || a.fat + spw_fat <= a.fat_max)
    {
        let spw = evaluate_spearwall_potential_rs(b, uid);
        let spw_ok = if a.side == 0 {
            spw.valid_for_cand
                && b.round <= 3
                && min_ed >= 2
                && min_ed <= 3
                && (spw.unscreened_total >= 2
                    || (spw.engaged_allies_pre == 0 && spw.unscreened_dist2 >= 1 && spw.has_charger_or_beast_threat))
                && (!a.uses_fatigue() || a.fat + spw_fat + 10 <= a.fat_max)
        } else {
            spw.open_facing_hexes >= 1
                && spw.unscreened_total >= 1
                && (spw.engaged_allies_pre == 0 || spw.unscreened_dist2 >= 1 || spw.unscreened_charger_dist3 >= 1)
                && min_ed >= 2
                && min_ed <= 3
        };
        if spw_ok {
            b.actors[uid].ap -= spw_ap;
            if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + spw_fat).min(b.actors[uid].fat_max); }
            b.actors[uid].used_skill = 1;
            b.actors[uid].effects |= EFF_SPEARWALL;
            return 1;
        }
    }

    // 10. Disciplined R1 Wait + Gen 86 P1 #5 Pure-Melee Opening HoldLine + Gen 86.1 High-Ground Line Lock (`cand[0]` parity with live Plan A!)
    if b.round == 1 && a.wait_spent == 0 && my_zoc == 0 && min_ed >= 6 && (a.perks & PERK_DECISIVE) == 0
        && regime != REGIME_AGGRESSIVE_HVT && regime != REGIME_ENEMY_AGGRO && b.tq_head < b.tq_tail
    {
        return 2;
    }
    if a.side == 0 && !b.is_mirror && b.round <= 6 && my_zoc == 0 && !a.is_ranged()
        && regime != REGIME_AGGRESSIVE_HVT && regime != REGIME_ENEMY_AGGRO
    {
        let mut engaged_allies_r = 0usize;
        let mut n_ranged_allies_r = 0usize;
        let mut min_ally_lvl = 99i32;
        for j in 0..b.n_actors {
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && al.tile >= 0 {
                if al.is_ranged() { n_ranged_allies_r += 1; }
                if zoc_count_at(b, al.tile, side) >= 1 { engaged_allies_r += 1; }
                if !al.is_summon() {
                    min_ally_lvl = min_ally_lvl.min(b.map.levels[al.tile as usize] as i32);
                }
            }
        }
        // Gen 86.2: Include live foe elevation so 100% of allies climbing onto Level=1 above Level=0 foes keeps `min_ally_lvl == 0`!
        for &fi in &foes[..nf] {
            let fe = &b.actors[fi];
            if fe.tile >= 0 {
                min_ally_lvl = min_ally_lvl.min(b.map.levels[fe.tile as usize] as i32);
            }
        }
        if min_ally_lvl >= 99 { min_ally_lvl = 0; }
        let mut elev_tiles = [0i16; MAX_ACTORS];
        let mut n_elev_allies = 0usize;
        let mut elev_foe_d_sum = 0i32;
        for j in 0..b.n_actors {
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.tile >= 0 {
                if (b.map.levels[al.tile as usize] as i32) >= min_ally_lvl + 1 {
                    elev_tiles[n_elev_allies] = al.tile;
                    n_elev_allies += 1;
                    let mut ad = 99i32;
                    for &fi in &foes[..nf] { ad = ad.min(b.map.tile_dist(al.tile, b.actors[fi].tile)); }
                    elev_foe_d_sum += ad;
                }
            }
        }
        let mut n_flat_adv_melee = 0usize;
        if n_elev_allies >= 2 {
            let elev_avg_d_chk = elev_foe_d_sum / (n_elev_allies as i32);
            for j in 0..b.n_actors {
                let al = &b.actors[j];
                if al.alive() && !al.non_combatant() && al.side == side
                    && !al.is_summon() && !al.is_chief() && !al.is_ranged() && al.tile >= 0
                    && (b.map.levels[al.tile as usize] as i32) <= min_ally_lvl
                {
                    let mut ad = 99i32;
                    for &fi in &foes[..nf] { ad = ad.min(b.map.tile_dist(al.tile, b.actors[fi].tile)); }
                    if ad <= elev_avg_d_chk - 2 {
                        n_flat_adv_melee += 1;
                    }
                }
            }
        }
        let cur_lvl_h = b.map.levels[a.tile as usize] as i32;
        let holding_hg_def = n_elev_allies >= 2 && n_flat_adv_melee < 2 && engaged_allies_r == 0 && n_ranged_foes <= n_ranged_allies_r;
        // Case 1: Brother/Mentor already on elevated high ground holds ridge (never walks down onto flat ground in cand[0]!)
        if holding_hg_def && cur_lvl_h >= min_ally_lvl + 1 && min_ed > pri.max_r {
            if a.wait_spent == 0 && (a.perks & PERK_DECISIVE) == 0 && b.tq_head < b.tq_tail {
                return 2;
            }
            return 0;
        }
        // Case 2: Flat-ground brother protruding ahead of defended rear high ground regroups back onto/beside the ridge or holds!
        if holding_hg_def && cur_lvl_h <= min_ally_lvl && !a.is_chief() && min_ed >= 3 {
            let elev_avg_d = elev_foe_d_sum / (n_elev_allies as i32);
            let mut cur_dist_elev = 99i32;
            for k in 0..n_elev_allies {
                cur_dist_elev = cur_dist_elev.min(b.map.tile_dist(a.tile, elev_tiles[k]));
            }
            if !a.is_rooted() && a.ap >= 3 && (min_ed + 1 <= elev_avg_d || cur_dist_elev >= 2) {
                let rg_h = compute_reachable(b, uid, a.ap.min(6));
                let mut best_ht: i16 = -1;
                let mut best_hsc = 0.0f32;
                for ri in 0..rg_h.n_reach {
                    let t = rg_h.reachable[ri];
                    if t == a.tile || zoc_count_at(b, t, side) > 0 { continue; }
                    let tu = t as usize;
                    let tlvl = b.map.levels[tu] as i32;
                    if tlvl < cur_lvl_h { continue; }
                    let mut nm = 99i32;
                    for &fi in &foes[..nf] { nm = nm.min(b.map.tile_dist(t, b.actors[fi].tile)); }
                    let mut nd_elev = 99i32;
                    for k in 0..n_elev_allies { nd_elev = nd_elev.min(b.map.tile_dist(t, elev_tiles[k])); }
                    let climbs_hg = tlvl >= min_ally_lvl + 1;
                    if !climbs_hg && !(nd_elev < cur_dist_elev && nm > min_ed) { continue; }
                    let sc = if climbs_hg { 42.0 } else { 14.0 }
                        + ((cur_dist_elev - nd_elev) as f32) * 12.0
                        + ((nm - min_ed).max(0) as f32) * 5.0
                        - (rg_h.best_ap[tu] as f32) * 0.8;
                    if sc > best_hsc {
                        best_hsc = sc;
                        best_ht = t;
                    }
                }
                if best_ht >= 0 {
                    let bu = best_ht as usize;
                    if move_actor(b, uid, best_ht, rg_h.best_ap[bu], rg_h.best_fat[bu], rg_h.best_steps[bu]) {
                        return 1;
                    }
                }
            }
            if a.wait_spent == 0 && (a.perks & PERK_DECISIVE) == 0 && b.tq_head < b.tq_tail {
                return 2;
            }
            return 0;
        }
        // Case 3: Pure-melee pre-contact opening HoldLine (R1-R4); allow a crowded Lone Wolf to step out and activate +15%
        let lw_needs_space = (a.perks & PERK_LONE_WOLF) != 0 && !b.actor_lone_wolf_valid_pos(uid);
        if !a.is_chief() && !lw_needs_space && b.round <= 4 && min_ed >= 4 {
            let max_move_steps = ((a.ap - pri.ap_cost).max(0) / 2) as i32;
            let can_reach_and_hit = min_ed <= pri.max_r + max_move_steps;
            if n_ranged_foes <= n_ranged_allies_r && engaged_allies_r == 0 && !can_reach_and_hit && min_ed >= 5 {
                if a.wait_spent == 0 && (a.perks & PERK_DECISIVE) == 0 && b.tq_head < b.tq_tail {
                    return 2;
                }
                return 0;
            }
        }
    }

    // 10b. Turn-Order Sync Wait for unshielded Reach-2 Polearms / Bannermen (R1-R3 Phase 1):
    // Let slower heavy-armor Shieldbearers and unacted enemy frontliners move first instead of walking to unscreened dist == 2!
    let is_unsh_reach2_r = !a.has_shield() && !a.is_ranged() && !a.is_chief() && pri.max_r >= 2;
    if a.side == 0 && is_unsh_reach2_r && my_zoc == 0 && min_ed > pri.max_r
        && a.wait_spent == 0 && b.round <= 3 && (a.perks & PERK_DECISIVE) == 0 && b.tq_head < b.tq_tail
    {
        let mut has_unacted_shield_near = false;
        for j in 0..b.n_actors {
            if j == uid { continue; }
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && al.has_shield()
                && al.is_turn_done == 0 && al.tile >= 0 && b.map.tile_dist(a.tile, al.tile) <= 4
            {
                has_unacted_shield_near = true;
                break;
            }
        }
        let mut has_unacted_melee_near = false;
        for &fi in &foes[..nf] {
            let fe = &b.actors[fi];
            if !fe.is_ranged() && fe.has_zoc() && fe.morale != MORALE_FLEEING && fe.is_turn_done == 0
                && zoc_count_at(b, fe.tile, fe.side) == 0
            {
                let df = b.map.tile_dist(a.tile, fe.tile);
                if (2..=5).contains(&df) {
                    has_unacted_melee_near = true;
                    break;
                }
            }
        }
        if has_unacted_shield_near || has_unacted_melee_near {
            return 2;
        }
    }

    // 11. Tactical Movement (Chief safe-kite + melee/ranged movement with Rule #14 dz_melee/dz_ranged split + REGIME_ENEMY_AGGRO flanking/polearm snipe)
    if my_zoc == 0 && !a.is_rooted() && a.ap >= 2 {
        if a.is_chief() {
            // Keep Pale Mentor safely back at dist 5..7 behind front line, AND follow 2-3 hexes behind an advancing melee squad!
            if min_ed <= 4 {
                let rg = compute_reachable(b, uid, a.ap.min(6));
                let mut best_t: i16 = -1;
                let mut best_d = min_ed;
                for ri in 0..rg.n_reach {
                    let t = rg.reachable[ri];
                    if zoc_count_at(b, t, side) > 0 { continue; }
                    let mut nm = 99;
                    for &fi in &foes[..nf] { nm = nm.min(b.map.tile_dist(t, b.actors[fi].tile)); }
                    if nm > best_d && nm <= 8 {
                        best_d = nm;
                        best_t = t;
                    }
                }
                if best_t >= 0 {
                    let bu = best_t as usize;
                    if move_actor(b, uid, best_t, rg.best_ap[bu], rg.best_fat[bu], rg.best_steps[bu]) {
                        return 1;
                    }
                }
            } else if min_ed > 5 && a.ap >= 3 {
                // Gen 86.3: Follow advancing melee pack (strictly staying behind `front_melee_d + 1` and >= 5 from enemies).
                let mut all_melee: Vec<(i16, i32)> = Vec::new();
                let mut adv_melee: Vec<(i16, i32)> = Vec::new();
                let mut front_melee_d = 99i32;
                for j in 0..b.n_actors {
                    if j == uid { continue; }
                    let al = &b.actors[j];
                    if al.alive() && !al.non_combatant() && al.side == side
                        && !al.is_summon() && !al.is_chief() && !al.is_ranged() && al.tile >= 0
                    {
                        let mut ad = 99i32;
                        for &fi in &foes[..nf] { ad = ad.min(b.map.tile_dist(al.tile, b.actors[fi].tile)); }
                        front_melee_d = front_melee_d.min(ad);
                        all_melee.push((al.tile, ad));
                        if b.map.tile_dist(a.tile, al.tile) >= 3 && ad <= min_ed - 2 {
                            adv_melee.push((al.tile, ad));
                        }
                    }
                }
                let pack = if adv_melee.len() >= 2 { &adv_melee } else { &all_melee };
                if !pack.is_empty() && front_melee_d < 99 && min_ed >= front_melee_d + 2 {
                    let mut sx = 0.0f32;
                    let mut sy = 0.0f32;
                    for &(pt, _) in pack {
                        sx += b.map.pos_x[pt as usize] as f32;
                        sy += b.map.pos_y[pt as usize] as f32;
                    }
                    let cx = sx / (pack.len() as f32);
                    let cy = sy / (pack.len() as f32);
                    let mut pack_tile: i16 = -1;
                    let mut best_sq = 1e9f32;
                    for &(pt, _) in pack {
                        let dx = b.map.pos_x[pt as usize] as f32 - cx;
                        let dy = b.map.pos_y[pt as usize] as f32 - cy;
                        let d2 = dx * dx + dy * dy;
                        if d2 < best_sq {
                            best_sq = d2;
                            pack_tile = pt;
                        }
                    }
                    let trig_d = if adv_melee.len() >= 2 { 3 } else { 4 };
                    let cur_pack_d = if pack_tile >= 0 { b.map.tile_dist(a.tile, pack_tile) } else { 0 };
                    if pack_tile >= 0 && cur_pack_d >= trig_d {
                        let rg = compute_reachable(b, uid, a.ap.min(8));
                        let mut best_t: i16 = -1;
                        let mut best_sc = 0.0f32;
                        let min_safe_ed = 5.max(front_melee_d + 1);
                        for ri in 0..rg.n_reach {
                            let t = rg.reachable[ri];
                            if t == a.tile || zoc_count_at(b, t, side) > 0 { continue; }
                            let tu = t as usize;
                            let nd_pack = b.map.tile_dist(t, pack_tile);
                            if nd_pack >= cur_pack_d { continue; }
                            let mut nm = 99i32;
                            for &fi in &foes[..nf] { nm = nm.min(b.map.tile_dist(t, b.actors[fi].tile)); }
                            if nm < min_safe_ed { continue; }
                            let sc = ((cur_pack_d - nd_pack) as f32) * 14.0
                                + if nd_pack >= 2 { 4.0 } else { 0.0 }
                                + (b.map.levels[tu] as f32) * 2.0
                                - (rg.best_ap[tu] as f32) * 0.5;
                            if sc > best_sc {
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
                }
            }
        } else {
            let all_flee_unreach_s = n_active_foes == 0
                && foes[..nf].iter().all(|&fi| is_unreachable_fleeing_foe(b, uid, fi));
            if all_flee_unreach_s {
                return 0;
            }
            let rg = compute_reachable(b, uid, a.ap);
            let mut best_t: i16 = -1;
            let mut best_sc = -1e9f32;
            let ideal = a.ideal_range.max(1) as i32;
            let cur_lvl = b.map.levels[a.tile as usize] as i32;
            let mut engaged_allies_m = 0usize;
            for j in 0..b.n_actors {
                let al = &b.actors[j];
                if al.alive() && !al.non_combatant() && al.side == side && !al.is_ranged() && !al.is_chief() && al.tile >= 0
                    && zoc_count_at(b, al.tile, side) > 0
                {
                    engaged_allies_m += 1;
                }
            }
            let mut cur_open_ed = 99i32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                if (n_active_foes > 0 && fe.morale == MORALE_FLEEING)
                    || (n_active_foes == 0 && is_unreachable_fleeing_foe(b, uid, fi))
                {
                    continue;
                }
                let has_open_nb = (0..6).any(|d0| {
                    let nb = b.map.neighbors[fe.tile as usize][d0];
                    nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                        && (b.map.levels[nb as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
                });
                if has_open_nb {
                    cur_open_ed = cur_open_ed.min(b.map.tile_dist(a.tile, fe.tile));
                }
            }
            let rear_hill_out_of_reach = !a.is_ranged() && !a.is_chief() && (engaged_allies_m > 0 || b.round >= 3) && min_ed > ideal;
            let cur_lw_b = if (a.perks & PERK_LONE_WOLF) != 0 {
                if b.actor_lone_wolf_valid_pos(uid) { 18.0 } else { -18.0 }
            } else if b.tile_breaks_allied_lone_wolf(uid, a.tile) {
                -18.0
            } else {
                0.0
            };
            let cur_aoe_r = if is_unsh_reach2_r {
                enemy_aoe_reach2_exposure_penalty(b, uid, a.tile, &foes[..nf])
            } else {
                0.0
            };
            let cur_lvl_term = if rear_hill_out_of_reach { 0.0 } else { (cur_lvl as f32) * 8.0 };
            let cur_score = -((min_ed - ideal).abs() as f32) * 10.0 + cur_lvl_term + cur_lw_b - cur_aoe_r;
            let is_aggro = regime == REGIME_ENEMY_AGGRO;
            let (anc_tile_m, anc_cnt_m, _) = melee_formation_anchor_tile(b, uid, side);
            let cur_anc_d_m = if anc_tile_m >= 0 { b.map.tile_dist(a.tile, anc_tile_m) } else { 0 };
            let arm_breaker_m = is_armor_breaker_melee(&a);

            for ri in 0..rg.n_reach {
                let t = rg.reachable[ri];
                let tu = t as usize;
                let ap_left = a.ap - rg.best_ap[tu];
                // Split adjacent hostiles into melee ZoC (`dz_melee`) vs ranged targets (`dz_ranged`) per Rule #14!
                let mut dz_melee = 0i32;
                let mut dz_ranged = 0i32;
                let mut adj_soft_or_wounded = 0i32;
                for d in 0..6 {
                    let nb = b.map.neighbors[tu][d];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let eu = b.occ_actor[nb as usize] as usize;
                        let ea = &b.actors[eu];
                        if ea.alive() && ea.side != side {
                            if n_active_foes > 0 && ea.morale == MORALE_FLEEING {
                                continue;
                            }
                            if ea.is_ranged() || (ea.flags & FL_HVT_CASTER) != 0 || ea.is_chief() {
                                dz_ranged += 1;
                                adj_soft_or_wounded += 1;
                            } else if ea.has_zoc() {
                                dz_melee += 1;
                                if !ea.has_shield() || ea.hp_pct() < 0.65 || ea.body_arm < 45 {
                                    adj_soft_or_wounded += 1;
                                }
                            }
                        }
                    }
                }
                let dz_tot = dz_melee + dz_ranged;
                if a.is_ranged() && dz_tot > 0 {
                    continue;
                }
                if !a.has_shield() && dz_melee >= if is_aggro { 4 } else { 3 } {
                    continue;
                }
                let mut nm = 99i32;
                let mut dst_open_ed = 99i32;
                let mut can_hit_after = false;
                let mut can_snipe_soft_after = false;
                let mut hits_heavy_arm_melee = false;
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    if (n_active_foes > 0 && fe.morale == MORALE_FLEEING)
                        || (n_active_foes == 0 && is_unreachable_fleeing_foe(b, uid, fi))
                    {
                        continue;
                    }
                    let d = b.map.tile_dist(t, fe.tile);
                    if d < nm { nm = d; }
                    if rear_hill_out_of_reach && cur_open_ed < 99 {
                        let has_open_nb = (0..6).any(|d0| {
                            let nb = b.map.neighbors[fe.tile as usize][d0];
                            nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                                && (b.map.levels[nb as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
                        });
                        if has_open_nb && d < dst_open_ed {
                            dst_open_ed = d;
                        }
                    }
                    if ap_left >= pri.ap_cost && d >= pri.min_r && d <= pri.max_r {
                        can_hit_after = true;
                        if !fe.has_shield() || fe.hp_pct() < 0.70 || fe.is_ranged() || fe.is_chief() || fe.body_arm < 45 {
                            can_snipe_soft_after = true;
                        }
                        if !fe.is_ranged() && (fe.body_arm + fe.head_arm) >= 200 {
                            hits_heavy_arm_melee = true;
                        }
                    }
                }
                let mut reach2_exp_pen = 0.0f32;
                if is_unsh_reach2_r {
                    if dz_melee > 0 && !(can_hit_after && adj_soft_or_wounded > 0 && nf <= 3) {
                        continue;
                    }
                    let (unact2, pend2) = reach2_tile_turn_exposure(b, uid, t, &foes[..nf]);
                    if !can_hit_after && pend2 > 0 {
                        continue;
                    }
                    if unact2 > 0 {
                        reach2_exp_pen = (unact2 as f32) * 36.0;
                    } else if pend2 > 0 {
                        reach2_exp_pen = (pend2 as f32) * 14.0;
                    }
                    reach2_exp_pen += enemy_aoe_reach2_exposure_penalty(b, uid, t, &foes[..nf]);
                }
                let lvl_b = (b.map.levels[tu] as f32) * if rear_hill_out_of_reach && !can_hit_after && nm > ideal { 2.0 } else { 8.0 };
                let open_flank_b = if rear_hill_out_of_reach && cur_open_ed < 99 && dst_open_ed < 99 {
                    ((cur_open_ed - dst_open_ed) as f32) * 7.0
                } else {
                    0.0
                };
                let hit_b = if can_hit_after { if is_aggro { 38.0 } else { 32.0 } } else { 0.0 };
                let zoc_pen = if a.has_shield() {
                    (dz_melee as f32) * 3.0
                } else if is_aggro {
                    (dz_melee as f32) * 7.5
                } else {
                    (dz_melee as f32) * 11.0
                };
                let flank_b = if !a.is_ranged() && dz_ranged > 0 && dz_melee <= if is_aggro { 2 } else { 1 }
                    && !(arm_breaker_m && has_engaged_heavy_armor_foe)
                {
                    (dz_ranged as f32) * if is_aggro { 32.0 } else { 18.0 }
                } else {
                    0.0
                };
                let arm_breaker_pos_b = if arm_breaker_m && hits_heavy_arm_melee { 28.0 } else { 0.0 };
                let coh_pen_m = if !a.is_ranged() && !a.is_chief() && (a.perks & PERK_LONE_WOLF) == 0 && anc_cnt_m >= 2 {
                    let dst_anc_d = b.map.tile_dist(t, anc_tile_m);
                    let cap_d = cur_anc_d_m.max(4);
                    if dst_anc_d > cap_d { ((dst_anc_d - cap_d) as f32) * 14.0 } else { 0.0 }
                } else {
                    0.0
                };
                // Aggressive Reforged flankers press wounded/unshielded targets; 2-tile polearms hunt safe 2nd-row snipe tiles!
                let aggro_pos_b = if is_aggro && !a.is_ranged() {
                    let mut bonus = 0.0f32;
                    if pri.max_r >= 2 && dz_melee == 0 && can_snipe_soft_after {
                        bonus += 38.0;
                    } else if can_hit_after && adj_soft_or_wounded > 0 && dz_melee <= 2 {
                        bonus += (adj_soft_or_wounded as f32) * 16.0;
                    }
                    bonus
                } else {
                    0.0
                };
                let open_step_penalty = if living_tactics && a.perks & PERK_DODGE != 0 && !a.has_shield() {
                    if dz_melee >= 2 {
                        let free = b.map.neighbors[tu].iter().filter(|&&n| {
                            n >= 0 && b.map.static_blocked[n as usize] == 0
                                && (b.occ_actor[n as usize] < 0 || n == a.tile)
                        }).take(3).count();
                        12.0 * (3 - free).min(2) as f32
                    } else {
                        let free_or_ally = b.map.neighbors[tu].iter().filter(|&&n| {
                            n >= 0 && b.map.static_blocked[n as usize] == 0 && (
                                b.occ_actor[n as usize] < 0 || n == a.tile || b.actors[b.occ_actor[n as usize] as usize].side == side
                            )
                        }).take(3).count();
                        10.0 * (3 - free_or_ally) as f32
                    }
                } else { 0.0 };
                let lw_tile_b = if (a.perks & PERK_LONE_WOLF) != 0 {
                    if b.tile_satisfies_own_lone_wolf(uid, t) { 18.0 } else { -18.0 }
                } else if b.tile_breaks_allied_lone_wolf(uid, t) {
                    -20.0
                } else {
                    0.0
                };
                let sc = -((nm - ideal).abs() as f32) * 10.0 + lvl_b + open_flank_b + hit_b + flank_b + arm_breaker_pos_b + aggro_pos_b + lw_tile_b
                    - zoc_pen - coh_pen_m - reach2_exp_pen - open_step_penalty - (rg.best_ap[tu] as f32) * 0.5;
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
    }

    // 12. Berserk post-kill Adrenaline follow-up (legal 1 AP!)
    let adr_fat = a.active_skill_fat_cost(20);
    if a.berserk_spent != 0 && (a.skills & SK_ADRENALINE) != 0 && (a.effects & EFF_ADRENALINE) == 0 && a.ap >= 1 && (!a.uses_fatigue() || a.fat + adr_fat <= a.fat_max) {
        b.actors[uid].ap -= 1;
        if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + adr_fat).min(b.actors[uid].fat_max); }
        b.actors[uid].used_skill = 1;
        b.actors[uid].effects |= EFF_ADRENALINE;
        return 1;
    }

    // 13. Reforged `perk.rf_second_wind`: Wait to recover AP up to `min(4, max_ap)` even when last in turn order.
    if b.actors[uid].can_second_wind_wait() {
        return 2;
    }

    0
}

/// Insert candidate into `alts`, deduplicating by `(kind, dest_tile, target_uid)` and keeping highest `prio_q`.
#[inline]
fn push_cand_dedup(alts: &mut Vec<CandidateAction>, cand: CandidateAction) {
    for existing in alts.iter_mut() {
        if existing.kind == cand.kind && existing.dest_tile == cand.dest_tile && existing.target_uid == cand.target_uid {
            if cand.prio_q > existing.prio_q {
                existing.prio_q = cand.prio_q;
            }
            return;
        }
    }
    alts.push(cand);
}

/// Sort scored `(score, target_uid)` pairs descending and push up to `cap` candidates with stepped priority.
fn push_top_targets(
    alts: &mut Vec<CandidateAction>,
    items: &mut Vec<(f32, i16)>,
    cap: usize,
    kind: u8,
    dest_tile: i16,
    base_prio: i16,
    step_drop: i16,
) {
    items.sort_by(|x, y| {
        y.0.partial_cmp(&x.0)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then(x.1.cmp(&y.1))
    });
    for (idx, &(_, tgt)) in items.iter().take(cap).enumerate() {
        let p = base_prio - (idx as i16) * step_drop;
        push_cand_dedup(alts, CandidateAction { kind, dest_tile, target_uid: tgt, prio_q: p });
    }
}

/// Sort scored `(score, tile)` pairs descending and push up to `cap` distinct tile candidates.
fn push_top_tiles(
    alts: &mut Vec<CandidateAction>,
    items: &mut Vec<(f32, i16)>,
    cap: usize,
    kind: u8,
    base_prio: i16,
    step_drop: i16,
) {
    items.sort_by(|x, y| {
        y.0.partial_cmp(&x.0)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then(x.1.cmp(&y.1))
    });
    for (idx, &(_, tile)) in items.iter().take(cap).enumerate() {
        let p = base_prio - (idx as i16) * step_drop;
        push_cand_dedup(alts, CandidateAction { kind, dest_tile: tile, target_uid: -1, prio_q: p });
    }
}

/// Generate up to `max_k` strictly Reforged-0.9.3-legal atomic candidates at a decision node.
/// Gen 79 Phase 1: supports `K <= 12` root multi-target / multi-tile competition AND `K = 5` diverse internal nodes.
pub fn generate_candidates_rs(b: &FlatBattleState, uid: usize, max_k: usize) -> Vec<CandidateAction> {
    let mut out = Vec::with_capacity(max_k.max(4));
    let a = b.actors[uid];
    out.push(CandidateAction { kind: 0, dest_tile: a.tile, target_uid: -1, prio_q: 1000 });
    if !a.alive() || a.tile < 0 {
        return out;
    }
    let has_0ap_ps_c = (a.passing_step_ready != 0
        && (a.skills & SK_PASSING_STEP) != 0
        && !a.is_rooted()
        && !a.has_shield())
        || ((a.tac_abil_mask & TAC_RF_GAIN_GROUND) != 0 && a.n_gain_ground_tiles > 0 && !a.is_rooted());
    if a.ap < 2 && !has_0ap_ps_c {
        if a.can_second_wind_wait() && out.len() < max_k {
            out.push(CandidateAction { kind: 1, dest_tile: a.tile, target_uid: -1, prio_q: 94 });
        }
        return out;
    }
    let side = a.side;
    let my_zoc = zoc_count_at(b, a.tile, side);
    let mut alts = Vec::with_capacity(28);

    // Collect living visible enemies once
    let mut foes = [0usize; MAX_ACTORS];
    let mut nf = 0usize;
    let mut n_active_foes = 0usize;
    let mut has_necro = false;
    let mut n_ranged_foes = 0i32;
    let mut has_active_heavy_melee_foe = false;
    for i in 0..b.n_actors {
        let e = &b.actors[i];
        if e.alive() && !e.non_combatant() && !e.is_immobile_mortar() && e.side != side && e.tile >= 0 {
            foes[nf] = i;
            nf += 1;
            if (e.skills & SK_RAISE_UNDEAD) != 0 { has_necro = true; }
            if e.morale != MORALE_FLEEING {
                n_active_foes += 1;
                if e.is_ranged() {
                    n_ranged_foes += 1;
                } else if (e.body_arm + e.head_arm) >= 220 {
                    has_active_heavy_melee_foe = true;
                }
            }
        }
    }
    if nf == 0 {
        return out;
    }
    let has_undead_foe = foes[..nf].iter().any(|&fi| b.actors[fi].is_undead());
    let all_flee_unreach = n_active_foes == 0
        && foes[..nf].iter().all(|&fi| is_unreachable_fleeing_foe(b, uid, fi));
    if all_flee_unreach && my_zoc == 0 {
        let pri_chk = AttackProfile::primary_of(&a);
        let has_shot_now = a.is_ranged()
            && has_usable_ammo(&a)
            && foes[..nf].iter().any(|&fi| {
                let fe = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, fe.tile);
                let dl = ((b.map.levels[a.tile as usize] - b.map.levels[fe.tile as usize]) as i32).max(0);
                d >= pri_chk.min_r && d <= pri_chk.max_r + dl && has_los(&b.map, a.tile, fe.tile)
            });
        if !has_shot_now {
            push_cand_dedup(&mut alts, CandidateAction { kind: HOLD_PASS_KIND, dest_tile: a.tile, target_uid: -1, prio_q: 96 });
        }
    }

    // === A. Pale Sovereign Mentor Atomic Spell Forks (Kinds 24..31, Multi-Target/Multi-Tile!) ===
    if a.is_pale_mentor() {
        // 24. Summon Skeleton/Zombie on Top-2 distinct adjacent open tiles (frontline screen vs flank/cover)
        let (ps_ap_c, ps_fat_c) = a.slot_ap_fat(SSID_PALE_SUMMON, 4, 0);
        if b.n_actors < MAX_ACTORS && a.ap >= ps_ap_c && (!a.uses_fatigue() || a.fat + ps_fat_c <= a.fat_max)
            && (((a.skills & SK_SUMMON_SKEL) != 0 && b.skel_free > 0) || ((a.skills & SK_SUMMON_ZOMBIE) != 0 && b.zombie_free > 0))
        {
            let mut st_items: Vec<(f32, i16)> = Vec::with_capacity(6);
            for d in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][d];
                if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                    let mut nd = 99i32;
                    for &fi in &foes[..nf] { nd = nd.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                    let sc = -(nd as f32) * 10.0 + (b.map.levels[nb as usize] as f32) * 3.0;
                    st_items.push((sc, nb));
                }
            }
            push_top_tiles(&mut alts, &mut st_items, 2, 24, 98, 9);
        }
        // 25. Raise Undead on Top-2 highest-value unoccupied corpses (supports BOTH local `SK_BGP_RAISE` & vanilla `SK_RAISE_UNDEAD`)
        if ((a.skills & SK_BGP_RAISE) != 0 || (a.skills & SK_RAISE_UNDEAD) != 0) && b.n_actors < MAX_ACTORS {
            let is_bgp = (a.skills & SK_BGP_RAISE) != 0;
            let (r_ap, r_fat, r_rng) = if is_bgp {
                (a.raise_ap as i16, a.active_skill_fat_cost(a.raise_fat as i16), a.raise_range as i32)
            } else {
                (5i16, a.active_skill_fat_cost(20), 9i32)
            };
            if a.ap >= r_ap && (!a.uses_fatigue() || a.fat + r_fat <= a.fat_max) {
                let mut rt_items: Vec<(f32, i16)> = Vec::new();
                for t in 0..b.map.n_tiles {
                    if (b.corpse_tile[t] & CORPSE_PRESENT) != 0 && (b.corpse_tile[t] & CORPSE_GUARD) == 0 && b.occ_actor[t] < 0 && b.map.tile_dist(a.tile, t as i16) <= r_rng {
                        let shot_b = if (b.corpse_tile[t] & CORPSE_PALE_SHOT) != 0 { 120.0 } else { 0.0 };
                        let deny_b = if (b.corpse_tile[t] & (CORPSE_SELF_RES | CORPSE_HIGH_WEP)) != 0 { 90.0 } else { 0.0 };
                        let q = (b.corpse_max_hp[t] as f32) + (b.corpse_armor[t] as f32) * 0.5 + shot_b + deny_b;
                        rt_items.push((q, t as i16));
                    }
                }
                push_top_tiles(&mut alts, &mut rt_items, 2, 25, 94, 8);
            }
        }
        // 26. Corpse Explosion on Top-3 enemy-adjacent corpses (exact `bgp_corpse_explosion_skill.nut`: occupied corpse allowed, zero friendly fire!)
        let (ce_ap_c, ce_fat_c) = a.slot_ap_fat(SSID_CORPSE_EXPLOSION, 4, 12);
        let (ce_rmin_c, ce_rmax_c) = a.slot_range(SSID_CORPSE_EXPLOSION, 1, 6);
        if (a.skills & SK_CORPSE_EXP) != 0 && a.ap >= ce_ap_c && (!a.uses_fatigue() || a.fat + ce_fat_c <= a.fat_max) {
            let w_c = if a.will > 0 { a.will as f32 } else { (a.brav as f32 - 20.0).max(0.0) };
            let mut ce_items: Vec<(f32, i16)> = Vec::new();
            for t in 0..b.map.n_tiles {
                let td = b.map.tile_dist(a.tile, t as i16);
                if (b.corpse_tile[t] & CORPSE_PRESENT) != 0 && td >= ce_rmin_c && td <= ce_rmax_c {
                    let mut eh = 0;
                    for i in 0..b.n_actors {
                        if b.actors[i].alive() && !b.actors[i].non_combatant() && b.actors[i].side != side
                            && b.map.tile_dist(t as i16, b.actors[i].tile) <= 1
                        {
                            eh += 1;
                        }
                    }
                    if eh >= 1 {
                        let deny_b = if (b.corpse_tile[t] & (CORPSE_SELF_RES | CORPSE_HIGH_WEP)) != 0 { 45.0 } else { 0.0 };
                        let est_b = (b.corpse_max_hp[t].max(1) as f32) * (0.20 + w_c * 0.0025)
                            + (b.corpse_armor[t].max(0) as f32) * 0.25;
                        let v = (eh as f32) * est_b + deny_b;
                        ce_items.push((v, t as i16));
                    }
                }
            }
            push_top_tiles(&mut alts, &mut ce_items, 3, 26, 97, 7);
        }
        // 27. Curse of Ages (Gen 88 #18: 6/24 [5/18], r=1..7 [8], 7-hex AoE cluster value, refreshable)
        let (cu_ap_c, cu_fat_c) = a.slot_ap_fat(SSID_CURSE_AGES, 6, 24);
        let (cu_rmin_c, cu_rmax_c) = a.slot_range(SSID_CURSE_AGES, 1, 7);
        if (a.skills & SK_CURSE_AGES) != 0 && !a.is_live_slot_root_unusable(SSID_CURSE_AGES) && a.ap >= cu_ap_c && (!a.uses_fatigue() || a.fat + cu_fat_c <= a.fat_max) {
            let mut cu_items: Vec<(f32, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if d >= cu_rmin_c && d <= cu_rmax_c {
                    let mut cl_sc = 0.0f32;
                    for &fj in &foes[..nf] {
                        let ej = &b.actors[fj];
                        if b.map.tile_dist(e.tile, ej.tile) <= 1 {
                            let fm = if ej.curse_turns == 0 { 1.0 } else if ej.curse_turns <= 1 { 0.50 } else { 0.15 };
                            cl_sc += (enemy_threat_score(ej) + 12.0) * fm;
                        }
                    }
                    if cl_sc > 0.0 {
                        cu_items.push((cl_sc, fi as i16));
                    }
                }
            }
            push_top_targets(&mut alts, &mut cu_items, 2, 27, a.tile, 91, 9);
        }
        // 28. Pale Weaken: the same costs and range as the standard policy.
        if can_cast_weaken(&a, b.round) {
            let mut targets: Vec<_> = foes[..nf].iter().copied()
                .map(|fi| (weaken_target_score(b, uid, fi), fi))
                .filter(|&(score, _)| score > 0.0)
                .collect();
            targets.sort_by(|x, y| y.0.total_cmp(&x.0).then(x.1.cmp(&y.1)));
            for (index, &(_, target)) in targets.iter().take(2).enumerate() {
                push_cand_dedup(&mut alts, CandidateAction {
                    kind: 28, dest_tile: a.tile, target_uid: target as i16, prio_q: 98 - index as i16 * 9,
                });
            }
        }
        // 29. Necro Infusion (Gen 88 #19: 4/12 [3/9], r=1..8, heal+fat restore, refreshable)
        let (inf_ap_c, inf_fat_c) = a.slot_ap_fat(SSID_NECRO_INFUSION, 4, 12);
        let (inf_rmin_c, inf_rmax_c) = a.slot_range(SSID_NECRO_INFUSION, 1, 8);
        if (a.skills & SK_INFUSE) != 0 && !a.is_live_slot_root_unusable(SSID_NECRO_INFUSION) && a.ap >= inf_ap_c && (!a.uses_fatigue() || a.fat + inf_fat_c <= a.fat_max) {
            let mut iu_items: Vec<(f32, i16)> = Vec::new();
            for i in 0..b.n_actors {
                let al = &b.actors[i];
                let d = b.map.tile_dist(a.tile, al.tile);
                let fresh = al.infusion_turns == 0 && (al.effects & EFF_INFUSED) == 0;
                let need_refresh = al.hp < al.hp_max || (al.uses_fatigue() && al.fat >= 20) || al.infusion_turns <= 1;
                if al.alive() && al.side == side && al.is_undead() && (!al.is_summon() || al.hp_max >= 110) && (fresh || need_refresh) && d >= inf_rmin_c && d <= inf_rmax_c {
                    let heal_b = if al.hp < al.hp_max { (1.0 - al.hp_pct()) * 45.0 } else { 0.0 };
                    let s = if fresh {
                        0.5 * ((al.dmg_min + al.dmg_max) as f32)
                            + if al.is_2h() { 30.0 } else { 0.0 }
                            + if al.is_lich() { 25.0 } else { 0.0 }
                            + if al.has_shield() && (al.skills & SK_SHIELD_BASH) != 0 { 18.0 } else { 0.0 }
                            + if al.is_turn_done == 0 { 25.0 } else { 0.0 }
                            + heal_b
                    } else {
                        heal_b + if al.uses_fatigue() && al.fat >= 25 { 18.0 } else { 8.0 }
                    };
                    iu_items.push((s, i as i16));
                }
            }
            push_top_targets(&mut alts, &mut iu_items, 2, 29, a.tile, 92, 9);
        }
        // 80/81/82. Pale Soul Strike, Soul Chain, and Soul Bind in Mentor pool
        if (a.skills & SK_PALE_SOUL_STRIKE) != 0 && a.disarm_turns == 0 && !a.is_live_slot_root_unusable(SSID_PALE_SOUL_STRIKE) {
            let (ss_ap_c, ss_fat_c) = a.slot_ap_fat(SSID_PALE_SOUL_STRIKE, 6, 16);
            let (ss_rmin_c, ss_rmax_c) = a.slot_range(SSID_PALE_SOUL_STRIKE, 1, 2);
            if a.ap >= ss_ap_c && (!a.uses_fatigue() || a.fat + ss_fat_c <= a.fat_max) {
                let mut ss_items: Vec<(f32, i16)> = Vec::new();
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if d >= ss_rmin_c && d <= ss_rmax_c && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 {
                        ss_items.push((enemy_threat_score(e) + if e.prey_turns == 0 { 25.0 } else { 0.0 }, fi as i16));
                    }
                }
                push_top_targets(&mut alts, &mut ss_items, 2, PALE_SOUL_STRIKE_KIND, a.tile, 92, 8);
            }
        }
        if (a.skills & SK_PALE_SOUL_CHAIN) != 0 && b.soul_chain_avail != 0 && b.soul_chain_marked_uid < 0 && !a.is_live_slot_root_unusable(SSID_PALE_SOUL_CHAIN) {
            let (sc_ap_c, sc_fat_c) = a.slot_ap_fat(SSID_PALE_SOUL_CHAIN, 4, 16);
            let (sc_rmin_c, sc_rmax_c) = a.slot_range(SSID_PALE_SOUL_CHAIN, 1, 6);
            let thr = if b.soul_chain_thr > 0 { b.soul_chain_thr as i32 } else { 30 };
            if a.ap >= sc_ap_c && (!a.uses_fatigue() || a.fat + sc_fat_c <= a.fat_max) {
                let mut sc_items: Vec<(f32, i16)> = Vec::new();
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (e.flags2 & FL2_SOUL_COLLECTIBLE) != 0 && d >= sc_rmin_c && d <= sc_rmax_c && (e.hp as i32) * 100 <= (e.hp_max.max(1) as i32) * thr {
                        sc_items.push((enemy_threat_score(e) + 40.0, fi as i16));
                    }
                }
                push_top_targets(&mut alts, &mut sc_items, 2, PALE_SOUL_CHAIN_KIND, a.tile, 95, 8);
            }
        }
        if (a.skills & SK_PALE_SOUL_BIND) != 0 && b.soul_bind_avail != 0 && b.soul_bind_used == 0 && b.n_actors < MAX_ACTORS && !a.is_live_slot_root_unusable(SSID_PALE_SOUL_BIND) {
            let (sb_ap_c, sb_fat_c) = a.slot_ap_fat(SSID_PALE_SOUL_BIND, 4, 20);
            let (sb_rmin_c, sb_rmax_c) = a.slot_range(SSID_PALE_SOUL_BIND, 1, 99);
            if a.ap >= sb_ap_c && (!a.uses_fatigue() || a.fat + sb_fat_c <= a.fat_max) {
                let mut sb_items: Vec<(f32, i16)> = Vec::new();
                for t in 0..b.map.n_tiles {
                    let cf = b.corpse_tile[t];
                    let d = b.map.tile_dist(a.tile, t as i16);
                    if (cf & CORPSE_PRESENT) != 0 && (cf & CORPSE_GUARD) == 0 && (cf & CORPSE_SOULBIND) != 0 && b.occ_actor[t] < 0 && d >= sb_rmin_c && d <= sb_rmax_c {
                        sb_items.push(((b.corpse_max_hp[t] as f32) + (b.corpse_armor[t] as f32), t as i16));
                    }
                }
                push_top_tiles(&mut alts, &mut sb_items, 2, PALE_SOUL_BIND_KIND, 96, 8);
            }
        }
        // 30. Possess Undead on Top-2 eligible undead allies (exact per-actor possess_ap/fat/range!)
        let pos_ap_c = (a.possess_ap as i16).clamp(1, 9);
        let pos_fat_c = a.active_skill_fat_cost((a.possess_fat as i16).max(0));
        let pos_rng_c = (a.possess_range as i32).max(1);
        if (a.skills & SK_POSSESS) != 0 && a.ap >= pos_ap_c && (!a.uses_fatigue() || a.fat + pos_fat_c <= a.fat_max) {
            let mut pu_items: Vec<(f32, i16)> = Vec::new();
            for i in 0..b.n_actors {
                let al = &b.actors[i];
                if i != uid && al.alive() && al.side == side && al.is_undead() && al.possessed_turns == 0 && b.map.tile_dist(a.tile, al.tile) <= pos_rng_c {
                    let s = 0.5 * ((al.dmg_min + al.dmg_max) as f32) + if al.is_lich() { 30.0 } else { 0.0 } + if al.is_turn_done == 0 { 18.0 } else { 0.0 };
                    pu_items.push((s, i as i16));
                }
            }
            push_top_targets(&mut alts, &mut pu_items, 2, 30, a.tile, 89, 9);
        }
        // 31. Flesh Reforge Bone/Tendon grafting on Top-2 permanent undead allies with adjacent corpse (exact per-actor reforge_ap/fat/range!)
        let rf_ap_c = (a.reforge_ap as i16).clamp(1, 9);
        let rf_fat_c = a.active_skill_fat_cost((a.reforge_fat as i16).max(0));
        let rf_rng_c = (a.reforge_range as i32).max(1);
        if (a.skills & SK_FLESH_REFORGE) != 0 && a.ap >= rf_ap_c && (!a.uses_fatigue() || a.fat + rf_fat_c <= a.fat_max) {
            let mut hu_items: Vec<(f32, i16)> = Vec::new();
            for i in 0..b.n_actors {
                let al = &b.actors[i];
                if al.alive() && al.side == side && al.is_undead() && !al.is_summon() && b.map.tile_dist(a.tile, al.tile) <= rf_rng_c {
                    let has_bone = (al.effects & EFF_GRAFT_BONE) != 0;
                    let has_tendon = (al.effects & EFF_GRAFT_TENDON) != 0;
                    if has_bone && has_tendon {
                        continue;
                    }
                    if find_adj_or_self_corpse(b, al.tile) < 0 { continue; }
                    let s = (1.0 - al.hp_pct()) * 40.0 + if al.is_lich() { 55.0 } else { 20.0 } + if !has_bone { 45.0 } else { 25.0 };
                    hu_items.push((s, i as i16));
                }
            }
            push_top_targets(&mut alts, &mut hu_items, 2, 31, a.tile, 95, 9);
        }
        // Close-Quarters Emergency Retreat Kite (`47`) for Mentor ONLY when enemy is <=2 hexes or no spell is castable
        // (otherwise cast 4-5 AP Summon/Raise/Weaken/Possess FIRST and let base policy kite with remaining AP!)
        if my_zoc == 0 && !a.is_rooted() && a.ap >= 2 {
            let mut min_md = 99i32;
            for &fi in &foes[..nf] {
                min_md = min_md.min(b.map.tile_dist(a.tile, b.actors[fi].tile));
            }
            if min_md <= 2 || (min_md <= 4 && alts.is_empty()) {
                let rg_m = compute_reachable(b, uid, a.ap.min(6));
                let mut m_ret: Vec<(f32, i16)> = Vec::new();
                for ri in 0..rg_m.n_reach {
                    let t = rg_m.reachable[ri];
                    if zoc_count_at(b, t, side) > 0 {
                        continue;
                    }
                    let mut nm = 99i32;
                    for &fi in &foes[..nf] {
                        nm = nm.min(b.map.tile_dist(t, b.actors[fi].tile));
                    }
                    if nm > min_md && nm <= 8 {
                        let fire_pen_m = if (a.effects2 & EFF2_IMM_FIRE) == 0 && b.fire_tile_turns[t as usize] > 0 { 18.0 } else { 0.0 };
                        let sc = ((nm - min_md) as f32) * 18.0 + (b.map.levels[t as usize] as f32) * 5.0 - (rg_m.best_ap[t as usize] as f32) * 0.6 - fire_pen_m;
                        m_ret.push((sc, t));
                    }
                }
                push_top_tiles(&mut alts, &mut m_ret, 2, MOVE_RETREAT_KIND, 93, 7);
            }
        }
        if a.can_second_wind_wait() {
            push_cand_dedup(&mut alts, CandidateAction { kind: 1, dest_tile: a.tile, target_uid: -1, prio_q: 94 });
        }
        if can_use_recover(&a) && (a.fat as f32) >= (a.fat_max as f32) * 0.50 {
            push_cand_dedup(&mut alts, CandidateAction { kind: 2, dest_tile: a.tile, target_uid: -1, prio_q: 88 });
        }
        alts.sort_by(|x, y| y.prio_q.cmp(&x.prio_q).then(x.kind.cmp(&y.kind)).then(x.target_uid.cmp(&y.target_uid)).then(x.dest_tile.cmp(&y.dest_tile)));
        for c in alts {
            if out.len() >= max_k { break; }
            out.push(c);
        }
        return out;
    }

    // === A2. V1.8.0 Unrooted Ghost Active Skills (`49..52`: Nether Step, Banshee Wail, Horrific Wail, Ghost Touch) ===
    if (a.flags2 & FL2_PALE_GHOST) != 0
        || (a.skills & (SK_PALE_NETHER_STEP | SK_PALE_BANSHEE_WAIL | SK_PALE_HORRIFIC_WAIL | SK_PALE_GHOST_TOUCH)) != 0
    {
        if !a.pale.banshee_used && ghost_can_act(&a, SK_PALE_BANSHEE_WAIL, 6, 22) {
            let n_wail = ghost_wail_targets(b, uid, 4).take(4).count();
            if n_wail >= 2 {
                push_cand_dedup(&mut alts, CandidateAction {
                    kind: BANSHEE_WAIL_KIND,
                    dest_tile: a.tile,
                    target_uid: -1,
                    prio_q: 92 + (n_wail as i16) * 4,
                });
            }
        }
        if ghost_can_act(&a, SK_PALE_NETHER_STEP, 4, 18) && !a.is_rooted() && a.pale.nether_round != b.round as i16 {
            let mut ns_items: Vec<(f32, i16, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 {
                    if let Some(land) = nether_landing(b, a.tile, e.tile) {
                        let s = enemy_threat_score(e)
                            + if e.hp <= 28 { 45.0 } else { 0.0 }
                            + if e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0 { 30.0 } else { 0.0 }
                            + if a.pale.ward == 0 { 20.0 } else { 0.0 };
                        ns_items.push((s, land, fi as i16));
                    }
                }
            }
            ns_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.2.cmp(&y.2)));
            for (idx, &(_, land, fu)) in ns_items.iter().take(2).enumerate() {
                push_cand_dedup(&mut alts, CandidateAction {
                    kind: NETHER_STEP_KIND,
                    dest_tile: land,
                    target_uid: fu,
                    prio_q: 96 - (idx as i16) * 8,
                });
            }
        }
        if ghost_can_act(&a, SK_PALE_HORRIFIC_WAIL, 5, 18) {
            let mut hw_items: Vec<(f32, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs();
                if is_morale_target(e) && (1..=3).contains(&d) && dl <= 4 {
                    let s = enemy_threat_score(e) + (e.mdef.max(0) as f32) * 1.2 + if e.morale <= MORALE_WAVERING { 25.0 } else { 0.0 };
                    hw_items.push((s, fi as i16));
                }
            }
            push_top_targets(&mut alts, &mut hw_items, 2, HORRIFIC_WAIL_KIND, a.tile, 91, 8);
        }
        if ghost_can_act(&a, SK_PALE_GHOST_TOUCH, 4, 10) {
            let mut gt_items: Vec<(f32, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1 && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 {
                    let s = enemy_threat_score(e) + ((e.body_arm + e.head_arm) as f32) * 0.25 + if e.hp <= 28 { 40.0 } else { 0.0 };
                    gt_items.push((s, fi as i16));
                }
            }
            push_top_targets(&mut alts, &mut gt_items, 2, GHOST_TOUCH_KIND, a.tile, 88, 7);
        }
    }

    // === B. Standard Frontline / Flanker / Ranged / Hybrid Atomic Forks (Kinds 1..19, 32..48, Multi-Target/Multi-Tile!) ===
    // 1. Legal Reforged Recover (HARD CONSTRAINT: never after move/skill/Berserk; higher bar inside melee ZoC!)
    let rec_min_frac = if my_zoc >= 1 { 0.65f32 } else { 0.45f32 };
    if can_use_recover(&a) && (a.fat as f32) >= (a.fat_max as f32) * rec_min_frac {
        push_cand_dedup(&mut alts, CandidateAction { kind: 2, dest_tile: a.tile, target_uid: -1, prio_q: 80 + ((a.fat * 20) / a.fat_max.max(1)) });
    }
    // Scan incoming Orc charge / Line Breaker / Beast rush envelope & squad engagement state
    let mut min_foe_d_pre = 99i32;
    let mut has_orc_charger_threat = false;
    let mut has_beast_rush_threat = false;
    let mut min_charger_d = 99i32;
    let mut has_unacted_melee_2_4 = false;
    for &fi in &foes[..nf] {
        let e = &b.actors[fi];
        let df = b.map.tile_dist(a.tile, e.tile);
        if (n_active_foes == 0 || e.morale != MORALE_FLEEING) && df < min_foe_d_pre {
            min_foe_d_pre = df;
        }
        let e_zoc = zoc_count_at(b, e.tile, e.side);
        let e_pending = e.is_turn_done == 0 || b.round <= 2;
        if !e.is_ranged() && e_zoc == 0 && e_pending && (2..=4).contains(&df) {
            has_unacted_melee_2_4 = true;
        }
        if (e.flags2 & FL2_HAS_CHARGE) != 0 && df <= 8 {
            has_orc_charger_threat = true;
            if e_zoc == 0 && df < min_charger_d { min_charger_d = df; }
        } else if (e.flags2 & FL2_HAS_LINE_BREAKER) != 0 && df <= 3 {
            // Line Breaker has 1-tile range (4 AP): max 1-turn envelope is 3 hexes, never a 5-hex Orc leap.
            if e_zoc == 0 && df < min_charger_d { min_charger_d = df; }
        }
        if (e.flags & FL_BEAST) != 0 && df <= 6 {
            has_beast_rush_threat = true;
        }
    }
    let mut engaged_allies_pre = 0i32;
    for j in 0..b.n_actors {
        let al = &b.actors[j];
        if al.alive() && !al.non_combatant() && al.side == side {
            if zoc_count_at(b, al.tile, side) >= 1 {
                engaged_allies_pre += 1;
            }
        }
    }
    // 2. Indomitable / Adrenaline / Shieldwall / Spearwall (all unified on `slot_ap_fat`!)
    let (ind_ap_c, ind_fat_c) = a.slot_ap_fat(SSID_INDOMITABLE, 5, 25);
    if (a.skills & SK_INDOMITABLE) != 0 && (a.effects & EFF_INDOMITABLE) == 0 && a.ap >= ind_ap_c && (!a.uses_fatigue() || a.fat + ind_fat_c <= a.fat_max) {
        let pre_charge_brace = my_zoc == 0 && min_charger_d >= 2 && min_charger_d <= 5;
        if my_zoc >= 1 || a.berserk_spent != 0 || a.hp_pct() < 0.75 || pre_charge_brace {
            push_cand_dedup(&mut alts, CandidateAction {
                kind: 3,
                dest_tile: a.tile,
                target_uid: -1,
                prio_q: if a.berserk_spent != 0 || my_zoc >= 2 || pre_charge_brace { 92 } else { 76 },
            });
        }
    }
    let (adr_ap_c, adr_fat_c) = a.slot_ap_fat(SSID_ADRENALINE, 1, 20);
    if (a.skills & SK_ADRENALINE) != 0 && (a.effects & EFF_ADRENALINE) == 0 && a.ap >= adr_ap_c && (!a.uses_fatigue() || a.fat + adr_fat_c <= a.fat_max) {
        if a.berserk_spent != 0 || my_zoc >= 1 {
            push_cand_dedup(&mut alts, CandidateAction { kind: 4, dest_tile: a.tile, target_uid: -1, prio_q: if a.berserk_spent != 0 { 86 } else { 70 } });
        }
    }
    let (sw_ap_c, sw_fat_c) = shieldwall_costs(b, uid);
    if a.has_shield() && (a.skills & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0
        && a.ap >= sw_ap_c && (!a.uses_fatigue() || a.fat + sw_fat_c <= a.fat_max)
    {
        let (sw_imm_m, sw_in_rng_s) = if my_zoc == 0 {
            shieldwall_precontact_threat(b, uid, &foes[..nf])
        } else {
            (false, 0)
        };
        let sw_precontact_ok = sw_imm_m
            || sw_in_rng_s >= 3
            || (sw_in_rng_s >= 2 && (a.hp_pct() < 0.80 || a.sh_rdef < 15 || b.squad_line_anchor == 2));
        if my_zoc >= 1 || sw_precontact_ok {
            let sw_prio = if my_zoc >= 1 { 88 } else if sw_imm_m { 85 } else { 73 };
            push_cand_dedup(&mut alts, CandidateAction { kind: 5, dest_tile: a.tile, target_uid: -1, prio_q: sw_prio });
        }
    }
    // 2b. Gen 87 Pillar 0 #5: 1:1 Spearwall (`kind=35`) geometric parity with Squirrel `evaluateSpearwallPotential`
    // (ally screening exclusion, open facing neighbor, and post-contact tightening when `engaged_allies_pre > 0`).
    let (spw_ap_c, spw_fat_c) = a.slot_ap_fat(SSID_SPEARWALL, 4, 30);
    if (a.skills & SK_SPEARWALL) != 0 && (a.effects & EFF_SPEARWALL) == 0 && my_zoc == 0
        && a.ap >= spw_ap_c && (!a.uses_fatigue() || a.fat + spw_fat_c <= a.fat_max)
    {
        let spw_pot = evaluate_spearwall_potential_rs(b, uid);
        if spw_pot.valid_for_cand {
            let spw_prio = if has_orc_charger_threat || has_beast_rush_threat || spw_pot.has_charger_or_beast_threat || b.squad_line_anchor == 2 { 93 } else { 85 };
            push_cand_dedup(&mut alts, CandidateAction { kind: 35, dest_tile: a.tile, target_uid: -1, prio_q: spw_prio });
        }
    }
    // 2c. Standalone Atomic Candidates for Break Free (61), Reload (58), Passing Step (59), and Hold Steady (60)
    if a.is_rooted() && !a.is_live_slot_root_unusable(SSID_BREAK_FREE) {
        let def_bf_ap_c = if (a.effects2 & EFF2_ANGLER_NET_6AP) != 0 { 6 } else { 4 };
        let (bf_ap_c, bf_fat_c) = a.slot_ap_fat(SSID_BREAK_FREE, def_bf_ap_c, 15);
        if a.ap >= bf_ap_c && (!a.uses_fatigue() || a.fat + bf_fat_c <= a.fat_max) {
            push_cand_dedup(&mut alts, CandidateAction { kind: BREAK_FREE_KIND, dest_tile: a.tile, target_uid: -1, prio_q: 90 });
        }
    }
    if (a.skills & SK_RELOAD) != 0
        && (a.flags & FL_IS_LOADED) == 0
        && !is_ranged_ammo_depleted(&a)
        && my_zoc == 0
    {
        let is_fa_rl = (a.flags2 & FL2_HAS_FIREARM) != 0;
        let rl_ssid = if is_fa_rl { SSID_RELOAD_HANDGONNE } else { SSID_RELOAD };
        if !a.is_live_slot_root_unusable(rl_ssid) {
            let (rl_ap_c, rl_fat_c) = if is_fa_rl {
                a.slot_ap_fat(SSID_RELOAD_HANDGONNE, 6, 15)
            } else {
                a.slot_ap_fat(SSID_RELOAD, 4, 15)
            };
            if a.ap >= rl_ap_c && (!a.uses_fatigue() || a.fat + rl_fat_c <= a.fat_max) {
                push_cand_dedup(&mut alts, CandidateAction { kind: RELOAD_KIND, dest_tile: a.tile, target_uid: -1, prio_q: 92 });
            }
        }
    }
    // Gen 88 (#38 & #39): standing-tile cost (dl=0) & strict frontline dispatch order: gain_ground -> passing_step -> move_under_cover
    let has_gg_skill = (a.tac_abil_mask & TAC_RF_GAIN_GROUND) != 0
        && !a.is_rooted()
        && a.n_gain_ground_tiles > 0
        && !a.is_live_slot_root_unusable(SSID_GAIN_GROUND);
    let has_ps_skill = a.passing_step_ready != 0
        && (a.skills & SK_PASSING_STEP) != 0
        && !a.is_rooted()
        && !a.has_shield()
        && !a.is_live_slot_root_unusable(SSID_PASSING_STEP);
    let has_mc_skill = !a.is_rooted()
        && (a.move_under_cover_ready != 0
            || ((a.tac_abil_mask & TAC_RF_MOVE_UNDER_COVER) != 0 && (a.effects & EFF_COVERED_BY_ALLY) != 0))
        && !a.is_live_slot_root_unusable(SSID_MOVE_UNDER_COVER);
    if has_gg_skill || has_ps_skill || has_mc_skill {
        let mut ps_items: Vec<(f32, i16)> = Vec::new();
        let cur_lvl_ps = b.map.levels[a.tile as usize];
        let pri_ap_ps = (a.pri_ap as i16).max(4);
        let (base_mv_ap, base_mv_fat) = a.step_ap_fat(b.map.bad_terrain[a.tile as usize], 0);
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb < 0
                || b.occ_actor[nb as usize] >= 0
                || b.map.static_blocked[nb as usize] != 0
                || (b.map.levels[nb as usize] - cur_lvl_ps).abs() > 1
            {
                continue;
            }
            let mode: u8 = if has_gg_skill && a.has_gain_ground_tile(nb) {
                1
            } else if has_ps_skill && has_adjacent_hostile_within_lvl1(b, nb, side) {
                2
            } else if has_mc_skill {
                3
            } else {
                0
            };
            if mode == 0 {
                continue;
            }
            let (ps_ap, ps_fat) = match mode {
                1 => ((base_mv_ap - 2).max(0), if a.uses_fatigue() { base_mv_fat } else { 0 }),
                2 => ((base_mv_ap - 2).max(0), if a.uses_fatigue() { base_mv_fat + 2 } else { 0 }),
                _ => (base_mv_ap, if a.uses_fatigue() { base_mv_fat } else { 0 }),
            };
            if a.ap >= ps_ap && (!a.uses_fatigue() || a.fat + ps_fat <= a.fat_max) {
                let nz = zoc_count_at(b, nb, side);
                let rem_ap = a.ap - ps_ap;
                if nz >= 3 && rem_ap < pri_ap_ps {
                    continue;
                }
                let mut sc = ((b.map.levels[nb as usize] - cur_lvl_ps) as f32) * 18.0;
                if mode == 1 {
                    sc += 28.0;
                }
                if my_zoc >= 2 && nz < my_zoc {
                    sc += ((my_zoc - nz) as f32) * 32.0;
                }
                if rem_ap >= pri_ap_ps {
                    for &fi in &foes[..nf] {
                        let e = &b.actors[fi];
                        if b.map.tile_dist(nb, e.tile) == 1
                            && (b.map.levels[nb as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                        {
                            let hvt_b = if e.is_ranged() || (e.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 { 36.0 } else { 0.0 };
                            sc += (1.0 - e.hp_pct()) * 35.0 + hvt_b;
                        }
                    }
                }
                sc -= (nz as f32) * 10.0;
                ps_items.push((sc, nb));
            }
        }
        push_top_tiles(&mut alts, &mut ps_items, 2, PASSING_STEP_KIND, 91, 7);
    }
    if (a.skills & SK_HOLD_STEADY) != 0
        && (a.effects & EFF_HOLD_STEADY) == 0
        && !a.is_live_slot_root_unusable(SSID_HOLD_STEADY)
    {
        let (hs_ap_c, hs_fat_c) = a.slot_ap_fat(SSID_HOLD_STEADY, 7, 30);
        if a.ap >= hs_ap_c && (!a.uses_fatigue() || a.fat + hs_fat_c <= a.fat_max) {
            let mut n_eligible = 0i32;
            let mut n_threatened = 0i32;
            for j in 0..b.n_actors {
                let al = &b.actors[j];
                if al.alive()
                    && !al.non_combatant()
                    && al.side == side
                    && al.morale != MORALE_FLEEING
                    && !al.is_stunned()
                    && al.tile >= 0
                    && b.map.tile_dist(a.tile, al.tile) <= 4
                {
                    n_eligible += 1;
                    let az = zoc_count_at(b, al.tile, side);
                    let near_cc_or_chg = foes[..nf].iter().any(|&fi| {
                        let e = &b.actors[fi];
                        let df = b.map.tile_dist(al.tile, e.tile);
                        df <= 3
                            && ((e.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER)) != 0
                                || (e.effects & EFF_UNHOLD_RACIAL) != 0
                                || (e.skills & (SK_STUN | SK_KNOCK_BACK | SK_HOOK | SK_FLING_BACK)) != 0)
                    });
                    if az >= 1 || (!al.is_undead() && al.morale <= MORALE_WAVERING) || near_cc_or_chg {
                        n_threatened += 1;
                    }
                }
            }
            if n_eligible >= 2 && n_threatened >= 1 {
                push_cand_dedup(&mut alts, CandidateAction {
                    kind: HOLD_STEADY_KIND,
                    dest_tile: a.tile,
                    target_uid: -1,
                    prio_q: if n_threatened >= 3 { 92 } else { 86 },
                });
            }
        }
    }
    // 3. Throw Net (Top-2 unrooted high-value threats with base_reach < 9, unified `slot_ap_fat` + `slot_range` + `|ΔLevel| <= 1`)
    let can_bag_net = (a.flags & FL_BAG_NET) != 0 && !a.is_2h() && !a.has_shield();
    if ((a.skills & SK_THROW_NET) != 0 && !a.is_live_slot_root_unusable(SSID_THROW_NET)) || can_bag_net {
        let sw_ap = if (a.skills & SK_THROW_NET) != 0 { 0 } else { quick_hands_swap_ap(&a, false, false) };
        let (net_ap, net_fat) = a.slot_ap_fat(SSID_THROW_NET, 5, 15);
        let def_net_rmax = if (a.perks2 & PERK2_ANGLER) != 0 { 3 } else { 2 };
        let (net_rmin, net_rmax) = a.slot_range(SSID_THROW_NET, 1, def_net_rmax);
        if a.ap >= sw_ap + net_ap && (!a.uses_fatigue() || a.fat + net_fat <= a.fat_max) {
            let mut items: Vec<(f32, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let is_swarm_fodder = e.hp_max <= 70 && (e.flags & (FL_HVT_ELITE | FL_HVT_CASTER)) == 0 && (e.effects & EFF_CHAMPION) == 0;
                if !is_swarm_fodder && !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0 && e.base_reach < 9 {
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if d >= net_rmin && d <= net_rmax && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 {
                        let bsk_b = if (e.flags2 & FL2_IS_ORC_BERSERKER) != 0 { 45.0 } else { 0.0 };
                        items.push((enemy_threat_score(e) + bsk_b, fi as i16));
                    }
                }
            }
            push_top_targets(&mut alts, &mut items, 2, 6, a.tile, 96, 10);
        }
    }
    // 3b. Gen 88 (#56): Reforged `actives.rf_net_pull` (`RF_NET_PULL_KIND = 85`, 6/25, exact d=2, auto-hit pull + 6 AP net + Stagger)
    if (a.tac_abil_mask & TAC_RF_NET_PULL) != 0 && !a.is_live_slot_root_unusable(SSID_RF_NET_PULL) {
        let (np_ap, np_fat) = a.slot_ap_fat(SSID_RF_NET_PULL, 6, 25);
        let (np_rmin, np_rmax) = a.slot_range(SSID_RF_NET_PULL, 2, 2);
        if a.ap >= np_ap && (!a.uses_fatigue() || a.fat + np_fat <= a.fat_max) {
            let user_lvl = b.map.levels[a.tile as usize];
            let mut items: Vec<(f32, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if !e.is_rooted()
                    && (e.flags & (FL_IMM_ROOT | FL_IMM_KB)) == 0
                    && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                    && e.base_reach < 9
                    && d >= np_rmin
                    && d <= np_rmax
                    && (user_lvl - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    let has_pull = (0..6).any(|dir| {
                        let nb = b.map.neighbors[a.tile as usize][dir];
                        nb >= 0
                            && (nb as usize) < b.map.n_tiles
                            && b.occ_actor[nb as usize] < 0
                            && b.map.static_blocked[nb as usize] == 0
                            && b.map.levels[nb as usize] <= user_lvl
                            && b.map.tile_dist(nb, e.tile) == 1
                    });
                    if has_pull {
                        let s = enemy_threat_score(e) + if e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0 { 40.0 } else { 15.0 };
                        items.push((s, fi as i16));
                    }
                }
            }
            push_top_targets(&mut alts, &mut items, 2, RF_NET_PULL_KIND, a.tile, 95, 9);
        }
    }
    // 4. Stun / Disarm / Shield Bash / Split Shield / Pocket Sand / Hook / Push (all unified on `slot_ap_fat` + `slot_range` + exact `|ΔLevel| <= 1`!)
    if (a.skills & SK_STUN) != 0 && a.disarm_turns == 0 && !a.is_live_slot_root_unusable(SSID_STUN) {
        let (ap_st, fat_st) = a.slot_ap_fat(SSID_STUN, if a.is_2h() { 6 } else { 4 }, 25);
        let (rmin_st, rmax_st) = a.slot_range(SSID_STUN, 1, 1);
        if a.ap >= ap_st && (!a.uses_fatigue() || a.fat + fat_st <= a.fat_max) {
            let mut items: Vec<(f32, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if !e.is_stunned()
                    && (e.flags & FL_IMM_STUN) == 0
                    && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                    && d >= rmin_st
                    && d <= rmax_st
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    let mut st_p = AttackProfile::primary_of(&a);
                    st_p.ap_cost = ap_st;
                    st_p.fat_cost = fat_st;
                    st_p.dmg_mult *= 0.50;
                    let (rv_st, rp_st) = riposte_counter_risk_rs(b, uid, fi, a.tile, &st_p);
                    if rv_st {
                        continue;
                    }
                    items.push((enemy_threat_score(e) - rp_st, fi as i16));
                }
            }
            push_top_targets(&mut alts, &mut items, 2, 8, a.tile, 91, 9);
        }
    }
    let can_bag_whip = (a.flags & FL_BAG_WHIP) != 0 && !a.is_2h() && !a.has_shield();
    if a.disarm_turns == 0 && (((a.skills & SK_DISARM) != 0 && !a.is_live_slot_root_unusable(SSID_DISARM)) || can_bag_whip) {
        let sw_ap = if (a.skills & SK_DISARM) != 0 { 0 } else { quick_hands_swap_ap(&a, false, false) };
        let (dis_ap, dis_fat) = a.slot_ap_fat(SSID_DISARM, 5, 20);
        let (dis_rmin, dis_rmax) = a.slot_range(SSID_DISARM, 1, 3);
        if a.ap >= sw_ap + dis_ap && (!a.uses_fatigue() || a.fat + dis_fat <= a.fat_max) {
            let mut items: Vec<(f32, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if e.disarm_turns == 0 && (e.flags & FL_IMM_DISARM) == 0 && !e.is_ranged() {
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if d >= dis_rmin
                        && d <= dis_rmax
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                        && has_los(&b.map, a.tile, e.tile)
                    {
                        items.push((enemy_threat_score(e), fi as i16));
                    }
                }
            }
            push_top_targets(&mut alts, &mut items, 2, 7, a.tile, 94, 10);
        }
    }
    let (sb_ap_c, sb_fat_c) = a.slot_ap_fat(SSID_SHIELD_BASH, 4, shield_bash_fat(&a));
    let (sb_rmin_c, sb_rmax_c) = a.slot_range(SSID_SHIELD_BASH, 1, 1);
    if (a.skills & SK_SHIELD_BASH) != 0 && a.has_shield() && !a.is_live_slot_root_unusable(SSID_SHIELD_BASH)
        && a.ap >= sb_ap_c && (!a.uses_fatigue() || a.fat + sb_fat_c <= a.fat_max)
        && (a.is_undead() || (a.fat_max - a.fat) >= 40)
    {
        let mut items: Vec<(f32, i16)> = Vec::new();
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            // Exact Reforged `rf_shield_bash_skill.nut`: filters strictly by `!imm_daze` & `|ΔLevel| <= 1`
            if d >= sb_rmin_c && d <= sb_rmax_c
                && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                && !e.is_stunned() && (e.flags2 & FL2_IMM_DAZE) == 0 && e.daze_turns == 0 && (e.effects & EFF_DAZED) == 0
            {
                let s = ((e.dmg_min + e.dmg_max) as f32)
                    + if e.is_2h() { 45.0 } else { 0.0 }
                    + if (e.flags & FL_HVT_ELITE) != 0 { 50.0 } else { 0.0 };
                items.push((s, fi as i16));
            }
        }
        push_top_targets(&mut alts, &mut items, 2, 32, a.tile, 90, 9);
    }
    let (ss_ap_c, ss_fat_c) = a.slot_ap_fat(SSID_SPLIT_SHIELD, if a.is_2h() { 6 } else { 4 }, 18);
    let (ss_rmin_c, ss_rmax_c) = a.slot_range(SSID_SPLIT_SHIELD, 1, 1);
    if (a.skills & SK_SPLIT_SHIELD) != 0 && a.disarm_turns == 0 && !a.is_live_slot_root_unusable(SSID_SPLIT_SHIELD)
        && a.ap >= ss_ap_c && (!a.uses_fatigue() || a.fat + ss_fat_c <= a.fat_max)
    {
        let mut items: Vec<(f32, i16)> = Vec::new();
        let eff_sh_dmg = if a.sh_dmg > 0 { a.sh_dmg } else if a.is_2h() { 36 } else { 24 };
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if d >= ss_rmin_c && d <= ss_rmax_c
                && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                && e.has_shield() && e.sh_cond > 0
            {
                let high_sh = e.sh_mdef >= 15 || (e.effects & EFF_SHIELDWALL) != 0 || (e.flags & FL_HVT_ELITE) != 0 || (e.effects & EFF_CHAMPION) != 0;
                if high_sh {
                    let s = (e.sh_mdef as f32) * 2.0
                        + if (e.effects & EFF_SHIELDWALL) != 0 { 30.0 } else { 0.0 }
                        + if (e.flags & FL_SKELETON) != 0 { 35.0 } else { 0.0 }
                        + if (e.effects & EFF_CHAMPION) != 0 { 40.0 } else { 0.0 }
                        + if e.sh_cond <= eff_sh_dmg { 35.0 } else { 0.0 };
                    items.push((s, fi as i16));
                }
            }
        }
        let sh_prio = if foes[..nf].iter().any(|&fi| (b.actors[fi].flags & FL_SKELETON) != 0 && (b.actors[fi].effects & EFF_SHIELDWALL) != 0) { 88 } else { 80 };
        push_top_targets(&mut alts, &mut items, 2, 33, a.tile, sh_prio, 8);
    }
    let use_ps_cand = (a.skills & SK_POCKET_SAND) != 0 && a.pocket_sand_uses > 0 && !a.is_live_slot_root_unusable(SSID_POCKET_SAND);
    let use_td_cand = !use_ps_cand && (a.skills & SK_THROW_DIRT) != 0 && !a.is_live_slot_root_unusable(SSID_THROW_DIRT);
    let sand_ssid_c = if use_ps_cand { SSID_POCKET_SAND } else { SSID_THROW_DIRT };
    let (td_ap_c, td_fat_c) = a.slot_ap_fat(sand_ssid_c, 3, 5);
    let (td_rmin_c, td_rmax_c) = a.slot_range(sand_ssid_c, 1, 1);
    if (use_ps_cand || use_td_cand) && a.ap >= td_ap_c && (!a.uses_fatigue() || a.fat + td_fat_c <= a.fat_max) {
        let mut items: Vec<(f32, i16)> = Vec::new();
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if d >= td_rmin_c && d <= td_rmax_c
                && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                && !e.is_stunned() && (e.effects & EFF_DISTRACTED) == 0 && !e.is_ranged()
            {
                let s = enemy_threat_score(e)
                    + if a.hp_pct() < 0.60 || my_zoc >= 2 { 35.0 } else { 0.0 }
                    + if e.is_2h() { 25.0 } else { 0.0 };
                items.push((s, fi as i16));
            }
        }
        push_top_targets(&mut alts, &mut items, 2, 34, a.tile, 89, 9);
    }
    let (hk_ap_c, hk_fat_c) = a.slot_ap_fat(SSID_HOOK, (a.hook_ap as i16).clamp(1, 9), (a.hook_fat as i16).max(0));
    let (hk_rmin_c, hk_rmax_c) = a.slot_range(SSID_HOOK, 2, 2);
    if (a.skills & SK_HOOK) != 0 && a.disarm_turns == 0 && !a.is_live_slot_root_unusable(SSID_HOOK)
        && a.ap >= hk_ap_c && (!a.uses_fatigue() || a.fat + hk_fat_c <= a.fat_max)
    {
        let mut items: Vec<(f32, i16)> = Vec::new();
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if d >= hk_rmin_c && d <= hk_rmax_c
                && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                && (e.flags & FL_IMM_KB) == 0 && !e.is_rooted() && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
            {
                let mut has_pull = false;
                for dir in 0..6 {
                    let nb = b.map.neighbors[e.tile as usize][dir];
                    if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                        && b.map.tile_dist(a.tile, nb) == 1 && (b.map.levels[nb as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                    {
                        has_pull = true; break;
                    }
                }
                if has_pull {
                    let s = enemy_threat_score(e)
                        + if e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0 { 45.0 } else { 0.0 }
                        + if b.map.levels[e.tile as usize] > b.map.levels[a.tile as usize] { 35.0 } else { 0.0 };
                    items.push((s, fi as i16));
                }
            }
        }
        push_top_targets(&mut alts, &mut items, 2, 37, a.tile, 88, 9);
    }
    let kb_ssid = if (a.skills & SK_PUMMEL) != 0 {
        SSID_PUMMEL
    } else if (a.skills & SK_REPEL) != 0 {
        SSID_REPEL
    } else {
        SSID_KNOCK_BACK
    };
    let (def_kb_ap, def_kb_fat) = if kb_ssid == SSID_PUMMEL {
        (6, 25)
    } else if kb_ssid == SSID_REPEL {
        (5, 20)
    } else {
        (4, 20)
    };
    let (kb_ap_c, kb_fat_c) = a.slot_ap_fat(kb_ssid, def_kb_ap, def_kb_fat);
    let (kb_rmin_c, kb_rmax_c) = a.slot_range(kb_ssid, if kb_ssid == SSID_REPEL { 2 } else { 1 }, if kb_ssid == SSID_REPEL { 2 } else { 1 });
    let kb_weapon_ok = kb_ssid == SSID_KNOCK_BACK || a.disarm_turns == 0;
    let has_sm_kick = (a.tac_abil_mask & TAC_SM_KICK) != 0;
    let pummel_root_ok = kb_ssid != SSID_PUMMEL || !a.is_rooted();
    if ((a.skills & (SK_KNOCK_BACK | SK_REPEL | SK_PUMMEL)) != 0 || has_sm_kick)
        && kb_weapon_ok
        && pummel_root_ok
        && (kb_ssid != SSID_KNOCK_BACK || a.has_shield() || has_sm_kick)
        && !a.is_live_slot_root_unusable(kb_ssid)
        && a.ap >= kb_ap_c && (!a.uses_fatigue() || a.fat + kb_fat_c <= a.fat_max)
    {
        let mut items: Vec<(f32, i16)> = Vec::new();
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if d < kb_rmin_c || d > kb_rmax_c || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() > 1 {
                continue;
            }
            if kb_ssid == SSID_PUMMEL {
                // Gen 88 (#41): Pummel is legal even when knockback is blocked or target is knockback-immune (still deals hit + Stagger)
                let has_kb = (e.flags & FL_IMM_KB) == 0
                    && !e.is_rooted()
                    && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                    && has_valid_knockback_dest(b, a.tile, e.tile);
                let on_hg = b.map.levels[e.tile as usize] > b.map.levels[a.tile as usize];
                let has_stance = (e.effects & (EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE)) != 0;
                let s = enemy_threat_score(e)
                    + if has_kb { 22.0 } else { 12.0 }
                    + if on_hg { 35.0 } else { 0.0 }
                    + if has_stance { 30.0 } else { 0.0 }
                    + if e.stagger_turns == 0 { 16.0 } else { 0.0 };
                items.push((s, fi as i16));
            } else if !e.is_ranged()
                && (e.flags & FL_IMM_KB) == 0
                && !e.is_rooted()
                && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                && has_valid_knockback_dest(b, a.tile, e.tile)
            {
                let on_hg = b.map.levels[e.tile as usize] > b.map.levels[a.tile as usize];
                let has_stance = (e.effects & (EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE)) != 0;
                if on_hg || has_stance || (e.flags & FL_HVT_ELITE) != 0 {
                    let s = enemy_threat_score(e) + if on_hg { 45.0 } else { 0.0 } + if has_stance { 35.0 } else { 0.0 };
                    items.push((s, fi as i16));
                }
            }
        }
        push_top_targets(&mut alts, &mut items, 2, 9, a.tile, 87, 10);
    }
    // 5. Decapitate / Take Aim / Aimed Shot / Arrow to the Knee (all unified on `slot_ap_fat` + `slot_range` + `|ΔLevel| <= 1`!)
    let (dec_ap_c, dec_fat_c) = a.slot_ap_fat(SSID_DECAPITATE, a.pri_ap as i16, 20);
    let (dec_rmin_c, dec_rmax_c) = a.slot_range(SSID_DECAPITATE, 1, 1);
    if (a.skills & SK_DECAPITATE) != 0 && a.disarm_turns == 0 && !a.is_live_slot_root_unusable(SSID_DECAPITATE)
        && a.ap >= dec_ap_c && (!a.uses_fatigue() || a.fat + dec_fat_c <= a.fat_max)
    {
        let mut items: Vec<(f32, i16)> = Vec::new();
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            let self_res_z = (e.flags & FL_IS_ZOMBIE) != 0 && (e.flags2 & FL2_HAS_SELF_RES) == 0 && e.hp_pct() <= 0.85;
            if d >= dec_rmin_c && d <= dec_rmax_c
                && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                && (e.hp_pct() <= 0.65 || self_res_z || (has_necro && e.is_undead()))
            {
                let mut dec_p = AttackProfile::primary_of(&a);
                dec_p.ap_cost = dec_ap_c;
                dec_p.fat_cost = dec_fat_c;
                let (rv_dc, rp_dc) = riposte_counter_risk_rs(b, uid, fi, a.tile, &dec_p);
                if rv_dc {
                    continue;
                }
                let s = enemy_threat_score(e)
                    + (1.0 - e.hp_pct()) * 80.0
                    + if self_res_z { 45.0 } else { 0.0 }
                    + if self_res_z && (e.is_2h() || (e.flags2 & FL2_ZOMBIE_HERO) != 0) { 25.0 } else { 0.0 }
                    + if has_necro && e.is_undead() { 35.0 } else { 0.0 }
                    - rp_dc;
                items.push((s, fi as i16));
            }
        }
        push_top_targets(&mut alts, &mut items, 2, 11, a.tile, 91, 8);
    }
    let (ta_ap_c, ta_fat_c) = a.slot_ap_fat(SSID_TAKE_AIM, 2, 25);
    if (a.skills & SK_TAKE_AIM) != 0
        && (a.effects & EFF_TAKE_AIM) == 0
        && ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0)
        && (a.flags & FL_IS_LOADED) != 0
        && my_zoc == 0
    {
        let is_fa_ta = (a.flags2 & FL2_HAS_FIREARM) != 0;
        let pri_ta = AttackProfile::primary_of(&a);
        let (fire_ap_ta, fire_fat_ta) = if is_fa_ta {
            a.slot_ap_fat(SSID_FIRE_HANDGONNE, 3, 12)
        } else {
            (pri_ta.ap_cost, pri_ta.fat_cost)
        };
        let fat_headroom_ta = if is_fa_ta { 0 } else { 10 };
        let (rl_ap_ta, rl_fat_ta) = a.slot_ap_fat(SSID_RELOAD, 4, if a.side == 1 { 15 } else { 20 });
        let xbow_can_shoot_and_rl = !is_fa_ta
            && (a.flags & FL_IS_XBOW) != 0
            && (a.skills & SK_RELOAD) != 0
            && a.ammo > 0
            && a.ap >= fire_ap_ta + rl_ap_ta
            && (!a.uses_fatigue() || a.fat + fire_fat_ta + rl_fat_ta <= a.fat_max);
        let ta_ap_fat_ok = if xbow_can_shoot_and_rl {
            a.ap >= ta_ap_c + fire_ap_ta + rl_ap_ta
                && (!a.uses_fatigue() || a.fat + ta_fat_c + fire_fat_ta + rl_fat_ta <= a.fat_max)
        } else {
            a.ap >= ta_ap_c + fire_ap_ta
                && (!a.uses_fatigue() || a.fat + ta_fat_c + fire_fat_ta + fat_headroom_ta <= a.fat_max)
        };
        if ta_ap_fat_ok {
            let (f_min_r, f_max_r) = if is_fa_ta { (1, 3) } else { (pri_ta.min_r, pri_ta.max_r) };
            let cur_lvl_ta = b.map.levels[a.tile as usize];
            let mut has_ta_target = false;
            let mut has_ta_hvt = false;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                if n_active_foes > 0 && fe.morale == MORALE_FLEEING {
                    continue;
                }
                let d = b.map.tile_dist(a.tile, fe.tile);
                let elev_b = if is_fa_ta { 0 } else { ((cur_lvl_ta - b.map.levels[fe.tile as usize]) as i32).max(0) };
                if d >= f_min_r
                    && d <= f_max_r + elev_b
                    && has_los(&b.map, a.tile, fe.tile)
                    && (is_fa_ta || find_ranged_cover_blocker(b, uid, fi).is_some())
                {
                    has_ta_target = true;
                    if fe.is_ranged()
                        || (fe.flags & FL_HVT_CASTER) != 0
                        || (!fe.has_shield() && (fe.is_2h() || fe.pri_max_r >= 2 || (fe.flags2 & FL2_IS_ORC_BERSERKER) != 0))
                    {
                        has_ta_hvt = true;
                    }
                }
            }
            if has_ta_target {
                push_cand_dedup(&mut alts, CandidateAction { kind: 12, dest_tile: a.tile, target_uid: -1, prio_q: if has_ta_hvt { 92 } else { 83 } });
            }
        }
    }
    let (as_ap_c, as_fat_c) = a.slot_ap_fat(SSID_AIMED_SHOT, 7, 20);
    let (as_rmin_c, as_rmax_c) = a.slot_range(SSID_AIMED_SHOT, 2, 8);
    if (a.skills & SK_AIMED_SHOT) != 0 && my_zoc == 0 && has_usable_ammo(&a) && a.ap >= as_ap_c && (!a.uses_fatigue() || a.fat + as_fat_c <= a.fat_max) {
        let mut items: Vec<(f32, i16)> = Vec::new();
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            let worthy_aim = e.hp_max >= 80 || (e.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 || d >= 6;
            if worthy_aim && d >= as_rmin_c && d <= as_rmax_c && has_los(&b.map, a.tile, e.tile) {
                items.push((enemy_threat_score(e) + (1.0 - e.hp_pct()) * 30.0, fi as i16));
            }
        }
        push_top_targets(&mut alts, &mut items, 2, 13, a.tile, 85, 8);
    }
    let (ak_ap_c, ak_fat_c) = a.slot_ap_fat(SSID_ARROW_KNEE, 4, 20);
    let (ak_rmin_c, ak_rmax_c) = a.slot_range(SSID_ARROW_KNEE, 2, 7);
    if (a.skills & SK_ARROW_KNEE) != 0 && my_zoc == 0 && has_usable_ammo(&a) && a.ap >= ak_ap_c && (!a.uses_fatigue() || a.fat + ak_fat_c <= a.fat_max) {
        let mut items: Vec<(f32, i16)> = Vec::new();
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            let elev_b = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).max(0) as i32;
            if e.uses_fatigue() && (e.perks2 & PERK2_IMM_LEG) == 0 && !e.is_ranged() && e.knee_arrow_turns == 0 && d >= ak_rmin_c && d <= ak_rmax_c + elev_b && has_los(&b.map, a.tile, e.tile) {
                items.push((enemy_threat_score(e) + if e.is_2h() { 30.0 } else { 0.0 }, fi as i16));
            }
        }
        push_top_targets(&mut alts, &mut items, 2, 17, a.tile, 88, 9);
    }
    // 6. Rotation / Duo Shuffle / Barbarian Fury (pure d==1; BGP Feint is now standalone kind=84!), Cover Ally, Footwork
    let (rot_ap_c, rot_fat_c) = a.slot_ap_fat(SSID_ROTATION, 4, 25);
    if (a.skills & SK_ROTATION) != 0 && !a.is_rooted() && !a.is_live_slot_root_unusable(SSID_ROTATION)
        && a.ap >= rot_ap_c && (!a.uses_fatigue() || a.fat + rot_fat_c <= a.fat_max)
    {
        let mut items: Vec<(f32, i16, i16)> = Vec::new();
        for au in 0..b.n_actors {
            if au == uid { continue; }
            let al = &b.actors[au];
            if !al.alive() || al.side != side || al.tile < 0 || al.is_rooted() || al.is_stunned()
                || al.is_immobile_mortar() || (al.effects & EFF_UNHOLD_RACIAL) != 0
            {
                continue;
            }
            let d = b.map.tile_dist(a.tile, al.tile);
            if d != 1 || (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() > 1 {
                continue;
            }
            let az = zoc_count_at(b, al.tile, side);
            let true_emergency = az >= 1 && (
                al.is_chief()
                || al.is_ranged()
                || al.hp_pct() < 0.42
                || (!al.has_shield() && al.hp_pct() < 0.52
                    && (az >= 2 || (al.body_arm_max > 0 && (al.body_arm as f32) < 0.35 * (al.body_arm_max as f32))))
            );
            let rescue_need = true_emergency || (az >= 1 && (al.hp_pct() < 0.48 || (az >= 2 && al.hp_pct() < 0.55)));
            let pri_self_r = AttackProfile::primary_of(&a);
            let self_wants_0zoc = a.is_ranged()
                || a.is_chief()
                || (!a.has_shield() && pri_self_r.max_r >= 2 && (a.hp_pct() < 0.65 || my_zoc >= 2));
            let self_escape_rot = self_wants_0zoc
                && my_zoc >= 1
                && az == 0
                && !al.is_ranged()
                && !al.is_chief()
                && (al.has_shield() || al.ideal_range <= 1)
                && al.hp_pct() >= 0.55
                && (al.effects & (EFF_SHIELDWALL | EFF_SPEARWALL)) == 0;
            let cheap_swap = rot_ap_c <= 2 && (az >= 1 || my_zoc >= 1);
            if rescue_need || self_escape_rot || cheap_swap {
                if !true_emergency && !self_escape_rot && my_zoc == 0 {
                    let pri_rot = AttackProfile::primary_of(&a);
                    if can_walk_and_match_rotation_swings(b, uid, au, &pri_rot, rot_ap_c) {
                        continue;
                    }
                }
                let s = (1.0 - al.hp_pct()) * 90.0 + (az as f32) * 18.0
                    + if al.is_chief() { 50.0 } else if al.is_ranged() { 35.0 } else { 0.0 }
                    + if self_escape_rot { 72.0 + (my_zoc as f32) * 15.0 } else { 0.0 }
                    + if cheap_swap { 20.0 } else { 0.0 };
                items.push((s, al.tile, au as i16));
            }
        }
        items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.2.cmp(&y.2)));
        for (idx, &(_, dt, au)) in items.iter().take(2).enumerate() {
            push_cand_dedup(&mut alts, CandidateAction { kind: 14, dest_tile: dt, target_uid: au, prio_q: 95 - (idx as i16) * 9 });
        }
    }
    // 6b. Gen 88 (#42): Standalone BGP Feint (`kind=84`, 3/15, r=1..2, strictly friendly beast at BOTH d=1 & d=2!)
    if (a.tac_abil_mask & TAC_BGP_FEINT) != 0 && !a.is_rooted() && !a.is_live_slot_root_unusable(SSID_BGP_FEINT) {
        let (f_ap_c, f_fat_c) = a.slot_ap_fat(SSID_BGP_FEINT, 3, 15);
        let (f_rmin_c, f_rmax_c) = a.slot_range(SSID_BGP_FEINT, 1, 2);
        if a.ap >= f_ap_c && (!a.uses_fatigue() || a.fat + f_fat_c <= a.fat_max) {
            let mut f_items: Vec<(f32, i16, i16)> = Vec::new();
            for au in 0..b.n_actors {
                if au == uid { continue; }
                let al = &b.actors[au];
                let is_beast = al.side == side && (al.perks2 & PERK2_FRIENDLY_BEAST) != 0;
                if !al.alive() || !is_beast || al.tile < 0 || al.is_rooted() || al.is_stunned()
                    || al.is_immobile_mortar() || (al.effects & EFF_UNHOLD_RACIAL) != 0
                {
                    continue;
                }
                let d = b.map.tile_dist(a.tile, al.tile);
                if d < f_rmin_c || d > f_rmax_c || (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() > 1 {
                    continue;
                }
                let az = zoc_count_at(b, al.tile, side);
                if az >= 1 || my_zoc >= 1 || min_foe_d_pre <= 3 {
                    let s = 45.0 + (az as f32) * 18.0 + (my_zoc as f32) * 16.0 + (1.0 - al.hp_pct()) * 40.0;
                    f_items.push((s, al.tile, au as i16));
                }
            }
            f_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.2.cmp(&y.2)));
            for (idx, &(_, dt, au)) in f_items.iter().take(2).enumerate() {
                push_cand_dedup(&mut alts, CandidateAction { kind: BGP_FEINT_KIND, dest_tile: dt, target_uid: au, prio_q: 94 - (idx as i16) * 8 });
            }
        }
    }
    let (cov_ap_c, cov_fat_c) = a.slot_ap_fat(SSID_COVER_ALLY, 4, 20);
    if (a.skills & SK_COVER_ALLY) != 0 && a.has_shield() && !a.is_rooted() && !a.is_live_slot_root_unusable(SSID_COVER_ALLY)
        && a.hp_pct() >= 0.55 && a.ap >= cov_ap_c
        && (!a.uses_fatigue() || a.fat + cov_fat_c <= a.fat_max)
    {
        let mut items: Vec<(f32, i16, i16)> = Vec::new();
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                let al = &b.actors[au];
                if al.alive() && al.side == side && !al.is_rooted() && !al.is_stunned()
                    && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 1
                    && (al.effects & EFF_COVERED_BY_ALLY) == 0 && can_ally_escape_under_cover(b, au)
                {
                    let az = zoc_count_at(b, al.tile, side);
                    let arm_cracked = al.body_arm_max > 0 && (al.body_arm as f32) < 0.35 * (al.body_arm_max as f32);
                    let qual = al.is_chief() || al.is_ranged()
                        || (!al.has_shield() && (al.hp_pct() <= 0.40 || (arm_cracked && al.hp_pct() <= 0.55)))
                        || (al.has_shield() && al.hp_pct() <= 0.28 && az >= 2);
                    if az >= 1 && qual {
                        let s = (1.0 - al.hp_pct()) * 85.0
                            + (az as f32) * 16.0
                            + if al.is_chief() || al.is_ranged() { 55.0 } else { 0.0 }
                            + if !al.has_shield() && (arm_cracked || al.hp_pct() <= 0.55) { 45.0 } else { 0.0 }
                            + if al.has_shield() && al.hp_pct() <= 0.28 { 40.0 } else { 0.0 };
                        items.push((s, al.tile, au as i16));
                    }
                }
            }
        }
        items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.2.cmp(&y.2)));
        for (idx, &(_, dt, au)) in items.iter().take(2).enumerate() {
            push_cand_dedup(&mut alts, CandidateAction { kind: 18, dest_tile: dt, target_uid: au, prio_q: 88 - (idx as i16) * 8 });
        }
    }
    let (fw_ap_c, fw_fat_c) = a.slot_ap_fat(SSID_FOOTWORK, 3, 20);
    if (a.skills & SK_FOOTWORK) != 0 && my_zoc >= 1 && !a.is_rooted() && !a.is_live_slot_root_unusable(SSID_FOOTWORK)
        && melee_1tile_needs_footwork_escape(&a, my_zoc)
        && a.ap >= fw_ap_c && (!a.uses_fatigue() || a.fat + fw_fat_c <= a.fat_max)
    {
        let mut items: Vec<(f32, i16)> = Vec::new();
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                && zoc_count_at(b, nb, side) == 0
            {
                let mut min_ed = 99i32;
                for &fi in &foes[..nf] { min_ed = min_ed.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                let s = (min_ed as f32) * 12.0 + (b.map.levels[nb as usize] as f32) * 8.0;
                items.push((s, nb));
            }
        }
        let bp = if a.is_ranged() || a.hp_pct() < 0.55 { 93 } else { 74 };
        push_top_tiles(&mut alts, &mut items, 2, 19, bp, 8);
    }
    // 7. Widened Tactical Wait (`kind = 1`: engaged melee waiting for ally armor-shred/kill/surround, or ranged/thrower/handgonner waiting for sweet-spot/clustering!)
    let mut min_foe_d = 99i32;
    for &fi in &foes[..nf] {
        if n_active_foes == 0 || b.actors[fi].morale != MORALE_FLEEING {
            min_foe_d = min_foe_d.min(b.map.tile_dist(a.tile, b.actors[fi].tile));
        }
    }
    if a.can_second_wind_wait() {
        push_cand_dedup(&mut alts, CandidateAction { kind: 1, dest_tile: a.tile, target_uid: -1, prio_q: 94 });
    } else if a.wait_spent == 0
        && (a.perks & PERK_DECISIVE == 0 || b.round == 1)
        && b.tq_head < b.tq_tail
    {
        let mut allow_wait = false;
        let mut wait_prio: i16 = 76;
        if my_zoc == 0 {
            let pri_w = AttackProfile::primary_of(&a);
            let is_unsh_reach2_w = !a.has_shield() && !a.is_ranged() && !a.is_chief() && pri_w.max_r >= 2;
            if a.is_ranged() || (a.flags2 & FL2_HAS_FIREARM) != 0 {
                // Ranged / Thrower / Handgonne waiting for enemies to enter sweet-spot range or cluster
                // Never Wait with an unloaded Crossbow when Reload is immediately affordable!
                let unloaded_xbow_can_rl = (a.flags & FL_IS_XBOW) != 0
                    && (a.flags & FL_IS_LOADED) == 0
                    && (a.skills & SK_RELOAD) != 0
                    && a.ammo > 0
                    && a.ap >= a.slot_ap_fat(SSID_RELOAD, 4, 20).0;
                if !unloaded_xbow_can_rl && min_foe_d >= 2 && (b.round <= 3 || (a.flags & FL_IS_THROW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0) {
                    allow_wait = true;
                    wait_prio = if (a.flags2 & FL2_HAS_FIREARM) != 0 || (a.flags & FL_IS_THROW) != 0 { 82 } else { 75 };
                }
            } else if is_unsh_reach2_w && min_foe_d >= 3 {
                let mut sync_wait = has_unacted_melee_2_4;
                if !sync_wait {
                    for j in 0..b.n_actors {
                        if j == uid { continue; }
                        let al = &b.actors[j];
                        if al.alive() && !al.non_combatant() && al.side == side && al.has_shield()
                            && al.is_turn_done == 0 && al.tile >= 0 && b.map.tile_dist(a.tile, al.tile) <= 4
                        {
                            sync_wait = true;
                            break;
                        }
                    }
                }
                if sync_wait || b.round >= 2 || min_foe_d <= 7 {
                    allow_wait = true;
                    wait_prio = if sync_wait { 89 } else { 78 };
                }
            } else if min_foe_d >= 2 && (b.round >= 2 || min_foe_d <= 7) {
                allow_wait = true;
                wait_prio = 78;
            }
        } else if !a.is_ranged() {
            // Check whether adjacent melee targets are blocked by active enemy Riposte at low hit chance
            let pri_rip_chk = AttackProfile::primary_of(&a);
            let mut any_rip_veto_w = false;
            let mut any_safe_melee_w = false;
            if a.disarm_turns == 0 {
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs();
                    if d >= pri_rip_chk.min_r && d <= pri_rip_chk.max_r && dl <= 1 {
                        if riposte_counter_risk_rs(b, uid, fi, a.tile, &pri_rip_chk).0 {
                            any_rip_veto_w = true;
                        } else {
                            any_safe_melee_w = true;
                        }
                    }
                }
            }
            if any_rip_veto_w && !any_safe_melee_w {
                allow_wait = true;
                wait_prio = 93;
            } else if my_zoc == 1 || a.hp_pct() >= 0.70 {
                // Engaged melee waiting for an unacted teammate within 3 hexes to shred armor, finish, CC, or build surround!
                for j in 0..b.n_actors {
                    if j == uid { continue; }
                    let al = &b.actors[j];
                    if al.alive() && !al.non_combatant() && al.side == side && al.is_turn_done == 0 && al.ap >= 4 && !al.is_stunned() {
                        if b.map.tile_dist(al.tile, a.tile) <= 3 {
                            allow_wait = true;
                            wait_prio = 77;
                            break;
                        }
                    }
                }
            }
        }
        if allow_wait {
            push_cand_dedup(&mut alts, CandidateAction { kind: 1, dest_tile: a.tile, target_uid: -1, prio_q: wait_prio });
        }
    } else if a.wait_spent != 0 && my_zoc == 0 && min_foe_d >= 3 {
        // Gen 86 P0 #2: Explicit Phase-2 Hold/Pass candidate (`kind=57`) so Plan B can hold position cleanly
        // without abusing Spearwall/Shieldwall as an expensive brake!
        push_cand_dedup(&mut alts, CandidateAction { kind: HOLD_PASS_KIND, dest_tile: a.tile, target_uid: -1, prio_q: 76 });
    }
    // Unlock in-ZoC Hold/Pass (`kind=57`) when every reachable melee target is an unsafe Riposte trap!
    if my_zoc >= 1 && !a.is_ranged() && a.disarm_turns == 0 {
        let pri_hp_chk = AttackProfile::primary_of(&a);
        let mut any_rip_veto_hp = false;
        let mut any_safe_melee_hp = false;
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs();
            if d >= pri_hp_chk.min_r && d <= pri_hp_chk.max_r && dl <= 1 {
                if riposte_counter_risk_rs(b, uid, fi, a.tile, &pri_hp_chk).0 {
                    any_rip_veto_hp = true;
                } else {
                    any_safe_melee_hp = true;
                }
            }
        }
        if any_rip_veto_hp && !any_safe_melee_hp {
            let hp_prio = if a.wait_spent != 0 { 93 } else { 85 };
            push_cand_dedup(&mut alts, CandidateAction { kind: HOLD_PASS_KIND, dest_tile: a.tile, target_uid: -1, prio_q: hp_prio });
        }
    }
    // 7b. Gen 82 Expanded Tactical Action Pool (`38..45`: unified on `slot_ap_fat`!)
    if a.disarm_turns == 0 {
        // 38. 3-tile melee arc (`swing` / `rf_cleaving_swing` / `shatter` / `sweep`, zero friendly fire, >=2 foes hit)
        let (aoe_sw_ap, aoe_sw_fat) = a.slot_ap_fat(SSID_AOE_SWEEP, 6, 28);
        if (a.skills & SK_AOE_SWEEP) != 0 && !a.is_ranged() && a.ap >= aoe_sw_ap && (!a.uses_fatigue() || a.fat + aoe_sw_fat <= a.fat_max) {
            let mut sw_items: Vec<(f32, i16, i16)> = Vec::new();
            for d0 in 0..6 {
                let aim = b.map.neighbors[a.tile as usize][d0];
                if aim < 0 { continue; }
                let (arc, na) = aoe_swing_tiles(&b.map, a.tile, aim);
                let (nf_hit, nal_hit, p_foe, tsc) = eval_aoe_tiles(b, side, &arc[..na]);
                if nal_hit == 0 && nf_hit >= 2 && !aoe_has_unsafe_riposte_rs(b, uid, &arc[..na], aoe_sw_ap, aoe_sw_fat) {
                    sw_items.push((tsc + (nf_hit as f32) * 35.0, aim, p_foe));
                }
            }
            sw_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
            for (idx, &(_, aim, pf)) in sw_items.iter().take(2).enumerate() {
                push_cand_dedup(&mut alts, CandidateAction { kind: AOE_SWING_KIND, dest_tile: aim, target_uid: pf, prio_q: 94 - (idx as i16) * 7 });
            }
        }
        // 83. Gen 88 (#34): BGP Devastating Sweep (`actives.bgp_devastating_sweep`: 6/35, shared 3R CD, enemy-only 3-arc + shockwave)
        if b.round > a.devastating_cd_until
            && (a.find_skill_slot(SSID_DEVASTATING_SWEEP).is_some() || (a.perks2 & PERK2_BGP_DEVASTATING_BLOW) != 0)
            && !a.is_live_slot_root_unusable(SSID_DEVASTATING_SWEEP)
            && !a.is_ranged()
        {
            let (ds_ap, ds_fat) = a.slot_ap_fat(SSID_DEVASTATING_SWEEP, 6, 35);
            if a.ap >= ds_ap && (!a.uses_fatigue() || a.fat + ds_fat <= a.fat_max) {
                let mut ds_items: Vec<(f32, i16, i16)> = Vec::new();
                for d0 in 0..6 {
                    let aim = b.map.neighbors[a.tile as usize][d0];
                    if aim < 0 || (b.map.levels[a.tile as usize] - b.map.levels[aim as usize]).abs() > 1 {
                        continue;
                    }
                    let (arc, na) = aoe_swing_tiles(&b.map, a.tile, aim);
                    let (nf_hit, _nal_hit, p_foe, tsc) = eval_aoe_tiles(b, side, &arc[..na]);
                    if nf_hit >= 1 && p_foe >= 0 {
                        ds_items.push((tsc + (nf_hit as f32) * 42.0 + 30.0, aim, p_foe));
                    }
                }
                ds_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
                for (idx, &(_, aim, pf)) in ds_items.iter().take(2).enumerate() {
                    push_cand_dedup(&mut alts, CandidateAction { kind: DEVASTATING_SWEEP_KIND, dest_tile: aim, target_uid: pf, prio_q: 96 - (idx as i16) * 7 });
                }
            }
        }
        // 39. 2-tile melee line (`split` / `rf_cleaving_split` / `split_axe`, zero friendly fire, 2 foes hit)
        let (aoe_sp_ap, aoe_sp_fat) = a.slot_ap_fat(SSID_AOE_SPLIT, 6, 28);
        if (a.skills & SK_AOE_SPLIT) != 0 && !a.is_ranged() && a.ap >= aoe_sp_ap && (!a.uses_fatigue() || a.fat + aoe_sp_fat <= a.fat_max) {
            let mut sp_items: Vec<(f32, i16, i16)> = Vec::new();
            for d0 in 0..6 {
                let aim = b.map.neighbors[a.tile as usize][d0];
                if aim < 0 || b.occ_actor[aim as usize] < 0 { continue; }
                let (line, nl) = aoe_split_tiles(&b.map, a.tile, aim);
                let (nf_hit, nal_hit, p_foe, tsc) = eval_aoe_tiles(b, side, &line[..nl]);
                if nal_hit == 0 && nf_hit >= 2 && !aoe_has_unsafe_riposte_rs(b, uid, &line[..nl], aoe_sp_ap, aoe_sp_fat) {
                    sp_items.push((tsc + 55.0, aim, p_foe));
                }
            }
            sp_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
            for (idx, &(_, aim, pf)) in sp_items.iter().take(2).enumerate() {
                push_cand_dedup(&mut alts, CandidateAction { kind: AOE_SPLIT_KIND, dest_tile: aim, target_uid: pf, prio_q: 93 - (idx as i16) * 7 });
            }
        }
        // 40. Dist-2 `reap` arc OR Dist-1 360 `thresh` / `round_swing` (zero friendly fire, >=2 foes hit)
        let (aoe_rt_ap, aoe_rt_fat) = a.slot_ap_fat(SSID_AOE_SWEEP, 6, 28);
        if (a.skills & SK_AOE_THRESH_REAP) != 0 && !a.is_ranged() && a.ap >= aoe_rt_ap && (!a.uses_fatigue() || a.fat + aoe_rt_fat <= a.fat_max) {
            let is_reap = (a.flags2 & FL2_AOE_IS_REAP) != 0;
            if is_reap {
                let mut rp_items: Vec<(f32, i16, i16)> = Vec::new();
                for &fi in &foes[..nf] {
                    let aim = b.actors[fi].tile;
                    let d = b.map.tile_dist(a.tile, aim);
                    if (1..=2).contains(&d) {
                        let (arc, na) = aoe_reap_or_thresh_tiles(&b.map, a.tile, aim, true);
                        let (nf_hit, nal_hit, p_foe, tsc) = eval_aoe_tiles(b, side, &arc[..na]);
                        if nal_hit == 0 && nf_hit >= 2 {
                            rp_items.push((tsc + (nf_hit as f32) * 36.0, aim, p_foe));
                        }
                    }
                }
                rp_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
                for (idx, &(_, aim, pf)) in rp_items.iter().take(2).enumerate() {
                    push_cand_dedup(&mut alts, CandidateAction { kind: AOE_REAP_THRESH_KIND, dest_tile: aim, target_uid: pf, prio_q: 95 - (idx as i16) * 7 });
                }
            } else {
                let (ring, nr) = aoe_reap_or_thresh_tiles(&b.map, a.tile, a.tile, false);
                let (nf_hit, nal_hit, p_foe, _) = eval_aoe_tiles(b, side, &ring[..nr]);
                if nal_hit == 0 && nf_hit >= 2 && p_foe >= 0
                    && !aoe_has_unsafe_riposte_rs(b, uid, &ring[..nr], aoe_rt_ap, aoe_rt_fat)
                {
                    let aim = b.actors[p_foe as usize].tile;
                    push_cand_dedup(&mut alts, CandidateAction { kind: AOE_REAP_THRESH_KIND, dest_tile: aim, target_uid: p_foe, prio_q: 93 });
                }
            }
        }
        // 41. `fire_handgonne` 6/9-tile cone pre-aim (zero friendly fire, >=2 foes hit; exact `slot_ap_fat(..., 3, 4)`)
        let (hg_ap_c, hg_fat_c) = a.slot_ap_fat(SSID_FIRE_HANDGONNE, 3, 4);
        if (a.skills & SK_FIRE_HANDGONNE) != 0 && (a.flags & FL_IS_LOADED) != 0 && my_zoc == 0 && a.ap >= hg_ap_c
            && (!a.uses_fatigue() || a.fat + hg_fat_c <= a.fat_max)
        {
            let has_ta = (a.effects & EFF_TAKE_AIM) != 0;
            let mut hg_items: Vec<(f32, i16, i16)> = Vec::new();
            for d in 0..6 {
                let mid = b.map.neighbors[a.tile as usize][d];
                if mid < 0 { continue; }
                for &aim in &[b.map.neighbors[mid as usize][d], b.map.neighbors[mid as usize][(d + 1) % 6]] {
                    if aim < 0 || b.map.tile_dist(a.tile, aim) != 2 { continue; }
                    let (cone, nc) = handgonne_cone_tiles(&b.map, a.tile, aim, has_ta);
                    let (nf_hit, nal_hit, p_foe, tsc) = eval_aoe_tiles(b, side, &cone[..nc]);
                    if nal_hit == 0 && nf_hit >= 2 {
                        hg_items.push((tsc + (nf_hit as f32) * 42.0, aim, p_foe));
                    }
                }
            }
            hg_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
            for (idx, &(_, aim, pf)) in hg_items.iter().take(2).enumerate() {
                push_cand_dedup(&mut alts, CandidateAction { kind: FIRE_HANDGONNE_KIND, dest_tile: aim, target_uid: pf, prio_q: 97 - (idx as i16) * 7 });
            }
        }
        // 42. `puncture` armor-bypass strike against heavily armored / Shieldwall living enemies (zero double-discount!)
        let (punc_ap_c, punc_fat_c) = a.slot_ap_fat(SSID_PUNCTURE, i16::from(a.puncture_ap), i16::from(a.puncture_fat));
        if (a.skills & SK_PUNCTURE) != 0 && !a.is_live_slot_root_unusable(SSID_PUNCTURE) && a.ap >= punc_ap_c
            && (!a.uses_fatigue() || a.fat + punc_fat_c <= a.fat_max)
        {
            let p_prof = puncture_profile(&a);
            let mut pu_items: Vec<(f32, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                    && (e.body_arm >= 95 || (e.effects & EFF_SHIELDWALL) != 0 || (e.effects & EFF_CHAMPION) != 0)
                    && (e.flags & FL_SKELETON) == 0
                {
                    let (rv_pu, rp_pu) = riposte_counter_risk_rs(b, uid, fi, a.tile, &p_prof);
                    if rv_pu {
                        continue;
                    }
                    let hc = calc_hitchance(b, uid, fi, &p_prof) as f32 * 0.01;
                    let (ehp, _) = expected_damage_against(b, uid, fi, &p_prof);
                    let s = hc * ehp * 1.4 + (e.body_arm as f32) * 0.18 + enemy_threat_score(e) * 0.45
                        + if is_side_focus_target(b, side, fi) { 22.0 } else { 0.0 }
                        - rp_pu;
                    pu_items.push((s, fi as i16));
                }
            }
            push_top_targets(&mut alts, &mut pu_items, 2, PUNCTURE_KIND, a.tile, 90, 8);
        }
        // 43. `riposte` sword counter-stance strictly when enemies will actually swing at `uid` before next turn
        //     (suppresses manual cast when `perk.rf_en_garde` grants it for free, when nearby foes already acted &
        //     are slower next round, against dist-2 polearms, or when softer allies draw aggro off our shield tank!)
        let (rip_ap_c, rip_fat_c) = a.slot_ap_fat(SSID_RIPOSTE, 4, 25);
        if (a.skills & SK_RIPOSTE) != 0 && (a.effects & EFF_RIPOSTE) == 0 && a.ap >= rip_ap_c
            && (!a.uses_fatigue() || a.fat + rip_fat_c <= a.fat_max)
        {
            let (rip_ok, _, rip_exp_misses) = evaluate_riposte_window_rs(b, uid, &foes[..nf]);
            if rip_ok {
                let rip_prio = (78.0 + (rip_exp_misses * 9.0).min(12.0)).round() as i16;
                push_cand_dedup(&mut alts, CandidateAction {
                    kind: RIPOSTE_KIND,
                    dest_tile: a.tile,
                    target_uid: -1,
                    prio_q: rip_prio,
                });
            }
        }
        // 44. `juggernaut_charge` (`actives.rf_swordmaster_charge`: Indomitable + adjacent Stagger + 1.5x melee strike; unified `slot_ap_fat` + fatigue gate!)
        let (jc_ap_c, jc_fat_c) = a.slot_ap_fat(SSID_SWORDMASTER_CHARGE, 5, 25);
        if (a.skills & SK_JUGGERNAUT_CHARGE) != 0 && my_zoc == 0 && !a.is_rooted()
            && a.ap >= jc_ap_c && (!a.uses_fatigue() || a.fat + jc_fat_c <= a.fat_max)
        {
            let mut jc_items: Vec<(f32, i16, i16)> = Vec::new();
            for d1 in 0..6 {
                let t1 = b.map.neighbors[a.tile as usize][d1];
                if t1 < 0 { continue; }
                if let Some((fu, nadj)) = juggernaut_charge_info(b, uid, t1) {
                    let sc = enemy_threat_score(&b.actors[fu]) + (nadj as f32) * 28.0
                        + if is_side_focus_target(b, side, fu) { 26.0 } else { 0.0 };
                    jc_items.push((sc, t1, fu as i16));
                }
                for d2 in [d1, (d1 + 1) % 6] {
                    let t2 = b.map.neighbors[t1 as usize][d2];
                    if t2 >= 0 && b.map.tile_dist(a.tile, t2) == 2 {
                        if let Some((fu, nadj)) = juggernaut_charge_info(b, uid, t2) {
                            let sc = enemy_threat_score(&b.actors[fu]) + (nadj as f32) * 28.0 + 12.0
                                + if is_side_focus_target(b, side, fu) { 26.0 } else { 0.0 };
                            jc_items.push((sc, t2, fu as i16));
                        }
                    }
                }
            }
            jc_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
            let mut seen_jc: Vec<i16> = Vec::with_capacity(2);
            for &( _, dt, fu) in &jc_items {
                if seen_jc.len() >= 2 { break; }
                if !seen_jc.contains(&dt) {
                    push_cand_dedup(&mut alts, CandidateAction { kind: JUGGERNAUT_CHARGE_KIND, dest_tile: dt, target_uid: fu, prio_q: 95 - (seen_jc.len() as i16) * 7 });
                    seen_jc.push(dt);
                }
            }
        }
    }
    // 45. 0-AP Quick Hands tactical swaps (`stow_net` for Double Grip, `bag_polearm`, `bag_dagger`, `bag_throw`, `bag_handgonne`)
    if (a.perks & (PERK_QUICK_HANDS | PERK_HYBRIDIZATION)) != 0 && a.quick_hands_spent == 0 && !a.has_shield() && a.ap >= 3 {
        if (a.skills & SK_THROW_NET) != 0 && (a.flags2 & FL2_HAS_OFFHAND_NET) != 0 && !a.is_2h() && my_zoc >= 1 && a.ap >= 4 {
            push_cand_dedup(&mut alts, CandidateAction { kind: QH_SWAP_KIND, dest_tile: QH_SUB_STOW_NET, target_uid: -1, prio_q: 84 });
        }
        if (a.flags & FL_BAG_POLEARM) != 0 && (!a.is_2h() || a.is_ranged()) && a.ap >= 5 && min_foe_d <= 3 {
            push_cand_dedup(&mut alts, CandidateAction { kind: QH_SWAP_KIND, dest_tile: QH_SUB_BAG_POLEARM, target_uid: -1, prio_q: 85 });
        }
        if (a.flags2 & FL2_BAG_DAGGER) != 0 && my_zoc >= 1 && a.ap >= 4 {
            let has_armored_adj = foes[..nf].iter().any(|&fi| b.map.tile_dist(a.tile, b.actors[fi].tile) == 1 && b.actors[fi].body_arm >= 95 && (b.actors[fi].flags & FL_SKELETON) == 0);
            if has_armored_adj {
                push_cand_dedup(&mut alts, CandidateAction { kind: QH_SWAP_KIND, dest_tile: QH_SUB_BAG_DAGGER, target_uid: -1, prio_q: 86 });
            }
        }
        if ((a.flags2 & FL2_BAG_THROW_AXE) != 0 || (a.flags & FL_BAG_JAVELIN) != 0) && !a.is_ranged() && my_zoc == 0 && a.ap >= 4 && (2..=4).contains(&min_foe_d) {
            let prio_th = if (a.flags2 & FL2_BAG_THROW_AXE) != 0 && foes[..nf].iter().any(|&fi| (b.actors[fi].flags & FL_SKELETON) != 0 && b.map.tile_dist(a.tile, b.actors[fi].tile) <= 4) {
                89
            } else {
                82
            };
            push_cand_dedup(&mut alts, CandidateAction { kind: QH_SWAP_KIND, dest_tile: QH_SUB_BAG_THROW, target_uid: -1, prio_q: prio_th });
        }
        if (a.flags2 & FL2_BAG_HANDGONNE) != 0 && (!a.is_2h() || (a.is_ranged() && (a.flags & FL_IS_LOADED) == 0)) && my_zoc == 0 && a.ap >= 3 && min_foe_d <= 4 {
            push_cand_dedup(&mut alts, CandidateAction { kind: QH_SWAP_KIND, dest_tile: QH_SUB_BAG_HANDGONNE, target_uid: -1, prio_q: 94 });
        }
    }
    // 8. Multi-Target Primary Focus-Fire Competition (Top-3 melee / Top-4 ranged with guaranteed 2H & ranged HVT seats!)
    let pri = AttackProfile::primary_of(&a);
    let arm_breaker_c = is_armor_breaker_melee(&a);
    let mut has_ranged_shot_now = false;
    if (a.skills & (SK_PRIMARY_MELEE | SK_PRIMARY_RANGED)) != 0
        && a.disarm_turns == 0
        && a.ap >= pri.ap_cost
        && (!pri.is_ranged || (my_zoc == 0 && has_usable_ammo(&a)))
    {
        let any_unsh_or_hvt_c = pri.is_ranged
            && foes[..nf].iter().any(|&fi| {
                let e = &b.actors[fi];
                if e.morale == MORALE_FLEEING {
                    return false;
                }
                let d = b.map.tile_dist(a.tile, e.tile);
                let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]) as i32;
                let max_r_eff = pri.max_r + dl.max(0);
                d >= pri.min_r
                    && d <= max_r_eff
                    && has_los(&b.map, a.tile, e.tile)
                    && (!e.has_shield() || e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0)
            });
        let mut atk_items: Vec<(f32, i16)> = Vec::new();
        let mut best_rng_caster_hvt: Option<(f32, i16)> = None;
        let mut best_unsh_2h_hvt: Option<(f32, i16)> = None;
        let mut any_hvt_or_lethal = false;
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]) as i32;
            let max_r_eff = pri.max_r + if pri.is_ranged { dl.max(0) } else { 0 };
            if d >= pri.min_r && d <= max_r_eff && (pri.is_ranged || dl.abs() <= 1) && (!pri.is_ranged || has_los(&b.map, a.tile, e.tile)) {
                if pri.is_ranged { has_ranged_shot_now = true; }
                let (rip_veto_p, rip_pen_p) = riposte_counter_risk_rs(b, uid, fi, a.tile, &pri);
                if rip_veto_p {
                    continue;
                }
                let hc = calc_hitchance(b, uid, fi, &pri) as f32 * 0.01;
                let (ehp, earm) = expected_damage_against(b, uid, fi, &pri);
                let is_lethal = (e.hp as f32) <= 0.70 * ((a.dmg_min + a.dmg_max) as f32);
                let is_unsh_2h_c = !e.has_shield() && (e.is_2h() || e.pri_max_r >= 2);
                let is_hvt = (e.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 || e.is_ranged() || (e.effects & EFF_CHAMPION) != 0 || is_unsh_2h_c;
                let is_berserker = (e.flags2 & FL2_IS_ORC_BERSERKER) != 0;
                let is_morale_vuln = !e.is_undead() && (e.morale == MORALE_WAVERING || e.morale == MORALE_BREAKING);
                let is_regen_injured = ((e.effects & EFF_UNHOLD_RACIAL) != 0 || (e.perks & PERK_PALE_REGEN) != 0) && e.hp < e.hp_max;
                let is_focus = is_side_focus_target(b, side, fi);
                if is_lethal || is_hvt || is_regen_injured || is_focus || is_berserker || is_morale_vuln {
                    any_hvt_or_lethal = true;
                }
                let (is_rc_hvt, is_2h_hvt, rng_adj) = if pri.is_ranged {
                    ranged_snipe_adjust(&a, e, is_lethal, any_unsh_or_hvt_c)
                } else {
                    (false, false, 0.0)
                };
                let arm_brk_b = if !pri.is_ranged && arm_breaker_c && e.morale != MORALE_FLEEING && (e.body_arm + e.head_arm) >= 180 {
                    28.0
                } else {
                    0.0
                };
                let flee_pen_c = if n_active_foes > 0 && e.morale == MORALE_FLEEING && !is_lethal {
                    55.0
                } else {
                    0.0
                };
                let s = enemy_threat_score(e)
                    + if is_lethal { 70.0 } else { 0.0 }
                    + if is_hvt { 24.0 } else { 0.0 }
                    + if is_berserker { 35.0 } else { 0.0 }
                    + if is_morale_vuln { 30.0 } else { 0.0 }
                    + if is_focus { 28.0 } else { 0.0 }
                    + if is_regen_injured { (1.0 - e.hp_pct()) * 65.0 + 25.0 } else { 0.0 }
                    + (1.0 - e.hp_pct()) * 42.0
                    + hc * (ehp + 0.35 * earm) * 0.55
                    + rng_adj
                    + arm_brk_b
                    - flee_pen_c
                    - rip_pen_p;
                let fu = fi as i16;
                atk_items.push((s, fu));
                if pri.is_ranged {
                    if is_rc_hvt && best_rng_caster_hvt.map_or(true, |(bs, _)| s > bs) {
                        best_rng_caster_hvt = Some((s, fu));
                    }
                    if is_2h_hvt && best_unsh_2h_hvt.map_or(true, |(bs, _)| s > bs) {
                        best_unsh_2h_hvt = Some((s, fu));
                    }
                }
            }
        }
        if !atk_items.is_empty() {
            atk_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
            // Emit Top-3 melee or Top-4 ranged focus-fire targets strictly under `ATTACK_PRIMARY_KIND (53)` with guaranteed HVT seats!
            let cap_pri = if pri.is_ranged && (best_rng_caster_hvt.is_some() || best_unsh_2h_hvt.is_some()) {
                4
            } else if atk_items.len() >= 2 || any_hvt_or_lethal {
                3
            } else {
                1
            };
            let mut picked_pri: Vec<i16> = Vec::with_capacity(cap_pri);
            if pri.is_ranged {
                for &(_, tu) in atk_items.iter().take(2) {
                    if !picked_pri.contains(&tu) {
                        picked_pri.push(tu);
                    }
                }
                if let Some((_, tu)) = best_unsh_2h_hvt {
                    if picked_pri.len() < cap_pri && !picked_pri.contains(&tu) {
                        picked_pri.push(tu);
                    }
                }
                if let Some((_, tu)) = best_rng_caster_hvt {
                    if picked_pri.len() < cap_pri && !picked_pri.contains(&tu) {
                        picked_pri.push(tu);
                    }
                }
            }
            for &(_, tu) in &atk_items {
                if picked_pri.len() >= cap_pri {
                    break;
                }
                if !picked_pri.contains(&tu) {
                    picked_pri.push(tu);
                }
            }
            for (idx, tu) in picked_pri.into_iter().enumerate() {
                push_cand_dedup(&mut alts, CandidateAction {
                    kind: ATTACK_PRIMARY_KIND,
                    dest_tile: a.tile,
                    target_uid: tu,
                    prio_q: 91 - (idx as i16) * 4,
                });
            }
        }
    }
    // 8b. Universal Secondary Single-Target Attack (`kind = 10`, `"attack_alt"`, driven by `SSID_SECONDARY_ATTACK` + `sec_flags`):
    //     Unifies Hammer Crush/Demolish Armor, Qatal Deathblow, Fencing Lunge, Flail Lash/Hail/Pound, Halberd Sunder,
    //     Gash/Gouge/Rupture, Estoc/Sword Thrust, Throw Spear, Reforged Deep Impact / Flaming Arrows, and BGP Devastating Blow!
    if a.disarm_turns == 0 {
        if let Some(alt_p) = AttackProfile::secondary_of(&a) {
            let alt_sl_id = a.secondary_attack_slot().map(|s| s.ssid).unwrap_or(SSID_SECONDARY_ATTACK);
            let ranged_ok = !alt_p.is_ranged || (my_zoc == 0 && has_usable_ammo(&a));
            let lunge_ok = !alt_p.is_lunge || !a.is_rooted();
            let dev_cd_ok = (alt_p.sec_flags & SEC_FL_DEVASTATING_BLOW) == 0 || b.round > a.devastating_cd_until;
            if !a.is_live_slot_root_unusable(alt_sl_id)
                && ranged_ok
                && lunge_ok
                && dev_cd_ok
                && a.ap >= alt_p.ap_cost
                && (!a.uses_fatigue() || a.fat + alt_p.fat_cost <= a.fat_max)
            {
                let sf = alt_p.sec_flags;
                let mut alt_items: Vec<(f32, i16)> = Vec::new();
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    let dl_s = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]) as i32;
                    let max_r_eff = alt_p.max_r + if alt_p.is_ranged { dl_s.max(0) } else { 0 };
                    if d < alt_p.min_r || d > max_r_eff {
                        continue;
                    }
                    let alt_atk_tile = if alt_p.is_lunge {
                        let ldest = find_lunge_dest(b, a.tile, e.tile);
                        if ldest < 0 || zoc_count_at(b, ldest, side) >= 3 {
                            continue;
                        }
                        ldest
                    } else {
                        if alt_p.is_ranged {
                            if !has_los(&b.map, a.tile, e.tile) {
                                continue;
                            }
                        } else if dl_s.abs() > 1 {
                            continue;
                        }
                        a.tile
                    };
                    let (rip_veto_a, rip_pen_a) = riposte_counter_risk_rs(b, uid, fi, alt_atk_tile, &alt_p);
                    if rip_veto_a {
                        continue;
                    }
                    let hc = calc_hitchance(b, uid, fi, &alt_p) as f32 * 0.01;
                    let (ehp, earm) = expected_damage_against(b, uid, fi, &alt_p);
                    let focus_b = if is_side_focus_target(b, side, fi) { 24.0 } else { 0.0 };
                    let s_opt = if (sf & SEC_FL_MIN10_ARMOR_ONLY) != 0 {
                        if e.body_arm >= 90 || e.head_arm >= 90 {
                            Some(hc * earm * 0.85 + (e.body_arm.max(e.head_arm) as f32) * 0.22 + enemy_threat_score(e) * 0.45 + focus_b)
                        } else {
                            None
                        }
                    } else if (sf & SEC_FL_DEATHBLOW) != 0 {
                        if deathblow_applies(e) {
                            Some(hc * (ehp + 0.35 * earm) * 1.15 + 45.0 + enemy_threat_score(e) * 0.50 + focus_b)
                        } else {
                            None
                        }
                    } else if (sf & SEC_FL_FORCE_HEAD) != 0 {
                        let soft_head = e.head_arm + 25 < e.body_arm || e.head_arm <= 55;
                        let sh_bypass = e.has_shield() && (e.effects & EFF_SHIELDWALL) == 0;
                        if soft_head || sh_bypass {
                            Some(
                                hc * (ehp + 0.30 * earm) * 0.90
                                    + if e.head_arm <= 40 { 45.0 } else { 0.0 }
                                    + if sh_bypass { 28.0 } else { 0.0 }
                                    + enemy_threat_score(e) * 0.45
                                    + focus_b,
                            )
                        } else {
                            None
                        }
                    } else if (sf & SEC_FL_BLEED_GASH) != 0 {
                        if !e.is_undead() && e.body_arm <= 85 {
                            Some(hc * ehp * 0.90 + if (e.flags & FL_IMM_BLEED) == 0 { 32.0 } else { 0.0 } + enemy_threat_score(e) * 0.45 + focus_b)
                        } else {
                            None
                        }
                    } else if (sf & SEC_FL_LUNGE) != 0 {
                        Some(
                            hc * (ehp + 0.30 * earm) * 0.85
                                + if e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0 { 45.0 } else { 0.0 }
                                + enemy_threat_score(e) * 0.45
                                + focus_b,
                        )
                    } else if (sf & SEC_FL_SHIELD_BREAK) != 0 {
                        let sh_b = if e.has_shield() { 38.0 } else { 0.0 };
                        Some(hc * (ehp + 0.45 * earm) * 0.92 + sh_b + enemy_threat_score(e) * 0.45 + focus_b)
                    } else if (sf & SEC_FL_DEVASTATING_BLOW) != 0 {
                        Some(hc * (ehp + 0.45 * earm) * 1.10 + 48.0 + enemy_threat_score(e) * 0.50 + focus_b)
                    } else if (sf & SEC_FL_GOUGE) != 0 {
                        let bl_b = if !e.is_undead() && (e.flags & FL_IMM_BLEED) == 0 { 36.0 } else { 0.0 };
                        Some(hc * (ehp + 0.35 * earm) * 0.92 + bl_b + enemy_threat_score(e) * 0.45 + focus_b)
                    } else if (sf & SEC_FL_DEEP_IMPACT) != 0 {
                        let deb_b = if e.is_2h() || (e.flags & FL_HVT_ELITE) != 0 { 38.0 } else { 14.0 };
                        Some(hc * (ehp + 0.40 * earm) * 0.92 + deb_b + enemy_threat_score(e) * 0.45 + focus_b)
                    } else if (sf & SEC_FL_FLAMING_ARROWS) != 0 {
                        let mor_b = if !e.is_undead() && e.morale != MORALE_IGNORE { 34.0 } else { 8.0 };
                        Some(hc * (ehp + 0.35 * earm) * 0.90 + mor_b + enemy_threat_score(e) * 0.45 + focus_b)
                    } else if (sf & SEC_FL_DEEP_OR_POUND) != 0 {
                        let deb_b = if e.is_2h() || (e.flags & FL_HVT_ELITE) != 0 { 32.0 } else { 10.0 };
                        Some(hc * (ehp + 0.40 * earm) * 0.90 + deb_b + enemy_threat_score(e) * 0.45 + focus_b)
                    } else {
                        Some(hc * (ehp + 0.45 * earm) * 0.88 + enemy_threat_score(e) * 0.45 + focus_b)
                    };
                    if let Some(sc) = s_opt {
                        alt_items.push((sc - rip_pen_a, fi as i16));
                    }
                }
                push_top_targets(&mut alts, &mut alt_items, 2, 10, a.tile, 91, 7);
            }
        }
    }

    // 8b2. Gen 88 (#29 & #30): Standalone Pale Soul Strike (80), Soul Chain (81), Soul Bind (82) for frontline/champion holders
    if (a.skills & SK_PALE_SOUL_STRIKE) != 0 && a.disarm_turns == 0 && !a.is_live_slot_root_unusable(SSID_PALE_SOUL_STRIKE) {
        let (ss_ap, ss_fat) = a.slot_ap_fat(SSID_PALE_SOUL_STRIKE, 6, 16);
        let (ss_rmin, ss_rmax) = a.slot_range(SSID_PALE_SOUL_STRIKE, 1, 2);
        if a.ap >= ss_ap && (!a.uses_fatigue() || a.fat + ss_fat <= a.fat_max) {
            let mut ss_items: Vec<(f32, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if d >= ss_rmin && d <= ss_rmax && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 {
                    ss_items.push((enemy_threat_score(e) + if e.prey_turns == 0 { 28.0 } else { 0.0 }, fi as i16));
                }
            }
            push_top_targets(&mut alts, &mut ss_items, 2, PALE_SOUL_STRIKE_KIND, a.tile, 92, 8);
        }
    }
    if (a.skills & SK_PALE_SOUL_CHAIN) != 0 && b.soul_chain_avail != 0 && b.soul_chain_marked_uid < 0 && !a.is_live_slot_root_unusable(SSID_PALE_SOUL_CHAIN) {
        let (sc_ap, sc_fat) = a.slot_ap_fat(SSID_PALE_SOUL_CHAIN, 4, 16);
        let (sc_rmin, sc_rmax) = a.slot_range(SSID_PALE_SOUL_CHAIN, 1, 6);
        let thr = if b.soul_chain_thr > 0 { b.soul_chain_thr as i32 } else { 30 };
        if a.ap >= sc_ap && (!a.uses_fatigue() || a.fat + sc_fat <= a.fat_max) {
            let mut sc_items: Vec<(f32, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (e.flags2 & FL2_SOUL_COLLECTIBLE) != 0 && d >= sc_rmin && d <= sc_rmax && (e.hp as i32) * 100 <= (e.hp_max.max(1) as i32) * thr {
                    sc_items.push((enemy_threat_score(e) + 40.0, fi as i16));
                }
            }
            push_top_targets(&mut alts, &mut sc_items, 2, PALE_SOUL_CHAIN_KIND, a.tile, 95, 8);
        }
    }
    if (a.skills & SK_PALE_SOUL_BIND) != 0 && b.soul_bind_avail != 0 && b.soul_bind_used == 0 && b.n_actors < MAX_ACTORS && !a.is_live_slot_root_unusable(SSID_PALE_SOUL_BIND) {
        let (sb_ap, sb_fat) = a.slot_ap_fat(SSID_PALE_SOUL_BIND, 4, 20);
        let (sb_rmin, sb_rmax) = a.slot_range(SSID_PALE_SOUL_BIND, 1, 99);
        if a.ap >= sb_ap && (!a.uses_fatigue() || a.fat + sb_fat <= a.fat_max) {
            let mut sb_items: Vec<(f32, i16)> = Vec::new();
            for t in 0..b.map.n_tiles {
                let cf = b.corpse_tile[t];
                let d = b.map.tile_dist(a.tile, t as i16);
                if (cf & CORPSE_PRESENT) != 0 && (cf & CORPSE_GUARD) == 0 && (cf & CORPSE_SOULBIND) != 0 && b.occ_actor[t] < 0 && d >= sb_rmin && d <= sb_rmax {
                    sb_items.push(((b.corpse_max_hp[t] as f32) + (b.corpse_armor[t] as f32), t as i16));
                }
            }
            push_top_tiles(&mut alts, &mut sb_items, 2, PALE_SOUL_BIND_KIND, 96, 8);
        }
    }

    // 8c. Category 2 & 3 Tactical Actives, Ally Rescue, Alchemy Bombs & Unleash Pets (`62..=71`)
    // (62) `rf_hook_shield`: Gen 88 (#40) r=1..2, reject hooked & linked shieldwall
    if (a.tac_abil_mask & TAC_HOOK_SHIELD) != 0 && a.disarm_turns == 0 && !a.is_live_slot_root_unusable(SSID_HOOK_SHIELD) {
        let (hs_ap, hs_fat) = a.slot_ap_fat(SSID_HOOK_SHIELD, 3, 25);
        let (hs_rmin, hs_rmax) = a.slot_range(SSID_HOOK_SHIELD, 1, (a.pri_max_r as i32).clamp(1, 2));
        if a.ap >= hs_ap && (!a.uses_fatigue() || a.fat + hs_fat <= a.fat_max) {
            let mut items: Vec<(f32, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if e.has_shield()
                    && (e.effects & EFF_HOOKED_SHIELD) == 0
                    && !has_linked_shieldwall(b, fi)
                    && d >= hs_rmin
                    && d <= hs_rmax
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    let s = (e.sh_mdef as f32) * 2.5 + if (e.effects & EFF_SHIELDWALL) != 0 { 45.0 } else { 15.0 } + enemy_threat_score(e) * 0.35;
                    items.push((s, fi as i16));
                }
            }
            push_top_targets(&mut alts, &mut items, 2, HOOK_SHIELD_KIND, a.tile, 89, 8);
        }
    }
    // (63) Player `line_breaker` / `rf_line_breaker` / `rf_line_breaker_onslaught` (Gen 88 #26: `PERK2_ONSLAUGHT_TEMP_LB`)
    if ((a.flags2 & FL2_HAS_LINE_BREAKER) != 0 || (a.perks2 & PERK2_ONSLAUGHT_TEMP_LB) != 0) && !a.is_rooted() && !a.is_live_slot_root_unusable(SSID_LINE_BREAKER) {
        let (lb_ap, lb_fat) = a.slot_ap_fat(SSID_LINE_BREAKER, 4, 30);
        if a.ap >= lb_ap && (!a.uses_fatigue() || a.fat + lb_fat <= a.fat_max) {
            let mut items: Vec<(f32, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                    && (e.flags & FL_IMM_KB) == 0 && !e.is_rooted()
                    && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                    && has_valid_knockback_dest(b, a.tile, e.tile)
                {
                    let breaks = (e.effects & (EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE)) != 0;
                    if breaks || b.map.levels[e.tile as usize] > b.map.levels[a.tile as usize] || e.has_shield() {
                        let s = enemy_threat_score(e) + if breaks { 45.0 } else { 15.0 };
                        items.push((s, fi as i16));
                    }
                }
            }
            push_top_targets(&mut alts, &mut items, 2, LINE_BREAKER_KIND, a.tile, 88, 8);
        }
    }
    // (64) `rf_swordmaster_tackle`
    if (a.tac_abil_mask & TAC_SM_TACKLE) != 0 && !a.is_rooted() && !a.is_live_slot_root_unusable(SSID_SM_TACKLE) {
        let (tc_ap, tc_fat) = a.slot_ap_fat(SSID_SM_TACKLE, 6, 15);
        if a.ap >= tc_ap && (!a.uses_fatigue() || a.fat + tc_fat <= a.fat_max) {
            let mut items: Vec<(f32, i16)> = Vec::new();
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                    && !e.is_rooted()
                {
                    let s = enemy_threat_score(e)
                        + if !e.is_stunned() && (e.flags & FL_IMM_STUN) == 0 { 35.0 } else { 0.0 };
                    items.push((s, fi as i16));
                }
            }
            push_top_targets(&mut alts, &mut items, 2, SM_TACKLE_KIND, a.tile, 91, 8);
        }
    }
    // (65) Swordmaster Stances (`half_swording` vs heavy armor, `reverse_grip` vs stunnable threat, `meisterhau` for displacement/control)
    if (a.tac_abil_mask & (TAC_SM_STANCE_HS | TAC_SM_STANCE_RG | TAC_SM_STANCE_MH)) != 0 {
        if (a.tac_abil_mask & TAC_SM_STANCE_HS) != 0
            && a.sm_stance != SM_STANCE_HALF_SWORD as u8
            && !a.is_live_slot_root_unusable(SSID_SM_STANCE_HS)
        {
            let (st_ap, st_fat) = a.slot_ap_fat(SSID_SM_STANCE_HS, 3, 1);
            if a.ap >= st_ap + 4 && (!a.uses_fatigue() || a.fat + st_fat <= a.fat_max) {
                let has_heavy = foes[..nf].iter().any(|&fi| b.map.tile_dist(a.tile, b.actors[fi].tile) <= 2 && b.actors[fi].body_arm >= 160);
                if has_heavy {
                    push_cand_dedup(&mut alts, CandidateAction { kind: SM_STANCE_KIND, dest_tile: SM_STANCE_HALF_SWORD, target_uid: -1, prio_q: 84 });
                }
            }
        }
        if (a.tac_abil_mask & TAC_SM_STANCE_RG) != 0
            && a.sm_stance != SM_STANCE_REVERSE_GRIP as u8
            && !a.is_live_slot_root_unusable(SSID_SM_STANCE_RG)
        {
            let (st_ap, st_fat) = a.slot_ap_fat(SSID_SM_STANCE_RG, 3, 1);
            if a.ap >= st_ap + 4 && (!a.uses_fatigue() || a.fat + st_fat <= a.fat_max) {
                let has_stun_t = foes[..nf].iter().any(|&fi| b.map.tile_dist(a.tile, b.actors[fi].tile) <= 2 && (b.actors[fi].flags & FL_IMM_STUN) == 0 && (b.actors[fi].flags & FL_HVT_ELITE) != 0);
                if has_stun_t {
                    push_cand_dedup(&mut alts, CandidateAction { kind: SM_STANCE_KIND, dest_tile: SM_STANCE_REVERSE_GRIP, target_uid: -1, prio_q: 83 });
                }
            }
        }
        if (a.tac_abil_mask & TAC_SM_STANCE_MH) != 0
            && a.sm_stance != SM_STANCE_MEISTERHAU as u8
            && !a.is_live_slot_root_unusable(SSID_SM_STANCE_MH)
        {
            let (st_ap, st_fat) = a.slot_ap_fat(SSID_SM_STANCE_MH, 3, 1);
            if a.ap >= st_ap && (!a.uses_fatigue() || a.fat + st_fat <= a.fat_max) && min_foe_d_pre <= 3 {
                push_cand_dedup(&mut alts, CandidateAction { kind: SM_STANCE_KIND, dest_tile: SM_STANCE_MEISTERHAU, target_uid: -1, prio_q: 83 });
            }
        }
    }
    // (66) Officer & BGP Targeted Ally Commands (`rf_command`, `rf_encourage`, `bgp_discerning`, 3 independent `bgp_seal_*`)
    if (a.tac_abil_mask & (TAC_RF_COMMAND | TAC_RF_ENCOURAGE | TAC_BGP_DISCERNING | TAC_BGP_SEAL_ANY)) != 0 {
        if b.round <= 1 && (a.tac_abil_mask & TAC_BGP_SEAL_ANY) != 0 {
            for (sub_s, tac_b, seal_ssid) in [
                (OFF_SUB_BGP_SEAL_VANGUARD, TAC_BGP_SEAL_VANGUARD, SSID_BGP_SEAL_VANGUARD),
                (OFF_SUB_BGP_SEAL_CENTER, TAC_BGP_SEAL_CENTER, SSID_BGP_SEAL_CENTER),
                (OFF_SUB_BGP_SEAL_SHADOW, TAC_BGP_SEAL_SHADOW, SSID_BGP_SEAL_SHADOW),
            ] {
                if (a.tac_abil_mask & tac_b) == 0 || a.is_live_slot_root_unusable(seal_ssid) {
                    continue;
                }
                let (s_ap, s_fat) = a.slot_ap_fat(seal_ssid, 0, 0);
                let (s_rmin, s_rmax) = a.slot_range(seal_ssid, 1, 8);
                if a.ap < s_ap || (a.uses_fatigue() && a.fat + s_fat > a.fat_max) {
                    continue;
                }
                let mut best_seal: Option<(f32, i16)> = None;
                for au in 0..b.n_actors {
                    if au == uid { continue; }
                    let al = &b.actors[au];
                    if al.alive() && al.side == side && !al.is_summon() && (al.flags & FL_BEAST) == 0
                        && (al.effects & EFF_BGP_SEAL_ANY) == 0 && al.tile >= 0
                        && (s_rmin..=s_rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                    {
                        let sc = match sub_s {
                            OFF_SUB_BGP_SEAL_VANGUARD => (al.dmg_max as f32) + if !al.has_shield() && !al.is_ranged() { 45.0 } else { 0.0 } + if al.is_2h() { 25.0 } else { 0.0 },
                            OFF_SUB_BGP_SEAL_CENTER => (al.mdef as f32) * 2.0 + if al.has_shield() { 45.0 } else { 0.0 } + (al.body_arm as f32) * 0.1,
                            _ => (al.init as f32) * 0.5 + (al.msk.max(al.rsk) as f32) + if (al.perks & PERK_DUELIST) != 0 || al.is_ranged() { 25.0 } else { 0.0 },
                        };
                        if best_seal.map_or(true, |(bs, _)| sc > bs) { best_seal = Some((sc, au as i16)); }
                    }
                }
                if let Some((_, au)) = best_seal {
                    push_cand_dedup(&mut alts, CandidateAction { kind: OFFICER_CMD_KIND, dest_tile: sub_s, target_uid: au, prio_q: 97 });
                }
            }
        }
        if (a.tac_abil_mask & TAC_RF_COMMAND) != 0 && !a.is_live_slot_root_unusable(SSID_RF_COMMAND) {
            let (c_ap, c_fat) = a.slot_ap_fat(SSID_RF_COMMAND, 5, 20);
            let (c_rmin, c_rmax) = a.slot_range(SSID_RF_COMMAND, 1, 3);
            if a.ap >= c_ap && (!a.uses_fatigue() || a.fat + c_fat <= a.fat_max) {
                let mut best_cmd: Option<(f32, i16)> = None;
                for au in 0..b.n_actors {
                    if au == uid { continue; }
                    let al = &b.actors[au];
                    if al.alive() && al.side == side && !al.is_summon() && al.is_turn_done == 0
                        && !al.is_stunned() && al.morale != MORALE_FLEEING && (al.effects & EFF_RF_COMMANDED) == 0
                        && al.tile >= 0 && (c_rmin..=c_rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                    {
                        let sc = (al.dmg_max as f32) + if zoc_count_at(b, al.tile, side) >= 1 { 35.0 } else { 0.0 } + if al.is_2h() { 25.0 } else { 0.0 };
                        if best_cmd.map_or(true, |(bs, _)| sc > bs) { best_cmd = Some((sc, au as i16)); }
                    }
                }
                if let Some((_, au)) = best_cmd {
                    push_cand_dedup(&mut alts, CandidateAction { kind: OFFICER_CMD_KIND, dest_tile: OFF_SUB_COMMAND, target_uid: au, prio_q: 89 });
                }
            }
        }
        if (a.tac_abil_mask & TAC_RF_ENCOURAGE) != 0
            && (a.effects & EFF_ENCOURAGE_SPENT) == 0
            && !a.is_live_slot_root_unusable(SSID_RF_ENCOURAGE)
        {
            let (e_ap, e_fat) = a.slot_ap_fat(SSID_RF_ENCOURAGE, 4, 15);
            let (e_rmin, e_rmax) = a.slot_range(SSID_RF_ENCOURAGE, 1, 2);
            if a.ap >= e_ap && (!a.uses_fatigue() || a.fat + e_fat <= a.fat_max) {
                let mut best_enc: Option<(f32, i16)> = None;
                for au in 0..b.n_actors {
                    if au == uid { continue; }
                    let al = &b.actors[au];
                    let dist_e = if al.tile >= 0 { b.map.tile_dist(a.tile, al.tile) } else { 99 };
                    if al.alive() && al.side == side && !al.is_undead() && !al.is_stunned()
                        && al.morale != MORALE_FLEEING && al.morale != MORALE_IGNORE && al.morale < MORALE_CONFIDENT
                        && al.morale <= MORALE_WAVERING
                        && (e_rmin..=e_rmax).contains(&dist_e)
                        && (a.morale as i32) - (al.morale as i32) >= dist_e
                    {
                        let sc = (MORALE_STEADY - al.morale) as f32 * 40.0 + (al.dmg_max as f32) * 0.5;
                        if best_enc.map_or(true, |(bs, _)| sc > bs) { best_enc = Some((sc, au as i16)); }
                    }
                }
                if let Some((_, au)) = best_enc {
                    push_cand_dedup(&mut alts, CandidateAction { kind: OFFICER_CMD_KIND, dest_tile: OFF_SUB_ENCOURAGE, target_uid: au, prio_q: 92 });
                }
            }
        }
        if (a.tac_abil_mask & TAC_BGP_DISCERNING) != 0
            && !a.is_live_slot_root_unusable(SSID_BGP_DISCERNING)
            && ((a.flags2 & FL2_LIVE_SKILLS) == 0 || a.discerning_uses_left > 0)
        {
            let (d_ap, d_fat) = a.slot_ap_fat(SSID_BGP_DISCERNING, 3, 8);
            let (d_rmin, d_rmax) = a.slot_range(SSID_BGP_DISCERNING, 1, 4);
            if a.ap >= d_ap && (!a.uses_fatigue() || a.fat + d_fat <= a.fat_max) {
                let mut best_dis: Option<(f32, i16)> = None;
                for au in 0..b.n_actors {
                    if au == uid { continue; }
                    let al = &b.actors[au];
                    if al.alive() && al.side == side && !al.is_summon() && (al.flags & FL_BEAST) == 0
                        && (al.effects & EFF_BGP_VESSEL) == 0
                        && al.tile >= 0 && (d_rmin..=d_rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                    {
                        let sc = (al.dmg_max as f32) + if al.is_2h() { 25.0 } else { 15.0 };
                        if best_dis.map_or(true, |(bs, _)| sc > bs) { best_dis = Some((sc, au as i16)); }
                    }
                }
                if let Some((_, au)) = best_dis {
                    push_cand_dedup(&mut alts, CandidateAction { kind: OFFICER_CMD_KIND, dest_tile: OFF_SUB_BGP_DISCERNING, target_uid: au, prio_q: 86 });
                }
            }
        }
    }
    // (67) Company-wide Orders / Cries (`rf_blitzkrieg`, `rf_onslaught`, `bgp_hunting_hour`, `voice_of_davkul`, `sb_miracle_skill`)
    if (a.tac_abil_mask & TAC_RF_BLITZKRIEG) != 0 && !a.is_live_slot_root_unusable(SSID_RF_BLITZKRIEG) {
        let (o_ap, o_fat) = a.slot_ap_fat(SSID_RF_BLITZKRIEG, 7, 30);
        if a.ap >= o_ap && (!a.uses_fatigue() || a.fat + o_fat <= a.fat_max) && min_foe_d_pre <= 5 {
            push_cand_dedup(&mut alts, CandidateAction { kind: COMPANY_ORDER_KIND, dest_tile: ORD_SUB_BLITZKRIEG, target_uid: -1, prio_q: 90 });
        }
    }
    if (a.tac_abil_mask & TAC_RF_ONSLAUGHT) != 0 && !a.is_live_slot_root_unusable(SSID_RF_ONSLAUGHT) {
        let (o_ap, o_fat) = a.slot_ap_fat(SSID_RF_ONSLAUGHT, 7, 30);
        if a.ap >= o_ap && (!a.uses_fatigue() || a.fat + o_fat <= a.fat_max) && (engaged_allies_pre >= 2 || min_foe_d_pre <= 3) {
            push_cand_dedup(&mut alts, CandidateAction { kind: COMPANY_ORDER_KIND, dest_tile: ORD_SUB_ONSLAUGHT, target_uid: -1, prio_q: 91 });
        }
    }
    if (a.tac_abil_mask & TAC_BGP_HUNTING_HOUR) != 0 && !a.is_live_slot_root_unusable(SSID_BGP_HUNTING_HOUR) {
        let (o_ap, o_fat) = a.slot_ap_fat(SSID_BGP_HUNTING_HOUR, 4, 25);
        if a.ap >= o_ap && (!a.uses_fatigue() || a.fat + o_fat <= a.fat_max) && (engaged_allies_pre >= 1 || a.fat >= a.fat_max / 2) {
            push_cand_dedup(&mut alts, CandidateAction { kind: COMPANY_ORDER_KIND, dest_tile: ORD_SUB_HUNTING_HOUR, target_uid: -1, prio_q: 92 });
        }
    }
    if (a.tac_abil_mask & TAC_VOICE_DAVKUL) != 0 && !a.is_live_slot_root_unusable(SSID_VOICE_DAVKUL) {
        let (o_ap, o_fat) = a.slot_ap_fat(SSID_VOICE_DAVKUL, 5, 15);
        if a.ap >= o_ap && (!a.uses_fatigue() || a.fat + o_fat <= a.fat_max) {
            let fatigued_n = (0..b.n_actors).filter(|&j| b.actors[j].alive() && b.actors[j].side == side && b.actors[j].tile >= 0 && b.map.tile_dist(a.tile, b.actors[j].tile) <= 4 && b.actors[j].fat >= 40).count();
            if fatigued_n >= 2 {
                push_cand_dedup(&mut alts, CandidateAction { kind: COMPANY_ORDER_KIND, dest_tile: ORD_SUB_VOICE_DAVKUL, target_uid: -1, prio_q: 87 });
            }
        }
    }
    if (a.tac_abil_mask & TAC_SB_MIRACLE) != 0 && !a.is_live_slot_root_unusable(SSID_SB_MIRACLE) {
        let (o_ap, o_fat) = a.slot_ap_fat(SSID_SB_MIRACLE, 4, 15);
        if a.ap >= o_ap && (!a.uses_fatigue() || a.fat + o_fat <= a.fat_max) {
            let needy_n = (0..b.n_actors).filter(|&j| {
                let al = &b.actors[j];
                al.alive() && al.side == side && al.tile >= 0 && b.map.tile_dist(a.tile, al.tile) <= 2 && (al.hp < al.hp_max || al.fat >= 25)
            }).count();
            if needy_n >= 2 {
                push_cand_dedup(&mut alts, CandidateAction { kind: COMPANY_ORDER_KIND, dest_tile: ORD_SUB_SB_MIRACLE, target_uid: -1, prio_q: 92 });
            }
        }
    }
    // (68) Self Tactical Buffs / Consumables / Adjust Dented Armor
    if (a.tac_abil_mask & TAC_BETWEEN_EYES) != 0 && (a.effects & EFF_BETWEEN_THE_EYES) == 0 && !a.is_live_slot_root_unusable(SSID_BETWEEN_EYES) {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_BETWEEN_EYES, 2, 10);
        if a.ap >= b_ap + (a.pri_ap as i16).max(4) && my_zoc >= 1 && (!a.uses_fatigue() || a.fat + b_fat + 15 <= a.fat_max) {
            push_cand_dedup(&mut alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_BETWEEN_EYES, target_uid: -1, prio_q: 86 });
        }
    }
    if (a.tac_abil_mask & TAC_CHEAP_TRICK) != 0 && (a.effects & EFF_CHEAP_TRICK) == 0 && a.cheap_trick_spent == 0 && !a.is_live_slot_root_unusable(SSID_CHEAP_TRICK) {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_CHEAP_TRICK, 0, 10);
        if my_zoc >= 1 && a.ap >= b_ap + (a.pri_ap as i16).max(4) && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max) {
            let low_hp_adj = foes[..nf].iter().any(|&fi| b.map.tile_dist(a.tile, b.actors[fi].tile) == 1 && b.actors[fi].hp <= 22);
            if low_hp_adj {
                push_cand_dedup(&mut alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_CHEAP_TRICK, target_uid: -1, prio_q: 87 });
            }
        }
    }
    if (a.tac_abil_mask & TAC_RF_SPRINT) != 0 && (a.effects & EFF_SPRINT) == 0 && !a.is_live_slot_root_unusable(SSID_RF_SPRINT) {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_RF_SPRINT, 0, 10);
        if my_zoc == 0 && !a.is_rooted() && a.ap >= b_ap + 6 && min_foe_d_pre >= 4 && (!a.uses_fatigue() || a.fat + b_fat + 15 <= a.fat_max) {
            push_cand_dedup(&mut alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_SPRINT, target_uid: -1, prio_q: 82 });
        }
    }
    if (a.tac_abil_mask & TAC_TAUNT) != 0 && !a.is_live_slot_root_unusable(SSID_TAUNT) {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_TAUNT, 4, 15);
        if a.has_shield() && my_zoc >= 1 && a.ap >= b_ap && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max) {
            push_cand_dedup(&mut alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_TAUNT, target_uid: -1, prio_q: 84 });
        }
    }
    if (a.tac_abil_mask & TAC_FALCON) != 0 && !a.is_live_slot_root_unusable(SSID_FALCON) {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_FALCON, 3, 15);
        if b.round <= 2 && my_zoc == 0 && a.ap >= b_ap && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max) {
            push_cand_dedup(&mut alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_FALCON, target_uid: -1, prio_q: 85 });
        }
    }
    if (a.tac_abil_mask & TAC_MUSHROOMS) != 0 && (a.effects & EFF_MUSHROOMS) == 0 && !a.is_live_slot_root_unusable(SSID_MUSHROOMS) {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_MUSHROOMS, 3, 5);
        if a.ap >= b_ap && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max) && min_foe_d_pre <= 5 {
            push_cand_dedup(&mut alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_MUSHROOMS, target_uid: -1, prio_q: 85 });
        }
    }
    if (a.tac_abil_mask & TAC_ANTIDOTE) != 0
        && (a.poison_turns > 0
            || (a.effects & EFF_POISONED) != 0
            || a.spider_poison_turns > 0
            || (a.effects2 & EFF2_SPIDER_POISON) != 0
            || a.undead_poison_turns > 0
            || a.corpse_poison_turns > 0)
        && !a.is_live_slot_root_unusable(SSID_ANTIDOTE)
    {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_ANTIDOTE, 3, 5);
        if a.ap >= b_ap && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max) {
            push_cand_dedup(&mut alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_ANTIDOTE, target_uid: -1, prio_q: 93 });
        }
    }
    if (a.tac_abil_mask & TAC_ADJUST_ARMOR) != 0
        && (a.effects & EFF_DENTED_ARMOR) != 0
        && my_zoc == 0
        && !a.is_live_slot_root_unusable(SSID_ADJUST_ARMOR)
    {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_ADJUST_ARMOR, 7, 30);
        if a.ap >= b_ap && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max) {
            push_cand_dedup(&mut alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_ADJUST_ARMOR, target_uid: -1, prio_q: 88 });
        }
    }
    if (a.tac_abil_mask & TAC_RF_BEARDED_BLADE) != 0
        && (a.effects2 & EFF2_BEARDED_BLADE) == 0
        && a.disarm_turns == 0
        && !a.is_live_slot_root_unusable(SSID_RF_BEARDED_BLADE)
    {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_RF_BEARDED_BLADE, 3, 15);
        if a.ap >= b_ap
            && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max)
            && (my_zoc >= 1
                || foes[..nf].iter().any(|&fi| {
                    let e = &b.actors[fi];
                    !e.is_ranged() && e.pri_is_wep != 0 && b.map.tile_dist(a.tile, e.tile) <= 2
                }))
        {
            push_cand_dedup(&mut alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_BEARDED_BLADE, target_uid: -1, prio_q: 86 });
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
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_RF_FOLLOW_UP, 4, 30);
        if a.ap >= b_ap && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max) && min_foe_d_pre <= 3 {
            push_cand_dedup(&mut alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_FOLLOW_UP, target_uid: -1, prio_q: 87 });
        }
    }
    // (69) Ally Rescue & Heals (`break_ally_free`, `wake_ally`, `bandage_ally`, `adjust_dented_armor_ally`, `sb_heal_skill`, `pale_marrow_paste`)
    if a.ap >= 3 {
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb < 0 || b.occ_actor[nb as usize] < 0 { continue; }
            if (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() > 1 { continue; }
            let au = b.occ_actor[nb as usize] as usize;
            let al = &b.actors[au];
            if !al.alive() || al.side != side || al.non_combatant() { continue; }
            let (wk_ap, wk_fat) = a.slot_ap_fat(SSID_WAKE_ALLY, 4, 10);
            let (bf_ap, bf_fat) = a.slot_ap_fat(SSID_BREAK_ALLY_FREE, 4, 15);
            let (bd_ap, bd_fat) = a.slot_ap_fat(SSID_BANDAGE_ALLY, 4, 10);
            let (ad_ap, ad_fat) = a.slot_ap_fat(SSID_ADJUST_ARMOR_ALLY, 7, 20);
            let (mp_ap, mp_fat) = a.slot_ap_fat(SSID_MARROW_PASTE, 4, 10);
            if al.is_sleeping() && a.ap >= wk_ap && !a.is_live_slot_root_unusable(SSID_WAKE_ALLY) && (!a.uses_fatigue() || a.fat + wk_fat <= a.fat_max) {
                push_cand_dedup(&mut alts, CandidateAction { kind: ALLY_RESCUE_KIND, dest_tile: RESC_SUB_WAKE_ALLY, target_uid: au as i16, prio_q: 97 });
            } else if al.is_rooted() && a.ap >= bf_ap && !a.is_live_slot_root_unusable(SSID_BREAK_ALLY_FREE) && (!a.uses_fatigue() || a.fat + bf_fat <= a.fat_max)
                && ((a.tac_abil_mask & TAC_BREAK_ALLY_FREE) != 0 || zoc_count_at(b, al.tile, side) >= 1 || al.hp_pct() < 0.70)
            {
                push_cand_dedup(&mut alts, CandidateAction { kind: ALLY_RESCUE_KIND, dest_tile: RESC_SUB_BREAK_FREE, target_uid: au as i16, prio_q: 95 });
            } else if (a.tac_abil_mask & TAC_BANDAGE_ALLY) != 0 && a.ap >= bd_ap && !a.is_live_slot_root_unusable(SSID_BANDAGE_ALLY) && al.bleed_stacks > 0 && {
                let bdmg = ((al.bleed_stacks as f32) * al.rf_bleeding_mult()).floor() as i16;
                bdmg >= 6 || (bdmg >= 2 && al.hp <= bdmg * 3 + 15)
            } && (!a.uses_fatigue() || a.fat + bd_fat <= a.fat_max) {
                push_cand_dedup(&mut alts, CandidateAction { kind: ALLY_RESCUE_KIND, dest_tile: RESC_SUB_BANDAGE, target_uid: au as i16, prio_q: 96 });
            }
            if (a.tac_abil_mask & TAC_ADJUST_ARMOR_ALLY) != 0
                && (al.effects & EFF_DENTED_ARMOR) != 0
                && my_zoc == 0
                && zoc_count_at(b, al.tile, al.side) == 0
                && a.ap >= ad_ap
                && !a.is_live_slot_root_unusable(SSID_ADJUST_ARMOR_ALLY)
                && (!a.uses_fatigue() || a.fat + ad_fat <= a.fat_max)
            {
                push_cand_dedup(&mut alts, CandidateAction { kind: ALLY_RESCUE_KIND, dest_tile: RESC_SUB_ADJUST_ARMOR_ALLY, target_uid: au as i16, prio_q: 88 });
            }
            if (a.tac_abil_mask & TAC_MARROW_PASTE) != 0
                && al.is_undead()
                && (al.hp_pct() < 0.75 || al.bleed_stacks > 0)
                && a.ap >= mp_ap
                && !a.is_live_slot_root_unusable(SSID_MARROW_PASTE)
                && (!a.uses_fatigue() || a.fat + mp_fat <= a.fat_max)
            {
                push_cand_dedup(&mut alts, CandidateAction { kind: ALLY_RESCUE_KIND, dest_tile: RESC_SUB_MARROW_PASTE, target_uid: au as i16, prio_q: 91 });
            }
        }
        if (a.tac_abil_mask & TAC_BANDAGE_ALLY) != 0 && !a.is_live_slot_root_unusable(SSID_BANDAGE_ALLY) {
            let (bd_ap, bd_fat) = a.slot_ap_fat(SSID_BANDAGE_ALLY, 4, 10);
            let self_bdmg = ((a.bleed_stacks as f32) * a.rf_bleeding_mult()).floor() as i16;
            if a.ap >= bd_ap && a.bleed_stacks > 0 && (self_bdmg >= 6 || (self_bdmg >= 2 && a.hp <= self_bdmg * 3 + 15)) && (!a.uses_fatigue() || a.fat + bd_fat <= a.fat_max) {
                push_cand_dedup(&mut alts, CandidateAction { kind: ALLY_RESCUE_KIND, dest_tile: RESC_SUB_BANDAGE, target_uid: uid as i16, prio_q: 96 });
            }
        }
        if (a.tac_abil_mask & TAC_SB_HEAL) != 0
            && !a.is_live_slot_root_unusable(SSID_SB_HEAL)
            && ((a.flags2 & FL2_LIVE_SKILLS) == 0 || a.sb_heal_charges > 0)
        {
            let (sh_ap, sh_fat) = a.slot_ap_fat(SSID_SB_HEAL, 3, 15);
            let (sh_rmin, sh_rmax) = a.slot_range(SSID_SB_HEAL, 0, 5);
            if a.ap >= sh_ap && (!a.uses_fatigue() || a.fat + sh_fat <= a.fat_max) {
                let mut best_hl: Option<(f32, i16)> = None;
                for au in 0..b.n_actors {
                    let al = &b.actors[au];
                    if !al.alive() || al.side != side || al.non_combatant() || al.tile < 0 { continue; }
                    let dist_h = b.map.tile_dist(a.tile, al.tile);
                    if dist_h > sh_rmax || (dist_h > 0 && dist_h < sh_rmin) { continue; }
                    if dist_h == 0 && sh_rmin > 0 && a.find_skill_slot(SSID_SB_HEAL).map_or(false, |sl| sl.min_r > 0) { continue; }
                    let hp_miss = (al.hp_max - al.hp).max(0) as f32;
                    let arm_miss = ((al.body_arm_max - al.body_arm).max(0) + (al.head_arm_max - al.head_arm).max(0)) as f32;
                    if hp_miss >= 15.0 || arm_miss >= 60.0 || al.bleed_stacks >= 2 {
                        let sc = hp_miss * 2.5 + arm_miss * 0.4 + if al.hp_pct() < 0.50 { 60.0 } else { 0.0 };
                        if best_hl.map_or(true, |(bs, _)| sc > bs) { best_hl = Some((sc, au as i16)); }
                    }
                }
                if let Some((_, au)) = best_hl {
                    push_cand_dedup(&mut alts, CandidateAction { kind: ALLY_RESCUE_KIND, dest_tile: RESC_SUB_SB_HEAL, target_uid: au, prio_q: 94 });
                }
            }
        }
    }
    // (70) Alchemy Bombs & Flasks (`fire`, `daze`, `smoke`, `acid`, `holy`; equipped, Sling, or Quick Hands bag)
    if (a.bomb_mask & BOMB_ANY_MASK) != 0 {
        for (bit, bsub) in [
            (BOMB_FIRE, BOMB_SUB_FIRE),
            (BOMB_DAZE, BOMB_SUB_DAZE),
            (BOMB_ACID, BOMB_SUB_ACID),
            (BOMB_HOLY, BOMB_SUB_HOLY),
        ] {
            if (a.bomb_mask & bit) == 0 { continue; }
            let b_ssid = bomb_ssid_from_sub(bsub);
            let slot_opt = a.find_skill_slot(b_ssid);
            if slot_opt.is_some() && a.is_live_slot_root_unusable(b_ssid) { continue; }
            let has_sling = (a.bomb_mask & BOMB_SLING_RANGE) != 0
                || slot_opt.map_or(false, |sl| sl.min_r >= 2 || sl.max_r >= 5);
            if has_sling && my_zoc > 0 { continue; }
            let in_bag = (a.bomb_mask & BOMB_IN_BAG) != 0 && slot_opt.is_none() && !has_sling;
            let sw_ap = if in_bag { quick_hands_swap_ap(&a, false, false) } else { 0 };
            let (b_ap, b_fat) = a.slot_ap_fat(b_ssid, 5, if has_sling { 25 } else { 20 });
            let (b_rmin, b_rmax_base) = a.slot_range(b_ssid, if has_sling { 2 } else { 1 }, if has_sling { 6 } else { 3 });
            if a.ap < sw_ap + b_ap || (a.uses_fatigue() && a.fat + b_fat > a.fat_max) { continue; }
            let mut best_b: Option<(f32, i16)> = None;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                let ft = fe.tile;
                let d = b.map.tile_dist(a.tile, ft);
                let elev_b = if has_sling { (b.map.levels[a.tile as usize] - b.map.levels[ft as usize]).max(0) as i32 } else { 0 };
                if d < b_rmin || d > b_rmax_base + elev_b || !has_los(&b.map, a.tile, ft) { continue; }
                if bsub == BOMB_SUB_HOLY && !fe.is_undead() { continue; }
                let mut n_foe = 0i32;
                let mut n_ally = 0i32;
                let mut arm_sum = 0i32;
                for j in 0..b.n_actors {
                    let o = &b.actors[j];
                    if !o.alive() || o.tile < 0 || b.map.tile_dist(ft, o.tile) > 1 { continue; }
                    if o.side == side {
                        n_ally += 1;
                    } else if bsub != BOMB_SUB_HOLY || o.is_undead() {
                        n_foe += 1;
                        arm_sum += (o.body_arm + o.head_arm) as i32;
                    }
                }
                if n_ally == 0 && (n_foe >= 2 || (bsub == BOMB_SUB_ACID && arm_sum >= 240) || (bsub == BOMB_SUB_HOLY && n_foe >= 1)) {
                    let sc = (n_foe as f32) * 45.0 + (arm_sum as f32) * 0.08 + enemy_threat_score(fe) * 0.4;
                    if best_b.map_or(true, |(bs, _)| sc > bs) { best_b = Some((sc, ft)); }
                }
            }
            if let Some((_, bt)) = best_b {
                push_cand_dedup(&mut alts, CandidateAction { kind: THROW_BOMB_KIND, dest_tile: bt, target_uid: bsub, prio_q: 94 });
            }
        }
        // Smoke Bomb: rescue pinned low-HP ally (or self) from ZoC!
        if (a.bomb_mask & BOMB_SMOKE) != 0 {
            let slot_opt = a.find_skill_slot(SSID_BOMB_SMOKE);
            let has_sling = (a.bomb_mask & BOMB_SLING_RANGE) != 0
                || slot_opt.map_or(false, |sl| sl.min_r >= 2 || sl.max_r >= 5);
            let in_bag = (a.bomb_mask & BOMB_IN_BAG) != 0 && slot_opt.is_none() && !has_sling;
            let sw_ap = if in_bag { quick_hands_swap_ap(&a, false, false) } else { 0 };
            let (b_ap, b_fat) = a.slot_ap_fat(SSID_BOMB_SMOKE, 5, if has_sling { 25 } else { 20 });
            let (b_rmin, b_rmax_base) = a.slot_range(SSID_BOMB_SMOKE, if has_sling { 2 } else { 1 }, if has_sling { 6 } else { 3 });
            if !(slot_opt.is_some() && a.is_live_slot_root_unusable(SSID_BOMB_SMOKE))
                && !(has_sling && my_zoc > 0)
                && a.ap >= sw_ap + b_ap
                && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max)
            {
                let mut best_sm: Option<(f32, i16)> = None;
                for j in 0..b.n_actors {
                    let al = &b.actors[j];
                    if al.alive() && al.side == side && !al.is_summon() && al.tile >= 0
                        && zoc_count_at(b, al.tile, side) >= 1 && al.hp_pct() < 0.50
                    {
                        let d = b.map.tile_dist(a.tile, al.tile);
                        let elev_b = if has_sling { (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).max(0) as i32 } else { 0 };
                        if ((!has_sling && d == 0) || (d >= b_rmin && d <= b_rmax_base + elev_b)) && (al.effects & EFF_COVERED_BY_ALLY) == 0 {
                            let sc = (1.0 - al.hp_pct()) * 90.0 + if al.is_chief() || al.is_ranged() { 40.0 } else { 0.0 };
                            if best_sm.map_or(true, |(bs, _)| sc > bs) { best_sm = Some((sc, al.tile)); }
                        }
                    }
                }
                if let Some((_, st)) = best_sm {
                    push_cand_dedup(&mut alts, CandidateAction { kind: THROW_BOMB_KIND, dest_tile: st, target_uid: BOMB_SUB_SMOKE, prio_q: 93 });
                }
            }
        }
    }
    // (79) Skillbook Cleanse (`sb_puri_skill`) & `rf_ancestral_summons` / Crusader player-side actives
    if (a.tac_abil_mask & (TAC_CRUS_CLEANSE | TAC_ANCESTRAL_SUMMONS)) != 0 {
        if (a.tac_abil_mask & TAC_CRUS_CLEANSE) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_CLEANSE) {
            let (c_ap, c_fat) = a.slot_ap_fat(SSID_CRUS_CLEANSE, 3, 10);
            let (_, c_rmax) = a.slot_range(SSID_CRUS_CLEANSE, 0, 3);
            if a.ap >= c_ap && (!a.uses_fatigue() || a.fat + c_fat <= a.fat_max) {
                for au in 0..b.n_actors {
                    let al = &b.actors[au];
                    if al.alive() && al.side == side && al.tile >= 0 && b.map.tile_dist(a.tile, al.tile) <= c_rmax
                        && (al.is_stunned()
                            || al.daze_turns > 0
                            || al.bleed_stacks >= 2
                            || al.poison_turns > 0
                            || al.spider_poison_turns > 0
                            || al.undead_poison_turns > 0
                            || al.corpse_poison_turns > 0
                            || al.curse_turns > 0
                            || (al.effects & EFF_CHARMED) != 0)
                    {
                        push_cand_dedup(&mut alts, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_CLEANSE, target_uid: au as i16, prio_q: 95 });
                        break;
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_ANCESTRAL_SUMMONS) != 0 && !a.is_live_slot_root_unusable(SSID_ANCESTRAL_SUMMONS) {
            let (s_ap, s_fat) = a.slot_ap_fat(SSID_ANCESTRAL_SUMMONS, 5, 10);
            if a.ap >= s_ap && (!a.uses_fatigue() || a.fat + s_fat <= a.fat_max) && b.n_actors < MAX_ACTORS {
                push_cand_dedup(&mut alts, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_ANCESTRAL_SUMMONS, target_uid: -1, prio_q: 89 });
            }
        }
    }
    // (71) Unleash Wardog / Wolf / Direwolf
    if (a.flags2 & FL2_HAS_UNLEASH_PET) != 0 && !a.is_chief() && b.n_actors < MAX_ACTORS && a.ap >= 3 && (min_foe_d_pre <= 5 || my_zoc >= 1) {
        let mut best_pt: Option<(f32, i16)> = None;
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
            {
                let mut md = 99i32;
                for &fi in &foes[..nf] { md = md.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                let sc = 40.0 - (md as f32) * 5.0;
                if best_pt.map_or(true, |(bs, _)| sc > bs) { best_pt = Some((sc, nb)); }
            }
        }
        if let Some((_, pt)) = best_pt {
            push_cand_dedup(&mut alts, CandidateAction { kind: UNLEASH_PET_KIND, dest_tile: pt, target_uid: -1, prio_q: 84 });
        }
    }
    // 9. Tactical Movement Forks (Top-2 distinct tiles each):
    //    (15) Defensive / High-Ground / Cramped-Dodge Escape Cover Tile (NEVER flat-plains drift!)
    //    (16) Offensive Flank-Archer / Safe 2-Tile Polearm Reach / Corpse-Camp Tile
    if my_zoc == 0 && !a.is_rooted() && a.ap >= 4 {
        let rg = compute_reachable(b, uid, a.ap);
        let cur_lvl = b.map.levels[a.tile as usize];
        let is_dodge_nim = (a.perks & (PERK_DODGE | PERK_NIMBLE)) != 0 && !a.has_shield();
        let mut cur_free_nbs = 0i32;
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                cur_free_nbs += 1;
            }
        }
        let dodge_cramped = is_dodge_nim && cur_free_nbs <= 1;
        let lw_cramped = (a.perks & PERK_LONE_WOLF) != 0 && !b.actor_lone_wolf_valid_pos(uid);
        let mut min_ally_lvl_c = 99i32;
        for j in 0..b.n_actors {
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.tile >= 0 {
                min_ally_lvl_c = min_ally_lvl_c.min(b.map.levels[al.tile as usize] as i32);
            }
        }
        for &fi in &foes[..nf] {
            let fe = &b.actors[fi];
            if fe.tile >= 0 {
                min_ally_lvl_c = min_ally_lvl_c.min(b.map.levels[fe.tile as usize] as i32);
            }
        }
        if min_ally_lvl_c >= 99 { min_ally_lvl_c = 0; }
        let mut n_elev_c = 0usize;
        let mut elev_foe_d_sum_c = 0i32;
        for j in 0..b.n_actors {
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.tile >= 0
                && (b.map.levels[al.tile as usize] as i32) >= min_ally_lvl_c + 1
            {
                n_elev_c += 1;
                let mut ad = 99i32;
                for &fi in &foes[..nf] { ad = ad.min(b.map.tile_dist(al.tile, b.actors[fi].tile)); }
                elev_foe_d_sum_c += ad;
            }
        }
        let mut n_flat_adv_melee_c = 0usize;
        if n_elev_c >= 2 {
            let elev_avg_dc = elev_foe_d_sum_c / (n_elev_c as i32);
            for j in 0..b.n_actors {
                let al = &b.actors[j];
                if al.alive() && !al.non_combatant() && al.side == side
                    && !al.is_summon() && !al.is_chief() && !al.is_ranged() && al.tile >= 0
                    && (b.map.levels[al.tile as usize] as i32) <= min_ally_lvl_c
                {
                    let mut ad = 99i32;
                    for &fi in &foes[..nf] { ad = ad.min(b.map.tile_dist(al.tile, b.actors[fi].tile)); }
                    if ad <= elev_avg_dc - 2 {
                        n_flat_adv_melee_c += 1;
                    }
                }
            }
        }
        let mut n_ranged_allies_c = 0i32;
        let mut front_ally_melee_d = 99i32;
        for j in 0..b.n_actors {
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.tile >= 0 {
                if al.is_ranged() {
                    n_ranged_allies_c += 1;
                } else if !al.is_chief() {
                    let mut ad = 99i32;
                    for &fi in &foes[..nf] {
                        ad = ad.min(b.map.tile_dist(al.tile, b.actors[fi].tile));
                    }
                    front_ally_melee_d = front_ally_melee_d.min(ad);
                }
            }
        }
        let mut n_priest_foes_c = 0usize;
        let mut min_any_melee_foe_d = 99i32;
        let mut min_free_melee_foe_d = 99i32;
        for &fi in &foes[..nf] {
            let fe = &b.actors[fi];
            if fe.tile < 0 {
                continue;
            }
            let df_me = b.map.tile_dist(a.tile, fe.tile);
            if (fe.has_skill_slot(SSID_MIASMA) || fe.has_skill_slot(SSID_HORROR)) && df_me <= 7 {
                n_priest_foes_c += 1;
            }
            if !fe.is_ranged() && fe.has_zoc() {
                min_any_melee_foe_d = min_any_melee_foe_d.min(df_me);
                if zoc_count_at(b, fe.tile, fe.side) == 0 {
                    min_free_melee_foe_d = min_free_melee_foe_d.min(df_me);
                }
            }
        }
        let has_ranged_target_from = |tile: i16| -> bool {
            let tl = b.map.levels[tile as usize];
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                let d = b.map.tile_dist(tile, fe.tile);
                let dl = ((tl - b.map.levels[fe.tile as usize]) as i32).max(0);
                if d >= pri.min_r && d <= pri.max_r + dl && has_los(&b.map, tile, fe.tile) {
                    return true;
                }
            }
            false
        };
        let holding_hg_c = side == 0 && b.round <= 6
            && engaged_allies_pre == 0
            && n_ranged_foes <= n_ranged_allies_c
            && n_priest_foes_c == 0
            && !has_orc_charger_threat
            && n_elev_c >= 2
            && n_flat_adv_melee_c < 2;
        // Bannerman Pre-Rally Approach (`move_cover`, kind=15): offer stepping closer to distressed allies before Rally.
        if (a.skills & SK_RALLY) != 0 {
            let (ral_ap_c, ral_fat_c) = a.slot_ap_fat(SSID_RALLY, 5, 25);
            let (_, ral_rng_c) = a.slot_range(SSID_RALLY, 0, 4);
            if let Some((rt, _, _, _)) = best_pre_rally_step_tile(b, uid, ral_ap_c, ral_fat_c, ral_rng_c) {
                push_cand_dedup(&mut alts, CandidateAction { kind: 15, dest_tile: rt, target_uid: -1, prio_q: 94 });
            }
        }
        // Gen 86.3: Precompute melee-pack follow anchor for Pale Mentor (`is_chief`) when squad is advancing off the ridge.
        let mut chief_pack_tile: i16 = -1;
        let mut chief_cur_pack_d = 0i32;
        let mut chief_front_melee_d = 99i32;
        if a.is_chief() && !holding_hg_c && min_foe_d > 5 {
            let mut all_m: Vec<i16> = Vec::new();
            let mut adv_m: Vec<i16> = Vec::new();
            for j in 0..b.n_actors {
                if j == uid { continue; }
                let al = &b.actors[j];
                if al.alive() && !al.non_combatant() && al.side == side
                    && !al.is_summon() && !al.is_chief() && !al.is_ranged() && al.tile >= 0
                {
                    let mut ad = 99i32;
                    for &fi in &foes[..nf] { ad = ad.min(b.map.tile_dist(al.tile, b.actors[fi].tile)); }
                    chief_front_melee_d = chief_front_melee_d.min(ad);
                    all_m.push(al.tile);
                    if b.map.tile_dist(a.tile, al.tile) >= 3 && ad <= min_foe_d - 2 {
                        adv_m.push(al.tile);
                    }
                }
            }
            let pack = if adv_m.len() >= 2 { &adv_m } else { &all_m };
            if !pack.is_empty() && chief_front_melee_d < 99 && min_foe_d >= chief_front_melee_d + 2 {
                let mut sx = 0.0f32;
                let mut sy = 0.0f32;
                for &pt in pack {
                    sx += b.map.pos_x[pt as usize] as f32;
                    sy += b.map.pos_y[pt as usize] as f32;
                }
                let cx = sx / (pack.len() as f32);
                let cy = sy / (pack.len() as f32);
                let mut best_sq = 1e9f32;
                for &pt in pack {
                    let dx = b.map.pos_x[pt as usize] as f32 - cx;
                    let dy = b.map.pos_y[pt as usize] as f32 - cy;
                    let d2 = dx * dx + dy * dy;
                    if d2 < best_sq {
                        best_sq = d2;
                        chief_pack_tile = pt;
                    }
                }
                if chief_pack_tile >= 0 {
                    chief_cur_pack_d = b.map.tile_dist(a.tile, chief_pack_tile);
                }
            }
        }
        let (anc_tile_c, anc_cnt_c, min_backline_foe_d_c) = melee_formation_anchor_tile(b, uid, side);
        let cur_anc_d_c = if anc_tile_c >= 0 { b.map.tile_dist(a.tile, anc_tile_c) } else { 0 };
        let mut n_non_summon_allies_c = 0usize;
        for j in 0..b.n_actors {
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.tile >= 0 {
                n_non_summon_allies_c += 1;
            }
        }
        let non_lw_melee_c = !a.is_ranged() && !a.is_chief() && (a.perks & PERK_LONE_WOLF) == 0;
        let mut cov_items: Vec<(f32, i16)> = Vec::new();
        let mut flk_items: Vec<(f32, i16)> = Vec::new();
        for ri in 0..rg.n_reach {
            let t = rg.reachable[ri];
            let tu = t as usize;
            let ap_left = a.ap - rg.best_ap[tu];
            let dz = zoc_count_at(b, t, side);
            let lvl_gain = (b.map.levels[tu] - cur_lvl) as f32;
            // Gen 86.3: Safe Mentor squad-cohesion follow candidate (`move_cover`, kind=15) when squad advances ahead of Mentor!
            if a.is_chief() && !holding_hg_c && dz == 0 && chief_pack_tile >= 0
                && chief_cur_pack_d >= 3 && min_foe_d >= chief_front_melee_d + 2 && t != a.tile
            {
                let nd_pack = b.map.tile_dist(t, chief_pack_tile);
                if nd_pack <= chief_cur_pack_d - 2 && nd_pack >= 1 {
                    let mut nm = 99i32;
                    for &fi in &foes[..nf] { nm = nm.min(b.map.tile_dist(t, b.actors[fi].tile)); }
                    if nm >= 5.max(chief_front_melee_d + 1) {
                        let follow_sc = ((chief_cur_pack_d - nd_pack) as f32) * 16.0
                            + if nd_pack >= 2 { 4.0 } else { 0.0 }
                            + (b.map.levels[tu] as f32) * 2.0
                            - (rg.best_ap[tu] as f32) * 0.4;
                        cov_items.push((follow_sc, t));
                    }
                }
            }
            // Defensive / high-ground / out-of-bow-box / cramped-Dodge / crowded Lone Wolf spacing escape ONLY (zero flat-plains drift!)
            // Also enforce High-Ground Line Lock (`holding_hg_c`), melee formation cohesion cap, and forbid armed ranged drift into dead zones!
            let armed_ranged_safe = a.is_ranged()
                && !is_ranged_ammo_depleted(&a)
                && min_any_melee_foe_d >= 3
                && min_free_melee_foe_d > 3;
            let xbow_cov_reload_ok = if armed_ranged_safe
                && (a.flags & FL_IS_XBOW) != 0
                && (a.skills & SK_RELOAD) != 0
                && a.ammo > 0
            {
                let (rl_ap_mc, _) = a.slot_ap_fat(SSID_RELOAD, 4, 20);
                if (a.flags & FL_IS_LOADED) != 0 {
                    !(has_ranged_shot_now && a.ap >= pri.ap_cost + rl_ap_mc && b.map.levels[tu] <= cur_lvl && ap_left < pri.ap_cost + rl_ap_mc)
                } else {
                    !(a.ap >= rl_ap_mc && ap_left < rl_ap_mc)
                }
            } else {
                true
            };
            if dz == 0
                && !(holding_hg_c && (b.map.levels[tu] as i32) <= min_ally_lvl_c)
                && (n_ranged_foes >= 2 || a.is_ranged() || lvl_gain >= 1.0 || dodge_cramped || lw_cramped)
                && (!has_ranged_shot_now || ap_left >= pri.ap_cost)
                && xbow_cov_reload_ok
                && (!(armed_ranged_safe && has_ranged_shot_now) || has_ranged_target_from(t))
            {
                let mut nr = 99;
                let mut t_min_f = 99i32;
                for &fi in &foes[..nf] {
                    if n_active_foes > 0 && b.actors[fi].morale == MORALE_FLEEING {
                        continue;
                    }
                    let df = b.map.tile_dist(t, b.actors[fi].tile);
                    t_min_f = t_min_f.min(df);
                    if b.actors[fi].is_ranged() { nr = nr.min(df); }
                }
                let mut cov_cohesion_ok = true;
                let mut cov_coh_pen = 0.0f32;
                if non_lw_melee_c {
                    let mut has_ally_near2 = false;
                    if n_non_summon_allies_c >= 3 {
                        for j in 0..b.n_actors {
                            if j == uid { continue; }
                            let al = &b.actors[j];
                            if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.tile >= 0
                                && b.map.tile_dist(t, al.tile) <= 2
                            {
                                has_ally_near2 = true;
                                break;
                            }
                        }
                        if !has_ally_near2 {
                            cov_cohesion_ok = false;
                        }
                    }
                    if cov_cohesion_ok && anc_cnt_c >= 2 {
                        let dst_anc_d = b.map.tile_dist(t, anc_tile_c);
                        if dst_anc_d > 4 && dst_anc_d > cur_anc_d_c {
                            cov_cohesion_ok = false;
                        }
                        if !a.is_ranged() && !a.is_chief() && a.hp_pct() >= 0.55
                            && t_min_f > min_foe_d
                            && t_min_f > pri.max_r
                            && (engaged_allies_pre > 0 || (min_backline_foe_d_c < 99 && t_min_f > min_backline_foe_d_c))
                        {
                            cov_cohesion_ok = false;
                        }
                        cov_coh_pen = ((dst_anc_d - 3).max(0) as f32) * 8.0;
                    }
                }
                if cov_cohesion_ok {
                    let mut free_nbs = 0i32;
                    if dodge_cramped {
                        for d in 0..6 {
                            let nb = b.map.neighbors[tu][d];
                            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                                free_nbs += 1;
                            }
                        }
                    }
                    let dodge_b = if dodge_cramped && free_nbs >= 3 { 14.0 } else { 0.0 };
                    let lw_space_b = if lw_cramped && t != a.tile
                        && !(holding_hg_c && (b.map.levels[tu] as i32) <= min_ally_lvl_c)
                        && b.tile_satisfies_own_lone_wolf(uid, t)
                    {
                        26.0 - ((t_min_f - min_foe_d).max(1) - 1) as f32 * 3.0
                    } else {
                        0.0
                    };
                    let lw_crowd_pen = if (a.perks & PERK_LONE_WOLF) == 0 && b.tile_breaks_allied_lone_wolf(uid, t) { 22.0 } else { 0.0 };
                    let out_of_bow_b = if n_ranged_foes >= 2
                        && nr >= 9
                        && !(a.is_ranged() && !is_ranged_ammo_depleted(&a))
                        && !(a.has_shield() && a.hp_pct() > 0.60)
                    {
                        18.0
                    } else {
                        0.0
                    };
                    let cov_sc = lvl_gain * 22.0 + out_of_bow_b + dodge_b + lw_space_b - lw_crowd_pen - cov_coh_pen - (rg.best_ap[tu] as f32) * 0.4;
                    if cov_sc > 12.0 {
                        cov_items.push((cov_sc, t));
                    }
                }
            }
            // Offensive flank into enemy ranged/caster, corpse-camp, OR safe 2-tile Polearm strike tile
            // Gen 86.2: Never treat Pale Mentor (`is_chief`) 2-tile Staff as a frontline polearm flanker, and never step down off high ground under `holding_hg_c`!
            if !all_flee_unreach && !a.is_ranged() && !a.is_chief() && ap_left >= pri.ap_cost
                && !(holding_hg_c && (b.map.levels[tu] as i32) <= min_ally_lvl_c)
            {
                let mut dz_m = 0;
                let mut dz_r = 0;
                for d in 0..6 {
                    let nb = b.map.neighbors[tu][d];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let eu = b.occ_actor[nb as usize] as usize;
                        let ea = &b.actors[eu];
                        if ea.alive() && ea.side != side {
                            if n_active_foes > 0 && ea.morale == MORALE_FLEEING {
                                continue;
                            }
                            if ea.is_ranged() || (ea.flags & FL_HVT_CASTER) != 0 { dz_r += 1; }
                            else if ea.has_zoc() { dz_m += 1; }
                        }
                    }
                }
                if arm_breaker_c && has_active_heavy_melee_foe {
                    dz_r = 0;
                }
                let corpse_b = if has_necro && b.corpse_tile[tu] != 0 && dz_m <= 1 { 26.0 } else { 0.0 };
                let mut pole_reach_b = 0.0f32;
                let is_unsh_reach2_f = !a.has_shield() && !a.is_ranged() && !a.is_chief() && pri.max_r >= 2;
                if pri.max_r >= 2 && dz_m == 0 {
                    let (unact2_f, pend2_f) = if is_unsh_reach2_f {
                        reach2_tile_turn_exposure(b, uid, t, &foes[..nf])
                    } else {
                        (0, 0)
                    };
                    let mut can_hit_2 = false;
                    if unact2_f == 0 && !(b.round <= 2 && engaged_allies_pre == 0 && pend2_f > 0) {
                        for &fi in &foes[..nf] {
                            if n_active_foes == 0 && is_unreachable_fleeing_foe(b, uid, fi) {
                                continue;
                            }
                            let df = b.map.tile_dist(t, b.actors[fi].tile);
                            if df >= pri.min_r && df <= pri.max_r && (b.map.levels[tu] - b.map.levels[b.actors[fi].tile as usize]).abs() <= 1 {
                                can_hit_2 = true;
                                break;
                            }
                        }
                    }
                    if can_hit_2 {
                        let aoe_pen_f = if is_unsh_reach2_f {
                            enemy_aoe_reach2_exposure_penalty(b, uid, t, &foes[..nf])
                        } else {
                            0.0
                        };
                        pole_reach_b = 24.0 + ((b.map.levels[tu] - cur_lvl) as f32) * 10.0 - aoe_pen_f;
                    }
                }
                let lw_flk_d = if (a.perks & PERK_LONE_WOLF) != 0 {
                    if b.tile_satisfies_own_lone_wolf(uid, t) { 16.0 } else { -16.0 }
                } else if b.tile_breaks_allied_lone_wolf(uid, t) {
                    -22.0
                } else {
                    0.0
                };
                let flank_sc = if dz_r > 0 && dz_m <= 1 { (dz_r as f32) * 30.0 } else { 0.0 } + corpse_b + pole_reach_b + lw_flk_d - (rg.best_ap[tu] as f32) * 0.4;
                if flank_sc > 12.0 {
                    flk_items.push((flank_sc, t));
                }
            }
        }
        // Pick up to 2 spatially distinct cover tiles & 2 distinct flank/reach tiles (min spacing 2 when possible)
        cov_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        let mut cov_picked: Vec<i16> = Vec::with_capacity(2);
        for &(_, t) in &cov_items {
            if cov_picked.len() >= 2 { break; }
            if cov_picked.is_empty() || b.map.tile_dist(cov_picked[0], t) >= 2 {
                push_cand_dedup(&mut alts, CandidateAction { kind: 15, dest_tile: t, target_uid: -1, prio_q: 79 - (cov_picked.len() as i16) * 8 });
                cov_picked.push(t);
            }
        }
        flk_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        let mut flk_picked: Vec<i16> = Vec::with_capacity(2);
        for &(_, t) in &flk_items {
            if flk_picked.len() >= 2 { break; }
            if flk_picked.is_empty() || b.map.tile_dist(flk_picked[0], t) >= 2 {
                push_cand_dedup(&mut alts, CandidateAction { kind: 16, dest_tile: t, target_uid: -1, prio_q: 85 - (flk_picked.len() as i16) * 8 });
                flk_picked.push(t);
            }
        }

        // Gen 82 Pure Tactical Movement Intents (`46`: engage/surround focus target; `47`: retreat/downhill-lure/chokepoint; `48`: shieldwall line/screen)
        let mut used_mv_tiles: Vec<i16> = Vec::with_capacity(8);
        used_mv_tiles.extend_from_slice(&cov_picked);
        used_mv_tiles.extend_from_slice(&flk_picked);
        let mut eng_items: Vec<(f32, i16, i16)> = Vec::new();
        let mut ret_items: Vec<(f32, i16)> = Vec::new();
        let mut scr_items: Vec<(f32, i16, i16)> = Vec::new();
        let mut step_atk_items: Vec<(f32, i16, i16)> = Vec::new();
        let mut anti_chg_items: Vec<(f32, i16)> = Vec::new();
        let mut occ_corpse_items: Vec<(f32, i16)> = Vec::new();
        let can_pri_atk = (a.skills & (SK_PRIMARY_MELEE | SK_PRIMARY_RANGED)) != 0 && a.disarm_turns == 0 && (!pri.is_ranged || has_usable_ammo(&a));
        let cur_reach2_aoe_pen = if !a.has_shield() && !pri.is_ranged && !a.is_chief() && pri.max_r >= 2 {
            enemy_aoe_reach2_exposure_penalty(b, uid, a.tile, &foes[..nf])
        } else {
            0.0
        };
        // Precompute whether any non-fleeing (active) enemy is melee-strikeable this turn (standing or via a reachable tile)
        // plus current distance to nearest active enemy, so 1-step opportunistic strikes on ZoC-pinned fleeing roadblocks
        // are allowed strictly when no active foe is reachable to hit this turn.
        let mut cur_min_active_d = 99i32;
        if n_active_foes > 0 {
            for &fi_a in &foes[..nf] {
                if b.actors[fi_a].morale != MORALE_FLEEING {
                    cur_min_active_d = cur_min_active_d.min(b.map.tile_dist(a.tile, b.actors[fi_a].tile));
                }
            }
        }
        let can_melee_strike_active_now = if !pri.is_ranged && can_pri_atk && n_active_foes > 0 {
            let is_unsh_r2_chk = !a.has_shield() && !a.is_chief() && pri.max_r >= 2;
            let mut found_act = false;
            if a.ap >= pri.ap_cost && (!a.uses_fatigue() || a.fat + pri.fat_cost <= a.fat_max) {
                for &fi_a in &foes[..nf] {
                    let fe_a = &b.actors[fi_a];
                    if fe_a.morale == MORALE_FLEEING {
                        continue;
                    }
                    let d_a = b.map.tile_dist(a.tile, fe_a.tile);
                    let dl_a = (cur_lvl - b.map.levels[fe_a.tile as usize]).abs();
                    if d_a >= pri.min_r && d_a <= pri.max_r && dl_a <= 1 && !riposte_counter_risk_rs(b, uid, fi_a, a.tile, &pri).0 {
                        found_act = true;
                        break;
                    }
                }
            }
            if !found_act {
                'chk_tiles: for ri_c in 0..rg.n_reach {
                    let tc = rg.reachable[ri_c];
                    if tc == a.tile {
                        continue;
                    }
                    let tcu = tc as usize;
                    if b.occ_actor[tcu] >= 0 {
                        continue;
                    }
                    let mv_ap_c = rg.best_ap[tcu];
                    let mv_fat_c = rg.best_fat[tcu];
                    if a.ap - mv_ap_c < pri.ap_cost || (a.uses_fatigue() && a.fat + mv_fat_c + pri.fat_cost > a.fat_max) {
                        continue;
                    }
                    let dz_c = zoc_count_at(b, tc, side);
                    if !a.has_shield() && dz_c > 2 {
                        continue;
                    }
                    if is_unsh_r2_chk && dz_c > 0 {
                        continue;
                    }
                    let t_lvl_c = b.map.levels[tcu];
                    for &fi_a in &foes[..nf] {
                        let fe_a = &b.actors[fi_a];
                        if fe_a.morale == MORALE_FLEEING {
                            continue;
                        }
                        let d_a = b.map.tile_dist(tc, fe_a.tile);
                        let dl_a = (t_lvl_c - b.map.levels[fe_a.tile as usize]).abs();
                        if d_a >= pri.min_r && d_a <= pri.max_r && dl_a <= 1 && !riposte_counter_risk_rs(b, uid, fi_a, tc, &pri).0 {
                            found_act = true;
                            break 'chk_tiles;
                        }
                    }
                }
            }
            found_act
        } else {
            false
        };
        for ri in 0..rg.n_reach {
            let t = rg.reachable[ri];
            if t == a.tile {
                continue;
            }
            let tu = t as usize;
            let mv_ap = rg.best_ap[tu];
            let mv_fat = rg.best_fat[tu];
            let ap_left = a.ap - mv_ap;
            let dz = zoc_count_at(b, t, side);
            let t_lvl = b.map.levels[tu];

            // (54) Gen 84 Pillar 2: Explicit `step_and_attack` (`dest_tile`, `target_uid`) when remaining AP/Fat supports primary strike!
            // Gen 86.2: Exclude Pale Mentor (`is_chief`) outside late endgame cleanup (`nf <= 2 && round >= 6 && dz == 0`)
            // and enforce `holding_hg_c` High-Ground Line Lock so elevated brothers never step down to poke healthy enemies!
            if can_pri_atk && ap_left >= pri.ap_cost
                && (!a.is_chief() || (nf <= 2 && b.round >= 6 && dz == 0))
                && (!a.uses_fatigue() || a.fat + mv_fat + pri.fat_cost <= a.fat_max)
                && (!pri.is_ranged || dz == 0)
                && (a.has_shield() || dz <= 2)
            {
                let mut ranged_sa_safe = true;
                if pri.is_ranged {
                    let mut t_min_any_m = 99i32;
                    let mut t_min_free_m = 99i32;
                    for &fi in &foes[..nf] {
                        let fe = &b.actors[fi];
                        if !fe.is_ranged() && fe.has_zoc() {
                            let dm = b.map.tile_dist(t, fe.tile);
                            t_min_any_m = t_min_any_m.min(dm);
                            if zoc_count_at(b, fe.tile, fe.side) == 0 {
                                t_min_free_m = t_min_free_m.min(dm);
                            }
                        }
                    }
                    if t_min_any_m <= 2
                        || t_min_free_m <= 3
                        || (front_ally_melee_d < 99 && t_min_any_m <= front_ally_melee_d)
                    {
                        ranged_sa_safe = false;
                    }
                    // Loaded Crossbow already in firing range: never burn >2 AP stepping sideways and starving same-turn 4-AP Reload!
                    if ranged_sa_safe
                        && (a.flags & FL_IS_XBOW) != 0
                        && has_ranged_shot_now
                        && a.ammo > 0
                        && mv_ap > 2
                        && ap_left < pri.ap_cost + 4
                    {
                        ranged_sa_safe = false;
                    }
                }
                if ranged_sa_safe {
                let any_unsh_or_hvt_sa = pri.is_ranged
                    && foes[..nf].iter().any(|&fi2| {
                        let fe2 = &b.actors[fi2];
                        if fe2.morale == MORALE_FLEEING {
                            return false;
                        }
                        let df2 = b.map.tile_dist(t, fe2.tile);
                        let dl2 = (t_lvl - b.map.levels[fe2.tile as usize]) as i32;
                        df2 >= pri.min_r
                            && df2 <= pri.max_r + dl2.max(0)
                            && has_los(&b.map, t, fe2.tile)
                            && (!fe2.has_shield() || fe2.is_ranged() || (fe2.flags & FL_HVT_CASTER) != 0)
                    });
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    let mut is_pinned_flee_roadblock = false;
                    if n_active_foes > 0 && fe.morale == MORALE_FLEEING {
                        let allow_pinned_flee = !pri.is_ranged
                            && !can_melee_strike_active_now
                            && rg.best_steps[tu] <= 1
                            && zoc_count_at(b, fe.tile, fe.side) >= 1
                            && {
                                let mut dst_min_act = 99i32;
                                for &fi_a in &foes[..nf] {
                                    if b.actors[fi_a].morale != MORALE_FLEEING {
                                        dst_min_act = dst_min_act.min(b.map.tile_dist(t, b.actors[fi_a].tile));
                                    }
                                }
                                dst_min_act <= cur_min_active_d
                            };
                        if !allow_pinned_flee {
                            continue;
                        }
                        is_pinned_flee_roadblock = true;
                    } else if n_active_foes == 0 && is_unreachable_fleeing_foe(b, uid, fi) {
                        continue;
                    }
                    let df = b.map.tile_dist(t, fe.tile);
                    let dl = (t_lvl - b.map.levels[fe.tile as usize]) as i32;
                    let max_r_eff = pri.max_r + if pri.is_ranged { dl.max(0) } else { 0 };
                    if df >= pri.min_r && df <= max_r_eff && (pri.is_ranged || dl.abs() <= 1) && (!pri.is_ranged || has_los(&b.map, t, fe.tile)) {
                        if holding_hg_c && (t_lvl as i32) <= min_ally_lvl_c
                            && !(fe.hp <= 25 || fe.hp_pct() <= 0.40)
                        {
                            continue;
                        }
                        let is_bsk = (fe.flags2 & FL2_IS_ORC_BERSERKER) != 0;
                        let is_mv = !fe.is_undead() && (fe.morale == MORALE_WAVERING || fe.morale == MORALE_BREAKING);
                        let is_foc = is_side_focus_target(b, side, fi);
                        let is_leth = (fe.hp as f32) <= 0.75 * ((a.dmg_min + a.dmg_max) as f32);
                        let is_true_leth_r2 = is_leth && (fe.hp <= 28 || (fe.body_arm <= 40 && fe.hp_pct() <= 0.55));
                        let is_unsh_reach2_sa = !a.has_shield() && !pri.is_ranged && !a.is_chief() && pri.max_r >= 2;
                        let mut reach2_sa_pen = 0.0f32;
                        let mut aoe_dodge_b = 0.0f32;
                        if is_unsh_reach2_sa && !is_true_leth_r2 {
                            if dz > 0 && !fe.is_ranged() {
                                continue;
                            }
                            let (unact2_sa, pend2_sa) = reach2_tile_turn_exposure(b, uid, t, &foes[..nf]);
                            if b.round <= 2 && engaged_allies_pre == 0 && unact2_sa > 0 {
                                continue;
                            }
                            let dst_aoe_sa = enemy_aoe_reach2_exposure_penalty(b, uid, t, &foes[..nf]);
                            reach2_sa_pen = (unact2_sa as f32) * 38.0
                                + ((pend2_sa.saturating_sub(unact2_sa)) as f32) * 16.0
                                + dst_aoe_sa;
                            aoe_dodge_b = (cur_reach2_aoe_pen - dst_aoe_sa).max(0.0) * 0.90;
                        }
                        let rng_sa_adj = if pri.is_ranged {
                            ranged_snipe_adjust(&a, fe, is_leth, any_unsh_or_hvt_sa).2
                        } else {
                            0.0
                        };
                        let arm_sa_b = if !pri.is_ranged && arm_breaker_c && !fe.is_ranged() && (fe.body_arm + fe.head_arm) >= 200 {
                            32.0
                        } else {
                            0.0
                        };
                        let lw_sa_d = if (a.perks & PERK_LONE_WOLF) != 0 {
                            if b.tile_satisfies_own_lone_wolf(uid, t) { 16.0 } else { -16.0 }
                        } else if b.tile_breaks_allied_lone_wolf(uid, t) {
                            -22.0
                        } else {
                            0.0
                        };
                        let (rip_veto_sa, rip_pen_sa) = riposte_counter_risk_rs(b, uid, fi, t, &pri);
                        if rip_veto_sa {
                            continue;
                        }
                        let sc_sa = enemy_threat_score(fe)
                            + if is_leth { 65.0 } else { 0.0 }
                            + if is_bsk { 40.0 } else { 0.0 }
                            + if is_mv { 28.0 } else { 0.0 }
                            + if is_foc { 30.0 } else { 0.0 }
                            + rng_sa_adj
                            + arm_sa_b
                            + aoe_dodge_b
                            + (1.0 - fe.hp_pct()) * 35.0
                            + ((t_lvl - b.map.levels[fe.tile as usize]) as f32) * 10.0
                            + lw_sa_d
                            - reach2_sa_pen
                            - rip_pen_sa
                            - if is_pinned_flee_roadblock { 18.0 } else { 0.0 }
                            - (dz as f32) * if a.has_shield() { 3.0 } else { 10.0 }
                            - (mv_ap as f32) * 1.5;
                        step_atk_items.push((sc_sa, t, fi as i16));
                    }
                }
                }
            }

            // (55) Gen 84 Pillar 1: Anti-Charge Spacing & Rear-Backing (`move_anti_charge`) vs Orc Young/Berserker/Warrior!
            if dz == 0 && (has_orc_charger_threat || b.squad_line_anchor == 3) {
                let mut tile_min_chg_d = 99i32;
                let mut escapes_chg_box = false;
                let mut backs_front_ally = false;
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    if (fe.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER)) != 0 {
                        let df = b.map.tile_dist(t, fe.tile);
                        let e_zoc = zoc_count_at(b, fe.tile, fe.side);
                        if e_zoc == 0 && df < tile_min_chg_d {
                            tile_min_chg_d = df;
                        }
                        if (fe.flags2 & FL2_HAS_CHARGE) != 0 && e_zoc == 0 {
                            let cur_df = b.map.tile_dist(a.tile, fe.tile);
                            if ((2..=4).contains(&cur_df) && (df >= 5 || (t_lvl - b.map.levels[fe.tile as usize]).abs() >= 2))
                                || ((5..=7).contains(&cur_df) && df > cur_df && b.round <= 2)
                            {
                                escapes_chg_box = true;
                            }
                        }
                    }
                }
                for d0 in 0..6 {
                    let nb = b.map.neighbors[tu][d0];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let au = b.occ_actor[nb as usize] as usize;
                        if au != uid && b.actors[au].alive() && b.actors[au].side == side
                            && (b.actors[au].has_shield() || (b.actors[au].effects & (EFF_INDOMITABLE | EFF_SPEARWALL)) != 0)
                        {
                            backs_front_ally = true;
                            break;
                        }
                    }
                }
                if escapes_chg_box || (tile_min_chg_d >= 5 && tile_min_chg_d <= 9 && (t_lvl > cur_lvl || backs_front_ally || b.squad_line_anchor == 3)) {
                    let sc_ac = if escapes_chg_box { 42.0 } else { 18.0 }
                        + ((t_lvl - cur_lvl) as f32) * 16.0
                        + if backs_front_ally { 18.0 } else { 0.0 }
                        + if ap_left >= 4 && ((a.skills & (SK_SPEARWALL | SK_SHIELDWALL)) != 0 || a.is_ranged()) { 14.0 } else { 0.0 }
                        - (mv_ap as f32) * 1.2;
                    anti_chg_items.push((sc_ac, t));
                }
            }

            // (56) Gen 84 Pillar 1: Corpse & 2H-Weapon Denial (`move_occupy_corpse`) against self-resurrecting Zombie Orcs / Fallen Heroes / Necros!
            if !a.is_ranged() && !a.is_chief() && (a.has_shield() || dz <= 2) {
                let cf = b.corpse_tile[tu];
                let self_res = (cf & CORPSE_SELF_RES) != 0;
                let undead_wep_or_raise = (has_necro || has_undead_foe) && (cf & (CORPSE_HIGH_WEP | CORPSE_PRESENT)) != 0;
                if n_active_foes > 0 && (self_res || undead_wep_or_raise) {
                    let sc_oc = if (cf & (CORPSE_SELF_RES | CORPSE_HIGH_WEP)) == (CORPSE_SELF_RES | CORPSE_HIGH_WEP) {
                        65.0
                    } else if (cf & CORPSE_SELF_RES) != 0 {
                        48.0
                    } else if (cf & CORPSE_HIGH_WEP) != 0 {
                        36.0
                    } else {
                        24.0
                    } + ((b.corpse_max_hp[tu] as f32) * 0.12)
                        + if ap_left >= pri.ap_cost { 14.0 } else { 0.0 }
                        - (dz as f32) * if a.has_shield() { 2.0 } else { 8.0 }
                        - (mv_ap as f32) * 1.0;
                    occ_corpse_items.push((sc_oc, t));
                }
            }

            if used_mv_tiles.contains(&t) {
                continue;
            }

            // (46) Engage / Surround Focus Target or Wounded HVT (prefers <=4 AP step so 2nd-action re-search can strike!)
            if !all_flee_unreach && !a.is_ranged() && !a.is_chief() && (a.has_shield() || dz <= 2) {
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    if (n_active_foes > 0 && fe.morale == MORALE_FLEEING)
                        || (n_active_foes == 0 && is_unreachable_fleeing_foe(b, uid, fi))
                    {
                        continue;
                    }
                    let arm_brk_heavy = arm_breaker_c && !fe.is_ranged() && (fe.body_arm + fe.head_arm) >= 200;
                    let is_foc = is_side_focus_target(b, side, fi) || fe.hp_pct() <= 0.60 || (fe.flags & FL_HVT_CASTER) != 0 || arm_brk_heavy;
                    if !is_foc {
                        continue;
                    }
                    let df = b.map.tile_dist(t, fe.tile);
                    if df >= pri.min_r && df <= pri.max_r && (t_lvl - b.map.levels[fe.tile as usize]).abs() <= 1 {
                        let mut ally_surr = 0i32;
                        for d0 in 0..6 {
                            let nb = b.map.neighbors[fe.tile as usize][d0];
                            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                                let au = b.occ_actor[nb as usize] as usize;
                                if au != uid && b.actors[au].alive() && b.actors[au].side == side {
                                    ally_surr += 1;
                                }
                            }
                        }
                        let can_strike_now = ap_left >= pri.ap_cost;
                        // Gen 86 P0 #3: Forbid unengaged pure-melee 0-AP solo suicide rushes when no allies are engaged!
                        if my_zoc == 0 && engaged_allies_pre == 0 && n_ranged_foes == 0
                            && !can_strike_now && !(a.has_shield() && ap_left >= sw_ap_c)
                        {
                            continue;
                        }
                        // Gen 86.1 High-Ground Line Lock: forbid solo downhill/flat charges ahead of our defended ridge unless executing a same-turn lethal!
                        if holding_hg_c && (t_lvl as i32) <= min_ally_lvl_c
                            && !(can_strike_now && (fe.hp <= 25 || fe.hp_pct() <= 0.40))
                        {
                            continue;
                        }
                        // Reach-2 Polearm/Bannerman turn-order discipline: forbid non-lethal ZoC dives and unscreened dist-2 parking vs unacted enemy melee!
                        let is_unsh_reach2_e = !a.has_shield() && !a.is_ranged() && !a.is_chief() && pri.max_r >= 2;
                        let mut reach2_eng_pen = 0.0f32;
                        if is_unsh_reach2_e {
                            if dz > 0 && !(can_strike_now && fe.hp <= 25) {
                                continue;
                            }
                            let (unact2_e, pend2_e) = reach2_tile_turn_exposure(b, uid, t, &foes[..nf]);
                            if !can_strike_now && pend2_e > 0 {
                                continue;
                            }
                            if b.round <= 2 && engaged_allies_pre == 0 && unact2_e > 0 && fe.hp > 25 {
                                continue;
                            }
                            if unact2_e > 0 {
                                reach2_eng_pen = (unact2_e as f32) * 36.0;
                            }
                            if !(can_strike_now && fe.hp <= 25) {
                                reach2_eng_pen += enemy_aoe_reach2_exposure_penalty(b, uid, t, &foes[..nf]);
                            }
                        }
                        let lw_eng_d = if (a.perks & PERK_LONE_WOLF) != 0 {
                            if b.tile_satisfies_own_lone_wolf(uid, t) { 16.0 } else { -16.0 }
                        } else if b.tile_breaks_allied_lone_wolf(uid, t) {
                            -22.0
                        } else {
                            0.0
                        };
                        let step4_b = if mv_ap <= 4 && ap_left >= 4 { 18.0 } else { 0.0 };
                        let arm_eng_b = if arm_brk_heavy { 34.0 + if ally_surr >= 1 { 14.0 } else { 0.0 } } else { 0.0 };
                        let fire_pen_e = if (a.effects2 & EFF2_IMM_FIRE) == 0 && b.fire_tile_turns[t as usize] > 0 { 18.0 } else { 0.0 };
                        let sc = (if is_side_focus_target(b, side, fi) { 30.0 } else { 16.0 })
                            + (ally_surr as f32) * 12.0
                            + (if can_strike_now { 24.0 } else { 0.0 })
                            + step4_b
                            + arm_eng_b
                            + lw_eng_d
                            - reach2_eng_pen
                            - fire_pen_e
                            + ((t_lvl - b.map.levels[fe.tile as usize]) as f32) * 8.0
                            - (mv_ap as f32) * 1.2;
                        if sc > 18.0 {
                            eng_items.push((sc, t, fi as i16));
                        }
                    }
                }
            }

            // (47) Tactical Retreat / Downhill-Lure Perimeter / Chokepoint
            // Reload/Shot AP discipline for Crossbows & Handgonnes: when not under immediate <=2-hex melee breach,
            // never propose a full-AP retreat that starves same-turn Reload (when unloaded) or Shot (when loaded)!
            let xbow_ret_ap_ok = if ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0) && a.ammo > 0 {
                if (a.flags & FL_IS_LOADED) == 0 && (a.skills & SK_RELOAD) != 0 {
                    let is_fa_r = (a.flags2 & FL2_HAS_FIREARM) != 0;
                    let (rl_ap_r, _) = a.slot_ap_fat(
                        if is_fa_r { SSID_RELOAD_HANDGONNE } else { SSID_RELOAD },
                        if is_fa_r { 6 } else { 4 },
                        15,
                    );
                    min_foe_d <= 2 || ap_left >= rl_ap_r
                } else if (a.flags & FL_IS_LOADED) != 0 {
                    min_foe_d <= 3 || ap_left >= pri.ap_cost
                } else {
                    true
                }
            } else {
                true
            };
            if dz == 0 && xbow_ret_ap_ok {
                let mut nm = 99i32;
                let mut exact_uphill_bait = false;
                let mut inside_uphill_trap = false;
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    let df = b.map.tile_dist(t, fe.tile);
                    nm = nm.min(df);
                    if !fe.is_ranged() && b.map.levels[fe.tile as usize] > t_lvl {
                        let req = if fe.pri_max_r >= 2 { 3 } else { 2 };
                        if df < req {
                            inside_uphill_trap = true;
                        } else if df == req {
                            exact_uphill_bait = true;
                        }
                    }
                }
                if !inside_uphill_trap {
                    let mut adj_blk = 0i32;
                    for d0 in 0..6 {
                        let nb = b.map.neighbors[tu][d0];
                        if nb < 0 || b.map.static_blocked[nb as usize] != 0 {
                            adj_blk += 1;
                        }
                    }
                    let mut has_ally_within_2 = false;
                    let mut has_elev_ally_within_2 = false;
                    for j in 0..b.n_actors {
                        if j == uid { continue; }
                        let al = &b.actors[j];
                        if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.tile >= 0 {
                            if b.map.tile_dist(t, al.tile) <= 2 {
                                has_ally_within_2 = true;
                                if (b.map.levels[al.tile as usize] as i32) >= min_ally_lvl_c + 1 {
                                    has_elev_ally_within_2 = true;
                                }
                            }
                        }
                    }
                    let ranged_threat_kite = a.is_ranged() && (
                        min_any_melee_foe_d <= 2
                        || min_free_melee_foe_d <= 3
                        || (a.hp_pct() <= 0.50 && n_ranged_foes > 0)
                    );
                    let ranged_keep_shot_ok = !(a.is_ranged()
                        && !is_ranged_ammo_depleted(&a)
                        && has_ranged_shot_now
                        && min_any_melee_foe_d >= 3
                        && min_free_melee_foe_d > 3)
                        || has_ranged_target_from(t);
                    let low_hp_kite = ((!a.is_ranged() && a.hp_pct() <= 0.62) || ranged_threat_kite)
                        && ranged_keep_shot_ok
                        && nm > min_foe_d
                        && nm <= 8;
                    let healthy_melee_kite = !a.is_ranged() && a.hp_pct() > 0.62
                        && b.round <= 2 && n_ranged_foes == 0 && engaged_allies_pre == 0
                        && (3..=6).contains(&min_foe_d) && nm > min_foe_d && nm <= min_foe_d + 2
                        && (t_lvl > cur_lvl || has_ally_within_2);
                    let hg_regroup = holding_hg_c && (cur_lvl as i32) <= min_ally_lvl_c
                        && nm > min_foe_d && (t_lvl > cur_lvl || has_elev_ally_within_2);
                    let choke_or_lure = exact_uphill_bait
                        || (!a.is_ranged() && adj_blk >= 2 && t_lvl >= cur_lvl && (2..=4).contains(&nm));
                    let ret_cohesion_ok = !(non_lw_melee_c
                        && a.hp_pct() > 0.62
                        && anc_cnt_c >= 2
                        && ((b.map.tile_dist(t, anc_tile_c) > 4 && b.map.tile_dist(t, anc_tile_c) > cur_anc_d_c)
                            || (a.has_shield() && min_backline_foe_d_c < 99 && nm > min_foe_d && nm > min_backline_foe_d_c)));
                    let fire_escape_r = (a.effects2 & EFF2_IMM_FIRE) == 0
                        && a.tile >= 0
                        && b.fire_tile_turns[a.tile as usize] > 0
                        && b.fire_tile_turns[t as usize] == 0;
                    if fire_escape_r || (ret_cohesion_ok && (low_hp_kite || healthy_melee_kite || hg_regroup || choke_or_lure)) {
                        let fire_pen_r = if (a.effects2 & EFF2_IMM_FIRE) == 0 && b.fire_tile_turns[t as usize] > 0 { 18.0 } else { 0.0 };
                        let sc = (if fire_escape_r { 26.0 } else { 0.0 })
                            + (if exact_uphill_bait { 28.0 } else { 0.0 })
                            + (if low_hp_kite { ((nm - min_foe_d) as f32) * 16.0 } else if healthy_melee_kite { ((nm - min_foe_d) as f32) * 14.0 } else { 0.0 })
                            + (if hg_regroup { 24.0 + ((nm - min_foe_d) as f32) * 6.0 } else { 0.0 })
                            + (if adj_blk >= 2 { 14.0 } else { 0.0 })
                            + ((t_lvl - cur_lvl) as f32) * 10.0
                            - (mv_ap as f32) * 0.8
                            - fire_pen_r;
                        if sc > 14.0 {
                            ret_items.push((sc, t));
                        }
                    }
                }
            }

            // (48) Shieldwall Line Adjacency / Fragile-Ally Screen (respects High-Ground Line Lock & anchors high-ground crest!)
            if !a.is_ranged() && dz <= 1 && !(holding_hg_c && (t_lvl as i32) <= min_ally_lvl_c) {
                let mut adj_sw_ally = 0i32;
                let mut screens_fragile: i16 = -1;
                for d0 in 0..6 {
                    let nb = b.map.neighbors[tu][d0];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let au = b.occ_actor[nb as usize] as usize;
                        if au != uid && b.actors[au].alive() && b.actors[au].side == side {
                            let al = &b.actors[au];
                            if al.has_shield() && (al.effects & EFF_SHIELDWALL) != 0 {
                                adj_sw_ally += 1;
                            }
                            if (al.is_chief() || al.is_ranged() || al.hp_pct() <= 0.55 || (holding_hg_c && !al.has_shield()))
                                && ((al.perks & PERK_LONE_WOLF) == 0 || al.hp_pct() <= 0.30)
                                && screens_fragile < 0
                            {
                                // Must stand strictly closer to nearest foe than the fragile ally!
                                let mut d_me = 99i32;
                                let mut d_al = 99i32;
                                for &fi in &foes[..nf] {
                                    d_me = d_me.min(b.map.tile_dist(t, b.actors[fi].tile));
                                    d_al = d_al.min(b.map.tile_dist(al.tile, b.actors[fi].tile));
                                }
                                let crest_screen_ok = holding_hg_c && a.has_shield() && (t_lvl as i32) >= min_ally_lvl_c + 1 && d_me <= 7;
                                if d_me < d_al && (d_me <= 3 || crest_screen_ok) {
                                    screens_fragile = au as i16;
                                }
                            }
                        }
                    }
                }
                if (a.has_shield() && adj_sw_ally >= 1) || screens_fragile >= 0 {
                    let hg_crest_b = if holding_hg_c && (t_lvl as i32) >= min_ally_lvl_c + 1 { 14.0 } else { 0.0 };
                    let fire_pen_s = if (a.effects2 & EFF2_IMM_FIRE) == 0 && b.fire_tile_turns[t as usize] > 0 { 18.0 } else { 0.0 };
                    let sc = (adj_sw_ally as f32) * 18.0
                        + (if screens_fragile >= 0 { 26.0 } else { 0.0 })
                        + (if a.has_shield() && ap_left >= 4 { 12.0 } else { 0.0 })
                        + hg_crest_b
                        + ((t_lvl - cur_lvl) as f32) * 8.0
                        - (mv_ap as f32) * 0.8
                        - fire_pen_s;
                    if sc > 16.0 {
                        scr_items.push((sc, t, screens_fragile));
                    }
                }
            }
        }
        eng_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        let mut n_eng = 0usize;
        for &(_, t, fu) in &eng_items {
            if n_eng >= 2 { break; }
            if !used_mv_tiles.contains(&t) {
                push_cand_dedup(&mut alts, CandidateAction { kind: MOVE_ENGAGE_KIND, dest_tile: t, target_uid: fu, prio_q: 84 - (n_eng as i16) * 6 });
                used_mv_tiles.push(t);
                n_eng += 1;
            }
        }
        ret_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        let mut n_ret = 0usize;
        for &(_, t) in &ret_items {
            if n_ret >= 2 { break; }
            if !used_mv_tiles.contains(&t) {
                push_cand_dedup(&mut alts, CandidateAction { kind: MOVE_RETREAT_KIND, dest_tile: t, target_uid: -1, prio_q: 80 - (n_ret as i16) * 6 });
                used_mv_tiles.push(t);
                n_ret += 1;
            }
        }
        scr_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        let mut n_scr = 0usize;
        for &(_, t, au) in &scr_items {
            if n_scr >= 2 { break; }
            if !used_mv_tiles.contains(&t) {
                push_cand_dedup(&mut alts, CandidateAction { kind: MOVE_SCREEN_KIND, dest_tile: t, target_uid: au, prio_q: 81 - (n_scr as i16) * 6 });
                used_mv_tiles.push(t);
                n_scr += 1;
            }
        }
        step_atk_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)).then(x.2.cmp(&y.2)));
        let mut sa_seen: Vec<(i16, i16)> = Vec::with_capacity(2);
        for &(_, t, fu) in &step_atk_items {
            if sa_seen.len() >= 2 { break; }
            if !sa_seen.iter().any(|&(st, sf)| st == t && sf == fu) {
                push_cand_dedup(&mut alts, CandidateAction { kind: STEP_AND_ATTACK_KIND, dest_tile: t, target_uid: fu, prio_q: 92 - (sa_seen.len() as i16) * 6 });
                sa_seen.push((t, fu));
            }
        }
        anti_chg_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        let mut ac_picked: Vec<i16> = Vec::with_capacity(2);
        for &(_, t) in &anti_chg_items {
            if ac_picked.len() >= 2 { break; }
            if ac_picked.is_empty() || b.map.tile_dist(ac_picked[0], t) >= 2 {
                push_cand_dedup(&mut alts, CandidateAction { kind: MOVE_ANTI_CHARGE_KIND, dest_tile: t, target_uid: -1, prio_q: 90 - (ac_picked.len() as i16) * 6 });
                ac_picked.push(t);
            }
        }
        occ_corpse_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        let mut oc_picked: Vec<i16> = Vec::with_capacity(2);
        for &(_, t) in &occ_corpse_items {
            if oc_picked.len() >= 2 { break; }
            if !oc_picked.contains(&t) {
                push_cand_dedup(&mut alts, CandidateAction { kind: MOVE_OCCUPY_CORPSE_KIND, dest_tile: t, target_uid: -1, prio_q: 91 - (oc_picked.len() as i16) * 6 });
                oc_picked.push(t);
            }
        }
    }

    alts.sort_by(|x, y| y.prio_q.cmp(&x.prio_q).then(x.kind.cmp(&y.kind)).then(x.target_uid.cmp(&y.target_uid)).then(x.dest_tile.cmp(&y.dest_tile)));
    for c in alts {
        if out.len() >= max_k {
            break;
        }
        out.push(c);
    }
    out
}

/// Gen 79 Phase 2: Generate authentic offensive / lethal / CC counter-actions for an Enemy HVT Min node!
/// Excludes passive player-only maneuvers (`Wait`, `Recover`, `Shieldwall`, `Move Cover`) so Min nodes
/// strictly model real burst-kill / CC / caster traps (Champions, Unholds, Necromancers, 2H Elites).
pub fn generate_enemy_min_cands_rs(b: &FlatBattleState, uid: usize, max_cands: usize) -> Vec<CandidateAction> {
    let lim = max_cands.clamp(1, 12);
    let raw = generate_candidates_rs(b, uid, lim.max(8));
    let mut out = Vec::with_capacity(lim);
    for c in raw {
        let keep = matches!(
            c.kind,
            0 | 4 | 6 | 7 | 8 | 9 | 10 | 11 | 13 | 17 | 25 | 26 | 27 | 28 | 32 | 33 | 34 | 36 | 37
                | 38 | 39 | 40 | 41 | 42 | 44 | 49 | 50 | 51 | 52 | 53 | 54 | 62 | 63 | 64 | 70
                | PALE_SOUL_STRIKE_KIND | PALE_SOUL_CHAIN_KIND | PALE_SOUL_BIND_KIND | DEVASTATING_SWEEP_KIND
        );
        if keep {
            out.push(c);
            if out.len() >= lim {
                break;
            }
        }
    }
    // Inject authentic Enemy Monster adversarial Min-node counter-play (Unhold Fling Back, Hexe Hex/Charm,
    // Nachzehrer Feast/Swallow, Serpent Hook, Schrat Grow Shield, Lindwurm Tail Slam)!
    if uid < b.n_actors && out.len() < lim {
        let a = b.actors[uid];
        if a.alive() && (a.skills & SK_FLING_BACK) != 0 && !a.is_rooted() && a.ap >= 4
            && (!a.uses_fatigue() || a.fat + a.active_skill_fat_cost(20) <= a.fat_max)
        {
            for fi in 0..b.n_actors {
                let e = &b.actors[fi];
                if e.alive() && !e.non_combatant() && e.side != a.side
                    && b.map.tile_dist(a.tile, e.tile) == 1
                    && (e.flags & FL_IMM_KB) == 0 && !e.is_rooted() && (e.effects & EFF_INDOMITABLE) == 0
                    && find_fling_dest(b, a.tile, e.tile) >= 0
                {
                    push_cand_dedup(&mut out, CandidateAction { kind: 36, dest_tile: a.tile, target_uid: fi as i16, prio_q: 98 });
                    if out.len() >= lim { break; }
                }
            }
        }
        if a.alive() && (a.tac_abil_mask & TAC_MON_GROW_SHIELD) != 0 && !a.has_shield() && a.ap >= 5 && out.len() < lim {
            push_cand_dedup(&mut out, CandidateAction { kind: MON_GROW_SHIELD_KIND, dest_tile: a.tile, target_uid: -1, prio_q: 98 });
        }
        if a.alive() && (a.tac_abil_mask & TAC_MON_HEX) != 0 && (a.effects & EFF_HEX_MASTER) == 0 && a.ap >= 4 && out.len() < lim {
            for fi in 0..b.n_actors {
                let e = &b.actors[fi];
                if e.alive() && !e.non_combatant() && e.side != a.side && (1..=8).contains(&b.map.tile_dist(a.tile, e.tile)) {
                    push_cand_dedup(&mut out, CandidateAction { kind: MON_HEX_KIND, dest_tile: a.tile, target_uid: fi as i16, prio_q: 97 });
                    if out.len() >= lim { break; }
                }
            }
        }
        if a.alive() && (a.tac_abil_mask & TAC_MON_CHARM) != 0 && a.ap >= 5 && out.len() < lim {
            for fi in 0..b.n_actors {
                let e = &b.actors[fi];
                if e.alive() && !e.non_combatant() && e.side != a.side && !e.is_undead() && (e.effects & EFF_CHARMED) == 0 && (1..=7).contains(&b.map.tile_dist(a.tile, e.tile)) {
                    push_cand_dedup(&mut out, CandidateAction { kind: MON_CHARM_KIND, dest_tile: a.tile, target_uid: fi as i16, prio_q: 97 });
                    if out.len() >= lim { break; }
                }
            }
        }
        if a.alive() && (a.tac_abil_mask & TAC_MON_SWALLOW) != 0 && a.nach_tier >= 3 && a.swallowed_uid < 0 && out.len() < lim {
            let (sw_ap_m, _) = a.slot_ap_fat(SSID_SWALLOW_WHOLE, 9, 25);
            if a.ap >= sw_ap_m {
                for fi in 0..b.n_actors {
                    let e = &b.actors[fi];
                    if e.alive() && !e.non_combatant() && e.side != a.side
                        && (a.side != 1 || (e.effects2 & EFF2_NON_PLAYER_CTRL) == 0)
                        && b.map.tile_dist(a.tile, e.tile) == 1
                        && !e.is_rooted() && e.base_reach < 9 && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                    {
                        push_cand_dedup(&mut out, CandidateAction { kind: MON_SWALLOW_KIND, dest_tile: a.tile, target_uid: fi as i16, prio_q: 98 });
                        if out.len() >= lim { break; }
                    }
                }
            }
        }
        if a.alive() && (a.tac_abil_mask & TAC_MON_FEAST) != 0 && a.ap >= 4 && out.len() < lim {
            if a.tile >= 0 && (b.corpse_tile[a.tile as usize] & CORPSE_PRESENT) != 0 {
                push_cand_dedup(&mut out, CandidateAction { kind: MON_FEAST_KIND, dest_tile: a.tile, target_uid: -1, prio_q: 97 });
            }
        }
        if a.alive() && (a.tac_abil_mask & TAC_MON_SERPENT_HOOK) != 0 && !a.is_rooted() && a.ap >= 6 && out.len() < lim {
            let (sh_rmin_m, sh_rmax_m) = a.slot_range(SSID_SERPENT_HOOK, 1, 3);
            for fi in 0..b.n_actors {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if e.alive() && !e.non_combatant() && e.side != a.side && d >= sh_rmin_m && d <= sh_rmax_m
                    && (e.flags & FL_IMM_KB) == 0 && !e.is_rooted() && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                {
                    push_cand_dedup(&mut out, CandidateAction { kind: MON_SERPENT_HOOK_KIND, dest_tile: a.tile, target_uid: fi as i16, prio_q: 96 });
                    if out.len() >= lim { break; }
                }
            }
        }
        if a.alive() && (a.tac_abil_mask & TAC_MON_TAIL_SLAM_ANY) != 0 && a.ap >= 4 && out.len() < lim {
            if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_BIG) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM_BIG) {
                let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM_BIG, 4, 25);
                if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                    let mut n_ring_m = 0usize;
                    for dir in 0..6 {
                        let nb = b.map.neighbors[a.tile as usize][dir];
                        if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                            let u = b.occ_actor[nb as usize] as usize;
                            if b.actors[u].alive() && b.actors[u].side != a.side && (b.actors[u].effects2 & EFF2_LINDWURM_FLAG) == 0 {
                                n_ring_m += 1;
                            }
                        }
                    }
                    if n_ring_m >= 2 {
                        push_cand_dedup(&mut out, CandidateAction { kind: MON_TAIL_SLAM_KIND, dest_tile: a.tile, target_uid: TAIL_SUB_BIG, prio_q: 97 });
                    }
                }
            }
            if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_SPLIT) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM_SPLIT) && out.len() < lim {
                let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM_SPLIT, 4, 25);
                if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                    for dir in 0..6 {
                        let aim = b.map.neighbors[a.tile as usize][dir];
                        if aim < 0 { continue; }
                        let (ln, nl) = aoe_split_tiles(&b.map, a.tile, aim);
                        if eval_aoe_tiles(b, a.side, &ln[..nl]).0 >= 2 {
                            push_cand_dedup(&mut out, CandidateAction { kind: MON_TAIL_SLAM_KIND, dest_tile: aim, target_uid: TAIL_SUB_SPLIT, prio_q: 97 });
                            if out.len() >= lim { break; }
                        }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_MON_TAIL_SLAM) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM) && out.len() < lim {
                let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM, 4, 20);
                if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                    for dir in 0..6 {
                        let aim = b.map.neighbors[a.tile as usize][dir];
                        if aim < 0 { continue; }
                        let (arc, na) = aoe_swing_tiles(&b.map, a.tile, aim);
                        if eval_aoe_tiles(b, a.side, &arc[..na]).0 >= 2 {
                            push_cand_dedup(&mut out, CandidateAction { kind: MON_TAIL_SLAM_KIND, dest_tile: aim, target_uid: TAIL_SUB_STD, prio_q: 97 });
                            if out.len() >= lim { break; }
                        }
                    }
                }
            }
        }
        // Single-bitmask gate so non-Crusader units incur zero extra overhead (<15% EBC2 hot-path budget)
        if a.alive() && (a.tac_abil_mask & TAC_CRUS_ANY) != 0 && out.len() < lim {
            if (a.tac_abil_mask & TAC_CRUS_SANCTIFY) != 0 && a.ap >= 5 && !a.is_live_slot_root_unusable(SSID_CRUS_SANCTIFY) {
                for fi in 0..b.n_actors {
                    let e = &b.actors[fi];
                    if e.alive() && !e.non_combatant() && e.side != a.side && (1..=3).contains(&b.map.tile_dist(a.tile, e.tile)) {
                        push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_SANCTIFY, target_uid: fi as i16, prio_q: 97 });
                        if out.len() >= lim { break; }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_INDICTMENT) != 0 && a.ap >= 4 && !a.is_live_slot_root_unusable(SSID_CRUS_INDICTMENT) && out.len() < lim {
                for fi in 0..b.n_actors {
                    let e = &b.actors[fi];
                    if e.alive() && !e.non_combatant() && e.side != a.side && (e.effects & EFF_CRUS_INDICTED) == 0 && (1..=5).contains(&b.map.tile_dist(a.tile, e.tile)) {
                        push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_INDICTMENT, target_uid: fi as i16, prio_q: 96 });
                        if out.len() >= lim { break; }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_HOLY_SMITE) != 0 && a.ap >= 6 && !a.is_live_slot_root_unusable(SSID_CRUS_HOLY_SMITE) && out.len() < lim {
                for fi in 0..b.n_actors {
                    let e = &b.actors[fi];
                    if e.alive() && !e.non_combatant() && e.side != a.side && (1..=2).contains(&b.map.tile_dist(a.tile, e.tile)) {
                        push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_HOLY_SMITE, target_uid: fi as i16, prio_q: 96 });
                        if out.len() >= lim { break; }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_MERCY) != 0 && a.ap >= 4 && !a.is_live_slot_root_unusable(SSID_CRUS_MERCY) && out.len() < lim {
                for fi in 0..b.n_actors {
                    let e = &b.actors[fi];
                    if e.alive() && !e.non_combatant() && e.side != a.side && e.hp_pct() < 0.50 && b.map.tile_dist(a.tile, e.tile) == 1 {
                        push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_MERCY, target_uid: fi as i16, prio_q: 98 });
                        if out.len() >= lim { break; }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_REDEMPTION) != 0 && a.ap >= 4 && !a.is_live_slot_root_unusable(SSID_CRUS_REDEMPTION) && out.len() < lim {
                for ai in 0..b.n_actors {
                    let al = &b.actors[ai];
                    if ai != uid && al.alive() && al.side == a.side && al.hp_pct() < 0.70 && (1..=4).contains(&b.map.tile_dist(a.tile, al.tile)) {
                        push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_REDEMPTION, target_uid: ai as i16, prio_q: 95 });
                        if out.len() >= lim { break; }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_CLEANSE) != 0 && a.ap >= 3 && !a.is_live_slot_root_unusable(SSID_CRUS_CLEANSE) && out.len() < lim {
                for ai in 0..b.n_actors {
                    let al = &b.actors[ai];
                    if al.alive() && al.side == a.side && b.map.tile_dist(a.tile, al.tile) <= 3
                        && (al.is_stunned()
                            || al.daze_turns > 0
                            || al.bleed_stacks >= 2
                            || al.poison_turns > 0
                            || al.spider_poison_turns > 0
                            || al.undead_poison_turns > 0
                            || al.corpse_poison_turns > 0
                            || al.curse_turns > 0)
                    {
                        push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_CLEANSE, target_uid: ai as i16, prio_q: 96 });
                        if out.len() >= lim { break; }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_INSPIRATION) != 0 && a.ap >= 4 && !a.is_live_slot_root_unusable(SSID_CRUS_INSPIRATION) && out.len() < lim {
                for ai in 0..b.n_actors {
                    let al = &b.actors[ai];
                    if ai != uid && al.alive() && al.side == a.side && al.is_turn_done == 0 && (1..=3).contains(&b.map.tile_dist(a.tile, al.tile)) {
                        push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_INSPIRATION, target_uid: ai as i16, prio_q: 94 });
                        if out.len() >= lim { break; }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_BLESSING) != 0 && a.ap >= 4 && !a.is_live_slot_root_unusable(SSID_CRUS_BLESSING) && out.len() < lim {
                for ai in 0..b.n_actors {
                    let al = &b.actors[ai];
                    if al.alive() && al.side == a.side && (al.effects & EFF_CRUS_WARD) == 0 && b.map.tile_dist(a.tile, al.tile) <= 3 {
                        push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_BLESSING, target_uid: ai as i16, prio_q: 93 });
                        if out.len() >= lim { break; }
                    }
                }
            }
            if (a.tac_abil_mask & TAC_CRUS_FLAGELLATE) != 0 && a.hp > 25 && a.ap >= 2 && !a.is_live_slot_root_unusable(SSID_CRUS_FLAGELLATE) && out.len() < lim {
                push_cand_dedup(&mut out, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_FLAGELLATE, target_uid: -1, prio_q: 92 });
            }
        }
        if a.alive() && (a.tac_abil_mask & TAC_MARROW_PASTE) != 0 && a.ap >= 4 && out.len() < lim {
            for dir in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let au = b.occ_actor[nb as usize] as usize;
                    if b.actors[au].alive() && b.actors[au].side == a.side && b.actors[au].is_undead() && b.actors[au].hp_pct() < 0.75 {
                        push_cand_dedup(&mut out, CandidateAction { kind: ALLY_RESCUE_KIND, dest_tile: RESC_SUB_MARROW_PASTE, target_uid: au as i16, prio_q: 94 });
                        break;
                    }
                }
            }
        }
    }
    if out.is_empty() {
        let rt = if uid < b.n_actors { b.actors[uid].tile } else { 0 };
        out.push(CandidateAction { kind: 0, dest_tile: rt, target_uid: -1, prio_q: 100 });
    }
    out
}

/// Apply one atomic `CandidateAction` on `b` (`0=END`, `1=ACTED`, `2=WAIT`).
pub fn execute_candidate_rs(b: &mut FlatBattleState, uid: usize, cand: &CandidateAction, fallback_regime: u8) -> u8 {
    let side = b.actors[uid].side;
    match cand.kind {
        0 => step_actor_regime(b, uid, fallback_regime),
        1 => if b.actors[uid].wait_spent == 0 { 2 } else { 0 },
        2 => if execute_recover(&mut b.actors[uid]) { 0 } else { 0 },
        3 => {
            let (ap_c, fc) = b.actors[uid].slot_ap_fat(SSID_INDOMITABLE, 5, 25);
            if b.actors[uid].ap >= ap_c && (!b.actors[uid].uses_fatigue() || b.actors[uid].fat + fc <= b.actors[uid].fat_max) {
                b.actors[uid].ap -= ap_c;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + fc).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_INDOMITABLE;
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        4 => {
            let (ap_c, fc) = b.actors[uid].slot_ap_fat(SSID_ADRENALINE, 1, 20);
            if b.actors[uid].ap >= ap_c && (!b.actors[uid].uses_fatigue() || b.actors[uid].fat + fc <= b.actors[uid].fat_max) {
                b.actors[uid].ap -= ap_c;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + fc).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_ADRENALINE;
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        5 => {
            let (sw_ap, fc) = shieldwall_costs(b, uid);
            if b.actors[uid].ap >= sw_ap && b.actors[uid].has_shield() && (!b.actors[uid].uses_fatigue() || b.actors[uid].fat + fc <= b.actors[uid].fat_max) {
                b.actors[uid].ap -= sw_ap;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + fc).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_SHIELDWALL;
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        6 => {
            let ti = cand.target_uid as usize;
            let sw_ap = if (b.actors[uid].skills & SK_THROW_NET) != 0 { 0 } else { quick_hands_swap_ap(&b.actors[uid], false, false) };
            let (net_ap, fc) = b.actors[uid].slot_ap_fat(SSID_THROW_NET, 5, 15);
            let def_net_rmax = if (b.actors[uid].perks2 & PERK2_ANGLER) != 0 { 3 } else { 2 };
            let (net_rmin, net_rmax) = b.actors[uid].slot_range(SSID_THROW_NET, 1, def_net_rmax);
            if ti < b.n_actors && b.actors[ti].alive() && !b.actors[ti].is_rooted() && b.actors[ti].base_reach < 9 && (b.actors[ti].flags & FL_IMM_ROOT) == 0
                && { let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile); d >= net_rmin && d <= net_rmax }
                && (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1
                && b.actors[uid].ap >= sw_ap + net_ap && (!b.actors[uid].uses_fatigue() || b.actors[uid].fat + fc <= b.actors[uid].fat_max)
            {
                let d_net = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                if sw_ap == 0 && (b.actors[uid].skills & SK_THROW_NET) == 0 {
                    b.actors[uid].quick_hands_spent = 1;
                }
                let had_eq_net = (b.actors[uid].skills & SK_THROW_NET) != 0;
                b.actors[uid].ap -= sw_ap + net_ap;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + fc).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
                b.actors[uid].skills &= !SK_THROW_NET;
                b.actors[uid].flags &= !FL_BAG_NET;
                b.actors[uid].flags2 &= !FL2_HAS_OFFHAND_NET;
                if had_eq_net && !b.actors[uid].is_2h() && !b.actors[uid].has_shield() && (b.actors[uid].flags2 & FL2_GAINED_DOUBLE_GRIP) == 0 {
                    b.actors[uid].melee_mult *= 1.25;
                    b.actors[uid].flags2 |= FL2_GAINED_DOUBLE_GRIP;
                }
                b.actors[ti].effects |= EFF_NET;
                apply_angler_net_6ap_if_eligible(b, uid, ti, d_net);
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        7 => {
            let ti = cand.target_uid as usize;
            let sw_ap = if (b.actors[uid].skills & SK_DISARM) != 0 { 0 } else { quick_hands_swap_ap(&b.actors[uid], false, false) };
            let (dis_ap, dis_fat) = b.actors[uid].slot_ap_fat(SSID_DISARM, 5, 20);
            let (dis_rmin, dis_rmax) = b.actors[uid].slot_range(SSID_DISARM, 1, 3);
            if ti < b.n_actors && b.actors[ti].alive() && b.actors[uid].disarm_turns == 0
                && { let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile); d >= dis_rmin && d <= dis_rmax }
                && (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1
                && has_los(&b.map, b.actors[uid].tile, b.actors[ti].tile)
                && b.actors[uid].ap >= sw_ap + dis_ap
                && (!b.actors[uid].uses_fatigue() || b.actors[uid].fat + dis_fat <= b.actors[uid].fat_max)
            {
                if sw_ap == 0 && (b.actors[uid].skills & SK_DISARM) == 0 {
                    b.actors[uid].quick_hands_spent = 1;
                }
                b.actors[uid].ap -= sw_ap;
                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                p.is_disarm = true;
                p.ap_cost = dis_ap;
                p.fat_cost = dis_fat;
                p.fat_is_final = true;
                p.min_r = dis_rmin;
                p.max_r = dis_rmax;
                p.hit_bonus = if (b.actors[uid].perks & PERK_MAST_CLEAVER) != 0 { -10 } else { -20 };
                execute_attack(b, uid, ti, &p);
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        8 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive() && b.actors[uid].disarm_turns == 0 {
                let (st_ap, st_fat) = b.actors[uid].slot_ap_fat(SSID_STUN, if b.actors[uid].is_2h() { 6 } else { 4 }, 25);
                let (st_rmin, st_rmax) = b.actors[uid].slot_range(SSID_STUN, 1, 1);
                let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                if d >= st_rmin && d <= st_rmax && (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1 {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.is_stun = true;
                    p.ap_cost = st_ap;
                    p.fat_cost = st_fat;
                    p.fat_is_final = true;
                    p.min_r = st_rmin;
                    p.max_r = st_rmax;
                    p.dmg_mult = 0.50;
                    if execute_attack(b, uid, ti, &p) { return 1; }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        9 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive() {
                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                let kb_ssid = if (b.actors[uid].skills & SK_PUMMEL) != 0 {
                    p.is_pummel = true;
                    SSID_PUMMEL
                } else if (b.actors[uid].skills & SK_REPEL) != 0 {
                    p.is_repel = true;
                    SSID_REPEL
                } else {
                    p.is_knockback = true;
                    SSID_KNOCK_BACK
                };
                let (def_kb_ap, def_kb_fat) = if kb_ssid == SSID_PUMMEL {
                    (6, 25)
                } else if kb_ssid == SSID_REPEL {
                    (5, 20)
                } else {
                    (4, 20)
                };
                let (kb_ap, kb_fat) = b.actors[uid].slot_ap_fat(kb_ssid, def_kb_ap, def_kb_fat);
                let (kb_rmin, kb_rmax) = b.actors[uid].slot_range(kb_ssid, if kb_ssid == SSID_REPEL { 2 } else { 1 }, if kb_ssid == SSID_REPEL { 2 } else { 1 });
                let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                let kb_wep_ok = kb_ssid == SSID_KNOCK_BACK || b.actors[uid].disarm_turns == 0;
                let has_sm_kick = (b.actors[uid].tac_abil_mask & TAC_SM_KICK) != 0;
                // Gen 88 (#41): Pummel requires !is_rooted() and allows attacking & staggering even when knockback is blocked
                let kb_dest_ok = if kb_ssid == SSID_PUMMEL {
                    !b.actors[uid].is_rooted()
                } else {
                    has_valid_knockback_dest(b, b.actors[uid].tile, b.actors[ti].tile)
                };
                if kb_wep_ok
                    && (kb_ssid != SSID_KNOCK_BACK || b.actors[uid].has_shield() || has_sm_kick)
                    && d >= kb_rmin && d <= kb_rmax
                    && (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1
                    && kb_dest_ok
                {
                    p.ap_cost = kb_ap;
                    p.fat_cost = kb_fat;
                    p.fat_is_final = true;
                    p.min_r = kb_rmin;
                    p.max_r = kb_rmax;
                    if execute_attack(b, uid, ti, &p) {
                        if has_sm_kick && b.actors[ti].alive() {
                            b.actors[ti].stagger_turns = b.actors[ti].stagger_turns.max(1);
                            b.actors[ti].effects |= EFF_STAGGERED;
                        }
                        return 1;
                    }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        10 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive() && b.actors[uid].disarm_turns == 0 {
                let p = AttackProfile::secondary_of(&b.actors[uid])
                    .unwrap_or_else(|| AttackProfile::primary_of(&b.actors[uid]));
                let dev_cd_ok = (p.sec_flags & SEC_FL_DEVASTATING_BLOW) == 0
                    || b.round > b.actors[uid].devastating_cd_until;
                let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                let dl = (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs();
                let geom_ok = if p.is_lunge {
                    !b.actors[uid].is_rooted() && d >= p.min_r && d <= p.max_r && find_lunge_dest(b, b.actors[uid].tile, b.actors[ti].tile) >= 0
                } else if p.is_ranged {
                    let elev = (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).max(0) as i32;
                    d >= p.min_r && d <= p.max_r + elev && has_los(&b.map, b.actors[uid].tile, b.actors[ti].tile)
                } else {
                    d >= p.min_r && d <= p.max_r && dl <= 1
                };
                if dev_cd_ok && geom_ok && execute_attack(b, uid, ti, &p) { return 1; }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        ATTACK_PRIMARY_KIND => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive() && b.actors[uid].disarm_turns == 0 {
                let p = AttackProfile::primary_of(&b.actors[uid]);
                let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                let dl = (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]) as i32;
                let max_r_eff = p.max_r + if p.is_ranged { dl.max(0) } else { 0 };
                let geom_ok = d >= p.min_r && d <= max_r_eff && (p.is_ranged || dl.abs() <= 1) && (!p.is_ranged || has_los(&b.map, b.actors[uid].tile, b.actors[ti].tile));
                if geom_ok && execute_attack(b, uid, ti, &p) { return 1; }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        11 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive() && b.actors[uid].disarm_turns == 0 {
                let (dec_ap, dec_fat) = b.actors[uid].slot_ap_fat(SSID_DECAPITATE, b.actors[uid].pri_ap as i16, 20);
                let (dec_rmin, dec_rmax) = b.actors[uid].slot_range(SSID_DECAPITATE, 1, 1);
                let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                if d >= dec_rmin && d <= dec_rmax && (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1 {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.is_decap = true;
                    p.ap_cost = dec_ap;
                    p.fat_cost = dec_fat;
                    p.fat_is_final = true;
                    p.min_r = dec_rmin;
                    p.max_r = dec_rmax;
                    if execute_attack(b, uid, ti, &p) { return 1; }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        12 => {
            let (ta_ap, ta_fat) = b.actors[uid].slot_ap_fat(SSID_TAKE_AIM, 2, 25);
            if b.actors[uid].ap >= ta_ap && (b.actors[uid].effects & EFF_TAKE_AIM) == 0
                && (!b.actors[uid].uses_fatigue() || b.actors[uid].fat + ta_fat <= b.actors[uid].fat_max)
            {
                b.actors[uid].ap -= ta_ap;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + ta_fat).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_TAKE_AIM;
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        13 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive() {
                let (as_ap, as_fat) = b.actors[uid].slot_ap_fat(SSID_AIMED_SHOT, 7, 20);
                let (as_rmin, as_rmax) = b.actors[uid].slot_range(SSID_AIMED_SHOT, 2, 8);
                let as_dmg = b.actors[uid].find_skill_slot(SSID_AIMED_SHOT)
                    .map(|sl| if sl.dmg_mult_pct > 0 { (sl.dmg_mult_pct as f32) * 0.01 } else { 1.10 })
                    .unwrap_or(1.10);
                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                p.is_ranged = true;
                p.is_aimed = true;
                p.ap_cost = as_ap;
                p.fat_cost = as_fat;
                p.fat_is_final = true;
                p.min_r = as_rmin;
                p.max_r = as_rmax;
                p.hit_bonus += 10;
                p.dmg_mult = as_dmg;
                if execute_attack(b, uid, ti, &p) { return 1; }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        14 => {
            // Pure Rotation (`d == 1`; Gen 88 #42 moved BGP Feint to standalone `BGP_FEINT_KIND = 84`)
            let au = cand.target_uid as usize;
            let (rot_ap, rot_fat) = b.actors[uid].slot_ap_fat(SSID_ROTATION, 4, 25);
            if (b.actors[uid].skills & SK_ROTATION) != 0
                && au < b.n_actors && b.actors[au].alive() && b.actors[au].side == side
                && !b.actors[uid].is_rooted() && !b.actors[au].is_rooted() && !b.actors[au].is_stunned()
                && !b.actors[au].is_immobile_mortar() && (b.actors[au].effects & EFF_UNHOLD_RACIAL) == 0
                && b.actors[uid].ap >= rot_ap
                && (!b.actors[uid].uses_fatigue() || b.actors[uid].fat + rot_fat <= b.actors[uid].fat_max)
            {
                let t_me = b.actors[uid].tile;
                let t_al = b.actors[au].tile;
                let d = b.map.tile_dist(t_me, t_al);
                if d == 1 && (b.map.levels[t_me as usize] - b.map.levels[t_al as usize]).abs() <= 1 {
                    b.actors[uid].ap -= rot_ap;
                    if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + rot_fat).min(b.actors[uid].fat_max); }
                    on_actor_used_active_skill(b, uid, false);
                    apply_fly_swarm_action_fatigue(b, uid);
                    b.actors[uid].tile = t_al;
                    b.actors[au].tile = t_me;
                    b.occ_actor[t_al as usize] = uid as i16;
                    b.occ_actor[t_me as usize] = au as i16;
                    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
                    b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                    b.actors[au].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                    validate_cover_ally_links(b, uid);
                    validate_cover_ally_links(b, au);
                    return 1;
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        15 | 16 | MOVE_ENGAGE_KIND | MOVE_RETREAT_KIND | MOVE_SCREEN_KIND | MOVE_ANTI_CHARGE_KIND | MOVE_OCCUPY_CORPSE_KIND => {
            let dest = cand.dest_tile;
            if dest >= 0 && (dest as usize) < b.map.n_tiles && b.occ_actor[dest as usize] < 0 {
                let rg = compute_reachable(b, uid, b.actors[uid].ap);
                let du = dest as usize;
                if rg.best_ap[du] < 99 && move_actor(b, uid, dest, rg.best_ap[du], rg.best_fat[du], rg.best_steps[du]) {
                    return 1;
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        STEP_AND_ATTACK_KIND => {
            let dest = cand.dest_tile;
            let ti = cand.target_uid as usize;
            let mut moved = false;
            if dest >= 0 && (dest as usize) < b.map.n_tiles {
                if dest == b.actors[uid].tile {
                    moved = true;
                } else if b.occ_actor[dest as usize] < 0 {
                    let rg = compute_reachable(b, uid, b.actors[uid].ap);
                    let du = dest as usize;
                    if rg.best_ap[du] < 99 && move_actor(b, uid, dest, rg.best_ap[du], rg.best_fat[du], rg.best_steps[du]) {
                        moved = true;
                    }
                }
            }
            if moved && b.actors[uid].alive() && ti < b.n_actors && b.actors[ti].alive() {
                let p = AttackProfile::primary_of(&b.actors[uid]);
                let _ = execute_attack(b, uid, ti, &p);
                return 1;
            }
            if moved {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        17 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive() && (b.actors[ti].perks2 & PERK2_IMM_LEG) == 0 {
                let (ak_ap, ak_fat) = b.actors[uid].slot_ap_fat(SSID_ARROW_KNEE, 4, 20);
                let (ak_rmin, ak_rmax) = b.actors[uid].slot_range(SSID_ARROW_KNEE, 2, 7);
                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                p.is_ranged = true;
                p.is_knee_arrow = true;
                p.ap_cost = ak_ap;
                p.fat_cost = ak_fat;
                p.fat_is_final = true;
                p.min_r = ak_rmin;
                p.max_r = ak_rmax;
                p.hit_bonus = -10;
                p.dist_pen = -4;
                p.dmg_mult = 1.0;
                if execute_attack(b, uid, ti, &p) { return 1; }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        18 => {
            let au = cand.target_uid as usize;
            if execute_cover_ally_rs(b, uid, au) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        19 => {
            let dest = cand.dest_tile;
            let (fw_ap, fw_fat) = b.actors[uid].slot_ap_fat(SSID_FOOTWORK, 3, 20);
            let cur_t = b.actors[uid].tile;
            if dest >= 0 && (dest as usize) < b.map.n_tiles && b.occ_actor[dest as usize] < 0
                && !b.actors[uid].is_rooted()
                && zoc_count_at(b, cur_t, side) >= 1
                && b.map.tile_dist(cur_t, dest) == 1
                && (b.map.levels[dest as usize] - b.map.levels[cur_t as usize]).abs() <= 1
                && b.actors[uid].ap >= fw_ap && (!b.actors[uid].uses_fatigue() || b.actors[uid].fat + fw_fat <= b.actors[uid].fat_max)
            {
                if move_actor_opts(b, uid, dest, fw_ap, fw_fat, 1, true) {
                    b.actors[uid].used_skill = 1;
                    return 1;
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        // Mentor atomic spells (24..31)
        24 => {
            let st = cand.dest_tile;
            let (ps_ap, ps_fat) = b.actors[uid].slot_ap_fat(SSID_PALE_SUMMON, 4, 0);
            let is_skel = (b.actors[uid].skills & SK_SUMMON_SKEL) != 0 && b.skel_free > 0;
            let can_z = (b.actors[uid].skills & SK_SUMMON_ZOMBIE) != 0 && b.zombie_free > 0;
            if st >= 0 && (st as usize) < b.map.n_tiles && b.occ_actor[st as usize] < 0 && b.n_actors < MAX_ACTORS
                && b.actors[uid].ap >= ps_ap && (!b.actors[uid].uses_fatigue() || b.actors[uid].fat + ps_fat <= b.actors[uid].fat_max)
                && (is_skel || can_z)
            {
                if is_skel { b.skel_free -= 1; } else { b.zombie_free -= 1; }
                b.actors[uid].ap -= ps_ap;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + ps_fat).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                let nu = b.n_actors;
                let mut m = FlatActor::default();
                m.uid = nu as u16;
                m.side = side;
                m.orig_side = side;
                m.tile = st;
                m.flags = FL_ALIVE | FL_UNDEAD | FL_SUMMON | if is_skel { FL_SKELETON | FL_HAS_SHIELD } else { FL_IS_ZOMBIE };
                m.morale = MORALE_IGNORE;
                let tier7 = (b.actors[uid].perks2 & PERK2_BGP_SUMMON_MASTERY) != 0;
                m.hp_max = if is_skel {
                    if tier7 { 110 } else { 75 }
                } else if tier7 {
                    165
                } else {
                    115
                };
                m.hp = m.hp_max;
                m.body_arm_max = if is_skel {
                    if tier7 { 190 } else { 120 }
                } else if tier7 {
                    145
                } else {
                    70
                };
                m.body_arm = m.body_arm_max;
                m.head_arm_max = if is_skel {
                    if tier7 { 170 } else { 105 }
                } else if tier7 {
                    130
                } else {
                    60
                };
                m.head_arm = m.head_arm_max;
                m.msk = if tier7 { if is_skel { 72 } else { 68 } } else { 60 };
                m.r1_msk_unbaked = m.msk as f32;
                m.mdef = if is_skel {
                    if tier7 { 20 } else { 14 }
                } else if tier7 {
                    12
                } else {
                    6
                };
                m.r1_mdef_unbaked = m.mdef as f32;
                m.rdef = 10; m.r1_rdef_unbaked = 10.0;
                if is_skel { m.sh_cond = if tier7 { 48 } else { 32 }; m.sh_mdef = 15; m.sh_rdef = 15; m.r1_sh_mdef = 15; m.r1_sh_rdef = 15; m.r1_mdef_unbaked += 15.0; }
                m.dmg_min = if tier7 { if is_skel { 48 } else { 52 } } else { 34 };
                m.dmg_max = if tier7 { if is_skel { 68 } else { 76 } } else { 50 };
                m.pri_ap = 4; m.pri_fat = 8;
                m.skills = SK_PRIMARY_MELEE | if is_skel { SK_SHIELDWALL } else { 0 };
                m.master_uid = uid as i16;
                if (b.actors[uid].perks & PERK_NECRO_FLY_SWARM) != 0 {
                    m.perks2 |= PERK2_FLY_SWARM_MINION;
                }
                b.actors[nu] = m;
                b.occ_actor[st as usize] = nu as i16;
                b.push_tq(nu as u16);
                b.n_actors += 1;
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        25 => {
            let rt = cand.dest_tile;
            let is_bgp = (b.actors[uid].skills & SK_BGP_RAISE) != 0;
            if execute_raise_undead_skill(b, uid, rt, is_bgp) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        26 => {
            if execute_corpse_explosion_skill(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        27 => {
            let ti = cand.target_uid as usize;
            if execute_curse_of_ages_rs(b, uid, ti) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        NETHER_STEP_KIND | BANSHEE_WAIL_KIND | HORRIFIC_WAIL_KIND | GHOST_TOUCH_KIND => {
            if execute_ghost_skill(b, uid, cand.kind, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        28 => {
            if execute_weaken(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        29 => {
            let ti = cand.target_uid as usize;
            if execute_necro_infusion_rs(b, uid, ti) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        30 => {
            let ti = cand.target_uid as usize;
            if execute_possess_skill(b, uid, ti) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        31 => {
            let ti = cand.target_uid as usize;
            if execute_flesh_reforge(b, uid, ti) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        32 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive() && b.actors[uid].has_shield() && (b.actors[ti].flags2 & FL2_IMM_DAZE) == 0 {
                let (sb_ap, sb_fat) = b.actors[uid].slot_ap_fat(SSID_SHIELD_BASH, 4, shield_bash_fat(&b.actors[uid]));
                let (sb_rmin, sb_rmax) = b.actors[uid].slot_range(SSID_SHIELD_BASH, 1, 1);
                let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                if d >= sb_rmin && d <= sb_rmax && (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1 {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.is_shield_bash = true;
                    p.ap_cost = sb_ap;
                    p.fat_cost = sb_fat;
                    p.fat_is_final = true;
                    p.min_r = sb_rmin;
                    p.max_r = sb_rmax;
                    p.hit_bonus = 25;
                    if execute_attack(b, uid, ti, &p) { return 1; }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        33 => {
            // Split Shield: auto-hits target shield (`a.sh_dmg`), deals equal Fatigue to living target! Unified `slot_ap_fat` + `slot_range` + `|ΔLevel| <= 1`!
            let ti = cand.target_uid as usize;
            let (ss_ap, fc) = b.actors[uid].slot_ap_fat(SSID_SPLIT_SHIELD, if b.actors[uid].is_2h() { 6 } else { 4 }, 18);
            let (ss_rmin, ss_rmax) = b.actors[uid].slot_range(SSID_SPLIT_SHIELD, 1, 1);
            if ti < b.n_actors && b.actors[ti].alive() && b.actors[uid].disarm_turns == 0 && b.actors[ti].has_shield()
                && { let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile); d >= ss_rmin && d <= ss_rmax }
                && (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1
                && b.actors[uid].ap >= ss_ap
                && (!b.actors[uid].uses_fatigue() || b.actors[uid].fat + fc <= b.actors[uid].fat_max)
            {
                b.actors[uid].ap -= ss_ap;
                if b.actors[uid].uses_fatigue() {
                    b.actors[uid].fat = (b.actors[uid].fat + fc).min(b.actors[uid].fat_max);
                }
                b.actors[uid].used_skill = 1;
                apply_fly_swarm_action_fatigue(b, uid);
                let sh_dmg: i16 = if b.actors[uid].sh_dmg > 0 { b.actors[uid].sh_dmg } else if b.actors[uid].is_2h() { 36 } else { 24 };
                b.actors[ti].sh_cond = (b.actors[ti].sh_cond - sh_dmg).max(0);
                if b.actors[ti].uses_fatigue() {
                    b.actors[ti].fat = (b.actors[ti].fat + sh_dmg).min(b.actors[ti].fat_max);
                }
                if b.actors[ti].sh_cond <= 0 {
                    b.actors[ti].flags &= !FL_HAS_SHIELD;
                    b.actors[ti].effects &= !EFF_SHIELDWALL;
                    b.actors[ti].sh_mdef = 0;
                    b.actors[ti].sh_rdef = 0;
                    validate_cover_ally_links(b, ti);
                }
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        34 => {
            // Gen 88 (#57): Prefer Reforged Pocket Sand (`SSID_POCKET_SAND` / `SK_POCKET_SAND`) before `SSID_THROW_DIRT` (`SK_THROW_DIRT`)!
            let ti = cand.target_uid as usize;
            let use_ps = (b.actors[uid].skills & SK_POCKET_SAND) != 0
                && b.actors[uid].pocket_sand_uses > 0
                && !b.actors[uid].is_live_slot_root_unusable(SSID_POCKET_SAND);
            let use_td = !use_ps
                && (b.actors[uid].skills & SK_THROW_DIRT) != 0
                && !b.actors[uid].is_live_slot_root_unusable(SSID_THROW_DIRT);
            let sand_ssid = if use_ps { SSID_POCKET_SAND } else { SSID_THROW_DIRT };
            let (td_ap, fc) = b.actors[uid].slot_ap_fat(sand_ssid, 3, 5);
            let (td_rmin, td_rmax) = b.actors[uid].slot_range(sand_ssid, 1, 1);
            if (use_ps || use_td) && ti < b.n_actors && b.actors[ti].alive()
                && { let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile); d >= td_rmin && d <= td_rmax }
                && (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1
                && b.actors[uid].ap >= td_ap
                && (!b.actors[uid].uses_fatigue() || b.actors[uid].fat + fc <= b.actors[uid].fat_max)
            {
                b.actors[uid].ap -= td_ap;
                if b.actors[uid].uses_fatigue() {
                    b.actors[uid].fat = (b.actors[uid].fat + fc).min(b.actors[uid].fat_max);
                }
                b.actors[uid].used_skill = 1;
                if use_ps {
                    b.actors[uid].pocket_sand_uses = b.actors[uid].pocket_sand_uses.saturating_sub(1);
                    if b.actors[uid].pocket_sand_uses == 0 {
                        b.actors[uid].skills &= !SK_POCKET_SAND;
                    }
                }
                b.actors[ti].effects |= EFF_DISTRACTED;
                b.actors[ti].distracted_turns = b.actors[ti].distracted_turns.max(1);
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        35 => {
            // Spearwall: exact `slot_ap_fat(SSID_SPEARWALL, 4, 30)`, blocks rushing beasts/melee with AoO!
            let (spw_ap, fc) = b.actors[uid].slot_ap_fat(SSID_SPEARWALL, 4, 30);
            if (b.actors[uid].skills & SK_SPEARWALL) != 0 && (b.actors[uid].effects & EFF_SPEARWALL) == 0
                && b.actors[uid].ap >= spw_ap && (!b.actors[uid].uses_fatigue() || b.actors[uid].fat + fc <= b.actors[uid].fat_max)
            {
                b.actors[uid].ap -= spw_ap;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + fc).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_SPEARWALL;
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        36 => {
            // Authentic Unhold `SK_FLING_BACK` (used by Unhold HVT Min-nodes!)
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && execute_fling_back(b, uid, ti) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        37 => {
            // Billhook / Polearm `actives.hook`: pulls target from dist 2 to adjacent tile & staggers (zero double-discount!)
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive() && b.actors[uid].disarm_turns == 0 {
                let (hk_ap, hk_fat) = b.actors[uid].slot_ap_fat(
                    SSID_HOOK,
                    (b.actors[uid].hook_ap as i16).clamp(1, 9),
                    (b.actors[uid].hook_fat as i16).max(0),
                );
                let (hk_rmin, hk_rmax) = b.actors[uid].slot_range(SSID_HOOK, 2, 2);
                let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                if d >= hk_rmin && d <= hk_rmax
                    && (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1
                {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.is_ranged = false;
                    p.is_hook = true;
                    p.ap_cost = hk_ap;
                    p.fat_cost = hk_fat;
                    p.fat_is_final = true;
                    p.min_r = hk_rmin;
                    p.max_r = hk_rmax;
                    if execute_attack(b, uid, ti, &p) { return 1; }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        AOE_SWING_KIND | AOE_SPLIT_KIND | AOE_REAP_THRESH_KIND => {
            let a = b.actors[uid];
            let aim = cand.dest_tile;
            let aoe_ssid = if cand.kind == AOE_SPLIT_KIND { SSID_AOE_SPLIT } else { SSID_AOE_SWEEP };
            let (aoe_ap, fc) = a.slot_ap_fat(aoe_ssid, 6, 28);
            if a.disarm_turns == 0 && a.ap >= aoe_ap && (!a.uses_fatigue() || a.fat + fc <= a.fat_max) {
                let mut hit_tiles = [-1i16; 6];
                let n_ht = match cand.kind {
                    AOE_SWING_KIND if (a.skills & SK_AOE_SWEEP) != 0 => {
                        let (arc, n) = aoe_swing_tiles(&b.map, a.tile, aim);
                        hit_tiles[..n].copy_from_slice(&arc[..n]);
                        n
                    }
                    AOE_SPLIT_KIND if (a.skills & SK_AOE_SPLIT) != 0 => {
                        let (ln, n) = aoe_split_tiles(&b.map, a.tile, aim);
                        hit_tiles[..n].copy_from_slice(&ln[..n]);
                        n
                    }
                    AOE_REAP_THRESH_KIND if (a.skills & SK_AOE_THRESH_REAP) != 0 => {
                        let is_rp = (a.flags2 & FL2_AOE_IS_REAP) != 0;
                        let (rt, n) = aoe_reap_or_thresh_tiles(&b.map, a.tile, aim, is_rp);
                        hit_tiles[..n].copy_from_slice(&rt[..n]);
                        n
                    }
                    _ => 0,
                };
                let (nf_hit, nal_hit, _, _) = eval_aoe_tiles(b, side, &hit_tiles[..n_ht]);
                if nal_hit == 0 && nf_hit >= 1 {
                    let mut tgts = [0usize; 6];
                    let mut nt = 0usize;
                    for &t in &hit_tiles[..n_ht] {
                        if t >= 0 && b.occ_actor[t as usize] >= 0 {
                            let u = b.occ_actor[t as usize] as usize;
                            if b.actors[u].alive() && !b.actors[u].non_combatant() && b.actors[u].side != side {
                                tgts[nt] = u;
                                nt += 1;
                            }
                        }
                    }
                    if nt >= 1 {
                        let mut p = AttackProfile::primary_of(&a);
                        p.is_ranged = false;
                        p.is_aoe = true;
                        p.ap_cost = aoe_ap;
                        p.fat_cost = fc;
                        p.fat_is_final = true;
                        p.min_r = 1;
                        p.max_r = 2;
                        p.hit_bonus -= 15;
                        if let Some((_, dm)) = a.find_skill_slot_with_meta(aoe_ssid) {
                            p.dmg_meta = dm;
                            p.no_hitchance = (dm & SDMG_NO_HITCHANCE) != 0;
                        }
                        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
                        execute_attack(b, uid, tgts[0], &p);
                        for &extra_u in &tgts[1..nt] {
                            if b.actors[uid].alive() && b.actors[extra_u].alive() {
                                let mut p_free = p;
                                p_free.ap_cost = 0;
                                p_free.fat_cost = 0;
                                p_free.later_hit = true;
                                execute_attack(b, uid, extra_u, &p_free);
                            }
                        }
                        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
                        if b.death_burst_defer_depth == 0 {
                            flush_pending_death_bursts(b);
                        }
                        return 1;
                    }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        FIRE_HANDGONNE_KIND => {
            let a = b.actors[uid];
            let aim = cand.dest_tile;
            let (hg_ap, fc) = a.slot_ap_fat(SSID_FIRE_HANDGONNE, 3, 4);
            if (a.skills & SK_FIRE_HANDGONNE) != 0 && (a.flags & FL_IS_LOADED) != 0
                && zoc_count_at(b, a.tile, side) == 0 && a.ap >= hg_ap
                && (!a.uses_fatigue() || a.fat + fc <= a.fat_max)
            {
                let (cone, nc) = handgonne_cone_tiles(&b.map, a.tile, aim, (a.effects & EFF_TAKE_AIM) != 0);
                let (nf_hit, nal_hit, _, _) = eval_aoe_tiles(b, side, &cone[..nc]);
                if nal_hit == 0 && nf_hit >= 1 {
                    let mut tgts = [0usize; 9];
                    let mut nt = 0usize;
                    for &t in &cone[..nc] {
                        if t >= 0 && b.occ_actor[t as usize] >= 0 {
                            let u = b.occ_actor[t as usize] as usize;
                            if b.actors[u].alive() && !b.actors[u].non_combatant() && b.actors[u].side != side {
                                tgts[nt] = u;
                                nt += 1;
                            }
                        }
                    }
                    if nt >= 1 {
                        let mut p = AttackProfile::primary_of(&a);
                        p.is_ranged = true;
                        p.is_aoe = true;
                        p.is_handgonne = true;
                        p.ap_cost = hg_ap;
                        p.fat_cost = fc;
                        p.fat_is_final = true;
                        p.min_r = 2;
                        p.max_r = 3;
                        p.hit_bonus += 10;
                        p.dist_pen = -10;
                        if let Some((_, dm)) = a.find_skill_slot_with_meta(SSID_FIRE_HANDGONNE) {
                            p.dmg_meta = dm;
                            p.no_hitchance = (dm & SDMG_NO_HITCHANCE) != 0;
                        }
                        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
                        execute_attack(b, uid, tgts[0], &p);
                        b.actors[uid].flags &= !FL_IS_LOADED;
                        for &extra_u in &tgts[1..nt] {
                            if b.actors[uid].alive() && b.actors[extra_u].alive() {
                                let mut p_free = p;
                                p_free.ap_cost = 0;
                                p_free.fat_cost = 0;
                                p_free.later_hit = true;
                                execute_attack(b, uid, extra_u, &p_free);
                            }
                        }
                        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
                        if b.death_burst_defer_depth == 0 {
                            flush_pending_death_bursts(b);
                        }
                        return 1;
                    }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        PUNCTURE_KIND => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive() && b.actors[uid].disarm_turns == 0
                && (b.actors[uid].skills & SK_PUNCTURE) != 0
                && b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile) == 1
                && (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1
            {
                let p = puncture_profile(&b.actors[uid]);
                if execute_attack(b, uid, ti, &p) {
                    return 1;
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        RIPOSTE_KIND => {
            let (rip_ap, fc) = b.actors[uid].slot_ap_fat(SSID_RIPOSTE, 4, 25);
            if (b.actors[uid].skills & SK_RIPOSTE) != 0 && (b.actors[uid].effects & EFF_RIPOSTE) == 0
                && b.actors[uid].disarm_turns == 0 && b.actors[uid].ap >= rip_ap
                && (!b.actors[uid].uses_fatigue() || b.actors[uid].fat + fc <= b.actors[uid].fat_max)
            {
                b.actors[uid].ap -= rip_ap;
                if b.actors[uid].uses_fatigue() {
                    b.actors[uid].fat = (b.actors[uid].fat + fc).min(b.actors[uid].fat_max);
                }
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_RIPOSTE;
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        HOLD_PASS_KIND => {
            // Gen 86 P0 #2 / Gen 87 Riposte Hold: Clean in-place Hold/Pass ending turn without advancing or feeding Riposte.
            b.actors[uid].ap = 0;
            b.actors[uid].is_turn_done = 1;
            on_actor_turn_end(b, uid);
            0
        }
        JUGGERNAUT_CHARGE_KIND => {
            if execute_juggernaut_charge(b, uid, cand.dest_tile, cand.target_uid) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        QH_SWAP_KIND => {
            if execute_qh_swap(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        RELOAD_KIND => {
            let a = b.actors[uid];
            if (a.skills & SK_RELOAD) != 0
                && (a.flags & FL_IS_LOADED) == 0
                && !is_ranged_ammo_depleted(&a)
                && zoc_count_at(b, a.tile, side) == 0
            {
                let is_fa_rl = (a.flags2 & FL2_HAS_FIREARM) != 0;
                let (rl_ap, rl_fat) = if is_fa_rl {
                    a.slot_ap_fat(SSID_RELOAD_HANDGONNE, 6, 15)
                } else {
                    a.slot_ap_fat(SSID_RELOAD, 4, 15)
                };
                if a.ap >= rl_ap && (!a.uses_fatigue() || a.fat + rl_fat <= a.fat_max) {
                    b.actors[uid].ap -= rl_ap;
                    if b.actors[uid].uses_fatigue() {
                        b.actors[uid].fat = (b.actors[uid].fat + rl_fat).min(b.actors[uid].fat_max);
                    }
                    b.actors[uid].flags |= FL_IS_LOADED;
                    if b.actors[uid].ammo > 0 {
                        b.actors[uid].ammo -= 1;
                    }
                    b.actors[uid].used_skill = 1;
                    return 1;
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        PASSING_STEP_KIND => {
            // Gen 88 (#38 & #39): standing-tile cost (dl=0) & strict frontline dispatch order: gain_ground -> passing_step -> move_under_cover
            let a = b.actors[uid];
            let dest = cand.dest_tile;
            let ok_gg = (a.tac_abil_mask & TAC_RF_GAIN_GROUND) != 0
                && !a.is_live_slot_root_unusable(SSID_GAIN_GROUND)
                && a.has_gain_ground_tile(dest);
            let ok_ps = (a.skills & SK_PASSING_STEP) != 0
                && a.passing_step_ready != 0
                && !a.has_shield()
                && !a.is_live_slot_root_unusable(SSID_PASSING_STEP)
                && dest >= 0
                && (dest as usize) < b.map.n_tiles
                && has_adjacent_hostile_within_lvl1(b, dest, side);
            let ok_mc = (a.move_under_cover_ready != 0
                || ((a.tac_abil_mask & TAC_RF_MOVE_UNDER_COVER) != 0 && (a.effects & EFF_COVERED_BY_ALLY) != 0))
                && !a.is_live_slot_root_unusable(SSID_MOVE_UNDER_COVER);
            let mode: u8 = if ok_gg {
                1
            } else if ok_ps {
                2
            } else if ok_mc {
                3
            } else {
                0
            };
            if mode != 0
                && !a.is_rooted()
                && dest >= 0
                && (dest as usize) < b.map.n_tiles
                && b.occ_actor[dest as usize] < 0
                && b.map.static_blocked[dest as usize] == 0
                && b.map.tile_dist(a.tile, dest) == 1
                && (b.map.levels[dest as usize] - b.map.levels[a.tile as usize]).abs() <= 1
            {
                let (base_ap, base_fat) = a.step_ap_fat(b.map.bad_terrain[a.tile as usize], 0);
                let (ps_ap, ps_fat) = match mode {
                    1 => ((base_ap - 2).max(0), if a.uses_fatigue() { base_fat } else { 0 }),
                    2 => ((base_ap - 2).max(0), if a.uses_fatigue() { base_fat + 2 } else { 0 }),
                    _ => (base_ap, if a.uses_fatigue() { base_fat } else { 0 }),
                };
                if a.ap >= ps_ap && (!a.uses_fatigue() || a.fat + ps_fat <= a.fat_max) {
                    if mode == 2 {
                        b.actors[uid].passing_step_ready = 0;
                    }
                    if move_actor_opts(b, uid, dest, ps_ap, ps_fat, 1, true) {
                        on_actor_used_active_skill(b, uid, false);
                        if mode == 3 {
                            clear_cover_ally_link(b, uid);
                            b.actors[uid].move_under_cover_ready = 0;
                        }
                        return 1;
                    }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        HOLD_STEADY_KIND => {
            if execute_hold_steady_rs(b, uid) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        BREAK_FREE_KIND => {
            if execute_break_free_rs(b, uid) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        HOOK_SHIELD_KIND => {
            if execute_hook_shield_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        LINE_BREAKER_KIND => {
            if execute_line_breaker_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        SM_TACKLE_KIND => {
            if execute_sm_tackle_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        SM_STANCE_KIND => {
            if execute_sm_stance_rs(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        OFFICER_CMD_KIND => {
            if execute_officer_cmd_rs(b, uid, cand.target_uid as usize, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        COMPANY_ORDER_KIND => {
            if execute_company_order_rs(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        TACTICAL_BUFF_KIND => {
            if execute_tactical_buff_rs(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        ALLY_RESCUE_KIND => {
            if execute_ally_rescue_rs(b, uid, cand.target_uid as usize, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        THROW_BOMB_KIND => {
            if execute_throw_bomb_rs(b, uid, cand.dest_tile, cand.target_uid) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        UNLEASH_PET_KIND => {
            if execute_unleash_pet_rs(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_HEX_KIND => {
            if execute_mon_hex_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_CHARM_KIND => {
            if execute_mon_charm_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_FEAST_KIND => {
            if execute_mon_feast_rs(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_SWALLOW_KIND => {
            if execute_mon_swallow_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_SERPENT_HOOK_KIND => {
            if execute_mon_serpent_hook_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_TAIL_SLAM_KIND => {
            if execute_mon_tail_slam_sub_rs(b, uid, cand.dest_tile, cand.target_uid) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_GROW_SHIELD_KIND => {
            if execute_mon_grow_shield_rs(b, uid) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_CRUSADER_KIND => {
            if execute_crusader_skill_rs(b, uid, cand.target_uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        PALE_SOUL_STRIKE_KIND => {
            if execute_pale_soul_strike_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        PALE_SOUL_CHAIN_KIND => {
            if execute_pale_soul_chain_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        PALE_SOUL_BIND_KIND => {
            if execute_pale_soul_bind_rs(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        DEVASTATING_SWEEP_KIND => {
            let aim = if cand.dest_tile >= 0 {
                cand.dest_tile
            } else if cand.target_uid >= 0 && (cand.target_uid as usize) < b.n_actors {
                b.actors[cand.target_uid as usize].tile
            } else {
                -1
            };
            if execute_devastating_sweep_rs(b, uid, aim) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        BGP_FEINT_KIND => {
            if execute_bgp_feint_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        RF_NET_PULL_KIND => {
            if execute_rf_net_pull_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        _ => step_actor_regime(b, uid, fallback_regime),
    }
}

/// Play out a complete battle (or from mid-state) under `(p_regime, e_regime)` to `max_rounds`.
pub fn playout_battle(b: &mut FlatBattleState, p_regime: u8, e_regime: u8, max_rounds: u16, sync_seed: u64) -> (i8, f32, u16) {
    playout_battle_with_deadline(b, p_regime, e_regime, max_rounds, sync_seed, None, 0)
}

/// Same as `playout_battle`, with an optional emergency wall-clock safety deadline (checked once per round)
/// so OS/scheduler jitter on huge 28+ actor battles can NEVER breach the 300ms hard cap!
pub fn playout_battle_with_deadline(
    b: &mut FlatBattleState,
    p_regime: u8,
    e_regime: u8,
    max_rounds: u16,
    sync_seed: u64,
    t0_opt: Option<std::time::Instant>,
    max_wall_ms: u64,
) -> (i8, f32, u16) {
    let ebc_arc = if !b.is_mirror && e_regime == REGIME_ENEMY_BC {
        crate::enemy_bc::get_enemy_bc_model()
    } else {
        None
    };
    let eff_e_rg = if e_regime == REGIME_ENEMY_AGGRO_PURE || e_regime == REGIME_ENEMY_BC { REGIME_ENEMY_AGGRO } else { e_regime };
    while b.round < max_rounds {
        if let Some(t0) = t0_opt {
            if (t0.elapsed().as_millis() as u64) >= max_wall_ms {
                break;
            }
        }
        let (ended, winner) = is_battle_over(b);
        if ended {
            return (winner, eval_battle_utility(b, false), b.round);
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
                return (winner, eval_battle_utility(b, false), b.round);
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
            let is_enemy_side = b.actors[uid].side == 1;
            let rg = if !is_enemy_side { p_regime } else { eff_e_rg };
            let mut safety = 0;
            let mut did_wait = false;
            while b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 && b.actors[uid].can_continue_turn() && safety < 10 {
                safety += 1;
                let (e2, w2) = is_battle_over(b);
                if e2 {
                    return (w2, eval_battle_utility(b, false), b.round);
                }
                let step_res = if is_enemy_side {
                    if let Some(ref ebc) = ebc_arc {
                        crate::enemy_bc::step_enemy_bc_mixed(
                            b,
                            uid,
                            ebc,
                            crate::enemy_bc::get_ebc_temp(),
                            crate::enemy_bc::get_ebc_aggro_prob(),
                        )
                    } else {
                        step_actor_regime(b, uid, rg)
                    }
                } else {
                    step_actor_regime(b, uid, rg)
                };
                match step_res {
                    2 => {
                        wait_actor_turn(b, uid);
                        did_wait = true;
                        break;
                    }
                    0 => {
                        b.actors[uid].is_turn_done = 1;
                        break;
                    }
                    _ => {}
                }
            }
            if !did_wait && b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 {
                b.actors[uid].is_turn_done = 1;
            }
            if b.actors[uid].alive() && b.actors[uid].is_turn_done != 0 {
                on_actor_turn_end(b, uid);
            }
        }
    }
    let (ended, w) = is_battle_over(b);
    let timed_out = !ended && b.round >= max_rounds && max_rounds >= 32;
    (w, eval_battle_utility(b, timed_out), b.round)
}
