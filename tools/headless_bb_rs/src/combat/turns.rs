//! Actor turns, waiting, expiration and round transitions.

use super::morale::roll_morale_check;
use super::effects::{
    apply_direct_hp_damage, apply_fire_tile_damage, apply_unowned_damage, clear_cover_ally_link, land_shell,
    clear_sanguine_curse_link, tick_rf_bleeding_once, tick_spider_poison_once,
    trigger_nine_lives_if_eligible,
};
use super::death::on_actor_killed;
use super::movement::move_actor;
use crate::hex::zoc_count_at_layer;
use crate::state::*;

/// Exact Reforged `on_actor_turn_start` (Unhold 15% regen + bleed halving, Shield Sergeant free SW, AP/Fatigue recovery, bleed/poison ticks).
pub fn on_actor_turn_start(b: &mut FlatBattleState, uid: usize) -> bool {
    if !b.actors[uid].alive() {
        return false;
    }
    b.observe_adjacent(uid);
    if b.actors[uid].ap_max==0 {b.actors[uid].is_turn_done=1;return false;}
    if b.actors[uid].cut_short == CutShort::Resuming {
        b.actors[uid].cut_short = CutShort::No;
        b.active_uid = uid as i16;
        return true;
    }
    // Round 14 (#163): Capture & clear root turn-already-started guard so Cardinal Vestment / Radiant Scepter
    // do not double-fire on a depth-0 snapshot whose turn has already started.
    super::beasts::check_grips(b);
    let skip_root_equip_start = b.actors[uid].root_turn_started_guard;
    b.actors[uid].root_turn_started_guard = false;
    // Round 14 (#153-#161): Crusader skill cooldowns & Holy Wrath decay on turn start (`onTurnStart()`).
    {
        let a_cd = &mut b.actors[uid];
        a_cd.crus_sanctify_cd = a_cd.crus_sanctify_cd.saturating_sub(1);
        a_cd.crus_mercy_cd = a_cd.crus_mercy_cd.saturating_sub(1);
        a_cd.crus_redemption_cd = a_cd.crus_redemption_cd.saturating_sub(1);
        a_cd.crus_blessing_cd = a_cd.crus_blessing_cd.saturating_sub(1);
        a_cd.crus_cleanse_cd = a_cd.crus_cleanse_cd.saturating_sub(1);
        a_cd.crus_flagellate_cd = a_cd.crus_flagellate_cd.saturating_sub(1);
        a_cd.holy_wrath = a_cd.holy_wrath.saturating_sub(1);
    }
    b.actors[uid].en_garde_rebuke = false;
    b.actors[uid].va_tiles = 0;
    if b.actors[uid].wait_spent == 0 {
        b.actors[uid].beast.uses = 0;
    }
    // Clear expired stances unless Shield Sergeant adjacent (same faction, SK_SHIELDWALL, |Δlevel| <= 1, #53)
    let mut keep_sw = false;
    if (b.actors[uid].effects & EFF_SHIELDWALL) != 0 && !b.actors[uid].is_airborne() && b.actors[uid].has_shield() && b.actors[uid].tile >= 0 {
        let self_sgt = (b.actors[uid].perks & PERK_SHIELD_SERGEANT) != 0;
        let tu = b.actors[uid].tile as usize;
        let my_lvl = b.map.levels[tu];
        for d in 0..6 {
            let nb = b.map.neighbors[tu][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - my_lvl).abs() <= 1 {
                let ou = b.occ_actor[nb as usize] as usize;
                if b.actors[ou].alive()
                    && !b.actors[ou].is_airborne()
                    && b.actors[ou].side == b.actors[uid].side
                    && b.actors[ou].faction == b.actors[uid].faction
                    && b.actors[ou].has_shield()
                    && (b.actors[ou].skills & SK_SHIELDWALL) != 0
                {
                    if self_sgt || (b.actors[ou].perks & PERK_SHIELD_SERGEANT) != 0 {
                        keep_sw = true;
                        break;
                    }
                }
            }
        }
    }
    if !keep_sw {
        b.actors[uid].effects &= !EFF_SHIELDWALL;
    }
    // Gen 88 (#37): Provider's next turn start ends Cover Ally link on both provider & ally!
    if b.actors[uid].cover_ally_uid >= 0 || (b.actors[uid].effects2 & EFF2_COVERING_ALLY) != 0 {
        clear_cover_ally_link(b, uid);
    }
    // Gen 88 (#16): Adrenaline decrements `adrenaline_turns` (2 turns when granted via Blitzkrieg to unacted ally!)
    if (b.actors[uid].effects & EFF_ADRENALINE) != 0 {
        if b.actors[uid].adrenaline_turns > 1 {
            b.actors[uid].adrenaline_turns -= 1;
        } else {
            b.actors[uid].adrenaline_turns = 0;
            b.actors[uid].effects &= !EFF_ADRENALINE;
        }
    }
    // Gen 88 (#22): Hexe Hex Master expires on caster's turn start when `hex_turns` reaches 0
    if (b.actors[uid].effects & EFF_HEX_MASTER) != 0 {
        b.actors[uid].hex_turns -= 1;
        if b.actors[uid].hex_turns <= 0 {
            b.actors[uid].hex_turns = 0;
            b.actors[uid].effects &= !EFF_HEX_MASTER;
            b.actors[uid].hex_link_uid = -1;
        }
    }
    // Gen 88 (#23): Charmed effect expires on charmed actor's turn start restoring `orig_side`
    if (b.actors[uid].effects & EFF_CHARMED) != 0 && b.actors[uid].charm_turns > 0 {
        b.actors[uid].charm_turns -= 1;
        if b.actors[uid].charm_turns <= 0 {
            b.actors[uid].effects &= !EFF_CHARMED;
            b.actors[uid].charmed_by_uid = -1;
            b.actors[uid].side = b.actors[uid].orig_side;
        }
    }
    // Gen 88 (#25): Nine Lives temporary +15 MDef/RDef/Brav/Init buff clears on next turn start
    if (b.actors[uid].effects2 & EFF2_NINE_LIVES_BUFF) != 0 {
        b.actors[uid].nine_lives_buff_turns -= 1;
        if b.actors[uid].nine_lives_buff_turns <= 0 {
            b.actors[uid].nine_lives_buff_turns = 0;
            b.actors[uid].effects2 &= !EFF2_NINE_LIVES_BUFF;
        }
    }
    // Gen 88 (#21, #40, #45, #51, #54, #55): Clear turn-start stances/buffs; keep `hook_last_target_uid` across turns (#40)!
    b.actors[uid].effects &= !(EFF_SPEARWALL | EFF_RIPOSTE | EFF_INDOMITABLE | EFF_SWEEPING_ACTIVE | EFF_HOOKED_SHIELD | EFF_SPRINT);
    b.actors[uid].effects2 &= !(EFF2_STEADY_BRACE_BROKEN | EFF2_BEARDED_BLADE | EFF2_FOLLOW_UP);
    b.actors[uid].sweeping_targets_mask = 0;
    b.actors[uid].follow_up_procs = 0;
    b.actors[uid].tiles_moved = 0;
    b.actors[uid].live_tiles_moved_at_root = 0;
    b.actors[uid].live_rider_actions = 0;
    b.actors[uid].max_foes = zoc_count_at_layer(b, b.actors[uid].tile, b.actors[uid].side, b.actors[uid].is_airborne()).max(1) as i8;
    b.actors[uid].live_step_tile = -1;
    b.actors[uid].live_spear_zero_baked = 0;
    b.actors[uid].prior_used_skill = false;
    b.actors[uid].used_skill = 0;
    b.actors[uid].berserk_spent = 0;
    b.actors[uid].quick_hands_spent = 0;
    b.actors[uid].live_qhs_at_root = 0;
    b.actors[uid].sim_swapped_in_turn = 0;
    b.actors[uid].live_step_floor = i8::MIN;
    b.actors[uid].night_vision_spent = false;
    // Live affordability describes the captured turn only.
    for ssid_clr in [SSID_GRANT_NIGHT_VISION, SSID_RECOVER, SSID_CORPSE_EXPLOSION, SSID_RAISE_UNDEAD] {
        if let Some(i) = b.actors[uid].find_skill_slot_idx(ssid_clr) {
            b.actors[uid].skill_slots[i].flags &= !SSLOT_FL_LIVE_CHECKED;
        }
    }
    if b.actors[uid].side == 1 {
        b.actors[uid].unlock_skills();
        b.actors[uid].effects &= !EFF_WARCRY_USED;
    }
    b.actors[uid].cmd_swap_spent = 0;
    b.actors[uid].spear_mastery_spent = 0;
    b.actors[uid].battle_flow_spent = 0;
    b.actors[uid].sanguinary_uses = 2;
    b.actors[uid].cheap_trick_spent = 0;
    b.actors[uid].hook_ap_refund_used = 0;
    b.actors[uid].clear_gain_ground_tiles();
    b.actors[uid].whirling_death_stacks = 0;
    b.actors[uid].bleed_added_this_turn = 0;
    b.actors[uid].from_all_sides_stacks = 0;
    b.actors[uid].si_miss_stacks = 0;
    b.actors[uid].passing_step_ready = 0;
    b.actors[uid].reach_adv_stacks = 0;
    b.actors[uid].soften_blows_used = 0;
    b.actors[uid].double_strike_active = 0;
    b.actors[uid].duo_shuffle_spent = 0;
    b.actors[uid].bone_breaker_turn_mask = 0;
    b.actors[uid].bfv_attacked_turn = 0;
    b.actors[uid].uc_attacked_this_turn = 0;
    super::uc_cloud::detonate(b, uid);
    if (b.actors[uid].effects2 & EFF2_UC_CONSUME_PENDING) != 0 {
        b.actors[uid].effects2 &= !EFF2_UC_CONSUME_PENDING;
        b.actors[uid].effects2 |= EFF2_UC_CONSUME_PRIMED;
    }
    b.actors[uid].faf_spent = 0;
    b.actors[uid].offhand_train_spent = 0;
    b.actors[uid].trip_artist_spent = 0;
    b.actors[uid].effects &= !(EFF_ENCOURAGE_SPENT | EFF_VANGUARD_KILL_USED);
    // Gen 88 (#69): Patched `rf_grave_chill_effect.onTurnStart` (`--TurnsLeft <= 0` removes effect)
    if b.actors[uid].grave_chill_turns > 0 {
        b.actors[uid].grave_chill_turns -= 1;
        if b.actors[uid].grave_chill_turns <= 0 {
            b.actors[uid].effects2 &= !EFF2_GRAVE_CHILL;
        }
    }
    // Gen 88 (#82): `perk.rf_battle_fervor` gains +1 stack (up to 4) on turn start morale check while Confident
    if (b.actors[uid].perks2 & PERK2_BATTLE_FERVOR) != 0 {
        if b.actors[uid].morale != MORALE_CONFIDENT {
            b.actors[uid].battle_fervor_stacks = 0;
        } else if b.actors[uid].battle_fervor_stacks < 4 && roll_morale_check(b, uid, 0) {
            b.actors[uid].battle_fervor_stacks += 1;
        }
    }
    b.actors[uid].turn_started = 1;
    super::soul::on_soul_turn_start(b, uid);
    if b.actors[uid].berserk_rage_stacks > 0 {
        b.actors[uid].add_rage(-1);
    }
    let a = &mut b.actors[uid];
    if a.pale.followers & FOLLOWER_EMBALMER != 0 {
        let heal = (i32::from(a.hp_max) * 4 / 100).max(1) as i16;
        a.heal_hp_uc_aware(heal);
    }
    if a.crusader_aura_tier >= 3 && a.bleed_stacks > 0 {
        a.bleed_stacks -= 1;
    }
    if a.pale.traits & GHOST_MIST_WARD != 0 && b.round.saturating_sub(a.pale.mist_round) >= 3 {
        a.pale.mist_round = b.round;
        a.pale.ward = a.pale.ward.max(1);
    }
    if a.pale.traits & GHOST_ETHEREAL_VEIL != 0 {
        if !a.pale.ether_hit && b.round > 1 {
            a.pale.ether_stacks = (a.pale.ether_stacks + 1).min(3);
        }
        a.pale.ether_hit = false;
    }
    if a.pale.malaise && roll_morale_check(b, uid, 0) {
        b.actors[uid].pale.malaise = false;
    }

    // Exact Reforged `perk.rf_exude_confidence`: at holder turn start, if holder morale >= Steady (!= Ignore),
    // adjacent same-side living allies with strictly lower morale (!= Ignore) gain +1 morale!
    if (b.actors[uid].perks & PERK_EXUDE_CONFIDENCE) != 0
        && b.actors[uid].morale != MORALE_IGNORE
        && b.actors[uid].morale >= MORALE_STEADY
        && b.actors[uid].tile >= 0
    {
        let holder_m = b.actors[uid].morale;
        let h_side = b.actors[uid].side;
        let h_air = b.actors[uid].is_airborne();
        let tu = b.actors[uid].tile as usize;
        for d in 0..6 {
            let nb = b.map.neighbors[tu][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                if b.actors[au].alive()
                    && b.actors[au].is_airborne() == h_air
                    && b.actors[au].side == h_side
                    && !b.actors[au].is_undead()
                    && b.actors[au].morale != MORALE_IGNORE
                    && b.actors[au].morale < holder_m
                {
                    b.actors[au].morale = (b.actors[au].morale + 1).min(b.top_morale(h_side));
                }
            }
        }
    }

    // Local `perk.pale_ud_rot_stench`: +5 Fatigue to adjacent same-layer living enemies at turn start
    if (b.actors[uid].perks & PERK_PALE_ROT_STENCH) != 0 && b.actors[uid].tile >= 0 {
        let h_side = b.actors[uid].side;
        let h_air = b.actors[uid].is_airborne();
        let tu = b.actors[uid].tile as usize;
        for d in 0..6 {
            let nb = b.map.neighbors[tu][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let eu = b.occ_actor[nb as usize] as usize;
                if b.actors[eu].alive()
                    && b.actors[eu].is_airborne() == h_air
                    && b.actors[eu].side != h_side
                {
                    b.actors[eu].add_fatigue(5);
                }
            }
        }
    }

    // `effects.pale_barrow_dread`: mental morale check on living foes within 2 tiles; on drop, 2-turn `effects.pale_prey`.
    if b.actors[uid].talents.has(Talent::BarrowDread) && b.actors[uid].tile >= 0 {
        let h_side = b.actors[uid].side;
        let h_tile = b.actors[uid].tile;
        for eu in 0..b.n_actors {
            if b.actors[eu].alive_on_map()
                && b.actors[eu].side != h_side
                && b.actors[eu].morale != MORALE_IGNORE
                && b.map.tile_dist(h_tile, b.actors[eu].tile) <= 2
            {
                if super::morale::check_morale_drop_did_drop(b, eu, 0) && b.actors[eu].alive() {
                    b.actors[eu].prey_turns = b.actors[eu].prey_turns.max(2);
                    b.actors[eu].effects |= EFF_PALE_PREY;
                }
            }
        }
    }

    // Auto-grant free Shieldwall next to Shield Sergeant (same faction, SK_SHIELDWALL, |Δlevel| <= 1, not already in Shieldwall, #53)
    if !b.actors[uid].is_airborne()
        && b.actors[uid].has_shield()
        && (b.actors[uid].skills & SK_SHIELDWALL) != 0
        && (b.actors[uid].effects & EFF_SHIELDWALL) == 0
        && !b.actors[uid].is_stunned()
        && b.actors[uid].morale != MORALE_FLEEING
        && b.actors[uid].tile >= 0
    {
        let self_sgt = (b.actors[uid].perks & PERK_SHIELD_SERGEANT) != 0;
        let tu = b.actors[uid].tile as usize;
        let my_lvl = b.map.levels[tu];
        for d in 0..6 {
            let nb = b.map.neighbors[tu][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - my_lvl).abs() <= 1 {
                let ou = b.occ_actor[nb as usize] as usize;
                if b.actors[ou].alive()
                    && !b.actors[ou].is_airborne()
                    && b.actors[ou].side == b.actors[uid].side
                    && b.actors[ou].faction == b.actors[uid].faction
                    && b.actors[ou].has_shield()
                    && (b.actors[ou].skills & SK_SHIELDWALL) != 0
                {
                    if self_sgt || (b.actors[ou].perks & PERK_SHIELD_SERGEANT) != 0 {
                        b.actors[uid].effects |= EFF_SHIELDWALL;
                        break;
                    }
                }
            }
        }
    }

    // Unhold 15% HP regen & bleed-halving
    if !skip_root_equip_start && b.actors[uid].wait_spent==0 {super::frontier::start(b, uid);}
        if (b.actors[uid].effects & EFF_UNHOLD_RACIAL) != 0 && !b.actors[uid].front.has(frontier::ROCK|frontier::BOG) {
        let heal = ((b.actors[uid].hp_max as f32) * 0.15).floor().max(1.0) as i16;
        b.actors[uid].heal_hp_uc_aware(heal);
        b.actors[uid].bleed_stacks /= 2;
    }
    if (b.actors[uid].perks & PERK_PALE_REGEN) != 0 {
        let heal = ((b.actors[uid].hp_max as f32) * 0.08).floor().max(1.0) as i16;
        b.actors[uid].heal_hp_uc_aware(heal);
    }
    // Gen 88 (#31): `effects.pale_rot_regen` heals 10% max HP independently of `perk.pale_ud_regenerative` (8%)!
    if (b.actors[uid].effects2 & EFF2_PALE_ROT_REGEN) != 0 {
        let heal = ((b.actors[uid].hp_max as f32) * 0.10).floor().max(1.0) as i16;
        b.actors[uid].heal_hp_uc_aware(heal);
    }
    // Exact `bgp_necro_minion_effect.nut:62-64, 178-189`:
    // Minion regen applies ONLY to actual minions (`minReg`/`minAReg` or bound `master_uid`), NEVER unlinked same-side undead.
    // HP regen = `5 + floor(W/5)` when master has `perk.bgp_necro_regeneration`;
    // Armor regen = fixed `14` Head & Body ONLY when master has BOTH `perk.bgp_necro_regeneration` AND `perk.bgp_necro_flesh_of_iron`!
    if b.actors[uid].minion_hp_regen > 0 || b.actors[uid].minion_arm_regen > 0 {
        let h = b.apply_crusader_t4_heal_suppression(uid, b.actors[uid].minion_hp_regen as i16);
        let r = b.apply_crusader_t4_heal_suppression(uid, b.actors[uid].minion_arm_regen as i16);
        if h > 0 {
            b.actors[uid].heal_hp_uc_aware(h);
        }
        if r > 0 {
            b.actors[uid].body_arm = (b.actors[uid].body_arm + r).min(b.actors[uid].body_arm_max);
            b.actors[uid].head_arm = (b.actors[uid].head_arm + r).min(b.actors[uid].head_arm_max);
        }
    } else if b.actors[uid].master_uid >= 0 {
        let mu = b.actors[uid].master_uid as usize;
        if mu < b.n_actors {
            let has_reg = (b.actors[mu].perks2 & PERK2_NECRO_REGEN) != 0;
            let has_arm_reg = has_reg && (b.actors[mu].perks & PERK_FLESH_OF_IRON) != 0;
            if has_reg {
                let h = b.apply_crusader_t4_heal_suppression(
                    uid,
                    5 + (b.actors[mu].effective_necro_will() / 5).max(0),
                );
                b.actors[uid].heal_hp_uc_aware(h);
            }
            if has_arm_reg {
                let r = b.apply_crusader_t4_heal_suppression(uid, 14i16);
                b.actors[uid].body_arm = (b.actors[uid].body_arm + r).min(b.actors[uid].body_arm_max);
                b.actors[uid].head_arm = (b.actors[uid].head_arm + r).min(b.actors[uid].head_arm_max);
            }
        }
    }

    let shell_fell = b.actors[uid].mortar_target_tile >= 0;
    if shell_fell {
        land_shell(b, uid);
    }

    // Gen 88 (#28): `perk.rf_tempo` carries over previous turn stacks for initiative & locks this-turn AP / Fat discount!
    if b.actors[uid].is_tempo_enabled() {
        b.actors[uid].tempo_carry_over = if b.actors[uid].tempo_stacks > 0 { 1 } else { 0 };
        b.actors[uid].tempo_ap_bonus = (b.actors[uid].tempo_stacks / 2) as i8;
        b.actors[uid].tempo_fat_stacks = b.actors[uid].tempo_stacks;
    } else {
        b.actors[uid].tempo_carry_over = 0;
        b.actors[uid].tempo_ap_bonus = 0;
        b.actors[uid].tempo_fat_stacks = 0;
    }
    // Gen 88 Round 5.2: Promote pending BGP Frenzy AP (`PendingAP -> ApplyNow`) and gate Unstoppable BEFORE resetting AP.
    if b.actors[uid].frenzy_pending_ap != 0 {
        b.actors[uid].frenzy_ap_bonus = 2;
        b.actors[uid].frenzy_pending_ap = 0;
    }
    b.actors[uid].unstoppable_gaining = 0;
    if (b.actors[uid].perks2 & PERK2_UNSTOPPABLE) != 0
        && (b.actors[uid].is_stunned()
            || b.actors[uid].is_rooted()
            || b.actors[uid].stagger_turns > 0
            || (b.actors[uid].effects & EFF_STAGGERED) != 0
            || b.actors[uid].morale == MORALE_FLEEING)
    {
        b.actors[uid].unstoppable_stacks = 0;
    }
    // Reforged `perk.inspiring_presence` (`rf_inspiring_presence_buff_effect.onTurnStart`):
    // Non-fleeing, non-stunned actor starting turn adjacent (`dist == 1`) to an active same-faction inspirer
    // while adjacent to a hostile (or having an adjacent same-faction ally adjacent to a hostile) gains +3 AP this turn.
    b.actors[uid].inspiring_ap_bonus = 0;
    if !b.actors[uid].is_stunned()
        && b.actors[uid].morale != MORALE_FLEEING
        && b.actors[uid].tile >= 0
    {
        let u_tile = b.actors[uid].tile;
        let u_side = b.actors[uid].side;
        let u_fac = b.actors[uid].faction;
        let u_air = b.actors[uid].is_airborne();
        let has_adj_hostile = |tile: i16, air: bool| -> bool {
            for d0 in 0..6 {
                let nb = b.map.neighbors[tile as usize][d0];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let hu = b.occ_actor[nb as usize] as usize;
                    let h = &b.actors[hu];
                    if h.alive() && h.is_airborne() == air && !h.non_combatant() && h.side != u_side {
                        return true;
                    }
                }
            }
            false
        };
        let mut has_inspirer = false;
        let mut has_adj_enemy = has_adj_hostile(u_tile, u_air);
        for d0 in 0..6 {
            let nb = b.map.neighbors[u_tile as usize][d0];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                if au == uid {
                    continue;
                }
                let al = &b.actors[au];
                if al.alive()
                    && al.is_airborne() == u_air
                    && !al.non_combatant()
                    && al.side == u_side
                    && al.faction == u_fac
                    && al.tile >= 0
                {
                    if !has_inspirer && al.has_inspiring_presence_active() {
                        has_inspirer = true;
                    }
                    if !has_adj_enemy && has_adj_hostile(al.tile, u_air) {
                        has_adj_enemy = true;
                    }
                }
            }
        }
        if has_inspirer && has_adj_enemy {
            b.actors[uid].inspiring_ap_bonus = 3;
        }
    }
    // `updateImpact` leaves the mortar without points for the turn.
    b.actors[uid].ap = if b.actors[uid].unhorsed || shell_fell { 0 } else { b.actors[uid].dynamic_ap_max() };
    if b.actors[uid].uses_fatigue() && !b.actors[uid].is_uc_deathless() {
        let mut eff_rec = b.actors[uid].fat_rec as f32;
        // Gen 88 (#44 & #66): `pale_corpse_poison` (-5) & `rf_sanguine_curse` (-3) reduce FatigueRecoveryRate before multipliers
        if (b.actors[uid].corpse_poison_turns > 0 || (b.actors[uid].effects2 & EFF2_PALE_CORPSE_POISON) != 0)
            && !b.actors[uid].is_undead()
        {
            eff_rec = (eff_rec - 5.0).max(0.0);
        }
        if b.actors[uid].sanguine_turns > 0 || (b.actors[uid].effects2 & EFF2_SANGUINE_CURSE) != 0 {
            eff_rec = (eff_rec - 3.0).max(0.0);
        }
        // Solo flyer aloft deducts hover fatigue from natural FatigueRecoveryRate (min 0, never exhausts, §2.4).
        if b.actors[uid].is_solo_flyer() && b.actors[uid].is_airborne() {
            eff_rec = (eff_rec - f32::from(b.actors[uid].flight.effective_hover_fat())).max(0.0);
        }
        if (b.actors[uid].perks2 & PERK2_BLOODLUST) != 0 && b.actors[uid].bloodlust_stacks > 0 {
            eff_rec *= 1.0 + 0.15 * (b.actors[uid].bloodlust_stacks as f32);
        }
        let rec_i = eff_rec.floor() as i16;
        let cap_f = (b.actors[uid].fat_max - 15).max(0);
        b.actors[uid].fat = (b.actors[uid].fat - rec_i).min(cap_f).max(0);
        // Gen 88 (#89): `perk.rf_fresh_and_furious` checks post-recovery fatigue >= 30% -> sets RequiresRecover (never auto-cleared!).
        if (b.actors[uid].perks2 & PERK2_FRESH_AND_FURIOUS) != 0
            && (b.actors[uid].fat as i32) * 100 >= 30 * (b.actors[uid].fat_max.max(1) as i32)
        {
            b.actors[uid].faf_req_recover = 1;
        }
        // Gen 88 (#98): BGP Command Link (`Count >= 7`) `shareFatigue` transfers excess fatigue above floor(0.8 * fat_max)
        // to the living non-summon same-faction company ally within 4 hexes having lowest fatigue ratio with spare capacity.
        if b.actors[uid].cmd_link_count >= 7 && b.actors[uid].tile >= 0 {
            let f_max = b.actors[uid].fat_max.max(1);
            let f_cur = b.actors[uid].fat;
            let limit = ((f_max as f32) * 0.8).floor() as i16;
            if f_cur > limit {
                let u_tile = b.actors[uid].tile;
                let u_side = b.actors[uid].side;
                let u_fac = b.actors[uid].faction;
                let mut best_u: Option<usize> = None;
                let mut best_ratio = 2.0f32;
                for au in 0..b.n_actors {
                    if au == uid {
                        continue;
                    }
                    let al = &b.actors[au];
                    if !al.alive()
                        || al.is_summon()
                        || al.non_combatant()
                        || !al.uses_fatigue()
                        || al.is_uc_deathless()
                        || al.tile < 0
                        || al.side != u_side
                        || al.faction != u_fac
                        || al.fat_max <= 0
                        || al.fat >= al.fat_max
                        || b.map.tile_dist(u_tile, al.tile) > 4
                    {
                        continue;
                    }
                    let r = (al.fat as f32) / (al.fat_max as f32);
                    if r < best_ratio {
                        best_ratio = r;
                        best_u = Some(au);
                    }
                }
                if let Some(bu) = best_u {
                    let spare = b.actors[bu].fat_max - b.actors[bu].fat;
                    let amount = (f_cur - limit).min(spare);
                    if amount > 0 {
                        b.actors[uid].fat = f_cur - amount;
                        b.actors[bu].fat += amount;
                    }
                }
            }
        }
    }
    if b.actors[uid].bloodlust_stacks > 0 {
        b.actors[uid].bloodlust_stacks -= 1;
    }
    // Round 14 (#163): Cardinal Vestment & Radiant Scepter owner turn-start events (guarded against root double-fire).
    if !skip_root_equip_start {
        if b.actors[uid].has_cardinal_vestment() && b.actors[uid].alive() {
            b.actors[uid].shed_fatigue(4);
            b.actors[uid].cleanse_cardinal_vestment();
        }
        if b.actors[uid].has_radiant_scepter() && b.actors[uid].alive_on_map() {
            b.refresh_dynamic_auras();
            let o_side = b.actors[uid].side;
            let o_tile = b.actors[uid].tile;
            for au in 0..b.n_actors {
                let al = &mut b.actors[au];
                if al.alive_on_map()
                    && al.side == o_side
                    && b.map.tile_dist(o_tile, al.tile) <= 2
                {
                    al.shed_fatigue(3);
                }
            }
        }
    }

    super::mount::on_turn_start(b, uid);
    super::flight::on_turn_start_flight(b, uid);
    if !b.actors[uid].alive() {
        return false;
    }
    super::morale::try_rally(b, uid);
    if b.actors[uid].talents.has(Talent::WolfResolve) && b.actors[uid].alive() {
        let top = b.top_morale(b.actors[uid].side);
        if b.actors[uid].morale == MORALE_FLEEING {
            b.actors[uid].morale = (b.actors[uid].morale + 1).min(top);
            b.actors[uid].flee_rounds = 0;
        } else if b.actors[uid].morale != MORALE_IGNORE
            && b.actors[uid].morale < top
            && i32::from(b.actors[uid].hp) * 100 <= i32::from(b.actors[uid].hp_max) * 66
            && (b.expected_afterstate_mode || b.rng.randint(1, 100) <= 50)
        {
            super::morale::check_morale_dir(b, uid, 1, 0);
        }
    }
    // Turn-start-scoped debuffs only (Insects); Rattled (#48), Goblin/Spider/Corpse poisons (#44/#60),
    // and #21 statuses tick at `on_actor_turn_end`, while Hold Steady / Onslaught tick at `start_new_round` (#26)!
    if b.actors[uid].insects_turns > 0 {
        b.actors[uid].insects_turns -= 1;
        if b.actors[uid].insects_turns <= 0 { b.actors[uid].effects &= !EFF_INSECTS; }
    }
    if b.actors[uid].stun_turns > 0 && !b.actors[uid].is_rider_stunned_aloft() {
        b.actors[uid].stun_turns -= 1;
        if b.actors[uid].stun_turns <= 0 { b.actors[uid].effects &= !EFF_STUNNED; }
        b.actors[uid].is_turn_done = 1;
        return false;
    }
    if b.actors[uid].beast.sleep_turns > 0 {
        // Counted down before the sleeper is up, so he wakes for the last turn.
        b.actors[uid].beast.sleep_turns -= 1;
        if b.actors[uid].beast.sleep_turns == 0 {
            b.actors[uid].effects &= !EFF_SLEEPING;
        }
    }
    if b.actors[uid].is_sleeping()
        || b.actors[uid].is_swallowed()
        || (b.actors[uid].effects2 & EFF2_UC_BONE_PILE) != 0
    {
        b.actors[uid].is_turn_done = 1;
        return false;
    }
    if b.actors[uid].wait_spent == 0 {
        super::beasts::drag_captive(b, uid);
    }

    if b.actors[uid].morale == MORALE_FLEEING {
        run_away(b, uid);
        b.actors[uid].is_turn_done = 1;
        return false;
    }
    true
}

/// `ai_flee`: away from the nearest enemy as far as the action points last.
pub fn run_away(b: &mut FlatBattleState, uid: usize) {
    let nearest = |b: &FlatBattleState, tile: i16| {
        b.actors[..b.n_actors].iter()
            .filter(|o| o.alive_on_map() && o.side != b.actors[uid].side)
            .map(|o| b.map.tile_dist(tile, o.tile)).min().unwrap_or(99)
    };
    while b.actors[uid].alive_on_map() && !b.actors[uid].is_rooted() && !b.actors[uid].is_stunned() {
        let from = b.actors[uid].tile;
        let air = b.actors[uid].is_airborne();
        let mut best = None;
        for next in b.map.neighbors[from as usize] {
            if next < 0 {
                continue;
            }
            if air {
                if !super::flight::can_hover_at(b, next) {
                    continue;
                }
            } else if b.occ_actor[next as usize] >= 0 || b.map.static_blocked[next as usize] != 0 {
                continue;
            }
            let climb = b.map.levels[next as usize] - b.map.levels[from as usize];
            if climb.abs() > if air { 3 } else { 1 } {
                continue;
            }
            let away = nearest(b, next);
            if away > best.map_or(nearest(b, from), |(d, _, _)| d) {
                best = Some((away, next, climb));
            }
        }
        let Some((_, next, climb)) = best else { return };
        let (ap, fat) = if air {
            (2, 3)
        } else {
            b.step_price(&b.actors[uid],from,next,climb)
        };
        if b.actors[uid].ap < ap || b.actors[uid].move_fatigue_left() < fat {
            return;
        }
        // Struck in passing it stays where it is and tries again.
        let left = b.actors[uid].ap;
        move_actor(b, uid, next, ap, fat, 1);
        if b.actors[uid].tile != next && b.actors[uid].ap == left {
            return;
        }
    }
}

#[inline]
pub fn on_actor_turn_end(b: &mut FlatBattleState, uid: usize) {
    #[cfg(feature = "decision-trace")]
    {
        let a = &mut b.actors[uid];
        if a.wait_trace.round == b.round && a.wait_trace.resumed {
            a.wait_trace.spent |= a.ap < a.wait_trace.resume_ap;
        }
    }
    if b.active_uid == uid as i16 {
        b.active_uid = -1;
    }
    if b.actors[uid].cut_short == CutShort::Stopped && b.actors[uid].alive() {
        if b.live_root_uid as usize == uid { b.expire_live_targets(); }
        let a = &mut b.actors[uid];
        a.cut_short = CutShort::Resuming;
        a.is_turn_done = 0;
        b.push_tq(uid as u16);
        return;
    }
    let round = b.round;
    let a = &mut b.actors[uid];
    if !a.alive() || a.is_turn_done == 0 || a.turn_started == 2 {
        return;
    }
    super::elements::tick(b,uid);
    let a = &mut b.actors[uid];
    if !a.alive(){return;}
    a.turn_started = 2;
    a.zoc_pass = false;
    a.struck_at = 0;
    if a.beast.rite != 0 && u16::from(a.beast.rite_round) != round.clamp(1, 255) {
        a.beast.rite_turns = a.beast.rite_turns.saturating_sub(1);
        if a.beast.rite_turns == 0 {
            if a.beast.rite < 0 && a.beast.sac_vis_pen > 0 {
                a.vision = (a.vision + a.beast.sac_vis_pen).clamp(1, 16);
            }
            a.beast.rite = 0;
            a.beast.sac_ap_pen = 0;
            a.beast.sac_vis_pen = 0;
        }
    }
    if a.wait_spent == 0 {
        super::beasts::tick_acid(a);
        super::beasts::crush_captive(b, uid);
    }
    super::beasts::share_mind(b, uid);
    let a = &mut b.actors[uid];
    a.stood_still = a.tiles_moved == 0;
    if (a.perks & PERK_DECISIVE) != 0 && a.wait_spent == 0 {
        a.decisive_stacks = (a.decisive_stacks + 1).min(3);
    }
    // Gen 88 Round 5.2: `perk.rf_unstoppable` evaluates against current turn's `dynamic_ap_max() / 2`,
    // then `effects.bgp_frenzy` clears its turn-scoped `+2` AP bonus (`ApplyNow = false`),
    // and `perk.rf_vigilant` carries over half of unused AP onto the unbaked base `ap_max`.
    if (a.perks2 & PERK2_UNSTOPPABLE) != 0 {
        let half_ap = a.dynamic_ap_max() / 2;
        if a.ap > half_ap
            || a.is_stunned()
            || a.is_rooted()
            || a.stagger_turns > 0
            || (a.effects & EFF_STAGGERED) != 0
            || a.morale == MORALE_FLEEING
        {
            a.unstoppable_stacks = 0;
        } else if a.unstoppable_gaining != 0 {
            a.unstoppable_stacks = a.unstoppable_stacks.saturating_add(1).min(5);
        }
        a.unstoppable_gaining = 0;
    }
    a.frenzy_ap_bonus = 0;
    a.inspiring_ap_bonus = 0;
    // Reforged `perk.rf_vigilant`: carry over half of unused AP to next turn (uncapped in live Reforged!)
    a.vigilant_ap_bonus = if (a.perks2 & PERK2_VIGILANT) != 0 {
        (a.ap / 2).clamp(0, 30) as i8
    } else {
        0
    };
    // Reforged `perk.rf_en_garde`: auto-activates free Riposte on turn end when holding a Riposte sword
    // with >= 15 remaining fatigue (or Meisterhau stance).
    if (a.perks2 & PERK2_EN_GARDE) != 0
        && a.has_zoc()
        && a.disarm_turns == 0
        && ((a.flags2 & FL2_HAS_SWORD_WEP) != 0 || (a.flags2 & FL2_HAS_SPEAR_WEP) == 0)
        && (!a.uses_fatigue() || (a.fat_max - a.fat) >= 15 || a.sm_stance == 3)
    {
        if a.skills & SK_RIPOSTE != 0 {
            a.effects |= EFF_RIPOSTE;
        } else if a.flags2 & FL2_HAS_SWORD_WEP != 0 {
            a.en_garde_rebuke = true;
        }
    }
    a.va_tiles = 0;
    // Gen 88 (#27 & Round 5 #65/#72-#77/#82/A5 & Round 6 #91/#93/#95): Clear turn-end buffs, stances, and dynamic perk states
    a.effects &= !(EFF_BETWEEN_THE_EYES | EFF_CHEAP_TRICK | EFF_SPRINT);
    a.effects2 &= !(EFF2_BESTIAL_VIGOR | EFF2_TAUNTED | EFF2_WORN_DOWN | EFF2_UC_CONSUME_PRIMED);
    // Round 14 (#151): Jade Guard decrements at turn end (2-turn merged ward survives first turn-end!).
    if a.jade_guard_turns > 0 {
        a.jade_guard_turns -= 1;
        if a.jade_guard_turns <= 0 {
            a.effects2 &= !EFF2_PALE_JADE_GUARD;
        }
    } else if (a.effects2 & EFF2_PALE_JADE_GUARD) != 0 {
        a.effects2 &= !EFF2_PALE_JADE_GUARD;
    }
    a.taunted_by_uid = -1;
    a.taunt_def_pen = 0;
    a.duo_atk_mask = 0;
    a.duo_def_mask = 0;
    a.combo_active = 0;
    a.double_strike_active = 0;
    a.deep_cuts_target_uid = -1;
    a.last_rot_partner_uid = -1;
    a.retribution_stacks = 0;
    a.hip_shooter_cnt = 0;
    a.opp_primed = 0;
    a.opp_turns_rem = a.opp_turns_rem.saturating_sub(1);
    if (a.perks2 & PERK2_BATTLE_FERVOR) != 0 {
        if a.morale != MORALE_CONFIDENT {
            a.battle_fervor_stacks = 0;
        } else if a.battle_fervor_stacks > 0 && a.bfv_attacked_turn == 0 {
            a.battle_fervor_stacks -= 1;
        }
    }
    if a.shellshocked_turns > 0 {
        a.shellshocked_turns -= 1;
        if a.shellshocked_turns <= 0 {
            a.effects2 &= !EFF2_SHELLSHOCKED;
        }
    }
    // Gen 88 (#42): Feint Guard ends on beast's turn end; Feint Haste ends on caster's turn end in a LATER round!
    a.effects2 &= !EFF2_FEINT_GUARD;
    if (a.effects2 & EFF2_FEINT_HASTE) != 0 && b.round > a.feint_haste_round {
        a.effects2 &= !EFF2_FEINT_HASTE;
        a.feint_haste_round = 0;
    }
    // Gen 88 (#21 & #35): Unified turn-end decrements matching real mod scripts!
    if a.kf_turns > 0 { a.kf_turns -= 1; }
    if a.possessed_turns > 0 {
        a.possessed_turns -= 1;
        if a.possessed_turns <= 0 {
            a.effects &= !EFF_POSSESSED;
            a.possess_will = 0;
            a.possessor = -1;
        }
    }
    if a.infusion_turns > 0 {
        a.infusion_turns -= 1;
        if a.infusion_turns <= 0 { a.effects &= !EFF_INFUSED; }
    }
    if a.curse_turns > 0 {
        a.curse_turns -= 1;
        if a.curse_turns <= 0 {
            a.effects &= !EFF_CURSED;
            a.curse_decay = 0;
        }
    }
    if a.knee_arrow_turns > 0 {
        a.knee_arrow_turns -= 1;
        if a.knee_arrow_turns <= 0 { a.effects &= !EFF_KNEE_ARROW; }
    }
    if a.undead_poison_turns > 0 {
        a.undead_poison_turns -= 1;
        if a.undead_poison_turns <= 0 { a.effects &= !EFF_UNDEAD_POISON; }
    }
    if a.corpse_poison_turns > 0 {
        a.corpse_poison_turns -= 1;
        if a.corpse_poison_turns <= 0 { a.effects2 &= !EFF2_PALE_CORPSE_POISON; }
    }
    // Gen 88 (#60): Goblin poison decrements at turn end (NO 5 HP DoT!)
    if a.poison_turns > 0 {
        a.poison_turns -= 1;
        if a.poison_turns <= 0 { a.effects &= !EFF_POISONED; }
    }
    // Gen 88 (#48): `effects.rf_rattled` expires at target's turn END (persists through target's entire turn!)
    if a.rattled_turns > 0 {
        a.rattled_turns -= 1;
        if a.rattled_turns <= 0 { a.effects &= !EFF_RATTLED; }
    } else if (a.effects & EFF_RATTLED) != 0 {
        a.effects &= !EFF_RATTLED;
    }
    if a.daze_turns > 0 {
        a.daze_turns -= 1;
        if a.daze_turns <= 0 { a.undaze(); }
    }
    if a.stagger_turns > 0 {
        a.stagger_turns -= 1;
        if a.stagger_turns <= 0 { a.effects &= !EFF_STAGGERED; }
    }
    if (a.effects & EFF_DEEP_IMPACT) != 0 {
        a.effects &= !EFF_DEEP_IMPACT;
        a.deep_impact_pct = 100;
    }
    a.pale.phase_turns = a.pale.phase_turns.saturating_sub(1);
    a.pale.numb_turns = a.pale.numb_turns.saturating_sub(1);
    super::soul::expire_effects(a);
    a.soul.blind_turns = a.soul.blind_turns.saturating_sub(1);
    super::talents::turn_end(a, round);
    if a.prey_turns > 0 {
        a.prey_turns -= 1;
        if a.prey_turns == 0 {
            a.effects &= !EFF_PALE_PREY;
        }
    }
    if a.weaken_turns > 0 {
        a.weaken_turns -= 1;
        if a.weaken_turns == 0 {
            a.weaken_penalty = 0;
        }
    }
    // Round 14 (#150): Corpse Shot mark ticks at turn end.
    if a.doom_mark_turns > 0 {
        a.doom_mark_turns -= 1;
    }
    // Round 14 (#153-#161): Crusader non-DoT buffs/debuffs tick at turn end.
    if a.crus_light_shield_turns > 0 {
        a.crus_light_shield_turns -= 1;
        if a.crus_light_shield_turns==0 {a.elem.light=false;}
    }
    if a.crus_blessed_turns > 0 {
        a.crus_blessed_turns -= 1;
        if a.crus_blessed_turns == 0 {
            a.crus_blessed_msk_bonus = 0;
        }
    }
    if a.crus_prayer_turns > 0 {
        a.crus_prayer_turns -= 1;
    }
    if a.crus_zeal_turns > 0 {
        a.crus_zeal_turns -= 1;
    }
    if a.crus_fervor_turns > 0 {
        a.crus_fervor_turns -= 1;
    }
    if a.crus_indicted_turns > 0 {
        a.crus_indicted_turns -= 1;
        if a.crus_indicted_turns == 0 {
            a.effects &= !EFF_CRUS_INDICTED;
        }
    }
    if a.rf_dazed_turns > 0 {
        a.rf_dazed_turns -= 1;
    }
    // Gen 88 (#28): On turn end, clear carried-over Tempo stacks only; mark this turn's fresh stacks to carry over!
    if a.tempo_carry_over != 0 {
        a.tempo_stacks = 0;
        a.tempo_carry_over = 0;
    } else if a.tempo_stacks > 0 {
        a.tempo_carry_over = 1;
    }
    a.tempo_ap_bonus = 0;
    a.tempo_fat_stacks = 0;
    super::flight::on_turn_end_flight(b, uid);
    let a = &mut b.actors[uid];
    a.hit_enemies_mask = 0;
    a.exploit_mask = 0;
    a.clear_gain_ground_tiles();
    a.passing_step_ready = 0;
    a.effects &= !EFF_TAKE_AIM;
    a.overwhelm_stacks = 0;
    a.recover_from_withering();
    if a.distracted_turns > 0 {
        a.distracted_turns -= 1;
        if a.distracted_turns <= 0 {
            a.effects &= !EFF_DISTRACTED;
        }
    } else {
        a.effects &= !EFF_DISTRACTED;
    }
    if a.disarm_turns > 0 {
        a.disarm_turns -= 1;
    }
    // Gen 88 (#53): Shield Sergeant also auto-grants Shieldwall on turn end if adjacent & |Δlevel| <= 1!
    if b.actors[uid].alive()
        && !b.actors[uid].is_airborne()
        && b.actors[uid].has_shield()
        && (b.actors[uid].skills & SK_SHIELDWALL) != 0
        && (b.actors[uid].effects & EFF_SHIELDWALL) == 0
        && !b.actors[uid].is_stunned()
        && b.actors[uid].morale != MORALE_FLEEING
        && b.actors[uid].tile >= 0
    {
        let self_sgt = (b.actors[uid].perks & PERK_SHIELD_SERGEANT) != 0;
        let tu = b.actors[uid].tile as usize;
        let my_lvl = b.map.levels[tu];
        for d in 0..6 {
            let nb = b.map.neighbors[tu][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - my_lvl).abs() <= 1 {
                let ou = b.occ_actor[nb as usize] as usize;
                if b.actors[ou].alive()
                    && !b.actors[ou].is_airborne()
                    && b.actors[ou].side == b.actors[uid].side
                    && b.actors[ou].faction == b.actors[uid].faction
                    && b.actors[ou].has_shield()
                    && (b.actors[ou].skills & SK_SHIELDWALL) != 0
                {
                    if self_sgt || (b.actors[ou].perks & PERK_SHIELD_SERGEANT) != 0 {
                        b.actors[uid].effects |= EFF_SHIELDWALL;
                        break;
                    }
                }
            }
        }
    }
    // Gen 88 (#32): Reforged Bleeding ticks once per round at turn end (if not already ticked on Wait!)
    if !tick_rf_bleeding_once(b, uid) {
        return;
    }
    // Round 14 (#153/#154/#161): Sanctify Burn (12 direct EOT) & Baptism Burn (20 direct EOT) tick at turn end.
    if b.actors[uid].alive() && b.actors[uid].crus_sanctified_turns > 0 {
        b.actors[uid].crus_sanctified_turns -= 1;
        if b.actors[uid].elem.enabled() {
            super::elements::deal(b,None,uid,HOLY,12.0,0,super::elements::Mode::Periodic,false,false,false,b.skill_exec_seq);
        } else {
            apply_unowned_damage(b, uid, super::mount::tick_damage(b, uid, 12));
        }
        if !b.actors[uid].alive() {
            return;
        }
    }
    if b.actors[uid].alive() && b.actors[uid].crus_baptism_burn_turns > 0 {
        b.actors[uid].crus_baptism_burn_turns -= 1;
        if b.actors[uid].elem.enabled() {
            super::elements::deal(b,None,uid,HOLY,10.0,0,super::elements::Mode::Periodic,false,false,false,b.skill_exec_seq);
        } else {
            apply_unowned_damage(b, uid, super::mount::tick_damage(b, uid, 20));
        }
        if !b.actors[uid].alive() {
            return;
        }
    }
    // Gen 88 (#60): Vanilla Spider Poison ticks once per round (Wait or TurnEnd), then decrements TurnsLeft at turn end!
    if !tick_spider_poison_once(b, uid) {
        return;
    }
    if b.actors[uid].spider_poison_turns > 0 {
        b.actors[uid].spider_poison_turns -= 1;
        if b.actors[uid].spider_poison_turns <= 0 {
            b.actors[uid].spider_poison_stacks = 0;
            b.actors[uid].spider_poison_unticked = 0;
            b.actors[uid].effects2 &= !EFF2_SPIDER_POISON;
        }
    }
    // Gen 88 (#66): `effects.rf_sanguine_curse` drains 10 direct HP & heals living caster by 10 at victim turn end!
    if b.actors[uid].sanguine_turns > 0 {
        let cu = b.actors[uid].sanguine_caster_uid;
        if cu >= 0 && (cu as usize) < b.n_actors && b.actors[cu as usize].alive() {
            let cu_u = cu as usize;
            let recv_m = super::talents::plain_received_mult(&b.actors[uid]);
            let dmg = (10.0 * recv_m).floor().max(1.0) as i16;
            apply_direct_hp_damage(b, cu_u, uid, dmg);
            b.actors[cu_u].heal_hp_uc_aware(10);
            if !b.actors[uid].alive() {
                return;
            }
        }
        b.actors[uid].sanguine_turns -= 1;
        if b.actors[uid].sanguine_turns <= 0 {
            clear_sanguine_curse_link(b, uid);
        }
    }
    // Gen 89 (#126): UC Skeleton corpse absorption (`round(fat_max * 0.05 * n)`) & UC Mummy wraps/shrouds turn-end restore
    if b.actors[uid].alive()
        && b.actors[uid].is_uc_deathless()
        && (b.actors[uid].effects2 & EFF2_UC_BONE_PILE) == 0
    {
        if b.actors[uid].uc_form == 1 && b.actors[uid].tile >= 0 {
            let tu = b.actors[uid].tile as usize;
            let mut n_corpses = 0i32;
            if tu < b.map.n_tiles && (b.corpse_tile[tu] & CORPSE_PRESENT) != 0 {
                n_corpses += 1;
            }
            if tu < b.map.n_tiles {
                for d in 0..6 {
                    let nb = b.map.neighbors[tu][d];
                    if nb >= 0 && (nb as usize) < b.map.n_tiles && (b.corpse_tile[nb as usize] & CORPSE_PRESENT) != 0 {
                        n_corpses += 1;
                    }
                }
            }
            if n_corpses > 0 {
                let heal = ((b.actors[uid].fat_max as f32) * 0.05 * (n_corpses as f32)).round() as i16;
                b.actors[uid].heal_hp_uc_aware(heal);
            }
        } else if b.actors[uid].uc_form == 2 {
            let in_shrouds = (b.actors[uid].effects2 & EFF2_UC_FUNERAL_SHROUDS) != 0;
            if b.actors[uid].uc_attacked_this_turn == 0 {
                b.actors[uid].restore_uc_mummy_shell(0.10);
            } else if in_shrouds {
                b.actors[uid].restore_uc_mummy_shell(0.05);
            }
            if in_shrouds {
                let skipped = b.actors[uid].ap >= b.actors[uid].dynamic_ap_max();
                let pct = if skipped { 0.15 } else { 0.05 };
                let heal = ((b.actors[uid].fat_max as f32) * pct).round() as i16;
                b.actors[uid].heal_hp_uc_aware(heal);
            }
        }
    }
    // Gen 89 (#126): `perk.uc_grave_cold` aura damage at living actor's turn end (5% max HP, clamped 1..=15)
    if b.actors[uid].alive() && !b.actors[uid].is_undead() && b.actors[uid].tile >= 0 {
        let tu = b.actors[uid].tile as usize;
        if tu < b.map.n_tiles {
            let my_side = b.actors[uid].side;
            let my_air = b.actors[uid].is_airborne();
            let mut src_u: Option<usize> = None;
            for d in 0..6 {
                let nb = b.map.neighbors[tu][d];
                if nb >= 0 && (nb as usize) < b.map.n_tiles && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if ou < b.n_actors && b.actors[ou].alive() {
                        let oa = &b.actors[ou];
                        if oa.is_airborne() == my_air
                            && (oa.uc_perks & UCPERK_GRAVE_COLD) != 0
                            && (oa.effects2 & EFF2_UC_BONE_PILE) == 0
                            && (oa.side != my_side || (oa.uc_perks & UCPERK_ROT_RESTRAINT) == 0)
                        {
                            src_u = Some(ou);
                            break;
                        }
                    }
                }
            }
            if let Some(ou) = src_u {
                let dmg = ((b.actors[uid].hp_max as f32) * 0.05).round().clamp(1.0, 15.0) as i16;
                apply_direct_hp_damage(b, ou, uid, dmg);
                if !b.actors[uid].alive() {
                    return;
                }
            }
        }
    }
    super::talents::endure_draugr(b, uid);
    if !b.actors[uid].alive() {
        return;
    }
    // Gen 89 (#126): `effects.uc_on_the_edge` kills unbandaged actor at turn end (Nine Lives may save, never re-triggers Deferred Death)
    if b.actors[uid].alive() && (b.actors[uid].effects2 & EFF2_UC_ON_THE_EDGE) != 0 {
        b.actors[uid].effects2 &= !EFF2_UC_ON_THE_EDGE;
        let lethal = b.actors[uid].hp.saturating_add(1000);
        b.actors[uid].apply_hp_damage_uc_aware(lethal);
        if !trigger_nine_lives_if_eligible(b, uid) && b.actors[uid].hp <= 0 {
            on_actor_killed(b, None, uid, false);
            return;
        }
    }
    // Gen 88 (#36): Ground fire tile deals burn damage at turn end to non-fire-immune actors!
    b.actors[uid].front_turn_end();
    super::uc_cloud::end_turn(b, uid);
    apply_fire_tile_damage(b, uid);
    if b.actors[uid].alive() && !super::mount::on_turn_end(b, uid) {
        return;
    }
    b.refresh_dynamic_auras();
}

#[inline]
pub fn wait_actor_turn(b: &mut FlatBattleState, uid: usize) {
    if b.live_root_uid as usize == uid { b.expire_live_targets(); }
    b.actors[uid].talents.haunted = 0;
    b.actors[uid].break_rhythm();
    if b.active_uid == uid as i16 {
        b.active_uid = -1;
    }
    if b.actors[uid].wait_spent != 0 {
        b.actors[uid].is_turn_done = 1;
        return;
    }
    b.actors[uid].va_tiles = 0;
    b.actors[uid].wait_spent = 1;
    super::elements::tick(b,uid);
    if !b.actors[uid].alive(){return;}
    super::beasts::tick_acid(&mut b.actors[uid]);
    super::beasts::crush_captive(b, uid);
    super::beasts::share_mind(b, uid);
    b.actors[uid].waited_last_round = 1;
    b.actors[uid].fangs_ready = b.actors[uid].fangs_eligible;
    b.actors[uid].decisive_stacks = 0;
    b.actors[uid].hit_enemies_mask = 0;
    b.actors[uid].exploit_mask = 0;
    // Gen 88 (#27 & Round 5 #73/#74/#77): Wait clears Between the Eyes, Cheap Trick, Sprint, Combo, Double Strike, Opportunist IsPrimed
    b.actors[uid].effects &= !(EFF_BETWEEN_THE_EYES | EFF_CHEAP_TRICK | EFF_SPRINT);
    b.actors[uid].combo_active = 0;
    b.actors[uid].double_strike_active = 0;
    b.actors[uid].opp_primed = 0;
    b.actors[uid].faf_spent = 1;
    b.actors[uid].deep_cuts_target_uid = -1;
    b.actors[uid].last_rot_partner_uid = -1;
    b.actors[uid].unstoppable_stacks = 0;
    b.actors[uid].unstoppable_gaining = 0;
    // Gen 88 (#28): Wait clears ONLY carried-over Tempo stacks, keeping this turn's newly gained stacks!
    if b.actors[uid].tempo_carry_over != 0 {
        b.actors[uid].tempo_stacks = 0;
        b.actors[uid].tempo_carry_over = 0;
    }
    // Gen 88 (#39): Wait clears Gain Ground tiles & Passing Step ready
    b.actors[uid].clear_gain_ground_tiles();
    b.actors[uid].passing_step_ready = 0;
    // Gen 88 (#32 & #60): Reforged Bleeding & Vanilla Spider Poison tick once on Wait (skipped on later TurnEnd in same round!)
    if !tick_rf_bleeding_once(b, uid) {
        return;
    }
    if !tick_spider_poison_once(b, uid) || !super::mount::tick_statuses(b, uid) {
        return;
    }
    // Reforged `perk_rf_second_wind.nut`: Waiting recovers AP up to `min(4, max_ap)`.
    if (b.actors[uid].perks & PERK_SECOND_WIND) != 0 {
        let target_ap = 4i16.min(b.actors[uid].dynamic_ap_max());
        if b.actors[uid].ap < target_ap {
            b.actors[uid].ap = target_ap;
        }
    }
    b.push_tq(uid as u16);
}

/// Start a new round, process scheduled undead self-resurrections, and sort living actors descending by TurnOrderInitiative.
pub fn start_new_round(b: &mut FlatBattleState) {
    b.expire_live_targets();
    b.round += 1;
    if b.field.active {b.field.mud.retain(|&(_,end)|end>b.round);}
    b.active_uid = -1;
    b.cavalry_round = CavalryRound::default();
    for a in &mut b.actors[..b.n_actors] {
        a.fangs_ready = false;
        super::elements::next_round(a);
        if b.field.active {a.front_round();}
        a.flags2 &= !FL2_PUBLIC_VIS_ROUND;
        if a.enemy_contact == EnemyContact::Revealed {
            a.enemy_contact = EnemyContact::Tracked;
        }
        a.effects2 &= !(EFF2_NECRO_SURGE | EFF2_ETERNAL_PLATE_USED);
        a.live_step_tile = -1;
        a.root_turn_started_guard = false;
        a.unhorsed = false;
        if b.round == 6 {
            a.wight_order = false;
        }
    }
    super::beasts::start_round(b);
    // Process scheduled delayed undead self-resurrections (Wiedergaenger / Zombie Knight / RF Zombie Hero)
    if b.n_self_res > 0 {
        let n_sr = (b.n_self_res as usize).min(16);
        let mut kept = [(0u16, -1i16, -1i16, 0u8); 16];
        let mut n_kept = 0usize;
        for idx in 0..n_sr {
            let entry = b.self_res[idx];
            let (due_r, tile, orig_uid, sr_flags) = entry;
            if due_r > b.round {
                kept[n_kept] = entry;
                n_kept += 1;
                continue;
            }
            let tu = tile as usize;
            let ou = orig_uid as usize;
            if tile >= 0 && tu < b.map.n_tiles && orig_uid >= 0 && ou < b.n_actors && !b.actors[ou].alive() {
                let is_hero = (b.actors[ou].flags2 & FL2_ZOMBIE_HERO) != 0;
                let has_corpse_or_hero = b.corpse_tile[tu] != 0 || (is_hero && (sr_flags & 1) != 0);
                if b.occ_actor[tu] < 0 && has_corpse_or_hero {
                    b.consume_corpse(tu);
                    b.occ_actor[tu] = orig_uid;
                    let a = &mut b.actors[ou];
                    a.flags |= FL_ALIVE;
                    a.flags2 |= FL2_HAS_SELF_RES;
                    a.tile = tile;
                    // Exact vanilla `config/character.nut:147` (`Corpse.Hitpoints = 0.45`)
                    a.hp = ((a.hp_max as f32) * 0.45).floor().max(1.0) as i16;
                    a.is_turn_done = 0;
                    a.bleed_stacks = 0;
                    a.poison_turns = 0;
                    a.undead_poison_turns = 0;
                    a.corpse_poison_turns = 0;
                    a.spider_poison_turns = 0;
                    a.spider_poison_stacks = 0;
                    a.spider_poison_unticked = 0;
                    a.effects &= !(EFF_POISONED | EFF_UNDEAD_POISON);
                    a.effects2 &= !(EFF2_PALE_CORPSE_POISON | EFF2_SPIDER_POISON);
                }
            }
        }
        b.self_res = kept;
        b.n_self_res = n_kept as u8;
    }
    crate::policy::raise_infected(b);
    b.miasma.retain_mut(|row| {
        row.1 = row.1.saturating_sub(1);
        row.1 > 0 && b.fire_tile_turns[row.0 as usize] == 0
    });
    // Gen 88 (#36): Decrement ground fire tiles at round boundary
    for ft in &mut b.fire_tile_turns[..b.map.n_tiles] {
        if *ft > 0 {
            *ft -= 1;
        }
    }
    let mut order: [(f32, u16); MAX_ACTORS] = [(0.0, 0); MAX_ACTORS];
    let mut n = 0usize;
    for i in 0..b.n_actors {
        let a = &mut b.actors[i];
        if !a.alive() || a.non_combatant() {
            continue;
        }
        // Gen 89 (#126): Revive UC Skeleton `EFF2_UC_BONE_PILE` at next round start to 50% pool
        if (a.effects2 & EFF2_UC_BONE_PILE) != 0 {
            a.effects2 &= !EFF2_UC_BONE_PILE;
            if a.is_uc_deathless() {
                a.set_uc_pool_pct(0.50);
            } else {
                a.hp = ((a.hp_max as f32) * 0.50).round().max(1.0) as i16;
            }
        }
        // Gen 88 (#26): Onslaught & Hold Steady tick at round boundary (`start_new_round`)!
        if a.onslaught_rounds > 0 {
            a.onslaught_rounds -= 1;
            if a.onslaught_rounds <= 0 {
                a.effects &= !EFF_ONSLAUGHT;
                a.perks2 &= !PERK2_ONSLAUGHT_TEMP_LB;
            }
        } else if (a.effects & EFF_ONSLAUGHT) != 0 {
            a.effects &= !EFF_ONSLAUGHT;
            a.perks2 &= !PERK2_ONSLAUGHT_TEMP_LB;
        }
        if a.hold_steady_turns > 0 {
            a.hold_steady_turns -= 1;
            if a.hold_steady_turns <= 0 {
                a.effects &= !EFF_HOLD_STEADY;
            }
        } else if (a.effects & EFF_HOLD_STEADY) != 0 {
            a.effects &= !EFF_HOLD_STEADY;
        }
        if a.ap_max==0 {a.ap=0;a.is_turn_done=1;continue;}
        a.is_turn_done = 0;
        a.wait_spent = 0;
        a.overwhelm_stacks = 0;
        a.cut_short = CutShort::No;
        a.mount.start_round();
        a.turn_started = 0;
        a.pale.shaken_stacks = 0;
        a.effects &= !EFF_RF_COMMANDED;
        if a.crus_turns > 0 {
            a.crus_turns -= 1;
            if a.crus_turns == 0 {
                if a.crus_indicted_turns == 0 {
                    a.effects &= !EFF_CRUS_INDICTED;
                }
                a.effects &= !EFF_CRUS_WARD;
            }
        }
        let extra = if b.round <= 2 && (a.flags & FL_IS_ARMORED_UNHOLD) != 0 { 40.0 } else { 0.0 };
        let eff_i = a.next_order(a.fat, false, extra);
        a.tier_last_next = false;
        a.waited_last_round = 0;
        let tie = b.rng.next_f32() * 0.01;
        order[n] = (eff_i + tie, i as u16);
        n += 1;
    }
    order[..n].sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal));
    b.tq_head = 0;
    b.tq_tail = 0;
    for item in &order[..n] {
        b.push_tq(item.1);
    }
    b.refresh_dynamic_auras();
    crate::policy::refresh_public_focus_blackboard(b);
}
