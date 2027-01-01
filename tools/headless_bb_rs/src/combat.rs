//! Combat resolution and scoring. Public paths are shared by search and simulation.

mod accuracy;
mod attack;
mod beasts;
mod bursts;
mod charge;
pub(crate) mod mammoth;
pub(crate) mod frontier;
mod damage;
mod death;
mod doubles;
mod dread;
mod effects;
pub mod elements;
pub mod flight;
pub(crate) mod uc_cloud;
mod ghost;
mod morale;
mod mount;
mod movement;
mod outcome;
mod profile;
mod shockwave;
mod soul;
mod talents;
mod turns;
mod veterans;

pub use accuracy::{calc_hitchance, wear_them_down_reroll_chance};
pub use attack::{execute_attack, execute_attack_report_hit, throw_spear_shield_damage};
pub(crate) use doubles::{fists_daze, fists_fat_cost, kicks_again};
pub(crate) use beasts::{
    blink, free_captive, free_neighbors, is_kraken_enraged, pick_tile, prey_value, spawn_enemy, spawn_golem,
};
#[cfg(test)]
pub(crate) use attack::rebuke_chance;
pub(crate) use bursts::{blow_up, burst_corpse, corpse_lands, strike_by_storm};
pub(crate) use dread::{can_be_scared, horrify, horror_spot, miasma_spot, pay, raise_miasma, scream, scream_target};
pub use charge::{
    best_charge, can_charge, charge_price, charge_range, can_web, charge_value, execute_charge, execute_devour, execute_strike, execute_web,
    execute_wheel, mount_strike, wheel_tiles, ChargeMode, ChargePlan,
};
pub(crate) use charge::{
    can_charge_from, charge_price_at, charge_strike, corpse_to_devour, each_charge, lane_open, smashed_shield, spectral_damage, Launch,
};
pub use mount::held_in_saddle;
pub(crate) use mount::{anti_cavalry, hostiles_around, hostiles_around_layer, is_startled_at};
pub use veterans::{ai_hitchance, blocked_share, take_ground};
pub use damage::{scored_damage, calc_hit_damage_received, expected_damage_against, forecast_damage, expected_hit_against, leverage_applies};
pub use death::{
    apply_corpse_blast_stage, apply_corpse_blast_stage_ex, apply_gods_gaze_on_kill, check_morale,
    flush_pending_death_bursts, on_actor_killed, on_actor_killed_ext, try_command_link_share_death,
};
pub use effects::{
    apply_direct_hp_damage, apply_fire_tile_damage, apply_fly_swarm_action_fatigue,
    check_command_link_pain_trigger, clear_cover_ally_link, clear_sanguine_curse_link,
    consume_offhand_training_if_active, damage_shield, is_grave_chill_valid, on_actor_used_active_skill,
    on_non_free_skill_executed, tick_rf_bleeding_once, tick_spider_poison_once,
    trigger_nine_lives_if_eligible, try_apply_grave_chill, try_apply_shellshocked,
    try_pale_death_prevention, validate_cover_ally_links,
};
pub(crate) use flight::air_net_chance;
pub use flight::{
    apply_aerial_mount_death_fall, apply_kingfisher_melee_net, apply_shared_crash_fall,
    base_hover_weight, bone_dragon_cone_tiles, can_bone_dragon_breath, can_fly_through,
    can_hover_at, can_land, can_net_target, can_take_off, can_wing_buffet_takeoff,
    check_wing_injury, clear_eagle_mark_owned_by, execute_bone_dragon_breath, execute_land,
    execute_pass_under, execute_take_off, execute_wing_buffet_takeoff, find_pass_under_plans,
    find_pass_under_plans_view, full_crash_fall_base, hover_cost, net_hitchance_vs_airborne,
    on_kraken_ensnare_flyer, on_sleep_applied_to_flyer, on_turn_end_flight, on_turn_start_flight,
    refresh_wing_injury_after_heal, resolve_net_or_web_hit, set_airborne, terrain_type,
    validate_kingfisher_links,
};
pub use morale::{
    banner_resolve_aura_bonus, check_mental, check_morale_dir, check_morale_drop_did_drop, low_morale,
    roll_mental_check, roll_morale_check,
};
pub use movement::{execute_fling_back, find_fling_dest, line_broken, move_actor, move_actor_opts, settle_push, walk_along};
pub use outcome::{
    ally_survive_weight, compute_pve_loss_and_clear_fracs, endgame_unit_weight,
    enemy_threat_weight, eval_battle_utility, eval_endgame_score, eval_pve_utility_terminal,
    is_battle_over,
};
pub use profile::{
    AttackProfile, MountStrike, can_use_recover, consume_free_item_swap, deathblow_applies, execute_recover,
    find_lunge_dest, find_pounce_dest, find_ranged_cover_blocker, find_ranged_cover_blocker_from,
    find_ranged_cover_blocker_from_view, item_swap_ap, quick_hands_swap_ap,
};
pub use shockwave::apply_devastating_shockwave;
pub use turns::{on_actor_turn_end, on_actor_turn_start, run_away, start_new_round, wait_actor_turn};
