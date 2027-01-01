//! Resolve a skill use, including individual hits and follow-up attacks.

use super::profile::{AttackProfile, deathblow_applies, find_lunge_dest, find_pounce_dest, find_ranged_cover_blocker, ranged_cover_blockers};
use super::accuracy::{calc_hitchance, wear_them_down_reroll_chance};
use super::mount;
use super::movement::settle_push;
use super::damage::{
    vessel_rite,
    between_the_ribs_mult, calc_expected_damage_part_f32, calc_hit_damage_received_opts,
    leverage_applies, receive_hit, resolve_hit, target_has_bear_down_status, target_has_bone_breaker_status,
    webbed_prey_mult,
};
use super::morale::{check_morale_dir, check_struck, low_morale, roll_morale_check};
use super::ghost::{block_ghost_hit, pale_attack_mult, pale_direct_bonus, try_ghost_reform, veil_share};
use super::veterans;
use super::soul::{after_soul_hit, soul_received_mult, spend_soul_protection};
use super::talents;
use super::effects::{
    apply_direct_hp_damage, apply_fly_swarm_action_fatigue, check_command_link_pain_trigger,
    clear_cover_ally_link, consume_offhand_training_if_active, damage_shield, on_actor_used_active_skill,
    on_non_free_skill_executed, trigger_nine_lives_if_eligible, try_apply_shellshocked,
    try_uc_deferred_death, try_uc_rise_from_bones, validate_cover_ally_links, try_apply_grave_chill,
};
use super::shockwave::apply_devastating_shockwave;
use super::death::{
    flush_pending_death_bursts, on_actor_killed, on_actor_killed_ext,
    try_command_link_share_death,
};
use crate::hex::{adj_phalanx_allies, zoc_count_at_layer};
use crate::state::*;
use super::elements::{self, Impact};

/// Gen 89 (#126): `perk.uc_decrepitude` 15% chance on melee hit received by deathless actor
/// to permanently apply `-10` to combat/stat attributes and `0.75x` max HP to a living attacker (1/battle).
#[inline]
fn apply_uc_decrepitude_if_triggered(b: &mut FlatBattleState, def_uid: usize, atk_uid: usize) {
    if b.expected_afterstate_mode || def_uid >= b.n_actors || atk_uid >= b.n_actors || def_uid == atk_uid {
        return;
    }
    if !b.actors[def_uid].is_uc_deathless()
        || (b.actors[def_uid].uc_perks & UCPERK_DECREPITUDE) == 0
        || !b.actors[atk_uid].alive()
        || b.actors[atk_uid].is_undead()
        || b.actors[atk_uid].side == b.actors[def_uid].side
        || (b.actors[atk_uid].effects2 & EFF2_UC_DECREPITUDE) != 0
    {
        return;
    }
    if b.rng.randint(1, 100) <= 15 {
        let a = &mut b.actors[atk_uid];
        a.effects2 |= EFF2_UC_DECREPITUDE;
        a.msk -= 10;
        a.r1_msk_unbaked -= 10.0;
        a.rsk -= 10;
        a.r1_rsk_unbaked -= 10.0;
        a.mdef -= 10;
        a.r1_mdef_unbaked -= 10.0;
        a.rdef -= 10;
        a.r1_rdef_unbaked -= 10.0;
        a.brav = (a.brav - 10).max(0);
        a.add_init_base(-10);
        a.init -= 10;
        a.base_init -= 10;
        a.fat_max = (a.fat_max - 10).max(1);
        a.fat = a.fat.min(a.fat_max);
        a.hp_max = ((a.hp_max as f32) * 0.75).floor().max(1.0) as i16;
        if !a.is_uc_deathless() {
            a.hp = a.hp.min(a.hp_max);
        }
    }
}

/// Gen 89 (#126): UC Necrosavant (`uc_form == 3`) Blood Frenzy on-hit leech (25% adjacent / 10% ranged or lethal)
/// and non-cleaver single bleed opening (`hp_dmg >= 6`).
#[inline]
fn vessel_lifesteal(b: &mut FlatBattleState, uid: usize, hp_dmg: i32) {
    let a = &mut b.actors[uid];
    if a.vessel(2) && a.vessel_tier >= 0 && a.alive() {
        a.heal_hp_uc_aware((hp_dmg as f32 * 0.15).floor() as i16);
    }
}

fn apply_uc_necrosavant_on_hit(
    b: &mut FlatBattleState,
    atk_uid: usize,
    tgt_uid: usize,
    hp_dmg: i32,
    was_bleeding: bool,
    is_cleaver: bool,
) {
    if hp_dmg <= 0 || atk_uid >= b.n_actors || tgt_uid >= b.n_actors {
        return;
    }
    if !b.actors[atk_uid].alive()
        || !b.actors[atk_uid].is_uc_deathless()
        || b.actors[atk_uid].uc_form != 3
        || b.actors[tgt_uid].is_undead()
    {
        return;
    }
    if was_bleeding {
        let tgt_on_map = b.actors[tgt_uid].alive() && b.actors[tgt_uid].tile >= 0;
        let dist = if tgt_on_map && b.actors[atk_uid].tile >= 0 {
            b.map.tile_dist(b.actors[atk_uid].tile, b.actors[tgt_uid].tile)
        } else {
            2
        };
        let pct = if tgt_on_map && dist <= 1 { 0.25 } else { 0.10 };
        let heal = ((hp_dmg as f32) * pct).round() as i16;
        b.actors[atk_uid].heal_hp_uc_aware(heal);
        return;
    }
    if !is_cleaver
        && b.actors[tgt_uid].alive()
        && (b.actors[tgt_uid].flags & FL_IMM_BLEED) == 0
        && hp_dmg >= 6
        && b.actors[tgt_uid].bleed_stacks == 0
    {
        apply_rf_bleed_stacks(b, tgt_uid, 1);
    }
}

// Both the expected and sampled miss paths use the same once-per-skill counter.
pub(crate) fn rebuke_chance(a: &FlatActor, seq: u32) -> i32 {
    if a.rebuke_last_seq == seq { return 0; }
    if a.en_garde_rebuke { return if a.has_shield() { 55 } else { 40 }; }
    if a.perks2 & PERK2_REBUKE == 0 { return 0; }
    if a.has_shield() { return 40; }
    let fat = a.active_skill_fat_cost(a.pri_fat as i16);
    if a.can_afford_skill_fat(fat) { 25 } else { 0 }
}


/// Bleeding stacks of a wounding hit: what the skill itself brings, plus one for cleaver mastery.
/// Slaying a mount, decapitating and disarming bring none of their own; a whip brings two.
fn bleed_stacks_of(atk: &FlatActor, prof: &AttackProfile) -> i8 {
    let cleaver = (atk.flags & FL_HAS_CLEAVER_WEP) != 0;
    let mastery = i8::from(cleaver && (atk.perks & PERK_MAST_CLEAVER) != 0);
    let own = if prof.is_gouge {
        return 3 + i8::from((atk.perks & PERK_MAST_CLEAVER) != 0);
    } else if prof.is_heavy_cleave || prof.is_great_cleave {
        return 2 + i8::from((atk.perks & PERK_MAST_CLEAVER) != 0);
    } else if (prof.slot_wep_meta & SWEP_SLAY_MOUNT) != 0 || prof.is_decap || prof.is_disarm {
        0
    } else if cleaver && !prof.is_ranged && prof.max_r >= 3 {
        2
    } else {
        i8::from(cleaver || prof.is_hyena_bite)
    };
    own + mastery + if prof.is_gash { 3 } else { 0 } + i8::from(prof.is_rupture)
}

/// Shared Reforged `effects.bleeding` stacking helper with per-stack Status Resistance and exact turn threshold morale check.
#[inline]
pub(super) fn apply_rf_bleed_stacks(b: &mut FlatBattleState, tgt_uid: usize, bleed_add: i8) {
    if bleed_add <= 0 || tgt_uid >= b.n_actors || !b.actors[tgt_uid].alive() {
        return;
    }
    if (b.actors[tgt_uid].flags & FL_IMM_BLEED) != 0 || b.actors[tgt_uid].is_undead() {
        return;
    }
    let has_st_res = (b.actors[tgt_uid].perks2 & PERK2_STATUS_RES) != 0;
    let bleed_thr = (3.0 / b.actors[tgt_uid].rf_bleeding_mult()).floor().max(1.0) as u8;
    for _ in 0..bleed_add {
        if has_st_res {
            if b.expected_afterstate_mode {
                if b.actors[tgt_uid].bleed_added_this_turn % 2 == 1 {
                    continue;
                }
            } else if b.rng.randint(1, 100) <= 50 {
                continue;
            }
        }
        b.actors[tgt_uid].bleed_stacks = b.actors[tgt_uid].bleed_stacks.saturating_add(1).min(60);
        b.actors[tgt_uid].bleed_turns = 1;
        let prev_added = b.actors[tgt_uid].bleed_added_this_turn;
        let new_added = prev_added.saturating_add(1);
        b.actors[tgt_uid].bleed_added_this_turn = new_added;
        if prev_added < bleed_thr && new_added >= bleed_thr {
            let diff = (-40.0 * (1.0 - b.actors[tgt_uid].hp_pct())).floor() as i32;
            check_morale_dir(b, tgt_uid, -1, diff);
        }
    }
}

#[inline]
fn is_cutting_attack(atk: &FlatActor, prof: &AttackProfile) -> bool {
    if (prof.dmg_meta & SDMG_KNOWN) != 0 {
        return (prof.dmg_meta & SDMG_CUTTING) != 0;
    }
    if prof.is_heavy_cleave
        || prof.is_great_cleave
        || prof.is_gash
        || prof.is_gouge
        || prof.is_decap
        || prof.is_split_man
    {
        return true;
    }
    let non_cut_sec = SEC_FL_SWORD_THRUST
        | SEC_FL_BLUNT_DMG
        | SEC_FL_MIN10_ARMOR_ONLY
        | SEC_FL_DEEP_OR_POUND
        | SEC_FL_DEEP_IMPACT;
    !prof.is_ranged
        && !prof.is_stun
        && !prof.is_knockback
        && !prof.is_repel
        && !prof.is_pummel
        && !prof.is_puncture
        && !prof.is_crush_armor
        && !prof.is_lash
        && !prof.is_shield_bash
        && !prof.is_disarm
        && !prof.is_hook
        && !prof.is_vampire_bite
        && !prof.is_zombie_orc_bite
        && (prof.sec_flags & non_cut_sec) == 0
        && atk.pri_is_pierce == 0
        && ((atk.flags2 & FL2_HAS_SWORD_WEP) != 0
            || (atk.flags & FL_HAS_CLEAVER_WEP) != 0
            || atk.wep_is_axe != 0
            || atk.pri_is_axe_chop != 0)
}

#[inline]
fn is_cleaver_attack(atk: &FlatActor, prof: &AttackProfile) -> bool {
    if (prof.slot_wep_meta & SWEP_CLEAVER) != 0 {
        return true;
    }
    if prof.is_heavy_cleave || prof.is_great_cleave || prof.is_gouge || prof.is_decap {
        return true;
    }
    atk.pri_is_wep != 0
        && (atk.flags & FL_HAS_CLEAVER_WEP) != 0
        && !prof.is_vampire_bite
        && !prof.is_zombie_orc_bite
}

#[inline]
fn is_axe_attack(atk: &FlatActor, prof: &AttackProfile) -> bool {
    if (prof.slot_wep_meta & SWEP_AXE) != 0 {
        return true;
    }
    atk.pri_is_wep != 0
        && (atk.wep_is_axe != 0 || atk.pri_is_axe_chop != 0 || prof.is_split_man)
        && !prof.is_vampire_bite
        && !prof.is_zombie_orc_bite
}

/// Resolve one combat attack roll & damage application (consumes AP/Fatigue/Ammo).
pub fn execute_attack(b: &mut FlatBattleState, atk_uid: usize, tgt_uid: usize, prof: &AttackProfile) -> bool {
    execute_attack_report_hit(b, atk_uid, tgt_uid, prof).0
}

/// Resolve one combat attack and return `(executed, landed_hit)` where `landed_hit` is `true`
/// on a non-missed, non-ward-blocked primary hit (including armor-only hits).
pub fn execute_attack_report_hit(
    b: &mut FlatBattleState,
    atk_uid: usize,
    tgt_uid: usize,
    prof: &AttackProfile,
) -> (bool, bool) {
    if atk_uid >= b.n_actors || tgt_uid >= b.n_actors { return (false, false); }
    let mut discounted;
    let prof = if b.actors[atk_uid].soul.steps_bonus() > 0.0 && prof.fat_cost > 0 {
        let a = &b.actors[atk_uid];
        discounted = *prof;
        discounted.fat_cost = a.soul.attack_fatigue(if prof.fat_is_final { prof.fat_cost } else { a.active_skill_fat_cost(prof.fat_cost) });
        discounted.fat_is_final = true;
        &discounted
    } else { prof };
    let orig_tgt_tile = b.actors[tgt_uid].tile;
    let pre_ap_cost = prof.ap_cost;
    if !prof.later_hit && !prof.is_whirl_extra {
        b.skill_exec_seq = b.skill_exec_seq.wrapping_add(1).max(1);
    }
    let mut landing = orig_tgt_tile;
    let armor_of = |t: &FlatActor| [(t.body_arm, t.body_arm_max), (t.head_arm, t.head_arm_max)];
    let armor_before = armor_of(&b.actors[tgt_uid]);
    let mut last_bb_hit: Option<(usize, i32, bool, bool)> = None;
    let mut landed_hit = false;
    let executed = if prof.is_rending_pounce && !prof.later_hit {
        let a = &b.actors[atk_uid];
        if a.is_rooted() || a.pounce_used_round == b.round {
            return (false, false);
        }
        let chk_fat = if prof.fat_is_final { prof.fat_cost } else { a.active_skill_fat_cost(prof.fat_cost) };
        if a.ap < prof.ap_cost || !a.can_afford_skill_fat(chk_fat) {
            return (false, false);
        }
        let n_hits = ((a.stat_initiative() / 60.0).floor() as i32).max(1);
        let mut hit_profile = *prof;
        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
        let mut hit = execute_attack_hit(b, atk_uid, tgt_uid, &hit_profile, &mut last_bb_hit, &mut landing, &mut landed_hit);
        hit_profile.ap_cost = 0;
        hit_profile.fat_cost = 0;
        hit_profile.later_hit = true;
        for _ in 1..n_hits {
            if !b.actors[atk_uid].alive() || !b.actors[tgt_uid].alive() { break; }
            hit |= execute_attack_hit(b, atk_uid, tgt_uid, &hit_profile, &mut last_bb_hit, &mut landing, &mut landed_hit);
        }
        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
        if b.death_burst_defer_depth == 0 {
            flush_pending_death_bursts(b);
        }
        hit
    } else if !prof.cascade || prof.nether_step || prof.ghost_touch || prof.is_aoe || prof.is_stun || prof.is_disarm
        || prof.is_decap || prof.is_knockback || prof.is_hook || prof.is_pummel || prof.is_repel || prof.is_puncture {
        execute_attack_hit(b, atk_uid, tgt_uid, prof, &mut last_bb_hit, &mut landing, &mut landed_hit)
    } else {
        let a = &b.actors[atk_uid];
        let chk_fat = if prof.fat_is_final { prof.fat_cost } else { a.active_skill_fat_cost(prof.fat_cost) };
        if a.ap < prof.ap_cost || !a.can_afford_skill_fat(chk_fat) {
            return (false, false);
        }
        let mut hit_profile = *prof;
        hit_profile.dmg_mult /= 3.0;
        hit_profile.use_shield = false;
        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
        let mut hit = execute_attack_hit(b, atk_uid, tgt_uid, &hit_profile, &mut last_bb_hit, &mut landing, &mut landed_hit);
        hit_profile.ap_cost = 0;
        hit_profile.fat_cost = 0;
        hit_profile.later_hit = true;
        for _ in 1..3 {
            if !b.actors[atk_uid].alive() || !b.actors[tgt_uid].alive() { break; }
            hit |= execute_attack_hit(b, atk_uid, tgt_uid, &hit_profile, &mut last_bb_hit, &mut landing, &mut landed_hit);
        }
        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
        if b.death_burst_defer_depth == 0 {
            flush_pending_death_bursts(b);
        }
        hit
    };
    // Gen 88 (#81): `perk.rf_bone_breaker` executes once post-skill (`onAnySkillExecuted`) using the
    // last landed hit's info, checking Mace + Blunt + 5-status target and rolling 1H 50% BEFORE
    // registering `RF_isNewSkillUseOrEntity` (`bone_breaker_hit_mask`) and `__TargetsThisTurn`.
    // `weapon.onDamageDealt`: the lances of brothers wear on solid armor like any weapon.
    if executed && !prof.later_hit && !prof.is_whirl_extra {
        #[cfg(feature = "decision-trace")]
        if !prof.is_free_counter && !prof.is_aoe && prof.ap_cost>0 {
            crate::policy::observation::mark(b,atk_uid,prof.source_slot,"",tgt_uid as i16,orig_tgt_tile);
        }
        b.actors[atk_uid].soul.strides = 0;
    }
    if landed_hit && b.actors[atk_uid].lance.held && prof.dmg_meta & SDMG_IS_WEAPON != 0 && b.actor_is_player_controlled(atk_uid) {
        let after = armor_of(&b.actors[tgt_uid]);
        if armor_before.iter().zip(after).any(|(was, now)| was.1 >= 50 && was.0 - now.0 >= 5) {
            b.actors[atk_uid].wear_lance(WEAPON_WEAR_ON_HIT);
        }
    }
    if executed && prof.slot_wep_meta & SWEP_CENSER != 0 {
        super::bursts::swing_censer(b, orig_tgt_tile);
    }
    if executed && prof.is_corpse_shot && landing >= 0 {
        b.place_shot(landing as usize);
    }
    if executed {
        if let Some((actual_tgt, hp_dmg, is_blunt_atk, last_is_head)) = last_bb_hit {
            if !prof.is_crush_armor
                && is_blunt_atk
                && (b.actors[atk_uid].perks2 & PERK2_BONE_BREAKER) != 0
                && (b.actors[atk_uid].flags2 & FL2_HAS_MACE_WEP) != 0
                && b.actors[actual_tgt].alive()
                && (b.actors[actual_tgt].effects & EFF_GHOST_RACIAL) == 0
                && (b.actors[actual_tgt].perks2 & PERK2_IMM_INJURY) == 0
                && target_has_bone_breaker_status(&b.actors[actual_tgt])
            {
                let bb_bit = 1u64 << (actual_tgt.min(63));
                if b.actors[atk_uid].bone_breaker_last_seq != b.skill_exec_seq {
                    b.actors[atk_uid].bone_breaker_last_seq = b.skill_exec_seq;
                    b.actors[atk_uid].bone_breaker_hit_mask = 0;
                }
                if (b.actors[atk_uid].bone_breaker_turn_mask & bb_bit) == 0 {
                    let bb_roll_ok = if b.actors[atk_uid].is_2h() {
                        true
                    } else if b.expected_afterstate_mode {
                        false
                    } else {
                        b.rng.randint(1, 100) <= 50
                    };
                    if bb_roll_ok {
                        if (b.actors[atk_uid].bone_breaker_hit_mask & bb_bit) == 0 {
                            b.actors[atk_uid].bone_breaker_hit_mask |= bb_bit;
                            b.actors[atk_uid].bone_breaker_turn_mask |= bb_bit;
                            // Gen 88 Round 5.3 (#81): Exact per-body-part Blunt injury pool (`MV_selectInjury` / `ExcludedInjuries`)
                            if hp_dmg > 0 && b.actors[actual_tgt].has_avail_blunt_injury(last_is_head) {
                                b.actors[actual_tgt].consume_blunt_injury(last_is_head);
                            }
                        }
                    }
                }
            }
        }
    }
    // Gen 88 Round 5 (#73/#74/#75/#77/#82) & Round 6 (#89): Post-execution perk hooks on non-free active attacks
    if executed
        && !prof.later_hit
        && !prof.is_free_counter
        && !prof.is_follow_up
        && !prof.is_whirl_extra
        && !prof.is_flail_spin_extra
    {
        let is_throw_atk = prof.is_ranged && (b.actors[atk_uid].flags & FL_IS_THROW) != 0;
        on_non_free_skill_executed(
            b,
            atk_uid,
            pre_ap_cost,
            true,
            prof.is_ranged,
            prof.is_aoe,
            prof.is_quick_shot,
            is_throw_atk,
        );
    }
    // Gen 88 (#93): `perk.rf_retribution` clears after full attack skill execution (including misses);
    // multi-target AoE loops set `defer_aoe_retrib_clear = true` and clear right after their target loop.
    if executed
        && !prof.defer_aoe_retrib_clear
        && !prof.later_hit
        && !prof.is_whirl_extra
        && !prof.is_flail_spin_extra
    {
        b.actors[atk_uid].retribution_stacks = 0;
    }
    // Gen 88 (#49): `perk.rf_whirling_death` stacks uncapped even on miss (if both alive), and on active 1H flail turn
    // fires a free 0.50x attack against a random adjacent lower-reach enemy != primary target!
    if executed
        && !prof.is_ranged
        && !prof.later_hit
        && !prof.is_whirl_extra
        && !prof.is_flail_spin_extra
        && (b.actors[atk_uid].perks2 & PERK2_WHIRLING_DEATH) != 0
        && (b.actors[atk_uid].flags2 & FL2_HAS_FLAIL_WEP) != 0
        && b.actors[atk_uid].alive()
        && b.actors[tgt_uid].alive()
    {
        b.actors[atk_uid].whirling_death_stacks = b.actors[atk_uid].whirling_death_stacks.saturating_add(1);
        if b.active_uid == atk_uid as i16 && !prof.is_free_counter && !b.actors[atk_uid].is_2h() {
            let my_tile = b.actors[atk_uid].tile;
            let tgt_tile = b.actors[tgt_uid].tile;
            let my_side = b.actors[atk_uid].side;
            let atk_air = b.actors[atk_uid].is_airborne();
            let my_reach = b.actors[atk_uid].effective_reach(adj_phalanx_allies(b, atk_uid));
            if my_tile >= 0 && (my_tile as usize) < b.map.n_tiles {
                let my_lvl = b.map.levels[my_tile as usize];
                let mut cands = [0usize; 6];
                let mut nc = 0usize;
                for d in 0..6 {
                    let nb = b.map.neighbors[my_tile as usize][d];
                    if nb >= 0
                        && nb != tgt_tile
                        && b.occ_actor[nb as usize] >= 0
                        && (atk_air || (b.map.levels[nb as usize] - my_lvl).abs() <= 1)
                    {
                        let eu = b.occ_actor[nb as usize] as usize;
                        if eu != tgt_uid
                            && b.actors[eu].alive()
                            && b.actors[eu].is_airborne() == atk_air
                            && !b.actors[eu].non_combatant()
                            && b.actors[eu].side != my_side
                        {
                            let er = b.actors[eu].effective_reach(adj_phalanx_allies(b, eu));
                            if er < my_reach {
                                cands[nc] = eu;
                                nc += 1;
                            }
                        }
                    }
                }
                if nc > 0 {
                    let pick = if b.expected_afterstate_mode {
                        let mut best_u = cands[0];
                        for &cu in &cands[1..nc] {
                            if b.actors[cu].hp < b.actors[best_u].hp
                                || (b.actors[cu].hp == b.actors[best_u].hp && cu < best_u)
                            {
                                best_u = cu;
                            }
                        }
                        best_u
                    } else {
                        cands[b.rng.randint(0, (nc - 1) as i32) as usize]
                    };
                    let mut p_wd = *prof;
                    p_wd.ap_cost = 0;
                    p_wd.fat_cost = 0;
                    p_wd.fat_is_final = true;
                    p_wd.dmg_mult *= 0.50;
                    p_wd.is_whirl_extra = true;
                    p_wd.later_hit = false;
                    p_wd.is_aoe = false;
                    let _ = execute_attack(b, atk_uid, pick, &p_wd);
                }
            }
        }
    }
    // Gen 88 (#78): `perk.rf_flail_spinner` — on active-turn non-free Flail attack (hit OR miss),
    // 50% chance to fire the same skill for free at 0.50x damage against the same target (if alive & on same tile).
    if executed
        && !prof.is_ranged
        && !prof.later_hit
        && !prof.is_free_counter
        && !prof.is_follow_up
        && !prof.is_whirl_extra
        && !prof.is_flail_spin_extra
        && b.active_uid == atk_uid as i16
        && (b.actors[atk_uid].perks2 & PERK2_FLAIL_SPINNER) != 0
        && (b.actors[atk_uid].flags2 & FL2_HAS_FLAIL_WEP) != 0
        && b.actors[atk_uid].alive()
        && b.actors[tgt_uid].alive()
        && b.actors[tgt_uid].tile == orig_tgt_tile
        && (b.expected_afterstate_mode || b.rng.randint(1, 100) <= 50)
    {
        let mut p_fs = *prof;
        p_fs.ap_cost = 0;
        p_fs.fat_cost = 0;
        p_fs.fat_is_final = true;
        // In expected afterstate mode, 50% proc chance * 0.50x damage = deterministic 0.25x expected extra strike.
        p_fs.dmg_mult *= if b.expected_afterstate_mode { 0.25 } else { 0.50 };
        p_fs.is_flail_spin_extra = true;
        p_fs.later_hit = false;
        let _ = execute_attack(b, atk_uid, tgt_uid, &p_fs);
    }
    if executed {
        super::doubles::after_attack(b, atk_uid, tgt_uid, orig_tgt_tile, prof);
    }
    if executed && landed_hit && prof.front_id != 0 {
        let (target,head)=last_bb_hit.map(|h|(h.0,h.3)).unwrap_or((tgt_uid,false));
        super::frontier::hit(b,atk_uid,target,prof.front_id,head);
    }
    (executed, landed_hit)
}

/// Exact `pale_heavy_stomp.nut::onTargetHit` 50% adjacent Body Blunt splash + Stagger:
/// picks 1 random living enemy adjacent to `hit_tile` (excluding `primary_tgt`) in stochastic mode,
/// or distributes `p_eff / victims.len()` deterministically in `expected_afterstate` mode.
fn apply_pale_heavy_stomp_splash(
    b: &mut FlatBattleState,
    atk_uid: usize,
    primary_tgt: usize,
    hit_tile: i16,
    prof: &AttackProfile,
    raw_reg: f32,
    raw_arm: f32,
    dir_m: f32,
    expected_prob: Option<f32>,
) {
    if atk_uid >= b.n_actors || hit_tile < 0 || (hit_tile as usize) >= b.map.n_tiles {
        return;
    }
    let atk_side = b.actors[atk_uid].side;
    let mut victims: [usize; 6] = [0; 6];
    let mut n_vic = 0usize;
    for dir in 0..6 {
        let nb = b.map.neighbors[hit_tile as usize][dir];
        if nb < 0 || (nb as usize) >= b.map.n_tiles {
            continue;
        }
        let occ = b.occ_actor[nb as usize];
        if occ < 0 {
            continue;
        }
        let vu = occ as usize;
        if vu < b.n_actors
            && vu != primary_tgt
            && b.actors[vu].alive()
            && b.actors[vu].side != atk_side
            && b.actors[vu].same_layer(&b.actors[atk_uid])
        {
            victims[n_vic] = vu;
            n_vic += 1;
        }
    }
    if n_vic == 0 {
        return;
    }
    let atk_snap = b.actors[atk_uid];
    if let Some(p_eff) = expected_prob {
        let w = p_eff / (n_vic as f32);
        for &vu in &victims[..n_vic] {
            if !b.actors[vu].alive() {
                continue;
            }
            let doom_sp = b.doom_guidance_mult(vu, Some(atk_uid), false);
            let (sp_hp_f, sp_arm_f) = calc_expected_damage_part_f32(
                &b.actors[vu],
                &atk_snap,
                prof,
                false,
                raw_reg * 0.50,
                raw_arm * 0.50,
                dir_m,
                false,
                doom_sp,
            );
            let arm_d = (sp_arm_f * w).round() as i32;
            let hp_d = (sp_hp_f * w).round() as i32;
            let mummy_cov = b.actors[vu].is_uc_mummy_part_covered(false);
            let applied_arm = if mummy_cov {
                let a_loss = (b.actors[vu].uc_mummy_shell[0] as i32).min(arm_d.max(0));
                b.actors[vu].uc_mummy_shell[0] = (b.actors[vu].uc_mummy_shell[0] - a_loss as i16).max(0);
                a_loss
            } else {
                let a_loss = (b.actors[vu].body_arm as i32).min(arm_d.max(0));
                b.actors[vu].body_arm = (b.actors[vu].body_arm - a_loss as i16).max(0);
                a_loss
            };
            b.actors[vu].apply_hp_damage_uc_aware(hp_d as i16);
            super::uc_cloud::on_hit(b, vu, hp_d + applied_arm);
            talents::on_wounded(b, vu, hp_d);
            if atk_side == 0 {
                b.p_dmg += hp_d + applied_arm;
            } else {
                b.e_dmg += hp_d + applied_arm;
            }
            try_ghost_reform(&mut b.actors[vu]);
            if b.actors[vu].hp <= 0 && (b.actors[vu].perks & PERK_PALE_UNLIFE) != 0 && b.actors[vu].unlife_used == 0 {
                b.actors[vu].unlife_used = 1;
                if b.actors[vu].is_uc_deathless() {
                    b.actors[vu].set_uc_pool_pct(0.30);
                } else {
                    b.actors[vu].hp = ((b.actors[vu].hp_max as f32) * 0.30).floor().max(1.0) as i16;
                }
            }
            trigger_nine_lives_if_eligible(b, vu);
            if b.actors[vu].hp <= 0 {
                let _ = try_uc_rise_from_bones(b, vu) || try_uc_deferred_death(b, vu);
            }
            if b.actors[vu].hp <= 0 {
                let _ = try_command_link_share_death(b, vu, hp_d);
            }
            if b.actors[vu].hp <= 0 {
                on_actor_killed_ext(b, Some(atk_uid), vu, false, false, false);
            } else if (p_eff >= 0.50 && n_vic == 1) || w >= 0.35 {
                b.stagger(vu);
            }
        }
    } else {
        let pick = if n_vic == 1 {
            0usize
        } else {
            b.rng.randint(0, (n_vic - 1) as i32) as usize
        };
        let vu = victims[pick];
        if !b.actors[vu].alive() {
            return;
        }
        let mut s_reg = raw_reg * 0.50;
        let mut s_arm = raw_arm * 0.50;
        if b.actors[vu].bone_arm_pool > 0 && s_reg > 0.0 {
            let pool = b.actors[vu].bone_arm_pool as f32;
            let absorb = pool.min(s_reg);
            let frac_rem = ((s_reg - absorb) / s_reg).max(0.0);
            s_reg -= absorb;
            s_arm *= frac_rem;
            b.actors[vu].bone_arm_pool = (b.actors[vu].bone_arm_pool - absorb.round() as i16).max(0);
        }
        let doom_sp = b.doom_guidance_mult(vu, Some(atk_uid), false);
        let (sp_hp, sp_arm) = calc_hit_damage_received_opts(
            &b.actors[vu],
            &atk_snap,
            prof,
            false,
            s_reg,
            s_arm,
            dir_m,
            false,
            doom_sp,
        );
        let mummy_cov = b.actors[vu].is_uc_mummy_part_covered(false);
        let applied_arm = if mummy_cov {
            let a_loss = (b.actors[vu].uc_mummy_shell[0] as i32).min(sp_arm.max(0));
            b.actors[vu].uc_mummy_shell[0] = (b.actors[vu].uc_mummy_shell[0] - a_loss as i16).max(0);
            a_loss
        } else {
            let a_loss = (b.actors[vu].body_arm as i32).min(sp_arm.max(0));
            b.actors[vu].body_arm = (b.actors[vu].body_arm - a_loss as i16).max(0);
            a_loss
        };
        let pre_hp = b.actors[vu].hp as i32;
        b.actors[vu].apply_hp_damage_uc_aware(sp_hp as i16);
        super::uc_cloud::on_hit(b, vu, sp_hp + applied_arm);
        talents::on_wounded(b, vu, sp_hp);
        if atk_side == 0 {
            b.p_dmg += sp_hp + applied_arm;
        } else {
            b.e_dmg += sp_hp + applied_arm;
        }
        try_ghost_reform(&mut b.actors[vu]);
        if b.actors[vu].hp <= 0 && (b.actors[vu].perks & PERK_PALE_UNLIFE) != 0 && b.actors[vu].unlife_used == 0 {
            b.actors[vu].unlife_used = 1;
            if b.actors[vu].is_uc_deathless() {
                b.actors[vu].set_uc_pool_pct(0.30);
            } else {
                b.actors[vu].hp = ((b.actors[vu].hp_max as f32) * 0.30).floor().max(1.0) as i16;
            }
        }
        trigger_nine_lives_if_eligible(b, vu);
        if b.actors[vu].hp <= 0 {
            let _ = try_uc_rise_from_bones(b, vu) || try_uc_deferred_death(b, vu);
        }
        if b.actors[vu].hp <= 0 {
            let _ = try_command_link_share_death(b, vu, sp_hp);
        }
        if b.actors[vu].hp <= 0 {
            on_actor_killed_ext(b, Some(atk_uid), vu, false, false, false);
        } else {
            b.stagger(vu);
            if sp_hp >= 15 && pre_hp > 0 {
                if talents::feels_wound(&b.actors[vu], sp_hp) { check_struck(b, Some(atk_uid), vu); }
            }
        }
    }
}

/// Gen 88 Stage 2: Deterministic expected-damage attack resolution for neural prior afterstate construction
/// (`compute_afterstate_rs(..., expected_afterstate = true)`). Eliminates single-seed hit/miss & head/body
/// lottery variance while preserving exact AP/Fat/Ammo costs, ranged cover expectation, Riposte risk,
/// and lethal/Berserk thresholds strictly when expected remaining HP <= 0.
fn execute_attack_hit_expected(
    b: &mut FlatBattleState,
    atk_uid: usize,
    tgt_uid: usize,
    prof: &AttackProfile,
    prob_scale: f32,
    skip_costs: bool,
    bb_last_hit: &mut Option<(usize, i32, bool, bool)>,
    landed_hit: &mut bool,
) -> bool {
    let (mut blow, mut landed) = (None, false);
    let done = resolve_expected_hit(b, atk_uid, tgt_uid, prof, prob_scale, skip_costs, bb_last_hit, &mut landed, &mut blow);
    if done && b.active_uid == atk_uid as i16 { b.actors[atk_uid].fangs_ready = false; }
    finish_blow(b, [atk_uid, tgt_uid], blow, prof, landed);
    *landed_hit |= landed;
    done
}

/// Per-hit shield damage of `actives.throw_spear` against `tgt` (`+25%` vs cavalry).
#[inline]
pub fn throw_spear_shield_damage(atk: &FlatActor, tgt: &FlatActor) -> i16 {
    let base = f32::from(atk.sh_dmg as i16).max(32.0);
    if tgt.mount.is_cavalry() {
        (base * 1.25).round() as i16
    } else {
        base as i16
    }
}

/// `throw_spear.onUse` against a shield (+40 fatigue in Reforged). `share`: how likely the throw is at all.
fn lodge_in_shield(b: &mut FlatBattleState, atk_uid: usize, tgt_uid: usize, prof: &AttackProfile, share: f32) {
    let per_hit = f32::from(throw_spear_shield_damage(&b.actors[atk_uid], &b.actors[tgt_uid]));
    let dealt = prof.fatigue_dealt(&b.actors[atk_uid]);
    b.actors[tgt_uid].tire_expected(8.0 * dealt * share, 0.0);
    damage_shield(b, tgt_uid, (per_hit * share).round() as i16);
}

/// Runs what the perks of both do after the blow, whichever way it went.
fn finish_blow(b: &mut FlatBattleState, [atk_uid, tgt_uid]: [usize; 2], blow: Option<talents::Blow>, prof: &AttackProfile, landed: bool) {
    if let Some(blow) = blow {
        talents::after_blow(b, atk_uid, blow, prof, landed);
    }
    talents::shake_off(&mut b.actors[atk_uid], prof);
    if !landed || !b.actors[atk_uid].alive() {
        return;
    }
    if prof.dazes && b.actors[tgt_uid].alive() {
        b.daze(tgt_uid, 2);
    }
    if b.actors[atk_uid].talents.has(Talent::Lightning) && prof.is_sword_blow() {
        super::beasts::chain_lightning(b, atk_uid, tgt_uid);
    }
    if !prof.is_ranged
        && !prof.later_hit
        && b.actors[atk_uid].talents.has(Talent::Kingfisher)
        && b.actors[tgt_uid].alive()
    {
        let hc = calc_hitchance(b, atk_uid, tgt_uid, prof);
        let _ = super::flight::apply_kingfisher_melee_net(b, atk_uid, tgt_uid, prof, hc);
    }
}

fn resolve_expected_hit(
    b: &mut FlatBattleState,
    atk_uid: usize,
    tgt_uid: usize,
    prof: &AttackProfile,
    prob_scale: f32,
    skip_costs: bool,
    bb_last_hit: &mut Option<(usize, i32, bool, bool)>,
    landed_hit: &mut bool,
    blow: &mut Option<talents::Blow>,
) -> bool {
    if prob_scale <= 1e-4 || !b.actors[atk_uid].alive() || !b.actors[tgt_uid].alive() {
        return false;
    }
    if !prof.is_ranged && !b.actors[atk_uid].same_layer(&b.actors[tgt_uid]) {
        return false;
    }
    if !skip_costs {
        if b.actors[atk_uid].ap < prof.ap_cost {
            return false;
        }
        let eff_fat = if prof.fat_is_final {
            prof.fat_cost
        } else {
            b.actors[atk_uid].active_skill_fat_cost(prof.fat_cost)
        };
        if !b.actors[atk_uid].can_afford_skill_fat(eff_fat) {
            return false;
        }
        if prof.is_lunge || (prof.is_rending_pounce && !prof.later_hit) {
            if b.actors[atk_uid].is_rooted() {
                return false;
            }
            let old_t = b.actors[atk_uid].tile;
            let lunge_dest = if prof.is_rending_pounce {
                find_pounce_dest(b, old_t, b.actors[tgt_uid].tile)
            } else {
                find_lunge_dest(b, old_t, b.actors[tgt_uid].tile, prof.max_r)
            };
            if lunge_dest < 0 {
                return false;
            }
            if prof.is_rending_pounce {
                b.actors[atk_uid].pounce_used_round = b.round;
            }
            if old_t >= 0 && (old_t as usize) < b.map.n_tiles {
                b.occ_actor[old_t as usize] = -1;
            }
            b.occ_actor[lunge_dest as usize] = atk_uid as i16;
            b.actors[atk_uid].tile = lunge_dest;
            b.actors[atk_uid].tiles_moved += 1;
            b.actors[atk_uid].deep_cuts_target_uid = -1;
            b.actors[atk_uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
            clear_cover_ally_link(b, atk_uid);
            b.refresh_dynamic_auras();
            if !prof.is_free_counter {
                b.actors[atk_uid].clear_gain_ground_tiles();
            }
        }
        let is_devastating_blow = prof.is_devastating || (prof.sec_flags & SEC_FL_DEVASTATING_BLOW) != 0;
        if is_devastating_blow && !prof.later_hit {
            b.actors[atk_uid].devastating_cd_until = b.round.saturating_add(2);
        }
        b.actors[atk_uid].ap -= prof.ap_cost;
        b.actors[atk_uid].spend_skill_fat(eff_fat);
        b.actors[atk_uid].uc_attacked_this_turn = 1;
        b.actors[tgt_uid].struck_at = b.actors[tgt_uid].struck_at.saturating_add(1);
        if prof.is_flames() {
            b.actors[atk_uid].burn_out_lance();
        }
        if !prof.later_hit && !prof.is_free_counter {
            apply_fly_swarm_action_fatigue(b, atk_uid);
        }
        b.actors[atk_uid].used_skill = 1;
        if !prof.later_hit && !prof.is_free_counter {
            b.actors[atk_uid].passing_step_ready = 0;
        }
        on_actor_used_active_skill(b, atk_uid, prof.is_free_counter || prof.later_hit);
        if !prof.later_hit
            && !prof.is_free_counter
            && !prof.is_whirl_extra
            && !prof.is_flail_spin_extra
            && !prof.is_follow_up
        {
            if (b.actors[atk_uid].perks2 & PERK2_DEEP_CUTS) != 0 {
                let active_ok = b.active_uid < 0 || b.active_uid == atk_uid as i16;
                let cut_pre = is_cutting_attack(&b.actors[atk_uid], prof);
                let tgt_bleed_imm = (b.actors[tgt_uid].flags & FL_IMM_BLEED) != 0 || b.actors[tgt_uid].is_undead();
                if !active_ok
                    || !cut_pre
                    || tgt_bleed_imm
                    || b.actors[atk_uid].deep_cuts_target_uid != tgt_uid as i16
                {
                    b.actors[atk_uid].deep_cuts_target_uid = -1;
                }
            }
            if (prof.slot_wep_meta & SWEP_OFFHAND_ITEM) != 0
                || prof.is_shield_bash
                || (prof.is_knockback
                    && b.actors[atk_uid].has_shield()
                    && (b.actors[atk_uid].tac_abil_mask & TAC_SM_KICK) == 0)
            {
                consume_offhand_training_if_active(b, atk_uid);
            }
        }
        if prof.is_ranged && prof.front_id != FrontSkill::OrcShamanTotemGaze as u8 && !prof.is_corpse_shot && prof.mount_strike == super::profile::MountStrike::None {
            if prof.is_handgonne || b.actors[atk_uid].flags & FL_IS_XBOW != 0 {
                b.actors[atk_uid].flags &= !FL_IS_LOADED;
            } else if b.actors[atk_uid].ammo > 0 {
                b.actors[atk_uid].ammo -= 1;
            }
        }
    }

    let tgt_tile_orig = b.actors[tgt_uid].tile;
    let is_devastating_blow = prof.is_devastating || (prof.sec_flags & SEC_FL_DEVASTATING_BLOW) != 0;
    let had_cheap_trick = (b.actors[atk_uid].effects & EFF_CHEAP_TRICK) != 0;
    let had_between_eyes = !prof.is_ranged && (b.actors[atk_uid].effects & EFF_BETWEEN_THE_EYES) != 0;

    if prof.lodges_in_shield_of(&b.actors[tgt_uid]) {
        lodge_in_shield(b, atk_uid, tgt_uid, prof, prob_scale);
        return true;
    }

    // Ranged cover expectation: split probability between intervening blocker and intended target.
    let mut ranged_unobstructed = true;
    let mut main_scale = prob_scale;
    if prof.is_ranged && !skip_costs && !prof.is_aoe && !prof.astray {
        let used_ta = (b.actors[atk_uid].effects & EFF_TAKE_AIM) != 0 && (b.actors[atk_uid].flags & FL_IS_XBOW) != 0;
        b.actors[atk_uid].effects &= !EFF_TAKE_AIM;
        if !used_ta {
            if let Some(bu) = find_ranged_cover_blocker(b, atk_uid, tgt_uid) {
                ranged_unobstructed = false;
                let div_frac = veterans::blocked_share(b, atk_uid, tgt_uid);
                main_scale = prob_scale * (1.0 - div_frac);
                let mut div_prof = *prof;
                div_prof.ap_cost = 0;
                div_prof.fat_cost = 0;
                div_prof.fat_is_final = true;
                div_prof.astray = true;
                let mut dummy_bb = None;
                let mut dummy_hit = false;
                let _ = execute_attack_hit_expected(b, atk_uid, bu, &div_prof, prob_scale * div_frac, true, &mut dummy_bb, &mut dummy_hit);
                if !b.actors[atk_uid].alive() || !b.actors[tgt_uid].alive() {
                    return true;
                }
            }
        }
    }

    let actual_tgt = tgt_uid;
    if (b.actors[atk_uid].perks & PERK_OVERWHELM) != 0
        && b.actors[actual_tgt].is_turn_done == 0
        && main_scale >= 0.25
    {
        b.overwhelm(actual_tgt);
    }

    // Bone Thorns applies unconditionally on melee attacks (hit or miss).
    if !skip_costs
        && !prof.is_ranged
        && b.actors[actual_tgt].bone_arm_pool > 0
        && b.actors[actual_tgt].bone_thorns > 0
        && b.actors[atk_uid].side != b.actors[actual_tgt].side
    {
        let thorns = b.actors[actual_tgt].bone_thorns;
        b.actors[atk_uid].apply_hp_damage_uc_aware(thorns);
        if b.actors[actual_tgt].side == 0 { b.p_dmg += thorns as i32; } else { b.e_dmg += thorns as i32; }
        if b.actors[atk_uid].hp <= 0 {
            if (b.actors[atk_uid].perks & PERK_PALE_UNLIFE) != 0 && b.actors[atk_uid].unlife_used == 0 {
                b.actors[atk_uid].unlife_used = 1;
                if b.actors[atk_uid].is_uc_deathless() {
                    b.actors[atk_uid].set_uc_pool_pct(0.30);
                } else {
                    b.actors[atk_uid].hp = ((b.actors[atk_uid].hp_max as f32) * 0.30).floor().max(1.0) as i16;
                }
            } else if trigger_nine_lives_if_eligible(b, atk_uid) {
            } else if try_uc_rise_from_bones(b, atk_uid) {
            } else if try_uc_deferred_death(b, atk_uid) {
            }
            if b.actors[atk_uid].hp <= 0 {
                on_actor_killed(b, Some(actual_tgt), atk_uid, false);
                return true;
            }
        }
        check_command_link_pain_trigger(b, atk_uid, false);
    }

    let had_exploit = !prof.is_ranged
        && (b.actors[atk_uid].perks2 & PERK2_EXPLOIT_OPENING) != 0
        && (b.actors[atk_uid].exploit_mask & (1u64 << (actual_tgt.min(63)))) != 0;
    if main_scale >= 0.5 {
        *blow = talents::Blow::aim(b, atk_uid, actual_tgt);
    }
    let mount_mult = mount::mount_attack_mult(b, atk_uid, actual_tgt, prof);
    let hc = calc_hitchance(b, atk_uid, actual_tgt, prof);
    let first_blows = mount::spend_first_blows(b, atk_uid, actual_tgt, prof);
    if !skip_costs {
        if had_cheap_trick {
            b.actors[atk_uid].effects &= !EFF_CHEAP_TRICK;
        }
        if had_between_eyes {
            b.actors[atk_uid].effects &= !EFF_BETWEEN_THE_EYES;
        }
    }
    let had_atk_bearded = !prof.is_ranged && (b.actors[atk_uid].effects2 & EFF2_BEARDED_BLADE) != 0;
    if !skip_costs && had_atk_bearded {
        b.actors[atk_uid].effects2 &= !EFF2_BEARDED_BLADE;
    }
    if !prof.is_ranged && prof.is_aoe && (b.actors[atk_uid].perks & PERK_SWEEPING_STRIKES) != 0 {
        b.actors[atk_uid].effects |= EFF_SWEEPING_ACTIVE;
        b.actors[atk_uid].sweeping_targets_mask |= 1u64 << (actual_tgt.min(63));
    }
    if !prof.is_ranged
        && b.actors[atk_uid].pri_is_wep != 0
        && (b.actors[atk_uid].perks2 & PERK2_BOLSTER) != 0
        && b.actors[atk_uid].bolster_last_seq != b.skill_exec_seq
        && b.actors[atk_uid].reach >= 6
        && zoc_count_at_layer(b, b.actors[atk_uid].tile, b.actors[atk_uid].side, b.actors[atk_uid].is_airborne()) == 0
    {
        b.actors[atk_uid].bolster_last_seq = b.skill_exec_seq;
        let at = b.actors[atk_uid].tile as usize;
        let asd = b.actors[atk_uid].side;
        let afac = b.actors[atk_uid].faction;
        let atk_air = b.actors[atk_uid].is_airborne();
        for d_bol in 0..6 {
            let nb = b.map.neighbors[at][d_bol];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                if b.actors[au].alive()
                    && b.actors[au].is_airborne() == atk_air
                    && b.actors[au].side == asd
                    && b.actors[au].faction == afac
                    && !b.actors[au].is_undead()
                    && b.actors[au].morale != MORALE_FLEEING
                    && b.actors[au].morale != MORALE_IGNORE
                    && b.actors[au].morale < MORALE_CONFIDENT
                {
                    check_morale_dir(b, au, 1, 0);
                }
            }
        }
    }
    if !prof.is_ranged {
        if let Some(pu) = b.is_dynamic_duo_enabled(atk_uid) {
            b.actors[pu].duo_def_mask |= 1u64 << (actual_tgt.min(63));
        }
        if let Some(pu) = b.is_dynamic_duo_enabled(actual_tgt) {
            b.actors[pu].duo_atk_mask |= 1u64 << (atk_uid.min(63));
        }
    }

    let p_hit_raw = if prof.no_hitchance {
        1.0f32
    } else {
        let p0 = (hc.clamp(0, 100) as f32) * 0.01;
        let wtd_rr = (wear_them_down_reroll_chance(&b.actors[atk_uid], &b.actors[actual_tgt]).clamp(0, 100) as f32) * 0.01;
        (p0 * (1.0 - wtd_rr + wtd_rr * p0)).clamp(0.0, 1.0)
    };
    let p_eff = (main_scale * p_hit_raw).clamp(0.0, 1.0);
    let p_miss_eff = (main_scale * (1.0 - p_hit_raw)).clamp(0.0, 1.0);

    // Snapshot defender Riposte / Rebuke / 2H En Garde counterattack risk on the miss branch BEFORE applying hit.
    let ignore_riposte = (prof.sec_flags & SEC_FL_IGNORE_RIPOSTE) != 0;
    let mut counter_scale = 0.0f32;
    let mut counter_hit_pen = 0i32;
    if !prof.is_ranged
        && !prof.is_free_counter
        && !ignore_riposte
        && p_miss_eff > 1e-4
        && b.actors[actual_tgt].has_zoc()
        && b.map.tile_dist(b.actors[atk_uid].tile, b.actors[actual_tgt].tile) == 1
    {
        if (b.actors[actual_tgt].effects & EFF_RIPOSTE) != 0 {
            counter_scale = p_miss_eff;
            if (b.actors[actual_tgt].perks & PERK_MAST_SWORD) == 0 {
                counter_hit_pen = -10;
            }
        } else if b.active_uid != actual_tgt as i16 && (b.actors[actual_tgt].effects & EFF_HOOKED_SHIELD) == 0 {
            let tgt_a = &b.actors[actual_tgt];
            let reb_ch = rebuke_chance(tgt_a, b.skill_exec_seq);
            if reb_ch > 0 {
                counter_scale = p_miss_eff * (reb_ch as f32) * 0.01;
            }
        }
    }

    // Expected defender fatigue from hit/dodge/block.
    if !b.actors[actual_tgt].is_uc_deathless() && b.actors[actual_tgt].uses_fatigue() && main_scale > 1e-4 {
        let dealt = prof.fatigue_dealt(&b.actors[atk_uid]);
        b.actors[actual_tgt].tire_expected(p_eff * dealt, if prof.is_ranged { 0.0 } else { p_miss_eff });
    }

    // Tempo & melee attack tracking (applies on active sword attacks hit or miss).
    if !prof.is_ranged
        && !prof.is_free_counter
        && b.active_uid == atk_uid as i16
        && b.actors[atk_uid].is_tempo_enabled()
        && b.actors[atk_uid].pri_is_wep != 0
    {
        if b.actors[atk_uid].tempo_carry_over != 0 {
            b.actors[atk_uid].tempo_stacks = 0;
            b.actors[atk_uid].tempo_carry_over = 0;
        }
        let t_bit = 1u64 << (actual_tgt.min(63));
        if b.actors[atk_uid].tempo_last_skill_seq != b.skill_exec_seq {
            b.actors[atk_uid].tempo_last_skill_seq = b.skill_exec_seq;
            b.actors[atk_uid].tempo_hit_mask_seq = 0;
        }
        if (b.actors[atk_uid].tempo_hit_mask_seq & t_bit) == 0 {
            b.actors[atk_uid].tempo_hit_mask_seq |= t_bit;
            b.actors[atk_uid].tempo_stacks = b.actors[atk_uid].tempo_stacks.saturating_add(1).min(20);
        }
    }
    if !prof.is_ranged {
        if (b.actors[atk_uid].flags2 & FL2_HAS_SPEAR_WEP) != 0 {
            b.actors[atk_uid].spear_mastery_spent = 1;
        }
        if !prof.is_aoe {
            b.actors[atk_uid].exploit_mask = 0;
        }
    }

    let had_double_strike = !prof.is_ranged
        && !prof.is_aoe
        && (b.actors[atk_uid].perks2 & PERK2_DOUBLE_STRIKE) != 0
        && b.actors[atk_uid].double_strike_active != 0;
    if !skip_costs && (b.actors[atk_uid].perks2 & PERK2_DOUBLE_STRIKE) != 0 {
        b.actors[atk_uid].double_strike_active = if p_eff >= 0.50 && !prof.is_ranged && !prof.is_aoe { 1 } else { 0 };
    }
    if p_eff >= 0.50 {
        b.actors[actual_tgt].effects &= !EFF_SLEEPING;
        b.actors[atk_uid].fa_stacks = 0;
        if (b.actors[atk_uid].perks & PERK_REACH_ADV) != 0 && b.actors[atk_uid].is_2h() {
            b.actors[atk_uid].reach_adv_stacks = (b.actors[atk_uid].reach_adv_stacks + 1).min(5);
        }
        if !prof.is_ranged {
            b.actors[atk_uid].hit_enemies_mask |= 1u64 << (actual_tgt.min(63));
        }
    }


    // Helper closure to execute expected Riposte/Rebuke counterattack on the miss branch.
    let run_expected_counter = |b: &mut FlatBattleState| {
        if counter_scale > 1e-4 && b.actors[atk_uid].alive() && b.actors[actual_tgt].alive() {
            let mut p_rip = AttackProfile::reaction_of(&b.actors[actual_tgt]);
            p_rip.ap_cost = 0;
            p_rip.fat_cost = 0;
            p_rip.fat_is_final = true;
            p_rip.is_free_counter = true;
            p_rip.hit_bonus += counter_hit_pen;
            let mut dummy_bb = None;
            let mut dummy_hit = false;
            let _ = execute_attack_hit_expected(b, actual_tgt, atk_uid, &p_rip, counter_scale, true, &mut dummy_bb, &mut dummy_hit);
        }
    };

    // Binary non-damage control skills resolve deterministically at `p_eff >= 0.50`.
    if prof.is_disarm {
        if p_eff >= 0.50 {
            *landed_hit = true;
            if (b.actors[actual_tgt].flags & FL_IMM_DISARM) == 0 {
                b.disarm(actual_tgt, 1);
            }
        }
        run_expected_counter(b);
        return true;
    }
    if prof.is_knockback || prof.is_repel {
        if p_eff >= 0.50 {
            *landed_hit = true;
            if ((b.actors[actual_tgt].flags & FL_IMM_KB) == 0 || b.actors[actual_tgt].mount.is_solid())
                && !b.actors[actual_tgt].is_rooted()
                && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                && !((b.actors[actual_tgt].effects2 & EFF2_UC_FUNERAL_SHROUDS) != 0 && b.actors[actual_tgt].uc_mummy_wraps_intact())
            {
                let at = b.actors[atk_uid].tile;
                let tt = b.actors[actual_tgt].tile;
                let tgt_air = b.actors[actual_tgt].is_airborne();
                let mut push_t: i16 = -1;
                let mut best_d = b.map.tile_dist(at, tt);
                for dir in 0..6 {
                    let nb = b.map.neighbors[tt as usize][dir];
                    let ok = if tgt_air {
                        super::flight::can_hover_at(b, nb)
                    } else {
                        nb >= 0
                            && b.occ_actor[nb as usize] < 0
                            && b.map.static_blocked[nb as usize] == 0
                            && (b.map.levels[nb as usize] - b.map.levels[tt as usize]).abs() <= 1
                    };
                    if ok {
                        let nd = b.map.tile_dist(at, nb);
                        if nd > best_d {
                            best_d = nd;
                            push_t = nb;
                        }
                    }
                }
                if push_t >= 0 {
                    if tgt_air || !mount::held_in_saddle(b, actual_tgt) {
                        b.occ_actor[tt as usize] = -1;
                        b.occ_actor[push_t as usize] = actual_tgt as i16;
                        b.actors[actual_tgt].tile = push_t;
                    }
                    b.actors[actual_tgt].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                    fortified_shove(b, atk_uid, actual_tgt, prof);
                    b.actors[actual_tgt].tire_by_shove();
                    b.refresh_dynamic_auras();
                    settle_push(b, actual_tgt);
                }
            }
            if prof.is_repel {
                b.stagger(actual_tgt);
            }
        }
        run_expected_counter(b);
        return true;
    }
    if prof.is_shield_bash {
        if p_eff >= 0.50 {
            *landed_hit = true;
            if (b.actors[actual_tgt].flags2 & FL2_IMM_DAZE) == 0 {
                b.daze(actual_tgt, 2);
            }
        }
        run_expected_counter(b);
        return true;
    }
    if prof.is_hook {
        if p_eff >= 0.50 {
            *landed_hit = true;
        }
        if p_eff >= 0.50
            && ((b.actors[actual_tgt].flags & FL_IMM_KB) == 0 || b.actors[actual_tgt].mount.is_solid())
            && !b.actors[actual_tgt].is_rooted()
            && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
            && !((b.actors[actual_tgt].effects2 & EFF2_UC_FUNERAL_SHROUDS) != 0 && b.actors[actual_tgt].uc_mummy_wraps_intact())
        {
            let at = b.actors[atk_uid].tile;
            let tt = b.actors[actual_tgt].tile;
            let mut pull_t: i16 = -1;
            for dir in 0..6 {
                let nb = b.map.neighbors[tt as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                    if b.map.tile_dist(at, nb) == 1 && (b.map.levels[nb as usize] - b.map.levels[tt as usize]).abs() <= 1 {
                        pull_t = nb;
                        break;
                    }
                }
            }
            if pull_t >= 0 {
                if !mount::held_in_saddle(b, actual_tgt) {
                    b.occ_actor[tt as usize] = -1;
                    b.occ_actor[pull_t as usize] = actual_tgt as i16;
                    b.actors[actual_tgt].tile = pull_t;
                }
                b.actors[actual_tgt].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                b.stagger(actual_tgt);
                b.refresh_dynamic_auras();
                settle_push(b, actual_tgt);
            }
        }
        run_expected_counter(b);
        return true;
    }

    if p_miss_eff >= 0.5 {
        talents::after_miss(b, atk_uid, actual_tgt, prof);
    }
    strike_shield_expected(b, atk_uid, actual_tgt, prof, p_miss_eff);
    if prof.is_ranged && !prof.is_aoe && !prof.astray {
        divert_miss_expected(b, atk_uid, actual_tgt, prof, p_miss_eff);
    }
    if p_eff <= 1e-4 {
        run_expected_counter(b);
        return true;
    }

    // Expected damage calculation (mean weapon roll, continuous direct limiter, exact head/body split).
    let mut base_roll = if prof.ghost_touch {
        20.0f32
    } else if prof.is_vampire_bite {
        27.5f32
    } else if prof.is_zombie_orc_bite {
        37.5f32
    } else if prof.is_heavy_stomp {
        b.actors[atk_uid].pale_heavy_stomp_damage()
    } else if prof.is_rending_pounce {
        44.0f32
    } else if let Some((lo, hi)) = mount::strike_damage(&b.actors[atk_uid], prof) {
        0.5 * (lo + hi) as f32
    } else if prof.is_corpse_shot {
        25.0f32
    } else {
        0.5 * ((b.actors[atk_uid].dmg_min + b.actors[atk_uid].dmg_max) as f32)
    };
    if prof.is_great_cleave {
        base_roll += 20.0;
    }
    base_roll += f32::from(prof.charge_bonus);
    if prof.falls_from_above(&b.actors[atk_uid]) {
        base_roll += 20.0;
    }
    let had_ijug_chg = !prof.is_ranged && (b.actors[atk_uid].effects & EFF_IJUG_CHARGED) != 0;
    if !skip_costs && had_ijug_chg {
        b.actors[atk_uid].effects &= !EFF_IJUG_CHARGED;
    }
    if had_ijug_chg {
        base_roll += (b.actors[atk_uid].ijug_dmg.max(6)) as f32;
    }
    let (dg_mm_e, dg_da_e, dg_ha_e) = if prof.drops_double_grip() {
        b.actors[atk_uid].double_grip_bonuses()
    } else {
        (1.0, 0.0, 0)
    };
    let mut mult = prof.dmg_mult
        * b.actors[atk_uid].dmg_tot_mult
        * if prof.is_ranged { b.actors[atk_uid].ranged_mult } else { b.actors[atk_uid].melee_mult / dg_mm_e };
    if (b.actors[atk_uid].perks2 & PERK2_RETRIBUTION) != 0
        && b.actors[atk_uid].retribution_stacks != b.actors[atk_uid].root_retrib_stacks
    {
        let old_m = 1.0 + 0.25 * (b.actors[atk_uid].root_retrib_stacks as f32);
        let new_m = 1.0 + 0.25 * (b.actors[atk_uid].retribution_stacks as f32);
        mult *= new_m / old_m;
    }
    mult *= b.actors[atk_uid].shellshocked_mult();
    mult *= pale_attack_mult(b, atk_uid, actual_tgt, prof) * mount_mult;
    if prof.astray && !prof.no_hitchance {
        mult *= ASTRAY_DAMAGE;
    }
    if b.actors[atk_uid].has_leader_echo() { mult *= 1.08; }
    if b.actors[atk_uid].crus_fervor_turns > 0 { mult *= 1.13; }
    let (jc_mult_e, jc_dir_e) = b.judgement_coat_ranged_bonus(atk_uid, actual_tgt, prof.is_ranged);
    mult *= jc_mult_e;
    let doom_m_e = b.doom_guidance_mult(actual_tgt, Some(atk_uid), false) * soul_received_mult(b, actual_tgt, atk_uid);
    if !prof.is_vampire_bite
        && !prof.is_zombie_orc_bite
        && !prof.is_body_attack()
        && !prof.is_split_man
        && b.actors[atk_uid].splits_unlisted()
        && !prof.is_slay_mount()
        && !prof.is_ranged
        && !prof.is_aoe
    {
        mult *= 1.35;
    }
    if had_double_strike { mult *= 1.20; }
    if (b.actors[atk_uid].perks2 & PERK2_CALCULATED_STRIKES) != 0
        && b.actors[actual_tgt].turn_started == 0
        && b.actors[actual_tgt].is_turn_done == 0
    {
        mult *= 1.20;
    }
    if !prof.is_ranged && prof.is_aoe && (b.actors[atk_uid].perks2 & PERK2_DEATH_DEALER) != 0 {
        mult *= 1.10;
    }
    if !prof.is_ranged
        && (b.actors[atk_uid].perks2 & PERK2_BULLY) != 0
        && b.actors[atk_uid].morale != MORALE_IGNORE
        && b.actors[actual_tgt].morale != MORALE_IGNORE
    {
        let m_diff = (b.actors[atk_uid].morale as i32) - (b.actors[actual_tgt].morale as i32);
        if m_diff > 0 {
            mult *= 1.0 + 0.10 * (m_diff as f32);
        }
    }
    if (b.actors[atk_uid].effects & EFF_PALE_DEAD_CMD) != 0 && b.actors[atk_uid].side != b.actors[actual_tgt].side { mult *= 1.10; }
    if (b.actors[atk_uid].effects & EFF_PALE_FIRST_STRIKE) != 0
        && b.actors[atk_uid].side != b.actors[actual_tgt].side
        && b.actors[actual_tgt].turn_started == 0
        && b.actors[actual_tgt].is_turn_done == 0
    {
        mult *= 1.25;
    }
    if (b.actors[atk_uid].effects & EFF_PALE_FLESH_FRENZY) != 0 {
        let st = (((1.0 - b.actors[atk_uid].hp_pct()) * 10.0 + 1e-4).floor() as i32).clamp(0, 6);
        mult *= 1.0 + (st as f32) * 0.05;
    }
    if b.actors[atk_uid].curse_turns > 0 || (b.actors[atk_uid].effects & EFF_CURSED) != 0 { mult *= 0.80; }
    if had_exploit { mult *= 1.20; }
    if (b.actors[atk_uid].effects & EFF_PALE_BOUND_SOUL) != 0 && b.actors[actual_tgt].is_chief() { mult *= 0.80; }
    if (b.actors[atk_uid].undead_poison_turns > 0 || (b.actors[atk_uid].effects & EFF_UNDEAD_POISON) != 0) && !b.actors[atk_uid].is_undead() { mult *= 0.85; }
    if b.actors[atk_uid].kf_turns > 0 { mult *= 1.25; }
    if (b.actors[atk_uid].perks & PERK_DECISIVE) != 0 && b.actors[atk_uid].decisive_stacks >= 3 { mult *= 1.15; }
    if (b.actors[atk_uid].effects & EFF_DISTRACTED) != 0 || b.actors[atk_uid].distracted_turns > 0 { mult *= 0.65; }
    mult *= vessel_rite(b, atk_uid);
    if (b.actors[atk_uid].effects & EFF_DAZED) != 0 || b.actors[atk_uid].daze_turns > 0 { mult *= 0.75; }
    if (b.actors[atk_uid].effects & EFF_DEEP_IMPACT) != 0 { mult *= b.actors[atk_uid].deep_impact_mult(); }
    if had_cheap_trick { mult *= 0.50; }
    if (b.actors[atk_uid].effects & EFF_DENTED_ARMOR) != 0 { mult *= 0.80; }
    if !prof.is_ranged && (b.actors[atk_uid].effects & EFF_MUSHROOMS) != 0 { mult *= 1.25; }
    if (b.actors[actual_tgt].effects & EFF_BGP_SEAL_CENTER) == 0
        && (b.actors[actual_tgt].flags & (FL_BEAST | FL_SUMMON)) == 0
        && b.actors[actual_tgt].tile >= 0
    {
        let tt_seal = b.actors[actual_tgt].tile as usize;
        let ts_seal = b.actors[actual_tgt].side;
        let tgt_air_seal = b.actors[actual_tgt].is_airborne();
        for dir in 0..6 {
            let nb = b.map.neighbors[tt_seal][dir];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let ou = b.occ_actor[nb as usize] as usize;
                let oa = &b.actors[ou];
                if oa.alive() && oa.is_airborne() == tgt_air_seal && oa.side == ts_seal && !oa.is_stunned() && oa.morale != MORALE_FLEEING && (oa.effects & EFF_BGP_SEAL_CENTER) != 0 {
                    mult *= 0.80;
                    break;
                }
            }
        }
    }
    if (prof.sec_flags & SEC_FL_DEATHBLOW) != 0 && deathblow_applies(&b.actors[actual_tgt]) { mult *= 1.33; }
    if (b.actors[atk_uid].perks & PERK_COUP_DE_GRACE) != 0
        && (b.actors[actual_tgt].injury_count > 0 || b.actors[actual_tgt].is_stunned() || b.actors[actual_tgt].is_rooted())
    {
        mult *= 1.20;
    }
    let atk_dist = b.map.tile_dist(b.actors[atk_uid].tile, b.actors[actual_tgt].tile);
    if prof.is_ranged && (b.actors[atk_uid].flags & FL_IS_THROW) != 0 && (b.actors[atk_uid].perks & PERK_MAST_THROWING) != 0 {
        if atk_dist <= 2 { mult *= 1.30; } else if atk_dist == 3 { mult *= 1.20; }
    }
    if prof.is_decap {
        mult *= 1.0 + (1.0 - b.actors[actual_tgt].hp_pct());
    }

    let mut eff_dir_add = b.actors[atk_uid].dir_add
        + if prof.is_ranged { b.actors[atk_uid].dir_ranged_add } else { b.actors[atk_uid].dir_melee_add };
    if prof.is_zombie_orc_bite || prof.is_body_attack() {
        eff_dir_add -= (b.actors[atk_uid].wep_dir_add_pct as f32) * 0.01 + dg_da_e;
    }
    eff_dir_add += pale_direct_bonus(b, &b.actors[atk_uid], &b.actors[actual_tgt], prof);
    eff_dir_add += jc_dir_e;
    if (prof.sec_flags & SEC_FL_DEATHBLOW) != 0 && deathblow_applies(&b.actors[actual_tgt]) { eff_dir_add += 0.20; }
    if b.actors[atk_uid].vessel(1) { eff_dir_add += 0.15; }
    if (b.actors[atk_uid].effects & EFF_BGP_SEAL_SHADOW) != 0
        && b.actors[actual_tgt].hp >= b.actors[actual_tgt].hp_max
        && b.actors[actual_tgt].body_arm >= b.actors[actual_tgt].body_arm_max
        && b.actors[actual_tgt].head_arm >= b.actors[actual_tgt].head_arm_max
    {
        eff_dir_add += 0.20;
    }
    if prof.is_duel_blow() && (b.actors[atk_uid].perks & PERK_DUELIST) != 0
        && b.actors[atk_uid].pri_is_wep != 0
    {
        if !b.actors[atk_uid].is_2h() {
            eff_dir_add += if b.actors[atk_uid].has_shield() { 0.35 } else { 0.25 };
        } else if prof.ap_cost <= 4 {
            eff_dir_add += 0.15;
        }
    }
    if prof.is_ranged
        && (b.actors[atk_uid].perks & PERK_STEADY_BRACE) != 0
        && (b.actors[atk_uid].flags & FL_IS_XBOW) != 0
        && b.actors[atk_uid].tiles_moved == 0
        && (b.actors[atk_uid].effects2 & EFF2_STEADY_BRACE_BROKEN) == 0
    {
        eff_dir_add += 0.10;
    }
    if prof.is_ranged && (b.actors[atk_uid].perks & PERK_BULLSEYE) != 0 && ranged_unobstructed {
        eff_dir_add += if (b.actors[atk_uid].flags & FL_IS_BOW) != 0 { 0.10 } else { 0.20 };
    }
    let rib_m = between_the_ribs_mult(b, atk_uid, actual_tgt, prof);
    let factor = b.actors[atk_uid].dir_factor * rib_m * webbed_prey_mult(&b.actors[actual_tgt], prof);
    let raw_dir = ((prof.dir_mult + eff_dir_add) * factor).max(0.0);
    let dir_m = if prof.dir_mult < 0.999 && raw_dir > 0.95 {
        let p_full = (raw_dir - 0.95).min(0.95);
        0.95 * (1.0 - p_full) + 1.0 * p_full
    } else {
        raw_dir.min(1.0)
    };

    let bear_down_ok = !prof.is_ranged
        && (b.actors[atk_uid].perks2 & PERK2_BEAR_DOWN) != 0
        && (b.actors[atk_uid].flags2 & FL2_HAS_MACE_WEP) != 0
        && target_has_bear_down_status(&b.actors[actual_tgt]);
    let tgt_imm_head = (b.actors[actual_tgt].perks2 & PERK2_IMM_HEAD) != 0;
    let p_head = if prof.is_knee_arrow || tgt_imm_head || (prof.slot_wep_meta & SWEP_SLAY_MOUNT) != 0 {
        0.0f32
    } else if prof.is_lash || (prof.sec_flags & SEC_FL_FORCE_HEAD) != 0 {
        1.0f32
    } else if (b.actors[atk_uid].effects & EFF_PALE_FIRST_STRIKE) != 0
        && b.actors[atk_uid].side != b.actors[actual_tgt].side
        && b.actors[actual_tgt].hp_pct() < 0.50
    {
        1.0f32
    } else if b.actors[atk_uid].head_hunter_ready != 0 {
        if !skip_costs && p_eff >= 0.50 {
            b.actors[atk_uid].head_hunter_ready = 0;
            b.actors[atk_uid].hh_last_skill_seq = b.skill_exec_seq;
        }
        1.0f32
    } else {
        let mut eff_hc = b.actors[atk_uid].head_chance as i32 + b.actors[atk_uid].fangs_bonus();
    if prof.front_id==FrontSkill::OrcFlayerRend as u8 && prof.later_hit {
        eff_hc+=i32::from(b.actors[atk_uid].front.off_delta[2]);
    }
        if prof.is_zombie_orc_bite {
            eff_hc = (eff_hc - b.actors[atk_uid].wep_head_add as i32) + 15;
        } else if prof.is_body_attack() {
            eff_hc -= b.actors[atk_uid].wep_head_add as i32 + dg_ha_e;
        }
        if had_between_eyes {
            eff_hc += (0.5 * b.actors[atk_uid].effective_msk_float()).round() as i32;
        }
        if !prof.is_ranged && is_devastating_blow { eff_hc += 35; }
        if prof.is_vampire_bite { eff_hc += 35; }
        if leverage_applies(b, atk_uid, actual_tgt, prof) { eff_hc += 20; }
        eff_hc += talents::head_bonus(b, atk_uid, actual_tgt, prof);
        if prof.is_ranged
            && (b.actors[atk_uid].perks2 & PERK2_IRON_SIGHTS) != 0
            && ((b.actors[atk_uid].flags & FL_IS_XBOW) != 0 || (b.actors[atk_uid].flags2 & FL2_HAS_FIREARM) != 0)
        {
            eff_hc += 25;
        }
        if bear_down_ok { eff_hc += 15; }
        if !prof.is_ranged
            && (b.actors[atk_uid].perks2 & PERK2_WHIRLING_DEATH) != 0
            && b.actors[atk_uid].is_2h()
            && (b.actors[atk_uid].flags2 & FL2_HAS_FLAIL_WEP) != 0
        {
            let ar = b.actors[atk_uid].effective_reach(adj_phalanx_allies(b, atk_uid));
            let tr = b.actors[actual_tgt].effective_reach(adj_phalanx_allies(b, actual_tgt));
            eff_hc += (ar - tr).max(0) * 10;
        }
        (veterans::steer(b, atk_uid, actual_tgt, prof, eff_hc.clamp(0, 100)) as f32) * 0.01
    };
    let p_body = 1.0 - p_head;

    let mut raw_reg = if prof.is_crush_armor {
        0.0
    } else {
        base_roll * mult * rib_m * if prof.ghost_touch { 1.0 } else { b.actors[atk_uid].dmg_reg_mult }
    };
    if !prof.is_ranged {
        b.actors[atk_uid].pale.phase_turns = 0;
    }
    let adjacent_enemy = b.actors[atk_uid].side != b.actors[actual_tgt].side
        && b.map.tile_dist(b.actors[atk_uid].tile, b.actors[actual_tgt].tile) == 1;
    // Ghost Ward blocks 100% of damaging non-spell physical hits (1st hit only on multi-hit skills).
    let elemental = b.actors[atk_uid].elem.enabled() || b.actors[actual_tgt].elem.enabled();
    let warded = b.actors[actual_tgt].pale.ward > 0
        && !prof.later_hit
        && prof.is_physical_for_ghost_ward()
        && (raw_reg > 0.0 || prof.is_crush_armor)
        && (!elemental || prof.channel.full().is_none());
    if warded {
        if p_eff >= 0.50 {
            let _ = block_ghost_hit(b, atk_uid, actual_tgt, prof, true);
            if adjacent_enemy && b.actors[actual_tgt].pale.traits & GHOST_VOID_DUALITY != 0 {
                try_apply_grave_chill(b, atk_uid);
            }
        }
        if !elemental {
            run_expected_counter(b);
            return true;
        }
    }
    let wrath = b.actors[atk_uid].wrath_armor_mult();
    if p_eff >= 0.50 {
        *landed_hit = true;
        if (b.actors[atk_uid].holy_wrath_known || (b.actors[atk_uid].tac_abil_mask & TAC_CRUS_HOLY_SMITE) != 0)
            && b.actors[atk_uid].alive()
            && !prof.is_corpse_shot
        {
            b.actors[atk_uid].holy_wrath = (b.actors[atk_uid].holy_wrath + 1).min(b.actors[atk_uid].holy_wrath_max);
        }
    }

    let mut raw_arm = base_roll * mult * prof.arm_mult * wrath * talents::armor_mult(&b.actors[atk_uid], prof)
            * b.actors[atk_uid].front_armor_mult(&b.actors[actual_tgt],prof);
    let through = veil_share(b, atk_uid, actual_tgt, prof);
    raw_reg *= through;
    raw_arm *= through;
    veterans::blunt_blow(b, atk_uid, actual_tgt, &mut raw_reg, &mut raw_arm);
    let stomp_splash_reg = raw_reg;
    let stomp_splash_arm = raw_arm;
    let prepared=elements::prepare_physical(&b.actors[atk_uid],&b.actors[actual_tgt],prof,raw_reg,raw_arm);
    let suppressed=elemental && (warded || b.actors[actual_tgt].elem.guarded);
    (raw_reg,raw_arm)=if suppressed {(0.0,0.0)} else {(prepared.reg,prepared.arm)};
    if b.actors[actual_tgt].bone_arm_pool > 0 && raw_reg > 0.0 {
        let pool = b.actors[actual_tgt].bone_arm_pool as f32;
        let absorb = pool.min(raw_reg);
        let frac_rem = ((raw_reg - absorb) / raw_reg).max(0.0);
        raw_reg -= absorb;
        raw_arm *= frac_rem;
        let exp_absorb = (p_eff * absorb).round() as i16;
        b.actors[actual_tgt].bone_arm_pool = (b.actors[actual_tgt].bone_arm_pool - exp_absorb).max(0);
    }

    let mut atk_tmp = b.actors[atk_uid];
    if had_between_eyes {
        atk_tmp.effects |= EFF_BETWEEN_THE_EYES;
    }
    let (bh, ba) = calc_expected_damage_part_f32(&b.actors[actual_tgt], &atk_tmp, prof, false, raw_reg, raw_arm, dir_m, true, doom_m_e);
    let (hh, ha) = calc_expected_damage_part_f32(&b.actors[actual_tgt], &atk_tmp, prof, true, raw_reg, raw_arm, dir_m, true, doom_m_e);
    let (sh_h, sh_a, sb_h, sb_a) = if prof.is_split_man {
        let (a1, b1) = calc_expected_damage_part_f32(&b.actors[actual_tgt], &atk_tmp, prof, true, raw_reg * 0.50, raw_arm * 0.50, dir_m, false, doom_m_e);
        let (a2, b2) = calc_expected_damage_part_f32(&b.actors[actual_tgt], &atk_tmp, prof, false, raw_reg * 0.50, raw_arm * 0.50, dir_m, false, doom_m_e);
        (a1, b1, a2, b2)
    } else {
        (0.0, 0.0, 0.0, 0.0)
    };
    let (hh, ha, sh_h, sh_a, sb_h, sb_a) = if b.actors[actual_tgt].soul.headless {
        (0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
    } else {
        (hh, ha, sh_h, sh_a, sb_h, sb_a)
    };
    let (bh, ba) = if b.actors[actual_tgt].mount.riding && p_body > 0.0 && !suppressed && prepared.rule_is_physical() {
        let hit = receive_hit(&b.actors[actual_tgt], &atk_tmp, prof, false, raw_reg, raw_arm, dir_m, doom_m_e);
        let (hp, wear) = (bh.round() as i32, ba.ceil() as i32);
        let (rider_hp, rider_wear) = mount::absorb(b, atk_uid, actual_tgt, prof, &hit, hp, wear, false, p_eff * p_body);
        (bh - (hp - rider_hp) as f32, ba - (wear - rider_wear) as f32)
    } else {
        (bh, ba)
    };
    let mut live_loss=None;
    let (bh,ba,hh,ha)=if elemental {
        let seq=b.skill_exec_seq;
        let pack=elements::strike_packet(b,atk_uid,actual_tgt,prof,prepared,seq,None);
        let fb=Impact::strike(atk_uid,actual_tgt,false,prof);
        let fh=Impact::strike(atk_uid,actual_tgt,true,prof);
        let body=elements::resolve(b,fb,&pack,if suppressed{(0.0,0.0)}else{(bh,ba)},None);
        let head=elements::resolve(b,fh,&pack,if suppressed{(0.0,0.0)}else{(hh,ha)},None);
        elements::pay_mount(b,actual_tgt,&body,p_eff*p_body);
        if p_eff>=0.50 {
            elements::spend_channels(b,atk_uid,actual_tgt,&pack,seq);
            let (ctx,mut outcome)=if p_head>0.50 {(fh,head)} else {(fb,body)};
            outcome.transfer=(p_eff*(f32::from(body.transfer)*p_body+f32::from(head.transfer)*p_head)).round() as i16;
            live_loss=Some((ctx,outcome,seq));
        }
        (body.hp,body.wear,head.hp,head.wear)
    } else {(bh,ba,hh,ha)};
    let (curse_b, curse_h) = if b.actors[actual_tgt].curse_turns > 0 || (b.actors[actual_tgt].effects & EFF_CURSED) != 0 {
        let decay = (b.actors[actual_tgt].curse_decay as i16).max(10) as f32;
        (
            (b.actors[actual_tgt].body_arm as f32 - ba).max(0.0).min(decay),
            (b.actors[actual_tgt].head_arm as f32 - ha).max(0.0).min(decay),
        )
    } else {
        (0.0, 0.0)
    };

    let mut exp_hp = p_eff * (p_body * (bh + sh_h) + p_head * (hh + sb_h));
    if prof.is_soul_strike && !elemental {
        exp_hp += p_eff * ((b.actors[atk_uid].effective_necro_will() as f32) * 0.20).floor();
    }
    if !prof.is_ranged && b.actors[atk_uid].side != b.actors[actual_tgt].side {
        let a = &b.actors[atk_uid];
        let t = &b.actors[actual_tgt];
        let edge = if a.pale.traits & GHOST_GHASTLY_EDGE != 0 && a.pri_is_wep != 0 && !prof.nether_step {
            (b.actor_effective_bravery(atk_uid) * 0.08).floor()
        } else {
            0.0
        };
        let cold = if a.pale.traits & GHOST_COLD_PIERCE != 0
            && (low_morale(t) || (t.turn_started == 0 && t.is_turn_done == 0))
        {
            12.0
        } else {
            0.0
        };
        exp_hp += p_eff * (edge + cold);
    }
    let exp_body_arm = p_eff * (p_body * (ba + curse_b) + p_head * sb_a);
    let exp_head_arm = p_eff * (p_head * (ha + curse_h) + p_body * sh_a);

    let mummy_cov_b = b.actors[actual_tgt].is_uc_mummy_part_covered(false);
    let mummy_cov_h = b.actors[actual_tgt].is_uc_mummy_part_covered(true);
    let body_arm_cap = if mummy_cov_b { b.actors[actual_tgt].uc_mummy_shell[0] as i32 } else { b.actors[actual_tgt].body_arm as i32 };
    let head_arm_cap = if mummy_cov_h { b.actors[actual_tgt].uc_mummy_shell[1] as i32 } else { b.actors[actual_tgt].head_arm as i32 };
    let body_arm_loss = (exp_body_arm.round() as i32).clamp(0, body_arm_cap.max(0)) as i16;
    let head_arm_loss = (exp_head_arm.round() as i32).clamp(0, head_arm_cap.max(0)) as i16;
    let hp_dmg = exp_hp.round().max(0.0) as i32;
    let arm_dmg = (body_arm_loss as i32) + (head_arm_loss as i32);
    let was_bleeding = b.actors[actual_tgt].bleed_stacks > 0;

    if mummy_cov_b {
        b.actors[actual_tgt].uc_mummy_shell[0] = (b.actors[actual_tgt].uc_mummy_shell[0] - body_arm_loss).max(0);
    } else {
        b.actors[actual_tgt].body_arm = (b.actors[actual_tgt].body_arm - body_arm_loss).max(0);
    }
    if mummy_cov_h {
        b.actors[actual_tgt].uc_mummy_shell[1] = (b.actors[actual_tgt].uc_mummy_shell[1] - head_arm_loss).max(0);
    } else {
        b.actors[actual_tgt].head_arm = (b.actors[actual_tgt].head_arm - head_arm_loss).max(0);
    }
    b.actors[actual_tgt].apply_hp_damage_uc_aware(hp_dmg as i16);
    super::frontier::wounded(b,Some(atk_uid),actual_tgt,hp_dmg);
    super::uc_cloud::on_hit(b, actual_tgt, hp_dmg + arm_dmg);
    super::beasts::share_pool(b, actual_tgt);
    if b.actors[atk_uid].side == 0 {
        b.p_dmg += hp_dmg + arm_dmg;
    } else {
        b.e_dmg += hp_dmg + arm_dmg;
    }

    if p_eff >= 0.50 {
        spend_soul_protection(b, actual_tgt, atk_uid);
        if ((b.actors[actual_tgt].perks & PERK_SOFTEN_BLOWS) != 0 || (b.actors[actual_tgt].effects & EFF_SOFTEN_QUIRK) != 0)
            && b.actors[actual_tgt].soften_blows_used == 0
            && !b.actors[actual_tgt].is_stunned()
            && b.actors[actual_tgt].morale != MORALE_FLEEING
            && atk_uid != actual_tgt
        {
            b.actors[actual_tgt].soften_blows_used = 1;
        }
        if (b.actors[actual_tgt].effects2 & EFF2_ETERNAL_PLATE) != 0
            && (b.actors[actual_tgt].effects2 & EFF2_ETERNAL_PLATE_USED) == 0
            && atk_uid != actual_tgt
        {
            b.actors[actual_tgt].effects2 |= EFF2_ETERNAL_PLATE_USED;
        }
        if (b.actors[actual_tgt].perks2 & PERK2_RETRIBUTION) != 0
            && atk_uid != actual_tgt
            && b.actors[atk_uid].side != b.actors[actual_tgt].side
        {
            let ret_bit = 1u64 << (atk_uid.min(63));
            if b.actors[actual_tgt].retrib_last_seq != b.skill_exec_seq {
                b.actors[actual_tgt].retrib_last_seq = b.skill_exec_seq;
                b.actors[actual_tgt].retrib_atk_mask = 0;
            }
            if (b.actors[actual_tgt].retrib_atk_mask & ret_bit) == 0 {
                b.actors[actual_tgt].retrib_atk_mask |= ret_bit;
                b.actors[actual_tgt].retribution_stacks = b.actors[actual_tgt].retribution_stacks.saturating_add(1).min(60);
            }
        }
    }

    // Hexe life-link reflection
    if hp_dmg > 0 && (b.actors[actual_tgt].effects & EFF_HEX_MASTER) != 0 && b.actors[actual_tgt].hex_link_uid >= 0 {
        let slave_uid = b.actors[actual_tgt].hex_link_uid as usize;
        if slave_uid < b.n_actors && slave_uid != actual_tgt && b.actors[slave_uid].alive() {
            b.actors[slave_uid].apply_hp_damage_uc_aware(hp_dmg as i16);
            if b.actors[slave_uid].side == 0 { b.e_dmg += hp_dmg; } else { b.p_dmg += hp_dmg; }
            if b.actors[slave_uid].hp <= 0 {
                let _ = trigger_nine_lives_if_eligible(b, slave_uid)
                    || try_uc_rise_from_bones(b, slave_uid)
                    || try_uc_deferred_death(b, slave_uid);
            }
            if b.actors[slave_uid].hp <= 0 {
                let _ = try_command_link_share_death(b, slave_uid, hp_dmg);
            }
            if b.actors[slave_uid].hp <= 0 {
                on_actor_killed(b, Some(actual_tgt), slave_uid, false);
            }
        }
    }

    try_ghost_reform(&mut b.actors[actual_tgt]);
    if b.actors[actual_tgt].hp <= 0 && (b.actors[actual_tgt].perks & PERK_PALE_UNLIFE) != 0 && b.actors[actual_tgt].unlife_used == 0 {
        b.actors[actual_tgt].unlife_used = 1;
        if b.actors[actual_tgt].is_uc_deathless() {
            b.actors[actual_tgt].set_uc_pool_pct(0.30);
        } else {
            b.actors[actual_tgt].hp = ((b.actors[actual_tgt].hp_max as f32) * 0.30).floor().max(1.0) as i16;
        }
    }
    let _ = trigger_nine_lives_if_eligible(b, actual_tgt);
    if b.actors[actual_tgt].hp <= 0 {
        let _ = try_uc_rise_from_bones(b, actual_tgt) || try_uc_deferred_death(b, actual_tgt);
    }
    let saved_by_cmd_share = if b.actors[actual_tgt].hp <= 0 {
        try_command_link_share_death(b, actual_tgt, hp_dmg)
    } else {
        false
    };

    if let Some((ctx,x,seq))=live_loss {
        elements::after(b,ctx,&x,seq);
        if !b.actors[actual_tgt].alive() {return true;}
    }
    if (prof.sec_flags & SEC_FL_FLAMING_ARROWS) != 0 && p_eff >= 0.50 {
        let ft = b.actors[actual_tgt].tile;
        if ft >= 0 && (ft as usize) < b.map.n_tiles {
            b.fire_tile_turns[ft as usize] = 2;
        }
    }

    let is_cleaver_melee = !prof.is_ranged && (b.actors[atk_uid].flags & FL_HAS_CLEAVER_WEP) != 0;
    // Lethal / Berserk / Killing Frenzy triggers ONLY when expected remaining HP <= 0!
    if p_eff >= 0.50 {
        after_soul_hit(b, atk_uid, actual_tgt, prof, p_head > 0.5, hp_dmg);
        mount::after_hit(b, atk_uid, actual_tgt, prof, p_head > 0.5, first_blows);
    }
    mount::settle(b, actual_tgt);
    super::flight::check_wing_injury(b, actual_tgt);
    if b.actors[actual_tgt].hp <= 0 {
        on_actor_killed_ext(b, Some(atk_uid), actual_tgt, prof.is_decap, is_cleaver_melee, prof.is_decap);
        apply_uc_necrosavant_on_hit(b, atk_uid, actual_tgt, hp_dmg, was_bleeding, is_cleaver_melee);
        vessel_lifesteal(b, atk_uid, hp_dmg);
        if prof.is_pummel
            && b.actors[atk_uid].alive()
            && !b.actors[atk_uid].is_rooted()
            && tgt_tile_orig >= 0
            && (tgt_tile_orig as usize) < b.map.n_tiles
            && b.occ_actor[tgt_tile_orig as usize] < 0
        {
            let at = b.actors[atk_uid].tile;
            if at >= 0 && (b.map.levels[tgt_tile_orig as usize] - b.map.levels[at as usize]).abs() <= 1 {
                b.occ_actor[at as usize] = -1;
                b.occ_actor[tgt_tile_orig as usize] = atk_uid as i16;
                b.actors[atk_uid].tile = tgt_tile_orig;
                b.actors[atk_uid].deep_cuts_target_uid = -1;
                validate_cover_ally_links(b, atk_uid);
                b.refresh_dynamic_auras();
            }
        }
        if is_devastating_blow && !prof.is_aoe && b.actors[atk_uid].alive() {
            apply_devastating_shockwave(b, atk_uid, tgt_tile_orig);
        }
        if prof.is_heavy_stomp {
            apply_pale_heavy_stomp_splash(b, atk_uid, actual_tgt, tgt_tile_orig, prof, stomp_splash_reg, stomp_splash_arm, dir_m, Some(p_eff));
        }
        return true;
    }

    if hp_dmg > 0 && !saved_by_cmd_share {
        check_command_link_pain_trigger(b, actual_tgt, false);
    }
    apply_uc_necrosavant_on_hit(b, atk_uid, actual_tgt, hp_dmg, was_bleeding, is_cleaver_melee);
    vessel_lifesteal(b, atk_uid, hp_dmg);
    if prof.is_heavy_stomp {
        apply_pale_heavy_stomp_splash(b, atk_uid, actual_tgt, tgt_tile_orig, prof, stomp_splash_reg, stomp_splash_arm, dir_m, Some(p_eff));
    }

    // Post-hit deterministic status effects when `p_eff >= 0.50`.
    if p_eff >= 0.50 {
        if prof.is_corpse_shot && b.actors[actual_tgt].alive() {
            b.actors[actual_tgt].doom_mark_turns = 2;
            b.refresh_dynamic_auras();
        }
        if prof.is_soul_strike {
            b.actors[actual_tgt].add_fatigue(5);
            if (b.actors[actual_tgt].flags2 & FL2_IMM_DAZE) == 0 {
                b.daze(actual_tgt, 2);
            }
            for i_pr in 0..b.n_actors {
                b.actors[i_pr].effects &= !EFF_PALE_PREY;
                b.actors[i_pr].prey_turns = 0;
            }
            let prey_t = if (b.actors[atk_uid].perks & PERK_NECRO_GRANDMASTER) != 0 { 3 } else { 2 };
            b.actors[actual_tgt].prey_turns = prey_t;
            b.actors[actual_tgt].effects |= EFF_PALE_PREY;
        }
        if prof.is_pummel {
            b.stagger(actual_tgt);
            if (b.actors[actual_tgt].flags & FL_IMM_KB) == 0
                && !b.actors[actual_tgt].is_rooted()
                && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                && !((b.actors[actual_tgt].effects2 & EFF2_UC_FUNERAL_SHROUDS) != 0 && b.actors[actual_tgt].uc_mummy_wraps_intact())
            {
                let at = b.actors[atk_uid].tile;
                let tt = b.actors[actual_tgt].tile;
                let tgt_air = b.actors[actual_tgt].is_airborne();
                let mut push_t: i16 = -1;
                let mut best_d = b.map.tile_dist(at, tt);
                for dir in 0..6 {
                    let nb = b.map.neighbors[tt as usize][dir];
                    let ok = if tgt_air {
                        super::flight::can_hover_at(b, nb)
                    } else {
                        nb >= 0
                            && b.occ_actor[nb as usize] < 0
                            && b.map.static_blocked[nb as usize] == 0
                            && (b.map.levels[nb as usize] - b.map.levels[tt as usize]).abs() <= 1
                    };
                    if ok {
                        let nd = b.map.tile_dist(at, nb);
                        if nd > best_d {
                            best_d = nd;
                            push_t = nb;
                        }
                    }
                }
                if push_t >= 0 {
                    if tgt_air || !mount::held_in_saddle(b, actual_tgt) {
                        b.occ_actor[tt as usize] = -1;
                        b.occ_actor[push_t as usize] = actual_tgt as i16;
                        b.actors[actual_tgt].tile = push_t;
                    }
                    b.actors[actual_tgt].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                    if b.occ_actor[tt as usize] < 0 && !b.actors[atk_uid].is_rooted() && (b.map.levels[tt as usize] - b.map.levels[at as usize]).abs() <= 1 {
                        b.occ_actor[at as usize] = -1;
                        b.occ_actor[tt as usize] = atk_uid as i16;
                        b.actors[atk_uid].tile = tt;
                        b.actors[atk_uid].deep_cuts_target_uid = -1;
                    }
                    b.refresh_dynamic_auras();
                    settle_push(b, actual_tgt);
                }
            }
        }
        if is_devastating_blow && !prof.is_aoe && b.actors[atk_uid].alive() {
            apply_devastating_shockwave(b, atk_uid, tgt_tile_orig);
        }
        if (prof.sec_flags & SEC_FL_DEEP_IMPACT) != 0 && hp_dmg > 0 && b.actors[actual_tgt].alive() {
            let rem_hp = b.actors[actual_tgt].hp.max(1) as f32;
            let cur_m = b.actors[actual_tgt].deep_impact_mult();
            let new_m = (cur_m - (hp_dmg as f32) / rem_hp).max(0.50);
            b.actors[actual_tgt].effects |= EFF_DEEP_IMPACT;
            b.actors[actual_tgt].deep_impact_pct = (new_m * 100.0).round().clamp(50.0, 100.0) as u8;
        }
        if prof.is_stun
            && (b.actors[actual_tgt].flags & FL_IMM_STUN) == 0
            && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
        {
            let st_t = if prof.is_heavy_stomp { 1 } else if b.actors[atk_uid].is_2h() { 2 } else { 1 };
            b.stun_part(actual_tgt, st_t, p_head >= 0.50 && !prof.is_heavy_stomp);
        }
        if b.actors[actual_tgt].hp > 0 && b.actors[atk_uid].gods_gaze_stun_charges > 0 {
            b.actors[atk_uid].gods_gaze_stun_charges -= 1;
            if (b.actors[actual_tgt].flags & FL_IMM_STUN) == 0
                && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
            {
                b.stun_part(actual_tgt, 1, p_head >= 0.50);
            }
        }
        if !prof.is_ranged && (b.actors[atk_uid].perks2 & PERK2_RATTLE) != 0 && b.actors[actual_tgt].alive() {
            b.actors[actual_tgt].rattled_turns = b.actors[actual_tgt].rattled_turns.max(1);
            b.actors[actual_tgt].effects |= EFF_RATTLED;
        }
        if !prof.is_ranged
            && (b.actors[atk_uid].perks2 & PERK2_FROM_ALL_SIDES) != 0
            && (b.actors[atk_uid].flags2 & FL2_HAS_FLAIL_WEP) != 0
            && b.actors[actual_tgt].alive()
        {
            let add_s = if p_head >= 0.50 { 2u8 } else { 1u8 };
            b.actors[actual_tgt].from_all_sides_stacks = b.actors[actual_tgt].from_all_sides_stacks.saturating_add(add_s);
        }
        if !prof.is_ranged
            && hp_dmg >= 6
            && (b.actors[atk_uid].flags2 & FL2_HAS_MACE_WEP) != 0
            && !b.actors[atk_uid].is_2h()
            && !b.actors[atk_uid].has_shield()
            && (b.actors[actual_tgt].flags2 & FL2_IMM_DAZE) == 0
        {
            b.daze(actual_tgt, 1);
        }
        if (b.actors[atk_uid].perks & PERK_PALE_PLAGUE) != 0
            && b.actors[atk_uid].side != b.actors[actual_tgt].side
            && !b.actors[actual_tgt].is_undead()
            && (b.actors[actual_tgt].perks2 & PERK2_IMM_POISON) == 0
            && b.actors[actual_tgt].undead_poison_turns == 0
            && (b.actors[actual_tgt].effects & EFF_UNDEAD_POISON) == 0
        {
            b.actors[actual_tgt].undead_poison_turns = 2;
            b.actors[actual_tgt].effects |= EFF_UNDEAD_POISON;
        }
        if prof.is_knee_arrow && b.actors[actual_tgt].uses_fatigue() && (b.actors[actual_tgt].perks2 & PERK2_IMM_LEG) == 0 {
            let k_dur = (2 + b.actors[actual_tgt].neg_status_dur).max(1);
            b.actors[actual_tgt].knee_arrow_turns = b.actors[actual_tgt].knee_arrow_turns.max(k_dur);
            b.actors[actual_tgt].effects |= EFF_KNEE_ARROW;
        }
        if prof.is_rending_pounce {
            // The body skill applies one stack on hit, independent of HP damage and mainhand.
            apply_rf_bleed_stacks(b, actual_tgt, 1);
        } else if hp_dmg >= 6 && (b.actors[actual_tgt].flags & FL_IMM_BLEED) == 0 && !b.actors[actual_tgt].is_undead() {
            let bleed_add = bleed_stacks_of(&b.actors[atk_uid], prof);
            if bleed_add > 0 {
                apply_rf_bleed_stacks(b, actual_tgt, bleed_add);
            }
        }
        if hp_dmg >= 6 && b.actors[actual_tgt].alive() && !b.actors[actual_tgt].is_undead() && (b.actors[actual_tgt].perks2 & PERK2_IMM_POISON) == 0 {
            let p_dur = (3 + b.actors[actual_tgt].neg_status_dur + if (b.actors[actual_tgt].perks2 & PERK2_AILING) != 0 { 1 } else { 0 }).max(1);
            let cur_r = b.round.max(1);
            if prof.is_spider_bite {
                b.actors[actual_tgt].spider_poison_turns = p_dur;
                b.actors[actual_tgt].spider_poison_stacks = b.actors[actual_tgt].spider_poison_stacks.max(1);
                b.actors[actual_tgt].effects2 |= EFF2_SPIDER_POISON;
            }
            if b.actors[atk_uid].spider_coat_attacks > 0 {
                b.actors[atk_uid].spider_coat_attacks -= 1;
                b.actors[actual_tgt].spider_poison_turns = b.actors[actual_tgt].spider_poison_turns.max(p_dur);
                b.actors[actual_tgt].spider_poison_stacks = b.actors[actual_tgt].spider_poison_stacks.saturating_add(1).min(8);
                b.actors[actual_tgt].effects2 |= EFF2_SPIDER_POISON;
                if b.actors[actual_tgt].spider_poison_ticked_round == cur_r {
                    b.actors[actual_tgt].spider_poison_unticked = b.actors[actual_tgt].spider_poison_unticked.saturating_add(1).min(8);
                }
            }
            let mut apply_g_pois = (b.actors[atk_uid].perks2 & PERK2_GOBLIN_POISONER) != 0;
            if b.actors[atk_uid].goblin_coat_attacks > 0 {
                b.actors[atk_uid].goblin_coat_attacks -= 1;
                apply_g_pois = true;
            }
            if apply_g_pois {
                b.actors[actual_tgt].poison_turns = b.actors[actual_tgt].poison_turns.max(p_dur);
                b.actors[actual_tgt].effects |= EFF_POISONED;
            }
        }
        if !prof.is_ranged && (b.actors[atk_uid].perks2 & PERK2_WEAR_THEM_DOWN) != 0 && b.actors[actual_tgt].alive() {
            b.actors[actual_tgt].effects2 |= EFF2_WORN_DOWN;
        }
        if !prof.is_ranged
            && (b.actors[atk_uid].effects2 & EFF2_TRIP_ARTIST) != 0
            && b.actors[atk_uid].trip_artist_spent == 0
            && (b.actors[atk_uid].skills & SK_THROW_NET) != 0
            && b.actors[actual_tgt].alive()
            && atk_dist <= 1
        {
            b.actors[atk_uid].trip_artist_spent = 1;
            b.stagger(actual_tgt);
        }
        let fear_immune = b.actors[actual_tgt].crus_zeal_turns > 0;
        let fearsome_active = !fear_immune && (b.actors[atk_uid].perks & PERK_FEARSOME) != 0;
        if (hp_dmg >= 15 || (fearsome_active && hp_dmg >= 1)) && talents::feels_wound(&b.actors[actual_tgt], hp_dmg) {
            let threat = if fearsome_active { Some(atk_uid) } else { None };
            check_struck(b, threat, actual_tgt);
        }
        let has_sdmg_cur = (prof.dmg_meta & SDMG_KNOWN) != 0;
        let is_blunt_atk = if has_sdmg_cur {
            (prof.dmg_meta & SDMG_BLUNT) != 0
        } else {
            !prof.is_puncture
                && !prof.is_gash
                && !prof.is_rupture
                && !prof.is_gouge
                && (prof.sec_flags & SEC_FL_SWORD_THRUST) == 0
                && (((prof.sec_flags & (SEC_FL_BLUNT_DMG | SEC_FL_MIN10_ARMOR_ONLY | SEC_FL_DEEP_OR_POUND | SEC_FL_DEEP_IMPACT)) != 0)
                    || prof.is_stun
                    || prof.is_pummel
                    || (b.actors[atk_uid].flags2 & (FL2_HAS_HAMMER_WEP | FL2_HAS_MACE_WEP | FL2_HAS_FLAIL_WEP)) != 0)
        };
        *bb_last_hit = Some((actual_tgt, hp_dmg, is_blunt_atk, p_head >= 0.50));
    }

    // Expected Follow Up strikes from unengaged allies scaled by `p_eff`.
    if !prof.is_ranged
        && !prof.is_free_counter
        && !prof.is_follow_up
        && b.active_uid == atk_uid as i16
        && b.actors[actual_tgt].alive()
        && b.actors[atk_uid].side != b.actors[actual_tgt].side
        && b.actors[atk_uid].follow_up_proccer_seq != b.skill_exec_seq
    {
        b.actors[atk_uid].follow_up_proccer_seq = b.skill_exec_seq;
        let atk_side = b.actors[atk_uid].side;
        for au in 0..b.n_actors {
            if au == atk_uid || !b.actors[actual_tgt].alive() {
                continue;
            }
            let au_air = b.actors[au].is_airborne();
            if !b.actors[au].alive()
                || b.actors[au].side != atk_side
                || b.actors[actual_tgt].is_airborne() != au_air
                || (b.actors[au].effects2 & EFF2_FOLLOW_UP) == 0
                || b.actors[au].disarm_turns > 0
                || !b.actors[au].has_zoc()
                || b.actors[au].tile < 0
                || b.actors[actual_tgt].tile < 0
                || zoc_count_at_layer(b, b.actors[au].tile, atk_side, au_air) != 0
            {
                continue;
            }
            let au_t = b.actors[au].tile;
            let tgt_t = b.actors[actual_tgt].tile;
            let d = b.map.tile_dist(au_t, tgt_t);
            let p_rmin = b.actors[au].pri_min_r as i32;
            let p_rmax = b.actors[au].pri_max_r as i32;
            if d > 2
                || d < p_rmin
                || d > p_rmax
                || (!au_air
                    && ((b.map.levels[au_t as usize] - b.map.levels[tgt_t as usize]).abs() > 1
                        || !crate::hex::has_los(&b.map, au_t, tgt_t)))
            {
                continue;
            }
            let malus = (30 + 10 * (b.actors[au].follow_up_procs as i32)).min(90);
            let mut p_fu = AttackProfile::reaction_of(&b.actors[au]);
            p_fu.ap_cost = 0;
            p_fu.fat_cost = 0;
            p_fu.fat_is_final = true;
            p_fu.is_free_counter = true;
            p_fu.is_follow_up = true;
            p_fu.dmg_mult *= 1.0 - (malus as f32) * 0.01;
            b.actors[au].follow_up_procs = b.actors[au].follow_up_procs.saturating_add(1);
            let mut dummy_bb = None;
            let mut dummy_hit = false;
            let _ = execute_attack_hit_expected(b, au, actual_tgt, &p_fu, p_eff, true, &mut dummy_bb, &mut dummy_hit);
        }
    }

    run_expected_counter(b);
    true
}

/// `trait.oath_of_fortification`: a shield shove leaves its victim staggered.
fn fortified_shove(b: &mut FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile) {
    let a = &b.actors[atk];
    if prof.is_knockback && a.has_shield() && a.tac_abil_mask & TAC_SM_KICK == 0 && a.talents.has(Talent::OathFortified) {
        b.stagger(tgt);
    }
}

/// `MV_DiversionDamageMult`.
const ASTRAY_DAMAGE: f32 = 0.75;

/// `onShieldHit`: any blow that lands on the shield scratches it, a couched lance smashes it.
fn strike_shield(b: &mut FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile) {
    let lance = b.actors[atk].lance;
    if prof.couched > 0 {
        let [low, high] = lance.shield_damage;
        let damage = b.rng.randint(low.into(), high.into()) as i16;
        damage_shield(b, tgt, damage);
        b.actors[atk].wear_lance(lance.wear.into());
    } else {
        damage_shield(b, tgt, BASIC_SHIELD_DAMAGE);
    }
}

/// `strike_shield` of a charge, spread over the chance that the shield catches the lance.
fn strike_shield_expected(b: &mut FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile, missed: f32) {
    if prof.couched == 0 || !prof.use_shield || !b.actors[tgt].has_shield() {
        return;
    }
    let caught = (raw_shield_defense(&b.actors[tgt], prof.is_ranged) * 0.02).clamp(0.0, missed);
    let lance = b.actors[atk].lance;
    let [low, high] = lance.shield_damage.map(f32::from);
    damage_shield(b, tgt, (caught * (low + high) * 0.5).round() as i16);
    b.actors[atk].wear_lance(caught * f32::from(lance.wear));
}

/// `Const.Combat.WeaponDurabilityLossOnHit`.
const WEAPON_WEAR_ON_HIT: f32 = 3.0;

/// `Const.Combat.BasicShieldDamage`.
const BASIC_SHIELD_DAMAGE: i16 = 1;

/// `MV_getShieldBonus`.
pub(super) fn raw_shield_defense(t: &FlatActor, ranged: bool) -> f32 {
    let mastery = if t.perks & PERK_SHIELD_MASTERY != 0 { 1.25 } else { 1.0 };
    let wall = if t.effects & EFF_SHIELDWALL != 0 { 2.0 } else { 1.0 };
    let (melee, shots) = t.shield_item_defense();
    (if ranged { shots } else { melee }) * mastery * wall
}

/// Tiles `skill.divertAttack` may choose from, and the chance that it does nothing for fear of its own side.
fn stray_paths(b: &FlatBattleState, atk: usize, tgt: usize) -> Option<(&[i16], f32)> {
    let (from, tile) = (b.actors[atk].tile, b.actors[tgt].tile);
    if !b.actors[atk].alive() || from < 0 || tile < 0 {
        return None;
    }
    let distance = b.map.tile_dist(from, tile);
    let around = &b.map.neighbors[tile as usize];
    let side = b.actors[atk].side;
    let tgt_air = b.actors[tgt].is_airborne();
    let is_ally = |t: &i16| {
        *t >= 0 && b.occ_actor[*t as usize] >= 0 && {
            let u = b.occ_actor[*t as usize] as usize;
            b.actors[u].side == side && b.actors[u].is_airborne() == tgt_air
        }
    };
    let held = if !b.actor_is_player_controlled(atk) && around.iter().any(is_ally) { 0.25 } else { 0.0 };
    match distance {
        ..=2 => None,
        3 => {
            let dir = b.map.direction_to(from, tile);
            Some((&around[dir..=dir], held))
        }
        _ => Some((&around[..], held)),
    }
}

/// Who stands where a stray shot from `tile` ends on the target's height layer, unless a cliff stops a ground shot (§2.1.2).
fn stray_victim(b: &FlatBattleState, tgt: usize, tile: i16, next: i16) -> Option<usize> {
    if next < 0 || b.occ_actor[next as usize] < 0 {
        return None;
    }
    let victim = b.occ_actor[next as usize] as usize;
    let tgt_air = b.actors[tgt].is_airborne();
    if !b.actors[victim].alive() || b.actors[victim].is_airborne() != tgt_air {
        return None;
    }
    if !tgt_air && b.map.levels[next as usize] - b.map.levels[tile as usize] > 1 {
        return None;
    }
    Some(victim)
}

fn stray_shot(prof: &AttackProfile) -> AttackProfile {
    AttackProfile { ap_cost: 0, fat_cost: 0, fat_is_final: true, astray: true, ..*prof }
}

/// `divert_miss` spread over all the ways the shot can go.
fn divert_miss_expected(b: &mut FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile, missed: f32) {
    let caught = if prof.use_shield && b.actors[tgt].has_shield() { raw_shield_defense(&b.actors[tgt], true) * 0.02 } else { 0.0 };
    let tile = b.actors[tgt].tile;
    let Some((paths, held)) = stray_paths(b, atk, tgt) else { return };
    let chance = (missed - caught).max(0.0) * (1.0 - held) / paths.len() as f32;
    let victims: Vec<usize> = paths.iter().filter_map(|&next| stray_victim(b, tgt, tile, next)).collect();
    for victim in victims {
        execute_attack_hit_expected(b, atk, victim, &stray_shot(prof), chance, true, &mut None, &mut false);
    }
}

/// `skill.divertAttack`: a missed shot flies on to a tile next to its target.
fn divert_miss(b: &mut FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile, landing: &mut i16) {
    let tile = b.actors[tgt].tile;
    let Some((paths, held)) = stray_paths(b, atk, tgt) else { return };
    let paths = paths.to_vec();
    if held > 0.0 && b.rng.randint(1, 100) <= 25 {
        return;
    }
    let next = paths[if paths.len() > 1 { b.rng.randint(0, 5) as usize } else { 0 }];
    let Some(victim) = stray_victim(b, tgt, tile, next) else { return };
    let stray = stray_shot(prof);
    let mut tile_hit = next;
    let mut hit = false;
    execute_attack_hit(b, atk, victim, &stray, &mut None, &mut tile_hit, &mut hit);
    if hit {
        *landing = next;
    }
}

fn execute_attack_hit(
    b: &mut FlatBattleState,
    atk_uid: usize,
    tgt_uid: usize,
    prof: &AttackProfile,
    bb_last_hit: &mut Option<(usize, i32, bool, bool)>,
    landing: &mut i16,
    landed_hit: &mut bool,
) -> bool {
    if b.expected_afterstate_mode {
        return execute_attack_hit_expected(b, atk_uid, tgt_uid, prof, 1.0, false, bb_last_hit, landed_hit);
    }
    let (mut blow, mut landed) = (None, false);
    let done = resolve_hit_roll(b, atk_uid, tgt_uid, prof, bb_last_hit, landing, &mut landed, &mut blow);
    if done && b.active_uid == atk_uid as i16 { b.actors[atk_uid].fangs_ready = false; }
    finish_blow(b, [atk_uid, tgt_uid], blow, prof, landed);
    *landed_hit |= landed;
    done
}

fn resolve_hit_roll(
    b: &mut FlatBattleState,
    atk_uid: usize,
    tgt_uid: usize,
    prof: &AttackProfile,
    bb_last_hit: &mut Option<(usize, i32, bool, bool)>,
    landing: &mut i16,
    landed_hit: &mut bool,
    blow: &mut Option<talents::Blow>,
) -> bool {
    if !b.actors[atk_uid].alive() || !b.actors[tgt_uid].alive() {
        return false;
    }
    if !prof.is_ranged && !b.actors[atk_uid].same_layer(&b.actors[tgt_uid]) {
        return false;
    }
    if b.actors[atk_uid].ap < prof.ap_cost {
        return false;
    }
    let eff_fat = if prof.fat_is_final {
        prof.fat_cost
    } else {
        b.actors[atk_uid].active_skill_fat_cost(prof.fat_cost)
    };
    if !b.actors[atk_uid].can_afford_skill_fat(eff_fat) {
        return false;
    }
    // `actives.lunge` / `actives.pale_rending_pounce`: verify unrooted + valid adjacent empty landing tile, teleport attacker ignoring ZoC before attack roll!
    if prof.is_lunge || (prof.is_rending_pounce && !prof.later_hit) {
        if b.actors[atk_uid].is_rooted() {
            return false;
        }
        let old_t = b.actors[atk_uid].tile;
        let lunge_dest = if prof.is_rending_pounce {
            find_pounce_dest(b, old_t, b.actors[tgt_uid].tile)
        } else {
            find_lunge_dest(b, old_t, b.actors[tgt_uid].tile, prof.max_r)
        };
        if lunge_dest < 0 {
            return false;
        }
        if prof.is_rending_pounce {
            b.actors[atk_uid].pounce_used_round = b.round;
        }
        if old_t >= 0 && (old_t as usize) < b.map.n_tiles {
            b.occ_actor[old_t as usize] = -1;
        }
        b.occ_actor[lunge_dest as usize] = atk_uid as i16;
        b.actors[atk_uid].tile = lunge_dest;
        b.actors[atk_uid].tiles_moved += 1;
        b.actors[atk_uid].deep_cuts_target_uid = -1;
        b.actors[atk_uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
        clear_cover_ally_link(b, atk_uid);
        b.refresh_dynamic_auras();
        if !prof.is_free_counter {
            b.actors[atk_uid].clear_gain_ground_tiles();
        }
    }

    let tgt_tile_orig = b.actors[tgt_uid].tile;
    let is_devastating_blow = prof.is_devastating || (prof.sec_flags & SEC_FL_DEVASTATING_BLOW) != 0;
    if is_devastating_blow && !prof.later_hit {
        b.actors[atk_uid].devastating_cd_until = b.round.saturating_add(2);
    }

    b.actors[atk_uid].ap -= prof.ap_cost;
    b.actors[atk_uid].spend_skill_fat(eff_fat);
    b.actors[atk_uid].uc_attacked_this_turn = 1;
    b.actors[tgt_uid].struck_at = b.actors[tgt_uid].struck_at.saturating_add(1);
    if prof.is_flames() {
        b.actors[atk_uid].burn_out_lance();
    }
    if !prof.later_hit && !prof.is_free_counter {
        apply_fly_swarm_action_fatigue(b, atk_uid);
    }
    b.actors[atk_uid].used_skill = 1;
    if !prof.later_hit && !prof.is_free_counter {
        b.actors[atk_uid].passing_step_ready = 0;
    }
    on_actor_used_active_skill(b, atk_uid, prof.is_free_counter || prof.later_hit);
    // Gen 88 (#91): `perk.rf_deep_cuts` `onBeforeAnySkillExecuted` resets target on target switch, non-cutting skill, bleed-immune target, or off-turn.
    if !prof.later_hit
        && !prof.is_free_counter
        && !prof.is_whirl_extra
        && !prof.is_flail_spin_extra
        && !prof.is_follow_up
    {
        if (b.actors[atk_uid].perks2 & PERK2_DEEP_CUTS) != 0 {
            let active_ok = b.active_uid < 0 || b.active_uid == atk_uid as i16;
            let cut_pre = is_cutting_attack(&b.actors[atk_uid], prof);
            let tgt_bleed_imm = (b.actors[tgt_uid].flags & FL_IMM_BLEED) != 0 || b.actors[tgt_uid].is_undead();
            if !active_ok
                || !cut_pre
                || tgt_bleed_imm
                || b.actors[atk_uid].deep_cuts_target_uid != tgt_uid as i16
            {
                b.actors[atk_uid].deep_cuts_target_uid = -1;
            }
        }
        // Gen 88 (#90): Consume `perk.rf_offhand_training` when any non-free offhand item attack skill runs on own turn.
        if (prof.slot_wep_meta & SWEP_OFFHAND_ITEM) != 0
            || prof.is_shield_bash
            || (prof.is_knockback
                && b.actors[atk_uid].has_shield()
                && (b.actors[atk_uid].tac_abil_mask & TAC_SM_KICK) == 0)
        {
            consume_offhand_training_if_active(b, atk_uid);
        }
    }
    let had_cheap_trick = (b.actors[atk_uid].effects & EFF_CHEAP_TRICK) != 0;
    let had_between_eyes = !prof.is_ranged && (b.actors[atk_uid].effects & EFF_BETWEEN_THE_EYES) != 0;

    // Ammo / reload state
    if prof.is_ranged && prof.front_id != FrontSkill::OrcShamanTotemGaze as u8 && !prof.is_corpse_shot && !prof.astray && prof.mount_strike == super::profile::MountStrike::None {
        if prof.is_handgonne || b.actors[atk_uid].flags & FL_IS_XBOW != 0 {
            b.actors[atk_uid].flags &= !FL_IS_LOADED;
        } else if b.actors[atk_uid].ammo > 0 {
            b.actors[atk_uid].ammo -= 1;
        }
    }

    if prof.lodges_in_shield_of(&b.actors[tgt_uid]) {
        lodge_in_shield(b, atk_uid, tgt_uid, prof, 1.0);
        return true;
    }

    // Ranged cover diversion check (75% blocked by intervening unit; Bullseye 50%; `rf_take_aim` zeroes cover!)
    let mut actual_tgt = tgt_uid;
    let mut ranged_unobstructed = true;
    let mut shot = *prof;
    if prof.is_ranged && !prof.is_aoe && !prof.astray {
        let used_ta = (b.actors[atk_uid].effects & EFF_TAKE_AIM) != 0 && (b.actors[atk_uid].flags & FL_IS_XBOW) != 0;
        b.actors[atk_uid].effects &= !EFF_TAKE_AIM;
        if !used_ta {
            let blockers: Vec<usize> = ranged_cover_blockers(b, atk_uid, b.actors[atk_uid].tile, tgt_uid).collect();
            if !blockers.is_empty() {
                ranged_unobstructed = false;
                let div_pct = (100.0f32 * veterans::blocked_share(b, atk_uid, tgt_uid)).ceil() as i32;
                if b.rng.randint(1, 100) <= div_pct {
                    let bu = blockers[if blockers.len() > 1 { b.rng.randint(0, blockers.len() as i32 - 1) as usize } else { 0 }];
                    actual_tgt = bu;
                    *landing = b.actors[bu].tile;
                    shot.astray = true;
                }
            }
        }
    }
    let prof = &shot;

    // Overwhelm applies even on miss!
    if (b.actors[atk_uid].perks & PERK_OVERWHELM) != 0 && b.actors[actual_tgt].is_turn_done == 0 {
        b.overwhelm(actual_tgt);
    }

    // Local `bgp_graft_bone_effect`: Bone Thorns reflects piercing HP damage on ANY hostile melee attack (hit OR miss!)
    if !prof.is_ranged
        && b.actors[actual_tgt].bone_arm_pool > 0
        && b.actors[actual_tgt].bone_thorns > 0
        && b.actors[atk_uid].side != b.actors[actual_tgt].side
    {
        let thorns = b.actors[actual_tgt].bone_thorns;
        b.actors[atk_uid].apply_hp_damage_uc_aware(thorns);
        if b.actors[actual_tgt].side == 0 { b.p_dmg += thorns as i32; } else { b.e_dmg += thorns as i32; }
        if b.actors[atk_uid].hp <= 0 {
            if (b.actors[atk_uid].perks & PERK_PALE_UNLIFE) != 0 && b.actors[atk_uid].unlife_used == 0 {
                b.actors[atk_uid].unlife_used = 1;
                if b.actors[atk_uid].is_uc_deathless() {
                    b.actors[atk_uid].set_uc_pool_pct(0.30);
                } else {
                    b.actors[atk_uid].hp = ((b.actors[atk_uid].hp_max as f32) * 0.30).floor().max(1.0) as i16;
                }
                b.actors[atk_uid].bleed_stacks = 0;
                b.actors[atk_uid].poison_turns = 0;
                b.actors[atk_uid].undead_poison_turns = 0;
                b.actors[atk_uid].corpse_poison_turns = 0;
                b.actors[atk_uid].spider_poison_turns = 0;
                b.actors[atk_uid].spider_poison_stacks = 0;
                b.actors[atk_uid].spider_poison_unticked = 0;
                b.actors[atk_uid].effects &= !(EFF_POISONED | EFF_UNDEAD_POISON);
                b.actors[atk_uid].effects2 &= !(EFF2_PALE_CORPSE_POISON | EFF2_SPIDER_POISON);
            } else if trigger_nine_lives_if_eligible(b, atk_uid) {
            } else if try_uc_rise_from_bones(b, atk_uid) {
            } else if try_uc_deferred_death(b, atk_uid) {
            }
            if b.actors[atk_uid].hp <= 0 {
                on_actor_killed(b, Some(actual_tgt), atk_uid, false);
                return true;
            }
        }
        check_command_link_pain_trigger(b, atk_uid, false);
    }

    // Gen 88 (#17): Lock Exploit Opening hit/damage eligibility BEFORE any mask clearing!
    let had_exploit = !prof.is_ranged
        && (b.actors[atk_uid].perks2 & PERK2_EXPLOIT_OPENING) != 0
        && (b.actors[atk_uid].exploit_mask & (1u64 << (actual_tgt.min(63)))) != 0;
    *blow = talents::Blow::aim(b, atk_uid, actual_tgt);
    let mount_mult = mount::mount_attack_mult(b, atk_uid, actual_tgt, prof);
    let hc = calc_hitchance(b, atk_uid, actual_tgt, prof);
    let first_blows = mount::spend_first_blows(b, atk_uid, actual_tgt, prof);
    if had_cheap_trick {
        b.actors[atk_uid].effects &= !EFF_CHEAP_TRICK;
    }
    if had_between_eyes {
        b.actors[atk_uid].effects &= !EFF_BETWEEN_THE_EYES;
    }
    // Gen 88 (#54): Bearded Blade offensive buff is always consumed on the holder's next melee attack (hit OR miss)
    let had_atk_bearded = !prof.is_ranged && (b.actors[atk_uid].effects2 & EFF2_BEARDED_BLADE) != 0;
    if had_atk_bearded {
        b.actors[atk_uid].effects2 &= !EFF2_BEARDED_BLADE;
    }
    // Gen 88 (#45): Sweeping Strikes activates +3 Reach (and +6 vs swept targets) even on full miss!
    if !prof.is_ranged && prof.is_aoe && (b.actors[atk_uid].perks & PERK_SWEEPING_STRIKES) != 0 {
        b.actors[atk_uid].effects |= EFF_SWEEPING_ACTIVE;
        b.actors[atk_uid].sweeping_targets_mask |= 1u64 << (actual_tgt.min(63));
    }
    // Gen 88 (#46): `perk.rf_bolster` triggers ONCE per cast even on miss (reach>=6 melee weapon, unengaged, same faction, !fleeing, <Confident)
    if !prof.is_ranged
        && b.actors[atk_uid].pri_is_wep != 0
        && (b.actors[atk_uid].perks2 & PERK2_BOLSTER) != 0
        && b.actors[atk_uid].bolster_last_seq != b.skill_exec_seq
        && b.actors[atk_uid].reach >= 6
        && zoc_count_at_layer(b, b.actors[atk_uid].tile, b.actors[atk_uid].side, b.actors[atk_uid].is_airborne()) == 0
    {
        b.actors[atk_uid].bolster_last_seq = b.skill_exec_seq;
        let at = b.actors[atk_uid].tile as usize;
        let asd = b.actors[atk_uid].side;
        let afac = b.actors[atk_uid].faction;
        let atk_air = b.actors[atk_uid].is_airborne();
        for d_bol in 0..6 {
            let nb = b.map.neighbors[at][d_bol];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                if b.actors[au].alive()
                    && b.actors[au].is_airborne() == atk_air
                    && b.actors[au].side == asd
                    && b.actors[au].faction == afac
                    && !b.actors[au].is_undead()
                    && b.actors[au].morale != MORALE_FLEEING
                    && b.actors[au].morale != MORALE_IGNORE
                    && b.actors[au].morale < MORALE_CONFIDENT
                {
                    check_morale_dir(b, au, 1, 0);
                }
            }
        }
    }
    let mut final_roll = b.rng.randint(1, 100);
    // Gen 88 (#95): `perk.rf_wear_them_down` defensive RerollDefenseChance (+20% per qualifying debuff on attacker).
    if !prof.no_hitchance && final_roll <= hc {
        let wtd_rr = wear_them_down_reroll_chance(&b.actors[atk_uid], &b.actors[actual_tgt]);
        if wtd_rr > 0 && b.rng.randint(1, 100) <= wtd_rr {
            final_roll = b.rng.randint(1, 100);
        }
    }
    // Gen 88 (#72): `perk.rf_dynamic_duo` registers melee attack/defense partner bonuses on both hit and miss!
    if !prof.is_ranged {
        if let Some(pu) = b.is_dynamic_duo_enabled(atk_uid) {
            b.actors[pu].duo_def_mask |= 1u64 << (actual_tgt.min(63));
        }
        if let Some(pu) = b.is_dynamic_duo_enabled(actual_tgt) {
            b.actors[pu].duo_atk_mask |= 1u64 << (atk_uid.min(63));
        }
    }
    if !prof.no_hitchance && final_roll > hc {
        // Evading tires, which would weaken the shield.
        let shield_reach = 2.0 * raw_shield_defense(&b.actors[actual_tgt], prof.is_ranged);
        talents::after_miss(b, atk_uid, actual_tgt, prof);
        // Gen 88 (#74): Miss immediately clears `perk.rf_double_strike`
        b.actors[atk_uid].double_strike_active = 0;
        // Gen 88 (#54): Offensive Bearded Blade disarm roll runs even on miss!
        if had_atk_bearded
            && b.actors[actual_tgt].alive()
            && b.actors[actual_tgt].pri_is_wep != 0
            && (b.actors[actual_tgt].flags & FL_IMM_DISARM) == 0
            && b.rng.randint(1, 100) <= hc
        {
            let dur = if b.active_uid == actual_tgt as i16 { 2 } else { 1 };
            b.disarm(actual_tgt, dur);
        }
        // Gen 88 (#54): Defensive Bearded Blade on defender triggers on melee miss if `rand(1,100) > hc`
        if !prof.is_ranged
            && (b.actors[actual_tgt].effects2 & EFF2_BEARDED_BLADE) != 0
            && b.actors[atk_uid].alive()
            && b.actors[atk_uid].side != b.actors[actual_tgt].side
            && b.actors[atk_uid].pri_is_wep != 0
            && b.rng.randint(1, 100) > hc
        {
            b.actors[actual_tgt].effects2 &= !EFF2_BEARDED_BLADE;
            if (b.actors[atk_uid].flags & FL_IMM_DISARM) == 0 {
                let dur = if b.active_uid == atk_uid as i16 { 2 } else { 1 };
                b.disarm(atk_uid, dur);
            }
        }
        if !prof.is_ranged {
            b.actors[actual_tgt].tire_evading();
        }
        if !prof.is_ranged {
            b.actors[atk_uid].pale.phase_turns = 0;
            let target = &mut b.actors[actual_tgt];
            if target.pale.traits & GHOST_PHASE_SHIFT != 0 && target.pale.phase_round != b.round as i16 {
                target.pale.phase_round = b.round as i16;
                target.pale.phase_turns = 2;
            }
            let traits = target.pale.traits;
            if b.map.tile_dist(b.actors[atk_uid].tile, b.actors[actual_tgt].tile) == 1 {
                if traits & GHOST_VOID_DUALITY != 0 && b.actors[atk_uid].side != b.actors[actual_tgt].side {
                    try_apply_grave_chill(b, atk_uid);
                }
                if traits & GHOST_MIST_WARD != 0
                    && !b.actors[atk_uid].is_uc_deathless()
                    && b.actors[atk_uid].uses_fatigue()
                {
                    b.actors[atk_uid].fat = (b.actors[atk_uid].fat + 8).min(b.actors[atk_uid].fat_max);
                }
            }
        }
        if (b.actors[atk_uid].perks & PERK_FAST_ADAPTION) != 0 {
            b.actors[atk_uid].fa_stacks = (b.actors[atk_uid].fa_stacks + 1).min(FA_MOST);
        }
        // Gen 88 (#28): Tempo stacks ONLY on active turn, non-ranged sword weapon attack, deduped by (skill_seq, target_uid)
        if !prof.is_ranged
            && !prof.is_free_counter
            && b.active_uid == atk_uid as i16
            && b.actors[atk_uid].is_tempo_enabled()
            && b.actors[atk_uid].pri_is_wep != 0
        {
            if b.actors[atk_uid].tempo_carry_over != 0 {
                b.actors[atk_uid].tempo_stacks = 0;
                b.actors[atk_uid].tempo_carry_over = 0;
            }
            let t_bit = 1u64 << (actual_tgt.min(63));
            if b.actors[atk_uid].tempo_last_skill_seq != b.skill_exec_seq {
                b.actors[atk_uid].tempo_last_skill_seq = b.skill_exec_seq;
                b.actors[atk_uid].tempo_hit_mask_seq = 0;
            }
            if (b.actors[atk_uid].tempo_hit_mask_seq & t_bit) == 0 {
                b.actors[atk_uid].tempo_hit_mask_seq |= t_bit;
                b.actors[atk_uid].tempo_stacks = b.actors[atk_uid].tempo_stacks.saturating_add(1).min(20);
            }
        }
        if !prof.is_ranged {
            b.actors[atk_uid].hit_enemies_mask &= !(1u64 << (actual_tgt.min(63)));
            if !prof.is_aoe {
                // Gen 88 (#17): Clear ALL tracked Exploit Opening targets after attack (even on miss!)
                b.actors[atk_uid].exploit_mask = 0;
            }
            if (b.actors[atk_uid].flags2 & FL2_HAS_SPEAR_WEP) != 0 {
                b.actors[atk_uid].spear_mastery_spent = 1;
            }
            if (b.actors[actual_tgt].perks2 & PERK2_EXPLOIT_OPENING) != 0 {
                b.actors[actual_tgt].exploit_mask |= 1u64 << (atk_uid.min(63));
            }
        }
        if (b.actors[actual_tgt].perks & PERK_SURVIVAL_INSTINCT) != 0 {
            b.actors[actual_tgt].si_miss_stacks = (b.actors[actual_tgt].si_miss_stacks + 1).min(5);
        }

        // Active `effects.riposte`: adjacent melee miss triggers 100% free sword counterattack (-10 hit unless Sword Mastery)
        let ignore_riposte = (prof.sec_flags & SEC_FL_IGNORE_RIPOSTE) != 0;
        if !prof.is_ranged
            && !prof.is_free_counter
            && !ignore_riposte
            && (b.actors[actual_tgt].effects & EFF_RIPOSTE) != 0
            && b.actors[actual_tgt].has_zoc()
            && b.map.tile_dist(b.actors[atk_uid].tile, b.actors[actual_tgt].tile) == 1
        {
            let mut p_rip = AttackProfile::reaction_of(&b.actors[actual_tgt]);
            p_rip.ap_cost = 0;
            p_rip.fat_cost = 0;
            p_rip.is_free_counter = true;
            if (b.actors[actual_tgt].perks & PERK_MAST_SWORD) == 0 {
                p_rip.hit_bonus -= 10;
            }
            execute_attack(b, actual_tgt, atk_uid, &p_rip);
        } else if !prof.is_ranged
            && !prof.is_free_counter
            && !ignore_riposte
            && b.active_uid != actual_tgt as i16
            && (b.actors[actual_tgt].effects & EFF_HOOKED_SHIELD) == 0
            && b.actors[actual_tgt].has_zoc()
            && b.map.tile_dist(b.actors[atk_uid].tile, b.actors[actual_tgt].tile) == 1
        {
            // Gen 88 (#47): Exact `perk.rf_rebuke` gate (ignore_riposte, !own turn, per-skill dedup, unshielded fatigue gate & morale check)
            let tgt_a = &b.actors[actual_tgt];
            let reb_ch = rebuke_chance(tgt_a, b.skill_exec_seq);
            if reb_ch > 0 && b.rng.randint(1, 100) <= reb_ch {
                b.actors[actual_tgt].rebuke_last_seq = b.skill_exec_seq;
                if !b.actors[actual_tgt].has_shield()
                    && !b.actors[actual_tgt].en_garde_rebuke
                    && b.actors[actual_tgt].uses_fatigue()
                    && !roll_morale_check(b, actual_tgt, 0)
                {
                    let defender = &mut b.actors[actual_tgt];
                    let aoo_fat = defender.active_skill_fat_cost(defender.pri_fat as i16);
                    defender.spend_skill_fat(aoo_fat);
                }
                let mut p_reb = AttackProfile::reaction_of(&b.actors[actual_tgt]);
                p_reb.ap_cost = 0;
                p_reb.fat_cost = 0;
                p_reb.fat_is_final = true;
                p_reb.is_free_counter = true;
                execute_attack(b, actual_tgt, atk_uid, &p_reb);
            }
        }
        // Gen 88 (#34): Devastating Blow shockwave STILL fires on miss if attacker survived!
        if is_devastating_blow && !prof.is_aoe && b.actors[atk_uid].alive() {
            apply_devastating_shockwave(b, atk_uid, tgt_tile_orig);
        }
        if prof.is_corpse_shot && !prof.later_hit {
            *landing = tgt_tile_orig;
        }
        let blocked = prof.use_shield && b.actors[actual_tgt].has_shield()
            && final_roll as f32 <= hc as f32 + shield_reach;
        if blocked {
            strike_shield(b, atk_uid, actual_tgt, prof);
        } else if prof.is_ranged && !prof.is_aoe && !prof.astray {
            divert_miss(b, atk_uid, actual_tgt, prof, landing);
        }
        return true;
    }

    // Hit!
    let had_double_strike = !prof.is_ranged
        && !prof.is_aoe
        && (b.actors[atk_uid].perks2 & PERK2_DOUBLE_STRIKE) != 0
        && b.actors[atk_uid].double_strike_active != 0;
    if (b.actors[atk_uid].perks2 & PERK2_DOUBLE_STRIKE) != 0 {
        b.actors[atk_uid].double_strike_active = if !prof.is_ranged && !prof.is_aoe { 1 } else { 0 };
    }
    b.actors[actual_tgt].effects &= !EFF_SLEEPING;
    // Gen 88 (#54): Offensive Bearded Blade independent disarm roll on hit!
    if had_atk_bearded
        && b.actors[actual_tgt].alive()
        && b.actors[actual_tgt].pri_is_wep != 0
        && (b.actors[actual_tgt].flags & FL_IMM_DISARM) == 0
        && b.rng.randint(1, 100) <= hc
    {
        let dur = if b.active_uid == actual_tgt as i16 { 2 } else { 1 };
        b.disarm(actual_tgt, dur);
    }
    let target_fat_before = b.actors[actual_tgt].fat;
    let dealt = prof.fatigue_dealt(&b.actors[atk_uid]);
    b.actors[actual_tgt].tire_struck(dealt);
    b.actors[atk_uid].fa_stacks = 0;
    // Gen 88 (#28): Tempo stacks ONLY on active turn, non-ranged sword weapon attack, deduped by (skill_seq, target_uid)
    if !prof.is_ranged
        && !prof.is_free_counter
        && b.active_uid == atk_uid as i16
        && b.actors[atk_uid].is_tempo_enabled()
        && b.actors[atk_uid].pri_is_wep != 0
    {
        if b.actors[atk_uid].tempo_carry_over != 0 {
            b.actors[atk_uid].tempo_stacks = 0;
            b.actors[atk_uid].tempo_carry_over = 0;
        }
        let t_bit = 1u64 << (actual_tgt.min(63));
        if b.actors[atk_uid].tempo_last_skill_seq != b.skill_exec_seq {
            b.actors[atk_uid].tempo_last_skill_seq = b.skill_exec_seq;
            b.actors[atk_uid].tempo_hit_mask_seq = 0;
        }
        if (b.actors[atk_uid].tempo_hit_mask_seq & t_bit) == 0 {
            b.actors[atk_uid].tempo_hit_mask_seq |= t_bit;
            b.actors[atk_uid].tempo_stacks = b.actors[atk_uid].tempo_stacks.saturating_add(1).min(20);
        }
    }
    if (b.actors[actual_tgt].perks & PERK_SURVIVAL_INSTINCT) != 0 {
        b.actors[actual_tgt].si_hit_stacks = (b.actors[actual_tgt].si_hit_stacks + 1).min(2);
    }
    if (b.actors[atk_uid].perks & PERK_REACH_ADV) != 0 && b.actors[atk_uid].is_2h() {
        b.actors[atk_uid].reach_adv_stacks = (b.actors[atk_uid].reach_adv_stacks + 1).min(5);
    }
    if !prof.is_ranged {
        b.actors[atk_uid].hit_enemies_mask |= 1u64 << (actual_tgt.min(63));
        if (b.actors[atk_uid].flags2 & FL2_HAS_SPEAR_WEP) != 0 {
            b.actors[atk_uid].spear_mastery_spent = 1;
        }
        // Gen 88 (#39): Exact `rf_passing_step_skill.nut` trigger:
        // own active turn only, no free counter/follow-up/whirling extra, respects `passing_step_cfg`
        // (ReqSword / ReqCutting / ReqOffhandFree incl. offhand net, modified by Fencer / Blade Dancer / Assassin/DD/GoblinFighter)
        // and uses live `SDMG_*` metadata when available (no bogus Cleaver/Axe fallback when ReqSword is set).
        if (b.actors[atk_uid].skills & SK_PASSING_STEP) != 0
            && !prof.is_free_counter
            && !prof.is_follow_up
            && !prof.is_whirl_extra
            && (b.active_uid < 0 || b.active_uid == atk_uid as i16)
        {
            let ps_cfg = b.actors[atk_uid].passing_step_cfg;
            let req_sword = (ps_cfg & PSCFG_REQ_SWORD) != 0;
            let req_cutting = (ps_cfg & PSCFG_REQ_CUTTING) != 0;
            let req_offhand_free = (ps_cfg & PSCFG_REQ_OFFHAND_FREE) != 0;
            let has_sdmg = (prof.dmg_meta & SDMG_KNOWN) != 0;
            let sword_ok = if !req_sword {
                true
            } else if has_sdmg {
                (prof.dmg_meta & SDMG_IS_WEAPON) != 0 && (prof.dmg_meta & SDMG_WEP_SWORD) != 0
            } else {
                b.actors[atk_uid].pri_is_wep != 0 && (b.actors[atk_uid].flags2 & FL2_HAS_SWORD_WEP) != 0
            };
            let cutting_ok = if !req_cutting {
                true
            } else if has_sdmg {
                (prof.dmg_meta & SDMG_CUTTING) != 0
            } else {
                let non_cut_sec = SEC_FL_SWORD_THRUST
                    | SEC_FL_BLUNT_DMG
                    | SEC_FL_MIN10_ARMOR_ONLY
                    | SEC_FL_DEEP_OR_POUND
                    | SEC_FL_DEEP_IMPACT;
                !prof.is_stun
                    && !prof.is_knockback
                    && !prof.is_repel
                    && !prof.is_pummel
                    && !prof.is_puncture
                    && !prof.is_crush_armor
                    && !prof.is_lash
                    && (prof.sec_flags & non_cut_sec) == 0
                    && (((prof.sec_flags & (SEC_FL_BLEED_GASH | SEC_FL_GOUGE)) != 0)
                        || (b.actors[atk_uid].pri_is_pierce == 0
                            && (((b.actors[atk_uid].flags2 & FL2_HAS_SWORD_WEP) != 0)
                                || (!req_sword
                                    && (((b.actors[atk_uid].flags & FL_HAS_CLEAVER_WEP) != 0)
                                        || b.actors[atk_uid].pri_is_axe_chop != 0)))))
            };
            let offhand_ok = !req_offhand_free
                || (!b.actors[atk_uid].has_shield() && (b.actors[atk_uid].flags2 & FL2_HAS_OFFHAND_NET) == 0);
            if sword_ok && cutting_ok && offhand_ok {
                b.actors[atk_uid].passing_step_ready = 1;
            }
        }
    }

    // Disarm / Knockback / Repel / Shield Bash / Hook special resolution
    if prof.is_disarm {
        *landed_hit = true;
        if (b.actors[actual_tgt].flags & FL_IMM_DISARM) == 0 {
            b.disarm(actual_tgt, 1);
        }
        return true;
    }
    if prof.is_knockback || prof.is_repel {
        *landed_hit = true;
        if ((b.actors[actual_tgt].flags & FL_IMM_KB) == 0 || b.actors[actual_tgt].mount.is_solid())
            && !b.actors[actual_tgt].is_rooted()
            && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
            && !((b.actors[actual_tgt].effects2 & EFF2_UC_FUNERAL_SHROUDS) != 0 && b.actors[actual_tgt].uc_mummy_wraps_intact())
        {
            let at = b.actors[atk_uid].tile;
            let tt = b.actors[actual_tgt].tile;
            let tgt_air = b.actors[actual_tgt].is_airborne();
            let mut push_t: i16 = -1;
            let mut best_d = b.map.tile_dist(at, tt);
            for dir in 0..6 {
                let nb = b.map.neighbors[tt as usize][dir];
                let ok = if tgt_air {
                    super::flight::can_hover_at(b, nb)
                } else {
                    nb >= 0
                        && b.occ_actor[nb as usize] < 0
                        && b.map.static_blocked[nb as usize] == 0
                        && (b.map.levels[nb as usize] - b.map.levels[tt as usize]).abs() <= 1
                };
                if ok {
                    let nd = b.map.tile_dist(at, nb);
                    if nd > best_d {
                        best_d = nd;
                        push_t = nb;
                    }
                }
            }
            if push_t >= 0 {
                if tgt_air || !mount::held_in_saddle(b, actual_tgt) {
                    b.occ_actor[tt as usize] = -1;
                    b.occ_actor[push_t as usize] = actual_tgt as i16;
                    b.actors[actual_tgt].tile = push_t;
                }
                b.actors[actual_tgt].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                fortified_shove(b, atk_uid, actual_tgt, prof);
                b.actors[actual_tgt].tire_by_shove();
                b.refresh_dynamic_auras();
                settle_push(b, actual_tgt);
            }
        }
        if prof.is_repel {
            b.stagger(actual_tgt);
        }
        return true;
    }
    if prof.is_shield_bash {
        *landed_hit = true;
        if (b.actors[actual_tgt].flags2 & FL2_IMM_DAZE) == 0 {
            b.daze(actual_tgt, 2);
        }
        return true;
    }
    if prof.is_hook {
        *landed_hit = true;
        if ((b.actors[actual_tgt].flags & FL_IMM_KB) == 0 || b.actors[actual_tgt].mount.is_solid())
            && !b.actors[actual_tgt].is_rooted()
            && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
            && !((b.actors[actual_tgt].effects2 & EFF2_UC_FUNERAL_SHROUDS) != 0 && b.actors[actual_tgt].uc_mummy_wraps_intact())
        {
            let at = b.actors[atk_uid].tile;
            let tt = b.actors[actual_tgt].tile;
            let mut pull_t: i16 = -1;
            for dir in 0..6 {
                let nb = b.map.neighbors[tt as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                    if b.map.tile_dist(at, nb) == 1 && (b.map.levels[nb as usize] - b.map.levels[tt as usize]).abs() <= 1 {
                        pull_t = nb;
                        break;
                    }
                }
            }
            if pull_t >= 0 {
                if !mount::held_in_saddle(b, actual_tgt) {
                    b.occ_actor[tt as usize] = -1;
                    b.occ_actor[pull_t as usize] = actual_tgt as i16;
                    b.actors[actual_tgt].tile = pull_t;
                }
                b.actors[actual_tgt].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                b.stagger(actual_tgt);
                b.refresh_dynamic_auras();
                settle_push(b, actual_tgt);
            }
        }
        return true;
    }



    // Standard damage roll (1:1 synced with `expected_damage_against`; exact 20-30 for `pale_corpse_shot.nut`, 20-35 for `rf_vampire_bite`, 25-50 for `rf_zombie_orc_bite`)
    let mut base_roll = if prof.ghost_touch {
        b.rng.randint(15, 25) as f32
    } else if prof.is_vampire_bite {
        b.rng.randint(20, 35) as f32
    } else if prof.is_zombie_orc_bite {
        b.rng.randint(25, 50) as f32
    } else if prof.is_heavy_stomp {
        b.actors[atk_uid].pale_heavy_stomp_damage()
    } else if prof.is_rending_pounce {
        b.rng.randint(32, 56) as f32
    } else if let Some((lo, hi)) = mount::strike_damage(&b.actors[atk_uid], prof) {
        b.rng.randint(lo, hi) as f32
    } else if prof.is_corpse_shot {
        b.rng.randint(20, 30) as f32
    } else {
        b.rng.randint(b.actors[atk_uid].dmg_min as i32, b.actors[atk_uid].dmg_max as i32) as f32
    };
    if prof.is_great_cleave {
        base_roll += 20.0;
    }
    base_roll += f32::from(prof.charge_bonus);
    if prof.falls_from_above(&b.actors[atk_uid]) {
        base_roll += 20.0;
    }
    let had_ijug_chg = !prof.is_ranged && (b.actors[atk_uid].effects & EFF_IJUG_CHARGED) != 0;
    if had_ijug_chg {
        b.actors[atk_uid].effects &= !EFF_IJUG_CHARGED;
        base_roll += (b.actors[atk_uid].ijug_dmg.max(6)) as f32;
    }
    let (dg_mm_mc, dg_da_mc, dg_ha_mc) = if prof.drops_double_grip() {
        b.actors[atk_uid].double_grip_bonuses()
    } else {
        (1.0, 0.0, 0)
    };
    let mut mult = prof.dmg_mult
        * b.actors[atk_uid].dmg_tot_mult
        * if prof.is_ranged { b.actors[atk_uid].ranged_mult } else { b.actors[atk_uid].melee_mult / dg_mm_mc };
    // Gen 88 (#93): `perk.rf_retribution` (+25%/stack delta relative to live root_retrib_stacks baked into dmg_tot_mult)
    if (b.actors[atk_uid].perks2 & PERK2_RETRIBUTION) != 0
        && b.actors[atk_uid].retribution_stacks != b.actors[atk_uid].root_retrib_stacks
    {
        let old_m = 1.0 + 0.25 * (b.actors[atk_uid].root_retrib_stacks as f32);
        let new_m = 1.0 + 0.25 * (b.actors[atk_uid].retribution_stacks as f32);
        mult *= new_m / old_m;
    }
    mult *= b.actors[atk_uid].shellshocked_mult();
    mult *= pale_attack_mult(b, atk_uid, actual_tgt, prof) * mount_mult;
    if prof.astray && !prof.no_hitchance {
        mult *= ASTRAY_DAMAGE;
    }
    if b.actors[atk_uid].has_leader_echo() { mult *= 1.08; }
    if b.actors[atk_uid].crus_fervor_turns > 0 { mult *= 1.13; }
    let (jc_mult_e, jc_dir_e) = b.judgement_coat_ranged_bonus(atk_uid, actual_tgt, prof.is_ranged);
    mult *= jc_mult_e;
    let doom_m_e = b.doom_guidance_mult(actual_tgt, Some(atk_uid), false) * soul_received_mult(b, actual_tgt, atk_uid);
    if !prof.is_vampire_bite && !prof.is_zombie_orc_bite && !prof.is_body_attack() && !prof.is_split_man && b.actors[atk_uid].splits_unlisted() && !prof.is_slay_mount() && !prof.is_ranged && !prof.is_aoe { mult *= 1.35; }
    // Gen 88 (#74): `perk.rf_double_strike` (+20% melee single-target damage)
    if had_double_strike {
        mult *= 1.20;
    }
    // Gen 88 (#83): `perk.rf_calculated_strikes` (+20% damage vs unacted target; Wait keeps turn_started==1)
    if (b.actors[atk_uid].perks2 & PERK2_CALCULATED_STRIKES) != 0
        && b.actors[actual_tgt].turn_started == 0
        && b.actors[actual_tgt].is_turn_done == 0
    {
        mult *= 1.20;
    }
    // Gen 88 (#84): `perk.rf_death_dealer` (+10% total damage on melee AoE)
    if !prof.is_ranged && prof.is_aoe && (b.actors[atk_uid].perks2 & PERK2_DEATH_DEALER) != 0 {
        mult *= 1.10;
    }
    // Gen 88 (#86): `perk.rf_bully` (+10% melee damage per positive morale tier lead)
    if !prof.is_ranged
        && (b.actors[atk_uid].perks2 & PERK2_BULLY) != 0
        && b.actors[atk_uid].morale != MORALE_IGNORE
        && b.actors[actual_tgt].morale != MORALE_IGNORE
    {
        let m_diff = (b.actors[atk_uid].morale as i32) - (b.actors[actual_tgt].morale as i32);
        if m_diff > 0 {
            mult *= 1.0 + 0.10 * (m_diff as f32);
        }
    }
    if (b.actors[atk_uid].effects & EFF_PALE_DEAD_CMD) != 0 && b.actors[atk_uid].side != b.actors[actual_tgt].side { mult *= 1.10; }
    if (b.actors[atk_uid].effects & EFF_PALE_FIRST_STRIKE) != 0
        && b.actors[atk_uid].side != b.actors[actual_tgt].side
        && b.actors[actual_tgt].turn_started == 0
        && b.actors[actual_tgt].is_turn_done == 0
    {
        mult *= 1.25;
    }
    if (b.actors[atk_uid].effects & EFF_PALE_FLESH_FRENZY) != 0 {
        let st = (((1.0 - b.actors[atk_uid].hp_pct()) * 10.0 + 1e-4).floor() as i32).clamp(0, 6);
        mult *= 1.0 + (st as f32) * 0.05;
    }
    // Gen 88 (#18): Curse of Ages 0.80x damage applies to BOTH melee AND ranged attacks!
    if b.actors[atk_uid].curse_turns > 0 || (b.actors[atk_uid].effects & EFF_CURSED) != 0 {
        mult *= 0.80;
    }
    // Gen 88 (#17): Apply pre-locked Exploit Opening 1.20x damage before clearing mask!
    if had_exploit {
        mult *= 1.20;
    }
    if (b.actors[atk_uid].effects & EFF_PALE_BOUND_SOUL) != 0 && b.actors[actual_tgt].is_chief() {
        mult *= 0.80;
    }
    if (b.actors[atk_uid].undead_poison_turns > 0 || (b.actors[atk_uid].effects & EFF_UNDEAD_POISON) != 0) && !b.actors[atk_uid].is_undead() {
        mult *= 0.85;
    }
    if b.actors[atk_uid].kf_turns > 0 { mult *= 1.25; }
    if (b.actors[atk_uid].perks & PERK_DECISIVE) != 0 && b.actors[atk_uid].decisive_stacks >= 3 { mult *= 1.15; }
    if (b.actors[atk_uid].effects & EFF_DISTRACTED) != 0 || b.actors[atk_uid].distracted_turns > 0 { mult *= 0.65; }
    mult *= vessel_rite(b, atk_uid);
    if (b.actors[atk_uid].effects & EFF_DAZED) != 0 || b.actors[atk_uid].daze_turns > 0 { mult *= 0.75; }
    if (b.actors[atk_uid].effects & EFF_DEEP_IMPACT) != 0 { mult *= b.actors[atk_uid].deep_impact_mult(); }
    if had_cheap_trick { mult *= 0.50; }
    if (b.actors[atk_uid].effects & EFF_DENTED_ARMOR) != 0 { mult *= 0.80; }
    if !prof.is_ranged && (b.actors[atk_uid].effects & EFF_MUSHROOMS) != 0 { mult *= 1.25; }
    if (b.actors[actual_tgt].effects & EFF_BGP_SEAL_CENTER) == 0
        && (b.actors[actual_tgt].flags & (FL_BEAST | FL_SUMMON)) == 0
        && b.actors[actual_tgt].tile >= 0
    {
        let tt_seal = b.actors[actual_tgt].tile as usize;
        let ts_seal = b.actors[actual_tgt].side;
        let tgt_air_seal = b.actors[actual_tgt].is_airborne();
        for dir in 0..6 {
            let nb = b.map.neighbors[tt_seal][dir];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let ou = b.occ_actor[nb as usize] as usize;
                let oa = &b.actors[ou];
                if oa.alive() && oa.is_airborne() == tgt_air_seal && oa.side == ts_seal && !oa.is_stunned() && oa.morale != MORALE_FLEEING && (oa.effects & EFF_BGP_SEAL_CENTER) != 0 {
                    mult *= 0.80;
                    break;
                }
            }
        }
    }
    if (prof.sec_flags & SEC_FL_DEATHBLOW) != 0 && deathblow_applies(&b.actors[actual_tgt]) { mult *= 1.33; }
    if (b.actors[atk_uid].perks & PERK_COUP_DE_GRACE) != 0
        && (b.actors[actual_tgt].injury_count > 0 || b.actors[actual_tgt].is_stunned() || b.actors[actual_tgt].is_rooted())
    {
        mult *= 1.20;
    }
    let atk_dist = b.map.tile_dist(b.actors[atk_uid].tile, b.actors[actual_tgt].tile);
    if prof.is_ranged && (b.actors[atk_uid].flags & FL_IS_THROW) != 0 && (b.actors[atk_uid].perks & PERK_MAST_THROWING) != 0 {
        if atk_dist <= 2 { mult *= 1.30; } else if atk_dist == 3 { mult *= 1.20; }
    }
    if prof.is_decap {
        let miss_hp = 1.0 - b.actors[actual_tgt].hp_pct();
        mult *= 1.0 + miss_hp;
    }
    let mut eff_dir_add = b.actors[atk_uid].dir_add
        + if prof.is_ranged { b.actors[atk_uid].dir_ranged_add } else { b.actors[atk_uid].dir_melee_add };
    if prof.is_zombie_orc_bite || prof.is_body_attack() {
        eff_dir_add -= (b.actors[atk_uid].wep_dir_add_pct as f32) * 0.01 + dg_da_mc;
    }
    eff_dir_add += pale_direct_bonus(b, &b.actors[atk_uid], &b.actors[actual_tgt], prof);
    eff_dir_add += jc_dir_e;
    if (prof.sec_flags & SEC_FL_DEATHBLOW) != 0 && deathblow_applies(&b.actors[actual_tgt]) {
        eff_dir_add += 0.20;
    }
    if b.actors[atk_uid].vessel(1) {
        eff_dir_add += 0.15;
    }
    if (b.actors[atk_uid].effects & EFF_BGP_SEAL_SHADOW) != 0
        && b.actors[actual_tgt].hp >= b.actors[actual_tgt].hp_max
        && b.actors[actual_tgt].body_arm >= b.actors[actual_tgt].body_arm_max
        && b.actors[actual_tgt].head_arm >= b.actors[actual_tgt].head_arm_max
    {
        eff_dir_add += 0.20;
    }
    if prof.is_duel_blow() && (b.actors[atk_uid].perks & PERK_DUELIST) != 0 && b.actors[atk_uid].pri_is_wep != 0 {
        if !b.actors[atk_uid].is_2h() {
            eff_dir_add += if b.actors[atk_uid].has_shield() { 0.35 } else { 0.25 };
        } else if prof.ap_cost <= 4 {
            eff_dir_add += 0.15;
        }
    }
    if prof.is_ranged
        && (b.actors[atk_uid].perks & PERK_STEADY_BRACE) != 0
        && (b.actors[atk_uid].flags & FL_IS_XBOW) != 0
        && b.actors[atk_uid].tiles_moved == 0
        && (b.actors[atk_uid].effects2 & EFF2_STEADY_BRACE_BROKEN) == 0
    {
        eff_dir_add += 0.10;
    }
    // Exact Reforged `perk_bullseye` unobstructed direct damage bonus
    if prof.is_ranged && (b.actors[atk_uid].perks & PERK_BULLSEYE) != 0 && ranged_unobstructed {
        eff_dir_add += if (b.actors[atk_uid].flags & FL_IS_BOW) != 0 { 0.10 } else { 0.20 };
    }
    eff_dir_add += veterans::gap_spread(b, atk_uid, prof);
    // Exact Reforged `special.rf_direct_damage_limiter` + Gen 88 (#85) `perk.rf_between_the_ribs` (DamageRegularMult & DamageDirectMult)
    let rib_m = between_the_ribs_mult(b, atk_uid, actual_tgt, prof);
    let factor = b.actors[atk_uid].dir_factor * rib_m * webbed_prey_mult(&b.actors[actual_tgt], prof);
    let raw_dir = ((prof.dir_mult + eff_dir_add) * factor).max(0.0);
    let dir_m = if prof.dir_mult < 0.999 && raw_dir > 0.95 {
        let p_full = ((raw_dir - 0.95).min(0.95) * 100.0).round() as i32;
        if b.rng.randint(1, 100) <= p_full { 1.0 } else { 0.95 }
    } else {
        raw_dir.min(1.0)
    };
    let bear_down_ok = !prof.is_ranged
        && (b.actors[atk_uid].perks2 & PERK2_BEAR_DOWN) != 0
        && (b.actors[atk_uid].flags2 & FL2_HAS_MACE_WEP) != 0
        && target_has_bear_down_status(&b.actors[actual_tgt]);
    let tgt_imm_head = (b.actors[actual_tgt].perks2 & PERK2_IMM_HEAD) != 0;
    let mut consumed_hh = false;
    let is_head = if prof.is_knee_arrow || (prof.slot_wep_meta & SWEP_SLAY_MOUNT) != 0 {
        false
    } else if !tgt_imm_head && (prof.is_lash || (prof.sec_flags & SEC_FL_FORCE_HEAD) != 0) {
        true
    } else if !tgt_imm_head
        && (b.actors[atk_uid].effects & EFF_PALE_FIRST_STRIKE) != 0
        && b.actors[atk_uid].side != b.actors[actual_tgt].side
        && b.actors[actual_tgt].hp_pct() < 0.50
    {
        // Gen 88 (#31): `effects.pale_first_strike` guarantees 100% headshot vs <50% HP targets (!immHead)
        true
    } else if !tgt_imm_head && b.actors[atk_uid].head_hunter_ready != 0 {
        b.actors[atk_uid].head_hunter_ready = 0;
        b.actors[atk_uid].hh_last_skill_seq = b.skill_exec_seq;
        consumed_hh = true;
        true
    } else {
        let mut eff_hc = b.actors[atk_uid].head_chance as i32 + b.actors[atk_uid].fangs_bonus();
    if prof.front_id==FrontSkill::OrcFlayerRend as u8 && prof.later_hit {
        eff_hc+=i32::from(b.actors[atk_uid].front.off_delta[2]);
    }
        if prof.is_zombie_orc_bite {
            eff_hc = (eff_hc - b.actors[atk_uid].wep_head_add as i32) + 15;
        } else if prof.is_body_attack() {
            eff_hc -= b.actors[atk_uid].wep_head_add as i32 + dg_ha_mc;
        }
        if had_between_eyes {
            eff_hc += (0.5 * b.actors[atk_uid].effective_msk_float()).round() as i32;
        }
        if !prof.is_ranged && is_devastating_blow {
            eff_hc += 35;
        }
        if prof.is_vampire_bite {
            eff_hc += 35;
        }
        if leverage_applies(b, atk_uid, actual_tgt, prof) {
            eff_hc += 20;
        }
        eff_hc += talents::head_bonus(b, atk_uid, actual_tgt, prof);
        if prof.is_ranged
            && (b.actors[atk_uid].perks2 & PERK2_IRON_SIGHTS) != 0
            && ((b.actors[atk_uid].flags & FL_IS_XBOW) != 0 || (b.actors[atk_uid].flags2 & FL2_HAS_FIREARM) != 0)
        {
            eff_hc += 25;
        }
        if bear_down_ok {
            eff_hc += 15;
        }
        if !prof.is_ranged
            && (b.actors[atk_uid].perks2 & PERK2_WHIRLING_DEATH) != 0
            && b.actors[atk_uid].is_2h()
            && (b.actors[atk_uid].flags2 & FL2_HAS_FLAIL_WEP) != 0
        {
            let ar = b.actors[atk_uid].effective_reach(adj_phalanx_allies(b, atk_uid));
            let tr = b.actors[actual_tgt].effective_reach(adj_phalanx_allies(b, actual_tgt));
            eff_hc += (ar - tr).max(0) * 10;
        }
        let eff_hc = veterans::steer(b, atk_uid, actual_tgt, prof, eff_hc.clamp(0, 100));
        !tgt_imm_head && b.rng.randint(1, 100) <= eff_hc
    };
    // Gen 88 (#24): Head Hunter stacks on ANY head hit (`is_head == true`) that did not consume Head Hunter itself, deduped per skill_exec_seq!
    if is_head
        && !consumed_hh
        && !tgt_imm_head
        && (b.actors[atk_uid].perks & PERK_HEAD_HUNTER) != 0
        && b.actors[atk_uid].hh_last_skill_seq != b.skill_exec_seq
    {
        b.actors[atk_uid].head_hunter_ready = 1;
        b.actors[atk_uid].hh_last_skill_seq = b.skill_exec_seq;
    }
    let mut raw_reg = if prof.is_crush_armor {
        0.0
    } else {
        base_roll * mult * rib_m * if prof.ghost_touch { 1.0 } else { b.actors[atk_uid].dmg_reg_mult }
    };
    if !prof.is_ranged {
        b.actors[atk_uid].pale.phase_turns = 0;
    }
    if is_head && b.actors[actual_tgt].soul.headless {
        // `PaleHeadlessMiss`: no damage, fatigue or follow-up effect; the skill counts as a miss.
        b.actors[actual_tgt].fat = target_fat_before;
        return true;
    }
    let adjacent_enemy = b.actors[atk_uid].side != b.actors[actual_tgt].side
        && b.map.tile_dist(b.actors[atk_uid].tile, b.actors[actual_tgt].tile) == 1;
    let elemental=b.actors[atk_uid].elem.enabled() || b.actors[actual_tgt].elem.enabled();
    let warded=elemental && b.actors[actual_tgt].pale.ward>0 && prof.is_physical_for_ghost_ward()
        && !prof.later_hit && prof.channel.full().is_none() && (raw_reg>0.0 || prof.is_crush_armor);
    if (!elemental || prof.channel.full().is_none()) && block_ghost_hit(b, atk_uid, actual_tgt, prof, raw_reg > 0.0 || prof.is_crush_armor) {
        if adjacent_enemy && b.actors[actual_tgt].pale.traits & GHOST_VOID_DUALITY != 0 {
            try_apply_grave_chill(b, atk_uid);
        }
        if !warded {return true;}
    }
    *landed_hit = true;
    let wrath = b.actors[atk_uid].wrath_armor_mult();
    if (b.actors[atk_uid].holy_wrath_known || (b.actors[atk_uid].tac_abil_mask & TAC_CRUS_HOLY_SMITE) != 0)
        && b.actors[atk_uid].alive()
        && !prof.is_corpse_shot
    {
        b.actors[atk_uid].holy_wrath = (b.actors[atk_uid].holy_wrath + 1).min(b.actors[atk_uid].holy_wrath_max);
    }
    // Gen 88 (#91 & #96): `onBeforeTargetHit` snapshots BEFORE current hit's damage, bleed, or injuries!
    let is_cut_atk = is_cutting_attack(&b.actors[atk_uid], prof);
    let deep_cuts_primed = (b.actors[atk_uid].perks2 & PERK2_DEEP_CUTS) != 0
        && b.actors[atk_uid].deep_cuts_target_uid == actual_tgt as i16
        && is_cut_atk
        && (b.active_uid < 0 || b.active_uid == atk_uid as i16);
    let deep_cuts_inj_before = b.actors[actual_tgt].injury_count;
    let mauler_primed_inj = (b.actors[atk_uid].perks2 & PERK2_MAULER) != 0
        && (b.actors[actual_tgt].effects & EFF_GHOST_RACIAL) == 0
        && (b.actors[actual_tgt].perks2 & PERK2_IMM_INJURY) == 0
        && b.rng.randint(1, 100) <= 33
        && b.actors[actual_tgt].bleed_stacks >= 3;

    let mut raw_arm = base_roll * mult * prof.arm_mult * wrath * talents::armor_mult(&b.actors[atk_uid], prof)
            * b.actors[atk_uid].front_armor_mult(&b.actors[actual_tgt],prof);
    veterans::blunt_blow(b, atk_uid, actual_tgt, &mut raw_reg, &mut raw_arm);
    let stomp_splash_reg = raw_reg;
    let stomp_splash_arm = raw_arm;
    let prepared=elements::prepare_physical(&b.actors[atk_uid],&b.actors[actual_tgt],prof,raw_reg,raw_arm);
    let suppressed=elemental && (warded || b.actors[actual_tgt].elem.guarded);
    (raw_reg,raw_arm)=if suppressed {(0.0,0.0)} else {(prepared.reg,prepared.arm)};
    // Local `bgp_graft_bone_effect`: Bone Armor pool absorbs regular damage and proportionally scales armor damage
    if b.actors[actual_tgt].bone_arm_pool > 0 && raw_reg > 0.0 {
        let pool = b.actors[actual_tgt].bone_arm_pool as f32;
        let absorb = pool.min(raw_reg);
        let frac_rem = ((raw_reg - absorb) / raw_reg).max(0.0);
        raw_reg -= absorb;
        raw_arm *= frac_rem;
        b.actors[actual_tgt].bone_arm_pool = (b.actors[actual_tgt].bone_arm_pool - absorb.round() as i16).max(0);
    }
    let mut live_loss=None;
    let (mut hp_dmg, mut arm_dmg) = {
        let mut atk_tmp = b.actors[atk_uid];
        if had_between_eyes {
            atk_tmp.effects |= EFF_BETWEEN_THE_EYES;
        }
        let t = &b.actors[actual_tgt];
        let hit = receive_hit(t, &atk_tmp, prof, is_head, raw_reg, raw_arm, dir_m, doom_m_e);
        let (hp, wear) = resolve_hit(t, &atk_tmp, prof, is_head, &hit);
        let precise=if elemental && prepared.rule_is_physical() && !suppressed {
            calc_expected_damage_part_f32(t,&atk_tmp,prof,is_head,raw_reg,raw_arm,dir_m,true,doom_m_e)
        } else {(hp as f32,wear as f32)};
        let (rider,gear)=if is_head || suppressed || !prepared.rule_is_physical() { (hp, wear) }
            else { mount::absorb(b, atk_uid, actual_tgt, prof, &hit, hp, wear, false, 1.0) };
        if elemental {
            let seq=b.skill_exec_seq;
            let mut rng=b.rng;
            let packet=elements::strike_packet(b,atk_uid,actual_tgt,prof,prepared,seq,Some(&mut rng));
            let ctx=Impact::strike(atk_uid,actual_tgt,is_head,prof);
            let phys=if suppressed {(0.0,0.0)} else {
                ((precise.0-(hp-rider) as f32).max(0.0),(precise.1-(wear-gear) as f32).max(0.0))
            };
            let loss=elements::resolve(b,ctx,&packet,phys,Some(&mut rng));
            b.rng=rng;
            elements::spend_channels(b,atk_uid,actual_tgt,&packet,seq);
            elements::pay_mount(b,actual_tgt,&loss,1.0);
            live_loss=Some((ctx,loss,seq));
            (i32::from(elements::hp_loss(loss.hp,b.actors[actual_tgt].elem.minimum)),loss.wear.ceil() as i32)
        } else {(rider,gear)}
    };
    spend_soul_protection(b, actual_tgt, atk_uid);
    // Exact `pale_ud_perk.nut` (`perk.pale_ud_soften_blows`): consume first qualifying hit's -25% reduction until defender's next turn start.
    if ((b.actors[actual_tgt].perks & PERK_SOFTEN_BLOWS) != 0 || (b.actors[actual_tgt].effects & EFF_SOFTEN_QUIRK) != 0)
        && b.actors[actual_tgt].soften_blows_used == 0
        && !b.actors[actual_tgt].is_stunned()
        && b.actors[actual_tgt].morale != MORALE_FLEEING
        && atk_uid != actual_tgt
    {
        b.actors[actual_tgt].soften_blows_used = 1;
    }
    if (b.actors[actual_tgt].effects2 & EFF2_ETERNAL_PLATE) != 0
        && (b.actors[actual_tgt].effects2 & EFF2_ETERNAL_PLATE_USED) == 0
        && atk_uid != actual_tgt
    {
        b.actors[actual_tgt].effects2 |= EFF2_ETERNAL_PLATE_USED;
    }
    let mut arm_dmg_secondary = 0i32;
    if prof.is_split_man && !b.actors[actual_tgt].soul.headless {
        let (t, a) = (&b.actors[actual_tgt], &b.actors[atk_uid]);
        let hit = receive_hit(t, a, prof, !is_head, raw_reg * 0.50, raw_arm * 0.50, dir_m, doom_m_e);
        let (hp2, arm2) = resolve_hit(t, a, prof, false, &hit);
        let (hp2, arm2) = if is_head { mount::absorb(b, atk_uid, actual_tgt, prof, &hit, hp2, arm2, false, 1.0) } else { (hp2, arm2) };
        hp_dmg += hp2;
        arm_dmg_secondary = arm2;
    }
    let total_arm_dmg = arm_dmg + arm_dmg_secondary;
    if adjacent_enemy && b.actors[actual_tgt].pale.traits & GHOST_VOID_DUALITY != 0 {
        try_apply_grave_chill(b, atk_uid);
    }
    if b.actors[actual_tgt].pale.traits & GHOST_ETHEREAL_VEIL != 0 && hp_dmg + total_arm_dmg > 0 {
        b.actors[actual_tgt].pale.ether_hit = true;
        b.actors[actual_tgt].pale.ether_stacks = 0;
        if adjacent_enemy && hp_dmg > 0 && b.actors[atk_uid].uses_fatigue() {
            let turns = if b.actors[atk_uid].is_turn_done == 0 { 2 } else { 1 };
            b.actors[atk_uid].pale.numb_turns = b.actors[atk_uid].pale.numb_turns.max(turns);
        }
    }

    let was_bleeding = b.actors[actual_tgt].bleed_stacks > 0;
    let mummy_cov_pri = b.actors[actual_tgt].is_uc_mummy_part_covered(is_head);
    let mummy_cov_sec = b.actors[actual_tgt].is_uc_mummy_part_covered(!is_head);
    if is_head {
        if mummy_cov_pri {
            b.actors[actual_tgt].uc_mummy_shell[1] = (b.actors[actual_tgt].uc_mummy_shell[1] - arm_dmg as i16).max(0);
        } else {
            b.actors[actual_tgt].head_arm = (b.actors[actual_tgt].head_arm - arm_dmg as i16).max(0);
        }
        if arm_dmg_secondary > 0 {
            if mummy_cov_sec {
                b.actors[actual_tgt].uc_mummy_shell[0] = (b.actors[actual_tgt].uc_mummy_shell[0] - arm_dmg_secondary as i16).max(0);
            } else {
                b.actors[actual_tgt].body_arm = (b.actors[actual_tgt].body_arm - arm_dmg_secondary as i16).max(0);
            }
        }
    } else {
        if mummy_cov_pri {
            b.actors[actual_tgt].uc_mummy_shell[0] = (b.actors[actual_tgt].uc_mummy_shell[0] - arm_dmg as i16).max(0);
        } else {
            b.actors[actual_tgt].body_arm = (b.actors[actual_tgt].body_arm - arm_dmg as i16).max(0);
        }
        if arm_dmg_secondary > 0 {
            if mummy_cov_sec {
                b.actors[actual_tgt].uc_mummy_shell[1] = (b.actors[actual_tgt].uc_mummy_shell[1] - arm_dmg_secondary as i16).max(0);
            } else {
                b.actors[actual_tgt].head_arm = (b.actors[actual_tgt].head_arm - arm_dmg_secondary as i16).max(0);
            }
        }
    }
    // Gen 88 (#18): Curse of Ages extra armor decay (`min(part_arm, 10 + floor(W/4))`) on hit body part!
    let mut curse_arm_extra = 0i32;
    if b.actors[actual_tgt].curse_turns > 0 || (b.actors[actual_tgt].effects & EFF_CURSED) != 0 {
        let decay = (b.actors[actual_tgt].curse_decay as i16).max(10);
        if is_head {
            let d_a = b.actors[actual_tgt].head_arm.min(decay).max(0);
            b.actors[actual_tgt].head_arm -= d_a;
            curse_arm_extra = d_a as i32;
        } else {
            let d_a = b.actors[actual_tgt].body_arm.min(decay).max(0);
            b.actors[actual_tgt].body_arm -= d_a;
            curse_arm_extra = d_a as i32;
        }
    }
    let primary_arm_dmg = arm_dmg;
    arm_dmg = total_arm_dmg + curse_arm_extra;
    let pre_hp = b.actors[actual_tgt].hp as i32;
    b.actors[actual_tgt].apply_hp_damage_uc_aware(hp_dmg as i16);
    super::frontier::wounded(b,Some(atk_uid),actual_tgt,hp_dmg);
    super::uc_cloud::on_hit(b, actual_tgt, hp_dmg + total_arm_dmg);
    super::beasts::share_pool(b, actual_tgt);
    if !prof.is_ranged {
        apply_uc_decrepitude_if_triggered(b, actual_tgt, atk_uid);
    }
    if b.actors[atk_uid].side == 0 {
        b.p_dmg += hp_dmg + arm_dmg;
    } else {
        b.e_dmg += hp_dmg + arm_dmg;
    }
    // Gen 88 (#93): `perk.rf_retribution` stacks +1 on hostile non-self damage deduped by `(skill_exec_seq, atk_uid)`.
    if (b.actors[actual_tgt].perks2 & PERK2_RETRIBUTION) != 0
        && atk_uid != actual_tgt
        && b.actors[atk_uid].side != b.actors[actual_tgt].side
    {
        let ret_bit = 1u64 << (atk_uid.min(63));
        if b.actors[actual_tgt].retrib_last_seq != b.skill_exec_seq {
            b.actors[actual_tgt].retrib_last_seq = b.skill_exec_seq;
            b.actors[actual_tgt].retrib_atk_mask = 0;
        }
        if (b.actors[actual_tgt].retrib_atk_mask & ret_bit) == 0 {
            b.actors[actual_tgt].retrib_atk_mask |= ret_bit;
            b.actors[actual_tgt].retribution_stacks = b.actors[actual_tgt].retribution_stacks.saturating_add(1).min(60);
        }
    }
    // Hexe `effects.hex_master` life-link reflection: mirrors HP damage dealt to Hexe onto linked brother!
    if hp_dmg > 0
        && (b.actors[actual_tgt].effects & EFF_HEX_MASTER) != 0
        && b.actors[actual_tgt].hex_link_uid >= 0
    {
        let slave_uid = b.actors[actual_tgt].hex_link_uid as usize;
        if slave_uid < b.n_actors && slave_uid != actual_tgt && b.actors[slave_uid].alive() {
            b.actors[slave_uid].apply_hp_damage_uc_aware(hp_dmg as i16);
            if b.actors[slave_uid].side == 0 {
                b.e_dmg += hp_dmg;
            } else {
                b.p_dmg += hp_dmg;
            }
            if b.actors[slave_uid].hp <= 0 {
                let _ = trigger_nine_lives_if_eligible(b, slave_uid)
                    || try_uc_rise_from_bones(b, slave_uid)
                    || try_uc_deferred_death(b, slave_uid);
            }
            if b.actors[slave_uid].hp <= 0 {
                let _ = try_command_link_share_death(b, slave_uid, hp_dmg);
            }
            if b.actors[slave_uid].hp <= 0 {
                on_actor_killed(b, Some(actual_tgt), slave_uid, false);
            }
        }
    }

    try_ghost_reform(&mut b.actors[actual_tgt]);
    // Local `pale_ud_unlife` (1/battle cheat death -> 30% max HP, min 1) checked BEFORE Nine Lives
    if b.actors[actual_tgt].hp <= 0 && (b.actors[actual_tgt].perks & PERK_PALE_UNLIFE) != 0 && b.actors[actual_tgt].unlife_used == 0 {
        b.actors[actual_tgt].unlife_used = 1;
        if b.actors[actual_tgt].is_uc_deathless() {
            b.actors[actual_tgt].set_uc_pool_pct(0.30);
        } else {
            b.actors[actual_tgt].hp = ((b.actors[actual_tgt].hp_max as f32) * 0.30).floor().max(1.0) as i16;
        }
        b.actors[actual_tgt].bleed_stacks = 0;
        b.actors[actual_tgt].poison_turns = 0;
        b.actors[actual_tgt].undead_poison_turns = 0;
        b.actors[actual_tgt].corpse_poison_turns = 0;
        b.actors[actual_tgt].spider_poison_turns = 0;
        b.actors[actual_tgt].spider_poison_stacks = 0;
        b.actors[actual_tgt].spider_poison_unticked = 0;
        b.actors[actual_tgt].effects &= !(EFF_POISONED | EFF_UNDEAD_POISON);
        b.actors[actual_tgt].effects2 &= !(EFF2_PALE_CORPSE_POISON | EFF2_SPIDER_POISON);
    }
    // Nine Lives trigger (#25 / #126: 11-15 HP or 50% UC pool + clear bleed/poison + EFF2_NINE_LIVES_BUFF)
    trigger_nine_lives_if_eligible(b, actual_tgt);
    if b.actors[actual_tgt].hp <= 0 {
        let _ = try_uc_rise_from_bones(b, actual_tgt) || try_uc_deferred_death(b, actual_tgt);
    }
    // Gen 88 (#98): Command Link (`Count >= 7`) `tryShareDeath` AFTER cheat-deaths and BEFORE `onLethal` / `on_actor_killed`!
    let saved_by_cmd_share = if b.actors[actual_tgt].hp <= 0 {
        try_command_link_share_death(b, actual_tgt, hp_dmg)
    } else {
        false
    };

    // Gen 88 (#17): Clear ALL tracked Exploit Opening targets after attack resolves
    if !prof.is_ranged && !prof.is_aoe {
        b.actors[atk_uid].exploit_mask = 0;
    }
    if let Some((ctx,mut x,seq))=live_loss {
        if hp_dmg>=pre_hp {x.stack=0;}
        elements::after(b,ctx,&x,seq);
        if !b.actors[actual_tgt].alive() {return true;}
    }
    // Gen 88 (#36) & Flight §2.8: `actives.rf_flaming_arrows` deals immediate arrow burn to airborne targets,
    // ignites the tile underneath for 2 rounds, and restricts 6-neighbor morale splash to same-layer foes!
    if (prof.sec_flags & SEC_FL_FLAMING_ARROWS) != 0 {
        if b.actors[actual_tgt].alive() && b.actors[actual_tgt].is_airborne() && (b.actors[actual_tgt].effects2 & EFF2_IMM_FIRE) == 0 {
            let fire_dmg = b.rng.randint(15, 30);
            mount::burn(b, atk_uid, actual_tgt, fire_dmg, 0.10);
        }
        let ft = b.actors[actual_tgt].tile;
        let tgt_air_fa = b.actors[actual_tgt].is_airborne();
        if ft >= 0 && (ft as usize) < b.map.n_tiles {
            b.fire_tile_turns[ft as usize] = 2;
            let atk_side_fa = b.actors[atk_uid].side;
            if b.actors[actual_tgt].alive() && b.actors[actual_tgt].hp > 0 && b.actors[actual_tgt].side != atk_side_fa {
                let diff = (-40.0 * (1.0 - b.actors[actual_tgt].hp_pct())).floor() as i32;
                check_morale_dir(b, actual_tgt, -1, diff);
            }
            for d_fa in 0..6 {
                let nb_fa = b.map.neighbors[ft as usize][d_fa];
                if nb_fa >= 0 && b.occ_actor[nb_fa as usize] >= 0 {
                    let eu_fa = b.occ_actor[nb_fa as usize] as usize;
                    if b.actors[eu_fa].alive()
                        && b.actors[eu_fa].is_airborne() == tgt_air_fa
                        && b.actors[eu_fa].side != atk_side_fa
                    {
                        let diff = (-40.0 * (1.0 - b.actors[eu_fa].hp_pct())).floor() as i32;
                        check_morale_dir(b, eu_fa, -1, diff);
                    }
                }
            }
        }
    }

    if b.actors[actual_tgt].hp > 0 && !prof.is_ranged && b.actors[atk_uid].side != b.actors[actual_tgt].side {
        let a = &b.actors[atk_uid];
        let t = &b.actors[actual_tgt];
        let edge = if a.pale.traits & GHOST_GHASTLY_EDGE != 0 && a.pri_is_wep != 0 && !prof.nether_step {
            (b.actor_effective_bravery(atk_uid) * 0.08).floor() as i16
        } else { 0 };
        let cold = if a.pale.traits & GHOST_COLD_PIERCE != 0
            && (low_morale(t) || (t.turn_started == 0 && t.is_turn_done == 0)) { 12 } else { 0 };
        if edge + cold > 0 {
            apply_direct_hp_damage(b, atk_uid, actual_tgt, edge + cold);
            if !b.actors[actual_tgt].alive() {
                return true;
            }
        }
    }
    let is_cleaver_melee = !prof.is_ranged && (b.actors[atk_uid].flags & FL_HAS_CLEAVER_WEP) != 0;
    after_soul_hit(b, atk_uid, actual_tgt, prof, is_head, hp_dmg);
    mount::after_hit(b, atk_uid, actual_tgt, prof, is_head, first_blows);
    mount::settle(b, actual_tgt);
    super::flight::check_wing_injury(b, actual_tgt);
    if b.actors[actual_tgt].hp <= 0 {
        let is_fatality = prof.is_decap
            || ((b.actors[actual_tgt].flags & FL_SKELETON) == 0
                && (b.actors[actual_tgt].effects & EFF_GHOST_RACIAL) == 0
                && (hp_dmg >= pre_hp + 10 || (is_head && hp_dmg >= 20) || b.rng.randint(1, 100) <= 35));
        on_actor_killed_ext(b, Some(atk_uid), actual_tgt, prof.is_decap, is_cleaver_melee, is_fatality);
        apply_uc_necrosavant_on_hit(b, atk_uid, actual_tgt, hp_dmg, was_bleeding, is_cleaver_melee);
        vessel_lifesteal(b, atk_uid, hp_dmg);
        // Gen 88 (#41): If `rf_pummel` directly killed target leaving its tile empty, attacker steps in!
        if prof.is_pummel
            && b.actors[atk_uid].alive()
            && !b.actors[atk_uid].is_rooted()
            && tgt_tile_orig >= 0
            && (tgt_tile_orig as usize) < b.map.n_tiles
            && b.occ_actor[tgt_tile_orig as usize] < 0
        {
            let at = b.actors[atk_uid].tile;
            if at >= 0 && (b.map.levels[tgt_tile_orig as usize] - b.map.levels[at as usize]).abs() <= 1 {
                b.occ_actor[at as usize] = -1;
                b.occ_actor[tgt_tile_orig as usize] = atk_uid as i16;
                b.actors[atk_uid].tile = tgt_tile_orig;
                b.actors[atk_uid].deep_cuts_target_uid = -1;
                validate_cover_ally_links(b, atk_uid);
                b.refresh_dynamic_auras();
            }
        }
        // Gen 88 (#34): Devastating Blow shockwave still shocks behind-tiles even if primary target died!
        if is_devastating_blow && !prof.is_aoe && b.actors[atk_uid].alive() {
            apply_devastating_shockwave(b, atk_uid, tgt_tile_orig);
        }
        if prof.is_heavy_stomp {
            apply_pale_heavy_stomp_splash(b, atk_uid, actual_tgt, tgt_tile_orig, prof, stomp_splash_reg, stomp_splash_arm, dir_m, None);
        }
        return true;
    }
    if hp_dmg > 0 && !saved_by_cmd_share {
        check_command_link_pain_trigger(b, actual_tgt, false);
    }
    if prof.is_corpse_shot && b.actors[actual_tgt].alive() {
        b.actors[actual_tgt].doom_mark_turns = 2;
        b.refresh_dynamic_auras();
    }
    apply_uc_necrosavant_on_hit(b, atk_uid, actual_tgt, hp_dmg, was_bleeding, is_cleaver_melee);
    vessel_lifesteal(b, atk_uid, hp_dmg);

    // Pale Soul Strike bonus effects (#29: unique global Prey clearing old prey first, +5 Fat, Daze 2T, Will*0.20 direct HP dmg)
    if prof.is_soul_strike {
        b.actors[actual_tgt].add_fatigue(5);
        if (b.actors[actual_tgt].flags2 & FL2_IMM_DAZE) == 0 {
            b.daze(actual_tgt, 2);
        }
        for i_pr in 0..b.n_actors {
            b.actors[i_pr].effects &= !EFF_PALE_PREY;
            b.actors[i_pr].prey_turns = 0;
        }
        let prey_t = if (b.actors[atk_uid].perks & PERK_NECRO_GRANDMASTER) != 0 { 3 } else { 2 };
        b.actors[actual_tgt].prey_turns = prey_t;
        b.actors[actual_tgt].effects |= EFF_PALE_PREY;
        let bonus_hp = if elemental {0} else { ((b.actors[atk_uid].effective_necro_will() as f32) * 0.20).floor() as i16 };
        if bonus_hp > 0 {
            b.actors[actual_tgt].apply_hp_damage_uc_aware(bonus_hp);
            talents::on_wounded(b, actual_tgt, bonus_hp.into());
            if b.actors[atk_uid].side == 0 { b.p_dmg += bonus_hp as i32; } else { b.e_dmg += bonus_hp as i32; }
            if b.actors[actual_tgt].hp <= 0 && (b.actors[actual_tgt].perks & PERK_PALE_UNLIFE) != 0 && b.actors[actual_tgt].unlife_used == 0 {
                b.actors[actual_tgt].unlife_used = 1;
                if b.actors[actual_tgt].is_uc_deathless() {
                    b.actors[actual_tgt].set_uc_pool_pct(0.30);
                } else {
                    b.actors[actual_tgt].hp = ((b.actors[actual_tgt].hp_max as f32) * 0.30).floor().max(1.0) as i16;
                }
            } else if trigger_nine_lives_if_eligible(b, actual_tgt) {
            } else if try_uc_rise_from_bones(b, actual_tgt) {
            } else if try_uc_deferred_death(b, actual_tgt) {
            }
            let ss_saved_share = if b.actors[actual_tgt].hp <= 0 {
                try_command_link_share_death(b, actual_tgt, i32::from(bonus_hp))
            } else {
                false
            };
            if b.actors[actual_tgt].hp <= 0 {
                on_actor_killed_ext(b, Some(atk_uid), actual_tgt, prof.is_decap, is_cleaver_melee, prof.is_decap);
                return true;
            }
            if !ss_saved_share {
                check_command_link_pain_trigger(b, actual_tgt, false);
            }
        }
    }

    // Reforged `actives.rf_pummel`: normal hit + Stagger + push + attacker follows into vacated tile
    if prof.is_pummel {
        b.stagger(actual_tgt);
        if (b.actors[actual_tgt].flags & FL_IMM_KB) == 0
            && !b.actors[actual_tgt].is_rooted()
            && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
            && !((b.actors[actual_tgt].effects2 & EFF2_UC_FUNERAL_SHROUDS) != 0 && b.actors[actual_tgt].uc_mummy_wraps_intact())
        {
            let at = b.actors[atk_uid].tile;
            let tt = b.actors[actual_tgt].tile;
            let tgt_air = b.actors[actual_tgt].is_airborne();
            let mut push_t: i16 = -1;
            let mut best_d = b.map.tile_dist(at, tt);
            for dir in 0..6 {
                let nb = b.map.neighbors[tt as usize][dir];
                let ok = if tgt_air {
                    super::flight::can_hover_at(b, nb)
                } else {
                    nb >= 0
                        && b.occ_actor[nb as usize] < 0
                        && b.map.static_blocked[nb as usize] == 0
                        && (b.map.levels[nb as usize] - b.map.levels[tt as usize]).abs() <= 1
                };
                if ok {
                    let nd = b.map.tile_dist(at, nb);
                    if nd > best_d {
                        best_d = nd;
                        push_t = nb;
                    }
                }
            }
            if push_t >= 0 {
                if tgt_air || !mount::held_in_saddle(b, actual_tgt) {
                    b.occ_actor[tt as usize] = -1;
                    b.occ_actor[push_t as usize] = actual_tgt as i16;
                    b.actors[actual_tgt].tile = push_t;
                }
                b.actors[actual_tgt].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                b.actors[actual_tgt].tire_by_shove();
                if b.occ_actor[tt as usize] < 0 && !b.actors[atk_uid].is_rooted() && (b.map.levels[tt as usize] - b.map.levels[at as usize]).abs() <= 1 {
                    b.occ_actor[at as usize] = -1;
                    b.occ_actor[tt as usize] = atk_uid as i16;
                    b.actors[atk_uid].tile = tt;
                    b.actors[atk_uid].deep_cuts_target_uid = -1;
                }
                b.refresh_dynamic_auras();
                settle_push(b, actual_tgt);
            }
        }
    }

    // Post-hit status effects: Iron Juggernaut stagger / Stun / Concussive / Hammer Rattle / Flail From All Sides / Pale Plague / Bleed / Poison / Injuries / Morale
    if had_ijug_chg && (b.actors[actual_tgt].flags & FL_IMM_STUN) == 0 && b.rng.next_f32() < 0.50 {
        b.stagger(actual_tgt);
    }
    // Gen 88 (#34): Single-target Devastating Blow shockwave (behind-3 + center, removes stances on KB, 50% Stun else Stagger)
    if is_devastating_blow && !prof.is_aoe && b.actors[atk_uid].alive() {
        apply_devastating_shockwave(b, atk_uid, tgt_tile_orig);
    }
    // Gen 88 (#35): `actives.rf_deep_impact` dynamic 5-stat multiplier decay `max(0.50, cur - hp_dmg / rem_hp)` until turn end!
    if (prof.sec_flags & SEC_FL_DEEP_IMPACT) != 0 && hp_dmg > 0 && b.actors[actual_tgt].alive() {
        let rem_hp = b.actors[actual_tgt].hp.max(1) as f32;
        let cur_m = b.actors[actual_tgt].deep_impact_mult();
        let new_m = (cur_m - (hp_dmg as f32) / rem_hp).max(0.50);
        b.actors[actual_tgt].effects |= EFF_DEEP_IMPACT;
        b.actors[actual_tgt].deep_impact_pct = (new_m * 100.0).round().clamp(50.0, 100.0) as u8;
    }
    if (prof.sec_flags & SEC_FL_DEEP_OR_POUND) != 0 && hp_dmg > 0 {
        if !prof.is_ranged && (b.actors[atk_uid].flags2 & FL2_HAS_FLAIL_WEP) != 0 {
            if is_head
                && (b.actors[actual_tgt].flags & FL_IMM_STUN) == 0
                && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
            {
                b.stun_part(actual_tgt, 1, true);
            }
        }
    }
    if prof.is_stun && (b.actors[actual_tgt].flags & FL_IMM_STUN) == 0 && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0 {
        let st_t = if prof.is_heavy_stomp { 1 } else if b.actors[atk_uid].is_2h() { 2 } else { 1 };
        b.stun_part(actual_tgt, st_t, is_head && !prof.is_heavy_stomp);
    }
    if prof.is_heavy_stomp {
        apply_pale_heavy_stomp_splash(b, atk_uid, actual_tgt, tgt_tile_orig, prof, stomp_splash_reg, stomp_splash_arm, dir_m, None);
    }
    // Gen 88 Round 6.2: `perk.bgp_gods_gaze` pending stun charge (consumed unconditionally on any attack hit against alive target)
    if b.actors[actual_tgt].hp > 0 && b.actors[atk_uid].gods_gaze_stun_charges > 0 {
        b.actors[atk_uid].gods_gaze_stun_charges -= 1;
        if (b.actors[actual_tgt].flags & FL_IMM_STUN) == 0
            && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
        {
            b.stun_part(actual_tgt, 1, is_head);
        }
    }
    // Gen 88 (#48): `perk.rf_rattle` on Blunt + Hammer melee hit (or any-weapon Blunt on Unhold `PERK2_RATTLE_ANY_WEP`),
    // deduped per (skill_exec_seq, actual_tgt); clears at target turn END!
    if !prof.is_ranged
        && (b.actors[atk_uid].perks2 & PERK2_RATTLE) != 0
        && b.actors[actual_tgt].alive()
    {
        let any_wep = (b.actors[atk_uid].perks2 & PERK2_RATTLE_ANY_WEP) != 0;
        let has_sdmg = (prof.dmg_meta & SDMG_KNOWN) != 0;
        let wep_ok = if any_wep {
            true
        } else if has_sdmg {
            (prof.dmg_meta & SDMG_IS_WEAPON) != 0 && (prof.dmg_meta & SDMG_WEP_HAMMER) != 0
        } else {
            b.actors[atk_uid].pri_is_wep != 0 && (b.actors[atk_uid].flags2 & FL2_HAS_HAMMER_WEP) != 0
        };
        let blunt_ok = if has_sdmg {
            (prof.dmg_meta & SDMG_BLUNT) != 0
        } else if any_wep {
            !prof.is_puncture && (prof.sec_flags & SEC_FL_SWORD_THRUST) == 0
        } else {
            !prof.is_puncture
                && (prof.sec_flags & (SEC_FL_SWORD_THRUST | SEC_FL_BLEED_GASH | SEC_FL_GOUGE)) == 0
                && (b.actors[atk_uid].pri_is_pierce == 0
                    || (prof.sec_flags & (SEC_FL_BLUNT_DMG | SEC_FL_MIN10_ARMOR_ONLY | SEC_FL_DEEP_IMPACT)) != 0)
        };
        if wep_ok && blunt_ok {
            let r_bit = 1u64 << (actual_tgt.min(63));
            if b.actors[atk_uid].rattle_last_seq != b.skill_exec_seq {
                b.actors[atk_uid].rattle_last_seq = b.skill_exec_seq;
                b.actors[atk_uid].rattle_hit_mask_seq = 0;
            }
            if (b.actors[atk_uid].rattle_hit_mask_seq & r_bit) == 0 {
                b.actors[atk_uid].rattle_hit_mask_seq |= r_bit;
                b.actors[actual_tgt].rattled_turns = b.actors[actual_tgt].rattled_turns.max(1);
                b.actors[actual_tgt].effects |= EFF_RATTLED;
            }
        }
    }
    // Gen 88 (#50): `perk.rf_from_all_sides` uncapped stacks, deduped per (skill_exec_seq, actual_tgt)!
    if !prof.is_ranged
        && (b.actors[atk_uid].perks2 & PERK2_FROM_ALL_SIDES) != 0
        && (b.actors[atk_uid].flags2 & FL2_HAS_FLAIL_WEP) != 0
        && b.actors[actual_tgt].alive()
    {
        let f_bit = 1u64 << (actual_tgt.min(63));
        if b.actors[atk_uid].fas_last_seq != b.skill_exec_seq {
            b.actors[atk_uid].fas_last_seq = b.skill_exec_seq;
            b.actors[atk_uid].fas_hit_mask_seq = 0;
        }
        if (b.actors[atk_uid].fas_hit_mask_seq & f_bit) == 0 {
            b.actors[atk_uid].fas_hit_mask_seq |= f_bit;
            let add_s = if is_head { 2u8 } else { 1u8 };
            b.actors[actual_tgt].from_all_sides_stacks = b.actors[actual_tgt].from_all_sides_stacks.saturating_add(add_s);
        }
    }
    if !prof.is_ranged && is_head && (b.actors[atk_uid].flags2 & FL2_HAS_MACE_WEP) != 0 && (b.actors[atk_uid].perks & PERK_CONCUSSIVE_STRIKES) != 0 {
        if b.actors[atk_uid].is_2h() || b.actors[actual_tgt].daze_turns > 0 {
            if (b.actors[actual_tgt].flags & FL_IMM_STUN) == 0 && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0 {
                b.stun_part(actual_tgt, 1, true);
            }
        } else if (b.actors[actual_tgt].flags2 & FL2_IMM_DAZE) == 0 {
            b.daze(actual_tgt, 2);
        }
    }
    if !prof.is_ranged
        && hp_dmg >= 6
        && (b.actors[atk_uid].flags2 & FL2_HAS_MACE_WEP) != 0
        && !b.actors[atk_uid].is_2h()
        && !b.actors[atk_uid].has_shield()
        && (b.actors[actual_tgt].flags2 & FL2_IMM_DAZE) == 0
    {
        b.daze(actual_tgt, 1);
    }
    // Gen 88 (#44): `perk.pale_ud_plague` checks `!PERK2_IMM_POISON` and NEVER refreshes if already poisoned!
    if (b.actors[atk_uid].perks & PERK_PALE_PLAGUE) != 0
        && b.actors[atk_uid].side != b.actors[actual_tgt].side
        && !b.actors[actual_tgt].is_undead()
        && (b.actors[actual_tgt].perks2 & PERK2_IMM_POISON) == 0
        && b.actors[actual_tgt].undead_poison_turns == 0
        && (b.actors[actual_tgt].effects & EFF_UNDEAD_POISON) == 0
    {
        b.actors[actual_tgt].undead_poison_turns = 2;
        b.actors[actual_tgt].effects |= EFF_UNDEAD_POISON;
    }
    // Gen 88 (#21): `actives.rf_arrow_to_the_knee` applies ONLY knee_arrow (+2 AP/tile for max(1, 2 + neg_status_dur) turns, NO Stagger!),
    // excludes true undead (`!uses_fatigue`) and `PERK2_IMM_LEG` while allowing ghouls/living.
    if prof.is_knee_arrow
        && b.actors[actual_tgt].uses_fatigue()
        && (b.actors[actual_tgt].perks2 & PERK2_IMM_LEG) == 0
    {
        let k_dur = (2 + b.actors[actual_tgt].neg_status_dur).max(1);
        b.actors[actual_tgt].knee_arrow_turns = b.actors[actual_tgt].knee_arrow_turns.max(k_dur);
        b.actors[actual_tgt].effects |= EFF_KNEE_ARROW;
    }
    // Gen 88 (#32 & #33 & #60 & #88): Exact Reforged `effects.bleeding` single-object real stacks + per-stack Status Resistance
    // + Heavy/Great Cleave (2 without / 3 with Cleaver Mastery) + Gouge 3/4 + exact threshold morale (NO bleed on spider bite!)
    if prof.is_rending_pounce {
        // The body skill applies one stack on hit, independent of HP damage and mainhand.
        apply_rf_bleed_stacks(b, actual_tgt, 1);
    } else if hp_dmg >= 6 && (b.actors[actual_tgt].flags & FL_IMM_BLEED) == 0 && !b.actors[actual_tgt].is_undead() {
        let bleed_add = bleed_stacks_of(&b.actors[atk_uid], prof);
        if bleed_add > 0 {
            apply_rf_bleed_stacks(b, actual_tgt, bleed_add);
        }
    }
    // Gen 88 (#60): Vanilla Goblin Poison (`PERK2_GOBLIN_POISONER` only!) vs Spider Poison
    // (`spider_racial` refreshes duration without adding stacks; `spider_poison_coat` adds stack + tracks same-round unticked).
    if hp_dmg >= 6
        && b.actors[actual_tgt].alive()
        && !b.actors[actual_tgt].is_undead()
        && (b.actors[actual_tgt].perks2 & PERK2_IMM_POISON) == 0
    {
        let p_dur = (3
            + b.actors[actual_tgt].neg_status_dur
            + if (b.actors[actual_tgt].perks2 & PERK2_AILING) != 0 { 1 } else { 0 })
        .max(1);
        let cur_r = b.round.max(1);
        if prof.is_spider_bite {
            if b.actors[actual_tgt].spider_poison_turns > 0
                && (b.actors[actual_tgt].effects2 & EFF2_SPIDER_POISON) != 0
            {
                // Exact `spider_racial.onTargetHit`: `poison.resetTime()` ONLY (never stacks!)
                b.actors[actual_tgt].spider_poison_turns = p_dur;
            } else {
                b.actors[actual_tgt].spider_poison_turns = p_dur;
                b.actors[actual_tgt].spider_poison_stacks = 1;
                b.actors[actual_tgt].effects2 |= EFF2_SPIDER_POISON;
                if b.actors[actual_tgt].spider_poison_ticked_round == cur_r {
                    b.actors[actual_tgt].spider_poison_unticked =
                        b.actors[actual_tgt].spider_poison_unticked.saturating_add(1).min(8);
                }
            }
        }
        if b.actors[atk_uid].spider_coat_attacks > 0 {
            b.actors[atk_uid].spider_coat_attacks -= 1;
            b.actors[actual_tgt].spider_poison_turns = b.actors[actual_tgt].spider_poison_turns.max(p_dur);
            b.actors[actual_tgt].spider_poison_stacks =
                b.actors[actual_tgt].spider_poison_stacks.saturating_add(1).min(8);
            b.actors[actual_tgt].effects2 |= EFF2_SPIDER_POISON;
            if b.actors[actual_tgt].spider_poison_ticked_round == cur_r {
                b.actors[actual_tgt].spider_poison_unticked =
                    b.actors[actual_tgt].spider_poison_unticked.saturating_add(1).min(8);
            }
        }
        let mut apply_g_pois = (b.actors[atk_uid].perks2 & PERK2_GOBLIN_POISONER) != 0;
        if b.actors[atk_uid].goblin_coat_attacks > 0 {
            b.actors[atk_uid].goblin_coat_attacks -= 1;
            apply_g_pois = true;
        }
        if apply_g_pois {
            b.actors[actual_tgt].poison_turns = b.actors[actual_tgt].poison_turns.max(p_dur);
            b.actors[actual_tgt].effects |= EFF_POISONED;
        }
    }
    // Gen 88 (#76): `perk.rf_iron_sights` Firearm headshot applies `effects.shellshocked` (deduped per cast & target)
    if is_head
        && prof.is_ranged
        && (b.actors[atk_uid].perks2 & PERK2_IRON_SIGHTS) != 0
        && (b.actors[atk_uid].flags2 & FL2_HAS_FIREARM) != 0
        && b.actors[actual_tgt].alive()
    {
        let is_bit = 1u64 << (actual_tgt.min(63));
        if b.actors[atk_uid].iron_sights_last_seq != b.skill_exec_seq {
            b.actors[atk_uid].iron_sights_last_seq = b.skill_exec_seq;
            b.actors[atk_uid].iron_sights_hit_mask = 0;
        }
        if (b.actors[atk_uid].iron_sights_hit_mask & is_bit) == 0 {
            b.actors[atk_uid].iron_sights_hit_mask |= is_bit;
            try_apply_shellshocked(b, actual_tgt);
        }
    }
    // Gen 88 (#79): `perk.rf_dent_armor` — Blunt attack hitting bodypart with max armor > 210 has 66% chance to apply `EFF_DENTED_ARMOR`
    let has_sdmg_cur = (prof.dmg_meta & SDMG_KNOWN) != 0;
    let is_blunt_atk = if has_sdmg_cur {
        (prof.dmg_meta & SDMG_BLUNT) != 0
    } else {
        !prof.is_puncture
            && !prof.is_gash
            && !prof.is_rupture
            && !prof.is_gouge
            && (prof.sec_flags & SEC_FL_SWORD_THRUST) == 0
            && (((prof.sec_flags & (SEC_FL_BLUNT_DMG | SEC_FL_MIN10_ARMOR_ONLY | SEC_FL_DEEP_OR_POUND | SEC_FL_DEEP_IMPACT)) != 0)
                || prof.is_stun
                || prof.is_pummel
                || (b.actors[atk_uid].flags2 & (FL2_HAS_HAMMER_WEP | FL2_HAS_MACE_WEP | FL2_HAS_FLAIL_WEP)) != 0)
    };
    if is_blunt_atk
        && (b.actors[atk_uid].perks2 & PERK2_DENT_ARMOR) != 0
        && b.actors[actual_tgt].alive()
    {
        let hit_arm_max = if is_head { b.actors[actual_tgt].head_arm_max } else { b.actors[actual_tgt].body_arm_max };
        if hit_arm_max > 210 && b.rng.randint(1, 100) <= 66 {
            let da_bit = 1u64 << (actual_tgt.min(63));
            if b.actors[atk_uid].dent_armor_last_seq != b.skill_exec_seq {
                b.actors[atk_uid].dent_armor_last_seq = b.skill_exec_seq;
                b.actors[atk_uid].dent_armor_hit_mask = 0;
            }
            if (b.actors[atk_uid].dent_armor_hit_mask & da_bit) == 0 {
                b.actors[atk_uid].dent_armor_hit_mask |= da_bit;
                b.actors[actual_tgt].effects |= EFF_DENTED_ARMOR;
                b.actors[actual_tgt].tac_abil_mask |= TAC_ADJUST_ARMOR;
            }
        }
    }
    // MV / Reforged Combat Injuries (>=10 HP, Crippling 0.66x, Bear Down 0.66x, Deep Cuts 0.66x, Gash Sword 0.50/0.67x, Gouge Cleaver 0.50/0.66x, Undead 1.33x, Head 1.25x)
    if hp_dmg >= 10
        && !prof.is_crush_armor
        && (b.actors[actual_tgt].effects & EFF_GHOST_RACIAL) == 0
        && (b.actors[actual_tgt].perks2 & PERK2_IMM_INJURY) == 0
        && b.actors[actual_tgt].injury_count < 3
    {
        let mut thr = 0.25f32;
        if (b.actors[atk_uid].perks & PERK_CRIPPLING) != 0 { thr *= 0.66; }
        if bear_down_ok { thr *= 0.66; }
        if deep_cuts_primed { thr *= 0.66; }
        if prof.is_gouge {
            thr *= if (b.actors[atk_uid].perks & PERK_MAST_CLEAVER) != 0 { 0.50 } else { 0.66 };
        } else if prof.is_gash {
            thr *= if (b.actors[atk_uid].perks & PERK_MAST_SWORD) != 0 { 0.50 } else { 0.67 };
        }
        if b.actors[actual_tgt].is_undead() { thr *= 1.33; }
        if is_head { thr *= 1.25; }
        let ratio = (hp_dmg as f32) / (b.actors[actual_tgt].hp_max.max(1) as f32);
        if ratio >= thr {
            if is_blunt_atk {
                b.actors[actual_tgt].consume_blunt_injury(is_head);
            } else if is_cut_atk {
                b.actors[actual_tgt].consume_cutting_injury(is_head);
            } else {
                b.actors[actual_tgt].injury_count += 1;
            }
        }
    }
    // Gen 88 (#91): `perk.rf_deep_cuts` consecutive active-turn cutting hits on same target (+1 bleed, +1 more if new injury).
    if (b.actors[atk_uid].perks2 & PERK2_DEEP_CUTS) != 0
        && is_cut_atk
        && (b.active_uid < 0 || b.active_uid == atk_uid as i16)
    {
        if b.actors[atk_uid].deep_cuts_target_uid != actual_tgt as i16 {
            b.actors[atk_uid].deep_cuts_target_uid = actual_tgt as i16;
        } else if b.actors[actual_tgt].alive() && hp_dmg >= 6 {
            let dc_bit = 1u64 << (actual_tgt.min(63));
            if b.actors[atk_uid].deep_cuts_last_seq != b.skill_exec_seq {
                b.actors[atk_uid].deep_cuts_last_seq = b.skill_exec_seq;
                b.actors[atk_uid].deep_cuts_hit_mask = 0;
            }
            if (b.actors[atk_uid].deep_cuts_hit_mask & dc_bit) == 0 {
                b.actors[atk_uid].deep_cuts_hit_mask |= dc_bit;
                let extra_bleed = if b.actors[actual_tgt].injury_count > deep_cuts_inj_before { 2 } else { 1 };
                apply_rf_bleed_stacks(b, actual_tgt, extra_bleed);
            }
        }
    }
    // Gen 88 (#96): `perk.rf_mauler` cutting+cleaver (or `EFF2_MAULER_ANY_WEP`) deduped `+1` bleed on hp_dmg>=6,
    // and if pre-hit 33% & `bleed_stacks >= 3` check passed & hp_dmg>=1, apply cutting injury with 0.0001x threshold.
    if (b.actors[atk_uid].perks2 & PERK2_MAULER) != 0
        && b.actors[actual_tgt].alive()
        && is_cut_atk
        && ((b.actors[atk_uid].effects2 & EFF2_MAULER_ANY_WEP) != 0
            || is_cleaver_attack(&b.actors[atk_uid], prof))
    {
        let m_bit = 1u64 << (actual_tgt.min(63));
        if b.actors[atk_uid].mauler_last_seq != b.skill_exec_seq {
            b.actors[atk_uid].mauler_last_seq = b.skill_exec_seq;
            b.actors[atk_uid].mauler_hit_mask = 0;
        }
        if (b.actors[atk_uid].mauler_hit_mask & m_bit) == 0 {
            b.actors[atk_uid].mauler_hit_mask |= m_bit;
            if hp_dmg >= 6 {
                apply_rf_bleed_stacks(b, actual_tgt, 1);
            }
            if mauler_primed_inj
                && hp_dmg >= 1
                && (b.actors[actual_tgt].effects & EFF_GHOST_RACIAL) == 0
                && (b.actors[actual_tgt].perks2 & PERK2_IMM_INJURY) == 0
                && b.actors[actual_tgt].has_avail_cutting_injury(is_head)
            {
                b.actors[actual_tgt].consume_cutting_injury(is_head);
            }
        }
    }
    // Gen 88 (#97): `perk.rf_dismantle` post-armor-subtraction on alive target (`primary_arm_dmg > 0`, cutting+axe or `EFF2_DISMANTLE_ANY_WEP`),
    // rolls `rem_arm <= 0 || rand(1,100) <= 100 * arm_loss / rem_arm` BEFORE dedup, then increments head/body counter separately.
    if (b.actors[atk_uid].perks2 & PERK2_DISMANTLE) != 0
        && b.actors[actual_tgt].alive()
        && primary_arm_dmg > 0
        && is_cut_atk
        && ((b.actors[atk_uid].effects2 & EFF2_DISMANTLE_ANY_WEP) != 0
            || is_axe_attack(&b.actors[atk_uid], prof))
    {
        let rem_part_arm = if is_head { b.actors[actual_tgt].head_arm } else { b.actors[actual_tgt].body_arm };
        let proc_ok = if rem_part_arm <= 0 {
            true
        } else {
            (b.rng.randint(1, 100) as f32) <= 100.0 * (primary_arm_dmg as f32) / (rem_part_arm as f32)
        };
        if proc_ok {
            let d_bit = 1u64 << (actual_tgt.min(63));
            if b.actors[atk_uid].dismantle_last_seq != b.skill_exec_seq {
                b.actors[atk_uid].dismantle_last_seq = b.skill_exec_seq;
                b.actors[atk_uid].dismantle_hit_mask = 0;
            }
            if (b.actors[atk_uid].dismantle_hit_mask & d_bit) == 0 {
                b.actors[atk_uid].dismantle_hit_mask |= d_bit;
                if is_head {
                    b.actors[actual_tgt].dismantled_head = b.actors[actual_tgt].dismantled_head.saturating_add(1).min(20);
                } else {
                    b.actors[actual_tgt].dismantled_body = b.actors[actual_tgt].dismantled_body.saturating_add(1).min(20);
                }
            }
        }
    }
    // Gen 88 (#95): `perk.rf_wear_them_down` offensive non-ranged hit deduped applies `EFF2_WORN_DOWN`.
    if !prof.is_ranged
        && (b.actors[atk_uid].perks2 & PERK2_WEAR_THEM_DOWN) != 0
        && b.actors[actual_tgt].alive()
    {
        let w_bit = 1u64 << (actual_tgt.min(63));
        if b.actors[atk_uid].wtd_last_seq != b.skill_exec_seq {
            b.actors[atk_uid].wtd_last_seq = b.skill_exec_seq;
            b.actors[atk_uid].wtd_hit_mask = 0;
        }
        if (b.actors[atk_uid].wtd_hit_mask & w_bit) == 0 {
            b.actors[atk_uid].wtd_hit_mask |= w_bit;
            b.actors[actual_tgt].effects2 |= EFF2_WORN_DOWN;
        }
    }
    // Gen 88 (#90): `effects.rf_trip_artist` first adjacent non-ranged melee hit while holding net staggers target.
    if !prof.is_ranged
        && (b.actors[atk_uid].effects2 & EFF2_TRIP_ARTIST) != 0
        && b.actors[atk_uid].trip_artist_spent == 0
        && (b.actors[atk_uid].skills & SK_THROW_NET) != 0
        && b.actors[actual_tgt].alive()
        && atk_dist <= 1
    {
        b.actors[atk_uid].trip_artist_spent = 1;
        b.stagger(actual_tgt);
    }
    // Gen 88 (#81): Record last landed hit (`onBeforeTargetHit`) so `execute_attack` evaluates
    // `perk.rf_bone_breaker` once post-skill (`onAnySkillExecuted`) after checking 1H 50% roll & body-part injury pool.
    // onBeforeTargetHit replaces the prior record even when only armor was damaged.
    *bb_last_hit = Some((actual_tgt, hp_dmg, is_blunt_atk, is_head));
    // Exact MV / Reforged Hit Morale Check & Fearsome (`-40*(1 - hp/hpMax) - max(0, 0.20 * attacker.effective_bravery())`)
    let fear_immune = b.actors[actual_tgt].crus_zeal_turns > 0;
    let fearsome_active = !fear_immune && (b.actors[atk_uid].perks & PERK_FEARSOME) != 0;
    if (hp_dmg >= 15 || (fearsome_active && hp_dmg >= 1)) && talents::feels_wound(&b.actors[actual_tgt], hp_dmg) {
        let threat = if fearsome_active { Some(atk_uid) } else { None };
        check_struck(b, threat, actual_tgt);
    }
    // Gen 88 (#55): `effects.rf_follow_up` triggers free decaying follow-up strikes from unengaged allies within 2 hexes!
    if !prof.is_ranged
        && !prof.is_free_counter
        && !prof.is_follow_up
        && b.active_uid == atk_uid as i16
        && b.actors[actual_tgt].alive()
        && b.actors[atk_uid].side != b.actors[actual_tgt].side
        && b.actors[atk_uid].follow_up_proccer_seq != b.skill_exec_seq
    {
        b.actors[atk_uid].follow_up_proccer_seq = b.skill_exec_seq;
        let atk_side = b.actors[atk_uid].side;
        for au in 0..b.n_actors {
            if au == atk_uid || !b.actors[actual_tgt].alive() {
                continue;
            }
            let au_air = b.actors[au].is_airborne();
            if !b.actors[au].alive()
                || b.actors[au].side != atk_side
                || b.actors[actual_tgt].is_airborne() != au_air
                || (b.actors[au].effects2 & EFF2_FOLLOW_UP) == 0
                || b.actors[au].disarm_turns > 0
                || !b.actors[au].has_zoc()
                || b.actors[au].tile < 0
                || b.actors[actual_tgt].tile < 0
            {
                continue;
            }
            if zoc_count_at_layer(b, b.actors[au].tile, atk_side, au_air) != 0 {
                continue;
            }
            let au_t = b.actors[au].tile;
            let tgt_t = b.actors[actual_tgt].tile;
            let d = b.map.tile_dist(au_t, tgt_t);
            let p_rmin = b.actors[au].pri_min_r as i32;
            let p_rmax = b.actors[au].pri_max_r as i32;
            if d > 2
                || d < p_rmin
                || d > p_rmax
                || (!au_air
                    && ((b.map.levels[au_t as usize] - b.map.levels[tgt_t as usize]).abs() > 1
                        || !crate::hex::has_los(&b.map, au_t, tgt_t)))
            {
                continue;
            }
            let malus = (30 + 10 * (b.actors[au].follow_up_procs as i32)).min(90);
            let mut p_fu = AttackProfile::reaction_of(&b.actors[au]);
            p_fu.ap_cost = 0;
            p_fu.fat_cost = 0;
            p_fu.fat_is_final = true;
            p_fu.is_free_counter = true;
            p_fu.is_follow_up = true;
            p_fu.dmg_mult *= 1.0 - (malus as f32) * 0.01;
            b.actors[au].follow_up_procs = b.actors[au].follow_up_procs.saturating_add(1);
            let _ = execute_attack(b, au, actual_tgt, &p_fu);
        }
    }
    true
}

// Keep this test next to the private multi-hit accumulator.
#[test]
fn test_r54_last_blunt_hit_replaces_earlier_hp_damage() {
    let mut b = crate::tests_gen88_round5_4::blunt_scene();
    let mut p = AttackProfile::primary_of(&b.actors[0]);
    p.no_hitchance = true;
    p.dmg_meta = SDMG_KNOWN | SDMG_BLUNT | SDMG_IS_WEAPON;
    let mut last = None;
    let mut hit = false;
    assert!(execute_attack_hit(&mut b, 0, 1, &p, &mut last, &mut -1, &mut hit));
    assert!(last.is_some_and(|(target, hp, blunt, _)| target == 1 && hp > 0 && blunt));
    let hp = b.actors[1].hp;
    b.actors[1].body_arm = 300;
    b.actors[1].body_arm_max = 300;
    b.actors[1].head_arm = 300;
    b.actors[1].head_arm_max = 300;
    p.ap_cost = 0;
    p.fat_cost = 0;
    p.later_hit = true;
    hit = false;
    assert!(execute_attack_hit(&mut b, 0, 1, &p, &mut last, &mut -1, &mut hit));
    assert_eq!(b.actors[1].hp, hp);
    assert!(b.actors[1].body_arm < 300 || b.actors[1].head_arm < 300);
    assert!(last.is_some_and(|(target, hp, blunt, _)| target == 1 && hp == 0 && blunt),
        "an armor-only final hit must replace earlier HP damage, got {last:?}");
}
