//! Hit chance, visibility, reach and situational modifiers.

use super::mount::{duel_mods, reach_delta, shot_hit};
use super::profile::AttackProfile;
use crate::hex::{adj_phalanx_allies, adj_shieldwall_allies, surrounded_count};
use crate::state::*;

/// Exact BB + Reforged `getHitchance` clamped to `[5, 95]` (matches `engine.py:calc_hitchance`).
#[inline]
pub fn calc_hitchance(b: &FlatBattleState, atk_uid: usize, tgt_uid: usize, prof: &AttackProfile) -> i32 {
    let atk = &b.actors[atk_uid];
    let tgt = &b.actors[tgt_uid];
    if atk.tile < 0 || tgt.tile < 0 || (atk.tile as usize) >= b.map.n_tiles || (tgt.tile as usize) >= b.map.n_tiles {
        return 5;
    }
    let d = b.map.tile_dist(atk.tile, tgt.tile);
    let lvl_diff = (b.map.levels[tgt.tile as usize] - b.map.levels[atk.tile as usize]) as i32;
    let adj_sw = adj_shieldwall_allies(b, tgt_uid);
    let wight_delta = 2.0 * (f32::from(b.wight_adjacent_allies(tgt_uid)) - f32::from(tgt.pale.wight_adjacency_at_capture))
        * tgt.champion_def_mult();

    let mut to_hit: f32;
    // Situational skill is multiplied like the rest of it.
    let atk_active_m = if b.actor_has_active_lone_wolf(atk_uid) { 1.15 } else { 1.0 };
    if prof.is_ranged {
        let mut dyn_hpt = prof.dist_pen;
        if (atk.effects & EFF_SPECIAL_NIGHT) != 0 {
            dyn_hpt -= 10;
        }
        let mut rsk_add = (prof.hit_bonus + atk.acc_add as i32) as f32;
        if (atk.perks & PERK_TARGET_PRACTICE) != 0 && (atk.flags & FL_IS_BOW) != 0 && atk.pri_is_wep != 0 {
            rsk_add += 10.0;
        }
        if (atk.perks & PERK_STEADY_BRACE) != 0
            && (atk.flags2 & FL2_HAS_FIREARM) != 0
            && atk.tiles_moved == 0
            && (atk.effects2 & EFF2_STEADY_BRACE_BROKEN) == 0
        {
            rsk_add += 10.0;
        }
        if atk.fa_stacks > 0 {
            rsk_add += (atk.fa_stacks as f32) * 10.0;
        }
        if (atk.effects & EFF_CHEAP_TRICK) != 0 {
            rsk_add += 25.0;
        }
        rsk_add += super::talents::skill_bonus(b, atk, tgt, prof);
        let sin_atk_r = (b.sin_stat_delta(atk_uid) * 2) as f32 * atk.skill_mult();
        let mut atk_rsk = apply_pos_mult_f32(atk.effective_rsk_float() + sin_atk_r, b.actor_lone_wolf_stat_mult(atk_uid))
            + rsk_add * atk.skill_mult() * atk_active_m;
        if (atk.perks2 & PERK2_THROUGH_THE_RANKS) != 0 && atk.side == tgt.side {
            atk_rsk = (atk_rsk * 0.50).floor();
        }
        let atk_val = atk_rsk;
        let tgt_pos_m = b.actor_swamp_stat_mult(tgt_uid) * b.actor_lone_wolf_stat_mult(tgt_uid);
        let tgt_active_def_m = (if b.actor_has_active_swamp_penalty(tgt_uid) { 0.75 } else { 1.0 })
            * (if b.actor_has_active_lone_wolf(tgt_uid) { 1.15 } else { 1.0 });
        let mut def_val = apply_pos_mult_f32((tgt.effective_rdef(adj_sw) + b.sin_stat_delta(tgt_uid) * 2) as f32, tgt_pos_m) + wight_delta;
        if (tgt.perks & PERK_ANTICIPATION) != 0 && d > 0 {
            let ant = ((d as f32 * (1.0 + 0.10 * (tgt.base_rdef.max(0) as f32))).floor() as i32).max(10);
            def_val += ((ant as f32) * tgt.champion_def_mult() * tgt_active_def_m).floor();
        }
        if (tgt.effects & EFF_GHOST_RACIAL) != 0 && d > 1 {
            def_val += ((d - 1) * 10) as f32;
        }
        if !prof.use_shield && tgt.has_shield() {
            let (_, live_sr) = tgt.shield_live_def();
            def_val -= (live_sr as f32 * tgt_active_def_m + 1e-4).floor();
        }
        if def_val > 50.0 {
            def_val = 50.0 + (def_val - 50.0) * 0.5;
        }
        to_hit = atk_val - def_val + ((d - prof.min_r).max(0) * dyn_hpt) as f32 + shot_hit(b, atk_uid, tgt_uid);
    } else {
        let mut dyn_hb = prof.hit_bonus;
        // Gen 88 (#59): Non-player-controlled `rf_sword_thrust` & `lunge` incur -20 MSk (avoid double-penalty if live slot already baked it)
        if (atk.effects2 & EFF2_NON_PLAYER_CTRL) != 0
            && (prof.is_lunge || (prof.sec_flags & SEC_FL_SWORD_THRUST) != 0)
            && dyn_hb > -15
        {
            dyn_hb -= 20;
        }
        let duel = duel_mods(b, atk_uid, tgt_uid, prof);
        // Riders strike down with a long weapon at arm's length without a penalty.
        let cramped = d == 1 && !atk.mount.is_cavalry();
        if let Some(near) = prof.near.filter(|_| !prof.is_soul_strike) {
            if cramped && prof.max_r >= 2 {
                dyn_hb += i32::from(near);
            }
        } else {
            if cramped && prof.max_r >= 2 && (atk.flags & FL_HAS_POLEARM_WEP) != 0 && (atk.perks & PERK_MAST_POLEARM) == 0 && !prof.is_soul_strike {
                dyn_hb -= 15;
            }
            if prof.is_soul_strike && cramped && (atk.perks & PERK_MAST_POLEARM) == 0 {
                dyn_hb -= 15;
            }
            if prof.is_gouge && cramped && (atk.perks & PERK_MAST_CLEAVER) == 0 {
                dyn_hb -= 15;
            }
            // Gen 88 (#71): `actives.rupture` incurs -15 MSk at d == 1 without Polearm Mastery (on top of +5 base -> net -10)
            if prof.is_rupture && cramped && (atk.perks & PERK_MAST_POLEARM) == 0 && (atk.flags & FL_HAS_POLEARM_WEP) == 0 && dyn_hb > -10 {
                dyn_hb -= 15;
            }
            if prof.is_lash && prof.max_r >= 2 && cramped && (atk.perks2 & PERK2_MAST_FLAIL) == 0 && dyn_hb > -15 {
                dyn_hb -= 15;
            }
        }
        let mut msk_add = (dyn_hb + atk.acc_add as i32) as f32;
        // Gen 88 (#84): `perk.rf_death_dealer` (+10 MSk on melee AoE attacks)
        if prof.is_aoe && (atk.perks2 & PERK2_DEATH_DEALER) != 0 {
            msk_add += 10.0;
        }
        // Gen 88 (#72): `perk.rf_dynamic_duo` (+10 MSk vs enemy that attacked partner, only when lone pair is enabled)
        if (atk.duo_atk_mask & (1u64 << (tgt_uid.min(63)))) != 0 && b.is_dynamic_duo_enabled(atk_uid).is_some() {
            msk_add += 10.0;
        }
        // Local `perk.bgp_necro_fly_swarm` (#43): living attacker loses -3 MSk per adjacent eligible enemy minion
        if !atk.is_undead() {
            msk_add -= (b.fly_swarm_adj_minions(atk_uid) * 3) as f32;
        }
        if atk.pale.phase_turns > 0 {
            msk_add += 10.0;
        }
        // Pale Sovereign `effects.pale_living_bond`: permanent undead adj to Confident living ally gets +5 MSk
        if (atk.effects & EFF_PALE_LIVING_BOND) != 0 && atk.is_undead() && atk.tile >= 0 {
            for dir_lb in 0..6 {
                let nb_lb = b.map.neighbors[atk.tile as usize][dir_lb];
                if nb_lb >= 0 && b.occ_actor[nb_lb as usize] >= 0 {
                    let ou_lb = b.occ_actor[nb_lb as usize] as usize;
                    let oa_lb = &b.actors[ou_lb];
                    if oa_lb.alive() && oa_lb.side == atk.side && !oa_lb.is_undead() && oa_lb.morale == MORALE_CONFIDENT {
                        msk_add += 5.0;
                        break;
                    }
                }
            }
        }
        msk_add += super::talents::skill_bonus(b, atk, tgt, prof);
        // Pale Sovereign `effects.pale_prey`: +10 MSk for undead & Chief
        if super::soul::is_prey_for(atk, tgt) {
            msk_add += 10.0;
        }
        // Reforged `perk.rf_exploit_opening` (#17): +max(10, target_shield_mdef) for shield-using attacks
        if (atk.perks2 & PERK2_EXPLOIT_OPENING) != 0 && (atk.exploit_mask & (1u64 << (tgt_uid.min(63)))) != 0 {
            let mut exp_b = 10i32;
            if prof.use_shield && tgt.has_shield() {
                let (sh_m, _) = tgt.shield_live_def();
                if sh_m > exp_b {
                    exp_b = sh_m;
                }
            }
            msk_add += exp_b as f32;
        }
        // Note: BGP/vanilla EFF_POSSESSED MSk boost (`+floor(possess_will/5)` or `+15`) is included in `atk.effective_msk_float()`.
        if atk.fa_stacks > 0 {
            msk_add += (atk.fa_stacks as f32) * 10.0;
        }
        if (atk.effects & EFF_CHEAP_TRICK) != 0 {
            msk_add += 25.0;
        }
        let atk_eff_reach = atk.effective_reach_with(adj_phalanx_allies(b, atk_uid), duel.atk_reach);
        let mut tgt_eff_reach = tgt.effective_reach_with(adj_phalanx_allies(b, tgt_uid), duel.tgt_reach);
        // Gen 88 (#45): `perk.rf_sweeping_strikes` grants an additional +3 Reach (+6 total) when attacked by a swept target!
        if (tgt.effects & EFF_SWEEPING_ACTIVE) != 0
            && (tgt.sweeping_targets_mask & (1u64 << (atk_uid.min(63)))) != 0
        {
            tgt_eff_reach += 3;
        }
        // Reforged `special.rf_polearm_adjacency`: -10 MSk per adjacent lower-reach enemy for 2-tile melee weapon skills
        // (`effects.spearwall` waives it outside the owner's turn).
        let warded = prof.brace || prof.spearwall_reaction || atk.effects & EFF_SPEARWALL != 0 && b.active_uid != atk_uid as i16;
        if prof.max_r >= 2 && atk.pri_is_wep != 0 && !atk.mount.is_cavalry() && !warded {
            let a_lvl = b.map.levels[atk.tile as usize];
            let mut lower_adj = 0i32;
            for dir_pa in 0..6 {
                let nb_pa = b.map.neighbors[atk.tile as usize][dir_pa];
                if nb_pa >= 0 && b.occ_actor[nb_pa as usize] >= 0 && (b.map.levels[nb_pa as usize] - a_lvl).abs() <= 1 {
                    let eu_pa = b.occ_actor[nb_pa as usize] as usize;
                    let ea_pa = &b.actors[eu_pa];
                    if ea_pa.alive() && ea_pa.side != atk.side {
                        let er = ea_pa.effective_reach_with(adj_phalanx_allies(b, eu_pa), reach_delta(b, eu_pa));
                        if er < atk_eff_reach {
                            lower_adj += 1;
                        }
                    }
                }
            }
            if lower_adj > 0 {
                msk_add -= (lower_adj * 10) as f32;
            }
        }
        // Exact Reforged `rf_reach` triangle sum `5, 4, 3, 2, 1` using dynamic `effective_reach` (halved on root!) & `hit_enemies_mask`
        if !prof.ghost_touch && atk.aff_reach != 0 && tgt.aff_reach != 0 && d <= 2 && !((atk.effects & EFF_GHOST_RACIAL) != 0 && atk_eff_reach <= 0) {
            let mut reach_los = true;
            if d == 2 {
                for dir in 0..6 {
                    let nb = b.map.neighbors[atk.tile as usize][dir];
                    if nb >= 0 && b.map.tile_dist(nb, tgt.tile) == 1 && (b.occ_actor[nb as usize] >= 0 || b.map.static_blocked[nb as usize] != 0) {
                        reach_los = false;
                        break;
                    }
                }
            }
            if reach_los {
                let mut diff = atk_eff_reach - tgt_eff_reach;
                // Reforged `rf_reach.nut:113`: hitting target suppresses defender's Reach Advantage on follow-up attacks
                if diff < 0 && (atk.hit_enemies_mask & (1u64 << (tgt_uid.min(63)))) != 0 {
                    diff = 0;
                }
                if diff > 0 {
                    diff = (diff - tgt.def_ri as i32).max(0);
                } else if diff < 0 {
                    let mut eff_off = atk.off_ri as i32;
                    if (atk.perks & PERK_DUELIST) != 0 && atk.has_shield() {
                        eff_off += atk.def_ri as i32;
                    }
                    if (atk.perks & PERK_BATTLE_FORGED) != 0 {
                        eff_off += ((atk.head_arm as i32 + atk.body_arm as i32) / 300).min(2);
                    }
                    if ((atk.perks & PERK_NIMBLE) != 0 && (atk.nimble_hp < 0.999 || atk.nimble_arm < 0.999)) && tgt.stat_initiative() < atk.stat_initiative() {
                        eff_off += 1;
                    }
                    if ((atk.perks & PERK_POISE) != 0 && (atk.poise_hp < 0.999 || atk.poise_arm < 0.999)) && tgt.stat_initiative() < atk.stat_initiative() {
                        eff_off += 1;
                    }
                    diff = (diff + eff_off).min(0);
                }
                if diff != 0 {
                    let abs_d = diff.abs();
                    let mut bonus = 0i32;
                    for k in 0..abs_d {
                        bonus += (5 - k).max(1);
                    }
                    if diff > 0 {
                        msk_add += (bonus + diff * (atk.bonus_ra as i32)) as f32;
                    } else {
                        msk_add += (-bonus + diff * (tgt.bonus_ra as i32)) as f32;
                    }
                }
            }
        }
        let swamp = if b.actor_has_active_swamp_penalty(atk_uid) { 0.75 } else { 1.0 };
        let atk_pos_m = b.actor_swamp_stat_mult(atk_uid) * b.actor_lone_wolf_stat_mult(atk_uid);
        let sin_atk_m = (b.sin_stat_delta(atk_uid) * 2) as f32 * atk.skill_mult();
        let atk_msk = apply_pos_mult_f32(atk.effective_msk_float() + sin_atk_m, atk_pos_m);
        let atk_val = atk_msk + msk_add * atk.skill_mult() * atk_active_m * swamp;
        let tgt_pos_m = b.actor_swamp_stat_mult(tgt_uid) * b.actor_lone_wolf_stat_mult(tgt_uid);
        let tgt_active_def_m = (if b.actor_has_active_swamp_penalty(tgt_uid) { 0.75 } else { 1.0 })
            * (if b.actor_has_active_lone_wolf(tgt_uid) { 1.15 } else { 1.0 });
        let mut def_val = apply_pos_mult_f32((tgt.effective_mdef(adj_sw) + b.sin_stat_delta(tgt_uid) * 2) as f32, tgt_pos_m) + f32::from(b.soul_fear_count(tgt_uid)) * 2.0 * tgt.champion_def_mult() + wight_delta;
        def_val += (duel.defense as f32 + super::talents::guard_bonus(b, tgt_uid)) * tgt.champion_def_mult() * tgt_active_def_m;
        // Gen 88 (#72): `perk.rf_dynamic_duo` (+10 MDef vs enemy that partner attacked, only when lone pair is enabled)
        if (tgt.duo_def_mask & (1u64 << (atk_uid.min(63)))) != 0 && b.is_dynamic_duo_enabled(tgt_uid).is_some() {
            def_val += 10.0;
        }
        // Local `perk.bgp_necro_fly_swarm` (#43): adjacent eligible enemy minions (NOT master!) reduce living defender MDef by 3 each
        if !tgt.is_undead() {
            def_val -= (b.fly_swarm_adj_minions(tgt_uid) * 3) as f32;
        }
        if (tgt.effects & EFF_GHOST_RACIAL) != 0 && d > 1 {
            def_val += ((d - 1) * 10) as f32;
        }
        let ignore_sh_lash = (prof.is_lash
            || ((prof.sec_flags & SEC_FL_DEEP_OR_POUND) != 0
                && (atk.flags2 & FL2_HAS_FLAIL_WEP) != 0
                && (atk.perks2 & PERK2_MAST_FLAIL) != 0))
            && (tgt.effects & EFF_SHIELDWALL) == 0;
        let ignore_sh_shadow = (atk.effects & EFF_BGP_SEAL_SHADOW) != 0
            && tgt.hp >= tgt.hp_max
            && tgt.body_arm >= tgt.body_arm_max
            && tgt.head_arm >= tgt.head_arm_max;
        if (!prof.use_shield || ignore_sh_lash || ignore_sh_shadow) && tgt.has_shield() {
            let (live_sm, _) = tgt.shield_live_def();
            def_val -= (live_sm as f32 * tgt_active_def_m + 1e-4).floor();
        } else if prof.is_heavy_stomp && tgt.has_shield() {
            // Exact `pale_heavy_stomp.nut:59-62`: ignores half of target's shield MDef bonus.
            let (live_sm, _) = tgt.shield_live_def();
            def_val -= (live_sm as f32 * 0.5 * tgt_active_def_m + 1e-4).floor();
        }
        if def_val > 50.0 {
            def_val = 50.0 + (def_val - 50.0) * 0.5;
        }
        // Surround bonus (+5 per extra adjacent hostile, +10 Backstabber; Underdog blocks positive surround)
        let surr_cnt = (surrounded_count(b, tgt_uid) - 1).max(0);
        if surr_cnt > 0 {
            let eff_sb = atk.surr_bonus + if (atk.perks & PERK_BACKSTABBER) != 0 && atk.surr_bonus < 9.5 { 5.0 } else { 0.0 };
            let mut sb = (surr_cnt as f32) * eff_sb - (surr_cnt as f32) * tgt.surr_def;
            if (tgt.perks & PERK_UNDERDOG) != 0 {
                sb = sb.min(0.0);
            }
            to_hit = (atk_val - def_val) + sb;
        } else {
            to_hit = atk_val - def_val;
        }
        to_hit += duel.hit;
    }
    if lvl_diff < 0 {
        to_hit += 10.0;
    } else if lvl_diff > 0 {
        to_hit -= 10.0 * (lvl_diff as f32);
    }
    let to_hit = (to_hit + 1e-6).floor().clamp(5.0, 95.0) as i32;
    if prof.astray { (to_hit - 15).max(5) } else { to_hit }
}

/// Gen 88 (#95): Exact `perk_rf_wear_them_down.nut::onBeingAttacked` defensive reroll chance (`+20%` per active valid status on attacker).
/// Counts the 9 exact statuses: stunned, dazed, rf_rattled, net, sleeping, staggered, rooted, web, rf_worn_down.
#[inline]
pub fn wear_them_down_reroll_chance(atk: &FlatActor, tgt: &FlatActor) -> i32 {
    if (tgt.perks2 & PERK2_WEAR_THEM_DOWN) == 0 {
        return 0;
    }
    let mut cnt = 0i32;
    if atk.is_stunned() { cnt += 1; }
    if atk.daze_turns > 0 || (atk.effects & EFF_DAZED) != 0 { cnt += 1; }
    if atk.rattled_turns > 0 || (atk.effects & EFF_RATTLED) != 0 { cnt += 1; }
    if (atk.effects & EFF_NET) != 0 { cnt += 1; }
    if atk.is_sleeping() { cnt += 1; }
    if atk.stagger_turns > 0 || (atk.effects & EFF_STAGGERED) != 0 { cnt += 1; }
    if (atk.effects & EFF_ROOTED) != 0 { cnt += 1; }
    if (atk.effects & EFF_WEB) != 0 { cnt += 1; }
    if (atk.effects2 & EFF2_WORN_DOWN) != 0 { cnt += 1; }
    (cnt * 20).min(100)
}
