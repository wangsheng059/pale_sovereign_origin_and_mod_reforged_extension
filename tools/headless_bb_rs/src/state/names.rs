//! Unit class, perk and status mappings shared by state readers.

use super::flags::*;

/// Exact `pale_sovereign/souls.nut:9-45,188-209` collectible species whitelist.
#[inline]
pub fn is_soul_species_cls(cls: &str) -> bool {
    let base = cls.rsplit('/').next().unwrap_or(cls);
    if matches!(
        base,
        "rf_skeleton_heavy_elite"
            | "rf_skeleton_heavy_elite_bodyguard"
            | "rf_skeleton_medium_elite"
            | "rf_skeleton_medium_elite_polearm"
            | "skeleton_heavy_bodyguard"
            | "rf_skeleton_centurion"
            | "rf_skeleton_decanus"
            | "zombie_knight"
            | "zombie_knight_bodyguard"
            | "rf_zombie_hero"
            | "rf_zombie_hero_bodyguard"
            | "zombie_betrayer"
            | "zombie_boss"
            | "rf_draugr_hero"
            | "rf_draugr_huskarl"
            | "rf_draugr_huskarl_bodyguard"
            | "vampire"
            | "vampire_low"
            | "rf_vampire_lord"
            | "rf_skeleton_legatus"
            | "skeleton_boss"
            | "skeleton_priest"
            | "skeleton_lich"
            | "rf_draugr_shaman"
            | "orc_warlord"
            | "orc_berserker"
            | "rf_zombie_orc_warlord"
            | "rf_zombie_orc_berserker"
            | "barbarian_chosen"
            | "barbarian_champion"
            | "lindwurm"
            | "unhold"
            | "unhold_frost"
            | "unhold_bog"
            | "unhold_armored"
            | "unhold_frost_armored"
            | "schrat"
            | "alp"
            | "hexe"
            | "ghoul_high"
            | "swordmaster"
            | "rf_fencer"
            | "gladiator"
            | "executioner"
            | "desert_devil"
            | "assassin"
            | "desert_stalker"
            | "knight"
            | "hedge_knight"
            | "rf_knight_anointed"
            | "rf_marshal"
            | "direwolf_high"
            | "rf_hollenhund"
            | "hyena_high"
            | "trickster_god"
            | "kraken"
    ) {
        return true;
    }
    base.contains("vampire")
        || base.contains("zombie_hero")
        || base.contains("zombie_knight")
        || base.contains("skeleton_heavy_elite")
        || base.contains("skeleton_medium_elite")
}

/// Exact `pale_sovereign/soulbound.nut:5-93,183-199` Soulbound elite undead corpse class whitelist.
#[inline]
pub fn is_soulbound_cls(cls: &str) -> bool {
    let base0 = cls.rsplit('/').next().unwrap_or(cls);
    let base = base0.strip_prefix("bgp_undead_").unwrap_or(base0);
    matches!(
        base,
        "skeleton_heavy"
            | "skeleton_heavy_bodyguard"
            | "skeleton_heavy_polearm"
            | "rf_skeleton_heavy_elite"
            | "rf_skeleton_heavy_elite_bodyguard"
            | "rf_skeleton_medium_elite"
            | "rf_skeleton_medium_elite_polearm"
            | "rf_skeleton_legatus"
            | "rf_skeleton_centurion"
            | "rf_skeleton_decanus"
            | "zombie_knight"
            | "zombie_knight_bodyguard"
            | "rf_zombie_hero"
            | "rf_zombie_hero_bodyguard"
            | "rf_draugr_huskarl"
            | "rf_draugr_huskarl_bodyguard"
            | "rf_draugr_hero"
            | "skeleton_priest"
            | "rf_draugr_shaman"
            | "vampire"
            | "vampire_low"
            | "rf_vampire_lord"
    )
}

pub(super) fn perk_str_to_bit(s: &str) -> u64 {
    match s {
        "perk.battle_forged" => PERK_BATTLE_FORGED,
        "perk.nimble" => PERK_NIMBLE,
        "perk.dodge" => PERK_DODGE,
        "perk.relentless" => PERK_RELENTLESS,
        "perk.underdog" => PERK_UNDERDOG,
        "perk.backstabber" => PERK_BACKSTABBER,
        "perk.berserk" => PERK_BERSERK,
        "perk.killing_frenzy" => PERK_KILLING_FRENZY,
        "perk.quick_hands" => PERK_QUICK_HANDS,
        "perk.rf_hybridization" => PERK_HYBRIDIZATION,
        "perk.duelist" => PERK_DUELIST,
        "perk.bullseye" => PERK_BULLSEYE,
        "perk.steel_brow" => PERK_STEEL_BROW,
        "perk.indomitable" => PERK_INDOMITABLE,
        "perk.adrenaline" => PERK_ADRENALINE,
        "perk.rotation" => PERK_ROTATION,
        "perk.recover" => PERK_RECOVER,
        "perk.mastery.shield" => PERK_SHIELD_MASTERY,
        "perk.rf_shield_sergeant" => PERK_SHIELD_SERGEANT,
        "perk.pathfinder" => PERK_PATHFINDER,
        "perk.overwhelm" => PERK_OVERWHELM,
        "perk.fast_adaption" => PERK_FAST_ADAPTION,
        "perk.coup_de_grace" => PERK_COUP_DE_GRACE,
        "perk.reach_advantage" => PERK_REACH_ADV,
        "perk.rf_decisive" => PERK_DECISIVE,
        "perk.rf_poise" => PERK_POISE,
        "perk.head_hunter" => PERK_HEAD_HUNTER,
        "perk.lone_wolf" => PERK_LONE_WOLF,
        "perk.executioner" => PERK_EXECUTIONER,
        "perk.mastery.polearm" => PERK_MAST_POLEARM,
        "perk.mastery.cleaver" => PERK_MAST_CLEAVER,
        "perk.mastery.mace" => PERK_MAST_MACE,
        "perk.mastery.hammer" => PERK_MAST_HAMMER,
        "perk.mastery.spear" => PERK_MAST_SPEAR,
        "perk.mastery.sword" => PERK_MAST_SWORD,
        "perk.mastery.throwing" => PERK_MAST_THROWING,
        "perk.mastery.crossbow" => PERK_MAST_XBOW,
        "perk.mastery.bow" => PERK_MAST_BOW,
        "perk.nine_lives" => PERK_NINE_LIVES,
        "perk.crippling_strikes" => PERK_CRIPPLING,
        "perk.fearsome" => PERK_FEARSOME,
        "perk.pale_ud_regenerative" => PERK_PALE_REGEN,
        "perk.anticipation" => PERK_ANTICIPATION,
        "perk.rf_sweeping_strikes" => PERK_SWEEPING_STRIKES,
        "perk.hold_out" => PERK_HOLD_OUT,
        "perk.rf_man_of_steel" => PERK_MAN_OF_STEEL,
        "perk.pale_ud_soften_blows" => PERK_SOFTEN_BLOWS,
        "perk.rf_target_practice" => PERK_TARGET_PRACTICE,
        "perk.rf_steady_brace" => PERK_STEADY_BRACE,
        "perk.rf_vigorous_assault" => PERK_VIGOROUS_ASSAULT,
        "perk.bgp_necro_flesh_of_iron" => PERK_FLESH_OF_IRON,
        "perk.bgp_necro_grandmaster" => PERK_NECRO_GRANDMASTER,
        "perk.rf_second_wind" => PERK_SECOND_WIND,
        "perk.rf_exude_confidence" => PERK_EXUDE_CONFIDENCE,
        "perk.rf_menacing" => PERK_MENACING,
        "perk.battle_flow" => PERK_BATTLE_FLOW,
        "perk.pale_ud_unlife" => PERK_PALE_UNLIFE,
        "perk.pale_ud_plague" => PERK_PALE_PLAGUE,
        "perk.pale_ud_rot_stench" => PERK_PALE_ROT_STENCH,
        "perk.pale_ud_soul_siphon" => PERK_PALE_SOUL_SIPHON,
        "perk.bgp_necro_fly_swarm" => PERK_NECRO_FLY_SWARM,
        "perk.rf_survival_instinct" => PERK_SURVIVAL_INSTINCT,
        "perk.rf_concussive_strikes" => PERK_CONCUSSIVE_STRIKES,
        "perk.rf_tempo" => PERK_TEMPO,
        "perk.shield_expert" => PERK_SHIELD_MASTERY,
        _ => 0,
    }
}

pub(super) fn perk2_str_to_bit(s: &str) -> u64 {
    match s {
        "perk.rf_exploit_opening" => PERK2_EXPLOIT_OPENING,
        "perk.rf_skirmisher" => PERK2_SKIRMISHER,
        "perk.rf_bolster" => PERK2_BOLSTER,
        "perk.rf_phalanx" => PERK2_PHALANX,
        "perk.rf_rattle" => PERK2_RATTLE,
        "perk.rf_rebuke" => PERK2_REBUKE,
        "perk.rf_vigilant" => PERK2_VIGILANT,
        "perk.rf_sanguinary" => PERK2_SANGUINARY,
        "perk.rf_bloodlust" => PERK2_BLOODLUST,
        "perk.rf_from_all_sides" => PERK2_FROM_ALL_SIDES,
        "perk.rf_whirling_death" => PERK2_WHIRLING_DEATH,
        "perk.rf_long_reach" => PERK2_LONG_REACH,
        "perk.bgp_necro_regeneration" => PERK2_NECRO_REGEN,
        "perk.mastery.dagger" => PERK2_MAST_DAGGER,
        "perk.mastery.axe" => PERK2_MAST_AXE,
        "perk.rf_swordmaster_juggernaut" => PERK2_JUGGERNAUT,
        "perk.bgp_iron_juggernaut" => PERK2_BGP_IRON_JUGGERNAUT,
        "perk.bgp_necro_summon_mastery" | "perk.bgp_summon_mastery" => PERK2_BGP_SUMMON_MASTERY,
        "perk.rf_through_the_ranks" => PERK2_THROUGH_THE_RANKS,
        "perk.mastery.flail" => PERK2_MAST_FLAIL,
        "perk.rf_en_garde" => PERK2_EN_GARDE,
        "perk.bgp_devastating_blow" => PERK2_BGP_DEVASTATING_BLOW,
        "perk.rf_angler" => PERK2_ANGLER,
        "perk.rf_follow_up" => PERK2_FOLLOW_UP,
        "trait.ailing" => PERK2_AILING,
        "perk.resilient" => PERK2_RESILIENT,
        "trait.bleeder" => PERK2_BLEEDER,
        "effects.rf_status_resistance" => PERK2_STATUS_RES,
        "racial.goblin_ambusher" | "effects.poison_coat" | "effects.goblin_poison_coat" | "effects.goblin_poison_potion" => PERK2_GOBLIN_POISONER,
        "perk.rf_dynamic_duo" | "effects.rf_dynamic_duo_partner" => PERK2_DYNAMIC_DUO,
        "perk.rf_combo" => PERK2_COMBO,
        "perk.rf_double_strike" => PERK2_DOUBLE_STRIKE,
        "perk.rf_hip_shooter" => PERK2_HIP_SHOOTER,
        "perk.rf_iron_sights" => PERK2_IRON_SIGHTS,
        "perk.rf_opportunist" => PERK2_OPPORTUNIST,
        "perk.rf_flail_spinner" => PERK2_FLAIL_SPINNER,
        "perk.rf_dent_armor" => PERK2_DENT_ARMOR,
        "perk.rf_bear_down" => PERK2_BEAR_DOWN,
        "perk.rf_bone_breaker" => PERK2_BONE_BREAKER,
        "perk.rf_battle_fervor" => PERK2_BATTLE_FERVOR,
        "perk.rf_calculated_strikes" => PERK2_CALCULATED_STRIKES,
        "perk.rf_death_dealer" => PERK2_DEATH_DEALER,
        "perk.rf_between_the_ribs" => PERK2_BETWEEN_THE_RIBS,
        "perk.rf_bully" => PERK2_BULLY,
        "perk.rf_unstoppable" => PERK2_UNSTOPPABLE,
        "perk.rf_fresh_and_furious" => PERK2_FRESH_AND_FURIOUS,
        "perk.rf_offhand_training" => PERK2_OFFHAND_TRAINING,
        "perk.rf_deep_cuts" => PERK2_DEEP_CUTS,
        "perk.rf_strength_in_numbers" => PERK2_STRENGTH_IN_NUMBERS,
        "perk.rf_retribution" => PERK2_RETRIBUTION,
        "perk.rf_leverage" => PERK2_LEVERAGE,
        "perk.rf_wear_them_down" => PERK2_WEAR_THEM_DOWN,
        "perk.rf_mauler" => PERK2_MAULER,
        "perk.rf_dismantle" => PERK2_DISMANTLE,
        _ => 0,
    }
}

pub(super) fn eff2_str_to_bit(s: &str) -> u64 {
    match s {
        "effects.rf_covering_ally" => EFF2_COVERING_ALLY,
        "effects.bgp_guard_stance" | "effects.bgp_feint_guard" => EFF2_FEINT_GUARD,
        "effects.bgp_feint_haste" => EFF2_FEINT_HASTE,
        "effects.pale_rot_regen" => EFF2_PALE_ROT_REGEN,
        "effects.pale_death_burst" => EFF2_PALE_DEATH_BURST,
        "effects.hyena_fur_potion" | "effects.potion_of_hyena_blood" | "effects.hyena_potion" | "effects.rf_hyena_potion" => EFF2_HYENA_POTION,
        "effects.nine_lives" => EFF2_NINE_LIVES_BUFF,
        "effects.pale_corpse_poison" => EFF2_PALE_CORPSE_POISON,
        "effects.spider_poison" => EFF2_SPIDER_POISON,
        "effects.rf_bearded_blade" => EFF2_BEARDED_BLADE,
        "effects.rf_follow_up" => EFF2_FOLLOW_UP,
        "effects.rf_sanguine_curse" => EFF2_SANGUINE_CURSE,
        "effects.rf_grave_chill" => EFF2_GRAVE_CHILL,
        "effects.shellshocked" => EFF2_SHELLSHOCKED,
        "effects.taunted" => EFF2_TAUNTED,
        "effects.rf_trip_artist" | "perk.rf_trip_artist" => EFF2_TRIP_ARTIST,
        "effects.rf_worn_down" => EFF2_WORN_DOWN,
        "effects.pale_leader_echo" => EFF2_PALE_LEADER_ECHO,
        "effects.pale_doom_mark" => EFF2_PALE_DOOM_MARK,
        "effects.pale_crusader_radiant_scepter" => EFF2_CRUS_RADIANT_SCEPTER,
        "effects.poison" => EFF2_HAS_GEN_POISON,
        "effects.bgp_fly_swarm" => EFF2_HAS_FLY_SWARM,
        _ => 0,
    }
}

pub(super) fn eff_str_to_bit(s: &str) -> u64 {
    match s {
        "effects.shieldwall" => EFF_SHIELDWALL,
        "effects.spearwall" => EFF_SPEARWALL,
        "effects.riposte" => EFF_RIPOSTE,
        "effects.indomitable" => EFF_INDOMITABLE,
        "effects.adrenaline" => EFF_ADRENALINE,
        "effects.net" => EFF_NET,
        "effects.rooted" => EFF_ROOTED,
        "effects.web" => EFF_WEB,
        "effects.stunned" => EFF_STUNNED,
        "effects.dazed" => EFF_DAZED,
        "effects.staggered" => EFF_STAGGERED,
        "effects.distracted" => EFF_DISTRACTED,
        "effects.rf_take_aim" => EFF_TAKE_AIM,
        "racial.champion" => EFF_CHAMPION,
        "racial.unhold" => EFF_UNHOLD_RACIAL,
        "effects.withered" => EFF_WITHERED,
        "effects.goblin_poison" => EFF_POISONED,
        "effects.pale_unyielding" => EFF_UNYIELDING,
        "effects.pale_dead_command_status" => EFF_PALE_DEAD_CMD,
        "racial.ghost" => EFF_GHOST_RACIAL,
        "special.night" => EFF_SPECIAL_NIGHT,
        "quirk.soften_blows" => EFF_SOFTEN_QUIRK,
        "effects.pale_first_strike" => EFF_PALE_FIRST_STRIKE,
        "effects.pale_flesh_frenzy" => EFF_PALE_FLESH_FRENZY,
        "effects.pale_grave_blade_status" => EFF_PALE_GRAVE_BLADE,
        "effects.pale_living_bond" => EFF_PALE_LIVING_BOND,
        "effects.pale_prey" => EFF_PALE_PREY,
        "effects.rf_arrow_to_the_knee" | "effects.rf_arrow_to_the_knee_debuff" => EFF_KNEE_ARROW,
        "effects.rf_covered_by_ally" => EFF_COVERED_BY_ALLY,
        "effects.bgp_graft_bone" => EFF_GRAFT_BONE,
        "effects.bgp_graft_tendon" => EFF_GRAFT_TENDON,
        "effects.possessed_undead" => EFF_POSSESSED,
        "effects.bgp_necro_infusion" => EFF_INFUSED,
        "effects.bgp_curse_of_ages" => EFF_CURSED,
        "effects.rf_rattled" => EFF_RATTLED,
        "effects.rf_hold_steady" => EFF_HOLD_STEADY,
        "effects.pale_bound_soul" => EFF_PALE_BOUND_SOUL,
        "effects.insects" | "effects.insect_swarm" => EFF_INSECTS,
        "effects.bgp_undead_poison" => EFF_UNDEAD_POISON,
        "effects.berserker_rage" => EFF_BERSERKER_RAGE,
        "warcry_used" => EFF_WARCRY_USED,
        "effects.rf_hooked_shield" => EFF_HOOKED_SHIELD,
        "effects.rf_between_the_eyes" => EFF_BETWEEN_THE_EYES,
        "effects.rf_cheap_trick" => EFF_CHEAP_TRICK,
        "effects.rf_sprint" => EFF_SPRINT,
        "effects.rf_onslaught" => EFF_ONSLAUGHT,
        "effects.rf_deep_impact" => EFF_DEEP_IMPACT,
        "effects.sleeping" => EFF_SLEEPING,
        "effects.charmed" => EFF_CHARMED,
        "effects.hex_master" => EFF_HEX_MASTER,
        "effects.swallowed_whole" => EFF_SWALLOWED,
        "effects.bgp_vessel" => EFF_BGP_VESSEL,
        "effects.bgp_seal_vanguard" => EFF_BGP_SEAL_VANGUARD,
        "effects.bgp_seal_center" => EFF_BGP_SEAL_CENTER,
        "effects.bgp_seal_shadow" => EFF_BGP_SEAL_SHADOW,
        "effects.rf_commanded" => EFF_RF_COMMANDED,
        "effects.rf_dented_armor" => EFF_DENTED_ARMOR,
        "effects.berserker_mushrooms" => EFF_MUSHROOMS,
        "effects.pale_crusader_indicted" => EFF_CRUS_INDICTED,
        _ => 0,
    }
}
