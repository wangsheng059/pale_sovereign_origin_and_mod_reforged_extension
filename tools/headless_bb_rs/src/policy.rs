//! Tactical policy API. Generation, execution and regime fallback share stable action identifiers.

use std::sync::atomic::{AtomicBool, Ordering as AtomicOrd};

/// Global toggle for Gen 87 empirical soft heuristics (ablatable in Stage 3.2; hard physics/geometry invariants always stay ON).
static SOFT_GUARDRAILS_ENABLED: AtomicBool = AtomicBool::new(true);

#[inline]
pub fn soft_guardrails_enabled() -> bool {
    SOFT_GUARDRAILS_ENABLED.load(AtomicOrd::Relaxed)
}

#[inline]
pub fn set_soft_guardrails_enabled(enabled: bool) -> bool {
    SOFT_GUARDRAILS_ENABLED.swap(enabled, AtomicOrd::SeqCst)
}

pub struct SoftGuardrailsGuard {
    prev: bool,
}

impl SoftGuardrailsGuard {
    #[inline]
    pub fn set(enabled: bool) -> Self {
        let prev = set_soft_guardrails_enabled(enabled);
        Self { prev }
    }
}

impl Drop for SoftGuardrailsGuard {
    #[inline]
    fn drop(&mut self) {
        set_soft_guardrails_enabled(self.prev);
    }
}

#[cfg(feature = "decision-trace")]
pub mod observation;
mod actions;
mod assault;
pub(crate) mod rider_actions;
pub(crate) mod innate;
mod incantations;
mod beast_skills;
mod candidates;
mod cavalry;
mod control;
pub mod crusader;
mod defense;
pub mod enemy;
mod equipment;
mod execution;
mod field_skills;
mod bow;
pub(crate) mod frontier_skills;
mod flight;
mod focus;
mod geometry;
mod ghost;
mod monsters;
mod mentor;
mod necromancy;
pub(crate) mod nets;
mod taming;
mod orders;
mod playout;
mod regime;
mod special;
pub mod spearwall;
mod support;
mod tactics;
mod threat;

pub use actions::*;
pub use cavalry::step_rider;
pub use candidates::{has_turn_choice, generate_candidates_rs, generate_candidates_unpruned_rs, generate_enemy_min_cands_rs};
pub use control::{
    best_pre_rally_step_tile, eval_shield_uphill_dislodge_and_seize_rs, execute_break_free_rs,
    execute_hold_steady_rs, execute_hook_shield_rs, execute_line_breaker_rs, execute_sm_stance_rs,
    execute_sm_tackle_rs, find_knockback_dest, has_adjacent_hostile_within_lvl1,
    has_linked_shieldwall, has_usable_ammo, has_valid_knockback_dest, is_ranged_ammo_depleted,
};
pub(crate) use control::{can_be_moved, line_breaker_price, shove_and_follow, step_into};
pub use crusader::execute_crusader_skill_rs;
pub use defense::{
    BannerAuraEval, RangedPinThreatMap, SpearwallPotentialRs, ZoCEntryTradeEv,
    adj_hostile_spearwall_count, can_one_shot_kill_from_tile_rs,
    can_seize_imminent_contested_crest_ev_rs, can_walk_and_match_rotation_swings,
    can_zero_risk_surround_wait_rs, estimate_post_swap_incoming_threat_rs,
    eval_banner_aura_tile_rs, eval_precontact_contested_crest_tile_ev_rs,
    eval_zoc_entry_trade_ev_rs, evaluate_riposte_window_rs,
    evaluate_spearwall_potential_rs, is_futile_or_sacrificial_rotation_rs, is_healthy_1v1_nonburst_shieldwall_spam,
    is_heavy_2h_or_burst_threat_foe, is_low_value_shieldwall_rs, is_spearwall_rusher_rs,
    is_unshielded_encirclement_pocket_rs, reach2_tile_turn_exposure, riposte_counter_risk_rs,
    shield_bash_fat, shieldwall_costs, shieldwall_precontact_threat,
    shieldwall_starves_valuable_attack_rs,
};
pub use enemy::{
    barrow_to_open, best_flight, can_raise_in_peace, corpse_to_raise, fly_towards, moves, open_barrow, step_by_script,
    vampires_wait, zombie_to_possess,
};
pub(crate) use enemy::{
    aim, aimed_shot, blow_against, can_charge_to, cavalry_weight, has_blow_at_hand, is_scripted, land_charge, rules_rites, rules_stances, strike_by_worth,
    take_root, wall_is_idle, wall_is_pointless, warcry_heard, whipped,
};
pub(crate) use equipment::reload_weapon;
pub use equipment::{execute_juggernaut_charge, execute_qh_swap, juggernaut_charge_info};
pub use execution::execute_candidate_rs;
pub(crate) use execution::{rotation_pair_ok, take_passing_step};
pub use flight::step_flyer;
pub use beast_skills::{can_spin_web, execute_spider_web, is_charmable, nightmare_damage};
pub use focus::{
    compute_public_focus_targets_for_side, is_side_focus_target, refresh_public_focus_blackboard,
};
pub use geometry::{
    aoe_reap_or_thresh_tiles, aoe_split_tiles, aoe_swing_tiles, eval_aoe_tiles,
    eval_aoe_tiles_layer, handgonne_cone_tiles,
};
pub use ghost::{execute_ghost_skill, spread_ghost_grief};
pub use monsters::{
    execute_mon_charm_rs, execute_mon_feast_rs, execute_mon_grow_shield_rs, execute_mon_hex_rs,
    execute_mon_serpent_hook_rs, execute_mon_swallow_rs, execute_mon_tail_slam_rs,
    execute_mon_tail_slam_sub_rs,
};
pub(crate) use necromancy::rise_from_corpse;
pub use necromancy::{
    execute_corpse_explosion_skill, execute_curse_of_ages_rs, execute_curse_of_ages_tile_rs, execute_flesh_reforge,
    execute_necro_infusion_rs, execute_pale_summon_rs, execute_possess_skill, execute_raise_undead_skill, raise_infected,
    execute_weaken, find_adj_or_self_corpse, trigger_grandmaster_pulse,
};
pub use orders::{
    execute_company_order_rs, execute_officer_cmd_rs, execute_tactical_buff_rs,
    execute_tactical_buff_targeted_rs,
};
pub(crate) use playout::{playout_with_model, playout_slice};
pub use playout::{playout_battle, playout_battle_with_deadline};
pub use regime::{probe_regime_base_action, step_actor_regime, step_ordinary};
pub(crate) use regime::root_alias;
pub(crate) use candidates::search_root_candidates;
pub use special::{
    execute_bgp_feint_rs, execute_devastating_sweep_rs, execute_dynamic_duo_select_rs,
    execute_dynamic_duo_shuffle_rs, execute_pale_soul_bind_rs, execute_pale_soul_chain_rs,
    execute_pale_soul_strike_rs, execute_rf_net_pull_rs, execute_rf_sanguine_curse_rs,
    execute_rf_wail_rs, execute_schrat_small_root_rs, execute_uc_blood_flight_rs,
    execute_vampire_bite_rs,
};
pub use spearwall::*;
pub use support::{
    execute_ally_rescue_rs, execute_cover_ally_rs, execute_throw_bomb_bag_rs,
    execute_throw_bomb_rs, execute_throw_bomb_slot_rs, execute_unleash_pet_rs,
    execute_unleash_pet_slot_rs, spawn_pet_from_profile,
};
pub use tactics::puncture_profile;
pub use threat::{
    enemy_aoe_reach2_exposure_penalty, enemy_threat_score, is_armor_breaker_melee,
    is_unreachable_fleeing_foe, melee_1tile_needs_footwork_escape, melee_formation_anchor_tile,
    ranged_snipe_adjust, throw_spear_shield_worth,
};
