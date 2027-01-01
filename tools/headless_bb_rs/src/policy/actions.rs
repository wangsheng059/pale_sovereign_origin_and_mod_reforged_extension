//! Candidate layout and stable action, subtype and regime identifiers.

use crate::state::{
    SSID_BOMB_ACID, SSID_BOMB_DAZE, SSID_BOMB_FIRE, SSID_BOMB_GRAVE_CHILL, SSID_BOMB_HOLY,
    SSID_BOMB_SMOKE,
};

pub const REGIME_DEFAULT: u8 = 0;
pub const REGIME_COVER_SCREEN: u8 = 1;
pub const REGIME_AGGRESSIVE_HVT: u8 = 2;
pub const REGIME_COUNTER_CONTROL: u8 = 3;
pub const REGIME_ENEMY_AGGRO: u8 = 4; // Reforged Native Enemy AI alignment: high-aggression focus fire, flanking & 2-tile polearm sniping
pub const REGIME_ENEMY_BC: u8 = 5;    // Gen 85: 80% Enemy BC (pure-CPU MLP) + 20% REGIME_ENEMY_AGGRO
pub const REGIME_ENEMY_AGGRO_PURE: u8 = 6; // Explicit pure handwritten Aggro (bypassing Enemy BC for A/B benchmarks)
pub const REGIME_NO_FALLBACK: u8 = 255; // Sentinel for scripted policy atomic calls: never recurse back into `step_actor_regime`

pub const AOE_SWING_KIND: u8 = 38;
pub const AOE_SPLIT_KIND: u8 = 39;
pub const AOE_REAP_THRESH_KIND: u8 = 40;
pub const FIRE_HANDGONNE_KIND: u8 = 41;
pub const PUNCTURE_KIND: u8 = 42;
pub const RIPOSTE_KIND: u8 = 43;
pub const JUGGERNAUT_CHARGE_KIND: u8 = 44;
pub const QH_SWAP_KIND: u8 = 45;
pub const MOVE_ENGAGE_KIND: u8 = 46;
pub const MOVE_RETREAT_KIND: u8 = 47;
pub const MOVE_SCREEN_KIND: u8 = 48;
pub const NETHER_STEP_KIND: u8 = 49;
pub const BANSHEE_WAIL_KIND: u8 = 50;
pub const HORRIFIC_WAIL_KIND: u8 = 51;
pub const GHOST_TOUCH_KIND: u8 = 52;
pub const ATTACK_PRIMARY_KIND: u8 = 53;
pub const STEP_AND_ATTACK_KIND: u8 = 54;
pub const MOVE_ANTI_CHARGE_KIND: u8 = 55;
pub const MOVE_OCCUPY_CORPSE_KIND: u8 = 56;
pub const HOLD_PASS_KIND: u8 = 57;
pub(crate) const SHIELDWALL_KIND: u8 = 5;
pub const THROW_NET_KIND: u8 = 6;
pub const RELOAD_KIND: u8 = 58;
pub const PASSING_STEP_KIND: u8 = 59;
pub const HOLD_STEADY_KIND: u8 = 60;
pub const BREAK_FREE_KIND: u8 = 61;
pub const HOOK_SHIELD_KIND: u8 = 62;
pub const LINE_BREAKER_KIND: u8 = 63;
pub const SM_TACKLE_KIND: u8 = 64;
pub const SM_STANCE_KIND: u8 = 65;
pub const OFFICER_CMD_KIND: u8 = 66;
pub const COMPANY_ORDER_KIND: u8 = 67;
pub const TACTICAL_BUFF_KIND: u8 = 68;
pub const ALLY_RESCUE_KIND: u8 = 69;
pub const THROW_BOMB_KIND: u8 = 70;
pub const UNLEASH_PET_KIND: u8 = 71;
// Enemy-only monster Min-node kinds (never emitted to player client)
pub const MON_HEX_KIND: u8 = 72;
pub const MON_CHARM_KIND: u8 = 73;
pub const MON_FEAST_KIND: u8 = 74;
pub const MON_SWALLOW_KIND: u8 = 75;
pub const MON_SERPENT_HOOK_KIND: u8 = 76;
pub const MON_TAIL_SLAM_KIND: u8 = 77;
pub const MON_GROW_SHIELD_KIND: u8 = 78;
pub const MON_CRUSADER_KIND: u8 = 79;
pub const PALE_SOUL_STRIKE_KIND: u8 = 80;
pub const PALE_SOUL_CHAIN_KIND: u8 = 81;
pub const PALE_SOUL_BIND_KIND: u8 = 82;
pub const DEVASTATING_SWEEP_KIND: u8 = 83;
pub const BGP_FEINT_KIND: u8 = 84;
pub const RF_NET_PULL_KIND: u8 = 85;
// Gen 88 Round 5 (#66-#72) dedicated atomic action kinds
pub const RF_SANGUINE_CURSE_KIND: u8 = 86;
pub const RF_WAIL_KIND: u8 = 87;
pub const MON_SCHRAT_SMALL_ROOT_KIND: u8 = 88;
pub const VAMPIRE_BITE_KIND: u8 = 89;
pub const DYNAMIC_DUO_SHUFFLE_KIND: u8 = 90;
pub const DYNAMIC_DUO_SELECT_KIND: u8 = 91;
// Gen 88 Round 5.2 dedicated atomic kinds (separated AoE shapes & standalone Rally)
pub const PALE_ARROW_RAIN_KIND: u8 = 92;
pub const RALLY_KIND: u8 = 93;
pub const PALE_CORPSE_SHOT_KIND: u8 = 95;
pub const GRANT_NIGHT_VISION_KIND: u8 = 96;
pub const AOE_THRESH_KIND: u8 = 94;
// Gen 89 Block 0 (#126): `mod_undead_curse` 0.32.0 active skills (`actives.uc_*`)
pub const UC_BLOOD_FLIGHT_KIND: u8 = 97;
pub const UC_CONSUME_LIFE_KIND: u8 = 98;
pub const UC_FUNERAL_SHROUDS_KIND: u8 = 99;
pub const UC_INFECT_CORPSE_KIND: u8 = 100;
pub const UC_NECROSAVANT_BITE_KIND: u8 = 101;
pub const UC_RAISE_DEAD_KIND: u8 = 102;
pub const UC_SUMMON_MINION_KIND: u8 = 103;
pub const UC_WAVE_OF_TERROR_KIND: u8 = 104;
// Flight V4.0 (§7.6): Ground unit passing under 1–2 consecutive airborne tiles (`actives.pale_pass_under`)
pub const PASS_UNDER_KIND: u8 = 105;
pub const FRONTIER_KIND: u8 = 106;
pub const FOOT_CHARGE_KIND: u8 = 107;
pub const WARCRY_KIND: u8 = 108;
pub const FLYER_ATTACK_KIND: u8 = 127;
pub const INCANTATION_KIND: u8 = 128;
pub const FISTS_KIND: u8 = 129;
pub const TAME_KIND: u8 = 130;

// Subtype constants for compact subtype-bearing kinds
pub const SM_STANCE_HALF_SWORD: i16 = 1;
pub const SM_STANCE_REVERSE_GRIP: i16 = 2;
pub const SM_STANCE_MEISTERHAU: i16 = 3;

pub const OFF_SUB_COMMAND: i16 = 1;
pub const OFF_SUB_ENCOURAGE: i16 = 2;
pub const OFF_SUB_BGP_DISCERNING: i16 = 3;
pub const OFF_SUB_BGP_SEAL_VANGUARD: i16 = 4;
pub const OFF_SUB_BGP_SEAL_CENTER: i16 = 5;
pub const OFF_SUB_BGP_SEAL_SHADOW: i16 = 6;
pub const OFF_SUB_BGP_SEAL: i16 = OFF_SUB_BGP_SEAL_VANGUARD;

pub const ORD_SUB_BLITZKRIEG: i16 = 1;
pub const ORD_SUB_ONSLAUGHT: i16 = 2;
pub const ORD_SUB_HUNTING_HOUR: i16 = 3;
pub const ORD_SUB_VOICE_DAVKUL: i16 = 4;
pub const ORD_SUB_SB_MIRACLE: i16 = 5;

pub const BUFF_SUB_BETWEEN_EYES: i16 = 1;
pub const BUFF_SUB_CHEAP_TRICK: i16 = 2;
pub const BUFF_SUB_SPRINT: i16 = 3;
pub const BUFF_SUB_TAUNT: i16 = 4;
pub const BUFF_SUB_FALCON: i16 = 5;
pub const BUFF_SUB_MUSHROOMS: i16 = 6;
pub const BUFF_SUB_ANTIDOTE: i16 = 7;
pub const BUFF_SUB_ADJUST_ARMOR: i16 = 8;
pub const BUFF_SUB_BEARDED_BLADE: i16 = 9;
pub const BUFF_SUB_FOLLOW_UP: i16 = 10;
pub const BUFF_SUB_BESTIAL_VIGOR: i16 = 11;
pub const BUFF_SUB_COAT_POISON: i16 = 12;
pub const BUFF_SUB_COAT_SPIDER_POISON: i16 = 13;

pub const RESC_SUB_BREAK_FREE: i16 = 1;
pub const RESC_SUB_WAKE_ALLY: i16 = 2;
pub const RESC_SUB_BANDAGE: i16 = 3;
pub const RESC_SUB_ADJUST_ARMOR_ALLY: i16 = 4;
pub const RESC_SUB_SB_HEAL: i16 = 5;
pub const RESC_SUB_MARROW_PASTE: i16 = 6;

pub const BOMB_SUB_FIRE: i16 = 0;
pub const BOMB_SUB_DAZE: i16 = 1;
pub const BOMB_SUB_SMOKE: i16 = 2;
pub const BOMB_SUB_ACID: i16 = 3;
pub const BOMB_SUB_HOLY: i16 = 4;
pub const BOMB_SUB_GRAVE_CHILL: i16 = 5;

pub const CRUS_SUB_SANCTIFY: i16 = 1;
pub const CRUS_SUB_HOLY_SMITE: i16 = 2;
pub const CRUS_SUB_INDICTMENT: i16 = 3;
pub const CRUS_SUB_REDEMPTION: i16 = 4;
pub const CRUS_SUB_BLESSING: i16 = 5;
pub const CRUS_SUB_INSPIRATION: i16 = 6;
pub const CRUS_SUB_MERCY: i16 = 7;
pub const CRUS_SUB_CLEANSE: i16 = 8;
pub const CRUS_SUB_FLAGELLATE: i16 = 9;

// Lindwurm multi-variant Tail Slam sub-modes stored in `CandidateAction::target_uid` on `MON_TAIL_SLAM_KIND = 77`
pub const TAIL_SUB_AUTO: i16 = -1;
pub const TAIL_SUB_STD: i16 = 0;
pub const TAIL_SUB_BIG: i16 = 1;
pub const TAIL_SUB_SPLIT: i16 = 2;
pub const CRUS_SUB_ANCESTRAL_SUMMONS: i16 = 10;

#[inline]
pub fn bomb_ssid_from_sub(sub: i16) -> u8 {
    match sub {
        BOMB_SUB_FIRE => SSID_BOMB_FIRE,
        BOMB_SUB_DAZE => SSID_BOMB_DAZE,
        BOMB_SUB_SMOKE => SSID_BOMB_SMOKE,
        BOMB_SUB_ACID => SSID_BOMB_ACID,
        BOMB_SUB_HOLY => SSID_BOMB_HOLY,
        BOMB_SUB_GRAVE_CHILL => SSID_BOMB_GRAVE_CHILL,
        _ => SSID_BOMB_FIRE,
    }
}

pub const QH_SUB_STOW_NET: i16 = -2;
pub const QH_SUB_BAG_POLEARM: i16 = -3;
pub const QH_SUB_BAG_DAGGER: i16 = -4;
pub const QH_SUB_BAG_THROW: i16 = -5;
pub const QH_SUB_BAG_HANDGONNE: i16 = -6;
/// Use the quoted lance / sidearm pair. May cost AP if Quick Hands was spent.
pub const QH_SUB_LANCE: i16 = -7;
/// Single serialized one-handed backup with an exact live item identity.
pub const QH_SUB_SIDEARM: i16 = -8;

/// Sentinel `CandidateAction::slot_idx` marking an explicit bag-item candidate (e.g. bag bomb),
/// distinct from unbound `-1` and concrete equipped `SkillSlot` indices `0..MAX_SKILL_SLOTS`.
pub const SLOT_IDX_BAG: i8 = -2;

/// Atomic candidate action representation for Phase D Ranking Network & Plan B IS-MCTS.
/// `slot_idx` occupies the 1-byte alignment pad after `kind`, preserving `size_of::<CandidateAction>() == 8`.
#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub struct CandidateAction {
    pub kind: u8, // 0=base, 1=wait, 2=recover, 3=indom, 4=adren, 5=shieldwall, 6=net, 7=disarm, 8=stun, 9=push, 10=attack_alt, 11=decap, 12=take_aim, 13=aimed_shot, 14=rotation, 15=move_cover, 16=move_adv
    pub slot_idx: i8, // -1 unbound/movement/template, -2 explicit bag item (`SLOT_IDX_BAG`), 0..MAX_SKILL_SLOTS concrete SkillSlot
    pub dest_tile: i16,
    pub target_uid: i16,
    pub prio_q: i16,
}

impl Default for CandidateAction {
    #[inline]
    fn default() -> Self {
        Self {
            kind: 0,
            slot_idx: -1,
            dest_tile: -1,
            target_uid: -1,
            prio_q: 0,
        }
    }
}

impl CandidateAction {
    #[inline]
    pub const fn new(kind: u8, dest_tile: i16, target_uid: i16, prio_q: i16) -> Self {
        Self {
            kind,
            slot_idx: -1,
            dest_tile,
            target_uid,
            prio_q,
        }
    }

    #[inline]
    pub const fn with_slot(kind: u8, slot_idx: i8, dest_tile: i16, target_uid: i16, prio_q: i16) -> Self {
        Self {
            kind,
            slot_idx,
            dest_tile,
            target_uid,
            prio_q,
        }
    }
}

/// Canonical wire name for a `CandidateAction::kind` shared by `plan_b_server` and end-to-end contract tests.
pub fn atomic_kind_name(kind: u8) -> &'static str {
    match kind {
        0 => "base",
        1 => "wait",
        2 => "recover",
        3 => "indomitable",
        4 => "adrenaline",
        5 => "shieldwall",
        6 => "throw_net",
        7 => "disarm",
        8 => "stun",
        9 => "push",
        10 => "attack_alt",
        11 => "decapitate",
        12 => "take_aim",
        13 => "aimed_shot",
        14 => "rotation",
        15 => "move_cover",
        16 => "move_flank",
        17 => "arrow_knee",
        18 => "cover_ally",
        19 => "footwork",
        24 => "mentor_summon",
        25 => "mentor_raise",
        26 => "mentor_ce",
        27 => "mentor_curse",
        28 => "mentor_weaken",
        29 => "mentor_infuse",
        30 => "mentor_possess",
        31 => "mentor_reforge",
        32 => "shield_bash",
        33 => "split_shield",
        34 => "pocket_sand",
        35 => "spearwall",
        37 => "hook",
        38 => "aoe_swing",
        39 => "aoe_split",
        40 => "aoe_reap_thresh",
        41 => "fire_handgonne",
        42 => "puncture",
        43 => "riposte",
        44 => "juggernaut_charge",
        45 => "qh_swap",
        46 => "move_engage",
        47 => "move_retreat",
        48 => "move_screen",
        49 => "pale_nether_step",
        50 => "pale_banshee_wail",
        51 => "pale_horrific_wail",
        52 => "pale_ghost_touch",
        53 => "attack_primary",
        54 => "step_and_attack",
        55 => "move_anti_charge",
        56 => "move_occupy_corpse",
        57 => "hold_pass",
        58 => "reload",
        59 => "passing_step",
        60 => "hold_steady",
        61 => "break_free",
        62 => "hook_shield",
        63 => "line_breaker",
        64 => "sm_tackle",
        65 => "sm_stance",
        66 => "officer_cmd",
        67 => "company_order",
        68 => "tactical_buff",
        69 => "ally_rescue",
        70 => "throw_bomb",
        71 => "unleash_pet",
        79 => "mon_crusader",
        80 => "pale_soul_strike",
        81 => "pale_soul_chain",
        82 => "pale_soul_bind",
        83 => "bgp_devastating_sweep",
        84 => "bgp_feint",
        85 => "net_pull",
        86 => "rf_sanguine_curse",
        87 => "rf_wail",
        88 => "schrat_small_root",
        89 => "vampire_bite",
        90 => "dynamic_duo_shuffle",
        91 => "dynamic_duo_select",
        92 => "pale_arrow_rain",
        93 => "rally",
        95 => "pale_corpse_shot",
        96 => "grant_night_vision",
        94 => "aoe_thresh",
        97 => "uc_blood_flight",
        98 => "uc_consume_life",
        99 => "uc_funeral_shrouds",
        100 => "uc_infect_corpse",
        101 => "uc_necrosavant_bite",
        102 => "uc_raise_dead",
        103 => "uc_summon_minion",
        104 => "uc_wave_of_terror",
        105 => "pass_under",
        TAME_KIND => "companions_tame",
        FISTS_KIND => "hand_to_hand",
        FRONTIER_KIND => "frontier",
        FOOT_CHARGE_KIND => "foot_charge",
        WARCRY_KIND => "warcry",
        FLYER_ATTACK_KIND => "flyer_attack",
        INCANTATION_KIND => "caster_action",
        crate::state::RIDER_FIRST..=crate::state::RIDER_LAST =>
            crate::state::RiderAction::from_kind(kind).unwrap().sid().trim_start_matches("actives."),
        _ => "base",
    }
}
