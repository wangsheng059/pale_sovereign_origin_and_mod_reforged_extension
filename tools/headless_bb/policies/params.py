"""Default Crown Jewels and Ataraxos Counterfactual EV Parameters."""

from __future__ import annotations

from typing import Dict


DEFAULT_CROWN_PARAMS: Dict[str, float] = {
    # Parity & Backbone switches (1.0 = enabled, 0.0 = disabled for ablation)
    "fix_through_the_ranks": 1.0,
    "fix_remove_dps_protect": 1.0,
    "fix_bag_hybrid_parity": 1.0,
    "fix_role_agent_props": 1.0,
    "zero_ff_aoe": 1.0,
    # Continuous Ataraxos soft multiplicative priors & EV thresholds
    "fleeing_mult": 0.08,
    "adj_breaking_mult": 0.40,
    "cascade_kill_bonus": 1.45,
    "squire_mult": 0.38,
    "cap_focus_weight": 0.35,
    "tank_shieldwall_deprio": 0.58,
    "sw_ev_threshold": 1.15,
    "sw_free_leftover_ap": 0.0,
    "ttr_blocked_mult": 0.90,
    "r1_even_wait": 1.0,
    "ranged_hold_fire_lane": 0.0,
    "polearm_step_hit_bonus": 1.22,
    "flank_dps_mult": 1.65,
    "dps_max_safe_zoc": 2.0,
    # Outnumbered frontline sync, Pet Unleash, Champion & Scourge EV parameters
    "pet_allow_rear_flank": 0.0,
    "outnum_tank_sync": 1.0,
    "xbow_take_aim": 0.0,
    "focus_cracked_armor": 1.0,
    "bow_bullseye_engaged": 0.0,
    "champ_reserve_graft_corpse": 0.0,
    "champ_endgame_melt": 0.0,
    "cshot_limit": 3.0,
    "cshot_min_cluster": 4.0,
    "curse_min_cluster": 4.0,
    "ce_high_hits": 4.0,
    "ce_min_undead": 4.0,
    # Gen 55/56 orthogonal EV switches
    "xbow_aim_precision": 1.0,
    "split_shield_ev": 0.0,
    "mentor_sniper_safe": 0.0,
    "undead_rot_rescue": 0.0,
    "undead_rot_safe": 0.0,
    "endgame_melt_v2": 0.0,
    "smart_lash_crush": 1.0,
    "ranged_high_ground": 0.0,
    "inzoc_armor_combo_wait": 0.0,
    "wounded_focus": 0.0,
    "pole_unshielded": 0.0,
    "cmd_banner_focus": 0.0,
    # Gen 57 Turn-Order + Enemy-Intent + Post-Wait-Slot switches
    "w1_guard_mid_last": 1.0,
    "w2_uphill_relent_bait": 1.0,
    "w3_outnum_polearm_sync": 1.0,
    "w4_safe_stance_expire": 1.0,
    "w5_decisive_r1_nowait": 0.0,
    # Gen 58 Role-Safe Rotation + Proactive Polearm Extraction & Frontline Threat-Hotspot Summon/Raise
    "fix_rotation_polearm_safe": 1.0,
    "summon_hotspot_screen": 1.0,
    "raise_hotspot_prio": 1.0,
    "form_hotspot_pull": 0.0,
    "mentor_pre_summon_step": 1.0,
    # Gen 59 7-AP Zombie Tactics, Mentor Stamina Reserve, Lich Breakthrough & Two-Sided Morale Regime
    "lich_rot_breakthrough": 0.0,
    "zombie_7ap_wait_infuse": 1.0,
    "mentor_fat_reserve": 0.0,
    "morale_regime_v2": 1.0,
    # Gen 60 Endgame Harvesting Speed Acceleration, Anti-Turtle Split Shield, Early Mentor Melt & Minion Smart Focus
    "eg_routing_exec": 1.0,
    "eg_anti_turtle_split": 0.0,
    "eg_mentor_early_melt": 0.0,
    "minion_smart_focus": 0.0,
    # Sim-to-Real 1:1 Parity: PaleFormation (CompanyContact / regroup / reinforce), PaleChampionRotation, max_r=1 screen(), & R1 Phase-2 advance
    "pale_formation_parity": 1.0,
    # Gen 61 Tactical Upgrades (Lich Unblock, Frontline 2H Infusion, Smart AoE vs Skill-1, Oath R2-R3 Tempo, 22-Ply Micro-Rollout)
    "g61_lich_unblock": 1.0,
    "g61_frontline_2h_infuse": 1.0,
    "g61_smart_aoe_skill1": 1.0,
    "g61_oath_r23_tempo": 1.0,
    "g61_micro_rollout_22ply": 1.0,
    "rollout_gamma": 0.52,
    "g61_ranged_2shot_safe": 0.0,
    "g61_endgame_harvest": 0.0,
    # Gen 62 Necro Corpse Split, Champion/Scourge Route Tactics, Hills/Anti-Necro & Universal Rollout
    "g62_corpse_val_split": 1.0,
    "g62_champ_corpse_discipline": 1.0,
    "g62_necro_hills_tactics": 1.0,
    "g62_hills_uphill_sw": 0.0,
    "g62_universal_rollout": 1.0,
    "g62_ranged_rollout": 1.0,
    # Gen 63 Distance-Gated Switches, Fog-of-War Crushing Guard & Pure-Melee HoldLine Discipline (#1-#6)
    "g63_distance_hold_discipline": 1.0,
    # Gen 63 Multi-Ally Coordination (#7-#12) & Step-4 Summon/Camp Breakthrough Switches
    "g63_ally_wait_coord": 0.0,
    "g63_s7_pet_hold": 1.0,
    "g63_s8a_lich_wait": 1.0,
    "g63_s8b_sum_wait": 0.0,
    "g63_s10_scourge_rot": 1.0,
    "g63_s11_rng_filter": 0.0,
    "g63_s9_12_lanes": 0.0,
    "g63_s4_summon_adapt": 1.0,
    "g63_s4_ancient_breaker": 1.0,
    "g63_s4_nomad_tactics": 1.0,
    "g63_s4_necro_geist": 1.0,
    # Gen 64 Three Targeted Tactical Breakthroughs (Ancient15 Seam Breach, Nomad20 Sand/Net/Devil Lock, Barbarian16 Anti-Adrenaline)
    "g64_ancient_pike_ce_breach": 1.0,
    "g64_ancient_unshield_mult": 1.20,
    "g64_nomad_sand_net_lock": 1.0,
    "g64_anti_adrenaline_sync": 1.0,
    # Gen 65 Promoted Switches (validated via single-factor ablation & dual-set Pareto gate)
    "g65_fow_particles": 0.0,
    "g65_fow_local_rollout": 0.0,
    "g65_opening_slot_match": 1.0,
    "g65_dual_target_rollout": 1.0,
    "g65_asym_risk_score": 0.0,
    "g65_elite_volley_focus": 1.0,
    "g65_asym_tau": 16.0,
    "g65_asym_move_pos": 3.5,
    "g65_asym_move_neg": 5.8,
    # Gen 70 Promoted Switches (P1v2 + P2v5 + P5v2 + P6v3; P3 & P4 remain 0.0)
    "g70_r1_shield_bait_screen": 1.0,
    "g70_ranged_move_then_shoot": 3.0,
    "g70_mentor_grandmaster_aura_push": 0.0,
    "g70_first_strike_vs_counter_ev": 0.0,
    "g70_reach2_safe_pre_surround": 1.0,
    "g70_flat_retreat_kite": 3.0,
    # Gen 72 Experimental Switches (all default 0.0 for clean single-factor ablation & historical anchor isolation)
    "g72_rollout_6ply": 0.0,
    "g72_undead_heavy_sw": 0.0,
    "g72_early_spear_sw": 0.0,
    "g72_adaptive_r2_kite": 0.0,
    "g72_recover_gate": 0.0,
    "g72_tiny_value_head": 0.0,
    "g72_value_head_clamp": 0.0,
    # Gen 74 Promoted Switch (`g73_smart_break_free = 3.0`: Train +0.917, Holdout +1.982, Blind74 +1.926)
    "g73_smart_break_free": 3.0,
    "g73_no_pingpong_and_pet_sw": 0.0,
    "g73_early_fragile_zoc2_guard": 0.0,
    "g73_highground_hold_and_endgame": 0.0,
    # Gen 75 Promoted Switch (`g75_zero_action_recover = 4.0`: Train +0.314, Holdout +0.302, Blind75 +0.154 PASS)
    "g75_wounded_no_suicide_dive": 0.0,
    "g75_endgame_anti_turtle": 0.0,
    "g75_no_blind_downhill_drop": 0.0,
    "g75_mentor_weaken_prio": 0.0,
    "g75_lich_heavy_surround_sw": 0.0,
    "g75_zero_action_recover": 4.0,
    "g75_mace_stun_ev": 0.0,
    "g75_ranged_ammo_fat_aim": 0.0,
    "g75_smart_ranged_kill_focus": 0.0,
    # Gen 76 Plan A experimental switches cleanly stop-lossed at 0.0 after Blind76 (-0.94); Plan A stays on Gen 75 anchor
    "g76_heavy_r12_counter_wait": 0.0,
    "g76_universal_recover": 0.0,
    "g76_berserk_postkill_survival": 0.0,
    "g76_elite_stun_control": 0.0,
    "g76_hvt_ranged_snipe": 0.0,
    "g76_necro_decapitate": 0.0,
    # Gen 77 Phase 1.2: 14 Human-Play Hard Tactical Rules (all default 0.0 for single-factor ablation Train->Holdout->TrackD)
    "g77_r01_lich_tiered_sw": 0.0,
    "g77_r02_weaken_ghost_mentor_rec": 0.0,
    "g77_r03_infuse_swing_thresh": 0.0,
    "g77_r04_2h_hammer_armor_match": 0.0,
    "g77_r05_slow_zombie_surround_wait": 0.0,
    "g77_r06_necro_corpse_camp_wait": 0.0,
    "g77_r07_mentor_r1_dblsum_necro_focus": 0.0,
    "g77_r08_pet_late_cleanup_hold": 0.0,
    "g77_r09_net_coverage_boost": 0.0,
    "g77_r10_anti_ranged_staggered_open": 0.0,
    "g77_r11_cover_ally_shield_ctrl": 0.0,
    "g77_r12_xbow_jav_swap_hq_raise": 0.0,
    "g77_r13_arrow_to_knee_kiting": 0.0,
    "g77_r14_duelist_archer_flank_dzoc": 0.0,
    # Gen 83 Stage 2 Non-Mentor Tactical Switches (default 0.0 for strict Gen 82 isolation & single-factor paired ablation)
    "g83_cracked_focus": 0.0,
    "g83_squad_cover": 0.0,
    "g83_endgame_chase": 0.0,
}

POLICY_SCHEMA_VERSION = "gen77.v1"
GEN82_POLICY_VERSION = "gen82.v1"
GEN83_POLICY_VERSION = "gen83.v1"

# Strict neutral defaults for frozen historical Hall-of-Fame / previous-gen anchors:
# future generation switches NEVER leak from `DEFAULT_CROWN_PARAMS` into frozen opponents!
NEUTRAL_CROWN_DEFAULTS: Dict[str, float] = {
    **DEFAULT_CROWN_PARAMS,
    "outnum_tank_sync": 0.0,
    "g61_lich_unblock": 0.0,
    "g61_frontline_2h_infuse": 0.0,
    "g61_smart_aoe_skill1": 0.0,
    "g61_oath_r23_tempo": 0.0,
    "g61_micro_rollout_22ply": 0.0,
    "g61_ranged_2shot_safe": 0.0,
    "g61_endgame_harvest": 0.0,
    "g62_corpse_val_split": 0.0,
    "g62_champ_corpse_discipline": 0.0,
    "g62_necro_hills_tactics": 0.0,
    "g62_hills_uphill_sw": 0.0,
    "g62_universal_rollout": 0.0,
    "g62_ranged_rollout": 0.0,
    "g63_distance_hold_discipline": 0.0,
    "g63_ally_wait_coord": 0.0,
    "g63_s7_pet_hold": 0.0,
    "g63_s8a_lich_wait": 0.0,
    "g63_s8b_sum_wait": 0.0,
    "g63_s10_scourge_rot": 0.0,
    "g63_s11_rng_filter": 0.0,
    "g63_s9_12_lanes": 0.0,
    "g63_s4_summon_adapt": 0.0,
    "g63_s4_ancient_breaker": 0.0,
    "g63_s4_nomad_tactics": 0.0,
    "g63_s4_necro_geist": 0.0,
    "g64_ancient_pike_ce_breach": 0.0,
    "g64_ancient_unshield_mult": 1.0,
    "g64_nomad_sand_net_lock": 0.0,
    "g64_anti_adrenaline_sync": 0.0,
    "g65_fow_particles": 0.0,
    "g65_fow_local_rollout": 0.0,
    "g65_opening_slot_match": 0.0,
    "g65_dual_target_rollout": 0.0,
    "g65_asym_risk_score": 0.0,
    "g65_elite_volley_focus": 0.0,
    "g70_r1_shield_bait_screen": 0.0,
    "g70_ranged_move_then_shoot": 0.0,
    "g70_mentor_grandmaster_aura_push": 0.0,
    "g70_first_strike_vs_counter_ev": 0.0,
    "g70_reach2_safe_pre_surround": 0.0,
    "g70_flat_retreat_kite": 0.0,
    "g72_rollout_6ply": 0.0,
    "g72_undead_heavy_sw": 0.0,
    "g72_early_spear_sw": 0.0,
    "g72_adaptive_r2_kite": 0.0,
    "g72_recover_gate": 0.0,
    "g72_tiny_value_head": 0.0,
    "g72_value_head_clamp": 0.0,
    "g73_smart_break_free": 0.0,
    "g73_no_pingpong_and_pet_sw": 0.0,
    "g73_early_fragile_zoc2_guard": 0.0,
    "g73_highground_hold_and_endgame": 0.0,
    "g75_wounded_no_suicide_dive": 0.0,
    "g75_endgame_anti_turtle": 0.0,
    "g75_no_blind_downhill_drop": 0.0,
    "g75_mentor_weaken_prio": 0.0,
    "g75_lich_heavy_surround_sw": 0.0,
    "g75_zero_action_recover": 0.0,
    "g75_mace_stun_ev": 0.0,
    "g75_ranged_ammo_fat_aim": 0.0,
    "g75_smart_ranged_kill_focus": 0.0,
    # Gen 76 Plan A Distilled Switches (all default 0.0 until Train->Holdout->TrackD promotion)
    "g76_heavy_r12_counter_wait": 0.0,
    "g76_universal_recover": 0.0,
    "g76_berserk_postkill_survival": 0.0,
    "g76_elite_stun_control": 0.0,
    "g76_hvt_ranged_snipe": 0.0,
    "g76_necro_decapitate": 0.0,
    # Gen 77 Phase 1.2 Human-Play Tactical Switches (all default 0.0 for strict historical isolation)
    "g77_r01_lich_tiered_sw": 0.0,
    "g77_r02_weaken_ghost_mentor_rec": 0.0,
    "g77_r03_infuse_swing_thresh": 0.0,
    "g77_r04_2h_hammer_armor_match": 0.0,
    "g77_r05_slow_zombie_surround_wait": 0.0,
    "g77_r06_necro_corpse_camp_wait": 0.0,
    "g77_r07_mentor_r1_dblsum_necro_focus": 0.0,
    "g77_r08_pet_late_cleanup_hold": 0.0,
    "g77_r09_net_coverage_boost": 0.0,
    "g77_r10_anti_ranged_staggered_open": 0.0,
    "g77_r11_cover_ally_shield_ctrl": 0.0,
    "g77_r12_xbow_jav_swap_hq_raise": 0.0,
    "g77_r13_arrow_to_knee_kiting": 0.0,
    "g77_r14_duelist_archer_flank_dzoc": 0.0,
    "g83_cracked_focus": 0.0,
    "g83_squad_cover": 0.0,
    "g83_endgame_chase": 0.0,
}

_GEN_FORBIDDEN_PREFIXES = {
    "gen60": ("g61_", "g62_", "g63_", "g64_", "g65_", "g70_", "g72_", "g73_", "g75_", "g76_", "g77_", "g83_"),
    "gen63": ("g64_", "g65_", "g70_", "g72_", "g73_", "g75_", "g76_", "g77_", "g83_"),
    "gen64": ("g65_", "g70_", "g72_", "g73_", "g75_", "g76_", "g77_", "g83_"),
    "gen65": ("g70_", "g72_", "g73_", "g75_", "g76_", "g77_", "g83_"),
    "gen70": ("g72_", "g73_", "g75_", "g76_", "g77_", "g83_"),
    "gen74": ("g75_", "g76_", "g77_", "g83_"),
    "gen75": ("g76_", "g77_", "g83_"),
    "gen76": ("g77_", "g83_"),
    "gen77": ("g83_",),
    "gen82": ("g83_",),
}


def freeze_historical_params(raw: Dict[str, float], policy_version: str) -> Dict[str, float]:
    """Build a complete, leak-free frozen parameter table for a historical generation."""
    out = dict(NEUTRAL_CROWN_DEFAULTS)
    out.update(raw)
    ver_lo = policy_version.lower()
    for pfx in _GEN_FORBIDDEN_PREFIXES.get(ver_lo, ()):
        for k in list(out.keys()):
            if k.startswith(pfx):
                if k.endswith("_mult"):
                    out[k] = 1.0
                elif k == "g65_asym_tau":
                    out[k] = 16.0
                else:
                    out[k] = 0.0
    return out

