//! Standalone native Windows/Linux Gen 81 Plan B HTTP/1.1 Coprocessor (`plan_b_server`).
//!
//! Zero Python / Rust / PyTorch runtime dependency for players:
//!   - Embeds the exact Battle Brothers + Reforged 0.9.3 + Pale Sovereign Rust Belief-State IS-MCTS
//!     engine (`leaf_mode=5 / H=8`, `puct_max_depth=6`, `use_internal_nn_priors=true`) and Gen 81
//!     `~4.15M` 1B True Afterstate ONNX + G79I DeepSets head (`gen81_afterstate_4m.onnx` + `.bin`).
//!   - Auto-selects the fastest available ONNX Runtime execution provider:
//!     NVIDIA TensorRT FP16 -> NVIDIA CUDA EP -> bundled CPUExecutionProvider (zero-install fallback).
//!   - 1:1 HTTP/1.1 protocol and decision-gating parity with `tools/headless_bb/rollout_server.py`.
#![recursion_limit = "256"]

use headless_bb_rs::enemy_bc;
use headless_bb_rs::ort_eval;
use headless_bb_rs::search::{eval_afterstate_single_node, ismcts_search, load_afterstate_head_file};
use headless_bb_rs::state::parse_live_public_json;
use serde_json::{json, Value};
use std::collections::HashSet;
use std::fs::{self, OpenOptions};
use std::io::{BufRead, BufReader, BufWriter, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{self, SyncSender};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

const ALL_REGIMES: [&str; 4] = [
    "R0_gen75_default",
    "R1_cover_screen",
    "R2_aggressive_hvt",
    "R3_counter_control",
];

const PALE_JSON_KEYS: [&str; 14] = [
    "canCE",
    "canRaise",
    "canBgpRaise",
    "canSumS",
    "canSumZ",
    "canCurse",
    "canWeaken",
    "canInf",
    "canPoss",
    "canReforge",
    "canSChain",
    "canSBind",
    "canCShot",
    "canSStrike",
];

const DEFAULT_LEAF_MODE: u8 = 4;
const DEFAULT_LEAF_BLEND_W: f32 = 0.25;
const DEFAULT_LEAF_HORIZON: u16 = 5;
const DEFAULT_PUCT_MAX_DEPTH: u8 = 6;
const DEFAULT_LIVE_PUCT_MAX_DEPTH: u8 = 8;
const DEFAULT_ENABLE_ENEMY_MIN_NODES: bool = true;
const DEFAULT_USE_INTERNAL_NN_PRIORS: bool = true;
const DEFAULT_NON_PALE_MACRO_MODE: &str = "off";
const DEFAULT_ATOMIC_ACCEPT_MARGIN: f64 = 7.6;
const DEFAULT_PURE_PLAN_B_MODE: bool = false;
const DEFAULT_PURE_PLAN_B_TIE_EPS: f64 = 0.35;
const DEFAULT_USE_U_PVE: bool = false;
const DEFAULT_MAX_CANDS: i64 = 32;
const DEFAULT_CRITICAL_BUDGET_MS: i64 = 780;
const DEFAULT_MENTOR_K_MULT: f64 = 1.65;
const DEFAULT_ENEMY_AGGRO_MODE: u8 = 0;

struct ServerState {
    engine_tag: String,
    ep_name: String,
    ranker_ready: bool,
    enemy_bc_loaded: bool,
    plan_b_lock: Mutex<()>,
    req_count: AtomicU64,
    shutdown: AtomicBool,
    telemetry_tx: Option<SyncSender<String>>,
    live_diff_tx: Option<SyncSender<String>>,
}

fn atomic_kind_name(kind: u8) -> &'static str {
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
        _ => "base",
    }
}

fn val_i64(v: &Value, key: &str, default: i64) -> i64 {
    match v.get(key) {
        Some(Value::Number(n)) => n
            .as_i64()
            .or_else(|| n.as_f64().map(|f| f as i64))
            .unwrap_or(default),
        Some(Value::Bool(b)) => if *b { 1 } else { 0 },
        _ => default,
    }
}

fn val_f64(v: &Value, key: &str, default: f64) -> f64 {
    match v.get(key) {
        Some(Value::Number(n)) => n.as_f64().unwrap_or(default),
        _ => default,
    }
}

fn val_bool(v: &Value, key: &str, default: bool) -> bool {
    match v.get(key) {
        Some(Value::Bool(b)) => *b,
        Some(Value::Number(n)) => n.as_i64().unwrap_or(0) != 0,
        _ => default,
    }
}

fn is_pale_actor_json(a: &Value) -> bool {
    PALE_JSON_KEYS.iter().any(|k| val_bool(a, k, false))
}

fn is_pale_company_json(oath_v: i64, actors: &[Value]) -> bool {
    if oath_v > 0 {
        return true;
    }
    actors
        .iter()
        .any(|a| val_i64(a, "side", 1) == 0 && is_pale_actor_json(a))
}

fn round_dec(v: f64, places: i32) -> f64 {
    let m = 10f64.powi(places);
    (v * m).round() / m
}

/// Normalize live compact payload (`actors` or legacy `compact_state.units`) into Rust public JSON.
fn normalize_live_json(payload: &Value) -> (String, usize, Vec<Value>, i64, i64) {
    if let Some(Value::Array(actors_arr)) = payload.get("actors") {
        let root_id = val_i64(payload, "rootId", val_i64(payload, "actor_id", -1));
        let raw_ruid = val_i64(payload, "rootUid", -1);
        let root_uid = if raw_ruid >= 0 && (raw_ruid as usize) < actors_arr.len() {
            raw_ruid as usize
        } else {
            actors_arr
                .iter()
                .position(|a| val_i64(a, "id", -2) == root_id)
                .unwrap_or(0)
        };
        let w = val_i64(payload, "w", 32);
        let h = val_i64(payload, "h", 32);
        let mut live_obj = json!({
            "w": w,
            "h": h,
            "round": val_i64(payload, "round", 1),
            "night": val_bool(payload, "night", false),
            "oath": val_i64(payload, "oath", 0),
            "freeSkel": val_i64(payload, "freeSkel", 0),
            "freeZomb": val_i64(payload, "freeZomb", 0),
            "lichDep": val_bool(payload, "lichDep", false),
            "g82Living": val_bool(payload, "g82Living", false),
            "rootId": root_id,
            "tiles": payload.get("tiles").cloned().unwrap_or_else(|| json!([])),
            "actors": actors_arr,
        });
        if let Some(cp) = payload.get("cPool").and_then(|x| x.as_i64()) {
            live_obj["cPool"] = json!(cp);
        } else if let Some(cp2) = payload.get("corpsePool").and_then(|x| x.as_i64()) {
            live_obj["cPool"] = json!(cp2);
        }
        if let Some(csr) = payload.get("csRem").and_then(|x| x.as_i64()) {
            live_obj["csRem"] = json!(csr);
        }
        if let Some(gt) = payload.get("g83Tac").and_then(|x| x.as_i64()) {
            live_obj["g83Tac"] = json!(gt);
        }
        if let Some(tq) = payload.get("tq") {
            live_obj["tq"] = tq.clone();
        }
        if let Some(tqp) = payload.get("tqPart") {
            live_obj["tqPart"] = tqp.clone();
        }
        if let Some(ism) = payload.get("is_mirror") {
            live_obj["is_mirror"] = ism.clone();
        }
        if let Some(corpses) = payload.get("corpses") {
            live_obj["corpses"] = corpses.clone();
        }
        if let Some(upve) = payload.get("useUPve").or_else(|| payload.get("use_u_pve")) {
            live_obj["useUPve"] = upve.clone();
        } else {
            let ism_b = val_bool(payload, "is_mirror", false);
            live_obj["useUPve"] = json!(DEFAULT_USE_U_PVE && !ism_b);
        }
        if let Some(mc) = payload.get("maxCands").or_else(|| payload.get("max_cands")) {
            live_obj["maxCands"] = mc.clone();
        } else {
            live_obj["maxCands"] = json!(DEFAULT_MAX_CANDS);
        }
        if let Some(sf) = payload.get("squadFocusId") {
            live_obj["squadFocusId"] = sf.clone();
        }
        if let Some(sl) = payload.get("squadLine") {
            live_obj["squadLine"] = sl.clone();
        }
        if let Some(cb) = payload.get("criticalBudgetMs").or_else(|| payload.get("critical_budget_ms")) {
            live_obj["criticalBudgetMs"] = cb.clone();
        }
        return (live_obj.to_string(), root_uid, actors_arr.clone(), w, h);
    }

    let cs = payload.get("compact_state").unwrap_or(payload);
    let units = cs
        .get("units")
        .or_else(|| payload.get("units"))
        .and_then(|v| v.as_array())
        .cloned()
        .unwrap_or_default();
    let actor_ext_id = val_i64(payload, "actor_id", val_i64(cs, "rootId", -1));
    let mut actors = Vec::with_capacity(units.len());
    let mut root_uid = 0usize;
    for (idx, u) in units.iter().enumerate() {
        let uid_val = val_i64(u, "id", val_i64(u, "uid", idx as i64));
        if uid_val == actor_ext_id {
            root_uid = idx;
        }
        let has_in_arr = |arr_key: &str, needle: &str| -> bool {
            u.get(arr_key)
                .and_then(|v| v.as_array())
                .map(|arr| arr.iter().any(|x| x.as_str() == Some(needle)))
                .unwrap_or(false)
        };
        let is_2h = val_bool(u, "is_2h", val_bool(u, "is2H", false));
        let is_rng = val_bool(u, "is_ranged", val_bool(u, "isRng", false));
        let hp = val_i64(u, "hp", 80);
        let b_arm = val_i64(u, "body_arm", val_i64(u, "bArm", 120));
        let h_arm = val_i64(u, "head_arm", val_i64(u, "hArm", 100));
        actors.push(json!({
            "id": uid_val,
            "side": val_i64(u, "side", 0),
            "x": val_i64(u, "x", 10),
            "y": val_i64(u, "y", 10),
            "hp": hp,
            "hpMax": val_i64(u, "hp_max", val_i64(u, "hpMax", hp)),
            "bArm": b_arm,
            "bArmMax": val_i64(u, "bArmMax", b_arm),
            "hArm": h_arm,
            "hArmMax": val_i64(u, "hArmMax", h_arm),
            "fat": val_i64(u, "fat", 0),
            "fatMax": val_i64(u, "fat_max", val_i64(u, "fatMax", 100)),
            "ap": val_i64(u, "ap", 9),
            "apMax": val_i64(u, "ap_max", val_i64(u, "apMax", 9)),
            "msk": val_i64(u, "msk", 70),
            "rsk": val_i64(u, "rsk", 45),
            "mdef": val_i64(u, "mdef", 15),
            "rdef": val_i64(u, "rdef", 10),
            "init": val_i64(u, "init", 100),
            "dMin": val_i64(u, "dmg_min", val_i64(u, "dMin", 40)),
            "dMax": val_i64(u, "dmg_max", val_i64(u, "dMax", 65)),
            "mor": val_i64(u, "morale", val_i64(u, "mor", 3)),
            "pAp": val_i64(u, "pri_ap", val_i64(u, "pAp", if is_2h { 6 } else { 4 })),
            "pMaxR": val_i64(u, "reach", val_i64(u, "pMaxR", if is_rng { 6 } else { 1 })),
            "tm": val_i64(u, "tm", 0),
            "us": val_i64(u, "us", 0),
            "ws": val_i64(u, "ws", 0),
            "bs": val_i64(u, "bs", 0),
            "qhs": val_i64(u, "qhs", 0),
            "is2H": is_2h,
            "isRng": is_rng,
            "hasSh": val_bool(u, "has_shield", val_bool(u, "hasSh", false)),
            "isUd": val_bool(u, "isUd", has_in_arr("flags", "undead")),
            "isChief": val_bool(u, "isChief", has_in_arr("flags", "isChief")),
            "isHvt": val_bool(u, "isHvt", false),
            "canRec": val_bool(u, "canRec", has_in_arr("perks", "perk.recover")),
            "canInd": val_bool(u, "canInd", has_in_arr("perks", "perk.indomitable")),
            "canAdr": val_bool(u, "canAdr", has_in_arr("perks", "perk.adrenaline")),
            "canNet": val_bool(u, "canNet", false),
            "canStun": val_bool(u, "canStun", false),
            "canDis": val_bool(u, "canDis", false),
            "hasBF": val_bool(u, "hasBF", has_in_arr("perks", "perk.battle_forged")),
            "hasNim": val_bool(u, "hasNim", has_in_arr("perks", "perk.nimble")),
            "hasQH": val_bool(u, "hasQH", has_in_arr("perks", "perk.quick_hands")),
            "isRoot": val_bool(u, "isRoot", has_in_arr("effects", "effects.net")),
            "isStun": val_bool(u, "isStun", has_in_arr("effects", "effects.stunned")),
            "isSW": val_bool(u, "isSW", has_in_arr("effects", "effects.shieldwall")),
        }));
    }
    let w = val_i64(cs, "w", 28);
    let h = val_i64(cs, "h", 24);
    let mut live_obj = json!({
        "w": w,
        "h": h,
        "round": val_i64(payload, "round", val_i64(cs, "round", 1)),
        "night": val_bool(payload, "night", val_bool(cs, "night", false)),
        "oath": val_i64(cs, "oath", 0),
        "rootId": actor_ext_id,
        "tiles": cs.get("tiles_sparse").or_else(|| cs.get("tiles")).cloned().unwrap_or_else(|| json!([])),
        "actors": actors,
    });
    if let Some(cp) = payload.get("cPool").or_else(|| cs.get("cPool")).or_else(|| payload.get("corpsePool")).or_else(|| cs.get("corpsePool")).and_then(|x| x.as_i64()) {
        live_obj["cPool"] = json!(cp);
    }
    if let Some(csr) = payload.get("csRem").or_else(|| cs.get("csRem")).and_then(|x| x.as_i64()) {
        live_obj["csRem"] = json!(csr);
    }
    if let Some(tq) = payload.get("tq").or_else(|| cs.get("tq")).filter(|x| x.is_array()) {
        live_obj["tq"] = tq.clone();
    }
    if let Some(tp) = payload.get("tqPart").or_else(|| cs.get("tqPart")).and_then(|x| x.as_bool()) {
        live_obj["tqPart"] = json!(tp);
    }
    if let Some(im) = payload.get("is_mirror").or_else(|| cs.get("is_mirror")).and_then(|x| x.as_bool()) {
        live_obj["is_mirror"] = json!(im);
    }
    (live_obj.to_string(), root_uid, actors, w, h)
}

/// 1:1 port of `tools/headless_bb/rollout_server.py::evaluate_plan_b_rust_gpu`.
fn evaluate_plan_b_gen81(payload: &Value, default_budget_ms: i64, st: &ServerState) -> Value {
    let t0 = Instant::now();
    let mut budget_ms = val_i64(payload, "budget_ms", default_budget_ms).clamp(15, 780);
    let n_beliefs = val_i64(payload, "n_beliefs", 16).clamp(2, 16) as usize;
    let mode_macro = val_bool(payload, "mode_macro", false);
    let fallback_regime = val_i64(payload, "fallback_regime", 0).clamp(0, 3) as usize;
    let rng_seed = (val_i64(payload, "crn_seed", val_i64(payload, "rng_seed", 79001)) & 0x7FFF_FFFF) as u64;
    let pure_plan_b_mode = val_bool(payload, "pure_plan_b_mode", DEFAULT_PURE_PLAN_B_MODE);
    let tie_eps = val_f64(payload, "tie_eps", DEFAULT_PURE_PLAN_B_TIE_EPS);

    let raw_margin = val_f64(
        payload,
        "accept_margin",
        if mode_macro { 8.0 } else { DEFAULT_ATOMIC_ACCEPT_MARGIN },
    );
    let accept_margin = if !mode_macro && ((raw_margin - 14.0).abs() < 1e-3 || (raw_margin - 9.0).abs() < 1e-3) {
        raw_margin.min(DEFAULT_ATOMIC_ACCEPT_MARGIN)
    } else {
        raw_margin
    };

    let cs_ref = payload.get("compact_state").unwrap_or(payload);
    let cur_round = val_i64(payload, "round", val_i64(cs_ref, "round", 1));
    let default_macro = if std::env::var("BB_FORCE_GEN82").map(|s| s.trim() == "1").unwrap_or(false) {
        DEFAULT_NON_PALE_MACRO_MODE
    } else {
        "strict_lcb"
    };
    let non_pale_macro_mode = payload
        .get("non_pale_macro_mode")
        .and_then(|v| v.as_str())
        .unwrap_or(default_macro);

    if mode_macro && cur_round > 2 {
        let elapsed_ms = round_dec(t0.elapsed().as_secs_f64() * 1000.0, 2);
        return json!({
            "ok": true,
            "engine": st.engine_tag,
            "mode_macro": true,
            "active_regime": ALL_REGIMES[fallback_regime],
            "regime_idx": fallback_regime,
            "switched": false,
            "override_active": false,
            "action_kind": "base",
            "best_idx": fallback_regime,
            "best_kind": 0,
            "best_target_uid": -1,
            "target_ext_id": -1,
            "best_dest_tile": -1,
            "dest_x": -1,
            "dest_y": -1,
            "max_depth": 0,
            "gap": 0.0,
            "scores": [0.0, 0.0, 0.0, 0.0],
            "cand_q": [0.0, 0.0, 0.0, 0.0],
            "cand_visits": [0, 0, 0, 0],
            "nn_probs": Value::Null,
            "nn_value": 0.0,
            "nn_ms": 0.0,
            "total_sims": 0,
            "payload_bytes": 0,
            "elapsed_ms": elapsed_ms,
        });
    }

    let (live_json, root_uid, actors_list, map_w, map_h) = normalize_live_json(payload);
    let payload_bytes = live_json.len();
    let oath_v = val_i64(payload, "oath", val_i64(cs_ref, "oath", 0));
    let is_pale_co = is_pale_company_json(oath_v, &actors_list);
    let is_mir_req = val_bool(payload, "is_mirror", val_bool(cs_ref, "is_mirror", false));

    if mode_macro && (is_mir_req || (!is_pale_co && non_pale_macro_mode == "off")) {
        let elapsed_ms = round_dec(t0.elapsed().as_secs_f64() * 1000.0, 2);
        return json!({
            "ok": true,
            "engine": st.engine_tag,
            "mode_macro": true,
            "active_regime": ALL_REGIMES[fallback_regime],
            "regime_idx": fallback_regime,
            "switched": false,
            "override_active": false,
            "action_kind": "base",
            "best_idx": fallback_regime,
            "best_kind": 0,
            "best_target_uid": -1,
            "target_ext_id": -1,
            "best_dest_tile": -1,
            "dest_x": -1,
            "dest_y": -1,
            "max_depth": 0,
            "gap": 0.0,
            "scores": [0.0, 0.0, 0.0, 0.0],
            "cand_q": [0.0, 0.0, 0.0, 0.0],
            "cand_visits": [0, 0, 0, 0],
            "nn_probs": Value::Null,
            "nn_value": 0.0,
            "nn_ms": 0.0,
            "total_sims": 0,
            "payload_bytes": payload_bytes,
            "elapsed_ms": elapsed_ms,
        });
    }

    let (mut state, parsed_ruid) = match parse_live_public_json(&live_json, rng_seed) {
        Ok(parsed) => parsed,
        Err(e) => return json!({"ok": false, "error": format!("parse_live_public_json: {e}")}),
    };
    if !mode_macro && state.critical_budget_ms == 0 && budget_ms >= 480 {
        let req_crit = val_i64(payload, "critical_budget_ms", val_i64(payload, "criticalBudgetMs", DEFAULT_CRITICAL_BUDGET_MS));
        if req_crit > budget_ms {
            state.critical_budget_ms = req_crit.clamp(0, 820) as u16;
        }
    }
    let use_ruid = if root_uid < state.n_actors && live_json.contains("\"tiles\":[") && live_json.contains("\"map\"") {
        root_uid
    } else if root_uid > 0 && root_uid < state.n_actors {
        root_uid
    } else {
        parsed_ruid
    };

    // Dynamic budget scaling (matches rollout_server.py)
    if !mode_macro && budget_ms >= 220 {
        let n_vis_foes = actors_list
            .iter()
            .filter(|a| val_i64(a, "side", 0) == 1)
            .count();
        let root_a = actors_list.get(root_uid);
        let r_hp_pct = root_a
            .map(|ra| val_f64(ra, "hp", 100.0) / val_f64(ra, "hpMax", 100.0).max(1.0))
            .unwrap_or(1.0);
        let is_chief_or_crisis = root_a.map(is_pale_actor_json).unwrap_or(false) || r_hp_pct <= 0.55;
        if !is_chief_or_crisis {
            if n_vis_foes <= 4 {
                budget_ms = budget_ms.min(180);
            } else if n_vis_foes <= 7 {
                budget_ms = budget_ms.min(280);
            }
        }
    }

    let leaf_m = val_i64(payload, "leaf_mode", DEFAULT_LEAF_MODE as i64) as u8;
    let leaf_w = val_f64(payload, "leaf_blend_w", DEFAULT_LEAF_BLEND_W as f64) as f32;
    let leaf_h = val_i64(payload, "leaf_horizon", DEFAULT_LEAF_HORIZON as i64) as u16;
    let default_d = if budget_ms >= 220 { DEFAULT_LIVE_PUCT_MAX_DEPTH } else { DEFAULT_PUCT_MAX_DEPTH };
    let puct_d = val_i64(payload, "puct_max_depth", default_d as i64) as u8;
    let use_int_nn = val_bool(payload, "use_internal_nn_priors", DEFAULT_USE_INTERNAL_NN_PRIORS);
    let en_min = val_bool(payload, "enable_enemy_min_nodes", DEFAULT_ENABLE_ENEMY_MIN_NODES);
    let en_aggro = val_i64(payload, "enemy_aggro_mode", DEFAULT_ENEMY_AGGRO_MODE as i64) as u8;

    // Root True Afterstate neural prior: shared directly inside `ismcts_search` when `use_int_nn` is enabled!
    let mut nn_probs: Option<Vec<f32>> = None;
    let mut nn_val: f64 = 0.0;
    let mut nn_ms: f64 = 0.0;
    if st.ranker_ready && !use_int_nn {
        let t_nn = Instant::now();
        if let Ok((_logits, probs, v_pre, _vp, _ap, _cands, _nent)) =
            eval_afterstate_single_node(&state, use_ruid, fallback_regime as u8, mode_macro, 1.15)
        {
            nn_probs = Some(probs);
            nn_val = v_pre as f64;
            nn_ms = t_nn.elapsed().as_secs_f64() * 1000.0;
        }
    }
    let rem_budget = ((budget_ms as f64 - nn_ms) as i64).clamp(15, 740) as u64;

    let res = ismcts_search(
        &state,
        use_ruid,
        rem_budget,
        n_beliefs,
        nn_probs.as_deref(),
        fallback_regime as u8,
        rng_seed,
        mode_macro,
        leaf_w,
        leaf_h,
        puct_d,
        leaf_m,
        use_int_nn,
        en_min,
        0,
        en_aggro,
    );
    if nn_probs.is_none() && res.root_priors.is_some() {
        nn_probs = res.root_priors.clone();
        nn_val = res.root_v_pre as f64;
        nn_ms = res.root_nn_ms;
    }

    let mut best_idx = res.best_idx;
    let mut best_kind = res.best_cand.kind;
    let mut best_target_uid = res.best_cand.target_uid as i64;
    let mut best_dest_tile = res.best_cand.dest_tile as i64;

    let cand_q: Vec<f64> = res.cand_q.iter().map(|&x| x as f64).collect();
    let cand_diff: Vec<f64> = res.cand_diff.iter().map(|&x| x as f64).collect();
    let cand_se: Vec<f64> = res.cand_se.iter().map(|&x| x as f64).collect();
    let cand_visits: &[u32] = &res.cand_visits;

    let n_vis_ranged = actors_list
        .iter()
        .filter(|a| val_i64(a, "side", 0) == 1 && val_bool(a, "isRng", false))
        .count();
    let n_vis_beasts = actors_list
        .iter()
        .filter(|a| {
            val_i64(a, "side", 0) == 1
                && (val_bool(a, "isBeast", false) || val_bool(a, "isUnhold", false))
        })
        .count();
    let n_my_shields = actors_list
        .iter()
        .filter(|a| {
            val_i64(a, "side", 1) == 0
                && val_bool(a, "hasSh", false)
                && !val_bool(a, "isSum", false)
        })
        .count();
    let heavy_beast_rush = n_vis_beasts >= 4 && n_vis_ranged == 0 && n_my_shields >= 2;

    let mut regime_idx = fallback_regime;
    let mut active_regime = ALL_REGIMES[regime_idx];
    let mut switched = false;
    let mut override_active = false;
    let mut gap = 0.0f64;
    let mut combined = cand_diff.clone();

    if mode_macro && cand_diff.len() == 4 && cur_round <= 2 {
        let mut best_blend = fallback_regime;
        let mut best_eff = -1e9f64;
        for i in 0..4 {
            if i == fallback_regime {
                continue;
            }
            if is_pale_co {
                if i == 2 || i == 3 {
                    continue;
                }
                if i == 0 && fallback_regime != 0 {
                    let lcb_0 = cand_diff[0] - 0.90 * cand_se[0];
                    if lcb_0 >= 2.0 && lcb_0 > best_eff {
                        best_eff = lcb_0;
                        best_blend = 0;
                    }
                    continue;
                }
                if i == 1 {
                    if n_vis_ranged >= 2 {
                        let lcb_1 = cand_diff[1] - 0.90 * cand_se[1];
                        if lcb_1 <= 0.0 {
                            continue;
                        }
                        combined[1] = lcb_1;
                        if lcb_1 >= 10.0 && lcb_1 > best_eff {
                            best_eff = lcb_1;
                            best_blend = 1;
                        }
                    } else if heavy_beast_rush {
                        let lcb_1 = cand_diff[1] - 0.85 * cand_se[1];
                        combined[1] = lcb_1;
                        if lcb_1 >= 4.0 && lcb_1 > best_eff {
                            best_eff = lcb_1;
                            best_blend = 1;
                        }
                    }
                }
            } else if non_pale_macro_mode == "strict_lcb" {
                if i == 2 {
                    continue;
                }
                let n_my_ranged = actors_list
                    .iter()
                    .filter(|a| {
                        val_i64(a, "side", 1) == 0
                            && val_bool(a, "isRng", false)
                            && !val_bool(a, "isSum", false)
                    })
                    .count();
                if i == 1 {
                    if n_vis_ranged < 3 || n_vis_ranged <= n_my_ranged {
                        continue;
                    }
                    let lcb_1 = cand_diff[1] - 0.85 * cand_se[1];
                    combined[1] = lcb_1;
                    if lcb_1 >= 4.0 && lcb_1 > best_eff {
                        best_eff = lcb_1;
                        best_blend = 1;
                    }
                } else if i == 3 {
                    let lcb_3 = cand_diff[3] - 0.95 * cand_se[3];
                    combined[3] = lcb_3;
                    if lcb_3 >= 6.0 && lcb_3 > best_eff {
                        best_eff = lcb_3;
                        best_blend = 3;
                    }
                } else if i == 0 && fallback_regime != 0 {
                    let lcb_0 = cand_diff[0] - 1.10 * cand_se[0];
                    combined[0] = lcb_0;
                    if lcb_0 >= 14.0 && lcb_0 > best_eff {
                        best_eff = lcb_0;
                        best_blend = 0;
                    }
                }
            }
        }
        best_idx = best_blend;
        if best_blend != fallback_regime {
            gap = best_eff;
            regime_idx = best_blend;
            active_regime = ALL_REGIMES[regime_idx];
            switched = true;
        }
    } else if !mode_macro && cand_diff.len() >= 2 && pure_plan_b_mode && res.total_sims >= 64 {
        // Gen 84 Pillar 2: Variance-Aware Empirical-Bayes Pure Plan B unified command.
        // Abolishes the 7.6 Plan A privilege barrier (`tie_eps` only) while guarding against K<=32 high-SE Winner's Curse!
        let k = cand_diff.len();
        let m_tested = (1..k)
            .filter(|&j| cand_visits.get(j).copied().unwrap_or(0) >= 8)
            .count()
            .max(1) as f64;
        let z_pb = (if matches!(leaf_m, 3 | 5 | 6) { 0.95 } else { 0.90 }) + 0.08 * m_tested.ln();
        let tau_sq = 64.0f64;
        let mut best_p_idx = 0usize;
        let mut best_p_score = 0.0f64;
        for i in 1..k {
            let v_cnt = cand_visits.get(i).copied().unwrap_or(0);
            if v_cnt < 8 {
                continue;
            }
            let d_i = cand_diff[i];
            let se_i = cand_se.get(i).copied().unwrap_or(0.0).max(0.5);
            let lcb_i = d_i - z_pb * se_i;
            if lcb_i <= tie_eps {
                continue;
            }
            let nf = v_cnt as f64;
            let eb_i = d_i * (tau_sq / (tau_sq + se_i * se_i)) * (nf / (nf + 4.0));
            if eb_i > best_p_score + 1e-9 {
                best_p_score = eb_i;
                best_p_idx = i;
            }
        }
        if best_p_idx > 0 {
            best_idx = best_p_idx;
            gap = best_p_score;
            if let Some(c) = res.cands.get(best_idx) {
                best_kind = c.kind;
                best_target_uid = c.target_uid as i64;
                best_dest_tile = c.dest_tile as i64;
            }
            if best_kind != 0 {
                override_active = true;
            }
        } else {
            best_idx = 0;
            gap = best_p_score;
            best_kind = 0;
            best_target_uid = -1;
            best_dest_tile = -1;
        }
    } else if !mode_macro && cand_diff.len() >= 2 {
        // Gen 82 Universal Adaptive Margin (1:1 parity with plan_b_policy.py & rollout_server.py; zero 2.5x/2.75x move/wait multipliers!)
        let k = cand_diff.len();
        let m_tested = (1..k.min(cand_visits.len()))
            .filter(|&j| cand_visits[j] >= 8)
            .count()
            .max(1);
        let z_base = if leaf_m == 1 {
            1.35
        } else if leaf_m == 3 || leaf_m == 5 {
            1.18
        } else {
            1.06
        };
        let z_conf = z_base + 0.09 * (m_tested as f64).ln();
        let se_floor = if rem_budget >= 250 {
            1.60
        } else if rem_budget >= 155 {
            1.35
        } else {
            1.00
        };
        let tot_alt_vis: u32 = (1..k.min(cand_visits.len())).map(|j| cand_visits[j]).sum::<u32>().max(1);
        let board_mult = (0.88 + 0.009 * ((actors_list.len() as f64 - 14.0).max(0.0))).clamp(0.88, 1.15);
        let nn_slice = nn_probs.as_deref();
        let has_nn = nn_slice.map(|s| s.len() >= k).unwrap_or(false);
        let p0 = if has_nn { (nn_slice.unwrap()[0] as f64).max(1e-4) } else { 0.25 };

        let is_root_chief = actors_list.get(root_uid).map(is_pale_actor_json).unwrap_or(false);
        let ra = actors_list.get(root_uid);
        let rx = ra.map(|a| val_i64(a, "x", 0)).unwrap_or(0);
        let ry = ra.map(|a| val_i64(a, "y", 0)).unwrap_or(0);
        let rq = rx;
        let rr = ry - (rx >> 1);
        let mut adj_foes = 0usize;
        let mut adj_unhold = false;
        for a_e in &actors_list {
            if val_i64(a_e, "side", 0) != 1 {
                continue;
            }
            let ex = val_i64(a_e, "x", -99);
            let ey = val_i64(a_e, "y", -99);
            let eq = ex;
            let er = ey - (ex >> 1);
            let dist = ((rq - eq).abs() + (rr - er).abs() + ((rq + rr) - (eq + er)).abs()) >> 1;
            if dist == 1 {
                adj_foes += 1;
                if val_bool(a_e, "isUnhold", false)
                    || (val_bool(a_e, "isBeast", false) && val_i64(a_e, "hpMax", 0) >= 350)
                {
                    adj_unhold = true;
                }
            }
        }
        let r_hp_pct = ra
            .map(|a| val_f64(a, "hp", 100.0) / val_f64(a, "hpMax", 100.0).max(1.0))
            .unwrap_or(1.0);
        let healthy_solo_sw = adj_foes <= 1 && r_hp_pct >= 0.65;

        let mut best_pass_idx = 0usize;
        let mut best_pass_lcb = -1e9f64;
        let mut best_pass_req = 1e9f64;
        let mut max_any_lcb = -1e9f64;

        for i in 1..k {
            let v_cnt = cand_visits.get(i).copied().unwrap_or(0);
            if v_cnt < 8 {
                continue;
            }
            let se_i = cand_se.get(i).copied().unwrap_or(99.0);
            let lcb_i = cand_diff[i] - z_conf * se_i.hypot(se_floor);
            if lcb_i > max_any_lcb {
                max_any_lcb = lcb_i;
            }
            if lcb_i <= 0.0 {
                continue;
            }
            let cand_k = res.cands.get(i).map(|c| c.kind).unwrap_or(0);
            let prior_mult: f64 = if has_nn {
                let pr = nn_slice.unwrap();
                let pi = pr[i] as f64;
                let nn_rank = (0..k).filter(|&j| (pr[j] as f64) > pi + 1e-7).count();
                let base_pm: f64 = if nn_rank <= 1 || pi >= p0 {
                    0.55
                } else if nn_rank <= 3 || pi >= 0.55 * p0 {
                    0.85
                } else {
                    1.35
                };
                if matches!(cand_k, 1 | 15 | 16 | 45 | 46 | 47 | 48) {
                    base_pm.max(if nn_rank == 0 { 1.0 } else { 1.18 })
                } else {
                    base_pm
                }
            } else {
                1.0
            };
            let vis_share = (v_cnt as f64) / (tot_alt_vis as f64);
            let vis_mult = if v_cnt >= 16 && vis_share >= 0.32 {
                0.82
            } else if v_cnt < 10 {
                1.12
            } else {
                1.00
            };
            let unit_mult = if is_root_chief {
                DEFAULT_MENTOR_K_MULT
            } else if cand_k == 5 {
                if adj_unhold { 3.5 } else if healthy_solo_sw { 1.65 } else { 1.0 }
            } else {
                1.0
            };
            let req_i = (accept_margin * board_mult * vis_mult * prior_mult * unit_mult).max(0.10);
            if lcb_i >= req_i {
                if lcb_i > best_pass_lcb + 1e-9 || ((lcb_i - best_pass_lcb).abs() <= 1e-9 && req_i < best_pass_req) {
                    best_pass_idx = i;
                    best_pass_lcb = lcb_i;
                    best_pass_req = req_i;
                }
            }
        }
        best_idx = best_pass_idx;
        if best_pass_idx > 0 {
            gap = best_pass_lcb;
            if let Some(c) = res.cands.get(best_idx) {
                best_kind = c.kind;
                best_target_uid = c.target_uid as i64;
                best_dest_tile = c.dest_tile as i64;
            }
            if best_kind != 0 {
                override_active = true;
            }
        } else {
            gap = if max_any_lcb < -1e8 { 0.0 } else { max_any_lcb };
            best_kind = 0;
            best_target_uid = -1;
            best_dest_tile = -1;
        }
    }

    let target_ext_id = if best_target_uid >= 0 && (best_target_uid as usize) < actors_list.len() {
        val_i64(&actors_list[best_target_uid as usize], "id", -1)
    } else {
        -1
    };

    let (mut dest_x, mut dest_y) = if best_kind == 45 && best_dest_tile < -1 {
        (best_dest_tile, -1i64)
    } else if best_dest_tile >= 0 && (best_dest_tile as usize) < state.map.n_tiles {
        (
            state.map.pos_x[best_dest_tile as usize] as i64,
            state.map.pos_y[best_dest_tile as usize] as i64,
        )
    } else {
        (-1i64, -1i64)
    };
    if dest_x < 0 && best_dest_tile >= 0 && map_h > 0 {
        let cx = best_dest_tile / map_h;
        let cy = best_dest_tile % map_h;
        if cx >= 0 && cx < map_w && cy >= 0 && cy < map_h {
            dest_x = cx;
            dest_y = cy;
        }
    }

    if let Some(ref tx) = st.telemetry_tx {
        if let Ok(live_val) = serde_json::from_str::<Value>(&live_json) {
            let root_ap = actors_list.get(root_uid).map(|ra| val_i64(ra, "ap", -1)).unwrap_or(-1);
            let root_ext = actors_list.get(root_uid).map(|ra| val_i64(ra, "id", root_uid as i64)).unwrap_or(root_uid as i64);
            let rec_line = json!({
                "round": cur_round,
                "rootId": root_ext,
                "ap": root_ap,
                "mode_macro": mode_macro,
                "action_kind": atomic_kind_name(best_kind),
                "override_active": override_active,
                "live": live_val,
            })
            .to_string();
            let _ = tx.try_send(rec_line);
        }
    }
    if let Some(ref dtx) = st.live_diff_tx {
        if let Ok(live_val) = serde_json::from_str::<Value>(&live_json) {
            let ts_ms = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_millis() as u64)
                .unwrap_or(0);
            let root_ap = actors_list.get(root_uid).map(|ra| val_i64(ra, "ap", -1)).unwrap_or(-1);
            let root_ext = actors_list.get(root_uid).map(|ra| val_i64(ra, "id", root_uid as i64)).unwrap_or(root_uid as i64);
            let req_seq = st.req_count.load(Ordering::Relaxed);
            let diff_line = json!({
                "ts_ms": ts_ms,
                "req_seq": req_seq,
                "round": cur_round,
                "root_uid": use_ruid,
                "root_id": root_ext,
                "root_ap": root_ap,
                "mode_macro": mode_macro,
                "override_active": override_active,
                "action_kind_id": best_kind,
                "action_kind": atomic_kind_name(best_kind),
                "best_idx": best_idx,
                "target_uid": best_target_uid,
                "target_id": target_ext_id,
                "dest_tile": best_dest_tile,
                "dest_x": dest_x,
                "dest_y": dest_y,
                "crn_seed": rng_seed,
                "total_sims": res.total_sims,
                "elapsed_ms": round_dec(t0.elapsed().as_secs_f64() * 1000.0, 2),
                "live": live_val,
            })
            .to_string();
            let _ = dtx.try_send(diff_line);
        }
    }

    let elapsed_ms = round_dec(t0.elapsed().as_secs_f64() * 1000.0, 2);
    let scores_r: Vec<f64> = combined.iter().map(|&x| round_dec(x, 3)).collect();
    let cand_q_r: Vec<f64> = cand_q.iter().map(|&x| round_dec(x, 3)).collect();
    let focus_target_id = if target_ext_id >= 0 {
        target_ext_id
    } else {
        val_i64(payload, "squadFocusId", -1)
    };
    let line_anchor = if dest_x >= 0 && matches!(best_kind, 15 | 16 | 46 | 47 | 48 | 55 | 56) {
        dest_x
    } else {
        val_i64(payload, "squadLine", 0)
    };

    json!({
        "ok": true,
        "engine": st.engine_tag,
        "ep": st.ep_name,
        "mode_macro": mode_macro,
        "active_regime": active_regime,
        "regime_idx": regime_idx,
        "switched": switched,
        "override_active": override_active,
        "action_kind": atomic_kind_name(best_kind),
        "best_idx": best_idx,
        "best_kind": best_kind,
        "best_target_uid": best_target_uid,
        "target_ext_id": target_ext_id,
        "best_dest_tile": best_dest_tile,
        "dest_x": dest_x,
        "dest_y": dest_y,
        "focus_target_id": focus_target_id,
        "line_anchor": line_anchor,
        "critical_ext": res.critical_ext,
        "max_depth": res.max_depth_reached,
        "min_nodes_expanded": res.min_nodes_expanded,
        "gap": round_dec(gap, 3),
        "scores": scores_r,
        "cand_q": cand_q_r,
        "cand_visits": res.cand_visits,
        "nn_probs": nn_probs,
        "nn_value": round_dec(nn_val, 4),
        "nn_ms": round_dec(nn_ms, 2),
        "total_sims": res.total_sims,
        "payload_bytes": payload_bytes,
        "elapsed_ms": elapsed_ms,
    })
}

fn discover_best_ort_dll(explicit: Option<&str>, force_cpu: bool, exe_dir: &Path) -> Option<PathBuf> {
    if let Some(p) = explicit {
        let pb = PathBuf::from(p);
        if pb.exists() {
            return Some(pb);
        }
    }
    if let Ok(env_p) = std::env::var("ORT_DYLIB_PATH") {
        let pb = PathBuf::from(env_p);
        if pb.exists() {
            return Some(pb);
        }
    }
    // Prefer an existing GPU-enabled onnxruntime-gpu installation when NVIDIA CUDA/TRT is present.
    if !force_cpu {
        if let Ok(appdata) = std::env::var("APPDATA") {
            for pyver in ["Python312", "Python311", "Python313", "Python310"] {
                let capi = PathBuf::from(&appdata)
                    .join("Python")
                    .join(pyver)
                    .join("site-packages")
                    .join("onnxruntime")
                    .join("capi");
                let dll = capi.join("onnxruntime.dll");
                let cuda_prov = capi.join("onnxruntime_providers_cuda.dll");
                if dll.exists() && cuda_prov.exists() {
                    return Some(dll);
                }
            }
        }
    }
    let bundled = exe_dir.join("onnxruntime.dll");
    if bundled.exists() {
        return Some(bundled);
    }
    let cwd_dll = PathBuf::from("onnxruntime.dll");
    if cwd_dll.exists() {
        return Some(cwd_dll);
    }
    None
}

fn find_model_file(explicit: Option<&str>, exe_dir: &Path, filename: &str) -> Option<PathBuf> {
    if let Some(p) = explicit {
        let pb = PathBuf::from(p);
        if pb.exists() {
            return Some(pb);
        }
    }
    for cand in [
        exe_dir.join(filename),
        exe_dir.join("data").join(filename),
        PathBuf::from("tools").join("headless_bb").join("data").join(filename),
        PathBuf::from(filename),
    ] {
        if cand.exists() {
            return Some(cand);
        }
    }
    None
}

fn send_http_json(stream: &mut TcpStream, status_code: u16, reason: &str, body: &Value, keep_alive: bool) -> std::io::Result<()> {
    let raw = body.to_string();
    let conn = if keep_alive { "keep-alive" } else { "close" };
    let header = format!(
        "HTTP/1.1 {status_code} {reason}\r\n\
         Content-Type: application/json; charset=utf-8\r\n\
         Content-Length: {}\r\n\
         Connection: {conn}\r\n\
         Access-Control-Allow-Origin: *\r\n\
         Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n\
         Access-Control-Allow-Headers: Content-Type\r\n\
         Access-Control-Max-Age: 86400\r\n\
         \r\n",
        raw.len()
    );
    stream.write_all(header.as_bytes())?;
    stream.write_all(raw.as_bytes())?;
    stream.flush()
}

fn handle_client(stream: TcpStream, st: Arc<ServerState>) {
    let _ = stream.set_nodelay(true);
    let _ = stream.set_read_timeout(Some(Duration::from_secs(10)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(10)));
    let peer_is_loopback = stream
        .peer_addr()
        .map(|a| a.ip().is_loopback())
        .unwrap_or(false);

    let mut write_stream = match stream.try_clone() {
        Ok(s) => s,
        Err(_) => return,
    };
    let mut reader = BufReader::new(stream);

    loop {
        if st.shutdown.load(Ordering::Relaxed) {
            break;
        }
        let mut req_line = String::new();
        match reader.read_line(&mut req_line) {
            Ok(0) => break,
            Ok(_) => {}
            Err(_) => break,
        }
        let trimmed = req_line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let parts: Vec<&str> = trimmed.split_whitespace().collect();
        if parts.len() < 2 {
            break;
        }
        let method = parts[0];
        let path = parts[1];
        let http_ver = parts.get(2).copied().unwrap_or("HTTP/1.1");

        let mut content_length: usize = 0;
        let mut expect_100 = false;
        let mut keep_alive = http_ver.eq_ignore_ascii_case("HTTP/1.1");

        loop {
            let mut hline = String::new();
            match reader.read_line(&mut hline) {
                Ok(0) => return,
                Ok(_) => {}
                Err(_) => return,
            }
            let ht = hline.trim();
            if ht.is_empty() {
                break;
            }
            if let Some((k, v)) = ht.split_once(':') {
                let kl = k.trim().to_ascii_lowercase();
                let vl = v.trim();
                if kl == "content-length" {
                    content_length = vl.parse::<usize>().unwrap_or(0);
                } else if kl == "connection" {
                    let vll = vl.to_ascii_lowercase();
                    if vll.contains("close") {
                        keep_alive = false;
                    } else if vll.contains("keep-alive") {
                        keep_alive = true;
                    }
                } else if kl == "expect" && vl.to_ascii_lowercase().contains("100-continue") {
                    expect_100 = true;
                }
            }
        }

        if expect_100 {
            let _ = write_stream.write_all(b"HTTP/1.1 100 Continue\r\n\r\n");
            let _ = write_stream.flush();
        }

        let mut body_bytes = vec![0u8; content_length.min(8 * 1024 * 1024)];
        if !body_bytes.is_empty() && reader.read_exact(&mut body_bytes).is_err() {
            break;
        }

        let res = match method {
            "OPTIONS" => send_http_json(&mut write_stream, 200, "OK", &json!({"ok": true}), keep_alive),
            "GET" if path.starts_with("/health") => {
                let health = json!({
                    "ok": true,
                    "engine": st.engine_tag,
                    "model": st.engine_tag,
                    "protocol_version": "gen85.skillslot8_ebc.v1",
                    "rules_version": "gen85.1_9_0.v1",
                    "ep": st.ep_name,
                    "rust_ready": true,
                    "ranker_ready": st.ranker_ready,
                    "enemy_bc_loaded": st.enemy_bc_loaded,
                    "standalone": true,
                    "telemetry_enabled": st.telemetry_tx.is_some(),
                    "pid": std::process::id(),
                    "hard_cap_ms": 780,
                    "requests_served": st.req_count.load(Ordering::Relaxed),
                });
                send_http_json(&mut write_stream, 200, "OK", &health, keep_alive)
            }
            "POST" if path.starts_with("/shutdown") => {
                if !peer_is_loopback {
                    send_http_json(
                        &mut write_stream,
                        403,
                        "Forbidden",
                        &json!({"ok": false, "error": "loopback_only"}),
                        false,
                    )
                } else {
                    st.shutdown.store(true, Ordering::SeqCst);
                    let _ = send_http_json(
                        &mut write_stream,
                        200,
                        "OK",
                        &json!({"ok": true, "shutting_down": true}),
                        false,
                    );
                    break;
                }
            }
            "POST" if path.starts_with("/plan_b_decide") || path.starts_with("/rollout_eval") => {
                let default_budget = if path.starts_with("/rollout_eval") { 360 } else { 300 };
                match serde_json::from_slice::<Value>(&body_bytes) {
                    Ok(payload) => {
                        // Single-slot execution lock with 60ms wait (matches rollout_server.py)
                        let deadline = Instant::now() + Duration::from_millis(60);
                        let mut guard_opt = None;
                        loop {
                            match st.plan_b_lock.try_lock() {
                                Ok(g) => {
                                    guard_opt = Some(g);
                                    break;
                                }
                                Err(_) => {
                                    if Instant::now() >= deadline {
                                        break;
                                    }
                                    thread::sleep(Duration::from_millis(2));
                                }
                            }
                        }
                        if let Some(_guard) = guard_opt {
                            let out = evaluate_plan_b_gen81(&payload, default_budget, &st);
                            let cnt = st.req_count.fetch_add(1, Ordering::Relaxed) + 1;
                            if cnt <= 10 || cnt % 10 == 0 {
                                println!(
                                    "[PlanB #{cnt}] R{} macro={} reg={} sw={} ov={} act={} gap={} sims={} {}ms ({}B)",
                                    val_i64(&payload, "round", 0),
                                    val_bool(&out, "mode_macro", false),
                                    out.get("active_regime").and_then(|v| v.as_str()).unwrap_or("?"),
                                    val_bool(&out, "switched", false),
                                    val_bool(&out, "override_active", false),
                                    out.get("action_kind").and_then(|v| v.as_str()).unwrap_or("base"),
                                    val_f64(&out, "gap", 0.0),
                                    val_i64(&out, "total_sims", 0),
                                    val_f64(&out, "elapsed_ms", 0.0),
                                    val_i64(&out, "payload_bytes", 0),
                                );
                            }
                            send_http_json(&mut write_stream, 200, "OK", &out, keep_alive)
                        } else {
                            send_http_json(
                                &mut write_stream,
                                200,
                                "OK",
                                &json!({"ok": false, "busy": true, "elapsed_ms": 60.0}),
                                keep_alive,
                            )
                        }
                    }
                    Err(e) => send_http_json(
                        &mut write_stream,
                        400,
                        "Bad Request",
                        &json!({"ok": false, "error": format!("invalid json: {e}")}),
                        keep_alive,
                    ),
                }
            }
            _ => send_http_json(
                &mut write_stream,
                404,
                "Not Found",
                &json!({"ok": false, "error": "not_found"}),
                keep_alive,
            ),
        };

        if res.is_err() || !keep_alive {
            break;
        }
    }
}

fn run_self_test(st: &ServerState) -> Result<(), String> {
    let sample = json!({
        "compact_state": {
            "round": 2,
            "oath": 1,
            "w": 18,
            "h": 18,
            "units": [
                {"id": 10, "side": 0, "x": 7, "y": 8, "hp": 95, "hp_max": 95, "msk": 85, "mdef": 28, "ap": 9, "is_2h": true, "dmg_min": 65, "dmg_max": 95},
                {"id": 11, "side": 0, "x": 7, "y": 9, "hp": 110, "hp_max": 110, "msk": 72, "mdef": 42, "ap": 9, "has_shield": true},
                {"id": 20, "side": 1, "x": 9, "y": 8, "hp": 32, "hp_max": 85, "msk": 78, "mdef": 10, "ap": 9, "is_2h": true, "dmg_min": 70, "dmg_max": 100, "body_arm": 25},
                {"id": 21, "side": 1, "x": 9, "y": 10, "hp": 90, "hp_max": 90, "msk": 68, "mdef": 38, "ap": 9, "has_shield": true, "body_arm": 210}
            ]
        },
        "actor_id": 10,
        "budget_ms": 160,
        "crn_seed": 81001,
        "mode_macro": false
    });
    // Warmup + verify
    let _ = evaluate_plan_b_gen81(&sample, 120, st);
    let r = evaluate_plan_b_gen81(&sample, 160, st);
    if !val_bool(&r, "ok", false) {
        return Err(format!("self-test failed: {r}"));
    }
    println!(
        "[Self-Test] Gen 81 Plan B PASS: engine={} ep={} elapsed={}ms nn={}ms sims={} maxD={} act={}",
        r.get("engine").and_then(|v| v.as_str()).unwrap_or("?"),
        r.get("ep").and_then(|v| v.as_str()).unwrap_or("?"),
        val_f64(&r, "elapsed_ms", 0.0),
        val_f64(&r, "nn_ms", 0.0),
        val_i64(&r, "total_sims", 0),
        val_i64(&r, "max_depth", 0),
        r.get("action_kind").and_then(|v| v.as_str()).unwrap_or("base"),
    );
    Ok(())
}

fn main() {
    let mut host = "127.0.0.1".to_string();
    let mut port: u16 = 18765;
    let mut model_arg: Option<String> = None;
    let mut head_arg: Option<String> = None;
    let mut ebc_arg: Option<String> = None;
    let mut disable_ebc = std::env::var("BB_DISABLE_EBC").map(|s| s.trim() == "1").unwrap_or(false);
    let mut dll_arg: Option<String> = None;
    let mut telemetry_dir_arg: Option<String> = None;
    let mut live_diff_arg: Option<String> = std::env::var("BB_LIVE_DIFF_LOG").ok().filter(|s| !s.trim().is_empty());
    let mut force_cpu = false;
    let mut self_test_only = false;

    let args: Vec<String> = std::env::args().collect();
    let mut i = 1usize;
    while i < args.len() {
        match args[i].as_str() {
            "--host" if i + 1 < args.len() => {
                host = args[i + 1].clone();
                i += 2;
            }
            "--port" if i + 1 < args.len() => {
                port = args[i + 1].parse().unwrap_or(18765);
                i += 2;
            }
            "--model" if i + 1 < args.len() => {
                model_arg = Some(args[i + 1].clone());
                i += 2;
            }
            "--head" if i + 1 < args.len() => {
                head_arg = Some(args[i + 1].clone());
                i += 2;
            }
            "--enemy-bc" if i + 1 < args.len() => {
                ebc_arg = Some(args[i + 1].clone());
                i += 2;
            }
            "--no-enemy-bc" => {
                disable_ebc = true;
                i += 1;
            }
            "--dll" if i + 1 < args.len() => {
                dll_arg = Some(args[i + 1].clone());
                i += 2;
            }
            "--dump-telemetry-dir" if i + 1 < args.len() => {
                telemetry_dir_arg = Some(args[i + 1].clone());
                i += 2;
            }
            "--dump-live-diff" if i + 1 < args.len() => {
                live_diff_arg = Some(args[i + 1].clone());
                i += 2;
            }
            "--cpu" => {
                force_cpu = true;
                i += 1;
            }
            "--self-test" => {
                self_test_only = true;
                i += 1;
            }
            _ => {
                i += 1;
            }
        }
    }

    let exe_dir = std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|d| d.to_path_buf()))
        .unwrap_or_else(|| PathBuf::from("."));

    println!("=================================================================");
    println!(" Battle Brothers Gen 85 Plan B AI Coprocessor (Standalone Rust)");
    println!("=================================================================");

    let force_g82 = std::env::var("BB_FORCE_GEN82").map(|s| s.trim() == "1").unwrap_or(false);
    let force_g84 = std::env::var("BB_FORCE_GEN84").map(|s| s.trim() == "1").unwrap_or(false);
    let (model_path, head_path, gen_tag) = if model_arg.is_some() || head_arg.is_some() {
        let mp = find_model_file(model_arg.as_deref(), &exe_dir, "gen85_afterstate.onnx")
            .or_else(|| find_model_file(model_arg.as_deref(), &exe_dir, "gen84_afterstate_10m.onnx"))
            .or_else(|| find_model_file(model_arg.as_deref(), &exe_dir, "gen83_afterstate_9m.onnx"))
            .or_else(|| find_model_file(model_arg.as_deref(), &exe_dir, "gen82_afterstate_9m.onnx"))
            .or_else(|| find_model_file(model_arg.as_deref(), &exe_dir, "gen81_afterstate_4m.onnx"));
        let hp = find_model_file(head_arg.as_deref(), &exe_dir, "gen85_afterstate_head.bin")
            .or_else(|| find_model_file(head_arg.as_deref(), &exe_dir, "gen84_afterstate_head.bin"))
            .or_else(|| find_model_file(head_arg.as_deref(), &exe_dir, "gen83_afterstate_head.bin"))
            .or_else(|| find_model_file(head_arg.as_deref(), &exe_dir, "gen82_afterstate_head.bin"))
            .or_else(|| find_model_file(head_arg.as_deref(), &exe_dir, "gen81_afterstate_head.bin"));
        let gt = mp
            .as_ref()
            .map(|p| {
                let s = p.to_string_lossy();
                if s.contains("gen85") {
                    "gen85"
                } else if s.contains("gen84") {
                    "gen84"
                } else if s.contains("gen83") {
                    "gen83"
                } else if s.contains("gen82") {
                    "gen82"
                } else {
                    "gen81"
                }
            })
            .unwrap_or("gen81");
        (mp, hp, gt)
    } else if !force_g82
        && !force_g84
        && find_model_file(None, &exe_dir, "gen85_afterstate.onnx").is_some()
        && find_model_file(None, &exe_dir, "gen85_afterstate_head.bin").is_some()
    {
        (
            find_model_file(None, &exe_dir, "gen85_afterstate.onnx"),
            find_model_file(None, &exe_dir, "gen85_afterstate_head.bin"),
            "gen85",
        )
    } else if !force_g82
        && find_model_file(None, &exe_dir, "gen84_afterstate_10m.onnx").is_some()
        && find_model_file(None, &exe_dir, "gen84_afterstate_head.bin").is_some()
    {
        (
            find_model_file(None, &exe_dir, "gen84_afterstate_10m.onnx"),
            find_model_file(None, &exe_dir, "gen84_afterstate_head.bin"),
            "gen84",
        )
    } else if !force_g82
        && find_model_file(None, &exe_dir, "gen83_afterstate_9m.onnx").is_some()
        && find_model_file(None, &exe_dir, "gen83_afterstate_head.bin").is_some()
    {
        (
            find_model_file(None, &exe_dir, "gen83_afterstate_9m.onnx"),
            find_model_file(None, &exe_dir, "gen83_afterstate_head.bin"),
            "gen83",
        )
    } else if let (Some(mp), Some(hp)) = (
        find_model_file(None, &exe_dir, "gen82_afterstate_9m.onnx"),
        find_model_file(None, &exe_dir, "gen82_afterstate_head.bin"),
    ) {
        (Some(mp), Some(hp), "gen82")
    } else if let (Some(mp), Some(hp)) = (
        find_model_file(None, &exe_dir, "gen82_ei1_9m.onnx"),
        find_model_file(None, &exe_dir, "gen82_ei1_head.bin"),
    ) {
        (Some(mp), Some(hp), "gen82")
    } else {
        (
            find_model_file(None, &exe_dir, "gen81_afterstate_4m.onnx"),
            find_model_file(None, &exe_dir, "gen81_afterstate_head.bin"),
            "gen81",
        )
    };
    let dll_path = discover_best_ort_dll(dll_arg.as_deref(), force_cpu, &exe_dir);

    let mut ranker_ready = false;
    let mut ep_name = "none".to_string();
    let mut engine_tag = "gen82_rust_ismcts_only".to_string();

    if let (Some(mp), Some(hp)) = (model_path, head_path) {
        let mp_s = mp.to_string_lossy().to_string();
        let hp_s = hp.to_string_lossy().to_string();
        let dll_s = dll_path.as_ref().map(|p| p.to_string_lossy().to_string());
        println!("[AI] Loading model: {}", mp_s);
        if let Some(ref ds) = dll_s {
            println!("[AI] ONNX Runtime DLL: {}", ds);
        }
        let use_gpu = !force_cpu;
        let prefer_trt = !force_cpu;
        match ort_eval::load_onnx_models_ext(None, None, Some(&mp_s), dll_s.as_deref(), use_gpu, prefer_trt) {
            Ok(msg) => {
                println!("[AI] ORT loaded: {msg}");
                if let Some(pos) = msg.find("afterstate_ep=") {
                    ep_name = msg[pos + "afterstate_ep=".len()..]
                        .split_whitespace()
                        .next()
                        .unwrap_or("unknown")
                        .to_string();
                }
                match load_afterstate_head_file(&hp_s) {
                    Ok(hmsg) => {
                        println!("[AI] Head loaded: {hmsg}");
                        ranker_ready = true;
                        engine_tag = match gen_tag {
                            "gen85" => "gen85_rust_4090_afterstate_10m".to_string(),
                            "gen84" => "gen84_rust_4090_afterstate_10m".to_string(),
                            "gen83" => "gen83_rust_4090_afterstate_9m".to_string(),
                            "gen82" => "gen82_rust_4090_afterstate_9m".to_string(),
                            _ => "gen81_rust_4090_afterstate_4m".to_string(),
                        };
                    }
                    Err(e) => {
                        eprintln!("[AI] WARNING: Failed to load afterstate head: {e}");
                    }
                }
            }
            Err(e) => {
                eprintln!("[AI] WARNING: Failed to load ONNX model ({e}); running pure Rust IS-MCTS.");
            }
        }
    } else {
        eprintln!("[AI] WARNING: ONNX / head.bin not found; running pure Rust IS-MCTS.");
    }

    let mut telemetry_tx: Option<SyncSender<String>> = None;
    let mut telemetry_handle: Option<thread::JoinHandle<()>> = None;
    if !self_test_only {
        if let Some(ref tdir) = telemetry_dir_arg {
            if !tdir.trim().is_empty() {
                let dir_p = PathBuf::from(tdir);
                let _ = fs::create_dir_all(&dir_p);
                let ts = SystemTime::now()
                    .duration_since(UNIX_EPOCH)
                    .map(|d| d.as_secs())
                    .unwrap_or(0);
                let out_file = dir_p.join(format!("telemetry_rs_{}_{}.jsonl", ts, std::process::id()));
                if let Ok(fh) = OpenOptions::new().create(true).append(true).open(&out_file) {
                    let (tx, rx) = mpsc::sync_channel::<String>(4096);
                    println!("[AI] Async live telemetry enabled -> {}", out_file.display());
                    telemetry_tx = Some(tx);
                    telemetry_handle = Some(thread::spawn(move || {
                        let mut writer = BufWriter::new(fh);
                        let mut seen: HashSet<u64> = HashSet::new();
                        while let Ok(line) = rx.recv() {
                            // Fast FNV-1a dedup across identical JSON records in session
                            let mut h: u64 = 0xcbf2_9ce4_8422_2325;
                            for b in line.as_bytes() {
                                h ^= *b as u64;
                                h = h.wrapping_mul(0x0100_0000_01b3);
                            }
                            if seen.insert(h) {
                                let _ = writeln!(writer, "{line}");
                                let _ = writer.flush();
                            }
                        }
                        let _ = writer.flush();
                    }));
                }
            }
        }
    }

    let mut live_diff_tx: Option<SyncSender<String>> = None;
    let mut live_diff_handle: Option<thread::JoinHandle<()>> = None;
    if !self_test_only {
        if let Some(ref dpath) = live_diff_arg {
            if !dpath.trim().is_empty() {
                let dp = PathBuf::from(dpath);
                if let Some(par) = dp.parent() {
                    let _ = fs::create_dir_all(par);
                }
                if let Ok(fh) = OpenOptions::new().create(true).append(true).open(&dp) {
                    let (tx, rx) = mpsc::sync_channel::<String>(2048);
                    println!("[AI] Opt-in read-only Live-Replay Diff tap enabled -> {}", dp.display());
                    live_diff_tx = Some(tx);
                    live_diff_handle = Some(thread::spawn(move || {
                        let mut writer = BufWriter::new(fh);
                        while let Ok(line) = rx.recv() {
                            let _ = writeln!(writer, "{line}");
                            let _ = writer.flush();
                        }
                        let _ = writer.flush();
                    }));
                }
            }
        }
    }

    let mut enemy_bc_loaded = false;
    if !disable_ebc {
        if let Some(ep) = find_model_file(ebc_arg.as_deref(), &exe_dir, "enemy_bc_v1.bin") {
            let ep_s = ep.to_string_lossy().to_string();
            match enemy_bc::load_enemy_bc_file(&ep_s) {
                Ok(msg) => {
                    println!("[AI] Enemy BC loaded: {msg}");
                    enemy_bc_loaded = true;
                }
                Err(e) => {
                    eprintln!("[AI] WARNING: Failed to load Enemy BC ({ep_s}): {e}");
                }
            }
        }
    }

    let state = Arc::new(ServerState {
        engine_tag,
        ep_name,
        ranker_ready,
        enemy_bc_loaded,
        plan_b_lock: Mutex::new(()),
        req_count: AtomicU64::new(0),
        shutdown: AtomicBool::new(false),
        telemetry_tx,
        live_diff_tx,
    });

    if let Err(e) = run_self_test(&state) {
        eprintln!("[Self-Test] ERROR: {e}");
        if self_test_only {
            std::process::exit(1);
        }
    }
    if self_test_only {
        return;
    }

    let bind_addr = format!("{host}:{port}");
    let listener = match TcpListener::bind(&bind_addr) {
        Ok(l) => l,
        Err(e) => {
            eprintln!("[AI] ERROR: Failed to bind {bind_addr}: {e}");
            std::process::exit(1);
        }
    };
    let _ = listener.set_nonblocking(true);
    println!(
        "[AI] Gen 82 Plan B listening on http://{bind_addr} (engine={}, ep={}, pid={})",
        state.engine_tag,
        state.ep_name,
        std::process::id()
    );

    while !state.shutdown.load(Ordering::Relaxed) {
        match listener.accept() {
            Ok((stream, _addr)) => {
                let _ = stream.set_nonblocking(false);
                let st_c = Arc::clone(&state);
                thread::spawn(move || handle_client(stream, st_c));
            }
            Err(ref e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                thread::sleep(Duration::from_millis(25));
            }
            Err(_) => {
                thread::sleep(Duration::from_millis(25));
            }
        }
    }
    drop(state);
    if let Some(jh) = telemetry_handle {
        let _ = jh.join();
    }
    if let Some(jh) = live_diff_handle {
        let _ = jh.join();
    }
    println!("[AI] Plan B server shut down cleanly.");
}
