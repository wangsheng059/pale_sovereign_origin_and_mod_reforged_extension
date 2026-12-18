use crate::state::*;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::{Arc, RwLock};

pub const MAX_EBC_CANDS: usize = 24;
pub const EBC_FEAT_DIM_V1: usize = 48;
pub const EBC_FEAT_DIM_V2: usize = 56;
pub const EBC_FEAT_DIM: usize = 64;
pub const EBC_HIDDEN_DIM_V12: usize = 32;
pub const EBC_HIDDEN_DIM: usize = 48;
pub const EBC5_HIDDEN_DIM: usize = 32;
pub const EBC_NUM_FAMILIES_V12: usize = 7;
pub const EBC_NUM_FAMILIES: usize = 11;
pub const EBC_NUM_ACT_TYPES: usize = 16;
pub const EBC5_NUM_SUB_OPS: usize = 96;
pub const EBC_MAGIC_V1: &[u8; 4] = b"EBC1";
pub const EBC_MAGIC_V2: &[u8; 4] = b"EBC2";
pub const EBC_MAGIC: &[u8; 4] = b"EBC3";
pub const EBC5_MAGIC: &[u8; 4] = b"EBC5";
pub const EBC5_VERSION: u32 = 5;
pub const EBC5_EXPERT_FLOATS: usize =
    EBC5_HIDDEN_DIM * EBC_FEAT_DIM + EBC5_HIDDEN_DIM + EBC5_HIDDEN_DIM + 1 + EBC_NUM_ACT_TYPES + EBC5_NUM_SUB_OPS + 2;

// Gen 91 EBC6: Two-hidden-layer 322k-param L1d-resident micro-expert opponent brain (11x4+1 = 45 experts)
pub const EBC6_BASE_DIM: usize = 24;
pub const EBC6_TAIL_DIM: usize = 36;
pub const EBC6_FEAT_DIM: usize = EBC6_BASE_DIM + EBC_NUM_ACT_TYPES + EBC6_TAIL_DIM; // 76 (4-byte AVX2 aligned)
pub const EBC6_H1_DIM: usize = 64;
pub const EBC6_H2_DIM: usize = 32;
pub const EBC6_NUM_ROLES: usize = 4;
pub const EBC6_NUM_EXPERTS: usize = EBC_NUM_FAMILIES * EBC6_NUM_ROLES + 1; // 45 (index 44 = global fallback)
pub const EBC6_MAGIC: &[u8; 4] = b"EBC6";
pub const EBC6_VERSION: u32 = 6;
pub const EBC6_EXPERT_FLOATS: usize =
    EBC6_H1_DIM * EBC6_FEAT_DIM
        + EBC6_H1_DIM
        + EBC6_H2_DIM * EBC6_H1_DIM
        + EBC6_H2_DIM
        + EBC6_H2_DIM
        + 1
        + EBC_NUM_ACT_TYPES
        + EBC5_NUM_SUB_OPS
        + 4; // 7,157 floats = 28,628 B (27.96 KB L1d-resident!)

pub const EROLE_FRONT_SHIELD: usize = 0;
pub const EROLE_ASSAULT_2H_FLANK: usize = 1;
pub const EROLE_POLE_BANNER_REACH: usize = 2;
pub const EROLE_RANGED_CASTER_SUPPORT: usize = 3;

#[inline]
pub const fn ebc6_expert_idx(fam: usize, role: usize) -> usize {
    if fam < EBC_NUM_FAMILIES && role < EBC6_NUM_ROLES {
        fam * EBC6_NUM_ROLES + role
    } else {
        EBC6_NUM_EXPERTS - 1
    }
}

/// Deterministic O(1) role classifier (`0..4`) for EBC6 micro-expert routing.
#[inline]
pub fn infer_enemy_role(a: &FlatActor) -> usize {
    const TAC_SUPPORT_CASTER: u64 = TAC_MON_HEX
        | TAC_MON_CHARM
        | TAC_RF_COMMAND
        | TAC_RF_ENCOURAGE
        | TAC_RF_BLITZKRIEG
        | TAC_CRUS_BLESSING
        | TAC_CRUS_INSPIRATION
        | TAC_CRUS_REDEMPTION
        | TAC_CRUS_CLEANSE
        | TAC_RF_SANGUINE_CURSE
        | TAC_RF_WAIL;
    if a.is_ranged()
        || (a.flags2 & FL2_HAS_FIREARM) != 0
        || (a.flags & FL_HVT_CASTER) != 0
        || (a.skills
            & (SK_RAISE_UNDEAD
                | SK_POSSESS
                | SK_SHAMAN_ROOT
                | SK_INSECTS
                | SK_FIRE_MORTAR
                | SK_LOAD_MORTAR
                | SK_FIRE_HANDGONNE
                | SK_GOBLIN_WHIP))
            != 0
        || a.has_skill_slot(SSID_HORROR)
        || a.has_skill_slot(SSID_MIASMA)
        || a.has_skill_slot(SSID_RF_COMMAND)
        || (a.tac_abil_mask & TAC_SUPPORT_CASTER) != 0
    {
        return EROLE_RANGED_CASTER_SUPPORT;
    }
    if !a.has_shield()
        && (a.pri_max_r >= 2
            || (a.flags2 & FL2_HAS_BANNER) != 0
            || (a.skills & (SK_RALLY | SK_HOOK)) != 0
            || (a.tac_abil_mask & TAC_HOOK_SHIELD) != 0
            || a.has_skill_slot(SSID_REPEL)
            || a.has_skill_slot(SSID_DISARM))
    {
        return EROLE_POLE_BANNER_REACH;
    }
    if a.has_shield() {
        return EROLE_FRONT_SHIELD;
    }
    if a.is_2h()
        || (a.flags & FL_BEAST) != 0
        || (a.flags2 & (FL2_IS_ORC_BERSERKER | FL2_HAS_CHARGE | FL2_IS_ENEMY_GHOST)) != 0
        || a.ap_max >= 11
        || a.init >= 120
    {
        return EROLE_ASSAULT_2H_FLANK;
    }
    EROLE_FRONT_SHIELD
}
pub const EBC_PARAM_COUNT_V1: usize =
    EBC_HIDDEN_DIM_V12 * EBC_FEAT_DIM_V1 + EBC_HIDDEN_DIM_V12 + EBC_HIDDEN_DIM_V12 + 1 + EBC_NUM_FAMILIES_V12 * EBC_NUM_ACT_TYPES;
pub const EBC_PARAM_COUNT_V2: usize =
    EBC_HIDDEN_DIM_V12 * EBC_FEAT_DIM_V2 + EBC_HIDDEN_DIM_V12 + EBC_HIDDEN_DIM_V12 + 1 + EBC_NUM_FAMILIES_V12 * EBC_NUM_ACT_TYPES;
pub const EBC_PARAM_COUNT: usize =
    EBC_HIDDEN_DIM * EBC_FEAT_DIM + EBC_HIDDEN_DIM + EBC_HIDDEN_DIM + 1 + EBC_NUM_FAMILIES * EBC_NUM_ACT_TYPES;

// 11 independent enemy family indices (0..=10)
pub const EFAM_ORCS: usize = 0;
pub const EFAM_NECRO: usize = 1;
pub const EFAM_ANCIENT: usize = 2; // includes Draugr
pub const EFAM_NOBLES: usize = 3;
pub const EFAM_NOMADS: usize = 4;
pub const EFAM_SOUTHERN: usize = 5;
pub const EFAM_BEASTS: usize = 6;
pub const EFAM_GOBLINS: usize = 7;
pub const EFAM_BARBARIANS: usize = 8;
pub const EFAM_BRIGANDS: usize = 9;
pub const EFAM_PALE_CRUSADERS: usize = 10;
pub const EFAM_BEASTS_GOBLINS: usize = EFAM_BEASTS; // Legacy alias for EBC1/EBC2 tests

pub const EBC_FAM_NAMES: [&str; EBC_NUM_FAMILIES] = [
    "Orcs",
    "Necro",
    "Ancient",
    "Nobles",
    "Nomads",
    "Southern",
    "Beasts",
    "Goblins",
    "Barbarians",
    "Brigands",
    "PaleCrusaders",
];

/// Map any of the 11 EBC3 enemy families onto the 7 legacy coarse slots (`0..=6`)
/// used by `base_f[14..21]` and legacy `EBC1`/`EBC2` `fam_act_bias` tables.
#[inline]
pub const fn ebc_coarse_fam(fam: usize) -> usize {
    match fam {
        EFAM_ORCS | EFAM_BARBARIANS => EFAM_ORCS,
        EFAM_NECRO => EFAM_NECRO,
        EFAM_ANCIENT => EFAM_ANCIENT,
        EFAM_NOBLES | EFAM_BRIGANDS | EFAM_PALE_CRUSADERS => EFAM_NOBLES,
        EFAM_NOMADS => EFAM_NOMADS,
        EFAM_SOUTHERN => EFAM_SOUTHERN,
        EFAM_BEASTS | EFAM_GOBLINS => EFAM_BEASTS,
        _ => EFAM_NOBLES,
    }
}

// Canonical Enemy BC Action Types (0..15)
pub const EACT_WAIT_OR_PASS: u8 = 0;
pub const EACT_ATTACK_MELEE: u8 = 1;
pub const EACT_ATTACK_RANGED: u8 = 2;
pub const EACT_MOVE_ADVANCE: u8 = 3;
pub const EACT_MOVE_FLANK: u8 = 4;
pub const EACT_MOVE_RETREAT: u8 = 5;
pub const EACT_SHIELDWALL: u8 = 6;
pub const EACT_CHARGE_OR_LB: u8 = 7;
pub const EACT_HANDGONNE_MORTAR: u8 = 8;
pub const EACT_CC_DEBUFF: u8 = 9;
pub const EACT_MORALE_CASTER: u8 = 10;
pub const EACT_NECRO_SUMMON: u8 = 11;
pub const EACT_AOE_OR_SPECIAL: u8 = 12;
pub const EACT_RECOVER_OR_BREAK: u8 = 13;
pub const EACT_STEP_AND_ATTACK: u8 = 14;
pub const EACT_STEP_AND_SHIELDWALL: u8 = 15;

// Sub-op tags for unambiguous execution
pub const ESUB_NONE: u8 = 0;
pub const ESUB_WAIT: u8 = 1;
pub const ESUB_CHARGE: u8 = 2;
pub const ESUB_LINE_BREAKER: u8 = 3;
pub const ESUB_FIRE_HANDGONNE: u8 = 4;
pub const ESUB_RELOAD: u8 = 5;
pub const ESUB_FIRE_MORTAR: u8 = 6;
pub const ESUB_THROW_DIRT: u8 = 7;
pub const ESUB_THROW_NET: u8 = 8;
pub const ESUB_STUN: u8 = 9;
pub const ESUB_WEB: u8 = 10;
pub const ESUB_SHAMAN_ROOT: u8 = 11;
pub const ESUB_INSECTS: u8 = 12;
pub const ESUB_HORRIFIC_SCREAM: u8 = 13;
pub const ESUB_HORROR: u8 = 14;
pub const ESUB_WARCRY: u8 = 15;
pub const ESUB_RALLY: u8 = 16;
pub const ESUB_RAISE_UNDEAD: u8 = 17;
pub const ESUB_POSSESS: u8 = 18;
pub const ESUB_MIASMA: u8 = 19;
pub const ESUB_AOE_SWEEP: u8 = 20;
pub const ESUB_AOE_SPLIT: u8 = 21;
pub const ESUB_SPLIT_SHIELD: u8 = 22;
pub const ESUB_FLING_BACK: u8 = 23;
pub const ESUB_RECOVER: u8 = 24;
pub const ESUB_BREAK_FREE: u8 = 25;
pub const ESUB_AIMED_SHOT: u8 = 26;
pub const ESUB_PASSING_STEP: u8 = 27;
pub const ESUB_LOAD_MORTAR: u8 = 28;
// Gen 88 EBC3 active skill sub-ops (29..=67)
pub const ESUB_CRUS_SANCTIFY: u8 = 29;
pub const ESUB_CRUS_HOLY_SMITE: u8 = 30;
pub const ESUB_CRUS_INDICTMENT: u8 = 31;
pub const ESUB_CRUS_REDEMPTION: u8 = 32;
pub const ESUB_CRUS_BLESSING: u8 = 33;
pub const ESUB_CRUS_INSPIRATION: u8 = 34;
pub const ESUB_CRUS_MERCY: u8 = 35;
pub const ESUB_CRUS_CLEANSE: u8 = 36;
pub const ESUB_CRUS_FLAGELLATE: u8 = 37;
pub const ESUB_CRUS_ANCESTRAL: u8 = 38;
pub const ESUB_RF_NET_PULL: u8 = 39;
pub const ESUB_RF_BEARDED_BLADE: u8 = 40;
pub const ESUB_RF_FOLLOW_UP: u8 = 41;
pub const ESUB_TAIL_SLAM_STD: u8 = 42;
pub const ESUB_TAIL_SLAM_BIG: u8 = 43;
pub const ESUB_TAIL_SLAM_SPLIT: u8 = 44;
pub const ESUB_RF_BESTIAL_VIGOR: u8 = 45;
pub const ESUB_RF_SANGUINE_CURSE: u8 = 46;
pub const ESUB_RF_WAIL: u8 = 47;
pub const ESUB_SCHRAT_SMALL_ROOT: u8 = 48;
pub const ESUB_BOMB_FIRE: u8 = 49;
pub const ESUB_BOMB_DAZE: u8 = 50;
pub const ESUB_BOMB_ACID: u8 = 51;
pub const ESUB_BOMB_HOLY: u8 = 52;
pub const ESUB_BOMB_GRAVE_CHILL: u8 = 53;
pub const ESUB_VAMPIRE_BITE: u8 = 54;
pub const ESUB_TAUNT: u8 = 55;
pub const ESUB_ZOMBIE_ORC_BITE: u8 = 56;
pub const ESUB_HEAVY_CLEAVE: u8 = 57;
pub const ESUB_GREAT_CLEAVE: u8 = 58;
pub const ESUB_HOOK_SHIELD: u8 = 59;
pub const ESUB_RIPOSTE: u8 = 60;
pub const ESUB_MON_HEX: u8 = 61;
pub const ESUB_MON_CHARM: u8 = 62;
pub const ESUB_MON_SERPENT_HOOK: u8 = 63;
pub const ESUB_MON_GROW_SHIELD: u8 = 64;
pub const ESUB_MON_FEAST: u8 = 65;
pub const ESUB_MON_SWALLOW: u8 = 66;
pub const ESUB_GOBLIN_WHIP: u8 = 67;
// Gen 90 EBC5 turn-level macro & secondary skill sub-ops (68..=89)
pub const ESUB_FOOTWORK: u8 = 68;
pub const ESUB_ROTATION: u8 = 69;
pub const ESUB_DARKFLIGHT: u8 = 70;
pub const ESUB_SWAP_THROW: u8 = 71;
pub const ESUB_SWAP_NET: u8 = 72;
pub const ESUB_SWAP_BOMB: u8 = 73;
pub const ESUB_SWAP_WHIP_DISARM: u8 = 74;
pub const ESUB_ATK_AND_RETREAT: u8 = 75;
pub const ESUB_RELOAD_AND_SHOOT: u8 = 76;
pub const ESUB_STEP_AND_RELOAD: u8 = 77;
pub const ESUB_PUNCTURE: u8 = 78;
pub const ESUB_KNOCK_BACK: u8 = 79;
pub const ESUB_HOOK: u8 = 80;
pub const ESUB_REPEL: u8 = 81;
pub const ESUB_LUNGE: u8 = 82;
pub const ESUB_DISARM: u8 = 83;
pub const ESUB_SPEARWALL: u8 = 84;
pub const ESUB_INDOMITABLE: u8 = 85;
pub const ESUB_ADRENALINE: u8 = 86;
pub const ESUB_DECAPITATE: u8 = 87;
pub const ESUB_OFFICER_CMD: u8 = 88;
pub const ESUB_SCHRAT_UPROOT: u8 = 89;

#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub struct EnemyBcCand {
    pub act_type: u8,
    pub sub_op: u8,
    pub dest_tile: i16,
    pub target_uid: i16,
    pub ap_cost: i8,
    pub fat_cost: i8,
    pub aux_tile: i16, // corpse tile / mortar tile / aim tile / fling dest / bomb tile
}

/// Single-active L1-resident (`~8.9 KB`) per-family expert slice for Gen 90 `EBC5` MoE.
#[repr(C, align(64))]
#[derive(Clone, Debug)]
pub struct EbcExpertV5 {
    pub w1: [[f32; EBC_FEAT_DIM]; EBC5_HIDDEN_DIM],
    pub w1_tail: [[f32; 28]; EBC5_HIDDEN_DIM],
    pub b1: [f32; EBC5_HIDDEN_DIM],
    pub w2: [f32; EBC5_HIDDEN_DIM],
    pub b2: f32,
    pub act_bias: [f32; EBC_NUM_ACT_TYPES],
    pub sub_bias: [f32; EBC5_NUM_SUB_OPS],
    pub temp_calib: f32,
    pub aggro_prob_calib: f32,
}

impl Default for EbcExpertV5 {
    fn default() -> Self {
        Self {
            w1: [[0.0; EBC_FEAT_DIM]; EBC5_HIDDEN_DIM],
            w1_tail: [[0.0; 28]; EBC5_HIDDEN_DIM],
            b1: [0.0; EBC5_HIDDEN_DIM],
            w2: [0.0; EBC5_HIDDEN_DIM],
            b2: 0.0,
            act_bias: [0.0; EBC_NUM_ACT_TYPES],
            sub_bias: [0.0; EBC5_NUM_SUB_OPS],
            temp_calib: 0.55,
            aggro_prob_calib: 0.13,
        }
    }
}

/// Single-active L1d-resident (`28,628 B = 27.96 KB`) two-hidden-layer micro-expert for Gen 91 `EBC6`.
/// Stores `w1[64][76]` split cleanly into `(w1_base[64][24], w1_act[64][16], w1_tail[64][36])` with ZERO duplication!
#[repr(C, align(64))]
#[derive(Clone, Debug)]
pub struct EbcExpertV6 {
    pub w1_base: [[f32; EBC6_BASE_DIM]; EBC6_H1_DIM],
    pub w1_act: [[f32; EBC_NUM_ACT_TYPES]; EBC6_H1_DIM],
    pub w1_tail: [[f32; EBC6_TAIL_DIM]; EBC6_H1_DIM],
    pub b1: [f32; EBC6_H1_DIM],
    pub w2: [[f32; EBC6_H1_DIM]; EBC6_H2_DIM],
    pub b2: [f32; EBC6_H2_DIM],
    pub w3: [f32; EBC6_H2_DIM],
    pub b3: f32,
    pub act_bias: [f32; EBC_NUM_ACT_TYPES],
    pub sub_bias: [f32; EBC5_NUM_SUB_OPS],
    pub temp_pve: f32,
    pub aggro_pve: f32,
    pub temp_mirror: f32,
    pub aggro_mirror: f32,
}

impl Default for EbcExpertV6 {
    fn default() -> Self {
        Self {
            w1_base: [[0.0; EBC6_BASE_DIM]; EBC6_H1_DIM],
            w1_act: [[0.0; EBC_NUM_ACT_TYPES]; EBC6_H1_DIM],
            w1_tail: [[0.0; EBC6_TAIL_DIM]; EBC6_H1_DIM],
            b1: [0.0; EBC6_H1_DIM],
            w2: [[0.0; EBC6_H1_DIM]; EBC6_H2_DIM],
            b2: [0.0; EBC6_H2_DIM],
            w3: [0.0; EBC6_H2_DIM],
            b3: 0.0,
            act_bias: [0.0; EBC_NUM_ACT_TYPES],
            sub_bias: [0.0; EBC5_NUM_SUB_OPS],
            temp_pve: 0.55,
            aggro_pve: 0.13,
            temp_mirror: 0.50,
            aggro_mirror: 0.26,
        }
    }
}

#[derive(Clone, Debug)]
pub struct EnemyBcModel {
    pub feat_dim: usize,
    pub hidden_dim: usize,
    pub num_families: usize,
    pub is_v5_moe: bool,
    pub is_v6_moe: bool,
    pub w1: [[f32; EBC_FEAT_DIM]; EBC_HIDDEN_DIM],
    /// Contiguous cache-packed slice `w1[h][37..64]` (padded to 28 floats) for SIMD-friendly `score_cand_with_base`.
    pub w1_tail: [[f32; 28]; EBC_HIDDEN_DIM],
    pub b1: [f32; EBC_HIDDEN_DIM],
    pub w2: [f32; EBC_HIDDEN_DIM],
    pub b2: f32,
    pub fam_act_bias: [[f32; EBC_NUM_ACT_TYPES]; EBC_NUM_FAMILIES],
    pub experts_v5: Option<Box<[EbcExpertV5; EBC_NUM_FAMILIES]>>,
    pub experts_v6: Option<Box<[EbcExpertV6]>>,
    pub uniform_aggro_v5: Option<f32>,
}

impl Default for EnemyBcModel {
    fn default() -> Self {
        Self {
            feat_dim: EBC_FEAT_DIM,
            hidden_dim: EBC_HIDDEN_DIM,
            num_families: EBC_NUM_FAMILIES,
            is_v5_moe: false,
            is_v6_moe: false,
            w1: [[0.0; EBC_FEAT_DIM]; EBC_HIDDEN_DIM],
            w1_tail: [[0.0; 28]; EBC_HIDDEN_DIM],
            b1: [0.0; EBC_HIDDEN_DIM],
            w2: [0.0; EBC_HIDDEN_DIM],
            b2: 0.0,
            fam_act_bias: [[0.0; EBC_NUM_ACT_TYPES]; EBC_NUM_FAMILIES],
            experts_v5: None,
            experts_v6: None,
            uniform_aggro_v5: None,
        }
    }
}

impl EnemyBcModel {
    /// Construct a legacy `EBC2` (`56 -> 32 -> 1`, 7 families = 7,884 B) model shell.
    pub fn new_v2() -> Self {
        let mut m = Self::default();
        m.feat_dim = EBC_FEAT_DIM_V2;
        m.hidden_dim = EBC_HIDDEN_DIM_V12;
        m.num_families = EBC_NUM_FAMILIES_V12;
        m
    }

    pub fn new_v5() -> Self {
        let mut m = Self::default();
        m.feat_dim = EBC_FEAT_DIM;
        m.hidden_dim = EBC5_HIDDEN_DIM;
        m.num_families = EBC_NUM_FAMILIES;
        m.is_v5_moe = true;
        m.experts_v5 = Some(Box::new(std::array::from_fn(|_| EbcExpertV5::default())));
        m.uniform_aggro_v5 = Some(0.13);
        m
    }

    pub fn new_v6() -> Self {
        let mut m = Self::default();
        m.feat_dim = EBC6_FEAT_DIM;
        m.hidden_dim = EBC6_H1_DIM;
        m.num_families = EBC_NUM_FAMILIES;
        m.is_v6_moe = true;
        // Allocate directly on the heap via Vec::into_boxed_slice to avoid ~1.29 MB stack frame!
        m.experts_v6 = Some(vec![EbcExpertV6::default(); EBC6_NUM_EXPERTS].into_boxed_slice());
        m
    }

    pub fn from_bytes(bytes: &[u8]) -> Result<Self, String> {
        if bytes.len() < 8 {
            return Err("enemy_bc bin too short (<8 bytes)".to_string());
        }
        if &bytes[0..4] == EBC6_MAGIC {
            let ver = u32::from_le_bytes([bytes[4], bytes[5], bytes[6], bytes[7]]);
            if ver != EBC6_VERSION {
                return Err(format!("enemy_bc EBC6 unsupported version {ver}"));
            }
            let need = 8 + EBC6_NUM_EXPERTS * EBC6_EXPERT_FLOATS * 4;
            if bytes.len() < need {
                return Err(format!("enemy_bc EBC6 bin too short: {} < {}", bytes.len(), need));
            }
            let mut off = 8usize;
            let mut next_f = || -> f32 {
                let v = f32::from_le_bytes([bytes[off], bytes[off + 1], bytes[off + 2], bytes[off + 3]]);
                off += 4;
                v
            };
            let mut m = Self::new_v6();
            let exps = m.experts_v6.as_mut().unwrap();
            for ei in 0..EBC6_NUM_EXPERTS {
                let e = &mut exps[ei];
                for h in 0..EBC6_H1_DIM {
                    for j in 0..EBC6_BASE_DIM {
                        e.w1_base[h][j] = next_f();
                    }
                    for j in 0..EBC_NUM_ACT_TYPES {
                        e.w1_act[h][j] = next_f();
                    }
                    for j in 0..EBC6_TAIL_DIM {
                        e.w1_tail[h][j] = next_f();
                    }
                }
                for h in 0..EBC6_H1_DIM {
                    e.b1[h] = next_f();
                }
                for j in 0..EBC6_H2_DIM {
                    for h in 0..EBC6_H1_DIM {
                        e.w2[j][h] = next_f();
                    }
                }
                for j in 0..EBC6_H2_DIM {
                    e.b2[j] = next_f();
                }
                for j in 0..EBC6_H2_DIM {
                    e.w3[j] = next_f();
                }
                e.b3 = next_f();
                for a in 0..EBC_NUM_ACT_TYPES {
                    e.act_bias[a] = next_f();
                }
                for s in 0..EBC5_NUM_SUB_OPS {
                    e.sub_bias[s] = next_f();
                }
                let tp = next_f();
                let ap = next_f();
                let tm = next_f();
                let am = next_f();
                e.temp_pve = if tp.is_finite() && tp >= 0.10 { tp.clamp(0.10, 2.0) } else { 0.55 };
                e.aggro_pve = if ap.is_finite() { ap.clamp(0.0, 0.50) } else { 0.13 };
                e.temp_mirror = if tm.is_finite() && tm >= 0.10 { tm.clamp(0.10, 2.0) } else { 0.50 };
                e.aggro_mirror = if am.is_finite() { am.clamp(0.0, 0.50) } else { 0.26 };
            }
            return Ok(m);
        }
        if &bytes[0..4] == EBC5_MAGIC {
            let ver = u32::from_le_bytes([bytes[4], bytes[5], bytes[6], bytes[7]]);
            if ver != EBC5_VERSION {
                return Err(format!("enemy_bc EBC5 unsupported version {ver}"));
            }
            let need = 8 + EBC_NUM_FAMILIES * EBC5_EXPERT_FLOATS * 4;
            if bytes.len() < need {
                return Err(format!("enemy_bc EBC5 bin too short: {} < {}", bytes.len(), need));
            }
            let mut off = 8usize;
            let mut next_f = || -> f32 {
                let v = f32::from_le_bytes([bytes[off], bytes[off + 1], bytes[off + 2], bytes[off + 3]]);
                off += 4;
                v
            };
            let mut m = Self::new_v5();
            let exps = m.experts_v5.as_mut().unwrap();
            for fam in 0..EBC_NUM_FAMILIES {
                let e = &mut exps[fam];
                for h in 0..EBC5_HIDDEN_DIM {
                    for j in 0..EBC_FEAT_DIM {
                        let v = next_f();
                        e.w1[h][j] = v;
                        if j >= 37 && j - 37 < 28 {
                            e.w1_tail[h][j - 37] = v;
                        }
                    }
                }
                for h in 0..EBC5_HIDDEN_DIM {
                    e.b1[h] = next_f();
                }
                for h in 0..EBC5_HIDDEN_DIM {
                    e.w2[h] = next_f();
                }
                e.b2 = next_f();
                for a in 0..EBC_NUM_ACT_TYPES {
                    e.act_bias[a] = next_f();
                }
                for s in 0..EBC5_NUM_SUB_OPS {
                    e.sub_bias[s] = next_f();
                }
                let tc = next_f();
                let ap = next_f();
                e.temp_calib = if tc.is_finite() && tc >= 0.10 { tc.clamp(0.10, 2.0) } else { 0.55 };
                e.aggro_prob_calib = if ap.is_finite() { ap.clamp(0.0, 0.50) } else { 0.13 };
            }
            let ap0 = exps[0].aggro_prob_calib;
            let all_same = exps.iter().all(|e| (e.aggro_prob_calib - ap0).abs() < 1e-6);
            m.uniform_aggro_v5 = if all_same { Some(ap0) } else { None };
            return Ok(m);
        }
        let (fdim, hdim, nfam, need_params) = if &bytes[0..4] == EBC_MAGIC {
            let ver = u32::from_le_bytes([bytes[4], bytes[5], bytes[6], bytes[7]]);
            if ver != 3 {
                return Err(format!("enemy_bc EBC3 unsupported version {ver}"));
            }
            (EBC_FEAT_DIM, EBC_HIDDEN_DIM, EBC_NUM_FAMILIES, EBC_PARAM_COUNT)
        } else if &bytes[0..4] == EBC_MAGIC_V2 {
            let ver = u32::from_le_bytes([bytes[4], bytes[5], bytes[6], bytes[7]]);
            if ver != 2 {
                return Err(format!("enemy_bc EBC2 unsupported version {ver}"));
            }
            (EBC_FEAT_DIM_V2, EBC_HIDDEN_DIM_V12, EBC_NUM_FAMILIES_V12, EBC_PARAM_COUNT_V2)
        } else if &bytes[0..4] == EBC_MAGIC_V1 {
            let ver = u32::from_le_bytes([bytes[4], bytes[5], bytes[6], bytes[7]]);
            if ver != 1 {
                return Err(format!("enemy_bc EBC1 unsupported version {ver}"));
            }
            (EBC_FEAT_DIM_V1, EBC_HIDDEN_DIM_V12, EBC_NUM_FAMILIES_V12, EBC_PARAM_COUNT_V1)
        } else {
            return Err("enemy_bc bad magic (expected EBC1, EBC2, EBC3, EBC5, or EBC6)".to_string());
        };
        let need = 8 + need_params * 4;
        if bytes.len() < need {
            return Err(format!("enemy_bc bin too short: {} < {}", bytes.len(), need));
        }
        let mut off = 8usize;
        let mut next_f = || -> f32 {
            let v = f32::from_le_bytes([bytes[off], bytes[off + 1], bytes[off + 2], bytes[off + 3]]);
            off += 4;
            v
        };
        let mut m = Self::default();
        m.feat_dim = fdim;
        m.hidden_dim = hdim;
        m.num_families = nfam;
        for h in 0..hdim {
            for j in 0..fdim {
                let v = next_f();
                m.w1[h][j] = v;
                if j >= 37 && j - 37 < 28 {
                    m.w1_tail[h][j - 37] = v;
                }
            }
        }
        for h in 0..hdim {
            m.b1[h] = next_f();
        }
        for h in 0..hdim {
            m.w2[h] = next_f();
        }
        m.b2 = next_f();
        for f in 0..nfam {
            for a in 0..EBC_NUM_ACT_TYPES {
                m.fam_act_bias[f][a] = next_f();
            }
        }
        Ok(m)
    }

    pub fn to_bytes(&self) -> Vec<u8> {
        if self.is_v6_moe {
            if let Some(exps) = self.experts_v6.as_ref() {
                let mut out = Vec::with_capacity(8 + EBC6_NUM_EXPERTS * EBC6_EXPERT_FLOATS * 4);
                out.extend_from_slice(EBC6_MAGIC);
                out.extend_from_slice(&EBC6_VERSION.to_le_bytes());
                for ei in 0..EBC6_NUM_EXPERTS {
                    let e = &exps[ei];
                    for h in 0..EBC6_H1_DIM {
                        for j in 0..EBC6_BASE_DIM {
                            out.extend_from_slice(&e.w1_base[h][j].to_le_bytes());
                        }
                        for j in 0..EBC_NUM_ACT_TYPES {
                            out.extend_from_slice(&e.w1_act[h][j].to_le_bytes());
                        }
                        for j in 0..EBC6_TAIL_DIM {
                            out.extend_from_slice(&e.w1_tail[h][j].to_le_bytes());
                        }
                    }
                    for h in 0..EBC6_H1_DIM {
                        out.extend_from_slice(&e.b1[h].to_le_bytes());
                    }
                    for j in 0..EBC6_H2_DIM {
                        for h in 0..EBC6_H1_DIM {
                            out.extend_from_slice(&e.w2[j][h].to_le_bytes());
                        }
                    }
                    for j in 0..EBC6_H2_DIM {
                        out.extend_from_slice(&e.b2[j].to_le_bytes());
                    }
                    for j in 0..EBC6_H2_DIM {
                        out.extend_from_slice(&e.w3[j].to_le_bytes());
                    }
                    out.extend_from_slice(&e.b3.to_le_bytes());
                    for a in 0..EBC_NUM_ACT_TYPES {
                        out.extend_from_slice(&e.act_bias[a].to_le_bytes());
                    }
                    for s in 0..EBC5_NUM_SUB_OPS {
                        out.extend_from_slice(&e.sub_bias[s].to_le_bytes());
                    }
                    out.extend_from_slice(&e.temp_pve.to_le_bytes());
                    out.extend_from_slice(&e.aggro_pve.to_le_bytes());
                    out.extend_from_slice(&e.temp_mirror.to_le_bytes());
                    out.extend_from_slice(&e.aggro_mirror.to_le_bytes());
                }
                return out;
            }
        }
        if self.is_v5_moe {
            if let Some(exps) = self.experts_v5.as_ref() {
                let mut out = Vec::with_capacity(8 + EBC_NUM_FAMILIES * EBC5_EXPERT_FLOATS * 4);
                out.extend_from_slice(EBC5_MAGIC);
                out.extend_from_slice(&EBC5_VERSION.to_le_bytes());
                for fam in 0..EBC_NUM_FAMILIES {
                    let e = &exps[fam];
                    for h in 0..EBC5_HIDDEN_DIM {
                        for j in 0..EBC_FEAT_DIM {
                            out.extend_from_slice(&e.w1[h][j].to_le_bytes());
                        }
                    }
                    for h in 0..EBC5_HIDDEN_DIM {
                        out.extend_from_slice(&e.b1[h].to_le_bytes());
                    }
                    for h in 0..EBC5_HIDDEN_DIM {
                        out.extend_from_slice(&e.w2[h].to_le_bytes());
                    }
                    out.extend_from_slice(&e.b2.to_le_bytes());
                    for a in 0..EBC_NUM_ACT_TYPES {
                        out.extend_from_slice(&e.act_bias[a].to_le_bytes());
                    }
                    for s in 0..EBC5_NUM_SUB_OPS {
                        out.extend_from_slice(&e.sub_bias[s].to_le_bytes());
                    }
                    out.extend_from_slice(&e.temp_calib.to_le_bytes());
                    out.extend_from_slice(&e.aggro_prob_calib.to_le_bytes());
                }
                return out;
            }
        }
        let (magic, ver, fdim, hdim, nfam, params) = if self.feat_dim <= EBC_FEAT_DIM_V1 && self.hidden_dim <= EBC_HIDDEN_DIM_V12 {
            (EBC_MAGIC_V1, 1u32, EBC_FEAT_DIM_V1, EBC_HIDDEN_DIM_V12, EBC_NUM_FAMILIES_V12, EBC_PARAM_COUNT_V1)
        } else if self.feat_dim <= EBC_FEAT_DIM_V2 && self.hidden_dim <= EBC_HIDDEN_DIM_V12 && self.num_families <= EBC_NUM_FAMILIES_V12 {
            (EBC_MAGIC_V2, 2u32, EBC_FEAT_DIM_V2, EBC_HIDDEN_DIM_V12, EBC_NUM_FAMILIES_V12, EBC_PARAM_COUNT_V2)
        } else {
            (EBC_MAGIC, 3u32, EBC_FEAT_DIM, EBC_HIDDEN_DIM, EBC_NUM_FAMILIES, EBC_PARAM_COUNT)
        };
        let mut out = Vec::with_capacity(8 + params * 4);
        out.extend_from_slice(magic);
        out.extend_from_slice(&ver.to_le_bytes());
        for h in 0..hdim {
            for j in 0..fdim {
                out.extend_from_slice(&self.w1[h][j].to_le_bytes());
            }
        }
        for h in 0..hdim {
            out.extend_from_slice(&self.b1[h].to_le_bytes());
        }
        for h in 0..hdim {
            out.extend_from_slice(&self.w2[h].to_le_bytes());
        }
        out.extend_from_slice(&self.b2.to_le_bytes());
        for f in 0..nfam {
            for a in 0..EBC_NUM_ACT_TYPES {
                out.extend_from_slice(&self.fam_act_bias[f][a].to_le_bytes());
            }
        }
        out
    }

    #[inline]
    pub fn expert_v5_runtime_params(&self, fam: usize) -> Option<(f32, f32)> {
        if !self.is_v5_moe {
            return None;
        }
        let exps = self.experts_v5.as_ref()?;
        let e = &exps[fam.min(EBC_NUM_FAMILIES - 1)];
        Some((e.temp_calib, e.aggro_prob_calib))
    }

    #[inline]
    pub fn expert_v6_runtime_params(&self, fam: usize, role: usize, is_mirror: bool) -> Option<(f32, f32)> {
        if !self.is_v6_moe {
            return None;
        }
        let exps = self.experts_v6.as_ref()?;
        let e = &exps[ebc6_expert_idx(fam, role)];
        if is_mirror {
            Some((e.temp_mirror, e.aggro_mirror))
        } else {
            Some((e.temp_pve, e.aggro_pve))
        }
    }

    /// Precompute the 24 turn-shared base features into 64 H1 pre-activations ONCE per microstep for EBC6.
    #[inline]
    pub fn precompute_turn_hidden_v6(&self, base_f_v6: &[f32; EBC6_BASE_DIM], fam: usize, role: usize) -> [f32; EBC6_H1_DIM] {
        let mut bz = [0.0f32; EBC6_H1_DIM];
        if let Some(exps) = self.experts_v6.as_ref() {
            let e = &exps[ebc6_expert_idx(fam, role)];
            for h in 0..EBC6_H1_DIM {
                let row = &e.w1_base[h];
                let mut s0 = 0.0f32;
                let mut s1 = 0.0f32;
                let mut s2 = 0.0f32;
                let mut s3 = 0.0f32;
                let mut k = 0usize;
                while k < EBC6_BASE_DIM {
                    s0 += row[k] * base_f_v6[k];
                    s1 += row[k + 1] * base_f_v6[k + 1];
                    s2 += row[k + 2] * base_f_v6[k + 2];
                    s3 += row[k + 3] * base_f_v6[k + 3];
                    k += 4;
                }
                bz[h] = e.b1[h] + (s0 + s1) + (s2 + s3);
            }
        }
        bz
    }

    #[cfg(any(target_arch = "x86", target_arch = "x86_64"))]
    #[target_feature(enable = "avx2", enable = "fma")]
    unsafe fn score_cand_tail_v6_avx2(
        e: &EbcExpertV6,
        act_type: usize,
        sub_op: usize,
        base_z: &[f32; EBC6_H1_DIM],
        tail: &[f32; EBC6_TAIL_DIM],
    ) -> f32 {
        #[cfg(target_arch = "x86")]
        use std::arch::x86::*;
        #[cfg(target_arch = "x86_64")]
        use std::arch::x86_64::*;

        let mut h1 = [0.0f32; EBC6_H1_DIM];
        let act_ok = act_type < EBC_NUM_ACT_TYPES;
        let t0 = _mm256_loadu_ps(tail.as_ptr());
        let t1 = _mm256_loadu_ps(tail.as_ptr().add(8));
        let t2 = _mm256_loadu_ps(tail.as_ptr().add(16));
        let t3 = _mm256_loadu_ps(tail.as_ptr().add(24));
        let t4 = _mm_loadu_ps(tail.as_ptr().add(32));

        for h in 0..EBC6_H1_DIM {
            let wp = e.w1_tail[h].as_ptr();
            let v0 = _mm256_mul_ps(_mm256_loadu_ps(wp), t0);
            let v1 = _mm256_fmadd_ps(_mm256_loadu_ps(wp.add(8)), t1, v0);
            let v2 = _mm256_fmadd_ps(_mm256_loadu_ps(wp.add(16)), t2, v1);
            let v3 = _mm256_fmadd_ps(_mm256_loadu_ps(wp.add(24)), t3, v2);
            let lo = _mm256_castps256_ps128(v3);
            let hi = _mm256_extractf128_ps(v3, 1);
            let s4 = _mm_fmadd_ps(_mm_loadu_ps(wp.add(32)), t4, _mm_add_ps(lo, hi));
            let shuf = _mm_movehdup_ps(s4);
            let sums = _mm_add_ps(s4, shuf);
            let shuf2 = _mm_movehl_ps(shuf, sums);
            let dot = _mm_cvtss_f32(_mm_add_ss(sums, shuf2));
            let mut z = base_z[h] + dot;
            if act_ok {
                z += e.w1_act[h][act_type];
            }
            h1[h] = if z > 0.0 { z } else { 0.0 };
        }

        let mut acc = e.b3;
        if act_ok {
            acc += e.act_bias[act_type];
        }
        if sub_op < EBC5_NUM_SUB_OPS {
            acc += e.sub_bias[sub_op];
        }
        let h0 = _mm256_loadu_ps(h1.as_ptr());
        let h1v = _mm256_loadu_ps(h1.as_ptr().add(8));
        let h2v = _mm256_loadu_ps(h1.as_ptr().add(16));
        let h3v = _mm256_loadu_ps(h1.as_ptr().add(24));
        let h4v = _mm256_loadu_ps(h1.as_ptr().add(32));
        let h5v = _mm256_loadu_ps(h1.as_ptr().add(40));
        let h6v = _mm256_loadu_ps(h1.as_ptr().add(48));
        let h7v = _mm256_loadu_ps(h1.as_ptr().add(56));
        for j in 0..EBC6_H2_DIM {
            let wp = e.w2[j].as_ptr();
            let mut a0 = _mm256_mul_ps(_mm256_loadu_ps(wp), h0);
            let mut a1 = _mm256_mul_ps(_mm256_loadu_ps(wp.add(8)), h1v);
            a0 = _mm256_fmadd_ps(_mm256_loadu_ps(wp.add(16)), h2v, a0);
            a1 = _mm256_fmadd_ps(_mm256_loadu_ps(wp.add(24)), h3v, a1);
            a0 = _mm256_fmadd_ps(_mm256_loadu_ps(wp.add(32)), h4v, a0);
            a1 = _mm256_fmadd_ps(_mm256_loadu_ps(wp.add(40)), h5v, a1);
            a0 = _mm256_fmadd_ps(_mm256_loadu_ps(wp.add(48)), h6v, a0);
            a1 = _mm256_fmadd_ps(_mm256_loadu_ps(wp.add(56)), h7v, a1);
            let s8 = _mm256_add_ps(a0, a1);
            let s4 = _mm_add_ps(_mm256_castps256_ps128(s8), _mm256_extractf128_ps(s8, 1));
            let shuf = _mm_movehdup_ps(s4);
            let sums = _mm_add_ps(s4, shuf);
            let shuf2 = _mm_movehl_ps(shuf, sums);
            let z2 = e.b2[j] + _mm_cvtss_f32(_mm_add_ss(sums, shuf2));
            if z2 > 0.0 {
                acc += e.w3[j] * z2;
            }
        }
        acc
    }

    #[inline]
    pub fn score_cand_tail_v6_scalar(
        e: &EbcExpertV6,
        act_type: usize,
        sub_op: usize,
        base_z: &[f32; EBC6_H1_DIM],
        tail: &[f32; EBC6_TAIL_DIM],
    ) -> f32 {
        let mut h1 = [0.0f32; EBC6_H1_DIM];
        let act_ok = act_type < EBC_NUM_ACT_TYPES;
        for h in 0..EBC6_H1_DIM {
            let wt = &e.w1_tail[h];
            let mut s0 = 0.0f32;
            let mut s1 = 0.0f32;
            let mut s2 = 0.0f32;
            let mut s3 = 0.0f32;
            let mut k = 0usize;
            while k < EBC6_TAIL_DIM {
                s0 += wt[k] * tail[k];
                s1 += wt[k + 1] * tail[k + 1];
                s2 += wt[k + 2] * tail[k + 2];
                s3 += wt[k + 3] * tail[k + 3];
                k += 4;
            }
            let mut z = base_z[h] + (s0 + s1) + (s2 + s3);
            if act_ok {
                z += e.w1_act[h][act_type];
            }
            h1[h] = if z > 0.0 { z } else { 0.0 };
        }
        let mut acc = e.b3;
        if act_ok {
            acc += e.act_bias[act_type];
        }
        if sub_op < EBC5_NUM_SUB_OPS {
            acc += e.sub_bias[sub_op];
        }
        for j in 0..EBC6_H2_DIM {
            let w2r = &e.w2[j];
            let mut s0 = 0.0f32;
            let mut s1 = 0.0f32;
            let mut s2 = 0.0f32;
            let mut s3 = 0.0f32;
            let mut k = 0usize;
            while k < EBC6_H1_DIM {
                s0 += w2r[k] * h1[k];
                s1 += w2r[k + 1] * h1[k + 1];
                s2 += w2r[k + 2] * h1[k + 2];
                s3 += w2r[k + 3] * h1[k + 3];
                k += 4;
            }
            let z2 = e.b2[j] + (s0 + s1) + (s2 + s3);
            if z2 > 0.0 {
                acc += e.w3[j] * z2;
            }
        }
        acc
    }

    /// Ultra-fast AVX2+FMA L1d-resident EBC6 candidate scoring from precomputed `base_z[64]` and `tail[36]`.
    #[inline]
    pub fn score_cand_tail_v6(
        &self,
        fam: usize,
        role: usize,
        act_type: usize,
        sub_op: usize,
        base_z: &[f32; EBC6_H1_DIM],
        tail: &[f32; EBC6_TAIL_DIM],
    ) -> f32 {
        let Some(exps) = self.experts_v6.as_ref() else {
            return 0.0;
        };
        let e = &exps[ebc6_expert_idx(fam, role)];
        #[cfg(any(target_arch = "x86", target_arch = "x86_64"))]
        {
            if is_x86_feature_detected!("avx2") && is_x86_feature_detected!("fma") {
                // SAFETY: runtime-guarded by avx2 + fma feature detection; all slices have fixed sizes 36 and 64.
                return unsafe { Self::score_cand_tail_v6_avx2(e, act_type, sub_op, base_z, tail) };
            }
        }
        Self::score_cand_tail_v6_scalar(e, act_type, sub_op, base_z, tail)
    }

    /// Full 76-dim EBC6 candidate scorer (for parity verification and standalone evaluation).
    #[inline]
    pub fn score_cand_v6(
        &self,
        fam: usize,
        role: usize,
        act_type: usize,
        sub_op: usize,
        feat: &[f32; EBC6_FEAT_DIM],
    ) -> f32 {
        let mut base = [0.0f32; EBC6_BASE_DIM];
        base.copy_from_slice(&feat[..EBC6_BASE_DIM]);
        let mut tail = [0.0f32; EBC6_TAIL_DIM];
        tail.copy_from_slice(&feat[EBC6_BASE_DIM + EBC_NUM_ACT_TYPES..EBC6_FEAT_DIM]);
        let bz = self.precompute_turn_hidden_v6(&base, fam, role);
        self.score_cand_tail_v6(fam, role, act_type, sub_op, &bz, &tail)
    }

    /// Ultra-fast pure-CPU stack forward pass supporting EBC1/EBC2/EBC3 and EBC5 MoE (with `sub_op`).
    #[inline]
    pub fn score_cand_v5(&self, fam: usize, act_type: usize, sub_op: usize, feat: &[f32; EBC_FEAT_DIM]) -> f32 {
        if self.is_v5_moe {
            if let Some(exps) = self.experts_v5.as_ref() {
                let e = &exps[fam.min(EBC_NUM_FAMILIES - 1)];
                let mut acc = e.b2;
                if act_type < EBC_NUM_ACT_TYPES {
                    acc += e.act_bias[act_type];
                }
                if sub_op < EBC5_NUM_SUB_OPS {
                    acc += e.sub_bias[sub_op];
                }
                for h in 0..EBC5_HIDDEN_DIM {
                    let row = &e.w1[h];
                    let mut s0 = 0.0f32;
                    let mut s1 = 0.0f32;
                    let mut s2 = 0.0f32;
                    let mut s3 = 0.0f32;
                    let mut k = 0usize;
                    while k < EBC_FEAT_DIM {
                        s0 += row[k] * feat[k];
                        s1 += row[k + 1] * feat[k + 1];
                        s2 += row[k + 2] * feat[k + 2];
                        s3 += row[k + 3] * feat[k + 3];
                        k += 4;
                    }
                    let z = e.b1[h] + (s0 + s1) + (s2 + s3);
                    if z > 0.0 {
                        acc += e.w2[h] * z;
                    }
                }
                return acc;
            }
        }
        self.score_cand(fam, act_type, feat)
    }

    /// Ultra-fast pure-CPU stack forward pass (zero allocations, supports EBC1/EBC2/EBC3/EBC5).
    #[inline]
    pub fn score_cand(&self, fam: usize, act_type: usize, feat: &[f32; EBC_FEAT_DIM]) -> f32 {
        if self.is_v5_moe {
            return self.score_cand_v5(fam, act_type, 0, feat);
        }
        let mut acc = self.b2;
        let eff_fam = if self.num_families <= EBC_NUM_FAMILIES_V12 {
            ebc_coarse_fam(fam)
        } else {
            fam
        };
        if eff_fam < self.num_families && act_type < EBC_NUM_ACT_TYPES {
            acc += self.fam_act_bias[eff_fam][act_type];
        }
        let fdim = self.feat_dim.min(EBC_FEAT_DIM);
        let hdim = self.hidden_dim.min(EBC_HIDDEN_DIM);
        for h in 0..hdim {
            let mut z = self.b1[h];
            let row = &self.w1[h];
            for j in 0..fdim {
                z += row[j] * feat[j];
            }
            if z > 0.0 {
                acc += self.w2[h] * z;
            }
        }
        acc
    }

    /// Precompute the 21 actor+context hidden pre-activations ONCE per turn for EBC5 MoE (32 hidden units!).
    #[inline]
    pub fn precompute_turn_hidden_v5(&self, base_f_v5: &[f32; 21], fam: usize) -> [f32; EBC5_HIDDEN_DIM] {
        let mut bz = [0.0f32; EBC5_HIDDEN_DIM];
        if let Some(exps) = self.experts_v5.as_ref() {
            let e = &exps[fam.min(EBC_NUM_FAMILIES - 1)];
            for h in 0..EBC5_HIDDEN_DIM {
                let row = &e.w1[h];
                let mut z = e.b1[h];
                for j in 0..21 {
                    z += row[j] * base_f_v5[j];
                }
                bz[h] = z;
            }
        }
        bz
    }

    /// Bit-exact fast candidate scoring for EBC5 MoE directly from pre-packed 28-float tail (`feat[37..64]`).
    #[inline]
    pub fn score_cand_tail_v5(
        &self,
        fam: usize,
        act_type: usize,
        sub_op: usize,
        base_z: &[f32; EBC5_HIDDEN_DIM],
        ft: &[f32; 28],
    ) -> f32 {
        let Some(exps) = self.experts_v5.as_ref() else {
            return 0.0;
        };
        let e = &exps[fam.min(EBC_NUM_FAMILIES - 1)];
        let mut acc = e.b2;
        if act_type < EBC_NUM_ACT_TYPES {
            acc += e.act_bias[act_type];
        }
        if sub_op < EBC5_NUM_SUB_OPS {
            acc += e.sub_bias[sub_op];
        }
        let act_ok = act_type < EBC_NUM_ACT_TYPES;
        for h in 0..EBC5_HIDDEN_DIM {
            let mut z = base_z[h];
            if act_ok {
                z += e.w1[h][21 + act_type];
            }
            let wt = &e.w1_tail[h];
            let mut s0 = 0.0f32;
            let mut s1 = 0.0f32;
            let mut s2 = 0.0f32;
            let mut s3 = 0.0f32;
            let mut k = 0usize;
            while k < 28 {
                s0 += wt[k] * ft[k];
                s1 += wt[k + 1] * ft[k + 1];
                s2 += wt[k + 2] * ft[k + 2];
                s3 += wt[k + 3] * ft[k + 3];
                k += 4;
            }
            z += (s0 + s1) + (s2 + s3);
            if z > 0.0 {
                acc += e.w2[h] * z;
            }
        }
        acc
    }

    /// Bit-exact fast candidate scoring for EBC5 MoE (`32 x 28` FMAs = 33.3% fewer MACs than EBC3!).
    #[inline]
    pub fn score_cand_with_base_v5(
        &self,
        fam: usize,
        act_type: usize,
        sub_op: usize,
        base_z: &[f32; EBC5_HIDDEN_DIM],
        feat: &[f32; EBC_FEAT_DIM],
    ) -> f32 {
        let mut ft = [0.0f32; 28];
        ft[..27].copy_from_slice(&feat[37..64]);
        self.score_cand_tail_v5(fam, act_type, sub_op, base_z, &ft)
    }

    /// Precompute the 21 actor+coarse-family hidden pre-activations ONCE per turn (bit-exact with `score_cand`!).
    #[inline]
    pub fn precompute_turn_hidden(&self, base_f: &[f32; 21], fam: usize) -> [f32; EBC_HIDDEN_DIM] {
        let mut bz = [0.0f32; EBC_HIDDEN_DIM];
        let cf = ebc_coarse_fam(fam);
        let fam_ok = cf < EBC_NUM_FAMILIES_V12;
        let hdim = self.hidden_dim.min(EBC_HIDDEN_DIM);
        for h in 0..hdim {
            let row = &self.w1[h];
            let mut z = self.b1[h];
            for j in 0..14 {
                z += row[j] * base_f[j];
            }
            if fam_ok {
                z += row[14 + cf];
            }
            bz[h] = z;
        }
        bz
    }

    /// Bit-exact fast candidate scoring for legacy EBC1/2/3 directly from pre-packed 28-float tail (`feat[37..64]`).
    #[inline]
    pub fn score_cand_tail(
        &self,
        fam: usize,
        act_type: usize,
        base_z: &[f32; EBC_HIDDEN_DIM],
        ft: &[f32; 28],
    ) -> f32 {
        let mut acc = self.b2;
        let eff_fam = if self.num_families <= EBC_NUM_FAMILIES_V12 {
            ebc_coarse_fam(fam)
        } else {
            fam
        };
        if eff_fam < self.num_families && act_type < EBC_NUM_ACT_TYPES {
            acc += self.fam_act_bias[eff_fam][act_type];
        }
        let act_ok = act_type < EBC_NUM_ACT_TYPES;
        if self.feat_dim == EBC_FEAT_DIM && self.hidden_dim == EBC_HIDDEN_DIM {
            for h in 0..EBC_HIDDEN_DIM {
                let mut z = base_z[h];
                if act_ok {
                    z += self.w1[h][21 + act_type];
                }
                let wt = &self.w1_tail[h];
                let mut s0 = 0.0f32;
                let mut s1 = 0.0f32;
                let mut s2 = 0.0f32;
                let mut s3 = 0.0f32;
                let mut k = 0usize;
                while k < 28 {
                    s0 += wt[k] * ft[k];
                    s1 += wt[k + 1] * ft[k + 1];
                    s2 += wt[k + 2] * ft[k + 2];
                    s3 += wt[k + 3] * ft[k + 3];
                    k += 4;
                }
                z += (s0 + s1) + (s2 + s3);
                if z > 0.0 {
                    acc += self.w2[h] * z;
                }
            }
            return acc;
        }
        let fdim = self.feat_dim.min(EBC_FEAT_DIM);
        let hdim = self.hidden_dim.min(EBC_HIDDEN_DIM);
        let t_len = fdim.saturating_sub(37).min(27);
        for h in 0..hdim {
            let mut z = base_z[h];
            if act_ok {
                z += self.w1[h][21 + act_type];
            }
            let wt = &self.w1_tail[h];
            for k in 0..t_len {
                z += wt[k] * ft[k];
            }
            if z > 0.0 {
                acc += self.w2[h] * z;
            }
        }
        acc
    }

    /// Bit-exact fast candidate scoring reusing `precompute_turn_hidden` (27 FMAs/h for EBC3, 19 for EBC2, 11 for EBC1!).
    #[inline]
    pub fn score_cand_with_base(
        &self,
        fam: usize,
        act_type: usize,
        base_z: &[f32; EBC_HIDDEN_DIM],
        feat: &[f32; EBC_FEAT_DIM],
    ) -> f32 {
        let mut ft = [0.0f32; 28];
        ft[..27].copy_from_slice(&feat[37..64]);
        self.score_cand_tail(fam, act_type, base_z, &ft)
    }
}

static GLOBAL_EBC: RwLock<Option<Arc<EnemyBcModel>>> = RwLock::new(None);
/// Fast lock-free presence bit paired with `GLOBAL_EBC` so regime checks avoid read-lock + Arc churn.
static EBC_LOADED: AtomicBool = AtomicBool::new(false);
/// Optional decoupled outer ground-truth Enemy BC model for fair inner-vs-inner A/B benchmarking.
static GLOBAL_OUTER_EBC: RwLock<Option<Arc<EnemyBcModel>>> = RwLock::new(None);
static OUTER_EBC_LOADED: AtomicBool = AtomicBool::new(false);
/// Gen 86 runtime temperature (milli-units, default 550 = 0.55; sharper than Gen 85's 0.70).
static EBC_TEMP_MILLIS: AtomicU32 = AtomicU32::new(550);
/// Gen 86 runtime aggro mix ratio (milli-units, default 300 = 0.30 -> 70% EBC + 30% Aggro).
static EBC_AGGRO_PROB_MILLIS: AtomicU32 = AtomicU32::new(300);

/// Serializes unit tests that mutate/read global EBC state or measure single-core EBC overhead.
#[cfg(test)]
pub static EBC_TEST_LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());

#[cfg(test)]
pub fn lock_ebc_for_test() -> std::sync::MutexGuard<'static, ()> {
    EBC_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner())
}

#[inline]
pub fn has_enemy_bc_model() -> bool {
    EBC_LOADED.load(Ordering::Acquire)
}

#[inline]
pub fn get_ebc_temp() -> f32 {
    (EBC_TEMP_MILLIS.load(Ordering::Relaxed) as f32) * 0.001
}

#[inline]
pub fn get_ebc_aggro_prob() -> f32 {
    (EBC_AGGRO_PROB_MILLIS.load(Ordering::Relaxed) as f32) * 0.001
}

pub fn set_ebc_runtime_params(temp: f32, aggro_prob: f32) {
    let tm = (temp.clamp(0.05, 2.0) * 1000.0).round() as u32;
    let am = (aggro_prob.clamp(0.0, 1.0) * 1000.0).round() as u32;
    EBC_TEMP_MILLIS.store(tm, Ordering::Relaxed);
    EBC_AGGRO_PROB_MILLIS.store(am, Ordering::Relaxed);
}

pub fn load_enemy_bc_file(path: &str) -> Result<(), String> {
    let bytes = std::fs::read(path).map_err(|e| format!("read {path}: {e}"))?;
    load_enemy_bc_bytes(&bytes)
}

pub fn load_enemy_bc_bytes(bytes: &[u8]) -> Result<(), String> {
    let m = EnemyBcModel::from_bytes(bytes)?;
    let mut guard = GLOBAL_EBC.write().map_err(|_| "GLOBAL_EBC poisoned".to_string())?;
    *guard = Some(Arc::new(m));
    EBC_LOADED.store(true, Ordering::Release);
    Ok(())
}

pub fn clear_enemy_bc_model() {
    if let Ok(mut guard) = GLOBAL_EBC.write() {
        *guard = None;
        EBC_LOADED.store(false, Ordering::Release);
    }
}

pub fn load_outer_enemy_bc_file(path: &str) -> Result<(), String> {
    let bytes = std::fs::read(path).map_err(|e| format!("read {path}: {e}"))?;
    let m = EnemyBcModel::from_bytes(&bytes)?;
    let mut guard = GLOBAL_OUTER_EBC.write().map_err(|_| "GLOBAL_OUTER_EBC poisoned".to_string())?;
    *guard = Some(Arc::new(m));
    OUTER_EBC_LOADED.store(true, Ordering::Release);
    Ok(())
}

pub fn clear_outer_enemy_bc_model() {
    if let Ok(mut guard) = GLOBAL_OUTER_EBC.write() {
        *guard = None;
        OUTER_EBC_LOADED.store(false, Ordering::Release);
    }
}

#[inline]
pub fn get_outer_or_default_ebc_snapshot() -> Option<(Arc<EnemyBcModel>, f32, f32)> {
    if OUTER_EBC_LOADED.load(Ordering::Acquire) {
        if let Some(m) = GLOBAL_OUTER_EBC.read().ok().and_then(|g| g.clone()) {
            return Some((m, get_ebc_temp(), get_ebc_aggro_prob()));
        }
    }
    get_enemy_bc_snapshot()
}

#[inline]
pub fn get_enemy_bc_model() -> Option<Arc<EnemyBcModel>> {
    if !EBC_LOADED.load(Ordering::Acquire) {
        return None;
    }
    GLOBAL_EBC.read().ok().and_then(|g| g.clone())
}

#[inline]
pub fn get_enemy_bc_snapshot() -> Option<(Arc<EnemyBcModel>, f32, f32)> {
    let m = get_enemy_bc_model()?;
    Some((m, get_ebc_temp(), get_ebc_aggro_prob()))
}

/// Deterministic zero-string 11-family classifier (`0..=10`) from `FlatActor` flags/skills.
#[inline]
pub fn infer_enemy_family(a: &FlatActor) -> usize {
    const TAC_CRUS_ONLY: u64 = TAC_CRUS_SANCTIFY
        | TAC_CRUS_HOLY_SMITE
        | TAC_CRUS_INDICTMENT
        | TAC_CRUS_REDEMPTION
        | TAC_CRUS_BLESSING
        | TAC_CRUS_INSPIRATION
        | TAC_CRUS_MERCY
        | TAC_CRUS_CLEANSE
        | TAC_CRUS_FLAGELLATE;
    if (a.tac_abil_mask & TAC_CRUS_ONLY) != 0 {
        return EFAM_PALE_CRUSADERS;
    }
    if (a.flags & FL_UNDEAD) == 0
        && (a.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER | FL2_HAS_WARCRY | FL2_IS_ORC_BERSERKER)) != 0
    {
        return EFAM_ORCS;
    }
    if (a.flags & FL_SKELETON) != 0
        || a.has_skill_slot(SSID_HORROR)
        || a.has_skill_slot(SSID_MIASMA)
        || (a.bomb_mask & BOMB_GRAVE_CHILL) != 0
        || ((a.flags & FL_UNDEAD) != 0
            && ((a.tac_abil_mask & TAC_ANCESTRAL_SUMMONS) != 0 || a.has_skill_slot(SSID_RF_GREAT_CLEAVE)))
    {
        return EFAM_ANCIENT;
    }
    if (a.flags & FL_IS_ZOMBIE) != 0
        || (a.flags2 & (FL2_IS_ENEMY_GHOST | FL2_HAS_HORRIFIC_SCREAM)) != 0
        || (a.skills & (SK_RAISE_UNDEAD | SK_POSSESS)) != 0
        || (a.tac_abil_mask & (TAC_RF_SANGUINE_CURSE | TAC_VAMPIRE_BITE)) != 0
        || (a.flags & FL_UNDEAD) != 0
    {
        return EFAM_NECRO;
    }
    if (a.flags & FL_IS_GOBLIN) != 0
        || (a.skills & (SK_SHAMAN_ROOT | SK_INSECTS | SK_GOBLIN_WHIP)) != 0
        || (a.perks2 & PERK2_GOBLIN_POISONER) != 0
        || (a.tac_abil_mask & TAC_RF_NET_PULL) != 0
    {
        return EFAM_GOBLINS;
    }
    if (a.flags & FL_BEAST) != 0
        || (a.skills & (SK_FLING_BACK | SK_WEB | SK_SPIDER_BITE | SK_HYENA_BITE)) != 0
        || (a.tac_abil_mask
            & (TAC_MON_HEX
                | TAC_MON_CHARM
                | TAC_MON_FEAST
                | TAC_MON_SWALLOW
                | TAC_MON_SERPENT_HOOK
                | TAC_MON_GROW_SHIELD
                | TAC_MON_TAIL_SLAM_ANY
                | TAC_SCHRAT_SMALL_ROOT
                | TAC_RF_WAIL))
            != 0
    {
        return EFAM_BEASTS;
    }
    if (a.flags2 & FL2_HAS_FIREARM) != 0
        || (a.skills & (SK_FIRE_HANDGONNE | SK_FIRE_MORTAR | SK_LOAD_MORTAR)) != 0
        || (a.bomb_mask & (BOMB_FIRE | BOMB_DAZE | BOMB_SMOKE)) != 0
    {
        return EFAM_SOUTHERN;
    }
    if (a.skills & (SK_THROW_DIRT | SK_POCKET_SAND)) != 0 {
        return EFAM_NOMADS;
    }
    if (a.tac_abil_mask & TAC_RF_BESTIAL_VIGOR) != 0
        || a.has_skill_slot(SSID_RF_HEAVY_CLEAVE)
        || ((a.perks & PERK_ADRENALINE) != 0 && (a.flags & FL_IS_THROW) != 0)
        || ((a.perks & PERK_ADRENALINE) != 0
            && (a.skills & SK_ROTATION) != 0
            && (a.flags2 & FL2_HAS_BANNER) == 0
            && (a.skills & (SK_RALLY | SK_HOLD_STEADY | SK_HOOK)) == 0
            && (a.tac_abil_mask & (TAC_TAUNT | TAC_RF_COMMAND)) == 0
            && a.body_arm_max <= 220)
    {
        return EFAM_BARBARIANS;
    }
    if ((a.flags & FL_IS_BOW) != 0 && (a.flags2 & FL2_HAS_BANNER) == 0 && (a.skills & SK_RALLY) == 0)
        || ((a.skills & SK_PUNCTURE) != 0 && a.body_arm_max <= 160)
    {
        return EFAM_BRIGANDS;
    }
    EFAM_NOBLES
}

#[inline]
fn is_explicit_noble_unit(a: &FlatActor) -> bool {
    (a.flags2 & FL2_HAS_BANNER) != 0
        || (a.skills & (SK_RALLY | SK_HOLD_STEADY | SK_HOOK)) != 0
        || (a.tac_abil_mask & (TAC_TAUNT | TAC_RF_COMMAND | TAC_RF_ENCOURAGE | TAC_RF_BLITZKRIEG)) != 0
        || (a.perks2 & PERK2_EN_GARDE) != 0
        || ((a.flags & FL_IS_XBOW) != 0 && a.body_arm_max >= 95)
}

/// Optional squad-aware 11-family classifier (resolves generic human infantry & Armored Unholds cleanly!).
#[inline]
pub fn infer_battle_enemy_family(b: &FlatBattleState, uid: usize) -> usize {
    let a = &b.actors[uid];
    let self_f = infer_enemy_family(a);
    let check_unhold_barb = self_f == EFAM_BEASTS && (a.flags & FL_IS_ARMORED_UNHOLD) != 0;
    if self_f != EFAM_NOBLES && !check_unhold_barb {
        return self_f;
    }
    let mut has_crusader = false;
    let mut has_orc = false;
    let mut has_barb = false;
    let mut has_goblin = false;
    let mut has_south = false;
    let mut has_nomad = false;
    let mut has_necro = false;
    let mut has_ancient = false;
    let mut has_noble_exp = is_explicit_noble_unit(a);
    let mut has_brigand = false;
    let mut has_beast = false;
    for i in 0..b.n_actors {
        let o = &b.actors[i];
        if o.side != a.side { continue; }
        let of = infer_enemy_family(o);
        match of {
            EFAM_PALE_CRUSADERS => has_crusader = true,
            EFAM_ORCS => has_orc = true,
            EFAM_BARBARIANS => has_barb = true,
            EFAM_GOBLINS => has_goblin = true,
            EFAM_SOUTHERN => has_south = true,
            EFAM_NOMADS => has_nomad = true,
            EFAM_NECRO => has_necro = true,
            EFAM_ANCIENT => has_ancient = true,
            EFAM_BRIGANDS => has_brigand = true,
            EFAM_BEASTS => has_beast = true,
            EFAM_NOBLES => {
                if is_explicit_noble_unit(o) {
                    has_noble_exp = true;
                }
            }
            _ => {}
        }
    }
    if check_unhold_barb {
        return if has_barb { EFAM_BARBARIANS } else { EFAM_BEASTS };
    }
    if has_crusader { return EFAM_PALE_CRUSADERS; }
    if has_orc { return EFAM_ORCS; }
    if has_barb { return EFAM_BARBARIANS; }
    if has_goblin { return EFAM_GOBLINS; }
    if has_south { return EFAM_SOUTHERN; }
    if has_nomad { return EFAM_NOMADS; }
    if has_ancient { return EFAM_ANCIENT; }
    if has_necro { return EFAM_NECRO; }
    if has_noble_exp { return EFAM_NOBLES; }
    if has_brigand { return EFAM_BRIGANDS; }
    if has_beast { return EFAM_BEASTS; }
    // Lightly-armored human raider/thug without any Noble markers defaults to Brigands.
    if a.body_arm_max <= 125 && (a.skills & (SK_ROTATION | SK_SHIELDWALL)) == 0 && !a.is_ranged() {
        return EFAM_BRIGANDS;
    }
    EFAM_NOBLES
}
