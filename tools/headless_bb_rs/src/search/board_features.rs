#[cfg(test)]
use super::cand_features::fill_cand_feats_rs;
use super::cand_features::fill_cand_feats_view;
use crate::combat::*;
use crate::hex::{compute_reachable, compute_reachable_view, has_los, zoc_count_at};
use crate::policy::*;
use crate::state::*;

pub const MAX_NN_ACTORS: usize = 48;
pub const MAX_NN_CORPSES: usize = 8;
pub const MAX_NN_TERRAIN: usize = 8;
pub const MAX_NN_ENTITIES: usize = 64; // Gen 79: 48 balanced actors + 8 corpses + 8 terrain anchors
pub const F_ENT_LEGACY: usize = 40;
pub const F_ENT: usize = 68;          // Gen 90: 40 base + 6 turn-synergy + 8 Gen 84 + 6 Gen 88 + 8 Gen 90 public symmetric cols (60..67)
pub const F_PAIR: usize = 8;
pub const MAX_NN_CANDS: usize = 32;   // Gen 84 Pillar 1: K_root <= 32 (anti-charge / Spearwall / corpse denial / primary attacks)
pub const INTERNAL_K_CHILD: usize = 6; // Gen 82: K_child = 6 offline (8 at >=250ms live budget)
pub const F_CAND: usize = 36;
pub const F_GLOBAL: usize = 16;
pub const VALUE_SCALE_G82: f32 = 175.0;

#[inline]
pub fn effective_max_cands(s: &FlatBattleState) -> usize {
    if s.max_cands_override > 0 {
        (s.max_cands_override as usize).clamp(4, MAX_NN_CANDS)
    } else {
        MAX_NN_CANDS
    }
}

/// Compute side-invariant relative turn-order position `in [0, 1]` for all actors in `pub_s`.
/// Uses ONLY `pub_s`'s public turn queue and public effective initiative -> 0 FoW leak & 100% perspective-symmetric!
pub fn compute_public_turn_order_rel(pub_s: &FlatBattleState) -> [f32; MAX_ACTORS] {
    let mut out = [0.0f32; MAX_ACTORS];
    let mut ordered: Vec<usize> = Vec::with_capacity(pub_s.n_actors);
    let mut in_list = [false; MAX_ACTORS];

    let tile_key = |u: usize| -> (i16, i16) {
        if u < pub_s.n_actors {
            let t = pub_s.actors[u].tile;
            if t >= 0 && (t as usize) < pub_s.map.n_tiles {
                return (pub_s.map.pos_x[t as usize], pub_s.map.pos_y[t as usize]);
            }
        }
        (i16::MAX, i16::MAX)
    };

    if pub_s.tq_head < pub_s.tq_tail || pub_s.active_uid >= 0 {
        for qi in pub_s.tq_head..pub_s.tq_tail {
            let u = pub_s.turn_queue[qi] as usize;
            if u < pub_s.n_actors {
                in_list[u] = true;
            }
        }
        // Place explicit active actor at rank 0 whenever currently acting and not re-queued via Wait!
        if pub_s.active_uid >= 0 {
            let au = pub_s.active_uid as usize;
            if au < pub_s.n_actors && !in_list[au] {
                let a = &pub_s.actors[au];
                if a.alive()
                    && !a.non_combatant()
                    && a.tile >= 0
                    && a.is_turn_done == 0
                    && !a.is_stunned()
                {
                    ordered.push(au);
                    in_list[au] = true;
                }
            }
        }
        // Any other alive, actionable unit with `is_turn_done == 0` not in `turn_queue[tq_head..tq_tail]`
        let mut active_now: Vec<(f32, (i16, i16), usize)> = Vec::new();
        for i in 0..pub_s.n_actors {
            let a = &pub_s.actors[i];
            if !in_list[i]
                && a.alive()
                && !a.non_combatant()
                && a.tile >= 0
                && a.is_turn_done == 0
                && !a.is_stunned()
                && a.morale != MORALE_FLEEING
                && (a.ap >= 4 || a.can_second_wind_wait())
            {
                active_now.push((a.effective_initiative(), tile_key(i), i));
            }
        }
        active_now.sort_by(|x, y| {
            y.0.partial_cmp(&x.0)
                .unwrap_or(std::cmp::Ordering::Equal)
                .then(x.1.cmp(&y.1))
                .then(x.2.cmp(&y.2))
        });
        for (_, _, u) in active_now {
            ordered.push(u);
        }
        for qi in pub_s.tq_head..pub_s.tq_tail {
            let u = pub_s.turn_queue[qi] as usize;
            if u < pub_s.n_actors {
                let a = &pub_s.actors[u];
                if a.alive()
                    && !a.non_combatant()
                    && a.tile >= 0
                    && a.is_turn_done == 0
                    && !a.is_stunned()
                    && a.morale != MORALE_FLEEING
                {
                    ordered.push(u);
                }
            }
        }
    } else {
        let mut fallback: Vec<(u8, f32, (i16, i16), usize)> = Vec::with_capacity(pub_s.n_actors);
        for i in 0..pub_s.n_actors {
            let a = &pub_s.actors[i];
            if a.alive()
                && !a.non_combatant()
                && a.tile >= 0
                && a.is_turn_done == 0
                && !a.is_stunned()
                && a.morale != MORALE_FLEEING
            {
                fallback.push((a.wait_spent, a.effective_initiative(), tile_key(i), i));
            }
        }
        fallback.sort_by(|x, y| {
            x.0.cmp(&y.0)
                .then_with(|| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal))
                .then(x.2.cmp(&y.2))
                .then(x.3.cmp(&y.3))
        });
        for (_, _, _, u) in fallback {
            ordered.push(u);
        }
    }

    let m = ordered.len().max(1) as f32;
    for (rank, &u) in ordered.iter().enumerate() {
        if u < MAX_ACTORS && out[u] == 0.0 {
            out[u] = (1.0 - (rank as f32) / m).clamp(0.0, 1.0);
        }
    }
    out
}

/// Populate Gen 82 synergy columns `40..45` (`turn_order_rel`, `can_act_this_round`, `rem_ap_norm`,
/// `has_armor_shred_or_cc`, `ghost_ward_norm`, `is_shaken_or_focus_tgt`) strictly from public `pub_s`.
#[inline]
pub(super) fn fill_gen82_synergy_cols(pub_s: &FlatBattleState, uid: usize, turn_rel: f32, dst6: &mut [f32]) {
    let a = &pub_s.actors[uid];
    let not_incap = a.is_turn_done == 0 && !a.is_stunned() && a.morale != MORALE_FLEEING;
    let can_act = not_incap && (a.ap >= 4 || a.can_second_wind_wait());
    let rem_ap = if not_incap {
        (a.ap as f32 / (a.ap_max.max(9) as f32)).clamp(0.0, 1.5)
    } else {
        0.0
    };
    let has_shred_cc = a.arm_mult >= 1.25
        || (a.flags2 & (FL2_HAS_HAMMER_WEP | FL2_HAS_MACE_WEP | FL2_HAS_FIREARM | FL2_BAG_THROW_AXE)) != 0
        || (a.skills
            & (SK_THROW_NET
                | SK_STUN
                | SK_DISARM
                | SK_SPLIT_SHIELD
                | SK_SHIELD_BASH
                | SK_POCKET_SAND
                | SK_THROW_DIRT
                | SK_HOOK
                | SK_PALE_BANSHEE_WAIL
                | SK_PALE_HORRIFIC_WAIL))
            != 0
        || (a.flags & (FL_BAG_NET | FL_BAG_WHIP)) != 0;
    let ghost_ward_n = (a.pale.ward as f32 / 3.0).clamp(0.0, 1.0);
    let opp_side = 1 - a.side.min(1);
    let is_focus = is_side_focus_target(pub_s, opp_side, uid);
    let is_shaken = !a.is_undead() && (a.morale == MORALE_WAVERING || a.morale == MORALE_BREAKING);

    dst6[0] = turn_rel;
    dst6[1] = if can_act { 1.0 } else { 0.0 };
    dst6[2] = rem_ap;
    dst6[3] = if has_shred_cc { 1.0 } else { 0.0 };
    dst6[4] = ghost_ward_n;
    dst6[5] = if is_shaken || is_focus { 1.0 } else { 0.0 };
}

/// Side-neutral check for whether corpses carry real tactical mechanics in this battle
/// (undead, Necromancers/Mentors, corpse-consuming Nachzehrers, Crusader Sanctify, or flagged special corpses).
/// In pure living battles with only ordinary dead humans/beasts, corpses have zero gameplay effect.
#[inline]
pub(crate) fn battle_has_corpse_mechanics(pub_s: &FlatBattleState) -> bool {
    for i in 0..pub_s.n_actors {
        let a = &pub_s.actors[i];
        if !a.alive() || a.non_combatant() {
            continue;
        }
        if a.is_undead()
            || a.is_chief()
            || (a.skills
                & (SK_RAISE_UNDEAD
                    | SK_BGP_RAISE
                    | SK_CORPSE_EXP
                    | SK_PALE_SOUL_BIND
                    | SK_PALE_CORPSE_SHOT
                    | SK_SUMMON_ZOMBIE))
                != 0
            || (a.tac_abil_mask & TAC_MON_FEAST) != 0
            || a.has_skill_slot(SSID_GRUESOME_FEAST)
            || a.has_skill_slot(SSID_CRUS_SANCTIFY)
            || a.has_skill_slot(SSID_PALE_SPECIAL)
        {
            return true;
        }
    }
    for t in 0..pub_s.map.n_tiles {
        if (pub_s.corpse_tile[t]
            & (CORPSE_SELF_RES | CORPSE_GUARD | CORPSE_PALE_SHOT | CORPSE_SOULBIND))
            != 0
        {
            return true;
        }
    }
    false
}

/// Strictly side-neutral corpse denial feature in `[0, 1]` for corpse tokens (col 51).
#[inline]
pub(super) fn corpse_denial_feat(pub_s: &FlatBattleState, tile: usize) -> f32 {
    if !battle_has_corpse_mechanics(pub_s) || tile >= pub_s.map.n_tiles || pub_s.corpse_tile[tile] == 0 {
        return 0.0;
    }
    let cf = pub_s.corpse_tile[tile];
    let mut v = if (cf & CORPSE_SELF_RES) != 0 { 0.55f32 } else { 0.20f32 };
    if (cf & CORPSE_HIGH_WEP) != 0 {
        v += 0.45f32;
    }
    if pub_s.occ_actor[tile] >= 0 {
        v *= 0.25f32;
    }
    v.clamp(0.0, 1.0)
}

/// Populate Gen 84 strictly public, 100% perspective-symmetric entity columns `46..54` from `pub_s`:
///   46: `can_charge_or_linebreaker_next_turn`
///   47: `is_spearwall_or_indomitable_or_brace`
///   48: `is_berserker_or_rage_stack_norm`
///   49: `shield_durability_norm`
///   50: `self_res_undead_threat`
///   51: `corpse_denial_value` (camping or adjacent to high-value uncamped corpse)
///   52: `ally_flank_support_count_norm`
///   53: `incoming_charge_threat_count_norm`
#[inline]
pub(super) fn fill_gen84_public_cols(pub_s: &FlatBattleState, uid: usize, dst8: &mut [f32]) {
    let a = &pub_s.actors[uid];
    let mobile = !a.is_rooted() && !a.is_stunned() && a.morale != MORALE_FLEEING;
    let has_chg_lb = (a.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER)) != 0
        || (a.skills & SK_JUGGERNAUT_CHARGE) != 0;
    let mut foe_in_chg_r = false;
    let mut incoming_chargers = 0i32;
    if a.tile >= 0 {
        for oi in 0..pub_s.n_actors {
            let o = &pub_s.actors[oi];
            if !o.alive() || o.non_combatant() || o.tile < 0 || o.side == a.side {
                continue;
            }
            let d = pub_s.map.tile_dist(a.tile, o.tile);
            if has_chg_lb && d >= 1 && d <= 5 {
                foe_in_chg_r = true;
            }
            if d >= 2
                && d <= 4
                && !o.is_rooted()
                && !o.is_stunned()
                && o.morale != MORALE_FLEEING
                && ((o.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER)) != 0
                    || (o.skills & SK_JUGGERNAUT_CHARGE) != 0)
            {
                incoming_chargers += 1;
            }
        }
    }

    let col46 = if has_chg_lb && mobile && a.fat < a.fat_max.saturating_sub(12) {
        if foe_in_chg_r { 1.0 } else { 0.5 }
    } else {
        0.0
    };
    let col47 = if (a.effects & EFF_SPEARWALL) != 0 {
        1.0
    } else if (a.effects & EFF_INDOMITABLE) != 0 {
        0.75
    } else if (a.skills & (SK_SPEARWALL | SK_INDOMITABLE)) != 0 && a.ap >= 4 {
        0.35
    } else {
        0.0
    };
    let col48 = if a.berserk_rage_stacks > 0 {
        ((a.berserk_rage_stacks as f32) / 5.0).clamp(0.25, 1.0)
    } else if (a.flags2 & FL2_IS_ORC_BERSERKER) != 0 || (a.effects & EFF_BERSERKER_RAGE) != 0 {
        0.25
    } else if (a.perks & PERK_BERSERK) != 0 && a.is_2h() {
        0.15
    } else {
        0.0
    };
    let col49 = if a.has_shield() {
        (a.sh_cond as f32 / 64.0).clamp(0.05, 1.5)
    } else {
        0.0
    };
    let col50 = if (a.flags & FL_IS_ZOMBIE) != 0 && (a.flags2 & FL2_HAS_SELF_RES) == 0 {
        1.0
    } else if a.is_undead() && (a.flags & FL_HVT_CASTER) != 0 {
        0.5
    } else {
        0.0
    };
    let has_corpse_mech = battle_has_corpse_mechanics(pub_s);
    let mut col51 = 0.0f32;
    let mut adj_allies = 0i32;
    if a.tile >= 0 && (a.tile as usize) < pub_s.map.n_tiles {
        let tu = a.tile as usize;
        if has_corpse_mech && pub_s.corpse_tile[tu] != 0 {
            col51 = 1.0;
        }
        for dir in 0..6 {
            let nb = pub_s.map.neighbors[tu][dir];
            if nb < 0 {
                continue;
            }
            let nbu = nb as usize;
            if has_corpse_mech && col51 < 0.5 && pub_s.corpse_tile[nbu] != 0 && pub_s.occ_actor[nbu] < 0 {
                let cf = pub_s.corpse_tile[nbu];
                if (cf & (CORPSE_SELF_RES | CORPSE_HIGH_WEP)) != 0 {
                    col51 = 0.5;
                }
            }
            let ou = pub_s.occ_actor[nbu];
            if ou >= 0 && (ou as usize) < pub_s.n_actors {
                let oa = &pub_s.actors[ou as usize];
                if oa.alive() && !oa.non_combatant() && oa.side == a.side {
                    adj_allies += 1;
                }
            }
        }
    }

    dst8[0] = col46;
    dst8[1] = col47;
    dst8[2] = col48;
    dst8[3] = col49;
    dst8[4] = col50;
    dst8[5] = col51;
    dst8[6] = (adj_allies as f32 / 4.0).clamp(0.0, 1.5);
    dst8[7] = (incoming_chargers as f32 / 3.0).clamp(0.0, 1.5);
}

/// Populate Gen 88 strictly public, 100% perspective-symmetric entity columns `54..60` from `pub_s` (Table 2.2):
///   54: `stance_riposte_shieldwall_hook`
///   55: `ranged_loaded_ammo_tempo`
///   56: `unacted_threat_and_aoe_ray_exposure`
///   57: `bleed_impact_shred_vuln`
///   58: `formation_cohesion_and_hill_anchor`
///   59: `hvt_threat_and_catchability`
/// Every comparison strictly checks `o.side == a.side` or `o.side != a.side` (never hardcoded `side == 0`)
/// so `|V(s) + V(swap(s))| == 0.00e+00` holds identically across all 60 columns.
#[inline]
pub(super) fn fill_gen88_public_cols(pub_s: &FlatBattleState, uid: usize, dst6: &mut [f32]) {
    let a = &pub_s.actors[uid];
    let my_side = a.side;
    let a_tile = a.tile;
    let valid_tile = a_tile >= 0 && (a_tile as usize) < pub_s.map.n_tiles;

    // col 54: stance_riposte_shieldwall_hook
    let free_en_garde = (a.perks2 & PERK2_EN_GARDE) != 0
        && a.is_2h()
        && (a.flags2 & FL2_HAS_SWORD_WEP) != 0
        && a.is_turn_done != 0;
    let mut col54 = if (a.effects & EFF_RIPOSTE) != 0 || free_en_garde { 1.0f32 } else { 0.0f32 };
    if (a.effects & EFF_SHIELDWALL) != 0 {
        let mut linked_sw = false;
        if valid_tile {
            for dir in 0..6 {
                let nb = pub_s.map.neighbors[a_tile as usize][dir];
                if nb >= 0 {
                    let ou = pub_s.occ_actor[nb as usize];
                    if ou >= 0 && (ou as usize) < pub_s.n_actors {
                        let oa = &pub_s.actors[ou as usize];
                        if oa.alive() && !oa.non_combatant() && oa.side == my_side && (oa.effects & EFF_SHIELDWALL) != 0 {
                            linked_sw = true;
                            break;
                        }
                    }
                }
            }
        }
        col54 += if linked_sw { 1.0 } else { 0.5 };
    }
    let duo_active = (a.perks2 & PERK2_DYNAMIC_DUO) != 0 && a.duo_partner_uid >= 0;
    if (a.effects2 & (EFF2_BEARDED_BLADE | EFF2_FOLLOW_UP)) != 0 || duo_active {
        col54 += 0.35;
    }
    if a.retribution_stacks > 0 {
        col54 += 0.25 * (a.retribution_stacks as f32).min(4.0);
    }
    if a.cmd_link_count >= 7 && a.cmd_share_used == 0 {
        col54 += 0.40;
    }
    if (a.effects & EFF_HOOKED_SHIELD) != 0 || (a.effects2 & EFF2_TAUNTED) != 0 {
        col54 -= 0.50;
    }
    col54 = col54.clamp(-1.5, 2.5);

    // col 55: ranged_loaded_ammo_tempo
    let col55 = if a.is_ranged() {
        let ammo_frac = if a.ammo_max > 0 {
            (a.ammo as f32 / a.ammo_max as f32).clamp(0.0, 1.0)
        } else if a.ammo > 0 {
            (a.ammo as f32 / 10.0).clamp(0.0, 1.0)
        } else {
            0.0
        };
        let loaded_base = if (a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0 {
            if (a.flags & FL_IS_LOADED) != 0 { 1.0 } else { 0.0 }
        } else {
            0.75
        };
        let ta_b = if (a.effects & EFF_TAKE_AIM) != 0 { 0.25 } else { 0.0 };
        let sb_b = if (a.perks & PERK_STEADY_BRACE) != 0 && (a.effects2 & EFF2_STEADY_BRACE_BROKEN) == 0 {
            0.25
        } else {
            0.0
        };
        (loaded_base * ammo_frac + ta_b + sb_b).clamp(0.0, 1.5)
    } else {
        0.0
    };

    // col 56: unacted_threat_and_aoe_ray_exposure
    let mut unacted_cnt = 0.0f32;
    let mut aoe_ray = 0.0f32;
    let mut fire_pen = 0.0f32;
    if valid_tile {
        if a.exposed_to_tile_fire()
            && (a_tile as usize) < pub_s.fire_tile_turns.len()
            && pub_s.fire_tile_turns[a_tile as usize] > 0
        {
            fire_pen = 0.60;
        }
        for oi in 0..pub_s.n_actors {
            let o = &pub_s.actors[oi];
            if !o.alive() || o.non_combatant() || o.tile < 0 || o.side == my_side {
                continue;
            }
            if o.is_turn_done != 0 || o.is_stunned() || o.morale == MORALE_FLEEING || o.is_ranged() || !o.same_layer(a) {
                continue;
            }
            let d = pub_s.map.tile_dist(a_tile, o.tile);
            let step_r = if o.is_rooted() {
                0
            } else {
                ((o.ap - o.pri_ap as i16).max(0) / 2).clamp(0, 3) as i32
            };
            let threat_r = (o.pri_max_r as i32).max(1) + step_r;
            if d <= threat_r {
                unacted_cnt += 1.0;
            }
            if d <= 3 && o.is_2h() && (o.skills & (SK_AOE_SPLIT | SK_AOE_SWEEP | SK_AOE_THRESH_REAP)) != 0 {
                // Check if another same-side ally adjacent to `a` is also within 2 hexes of this 2H AoE threat
                for dir in 0..6 {
                    let nb = pub_s.map.neighbors[a_tile as usize][dir];
                    if nb < 0 { continue; }
                    let ou = pub_s.occ_actor[nb as usize];
                    if ou >= 0 && (ou as usize) < pub_s.n_actors && (ou as usize) != uid {
                        let oa = &pub_s.actors[ou as usize];
                        if oa.alive() && !oa.non_combatant() && oa.side == my_side && oa.same_layer(a) && pub_s.map.tile_dist(nb, o.tile) <= 2 {
                            aoe_ray += 0.35;
                            break;
                        }
                    }
                }
            }
        }
    }
    let col56 = ((unacted_cnt / 4.0) + aoe_ray.min(1.0) + fire_pen).clamp(0.0, 2.5);

    // col 57: bleed_impact_shred_vuln
    let bleed_v = if a.bleed_stacks > 0 || a.bleed_turns > 0 {
        let per_st = if (a.perks2 & PERK2_BLEEDER) != 0 { 10.0f32 } else { 5.0f32 };
        ((a.bleed_stacks.max(1) as f32) * per_st / 15.0).min(1.0)
    } else {
        0.0
    };
    let di_v = if (a.effects & EFF_DEEP_IMPACT) != 0 {
        let di_mult = (a.deep_impact_pct.clamp(1, 100) as f32) * 0.01;
        ((1.0 - di_mult) * 2.0).clamp(0.0, 1.0)
    } else {
        0.0
    };
    let sp_v = ((a.spider_poison_stacks as f32) * 5.0 / 25.0).min(0.8);
    let fas_v = ((a.from_all_sides_stacks as f32) * 5.0 / 25.0).min(0.8);
    let mut deb_v = 0.0f32;
    if (a.effects2 & EFF2_GRAVE_CHILL) != 0 || a.grave_chill_turns > 0 { deb_v += 0.35; }
    if (a.effects2 & EFF2_SHELLSHOCKED) != 0 || a.shellshocked_turns > 0 { deb_v += 0.35; }
    if (a.effects2 & EFF2_SANGUINE_CURSE) != 0 || a.sanguine_turns > 0 { deb_v += 0.35; }
    if a.dismantled_head > 0 || a.dismantled_body > 0 { deb_v += 0.30; }
    if (a.effects2 & EFF2_WORN_DOWN) != 0 { deb_v += 0.30; }
    if (a.effects & EFF_DENTED_ARMOR) != 0 { deb_v += 0.25; }
    if (a.effects & EFF_CURSED) != 0 || a.curse_turns > 0 { deb_v += 0.25; }
    if a.exploit_mask != 0 || a.head_hunter_ready > 0 { deb_v += 0.25; }
    let col57 = (bleed_v + di_v + sp_v + fas_v + deb_v).clamp(0.0, 2.5);

    // col 58: formation_cohesion_and_hill_anchor (strictly own-side melee core centroid & connected high ground)
    let mut col58 = 0.0f32;
    if valid_tile {
        let mut mx_s = 0.0f32;
        let mut my_s = 0.0f32;
        let mut m_cnt = 0.0f32;
        let mut ax_s = 0.0f32;
        let mut ay_s = 0.0f32;
        let mut a_cnt = 0.0f32;
        let mut hg_near = 0i32;
        for oi in 0..pub_s.n_actors {
            let o = &pub_s.actors[oi];
            if !o.alive() || o.non_combatant() || o.tile < 0 || o.side != my_side {
                continue;
            }
            let ox = pub_s.map.pos_x[o.tile as usize] as f32;
            let oy = pub_s.map.pos_y[o.tile as usize] as f32;
            ax_s += ox;
            ay_s += oy;
            a_cnt += 1.0;
            if !o.is_ranged() && o.morale != MORALE_FLEEING {
                mx_s += ox;
                my_s += oy;
                m_cnt += 1.0;
            }
            if oi != uid && pub_s.map.levels[o.tile as usize] >= 1 && pub_s.map.tile_dist(a_tile, o.tile) <= 2 {
                hg_near += 1;
            }
        }
        let (cx, cy) = if m_cnt > 0.0 {
            (mx_s / m_cnt, my_s / m_cnt)
        } else if a_cnt > 0.0 {
            (ax_s / a_cnt, ay_s / a_cnt)
        } else {
            (pub_s.map.pos_x[a_tile as usize] as f32, pub_s.map.pos_y[a_tile as usize] as f32)
        };
        let dx = (pub_s.map.pos_x[a_tile as usize] as f32 - cx).abs();
        let dy = (pub_s.map.pos_y[a_tile as usize] as f32 - cy).abs();
        let d_cent = dx.max(dy) + 0.5 * dx.min(dy);
        if d_cent <= 3.0 {
            col58 += 0.50 * (1.0 - d_cent / 4.0);
        } else if d_cent > 4.0 {
            col58 -= 0.25 * (d_cent - 4.0).min(4.0);
        }
        if pub_s.map.levels[a_tile as usize] >= 1 {
            if hg_near >= 1 {
                col58 += 0.25 * (hg_near as f32).min(3.0);
            } else if d_cent > 4.0 {
                col58 -= 0.35;
            }
        }
    }
    col58 = col58.clamp(-1.5, 1.5);

    // col 59: hvt_threat_and_catchability
    let mut hvt_w = 0.0f32;
    if a.is_2h() && !a.has_shield() && !a.is_ranged() {
        hvt_w += 0.55;
    }
    if ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0) && (a.flags & FL_IS_LOADED) != 0 {
        hvt_w += 0.60;
    } else if a.is_ranged() {
        hvt_w += 0.35;
    }
    if (a.flags & FL_HVT_CASTER) != 0 || a.is_chief() {
        hvt_w += 0.70;
    }
    if (a.flags & FL_HVT_ELITE) != 0 {
        hvt_w += 0.40;
    }
    let mut catch_cnt = 0.0f32;
    if valid_tile && hvt_w > 0.0 {
        for oi in 0..pub_s.n_actors {
            let o = &pub_s.actors[oi];
            if !o.alive() || o.non_combatant() || o.tile < 0 || o.side == my_side || o.morale == MORALE_FLEEING || o.is_stunned() {
                continue;
            }
            let d = pub_s.map.tile_dist(a_tile, o.tile);
            if o.is_ranged() {
                if d <= (o.pri_max_r as i32) + 1 && has_los(&pub_s.map, o.tile, a_tile) {
                    catch_cnt += 0.65;
                }
            } else {
                let max_step = if o.is_rooted() { 0 } else { 4 };
                if d <= (o.pri_max_r as i32) + 2 {
                    catch_cnt += 1.0;
                } else if a.morale != MORALE_FLEEING && d <= (o.pri_max_r as i32) + max_step {
                    catch_cnt += 0.45;
                }
            }
        }
    }
    let catch_factor = (catch_cnt / 2.5).clamp(0.0, 1.0);
    let col59 = (hvt_w * catch_factor).clamp(0.0, 2.0);

    dst6[0] = col54;
    dst6[1] = col55;
    dst6[2] = col56;
    dst6[3] = col57;
    dst6[4] = col58;
    dst6[5] = col59;
}

/// Raw tile fire + miasma duration normalized to `[0.0, 1.5]` (terrain token & actor-agnostic).
#[inline]
pub(super) fn raw_tile_hazard_norm(
    n_tiles: usize,
    fire_tile_turns: &[u8; MAX_TILES],
    miasma: &[(i16, u8, i16)],
    tile: i16,
) -> f32 {
    if tile < 0 || (tile as usize) >= n_tiles {
        return 0.0;
    }
    let tu = tile as usize;
    let fire = (fire_tile_turns[tu] as f32) / 3.0;
    let mias = miasma
        .iter()
        .filter(|&&(mt, tr, _)| mt == tile && tr > 0)
        .map(|&(_, tr, _)| tr)
        .max()
        .unwrap_or(0) as f32
        / 3.0;
    (fire + mias).clamp(0.0, 1.5)
}

/// Actor-specific effective fire + miasma hazard duration at `tile` normalized to `[0.0, 1.5]` (`flip_perspective`-invariant).
#[inline]
pub(super) fn actor_tile_hazard_norm(
    a: &FlatActor,
    n_tiles: usize,
    fire_tile_turns: &[u8; MAX_TILES],
    miasma: &[(i16, u8, i16)],
    tile: i16,
) -> f32 {
    actor_tile_hazard_on_layer(a, n_tiles, fire_tile_turns, miasma, tile, a.is_airborne())
}

/// Landing and takeoff may change only the layer, without changing the hex.
#[inline]
pub(super) fn actor_tile_hazard_on_layer(
    a: &FlatActor,
    n_tiles: usize,
    fire_tile_turns: &[u8; MAX_TILES],
    miasma: &[(i16, u8, i16)],
    tile: i16,
    airborne: bool,
) -> f32 {
    if airborne || tile < 0 || (tile as usize) >= n_tiles {
        return 0.0;
    }
    let tu = tile as usize;
    let fire = if a.susceptible_to_tile_fire() {
        (fire_tile_turns[tu] as f32) / 3.0
    } else {
        0.0
    };
    let mias = if !miasma.is_empty() && a.susceptible_to_miasma() {
        miasma
            .iter()
            .filter(|&&(mt, tr, ex)| mt == tile && tr > 0 && ex != i16::from(a.faction))
            .map(|&(_, tr, _)| tr)
            .max()
            .unwrap_or(0) as f32
            / 3.0
    } else {
        0.0
    };
    (fire + mias).clamp(0.0, 1.5)
}

/// Precompute board-wide true BFS melee pin pressure `(reach_unacted_melee, reach_acted_melee)` once per board (`pub_s`).
/// Strictly side-relative (`m.side != v.side`) and 100% invariant under `b.flip_perspective()`.
pub(super) fn compute_board_melee_pin_pressure(pub_s: &FlatBattleState) -> ([u8; MAX_ACTORS], [u8; MAX_ACTORS]) {
    let mut reach_unacted = [0u8; MAX_ACTORS];
    let mut reach_acted = [0u8; MAX_ACTORS];
    let na = pub_s.n_actors.min(MAX_ACTORS);
    for mi in 0..na {
        let m = &pub_s.actors[mi];
        if !m.alive() || m.non_combatant() || m.tile < 0 || m.is_ranged() || m.is_stunned() || m.morale == MORALE_FLEEING {
            continue;
        }
        if m.disarm_turns > 0
            && !m.has_skill_slot(SSID_PALE_HEAVY_STOMP)
            && !m.has_skill_slot(SSID_ZOMBIE_ORC_BITE)
        {
            continue;
        }
        let atk_ap = (m.pri_ap as i16).clamp(3, 6);
        let unacted = m.is_turn_done == 0;
        let walk_ap = if unacted {
            (m.ap - atk_ap).max(0)
        } else {
            (m.ap_max.max(7) - atk_ap).clamp(0, 5)
        };
        let zoc_m = crate::hex::zoc_count_at_layer(pub_s, m.tile, m.side, m.is_airborne());
        let rg_opt = if !m.is_rooted() && walk_ap >= 2 && zoc_m == 0 {
            Some(compute_reachable(pub_s, mi, walk_ap))
        } else {
            None
        };
        let m_lvl = pub_s.map.levels[m.tile as usize];
        for vi in 0..na {
            let v = &pub_s.actors[vi];
            if !v.alive() || v.non_combatant() || v.tile < 0 || v.side == m.side || !v.same_layer(m) {
                continue;
            }
            let v_lvl = pub_s.map.levels[v.tile as usize];
            let adj_now = pub_s.map.tile_dist(m.tile, v.tile) == 1
                && (m.is_airborne() || (m_lvl - v_lvl).abs() <= 1)
                && (!unacted || m.ap >= atk_ap);
            let mut can_reach = adj_now;
            if !can_reach {
                if let Some(ref rg) = rg_opt {
                    for dir in 0..6 {
                        let nb = pub_s.map.neighbors[v.tile as usize][dir];
                        if nb >= 0 {
                            let nbu = nb as usize;
                            if rg.best_ap[nbu] <= walk_ap && (m.is_airborne() || (pub_s.map.levels[nbu] - v_lvl).abs() <= 1) {
                                can_reach = true;
                                break;
                            }
                        }
                    }
                }
            }
            if can_reach {
                if unacted {
                    reach_unacted[vi] = reach_unacted[vi].saturating_add(1);
                } else {
                    reach_acted[vi] = reach_acted[vi].saturating_add(1);
                }
            }
        }
    }
    (reach_unacted, reach_acted)
}

/// Zero-copy `PublicBoardView` mirror of `compute_board_melee_pin_pressure` (zero FoW leak, bit-identical to `pub_s`).
pub(super) fn compute_board_melee_pin_pressure_view(view: &PublicBoardView<'_>) -> ([u8; MAX_ACTORS], [u8; MAX_ACTORS]) {
    let mut reach_unacted = [0u8; MAX_ACTORS];
    let mut reach_acted = [0u8; MAX_ACTORS];
    let raw = view.raw;
    let na = raw.n_actors.min(MAX_ACTORS);
    for mi in 0..na {
        if !view.is_actor_visible(mi) {
            continue;
        }
        let m = &raw.actors[mi];
        if m.tile < 0 || m.is_ranged() || m.is_stunned() || m.morale == MORALE_FLEEING {
            continue;
        }
        if m.disarm_turns > 0
            && !m.has_skill_slot(SSID_PALE_HEAVY_STOMP)
            && !m.has_skill_slot(SSID_ZOMBIE_ORC_BITE)
        {
            continue;
        }
        let atk_ap = (m.pri_ap as i16).clamp(3, 6);
        let unacted = m.is_turn_done == 0;
        let walk_ap = if unacted {
            (m.ap - atk_ap).max(0)
        } else {
            (m.ap_max.max(7) - atk_ap).clamp(0, 5)
        };
        // A step costs at least one AP, including light flight and all
        // stacked discounts. Delay pathfinding until a same-layer target
        // could possibly be reached. The explicit clone path is the oracle.
        let mobile = walk_ap >= 2 && !m.is_rooted()
            && view.zoc_count_at_layer(m.tile, m.side, m.is_airborne()) == 0;
        let mut grid = None;
        let m_lvl = raw.map.levels[m.tile as usize];
        for vi in 0..na {
            if !view.is_actor_visible(vi) {
                continue;
            }
            let v = &raw.actors[vi];
            if v.tile < 0 || v.side == m.side || !v.same_layer(m) {
                continue;
            }
            let v_lvl = raw.map.levels[v.tile as usize];
            let distance = raw.map.tile_dist(m.tile, v.tile);
            let mut can_reach = distance == 1
                && (m.is_airborne() || (m_lvl - v_lvl).abs() <= 1)
                && (!unacted || m.ap >= atk_ap);
            if !can_reach && mobile && distance <= i32::from(walk_ap) + 1 {
                let rg = grid.get_or_insert_with(|| compute_reachable_view(view, mi, walk_ap));
                for &nb in &raw.map.neighbors[v.tile as usize] {
                    if nb < 0 { continue; }
                    let nbu = nb as usize;
                    if rg.best_ap[nbu] <= walk_ap
                        && (m.is_airborne() || (raw.map.levels[nbu] - v_lvl).abs() <= 1)
                    {
                        can_reach = true;
                        break;
                    }
                }
            }
            if can_reach {
                if unacted {
                    reach_unacted[vi] = reach_unacted[vi].saturating_add(1);
                } else {
                    reach_acted[vi] = reach_acted[vi].saturating_add(1);
                }
            }
        }
    }
    (reach_unacted, reach_acted)
}

/// Purely intrinsic helper computing Gen 90 entity cols `60, 61, 63, 64, 67` for living actor `a` (100% perspective-symmetric).
#[inline]
fn fill_gen90_actor_intrinsic_cols(a: &FlatActor) -> (f32, f32, f32, f32, f32) {
    let col60 = if a.is_uc_deathless() {
        ((a.fat_max as i32 - a.fat as i32).max(0) as f32 / 120.0).clamp(0.0, 2.0)
    } else if !a.uses_fatigue() {
        1.5
    } else {
        ((a.fat_max as i32 - a.fat as i32).max(0) as f32 / 80.0).clamp(0.0, 2.0)
    };
    let col61 = if a.is_uc_deathless() {
        (0.25
            + (a.uc_mummy_wraps_armor() as f32 / 620.0) * 0.75
            + 0.15 * ((a.uc_soul_charges.min(3) as f32) / 3.0))
            .clamp(0.0, 1.25)
    } else {
        0.0
    };
    let base_unbaked = a.stat_initiative();
    let fat_gain = if a.is_uc_deathless() || !a.uses_fatigue() {
        0.0
    } else {
        let rec = (a.fat - (a.fat - a.fat_rec.max(0)).max(0)).max(0) as f32;
        rec * a.fatigue_to_initiative()
    };
    let mut next_init = base_unbaked + fat_gain;
    if a.wait_spent != 0 && (a.perks & PERK_RELENTLESS) == 0 && next_init > 0.0 {
        next_init *= 0.75;
    }
    let col63 = (next_init + 50.0).clamp(0.0, 250.0) / 200.0;

    let mut col64 = 0.0f32;
    let qh_ready = ((a.perks & PERK_QUICK_HANDS) != 0 && a.quick_hands_spent == 0)
        || (a.cmd_link_count >= 3 && a.cmd_swap_spent == 0);
    if qh_ready {
        col64 += 0.35;
    }
    if (a.flags & FL_BAG_WHIP) != 0 && a.disarm_turns == 0 {
        let (sw, ap, fat) = a.bag_disarm_ap_fat();
        if a.ap >= sw + ap && a.can_afford_skill_fat(fat) {
            col64 += 0.35;
        }
    }
    if (a.flags & FL_BAG_NET) != 0 {
        let (sw, ap, fat) = a.bag_net_ap_fat();
        if a.ap >= sw + ap && a.can_afford_skill_fat(fat) {
            col64 += 0.30;
        }
    }
    let nbw = (a.n_bag_weapons as usize).min(MAX_BAG_WEAPON_SLOTS);
    let has_bag_ranged_or_bomb = a.bag_bomb_mask != 0
        || if nbw > 0 {
            a.bag_weapons[..nbw].iter().any(|bw| {
                (bw.kind == BAG_WEP_THROWING && bw.ammo > 0)
                    || (bw.kind == BAG_WEP_HANDGONNE && (bw.flags & BAG_FL_LOADED) != 0)
                    || ((bw.flags & BAG_FL_RANGED) != 0 && bw.ammo > 0)
            })
        } else {
            (a.flags & FL_BAG_JAVELIN) != 0 || (a.flags2 & (FL2_BAG_THROW_AXE | FL2_BAG_HANDGONNE)) != 0
        };
    if has_bag_ranged_or_bomb {
        col64 += 0.35;
    }
    let has_bag_reach2 = (a.flags & FL_BAG_POLEARM) != 0
        || a.bag_weapons[..nbw]
            .iter()
            .any(|bw| bw.kind == BAG_WEP_REACH_2H || (bw.max_r >= 2 && (bw.flags & BAG_FL_RANGED) == 0));
    if has_bag_reach2 {
        col64 += 0.15;
    }
    col64 = col64.clamp(0.0, 1.5);

    let col67 = (((a.body_arm.max(0) as i32 + a.head_arm.max(0) as i32) as f32) / 450.0).clamp(0.0, 1.5);
    (col60, col61, col63, col64, col67)
}

/// Fill Gen 90 Block 2 symmetric public entity columns `60..68` on `pub_s` (bit-exact with `fill_gen90_public_cols_view`).
pub(super) fn fill_gen90_public_cols(
    pub_s: &FlatBattleState,
    uid: usize,
    reach_unacted: &[u8; MAX_ACTORS],
    reach_acted: &[u8; MAX_ACTORS],
    dst8: &mut [f32],
) {
    let a = &pub_s.actors[uid];
    let (col60, col61, col63, col64, col67) = fill_gen90_actor_intrinsic_cols(a);
    let col62 = actor_tile_hazard_norm(a, pub_s.map.n_tiles, &pub_s.fire_tile_turns, &pub_s.miasma, a.tile);

    let u_pin = reach_unacted[uid.min(MAX_ACTORS - 1)] as f32;
    let a_pin = reach_acted[uid.min(MAX_ACTORS - 1)] as f32;
    let col66 = ((u_pin / 3.0) + 0.5 * (a_pin / 3.0)).clamp(0.0, 1.5);

    let mut col65 = 0.0f32;
    if (a.is_ranged() || (a.flags2 & FL2_HAS_FIREARM) != 0)
        && (a.ammo > 0 || (a.flags & FL_IS_LOADED) != 0)
        && a.tile >= 0
        && zoc_count_at(pub_s, a.tile, a.side) == 0
    {
        let base_r = a.pri_max_r.max(if (a.flags2 & FL2_HAS_FIREARM) != 0 { 3 } else { 4 }) as i32;
        let rmax = base_r + (pub_s.map.levels[a.tile as usize].max(0) as i32);
        let mut clear_lof = 0i32;
        for fi in 0..pub_s.n_actors {
            let fe = &pub_s.actors[fi];
            if !fe.alive() || fe.non_combatant() || fe.side == a.side || fe.tile < 0 {
                continue;
            }
            let d = pub_s.map.tile_dist(a.tile, fe.tile);
            if (1..=rmax).contains(&d)
                && has_los(&pub_s.map, a.tile, fe.tile)
                && find_ranged_cover_blocker_from(pub_s, uid, a.tile, fi).is_none()
            {
                clear_lof += 1;
                if clear_lof >= 3 {
                    break;
                }
            }
        }
        let mut adj_eng_ally = false;
        if reach_unacted[uid.min(MAX_ACTORS - 1)] == 0 {
            for dir in 0..6 {
                let nb = pub_s.map.neighbors[a.tile as usize][dir];
                if nb >= 0 && pub_s.occ_actor[nb as usize] >= 0 {
                    let au = pub_s.occ_actor[nb as usize] as usize;
                    if au != uid && au < pub_s.n_actors {
                        let al = &pub_s.actors[au];
                        if al.alive()
                            && !al.non_combatant()
                            && al.side == a.side
                            && zoc_count_at(pub_s, al.tile, al.side) > 0
                        {
                            adj_eng_ally = true;
                            break;
                        }
                    }
                }
            }
        }
        col65 = (0.50 * ((clear_lof.min(3) as f32) / 3.0) + if adj_eng_ally { 0.50 } else { 0.0 }).clamp(0.0, 1.0);
    }

    dst8[0] = col60;
    dst8[1] = col61;
    dst8[2] = col62;
    dst8[3] = col63;
    dst8[4] = col64;
    dst8[5] = col65;
    dst8[6] = col66;
    dst8[7] = col67;
}

/// Zero-copy `PublicBoardView` mirror of `fill_gen90_public_cols` (zero FoW leak, bit-exact with `pub_s`).
pub(super) fn fill_gen90_public_cols_view(
    view: &PublicBoardView<'_>,
    uid: usize,
    reach_unacted: &[u8; MAX_ACTORS],
    reach_acted: &[u8; MAX_ACTORS],
    dst8: &mut [f32],
) {
    let raw = view.raw;
    let a = &raw.actors[uid];
    let (col60, col61, col63, col64, col67) = fill_gen90_actor_intrinsic_cols(a);
    let col62 = actor_tile_hazard_norm(a, raw.map.n_tiles, &raw.fire_tile_turns, &raw.miasma, a.tile);

    let u_pin = reach_unacted[uid.min(MAX_ACTORS - 1)] as f32;
    let a_pin = reach_acted[uid.min(MAX_ACTORS - 1)] as f32;
    let col66 = ((u_pin / 3.0) + 0.5 * (a_pin / 3.0)).clamp(0.0, 1.5);

    let mut col65 = 0.0f32;
    if (a.is_ranged() || (a.flags2 & FL2_HAS_FIREARM) != 0)
        && (a.ammo > 0 || (a.flags & FL_IS_LOADED) != 0)
        && a.tile >= 0
        && view.zoc_count_at(a.tile, a.side) == 0
    {
        let base_r = a.pri_max_r.max(if (a.flags2 & FL2_HAS_FIREARM) != 0 { 3 } else { 4 }) as i32;
        let rmax = base_r + (raw.map.levels[a.tile as usize].max(0) as i32);
        let mut clear_lof = 0i32;
        for fi in 0..raw.n_actors {
            if !view.is_actor_visible(fi) {
                continue;
            }
            let fe = &raw.actors[fi];
            if fe.side == a.side || fe.tile < 0 {
                continue;
            }
            let d = raw.map.tile_dist(a.tile, fe.tile);
            if (1..=rmax).contains(&d)
                && has_los(&raw.map, a.tile, fe.tile)
                && find_ranged_cover_blocker_from_view(view, uid, a.tile, fi).is_none()
            {
                clear_lof += 1;
                if clear_lof >= 3 {
                    break;
                }
            }
        }
        let mut adj_eng_ally = false;
        if reach_unacted[uid.min(MAX_ACTORS - 1)] == 0 {
            for dir in 0..6 {
                let nb = raw.map.neighbors[a.tile as usize][dir];
                if nb >= 0 {
                    let occ = view.occ_actor_at(nb as usize);
                    if occ >= 0 {
                        let au = occ as usize;
                        if au != uid && view.is_actor_visible(au) {
                            let al = &raw.actors[au];
                            if al.side == a.side && view.zoc_count_at(al.tile, al.side) > 0 {
                                adj_eng_ally = true;
                                break;
                            }
                        }
                    }
                }
            }
        }
        col65 = (0.50 * ((clear_lof.min(3) as f32) / 3.0) + if adj_eng_ally { 0.50 } else { 0.0 }).clamp(0.0, 1.0);
    }

    dst8[0] = col60;
    dst8[1] = col61;
    dst8[2] = col62;
    dst8[3] = col63;
    dst8[4] = col64;
    dst8[5] = col65;
    dst8[6] = col66;
    dst8[7] = col67;
}

/// Zero-copy `PublicBoardView` mirror of `compute_public_turn_order_rel` (bit-for-bit identical!).
pub fn compute_public_turn_order_rel_view(view: &PublicBoardView<'_>) -> [f32; MAX_ACTORS] {
    let raw = view.raw;
    let mut out = [0.0f32; MAX_ACTORS];
    let mut ordered: Vec<usize> = Vec::with_capacity(raw.n_actors);
    let mut in_list = [false; MAX_ACTORS];

    let tile_key = |u: usize| -> (i16, i16) {
        if u < raw.n_actors && !view.is_stripped_enemy(u) {
            let t = raw.actors[u].tile;
            if t >= 0 && (t as usize) < raw.map.n_tiles {
                return (raw.map.pos_x[t as usize], raw.map.pos_y[t as usize]);
            }
        }
        (i16::MAX, i16::MAX)
    };

    if view.has_visible_tq || view.active_uid >= 0 {
        for qi in raw.tq_head..raw.tq_tail {
            let u = raw.turn_queue[qi] as usize;
            if u < raw.n_actors && view.is_alive_public(u) {
                in_list[u] = true;
            }
        }
        if view.active_uid >= 0 {
            let au = view.active_uid as usize;
            if au < raw.n_actors && !in_list[au] && view.is_actor_visible(au) {
                let a = &raw.actors[au];
                if a.is_turn_done == 0 && !a.is_stunned() {
                    ordered.push(au);
                    in_list[au] = true;
                }
            }
        }
        let mut active_now: Vec<(f32, (i16, i16), usize)> = Vec::new();
        for i in 0..raw.n_actors {
            if !in_list[i] && view.is_actor_visible(i) {
                let a = &raw.actors[i];
                if a.is_turn_done == 0
                    && !a.is_stunned()
                    && a.morale != MORALE_FLEEING
                    && (a.ap >= 4 || a.can_second_wind_wait())
                {
                    active_now.push((a.effective_initiative(), tile_key(i), i));
                }
            }
        }
        active_now.sort_by(|x, y| {
            y.0.partial_cmp(&x.0)
                .unwrap_or(std::cmp::Ordering::Equal)
                .then(x.1.cmp(&y.1))
                .then(x.2.cmp(&y.2))
        });
        for (_, _, u) in active_now {
            ordered.push(u);
        }
        for qi in raw.tq_head..raw.tq_tail {
            let u = raw.turn_queue[qi] as usize;
            if u < raw.n_actors && view.is_actor_visible(u) {
                let a = &raw.actors[u];
                if a.is_turn_done == 0 && !a.is_stunned() && a.morale != MORALE_FLEEING {
                    ordered.push(u);
                }
            }
        }
    } else {
        let mut fallback: Vec<(u8, f32, (i16, i16), usize)> = Vec::with_capacity(raw.n_actors);
        for i in 0..raw.n_actors {
            if view.is_actor_visible(i) {
                let a = &raw.actors[i];
                if a.is_turn_done == 0 && !a.is_stunned() && a.morale != MORALE_FLEEING {
                    fallback.push((a.wait_spent, a.effective_initiative(), tile_key(i), i));
                }
            }
        }
        fallback.sort_by(|x, y| {
            x.0.cmp(&y.0)
                .then_with(|| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal))
                .then(x.2.cmp(&y.2))
                .then(x.3.cmp(&y.3))
        });
        for (_, _, _, u) in fallback {
            ordered.push(u);
        }
    }

    let m = ordered.len().max(1) as f32;
    for (rank, &u) in ordered.iter().enumerate() {
        if u < MAX_ACTORS && out[u] == 0.0 {
            out[u] = (1.0 - (rank as f32) / m).clamp(0.0, 1.0);
        }
    }
    out
}

#[inline]
pub(super) fn fill_gen82_synergy_cols_view(view: &PublicBoardView<'_>, uid: usize, turn_rel: f32, dst6: &mut [f32]) {
    let a = &view.raw.actors[uid];
    let not_incap = a.is_turn_done == 0 && !a.is_stunned() && a.morale != MORALE_FLEEING;
    let can_act = not_incap && (a.ap >= 4 || a.can_second_wind_wait());
    let rem_ap = if not_incap {
        (a.ap as f32 / (a.ap_max.max(9) as f32)).clamp(0.0, 1.5)
    } else {
        0.0
    };
    let has_shred_cc = a.arm_mult >= 1.25
        || (a.flags2 & (FL2_HAS_HAMMER_WEP | FL2_HAS_MACE_WEP | FL2_HAS_FIREARM | FL2_BAG_THROW_AXE)) != 0
        || (a.skills
            & (SK_THROW_NET
                | SK_STUN
                | SK_DISARM
                | SK_SPLIT_SHIELD
                | SK_SHIELD_BASH
                | SK_POCKET_SAND
                | SK_THROW_DIRT
                | SK_HOOK
                | SK_PALE_BANSHEE_WAIL
                | SK_PALE_HORRIFIC_WAIL))
            != 0
        || (a.flags & (FL_BAG_NET | FL_BAG_WHIP)) != 0;
    let ghost_ward_n = (a.pale.ward as f32 / 3.0).clamp(0.0, 1.0);
    let opp_side = 1 - a.side.min(1);
    let is_focus = view.is_side_focus_target(opp_side, uid);
    let is_shaken = !a.is_undead() && (a.morale == MORALE_WAVERING || a.morale == MORALE_BREAKING);

    dst6[0] = turn_rel;
    dst6[1] = if can_act { 1.0 } else { 0.0 };
    dst6[2] = rem_ap;
    dst6[3] = if has_shred_cc { 1.0 } else { 0.0 };
    dst6[4] = ghost_ward_n;
    dst6[5] = if is_shaken || is_focus { 1.0 } else { 0.0 };
}

#[inline]
pub(crate) fn battle_has_corpse_mechanics_view(view: &PublicBoardView<'_>) -> bool {
    let raw = view.raw;
    for i in 0..raw.n_actors {
        if !view.is_alive_public(i) {
            continue;
        }
        let a = &raw.actors[i];
        if a.non_combatant() {
            continue;
        }
        if a.is_undead()
            || a.is_chief()
            || (a.skills
                & (SK_RAISE_UNDEAD
                    | SK_BGP_RAISE
                    | SK_CORPSE_EXP
                    | SK_PALE_SOUL_BIND
                    | SK_PALE_CORPSE_SHOT
                    | SK_SUMMON_ZOMBIE))
                != 0
            || (a.tac_abil_mask & TAC_MON_FEAST) != 0
            || a.has_skill_slot(SSID_GRUESOME_FEAST)
            || a.has_skill_slot(SSID_CRUS_SANCTIFY)
            || a.has_skill_slot(SSID_PALE_SPECIAL)
        {
            return true;
        }
    }
    let mut found_special = false;
    view.for_each_visible_corpse(|t| {
        if (raw.corpse_tile[t]
            & (CORPSE_SELF_RES | CORPSE_GUARD | CORPSE_PALE_SHOT | CORPSE_SOULBIND))
            != 0
        {
            found_special = true;
        }
    });
    found_special
}

#[inline]
pub(super) fn corpse_denial_feat_view(view: &PublicBoardView<'_>, tile: usize, has_corpse_mech: bool) -> f32 {
    if !has_corpse_mech || tile >= view.raw.map.n_tiles {
        return 0.0;
    }
    let cf = view.corpse_tile_at(tile);
    if cf == 0 {
        return 0.0;
    }
    let mut v = if (cf & CORPSE_SELF_RES) != 0 { 0.55f32 } else { 0.20f32 };
    if (cf & CORPSE_HIGH_WEP) != 0 {
        v += 0.45f32;
    }
    if view.occ_actor_at(tile) >= 0 {
        v *= 0.25f32;
    }
    v.clamp(0.0, 1.0)
}

#[inline]
pub(super) fn fill_gen84_public_cols_view(
    view: &PublicBoardView<'_>,
    uid: usize,
    has_corpse_mech: bool,
    dst8: &mut [f32],
) {
    let raw = view.raw;
    let a = &raw.actors[uid];
    let mobile = !a.is_rooted() && !a.is_stunned() && a.morale != MORALE_FLEEING;
    let has_chg_lb = (a.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER)) != 0
        || (a.skills & SK_JUGGERNAUT_CHARGE) != 0;
    let mut foe_in_chg_r = false;
    let mut incoming_chargers = 0i32;
    if a.tile >= 0 {
        for oi in 0..raw.n_actors {
            if !view.is_actor_visible(oi) {
                continue;
            }
            let o = &raw.actors[oi];
            if o.side == a.side {
                continue;
            }
            let d = raw.map.tile_dist(a.tile, o.tile);
            if has_chg_lb && d >= 1 && d <= 5 {
                foe_in_chg_r = true;
            }
            if d >= 2
                && d <= 4
                && !o.is_rooted()
                && !o.is_stunned()
                && o.morale != MORALE_FLEEING
                && ((o.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER)) != 0
                    || (o.skills & SK_JUGGERNAUT_CHARGE) != 0)
            {
                incoming_chargers += 1;
            }
        }
    }

    let col46 = if has_chg_lb && mobile && a.fat < a.fat_max.saturating_sub(12) {
        if foe_in_chg_r { 1.0 } else { 0.5 }
    } else {
        0.0
    };
    let col47 = if (a.effects & EFF_SPEARWALL) != 0 {
        1.0
    } else if (a.effects & EFF_INDOMITABLE) != 0 {
        0.75
    } else if (a.skills & (SK_SPEARWALL | SK_INDOMITABLE)) != 0 && a.ap >= 4 {
        0.35
    } else {
        0.0
    };
    let col48 = if a.berserk_rage_stacks > 0 {
        ((a.berserk_rage_stacks as f32) / 5.0).clamp(0.25, 1.0)
    } else if (a.flags2 & FL2_IS_ORC_BERSERKER) != 0 || (a.effects & EFF_BERSERKER_RAGE) != 0 {
        0.25
    } else if (a.perks & PERK_BERSERK) != 0 && a.is_2h() {
        0.15
    } else {
        0.0
    };
    let col49 = if a.has_shield() {
        (a.sh_cond as f32 / 64.0).clamp(0.05, 1.5)
    } else {
        0.0
    };
    let col50 = if (a.flags & FL_IS_ZOMBIE) != 0 && (a.flags2 & FL2_HAS_SELF_RES) == 0 {
        1.0
    } else if a.is_undead() && (a.flags & FL_HVT_CASTER) != 0 {
        0.5
    } else {
        0.0
    };
    let mut col51 = 0.0f32;
    let mut adj_allies = 0i32;
    if a.tile >= 0 && (a.tile as usize) < raw.map.n_tiles {
        let tu = a.tile as usize;
        if has_corpse_mech && view.corpse_tile_at(tu) != 0 {
            col51 = 1.0;
        }
        for dir in 0..6 {
            let nb = raw.map.neighbors[tu][dir];
            if nb < 0 {
                continue;
            }
            let nbu = nb as usize;
            if has_corpse_mech && col51 < 0.5 && view.corpse_tile_at(nbu) != 0 && view.occ_actor_at(nbu) < 0 {
                let cf = view.corpse_tile_at(nbu);
                if (cf & (CORPSE_SELF_RES | CORPSE_HIGH_WEP)) != 0 {
                    col51 = 0.5;
                }
            }
            let ou = view.occ_actor_at(nbu);
            if ou >= 0 && (ou as usize) < raw.n_actors {
                let oiu = ou as usize;
                let oa = &raw.actors[oiu];
                if view.is_alive_public(oiu) && !oa.non_combatant() && oa.side == a.side {
                    adj_allies += 1;
                }
            }
        }
    }

    dst8[0] = col46;
    dst8[1] = col47;
    dst8[2] = col48;
    dst8[3] = col49;
    dst8[4] = col50;
    dst8[5] = col51;
    dst8[6] = (adj_allies as f32 / 4.0).clamp(0.0, 1.5);
    dst8[7] = (incoming_chargers as f32 / 3.0).clamp(0.0, 1.5);
}

#[inline]
pub(super) fn fill_gen88_public_cols_view(view: &PublicBoardView<'_>, uid: usize, dst6: &mut [f32]) {
    let raw = view.raw;
    let a = &raw.actors[uid];
    let my_side = a.side;
    let a_tile = a.tile;
    let valid_tile = a_tile >= 0 && (a_tile as usize) < raw.map.n_tiles;

    let free_en_garde = (a.perks2 & PERK2_EN_GARDE) != 0
        && a.is_2h()
        && (a.flags2 & FL2_HAS_SWORD_WEP) != 0
        && a.is_turn_done != 0;
    let mut col54 = if (a.effects & EFF_RIPOSTE) != 0 || free_en_garde { 1.0f32 } else { 0.0f32 };
    if (a.effects & EFF_SHIELDWALL) != 0 {
        let mut linked_sw = false;
        if valid_tile {
            for dir in 0..6 {
                let nb = raw.map.neighbors[a_tile as usize][dir];
                if nb >= 0 {
                    let ou = view.occ_actor_at(nb as usize);
                    if ou >= 0 && (ou as usize) < raw.n_actors {
                        let oiu = ou as usize;
                        let oa = &raw.actors[oiu];
                        if view.is_alive_public(oiu) && !oa.non_combatant() && oa.side == my_side && (oa.effects & EFF_SHIELDWALL) != 0 {
                            linked_sw = true;
                            break;
                        }
                    }
                }
            }
        }
        col54 += if linked_sw { 1.0 } else { 0.5 };
    }
    let duo_active = (a.perks2 & PERK2_DYNAMIC_DUO) != 0 && a.duo_partner_uid >= 0;
    if (a.effects2 & (EFF2_BEARDED_BLADE | EFF2_FOLLOW_UP)) != 0 || duo_active {
        col54 += 0.35;
    }
    if a.retribution_stacks > 0 {
        col54 += 0.25 * (a.retribution_stacks as f32).min(4.0);
    }
    if a.cmd_link_count >= 7 && a.cmd_share_used == 0 {
        col54 += 0.40;
    }
    if (a.effects & EFF_HOOKED_SHIELD) != 0 || (a.effects2 & EFF2_TAUNTED) != 0 {
        col54 -= 0.50;
    }
    col54 = col54.clamp(-1.5, 2.5);

    let col55 = if a.is_ranged() {
        let ammo_frac = if a.ammo_max > 0 {
            (a.ammo as f32 / a.ammo_max as f32).clamp(0.0, 1.0)
        } else if a.ammo > 0 {
            (a.ammo as f32 / 10.0).clamp(0.0, 1.0)
        } else {
            0.0
        };
        let loaded_base = if (a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0 {
            if (a.flags & FL_IS_LOADED) != 0 { 1.0 } else { 0.0 }
        } else {
            0.75
        };
        let ta_b = if (a.effects & EFF_TAKE_AIM) != 0 { 0.25 } else { 0.0 };
        let sb_b = if (a.perks & PERK_STEADY_BRACE) != 0 && (a.effects2 & EFF2_STEADY_BRACE_BROKEN) == 0 {
            0.25
        } else {
            0.0
        };
        (loaded_base * ammo_frac + ta_b + sb_b).clamp(0.0, 1.5)
    } else {
        0.0
    };

    let mut unacted_cnt = 0.0f32;
    let mut aoe_ray = 0.0f32;
    let mut fire_pen = 0.0f32;
    if valid_tile {
        if a.exposed_to_tile_fire()
            && (a_tile as usize) < raw.fire_tile_turns.len()
            && raw.fire_tile_turns[a_tile as usize] > 0
        {
            fire_pen = 0.60;
        }
        for oi in 0..raw.n_actors {
            if !view.is_actor_visible(oi) {
                continue;
            }
            let o = &raw.actors[oi];
            if o.side == my_side {
                continue;
            }
            if o.is_turn_done != 0 || o.is_stunned() || o.morale == MORALE_FLEEING || o.is_ranged() || !o.same_layer(a) {
                continue;
            }
            let d = raw.map.tile_dist(a_tile, o.tile);
            let step_r = if o.is_rooted() {
                0
            } else {
                ((o.ap - o.pri_ap as i16).max(0) / 2).clamp(0, 3) as i32
            };
            let threat_r = (o.pri_max_r as i32).max(1) + step_r;
            if d <= threat_r {
                unacted_cnt += 1.0;
            }
            if d <= 3 && o.is_2h() && (o.skills & (SK_AOE_SPLIT | SK_AOE_SWEEP | SK_AOE_THRESH_REAP)) != 0 {
                for dir in 0..6 {
                    let nb = raw.map.neighbors[a_tile as usize][dir];
                    if nb < 0 { continue; }
                    let ou = view.occ_actor_at(nb as usize);
                    if ou >= 0 && (ou as usize) < raw.n_actors && (ou as usize) != uid {
                        let oiu = ou as usize;
                        let oa = &raw.actors[oiu];
                        if view.is_alive_public(oiu) && !oa.non_combatant() && oa.side == my_side && oa.same_layer(a) && raw.map.tile_dist(nb, o.tile) <= 2 {
                            aoe_ray += 0.35;
                            break;
                        }
                    }
                }
            }
        }
    }
    let col56 = ((unacted_cnt / 4.0) + aoe_ray.min(1.0) + fire_pen).clamp(0.0, 2.5);

    let bleed_v = if a.bleed_stacks > 0 || a.bleed_turns > 0 {
        let per_st = if (a.perks2 & PERK2_BLEEDER) != 0 { 10.0f32 } else { 5.0f32 };
        ((a.bleed_stacks.max(1) as f32) * per_st / 15.0).min(1.0)
    } else {
        0.0
    };
    let di_v = if (a.effects & EFF_DEEP_IMPACT) != 0 {
        let di_mult = (a.deep_impact_pct.clamp(1, 100) as f32) * 0.01;
        ((1.0 - di_mult) * 2.0).clamp(0.0, 1.0)
    } else {
        0.0
    };
    let sp_v = ((a.spider_poison_stacks as f32) * 5.0 / 25.0).min(0.8);
    let fas_v = ((a.from_all_sides_stacks as f32) * 5.0 / 25.0).min(0.8);
    let mut deb_v = 0.0f32;
    if (a.effects2 & EFF2_GRAVE_CHILL) != 0 || a.grave_chill_turns > 0 { deb_v += 0.35; }
    if (a.effects2 & EFF2_SHELLSHOCKED) != 0 || a.shellshocked_turns > 0 { deb_v += 0.35; }
    if (a.effects2 & EFF2_SANGUINE_CURSE) != 0 || a.sanguine_turns > 0 { deb_v += 0.35; }
    if a.dismantled_head > 0 || a.dismantled_body > 0 { deb_v += 0.30; }
    if (a.effects2 & EFF2_WORN_DOWN) != 0 { deb_v += 0.30; }
    if (a.effects & EFF_DENTED_ARMOR) != 0 { deb_v += 0.25; }
    if (a.effects & EFF_CURSED) != 0 || a.curse_turns > 0 { deb_v += 0.25; }
    if a.exploit_mask != 0 || a.head_hunter_ready > 0 { deb_v += 0.25; }
    let col57 = (bleed_v + di_v + sp_v + fas_v + deb_v).clamp(0.0, 2.5);

    let mut col58 = 0.0f32;
    if valid_tile {
        let mut mx_s = 0.0f32;
        let mut my_s = 0.0f32;
        let mut m_cnt = 0.0f32;
        let mut ax_s = 0.0f32;
        let mut ay_s = 0.0f32;
        let mut a_cnt = 0.0f32;
        let mut hg_near = 0i32;
        for oi in 0..raw.n_actors {
            if !view.is_actor_visible(oi) {
                continue;
            }
            let o = &raw.actors[oi];
            if o.side != my_side {
                continue;
            }
            let ox = raw.map.pos_x[o.tile as usize] as f32;
            let oy = raw.map.pos_y[o.tile as usize] as f32;
            ax_s += ox;
            ay_s += oy;
            a_cnt += 1.0;
            if !o.is_ranged() && o.morale != MORALE_FLEEING {
                mx_s += ox;
                my_s += oy;
                m_cnt += 1.0;
            }
            if oi != uid && raw.map.levels[o.tile as usize] >= 1 && raw.map.tile_dist(a_tile, o.tile) <= 2 {
                hg_near += 1;
            }
        }
        let (cx, cy) = if m_cnt > 0.0 {
            (mx_s / m_cnt, my_s / m_cnt)
        } else if a_cnt > 0.0 {
            (ax_s / a_cnt, ay_s / a_cnt)
        } else {
            (raw.map.pos_x[a_tile as usize] as f32, raw.map.pos_y[a_tile as usize] as f32)
        };
        let dx = (raw.map.pos_x[a_tile as usize] as f32 - cx).abs();
        let dy = (raw.map.pos_y[a_tile as usize] as f32 - cy).abs();
        let d_cent = dx.max(dy) + 0.5 * dx.min(dy);
        if d_cent <= 3.0 {
            col58 += 0.50 * (1.0 - d_cent / 4.0);
        } else if d_cent > 4.0 {
            col58 -= 0.25 * (d_cent - 4.0).min(4.0);
        }
        if raw.map.levels[a_tile as usize] >= 1 {
            if hg_near >= 1 {
                col58 += 0.25 * (hg_near as f32).min(3.0);
            } else if d_cent > 4.0 {
                col58 -= 0.35;
            }
        }
    }
    col58 = col58.clamp(-1.5, 1.5);

    let mut hvt_w = 0.0f32;
    if a.is_2h() && !a.has_shield() && !a.is_ranged() {
        hvt_w += 0.55;
    }
    if ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0) && (a.flags & FL_IS_LOADED) != 0 {
        hvt_w += 0.60;
    } else if a.is_ranged() {
        hvt_w += 0.35;
    }
    if (a.flags & FL_HVT_CASTER) != 0 || a.is_chief() {
        hvt_w += 0.70;
    }
    if (a.flags & FL_HVT_ELITE) != 0 {
        hvt_w += 0.40;
    }
    let mut catch_cnt = 0.0f32;
    if valid_tile && hvt_w > 0.0 {
        for oi in 0..raw.n_actors {
            if !view.is_actor_visible(oi) {
                continue;
            }
            let o = &raw.actors[oi];
            if o.side == my_side || o.morale == MORALE_FLEEING || o.is_stunned() {
                continue;
            }
            let d = raw.map.tile_dist(a_tile, o.tile);
            if o.is_ranged() {
                if d <= (o.pri_max_r as i32) + 1 && has_los(&raw.map, o.tile, a_tile) {
                    catch_cnt += 0.65;
                }
            } else {
                let max_step = if o.is_rooted() { 0 } else { 4 };
                if d <= (o.pri_max_r as i32) + 2 {
                    catch_cnt += 1.0;
                } else if a.morale != MORALE_FLEEING && d <= (o.pri_max_r as i32) + max_step {
                    catch_cnt += 0.45;
                }
            }
        }
    }
    let catch_factor = (catch_cnt / 2.5).clamp(0.0, 1.0);
    let col59 = (hvt_w * catch_factor).clamp(0.0, 2.0);

    dst6[0] = col54;
    dst6[1] = col55;
    dst6[2] = col56;
    dst6[3] = col57;
    dst6[4] = col58;
    dst6[5] = col59;
}

/// Strictly public, perspective-normalized Entity-Graph + Corpse/Terrain + Candidate feature bundle (Gen 78 v3).
pub struct GraphSample {
    pub ent_feats: Vec<f32>,    // [MAX_NN_ENTITIES * F_ENT]
    pub pair_feats: Vec<f32>,   // [MAX_NN_ENTITIES * MAX_NN_ENTITIES * F_PAIR]
    pub cand_feats: Vec<f32>,   // [MAX_NN_CANDS * F_CAND]
    pub global_feats: Vec<f32>, // [F_GLOBAL]
    pub n_valid_ent: usize,     // Active non-padding token count (1..=64) for dynamic-N ONNX inference!
    pub n_valid_cands: usize,
    pub cands: Vec<CandidateAction>,
}

impl GraphSample {
    /// Pack active `[n_ent, F_ENT]` and `[n_ent, n_ent, F_PAIR]` tightly for dynamic-N ONNX inference.
    pub fn pack_dynamic_n(&self, target_n: usize) -> (Vec<f32>, Vec<f32>) {
        let n = target_n.clamp(1, MAX_NN_ENTITIES);
        let mut ent_c = vec![0.0f32; n * F_ENT];
        let copy_n = self.n_valid_ent.min(n);
        ent_c[..copy_n * F_ENT].copy_from_slice(&self.ent_feats[..copy_n * F_ENT]);

        let mut pair_c = vec![0.0f32; n * n * F_PAIR];
        for i in 0..copy_n {
            let src_row = (i * MAX_NN_ENTITIES) * F_PAIR;
            let dst_row = (i * n) * F_PAIR;
            pair_c[dst_row..dst_row + copy_n * F_PAIR]
                .copy_from_slice(&self.pair_feats[src_row..src_row + copy_n * F_PAIR]);
        }
        (ent_c, pair_c)
    }
}

/// Extract strictly public, perspective-normalized Entity-Graph features from `state`.
/// Uses zero-copy `PublicBoardView` so ZERO fog-hidden enemy OR corpse data can ever leak!
pub fn extract_public_graph(state: &FlatBattleState, root_uid: usize, mode_macro: bool) -> GraphSample {
    extract_public_graph_with_cands(state, root_uid, None, mode_macro)
}

/// Same as `extract_public_graph`, optionally reusing pre-generated `cands_override` (e.g., `K=5` internal PUCT nodes).
pub fn extract_public_graph_with_cands(
    state: &FlatBattleState,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    mode_macro: bool,
) -> GraphSample {
    let view = PublicBoardView::from_state(state);
    extract_public_graph_with_view(&view, root_uid, cands_override, mode_macro)
}

/// Zero-copy `PublicBoardView` implementation of `extract_public_graph_with_cands` (bit-for-bit identical!).
pub fn extract_public_graph_with_view(
    view: &PublicBoardView<'_>,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    mode_macro: bool,
) -> GraphSample {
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
    let half_foe = 24usize;
    let mut take_foe = foe_pool.len().min(half_foe);
    let mut take_ally = ally_pool.len().min(rem_slots.saturating_sub(take_foe));
    let leftover = rem_slots.saturating_sub(take_foe + take_ally);
    if leftover > 0 {
        if foe_pool.len() > take_foe {
            let add_f = (foe_pool.len() - take_foe).min(leftover);
            take_foe += add_f;
        }
        let leftover2 = rem_slots.saturating_sub(take_foe + take_ally);
        if leftover2 > 0 && ally_pool.len() > take_ally {
            take_ally += (ally_pool.len() - take_ally).min(leftover2);
        }
    }

    let mut ents: Vec<(usize, i32)> = Vec::with_capacity(MAX_NN_ACTORS);
    if has_root {
        ents.push((eff_root, 0));
    }
    for &(uid, _, d) in ally_pool.iter().take(take_ally) {
        ents.push((uid, d));
    }
    for &(uid, _, d) in foe_pool.iter().take(take_foe) {
        ents.push((uid, d));
    }
    let n_actors_tok = ents.len();

    let mut uid_to_slot = [-1i16; MAX_ACTORS];
    let mut ent_feats = vec![0.0f32; MAX_NN_ENTITIES * F_ENT];
    let mut pair_feats = vec![0.0f32; MAX_NN_ENTITIES * MAX_NN_ENTITIES * F_PAIR];
    let mut global_feats = vec![0.0f32; F_GLOBAL];
    let mut tok_meta: Vec<(i16, u8, i32, i32)> = Vec::with_capacity(MAX_NN_ENTITIES);

    let mut my_alive = 0.0f32;
    let mut foe_vis = 0.0f32;
    let mut my_ranged = 0.0f32;
    let mut foe_ranged = 0.0f32;
    let mut my_hp_s = 0.0f32;
    let mut foe_hp_s = 0.0f32;
    let mut my_arm_s = 0.0f32;
    let mut foe_arm_s = 0.0f32;
    let mut my_hg_n = 0.0f32;
    let mut foe_hg_n = 0.0f32;
    let mut min_front_d = 20.0f32;
    let mut cx_sum = 0.0f32;
    let mut cy_sum = 0.0f32;

    let turn_rel_map = compute_public_turn_order_rel_view(view);
    let has_corpse_mech = battle_has_corpse_mechanics_view(view);
    let (pin_unacted, pin_acted) = compute_board_melee_pin_pressure_view(view);
    for (slot, &(uid, d_root)) in ents.iter().enumerate() {
        if uid < MAX_ACTORS {
            uid_to_slot[uid] = slot as i16;
        }
        let a = &raw.actors[uid];
        let is_ally = a.side == 0;
        let hp_p = a.hp_pct();
        let ba_p = (a.body_arm as f32) / (a.body_arm_max.max(1) as f32);
        let ha_p = (a.head_arm as f32) / (a.head_arm_max.max(1) as f32);
        let fat_p = (a.fat as f32) / (a.fat_max.max(1) as f32);
        let ap_p = (a.ap as f32) / 9.0;
        let zoc_n = (view.zoc_count_at(a.tile, a.side) as f32) / 4.0;
        let a_lvl = raw.map.levels[a.tile as usize] as f32;
        let lvl_n = (a_lvl - rl) / 3.0;
        let dmg_avg = 0.5 * ((a.dmg_min + a.dmg_max) as f32) / 100.0;

        let base = slot * F_ENT;
        ent_feats[base + 0] = if uid == eff_root { 1.0 } else { 0.0 };
        ent_feats[base + 1] = if is_ally { 1.0 } else { 0.0 };
        ent_feats[base + 2] = if !is_ally { 1.0 } else { 0.0 };
        ent_feats[base + 3] = hp_p.clamp(0.0, 2.0);
        ent_feats[base + 4] = ba_p.clamp(0.0, 1.0);
        ent_feats[base + 5] = ha_p.clamp(0.0, 1.0);
        ent_feats[base + 6] = fat_p.clamp(0.0, 1.0);
        ent_feats[base + 7] = ap_p.clamp(0.0, 1.5);
        let lw_m = view.actor_lone_wolf_stat_mult(uid);
        ent_feats[base + 8] = (apply_pos_mult_f32(a.effective_msk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        ent_feats[base + 9] = (apply_pos_mult_f32(a.effective_rsk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        ent_feats[base + 10] = (apply_pos_mult_f32(a.effective_mdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        ent_feats[base + 11] = (apply_pos_mult_f32(a.effective_rdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        ent_feats[base + 12] = (a.effective_initiative() / 150.0).clamp(0.0, 2.0);
        ent_feats[base + 13] = dmg_avg.clamp(0.0, 2.0);
        ent_feats[base + 14] = if a.is_2h() { 1.0 } else { 0.0 };
        ent_feats[base + 15] = if a.is_ranged() { 1.0 } else { 0.0 };
        ent_feats[base + 16] = if a.has_shield() { 1.0 } else { 0.0 };
        ent_feats[base + 17] = if a.is_undead() { 1.0 } else { 0.0 };
        ent_feats[base + 18] = if a.is_chief() { 1.0 } else { 0.0 };
        ent_feats[base + 19] = if (a.flags & FL_HVT_CASTER) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 20] = if (a.flags & FL_HVT_ELITE) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 21] = if (a.effects & EFF_CHAMPION) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 22] = if a.is_rooted() { 1.0 } else { 0.0 };
        ent_feats[base + 23] = if a.is_stunned() { 1.0 } else { 0.0 };
        ent_feats[base + 24] = if a.disarm_turns > 0 { 1.0 } else { 0.0 };
        ent_feats[base + 25] = if (a.effects & EFF_SHIELDWALL) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 26] = if (a.effects & EFF_INDOMITABLE) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 27] = if a.morale == MORALE_FLEEING { 1.0 } else { 0.0 };
        ent_feats[base + 28] = (a.morale as f32) / 5.0;
        ent_feats[base + 29] = zoc_n;
        ent_feats[base + 30] = lvl_n;
        ent_feats[base + 31] = (d_root as f32 / 15.0).min(1.5);
        ent_feats[base + 32] = if (a.perks & PERK_BATTLE_FORGED) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 33] = if (a.perks & PERK_NIMBLE) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 34] = if (a.perks & PERK_BERSERK) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 35] = if can_use_recover(a) { 1.0 } else { 0.0 };
        ent_feats[base + 36] = 0.0;
        ent_feats[base + 37] = 0.0;
        ent_feats[base + 38] = if a.possessed_turns > 0 || a.infusion_turns > 0 || a.is_lich() || (a.effects & (EFF_POSSESSED | EFF_INFUSED | EFF_PALE_DEAD_CMD)) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 39] = if a.curse_turns > 0 || a.prey_turns > 0 || a.knee_arrow_turns > 0 || a.daze_turns > 0 || a.stagger_turns > 0 || a.poison_turns > 0 || a.spider_poison_turns > 0 || a.corpse_poison_turns > 0 || (a.effects & EFF_DISTRACTED) != 0 { 1.0 } else { 0.0 };
        fill_gen82_synergy_cols_view(view, uid, turn_rel_map[uid.min(MAX_ACTORS - 1)], &mut ent_feats[base + 40..base + 46]);
        fill_gen84_public_cols_view(view, uid, has_corpse_mech, &mut ent_feats[base + 46..base + 54]);
        fill_gen88_public_cols_view(view, uid, &mut ent_feats[base + 54..base + 60]);
        fill_gen90_public_cols_view(view, uid, &pin_unacted, &pin_acted, &mut ent_feats[base + 60..base + 68]);

        tok_meta.push((a.tile, a.side, a.pri_min_r as i32, a.pri_max_r as i32));
        cx_sum += raw.map.pos_x[a.tile as usize] as f32;
        cy_sum += raw.map.pos_y[a.tile as usize] as f32;

        if is_ally {
            my_alive += 1.0;
            if a.is_ranged() { my_ranged += 1.0; }
            if a_lvl >= 1.0 { my_hg_n += 1.0; }
            my_hp_s += hp_p;
            my_arm_s += 0.5 * (ba_p + ha_p);
        } else {
            foe_vis += 1.0;
            if a.is_ranged() { foe_ranged += 1.0; }
            if a_lvl >= 1.0 { foe_hg_n += 1.0; }
            foe_hp_s += hp_p;
            foe_arm_s += 0.5 * (ba_p + ha_p);
            if (d_root as f32) < min_front_d {
                min_front_d = d_root as f32;
            }
        }
    }

    let mut vis_corpses: Vec<(i16, i32)> = Vec::new();
    if has_corpse_mech {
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
    }
    let n_vis_corpses_total = vis_corpses.len() as f32;
    vis_corpses.sort_by(|x, y| y.1.cmp(&x.1).then(x.0.cmp(&y.0)));
    let mut corpse_slots: Vec<(i16, i16)> = Vec::with_capacity(MAX_NN_CORPSES);
    for &(ct, _) in vis_corpses.iter().take(MAX_NN_CORPSES) {
        if tok_meta.len() >= MAX_NN_ENTITIES { break; }
        let slot = tok_meta.len();
        corpse_slots.push((ct, slot as i16));
        let base = slot * F_ENT;
        let ctu = ct as usize;
        let d_root = raw.map.tile_dist(r_tile, ct);
        ent_feats[base + 3] = (raw.corpse_max_hp[ctu] as f32 / 200.0).clamp(0.0, 2.0);
        ent_feats[base + 4] = (raw.corpse_armor[ctu] as f32 / 300.0).clamp(0.0, 2.0);
        ent_feats[base + 29] = if view.occ_actor_at(ctu) >= 0 { 1.0 } else { 0.0 };
        ent_feats[base + 30] = (raw.map.levels[ctu] as f32 - rl) / 3.0;
        ent_feats[base + 31] = (d_root as f32 / 15.0).min(1.5);
        ent_feats[base + 36] = 1.0;
        ent_feats[base + 51] = corpse_denial_feat_view(view, ctu, has_corpse_mech);
        ent_feats[base + 61] = if (view.corpse_tile_at(ctu) & CORPSE_PRESENT) != 0
            && raw.uc_infections.iter().any(|&(it, _)| it == ct)
        {
            1.0
        } else {
            0.0
        };
        tok_meta.push((ct, 2, 0, 0));
    }

    let n_tot_act = (n_actors_tok.max(1)) as f32;
    let cx = cx_sum / n_tot_act;
    let cy = cy_sum / n_tot_act;
    let mut key_tiles: Vec<(i16, f32, u8)> = Vec::new();
    for t in 0..raw.map.n_tiles {
        if raw.map.static_blocked[t] != 0 { continue; }
        let tx = raw.map.pos_x[t] as f32;
        let ty = raw.map.pos_y[t] as f32;
        let d2 = (tx - cx) * (tx - cx) + (ty - cy) * (ty - cy);
        if d2 > 81.0 { continue; }
        let lvl = raw.map.levels[t];
        let mut adj_blk = 0u8;
        for dir in 0..6 {
            let nb = raw.map.neighbors[t][dir];
            if nb < 0 || raw.map.static_blocked[nb as usize] != 0 {
                adj_blk += 1;
            }
        }
        if lvl >= 1 || adj_blk >= 2 {
            let score = (lvl as f32) * 10.0 + (adj_blk as f32) * 3.5 - d2 * 0.12;
            key_tiles.push((t as i16, score, adj_blk));
        }
    }
    key_tiles.sort_by(|x, y| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal).then(x.0.cmp(&y.0)));
    let mut picked_terrain: Vec<i16> = Vec::with_capacity(MAX_NN_TERRAIN);
    for &(tt, _, adj_blk) in &key_tiles {
        if picked_terrain.len() >= MAX_NN_TERRAIN || tok_meta.len() >= MAX_NN_ENTITIES { break; }
        if picked_terrain.iter().any(|&pt| raw.map.tile_dist(pt, tt) <= 1) {
            continue;
        }
        picked_terrain.push(tt);
        let slot = tok_meta.len();
        let base = slot * F_ENT;
        let ttu = tt as usize;
        let d_root = raw.map.tile_dist(r_tile, tt);
        ent_feats[base + 29] = (adj_blk as f32) / 4.0;
        ent_feats[base + 30] = (raw.map.levels[ttu] as f32 - rl) / 3.0;
        ent_feats[base + 31] = (d_root as f32 / 15.0).min(1.5);
        ent_feats[base + 32] = if raw.map.bad_terrain[ttu] != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 33] = if raw.map.hides_entity[ttu] != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 37] = 1.0;
        ent_feats[base + 62] = raw_tile_hazard_norm(raw.map.n_tiles, &raw.fire_tile_turns, &raw.miasma, tt);
        tok_meta.push((tt, 2, 0, 0));
    }
    let n_ent = tok_meta.len().max(1);

    for i in 0..tok_meta.len() {
        let (ti, si, min_ri, max_ri) = tok_meta[i];
        let xi = raw.map.pos_x[ti as usize] as f32 - rx;
        let yi = raw.map.pos_y[ti as usize] as f32 - ry;
        let li = raw.map.levels[ti as usize] as f32;
        for j in 0..tok_meta.len() {
            let (tj, sj, _, _) = tok_meta[j];
            let d = raw.map.tile_dist(ti, tj);
            let xj = raw.map.pos_x[tj as usize] as f32 - rx;
            let yj = raw.map.pos_y[tj as usize] as f32 - ry;
            let lj = raw.map.levels[tj as usize] as f32;
            let off = (i * MAX_NN_ENTITIES + j) * F_PAIR;
            pair_feats[off + 0] = (d as f32 / 15.0).min(1.5);
            pair_feats[off + 1] = ((xj - xi) / 20.0).clamp(-1.0, 1.0);
            pair_feats[off + 2] = ((yj - yi) / 20.0).clamp(-1.0, 1.0);
            pair_feats[off + 3] = ((lj - li) / 3.0).clamp(-1.0, 1.0);
            pair_feats[off + 4] = if d == 1 { 1.0 } else { 0.0 };
            pair_feats[off + 5] = if d <= 9 && has_los(&raw.map, ti, tj) { 1.0 } else { 0.0 };
            pair_feats[off + 6] = if si == 2 || sj == 2 { 0.0 } else if si == sj { 1.0 } else { -1.0 };
            pair_feats[off + 7] = if si < 2 && sj < 2 && d >= min_ri && d <= max_ri { 1.0 } else { 0.0 };
        }
    }

    global_feats[0] = (raw.round as f32 / 15.0).min(1.5);
    global_feats[1] = if raw.map.is_night { 1.0 } else { 0.0 };
    global_feats[2] = my_alive / 16.0;
    global_feats[3] = foe_vis / 16.0;
    global_feats[4] = my_ranged / 8.0;
    global_feats[5] = foe_ranged / 8.0;
    global_feats[6] = my_hp_s / my_alive.max(1.0);
    global_feats[7] = foe_hp_s / foe_vis.max(1.0);
    global_feats[8] = my_arm_s / my_alive.max(1.0);
    global_feats[9] = foe_arm_s / foe_vis.max(1.0);
    global_feats[10] = (min_front_d / 15.0).min(1.5);
    global_feats[11] = ((my_alive - foe_vis) / 12.0).clamp(-1.0, 1.0);
    global_feats[12] = (n_vis_corpses_total / 8.0).min(2.0);
    global_feats[13] = (raw.oath as f32) / 2.0;
    global_feats[14] = my_hg_n / my_alive.max(1.0);
    global_feats[15] = foe_hg_n / foe_vis.max(1.0);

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

    let mut cand_feats = vec![0.0f32; MAX_NN_CANDS * F_CAND];
    let n_valid = cands.len().min(MAX_NN_CANDS);
    fill_cand_feats_view(
        view,
        eff_root,
        &cands[..n_valid],
        &uid_to_slot,
        &corpse_slots,
        rx,
        ry,
        rl,
        &mut cand_feats,
    );

    GraphSample {
        ent_feats,
        pair_feats,
        cand_feats,
        global_feats,
        n_valid_ent: n_ent,
        n_valid_cands: n_valid,
        cands,
    }
}

/// Legacy `clone_public_belief(0, false)` reference path kept for bit-exact unit-test regression verification.
#[cfg(test)]
pub fn extract_public_graph_legacy_clone(
    state: &FlatBattleState,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    mode_macro: bool,
) -> GraphSample {
    // 1. Strip ALL hidden enemies & hidden corpses strictly outside Side-0 vision!
    let pub_s = state.clone_public_belief(0, false);

    // 2. Gather visible living actors with balanced two-sided quota & Enemy HVT priority!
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
            // Preserve Chief (0), core living/permanent units (1), then closest summons (2)
            let prio = if a.is_chief() { 0u8 } else if (a.flags & FL_SUMMON) == 0 { 1u8 } else { 2u8 };
            ally_pool.push((i, prio, d));
        } else {
            // Preserve enemy HVT casters & Champions FIRST (0), then HVT elites & ranged (1), then melee by dist (2)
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
    let half_foe = 24usize;
    let mut take_foe = foe_pool.len().min(half_foe);
    let mut take_ally = ally_pool.len().min(rem_slots.saturating_sub(take_foe));
    let leftover = rem_slots.saturating_sub(take_foe + take_ally);
    if leftover > 0 {
        if foe_pool.len() > take_foe {
            let add_f = (foe_pool.len() - take_foe).min(leftover);
            take_foe += add_f;
        }
        let leftover2 = rem_slots.saturating_sub(take_foe + take_ally);
        if leftover2 > 0 && ally_pool.len() > take_ally {
            take_ally += (ally_pool.len() - take_ally).min(leftover2);
        }
    }

    let mut ents: Vec<(usize, i32)> = Vec::with_capacity(MAX_NN_ACTORS);
    if has_root {
        ents.push((eff_root, 0));
    }
    for &(uid, _, d) in ally_pool.iter().take(take_ally) {
        ents.push((uid, d));
    }
    for &(uid, _, d) in foe_pool.iter().take(take_foe) {
        ents.push((uid, d));
    }
    let n_actors_tok = ents.len();

    let mut uid_to_slot = [-1i16; MAX_ACTORS];
    let mut ent_feats = vec![0.0f32; MAX_NN_ENTITIES * F_ENT];
    let mut pair_feats = vec![0.0f32; MAX_NN_ENTITIES * MAX_NN_ENTITIES * F_PAIR];
    let mut global_feats = vec![0.0f32; F_GLOBAL];

    // Parallel metadata arrays for unified pairwise hex-edge computation across Actors + Corpses + Terrain!
    // (tile_idx, side_code: 0=ally, 1=foe, 2=neutral, min_r, max_r)
    let mut tok_meta: Vec<(i16, u8, i32, i32)> = Vec::with_capacity(MAX_NN_ENTITIES);

    let mut my_alive = 0.0f32;
    let mut foe_vis = 0.0f32;
    let mut my_ranged = 0.0f32;
    let mut foe_ranged = 0.0f32;
    let mut my_hp_s = 0.0f32;
    let mut foe_hp_s = 0.0f32;
    let mut my_arm_s = 0.0f32;
    let mut foe_arm_s = 0.0f32;
    let mut my_hg_n = 0.0f32;
    let mut foe_hg_n = 0.0f32;
    let mut min_front_d = 20.0f32;
    let mut cx_sum = 0.0f32;
    let mut cy_sum = 0.0f32;

    let turn_rel_map = compute_public_turn_order_rel(&pub_s);
    let (pin_unacted, pin_acted) = compute_board_melee_pin_pressure(&pub_s);
    for (slot, &(uid, d_root)) in ents.iter().enumerate() {
        if uid < MAX_ACTORS {
            uid_to_slot[uid] = slot as i16;
        }
        let a = &pub_s.actors[uid];
        let is_ally = a.side == 0;
        let hp_p = a.hp_pct();
        let ba_p = (a.body_arm as f32) / (a.body_arm_max.max(1) as f32);
        let ha_p = (a.head_arm as f32) / (a.head_arm_max.max(1) as f32);
        let fat_p = (a.fat as f32) / (a.fat_max.max(1) as f32);
        let ap_p = (a.ap as f32) / 9.0;
        let zoc_n = (zoc_count_at(&pub_s, a.tile, a.side) as f32) / 4.0;
        let a_lvl = pub_s.map.levels[a.tile as usize] as f32;
        let lvl_n = (a_lvl - rl) / 3.0;
        let dmg_avg = 0.5 * ((a.dmg_min + a.dmg_max) as f32) / 100.0;

        let base = slot * F_ENT;
        ent_feats[base + 0] = if uid == eff_root { 1.0 } else { 0.0 };
        ent_feats[base + 1] = if is_ally { 1.0 } else { 0.0 };
        ent_feats[base + 2] = if !is_ally { 1.0 } else { 0.0 };
        ent_feats[base + 3] = hp_p.clamp(0.0, 2.0);
        ent_feats[base + 4] = ba_p.clamp(0.0, 1.0);
        ent_feats[base + 5] = ha_p.clamp(0.0, 1.0);
        ent_feats[base + 6] = fat_p.clamp(0.0, 1.0);
        ent_feats[base + 7] = ap_p.clamp(0.0, 1.5);
        let lw_m = pub_s.actor_lone_wolf_stat_mult(uid);
        ent_feats[base + 8] = (apply_pos_mult_f32(a.effective_msk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        ent_feats[base + 9] = (apply_pos_mult_f32(a.effective_rsk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        ent_feats[base + 10] = (apply_pos_mult_f32(a.effective_mdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        ent_feats[base + 11] = (apply_pos_mult_f32(a.effective_rdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        ent_feats[base + 12] = (a.effective_initiative() / 150.0).clamp(0.0, 2.0);
        ent_feats[base + 13] = dmg_avg.clamp(0.0, 2.0);
        ent_feats[base + 14] = if a.is_2h() { 1.0 } else { 0.0 };
        ent_feats[base + 15] = if a.is_ranged() { 1.0 } else { 0.0 };
        ent_feats[base + 16] = if a.has_shield() { 1.0 } else { 0.0 };
        ent_feats[base + 17] = if a.is_undead() { 1.0 } else { 0.0 };
        ent_feats[base + 18] = if a.is_chief() { 1.0 } else { 0.0 };
        ent_feats[base + 19] = if (a.flags & FL_HVT_CASTER) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 20] = if (a.flags & FL_HVT_ELITE) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 21] = if (a.effects & EFF_CHAMPION) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 22] = if a.is_rooted() { 1.0 } else { 0.0 };
        ent_feats[base + 23] = if a.is_stunned() { 1.0 } else { 0.0 };
        ent_feats[base + 24] = if a.disarm_turns > 0 { 1.0 } else { 0.0 };
        ent_feats[base + 25] = if (a.effects & EFF_SHIELDWALL) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 26] = if (a.effects & EFF_INDOMITABLE) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 27] = if a.morale == MORALE_FLEEING { 1.0 } else { 0.0 };
        ent_feats[base + 28] = (a.morale as f32) / 5.0;
        ent_feats[base + 29] = zoc_n;
        ent_feats[base + 30] = lvl_n;
        ent_feats[base + 31] = (d_root as f32 / 15.0).min(1.5);
        ent_feats[base + 32] = if (a.perks & PERK_BATTLE_FORGED) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 33] = if (a.perks & PERK_NIMBLE) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 34] = if (a.perks & PERK_BERSERK) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 35] = if can_use_recover(a) { 1.0 } else { 0.0 };
        ent_feats[base + 36] = 0.0; // is_corpse_token
        ent_feats[base + 37] = 0.0; // is_terrain_token
        ent_feats[base + 38] = if a.possessed_turns > 0 || a.infusion_turns > 0 || a.is_lich() || (a.effects & (EFF_POSSESSED | EFF_INFUSED | EFF_PALE_DEAD_CMD)) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 39] = if a.curse_turns > 0 || a.prey_turns > 0 || a.knee_arrow_turns > 0 || a.daze_turns > 0 || a.stagger_turns > 0 || a.poison_turns > 0 || a.spider_poison_turns > 0 || a.corpse_poison_turns > 0 || (a.effects & EFF_DISTRACTED) != 0 { 1.0 } else { 0.0 };
        fill_gen82_synergy_cols(&pub_s, uid, turn_rel_map[uid.min(MAX_ACTORS - 1)], &mut ent_feats[base + 40..base + 46]);
        fill_gen84_public_cols(&pub_s, uid, &mut ent_feats[base + 46..base + 54]);
        fill_gen88_public_cols(&pub_s, uid, &mut ent_feats[base + 54..base + 60]);
        fill_gen90_public_cols(&pub_s, uid, &pin_unacted, &pin_acted, &mut ent_feats[base + 60..base + 68]);

        tok_meta.push((a.tile, a.side, a.pri_min_r as i32, a.pri_max_r as i32));
        cx_sum += pub_s.map.pos_x[a.tile as usize] as f32;
        cy_sum += pub_s.map.pos_y[a.tile as usize] as f32;

        if is_ally {
            my_alive += 1.0;
            if a.is_ranged() { my_ranged += 1.0; }
            if a_lvl >= 1.0 { my_hg_n += 1.0; }
            my_hp_s += hp_p;
            my_arm_s += 0.5 * (ba_p + ha_p);
        } else {
            foe_vis += 1.0;
            if a.is_ranged() { foe_ranged += 1.0; }
            if a_lvl >= 1.0 { foe_hg_n += 1.0; }
            foe_hp_s += hp_p;
            foe_arm_s += 0.5 * (ba_p + ha_p);
            if (d_root as f32) < min_front_d {
                min_front_d = d_root as f32;
            }
        }
    }

    // 3. Gen 78 v3: Append up to `MAX_NN_CORPSES = 8` strictly-visible highest-value corpse tokens (side-neutral!)
    //    Prioritize corpses with nearby enemies (high CE/Raise leverage) + high HP/armor.
    let mut vis_corpses: Vec<(i16, i32)> = Vec::new();
    if battle_has_corpse_mechanics(&pub_s) {
        for t in 0..pub_s.map.n_tiles {
            if pub_s.corpse_tile[t] != 0 {
                let mut adj_any = 0i32;
                if pub_s.occ_actor[t] >= 0 { adj_any += 1; }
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
    }
    let n_vis_corpses_total = vis_corpses.len() as f32;
    vis_corpses.sort_by(|x, y| y.1.cmp(&x.1).then(x.0.cmp(&y.0)));
    let mut corpse_slots: Vec<(i16, i16)> = Vec::with_capacity(MAX_NN_CORPSES);
    for &(ct, _) in vis_corpses.iter().take(MAX_NN_CORPSES) {
        if tok_meta.len() >= MAX_NN_ENTITIES { break; }
        let slot = tok_meta.len();
        corpse_slots.push((ct, slot as i16));
        let base = slot * F_ENT;
        let ctu = ct as usize;
        let d_root = pub_s.map.tile_dist(r_tile, ct);
        ent_feats[base + 3] = (pub_s.corpse_max_hp[ctu] as f32 / 200.0).clamp(0.0, 2.0);
        ent_feats[base + 4] = (pub_s.corpse_armor[ctu] as f32 / 300.0).clamp(0.0, 2.0);
        ent_feats[base + 29] = if pub_s.occ_actor[ctu] >= 0 { 1.0 } else { 0.0 }; // occupied/camped flag
        ent_feats[base + 30] = (pub_s.map.levels[ctu] as f32 - rl) / 3.0;
        ent_feats[base + 31] = (d_root as f32 / 15.0).min(1.5);
        ent_feats[base + 36] = 1.0; // is_corpse_token!
        ent_feats[base + 51] = corpse_denial_feat(&pub_s, ctu);
        ent_feats[base + 61] = if (pub_s.corpse_tile[ctu] & CORPSE_PRESENT) != 0
            && pub_s.uc_infections.iter().any(|&(it, _)| it == ct)
        {
            1.0
        } else {
            0.0
        };
        tok_meta.push((ct, 2, 0, 0));
    }

    // 4. Gen 78 v3: Append up to `MAX_NN_TERRAIN = 8` key High-Ground / Chokepoint terrain tokens near combat center (side-neutral!)
    let n_tot_act = (n_actors_tok.max(1)) as f32;
    let cx = cx_sum / n_tot_act;
    let cy = cy_sum / n_tot_act;
    let mut key_tiles: Vec<(i16, f32, u8)> = Vec::new();
    for t in 0..pub_s.map.n_tiles {
        if pub_s.map.static_blocked[t] != 0 { continue; }
        let tx = pub_s.map.pos_x[t] as f32;
        let ty = pub_s.map.pos_y[t] as f32;
        let d2 = (tx - cx) * (tx - cx) + (ty - cy) * (ty - cy);
        if d2 > 81.0 { continue; }
        let lvl = pub_s.map.levels[t];
        let mut adj_blk = 0u8;
        for dir in 0..6 {
            let nb = pub_s.map.neighbors[t][dir];
            if nb < 0 || pub_s.map.static_blocked[nb as usize] != 0 {
                adj_blk += 1;
            }
        }
        if lvl >= 1 || adj_blk >= 2 {
            let score = (lvl as f32) * 10.0 + (adj_blk as f32) * 3.5 - d2 * 0.12;
            key_tiles.push((t as i16, score, adj_blk));
        }
    }
    key_tiles.sort_by(|x, y| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal).then(x.0.cmp(&y.0)));
    let mut picked_terrain: Vec<i16> = Vec::with_capacity(MAX_NN_TERRAIN);
    for &(tt, _, adj_blk) in &key_tiles {
        if picked_terrain.len() >= MAX_NN_TERRAIN || tok_meta.len() >= MAX_NN_ENTITIES { break; }
        if picked_terrain.iter().any(|&pt| pub_s.map.tile_dist(pt, tt) <= 1) {
            continue;
        }
        picked_terrain.push(tt);
        let slot = tok_meta.len();
        let base = slot * F_ENT;
        let ttu = tt as usize;
        let d_root = pub_s.map.tile_dist(r_tile, tt);
        ent_feats[base + 29] = (adj_blk as f32) / 4.0;
        ent_feats[base + 30] = (pub_s.map.levels[ttu] as f32 - rl) / 3.0;
        ent_feats[base + 31] = (d_root as f32 / 15.0).min(1.5);
        ent_feats[base + 32] = if pub_s.map.bad_terrain[ttu] != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 33] = if pub_s.map.hides_entity[ttu] != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 37] = 1.0; // is_terrain_token!
        ent_feats[base + 62] = raw_tile_hazard_norm(pub_s.map.n_tiles, &pub_s.fire_tile_turns, &pub_s.miasma, tt);
        tok_meta.push((tt, 2, 0, 0));
    }
    let n_ent = tok_meta.len().max(1);

    // 5. Pairwise relative hex geometry / LoS / range edge tensor [N, N, F_PAIR] across ALL tokens (Actors + Corpses + Terrain!)
    for i in 0..tok_meta.len() {
        let (ti, si, min_ri, max_ri) = tok_meta[i];
        let xi = pub_s.map.pos_x[ti as usize] as f32 - rx;
        let yi = pub_s.map.pos_y[ti as usize] as f32 - ry;
        let li = pub_s.map.levels[ti as usize] as f32;
        for j in 0..tok_meta.len() {
            let (tj, sj, _, _) = tok_meta[j];
            let d = pub_s.map.tile_dist(ti, tj);
            let xj = pub_s.map.pos_x[tj as usize] as f32 - rx;
            let yj = pub_s.map.pos_y[tj as usize] as f32 - ry;
            let lj = pub_s.map.levels[tj as usize] as f32;
            let off = (i * MAX_NN_ENTITIES + j) * F_PAIR;
            pair_feats[off + 0] = (d as f32 / 15.0).min(1.5);
            pair_feats[off + 1] = ((xj - xi) / 20.0).clamp(-1.0, 1.0);
            pair_feats[off + 2] = ((yj - yi) / 20.0).clamp(-1.0, 1.0);
            pair_feats[off + 3] = ((lj - li) / 3.0).clamp(-1.0, 1.0);
            pair_feats[off + 4] = if d == 1 { 1.0 } else { 0.0 };
            pair_feats[off + 5] = if d <= 9 && has_los(&pub_s.map, ti, tj) { 1.0 } else { 0.0 };
            pair_feats[off + 6] = if si == 2 || sj == 2 { 0.0 } else if si == sj { 1.0 } else { -1.0 };
            pair_feats[off + 7] = if si < 2 && sj < 2 && d >= min_ri && d <= max_ri { 1.0 } else { 0.0 };
        }
    }

    global_feats[0] = (pub_s.round as f32 / 15.0).min(1.5);
    global_feats[1] = if pub_s.map.is_night { 1.0 } else { 0.0 };
    global_feats[2] = my_alive / 16.0;
    global_feats[3] = foe_vis / 16.0;
    global_feats[4] = my_ranged / 8.0;
    global_feats[5] = foe_ranged / 8.0;
    global_feats[6] = my_hp_s / my_alive.max(1.0);
    global_feats[7] = foe_hp_s / foe_vis.max(1.0);
    global_feats[8] = my_arm_s / my_alive.max(1.0);
    global_feats[9] = foe_arm_s / foe_vis.max(1.0);
    global_feats[10] = (min_front_d / 15.0).min(1.5);
    global_feats[11] = ((my_alive - foe_vis) / 12.0).clamp(-1.0, 1.0);
    global_feats[12] = (n_vis_corpses_total / 8.0).min(2.0);
    global_feats[13] = (pub_s.oath as f32) / 2.0;
    global_feats[14] = my_hg_n / my_alive.max(1.0);
    global_feats[15] = foe_hg_n / foe_vis.max(1.0);

    // 6. Build candidates (pre-supplied internal cands, 4 Macro Regimes R0..R3, or up to K=32 Atomic Candidates)
    let eff_k = effective_max_cands(&pub_s);
    let cands: Vec<CandidateAction> = if let Some(co) = cands_override {
        co.iter().copied().take(MAX_NN_CANDS).collect()
    } else if mode_macro {
        (0..4u8)
            .map(|rg| CandidateAction { kind: 20 + rg, slot_idx: -1, dest_tile: r_tile, target_uid: -1, prio_q: 100 - rg as i16 })
            .collect()
    } else {
        generate_candidates_rs(&pub_s, eff_root, eff_k)
    };

    let mut cand_feats = vec![0.0f32; MAX_NN_CANDS * F_CAND];
    let n_valid = cands.len().min(MAX_NN_CANDS);
    fill_cand_feats_rs(
        &pub_s,
        eff_root,
        &cands[..n_valid],
        &uid_to_slot,
        &corpse_slots,
        rx,
        ry,
        rl,
        &mut cand_feats,
    );

    GraphSample {
        ent_feats,
        pair_feats,
        cand_feats,
        global_feats,
        n_valid_ent: n_ent,
        n_valid_cands: n_valid,
        cands,
    }
}
