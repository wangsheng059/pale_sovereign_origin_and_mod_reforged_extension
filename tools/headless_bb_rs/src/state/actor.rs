//! Actor storage, defaults and Pale Sovereign state.

use super::lance::{Lance, SpareWeapon};
use super::beast::BeastState;
use super::flags::*;
use super::flight::{
    FlightState, FL_FLIGHT_AIRBORNE, FL_FLIGHT_CAN_FLY, FL_FLIGHT_RSA, FL_FLIGHT_SOLO,
};
use super::hide::Hide;
use super::mount::MountState;
use super::skills::*;
use super::soul::SoulState;
use super::talents::TalentState;
use serde_json::Value;

/// `TurnSequenceBar.pushEntityBack` on the acting unit: its turn stops and goes on at the end of the round.
#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub enum CutShort {
    #[default]
    No,
    Stopped,
    Resuming,
}

/// What the AI of a unit cares about, in hundredths (`TargetPriority*Mult`, `BehaviorMult`).
#[derive(Copy, Clone, Debug, PartialEq)]
pub struct Taste {
    pub hit: u16,
    pub damage: u16,
    pub wound: u16,
    /// How readily it leaves a lost battle; 0 never does.
    pub leave: u16,
    pub recover: u16,
    pub wall: u16,
    pub armor: u16,
    pub bravery: u16,
    /// `PreferWait`: it lets everybody else go first before it closes in.
    pub waits: bool,
    /// The behaviors its agent has not got, one bit each in the order of `Taste::LACKS`.
    pub lacks: u8,
    /// `IsRangedUnit`: whatever it holds, it fights as an archer.
    pub archer: bool,
    /// Whether it may stay behind with the archers (`ai_protect`).
    pub wards: bool,
    /// It knows how to lay on hands but never thinks of it.
    pub no_healer: bool,
    /// `OverallFormationMult`, `EngageTargetMultipleOpponentsMult` and what the lack of `OverallDefensivenessMult` adds to a
    /// step: how much it likes friends around it, how much it minds several enemies.
    pub formation: u16,
    pub crowd: u16,
    pub bold: u16,
    /// `BehaviorMult` of the passing step, of slipping away and of the lunge.
    pub step: u16,
    pub slip: u16,
    pub lunge: u16,
}

impl Default for Taste {
    fn default() -> Self {
        Taste { hit: 50, damage: 20, wound: 30, leave: 0, recover: 100, wall: 100, armor: 75, bravery: 0, waits: false, lacks: 0, archer: false, wards: false, no_healer: false,
            formation: 100, crowd: 125, bold: 100, step: 100, slip: 100, lunge: 100 }
    }
}

impl Taste {
    /// Orcs as their agents have it, for boards that do not say (`ai`): they hardly ever raise a shield or rest.
    pub const ORC: Taste =
        Taste { hit: 50, damage: 25, wound: 25, leave: 0, recover: 0, wall: 25, armor: 80, bravery: 0, waits: false, lacks: 0, archer: false, wards: false, no_healer: false,
            formation: 100, crowd: 125, bold: 100, step: 100, slip: 100, lunge: 100 };

    /// Behaviors that not every agent has, with the skills nobody else would use.
    const LACKS: [(u8, u64); 8] = [
        (SSID_FOOTWORK, 0), (SSID_ROTATION, SK_ROTATION), (SSID_SPLIT_SHIELD, SK_SPLIT_SHIELD), (SSID_RIPOSTE, SK_RIPOSTE),
        (SSID_SPEARWALL, SK_SPEARWALL), (SSID_AOE_REAP, SK_AOE_THRESH_REAP), (SSID_STUN, SK_STUN), (SSID_DECAPITATE, SK_DECAPITATE),
    ];

    /// Whether it slips away from those around it (`ai_disengage`).
    pub fn slips(&self) -> bool {
        self.lacks & 1 == 0 && !self.archer
    }

    /// The skills its AI has no behavior for, as slots and as flags. Footwork serves `ai_rf_passing_step` as well.
    pub fn idle_skills(&self) -> impl Iterator<Item = (u8, u64)> + '_ {
        Self::LACKS.into_iter().enumerate().skip(1).filter(|&(i, _)| self.lacks >> i & 1 != 0).map(|(_, skill)| skill)
    }

    pub fn from_json(v: &serde_json::Value) -> Self {
        let usual = Taste::default();
        let Some(list) = v.as_array() else { return usual };
        let at = |i: usize, other: u16| list.get(i).and_then(|x| x.as_i64()).map_or(other, |x| x.clamp(0, 4095) as u16);
        Taste {
            hit: at(0, usual.hit), damage: at(1, usual.damage), wound: at(2, usual.wound),
            leave: at(3, 0), recover: at(4, usual.recover), wall: at(5, usual.wall), armor: at(6, usual.armor), bravery: at(7, usual.bravery),
            waits: at(8, 0) > 0, lacks: at(9, 0) as u8, archer: at(9, 0) >> Self::LACKS.len() & 1 != 0,
            wards: at(9, 0) >> (Self::LACKS.len() + 1) & 1 != 0,
            no_healer: at(9, 0) >> (Self::LACKS.len() + 2) & 1 != 0,
            formation: at(10, usual.formation), crowd: at(11, usual.crowd),
            bold: (10_000 / u32::from(at(12, 100).max(50))) as u16,
            step: at(13, usual.step), slip: at(14, usual.slip), lunge: at(15, usual.lunge),
        }
    }
}

/// Keep the frequently scanned identity, combat and layer fields together.
/// Equipment and skill tables remain independently mutable in each simulation.
#[repr(C)]
#[derive(Copy, Clone, Debug, PartialEq)]
pub struct FlatActor {
    pub uid: u16,
    pub side: u8,
    pub orig_side: u8,
    pub enemy_contact: super::EnemyContact,
    pub elem: super::ElementState,
    pub front: super::frontier::FrontUnit,
    pub enemy_reply: bool,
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
    pub flight: FlightState,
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
    pub r1_init_unbaked: f32,
    pub has_r1_init_unbaked: u8,
    /// The live values behind `getInitiative` are known (`iniV`).
    pub exact_init: bool,
    /// What `stat_initiative` does not track itself: the multiplier, the fatigue rate and the lost stamina.
    pub init_mult: f32,
    pub init_rate: f32,
    pub init_loss: f32,
    /// Lasting `InitiativeForTurnOrderAdditional`.
    pub init_order: f32,
    pub brav_mult: f32,
    /// Held by a tentacle or a serpent, not by roots: nothing but the feet.
    pub ensnared: bool,
    /// Failed attempts to break free of what holds him now.
    pub break_free_tries: u8,
    /// `FatigueDealtPerHitMult` of every attack, `FatigueReceivedPerHitMult` and `FatigueLossOnAnyAttackMult`.
    pub fat_dealt_mult: f32,
    pub fat_struck_mult: f32,
    pub fat_evade_mult: f32,
    /// What lasts of `FatigueEffectMult` (`fat_effect_mult` has the rest).
    pub fat_left_mult: f32,
    /// `effects.bgp_vessel`: the kind held or on offer, and the cultist tier (-1: none).
    pub vessel_kind: i8,
    pub vessel_tier: i8,
    /// Rounds spent running (`m.FleeingRounds`).
    pub flee_rounds: u8,
    /// The next move ignores zones of control.
    pub zoc_pass: bool,
    pub uc_form: u8,
    pub uc_perks: u16,
    pub uc_mummy_shell: [i16; 2],
    pub uc_rise_charges: u8,
    pub uc_soul_charges: u8,
    pub uc_minion_cnt: u8,
    pub uc_minion_cap: u8,
    pub uc_attacked_this_turn: u8,
    pub uc_limit_known: bool,
    pub uc_owner: i16,
    pub uc_dread_baked: bool,
    pub miasma_mult: f32,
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
    /// `overhead_strike` or `smite`, which add 20 to their own roll: 1 for the main attack, 2 + the slot for a second one.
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
    /// `DamageDirectMult`, a factor on the whole share that goes past the armor.
    pub dir_factor: f32,
    pub dir_add: f32,
    pub dir_melee_add: f32,
    pub dir_ranged_add: f32,
    pub recv_tot: f32,
    pub recv_reg: f32,
    pub recv_arm: f32,
    pub recv_melee: f32,
    pub recv_ranged: f32,
    /// `DamageReceivedDirectMult`.
    pub recv_direct: f32,
    /// Body armor attachment: received melee / ranged / direct damage on body hits.
    pub body_recv: [f32; 3],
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
    /// Ended his last turn on the tile he began it on.
    pub stood_still: bool,
    /// Activity observed before this snapshot. Does not release live skill gates.
    pub prior_used_skill: bool,
    pub used_skill: u8,
    pub wait_spent: u8,
    #[cfg(feature = "decision-trace")]
    pub wait_trace: super::super::search::WaitTrace,
    pub waited_last_round: u8,
    pub tier_last_next: bool,
    pub decisive_stacks: u8,
    pub is_turn_done: u8,
    pub berserk_spent: u8,
    pub quick_hands_spent: u8,
    pub stun_turns: i8,
    pub disarm_turns: i8,
    pub distracted_turns: i8,
    pub daze_turns: i8,
    pub stagger_turns: i8,
    /// `MaxEnemiesThisTurn`: more enemies in contact than this call for a morale check.
    pub max_foes: i8,
    /// `IsUsingZoneOfControl` is off (alps, hexen, flying skulls).
    pub no_zoc: bool,
    /// Lost his mount after the round began: action points only come back with the next round.
    pub unhorsed: bool,
    pub poison_turns: i8,
    pub bleed_stacks: i8,
    pub bleed_turns: i8,
    pub overwhelm_stacks: i8,
    /// Whether a stagger cut the unit's own turn short.
    pub cut_short: CutShort,
    /// `effects.withered` and `effects.chilled`: turns left. Both weigh less with every turn.
    pub withered_turns: i8,
    pub chilled_turns: i8,
    /// Misses in a row that `perk.fast_adaption` turns into +10 to hit each.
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
    pub weaken_duelist: bool,
    pub weaken_fat_quoted: bool,
    pub weaken_turns: i8,
    pub weaken_penalty: i8,
    pub wight_order: bool,
    pub base_reach: i8,
    /// `Reach` before `ReachMult`, sent while roots or disarming hold it down; -1 if absent.
    pub raw_reach: i8,
    pub base_stamina: i16,
    pub tgt_attr: f32,
    pub sh_dmg: i16,
    pub bone_arm_pool: i16,
    pub bone_thorns: i16,
    pub possess_will: i16,
    /// Whoever holds it by `effects.possessing_undead`, or -1.
    pub possessor: i16,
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
    pub live_step_floor: i8,
    pub night_rdef_restore: i16,
    pub night_vision_spent: bool,
    pub cshot_fat: i8,
    pub pocket_sand_uses: u8,
    pub puncture_ap: i8,
    pub puncture_fat: i8,
    pub berserk_rage_stacks: u8,
    pub skill_slots: [SkillSlot; MAX_SKILL_SLOTS],
    pub n_skill_slots: u8,
    pub(crate) hand_grant: super::weapon_grants::HandGrant,
    pub(crate) bag_grants: [super::weapon_grants::HandGrant; MAX_BAG_WEAPON_SLOTS],
    pub bag_weapons: [BagWeaponSlot; MAX_BAG_WEAPON_SLOTS],
    pub n_bag_weapons: u8,
    pub mv_ap: [u8; 3],
    pub mv_fat: [u8; 3],
    // A zero AP component means no live quote for this terrain type.
    pub mv_by_type: [[u8; 2]; 32],
    pub level_fat_cost: u8,
    /// Multipliers of melee skill, ranged skill, melee and ranged defense that the engine does not track by itself
    /// (injuries, champions, the terrain at capture).
    pub stat_mult: [f32; 4],
    /// `r1_*_unbaked` are the live values before every multiplier; `stat_mult` holds the rest.
    pub exact_stats: bool,
    /// Bit 0: not `IsAffectedByDyingAllies`; bit 1: not `IsAffectedByFleeingAllies`.
    pub unmoved_by: u8,
    /// Extra action points of a step up or down (`LevelActionPointCost`); -1 = not sent.
    pub level_ap_cost: i8,
    pub live_tiles_moved_at_root: u8,
    pub live_rider_actions: u32,
    pub live_qhs_at_root: u8,
    pub sim_swapped_in_turn: u8,
    /// Optional live client bag-action cost quotes `[swap_ap, skill_ap, skill_fat]` (`[0] == -1` when absent).
    /// `#114`: `bag_bomb_costs` is indexed strictly per bomb subtype (`0=fire..5=grave_chill`), never shared across items.
    pub bag_net_cost: [i8; 3],
    pub bag_dis_cost: [i8; 3],
    pub bag_bomb_costs: [[i8; 3]; 6],
    /// `1` when the live client explicitly supplied `bagBombCM` (even if `[]`), distinguishing
    /// "this bag bomb is currently unswappable/unquoted at root" from a legacy packet omitting quotes.
    pub has_live_bag_bomb_map: u8,
    /// #117: Bitmask of final client-quoted necro spell fatigue fields (`1=rFat, 2=posFat, 4=rfFat`)
    /// plus captured root fatigue modifier state (`root_necro_fat_sig`, `root_necro_fat_add`).
    pub live_necro_quotes: u8,
    pub root_necro_fat_sig: u8,
    pub root_necro_fat_add: i8,
    /// Standing tile of the current activation's live movement-skill prices, or -1 after expiry.
    pub live_step_tile: i16,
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
    pub pounce_used_round: u16,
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
    /// Whom `special.rf_bodyguard` protects, and how far from him.
    pub vip_uid: i8,
    pub vip_radius: u8,
    pub taste: Taste,
    /// On his way off a lost field: he fights no more.
    pub leaving: bool,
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
    pub en_garde_rebuke: bool,
    pub va_tiles: u8,
    pub va_root_tiles: u8,
    pub rattle_last_seq: u32,
    pub rattle_hit_mask_seq: u64,
    pub fas_last_seq: u32,
    pub fas_hit_mask_seq: u64,
    // Gen 88 Round 4 review-closure fields (#39, #48, #52, #60)
    pub slot_dmg_meta: [u8; MAX_SKILL_SLOTS],
    pub spider_coat_attacks: u8,
    pub goblin_coat_attacks: u8,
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
    /// `perk.mastery.dagger`.
    pub dagger_master: bool,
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
    // Reforged `perk.inspiring_presence` (`0`=none, `1`=banner-gated, `2`=force-enabled) and turn-scoped `+3 AP` buff
    pub inspiring_presence: u8,
    pub inspiring_ap_bonus: i8,
    pub unstoppable_stacks: u8,
    pub unstoppable_gaining: u8,
    // Gen 88 Round 5.3: Bag-bomb subtype mask, Command Link -> Frenzy rollout state, and #81 body-part blunt injury pool
    pub bag_bomb_mask: u8,
    /// Bombs an assassin can still make up (`ai_throw_bomb`).
    pub bombs_up_sleeve: u8,
    /// Blows struck at it since its last turn (`getAttackedCount`, which counts the men).
    pub struck_at: u8,
    /// The round it last rallied the others; once is enough.
    pub rallied_round: u16,
    /// The round it last stayed with the archers.
    pub ward_round: u16,
    pub sling_bomb_mask: u8,
    pub frenzy_stacks: u8,
    pub cmd_link_count: u8,
    pub cmd_owner_count: u8,
    pub flaws_commander: bool,
    pub fangs_eligible: bool,
    pub fangs_ready: bool,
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
    pub bag_nets: u8,
    pub net_trophy: bool,
    pub crossbow_mastery_known: bool,
    pub bag_bomb_light_mask: u8,
    pub faf_spent: u8,
    pub faf_req_recover: u8,
    pub offhand_train_spent: u8,
    pub trip_artist_spent: u8,
    pub root_trip_reach_bonus: i8,
    pub root_offhand_train_disc_mask: u32,
    pub slot_base_ap: [i8; MAX_SKILL_SLOTS],
    pub slot_wep_meta: [u16; MAX_SKILL_SLOTS],
    /// Hit chance a melee skill of range 2 gains or loses against an adjacent target, or a ranged one per tile
    /// beyond its minimum range (`DIST_UNKNOWN` = not quoted).
    pub slot_dist: [i8; MAX_SKILL_SLOTS],
    pub skill_fat_add: i8,
    pub slot_fat_add: [i8; MAX_SKILL_SLOTS],
    /// Unrounded pre-Worn-Down multiplicative fatigue cost per live skill slot (`< 0.0` = absent -> legacy fallback).
    pub slot_fat_raw: [f32; MAX_SKILL_SLOTS],
    /// Sum of abs(head + body armor StaminaModifier) for `pale_heavy_stomp` (`-1` = absent -> max-armor estimate).
    pub armor_weight: i16,
    pub deep_cuts_target_uid: i16,
    pub last_rot_partner_uid: i16,
    pub rot_rescued_round: u16,
    pub deep_cuts_last_seq: u32,
    pub deep_cuts_hit_mask: u64,
    pub sin_root_adj: i8,
    pub retribution_stacks: u8,
    pub root_retrib_stacks: u8,
    pub retrib_last_seq: u32,
    pub retrib_atk_mask: u64,
    pub wtd_last_seq: u32,
    pub wtd_hit_mask: u64,
    pub root_fat_effect: f32,
    pub mauler_last_seq: u32,
    pub mauler_hit_mask: u64,
    pub cut_inj_avail: u8,
    pub dismantled_head: u8,
    pub dismantled_body: u8,
    pub dismantle_last_seq: u32,
    pub dismantle_hit_mask: u64,
    pub cmd_share_used: u8,
    // Gen 88 Round 6.2: Differentiated living & undead pet spawn profile (template + live `petStats`)
    pub pet_profile: PetSpawnProfile,
    // Gen 88 Round 6.2: `perk.bgp_gods_gaze` rollout-gained move stacks & pending next-hit stun charges
    pub gods_gaze_new_move_stacks: u8,
    pub gods_gaze_stun_charges: u8,
    /// Per-unit undead fatigue rule (`0` = default `!is_undead() || is_pale_ghost()`, `1` = uses fatigue, `2` = exempt).
    pub undead_fatigue_rule: u8,
    /// Per-actor remaining free summon charges (`has_actor_summon_free != 0` overrides legacy battle-wide pool).
    pub skel_free: u8,
    pub zombie_free: u8,
    pub has_actor_summon_free: u8,
    /// Effective radius of `effects.pale_crusader_aura_t4` (`0` = none, `6`/`7` High Priest, `99` Cardinal):
    /// suppresses enemy undead healing / armor regen by -35% (`round(amount * 0.65).max(1)`).
    /// Placed before `ngm_pulse_round: u16` so it occupies existing padding with 0-byte struct growth.
    pub crusader_t4_aura_radius: u8,
    /// Round in which `perk.bgp_necro_grandmaster` last triggered its once-per-round 4-tile Necro Surge (`0` = never).
    pub ngm_pulse_round: u16,
    // Round 14 (#149-#163): Scourge Formation, Jade Leader, Jade Undying/Soulbind, Marrow Paste, Crusader & Relic state
    /// Currently baked Scourge Formation neighbor count in `msk`/`mdef` (melee) or `rsk` (archer) and `r1_*_unbaked`.
    /// Initialized from root `sfN` for one-time unbaking, reset to `0`, then maintained by `refresh_dynamic_auras()`.
    pub sf_applied_n: u8,
    /// Jade Leader aura type (`0`=none, `1`=Echo, `2`=Reflux, `3`=Doom).
    pub jade_leader_type: u8,
    /// Whether Jade Leader `+4 MSk/+4 RSk/+3 MDef` is currently baked into `msk`/`rsk`/`mdef` and `r1_*_unbaked`.
    pub jade_aura_applied: bool,
    /// Remaining turns on `effects.pale_shot_mark` (`m.Turns`, Corpse Shot refreshes to `2`).
    pub doom_mark_turns: i8,
    /// Jade Shell state (`0`=absent, `1`=unspent, `2`=spent).
    pub jade_shell_state: u8,
    /// Jade Undying state (`0`=absent, `1`=unspent, `2`=spent).
    pub jade_undying_state: u8,
    /// Pale Shackle / Soulbind state (`0`=absent, `1`=unspent, `2`=spent).
    pub shackle_state: u8,
    /// Remaining turns on `effects.pale_jade_guard` (`×0.50` incoming dmg; 2-turn merged ward survives first turn-end).
    pub jade_guard_turns: i8,
    /// Marrow Paste cleanseable DoT bitmask (`MP_DOT_BLEED | MP_DOT_ACID | MP_DOT_BURN`).
    pub mp_dot_mask: u8,
    /// Per-skill Crusader cooldown counters (decremented at script callback timing).
    pub crus_sanctify_cd: u8,
    pub crus_mercy_cd: u8,
    pub crus_redemption_cd: u8,
    pub crus_redemption_uses: u8,
    pub crus_blessing_cd: u8,
    pub crus_inspiration_uses: u8,
    pub crus_cleanse_cd: u8,
    pub crus_flagellate_cd: u8,
    pub crus_indict_uses: u8,
    pub crus_indict_last_round: i16,
    /// Crusader Wrath stacks (`0..=holy_wrath_max`); `holy_wrath_known` distinguishes explicit `0` from legacy omission.
    pub holy_wrath: u8,
    pub holy_wrath_max: u8,
    pub holy_wrath_known: bool,
    /// Armor damage and initiative a wrath stack gives, and the stacks already in the live numbers.
    pub wrath_armor: f32,
    pub wrath_init: f32,
    pub wrath_root: u8,
    /// Active Crusader buff/debuff/burn remaining turns (all decrement at `onTurnEnd`).
    pub crus_sanctified_turns: i8,
    pub crus_light_shield_turns: i8,
    pub crus_baptism_burn_turns: i8,
    pub crus_blessed_turns: i8,
    /// `effects.pale_crusader_blessed` `MeleeBonus` (`15` or `20`; keep `max` on refresh).
    pub crus_blessed_msk_bonus: u8,
    pub crus_prayer_turns: i8,
    pub crus_zeal_turns: i8,
    pub crus_fervor_turns: i8,
    pub crus_indicted_turns: i8,
    /// Remaining turns on `effects.rf_dazed` (cleansed by mercy/blessing/cleanse_ally, NOT matched by Judgement Coat).
    pub rf_dazed_turns: i8,
    /// Whether Radiant Scepter `+6 Bravery` aura is currently baked into `brav`.
    pub rad_scep_aura_applied: bool,
    /// Depth-0 guard set when the root actor's turn had already started (`turnStarted == 1`),
    /// preventing Cardinal Vestment / Radiant Scepter turn-start effects from double-firing.
    pub root_turn_started_guard: bool,
    pub soul: SoulState,
    pub talents: TalentState,
    /// Current physical collision mass and the value after changing riding state.
    pub mass: i16,
    pub alternate_mass: i16,
    pub mount: MountState,
    pub lance: Lance,
    pub spare: SpareWeapon,
    /// Round in which the scripted rider last changed weapons (`AI.LanceSwitchRound`).
    pub swapped_round: u16,
    /// `StaminaMult`.
    pub stam_mult: f32,
    /// `Stamina` before that factor; `fat_max` is their product.
    pub stamina: f32,
    /// `MoraleEffectMult`: how much the difficulty of a morale check counts.
    pub morale_effect: f32,
    /// `RerollMoraleChance` without the T4 crusader aura.
    pub morale_reroll: u8,
    pub hide: Hide,
    /// `DamageReceivedFireMult`.
    pub recv_fire: f32,
    /// Extra resolve against mental attacks, without the T3 prayer aura.
    pub mental_brav: i16,
    /// Radius of `effects.pale_crusader_aura_t3` (0 = none); the T4 source is `crusader_t4_aura_radius`.
    pub crusader_t3_aura_radius: u8,
    /// Tier of the crusader aura now covering this actor (0, 3 or 4).
    pub crusader_aura_tier: u8,
    /// `effects.pale_crusader_aura_receiver` is present, so the aura can act.
    pub crusader_aura_rx: bool,
    pub beast: BeastState,
    pub ally_role: AllyRole,
    /// Root-baked `effects.rf_inspired_by_champion` Bravery difference (`champBrv`).
    pub champ_brav_baked: f32,
    /// Root-baked `effects.druid_beast_aura` `+10 Bravery` (`druidAuraOn`).
    pub druid_aura_baked: bool,
    /// `perk.pale_davkul_abyssal_resonance` source `[radius, target_brav, target_mdef]`.
    pub dav_res_src: [i16; 3],
    /// Currently applied `effects.pale_davkul_resonance_aura` `[bonus_brav, bonus_mdef]`.
    pub dav_res_applied: [i16; 2],
    /// `perk.rf_kingfisher`: `-1` = unspent, `-2` = spent at snapshot root, `>= 0` = trapped actor uid.
    pub kingfisher_trapped_uid: i8,
}

/// What moves a unit on the company's side that the player does not steer; pets and guests of other kinds have none of these.
#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
#[repr(u8)]
pub enum AllyRole {
    #[default]
    None,
    /// Raised from a corpse (`S.isRaisedFighter`).
    Raised,
    /// Summoned by the necromancer's own spells: keeps to the line until it meets the enemy (`PaleFormationSummon`).
    Formation,
    /// The deployed main pet (`S.isChampionAI`).
    Champion,
}

impl Default for FlatActor {
    fn default() -> Self {
        Self {
            uid: 0,
            side: 0,
            orig_side: 0,
            enemy_contact: super::EnemyContact::Tracked,
            elem: super::ElementState::default(),
            front: Default::default(),
            enemy_reply: false,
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
            r1_init_unbaked: 100.0,
            has_r1_init_unbaked: 0,
            exact_init: false,
            init_mult: 1.0,
            init_rate: 1.0,
            init_loss: 0.0,
            init_order: 0.0,
            brav_mult: 1.0,
            ensnared: false,
            break_free_tries: 0,
            fat_dealt_mult: 1.0,
            fat_struck_mult: 1.0,
            fat_evade_mult: 1.0,
            fat_left_mult: 1.0,
            vessel_kind: 2,
            vessel_tier: -1,
            flee_rounds: 0,
            zoc_pass: false,
            uc_form: 0,
            uc_perks: 0,
            uc_mummy_shell: [0, 0],
            uc_rise_charges: 0,
            uc_soul_charges: 0,
            uc_minion_cnt: 0,
            uc_minion_cap: 0,
            uc_attacked_this_turn: 0,
            uc_limit_known: false,
            uc_owner: -1,
            uc_dread_baked: false,
            miasma_mult: 1.0,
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
            dir_factor: 1.0,
            dir_add: 0.0,
            dir_melee_add: 0.0,
            dir_ranged_add: 0.0,
            recv_tot: 1.0,
            recv_reg: 1.0,
            recv_arm: 1.0,
            recv_melee: 1.0,
            recv_ranged: 1.0,
            recv_direct: 1.0,
            body_recv: [1.0; 3],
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
            stood_still: false,
            prior_used_skill: false,
            used_skill: 0,
            wait_spent: 0,
            #[cfg(feature = "decision-trace")]
            wait_trace: Default::default(),
            waited_last_round: 0,
            tier_last_next: false,
            decisive_stacks: 0,
            is_turn_done: 0,
            berserk_spent: 0,
            quick_hands_spent: 0,
            stun_turns: 0,
            disarm_turns: 0,
            distracted_turns: 0,
            daze_turns: 0,
            stagger_turns: 0,
            max_foes: 1,
            no_zoc: false,
            unhorsed: false,
            poison_turns: 0,
            bleed_stacks: 0,
            bleed_turns: 0,
            overwhelm_stacks: 0,
            cut_short: CutShort::No,
            withered_turns: 0,
            chilled_turns: 0,
            fa_stacks: 0,
            kf_turns: 0,
            reach_adv_stacks: 0,
            nine_lives_used: 0,
            will: -1,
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
            weaken_duelist: false,
            weaken_fat_quoted: false,
            weaken_turns: 0,
            weaken_penalty: 0,
            wight_order: false,
            base_reach: 2,
            raw_reach: -1,
            base_stamina: 100,
            tgt_attr: 1.0,
            sh_dmg: 24,
            bone_arm_pool: 0,
            bone_thorns: 0,
            possess_will: 0,
            possessor: -1,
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
            live_step_floor: i8::MIN,
            night_rdef_restore: 0,
            night_vision_spent: false,
            cshot_fat: 20,
            pocket_sand_uses: 0,
            puncture_ap: 4,
            puncture_fat: 20,
            berserk_rage_stacks: 0,
            skill_slots: [SkillSlot::default(); MAX_SKILL_SLOTS],
            n_skill_slots: 0,
            hand_grant: Default::default(),
            bag_grants: Default::default(),
            bag_weapons: [BagWeaponSlot::default(); MAX_BAG_WEAPON_SLOTS],
            n_bag_weapons: 0,
            mv_ap: [2, 3, 4],
            mv_fat: [4, 6, 14],
            mv_by_type: [[0; 2]; 32],
            level_fat_cost: 4,
            level_ap_cost: -1,
            unmoved_by: 0,
            stat_mult: [1.0; 4],
            exact_stats: false,
            live_tiles_moved_at_root: 0,
            live_rider_actions: 0,
            live_qhs_at_root: 0,
            sim_swapped_in_turn: 0,
            bag_net_cost: [-1, -1, -1],
            bag_dis_cost: [-1, -1, -1],
            bag_bomb_costs: [[-1, -1, -1]; 6],
            has_live_bag_bomb_map: 0,
            live_necro_quotes: 0,
            root_necro_fat_sig: 0,
            root_necro_fat_add: 0,
            live_step_tile: -1,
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
            pounce_used_round: 0,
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
            vip_uid: -1,
            vip_radius: 0,
            taste: Taste::default(),
            leaving: false,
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
            en_garde_rebuke: false,
            va_tiles: 0,
            va_root_tiles: 0,
            rattle_last_seq: 0,
            rattle_hit_mask_seq: 0,
            fas_last_seq: 0,
            fas_hit_mask_seq: 0,
            slot_dmg_meta: [0; MAX_SKILL_SLOTS],
            spider_coat_attacks: 0,
            goblin_coat_attacks: 0,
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
            dagger_master: false,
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
            inspiring_presence: 0,
            inspiring_ap_bonus: 0,
            unstoppable_stacks: 0,
            unstoppable_gaining: 0,
            bag_bomb_mask: 0,
            bombs_up_sleeve: 0,
            struck_at: 0,
            rallied_round: 0,
            ward_round: 0,
            sling_bomb_mask: 0,
            frenzy_stacks: 0,
            cmd_link_count: 0,
            cmd_owner_count: 0,
            flaws_commander: false,
            fangs_eligible: false,
            fangs_ready: false,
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
            bag_nets: 0,
            net_trophy: false,
            crossbow_mastery_known: false,
            bag_bomb_light_mask: 0xFF,
            faf_spent: 0,
            faf_req_recover: 0,
            offhand_train_spent: 0,
            trip_artist_spent: 0,
            root_trip_reach_bonus: 0,
            root_offhand_train_disc_mask: 0,
            slot_base_ap: [-1; MAX_SKILL_SLOTS],
            slot_wep_meta: [0; MAX_SKILL_SLOTS],
            slot_dist: [super::DIST_UNKNOWN; MAX_SKILL_SLOTS],
            skill_fat_add: 0,
            slot_fat_add: [0; MAX_SKILL_SLOTS],
            slot_fat_raw: [-1.0; MAX_SKILL_SLOTS],
            armor_weight: -1,
            deep_cuts_target_uid: -1,
            last_rot_partner_uid: -1,
            rot_rescued_round: 0,
            deep_cuts_last_seq: 0,
            deep_cuts_hit_mask: 0,
            sin_root_adj: -1,
            retribution_stacks: 0,
            root_retrib_stacks: 0,
            retrib_last_seq: 0,
            retrib_atk_mask: 0,
            wtd_last_seq: 0,
            wtd_hit_mask: 0,
            root_fat_effect: 1.0,
            mauler_last_seq: 0,
            mauler_hit_mask: 0,
            cut_inj_avail: 0x55,
            dismantled_head: 0,
            dismantled_body: 0,
            dismantle_last_seq: 0,
            dismantle_hit_mask: 0,
            cmd_share_used: 0,
            pet_profile: PetSpawnProfile::default(),
            gods_gaze_new_move_stacks: 0,
            gods_gaze_stun_charges: 0,
            undead_fatigue_rule: 0,
            skel_free: 0,
            zombie_free: 0,
            has_actor_summon_free: 0,
            crusader_t4_aura_radius: 0,
            ngm_pulse_round: 0,
            sf_applied_n: 0,
            jade_leader_type: 0,
            jade_aura_applied: false,
            doom_mark_turns: 0,
            jade_shell_state: 0,
            jade_undying_state: 0,
            shackle_state: 0,
            jade_guard_turns: 0,
            mp_dot_mask: 0,
            crus_sanctify_cd: 0,
            crus_mercy_cd: 0,
            crus_redemption_cd: 0,
            crus_redemption_uses: 3,
            crus_blessing_cd: 0,
            crus_inspiration_uses: 2,
            crus_cleanse_cd: 0,
            crus_flagellate_cd: 0,
            crus_indict_uses: 2,
            crus_indict_last_round: -1,
            holy_wrath: 0,
            holy_wrath_max: 3,
            holy_wrath_known: false,
            wrath_armor: 0.08,
            wrath_init: 4.0,
            wrath_root: 0,
            crus_sanctified_turns: 0,
            crus_light_shield_turns: 0,
            crus_baptism_burn_turns: 0,
            crus_blessed_turns: 0,
            crus_blessed_msk_bonus: 0,
            crus_prayer_turns: 0,
            crus_zeal_turns: 0,
            crus_fervor_turns: 0,
            crus_indicted_turns: 0,
            rf_dazed_turns: 0,
            rad_scep_aura_applied: false,
            root_turn_started_guard: false,
            soul: SoulState::default(),
            talents: TalentState::default(),
            mass: 40,
            alternate_mass: 95,
            mount: MountState::default(),
            lance: Lance::default(),
            spare: SpareWeapon::default(),
            swapped_round: 0,
            stam_mult: 1.0,
            stamina: 100.0,
            morale_effect: 1.0,
            morale_reroll: 0,
            hide: Hide::None,
            recv_fire: 1.0,
            mental_brav: 0,
            crusader_t3_aura_radius: 0,
            crusader_aura_tier: 0,
            crusader_aura_rx: false,
            beast: BeastState::default(),
            ally_role: AllyRole::None,
            champ_brav_baked: 0.0,
            druid_aura_baked: false,
            dav_res_src: [0; 3],
            dav_res_applied: [0; 2],
            flight: FlightState::default(),
            kingfisher_trapped_uid: -1,
        }
    }
}

impl FlatActor {
    /// Effective Necromancy Will (`W = max(0, Bravery - 20)`).
    /// Explicit `will >= 0` (including true `0` when Bravery <= 20) is preserved verbatim;
    /// only sentinel `< 0` (unset) falls back to `(brav - 20).max(0)`.
    #[inline]
    pub fn effective_necro_will(&self) -> i16 {
        if self.will >= 0 {
            self.will
        } else {
            (self.brav - 20).max(0)
        }
    }

    /// Store exact unbaked base initiative (`r1_init_unbaked`) alongside clamped integer `r1_init_base`.
    #[inline]
    pub fn set_init_base(&mut self, v: f32) {
        self.r1_init_unbaked = v;
        self.has_r1_init_unbaked = 1;
        self.r1_init_base = v.round().clamp(-4000.0, 4000.0) as i16;
    }

    /// Apply a permanent/dynamic integer delta to base initiative while preserving `r1_init_unbaked` precision.
    #[inline]
    pub fn add_init_base(&mut self, delta: i16) {
        let next = if self.has_r1_init_unbaked != 0
            && (self.r1_init_base as f32 - self.r1_init_unbaked.round()).abs() < 1.0
        {
            self.r1_init_unbaked + delta as f32
        } else {
            self.r1_init_base as f32 + delta as f32
        };
        self.set_init_base(next);
    }

    /// True when actor carries `mod_undead_curse` `UC_IsDeathless` (`hp == max(1, fat_max - fat)` pool mirror).
    #[inline]
    pub fn can_add_uc_minion(&self) -> bool {
        (!self.uc_limit_known && self.uc_minion_cap == 0) || self.uc_minion_cnt < self.uc_minion_cap
    }

    #[inline]
    pub fn is_uc_deathless(&self) -> bool {
        (self.effects2 & EFF2_UC_DEATHLESS) != 0
    }

    /// True when actor can afford `fat_cost` for an active skill (`<` strict guard for `UC_IsDeathless` so
    /// skills can never self-kill by reaching `fat_max`).
    #[inline]
    pub fn can_afford_skill_fat(&self, fat_cost: i16) -> bool {
        if self.is_uc_deathless() {
            fat_cost <= 0 || self.fat + fat_cost < self.fat_max
        } else {
            !self.uses_fatigue() || self.fat + fat_cost <= self.fat_max
        }
    }

    /// Turns a new negative status of `base` turns stays (`NegativeStatusEffectDuration`).
    pub fn status_turns(&self, base: i8) -> i8 {
        let resilient = self.perks2 & PERK2_RESILIENT != 0 && self.neg_status_dur == 0;
        (base + self.neg_status_dur - i8::from(resilient)).max(1)
    }

    /// `effects.staggered`: until the end of the victim's second turn.
    pub fn stagger(&mut self) {
        self.stagger_turns = self.stagger_turns.max(self.status_turns(2));
        self.effects |= EFF_STAGGERED;
    }

    /// Deduct active skill fatigue cost and keep `UC_IsDeathless` mirrored HP in sync.
    #[inline]
    pub fn spend_skill_fat(&mut self, fat_cost: i16) {
        if self.is_uc_deathless() {
            if fat_cost > 0 {
                self.fat = (self.fat + fat_cost).min(self.fat_max);
                if self.hp > 0 {
                    self.hp = (self.fat_max - self.fat).max(1);
                }
            }
        } else if self.uses_fatigue() && fat_cost > 0 {
            self.fat = (self.fat + fat_cost).min(self.fat_max);
        }
    }

    /// Apply HP damage while mirroring fatigue pool on `UC_IsDeathless` (never resurrects `hp <= 0` back to 1).
    #[inline]
    pub fn apply_hp_damage_uc_aware(&mut self, dmg: i16) {
        if dmg <= 0 || self.talents.frenzy_until > 0 {
            return;
        }
        self.hp = (self.hp - dmg).max(0);
        if self.is_uc_deathless() {
            self.fat = (self.fat + dmg).min(self.fat_max);
            if self.hp > 0 {
                self.hp = (self.fat_max - self.fat).max(1);
            }
        }
    }

    /// Heal HP (or restore fatigue pool on `UC_IsDeathless`) for living actors only (`hp > 0`).
    #[inline]
    pub fn pay_shock(&mut self) {
        if self.alive() && self.elem.count(super::THUNDER)>0 {
            self.fat=(self.fat+2).min(self.fat_max);
            if self.is_uc_deathless() && self.hp>0 { self.hp=(self.fat_max-self.fat).max(1); }
        }
    }

    /// For stand-alone actions without an on_non_free_skill_executed callback.
    pub fn pay_action_fatigue(&mut self, fatigue:i16) {
        self.spend_skill_fat(fatigue);
        self.pay_shock();
    }

    #[inline]
    pub fn heal_hp_uc_aware(&mut self, heal: i16) {
        let heal = if self.elem.enabled() {
            self.elem.heal(heal.min((self.hp_max-self.hp).max(0)))
        } else {heal};
        if heal <= 0 || self.hp <= 0 {
            return;
        }
        if self.is_uc_deathless() {
            self.fat = (self.fat - heal).max(0);
            self.hp = (self.fat_max - self.fat).max(1);
        } else {
            self.hp = (self.hp + heal).min(self.hp_max);
        }
    }

    /// Set `UC_IsDeathless` fatigue/HP pool to a target remaining fraction (`pct` in `0.0..=1.0`,
    /// e.g. `0.50` for Nine Lives / Bone Pile revive, `0.0` for entering Bone Pile).
    #[inline]
    pub fn set_uc_pool_pct(&mut self, pct: f32) {
        let p = pct.clamp(0.0, 1.0);
        let target_fat = ((self.fat_max as f32) * (1.0 - p)).round().clamp(0.0, self.fat_max as f32) as i16;
        self.fat = target_fat;
        self.hp = (self.fat_max - self.fat).max(1);
    }

    /// True when UC Mummy virtual wraps cover the given body part (unarmored slot).
    #[inline]
    pub fn is_uc_mummy_part_covered(&self, is_head: bool) -> bool {
        if !self.is_uc_deathless() || self.uc_form != 2 {
            return false;
        }
        if is_head {
            self.head_arm_max <= 1 && self.head_arm <= 0
        } else {
            self.body_arm_max <= 1 && self.body_arm <= 0
        }
    }

    /// Current total UC Mummy virtual wraps armor on uncovered parts (counted by Battle Forged).
    #[inline]
    pub fn uc_mummy_wraps_armor(&self) -> i32 {
        if !self.is_uc_deathless() || self.uc_form != 2 {
            return 0;
        }
        let mut sum = 0i32;
        if self.is_uc_mummy_part_covered(false) {
            sum += self.uc_mummy_shell[0].max(0) as i32;
        }
        if self.is_uc_mummy_part_covered(true) {
            sum += self.uc_mummy_shell[1].max(0) as i32;
        }
        sum
    }

    /// True when Funeral Shrouds wraps are completely intact (at least one part covered and all covered parts full).
    #[inline]
    pub fn uc_mummy_wraps_intact(&self) -> bool {
        if !self.is_uc_deathless() || self.uc_form != 2 {
            return false;
        }
        let mut any = false;
        if self.is_uc_mummy_part_covered(false) {
            any = true;
            if self.uc_mummy_shell[0] < 320 {
                return false;
            }
        }
        if self.is_uc_mummy_part_covered(true) {
            any = true;
            if self.uc_mummy_shell[1] < 300 {
                return false;
            }
        }
        any
    }

    /// Restore UC Mummy virtual wraps (`[320, 300]`) by `pct` of each part's max shell.
    #[inline]
    pub fn restore_uc_mummy_shell(&mut self, pct: f32) {
        if !self.is_uc_deathless() || self.uc_form != 2 || pct <= 0.0 {
            return;
        }
        let b_add = (320.0 * pct).round() as i16;
        let h_add = (300.0 * pct).round() as i16;
        self.uc_mummy_shell[0] = (self.uc_mummy_shell[0] + b_add).min(320);
        self.uc_mummy_shell[1] = (self.uc_mummy_shell[1] + h_add).min(300);
    }
}

// ---- Gen 88 Round 6.2: Differentiated Living & Undead Pet Spawn Templates & Live `petStats` ----
pub const PFLAG_UNDEAD: u32 = 1 << 0;
pub const PFLAG_SKELETON: u32 = 1 << 1;
pub const PFLAG_ZOMBIE: u32 = 1 << 2;
pub const PFLAG_LICH: u32 = 1 << 3;
pub const PFLAG_BEAST: u32 = 1 << 4;
pub const PFLAG_GOBLIN: u32 = 1 << 5;
pub const PFLAG_RANGED: u32 = 1 << 6;
pub const PFLAG_2H: u32 = 1 << 7;
pub const PFLAG_CONFIDENT: u32 = 1 << 8;
pub const PFLAG_PATHFINDER: u32 = 1 << 9;
pub const PFLAG_STEEL_BROW: u32 = 1 << 10;
pub const PFLAG_FEARSOME: u32 = 1 << 11;
pub const PFLAG_BATTLE_FORGED: u32 = 1 << 12;
pub const PFLAG_NIMBLE: u32 = 1 << 13;
pub const PFLAG_UNDERDOG: u32 = 1 << 14;
pub const PFLAG_NINE_LIVES: u32 = 1 << 15;
pub const PFLAG_VAMPIRE: u32 = 1 << 16;
pub const PFLAG_GHOST: u32 = 1 << 17;
pub const PFLAG_IMM_STUN: u32 = 1 << 18;
pub const PFLAG_IMM_KB: u32 = 1 << 19;
pub const PFLAG_NECRO_MINION: u32 = 1 << 20;
pub const PFLAG_UNDYING_FLESH: u32 = 1 << 21;
pub const PFLAG_UNLIFE: u32 = 1 << 22;
pub const PFLAG_PLAGUE: u32 = 1 << 23;
pub const PFLAG_ROT_STENCH: u32 = 1 << 24;
pub const PFLAG_SOUL_SIPHON: u32 = 1 << 25;
pub const PFLAG_UNHOLD_REGEN: u32 = 1 << 26;
pub const PFLAG_LINDWURM: u32 = 1 << 27;
pub const PFLAG_SHIELD_EXP: u32 = 1 << 28;
pub const PFLAG_DODGE: u32 = 1 << 29;
pub const PFLAG_NECRO_REGEN: u32 = 1 << 30;
// Gen 91 Block 0: Optional `petStats[20]` secondary bitmask for Swallowed Souls & Tier-2 Jade Shell.
pub const PFLAG2_TROLL_REGEN10: u32 = 1 << 0;
pub const PFLAG2_SCHRAT_RANGED75: u32 = 1 << 1;
pub const PFLAG2_JADE_SHELL: u32 = 1 << 2;
// Gen 92 Step 0.2 (V2.9 f607fc2): Un-deployed Pale coffin Barrow Guard / Medium Skeleton / Lich King use fatigue (rec >= 15).
pub const PFLAG2_USES_FATIGUE: u32 = 1 << 3;

#[repr(u8)]
#[derive(Copy, Clone, Debug, PartialEq, Eq, Default)]
pub enum PetTemplateKind {
    #[default]
    None = 0,
    // Living pets (vanilla / Reforged / Companions mod)
    Wardog = 1,
    ArmoredWardog = 2,
    HeavyWardog = 3,
    Warhound = 4,
    ArmoredWarhound = 5,
    HeavyWarhound = 6,
    Warwolf = 7,
    Direwolf = 8,
    Hyena = 9,
    LivingSpider = 10,
    LivingSerpent = 11,
    LivingGhoul = 12,
    LivingUnhold = 13,
    LivingFrostUnhold = 14,
    LivingSchrat = 15,
    LivingLindwurm = 16,
    // Undead pets (necromancy_companions 62 `bgp_pet_*` types + `companions_rf_hollenhund` + Pale Lich Guard)
    UndeadZombieLight = 17,
    UndeadZombieMedium = 18,
    UndeadZombieElite = 19,
    UndeadZombieOrc = 20,
    UndeadSkeletonLight = 21,
    UndeadSkeletonMedium = 22,
    UndeadSkeletonPolearm = 23,
    UndeadSkeletonHeavy = 24,
    UndeadVampire = 25,
    UndeadHollenhund = 26,
    UndeadFleshGolem = 27,
    UndeadBeastFast = 28,
    UndeadGhoul = 29,
    UndeadUnhold = 30,
    UndeadGoblinMelee = 31,
    UndeadGoblinAmbusher = 32,
    UndeadOrc = 33,
    UndeadLichGuard = 34,
    LivingArmoredFrostUnhold = 35,
    UndeadSchrat = 36,
    UndeadWardog = 37,
    UndeadWarhound = 38,
}

impl PetTemplateKind {
    /// Resolve a pet template from a skill ID (`actives.unleash_*`), accessory ID, entity script path,
    /// or `BGP.NecroPet` short type tag (`bgp_pet_<short>` / `<short>`).
    pub fn from_tag_or_skill(raw: &str) -> Self {
        let s = raw.trim().to_ascii_lowercase();
        if s.is_empty() {
            return Self::None;
        }
        // Normalize common prefixes (`scripts/.../`, `accessory.`, `actives.`)
        let base = s.rsplit('/').next().unwrap_or(&s);
        let base = base
            .strip_prefix("accessory.")
            .or_else(|| base.strip_prefix("actives."))
            .unwrap_or(base);

        // 1. Explicit Pale Lich Guard / Lich King tag
        if base.contains("lich_guard") || base.contains("lich_king") || base == "lich" || base == "skeleton_lich" {
            return Self::UndeadLichGuard;
        }
        // 2. Spectral / undead Hollenhund (`bgp_pet_rf_hollenhund`, `companions_rf_hollenhund`, `rf_hollenhund`)
        if base.contains("hollenhund") {
            return Self::UndeadHollenhund;
        }
        // 3. Explicit BGP NecroPet undead coffin prefixes (`bgp_pet_*`, `bgp_undead_*`, `undead_*`)
        if let Some(rest) = base
            .strip_prefix("bgp_pet_")
            .or_else(|| base.strip_prefix("bgp_undead_"))
            .or_else(|| base.strip_prefix("undead_"))
        {
            return Self::from_undead_short(rest);
        }
        // 4. Direct undead species names without prefix (e.g. `petType: "skeleton_heavy"`, `"zombie_knight"`, `"rf_vampire_lord"`)
        if base.contains("skeleton")
            || base.contains("zombie")
            || base.contains("draugr")
            || base.contains("vampire")
            || base.contains("flesh_golem")
            || base.contains("mummy")
        {
            return Self::from_undead_short(base);
        }
        // 5. Living Companions / Reforged / Vanilla pets
        if base.contains("warhound") || base.contains("hound") {
            if base.contains("heav") {
                return Self::HeavyWarhound;
            } else if base.contains("armor") {
                return Self::ArmoredWarhound;
            }
            return Self::Warhound;
        }
        if base.contains("wardog") || base.contains("dog") {
            if base.contains("heav") {
                return Self::HeavyWardog;
            } else if base.contains("armor") {
                return Self::ArmoredWardog;
            }
            return Self::Wardog;
        }
        if base.contains("warwolf") || base.contains("wolfhound") {
            return Self::Warwolf;
        }
        if base.contains("direwolf") || base.contains("dreadwolf") || base.contains("ne_ghost") || base.contains("wolf") {
            return Self::Direwolf;
        }
        if base.contains("hyena") {
            return Self::Hyena;
        }
        if base.contains("spider") {
            return Self::LivingSpider;
        }
        if base.contains("serpent") || base.contains("snake") {
            return Self::LivingSerpent;
        }
        if base.contains("ghoul") || base.contains("nacho") {
            return Self::LivingGhoul;
        }
        if base.contains("lindwurm") {
            return Self::LivingLindwurm;
        }
        if base.contains("schrat") {
            return Self::LivingSchrat;
        }
        if base.contains("unhold") {
            if base.contains("armor") {
                return Self::LivingArmoredFrostUnhold;
            }
            if base.contains("frost") {
                return Self::LivingFrostUnhold;
            }
            return Self::LivingUnhold;
        }
        if base == "unleash_companion" || base == "companion" {
            return Self::Wardog;
        }
        Self::None
    }

    fn from_undead_short(short: &str) -> Self {
        if short.contains("hollenhund") {
            return Self::UndeadHollenhund;
        }
        if short.contains("warhound") || short.contains("hound") {
            return Self::UndeadWarhound;
        }
        if short.contains("wardog") || short.contains("dog") {
            return Self::UndeadWardog;
        }
        if short.contains("vampire") {
            return Self::UndeadVampire;
        }
        if short.contains("flesh_golem") {
            return Self::UndeadFleshGolem;
        }
        if short.contains("skeleton") || short.contains("mummy") {
            if short.contains("polearm") {
                return Self::UndeadSkeletonPolearm;
            }
            if short.contains("heavy")
                || short.contains("centurion")
                || short.contains("legatus")
                || short.contains("medium_elite")
            {
                return Self::UndeadSkeletonHeavy;
            }
            if short.contains("light") {
                return Self::UndeadSkeletonLight;
            }
            return Self::UndeadSkeletonMedium;
        }
        if short.contains("zombie_orc") {
            return Self::UndeadZombieOrc;
        }
        if short.contains("zombie") || short.contains("draugr") {
            if short.contains("knight") || short.contains("hero") || short.contains("huskarl") {
                return Self::UndeadZombieElite;
            }
            if short.contains("yeoman")
                || short.contains("nomad")
                || short.contains("treasure_hunter")
                || short.contains("warrior")
                || short.contains("shaman")
            {
                return Self::UndeadZombieMedium;
            }
            return Self::UndeadZombieLight;
        }
        if short.contains("goblin") {
            if short.contains("ambusher") {
                return Self::UndeadGoblinAmbusher;
            }
            return Self::UndeadGoblinMelee;
        }
        if short.contains("orc") {
            return Self::UndeadOrc;
        }
        if short.contains("schrat") {
            return Self::UndeadSchrat;
        }
        if short.contains("unhold") {
            return Self::UndeadUnhold;
        }
        if short.contains("ghoul") || short.contains("serpent") {
            return Self::UndeadGhoul;
        }
        if short.contains("wolf")
            || short.contains("hyena")
            || short.contains("spider")
            || short.contains("alp")
        {
            return Self::UndeadBeastFast;
        }
        Self::UndeadZombieLight
    }
}

#[derive(Copy, Clone, Debug, PartialEq, Eq, Default)]
pub struct PetSpawnProfile {
    pub kind: PetTemplateKind,
    pub hp: i16,
    pub hp_max: i16,
    pub body_arm: i16,
    pub head_arm: i16,
    pub ap_max: i8,
    pub fat_max: i16,
    pub msk: i16,
    pub rsk: i16,
    pub mdef: i16,
    pub rdef: i16,
    pub init: i16,
    pub brav: i16,
    pub dmg_min: i16,
    pub dmg_max: i16,
    pub pri_ap: i8,
    pub pri_fat: i8,
    pub pri_max_r: i8,
    pub sh_mdef: i8,
    pub pflags: u32,
    pub pflags2: u32,
    pub fat_rec: i8,
}

impl PetTemplateKind {
    /// Default live per-turn fatigue recovery rate by pet kind (Unholds 30, Schrat 25, Warwolf/Spider/Hyena/Direwolf 20, Wardogs/others 15).
    #[inline]
    pub fn default_fat_rec(self) -> i8 {
        match self {
            Self::LivingUnhold | Self::LivingFrostUnhold | Self::LivingArmoredFrostUnhold | Self::UndeadUnhold => 30,
            Self::LivingSchrat | Self::UndeadSchrat => 25,
            Self::Warwolf | Self::LivingSpider | Self::Hyena | Self::Direwolf | Self::UndeadBeastFast => 20,
            _ => 15,
        }
    }
}

impl PetSpawnProfile {
    #[inline]
    pub fn is_present(&self) -> bool {
        self.hp_max > 0
    }

    pub fn from_kind(kind: PetTemplateKind) -> Self {
        let mut p = Self {
            kind,
            hp: 50,
            hp_max: 50,
            body_arm: 0,
            head_arm: 0,
            ap_max: 12,
            fat_max: 130,
            msk: 50,
            rsk: 0,
            mdef: 20,
            rdef: 25,
            init: 130,
            brav: 40,
            dmg_min: 20,
            dmg_max: 35,
            pri_ap: 5,
            pri_fat: 10,
            pri_max_r: 1,
            sh_mdef: 0,
            pflags: PFLAG_BEAST,
            pflags2: 0,
            fat_rec: kind.default_fat_rec(),
        };
        match kind {
            PetTemplateKind::None => return Self::default(),
            PetTemplateKind::Wardog => {}
            PetTemplateKind::ArmoredWardog => {
                p.body_arm = 40;
                p.fat_max = 125;
                p.init = 125;
            }
            PetTemplateKind::HeavyWardog => {
                p.body_arm = 70;
                p.fat_max = 115;
                p.init = 115;
            }
            PetTemplateKind::Warhound => {
                p.hp = 70; p.hp_max = 70; p.ap_max = 11; p.fat_max = 140; p.msk = 55; p.mdef = 20; p.rdef = 20;
                p.init = 110; p.brav = 50; p.dmg_min = 25; p.dmg_max = 40; p.pri_ap = 5; p.pri_fat = 10;
            }
            PetTemplateKind::ArmoredWarhound => {
                p.hp = 70; p.hp_max = 70; p.ap_max = 11; p.body_arm = 40; p.fat_max = 135; p.msk = 55; p.mdef = 20; p.rdef = 20;
                p.init = 105; p.brav = 50; p.dmg_min = 25; p.dmg_max = 40; p.pri_ap = 5; p.pri_fat = 10;
            }
            PetTemplateKind::HeavyWarhound => {
                p.hp = 70; p.hp_max = 70; p.ap_max = 11; p.body_arm = 70; p.fat_max = 125; p.msk = 55; p.mdef = 20; p.rdef = 20;
                p.init = 95; p.brav = 50; p.dmg_min = 25; p.dmg_max = 40; p.pri_ap = 5; p.pri_fat = 10;
            }
            PetTemplateKind::Warwolf => {
                p.hp = 90; p.hp_max = 90; p.fat_max = 150; p.msk = 65; p.mdef = 25; p.rdef = 25;
                p.init = 135; p.brav = 60; p.dmg_min = 30; p.dmg_max = 50; p.pri_ap = 5; p.pri_fat = 10;
            }
            PetTemplateKind::Direwolf => {
                p.hp = 130; p.hp_max = 130; p.body_arm = 30; p.head_arm = 30; p.fat_max = 180; p.msk = 60; p.mdef = 10; p.rdef = 10;
                p.init = 150; p.brav = 50; p.dmg_min = 30; p.dmg_max = 50; p.pri_ap = 4; p.pri_fat = 6;
                p.pflags = PFLAG_BEAST | PFLAG_PATHFINDER;
            }
            PetTemplateKind::Hyena => {
                p.hp = 120; p.hp_max = 120; p.ap_max = 14; p.fat_max = 180; p.msk = 60; p.mdef = 10; p.rdef = 10;
                p.init = 90; p.brav = 50; p.dmg_min = 25; p.dmg_max = 40; p.pri_ap = 4; p.pri_fat = 8;
                p.pflags = PFLAG_BEAST | PFLAG_PATHFINDER;
            }
            PetTemplateKind::LivingSpider => {
                p.hp = 60; p.hp_max = 60; p.body_arm = 20; p.head_arm = 20; p.ap_max = 11; p.fat_max = 100;
                p.msk = 60; p.mdef = 15; p.rdef = 25; p.init = 150; p.brav = 40; p.dmg_min = 20; p.dmg_max = 30;
                p.pri_ap = 4; p.pri_fat = 8; p.pflags = PFLAG_BEAST | PFLAG_PATHFINDER;
            }
            PetTemplateKind::LivingSerpent => {
                p.hp = 130; p.hp_max = 130; p.body_arm = 40; p.head_arm = 40; p.ap_max = 9; p.fat_max = 180;
                p.msk = 70; p.mdef = 10; p.rdef = 20; p.init = 120; p.brav = 80; p.dmg_min = 40; p.dmg_max = 60;
                p.pri_ap = 4; p.pri_fat = 10; p.pflags = PFLAG_BEAST | PFLAG_PATHFINDER;
            }
            PetTemplateKind::LivingGhoul => {
                p.hp = 135; p.hp_max = 135; p.ap_max = 9; p.fat_max = 120;
                p.msk = 60; p.mdef = 10; p.rdef = 15; p.init = 115; p.brav = 60; p.dmg_min = 25; p.dmg_max = 40;
                p.pri_ap = 4; p.pri_fat = 8; p.pflags = PFLAG_BEAST;
            }
            PetTemplateKind::LivingUnhold => {
                p.hp = 500; p.hp_max = 500; p.ap_max = 9; p.fat_max = 300;
                p.msk = 70; p.mdef = 10; p.rdef = 5; p.init = 80; p.brav = 80; p.dmg_min = 40; p.dmg_max = 80;
                p.pri_ap = 4; p.pri_fat = 15;
                p.pflags = PFLAG_BEAST | PFLAG_2H | PFLAG_UNHOLD_REGEN | PFLAG_IMM_STUN | PFLAG_IMM_KB;
            }
            PetTemplateKind::LivingFrostUnhold => {
                p.hp = 600; p.hp_max = 600; p.body_arm = 0; p.head_arm = 90; p.ap_max = 9; p.fat_max = 400;
                p.msk = 75; p.mdef = 10; p.rdef = 10; p.init = 90; p.brav = 100; p.dmg_min = 45; p.dmg_max = 90;
                p.pri_ap = 4; p.pri_fat = 15;
                p.pflags = PFLAG_BEAST | PFLAG_2H | PFLAG_UNHOLD_REGEN | PFLAG_IMM_STUN | PFLAG_IMM_KB;
            }
            PetTemplateKind::LivingArmoredFrostUnhold => {
                p.hp = 600; p.hp_max = 600; p.body_arm = 190; p.head_arm = 90; p.ap_max = 9; p.fat_max = 400;
                p.msk = 75; p.mdef = 10; p.rdef = 10; p.init = 90; p.brav = 100; p.dmg_min = 45; p.dmg_max = 90;
                p.pri_ap = 4; p.pri_fat = 15;
                p.pflags = PFLAG_BEAST | PFLAG_2H | PFLAG_UNHOLD_REGEN | PFLAG_IMM_STUN | PFLAG_IMM_KB;
            }
            PetTemplateKind::LivingSchrat => {
                p.hp = 600; p.hp_max = 600; p.ap_max = 7; p.fat_max = 400;
                p.msk = 70; p.mdef = 5; p.rdef = 5; p.init = 60; p.brav = 100; p.dmg_min = 60; p.dmg_max = 100;
                p.pri_ap = 4; p.pri_fat = 15; p.pri_max_r = 2;
                p.pflags = PFLAG_BEAST | PFLAG_2H | PFLAG_IMM_STUN | PFLAG_IMM_KB;
            }
            PetTemplateKind::LivingLindwurm => {
                p.hp = 1100; p.hp_max = 1100; p.body_arm = 400; p.head_arm = 200; p.ap_max = 7; p.fat_max = 400;
                p.msk = 75; p.mdef = 10; p.rdef = -5; p.init = 80; p.brav = 180; p.dmg_min = 80; p.dmg_max = 140;
                p.pri_ap = 4; p.pri_fat = 15; p.pri_max_r = 2;
                p.pflags = PFLAG_BEAST | PFLAG_2H | PFLAG_LINDWURM | PFLAG_IMM_STUN | PFLAG_IMM_KB;
            }
            // ---- Undead Pets (`necromancy_companions` 62 `bgp_pet_*` + `rf_hollenhund` + Pale Lich Guard) ----
            PetTemplateKind::UndeadZombieLight => {
                p.hp = 60; p.hp_max = 60; p.body_arm = 55; p.head_arm = 40; p.ap_max = 7; p.fat_max = 100;
                p.msk = 50; p.mdef = 5; p.rdef = 5; p.init = 45; p.brav = 80; p.dmg_min = 25; p.dmg_max = 40;
                p.pri_ap = 4; p.pri_fat = 8;
                p.pflags = PFLAG_UNDEAD | PFLAG_ZOMBIE | PFLAG_FEARSOME | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadZombieMedium => {
                p.hp = 80; p.hp_max = 80; p.body_arm = 115; p.head_arm = 95; p.ap_max = 7; p.fat_max = 115;
                p.msk = 58; p.mdef = 8; p.rdef = 8; p.init = 55; p.brav = 80; p.dmg_min = 35; p.dmg_max = 55;
                p.pri_ap = 4; p.pri_fat = 10; p.sh_mdef = 15;
                p.pflags = PFLAG_UNDEAD | PFLAG_ZOMBIE | PFLAG_FEARSOME | PFLAG_BATTLE_FORGED | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadZombieElite => {
                p.hp = 115; p.hp_max = 115; p.body_arm = 230; p.head_arm = 210; p.ap_max = 7; p.fat_max = 135;
                p.msk = 68; p.mdef = 10; p.rdef = 5; p.init = 60; p.brav = 80; p.dmg_min = 55; p.dmg_max = 80;
                p.pri_ap = 6; p.pri_fat = 15;
                p.pflags = PFLAG_UNDEAD | PFLAG_ZOMBIE | PFLAG_2H | PFLAG_FEARSOME | PFLAG_BATTLE_FORGED | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadZombieOrc => {
                p.hp = 140; p.hp_max = 140; p.body_arm = 220; p.head_arm = 180; p.ap_max = 7; p.fat_max = 160;
                p.msk = 68; p.mdef = 8; p.rdef = 5; p.init = 65; p.brav = 80; p.dmg_min = 55; p.dmg_max = 85;
                p.pri_ap = 4; p.pri_fat = 12;
                p.pflags = PFLAG_UNDEAD | PFLAG_ZOMBIE | PFLAG_2H | PFLAG_FEARSOME | PFLAG_BATTLE_FORGED | PFLAG_IMM_STUN | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadSkeletonLight => {
                p.hp = 45; p.hp_max = 45; p.body_arm = 45; p.head_arm = 35; p.ap_max = 9; p.fat_max = 100;
                p.msk = 55; p.mdef = 5; p.rdef = 5; p.init = 75; p.brav = 99; p.dmg_min = 25; p.dmg_max = 35;
                p.pri_ap = 4; p.pri_fat = 8; p.sh_mdef = 15;
                p.pflags = PFLAG_UNDEAD | PFLAG_SKELETON | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadSkeletonMedium => {
                p.hp = 55; p.hp_max = 55; p.body_arm = 115; p.head_arm = 115; p.ap_max = 9; p.fat_max = 100;
                p.msk = 62; p.mdef = 10; p.rdef = 10; p.init = 80; p.brav = 99; p.dmg_min = 32; p.dmg_max = 45;
                p.pri_ap = 4; p.pri_fat = 10; p.sh_mdef = 18;
                p.pflags = PFLAG_UNDEAD | PFLAG_SKELETON | PFLAG_BATTLE_FORGED | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadSkeletonPolearm => {
                p.hp = 65; p.hp_max = 65; p.body_arm = 150; p.head_arm = 140; p.ap_max = 9; p.fat_max = 100;
                p.msk = 70; p.mdef = 8; p.rdef = 5; p.init = 75; p.brav = 99; p.dmg_min = 55; p.dmg_max = 75;
                p.pri_ap = 5; p.pri_fat = 12; p.pri_max_r = 2;
                p.pflags = PFLAG_UNDEAD | PFLAG_SKELETON | PFLAG_2H | PFLAG_FEARSOME | PFLAG_BATTLE_FORGED | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadSkeletonHeavy => {
                p.hp = 80; p.hp_max = 80; p.body_arm = 210; p.head_arm = 190; p.ap_max = 9; p.fat_max = 100;
                p.msk = 75; p.mdef = 15; p.rdef = 10; p.init = 75; p.brav = 99; p.dmg_min = 45; p.dmg_max = 65;
                p.pri_ap = 4; p.pri_fat = 10; p.sh_mdef = 20;
                p.pflags = PFLAG_UNDEAD | PFLAG_SKELETON | PFLAG_FEARSOME | PFLAG_BATTLE_FORGED | PFLAG_SHIELD_EXP | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadVampire => {
                p.hp = 90; p.hp_max = 90; p.body_arm = 60; p.head_arm = 45; p.ap_max = 9; p.fat_max = 120;
                p.msk = 80; p.mdef = 24; p.rdef = 15; p.init = 120; p.brav = 99; p.dmg_min = 45; p.dmg_max = 70;
                p.pri_ap = 4; p.pri_fat = 10;
                p.pflags = PFLAG_UNDEAD | PFLAG_VAMPIRE | PFLAG_NINE_LIVES | PFLAG_FEARSOME | PFLAG_PATHFINDER | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadHollenhund => {
                p.hp = 65; p.hp_max = 65; p.ap_max = 12; p.fat_max = 140;
                p.msk = 68; p.mdef = 25; p.rdef = 250; p.init = 135; p.brav = 99; p.dmg_min = 28; p.dmg_max = 42;
                p.pri_ap = 3; p.pri_fat = 6;
                p.pflags = PFLAG_UNDEAD | PFLAG_SKELETON | PFLAG_BEAST | PFLAG_GHOST | PFLAG_PATHFINDER | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadFleshGolem => {
                p.hp = 180; p.hp_max = 180; p.body_arm = 130; p.head_arm = 110; p.ap_max = 9; p.fat_max = 160;
                p.msk = 66; p.mdef = 8; p.rdef = 5; p.init = 65; p.brav = 99; p.dmg_min = 50; p.dmg_max = 80;
                p.pri_ap = 4; p.pri_fat = 14;
                p.pflags = PFLAG_UNDEAD | PFLAG_ZOMBIE | PFLAG_2H | PFLAG_FEARSOME | PFLAG_BATTLE_FORGED | PFLAG_IMM_STUN | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadBeastFast => {
                p.hp = 78; p.hp_max = 78; p.ap_max = 12; p.fat_max = 160;
                p.msk = 62; p.mdef = 14; p.rdef = 14; p.init = 140; p.brav = 80; p.dmg_min = 28; p.dmg_max = 46;
                p.pri_ap = 4; p.pri_fat = 8;
                p.pflags = PFLAG_UNDEAD | PFLAG_BEAST | PFLAG_PATHFINDER | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadGhoul => {
                p.hp = 95; p.hp_max = 95; p.body_arm = 20; p.head_arm = 20; p.ap_max = 9; p.fat_max = 140;
                p.msk = 64; p.mdef = 12; p.rdef = 15; p.init = 115; p.brav = 80; p.dmg_min = 30; p.dmg_max = 50;
                p.pri_ap = 4; p.pri_fat = 8;
                p.pflags = PFLAG_UNDEAD | PFLAG_BEAST | PFLAG_PATHFINDER | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadUnhold => {
                p.hp = 330; p.hp_max = 330; p.body_arm = 150; p.head_arm = 80; p.ap_max = 9; p.fat_max = 300;
                p.msk = 72; p.mdef = 10; p.rdef = 8; p.init = 85; p.brav = 99; p.dmg_min = 45; p.dmg_max = 85;
                p.pri_ap = 4; p.pri_fat = 15;
                p.pflags = PFLAG_UNDEAD | PFLAG_BEAST | PFLAG_2H | PFLAG_IMM_STUN | PFLAG_IMM_KB | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadSchrat => {
                p.hp = 330; p.hp_max = 330; p.body_arm = 0; p.head_arm = 0; p.ap_max = 7; p.fat_max = 300;
                p.msk = 70; p.mdef = 5; p.rdef = 5; p.init = 60; p.brav = 99; p.dmg_min = 45; p.dmg_max = 85;
                p.pri_ap = 4; p.pri_fat = 15; p.pri_max_r = 2;
                p.pflags = PFLAG_UNDEAD | PFLAG_BEAST | PFLAG_2H | PFLAG_IMM_STUN | PFLAG_IMM_KB | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadGoblinMelee => {
                p.hp = 42; p.hp_max = 42; p.body_arm = 75; p.head_arm = 65; p.ap_max = 9; p.fat_max = 110;
                p.msk = 64; p.mdef = 16; p.rdef = 18; p.init = 115; p.brav = 70; p.dmg_min = 28; p.dmg_max = 42;
                p.pri_ap = 4; p.pri_fat = 8;
                p.pflags = PFLAG_UNDEAD | PFLAG_GOBLIN | PFLAG_PATHFINDER | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadGoblinAmbusher => {
                p.hp = 36; p.hp_max = 36; p.body_arm = 45; p.head_arm = 35; p.ap_max = 9; p.fat_max = 105;
                p.msk = 50; p.rsk = 66; p.mdef = 10; p.rdef = 22; p.init = 115; p.brav = 65; p.dmg_min = 25; p.dmg_max = 45;
                p.pri_ap = 4; p.pri_fat = 10; p.pri_max_r = 6;
                p.pflags = PFLAG_UNDEAD | PFLAG_GOBLIN | PFLAG_RANGED | PFLAG_PATHFINDER | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadOrc => {
                p.hp = 135; p.hp_max = 135; p.body_arm = 200; p.head_arm = 170; p.ap_max = 9; p.fat_max = 175;
                p.msk = 68; p.mdef = 10; p.rdef = 6; p.init = 80; p.brav = 85; p.dmg_min = 48; p.dmg_max = 80;
                p.pri_ap = 4; p.pri_fat = 12;
                p.pflags = PFLAG_UNDEAD | PFLAG_2H | PFLAG_BATTLE_FORGED | PFLAG_IMM_STUN | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadLichGuard => {
                p.hp = 175; p.hp_max = 175; p.body_arm = 260; p.head_arm = 240; p.ap_max = 9; p.fat_max = 140;
                p.fat_rec = 15;
                p.msk = 80; p.mdef = 20; p.rdef = 18; p.init = 90; p.brav = 99; p.dmg_min = 45; p.dmg_max = 65;
                p.pri_ap = 4; p.pri_fat = 10; p.sh_mdef = 20;
                p.pflags = PFLAG_UNDEAD | PFLAG_SKELETON | PFLAG_LICH | PFLAG_BATTLE_FORGED | PFLAG_UNDERDOG | PFLAG_SHIELD_EXP | PFLAG_NECRO_MINION;
                p.pflags2 |= PFLAG2_USES_FATIGUE;
            }
            PetTemplateKind::UndeadWardog => {
                p.hp = 50; p.hp_max = 50; p.ap_max = 12; p.fat_max = 130; p.fat_rec = 15;
                p.msk = 55; p.mdef = 25; p.rdef = 30; p.init = 130; p.brav = 50;
                p.dmg_min = 20; p.dmg_max = 35; p.pri_ap = 5; p.pri_fat = 10;
                p.pflags = PFLAG_UNDEAD | PFLAG_BEAST | PFLAG_NECRO_MINION;
            }
            PetTemplateKind::UndeadWarhound => {
                p.hp = 70; p.hp_max = 70; p.ap_max = 11; p.fat_max = 140; p.fat_rec = 15;
                p.msk = 60; p.mdef = 20; p.rdef = 20; p.init = 110; p.brav = 60;
                p.dmg_min = 25; p.dmg_max = 40; p.pri_ap = 5; p.pri_fat = 10;
                p.pflags = PFLAG_UNDEAD | PFLAG_BEAST | PFLAG_NECRO_MINION;
            }
        }
        p
    }

    /// Build a fallback template adjusted for the owner's Necromancer minion perks (Flesh of Iron armor, Regen)
    /// when live `"petStats"` was not provided by the client.
    pub fn from_kind_and_owner(kind: PetTemplateKind, owner: &FlatActor) -> Self {
        let mut p = Self::from_kind(kind);
        if !p.is_present() {
            return p;
        }
        if (p.pflags & PFLAG_UNDEAD) != 0 && (p.pflags & PFLAG_NECRO_MINION) != 0 {
            if (owner.perks & PERK_FLESH_OF_IRON) != 0 {
                let w = owner.effective_necro_will();
                let bonus = 20 + (w / 4);
                p.head_arm = p.head_arm.saturating_add(bonus);
                p.body_arm = p.body_arm.saturating_add(bonus);
            }
            if (owner.perks2 & PERK2_NECRO_REGEN) != 0 {
                p.pflags |= PFLAG_NECRO_REGEN;
            }
            if matches!(
                kind,
                PetTemplateKind::UndeadLichGuard
                    | PetTemplateKind::UndeadSkeletonLight
                    | PetTemplateKind::UndeadSkeletonMedium
            ) && (owner.is_pale_chief()
                || owner.is_pale_necro_handler()
                || (owner.effects2 & EFF2_PALE_UD) != 0)
            {
                p.pflags2 |= PFLAG2_USES_FATIGUE;
                p.fat_rec = p.fat_rec.max(15);
            }
        }
        p
    }

    /// Priority score (`78..=93`) for `UNLEASH_PET_KIND` root candidate sorting based on pet combat power.
    #[inline]
    pub fn combat_power_prio(&self) -> i16 {
        if !self.is_present() {
            return 84;
        }
        let eff_hp = (self.hp.max(1) as f32) + ((self.body_arm.max(0) + self.head_arm.max(0)) as f32) * 0.45;
        let avg_dmg = ((self.dmg_min.max(1) + self.dmg_max.max(1)) as f32) * 0.5;
        let swings = (self.ap_max.max(4) as f32) / (self.pri_ap.max(2) as f32);
        let power = eff_hp * 0.14 + avg_dmg * swings * 0.35 + (self.sh_mdef.max(0) as f32) * 0.6;
        let bonus = ((power - 35.0) * 0.12).clamp(0.0, 15.0) as i16;
        (78 + bonus).clamp(78, 93)
    }
}

#[derive(Copy, Clone, Debug, Default, PartialEq)]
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
    pub malaise: bool,
    pub numb_turns: u8,
    pub followers: u16,
    pub wight_adjacency_at_capture: u8,
    pub oath_champ: bool,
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
            (GHOST_PHYSICAL_RESIST, field("gPhys") != 0),
        ].into_iter().fold(0, |mask, (bit, enabled)| mask | if enabled { bit } else { 0 });
        Self {
            traits,
            ward: field("gWard").clamp(0, 9) as u8,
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
            malaise: field("gMalaise") != 0,
            numb_turns: field("gNumb").clamp(0, 20) as u8,
            followers: field("flwFlags").clamp(0, 1023) as u16,
            wight_adjacency_at_capture: 0,
            oath_champ: v["paleOathChamp"].as_bool().unwrap_or(false),
        }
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

    /// Initialize `POS_SWAMP_ROOT_BAKED` / `POS_SWAMP_IMMUNE` from root tile + optional live tags (`inSwp`, `immSwp`).
    #[inline]
    pub fn init_swamp_state(&mut self, on_swamp_tile: bool, opt_in_swp: Option<bool>, opt_imm_swp: Option<bool>) {
        self.pos_buff_state &= !(POS_SWAMP_ROOT_BAKED | POS_SWAMP_IMMUNE);
        if opt_in_swp == Some(true) {
            self.pos_buff_state |= POS_SWAMP_ROOT_BAKED;
            return;
        }
        let inferred_imm = opt_imm_swp.unwrap_or(false)
            || (on_swamp_tile && opt_in_swp == Some(false));
        if inferred_imm {
            self.pos_buff_state |= POS_SWAMP_IMMUNE;
        } else if opt_in_swp.is_none() && on_swamp_tile {
            self.pos_buff_state |= POS_SWAMP_ROOT_BAKED;
        }
    }

    pub(super) fn parse_pale_combat(&mut self, v: &Value, is_ghost: bool) {
        self.pale = PaleCombatState::from_json(v);
        self.soul = SoulState::from_json(v);
        self.talents = TalentState::from_json(v);
        self.crusader_t3_aura_radius = v["crusAura3"].as_u64().unwrap_or(0).min(99) as u8;
        self.crusader_aura_rx = v["crusAuraT"].is_number();
        self.crusader_aura_tier = v["crusAuraT"].as_u64().unwrap_or(0).min(4) as u8;
        if is_ghost || v["pGhost"].as_i64() == Some(1) {
            self.pale.traits |= GHOST_PHYSICAL_RESIST;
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

    #[inline]
    pub fn alive_on_map(&self) -> bool {
        self.alive() && self.tile >= 0 && !self.is_swallowed()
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

    // ---- Round 14 (#149-#163): Shared eligibility, aura, relic, and exact narrow cleanse helpers ----

    #[inline]
    pub fn is_pale_undead_actor(&self) -> bool {
        (self.effects2 & EFF2_PALE_UD) != 0
    }

    #[inline]
    pub fn is_pale_perm_undead(&self) -> bool {
        (self.effects2 & EFF2_PALE_PERM_UD) != 0
    }

    #[inline]
    pub fn is_pale_chief(&self) -> bool {
        if (self.effects2 & EFF2_PALE_CHIEF_KNOWN) != 0 {
            (self.effects2 & EFF2_PALE_CHIEF) != 0
        } else {
            self.is_chief()
        }
    }

    #[inline]
    pub fn is_pale_necro_handler(&self) -> bool {
        (self.effects2 & EFF2_PALE_NECRO_HANDLER) != 0
    }

    #[inline]
    pub fn is_pale_exclusive_champion(&self) -> bool {
        (self.effects2 & EFF2_PALE_EXCLUSIVE_CHAMP) != 0
    }

    #[inline]
    pub fn has_leader_echo(&self) -> bool {
        (self.effects2 & EFF2_PALE_LEADER_ECHO) != 0
    }

    #[inline]
    pub fn is_crusader_high_priest(&self) -> bool {
        (self.effects2 & EFF2_CRUS_HIGH_PRIEST) != 0
    }

    #[inline]
    pub fn is_crusader_indict_xbow(&self) -> bool {
        (self.effects2 & EFF2_CRUS_INDICT_XBOW) != 0
    }

    #[inline]
    pub fn has_judgement_coat(&self) -> bool {
        (self.effects2 & EFF2_CRUS_JUDGEMENT_COAT) != 0
    }

    #[inline]
    pub fn has_cardinal_vestment(&self) -> bool {
        (self.effects2 & EFF2_CRUS_CARDINAL_VEST) != 0
    }

    #[inline]
    pub fn has_radiant_scepter(&self) -> bool {
        (self.effects2 & EFF2_CRUS_RADIANT_SCEPTER) != 0
    }

    /// Unified Crusader undead-target predicate (`crusader_config.nut:210-229`).
    /// When `isCrusUd` was explicitly provided (`EFF2_CRUS_UD_KNOWN`), returns it verbatim;
    /// otherwise falls back to `is_undead | is_pale_ghost | EFF2_PALE_PERM_UD | EFF2_PALE_EXCLUSIVE_CHAMP`.
    #[inline]
    pub fn is_crusader_undead_target(&self) -> bool {
        if (self.effects2 & EFF2_CRUS_UD_KNOWN) != 0 {
            (self.effects2 & EFF2_CRUS_UD_TARGET) != 0
        } else {
            self.is_undead()
                || self.is_pale_ghost()
                || (self.effects2 & (EFF2_PALE_PERM_UD | EFF2_PALE_EXCLUSIVE_CHAMP)) != 0
        }
    }

    /// Marrow Paste role eligibility (`#152`): living `isPalePermUd || isPaleChmp`.
    /// Legacy fallback (when `isPalePermUd` was omitted) accepts `is_undead() || is_pale_exclusive_champion()`.
    /// Never accepts generic `EFF_CHAMPION` / `pale.oath_champ` alone.
    #[inline]
    pub fn is_marrow_paste_target_eligible(&self) -> bool {
        if !self.alive() {
            return false;
        }
        if (self.effects2 & EFF2_PALE_PERM_UD_KNOWN) != 0 {
            (self.effects2 & (EFF2_PALE_PERM_UD | EFF2_PALE_EXCLUSIVE_CHAMP)) != 0
        } else {
            self.is_undead() || (self.effects2 & EFF2_PALE_EXCLUSIVE_CHAMP) != 0
        }
    }

    /// True if actor carries any bleed, acid, or burn status cleansed by Marrow Paste.
    #[inline]
    pub fn has_marrow_paste_dot(&self) -> bool {
        self.mp_dot_mask != 0 || self.bleed_stacks > 0 || self.crus_baptism_burn_turns > 0
    }

    /// Full Marrow Paste recipient gate (`#152`): eligible role AND missing HP OR bleed/acid/burn DoT.
    #[inline]
    pub fn can_receive_marrow_paste(&self) -> bool {
        self.is_marrow_paste_target_eligible() && (self.hp < self.hp_max || self.has_marrow_paste_dot())
    }

    /// Active `effects.pale_crusader_blessed` MeleeSkill bonus (`15` normal, `20` High Priest, `0` inactive).
    #[inline]
    pub fn effective_blessed_msk(&self) -> i16 {
        if self.crus_blessed_turns > 0 {
            if self.crus_blessed_msk_bonus > 0 {
                self.crus_blessed_msk_bonus as i16
            } else {
                15
            }
        } else {
            0
        }
    }

    /// True iff actor meets the Wrath stack & melee-mainhand prerequisite of `holy_smite` (`#161`).
    #[inline]
    pub fn can_use_holy_smite_wrath(&self) -> bool {
        self.holy_wrath >= 2 && !self.is_ranged() && self.pri_is_wep != 0
    }

    /// Exact 10-ID Judgement Coat target predicate (`pale_crusader_judgement_coat.nut:57-81`).
    /// Excludes `effects.rf_dazed`, `effects.web`, `effects.poison`, and `effects.pale_crusader_sanctified`.
    #[inline]
    pub fn is_judgement_coat_target(&self) -> bool {
        self.alive()
            && (self.crus_indicted_turns > 0
                || (self.effects & EFF_CRUS_INDICTED) != 0
                || self.bleed_stacks > 0
                || self.spider_poison_turns > 0
                || (self.effects2 & EFF2_SPIDER_POISON) != 0
                || self.poison_turns > 0
                || (self.effects & EFF_POISONED) != 0
                || self.is_stunned()
                || self.daze_turns > 0
                || (self.effects & EFF_DAZED) != 0
                || (self.effects & EFF_NET) != 0
                || (self.effects & EFF_ROOTED) != 0
                || self.stagger_turns > 0
                || (self.effects & EFF_STAGGERED) != 0
                || self.crus_baptism_burn_turns > 0)
    }

    #[inline]
    fn clear_bleed(&mut self) -> bool {
        let had = self.bleed_stacks > 0
            || self.bleed_turns > 0
            || (self.mp_dot_mask & MP_DOT_BLEED) != 0;
        self.bleed_stacks = 0;
        self.bleed_turns = 0;
        self.bleed_added_this_turn = 0;
        self.bleed_ticked_round = 0;
        self.mp_dot_mask &= !MP_DOT_BLEED;
        had
    }

    #[inline]
    fn clear_spider_poison(&mut self) -> bool {
        let had = self.spider_poison_turns > 0
            || self.spider_poison_stacks > 0
            || (self.effects2 & EFF2_SPIDER_POISON) != 0;
        self.spider_poison_turns = 0;
        self.spider_poison_stacks = 0;
        self.spider_poison_unticked = 0;
        self.spider_poison_ticked_round = 0;
        self.effects2 &= !EFF2_SPIDER_POISON;
        had
    }

    #[inline]
    fn clear_goblin_poison(&mut self) -> bool {
        let had = self.poison_turns > 0 || (self.effects & EFF_POISONED) != 0;
        self.poison_turns = 0;
        self.effects &= !EFF_POISONED;
        had
    }

    #[inline]
    fn clear_gen_poison(&mut self) -> bool {
        let had = (self.effects2 & EFF2_HAS_GEN_POISON) != 0;
        self.effects2 &= !EFF2_HAS_GEN_POISON;
        had
    }

    #[inline]
    fn clear_all_poisons(&mut self) -> bool {
        let a = self.clear_spider_poison();
        let b = self.clear_goblin_poison();
        let c = self.clear_gen_poison();
        a || b || c
    }

    #[inline]
    fn clear_first_poison(&mut self) -> bool {
        if self.clear_spider_poison() {
            return true;
        }
        if self.clear_goblin_poison() {
            return true;
        }
        self.clear_gen_poison()
    }

    #[inline]
    fn clear_daze_both(&mut self) -> bool {
        let had = self.daze_turns > 0 || (self.effects & EFF_DAZED) != 0 || self.rf_dazed_turns > 0;
        self.undaze();
        self.rf_dazed_turns = 0;
        had
    }

    #[inline]
    fn clear_roots_net_web(&mut self) -> bool {
        let mask = EFF_ROOTED | EFF_NET | EFF_WEB;
        let had = (self.effects & mask) != 0;
        self.effects &= !mask;
        had
    }

    #[inline]
    fn clear_sleeping(&mut self) -> bool {
        let had = (self.effects & EFF_SLEEPING) != 0;
        self.effects &= !EFF_SLEEPING;
        had
    }

    #[inline]
    fn clear_fly_swarm(&mut self) -> bool {
        let had = (self.effects2 & EFF2_HAS_FLY_SWARM) != 0;
        self.effects2 &= !EFF2_HAS_FLY_SWARM;
        had
    }

    /// Exact `redemption` cleanse (`bleed`, `spider_poison`, `goblin_poison`, `poison`).
    #[inline]
    pub fn cleanse_redemption(&mut self) -> bool {
        let a = self.clear_bleed();
        let b = self.clear_all_poisons();
        a || b
    }

    /// Exact `mercy` ally cleanse (`bleed`, all 3 poisons, `sleeping`, `dazed`, `rf_dazed`).
    #[inline]
    pub fn cleanse_mercy(&mut self) -> bool {
        let a = self.clear_bleed();
        let b = self.clear_all_poisons();
        let c = self.clear_sleeping();
        let d = self.clear_daze_both();
        a || b || c || d
    }

    /// Exact `blessing` cleanse (`bleed`, all 3 poisons, `sleeping`, `dazed`, `rf_dazed`, `rooted`, `net`, `web`).
    /// Never removes `bgp_fly_swarm`, `bgp_curse_of_ages`, `stunned`, or `charmed`.
    #[inline]
    pub fn cleanse_blessing(&mut self) -> bool {
        let a = self.clear_bleed();
        let b = self.clear_all_poisons();
        let c = self.clear_sleeping();
        let d = self.clear_daze_both();
        let e = self.clear_roots_net_web();
        a || b || c || d || e
    }

    /// Exact `cleanse_ally` cleanse (`bleed`, all 3 poisons, `bgp_fly_swarm`, `dazed`, `rf_dazed`,
    /// `rooted`, `net`, `web`, and fear debuffs `rf_grieving_malaise` / `pale_wail_shaken` / `pale_daunted`).
    /// Never removes `sleeping`, `bgp_curse_of_ages`, `stunned`, or `charmed`.
    #[inline]
    pub fn cleanse_cleanse_ally(&mut self) -> bool {
        let a = self.clear_bleed();
        let b = self.clear_all_poisons();
        let c = self.clear_fly_swarm();
        let d = self.clear_daze_both();
        let e = self.clear_roots_net_web();
        let had_fear = self.pale.malaise || self.pale.shaken_stacks > 0 || self.talents.daunted > 0;
        self.pale.malaise = false;
        self.pale.shaken_stacks = 0;
        self.talents.daunted = 0;
        a || b || c || d || e || had_fear
    }

    /// Exact `flagellate` cleanse (`bleed` + FIRST match among `[spider_poison, goblin_poison, poison]`).
    #[inline]
    pub fn cleanse_flagellate(&mut self) -> bool {
        let a = self.clear_bleed();
        let b = self.clear_first_poison();
        a || b
    }

    /// Exact `marrow_paste` cleanse (all bleed/acid/burn DoTs; leaves `crus_sanctified_turns` untouched).
    #[inline]
    pub fn cleanse_marrow_paste(&mut self) -> bool {
        let a = self.clear_bleed();
        let had_dot = (self.mp_dot_mask & (MP_DOT_BLEED | MP_DOT_ACID | MP_DOT_BURN)) != 0;
        self.mp_dot_mask &= !(MP_DOT_BLEED | MP_DOT_ACID | MP_DOT_BURN);
        let had_burn = self.crus_baptism_burn_turns > 0;
        self.crus_baptism_burn_turns = 0;
        a || had_dot || had_burn
    }

    /// Exact `cardinal_vestment` turn-start cleanse: removes FIRST match among
    /// `[bleeding, spider_poison, goblin_poison, pale_crusader_baptism_burn]` (NOT `effects.poison`).
    #[inline]
    pub fn cleanse_cardinal_vestment(&mut self) -> bool {
        if self.clear_bleed() {
            return true;
        }
        if self.clear_spider_poison() {
            return true;
        }
        if self.clear_goblin_poison() {
            return true;
        }
        if self.crus_baptism_burn_turns > 0 {
            self.crus_baptism_burn_turns = 0;
            return true;
        }
        false
    }

    /// Remove all DamageOverTime statuses for `#151` Jade Undying (`removeByType(DamageOverTime)`).
    #[inline]
    pub fn cleanse_all_dots(&mut self) -> bool {
        let a = self.clear_bleed();
        let b = self.clear_all_poisons();
        let had_cp = self.corpse_poison_turns > 0 || (self.effects2 & EFF2_PALE_CORPSE_POISON) != 0;
        self.corpse_poison_turns = 0;
        self.effects2 &= !EFF2_PALE_CORPSE_POISON;
        let had_up = self.undead_poison_turns > 0 || (self.effects & EFF_UNDEAD_POISON) != 0;
        self.undead_poison_turns = 0;
        self.effects &= !EFF_UNDEAD_POISON;
        let had_mp = self.mp_dot_mask != 0;
        self.mp_dot_mask = 0;
        let had_sanc = self.crus_sanctified_turns > 0;
        self.crus_sanctified_turns = 0;
        let had_bapt = self.crus_baptism_burn_turns > 0;
        self.crus_baptism_burn_turns = 0;
        a || b || had_cp || had_up || had_mp || had_sanc || had_bapt
    }

    #[inline]
    pub const fn is_flyer(&self) -> bool {
        (self.flight.flags & FL_FLIGHT_CAN_FLY) != 0
    }

    #[inline]
    pub const fn is_airborne(&self) -> bool {
        (self.flight.flags & FL_FLIGHT_AIRBORNE) != 0
    }

    #[inline]
    pub const fn is_solo_flyer(&self) -> bool {
        (self.flight.flags & (FL_FLIGHT_CAN_FLY | FL_FLIGHT_SOLO))
            == (FL_FLIGHT_CAN_FLY | FL_FLIGHT_SOLO)
    }

    #[inline]
    pub const fn is_flying_rider(&self) -> bool {
        self.mount.riding && (self.flight.flags & FL_FLIGHT_CAN_FLY) != 0 && (self.flight.flags & FL_FLIGHT_SOLO) == 0
    }

    #[inline]
    pub const fn is_rider_stunned_aloft(&self) -> bool {
        (self.flight.flags & FL_FLIGHT_RSA) != 0
    }

    #[inline]
    pub const fn same_layer(&self, other: &Self) -> bool {
        self.is_airborne() == other.is_airborne()
    }

    /// V4.1 Rule 2: True when `self` is immune to `throw_net` / `bag:throw_net` / `pale_mount_web` / `perk.rf_kingfisher`
    /// (`base_reach >= 9` giant monsters/solo flyers OR any rider currently mounted on a `Size >= 9` giant flying mount
    /// — the 3 adult wyverns and 5 gryphons — in BOTH Airborne and Grounded stances).
    #[inline]
    pub const fn is_giant_net_immune(&self) -> bool {
        if self.base_reach >= 9 || self.front.roles & super::frontier::MAMMOTH != 0 {
            return true;
        }
        if self.is_solo_flyer() {
            return self.flight.size_value >= 9 || self.flight.has_giant_net_imm_flag();
        }
        if self.mount.riding {
            return self.mount.effective_size_value() >= 9
                || (self.flight.can_fly() && self.flight.size_value >= 9)
                || self.flight.has_giant_net_imm_flag();
        }
        false
    }
}
