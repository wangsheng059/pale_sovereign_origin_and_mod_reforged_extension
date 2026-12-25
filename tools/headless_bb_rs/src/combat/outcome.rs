//! Battle termination and terminal scoring.

use crate::state::*;

/// Whether the unit is none of its own in the score. A lindwurm counts once, by its body.
fn is_uncounted(a: &FlatActor) -> bool {
    a.non_combatant() || a.is_eggs() || a.is_summon() || a.is_lich() || a.is_immobile_mortar() || a.is_lindwurm_tail() && a.other_half().is_some()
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
        if !a.alive() || a.non_combatant() || a.is_immobile_mortar() || a.is_eggs() {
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
            if a.morale != MORALE_FLEEING && !a.leaving {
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
        if is_uncounted(a) {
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
    let mut base_score =
        win_pts + 130.0 * (s_p - s_e) + 30.0 * (vit_p - vit_e) + 25.0 * (chief_alive_p - chief_alive_e);
    if !ended {
        // Strictly antisymmetric anti-regeneration focus & stall utility: `Phi(0,1) - Phi(1,0)`.
        // Rewards deep focus damage against high-regen targets and penalizes late-round stalling.
        let term01 = regen_focus_and_stall_phi(b, 0, 1);
        let term10 = regen_focus_and_stall_phi(b, 1, 0);
        base_score += term01 - term10;
    }
    base_score
}

#[inline]
fn is_high_regen_unit(a: &FlatActor) -> bool {
    (a.effects & EFF_UNHOLD_RACIAL) != 0
        || (a.perks & PERK_PALE_REGEN) != 0
        || (a.effects2 & EFF2_PALE_ROT_REGEN) != 0
        || a.minion_hp_regen > 0
}

#[inline]
fn regen_focus_and_stall_phi(b: &FlatBattleState, atk_side: u8, def_side: u8) -> f32 {
    let mut phi = 0.0f32;
    let stall_rounds = (b.round.saturating_sub(8)).min(16) as f32;
    let mut n_def_regen = 0.0f32;
    let _ = atk_side;
    for i in 0..b.init_actor_count.min(b.n_actors) {
        let d = &b.actors[i];
        if d.side != def_side || !d.alive() || d.non_combatant() || d.is_summon() || d.is_lich() {
            continue;
        }
        if is_high_regen_unit(d) {
            n_def_regen += 1.0;
            let hp_max = d.hp_max.max(1) as f32;
            let dmg_frac = (1.0 - (d.hp.max(0) as f32 / hp_max)).clamp(0.0, 1.0);
            // Nonlinear focus bonus for pushing a regenerator into execute range (over shallow spread damage).
            phi += 14.0 * dmg_frac * dmg_frac;
            if stall_rounds > 0.0 && dmg_frac < 0.35 {
                // Surviving unpressured regenerator favors the defending side as rounds drag past 8.
                phi -= 0.45 * stall_rounds;
            }
        }
    }
    if n_def_regen > 0.0 {
        phi
    } else {
        0.0
    }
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
        if is_uncounted(a) {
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
        if is_uncounted(a) {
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
