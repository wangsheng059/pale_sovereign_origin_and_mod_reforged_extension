//! Standalone native Windows/Linux Gen 88 Plan B HTTP/1.1 Coprocessor (`plan_b_server`).
//!
//! Zero Python / Rust / PyTorch runtime dependency for players:
//!   - Embeds the exact Battle Brothers + Reforged 0.9.3 + Pale Sovereign Rust Belief-State IS-MCTS
//!     engine (`leaf_mode=4 / H=5`, `puct_max_depth=8`, `use_internal_nn_priors=true`, Stage 2 A-Class
//!     Brake Slot, Dual-Head `G88H` + `phase_eb`, `expected_afterstate=true`, `enemy_bc_v4.bin`) and
//!     Gen 88 `9.13M` 1B True Afterstate ONNX + `G88H` Dual-Head (`gen88_afterstate.onnx` + `_head.bin`).
//!   - Auto-selects the fastest available ONNX Runtime execution provider:
//!     NVIDIA TensorRT FP16 -> NVIDIA CUDA EP -> bundled CPUExecutionProvider (zero-install fallback).
//!   - 1:1 HTTP/1.1 protocol and decision-gating parity with `tools/headless_bb/rollout_server.py`.
#![recursion_limit = "256"]

use headless_bb_rs::enemy_bc;
use headless_bb_rs::ort_eval;
use headless_bb_rs::plan_b_eval::{
    decide_plan_b_on_state, PlanBDecisionConfig, ALL_REGIMES, DEFAULT_ATOMIC_ACCEPT_MARGIN,
    DEFAULT_CRITICAL_BUDGET_MS, DEFAULT_EB_MIN_ADV, DEFAULT_EB_Z, DEFAULT_ENABLE_ENEMY_MIN_NODES,
    DEFAULT_ENABLE_FAST_SCREEN, DEFAULT_ENEMY_AGGRO_MODE, DEFAULT_FAST_SCREEN_P0,
    DEFAULT_FAST_SCREEN_P2_MAX, DEFAULT_FAST_SCREEN_V_WIN, DEFAULT_GATE_MODE, DEFAULT_LEAF_BLEND_W,
    DEFAULT_LEAF_HORIZON, DEFAULT_LEAF_MODE, DEFAULT_LIVE_PUCT_MAX_DEPTH, DEFAULT_MAX_CANDS,
    DEFAULT_MENTOR_K_MULT, DEFAULT_NON_PALE_MACRO_MODE, DEFAULT_PHASE_EB, DEFAULT_PUCT_MAX_DEPTH,
    DEFAULT_PURE_PLAN_B_MODE, DEFAULT_PURE_PLAN_B_TIE_EPS, DEFAULT_S2_BRAKE_SLOT,
    DEFAULT_S2_CONTACT_COVERAGE, DEFAULT_S2_HALVING, DEFAULT_S2_SYM_CRN,
    DEFAULT_S2_VAR_UCB, DEFAULT_CORE_TIEBREAK, DEFAULT_USE_INTERNAL_NN_PRIORS, DEFAULT_USE_U_PVE,
    DEFAULT_WIDE_HEAVY_CRISIS_BUDGET_MS, DEFAULT_WIDE_ROUTINE_BUDGET_MS,
};
use headless_bb_rs::policy::{
    atomic_kind_name, CandidateAction, ATTACK_PRIMARY_KIND, CRUS_SUB_SANCTIFY, MON_CRUSADER_KIND,
    STEP_AND_ATTACK_KIND,
};
use headless_bb_rs::search::{load_afterstate_head_file, set_expected_afterstate_prior};
use headless_bb_rs::state::{
    parse_live_public_value_with_skill_maps, FL2_LIVE_SKILLS, GEN88_PROTOCOL_VERSION, MAX_ACTORS,
};
use serde_json::{json, Value};
use std::collections::HashSet;
use std::fs::{self, OpenOptions};
use std::io::{BufRead, BufReader, BufWriter, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::panic::{self, AssertUnwindSafe};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{self, SyncSender};
use std::sync::{Arc, Mutex, TryLockError};
use std::thread;

/// Decode candidate `dest_tile` into wire `(dest_x, dest_y)`.
/// Pure corpse-tile `sanctify` (`MON_CRUSADER_KIND`, `CRUS_SUB_SANCTIFY`, `target_uid <= -2`)
/// encodes the tile index as `-(tile) - 2`, unpacked into `(pos_x, pos_y)` for `frontline_planb_atomic_eval.nut:995`.
fn resolve_wire_dest_xy(
    state: &headless_bb_rs::state::FlatBattleState,
    map_w: i64,
    map_h: i64,
    kind: u8,
    target_uid: i16,
    dest_tile: i16,
) -> (i64, i64) {
    let is_sanctify_corpse_tile =
        kind == MON_CRUSADER_KIND && dest_tile == CRUS_SUB_SANCTIFY && target_uid <= -2;
    let dt = if is_sanctify_corpse_tile {
        (-target_uid - 2) as i64
    } else {
        dest_tile as i64
    };
    let is_sub = (kind == 10 && dest_tile >= 0)
        || (kind == 45 && dest_tile < -1)
        || matches!(kind, 65 | 66 | 67 | 68 | 69)
        || (kind == MON_CRUSADER_KIND && !is_sanctify_corpse_tile);
    let (mut dx, mut dy) = if is_sub {
        (dt, -1i64)
    } else if dt >= 0 && (dt as usize) < state.map.n_tiles {
        (
            state.map.pos_x[dt as usize] as i64,
            state.map.pos_y[dt as usize] as i64,
        )
    } else {
        (-1i64, -1i64)
    };
    if !is_sub && dx < 0 && dt >= 0 && map_h > 0 {
        let cx = dt / map_h;
        let cy = dt % map_h;
        if cx >= 0 && cx < map_w && cy >= 0 && cy < map_h {
            dx = cx;
            dy = cy;
        }
    }
    (dx, dy)
}
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

/// Stack size (16 MiB) for main server, HTTP request workers, and Rayon pool threads
/// to safely accommodate TensorRT FP16 C++ execution frames + multi-ply `FlatBattleState`.
const SERVER_THREAD_STACK_BYTES: usize = 16 * 1024 * 1024;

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
    audit_4table_tx: Option<SyncSender<String>>,
    enable_fast_screen: bool,
    fast_screen_p0: f64,
    fast_screen_p2_max: f64,
    fast_screen_v_win: f64,
    gate_mode: String,
    eb_z: f64,
    eb_min_adv: f64,
    default_tie_eps: f64,
    default_expected_afterstate: bool,
    wide_budget: bool,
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

/// Normalize live compact payload (`actors` or legacy `compact_state.units`) into a `serde_json::Value` directly
/// (zero `Value -> String -> Value` re-serialization roundtrip).
/// Fail-closed (>64 Scheme A): rejects `actors.len() > MAX_ACTORS` and missing `rootId` instead of truncating or defaulting to slot 0.
fn normalize_live_json(payload: &Value) -> Result<(Value, usize, Vec<Value>, i64, i64), String> {
    if let Some(Value::Array(actors_arr)) = payload.get("actors") {
        if actors_arr.is_empty() {
            return Err("empty_actors".to_string());
        }
        if actors_arr.len() > MAX_ACTORS {
            return Err(format!(
                "actors_overflow: {} > MAX_ACTORS ({})",
                actors_arr.len(),
                MAX_ACTORS
            ));
        }
        let root_id = val_i64(payload, "rootId", val_i64(payload, "actor_id", -1));
        let root_uid = if root_id >= 0 {
            actors_arr
                .iter()
                .position(|a| val_i64(a, "id", -2) == root_id)
                .ok_or_else(|| {
                    format!(
                        "root_actor_missing: rootId={} not found in {} actors",
                        root_id,
                        actors_arr.len()
                    )
                })?
        } else if let Some(raw_ruid) = payload.get("rootUid").and_then(|x| x.as_i64()) {
            if raw_ruid < 0 || (raw_ruid as usize) >= actors_arr.len() {
                return Err(format!(
                    "root_uid_out_of_range: rootUid={} n_actors={}",
                    raw_ruid,
                    actors_arr.len()
                ));
            }
            raw_ruid as usize
        } else {
            0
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
        // Only the live actor serializer can witness an actual last activation.
        // The compact compatibility protocol has no active-turn observation.
        if let Some(stamp) = payload.get("tqEmptyAt") {
            live_obj["tqEmptyAt"] = stamp.clone();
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
        for k in [
            "protocol_version",
            "defBad",
            "canSChain",
            "sChainThr",
            "canSBind",
            "sbUsed",
            "soulMarkId",
            "fireTiles",
            "frontTiles",
            "frontLimit",
            "miasmaTiles",
            "infectedTiles",
            "turnPrevTiles",
            "turnPrevTile",
            "isCamp",
            "isAmbush",
        ] {
            if let Some(val) = payload.get(k) {
                live_obj[k] = val.clone();
            }
        }
        return Ok((live_obj, root_uid, actors_arr.clone(), w, h));
    }

    let cs = payload.get("compact_state").unwrap_or(payload);
    let units = cs
        .get("units")
        .or_else(|| payload.get("units"))
        .and_then(|v| v.as_array())
        .cloned()
        .unwrap_or_default();
    if units.is_empty() {
        return Err("empty_actors".to_string());
    }
    if units.len() > MAX_ACTORS {
        return Err(format!(
            "actors_overflow: {} > MAX_ACTORS ({})",
            units.len(),
            MAX_ACTORS
        ));
    }
    let actor_ext_id = val_i64(payload, "actor_id", val_i64(cs, "rootId", -1));
    let mut actors = Vec::with_capacity(units.len());
    let mut root_uid = 0usize;
    let mut root_found = false;
    for (idx, u) in units.iter().enumerate() {
        let uid_val = val_i64(u, "id", val_i64(u, "uid", idx as i64));
        if actor_ext_id >= 0 && uid_val == actor_ext_id {
            root_uid = idx;
            root_found = true;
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
    if actor_ext_id >= 0 && !root_found {
        return Err(format!(
            "root_actor_missing: rootId={} not found in {} units",
            actor_ext_id,
            actors.len()
        ));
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
    if let Some(db) = payload.get("defBad").or_else(|| cs.get("defBad")).and_then(|x| x.as_i64()) {
        live_obj["defBad"] = json!(db);
    }
    if let Some(im) = payload.get("is_mirror").or_else(|| cs.get("is_mirror")).and_then(|x| x.as_bool()) {
        live_obj["is_mirror"] = json!(im);
    }
    if let Some(tpt) = payload.get("turnPrevTiles").or_else(|| cs.get("turnPrevTiles")).filter(|x| x.is_array()) {
        live_obj["turnPrevTiles"] = tpt.clone();
    }
    if let Some(tpt1) = payload.get("turnPrevTile").or_else(|| cs.get("turnPrevTile")).filter(|x| x.is_array()) {
        live_obj["turnPrevTile"] = tpt1.clone();
    }
    for key in ["frontTiles","frontLimit"] {
        if let Some(x) = payload.get(key).or_else(|| cs.get(key)) {live_obj[key] = x.clone();}
    }
    if let Some(mt) = payload.get("miasmaTiles").or_else(|| cs.get("miasmaTiles")).filter(|x| x.is_array()) {
        live_obj["miasmaTiles"] = mt.clone();
    }
    if let Some(it) = payload.get("infectedTiles").or_else(|| cs.get("infectedTiles")).filter(|x| x.is_array()) {
        live_obj["infectedTiles"] = it.clone();
    }
    if let Some(ic) = payload.get("isCamp").or_else(|| cs.get("isCamp")) {
        live_obj["isCamp"] = ic.clone();
    }
    if let Some(ia) = payload.get("isAmbush").or_else(|| cs.get("isAmbush")) {
        live_obj["isAmbush"] = ia.clone();
    }
    Ok((live_obj, root_uid, actors, w, h))
}

/// 1:1 port of `tools/headless_bb/rollout_server.py::evaluate_plan_b_rust_gpu`.
fn evaluate_plan_b_gen81(payload: &Value, req_body_bytes: usize, default_budget_ms: i64, st: &ServerState, max_sims: u32) -> Value {
    let t0 = Instant::now();
    let wide_budget = val_bool(payload, "wide_budget", val_bool(payload, "wideBudget", st.wide_budget));
    let max_budget_cap = if wide_budget { 4000 } else { 1050 };
    let eff_default_budget = if wide_budget && default_budget_ms == 500 {
        DEFAULT_WIDE_ROUTINE_BUDGET_MS
    } else {
        default_budget_ms
    };
    let raw_budget_ms = val_i64(payload, "budget_ms", eff_default_budget);
    // When server runs with --wide-budget and an older client still sends default 500ms, upgrade to tiered routine default (700ms).
    let budget_ms = if st.wide_budget && raw_budget_ms == 500 {
        DEFAULT_WIDE_ROUTINE_BUDGET_MS
    } else {
        raw_budget_ms
    }
    .clamp(15, max_budget_cap);
    let n_beliefs = val_i64(payload, "n_beliefs", 16).clamp(2, 16) as usize;
    let mode_macro = val_bool(payload, "mode_macro", false);
    let fallback_regime = val_i64(payload, "fallback_regime", 0).clamp(0, 3) as usize;
    let rng_seed = (val_i64(payload, "crn_seed", val_i64(payload, "rng_seed", 79001)) & 0x7FFF_FFFF) as u64;
    let pure_plan_b_mode = val_bool(payload, "pure_plan_b_mode", DEFAULT_PURE_PLAN_B_MODE);
    let tie_eps = val_f64(payload, "tie_eps", st.default_tie_eps);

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
            "consensus_top1": false,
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

    let (live_val, root_uid, actors_list, map_w, map_h) = match normalize_live_json(payload) {
        Ok(norm) => norm,
        Err(e) => {
            return json!({
                "ok": false,
                "error": e,
                "fallback": "plan_a",
            });
        }
    };
    let payload_bytes = req_body_bytes;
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
            "consensus_top1": false,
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

    let (mut state, parsed_ruid, skill_maps) = match parse_live_public_value_with_skill_maps(&live_val, rng_seed) {
        Ok(parsed) => parsed,
        Err(e) => {
            return json!({
                "ok": false,
                "error": format!("parse_live_public_json: {e}"),
                "fallback": "plan_a",
            });
        }
    };
    if !mode_macro && (state.critical_budget_ms == 0 || wide_budget) && budget_ms >= 480 {
        let def_crit = if wide_budget {
            DEFAULT_WIDE_HEAVY_CRISIS_BUDGET_MS as i64
        } else {
            DEFAULT_CRITICAL_BUDGET_MS
        };
        let req_crit = val_i64(payload, "critical_budget_ms", val_i64(payload, "criticalBudgetMs", def_crit));
        let eff_crit = if st.wide_budget && req_crit == DEFAULT_CRITICAL_BUDGET_MS {
            DEFAULT_WIDE_HEAVY_CRISIS_BUDGET_MS as i64
        } else {
            req_crit
        };
        if eff_crit > budget_ms {
            state.critical_budget_ms = eff_crit.clamp(0, max_budget_cap) as u16;
        }
    }
    let has_full_map_tiles = live_val.get("map").is_some()
        && live_val.get("tiles").and_then(|x| x.as_array()).is_some();
    let use_ruid = if has_full_map_tiles && root_uid < state.n_actors {
        root_uid
    } else {
        parsed_ruid
    };
    let req_root_id = val_i64(payload, "rootId", val_i64(payload, "actor_id", -1));
    let resolved_root_id = actors_list
        .get(use_ruid)
        .map(|a| val_i64(a, "id", -1))
        .unwrap_or(-1);
    if req_root_id >= 0 && resolved_root_id != req_root_id {
        return json!({
            "ok": false,
            "error": format!(
                "root_actor_mismatch: requested rootId={} resolved_id={}",
                req_root_id, resolved_root_id
            ),
            "fallback": "plan_a",
        });
    }

    let leaf_m = val_i64(payload, "leaf_mode", DEFAULT_LEAF_MODE as i64) as u8;
    let leaf_w = val_f64(payload, "leaf_blend_w", DEFAULT_LEAF_BLEND_W as f64) as f32;
    let leaf_h = val_i64(payload, "leaf_horizon", DEFAULT_LEAF_HORIZON as i64) as u16;
    let default_d = if budget_ms >= 220 { DEFAULT_LIVE_PUCT_MAX_DEPTH } else { DEFAULT_PUCT_MAX_DEPTH };
    let puct_d = val_i64(payload, "puct_max_depth", default_d as i64) as u8;
    let use_int_nn = val_bool(payload, "use_internal_nn_priors", DEFAULT_USE_INTERNAL_NN_PRIORS);
    let en_min = val_bool(payload, "enable_enemy_min_nodes", DEFAULT_ENABLE_ENEMY_MIN_NODES);
    let en_aggro = val_i64(payload, "enemy_aggro_mode", DEFAULT_ENEMY_AGGRO_MODE as i64) as u8;

    let debug_4table = val_bool(payload, "debug_4table", false) || val_bool(payload, "dump_4table", false);
    let want_4table = !mode_macro && (debug_4table || st.audit_4table_tx.is_some());
    // Shared Rust Plan B decision core (1:1 identical with offline pure-Rust evaluator `plan_b_eval.rs`)!
    let dec_cfg = PlanBDecisionConfig {
        budget_ms,
        max_sims,
        n_beliefs,
        mode_macro,
        fallback_regime,
        rng_seed,
        pure_plan_b_mode,
        tie_eps,
        accept_margin,
        non_pale_macro_mode: non_pale_macro_mode.to_string(),
        leaf_mode: leaf_m,
        leaf_blend_w: leaf_w,
        leaf_horizon: leaf_h,
        puct_max_depth: puct_d,
        use_internal_nn_priors: use_int_nn,
        enable_enemy_min_nodes: en_min,
        enemy_aggro_mode: en_aggro,
        mentor_k_mult: DEFAULT_MENTOR_K_MULT,
        ranker_ready: st.ranker_ready,
        scale_dynamic_budget: true,
        is_crisis_override: false,
        enable_fast_screen: val_bool(payload, "enable_fast_screen", st.enable_fast_screen),
        fast_screen_p0: val_f64(payload, "fast_screen_p0", st.fast_screen_p0),
        fast_screen_p2_max: val_f64(payload, "fast_screen_p2_max", st.fast_screen_p2_max),
        fast_screen_v_win: val_f64(payload, "fast_screen_v_win", st.fast_screen_v_win),
        gate_mode: payload
            .get("gate_mode")
            .and_then(|v| v.as_str())
            .unwrap_or(&st.gate_mode)
            .to_string(),
        eb_z: val_f64(payload, "eb_z", st.eb_z),
        eb_min_adv: val_f64(payload, "eb_min_adv", st.eb_min_adv),
        s2_brake_slot: val_bool(payload, "s2_brake_slot", DEFAULT_S2_BRAKE_SLOT),
        s2_halving: val_bool(payload, "s2_halving", DEFAULT_S2_HALVING),
        s2_contact_coverage: val_bool(payload, "s2_contact_coverage", DEFAULT_S2_CONTACT_COVERAGE),
        s2_sym_crn: val_bool(payload, "s2_sym_crn", DEFAULT_S2_SYM_CRN),
        s2_var_ucb: val_bool(payload, "s2_var_ucb", DEFAULT_S2_VAR_UCB),
        core_tiebreak: val_bool(payload, "core_tiebreak", DEFAULT_CORE_TIEBREAK),
        phase_eb: val_bool(payload, "phase_eb", DEFAULT_PHASE_EB),
        wide_budget,
        capture_4table: want_4table,
        expected_afterstate: payload
            .get("expected_afterstate")
            .and_then(|v| v.as_bool())
            .or(Some(st.default_expected_afterstate)),
    };
    #[cfg(feature = "decision-trace")]
    if debug_4table && use_ruid < state.n_actors {
        headless_bb_rs::search::begin_wait_trace(&mut state, use_ruid);
    }
    let dec = decide_plan_b_on_state(&state, use_ruid, &dec_cfg);
    let mut best_idx = dec.best_idx;
    let eff_cand = dec.materialized_cand.unwrap_or(dec.best_cand);
    let mut base_materialized = dec.base_materialized;
    let mut best_kind = eff_cand.kind;
    let mut best_target_uid = eff_cand.target_uid as i64;
    let mut best_dest_tile = eff_cand.dest_tile as i64;
    let regime_idx = dec.regime_idx;
    let active_regime = dec.active_regime;
    let switched = dec.switched;
    let mut override_active = dec.override_active;
    let park_after_move = dec.park_after_move;
    let gap = dec.gap;
    let combined = dec.combined;
    let cand_q = dec.cand_q;
    let nn_probs = dec.nn_probs;
    let nn_val = dec.nn_val;
    let nn_ms = dec.nn_ms;

    let mut target_ext_id = if best_kind == 70 {
        // Bomb subtype (0=fire, 1=daze, 2=smoke, 3=acid, 4=holy, 5=grave_chill)
        best_target_uid
    } else if best_kind == 24 {
        // Summon targets an empty tile, never an actor index
        -1
    } else if best_target_uid >= 0 && (best_target_uid as usize) < actors_list.len() {
        val_i64(&actors_list[best_target_uid as usize], "id", -1)
    } else {
        -1
    };

    let selected_skill_id = if use_ruid < state.n_actors {
        skill_maps
            .get(use_ruid)
            .map(|m| m.resolve_selected_skill_id(&state.actors[use_ruid], &eff_cand))
            .unwrap_or_default()
    } else {
        String::new()
    };
    // Gen 88 Round 6 / Round 8 (#105): Never emit an empty/phantom pet-unleash or empty primary-attack skill command.
    if (override_active && best_kind == 71 && selected_skill_id.is_empty())
        || ((override_active || base_materialized)
            && matches!(best_kind, ATTACK_PRIMARY_KIND | STEP_AND_ATTACK_KIND)
            && selected_skill_id.is_empty()
            && use_ruid < state.n_actors
            && (state.actors[use_ruid].flags2 & FL2_LIVE_SKILLS) != 0)
    {
        override_active = false;
        base_materialized = false;
        best_idx = 0;
        best_kind = 0;
        best_target_uid = -1;
        best_dest_tile = -1;
        target_ext_id = -1;
    }

    // Resolve optional same-turn PV `follow_up` into JSON (zero impact when absent).
    let follow_up_json: Value = if let Some((fc, fv, ftot)) = dec.follow_up {
        let f_kind = fc.kind;
        let f_tu = fc.target_uid as i64;
        let f_tid = if f_kind == 70 {
            f_tu
        } else if f_kind == 24 {
            -1
        } else if f_tu >= 0 && (f_tu as usize) < actors_list.len() {
            val_i64(&actors_list[f_tu as usize], "id", -1)
        } else {
            -1
        };
        let f_sid = if use_ruid < state.n_actors {
            skill_maps
                .get(use_ruid)
                .map(|m| m.resolve_selected_skill_id(&state.actors[use_ruid], &fc))
                .unwrap_or_default()
        } else {
            String::new()
        };
        let (fx, fy) = resolve_wire_dest_xy(
            &state,
            map_w,
            map_h,
            f_kind,
            fc.target_uid,
            fc.dest_tile,
        );
        if matches!(f_kind, ATTACK_PRIMARY_KIND | STEP_AND_ATTACK_KIND)
            && f_sid.is_empty()
            && use_ruid < state.n_actors
            && (state.actors[use_ruid].flags2 & FL2_LIVE_SKILLS) != 0
        {
            Value::Null
        } else {
            // #119: Emit exact conditional follow-up plan metadata from `resolve_scheme_a_plan`
            // (explicit `conditional`, `requires_kill_refund`, no-refund `exp_base_ap`, honest `exp_ap_deficit`).
            let fm = dec.follow_up_meta;
            json!({
                "action_kind": atomic_kind_name(f_kind),
                "skill_id": f_sid,
                "best_kind": f_kind,
                "target_ext_id": f_tid,
                "dest_x": fx,
                "dest_y": fy,
                "park_after_move": park_after_move,
                "visits": fv,
                "total_visits": ftot,
                "conditional": fm.conditional,
                "requires_kill_refund": fm.requires_kill_refund,
                "exp_base_ap": fm.base_ap_no_refund,
                "exp_ap_deficit": fm.ap_deficit,
                "fu_req_ap": fm.req_ap,
                "fu_req_fat": fm.req_fat,
                "probe_berserk_fired": fm.probe_berserk_fired,
            })
        }
    } else {
        Value::Null
    };
    let follow_up_kind_str: &str = follow_up_json
        .get("action_kind")
        .and_then(|v| v.as_str())
        .unwrap_or("");

    let (dest_x, dest_y) = resolve_wire_dest_xy(
        &state,
        map_w,
        map_h,
        best_kind,
        best_target_uid as i16,
        best_dest_tile as i16,
    );

    if let Some(ref tx) = st.telemetry_tx {
        let root_ap = actors_list.get(root_uid).map(|ra| val_i64(ra, "ap", -1)).unwrap_or(-1);
        let root_ext = actors_list.get(root_uid).map(|ra| val_i64(ra, "id", root_uid as i64)).unwrap_or(root_uid as i64);
        let rec_line = json!({
            "round": cur_round,
            "rootId": root_ext,
            "ap": root_ap,
            "mode_macro": mode_macro,
            "action_kind": atomic_kind_name(best_kind),
            "override_active": override_active,
            "live": &live_val,
        })
        .to_string();
        let _ = tx.try_send(rec_line);
    }
    if let Some(ref dtx) = st.live_diff_tx {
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
            "base_materialized": base_materialized,
            "park_after_move": park_after_move,
            "follow_up_kind": follow_up_kind_str,
            "consensus_top1": dec.consensus_top1,
            "action_kind_id": best_kind,
            "action_kind": atomic_kind_name(best_kind),
            "skill_id": selected_skill_id,
            "best_idx": best_idx,
            "target_uid": best_target_uid,
            "target_id": target_ext_id,
            "dest_tile": best_dest_tile,
            "dest_x": dest_x,
            "dest_y": dest_y,
            "crn_seed": rng_seed,
            "total_sims": dec.total_sims,
            "elapsed_ms": round_dec(t0.elapsed().as_secs_f64() * 1000.0, 2),
            "live": &live_val,
        })
        .to_string();
        let _ = dtx.try_send(diff_line);
    }

    let elapsed_ms = round_dec(t0.elapsed().as_secs_f64() * 1000.0, 2);
    let scores_r: Vec<f64> = combined.iter().map(|&x| round_dec(x, 3)).collect();
    let cand_q_r: Vec<f64> = cand_q.iter().map(|&x| round_dec(x, 3)).collect();
    let focus_target_id = if target_ext_id >= 0
        && !matches!(best_kind, 14 | 18 | 24 | 66 | 69 | 70 | 79 | 84 | 90 | 91 | 105)
    {
        target_ext_id
    } else {
        val_i64(payload, "squadFocusId", -1)
    };
    let line_anchor = if dest_x >= 0 && matches!(best_kind, 15 | 16 | 46 | 47 | 48 | 55 | 56 | 105) {
        dest_x
    } else {
        val_i64(payload, "squadLine", 0)
    };

    let mut resp = json!({
        "ok": true,
        "engine": st.engine_tag,
        "ep": st.ep_name,
        "resolved_root_id": resolved_root_id,
        "root_uid": use_ruid,
        "mode_macro": mode_macro,
        "active_regime": active_regime,
        "regime_idx": regime_idx,
        "switched": switched,
        "override_active": override_active,
        "base_materialized": base_materialized,
        "park_after_move": park_after_move,
        "follow_up": follow_up_json,
        "consensus_top1": dec.consensus_top1,
        "action_kind": atomic_kind_name(best_kind),
        "skill_id": selected_skill_id,
        "best_idx": best_idx,
        "best_kind": best_kind,
        "best_target_uid": best_target_uid,
        "target_ext_id": target_ext_id,
        "best_dest_tile": best_dest_tile,
        "dest_x": dest_x,
        "dest_y": dest_y,
        "focus_target_id": focus_target_id,
        "line_anchor": line_anchor,
        "critical_ext": dec.critical_ext,
        "max_depth": dec.max_depth_reached,
        "min_nodes_expanded": dec.min_nodes_expanded,
        "gap": round_dec(gap, 3),
        "scores": scores_r,
        "cand_q": cand_q_r,
        "cand_visits": dec.cand_visits,
        "nn_probs": nn_probs,
        "nn_value": round_dec(nn_val, 4),
        "nn_ms": round_dec(nn_ms, 2),
        "total_sims": dec.total_sims,
        "payload_bytes": payload_bytes,
        "elapsed_ms": elapsed_ms,
    });
    if want_4table && use_ruid < state.n_actors {
        let ra = &state.actors[use_ruid];
        let smap = skill_maps.get(use_ruid);
        let cand_to_json = |c: &CandidateAction| -> Value {
            let ck = c.kind;
            let ctu = c.target_uid as i64;
            let tid_ext = if ck == 70 {
                ctu
            } else if ck == 24 {
                -1
            } else if ctu >= 0 && (ctu as usize) < actors_list.len() {
                val_i64(&actors_list[ctu as usize], "id", -1)
            } else {
                -1
            };
            let (cx, cy) = resolve_wire_dest_xy(
                &state,
                map_w,
                map_h,
                ck,
                c.target_uid,
                c.dest_tile,
            );
            let sid = smap
                .map(|m| m.resolve_selected_skill_id(ra, c))
                .unwrap_or_default();
            json!({
                "kind": ck,
                "slot": c.slot_idx,
                "dest": c.dest_tile,
                "uid": c.target_uid,
                "action": atomic_kind_name(ck),
                "skill_id": sid,
                "target_id": tid_ext,
                "tile_x": cx,
                "tile_y": cy,
                "prio_q": c.prio_q,
            })
        };
        let pre_json: Vec<Value> = dec.pre_prune_cands.iter().map(&cand_to_json).collect();
        let search_json: Vec<Value> = dec.search_cands.iter().map(&cand_to_json).collect();
        if let Some(ref atx) = st.audit_4table_tx {
            let ts_ms = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_millis() as u64)
                .unwrap_or(0);
            let root_ext = actors_list
                .get(root_uid)
                .map(|ra_v| val_i64(ra_v, "id", root_uid as i64))
                .unwrap_or(root_uid as i64);
            let live_legal = payload
                .get("liveLegal")
                .or_else(|| payload.get("compact_state").and_then(|cs| cs.get("liveLegal")))
                .cloned()
                .unwrap_or_else(|| json!([]));
            let rec_4t = json!({
                "type": "decision",
                "ts_ms": ts_ms,
                "req_id": val_i64(payload, "req_id", -1),
                "round": cur_round,
                "actor_id": root_ext,
                "root_uid": use_ruid,
                "root_ap": ra.ap,
                "root_n_slots": ra.n_skill_slots,
                "override_active": override_active,
                "base_materialized": base_materialized,
                "park_after_move": park_after_move,
                "follow_up_kind": follow_up_kind_str,
                "consensus_top1": dec.consensus_top1,
                "fast_screened": dec.fast_screened,
                "chosen": {
                    "kind": best_kind,
                    "action": atomic_kind_name(best_kind),
                    "skill_id": selected_skill_id,
                    "target_id": target_ext_id,
                    "tile_x": dest_x,
                    "tile_y": dest_y,
                    "gap": round_dec(gap, 3),
                },
                "total_sims": dec.total_sims,
                "elapsed_ms": elapsed_ms,
                "table1_live_legal": live_legal,
                "request": payload,
                "result": &resp,
                "base_probe": headless_bb_rs::policy::probe_regime_base_action(
                    &state.clone_public_belief(rng_seed, false), use_ruid, fallback_regime as u8
                ).as_ref().map(&cand_to_json),
                "table2_rust_pre_prune": pre_json,
                "table3_rust_search_cands": search_json,
            })
            .to_string();
            let _ = atx.try_send(rec_4t);
        }
        if debug_4table {
            #[cfg(feature = "decision-trace")]
            {
                let public = state.clone_public_belief(rng_seed, false);
                let action = headless_bb_rs::policy::probe_regime_base_action(&public, use_ruid, fallback_regime as u8);
                resp["base_probe"] = action.as_ref().map(&cand_to_json).unwrap_or(Value::Null);
                resp["shared_with_base"] = headless_bb_rs::search::base_binding().as_ref().map(&cand_to_json).unwrap_or(Value::Null);
                resp["wait_trace"] = headless_bb_rs::search::wait_report(
                    &state, use_ruid, &dec.search_cands, action, fallback_regime as u8, rng_seed, en_aggro);
            }
            resp["rust_pre_prune"] = json!(pre_json);
            resp["rust_post_prune"] = json!(search_json);
            resp["root_actor_parsed"] = json!({
                "ap": ra.ap,
                "ap_max": ra.ap_max,
                "dynamic_ap_max": ra.dynamic_ap_max(),
                "hp": ra.hp,
                "hp_max": ra.hp_max,
                "fat_rec": ra.fat_rec,
                "vision": ra.vision,
                "effective_vision": ra.effective_vision(),
                "reach": ra.reach,
                "effective_reach": ra.effective_reach(0),
                "init": ra.init,
                "base_init": ra.base_init,
                "vigilant_ap_bonus": ra.vigilant_ap_bonus,
                "frenzy_ap_bonus": ra.frenzy_ap_bonus,
                "frenzy_pending_ap": ra.frenzy_pending_ap,
                "unstoppable_stacks": ra.unstoppable_stacks,
                "n_skill_slots": ra.n_skill_slots,
            });
        }
    }
    resp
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
    let _ = stream.set_read_timeout(Some(Duration::from_secs(120)));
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
                    "caps": ["flight1", "faction1"],
                    "engine": st.engine_tag,
                    "model": st.engine_tag,
                    "protocol_version": GEN88_PROTOCOL_VERSION,
                    "rules_version": "gen88.0_9_3.v1",
                    "ep": st.ep_name,
                    "rust_ready": true,
                    "ranker_ready": st.ranker_ready,
                    "enemy_bc_loaded": st.enemy_bc_loaded,
                    "expected_afterstate": st.default_expected_afterstate,
                    "standalone": true,
                    "telemetry_enabled": st.telemetry_tx.is_some(),
                    "audit_4table": st.audit_4table_tx.is_some(),
                    "pid": std::process::id(),
                    "wide_budget": st.wide_budget,
                    "hard_cap_ms": if st.wide_budget { 4000 } else { 1000 },
                    "client_timeout_ms": if st.wide_budget { 5000 } else { 1500 },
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
            "POST" if path.starts_with("/plan_b_audit") => {
                match serde_json::from_slice::<Value>(&body_bytes) {
                    Ok(audit_val) => {
                        if let Some(ref atx) = st.audit_4table_tx {
                            let ts_ms = SystemTime::now()
                                .duration_since(UNIX_EPOCH)
                                .map(|d| d.as_millis() as u64)
                                .unwrap_or(0);
                            let line = json!({
                                "type": "exec_audit",
                                "ts_ms": ts_ms,
                                "req_id": val_i64(&audit_val, "req_id", -1),
                                "actor_id": val_i64(&audit_val, "actor_id", -1),
                                "round": val_i64(&audit_val, "round", 0),
                                "table4_actual_exec": audit_val,
                            })
                            .to_string();
                            let _ = atx.try_send(line);
                        }
                        send_http_json(&mut write_stream, 200, "OK", &json!({"ok": true}), keep_alive)
                    }
                    Err(e) => send_http_json(
                        &mut write_stream,
                        400,
                        "Bad Request",
                        &json!({"ok": false, "error": format!("invalid audit json: {e}")}),
                        keep_alive,
                    ),
                }
            }
            "POST" if path.starts_with("/plan_b_decide") || path.starts_with("/rollout_eval") => {
                let default_budget = if path.starts_with("/rollout_eval") { 360 } else { 500 };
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
                                Err(TryLockError::Poisoned(pe)) => {
                                    eprintln!("[PlanB] WARNING: recovered poisoned plan_b_lock");
                                    guard_opt = Some(pe.into_inner());
                                    break;
                                }
                                Err(TryLockError::WouldBlock) => {
                                    if Instant::now() >= deadline {
                                        break;
                                    }
                                    thread::sleep(Duration::from_millis(2));
                                }
                            }
                        }
                        if let Some(_guard) = guard_opt {
                            let eval_t0 = Instant::now();
                            let out = match panic::catch_unwind(AssertUnwindSafe(|| {
                                evaluate_plan_b_gen81(&payload, body_bytes.len(), default_budget, &st, 0)
                            })) {
                                Ok(val) => val,
                                Err(panic_payload) => {
                                    let msg = if let Some(s) = panic_payload.downcast_ref::<&str>() {
                                        (*s).to_string()
                                    } else if let Some(s) = panic_payload.downcast_ref::<String>() {
                                        s.clone()
                                    } else {
                                        "unknown_panic".to_string()
                                    };
                                    eprintln!("[PlanB] ERROR: recovered panic in evaluate_plan_b_gen81: {msg}");
                                    json!({
                                        "ok": false,
                                        "error": format!("internal_panic: {msg}"),
                                        "elapsed_ms": round_dec(eval_t0.elapsed().as_secs_f64() * 1000.0, 2),
                                    })
                                }
                            };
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
    let _ = evaluate_plan_b_gen81(&sample, 0, 120, st, 0);
    let r = evaluate_plan_b_gen81(&sample, 0, 160, st, 0);
    if !val_bool(&r, "ok", false) {
        return Err(format!("self-test failed: {r}"));
    }
    println!(
        "[Self-Test] Gen 88 Plan B PASS: engine={} ep={} exp_after={} elapsed={}ms nn={}ms sims={} maxD={} act={}",
        r.get("engine").and_then(|v| v.as_str()).unwrap_or("?"),
        r.get("ep").and_then(|v| v.as_str()).unwrap_or("?"),
        st.default_expected_afterstate,
        val_f64(&r, "elapsed_ms", 0.0),
        val_f64(&r, "nn_ms", 0.0),
        val_i64(&r, "total_sims", 0),
        val_i64(&r, "max_depth", 0),
        r.get("action_kind").and_then(|v| v.as_str()).unwrap_or("base"),
    );
    Ok(())
}

fn main() {
    let _ = rayon::ThreadPoolBuilder::new()
        .thread_name(|i| format!("plan_b_worker_{i}"))
        .stack_size(SERVER_THREAD_STACK_BYTES)
        .build_global();

    let handle = thread::Builder::new()
        .name("plan_b_main".to_string())
        .stack_size(SERVER_THREAD_STACK_BYTES)
        .spawn(server_main)
        .expect("failed to spawn 16 MiB plan_b_main thread");

    if handle.join().is_err() {
        eprintln!("[AI] FATAL: plan_b_main thread panicked.");
        std::process::exit(1);
    }
}

fn server_main() {
    let mut host = "127.0.0.1".to_string();
    let mut port: u16 = 18765;
    let mut model_arg: Option<String> = None;
    let mut head_arg: Option<String> = None;
    let mut ebc_arg: Option<String> = None;
    let mut disable_ebc = std::env::var("BB_DISABLE_EBC").map(|s| s.trim() == "1").unwrap_or(false);
    let mut dll_arg: Option<String> = None;
    let mut telemetry_dir_arg: Option<String> = None;
    let mut live_diff_arg: Option<String> = std::env::var("BB_LIVE_DIFF_LOG").ok().filter(|s| !s.trim().is_empty());
    let mut audit_4table_arg: Option<String> = std::env::var("BB_AUDIT_4TABLE_LOG").ok().filter(|s| !s.trim().is_empty());
    let mut force_cpu = false;
    let mut self_test_only = false;
    let mut replay_cap = None;
    let mut enable_fast_screen = DEFAULT_ENABLE_FAST_SCREEN;
    let mut fast_screen_p0 = DEFAULT_FAST_SCREEN_P0;
    let mut fast_screen_p2_max = DEFAULT_FAST_SCREEN_P2_MAX;
    let mut fast_screen_v_win = DEFAULT_FAST_SCREEN_V_WIN;
    let mut gate_mode = DEFAULT_GATE_MODE.to_string();
    let mut eb_z = DEFAULT_EB_Z;
    let mut eb_min_adv = DEFAULT_EB_MIN_ADV;
    let mut default_tie_eps = DEFAULT_PURE_PLAN_B_TIE_EPS;
    // Production deployment enables Track 2 tiered wide budget (2-4s, 5000ms dynamic /health handshake) by default;
    // pass `--standard-budget` or `--no-wide-budget` to force legacy 500/1000/1500ms mode.
    let mut wide_budget = true;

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
            "--audit-4table" if i + 1 < args.len() => {
                audit_4table_arg = Some(args[i + 1].clone());
                i += 2;
            }
            "--cpu" => {
                force_cpu = true;
                i += 1;
            }
            "--replay-stdin" => {
                // Offline only. HTTP callers cannot override the time budget with a simulation cap.
                replay_cap = Some(args.get(i + 1).and_then(|v| v.parse::<u32>().ok())
                    .unwrap_or_else(|| { eprintln!("--replay-stdin requires a simulation cap (0 for timed)"); std::process::exit(2) }));
                self_test_only = true;
                i += 2;
            }
            "--self-test" => {
                self_test_only = true;
                i += 1;
            }
            "--enable-fast-screen" => {
                enable_fast_screen = true;
                i += 1;
            }
            "--no-fast-screen" => {
                enable_fast_screen = false;
                i += 1;
            }
            "--fast-screen-p0" if i + 1 < args.len() => {
                fast_screen_p0 = args[i + 1].parse().unwrap_or(DEFAULT_FAST_SCREEN_P0);
                i += 2;
            }
            "--fast-screen-p2-max" if i + 1 < args.len() => {
                fast_screen_p2_max = args[i + 1].parse().unwrap_or(DEFAULT_FAST_SCREEN_P2_MAX);
                i += 2;
            }
            "--fast-screen-v-win" if i + 1 < args.len() => {
                fast_screen_v_win = args[i + 1].parse().unwrap_or(DEFAULT_FAST_SCREEN_V_WIN);
                i += 2;
            }
            "--gate-mode" if i + 1 < args.len() => {
                gate_mode = args[i + 1].clone();
                i += 2;
            }
            "--eb-z" if i + 1 < args.len() => {
                eb_z = args[i + 1].parse().unwrap_or(DEFAULT_EB_Z);
                i += 2;
            }
            "--eb-min-adv" if i + 1 < args.len() => {
                eb_min_adv = args[i + 1].parse().unwrap_or(DEFAULT_EB_MIN_ADV);
                i += 2;
            }
            "--tie-eps" if i + 1 < args.len() => {
                default_tie_eps = args[i + 1].parse().unwrap_or(DEFAULT_PURE_PLAN_B_TIE_EPS);
                i += 2;
            }
            "--wide-budget" => {
                wide_budget = true;
                i += 1;
            }
            "--standard-budget" | "--no-wide-budget" => {
                wide_budget = false;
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
    println!(" Battle Brothers Gen 88 Plan B AI Coprocessor (Standalone Rust)");
    println!("=================================================================");

    let force_g82 = std::env::var("BB_FORCE_GEN82").map(|s| s.trim() == "1").unwrap_or(false);
    let force_g84 = std::env::var("BB_FORCE_GEN84").map(|s| s.trim() == "1").unwrap_or(false);
    let force_g85 = std::env::var("BB_FORCE_GEN85").map(|s| s.trim() == "1").unwrap_or(false);
    let force_g86 = std::env::var("BB_FORCE_GEN86").map(|s| s.trim() == "1").unwrap_or(false);
    let force_g87 = std::env::var("BB_FORCE_GEN87").map(|s| s.trim() == "1").unwrap_or(false);
    let force_g88 = std::env::var("BB_FORCE_GEN88").map(|s| s.trim() == "1").unwrap_or(false);
    let (model_path, head_path, gen_tag) = if model_arg.is_some() || head_arg.is_some() {
        let mp = find_model_file(model_arg.as_deref(), &exe_dir, "gen92_afterstate.onnx")
            .or_else(|| find_model_file(model_arg.as_deref(), &exe_dir, "gen91_afterstate.onnx"))
            .or_else(|| find_model_file(model_arg.as_deref(), &exe_dir, "gen90_afterstate.onnx"))
            .or_else(|| find_model_file(model_arg.as_deref(), &exe_dir, "gen89_afterstate.onnx"))
            .or_else(|| find_model_file(model_arg.as_deref(), &exe_dir, "gen88_afterstate.onnx"))
            .or_else(|| find_model_file(model_arg.as_deref(), &exe_dir, "gen87_afterstate.onnx"))
            .or_else(|| find_model_file(model_arg.as_deref(), &exe_dir, "gen86_afterstate.onnx"))
            .or_else(|| find_model_file(model_arg.as_deref(), &exe_dir, "gen85_afterstate.onnx"))
            .or_else(|| find_model_file(model_arg.as_deref(), &exe_dir, "gen84_afterstate_10m.onnx"))
            .or_else(|| find_model_file(model_arg.as_deref(), &exe_dir, "gen83_afterstate_9m.onnx"))
            .or_else(|| find_model_file(model_arg.as_deref(), &exe_dir, "gen82_afterstate_9m.onnx"))
            .or_else(|| find_model_file(model_arg.as_deref(), &exe_dir, "gen81_afterstate_4m.onnx"));
        let hp = find_model_file(head_arg.as_deref(), &exe_dir, "gen92_afterstate_head.bin")
            .or_else(|| find_model_file(head_arg.as_deref(), &exe_dir, "gen91_afterstate_head.bin"))
            .or_else(|| find_model_file(head_arg.as_deref(), &exe_dir, "gen90_afterstate_head.bin"))
            .or_else(|| find_model_file(head_arg.as_deref(), &exe_dir, "gen89_afterstate_head.bin"))
            .or_else(|| find_model_file(head_arg.as_deref(), &exe_dir, "gen88_afterstate_head.bin"))
            .or_else(|| find_model_file(head_arg.as_deref(), &exe_dir, "gen87_afterstate_head.bin"))
            .or_else(|| find_model_file(head_arg.as_deref(), &exe_dir, "gen86_afterstate_head.bin"))
            .or_else(|| find_model_file(head_arg.as_deref(), &exe_dir, "gen85_afterstate_head.bin"))
            .or_else(|| find_model_file(head_arg.as_deref(), &exe_dir, "gen84_afterstate_head.bin"))
            .or_else(|| find_model_file(head_arg.as_deref(), &exe_dir, "gen83_afterstate_head.bin"))
            .or_else(|| find_model_file(head_arg.as_deref(), &exe_dir, "gen82_afterstate_head.bin"))
            .or_else(|| find_model_file(head_arg.as_deref(), &exe_dir, "gen81_afterstate_head.bin"));
        let gt = mp
            .as_ref()
            .map(|p| {
                let s = p.to_string_lossy().to_ascii_lowercase();
                if s.contains("gen92") || s.contains("g92") {
                    "gen92"
                } else if s.contains("gen91") || s.contains("g91") {
                    "gen91"
                } else if s.contains("gen90") || s.contains("g90") {
                    "gen90"
                } else if s.contains("gen89") || s.contains("g89") {
                    "gen89"
                } else if s.contains("gen88") {
                    "gen88"
                } else if s.contains("gen87") {
                    "gen87"
                } else if s.contains("gen86") {
                    "gen86"
                } else if s.contains("gen85") {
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
        && !force_g85
        && !force_g86
        && !force_g87
        && !force_g88
        && find_model_file(None, &exe_dir, "gen92_afterstate.onnx").is_some()
        && find_model_file(None, &exe_dir, "gen92_afterstate_head.bin").is_some()
    {
        (
            find_model_file(None, &exe_dir, "gen92_afterstate.onnx"),
            find_model_file(None, &exe_dir, "gen92_afterstate_head.bin"),
            "gen92",
        )
    } else if !force_g82
        && !force_g84
        && !force_g85
        && !force_g86
        && !force_g87
        && !force_g88
        && find_model_file(None, &exe_dir, "gen88_afterstate.onnx").is_some()
        && find_model_file(None, &exe_dir, "gen92_afterstate_head.bin").is_some()
    {
        (
            find_model_file(None, &exe_dir, "gen88_afterstate.onnx"),
            find_model_file(None, &exe_dir, "gen92_afterstate_head.bin"),
            "gen92",
        )
    } else if !force_g82
        && !force_g84
        && !force_g85
        && !force_g86
        && !force_g87
        && !force_g88
        && find_model_file(None, &exe_dir, "gen91_afterstate.onnx").is_some()
        && find_model_file(None, &exe_dir, "gen91_afterstate_head.bin").is_some()
    {
        (
            find_model_file(None, &exe_dir, "gen91_afterstate.onnx"),
            find_model_file(None, &exe_dir, "gen91_afterstate_head.bin"),
            "gen91",
        )
    } else if !force_g82
        && !force_g84
        && !force_g85
        && !force_g86
        && !force_g87
        && !force_g88
        && find_model_file(None, &exe_dir, "gen89_afterstate.onnx").is_some()
        && find_model_file(None, &exe_dir, "gen89_afterstate_head.bin").is_some()
    {
        (
            find_model_file(None, &exe_dir, "gen89_afterstate.onnx"),
            find_model_file(None, &exe_dir, "gen89_afterstate_head.bin"),
            "gen89",
        )
    } else if !force_g82
        && !force_g84
        && !force_g85
        && !force_g86
        && !force_g87
        && find_model_file(None, &exe_dir, "gen88_afterstate.onnx").is_some()
        && find_model_file(None, &exe_dir, "gen88_afterstate_head.bin").is_some()
    {
        (
            find_model_file(None, &exe_dir, "gen88_afterstate.onnx"),
            find_model_file(None, &exe_dir, "gen88_afterstate_head.bin"),
            "gen88",
        )
    } else if !force_g82
        && !force_g84
        && !force_g85
        && !force_g86
        && find_model_file(None, &exe_dir, "gen87_afterstate.onnx").is_some()
        && find_model_file(None, &exe_dir, "gen87_afterstate_head.bin").is_some()
    {
        (
            find_model_file(None, &exe_dir, "gen87_afterstate.onnx"),
            find_model_file(None, &exe_dir, "gen87_afterstate_head.bin"),
            "gen87",
        )
    } else if !force_g82
        && !force_g84
        && !force_g85
        && find_model_file(None, &exe_dir, "gen86_afterstate.onnx").is_some()
        && find_model_file(None, &exe_dir, "gen86_afterstate_head.bin").is_some()
    {
        (
            find_model_file(None, &exe_dir, "gen86_afterstate.onnx"),
            find_model_file(None, &exe_dir, "gen86_afterstate_head.bin"),
            "gen86",
        )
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
                            "gen92" => "gen92_rust_4090_afterstate_9m".to_string(),
                            "gen91" => "gen91_rust_4090_afterstate_9m".to_string(),
                            "gen90" => "gen90_rust_4090_afterstate_9m".to_string(),
                            "gen89" => "gen89_rust_4090_afterstate_9m".to_string(),
                            "gen88" => "gen88_rust_4090_afterstate_9m".to_string(),
                            "gen87" => "gen87_rust_4090_afterstate_10m".to_string(),
                            "gen86" => "gen86_rust_4090_afterstate_10m".to_string(),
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

    let mut audit_4table_tx: Option<SyncSender<String>> = None;
    let mut audit_4table_handle: Option<thread::JoinHandle<()>> = None;
    if !self_test_only {
        if let Some(ref apath) = audit_4table_arg {
            if !apath.trim().is_empty() {
                let ap = PathBuf::from(apath);
                if let Some(par) = ap.parent() {
                    let _ = fs::create_dir_all(par);
                }
                if let Ok(fh) = OpenOptions::new().create(true).append(true).open(&ap) {
                    let (tx, rx) = mpsc::sync_channel::<String>(4096);
                    println!("[AI] 4-Table live sync audit enabled -> {}", ap.display());
                    audit_4table_tx = Some(tx);
                    audit_4table_handle = Some(thread::spawn(move || {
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

    let default_expected_afterstate = matches!(gen_tag, "gen88" | "gen89" | "gen90" | "gen91" | "gen92");
    let _ = set_expected_afterstate_prior(default_expected_afterstate);
    println!("[AI] Expected afterstate prior: {}", default_expected_afterstate);
    if wide_budget {
        println!("[AI] Budget mode: tiered-wide (routine=700ms, mid-crit=1450ms, heavy-crit=2800/3400ms, cap=4000ms, client-timeout=5000ms)");
    } else {
        println!("[AI] Budget mode: standard (routine=500ms, crit=1000ms, cap=1000ms, client-timeout=1500ms)");
    }

    let mut enemy_bc_loaded = false;
    if !disable_ebc {
        let ebc_found = find_model_file(ebc_arg.as_deref(), &exe_dir, "enemy_bc_v6.1.bin")
            .or_else(|| find_model_file(ebc_arg.as_deref(), &exe_dir, "enemy_bc_v6.bin"))
            .or_else(|| find_model_file(ebc_arg.as_deref(), &exe_dir, "enemy_bc_v5.bin"))
            .or_else(|| find_model_file(ebc_arg.as_deref(), &exe_dir, "enemy_bc_v4.6.bin"))
            .or_else(|| find_model_file(ebc_arg.as_deref(), &exe_dir, "enemy_bc_v4.5.bin"))
            .or_else(|| find_model_file(ebc_arg.as_deref(), &exe_dir, "enemy_bc_v4.bin"))
            .or_else(|| find_model_file(ebc_arg.as_deref(), &exe_dir, "enemy_bc_v3.bin"))
            .or_else(|| find_model_file(ebc_arg.as_deref(), &exe_dir, "enemy_bc_v2.bin"))
            .or_else(|| find_model_file(ebc_arg.as_deref(), &exe_dir, "enemy_bc_v1.bin"));
        if let Some(ep) = ebc_found {
            let ep_s = ep.to_string_lossy().to_string();
            match enemy_bc::load_enemy_bc_file(&ep_s) {
                Ok(()) => {
                    println!("[AI] Enemy BC loaded: {ep_s}");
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
        audit_4table_tx,
        enable_fast_screen,
        fast_screen_p0,
        fast_screen_p2_max,
        fast_screen_v_win,
        gate_mode,
        eb_z,
        eb_min_adv,
        default_tie_eps,
        default_expected_afterstate,
        wide_budget,
    });

    if let Err(e) = run_self_test(&state) {
        eprintln!("[Self-Test] ERROR: {e}");
        if self_test_only {
            std::process::exit(1);
        }
    }
    if let Some(cap) = replay_cap {
        headless_bb_rs::search::planb_profile_reset();
        for line in std::io::stdin().lock().lines() {
            let line = line.expect("read replay request");
            let payload: Value = serde_json::from_str(&line).expect("one JSON request per line");
            let result = evaluate_plan_b_gen81(&payload, line.len(), 500, &state, cap);
            println!("REPLAY {result}");
        }
        if headless_bb_rs::search::planb_profile_enabled() {
            eprintln!("PROFILE {}", headless_bb_rs::search::planb_profile_summary_json());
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
        "[AI] Gen 88 Plan B listening on http://{bind_addr} (engine={}, ep={}, exp_after={}, pid={})",
        state.engine_tag,
        state.ep_name,
        state.default_expected_afterstate,
        std::process::id()
    );

    while !state.shutdown.load(Ordering::Relaxed) {
        match listener.accept() {
            Ok((stream, _addr)) => {
                let _ = stream.set_nonblocking(false);
                let st_c = Arc::clone(&state);
                if let Err(e) = thread::Builder::new()
                    .name("plan_b_http".to_string())
                    .stack_size(SERVER_THREAD_STACK_BYTES)
                    .spawn(move || handle_client(stream, st_c))
                {
                    eprintln!("[AI] WARNING: Failed to spawn HTTP worker thread: {e}");
                }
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
    if let Some(jh) = audit_4table_handle {
        let _ = jh.join();
    }
    println!("[AI] Plan B server shut down cleanly.");
}

#[cfg(test)]
mod tests {
    use super::*;
    use headless_bb_rs::policy::generate_candidates_unpruned_rs;
    use headless_bb_rs::state::parse_live_public_value_with_skill_maps;

    #[test]
    fn witnessed_tail_excludes_unqueued_summons_but_keeps_second_wind_and_legacy_fallback() {
        let mut request = json!({
            "w":16,"h":16,"round":2,"rootId":100,"tq":[],"tqPart":true,"tiles":[],
            "actors":[
                {"id":100,"side":0,"x":5,"y":6,"hp":35,"hpMax":70,"ap":7,"apMax":9,
                 "turnStarted":1,"fat":0,"fatMax":90},
                {"id":101,"side":0,"x":5,"y":5,"hp":70,"hpMax":70,"ap":9,"apMax":9},
                {"id":200,"side":1,"x":8,"y":6,"hp":70,"hpMax":70,"ap":0,"turnDone":1}
            ]
        });
        let inspect = |input: &Value| {
            let (wire, uid, _, _, _) = normalize_live_json(input).unwrap();
            let (b, root, _) = parse_live_public_value_with_skill_maps(&wire, 910).unwrap();
            assert_eq!(uid, root);
            assert_eq!(b.actors[1].ap, 9);
            (b.tq_tail - b.tq_head, b.may_defer(root))
        };
        assert_eq!(inspect(&request), (1, true));
        for stale in [json!([101,2]), json!([100,1]), json!([100]), json!(true)] {
            request["tqEmptyAt"] = stale;
            assert_eq!(inspect(&request), (1, true));
        }
        request["tqEmptyAt"] = json!([100,2]);
        assert_eq!(inspect(&request), (0, false));
        request["tqPart"] = json!(false);
        assert_eq!(inspect(&request), (0, false));
        request["tq"] = json!([101]);
        assert_eq!(inspect(&request), (1, true));
        request.as_object_mut().unwrap().remove("tq");
        assert_eq!(inspect(&request), (1, true));
        request["tq"] = json!([]);
        request["actors"][0]["turnStarted"] = json!(0);
        assert_eq!(inspect(&request), (1, true));
        request["actors"][0]["turnStarted"] = json!(1);
        request["actors"][0]["ap"] = json!(1);
        request["actors"][0]["hasSWind"] = json!(true);
        assert_eq!(inspect(&request), (0, true));
        request["actors"][0]["ws"] = json!(1);
        assert_eq!(inspect(&request), (0, false));
    }

    #[test]
    fn http_payload_forwards_miasma_and_infected_tiles() {
        let payload = json!({
            "req_id": 912,
            "rootId": 100,
            "w": 20,
            "h": 20,
            "round": 3,
            "tq": [100, 200],
            "tiles": [],
            "fireTiles": [[4, 6, 3]],
            "miasmaTiles": [[6, 6, 4, 3]],
            "infectedTiles": [[6, 6, 100]],
            "corpses": [[6, 6, 100, 50, 0, 0, 0, 25, 25, 25, 25, 0, 0, 0, 1, 0]],
            "actors": [
                {
                    "id": 100, "side": 0, "fac": 1, "x": 5, "y": 6,
                    "ap": 9, "apMax": 9, "fat": 20, "fatMax": 100,
                    "hp": 80, "hpMax": 100, "ucDL": true, "ucForm": 2,
                    "ucSh": [200, 200], "armWt": 0,
                    "skSlots": [["actives.uc_infect_corpse", 9, 10, 1, 1, 0, 8]]
                },
                {
                    "id": 200, "side": 1, "fac": 3, "x": 7, "y": 6,
                    "ap": 9, "apMax": 9, "hp": 100, "hpMax": 100
                }
            ]
        });
        let (live_obj, root_uid, _actors, _w, _h) =
            normalize_live_json(&payload).expect("normalize_live_json");
        assert_eq!(live_obj["miasmaTiles"], json!([[6, 6, 4, 3]]));
        assert_eq!(live_obj["infectedTiles"], json!([[6, 6, 100]]));
        let (st, parsed_root, _) =
            parse_live_public_value_with_skill_maps(&live_obj, 912).expect("parse forwarded live_obj");
        assert_eq!(parsed_root, root_uid);
        assert!(st.miasma.contains(&(126, 4, 3)), "miasmaTiles must populate st.miasma");
        assert!(st.uc_infections.contains(&(126, 0)), "infectedTiles must populate st.uc_infections");
        let cands = generate_candidates_unpruned_rs(&st, parsed_root);
        assert!(
            !cands.iter().any(|c| c.kind == 100),
            "already-infected corpse must suppress duplicate uc_infect_corpse candidate"
        );
    }

    #[test]
    fn wire_dest_xy_decodes_sanctify_corpse_and_unit_targets() {
        let payload = json!({
            "req_id": 914,
            "rootId": 1,
            "w": 10,
            "h": 10,
            "round": 1,
            "tq": [1, 2],
            "tiles": [],
            "actors": [
                {"id": 1, "side": 0, "fac": 1, "x": 1, "y": 1, "ap": 9, "apMax": 9, "hp": 100, "hpMax": 100},
                {"id": 2, "side": 1, "fac": 3, "x": 4, "y": 3, "ap": 9, "apMax": 9, "hp": 100, "hpMax": 100}
            ]
        });
        let (st, _, _) =
            parse_live_public_value_with_skill_maps(&payload, 914).expect("parse sanctify state");
        let corpse_tile = (4 * 10 + 3) as usize;
        let encoded_tgt = -(corpse_tile as i16) - 2;
        let (dx_c, dy_c) = resolve_wire_dest_xy(&st, 10, 10, MON_CRUSADER_KIND, encoded_tgt, CRUS_SUB_SANCTIFY);
        assert_eq!(dx_c, st.map.pos_x[corpse_tile] as i64);
        assert_eq!(dy_c, st.map.pos_y[corpse_tile] as i64);
        let (dx_u, dy_u) = resolve_wire_dest_xy(&st, 10, 10, MON_CRUSADER_KIND, 1, CRUS_SUB_SANCTIFY);
        assert_eq!((dx_u, dy_u), (CRUS_SUB_SANCTIFY as i64, -1));
    }

    #[test]
    fn empty_actors_warmup_payload_and_zero_actor_state_do_not_panic() {
        // 1. `run_suite.py` PlanBSidecar warmup payload (`{"modeMacro":true,"round":1,"actors":[]}`)
        //    and legacy `compact_state.units: []` must fail closed with `"empty_actors"` (no OOB abort).
        let warmup = json!({"modeMacro": true, "round": 1, "actors": []});
        assert_eq!(normalize_live_json(&warmup), Err("empty_actors".to_string()));
        let legacy_empty = json!({"modeMacro": true, "round": 1, "compact_state": {"units": []}});
        assert_eq!(normalize_live_json(&legacy_empty), Err("empty_actors".to_string()));

        // 2. Direct calls on a 0-actor `FlatBattleState` must safely return fallback candidates / decisions.
        let empty_doc = json!({"w": 12, "h": 12, "round": 1, "actors": [], "tiles": []});
        let (mut st, parsed_root, _) =
            parse_live_public_value_with_skill_maps(&empty_doc, 7).expect("parse 0-actor state");
        assert_eq!(st.n_actors, 0);
        assert_eq!(st.actors.len(), 0);
        assert_eq!(parsed_root, 0);

        let cands = headless_bb_rs::policy::generate_candidates_rs(&st, 0, 16);
        assert_eq!(cands.len(), 1);
        assert_eq!(cands[0].kind, 0);
        let unpruned = generate_candidates_unpruned_rs(&st, 0);
        assert_eq!(unpruned.len(), 1);
        assert_eq!(headless_bb_rs::policy::step_actor_regime(&mut st, 0, 0), 0);

        let mut cfg = PlanBDecisionConfig::default();
        cfg.mode_macro = true;
        let dec_macro = decide_plan_b_on_state(&st, 0, &cfg);
        assert!(dec_macro.mode_macro);
        assert_eq!(dec_macro.total_sims, 0);

        cfg.mode_macro = false;
        let dec_atomic = decide_plan_b_on_state(&st, 0, &cfg);
        assert!(!dec_atomic.mode_macro);
        assert_eq!(dec_atomic.total_sims, 0);
    }
}
