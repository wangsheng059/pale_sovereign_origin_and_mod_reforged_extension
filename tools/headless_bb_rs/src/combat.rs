//! Exact Battle Brothers + Reforged 0.9.3 + Pale Sovereign combat physics & Hard Constraints.

use crate::hex::{adj_shieldwall_allies, surrounded_count, zoc_count_at};
use crate::state::*;

#[derive(Copy, Clone, Debug)]
pub struct AttackProfile {
    pub is_ranged: bool,
    pub is_aoe: bool,
    pub is_stun: bool,
    pub is_disarm: bool,
    pub is_decap: bool,
    pub is_knockback: bool,
    pub is_hook: bool,
    pub is_aimed: bool,
    pub is_spider_bite: bool,
    pub is_hyena_bite: bool,
    pub is_knee_arrow: bool,
    pub is_shield_bash: bool,
    pub ap_cost: i16,
    pub fat_cost: i16,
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
        Self {
            is_ranged: is_r,
            is_aoe: false,
            is_stun: false,
            is_disarm: false,
            is_decap: false,
            is_knockback: false,
            is_hook: false,
            is_aimed: false,
            is_spider_bite: (a.skills & SK_SPIDER_BITE) != 0,
            is_hyena_bite: (a.skills & SK_HYENA_BITE) != 0,
            is_knee_arrow: false,
            is_shield_bash: false,
            ap_cost: a.pri_ap as i16,
            fat_cost: a.pri_fat as i16,
            min_r: a.pri_min_r as i32,
            max_r: a.pri_max_r as i32,
            hit_bonus: a.pri_hit_b as i32,
            dist_pen: a.pri_dist_pen as i32,
            dir_mult: a.dir_mult,
            arm_mult: a.arm_mult,
            dmg_mult: 1.0,
            use_shield: a.pri_use_sh != 0,
        }
    }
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
        if atk.fa_stacks > 0 {
            rsk_add += (atk.fa_stacks as f32) * 10.0;
        }
        let atk_val = atk.effective_rsk_float() + rsk_add * atk.skill_mult();
        let mut def_val = tgt.effective_rdef(adj_sw) as f32;
        if (tgt.perks & PERK_ANTICIPATION) != 0 && d > 0 {
            let ant = ((d as f32 * (1.0 + 0.10 * (tgt.base_rdef.max(0) as f32))).floor() as i32).max(10);
            def_val += ((ant as f32) * tgt.champion_def_mult()).floor();
        }
        if (tgt.effects & EFF_GHOST_RACIAL) != 0 && d > 1 {
            def_val += ((d - 1) * 10) as f32;
        }
        if !prof.use_shield && tgt.has_shield() {
            let (_, live_sr) = tgt.shield_live_def();
            def_val -= live_sr as f32;
        }
        if def_val > 50.0 {
            def_val = 50.0 + (def_val - 50.0) * 0.5;
        }
        to_hit = atk_val - def_val + ((d - prof.min_r).max(0) * dyn_hpt) as f32;
    } else {
        let mut dyn_hb = prof.hit_bonus;
        if d == 1 && prof.max_r >= 2 && (atk.flags & FL_HAS_POLEARM_WEP) != 0 && (atk.perks & PERK_MAST_POLEARM) == 0 {
            dyn_hb -= 15;
        }
        let mut msk_add = (dyn_hb + atk.acc_add as i32) as f32;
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
        // Possess Undead MSk boost (`+10 + will/8`)
        if atk.possessed_turns > 0 || (atk.effects & EFF_POSSESSED) != 0 {
            msk_add += (10 + (atk.will.max(0) / 8)) as f32;
        }
        if atk.fa_stacks > 0 {
            msk_add += (atk.fa_stacks as f32) * 10.0;
        }
        // Reforged `rf_reach` triangle sum `5, 4, 3, 2, 1`
        if atk.aff_reach != 0 && tgt.aff_reach != 0 && d <= 2 && !((atk.effects & EFF_GHOST_RACIAL) != 0 && atk.reach <= 0) {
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
                let mut diff = (atk.reach as i32) - (tgt.reach as i32);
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
        let atk_val = atk.effective_msk_float() + msk_add * atk.skill_mult();
        let mut def_val = tgt.effective_mdef(adj_sw) as f32;
        if tgt.curse_turns > 0 || (tgt.effects & EFF_CURSED) != 0 {
            def_val -= 10.0;
        }
        if (tgt.effects & EFF_GHOST_RACIAL) != 0 && d > 1 {
            def_val += ((d - 1) * 10) as f32;
        }
        if !prof.use_shield && tgt.has_shield() {
            let (live_sm, _) = tgt.shield_live_def();
            def_val -= live_sm as f32;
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
    let cur_arm = if is_head { tgt.head_arm } else { tgt.body_arm } as f32;
    let arm_tot = (tgt.body_arm + tgt.head_arm) as f32;

    let mut ob_tot = 1.0f32;
    let mut ob_reg = 1.0f32;
    let mut ob_arm = 1.0f32;
    let mut ob_dir = 1.0f32;

    if (tgt.perks & PERK_BATTLE_FORGED) != 0 {
        ob_arm *= (1.0 - 0.0005 * arm_tot).max(0.38);
    }
    if (tgt.perks & PERK_NIMBLE) != 0 {
        ob_reg *= tgt.nimble_hp;
        ob_arm *= tgt.nimble_arm;
    }
    if (tgt.perks & PERK_POISE) != 0 {
        ob_reg *= tgt.poise_hp;
        ob_arm *= tgt.poise_arm;
    }
    if (tgt.flags & FL_SKELETON) != 0 && (prof.is_ranged || atk.pri_is_pierce != 0) {
        ob_reg *= if prof.is_ranged { 0.33 } else { 0.50 };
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
    if (tgt.perks & PERK_MAN_OF_STEEL) != 0 && cur_arm > 0.0 {
        let mos_b = ((cur_arm * 0.1).floor() as i32).min(100);
        ob_dir *= (1.0 - (mos_b as f32) * 0.01).max(0.0);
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
    if is_head && (tgt.perks & PERK_STEEL_BROW) == 0 && (tgt.flags & FL_SKELETON) == 0 {
        dmg *= h_m;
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
) -> (f32, f32) {
    let cur_arm = if is_head { tgt.head_arm } else { tgt.body_arm } as f32;
    let arm_tot = (tgt.body_arm + tgt.head_arm) as f32;

    let mut ob_tot = 1.0f32;
    let mut ob_reg = 1.0f32;
    let mut ob_arm = 1.0f32;
    let mut ob_dir = 1.0f32;

    if (tgt.perks & PERK_BATTLE_FORGED) != 0 {
        ob_arm *= (1.0 - 0.0005 * arm_tot).max(0.38);
    }
    if (tgt.perks & PERK_NIMBLE) != 0 {
        ob_reg *= tgt.nimble_hp;
        ob_arm *= tgt.nimble_arm;
    }
    if (tgt.perks & PERK_POISE) != 0 {
        ob_reg *= tgt.poise_hp;
        ob_arm *= tgt.poise_arm;
    }
    if (tgt.flags & FL_SKELETON) != 0 && (prof.is_ranged || atk.pri_is_pierce != 0) {
        ob_reg *= if prof.is_ranged { 0.33 } else { 0.50 };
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
    if (tgt.perks & PERK_MAN_OF_STEEL) != 0 && cur_arm > 0.0 {
        let mos_b = ((cur_arm * 0.1).floor() as i32).min(100);
        ob_dir *= (1.0 - (mos_b as f32) * 0.01).max(0.0);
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
    if is_head && (tgt.perks & PERK_STEEL_BROW) == 0 && (tgt.flags & FL_SKELETON) == 0 {
        dmg *= h_m;
    }
    (dmg.max(0.0), a_hit.max(0.0))
}

/// Deterministic expected `(hp_dmg, arm_dmg)` preview matching `engine.py:expected_damage_against`.
pub fn expected_damage_against(b: &FlatBattleState, atk_uid: usize, tgt_uid: usize, prof: &AttackProfile) -> (f32, f32) {
    let atk = &b.actors[atk_uid];
    let tgt = &b.actors[tgt_uid];
    let mut avg_base = 0.5 * ((atk.dmg_min + atk.dmg_max) as f32);
    if atk.pri_is_overhead != 0 {
        avg_base += 20.0;
    }
    let mut mult = prof.dmg_mult * atk.dmg_tot_mult * if prof.is_ranged { atk.ranged_mult } else { atk.melee_mult };
    if atk.pri_is_split_man != 0 { mult *= 1.35; }
    if (atk.effects & EFF_PALE_DEAD_CMD) != 0 && atk.side != tgt.side { mult *= 1.10; }
    if (atk.effects & EFF_PALE_FIRST_STRIKE) != 0 && atk.side != tgt.side && tgt.turn_started == 0 && tgt.is_turn_done == 0 { mult *= 1.25; }
    if (atk.effects & EFF_PALE_FLESH_FRENZY) != 0 {
        let st = (((1.0 - atk.hp_pct()) * 10.0 + 1e-4).floor() as i32).clamp(0, 6);
        mult *= 1.0 + (st as f32) * 0.05;
    }
    if !prof.is_ranged && (atk.possessed_turns > 0 || (atk.effects & EFF_POSSESSED) != 0) { mult *= 1.25; }
    if !prof.is_ranged && (atk.curse_turns > 0 || (atk.effects & EFF_CURSED) != 0) { mult *= 0.80; }
    if atk.kf_turns > 0 { mult *= 1.25; }
    if (atk.perks & PERK_DECISIVE) != 0 && atk.decisive_stacks >= 3 { mult *= 1.15; }
    if (atk.effects & EFF_DISTRACTED) != 0 || atk.distracted_turns > 0 { mult *= 0.65; }
    if (atk.perks & PERK_COUP_DE_GRACE) != 0 && (tgt.is_stunned() || tgt.is_rooted()) { mult *= 1.20; }
    let d = b.map.tile_dist(atk.tile, tgt.tile);
    if prof.is_ranged && (atk.flags & FL_IS_THROW) != 0 && (atk.perks & PERK_MAST_THROWING) != 0 {
        if d <= 2 { mult *= 1.30; } else if d == 3 { mult *= 1.20; }
    }
    let mut eff_dir_add = atk.dir_add + if prof.is_ranged { atk.dir_ranged_add } else { atk.dir_melee_add };
    if !prof.is_ranged && (atk.perks & PERK_DUELIST) != 0 && atk.pri_is_wep != 0 {
        if !atk.is_2h() {
            eff_dir_add += if atk.has_shield() { 0.35 } else { 0.25 };
        } else if prof.ap_cost <= 4 {
            eff_dir_add += 0.15;
        }
    }
    if prof.is_ranged && (atk.perks & PERK_STEADY_BRACE) != 0 && (atk.flags & FL_IS_XBOW) != 0 && atk.tiles_moved == 0 {
        eff_dir_add += 0.10;
    }
    let dir_m = (prof.dir_mult + eff_dir_add).clamp(0.0, 1.0);
    let raw_reg = avg_base * mult * atk.dmg_reg_mult;
    let raw_arm = avg_base * mult * prof.arm_mult;
    let (bh, ba) = calc_expected_damage_part_f32(tgt, atk, prof, false, raw_reg, raw_arm, dir_m);
    let (hh, ha) = calc_expected_damage_part_f32(tgt, atk, prof, true, raw_reg, raw_arm, dir_m);
    let p_head = if prof.is_knee_arrow { 0.0 } else { (atk.head_chance.clamp(0, 95) as f32) * 0.01 };
    (
        bh * (1.0 - p_head) + hh * p_head,
        ba * (1.0 - p_head) + ha * p_head,
    )
}

/// Morale check on `uid` (`delta = -1` drop, `mod_val` difficulty modifier).
pub fn check_morale(b: &mut FlatBattleState, uid: usize, mod_val: i32) {
    let a = &b.actors[uid];
    if !a.alive() || a.is_undead() || a.morale == MORALE_IGNORE || a.morale <= MORALE_FLEEING {
        return;
    }
    let brav = (a.effective_bravery().round() as i32 + mod_val).clamp(5, 95);
    let roll = b.rng.randint(1, 100);
    if roll > brav {
        b.actors[uid].morale = (b.actors[uid].morale - 1).max(MORALE_FLEEING);
    }
}

/// Handle actor death, corpse drop (suppressed by `Decapitate`), Berserk +4 AP, Killing Frenzy, and morale cascade.
pub fn on_actor_killed(b: &mut FlatBattleState, killer_uid: Option<usize>, victim_uid: usize, decapitated: bool) {
    let v_tile = b.actors[victim_uid].tile;
    let v_side = b.actors[victim_uid].side;
    let v_skel = (b.actors[victim_uid].flags & FL_SKELETON) != 0;
    let v_ghost = (b.actors[victim_uid].effects & EFF_GHOST_RACIAL) != 0;
    let v_sum = b.actors[victim_uid].is_summon();
    let v_hp_max = b.actors[victim_uid].hp_max;
    let v_arm = b.actors[victim_uid].body_arm.max(0);

    b.actors[victim_uid].flags &= !FL_ALIVE;
    b.actors[victim_uid].hp = 0;
    b.actors[victim_uid].is_turn_done = 1;
    if v_tile >= 0 && (v_tile as usize) < b.map.n_tiles && b.occ_actor[v_tile as usize] == victim_uid as i16 {
        b.occ_actor[v_tile as usize] = -1;
        if !decapitated && !v_skel && !v_ghost && !v_sum {
            b.corpse_tile[v_tile as usize] = 1;
            b.corpse_max_hp[v_tile as usize] = v_hp_max.max(55);
            b.corpse_armor[v_tile as usize] = v_arm;
        }
    }
    if v_side == 1 {
        b.p_kills += 1;
    } else {
        b.e_kills += 1;
    }

    if let Some(ku) = killer_uid {
        let k = &mut b.actors[ku];
        if k.alive() {
            if (k.perks & PERK_BERSERK) != 0 && k.berserk_spent == 0 {
                k.berserk_spent = 1;
                k.ap = (k.ap + 4).min(k.dynamic_ap_max());
            }
            if (k.perks & PERK_KILLING_FRENZY) != 0 {
                k.kf_turns = 2;
            }
            if !k.is_undead() && k.morale < MORALE_CONFIDENT {
                if b.rng.randint(1, 100) <= (k.effective_bravery().round() as i32).clamp(15, 95) {
                    k.morale = (k.morale + 1).min(MORALE_CONFIDENT);
                }
            }
        }
    }

    // Ally-death morale ripple within 4 tiles
    if v_tile >= 0 && !v_sum {
        for i in 0..b.n_actors {
            if b.actors[i].alive() && b.actors[i].side == v_side && !b.actors[i].is_undead() {
                if b.map.tile_dist(b.actors[i].tile, v_tile) <= 4 {
                    check_morale(b, i, -15);
                }
            }
        }
    }
}

/// Resolve one combat attack roll & damage application (consumes AP/Fatigue/Ammo).
pub fn execute_attack(b: &mut FlatBattleState, atk_uid: usize, tgt_uid: usize, prof: &AttackProfile) -> bool {
    if !b.actors[atk_uid].alive() || !b.actors[tgt_uid].alive() {
        return false;
    }
    if b.actors[atk_uid].ap < prof.ap_cost {
        return false;
    }
    let eff_fat = b.actors[atk_uid].active_skill_fat_cost(prof.fat_cost);
    if b.actors[atk_uid].uses_fatigue() && b.actors[atk_uid].fat + eff_fat > b.actors[atk_uid].fat_max {
        return false;
    }

    b.actors[atk_uid].ap -= prof.ap_cost;
    if b.actors[atk_uid].uses_fatigue() {
        b.actors[atk_uid].fat = (b.actors[atk_uid].fat + eff_fat).min(b.actors[atk_uid].fat_max);
    }
    b.actors[atk_uid].used_skill = 1;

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
    if prof.is_ranged {
        let used_ta = (b.actors[atk_uid].effects & EFF_TAKE_AIM) != 0 && (b.actors[atk_uid].flags & FL_IS_XBOW) != 0;
        b.actors[atk_uid].effects &= !EFF_TAKE_AIM;
        if !used_ta {
            let at = b.actors[atk_uid].tile;
            let tt = b.actors[tgt_uid].tile;
            let d = b.map.tile_dist(at, tt);
            if d >= 2 {
                // Check if any actor stands adjacent to target closer to attacker
                let mut blocker: Option<usize> = None;
                for dir in 0..6 {
                    let nb = b.map.neighbors[tt as usize][dir];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 && b.map.tile_dist(at, nb) < d {
                        let bu = b.occ_actor[nb as usize] as usize;
                        if bu != atk_uid && b.actors[bu].alive() {
                            blocker = Some(bu);
                            break;
                        }
                    }
                }
                if let Some(bu) = blocker {
                    let div_pct = if (b.actors[atk_uid].perks & PERK_BULLSEYE) != 0 { 50 } else { 75 };
                    if b.rng.randint(1, 100) <= div_pct {
                        actual_tgt = bu;
                    }
                }
            }
        }
    }

    // Overwhelm applies even on miss!
    if (b.actors[atk_uid].perks & PERK_OVERWHELM) != 0 && b.actors[actual_tgt].is_turn_done == 0 {
        b.actors[actual_tgt].overwhelm_stacks = (b.actors[actual_tgt].overwhelm_stacks + 1).min(5);
    }

    let hc = calc_hitchance(b, atk_uid, actual_tgt, prof);
    let roll = b.rng.randint(1, 100);
    if roll > hc {
        if (b.actors[atk_uid].perks & PERK_FAST_ADAPTION) != 0 {
            b.actors[atk_uid].fa_stacks = (b.actors[atk_uid].fa_stacks + 1).min(5);
        }
        return true;
    }

    // Hit!
    b.actors[atk_uid].fa_stacks = 0;
    if (b.actors[atk_uid].perks & PERK_REACH_ADV) != 0 && b.actors[atk_uid].is_2h() {
        b.actors[atk_uid].reach_adv_stacks = (b.actors[atk_uid].reach_adv_stacks + 1).min(5);
    }

    // Disarm / Knockback / Hook special resolution
    if prof.is_disarm {
        if (b.actors[actual_tgt].flags & FL_IMM_DISARM) == 0 {
            b.actors[actual_tgt].disarm_turns = b.actors[actual_tgt].disarm_turns.max(1);
        }
        return true;
    }
    if prof.is_knockback {
        if (b.actors[actual_tgt].flags & FL_IMM_KB) == 0 && !b.actors[actual_tgt].is_rooted() && (b.actors[actual_tgt].effects & EFF_INDOMITABLE) == 0 {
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
        return true;
    }
    if prof.is_shield_bash {
        b.actors[actual_tgt].daze_turns = b.actors[actual_tgt].daze_turns.max(2);
        b.actors[actual_tgt].effects |= EFF_DAZED;
        return true;
    }
    if prof.is_hook {
        if (b.actors[actual_tgt].flags & FL_IMM_KB) == 0 && !b.actors[actual_tgt].is_rooted() && (b.actors[actual_tgt].effects & EFF_INDOMITABLE) == 0 {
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
            }
        }
        return true;
    }

    // Standard damage roll (1:1 synced with `expected_damage_against`)
    let mut base_roll = b.rng.randint(b.actors[atk_uid].dmg_min as i32, b.actors[atk_uid].dmg_max as i32) as f32;
    if b.actors[atk_uid].pri_is_overhead != 0 && !prof.is_ranged && !prof.is_stun && !prof.is_aoe {
        base_roll += 20.0;
    }
    let mut mult = prof.dmg_mult
        * b.actors[atk_uid].dmg_tot_mult
        * if prof.is_ranged { b.actors[atk_uid].ranged_mult } else { b.actors[atk_uid].melee_mult };
    if b.actors[atk_uid].pri_is_split_man != 0 && !prof.is_ranged && !prof.is_aoe { mult *= 1.35; }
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
    if !prof.is_ranged && (b.actors[atk_uid].curse_turns > 0 || (b.actors[atk_uid].effects & EFF_CURSED) != 0) {
        mult *= 0.80;
    }
    if b.actors[atk_uid].kf_turns > 0 { mult *= 1.25; }
    if (b.actors[atk_uid].perks & PERK_DECISIVE) != 0 && b.actors[atk_uid].decisive_stacks >= 3 { mult *= 1.15; }
    if (b.actors[atk_uid].effects & EFF_DISTRACTED) != 0 || b.actors[atk_uid].distracted_turns > 0 { mult *= 0.65; }
    if (b.actors[atk_uid].effects & EFF_DAZED) != 0 || b.actors[atk_uid].daze_turns > 0 { mult *= 0.75; }
    if (b.actors[atk_uid].perks & PERK_COUP_DE_GRACE) != 0 && (b.actors[actual_tgt].is_stunned() || b.actors[actual_tgt].is_rooted()) {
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
    if !prof.is_ranged && (b.actors[atk_uid].perks & PERK_DUELIST) != 0 && b.actors[atk_uid].pri_is_wep != 0 {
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
    {
        eff_dir_add += 0.10;
    }
    let dir_m = (prof.dir_mult + eff_dir_add).clamp(0.0, 1.0);
    let is_head = !prof.is_knee_arrow && b.rng.randint(1, 100) <= b.actors[atk_uid].head_chance as i32;
    let raw_reg = base_roll * mult * b.actors[atk_uid].dmg_reg_mult;
    let raw_arm = base_roll * mult * prof.arm_mult;
    let (hp_dmg, arm_dmg) = calc_hit_damage_received(&b.actors[actual_tgt], &b.actors[atk_uid], prof, is_head, raw_reg, raw_arm, dir_m);

    if is_head {
        b.actors[actual_tgt].head_arm = (b.actors[actual_tgt].head_arm - arm_dmg as i16).max(0);
    } else {
        b.actors[actual_tgt].body_arm = (b.actors[actual_tgt].body_arm - arm_dmg as i16).max(0);
    }
    b.actors[actual_tgt].hp -= hp_dmg as i16;
    if b.actors[atk_uid].side == 0 {
        b.p_dmg += hp_dmg + arm_dmg;
    } else {
        b.e_dmg += hp_dmg + arm_dmg;
    }

    // Nine Lives trigger
    if b.actors[actual_tgt].hp <= 0 && (b.actors[actual_tgt].perks & PERK_NINE_LIVES) != 0 && b.actors[actual_tgt].nine_lives_used == 0 {
        b.actors[actual_tgt].nine_lives_used = 1;
        b.actors[actual_tgt].hp = b.rng.randint(11, 15) as i16;
        b.actors[actual_tgt].bleed_stacks = 0;
        b.actors[actual_tgt].poison_turns = 0;
    }

    if b.actors[actual_tgt].hp <= 0 {
        on_actor_killed(b, Some(atk_uid), actual_tgt, prof.is_decap);
        return true;
    }

    // Post-hit status effects: Stun / Bleed / Poison / Morale check
    if prof.is_stun && (b.actors[actual_tgt].flags & FL_IMM_STUN) == 0 && (b.actors[actual_tgt].effects & EFF_INDOMITABLE) == 0 {
        b.actors[actual_tgt].stun_turns = b.actors[actual_tgt].stun_turns.max(if b.actors[atk_uid].is_2h() { 2 } else { 1 });
        b.actors[actual_tgt].effects |= EFF_STUNNED;
        b.actors[actual_tgt].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    }
    if prof.is_knee_arrow && !b.actors[actual_tgt].is_undead() {
        b.actors[actual_tgt].stagger_turns = b.actors[actual_tgt].stagger_turns.max(2);
        b.actors[actual_tgt].knee_arrow_turns = b.actors[actual_tgt].knee_arrow_turns.max(2);
        b.actors[actual_tgt].effects |= EFF_KNEE_ARROW | EFF_STAGGERED;
    }
    if hp_dmg >= 6 && (b.actors[actual_tgt].flags & FL_IMM_BLEED) == 0 && !b.actors[actual_tgt].is_undead() {
        if (b.actors[atk_uid].flags & FL_HAS_CLEAVER_WEP) != 0 || prof.is_hyena_bite {
            b.actors[actual_tgt].bleed_stacks = (b.actors[actual_tgt].bleed_stacks + 1).min(5);
            b.actors[actual_tgt].bleed_turns = b.actors[actual_tgt].bleed_turns.max(2);
        }
        if prof.is_spider_bite {
            b.actors[actual_tgt].bleed_stacks = (b.actors[actual_tgt].bleed_stacks + 1).min(5);
            b.actors[actual_tgt].bleed_turns = b.actors[actual_tgt].bleed_turns.max(3);
        }
        if (b.actors[atk_uid].flags & FL_IS_GOBLIN) != 0 {
            b.actors[actual_tgt].poison_turns = b.actors[actual_tgt].poison_turns.max(2);
            b.actors[actual_tgt].effects |= EFF_POISONED;
        }
    }
    if hp_dmg >= 15 || ((b.actors[atk_uid].perks & PERK_FEARSOME) != 0 && hp_dmg >= 1) {
        let mod_m = if (b.actors[atk_uid].perks & PERK_FEARSOME) != 0 { -20 } else { -10 };
        check_morale(b, actual_tgt, mod_m);
    }
    true
}

/// Find legal Unhold `actives.fling_back` knockback destination behind `t_tile` away from `u_tile`.
/// Checks straight-back direction `d`, then flanking back directions `(d+1)%6` and `(d+5)%6`,
/// matching Battle Brothers `findTileToKnockBackTo` (empty, unblocked, elevation <= target + 1, dist == 2).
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
    let cand_dirs = [d0, (d0 + 1) % 6, (d0 + 5) % 6];
    for &cd in &cand_dirs {
        let dest = b.map.neighbors[tu][cd];
        if dest < 0 {
            continue;
        }
        let du = dest as usize;
        if du < b.map.n_tiles
            && b.occ_actor[du] < 0
            && b.map.static_blocked[du] == 0
            && b.map.levels[du] <= b.map.levels[tu] + 1
            && b.map.tile_dist(u_tile, dest) == 2
        {
            return dest;
        }
    }
    -1
}

/// Exact Battle Brothers + Reforged 0.9.3 Unhold `actives.fling_back` execution:
/// - Auto-hits (completely bypasses MDef & Shieldwall!);
/// - Flings adjacent defender into open rear tile, stripping Shieldwall / Spearwall / Riposte;
/// - Unhold immediately steps into defender's vacated tile ignoring ZoC;
/// - Applies +10 Fatigue, Stagger, and impact + elevation-drop HP damage.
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
        || (b.actors[tgt_uid].effects & EFF_INDOMITABLE) != 0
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

    // Displace defender to rear tile & Unhold steps into vacated tile ignoring ZoC
    let drop_lvl = (b.map.levels[t_tile as usize] - b.map.levels[dest as usize]).max(0) as i32;
    b.occ_actor[u_tile as usize] = -1;
    b.occ_actor[t_tile as usize] = atk_uid as i16;
    b.occ_actor[dest as usize] = tgt_uid as i16;
    b.actors[tgt_uid].tile = dest;
    b.actors[atk_uid].tile = t_tile;
    b.actors[atk_uid].tiles_moved += 1;
    b.actors[atk_uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);

    // Strip target defensive stances, add +10 Fatigue, apply Stagger
    b.actors[tgt_uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    if b.actors[tgt_uid].uses_fatigue() {
        b.actors[tgt_uid].fat = (b.actors[tgt_uid].fat + 10).min(b.actors[tgt_uid].fat_max);
    }
    b.actors[tgt_uid].stagger_turns = b.actors[tgt_uid].stagger_turns.max(1);
    b.actors[tgt_uid].effects |= EFF_STAGGERED;

    // Impact + elevation fall HP damage (bypasses Shieldwall & armor)
    let raw_dmg = b.rng.randint(10, 20) + drop_lvl * 10;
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
        check_morale(b, tgt_uid, -10);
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
    // Check ZoC AoO if leaving hostile ZoC (bypassed by Footwork or `rf_cover_ally`)
    if !ignore_zoc && !covered && zoc_count_at(b, old_t, b.actors[uid].side) > 0 {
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
    b.actors[uid].ap = (b.actors[uid].ap - ap_cost).max(0);
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_cost).min(b.actors[uid].fat_max);
    }
    b.actors[uid].tiles_moved += steps;
    b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE | EFF_COVERED_BY_ALLY);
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
    // Clear expired stances unless Shield Sergeant adjacent
    let mut keep_sw = false;
    if (b.actors[uid].effects & EFF_SHIELDWALL) != 0 && b.actors[uid].has_shield() {
        let self_sgt = (b.actors[uid].perks & PERK_SHIELD_SERGEANT) != 0;
        let tu = b.actors[uid].tile as usize;
        for d in 0..6 {
            let nb = b.map.neighbors[tu][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let ou = b.occ_actor[nb as usize] as usize;
                if b.actors[ou].alive() && b.actors[ou].side == b.actors[uid].side && b.actors[ou].has_shield() {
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
    b.actors[uid].effects &= !(EFF_SPEARWALL | EFF_RIPOSTE | EFF_INDOMITABLE | EFF_ADRENALINE);
    b.actors[uid].tiles_moved = 0;
    b.actors[uid].used_skill = 0;
    b.actors[uid].berserk_spent = 0;
    b.actors[uid].quick_hands_spent = 0;
    b.actors[uid].reach_adv_stacks = 0;
    b.actors[uid].soften_blows_used = 0;
    b.actors[uid].turn_started = 1;

    // Auto-grant free Shieldwall next to Shield Sergeant
    if b.actors[uid].has_shield() && (b.actors[uid].skills & SK_SHIELDWALL) != 0 && !b.actors[uid].is_stunned() && b.actors[uid].morale != MORALE_FLEEING {
        let self_sgt = (b.actors[uid].perks & PERK_SHIELD_SERGEANT) != 0;
        let tu = b.actors[uid].tile as usize;
        for d in 0..6 {
            let nb = b.map.neighbors[tu][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let ou = b.occ_actor[nb as usize] as usize;
                if b.actors[ou].alive() && b.actors[ou].side == b.actors[uid].side && (b.actors[ou].skills & SK_SHIELDWALL) != 0 {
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

    // Bleed / poison DoT ticks
    if b.actors[uid].bleed_stacks > 0 && b.actors[uid].bleed_turns > 0 {
        let dmg = (b.actors[uid].bleed_stacks as i16) * 5;
        b.actors[uid].hp -= dmg;
        b.actors[uid].bleed_turns -= 1;
        if b.actors[uid].bleed_turns <= 0 {
            b.actors[uid].bleed_stacks = 0;
        }
        if b.actors[uid].hp <= 0 {
            on_actor_killed(b, None, uid, false);
            return false;
        }
    }
    if b.actors[uid].poison_turns > 0 && !b.actors[uid].is_undead() {
        b.actors[uid].hp -= 5;
        b.actors[uid].poison_turns -= 1;
        if b.actors[uid].poison_turns <= 0 {
            b.actors[uid].effects &= !EFF_POISONED;
        }
        if b.actors[uid].hp <= 0 {
            on_actor_killed(b, None, uid, false);
            return false;
        }
    }

    // AP & Fatigue recovery
    b.actors[uid].ap = b.actors[uid].dynamic_ap_max();
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat - b.actors[uid].fat_rec).max(0);
    }

    // Timed debuff & Pale Sovereign buff decrements
    if b.actors[uid].kf_turns > 0 { b.actors[uid].kf_turns -= 1; }
    if b.actors[uid].possessed_turns > 0 {
        b.actors[uid].possessed_turns -= 1;
        if b.actors[uid].possessed_turns <= 0 { b.actors[uid].effects &= !EFF_POSSESSED; }
    }
    if b.actors[uid].infusion_turns > 0 {
        b.actors[uid].infusion_turns -= 1;
        if b.actors[uid].infusion_turns <= 0 { b.actors[uid].effects &= !EFF_INFUSED; }
    }
    if b.actors[uid].curse_turns > 0 {
        b.actors[uid].curse_turns -= 1;
        if b.actors[uid].curse_turns <= 0 { b.actors[uid].effects &= !EFF_CURSED; }
    }
    if b.actors[uid].prey_turns > 0 {
        b.actors[uid].prey_turns -= 1;
        if b.actors[uid].prey_turns <= 0 { b.actors[uid].effects &= !EFF_PALE_PREY; }
    }
    if b.actors[uid].knee_arrow_turns > 0 {
        b.actors[uid].knee_arrow_turns -= 1;
        if b.actors[uid].knee_arrow_turns <= 0 { b.actors[uid].effects &= !EFF_KNEE_ARROW; }
    }
    b.actors[uid].effects &= !EFF_COVERED_BY_ALLY;
    if b.actors[uid].daze_turns > 0 {
        b.actors[uid].daze_turns -= 1;
        if b.actors[uid].daze_turns <= 0 { b.actors[uid].effects &= !EFF_DAZED; }
    }
    if b.actors[uid].stagger_turns > 0 {
        b.actors[uid].stagger_turns -= 1;
        if b.actors[uid].stagger_turns <= 0 { b.actors[uid].effects &= !EFF_STAGGERED; }
    }
    if b.actors[uid].stun_turns > 0 {
        b.actors[uid].stun_turns -= 1;
        if b.actors[uid].stun_turns <= 0 { b.actors[uid].effects &= !EFF_STUNNED; }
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
    let a = &mut b.actors[uid];
    if !a.alive() || a.is_turn_done == 0 {
        return;
    }
    if (a.perks & PERK_DECISIVE) != 0 && a.wait_spent == 0 {
        a.decisive_stacks = (a.decisive_stacks + 1).min(3);
    }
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
}

#[inline]
pub fn wait_actor_turn(b: &mut FlatBattleState, uid: usize) {
    if b.actors[uid].wait_spent != 0 {
        b.actors[uid].is_turn_done = 1;
        return;
    }
    b.actors[uid].wait_spent = 1;
    b.actors[uid].waited_last_round = 1;
    b.actors[uid].decisive_stacks = 0;
    // Reforged `perk_rf_second_wind.nut`: Waiting recovers AP up to `min(4, max_ap)`.
    if (b.actors[uid].perks & PERK_SECOND_WIND) != 0 {
        let target_ap = 4i16.min(b.actors[uid].dynamic_ap_max());
        if b.actors[uid].ap < target_ap {
            b.actors[uid].ap = target_ap;
        }
    }
    b.push_tq(uid as u16);
}

/// Start a new round and sort living actors descending by Reforged TurnOrderInitiative.
pub fn start_new_round(b: &mut FlatBattleState) {
    b.round += 1;
    let mut order: [(f32, u16); MAX_ACTORS] = [(0.0, 0); MAX_ACTORS];
    let mut n = 0usize;
    for i in 0..b.n_actors {
        let a = &mut b.actors[i];
        if !a.alive() || a.non_combatant() {
            continue;
        }
        a.is_turn_done = 0;
        a.wait_spent = 0;
        a.overwhelm_stacks = 0;
        a.turn_started = 0;
        a.soften_blows_used = 0;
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
        if !a.alive() || a.non_combatant() {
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

/// Gen 80 Strictly Zero-Sum Normalized Symmetric Terminal Evaluation `Q_sym` (1:1 with `crn_search.py::eval_endgame_state`).
/// Guarantees `eval_endgame_score(s) + eval_endgame_score(flip(s)) == 0.0` across ALL squad sizes (`7v9`, `19v19`, PvE & Mirror).
/// Wins land in `[+200, +305]` (`+330` with surviving Chief), balanced draws near `0`, losses in `[-305, -200]`.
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
        if a.non_combatant() || a.is_summon() || a.is_lich() {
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
        200.0
    } else if ended && winner == 1 {
        -200.0
    } else {
        0.0
    };
    win_pts + 80.0 * (s_p - s_e) + 25.0 * (vit_p - vit_e) + 25.0 * (chief_alive_p - chief_alive_e)
}
