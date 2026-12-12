//! Actor storage, defaults and Pale Sovereign state.

use super::flags::*;
use super::skills::{BagWeaponSlot, PSCFG_DEFAULT, SkillSlot};
use serde_json::Value;

/// Compact `Copy` actor state (~216 bytes, zero pointers/heap allocations).
#[derive(Copy, Clone, Debug)]
pub struct FlatActor {
    pub uid: u16,
    pub side: u8,
    pub orig_side: u8,
    pub tile: i16,
    pub flags: u32,
    pub flags2: u32,
    pub perks: u64,
    pub perks2: u64,
    pub effects: u64,
    pub effects2: u64,
    pub skills: u64,

    // Core combat stats
    pub hp: i16,
    pub hp_max: i16,
    pub fat: i16,
    pub fat_max: i16,
    pub fat_rec: i16,
    pub ap: i16,
    pub ap_max: i16,
    pub body_arm: i16,
    pub body_arm_max: i16,
    pub head_arm: i16,
    pub head_arm_max: i16,
    pub sh_cond: i16,
    pub sh_mdef: i16,
    pub sh_rdef: i16,

    pub msk: i16,
    pub rsk: i16,
    pub mdef: i16,
    pub rdef: i16,
    pub base_mdef: i16,
    pub base_rdef: i16,
    pub r1_msk_unbaked: f32,
    pub r1_rsk_unbaked: f32,
    pub r1_mdef_unbaked: f32,
    pub r1_rdef_unbaked: f32,
    pub r1_dodge_bonus: i16,
    pub r1_sh_mdef: i16,
    pub r1_sh_rdef: i16,
    pub r1_init_base: i16,
    pub brav: i16,
    pub init: i16,
    pub base_init: i16,
    pub dmg_min: i16,
    pub dmg_max: i16,
    pub pri_ap: i8,
    pub pri_fat: i8,
    pub pri_min_r: i8,
    pub pri_max_r: i8,
    pub pri_hit_b: i8,
    pub pri_dist_pen: i8,
    pub pri_use_sh: u8,
    pub pri_is_wep: u8,
    pub pri_is_pierce: u8,
    pub pri_is_overhead: u8,
    pub pri_is_split_man: u8,
    pub pri_is_cascade: bool,
    pub pri_is_axe_chop: u8,
    pub pri_is_quick_shot: u8,
    pub acc_add: i8,
    pub off_ri: i8,
    pub def_ri: i8,
    pub bonus_ra: i8,
    pub aff_reach: u8,
    pub ammo: i8,

    pub arm_mult: f32,
    pub dir_mult: f32,
    pub dmg_reg_mult: f32,
    pub dmg_tot_mult: f32,
    pub melee_mult: f32,
    pub ranged_mult: f32,
    pub dir_add: f32,
    pub dir_melee_add: f32,
    pub dir_ranged_add: f32,
    pub recv_tot: f32,
    pub recv_reg: f32,
    pub recv_arm: f32,
    pub recv_melee: f32,
    pub recv_ranged: f32,
    pub head_chance: i16,
    pub head_mult: f32,
    pub nimble_hp: f32,
    pub nimble_arm: f32,
    pub poise_hp: f32,
    pub poise_arm: f32,
    pub surr_bonus: f32,
    pub surr_def: f32,
    pub soften_blows_used: u8,
    pub turn_started: u8,

    // Dynamic turn/status counters
    pub morale: i8,
    pub vision: i8,
    pub reach: i8,
    pub ideal_range: i8,
    pub tiles_moved: i8,
    pub used_skill: u8,
    pub wait_spent: u8,
    pub waited_last_round: u8,
    pub decisive_stacks: u8,
    pub is_turn_done: u8,
    pub berserk_spent: u8,
    pub quick_hands_spent: u8,
    pub stun_turns: i8,
    pub disarm_turns: i8,
    pub distracted_turns: i8,
    pub daze_turns: i8,
    pub stagger_turns: i8,
    pub poison_turns: i8,
    pub bleed_stacks: i8,
    pub bleed_turns: i8,
    pub overwhelm_stacks: i8,
    pub fa_stacks: i8,
    pub kf_turns: i8,
    pub reach_adv_stacks: i8,
    pub nine_lives_used: u8,
    pub will: i16,
    pub possessed_turns: i8,
    pub infusion_turns: i8,
    pub curse_turns: i8,
    pub prey_turns: i8,
    pub knee_arrow_turns: i8,
    pub pale: PaleCombatState,
    pub weaken_cast_round: u16,
    pub weaken_ap: i8,
    pub weaken_fat: i8,
    pub weaken_range: i8,
    pub weaken_aoe: bool,
    pub weaken_turns: i8,
    pub weaken_penalty: i8,
    pub wight_order: bool,
    pub base_reach: i8,
    pub base_stamina: i16,
    pub tgt_attr: f32,
    pub sh_dmg: i16,
    pub bone_arm_pool: i16,
    pub bone_thorns: i16,
    pub possess_will: i16,
    pub raise_ap: i8,
    pub raise_fat: i8,
    pub raise_range: i8,
    pub reforge_ap: i8,
    pub reforge_fat: i8,
    pub reforge_range: i8,
    pub hit_enemies_mask: u64,
    pub exploit_mask: u64,
    pub injury_count: u8,
    pub unlife_used: u8,
    pub head_hunter_ready: u8,
    pub spear_mastery_spent: u8,
    pub battle_flow_spent: u8,
    pub sanguinary_uses: u8,
    pub bloodlust_stacks: u8,
    pub si_miss_stacks: u8,
    pub si_hit_stacks: u8,
    pub tempo_stacks: u8,
    pub tempo_ap_bonus: i8,
    pub vigilant_ap_bonus: i8,
    pub rattled_turns: i8,
    pub hold_steady_turns: i8,
    pub insects_turns: i8,
    pub undead_poison_turns: i8,
    pub from_all_sides_stacks: u8,
    pub whirling_death_stacks: u8,
    pub passing_step_ready: u8,
    pub bleed_added_this_turn: u8,
    pub mortar_loaded: u8,
    pub mortar_target_tile: i16,
    pub faction: u8,
    pub xp_val: i16,
    pub possess_ap: i8,
    pub possess_fat: i8,
    pub possess_range: i8,
    pub hook_ap: i8,
    pub hook_fat: i8,
    pub cshot_fat: i8,
    pub pocket_sand_uses: u8,
    pub puncture_ap: i8,
    pub puncture_fat: i8,
    pub berserk_rage_stacks: u8,
    pub skill_slots: [SkillSlot; MAX_SKILL_SLOTS],
    pub n_skill_slots: u8,
    pub bag_weapons: [BagWeaponSlot; MAX_BAG_WEAPON_SLOTS],
    pub n_bag_weapons: u8,
    pub mv_ap: [u8; 3],
    pub mv_fat: [u8; 3],
    pub live_tiles_moved_at_root: u8,
    pub live_spear_zero_baked: u8,
    pub pos_buff_state: u8,
    pub bomb_mask: u8,
    pub tac_abil_mask: u64,
    pub sm_stance: u8,
    pub hex_link_uid: i8,
    pub charm_turns: i8,
    pub nach_tier: u8,
    pub swallowed_uid: i8,
    pub discerning_uses_left: u8,
    pub sb_heal_charges: u8,
    pub ijug_dmg: u8,
    pub minion_hp_regen: u8,
    pub minion_arm_regen: u8,
    pub crus_turns: u8,
    // Gen 88 Stage 1: Exact physics, remaining turns, bidirectional links & cross-request re-search state
    pub adrenaline_turns: i8,
    pub curse_decay: i8,
    pub hex_turns: i8,
    pub charmed_by_uid: i16,
    pub onslaught_rounds: i8,
    pub cheap_trick_spent: u8,
    pub tempo_carry_over: u8,
    pub tempo_fat_stacks: u8,
    pub tempo_last_skill_seq: u32,
    pub tempo_hit_mask_seq: u64,
    pub hh_last_skill_seq: u32,
    pub sanguinary_last_seq: u32,
    pub death_burst_used: u8,
    pub bleed_ticked_round: u16,
    pub devastating_cd_until: u16,
    pub deep_impact_pct: u8,
    pub cover_ally_uid: i16,
    pub covered_by_uid: i16,
    pub move_under_cover_ready: u8,
    pub gain_ground_tiles: [i16; 8],
    pub n_gain_ground_tiles: u8,
    pub hook_last_target_uid: i16,
    pub hook_ap_refund_used: u8,
    pub feint_haste_round: u16,
    pub master_uid: i16,
    pub fly_swarm_root_k: u8,
    pub nine_lives_buff_turns: i8,
    // Gen 88 Round 2/3 & Round 4 audit fields
    pub corpse_poison_turns: i8,
    pub spider_poison_turns: i8,
    pub spider_poison_stacks: u8,
    pub spider_poison_ticked_round: u16,
    pub neg_status_dur: i8,
    pub sweeping_targets_mask: u64,
    pub follow_up_procs: u8,
    pub follow_up_proccer_seq: u32,
    pub bolster_last_seq: u32,
    pub rebuke_last_seq: u32,
    pub rattle_last_seq: u32,
    pub rattle_hit_mask_seq: u64,
    pub fas_last_seq: u32,
    pub fas_hit_mask_seq: u64,
    // Gen 88 Round 4 review-closure fields (#39, #48, #52, #60)
    pub slot_dmg_meta: [u8; MAX_SKILL_SLOTS],
    pub spider_coat_attacks: u8,
    pub spider_poison_unticked: u8,
    pub passing_step_cfg: u8,
    // Gen 88 Round 5 (#65-#86, U1-U3, A1-A6) runtime state fields
    pub bestial_vigor_spent: u8,
    pub sanguine_turns: i8,
    pub sanguine_caster_uid: i16,
    pub sanguine_victim_uid: i16,
    pub sanguine_saved_fat_max: i16,
    pub grave_chill_turns: i8,
    pub duo_partner_uid: i16,
    pub duo_shuffle_spent: u8,
    pub duo_atk_mask: u64,
    pub duo_def_mask: u64,
    pub combo_active: u8,
    pub root_combo_active: u8,
    pub root_combo_disc_mask: u32,
    pub double_strike_active: u8,
    pub hip_shooter_cnt: u8,
    pub root_hip_cnt: u8,
    pub shellshocked_turns: i8,
    pub opp_primed: u8,
    pub opp_attacks_rem: u8,
    pub opp_turns_rem: u8,
    pub root_opp_state: u8,
    pub ammo_max: i8,
    pub dent_armor_last_seq: u32,
    pub dent_armor_hit_mask: u64,
    pub bone_breaker_turn_mask: u64,
    pub bone_breaker_last_seq: u32,
    pub bone_breaker_hit_mask: u64,
    pub battle_fervor_stacks: u8,
    pub bfv_attacked_turn: u8,
    pub iron_sights_last_seq: u32,
    pub iron_sights_hit_mask: u64,
    pub taunted_by_uid: i16,
    pub taunt_def_pen: i16,
    // Gen 88 Round 5.2: Turn-scoped AP/Init dynamic modifiers (`effects.bgp_frenzy`, `perk.rf_unstoppable`)
    pub frenzy_ap_bonus: i8,
    pub frenzy_pending_ap: u8,
    pub unstoppable_stacks: u8,
    pub unstoppable_gaining: u8,
    // Gen 88 Round 5.3: Bag-bomb subtype mask, Command Link -> Frenzy rollout state, and #81 body-part blunt injury pool
    pub bag_bomb_mask: u8,
    pub sling_bomb_mask: u8,
    pub frenzy_stacks: u8,
    pub cmd_link_count: u8,
    pub cmd_owner_count: u8,
    pub cmd_pain_done: u8,
    pub cmd_swap_spent: u8,
    pub cultist_tier: i8,
    pub actor_level: u8,
    pub blunt_inj_avail: u8,
    // Gen 88 Round 6 (#87-#98) runtime & live unbaking fields
    pub wep_is_axe: u8,
    pub wep_max_r: u8,
    pub wep_head_add: i8,
    pub wep_dir_add_pct: i8,
    pub wep_reach: i8,
    pub offhand_stam_mod: i8,
    pub bag_net_light: u8,
    pub bag_bomb_light_mask: u8,
    pub faf_spent: u8,
    pub faf_req_recover: u8,
    pub offhand_train_spent: u8,
    pub trip_artist_spent: u8,
    pub root_trip_reach_bonus: i8,
    pub root_offhand_train_disc_mask: u32,
    pub slot_base_ap: [i8; MAX_SKILL_SLOTS],
    pub slot_wep_meta: [u8; MAX_SKILL_SLOTS],
    pub deep_cuts_target_uid: i16,
    pub deep_cuts_last_seq: u32,
    pub deep_cuts_hit_mask: u64,
    pub sin_root_adj: i8,
    pub retribution_stacks: u8,
    pub root_retrib_stacks: u8,
    pub retrib_last_seq: u32,
    pub retrib_atk_mask: u64,
    pub wtd_last_seq: u32,
    pub wtd_hit_mask: u64,
    pub root_worn_down_baked: u8,
    pub mauler_last_seq: u32,
    pub mauler_hit_mask: u64,
    pub cut_inj_avail: u8,
    pub dismantled_head: u8,
    pub dismantled_body: u8,
    pub dismantle_last_seq: u32,
    pub dismantle_hit_mask: u64,
    pub cmd_share_used: u8,
}

impl Default for FlatActor {
    fn default() -> Self {
        Self {
            uid: 0,
            side: 0,
            orig_side: 0,
            tile: -1,
            flags: 0,
            flags2: 0,
            perks: 0,
            perks2: 0,
            effects: 0,
            effects2: 0,
            skills: 0,
            hp: 0,
            hp_max: 1,
            fat: 0,
            fat_max: 100,
            fat_rec: 15,
            ap: 9,
            ap_max: 9,
            body_arm: 0,
            body_arm_max: 0,
            head_arm: 0,
            head_arm_max: 0,
            sh_cond: 0,
            sh_mdef: 0,
            sh_rdef: 0,
            msk: 50,
            rsk: 40,
            mdef: 5,
            rdef: 5,
            base_mdef: 5,
            base_rdef: 5,
            r1_msk_unbaked: 50.0,
            r1_rsk_unbaked: 40.0,
            r1_mdef_unbaked: 5.0,
            r1_rdef_unbaked: 5.0,
            r1_dodge_bonus: 0,
            r1_sh_mdef: 0,
            r1_sh_rdef: 0,
            r1_init_base: 100,
            brav: 50,
            init: 100,
            base_init: 100,
            dmg_min: 20,
            dmg_max: 30,
            pri_ap: 4,
            pri_fat: 10,
            pri_min_r: 1,
            pri_max_r: 1,
            pri_hit_b: 0,
            pri_dist_pen: 0,
            pri_use_sh: 1,
            pri_is_wep: 1,
            pri_is_pierce: 0,
            pri_is_overhead: 0,
            pri_is_split_man: 0,
            pri_is_cascade: false,
            pri_is_axe_chop: 0,
            pri_is_quick_shot: 0,
            acc_add: 0,
            off_ri: 0,
            def_ri: 0,
            bonus_ra: 0,
            aff_reach: 1,
            ammo: 0,
            arm_mult: 1.0,
            dir_mult: 0.25,
            dmg_reg_mult: 1.0,
            dmg_tot_mult: 1.0,
            melee_mult: 1.0,
            ranged_mult: 1.0,
            dir_add: 0.0,
            dir_melee_add: 0.0,
            dir_ranged_add: 0.0,
            recv_tot: 1.0,
            recv_reg: 1.0,
            recv_arm: 1.0,
            recv_melee: 1.0,
            recv_ranged: 1.0,
            head_chance: 25,
            head_mult: 1.5,
            nimble_hp: 1.0,
            nimble_arm: 1.0,
            poise_hp: 1.0,
            poise_arm: 1.0,
            surr_bonus: 5.0,
            surr_def: 0.0,
            soften_blows_used: 0,
            turn_started: 0,
            morale: MORALE_STEADY,
            vision: 7,
            reach: 6,
            ideal_range: 1,
            tiles_moved: 0,
            used_skill: 0,
            wait_spent: 0,
            waited_last_round: 0,
            decisive_stacks: 0,
            is_turn_done: 0,
            berserk_spent: 0,
            quick_hands_spent: 0,
            stun_turns: 0,
            disarm_turns: 0,
            distracted_turns: 0,
            daze_turns: 0,
            stagger_turns: 0,
            poison_turns: 0,
            bleed_stacks: 0,
            bleed_turns: 0,
            overwhelm_stacks: 0,
            fa_stacks: 0,
            kf_turns: 0,
            reach_adv_stacks: 0,
            nine_lives_used: 0,
            will: 60,
            possessed_turns: 0,
            infusion_turns: 0,
            curse_turns: 0,
            prey_turns: 0,
            knee_arrow_turns: 0,
            pale: PaleCombatState::default(),
            weaken_cast_round: u16::MAX,
            weaken_ap: 5,
            weaken_fat: 12,
            weaken_range: 5,
            weaken_aoe: false,
            weaken_turns: 0,
            weaken_penalty: 0,
            wight_order: false,
            base_reach: 2,
            base_stamina: 100,
            tgt_attr: 1.0,
            sh_dmg: 24,
            bone_arm_pool: 0,
            bone_thorns: 0,
            possess_will: 0,
            raise_ap: 3,
            raise_fat: 14,
            raise_range: 99,
            reforge_ap: 4,
            reforge_fat: 15,
            reforge_range: 5,
            hit_enemies_mask: 0,
            exploit_mask: 0,
            injury_count: 0,
            unlife_used: 0,
            head_hunter_ready: 0,
            spear_mastery_spent: 0,
            battle_flow_spent: 0,
            sanguinary_uses: 2,
            bloodlust_stacks: 0,
            si_miss_stacks: 0,
            si_hit_stacks: 0,
            tempo_stacks: 0,
            tempo_ap_bonus: 0,
            vigilant_ap_bonus: 0,
            rattled_turns: 0,
            hold_steady_turns: 0,
            insects_turns: 0,
            undead_poison_turns: 0,
            from_all_sides_stacks: 0,
            whirling_death_stacks: 0,
            passing_step_ready: 0,
            bleed_added_this_turn: 0,
            mortar_loaded: 0,
            mortar_target_tile: -1,
            faction: 0,
            xp_val: 200,
            possess_ap: 4,
            possess_fat: 16,
            possess_range: 99,
            hook_ap: 5,
            hook_fat: 19,
            cshot_fat: 20,
            pocket_sand_uses: 0,
            puncture_ap: 4,
            puncture_fat: 20,
            berserk_rage_stacks: 0,
            skill_slots: [SkillSlot::default(); MAX_SKILL_SLOTS],
            n_skill_slots: 0,
            bag_weapons: [BagWeaponSlot::default(); MAX_BAG_WEAPON_SLOTS],
            n_bag_weapons: 0,
            mv_ap: [2, 3, 4],
            mv_fat: [4, 6, 14],
            live_tiles_moved_at_root: 0,
            live_spear_zero_baked: 0,
            pos_buff_state: 0,
            bomb_mask: 0,
            tac_abil_mask: 0,
            sm_stance: 0,
            hex_link_uid: -1,
            charm_turns: 0,
            nach_tier: 0,
            swallowed_uid: -1,
            discerning_uses_left: 0,
            sb_heal_charges: 0,
            ijug_dmg: 0,
            minion_hp_regen: 0,
            minion_arm_regen: 0,
            crus_turns: 0,
            adrenaline_turns: 0,
            curse_decay: 0,
            hex_turns: 0,
            charmed_by_uid: -1,
            onslaught_rounds: 0,
            cheap_trick_spent: 0,
            tempo_carry_over: 0,
            tempo_fat_stacks: 0,
            tempo_last_skill_seq: 0,
            tempo_hit_mask_seq: 0,
            hh_last_skill_seq: 0,
            sanguinary_last_seq: 0,
            death_burst_used: 0,
            bleed_ticked_round: 0,
            devastating_cd_until: 0,
            deep_impact_pct: 100,
            cover_ally_uid: -1,
            covered_by_uid: -1,
            move_under_cover_ready: 0,
            gain_ground_tiles: [-1; 8],
            n_gain_ground_tiles: 0,
            hook_last_target_uid: -1,
            hook_ap_refund_used: 0,
            feint_haste_round: 0,
            master_uid: -1,
            fly_swarm_root_k: 0,
            nine_lives_buff_turns: 0,
            corpse_poison_turns: 0,
            spider_poison_turns: 0,
            spider_poison_stacks: 0,
            spider_poison_ticked_round: 0,
            neg_status_dur: 0,
            sweeping_targets_mask: 0,
            follow_up_procs: 0,
            follow_up_proccer_seq: 0,
            bolster_last_seq: 0,
            rebuke_last_seq: 0,
            rattle_last_seq: 0,
            rattle_hit_mask_seq: 0,
            fas_last_seq: 0,
            fas_hit_mask_seq: 0,
            slot_dmg_meta: [0; MAX_SKILL_SLOTS],
            spider_coat_attacks: 0,
            spider_poison_unticked: 0,
            passing_step_cfg: PSCFG_DEFAULT,
            bestial_vigor_spent: 0,
            sanguine_turns: 0,
            sanguine_caster_uid: -1,
            sanguine_victim_uid: -1,
            sanguine_saved_fat_max: 0,
            grave_chill_turns: 0,
            duo_partner_uid: -1,
            duo_shuffle_spent: 0,
            duo_atk_mask: 0,
            duo_def_mask: 0,
            combo_active: 0,
            root_combo_active: 0,
            root_combo_disc_mask: 0,
            double_strike_active: 0,
            hip_shooter_cnt: 0,
            root_hip_cnt: 0,
            shellshocked_turns: 0,
            opp_primed: 0,
            opp_attacks_rem: 0,
            opp_turns_rem: 0,
            root_opp_state: 0,
            ammo_max: 0,
            dent_armor_last_seq: 0,
            dent_armor_hit_mask: 0,
            bone_breaker_turn_mask: 0,
            bone_breaker_last_seq: 0,
            bone_breaker_hit_mask: 0,
            battle_fervor_stacks: 0,
            bfv_attacked_turn: 0,
            iron_sights_last_seq: 0,
            iron_sights_hit_mask: 0,
            taunted_by_uid: -1,
            taunt_def_pen: 0,
            frenzy_ap_bonus: 0,
            frenzy_pending_ap: 0,
            unstoppable_stacks: 0,
            unstoppable_gaining: 0,
            bag_bomb_mask: 0,
            sling_bomb_mask: 0,
            frenzy_stacks: 0,
            cmd_link_count: 0,
            cmd_owner_count: 0,
            cmd_pain_done: 0,
            cmd_swap_spent: 0,
            cultist_tier: -1,
            actor_level: 1,
            blunt_inj_avail: 0x55,
            wep_is_axe: 0,
            wep_max_r: 1,
            wep_head_add: 0,
            wep_dir_add_pct: 0,
            wep_reach: 0,
            offhand_stam_mod: 0,
            bag_net_light: 1,
            bag_bomb_light_mask: 0xFF,
            faf_spent: 0,
            faf_req_recover: 0,
            offhand_train_spent: 0,
            trip_artist_spent: 0,
            root_trip_reach_bonus: 0,
            root_offhand_train_disc_mask: 0,
            slot_base_ap: [-1; MAX_SKILL_SLOTS],
            slot_wep_meta: [0; MAX_SKILL_SLOTS],
            deep_cuts_target_uid: -1,
            deep_cuts_last_seq: 0,
            deep_cuts_hit_mask: 0,
            sin_root_adj: -1,
            retribution_stacks: 0,
            root_retrib_stacks: 0,
            retrib_last_seq: 0,
            retrib_atk_mask: 0,
            wtd_last_seq: 0,
            wtd_hit_mask: 0,
            root_worn_down_baked: 0,
            mauler_last_seq: 0,
            mauler_hit_mask: 0,
            cut_inj_avail: 0x55,
            dismantled_head: 0,
            dismantled_body: 0,
            dismantle_last_seq: 0,
            dismantle_hit_mask: 0,
            cmd_share_used: 0,
        }
    }
}

#[derive(Copy, Clone, Debug, Default)]
pub struct PaleCombatState {
    pub traits: u16,
    pub ward: u8,
    pub nether_round: i16,
    pub banshee_used: bool,
    pub banshee_veil_round: i16,
    pub phase_turns: u8,
    pub phase_round: i16,
    pub ether_stacks: u8,
    pub ether_hit: bool,
    pub reform_spent: bool,
    pub mist_round: u16,
    pub shaken_stacks: u8,
    pub chill_turns: u8,
    pub malaise: bool,
    pub numb_turns: u8,
    pub followers: u8,
    pub wight_adjacency_at_capture: u8,
}

impl PaleCombatState {
    fn from_json(v: &Value) -> Self {
        let field = |name: &str| v[name].as_i64().unwrap_or(0);
        let used_round = |name: &str| v[name].as_i64().unwrap_or(-1).clamp(-1, i16::MAX.into()) as i16;
        let traits = [
            (GHOST_PHASE_SHIFT, v["gPhase"].is_number()),
            (GHOST_ETHEREAL_VEIL, v["gEther"].is_number()),
            (GHOST_GHASTLY_EDGE, field("gEdge") != 0),
            (GHOST_SOUL_FEAR, field("gFear") != 0),
            (GHOST_SOUL_REND, field("gRend") != 0),
            (GHOST_REFORM, field("gReform") != 0),
            (GHOST_GRIEF_ECHO, field("gGrief") != 0),
            (GHOST_COLD_PIERCE, field("gCold") != 0),
            (GHOST_MIST_WARD, v["gMist"].is_number()),
            (GHOST_VOID_DUALITY, field("gVoid") != 0),
            (GHOST_WAILING, field("gWailing") != 0),
        ].into_iter().fold(0, |mask, (bit, enabled)| mask | if enabled { bit } else { 0 });
        Self {
            traits,
            ward: field("gWard").clamp(0, 3) as u8,
            nether_round: used_round("gStepUsed"),
            banshee_used: field("gBansheeUsed") != 0,
            banshee_veil_round: used_round("gVeilUsed"),
            phase_turns: field("gPhase").clamp(0, 2) as u8,
            phase_round: used_round("gPhaseUsed"),
            ether_stacks: field("gEther").clamp(0, 3) as u8,
            ether_hit: field("gEtherHit") != 0,
            reform_spent: field("gReform") == 2,
            mist_round: field("gMist").clamp(1, i16::MAX.into()) as u16,
            shaken_stacks: field("gShaken").clamp(0, 64) as u8,
            chill_turns: field("gChill").clamp(0, 2) as u8,
            malaise: field("gMalaise") != 0,
            numb_turns: field("gNumb").clamp(0, 20) as u8,
            followers: field("flwFlags").clamp(0, 63) as u8,
            wight_adjacency_at_capture: 0,
        }
    }

    pub fn chill_mult(&self) -> f32 {
        1.0 - 0.15 * f32::from(self.chill_turns)
    }

    pub fn melee_defense_modifier(&self) -> f32 {
        3.0 * f32::from(self.ether_stacks) - 5.0 * f32::from(self.shaken_stacks)
    }
}

impl FlatActor {
    pub fn is_pale_ghost(&self) -> bool {
        self.flags2 & FL2_PALE_GHOST != 0
    }

    /// Indestructible siege engine (`cls == "mortar"`, 9999 HP/Armor): shoots on its own turn
    /// while allied Southern troops live, but cannot be targeted and does not keep battle alive.
    #[inline]
    pub fn is_immobile_mortar(&self) -> bool {
        (self.skills & SK_FIRE_MORTAR) != 0 && self.hp_max >= 2000
    }

    /// Units inherently unaffected by `terrain.swamp` (-25% MSk/MDef/RDef): ghosts, pale ghosts, immobile mortars.
    #[inline]
    pub fn is_natural_swamp_immune(&self) -> bool {
        (self.effects & EFF_GHOST_RACIAL) != 0
            || (self.flags2 & (FL2_PALE_GHOST | FL2_IS_ENEMY_GHOST)) != 0
            || self.is_immobile_mortar()
    }

    /// Initialize `POS_SWAMP_ROOT_BAKED` / `POS_SWAMP_IMMUNE` from root tile + optional live tags (`inSwp`, `immSwp`).
    #[inline]
    pub fn init_swamp_state(&mut self, on_swamp_tile: bool, opt_in_swp: Option<bool>, opt_imm_swp: Option<bool>) {
        self.pos_buff_state &= !(POS_SWAMP_ROOT_BAKED | POS_SWAMP_IMMUNE);
        if opt_in_swp == Some(true) {
            self.pos_buff_state |= POS_SWAMP_ROOT_BAKED;
            return;
        }
        let inferred_imm = opt_imm_swp.unwrap_or(false)
            || self.is_natural_swamp_immune()
            || (on_swamp_tile && opt_in_swp == Some(false));
        if inferred_imm {
            self.pos_buff_state |= POS_SWAMP_IMMUNE;
        } else if opt_in_swp.is_none() && on_swamp_tile {
            self.pos_buff_state |= POS_SWAMP_ROOT_BAKED;
        }
    }

    pub(super) fn parse_pale_combat(&mut self, v: &Value, is_ghost: bool) {
        self.pale = PaleCombatState::from_json(v);
        if is_ghost || v["pGhost"].as_i64() == Some(1) {
            self.flags2 |= FL2_PALE_GHOST;
            self.flags |= FL_UNDEAD | FL_IMM_STUN | FL_IMM_ROOT | FL_IMM_KB | FL_IMM_DISARM | FL_IMM_BLEED;
            self.flags &= !FL_HAS_SHIELD;
            self.effects |= EFF_GHOST_RACIAL;
            self.effects &= !(EFF_SPECIAL_NIGHT | EFF_STUNNED | EFF_ROOTED | EFF_WEB | EFF_NET);
            self.morale = MORALE_IGNORE;
            self.head_arm = 0;
            self.head_arm_max = 0;
            self.body_arm = 0;
            self.body_arm_max = 0;
            if v["gWard"].is_null() {
                self.pale.ward = 1;
            }
            if v["gStep"].as_i64() == Some(1) { self.skills |= SK_PALE_NETHER_STEP; }
            if v["gBanshee"].as_i64() == Some(1) { self.skills |= SK_PALE_BANSHEE_WAIL; }
            if v["gWail"].as_i64() == Some(1) { self.skills |= SK_PALE_HORRIFIC_WAIL; }
            if v["gTouch"].as_i64() == Some(1) { self.skills |= SK_PALE_GHOST_TOUCH; }
        }
    }
    #[inline]
    pub fn alive(&self) -> bool {
        (self.flags & FL_ALIVE) != 0
    }

    /// Initialize default Reforged per-body-part applicable Blunt injury pool:
    /// low nibble = `BluntBody`, high nibble = `BluntHead`.
    #[inline]
    pub fn init_default_blunt_inj_avail(&mut self) {
        if (self.effects & EFF_GHOST_RACIAL) != 0 || (self.perks2 & PERK2_IMM_INJURY) != 0 {
            self.blunt_inj_avail = 0x00;
        } else if (self.flags & FL_SKELETON) != 0 {
            // `RF_Skeleton`: 1 head (`fractured_skull`), 2 body (`broken_ribs`, `fractured_elbow` / etc.)
            self.blunt_inj_avail = 0x12;
        } else if (self.flags & FL_UNDEAD) != 0 {
            // `RF_Undead`: 1 head (`fractured_skull`), 3 body
            self.blunt_inj_avail = 0x13;
        } else {
            self.blunt_inj_avail = 0x55;
        }
    }

    #[inline]
    pub fn has_avail_blunt_injury(&self, is_head: bool) -> bool {
        if (self.effects & EFF_GHOST_RACIAL) != 0 || (self.perks2 & PERK2_IMM_INJURY) != 0 {
            return false;
        }
        let cnt = if is_head {
            (self.blunt_inj_avail >> 4) & 0x0F
        } else {
            self.blunt_inj_avail & 0x0F
        };
        cnt > 0
    }

    #[inline]
    pub fn consume_blunt_injury(&mut self, is_head: bool) -> bool {
        if !self.has_avail_blunt_injury(is_head) {
            return false;
        }
        if is_head {
            let h = ((self.blunt_inj_avail >> 4) & 0x0F) - 1;
            self.blunt_inj_avail = (self.blunt_inj_avail & 0x0F) | (h << 4);
        } else {
            let b = (self.blunt_inj_avail & 0x0F) - 1;
            self.blunt_inj_avail = (self.blunt_inj_avail & 0xF0) | b;
        }
        self.injury_count = self.injury_count.saturating_add(1).min(3);
        true
    }

    /// Initialize default Reforged per-body-part applicable Cutting/Piercing injury pool:
    /// low nibble = `CuttingBody`, high nibble = `CuttingHead`.
    #[inline]
    pub fn init_default_cut_inj_avail(&mut self) {
        if (self.effects & EFF_GHOST_RACIAL) != 0
            || (self.perks2 & PERK2_IMM_INJURY) != 0
            || (self.flags & FL_UNDEAD) != 0
        {
            self.cut_inj_avail = 0x00;
        } else {
            self.cut_inj_avail = 0x55;
        }
    }

    #[inline]
    pub fn has_avail_cutting_injury(&self, is_head: bool) -> bool {
        if (self.effects & EFF_GHOST_RACIAL) != 0
            || (self.perks2 & PERK2_IMM_INJURY) != 0
            || (self.flags & FL_UNDEAD) != 0
        {
            return false;
        }
        let cnt = if is_head {
            (self.cut_inj_avail >> 4) & 0x0F
        } else {
            self.cut_inj_avail & 0x0F
        };
        cnt > 0
    }

    #[inline]
    pub fn consume_cutting_injury(&mut self, is_head: bool) -> bool {
        if !self.has_avail_cutting_injury(is_head) {
            return false;
        }
        if is_head {
            let h = ((self.cut_inj_avail >> 4) & 0x0F) - 1;
            self.cut_inj_avail = (self.cut_inj_avail & 0x0F) | (h << 4);
        } else {
            let b = (self.cut_inj_avail & 0x0F) - 1;
            self.cut_inj_avail = (self.cut_inj_avail & 0xF0) | b;
        }
        self.injury_count = self.injury_count.saturating_add(1).min(3);
        true
    }
}
