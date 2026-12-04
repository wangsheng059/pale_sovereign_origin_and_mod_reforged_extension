//! Dynamic-loaded ONNX Runtime (`ort`) inference engine for Gen 78 v3 Policy Prior & Value Leaf Cutoff.
//! Uses `load-dynamic` so the binary compiles cleanly without static ORT libs and loads `onnxruntime.dll`
//! at runtime (CUDA EP with automatic CPU EP fallback for standalone `plan_b_server.exe` portability).

use ort::environment::Environment;
use ort::ep;
use ort::session::builder::GraphOptimizationLevel;
use ort::session::Session;
use ort::value::TensorRef;
use std::path::PathBuf;
use std::sync::{Mutex, OnceLock};

struct OrtState {
    env: Environment,
    dll_path: String,
    policy_sess: Mutex<Option<Session>>,
    value_sess: Mutex<Option<Session>>,
    policy_ep: Mutex<String>,
    value_ep: Mutex<String>,
}

static ORT_STATE: OnceLock<OrtState> = OnceLock::new();

fn auto_discover_ort_dll(explicit_path: Option<&str>) -> Result<PathBuf, String> {
    if let Some(p) = explicit_path {
        let pb = PathBuf::from(p);
        if pb.exists() {
            return Ok(pb);
        }
        return Err(format!("explicit onnxruntime dll not found: {}", pb.display()));
    }
    if let Ok(env_p) = std::env::var("ORT_DYLIB_PATH") {
        let pb = PathBuf::from(&env_p);
        if pb.exists() {
            return Ok(pb);
        }
    }
    // Check beside current exe (future standalone plan_b_server.exe)
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            let cand = dir.join("onnxruntime.dll");
            if cand.exists() {
                return Ok(cand);
            }
        }
    }
    // Common Python site-packages locations on Windows
    if let Ok(appdata) = std::env::var("APPDATA") {
        for pyver in ["Python312", "Python311", "Python313", "Python310"] {
            let cand = PathBuf::from(&appdata)
                .join("Python")
                .join(pyver)
                .join("site-packages")
                .join("onnxruntime")
                .join("capi")
                .join("onnxruntime.dll");
            if cand.exists() {
                return Ok(cand);
            }
        }
    }
    let fallback = PathBuf::from("onnxruntime.dll");
    if fallback.exists() {
        return Ok(fallback);
    }
    Err("could not locate onnxruntime.dll; pass dll_path or set ORT_DYLIB_PATH".to_string())
}

fn ensure_env(dll_path: Option<&str>) -> Result<&'static OrtState, String> {
    if let Some(st) = ORT_STATE.get() {
        return Ok(st);
    }
    let dll = auto_discover_ort_dll(dll_path)?;
    let dll_str = dll.to_string_lossy().to_string();
    let builder = ort::init_from(&dll).map_err(|e| format!("ort::init_from failed: {e}"))?;
    let env = builder
        .with_name("headless_bb_gen78")
        .build()
        .map_err(|e| format!("ort env build failed: {e}"))?;
    let _ = ORT_STATE.set(OrtState {
        env,
        dll_path: dll_str,
        policy_sess: Mutex::new(None),
        value_sess: Mutex::new(None),
        policy_ep: Mutex::new("none".to_string()),
        value_ep: Mutex::new("none".to_string()),
    });
    ORT_STATE.get().ok_or_else(|| "ORT_STATE init race".to_string())
}

fn build_session_cuda(env: &Environment, model_path: &str) -> ort::Result<Session> {
    let b = Session::builder(env)?;
    let b = b.with_optimization_level(GraphOptimizationLevel::Level3)?;
    let b = b.with_memory_pattern(false)?;
    let b = b.with_intra_threads(1)?;
    let mut b = b.with_execution_providers([ep::CUDA::default().with_device_id(0).build()])?;
    let sess = b.commit_from_file(model_path)?;
    Ok(sess)
}

fn build_session_cpu(env: &Environment, model_path: &str, intra_threads: usize) -> ort::Result<Session> {
    let b = Session::builder(env)?;
    let b = b.with_optimization_level(GraphOptimizationLevel::Level3)?;
    let b = b.with_memory_pattern(false)?;
    let mut b = b.with_intra_threads(intra_threads.max(1))?;
    let sess = b.commit_from_file(model_path)?;
    Ok(sess)
}

fn build_session(env: &Environment, model_path: &str, use_cuda: bool, intra_threads: usize) -> Result<(Session, String), String> {
    if use_cuda {
        if let Ok(sess) = build_session_cuda(env, model_path) {
            return Ok((sess, "CUDAExecutionProvider".to_string()));
        }
    }
    let cpu_sess = build_session_cpu(env, model_path, intra_threads)
        .map_err(|e| format!("CPU session load failed for {model_path}: {e}"))?;
    Ok((cpu_sess, "CPUExecutionProvider".to_string()))
}

/// Initialize ORT runtime and load optional policy & value ONNX models (supports dynamic token axis `N`).
pub fn load_onnx_models(
    policy_path: Option<&str>,
    value_path: Option<&str>,
    dll_path: Option<&str>,
    use_cuda: bool,
) -> Result<String, String> {
    let st = ensure_env(dll_path)?;
    let mut pol_ep = "unchanged".to_string();
    let mut val_ep = "unchanged".to_string();

    if let Some(pp) = policy_path {
        if !pp.is_empty() {
            let (sess, ep_name) = build_session(&st.env, pp, use_cuda, 4)?;
            *st.policy_sess.lock().map_err(|_| "policy_sess lock poisoned")? = Some(sess);
            *st.policy_ep.lock().map_err(|_| "policy_ep lock poisoned")? = ep_name.clone();
            pol_ep = ep_name;
        }
    }
    if let Some(vp) = value_path {
        if !vp.is_empty() {
            let (sess, ep_name) = build_session(&st.env, vp, use_cuda, 4)?;
            *st.value_sess.lock().map_err(|_| "value_sess lock poisoned")? = Some(sess);
            *st.value_ep.lock().map_err(|_| "value_ep lock poisoned")? = ep_name.clone();
            val_ep = ep_name;
        }
    }

    // Warmup both loaded sessions on representative dynamic N=24 so first live turn has zero JIT spike!
    if has_policy_model() {
        let n = 24usize;
        let k = crate::search::MAX_NN_CANDS;
        let ent = vec![0.0f32; n * crate::search::F_ENT];
        let pair = vec![0.0f32; n * n * crate::search::F_PAIR];
        let cand = vec![0.0f32; k * crate::search::F_CAND];
        let glob = vec![0.0f32; crate::search::F_GLOBAL];
        let _ = eval_policy_single(&ent, &pair, &cand, &glob, n, k);
    }
    if has_value_model() {
        let b = 8usize;
        let n = 24usize;
        let ent = vec![0.0f32; b * n * crate::search::F_ENT];
        let pair = vec![0.0f32; b * n * n * crate::search::F_PAIR];
        let glob = vec![0.0f32; b * crate::search::F_GLOBAL];
        let _ = eval_value_batch(&ent, &pair, &glob, b, n);
    }

    Ok(format!(
        "dll={} policy_ep={} value_ep={}",
        st.dll_path, pol_ep, val_ep
    ))
}

#[inline]
pub fn has_policy_model() -> bool {
    ORT_STATE
        .get()
        .and_then(|st| st.policy_sess.lock().ok().map(|g| g.is_some()))
        .unwrap_or(false)
}

#[inline]
pub fn has_value_model() -> bool {
    ORT_STATE
        .get()
        .and_then(|st| st.value_sess.lock().ok().map(|g| g.is_some()))
        .unwrap_or(false)
}

/// Evaluate Policy+Value ONNX model on a single dynamic-N public graph `[1, N, F_ENT]`, `[1, N, N, F_PAIR]`, `[1, K, F_CAND]`, `[1, F_GLOBAL]`.
pub fn eval_policy_single(
    ent: &[f32],
    pair: &[f32],
    cand: &[f32],
    glob: &[f32],
    n_ent: usize,
    n_cand: usize,
) -> Result<(Vec<f32>, f32), String> {
    let st = ORT_STATE.get().ok_or_else(|| "ORT not initialized".to_string())?;
    let mut guard = st.policy_sess.lock().map_err(|_| "policy_sess lock poisoned")?;
    let sess = guard.as_mut().ok_or_else(|| "policy ONNX model not loaded".to_string())?;

    let f_ent = crate::search::F_ENT;
    let f_pair = crate::search::F_PAIR;
    let f_cand = crate::search::F_CAND;
    let f_glob = crate::search::F_GLOBAL;

    let t_ent = TensorRef::from_array_view(([1usize, n_ent, f_ent], ent))
        .map_err(|e| format!("ent tensor err: {e}"))?;
    let t_pair = TensorRef::from_array_view(([1usize, n_ent, n_ent, f_pair], pair))
        .map_err(|e| format!("pair tensor err: {e}"))?;
    let t_cand = TensorRef::from_array_view(([1usize, n_cand, f_cand], cand))
        .map_err(|e| format!("cand tensor err: {e}"))?;
    let t_glob = TensorRef::from_array_view(([1usize, f_glob], glob))
        .map_err(|e| format!("glob tensor err: {e}"))?;

    let outputs = sess
        .run(ort::inputs![
            "ent" => t_ent,
            "pair" => t_pair,
            "cand" => t_cand,
            "glob" => t_glob
        ])
        .map_err(|e| format!("policy onnx run err: {e}"))?;

    let (_, logits_slice) = outputs[0]
        .try_extract_tensor::<f32>()
        .map_err(|e| format!("extract logits err: {e}"))?;
    let logits = logits_slice.to_vec();
    let val = if outputs.len() >= 2 {
        outputs[1]
            .try_extract_tensor::<f32>()
            .ok()
            .and_then(|(_, s)| s.first().copied())
            .unwrap_or(0.0)
    } else {
        0.0
    };
    Ok((logits, val))
}

/// Evaluate standalone antisymmetric Value-Only ONNX model on a batch `[B, N, F_ENT]`, `[B, N, N, F_PAIR]`, `[B, F_GLOBAL]`.
/// Returns `B` antisymmetric values `V(s) in [-1, 1]`.
pub fn eval_value_batch(
    ent: &[f32],
    pair: &[f32],
    glob: &[f32],
    batch_size: usize,
    n_ent: usize,
) -> Result<Vec<f32>, String> {
    if batch_size == 0 {
        return Ok(Vec::new());
    }
    let st = ORT_STATE.get().ok_or_else(|| "ORT not initialized".to_string())?;
    let mut guard = st.value_sess.lock().map_err(|_| "value_sess lock poisoned")?;
    let sess = guard.as_mut().ok_or_else(|| "value ONNX model not loaded".to_string())?;

    let f_ent = crate::search::F_ENT;
    let f_pair = crate::search::F_PAIR;
    let f_glob = crate::search::F_GLOBAL;

    let t_ent = TensorRef::from_array_view(([batch_size, n_ent, f_ent], ent))
        .map_err(|e| format!("val ent tensor err: {e}"))?;
    let t_pair = TensorRef::from_array_view(([batch_size, n_ent, n_ent, f_pair], pair))
        .map_err(|e| format!("val pair tensor err: {e}"))?;
    let t_glob = TensorRef::from_array_view(([batch_size, f_glob], glob))
        .map_err(|e| format!("val glob tensor err: {e}"))?;

    let outputs = sess
        .run(ort::inputs![
            "ent" => t_ent,
            "pair" => t_pair,
            "glob" => t_glob
        ])
        .map_err(|e| format!("value onnx run err: {e}"))?;

    let (_, v_slice) = outputs[0]
        .try_extract_tensor::<f32>()
        .map_err(|e| format!("extract value err: {e}"))?;
    Ok(v_slice.to_vec())
}
