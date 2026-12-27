//! Gen 79 RTX 4090 Full-GPU FP16 Single-Track ONNX Runtime (`ort`) Batch Inference Engine.
//!
//! Design:
//!   - Auto-discovers Windows NVIDIA CUDA 13 (`nvidia/cu13/bin/x86_64`), TensorRT 10 (`tensorrt_libs`),
//!     and cuDNN 9 (`torch/lib`) DLL directories before `ort::init_from`.
//!   - Primary backend: **TensorRT EP FP16** (`trt_fp16_enable=true`, `trt_layer_norm_fp32_fallback=true`,
//!     disk engine + timing cache) with dedicated fixed token-bucket engines `N in {32, 64}` and
//!     optimization profiles covering `B in {1, 16, 64, 128}`.
//!   - Pre-allocated reusable `CUDA_PINNED` host tensors + `IoBinding` per `(N in {32, 64}, B in {16, 64, 128})`
//!     so inference performs ZERO per-call `cudaHostAlloc`/`cudaFreeHost` overhead!
//!   - Automatic fallback when TensorRT DLLs are unavailable: **CUDA EP** (`TF32` + pre-allocated `CUDA_PINNED` IO Binding).
//!   - Supports Policy single/batch, antisymmetric Value batch, and Phase 3 True Afterstate batch
//!     (`eval_afterstate_batch`, `B = 1 + K` or wave-batched `B = 16..128`).

use ort::environment::Environment;
use ort::ep;
use ort::memory::{AllocationDevice, Allocator, AllocatorType, MemoryInfo, MemoryType};
use ort::session::builder::GraphOptimizationLevel;
use ort::session::{IoBinding, Session};
use ort::value::{Tensor, TensorRef};
use std::collections::{HashMap, VecDeque};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, AtomicU8, Ordering as AtomicOrd};
use std::sync::{Arc, Condvar, Mutex, OnceLock};

static ACTIVE_AFTERSTATE_SLOT: AtomicU8 = AtomicU8::new(0);
static AFTERSTATE_GEN: AtomicU64 = AtomicU64::new(0);

/// Isolated 4-thread Rayon pool exclusively for CPU->CUDA_PINNED tensor packing.
/// Never shares threads with the global Rayon pool, so sampling workers blocked on GPU replies can NEVER deadlock!
static PACK_POOL: OnceLock<rayon::ThreadPool> = OnceLock::new();

#[inline]
fn get_pack_pool() -> &'static rayon::ThreadPool {
    PACK_POOL.get_or_init(|| {
        rayon::ThreadPoolBuilder::new()
            .num_threads(4)
            .stack_size(8 * 1024 * 1024)
            .thread_name(|i| format!("ort_pack_{i}"))
            .build()
            .expect("build dedicated 4-thread ort_pack Rayon pool")
    })
}

#[inline]
pub fn set_active_afterstate_slot(slot: u8) -> u8 {
    ACTIVE_AFTERSTATE_SLOT.swap(if slot == 1 { 1 } else { 0 }, AtomicOrd::SeqCst)
}

#[inline]
pub fn active_afterstate_slot() -> u8 {
    ACTIVE_AFTERSTATE_SLOT.load(AtomicOrd::Relaxed)
}

pub const BUCKET_N_SMALL: usize = 32;
pub const BUCKET_N_LARGE: usize = 64;

#[derive(Copy, Clone, Debug, PartialEq, Eq)]
enum ModelKind {
    Policy,
    Value,
    Afterstate,
}

struct PinnedBoardSlot {
    t_ent: Tensor<f32>,
    t_pair: Tensor<f32>,
    t_glob: Tensor<f32>,
    io: IoBinding,
    out_names: Vec<String>,
}

struct PinnedPolicySlot {
    t_ent: Tensor<f32>,
    t_pair: Tensor<f32>,
    t_cand: Tensor<f32>,
    t_glob: Tensor<f32>,
    io: IoBinding,
    out_names: Vec<String>,
}

struct BucketedModel {
    sess_n32: Session,
    sess_n64: Session,
    model_fe: usize,
    ep_name: String,
    uses_cuda_pinned: bool,
    board_slots: HashMap<(usize, usize), PinnedBoardSlot>,
    policy_slots: HashMap<(usize, usize, usize), PinnedPolicySlot>,
}

struct OrtState {
    env: Environment,
    dll_path: String,
    cache_dir: PathBuf,
    policy: Mutex<Option<BucketedModel>>,
    value: Mutex<Option<BucketedModel>>,
    afterstate: Mutex<Option<BucketedModel>>,
    afterstate_alt: Mutex<Option<BucketedModel>>,
    /// Metadata of primary afterstate model `(path, use_gpu, prefer_trt, gen)` so offline concurrent
    /// batch workers can lazily spawn independent TRT FP16 session replicas from disk cache.
    afterstate_meta: Mutex<Option<(String, bool, bool, u64)>>,
}

static ORT_STATE: OnceLock<OrtState> = OnceLock::new();

/// Ensure Windows can locate CUDA 13, cuDNN 9, and TensorRT 10 runtime DLLs before loading ORT providers.
fn prepend_gpu_dll_dirs_to_path() {
    let mut dirs: Vec<PathBuf> = Vec::new();
    if let Ok(extra) = std::env::var("ORT_DLL_DIRS") {
        for part in std::env::split_paths(&extra) {
            if part.is_dir() && !dirs.contains(&part) {
                dirs.push(part);
            }
        }
    }
    if let Ok(appdata) = std::env::var("APPDATA") {
        for pyver in ["Python312", "Python311", "Python313", "Python310"] {
            let sp = PathBuf::from(&appdata).join("Python").join(pyver).join("site-packages");
            for rel in [
                "nvidia\\cu13\\bin\\x86_64",
                "nvidia\\cu13\\bin",
                "tensorrt_libs",
                "torch\\lib",
            ] {
                let cand = sp.join(rel);
                if cand.is_dir() && !dirs.contains(&cand) {
                    dirs.push(cand);
                }
            }
        }
    }
    if dirs.is_empty() {
        return;
    }
    let cur = std::env::var_os("PATH").unwrap_or_default();
    let mut merged: Vec<PathBuf> = dirs;
    for p in std::env::split_paths(&cur) {
        if !merged.contains(&p) {
            merged.push(p);
        }
    }
    if let Ok(joined) = std::env::join_paths(merged) {
        // SAFETY: Called once during single-threaded ORT initialization prior to spawning provider threads.
        unsafe {
            std::env::set_var("PATH", joined);
        }
    }
}

fn has_tensorrt_dll_on_path() -> bool {
    if let Ok(path_os) = std::env::var("PATH") {
        for p in std::env::split_paths(&path_os) {
            if p.join("nvinfer_10.dll").exists() && p.join("nvonnxparser_10.dll").exists() {
                return true;
            }
        }
    }
    false
}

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
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            let cand = dir.join("onnxruntime.dll");
            if cand.exists() {
                return Ok(cand);
            }
        }
    }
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

fn ensure_env(dll_path: Option<&str>, model_hint_path: Option<&str>) -> Result<&'static OrtState, String> {
    if let Some(st) = ORT_STATE.get() {
        return Ok(st);
    }
    prepend_gpu_dll_dirs_to_path();
    let dll = auto_discover_ort_dll(dll_path)?;
    let dll_str = dll.to_string_lossy().to_string();
    let builder = ort::init_from(&dll).map_err(|e| format!("ort::init_from failed: {e}"))?;
    let env = builder
        .with_name("headless_bb_gen79_4090")
        .build()
        .map_err(|e| format!("ort env build failed: {e}"))?;

    let cache_dir = if let Ok(cd) = std::env::var("ORT_TRT_CACHE_DIR") {
        PathBuf::from(cd)
    } else if let Some(mp) = model_hint_path {
        Path::new(mp)
            .parent()
            .unwrap_or_else(|| Path::new("."))
            .join(".trt_cache")
    } else {
        std::env::temp_dir().join("headless_bb_gen79_trt_cache")
    };
    let _ = std::fs::create_dir_all(&cache_dir);

    let _ = ORT_STATE.set(OrtState {
        env,
        dll_path: dll_str,
        cache_dir,
        policy: Mutex::new(None),
        value: Mutex::new(None),
        afterstate: Mutex::new(None),
        afterstate_alt: Mutex::new(None),
        afterstate_meta: Mutex::new(None),
    });
    ORT_STATE.get().ok_or_else(|| "ORT_STATE init race".to_string())
}

/// Detect the ONNX model's `ent` input feature dimension (`40` for Gen 79/80/81 vs `46` for Gen 82)
/// so Phase 1 trajectory sampling can reuse Gen 81's 40-dim Value Head seamlessly while Gen 82 uses full 46-dim!
fn probe_model_f_ent(env: &Environment, model_path: &str) -> usize {
    if let Ok(b) = Session::builder(env) {
        if let Ok(b) = b.with_optimization_level(GraphOptimizationLevel::Disable) {
            if let Ok(mut b) = b.with_intra_threads(1) {
                if let Ok(sess) = b.commit_from_file(model_path) {
                    if let Some(inp) = sess.inputs().iter().find(|i| i.name() == "ent").or_else(|| sess.inputs().first()) {
                        if let Some(sh) = inp.dtype().tensor_shape() {
                            if let Some(&last_d) = sh.last() {
                                if last_d > 0 {
                                    return last_d as usize;
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    crate::search::F_ENT
}

fn make_trt_shapes(kind: ModelKind, n_bucket: usize, b: usize, k_cand: usize, model_fe: usize) -> String {
    let fe = model_fe;
    let fp = crate::search::F_PAIR;
    let fc = crate::search::F_CAND;
    let fg = crate::search::F_GLOBAL;
    match kind {
        ModelKind::Policy => format!(
            "ent:{b}x{n_bucket}x{fe},pair:{b}x{n_bucket}x{n_bucket}x{fp},cand:{b}x{k_cand}x{fc},glob:{b}x{fg}"
        ),
        ModelKind::Value | ModelKind::Afterstate => format!(
            "ent:{b}x{n_bucket}x{fe},pair:{b}x{n_bucket}x{n_bucket}x{fp},glob:{b}x{fg}"
        ),
    }
}

fn cache_prefix_for(model_path: &str, kind: ModelKind, n_bucket: usize, opt_k: usize, model_fe: usize) -> String {
    let p = Path::new(model_path);
    let stem = p.file_stem().and_then(|s| s.to_str()).unwrap_or("model");
    let fsize = std::fs::metadata(p).map(|m| m.len()).unwrap_or(0);
    match kind {
        ModelKind::Policy => format!("g82_{stem}_{fsize}_fe{model_fe}_n{n_bucket}_k{opt_k}_"),
        ModelKind::Value | ModelKind::Afterstate => format!("g82_{stem}_{fsize}_fe{model_fe}_n{n_bucket}_"),
    }
}

fn build_session_trt_fp16(
    env: &Environment,
    model_path: &str,
    cache_dir: &Path,
    kind: ModelKind,
    n_bucket: usize,
    model_fe: usize,
) -> ort::Result<Session> {
    let min_s = make_trt_shapes(kind, n_bucket, 1, 1, model_fe);
    let opt_k = crate::search::MAX_NN_CANDS.max(6);
    let max_k = opt_k.max(32);
    let opt_s = make_trt_shapes(kind, n_bucket, 64, opt_k, model_fe);
    let max_s = make_trt_shapes(kind, n_bucket, 128, max_k, model_fe);
    let prefix = cache_prefix_for(model_path, kind, n_bucket, opt_k, model_fe);
    let cache_str = cache_dir.to_string_lossy().to_string();

    let trt = ep::TensorRT::default()
        .with_device_id(0)
        .with_fp16(true)
        .with_layer_norm_fp32_fallback(true)
        .with_max_workspace_size(2 * 1024 * 1024 * 1024)
        .with_engine_cache(true)
        .with_engine_cache_path(&cache_str)
        .with_engine_cache_prefix(&prefix)
        .with_timing_cache(true)
        .with_timing_cache_path(&cache_str)
        .with_profile_min_shapes(&min_s)
        .with_profile_opt_shapes(&opt_s)
        .with_profile_max_shapes(&max_s)
        .build()
        .error_on_failure();

    let cuda = ep::CUDA::default()
        .with_device_id(0)
        .with_tf32(true)
        .with_conv_algorithm_search(ep::cuda::ConvAlgorithmSearch::Heuristic)
        .build();

    let b = Session::builder(env)?;
    let b = b.with_optimization_level(GraphOptimizationLevel::Level3)?;
    let b = b.with_intra_threads(1)?;
    let mut b = b.with_execution_providers([trt, cuda])?;
    b.commit_from_file(model_path)
}

fn build_session_cuda(env: &Environment, model_path: &str) -> ort::Result<Session> {
    let cuda = ep::CUDA::default()
        .with_device_id(0)
        .with_tf32(true)
        .with_conv_algorithm_search(ep::cuda::ConvAlgorithmSearch::Heuristic)
        .build()
        .error_on_failure();

    let b = Session::builder(env)?;
    let b = b.with_optimization_level(GraphOptimizationLevel::Level3)?;
    let b = b.with_memory_pattern(true)?;
    let b = b.with_intra_threads(1)?;
    let mut b = b.with_execution_providers([cuda])?;
    b.commit_from_file(model_path)
}

fn build_session_cpu(env: &Environment, model_path: &str, intra_threads: usize) -> ort::Result<Session> {
    let b = Session::builder(env)?;
    let b = b.with_optimization_level(GraphOptimizationLevel::Level3)?;
    let b = b.with_memory_pattern(false)?;
    let mut b = b.with_intra_threads(intra_threads.max(1))?;
    b.commit_from_file(model_path)
}

fn build_bucketed_model(
    env: &Environment,
    model_path: &str,
    cache_dir: &Path,
    kind: ModelKind,
    use_gpu: bool,
    prefer_trt: bool,
) -> Result<BucketedModel, String> {
    let model_fe = probe_model_f_ent(env, model_path);
    if use_gpu && prefer_trt && has_tensorrt_dll_on_path() {
        if let (Ok(s32), Ok(s64)) = (
            build_session_trt_fp16(env, model_path, cache_dir, kind, BUCKET_N_SMALL, model_fe),
            build_session_trt_fp16(env, model_path, cache_dir, kind, BUCKET_N_LARGE, model_fe),
        ) {
            return Ok(BucketedModel {
                sess_n32: s32,
                sess_n64: s64,
                model_fe,
                ep_name: "TensorrtExecutionProvider(FP16)".to_string(),
                uses_cuda_pinned: true,
                board_slots: HashMap::new(),
                policy_slots: HashMap::new(),
            });
        }
    }
    if use_gpu {
        if let (Ok(s32), Ok(s64)) = (
            build_session_cuda(env, model_path),
            build_session_cuda(env, model_path),
        ) {
            return Ok(BucketedModel {
                sess_n32: s32,
                sess_n64: s64,
                model_fe,
                ep_name: "CUDAExecutionProvider(IOBind)".to_string(),
                uses_cuda_pinned: true,
                board_slots: HashMap::new(),
                policy_slots: HashMap::new(),
            });
        }
    }
    let s32 = build_session_cpu(env, model_path, 4)
        .map_err(|e| format!("CPU session load failed for {model_path}: {e}"))?;
    let s64 = build_session_cpu(env, model_path, 4)
        .map_err(|e| format!("CPU session load failed for {model_path}: {e}"))?;
    Ok(BucketedModel {
        sess_n32: s32,
        sess_n64: s64,
        model_fe,
        ep_name: "CPUExecutionProvider".to_string(),
        uses_cuda_pinned: false,
        board_slots: HashMap::new(),
        policy_slots: HashMap::new(),
    })
}

#[inline]
pub fn select_n_bucket(n_ent: usize) -> usize {
    if n_ent <= BUCKET_N_SMALL {
        BUCKET_N_SMALL
    } else {
        BUCKET_N_LARGE
    }
}

#[inline]
pub fn select_b_bucket(batch_size: usize) -> usize {
    if batch_size <= 16 {
        16
    } else if batch_size <= 64 {
        64
    } else {
        128
    }
}

/// Copy `[batch_size, n_in, F_ENT]` and `[batch_size, n_in, n_in, F_PAIR]` directly into a pre-allocated
/// destination bucket buffer `[b_bucket, n_bucket, ...]` (zeroing any padded slots cleanly!).
fn fill_bucket_buffers(
    dst_ent: &mut [f32],
    dst_pair: &mut [f32],
    dst_glob: &mut [f32],
    ent: &[f32],
    pair: &[f32],
    glob: &[f32],
    batch_size: usize,
    b_bucket: usize,
    n_in: usize,
    n_bucket: usize,
    model_fe: usize,
) {
    let src_fe = crate::search::F_ENT;
    let dst_fe = model_fe;
    let copy_fe = src_fe.min(dst_fe);
    let fp = crate::search::F_PAIR;
    let fg = crate::search::F_GLOBAL;
    let copy_n = n_in.min(n_bucket);
    let copy_b = batch_size.min(b_bucket);

    if src_fe == dst_fe && copy_n == n_bucket && copy_b == b_bucket {
        dst_ent.copy_from_slice(&ent[..b_bucket * n_bucket * dst_fe]);
        dst_pair.copy_from_slice(&pair[..b_bucket * n_bucket * n_bucket * fp]);
        dst_glob.copy_from_slice(&glob[..b_bucket * fg]);
        return;
    }

    // Only zero padded tail slices (never double-write active 8-16 MB buffers!)
    let ent_stride = n_bucket * dst_fe;
    let pair_stride = n_bucket * n_bucket * fp;
    if src_fe == dst_fe && copy_n == n_bucket {
        dst_ent[..copy_b * ent_stride].copy_from_slice(&ent[..copy_b * ent_stride]);
        dst_ent[copy_b * ent_stride..].fill(0.0);
        dst_pair[..copy_b * pair_stride].copy_from_slice(&pair[..copy_b * pair_stride]);
        dst_pair[copy_b * pair_stride..].fill(0.0);
        dst_glob[..copy_b * fg].copy_from_slice(&glob[..copy_b * fg]);
        dst_glob[copy_b * fg..].fill(0.0);
        return;
    }

    for bi in 0..copy_b {
        let e_src = bi * n_in * src_fe;
        let e_dst = bi * ent_stride;
        if src_fe == dst_fe {
            dst_ent[e_dst..e_dst + copy_n * dst_fe].copy_from_slice(&ent[e_src..e_src + copy_n * dst_fe]);
        } else {
            for ti in 0..copy_n {
                let s_off = e_src + ti * src_fe;
                let d_off = e_dst + ti * dst_fe;
                dst_ent[d_off..d_off + copy_fe].copy_from_slice(&ent[s_off..s_off + copy_fe]);
                if copy_fe < dst_fe {
                    dst_ent[d_off + copy_fe..d_off + dst_fe].fill(0.0);
                }
            }
        }
        dst_ent[e_dst + copy_n * dst_fe..e_dst + ent_stride].fill(0.0);

        let p_src_b = bi * n_in * n_in * fp;
        let p_dst_b = bi * pair_stride;
        for row in 0..copy_n {
            let sr = p_src_b + row * n_in * fp;
            let dr = p_dst_b + row * n_bucket * fp;
            dst_pair[dr..dr + copy_n * fp].copy_from_slice(&pair[sr..sr + copy_n * fp]);
            dst_pair[dr + copy_n * fp..dr + n_bucket * fp].fill(0.0);
        }
        dst_pair[p_dst_b + copy_n * n_bucket * fp..p_dst_b + pair_stride].fill(0.0);

        let g_src = bi * fg;
        let g_dst = bi * fg;
        dst_glob[g_dst..g_dst + fg].copy_from_slice(&glob[g_src..g_src + fg]);
    }
    if copy_b < b_bucket {
        dst_ent[copy_b * ent_stride..].fill(0.0);
        dst_pair[copy_b * pair_stride..].fill(0.0);
        dst_glob[copy_b * fg..].fill(0.0);
    }
}

fn create_pinned_board_slot(sess: &Session, n_bucket: usize, b_bucket: usize, model_fe: usize) -> Option<PinnedBoardSlot> {
    let fe = model_fe;
    let fp = crate::search::F_PAIR;
    let fg = crate::search::F_GLOBAL;
    let pinned_in = MemoryInfo::new(
        AllocationDevice::CUDA_PINNED,
        0,
        AllocatorType::Device,
        MemoryType::CPUInput,
    ).ok()?;
    let alloc = Allocator::new(sess, pinned_in).ok()?;
    let t_ent = Tensor::<f32>::new(&alloc, [b_bucket, n_bucket, fe]).ok()?;
    let t_pair = Tensor::<f32>::new(&alloc, [b_bucket, n_bucket, n_bucket, fp]).ok()?;
    let t_glob = Tensor::<f32>::new(&alloc, [b_bucket, fg]).ok()?;
    let mut io = sess.create_binding().ok()?;
    io.bind_input("ent", &t_ent).ok()?;
    io.bind_input("pair", &t_pair).ok()?;
    io.bind_input("glob", &t_glob).ok()?;
    let out_names: Vec<String> = sess.outputs().iter().map(|o| o.name().to_string()).collect();
    let cpu_mem = MemoryInfo::new(
        AllocationDevice::CPU,
        0,
        AllocatorType::Device,
        MemoryType::CPUOutput,
    ).ok()?;
    for nm in &out_names {
        io.bind_output_to_device(nm, &cpu_mem).ok()?;
    }
    Some(PinnedBoardSlot {
        t_ent,
        t_pair,
        t_glob,
        io,
        out_names,
    })
}

fn create_pinned_policy_slot(
    sess: &Session,
    n_bucket: usize,
    b_bucket: usize,
    n_cand: usize,
    model_fe: usize,
) -> Option<PinnedPolicySlot> {
    let fe = model_fe;
    let fp = crate::search::F_PAIR;
    let fc = crate::search::F_CAND;
    let fg = crate::search::F_GLOBAL;
    let pinned_in = MemoryInfo::new(
        AllocationDevice::CUDA_PINNED,
        0,
        AllocatorType::Device,
        MemoryType::CPUInput,
    ).ok()?;
    let alloc = Allocator::new(sess, pinned_in).ok()?;
    let t_ent = Tensor::<f32>::new(&alloc, [b_bucket, n_bucket, fe]).ok()?;
    let t_pair = Tensor::<f32>::new(&alloc, [b_bucket, n_bucket, n_bucket, fp]).ok()?;
    let t_cand = Tensor::<f32>::new(&alloc, [b_bucket, n_cand, fc]).ok()?;
    let t_glob = Tensor::<f32>::new(&alloc, [b_bucket, fg]).ok()?;
    let mut io = sess.create_binding().ok()?;
    io.bind_input("ent", &t_ent).ok()?;
    io.bind_input("pair", &t_pair).ok()?;
    io.bind_input("cand", &t_cand).ok()?;
    io.bind_input("glob", &t_glob).ok()?;
    let out_names: Vec<String> = sess.outputs().iter().map(|o| o.name().to_string()).collect();
    let cpu_mem = MemoryInfo::new(
        AllocationDevice::CPU,
        0,
        AllocatorType::Device,
        MemoryType::CPUOutput,
    ).ok()?;
    for nm in &out_names {
        io.bind_output_to_device(nm, &cpu_mem).ok()?;
    }
    Some(PinnedPolicySlot {
        t_ent,
        t_pair,
        t_cand,
        t_glob,
        io,
        out_names,
    })
}

/// Run a 3-input (`ent`, `pair`, `glob`) board model using pre-allocated reusable `CUDA_PINNED` `IoBinding`
/// for fixed buckets `B in {16, 64, 128}` (zero per-call pinned allocation!).
fn run_board_bucketed(
    bm: &mut BucketedModel,
    ent: &[f32],
    pair: &[f32],
    glob: &[f32],
    batch_size: usize,
    n_in: usize,
) -> Result<Vec<Vec<f32>>, String> {
    let n_bucket = select_n_bucket(n_in);
    let model_fe = bm.model_fe;
    let fp = crate::search::F_PAIR;
    let fg = crate::search::F_GLOBAL;

    // Fast path: reusable pre-allocated CUDA_PINNED IoBinding for B in [1..=128]!
    if bm.uses_cuda_pinned && batch_size <= 128 {
        let b_bucket = if batch_size == 1 { 1 } else { select_b_bucket(batch_size) };
        let key = (n_bucket, b_bucket);
        if !bm.board_slots.contains_key(&key) {
            let sess_ref = if n_bucket == BUCKET_N_SMALL { &bm.sess_n32 } else { &bm.sess_n64 };
            if let Some(slot) = create_pinned_board_slot(sess_ref, n_bucket, b_bucket, model_fe) {
                bm.board_slots.insert(key, slot);
            }
        }
        if let Some(slot) = bm.board_slots.get_mut(&key) {
            fill_bucket_buffers(
                slot.t_ent.extract_tensor_mut().1,
                slot.t_pair.extract_tensor_mut().1,
                slot.t_glob.extract_tensor_mut().1,
                ent,
                pair,
                glob,
                batch_size,
                b_bucket,
                n_in,
                n_bucket,
                model_fe,
            );
            slot.io.bind_input("ent", &slot.t_ent).map_err(|e| format!("rebind ent err: {e}"))?;
            slot.io.bind_input("pair", &slot.t_pair).map_err(|e| format!("rebind pair err: {e}"))?;
            slot.io.bind_input("glob", &slot.t_glob).map_err(|e| format!("rebind glob err: {e}"))?;
            let sess = if n_bucket == BUCKET_N_SMALL { &mut bm.sess_n32 } else { &mut bm.sess_n64 };
            let outputs = sess
                .run_binding(&slot.io)
                .map_err(|e| format!("board run_binding err: {e}"))?;
            let mut res = Vec::with_capacity(slot.out_names.len());
            for i in 0..slot.out_names.len() {
                let (_, sl) = outputs[i]
                    .try_extract_tensor::<f32>()
                    .map_err(|e| format!("extract board out[{i}] err: {e}"))?;
                let stride = sl.len() / b_bucket.max(1);
                res.push(sl[..batch_size * stride].to_vec());
            }
            return Ok(res);
        }
    }

    // Generic fallback (CPU EP or B > 128)
    let mut ent_b = vec![0.0f32; batch_size * n_bucket * model_fe];
    let mut pair_b = vec![0.0f32; batch_size * n_bucket * n_bucket * fp];
    let mut glob_b = vec![0.0f32; batch_size * fg];
    fill_bucket_buffers(&mut ent_b, &mut pair_b, &mut glob_b, ent, pair, glob, batch_size, batch_size, n_in, n_bucket, model_fe);

    let t_ent = TensorRef::from_array_view(([batch_size, n_bucket, model_fe], ent_b.as_slice()))
        .map_err(|e| format!("ent tensor err: {e}"))?;
    let t_pair = TensorRef::from_array_view(([batch_size, n_bucket, n_bucket, fp], pair_b.as_slice()))
        .map_err(|e| format!("pair tensor err: {e}"))?;
    let t_glob = TensorRef::from_array_view(([batch_size, fg], glob_b.as_slice()))
        .map_err(|e| format!("glob tensor err: {e}"))?;
    let sess = if n_bucket == BUCKET_N_SMALL { &mut bm.sess_n32 } else { &mut bm.sess_n64 };
    let outputs = sess
        .run(ort::inputs![
            "ent" => t_ent,
            "pair" => t_pair,
            "glob" => t_glob
        ])
        .map_err(|e| format!("board onnx run err: {e}"))?;

    let mut res = Vec::with_capacity(outputs.len());
    for i in 0..outputs.len() {
        let (_, sl) = outputs[i]
            .try_extract_tensor::<f32>()
            .map_err(|e| format!("extract board out[{i}] err: {e}"))?;
        res.push(sl.to_vec());
    }
    Ok(res)
}

/// Initialize ORT runtime and load Policy, Value, and optional True Afterstate ONNX models on 4090 GPU FP16.
pub fn load_onnx_models_ext(
    policy_path: Option<&str>,
    value_path: Option<&str>,
    afterstate_path: Option<&str>,
    dll_path: Option<&str>,
    use_gpu: bool,
    prefer_trt: bool,
) -> Result<String, String> {
    let hint = afterstate_path.or(policy_path).or(value_path);
    let st = ensure_env(dll_path, hint)?;
    let mut pol_ep = "unchanged".to_string();
    let mut val_ep = "unchanged".to_string();
    let mut aft_ep = "unchanged".to_string();

    if let Some(pp) = policy_path {
        if !pp.is_empty() {
            let bm = build_bucketed_model(&st.env, pp, &st.cache_dir, ModelKind::Policy, use_gpu, prefer_trt)?;
            pol_ep = bm.ep_name.clone();
            *st.policy.lock().map_err(|_| "policy lock poisoned")? = Some(bm);
        }
    }
    if let Some(vp) = value_path {
        if !vp.is_empty() {
            let bm = build_bucketed_model(&st.env, vp, &st.cache_dir, ModelKind::Value, use_gpu, prefer_trt)?;
            val_ep = bm.ep_name.clone();
            *st.value.lock().map_err(|_| "value lock poisoned")? = Some(bm);
        }
    }
    if let Some(ap) = afterstate_path {
        if !ap.is_empty() {
            let bm = build_bucketed_model(&st.env, ap, &st.cache_dir, ModelKind::Afterstate, use_gpu, prefer_trt)?;
            aft_ep = bm.ep_name.clone();
            let gen = AFTERSTATE_GEN.fetch_add(1, AtomicOrd::SeqCst) + 1;
            *st.afterstate.lock().map_err(|_| "afterstate lock poisoned")? = Some(bm);
            *st.afterstate_meta.lock().map_err(|_| "afterstate_meta lock poisoned")? =
                Some((ap.to_string(), use_gpu, prefer_trt, gen));
        }
    }

    // Warm up ALL fixed-bucket engines (N=32 & N=64, B in {1, 16, 64, 128}) so live turns experience zero JIT/pinned allocation spike!
    if has_policy_model() {
        let k = crate::search::MAX_NN_CANDS;
        for n in [BUCKET_N_SMALL, BUCKET_N_LARGE] {
            for b in [1usize, 16usize, 64usize, 128usize] {
                let ent = vec![0.0f32; b * n * crate::search::F_ENT];
                let pair = vec![0.0f32; b * n * n * crate::search::F_PAIR];
                let cand = vec![0.0f32; b * k * crate::search::F_CAND];
                let glob = vec![0.0f32; b * crate::search::F_GLOBAL];
                let _ = eval_policy_batch(&ent, &pair, &cand, &glob, b, n, k);
            }
        }
    }
    if has_value_model() {
        for n in [BUCKET_N_SMALL, BUCKET_N_LARGE] {
            for b in [1usize, 16usize, 64usize, 128usize] {
                let ent = vec![0.0f32; b * n * crate::search::F_ENT];
                let pair = vec![0.0f32; b * n * n * crate::search::F_PAIR];
                let glob = vec![0.0f32; b * crate::search::F_GLOBAL];
                let _ = eval_value_batch(&ent, &pair, &glob, b, n);
            }
        }
    }
    if has_afterstate_model() {
        for n in [BUCKET_N_SMALL, BUCKET_N_LARGE] {
            for b in [1usize, 16usize, 64usize, 128usize] {
                let ent = vec![0.0f32; b * n * crate::search::F_ENT];
                let pair = vec![0.0f32; b * n * n * crate::search::F_PAIR];
                let glob = vec![0.0f32; b * crate::search::F_GLOBAL];
                let _ = eval_afterstate_batch(&ent, &pair, &glob, b, n);
            }
        }
    }

    Ok(format!(
        "dll={} policy_ep={} value_ep={} afterstate_ep={}",
        st.dll_path, pol_ep, val_ep, aft_ep
    ))
}

/// Backward-compatible loader wrapper (defaults to 4090 GPU TensorRT FP16 -> CUDA EP fallback).
pub fn load_onnx_models(
    policy_path: Option<&str>,
    value_path: Option<&str>,
    dll_path: Option<&str>,
    use_cuda: bool,
) -> Result<String, String> {
    load_onnx_models_ext(policy_path, value_path, None, dll_path, use_cuda, true)
}

#[inline]
pub fn has_policy_model() -> bool {
    ORT_STATE
        .get()
        .and_then(|st| st.policy.lock().ok().map(|g| g.is_some()))
        .unwrap_or(false)
}

#[inline]
pub fn has_value_model() -> bool {
    ORT_STATE
        .get()
        .and_then(|st| st.value.lock().ok().map(|g| g.is_some()))
        .unwrap_or(false)
}

/// Load a secondary True Afterstate ONNX model into slot 1 for single-GPU-process Head-to-Head Fair Mirror.
pub fn load_afterstate_alt_onnx(
    afterstate_path: &str,
    dll_path: Option<&str>,
    use_gpu: bool,
    prefer_trt: bool,
) -> Result<String, String> {
    if afterstate_path.is_empty() {
        return Err("empty afterstate_alt path".to_string());
    }
    let st = ensure_env(dll_path, Some(afterstate_path))?;
    let bm = build_bucketed_model(&st.env, afterstate_path, &st.cache_dir, ModelKind::Afterstate, use_gpu, prefer_trt)?;
    let ep_name = bm.ep_name.clone();
    *st.afterstate_alt.lock().map_err(|_| "afterstate_alt lock poisoned")? = Some(bm);
    let prev = set_active_afterstate_slot(1);
    for n in [BUCKET_N_SMALL, BUCKET_N_LARGE] {
        for b in [1usize, 16usize, 64usize, 128usize] {
            let ent = vec![0.0f32; b * n * crate::search::F_ENT];
            let pair = vec![0.0f32; b * n * n * crate::search::F_PAIR];
            let glob = vec![0.0f32; b * crate::search::F_GLOBAL];
            let _ = eval_afterstate_batch(&ent, &pair, &glob, b, n);
        }
    }
    set_active_afterstate_slot(prev);
    Ok(format!("dll={} afterstate_alt_ep={}", st.dll_path, ep_name))
}

/// Keep auxiliary models, CPU-only execution and offline batching on their
/// original paths. Only the primary Gen 88 GPU can overlap with CPU play.
pub(crate) fn can_overlap_leaf_inference() -> bool {
    active_afterstate_slot() == 0
        && !is_concurrent_batch_eval_active()
        && !is_rayon_sampling_active()
        && ORT_STATE.get().is_some_and(|st| {
            st.afterstate.lock().is_ok_and(|slot| {
                slot.as_ref().is_some_and(|m| m.uses_cuda_pinned && m.model_fe >= 60)
            })
        })
}

#[inline]
pub fn has_afterstate_model() -> bool {
    let use_alt = active_afterstate_slot() == 1;
    ORT_STATE
        .get()
        .and_then(|st| {
            let m = if use_alt { &st.afterstate_alt } else { &st.afterstate };
            m.lock().ok().map(|g| g.is_some())
        })
        .unwrap_or(false)
}

/// Evaluate Policy+Value ONNX model on a batch `[B, N, F_ENT]`, `[B, N, N, F_PAIR]`, `[B, K, F_CAND]`, `[B, F_GLOBAL]`.
/// Uses pre-allocated reusable `CUDA_PINNED` `IoBinding` for `N in {32, 64}` and `B in {1, 16, 64, 128}`!
pub fn eval_policy_batch(
    ent: &[f32],
    pair: &[f32],
    cand: &[f32],
    glob: &[f32],
    batch_size: usize,
    n_ent: usize,
    n_cand: usize,
) -> Result<(Vec<f32>, Vec<f32>), String> {
    if batch_size == 0 {
        return Ok((Vec::new(), Vec::new()));
    }
    let st = ORT_STATE.get().ok_or_else(|| "ORT not initialized".to_string())?;
    let mut guard = st.policy.lock().map_err(|_| "policy lock poisoned")?;
    let bm = guard.as_mut().ok_or_else(|| "policy ONNX model not loaded".to_string())?;

    let model_fe = bm.model_fe;
    let fp = crate::search::F_PAIR;
    let fc = crate::search::F_CAND;
    let fg = crate::search::F_GLOBAL;
    let n_bucket = select_n_bucket(n_ent);

    if bm.uses_cuda_pinned && batch_size <= 128 {
        let b_bucket = if batch_size == 1 { 1 } else { select_b_bucket(batch_size) };
        let key = (n_bucket, b_bucket, n_cand);
        if !bm.policy_slots.contains_key(&key) {
            let sess_ref = if n_bucket == BUCKET_N_SMALL { &bm.sess_n32 } else { &bm.sess_n64 };
            if let Some(slot) = create_pinned_policy_slot(sess_ref, n_bucket, b_bucket, n_cand, model_fe) {
                bm.policy_slots.insert(key, slot);
            }
        }
        if let Some(slot) = bm.policy_slots.get_mut(&key) {
            fill_bucket_buffers(
                slot.t_ent.extract_tensor_mut().1,
                slot.t_pair.extract_tensor_mut().1,
                slot.t_glob.extract_tensor_mut().1,
                ent,
                pair,
                glob,
                batch_size,
                b_bucket,
                n_ent,
                n_bucket,
                model_fe,
            );
            let cs = slot.t_cand.extract_tensor_mut().1;
            let c_len = batch_size * n_cand * fc;
            if batch_size == b_bucket {
                cs.copy_from_slice(&cand[..c_len]);
            } else {
                cs.fill(0.0);
                cs[..c_len].copy_from_slice(&cand[..c_len]);
            }
            slot.io.bind_input("ent", &slot.t_ent).map_err(|e| format!("rebind ent err: {e}"))?;
            slot.io.bind_input("pair", &slot.t_pair).map_err(|e| format!("rebind pair err: {e}"))?;
            slot.io.bind_input("cand", &slot.t_cand).map_err(|e| format!("rebind cand err: {e}"))?;
            slot.io.bind_input("glob", &slot.t_glob).map_err(|e| format!("rebind glob err: {e}"))?;
            let sess = if n_bucket == BUCKET_N_SMALL { &mut bm.sess_n32 } else { &mut bm.sess_n64 };
            let outputs = sess
                .run_binding(&slot.io)
                .map_err(|e| format!("policy run_binding err: {e}"))?;
            let (_, logits_slice) = outputs[0]
                .try_extract_tensor::<f32>()
                .map_err(|e| format!("extract logits err: {e}"))?;
            let logits = logits_slice[..batch_size * n_cand].to_vec();
            let vals = if slot.out_names.len() >= 2 {
                outputs[1]
                    .try_extract_tensor::<f32>()
                    .map(|(_, s)| s[..batch_size].to_vec())
                    .unwrap_or_else(|_| vec![0.0f32; batch_size])
            } else {
                vec![0.0f32; batch_size]
            };
            return Ok((logits, vals));
        }
    }

    let mut ent_b = vec![0.0f32; batch_size * n_bucket * model_fe];
    let mut pair_b = vec![0.0f32; batch_size * n_bucket * n_bucket * fp];
    let mut glob_b = vec![0.0f32; batch_size * fg];
    fill_bucket_buffers(&mut ent_b, &mut pair_b, &mut glob_b, ent, pair, glob, batch_size, batch_size, n_ent, n_bucket, model_fe);

    let t_ent = TensorRef::from_array_view(([batch_size, n_bucket, model_fe], ent_b.as_slice()))
        .map_err(|e| format!("ent tensor err: {e}"))?;
    let t_pair = TensorRef::from_array_view(([batch_size, n_bucket, n_bucket, fp], pair_b.as_slice()))
        .map_err(|e| format!("pair tensor err: {e}"))?;
    let t_cand = TensorRef::from_array_view(([batch_size, n_cand, fc], cand))
        .map_err(|e| format!("cand tensor err: {e}"))?;
    let t_glob = TensorRef::from_array_view(([batch_size, fg], glob_b.as_slice()))
        .map_err(|e| format!("glob tensor err: {e}"))?;

    let sess = if n_bucket == BUCKET_N_SMALL { &mut bm.sess_n32 } else { &mut bm.sess_n64 };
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
    let vals = if outputs.len() >= 2 {
        outputs[1]
            .try_extract_tensor::<f32>()
            .map(|(_, s)| s.to_vec())
            .unwrap_or_else(|_| vec![0.0f32; batch_size])
    } else {
        vec![0.0f32; batch_size]
    };
    Ok((logits, vals))
}

/// Evaluate Policy+Value ONNX model on a single public graph (routed into fixed `N in {32, 64}` GPU bucket).
pub fn eval_policy_single(
    ent: &[f32],
    pair: &[f32],
    cand: &[f32],
    glob: &[f32],
    n_ent: usize,
    n_cand: usize,
) -> Result<(Vec<f32>, f32), String> {
    let (logits, vals) = eval_policy_batch(ent, pair, cand, glob, 1, n_ent, n_cand)?;
    Ok((logits, vals.first().copied().unwrap_or(0.0)))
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
    let mut guard = st.value.lock().map_err(|_| "value lock poisoned")?;
    let bm = guard.as_mut().ok_or_else(|| "value ONNX model not loaded".to_string())?;
    let mut outs = run_board_bucketed(bm, ent, pair, glob, batch_size, n_ent)?;
    Ok(outs.swap_remove(0))
}

/// Evaluate True Afterstate batch `[B, N, F_ENT]`, `[B, N, N, F_PAIR]`, `[B, F_GLOBAL]` on RTX 4090 FP16!
/// - When the Phase 3 `afterstate` model (`gen79_afterstate_8m.onnx`) is loaded: returns `(board_emb_flat, values, aux_risk)`.
/// - When only the Value model is loaded (Phase 0 smoke benchmark / fallback): runs the Value model and returns `(empty, values, empty)`.
pub fn eval_afterstate_batch(
    ent: &[f32],
    pair: &[f32],
    glob: &[f32],
    batch_size: usize,
    n_ent: usize,
) -> Result<(Vec<f32>, Vec<f32>, Vec<f32>), String> {
    if batch_size == 0 {
        return Ok((Vec::new(), Vec::new(), Vec::new()));
    }
    let st = ORT_STATE.get().ok_or_else(|| "ORT not initialized".to_string())?;
    let aft_mutex = if active_afterstate_slot() == 1 { &st.afterstate_alt } else { &st.afterstate };
    let mut aft_guard = aft_mutex.lock().map_err(|_| "afterstate lock poisoned")?;
    if let Some(bm) = aft_guard.as_mut() {
        let mut outs = run_board_bucketed(bm, ent, pair, glob, batch_size, n_ent)?;
        if outs.len() >= 3 {
            let aux = outs.remove(2);
            let val = outs.remove(1);
            let emb = outs.remove(0);
            return Ok((emb, val, aux));
        } else if outs.len() == 2 {
            let val = outs.remove(1);
            let emb = outs.remove(0);
            return Ok((emb, val, Vec::new()));
        } else if outs.len() == 1 {
            let val = outs.remove(0);
            return Ok((Vec::new(), val, Vec::new()));
        }
        return Err("afterstate model produced 0 outputs".to_string());
    }
    drop(aft_guard);
    let vals = eval_value_batch(ent, pair, glob, batch_size, n_ent)?;
    Ok((Vec::new(), vals, Vec::new()))
}

/// Zero-allocation Rayon-parallel pack from `CompactBoardState` directly into a reusable `CUDA_PINNED` bucket!
/// Eliminates both the 7-12 MB heap `vec![0.0]` allocation and the single-threaded `fill_bucket_buffers` copy!
fn fill_compact_states_parallel(
    dst_ent: &mut [f32],
    dst_pair: &mut [f32],
    dst_glob: &mut [f32],
    states: &[crate::search::CompactBoardState],
    b_bucket: usize,
    n_bucket: usize,
    model_fe: usize,
    allow_par: bool,
) {
    use rayon::prelude::*;
    let src_fe = crate::search::F_ENT;
    let dst_fe = model_fe;
    let copy_fe = src_fe.min(dst_fe);
    let fp = crate::search::F_PAIR;
    let fg = crate::search::F_GLOBAL;
    let ent_stride = n_bucket * dst_fe;
    let pair_stride = n_bucket * n_bucket * fp;
    let copy_b = states.len().min(b_bucket);

    let fill_one = |(((e_dst, p_dst), g_dst), st): (
        ((&mut [f32], &mut [f32]), &mut [f32]),
        &crate::search::CompactBoardState,
    )| {
        let ni = (st.n_ent as usize).min(n_bucket);
        if src_fe == dst_fe {
            e_dst[..ni * dst_fe].copy_from_slice(&st.ent[..ni * dst_fe]);
        } else {
            for ti in 0..ni {
                let s_off = ti * src_fe;
                let d_off = ti * dst_fe;
                e_dst[d_off..d_off + copy_fe].copy_from_slice(&st.ent[s_off..s_off + copy_fe]);
                if copy_fe < dst_fe {
                    e_dst[d_off + copy_fe..d_off + dst_fe].fill(0.0);
                }
            }
        }
        if ni < n_bucket {
            e_dst[ni * dst_fe..].fill(0.0);
        }
        crate::search::write_pair_from_compact_strided(&st.geom, &st.los_u64, ni, n_bucket, p_dst);
        if ni < n_bucket {
            for row in 0..ni {
                let r0 = row * n_bucket * fp;
                p_dst[r0 + ni * fp..r0 + n_bucket * fp].fill(0.0);
            }
            p_dst[ni * n_bucket * fp..].fill(0.0);
        }
        g_dst[..fg].copy_from_slice(&st.glob);
    };

    // Always pack inside our dedicated 4-thread `PACK_POOL` (never re-entering the global Rayon pool!),
    // eliminating the global-Rayon mutex deadlock completely while saturating pinned-memory bandwidth.
    if allow_par && copy_b >= 16 {
        get_pack_pool().install(|| {
            dst_ent[..copy_b * ent_stride]
                .par_chunks_mut(ent_stride)
                .zip(dst_pair[..copy_b * pair_stride].par_chunks_mut(pair_stride))
                .zip(dst_glob[..copy_b * fg].par_chunks_mut(fg))
                .zip(states[..copy_b].par_iter())
                .for_each(fill_one);
        });
    } else {
        dst_ent[..copy_b * ent_stride]
            .chunks_mut(ent_stride)
            .zip(dst_pair[..copy_b * pair_stride].chunks_mut(pair_stride))
            .zip(dst_glob[..copy_b * fg].chunks_mut(fg))
            .zip(states[..copy_b].iter())
            .for_each(fill_one);
    }

    if copy_b < b_bucket {
        dst_ent[copy_b * ent_stride..].fill(0.0);
        dst_pair[copy_b * pair_stride..].fill(0.0);
        dst_glob[copy_b * fg..].fill(0.0);
    }
}

/// Fast zero-alloc direct True Afterstate batch evaluation directly from `CompactBoardState`s into `CUDA_PINNED` TRT buckets.
/// When `CONCURRENT_BATCH_EVAL_ACTIVE` is true (offline multi-battle concurrent evaluator), locklessly coalesces
/// across worker threads via `GpuBatcher` (`B=64/128`); serial live `plan_b_server.exe` runs direct zero-wait!
static CONCURRENT_BATCH_EVAL_ACTIVE: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(false);
static RAYON_SAMPLING_ACTIVE: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(false);

/// Toggle concurrent multi-battle GPU batching and return the previous flag state.
pub fn set_concurrent_batch_eval_active(active: bool) -> bool {
    CONCURRENT_BATCH_EVAL_ACTIVE.swap(active, std::sync::atomic::Ordering::AcqRel)
}

#[inline]
pub fn is_concurrent_batch_eval_active() -> bool {
    CONCURRENT_BATCH_EVAL_ACTIVE.load(std::sync::atomic::Ordering::Acquire)
}

/// Mark that callers of `g85_gpu_batcher` are Rayon global-pool workers (so the batcher must NOT re-enter Rayon!).
pub fn set_rayon_sampling_active(active: bool) -> bool {
    RAYON_SAMPLING_ACTIVE.swap(active, std::sync::atomic::Ordering::AcqRel)
}

#[inline]
pub fn is_rayon_sampling_active() -> bool {
    RAYON_SAMPLING_ACTIVE.load(std::sync::atomic::Ordering::Acquire)
}

pub fn eval_afterstate_compact_direct(
    states: &[crate::search::CompactBoardState],
    n_in: usize,
    values_only: bool,
) -> Result<(Vec<f32>, Vec<f32>, Vec<f32>), String> {
    eval_afterstate_compact_direct_ext(states, n_in, values_only, false)
}

pub fn eval_afterstate_compact_direct_ext(
    states: &[crate::search::CompactBoardState],
    n_in: usize,
    values_only: bool,
    want_aux: bool,
) -> Result<(Vec<f32>, Vec<f32>, Vec<f32>), String> {
    if is_concurrent_batch_eval_active() && has_afterstate_model() {
        // When `values_only == false`, callers expect ALL outputs `(emb, val, aux)` identically to direct path!
        let eff_want_aux = want_aux || !values_only;
        return eval_afterstate_batched_gpu_full(states, n_in, !values_only, eff_want_aux);
    }
    eval_afterstate_compact_direct_inner(states, n_in, values_only, want_aux, true)
}

fn eval_afterstate_compact_direct_inner(
    states: &[crate::search::CompactBoardState],
    n_in: usize,
    values_only: bool,
    want_aux: bool,
    allow_par: bool,
) -> Result<(Vec<f32>, Vec<f32>, Vec<f32>), String> {
    let batch_size = states.len();
    if batch_size == 0 {
        return Ok((Vec::new(), Vec::new(), Vec::new()));
    }
    let st = ORT_STATE.get().ok_or_else(|| "ORT not initialized".to_string())?;
    let aft_mutex = if active_afterstate_slot() == 1 { &st.afterstate_alt } else { &st.afterstate };
    let mut aft_guard = aft_mutex.lock().map_err(|_| "afterstate lock poisoned")?;
    if let Some(bm) = aft_guard.as_mut() {
        let n_bucket = select_n_bucket(n_in);
        let model_fe = bm.model_fe;
        if bm.uses_cuda_pinned && batch_size <= 128 {
            let b_bucket = if batch_size == 1 { 1 } else { select_b_bucket(batch_size) };
            let key = (n_bucket, b_bucket);
            if !bm.board_slots.contains_key(&key) {
                let sess_ref = if n_bucket == BUCKET_N_SMALL { &bm.sess_n32 } else { &bm.sess_n64 };
                if let Some(slot) = create_pinned_board_slot(sess_ref, n_bucket, b_bucket, model_fe) {
                    bm.board_slots.insert(key, slot);
                }
            }
            if let Some(slot) = bm.board_slots.get_mut(&key) {
                fill_compact_states_parallel(
                    slot.t_ent.extract_tensor_mut().1,
                    slot.t_pair.extract_tensor_mut().1,
                    slot.t_glob.extract_tensor_mut().1,
                    states,
                    b_bucket,
                    n_bucket,
                    model_fe,
                    allow_par,
                );
                slot.io.bind_input("ent", &slot.t_ent).map_err(|e| format!("rebind ent err: {e}"))?;
                slot.io.bind_input("pair", &slot.t_pair).map_err(|e| format!("rebind pair err: {e}"))?;
                slot.io.bind_input("glob", &slot.t_glob).map_err(|e| format!("rebind glob err: {e}"))?;
                let sess = if n_bucket == BUCKET_N_SMALL { &mut bm.sess_n32 } else { &mut bm.sess_n64 };
                let outputs = sess
                    .run_binding(&slot.io)
                    .map_err(|e| format!("board run_binding err: {e}"))?;
                let n_out = slot.out_names.len();
                if values_only {
                    let v_idx = if n_out >= 2 { 1 } else { 0 };
                    let (_, sl) = outputs[v_idx]
                        .try_extract_tensor::<f32>()
                        .map_err(|e| format!("extract val out err: {e}"))?;
                    let stride = sl.len() / b_bucket.max(1);
                    let val_out = sl[..batch_size * stride].to_vec();
                    let aux_out = if want_aux && n_out >= 3 {
                        let (_, asl) = outputs[2]
                            .try_extract_tensor::<f32>()
                            .map_err(|e| format!("extract aux out err: {e}"))?;
                        let astride = asl.len() / b_bucket.max(1);
                        asl[..batch_size * astride].to_vec()
                    } else {
                        Vec::new()
                    };
                    return Ok((Vec::new(), val_out, aux_out));
                }
                let mut outs = Vec::with_capacity(n_out);
                for i in 0..n_out {
                    let (_, sl) = outputs[i]
                        .try_extract_tensor::<f32>()
                        .map_err(|e| format!("extract board out[{i}] err: {e}"))?;
                    let stride = sl.len() / b_bucket.max(1);
                    outs.push(sl[..batch_size * stride].to_vec());
                }
                if outs.len() >= 3 {
                    let aux = outs.remove(2);
                    let val = outs.remove(1);
                    let emb = outs.remove(0);
                    return Ok((emb, val, aux));
                } else if outs.len() == 2 {
                    let val = outs.remove(1);
                    let emb = outs.remove(0);
                    return Ok((emb, val, Vec::new()));
                } else if outs.len() == 1 {
                    let val = outs.remove(0);
                    return Ok((Vec::new(), val, Vec::new()));
                }
                return Err("afterstate model produced 0 outputs".to_string());
            }
        }
    }
    drop(aft_guard);
    let (ent_b, pair_b, glob_b) = crate::search::pack_compact_states_for_ort(states, n_in);
    eval_afterstate_batch(&ent_b, &pair_b, &glob_b, batch_size, n_in)
}

// =================================================================================================
// Gen 88 High-Throughput GPU Dynamic Batcher:
//   - Dedicated 4-thread `PACK_POOL` (zero global Rayon re-entry -> deadlock-free)
//   - Ping-Pong double-buffered `CUDA_PINNED` slot banks (overlaps CPU pack with TRT FP16 compute)
//   - 2 concurrent TRT FP16 session worker pipelines (saturates RTX 4090 to 90%+ without changing ONNX ABI)
//   - Zero impact on serial live `plan_b_server.exe` or `afterstate_alt` head-to-head slot 1
// =================================================================================================

struct GpuBatchReq {
    states: Vec<crate::search::CompactBoardState>,
    n_bucket: usize,
    want_emb: bool,
    want_aux: bool,
    slot_id: u8,
    reply: std::sync::mpsc::SyncSender<Result<(Vec<f32>, Vec<f32>, Vec<f32>), String>>,
}

struct CoalescedBatch {
    reqs: Vec<GpuBatchReq>,
    all_states: Vec<crate::search::CompactBoardState>,
    lens: Vec<(usize, bool, bool)>,
    n_bucket: usize,
    any_emb: bool,
    any_aux: bool,
    slot_id: u8,
}

struct PingPongSlotBank {
    slots: HashMap<(usize, usize), PinnedBoardSlot>,
}

struct PackedGpuJob {
    bank: PingPongSlotBank,
    key: (usize, usize),
    batch_size: usize,
    reqs: Vec<GpuBatchReq>,
    lens: Vec<(usize, bool, bool)>,
    any_emb: bool,
    any_aux: bool,
}

struct ActiveWorkerPipeline {
    gen: u64,
    model_fe: usize,
    gpu_tx: std::sync::mpsc::SyncSender<PackedGpuJob>,
    free_bank_rx: std::sync::mpsc::Receiver<PingPongSlotBank>,
}

static GPU_BATCHER_TX: OnceLock<std::sync::mpsc::Sender<GpuBatchReq>> = OnceLock::new();

fn dispatch_batch_replies(
    mut reqs: Vec<GpuBatchReq>,
    lens: Vec<(usize, bool, bool)>,
    any_emb: bool,
    any_aux: bool,
    tot_states: usize,
    res: Result<(Vec<f32>, Vec<f32>, Vec<f32>), String>,
) {
    match res {
        Ok((emb, vals, aux)) => {
            let tot = tot_states.max(1);
            let e_stride = if any_emb && !emb.is_empty() { emb.len() / tot } else { 0 };
            let v_stride = vals.len() / tot;
            let a_stride = if any_aux && !aux.is_empty() { aux.len() / tot } else { 0 };
            let mut off = 0usize;
            for (req, (len, want_e, want_a)) in reqs.drain(..).zip(lens.into_iter()) {
                let e_slice = if want_e && e_stride > 0 {
                    emb[off * e_stride..(off + len) * e_stride].to_vec()
                } else {
                    Vec::new()
                };
                let v_slice = if v_stride > 0 {
                    vals[off * v_stride..(off + len) * v_stride].to_vec()
                } else {
                    Vec::new()
                };
                let a_slice = if want_a && a_stride > 0 {
                    aux[off * a_stride..(off + len) * a_stride].to_vec()
                } else {
                    Vec::new()
                };
                off += len;
                let _ = req.reply.send(Ok((e_slice, v_slice, a_slice)));
            }
        }
        Err(e) => {
            for req in reqs.drain(..) {
                let _ = req.reply.send(Err(e.clone()));
            }
        }
    }
}

fn build_ping_pong_bank(bm: &BucketedModel) -> Option<PingPongSlotBank> {
    if !bm.uses_cuda_pinned {
        return None;
    }
    let mut slots = HashMap::with_capacity(8);
    for n_b in [BUCKET_N_SMALL, BUCKET_N_LARGE] {
        let sess_ref = if n_b == BUCKET_N_SMALL { &bm.sess_n32 } else { &bm.sess_n64 };
        for b_b in [1usize, 16usize, 64usize, 128usize] {
            let slot = create_pinned_board_slot(sess_ref, n_b, b_b, bm.model_fe)?;
            slots.insert((n_b, b_b), slot);
        }
    }
    Some(PingPongSlotBank { slots })
}

fn spawn_worker_pipeline(wid: usize) -> Option<ActiveWorkerPipeline> {
    let st = ORT_STATE.get()?;
    let (model_path, use_gpu, prefer_trt, gen) = st.afterstate_meta.lock().ok()?.clone()?;
    if !use_gpu {
        return None;
    }
    let bm = build_bucketed_model(&st.env, &model_path, &st.cache_dir, ModelKind::Afterstate, use_gpu, prefer_trt).ok()?;
    if !bm.uses_cuda_pinned {
        return None;
    }
    let bank_a = build_ping_pong_bank(&bm)?;
    let bank_b = build_ping_pong_bank(&bm)?;
    let model_fe = bm.model_fe;

    let (gpu_tx, gpu_rx) = std::sync::mpsc::sync_channel::<PackedGpuJob>(1);
    let (free_tx, free_rx) = std::sync::mpsc::sync_channel::<PingPongSlotBank>(2);
    let _ = free_tx.send(bank_a);
    let _ = free_tx.send(bank_b);

    let mut sess_n32 = bm.sess_n32;
    let mut sess_n64 = bm.sess_n64;
    std::thread::Builder::new()
        .name(format!("ort_gpu_run_{wid}"))
        .stack_size(16 * 1024 * 1024)
        .spawn(move || {
            while let Ok(mut job) = gpu_rx.recv() {
                let (n_bucket, b_bucket) = job.key;
                let res: Result<(Vec<f32>, Vec<f32>, Vec<f32>), String> = (|| {
                    let slot = job
                        .bank
                        .slots
                        .get_mut(&job.key)
                        .ok_or_else(|| format!("missing ping-pong pinned slot {:?}", job.key))?;
                    slot.io.bind_input("ent", &slot.t_ent).map_err(|e| format!("rebind ent err: {e}"))?;
                    slot.io.bind_input("pair", &slot.t_pair).map_err(|e| format!("rebind pair err: {e}"))?;
                    slot.io.bind_input("glob", &slot.t_glob).map_err(|e| format!("rebind glob err: {e}"))?;
                    let sess = if n_bucket == BUCKET_N_SMALL { &mut sess_n32 } else { &mut sess_n64 };
                    let outputs = sess
                        .run_binding(&slot.io)
                        .map_err(|e| format!("pingpong run_binding err: {e}"))?;
                    let n_out = slot.out_names.len();
                    let bs = job.batch_size;
                    if !job.any_emb {
                        let v_idx = if n_out >= 2 { 1 } else { 0 };
                        let (_, sl) = outputs[v_idx]
                            .try_extract_tensor::<f32>()
                            .map_err(|e| format!("extract val out err: {e}"))?;
                        let stride = sl.len() / b_bucket.max(1);
                        let val_out = sl[..bs * stride].to_vec();
                        let aux_out = if job.any_aux && n_out >= 3 {
                            let (_, asl) = outputs[2]
                                .try_extract_tensor::<f32>()
                                .map_err(|e| format!("extract aux out err: {e}"))?;
                            let astride = asl.len() / b_bucket.max(1);
                            asl[..bs * astride].to_vec()
                        } else {
                            Vec::new()
                        };
                        return Ok((Vec::new(), val_out, aux_out));
                    }
                    let mut outs = Vec::with_capacity(n_out);
                    for i in 0..n_out {
                        let (_, sl) = outputs[i]
                            .try_extract_tensor::<f32>()
                            .map_err(|e| format!("extract board out[{i}] err: {e}"))?;
                        let stride = sl.len() / b_bucket.max(1);
                        outs.push(sl[..bs * stride].to_vec());
                    }
                    if outs.len() >= 3 {
                        let aux = outs.remove(2);
                        let val = outs.remove(1);
                        let emb = outs.remove(0);
                        Ok((emb, val, aux))
                    } else if outs.len() == 2 {
                        let val = outs.remove(1);
                        let emb = outs.remove(0);
                        Ok((emb, val, Vec::new()))
                    } else if outs.len() == 1 {
                        let val = outs.remove(0);
                        Ok((Vec::new(), val, Vec::new()))
                    } else {
                        Err("afterstate model produced 0 outputs".to_string())
                    }
                })();
                dispatch_batch_replies(job.reqs, job.lens, job.any_emb, job.any_aux, job.batch_size, res);
                // Return finished pinned slot bank immediately for Ping-Pong overlap!
                if free_tx.send(job.bank).is_err() {
                    break;
                }
            }
        })
        .ok()?;

    Some(ActiveWorkerPipeline {
        gen,
        model_fe,
        gpu_tx,
        free_bank_rx: free_rx,
    })
}

fn coalesce_into_queue(
    reqs: &mut Vec<GpuBatchReq>,
    n_bucket: usize,
    slot_id: u8,
    work_q: &Arc<(Mutex<VecDeque<CoalescedBatch>>, Condvar)>,
) {
    if reqs.is_empty() {
        return;
    }
    let mut all_states: Vec<crate::search::CompactBoardState> = Vec::with_capacity(128);
    let mut lens: Vec<(usize, bool, bool)> = Vec::with_capacity(reqs.len());
    let mut any_emb = false;
    let mut any_aux = false;
    for r in reqs.iter() {
        lens.push((r.states.len(), r.want_emb, r.want_aux));
        if r.want_emb {
            any_emb = true;
        }
        if r.want_aux {
            any_aux = true;
        }
        all_states.extend_from_slice(&r.states);
    }
    let batch = CoalescedBatch {
        reqs: std::mem::take(reqs),
        all_states,
        lens,
        n_bucket,
        any_emb,
        any_aux,
        slot_id,
    };
    let (lock, cv) = &**work_q;
    let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
    guard.push_back(batch);
    cv.notify_one();
}

fn get_gpu_batcher_tx() -> &'static std::sync::mpsc::Sender<GpuBatchReq> {
    GPU_BATCHER_TX.get_or_init(|| {
        let (tx, rx) = std::sync::mpsc::channel::<GpuBatchReq>();
        let work_q: Arc<(Mutex<VecDeque<CoalescedBatch>>, Condvar)> =
            Arc::new((Mutex::new(VecDeque::with_capacity(8)), Condvar::new()));

        let n_workers: usize = std::env::var("ORT_BATCH_WORKERS")
            .ok()
            .and_then(|s| s.parse::<usize>().ok())
            .unwrap_or(2)
            .clamp(1, 2);

        for wid in 0..n_workers {
            let q_cl = Arc::clone(&work_q);
            std::thread::Builder::new()
                .name(format!("ort_gpu_pack_{wid}"))
                .stack_size(16 * 1024 * 1024)
                .spawn(move || {
                    let mut pipe: Option<ActiveWorkerPipeline> = None;
                    loop {
                        let batch = {
                            let (lock, cv) = &*q_cl;
                            let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
                            while guard.is_empty() {
                                guard = cv.wait(guard).unwrap_or_else(|e| e.into_inner());
                            }
                            guard.pop_front().unwrap()
                        };

                        let batch_size = batch.all_states.len();
                        let cur_gen = AFTERSTATE_GEN.load(AtomicOrd::Acquire);

                        // Slot 1 (`afterstate_alt`) or oversized/CPU fallback uses direct path with `PACK_POOL`.
                        let can_use_pipe = batch.slot_id == 0 && batch_size > 0 && batch_size <= 128;
                        if can_use_pipe {
                            let need_rebuild = match pipe.as_ref() {
                                Some(p) => p.gen != cur_gen,
                                None => true,
                            };
                            if need_rebuild {
                                drop(pipe.take()); // Drop old channel -> old GPU runner exits cleanly & frees VRAM!
                                pipe = spawn_worker_pipeline(wid);
                            }
                        }

                        if can_use_pipe {
                            if let Some(ref p) = pipe {
                                let b_bucket = if batch_size == 1 { 1 } else { select_b_bucket(batch_size) };
                                let key = (batch.n_bucket, b_bucket);
                                if let Ok(mut bank) = p.free_bank_rx.recv() {
                                    if let Some(slot) = bank.slots.get_mut(&key) {
                                        fill_compact_states_parallel(
                                            slot.t_ent.extract_tensor_mut().1,
                                            slot.t_pair.extract_tensor_mut().1,
                                            slot.t_glob.extract_tensor_mut().1,
                                            &batch.all_states,
                                            b_bucket,
                                            batch.n_bucket,
                                            p.model_fe,
                                            true,
                                        );
                                        let job = PackedGpuJob {
                                            bank,
                                            key,
                                            batch_size,
                                            reqs: batch.reqs,
                                            lens: batch.lens,
                                            any_emb: batch.any_emb,
                                            any_aux: batch.any_aux,
                                        };
                                        match p.gpu_tx.send(job) {
                                            Ok(()) => continue,
                                            Err(e) => {
                                                let j = e.0;
                                                dispatch_batch_replies(
                                                    j.reqs,
                                                    j.lens,
                                                    j.any_emb,
                                                    j.any_aux,
                                                    j.batch_size,
                                                    Err("gpu runner channel closed".to_string()),
                                                );
                                                pipe = None;
                                                continue;
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Direct fallback (CPU EP or `afterstate_alt` slot 1): still uses isolated 4-thread `PACK_POOL`!
                        let prev_slot = set_active_afterstate_slot(batch.slot_id);
                        let res = eval_afterstate_compact_direct_inner(
                            &batch.all_states,
                            batch.n_bucket,
                            !batch.any_emb,
                            batch.any_aux,
                            true,
                        );
                        set_active_afterstate_slot(prev_slot);
                        dispatch_batch_replies(
                            batch.reqs,
                            batch.lens,
                            batch.any_emb,
                            batch.any_aux,
                            batch_size,
                            res,
                        );
                    }
                })
                .expect("spawn ort_gpu_pack worker thread");
        }

        let q_disp = Arc::clone(&work_q);
        std::thread::Builder::new()
            .name("g85_gpu_batcher".to_string())
            .stack_size(16 * 1024 * 1024)
            .spawn(move || {
                let mut q32: Vec<GpuBatchReq> = Vec::with_capacity(16);
                let mut b32 = 0usize;
                let mut s32 = 0u8;
                let mut q64: Vec<GpuBatchReq> = Vec::with_capacity(16);
                let mut b64 = 0usize;
                let mut s64 = 0u8;
                let max_b = 128usize;

                while let Ok(first) = rx.recv() {
                    let push_req = |req: GpuBatchReq,
                                    q32: &mut Vec<GpuBatchReq>,
                                    b32: &mut usize,
                                    s32: &mut u8,
                                    q64: &mut Vec<GpuBatchReq>,
                                    b64: &mut usize,
                                    s64: &mut u8| {
                        let ln = req.states.len();
                        let sl = req.slot_id;
                        if req.n_bucket <= BUCKET_N_SMALL {
                            if *b32 > 0 && (*b32 + ln > max_b || *s32 != sl) {
                                coalesce_into_queue(q32, BUCKET_N_SMALL, *s32, &q_disp);
                                *b32 = 0;
                            }
                            if *b32 == 0 { *s32 = sl; }
                            *b32 += ln;
                            q32.push(req);
                            if *b32 >= max_b {
                                coalesce_into_queue(q32, BUCKET_N_SMALL, *s32, &q_disp);
                                *b32 = 0;
                            }
                        } else {
                            if *b64 > 0 && (*b64 + ln > max_b || *s64 != sl) {
                                coalesce_into_queue(q64, BUCKET_N_LARGE, *s64, &q_disp);
                                *b64 = 0;
                            }
                            if *b64 == 0 { *s64 = sl; }
                            *b64 += ln;
                            q64.push(req);
                            if *b64 >= max_b {
                                coalesce_into_queue(q64, BUCKET_N_LARGE, *s64, &q_disp);
                                *b64 = 0;
                            }
                        }
                    };

                    push_req(first, &mut q32, &mut b32, &mut s32, &mut q64, &mut b64, &mut s64);

                    // Coalesce concurrent requests up to 1.2ms so 32 workers pack dense B=64 / B=112..128 batches
                    // without zero-padding waste (never flush a half-empty q32 just because q64 filled!).
                    let deadline = std::time::Instant::now() + std::time::Duration::from_micros(1200);
                    let mut hit_deadline = false;
                    loop {
                        while let Ok(nxt) = rx.try_recv() {
                            push_req(nxt, &mut q32, &mut b32, &mut s32, &mut q64, &mut b64, &mut s64);
                        }
                        if b32 >= 112 || b64 >= 112 || b64 == 64 || b32 == 64 {
                            break;
                        }
                        let now = std::time::Instant::now();
                        if now >= deadline {
                            hit_deadline = true;
                            break;
                        }
                        let rem = (deadline - now).min(std::time::Duration::from_micros(200));
                        match rx.recv_timeout(rem) {
                            Ok(nxt) => push_req(nxt, &mut q32, &mut b32, &mut s32, &mut q64, &mut b64, &mut s64),
                            Err(std::sync::mpsc::RecvTimeoutError::Timeout) => {
                                if std::time::Instant::now() >= deadline {
                                    hit_deadline = true;
                                    break;
                                }
                            }
                            Err(std::sync::mpsc::RecvTimeoutError::Disconnected) => {
                                hit_deadline = true;
                                break;
                            }
                        }
                    }

                    if !q32.is_empty() && (hit_deadline || b32 >= 112 || b32 == 64) {
                        coalesce_into_queue(&mut q32, BUCKET_N_SMALL, s32, &q_disp);
                        b32 = 0;
                    }
                    if !q64.is_empty() && (hit_deadline || b64 >= 112 || b64 == 64) {
                        coalesce_into_queue(&mut q64, BUCKET_N_LARGE, s64, &q_disp);
                        b64 = 0;
                    }
                    // Drain any remaining partial bucket if no more immediate requests are waiting so callers never hang!
                    if (!q32.is_empty() || !q64.is_empty()) && rx.try_recv().map(|nxt| {
                        push_req(nxt, &mut q32, &mut b32, &mut s32, &mut q64, &mut b64, &mut s64);
                    }).is_err() {
                        if !q32.is_empty() {
                            coalesce_into_queue(&mut q32, BUCKET_N_SMALL, s32, &q_disp);
                            b32 = 0;
                        }
                        if !q64.is_empty() {
                            coalesce_into_queue(&mut q64, BUCKET_N_LARGE, s64, &q_disp);
                            b64 = 0;
                        }
                    }
                }
            })
            .expect("spawn g85_gpu_batcher thread");
        tx
    })
}

/// Lockless batched GPU evaluation supporting `(emb, vals, aux)` for concurrent battle workers & samplers (`B=64/128`).
pub fn eval_afterstate_batched_gpu_full(
    states: &[crate::search::CompactBoardState],
    n_in: usize,
    want_emb: bool,
    want_aux: bool,
) -> Result<(Vec<f32>, Vec<f32>, Vec<f32>), String> {
    if states.is_empty() {
        return Ok((Vec::new(), Vec::new(), Vec::new()));
    }
    if !has_afterstate_model() {
        return Err("afterstate model not loaded".to_string());
    }
    // Split oversized inputs (>128) cleanly into 128-board chunks
    if states.len() > 128 {
        let mut all_e = Vec::new();
        let mut all_v = Vec::new();
        let mut all_a = Vec::new();
        for ch in states.chunks(128) {
            let (e, v, a) = eval_afterstate_batched_gpu_full(ch, n_in, want_emb, want_aux)?;
            all_e.extend_from_slice(&e);
            all_v.extend_from_slice(&v);
            all_a.extend_from_slice(&a);
        }
        return Ok((all_e, all_v, all_a));
    }
    let n_bucket = select_n_bucket(n_in);
    let slot_id = active_afterstate_slot();
    let (rtx, rrx) = std::sync::mpsc::sync_channel(1);
    let req = GpuBatchReq {
        states: states.to_vec(),
        n_bucket,
        want_emb,
        want_aux,
        slot_id,
        reply: rtx,
    };
    get_gpu_batcher_tx()
        .send(req)
        .map_err(|_| "gpu_batcher channel closed".to_string())?;
    rrx.recv()
        .map_err(|_| "gpu_batcher reply dropped".to_string())?
}

/// Lockless batched GPU evaluation for concurrent Rayon sampling workers (`1` dedicated GPU thread, `B=64/128`).
pub fn eval_afterstate_batched_gpu(
    states: &[crate::search::CompactBoardState],
    n_in: usize,
    want_aux: bool,
) -> Result<(Vec<f32>, Vec<f32>), String> {
    let (_e, v, a) = eval_afterstate_batched_gpu_full(states, n_in, false, want_aux)?;
    Ok((v, a))
}

#[test]
fn compact_repacking_clears_rows_columns_features_and_unused_boards() {
    use crate::search::{CompactBoardState, F_ENT, F_GLOBAL, F_PAIR};
    for n in [32, 64] {
        for width in [60, F_ENT, F_ENT + 2] {
            let mut ent = vec![42.0; 16 * n * width];
            let mut pairs = vec![42.0; 16 * n * n * F_PAIR];
            let mut glob = vec![42.0; 16 * F_GLOBAL];
            let mut boards = vec![CompactBoardState {
                n_ent: n as u8, ent: vec![3.0; n * F_ENT], geom: vec![1; n * 6],
                los_u64: vec![u64::MAX; n], glob: [5.0; F_GLOBAL],
            }; 16];
            fill_compact_states_parallel(&mut ent, &mut pairs, &mut glob, &boards, 16, n, width, true);
            boards[0].n_ent = 1;
            boards[0].los_u64[0] = 0;
            fill_compact_states_parallel(&mut ent, &mut pairs, &mut glob, &boards[..1], 16, n, width, false);
            assert!(ent[..width.min(F_ENT)].iter().all(|&v| v == 3.0));
            assert!(ent[width.min(F_ENT)..].iter().all(|&v| v == 0.0));
            assert_eq!(pairs[5], 0.0);
            assert!(pairs[F_PAIR..].iter().all(|&v| v == 0.0));
            assert!(glob[F_GLOBAL..].iter().all(|&v| v == 0.0));
        }
    }
}
