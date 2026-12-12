//! Exact Battle Brothers + Reforged 0.9.3 + Pale Sovereign combat physics & Hard Constraints.

use crate::hex::{adj_phalanx_allies, adj_shieldwall_allies, surrounded_count, zoc_count_at};
use crate::state::*;

#[derive(Copy, Clone, Debug)]
pub struct AttackProfile {
    pub is_ranged: bool,
    pub is_aoe: bool,
    pub is_stun: bool,
    pub is_disarm: bool,
    pub is_decap: bool,
    pub is_knockback: bool,
    pub is_repel: bool,
    pub is_pummel: bool,
    pub is_puncture: bool,
    pub is_hook: bool,
    pub is_aimed: bool,
    pub is_spider_bite: bool,
    pub is_hyena_bite: bool,
    pub is_knee_arrow: bool,
    pub is_shield_bash: bool,
    pub is_soul_strike: bool,
    pub is_corpse_shot: bool,
    pub is_handgonne: bool,
    pub is_free_counter: bool,
    pub is_crush_armor: bool,
    pub is_lash: bool,
    pub is_gash: bool,
    pub is_gouge: bool,
    pub is_devastating: bool,
    pub is_lunge: bool,
    pub is_split_man: bool,
    pub sec_flags: u16,
    pub ghost_touch: bool,
    pub nether_step: bool,
    pub later_hit: bool,
    pub cascade: bool,
    pub is_whirl_extra: bool,
    pub is_follow_up: bool,
    pub no_hitchance: bool,
    pub dmg_meta: u8,
    pub ap_cost: i16,
    pub fat_cost: i16,
    pub fat_is_final: bool,
    pub min_r: i32,
    pub max_r: i32,
    pub hit_bonus: i32,
    pub dist_pen: i32,
    pub dir_mult: f32,
    pub arm_mult: f32,
    pub dmg_mult: f32,
    pub use_shield: bool,
}

impl AttackProfile {
    pub fn primary_of(a: &FlatActor) -> Self {
        let is_r = a.is_ranged();
        let pri_is_sm = !is_r && (a.pri_is_split_man != 0 || (!a.has_skill_slot(SSID_PRIMARY_MELEE) && a.has_skill_slot(SSID_SPLIT_MAN)));
        let pri_ssid = if is_r {
            SSID_PRIMARY_RANGED
        } else if !a.has_skill_slot(SSID_PRIMARY_MELEE) && a.has_skill_slot(SSID_SPLIT_MAN) {
            SSID_SPLIT_MAN
        } else {
            SSID_PRIMARY_MELEE
        };
        let (mut ap_c, mut fat_c) = a.slot_ap_fat(pri_ssid, a.pri_ap as i16, a.pri_fat as i16);
        let (min_r_v, max_r_v) = a.slot_range(pri_ssid, a.pri_min_r as i32, a.pri_max_r as i32);
        let (pri_sl, pri_dm) = match a.find_skill_slot_with_meta(pri_ssid) {
            Some((sl, dm)) => (Some(sl), dm),
            None => (None, 0),
        };
        let slot_dmg_mult = pri_sl
            .map(|sl| if sl.dmg_mult_pct > 0 { (sl.dmg_mult_pct as f32) * 0.01 } else { 1.0 })
            .unwrap_or(1.0);
        let slot_arm_mult = pri_sl
            .and_then(|sl| if sl.arm_mult_pct > 0 { Some(a.arm_mult * (sl.arm_mult_pct as f32) * 0.01) } else { None })
            .unwrap_or(a.arm_mult);
        let slot_dir_mult = pri_sl
            .and_then(|sl| if sl.dir_mult_pct > 0 { Some((sl.dir_mult_pct as f32) * 0.01) } else { None })
            .unwrap_or(a.dir_mult);
        let is_live = (a.flags2 & FL2_LIVE_SKILLS) != 0;
        // Gen 87 Pillar 1: Zero Double-Discounting for Spear Mastery & Vigorous Assault when `FL2_LIVE_SKILLS` is active!
        if !is_r && (a.perks & PERK_MAST_SPEAR) != 0 && (a.flags2 & FL2_HAS_SPEAR_WEP) != 0 {
            let max_sp_mv = if a.is_2h() { 0 } else { 1 };
            if is_live && a.live_spear_zero_baked != 0 {
                // Live slot already carries 0 AP & half fatigue; un-bake on 2nd swing or excess movement inside MCTS.
                if a.spear_mastery_spent != 0 || a.tiles_moved > max_sp_mv {
                    ap_c = (a.pri_ap as i16).max(4);
                    fat_c = (fat_c * 2).max(a.pri_fat as i16);
                }
            } else if !is_live && a.spear_mastery_spent == 0 && a.tiles_moved <= max_sp_mv {
                ap_c = 0;
                fat_c /= 2;
            }
        }
        if (!is_r || (a.flags & FL_IS_THROW) != 0) && (a.perks & PERK_VIGOROUS_ASSAULT) != 0 {
            if is_live {
                let red_root = (a.live_tiles_moved_at_root / 2) as i16;
                if a.used_skill != 0 {
                    // Vigorous Assault is consumed on first skill execution -> restore pre-VA root cost.
                    if red_root > 0 {
                        ap_c = (ap_c + red_root).min((a.pri_ap as i16).max(4));
                        let inv = (1.0 - 0.10 * (red_root as f32)).max(0.5);
                        fat_c = ((fat_c as f32) / inv).round() as i16;
                    }
                } else {
                    let red_now = (a.tiles_moved / 2) as i16;
                    let delta = red_now - red_root;
                    if delta > 0 {
                        ap_c = (ap_c - delta).max(1);
                        let m_root = (1.0 - 0.10 * (red_root as f32)).max(0.5);
                        let m_now = (1.0 - 0.10 * (red_now as f32)).max(0.5);
                        fat_c = ((fat_c as f32) * (m_now / m_root)).floor() as i16;
                    }
                }
            } else if a.used_skill == 0 && a.tiles_moved >= 2 {
                let red = (a.tiles_moved / 2) as i16;
                ap_c = (ap_c - red).max(1);
                fat_c = ((fat_c as f32) * (1.0 - 0.10 * (red as f32)).max(0.5)).floor() as i16;
            }
        }
        Self {
            is_ranged: is_r,
            is_aoe: false,
            is_stun: false,
            is_disarm: false,
            is_decap: false,
            is_knockback: false,
            is_repel: false,
            is_pummel: false,
            is_puncture: false,
            is_hook: false,
            is_aimed: false,
            is_spider_bite: (a.skills & SK_SPIDER_BITE) != 0,
            is_hyena_bite: (a.skills & SK_HYENA_BITE) != 0,
            is_knee_arrow: false,
            is_shield_bash: false,
            is_soul_strike: false,
            is_corpse_shot: false,
            is_handgonne: false,
            is_free_counter: false,
            is_crush_armor: false,
            is_lash: false,
            is_gash: false,
            is_gouge: false,
            is_devastating: false,
            is_lunge: false,
            is_split_man: pri_is_sm,
            sec_flags: pri_sl.map(|s| s.sec_flags16()).unwrap_or(0),
            ghost_touch: false,
            nether_step: false,
            later_hit: false,
            cascade: a.pri_is_cascade,
            is_whirl_extra: false,
            is_follow_up: false,
            no_hitchance: (pri_dm & SDMG_NO_HITCHANCE) != 0,
            dmg_meta: pri_dm,
            ap_cost: ap_c,
            fat_cost: fat_c,
            fat_is_final: true,
            min_r: min_r_v,
            max_r: max_r_v,
            hit_bonus: a.pri_hit_b as i32,
            dist_pen: a.pri_dist_pen as i32,
            dir_mult: slot_dir_mult,
            arm_mult: slot_arm_mult,
            dmg_mult: slot_dmg_mult,
            use_shield: a.pri_use_sh != 0,
        }
    }

    /// Universal secondary single-target attack profile (`SSID_SECONDARY_ATTACK` or paired `SSID_SPLIT_MAN`),
    /// driven dynamically by `SkillSlot` cost, range, hit bonus, dmg/armor/direct multipliers, and `SEC_FL_*` flags.
    pub fn secondary_of(a: &FlatActor) -> Option<Self> {
        let (sl, sec_dm) = a.secondary_attack_slot_with_meta()?;
        let mut p = Self::primary_of(a);
        let is_r = (sl.flags & SSLOT_FL_RANGED) != 0;
        let sf = sl.sec_flags16();
        p.is_ranged = is_r;
        p.is_aoe = false;
        p.is_split_man = sl.ssid == SSID_SPLIT_MAN;
        p.sec_flags = sf;
        p.dmg_meta = sec_dm;
        p.no_hitchance = (sec_dm & SDMG_NO_HITCHANCE) != 0;
        p.is_crush_armor = (sf & SEC_FL_MIN10_ARMOR_ONLY) != 0;
        p.is_lash = (sf & SEC_FL_FORCE_HEAD) != 0;
        p.is_gash = (sf & SEC_FL_BLEED_GASH) != 0;
        p.is_gouge = (sf & SEC_FL_GOUGE) != 0;
        p.is_devastating = (sf & SEC_FL_DEVASTATING_BLOW) != 0;
        p.is_lunge = (sf & SEC_FL_LUNGE) != 0;
        p.cascade = (sf & SEC_FL_CASCADE_3HIT) != 0;
        p.fat_is_final = true;

        let (mut ap_c, mut fat_c) = a.slot_ap_fat(sl.ssid, sl.ap_cost as i16, sl.fat_cost as i16);
        let is_live = (a.flags2 & FL2_LIVE_SKILLS) != 0;
        if (!is_r || (a.flags & FL_IS_THROW) != 0) && (a.perks & PERK_VIGOROUS_ASSAULT) != 0 {
            if is_live {
                let red_root = (a.live_tiles_moved_at_root / 2) as i16;
                if a.used_skill != 0 && red_root > 0 {
                    ap_c = (ap_c + red_root).min((sl.ap_cost as i16).max(4) + red_root);
                    let inv = (1.0 - 0.10 * (red_root as f32)).max(0.5);
                    fat_c = ((fat_c as f32) / inv).round() as i16;
                } else if a.used_skill == 0 {
                    let red_now = (a.tiles_moved / 2) as i16;
                    let delta = red_now - red_root;
                    if delta > 0 {
                        ap_c = (ap_c - delta).max(1);
                        let m_root = (1.0 - 0.10 * (red_root as f32)).max(0.5);
                        let m_now = (1.0 - 0.10 * (red_now as f32)).max(0.5);
                        fat_c = ((fat_c as f32) * (m_now / m_root)).floor() as i16;
                    }
                }
            } else if a.used_skill == 0 && a.tiles_moved >= 2 {
                let red = (a.tiles_moved / 2) as i16;
                ap_c = (ap_c - red).max(1);
                fat_c = ((fat_c as f32) * (1.0 - 0.10 * (red as f32)).max(0.5)).floor() as i16;
            }
        }
        let (min_r_v, max_r_v) = a.slot_range(sl.ssid, sl.min_r as i32, sl.max_r as i32);
        p.ap_cost = ap_c;
        p.fat_cost = fat_c;
        p.min_r = min_r_v;
        p.max_r = max_r_v;
        p.hit_bonus = sl.hit_bonus as i32;
        if p.is_gash && !p.is_gouge && p.hit_bonus == 0 {
            p.hit_bonus = 5;
        }
        p.dmg_mult = if p.is_lunge {
            (a.stat_initiative() / 87.5).clamp(0.35, 2.0)
        } else if sl.dmg_mult_pct > 0 {
            (sl.dmg_mult_pct as f32) * 0.01
        } else if p.is_devastating {
            1.40
        } else {
            1.0
        };
        p.arm_mult = if sl.arm_mult_pct > 0 {
            a.arm_mult * (sl.arm_mult_pct as f32) * 0.01
        } else if p.is_crush_armor {
            a.arm_mult * 2.0
        } else {
            a.arm_mult
        };
        p.dir_mult = if sl.dir_mult_pct > 0 {
            (sl.dir_mult_pct as f32) * 0.01
        } else if p.is_devastating {
            (a.dir_mult + 0.30).min(1.0)
        } else {
            a.dir_mult
        };
        p.use_shield = if p.is_lash {
            true // Shield ignored dynamically in `calc_hitchance` unless target has EFF_SHIELDWALL!
        } else {
            (sl.flags & SSLOT_FL_IGNORE_SH) == 0
        };
        Some(p)
    }
}

#[inline]
pub fn deathblow_applies(tgt: &FlatActor) -> bool {
    tgt.daze_turns > 0
        || tgt.stun_turns > 0
        || tgt.distracted_turns > 0
        || tgt.is_rooted()
        || (tgt.effects & (EFF_DAZED | EFF_STUNNED | EFF_NET | EFF_WEB | EFF_ROOTED | EFF_DISTRACTED | EFF_SLEEPING)) != 0
}

/// Find a legal landing tile for `actives.lunge` (empty unblocked neighbor of `tgt_tile` at distance 1 from `atk_tile`,
/// with `|ΔLevel| <= 1` to both `atk_tile` and `tgt_tile`).
#[inline]
pub fn find_lunge_dest(b: &FlatBattleState, atk_tile: i16, tgt_tile: i16) -> i16 {
    if atk_tile < 0 || tgt_tile < 0 || b.map.tile_dist(atk_tile, tgt_tile) != 2 {
        return -1;
    }
    let al = b.map.levels[atk_tile as usize];
    let tl = b.map.levels[tgt_tile as usize];
    for dir in 0..6 {
        let nb = b.map.neighbors[tgt_tile as usize][dir];
        if nb >= 0
            && (nb as usize) < b.map.n_tiles
            && b.occ_actor[nb as usize] < 0
            && b.map.static_blocked[nb as usize] == 0
            && b.map.tile_dist(atk_tile, nb) == 1
        {
            let nl = b.map.levels[nb as usize];
            if (nl - al).abs() <= 1 && (nl - tl).abs() <= 1 {
                return nb;
            }
        }
    }
    -1
}

/// Find an intervening actor adjacent to `tgt_uid` strictly closer to `atk_uid` (ranged cover blocker).
/// Exempts allied units when attacker has `perk.rf_through_the_ranks` (`PERK2_THROUGH_THE_RANKS`).
#[inline]
pub fn find_ranged_cover_blocker(b: &FlatBattleState, atk_uid: usize, tgt_uid: usize) -> Option<usize> {
    let at = b.actors[atk_uid].tile;
    let tt = b.actors[tgt_uid].tile;
    if at < 0 || tt < 0 {
        return None;
    }
    let d = b.map.tile_dist(at, tt);
    if d < 2 {
        return None;
    }
    let has_ttr = (b.actors[atk_uid].perks2 & PERK2_THROUGH_THE_RANKS) != 0;
    let atk_side = b.actors[atk_uid].side;
    for dir in 0..6 {
        let nb = b.map.neighbors[tt as usize][dir];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 && b.map.tile_dist(at, nb) < d {
            let bu = b.occ_actor[nb as usize] as usize;
            if bu != atk_uid && b.actors[bu].alive() {
                if has_ttr && b.actors[bu].side == atk_side {
                    continue;
                }
                return Some(bu);
            }
        }
    }
    None
}

/// Exact Reforged 0.9.3 `actives.recover` Hard Constraint:
/// Legal iff `tiles_moved == 0 && used_skill == 0 && ap >= min(9, ap_max)` (`Wait -> Recover` allowed;
/// `Berserk / Move / Attack -> Recover` strictly forbidden!).
#[inline]
pub fn can_use_recover(a: &FlatActor) -> bool {
    if (a.skills & SK_RECOVER) == 0 || !a.uses_fatigue() {
        return false;
    }
    a.tiles_moved == 0 && a.used_skill == 0 && a.ap >= a.ap_max.min(9)
}

#[inline]
pub fn execute_recover(a: &mut FlatActor) -> bool {
    if !can_use_recover(a) {
        return false;
    }
    a.fat /= 2;
    a.ap = 0;
    a.used_skill = 1;
    a.is_turn_done = 1;
    true
}

/// Exact Reforged 0.9.3 `perk_quick_hands` AP cost:
/// 1 free swap/turn (`quick_hands_spent == 0`), NEVER Shields, NEVER 2H melee <-> 2H melee.
#[inline]
pub fn quick_hands_swap_ap(a: &FlatActor, new_is_shield: bool, new_is_2h_melee: bool) -> i16 {
    let has_qh = (a.perks & (PERK_QUICK_HANDS | PERK_HYBRIDIZATION)) != 0;
    let old_is_2h_melee = a.is_2h() && !a.is_ranged();
    let both_2h_melee = old_is_2h_melee && new_is_2h_melee;
    let need_drop_off = new_is_2h_melee && a.has_shield();
    if has_qh && a.quick_hands_spent == 0 && !new_is_shield && !both_2h_melee && !need_drop_off {
        0
    } else {
        4
    }
}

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
    let wight_delta = 2.0 * (f32::from(b.wight_adjacent_allies(tgt_uid)) - f32::from(tgt.pale.wight_adjacency_at_capture));

    let mut to_hit: f32;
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
        let mut atk_rsk = apply_pos_mult_f32(atk.effective_rsk_float(), b.actor_lone_wolf_stat_mult(atk_uid));
        if (atk.perks2 & PERK2_THROUGH_THE_RANKS) != 0 && atk.side == tgt.side {
            atk_rsk = (atk_rsk * 0.50).floor();
        }
        let atk_val = atk_rsk + rsk_add * atk.skill_mult();
        let tgt_pos_m = b.actor_swamp_stat_mult(tgt_uid) * b.actor_lone_wolf_stat_mult(tgt_uid);
        let tgt_active_def_m = (if b.actor_has_active_swamp_penalty(tgt_uid) { 0.75 } else { 1.0 })
            * (if b.actor_has_active_lone_wolf(tgt_uid) { 1.15 } else { 1.0 });
        let mut def_val = apply_pos_mult_f32(tgt.effective_rdef(adj_sw) as f32, tgt_pos_m) + wight_delta;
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
        to_hit = atk_val - def_val + ((d - prof.min_r).max(0) * dyn_hpt) as f32;
    } else {
        let mut dyn_hb = prof.hit_bonus;
        // Gen 88 (#59): Non-player-controlled `rf_sword_thrust` & `lunge` incur -20 MSk (avoid double-penalty if live slot already baked it)
        if (atk.effects2 & EFF2_NON_PLAYER_CTRL) != 0
            && (prof.is_lunge || (prof.sec_flags & SEC_FL_SWORD_THRUST) != 0)
            && dyn_hb > -15
        {
            dyn_hb -= 20;
        }
        if d == 1 && prof.max_r >= 2 && (atk.flags & FL_HAS_POLEARM_WEP) != 0 && (atk.perks & PERK_MAST_POLEARM) == 0 && !prof.is_soul_strike {
            dyn_hb -= 15;
        }
        if prof.is_soul_strike && d == 1 && (atk.perks & PERK_MAST_POLEARM) == 0 {
            dyn_hb -= 15;
        }
        if prof.is_gouge && d == 1 && (atk.perks & PERK_MAST_CLEAVER) == 0 {
            dyn_hb -= 15;
        }
        if prof.is_lash && prof.max_r >= 2 && d == 1 && (atk.perks2 & PERK2_MAST_FLAIL) == 0 && dyn_hb > -15 {
            dyn_hb -= 15;
        }
        let mut msk_add = (dyn_hb + atk.acc_add as i32) as f32;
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
        // Pale Sovereign `effects.pale_prey`: +10 MSk for undead & Chief
        if (tgt.prey_turns > 0 || (tgt.effects & EFF_PALE_PREY) != 0) && (atk.is_undead() || atk.is_chief()) {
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
        let atk_eff_reach = atk.effective_reach(adj_phalanx_allies(b, atk_uid));
        let mut tgt_eff_reach = tgt.effective_reach(adj_phalanx_allies(b, tgt_uid));
        // Gen 88 (#45): `perk.rf_sweeping_strikes` grants an additional +3 Reach (+6 total) when attacked by a swept target!
        if (tgt.effects & EFF_SWEEPING_ACTIVE) != 0
            && (tgt.sweeping_targets_mask & (1u64 << (atk_uid.min(63)))) != 0
        {
            tgt_eff_reach += 3;
        }
        // Reforged `special.rf_polearm_adjacency`: -10 MSk per adjacent lower-reach enemy for 2-tile melee weapon skills
        if prof.max_r >= 2 && atk.pri_is_wep != 0 {
            let a_lvl = b.map.levels[atk.tile as usize];
            let mut lower_adj = 0i32;
            for dir_pa in 0..6 {
                let nb_pa = b.map.neighbors[atk.tile as usize][dir_pa];
                if nb_pa >= 0 && b.occ_actor[nb_pa as usize] >= 0 && (b.map.levels[nb_pa as usize] - a_lvl).abs() <= 1 {
                    let eu_pa = b.occ_actor[nb_pa as usize] as usize;
                    let ea_pa = &b.actors[eu_pa];
                    if ea_pa.alive() && ea_pa.side != atk.side && ea_pa.has_zoc() {
                        let er = ea_pa.effective_reach(adj_phalanx_allies(b, eu_pa));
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
        let atk_pos_m = b.actor_swamp_stat_mult(atk_uid) * b.actor_lone_wolf_stat_mult(atk_uid);
        let atk_msk = apply_pos_mult_f32(atk.effective_msk_float(), atk_pos_m);
        let atk_val = atk_msk + msk_add * atk.skill_mult();
        let tgt_pos_m = b.actor_swamp_stat_mult(tgt_uid) * b.actor_lone_wolf_stat_mult(tgt_uid);
        let tgt_active_def_m = (if b.actor_has_active_swamp_penalty(tgt_uid) { 0.75 } else { 1.0 })
            * (if b.actor_has_active_lone_wolf(tgt_uid) { 1.15 } else { 1.0 });
        let mut def_val = apply_pos_mult_f32(tgt.effective_mdef(adj_sw) as f32, tgt_pos_m) + f32::from(ghost_soul_fear_count(b, tgt_uid)) * 2.0 + wight_delta;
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
    }
    if lvl_diff < 0 {
        to_hit += 10.0;
    } else if lvl_diff > 0 {
        to_hit -= 10.0 * (lvl_diff as f32);
    }
    (to_hit + 1e-6).floor().clamp(5.0, 95.0) as i32
}

/// Exact Reforged `onDamageReceived` (Armor + HP resolution) matching `engine.py:calc_hit_damage_received`.
#[inline]
pub fn calc_hit_damage_received(
    tgt: &FlatActor,
    atk: &FlatActor,
    prof: &AttackProfile,
    is_head: bool,
    raw_reg: f32,
    raw_arm: f32,
    dir_frac: f32,
) -> (i32, i32) {
    calc_hit_damage_received_opts(tgt, atk, prof, is_head, raw_reg, raw_arm, dir_frac, true)
}

#[inline]
fn calc_hit_damage_received_opts(
    tgt: &FlatActor,
    atk: &FlatActor,
    prof: &AttackProfile,
    is_head: bool,
    raw_reg: f32,
    raw_arm: f32,
    dir_frac: f32,
    apply_head_mult: bool,
) -> (i32, i32) {
    let cur_arm = if is_head { tgt.head_arm } else { tgt.body_arm } as f32;
    let arm_tot = (tgt.body_arm + tgt.head_arm) as f32;

    let mut ob_tot = 1.0f32;
    let mut ob_reg = 1.0f32;
    let mut ob_arm = 1.0f32;
    let mut ob_dir = 1.0f32;

    if (tgt.perks & PERK_BATTLE_FORGED) != 0 {
        ob_arm *= (1.0 - 0.0005 * arm_tot).max(0.0);
    }
    if (tgt.perks & PERK_NIMBLE) != 0 {
        ob_reg *= tgt.nimble_hp;
        ob_arm *= tgt.nimble_arm;
    }
    if (tgt.perks & PERK_POISE) != 0 {
        ob_reg *= tgt.poise_hp;
        ob_arm *= tgt.poise_arm;
    }
    if (tgt.flags & FL_SKELETON) != 0 && !prof.is_handgonne {
        if prof.is_ranged {
            if (atk.flags & FL_IS_THROW) == 0 {
                ob_reg *= 0.15; // Arrows / bolts / slings vs Ancient Skeletons
            } else if atk.pri_is_pierce != 0 {
                ob_reg *= 0.25; // Javelins vs Ancient Skeletons (throwing axes bypass!)
            }
        } else if atk.pri_is_pierce != 0 {
            ob_reg *= 0.50; // Spears / pikes / daggers vs Ancient Skeletons
        }
    }
    if ((tgt.perks & PERK_SOFTEN_BLOWS) != 0 || (tgt.effects & EFF_SOFTEN_QUIRK) != 0)
        && tgt.soften_blows_used == 0
        && !tgt.is_stunned()
        && tgt.morale != MORALE_FLEEING
        && atk.uid != tgt.uid
    {
        ob_tot *= 0.75;
    }
    if (tgt.effects & EFF_UNYIELDING) != 0 && tgt.hp_pct() < 0.5 {
        ob_tot *= 0.85;
    }
    if (tgt.effects & EFF_BGP_SEAL_CENTER) != 0 {
        ob_tot *= 0.90;
    }
    if (tgt.effects & EFF_CRUS_WARD) != 0 {
        ob_tot *= 0.85;
    }
    if tgt.possessed_turns > 0 || (tgt.effects & EFF_POSSESSED) != 0 {
        if tgt.possess_will > 0 {
            let red = ((tgt.possess_will as f32) * 0.25 - 5.0).clamp(0.0, 30.0) * 0.01;
            ob_tot *= 1.0 - red;
        } else {
            ob_tot *= 0.75;
        }
    }
    if (tgt.perks & PERK_MAN_OF_STEEL) != 0 && cur_arm > 0.0 && atk.uid != tgt.uid && !prof.no_hitchance {
        let mos_pct = (cur_arm * 0.1).min(100.0);
        ob_dir *= (1.0 - mos_pct * 0.01).max(0.0);
    }

    let mut recv_tot = tgt.recv_tot * if prof.is_ranged { tgt.recv_ranged } else { tgt.recv_melee } * ob_tot;
    if (tgt.effects & EFF_PALE_GRAVE_BLADE) != 0 {
        recv_tot *= 1.10;
    }
    if (tgt.effects & EFF_INDOMITABLE) != 0 {
        recv_tot *= 0.50;
    }

    let a_in = raw_arm * tgt.recv_arm * ob_arm * recv_tot;
    let (a_hit, rem_a, arm_loss) = if dir_frac < 1.0 {
        let ah = a_in.max(0.0).min(cur_arm);
        let ra = cur_arm - ah;
        let al = if ah > 0.0 { (ah.ceil() as i32).min(cur_arm as i32) } else { 0 };
        (ah, ra, al)
    } else {
        (0.0, 0.0, 0)
    };

    let r_in = raw_reg * tgt.recv_reg * ob_reg * recv_tot;
    let eff_dir = dir_frac * ob_dir;
    let mut dmg = (r_in * eff_dir - rem_a * 0.10).max(0.0);
    if rem_a <= 0.0 || dir_frac >= 1.0 {
        dmg += (r_in * (1.0 - eff_dir).max(0.0) - a_hit).max(0.0);
    }

    let mut h_m = atk.head_mult;
    if is_head && !prof.is_ranged && atk.pri_is_axe_chop != 0 {
        h_m = h_m.max(2.0);
    }
    if is_head && !prof.is_ranged && (atk.effects & EFF_BETWEEN_THE_EYES) != 0 {
        h_m *= 1.5;
    }
    if apply_head_mult && is_head && (tgt.perks & PERK_STEEL_BROW) == 0 && (tgt.flags & FL_SKELETON) == 0 {
        dmg *= h_m;
    }
    if prof.is_crush_armor && (tgt.effects & EFF_GHOST_RACIAL) == 0 {
        let min_hp = (10.0 * recv_tot).floor().max(1.0);
        dmg = min_hp;
    }
    let hp_dmg = (dmg.floor() as i32).max(0);
    (hp_dmg, arm_loss)
}

/// Exact continuous-float expected `(hp_dmg, arm_dmg)` helper matching `engine.py:expected_damage_against`
/// (avoids integer `ceil`/`floor` truncation bias on armor & HP preview!).
#[inline]
fn calc_expected_damage_part_f32(
    tgt: &FlatActor,
    atk: &FlatActor,
    prof: &AttackProfile,
    is_head: bool,
    raw_reg: f32,
    raw_arm: f32,
    dir_frac: f32,
    apply_head_mult: bool,
) -> (f32, f32) {
    let cur_arm = if is_head { tgt.head_arm } else { tgt.body_arm } as f32;
    let arm_tot = (tgt.body_arm + tgt.head_arm) as f32;

    let mut ob_tot = 1.0f32;
    let mut ob_reg = 1.0f32;
    let mut ob_arm = 1.0f32;
    let mut ob_dir = 1.0f32;

    if (tgt.perks & PERK_BATTLE_FORGED) != 0 {
        ob_arm *= (1.0 - 0.0005 * arm_tot).max(0.0);
    }
    if (tgt.perks & PERK_NIMBLE) != 0 {
        ob_reg *= tgt.nimble_hp;
        ob_arm *= tgt.nimble_arm;
    }
    if (tgt.perks & PERK_POISE) != 0 {
        ob_reg *= tgt.poise_hp;
        ob_arm *= tgt.poise_arm;
    }
    if (tgt.flags & FL_SKELETON) != 0 && !prof.is_handgonne {
        if prof.is_ranged {
            if (atk.flags & FL_IS_THROW) == 0 {
                ob_reg *= 0.15; // Arrows / bolts / slings vs Ancient Skeletons
            } else if atk.pri_is_pierce != 0 {
                ob_reg *= 0.25; // Javelins vs Ancient Skeletons (throwing axes bypass!)
            }
        } else if atk.pri_is_pierce != 0 {
            ob_reg *= 0.50; // Spears / pikes / daggers vs Ancient Skeletons
        }
    }
    if ((tgt.perks & PERK_SOFTEN_BLOWS) != 0 || (tgt.effects & EFF_SOFTEN_QUIRK) != 0)
        && tgt.soften_blows_used == 0
        && !tgt.is_stunned()
        && tgt.morale != MORALE_FLEEING
        && atk.uid != tgt.uid
    {
        ob_tot *= 0.75;
    }
    if (tgt.effects & EFF_UNYIELDING) != 0 && tgt.hp_pct() < 0.5 {
        ob_tot *= 0.85;
    }
    if (tgt.effects & EFF_BGP_SEAL_CENTER) != 0 {
        ob_tot *= 0.90;
    }
    if (tgt.effects & EFF_CRUS_WARD) != 0 {
        ob_tot *= 0.85;
    }
    if tgt.possessed_turns > 0 || (tgt.effects & EFF_POSSESSED) != 0 {
        if tgt.possess_will > 0 {
            let red = ((tgt.possess_will as f32) * 0.25 - 5.0).clamp(0.0, 30.0) * 0.01;
            ob_tot *= 1.0 - red;
        } else {
            ob_tot *= 0.75;
        }
    }
    if (tgt.perks & PERK_MAN_OF_STEEL) != 0 && cur_arm > 0.0 && atk.uid != tgt.uid && !prof.no_hitchance {
        let mos_pct = (cur_arm * 0.1).min(100.0);
        ob_dir *= (1.0 - mos_pct * 0.01).max(0.0);
    }

    let mut recv_tot = tgt.recv_tot * if prof.is_ranged { tgt.recv_ranged } else { tgt.recv_melee } * ob_tot;
    if (tgt.effects & EFF_PALE_GRAVE_BLADE) != 0 {
        recv_tot *= 1.10;
    }
    if (tgt.effects & EFF_INDOMITABLE) != 0 {
        recv_tot *= 0.50;
    }

    let a_in = raw_arm * tgt.recv_arm * ob_arm * recv_tot;
    let (a_hit, rem_a) = if dir_frac < 1.0 {
        let ah = a_in.max(0.0).min(cur_arm);
        (ah, cur_arm - ah)
    } else {
        (0.0, 0.0)
    };

    let r_in = raw_reg * tgt.recv_reg * ob_reg * recv_tot;
    let eff_dir = dir_frac * ob_dir;
    let mut dmg = (r_in * eff_dir - rem_a * 0.10).max(0.0);
    if rem_a <= 0.0 || dir_frac >= 1.0 {
        dmg += (r_in * (1.0 - eff_dir).max(0.0) - a_hit).max(0.0);
    }
    let mut h_m = atk.head_mult;
    if is_head && !prof.is_ranged && atk.pri_is_axe_chop != 0 {
        h_m = h_m.max(2.0);
    }
    if is_head && !prof.is_ranged && (atk.effects & EFF_BETWEEN_THE_EYES) != 0 {
        h_m *= 1.5;
    }
    if apply_head_mult && is_head && (tgt.perks & PERK_STEEL_BROW) == 0 && (tgt.flags & FL_SKELETON) == 0 {
        dmg *= h_m;
    }
    if prof.is_crush_armor && (tgt.effects & EFF_GHOST_RACIAL) == 0 {
        dmg = (10.0 * recv_tot).max(1.0);
    }
    (dmg.max(0.0), a_hit.max(0.0))
}

/// Deterministic expected `(hp_dmg, arm_dmg)` preview matching `engine.py:expected_damage_against`.
pub fn expected_damage_against(b: &FlatBattleState, atk_uid: usize, tgt_uid: usize, prof: &AttackProfile) -> (f32, f32) {
    let atk = &b.actors[atk_uid];
    let tgt = &b.actors[tgt_uid];
    let mut avg_base = if prof.ghost_touch { 20.0 } else { 0.5 * ((atk.dmg_min + atk.dmg_max) as f32) };
    if atk.pri_is_overhead != 0 && !prof.is_ranged && !prof.is_aoe && !prof.is_crush_armor {
        avg_base += 20.0;
    }
    let mut mult = prof.dmg_mult * atk.dmg_tot_mult * if prof.is_ranged { atk.ranged_mult } else { atk.melee_mult };
    mult *= pale_attack_mult(b, atk_uid, tgt_uid, prof.is_ranged);
    if !prof.is_split_man && atk.pri_is_split_man != 0 && !prof.is_ranged && !prof.is_aoe { mult *= 1.35; }
    if (atk.effects & EFF_PALE_DEAD_CMD) != 0 && atk.side != tgt.side { mult *= 1.10; }
    if (atk.effects & EFF_PALE_FIRST_STRIKE) != 0 && atk.side != tgt.side && tgt.turn_started == 0 && tgt.is_turn_done == 0 { mult *= 1.25; }
    if (atk.effects & EFF_PALE_FLESH_FRENZY) != 0 {
        let st = (((1.0 - atk.hp_pct()) * 10.0 + 1e-4).floor() as i32).clamp(0, 6);
        mult *= 1.0 + (st as f32) * 0.05;
    }
    if !prof.is_ranged && (atk.possessed_turns > 0 || (atk.effects & EFF_POSSESSED) != 0) { mult *= 1.25; }
    if atk.curse_turns > 0 || (atk.effects & EFF_CURSED) != 0 { mult *= 0.80; }
    if !prof.is_ranged && (atk.perks2 & PERK2_EXPLOIT_OPENING) != 0 && (atk.exploit_mask & (1u64 << (tgt_uid.min(63)))) != 0 { mult *= 1.20; }
    if (atk.effects & EFF_PALE_BOUND_SOUL) != 0 && tgt.is_chief() { mult *= 0.80; }
    if (atk.undead_poison_turns > 0 || (atk.effects & EFF_UNDEAD_POISON) != 0) && !atk.is_undead() { mult *= 0.85; }
    if atk.kf_turns > 0 { mult *= 1.25; }
    if (atk.perks & PERK_DECISIVE) != 0 && atk.decisive_stacks >= 3 { mult *= 1.15; }
    if (atk.effects & EFF_DISTRACTED) != 0 || atk.distracted_turns > 0 { mult *= 0.65; }
    if (atk.effects & EFF_DAZED) != 0 || atk.daze_turns > 0 { mult *= 0.75; }
    if (atk.effects & EFF_DEEP_IMPACT) != 0 { mult *= atk.deep_impact_mult(); }
    if (atk.effects & EFF_CHEAP_TRICK) != 0 { mult *= 0.50; }
    if (atk.effects & EFF_DENTED_ARMOR) != 0 { mult *= 0.80; }
    if !prof.is_ranged && (atk.effects & EFF_MUSHROOMS) != 0 { mult *= 1.40; }
    if (tgt.effects & EFF_BGP_SEAL_CENTER) == 0 && (tgt.flags & (FL_BEAST | FL_SUMMON)) == 0 && tgt.tile >= 0 {
        for dir in 0..6 {
            let nb = b.map.neighbors[tgt.tile as usize][dir];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let ou = b.occ_actor[nb as usize] as usize;
                let oa = &b.actors[ou];
                if oa.alive() && oa.side == tgt.side && !oa.is_stunned() && oa.morale != MORALE_FLEEING && (oa.effects & EFF_BGP_SEAL_CENTER) != 0 {
                    mult *= 0.80;
                    break;
                }
            }
        }
    }
    if (prof.sec_flags & SEC_FL_DEATHBLOW) != 0 && deathblow_applies(tgt) { mult *= 1.33; }
    if (atk.perks & PERK_COUP_DE_GRACE) != 0 && (tgt.injury_count > 0 || tgt.is_stunned() || tgt.is_rooted()) { mult *= 1.20; }
    let d = b.map.tile_dist(atk.tile, tgt.tile);
    if prof.is_ranged && (atk.flags & FL_IS_THROW) != 0 && (atk.perks & PERK_MAST_THROWING) != 0 {
        if d <= 2 { mult *= 1.30; } else if d == 3 { mult *= 1.20; }
    }
    let mut eff_dir_add = atk.dir_add + if prof.is_ranged { atk.dir_ranged_add } else { atk.dir_melee_add };
    eff_dir_add += pale_direct_bonus(atk, tgt, prof);
    if (prof.sec_flags & SEC_FL_DEATHBLOW) != 0 && deathblow_applies(tgt) {
        eff_dir_add += 0.20;
    }
    if (atk.effects & EFF_BGP_VESSEL) != 0 {
        eff_dir_add += 0.12;
    }
    if (atk.effects & EFF_BGP_SEAL_SHADOW) != 0
        && tgt.hp >= tgt.hp_max
        && tgt.body_arm >= tgt.body_arm_max
        && tgt.head_arm >= tgt.head_arm_max
    {
        eff_dir_add += 0.20;
    }
    if !prof.is_puncture && !prof.is_ranged && !prof.is_aoe && prof.max_r == 1 && (atk.perks & PERK_DUELIST) != 0 && atk.pri_is_wep != 0 {
        if !atk.is_2h() {
            eff_dir_add += if atk.has_shield() { 0.35 } else { 0.25 };
        } else if prof.ap_cost <= 4 {
            eff_dir_add += 0.15;
        }
    }
    if prof.is_ranged
        && (atk.perks & PERK_STEADY_BRACE) != 0
        && (atk.flags & FL_IS_XBOW) != 0
        && atk.tiles_moved == 0
        && (atk.effects2 & EFF2_STEADY_BRACE_BROKEN) == 0
    {
        eff_dir_add += 0.10;
    }
    // Exact Reforged `perk_bullseye`: unobstructed ranged shot gains +0.10 (Bow) or +0.20 (other ranged) direct damage
    if prof.is_ranged && (atk.perks & PERK_BULLSEYE) != 0 {
        let used_ta = (atk.effects & EFF_TAKE_AIM) != 0 && (atk.flags & FL_IS_XBOW) != 0;
        if used_ta || find_ranged_cover_blocker(b, atk_uid, tgt_uid).is_none() {
            eff_dir_add += if (atk.flags & FL_IS_BOW) != 0 { 0.10 } else { 0.20 };
        }
    }
    // Exact Reforged `special.rf_direct_damage_limiter`: cap at 0.95 with excess converted to chance for 1.0
    let raw_dir = (prof.dir_mult + eff_dir_add).max(0.0);
    let dir_m = if prof.dir_mult < 0.999 && raw_dir > 0.95 {
        let p_full = (raw_dir - 0.95).min(0.95);
        0.95 * (1.0 - p_full) + 1.0 * p_full
    } else {
        raw_dir.min(1.0)
    };
    let mut eff_avg_base = avg_base;
    if !prof.is_ranged && (atk.effects & EFF_IJUG_CHARGED) != 0 {
        eff_avg_base += (atk.ijug_dmg.max(6)) as f32;
    }
    let mut raw_reg = if prof.is_crush_armor { 0.0 } else { eff_avg_base * mult * atk.dmg_reg_mult };
    let mut raw_arm = eff_avg_base * mult * prof.arm_mult;
    if tgt.bone_arm_pool > 0 && raw_reg > 0.0 {
        let absorb = (tgt.bone_arm_pool as f32).min(raw_reg);
        let frac_rem = ((raw_reg - absorb) / raw_reg).max(0.0);
        raw_reg -= absorb;
        raw_arm *= frac_rem;
    }
    let (mut bh, mut ba) = calc_expected_damage_part_f32(tgt, atk, prof, false, raw_reg, raw_arm, dir_m, true);
    let (mut hh, mut ha) = calc_expected_damage_part_f32(tgt, atk, prof, true, raw_reg, raw_arm, dir_m, true);
    if prof.is_split_man {
        // Exact vanilla/Reforged `split_man`: 100% primary bodypart + 50% opposite bodypart (no extra head crit mult on secondary hit).
        let (sh_h, sh_a) = calc_expected_damage_part_f32(tgt, atk, prof, true, raw_reg * 0.50, raw_arm * 0.50, dir_m, false);
        let (sb_h, sb_a) = calc_expected_damage_part_f32(tgt, atk, prof, false, raw_reg * 0.50, raw_arm * 0.50, dir_m, false);
        bh += sh_h;
        ba += sh_a;
        hh += sb_h;
        ha += sb_a;
    }
    let p_head = if prof.is_knee_arrow {
        0.0
    } else if prof.is_lash
        || (atk.head_hunter_ready != 0 && (tgt.perks2 & PERK2_IMM_HEAD) == 0)
        || ((atk.effects & EFF_PALE_FIRST_STRIKE) != 0
            && atk.side != tgt.side
            && tgt.hp_pct() < 0.50
            && (tgt.perks2 & PERK2_IMM_HEAD) == 0)
    {
        1.0
    } else {
        let mut hc_v = atk.head_chance as i32;
        if !prof.is_ranged && (atk.effects & EFF_BETWEEN_THE_EYES) != 0 {
            hc_v += (0.5 * atk.effective_msk_float()).round() as i32;
        }
        if !prof.is_ranged && (prof.is_devastating || (prof.sec_flags & SEC_FL_DEVASTATING_BLOW) != 0) {
            hc_v += 35;
        }
        (hc_v.clamp(0, 95) as f32) * 0.01
    };
    (
        bh * (1.0 - p_head) + hh * p_head,
        ba * (1.0 - p_head) + ha * p_head,
    )
}

/// Vanilla/Reforged 4-hex Standard/Banner Passive Resolve Aura:
/// Living allies within 4 tiles of an alive, non-fleeing banner bearer (`FL2_HAS_BANNER`)
/// gain `+floor(0.10 * bearer.effective_bravery())` Resolve on morale checks
/// (bearer does not buff self; multiple banners do not stack — takes max).
#[inline]
pub fn banner_resolve_aura_bonus(b: &FlatBattleState, uid: usize) -> i32 {
    let a = &b.actors[uid];
    if !a.alive() || a.is_undead() || a.morale == MORALE_IGNORE || a.tile < 0 {
        return 0;
    }
    let mut best = 0i32;
    for i in 0..b.n_actors {
        if i == uid { continue; }
        let o = &b.actors[i];
        if !o.alive() || o.side != a.side || o.morale == MORALE_FLEEING || o.tile < 0 {
            continue;
        }
        if (o.flags2 & FL2_HAS_BANNER) != 0 && b.map.tile_dist(a.tile, o.tile) <= 4 {
            let bonus = (b.actor_effective_bravery(i) * 0.10).floor() as i32;
            if bonus > best {
                best = bonus;
            }
        }
    }
    best
}

/// Full directional morale check on `uid` (`change = -1` drop, `+1` boost; accounts for 4-hex Banner
/// `+10% Resolve` passive aura, adjacent allies/foes, `perk.rf_menacing`, `perk.bgp_necro_fly_swarm`,
/// `effects.rf_hold_steady`, and `effects.pale_bound_soul`).
pub fn check_morale_dir(b: &mut FlatBattleState, uid: usize, change: i8, mod_val: i32) {
    let a = b.actors[uid];
    if !a.alive() || a.is_undead() || a.morale == MORALE_IGNORE {
        return;
    }
    let banner_b = banner_resolve_aura_bonus(b, uid);
    if change < 0 {
        // Gen 88 (#26): Hold Steady grants +10 Bravery (via effective_bravery) but does NOT grant negative morale immunity!
        if a.morale <= MORALE_FLEEING {
            return;
        }
        let mut adj_allies = 0i32;
        let mut adj_foes = 0i32;
        let mut adj_menacing = 0i32;
        if a.tile >= 0 && (a.tile as usize) < b.map.n_tiles {
            for d in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][d];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    let oa = &b.actors[ou];
                    if !oa.alive() || oa.non_combatant() { continue; }
                    if oa.side == a.side {
                        if oa.morale != MORALE_FLEEING { adj_allies += 1; }
                    } else if oa.morale != MORALE_FLEEING {
                        adj_foes += 1;
                        if (oa.perks & PERK_MENACING) != 0 { adj_menacing += 1; }
                    }
                }
            }
        }
        // `actor_effective_bravery(uid)` already includes `-3 * fly_swarm_adj_minions(uid)` (#43)
        let brav = (b.actor_effective_bravery(uid).round() as i32 + banner_b + adj_allies * 3 - adj_foes * 3 - adj_menacing * 10 + mod_val).clamp(5, 95);
        if b.rng.randint(1, 100) > brav {
            let floor_m = if (a.effects & EFF_PALE_BOUND_SOUL) != 0 { MORALE_BREAKING } else { MORALE_FLEEING };
            b.actors[uid].morale = (b.actors[uid].morale - 1).max(floor_m);
            if b.actors[uid].morale == MORALE_FLEEING {
                b.actors[uid].effects2 &= !(EFF2_BEARDED_BLADE | EFF2_FOLLOW_UP);
                b.actors[uid].follow_up_procs = 0;
                validate_cover_ally_links(b, uid);
            }
        }
    } else if change > 0 {
        if a.morale >= MORALE_CONFIDENT {
            return;
        }
        let brav = (b.actor_effective_bravery(uid).round() as i32 + banner_b + mod_val).clamp(15, 95);
        if b.rng.randint(1, 100) <= brav {
            b.actors[uid].morale = (b.actors[uid].morale + 1).min(MORALE_CONFIDENT);
        }
    }
}

pub fn low_morale(a: &FlatActor) -> bool {
    a.morale != MORALE_IGNORE && a.morale < MORALE_STEADY
}

pub fn roll_morale_check(b: &mut FlatBattleState, uid: usize, difficulty: i32) -> bool {
    let a = &b.actors[uid];
    if a.morale == MORALE_IGNORE || !a.alive() {
        return false;
    }
    let mut threshold = b.actor_effective_bravery(uid) as i32 + banner_resolve_aura_bonus(b, uid) + difficulty;
    for tile in b.map.neighbors[a.tile as usize] {
        if tile < 0 || b.occ_actor[tile as usize] < 0 { continue; }
        let other = &b.actors[b.occ_actor[tile as usize] as usize];
        if other.alive() && other.morale != MORALE_FLEEING {
            threshold += if other.side == a.side { 3 } else { -3 };
        }
    }
    b.rng.randint(1, 100) <= threshold.clamp(5, 95)
}

fn ghost_soul_fear_count(b: &FlatBattleState, uid: usize) -> u8 {
    let a = &b.actors[uid];
    if a.pale.traits & GHOST_SOUL_FEAR == 0 {
        return 0;
    }
    b.actors[..b.n_actors].iter()
        .filter(|t| t.alive() && t.side != a.side && low_morale(t) && b.map.tile_dist(a.tile, t.tile) <= 3)
        .take(4).count() as u8
}

fn pale_attack_mult(b: &FlatBattleState, uid: usize, target: usize, ranged: bool) -> f32 {
    let a = &b.actors[uid];
    let mut mult = 1.0 + 0.08 * f32::from(ghost_soul_fear_count(b, uid));
    if !ranged && a.pale.phase_turns > 0 { mult *= 1.15; }
    if a.pale.followers & FOLLOWER_BANSHEE != 0 && low_morale(&b.actors[target]) { mult *= 1.15; }
    if a.pale.numb_turns > 0 { mult *= 0.75; }
    mult
}

fn pale_direct_bonus(a: &FlatActor, target: &FlatActor, profile: &AttackProfile) -> f32 {
    let mut bonus = if profile.nether_step { 0.35 } else { 0.0 };
    if a.pale.traits & GHOST_SOUL_REND != 0 && low_morale(target) { bonus += 0.15; }
    if !profile.is_ranged {
        if a.pale.traits & GHOST_COLD_PIERCE != 0 { bonus += 0.20; }
        if a.pale.followers & FOLLOWER_BANSHEE != 0 { bonus += 0.10; }
    }
    bonus
}

fn try_ghost_reform(actor: &mut FlatActor) {
    if actor.hp <= 0 && actor.pale.traits & GHOST_REFORM != 0 && !actor.pale.reform_spent {
        actor.pale.reform_spent = true;
        actor.hp = (i32::from(actor.hp_max) * 30 / 100).max(1) as i16;
        actor.bleed_stacks = 0;
        actor.poison_turns = 0;
        actor.undead_poison_turns = 0;
        actor.corpse_poison_turns = 0;
        actor.spider_poison_turns = 0;
        actor.spider_poison_stacks = 0;
        actor.spider_poison_unticked = 0;
        actor.effects &= !(EFF_POISONED | EFF_UNDEAD_POISON);
        actor.effects2 &= !(EFF2_PALE_CORPSE_POISON | EFF2_SPIDER_POISON);
        actor.pale.ward = (actor.pale.ward + 1).min(3);
    }
}

fn block_ghost_hit(b: &mut FlatBattleState, uid: usize, target: usize, profile: &AttackProfile, damaging: bool) -> bool {
    if !damaging {
        return false;
    }
    let a = &mut b.actors[target];
    if a.pale.ward > 0 {
        if !profile.later_hit {
            a.pale.ward -= 1;
            return true;
        }
        return false;
    }
    if profile.is_ranged || a.skills & SK_PALE_BANSHEE_WAIL == 0
        || a.pale.banshee_veil_round == b.round as i16 || !low_morale(&b.actors[uid]) {
        return false;
    }
    let difficulty = if b.actors[target].pale.traits & GHOST_WAILING != 0 { -5 } else { 0 };
    b.actors[target].pale.banshee_veil_round = b.round as i16;
    !roll_morale_check(b, uid, difficulty)
}

pub fn apply_direct_hp_damage(b: &mut FlatBattleState, attacker: usize, target: usize, damage: i16) {
    if damage <= 0 || !b.actors[target].alive() {
        return;
    }
    let original_hp = b.actors[target].hp;
    let victim = &mut b.actors[target];
    victim.hp = (original_hp - damage).max(0);
    try_ghost_reform(victim);
    if victim.hp == 0 && (victim.perks & PERK_PALE_UNLIFE) != 0 && victim.unlife_used == 0 {
        victim.unlife_used = 1;
        victim.hp = ((i32::from(victim.hp_max) * 30 / 100) as i16).max(1);
        victim.bleed_stacks = 0;
        victim.poison_turns = 0;
        victim.undead_poison_turns = 0;
        victim.corpse_poison_turns = 0;
        victim.spider_poison_turns = 0;
        victim.spider_poison_stacks = 0;
        victim.spider_poison_unticked = 0;
        victim.effects &= !(EFF_POISONED | EFF_UNDEAD_POISON);
        victim.effects2 &= !(EFF2_PALE_CORPSE_POISON | EFF2_SPIDER_POISON);
    } else if trigger_nine_lives_if_eligible(b, target) {
    }
    let lost_hp = i32::from((original_hp - b.actors[target].hp).max(0));
    if b.actors[attacker].side == 0 {
        b.p_dmg += lost_hp;
    } else {
        b.e_dmg += lost_hp;
    }
    if b.actors[target].hp == 0 {
        on_actor_killed(b, Some(attacker), target, false);
    }
}

/// Gen 88 (#37): Clear bidirectional Cover Ally link from either provider or protected ally.
pub fn clear_cover_ally_link(b: &mut FlatBattleState, uid: usize) {
    if uid >= b.n_actors {
        return;
    }
    let cov_t = b.actors[uid].cover_ally_uid;
    if cov_t >= 0 {
        b.actors[uid].cover_ally_uid = -1;
        b.actors[uid].effects2 &= !EFF2_COVERING_ALLY;
        let tu = cov_t as usize;
        if tu < b.n_actors && b.actors[tu].covered_by_uid == uid as i16 {
            b.actors[tu].covered_by_uid = -1;
            b.actors[tu].effects &= !EFF_COVERED_BY_ALLY;
            b.actors[tu].move_under_cover_ready = 0;
        }
    }
    let cov_by = b.actors[uid].covered_by_uid;
    if cov_by >= 0 {
        b.actors[uid].covered_by_uid = -1;
        b.actors[uid].effects &= !EFF_COVERED_BY_ALLY;
        b.actors[uid].move_under_cover_ready = 0;
        let pu = cov_by as usize;
        if pu < b.n_actors && b.actors[pu].cover_ally_uid == uid as i16 {
            b.actors[pu].cover_ally_uid = -1;
            b.actors[pu].effects2 &= !EFF2_COVERING_ALLY;
        }
    }
    if (b.actors[uid].effects2 & EFF2_COVERING_ALLY) != 0 && b.actors[uid].cover_ally_uid < 0 {
        b.actors[uid].effects2 &= !EFF2_COVERING_ALLY;
    }
    if (b.actors[uid].effects & EFF_COVERED_BY_ALLY) != 0 && b.actors[uid].covered_by_uid < 0 {
        b.actors[uid].effects &= !EFF_COVERED_BY_ALLY;
        b.actors[uid].move_under_cover_ready = 0;
    }
}

/// Gen 88 (#37): Validate Cover Ally preconditions (distance <= 1, provider alive/shield/not stunned/rooted/fleeing).
pub fn validate_cover_ally_links(b: &mut FlatBattleState, uid: usize) {
    if uid >= b.n_actors {
        return;
    }
    let cov_t = b.actors[uid].cover_ally_uid;
    if cov_t >= 0 {
        let tu = cov_t as usize;
        let a = &b.actors[uid];
        let broken = !a.alive()
            || !a.has_shield()
            || a.is_stunned()
            || a.is_rooted()
            || a.morale == MORALE_FLEEING
            || tu >= b.n_actors
            || !b.actors[tu].alive()
            || b.map.tile_dist(a.tile, b.actors[tu].tile) > 1;
        if broken {
            clear_cover_ally_link(b, uid);
        }
    }
    let cov_by = b.actors[uid].covered_by_uid;
    if cov_by >= 0 {
        let pu = cov_by as usize;
        let broken = !b.actors[uid].alive()
            || pu >= b.n_actors
            || !b.actors[pu].alive()
            || !b.actors[pu].has_shield()
            || b.actors[pu].is_stunned()
            || b.actors[pu].is_rooted()
            || b.actors[pu].morale == MORALE_FLEEING
            || b.map.tile_dist(b.actors[uid].tile, b.actors[pu].tile) > 1;
        if broken {
            clear_cover_ally_link(b, uid);
        }
    }
}

/// Gen 88 (#43): Add +4 Fatigue (capped at `fat_max`) to a living actor adjacent to >= 1 eligible Fly Swarm enemy minion.
#[inline]
pub fn apply_fly_swarm_action_fatigue(b: &mut FlatBattleState, uid: usize) {
    if uid < b.n_actors
        && b.actors[uid].alive()
        && !b.actors[uid].is_undead()
        && b.actors[uid].uses_fatigue()
        && b.fly_swarm_adj_minions(uid) > 0
    {
        b.actors[uid].fat = (b.actors[uid].fat + 4).min(b.actors[uid].fat_max);
    }
}

/// Gen 88 (#27/#39/#40): Common side effects when an actor executes an active skill (clears Sprint, Hooked Shield, and optionally Gain Ground).
#[inline]
pub fn on_actor_used_active_skill(b: &mut FlatBattleState, uid: usize, keep_gain_ground: bool) {
    if uid >= b.n_actors {
        return;
    }
    b.actors[uid].effects &= !(EFF_SPRINT | EFF_HOOKED_SHIELD);
    if !keep_gain_ground {
        b.actors[uid].clear_gain_ground_tiles();
    }
}

/// Gen 88 (#25): Nine Lives cheat-death trigger (11..=15 HP, clears bleed/poison, grants +15 MDef/RDef/Brav/Init buff).
#[inline]
pub fn trigger_nine_lives_if_eligible(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    if b.actors[uid].hp <= 0
        && (b.actors[uid].perks & PERK_NINE_LIVES) != 0
        && b.actors[uid].nine_lives_used == 0
    {
        b.actors[uid].nine_lives_used = 1;
        b.actors[uid].hp = b.rng.randint(11, 15) as i16;
        b.actors[uid].bleed_stacks = 0;
        b.actors[uid].poison_turns = 0;
        b.actors[uid].undead_poison_turns = 0;
        b.actors[uid].corpse_poison_turns = 0;
        b.actors[uid].spider_poison_turns = 0;
        b.actors[uid].spider_poison_stacks = 0;
        b.actors[uid].spider_poison_unticked = 0;
        b.actors[uid].effects &= !(EFF_POISONED | EFF_UNDEAD_POISON);
        b.actors[uid].effects2 &= !(EFF2_PALE_CORPSE_POISON | EFF2_SPIDER_POISON);
        b.actors[uid].effects2 |= EFF2_NINE_LIVES_BUFF;
        b.actors[uid].nine_lives_buff_turns = 1;
        return true;
    }
    false
}

/// Gen 88 (#32): Reforged `bleeding_effect.nut` single-tick-per-round settlement (`floor(stacks * mult)`, segmented <=10, no auto-clear).
pub fn tick_rf_bleeding_once(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].bleed_stacks <= 0 {
        return uid < b.n_actors && b.actors[uid].alive();
    }
    let cur_r = b.round.max(1);
    if b.actors[uid].bleed_ticked_round == cur_r {
        return true;
    }
    b.actors[uid].bleed_ticked_round = cur_r;
    let total_dmg = ((b.actors[uid].bleed_stacks as f32) * b.actors[uid].rf_bleeding_mult()).floor() as i32;
    if total_dmg <= 0 {
        return true;
    }
    let mut rem = total_dmg;
    while rem > 0 && b.actors[uid].alive() {
        let chunk = rem.min(10) as i16;
        rem -= chunk as i32;
        b.actors[uid].hp -= chunk;
        try_ghost_reform(&mut b.actors[uid]);
        if b.actors[uid].hp <= 0 && (b.actors[uid].perks & PERK_PALE_UNLIFE) != 0 && b.actors[uid].unlife_used == 0 {
            b.actors[uid].unlife_used = 1;
            b.actors[uid].hp = ((b.actors[uid].hp_max as f32) * 0.30).floor().max(1.0) as i16;
            b.actors[uid].bleed_stacks = 0;
            b.actors[uid].poison_turns = 0;
            b.actors[uid].undead_poison_turns = 0;
            b.actors[uid].corpse_poison_turns = 0;
            b.actors[uid].spider_poison_turns = 0;
            b.actors[uid].spider_poison_stacks = 0;
            b.actors[uid].spider_poison_unticked = 0;
            b.actors[uid].effects &= !(EFF_POISONED | EFF_UNDEAD_POISON);
            b.actors[uid].effects2 &= !(EFF2_PALE_CORPSE_POISON | EFF2_SPIDER_POISON);
            break;
        }
        if trigger_nine_lives_if_eligible(b, uid) {
            break;
        }
        if b.actors[uid].hp <= 0 {
            on_actor_killed(b, None, uid, false);
            return false;
        }
    }
    b.actors[uid].alive()
}

/// Gen 88 (#60): Vanilla `effects.spider_poison` per-instance single-tick-per-round DoT
/// (`5 * stacks` direct body HP on Wait or TurnEnd, plus partial-round ticking for newly added coated stacks).
pub fn tick_spider_poison_once(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return false;
    }
    if b.actors[uid].is_undead()
        || b.actors[uid].spider_poison_turns <= 0
        || (b.actors[uid].effects2 & EFF2_SPIDER_POISON) == 0
    {
        return true;
    }
    let cur_r = b.round.max(1);
    let stacks_to_tick: u8 = if b.actors[uid].spider_poison_ticked_round == cur_r {
        if b.actors[uid].spider_poison_unticked == 0 {
            return true;
        }
        let rem = b.actors[uid].spider_poison_unticked.min(b.actors[uid].spider_poison_stacks.max(1));
        b.actors[uid].spider_poison_unticked = 0;
        rem
    } else {
        b.actors[uid].spider_poison_ticked_round = cur_r;
        b.actors[uid].spider_poison_unticked = 0;
        b.actors[uid].spider_poison_stacks.max(1)
    };
    let dmg = 5i16 * (stacks_to_tick as i16);
    b.actors[uid].hp -= dmg;
    try_ghost_reform(&mut b.actors[uid]);
    if b.actors[uid].hp <= 0 && (b.actors[uid].perks & PERK_PALE_UNLIFE) != 0 && b.actors[uid].unlife_used == 0 {
        b.actors[uid].unlife_used = 1;
        b.actors[uid].hp = ((b.actors[uid].hp_max as f32) * 0.30).floor().max(1.0) as i16;
        b.actors[uid].bleed_stacks = 0;
        b.actors[uid].poison_turns = 0;
        b.actors[uid].undead_poison_turns = 0;
        b.actors[uid].corpse_poison_turns = 0;
        b.actors[uid].spider_poison_turns = 0;
        b.actors[uid].spider_poison_stacks = 0;
        b.actors[uid].spider_poison_unticked = 0;
        b.actors[uid].effects &= !(EFF_POISONED | EFF_UNDEAD_POISON);
        b.actors[uid].effects2 &= !(EFF2_PALE_CORPSE_POISON | EFF2_SPIDER_POISON);
    } else if trigger_nine_lives_if_eligible(b, uid) {
    }
    if b.actors[uid].hp <= 0 {
        on_actor_killed(b, None, uid, false);
        return false;
    }
    b.actors[uid].alive()
}

/// Gen 88 (#36): Vanilla `tactical_entity_common.nut::onApplyFire` ground fire damage
/// (`15..=30` reg, `15..=30` arm, `0.10` direct to Body, FatalityChanceMult = 0.0).
pub fn apply_fire_tile_damage(b: &mut FlatBattleState, uid: usize) {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].non_combatant() {
        return;
    }
    if (b.actors[uid].effects2 & EFF2_IMM_FIRE) != 0 {
        return;
    }
    let tile = b.actors[uid].tile;
    if tile < 0 || (tile as usize) >= b.map.n_tiles || b.fire_tile_turns[tile as usize] == 0 {
        return;
    }
    let raw_reg = b.rng.randint(15, 30) as f32;
    let raw_arm = b.rng.randint(15, 30) as f32;
    let tgt = &b.actors[uid];
    let cur_arm = tgt.body_arm as f32;
    let arm_tot = (tgt.body_arm + tgt.head_arm) as f32;
    let mut ob_tot = 1.0f32;
    let mut ob_reg = 1.0f32;
    let mut ob_arm = 1.0f32;
    if (tgt.perks & PERK_BATTLE_FORGED) != 0 {
        ob_arm *= (1.0 - 0.0005 * arm_tot).max(0.0);
    }
    if (tgt.perks & PERK_NIMBLE) != 0 {
        ob_reg *= tgt.nimble_hp;
        ob_arm *= tgt.nimble_arm;
    }
    if (tgt.perks & PERK_POISE) != 0 {
        ob_reg *= tgt.poise_hp;
        ob_arm *= tgt.poise_arm;
    }
    if (tgt.effects & EFF_UNYIELDING) != 0 && tgt.hp_pct() < 0.5 {
        ob_tot *= 0.85;
    }
    if tgt.possessed_turns > 0 || (tgt.effects & EFF_POSSESSED) != 0 {
        if tgt.possess_will > 0 {
            let red = ((tgt.possess_will as f32) * 0.25 - 5.0).clamp(0.0, 30.0) * 0.01;
            ob_tot *= 1.0 - red;
        } else {
            ob_tot *= 0.75;
        }
    }
    let mut recv_tot = tgt.recv_tot * ob_tot;
    if (tgt.effects & EFF_INDOMITABLE) != 0 {
        recv_tot *= 0.50;
    }
    let a_in = raw_arm * tgt.recv_arm * ob_arm * recv_tot;
    let a_hit = a_in.max(0.0).min(cur_arm);
    let rem_a = cur_arm - a_hit;
    let arm_loss = if a_hit > 0.0 { (a_hit.ceil() as i32).min(cur_arm as i32) } else { 0 };
    let r_in = raw_reg * tgt.recv_reg * ob_reg * recv_tot;
    let mut dmg = (r_in * 0.10 - rem_a * 0.10).max(0.0);
    if rem_a <= 0.0 {
        dmg += (r_in * 0.90 - a_hit).max(0.0);
    }
    let hp_dmg = (dmg.floor() as i32).max(0);
    b.actors[uid].body_arm = (b.actors[uid].body_arm as i32 - arm_loss).max(0) as i16;
    if hp_dmg > 0 {
        b.actors[uid].hp -= hp_dmg as i16;
    }
    if b.actors[uid].side == 1 {
        b.p_dmg += hp_dmg + arm_loss;
    } else {
        b.e_dmg += hp_dmg + arm_loss;
    }
    if b.actors[uid].hp <= 0 {
        try_ghost_reform(&mut b.actors[uid]);
        if b.actors[uid].hp <= 0 && (b.actors[uid].perks & PERK_PALE_UNLIFE) != 0 && b.actors[uid].unlife_used == 0 {
            b.actors[uid].unlife_used = 1;
            b.actors[uid].hp = ((b.actors[uid].hp_max as f32) * 0.30).floor().max(1.0) as i16;
        } else if trigger_nine_lives_if_eligible(b, uid) {
        }
        if b.actors[uid].hp <= 0 {
            on_actor_killed(b, None, uid, false);
        }
    }
}

/// Gen 88 (#34): Exact `bgp_devastating_blow_skill.nut::shock` + `onUse` shockwave (runs on BOTH hit and miss!).
/// Shocks the 3 tiles behind `center_tile` first, then `center_tile` itself.
pub fn apply_devastating_shockwave(b: &mut FlatBattleState, atk_uid: usize, center_tile: i16) {
    if atk_uid >= b.n_actors || !b.actors[atk_uid].alive() || center_tile < 0 || (center_tile as usize) >= b.map.n_tiles {
        return;
    }
    let user_tile = b.actors[atk_uid].tile;
    if user_tile < 0 || (user_tile as usize) >= b.map.n_tiles {
        return;
    }
    let atk_side = b.actors[atk_uid].side;
    let mut dir_uc: Option<usize> = None;
    for d in 0..6 {
        if b.map.neighbors[user_tile as usize][d] == center_tile {
            dir_uc = Some(d);
            break;
        }
    }
    let mut shock_tiles: [i16; 4] = [-1; 4];
    let mut n_st = 0usize;
    if let Some(dir) = dir_uc {
        for d in [dir, (dir + 5) % 6, (dir + 1) % 6] {
            let bt = b.map.neighbors[center_tile as usize][d];
            if bt >= 0 && (bt as usize) < b.map.n_tiles {
                shock_tiles[n_st] = bt;
                n_st += 1;
            }
        }
    }
    shock_tiles[n_st] = center_tile;
    n_st += 1;

    for idx in 0..n_st {
        let st = shock_tiles[idx];
        if st < 0 || (st as usize) >= b.map.n_tiles {
            continue;
        }
        let occ = b.occ_actor[st as usize];
        if occ < 0 {
            continue;
        }
        let vu = occ as usize;
        if vu >= b.n_actors || !b.actors[vu].alive() || b.actors[vu].side == atk_side {
            continue;
        }
        // Knockback if not immune/rooted/indomitable/hold_steady
        if (b.actors[vu].flags & FL_IMM_KB) == 0
            && !b.actors[vu].is_rooted()
            && (b.actors[vu].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
        {
            let v_tile = b.actors[vu].tile;
            let cur_d = b.map.tile_dist(user_tile, v_tile);
            let mut kb_dest: i16 = -1;
            // Prefer exact away-direction fan matching `findTileToKnockBackTo(userTile, v_tile)`
            let mut best_dir_opt: Option<usize> = None;
            for d in 0..6 {
                if b.map.neighbors[user_tile as usize][d] == v_tile {
                    best_dir_opt = Some(d);
                    break;
                }
            }
            if let Some(d0) = best_dir_opt {
                for d in [d0, (d0 + 5) % 6, (d0 + 1) % 6] {
                    let cand = b.map.neighbors[v_tile as usize][d];
                    if cand >= 0
                        && b.occ_actor[cand as usize] < 0
                        && b.map.static_blocked[cand as usize] == 0
                        && b.map.levels[cand as usize] - b.map.levels[v_tile as usize] <= 1
                    {
                        kb_dest = cand;
                        break;
                    }
                }
            } else {
                let mut best_d = cur_d;
                for d in 0..6 {
                    let cand = b.map.neighbors[v_tile as usize][d];
                    if cand >= 0
                        && b.occ_actor[cand as usize] < 0
                        && b.map.static_blocked[cand as usize] == 0
                        && b.map.levels[cand as usize] - b.map.levels[v_tile as usize] <= 1
                    {
                        let nd = b.map.tile_dist(user_tile, cand);
                        if nd > best_d {
                            best_d = nd;
                            kb_dest = cand;
                        }
                    }
                }
            }
            if kb_dest >= 0 {
                // Clear defensive stances BEFORE teleporting!
                b.actors[vu].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                b.occ_actor[v_tile as usize] = -1;
                b.occ_actor[kb_dest as usize] = vu as i16;
                b.actors[vu].tile = kb_dest;
                validate_cover_ally_links(b, vu);
            }
        }
        // Regardless of whether knockback moved the target: 50% Stun (if !imm_stun & !indom/hold_steady) else Stagger!
        let stun = b.rng.randint(1, 2) == 1
            && (b.actors[vu].flags & FL_IMM_STUN) == 0
            && (b.actors[vu].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0;
        if stun {
            b.actors[vu].stun_turns = b.actors[vu].stun_turns.max(1);
            b.actors[vu].effects |= EFF_STUNNED;
            b.actors[vu].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
            validate_cover_ally_links(b, vu);
        } else {
            b.actors[vu].stagger_turns = b.actors[vu].stagger_turns.max(1);
            b.actors[vu].effects |= EFF_STAGGERED;
        }
    }
}

/// Shared exact corpse explosion stage (`necro.nut::applyBlast`) with Gen 88 (#18) once-per-blast Curse of Ages extra armor decay.
pub fn apply_corpse_blast_stage(
    b: &mut FlatBattleState,
    caster_uid: usize,
    tgt_uid: usize,
    raw_dmg: i32,
    arm_mult: f32,
    apply_curse_decay: bool,
) {
    if raw_dmg <= 0 || tgt_uid >= b.n_actors || !b.actors[tgt_uid].alive() {
        return;
    }
    let caster_side = b.actors[caster_uid].side;
    let is_head = b.rng.randint(1, 100) <= 25;
    let tgt = &b.actors[tgt_uid];
    let cur_arm = if is_head { tgt.head_arm } else { tgt.body_arm } as f32;
    let arm_tot = (tgt.body_arm + tgt.head_arm) as f32;

    let mut ob_tot = 1.0f32;
    let mut ob_reg = 1.0f32;
    let mut ob_arm = 1.0f32;
    if (tgt.perks & PERK_BATTLE_FORGED) != 0 {
        ob_arm *= (1.0 - 0.0005 * arm_tot).max(0.0);
    }
    if (tgt.perks & PERK_NIMBLE) != 0 {
        ob_reg *= tgt.nimble_hp;
        ob_arm *= tgt.nimble_arm;
    }
    if (tgt.perks & PERK_POISE) != 0 {
        ob_reg *= tgt.poise_hp;
        ob_arm *= tgt.poise_arm;
    }
    if (tgt.effects & EFF_UNYIELDING) != 0 && tgt.hp_pct() < 0.5 {
        ob_tot *= 0.85;
    }
    if tgt.possessed_turns > 0 || (tgt.effects & EFF_POSSESSED) != 0 {
        if tgt.possess_will > 0 {
            let red = ((tgt.possess_will as f32) * 0.25 - 5.0).clamp(0.0, 30.0) * 0.01;
            ob_tot *= 1.0 - red;
        } else {
            ob_tot *= 0.75;
        }
    }
    let mut recv_tot = tgt.recv_tot * ob_tot;
    if (tgt.effects & EFF_INDOMITABLE) != 0 {
        recv_tot *= 0.50;
    }
    let r_base = raw_dmg as f32;
    let a_in = (r_base * arm_mult) * tgt.recv_arm * ob_arm * recv_tot;
    let a_hit = a_in.max(0.0).min(cur_arm);
    let rem_a = cur_arm - a_hit;
    let arm_loss = if a_hit > 0.0 { (a_hit.ceil() as i32).min(cur_arm as i32) } else { 0 };
    let r_in = r_base * tgt.recv_reg * ob_reg * recv_tot;
    let hp_dmg = if rem_a <= 0.0 {
        ((r_in - a_hit).max(0.0).floor() as i32).max(0)
    } else {
        0
    };

    if is_head {
        b.actors[tgt_uid].head_arm = (b.actors[tgt_uid].head_arm as i32 - arm_loss).max(0) as i16;
    } else {
        b.actors[tgt_uid].body_arm = (b.actors[tgt_uid].body_arm as i32 - arm_loss).max(0) as i16;
    }
    // Gen 88 (#18): Curse of Ages extra armor decay triggers ONCE per corpse blast (`apply_curse_decay == true` on Stage 1 only!)
    let mut extra_decay_loss = 0i32;
    if apply_curse_decay && (b.actors[tgt_uid].curse_turns > 0 || (b.actors[tgt_uid].effects & EFF_CURSED) != 0) {
        let dec = (b.actors[tgt_uid].curse_decay as i32).max(10);
        if is_head {
            let rem_h = b.actors[tgt_uid].head_arm as i32;
            extra_decay_loss = dec.min(rem_h);
            b.actors[tgt_uid].head_arm = (rem_h - extra_decay_loss).max(0) as i16;
        } else {
            let rem_b = b.actors[tgt_uid].body_arm as i32;
            extra_decay_loss = dec.min(rem_b);
            b.actors[tgt_uid].body_arm = (rem_b - extra_decay_loss).max(0) as i16;
        }
    }
    if hp_dmg > 0 {
        b.actors[tgt_uid].hp -= hp_dmg as i16;
    }
    let total_eff = hp_dmg + arm_loss + extra_decay_loss;
    if caster_side == 0 {
        b.p_dmg += total_eff;
    } else {
        b.e_dmg += total_eff;
    }
    if b.actors[tgt_uid].hp <= 0 {
        try_ghost_reform(&mut b.actors[tgt_uid]);
        if b.actors[tgt_uid].hp <= 0 && (b.actors[tgt_uid].perks & PERK_PALE_UNLIFE) != 0 && b.actors[tgt_uid].unlife_used == 0 {
            b.actors[tgt_uid].unlife_used = 1;
            b.actors[tgt_uid].hp = ((b.actors[tgt_uid].hp_max as f32) * 0.30).floor().max(1.0) as i16;
        } else if trigger_nine_lives_if_eligible(b, tgt_uid) {
        }
        if b.actors[tgt_uid].hp <= 0 {
            on_actor_killed(b, Some(caster_uid), tgt_uid, false);
        }
    }
}

/// Gen 88 (#31): `effects.pale_death_burst` deferred 2-hex double corpse explosion (2x Blunt + 2x Cutting + Tier Stagger + Morale)
/// using the DYING ACTOR'S SNAPSHOTTED OWN WILL, re-checking corpse presence / guard / pending-self-resurrection at burst time.
fn trigger_pale_death_burst(
    b: &mut FlatBattleState,
    victim_uid: usize,
    v_tile: i16,
    v_side: u8,
    w: i32,
    c_hp: f32,
    c_arm: f32,
) {
    if v_tile < 0 || (v_tile as usize) >= b.map.n_tiles {
        return;
    }
    let ctu = v_tile as usize;
    if (b.corpse_tile[ctu] & CORPSE_PRESENT) == 0 || (b.corpse_tile[ctu] & CORPSE_GUARD) != 0 {
        return;
    }
    let pending_res = (0..(b.n_self_res as usize).min(16)).any(|k| b.self_res[k].1 == v_tile);
    if pending_res {
        return;
    }
    // Consume the corpse
    b.corpse_tile[ctu] = 0;
    b.corpse_max_hp[ctu] = 0;
    b.corpse_armor[ctu] = 0;
    b.corpse_armor_parts[ctu] = [-1; 4];

    let blunt_raw = 2 * ((c_hp * (0.20 + (w as f32) / 400.0)).floor().max(1.0) as i32);
    let cut_raw = 2 * ((c_arm * 0.25).floor().max(0.0) as i32);
    let mut targets: [usize; MAX_ACTORS] = [0; MAX_ACTORS];
    let mut nt = 0usize;
    for i in 0..b.n_actors {
        if b.actors[i].alive() && !b.actors[i].non_combatant() && b.actors[i].side != v_side
            && b.map.tile_dist(v_tile, b.actors[i].tile) <= 2
        {
            targets[nt] = i;
            nt += 1;
        }
    }
    let mor_diff = -(w / 5);
    for idx in 0..nt {
        let ti = targets[idx];
        if !b.actors[ti].alive() { continue; }
        apply_corpse_blast_stage(b, victim_uid, ti, blunt_raw, 1.0, true);
        if cut_raw > 0 && b.actors[ti].alive() {
            apply_corpse_blast_stage(b, victim_uid, ti, cut_raw, 1.5, false);
        }
        if b.actors[ti].alive() {
            // Exact `tier_combat.nut:108-120` (`applyTierStagger`): 1 turn if unacted, 2 turns if turn already started/done.
            let stag_t: i8 = if b.actors[ti].turn_started != 0 || b.actors[ti].is_turn_done != 0 { 2 } else { 1 };
            b.actors[ti].stagger_turns = b.actors[ti].stagger_turns.max(stag_t);
            b.actors[ti].effects |= EFF_STAGGERED;
            check_morale_dir(b, ti, -1, mor_diff);
        }
    }
}

/// Gen 88 (#31): Drain deferred Pale Death Burst queue in strict FIFO order (matches `+1 ms` `Time.scheduleEvent`).
pub fn flush_pending_death_bursts(b: &mut FlatBattleState) {
    let mut guard = 0usize;
    while b.n_pending_death_bursts > 0 && guard < 16 {
        guard += 1;
        let entry = b.pending_death_bursts[0];
        let rem = (b.n_pending_death_bursts as usize).min(b.pending_death_bursts.len());
        for k in 1..rem {
            b.pending_death_bursts[k - 1] = b.pending_death_bursts[k];
        }
        b.pending_death_bursts[rem - 1] = (0, -1, 0, 0, 0, 0, 0);
        b.n_pending_death_bursts = (rem - 1) as u8;

        let (dead_uid, v_tile, v_side, _flags, w, c_hp, c_arm) = entry;
        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
        trigger_pale_death_burst(
            b,
            dead_uid as usize,
            v_tile,
            v_side,
            w as i32,
            c_hp.max(1) as f32,
            c_arm.max(0) as f32,
        );
        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
    }
}

/// Negative morale check convenience wrapper.
#[inline]
pub fn check_morale(b: &mut FlatBattleState, uid: usize, mod_val: i32) {
    check_morale_dir(b, uid, -1, mod_val);
}

/// Handle actor death, corpse drop, Berserk/KF/BattleFlow/SoulSiphon/Sanguinary/Bloodlust,
/// undead self-resurrection scheduling, and morale cascade.
pub fn on_actor_killed_ext(
    b: &mut FlatBattleState,
    killer_uid: Option<usize>,
    victim_uid: usize,
    decapitated: bool,
    is_cleaver_melee: bool,
    is_fatality: bool,
) {
    let v_tile = b.actors[victim_uid].tile;
    let v_side = b.actors[victim_uid].side;
    let v_fac = b.actors[victim_uid].faction;
    let v_xp = b.actors[victim_uid].xp_val;
    let v_flags = b.actors[victim_uid].flags;
    let v_flags2 = b.actors[victim_uid].flags2;
    let v_skel = (v_flags & FL_SKELETON) != 0;
    let v_ghost = (b.actors[victim_uid].effects & EFF_GHOST_RACIAL) != 0;
    let v_sum = b.actors[victim_uid].is_summon();
    let v_soulbound = (v_flags2 & FL2_SOULBOUND_CORPSE_SRC) != 0;
    let v_hp_max = b.actors[victim_uid].hp_max;
    if let Some(uid) = killer_uid {
        let killer = &mut b.actors[uid];
        if killer.side != v_side && killer.alive() {
            if killer.pale.followers & FOLLOWER_BLOOD != 0 {
                killer.hp = (killer.hp + 10).min(killer.hp_max);
                killer.fat = (killer.fat - 8).max(0);
            }
            if killer.pale.followers & FOLLOWER_BLOOD_FEAST != 0 {
                killer.pale.followers &= !FOLLOWER_BLOOD_FEAST;
                killer.hp = (killer.hp + 20).min(killer.hp_max);
                killer.fat = (killer.fat - 10).max(0);
            }
        }
    }
    if let Some(uid) = killer_uid {
        crate::policy::spread_ghost_grief(b, uid);
    }
    let v_arm = b.actors[victim_uid].body_arm.max(0);
    let v_valid_attr = b.actors[victim_uid].effective_tgt_attr() >= 0.5;
    let v_was_charm_caster = (b.actors[victim_uid].tac_abil_mask & TAC_MON_CHARM) != 0;
    let v_had_fly_swarm = (b.actors[victim_uid].perks & PERK_NECRO_FLY_SWARM) != 0;
    let v_had_death_burst = (b.actors[victim_uid].effects2 & EFF2_PALE_DEATH_BURST) != 0 && b.actors[victim_uid].death_burst_used == 0;
    let v_swallowed = b.actors[victim_uid].swallowed_uid;

    // Gen 88 (#37): Unlink Cover Ally before clearing alive flag
    clear_cover_ally_link(b, victim_uid);

    b.actors[victim_uid].flags &= !FL_ALIVE;
    b.actors[victim_uid].hp = 0;
    b.actors[victim_uid].is_turn_done = 1;
    b.actors[victim_uid].effects &= !EFF_HEX_MASTER;
    b.actors[victim_uid].hex_link_uid = -1;
    b.actors[victim_uid].hex_turns = 0;
    b.actors[victim_uid].swallowed_uid = -1;
    // Gen 88 (#39): Per-actor Gain Ground tiles ONLY for active killer on adjacent kill (never leaks across actors!)
    if let Some(ku) = killer_uid {
        if ku < b.n_actors
            && b.actors[ku].alive()
            && b.active_uid == ku as i16
            && v_tile >= 0
            && b.map.tile_dist(b.actors[ku].tile, v_tile) == 1
        {
            b.actors[ku].add_gain_ground_tile(v_tile);
        }
    }
    // Gen 88 (#43): Master death clears Fly Swarm minion status on all owned minions
    if v_had_fly_swarm {
        for i in 0..b.n_actors {
            if b.actors[i].master_uid == victim_uid as i16 {
                b.actors[i].perks2 &= !PERK2_FLY_SWARM_MINION;
            }
        }
    }
    // Gen 88 (#23): Per-caster uncharm on Hexe death (never uncharms victims of other living Hexen!)
    let any_other_charm_caster = (0..b.n_actors).any(|i| {
        i != victim_uid && b.actors[i].alive() && (b.actors[i].tac_abil_mask & TAC_MON_CHARM) != 0
    });
    for i in 0..b.n_actors {
        if b.actors[i].alive() && (b.actors[i].effects & EFF_CHARMED) != 0 {
            let match_caster = b.actors[i].charmed_by_uid == victim_uid as i16
                || (v_was_charm_caster && b.actors[i].charmed_by_uid < 0 && !any_other_charm_caster);
            if match_caster {
                b.actors[i].effects &= !EFF_CHARMED;
                b.actors[i].charm_turns = 0;
                b.actors[i].charmed_by_uid = -1;
                b.actors[i].side = b.actors[i].orig_side;
            }
        }
    }
    let mut dropped_corpse = false;
    if v_tile >= 0 && (v_tile as usize) < b.map.n_tiles && b.occ_actor[v_tile as usize] == victim_uid as i16 {
        b.occ_actor[v_tile as usize] = -1;
        // Release brother swallowed by a Tier-3 Nachzehrer directly onto its vacated tile!
        if v_swallowed >= 0 && (v_swallowed as usize) < b.n_actors && b.actors[v_swallowed as usize].alive() {
            let sw = v_swallowed as usize;
            b.actors[sw].effects &= !EFF_SWALLOWED;
            b.actors[sw].tile = v_tile;
            b.occ_actor[v_tile as usize] = sw as i16;
        }
        if !decapitated && !v_ghost && !v_sum && (!v_skel || v_soulbound) {
            let victim = &b.actors[victim_uid];
            let is_self_res_corpse = (v_flags & FL_IS_ZOMBIE) != 0 && (v_flags2 & FL2_HAS_SELF_RES) == 0;
            let is_high_wep = victim.is_2h() || victim.dmg_max >= 65;
            b.corpse_tile[v_tile as usize] = CORPSE_PRESENT
                | if v_soulbound { CORPSE_SOULBIND } else { 0 }
                | if is_self_res_corpse { CORPSE_SELF_RES } else { 0 }
                | if is_high_wep { CORPSE_HIGH_WEP } else { 0 };
            b.corpse_max_hp[v_tile as usize] = v_hp_max.max(1);
            b.corpse_armor[v_tile as usize] = v_arm;
            b.corpse_armor_parts[v_tile as usize] = [
                victim.head_arm.max(0), v_arm, victim.head_arm_max.max(0), victim.body_arm_max.max(0),
            ];
            dropped_corpse = true;
        }
    }
    if v_side == 1 {
        b.p_kills += 1;
    } else {
        b.e_kills += 1;
    }

    // Undead Self-Resurrection scheduling BEFORE Death Burst so `isPendingResurrection` skips scheduled corpses (#31)!
    if (v_flags & FL_IS_ZOMBIE) != 0 && (v_flags2 & FL2_HAS_SELF_RES) == 0 && !v_sum && v_tile >= 0 {
        let is_hero = (v_flags2 & FL2_ZOMBIE_HERO) != 0;
        let is_knight = (v_flags2 & FL2_ZOMBIE_KNIGHT) != 0;
        let res_chance = if is_hero {
            90
        } else if decapitated {
            0
        } else if is_knight {
            60
        } else {
            66
        };
        if res_chance > 0 && (b.n_self_res as usize) < 16 && b.rng.randint(1, 100) <= res_chance {
            let due = b.round + (b.rng.randint(1, 2) as u16);
            let idx = b.n_self_res as usize;
            b.self_res[idx] = (due, v_tile, victim_uid as i16, if decapitated { 1 } else { 0 });
            b.n_self_res += 1;
        }
    }
    if v_had_death_burst && dropped_corpse && v_tile >= 0 {
        b.actors[victim_uid].death_burst_used = 1;
        let n_pb = b.n_pending_death_bursts as usize;
        if n_pb < b.pending_death_bursts.len() {
            let w_snap = if b.actors[victim_uid].will > 0 {
                b.actors[victim_uid].will
            } else {
                (b.actors[victim_uid].brav - 20).max(0)
            };
            b.pending_death_bursts[n_pb] = (
                victim_uid as u16,
                v_tile,
                v_side,
                0,
                w_snap,
                v_hp_max.max(1),
                v_arm,
            );
            b.n_pending_death_bursts = (n_pb + 1) as u8;
        }
    }

    if let Some(ku) = killer_uid {
        if b.actors[ku].alive() {
            if (b.actors[ku].perks & PERK_BERSERK) != 0 && b.actors[ku].berserk_spent == 0 {
                b.actors[ku].berserk_spent = 1;
                let max_ap = b.actors[ku].dynamic_ap_max();
                b.actors[ku].ap = (b.actors[ku].ap + 4).min(max_ap);
            }
            // Local `bgp_seal_vanguard_effect.nut`: first kill per turn without shield restores +4 AP (capped at ap_max)
            if (b.actors[ku].effects & EFF_BGP_SEAL_VANGUARD) != 0
                && (b.actors[ku].effects & EFF_VANGUARD_KILL_USED) == 0
                && !b.actors[ku].has_shield()
            {
                b.actors[ku].effects |= EFF_VANGUARD_KILL_USED;
                let max_ap = b.actors[ku].dynamic_ap_max();
                b.actors[ku].ap = (b.actors[ku].ap + 4).min(max_ap);
            }
            if (b.actors[ku].perks & PERK_KILLING_FRENZY) != 0 {
                b.actors[ku].kf_turns = 2;
            }
            if (b.actors[ku].perks & PERK_BATTLE_FLOW) != 0 && b.actors[ku].battle_flow_spent == 0 && b.actors[ku].uses_fatigue() {
                b.actors[ku].battle_flow_spent = 1;
                let rec = ((b.actors[ku].base_stamina as f32) * 0.10).round() as i16;
                b.actors[ku].fat = (b.actors[ku].fat - rec).max(0);
            }
            if (b.actors[ku].perks & PERK_PALE_SOUL_SIPHON) != 0 {
                b.actors[ku].hp = (b.actors[ku].hp + 20).min(b.actors[ku].hp_max);
                if b.actors[ku].uses_fatigue() {
                    b.actors[ku].fat = (b.actors[ku].fat - 20).max(0);
                }
            }
            // Exact Reforged `perk.rf_sanguinary` (#25: +3 AP on cleaver fatality, max 2/turn, max 1/attack skill!)
            // & `perk.rf_bloodlust` (+2 stacks on cleaver fatality, MaxStacks = 2!)
            if is_cleaver_melee && is_fatality && v_valid_attr {
                if (b.actors[ku].perks2 & PERK2_SANGUINARY) != 0
                    && b.actors[ku].sanguinary_uses > 0
                    && b.actors[ku].sanguinary_last_seq != b.skill_exec_seq
                {
                    b.actors[ku].sanguinary_uses -= 1;
                    b.actors[ku].sanguinary_last_seq = b.skill_exec_seq;
                    let max_ap = b.actors[ku].dynamic_ap_max();
                    b.actors[ku].ap = (b.actors[ku].ap + 3).min(max_ap);
                }
                if (b.actors[ku].perks2 & PERK2_BLOODLUST) != 0 {
                    b.actors[ku].bloodlust_stacks = (b.actors[ku].bloodlust_stacks + 2).min(2);
                }
            }
            // Exact Orc Berserker kill rage (`engine.py:4202-4205`: +10% dmg up to 1.60x, *0.92 dmg taken down to 0.55x)
            if (b.actors[ku].flags2 & FL2_IS_ORC_BERSERKER) != 0 {
                b.actors[ku].effects |= EFF_BERSERKER_RAGE;
                b.actors[ku].berserk_rage_stacks = b.actors[ku].berserk_rage_stacks.saturating_add(1).min(6);
                b.actors[ku].dmg_tot_mult = (b.actors[ku].dmg_tot_mult + 0.10).min(1.60);
                b.actors[ku].recv_tot = (b.actors[ku].recv_tot * 0.92).max(0.55);
            }
        }
    }

    // Exact Reforged `mod_reforged/hooks/entity/tactical/actor.nut:222-246` XP-ratio + distance morale cascade
    if v_tile >= 0 && !v_sum && v_xp > 1 && v_valid_attr {
        let k_side = killer_uid.map(|ku| b.actors[ku].side);
        for i in 0..b.n_actors {
            if i == victim_uid || !b.actors[i].alive() || b.actors[i].is_undead() { continue; }
            let d = b.map.tile_dist(b.actors[i].tile, v_tile).max(0) as f32;
            let xp_ratio = (v_xp as f32) / (b.actors[i].xp_val.max(1) as f32);
            if b.actors[i].side == v_side && b.actors[i].faction == v_fac {
                let diff = (15.0 - (v_xp as f32) * 0.08 * xp_ratio + d.powf(1.35)).round() as i32;
                check_morale_dir(b, i, -1, diff);
            } else if b.actors[i].side != v_side && (k_side.is_none() || k_side == Some(b.actors[i].side)) {
                let mut diff = -25.0 + (v_xp as f32) * 0.06 * xp_ratio - d.powf(1.35);
                if Some(i) == killer_uid {
                    diff += 15.0;
                }
                check_morale_dir(b, i, 1, diff.round() as i32);
            }
        }
    }
    if b.death_burst_defer_depth == 0 && b.n_pending_death_bursts > 0 {
        flush_pending_death_bursts(b);
    }
}

#[inline]
pub fn on_actor_killed(b: &mut FlatBattleState, killer_uid: Option<usize>, victim_uid: usize, decapitated: bool) {
    on_actor_killed_ext(b, killer_uid, victim_uid, decapitated, false, decapitated);
}

/// Resolve one combat attack roll & damage application (consumes AP/Fatigue/Ammo).
pub fn execute_attack(b: &mut FlatBattleState, atk_uid: usize, tgt_uid: usize, prof: &AttackProfile) -> bool {
    if atk_uid >= b.n_actors || tgt_uid >= b.n_actors { return false; }
    if !prof.later_hit && !prof.is_whirl_extra {
        b.skill_exec_seq = b.skill_exec_seq.wrapping_add(1).max(1);
    }
    let executed = if !prof.cascade || prof.nether_step || prof.ghost_touch || prof.is_aoe || prof.is_stun || prof.is_disarm
        || prof.is_decap || prof.is_knockback || prof.is_hook || prof.is_pummel || prof.is_repel || prof.is_puncture {
        execute_attack_hit(b, atk_uid, tgt_uid, prof)
    } else {
        let a = &b.actors[atk_uid];
        let chk_fat = if prof.fat_is_final { prof.fat_cost } else { a.active_skill_fat_cost(prof.fat_cost) };
        if a.ap < prof.ap_cost || (a.uses_fatigue() && a.fat + chk_fat > a.fat_max) {
            return false;
        }
        let mut hit_profile = *prof;
        hit_profile.dmg_mult /= 3.0;
        hit_profile.use_shield = false;
        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
        let mut hit = execute_attack_hit(b, atk_uid, tgt_uid, &hit_profile);
        hit_profile.ap_cost = 0;
        hit_profile.fat_cost = 0;
        hit_profile.later_hit = true;
        for _ in 1..3 {
            if !b.actors[atk_uid].alive() || !b.actors[tgt_uid].alive() { break; }
            hit |= execute_attack_hit(b, atk_uid, tgt_uid, &hit_profile);
        }
        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
        if b.death_burst_defer_depth == 0 {
            flush_pending_death_bursts(b);
        }
        hit
    };
    // Gen 88 (#49): `perk.rf_whirling_death` stacks uncapped even on miss (if both alive), and on active 1H flail turn
    // fires a free 0.50x attack against a random adjacent lower-reach enemy != primary target!
    if executed
        && !prof.is_ranged
        && !prof.later_hit
        && !prof.is_whirl_extra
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
                        && (b.map.levels[nb as usize] - my_lvl).abs() <= 1
                    {
                        let eu = b.occ_actor[nb as usize] as usize;
                        if eu != tgt_uid
                            && b.actors[eu].alive()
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
                    let pick = cands[b.rng.randint(0, (nc - 1) as i32) as usize];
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
    executed
}

fn execute_attack_hit(b: &mut FlatBattleState, atk_uid: usize, tgt_uid: usize, prof: &AttackProfile) -> bool {
    if !b.actors[atk_uid].alive() || !b.actors[tgt_uid].alive() {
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
    if b.actors[atk_uid].uses_fatigue() && b.actors[atk_uid].fat + eff_fat > b.actors[atk_uid].fat_max {
        return false;
    }
    // `actives.lunge`: verify unrooted + valid adjacent empty landing tile, teleport attacker ignoring ZoC before attack roll!
    if prof.is_lunge {
        if b.actors[atk_uid].is_rooted() {
            return false;
        }
        let old_t = b.actors[atk_uid].tile;
        let lunge_dest = find_lunge_dest(b, old_t, b.actors[tgt_uid].tile);
        if lunge_dest < 0 {
            return false;
        }
        if old_t >= 0 && (old_t as usize) < b.map.n_tiles {
            b.occ_actor[old_t as usize] = -1;
        }
        b.occ_actor[lunge_dest as usize] = atk_uid as i16;
        b.actors[atk_uid].tile = lunge_dest;
        b.actors[atk_uid].tiles_moved += 1;
        b.actors[atk_uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
        b.actors[atk_uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
        clear_cover_ally_link(b, atk_uid);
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
    if b.actors[atk_uid].uses_fatigue() {
        b.actors[atk_uid].fat = (b.actors[atk_uid].fat + eff_fat).min(b.actors[atk_uid].fat_max);
    }
    if !prof.later_hit && !prof.is_free_counter {
        apply_fly_swarm_action_fatigue(b, atk_uid);
    }
    b.actors[atk_uid].used_skill = 1;
    if !prof.later_hit && !prof.is_free_counter {
        b.actors[atk_uid].passing_step_ready = 0;
    }
    on_actor_used_active_skill(b, atk_uid, prof.is_free_counter || prof.later_hit);
    let had_cheap_trick = (b.actors[atk_uid].effects & EFF_CHEAP_TRICK) != 0;
    let had_between_eyes = !prof.is_ranged && (b.actors[atk_uid].effects & EFF_BETWEEN_THE_EYES) != 0;

    // Ammo / reload state
    if prof.is_ranged {
        if (b.actors[atk_uid].flags & FL_IS_XBOW) != 0 {
            b.actors[atk_uid].flags &= !FL_IS_LOADED;
        } else if b.actors[atk_uid].ammo > 0 {
            b.actors[atk_uid].ammo -= 1;
        }
    }

    // Ranged cover diversion check (75% blocked by intervening unit; Bullseye 50%; `rf_take_aim` zeroes cover!)
    let mut actual_tgt = tgt_uid;
    let mut ranged_unobstructed = true;
    if prof.is_ranged {
        let used_ta = (b.actors[atk_uid].effects & EFF_TAKE_AIM) != 0 && (b.actors[atk_uid].flags & FL_IS_XBOW) != 0;
        b.actors[atk_uid].effects &= !EFF_TAKE_AIM;
        if !used_ta {
            if let Some(bu) = find_ranged_cover_blocker(b, atk_uid, tgt_uid) {
                ranged_unobstructed = false;
                let div_pct = if (b.actors[atk_uid].perks & PERK_BULLSEYE) != 0 { 50 } else { 75 };
                if b.rng.randint(1, 100) <= div_pct {
                    actual_tgt = bu;
                }
            }
        }
    }

    // Overwhelm applies even on miss!
    if (b.actors[atk_uid].perks & PERK_OVERWHELM) != 0 && b.actors[actual_tgt].is_turn_done == 0 {
        b.actors[actual_tgt].overwhelm_stacks = (b.actors[actual_tgt].overwhelm_stacks + 1).min(5);
    }

    // Local `bgp_graft_bone_effect`: Bone Thorns reflects piercing HP damage on ANY hostile melee attack (hit OR miss!)
    if !prof.is_ranged
        && b.actors[actual_tgt].bone_arm_pool > 0
        && b.actors[actual_tgt].bone_thorns > 0
        && b.actors[atk_uid].side != b.actors[actual_tgt].side
    {
        let thorns = b.actors[actual_tgt].bone_thorns;
        b.actors[atk_uid].hp -= thorns;
        if b.actors[actual_tgt].side == 0 { b.p_dmg += thorns as i32; } else { b.e_dmg += thorns as i32; }
        if b.actors[atk_uid].hp <= 0 {
            if (b.actors[atk_uid].perks & PERK_PALE_UNLIFE) != 0 && b.actors[atk_uid].unlife_used == 0 {
                b.actors[atk_uid].unlife_used = 1;
                b.actors[atk_uid].hp = ((b.actors[atk_uid].hp_max as f32) * 0.30).floor().max(1.0) as i16;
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
            }
            if b.actors[atk_uid].hp <= 0 {
                on_actor_killed(b, Some(actual_tgt), atk_uid, false);
                return true;
            }
        }
    }

    // Gen 88 (#17): Lock Exploit Opening hit/damage eligibility BEFORE any mask clearing!
    let had_exploit = !prof.is_ranged
        && (b.actors[atk_uid].perks2 & PERK2_EXPLOIT_OPENING) != 0
        && (b.actors[atk_uid].exploit_mask & (1u64 << (actual_tgt.min(63)))) != 0;
    let hc = calc_hitchance(b, atk_uid, actual_tgt, prof);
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
        && zoc_count_at(b, b.actors[atk_uid].tile, b.actors[atk_uid].side) == 0
    {
        b.actors[atk_uid].bolster_last_seq = b.skill_exec_seq;
        let at = b.actors[atk_uid].tile as usize;
        let asd = b.actors[atk_uid].side;
        let afac = b.actors[atk_uid].faction;
        for d_bol in 0..6 {
            let nb = b.map.neighbors[at][d_bol];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                if b.actors[au].alive()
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
    let roll = b.rng.randint(1, 100);
    if !prof.no_hitchance && roll > hc {
        // Gen 88 (#54): Offensive Bearded Blade disarm roll runs even on miss!
        if had_atk_bearded
            && b.actors[actual_tgt].alive()
            && b.actors[actual_tgt].pri_is_wep != 0
            && (b.actors[actual_tgt].flags & FL_IMM_DISARM) == 0
            && b.rng.randint(1, 100) <= hc
        {
            let dur = if b.active_uid == actual_tgt as i16 { 2 } else { 1 };
            b.actors[actual_tgt].disarm_turns = b.actors[actual_tgt].disarm_turns.max(dur);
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
                b.actors[atk_uid].disarm_turns = b.actors[atk_uid].disarm_turns.max(dur);
            }
        }
        // Gen 87 Pillar 2: Authentic defender dodge / shield-block fatigue ledger (+5 dodge, +10 shield block on AoO/melee).
        if !prof.is_ranged && b.actors[actual_tgt].uses_fatigue() {
            let block_fat: i16 = if b.actors[actual_tgt].has_shield() && prof.use_shield {
                let (sh_m, _) = b.actors[actual_tgt].shield_live_def();
                if sh_m > 0 && roll <= (hc + sh_m).min(100) { 10 } else { 5 }
            } else {
                5
            };
            b.actors[actual_tgt].fat = (b.actors[actual_tgt].fat + block_fat).min(b.actors[actual_tgt].fat_max);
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
                    b.actors[atk_uid].pale.chill_turns = 2;
                }
                if traits & GHOST_MIST_WARD != 0 && b.actors[atk_uid].uses_fatigue() {
                    b.actors[atk_uid].fat = (b.actors[atk_uid].fat + 8).min(b.actors[atk_uid].fat_max);
                }
            }
        }
        if (b.actors[atk_uid].perks & PERK_FAST_ADAPTION) != 0 {
            b.actors[atk_uid].fa_stacks = (b.actors[atk_uid].fa_stacks + 1).min(5);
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
        // Pale Corpse Shot leaves a usable 100% Pale Shot corpse even on miss!
        if prof.is_corpse_shot {
            let tt = b.actors[actual_tgt].tile;
            if tt >= 0 && (tt as usize) < b.map.n_tiles && b.corpse_tile[tt as usize] == 0 {
                b.corpse_tile[tt as usize] = 1 | 4;
                b.corpse_max_hp[tt as usize] = 90;
                b.corpse_armor[tt as usize] = 0;
                b.corpse_armor_parts[tt as usize] = [0; 4];
            }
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
            let mut p_rip = AttackProfile::primary_of(&b.actors[actual_tgt]);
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
            let eg_2h_active = (tgt_a.perks2 & PERK2_EN_GARDE) != 0
                && tgt_a.is_2h()
                && (tgt_a.flags2 & FL2_HAS_SWORD_WEP) != 0
                && tgt_a.is_turn_done != 0
                && (!tgt_a.uses_fatigue() || (tgt_a.fat_max - tgt_a.fat) >= 15 || tgt_a.sm_stance == 3);
            let aoo_fat = tgt_a.active_skill_fat_cost(tgt_a.pri_fat as i16);
            let has_rebuke_perk = (tgt_a.perks2 & PERK2_REBUKE) != 0 && tgt_a.rebuke_last_seq != b.skill_exec_seq;
            let reb_eligible = has_rebuke_perk
                && (tgt_a.has_shield() || !tgt_a.uses_fatigue() || (tgt_a.fat_max - tgt_a.fat) >= aoo_fat);
            let reb_ch = ((if reb_eligible { if tgt_a.has_shield() { 40 } else { 25 } } else { 0 })
                + if eg_2h_active { 15 } else { 0 })
                .min(100);
            if reb_ch > 0 && b.rng.randint(1, 100) <= reb_ch {
                if reb_eligible {
                    b.actors[actual_tgt].rebuke_last_seq = b.skill_exec_seq;
                    if !b.actors[actual_tgt].has_shield()
                        && !eg_2h_active
                        && b.actors[actual_tgt].uses_fatigue()
                        && !roll_morale_check(b, actual_tgt, 0)
                    {
                        b.actors[actual_tgt].fat = (b.actors[actual_tgt].fat + aoo_fat).min(b.actors[actual_tgt].fat_max);
                    }
                }
                let mut p_reb = AttackProfile::primary_of(&b.actors[actual_tgt]);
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
        return true;
    }

    // Hit!
    b.actors[actual_tgt].effects &= !EFF_SLEEPING;
    // Gen 88 (#54): Offensive Bearded Blade independent disarm roll on hit!
    if had_atk_bearded
        && b.actors[actual_tgt].alive()
        && b.actors[actual_tgt].pri_is_wep != 0
        && (b.actors[actual_tgt].flags & FL_IMM_DISARM) == 0
        && b.rng.randint(1, 100) <= hc
    {
        let dur = if b.active_uid == actual_tgt as i16 { 2 } else { 1 };
        b.actors[actual_tgt].disarm_turns = b.actors[actual_tgt].disarm_turns.max(dur);
    }
    if (prof.sec_flags & SEC_FL_SHIELD_BREAK) != 0 && b.actors[actual_tgt].has_shield() {
        let s_dmg = (b.actors[atk_uid].sh_dmg as i16).max(32);
        b.actors[actual_tgt].sh_cond = (b.actors[actual_tgt].sh_cond - s_dmg).max(0);
        if b.actors[actual_tgt].sh_cond <= 0 {
            b.actors[actual_tgt].flags &= !FL_HAS_SHIELD;
            b.actors[actual_tgt].effects &= !EFF_SHIELDWALL;
            b.actors[actual_tgt].sh_mdef = 0;
            b.actors[actual_tgt].sh_rdef = 0;
            validate_cover_ally_links(b, actual_tgt);
        }
    }
    if b.actors[actual_tgt].uses_fatigue() {
        b.actors[actual_tgt].fat = (b.actors[actual_tgt].fat + 5).min(b.actors[actual_tgt].fat_max);
    }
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
        if (b.actors[actual_tgt].flags & FL_IMM_DISARM) == 0 {
            b.actors[actual_tgt].disarm_turns = b.actors[actual_tgt].disarm_turns.max(1);
        }
        return true;
    }
    if prof.is_knockback || prof.is_repel {
        if (b.actors[actual_tgt].flags & FL_IMM_KB) == 0 && !b.actors[actual_tgt].is_rooted() && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0 {
            let at = b.actors[atk_uid].tile;
            let tt = b.actors[actual_tgt].tile;
            let mut push_t: i16 = -1;
            let mut best_d = b.map.tile_dist(at, tt);
            for dir in 0..6 {
                let nb = b.map.neighbors[tt as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                    if (b.map.levels[nb as usize] - b.map.levels[tt as usize]).abs() <= 1 {
                        let nd = b.map.tile_dist(at, nb);
                        if nd > best_d {
                            best_d = nd;
                            push_t = nb;
                        }
                    }
                }
            }
            if push_t >= 0 {
                b.occ_actor[tt as usize] = -1;
                b.occ_actor[push_t as usize] = actual_tgt as i16;
                b.actors[actual_tgt].tile = push_t;
                b.actors[actual_tgt].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
            }
        }
        if prof.is_repel {
            b.actors[actual_tgt].stagger_turns = b.actors[actual_tgt].stagger_turns.max(1);
            b.actors[actual_tgt].effects |= EFF_STAGGERED;
        }
        return true;
    }
    if prof.is_shield_bash {
        if (b.actors[actual_tgt].flags2 & FL2_IMM_DAZE) == 0 {
            b.actors[actual_tgt].daze_turns = b.actors[actual_tgt].daze_turns.max(2);
            b.actors[actual_tgt].effects |= EFF_DAZED;
        }
        return true;
    }
    if prof.is_hook {
        if (b.actors[actual_tgt].flags & FL_IMM_KB) == 0 && !b.actors[actual_tgt].is_rooted() && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0 {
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
                b.occ_actor[tt as usize] = -1;
                b.occ_actor[pull_t as usize] = actual_tgt as i16;
                b.actors[actual_tgt].tile = pull_t;
                b.actors[actual_tgt].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                b.actors[actual_tgt].stagger_turns = b.actors[actual_tgt].stagger_turns.max(1);
                b.actors[actual_tgt].effects |= EFF_STAGGERED;
            }
        }
        return true;
    }

    // Pale Corpse Shot leaves a usable 100% Pale Shot corpse at target tile!
    if prof.is_corpse_shot {
        let tt = b.actors[actual_tgt].tile;
        if tt >= 0 && (tt as usize) < b.map.n_tiles && b.corpse_tile[tt as usize] == 0 {
            b.corpse_tile[tt as usize] = 1 | 4;
            b.corpse_max_hp[tt as usize] = 90;
            b.corpse_armor[tt as usize] = 0;
                b.corpse_armor_parts[tt as usize] = [0; 4];
        }
    }

    // Standard damage roll (1:1 synced with `expected_damage_against`; exact 20-30 for `pale_corpse_shot.nut`)
    let mut base_roll = if prof.ghost_touch { b.rng.randint(15, 25) as f32 } else if prof.is_corpse_shot {
        b.rng.randint(20, 30) as f32
    } else {
        b.rng.randint(b.actors[atk_uid].dmg_min as i32, b.actors[atk_uid].dmg_max as i32) as f32
    };
    if !prof.ghost_touch && !prof.nether_step && b.actors[atk_uid].pri_is_overhead != 0 && !prof.is_ranged && !prof.is_stun && !prof.is_aoe && !prof.is_crush_armor {
        base_roll += 20.0;
    }
    let had_ijug_chg = !prof.is_ranged && (b.actors[atk_uid].effects & EFF_IJUG_CHARGED) != 0;
    if had_ijug_chg {
        b.actors[atk_uid].effects &= !EFF_IJUG_CHARGED;
        base_roll += (b.actors[atk_uid].ijug_dmg.max(6)) as f32;
    }
    let mut mult = prof.dmg_mult
        * b.actors[atk_uid].dmg_tot_mult
        * if prof.is_ranged { b.actors[atk_uid].ranged_mult } else { b.actors[atk_uid].melee_mult };
    mult *= pale_attack_mult(b, atk_uid, actual_tgt, prof.is_ranged);
    if !prof.is_split_man && b.actors[atk_uid].pri_is_split_man != 0 && !prof.is_ranged && !prof.is_aoe { mult *= 1.35; }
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
    if !prof.is_ranged && (b.actors[atk_uid].possessed_turns > 0 || (b.actors[atk_uid].effects & EFF_POSSESSED) != 0) {
        mult *= 1.25;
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
    if (b.actors[atk_uid].effects & EFF_DAZED) != 0 || b.actors[atk_uid].daze_turns > 0 { mult *= 0.75; }
    if (b.actors[atk_uid].effects & EFF_DEEP_IMPACT) != 0 { mult *= b.actors[atk_uid].deep_impact_mult(); }
    if had_cheap_trick { mult *= 0.50; }
    if (b.actors[atk_uid].effects & EFF_DENTED_ARMOR) != 0 { mult *= 0.80; }
    if !prof.is_ranged && (b.actors[atk_uid].effects & EFF_MUSHROOMS) != 0 { mult *= 1.40; }
    if (b.actors[actual_tgt].effects & EFF_BGP_SEAL_CENTER) == 0
        && (b.actors[actual_tgt].flags & (FL_BEAST | FL_SUMMON)) == 0
        && b.actors[actual_tgt].tile >= 0
    {
        let tt_seal = b.actors[actual_tgt].tile as usize;
        let ts_seal = b.actors[actual_tgt].side;
        for dir in 0..6 {
            let nb = b.map.neighbors[tt_seal][dir];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let ou = b.occ_actor[nb as usize] as usize;
                let oa = &b.actors[ou];
                if oa.alive() && oa.side == ts_seal && !oa.is_stunned() && oa.morale != MORALE_FLEEING && (oa.effects & EFF_BGP_SEAL_CENTER) != 0 {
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
    eff_dir_add += pale_direct_bonus(&b.actors[atk_uid], &b.actors[actual_tgt], prof);
    if (prof.sec_flags & SEC_FL_DEATHBLOW) != 0 && deathblow_applies(&b.actors[actual_tgt]) {
        eff_dir_add += 0.20;
    }
    if (b.actors[atk_uid].effects & EFF_BGP_VESSEL) != 0 {
        eff_dir_add += 0.12;
    }
    if (b.actors[atk_uid].effects & EFF_BGP_SEAL_SHADOW) != 0
        && b.actors[actual_tgt].hp >= b.actors[actual_tgt].hp_max
        && b.actors[actual_tgt].body_arm >= b.actors[actual_tgt].body_arm_max
        && b.actors[actual_tgt].head_arm >= b.actors[actual_tgt].head_arm_max
    {
        eff_dir_add += 0.20;
    }
    if !prof.is_puncture && !prof.is_ranged && !prof.is_aoe && prof.max_r == 1 && (b.actors[atk_uid].perks & PERK_DUELIST) != 0 && b.actors[atk_uid].pri_is_wep != 0 {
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
    // Exact Reforged `special.rf_direct_damage_limiter`
    let raw_dir = (prof.dir_mult + eff_dir_add).max(0.0);
    let dir_m = if prof.dir_mult < 0.999 && raw_dir > 0.95 {
        let p_full = ((raw_dir - 0.95).min(0.95) * 100.0).round() as i32;
        if b.rng.randint(1, 100) <= p_full { 1.0 } else { 0.95 }
    } else {
        raw_dir.min(1.0)
    };
    let tgt_imm_head = (b.actors[actual_tgt].perks2 & PERK2_IMM_HEAD) != 0;
    let mut consumed_hh = false;
    let is_head = if prof.is_knee_arrow {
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
        let mut eff_hc = b.actors[atk_uid].head_chance as i32;
        if had_between_eyes {
            eff_hc += (0.5 * b.actors[atk_uid].effective_msk_float()).round() as i32;
        }
        if !prof.is_ranged && is_devastating_blow {
            eff_hc += 35;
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
        !tgt_imm_head && b.rng.randint(1, 100) <= eff_hc.clamp(0, 100)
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
        base_roll * mult * if prof.ghost_touch { 1.0 } else { b.actors[atk_uid].dmg_reg_mult }
    };
    if !prof.is_ranged {
        b.actors[atk_uid].pale.phase_turns = 0;
    }
    let adjacent_enemy = b.actors[atk_uid].side != b.actors[actual_tgt].side
        && b.map.tile_dist(b.actors[atk_uid].tile, b.actors[actual_tgt].tile) == 1;
    if block_ghost_hit(b, atk_uid, actual_tgt, prof, raw_reg > 0.0 || prof.is_crush_armor) {
        if adjacent_enemy && b.actors[actual_tgt].pale.traits & GHOST_VOID_DUALITY != 0 {
            b.actors[atk_uid].pale.chill_turns = 2;
        }
        return true;
    }
    let mut raw_arm = base_roll * mult * prof.arm_mult;
    // Local `bgp_graft_bone_effect`: Bone Armor pool absorbs regular damage and proportionally scales armor damage
    if b.actors[actual_tgt].bone_arm_pool > 0 && raw_reg > 0.0 {
        let pool = b.actors[actual_tgt].bone_arm_pool as f32;
        let absorb = pool.min(raw_reg);
        let frac_rem = ((raw_reg - absorb) / raw_reg).max(0.0);
        raw_reg -= absorb;
        raw_arm *= frac_rem;
        b.actors[actual_tgt].bone_arm_pool = (b.actors[actual_tgt].bone_arm_pool - absorb.round() as i16).max(0);
    }
    let (mut hp_dmg, mut arm_dmg) = {
        let mut atk_tmp = b.actors[atk_uid];
        if had_between_eyes {
            atk_tmp.effects |= EFF_BETWEEN_THE_EYES;
        }
        calc_hit_damage_received_opts(&b.actors[actual_tgt], &atk_tmp, prof, is_head, raw_reg, raw_arm, dir_m, true)
    };
    // Exact `pale_ud_perk.nut` (`perk.pale_ud_soften_blows`): consume first qualifying hit's -25% reduction until defender's next turn start.
    if ((b.actors[actual_tgt].perks & PERK_SOFTEN_BLOWS) != 0 || (b.actors[actual_tgt].effects & EFF_SOFTEN_QUIRK) != 0)
        && b.actors[actual_tgt].soften_blows_used == 0
        && !b.actors[actual_tgt].is_stunned()
        && b.actors[actual_tgt].morale != MORALE_FLEEING
        && atk_uid != actual_tgt
    {
        b.actors[actual_tgt].soften_blows_used = 1;
    }
    let mut arm_dmg_secondary = 0i32;
    if prof.is_split_man {
        let (hp2, arm2) = calc_hit_damage_received_opts(&b.actors[actual_tgt], &b.actors[atk_uid], prof, !is_head, raw_reg * 0.50, raw_arm * 0.50, dir_m, false);
        hp_dmg += hp2;
        arm_dmg_secondary = arm2;
    }
    let total_arm_dmg = arm_dmg + arm_dmg_secondary;
    if adjacent_enemy && b.actors[actual_tgt].pale.traits & GHOST_VOID_DUALITY != 0 {
        b.actors[atk_uid].pale.chill_turns = 2;
    }
    if b.actors[actual_tgt].pale.traits & GHOST_ETHEREAL_VEIL != 0 && hp_dmg + total_arm_dmg > 0 {
        b.actors[actual_tgt].pale.ether_hit = true;
        b.actors[actual_tgt].pale.ether_stacks = 0;
        if adjacent_enemy && hp_dmg > 0 && b.actors[atk_uid].uses_fatigue() {
            let turns = if b.actors[atk_uid].is_turn_done == 0 { 2 } else { 1 };
            b.actors[atk_uid].pale.numb_turns = b.actors[atk_uid].pale.numb_turns.max(turns);
        }
    }
    if adjacent_enemy && hp_dmg + total_arm_dmg > 0 && b.actors[actual_tgt].pale.followers & FOLLOWER_EMBALMER_MASTER != 0 {
        let owner_side = b.actors[actual_tgt].side;
        for tile in b.map.neighbors[b.actors[actual_tgt].tile as usize] {
            if tile >= 0 && b.occ_actor[tile as usize] >= 0 {
                let a = &mut b.actors[b.occ_actor[tile as usize] as usize];
                if a.alive() && a.side != owner_side && a.uses_fatigue() {
                    a.fat = (a.fat + 6).min(a.fat_max);
                }
            }
        }
    }

    if is_head {
        b.actors[actual_tgt].head_arm = (b.actors[actual_tgt].head_arm - arm_dmg as i16).max(0);
        if arm_dmg_secondary > 0 {
            b.actors[actual_tgt].body_arm = (b.actors[actual_tgt].body_arm - arm_dmg_secondary as i16).max(0);
        }
    } else {
        b.actors[actual_tgt].body_arm = (b.actors[actual_tgt].body_arm - arm_dmg as i16).max(0);
        if arm_dmg_secondary > 0 {
            b.actors[actual_tgt].head_arm = (b.actors[actual_tgt].head_arm - arm_dmg_secondary as i16).max(0);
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
    arm_dmg = total_arm_dmg + curse_arm_extra;
    let pre_hp = b.actors[actual_tgt].hp as i32;
    b.actors[actual_tgt].hp -= hp_dmg as i16;
    if b.actors[atk_uid].side == 0 {
        b.p_dmg += hp_dmg + arm_dmg;
    } else {
        b.e_dmg += hp_dmg + arm_dmg;
    }
    // Hexe `effects.hex_master` life-link reflection: mirrors HP damage dealt to Hexe onto linked brother!
    if hp_dmg > 0
        && (b.actors[actual_tgt].effects & EFF_HEX_MASTER) != 0
        && b.actors[actual_tgt].hex_link_uid >= 0
    {
        let slave_uid = b.actors[actual_tgt].hex_link_uid as usize;
        if slave_uid < b.n_actors && slave_uid != actual_tgt && b.actors[slave_uid].alive() {
            b.actors[slave_uid].hp -= hp_dmg as i16;
            if b.actors[slave_uid].side == 0 {
                b.e_dmg += hp_dmg;
            } else {
                b.p_dmg += hp_dmg;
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
        b.actors[actual_tgt].hp = ((b.actors[actual_tgt].hp_max as f32) * 0.30).floor().max(1.0) as i16;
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
    // Nine Lives trigger (#25: 11-15 HP + clear bleed/poison + EFF2_NINE_LIVES_BUFF)
    trigger_nine_lives_if_eligible(b, actual_tgt);

    // Gen 88 (#17): Clear ALL tracked Exploit Opening targets after attack resolves
    if !prof.is_ranged && !prof.is_aoe {
        b.actors[atk_uid].exploit_mask = 0;
    }
    // Gen 88 (#36): `actives.rf_flaming_arrows` ignites tile & checks morale on main target + 6 neighbors EVEN if hp_dmg == 0!
    if (prof.sec_flags & SEC_FL_FLAMING_ARROWS) != 0 {
        let ft = b.actors[actual_tgt].tile;
        if ft >= 0 && (ft as usize) < b.map.n_tiles {
            b.fire_tile_turns[ft as usize] = 2;
            let atk_side_fa = b.actors[atk_uid].side;
            if b.actors[actual_tgt].hp > 0 && b.actors[actual_tgt].side != atk_side_fa {
                let diff = (-40.0 * (1.0 - b.actors[actual_tgt].hp_pct())).round() as i32;
                check_morale_dir(b, actual_tgt, -1, diff);
            }
            for d_fa in 0..6 {
                let nb_fa = b.map.neighbors[ft as usize][d_fa];
                if nb_fa >= 0 && b.occ_actor[nb_fa as usize] >= 0 {
                    let eu_fa = b.occ_actor[nb_fa as usize] as usize;
                    if b.actors[eu_fa].alive() && b.actors[eu_fa].side != atk_side_fa {
                        let diff = (-40.0 * (1.0 - b.actors[eu_fa].hp_pct())).round() as i32;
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
    if b.actors[actual_tgt].hp <= 0 {
        let is_fatality = prof.is_decap
            || ((b.actors[actual_tgt].flags & FL_SKELETON) == 0
                && (b.actors[actual_tgt].effects & EFF_GHOST_RACIAL) == 0
                && (hp_dmg >= pre_hp + 10 || (is_head && hp_dmg >= 20) || b.rng.randint(1, 100) <= 35));
        on_actor_killed_ext(b, Some(atk_uid), actual_tgt, prof.is_decap, is_cleaver_melee, is_fatality);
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
                validate_cover_ally_links(b, atk_uid);
            }
        }
        // Gen 88 (#34): Devastating Blow shockwave still shocks behind-tiles even if primary target died!
        if is_devastating_blow && !prof.is_aoe && b.actors[atk_uid].alive() {
            apply_devastating_shockwave(b, atk_uid, tgt_tile_orig);
        }
        return true;
    }

    // Pale Soul Strike bonus effects (#29: unique global Prey clearing old prey first, +5 Fat, Daze 2T, Will*0.20 direct HP dmg)
    if prof.is_soul_strike {
        if b.actors[actual_tgt].uses_fatigue() {
            b.actors[actual_tgt].fat = (b.actors[actual_tgt].fat + 5).min(b.actors[actual_tgt].fat_max);
        }
        if (b.actors[actual_tgt].flags2 & FL2_IMM_DAZE) == 0 {
            b.actors[actual_tgt].daze_turns = b.actors[actual_tgt].daze_turns.max(2);
            b.actors[actual_tgt].effects |= EFF_DAZED;
        }
        for i_pr in 0..b.n_actors {
            b.actors[i_pr].effects &= !EFF_PALE_PREY;
            b.actors[i_pr].prey_turns = 0;
        }
        let prey_t = if (b.actors[atk_uid].perks & PERK_NECRO_GRANDMASTER) != 0 { 3 } else { 2 };
        b.actors[actual_tgt].prey_turns = prey_t;
        b.actors[actual_tgt].effects |= EFF_PALE_PREY;
        let bonus_hp = ((b.actors[atk_uid].will.max(0) as f32) * 0.20).floor() as i16;
        if bonus_hp > 0 {
            b.actors[actual_tgt].hp -= bonus_hp;
            if b.actors[atk_uid].side == 0 { b.p_dmg += bonus_hp as i32; } else { b.e_dmg += bonus_hp as i32; }
            if b.actors[actual_tgt].hp <= 0 && (b.actors[actual_tgt].perks & PERK_PALE_UNLIFE) != 0 && b.actors[actual_tgt].unlife_used == 0 {
                b.actors[actual_tgt].unlife_used = 1;
                b.actors[actual_tgt].hp = ((b.actors[actual_tgt].hp_max as f32) * 0.30).floor().max(1.0) as i16;
            } else {
                trigger_nine_lives_if_eligible(b, actual_tgt);
            }
            if b.actors[actual_tgt].hp <= 0 {
                on_actor_killed_ext(b, Some(atk_uid), actual_tgt, prof.is_decap, is_cleaver_melee, prof.is_decap);
                return true;
            }
        }
    }

    // Reforged `actives.rf_pummel`: normal hit + Stagger + push + attacker follows into vacated tile
    if prof.is_pummel {
        b.actors[actual_tgt].stagger_turns = b.actors[actual_tgt].stagger_turns.max(1);
        b.actors[actual_tgt].effects |= EFF_STAGGERED;
        if (b.actors[actual_tgt].flags & FL_IMM_KB) == 0 && !b.actors[actual_tgt].is_rooted() && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0 {
            let at = b.actors[atk_uid].tile;
            let tt = b.actors[actual_tgt].tile;
            let mut push_t: i16 = -1;
            let mut best_d = b.map.tile_dist(at, tt);
            for dir in 0..6 {
                let nb = b.map.neighbors[tt as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                    if (b.map.levels[nb as usize] - b.map.levels[tt as usize]).abs() <= 1 {
                        let nd = b.map.tile_dist(at, nb);
                        if nd > best_d {
                            best_d = nd;
                            push_t = nb;
                        }
                    }
                }
            }
            if push_t >= 0 {
                b.occ_actor[tt as usize] = -1;
                b.occ_actor[push_t as usize] = actual_tgt as i16;
                b.actors[actual_tgt].tile = push_t;
                b.actors[actual_tgt].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                if !b.actors[atk_uid].is_rooted() && (b.map.levels[tt as usize] - b.map.levels[at as usize]).abs() <= 1 {
                    b.occ_actor[at as usize] = -1;
                    b.occ_actor[tt as usize] = atk_uid as i16;
                    b.actors[atk_uid].tile = tt;
                }
            }
        }
    }

    // Post-hit status effects: Iron Juggernaut stagger / Stun / Concussive / Hammer Rattle / Flail From All Sides / Pale Plague / Bleed / Poison / Injuries / Morale
    if had_ijug_chg && (b.actors[actual_tgt].flags & FL_IMM_STUN) == 0 && b.rng.next_f32() < 0.50 {
        b.actors[actual_tgt].stagger_turns = b.actors[actual_tgt].stagger_turns.max(1);
        b.actors[actual_tgt].effects |= EFF_STAGGERED;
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
                b.actors[actual_tgt].stun_turns = b.actors[actual_tgt].stun_turns.max(1);
                b.actors[actual_tgt].effects |= EFF_STUNNED;
                b.actors[actual_tgt].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                validate_cover_ally_links(b, actual_tgt);
            }
        }
    }
    if prof.is_stun && (b.actors[actual_tgt].flags & FL_IMM_STUN) == 0 && (b.actors[actual_tgt].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0 {
        b.actors[actual_tgt].stun_turns = b.actors[actual_tgt].stun_turns.max(if b.actors[atk_uid].is_2h() { 2 } else { 1 });
        b.actors[actual_tgt].effects |= EFF_STUNNED;
        b.actors[actual_tgt].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
        b.actors[actual_tgt].effects2 &= !EFF2_BEARDED_BLADE;
        validate_cover_ally_links(b, actual_tgt);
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
                b.actors[actual_tgt].stun_turns = b.actors[actual_tgt].stun_turns.max(1);
                b.actors[actual_tgt].effects |= EFF_STUNNED;
                b.actors[actual_tgt].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                b.actors[actual_tgt].effects2 &= !EFF2_BEARDED_BLADE;
                validate_cover_ally_links(b, actual_tgt);
            }
        } else if (b.actors[actual_tgt].flags2 & FL2_IMM_DAZE) == 0 {
            b.actors[actual_tgt].daze_turns = b.actors[actual_tgt].daze_turns.max(2);
            b.actors[actual_tgt].effects |= EFF_DAZED;
        }
    }
    if !prof.is_ranged
        && hp_dmg >= 6
        && (b.actors[atk_uid].flags2 & FL2_HAS_MACE_WEP) != 0
        && !b.actors[atk_uid].is_2h()
        && !b.actors[atk_uid].has_shield()
        && (b.actors[actual_tgt].flags2 & FL2_IMM_DAZE) == 0
    {
        b.actors[actual_tgt].daze_turns = b.actors[actual_tgt].daze_turns.max(1);
        b.actors[actual_tgt].effects |= EFF_DAZED;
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
    // Gen 88 (#32 & #33 & #60): Exact Reforged `effects.bleeding` single-object real stacks + per-stack Status Resistance + Gouge 3/4 + exact threshold morale (NO bleed on spider bite!)
    if hp_dmg >= 6 && (b.actors[actual_tgt].flags & FL_IMM_BLEED) == 0 && !b.actors[actual_tgt].is_undead() {
        let mut bleed_add = 0i8;
        if prof.is_gouge {
            bleed_add += if (b.actors[atk_uid].perks & PERK_MAST_CLEAVER) != 0 { 4 } else { 3 };
        } else {
            if (b.actors[atk_uid].flags & FL_HAS_CLEAVER_WEP) != 0 || prof.is_hyena_bite {
                bleed_add += if (b.actors[atk_uid].perks & PERK_MAST_CLEAVER) != 0 && (b.actors[atk_uid].flags & FL_HAS_CLEAVER_WEP) != 0 { 2 } else { 1 };
            }
            if prof.is_gash {
                bleed_add += 3;
            }
        }
        if bleed_add > 0 {
            let has_st_res = (b.actors[actual_tgt].perks2 & PERK2_STATUS_RES) != 0;
            let bleed_thr = (3.0 / b.actors[actual_tgt].rf_bleeding_mult()).floor().max(1.0) as u8;
            for _ in 0..bleed_add {
                if has_st_res && b.rng.randint(1, 100) <= 50 {
                    continue;
                }
                b.actors[actual_tgt].bleed_stacks = b.actors[actual_tgt].bleed_stacks.saturating_add(1).min(60);
                b.actors[actual_tgt].bleed_turns = 1;
                let prev_added = b.actors[actual_tgt].bleed_added_this_turn;
                let new_added = prev_added.saturating_add(1);
                b.actors[actual_tgt].bleed_added_this_turn = new_added;
                if prev_added < bleed_thr && new_added >= bleed_thr {
                    let diff = (-40.0 * (1.0 - b.actors[actual_tgt].hp_pct())).round() as i32;
                    check_morale_dir(b, actual_tgt, -1, diff);
                }
            }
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
        if (b.actors[atk_uid].perks2 & PERK2_GOBLIN_POISONER) != 0 {
            b.actors[actual_tgt].poison_turns = b.actors[actual_tgt].poison_turns.max(p_dur);
            b.actors[actual_tgt].effects |= EFF_POISONED;
        }
    }
    // MV / Reforged Combat Injuries (>=10 HP, Crippling 0.66x, Gash Sword 0.50/0.67x, Gouge Cleaver 0.50/0.66x, Undead 1.33x, Head 1.25x)
    if hp_dmg >= 10 && !prof.is_crush_armor && (b.actors[actual_tgt].effects & EFF_GHOST_RACIAL) == 0 && b.actors[actual_tgt].injury_count < 3 {
        let mut thr = 0.25f32;
        if (b.actors[atk_uid].perks & PERK_CRIPPLING) != 0 { thr *= 0.66; }
        if prof.is_gouge {
            thr *= if (b.actors[atk_uid].perks & PERK_MAST_CLEAVER) != 0 { 0.50 } else { 0.66 };
        } else if prof.is_gash {
            thr *= if (b.actors[atk_uid].perks & PERK_MAST_SWORD) != 0 { 0.50 } else { 0.67 };
        }
        if b.actors[actual_tgt].is_undead() { thr *= 1.33; }
        if is_head { thr *= 1.25; }
        let ratio = (hp_dmg as f32) / (b.actors[actual_tgt].hp_max.max(1) as f32);
        if ratio >= thr {
            b.actors[actual_tgt].injury_count += 1;
        }
    }
    // Exact MV / Reforged Hit Morale Check & Fearsome (`-40*(1 - hp/hpMax) - max(0, 0.20 * attacker.effective_bravery())`)
    if hp_dmg >= 15 || ((b.actors[atk_uid].perks & PERK_FEARSOME) != 0 && hp_dmg >= 1) {
        let fearsome_pen = if (b.actors[atk_uid].perks & PERK_FEARSOME) != 0 {
            (b.actor_effective_bravery(atk_uid) * 0.20).max(0.0)
        } else {
            0.0
        };
        let diff = (-40.0 * (1.0 - b.actors[actual_tgt].hp_pct()) - fearsome_pen).round() as i32;
        check_morale_dir(b, actual_tgt, -1, diff);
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
            if !b.actors[au].alive()
                || b.actors[au].side != atk_side
                || (b.actors[au].effects2 & EFF2_FOLLOW_UP) == 0
                || b.actors[au].disarm_turns > 0
                || !b.actors[au].has_zoc()
                || b.actors[au].tile < 0
                || b.actors[actual_tgt].tile < 0
            {
                continue;
            }
            if zoc_count_at(b, b.actors[au].tile, atk_side) != 0 {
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
                || (b.map.levels[au_t as usize] - b.map.levels[tgt_t as usize]).abs() > 1
                || !crate::hex::has_los(&b.map, au_t, tgt_t)
            {
                continue;
            }
            let malus = (30 + 10 * (b.actors[au].follow_up_procs as i32)).min(90);
            let mut p_fu = AttackProfile::primary_of(&b.actors[au]);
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

/// Find legal Unhold `actives.fling_back` destination BEHIND THE UNHOLD (`u_tile`), NOT behind the target!
/// Exact `fling_back_skill.nut`: `d_back = (dir(unhold -> target) + 3) % 6`; tries straight-rear `d_back` then
/// side-rear `(d_back+1)%6` and `(d_back+5)%6` around `u_tile` (`|dest.lvl - unhold.lvl| <= 1`, empty/unblocked).
#[inline]
pub fn find_fling_dest(b: &FlatBattleState, u_tile: i16, t_tile: i16) -> i16 {
    if u_tile < 0 || t_tile < 0 {
        return -1;
    }
    let uu = u_tile as usize;
    let tu = t_tile as usize;
    if uu >= b.map.n_tiles || tu >= b.map.n_tiles {
        return -1;
    }
    if (b.map.levels[tu] - b.map.levels[uu]).abs() > 1 {
        return -1;
    }
    let mut dir_ut: Option<usize> = None;
    for d in 0..6 {
        if b.map.neighbors[uu][d] == t_tile {
            dir_ut = Some(d);
            break;
        }
    }
    let d0 = match dir_ut {
        Some(d) => d,
        None => return -1,
    };
    let d_back = (d0 + 3) % 6;
    let cand_dirs = [d_back, (d_back + 1) % 6, (d_back + 5) % 6];
    for &cd in &cand_dirs {
        let dest = b.map.neighbors[uu][cd];
        if dest < 0 {
            continue;
        }
        let du = dest as usize;
        if du < b.map.n_tiles
            && b.occ_actor[du] < 0
            && b.map.static_blocked[du] == 0
            && (b.map.levels[du] - b.map.levels[uu]).abs() <= 1
        {
            return dest;
        }
    }
    -1
}

/// Exact Battle Brothers + Reforged 0.9.3 Unhold `actives.fling_back` execution:
/// - Auto-hits (completely bypasses MDef & Shieldwall!);
/// - Flings adjacent defender behind the Unhold (`u_tile`'s rear or side-rear tile), stripping Shieldwall/Spearwall/Riposte;
/// - Unhold immediately steps into defender's vacated tile ignoring ZoC;
/// - Applies +10 Fatigue, Stagger, and base `10 + drop_lvl * 10` HP damage through `DamageReceivedTotalMult`.
pub fn execute_fling_back(b: &mut FlatBattleState, atk_uid: usize, tgt_uid: usize) -> bool {
    if atk_uid >= b.n_actors || tgt_uid >= b.n_actors || atk_uid == tgt_uid {
        return false;
    }
    if !b.actors[atk_uid].alive() || !b.actors[tgt_uid].alive() {
        return false;
    }
    if (b.actors[atk_uid].skills & SK_FLING_BACK) == 0 || b.actors[atk_uid].is_rooted() || b.actors[atk_uid].ap < 4 {
        return false;
    }
    let eff_fat = b.actors[atk_uid].active_skill_fat_cost(20);
    if b.actors[atk_uid].uses_fatigue() && b.actors[atk_uid].fat + eff_fat > b.actors[atk_uid].fat_max {
        return false;
    }
    if (b.actors[tgt_uid].flags & FL_IMM_KB) != 0
        || b.actors[tgt_uid].is_rooted()
        || (b.actors[tgt_uid].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) != 0
    {
        return false;
    }
    let u_tile = b.actors[atk_uid].tile;
    let t_tile = b.actors[tgt_uid].tile;
    let dest = find_fling_dest(b, u_tile, t_tile);
    if dest < 0 {
        return false;
    }

    // Spend Unhold AP & Fatigue
    b.actors[atk_uid].ap -= 4;
    if b.actors[atk_uid].uses_fatigue() {
        b.actors[atk_uid].fat = (b.actors[atk_uid].fat + eff_fat).min(b.actors[atk_uid].fat_max);
    }
    b.actors[atk_uid].used_skill = 1;

    // Displace defender behind Unhold & Unhold steps into vacated tile ignoring ZoC
    let lvl_diff = (b.map.levels[dest as usize] - b.map.levels[t_tile as usize]).abs() as i32;
    b.occ_actor[u_tile as usize] = -1;
    b.occ_actor[t_tile as usize] = atk_uid as i16;
    b.occ_actor[dest as usize] = tgt_uid as i16;
    b.actors[tgt_uid].tile = dest;
    b.actors[atk_uid].tile = t_tile;
    b.actors[atk_uid].tiles_moved += 1;
    b.actors[atk_uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);

    // Strip target defensive stances & add +10 Fatigue (vanilla `fling_back_skill.nut` does NOT apply Stagger!)
    b.actors[tgt_uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    if b.actors[tgt_uid].uses_fatigue() {
        b.actors[tgt_uid].fat = (b.actors[tgt_uid].fat + 10).min(b.actors[tgt_uid].fat_max);
    }

    // Exact vanilla `fling_back_skill.nut:143` + `config/character.nut:80`: `10 + 10 * max(0, |dest_lvl - src_lvl| - 1)`
    let raw_dmg = 10 + (lvl_diff - 1).max(0) * 10;
    let mut recv_m = b.actors[tgt_uid].recv_tot;
    if (b.actors[tgt_uid].effects & EFF_UNYIELDING) != 0 && b.actors[tgt_uid].hp_pct() < 0.5 {
        recv_m *= 0.85;
    }
    let hp_dmg = ((raw_dmg as f32) * recv_m).floor().max(1.0) as i32;
    b.actors[tgt_uid].hp -= hp_dmg as i16;
    if b.actors[atk_uid].side == 0 {
        b.p_dmg += hp_dmg;
    } else {
        b.e_dmg += hp_dmg;
    }

    if b.actors[tgt_uid].hp <= 0
        && (b.actors[tgt_uid].perks & PERK_PALE_UNLIFE) != 0
        && b.actors[tgt_uid].unlife_used == 0
    {
        b.actors[tgt_uid].unlife_used = 1;
        b.actors[tgt_uid].hp = ((b.actors[tgt_uid].hp_max as f32) * 0.30).floor().max(1.0) as i16;
        b.actors[tgt_uid].bleed_stacks = 0;
        b.actors[tgt_uid].poison_turns = 0;
    }
    if b.actors[tgt_uid].hp <= 0
        && (b.actors[tgt_uid].perks & PERK_NINE_LIVES) != 0
        && b.actors[tgt_uid].nine_lives_used == 0
    {
        b.actors[tgt_uid].nine_lives_used = 1;
        b.actors[tgt_uid].hp = b.rng.randint(11, 15) as i16;
        b.actors[tgt_uid].bleed_stacks = 0;
        b.actors[tgt_uid].poison_turns = 0;
    }
    if b.actors[tgt_uid].hp <= 0 {
        on_actor_killed(b, Some(atk_uid), tgt_uid, false);
        return true;
    }
    if hp_dmg >= 15 {
        let diff = (-40.0 * (1.0 - b.actors[tgt_uid].hp_pct())).round() as i32;
        check_morale(b, tgt_uid, diff);
    }
    true
}

/// Move actor to reachable tile `dest` (costs AP/Fatigue; clears stances; triggers enemy ZoC AoOs unless covered/footwork).
pub fn move_actor_opts(b: &mut FlatBattleState, uid: usize, dest: i16, ap_cost: i16, fat_cost: i16, steps: i8, ignore_zoc: bool) -> bool {
    if dest < 0 || (dest as usize) >= b.map.n_tiles || b.occ_actor[dest as usize] >= 0 {
        return false;
    }
    let old_t = b.actors[uid].tile;
    if old_t == dest {
        return false;
    }
    let covered = (b.actors[uid].effects & EFF_COVERED_BY_ALLY) != 0;
    // Gen 88 (#43): Fly Swarm +4 Fatigue upon starting movement
    apply_fly_swarm_action_fatigue(b, uid);
    // Gen 88 (#39): Moving clears Gain Ground tiles
    b.actors[uid].clear_gain_ground_tiles();
    // Check ZoC AoO if leaving hostile ZoC (bypassed by Footwork or `rf_cover_ally`)
    if !ignore_zoc && !covered && b.actors[uid].pale.followers & FOLLOWER_BANSHEE == 0 && zoc_count_at(b, old_t, b.actors[uid].side) > 0 {
        let side = b.actors[uid].side;
        for d in 0..6 {
            let nb = b.map.neighbors[old_t as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let eu = b.occ_actor[nb as usize] as usize;
                if b.actors[eu].side != side && b.actors[eu].has_zoc() {
                    let mut p = AttackProfile::primary_of(&b.actors[eu]);
                    p.ap_cost = 0;
                    p.fat_cost = 0;
                    execute_attack(b, eu, uid, &p);
                    if !b.actors[uid].alive() {
                        return false;
                    }
                }
            }
        }
    }
    // Check hostile Spearwall trigger upon stepping adjacent to a Spearwall unit
    let side = b.actors[uid].side;
    for d in 0..6 {
        let nb = b.map.neighbors[dest as usize][d];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
            let eu = b.occ_actor[nb as usize] as usize;
            if b.actors[eu].alive() && b.actors[eu].side != side && (b.actors[eu].effects & EFF_SPEARWALL) != 0 {
                let mut p = AttackProfile::primary_of(&b.actors[eu]);
                p.ap_cost = 0;
                p.fat_cost = 0;
                let hp_before = b.actors[uid].hp;
                let arm_before = b.actors[uid].body_arm + b.actors[uid].head_arm;
                execute_attack(b, eu, uid, &p);
                if !b.actors[uid].alive() {
                    return false;
                }
                // Spearwall hit repels the stepping actor back to `old_t` (still spends AP/fat)!
                if b.actors[uid].hp < hp_before || (b.actors[uid].body_arm + b.actors[uid].head_arm) < arm_before {
                    b.actors[uid].ap = (b.actors[uid].ap - ap_cost).max(0);
                    if b.actors[uid].uses_fatigue() {
                        b.actors[uid].fat = (b.actors[uid].fat + fat_cost).min(b.actors[uid].fat_max);
                    }
                    b.actors[uid].effects &= !EFF_COVERED_BY_ALLY;
                    return false;
                }
            }
        }
    }
    if old_t >= 0 {
        b.occ_actor[old_t as usize] = -1;
    }
    b.occ_actor[dest as usize] = uid as i16;
    b.actors[uid].tile = dest;
    let eff_fat_cost = if (b.actors[uid].effects & EFF_BGP_SEAL_VANGUARD) != 0
        && !b.actors[uid].has_shield()
        && fat_cost > 0
    {
        (fat_cost / 2).max(1)
    } else {
        fat_cost
    };
    b.actors[uid].ap = (b.actors[uid].ap - ap_cost).max(0);
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + eff_fat_cost).min(b.actors[uid].fat_max);
    }
    b.actors[uid].tiles_moved += steps;
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    b.actors[uid].passing_step_ready = 0;
    b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    // Gen 88 (#37): Leaving tile immediately breaks covered-by-ally link; provider moving >1 breaks covering link!
    if covered || b.actors[uid].covered_by_uid >= 0 {
        clear_cover_ally_link(b, uid);
    }
    if b.actors[uid].cover_ally_uid >= 0 {
        validate_cover_ally_links(b, uid);
    }
    // Local `perk.bgp_iron_juggernaut`: straight-line movement >= 2 hexes charges next melee hit (+flat dmg & 50% stagger)
    if (b.actors[uid].perks2 & PERK2_BGP_IRON_JUGGERNAUT) != 0 {
        let mut is_straight = false;
        if steps >= 2 && old_t >= 0 {
            let max_s = (steps as usize).max(2).min(6);
            'ray: for dir in 0..6 {
                let mut cur = old_t;
                for step_i in 1..=max_s {
                    let nb = b.map.neighbors[cur as usize][dir];
                    if nb < 0 {
                        break;
                    }
                    cur = nb;
                    if cur == dest {
                        if step_i >= 2 {
                            is_straight = true;
                        }
                        break 'ray;
                    }
                }
            }
        }
        if is_straight {
            b.actors[uid].effects |= EFF_IJUG_CHARGED;
        } else {
            b.actors[uid].effects &= !EFF_IJUG_CHARGED;
        }
    }
    // Authentic BB/Reforged engagement morale check: stepping newly adjacent to a living enemy
    // that now faces >= 2 adjacent hostiles triggers a surround morale check (`-5 * (adj_foes - 1)`).
    if b.actors[uid].has_zoc() {
        for d in 0..6 {
            let nb = b.map.neighbors[dest as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let eu = b.occ_actor[nb as usize] as usize;
                if b.actors[eu].alive()
                    && b.actors[eu].side != side
                    && !b.actors[eu].is_undead()
                    && b.actors[eu].morale != MORALE_IGNORE
                    && (old_t < 0 || b.map.tile_dist(old_t, nb) > 1)
                {
                    let adj_f = zoc_count_at(b, nb, b.actors[eu].side);
                    if adj_f >= 2 {
                        let pen = (-5 * (adj_f - 1)).max(-20);
                        check_morale_dir(b, eu, -1, pen);
                    }
                }
            }
        }
    }
    // Gen 88 (#36): Stepping onto a burning ground fire tile immediately deals fire damage!
    if b.fire_tile_turns[dest as usize] > 0 {
        apply_fire_tile_damage(b, uid);
    }
    true
}

#[inline]
pub fn move_actor(b: &mut FlatBattleState, uid: usize, dest: i16, ap_cost: i16, fat_cost: i16, steps: i8) -> bool {
    move_actor_opts(b, uid, dest, ap_cost, fat_cost, steps, false)
}

/// Exact Reforged `on_actor_turn_start` (Unhold 15% regen + bleed halving, Shield Sergeant free SW, AP/Fatigue recovery, bleed/poison ticks).
pub fn on_actor_turn_start(b: &mut FlatBattleState, uid: usize) -> bool {
    if !b.actors[uid].alive() {
        return false;
    }
    // Clear expired stances unless Shield Sergeant adjacent (same faction, SK_SHIELDWALL, |Δlevel| <= 1, #53)
    let mut keep_sw = false;
    if (b.actors[uid].effects & EFF_SHIELDWALL) != 0 && b.actors[uid].has_shield() && b.actors[uid].tile >= 0 {
        let self_sgt = (b.actors[uid].perks & PERK_SHIELD_SERGEANT) != 0;
        let tu = b.actors[uid].tile as usize;
        let my_lvl = b.map.levels[tu];
        for d in 0..6 {
            let nb = b.map.neighbors[tu][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - my_lvl).abs() <= 1 {
                let ou = b.occ_actor[nb as usize] as usize;
                if b.actors[ou].alive()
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
    b.actors[uid].live_spear_zero_baked = 0;
    b.actors[uid].used_skill = 0;
    b.actors[uid].berserk_spent = 0;
    b.actors[uid].quick_hands_spent = 0;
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
    b.actors[uid].effects &= !(EFF_ENCOURAGE_SPENT | EFF_VANGUARD_KILL_USED);
    b.actors[uid].turn_started = 1;
    let a = &mut b.actors[uid];
    a.pale.chill_turns = a.pale.chill_turns.saturating_sub(1);
    if a.pale.followers & FOLLOWER_EMBALMER != 0 {
        a.hp = (a.hp + (i32::from(a.hp_max) * 6 / 100).max(1) as i16).min(a.hp_max);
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
        let tu = b.actors[uid].tile as usize;
        for d in 0..6 {
            let nb = b.map.neighbors[tu][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                if b.actors[au].alive()
                    && b.actors[au].side == h_side
                    && !b.actors[au].is_undead()
                    && b.actors[au].morale != MORALE_IGNORE
                    && b.actors[au].morale < holder_m
                {
                    b.actors[au].morale = (b.actors[au].morale + 1).min(MORALE_CONFIDENT);
                }
            }
        }
    }

    // Local `perk.pale_ud_rot_stench`: +5 Fatigue to adjacent living enemies at turn start
    if (b.actors[uid].perks & PERK_PALE_ROT_STENCH) != 0 && b.actors[uid].tile >= 0 {
        let h_side = b.actors[uid].side;
        let tu = b.actors[uid].tile as usize;
        for d in 0..6 {
            let nb = b.map.neighbors[tu][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let eu = b.occ_actor[nb as usize] as usize;
                if b.actors[eu].alive() && b.actors[eu].side != h_side && b.actors[eu].uses_fatigue() {
                    b.actors[eu].fat = (b.actors[eu].fat + 5).min(b.actors[eu].fat_max);
                }
            }
        }
    }

    // Auto-grant free Shieldwall next to Shield Sergeant (same faction, SK_SHIELDWALL, |Δlevel| <= 1, not already in Shieldwall, #53)
    if b.actors[uid].has_shield()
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
    if (b.actors[uid].effects & EFF_UNHOLD_RACIAL) != 0 {
        let heal = ((b.actors[uid].hp_max as f32) * 0.15).floor().max(1.0) as i16;
        b.actors[uid].hp = (b.actors[uid].hp + heal).min(b.actors[uid].hp_max);
        b.actors[uid].bleed_stacks /= 2;
    }
    if (b.actors[uid].perks & PERK_PALE_REGEN) != 0 {
        let heal = ((b.actors[uid].hp_max as f32) * 0.08).floor().max(1.0) as i16;
        b.actors[uid].hp = (b.actors[uid].hp + heal).min(b.actors[uid].hp_max);
    }
    // Gen 88 (#31): `effects.pale_rot_regen` heals 10% max HP independently of `perk.pale_ud_regenerative` (8%)!
    if (b.actors[uid].effects2 & EFF2_PALE_ROT_REGEN) != 0 {
        let heal = ((b.actors[uid].hp_max as f32) * 0.10).floor().max(1.0) as i16;
        b.actors[uid].hp = (b.actors[uid].hp + heal).min(b.actors[uid].hp_max);
    }
    // Local `perk.bgp_necro_regeneration` & `perk.bgp_necro_flesh_of_iron`: direct minion regen values or allied necromancer scan
    if b.actors[uid].minion_hp_regen > 0 || b.actors[uid].minion_arm_regen > 0 {
        let h = b.actors[uid].minion_hp_regen as i16;
        let r = b.actors[uid].minion_arm_regen as i16;
        if h > 0 {
            b.actors[uid].hp = (b.actors[uid].hp + h).min(b.actors[uid].hp_max);
        }
        if r > 0 {
            b.actors[uid].body_arm = (b.actors[uid].body_arm + r).min(b.actors[uid].body_arm_max);
            b.actors[uid].head_arm = (b.actors[uid].head_arm + r).min(b.actors[uid].head_arm_max);
        }
    } else if b.actors[uid].is_undead() && !b.actors[uid].is_chief() {
        let my_side = b.actors[uid].side;
        let mut regen_w = -1i16;
        let mut foi_w = -1i16;
        for i in 0..b.n_actors {
            if i == uid { continue; }
            let c = &b.actors[i];
            if c.alive() && c.side == my_side {
                let w_eff = if c.will > 0 { c.will } else { 40 };
                if (c.perks2 & PERK2_NECRO_REGEN) != 0 && w_eff > regen_w { regen_w = w_eff; }
                if (c.perks & PERK_FLESH_OF_IRON) != 0 && w_eff > foi_w { foi_w = w_eff; }
            }
        }
        if regen_w >= 0 {
            let h = 5 + (regen_w / 5).max(0);
            b.actors[uid].hp = (b.actors[uid].hp + h).min(b.actors[uid].hp_max);
        }
        if foi_w >= 0 {
            let r = 5 + (foi_w / 5).max(0);
            b.actors[uid].body_arm = (b.actors[uid].body_arm + r).min(b.actors[uid].body_arm_max);
            b.actors[uid].head_arm = (b.actors[uid].head_arm + r).min(b.actors[uid].head_arm_max);
        }
    }

    // Exact Reforged `fire_mortar_skill.nut:17`: delayed mortar shell impacts marked tile + 1-hex ring on mortar's NEXT turn!
    if b.actors[uid].mortar_target_tile >= 0 {
        let mt = b.actors[uid].mortar_target_tile;
        b.actors[uid].mortar_target_tile = -1;
        let m_side = b.actors[uid].side;
        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
        for i in 0..b.n_actors {
            if b.actors[i].alive() && b.map.tile_dist(mt, b.actors[i].tile) <= 1 {
                let dmg = b.rng.randint(25, 45);
                let arm_d = (dmg / 2).min(b.actors[i].body_arm as i32);
                b.actors[i].body_arm = (b.actors[i].body_arm - arm_d as i16).max(0);
                let hp_d = (dmg - arm_d / 2).max(5);
                b.actors[i].hp -= hp_d as i16;
                if b.actors[i].side != m_side {
                    if m_side == 0 { b.p_dmg += hp_d + arm_d; } else { b.e_dmg += hp_d + arm_d; }
                }
                if (b.actors[i].flags2 & FL2_IMM_DAZE) == 0 {
                    b.actors[i].daze_turns = b.actors[i].daze_turns.max(1);
                    b.actors[i].effects |= EFF_DAZED;
                }
                if b.actors[i].hp <= 0 {
                    on_actor_killed(b, Some(uid), i, false);
                }
            }
        }
        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
        if b.death_burst_defer_depth == 0 {
            flush_pending_death_bursts(b);
        }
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
    b.actors[uid].ap = b.actors[uid].dynamic_ap_max();
    if b.actors[uid].uses_fatigue() {
        let mut eff_rec = b.actors[uid].fat_rec as f32;
        // Gen 88 (#44): `effects.pale_corpse_poison` reduces FatigueRecoveryRate by -5 (NO damage penalty!)
        if (b.actors[uid].corpse_poison_turns > 0 || (b.actors[uid].effects2 & EFF2_PALE_CORPSE_POISON) != 0)
            && !b.actors[uid].is_undead()
        {
            eff_rec = (eff_rec - 5.0).max(0.0);
        }
        if (b.actors[uid].perks2 & PERK2_BLOODLUST) != 0 && b.actors[uid].bloodlust_stacks > 0 {
            eff_rec *= 1.0 + 0.15 * (b.actors[uid].bloodlust_stacks as f32);
        }
        let rec_i = eff_rec.floor() as i16;
        let cap_f = (b.actors[uid].fat_max - 15).max(0);
        b.actors[uid].fat = (b.actors[uid].fat - rec_i).min(cap_f).max(0);
    }
    if b.actors[uid].bloodlust_stacks > 0 {
        b.actors[uid].bloodlust_stacks -= 1;
    }

    // Turn-start-scoped debuffs only (Insects); Rattled (#48), Goblin/Spider/Corpse poisons (#44/#60),
    // and #21 statuses tick at `on_actor_turn_end`, while Hold Steady / Onslaught tick at `start_new_round` (#26)!
    if b.actors[uid].insects_turns > 0 {
        b.actors[uid].insects_turns -= 1;
        if b.actors[uid].insects_turns <= 0 { b.actors[uid].effects &= !EFF_INSECTS; }
    }
    if b.actors[uid].stun_turns > 0 {
        b.actors[uid].stun_turns -= 1;
        if b.actors[uid].stun_turns <= 0 { b.actors[uid].effects &= !EFF_STUNNED; }
        b.actors[uid].is_turn_done = 1;
        return false;
    }
    if b.actors[uid].is_sleeping() || b.actors[uid].is_swallowed() {
        b.actors[uid].is_turn_done = 1;
        return false;
    }

    // Fleeing step away from nearest enemy
    if b.actors[uid].morale == MORALE_FLEEING {
        if !b.actors[uid].is_rooted() {
            let t = b.actors[uid].tile;
            let side = b.actors[uid].side;
            let mut cur_min = 99;
            for i in 0..b.n_actors {
                if b.actors[i].alive() && b.actors[i].side != side {
                    cur_min = cur_min.min(b.map.tile_dist(t, b.actors[i].tile));
                }
            }
            let mut best_t: i16 = -1;
            let mut best_d = cur_min;
            for d in 0..6 {
                let nb = b.map.neighbors[t as usize][d];
                if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                    if (b.map.levels[nb as usize] - b.map.levels[t as usize]).abs() <= 1 {
                        let mut nm = 99;
                        for i in 0..b.n_actors {
                            if b.actors[i].alive() && b.actors[i].side != side {
                                nm = nm.min(b.map.tile_dist(nb, b.actors[i].tile));
                            }
                        }
                        if nm > best_d {
                            best_d = nm;
                            best_t = nb;
                        }
                    }
                }
            }
            if best_t >= 0 {
                move_actor(b, uid, best_t, 2, 4, 1);
            }
        }
        b.actors[uid].is_turn_done = 1;
        return false;
    }
    true
}

#[inline]
pub fn on_actor_turn_end(b: &mut FlatBattleState, uid: usize) {
    if b.active_uid == uid as i16 {
        b.active_uid = -1;
    }
    let a = &mut b.actors[uid];
    if !a.alive() || a.is_turn_done == 0 || a.turn_started == 2 {
        return;
    }
    a.turn_started = 2;
    if (a.perks & PERK_DECISIVE) != 0 && a.wait_spent == 0 {
        a.decisive_stacks = (a.decisive_stacks + 1).min(3);
    }
    // Reforged `perk.rf_vigilant`: carry over half of unused AP to next turn
    a.vigilant_ap_bonus = if (a.perks2 & PERK2_VIGILANT) != 0 {
        (a.ap / 2).max(0) as i8
    } else {
        0
    };
    // Reforged `perk.rf_en_garde`: auto-activates free Riposte on turn end when holding a Riposte sword
    // with >= 15 remaining fatigue (or Meisterhau stance).
    if (a.perks2 & PERK2_EN_GARDE) != 0
        && a.has_zoc()
        && a.disarm_turns == 0
        && (a.skills & SK_RIPOSTE) != 0
        && ((a.flags2 & FL2_HAS_SWORD_WEP) != 0 || (a.flags2 & FL2_HAS_SPEAR_WEP) == 0)
        && (!a.uses_fatigue() || (a.fat_max - a.fat) >= 15 || a.sm_stance == 3)
    {
        a.effects |= EFF_RIPOSTE;
    }
    // Gen 88 (#27): Clear Between the Eyes, Cheap Trick, Sprint on turn end
    a.effects &= !(EFF_BETWEEN_THE_EYES | EFF_CHEAP_TRICK | EFF_SPRINT);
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
        if a.daze_turns <= 0 { a.effects &= !EFF_DAZED; }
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
    // Gen 88 (#28): On turn end, clear carried-over Tempo stacks only; mark this turn's fresh stacks to carry over!
    if a.tempo_carry_over != 0 {
        a.tempo_stacks = 0;
        a.tempo_carry_over = 0;
    } else if a.tempo_stacks > 0 {
        a.tempo_carry_over = 1;
    }
    a.tempo_ap_bonus = 0;
    a.tempo_fat_stacks = 0;
    a.hit_enemies_mask = 0;
    a.exploit_mask = 0;
    a.clear_gain_ground_tiles();
    a.passing_step_ready = 0;
    a.effects &= !EFF_TAKE_AIM;
    a.overwhelm_stacks = 0;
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
    // Gen 88 (#36): Ground fire tile deals burn damage at turn end to non-fire-immune actors!
    apply_fire_tile_damage(b, uid);
}

#[inline]
pub fn wait_actor_turn(b: &mut FlatBattleState, uid: usize) {
    if b.active_uid == uid as i16 {
        b.active_uid = -1;
    }
    if b.actors[uid].wait_spent != 0 {
        b.actors[uid].is_turn_done = 1;
        return;
    }
    b.actors[uid].wait_spent = 1;
    b.actors[uid].waited_last_round = 1;
    b.actors[uid].decisive_stacks = 0;
    b.actors[uid].hit_enemies_mask = 0;
    b.actors[uid].exploit_mask = 0;
    // Gen 88 (#27): Wait clears Between the Eyes, Cheap Trick, Sprint
    b.actors[uid].effects &= !(EFF_BETWEEN_THE_EYES | EFF_CHEAP_TRICK | EFF_SPRINT);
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
    if !tick_spider_poison_once(b, uid) {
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
    b.round += 1;
    b.active_uid = -1;
    for a in &mut b.actors[..b.n_actors] {
        a.flags2 &= !FL2_PUBLIC_VIS_ROUND;
        if b.round == 6 {
            a.wight_order = false;
        }
    }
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
                    b.corpse_tile[tu] = 0;
                    b.corpse_max_hp[tu] = 0;
                    b.corpse_armor[tu] = 0;
                    b.corpse_armor_parts[tu] = [-1; 4];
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
        a.is_turn_done = 0;
        a.wait_spent = 0;
        a.overwhelm_stacks = 0;
        a.turn_started = 0;
        a.pale.shaken_stacks = 0;
        a.effects &= !EFF_RF_COMMANDED;
        if a.crus_turns > 0 {
            a.crus_turns -= 1;
            if a.crus_turns == 0 {
                a.effects &= !(EFF_CRUS_INDICTED | EFF_CRUS_WARD);
            }
        }
        let mut eff_i = a.effective_initiative();
        if b.round <= 2 && (a.flags & FL_IS_ARMORED_UNHOLD) != 0 {
            eff_i += 40.0;
        }
        if a.waited_last_round != 0 && (a.perks & PERK_RELENTLESS) == 0 {
            eff_i *= 0.75;
        }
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
    crate::policy::refresh_public_focus_blackboard(b);
}

/// Return `(ended, winner_side)`: `0` = Side 0 win, `1` = Side 1 win, `2` = draw, `-1` = ongoing.
/// Strictly perspective-symmetric: flipping all actors' `side` swaps `winner == 0` <-> `winner == 1` bit-identically.
#[inline]
pub fn is_battle_over(b: &FlatBattleState) -> (bool, i8) {
    let mut p_active = 0;
    let mut p_bros = 0;
    let mut p_alive = 0;
    let mut p_has_chief = false;
    let mut e_active = 0;
    let mut e_bros = 0;
    let mut e_alive = 0;
    let mut e_has_chief = false;
    let init_n = b.init_actor_count.min(b.n_actors);
    for i in 0..init_n {
        let a = &b.actors[i];
        if a.non_combatant() {
            continue;
        }
        if a.is_chief() {
            if a.side == 0 {
                p_has_chief = true;
            } else {
                e_has_chief = true;
            }
        }
    }
    for i in 0..b.n_actors {
        let a = &b.actors[i];
        if !a.alive() || a.non_combatant() || a.is_immobile_mortar() {
            continue;
        }
        if a.side == 0 {
            p_alive += 1;
            if !a.is_summon() && !a.is_lich() {
                p_bros += 1;
            }
            if a.morale != MORALE_FLEEING {
                p_active += 1;
            }
        } else {
            e_alive += 1;
            if !a.is_summon() && !a.is_lich() {
                e_bros += 1;
            }
            if a.morale != MORALE_FLEEING {
                e_active += 1;
            }
        }
    }
    let p_out = if p_has_chief { p_bros == 0 || p_active == 0 } else { p_alive == 0 || p_active == 0 };
    let e_out = if e_has_chief { e_bros == 0 || e_active == 0 } else { e_alive == 0 || e_active == 0 };
    if p_out && e_out {
        (true, 2)
    } else if p_out {
        (true, 1)
    } else if e_out {
        (true, 0)
    } else {
        (false, -1)
    }
}

/// Strictly symmetric role weight `w_i` for Gen 80 normalized zero-sum terminal evaluation (1:1 with `crn_search.py`).
#[inline]
pub fn endgame_unit_weight(a: &FlatActor) -> f32 {
    if a.is_chief() {
        2.0
    } else if (a.skills & SK_RALLY) != 0
        || a.is_ranged()
        || a.is_2h()
        || (a.flags & (FL_HVT_ELITE | FL_HVT_CASTER)) != 0
        || (a.effects & EFF_CHAMPION) != 0
    {
        1.3
    } else if a.has_shield() || a.r1_sh_mdef > 0 {
        0.8
    } else {
        1.0
    }
}

/// Gen 82 Ironman Strictly Zero-Sum Normalized Symmetric Terminal Evaluation `Q_sym` (1:1 with `crn_search.py::eval_endgame_state`).
/// Guarantees `eval_endgame_score(s) + eval_endgame_score(flip(s)) == 0.0` across ALL squad sizes (`7v9`, `19v19`, PvE & Mirror).
/// Wins land in `[+145, +305]` (`+330` with surviving Chief), balanced draws near `0`, losses in `[-305, -145]`.
pub fn eval_endgame_score(b: &FlatBattleState) -> f32 {
    let (ended, winner) = is_battle_over(b);
    let mut p_w_init = 0.0f32;
    let mut p_w_alive = 0.0f32;
    let mut e_w_init = 0.0f32;
    let mut e_w_alive = 0.0f32;
    let mut p_vit_s = 0.0f32;
    let mut p_vit_r = 0.0f32;
    let mut e_vit_s = 0.0f32;
    let mut e_vit_r = 0.0f32;
    let mut chief_alive_p = 0.0f32;
    let mut chief_alive_e = 0.0f32;

    for i in 0..b.init_actor_count.min(b.n_actors) {
        let a = &b.actors[i];
        if a.non_combatant() || a.is_summon() || a.is_lich() || a.is_immobile_mortar() {
            continue;
        }
        let w = endgame_unit_weight(a);
        let max_v = (a.hp_max.max(0) + a.body_arm_max.max(0) + a.head_arm_max.max(0)).max(1) as f32;
        let cur_v = if a.alive() {
            (a.hp.max(0) + a.body_arm.max(0) + a.head_arm.max(0)) as f32
        } else {
            0.0
        };
        if a.side == 0 {
            p_w_init += w;
            p_vit_s += max_v;
            p_vit_r += cur_v;
            if a.alive() {
                p_w_alive += w;
                if a.is_chief() {
                    chief_alive_p = 1.0;
                }
            }
        } else {
            e_w_init += w;
            e_vit_s += max_v;
            e_vit_r += cur_v;
            if a.alive() {
                e_w_alive += w;
                if a.is_chief() {
                    chief_alive_e = 1.0;
                }
            }
        }
    }
    let s_p = p_w_alive / p_w_init.max(1.0);
    let s_e = e_w_alive / e_w_init.max(1.0);
    let vit_p = if p_vit_s > 0.0 { p_vit_r / p_vit_s } else { 0.0 };
    let vit_e = if e_vit_s > 0.0 { e_vit_r / e_vit_s } else { 0.0 };
    let win_pts = if ended && winner == 0 {
        145.0
    } else if ended && winner == 1 {
        -145.0
    } else {
        0.0
    };
    win_pts + 130.0 * (s_p - s_e) + 30.0 * (vit_p - vit_e) + 25.0 * (chief_alive_p - chief_alive_e)
}

/// Gen 84 decoupled Ally Survival weight (`w_ally_survive`, PvE Side-0 only):
/// Fixes the Gen 83 `0.80` shieldbearer inversion by valuing living Shieldbearers at `1.35` and protecting irreplaceable cores.
#[inline]
pub fn ally_survive_weight(a: &FlatActor) -> f32 {
    if a.is_summon() || a.is_lich() || a.non_combatant() || a.is_immobile_mortar() {
        0.0
    } else if a.is_chief() || (a.perks & PERK_LONE_WOLF) != 0 {
        2.40
    } else if (a.flags2 & FL2_IS_PLAYER_AVATAR) != 0
        || (a.flags & FL_HVT_ELITE) != 0
        || (a.effects & EFF_CHAMPION) != 0
        || (!a.is_undead() && a.msk >= 84 && a.hp_max >= 85 && (a.body_arm_max >= 230 || (a.perks & PERK_DUELIST) != 0))
    {
        1.65
    } else if !a.is_undead() && (a.has_shield() || a.r1_sh_mdef > 0) {
        1.35
    } else if !a.is_undead() {
        1.20
    } else if a.hp_max >= 100
        || a.body_arm_max >= 150
        || (a.flags2 & (FL2_PALE_GHOST | FL2_SOULBOUND_CORPSE_SRC)) != 0
    {
        0.95
    } else {
        0.70
    }
}

/// Gen 84 decoupled Enemy Threat weight (`w_enemy_threat`, PvE Side-1 only):
/// Prioritizes Casters (1.60), Berserkers/Gunners/Banners/Champions (1.45), heavy 2H/Warlords/Knights (1.30),
/// while keeping enemy shield tanks at `0.65` so firepower is never wasted grinding enemy shields.
#[inline]
pub fn enemy_threat_weight(e: &FlatActor) -> f32 {
    if e.is_summon() || e.is_lich() || e.non_combatant() || e.is_immobile_mortar() {
        0.0
    } else if (e.flags & FL_HVT_CASTER) != 0
        || (e.skills & (SK_RAISE_UNDEAD | SK_SHAMAN_ROOT | SK_INSECTS)) != 0
    {
        1.60
    } else if (e.flags2 & (FL2_IS_ORC_BERSERKER | FL2_HAS_FIREARM)) != 0
        || (e.skills & (SK_RALLY | SK_FIRE_HANDGONNE)) != 0
        || (e.effects & EFF_CHAMPION) != 0
    {
        1.45
    } else if (e.flags2 & FL2_HAS_WARCRY) != 0
        || (e.is_2h() && !e.has_shield())
        || ((e.flags & FL_HVT_ELITE) != 0 && !e.has_shield())
    {
        1.30
    } else if e.has_shield() || e.r1_sh_mdef > 0 {
        0.65
    } else {
        1.00
    }
}

/// Return `(ally_core_loss_frac, enemy_threat_cleared_frac)` under Gen 84 decoupled PvE weights.
#[inline]
pub fn compute_pve_loss_and_clear_fracs(b: &FlatBattleState) -> (f32, f32) {
    let mut p_w_init = 0.0f32;
    let mut p_w_alive = 0.0f32;
    let mut e_w_init = 0.0f32;
    let mut e_w_alive = 0.0f32;
    for i in 0..b.init_actor_count.min(b.n_actors) {
        let a = &b.actors[i];
        if a.non_combatant() || a.is_summon() || a.is_lich() || a.is_immobile_mortar() {
            continue;
        }
        if a.side == 0 {
            let w = ally_survive_weight(a);
            p_w_init += w;
            if a.alive() {
                p_w_alive += w;
            }
        } else {
            let w = enemy_threat_weight(a);
            e_w_init += w;
            if a.alive() {
                e_w_alive += w;
            }
        }
    }
    let ally_loss = (1.0 - p_w_alive / p_w_init.max(1.0)).clamp(0.0, 1.0);
    let enemy_clr = (1.0 - e_w_alive / e_w_init.max(1.0)).clamp(0.0, 1.0);
    (ally_loss, enemy_clr)
}

/// Gen 84 Asymmetric PvE Campaign Utility `U_pve` (ONLY used when `!b.is_mirror && b.use_u_pve`):
/// - Natural win `+155.0`, 32-round timeout `-70.0`, defeat `-165.0`.
/// - Decoupled ally survival (`+155.0 * s_ally`) vs enemy threat remaining (`-115.0 * s_enemy`) + `+30*(vit_p - vit_e) + 25*chief_p`.
/// - Winning-lock core-loss multiplier (`1.0 + 0.85 * ((p_win - 0.78) / 0.22)`) when won or force ratio >= 1.8.
pub fn eval_pve_utility_terminal(b: &FlatBattleState, timed_out: bool) -> f32 {
    let (ended, winner) = is_battle_over(b);
    let mut p_w_init = 0.0f32;
    let mut p_w_alive = 0.0f32;
    let mut e_w_init = 0.0f32;
    let mut e_w_alive = 0.0f32;
    let mut p_vit_s = 0.0f32;
    let mut p_vit_r = 0.0f32;
    let mut e_vit_s = 0.0f32;
    let mut e_vit_r = 0.0f32;
    let mut chief_alive_p = 0.0f32;

    for i in 0..b.init_actor_count.min(b.n_actors) {
        let a = &b.actors[i];
        if a.non_combatant() || a.is_summon() || a.is_lich() || a.is_immobile_mortar() {
            continue;
        }
        let max_v = (a.hp_max.max(0) + a.body_arm_max.max(0) + a.head_arm_max.max(0)).max(1) as f32;
        let cur_v = if a.alive() {
            (a.hp.max(0) + a.body_arm.max(0) + a.head_arm.max(0)) as f32
        } else {
            0.0
        };
        if a.side == 0 {
            let w = ally_survive_weight(a);
            p_w_init += w;
            p_vit_s += max_v;
            p_vit_r += cur_v;
            if a.alive() {
                p_w_alive += w;
                if a.is_chief() || (a.perks & PERK_LONE_WOLF) != 0 {
                    chief_alive_p = 1.0;
                }
            }
        } else {
            let w = enemy_threat_weight(a);
            e_w_init += w;
            e_vit_s += max_v;
            e_vit_r += cur_v;
            if a.alive() {
                e_w_alive += w;
            }
        }
    }
    let s_ally = p_w_alive / p_w_init.max(1.0);
    let s_enemy = e_w_alive / e_w_init.max(1.0);
    let ally_loss = (1.0 - s_ally).clamp(0.0, 1.0);
    let vit_p = if p_vit_s > 0.0 { p_vit_r / p_vit_s } else { 0.0 };
    let vit_e = if e_vit_s > 0.0 { e_vit_r / e_vit_s } else { 0.0 };

    let is_win = ended && winner == 0;
    let is_loss = ended && winner == 1;
    let is_timeout = (ended && winner == 2) || (!ended && (timed_out || b.round >= 32));
    let win_pts = if is_win {
        155.0
    } else if is_loss {
        -165.0
    } else if is_timeout {
        -70.0
    } else {
        0.0
    };

    // Winning-lock core-loss multiplier: amplify permanent core death penalty when victory is locked!
    let force_ratio = p_w_alive / e_w_alive.max(0.25);
    let p_win_proxy = if is_win {
        1.0f32
    } else if !is_loss && force_ratio >= 1.8 {
        0.78 + 0.22 * ((force_ratio - 1.8) / 1.8).clamp(0.0, 1.0)
    } else {
        0.0
    };
    let loss_mult = if p_win_proxy >= 0.78 {
        1.0 + 0.85 * ((p_win_proxy - 0.78) / 0.22).clamp(0.0, 1.0)
    } else {
        1.0
    };
    let ally_term = 155.0 - 155.0 * loss_mult * ally_loss;
    win_pts + ally_term - 115.0 * s_enemy + 30.0 * (vit_p - vit_e) + 25.0 * chief_alive_p
}

/// Dispatch terminal battle utility strictly by `b.is_mirror` and `b.use_u_pve`:
/// - `is_mirror == true || !use_u_pve`: pure zero-sum `eval_endgame_score(b)` (`Q_sym`).
/// - `is_mirror == false && use_u_pve`: Gen 84 asymmetric PvE utility `eval_pve_utility_terminal(b, timed_out)`.
#[inline]
pub fn eval_battle_utility(b: &FlatBattleState, timed_out: bool) -> f32 {
    if b.is_mirror || !b.use_u_pve {
        eval_endgame_score(b)
    } else {
        eval_pve_utility_terminal(b, timed_out)
    }
}
