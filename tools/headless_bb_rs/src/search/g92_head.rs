//! Gen 92 Block 3: Zero-GPU-Overhead Pure-CPU Single-Active Dual-MoE Head **`G92H`**.
//!
//! Magic: `0x4739_3248` (`G92H`, matching `G88H = 0x4738_3848` / `G87H = 0x4738_3748` convention).
//!
//! # Exact Binary Layout (Little-Endian, matched 1:1 byte-for-byte by `claude_project/g92/run_block3_g92h.py`)
//!
//! 1. **Header** `<8I` (32 bytes):
//!    - `[0..4]`   `magic: u32 = 0x4739_3248`
//!    - `[4..8]`   `version: u32 = 1`
//!    - `[8..12]`  `d_model: u32 = 320`
//!    - `[12..16]` `f_cand: u32 = 36`
//!    - `[16..20]` `pol_u_dim: u32 = 192`
//!    - `[20..24]` `pol_hidden: u32 = 160`
//!    - `[24..28]` `n_pol_experts: u32 = 28` (`NUM_DOCTRINES(7) * NUM_REGIMES(4)`)
//!    - `[28..32]` `n_sym_experts: u32 = 6`  (`NUM_SYM_EXPERTS(6)`)
//!
//! 2. **Per-Expert Anchor-0 Soup Weights**:
//!    - `alpha_pol: [f32; n_pol_experts]` (default `112` bytes). `0.0` skips expert & returns pure `G88H`.
//!    - `alpha_sym: [f32; n_sym_experts]` (default `24` bytes).  `0.0` skips expert & returns pure backbone `v_raw`.
//!
//! 3. **Self-Contained Embedded Anchor Head (`G88H` / `G87H` / `G79I`)**:
//!    - `g88h_len: u32` (4 bytes)
//!    - `g88h_bytes: [u8; g88h_len]` (e.g. `3,309,340` B for `dim_in=1040` or `3,319,580` B for `dim_in=1048`)
//!
//! 4. **Policy Experts** (`n_pol_experts = 28` contiguous dense FP32 blocks, index `e = doctrine_id * 4 + regime_id`):
//!    - `pol_dim_in = 3 * d_model + 2 * 24 + 2 * f_cand + 4 + 2 * 6` (`= 1096` for `d=320, f_cand=36`)
//!    - `z_dim = 3 * pol_u_dim` (`= 576` for `pol_u_dim=192`)
//!    - Input vector `x_k` (`[pol_dim_in]`):
//!      `[h_post_k - h_pre (d), h_post_k - h_post_0 (d), h_post_k (d),`
//!      ` clamp(tac_post_k, -3, 3) (24), clamp(tac_post_k, -3, 3) - clamp(tac_pre, -3, 3) (24),`
//!      ` clamp(cand_k, -3, 3) (f_cand), clamp(cand_k, -3, 3) - clamp(cand_0, -3, 3) (f_cand),`
//!      ` v_pre (1), v_post_k (1), v_post_k - v_post_0 (1),`
//!      ` aux_k[0..6] (6), aux_k[0..6] - aux_0[0..6] (6), is_base_arm (1)]`
//!      (Note: `v_pre` and `v_posts` are post-`tanh` values in `[-1, 1]`, matching `AfterstateHead`!)
//!    - Dense FP32 tensors in exact order:
//!      - `w1:      [pol_u_dim, pol_dim_in]`
//!      - `b1:      [pol_u_dim]`
//!      - `ln1_w:   [pol_u_dim]`
//!      - `ln1_b:   [pol_u_dim]`
//!      - `w2_c:    [pol_hidden, z_dim]`     (combat readout)
//!      - `b2_c:    [pol_hidden]`
//!      - `ln2_w_c: [pol_hidden]`
//!      - `ln2_b_c: [pol_hidden]`
//!      - `w3_c:    [pol_hidden]`
//!      - `b3_c:    [1]`
//!      - `w2_o:    [pol_hidden, z_dim]`     (open readout)
//!      - `b2_o:    [pol_hidden]`
//!      - `ln2_w_o: [pol_hidden]`
//!      - `ln2_b_o: [pol_hidden]`
//!      - `w3_o:    [pol_hidden]`
//!      - `b3_o:    [1]`
//!    - Per-expert float count:
//!      `pol_u_dim * pol_dim_in + 3 * pol_u_dim + 2 * (pol_hidden * 3 * pol_u_dim + 4 * pol_hidden + 1)`
//!      (`= 396,610` floats `= 1,586,440` bytes for `u=192, h=160, dim_in=1096`).
//!
//! 5. **Symmetric Value Experts** (`n_sym_experts = 6` contiguous dense FP32 blocks, index `s = sym_id`):
//!    - `sym_dim_in = d_model + 24 + 16` (`= 360` for `d=320`)
//!    - Fixed hidden dims: `SYM_H1 = 144`, `SYM_H2 = 64`, `SYM_OUT = 4`
//!    - Input vector `x` (`[sym_dim_in]`):
//!      `[h_board (d), clamp(tac_24, -3, 3) (24), clamp(clean_glob16(glob), -3, 3) (16)]`
//!      (where `clean_glob16` strictly zeroes `glob[13]` / oath so no side-asymmetric token can leak).
//!    - Forward:
//!      - `h1 = gelu_tanh(LN1(w1 @ x + b1))`
//!      - `h2 = gelu_tanh(LN2(w2 @ h1 + b2))`
//!      - `out = w3 @ h2 + b3` -> `[dv_logit, w_logit, d_logit, l_logit]`
//!    - Dense FP32 tensors in exact order:
//!      - `w1:    [144, sym_dim_in]`
//!      - `b1:    [144]`
//!      - `ln1_w: [144]`
//!      - `ln1_b: [144]`
//!      - `w2:    [64, 144]`
//!      - `b2:    [64]`
//!      - `ln2_w: [64]`
//!      - `ln2_b: [64]`
//!      - `w3:    [4, 64]`
//!      - `b3:    [4]`
//!    - Per-expert float count:
//!      `144 * sym_dim_in + 3 * 144 + 64 * 144 + 3 * 64 + 4 * 64 + 4`
//!      (`= 61,940` floats `= 247,760` bytes for `d=320`).
//!
//! Total exact default size (`g88h_len = 3,309,340`):
//! `32 + 112 + 24 + 4 + 3,309,340 + 28 * 1,586,440 + 6 * 247,760 = 49,216,392` bytes (`49.22 MB`).
//!
//! ## Examples
//!
//! ```rust
//! use headless_bb_rs::search::*;
//! assert_eq!(G92H_TAC_DIM, 24);
//! ```
//!
//! ```rust
//! use headless_bb_rs::search::*;
//! assert!(G92Head::is_g92h_bytes(&G92H_MAGIC.to_le_bytes()));
//! ```
//!
//! ```rust
//! use headless_bb_rs::search::*;
//! let t = [1.0; G92H_TAC_DIM];
//! assert_eq!(swap_tac24(&swap_tac24(&t)), t);
//! ```
//!
//! ```rust
//! use headless_bb_rs::search::*;
//! assert_eq!(g92_pol_dim_in(320, 36), 1096);
//! ```
//!
//! # Minimal Integration Snippet (paste manually during Block 3 wiring — DO NOT edit from W-B3)
//!
//! - `src/search/mod.rs`:
//!   ```text
//!   mod g92_head;
//!   pub use g92_head::*;
//!   ```
//!
//! - `src/search/afterstate.rs`:
//!   1. In `load_afterstate_head_file(path)` / `load_afterstate_head_alt_file(path)`:
//!      ```text
//!      let raw = std::fs::read(path).map_err(|e| format!("read head {path}: {e}"))?;
//!      if G92Head::is_g92h_bytes(&raw) {
//!          let msg = load_g92_head_from_bytes(&raw, false)?; // true for alt slot 1
//!          return Ok(msg);
//!      }
//!      ```
//!   2. In `has_afterstate_scorer()`:
//!      return `true` if either `active_g92_head_has_value()` or `active_head_cell()` is `Some(_)`.
//!   3. In `eval_afterstate_antisym_values` (around **line 2669**):
//!      ```text
//!      // Currently: let (_, v_raw, _) = ort_eval::eval_afterstate_batch(&ent_both, &pair_both, &glob_both, 2 * c, n_max)?;
//!      let (emb_both, v_raw, _) = ort_eval::eval_afterstate_batch(&ent_both, &pair_both, &glob_both, 2 * c, n_max)?;
//!      // When G92H is active and `sym_ids: &[u8]` are supplied (from `route_sym_state`):
//!      // let d_model = emb_both.len() / (2 * c).max(1);
//!      // for i in 0..c {
//!      //     let h_pos = &emb_both[i * d_model..(i + 1) * d_model];
//!      //     let h_neg = &emb_both[(c + i) * d_model..(c + i + 1) * d_model];
//!      //     let tac_pos = pack_tac24_from_ent(&chunk[i].ent, chunk[i].n_ent as usize, F_ENT, &chunk[i].glob);
//!      //     let tac_neg = swap_tac24(&tac_pos);
//!      //     let glob_pos = clean_glob_16(&chunk[i].glob);
//!      //     let glob_neg = swap_glob_16(&glob_pos);
//!      //     out.push(g92.eval_antisym_value(sym_ids[pos + i], v_raw[i], h_pos, &tac_pos, &glob_pos, v_raw[c + i], h_neg, &tac_neg, &glob_neg));
//!      // }
//!      ```
//!   4. In `eval_afterstate_single_node_with_view` (around **line 2773** / **line 2868**):
//!      ```text
//!      let tac_pre = pack_tac24_from_ent(&boards[0].ent, boards[0].n_ent as usize, F_ENT, &boards[0].glob);
//!      let tac_posts: Vec<[f32; 24]> = boards[1..=k]
//!          .iter()
//!          .map(|cb| pack_tac24_from_ent(&cb.ent, cb.n_ent as usize, F_ENT, &cb.glob))
//!          .collect();
//!      let doc_id = route_doctrine_state(base_ref, 0);
//!      let reg_id = route_regime_state(base_ref, 0);
//!      let mut anc_scores = vec![0.0f32; k];
//!      let mut logits = vec![0.0f32; k];
//!      g92.score_policy_expert(
//!          doc_id, reg_id, g_open, h_pre, &h_post_slices, &tac_pre, &tac_posts,
//!          &cand_feats[..k * F_CAND], v_pre_1b, &v_posts, &aux_posts, &mut anc_scores, &mut logits,
//!      );
//!      ```

use super::{AfterstateHead, AfterstateReadout, F_GLOBAL, NUM_DOCTRINES, NUM_REGIMES, NUM_SYM_EXPERTS};
use std::sync::{Mutex, OnceLock};

pub const G92H_MAGIC: u32 = 0x4739_3248; // "G92H" (matches G88H = 0x4738_3848)
pub const G92H_VERSION: u32 = 1;
pub const G92H_HEADER_BYTES: usize = 32;

pub const G92H_TAC_DIM: usize = 24;
pub const G92H_AUX_DIM: usize = 6;
pub const G92H_DEFAULT_D_MODEL: usize = 320;
pub const G92H_DEFAULT_F_CAND: usize = 36;
pub const G92H_DEFAULT_POL_U_DIM: usize = 192;
pub const G92H_DEFAULT_POL_HIDDEN: usize = 160;

pub const G92H_SYM_H1: usize = 144;
pub const G92H_SYM_H2: usize = 64;
pub const G92H_SYM_OUT: usize = 4;

static G92_HEAD: OnceLock<Mutex<Option<G92Head>>> = OnceLock::new();
static G92_HEAD_ALT: OnceLock<Mutex<Option<G92Head>>> = OnceLock::new();

#[inline]
pub fn g92_pol_dim_in(d_model: usize, f_cand: usize) -> usize {
    3 * d_model + 2 * G92H_TAC_DIM + 2 * f_cand + 4 + 2 * G92H_AUX_DIM
}

#[inline]
pub fn g92_sym_dim_in(d_model: usize) -> usize {
    d_model + G92H_TAC_DIM + F_GLOBAL
}

#[inline]
pub fn g92_pol_readout_f32(pol_u_dim: usize, pol_hidden: usize) -> usize {
    pol_hidden * (3 * pol_u_dim) + 4 * pol_hidden + 1
}

#[inline]
pub fn g92_pol_expert_f32(d_model: usize, f_cand: usize, pol_u_dim: usize, pol_hidden: usize) -> usize {
    let dim_in = g92_pol_dim_in(d_model, f_cand);
    pol_u_dim * dim_in + 3 * pol_u_dim + 2 * g92_pol_readout_f32(pol_u_dim, pol_hidden)
}

#[inline]
pub fn g92_sym_expert_f32(d_model: usize) -> usize {
    let sym_in = g92_sym_dim_in(d_model);
    G92H_SYM_H1 * sym_in
        + 3 * G92H_SYM_H1
        + G92H_SYM_H2 * G92H_SYM_H1
        + 3 * G92H_SYM_H2
        + G92H_SYM_OUT * G92H_SYM_H2
        + G92H_SYM_OUT
}

#[inline]
pub fn g92_expected_total_bytes(
    d_model: usize,
    f_cand: usize,
    pol_u_dim: usize,
    pol_hidden: usize,
    n_pol_experts: usize,
    n_sym_experts: usize,
    g88h_len: usize,
) -> usize {
    G92H_HEADER_BYTES
        + n_pol_experts * 4
        + n_sym_experts * 4
        + 4
        + g88h_len
        + n_pol_experts * g92_pol_expert_f32(d_model, f_cand, pol_u_dim, pol_hidden) * 4
        + n_sym_experts * g92_sym_expert_f32(d_model) * 4
}

#[inline]
pub fn gelu_tanh(x: f32) -> f32 {
    let c = 0.7978845608f32;
    0.5 * x * (1.0 + (c * (x + 0.044715 * x * x * x)).tanh())
}

#[inline]
fn dot_f32(a: &[f32], b: &[f32]) -> f32 {
    debug_assert_eq!(a.len(), b.len());
    let mut s0 = 0.0f32;
    let mut s1 = 0.0f32;
    let mut s2 = 0.0f32;
    let mut s3 = 0.0f32;
    let mut s4 = 0.0f32;
    let mut s5 = 0.0f32;
    let mut s6 = 0.0f32;
    let mut s7 = 0.0f32;
    let ca = a.chunks_exact(8);
    let cb = b.chunks_exact(8);
    let ra = ca.remainder();
    let rb = cb.remainder();
    for (xa, xb) in ca.zip(cb) {
        s0 += xa[0] * xb[0];
        s1 += xa[1] * xb[1];
        s2 += xa[2] * xb[2];
        s3 += xa[3] * xb[3];
        s4 += xa[4] * xb[4];
        s5 += xa[5] * xb[5];
        s6 += xa[6] * xb[6];
        s7 += xa[7] * xb[7];
    }
    let mut acc = ((s0 + s1) + (s2 + s3)) + ((s4 + s5) + (s6 + s7));
    for (&xa, &xb) in ra.iter().zip(rb.iter()) {
        acc += xa * xb;
    }
    acc
}

#[inline]
fn layernorm_gelu_inplace(pre: &[f32], ln_w: &[f32], ln_b: &[f32], out: &mut [f32]) {
    let n = pre.len();
    let inv_n = 1.0f32 / (n.max(1) as f32);
    let mut sum = 0.0f32;
    for &v in pre {
        sum += v;
    }
    let mean = sum * inv_n;
    let mut sq = 0.0f32;
    for &v in pre {
        let d = v - mean;
        sq += d * d;
    }
    let inv_std = 1.0f32 / (sq * inv_n + 1e-5f32).sqrt();
    for i in 0..n {
        let zn = (pre[i] - mean) * inv_std * ln_w[i] + ln_b[i];
        out[i] = gelu_tanh(zn);
    }
}

/// Swap the paired `[0..12]` and `[12..24]` halves of `tac_24` (matches `pack_tac24_from_ent` equivariance).
#[inline]
pub fn swap_tac24(t: &[f32; G92H_TAC_DIM]) -> [f32; G92H_TAC_DIM] {
    let mut out = [0.0f32; G92H_TAC_DIM];
    out[..12].copy_from_slice(&t[12..24]);
    out[12..24].copy_from_slice(&t[..12]);
    out
}

/// Clamp `glob[16]` to `[-3.0, 3.0]` and zero index `13` (oath) matching `ranker_net.py::forward_board`.
#[inline]
pub fn clean_glob_16(glob: &[f32]) -> [f32; F_GLOBAL] {
    let mut out = [0.0f32; F_GLOBAL];
    for i in 0..F_GLOBAL {
        out[i] = glob.get(i).copied().unwrap_or(0.0).clamp(-3.0, 3.0);
    }
    out[13] = 0.0;
    out
}

/// Swap perspective on a cleaned `glob[16]` matching `swap_packed_board_batch` bit-for-bit.
#[inline]
pub fn swap_glob_16(glob: &[f32; F_GLOBAL]) -> [f32; F_GLOBAL] {
    let mut g = clean_glob_16(glob);
    g.swap(2, 3);
    g.swap(4, 5);
    g.swap(6, 7);
    g.swap(8, 9);
    g[11] = -g[11];
    g[13] = 0.0;
    g.swap(14, 15);
    g
}

#[derive(Clone)]
pub struct G92PolicyReadout {
    pub w2: Vec<f32>,    // [pol_hidden, 3 * pol_u_dim]
    pub b2: Vec<f32>,    // [pol_hidden]
    pub ln2_w: Vec<f32>, // [pol_hidden]
    pub ln2_b: Vec<f32>, // [pol_hidden]
    pub w3: Vec<f32>,    // [pol_hidden]
    pub b3: f32,
}

#[derive(Clone)]
pub struct G92PolicyExpert {
    pub w1: Vec<f32>,    // [pol_u_dim, pol_dim_in]
    pub b1: Vec<f32>,    // [pol_u_dim]
    pub ln1_w: Vec<f32>, // [pol_u_dim]
    pub ln1_b: Vec<f32>, // [pol_u_dim]
    pub combat: G92PolicyReadout,
    pub open: G92PolicyReadout,
}

#[derive(Clone)]
pub struct G92SymValExpert {
    pub w1: Vec<f32>,    // [144, sym_dim_in]
    pub b1: Vec<f32>,    // [144]
    pub ln1_w: Vec<f32>, // [144]
    pub ln1_b: Vec<f32>, // [144]
    pub w2: Vec<f32>,    // [64, 144]
    pub b2: Vec<f32>,    // [64]
    pub ln2_w: Vec<f32>, // [64]
    pub ln2_b: Vec<f32>, // [64]
    pub w3: Vec<f32>,    // [4, 64]
    pub b3: [f32; G92H_SYM_OUT],
}

pub struct G92Head {
    pub version: u32,
    pub d_model: usize,
    pub f_cand: usize,
    pub pol_u_dim: usize,
    pub pol_hidden: usize,
    pub pol_dim_in: usize,
    pub sym_dim_in: usize,
    pub n_pol_experts: usize,
    pub n_sym_experts: usize,
    pub alpha_pol: Vec<f32>,
    pub alpha_sym: Vec<f32>,
    pub anchor_raw: Vec<u8>,
    pub anchor: AfterstateHead,
    pub pol_experts: Vec<G92PolicyExpert>,
    pub sym_experts: Vec<G92SymValExpert>,
}

fn read_u32_le(bytes: &[u8], off: usize) -> Result<u32, String> {
    if off + 4 > bytes.len() {
        return Err(format!("G92H truncated reading u32 at offset {off} (len={})", bytes.len()));
    }
    Ok(u32::from_le_bytes([bytes[off], bytes[off + 1], bytes[off + 2], bytes[off + 3]]))
}

fn read_f32_vec(bytes: &[u8], off: &mut usize, n: usize) -> Result<Vec<f32>, String> {
    let n_bytes = n.checked_mul(4).ok_or_else(|| "G92H f32 slice size overflow".to_string())?;
    let end = off.checked_add(n_bytes).ok_or_else(|| "G92H offset overflow".to_string())?;
    if end > bytes.len() {
        return Err(format!(
            "G92H truncated reading {n} f32s ({n_bytes} B) at offset {} (len={})",
            *off,
            bytes.len()
        ));
    }
    let mut out = Vec::with_capacity(n);
    for chunk in bytes[*off..end].chunks_exact(4) {
        out.push(f32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]));
    }
    *off = end;
    Ok(out)
}

fn push_f32_slice(dst: &mut Vec<u8>, vals: &[f32]) {
    dst.reserve(vals.len() * 4);
    for &v in vals {
        dst.extend_from_slice(&v.to_le_bytes());
    }
}

/// Self-contained parser for embedded `G79I` / `G87H` / `G88H` / `G90H` raw head bytes.
/// Supports both `dim_in = 1040` (`f_cand = 32`) and `dim_in = 1048` (`f_cand = 36`).
pub fn parse_embedded_g88h_bytes(bytes: &[u8]) -> Result<AfterstateHead, String> {
    if bytes.len() < 20 {
        return Err(format!("embedded anchor head too short: {} B", bytes.len()));
    }
    let magic = read_u32_le(bytes, 0)?;
    let is_dual = match magic {
        0x4737_3949 => false, // G79I
        0x4738_3748 | 0x4738_3848 | 0x4739_3048 => true, // G87H / G88H / G90H
        _ => return Err(format!("bad embedded anchor head magic: 0x{magic:08x}")),
    };
    let d_model = read_u32_le(bytes, 4)? as usize;
    let dim_in = read_u32_le(bytes, 8)? as usize;
    let u_dim = read_u32_le(bytes, 12)? as usize;
    let hidden = read_u32_le(bytes, 16)? as usize;
    let readout_f32 = hidden * (u_dim * 3) + hidden * 4 + 1;
    let expected_f32 = u_dim * dim_in + u_dim * 3 + readout_f32 * if is_dual { 2 } else { 1 };
    let expected_bytes = 20 + expected_f32 * 4;
    if bytes.len() < expected_bytes {
        return Err(format!(
            "embedded anchor head truncated: {} < {expected_bytes}",
            bytes.len()
        ));
    }
    let mut off = 20usize;
    let w1 = read_f32_vec(bytes, &mut off, u_dim * dim_in)?;
    let b1 = read_f32_vec(bytes, &mut off, u_dim)?;
    let ln1_w = read_f32_vec(bytes, &mut off, u_dim)?;
    let ln1_b = read_f32_vec(bytes, &mut off, u_dim)?;
    let w2 = read_f32_vec(bytes, &mut off, hidden * u_dim * 3)?;
    let b2 = read_f32_vec(bytes, &mut off, hidden)?;
    let ln2_w = read_f32_vec(bytes, &mut off, hidden)?;
    let ln2_b = read_f32_vec(bytes, &mut off, hidden)?;
    let w3 = read_f32_vec(bytes, &mut off, hidden)?;
    let b3 = read_f32_vec(bytes, &mut off, 1)?[0];
    let open_readout = if is_dual {
        let ow2 = read_f32_vec(bytes, &mut off, hidden * u_dim * 3)?;
        let ob2 = read_f32_vec(bytes, &mut off, hidden)?;
        let oln2_w = read_f32_vec(bytes, &mut off, hidden)?;
        let oln2_b = read_f32_vec(bytes, &mut off, hidden)?;
        let ow3 = read_f32_vec(bytes, &mut off, hidden)?;
        let ob3 = read_f32_vec(bytes, &mut off, 1)?[0];
        Some(AfterstateReadout {
            w2: ow2,
            b2: ob2,
            ln2_w: oln2_w,
            ln2_b: oln2_b,
            w3: ow3,
            b3: ob3,
        })
    } else {
        None
    };
    Ok(AfterstateHead {
        d_model,
        dim_in,
        u_dim,
        hidden,
        w1,
        b1,
        ln1_w,
        ln1_b,
        w2,
        b2,
        ln2_w,
        ln2_b,
        w3,
        b3,
        open_readout,
    })
}

impl G92PolicyExpert {
    #[inline]
    fn eval_readout(ro: &G92PolicyReadout, z_vec: &[f32], hidden: usize, pre2: &mut [f32], act2: &mut [f32]) -> f32 {
        let z_dim = z_vec.len();
        for r in 0..hidden {
            let row = &ro.w2[r * z_dim..(r + 1) * z_dim];
            pre2[r] = ro.b2[r] + dot_f32(row, z_vec);
        }
        layernorm_gelu_inplace(pre2, &ro.ln2_w, &ro.ln2_b, act2);
        ro.b3 + dot_f32(&ro.w3, act2)
    }
}

impl G92Head {
    #[inline]
    pub fn is_g92h_bytes(bytes: &[u8]) -> bool {
        bytes.len() >= 4
            && u32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]) == G92H_MAGIC
    }

    pub fn load_from_file(path: &str) -> Result<Self, String> {
        let bytes = std::fs::read(path).map_err(|e| format!("read G92H {path}: {e}"))?;
        Self::load_from_bytes(&bytes)
    }

    pub fn load_from_bytes(bytes: &[u8]) -> Result<Self, String> {
        if bytes.len() < G92H_HEADER_BYTES {
            return Err(format!("G92H file too short: {} < {G92H_HEADER_BYTES}", bytes.len()));
        }
        let magic = read_u32_le(bytes, 0)?;
        if magic != G92H_MAGIC {
            return Err(format!("bad G92H magic: 0x{magic:08x} (expected 0x{G92H_MAGIC:08x})"));
        }
        let version = read_u32_le(bytes, 4)?;
        if version != G92H_VERSION {
            return Err(format!("unsupported G92H version: {version} (expected {G92H_VERSION})"));
        }
        let d_model = read_u32_le(bytes, 8)? as usize;
        let f_cand = read_u32_le(bytes, 12)? as usize;
        let pol_u_dim = read_u32_le(bytes, 16)? as usize;
        let pol_hidden = read_u32_le(bytes, 20)? as usize;
        let n_pol_experts = read_u32_le(bytes, 24)? as usize;
        let n_sym_experts = read_u32_le(bytes, 28)? as usize;

        if d_model == 0 || f_cand == 0 || pol_u_dim == 0 || pol_hidden == 0 {
            return Err("G92H header has zero dimension".to_string());
        }
        if n_pol_experts != NUM_DOCTRINES * NUM_REGIMES {
            return Err(format!(
                "G92H n_pol_experts mismatch: {n_pol_experts} != {}",
                NUM_DOCTRINES * NUM_REGIMES
            ));
        }
        if n_sym_experts != NUM_SYM_EXPERTS {
            return Err(format!(
                "G92H n_sym_experts mismatch: {n_sym_experts} != {NUM_SYM_EXPERTS}"
            ));
        }

        let mut off = G92H_HEADER_BYTES;
        let alpha_pol = read_f32_vec(bytes, &mut off, n_pol_experts)?;
        let alpha_sym = read_f32_vec(bytes, &mut off, n_sym_experts)?;
        let g88h_len = read_u32_le(bytes, off)? as usize;
        off += 4;

        let expected_total = g92_expected_total_bytes(
            d_model,
            f_cand,
            pol_u_dim,
            pol_hidden,
            n_pol_experts,
            n_sym_experts,
            g88h_len,
        );
        if bytes.len() != expected_total {
            return Err(format!(
                "G92H exact byte length mismatch: got {} != expected {expected_total}",
                bytes.len()
            ));
        }

        let anchor_raw = bytes[off..off + g88h_len].to_vec();
        off += g88h_len;
        let anchor = parse_embedded_g88h_bytes(&anchor_raw)?;
        if anchor.d_model != d_model {
            return Err(format!(
                "G92H embedded anchor d_model mismatch: {} != {d_model}",
                anchor.d_model
            ));
        }

        let pol_dim_in = g92_pol_dim_in(d_model, f_cand);
        let z_dim = 3 * pol_u_dim;
        let mut pol_experts = Vec::with_capacity(n_pol_experts);
        for _ in 0..n_pol_experts {
            let w1 = read_f32_vec(bytes, &mut off, pol_u_dim * pol_dim_in)?;
            let b1 = read_f32_vec(bytes, &mut off, pol_u_dim)?;
            let ln1_w = read_f32_vec(bytes, &mut off, pol_u_dim)?;
            let ln1_b = read_f32_vec(bytes, &mut off, pol_u_dim)?;

            let cw2 = read_f32_vec(bytes, &mut off, pol_hidden * z_dim)?;
            let cb2 = read_f32_vec(bytes, &mut off, pol_hidden)?;
            let cln2_w = read_f32_vec(bytes, &mut off, pol_hidden)?;
            let cln2_b = read_f32_vec(bytes, &mut off, pol_hidden)?;
            let cw3 = read_f32_vec(bytes, &mut off, pol_hidden)?;
            let cb3 = read_f32_vec(bytes, &mut off, 1)?[0];

            let ow2 = read_f32_vec(bytes, &mut off, pol_hidden * z_dim)?;
            let ob2 = read_f32_vec(bytes, &mut off, pol_hidden)?;
            let oln2_w = read_f32_vec(bytes, &mut off, pol_hidden)?;
            let oln2_b = read_f32_vec(bytes, &mut off, pol_hidden)?;
            let ow3 = read_f32_vec(bytes, &mut off, pol_hidden)?;
            let ob3 = read_f32_vec(bytes, &mut off, 1)?[0];

            pol_experts.push(G92PolicyExpert {
                w1,
                b1,
                ln1_w,
                ln1_b,
                combat: G92PolicyReadout {
                    w2: cw2,
                    b2: cb2,
                    ln2_w: cln2_w,
                    ln2_b: cln2_b,
                    w3: cw3,
                    b3: cb3,
                },
                open: G92PolicyReadout {
                    w2: ow2,
                    b2: ob2,
                    ln2_w: oln2_w,
                    ln2_b: oln2_b,
                    w3: ow3,
                    b3: ob3,
                },
            });
        }

        let sym_dim_in = g92_sym_dim_in(d_model);
        let mut sym_experts = Vec::with_capacity(n_sym_experts);
        for _ in 0..n_sym_experts {
            let w1 = read_f32_vec(bytes, &mut off, G92H_SYM_H1 * sym_dim_in)?;
            let b1 = read_f32_vec(bytes, &mut off, G92H_SYM_H1)?;
            let ln1_w = read_f32_vec(bytes, &mut off, G92H_SYM_H1)?;
            let ln1_b = read_f32_vec(bytes, &mut off, G92H_SYM_H1)?;

            let w2 = read_f32_vec(bytes, &mut off, G92H_SYM_H2 * G92H_SYM_H1)?;
            let b2 = read_f32_vec(bytes, &mut off, G92H_SYM_H2)?;
            let ln2_w = read_f32_vec(bytes, &mut off, G92H_SYM_H2)?;
            let ln2_b = read_f32_vec(bytes, &mut off, G92H_SYM_H2)?;

            let w3 = read_f32_vec(bytes, &mut off, G92H_SYM_OUT * G92H_SYM_H2)?;
            let b3_v = read_f32_vec(bytes, &mut off, G92H_SYM_OUT)?;
            let b3 = [b3_v[0], b3_v[1], b3_v[2], b3_v[3]];

            sym_experts.push(G92SymValExpert {
                w1,
                b1,
                ln1_w,
                ln1_b,
                w2,
                b2,
                ln2_w,
                ln2_b,
                w3,
                b3,
            });
        }

        debug_assert_eq!(off, bytes.len());
        Ok(Self {
            version,
            d_model,
            f_cand,
            pol_u_dim,
            pol_hidden,
            pol_dim_in,
            sym_dim_in,
            n_pol_experts,
            n_sym_experts,
            alpha_pol,
            alpha_sym,
            anchor_raw,
            anchor,
            pol_experts,
            sym_experts,
        })
    }

    /// Serialize this `G92Head` back to the exact canonical byte representation.
    pub fn to_bytes(&self) -> Vec<u8> {
        let total = g92_expected_total_bytes(
            self.d_model,
            self.f_cand,
            self.pol_u_dim,
            self.pol_hidden,
            self.n_pol_experts,
            self.n_sym_experts,
            self.anchor_raw.len(),
        );
        let mut buf = Vec::with_capacity(total);
        for field in [
            G92H_MAGIC,
            self.version,
            self.d_model as u32,
            self.f_cand as u32,
            self.pol_u_dim as u32,
            self.pol_hidden as u32,
            self.n_pol_experts as u32,
            self.n_sym_experts as u32,
        ] {
            buf.extend_from_slice(&field.to_le_bytes());
        }
        push_f32_slice(&mut buf, &self.alpha_pol);
        push_f32_slice(&mut buf, &self.alpha_sym);
        buf.extend_from_slice(&(self.anchor_raw.len() as u32).to_le_bytes());
        buf.extend_from_slice(&self.anchor_raw);
        for ex in &self.pol_experts {
            push_f32_slice(&mut buf, &ex.w1);
            push_f32_slice(&mut buf, &ex.b1);
            push_f32_slice(&mut buf, &ex.ln1_w);
            push_f32_slice(&mut buf, &ex.ln1_b);
            for ro in [&ex.combat, &ex.open] {
                push_f32_slice(&mut buf, &ro.w2);
                push_f32_slice(&mut buf, &ro.b2);
                push_f32_slice(&mut buf, &ro.ln2_w);
                push_f32_slice(&mut buf, &ro.ln2_b);
                push_f32_slice(&mut buf, &ro.w3);
                buf.extend_from_slice(&ro.b3.to_le_bytes());
            }
        }
        for sx in &self.sym_experts {
            push_f32_slice(&mut buf, &sx.w1);
            push_f32_slice(&mut buf, &sx.b1);
            push_f32_slice(&mut buf, &sx.ln1_w);
            push_f32_slice(&mut buf, &sx.ln1_b);
            push_f32_slice(&mut buf, &sx.w2);
            push_f32_slice(&mut buf, &sx.b2);
            push_f32_slice(&mut buf, &sx.ln2_w);
            push_f32_slice(&mut buf, &sx.ln2_b);
            push_f32_slice(&mut buf, &sx.w3);
            push_f32_slice(&mut buf, &sx.b3);
        }
        debug_assert_eq!(buf.len(), total);
        buf
    }

    pub fn policy_alpha(&self, doctrine_id: u8, regime_id: u8) -> f32 {
        let d_idx = (doctrine_id as usize).min(NUM_DOCTRINES - 1);
        let r_idx = (regime_id as usize).min(NUM_REGIMES - 1);
        let e_idx = d_idx * NUM_REGIMES + r_idx;
        self.alpha_pol.get(e_idx).copied().unwrap_or(0.0).clamp(0.0, 1.0)
    }

    pub fn any_sym_alpha_nonzero(&self) -> bool {
        self.alpha_sym.iter().any(|&a| a > 0.0)
    }

    pub fn summary_string(&self) -> String {
        let act_pol = self.alpha_pol.iter().filter(|&&a| a > 0.0).count();
        let act_sym = self.alpha_sym.iter().filter(|&&a| a > 0.0).count();
        format!(
            "loaded G92H v{} d={} fc={} u={} hid={} pol_active={}/{} sym_active={}/{} anchor_dim_in={}",
            self.version,
            self.d_model,
            self.f_cand,
            self.pol_u_dim,
            self.pol_hidden,
            act_pol,
            self.n_pol_experts,
            act_sym,
            self.n_sym_experts,
            self.anchor.dim_in
        )
    }

    /// Evaluate single-active policy expert `e = doctrine_id * 4 + regime_id` blended with embedded `G88H` anchor.
    /// When `alpha_pol[e] == 0.0`, the expert block is skipped entirely and `out_scores` equals `out_g88h_anchor_scores` bit-for-bit!
    ///
    /// Note: `v_pre` and `v_posts` must be post-`tanh` values in `[-1, 1]`, matching `AfterstateHead::score_candidates_set_phase`.
    #[allow(clippy::too_many_arguments)]
    pub fn score_policy_expert(
        &self,
        doctrine_id: u8,
        regime_id: u8,
        g_open: f32,
        h_pre: &[f32],
        h_posts: &[&[f32]],
        tac_pre: &[f32; G92H_TAC_DIM],
        tac_posts: &[[f32; G92H_TAC_DIM]],
        cands: &[f32],
        v_pre: f32,
        v_posts: &[f32],
        auxs: &[f32],
        out_g88h_anchor_scores: &mut [f32],
        out_scores: &mut [f32],
    ) {
        let k = h_posts.len();
        if k == 0 {
            return;
        }
        debug_assert!(out_g88h_anchor_scores.len() >= k);
        debug_assert!(out_scores.len() >= k);

        // 1. Always evaluate embedded G88H anchor first (self-contained fallback & soup base).
        let anc_logits = self.anchor.score_candidates_set_phase(
            h_pre,
            h_posts,
            cands,
            v_pre,
            v_posts,
            auxs,
            g_open,
        );
        for ci in 0..k {
            out_g88h_anchor_scores[ci] = anc_logits[ci];
        }

        let d_idx = (doctrine_id as usize).min(NUM_DOCTRINES - 1);
        let r_idx = (regime_id as usize).min(NUM_REGIMES - 1);
        let e_idx = d_idx * NUM_REGIMES + r_idx;
        let alpha = self.alpha_pol.get(e_idx).copied().unwrap_or(0.0).clamp(0.0, 1.0);
        if alpha == 0.0 {
            out_scores[..k].copy_from_slice(&out_g88h_anchor_scores[..k]);
            return;
        }

        // 2. Single-active policy expert forward pass (exact match with Python `G92PolicyExpert`).
        let ex = &self.pol_experts[e_idx];
        let d = self.d_model;
        let fc = self.f_cand;
        let u_d = self.pol_u_dim;
        let hid = self.pol_hidden;
        let dim_in = self.pol_dim_in;
        let in_fc = cands.len() / k;
        let in_aux = auxs.len() / k;

        let h_p0 = h_posts[0];
        let v_p0 = v_posts[0];
        let mut tac_pre_c = [0.0f32; G92H_TAC_DIM];
        for i in 0..G92H_TAC_DIM {
            tac_pre_c[i] = tac_pre[i].clamp(-3.0, 3.0);
        }

        let mut x = vec![0.0f32; dim_in];
        let mut pre1 = vec![0.0f32; u_d];
        let mut u_all = vec![0.0f32; k * u_d];

        for ci in 0..k {
            let hp = h_posts[ci];
            for i in 0..d {
                let hpi = hp[i];
                x[i] = hpi - h_pre[i];
                x[d + i] = hpi - h_p0[i];
                x[2 * d + i] = hpi;
            }
            let t_off = 3 * d;
            let tp = &tac_posts[ci];
            for i in 0..G92H_TAC_DIM {
                let tv = tp[i].clamp(-3.0, 3.0);
                x[t_off + i] = tv;
                x[t_off + G92H_TAC_DIM + i] = tv - tac_pre_c[i];
            }
            let c_off = t_off + 2 * G92H_TAC_DIM;
            for i in 0..fc {
                let cv = if i < in_fc {
                    cands[ci * in_fc + i].clamp(-3.0, 3.0)
                } else {
                    0.0
                };
                let c0v = if i < in_fc {
                    cands[i].clamp(-3.0, 3.0)
                } else {
                    0.0
                };
                x[c_off + i] = cv;
                x[c_off + fc + i] = cv - c0v;
            }
            let s_off = c_off + 2 * fc;
            let vp = v_posts[ci];
            x[s_off] = v_pre;
            x[s_off + 1] = vp;
            x[s_off + 2] = vp - v_p0;
            for a in 0..G92H_AUX_DIM {
                let av = if a < in_aux { auxs[ci * in_aux + a] } else { 0.0 };
                let a0 = if a < in_aux { auxs[a] } else { 0.0 };
                x[s_off + 3 + a] = av;
                x[s_off + 3 + G92H_AUX_DIM + a] = av - a0;
            }
            x[s_off + 3 + 2 * G92H_AUX_DIM] = if ci == 0 { 1.0 } else { 0.0 };

            for r in 0..u_d {
                let row = &ex.w1[r * dim_in..(r + 1) * dim_in];
                pre1[r] = ex.b1[r] + dot_f32(row, &x);
            }
            layernorm_gelu_inplace(
                &pre1,
                &ex.ln1_w,
                &ex.ln1_b,
                &mut u_all[ci * u_d..(ci + 1) * u_d],
            );
        }

        // Cross-candidate DeepSets pool: mean & max across 0..K
        let mut u_mean = vec![0.0f32; u_d];
        let mut u_max = vec![f32::NEG_INFINITY; u_d];
        let inv_k = 1.0f32 / (k as f32);
        for ci in 0..k {
            let u_sl = &u_all[ci * u_d..(ci + 1) * u_d];
            for r in 0..u_d {
                let uv = u_sl[r];
                u_mean[r] += uv * inv_k;
                if uv > u_max[r] {
                    u_max[r] = uv;
                }
            }
        }

        let z_dim = 3 * u_d;
        let mut z_vec = vec![0.0f32; z_dim];
        let mut pre2 = vec![0.0f32; hid];
        let mut act2 = vec![0.0f32; hid];
        let go = g_open.clamp(0.0, 1.0);
        let one_m_go = 1.0 - go;
        let one_m_alpha = 1.0 - alpha;

        for ci in 0..k {
            let u_sl = &u_all[ci * u_d..(ci + 1) * u_d];
            for r in 0..u_d {
                let uv = u_sl[r];
                z_vec[r] = uv;
                z_vec[u_d + r] = uv - u_mean[r];
                z_vec[2 * u_d + r] = uv - u_max[r];
            }
            let s_combat = G92PolicyExpert::eval_readout(&ex.combat, &z_vec, hid, &mut pre2, &mut act2);
            let s_open = G92PolicyExpert::eval_readout(&ex.open, &z_vec, hid, &mut pre2, &mut act2);
            let s_exp = one_m_go * s_combat + go * s_open;
            out_scores[ci] = one_m_alpha * out_g88h_anchor_scores[ci] + alpha * s_exp;
        }
    }

    /// Evaluate raw symmetric value residual expert `s`: returns `[dv_logit, w_logit, d_logit, l_logit]`.
    pub fn eval_sym_val_residual(
        &self,
        sym_id: u8,
        h_board: &[f32],
        tac_24: &[f32; G92H_TAC_DIM],
        glob: &[f32; F_GLOBAL],
    ) -> [f32; G92H_SYM_OUT] {
        let s_idx = (sym_id as usize).min(NUM_SYM_EXPERTS - 1);
        let sx = &self.sym_experts[s_idx];
        let d = self.d_model;
        let sym_in = self.sym_dim_in;
        let g_clean = clean_glob_16(glob);

        let mut x = vec![0.0f32; sym_in];
        x[..d].copy_from_slice(&h_board[..d]);
        for i in 0..G92H_TAC_DIM {
            x[d + i] = tac_24[i].clamp(-3.0, 3.0);
        }
        x[d + G92H_TAC_DIM..d + G92H_TAC_DIM + F_GLOBAL].copy_from_slice(&g_clean);

        let mut pre1 = [0.0f32; G92H_SYM_H1];
        let mut h1 = [0.0f32; G92H_SYM_H1];
        for r in 0..G92H_SYM_H1 {
            let row = &sx.w1[r * sym_in..(r + 1) * sym_in];
            pre1[r] = sx.b1[r] + dot_f32(row, &x);
        }
        layernorm_gelu_inplace(&pre1, &sx.ln1_w, &sx.ln1_b, &mut h1);

        let mut pre2 = [0.0f32; G92H_SYM_H2];
        let mut h2 = [0.0f32; G92H_SYM_H2];
        for r in 0..G92H_SYM_H2 {
            let row = &sx.w2[r * G92H_SYM_H1..(r + 1) * G92H_SYM_H1];
            pre2[r] = sx.b2[r] + dot_f32(row, &h1);
        }
        layernorm_gelu_inplace(&pre2, &sx.ln2_w, &sx.ln2_b, &mut h2);

        let mut out = sx.b3;
        for r in 0..G92H_SYM_OUT {
            let row = &sx.w3[r * G92H_SYM_H2..(r + 1) * G92H_SYM_H2];
            out[r] += dot_f32(row, &h2);
        }
        out
    }

    /// Exact perspective-antisymmetric board value:
    /// `V(s) = tanh(0.5 * ((v_raw_pos + a * dv_pos) - (v_raw_neg + a * dv_neg)))`.
    /// When `alpha_sym[sym_id] == 0.0`, skips expert evaluation completely and returns pure backbone `2B` value.
    /// Guarantees IEEE-754 `V(s) + V(swap(s)) == 0.0f32` (`0.00e+00`)!
    #[allow(clippy::too_many_arguments)]
    pub fn eval_antisym_value(
        &self,
        sym_id: u8,
        v_raw_pos: f32,
        h_pos: &[f32],
        tac_pos: &[f32; G92H_TAC_DIM],
        glob_pos: &[f32; F_GLOBAL],
        v_raw_neg: f32,
        h_neg: &[f32],
        tac_neg: &[f32; G92H_TAC_DIM],
        glob_neg: &[f32; F_GLOBAL],
    ) -> f32 {
        let s_idx = (sym_id as usize).min(NUM_SYM_EXPERTS - 1);
        let alpha = self.alpha_sym.get(s_idx).copied().unwrap_or(0.0).clamp(0.0, 1.0);
        if alpha == 0.0 {
            return (0.5f32 * (v_raw_pos - v_raw_neg)).tanh();
        }
        let dv_pos = self.eval_sym_val_residual(sym_id, h_pos, tac_pos, glob_pos)[0];
        let dv_neg = self.eval_sym_val_residual(sym_id, h_neg, tac_neg, glob_neg)[0];
        (0.5f32 * ((v_raw_pos + alpha * dv_pos) - (v_raw_neg + alpha * dv_neg))).tanh()
    }
}

/// Optional global slot loaders matching `afterstate.rs` dual-slot Fair Mirror pattern.
pub fn load_g92_head_from_bytes(bytes: &[u8], alt_slot: bool) -> Result<String, String> {
    let head = G92Head::load_from_bytes(bytes)?;
    let msg = head.summary_string();
    let cell = if alt_slot {
        G92_HEAD_ALT.get_or_init(|| Mutex::new(None))
    } else {
        G92_HEAD.get_or_init(|| Mutex::new(None))
    };
    *cell.lock().map_err(|_| "G92H head lock poisoned")? = Some(head);
    Ok(if alt_slot { format!("alt: {msg}") } else { msg })
}

pub fn active_g92_head_has_value() -> bool {
    let cell = if crate::ort_eval::active_afterstate_slot() == 1 {
        &G92_HEAD_ALT
    } else {
        &G92_HEAD
    };
    cell.get()
        .and_then(|m| m.lock().ok().map(|g| g.is_some()))
        .unwrap_or(false)
}

pub fn with_active_g92_head<R>(f: impl FnOnce(&G92Head) -> R) -> Option<R> {
    let cell = if crate::ort_eval::active_afterstate_slot() == 1 {
        &G92_HEAD_ALT
    } else {
        &G92_HEAD
    };
    let m = cell.get()?;
    let g = m.lock().ok()?;
    g.as_ref().map(f)
}

pub fn clear_g92_head(alt_slot: bool) {
    let cell = if alt_slot { &G92_HEAD_ALT } else { &G92_HEAD };
    if let Some(m) = cell.get() {
        if let Ok(mut g) = m.lock() {
            *g = None;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::state::FastRng;

    fn push_rand_f32(buf: &mut Vec<u8>, rng: &mut FastRng, n: usize, scale: f32) {
        for _ in 0..n {
            let v = (rng.next_f32() * 2.0 - 1.0) * scale;
            buf.extend_from_slice(&v.to_le_bytes());
        }
    }

    fn push_ones_f32(buf: &mut Vec<u8>, n: usize) {
        for _ in 0..n {
            buf.extend_from_slice(&1.0f32.to_le_bytes());
        }
    }

    fn build_dummy_g88h_bytes(d_model: usize, f_cand: usize, u_dim: usize, hidden: usize, rng: &mut FastRng) -> Vec<u8> {
        let dim_in = 3 * d_model + 2 * f_cand + 4 + 2 * G92H_AUX_DIM;
        let readout_f32 = hidden * (u_dim * 3) + hidden * 4 + 1;
        let total_f32 = u_dim * dim_in + u_dim * 3 + 2 * readout_f32;
        let mut buf = Vec::with_capacity(20 + total_f32 * 4);
        for field in [0x4738_3848u32, d_model as u32, dim_in as u32, u_dim as u32, hidden as u32] {
            buf.extend_from_slice(&field.to_le_bytes());
        }
        push_rand_f32(&mut buf, rng, u_dim * dim_in, 0.05);
        push_rand_f32(&mut buf, rng, u_dim, 0.02);
        push_ones_f32(&mut buf, u_dim);
        push_rand_f32(&mut buf, rng, u_dim, 0.01);
        for _ in 0..2 {
            push_rand_f32(&mut buf, rng, hidden * u_dim * 3, 0.05);
            push_rand_f32(&mut buf, rng, hidden, 0.02);
            push_ones_f32(&mut buf, hidden);
            push_rand_f32(&mut buf, rng, hidden, 0.01);
            push_rand_f32(&mut buf, rng, hidden, 0.05);
            push_rand_f32(&mut buf, rng, 1, 0.02);
        }
        buf
    }

    fn build_dummy_g92h_bytes(
        d_model: usize,
        f_cand: usize,
        pol_u_dim: usize,
        pol_hidden: usize,
        alpha_pol: [f32; NUM_DOCTRINES * NUM_REGIMES],
        alpha_sym: [f32; NUM_SYM_EXPERTS],
        seed: u64,
    ) -> Vec<u8> {
        let mut rng = FastRng::new(seed);
        let anchor_raw = build_dummy_g88h_bytes(d_model, f_cand, 16, 16, &mut rng);
        let n_pol = NUM_DOCTRINES * NUM_REGIMES;
        let n_sym = NUM_SYM_EXPERTS;
        let expected = g92_expected_total_bytes(d_model, f_cand, pol_u_dim, pol_hidden, n_pol, n_sym, anchor_raw.len());
        let mut buf = Vec::with_capacity(expected);
        for field in [
            G92H_MAGIC,
            G92H_VERSION,
            d_model as u32,
            f_cand as u32,
            pol_u_dim as u32,
            pol_hidden as u32,
            n_pol as u32,
            n_sym as u32,
        ] {
            buf.extend_from_slice(&field.to_le_bytes());
        }
        push_f32_slice(&mut buf, &alpha_pol);
        push_f32_slice(&mut buf, &alpha_sym);
        buf.extend_from_slice(&(anchor_raw.len() as u32).to_le_bytes());
        buf.extend_from_slice(&anchor_raw);

        let pol_in = g92_pol_dim_in(d_model, f_cand);
        let z_dim = 3 * pol_u_dim;
        let sym_in = g92_sym_dim_in(d_model);
        for _ in 0..n_pol {
            push_rand_f32(&mut buf, &mut rng, pol_u_dim * pol_in, 0.04);
            push_rand_f32(&mut buf, &mut rng, pol_u_dim, 0.02);
            push_ones_f32(&mut buf, pol_u_dim);
            push_rand_f32(&mut buf, &mut rng, pol_u_dim, 0.01);
            for _ in 0..2 {
                push_rand_f32(&mut buf, &mut rng, pol_hidden * z_dim, 0.04);
                push_rand_f32(&mut buf, &mut rng, pol_hidden, 0.02);
                push_ones_f32(&mut buf, pol_hidden);
                push_rand_f32(&mut buf, &mut rng, pol_hidden, 0.01);
                push_rand_f32(&mut buf, &mut rng, pol_hidden, 0.04);
                push_rand_f32(&mut buf, &mut rng, 1, 0.02);
            }
        }
        for _ in 0..n_sym {
            push_rand_f32(&mut buf, &mut rng, G92H_SYM_H1 * sym_in, 0.04);
            push_rand_f32(&mut buf, &mut rng, G92H_SYM_H1, 0.02);
            push_ones_f32(&mut buf, G92H_SYM_H1);
            push_rand_f32(&mut buf, &mut rng, G92H_SYM_H1, 0.01);
            push_rand_f32(&mut buf, &mut rng, G92H_SYM_H2 * G92H_SYM_H1, 0.04);
            push_rand_f32(&mut buf, &mut rng, G92H_SYM_H2, 0.02);
            push_ones_f32(&mut buf, G92H_SYM_H2);
            push_rand_f32(&mut buf, &mut rng, G92H_SYM_H2, 0.01);
            push_rand_f32(&mut buf, &mut rng, G92H_SYM_OUT * G92H_SYM_H2, 0.04);
            push_rand_f32(&mut buf, &mut rng, G92H_SYM_OUT, 0.02);
        }
        assert_eq!(buf.len(), expected);
        buf
    }

    #[test]
    fn test_g92h_default_byte_size_formula() {
        assert_eq!(g92_pol_dim_in(320, 36), 1096);
        assert_eq!(g92_sym_dim_in(320), 360);
        assert_eq!(g92_pol_expert_f32(320, 36, 192, 160), 396_610);
        assert_eq!(g92_sym_expert_f32(320), 61_940);
        let total = g92_expected_total_bytes(320, 36, 192, 160, 28, 6, 3_309_340);
        assert_eq!(total, 49_216_392);
    }

    #[test]
    fn test_g92h_roundtrip_serialize_load() {
        let mut ap = [0.0f32; 28];
        ap[0] = 0.65;
        ap[27] = 1.0;
        let mut asym = [0.0f32; 6];
        asym[0] = 0.45;
        asym[5] = 0.85;
        let raw = build_dummy_g92h_bytes(32, 36, 16, 16, ap, asym, 920301);
        assert!(G92Head::is_g92h_bytes(&raw));
        let head = G92Head::load_from_bytes(&raw).expect("load dummy G92H");
        assert_eq!(head.alpha_pol[0], 0.65);
        assert_eq!(head.alpha_sym[5], 0.85);
        let re = head.to_bytes();
        assert_eq!(re, raw, "round-trip serialize/load must be byte-exact");
    }

    #[test]
    fn test_g92h_alpha_zero_skip_exact() {
        let mut ap = [0.0f32; 28];
        ap[5] = 0.0; // explicitly zero
        ap[6] = 1.0;
        let asym = [0.0f32; 6];
        let raw = build_dummy_g92h_bytes(32, 36, 16, 16, ap, asym, 920302);
        let mut head = G92Head::load_from_bytes(&raw).expect("load");
        // Poison expert 5 weights with NaN to prove alpha == 0.0 skips execution entirely!
        head.pol_experts[5].w1.fill(f32::NAN);
        head.sym_experts[0].w1.fill(f32::NAN);

        let k = 4usize;
        let h_pre = vec![0.1f32; 32];
        let hp_buf: Vec<Vec<f32>> = (0..k).map(|i| vec![0.1 * (i as f32 + 1.0); 32]).collect();
        let h_posts: Vec<&[f32]> = hp_buf.iter().map(|v| v.as_slice()).collect();
        let tac_pre = [0.2f32; 24];
        let tac_posts = [[0.3f32; 24]; 4];
        let cands = vec![0.15f32; k * 36];
        let v_posts = [0.05f32, -0.1f32, 0.2f32, 0.0f32];
        let auxs = vec![0.25f32; k * 6];
        let mut anc = vec![0.0f32; k];
        let mut out = vec![0.0f32; k];

        // doctrine=1, regime=1 -> expert 5
        head.score_policy_expert(
            1, 1, 0.4, &h_pre, &h_posts, &tac_pre, &tac_posts, &cands, 0.0, &v_posts, &auxs, &mut anc, &mut out,
        );
        for i in 0..k {
            assert!(out[i].is_finite());
            assert_eq!(out[i].to_bits(), anc[i].to_bits());
        }

        let g_pos = [0.1f32; F_GLOBAL];
        let g_neg = swap_glob_16(&g_pos);
        let t_neg = swap_tac24(&tac_pre);
        let v = head.eval_antisym_value(0, 0.42, &h_pre, &tac_pre, &g_pos, -0.18, &h_pre, &t_neg, &g_neg);
        assert!(v.is_finite());
        assert_eq!(v.to_bits(), (0.5f32 * (0.42 - (-0.18))).tanh().to_bits());
    }

    #[test]
    fn test_g92h_antisym_value_zero_drift() {
        let ap = [0.0f32; 28];
        let asym = [1.0f32; 6];
        let raw = build_dummy_g92h_bytes(32, 36, 16, 16, ap, asym, 920303);
        let head = G92Head::load_from_bytes(&raw).expect("load");
        let mut rng = FastRng::new(920304);
        let mut max_err = 0.0f32;
        for sym_id in 0..6u8 {
            for _ in 0..20 {
                let h_pos: Vec<f32> = (0..32).map(|_| rng.next_f32() * 2.0 - 1.0).collect();
                let h_neg: Vec<f32> = (0..32).map(|_| rng.next_f32() * 2.0 - 1.0).collect();
                let mut t_pos = [0.0f32; 24];
                for v in &mut t_pos {
                    *v = rng.next_f32() * 1.5;
                }
                let t_neg = swap_tac24(&t_pos);
                let mut g_pos = [0.0f32; F_GLOBAL];
                for v in &mut g_pos {
                    *v = rng.next_f32() * 2.0 - 1.0;
                }
                // Intentionally set oath (col 13) differently to prove clean_glob_16 ignores it!
                let mut g_pos_oath = g_pos;
                g_pos_oath[13] = 2.5;
                let g_neg = swap_glob_16(&g_pos);
                let v_raw_p = rng.next_f32() * 4.0 - 2.0;
                let v_raw_n = rng.next_f32() * 4.0 - 2.0;
                let v_s = head.eval_antisym_value(sym_id, v_raw_p, &h_pos, &t_pos, &g_pos_oath, v_raw_n, &h_neg, &t_neg, &g_neg);
                let v_sw = head.eval_antisym_value(sym_id, v_raw_n, &h_neg, &t_neg, &g_neg, v_raw_p, &h_pos, &t_pos, &g_pos);
                max_err = max_err.max((v_s + v_sw).abs());
            }
        }
        assert_eq!(max_err, 0.0f32, "expected exact 0.00e+00 antisymmetry, got {max_err:e}");
    }

    #[test]
    fn test_g92h_latency_microbench_smoke() {
        // Production dimensions (d=320, fc=36, u=192, h=160); measures single-active policy expert latency.
        let mut ap = [0.0f32; 28];
        ap[0] = 1.0;
        let asym = [1.0f32; 6];
        let raw = build_dummy_g92h_bytes(320, 36, 192, 160, ap, asym, 920305);
        let head = G92Head::load_from_bytes(&raw).expect("load full G92H");
        let k = 8usize;
        let h_pre = vec![0.1f32; 320];
        let hp_buf: Vec<Vec<f32>> = (0..k).map(|i| vec![0.05 * (i as f32); 320]).collect();
        let h_posts: Vec<&[f32]> = hp_buf.iter().map(|v| v.as_slice()).collect();
        let tac_pre = [0.1f32; 24];
        let tac_posts = [[0.2f32; 24]; 8];
        let cands = vec![0.1f32; k * 36];
        let v_posts = vec![0.0f32; k];
        let auxs = vec![0.2f32; k * 6];
        let mut anc = vec![0.0f32; k];
        let mut out = vec![0.0f32; k];
        let iters = 20usize;
        let t0 = std::time::Instant::now();
        for _ in 0..iters {
            head.score_policy_expert(0, 0, 0.25, &h_pre, &h_posts, &tac_pre, &tac_posts, &cands, 0.0, &v_posts, &auxs, &mut anc, &mut out);
        }
        let ms_per_node = t0.elapsed().as_secs_f64() * 1000.0 / (iters as f64);
        assert!(out[0].is_finite());
        // Debug builds are unoptimized; log latency cleanly and enforce generous debug bound while documenting <0.18 ms release target.
        eprintln!("[G92H microbench K={k}] {ms_per_node:.3} ms/node (release target < 0.18 ms/node)");
        assert!(ms_per_node < 250.0, "unexpectedly slow G92H microbench: {ms_per_node:.3} ms/node");
    }
}
