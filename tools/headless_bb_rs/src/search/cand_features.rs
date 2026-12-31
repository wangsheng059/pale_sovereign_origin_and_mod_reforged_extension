use super::board_features::{
    actor_tile_hazard_norm, actor_tile_hazard_on_layer, effective_max_cands, extract_public_graph, F_CAND, F_ENT, F_GLOBAL,
    MAX_NN_ACTORS, MAX_NN_CANDS, MAX_NN_CORPSES, MAX_NN_ENTITIES,
};
use crate::combat::*;
use crate::hex::{compute_reachable, compute_reachable_view, has_los, zoc_count_at, ReachGrid};
use crate::policy::*;
use crate::state::*;
use std::borrow::Cow;

/// Fast candidate-metadata-only extraction on an ALREADY publicly-masked `pub_s` (Gen 83 Stage 2):
/// Produces bit-for-bit identical `(cands, cand_feats)` to `extract_public_graph_with_cands` while skipping
/// the 128 KiB `64x64x8` `pair_feats` allocation, `N^2` `has_los` raycasts, `ent_feats`, `turn_rel_map`, and `key_tiles`!
pub fn extract_public_cands_meta_from_public(
    pub_s: &FlatBattleState,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    mode_macro: bool,
) -> (Vec<CandidateAction>, Vec<f32>, usize) {
    let mut eff_root = root_uid;
    if eff_root >= pub_s.n_actors || !pub_s.actors[eff_root].alive() || pub_s.actors[eff_root].tile < 0 {
        eff_root = 0;
        for i in 0..pub_s.n_actors {
            if pub_s.actors[i].alive() && !pub_s.actors[i].non_combatant() && pub_s.actors[i].side == 0 && pub_s.actors[i].tile >= 0 {
                eff_root = i;
                break;
            }
        }
    }
    let r_tile = if eff_root < pub_s.n_actors && pub_s.actors[eff_root].tile >= 0 {
        pub_s.actors[eff_root].tile
    } else {
        0
    };
    let rx = pub_s.map.pos_x[r_tile as usize] as f32;
    let ry = pub_s.map.pos_y[r_tile as usize] as f32;
    let rl = pub_s.map.levels[r_tile as usize] as f32;

    let mut has_root = false;
    let mut ally_pool: Vec<(usize, u8, i32)> = Vec::with_capacity(pub_s.n_actors);
    let mut foe_pool: Vec<(usize, u8, i32)> = Vec::with_capacity(pub_s.n_actors);
    for i in 0..pub_s.n_actors {
        let a = &pub_s.actors[i];
        if !a.alive() || a.non_combatant() || a.tile < 0 {
            continue;
        }
        let d = pub_s.map.tile_dist(r_tile, a.tile);
        if i == eff_root {
            has_root = true;
        } else if a.side == 0 {
            let prio = if a.is_chief() { 0u8 } else if (a.flags & FL_SUMMON) == 0 { 1u8 } else { 2u8 };
            ally_pool.push((i, prio, d));
        } else {
            let prio = if (a.flags & FL_HVT_CASTER) != 0 || (a.effects & EFF_CHAMPION) != 0 {
                0u8
            } else if (a.flags & FL_HVT_ELITE) != 0 || a.is_ranged() {
                1u8
            } else {
                2u8
            };
            foe_pool.push((i, prio, d));
        }
    }
    let pos_key_g = |u: usize| -> (i16, i16) {
        let t = pub_s.actors[u].tile as usize;
        (pub_s.map.pos_x[t], pub_s.map.pos_y[t])
    };
    ally_pool.sort_by(|x, y| x.1.cmp(&y.1).then(x.2.cmp(&y.2)).then_with(|| pos_key_g(x.0).cmp(&pos_key_g(y.0))).then(x.0.cmp(&y.0)));
    foe_pool.sort_by(|x, y| x.1.cmp(&y.1).then(x.2.cmp(&y.2)).then_with(|| pos_key_g(x.0).cmp(&pos_key_g(y.0))).then(x.0.cmp(&y.0)));

    let rem_slots = MAX_NN_ACTORS.saturating_sub(if has_root { 1 } else { 0 });
    let mut take_foe = foe_pool.len().min(24usize);
    let mut take_ally = ally_pool.len().min(rem_slots.saturating_sub(take_foe));
    let leftover = rem_slots.saturating_sub(take_foe + take_ally);
    if leftover > 0 {
        if foe_pool.len() > take_foe {
            take_foe += (foe_pool.len() - take_foe).min(leftover);
        }
        let leftover2 = rem_slots.saturating_sub(take_foe + take_ally);
        if leftover2 > 0 && ally_pool.len() > take_ally {
            take_ally += (ally_pool.len() - take_ally).min(leftover2);
        }
    }

    let mut uid_to_slot = [-1i16; MAX_ACTORS];
    let mut slot_cnt = 0usize;
    if has_root {
        if eff_root < MAX_ACTORS {
            uid_to_slot[eff_root] = 0;
        }
        slot_cnt = 1;
    }
    for &(uid, _, _) in ally_pool.iter().take(take_ally) {
        if uid < MAX_ACTORS {
            uid_to_slot[uid] = slot_cnt as i16;
        }
        slot_cnt += 1;
    }
    for &(uid, _, _) in foe_pool.iter().take(take_foe) {
        if uid < MAX_ACTORS {
            uid_to_slot[uid] = slot_cnt as i16;
        }
        slot_cnt += 1;
    }

    let mut vis_corpses: Vec<(i16, i32)> = Vec::new();
    for t in 0..pub_s.map.n_tiles {
        if pub_s.corpse_tile[t] != 0 {
            let mut adj_any = if pub_s.occ_actor[t] >= 0 { 1i32 } else { 0i32 };
            for dir in 0..6 {
                let nb = pub_s.map.neighbors[t][dir];
                if nb >= 0 && pub_s.occ_actor[nb as usize] >= 0 {
                    adj_any += 1;
                }
            }
            let val = adj_any * 120 + (pub_s.corpse_max_hp[t] as i32) + (pub_s.corpse_armor[t] as i32) / 2;
            vis_corpses.push((t as i16, val));
        }
    }
    vis_corpses.sort_by(|x, y| y.1.cmp(&x.1).then(x.0.cmp(&y.0)));
    let mut corpse_slots: Vec<(i16, i16)> = Vec::with_capacity(MAX_NN_CORPSES);
    let mut tok_len = slot_cnt;
    for &(ct, _) in vis_corpses.iter().take(MAX_NN_CORPSES) {
        if tok_len >= MAX_NN_ENTITIES {
            break;
        }
        corpse_slots.push((ct, tok_len as i16));
        tok_len += 1;
    }

    let eff_k = effective_max_cands(pub_s);
    let cands: Vec<CandidateAction> = if let Some(co) = cands_override {
        co.iter().copied().take(MAX_NN_CANDS).collect()
    } else if mode_macro {
        (0..4u8)
            .map(|rg| CandidateAction { kind: 20 + rg, slot_idx: -1, dest_tile: r_tile, target_uid: -1, prio_q: 100 - rg as i16 })
            .collect()
    } else {
        generate_candidates_rs(pub_s, eff_root, eff_k)
    };

    let n_valid = cands.len().min(MAX_NN_CANDS);
    let mut cand_feats = vec![0.0f32; MAX_NN_CANDS * F_CAND];
    fill_cand_feats_rs(
        pub_s,
        eff_root,
        &cands[..n_valid],
        &uid_to_slot,
        &corpse_slots,
        rx,
        ry,
        rl,
        &mut cand_feats,
    );
    (cands, cand_feats, n_valid)
}

/// Gen 88 (A6): Resolve the candidate's true `AttackProfile` for `[18..=19]` hit-chance / damage features.
/// Returns `None` for non-damage debuffs, buffs, and utility skills so they never inherit the primary weapon profile.
fn candidate_attack_profile_for_feats(a: &FlatActor, c: &CandidateAction) -> Option<AttackProfile> {
    match c.kind {
        FRONTIER_KIND => frontier_skills::feature_profile(a,c),
        RIDER_FIRST..=RIDER_LAST => rider_actions::feature_profile(a,c),
        FISTS_KIND => Some(AttackProfile::fists_of(a)),
        FLYER_ATTACK_KIND => innate::profile(a,c),
        ATTACK_PRIMARY_KIND | STEP_AND_ATTACK_KIND => Some(AttackProfile::primary_slot_of(a, c.slot_idx)),
        10 => AttackProfile::secondary_slot_of(a, c.dest_tile),
        11 => {
            let mut p = AttackProfile::primary_of(a);
            p.is_decap = true;
            Some(p)
        }
        13 => AttackProfile::aimed_slot(a,usize::try_from(c.slot_idx).ok()),
        17 => {
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = true;
            p.is_knee_arrow = true;
            p.hit_bonus = -10;
            p.dist_pen = -4;
            p.dmg_mult = 1.0;
            Some(p)
        }
        42 => Some(puncture_profile(a)),
        VAMPIRE_BITE_KIND => Some(AttackProfile::vampire_bite_of(a)),
        7 => {
            let mut p = AttackProfile::primary_of(a);
            p.is_disarm = true;
            p.hit_bonus = if (a.perks & PERK_MAST_CLEAVER) != 0 { -10 } else { -20 };
            Some(p)
        }
        8 => {
            let n_sl = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
            let is_stomp = if c.slot_idx >= 0 && (c.slot_idx as usize) < n_sl {
                a.skill_slots[c.slot_idx as usize].ssid == SSID_PALE_HEAVY_STOMP
            } else {
                !a.has_skill_slot(SSID_STUN) && a.has_skill_slot(SSID_PALE_HEAVY_STOMP)
            };
            if is_stomp {
                return Some(AttackProfile::pale_heavy_stomp_of(a, c.slot_idx));
            }
            let mut p = AttackProfile::primary_of(a);
            p.is_stun = true;
            p.dmg_mult = 0.50;
            if c.slot_idx >= 0 && (c.slot_idx as usize) < n_sl {
                let si = c.slot_idx as usize;
                let (ap, fat) = a.slot_ap_fat_by_idx(si);
                p.ap_cost = ap;
                p.fat_cost = fat;
                p.fat_is_final = true;
            }
            Some(p)
        }
        9 => {
            let mut p = AttackProfile::primary_of(a);
            let n_sl = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
            if c.slot_idx >= 0 && (c.slot_idx as usize) < n_sl {
                let si = c.slot_idx as usize;
                match a.skill_slots[si].ssid {
                    SSID_PUMMEL => p.is_pummel = true,
                    SSID_REPEL => p.is_repel = true,
                    _ => p.is_knockback = true,
                }
                let (ap, fat) = a.slot_ap_fat_by_idx(si);
                p.ap_cost = ap;
                p.fat_cost = fat;
                p.fat_is_final = true;
            } else if (a.skills & SK_PUMMEL) != 0 {
                p.is_pummel = true;
            } else if (a.skills & SK_REPEL) != 0 {
                p.is_repel = true;
            } else {
                p.is_knockback = true;
            }
            Some(p)
        }
        32 => {
            let mut p = AttackProfile::primary_of(a);
            p.is_shield_bash = true;
            p.hit_bonus = 25;
            Some(p)
        }
        37 => {
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = false;
            p.is_hook = true;
            Some(p)
        }
        AOE_SWING_KIND | AOE_SPLIT_KIND | AOE_REAP_THRESH_KIND | AOE_THRESH_KIND => {
            let aoe_ssid = match c.kind {
                AOE_SPLIT_KIND => SSID_AOE_SPLIT,
                AOE_REAP_THRESH_KIND => SSID_AOE_REAP,
                AOE_THRESH_KIND => SSID_AOE_THRESH,
                _ => SSID_AOE_SWEEP,
            };
            let (aoe_ap, fc) = if c.slot_idx >= 0 && (c.slot_idx as usize) < (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
                a.slot_ap_fat_by_idx(c.slot_idx as usize)
            } else {
                a.slot_ap_fat(aoe_ssid, 6, 28)
            };
            let mut p = AttackProfile::primary_of(a);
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
            Some(p)
        }
        FIRE_HANDGONNE_KIND => {
            let (hg_ap, fc) = a.slot_ap_fat(SSID_FIRE_HANDGONNE, 3, 4);
            let mut p = AttackProfile::primary_of(a);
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
            Some(p)
        }
        JUGGERNAUT_CHARGE_KIND => {
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = false;
            p.min_r = 1;
            p.max_r = 1;
            p.dmg_mult *= 1.5;
            Some(p)
        }
        NETHER_STEP_KIND => {
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = false;
            p.min_r = 1;
            p.max_r = 1;
            p.nether_step = true;
            Some(p)
        }
        GHOST_TOUCH_KIND => {
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = false;
            p.min_r = 1;
            p.max_r = 1;
            p.ghost_touch = true;
            p.dir_mult = 1.0;
            p.arm_mult = 0.0;
            Some(p)
        }
        PALE_CORPSE_SHOT_KIND => Some(AttackProfile::corpse_shot(a)),
        PALE_SOUL_STRIKE_KIND => {
            let (ss_ap, ss_fat) = a.slot_ap_fat(SSID_PALE_SOUL_STRIKE, 6, 16);
            let (ss_rmin, ss_rmax) = a.slot_range(SSID_PALE_SOUL_STRIKE, 1, 2);
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = false;
            p.is_soul_strike = true;
            p.ap_cost = ss_ap;
            p.fat_cost = ss_fat;
            p.fat_is_final = true;
            p.min_r = ss_rmin;
            p.max_r = ss_rmax;
            Some(p)
        }
        DEVASTATING_SWEEP_KIND => {
            let (sw_ap, sw_fat) = a.slot_ap_fat(SSID_DEVASTATING_SWEEP, 6, 35);
            let mut p = AttackProfile::primary_of(a);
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
            Some(p)
        }
        PALE_ARROW_RAIN_KIND => {
            let (ar_ap, fc) = a.slot_ap_fat(SSID_PALE_ARROW_RAIN, 5, 25);
            let (ar_rmin, ar_rmax) = a.slot_range(SSID_PALE_ARROW_RAIN, 2, 7);
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = true;
            p.is_aoe = true;
            p.ap_cost = ar_ap;
            p.fat_cost = fc;
            p.fat_is_final = true;
            p.min_r = ar_rmin;
            p.max_r = ar_rmax;
            p.dmg_mult *= 0.65;
            Some(p)
        }
        MON_CRUSADER_KIND if c.dest_tile == CRUS_SUB_HOLY_SMITE => {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_HOLY_SMITE, 4, 18);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_HOLY_SMITE, 1, 1);
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = false;
            p.ap_cost = ap_c;
            p.fat_cost = fat_c;
            p.fat_is_final = true;
            p.min_r = rmin;
            p.max_r = rmax.max(1);
            p.dmg_mult = 1.0;
            p.bypasses_ghost_ward = true;
            Some(p)
        }
        _ => None,
    }
}

#[inline]
fn is_relocating_cand_kind(kind: u8) -> bool {
    matches!(
        kind,
        14 | 15
            | 16
            | 19
            | JUGGERNAUT_CHARGE_KIND | FOOT_CHARGE_KIND
            | 46
            | 47
            | 48
            | NETHER_STEP_KIND
            | STEP_AND_ATTACK_KIND
            | 55
            | MOVE_OCCUPY_CORPSE_KIND
            | PASSING_STEP_KIND
            | PASS_UNDER_KIND
            | LINE_BREAKER_KIND
            | SM_TACKLE_KIND
            | UC_BLOOD_FLIGHT_KIND
    )
}

#[inline]
fn actor_has_corpse_raiser_skill(o: &FlatActor) -> bool {
    (o.skills & (SK_RAISE_UNDEAD | SK_POSSESS)) != 0
        || (o.tac_abil_mask & TAC_ANCESTRAL_SUMMONS) != 0
        || o.has_skill_slot(SSID_UC_RAISE_DEAD)
        || o.has_skill_slot(SSID_UC_INFECT_CORPSE)
        || o.has_skill_slot(SSID_CORPSE_EXPLOSION)
        || o.has_skill_slot(SSID_PALE_CORPSE_SHOT)
}

#[inline]
fn cand_skill_fat_cost_est(root_a: &FlatActor, c: CandidateAction, tame: Option<TameOffer>) -> i16 {
    if c.kind == TAME_KIND { return tame.map_or(0, |q| q.fat); }
    if c.kind==FRONTIER_KIND && frontier_skills::feature_id(root_a,&c)==Some(FrontSkill::EagleDive) {
        return AttackProfile::primary_of(root_a).fat_cost.max(0);
    }
    if c.kind == 1 || c.kind == HOLD_PASS_KIND || c.kind == 0 {
        return 0;
    }
    if c.slot_idx >= 0 {
        let (_, sf) = root_a.slot_ap_fat_by_idx(c.slot_idx as usize);
        return sf.max(0);
    }
    if c.slot_idx == SLOT_IDX_BAG {
        return match c.kind {
            6 => root_a.bag_net_ap_fat().2,
            7 => root_a.bag_disarm_ap_fat().2,
            THROW_BOMB_KIND => {
                let (bit, ssid) = match c.target_uid {
                    0 => (BOMB_FIRE, SSID_BOMB_FIRE),
                    1 => (BOMB_DAZE, SSID_BOMB_DAZE),
                    2 => (BOMB_SMOKE, SSID_BOMB_SMOKE),
                    3 => (BOMB_ACID, SSID_BOMB_ACID),
                    4 => (BOMB_HOLY, SSID_BOMB_HOLY),
                    _ => (BOMB_GRAVE_CHILL, SSID_BOMB_GRAVE_CHILL),
                };
                root_a.bag_bomb_ap_fat(c.target_uid, bit, ssid).2
            }
            _ => 15,
        };
    }
    if let Some(p) = candidate_attack_profile_for_feats(root_a, &c) {
        return if p.fat_is_final {
            p.fat_cost.max(0)
        } else {
            root_a.active_skill_fat_cost(p.fat_cost).max(0)
        };
    }
    match c.kind {
        3 => root_a.slot_ap_fat(SSID_INDOMITABLE, 5, 25).1,
        4 => root_a.slot_ap_fat(SSID_ADRENALINE, 1, 20).1,
        5 | 47 => root_a.slot_ap_fat(SSID_SHIELDWALL, 4, 20).1,
        14 => root_a.slot_ap_fat(SSID_ROTATION, 3, 25).1,
        19 => root_a.slot_ap_fat(SSID_FOOTWORK, 3, 20).1,
        35 => root_a.slot_ap_fat(SSID_SPEARWALL, 4, 30).1,
        RIPOSTE_KIND => root_a.slot_ap_fat(SSID_RIPOSTE, 4, 25).1,
        RELOAD_KIND if root_a.flags2 & FL2_HAS_FIREARM == 0 => root_a.bolt_reload_cost().1,
        RELOAD_KIND => root_a.slot_ap_fat(SSID_RELOAD, 4, 20).1,
        MON_CRUSADER_KIND => match c.dest_tile {
            CRUS_SUB_SANCTIFY => root_a.slot_ap_fat(SSID_CRUS_SANCTIFY, 5, 22).1,
            CRUS_SUB_HOLY_SMITE => root_a.slot_ap_fat(SSID_CRUS_HOLY_SMITE, 4, 18).1,
            CRUS_SUB_INDICTMENT => {
                let def_fat = if root_a.is_crusader_indict_xbow() { 20 } else { 8 };
                root_a.slot_ap_fat(SSID_CRUS_INDICTMENT, 0, def_fat).1
            }
            CRUS_SUB_REDEMPTION => root_a.slot_ap_fat(SSID_CRUS_REDEMPTION, 5, 25).1,
            CRUS_SUB_BLESSING => root_a.slot_ap_fat(SSID_CRUS_BLESSING, 4, 18).1,
            CRUS_SUB_INSPIRATION => root_a.slot_ap_fat(SSID_CRUS_INSPIRATION, 4, 20).1,
            CRUS_SUB_MERCY => root_a.slot_ap_fat(SSID_CRUS_MERCY, 4, 18).1,
            CRUS_SUB_CLEANSE => root_a.slot_ap_fat(SSID_CRUS_CLEANSE, 4, 14).1,
            CRUS_SUB_FLAGELLATE => root_a.slot_ap_fat(SSID_CRUS_FLAGELLATE, 2, 0).1,
            CRUS_SUB_ANCESTRAL_SUMMONS => root_a.slot_ap_fat(SSID_ANCESTRAL_SUMMONS, 5, 10).1,
            _ => 0,
        },
        _ => 0,
    }
}

const SPEARWALL_KIND: u8 = 35;

/// True when moving onto `post_tile` occupies an active allied Spearwall kill-zone hex ahead of an approaching melee foe.
#[inline]
fn lands_on_ally_spearwall_killzone(
    map: &FlatMap,
    actors: &[FlatActor],
    vis_allies: &[usize],
    vis_foes: &[usize],
    post_tile: i16,
) -> bool {
    if post_tile < 0 || (post_tile as usize) >= map.n_tiles {
        return false;
    }
    let post_lvl = map.levels[post_tile as usize];
    vis_allies.iter().any(|&au| {
        let ally = &actors[au];
        if (ally.effects & EFF_SPEARWALL) == 0
            || map.tile_dist(post_tile, ally.tile) != 1
            || (post_lvl - map.levels[ally.tile as usize]).abs() > 1
        {
            return false;
        }
        vis_foes.iter().any(|&fi| {
            let foe = &actors[fi];
            if foe.morale == MORALE_FLEEING || foe.is_ranged() {
                return false;
            }
            let d_af = map.tile_dist(ally.tile, foe.tile);
            (2..=4).contains(&d_af) && map.tile_dist(post_tile, foe.tile) < d_af
        })
    })
}

/// True when Spearwall has at least one unengaged, unscreened non-ranged foe in `2..=4` hexes with an open facing hex.
#[inline]
fn spearwall_cand_has_target<F1, F2>(
    map: &FlatMap,
    actors: &[FlatActor],
    vis_allies: &[usize],
    vis_foes: &[usize],
    root_tile: i16,
    occ_at: F1,
    zoc_at: F2,
) -> bool
where
    F1: Fn(usize) -> i16,
    F2: Fn(i16, u8) -> i32,
{
    if root_tile < 0 || (root_tile as usize) >= map.n_tiles {
        return false;
    }
    let rtu = root_tile as usize;
    let r_lvl = map.levels[rtu];
    vis_foes.iter().any(|&fi| {
        let foe = &actors[fi];
        if foe.morale == MORALE_FLEEING || foe.is_ranged() || zoc_at(foe.tile, foe.side) != 0 {
            return false;
        }
        let df = map.tile_dist(root_tile, foe.tile);
        if !(2..=4).contains(&df) {
            return false;
        }
        let screened = vis_allies.iter().any(|&au| {
            let al = &actors[au];
            !al.is_ranged()
                && map.tile_dist(root_tile, al.tile) <= 4
                && map.tile_dist(al.tile, foe.tile) < df
        });
        if screened {
            return false;
        }
        let f_lvl = map.levels[foe.tile as usize];
        (0..6).any(|dir| {
            let nb = map.neighbors[rtu][dir];
            if nb < 0 || (nb as usize) >= map.n_tiles {
                return false;
            }
            let nbu = nb as usize;
            if occ_at(nbu) >= 0 || map.static_blocked[nbu] != 0 || (map.levels[nbu] - r_lvl).abs() > 1 {
                return false;
            }
            let dn = map.tile_dist(nb, foe.tile);
            dn < df && (dn > 1 || (map.levels[nbu] - f_lvl).abs() <= 1)
        })
    })
}

/// True when `Wait` (`kind == 1`) yields turn priority early so a nearby unacted Spearwall ally can set up first.
#[inline]
fn is_pre_spearwall_yield_wait<F>(
    map: &FlatMap,
    actors: &[FlatActor],
    round: u16,
    root_a: &FlatActor,
    vis_allies: &[usize],
    vis_foes: &[usize],
    zoc_at: F,
) -> bool
where
    F: Fn(i16, u8) -> i32,
{
    if round > 3
        || root_a.tile < 0
        || (root_a.skills & SK_SPEARWALL) != 0
        || zoc_at(root_a.tile, root_a.side) != 0
    {
        return false;
    }
    vis_allies.iter().any(|&au| {
        let ally = &actors[au];
        ally.is_turn_done == 0
            && !ally.is_stunned()
            && (ally.skills & SK_SPEARWALL) != 0
            && (ally.effects & EFF_SPEARWALL) == 0
            && ally.ap >= 4
            && (!ally.uses_fatigue() || (ally.fat_max - ally.fat) >= 35)
            && map.tile_dist(root_a.tile, ally.tile) <= 2
            && zoc_at(ally.tile, ally.side) == 0
            && vis_foes.iter().any(|&fi| {
                let foe = &actors[fi];
                foe.morale != MORALE_FLEEING
                    && !foe.is_ranged()
                    && zoc_at(foe.tile, foe.side) == 0
                    && (2..=4).contains(&map.tile_dist(ally.tile, foe.tile))
            })
    })
}

/// True when `post_tile` borders at least two blocked/OOB hexes OR has precomputed undirected
/// fortification breach/window/parapet cover (`fort_choke_cover >= 0.45`) while unengaged or shielded.
#[inline]
fn is_choke_cover_tile<F>(map: &FlatMap, root_a: &FlatActor, post_tile: i16, zoc_at: F) -> bool
where
    F: Fn(i16, u8) -> i32,
{
    if post_tile < 0 || (post_tile as usize) >= map.n_tiles {
        return false;
    }
    let ptu = post_tile as usize;
    if !(zoc_at(post_tile, root_a.side) == 0 || root_a.has_shield()) {
        return false;
    }
    if map.fort_choke_cover[ptu] >= 0.45 {
        return true;
    }
    let mut blk_nbs = 0i32;
    for dir in 0..6 {
        let nb = map.neighbors[ptu][dir];
        if nb < 0 || (nb as usize) >= map.n_tiles || map.static_blocked[nb as usize] != 0 {
            blk_nbs += 1;
        }
    }
    blk_nbs >= 2
}

/// Gen 91 Block 0: Symmetric `F_CAND[35]` incremental tactical signals (Banner +3 AP pocket net gain,
/// contested L1+ high-ground claim, and Shield 3-step uphill dislodgement/seize).
/// Strictly symmetric w.r.t. `root_a.side` & `root_a.faction` for `0.00e+00` perspective flip.
#[inline]
fn eval_v35_g91_symmetric_bonus(
    s: &FlatBattleState,
    eff_root: usize,
    root_a: &FlatActor,
    c: CandidateAction,
    reloc: bool,
    post_tile: i16,
    vis_foes: &[usize],
    is_banner_or_insp: bool,
    cur_ban_insp: i32,
    n_active_foes: usize,
) -> f32 {
    let mut bonus = 0.0f32;
    if is_banner_or_insp && post_tile >= 0 && (post_tile as usize) < s.map.n_tiles {
        if reloc && post_tile != root_a.tile {
            let post_ev = eval_banner_aura_tile_rs(s, eff_root, post_tile, vis_foes, n_active_foes, -1, 0);
            let delta = post_ev.inspired_allies - cur_ban_insp;
            bonus += ((delta as f32) * 0.18).clamp(-0.35, 0.55);
        } else if cur_ban_insp >= 3 && (c.kind == 1 || c.kind == HOLD_PASS_KIND || c.kind == ATTACK_PRIMARY_KIND) {
            bonus += 0.30;
        }
    }
    if reloc && post_tile != root_a.tile && !root_a.is_ranged() && root_a.tile >= 0 {
        let pre_lvl = s.map.levels[root_a.tile as usize];
        let post_lvl = s.map.levels[post_tile as usize];
        if post_lvl > pre_lvl {
            let contested_hg = vis_foes.iter().any(|&fi| {
                let fe = &s.actors[fi];
                fe.alive()
                    && fe.morale != MORALE_FLEEING
                    && fe.tile >= 0
                    && s.map.levels[fe.tile as usize] <= post_lvl
                    && (1..=4).contains(&s.map.tile_dist(post_tile, fe.tile))
            });
            if contested_hg {
                bonus += 0.35;
            }
        }
    }
    if (c.kind == 9 || c.kind == 32) && c.target_uid >= 0 && (c.target_uid as usize) < s.n_actors {
        let (can_dislodge, self_climb, ally_seizes) = eval_shield_uphill_dislodge_and_seize_rs(
            s,
            eff_root,
            root_a.tile,
            root_a.ap,
            0,
            c.target_uid as usize,
            n_active_foes,
            false,
        );
        if can_dislodge && (self_climb || ally_seizes) {
            bonus += 0.55;
        }
    }
    bonus
}

/// True when `fe` is an injured Unhold-regen foe within finish threshold of `root_a`'s damage roll.
#[inline]
fn is_injured_high_regen_target(root_a: &FlatActor, fe: &FlatActor) -> bool {
    (fe.effects & EFF_UNHOLD_RACIAL) != 0
        && fe.hp < fe.hp_max
        && (fe.hp as f32) <= 0.85 * ((root_a.dmg_min as i32 + root_a.dmg_max as i32) as f32)
}

/// Shared bit-for-bit identical 36-dim candidate feature encoder used by both full graph and fast meta extraction.
#[allow(clippy::too_many_arguments)]
pub(super) fn fill_cand_feats_rs(
    pub_s: &FlatBattleState,
    eff_root: usize,
    cands: &[CandidateAction],
    uid_to_slot: &[i16; MAX_ACTORS],
    corpse_slots: &[(i16, i16)],
    rx: f32,
    ry: f32,
    rl: f32,
    cand_feats: &mut [f32],
) {
    let root_a = &pub_s.actors[eff_root.min(pub_s.n_actors.saturating_sub(1))];
    let mut rg_opt: Option<ReachGrid> = None;
    let mut has_foe_raiser = false;
    let mut has_ally_raiser = false;
    let mut vis_allies = [0usize; MAX_ACTORS];
    let mut n_vis_allies = 0usize;
    let mut vis_foes = [0usize; MAX_ACTORS];
    let mut n_vis_foes = 0usize;
    for oi in 0..pub_s.n_actors.min(MAX_ACTORS) {
        let o = &pub_s.actors[oi];
        if !o.alive() || o.non_combatant() || o.tile < 0 {
            continue;
        }
        if o.side != root_a.side {
            vis_foes[n_vis_foes] = oi;
            n_vis_foes += 1;
            if actor_has_corpse_raiser_skill(o) {
                has_foe_raiser = true;
            }
        } else {
            if oi != eff_root {
                vis_allies[n_vis_allies] = oi;
                n_vis_allies += 1;
            }
            if actor_has_corpse_raiser_skill(o) {
                has_ally_raiser = true;
            }
        }
    }
    let sync_wait_ok = if cands.iter().any(|c| c.kind == 1) {
        can_zero_risk_surround_wait_rs(pub_s, eff_root, root_a.tile, root_a.ap, &vis_foes[..n_vis_foes])
    } else {
        false
    };
    let spearwall_ok = if cands.iter().any(|c| c.kind == SPEARWALL_KIND) {
        spearwall_cand_has_target(
            &pub_s.map,
            &pub_s.actors,
            &vis_allies[..n_vis_allies],
            &vis_foes[..n_vis_foes],
            root_a.tile,
            |tu| pub_s.occ_actor[tu],
            |t, s| zoc_count_at(pub_s, t, s),
        )
    } else {
        false
    };
    let pre_spearwall_wait_ok = if cands.iter().any(|c| c.kind == 1) {
        is_pre_spearwall_yield_wait(
            &pub_s.map,
            &pub_s.actors,
            pub_s.round,
            root_a,
            &vis_allies[..n_vis_allies],
            &vis_foes[..n_vis_foes],
            |t, s| zoc_count_at(pub_s, t, s),
        )
    } else {
        false
    };
    let cur_haz = actor_tile_hazard_norm(root_a, pub_s.map.n_tiles, &pub_s.fire_tile_turns, &pub_s.miasma, root_a.tile);
    let n_active_foes_v35 = vis_foes[..n_vis_foes]
        .iter()
        .filter(|&&fi| pub_s.actors[fi].morale != MORALE_FLEEING)
        .count();
    let is_banner_or_insp_v35 = (root_a.flags2 & FL2_HAS_BANNER) != 0
        || (root_a.skills & SK_RALLY) != 0
        || root_a.has_inspiring_presence_active();
    let cur_ban_insp_v35 = if is_banner_or_insp_v35 {
        eval_banner_aura_tile_rs(pub_s, eff_root, root_a.tile, &vis_foes[..n_vis_foes], n_active_foes_v35, -1, 0)
            .inspired_allies
    } else {
        0
    };

    for (ci, c) in cands.iter().enumerate() {
        let base = ci * F_CAND;
        let bucket = match c.kind {
            FRONTIER_KIND => frontier_skills::feature_bucket(root_a,c),
            RIDER_FIRST..=RIDER_LAST => RiderAction::from_kind(c.kind).unwrap().bucket(),
            FOOT_CHARGE_KIND | TAME_KIND => 6,
            FISTS_KIND | FLYER_ATTACK_KIND => 7,
            INCANTATION_KIND => if c.slot_idx>=0 && (c.slot_idx as usize)<root_a.n_skill_slots as usize && root_a.skill_slots[c.slot_idx as usize].ssid==SSID_GOBLIN_WHIP {5} else {6},
            WARCRY_KIND => 3,
            0 => 0,
            1 | HOLD_PASS_KIND => 1,
            2 | RELOAD_KIND => 2,
            3 | 4 | HOLD_STEADY_KIND | SM_STANCE_KIND | COMPANY_ORDER_KIND
            | UC_CONSUME_LIFE_KIND | UC_FUNERAL_SHROUDS_KIND => 3,
            TACTICAL_BUFF_KIND => if c.dest_tile == BUFF_SUB_TAUNT { 6 } else { 3 },
            5 | 14 | 15 | 16 | 18 | 19 | 35 | 43 | 46 | 47 | 48 | 55 | 56
            | PASSING_STEP_KIND | PASS_UNDER_KIND | BGP_FEINT_KIND | DYNAMIC_DUO_SHUFFLE_KIND | DYNAMIC_DUO_SELECT_KIND
            | UC_BLOOD_FLIGHT_KIND => 4,
            6 | 17 | 34 | 45 | BREAK_FREE_KIND | OFFICER_CMD_KIND | ALLY_RESCUE_KIND
            | THROW_BOMB_KIND | UNLEASH_PET_KIND | RF_NET_PULL_KIND | RALLY_KIND
            | UC_INFECT_CORPSE_KIND | UC_RAISE_DEAD_KIND | UC_SUMMON_MINION_KIND => 5,
            7 | 8 | 9 | 32 | 33 | HOOK_SHIELD_KIND | LINE_BREAKER_KIND | SM_TACKLE_KIND
            | GRANT_NIGHT_VISION_KIND | PALE_SOUL_CHAIN_KIND | RF_SANGUINE_CURSE_KIND | RF_WAIL_KIND | MON_SCHRAT_SMALL_ROOT_KIND
            | UC_NECROSAVANT_BITE_KIND | UC_WAVE_OF_TERROR_KIND => 6,
            10 | 11 | 12 | 13 | 24 | 25 | 26 | 38 | 39 | 40 | 41 | 42 | 44 | 53 | 54
            | PALE_CORPSE_SHOT_KIND | PALE_SOUL_STRIKE_KIND | PALE_SOUL_BIND_KIND | DEVASTATING_SWEEP_KIND | VAMPIRE_BITE_KIND
            | PALE_ARROW_RAIN_KIND | AOE_THRESH_KIND => 7,
            MON_CRUSADER_KIND => if c.dest_tile == CRUS_SUB_CLEANSE { 5 } else { 7 },
            20 => 8,
            21 => 9,
            22 => 10,
            23 => 11,
            _ => 6,
        };
        cand_feats[base + bucket] = 1.0;
        cand_feats[base + 12] = 1.0;

        let is_subtype_dest = (c.kind == 10 && c.dest_tile >= 0)
            || (c.kind == 45 && c.dest_tile < 0)
            || matches!(c.kind, 65 | 66 | 67 | 68 | 69 | 79);
        let is_subtype_target = matches!(c.kind, 24 | 70 | 77);

        let mut tgt_slot: i16 = -1;
        let mut is_corpse_tgt: f32 = 0.0;
        let mut geom_tile: i16 = if is_subtype_dest { -1 } else { c.dest_tile };
        let mut direct_atk_regen = false;
        if c.kind == MON_CRUSADER_KIND && c.dest_tile == CRUS_SUB_SANCTIFY {
            if let Some(ct) = crate::policy::crusader::decode_sanctify_corpse_target(c.target_uid) {
                if ct < pub_s.map.n_tiles {
                    geom_tile = ct as i16;
                    is_corpse_tgt = 1.0;
                }
            }
        }

        if !is_subtype_target && c.target_uid >= 0 && (c.target_uid as usize) < pub_s.n_actors && root_a.tile >= 0 {
            let tu = c.target_uid as usize;
            let ta = &pub_s.actors[tu];
            if ta.alive() && ta.tile >= 0 {
                let d = pub_s.map.tile_dist(root_a.tile, ta.tile);
                cand_feats[base + 13] = 1.0;
                cand_feats[base + 14] = ta.hp_pct().clamp(0.0, 2.0);
                cand_feats[base + 15] = ((ta.body_arm + ta.head_arm) as f32 / 500.0).clamp(0.0, 1.5);
                cand_feats[base + 16] = (enemy_threat_score(ta) / 100.0).clamp(0.0, 1.5);
                cand_feats[base + 17] = (d as f32 / 10.0).clamp(0.0, 1.5);
                if ta.side != root_a.side {
                    if let Some(atk_p) = candidate_attack_profile_for_feats(root_a, c) {
                        let hc = calc_hitchance(pub_s, eff_root, tu, &atk_p) as f32 * 0.01;
                        let (ehp, earm) = expected_damage_against(pub_s, eff_root, tu, &atk_p);
                        cand_feats[base + 18] = hc.clamp(0.0, 1.0);
                        cand_feats[base + 19] = ((ehp + earm * 0.3) / (ta.hp.max(1) as f32)).clamp(0.0, 2.0);
                        if !ta.non_combatant() && is_injured_high_regen_target(root_a, ta) {
                            direct_atk_regen = true;
                        }
                    } else if matches!(
                        c.kind,
                        6 | TAME_KIND | 33 | 34 | RF_NET_PULL_KIND | RF_SANGUINE_CURSE_KIND | RF_WAIL_KIND | MON_SCHRAT_SMALL_ROOT_KIND
                    ) || (c.kind == TACTICAL_BUFF_KIND && c.dest_tile == BUFF_SUB_TAUNT)
                    {
                        cand_feats[base + 18] = if c.kind == TAME_KIND {
                            pub_s.live_tame.and_then(|q| q.chance(pub_s, eff_root, tu)).unwrap_or(0) as f32 * 0.001
                        } else if c.kind == 6 && ta.is_airborne() {
                            (net_hitchance_vs_airborne(pub_s, eff_root, tu) as f32 * 0.01).clamp(0.0, 1.0)
                        } else {
                            1.0
                        };
                        cand_feats[base + 19] = 0.0;
                    }
                }
                if tu < MAX_ACTORS && uid_to_slot[tu] >= 0 {
                    tgt_slot = uid_to_slot[tu];
                }
                if geom_tile < 0 || geom_tile == root_a.tile {
                    geom_tile = ta.tile;
                }
            }
        } else if is_subtype_target
            && !is_subtype_dest
            && c.dest_tile >= 0
            && (c.dest_tile as usize) < pub_s.map.n_tiles
            && root_a.tile >= 0
        {
            let occ = pub_s.occ_actor[c.dest_tile as usize];
            if occ >= 0 && (occ as usize) < pub_s.n_actors {
                let ou = occ as usize;
                let ta = &pub_s.actors[ou];
                if ta.alive() && ta.side != root_a.side && ta.tile >= 0 {
                    let d = pub_s.map.tile_dist(root_a.tile, ta.tile);
                    cand_feats[base + 13] = 1.0;
                    cand_feats[base + 14] = ta.hp_pct().clamp(0.0, 2.0);
                    cand_feats[base + 15] = ((ta.body_arm + ta.head_arm) as f32 / 500.0).clamp(0.0, 1.5);
                    cand_feats[base + 16] = (enemy_threat_score(ta) / 100.0).clamp(0.0, 1.5);
                    cand_feats[base + 17] = (d as f32 / 10.0).clamp(0.0, 1.5);
                    cand_feats[base + 18] = 1.0;
                    if ou < MAX_ACTORS && uid_to_slot[ou] >= 0 {
                        tgt_slot = uid_to_slot[ou];
                    }
                }
            }
        }
        if !is_subtype_dest && c.dest_tile >= 0 && (c.dest_tile as usize) < pub_s.map.n_tiles {
            let dtu = c.dest_tile as usize;
            cand_feats[base + 20] = ((pub_s.map.levels[dtu] as f32 - rl) / 3.0).clamp(-1.5, 1.5);
            cand_feats[base + 21] = ((zoc_count_at(pub_s, c.dest_tile, root_a.side) as f32) / 4.0).clamp(0.0, 2.0);
            cand_feats[base + 22] = if pub_s.corpse_tile[dtu] != 0 {
                ((pub_s.corpse_max_hp[dtu] as f32) / 200.0).clamp(0.2, 2.0)
            } else {
                0.0
            };
            if tgt_slot < 0 && (c.kind == 25 || c.kind == 26 || c.kind == MOVE_OCCUPY_CORPSE_KIND || c.kind == PALE_SOUL_BIND_KIND) {
                for &(ct, sl) in corpse_slots {
                    if ct == c.dest_tile {
                        tgt_slot = sl;
                        is_corpse_tgt = 1.0;
                        break;
                    }
                }
            }
        }
        if geom_tile < 0 && root_a.tile >= 0 {
            geom_tile = root_a.tile;
        }
        cand_feats[base + 23] = if c.kind <= 56 {
            (c.kind as f32) / 56.0
        } else {
            (1.0 + ((c.kind - 56) as f32) / 64.0).clamp(0.0, 2.0)
        };
        cand_feats[base + 24] = if tgt_slot >= 0 { (tgt_slot as f32) / 64.0 } else { 0.0 };
        cand_feats[base + 25] = if tgt_slot >= 0 { 1.0 } else { 0.0 };
        if geom_tile >= 0 && (geom_tile as usize) < pub_s.map.n_tiles {
            let gtu = geom_tile as usize;
            let gx = pub_s.map.pos_x[gtu] as f32;
            let gy = pub_s.map.pos_y[gtu] as f32;
            cand_feats[base + 26] = ((gx - rx) / 15.0).clamp(-1.5, 1.5);
            cand_feats[base + 27] = ((gy - ry) / 15.0).clamp(-1.5, 1.5);
            let mut adj_allies = 0i32;
            let mut adj_foes = 0i32;
            let mut free_nbs = 0i32;
            if pub_s.occ_actor[gtu] >= 0 {
                let ou = pub_s.occ_actor[gtu] as usize;
                if pub_s.actors[ou].alive() && pub_s.actors[ou].side != root_a.side {
                    adj_foes += 1;
                }
            }
            for dir in 0..6 {
                let nb = pub_s.map.neighbors[gtu][dir];
                if nb < 0 {
                    continue;
                }
                let nbu = nb as usize;
                if pub_s.occ_actor[nbu] >= 0 {
                    let ou = pub_s.occ_actor[nbu] as usize;
                    if pub_s.actors[ou].alive() {
                        if pub_s.actors[ou].side == root_a.side {
                            if ou != eff_root {
                                adj_allies += 1;
                            }
                        } else {
                            adj_foes += 1;
                        }
                    }
                } else if pub_s.map.static_blocked[nbu] == 0 {
                    free_nbs += 1;
                }
            }
            cand_feats[base + 28] = (adj_allies as f32 / 4.0).clamp(0.0, 1.5);
            cand_feats[base + 29] = (adj_foes as f32 / 4.0).clamp(0.0, 2.0);
            cand_feats[base + 30] = (free_nbs as f32 / 6.0).clamp(0.0, 1.0);
        }
        cand_feats[base + 31] = is_corpse_tgt;

        // Gen 90 Block 2: cols 32..36 (post-fat headroom, hazard delta, AoE clean/FF, row2/corpse/sync-wait)
        let reloc = is_relocating_cand_kind(c.kind)
            && !is_subtype_dest
            && c.dest_tile >= 0
            && (c.dest_tile as usize) < pub_s.map.n_tiles;
        let airborne = root_a.is_airborne();
        let (post_tile, post_airborne) = if reloc {
            (c.dest_tile, airborne)
        } else if c.kind == FRONTIER_KIND {
            (frontier_skills::projected_landing(pub_s, eff_root, c).unwrap_or(root_a.tile), airborne)
        } else if (RIDER_FIRST..=RIDER_LAST).contains(&c.kind) {
            rider_actions::post_position(pub_s, eff_root, c).unwrap_or((root_a.tile, airborne))
        } else {
            (root_a.tile, airborne)
        };
        let move_fat = if reloc && post_tile != root_a.tile {
            let rg = rg_opt.get_or_insert_with(|| compute_reachable(pub_s, eff_root, root_a.ap));
            let bf = rg.best_fat[post_tile as usize];
            if bf < 999 { bf } else { 0 }
        } else {
            0
        };
        cand_feats[base + 32] = if !root_a.uses_fatigue() && !root_a.is_uc_deathless() {
            1.25
        } else {
            let post_fat = if c.kind == 2 {
                root_a.fat / 2
            } else {
                root_a.fat + move_fat + cand_skill_fat_cost_est(root_a, *c, pub_s.live_tame)
            };
            (((root_a.fat_max as i32 - post_fat as i32) as f32) / 60.0).clamp(-0.5, 1.5)
        };
        cand_feats[base + 33] = if (post_tile == root_a.tile && airborne == post_airborne) || post_tile < 0 || root_a.tile < 0 {
            0.0
        } else {
            let dst_haz = actor_tile_hazard_on_layer(root_a, pub_s.map.n_tiles, &pub_s.fire_tile_turns, &pub_s.miasma, post_tile, post_airborne);
            (cur_haz - dst_haz).clamp(-1.5, 1.5)
        };
        let mut aoe_tiles = [-1i16; 9];
        let mut n_aoe = 0usize;
        let mut aoe_exempt_ff = false;
        let aim_t = if !is_subtype_dest && c.dest_tile >= 0 {
            c.dest_tile
        } else if !is_subtype_target && c.target_uid >= 0 && (c.target_uid as usize) < pub_s.n_actors {
            pub_s.actors[c.target_uid as usize].tile
        } else {
            -1
        };
        match c.kind {
            38 | DEVASTATING_SWEEP_KIND if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = aoe_swing_tiles(&pub_s.map, root_a.tile, aim_t);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            39 if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = aoe_split_tiles(&pub_s.map, root_a.tile, aim_t);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            40 | AOE_THRESH_KIND if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = aoe_reap_or_thresh_tiles(&pub_s.map, root_a.tile, aim_t, c.kind == 40);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            41 if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = handgonne_cone_tiles(&pub_s.map, root_a.tile, aim_t, (root_a.effects & EFF_TAKE_AIM) != 0);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            THROW_BOMB_KIND if c.target_uid != BOMB_SUB_SMOKE && aim_t >= 0 => {
                aoe_tiles[0] = aim_t;
                n_aoe = 1;
                for dir in 0..6 {
                    let nb = pub_s.map.neighbors[aim_t as usize][dir];
                    if nb >= 0 { aoe_tiles[n_aoe] = nb; n_aoe += 1; }
                }
            }
            PALE_ARROW_RAIN_KIND | 26 if aim_t >= 0 => {
                aoe_tiles[0] = aim_t;
                n_aoe = 1;
                for dir in 0..6 {
                    let nb = pub_s.map.neighbors[aim_t as usize][dir];
                    if nb >= 0 { aoe_tiles[n_aoe] = nb; n_aoe += 1; }
                }
            }
            UC_WAVE_OF_TERROR_KIND | BANSHEE_WAIL_KIND | HORRIFIC_WAIL_KIND if root_a.tile >= 0 => {
                aoe_exempt_ff = c.kind == UC_WAVE_OF_TERROR_KIND && (root_a.uc_perks & UCPERK_ROT_RESTRAINT) != 0
                    || c.kind != UC_WAVE_OF_TERROR_KIND;
                for dir in 0..6 {
                    let nb = pub_s.map.neighbors[root_a.tile as usize][dir];
                    if nb >= 0 { aoe_tiles[n_aoe] = nb; n_aoe += 1; }
                }
            }
            _ => {}
        }
        if n_aoe > 0 {
            let mut clean_foe = 0i32;
            let mut ally_ff = 0i32;
            for &at_i in &aoe_tiles[..n_aoe] {
                if at_i >= 0 && (at_i as usize) < pub_s.map.n_tiles {
                    let occ = pub_s.occ_actor[at_i as usize];
                    if occ >= 0 && (occ as usize) < pub_s.n_actors {
                        let ou = occ as usize;
                        let oa = &pub_s.actors[ou];
                        if oa.alive() && !oa.non_combatant() {
                            if oa.side != root_a.side {
                                clean_foe += 1;
                            } else if ou != eff_root && !aoe_exempt_ff {
                                ally_ff += 1;
                            }
                        }
                    }
                }
            }
            cand_feats[base + 34] = (((clean_foe as f32) / 4.0) - (ally_ff as f32) * 0.75).clamp(-1.5, 1.5);
        }
        let mut v35 = 0.0f32;
        if reloc && post_tile != root_a.tile {
            let ptu = post_tile as usize;
            if (pub_s.corpse_tile[ptu] & CORPSE_PRESENT) != 0 {
                if has_foe_raiser {
                    v35 += 1.0;
                } else if has_ally_raiser {
                    v35 -= 0.5;
                }
            }
            if (root_a.is_ranged() || (root_a.flags2 & FL2_HAS_FIREARM) != 0)
                && zoc_count_at(pub_s, post_tile, root_a.side) == 0
            {
                let base_r = root_a.pri_max_r.max(if (root_a.flags2 & FL2_HAS_FIREARM) != 0 { 3 } else { 4 }) as i32;
                let rmax = base_r + (pub_s.map.levels[ptu].max(0) as i32);
                let has_clear_foe = vis_foes[..n_vis_foes].iter().any(|&fi| {
                    let ft = pub_s.actors[fi].tile;
                    let d = pub_s.map.tile_dist(post_tile, ft);
                    (1..=rmax).contains(&d)
                        && has_los(&pub_s.map, post_tile, ft)
                        && find_ranged_cover_blocker_from(pub_s, eff_root, post_tile, fi).is_none()
                });
                let has_adj_eng = (0..6).any(|dir| {
                    let nb = pub_s.map.neighbors[ptu][dir];
                    if nb >= 0 && pub_s.occ_actor[nb as usize] >= 0 {
                        let au = pub_s.occ_actor[nb as usize] as usize;
                        au != eff_root
                            && au < pub_s.n_actors
                            && pub_s.actors[au].alive()
                            && !pub_s.actors[au].non_combatant()
                            && pub_s.actors[au].side == root_a.side
                            && zoc_count_at(pub_s, pub_s.actors[au].tile, root_a.side) > 0
                    } else {
                        false
                    }
                });
                if has_clear_foe && has_adj_eng {
                    v35 += 1.0;
                }
            }
            if lands_on_ally_spearwall_killzone(
                &pub_s.map,
                &pub_s.actors,
                &vis_allies[..n_vis_allies],
                &vis_foes[..n_vis_foes],
                post_tile,
            ) {
                v35 -= 1.0;
            }
        }
        if c.kind == 1 && sync_wait_ok {
            v35 += 0.75;
        }
        if (c.kind == SPEARWALL_KIND && spearwall_ok) || (c.kind == 1 && pre_spearwall_wait_ok) {
            v35 += 0.65;
        }
        if (reloc
            && post_tile != root_a.tile
            && is_choke_cover_tile(&pub_s.map, root_a, post_tile, |t, s| zoc_count_at(pub_s, t, s)))
            || direct_atk_regen
        {
            v35 += 0.45;
        }
        if c.slot_idx == SLOT_IDX_BAG || c.kind == 26 || c.kind == UC_INFECT_CORPSE_KIND {
            v35 += 0.5;
        }
        v35 += eval_v35_g91_symmetric_bonus(
            pub_s,
            eff_root,
            root_a,
            *c,
            reloc,
            post_tile,
            &vis_foes[..n_vis_foes],
            is_banner_or_insp_v35,
            cur_ban_insp_v35,
            n_active_foes_v35,
        );
        cand_feats[base + 35] = v35.clamp(-1.0, 1.5);
    }
}

/// Zero-copy `PublicBoardView` mirror of `fill_cand_feats_rs` (bit-for-bit identical!).
#[allow(clippy::too_many_arguments)]
pub(super) fn fill_cand_feats_view(
    view: &PublicBoardView<'_>,
    eff_root: usize,
    cands: &[CandidateAction],
    uid_to_slot: &[i16; MAX_ACTORS],
    corpse_slots: &[(i16, i16)],
    rx: f32,
    ry: f32,
    rl: f32,
    cand_feats: &mut [f32],
) {
    let raw = view.raw;
    let stripped_dummy = FlatActor {
        uid: eff_root as u16,
        side: 1,
        flags: FL_NON_COMBATANT,
        ..FlatActor::default()
    };
    let root_idx = eff_root.min(raw.n_actors.saturating_sub(1));
    let root_a: &FlatActor = if view.is_stripped_enemy(root_idx) {
        &stripped_dummy
    } else {
        &raw.actors[root_idx]
    };
    let mut combat_state: Option<Cow<'_, FlatBattleState>> = None;
    let mut rg_opt: Option<ReachGrid> = None;
    let mut has_foe_raiser = false;
    let mut has_ally_raiser = false;
    let mut vis_allies = [0usize; MAX_ACTORS];
    let mut n_vis_allies = 0usize;
    let mut vis_foes = [0usize; MAX_ACTORS];
    let mut n_vis_foes = 0usize;
    for oi in 0..raw.n_actors.min(MAX_ACTORS) {
        if !view.is_actor_visible(oi) {
            continue;
        }
        let o = &raw.actors[oi];
        if o.tile < 0 {
            continue;
        }
        if o.side != root_a.side {
            vis_foes[n_vis_foes] = oi;
            n_vis_foes += 1;
            if actor_has_corpse_raiser_skill(o) {
                has_foe_raiser = true;
            }
        } else {
            if oi != eff_root {
                vis_allies[n_vis_allies] = oi;
                n_vis_allies += 1;
            }
            if actor_has_corpse_raiser_skill(o) {
                has_ally_raiser = true;
            }
        }
    }
    let cands_state_v35: Option<Cow<'_, FlatBattleState>> = {
        let need_cs = cands.iter().any(|c| c.kind == 1 || c.kind == 9 || c.kind == 32)
            || (root_a.flags2 & FL2_HAS_BANNER) != 0
            || (root_a.skills & SK_RALLY) != 0
            || root_a.has_inspiring_presence_active()
            || !root_a.is_ranged();
        if need_cs {
            Some(view.as_public_state_for_cands())
        } else {
            None
        }
    };
    let sync_wait_ok = if cands.iter().any(|c| c.kind == 1) {
        can_zero_risk_surround_wait_rs(
            cands_state_v35.as_ref().unwrap().as_ref(),
            eff_root,
            root_a.tile,
            root_a.ap,
            &vis_foes[..n_vis_foes],
        )
    } else {
        false
    };
    let spearwall_ok = if cands.iter().any(|c| c.kind == SPEARWALL_KIND) {
        spearwall_cand_has_target(
            &raw.map,
            &raw.actors,
            &vis_allies[..n_vis_allies],
            &vis_foes[..n_vis_foes],
            root_a.tile,
            |tu| view.occ_actor_at(tu),
            |t, s| view.zoc_count_at(t, s),
        )
    } else {
        false
    };
    let pre_spearwall_wait_ok = if cands.iter().any(|c| c.kind == 1) {
        is_pre_spearwall_yield_wait(
            &raw.map,
            &raw.actors,
            raw.round,
            root_a,
            &vis_allies[..n_vis_allies],
            &vis_foes[..n_vis_foes],
            |t, s| view.zoc_count_at(t, s),
        )
    } else {
        false
    };
    let cur_haz = actor_tile_hazard_norm(root_a, raw.map.n_tiles, &raw.fire_tile_turns, &raw.miasma, root_a.tile);
    let n_active_foes_v35 = vis_foes[..n_vis_foes]
        .iter()
        .filter(|&&fi| raw.actors[fi].morale != MORALE_FLEEING)
        .count();
    let is_banner_or_insp_v35 = (root_a.flags2 & FL2_HAS_BANNER) != 0
        || (root_a.skills & SK_RALLY) != 0
        || root_a.has_inspiring_presence_active();
    let cur_ban_insp_v35 = if is_banner_or_insp_v35 {
        eval_banner_aura_tile_rs(
            cands_state_v35.as_ref().unwrap().as_ref(),
            eff_root,
            root_a.tile,
            &vis_foes[..n_vis_foes],
            n_active_foes_v35,
            -1,
            0,
        )
        .inspired_allies
    } else {
        0
    };

    for (ci, c) in cands.iter().enumerate() {
        let base = ci * F_CAND;
        let bucket = match c.kind {
            FRONTIER_KIND => frontier_skills::feature_bucket(root_a,c),
            RIDER_FIRST..=RIDER_LAST => RiderAction::from_kind(c.kind).unwrap().bucket(),
            FOOT_CHARGE_KIND | TAME_KIND => 6,
            FISTS_KIND | FLYER_ATTACK_KIND => 7,
            INCANTATION_KIND => if c.slot_idx>=0 && (c.slot_idx as usize)<root_a.n_skill_slots as usize && root_a.skill_slots[c.slot_idx as usize].ssid==SSID_GOBLIN_WHIP {5} else {6},
            WARCRY_KIND => 3,
            0 => 0,
            1 | HOLD_PASS_KIND => 1,
            2 | RELOAD_KIND => 2,
            3 | 4 | HOLD_STEADY_KIND | SM_STANCE_KIND | COMPANY_ORDER_KIND
            | UC_CONSUME_LIFE_KIND | UC_FUNERAL_SHROUDS_KIND => 3,
            TACTICAL_BUFF_KIND => if c.dest_tile == BUFF_SUB_TAUNT { 6 } else { 3 },
            5 | 14 | 15 | 16 | 18 | 19 | 35 | 43 | 46 | 47 | 48 | 55 | 56
            | PASSING_STEP_KIND | PASS_UNDER_KIND | BGP_FEINT_KIND | DYNAMIC_DUO_SHUFFLE_KIND | DYNAMIC_DUO_SELECT_KIND
            | UC_BLOOD_FLIGHT_KIND => 4,
            6 | 17 | 34 | 45 | BREAK_FREE_KIND | OFFICER_CMD_KIND | ALLY_RESCUE_KIND
            | THROW_BOMB_KIND | UNLEASH_PET_KIND | RF_NET_PULL_KIND | RALLY_KIND
            | UC_INFECT_CORPSE_KIND | UC_RAISE_DEAD_KIND | UC_SUMMON_MINION_KIND => 5,
            7 | 8 | 9 | 32 | 33 | HOOK_SHIELD_KIND | LINE_BREAKER_KIND | SM_TACKLE_KIND
            | GRANT_NIGHT_VISION_KIND | PALE_SOUL_CHAIN_KIND | RF_SANGUINE_CURSE_KIND | RF_WAIL_KIND | MON_SCHRAT_SMALL_ROOT_KIND
            | UC_NECROSAVANT_BITE_KIND | UC_WAVE_OF_TERROR_KIND => 6,
            10 | 11 | 12 | 13 | 24 | 25 | 26 | 38 | 39 | 40 | 41 | 42 | 44 | 53 | 54
            | PALE_CORPSE_SHOT_KIND | PALE_SOUL_STRIKE_KIND | PALE_SOUL_BIND_KIND | DEVASTATING_SWEEP_KIND | VAMPIRE_BITE_KIND
            | PALE_ARROW_RAIN_KIND | AOE_THRESH_KIND => 7,
            MON_CRUSADER_KIND => if c.dest_tile == CRUS_SUB_CLEANSE { 5 } else { 7 },
            20 => 8,
            21 => 9,
            22 => 10,
            23 => 11,
            _ => 6,
        };
        cand_feats[base + bucket] = 1.0;
        cand_feats[base + 12] = 1.0;

        let is_subtype_dest = (c.kind == 10 && c.dest_tile >= 0)
            || (c.kind == 45 && c.dest_tile < 0)
            || matches!(c.kind, 65 | 66 | 67 | 68 | 69 | 79);
        let is_subtype_target = matches!(c.kind, 24 | 70 | 77);

        let mut tgt_slot: i16 = -1;
        let mut is_corpse_tgt: f32 = 0.0;
        let mut geom_tile: i16 = if is_subtype_dest { -1 } else { c.dest_tile };
        let mut direct_atk_regen = false;
        if c.kind == MON_CRUSADER_KIND && c.dest_tile == CRUS_SUB_SANCTIFY {
            if let Some(ct) = crate::policy::crusader::decode_sanctify_corpse_target(c.target_uid) {
                if ct < raw.map.n_tiles {
                    geom_tile = ct as i16;
                    is_corpse_tgt = 1.0;
                }
            }
        }

        if !is_subtype_target && c.target_uid >= 0 && (c.target_uid as usize) < raw.n_actors && root_a.tile >= 0 {
            let tu = c.target_uid as usize;
            let ta = &raw.actors[tu];
            if view.is_alive_public(tu) && ta.tile >= 0 {
                let d = raw.map.tile_dist(root_a.tile, ta.tile);
                cand_feats[base + 13] = 1.0;
                cand_feats[base + 14] = ta.hp_pct().clamp(0.0, 2.0);
                cand_feats[base + 15] = ((ta.body_arm + ta.head_arm) as f32 / 500.0).clamp(0.0, 1.5);
                cand_feats[base + 16] = (enemy_threat_score(ta) / 100.0).clamp(0.0, 1.5);
                cand_feats[base + 17] = (d as f32 / 10.0).clamp(0.0, 1.5);
                if ta.side != root_a.side {
                    if let Some(atk_p) = candidate_attack_profile_for_feats(root_a, c) {
                        let cs = combat_state.get_or_insert_with(|| view.as_public_state_for_combat());
                        let hc = calc_hitchance(cs.as_ref(), eff_root, tu, &atk_p) as f32 * 0.01;
                        let (ehp, earm) = expected_damage_against(cs.as_ref(), eff_root, tu, &atk_p);
                        cand_feats[base + 18] = hc.clamp(0.0, 1.0);
                        cand_feats[base + 19] = ((ehp + earm * 0.3) / (ta.hp.max(1) as f32)).clamp(0.0, 2.0);
                        if view.is_actor_visible(tu) && is_injured_high_regen_target(root_a, ta) {
                            direct_atk_regen = true;
                        }
                    } else if matches!(
                        c.kind,
                        6 | TAME_KIND | 33 | 34 | RF_NET_PULL_KIND | RF_SANGUINE_CURSE_KIND | RF_WAIL_KIND | MON_SCHRAT_SMALL_ROOT_KIND
                    ) || (c.kind == TACTICAL_BUFF_KIND && c.dest_tile == BUFF_SUB_TAUNT)
                    {
                        cand_feats[base + 18] = if c.kind == TAME_KIND {
                            raw.live_tame.and_then(|q| q.chance(raw, eff_root, tu)).unwrap_or(0) as f32 * 0.001
                        } else if c.kind == 6 && ta.is_airborne() {
                            let cs = combat_state.get_or_insert_with(|| view.as_public_state_for_combat());
                            (net_hitchance_vs_airborne(cs.as_ref(), eff_root, tu) as f32 * 0.01).clamp(0.0, 1.0)
                        } else {
                            1.0
                        };
                        cand_feats[base + 19] = 0.0;
                    }
                }
                if tu < MAX_ACTORS && uid_to_slot[tu] >= 0 {
                    tgt_slot = uid_to_slot[tu];
                }
                if geom_tile < 0 || geom_tile == root_a.tile {
                    geom_tile = ta.tile;
                }
            }
        } else if is_subtype_target
            && !is_subtype_dest
            && c.dest_tile >= 0
            && (c.dest_tile as usize) < raw.map.n_tiles
            && root_a.tile >= 0
        {
            let occ = view.occ_actor_at(c.dest_tile as usize);
            if occ >= 0 && (occ as usize) < raw.n_actors {
                let ou = occ as usize;
                let ta = &raw.actors[ou];
                if view.is_alive_public(ou) && ta.side != root_a.side && ta.tile >= 0 {
                    let d = raw.map.tile_dist(root_a.tile, ta.tile);
                    cand_feats[base + 13] = 1.0;
                    cand_feats[base + 14] = ta.hp_pct().clamp(0.0, 2.0);
                    cand_feats[base + 15] = ((ta.body_arm + ta.head_arm) as f32 / 500.0).clamp(0.0, 1.5);
                    cand_feats[base + 16] = (enemy_threat_score(ta) / 100.0).clamp(0.0, 1.5);
                    cand_feats[base + 17] = (d as f32 / 10.0).clamp(0.0, 1.5);
                    cand_feats[base + 18] = 1.0;
                    if ou < MAX_ACTORS && uid_to_slot[ou] >= 0 {
                        tgt_slot = uid_to_slot[ou];
                    }
                }
            }
        }
        if !is_subtype_dest && c.dest_tile >= 0 && (c.dest_tile as usize) < raw.map.n_tiles {
            let dtu = c.dest_tile as usize;
            cand_feats[base + 20] = ((raw.map.levels[dtu] as f32 - rl) / 3.0).clamp(-1.5, 1.5);
            cand_feats[base + 21] = ((view.zoc_count_at(c.dest_tile, root_a.side) as f32) / 4.0).clamp(0.0, 2.0);
            cand_feats[base + 22] = if view.corpse_tile_at(dtu) != 0 {
                ((raw.corpse_max_hp[dtu] as f32) / 200.0).clamp(0.2, 2.0)
            } else {
                0.0
            };
            if tgt_slot < 0 && (c.kind == 25 || c.kind == 26 || c.kind == MOVE_OCCUPY_CORPSE_KIND || c.kind == PALE_SOUL_BIND_KIND) {
                for &(ct, sl) in corpse_slots {
                    if ct == c.dest_tile {
                        tgt_slot = sl;
                        is_corpse_tgt = 1.0;
                        break;
                    }
                }
            }
        }
        if geom_tile < 0 && root_a.tile >= 0 {
            geom_tile = root_a.tile;
        }
        cand_feats[base + 23] = if c.kind <= 56 {
            (c.kind as f32) / 56.0
        } else {
            (1.0 + ((c.kind - 56) as f32) / 64.0).clamp(0.0, 2.0)
        };
        cand_feats[base + 24] = if tgt_slot >= 0 { (tgt_slot as f32) / 64.0 } else { 0.0 };
        cand_feats[base + 25] = if tgt_slot >= 0 { 1.0 } else { 0.0 };
        if geom_tile >= 0 && (geom_tile as usize) < raw.map.n_tiles {
            let gtu = geom_tile as usize;
            let gx = raw.map.pos_x[gtu] as f32;
            let gy = raw.map.pos_y[gtu] as f32;
            cand_feats[base + 26] = ((gx - rx) / 15.0).clamp(-1.5, 1.5);
            cand_feats[base + 27] = ((gy - ry) / 15.0).clamp(-1.5, 1.5);
            let mut adj_allies = 0i32;
            let mut adj_foes = 0i32;
            let mut free_nbs = 0i32;
            let occ_g = view.occ_actor_at(gtu);
            if occ_g >= 0 {
                let ou = occ_g as usize;
                if view.is_alive_public(ou) && raw.actors[ou].side != root_a.side {
                    adj_foes += 1;
                }
            }
            for dir in 0..6 {
                let nb = raw.map.neighbors[gtu][dir];
                if nb < 0 {
                    continue;
                }
                let nbu = nb as usize;
                let occ_n = view.occ_actor_at(nbu);
                if occ_n >= 0 {
                    let ou = occ_n as usize;
                    if view.is_alive_public(ou) {
                        if raw.actors[ou].side == root_a.side {
                            if ou != eff_root {
                                adj_allies += 1;
                            }
                        } else {
                            adj_foes += 1;
                        }
                    }
                } else if raw.map.static_blocked[nbu] == 0 {
                    free_nbs += 1;
                }
            }
            cand_feats[base + 28] = (adj_allies as f32 / 4.0).clamp(0.0, 1.5);
            cand_feats[base + 29] = (adj_foes as f32 / 4.0).clamp(0.0, 2.0);
            cand_feats[base + 30] = (free_nbs as f32 / 6.0).clamp(0.0, 1.0);
        }
        cand_feats[base + 31] = is_corpse_tgt;

        // Gen 90 Block 2: cols 32..36 (zero-copy `PublicBoardView` mirror, bit-exact with `fill_cand_feats_rs`!)
        let reloc = is_relocating_cand_kind(c.kind)
            && !is_subtype_dest
            && c.dest_tile >= 0
            && (c.dest_tile as usize) < raw.map.n_tiles;
        let airborne = root_a.is_airborne();
        let (post_tile, post_airborne) = if reloc {
            (c.dest_tile, airborne)
        } else if c.kind == FRONTIER_KIND {
            let cs = combat_state.get_or_insert_with(|| view.as_public_state_for_combat());
            (frontier_skills::projected_landing(cs.as_ref(), eff_root, c).unwrap_or(root_a.tile), airborne)
        } else if (RIDER_FIRST..=RIDER_LAST).contains(&c.kind) {
            let cs = combat_state.get_or_insert_with(|| view.as_public_state_for_combat());
            rider_actions::post_position(cs.as_ref(), eff_root, c).unwrap_or((root_a.tile, airborne))
        } else {
            (root_a.tile, airborne)
        };
        let move_fat = if reloc && post_tile != root_a.tile {
            let rg = rg_opt.get_or_insert_with(|| compute_reachable_view(view, eff_root, root_a.ap));
            let bf = rg.best_fat[post_tile as usize];
            if bf < 999 { bf } else { 0 }
        } else {
            0
        };
        cand_feats[base + 32] = if !root_a.uses_fatigue() && !root_a.is_uc_deathless() {
            1.25
        } else {
            let post_fat = if c.kind == 2 {
                root_a.fat / 2
            } else {
                root_a.fat + move_fat + cand_skill_fat_cost_est(root_a, *c, raw.live_tame)
            };
            (((root_a.fat_max as i32 - post_fat as i32) as f32) / 60.0).clamp(-0.5, 1.5)
        };
        cand_feats[base + 33] = if (post_tile == root_a.tile && airborne == post_airborne) || post_tile < 0 || root_a.tile < 0 {
            0.0
        } else {
            let dst_haz = actor_tile_hazard_on_layer(root_a, raw.map.n_tiles, &raw.fire_tile_turns, &raw.miasma, post_tile, post_airborne);
            (cur_haz - dst_haz).clamp(-1.5, 1.5)
        };
        let mut aoe_tiles = [-1i16; 9];
        let mut n_aoe = 0usize;
        let mut aoe_exempt_ff = false;
        let aim_t = if !is_subtype_dest && c.dest_tile >= 0 {
            c.dest_tile
        } else if !is_subtype_target && c.target_uid >= 0 && (c.target_uid as usize) < raw.n_actors && view.is_alive_public(c.target_uid as usize) {
            raw.actors[c.target_uid as usize].tile
        } else {
            -1
        };
        match c.kind {
            38 | DEVASTATING_SWEEP_KIND if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = aoe_swing_tiles(&raw.map, root_a.tile, aim_t);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            39 if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = aoe_split_tiles(&raw.map, root_a.tile, aim_t);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            40 | AOE_THRESH_KIND if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = aoe_reap_or_thresh_tiles(&raw.map, root_a.tile, aim_t, c.kind == 40);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            41 if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = handgonne_cone_tiles(&raw.map, root_a.tile, aim_t, (root_a.effects & EFF_TAKE_AIM) != 0);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            THROW_BOMB_KIND if c.target_uid != BOMB_SUB_SMOKE && aim_t >= 0 => {
                aoe_tiles[0] = aim_t;
                n_aoe = 1;
                for dir in 0..6 {
                    let nb = raw.map.neighbors[aim_t as usize][dir];
                    if nb >= 0 { aoe_tiles[n_aoe] = nb; n_aoe += 1; }
                }
            }
            PALE_ARROW_RAIN_KIND | 26 if aim_t >= 0 => {
                aoe_tiles[0] = aim_t;
                n_aoe = 1;
                for dir in 0..6 {
                    let nb = raw.map.neighbors[aim_t as usize][dir];
                    if nb >= 0 { aoe_tiles[n_aoe] = nb; n_aoe += 1; }
                }
            }
            UC_WAVE_OF_TERROR_KIND | BANSHEE_WAIL_KIND | HORRIFIC_WAIL_KIND if root_a.tile >= 0 => {
                aoe_exempt_ff = c.kind == UC_WAVE_OF_TERROR_KIND && (root_a.uc_perks & UCPERK_ROT_RESTRAINT) != 0
                    || c.kind != UC_WAVE_OF_TERROR_KIND;
                for dir in 0..6 {
                    let nb = raw.map.neighbors[root_a.tile as usize][dir];
                    if nb >= 0 { aoe_tiles[n_aoe] = nb; n_aoe += 1; }
                }
            }
            _ => {}
        }
        if n_aoe > 0 {
            let mut clean_foe = 0i32;
            let mut ally_ff = 0i32;
            for &at_i in &aoe_tiles[..n_aoe] {
                if at_i >= 0 && (at_i as usize) < raw.map.n_tiles {
                    let occ = view.occ_actor_at(at_i as usize);
                    if occ >= 0 {
                        let ou = occ as usize;
                        if view.is_actor_visible(ou) {
                            let oa = &raw.actors[ou];
                            if oa.side != root_a.side {
                                clean_foe += 1;
                            } else if ou != eff_root && !aoe_exempt_ff {
                                ally_ff += 1;
                            }
                        }
                    }
                }
            }
            cand_feats[base + 34] = (((clean_foe as f32) / 4.0) - (ally_ff as f32) * 0.75).clamp(-1.5, 1.5);
        }
        let mut v35 = 0.0f32;
        if reloc && post_tile != root_a.tile {
            let ptu = post_tile as usize;
            if (view.corpse_tile_at(ptu) & CORPSE_PRESENT) != 0 {
                if has_foe_raiser {
                    v35 += 1.0;
                } else if has_ally_raiser {
                    v35 -= 0.5;
                }
            }
            if (root_a.is_ranged() || (root_a.flags2 & FL2_HAS_FIREARM) != 0)
                && view.zoc_count_at(post_tile, root_a.side) == 0
            {
                let base_r = root_a.pri_max_r.max(if (root_a.flags2 & FL2_HAS_FIREARM) != 0 { 3 } else { 4 }) as i32;
                let rmax = base_r + (raw.map.levels[ptu].max(0) as i32);
                let has_clear_foe = vis_foes[..n_vis_foes].iter().any(|&fi| {
                    let ft = raw.actors[fi].tile;
                    let d = raw.map.tile_dist(post_tile, ft);
                    (1..=rmax).contains(&d)
                        && has_los(&raw.map, post_tile, ft)
                        && find_ranged_cover_blocker_from_view(view, eff_root, post_tile, fi).is_none()
                });
                let has_adj_eng = (0..6).any(|dir| {
                    let nb = raw.map.neighbors[ptu][dir];
                    if nb >= 0 {
                        let occ = view.occ_actor_at(nb as usize);
                        if occ >= 0 {
                            let au = occ as usize;
                            au != eff_root
                                && view.is_actor_visible(au)
                                && raw.actors[au].side == root_a.side
                                && view.zoc_count_at(raw.actors[au].tile, root_a.side) > 0
                        } else {
                            false
                        }
                    } else {
                        false
                    }
                });
                if has_clear_foe && has_adj_eng {
                    v35 += 1.0;
                }
            }
            if lands_on_ally_spearwall_killzone(
                &raw.map,
                &raw.actors,
                &vis_allies[..n_vis_allies],
                &vis_foes[..n_vis_foes],
                post_tile,
            ) {
                v35 -= 1.0;
            }
        }
        if c.kind == 1 && sync_wait_ok {
            v35 += 0.75;
        }
        if (c.kind == SPEARWALL_KIND && spearwall_ok) || (c.kind == 1 && pre_spearwall_wait_ok) {
            v35 += 0.65;
        }
        if (reloc
            && post_tile != root_a.tile
            && is_choke_cover_tile(&raw.map, root_a, post_tile, |t, s| view.zoc_count_at(t, s)))
            || direct_atk_regen
        {
            v35 += 0.45;
        }
        if c.slot_idx == SLOT_IDX_BAG || c.kind == 26 || c.kind == UC_INFECT_CORPSE_KIND {
            v35 += 0.5;
        }
        if let Some(cs_ref) = cands_state_v35.as_ref() {
            v35 += eval_v35_g91_symmetric_bonus(
                cs_ref.as_ref(),
                eff_root,
                root_a,
                *c,
                reloc,
                post_tile,
                &vis_foes[..n_vis_foes],
                is_banner_or_insp_v35,
                cur_ban_insp_v35,
                n_active_foes_v35,
            );
        }
        cand_feats[base + 35] = v35.clamp(-1.0, 1.5);
    }
}

/// Zero-copy `PublicBoardView` mirror of `extract_public_cands_meta_from_public` (bit-for-bit identical!).
pub fn extract_public_cands_meta_view(
    view: &PublicBoardView<'_>,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    mode_macro: bool,
) -> (Vec<CandidateAction>, Vec<f32>, usize) {
    let mut features = Vec::new();
    let (cands, n_valid) = fill_public_cands_meta_view(view, root_uid, cands_override, mode_macro, &mut features);
    (cands, features, n_valid)
}

pub(super) fn fill_public_cands_meta_view(
    view: &PublicBoardView<'_>,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    mode_macro: bool,
    cand_feats: &mut Vec<f32>,
) -> (Vec<CandidateAction>, usize) {
    let raw = view.raw;
    let mut eff_root = root_uid;
    if eff_root >= raw.n_actors || !view.is_alive_public(eff_root) || raw.actors[eff_root].tile < 0 {
        eff_root = 0;
        for i in 0..raw.n_actors {
            if view.is_actor_visible(i) && raw.actors[i].side == 0 {
                eff_root = i;
                break;
            }
        }
    }
    let r_tile = if eff_root < raw.n_actors && !view.is_stripped_enemy(eff_root) && raw.actors[eff_root].tile >= 0 {
        raw.actors[eff_root].tile
    } else {
        0
    };
    let rx = raw.map.pos_x[r_tile as usize] as f32;
    let ry = raw.map.pos_y[r_tile as usize] as f32;
    let rl = raw.map.levels[r_tile as usize] as f32;

    let mut has_root = false;
    let mut ally_pool: Vec<(usize, u8, i32)> = Vec::with_capacity(raw.n_actors);
    let mut foe_pool: Vec<(usize, u8, i32)> = Vec::with_capacity(raw.n_actors);
    for i in 0..raw.n_actors {
        if !view.is_actor_visible(i) {
            continue;
        }
        let a = &raw.actors[i];
        let d = raw.map.tile_dist(r_tile, a.tile);
        if i == eff_root {
            has_root = true;
        } else if a.side == 0 {
            let prio = if a.is_chief() { 0u8 } else if (a.flags & FL_SUMMON) == 0 { 1u8 } else { 2u8 };
            ally_pool.push((i, prio, d));
        } else {
            let prio = if (a.flags & FL_HVT_CASTER) != 0 || (a.effects & EFF_CHAMPION) != 0 {
                0u8
            } else if (a.flags & FL_HVT_ELITE) != 0 || a.is_ranged() {
                1u8
            } else {
                2u8
            };
            foe_pool.push((i, prio, d));
        }
    }
    let pos_key_g = |u: usize| -> (i16, i16) {
        let t = raw.actors[u].tile as usize;
        (raw.map.pos_x[t], raw.map.pos_y[t])
    };
    ally_pool.sort_by(|x, y| x.1.cmp(&y.1).then(x.2.cmp(&y.2)).then_with(|| pos_key_g(x.0).cmp(&pos_key_g(y.0))).then(x.0.cmp(&y.0)));
    foe_pool.sort_by(|x, y| x.1.cmp(&y.1).then(x.2.cmp(&y.2)).then_with(|| pos_key_g(x.0).cmp(&pos_key_g(y.0))).then(x.0.cmp(&y.0)));

    let rem_slots = MAX_NN_ACTORS.saturating_sub(if has_root { 1 } else { 0 });
    let mut take_foe = foe_pool.len().min(24usize);
    let mut take_ally = ally_pool.len().min(rem_slots.saturating_sub(take_foe));
    let leftover = rem_slots.saturating_sub(take_foe + take_ally);
    if leftover > 0 {
        if foe_pool.len() > take_foe {
            take_foe += (foe_pool.len() - take_foe).min(leftover);
        }
        let leftover2 = rem_slots.saturating_sub(take_foe + take_ally);
        if leftover2 > 0 && ally_pool.len() > take_ally {
            take_ally += (ally_pool.len() - take_ally).min(leftover2);
        }
    }

    let mut uid_to_slot = [-1i16; MAX_ACTORS];
    let mut slot_cnt = 0usize;
    if has_root {
        if eff_root < MAX_ACTORS {
            uid_to_slot[eff_root] = 0;
        }
        slot_cnt = 1;
    }
    for &(uid, _, _) in ally_pool.iter().take(take_ally) {
        if uid < MAX_ACTORS {
            uid_to_slot[uid] = slot_cnt as i16;
        }
        slot_cnt += 1;
    }
    for &(uid, _, _) in foe_pool.iter().take(take_foe) {
        if uid < MAX_ACTORS {
            uid_to_slot[uid] = slot_cnt as i16;
        }
        slot_cnt += 1;
    }

    let mut vis_corpses: Vec<(i16, i32)> = Vec::new();
    view.for_each_visible_corpse(|t| {
        let mut adj_any = if view.occ_actor_at(t) >= 0 { 1i32 } else { 0i32 };
        for dir in 0..6 {
            let nb = raw.map.neighbors[t][dir];
            if nb >= 0 && view.occ_actor_at(nb as usize) >= 0 {
                adj_any += 1;
            }
        }
        let val = adj_any * 120 + (raw.corpse_max_hp[t] as i32) + (raw.corpse_armor[t] as i32) / 2;
        vis_corpses.push((t as i16, val));
    });
    vis_corpses.sort_by(|x, y| y.1.cmp(&x.1).then(x.0.cmp(&y.0)));
    let mut corpse_slots: Vec<(i16, i16)> = Vec::with_capacity(MAX_NN_CORPSES);
    let mut tok_len = slot_cnt;
    for &(ct, _) in vis_corpses.iter().take(MAX_NN_CORPSES) {
        if tok_len >= MAX_NN_ENTITIES {
            break;
        }
        corpse_slots.push((ct, tok_len as i16));
        tok_len += 1;
    }

    let eff_k = effective_max_cands(raw);
    let cands: Vec<CandidateAction> = if let Some(co) = cands_override {
        co.iter().copied().take(MAX_NN_CANDS).collect()
    } else if mode_macro {
        (0..4u8)
            .map(|rg| CandidateAction { kind: 20 + rg, slot_idx: -1, dest_tile: r_tile, target_uid: -1, prio_q: 100 - rg as i16 })
            .collect()
    } else {
        let c_state = view.as_public_state_for_cands();
        generate_candidates_rs(c_state.as_ref(), eff_root, eff_k)
    };

    let n_valid = cands.len().min(MAX_NN_CANDS);
    cand_feats.clear();
    cand_feats.resize(MAX_NN_CANDS * F_CAND, 0.0);
    fill_cand_feats_view(
        view,
        eff_root,
        &cands[..n_valid],
        &uid_to_slot,
        &corpse_slots,
        rx,
        ry,
        rl,
        cand_feats,
    );
    (cands, n_valid)
}

pub fn extract_public_cands_meta_only(
    state: &FlatBattleState,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    mode_macro: bool,
) -> (Vec<CandidateAction>, Vec<f32>, usize, FlatBattleState) {
    let pub_s = state.clone_public_belief(0, false);
    let (cands, cand_feats, n_valid) = extract_public_cands_meta_from_public(&pub_s, root_uid, cands_override, mode_macro);
    (cands, cand_feats, n_valid, pub_s)
}

/// Fast value-only public graph extraction (skips candidate generation for Wave-Batched ONNX Value Leaf Cutoff!).
pub fn extract_public_value_compact(state: &FlatBattleState) -> (Vec<f32>, Vec<f32>, [f32; F_GLOBAL], usize) {
    let g = extract_public_graph(state, 0, true);
    let n = g.n_valid_ent;
    let (mut ent_c, pair_c) = g.pack_dynamic_n(n);
    // Zero out root indicator & oath to match antisymmetric value head training distribution
    for s in 0..n {
        ent_c[s * F_ENT] = 0.0;
    }
    let mut glob = [0.0f32; F_GLOBAL];
    glob.copy_from_slice(&g.global_feats);
    glob[13] = 0.0;
    (ent_c, pair_c, glob, n)
}
