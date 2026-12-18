//! Gen 88 Stage 2: Pure-CPU Zero-Heap Enemy Behavior Cloning (`EBC3`, `enemy_bc_v4.bin`).
//!
//! Architecture:
//! - Unified legal candidate generator `generate_enemy_bc_cands` (`K_e <= 16`, stack-allocated)
//!   covering all 11 enemy families' active skills (incl. 9 Crusader actives + Round 4-6 skills)
//!   AND composite `Step + Attack` / `Step + Shieldwall` moves.
//! - 64-dim stack-allocated tactical feature extractor `extract_ebc_features` (shared 1:1 between
//!   offline training and runtime MCTS rollouts — zero Train-Serve Skew!).
//! - Tiny L1-cache-resident FP32 MLP (`64 -> 48 ReLU -> 1` + `11x16` family-action bias = 3,345 params
//!   = 13.07 KB < 15 KB, zero heap, zero GPU usage), strictly backward-compatible with `EBC1 (48->32, 7)`
//!   and `EBC2 (56->32, 7)`.
//! - Wired into Rust playouts as 75%-80% Enemy BC (temperature-sampled) + 20%-25% `REGIME_ENEMY_AGGRO`.

use crate::combat::*;
use crate::hex::{has_los, zoc_count_at};
use crate::policy::*;
use crate::procgen::generate_procedural_battle;
use crate::state::*;
use rayon::prelude::*;
use serde_json::{json, Value};
use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};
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

#[derive(Clone, Debug)]
pub struct EnemyBcModel {
    pub feat_dim: usize,
    pub hidden_dim: usize,
    pub num_families: usize,
    pub is_v5_moe: bool,
    pub w1: [[f32; EBC_FEAT_DIM]; EBC_HIDDEN_DIM],
    /// Contiguous cache-packed slice `w1[h][37..64]` (padded to 28 floats) for SIMD-friendly `score_cand_with_base`.
    pub w1_tail: [[f32; 28]; EBC_HIDDEN_DIM],
    pub b1: [f32; EBC_HIDDEN_DIM],
    pub w2: [f32; EBC_HIDDEN_DIM],
    pub b2: f32,
    pub fam_act_bias: [[f32; EBC_NUM_ACT_TYPES]; EBC_NUM_FAMILIES],
    pub experts_v5: Option<Box<[EbcExpertV5; EBC_NUM_FAMILIES]>>,
    pub uniform_aggro_v5: Option<f32>,
}

impl Default for EnemyBcModel {
    fn default() -> Self {
        Self {
            feat_dim: EBC_FEAT_DIM,
            hidden_dim: EBC_HIDDEN_DIM,
            num_families: EBC_NUM_FAMILIES,
            is_v5_moe: false,
            w1: [[0.0; EBC_FEAT_DIM]; EBC_HIDDEN_DIM],
            w1_tail: [[0.0; 28]; EBC_HIDDEN_DIM],
            b1: [0.0; EBC_HIDDEN_DIM],
            w2: [0.0; EBC_HIDDEN_DIM],
            b2: 0.0,
            fam_act_bias: [[0.0; EBC_NUM_ACT_TYPES]; EBC_NUM_FAMILIES],
            experts_v5: None,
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

    pub fn from_bytes(bytes: &[u8]) -> Result<Self, String> {
        if bytes.len() < 8 {
            return Err("enemy_bc bin too short (<8 bytes)".to_string());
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
            return Err("enemy_bc bad magic (expected EBC1, EBC2, EBC3, or EBC5)".to_string());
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

#[inline]
fn push_ebc_dedup_cap(buf: &mut [EnemyBcCand; MAX_EBC_CANDS], n: &mut usize, cap: usize, c: EnemyBcCand) {
    if *n >= cap {
        return;
    }
    for i in 0..*n {
        if buf[i].act_type == c.act_type
            && buf[i].sub_op == c.sub_op
            && buf[i].dest_tile == c.dest_tile
            && buf[i].target_uid == c.target_uid
            && buf[i].aux_tile == c.aux_tile
        {
            return;
        }
    }
    buf[*n] = c;
    *n += 1;
}

/// Generate up to `MAX_EBC_CANDS = 24` legal, diverse tactical actions for enemy `uid` (EBC5 macro space, zero heap!).
pub fn generate_enemy_bc_cands(b: &FlatBattleState, uid: usize) -> ([EnemyBcCand; MAX_EBC_CANDS], usize) {
    generate_enemy_bc_cands_ext(b, uid, true)
}

/// Generate legal enemy candidates (`cap = 24` with EBC5 turn macros when `enable_v5_macros`, or legacy `cap = 16` for EBC1/2/3).
pub fn generate_enemy_bc_cands_ext(
    b: &FlatBattleState,
    uid: usize,
    enable_v5_macros: bool,
) -> ([EnemyBcCand; MAX_EBC_CANDS], usize) {
    let cap = if enable_v5_macros { MAX_EBC_CANDS } else { 16 };
    let push_ebc_dedup = |buf: &mut [EnemyBcCand; MAX_EBC_CANDS], n: &mut usize, c: EnemyBcCand| {
        push_ebc_dedup_cap(buf, n, cap, c);
    };
    let mut out = [EnemyBcCand::default(); MAX_EBC_CANDS];
    let mut n = 0usize;
    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].tile < 0 || b.actors[uid].is_stunned() {
        return (out, 0);
    }
    let a = &b.actors[uid];
    let side = a.side;
    let my_zoc = zoc_count_at(b, a.tile, side);

    let mut foes = [0usize; MAX_ACTORS];
    let mut nf = 0usize;
    let mut min_ed = 99i32;
    let mut nearest_foe: usize = 0;
    for i in 0..b.n_actors {
        let o = &b.actors[i];
        if o.alive() && !o.non_combatant() && o.side != side && o.tile >= 0 {
            foes[nf] = i;
            nf += 1;
            let d = b.map.tile_dist(a.tile, o.tile);
            if d < min_ed {
                min_ed = d;
                nearest_foe = i;
            }
        }
    }
    if nf == 0 {
        return (out, 0);
    }

    // 1. Break Free if netted/webbed/rooted
    if a.is_rooted() && a.ap >= 4 && (!a.uses_fatigue() || a.fat + 15 <= a.fat_max) {
        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
            act_type: EACT_RECOVER_OR_BREAK,
            sub_op: ESUB_BREAK_FREE,
            dest_tile: a.tile,
            target_uid: -1,
            ap_cost: 4,
            fat_cost: 15,
            aux_tile: -1,
        });
    }

    // 2. Reload crossbow / handgonne when unloaded & safe
    if (((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0)
        && (a.flags & FL_IS_LOADED) == 0
        && (a.skills & SK_RELOAD) != 0)
        && my_zoc == 0
    {
        let is_fa = (a.flags2 & FL2_HAS_FIREARM) != 0;
        let (rl_ap, rl_fat) = a.slot_ap_fat(
            if is_fa { SSID_RELOAD_HANDGONNE } else { SSID_RELOAD },
            if is_fa { 6 } else { 4 },
            15,
        );
        if a.ap >= rl_ap && (!a.uses_fatigue() || a.fat + rl_fat <= a.fat_max) {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_HANDGONNE_MORTAR,
                sub_op: ESUB_RELOAD,
                dest_tile: a.tile,
                target_uid: -1,
                ap_cost: rl_ap as i8,
                fat_cost: rl_fat as i8,
                aux_tile: -1,
            });
        }
    }

    // 3. Family-specific high-value special actions (Fire Handgonne, Mortar, Necro Raise/Possess,
    //    Ghost Scream, Ancient Priest Horror/Miasma, Officer Rally, Orc Warcry/Charge/LineBreaker,
    //    Nomad ThrowDirt/Net, Unhold Fling/Sweep, Goblin Shaman Root/Insects, SplitShield, Stun)
    // 3a. Handgonne Fire
    let (hg_ap, hg_fat) = a.slot_ap_fat(SSID_FIRE_HANDGONNE, 3, 4);
    if (a.skills & SK_FIRE_HANDGONNE) != 0 && (a.flags & FL_IS_LOADED) != 0 && my_zoc == 0
        && a.ap >= hg_ap && (!a.uses_fatigue() || a.fat + hg_fat <= a.fat_max)
    {
        let has_ta = (a.effects & EFF_TAKE_AIM) != 0;
        let mut best_aim = -1i16;
        let mut best_hits = 0i32;
        for d in 0..6 {
            let mid = b.map.neighbors[a.tile as usize][d];
            if mid < 0 { continue; }
            for &aim in &[b.map.neighbors[mid as usize][d], b.map.neighbors[mid as usize][(d + 1) % 6]] {
                if aim < 0 || b.map.tile_dist(a.tile, aim) != 2 { continue; }
                let (cone, nc) = handgonne_cone_tiles(&b.map, a.tile, aim, has_ta);
                let mut f_hits = 0i32;
                let mut a_hits = 0i32;
                for &ct in &cone[..nc] {
                    let occ = b.occ_actor[ct as usize];
                    if occ >= 0 && b.actors[occ as usize].alive() {
                        if b.actors[occ as usize].side == side { a_hits += 1; } else { f_hits += 1; }
                    }
                }
                if a_hits == 0 && f_hits > best_hits {
                    best_hits = f_hits;
                    best_aim = aim;
                }
            }
        }
        if best_aim >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_HANDGONNE_MORTAR,
                sub_op: ESUB_FIRE_HANDGONNE,
                dest_tile: a.tile,
                target_uid: -1,
                ap_cost: hg_ap as i8,
                fat_cost: hg_fat as i8,
                aux_tile: best_aim,
            });
        }
    }

    // 3a-2. Southern Mortar Fire (delayed 1-turn impact) & Engineer Adjacent Mortar Reload
    if (a.skills & SK_FIRE_MORTAR) != 0 && a.mortar_loaded != 0 && a.mortar_target_tile < 0 && my_zoc == 0 && a.ap >= 5 {
        let (mt_ap, mt_fat) = a.slot_ap_fat(SSID_FIRE_MORTAR, 5, 0);
        if a.ap >= mt_ap {
            let mut best_mt: i16 = -1;
            let mut best_mc = 0i32;
            for &fi in &foes[..nf] {
                let ft = b.actors[fi].tile;
                let d = b.map.tile_dist(a.tile, ft);
                if (3..=16).contains(&d) {
                    let mut c = 0i32;
                    for &fj in &foes[..nf] {
                        if b.map.tile_dist(ft, b.actors[fj].tile) <= 1 { c += 1; }
                    }
                    if c > best_mc { best_mc = c; best_mt = ft; }
                }
            }
            if best_mt >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_HANDGONNE_MORTAR,
                    sub_op: ESUB_FIRE_MORTAR,
                    dest_tile: a.tile,
                    target_uid: -1,
                    ap_cost: mt_ap as i8,
                    fat_cost: mt_fat as i8,
                    aux_tile: best_mt,
                });
            }
        }
    }
    if (a.skills & SK_LOAD_MORTAR) != 0 && my_zoc == 0 && a.ap >= 4 {
        let (lm_ap, lm_fat) = a.slot_ap_fat(SSID_LOAD_MORTAR, 4, 15);
        if a.ap >= lm_ap && (!a.uses_fatigue() || a.fat + lm_fat <= a.fat_max) {
            for i in 0..b.n_actors {
                let al = &b.actors[i];
                if i != uid && al.alive() && al.side == side && (al.skills & SK_FIRE_MORTAR) != 0
                    && al.mortar_loaded == 0 && b.map.tile_dist(a.tile, al.tile) == 1
                {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_HANDGONNE_MORTAR,
                        sub_op: ESUB_LOAD_MORTAR,
                        dest_tile: a.tile,
                        target_uid: i as i16,
                        ap_cost: lm_ap as i8,
                        fat_cost: lm_fat as i8,
                        aux_tile: al.tile,
                    });
                    break;
                }
            }
        }
    }

    // 3b. Necro Raise Undead & Possess Undead
    if (a.skills & SK_RAISE_UNDEAD) != 0 {
        let (ra_ap, ra_fat) = a.slot_ap_fat(SSID_RAISE_UNDEAD, 3, 10);
        let (_, ra_rng) = a.slot_range(SSID_RAISE_UNDEAD, 1, 9);
        if a.ap >= ra_ap && (!a.uses_fatigue() || a.fat + ra_fat <= a.fat_max) && b.n_actors < MAX_ACTORS {
            let mut best_ct = -1i16;
            let mut best_d = 99i32;
            for t in 0..b.map.n_tiles {
                if (b.corpse_tile[t] & CORPSE_PRESENT) != 0
                    && (b.corpse_tile[t] & CORPSE_GUARD) == 0
                    && (b.corpse_raise_info(t).0 & CORPSE_RFLAG_UNRAISABLE) == 0
                    && b.occ_actor[t] < 0
                    && b.map.tile_dist(a.tile, t as i16) <= ra_rng.max(9)
                {
                    let mut df = 99i32;
                    for &fi in &foes[..nf] { df = df.min(b.map.tile_dist(t as i16, b.actors[fi].tile)); }
                    if df < best_d { best_d = df; best_ct = t as i16; }
                }
            }
            if best_ct >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_NECRO_SUMMON,
                    sub_op: ESUB_RAISE_UNDEAD,
                    dest_tile: a.tile,
                    target_uid: -1,
                    ap_cost: ra_ap as i8,
                    fat_cost: ra_fat as i8,
                    aux_tile: best_ct,
                });
            }
        }
    }
    if (a.skills & SK_POSSESS) != 0 {
        let (po_ap, po_fat) = a.slot_ap_fat(SSID_POSSESS_UNDEAD, 3, 10);
        if a.ap >= po_ap && (!a.uses_fatigue() || a.fat + po_fat <= a.fat_max) {
            let mut best_z: i16 = -1;
            let mut best_sc = -1e9f32;
            for i in 0..b.n_actors {
                let z = &b.actors[i];
                if i != uid && z.alive() && z.side == side && (z.flags & FL_IS_ZOMBIE) != 0 && (z.effects & EFF_POSSESSED) == 0 {
                    let mut df = 99i32;
                    for &fi in &foes[..nf] { df = df.min(b.map.tile_dist(z.tile, b.actors[fi].tile)); }
                    let sc = (z.dmg_max as f32) + (z.hp as f32) * 0.2 - (df as f32) * 12.0;
                    if sc > best_sc { best_sc = sc; best_z = i as i16; }
                }
            }
            if best_z >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_NECRO_SUMMON,
                    sub_op: ESUB_POSSESS,
                    dest_tile: a.tile,
                    target_uid: best_z,
                    ap_cost: po_ap as i8,
                    fat_cost: po_fat as i8,
                    aux_tile: -1,
                });
            }
        }
    }

    // 3c. Ghost Horrific Scream / Ancient Priest Horror & Miasma / Officer Rally / Orc Warcry
    if ((a.flags2 & FL2_HAS_HORRIFIC_SCREAM) != 0 || a.has_skill_slot(SSID_HORRIFIC_SCREAM))
        && (a.flags2 & FL2_PALE_GHOST) == 0
    {
        let (sc_ap, sc_fat) = a.slot_ap_fat(SSID_HORRIFIC_SCREAM, 6, 0);
        let (sc_rmin, sc_rmax) = a.slot_range(SSID_HORRIFIC_SCREAM, 1, 4);
        if a.ap >= sc_ap {
            let mut best_ti: i16 = -1;
            let mut best_sc = -1e9f32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, fe.tile);
                if !fe.is_undead() && fe.morale != MORALE_IGNORE && fe.morale != MORALE_FLEEING && d >= sc_rmin && d <= sc_rmax {
                    let sc = (70.0 - fe.effective_bravery()) + (4 - fe.morale as i32) as f32 * 10.0 - d as f32 * 2.0;
                    if sc > best_sc { best_sc = sc; best_ti = fi as i16; }
                }
            }
            if best_ti >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_MORALE_CASTER,
                    sub_op: ESUB_HORRIFIC_SCREAM,
                    dest_tile: a.tile,
                    target_uid: best_ti,
                    ap_cost: sc_ap as i8,
                    fat_cost: sc_fat as i8,
                    aux_tile: -1,
                });
            }
        }
    }
    if a.has_skill_slot(SSID_HORROR) && a.ap >= 6 {
        let mut best_t = -1i16;
        let mut best_c = 0i32;
        for &fi in &foes[..nf] {
            let fe = &b.actors[fi];
            if fe.is_undead() || b.map.tile_dist(a.tile, fe.tile) > 8 { continue; }
            let mut c = 0;
            for &fj in &foes[..nf] {
                if !b.actors[fj].is_undead() && b.map.tile_dist(fe.tile, b.actors[fj].tile) <= 1 { c += 1; }
            }
            if c > best_c { best_c = c; best_t = fe.tile; }
        }
        if best_t >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_MORALE_CASTER, sub_op: ESUB_HORROR, dest_tile: a.tile, target_uid: -1, ap_cost: 6, fat_cost: 0, aux_tile: best_t,
            });
        }
    }
    if a.has_skill_slot(SSID_MIASMA) && a.ap >= 6 {
        let mut best_t = -1i16;
        let mut best_c = 0i32;
        for &fi in &foes[..nf] {
            let fe = &b.actors[fi];
            if fe.is_undead() || b.map.tile_dist(a.tile, fe.tile) > 8 { continue; }
            let mut c = 0;
            for &fj in &foes[..nf] {
                if !b.actors[fj].is_undead() && b.map.tile_dist(fe.tile, b.actors[fj].tile) <= 1 { c += 1; }
            }
            if c > best_c { best_c = c; best_t = fe.tile; }
        }
        if best_t >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_NECRO_SUMMON, sub_op: ESUB_MIASMA, dest_tile: a.tile, target_uid: -1, ap_cost: 6, fat_cost: 0, aux_tile: best_t,
            });
        }
    }
    if (a.skills & SK_RALLY) != 0 {
        let (ral_ap, ral_fat) = a.slot_ap_fat(SSID_RALLY, 5, 25);
        if a.ap >= ral_ap && (!a.uses_fatigue() || a.fat + ral_fat <= a.fat_max) {
            let mut n_low = 0i32;
            for i in 0..b.n_actors {
                let al = &b.actors[i];
                if i != uid && al.alive() && al.side == side && !al.is_undead() && al.morale < MORALE_STEADY && b.map.tile_dist(a.tile, al.tile) <= 4 {
                    n_low += 1;
                }
            }
            if n_low >= 1 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_MORALE_CASTER, sub_op: ESUB_RALLY, dest_tile: a.tile, target_uid: -1, ap_cost: ral_ap as i8, fat_cost: ral_fat as i8, aux_tile: -1,
                });
            }
        }
    }
    if (a.flags2 & FL2_HAS_WARCRY) != 0 && (a.effects & EFF_WARCRY_USED) == 0 && my_zoc == 0 && b.round <= 3 {
        let (wc_ap, wc_fat) = a.slot_ap_fat(SSID_WARCRY, 6, 30);
        if a.ap >= wc_ap && (!a.uses_fatigue() || a.fat + wc_fat <= a.fat_max) {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_MORALE_CASTER, sub_op: ESUB_WARCRY, dest_tile: a.tile, target_uid: -1, ap_cost: wc_ap as i8, fat_cost: wc_fat as i8, aux_tile: -1,
            });
        }
    }

    // 3d. Orc Charge & Line Breaker
    if !a.is_rooted() && (a.flags2 & FL2_HAS_CHARGE) != 0 && my_zoc == 0 {
        let (chg_ap, chg_fat) = a.slot_ap_fat(SSID_CHARGE, 4, 25);
        let (_, chg_rmax) = a.slot_range(SSID_CHARGE, 1, 2);
        let cmax = if enable_v5_macros { chg_rmax.clamp(2, 5) } else { chg_rmax.clamp(2, 3) };
        if a.ap >= chg_ap && (!a.uses_fatigue() || a.fat + chg_fat <= a.fat_max) {
            'chg: for &fi in &foes[..nf] {
                let ft = b.actors[fi].tile;
                let df = b.map.tile_dist(a.tile, ft);
                if (2..=(cmax + 1)).contains(&df) {
                    for d in 0..6 {
                        let nb = b.map.neighbors[ft as usize][d];
                        if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                            let dn = b.map.tile_dist(a.tile, nb);
                            if (2..=cmax).contains(&dn)
                                && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                                && (b.map.levels[nb as usize] - b.map.levels[ft as usize]).abs() <= 1
                            {
                                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                                    act_type: EACT_CHARGE_OR_LB, sub_op: ESUB_CHARGE, dest_tile: nb, target_uid: fi as i16,
                                    ap_cost: chg_ap as i8, fat_cost: chg_fat as i8, aux_tile: -1,
                                });
                                break 'chg;
                            }
                        }
                    }
                }
            }
        }
    }
    if !a.is_rooted() && (a.flags2 & FL2_HAS_LINE_BREAKER) != 0 && my_zoc >= 1 {
        let (lb_ap, lb_fat) = a.slot_ap_fat(SSID_LINE_BREAKER, 4, 30);
        if a.ap >= lb_ap && (!a.uses_fatigue() || a.fat + lb_fat <= a.fat_max) {
            'lb: for d in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][d];
                if nb < 0 || b.occ_actor[nb as usize] < 0 { continue; }
                let bu = b.occ_actor[nb as usize] as usize;
                let blk = &b.actors[bu];
                if !blk.alive() || blk.side == side || (blk.flags & FL_IMM_KB) != 0 || blk.is_rooted() || (blk.effects & EFF_INDOMITABLE) != 0 {
                    continue;
                }
                for pdir in 0..6 {
                    let pnb = b.map.neighbors[nb as usize][pdir];
                    if pnb >= 0 && b.occ_actor[pnb as usize] < 0 && b.map.static_blocked[pnb as usize] == 0
                        && b.map.tile_dist(a.tile, pnb) > b.map.tile_dist(a.tile, nb)
                        && (b.map.levels[pnb as usize] - b.map.levels[nb as usize]).abs() <= 1
                    {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_CHARGE_OR_LB, sub_op: ESUB_LINE_BREAKER, dest_tile: nb, target_uid: bu as i16,
                            ap_cost: lb_ap as i8, fat_cost: lb_fat as i8, aux_tile: pnb,
                        });
                        break 'lb;
                    }
                }
            }
        }
    }

    // 3e. Nomad Throw Dirt / Throw Net / Unhold Fling / Split Shield / Goblin Shaman Root / AoE Sweep
    let (td_ap, td_fat) = a.slot_ap_fat(SSID_THROW_DIRT, 3, 5);
    if ((a.skills & SK_THROW_DIRT) != 0 || ((a.skills & SK_POCKET_SAND) != 0 && a.pocket_sand_uses > 0))
        && my_zoc >= 1 && a.ap >= td_ap && (!a.uses_fatigue() || a.fat + td_fat <= a.fat_max)
    {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_stunned() && (e.effects & EFF_DISTRACTED) == 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_THROW_DIRT, dest_tile: a.tile, target_uid: fi as i16,
                    ap_cost: td_ap as i8, fat_cost: td_fat as i8, aux_tile: -1,
                });
                break;
            }
        }
    }
    if (a.skills & SK_FLING_BACK) != 0 && my_zoc >= 1 && !a.is_rooted() && a.ap >= 4 {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) == 1 && (e.flags & FL_IMM_KB) == 0 && !e.is_rooted() && (e.effects & EFF_INDOMITABLE) == 0 {
                let fd = find_fling_dest(b, a.tile, e.tile);
                if fd >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_FLING_BACK, dest_tile: e.tile, target_uid: fi as i16,
                        ap_cost: 4, fat_cost: 20, aux_tile: fd,
                    });
                    break;
                }
            }
        }
    }
    if (a.skills & SK_SHAMAN_ROOT) != 0 && my_zoc == 0 && a.ap >= 5 {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0 && b.map.tile_dist(a.tile, e.tile) <= 6 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_SHAMAN_ROOT, dest_tile: a.tile, target_uid: fi as i16,
                    ap_cost: 5, fat_cost: 20, aux_tile: -1,
                });
                break;
            }
        }
    }
    // 3f. Gen 86 v2 Missing High-Threat Enemy Skills: Throw Net, Shaman Insects, Spider Web, AoE Sweep, Stun
    if ((a.skills & SK_THROW_NET) != 0 || (a.flags2 & FL2_HAS_OFFHAND_NET) != 0) && a.ap >= 4 {
        let (tn_ap, tn_fat) = a.slot_ap_fat(SSID_THROW_NET, 5, 15);
        if a.ap >= tn_ap && (!a.uses_fatigue() || a.fat + tn_fat <= a.fat_max) {
            let mut best_nt: i16 = -1;
            let mut best_ns = -1e9f32;
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (1..=3).contains(&d) && !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0 {
                    let sc = (if e.is_2h() || e.is_chief() { 40.0 } else { 15.0 }) + (e.mdef as f32) - (d as f32) * 5.0;
                    if sc > best_ns { best_ns = sc; best_nt = fi as i16; }
                }
            }
            if best_nt >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_THROW_NET, dest_tile: a.tile, target_uid: best_nt,
                    ap_cost: tn_ap as i8, fat_cost: tn_fat as i8, aux_tile: -1,
                });
            }
        }
    }
    if (a.skills & SK_INSECTS) != 0 && my_zoc == 0 && a.ap >= 4 {
        let (ins_ap, ins_fat) = a.slot_ap_fat(SSID_INSECTS, 4, 15);
        if a.ap >= ins_ap && (!a.uses_fatigue() || a.fat + ins_fat <= a.fat_max) {
            let mut best_it: i16 = -1;
            let mut best_is = -1e9f32;
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (2..=7).contains(&d) && e.insects_turns == 0 && (e.effects & EFF_INSECTS) == 0 {
                    let sc = (e.msk.max(e.rsk) as f32) + (if e.is_ranged() || e.is_2h() { 25.0 } else { 0.0 });
                    if sc > best_is { best_is = sc; best_it = fi as i16; }
                }
            }
            if best_it >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_INSECTS, dest_tile: a.tile, target_uid: best_it,
                    ap_cost: ins_ap as i8, fat_cost: ins_fat as i8, aux_tile: -1,
                });
            }
        }
    }
    if (a.skills & SK_WEB) != 0 && my_zoc >= 1 && a.ap >= 4 {
        let (wb_ap, wb_fat) = a.slot_ap_fat(SSID_WEB, 4, 15);
        if a.ap >= wb_ap && (!a.uses_fatigue() || a.fat + wb_fat <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_CC_DEBUFF, sub_op: ESUB_WEB, dest_tile: a.tile, target_uid: fi as i16,
                        ap_cost: wb_ap as i8, fat_cost: wb_fat as i8, aux_tile: -1,
                    });
                    break;
                }
            }
        }
    }
    if (a.skills & (SK_AOE_SWEEP | SK_AOE_SPLIT | SK_AOE_THRESH_REAP)) != 0 && my_zoc >= 1 && a.ap >= 4 {
        let (swp_ap, swp_fat) = if a.has_skill_slot(SSID_AOE_THRESH) {
            a.slot_ap_fat(SSID_AOE_THRESH, if a.is_2h() { 6 } else { 4 }, 25)
        } else if a.has_skill_slot(SSID_AOE_REAP) {
            a.slot_ap_fat(SSID_AOE_REAP, 6, 25)
        } else {
            a.slot_ap_fat(SSID_AOE_SWEEP, if a.is_2h() { 6 } else { 4 }, 25)
        };
        if a.ap >= swp_ap && (!a.uses_fatigue() || a.fat + swp_fat <= a.fat_max) {
            let mut adj_foes = 0i32;
            let mut first_foe: i16 = -1;
            let mut adj_allies_near = 0i32;
            for dir in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if b.actors[ou].alive() {
                        if b.actors[ou].side != side && (b.map.levels[a.tile as usize] - b.map.levels[nb as usize]).abs() <= 1 {
                            adj_foes += 1;
                            if first_foe < 0 { first_foe = ou as i16; }
                        } else if b.actors[ou].side == side {
                            adj_allies_near += 1;
                        }
                    }
                }
            }
            let min_swp_foes = if enable_v5_macros && (a.flags & FL_BEAST) != 0 && a.has_skill_slot(SSID_AOE_SWEEP) {
                1
            } else {
                2
            };
            if adj_foes >= min_swp_foes && (adj_allies_near == 0 || (a.flags & FL_BEAST) != 0) && first_foe >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_AOE_SWEEP, dest_tile: a.tile, target_uid: first_foe,
                    ap_cost: swp_ap as i8, fat_cost: swp_fat as i8, aux_tile: -1,
                });
            }
        }
    }
    if (a.skills & SK_AOE_SPLIT) != 0 && a.disarm_turns == 0 && my_zoc >= 1 && a.ap >= 6 {
        let (sp_ap, sp_fat) = a.slot_ap_fat(SSID_AOE_SPLIT, 6, 30);
        if a.ap >= sp_ap && (!a.uses_fatigue() || a.fat + sp_fat <= a.fat_max) {
            let mut best_aim = -1i16;
            let mut best_hits = 0i32;
            for dir in 0..6 {
                let aim = b.map.neighbors[a.tile as usize][dir];
                if aim < 0 { continue; }
                let (ln, nl) = aoe_split_tiles(&b.map, a.tile, aim);
                let (nf_h, na_h, _, _) = eval_aoe_tiles(b, side, &ln[..nl]);
                if na_h == 0 && (nf_h as i32) >= 2 && (nf_h as i32) > best_hits {
                    best_hits = nf_h as i32;
                    best_aim = aim;
                }
            }
            if best_aim >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_AOE_SPLIT, dest_tile: a.tile, target_uid: b.occ_actor[best_aim as usize],
                    ap_cost: sp_ap as i8, fat_cost: sp_fat as i8, aux_tile: best_aim,
                });
            }
        }
    }
    if (a.skills & SK_STUN) != 0 && my_zoc >= 1 && a.ap >= 4 {
        let (st_ap, st_fat) = a.slot_ap_fat(SSID_STUN, if a.is_2h() { 6 } else { 4 }, 25);
        if a.ap >= st_ap && (!a.uses_fatigue() || a.fat + st_fat <= a.fat_max) {
            let mut best_st: i16 = -1;
            let mut best_ss = -1e9f32;
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_stunned()
                    && (e.flags & FL_IMM_STUN) == 0 && (e.effects & EFF_INDOMITABLE) == 0
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    let sc = (if e.is_2h() || e.is_chief() { 35.0 } else { 10.0 }) + (e.msk as f32) * 0.5;
                    if sc > best_ss { best_ss = sc; best_st = fi as i16; }
                }
            }
            if best_st >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_STUN, dest_tile: a.tile, target_uid: best_st,
                    ap_cost: st_ap as i8, fat_cost: st_fat as i8, aux_tile: -1,
                });
            }
        }
    }

    // 3g. Gen 88 EBC3 Dual-Channel Enemy Active Skills:
    //     - All 9 Crusader actives + Ancestral Summons
    //     - Round 4: rf_net_pull, rf_bearded_blade, rf_follow_up, Lindwurm 3 variants (STD/BIG/SPLIT)
    //     - Round 5: #65 Bestial Vigor, #66 Sanguine Curse, #67 Wail, #68 Schrat Small Root,
    //                #69 Grave Chill + all 5 alchemy flasks, #70 Vampire Bite, A5 targeted Taunt
    //     - Round 6: #87 rf_zombie_orc_bite (disarm-safe), #88 rf_heavy_cleave / rf_great_cleave
    //     - Plus Riposte, Hook Shield, Split Shield, AOE Split, Goblin Whip, Hexe/Serpent/Schrat/Ghoul
    if (a.tac_abil_mask & TAC_CRUS_ANY) != 0 && a.ap >= 2 {
        if (a.tac_abil_mask & TAC_CRUS_CLEANSE) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_CLEANSE) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_CLEANSE, 3, 10);
            let (_, rmax) = a.slot_range(SSID_CRUS_CLEANSE, 0, 3);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for i in 0..b.n_actors {
                    let al = &b.actors[i];
                    if al.alive() && al.side == side && b.map.tile_dist(a.tile, al.tile) <= rmax
                        && (al.is_stunned() || al.daze_turns > 0 || al.bleed_stacks >= 2 || al.poison_turns > 0 || al.spider_poison_turns > 0 || al.corpse_poison_turns > 0 || al.curse_turns > 0 || al.is_rooted())
                    {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_MORALE_CASTER, sub_op: ESUB_CRUS_CLEANSE, dest_tile: a.tile, target_uid: i as i16,
                            ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: al.tile,
                        });
                        break;
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_SANCTIFY) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_SANCTIFY) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_SANCTIFY, 5, 20);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_SANCTIFY, 1, 3);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                let mut best_ti: i16 = -1;
                let mut best_sc = -1e9f32;
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (rmin..=rmax).contains(&d) {
                        let mut cnt = 0i32;
                        for &fj in &foes[..nf] {
                            if b.map.tile_dist(e.tile, b.actors[fj].tile) <= 1 {
                                cnt += if b.actors[fj].is_undead() { 2 } else { 1 };
                            }
                        }
                        let sc = (cnt as f32) * 20.0 + (1.0 - e.hp_pct()) * 15.0;
                        if sc > best_sc { best_sc = sc; best_ti = fi as i16; }
                    }
                }
                if best_ti >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_CRUS_SANCTIFY, dest_tile: a.tile, target_uid: best_ti,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: b.actors[best_ti as usize].tile,
                    });
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_HOLY_SMITE) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_HOLY_SMITE) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_HOLY_SMITE, 6, 20);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_HOLY_SMITE, 1, 2);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                let mut best_ti: i16 = -1;
                let mut best_sc = -1e9f32;
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (rmin..=rmax).contains(&d) && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 {
                        let sc = (if e.is_undead() { 25.0 } else { 0.0 }) + (1.0 - e.hp_pct()) * 30.0 - (e.mdef as f32) * 0.4;
                        if sc > best_sc { best_sc = sc; best_ti = fi as i16; }
                    }
                }
                if best_ti >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_CRUS_HOLY_SMITE, dest_tile: a.tile, target_uid: best_ti,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                    });
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_MERCY) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_MERCY) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_MERCY, 4, 15);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    if b.map.tile_dist(a.tile, e.tile) == 1 && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 && e.hp_pct() < 0.65 {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_CRUS_MERCY, dest_tile: a.tile, target_uid: fi as i16,
                            ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                        });
                        break;
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_INDICTMENT) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_INDICTMENT) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_INDICTMENT, 4, 15);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_INDICTMENT, 1, 5);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for &fi in &foes[..nf] {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (rmin..=rmax).contains(&d) && (e.effects & EFF_CRUS_INDICTED) == 0 {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_CC_DEBUFF, sub_op: ESUB_CRUS_INDICTMENT, dest_tile: a.tile, target_uid: fi as i16,
                            ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                        });
                        break;
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_REDEMPTION) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_REDEMPTION) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_REDEMPTION, 4, 15);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_REDEMPTION, 1, 4);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for i in 0..b.n_actors {
                    let al = &b.actors[i];
                    let d = b.map.tile_dist(a.tile, al.tile);
                    if i != uid && al.alive() && al.side == side && al.hp_pct() < 0.75 && (rmin..=rmax).contains(&d) {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_MORALE_CASTER, sub_op: ESUB_CRUS_REDEMPTION, dest_tile: a.tile, target_uid: i as i16,
                            ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                        });
                        break;
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_BLESSING) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_BLESSING) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_BLESSING, 4, 15);
            let (_, rmax) = a.slot_range(SSID_CRUS_BLESSING, 0, 3);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for i in 0..b.n_actors {
                    let al = &b.actors[i];
                    if al.alive() && !al.non_combatant() && al.side == side && (al.effects & EFF_CRUS_WARD) == 0 && b.map.tile_dist(a.tile, al.tile) <= rmax {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_MORALE_CASTER, sub_op: ESUB_CRUS_BLESSING, dest_tile: a.tile, target_uid: i as i16,
                            ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                        });
                        break;
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_INSPIRATION) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_INSPIRATION) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_INSPIRATION, 4, 15);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_INSPIRATION, 1, 3);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for i in 0..b.n_actors {
                    let al = &b.actors[i];
                    let d = b.map.tile_dist(a.tile, al.tile);
                    if i != uid && al.alive() && !al.non_combatant() && al.side == side && !al.is_stunned() && (rmin..=rmax).contains(&d) {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_MORALE_CASTER, sub_op: ESUB_CRUS_INSPIRATION, dest_tile: a.tile, target_uid: i as i16,
                            ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                        });
                        break;
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_FLAGELLATE) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_FLAGELLATE) && a.hp > 30 {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_FLAGELLATE, 2, 5);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_RECOVER_OR_BREAK, sub_op: ESUB_CRUS_FLAGELLATE, dest_tile: a.tile, target_uid: -1,
                    ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                });
            }
        }
        if (a.tac_abil_mask & TAC_ANCESTRAL_SUMMONS) != 0 && !a.is_live_slot_root_unusable(SSID_ANCESTRAL_SUMMONS) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_ANCESTRAL_SUMMONS, 5, 10);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_NECRO_SUMMON, sub_op: ESUB_CRUS_ANCESTRAL, dest_tile: a.tile, target_uid: -1,
                    ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                });
            }
        }
    }

    // Round 4: rf_net_pull, rf_bearded_blade, rf_follow_up, Lindwurm 3 tail slam variants (STD/BIG/SPLIT)
    if (a.tac_abil_mask & TAC_RF_NET_PULL) != 0 && !a.is_live_slot_root_unusable(SSID_RF_NET_PULL) {
        let (np_ap, np_fat) = a.slot_ap_fat(SSID_RF_NET_PULL, 6, 25);
        if a.ap >= np_ap && (!a.uses_fatigue() || a.fat + np_fat <= a.fat_max) {
            let user_lvl = b.map.levels[a.tile as usize];
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 2 && !e.is_rooted()
                    && (e.flags & (FL_IMM_ROOT | FL_IMM_KB)) == 0
                    && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                    && e.base_reach < 9
                    && (user_lvl - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    let mut pull_ok = false;
                    for dir in 0..6 {
                        let nb = b.map.neighbors[a.tile as usize][dir];
                        if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                            && b.map.levels[nb as usize] <= user_lvl && b.map.tile_dist(nb, e.tile) == 1
                        {
                            pull_ok = true;
                            break;
                        }
                    }
                    if pull_ok {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_CC_DEBUFF, sub_op: ESUB_RF_NET_PULL, dest_tile: a.tile, target_uid: fi as i16,
                            ap_cost: np_ap as i8, fat_cost: np_fat as i8, aux_tile: -1,
                        });
                        break;
                    }
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_RF_BEARDED_BLADE) != 0
        && (a.effects2 & EFF2_BEARDED_BLADE) == 0
        && a.disarm_turns == 0
        && !a.is_live_slot_root_unusable(SSID_RF_BEARDED_BLADE)
    {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_BEARDED_BLADE, 3, 15);
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_RF_BEARDED_BLADE, dest_tile: a.tile, target_uid: -1,
                ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
            });
        }
    }
    if (a.tac_abil_mask & TAC_RF_FOLLOW_UP) != 0
        && (a.effects2 & EFF2_FOLLOW_UP) == 0
        && a.disarm_turns == 0
        && a.is_2h()
        && !a.is_ranged()
        && a.pri_is_wep != 0
        && my_zoc == 0
        && !a.is_live_slot_root_unusable(SSID_RF_FOLLOW_UP)
    {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_FOLLOW_UP, 4, 30);
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_RF_FOLLOW_UP, dest_tile: a.tile, target_uid: -1,
                ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
            });
        }
    }
    if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_ANY) != 0 && a.ap >= 4 {
        if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_BIG) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM_BIG) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM_BIG, 4, 25);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                let mut nf_r = 0i32;
                for dir in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][dir];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let u = b.occ_actor[nb as usize] as usize;
                        if b.actors[u].alive() && b.actors[u].side != side && (b.actors[u].effects2 & EFF2_LINDWURM_FLAG) == 0 {
                            nf_r += 1;
                        }
                    }
                }
                if nf_r >= 1 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_TAIL_SLAM_BIG, dest_tile: a.tile, target_uid: -1,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: a.tile,
                    });
                }
            }
        }
        if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_SPLIT) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM_SPLIT) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM_SPLIT, 4, 25);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                let mut best_aim = -1i16;
                let mut best_h = 0i32;
                for dir in 0..6 {
                    let aim = b.map.neighbors[a.tile as usize][dir];
                    if aim < 0 { continue; }
                    let (ln, nl) = aoe_split_tiles(&b.map, a.tile, aim);
                    let h = eval_aoe_tiles(b, side, &ln[..nl]).0 as i32;
                    if h > best_h { best_h = h; best_aim = aim; }
                }
                if best_aim >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_TAIL_SLAM_SPLIT, dest_tile: a.tile, target_uid: -1,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: best_aim,
                    });
                }
            }
        }
        if (a.tac_abil_mask & TAC_MON_TAIL_SLAM) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM, 4, 20);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                let mut best_aim = -1i16;
                let mut best_h = 0i32;
                for dir in 0..6 {
                    let aim = b.map.neighbors[a.tile as usize][dir];
                    if aim < 0 { continue; }
                    let (arc, na) = aoe_swing_tiles(&b.map, a.tile, aim);
                    let h = eval_aoe_tiles(b, side, &arc[..na]).0 as i32;
                    if h > best_h { best_h = h; best_aim = aim; }
                }
                if best_aim >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_TAIL_SLAM_STD, dest_tile: a.tile, target_uid: -1,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: best_aim,
                    });
                }
            }
        }
    }

    // Round 5: #65 Bestial Vigor, #66 Sanguine Curse, #67 Wail, #68 Schrat Small Root,
    //          #69 Grave Chill + all 5 alchemy flasks, #70 Vampire Bite, A5 targeted Taunt
    if (a.tac_abil_mask & TAC_RF_BESTIAL_VIGOR) != 0
        && a.bestial_vigor_spent == 0
        && !a.is_live_slot_root_unusable(SSID_RF_BESTIAL_VIGOR)
    {
        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
            act_type: EACT_RECOVER_OR_BREAK, sub_op: ESUB_RF_BESTIAL_VIGOR, dest_tile: a.tile, target_uid: -1,
            ap_cost: 0, fat_cost: 0, aux_tile: -1,
        });
    }
    if (a.tac_abil_mask & TAC_RF_SANGUINE_CURSE) != 0 && !a.is_live_slot_root_unusable(SSID_RF_SANGUINE_CURSE) {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_SANGUINE_CURSE, 3, 0);
        let (rmin, rmax) = a.slot_range(SSID_RF_SANGUINE_CURSE, 1, 7);
        let has_live_victim = a.sanguine_victim_uid >= 0
            && (a.sanguine_victim_uid as usize) < b.n_actors
            && b.actors[a.sanguine_victim_uid as usize].alive()
            && ((b.actors[a.sanguine_victim_uid as usize].effects2 & EFF2_SANGUINE_CURSE) != 0
                || b.actors[a.sanguine_victim_uid as usize].sanguine_turns > 0);
        if !has_live_victim && a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (rmin..=rmax).contains(&d) && (e.effects2 & EFF2_SANGUINE_CURSE) == 0 && e.sanguine_turns == 0
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_CC_DEBUFF, sub_op: ESUB_RF_SANGUINE_CURSE, dest_tile: a.tile, target_uid: fi as i16,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                    });
                    break;
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_RF_WAIL) != 0 && !a.is_live_slot_root_unusable(SSID_RF_WAIL) {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_WAIL, 6, 0);
        let (rmin, rmax) = a.slot_range(SSID_RF_WAIL, 1, 6);
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (rmin..=rmax).contains(&d) && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_MORALE_CASTER, sub_op: ESUB_RF_WAIL, dest_tile: a.tile, target_uid: fi as i16,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                    });
                    break;
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_SCHRAT_SMALL_ROOT) != 0 && !a.is_live_slot_root_unusable(SSID_SCHRAT_SMALL_ROOT) {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_SCHRAT_SMALL_ROOT, 6, 25);
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_CC_DEBUFF, sub_op: ESUB_SCHRAT_SMALL_ROOT, dest_tile: a.tile, target_uid: fi as i16,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                    });
                    break;
                }
            }
        }
    }
    if (a.bomb_mask & (BOMB_GRAVE_CHILL | BOMB_DAZE | BOMB_FIRE | BOMB_ACID | BOMB_HOLY)) != 0 && a.ap >= 5 {
        for &(bit, sub_op, ssid_b) in &[
            (BOMB_GRAVE_CHILL, ESUB_BOMB_GRAVE_CHILL, SSID_BOMB_GRAVE_CHILL),
            (BOMB_DAZE, ESUB_BOMB_DAZE, SSID_BOMB_DAZE),
            (BOMB_FIRE, ESUB_BOMB_FIRE, SSID_BOMB_FIRE),
            (BOMB_ACID, ESUB_BOMB_ACID, SSID_BOMB_ACID),
            (BOMB_HOLY, ESUB_BOMB_HOLY, SSID_BOMB_HOLY),
        ] {
            if (a.bomb_mask & bit) == 0 || a.is_live_slot_root_unusable(ssid_b) { continue; }
            let is_sling = (a.sling_bomb_mask & bit) != 0 && sub_op != ESUB_BOMB_GRAVE_CHILL;
            if is_sling && my_zoc > 0 { continue; }
            let (ap_c, fat_c) = a.slot_ap_fat(ssid_b, 5, if is_sling { 25 } else { 20 });
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) { continue; }
            let (rmin, rmax) = a.slot_range(ssid_b, if is_sling { 2 } else { 1 }, if is_sling { 6 } else { 3 });
            let mut best_ti: i16 = -1;
            let mut best_sc = -1e9f32;
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let ft = e.tile;
                let d = b.map.tile_dist(a.tile, ft);
                let delta = b.map.levels[a.tile as usize] - b.map.levels[ft as usize];
                if sub_op == ESUB_BOMB_GRAVE_CHILL && !(0..=3).contains(&delta) { continue; }
                if d < rmin || d > rmax + if is_sling { delta.max(0) as i32 } else { 0 } || !has_los(&b.map, a.tile, ft) {
                    continue;
                }
                let mut f_cnt = 0i32;
                let mut a_cnt = 0i32;
                for i in 0..b.n_actors {
                    if b.actors[i].alive() && b.actors[i].tile >= 0 && b.map.tile_dist(ft, b.actors[i].tile) <= 1 {
                        if b.actors[i].side == side { a_cnt += 1; } else { f_cnt += 1; }
                    }
                }
                let sc = (f_cnt as f32) * 25.0 - (a_cnt as f32) * 35.0;
                if sc > best_sc { best_sc = sc; best_ti = fi as i16; }
            }
            if best_ti >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_AOE_OR_SPECIAL, sub_op, dest_tile: a.tile, target_uid: best_ti,
                    ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: b.actors[best_ti as usize].tile,
                });
            }
        }
    }
    if (a.tac_abil_mask & TAC_VAMPIRE_BITE) != 0
        && (a.pri_is_wep == 0 || a.disarm_turns > 0)
        && !a.is_live_slot_root_unusable(SSID_VAMPIRE_BITE)
    {
        let vp = AttackProfile::vampire_bite_of(a);
        if a.ap >= vp.ap_cost && (!a.uses_fatigue() || a.fat + vp.fat_cost <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1 && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_ATTACK_MELEE, sub_op: ESUB_VAMPIRE_BITE, dest_tile: a.tile, target_uid: fi as i16,
                        ap_cost: vp.ap_cost as i8, fat_cost: vp.fat_cost as i8, aux_tile: -1,
                    });
                    break;
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_TAUNT) != 0 && !a.is_live_slot_root_unusable(SSID_TAUNT) {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAUNT, 4, 15);
        let (rmin, rmax) = a.slot_range(SSID_TAUNT, 1, 3);
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            let mut best_ti: i16 = -1;
            let mut best_sc = -1e9f32;
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (rmin..=rmax).contains(&d) && (e.effects2 & EFF2_TAUNTED) == 0 && !e.is_stunned()
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                {
                    let sc = (if e.is_2h() || (e.flags & FL_HVT_ELITE) != 0 { 35.0 } else { 10.0 }) + if d == 1 { 20.0 } else { 0.0 };
                    if sc > best_sc { best_sc = sc; best_ti = fi as i16; }
                }
            }
            if best_ti >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_TAUNT, dest_tile: a.tile, target_uid: best_ti,
                    ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                });
            }
        }
    }

    // Round 6 (#87 rf_zombie_orc_bite & #88 rf_heavy_cleave / rf_great_cleave) + Hook Shield / Split Shield / Riposte / Monster actives
    if a.n_skill_slots > 0 && min_ed <= 2 {
        let mut z_slot: Option<usize> = None;
        let mut gc_slot: Option<usize> = None;
        let mut hc_slot: Option<usize> = None;
        let ns = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for si in 0..ns {
            match a.skill_slots[si].ssid {
                SSID_ZOMBIE_ORC_BITE => if z_slot.is_none() { z_slot = Some(si); },
                SSID_RF_GREAT_CLEAVE => if gc_slot.is_none() { gc_slot = Some(si); },
                SSID_RF_HEAVY_CLEAVE => if hc_slot.is_none() { hc_slot = Some(si); },
                _ => {}
            }
        }
        if let Some(zidx) = z_slot {
            if !a.is_live_slot_root_unusable(SSID_ZOMBIE_ORC_BITE) {
                let zp = AttackProfile::from_secondary_slot(a, a.skill_slots[zidx], a.slot_dmg_meta[zidx], Some(zidx));
                if a.ap >= zp.ap_cost && (!a.uses_fatigue() || a.fat + zp.fat_cost <= a.fat_max) {
                    for &fi in &foes[..nf] {
                        let e = &b.actors[fi];
                        if b.map.tile_dist(a.tile, e.tile) == 1 && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 {
                            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                                act_type: EACT_ATTACK_MELEE, sub_op: ESUB_ZOMBIE_ORC_BITE, dest_tile: a.tile, target_uid: fi as i16,
                                ap_cost: zp.ap_cost as i8, fat_cost: zp.fat_cost as i8, aux_tile: -1,
                            });
                            break;
                        }
                    }
                }
            }
        }
        if a.disarm_turns == 0 {
            for &(opt_idx, clv_ssid, clv_sub) in &[(gc_slot, SSID_RF_GREAT_CLEAVE, ESUB_GREAT_CLEAVE), (hc_slot, SSID_RF_HEAVY_CLEAVE, ESUB_HEAVY_CLEAVE)] {
                if let Some(cidx) = opt_idx {
                    if !a.is_live_slot_root_unusable(clv_ssid) {
                        let cp = AttackProfile::from_secondary_slot(a, a.skill_slots[cidx], a.slot_dmg_meta[cidx], Some(cidx));
                        if a.ap >= cp.ap_cost && (!a.uses_fatigue() || a.fat + cp.fat_cost <= a.fat_max) {
                            for &fi in &foes[..nf] {
                                let e = &b.actors[fi];
                                let d = b.map.tile_dist(a.tile, e.tile);
                                if d >= cp.min_r && d <= cp.max_r && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 {
                                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                                        act_type: EACT_ATTACK_MELEE, sub_op: clv_sub, dest_tile: a.tile, target_uid: fi as i16,
                                        ap_cost: cp.ap_cost as i8, fat_cost: cp.fat_cost as i8, aux_tile: -1,
                                    });
                                    break;
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_HOOK_SHIELD) != 0 && a.disarm_turns == 0 && !a.is_live_slot_root_unusable(SSID_HOOK_SHIELD) {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_HOOK_SHIELD, 3, 25);
        let (rmin, rmax) = a.slot_range(SSID_HOOK_SHIELD, 1, (a.pri_max_r as i32).clamp(1, 2));
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (rmin..=rmax).contains(&d) && e.has_shield() && (e.effects & EFF_HOOKED_SHIELD) == 0 && !has_linked_shieldwall(b, fi)
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_CC_DEBUFF, sub_op: ESUB_HOOK_SHIELD, dest_tile: a.tile, target_uid: fi as i16,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                    });
                    break;
                }
            }
        }
    }
    if (a.skills & SK_SPLIT_SHIELD) != 0 && a.disarm_turns == 0 && my_zoc >= 1 && a.ap >= 4 {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_SPLIT_SHIELD, 4, 18);
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
            for &fi in &foes[..nf] {
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1 && e.has_shield() && e.sh_cond > 0
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_SPLIT_SHIELD, dest_tile: a.tile, target_uid: fi as i16,
                        ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
                    });
                    break;
                }
            }
        }
    }
    if (a.skills & SK_RIPOSTE) != 0 && (a.effects & EFF_RIPOSTE) == 0 && (a.perks2 & PERK2_EN_GARDE) == 0 && a.disarm_turns == 0 {
        let (ap_c, fat_c) = a.slot_ap_fat(SSID_RIPOSTE, 4, 25);
        if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) && (my_zoc >= 1 || min_ed <= 2) {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_SHIELDWALL, sub_op: ESUB_RIPOSTE, dest_tile: a.tile, target_uid: -1,
                ap_cost: ap_c as i8, fat_cost: fat_c as i8, aux_tile: -1,
            });
        }
    }
    if (a.skills & SK_GOBLIN_WHIP) != 0 && a.ap >= 3 {
        for dir in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][dir];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                if b.actors[au].alive() && b.actors[au].side == side && b.actors[au].morale < MORALE_CONFIDENT {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_MORALE_CASTER, sub_op: ESUB_GOBLIN_WHIP, dest_tile: a.tile, target_uid: au as i16,
                        ap_cost: 3, fat_cost: 0, aux_tile: -1,
                    });
                    break;
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_HEX) != 0 && (a.effects & EFF_HEX_MASTER) == 0 && a.ap >= 4 {
        for &fi in &foes[..nf] {
            if (1..=8).contains(&b.map.tile_dist(a.tile, b.actors[fi].tile)) {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_MON_HEX, dest_tile: a.tile, target_uid: fi as i16,
                    ap_cost: 4, fat_cost: 15, aux_tile: -1,
                });
                break;
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_CHARM) != 0 && a.ap >= 5 {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if !e.is_undead() && (e.effects & EFF_CHARMED) == 0 && (1..=7).contains(&b.map.tile_dist(a.tile, e.tile)) {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_MON_CHARM, dest_tile: a.tile, target_uid: fi as i16,
                    ap_cost: 5, fat_cost: 20, aux_tile: -1,
                });
                break;
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_SERPENT_HOOK) != 0 && !a.is_rooted() && a.ap >= 6 {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if (1..=3).contains(&d) && !e.is_rooted() && (e.flags & FL_IMM_KB) == 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_MON_SERPENT_HOOK, dest_tile: a.tile, target_uid: fi as i16,
                    ap_cost: 6, fat_cost: 20, aux_tile: -1,
                });
                break;
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_GROW_SHIELD) != 0 && !a.has_shield() && a.ap >= 5 {
        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
            act_type: EACT_SHIELDWALL, sub_op: ESUB_MON_GROW_SHIELD, dest_tile: a.tile, target_uid: -1,
            ap_cost: 5, fat_cost: 50, aux_tile: -1,
        });
    }
    if (a.tac_abil_mask & TAC_MON_FEAST) != 0 && a.ap >= 4 && (b.corpse_tile[a.tile as usize] & CORPSE_PRESENT) != 0 {
        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
            act_type: EACT_RECOVER_OR_BREAK, sub_op: ESUB_MON_FEAST, dest_tile: a.tile, target_uid: -1,
            ap_cost: 4, fat_cost: 15, aux_tile: a.tile,
        });
    }
    if (a.tac_abil_mask & TAC_MON_SWALLOW) != 0 && a.nach_tier >= 3 && a.swallowed_uid < 0 && a.ap >= 9 {
        for &fi in &foes[..nf] {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_rooted() && (e.flags & FL_IMM_KB) == 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_MON_SWALLOW, dest_tile: a.tile, target_uid: fi as i16,
                    ap_cost: 9, fat_cost: 25, aux_tile: -1,
                });
                break;
            }
        }
    }

    // 4. Primary Attack in place (up to 2 best targets: highest kill/damage & nearest/softest)
    let pri = AttackProfile::primary_of(&a);
    let can_pri = (a.disarm_turns == 0 || pri.is_zombie_orc_bite)
        && a.ap >= pri.ap_cost
        && (!a.uses_fatigue() || a.fat + pri.fat_cost <= a.fat_max)
        && (!pri.is_ranged || (my_zoc == 0 && has_usable_ammo(&a)));
    if can_pri {
        let mut best_t1: i16 = -1;
        let mut best_s1 = -1e9f32;
        let mut best_t2: i16 = -1;
        let mut best_s2 = -1e9f32;
        for &fi in &foes[..nf] {
            let fe = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, fe.tile);
            if d < pri.min_r || d > pri.max_r { continue; }
            if !pri.is_ranged && (b.map.levels[a.tile as usize] - b.map.levels[fe.tile as usize]).abs() > 1 {
                continue;
            }
            let (ehp, earm) = expected_damage_against(b, uid, fi, &pri);
            if ehp <= 0.0 && earm <= 0.0 { continue; }
            let kill_b = if ehp >= fe.hp as f32 { 60.0 } else { 0.0 };
            let sc = ehp * 1.4 + earm * 0.45 + kill_b + if fe.is_ranged() || fe.is_chief() { 18.0 } else { 0.0 };
            if sc > best_s1 {
                best_s2 = best_s1; best_t2 = best_t1;
                best_s1 = sc; best_t1 = fi as i16;
            } else if sc > best_s2 {
                best_s2 = sc; best_t2 = fi as i16;
            }
        }
        let atk_type = if pri.is_ranged { EACT_ATTACK_RANGED } else { EACT_ATTACK_MELEE };
        if best_t1 >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: atk_type, sub_op: ESUB_NONE, dest_tile: a.tile, target_uid: best_t1,
                ap_cost: pri.ap_cost as i8, fat_cost: pri.fat_cost as i8, aux_tile: -1,
            });
        }
        if best_t2 >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: atk_type, sub_op: ESUB_NONE, dest_tile: a.tile, target_uid: best_t2,
                ap_cost: pri.ap_cost as i8, fat_cost: pri.fat_cost as i8, aux_tile: -1,
            });
        }
        // Aimed Shot option for archers (EBC5 respects live skill slots, usability, fatigue & range!)
        if pri.is_ranged && best_t1 >= 0 {
            if enable_v5_macros {
                let has_as = (a.has_skill_slot(SSID_AIMED_SHOT)
                    || ((a.skills & SK_AIMED_SHOT) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0))
                    && !a.is_live_slot_root_unusable(SSID_AIMED_SHOT);
                if has_as {
                    let (as_ap, as_fat) = a.slot_ap_fat(SSID_AIMED_SHOT, 7, 20);
                    let (as_rmin, as_rmax) = a.slot_range(SSID_AIMED_SHOT, 2, 8);
                    let d_bt1 = b.map.tile_dist(a.tile, b.actors[best_t1 as usize].tile);
                    if a.ap >= as_ap
                        && (!a.uses_fatigue() || a.fat + as_fat <= a.fat_max)
                        && d_bt1 >= as_rmin
                        && d_bt1 <= as_rmax
                    {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_ATTACK_RANGED, sub_op: ESUB_AIMED_SHOT, dest_tile: a.tile, target_uid: best_t1,
                            ap_cost: as_ap as i8, fat_cost: as_fat as i8, aux_tile: -1,
                        });
                    }
                }
            } else if (a.skills & SK_AIMED_SHOT) != 0 && a.ap >= 7 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_ATTACK_RANGED, sub_op: ESUB_AIMED_SHOT, dest_tile: a.tile, target_uid: best_t1,
                    ap_cost: 7, fat_cost: 14, aux_tile: -1,
                });
            }
        }
    }

    // 5. Shieldwall in place
    let (sw_ap, sw_fat) = shieldwall_costs(b, uid);
    let can_sw = a.has_shield()
        && (a.skills & SK_SHIELDWALL) != 0
        && (a.effects & EFF_SHIELDWALL) == 0
        && a.ap >= sw_ap
        && (!a.uses_fatigue() || a.fat + sw_fat <= a.fat_max);
    if can_sw {
        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
            act_type: EACT_SHIELDWALL, sub_op: ESUB_NONE, dest_tile: a.tile, target_uid: -1,
            ap_cost: sw_ap as i8, fat_cost: sw_fat as i8, aux_tile: -1,
        });
    }

    // 5b. Gen 90 EBC5 ①: ZoC Tactical Disengage / Reposition (Footwork, Rotation, Darkflight)
    if enable_v5_macros && !a.is_rooted() && a.ap >= 3 {
        let can_step_z = |from_t: i16, to_t: i16| -> bool {
            to_t >= 0
                && b.occ_actor[to_t as usize] < 0
                && b.map.static_blocked[to_t as usize] == 0
                && (b.map.levels[to_t as usize] - b.map.levels[from_t as usize]).abs() <= 1
        };
        if my_zoc > 0 && ((a.skills & SK_FOOTWORK) != 0 || a.has_skill_slot(SSID_FOOTWORK)) {
            let (fw_ap, fw_fat) = a.slot_ap_fat(SSID_FOOTWORK, 3, 20);
            if a.ap >= fw_ap && (!a.uses_fatigue() || a.fat + fw_fat <= a.fat_max) {
                let mut best_fw = [-1i16; 2];
                let mut best_fw_sc = [-1e9f32; 2];
                for dir in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][dir];
                    if !can_step_z(a.tile, nb) { continue; }
                    let nz = zoc_count_at(b, nb, side);
                    let mut d_min = 99i32;
                    for &fi in &foes[..nf] { d_min = d_min.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                    let sc = ((my_zoc - nz) as f32) * 30.0 + (d_min as f32) * 8.0 + (b.map.levels[nb as usize] as f32) * 4.0;
                    if sc > best_fw_sc[0] {
                        best_fw_sc[1] = best_fw_sc[0];
                        best_fw[1] = best_fw[0];
                        best_fw_sc[0] = sc;
                        best_fw[0] = nb;
                    } else if sc > best_fw_sc[1] {
                        best_fw_sc[1] = sc;
                        best_fw[1] = nb;
                    }
                }
                for &t in &best_fw {
                    if t >= 0 {
                        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                            act_type: EACT_MOVE_RETREAT, sub_op: ESUB_FOOTWORK, dest_tile: t, target_uid: -1,
                            ap_cost: fw_ap as i8, fat_cost: fw_fat as i8, aux_tile: -1,
                        });
                    }
                }
            }
        }
        if ((a.skills & SK_ROTATION) != 0 || a.has_skill_slot(SSID_ROTATION)) && my_zoc > 0 {
            let (rot_ap, rot_fat) = a.slot_ap_fat(SSID_ROTATION, 3, 25);
            if a.ap >= rot_ap && (!a.uses_fatigue() || a.fat + rot_fat <= a.fat_max) {
                let mut best_al: i16 = -1;
                let mut best_al_t: i16 = -1;
                let mut best_al_sc = -1e9f32;
                for dir in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][dir];
                    if nb < 0 || b.occ_actor[nb as usize] < 0 { continue; }
                    let au = b.occ_actor[nb as usize] as usize;
                    if au == uid || !b.actors[au].alive() || b.actors[au].side != side || b.actors[au].is_rooted() { continue; }
                    let al = &b.actors[au];
                    let al_zoc = zoc_count_at(b, al.tile, side);
                    let sc = (1.0 - al.hp_pct()) * 40.0 + if al.is_ranged() || (al.flags & FL_HVT_CASTER) != 0 { 25.0 } else { 0.0 }
                        + (al_zoc - my_zoc) as f32 * 8.0 + if a.has_shield() { 10.0 } else { 0.0 };
                    if sc > best_al_sc {
                        best_al_sc = sc;
                        best_al = au as i16;
                        best_al_t = al.tile;
                    }
                }
                if best_al >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_MOVE_FLANK, sub_op: ESUB_ROTATION, dest_tile: best_al_t, target_uid: best_al,
                        ap_cost: rot_ap as i8, fat_cost: rot_fat as i8, aux_tile: -1,
                    });
                }
            }
        }
        if a.has_skill_slot(SSID_UC_BLOOD_FLIGHT) {
            let (df_ap, df_fat) = a.slot_ap_fat(SSID_UC_BLOOD_FLIGHT, 3, 15);
            if a.ap >= df_ap && (!a.uses_fatigue() || a.fat + df_fat <= a.fat_max) {
                let mut best_df_t = -1i16;
                let mut best_df_sc = -1e9f32;
                let mut best_df_tgt = -1i16;
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    if b.map.tile_dist(a.tile, fe.tile) > 10 { continue; }
                    for dir in 0..6 {
                        let nb = b.map.neighbors[fe.tile as usize][dir];
                        if nb < 0 || b.occ_actor[nb as usize] >= 0 || b.map.static_blocked[nb as usize] != 0 { continue; }
                        if b.map.tile_dist(a.tile, nb) > 9 || (b.map.levels[nb as usize] - b.map.levels[fe.tile as usize]).abs() > 1 { continue; }
                        let sc = if fe.is_ranged() || fe.is_chief() { 55.0 } else { 20.0 }
                            + (1.0 - fe.hp_pct()) * 30.0 - (zoc_count_at(b, nb, side) as f32) * 8.0;
                        if sc > best_df_sc {
                            best_df_sc = sc;
                            best_df_t = nb;
                            best_df_tgt = fi as i16;
                        }
                    }
                }
                if best_df_t >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_MOVE_FLANK, sub_op: ESUB_DARKFLIGHT, dest_tile: best_df_t, target_uid: best_df_tgt,
                        ap_cost: df_ap as i8, fat_cost: df_fat as i8, aux_tile: -1,
                    });
                }
            }
        }
    }

    // 5c. Gen 90 EBC5 ②: Bag Swap + Throw / Net / Bomb / Whip Disarm Macros (bitmask-gated, zero heap)
    if enable_v5_macros && (a.n_bag_weapons > 0 || a.bag_bomb_mask != 0 || (a.flags & (FL_BAG_NET | FL_BAG_WHIP)) != 0) {
        let swap_ap: i16 = quick_hands_swap_ap(&a, false, false);
        if (a.flags & FL_BAG_NET) != 0 && a.ap >= swap_ap + 4 && (!a.uses_fatigue() || a.fat + 15 <= a.fat_max) {
            let mut best_t = -1i16;
            let mut best_sc = -1e9f32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                if (fe.effects & EFF_NET) != 0 { continue; }
                let d = b.map.tile_dist(a.tile, fe.tile);
                if d >= 1 && d <= 3 {
                    let sc = (fe.mdef as f32) + if fe.is_2h() || fe.is_chief() { 25.0 } else { 0.0 } - (d as f32) * 4.0;
                    if sc > best_sc { best_sc = sc; best_t = fi as i16; }
                }
            }
            if best_t >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_SWAP_NET, dest_tile: a.tile, target_uid: best_t,
                    ap_cost: (swap_ap + 4) as i8, fat_cost: 15, aux_tile: -1,
                });
            }
        }
        if a.bag_bomb_mask != 0 && a.ap >= swap_ap + 3 && (!a.uses_fatigue() || a.fat + 18 <= a.fat_max) {
            let mut best_t = -1i16;
            let mut best_tile = -1i16;
            let mut best_sc = -1e9f32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, fe.tile);
                if d >= 1 && d <= 3 {
                    let mut adj_f = 1i32;
                    for &fj in &foes[..nf] {
                        if fj != fi && b.map.tile_dist(fe.tile, b.actors[fj].tile) == 1 { adj_f += 1; }
                    }
                    let sc = (adj_f as f32) * 20.0 + (1.0 - fe.hp_pct()) * 10.0;
                    if sc > best_sc { best_sc = sc; best_t = fi as i16; best_tile = fe.tile; }
                }
            }
            if best_t >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_SWAP_BOMB, dest_tile: a.tile, target_uid: best_t,
                    ap_cost: (swap_ap + 3) as i8, fat_cost: 18, aux_tile: best_tile,
                });
            }
        }
        if (a.flags & FL_BAG_WHIP) != 0 && a.ap >= swap_ap + 5 && (!a.uses_fatigue() || a.fat + 20 <= a.fat_max) {
            let mut best_t = -1i16;
            let mut best_sc = -1e9f32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                if fe.disarm_turns > 0 { continue; }
                let d = b.map.tile_dist(a.tile, fe.tile);
                if d >= 1 && d <= 3 {
                    let sc = (fe.dmg_max as f32) + if fe.is_2h() { 25.0 } else { 0.0 };
                    if sc > best_sc { best_sc = sc; best_t = fi as i16; }
                }
            }
            if best_t >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_CC_DEBUFF, sub_op: ESUB_SWAP_WHIP_DISARM, dest_tile: a.tile, target_uid: best_t,
                    ap_cost: (swap_ap + 5) as i8, fat_cost: 20, aux_tile: -1,
                });
            }
        }
        if a.n_bag_weapons > 0 && a.ap >= swap_ap + 4 && !a.is_ranged() && my_zoc == 0 {
            let mut has_bag_throw = false;
            for bi in 0..(a.n_bag_weapons as usize).min(MAX_BAG_WEAPON_SLOTS) {
                let bw = &a.bag_weapons[bi];
                if ((bw.flags & BAG_FL_RANGED) != 0 || bw.kind == BAG_WEP_THROWING) && bw.ammo > 0 {
                    has_bag_throw = true;
                    break;
                }
            }
            if has_bag_throw {
                let mut best_t = -1i16;
                let mut best_sc = -1e9f32;
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, fe.tile);
                    if d >= 2 && d <= 4 {
                        let sc = 100.0 - (fe.hp as f32) * 0.4 - (d as f32) * 8.0;
                        if sc > best_sc { best_sc = sc; best_t = fi as i16; }
                    }
                }
                if best_t >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_ATTACK_RANGED, sub_op: ESUB_SWAP_THROW, dest_tile: a.tile, target_uid: best_t,
                        ap_cost: (swap_ap + 4) as i8, fat_cost: 12, aux_tile: -1,
                    });
                }
            }
        }
    }

    // 5d. Gen 90 EBC5 ④: Secondary Weapon, Stance & Monster Skills from `skill_slots`
    if enable_v5_macros {
    for si in 0..(a.n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
        let sl = a.skill_slots[si];
        if (sl.flags & SSLOT_FL_LIVE_CHECKED) != 0 && (sl.flags & SSLOT_FL_USABLE) == 0 {
            continue;
        }
        let sap = sl.ap_cost as i16;
        let sfat = sl.fat_cost as i16;
        if sap <= 0 || a.ap < sap || (a.uses_fatigue() && a.fat + sfat > a.fat_max) {
            continue;
        }
        match sl.ssid {
            SSID_SPEARWALL if my_zoc == 0 && (a.effects & EFF_SPEARWALL) == 0 && min_ed <= 5 => {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_SHIELDWALL, sub_op: ESUB_SPEARWALL, dest_tile: a.tile, target_uid: -1,
                    ap_cost: sap as i8, fat_cost: sfat as i8, aux_tile: -1,
                });
            }
            SSID_INDOMITABLE if (a.effects & EFF_INDOMITABLE) == 0 && (my_zoc > 0 || min_ed <= 3) => {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_SHIELDWALL, sub_op: ESUB_INDOMITABLE, dest_tile: a.tile, target_uid: -1,
                    ap_cost: sap as i8, fat_cost: sfat as i8, aux_tile: -1,
                });
            }
            SSID_ADRENALINE if (a.effects & EFF_ADRENALINE) == 0 && min_ed <= 6 => {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_RECOVER_OR_BREAK, sub_op: ESUB_ADRENALINE, dest_tile: a.tile, target_uid: -1,
                    ap_cost: sap as i8, fat_cost: sfat as i8, aux_tile: -1,
                });
            }
            SSID_RF_COMMAND | SSID_RF_ENCOURAGE | SSID_RF_BLITZKRIEG | SSID_RF_ONSLAUGHT => {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_MORALE_CASTER, sub_op: ESUB_OFFICER_CMD, dest_tile: a.tile, target_uid: -1,
                    ap_cost: sap as i8, fat_cost: sfat as i8, aux_tile: -1,
                });
            }
            SSID_PUNCTURE | SSID_DECAPITATE | SSID_KNOCK_BACK | SSID_SHIELD_BASH | SSID_HOOK | SSID_REPEL | SSID_DISARM => {
                let (eact, esub) = match sl.ssid {
                    SSID_PUNCTURE => (EACT_ATTACK_MELEE, ESUB_PUNCTURE),
                    SSID_DECAPITATE => (EACT_ATTACK_MELEE, ESUB_DECAPITATE),
                    SSID_KNOCK_BACK | SSID_SHIELD_BASH => (EACT_CC_DEBUFF, ESUB_KNOCK_BACK),
                    SSID_HOOK => (EACT_CC_DEBUFF, ESUB_HOOK),
                    SSID_REPEL => (EACT_CC_DEBUFF, ESUB_REPEL),
                    _ => (EACT_CC_DEBUFF, ESUB_DISARM),
                };
                let rmin = (sl.min_r as i32).max(1);
                let rmax = (sl.max_r as i32).max(rmin);
                if min_ed > rmax {
                    continue;
                }
                let mut bt = -1i16;
                let mut bsc = -1e9f32;
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, fe.tile);
                    if d >= rmin && d <= rmax && (b.map.levels[a.tile as usize] - b.map.levels[fe.tile as usize]).abs() <= 1 {
                        let sc = match sl.ssid {
                            SSID_PUNCTURE => (fe.body_arm as f32) - (fe.hp as f32) * 0.5,
                            SSID_DECAPITATE => (1.0 - fe.hp_pct()) * 100.0,
                            SSID_DISARM => if fe.disarm_turns == 0 { fe.dmg_max as f32 } else { -100.0 },
                            _ => 50.0 - (fe.mdef as f32),
                        };
                        if sc > bsc { bsc = sc; bt = fi as i16; }
                    }
                }
                if bt >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: eact, sub_op: esub, dest_tile: a.tile, target_uid: bt,
                        ap_cost: sap as i8, fat_cost: sfat as i8, aux_tile: -1,
                    });
                }
            }
            SSID_SECONDARY_ATTACK if (sl.sec_flags as u16 & SEC_FL_LUNGE) != 0 && my_zoc == 0 && min_ed <= 2 && !a.is_rooted() => {
                // 2-hex gap-close Lunge
                let mut bt = -1i16;
                let mut bdst = -1i16;
                let mut bsc = -1e9f32;
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    if b.map.tile_dist(a.tile, fe.tile) == 2 {
                        for dir in 0..6 {
                            let mid = b.map.neighbors[a.tile as usize][dir];
                            if mid >= 0 && b.occ_actor[mid as usize] < 0 && b.map.static_blocked[mid as usize] == 0
                                && b.map.tile_dist(mid, fe.tile) == 1
                                && (b.map.levels[mid as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                                && (b.map.levels[mid as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
                            {
                                let sc = 80.0 - (fe.hp as f32) * 0.4;
                                if sc > bsc { bsc = sc; bt = fi as i16; bdst = mid; }
                            }
                        }
                    }
                }
                if bt >= 0 {
                    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                        act_type: EACT_STEP_AND_ATTACK, sub_op: ESUB_LUNGE, dest_tile: bdst, target_uid: bt,
                        ap_cost: sap as i8, fat_cost: sfat as i8, aux_tile: -1,
                    });
                }
            }
            _ => {}
        }
    }
    }

    // 5e. Gen 90 EBC5 ③: Ranged & Goblin Turn-Level Combos (`Reload -> Shoot` & `Attack -> Retreat`)
    if enable_v5_macros
        && ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0)
        && (a.flags & FL_IS_LOADED) == 0
        && a.ammo > 0
        && a.ap >= 7
        && my_zoc == 0
    {
        let is_gun = (a.flags2 & FL2_HAS_FIREARM) != 0;
        let rel_ap: i16 = if is_gun { 4 } else { 4 };
        let fire_ap: i16 = if is_gun { 3 } else { 3 };
        let rel_fat: i16 = if is_gun { 15 } else { 15 };
        let max_r = if is_gun { 2 } else { a.pri_max_r.max(6) as i32 };
        if a.ap >= rel_ap + fire_ap && (!a.uses_fatigue() || a.fat + rel_fat + 5 <= a.fat_max) {
            let mut bt = -1i16;
            let mut bsc = -1e9f32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, fe.tile);
                if d >= 1 && d <= max_r {
                    let sc = 90.0 - (fe.hp as f32) * 0.35 - (d as f32) * 5.0;
                    if sc > bsc { bsc = sc; bt = fi as i16; }
                }
            }
            if bt >= 0 {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_ATTACK_RANGED, sub_op: ESUB_RELOAD_AND_SHOOT, dest_tile: a.tile, target_uid: bt,
                    ap_cost: (rel_ap + fire_ap) as i8, fat_cost: (rel_fat + 5) as i8, aux_tile: -1,
                });
            }
        }
    }
    if enable_v5_macros && pri.is_ranged && has_usable_ammo(&a) && my_zoc == 0 && !a.is_rooted() && a.ap >= pri.ap_cost + 2 && min_ed <= 6 {
        let mut best_shot_t = -1i16;
        let mut best_shot_sc = -1e9f32;
        for &fi in &foes[..nf] {
            let fe = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, fe.tile);
            if d >= pri.min_r && d <= pri.max_r {
                let sc = 100.0 - (fe.hp as f32) * 0.35 - (fe.rdef as f32) * 1.1;
                if sc > best_shot_sc { best_shot_sc = sc; best_shot_t = fi as i16; }
            }
        }
        if best_shot_t >= 0 {
            let mut ret_t = a.tile;
            let mut rem_ap = a.ap - pri.ap_cost;
            let mut m_ap_tot = 0i16;
            let mut m_fat_tot = 0i16;
            let mut cur_d = min_ed;
            for _ in 0..2 {
                if rem_ap < 2 { break; }
                let mut nxt = -1i16;
                let mut nxt_ap = 0i16;
                let mut nxt_fat = 0i16;
                let mut nxt_d = cur_d;
                for dir in 0..6 {
                    let nb = b.map.neighbors[ret_t as usize][dir];
                    if nb < 0 || b.occ_actor[nb as usize] >= 0 || b.map.static_blocked[nb as usize] != 0 { continue; }
                    let dl = b.map.levels[nb as usize] - b.map.levels[ret_t as usize];
                    if dl.abs() > 1 { continue; }
                    let (sa, sf) = a.step_ap_fat(b.map.movement_key(nb as usize), dl);
                    if sa > rem_ap || (a.uses_fatigue() && a.fat + pri.fat_cost + m_fat_tot + sf > a.fat_max) { continue; }
                    if zoc_count_at(b, nb, side) > 0 { continue; }
                    let mut d = 99i32;
                    for &fi in &foes[..nf] { d = d.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                    if d > nxt_d {
                        nxt = nb; nxt_ap = sa; nxt_fat = sf; nxt_d = d;
                    }
                }
                if nxt < 0 { break; }
                ret_t = nxt;
                rem_ap -= nxt_ap;
                m_ap_tot += nxt_ap;
                m_fat_tot += nxt_fat;
                cur_d = nxt_d;
            }
            if ret_t != a.tile {
                push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                    act_type: EACT_STEP_AND_ATTACK, sub_op: ESUB_ATK_AND_RETREAT, dest_tile: ret_t, target_uid: best_shot_t,
                    ap_cost: (pri.ap_cost + m_ap_tot).min(120) as i8,
                    fat_cost: (pri.fat_cost + m_fat_tot).min(120) as i8,
                    aux_tile: a.tile,
                });
            }
        }
    }

    // 6. Zero-Dijkstra Fast Movement & Composite `Step + Attack` / `Step + Shieldwall` + Gen 90 Full-AP Flank & Retreat!
    if my_zoc == 0 && !a.is_rooted() && (a.effects & (EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE)) == 0 && a.ap >= 2 {
        let step_ap_fat_of = |from_t: i16, to_t: i16| -> (i16, i16) {
            let dl = b.map.levels[to_t as usize] - b.map.levels[from_t as usize];
            a.step_ap_fat(b.map.movement_key(to_t as usize), dl)
        };
        let can_step = |from_t: i16, to_t: i16| -> bool {
            to_t >= 0
                && b.occ_actor[to_t as usize] < 0
                && b.map.static_blocked[to_t as usize] == 0
                && (b.map.levels[to_t as usize] - b.map.levels[from_t as usize]).abs() <= 1
        };

        let mut best_adv_t = -1i16;
        let mut best_adv_ap = 0i16;
        let mut best_adv_fat = 0i16;
        let mut best_flank_t = -1i16;
        let mut best_flank_sc = -1e9f32;
        let mut best_flank_ap = 0i16;
        let mut best_flank_fat = 0i16;
        let mut best_ret_t = -1i16;
        let mut best_ret_ap = 0i16;
        let mut best_ret_fat = 0i16;
        let mut best_sa_t = -1i16;
        let mut best_sa_tgt = -1i16;
        let mut best_sa_sc = -1e9f32;
        let mut best_sa_ap = 0i8;
        let mut best_sa_fat = 0i8;
        let mut best_ssw_t = -1i16;
        let mut best_ssw_sc = -1e9f32;
        let mut best_ssw_ap = 0i8;
        let mut best_ssw_fat = 0i8;

        // Gen 87 Pillar 2: Ancient Skeleton phalanx / rear-pike formation prototype
        let is_skel = (a.flags & FL_SKELETON) != 0;
        let mut skel_form_t = -1i16;
        let mut skel_form_sc = -1e9f32;
        let mut skel_form_ap = 0i16;
        let mut skel_form_fat = 0i16;
        let mut best_srel_t = -1i16;
        let mut best_srel_ap = 0i8;
        let mut best_srel_fat = 0i8;
        let want_srel = enable_v5_macros
            && ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0)
            && (a.flags & FL_IS_LOADED) == 0
            && a.ammo > 0
            && a.ap >= 6;

        let nearest_foe_tile = b.actors[nearest_foe].tile;
        let has_hostile_spw = !crate::policy::is_spearwall_rusher_rs(&a)
            && foes[..nf].iter().any(|&fi| (b.actors[fi].effects & EFF_SPEARWALL) != 0);
        let want_sa = a.ap >= pri.ap_cost + 2 && (!pri.is_ranged || has_usable_ammo(&a));
        let want_ssw = can_sw && a.ap >= sw_ap + 2 && min_ed <= 6;

        // 6a. Fast 1-ring (+ best 1-tile 2-ring & 3-ring ranged expansion) evaluation for Step+Attack, Step+Reload, Step+Shieldwall, and Flank
        let mut cand_tiles = [-1i16; 18];
        let mut cand_aps = [0i16; 18];
        let mut cand_fats = [0i16; 18];
        let mut n_ct = 0usize;
        let mut ring1_best = -1i16;
        let mut ring1_ap = 0i16;
        let mut ring1_fat = 0i16;
        let mut ring1_d = 99i32;
        for dir in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][dir];
            if !can_step(a.tile, nb) { continue; }
            let (m_ap, m_fat) = step_ap_fat_of(a.tile, nb);
            if m_ap > a.ap || (a.uses_fatigue() && a.fat + m_fat > a.fat_max) { continue; }
            cand_tiles[n_ct] = nb;
            cand_aps[n_ct] = m_ap;
            cand_fats[n_ct] = m_fat;
            n_ct += 1;
            if a.ap - m_ap >= 2 && zoc_count_at(b, nb, side) == 0 {
                let spw_d_pen = if has_hostile_spw && crate::policy::adj_hostile_spearwall_count(b, nb, side) > 0 { 6 } else { 0 };
                let dn = b.map.tile_dist(nb, nearest_foe_tile) + spw_d_pen;
                if dn < ring1_d {
                    ring1_d = dn;
                    ring1_best = nb;
                    ring1_ap = m_ap;
                    ring1_fat = m_fat;
                }
            }
        }
        if (min_ed <= 5 || pri.is_ranged || want_srel) && a.ap >= 4 && ring1_best >= 0 {
            let mut ring2_best = -1i16;
            let mut ring2_ap = 0i16;
            let mut ring2_fat = 0i16;
            let mut ring2_d = ring1_d;
            for dir in 0..6 {
                if n_ct >= 14 { break; }
                let nb2 = b.map.neighbors[ring1_best as usize][dir];
                if nb2 == a.tile || !can_step(ring1_best, nb2) { continue; }
                let (s_ap, s_fat) = step_ap_fat_of(ring1_best, nb2);
                let ap2 = ring1_ap + s_ap;
                let fat2 = ring1_fat + s_fat;
                if ap2 > a.ap || (a.uses_fatigue() && a.fat + fat2 > a.fat_max) { continue; }
                let mut dup = false;
                for j in 0..n_ct { if cand_tiles[j] == nb2 { dup = true; break; } }
                if !dup {
                    cand_tiles[n_ct] = nb2;
                    cand_aps[n_ct] = ap2;
                    cand_fats[n_ct] = fat2;
                    n_ct += 1;
                    if pri.is_ranged && a.ap - ap2 >= pri.ap_cost + 2 && zoc_count_at(b, nb2, side) == 0 {
                        let d2 = b.map.tile_dist(nb2, nearest_foe_tile);
                        if d2 < ring2_d {
                            ring2_d = d2; ring2_best = nb2; ring2_ap = ap2; ring2_fat = fat2;
                        }
                    }
                }
            }
            // 3-step ranged perch expansion (covers 3-step Step + QuickShot / FireHandgonne / SlingStone!)
            if enable_v5_macros && pri.is_ranged && ring2_best >= 0 && n_ct < 18 {
                for dir in 0..6 {
                    if n_ct >= 18 { break; }
                    let nb3 = b.map.neighbors[ring2_best as usize][dir];
                    if nb3 == a.tile || !can_step(ring2_best, nb3) { continue; }
                    let (s_ap, s_fat) = step_ap_fat_of(ring2_best, nb3);
                    let ap3 = ring2_ap + s_ap;
                    let fat3 = ring2_fat + s_fat;
                    if ap3 + pri.ap_cost > a.ap || (a.uses_fatigue() && a.fat + fat3 + pri.fat_cost > a.fat_max) { continue; }
                    let mut dup = false;
                    for j in 0..n_ct { if cand_tiles[j] == nb3 { dup = true; break; } }
                    if !dup {
                        cand_tiles[n_ct] = nb3;
                        cand_aps[n_ct] = ap3;
                        cand_fats[n_ct] = fat3;
                        n_ct += 1;
                    }
                }
            }
        }

        for ci in 0..n_ct {
            let t = cand_tiles[ci];
            let m_ap = cand_aps[ci];
            let m_fat = cand_fats[ci];
            let ap_rem = a.ap - m_ap;
            let mut d_near = b.map.tile_dist(t, nearest_foe_tile);
            let mut near_ft_t = nearest_foe_tile;
            let mut best_local_foe: i16 = -1;
            let mut best_local_sc = -1e9f32;
            if min_ed <= 6 || pri.is_ranged || is_skel {
                d_near = 99;
                for &fi in &foes[..nf] {
                    let fe = &b.actors[fi];
                    let d = b.map.tile_dist(t, fe.tile);
                    if d < d_near {
                        d_near = d;
                        near_ft_t = fe.tile;
                    }
                    if want_sa && ap_rem >= pri.ap_cost
                        && (!a.uses_fatigue() || a.fat + m_fat + pri.fat_cost <= a.fat_max)
                        && d >= pri.min_r && d <= pri.max_r
                        && (pri.is_ranged || (b.map.levels[t as usize] - b.map.levels[fe.tile as usize]).abs() <= 1)
                    {
                        let sc = 100.0 - (fe.hp as f32) * 0.4 + if fe.is_ranged() || fe.is_chief() { 25.0 } else { 0.0 };
                        if sc > best_local_sc {
                            best_local_sc = sc;
                            best_local_foe = fi as i16;
                        }
                    }
                }
            }
            let elev = b.map.levels[t as usize] as f32;
            let dz = zoc_count_at(b, t, side) as f32;
            let spw_pen = if has_hostile_spw {
                (crate::policy::adj_hostile_spearwall_count(b, t, side) as f32) * 52.0
            } else {
                0.0
            };
            let mut adj_al = 0i32;
            let mut adj_sh_al = 0i32;
            let mut sh_in_front = false;
            for dir in 0..6 {
                let nb = b.map.neighbors[t as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if ou != uid && b.actors[ou].alive() && b.actors[ou].side == side {
                        adj_al += 1;
                        if b.actors[ou].has_shield() {
                            adj_sh_al += 1;
                            if is_skel && b.map.tile_dist(b.actors[ou].tile, near_ft_t) < d_near {
                                sh_in_front = true;
                            }
                        }
                    }
                }
            }
            if best_local_foe >= 0 && (!pri.is_ranged || dz == 0.0) {
                let pike_screen_b = if is_skel && !a.has_shield() && a.pri_max_r >= 2 && sh_in_front && dz == 0.0 { 28.0 } else { 0.0 };
                let sc = best_local_sc + elev * 10.0 - dz * 8.0 - spw_pen + (adj_al as f32) * 3.0 + pike_screen_b;
                if sc > best_sa_sc {
                    best_sa_sc = sc;
                    best_sa_t = t;
                    best_sa_tgt = best_local_foe;
                    best_sa_ap = (m_ap + pri.ap_cost).min(120) as i8;
                    best_sa_fat = (m_fat + pri.fat_cost).min(120) as i8;
                }
            }
            if want_srel && ap_rem >= 4 && dz == 0.0 && (!a.uses_fatigue() || a.fat + m_fat + 15 <= a.fat_max) {
                if best_srel_t < 0 || elev > b.map.levels[best_srel_t as usize] as f32 {
                    best_srel_t = t;
                    best_srel_ap = (m_ap + 4).min(120) as i8;
                    best_srel_fat = (m_fat + 15).min(120) as i8;
                }
            }
            if want_ssw && ap_rem >= sw_ap && d_near <= 4
                && (!a.uses_fatigue() || a.fat + m_fat + sw_fat <= a.fat_max)
            {
                let phalanx_b = if is_skel { (adj_sh_al as f32) * 18.0 } else { (adj_sh_al as f32) * 6.0 };
                let sc = (5 - d_near) as f32 * 12.0 + (adj_al as f32) * 8.0 + phalanx_b + elev * 8.0 - dz * 3.0 - spw_pen;
                if sc > best_ssw_sc {
                    best_ssw_sc = sc;
                    best_ssw_t = t;
                    best_ssw_ap = (m_ap + sw_ap).min(120) as i8;
                    best_ssw_fat = (m_fat + sw_fat).min(120) as i8;
                }
            }
            // Gen 87 Pillar 2: Ancient Skeleton phalanx shield-line & rear-pike 1-hex-behind-shield formation prototype
            if is_skel {
                let sf_sc = if a.has_shield() && adj_sh_al >= 1 && d_near <= 4 {
                    (adj_sh_al as f32) * 24.0 + (5 - d_near) as f32 * 8.0 + elev * 6.0 - spw_pen
                        + if ap_rem >= sw_ap { 10.0 } else { 0.0 }
                } else if !a.has_shield() && a.pri_max_r >= 2 && sh_in_front && dz == 0.0 && (2..=3).contains(&d_near) {
                    55.0 + if d_near == 2 { 25.0 } else { 0.0 } + elev * 6.0 - spw_pen
                } else {
                    -1e9
                };
                if sf_sc > skel_form_sc {
                    skel_form_sc = sf_sc;
                    skel_form_t = t;
                    skel_form_ap = m_ap;
                    skel_form_fat = m_fat;
                }
            }
            let flank_sc = elev * 14.0
                - spw_pen
                + if a.is_ranged() {
                    (6 - (d_near - 4).abs()) as f32 * 8.0 - dz * 25.0
                } else {
                    (if d_near == 1 { 18.0 } else { (4 - d_near) as f32 * 6.0 }) - dz * 8.0 + (adj_al as f32) * 3.0
                };
            if flank_sc > best_flank_sc {
                best_flank_sc = flank_sc;
                best_flank_t = t;
                best_flank_ap = m_ap;
                best_flank_fat = m_fat;
            }
        }

        // 6a-2. Gen 90 EBC5 ⑤: Lean Single-Walk Mid-Range Flank (1 Advance + <=1 Flank + <=1 Retreat)
        let mut wide_flank_t = -1i16;
        let mut wide_flank_ap = 0i16;
        let mut wide_flank_fat = 0i16;
        let max_walk_steps = if enable_v5_macros { ((a.ap / 2) as usize).clamp(2, 6) } else { 4 };
        let is_beast_flank = (a.flags & FL_BEAST) != 0;
        if enable_v5_macros
            && a.ap >= 4
            && nf > 0
            && ((is_beast_flank && (2..=8).contains(&min_ed)) || (3..=7).contains(&min_ed))
            && !a.is_ranged()
            && (a.flags & FL_HVT_CASTER) == 0
        {
            let mut frag_t: i16 = -1;
            let mut frag_best = -1e9f32;
            for &fi in &foes[..nf] {
                let fe = &b.actors[fi];
                let arm = fe.body_arm + fe.head_arm;
                let sc = if fe.is_ranged() || fe.is_chief() { 60.0 } else { 0.0 }
                    + (250 - arm.min(250)) as f32 * 0.25
                    - (b.map.tile_dist(a.tile, fe.tile) as f32) * 4.0;
                if sc > frag_best {
                    frag_best = sc;
                    frag_t = fe.tile;
                }
            }
            if frag_t >= 0 {
                let fx = b.map.pos_x[frag_t as usize] as f32;
                let fy = b.map.pos_y[frag_t as usize] as f32;
                let ax = b.map.pos_x[a.tile as usize] as f32;
                let ay = b.map.pos_y[a.tile as usize] as f32;
                let vx = fx - ax;
                let vy = fy - ay;
                let flank_steps = max_walk_steps.min(5);
                let primary_sign = if (uid & 1) == 0 { 1.0f32 } else { -1.0f32 };
                for &side_sign in &[primary_sign, -primary_sign] {
                    let mut cur = a.tile;
                    let mut prev_f = -1i16;
                    let mut ap_u = 0i16;
                    let mut fat_u = 0i16;
                    for st in 0..flank_steps {
                        let check_zoc = (st as i32) + 2 >= min_ed;
                        if check_zoc && cur != a.tile && zoc_count_at(b, cur, side) > 0 { break; }
                        let cur_df = b.map.tile_dist(cur, frag_t);
                        let mut nxt = -1i16;
                        let mut nxt_ap = 0i16;
                        let mut nxt_fat = 0i16;
                        let mut nxt_sc = -1e9f32;
                        for dir in 0..6 {
                            let nb = b.map.neighbors[cur as usize][dir];
                            if nb == a.tile || nb == prev_f || !can_step(cur, nb) { continue; }
                            let (sa, sf) = step_ap_fat_of(cur, nb);
                            if ap_u + sa > a.ap || (a.uses_fatigue() && a.fat + fat_u + sf > a.fat_max) { continue; }
                            let df = b.map.tile_dist(nb, frag_t);
                            let nz = if check_zoc || df <= 2 { zoc_count_at(b, nb, side) } else { 0 };
                            if nz > 0 && df > 1 { continue; }
                            let nx = b.map.pos_x[nb as usize] as f32;
                            let ny = b.map.pos_y[nb as usize] as f32;
                            let cross = vx * (ny - ay) - vy * (nx - ax);
                            let side_b = (cross * side_sign).clamp(-8.0, 8.0) * 1.6;
                            let sc = (cur_df - df) as f32 * 12.0 + side_b - (nz as f32) * 12.0 + (b.map.levels[nb as usize] as f32) * 4.0 - (sa as f32) * 1.0;
                            if sc > nxt_sc {
                                nxt_sc = sc;
                                nxt = nb;
                                nxt_ap = sa;
                                nxt_fat = sf;
                            }
                        }
                        if nxt < 0 { break; }
                        prev_f = cur;
                        cur = nxt;
                        ap_u += nxt_ap;
                        fat_u += nxt_fat;
                    }
                    if cur != a.tile {
                        wide_flank_t = cur;
                        wide_flank_ap = ap_u;
                        wide_flank_fat = fat_u;
                        break;
                    }
                }
            }
        }

        // 6b. Fast greedy multi-step Advance walk toward nearest foe (up to full AP `max_walk_steps`)
        let is_caster_or_ghost = (a.flags & FL_HVT_CASTER) != 0 || (a.flags2 & FL2_IS_ENEMY_GHOST) != 0;
        let is_ammo_ranged_or_caster = (a.is_ranged() && has_usable_ammo(&a)) || is_caster_or_ghost;
        let allow_adv_walk = !enable_v5_macros
            || !is_ammo_ranged_or_caster
            || min_ed > (pri.max_r.max(5) as i32);
        let adv_stop_d = if enable_v5_macros && is_ammo_ranged_or_caster {
            pri.max_r.max(4) as i32
        } else {
            1
        };
        if allow_adv_walk {
            let mut adv_tgt_tile = nearest_foe_tile;
            if has_hostile_spw && (b.actors[nearest_foe].effects & EFF_SPEARWALL) != 0 {
                let mut best_non_spw_d = min_ed + 4;
                for &fi in &foes[..nf] {
                    if (b.actors[fi].effects & EFF_SPEARWALL) == 0 {
                        let d_ns = b.map.tile_dist(a.tile, b.actors[fi].tile);
                        if d_ns < best_non_spw_d {
                            best_non_spw_d = d_ns;
                            adv_tgt_tile = b.actors[fi].tile;
                        }
                    }
                }
            }
            let mut cur = a.tile;
            let mut prev_t = -1i16;
            let mut ap_used = 0i16;
            let mut fat_used = 0i16;
            let mut cur_d = b.map.tile_dist(cur, adv_tgt_tile);
            for _ in 0..max_walk_steps {
                if cur_d <= adv_stop_d { break; }
                if zoc_count_at(b, cur, side) > 0 && cur != a.tile { break; }
                let mut nxt = -1i16;
                let mut nxt_ap = 0i16;
                let mut nxt_fat = 0i16;
                let mut nxt_sc = -1e9f32;
                let mut nxt_d = cur_d;
                for dir in 0..6 {
                    let nb = b.map.neighbors[cur as usize][dir];
                    if nb == a.tile || nb == prev_t || !can_step(cur, nb) { continue; }
                    let (sa, sf) = step_ap_fat_of(cur, nb);
                    if ap_used + sa > a.ap || (a.uses_fatigue() && a.fat + fat_used + sf > a.fat_max) { continue; }
                    let d = b.map.tile_dist(nb, adv_tgt_tile);
                    if d >= cur_d && !has_hostile_spw { continue; }
                    if d > cur_d { continue; }
                    let adv_spw_pen = if has_hostile_spw {
                        (crate::policy::adj_hostile_spearwall_count(b, nb, side) as f32) * 52.0
                    } else {
                        0.0
                    };
                    if has_hostile_spw && d == cur_d && adv_spw_pen > 0.0 { continue; }
                    let sc = (cur_d - d) as f32 * 14.0 + (b.map.levels[nb as usize] as f32) * 4.0 - adv_spw_pen - (sa as f32) * 1.5;
                    if sc > nxt_sc {
                        nxt_sc = sc;
                        nxt = nb;
                        nxt_ap = sa;
                        nxt_fat = sf;
                        nxt_d = d;
                    }
                }
                if nxt < 0 { break; }
                prev_t = cur;
                cur = nxt;
                ap_used += nxt_ap;
                fat_used += nxt_fat;
                cur_d = nxt_d;
            }
            if cur != a.tile {
                best_adv_t = cur;
                best_adv_ap = ap_used;
                best_adv_fat = fat_used;
            }
        }

        // 6c. Full-AP Retreat / Caster-Ranged-Fleeing Safe Escape (`up to max_walk_steps`)
        let has_melee_allies = (0..b.n_actors).any(|j| {
            j != uid && b.actors[j].alive() && !b.actors[j].non_combatant()
                && b.actors[j].side == side && !b.actors[j].is_ranged()
                && (b.actors[j].flags & FL_HVT_CASTER) == 0 && (b.actors[j].flags2 & FL2_IS_ENEMY_GHOST) == 0
        });
        let allow_kite = a.hp_pct() < 0.55 || a.morale <= MORALE_BREAKING
            || ((a.is_ranged() || is_caster_or_ghost) && (has_melee_allies || b.round <= 18));
        if allow_kite {
            let mut cur = a.tile;
            let mut prev_r = -1i16;
            let mut ap_used = 0i16;
            let mut fat_used = 0i16;
            let mut cur_d = min_ed;
            let want_band = (is_caster_or_ghost || a.is_ranged()) && a.morale > MORALE_BREAKING;
            let target_band_lo = if (a.flags2 & FL2_IS_ENEMY_GHOST) != 0 { 3 } else { 4 };
            let target_band_hi = if (a.flags2 & FL2_IS_ENEMY_GHOST) != 0 { 4 } else { 6 };
            let ret_steps = if a.morale <= MORALE_BREAKING { max_walk_steps } else { max_walk_steps.min(4) };
            for _ in 0..ret_steps {
                let mut nxt = -1i16;
                let mut nxt_ap = 0i16;
                let mut nxt_fat = 0i16;
                let mut nxt_sc = -1e9f32;
                let mut nxt_d = cur_d;
                for dir in 0..6 {
                    let nb = b.map.neighbors[cur as usize][dir];
                    if nb == a.tile || nb == prev_r || !can_step(cur, nb) { continue; }
                    let (sa, sf) = step_ap_fat_of(cur, nb);
                    if ap_used + sa > a.ap || (a.uses_fatigue() && a.fat + fat_used + sf > a.fat_max) { continue; }
                    if cur_d <= 3 && zoc_count_at(b, nb, side) > 0 { continue; }
                    let d = if nf <= 4 {
                        let mut dm = 99i32;
                        for &fi in &foes[..nf] { dm = dm.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                        dm
                    } else {
                        b.map.tile_dist(nb, nearest_foe_tile)
                    };
                    let sc = if want_band {
                        let dist_pen = if d < target_band_lo {
                            (target_band_lo - d) as f32 * 14.0
                        } else if d > target_band_hi {
                            (d - target_band_hi) as f32 * 7.0
                        } else {
                            0.0
                        };
                        let cur_pen = if cur_d < target_band_lo {
                            (target_band_lo - cur_d) as f32 * 14.0
                        } else if cur_d > target_band_hi {
                            (cur_d - target_band_hi) as f32 * 7.0
                        } else {
                            0.0
                        };
                        if dist_pen > cur_pen && d <= cur_d { continue; }
                        (cur_pen - dist_pen) + (b.map.levels[nb as usize] as f32) * 4.0
                    } else {
                        if d <= cur_d { continue; }
                        (d - cur_d) as f32 * 10.0 + (b.map.levels[nb as usize] as f32) * 4.0
                    };
                    if sc > nxt_sc {
                        nxt_sc = sc;
                        nxt = nb;
                        nxt_ap = sa;
                        nxt_fat = sf;
                        nxt_d = d;
                    }
                }
                if nxt < 0 { break; }
                prev_r = cur;
                cur = nxt;
                ap_used += nxt_ap;
                fat_used += nxt_fat;
                cur_d = nxt_d;
            }
            if cur != a.tile {
                best_ret_t = cur;
                best_ret_ap = ap_used;
                best_ret_fat = fat_used;
            }
        }

        if best_sa_t >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_STEP_AND_ATTACK, sub_op: ESUB_NONE, dest_tile: best_sa_t, target_uid: best_sa_tgt,
                ap_cost: best_sa_ap, fat_cost: best_sa_fat, aux_tile: -1,
            });
        }
        if best_srel_t >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_HANDGONNE_MORTAR, sub_op: ESUB_STEP_AND_RELOAD, dest_tile: best_srel_t, target_uid: -1,
                ap_cost: best_srel_ap, fat_cost: best_srel_fat, aux_tile: -1,
            });
        }
        if best_ssw_t >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_STEP_AND_SHIELDWALL, sub_op: ESUB_NONE, dest_tile: best_ssw_t, target_uid: -1,
                ap_cost: best_ssw_ap, fat_cost: best_ssw_fat, aux_tile: -1,
            });
        }
        let mut skel_emitted_as_ssw = false;
        if skel_form_t >= 0
            && a.has_shield()
            && can_sw
            && skel_form_ap + sw_ap <= a.ap
            && (!a.uses_fatigue() || a.fat + skel_form_fat + sw_fat <= a.fat_max)
        {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_STEP_AND_SHIELDWALL, sub_op: ESUB_NONE, dest_tile: skel_form_t, target_uid: -1,
                ap_cost: (skel_form_ap + sw_ap).min(120) as i8, fat_cost: (skel_form_fat + sw_fat).min(120) as i8, aux_tile: -1,
            });
            skel_emitted_as_ssw = true;
        }
        // Lean pure movement: 1 Advance (pushed first) + <=1 distinct Flank + <=1 Retreat
        if best_adv_t >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_MOVE_ADVANCE, sub_op: ESUB_NONE, dest_tile: best_adv_t, target_uid: nearest_foe as i16,
                ap_cost: best_adv_ap.min(120) as i8, fat_cost: best_adv_fat.min(120) as i8, aux_tile: -1,
            });
        }
        let (flank_t, flank_ap, flank_fat) = if enable_v5_macros {
            if skel_form_t >= 0 && !skel_emitted_as_ssw && skel_form_t != best_adv_t {
                (skel_form_t, skel_form_ap, skel_form_fat)
            } else if a.is_ranged()
                && best_flank_t >= 0
                && best_flank_t != best_adv_t
                && best_flank_t != best_ret_t
            {
                (best_flank_t, best_flank_ap, best_flank_fat)
            } else if (a.flags & FL_BEAST) != 0
                && wide_flank_t >= 0
                && wide_flank_t != best_adv_t
            {
                (wide_flank_t, wide_flank_ap, wide_flank_fat)
            } else {
                (-1i16, 0i16, 0i16)
            }
        } else if skel_form_t >= 0 && !skel_emitted_as_ssw && skel_form_t != best_adv_t {
            (skel_form_t, skel_form_ap, skel_form_fat)
        } else if best_flank_t >= 0 && best_flank_t != best_adv_t {
            (best_flank_t, best_flank_ap, best_flank_fat)
        } else {
            (-1i16, 0i16, 0i16)
        };
        if flank_t >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_MOVE_FLANK, sub_op: ESUB_NONE, dest_tile: flank_t, target_uid: nearest_foe as i16,
                ap_cost: flank_ap.min(120) as i8, fat_cost: flank_fat.min(120) as i8, aux_tile: -1,
            });
        }
        if best_ret_t >= 0 {
            push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
                act_type: EACT_MOVE_RETREAT, sub_op: ESUB_NONE, dest_tile: best_ret_t, target_uid: -1,
                ap_cost: best_ret_ap.min(120) as i8, fat_cost: best_ret_fat.min(120) as i8, aux_tile: -1,
            });
        }
    }

    // 7. Recover if legal and fatigued
    if can_use_recover(&a) && a.fat * 2 >= a.fat_max {
        push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
            act_type: EACT_RECOVER_OR_BREAK, sub_op: ESUB_RECOVER, dest_tile: a.tile, target_uid: -1,
            ap_cost: a.ap as i8, fat_cost: 0, aux_tile: -1,
        });
    }

    // 8. Wait / End Turn always available as fallback
    push_ebc_dedup(&mut out, &mut n, EnemyBcCand {
        act_type: EACT_WAIT_OR_PASS,
        sub_op: if a.wait_spent == 0 { ESUB_WAIT } else { ESUB_NONE },
        dest_tile: a.tile,
        target_uid: -1,
        ap_cost: 0,
        fat_cost: 0,
        aux_tile: -1,
    });

    (out, n)
}

/// Stack-allocated per-turn context hoisted ONCE across all `K_e <= 24` candidates (zero heap!).
pub struct EbcTurnCtx {
    pub fam: usize,
    pub min_cur: i32,
    pub my_zoc: i32,
    pub my_allies: i32,
    pub my_sh_allies: i32,
    pub my_sh_in_front: bool,
    pub n_foe_ranged: i32,
    pub has_near_necro: bool,
    pub foe_tiles: [i16; MAX_ACTORS],
    /// Bit 0 = fragile foe (ranged/chief/low-armor); Bit 1 = melee shield foe.
    pub foe_meta: [u8; MAX_ACTORS],
    pub n_foes: usize,
    pub n_fragile: usize,
    pub min_fragile_cur: i32,
    pub base_f: [f32; 21],
    /// Gen 90 EBC5 turn-context base features (`14..21` repurposed with ranged superiority & tactical context).
    pub base_f_v5: [f32; 21],
}

impl EbcTurnCtx {
    #[inline]
    pub fn build(b: &FlatBattleState, uid: usize, fam_override: Option<usize>) -> Self {
        let mut ctx = Self {
            fam: 0,
            min_cur: 99,
            my_zoc: 0,
            my_allies: 0,
            my_sh_allies: 0,
            my_sh_in_front: false,
            n_foe_ranged: 0,
            has_near_necro: false,
            foe_tiles: [-1; MAX_ACTORS],
            foe_meta: [0; MAX_ACTORS],
            n_foes: 0,
            n_fragile: 0,
            min_fragile_cur: 99,
            base_f: [0.0; 21],
            base_f_v5: [0.0; 21],
        };
        if uid >= b.n_actors {
            return ctx;
        }
        let a = &b.actors[uid];
        let side = a.side;
        ctx.fam = fam_override.unwrap_or_else(|| infer_battle_enemy_family(b, uid));
        let mut nearest_ft = -1i16;
        let mut foe_ranged_power = 0.0f32;
        let mut ally_ranged_power = 0.0f32;
        let mut n_allies_alive = 0i32;
        let mut n_foes_unacted = 0i32;
        let mut n_foes_near_unacted = 0i32;
        let mut n_allies_unacted = 0i32;
        for i in 0..b.n_actors {
            let o = &b.actors[i];
            if !o.alive() || o.non_combatant() || o.tile < 0 {
                continue;
            }
            if o.side != side {
                let fi = ctx.n_foes;
                ctx.foe_tiles[fi] = o.tile;
                let mut meta = 0u8;
                let d = b.map.tile_dist(a.tile, o.tile);
                if d < ctx.min_cur {
                    ctx.min_cur = d;
                    nearest_ft = o.tile;
                }
                if o.is_turn_done == 0 {
                    n_foes_unacted += 1;
                    if d <= 4 {
                        n_foes_near_unacted += 1;
                    }
                }
                if o.is_ranged() || (o.flags2 & FL2_HAS_FIREARM) != 0 {
                    ctx.n_foe_ranged += 1;
                    if o.ammo > 0 || (o.flags & FL_IS_LOADED) != 0 {
                        foe_ranged_power += (o.rsk as f32 / 85.0).clamp(0.4, 1.25);
                    }
                }
                if o.is_ranged() || o.is_chief() || (o.body_arm + o.head_arm) <= 180 {
                    meta |= 1;
                    ctx.n_fragile += 1;
                    if d < ctx.min_fragile_cur {
                        ctx.min_fragile_cur = d;
                    }
                }
                if o.has_shield() && !o.is_ranged() {
                    meta |= 2;
                }
                ctx.foe_meta[fi] = meta;
                ctx.n_foes = fi + 1;
            } else {
                n_allies_alive += 1;
                if i != uid && o.is_turn_done == 0 {
                    n_allies_unacted += 1;
                }
                if (o.is_ranged() || (o.flags2 & FL2_HAS_FIREARM) != 0) && (o.ammo > 0 || (o.flags & FL_IS_LOADED) != 0) {
                    ally_ranged_power += (o.rsk as f32 / 85.0).clamp(0.4, 1.25);
                }
                if i != uid
                    && ((o.skills & (SK_RAISE_UNDEAD | SK_POSSESS)) != 0)
                    && b.map.tile_dist(a.tile, o.tile) <= 9
                {
                    ctx.has_near_necro = true;
                }
            }
        }
        ctx.my_zoc = zoc_count_at(b, a.tile, side);
        if a.tile >= 0 {
            for dir in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if ou != uid && b.actors[ou].alive() && b.actors[ou].side == side {
                        ctx.my_allies += 1;
                        if b.actors[ou].has_shield() {
                            ctx.my_sh_allies += 1;
                            if nearest_ft >= 0 && b.map.tile_dist(b.actors[ou].tile, nearest_ft) < ctx.min_cur {
                                ctx.my_sh_in_front = true;
                            }
                        }
                    }
                }
            }
        }
        let arm_cur = (a.body_arm + a.head_arm) as f32;
        let arm_max = (a.body_arm_max + a.head_arm_max).max(1) as f32;
        // 0..14: Rich actor self features (incl. `is_loaded/ammo` & `wait_spent`!)
        ctx.base_f[0] = a.hp_pct().clamp(0.0, 1.0);
        ctx.base_f[1] = (arm_cur / arm_max).clamp(0.0, 1.0);
        ctx.base_f[2] = if a.fat_max > 0 { (a.fat as f32 / a.fat_max as f32).clamp(0.0, 1.0) } else { 0.0 };
        ctx.base_f[3] = (a.ap as f32 / 9.0).clamp(0.0, 1.5);
        ctx.base_f[4] = (a.morale as f32 / 5.0).clamp(0.0, 1.0);
        ctx.base_f[5] = if a.is_ranged() { 1.0 } else { 0.0 };
        ctx.base_f[6] = if a.is_2h() { 1.0 } else { 0.0 };
        ctx.base_f[7] = if a.has_shield() { 1.0 } else { 0.0 };
        ctx.base_f[8] = if (a.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 { 1.0 } else { 0.0 };
        ctx.base_f[9] = if has_usable_ammo(a) && (a.is_ranged() || (a.flags2 & FL2_HAS_FIREARM) != 0) { 1.0 } else { 0.0 };
        ctx.base_f[10] = if a.wait_spent != 0 { 1.0 } else { 0.0 };
        ctx.base_f[11] = (ctx.my_zoc as f32 / 4.0).clamp(0.0, 1.0);
        ctx.base_f[12] = (ctx.min_cur.min(12) as f32) / 12.0;
        ctx.base_f[13] = (b.round.min(20) as f32) / 20.0;
        let cf = ebc_coarse_fam(ctx.fam);
        if cf < EBC_NUM_FAMILIES_V12 {
            ctx.base_f[14 + cf] = 1.0;
        }
        // Gen 90 EBC5: `base_f_v5[0..14]` identical; `14..21` = 7 high-signal turn-context features (ranged superiority + turn-order + threat/MDef!)
        ctx.base_f_v5[..14].copy_from_slice(&ctx.base_f[..14]);
        ctx.base_f_v5[14] = ((ally_ranged_power - foe_ranged_power) * 0.75).clamp(-1.0, 1.0);
        ctx.base_f_v5[15] = (foe_ranged_power / 4.0).clamp(0.0, 1.25);
        ctx.base_f_v5[16] = ((n_allies_alive - ctx.n_foes as i32) as f32 / 10.0).clamp(-1.0, 1.0);
        ctx.base_f_v5[17] = (n_foes_unacted as f32) / (ctx.n_foes.max(1) as f32);
        ctx.base_f_v5[18] = ((n_foes_near_unacted.min(4) as f32) / 4.0) - (a.mdef.clamp(-10, 60) as f32 / 120.0);
        let cur_elev = if a.tile >= 0 { b.map.levels[a.tile as usize] as f32 } else { 0.0 };
        let local_eng = if ctx.my_zoc > 0 { 0.5 } else if ctx.min_cur <= 2 { 0.25 } else { 0.0 };
        ctx.base_f_v5[19] = (cur_elev / 3.0).clamp(0.0, 1.0) - local_eng;
        let need_reload = ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0)
            && (a.flags & FL_IS_LOADED) == 0
            && a.ammo > 0;
        ctx.base_f_v5[20] = if a.used_skill != 0 || a.tiles_moved > 0 {
            -1.0
        } else if need_reload || (a.is_ranged() && ctx.min_cur <= 3) {
            1.0
        } else {
            ((n_allies_unacted as f32) / (n_allies_alive.max(1) as f32)) * 0.5
        };
        ctx
    }
}

/// Extract the exact 27 candidate-specific tail features (`feat[37..64]`, padded to 28 floats with `t[27]=0.0`)
/// in a single fused foe-distance pass (zero Train-Serve skew with `extract_ebc_features_ctx`!).
#[inline]
pub fn extract_ebc_tail_ctx(
    b: &FlatBattleState,
    uid: usize,
    ctx: &EbcTurnCtx,
    cand: &EnemyBcCand,
) -> [f32; 28] {
    const OFF: usize = 37;
    let mut t = [0.0f32; 28];
    if uid >= b.n_actors {
        return t;
    }
    let a = &b.actors[uid];
    let side = a.side;

    // 37..48: Candidate tactical context (11) + 48..56: Gen 87 EBC2 8 directed public features
    let dst = if cand.dest_tile >= 0 && (cand.dest_tile as usize) < b.map.n_tiles { cand.dest_tile } else { a.tile };
    let moved = dst != a.tile;
    let (d_moved, elev_diff, dst_zoc, dst_allies, dst_sh_allies, dst_sh_in_front, min_dst, min_fd, adj_fsh) = if !moved {
        (
            0i32,
            if a.tile >= 0 { b.map.levels[a.tile as usize] as f32 * 0.5 } else { 0.0 },
            ctx.my_zoc,
            ctx.my_allies,
            ctx.my_sh_allies,
            ctx.my_sh_in_front,
            ctx.min_cur,
            99i32,
            false,
        )
    } else {
        let dm = b.map.tile_dist(a.tile, dst);
        let ed = if a.tile >= 0 { (b.map.levels[dst as usize] - b.map.levels[a.tile as usize]) as f32 } else { 0.0 };
        let dz = zoc_count_at(b, dst, side);
        let mut md = 99i32;
        let mut near_ft = -1i16;
        let mut mfd = 99i32;
        let mut afsh = false;
        for fi in 0..ctx.n_foes {
            let ft_i = ctx.foe_tiles[fi];
            let d = b.map.tile_dist(dst, ft_i);
            if d < md {
                md = d;
                near_ft = ft_i;
            }
            let meta = ctx.foe_meta[fi];
            if (meta & 1) != 0 && d < mfd {
                mfd = d;
            }
            if (meta & 2) != 0 && d <= 1 {
                afsh = true;
            }
        }
        let mut da = 0i32;
        let mut dsh = 0i32;
        let mut sh_front = false;
        for dir in 0..6 {
            let nb = b.map.neighbors[dst as usize][dir];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let ou = b.occ_actor[nb as usize] as usize;
                if ou != uid && b.actors[ou].alive() && b.actors[ou].side == side {
                    da += 1;
                    if b.actors[ou].has_shield() {
                        dsh += 1;
                        if near_ft >= 0 && b.map.tile_dist(b.actors[ou].tile, near_ft) < md {
                            sh_front = true;
                        }
                    }
                }
            }
        }
        (dm, ed, dz, da, dsh, sh_front, md, mfd, afsh)
    };
    t[37 - OFF] = (d_moved as f32 / 4.0).clamp(0.0, 1.5);
    t[38 - OFF] = (elev_diff / 2.0).clamp(-1.0, 1.0);
    t[39 - OFF] = (dst_zoc as f32 / 4.0).clamp(0.0, 1.0);
    t[40 - OFF] = (dst_allies as f32 / 4.0).clamp(0.0, 1.0);
    t[41 - OFF] = (min_dst.min(12) as f32) / 12.0;
    t[42 - OFF] = if moved {
        ((ctx.min_cur - min_dst) as f32 / 4.0).clamp(-1.0, 1.0)
    } else {
        // Disambiguate critical sub-ops cleanly on in-place actions (`Wait vs Pass`, `Aimed vs Quick`, `Fire vs Reload`!)
        match cand.sub_op {
            ESUB_WAIT => 0.85,
            ESUB_AIMED_SHOT => 0.70,
            ESUB_FIRE_HANDGONNE | ESUB_FIRE_MORTAR => 0.90,
            ESUB_RELOAD | ESUB_LOAD_MORTAR => -0.80,
            ESUB_RAISE_UNDEAD => 0.75,
            ESUB_POSSESS => -0.65,
            ESUB_HORROR | ESUB_HORRIFIC_SCREAM => 0.80,
            ESUB_MIASMA => -0.60,
            ESUB_CHARGE => 0.75,
            ESUB_LINE_BREAKER => -0.75,
            ESUB_RECOVER => 0.65,
            ESUB_BREAK_FREE => -0.70,
            ESUB_THROW_NET => 0.55,
            ESUB_INSECTS => 0.45,
            ESUB_WEB => -0.45,
            ESUB_STUN => -0.55,
            ESUB_AOE_SWEEP => 0.60,
            ESUB_FLING_BACK => -0.50,
            ESUB_SHAMAN_ROOT => 0.35,
            ESUB_THROW_DIRT => -0.35,
            ESUB_CRUS_SANCTIFY | ESUB_CRUS_HOLY_SMITE | ESUB_CRUS_MERCY => 0.85,
            ESUB_CRUS_INDICTMENT | ESUB_CRUS_CLEANSE | ESUB_CRUS_REDEMPTION => 0.50,
            ESUB_CRUS_BLESSING | ESUB_CRUS_INSPIRATION | ESUB_CRUS_FLAGELLATE | ESUB_CRUS_ANCESTRAL => -0.40,
            ESUB_RF_NET_PULL | ESUB_RF_BESTIAL_VIGOR => 0.90,
            ESUB_RF_BEARDED_BLADE | ESUB_RF_FOLLOW_UP | ESUB_RIPOSTE => 0.40,
            ESUB_TAIL_SLAM_STD | ESUB_TAIL_SLAM_BIG | ESUB_TAIL_SLAM_SPLIT => 0.80,
            ESUB_RF_SANGUINE_CURSE | ESUB_RF_WAIL | ESUB_SCHRAT_SMALL_ROOT => 0.70,
            ESUB_BOMB_FIRE | ESUB_BOMB_DAZE | ESUB_BOMB_ACID | ESUB_BOMB_HOLY | ESUB_BOMB_GRAVE_CHILL => 0.85,
            ESUB_VAMPIRE_BITE | ESUB_ZOMBIE_ORC_BITE | ESUB_HEAVY_CLEAVE | ESUB_GREAT_CLEAVE => 0.75,
            ESUB_TAUNT | ESUB_HOOK_SHIELD | ESUB_SPLIT_SHIELD => 0.55,
            ESUB_MON_HEX | ESUB_MON_CHARM | ESUB_MON_SERPENT_HOOK | ESUB_MON_GROW_SHIELD | ESUB_MON_FEAST | ESUB_MON_SWALLOW | ESUB_GOBLIN_WHIP => 0.65,
            ESUB_RELOAD_AND_SHOOT | ESUB_ATK_AND_RETREAT | ESUB_LUNGE => 0.92,
            ESUB_STEP_AND_RELOAD | ESUB_FOOTWORK | ESUB_ROTATION | ESUB_DARKFLIGHT => -0.72,
            ESUB_SWAP_THROW | ESUB_SWAP_NET | ESUB_SWAP_BOMB | ESUB_SWAP_WHIP_DISARM => 0.78,
            ESUB_PUNCTURE | ESUB_DECAPITATE | ESUB_DISARM | ESUB_KNOCK_BACK | ESUB_HOOK | ESUB_REPEL => 0.62,
            ESUB_SPEARWALL | ESUB_INDOMITABLE | ESUB_ADRENALINE | ESUB_OFFICER_CMD | ESUB_SCHRAT_UPROOT => 0.72,
            _ => 0.0,
        }
    };

    if cand.target_uid >= 0 && (cand.target_uid as usize) < b.n_actors {
        let tgt = &b.actors[cand.target_uid as usize];
        let t_arm = (tgt.body_arm + tgt.head_arm) as f32;
        let t_amax = (tgt.body_arm_max + tgt.head_arm_max).max(1) as f32;
        t[43 - OFF] = tgt.hp_pct().clamp(0.0, 1.0);
        t[44 - OFF] = (t_arm / t_amax).clamp(0.0, 1.0);
        let eff_def = (if a.is_ranged() { tgt.rdef } else { tgt.mdef }) as f32
            + if (tgt.effects & EFF_SHIELDWALL) != 0 { 15.0 } else { 0.0 };
        t[45 - OFF] = ((if tgt.is_ranged() || tgt.is_chief() || (tgt.flags2 & FL2_HAS_BANNER) != 0 { 0.5 } else { 0.0 })
            + (1.0 - (eff_def / 55.0).clamp(0.0, 1.0)) * 0.5).clamp(0.0, 1.0);
        let avg_dmg = 0.5 * (a.dmg_min + a.dmg_max) as f32 * (1.0 - (eff_def / 110.0).clamp(0.0, 0.7));
        t[46 - OFF] = (avg_dmg / tgt.hp.max(1) as f32).clamp(0.0, 2.0) * 0.5;
    } else {
        t[43 - OFF] = if (a.effects & EFF_SHIELDWALL) != 0 { 1.0 } else { 0.0 };
        t[44 - OFF] = (cand.fat_cost as f32 / 30.0).clamp(0.0, 1.5);
        t[45 - OFF] = (cand.ap_cost as f32 / 9.0).clamp(0.0, 1.0);
        t[46 - OFF] = if cand.act_type == EACT_SHIELDWALL || cand.act_type == EACT_STEP_AND_SHIELDWALL {
            if (a.effects & EFF_SHIELDWALL) == 0 {
                let mut adj_sw = 0i32;
                if dst >= 0 {
                    for dir in 0..6 {
                        let nb = b.map.neighbors[dst as usize][dir];
                        if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                            let ou = b.occ_actor[nb as usize] as usize;
                            if ou != uid && b.actors[ou].alive() && b.actors[ou].side == side && (b.actors[ou].effects & EFF_SHIELDWALL) != 0 {
                                adj_sw += 1;
                            }
                        }
                    }
                }
                let prox = if min_dst <= 2 { 0.40 } else if min_dst <= 4 { 0.25 } else { 0.05 };
                (0.25 + prox + (adj_sw.min(2) as f32) * 0.175).clamp(0.0, 1.0)
            } else {
                0.0
            }
        } else {
            0.0
        };
    }
    t[47 - OFF] = ((a.ap as i32 - cand.ap_cost as i32).max(0) as f32 / 9.0).clamp(0.0, 1.0);

    // 48..56: Gen 87 EBC2 8 directed public features
    t[48 - OFF] = (dst_sh_allies as f32 / 3.0).clamp(0.0, 1.0);
    t[49 - OFF] = if dst_sh_in_front { 1.0 } else { 0.0 };
    let is_sec_45 = (a.used_skill != 0 || a.tiles_moved > 0) && (4..=5).contains(&a.ap);
    t[50 - OFF] = if is_sec_45 {
        if cand.act_type == EACT_SHIELDWALL {
            1.0
        } else if cand.act_type == EACT_WAIT_OR_PASS {
            -0.5
        } else {
            0.0
        }
    } else {
        0.0
    };
    t[51 - OFF] = if a.has_shield() {
        (a.sh_cond as f32 / 48.0).clamp(0.0, 1.0) * (ctx.n_foe_ranged as f32 / 4.0).clamp(0.0, 1.0)
    } else {
        0.0
    };
    if moved && dst_zoc == 0 && ctx.n_fragile > 0 && min_fd < ctx.min_fragile_cur {
        t[52 - OFF] = ((ctx.min_fragile_cur - min_fd) as f32 / 4.0).clamp(0.0, 1.0) * if adj_fsh { 0.4 } else { 1.0 };
    }
    t[53 - OFF] = if (a.effects & EFF_POSSESSED) != 0 || a.possessed_turns > 0 {
        1.0
    } else if ctx.has_near_necro {
        0.5
    } else {
        0.0
    };
    if cand.target_uid >= 0 && (cand.target_uid as usize) < b.n_actors {
        let tgt = &b.actors[cand.target_uid as usize];
        if (tgt.effects & (EFF_DAZED | EFF_STAGGERED | EFF_NET | EFF_WEB | EFF_ROOTED | EFF_STUNNED)) != 0
            || tgt.daze_turns > 0
            || tgt.stagger_turns > 0
            || tgt.morale <= MORALE_BREAKING
        {
            t[54 - OFF] = 1.0;
        }
    }
    if moved && a.uses_fatigue() {
        let rem_fat = (a.fat_max - a.fat).max(1) as f32;
        t[55 - OFF] = ((cand.fat_cost.max(0) as f32) / rem_fat).clamp(0.0, 1.5) * 0.5;
    }

    // 56..64: Gen 88 EBC3 8 tactical features
    t[56 - OFF] = match cand.sub_op {
        ESUB_TAUNT => 1.0,
        ESUB_RIPOSTE => if ctx.my_zoc >= 1 { 0.90 } else { 0.45 },
        ESUB_RF_BEARDED_BLADE => if ctx.my_zoc >= 1 { 0.85 } else { 0.40 },
        ESUB_RF_FOLLOW_UP => if ctx.my_zoc == 0 && ctx.min_cur <= 2 { 0.80 } else { 0.35 },
        _ => {
            if cand.target_uid >= 0 && (cand.target_uid as usize) < b.n_actors {
                let tgt = &b.actors[cand.target_uid as usize];
                let mut v = 0.0f32;
                if (tgt.effects & EFF_RIPOSTE) != 0
                    || ((tgt.perks2 & PERK2_EN_GARDE) != 0
                        && tgt.is_2h()
                        && (tgt.flags2 & FL2_HAS_SWORD_WEP) != 0
                        && tgt.is_turn_done != 0)
                {
                    v -= 0.85;
                }
                if (tgt.effects2 & EFF2_BEARDED_BLADE) != 0 {
                    v -= 0.35;
                }
                if (a.effects2 & EFF2_TAUNTED) != 0 {
                    v += if a.taunted_by_uid == cand.target_uid { 0.40 } else { -0.40 };
                }
                v.clamp(-1.0, 1.0)
            } else {
                0.0
            }
        }
    };
    if a.is_ranged() || (a.flags2 & FL2_HAS_FIREARM) != 0 {
        if cand.sub_op == ESUB_RELOAD {
            t[57 - OFF] = if (a.flags & FL_IS_LOADED) == 0 && a.ammo > 0 { 1.0 } else { 0.0 };
        } else if matches!(cand.act_type, EACT_ATTACK_RANGED | EACT_STEP_AND_ATTACK)
            && cand.target_uid >= 0
            && (cand.target_uid as usize) < b.n_actors
        {
            let tgt = &b.actors[cand.target_uid as usize];
            let mut v: f32 = if !tgt.has_shield() { 0.65 } else { 0.0 };
            if tgt.is_ranged() || tgt.is_chief() || (tgt.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 {
                v += 0.35;
            }
            if (tgt.effects & EFF_SHIELDWALL) != 0 {
                v -= 0.35;
            }
            t[57 - OFF] = v.clamp(-1.0, 1.0);
        } else if moved && (a.flags & FL_IS_XBOW) != 0 && (a.flags & FL_IS_LOADED) != 0 && (a.ap as i32 - cand.ap_cost as i32) < 7 {
            t[57 - OFF] = -0.50;
        }
    }
    t[58 - OFF] = match cand.sub_op {
        ESUB_AOE_SWEEP | ESUB_AOE_SPLIT => 0.85,
        ESUB_ZOMBIE_ORC_BITE | ESUB_HEAVY_CLEAVE | ESUB_GREAT_CLEAVE => {
            if cand.target_uid >= 0 && (cand.target_uid as usize) < b.n_actors {
                let tgt = &b.actors[cand.target_uid as usize];
                let bleed_b = if (tgt.flags & FL_IMM_BLEED) == 0 { 0.25 } else { 0.0 };
                (0.45 + 0.50 * (1.0 - tgt.hp_pct()) + bleed_b).clamp(0.0, 1.0)
            } else {
                0.60
            }
        }
        _ => 0.0,
    };
    t[59 - OFF] = match cand.sub_op {
        ESUB_HOOK_SHIELD | ESUB_SPLIT_SHIELD => {
            if cand.target_uid >= 0 && (cand.target_uid as usize) < b.n_actors {
                let tgt = &b.actors[cand.target_uid as usize];
                let sw_b: f32 = if (tgt.effects & EFF_SHIELDWALL) != 0 { 0.45 } else { 0.0 };
                let brk_b: f32 = if tgt.sh_cond <= 36 { 0.15 } else { 0.0 };
                (0.40f32 + sw_b + brk_b).clamp(0.0, 1.0)
            } else {
                0.40
            }
        }
        _ => {
            if cand.target_uid >= 0
                && (cand.target_uid as usize) < b.n_actors
                && (b.actors[cand.target_uid as usize].effects & EFF_HOOKED_SHIELD) != 0
            {
                0.50
            } else {
                0.0
            }
        }
    };
    t[60 - OFF] = if matches!(
        cand.sub_op,
        ESUB_BOMB_FIRE | ESUB_BOMB_DAZE | ESUB_BOMB_ACID | ESUB_BOMB_HOLY | ESUB_BOMB_GRAVE_CHILL
    ) && cand.aux_tile >= 0
    {
        let mut nf_b = 0i32;
        let mut na_b = 0i32;
        for fi in 0..ctx.n_foes {
            if b.map.tile_dist(cand.aux_tile, ctx.foe_tiles[fi]) <= 1 {
                nf_b += 1;
            }
        }
        for dir in 0..6 {
            let nb = b.map.neighbors[cand.aux_tile as usize][dir];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let ou = b.occ_actor[nb as usize] as usize;
                if b.actors[ou].alive() && b.actors[ou].side == side {
                    na_b += 1;
                }
            }
        }
        let extra = if cand.sub_op == ESUB_BOMB_GRAVE_CHILL { 0.25 } else { 0.0 };
        (((nf_b - na_b) as f32) / 3.0 + extra).clamp(-1.0, 1.0)
    } else if dst >= 0 && (dst as usize) < b.fire_tile_turns.len() && b.fire_tile_turns[dst as usize] > 0 && (a.effects2 & EFF2_IMM_FIRE) == 0 {
        -0.75
    } else {
        0.0
    };
    t[61 - OFF] = if cand.sub_op == ESUB_RF_NET_PULL {
        0.95
    } else if cand.sub_op == ESUB_GOBLIN_WHIP {
        0.75
    } else if (a.flags & FL_IS_GOBLIN) != 0 {
        if (a.perks2 & PERK2_GOBLIN_POISONER) != 0
            && cand.target_uid >= 0
            && (cand.target_uid as usize) < b.n_actors
            && !b.actors[cand.target_uid as usize].is_undead()
            && b.actors[cand.target_uid as usize].poison_turns == 0
        {
            0.70
        } else if (a.flags & (FL_IS_XBOW | FL_HVT_ELITE)) == (FL_IS_XBOW | FL_HVT_ELITE)
            && cand.act_type == EACT_ATTACK_RANGED
            && ctx.min_cur <= 4
        {
            0.80
        } else if (a.ap_max >= 12 || a.init >= 120) && matches!(cand.act_type, EACT_MOVE_FLANK | EACT_STEP_AND_ATTACK) {
            0.65
        } else {
            0.0
        }
    } else {
        0.0
    };
    t[62 - OFF] = match cand.sub_op {
        ESUB_MON_HEX | ESUB_MON_CHARM => 0.90,
        ESUB_RF_WAIL => (ctx.n_foes.min(5) as f32 / 5.0).clamp(0.35, 1.0),
        ESUB_SCHRAT_SMALL_ROOT => 0.85,
        ESUB_RF_SANGUINE_CURSE => 0.85,
        ESUB_VAMPIRE_BITE => 0.90,
        ESUB_TAIL_SLAM_STD | ESUB_TAIL_SLAM_BIG | ESUB_TAIL_SLAM_SPLIT => 0.90,
        ESUB_RF_BESTIAL_VIGOR => {
            let fat_r = if a.fat_max > 0 { a.fat as f32 / a.fat_max as f32 } else { 0.0 };
            (0.35 + 0.50 * fat_r + if a.ap <= 5 { 0.25 } else { 0.0 }).clamp(0.0, 1.0)
        }
        ESUB_MON_SERPENT_HOOK | ESUB_MON_GROW_SHIELD | ESUB_MON_FEAST | ESUB_MON_SWALLOW => 0.85,
        _ => 0.0,
    };
    t[63 - OFF] = match cand.sub_op {
        ESUB_CRUS_MERCY => 1.0,
        ESUB_CRUS_CLEANSE | ESUB_CRUS_SANCTIFY => 0.95,
        ESUB_CRUS_HOLY_SMITE | ESUB_CRUS_REDEMPTION => 0.90,
        ESUB_CRUS_INDICTMENT | ESUB_CRUS_ANCESTRAL => 0.85,
        ESUB_CRUS_BLESSING | ESUB_CRUS_INSPIRATION => 0.75,
        ESUB_CRUS_FLAGELLATE => 0.70,
        _ => {
            if cand.target_uid >= 0
                && (cand.target_uid as usize) < b.n_actors
                && (b.actors[cand.target_uid as usize].effects & EFF_CRUS_INDICTED) != 0
            {
                0.35
            } else {
                0.0
            }
        }
    };
    t
}

/// Extract the exact 64-dimensional tactical feature vector using hoisted `EbcTurnCtx` (O(1) for non-moving cands!).
#[inline]
pub fn extract_ebc_features_ctx(
    b: &FlatBattleState,
    uid: usize,
    ctx: &EbcTurnCtx,
    cand: &EnemyBcCand,
) -> [f32; EBC_FEAT_DIM] {
    let mut f = [0.0f32; EBC_FEAT_DIM];
    if uid >= b.n_actors {
        return f;
    }
    f[..21].copy_from_slice(&ctx.base_f);
    let at = cand.act_type as usize;
    if at < EBC_NUM_ACT_TYPES {
        f[21 + at] = 1.0;
    }
    let tail = extract_ebc_tail_ctx(b, uid, ctx, cand);
    f[37..64].copy_from_slice(&tail[..27]);
    f
}

/// Extract the exact 64-dimensional tactical feature vector for `(b, uid, cand)` (legacy `base_f`, stack-allocated, zero heap!).
pub fn extract_ebc_features(b: &FlatBattleState, uid: usize, cand: &EnemyBcCand) -> [f32; EBC_FEAT_DIM] {
    let ctx = EbcTurnCtx::build(b, uid, None);
    extract_ebc_features_ctx(b, uid, &ctx, cand)
}

/// Extract EBC5-enriched 27-dim tail features (exact target hitchance, 2-shot expected damage, target distance & lethal signal).
#[inline]
pub fn extract_ebc_tail_ctx_v5(
    b: &FlatBattleState,
    uid: usize,
    ctx: &EbcTurnCtx,
    cand: &EnemyBcCand,
) -> [f32; 28] {
    const OFF: usize = 37;
    let mut t = extract_ebc_tail_ctx(b, uid, ctx, cand);
    if uid >= b.n_actors {
        return t;
    }
    let a = &b.actors[uid];
    if cand.target_uid >= 0
        && (cand.target_uid as usize) < b.n_actors
        && matches!(
            cand.act_type,
            EACT_ATTACK_MELEE | EACT_ATTACK_RANGED | EACT_STEP_AND_ATTACK | EACT_AOE_OR_SPECIAL | EACT_CHARGE_OR_LB
        )
    {
        let tu = cand.target_uid as usize;
        let tgt = &b.actors[tu];
        let dst = if cand.dest_tile >= 0 && (cand.dest_tile as usize) < b.map.n_tiles {
            cand.dest_tile
        } else {
            a.tile
        };
        let d_tgt = if tgt.tile >= 0 && dst >= 0 {
            b.map.tile_dist(dst, tgt.tile)
        } else {
            ctx.min_cur
        };
        let mut prof = AttackProfile::primary_of(a);
        if cand.sub_op == ESUB_AIMED_SHOT {
            prof.ap_cost = cand.ap_cost.max(6) as i16;
            prof.hit_bonus += 10;
            prof.dmg_mult *= 1.10;
        }
        let (hc, ehp, earm) = if dst == a.tile {
            let hc_v = calc_hitchance(b, uid, tu, &prof) as f32;
            let (eh, ea) = expected_damage_against(b, uid, tu, &prof);
            (hc_v, eh, ea)
        } else {
            let def_t = if prof.is_ranged {
                tgt.rdef + (d_tgt as i16) * 4
            } else {
                tgt.mdef
            };
            let atk_s = if prof.is_ranged { a.rsk } else { a.msk };
            let hc_v = (atk_s - def_t + prof.hit_bonus as i16).clamp(5, 95) as f32;
            let base_d = 0.5 * (a.dmg_min + a.dmg_max) as f32 * prof.dmg_mult * (hc_v / 100.0);
            (hc_v, base_d * 0.65, base_d * prof.arm_mult * 0.70)
        };
        let two_shots = dst == a.tile && cand.ap_cost > 0 && a.ap >= (cand.ap_cost as i16) * 2;
        let shots_mult = if two_shots {
            if (a.perks2 & PERK2_GOBLIN_POISONER) != 0 {
                1.85
            } else {
                1.65
            }
        } else {
            1.0
        };
        t[43 - OFF] = (hc / 100.0).clamp(0.0, 1.0);
        t[44 - OFF] = ((ehp * shots_mult) / (tgt.hp.max(1) as f32)).clamp(0.0, 2.0) * 0.5;
        t[45 - OFF] = (d_tgt.min(10) as f32) / 10.0;
        t[46 - OFF] = ((earm * shots_mult) / 90.0).clamp(0.0, 1.2) * 0.5
            + if ehp * shots_mult >= tgt.hp as f32 { 0.5 } else { 0.0 };
    }
    t
}

/// Extract the exact 64-dimensional EBC5 tactical feature vector using `ctx.base_f_v5` and `extract_ebc_tail_ctx_v5`.
#[inline]
pub fn extract_ebc_features_ctx_v5(
    b: &FlatBattleState,
    uid: usize,
    ctx: &EbcTurnCtx,
    cand: &EnemyBcCand,
) -> [f32; EBC_FEAT_DIM] {
    let mut f = [0.0f32; EBC_FEAT_DIM];
    if uid >= b.n_actors {
        return f;
    }
    f[..21].copy_from_slice(&ctx.base_f_v5);
    let at = cand.act_type as usize;
    if at < EBC_NUM_ACT_TYPES {
        f[21 + at] = 1.0;
    }
    let tail = extract_ebc_tail_ctx_v5(b, uid, ctx, cand);
    f[37..64].copy_from_slice(&tail[..27]);
    f
}

/// Execute one chosen `EnemyBcCand` cleanly on `b` (`0=END`, `1=ACTED`, `2=WAIT`).
pub fn execute_enemy_bc_cand(b: &mut FlatBattleState, uid: usize, cand: &EnemyBcCand) -> u8 {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return 0;
    }
    let a = b.actors[uid];
    match cand.act_type {
        EACT_WAIT_OR_PASS => {
            if cand.sub_op == ESUB_WAIT && a.wait_spent == 0 { 2 } else { 0 }
        }
        EACT_RECOVER_OR_BREAK => {
            if cand.sub_op == ESUB_RECOVER {
                execute_recover(&mut b.actors[uid]);
                0
            } else if cand.sub_op == ESUB_ADRENALINE {
                let (ap_c, fat_c) = b.actors[uid].slot_ap_fat(SSID_ADRENALINE, 1, 20);
                if b.actors[uid].ap >= ap_c && b.actors[uid].can_afford_skill_fat(fat_c) {
                    b.actors[uid].ap -= ap_c;
                    b.actors[uid].spend_skill_fat(fat_c);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].effects |= EFF_ADRENALINE;
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_RF_BESTIAL_VIGOR {
                if execute_tactical_buff_targeted_rs(b, uid, BUFF_SUB_BESTIAL_VIGOR, -1) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_FLAGELLATE {
                if execute_crusader_skill_rs(b, uid, -1, CRUS_SUB_FLAGELLATE) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_MON_FEAST {
                if execute_mon_feast_rs(b, uid, cand.aux_tile) { 1 } else { 0 }
            } else {
                if execute_break_free_rs(b, uid) { 1 } else { 0 }
            }
        }
        EACT_ATTACK_MELEE | EACT_ATTACK_RANGED => {
            let ti = cand.target_uid as usize;
            if ti >= b.n_actors || !b.actors[ti].alive() { return 0; }
            if cand.sub_op == ESUB_VAMPIRE_BITE {
                return if execute_vampire_bite_rs(b, uid, ti) { 1 } else { 0 };
            }
            if cand.sub_op == ESUB_ZOMBIE_ORC_BITE {
                if let Some(idx) = b.actors[uid].find_skill_slot_idx(SSID_ZOMBIE_ORC_BITE) {
                    let p = AttackProfile::from_secondary_slot(&b.actors[uid], b.actors[uid].skill_slots[idx], b.actors[uid].slot_dmg_meta[idx], Some(idx));
                    return if execute_attack(b, uid, ti, &p) { 1 } else { 0 };
                }
                return 0;
            }
            if cand.sub_op == ESUB_HEAVY_CLEAVE || cand.sub_op == ESUB_GREAT_CLEAVE {
                let ssid_c = if cand.sub_op == ESUB_GREAT_CLEAVE { SSID_RF_GREAT_CLEAVE } else { SSID_RF_HEAVY_CLEAVE };
                if let Some(idx) = b.actors[uid].find_skill_slot_idx(ssid_c) {
                    let p = AttackProfile::from_secondary_slot(&b.actors[uid], b.actors[uid].skill_slots[idx], b.actors[uid].slot_dmg_meta[idx], Some(idx));
                    return if execute_attack(b, uid, ti, &p) { 1 } else { 0 };
                }
                return 0;
            }
            if cand.sub_op == ESUB_PUNCTURE {
                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                p.is_puncture = true;
                p.ap_cost = cand.ap_cost as i16;
                p.fat_cost = cand.fat_cost as i16;
                p.dir_mult = 1.0;
                p.arm_mult = 0.0;
                p.hit_bonus -= 15;
                return if execute_attack(b, uid, ti, &p) { 1 } else { 0 };
            }
            if cand.sub_op == ESUB_DECAPITATE {
                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                p.is_decap = true;
                p.ap_cost = cand.ap_cost as i16;
                p.fat_cost = cand.fat_cost as i16;
                return if execute_attack(b, uid, ti, &p) { 1 } else { 0 };
            }
            if cand.sub_op == ESUB_SWAP_THROW {
                if execute_qh_swap(b, uid, QH_SUB_BAG_THROW) {
                    if b.actors[uid].alive() && b.actors[ti].alive() {
                        let p = AttackProfile::primary_of(&b.actors[uid]);
                        execute_attack(b, uid, ti, &p);
                    }
                    return 1;
                }
                return 0;
            }
            if cand.sub_op == ESUB_RELOAD_AND_SHOOT {
                let rel_ap = 4i16;
                let rel_fat = 15i16;
                if b.actors[uid].ap >= rel_ap && b.actors[uid].can_afford_skill_fat(rel_fat) {
                    b.actors[uid].ap -= rel_ap;
                    b.actors[uid].spend_skill_fat(rel_fat);
                    b.actors[uid].flags |= FL_IS_LOADED;
                    b.actors[uid].used_skill = 1;
                    if b.actors[uid].alive() && b.actors[ti].alive() {
                        if (b.actors[uid].flags2 & FL2_HAS_FIREARM) != 0 {
                            let has_ta = (b.actors[uid].effects & EFF_TAKE_AIM) != 0;
                            let (cone, nc) = handgonne_cone_tiles(&b.map, b.actors[uid].tile, b.actors[ti].tile, has_ta);
                            let mut tgts = [0usize; 9];
                            let mut nt = 0usize;
                            for &ct in &cone[..nc] {
                                let occ = b.occ_actor[ct as usize];
                                if occ >= 0 && b.actors[occ as usize].alive() && b.actors[occ as usize].side != a.side {
                                    tgts[nt] = occ as usize;
                                    nt += 1;
                                }
                            }
                            if nt >= 1 && b.actors[uid].ap >= 3 {
                                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                                p.is_ranged = true; p.is_aoe = true; p.is_handgonne = true;
                                p.ap_cost = 3; p.fat_cost = 5; p.min_r = 1; p.max_r = 3;
                                p.hit_bonus += 10; p.dist_pen = -10;
                                execute_attack(b, uid, tgts[0], &p);
                                b.actors[uid].flags &= !FL_IS_LOADED;
                                for &ef in &tgts[1..nt] {
                                    if b.actors[uid].alive() && b.actors[ef].alive() {
                                        let mut pf = p; pf.ap_cost = 0; pf.fat_cost = 0;
                                        execute_attack(b, uid, ef, &pf);
                                    }
                                }
                            }
                        } else {
                            let p = AttackProfile::primary_of(&b.actors[uid]);
                            execute_attack(b, uid, ti, &p);
                        }
                    }
                    return 1;
                }
                return 0;
            }
            let mut prof = AttackProfile::primary_of(&b.actors[uid]);
            if cand.sub_op == ESUB_AIMED_SHOT {
                prof.is_aimed = true;
                prof.ap_cost = 7;
                prof.fat_cost = 14;
                prof.hit_bonus += 10;
                prof.dmg_mult *= 1.10;
            }
            if execute_attack(b, uid, ti, &prof) { 1 } else { 0 }
        }
        EACT_MOVE_ADVANCE | EACT_MOVE_FLANK | EACT_MOVE_RETREAT => {
            let dst = cand.dest_tile;
            if cand.sub_op == ESUB_FOOTWORK {
                if dst < 0 || dst == a.tile { return 0; }
                if move_actor_opts(b, uid, dst, (cand.ap_cost as i16).max(2), (cand.fat_cost as i16).max(10), 1, true) {
                    b.actors[uid].used_skill = 1;
                    return 1;
                }
                return 0;
            }
            if cand.sub_op == ESUB_ROTATION {
                let au = cand.target_uid as usize;
                let rot_ap = (cand.ap_cost as i16).max(2);
                let rot_fat = (cand.fat_cost as i16).max(10);
                if au < b.n_actors && b.actors[au].alive() && b.actors[au].side == a.side
                    && !b.actors[uid].is_rooted() && !b.actors[au].is_rooted()
                    && b.actors[uid].ap >= rot_ap && b.actors[uid].can_afford_skill_fat(rot_fat)
                {
                    let t_me = b.actors[uid].tile;
                    let t_al = b.actors[au].tile;
                    if b.map.tile_dist(t_me, t_al) == 1 {
                        b.actors[uid].ap -= rot_ap;
                        b.actors[uid].spend_skill_fat(rot_fat);
                        b.actors[uid].used_skill = 1;
                        b.actors[uid].tile = t_al;
                        b.actors[au].tile = t_me;
                        b.occ_actor[t_al as usize] = uid as i16;
                        b.occ_actor[t_me as usize] = au as i16;
                        b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                        b.actors[au].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                        return 1;
                    }
                }
                return 0;
            }
            if cand.sub_op == ESUB_DARKFLIGHT {
                return if dst >= 0 && execute_uc_blood_flight_rs(b, uid, dst, None) { 1 } else { 0 };
            }
            if dst < 0 || dst == a.tile { return 0; }
            let steps = b.map.tile_dist(a.tile, dst).clamp(1, 6) as i8;
            if move_actor(b, uid, dst, (cand.ap_cost as i16).max(2), (cand.fat_cost as i16).max(2), steps) { 1 } else { 0 }
        }
        EACT_SHIELDWALL => {
            if cand.sub_op == ESUB_SPEARWALL {
                let (ap_c, fat_c) = b.actors[uid].slot_ap_fat(SSID_SPEARWALL, 4, 25);
                if b.actors[uid].ap >= ap_c && b.actors[uid].can_afford_skill_fat(fat_c) {
                    b.actors[uid].ap -= ap_c;
                    b.actors[uid].spend_skill_fat(fat_c);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].effects |= EFF_SPEARWALL;
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_INDOMITABLE {
                let (ap_c, fat_c) = b.actors[uid].slot_ap_fat(SSID_INDOMITABLE, 5, 25);
                if b.actors[uid].ap >= ap_c && b.actors[uid].can_afford_skill_fat(fat_c) {
                    b.actors[uid].ap -= ap_c;
                    b.actors[uid].spend_skill_fat(fat_c);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].effects |= EFF_INDOMITABLE;
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_RIPOSTE {
                let (ap_c, fat_c) = b.actors[uid].slot_ap_fat(SSID_RIPOSTE, 4, 25);
                if b.actors[uid].ap >= ap_c && b.actors[uid].can_afford_skill_fat(fat_c) {
                    b.actors[uid].ap -= ap_c;
                    b.actors[uid].spend_skill_fat(fat_c);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].effects |= EFF_RIPOSTE;
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_MON_GROW_SHIELD {
                if execute_mon_grow_shield_rs(b, uid) { 1 } else { 0 }
            } else {
                let (sw_ap, sw_fat) = shieldwall_costs(b, uid);
                if b.actors[uid].ap >= sw_ap && b.actors[uid].can_afford_skill_fat(sw_fat) {
                    b.actors[uid].ap -= sw_ap;
                    b.actors[uid].spend_skill_fat(sw_fat);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].effects |= EFF_SHIELDWALL;
                    1
                } else {
                    0
                }
            }
        }
        EACT_STEP_AND_ATTACK => {
            let dst = cand.dest_tile;
            let ti = cand.target_uid as usize;
            if cand.sub_op == ESUB_ATK_AND_RETREAT {
                let prof = AttackProfile::primary_of(&b.actors[uid]);
                if ti < b.n_actors && b.actors[ti].alive() {
                    execute_attack(b, uid, ti, &prof);
                }
                if b.actors[uid].alive() && dst >= 0 && dst != b.actors[uid].tile {
                    let m_ap = ((cand.ap_cost as i16) - prof.ap_cost).max(2).min(b.actors[uid].ap);
                    let m_fat = ((cand.fat_cost as i16) - prof.fat_cost).max(2);
                    let steps = b.map.tile_dist(b.actors[uid].tile, dst).clamp(1, 3) as i8;
                    if m_ap >= 2 && b.actors[uid].can_afford_skill_fat(m_fat) {
                        move_actor(b, uid, dst, m_ap, m_fat, steps);
                    }
                }
                return 1;
            }
            if cand.sub_op == ESUB_LUNGE {
                if ti < b.n_actors && b.actors[ti].alive() {
                    if let Some(si) = b.actors[uid].find_skill_slot_idx(SSID_SECONDARY_ATTACK) {
                        let p = AttackProfile::from_secondary_slot(&b.actors[uid], b.actors[uid].skill_slots[si], b.actors[uid].slot_dmg_meta[si], Some(si));
                        if execute_attack(b, uid, ti, &p) {
                            return 1;
                        }
                    }
                    if dst >= 0 && dst != a.tile {
                        move_actor_opts(b, uid, dst, 0, 0, 1, true);
                    }
                    if b.actors[uid].alive() && b.actors[ti].alive() {
                        let mut p = AttackProfile::primary_of(&b.actors[uid]);
                        p.ap_cost = cand.ap_cost as i16;
                        p.fat_cost = cand.fat_cost as i16;
                        execute_attack(b, uid, ti, &p);
                    }
                    return 1;
                }
                return 0;
            }
            let prof = AttackProfile::primary_of(&b.actors[uid]);
            let m_ap = ((cand.ap_cost as i16) - prof.ap_cost).max(2);
            let m_fat = ((cand.fat_cost as i16) - prof.fat_cost).max(2);
            let steps = b.map.tile_dist(a.tile, dst).clamp(1, 5) as i8;
            if dst >= 0 && dst != a.tile {
                if !move_actor(b, uid, dst, m_ap, m_fat, steps) {
                    return if b.actors[uid].alive() { 1 } else { 0 };
                }
            }
            if b.actors[uid].alive() && ti < b.n_actors && b.actors[ti].alive() {
                let prof2 = AttackProfile::primary_of(&b.actors[uid]);
                execute_attack(b, uid, ti, &prof2);
            }
            1
        }
        EACT_STEP_AND_SHIELDWALL => {
            let dst = cand.dest_tile;
            let (sw_ap, sw_fat) = shieldwall_costs(b, uid);
            let m_ap = ((cand.ap_cost as i16) - sw_ap).max(2);
            let m_fat = ((cand.fat_cost as i16) - sw_fat).max(2);
            let steps = b.map.tile_dist(a.tile, dst).clamp(1, 5) as i8;
            if dst >= 0 && dst != a.tile {
                if !move_actor(b, uid, dst, m_ap, m_fat, steps) {
                    return if b.actors[uid].alive() { 1 } else { 0 };
                }
            }
            if b.actors[uid].alive() && b.actors[uid].ap >= sw_ap
                && b.actors[uid].can_afford_skill_fat(sw_fat)
            {
                b.actors[uid].ap -= sw_ap;
                b.actors[uid].spend_skill_fat(sw_fat);
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_SHIELDWALL;
            }
            1
        }
        EACT_CHARGE_OR_LB => {
            if cand.sub_op == ESUB_CHARGE {
                let d_nb = b.map.tile_dist(a.tile, cand.dest_tile).clamp(1, 3) as i8;
                b.actors[uid].used_skill = 1;
                if move_actor_opts(b, uid, cand.dest_tile, cand.ap_cost as i16, cand.fat_cost as i16, d_nb, true) {
                    let fi = cand.target_uid as usize;
                    if fi < b.n_actors && b.actors[uid].alive() && b.actors[fi].alive()
                        && (b.actors[fi].flags & FL_IMM_STUN) == 0
                        && (b.actors[fi].effects & EFF_INDOMITABLE) == 0
                        && b.rng.randint(1, 100) <= 65
                    {
                        b.actors[fi].stun_turns = b.actors[fi].stun_turns.max(1);
                        b.actors[fi].effects |= EFF_STUNNED;
                        b.actors[fi].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL);
                    }
                    1
                } else if b.actors[uid].alive() { 1 } else { 0 }
            } else {
                // Line Breaker
                let bu = cand.target_uid as usize;
                let vacated = cand.dest_tile;
                let push_t = cand.aux_tile;
                if bu < b.n_actors && push_t >= 0 && vacated >= 0 {
                    b.actors[uid].ap -= cand.ap_cost as i16;
                    b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                    b.actors[uid].used_skill = 1;
                    b.occ_actor[vacated as usize] = -1;
                    b.occ_actor[push_t as usize] = bu as i16;
                    b.actors[bu].tile = push_t;
                    b.actors[bu].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                    let old_t = b.actors[uid].tile;
                    b.occ_actor[old_t as usize] = -1;
                    b.occ_actor[vacated as usize] = uid as i16;
                    b.actors[uid].tile = vacated;
                    b.actors[uid].tiles_moved = b.actors[uid].tiles_moved.saturating_add(1);
                    1
                } else { 0 }
            }
        }
        EACT_HANDGONNE_MORTAR => {
            if cand.sub_op == ESUB_STEP_AND_RELOAD {
                let dst = cand.dest_tile;
                let m_ap = ((cand.ap_cost as i16) - 4).max(2);
                let m_fat = ((cand.fat_cost as i16) - 15).max(2);
                let steps = b.map.tile_dist(a.tile, dst).clamp(1, 3) as i8;
                if dst >= 0 && dst != a.tile {
                    if !move_actor(b, uid, dst, m_ap, m_fat, steps) {
                        return if b.actors[uid].alive() { 1 } else { 0 };
                    }
                }
                if b.actors[uid].alive() && b.actors[uid].ap >= 4 && b.actors[uid].can_afford_skill_fat(15) {
                    b.actors[uid].ap -= 4;
                    b.actors[uid].spend_skill_fat(15);
                    b.actors[uid].flags |= FL_IS_LOADED;
                    b.actors[uid].used_skill = 1;
                }
                1
            } else if cand.sub_op == ESUB_RELOAD {
                b.actors[uid].ap -= cand.ap_cost as i16;
                b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                b.actors[uid].flags |= FL_IS_LOADED;
                b.actors[uid].used_skill = 1;
                1
            } else if cand.sub_op == ESUB_LOAD_MORTAR && cand.target_uid >= 0 {
                let mu = cand.target_uid as usize;
                if mu < b.n_actors && b.actors[mu].alive() && b.actors[mu].side == a.side {
                    b.actors[uid].ap -= cand.ap_cost as i16;
                    b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                    b.actors[uid].used_skill = 1;
                    b.actors[mu].mortar_loaded = 1;
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_FIRE_MORTAR && cand.aux_tile >= 0 {
                b.actors[uid].ap -= cand.ap_cost as i16;
                b.actors[uid].used_skill = 1;
                b.actors[uid].mortar_loaded = 0;
                b.actors[uid].mortar_target_tile = cand.aux_tile;
                1
            } else if cand.sub_op == ESUB_FIRE_HANDGONNE && cand.aux_tile >= 0 {
                let has_ta = (b.actors[uid].effects & EFF_TAKE_AIM) != 0;
                let (cone, nc) = handgonne_cone_tiles(&b.map, b.actors[uid].tile, cand.aux_tile, has_ta);
                let mut tgts = [0usize; 9];
                let mut nt = 0usize;
                for &ct in &cone[..nc] {
                    let occ = b.occ_actor[ct as usize];
                    if occ >= 0 && b.actors[occ as usize].alive() && b.actors[occ as usize].side != a.side {
                        tgts[nt] = occ as usize;
                        nt += 1;
                    }
                }
                if nt >= 1 {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.is_ranged = true; p.is_aoe = true; p.is_handgonne = true;
                    p.ap_cost = cand.ap_cost as i16; p.fat_cost = cand.fat_cost as i16;
                    p.min_r = 2; p.max_r = 3; p.hit_bonus += 10; p.dist_pen = -10;
                    execute_attack(b, uid, tgts[0], &p);
                    b.actors[uid].flags &= !FL_IS_LOADED;
                    for &ef in &tgts[1..nt] {
                        if b.actors[uid].alive() && b.actors[ef].alive() {
                            let mut pf = p; pf.ap_cost = 0; pf.fat_cost = 0;
                            execute_attack(b, uid, ef, &pf);
                        }
                    }
                    1
                } else { 0 }
            } else {
                step_actor_regime(b, uid, REGIME_ENEMY_AGGRO)
            }
        }
        EACT_NECRO_SUMMON => {
            if cand.sub_op == ESUB_RAISE_UNDEAD && cand.aux_tile >= 0 {
                if execute_raise_undead_skill(b, uid, cand.aux_tile, false) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_POSSESS && cand.target_uid >= 0 {
                if execute_possess_skill(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_MIASMA && cand.aux_tile >= 0 {
                b.actors[uid].ap -= 6;
                b.actors[uid].used_skill = 1;
                for i in 0..b.n_actors {
                    if b.actors[i].alive() && b.actors[i].side != a.side && !b.actors[i].is_undead()
                        && b.map.tile_dist(cand.aux_tile, b.actors[i].tile) <= 1
                    {
                        let dmg = b.rng.randint(8, 14) as i16;
                        apply_direct_hp_damage(b, uid, i, dmg);
                    }
                }
                1
            } else if cand.sub_op == ESUB_CRUS_ANCESTRAL {
                if execute_crusader_skill_rs(b, uid, -1, CRUS_SUB_ANCESTRAL_SUMMONS) { 1 } else { 0 }
            } else { 0 }
        }
        EACT_MORALE_CASTER => {
            if cand.sub_op == ESUB_CRUS_CLEANSE {
                if execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_CLEANSE) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_REDEMPTION {
                if execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_REDEMPTION) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_BLESSING {
                if execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_BLESSING) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_INSPIRATION {
                if execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_INSPIRATION) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_RF_WAIL && cand.target_uid >= 0 {
                if execute_rf_wail_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_GOBLIN_WHIP && cand.target_uid >= 0 {
                let au = cand.target_uid as usize;
                if au < b.n_actors && b.actors[au].alive() && b.actors[au].side == a.side && b.actors[uid].ap >= 3 {
                    b.actors[uid].ap -= 3;
                    b.actors[uid].used_skill = 1;
                    b.actors[au].morale = (b.actors[au].morale + 1).min(MORALE_CONFIDENT);
                    if b.actors[au].is_turn_done == 0 {
                        b.actors[au].ap = (b.actors[au].ap + 2).min(b.actors[au].dynamic_ap_max() + 2);
                    }
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_HORRIFIC_SCREAM && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                b.actors[uid].ap -= cand.ap_cost as i16;
                b.actors[uid].used_skill = 1;
                check_morale_dir(b, ti, -1, -10);
                if b.actors[ti].alive() && (b.map.tile_dist(a.tile, b.actors[ti].tile) <= 1 || (a.effects & EFF_CHAMPION) != 0) {
                    check_morale_dir(b, ti, -1, -10);
                }
                1
            } else if cand.sub_op == ESUB_HORROR && cand.aux_tile >= 0 {
                b.actors[uid].ap -= 6;
                b.actors[uid].used_skill = 1;
                for i in 0..b.n_actors {
                    if b.actors[i].alive() && b.actors[i].side != a.side && b.map.tile_dist(cand.aux_tile, b.actors[i].tile) <= 1 {
                        check_morale_dir(b, i, -1, -10);
                    }
                }
                1
            } else if cand.sub_op == ESUB_WARCRY {
                b.actors[uid].effects |= EFF_WARCRY_USED;
                b.actors[uid].ap -= cand.ap_cost as i16;
                b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                b.actors[uid].used_skill = 1;
                for i in 0..b.n_actors {
                    if !b.actors[i].alive() || b.actors[i].is_undead() || b.actors[i].morale == MORALE_FLEEING { continue; }
                    if b.actors[i].side == a.side { check_morale_dir(b, i, 1, 15); } else { check_morale_dir(b, i, -1, -5); }
                }
                1
            } else if cand.sub_op == ESUB_RALLY {
                b.actors[uid].ap -= cand.ap_cost as i16;
                b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                b.actors[uid].used_skill = 1;
                let rb = (b.actor_effective_bravery(uid) * 0.40).round() as i32;
                for i in 0..b.n_actors {
                    if i != uid && b.actors[i].alive() && b.actors[i].side == a.side && !b.actors[i].is_undead()
                        && b.actors[i].morale < MORALE_STEADY && b.map.tile_dist(a.tile, b.actors[i].tile) <= 4
                    {
                        let d = b.map.tile_dist(a.tile, b.actors[i].tile);
                        let ch = (b.actor_effective_bravery(i).round() as i32 + banner_resolve_aura_bonus(b, i) + rb - d * 10).clamp(5, 95);
                        if b.rng.randint(1, 100) <= ch {
                            b.actors[i].morale = (b.actors[i].morale + 1).min(MORALE_STEADY);
                        }
                    }
                }
                1
            } else if cand.sub_op == ESUB_OFFICER_CMD {
                let mut best_au = uid;
                for i in 0..b.n_actors {
                    if i != uid && b.actors[i].alive() && b.actors[i].side == a.side && b.map.tile_dist(a.tile, b.actors[i].tile) <= 4 {
                        best_au = i;
                        break;
                    }
                }
                if best_au != uid && execute_officer_cmd_rs(b, uid, best_au, OFF_SUB_COMMAND) {
                    1
                } else if b.actors[uid].ap >= cand.ap_cost as i16 && b.actors[uid].can_afford_skill_fat(cand.fat_cost as i16) {
                    b.actors[uid].ap -= cand.ap_cost as i16;
                    b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                    b.actors[uid].used_skill = 1;
                    1
                } else { 0 }
            } else { 0 }
        }
        EACT_CC_DEBUFF => {
            if cand.sub_op == ESUB_SWAP_NET && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                if ti < b.n_actors && b.actors[ti].alive() && b.actors[uid].ap >= cand.ap_cost as i16 && b.actors[uid].can_afford_skill_fat(cand.fat_cost as i16) {
                    b.actors[uid].ap -= cand.ap_cost as i16;
                    b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].flags &= !FL_BAG_NET;
                    if (b.actors[ti].flags & FL_IMM_ROOT) == 0 {
                        b.actors[ti].effects |= EFF_NET;
                    }
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_SWAP_WHIP_DISARM && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                if ti < b.n_actors && b.actors[ti].alive() && b.actors[uid].ap >= cand.ap_cost as i16 && b.actors[uid].can_afford_skill_fat(cand.fat_cost as i16) {
                    b.actors[uid].ap -= cand.ap_cost as i16;
                    b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                    b.actors[uid].used_skill = 1;
                    let hc = (b.actors[uid].msk as i32 - b.actors[ti].mdef as i32 - 10).clamp(5, 95);
                    if b.rng.randint(1, 100) <= hc {
                        b.actors[ti].disarm_turns = b.actors[ti].disarm_turns.max(1);
                    }
                    1
                } else { 0 }
            } else if matches!(cand.sub_op, ESUB_KNOCK_BACK | ESUB_HOOK | ESUB_REPEL | ESUB_DISARM) && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                if ti < b.n_actors && b.actors[ti].alive() {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.ap_cost = cand.ap_cost as i16;
                    p.fat_cost = cand.fat_cost as i16;
                    match cand.sub_op {
                        ESUB_KNOCK_BACK => p.is_knockback = true,
                        ESUB_HOOK => p.is_hook = true,
                        ESUB_REPEL => p.is_repel = true,
                        _ => p.is_disarm = true,
                    }
                    if execute_attack(b, uid, ti, &p) { 1 } else { 0 }
                } else { 0 }
            } else if cand.sub_op == ESUB_THROW_DIRT && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                b.actors[uid].ap -= cand.ap_cost as i16;
                b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                b.actors[uid].used_skill = 1;
                b.actors[ti].effects |= EFF_DISTRACTED;
                b.actors[ti].distracted_turns = b.actors[ti].distracted_turns.max(1);
                1
            } else if cand.sub_op == ESUB_SHAMAN_ROOT && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                b.actors[uid].ap -= 5;
                b.actors[uid].spend_skill_fat(20);
                b.actors[uid].used_skill = 1;
                let tt = b.actors[ti].tile;
                b.actors[ti].effects |= EFF_ROOTED;
                for dir in 0..6 {
                    let nb = b.map.neighbors[tt as usize][dir];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let ou = b.occ_actor[nb as usize] as usize;
                        if b.actors[ou].alive() && b.actors[ou].side != a.side && (b.actors[ou].flags & FL_IMM_ROOT) == 0 {
                            b.actors[ou].effects |= EFF_ROOTED;
                        }
                    }
                }
                1
            } else if cand.sub_op == ESUB_THROW_NET && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                if ti < b.n_actors && b.actors[ti].alive() {
                    b.actors[uid].ap -= cand.ap_cost as i16;
                    b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].skills &= !SK_THROW_NET;
                    b.actors[uid].flags2 &= !FL2_HAS_OFFHAND_NET;
                    if (b.actors[ti].flags & FL_IMM_ROOT) == 0 {
                        b.actors[ti].effects |= EFF_NET;
                    }
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_INSECTS && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                if ti < b.n_actors && b.actors[ti].alive() {
                    b.actors[uid].ap -= cand.ap_cost as i16;
                    b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                    b.actors[uid].used_skill = 1;
                    b.actors[ti].insects_turns = 3;
                    b.actors[ti].effects |= EFF_INSECTS;
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_WEB && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                if ti < b.n_actors && b.actors[ti].alive() {
                    b.actors[uid].ap -= cand.ap_cost as i16;
                    b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                    b.actors[uid].used_skill = 1;
                    if (b.actors[ti].flags & FL_IMM_ROOT) == 0 {
                        b.actors[ti].effects |= EFF_WEB;
                    }
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_STUN && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                if ti < b.n_actors && b.actors[ti].alive() {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.ap_cost = cand.ap_cost as i16;
                    p.fat_cost = cand.fat_cost as i16;
                    p.is_stun = true;
                    p.dmg_mult *= if b.actors[uid].is_2h() { 0.75 } else { 0.50 };
                    if execute_attack(b, uid, ti, &p) { 1 } else { 0 }
                } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_INDICTMENT {
                if execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_INDICTMENT) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_RF_NET_PULL && cand.target_uid >= 0 {
                if execute_rf_net_pull_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_RF_SANGUINE_CURSE && cand.target_uid >= 0 {
                if execute_rf_sanguine_curse_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_SCHRAT_SMALL_ROOT && cand.target_uid >= 0 {
                if execute_schrat_small_root_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_TAUNT {
                if execute_tactical_buff_targeted_rs(b, uid, BUFF_SUB_TAUNT, cand.target_uid) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_HOOK_SHIELD && cand.target_uid >= 0 {
                if execute_hook_shield_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_MON_HEX && cand.target_uid >= 0 {
                if execute_mon_hex_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_MON_CHARM && cand.target_uid >= 0 {
                if execute_mon_charm_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_MON_SERPENT_HOOK && cand.target_uid >= 0 {
                if execute_mon_serpent_hook_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else {
                step_actor_regime(b, uid, REGIME_ENEMY_AGGRO)
            }
        }
        EACT_AOE_OR_SPECIAL => {
            if cand.sub_op == ESUB_FLING_BACK && cand.target_uid >= 0 {
                if execute_fling_back(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_SANCTIFY {
                if execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_SANCTIFY) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_HOLY_SMITE {
                if execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_HOLY_SMITE) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_MERCY {
                if execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_MERCY) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_RF_BEARDED_BLADE {
                if execute_tactical_buff_targeted_rs(b, uid, BUFF_SUB_BEARDED_BLADE, -1) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_RF_FOLLOW_UP {
                if execute_tactical_buff_targeted_rs(b, uid, BUFF_SUB_FOLLOW_UP, -1) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_TAIL_SLAM_STD {
                if execute_mon_tail_slam_sub_rs(b, uid, cand.aux_tile, TAIL_SUB_STD) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_TAIL_SLAM_BIG {
                if execute_mon_tail_slam_sub_rs(b, uid, cand.aux_tile, TAIL_SUB_BIG) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_TAIL_SLAM_SPLIT {
                if execute_mon_tail_slam_sub_rs(b, uid, cand.aux_tile, TAIL_SUB_SPLIT) { 1 } else { 0 }
            } else if matches!(
                cand.sub_op,
                ESUB_BOMB_FIRE | ESUB_BOMB_DAZE | ESUB_BOMB_ACID | ESUB_BOMB_HOLY | ESUB_BOMB_GRAVE_CHILL
            ) {
                let bsub = match cand.sub_op {
                    ESUB_BOMB_FIRE => BOMB_SUB_FIRE,
                    ESUB_BOMB_DAZE => BOMB_SUB_DAZE,
                    ESUB_BOMB_ACID => BOMB_SUB_ACID,
                    ESUB_BOMB_HOLY => BOMB_SUB_HOLY,
                    _ => BOMB_SUB_GRAVE_CHILL,
                };
                if execute_throw_bomb_rs(b, uid, cand.aux_tile, bsub) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_SPLIT_SHIELD && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                let (ap_c, fat_c) = b.actors[uid].slot_ap_fat(SSID_SPLIT_SHIELD, 4, 18);
                if ti < b.n_actors && b.actors[ti].alive() && b.actors[ti].has_shield()
                    && b.actors[uid].ap >= ap_c && b.actors[uid].can_afford_skill_fat(fat_c)
                {
                    let sh_dmg: i16 = if b.actors[uid].sh_dmg > 0 { b.actors[uid].sh_dmg } else if b.actors[uid].is_2h() { 36 } else { 24 };
                    b.actors[uid].ap -= ap_c;
                    b.actors[uid].spend_skill_fat(fat_c);
                    b.actors[uid].used_skill = 1;
                    b.actors[ti].sh_cond = (b.actors[ti].sh_cond - sh_dmg).max(0);
                    if !b.actors[ti].is_uc_deathless() && b.actors[ti].uses_fatigue() {
                        b.actors[ti].fat = (b.actors[ti].fat + sh_dmg).min(b.actors[ti].fat_max);
                    }
                    if b.actors[ti].sh_cond <= 0 {
                        b.actors[ti].flags &= !FL_HAS_SHIELD;
                        b.actors[ti].effects &= !EFF_SHIELDWALL;
                        b.actors[ti].sh_mdef = 0;
                        b.actors[ti].sh_rdef = 0;
                    }
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_MON_SWALLOW && cand.target_uid >= 0 {
                if execute_mon_swallow_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_SWAP_BOMB && cand.aux_tile >= 0 {
                let bsub = if (a.bag_bomb_mask & BOMB_FIRE) != 0 {
                    BOMB_SUB_FIRE
                } else if (a.bag_bomb_mask & BOMB_DAZE) != 0 {
                    BOMB_SUB_DAZE
                } else if (a.bag_bomb_mask & BOMB_ACID) != 0 {
                    BOMB_SUB_ACID
                } else if (a.bag_bomb_mask & BOMB_HOLY) != 0 {
                    BOMB_SUB_HOLY
                } else {
                    BOMB_SUB_GRAVE_CHILL
                };
                if execute_throw_bomb_bag_rs(b, uid, cand.aux_tile, bsub) { 1 } else { 0 }
            } else if (cand.sub_op == ESUB_AOE_SPLIT || cand.sub_op == ESUB_SCHRAT_UPROOT) && cand.aux_tile >= 0 {
                let (ln, nl) = aoe_split_tiles(&b.map, a.tile, cand.aux_tile);
                let mut tgts = [0usize; 3];
                let mut nt = 0usize;
                for &t in &ln[..nl] {
                    if t >= 0 && (b.map.levels[a.tile as usize] - b.map.levels[t as usize]).abs() <= 1 {
                        let occ = b.occ_actor[t as usize];
                        if occ >= 0 && b.actors[occ as usize].alive() && b.actors[occ as usize].side != a.side && nt < 3 {
                            tgts[nt] = occ as usize;
                            nt += 1;
                        }
                    }
                }
                if nt >= 1 {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.is_aoe = true;
                    p.ap_cost = cand.ap_cost as i16;
                    p.fat_cost = cand.fat_cost as i16;
                    p.hit_bonus += 5;
                    execute_attack(b, uid, tgts[0], &p);
                    for &ef in &tgts[1..nt] {
                        if b.actors[uid].alive() && b.actors[ef].alive() {
                            let mut pf = p; pf.ap_cost = 0; pf.fat_cost = 0; pf.later_hit = true;
                            execute_attack(b, uid, ef, &pf);
                        }
                    }
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_AOE_SWEEP {
                let mut tgts = [0usize; 6];
                let mut nt = 0usize;
                for dir in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][dir];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let ou = b.occ_actor[nb as usize] as usize;
                        if b.actors[ou].alive() && b.actors[ou].side != a.side
                            && (b.map.levels[a.tile as usize] - b.map.levels[nb as usize]).abs() <= 1
                        {
                            tgts[nt] = ou;
                            nt += 1;
                            if nt >= 3 { break; }
                        }
                    }
                }
                if nt >= 1 {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.is_aoe = true;
                    p.ap_cost = cand.ap_cost as i16;
                    p.fat_cost = cand.fat_cost as i16;
                    p.hit_bonus -= 5;
                    execute_attack(b, uid, tgts[0], &p);
                    for &ef in &tgts[1..nt] {
                        if b.actors[uid].alive() && b.actors[ef].alive() {
                            let mut pf = p; pf.ap_cost = 0; pf.fat_cost = 0;
                            execute_attack(b, uid, ef, &pf);
                        }
                    }
                    1
                } else { 0 }
            } else {
                step_actor_regime(b, uid, REGIME_ENEMY_AGGRO)
            }
        }
        _ => step_actor_regime(b, uid, REGIME_ENEMY_AGGRO),
    }
}

/// Execute one enemy step using Enemy BC (`EBC3` or `EBC5` MoE with per-family temperature & AGGRO mix).
pub fn step_enemy_bc_mixed(b: &mut FlatBattleState, uid: usize, model: &EnemyBcModel, temp: f32, aggro_prob: f32) -> u8 {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return 0;
    }
    let (already_acted, is_second_act_sw_choice, can_fast_march, a_wait_spent, a_tile, a_side) = {
        let a = &b.actors[uid];
        let act = a.used_skill != 0 || a.tiles_moved > 0;
        let sw2 = act
            && a.has_shield()
            && (a.skills & SK_SHIELDWALL) != 0
            && (a.effects & EFF_SHIELDWALL) == 0
            && (4..=5).contains(&a.ap);
        let fm = !a.is_ranged()
            && (a.flags & FL_HVT_CASTER) == 0
            && (a.flags2 & (FL2_HAS_WARCRY | FL2_HAS_BANNER | FL2_HAS_FIREARM)) == 0
            && (a.skills & SK_RALLY) == 0
            && (a.tac_abil_mask & (TAC_CRUS_ANY | TAC_MON_HEX | TAC_MON_CHARM | TAC_RF_SANGUINE_CURSE | TAC_RF_WAIL)) == 0;
        (act, sw2, fm, a.wait_spent, a.tile, a.side)
    };
    if already_acted && !is_second_act_sw_choice {
        return step_actor_regime(b, uid, REGIME_ENEMY_AGGRO);
    }
    // Fast-path uniform aggro check BEFORE scanning family when all 11 experts share `aggro_prob_calib`!
    let mut fam_hint: Option<usize> = None;
    let eff_aggro = if aggro_prob <= 0.0 {
        0.0
    } else if model.is_v5_moe {
        if let Some(u_ag) = model.uniform_aggro_v5 {
            u_ag.clamp(0.0, 0.35)
        } else {
            let fh = infer_battle_enemy_family(b, uid);
            fam_hint = Some(fh);
            model
                .expert_v5_runtime_params(fh)
                .map(|(_, ag)| ag.clamp(0.0, 0.35))
                .unwrap_or(aggro_prob)
        }
    } else {
        aggro_prob
    };
    if eff_aggro > 0.0 && b.rng.next_f32() < eff_aggro {
        return step_actor_regime(b, uid, REGIME_ENEMY_AGGRO);
    }
    // Fast-path pure distant march BEFORE building EbcTurnCtx or inferring family (legacy v4.5 requires wait_spent != 0!)
    if can_fast_march && (model.is_v5_moe || a_wait_spent != 0) && a_tile >= 0 {
        let march_thr = if a_wait_spent != 0 { 6 } else { 8 };
        let mut far = true;
        for i in 0..b.n_actors {
            let o = &b.actors[i];
            if o.alive() && !o.non_combatant() && o.side != a_side && o.tile >= 0 {
                if b.map.tile_dist(a_tile, o.tile) < march_thr {
                    far = false;
                    break;
                }
            }
        }
        if far {
            return step_actor_regime(b, uid, REGIME_ENEMY_AGGRO);
        }
    }
    let (cands, nc) = generate_enemy_bc_cands_ext(b, uid, model.is_v5_moe);
    if nc == 0 {
        return 0;
    }
    if nc == 1 {
        return execute_enemy_bc_cand(b, uid, &cands[0]);
    }
    let ctx = EbcTurnCtx::build(b, uid, fam_hint);
    let fam = ctx.fam;
    let eff_temp = if temp <= 0.05 {
        temp
    } else if model.is_v5_moe {
        model
            .expert_v5_runtime_params(fam)
            .map(|(tc, _)| tc.clamp(0.25, 1.5))
            .unwrap_or(temp)
    } else {
        temp
    };
    let mut logits = [0.0f32; MAX_EBC_CANDS];
    let mut max_l = f32::NEG_INFINITY;
    if model.is_v5_moe {
        let base_z = model.precompute_turn_hidden_v5(&ctx.base_f_v5, fam);
        for i in 0..nc {
            let tail = extract_ebc_tail_ctx_v5(b, uid, &ctx, &cands[i]);
            let l = model.score_cand_tail_v5(fam, cands[i].act_type as usize, cands[i].sub_op as usize, &base_z, &tail);
            logits[i] = l;
            if l > max_l {
                max_l = l;
            }
        }
    } else {
        let base_z = model.precompute_turn_hidden(&ctx.base_f, fam);
        for i in 0..nc {
            let tail = extract_ebc_tail_ctx(b, uid, &ctx, &cands[i]);
            let l = model.score_cand_tail(fam, cands[i].act_type as usize, &base_z, &tail);
            logits[i] = l;
            if l > max_l {
                max_l = l;
            }
        }
    }
    let chosen = if eff_temp <= 0.05 || nc == 1 {
        let mut bi = 0usize;
        for i in 1..nc {
            if logits[i] > logits[bi] {
                bi = i;
            }
        }
        bi
    } else {
        let inv_t = 1.0 / eff_temp;
        let mut probs = [0.0f32; MAX_EBC_CANDS];
        let mut sum = 0.0f32;
        for i in 0..nc {
            let p = ((logits[i] - max_l) * inv_t).clamp(-20.0, 0.0).exp();
            probs[i] = p;
            sum += p;
        }
        let u = b.rng.next_f32() * sum;
        let mut acc = 0.0f32;
        let mut pick = nc - 1;
        for i in 0..nc {
            acc += probs[i];
            if u <= acc {
                pick = i;
                break;
            }
        }
        pick
    };
    execute_enemy_bc_cand(b, uid, &cands[chosen])
}

// =================================================================================================
// Gen 90 Block 1: Exact Shared-Feature Dataset Extraction (`EBCD` v4) & Single-Core Throughput Bench
// =================================================================================================

struct EbcSample {
    bid_hash: u32,
    fam: u8,
    n_cands: u8,
    label_idx: u8,
    hand_idx: u8,
    act_types: [u8; MAX_EBC_CANDS],
    sub_ops: [u8; MAX_EBC_CANDS],
    feats: [[f32; EBC_FEAT_DIM]; MAX_EBC_CANDS],
}

fn hash_str_u32(s: &str) -> u32 {
    let mut h = DefaultHasher::new();
    s.hash(&mut h);
    let v = h.finish();
    ((v ^ (v >> 32)) as u32).max(1)
}

fn camp_str_to_fam(s: &str, fallback: usize) -> usize {
    let low = s.to_ascii_lowercase();
    if low.contains("crusader") || low.starts_with("pale_crus") { EFAM_PALE_CRUSADERS }
    else if low.starts_with("barb") || low.contains("barbarian") { EFAM_BARBARIANS }
    else if low.starts_with("brig") || low.starts_with("bandit") { EFAM_BRIGANDS }
    else if low.starts_with("goblin") { EFAM_GOBLINS }
    else if low.starts_with("orc") { EFAM_ORCS }
    else if low.starts_with("draugr") || low.starts_with("ancient") { EFAM_ANCIENT }
    else if low.starts_with("necro") || low.starts_with("undead") || low.starts_with("zombie") || low.starts_with("vamp") { EFAM_NECRO }
    else if low.starts_with("noble") { EFAM_NOBLES }
    else if low.starts_with("nomad") { EFAM_NOMADS }
    else if low.starts_with("southern") { EFAM_SOUTHERN }
    else if low.starts_with("beast") || low.starts_with("spider") || low.starts_with("unhold")
        || low.starts_with("hexe") || low.starts_with("schrat") || low.starts_with("lindwurm")
        || low.starts_with("serpent") || low.starts_with("ghoul") || low.starts_with("wolf")
        || low.starts_with("hyena")
    { EFAM_BEASTS }
    else { fallback }
}

fn classify_live_turn_target(
    b: &FlatBattleState,
    uid: usize,
    cands: &[EnemyBcCand],
    ext_to_uid: &[(i64, usize)],
    fx: i32,
    fy: i32,
    ex: i32,
    ey: i32,
    _waited: bool,
    acts: &[Value],
) -> Option<usize> {
    if cands.is_empty() {
        return None;
    }
    let width = b.map.width as i32;
    let height = b.map.height as i32;
    let end_tile = if ex >= 0 && ex < width && ey >= 0 && ey < height {
        (ex * height + ey) as i16
    } else {
        b.actors[uid].tile
    };
    let moved = (fx != ex) || (fy != ey);

    // Inspect live skill sequence in chronological order (Gen 90 multi-action sequence fidelity)
    let mut first_ssid = SSID_NONE;
    let mut first_tgt_uid: i16 = -1;
    let mut special_ssid = SSID_NONE;
    let mut special_tgt_uid: i16 = -1;
    let mut live_is_ranged_atk = false;
    let mut live_is_melee_atk = false;
    let mut has_reload = false;
    let mut has_fire_handgonne = false;
    let mut reload_before_shot = false;
    let mut shot_before_reload = false;
    for av in acts {
        let sid = av["sid"].as_str().unwrap_or("");
        let ss = ssid_from_name(sid);
        if ss == SSID_NONE { continue; }
        let mut t_uid: i16 = -1;
        if let Some(tid) = av["tid"].as_i64() {
            if tid >= 0 {
                for &(ext_id, u_idx) in ext_to_uid {
                    if ext_id == tid {
                        t_uid = u_idx as i16;
                        break;
                    }
                }
            }
        }
        if first_ssid == SSID_NONE {
            first_ssid = ss;
            first_tgt_uid = t_uid;
        }
        let is_rel = matches!(ss, SSID_RELOAD | SSID_RELOAD_HANDGONNE);
        let is_r_atk = matches!(ss, SSID_PRIMARY_RANGED | SSID_AIMED_SHOT | SSID_FIRE_HANDGONNE);
        if is_rel {
            if live_is_ranged_atk || has_fire_handgonne {
                shot_before_reload = true;
            }
            has_reload = true;
        }
        if is_r_atk {
            if has_reload && !shot_before_reload {
                reload_before_shot = true;
            }
            live_is_ranged_atk = true;
            if ss == SSID_FIRE_HANDGONNE {
                has_fire_handgonne = true;
            }
        }
        if matches!(ss, SSID_PRIMARY_MELEE | SSID_AOE_SWEEP) {
            live_is_melee_atk = true;
        }
        // Do NOT let a 2nd-action Reload or Shieldwall overwrite a turn-start attack!
        let is_post_atk_followup = (is_rel && (live_is_ranged_atk || has_fire_handgonne))
            || (ss == SSID_SHIELDWALL && live_is_melee_atk);
        if special_ssid == SSID_NONE
            && !matches!(ss, SSID_PRIMARY_MELEE | SSID_PRIMARY_RANGED)
            && !is_post_atk_followup
        {
            special_ssid = ss;
            special_tgt_uid = t_uid;
        }
    }
    let (live_ssid, live_tgt_uid) = if reload_before_shot {
        (first_ssid, if special_tgt_uid >= 0 { special_tgt_uid } else { first_tgt_uid })
    } else if shot_before_reload {
        (first_ssid, first_tgt_uid)
    } else if special_ssid != SSID_NONE {
        (special_ssid, if special_tgt_uid >= 0 { special_tgt_uid } else { first_tgt_uid })
    } else {
        (first_ssid, first_tgt_uid)
    };

    // Score each legal candidate by fidelity to the real live outcome (exact action type + tile + target)
    let mut best_idx = 0usize;
    let mut best_sc = -1e9f32;
    for (ci, c) in cands.iter().enumerate() {
        let mut sc = 0.0f32;
        let d_tile = if c.dest_tile >= 0 && end_tile >= 0 {
            b.map.tile_dist(c.dest_tile, end_tile)
        } else {
            2
        };
        sc -= (d_tile as f32) * 12.0;
        if d_tile == 0 {
            sc += 28.0;
        }
        if live_tgt_uid >= 0 && c.target_uid == live_tgt_uid {
            sc += 24.0;
        }

        // Exact action type / skill alignment bonus
        let act_match = if reload_before_shot {
            c.sub_op == ESUB_RELOAD_AND_SHOOT
                || (c.act_type == EACT_HANDGONNE_MORTAR && matches!(c.sub_op, ESUB_RELOAD | ESUB_STEP_AND_RELOAD))
        } else {
            match live_ssid {
                SSID_NONE => {
                    if moved {
                        matches!(c.act_type, EACT_MOVE_ADVANCE | EACT_MOVE_FLANK | EACT_MOVE_RETREAT)
                    } else {
                        c.act_type == EACT_WAIT_OR_PASS
                    }
                }
                SSID_SHIELDWALL => {
                    if moved { c.act_type == EACT_STEP_AND_SHIELDWALL || c.act_type == EACT_SHIELDWALL }
                    else { c.act_type == EACT_SHIELDWALL }
                }
                SSID_SPEARWALL => c.sub_op == ESUB_SPEARWALL || c.act_type == EACT_SHIELDWALL,
                SSID_INDOMITABLE => c.sub_op == ESUB_INDOMITABLE || c.act_type == EACT_SHIELDWALL,
                SSID_ADRENALINE => c.sub_op == ESUB_ADRENALINE || c.act_type == EACT_RECOVER_OR_BREAK,
                SSID_FOOTWORK => c.sub_op == ESUB_FOOTWORK || matches!(c.act_type, EACT_MOVE_RETREAT | EACT_MOVE_FLANK),
                SSID_ROTATION => c.sub_op == ESUB_ROTATION || c.act_type == EACT_MOVE_FLANK,
                SSID_UC_BLOOD_FLIGHT => c.sub_op == ESUB_DARKFLIGHT || c.act_type == EACT_MOVE_FLANK,
                SSID_CHARGE => c.act_type == EACT_CHARGE_OR_LB && c.sub_op == ESUB_CHARGE,
                SSID_LINE_BREAKER => c.act_type == EACT_CHARGE_OR_LB && c.sub_op == ESUB_LINE_BREAKER,
                SSID_FIRE_HANDGONNE => (c.act_type == EACT_HANDGONNE_MORTAR && c.sub_op == ESUB_FIRE_HANDGONNE)
                    || (moved && c.act_type == EACT_STEP_AND_ATTACK),
                SSID_RELOAD | SSID_RELOAD_HANDGONNE => {
                    c.act_type == EACT_HANDGONNE_MORTAR && (c.sub_op == ESUB_RELOAD || c.sub_op == ESUB_STEP_AND_RELOAD)
                }
                SSID_FIRE_MORTAR => c.act_type == EACT_HANDGONNE_MORTAR && c.sub_op == ESUB_FIRE_MORTAR,
                SSID_LOAD_MORTAR => c.act_type == EACT_HANDGONNE_MORTAR && c.sub_op == ESUB_LOAD_MORTAR,
                SSID_THROW_DIRT => c.act_type == EACT_CC_DEBUFF && c.sub_op == ESUB_THROW_DIRT,
                SSID_THROW_NET => c.act_type == EACT_CC_DEBUFF && matches!(c.sub_op, ESUB_THROW_NET | ESUB_SWAP_NET),
                SSID_INSECTS => c.act_type == EACT_CC_DEBUFF && c.sub_op == ESUB_INSECTS,
                SSID_WEB => c.act_type == EACT_CC_DEBUFF && c.sub_op == ESUB_WEB,
                SSID_SHAMAN_ROOT => c.act_type == EACT_CC_DEBUFF && c.sub_op == ESUB_SHAMAN_ROOT,
                SSID_STUN => c.act_type == EACT_CC_DEBUFF && c.sub_op == ESUB_STUN,
                SSID_KNOCK_BACK | SSID_SHIELD_BASH => c.sub_op == ESUB_KNOCK_BACK,
                SSID_HOOK => c.sub_op == ESUB_HOOK,
                SSID_REPEL => c.sub_op == ESUB_REPEL,
                SSID_DISARM => matches!(c.sub_op, ESUB_DISARM | ESUB_SWAP_WHIP_DISARM),
                SSID_PUNCTURE => c.sub_op == ESUB_PUNCTURE || c.act_type == EACT_ATTACK_MELEE,
                SSID_DECAPITATE => c.sub_op == ESUB_DECAPITATE || c.act_type == EACT_ATTACK_MELEE,
                SSID_RF_COMMAND | SSID_RF_ENCOURAGE | SSID_RF_BLITZKRIEG | SSID_RF_ONSLAUGHT => c.sub_op == ESUB_OFFICER_CMD,
                SSID_GOBLIN_WHIP => c.sub_op == ESUB_GOBLIN_WHIP || c.act_type == EACT_CC_DEBUFF,
                SSID_CRUS_SANCTIFY => c.sub_op == ESUB_CRUS_SANCTIFY,
                SSID_CRUS_HOLY_SMITE => c.sub_op == ESUB_CRUS_HOLY_SMITE,
                SSID_CRUS_INDICTMENT => c.sub_op == ESUB_CRUS_INDICTMENT,
                SSID_CRUS_REDEMPTION => c.sub_op == ESUB_CRUS_REDEMPTION,
                SSID_CRUS_BLESSING => c.sub_op == ESUB_CRUS_BLESSING,
                SSID_CRUS_INSPIRATION => c.sub_op == ESUB_CRUS_INSPIRATION,
                SSID_CRUS_MERCY => c.sub_op == ESUB_CRUS_MERCY,
                SSID_CRUS_CLEANSE => c.sub_op == ESUB_CRUS_CLEANSE,
                SSID_CRUS_FLAGELLATE => c.sub_op == ESUB_CRUS_FLAGELLATE,
                SSID_ANCESTRAL_SUMMONS => c.sub_op == ESUB_CRUS_ANCESTRAL,
                SSID_RF_NET_PULL => c.sub_op == ESUB_RF_NET_PULL,
                SSID_RF_BEARDED_BLADE => c.sub_op == ESUB_RF_BEARDED_BLADE,
                SSID_RF_FOLLOW_UP => c.sub_op == ESUB_RF_FOLLOW_UP,
                SSID_TAIL_SLAM => c.sub_op == ESUB_TAIL_SLAM_STD || (moved && matches!(c.act_type, EACT_MOVE_ADVANCE | EACT_MOVE_FLANK)),
                SSID_TAIL_SLAM_BIG => c.sub_op == ESUB_TAIL_SLAM_BIG,
                SSID_TAIL_SLAM_SPLIT => c.sub_op == ESUB_TAIL_SLAM_SPLIT,
                SSID_RF_BESTIAL_VIGOR => c.sub_op == ESUB_RF_BESTIAL_VIGOR,
                SSID_RF_SANGUINE_CURSE => c.sub_op == ESUB_RF_SANGUINE_CURSE,
                SSID_RF_WAIL => c.sub_op == ESUB_RF_WAIL,
                SSID_SCHRAT_SMALL_ROOT => c.sub_op == ESUB_SCHRAT_SMALL_ROOT,
                SSID_BOMB_FIRE => matches!(c.sub_op, ESUB_BOMB_FIRE | ESUB_SWAP_BOMB),
                SSID_BOMB_DAZE => matches!(c.sub_op, ESUB_BOMB_DAZE | ESUB_SWAP_BOMB),
                SSID_BOMB_ACID => matches!(c.sub_op, ESUB_BOMB_ACID | ESUB_SWAP_BOMB),
                SSID_BOMB_HOLY => matches!(c.sub_op, ESUB_BOMB_HOLY | ESUB_SWAP_BOMB),
                SSID_BOMB_GRAVE_CHILL => matches!(c.sub_op, ESUB_BOMB_GRAVE_CHILL | ESUB_SWAP_BOMB),
                SSID_VAMPIRE_BITE => c.sub_op == ESUB_VAMPIRE_BITE,
                SSID_TAUNT => c.sub_op == ESUB_TAUNT,
                SSID_ZOMBIE_ORC_BITE => c.sub_op == ESUB_ZOMBIE_ORC_BITE || c.act_type == EACT_ATTACK_MELEE,
                SSID_RF_HEAVY_CLEAVE => c.sub_op == ESUB_HEAVY_CLEAVE || c.act_type == EACT_ATTACK_MELEE,
                SSID_RF_GREAT_CLEAVE => c.sub_op == ESUB_GREAT_CLEAVE || c.act_type == EACT_ATTACK_MELEE,
                SSID_HOOK_SHIELD => c.sub_op == ESUB_HOOK_SHIELD,
                SSID_RIPOSTE => c.sub_op == ESUB_RIPOSTE,
                SSID_HEX => c.sub_op == ESUB_MON_HEX,
                SSID_CHARM => c.sub_op == ESUB_MON_CHARM,
                SSID_SERPENT_HOOK => c.sub_op == ESUB_MON_SERPENT_HOOK,
                SSID_GROW_SHIELD => c.sub_op == ESUB_MON_GROW_SHIELD,
                SSID_GRUESOME_FEAST => c.sub_op == ESUB_MON_FEAST,
                SSID_SWALLOW_WHOLE => c.sub_op == ESUB_MON_SWALLOW,
                SSID_HORRIFIC_SCREAM => c.act_type == EACT_MORALE_CASTER && c.sub_op == ESUB_HORRIFIC_SCREAM,
                SSID_HORROR => c.act_type == EACT_MORALE_CASTER && c.sub_op == ESUB_HORROR,
                SSID_WARCRY => c.act_type == EACT_MORALE_CASTER && c.sub_op == ESUB_WARCRY,
                SSID_RALLY => c.act_type == EACT_MORALE_CASTER && c.sub_op == ESUB_RALLY,
                SSID_RAISE_UNDEAD => c.act_type == EACT_NECRO_SUMMON && c.sub_op == ESUB_RAISE_UNDEAD,
                SSID_POSSESS_UNDEAD => c.act_type == EACT_NECRO_SUMMON && c.sub_op == ESUB_POSSESS,
                SSID_MIASMA => c.act_type == EACT_NECRO_SUMMON && c.sub_op == ESUB_MIASMA,
                SSID_FLING_BACK => c.act_type == EACT_AOE_OR_SPECIAL && c.sub_op == ESUB_FLING_BACK,
                SSID_AOE_SPLIT => c.act_type == EACT_AOE_OR_SPECIAL && matches!(c.sub_op, ESUB_AOE_SPLIT | ESUB_AOE_SWEEP | ESUB_SCHRAT_UPROOT),
                SSID_AOE_SWEEP | SSID_AOE_REAP | SSID_AOE_THRESH | SSID_PALE_ARROW_RAIN => {
                    (c.act_type == EACT_AOE_OR_SPECIAL && c.sub_op == ESUB_AOE_SWEEP)
                        || (moved && c.act_type == EACT_STEP_AND_ATTACK)
                }
                SSID_SPLIT_SHIELD => c.sub_op == ESUB_SPLIT_SHIELD || c.act_type == EACT_AOE_OR_SPECIAL,
                SSID_PASSING_STEP | SSID_SECONDARY_ATTACK => {
                    c.sub_op == ESUB_LUNGE || c.act_type == EACT_AOE_OR_SPECIAL || c.act_type == EACT_ATTACK_MELEE || c.act_type == EACT_STEP_AND_ATTACK
                }
                SSID_RECOVER => c.act_type == EACT_RECOVER_OR_BREAK && c.sub_op == ESUB_RECOVER,
                SSID_BREAK_FREE => c.act_type == EACT_RECOVER_OR_BREAK && c.sub_op == ESUB_BREAK_FREE,
                SSID_AIMED_SHOT => c.act_type == EACT_ATTACK_RANGED && c.sub_op == ESUB_AIMED_SHOT,
                SSID_PRIMARY_RANGED => {
                    if moved { c.act_type == EACT_STEP_AND_ATTACK || c.act_type == EACT_ATTACK_RANGED }
                    else { c.act_type == EACT_ATTACK_RANGED }
                }
                SSID_PRIMARY_MELEE => {
                    if moved { c.act_type == EACT_STEP_AND_ATTACK || c.act_type == EACT_ATTACK_MELEE }
                    else { c.act_type == EACT_ATTACK_MELEE }
                }
                _ => false,
            }
        };
        if act_match {
            sc += 55.0;
        } else if (live_is_melee_atk || live_is_ranged_atk) && matches!(c.act_type, EACT_ATTACK_MELEE | EACT_ATTACK_RANGED | EACT_STEP_AND_ATTACK) {
            sc += 30.0;
        }
        if sc > best_sc {
            best_sc = sc;
            best_idx = ci;
        }
    }
    if best_sc < 5.0 { None } else { Some(best_idx) }
}

/// Simulate one handwritten `REGIME_ENEMY_AGGRO` enemy turn on a fast clone and map its outcome to candidate index.
fn match_handwritten_to_cand(b: &FlatBattleState, uid: usize, cands: &[EnemyBcCand]) -> u8 {
    let mut cl = b.fast_clone(b.rng.state ^ 0x4841_4E44);
    let start_t = cl.actors[uid].tile;
    let start_sw = (cl.actors[uid].effects & EFF_SHIELDWALL) != 0;
    let start_load = (cl.actors[uid].flags & FL_IS_LOADED) != 0;
    let start_wc = (cl.actors[uid].effects & EFF_WARCRY_USED) != 0;
    let mut waited = false;
    let mut safety = 0;
    while cl.actors[uid].alive() && cl.actors[uid].is_turn_done == 0 && cl.actors[uid].can_continue_turn() && safety < 5 {
        safety += 1;
        match step_actor_regime(&mut cl, uid, REGIME_ENEMY_AGGRO) {
            2 => { waited = true; break; }
            0 => break,
            _ => {}
        }
    }
    let end_t = cl.actors[uid].tile;
    let end_sw = (cl.actors[uid].effects & EFF_SHIELDWALL) != 0;
    let end_load = (cl.actors[uid].flags & FL_IS_LOADED) != 0;
    let end_wc = (cl.actors[uid].effects & EFF_WARCRY_USED) != 0;
    let moved = end_t != start_t;
    let did_dmg = cl.e_dmg > b.e_dmg || cl.p_dmg > b.p_dmg;
    let did_sw = !start_sw && end_sw;
    let did_reload = !start_load && end_load;
    let did_fire = start_load && !end_load;
    let did_wc = !start_wc && end_wc;

    let mut best_i = 0usize;
    let mut best_sc = -1e9f32;
    for (ci, c) in cands.iter().enumerate() {
        let mut sc = -((b.map.tile_dist(c.dest_tile, end_t) as f32) * 14.0);
        if c.dest_tile == end_t { sc += 25.0; }
        let m = if waited { c.act_type == EACT_WAIT_OR_PASS }
            else if did_wc { c.act_type == EACT_MORALE_CASTER && c.sub_op == ESUB_WARCRY }
            else if did_reload { c.act_type == EACT_HANDGONNE_MORTAR && c.sub_op == ESUB_RELOAD }
            else if did_fire && (b.actors[uid].skills & SK_FIRE_HANDGONNE) != 0 { c.act_type == EACT_HANDGONNE_MORTAR && c.sub_op == ESUB_FIRE_HANDGONNE }
            else if did_sw && moved { c.act_type == EACT_STEP_AND_SHIELDWALL }
            else if did_sw { c.act_type == EACT_SHIELDWALL }
            else if did_dmg && moved { c.act_type == EACT_STEP_AND_ATTACK || c.act_type == EACT_CHARGE_OR_LB }
            else if did_dmg { matches!(c.act_type, EACT_ATTACK_MELEE | EACT_ATTACK_RANGED | EACT_AOE_OR_SPECIAL) }
            else if moved { matches!(c.act_type, EACT_MOVE_ADVANCE | EACT_MOVE_FLANK | EACT_MOVE_RETREAT | EACT_CHARGE_OR_LB) }
            else { c.act_type == EACT_WAIT_OR_PASS || c.act_type == EACT_RECOVER_OR_BREAK };
        if m { sc += 45.0; }
        if sc > best_sc { best_sc = sc; best_i = ci; }
    }
    best_i as u8
}

fn write_ebc_dataset_bin(samples: &[Box<EbcSample>], out_path: &str) -> Result<(), String> {
    let mut buf = Vec::with_capacity(12 + samples.len() * 2600);
    buf.extend_from_slice(b"EBCD");
    buf.extend_from_slice(&4u32.to_le_bytes());
    buf.extend_from_slice(&(samples.len() as u32).to_le_bytes());
    for s in samples {
        buf.extend_from_slice(&s.bid_hash.to_le_bytes());
        buf.push(s.fam);
        buf.push(s.n_cands);
        buf.push(s.label_idx);
        buf.push(s.hand_idx);
        let nc = s.n_cands as usize;
        for ci in 0..nc {
            buf.push(s.act_types[ci]);
        }
        for ci in 0..nc {
            buf.push(s.sub_ops[ci]);
        }
        for ci in 0..nc {
            for j in 0..EBC_FEAT_DIM {
                buf.extend_from_slice(&s.feats[ci][j].to_le_bytes());
            }
        }
    }
    std::fs::write(out_path, &buf).map_err(|e| format!("write {out_path}: {e}"))
}

/// Check whether a live JSONL enemy-turn record satisfies the Gen 88 Round 6 clean telemetry gate
/// (`protocol_version == "gen88.round6.v1"` or `has_base_ap_max == true`).
#[inline]
pub fn is_clean_g88_live_ebc_record(v: &Value, snap_val: &Value) -> bool {
    let pv_ok = v.get("protocol_version").and_then(|x| x.as_str()) == Some(GEN88_PROTOCOL_VERSION)
        || snap_val.get("protocol_version").and_then(|x| x.as_str()) == Some(GEN88_PROTOCOL_VERSION)
        || v.get("pv").and_then(|x| x.as_str()) == Some(GEN88_PROTOCOL_VERSION)
        || snap_val.get("pv").and_then(|x| x.as_str()) == Some(GEN88_PROTOCOL_VERSION);
    if pv_ok {
        return true;
    }
    if v.get("has_base_ap_max").and_then(|x| x.as_bool()) == Some(true)
        || snap_val.get("has_base_ap_max").and_then(|x| x.as_bool()) == Some(true)
    {
        return true;
    }
    false
}

/// Parallel extraction of 64-dim Enemy BC gold samples from live JSONL (`enemy_bc_live_raw.jsonl`).
pub fn extract_ebc_dataset_from_live_jsonl(jsonl_path: &str, out_bin_path: &str) -> Result<String, String> {
    extract_ebc_dataset_from_live_jsonl_opts(jsonl_path, out_bin_path, false)
}

/// Filtered variant enforcing the Gen 88 clean telemetry gate (`protocol_version == "gen88.round6.v1"` or `has_base_ap_max`).
pub fn extract_ebc_dataset_from_live_jsonl_opts(
    jsonl_path: &str,
    out_bin_path: &str,
    require_clean_g88: bool,
) -> Result<String, String> {
    let raw = std::fs::read_to_string(jsonl_path).map_err(|e| format!("read {jsonl_path}: {e}"))?;
    let lines: Vec<&str> = raw.lines().filter(|l| !l.trim().is_empty()).collect();
    let total_lines = lines.len();

    let pool = rayon::ThreadPoolBuilder::new()
        .stack_size(16 * 1024 * 1024)
        .build()
        .map_err(|e| format!("rayon pool: {e}"))?;
    let fam_attempted: [AtomicU32; EBC_NUM_FAMILIES] = std::array::from_fn(|_| AtomicU32::new(0));
    let fam_matched: [AtomicU32; EBC_NUM_FAMILIES] = std::array::from_fn(|_| AtomicU32::new(0));
    let samples: Vec<Box<EbcSample>> = pool.install(|| lines
        .par_iter()
        .enumerate()
        .flat_map(|(li, line)| {
            let mut out_v: Vec<Box<EbcSample>> = Vec::with_capacity(2);
            let Ok(v) = serde_json::from_str::<Value>(line) else { return out_v; };
            let Some(snap_val) = v.get("snap") else { return out_v; };
            if require_clean_g88 && !is_clean_g88_live_ebc_record(&v, snap_val) {
                return out_v;
            }
            let Ok(snap_str) = serde_json::to_string(snap_val) else { return out_v; };
            let Ok((mut b, _)) = parse_live_public_json(&snap_str, 85_000 + li as u64) else { return out_v; };

            // Map external IDs in `snap.actors` to FlatBattleState UIDs
            let mut ext_to_uid: Vec<(i64, usize)> = Vec::with_capacity(MAX_ACTORS);
            if let Some(arr) = snap_val.get("actors").and_then(|x| x.as_array()) {
                for (i, av) in arr.iter().take(b.n_actors).enumerate() {
                    if let Some(eid) = av.get("id").and_then(|x| x.as_i64()) {
                        ext_to_uid.push((eid, i));
                    }
                }
            }
            // Inject FoW-hidden alive enemies from `v["hid"]` so simulator sees true board
            let width = b.map.width;
            let height = b.map.height;
            if let Some(harr) = v.get("hid").and_then(|x| x.as_array()) {
                for hv in harr {
                    if b.n_actors >= MAX_ACTORS { break; }
                    let hid_id = hv.get("id").and_then(|x| x.as_i64()).unwrap_or(-1);
                    if hid_id >= 0 && ext_to_uid.iter().any(|&(e, _)| e == hid_id) { continue; }
                    let hx = hv.get("x").and_then(|x| x.as_i64()).unwrap_or(0).clamp(0, (width - 1) as i64) as usize;
                    let hy = hv.get("y").and_then(|x| x.as_i64()).unwrap_or(0).clamp(0, (height - 1) as i64) as usize;
                    let ht = (hx * height + hy) as i16;
                    if b.occ_actor[ht as usize] >= 0 { continue; }
                    let uid = b.n_actors;
                    let mut a = FlatActor::default();
                    a.uid = uid as u16;
                    a.side = 1;
                    a.orig_side = 1;
                    a.tile = ht;
                    a.flags = FL_ALIVE | FL_IS_LOADED;
                    a.hp = hv["hp"].as_i64().unwrap_or(80).max(1) as i16;
                    a.hp_max = hv["hpMax"].as_i64().unwrap_or(a.hp as i64).max(1) as i16;
                    a.body_arm = hv["bArm"].as_i64().unwrap_or(0) as i16;
                    a.body_arm_max = a.body_arm.max(1);
                    a.head_arm = hv["hArm"].as_i64().unwrap_or(0) as i16;
                    a.head_arm_max = a.head_arm.max(1);
                    a.fat = hv["fat"].as_i64().unwrap_or(0) as i16;
                    a.fat_max = hv["fatMax"].as_i64().unwrap_or(100).max(1) as i16;
                    a.ap = hv["ap"].as_i64().unwrap_or(9) as i16;
                    a.ap_max = a.ap.max(9);
                    a.ammo = 20;
                    a.msk = hv["msk"].as_i64().unwrap_or(60) as i16;
                    a.rsk = hv["rsk"].as_i64().unwrap_or(40) as i16;
                    a.mdef = hv["mdef"].as_i64().unwrap_or(5) as i16;
                    a.rdef = hv["rdef"].as_i64().unwrap_or(5) as i16;
                    a.init = hv["init"].as_i64().unwrap_or(90) as i16;
                    a.dmg_min = hv["dMin"].as_i64().unwrap_or(25) as i16;
                    a.dmg_max = hv["dMax"].as_i64().unwrap_or(45) as i16;
                    a.morale = hv["mor"].as_i64().unwrap_or(3) as i8;
                    a.skills = SK_PRIMARY_MELEE;
                    a.hydrate_default_skill_slots();
                    b.actors[uid] = a;
                    b.occ_actor[ht as usize] = uid as i16;
                    b.n_actors += 1;
                    if hid_id >= 0 { ext_to_uid.push((hid_id, uid)); }
                }
            }

            let Some(target_eid) = v["eid"].as_i64() else { return out_v; };
            let Some(&(_, uid)) = ext_to_uid.iter().find(|&&(e, _)| e == target_eid) else { return out_v; };
            if !b.actors[uid].alive() { return out_v; }

            // Inferred pre-G90 records snapshot before the acting enemy's own turn-start stance expiration
            if v.get("source").and_then(|x| x.as_str()) != Some("g90_direct_s1") {
                b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
            }

            // Hydrate exact live acting enemy AP/Fat/Morale + `esk` weapon/skills!
            b.actors[uid].ap = v["ap0"].as_i64().unwrap_or(b.actors[uid].ap as i64) as i16;
            if b.actors[uid].ap_max < b.actors[uid].ap || b.actors[uid].ap_max <= 0 {
                b.actors[uid].ap_max = b.actors[uid].ap.max(9);
            }
            b.actors[uid].fat = v["fat0"].as_i64().unwrap_or(b.actors[uid].fat as i64) as i16;
            b.actors[uid].morale = v["mor0"].as_i64().unwrap_or(b.actors[uid].morale as i64) as i8;
            b.actors[uid].wait_spent = if v["fw"].as_i64().unwrap_or(0) != 0 { 1 } else { 0 };
            if let Some(esk) = v.get("esk") {
                if let Some(warr) = esk.get("w").and_then(|x| x.as_array()) {
                    if warr.len() >= 4 {
                        let wmin = warr[0].as_i64().unwrap_or(0) as i16;
                        let wmax = warr[1].as_i64().unwrap_or(0) as i16;
                        if wmax > 0 { b.actors[uid].dmg_min = wmin; b.actors[uid].dmg_max = wmax; }
                        let warm = warr[2].as_i64().unwrap_or(100) as f32 * 0.01;
                        let wdir = warr[3].as_i64().unwrap_or(25) as f32 * 0.01;
                        if warm > 0.05 { b.actors[uid].arm_mult = warm; }
                        if wdir > 0.0 && wdir <= 1.0 { b.actors[uid].dir_mult = wdir; }
                    }
                }
                if let Some(sarr) = esk.get("s").and_then(|x| x.as_array()) {
                    let converted: Vec<Value> = sarr.iter().filter_map(|it| {
                        let a = it.as_array()?;
                        if a.len() < 10 { return None; }
                        let fl = (if a[6].as_i64().unwrap_or(0) != 0 { 1 } else { 0 })
                            | (if a[7].as_i64().unwrap_or(0) != 0 { 2 } else { 0 })
                            | (if a[8].as_i64().unwrap_or(0) != 0 { 4 } else { 0 })
                            | (if a[9].as_i64().unwrap_or(0) != 0 { 8 } else { 0 });
                        Some(json!([a[0], a[1], a[2], a[3], a[4], a[5], fl]))
                    }).collect();
                    if !converted.is_empty() {
                        b.actors[uid].parse_live_skill_slots(&converted);
                        b.actors[uid].hydrate_default_skill_slots();
                        // Hydrate ranged/firearm/loaded flags strictly from turn-start `esk.s` (zero leakage from `acts`!)
                        let mut has_r_slot = false;
                        let mut r_usable = false;
                        let mut rel_usable = false;
                        let mut best_r_ap = 0i8;
                        let mut best_r_fat = 0i8;
                        let mut best_r_min = 0i8;
                        let mut best_r_max = 0i8;
                        let n_sl = (b.actors[uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS);
                        for si in 0..n_sl {
                            let sl = b.actors[uid].skill_slots[si];
                            let usable = (sl.flags & SSLOT_FL_USABLE) != 0;
                            match sl.ssid {
                                SSID_PRIMARY_RANGED | SSID_AIMED_SHOT => {
                                    has_r_slot = true;
                                    if usable { r_usable = true; }
                                    if sl.ssid == SSID_PRIMARY_RANGED && sl.max_r > best_r_max {
                                        best_r_ap = sl.ap_cost;
                                        best_r_fat = sl.fat_cost;
                                        best_r_min = sl.min_r;
                                        best_r_max = sl.max_r;
                                    }
                                }
                                SSID_FIRE_HANDGONNE => {
                                    has_r_slot = true;
                                    b.actors[uid].flags2 |= FL2_HAS_FIREARM;
                                    b.actors[uid].skills |= SK_FIRE_HANDGONNE;
                                    if usable { r_usable = true; }
                                }
                                SSID_RELOAD => {
                                    b.actors[uid].flags |= FL_IS_XBOW;
                                    if usable { rel_usable = true; }
                                }
                                SSID_RELOAD_HANDGONNE => {
                                    b.actors[uid].flags2 |= FL2_HAS_FIREARM;
                                    if usable { rel_usable = true; }
                                }
                                _ => {}
                            }
                        }
                        if has_r_slot {
                            b.actors[uid].flags |= FL_IS_RANGED;
                            if b.actors[uid].ammo == 0 && (r_usable || rel_usable) {
                                b.actors[uid].ammo = 12;
                            }
                            if best_r_max > b.actors[uid].pri_max_r {
                                b.actors[uid].pri_ap = best_r_ap.max(2);
                                b.actors[uid].pri_fat = best_r_fat;
                                b.actors[uid].pri_min_r = best_r_min.max(1);
                                b.actors[uid].pri_max_r = best_r_max;
                            }
                            if r_usable {
                                b.actors[uid].flags |= FL_IS_LOADED;
                            } else if rel_usable {
                                b.actors[uid].flags &= !FL_IS_LOADED;
                            }
                        }
                    }
                }
            }

            let (cands, nc) = generate_enemy_bc_cands(&b, uid);
            if nc < 2 { return out_v; }
            let camp = v["camp"].as_str().unwrap_or("");
            let fam = camp_str_to_fam(camp, infer_battle_enemy_family(&b, uid)) as u8;
            let fi_cnt = (fam as usize).min(EBC_NUM_FAMILIES - 1);
            fam_attempted[fi_cnt].fetch_add(1, Ordering::Relaxed);

            let fx = v["fx"].as_i64().unwrap_or(0) as i32;
            let fy = v["fy"].as_i64().unwrap_or(0) as i32;
            let ex = v["ex"].as_i64().unwrap_or(fx as i64) as i32;
            let ey = v["ey"].as_i64().unwrap_or(fy as i64) as i32;
            let waited = v["w"].as_i64().unwrap_or(0) != 0;
            let acts = v.get("acts").and_then(|x| x.as_array()).map(|a| a.as_slice()).unwrap_or(&[]);

            let Some(label_idx) = classify_live_turn_target(&b, uid, &cands[..nc], &ext_to_uid, fx, fy, ex, ey, waited, acts) else {
                return out_v;
            };
            fam_matched[fi_cnt].fetch_add(1, Ordering::Relaxed);
            let hand_idx = match_handwritten_to_cand(&b, uid, &cands[..nc]);
            let bid = v["bid"].as_str().unwrap_or("unknown");
            let bid_hash = hash_str_u32(bid);

            let ctx = EbcTurnCtx::build(&b, uid, Some(fam as usize));
            let mut act_types = [0u8; MAX_EBC_CANDS];
            let mut sub_ops = [0u8; MAX_EBC_CANDS];
            let mut feats = [[0.0f32; EBC_FEAT_DIM]; MAX_EBC_CANDS];
            for ci in 0..nc {
                act_types[ci] = cands[ci].act_type;
                sub_ops[ci] = cands[ci].sub_op;
                feats[ci] = extract_ebc_features_ctx_v5(&b, uid, &ctx, &cands[ci]);
            }
            out_v.push(Box::new(EbcSample {
                bid_hash,
                fam,
                n_cands: nc as u8,
                label_idx: label_idx as u8,
                hand_idx,
                act_types,
                sub_ops,
                feats,
            }));

            // Gen 87 Pillar 2: Emit 2nd-action remaining 4..5 AP Shieldwall sub-decision sample for shieldbearers!
            if b.actors[uid].has_shield() && (b.actors[uid].skills & SK_SHIELDWALL) != 0 && !waited {
                let first_act_atk = acts.first().and_then(|av| av["sid"].as_str()).map(|s| {
                    let ss = ssid_from_name(s);
                    ss == SSID_PRIMARY_MELEE || ss == SSID_SPLIT_SHIELD || ss == SSID_STUN
                }).unwrap_or(false);
                let did_second_sw = acts.iter().skip(1).any(|av| {
                    av["sid"].as_str().map(ssid_from_name) == Some(SSID_SHIELDWALL)
                });
                let did_second_atk = acts.iter().skip(1).any(|av| {
                    matches!(av["sid"].as_str().map(ssid_from_name), Some(SSID_PRIMARY_MELEE | SSID_SPLIT_SHIELD | SSID_STUN))
                });
                let first_ap = b.actors[uid].pri_ap.clamp(4, 5) as i16;
                let rem_ap = b.actors[uid].ap - first_ap;
                let end_t = if ex >= 0 && ex < width as i32 && ey >= 0 && ey < height as i32 {
                    (ex * height as i32 + ey) as i16
                } else {
                    b.actors[uid].tile
                };
                if first_act_atk && (4..=5).contains(&rem_ap) && end_t == b.actors[uid].tile {
                    let mut b2 = b.fast_clone(85_500 + li as u64);
                    b2.actors[uid].ap = rem_ap;
                    b2.actors[uid].used_skill = 1;
                    b2.actors[uid].fat = (b2.actors[uid].fat + b2.actors[uid].pri_fat as i16).min(b2.actors[uid].fat_max);
                    let (c2, nc2) = generate_enemy_bc_cands(&b2, uid);
                    if nc2 >= 2 && c2[..nc2].iter().any(|c| c.act_type == EACT_SHIELDWALL) {
                        let lbl2 = if did_second_sw {
                            c2[..nc2].iter().position(|c| c.act_type == EACT_SHIELDWALL)
                        } else if did_second_atk {
                            c2[..nc2].iter().position(|c| c.act_type == EACT_ATTACK_MELEE)
                        } else {
                            c2[..nc2].iter().position(|c| c.act_type == EACT_WAIT_OR_PASS)
                        };
                        if let Some(l2) = lbl2 {
                            let h2 = match_handwritten_to_cand(&b2, uid, &c2[..nc2]);
                            let ctx2 = EbcTurnCtx::build(&b2, uid, Some(fam as usize));
                            let mut at2 = [0u8; MAX_EBC_CANDS];
                            let mut so2 = [0u8; MAX_EBC_CANDS];
                            let mut ft2 = [[0.0f32; EBC_FEAT_DIM]; MAX_EBC_CANDS];
                            for ci in 0..nc2 {
                                at2[ci] = c2[ci].act_type;
                                so2[ci] = c2[ci].sub_op;
                                ft2[ci] = extract_ebc_features_ctx_v5(&b2, uid, &ctx2, &c2[ci]);
                            }
                            out_v.push(Box::new(EbcSample {
                                bid_hash,
                                fam,
                                n_cands: nc2 as u8,
                                label_idx: l2 as u8,
                                hand_idx: h2,
                                act_types: at2,
                                sub_ops: so2,
                                feats: ft2,
                            }));
                        }
                    }
                }
            }
            out_v
        })
        .collect());

    write_ebc_dataset_bin(&samples, out_bin_path)?;

    let mut fam_tot = [0usize; EBC_NUM_FAMILIES];
    let mut fam_hand_ok = [0usize; EBC_NUM_FAMILIES];
    let mut tot_hand_ok = 0usize;
    let mut tot_att = 0usize;
    let mut tot_mat = 0usize;
    for s in &samples {
        let fi = (s.fam as usize).min(EBC_NUM_FAMILIES - 1);
        fam_tot[fi] += 1;
        if s.hand_idx == s.label_idx {
            fam_hand_ok[fi] += 1;
            tot_hand_ok += 1;
        }
    }
    let fam_names = EBC_FAM_NAMES;
    let mut by_fam = serde_json::Map::new();
    for fi in 0..EBC_NUM_FAMILIES {
        let att = fam_attempted[fi].load(Ordering::Relaxed) as usize;
        let mat = fam_matched[fi].load(Ordering::Relaxed) as usize;
        tot_att += att;
        tot_mat += mat;
        let mr = if att > 0 { 100.0 * (mat as f64) / (att as f64) } else { 0.0 };
        let acc = if fam_tot[fi] > 0 { 100.0 * (fam_hand_ok[fi] as f64) / (fam_tot[fi] as f64) } else { 0.0 };
        by_fam.insert(fam_names[fi].to_string(), json!({
            "n": fam_tot[fi],
            "attempted": att,
            "matched": mat,
            "match_rate_pct": (mr * 100.0).round() / 100.0,
            "hand_top1_pct": (acc * 100.0).round() / 100.0,
        }));
    }
    let hand_pct = if !samples.is_empty() { 100.0 * (tot_hand_ok as f64) / (samples.len() as f64) } else { 0.0 };
    let match_pct = if tot_att > 0 { 100.0 * (tot_mat as f64) / (tot_att as f64) } else { 0.0 };
    Ok(json!({
        "total_lines": total_lines,
        "attempted_turns": tot_att,
        "matched_turns": tot_mat,
        "turn_match_rate_pct": (match_pct * 100.0).round() / 100.0,
        "extracted_samples": samples.len(),
        "handwritten_top1_pct": (hand_pct * 100.0).round() / 100.0,
        "by_family": by_fam,
    })
    .to_string())
}

/// Generate `50k-100k` pretraining enemy decision samples across all 6 enemy families from procedural battles.
pub fn extract_ebc_pretrain_from_procgen(n_battles: usize, seed_base: u64, out_bin_path: &str) -> Result<String, String> {
    let fams: [u8; 7] = [0, 1, 2, 3, 4, 8, 10]; // Nomads, Ancient, Nobles, Orcs, Necro, Southern, Heavy Orcs/Beasts
    let pool = rayon::ThreadPoolBuilder::new()
        .stack_size(16 * 1024 * 1024)
        .build()
        .map_err(|e| format!("rayon pool: {e}"))?;
    let samples: Vec<Box<EbcSample>> = pool.install(|| (0..n_battles)
        .into_par_iter()
        .flat_map(|bi| {
            let seed = seed_base + bi as u64 * 17 + 1;
            let ef = fams[bi % fams.len()];
            let tier = ((bi / 7) % 3) as u8;
            let p_style = ((bi / 21) % 5) as u8;
            let mut b = generate_procedural_battle(seed, tier, p_style, ef);
            let bid_hash = ((seed ^ 0xA1B2_C3D4) as u32).max(1);
            let mut out = Vec::with_capacity(140);
            while b.round < 18 {
                let (ended, _) = is_battle_over(&b);
                if ended { break; }
                start_new_round(&mut b);
                while let Some(u16_id) = b.pop_tq() {
                    let (e2, _) = is_battle_over(&b);
                    if e2 { break; }
                    let uid = u16_id as usize;
                    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].is_turn_done != 0 { continue; }
                    if b.actors[uid].wait_spent == 0 && !on_actor_turn_start(&mut b, uid) { continue; }
                    if b.actors[uid].side == 1 && b.actors[uid].ap >= 4 {
                        let (cands, nc) = generate_enemy_bc_cands(&b, uid);
                        if nc >= 2 {
                            let teacher_idx = match_handwritten_to_cand(&b, uid, &cands[..nc]);
                            let fam = infer_battle_enemy_family(&b, uid) as u8;
                            let ctx = EbcTurnCtx::build(&b, uid, Some(fam as usize));
                            let mut act_types = [0u8; MAX_EBC_CANDS];
                            let mut sub_ops = [0u8; MAX_EBC_CANDS];
                            let mut feats = [[0.0f32; EBC_FEAT_DIM]; MAX_EBC_CANDS];
                            for ci in 0..nc {
                                act_types[ci] = cands[ci].act_type;
                                sub_ops[ci] = cands[ci].sub_op;
                                feats[ci] = extract_ebc_features_ctx_v5(&b, uid, &ctx, &cands[ci]);
                            }
                            out.push(Box::new(EbcSample {
                                bid_hash,
                                fam,
                                n_cands: nc as u8,
                                label_idx: teacher_idx,
                                hand_idx: teacher_idx,
                                act_types,
                                sub_ops,
                                feats,
                            }));
                        }
                    }
                    let rg = if b.actors[uid].side == 0 { REGIME_DEFAULT } else { REGIME_ENEMY_AGGRO };
                    let mut safety = 0;
                    let mut did_wait = false;
                    while b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 && b.actors[uid].can_continue_turn() && safety < 8 {
                        safety += 1;
                        match step_actor_regime(&mut b, uid, rg) {
                            2 => { wait_actor_turn(&mut b, uid); did_wait = true; break; }
                            0 => { b.actors[uid].is_turn_done = 1; break; }
                            _ => {}
                        }
                    }
                    if !did_wait && b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 {
                        b.actors[uid].is_turn_done = 1;
                    }
                    if b.actors[uid].alive() && b.actors[uid].is_turn_done != 0 {
                        on_actor_turn_end(&mut b, uid);
                    }
                }
            }
            out
        })
        .collect());

    write_ebc_dataset_bin(&samples, out_bin_path)?;
    Ok(json!({"n_battles": n_battles, "extracted_samples": samples.len()}).to_string())
}

/// Measure exact single-core Rust playout throughput: Pure Aggro vs 80% Enemy BC + 20% Aggro (gate: degradation < 15%).
/// Uses 1 warmup pass + 5 interleaved paired passes and reports the median pair to eliminate cold-start/OS clock jitter.
pub fn bench_ebc_single_core_throughput(n_battles: usize, seed_base: u64) -> String {
    let fams: [u8; 6] = [0, 1, 2, 3, 4, 8];
    let states: Vec<FlatBattleState> = (0..n_battles)
        .map(|i| generate_procedural_battle(seed_base + i as u64 * 31, (i % 3) as u8, (i % 4) as u8, fams[i % 6]))
        .collect();

    let run_pass = |enemy_regime: u8| -> (f64, u64) {
        let t0 = std::time::Instant::now();
        let mut sum_r = 0u64;
        for (i, st) in states.iter().enumerate() {
            let mut b = st.fast_clone(seed_base + 1000 + i as u64);
            let (_, _, r) = playout_battle(&mut b, REGIME_DEFAULT, enemy_regime, 24, seed_base + 1000 + i as u64);
            sum_r += r as u64;
        }
        (t0.elapsed().as_secs_f64() * 1000.0, sum_r)
    };

    // Warmup both code paths so caches and CPU boost state settle before timing
    let _ = run_pass(REGIME_ENEMY_AGGRO_PURE);
    let _ = run_pass(REGIME_ENEMY_BC);

    // 9 interleaved paired passes (alternating order eliminates directional bias).
    // Filter to the 3 pairs with lowest total elapsed time (`ms_p + ms_b`) to reject OS thread preemption spikes
    // under parallel `cargo test`, then take the median `degradation_pct` of those 3 cleanest pairs.
    let mut samples: Vec<(f64, f64, f64, u64, u64)> = Vec::with_capacity(9);
    for rep in 0..9usize {
        let ((ms_p, rp), (ms_b, rb)) = if rep % 2 == 0 {
            (run_pass(REGIME_ENEMY_AGGRO_PURE), run_pass(REGIME_ENEMY_BC))
        } else {
            let b_res = run_pass(REGIME_ENEMY_BC);
            let p_res = run_pass(REGIME_ENEMY_AGGRO_PURE);
            (p_res, b_res)
        };
        let mpr_p = ms_p / rp.max(1) as f64;
        let mpr_b = ms_b / rb.max(1) as f64;
        let deg = (mpr_b / mpr_p.max(1e-6) - 1.0) * 100.0;
        samples.push((deg, ms_p, ms_b, rp, rb));
    }
    samples.sort_by(|a, b| (a.1 + a.2).partial_cmp(&(b.1 + b.2)).unwrap_or(std::cmp::Ordering::Equal));
    let cleanest = &mut samples[..3];
    cleanest.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
    let (deg_pct, ms_pure, ms_bc, sum_r_pure, sum_r_bc) = cleanest[1];

    // Also micro-benchmark pure MLP score_cand latency over 100,000 candidates
    let model = get_enemy_bc_model().unwrap_or_else(|| Arc::new(EnemyBcModel::default()));
    let feat = [0.25f32; EBC_FEAT_DIM];
    let tm = std::time::Instant::now();
    let mut acc = 0.0f32;
    for k in 0..100_000usize {
        acc += model.score_cand_v5(k % EBC_NUM_FAMILIES, k % EBC_NUM_ACT_TYPES, k % EBC5_NUM_SUB_OPS, &feat);
    }
    let ns_per_cand = tm.elapsed().as_nanos() as f64 / 100_000.0;
    let ms_per_round_pure = ms_pure / sum_r_pure.max(1) as f64;
    let ms_per_round_bc = ms_bc / sum_r_bc.max(1) as f64;

    json!({
        "n_battles": n_battles,
        "ms_pure": (ms_pure * 100.0).round() / 100.0,
        "ms_bc": (ms_bc * 100.0).round() / 100.0,
        "rounds_pure": sum_r_pure,
        "rounds_bc": sum_r_bc,
        "ms_per_round_pure": (ms_per_round_pure * 1000.0).round() / 1000.0,
        "ms_per_round_bc": (ms_per_round_bc * 1000.0).round() / 1000.0,
        "degradation_pct": (deg_pct * 100.0).round() / 100.0,
        "ns_per_cand": (ns_per_cand * 10.0).round() / 10.0,
        "sink": acc,
        "ebc_loaded": get_enemy_bc_model().is_some(),
    })
    .to_string()
}
