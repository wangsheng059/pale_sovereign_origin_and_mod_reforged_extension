use super::config_and_gates::*;
use crate::combat::*;
use crate::hex::zoc_count_at;
use crate::state::*;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;

// =========================================================================
// Pure-Rust Full-Battle Evaluation Engine (`run_full_battle_rs`)
// =========================================================================

#[derive(Copy, Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EnemyRegimeMode {
    Ebc,
    EbcPure,
    Aggro,
    Default,
}

impl EnemyRegimeMode {
    pub fn from_str_opt(s: &str) -> Self {
        match s.trim().to_ascii_lowercase().as_str() {
            "ebc" => Self::Ebc,
            "ebc_pure" => Self::EbcPure,
            "aggro" => Self::Aggro,
            "default" => Self::Default,
            _ => Self::Ebc,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(default)]
pub struct BattleEvalConfig {
    pub arm: String, // "plana" or "planb"
    pub rust_budget_ms: i64,
    pub max_sims: u32,
    pub n_beliefs: usize,
    pub max_cands: u8,
    pub use_u_pve: bool,
    pub pure_plan_b_mode: bool,
    pub tie_eps: f64,
    pub atomic_accept_margin: f64,
    pub pale_accept_margin: f64,
    pub mentor_k_mult: f64,
    pub leaf_mode: u8,
    pub leaf_blend_w: f32,
    pub leaf_horizon: u16,
    pub puct_max_depth: u8,
    pub non_pale_macro_mode: String,
    pub dynamic_critical_budget: bool,
    pub critical_rust_budget_ms: u16,
    pub max_rounds: u16,
    pub search_max_round: u16,
    pub enemy_regime: String, // "ebc" | "ebc_pure" | "aggro" | "default"
    pub search_enemy_aggro_mode: u8,
    pub enable_macro_regime: bool,
    pub enable_micro_search: bool,
    pub broad_atomic_triggers: bool,
    pub scale_dynamic_budget: bool,
    pub g82_living_tactics: bool,
    pub g83_tac_mask: u8,
    pub enable_fast_screen: bool,
    pub fast_screen_p0: f64,
    pub fast_screen_p2_max: f64,
    pub fast_screen_v_win: f64,
    pub gate_mode: String,
    pub eb_z: f64,
    pub eb_min_adv: f64,
    pub s2_brake_slot: bool,
    pub s2_halving: bool,
    pub s2_contact_coverage: bool,
    pub s2_sym_crn: bool,
    pub s2_var_ucb: bool,
    pub core_tiebreak: bool,
    pub phase_eb: bool,
    pub wide_budget: bool,
    pub expected_afterstate: Option<bool>,
    pub soft_guardrails: Option<bool>,
}

impl Default for BattleEvalConfig {
    fn default() -> Self {
        Self {
            arm: "planb".to_string(),
            rust_budget_ms: 500,
            max_sims: 0,
            n_beliefs: 16,
            max_cands: 32,
            use_u_pve: false,
            pure_plan_b_mode: false,
            tie_eps: DEFAULT_PURE_PLAN_B_TIE_EPS,
            atomic_accept_margin: DEFAULT_ATOMIC_ACCEPT_MARGIN,
            pale_accept_margin: DEFAULT_PALE_ACCEPT_MARGIN,
            mentor_k_mult: DEFAULT_MENTOR_K_MULT,
            leaf_mode: DEFAULT_LEAF_MODE,
            leaf_blend_w: DEFAULT_LEAF_BLEND_W,
            leaf_horizon: DEFAULT_LEAF_HORIZON,
            puct_max_depth: DEFAULT_LIVE_PUCT_MAX_DEPTH,
            non_pale_macro_mode: "strict_lcb".to_string(),
            dynamic_critical_budget: false,
            critical_rust_budget_ms: 1000,
            max_rounds: 32,
            search_max_round: 99,
            enemy_regime: "ebc".to_string(),
            search_enemy_aggro_mode: DEFAULT_ENEMY_AGGRO_MODE,
            enable_macro_regime: true,
            enable_micro_search: true,
            broad_atomic_triggers: true,
            scale_dynamic_budget: true,
            g82_living_tactics: true,
            g83_tac_mask: 0,
            enable_fast_screen: DEFAULT_ENABLE_FAST_SCREEN,
            fast_screen_p0: DEFAULT_FAST_SCREEN_P0,
            fast_screen_p2_max: DEFAULT_FAST_SCREEN_P2_MAX,
            fast_screen_v_win: DEFAULT_FAST_SCREEN_V_WIN,
            gate_mode: DEFAULT_GATE_MODE.to_string(),
            eb_z: DEFAULT_EB_Z,
            eb_min_adv: DEFAULT_EB_MIN_ADV,
            s2_brake_slot: DEFAULT_S2_BRAKE_SLOT,
            s2_halving: DEFAULT_S2_HALVING,
            s2_contact_coverage: DEFAULT_S2_CONTACT_COVERAGE,
            s2_sym_crn: DEFAULT_S2_SYM_CRN,
            s2_var_ucb: DEFAULT_S2_VAR_UCB,
            core_tiebreak: DEFAULT_CORE_TIEBREAK,
            phase_eb: DEFAULT_PHASE_EB,
            wide_budget: DEFAULT_WIDE_BUDGET,
            expected_afterstate: None,
            soft_guardrails: None,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BattleEvalResult {
    pub won: f64,
    pub legacy_won: f64,
    pub nat_win: i32,
    pub nat_loss: i32,
    pub draw: i32,
    pub timed_out: i32,
    pub rounds: u16,
    pub win_rounds: Option<u16>,
    pub p_init_start: usize,
    pub e_init_start: usize,
    pub p_alive: usize,
    pub p_dead: usize,
    pub core_dead: f64,
    pub e_core_dead: f64,
    pub chief_alive: i32,
    pub p_hp_frac: f64,
    pub e_hp_frac: f64,
    pub p_vital_frac: f64,
    pub e_vital_frac: f64,
    pub e_alive: usize,
    pub e_killed: usize,
    pub nodes: usize,
    pub fast_screen_skips: usize,
    pub macro_switches: usize,
    pub overrides: usize,
    pub consensus_top1_count: usize,
    pub critical_ext: usize,
    pub atomic_fallbacks: usize,
    pub second_action_searches: usize,
    pub max_depth: u8,
    pub wall_sec: f64,
    pub latencies_ms: Vec<f64>,
    pub sims_per_node: Vec<u32>,
}

/// 1:1 Rust port of `plan_b_policy.py::_is_atomic_puct_trigger`, including 2nd-action re-search & Bannerman Rally protection.
pub fn is_atomic_puct_trigger_rs(
    b: &FlatBattleState,
    uid: usize,
    cfg: &BattleEvalConfig,
    seg_state: &HashMap<(u16, usize, u8, u8), (u8, i16, i16, u8, u64, u32)>,
) -> (bool, bool) {
    if !cfg.enable_micro_search || b.round > cfg.search_max_round || uid >= b.n_actors {
        return (false, false);
    }
    let a = &b.actors[uid];
    let has_0ap_ps = a.passing_step_ready != 0
        && (a.skills & SK_PASSING_STEP) != 0
        && !a.is_rooted()
        && !a.has_shield();
    let has_0ap_seal = (a.tac_abil_mask & TAC_BGP_SEAL_ANY) != 0 && b.round <= 1;
    if !a.alive()
        || a.is_summon()
        || a.non_combatant()
        || (a.ap < 2 && !a.can_second_wind_wait() && !has_0ap_ps && !has_0ap_seal)
    {
        return (false, false);
    }

    let seg_key = (b.round, uid, a.wait_spent, a.berserk_spent);
    if let Some(&(cnt, prev_ap, prev_tile, prev_qhs, prev_eff, prev_fl)) = seg_state.get(&seg_key) {
        let ap_spent = prev_ap - a.ap;
        let state_changed = a.effects != prev_eff || (a.flags & FL_IS_LOADED) != (prev_fl & FL_IS_LOADED);
        let progressed = a.ap < prev_ap || a.tile != prev_tile || a.quick_hands_spent > prev_qhs || state_changed;
        let has_0ap_qh = (a.perks & (PERK_QUICK_HANDS | PERK_HYBRIDIZATION)) != 0
            && a.quick_hands_spent == 0
            && !a.has_shield();
        let min_ap_2nd = if has_0ap_ps || has_0ap_qh || has_0ap_seal {
            0
        } else if ((a.skills & SK_TAKE_AIM) != 0
            && (a.effects & EFF_TAKE_AIM) == 0
            && (a.flags & FL_IS_LOADED) != 0)
            || a.can_second_wind_wait()
        {
            2
        } else {
            3
        };
        if is_pale_mentor_rs(a)
            || cnt >= 2
            || a.ap < min_ap_2nd
            || !(0..=7).contains(&ap_spent)
            || !progressed
        {
            return (false, false);
        }
        let hp_pct = (a.hp as f64) / (a.hp_max.max(1) as f64);
        let key_2nd = a.tile != prev_tile
            || a.quick_hands_spent > prev_qhs
            || state_changed
            || has_0ap_ps
            || has_0ap_seal
            || hp_pct < 0.58
            || zoc_count_at(b, a.tile, a.side) >= 1
            || a.ap >= 3;
        if !key_2nd {
            return (false, false);
        }
    }

    // Strictly public visible non-fleeing enemies via zero-copy `PublicBoardView` (zero `clone_public_belief`!)
    let view = PublicBoardView::from_state_no_focus(b);
    let mut vis_enemies: Vec<usize> = Vec::with_capacity(24);
    for ei in 0..b.n_actors {
        if !view.is_alive_public(ei) {
            continue;
        }
        let e = &b.actors[ei];
        if !e.non_combatant() && e.side != a.side && e.morale != MORALE_FLEEING {
            vis_enemies.push(ei);
        }
    }
    if vis_enemies.is_empty() {
        return (false, false);
    }
    let my_zoc = view.zoc_count_at(a.tile, a.side);
    if vis_enemies.len() == 1 && b.round <= 4 {
        let e0 = &b.actors[vis_enemies[0]];
        let mut min_ally_d = 99i32;
        for ai in 0..b.n_actors {
            if !view.is_actor_visible(ai) {
                continue;
            }
            let al = &b.actors[ai];
            if al.side == a.side {
                min_ally_d = min_ally_d.min(b.map.tile_dist(al.tile, e0.tile));
            }
        }
        let sole_threat = e0.is_ranged()
            || (e0.flags & (FL_HVT_ELITE | FL_HVT_CASTER)) != 0
            || (e0.effects & EFF_CHAMPION) != 0
            || (e0.flags2 & (FL2_IS_ORC_BERSERKER | FL2_HAS_CHARGE)) != 0;
        if my_zoc == 0 && min_ally_d > 7 && !sole_threat {
            return (false, false);
        }
    }

    let hp_pct = (a.hp as f64) / (a.hp_max.max(1) as f64);

    // Pale Mentor spell forks (preserve R1-R2 unengaged free summon / unleash ONLY while charges remain)
    if is_pale_mentor_rs(a) {
        let has_free_open_sum = ((a.skills & SK_UNLEASH_LICH) != 0 && b.lich_deployed == 0)
            || ((a.skills & SK_SUMMON_ZOMBIE) != 0 && b.actor_zombie_free(uid) > 0)
            || ((a.skills & SK_SUMMON_SKEL) != 0 && b.actor_skel_free(uid) > 0);
        if b.round <= 2 && my_zoc == 0 && has_free_open_sum {
            return (false, false);
        }
        return (a.ap >= 4, true);
    }
    // Pale Ghost active skill forks
    if a.is_pale_ghost() && a.ap >= 4 {
        return (true, false);
    }
    if a.can_second_wind_wait() {
        return (true, false);
    }
    if a.is_rooted() && a.ap >= 4 {
        return (true, true);
    }
    if has_0ap_ps {
        return (true, my_zoc >= 2);
    }
    if has_0ap_seal {
        return (true, false);
    }
    if (a.tac_abil_mask & (TAC_SB_HEAL | TAC_SB_MIRACLE | TAC_MARROW_PASTE | TAC_ANCESTRAL_SUMMONS | TAC_CRUS_CLEANSE)) != 0
        && a.ap >= 3
    {
        return (true, false);
    }
    if (a.effects & EFF_DENTED_ARMOR) != 0 && (a.tac_abil_mask & TAC_ADJUST_ARMOR) != 0 && my_zoc == 0 && a.ap >= 7 {
        return (true, false);
    }
    if a.berserk_spent != 0 && a.ap >= 3 {
        return (true, true);
    }
    if my_zoc >= 2 || (my_zoc >= 1 && hp_pct < 0.60) {
        return (true, true);
    }
    if can_use_recover(a)
        && ((my_zoc == 0 && a.fat >= ((a.fat_max as f32) * 0.50) as i16)
            || (my_zoc >= 1 && a.fat >= ((a.fat_max as f32) * 0.65) as i16))
    {
        return (true, false);
    }

    let sk = a.skills;
    // Bannerman Rally Protection: NEVER let a non-Rally atomic override preempt a Bannerman
    // when any nearby (<= 4 hexes) living ally is Breaking or Fleeing!
    if (sk & SK_RALLY) != 0 && a.ap >= 5 && (!a.uses_fatigue() || a.fat + 25 <= a.fat_max) {
        for ai in 0..b.n_actors {
            if !view.is_alive_public(ai) {
                continue;
            }
            let al = &b.actors[ai];
            if al.side == a.side
                && !al.is_undead()
                && al.morale <= MORALE_BREAKING
                && al.tile >= 0
                && a.tile >= 0
                && b.map.tile_dist(a.tile, al.tile) <= 4
            {
                return (false, false);
            }
        }
    }

    if (sk & (SK_ROTATION | SK_COVER_ALLY)) != 0 || (my_zoc >= 1 && (sk & SK_FOOTWORK) != 0) {
        if my_zoc >= 1 {
            return (true, true);
        }
        if a.tile >= 0 {
            for &nb in &b.map.neighbors[a.tile as usize] {
                if nb >= 0 {
                    let oid = view.occ_actor_at(nb as usize);
                    if oid >= 0 {
                        let oiu = oid as usize;
                        let al = &b.actors[oiu];
                        let al_hp = (al.hp as f64) / (al.hp_max.max(1) as f64);
                        if view.is_alive_public(oiu)
                            && al.side == a.side
                            && view.zoc_count_at(al.tile, al.side) >= 1
                            && (al_hp < 0.58 || is_pale_mentor_rs(al) || al.is_ranged())
                        {
                            return (true, true);
                        }
                    }
                }
            }
        }
    }

    if (sk & SK_ARROW_KNEE) != 0 && my_zoc == 0 && a.ap >= 4 {
        return (true, false);
    }
    let has_melee_cc = (sk & (SK_STUN | SK_KNOCK_BACK)) != 0;
    let has_net_cc = (sk & SK_THROW_NET) != 0 || (a.flags & FL_BAG_NET) != 0;
    let has_whip_cc = (sk & (SK_DISARM | SK_HOOK)) != 0 || (a.flags & FL_BAG_WHIP) != 0;
    if has_melee_cc && my_zoc >= 1 && a.ap >= 4 {
        return (true, false);
    }
    let mut min_ed = 999i32;
    for &ei in &vis_enemies {
        let d = b.map.tile_dist(a.tile, b.actors[ei].tile);
        if d < min_ed {
            min_ed = d;
        }
    }
    // Gen 90 Step 0.1(D): Wake Plan B for non-weapon body attacks (`pale_heavy_stomp` / `pale_rending_pounce`)
    // even when disarmed and at 1-step chase range (`my_zoc == 0 && min_ed == 2`, or pounce within 3 hexes).
    if a.has_skill_slot(SSID_PALE_HEAVY_STOMP) && !a.is_live_slot_root_unusable(SSID_PALE_HEAVY_STOMP) {
        let (st_ap, st_fat) = a.slot_ap_fat(SSID_PALE_HEAVY_STOMP, 6, 25);
        if (my_zoc >= 1 && a.ap >= st_ap && a.can_afford_skill_fat(st_fat))
            || (my_zoc == 0 && !a.is_rooted() && min_ed == 2 && a.ap >= st_ap + 2 && a.can_afford_skill_fat(st_fat + 4))
        {
            return (true, false);
        }
    }
    if a.has_skill_slot(SSID_PALE_RENDING_POUNCE)
        && !a.is_live_slot_root_unusable(SSID_PALE_RENDING_POUNCE)
        && !a.is_rooted()
        && b.round != a.pounce_used_round
    {
        let (pn_ap, pn_fat) = a.slot_ap_fat(SSID_PALE_RENDING_POUNCE, 5, 20);
        if (my_zoc >= 1 || min_ed <= 3) && a.ap >= pn_ap && a.can_afford_skill_fat(pn_fat) {
            return (true, false);
        }
    }
    if (has_net_cc || has_whip_cc) && (my_zoc >= 1 || b.round >= 2) {
        let max_cc_d = if has_whip_cc { 3 } else { 2 };
        for &ei in &vis_enemies {
            if b.map.tile_dist(a.tile, b.actors[ei].tile) <= max_cc_d {
                return (true, false);
            }
        }
    }
    if (sk & SK_POCKET_SAND) != 0 && my_zoc >= 1 && a.ap >= 3 {
        return (true, true);
    }
    if (sk & SK_SHIELD_BASH) != 0
        && my_zoc >= 1
        && a.ap >= 4
        && (a.is_undead() || (a.fat_max - a.fat) >= 45)
    {
        for &ei in &vis_enemies {
            let e = &b.actors[ei];
            if b.map.tile_dist(a.tile, e.tile) == 1
                && !e.is_stunned()
                && !e.is_rooted()
                && (e.is_2h() || (e.effects & EFF_CHAMPION) != 0)
            {
                return (true, false);
            }
        }
    }
    if (sk & SK_SPLIT_SHIELD) != 0 && my_zoc >= 1 && a.ap >= 4 {
        for &ei in &vis_enemies {
            let e = &b.actors[ei];
            if b.map.tile_dist(a.tile, e.tile) == 1
                && e.has_shield()
                && ((e.effects & (EFF_SHIELDWALL | EFF_CHAMPION)) != 0)
            {
                return (true, false);
            }
        }
    }

    if cfg.broad_atomic_triggers {
        // 1. Stance vs Attack fork (including facing an adjacent active Riposte threat)
        if my_zoc >= 1 && a.ap >= 3 {
            for &ei in &vis_enemies {
                let e = &b.actors[ei];
                if b.map.tile_dist(a.tile, e.tile) == 1
                    && (e.effects & EFF_RIPOSTE) != 0
                    && e.has_zoc()
                {
                    return (true, false);
                }
            }
        }
        if my_zoc >= 1 && a.ap >= 4 {
            if (a.has_shield() && (sk & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0)
                || ((sk & SK_INDOMITABLE) != 0 && (a.effects & EFF_INDOMITABLE) == 0 && a.ap >= 5)
                || ((sk & SK_ADRENALINE) != 0 && (a.effects & EFF_ADRENALINE) == 0)
            {
                return (true, false);
            }
        }
        // 2. Multi-Target Focus-Fire fork (>= 2 active foes inside weapon attack range)
        let is_rng = a.is_ranged();
        let pri_ap = if a.pri_ap > 0 {
            a.pri_ap as i16
        } else if a.is_2h() {
            6
        } else {
            4
        };
        let pri_max_r = if a.pri_max_r > 0 {
            a.pri_max_r as i32
        } else if is_rng {
            6
        } else {
            1
        };
        let pri_min_r = if is_rng { 2 } else { 1 };
        if a.ap >= pri_ap && (!is_rng || my_zoc == 0) {
            let mut n_in_range = 0;
            for &ei in &vis_enemies {
                let e = &b.actors[ei];
                let d = b.map.tile_dist(a.tile, e.tile);
                let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]) as i32;
                let max_r_eff = pri_max_r + if is_rng { dl.max(0) } else { 0 };
                if d >= pri_min_r && d <= max_r_eff && (is_rng || dl.abs() <= 1) {
                    n_in_range += 1;
                    if n_in_range >= 2 {
                        return (true, false);
                    }
                }
            }
        }
        // 3. Decapitate / Aimed Shot / Take Aim forks
        if (sk & SK_DECAPITATE) != 0 && my_zoc >= 1 && a.ap >= pri_ap {
            for &ei in &vis_enemies {
                let e = &b.actors[ei];
                if b.map.tile_dist(a.tile, e.tile) == 1
                    && (e.hp as f64) / (e.hp_max.max(1) as f64) <= 0.65
                {
                    return (true, false);
                }
            }
        }
        if is_rng && my_zoc == 0 {
            if (sk & SK_AIMED_SHOT) != 0 && a.ap >= 7 {
                return (true, false);
            }
            if (sk & SK_TAKE_AIM) != 0 && (a.effects & EFF_TAKE_AIM) == 0 && a.ap >= 5 {
                return (true, false);
            }
            if (a.effects & EFF_TAKE_AIM) != 0 && a.ap >= 3 {
                return (true, false);
            }
            if (sk & SK_RELOAD) != 0
                && (a.flags & FL_IS_LOADED) == 0
                && !crate::policy::is_ranged_ammo_depleted(a)
                && a.ap >= 4
            {
                return (true, false);
            }
        }
        if (sk & SK_HOLD_STEADY) != 0 && b.hold_steady_used[(a.side as usize).min(1)] == 0 && a.ap >= 7 {
            return (true, false);
        }
        let has_disarm_exempt_sec = a.has_skill_slot(SSID_PALE_RENDING_POUNCE)
            || a.has_skill_slot(SSID_ZOMBIE_ORC_BITE);
        if (a.disarm_turns == 0 || has_disarm_exempt_sec)
            && a.secondary_attack_slot().is_some()
            && (my_zoc >= 1 || min_ed <= 2 || (is_rng && my_zoc == 0))
            && a.ap >= 3
        {
            return (true, false);
        }
        // Reforged Class / Officer / BGP / Bomb / Ally Rescue tactical forks
        if (a.tac_abil_mask & TAC_FALCON) != 0 && b.round <= 2 && my_zoc == 0 && a.ap >= 3 {
            return (true, false);
        }
        if ((a.tac_abil_mask
            & (TAC_RF_COMMAND
                | TAC_RF_ENCOURAGE
                | TAC_BGP_DISCERNING
                | TAC_RF_BLITZKRIEG
                | TAC_RF_ONSLAUGHT
                | TAC_BGP_HUNTING_HOUR
                | TAC_HOOK_SHIELD
                | TAC_SM_TACKLE
                | TAC_VOICE_DAVKUL
                | TAC_MUSHROOMS))
            != 0
            || (a.flags2 & (FL2_HAS_LINE_BREAKER | FL2_HAS_UNLEASH_PET)) != 0
            || a.has_skill_slot(SSID_LINE_BREAKER)
            || a.has_skill_slot(SSID_UNLEASH_PET))
            && a.ap >= 3
        {
            return (true, false);
        }
        if (a.bomb_mask & BOMB_ANY_MASK) != 0 && a.ap >= 5 {
            return (true, false);
        }
        if (a.tac_abil_mask
            & (TAC_BREAK_ALLY_FREE | TAC_WAKE_ALLY | TAC_BANDAGE_ALLY | TAC_ADJUST_ARMOR_ALLY))
            != 0
            && a.ap >= 4
            && a.tile >= 0
        {
            for &nb in &b.map.neighbors[a.tile as usize] {
                if nb >= 0 {
                    let oid = view.occ_actor_at(nb as usize);
                    if oid >= 0 {
                        let oiu = oid as usize;
                        let al = &b.actors[oiu];
                        if view.is_alive_public(oiu)
                            && al.side == a.side
                            && (al.is_sleeping() || al.is_rooted() || al.bleed_stacks >= 2)
                        {
                            return (true, true);
                        }
                    }
                }
            }
        }
        // 4. Expanded tactical forks
        if a.ap >= 3 && min_ed <= 4 {
            if my_zoc >= 1
                && (sk & (SK_AOE_SWEEP | SK_AOE_SPLIT | SK_AOE_THRESH_REAP | SK_PUNCTURE | SK_RIPOSTE)) != 0
            {
                return (true, false);
            }
            if min_ed <= 2 && ((sk & SK_RIPOSTE) != 0 || (a.flags2 & FL2_AOE_IS_REAP) != 0) {
                return (true, false);
            }
            if min_ed <= 3 && (sk & SK_JUGGERNAUT_CHARGE) != 0 && a.ap >= 5 {
                return (true, false);
            }
            if my_zoc == 0 && (sk & SK_FIRE_HANDGONNE) != 0 {
                return (true, false);
            }
            let has_bag_item = (a.flags
                & (FL_BAG_NET | FL_BAG_WHIP | FL_BAG_POLEARM | FL_BAG_JAVELIN | FL_BAG_1H_MELEE))
                != 0
                || (a.flags2 & (FL2_BAG_DAGGER | FL2_BAG_THROW_AXE | FL2_BAG_HANDGONNE | FL2_HAS_OFFHAND_NET)) != 0
                || a.has_shield();
            if (my_zoc >= 1 || (b.round >= 3 && min_ed <= 3))
                && (a.perks & (PERK_QUICK_HANDS | PERK_HYBRIDIZATION)) != 0
                && a.quick_hands_spent == 0
                && has_bag_item
            {
                return (true, false);
            }
        }
        // 5. Opening / Clash-Zone & Endgame kite/cleanup (strictly Non-Pale)
        if my_zoc == 0 && a.ap >= 4 && !is_pale_company_view(&view, a.side) {
            let any_wounded_e = vis_enemies.iter().any(|&ei| {
                let e = &b.actors[ei];
                (e.hp as f64) / (e.hp_max.max(1) as f64) <= 0.55
            });
            if (b.round <= 4 && a.ap >= 6 && (2..=6).contains(&min_ed))
                || (b.round >= 5
                    && (2..=5).contains(&min_ed)
                    && (a.ap >= 6 || hp_pct < 0.62 || any_wounded_e))
            {
                return (true, false);
            }
        }
    }

    let min_pure_ap = if a.is_ranged()
        || (a.flags2 & (FL2_HAS_DAGGER_WEP | FL2_HAS_FIREARM)) != 0
        || (sk & SK_FOOTWORK) != 0
    {
        3
    } else {
        4
    };
    if cfg.pure_plan_b_mode && a.ap >= min_pure_ap {
        if my_zoc >= 1 || min_ed <= 5 || (a.is_ranged() && min_ed <= 8) || (sk & SK_SPEARWALL) != 0 {
            return (true, my_zoc >= 2 || hp_pct < 0.60);
        }
    }
    (false, false)
}

/// Deterministic FNV-1a mix for per-decision Plan B CRN seed (zero external dependency).
#[inline]
pub(super) fn decision_seed_mix(base_seed: u64, round: u16, uid: usize, ap: i16, rem_q: usize, salt: u64) -> u64 {
    let mut h: u64 = 0xcbf2_9ce4_8422_2325 ^ salt;
    for x in [base_seed, round as u64, uid as u64, ap as u64, rem_q as u64] {
        h ^= x;
        h = h.wrapping_mul(0x0000_0100_0000_01b3);
    }
    (h & 0x7FFF_FFFF) as u64
}
