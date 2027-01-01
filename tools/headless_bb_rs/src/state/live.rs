//! Reconstruct the search position from the compact public client payload.

use super::lance::{LanceRules, LANCE_POKE_SID, LANCE_THRUST_SID};
use super::flags::*;
use super::skills::*;
use super::map::{FastRng, FlatMap};
use super::actor::{AllyRole, FlatActor, PetSpawnProfile, PetTemplateKind};
use super::battle::{CavalryRound, FlatBattleState};
use super::loadout::LiveActorSkillMap;
use super::flight::{
    FlightState, FL_FLIGHT_BONE_DRAGON_BREATH, FL_FLIGHT_CAN_FLY, FL_FLIGHT_CAN_WING_BUFFET,
    FL_FLIGHT_GIANT_NET_IMM, FL_FLIGHT_SOLO, FL_FLIGHT_WING_INJ,
};
use super::hide::Hide;
use super::mount::{mount_floor, MountState, RiderKind};
use super::names::{perk2_str_to_bit, perk_str_to_bit};
use super::snapshot::parse_snapshot_json;
use super::{LIVE_TQ_FALLBACK_COUNT, MAX_ACTORS, MAX_TILES, MAX_TQ};
use serde_json::Value;
use std::sync::Arc;
use std::sync::atomic::Ordering;

/// Parse a compact live public-state JSON (3-8 KB from Squirrel Plan B client!) into `FlatBattleState`.
/// Unlike full snapshots, live JSON omits empty flat tiles and only passes `width`, `height`, `round`,
/// `isNight`, `tiles_sparse` (`[x,y,lvl,bad,blk,blos,hide]`), and visible `actors` (zero hidden FoW data!).
pub fn parse_live_public_json(json_str: &str, rng_seed: u64) -> Result<(FlatBattleState, usize), String> {
    let (state, root_uid, _) = parse_live_public_json_with_skill_maps(json_str, rng_seed)?;
    Ok((state, root_uid))
}

/// Same as `parse_live_public_json`, additionally returning each actor's parser-preserved
/// `LiveActorSkillMap` (`slot_idx -> original "actives.*" skill ID` + col-6 raw flags).
pub fn parse_live_public_json_with_skill_maps(
    json_str: &str,
    rng_seed: u64,
) -> Result<(FlatBattleState, usize, Vec<LiveActorSkillMap>), String> {
    let v: Value = serde_json::from_str(json_str).map_err(|e| format!("live JSON error: {e}"))?;
    parse_live_public_value_inner(&v, Some(json_str), rng_seed)
}

/// Zero-re-serialization entry point for callers that already hold a parsed `serde_json::Value`.
pub fn parse_live_public_value_with_skill_maps(
    v: &Value,
    rng_seed: u64,
) -> Result<(FlatBattleState, usize, Vec<LiveActorSkillMap>), String> {
    parse_live_public_value_inner(v, None, rng_seed)
}

/// The message carries live damage multipliers, not just raw weapon rolls.
/// Whom a man catcher holds, which the client does not say: his fork's other skill is there for nobody else.
fn restore_grips(b: &mut FlatBattleState) {
    for uid in 0..b.n_actors {
        let a = &b.actors[uid];
        if !a.has_skill_slot(SSID_RATTLE) || a.beast.holds >= 0 {
            continue;
        }
        let held = |o: &FlatActor| o.side != a.side && o.effects & EFF_ROOTED != 0 && b.map.tile_dist(a.tile, o.tile) == 2;
        if let Some(man) = (0..b.n_actors).find(|&i| held(&b.actors[i])) {
            b.actors[uid].beast.holds = man as i8;
        }
    }
}

fn has_damage_properties(v: &Value) -> bool {
    v["actors"][0]["dmgM"].is_array()
}

fn parse_live_public_value_inner(
    v: &Value,
    raw_str_opt: Option<&str>,
    rng_seed: u64,
) -> Result<(FlatBattleState, usize, Vec<LiveActorSkillMap>), String> {
    // If full snapshot `map.tiles` exists, delegate directly!
    if v.get("map").and_then(|m| m.get("tiles")).is_some() {
        let owned;
        let json_str = match raw_str_opt {
            Some(s) => s,
            None => {
                owned = v.to_string();
                &owned
            }
        };
        let st = parse_snapshot_json(json_str, rng_seed)?;
        let ruid = v.get("rootUid").and_then(|x| x.as_u64()).unwrap_or(0) as usize;
        let maps = vec![LiveActorSkillMap::default(); st.n_actors];
        return Ok((st, ruid, maps));
    }
    let width = v.get("w").or_else(|| v.get("width")).and_then(|x| x.as_u64()).unwrap_or(28).clamp(8, 32) as usize;
    let height = v.get("h").or_else(|| v.get("height")).and_then(|x| x.as_u64()).unwrap_or(24).clamp(8, 32) as usize;
    let n_tiles = (width * height).min(MAX_TILES);
    let is_night = v.get("night").or_else(|| v.get("isNight")).and_then(|x| x.as_bool()).unwrap_or(false);
    let def_bad = v.get("defBad").and_then(|x| x.as_u64()).unwrap_or(0).min(2) as u8;

    let mut fmap = FlatMap {
        width,
        height,
        n_tiles,
        is_night,
        pos_x: [0; MAX_TILES],
        pos_y: [0; MAX_TILES],
        levels: [0; MAX_TILES],
        tile_types: [0; MAX_TILES],
        bad_terrain: [def_bad; MAX_TILES],
        static_blocked: [0; MAX_TILES],
        blocks_los: [0; MAX_TILES],
        hides_entity: [0; MAX_TILES],
        neighbors: [[-1; 6]; MAX_TILES],
        regular_hex_grid: true,
        dist_mat: Vec::new(),
        fort_choke_cover: [0.0; MAX_TILES],
    };
    // Exact Battle Brothers even-q hex neighbor topology (verified bit-exact against snapshots_multi_v3.json!)
    let even_dirs: [(i32, i32); 6] = [(0, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0)];
    let odd_dirs: [(i32, i32); 6] = [(0, 1), (1, 1), (1, 0), (0, -1), (-1, 0), (-1, 1)];
    for x in 0..width {
        let dirs = if x % 2 == 0 { &even_dirs } else { &odd_dirs };
        for y in 0..height {
            let idx = x * height + y;
            if idx >= n_tiles { continue; }
            fmap.pos_x[idx] = x as i16;
            fmap.pos_y[idx] = y as i16;
            for d in 0..6 {
                let nx = x as i32 + dirs[d].0;
                let ny = y as i32 + dirs[d].1;
                if nx >= 0 && ny >= 0 && (nx as usize) < width && (ny as usize) < height {
                    fmap.neighbors[idx][d] = ((nx as usize) * height + (ny as usize)) as i16;
                }
            }
        }
    }
    if let Some([x0, y0, stride, cells]) = v.get("mvTypes").and_then(|v| v.as_array()).map(Vec::as_slice) {
        if let (Some(x), Some(y), Some(h), Some(data)) = (x0.as_u64(), y0.as_u64(), stride.as_u64(), cells.as_str()) {
            if x < width as u64 && y < height as u64 && h > 0 && h <= height as u64 - y {
                for (i, ch) in data.bytes().take(n_tiles).enumerate() {
                    let (px, py) = (x as usize + i / h as usize, y as usize + i % h as usize);
                    let t = match ch { b'A'..=b'Z' => ch-b'A'+1, b'a'..=b'f' => ch-b'a'+27, _ => continue };
                    let idx = px * height + py;
                    if idx < n_tiles { fmap.tile_types[idx] = t; }
                }
            }
        }
    }
    if let Some(stiles) = v.get("tiles").and_then(|x| x.as_array()) {
        for row in stiles {
            if let Some(arr) = row.as_array() {
                if arr.len() >= 3 {
                    let x = arr[0].as_i64().unwrap_or(-1);
                    let y = arr[1].as_i64().unwrap_or(-1);
                    if x >= 0 && y >= 0 && (x as usize) < width && (y as usize) < height {
                        let idx = (x as usize) * height + (y as usize);
                        if idx < n_tiles {
                            fmap.levels[idx] = arr[2].as_i64().unwrap_or(0) as i8;
                            if arr.len() >= 4 { fmap.bad_terrain[idx] = arr[3].as_i64().unwrap_or(0) as u8; }
                            if arr.len() >= 5 { fmap.static_blocked[idx] = arr[4].as_i64().unwrap_or(0) as u8; }
                            if arr.len() >= 6 { fmap.blocks_los[idx] = arr[5].as_i64().unwrap_or(0) as u8; }
                            if arr.len() >= 7 { fmap.hides_entity[idx] = arr[6].as_i64().unwrap_or(0) as u8; }
                        }
                    }
                }
            }
        }
    }
    fmap.precompute_dist_mat();

    let mut state = FlatBattleState {
        map: Arc::new(fmap),
        actors: Default::default(),
        n_actors: 0,
        init_actor_count: 0,
        occ_actor: [-1; MAX_TILES],
        corpse_tile: [0; MAX_TILES],
        corpse_max_hp: [0; MAX_TILES],
        corpse_armor: [0; MAX_TILES],
        corpse_raise_meta: Vec::new(),
        has_uc_dread: false,
        uc_infections: Vec::new(),
        miasma: Vec::new(),
        field: Default::default(),
        corpse_gear_meta: Vec::new(),
        queued_shots: Vec::new(),
        corpse_armor_parts: [[-1; 4]; MAX_TILES],
        turn_queue: [0; MAX_TQ],
        tq_head: 0,
        tq_tail: 0,
        round: v.get("round").and_then(|x| x.as_u64()).unwrap_or(1) as u16,
        oath: v.get("oath").and_then(|x| x.as_u64()).unwrap_or(0) as u8,
        gen82_living_tactics: v["g82Living"].as_bool().unwrap_or(false),
        g83_tac_mask: v.get("g83Tac").and_then(|x| x.as_u64()).unwrap_or(0) as u8,
        skel_free: v.get("freeSkel").and_then(|x| x.as_u64()).unwrap_or(0) as u8,
        zombie_free: v.get("freeZomb").and_then(|x| x.as_u64()).unwrap_or(0) as u8,
        corpse_pool: v.get("cPool").and_then(|x| x.as_u64()).unwrap_or(3) as u8,
        extra_summons: v.get("extraSummons").and_then(Value::as_u64).unwrap_or(0).min(2) as u8,
        smart_mentor: v.get("smartMentor").and_then(Value::as_bool),
        auto_equipped_net: v.get("autoEquippedNet").and_then(Value::as_bool),
        cshot_rem: v.get("csRem").and_then(|x| x.as_u64()).unwrap_or(3) as u8,
        cshot_free: v.get("csFree").and_then(|x| x.as_bool()).unwrap_or(false),
        lich_deployed: if v.get("lichDep").and_then(|x| x.as_bool()).unwrap_or(false) { 1 } else { 0 },
        rng: FastRng::new(rng_seed),
        p_dmg: 0,
        e_dmg: 0,
        p_kills: 0,
        e_kills: 0,
        soul_chain_marked_uid: -1,
        soul_bind_used: if v.get("sbUsed").and_then(|x| x.as_bool()).unwrap_or(false) { 1 } else { 0 },
        hold_steady_used: [0, 0],
        self_res: [(0, -1, -1, 0); 16],
        n_self_res: 0,
        focus_targets: [[-1, -1], [-1, -1]],
        active_uid: -1,
        tq_partial: v.get("tqPart").and_then(|x| x.as_bool()).unwrap_or(false),
        is_mirror: v.get("is_mirror").and_then(|x| x.as_bool()).unwrap_or(false)
            || v.get("kind").and_then(|x| x.as_str()) == Some("mirror"),
        legacy_g82: v.get("legacyG82").and_then(|x| x.as_bool()).unwrap_or(false),
        use_u_pve: {
            let ism = v.get("is_mirror").and_then(|x| x.as_bool()).unwrap_or(false)
                || v.get("kind").and_then(|x| x.as_str()) == Some("mirror");
            let lg = v.get("legacyG82").and_then(|x| x.as_bool()).unwrap_or(false);
            v.get("useUPve").and_then(|x| x.as_bool()).unwrap_or(!ism && !lg)
        },
        max_cands_override: {
            let lg = v.get("legacyG82").and_then(|x| x.as_bool()).unwrap_or(false);
            if lg {
                24
            } else {
                v.get("maxCands").and_then(|x| x.as_u64()).unwrap_or(0).min(64) as u8
            }
        },
        squad_focus_uid: -1,
        company_contact: v.get("coCt").and_then(|x| x.as_bool()).unwrap_or(false),
        enemies_at_start: v["eMax"].as_u64().unwrap_or(0).min(999) as u16,
        squad_line_anchor: v.get("squadLine").and_then(|x| x.as_i64()).unwrap_or(0).clamp(-3, 3) as i8,
        critical_budget_ms: v.get("criticalBudgetMs").and_then(|x| x.as_u64()).unwrap_or(0).min(4000) as u16,
        recent_kill_tile: -1,
        cavalry_round: CavalryRound::default(),
        lance_rules: LanceRules::from_json(&v["lncR"]),
        fire_tile_turns: [0; MAX_TILES],
        blitzkrieg_used: [0, 0],
        onslaught_used: [0, 0],
        soul_chain_avail: u8::from(v.get("canSChain").and_then(Value::as_bool).unwrap_or(true)
            && v.get("autoChain").and_then(Value::as_bool).unwrap_or(true)),
        soul_chain_thr: v.get("sChainThr").and_then(|x| x.as_u64()).unwrap_or(100).min(100) as u8,
        soul_bind_avail: if v.get("canSBind").and_then(|x| x.as_bool()).unwrap_or(true) { 1 } else { 0 },
        skill_exec_seq: 1,
        pending_death_bursts: [(0, -1, 0, 0, 0, 0, 0); 8],
        n_pending_death_bursts: 0,
        death_burst_defer_depth: 0,
        live_has_sk_tgt_ok: false,
        live_root_uid: 0,
        live_root_orig_tile: -1,
        live_bag_disarm: None,
        live_charge_targets: [None; 3],
        live_tame: None,
        live_root_orig_ap: 0,
        live_root_orig_fat: 0,
        live_root_orig_us: 0,
        live_root_slot_tgt_mask: [0; MAX_SKILL_SLOTS],
        live_root_slot_has_mask: 0,
        live_root_ssid_tgt_masks: [(0, 0); 24],
        n_live_root_ssid_tgt_masks: 0,
        live_root_ssid_ambig_mask: 0,
        expected_afterstate_mode: false,
        turn_prev_tiles: [-1; 4],
        n_turn_prev_tiles: 0,
        live_root_tile_ok: None,
        live_root_step_rng_los: None,
        corpse_spawn_kind: [CORPSE_SPAWN_DEFAULT; MAX_TILES],
        is_camp: v.get("isCamp").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false),
        is_ambush: v.get("isAmbush").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false),
        graves: super::Graves::default(),
    };
    if let Some(ft_arr) = v.get("fireTiles").and_then(|x| x.as_array()) {
        for row in ft_arr {
            if let Some(arr) = row.as_array() {
                if arr.len() >= 2 {
                    let fx = arr[0].as_i64().unwrap_or(-1);
                    let fy = arr[1].as_i64().unwrap_or(-1);
                    if fx >= 0 && fy >= 0 && (fx as usize) < width && (fy as usize) < height {
                        let idx = (fx as usize) * height + (fy as usize);
                        if idx < n_tiles {
                            state.fire_tile_turns[idx] = arr.get(2).and_then(|x| x.as_u64()).unwrap_or(2).clamp(1, 10) as u8;
                        }
                    }
                }
            }
        }
    }

    // Parse strictly-public corpses, including optional per-part armor and Gen 84 self-res / 2H-weapon flags.
    if let Some(corpses) = v.get("corpses").and_then(|x| x.as_array()) {
        for row in corpses {
            if let Some(arr) = row.as_array() {
                if arr.len() >= 2 {
                    let cx = arr[0].as_i64().unwrap_or(-1);
                    let cy = arr[1].as_i64().unwrap_or(-1);
                    if cx >= 0 && cy >= 0 && (cx as usize) < width && (cy as usize) < height {
                        let idx = (cx as usize) * height + (cy as usize);
                        if idx < n_tiles {
                            let is_g = if arr.len() >= 5 && arr[4].as_i64().unwrap_or(0) != 0 { CORPSE_GUARD } else { 0u8 };
                            let is_ps = if arr.len() >= 6 && arr[5].as_i64().unwrap_or(0) != 0 { CORPSE_PALE_SHOT } else { 0u8 };
                            let is_sb = if arr.len() >= 7 && arr[6].as_i64().unwrap_or(0) != 0 { CORPSE_SOULBIND } else { 0u8 };
                            let is_sr = if arr.len() >= 12 && arr[11].as_i64().unwrap_or(0) != 0 { CORPSE_SELF_RES } else { 0u8 };
                            let is_2h = if arr.len() >= 13 && arr[12].as_i64().unwrap_or(0) != 0 { CORPSE_HIGH_WEP } else { 0u8 };
                            let opp_used = if arr.len() >= 14 && arr[13].as_i64().unwrap_or(0) != 0 { CORPSE_OPPORTUNIST_USED } else { 0u8 };
                            let is_side1 = if arr.len() >= 15 {
                                if arr[14].as_i64().unwrap_or(1) != 0 { CORPSE_SIDE1 } else { 0u8 }
                            } else {
                                CORPSE_SIDE1
                            };
                            if let Some(count) = arr.get(15).and_then(Value::as_u64).filter(|&n| n > 0) {
                        state.queued_shots.push((idx as i16, count.min(255) as u8));
                    }
                    state.corpse_tile[idx] = CORPSE_PRESENT | is_g | is_ps | is_sb | is_sr | is_2h | opp_used | is_side1;
                            state.corpse_max_hp[idx] = arr.get(2).and_then(|x| x.as_i64()).unwrap_or(95).clamp(1, i16::MAX.into()) as i16;
                            state.corpse_armor[idx] = arr.get(3).and_then(|x| x.as_i64()).unwrap_or(80).clamp(0, 800) as i16;
                            for (part, dst) in state.corpse_armor_parts[idx].iter_mut().enumerate() {
                                *dst = arr.get(7 + part).and_then(Value::as_i64).unwrap_or(-1).clamp(-1, i16::MAX.into()) as i16;
                            }
                            if arr.len() >= 17 {
                                let can_raise = arr[16].as_i64().unwrap_or(1) != 0;
                                let raise_mode = arr.get(17).and_then(|x| x.as_i64()).unwrap_or(1);
                                let mut rf = CORPSE_RFLAG_KNOWN;
                                if !can_raise {
                                    rf |= CORPSE_RFLAG_UNRAISABLE;
                                }
                                if raise_mode == 2 {
                                    rf |= CORPSE_RFLAG_SPAWN;
                                }
                                let rhp_val = arr
                                    .get(18)
                                    .and_then(|x| x.as_i64())
                                    .filter(|&v| v > 0)
                                    .map_or(0i16, |v| v.clamp(1, i16::MAX.into()) as i16);
                                let rap_val = arr
                                    .get(19)
                                    .and_then(|x| x.as_i64())
                                    .filter(|&v| v > 0)
                                    .map_or(0u8, |v| v.clamp(1, 20) as u8);
                                if arr.get(30).and_then(Value::as_i64).unwrap_or(0) != 0 {
                                    rf |= CORPSE_RFLAG_PALE_SOUL;
                                }
                                if let Some(sv) = arr.get(31).and_then(Value::as_i64) {
                                    rf |= CORPSE_RFLAG_SANCT_KNOWN;
                                    if sv != 0 && is_g == 0 && (rf & CORPSE_RFLAG_PALE_SOUL) == 0 {
                                        rf |= CORPSE_RFLAG_SANCTIFIABLE;
                                    }
                                }
                                if let Some(v)=arr.get(32).and_then(Value::as_u64).filter(|&v|v<=1) {
                                    rf |= CORPSE_RFLAG_NATIVE_KNOWN;
                                    if v==1 && is_g==0 {rf |= CORPSE_RFLAG_NATIVE_ALLOWED;}
                                }
                                state.set_corpse_raise_info(idx, rf, rhp_val, rap_val);
                            }
                            if arr.len() >= 29 {
                                let g = |i: usize| arr.get(i).and_then(Value::as_i64).unwrap_or(0);
                                let sh_m = g(20).clamp(0, 60) as i8;
                                let sh_r = g(21).clamp(0, 60) as i8;
                                let sh_c = g(22).clamp(0, 400) as i16;
                                let dmin = g(23).clamp(0, 200) as i16;
                                let dmax = g(24).clamp(0, 300) as i16;
                                let wap = g(25).clamp(0, 9) as i8;
                                let wmr = g(26).clamp(0, 4) as i8;
                                let wfl = (g(27) & 0xFF) as u8;
                                let spen = g(28).clamp(0, 150) as i16;
                                if sh_m > 0 || dmax > 0 || spen > 0 {
                                    state.set_corpse_gear_info(
                                        idx,
                                        super::battle::CorpseGearInfo {
                                            sh_mdef: sh_m,
                                            sh_rdef: sh_r,
                                            sh_cond: sh_c,
                                            dmg_min: dmin,
                                            dmg_max: dmax,
                                            pri_ap: wap,
                                            max_r: wmr,
                                            wep_flags: wfl,
                                            stam_pen: spen,
                                        },
                                    );
                                }
                            }
                            if arr.len() >= 30 {
                                let sk = arr[29].as_u64().unwrap_or(0).min(255) as u8;
                                state.corpse_spawn_kind[idx] = sk;
                            }
                        }
                    }
                }
            }
        }
    }

    let root_id_match = v.get("rootId").and_then(|x| x.as_i64()).unwrap_or(-1);
    let mut root_uid = 0usize;
    let mut root_found = false;
    let mut ext_ids: [i64; MAX_ACTORS] = [-1; MAX_ACTORS];
    let mut explicit_lw: [Option<bool>; MAX_ACTORS] = [None; MAX_ACTORS];
    let mut has_live_reach_arr: [bool; MAX_ACTORS] = [false; MAX_ACTORS];
    let mut skill_maps: Vec<LiveActorSkillMap> = Vec::new();
    if let Some(raw_a) = v.get("actors").and_then(|x| x.as_array()) {
        if raw_a.len() > MAX_ACTORS {
            return Err(format!(
                "actors_overflow: {} > MAX_ACTORS ({})",
                raw_a.len(),
                MAX_ACTORS
            ));
        }
        let mounted_field=raw_a.iter().any(|v|v["mt"]["on"].as_u64()==Some(1) || v["mt"]["on"].as_bool()==Some(true));
        for av in raw_a.iter() {
            let uid = state.n_actors;
            let ext_id = av.get("id").and_then(|x| x.as_i64()).unwrap_or(-2);
            ext_ids[uid] = ext_id;
            if root_id_match >= 0 && ext_id == root_id_match {
                root_uid = uid;
                root_found = true;
            }
            let mut a = FlatActor::default();
            a.uid = uid as u16;
            a.side = if av.get("side").and_then(|x| x.as_i64()).unwrap_or(1) == 0 { 0 } else { 1 };
            a.orig_side = a.side;
            a.faction = av.get("fac").and_then(|x| x.as_u64()).unwrap_or(a.side as u64) as u8;
            a.xp_val = av.get("xp").and_then(|x| x.as_i64()).unwrap_or(200).clamp(1, 3000) as i16;
            let ax = av.get("x").and_then(|x| x.as_i64()).unwrap_or(0).clamp(0, (width - 1) as i64) as usize;
            let ay = av.get("y").and_then(|x| x.as_i64()).unwrap_or(0).clamp(0, (height - 1) as i64) as usize;
            a.tile = (ax * height + ay) as i16;
            a.flags = FL_ALIVE;
            if a.side != 0 {
                a.flags2 |= FL2_PUBLIC_VIS_ROUND;
                a.effects2 |= EFF2_NON_PLAYER_CTRL;
            }
            a.taste = super::Taste::from_json(&av["ai"]);
            a.bombs_up_sleeve = av["bombsUp"].as_u64().unwrap_or(0).min(9) as u8;
            a.struck_at = av["atkd"].as_u64().unwrap_or(0).min(255) as u8;
            if let Some(npc) = av.get("nonPC").and_then(|x| x.as_bool()) {
                if npc {
                    a.effects2 |= EFF2_NON_PLAYER_CTRL;
                } else {
                    a.effects2 &= !EFF2_NON_PLAYER_CTRL;
                }
            }
            a.hp = av.get("hp").and_then(|x| x.as_i64()).unwrap_or(60) as i16;
            a.hp_max = av.get("hpMax").and_then(|x| x.as_i64()).unwrap_or(a.hp as i64).max(1) as i16;
            a.body_arm = av.get("bArm").and_then(|x| x.as_i64()).unwrap_or(0) as i16;
            a.body_arm_max = av.get("bArmMax").and_then(|x| x.as_i64()).unwrap_or(a.body_arm as i64).max(1) as i16;
            a.head_arm = av.get("hArm").and_then(|x| x.as_i64()).unwrap_or(0) as i16;
            a.head_arm_max = av.get("hArmMax").and_then(|x| x.as_i64()).unwrap_or(a.head_arm as i64).max(1) as i16;
            a.fat = av.get("fat").and_then(|x| x.as_i64()).unwrap_or(0) as i16;
            a.fat_max = av.get("fatMax").and_then(|x| x.as_i64()).unwrap_or(100).max(1) as i16;
            a.ap = av.get("ap").and_then(|x| x.as_i64()).unwrap_or(9) as i16;
            a.ap_max = av.get("apMax").and_then(|x| x.as_i64()).unwrap_or(9) as i16;
            a.msk = av.get("msk").and_then(|x| x.as_i64()).unwrap_or(65) as i16;
            a.rsk = av.get("rsk").and_then(|x| x.as_i64()).unwrap_or(45) as i16;
            a.mdef = av.get("mdef").and_then(|x| x.as_i64()).unwrap_or(10) as i16;
            a.rdef = av.get("rdef").and_then(|x| x.as_i64()).unwrap_or(10) as i16;
            a.base_mdef = a.mdef;
            a.base_rdef = a.rdef;
            a.unmoved_by = av["cold"].as_u64().unwrap_or(0) as u8 & 3;
            let part = |key: &str, i: usize| av[key][i].as_f64().map(|x| x as f32);
            a.exact_stats = av["stV"].is_array() && av["stM"].is_array();
            for (i, mult) in a.stat_mult.iter_mut().enumerate() {
                *mult = part("stM", i).unwrap_or(1.0);
            }
            a.r1_msk_unbaked = part("stV", 0).unwrap_or(a.msk.into());
            a.r1_rsk_unbaked = part("stV", 1).unwrap_or(a.rsk.into());
            a.r1_mdef_unbaked = part("stV", 2).unwrap_or(a.mdef.into());
            a.r1_rdef_unbaked = part("stV", 3).unwrap_or(a.rdef.into());
            a.init = av.get("init").and_then(|x| x.as_i64()).unwrap_or(100) as i16;
            a.base_init = a.init;
            a.set_init_base(a.init as f32);
            a.brav = av.get("brav").and_then(|x| x.as_i64()).unwrap_or(55) as i16;
            if av["iniV"].is_array() {
                let v = |i: usize, default: f32| part("iniV", i).unwrap_or(default);
                a.exact_init = true;
                a.set_init_base(v(0, a.init.into()));
                a.init_mult = v(1, 1.0);
                a.init_rate = v(2, 1.0);
                a.init_loss = v(3, 0.0);
                a.init_order = v(4, 0.0);
                a.brav = v(5, a.brav.into()) as i16;
                a.brav_mult = v(6, 1.0);
            }
            a.stam_mult = av["stmM"].as_f64().unwrap_or(1.0) as f32;
            a.morale_effect = av["morE"].as_f64().unwrap_or(1.0) as f32;
            a.morale_reroll = av["morR"].as_u64().unwrap_or(0).min(100) as u8;
            a.ensnared = av["held"].as_i64() == Some(1);
            a.fat_dealt_mult = part("fatH", 0).unwrap_or(1.0);
            a.fat_struck_mult = part("fatH", 1).unwrap_or(1.0);
            a.fat_evade_mult = part("fatH", 2).unwrap_or(1.0);
            a.fat_left_mult = part("fatH", 3).unwrap_or(1.0);
            a.dmg_min = av.get("dMin").and_then(|x| x.as_i64()).unwrap_or(35) as i16;
            a.dmg_max = av.get("dMax").and_then(|x| x.as_i64()).unwrap_or(55) as i16;
            if let Some(sd) = av.get("shDmg").and_then(|x| x.as_i64()) {
                if sd > 0 { a.sh_dmg = sd.clamp(1, 200) as i16; }
            }
            a.arm_mult = av.get("armM").and_then(|x| x.as_f64()).unwrap_or(1.0) as f32;
            a.dir_mult = av.get("dirM").and_then(|x| x.as_f64()).unwrap_or(0.30) as f32;
            a.surr_bonus = av.get("surrB").and_then(|x| x.as_f64()).unwrap_or(5.0) as f32;
            a.surr_def = av.get("surrD").and_then(|x| x.as_f64()).unwrap_or(0.0) as f32;
            a.vision = av.get("vis").and_then(|x| x.as_i64()).unwrap_or(7) as i8;
            a.reach = av.get("reach").and_then(|x| x.as_i64()).unwrap_or(6) as i8;
            a.raw_reach = av["reachW"].as_i64().unwrap_or(-1).clamp(-1, 60) as i8;
            a.base_reach = av.get("bReach").and_then(|x| x.as_i64()).unwrap_or(2) as i8;
            a.fat_rec = av.get("fatRec").and_then(|x| x.as_i64()).unwrap_or(15) as i16;
            a.base_stamina = av.get("baseStam").and_then(|x| x.as_i64()).unwrap_or(a.fat_max as i64).clamp(1, 500) as i16;
            if let Some(os) = av.get("origSide").and_then(|x| x.as_i64()) {
                a.orig_side = if os == 0 { 0 } else { 1 };
            }
            a.morale = av.get("mor").and_then(|x| x.as_i64()).unwrap_or(3) as i8;
            a.pri_ap = av.get("pAp").and_then(|x| x.as_i64()).unwrap_or(4).clamp(2, 9) as i8;
            a.pri_fat = av.get("pFat").and_then(|x| x.as_i64()).unwrap_or(10).clamp(0, 40) as i8;
            a.pri_max_r = av.get("pMaxR").and_then(|x| x.as_i64()).unwrap_or(1).clamp(1, 10) as i8;
            a.pri_hit_b = av.get("pHitB").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            a.pri_dist_pen = av.get("pDistP").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            a.ideal_range = a.pri_max_r.max(1);
            a.tiles_moved = av.get("tm").and_then(Value::as_i64).unwrap_or(0).clamp(0, 127) as i8;
            a.va_tiles = av.get("vaTiles").and_then(Value::as_u64)
                .unwrap_or(a.tiles_moved.max(0) as u64).min(127) as u8;
            a.va_root_tiles = a.va_tiles;
            a.prior_used_skill = av["priorUse"].as_bool().unwrap_or(false);
            a.used_skill = av.get("us").and_then(|x| x.as_u64()).unwrap_or(0) as u8;
            a.wait_spent = u8::from(av["ws"].as_u64() == Some(1) || av["ws"].as_bool() == Some(true));
            // The round boundary consumes this latch after clearing wait_spent.
            a.waited_last_round = a.wait_spent;
            a.is_turn_done = (av["turnDone"].as_i64() == Some(1) || av["turnDone"].as_bool() == Some(true)) as u8;
            a.pri_is_cascade = av["pCascade"].as_bool().unwrap_or(false);
            a.turn_started = u8::from(av["turnStarted"].as_i64() == Some(1) || av["turnStarted"].as_bool() == Some(true));
            a.berserk_spent = av.get("bs").and_then(|x| x.as_u64()).unwrap_or(0) as u8;
            a.quick_hands_spent = av.get("qhs").and_then(|x| x.as_u64()).unwrap_or(0) as u8;
            a.live_qhs_at_root = a.quick_hands_spent;
            a.sim_swapped_in_turn = 0;
            a.spear_mastery_spent = if av.get("spUsed").and_then(|x| x.as_bool()).unwrap_or(false) { 1 } else { 0 };
            if let Some(pp) = av.get("pPierce").and_then(|x| x.as_u64()) {
                a.pri_is_pierce = if pp != 0 { 1 } else { 0 };
            }
            if let Some(wm) = av.get("wepM").and_then(|x| x.as_u64()) {
                if (wm & (1 << 0)) != 0 { a.flags |= FL_HAS_POLEARM_WEP; }
                if (wm & (1 << 1)) != 0 { a.flags |= FL_HAS_CLEAVER_WEP; }
                if (wm & (1 << 2)) != 0 { a.flags2 |= FL2_HAS_MACE_WEP; }
                if (wm & (1 << 3)) != 0 { a.flags2 |= FL2_HAS_HAMMER_WEP; }
                if (wm & (1 << 4)) != 0 { a.flags2 |= FL2_HAS_SWORD_WEP; }
                if (wm & (1 << 5)) != 0 { a.flags2 |= FL2_HAS_SPEAR_WEP; a.pri_is_pierce = 1; }
                if (wm & (1 << 6)) != 0 { a.flags2 |= FL2_HAS_FLAIL_WEP; }
                if (wm & (1 << 7)) != 0 { a.flags2 |= FL2_HAS_FIREARM; }
                if (wm & (1 << 8)) != 0 { a.flags2 |= FL2_HAS_DAGGER_WEP; }
            }
            if av.get("isAxe").and_then(|x| x.as_bool()).unwrap_or(false) { a.wep_is_axe = 1; }
            if let Some(wrm) = av.get("wepRMax").and_then(|x| x.as_u64()) {
                a.wep_max_r = wrm.clamp(1, 12) as u8;
            } else if !av.get("isRng").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.wep_max_r = a.pri_max_r.max(1) as u8;
            }
            if let Some(wh) = av.get("wepHead").and_then(|x| x.as_i64()) {
                a.wep_head_add = wh.clamp(-50, 100) as i8;
            }
            if let Some(hc) = av.get("headC").and_then(|x| x.as_i64()) {
                a.head_chance = hc.clamp(0, 100) as i16;
            } else if a.wep_head_add != 0 {
                a.head_chance = (25 + a.wep_head_add as i16).clamp(0, 100);
            }
            if let Some(wda) = av.get("wepDirAdd").and_then(|x| x.as_i64()) {
                a.wep_dir_add_pct = wda.clamp(-50, 100) as i8;
            }
            if let Some(wr) = av.get("wepReach").and_then(|x| x.as_i64()) {
                a.wep_reach = wr.clamp(0, 20) as i8;
            }
            if let Some(ost) = av.get("offStam").and_then(|x| x.as_i64()) {
                a.offhand_stam_mod = ost.clamp(-60, 20) as i8;
            }
            if let Some(bnl) = av.get("bagNetLight").and_then(|x| x.as_bool()) {
                a.bag_net_light = if bnl { 1 } else { 0 };
            }
            if let Some(bbl) = av.get("bagBombLight").and_then(|x| x.as_u64()) {
                a.bag_bomb_light_mask = (bbl & 0xFF) as u8;
            }
            if av.get("isSoulCol").and_then(Value::as_bool).unwrap_or(false)
                && !(state.oath == 2 && av.get("soulSeatFull").and_then(Value::as_bool).unwrap_or(false)) {
                a.flags2 |= FL2_SOUL_COLLECTIBLE;
            }
            if av.get("isSoulBnd").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_SOULBOUND_CORPSE_SRC; }
            a.skills = SK_PRIMARY_MELEE;
            if av.get("is2H").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_2H; }
            if av.get("isRng").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.flags |= FL_IS_RANGED;
                if av.get("isLoad").and_then(|x| x.as_bool()).unwrap_or(true) { a.flags |= FL_IS_LOADED; }
                if av.get("isXbow").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_XBOW; a.skills |= SK_RELOAD; }
                if av.get("isBow").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_BOW; }
                if av.get("isThrow").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_THROW; }
                a.ammo = av.get("ammo").and_then(|x| x.as_i64()).unwrap_or(10) as i8;
                a.skills |= SK_PRIMARY_RANGED;
            }
            if av.get("isZomb").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_ZOMBIE | FL_UNDEAD; }
            if av.get("canDecap").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_DECAPITATE; }
            if av.get("canTA").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_TAKE_AIM; }
            if av.get("canAim").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_AIMED_SHOT; }
            if av.get("hasSh").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.flags |= FL_HAS_SHIELD;
                a.sh_cond = av.get("shC").and_then(|x| x.as_i64()).unwrap_or(32).clamp(1, 999) as i16;
                a.sh_mdef = av.get("shM").and_then(|x| x.as_i64()).unwrap_or(15).clamp(0, 45) as i16;
                a.sh_rdef = av.get("shR").and_then(|x| x.as_i64()).unwrap_or(15).clamp(0, 45) as i16;
                a.skills |= SK_SHIELDWALL;
            }
            if av.get("isUd").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_UNDEAD; }
            if av.get("isSkel").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_SKELETON | FL_UNDEAD; }
            if av.get("isLich").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_LICH | FL_UNDEAD; state.lich_deployed = 1; }
            if av.get("isSum").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_SUMMON; }
            if av.get("isBeast").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_BEAST; }
            if av.get("isUnhold").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.flags |= FL_BEAST | FL_HVT_ELITE | FL_IMM_KB | FL_IMM_DISARM;
                a.effects |= EFF_UNHOLD_RACIAL;
                a.perks2 |= PERK2_RATTLE_ANY_WEP;
                a.effects2 |= EFF2_DISMANTLE_ANY_WEP;
            }
            if av.get("canWeb").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_WEB; }
            if av.get("canFling").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_FLING_BACK; }
            if av.get("canChg").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_HAS_CHARGE; }
            if av.get("canLB").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_HAS_LINE_BREAKER; }
            if av.get("canWC").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_HAS_WARCRY; }
            if av.get("wcUsed").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_WARCRY_USED; }
            if av.get("hasBan").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_HAS_BANNER; }
            if av.get("canScream").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_HAS_HORRIFIC_SCREAM; }
            if av.get("canHorror").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.push_skill_slot(SkillSlot { ssid: SSID_HORROR, ap_cost: 6, fat_cost: 0, min_r: 1, max_r: 8, hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 0, flags: SSLOT_FL_MORALE | SSLOT_FL_USABLE, dir_mult_pct: 0, sec_flags: 0 });
            }
            if av.get("canMiasma").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.push_skill_slot(SkillSlot { ssid: SSID_MIASMA, ap_cost: 6, fat_cost: 0, min_r: 1, max_r: 8, hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 0, flags: SSLOT_FL_AOE | SSLOT_FL_USABLE, dir_mult_pct: 0, sec_flags: 0 });
            }
            if av.get("isAvat").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_IS_PLAYER_AVATAR; }
            if av.get("hasLW").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_LONE_WOLF; }
            if av.get("isInd").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_INDOMITABLE; }
            if av.get("isSpw").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_SPEARWALL; }
            if let Some(rs) = av.get("rageSt").and_then(|x| x.as_u64()) {
                if rs > 0 {
                    a.effects |= EFF_BERSERKER_RAGE;
                    a.berserk_rage_stacks = rs.min(6) as u8;
                }
            }
            if av.get("immStun").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IMM_STUN; }
            if av.get("immKB").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IMM_KB; }
            if av.get("immRoot").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IMM_ROOT; }
            if av.get("immDis").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IMM_DISARM; }
            if av.get("immDaze").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_IMM_DAZE; }
            if av.get("immBleed").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IMM_BLEED; }
            if av.get("immPois").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_IMM_POISON; }
            if av.get("immLeg").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_IMM_LEG; }
            if av.get("immHead").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_IMM_HEAD; }
            if av.get("isFBeast").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_FRIENDLY_BEAST; }
            if av.get("hasFlyMinion").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_FLY_SWARM_MINION; }
            if av.get("hasHyenaP").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_HYENA_POTION; }
            if av.get("hasBleeder").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_BLEEDER; }
            if av.get("hasStRes").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_STATUS_RES; }
            if av.get("isChief").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_CHIEF; }
            if av.get("isCaster").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_HVT_CASTER; }
            if av.get("isHvt").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_HVT_ELITE; }
            if av.get("isGhost").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_GHOST_RACIAL; a.flags |= FL_HVT_CASTER; }
            if av.get("isChamp").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_CHAMPION; a.flags |= FL_HVT_ELITE; }
            if av.get("paleOathChamp").and_then(|x| x.as_bool()).unwrap_or(false)
                || (a.is_lich() && (a.effects & EFF_CHAMPION) != 0)
            {
                a.pale.oath_champ = true;
            }
            if av.get("canRec").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_RECOVER; }
            if av.get("canInd").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_INDOMITABLE; }
            if av.get("canAdr").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_ADRENALINE; }
            if av.get("canNet").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_THROW_NET; }
            if av.get("canStun").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_STUN; }
            if av.get("canDis").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_DISARM; }
            if av.get("canRot").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_ROTATION; }
            if av.get("canFw").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_FOOTWORK; }
            if av.get("canSpw").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_SPEARWALL; }
            if av.get("canAoe").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_AOE_SWEEP; }
            if av.get("canSplit").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_AOE_SPLIT; }
            if av.get("canThresh").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_AOE_THRESH_REAP; }
            if av.get("canReap").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_AOE_THRESH_REAP; a.flags2 |= FL2_AOE_IS_REAP; }
            if av.get("canJug").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_JUGGERNAUT_CHARGE;
                a.perks2 |= PERK2_JUGGERNAUT;
            }
            if av.get("hasSumM").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks2 |= PERK2_BGP_SUMMON_MASTERY;
            }
            if av.get("isFenc").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_FENCING_SWORD; }
            if av.get("canKnee").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_ARROW_KNEE; }
            if av.get("canCov").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_COVER_ALLY; }
            if av["canPuncture"].as_bool().unwrap_or(false) {
                a.skills |= SK_PUNCTURE;
                a.puncture_ap = av["puAp"].as_i64().unwrap_or(4).clamp(1, 9) as i8;
                a.puncture_fat = av["puFat"].as_i64().unwrap_or(20).clamp(0, 50) as i8;
            }
            if av.get("canKB").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_KNOCK_BACK; }
            if av.get("canRepel").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_REPEL; }
            if av.get("canPummel").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_PUMMEL; }
            if av.get("canHook").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_HOOK;
                a.hook_ap = av.get("hkAp").and_then(|x| x.as_i64()).unwrap_or(5).clamp(1, 9) as i8;
                a.hook_fat = av.get("hkFat").and_then(|x| x.as_i64()).unwrap_or(19).clamp(0, 40) as i8;
            }
            if av.get("canShBash").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_SHIELD_BASH; }
            if av.get("canSplitSh").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_SPLIT_SHIELD; }
            if av.get("canSand").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_POCKET_SAND;
                a.pocket_sand_uses = av.get("sandU").and_then(|x| x.as_u64()).unwrap_or(2).min(8) as u8;
            }
            if a.side == 0 && (a.effects2 & EFF2_NON_PLAYER_CTRL) != 0 {
                a.ally_role = match av.get("ownAI").and_then(|x| x.as_u64()) {
                    Some(1) => AllyRole::Raised,
                    Some(2) => AllyRole::Formation,
                    Some(3) => AllyRole::Champion,
                    Some(_) => AllyRole::None,
                    // A client that does not tell.
                    None if a.flags & FL_LICH != 0 => AllyRole::Champion,
                    None if a.flags & FL_SUMMON != 0 && a.flags & FL_UNDEAD != 0 => AllyRole::Raised,
                    None => AllyRole::None,
                };
            }
            if av.get("canDirt").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_THROW_DIRT; }
            if av.get("canPass").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_PASSING_STEP; }
            if av.get("psRdy").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.passing_step_ready = 1;
            } else if av.get("psRdy").is_none()
                && av.get("passRdy").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false)
            {
                a.passing_step_ready = 1;
            }
            if av.get("mcRdy").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.move_under_cover_ready = 1;
            }
            if let Some(gg_arr) = av.get("ggTiles").and_then(|x| x.as_array()) {
                for ggt in gg_arr.iter().take(8) {
                    if let Some(xy) = ggt.as_array() {
                        if xy.len() >= 2 {
                            let gx = xy[0].as_i64().unwrap_or(-1);
                            let gy = xy[1].as_i64().unwrap_or(-1);
                            if gx >= 0 && gy >= 0 && (gx as usize) < width && (gy as usize) < height {
                                let gidx = ((gx as usize) * height + (gy as usize)) as i16;
                                a.add_gain_ground_tile(gidx);
                            }
                        }
                    }
                }
            }
            if av.get("canHold").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_HOLD_STEADY; }
            if av.get("hasGPois").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_GOBLIN_POISONER; }
            if let Some(spc) = av.get("spCoat").and_then(|x| x.as_u64()) {
                a.spider_coat_attacks = spc.min(10) as u8;
            }
            if let Some(gpc) = av.get("gpCoat").and_then(|x| x.as_u64()) {
                a.goblin_coat_attacks = gpc.min(10) as u8;
            }
            if av.get("ratNoWep").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_RATTLE_ANY_WEP; }
            if let Some(bm) = av.get("bombs").and_then(|x| x.as_u64()) {
                a.bomb_mask |= (bm & 0xFF) as u8;
            }
            // Legacy "bombs" has only a global sling bit. Never spread it across subtypes.
            a.sling_bomb_mask = av.get("slingBombs").and_then(Value::as_u64).unwrap_or(0) as u8
                & (BOMB_ANY_MASK & !BOMB_GRAVE_CHILL);
            let has_explicit_bag_bombs = if let Some(bbm) = av.get("bagBombs").and_then(|x| x.as_u64()) {
                a.bag_bomb_mask = (bbm as u8) & BOMB_ANY_MASK;
                if a.bag_bomb_mask != 0 {
                    a.bomb_mask |= a.bag_bomb_mask | BOMB_IN_BAG;
                }
                true
            } else {
                false
            };
            if let Some(st_v) = av.get("smSt").and_then(|x| x.as_u64()) {
                a.sm_stance = st_v.min(3) as u8;
            }
            if let Some(nt) = av.get("nachT").and_then(|x| x.as_u64()) {
                a.nach_tier = nt.min(3) as u8;
            }
            if av.get("isSleep").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_SLEEPING; }
            if let Some(ct) = av.get("charmT").and_then(|x| x.as_i64()) {
                if ct > 0 {
                    a.effects |= EFF_CHARMED;
                    a.charm_turns = ct.clamp(1, 20) as i8;
                }
            } else if av.get("isCharm").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects |= EFF_CHARMED;
                a.charm_turns = 1;
            }
            if let Some(bs) = av.get("bleedSt").and_then(|x| x.as_u64()) {
                if bs > 0 {
                    a.bleed_stacks = bs.min(60) as i8;
                    a.bleed_turns = 1;
                }
            }
            if av.get("bleedTurn").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.bleed_ticked_round = state.round;
            }
            if let Some(bn) = av.get("bleedNew").and_then(|x| x.as_u64()) {
                a.bleed_added_this_turn = bn.min(60) as u8;
            }
            if av.get("canHex").and_then(|x| x.as_bool()).unwrap_or(false) { a.tac_abil_mask |= TAC_MON_HEX; }
            if av.get("canCharm").and_then(|x| x.as_bool()).unwrap_or(false) { a.tac_abil_mask |= TAC_MON_CHARM; }
            if av.get("canFeast").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.tac_abil_mask |= TAC_MON_FEAST;
                if a.nach_tier == 0 { a.nach_tier = 1; }
            }
            if av.get("canSwallow").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.tac_abil_mask |= TAC_MON_SWALLOW | TAC_MON_FEAST;
                a.nach_tier = a.nach_tier.max(3);
            }
            if av.get("canSHook").and_then(|x| x.as_bool()).unwrap_or(false) { a.tac_abil_mask |= TAC_MON_SERPENT_HOOK; }
            if av.get("canGrowSh").and_then(|x| x.as_bool()).unwrap_or(false) { a.tac_abil_mask |= TAC_MON_GROW_SHIELD; }
            if av.get("canShRoot").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_SHAMAN_ROOT; }
            if av.get("canIns").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_INSECTS; }
            if av.get("canGWhip").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_GOBLIN_WHIP; }
            if av.get("canHGon").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_FIRE_HANDGONNE | SK_RELOAD; a.flags2 |= FL2_HAS_FIREARM; }
            if av.get("canMort").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_FIRE_MORTAR;
                a.mortar_loaded = if av.get("mLoad").and_then(|x| x.as_bool()).unwrap_or(true) { 1 } else { 0 };
            }
            if av.get("canLMort").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_LOAD_MORTAR; }
            if av.get("canRip").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_RIPOSTE; }
            if av.get("canRally").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_RALLY;
                if !a.is_undead() && (a.flags & FL_HAS_POLEARM_WEP) != 0 && av.get("hasBan").is_none() {
                    a.flags2 |= FL2_HAS_BANNER;
                }
            }
            if av.get("canPois").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_SPIDER_BITE; }
            if av.get("canSumS").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_SUMMON_SKEL; }
            if av.get("canSumZ").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_SUMMON_ZOMBIE; }
            if av.get("skFree").is_some() || av.get("zbFree").is_some() {
                a.has_actor_summon_free = 1;
                a.skel_free = av.get("skFree").and_then(|x| x.as_u64()).unwrap_or(0).min(255) as u8;
                a.zombie_free = av.get("zbFree").and_then(|x| x.as_u64()).unwrap_or(0).min(255) as u8;
            }
            if av.get("canBgpRaise").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_BGP_RAISE;
                a.raise_ap = av.get("rAp").and_then(|x| x.as_i64()).unwrap_or(3).clamp(1, 9) as i8;
                if let Some(rf) = av.get("rFat").and_then(|x| x.as_i64()) {
                    a.raise_fat = rf.clamp(0, 80) as i8;
                    a.live_necro_quotes |= 1;
                } else {
                    a.raise_fat = 14;
                }
                a.raise_range = av.get("rRng").and_then(|x| x.as_i64()).unwrap_or(99).clamp(1, 99) as i8;
            }
            if av.get("canRaise").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_RAISE_UNDEAD; }
            if av.get("canCE").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_CORPSE_EXP; }
            if av.get("canCurse").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_CURSE_AGES; }
            if av.get("canWeaken").and_then(Value::as_bool).unwrap_or(false) {
                a.skills |= SK_PALE_WEAKEN;
                let mh_id = av
                    .get("mhId")
                    .or_else(|| av.get("mainhand"))
                    .or_else(|| av.get("items").and_then(|i| i.get("main")).and_then(|m| m.get("id")))
                    .and_then(|x| x.as_str().or_else(|| x.get("id").and_then(Value::as_str)));
                let wk_rng_opt = av.get("wkRng").and_then(Value::as_i64);
                // Legacy fallback strictly prefers equipped staff ID, then range >= 6; never oath==2 or AP.
                a.weaken_aoe = match av.get("wkAOE").and_then(Value::as_bool) {
                    Some(b) => b,
                    None => {
                        if let Some(id) = mh_id {
                            id == "weapon.pale_staff_scourge"
                        } else if let Some(r) = wk_rng_opt {
                            r >= 6
                        } else {
                            false
                        }
                    }
                };
                a.weaken_ap = av["wkAp"].as_i64().unwrap_or(if a.weaken_aoe { 4 } else { 5 }).clamp(0, 9) as i8;
                a.weaken_fat_quoted = av["wkFat"].is_number();
                a.weaken_fat = av["wkFat"].as_i64().unwrap_or(12).clamp(0, 40) as i8;
                a.weaken_range = wk_rng_opt.unwrap_or(if a.weaken_aoe { 6 } else { 5 }).clamp(2, 99) as i8;
                if av["wkUsed"].as_bool().unwrap_or(false) {
                    a.weaken_cast_round = state.round;
                }
            }
            a.weaken_turns = av["wkTurns"].as_i64().unwrap_or(0).clamp(0, 20) as i8;
            if a.weaken_turns > 0 {
                a.weaken_penalty = av["wkPenalty"].as_i64().unwrap_or(2).clamp(0, 100) as i8;
            }
            a.wight_order = av["wightOrder"].as_bool().unwrap_or(false) && state.round <= 5;
            if let Some(floor) = av.get("stepFloor").and_then(Value::as_i64) {
                a.live_step_floor = floor.clamp(-127, 127) as i8;
            }
            if av.get("nightAffected").and_then(Value::as_bool).unwrap_or(false) {
                a.effects |= EFF_SPECIAL_NIGHT;
                a.night_rdef_restore = av.get("nightDefDelta").and_then(Value::as_i64).unwrap_or(0).clamp(-255,255) as i16;
            }
            a.night_vision_spent = av.get("nvSpent").and_then(Value::as_bool).unwrap_or(false);
            if av.get("canCShot").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_PALE_CORPSE_SHOT;
                a.cshot_fat = av.get("csFat").and_then(|x| x.as_i64()).unwrap_or(20).clamp(0, 40) as i8;
            }
            if av.get("canSStrike").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_PALE_SOUL_STRIKE; }
            if av.get("canSChain").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_PALE_SOUL_CHAIN; }
            if av.get("canSBind").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_PALE_SOUL_BIND; }
            if av.get("canPoss").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_POSSESS;
                a.possess_ap = av.get("posAp").and_then(|x| x.as_i64()).unwrap_or(4).clamp(1, 9) as i8;
                if let Some(pf) = av.get("posFat").and_then(|x| x.as_i64()) {
                    a.possess_fat = pf.clamp(0, 80) as i8;
                    a.live_necro_quotes |= 2;
                } else {
                    a.possess_fat = 16;
                }
                a.possess_range = av.get("posRng").and_then(|x| x.as_i64()).unwrap_or(99).clamp(1, 99) as i8;
            }
            if av.get("canInf").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_INFUSE; }
            if av.get("canReforge").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.skills |= SK_FLESH_REFORGE;
                a.reforge_ap = av.get("rfAp").and_then(|x| x.as_i64()).unwrap_or(4).clamp(1, 9) as i8;
                if let Some(rff) = av.get("rfFat").and_then(|x| x.as_i64()) {
                    a.reforge_fat = rff.clamp(0, 80) as i8;
                    a.live_necro_quotes |= 4;
                } else {
                    a.reforge_fat = 15;
                }
                a.reforge_range = av.get("rfRng").and_then(|x| x.as_i64()).unwrap_or(5).clamp(1, 9) as i8;
            }
            if av.get("canUnlLich").and_then(|x| x.as_bool()).unwrap_or(false) { a.skills |= SK_UNLEASH_LICH; }
            if av.get("canUnlPet").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_HAS_UNLEASH_PET; }
            if av.get("isGhostCls").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_IS_ENEMY_GHOST; }
            if av.get("isBerserker").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_IS_ORC_BERSERKER; }
            a.net_trophy = av.get("netTrophy").and_then(|x| x.as_bool()).unwrap_or(false);
            a.bag_nets = av.get("bagNets").and_then(|x| x.as_u64())
                .map_or_else(|| u8::from(av.get("bagNet").and_then(|x| x.as_bool()).unwrap_or(false)),
                    |n| n.min(u8::MAX as u64) as u8);
            if a.bag_nets > 0 { a.flags |= FL_BAG_NET; }
            if av.get("bagWhip").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_BAG_WHIP; }
            let parse_bag_cost = |key: &str| -> [i8; 3] {
                if let Some(arr) = av.get(key).and_then(|x| x.as_array()) {
                    if arr.len() >= 3 {
                        let sw = arr[0].as_i64().unwrap_or(-1).clamp(-2, 12) as i8;
                        let ap = arr[1].as_i64().unwrap_or(5).clamp(0, 12) as i8;
                        let ft = arr[2].as_i64().unwrap_or(20).clamp(0, 80) as i8;
                        return [sw, ap, ft];
                    }
                }
                [-1, -1, -1]
            };
            a.bag_net_cost = parse_bag_cost("bagNetC");
            a.bag_dis_cost = parse_bag_cost("bagDisC");
            // #114: Prefer per-subtype bomb quotes `bagBombCM: [[sub, swap_ap, skill_ap, skill_fat], ...]`
            // so differing swap/skill AP or fatigue across bomb items never bleed across subtypes.
            if let Some(bm_arr) = av.get("bagBombCM").and_then(|x| x.as_array()) {
                a.has_live_bag_bomb_map = 1;
                for row in bm_arr {
                    if let Some(r) = row.as_array() {
                        if r.len() >= 4 {
                            let sub = r[0].as_i64().unwrap_or(-1);
                            if (0..6).contains(&sub) {
                                let sw = r[1].as_i64().unwrap_or(-1).clamp(-1, 12) as i8;
                                let ap = r[2].as_i64().unwrap_or(5).clamp(0, 12) as i8;
                                let ft = r[3].as_i64().unwrap_or(20).clamp(0, 80) as i8;
                                a.bag_bomb_costs[sub as usize] = [sw, ap, ft];
                            }
                        }
                    }
                }
            } else {
                // Legacy fallback only when per-item `bagBombCM` is absent (never applied to Grave Chill `sub=5`).
                let leg_bc = parse_bag_cost("bagBombC");
                if leg_bc[0] >= 0 {
                    for s_idx in 0..5 {
                        a.bag_bomb_costs[s_idx] = leg_bc;
                    }
                }
            }
            if av.get("bagPole").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_BAG_POLEARM; }
            if av.get("bagJav").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_BAG_JAVELIN; }
            if av.get("bagDag").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_BAG_DAGGER; }
            if av.get("bagTAxe").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_BAG_JAVELIN; a.flags2 |= FL2_BAG_THROW_AXE; }
            if av.get("bagHGon").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_BAG_HANDGONNE; }
            if let Some(bs_arr) = av.get("bagSlots").and_then(|x| x.as_array()) {
                for bitem in bs_arr.iter().take(MAX_BAG_WEAPON_SLOTS) {
                    if let Some(ba) = bitem.as_array() {
                        if ba.len() >= 10 {
                            let kind = ba[0].as_u64().unwrap_or(0).min(6) as u8;
                            let slot = BagWeaponSlot {
                                kind,
                                ap_cost: ba[1].as_i64().unwrap_or(4).clamp(1, 9) as i8,
                                fat_cost: ba[2].as_i64().unwrap_or(10).clamp(0, 40) as i8,
                                min_r: ba[3].as_u64().unwrap_or(1).clamp(1, 8) as u8,
                                max_r: ba[4].as_u64().unwrap_or(1).clamp(1, 10) as u8,
                                hit_bonus: ba[5].as_i64().unwrap_or(0).clamp(-30, 40) as i8,
                                dmg_min: ba[6].as_i64().unwrap_or(30).clamp(1, 300) as i16,
                                dmg_max: ba[7].as_i64().unwrap_or(45).clamp(1, 350) as i16,
                                arm_mult_pct: ba[8].as_u64().unwrap_or(100).clamp(10, 255) as u8,
                                dir_mult_pct: ba[9].as_u64().unwrap_or(30).clamp(0, 100) as u8,
                                ammo: ba.get(10).and_then(|x| x.as_u64()).unwrap_or(0).min(30) as u8,
                                flags: ba.get(11).and_then(|x| x.as_u64()).unwrap_or(0).min(255) as u8,
                                make: BagWeaponSlot::make_of(
                                    ba.get(12).and_then(Value::as_u64).unwrap_or(0) as u16,
                                    ba.get(13).and_then(Value::as_i64).filter(|&r| r >= 0).map(|r| r.min(62) as i8),
                                ),
                            };
                            match kind {
                                BAG_WEP_REACH_2H => a.flags |= FL_BAG_POLEARM,
                                BAG_WEP_THROWING => a.flags |= FL_BAG_JAVELIN,
                                BAG_WEP_DAGGER => a.flags2 |= FL2_BAG_DAGGER,
                                BAG_WEP_HANDGONNE if (slot.flags & BAG_FL_LOADED) != 0 => a.flags2 |= FL2_BAG_HANDGONNE,
                                BAG_WEP_WHIP => a.flags |= FL_BAG_WHIP,
                                _ => {}
                            }
                            a.push_bag_weapon(slot);
                        }
                    }
                }
            }
            if av.get("offNet").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags2 |= FL2_HAS_OFFHAND_NET; }
            if av.get("hasBF").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_BATTLE_FORGED; }
            if av.get("hasNim").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks |= PERK_NIMBLE;
                a.nimble_hp = av.get("nimHp").and_then(|x| x.as_f64()).unwrap_or(0.52).clamp(0.50, 1.0) as f32;
                a.nimble_arm = av.get("nimArm").and_then(|x| x.as_f64()).unwrap_or(0.77).clamp(0.75, 1.0) as f32;
            }
            if av.get("hasQH").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_QUICK_HANDS; }
            if av.get("hasHyb").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_HYBRIDIZATION; }
            if av.get("hasMClv").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_MAST_CLEAVER; }
            if let Some(n) = av.get("wounds").and_then(Value::as_i64) { a.injury_count = n.clamp(0, 3) as u8; }
            if av.get("hasMThr").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_MAST_THROWING; }
            if av.get("hasUnd").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_UNDERDOG; }
            if av.get("hasPoise").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks |= PERK_POISE;
                a.poise_hp = av.get("poiHp").and_then(|x| x.as_f64()).unwrap_or(0.72).clamp(0.70, 1.0) as f32;
                a.poise_arm = av.get("poiArm").and_then(|x| x.as_f64()).unwrap_or(0.80).clamp(0.80, 1.0) as f32;
            }
            if av.get("hasVA").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_VIGOROUS_ASSAULT; }
            if av.get("hasDuel").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_DUELIST; }
            if av.get("hasDec").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_DECISIVE; }
            if av.get("hasSWind").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_SECOND_WIND; }
            if av.get("hasBsk").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_BERSERK; }
            if av.get("hasKF").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_KILLING_FRENZY; }
            if av.get("hasDod").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_DODGE; }
            if av.get("hasRel").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_RELENTLESS; }
            if av.get("hasFear").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_FEARSOME; }
            if av.get("hasMen").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_MENACING; }
            if av.get("hasBull").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_BULLSEYE; }
            if av.get("hasTTR").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_THROUGH_THE_RANKS; }
            if av.get("hasMFl").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_MAST_FLAIL; }
            if av.get("hasCrip").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_CRIPPLING; }
            if av.get("hasCdG").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_COUP_DE_GRACE; }
            if av.get("hasBFlow").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_BATTLE_FLOW; }
            if av.get("hasExude").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_EXUDE_CONFIDENCE; }
            if av.get("hasShSgt").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_SHIELD_SERGEANT; }
            if av.get("hasHOut").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_HOLD_OUT; }
            if av.get("hasHH").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_HEAD_HUNTER; }
            if av.get("hasBStab").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_BACKSTABBER; }
            if av.get("hasLR").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_LONG_REACH; }
            if av.get("hasMSp").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_MAST_SPEAR; }
            if av.get("hasSI").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_SURVIVAL_INSTINCT; }
            if av.get("hasConc").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_CONCUSSIVE_STRIKES; }
            if av.get("hasTmp").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_TEMPO; }
            if av.get("hasExp").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_EXPLOIT_OPENING; }
            if av.get("hasSkr").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_SKIRMISHER; }
            if av.get("hasBls").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_BOLSTER; }
            if av.get("hasPhx").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_PHALANX; }
            if av.get("hasRat").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_RATTLE; }
            if av.get("hasReb").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_REBUKE; }
            if av.get("hasVig").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_VIGILANT; }
            if let Some(vap) = av.get("vigAp").and_then(|x| x.as_i64()) {
                a.vigilant_ap_bonus = vap.clamp(0, 30) as i8;
                if a.vigilant_ap_bonus > 0 { a.perks2 |= PERK2_VIGILANT; }
            }
            if let Some(fst) = av.get("frzSt").and_then(|x| x.as_u64()) {
                a.frenzy_stacks = fst.min(2) as u8;
                // Messages without `dmgM` carry raw rolls only.
                if av["dmgM"].is_null() {
                    a.dmg_tot_mult *= 1.0 + 0.10 * f32::from(a.frenzy_stacks);
                }
            }
            if let Some(fap) = av.get("frzAp").and_then(|x| x.as_i64()) {
                a.frenzy_ap_bonus = fap.clamp(0, 4) as i8;
            }
            if av.get("frzPendAp").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n > 0))).unwrap_or(false) {
                a.frenzy_pending_ap = 1;
            }
            if let Some(ip) = av.get("inspPres").and_then(|x| x.as_u64().or_else(|| x.as_bool().map(|b| if b { 1 } else { 0 }))) {
                a.inspiring_presence = ip.min(2) as u8;
            }
            if let Some(iap) = av.get("inspAp").and_then(|x| x.as_i64()) {
                a.inspiring_ap_bonus = iap.clamp(0, 6) as i8;
            }
            if let Some(lvl) = av.get("lvl").and_then(|x| x.as_u64()) {
                a.actor_level = lvl.clamp(1, 255) as u8;
            }
            a.cmd_owner_count = av.get("cmdOwnerCnt").and_then(Value::as_u64).unwrap_or(0).min(16) as u8;
            a.flaws_commander = av["flawsCommander"].as_bool() == Some(true);
            let fangs = av["cmdFangs"].as_u64().unwrap_or(0);
            a.fangs_eligible = matches!(fangs,1 | 2);
            // A resumed unit may already have missed. Never reconstruct a
            // consumed bonus from the wait-spent flag alone.
            a.fangs_ready = fangs == 2;
            if let Some(cc) = av.get("cmdCnt").and_then(|x| x.as_u64()) {
                a.cmd_link_count = cc.min(16) as u8;
            }
            if av.get("cmdPain").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.cmd_pain_done = 1;
            }
            if av.get("cmdSwapSp").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.cmd_swap_spent = 1;
            }
            if av.get("cmdShareU").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.cmd_share_used = 1;
            }
            if let Some(ct) = av.get("cultT").and_then(|x| x.as_i64()) {
                a.cultist_tier = ct.clamp(-1, 10) as i8;
            }
            if av.get("hasUnst").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_UNSTOPPABLE; }
            if let Some(ust) = av.get("unstSt").and_then(|x| x.as_u64()) {
                a.unstoppable_stacks = ust.min(5) as u8;
                if a.unstoppable_stacks > 0 { a.perks2 |= PERK2_UNSTOPPABLE; }
            }
            if av.get("unstGain").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks2 |= PERK2_UNSTOPPABLE;
                a.unstoppable_gaining = 1;
            }
            if av.get("hasSwp").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_SWEEPING_STRIKES; }
            if av.get("swpAct").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_SWEEPING_ACTIVE; }
            if av.get("hasWD").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_WHIRLING_DEATH; }
            if let Some(wds) = av.get("wdSt").and_then(|x| x.as_u64()) {
                a.whirling_death_stacks = wds.min(60) as u8;
                if a.whirling_death_stacks > 0 { a.perks2 |= PERK2_WHIRLING_DEATH; }
            }
            if av.get("hasFAS").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_FROM_ALL_SIDES; }
            if let Some(fas) = av.get("fasSt").and_then(|x| x.as_u64()) {
                a.from_all_sides_stacks = fas.min(60) as u8;
            }
            if av.get("hasSBrc").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_STEADY_BRACE; }
            if av.get("sbrcBrk").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_STEADY_BRACE_BROKEN; }
            if av.get("hasMoS").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_MAN_OF_STEEL; }
            if av.get("hasFUp").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_FOLLOW_UP; }
            if av.get("isFUp").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_FOLLOW_UP; }
            if let Some(fup) = av.get("fUpP").and_then(|x| x.as_u64()) {
                a.follow_up_procs = fup.min(20) as u8;
            }
            if av.get("hasAng").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_ANGLER; }
            if av.get("angNet").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_ANGLER_NET_6AP; }
            if av.get("isBBlade").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_BEARDED_BLADE; }
            if av.get("isTA").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_TAKE_AIM; }
            // Gen 88 Round 5 (#65-#86, A5) live perks, immunities, and status state
            if av["noRch"].as_u64() == Some(1) { a.aff_reach = 0; }
            if av.get("immSurr").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_IMM_SURROUND; }
            if av.get("immInj").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_IMM_INJURY; }
            if av.get("physStRes").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_PHYS_STATUS_RES; }
            if let Some(amx) = av.get("ammoMax").and_then(|x| x.as_i64()) {
                a.ammo_max = amx.clamp(0, 60) as i8;
            }
            if av.get("hasDuo").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_DYNAMIC_DUO; }
            if av.get("duoSp").and_then(|x| x.as_bool()).unwrap_or(false) { a.duo_shuffle_spent = 1; }
            if av.get("hasCmb").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_COMBO; }
            if av.get("cmbAct").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks2 |= PERK2_COMBO;
                a.combo_active = 1;
                a.root_combo_active = 1;
            }
            if let Some(cm) = av.get("cmbMask").and_then(|x| x.as_u64()) {
                a.root_combo_disc_mask = (cm & 0x00FF_FFFF) as u32;
            }
            if av.get("hasDStk").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_DOUBLE_STRIKE; }
            if av.get("dsAct").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks2 |= PERK2_DOUBLE_STRIKE;
                a.double_strike_active = 1;
            }
            if av.get("hasHip").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_HIP_SHOOTER; }
            if let Some(hc) = av.get("hipCnt").and_then(|x| x.as_u64()) {
                a.perks2 |= PERK2_HIP_SHOOTER;
                a.hip_shooter_cnt = hc.min(10) as u8;
                a.root_hip_cnt = a.hip_shooter_cnt;
            }
            if av.get("hasISgt").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_IRON_SIGHTS; }
            if av.get("hasOpp").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks2 |= PERK2_OPPORTUNIST;
                a.opp_attacks_rem = av.get("oppAtk").and_then(|x| x.as_u64()).unwrap_or(2).min(5) as u8;
                a.opp_turns_rem = av.get("oppTrn").and_then(|x| x.as_u64()).unwrap_or(2).min(5) as u8;
            }
            if av.get("oppPrm").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks2 |= PERK2_OPPORTUNIST;
                a.opp_primed = 1;
            }
            if av.get("hasFlSp").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_FLAIL_SPINNER; }
            if av.get("hasDent").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_DENT_ARMOR; }
            if av.get("hasBear").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_BEAR_DOWN; }
            if av.get("hasBone").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_BONE_BREAKER; }
            if av.get("hasBFv").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_BATTLE_FERVOR; }
            if let Some(bs) = av.get("bfvSt").and_then(|x| x.as_u64()) {
                a.perks2 |= PERK2_BATTLE_FERVOR;
                a.battle_fervor_stacks = bs.min(4) as u8;
            }
            if av.get("bfvAtk").and_then(|x| x.as_bool()).unwrap_or(false) { a.bfv_attacked_turn = 1; }
            if av.get("hasCalc").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_CALCULATED_STRIKES; }
            if av.get("hasDDeal").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_DEATH_DEALER; }
            if av.get("hasRibs").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_BETWEEN_THE_RIBS; }
            if av.get("hasBully").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_BULLY; }
            // Gen 88 Round 6 (#89-#97) live perks & runtime states
            if av.get("hasFaF").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_FRESH_AND_FURIOUS; }
            if av.get("fafSp").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.perks2 |= PERK2_FRESH_AND_FURIOUS;
                a.faf_spent = 1;
            }
            if av.get("fafRec").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.perks2 |= PERK2_FRESH_AND_FURIOUS;
                a.faf_req_recover = 1;
            }
            if av.get("hasOffTr").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks2 |= PERK2_OFFHAND_TRAINING;
                a.effects2 |= EFF2_TRIP_ARTIST;
            }
            if av.get("offTrSp").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.perks2 |= PERK2_OFFHAND_TRAINING;
                a.offhand_train_spent = 1;
            }
            if let Some(otm) = av.get("offTrMask").and_then(|x| x.as_u64()) {
                a.root_offhand_train_disc_mask = (otm & 0x00FF_FFFF) as u32;
            }
            if av.get("hasTrip").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_TRIP_ARTIST; }
            if av.get("tripSp").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.effects2 |= EFF2_TRIP_ARTIST;
                a.trip_artist_spent = 1;
            }
            if av.get("hasDCut").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_DEEP_CUTS; }
            if av.get("hasSiN").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_STRENGTH_IN_NUMBERS; }
            if let Some(sa) = av.get("sinAdj").and_then(|x| x.as_i64()) {
                a.perks2 |= PERK2_STRENGTH_IN_NUMBERS;
                a.sin_root_adj = sa.clamp(0, 6) as i8;
            }
            if av.get("hasRetr").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_RETRIBUTION; }
            if let Some(rs) = av.get("retrSt").and_then(|x| x.as_u64()) {
                a.perks2 |= PERK2_RETRIBUTION;
                a.retribution_stacks = rs.min(60) as u8;
                a.root_retrib_stacks = a.retribution_stacks;
            }
            if av.get("hasLev").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_LEVERAGE; }
            if av.get("levForce").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks2 |= PERK2_LEVERAGE;
                a.effects2 |= EFF2_LEVERAGE_FORCED;
            }
            if av.get("hasWtD").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_WEAR_THEM_DOWN; }
            if av.get("isWorn").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_WORN_DOWN; }
            if av.get("hasMaul").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_MAULER; }
            if av.get("maulAnyW").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks2 |= PERK2_MAULER;
                a.effects2 |= EFF2_MAULER_ANY_WEP;
            }
            if av.get("hasDism").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_DISMANTLE; }
            if av.get("dismAnyW").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks2 |= PERK2_DISMANTLE;
                a.effects2 |= EFF2_DISMANTLE_ANY_WEP;
            }
            if let Some(dh) = av.get("dismH").and_then(|x| x.as_u64()) {
                a.dismantled_head = dh.min(20) as u8;
            }
            if let Some(db) = av.get("dismB").and_then(|x| x.as_u64()) {
                a.dismantled_body = db.min(20) as u8;
            }
            if av.get("bvSpent").and_then(|x| x.as_bool()).unwrap_or(false) { a.bestial_vigor_spent = 1; }
            if av.get("bvBonus").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_BESTIAL_VIGOR; }
            if let Some(sct) = av.get("sCurseT").and_then(|x| x.as_i64()) {
                if sct > 0 {
                    a.sanguine_turns = sct.clamp(1, 5) as i8;
                    a.effects2 |= EFF2_SANGUINE_CURSE;
                    let exact_pre_curse = av
                        .get("sCurseFatMax")
                        .or_else(|| av.get("baseFatMax"))
                        .or_else(|| av.get("rawFatMax"))
                        .or_else(|| av.get("uncursedFatMax"))
                        .and_then(|x| x.as_i64())
                        .map(|v| v.clamp(1, 500) as i16);
                    a.sanguine_saved_fat_max = match exact_pre_curse {
                        Some(raw_fm) if raw_fm > a.fat_max => raw_fm,
                        _ => ((a.fat_max as f32) / 0.80).round().max(1.0) as i16,
                    };
                }
            }
            if av.get("hasGG").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_GODS_GAZE;
            }
            if let Some(ggs) = av.get("ggStun").and_then(|x| x.as_u64()) {
                a.gods_gaze_stun_charges = ggs.min(20) as u8;
                if a.gods_gaze_stun_charges > 0 {
                    a.effects2 |= EFF2_GODS_GAZE;
                }
            }
            if let Some(gct) = av.get("gChlT").and_then(|x| x.as_i64()) {
                if gct > 0 {
                    a.grave_chill_turns = gct.clamp(1, 5) as i8;
                    a.effects2 |= EFF2_GRAVE_CHILL;
                }
            }
            if let Some(sht) = av.get("shlT").and_then(|x| x.as_i64()) {
                if sht > 0 {
                    a.shellshocked_turns = sht.clamp(1, 5) as i8;
                    a.effects2 |= EFF2_SHELLSHOCKED;
                }
            }
            if av.get("isTaunt").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_TAUNTED;
            }
            if let Some(tdp) = av.get("tauntDef").and_then(|x| x.as_i64()) {
                let p = tdp.abs().min(100) as i16;
                if p > 0 {
                    a.effects2 |= EFF2_TAUNTED;
                    a.taunt_def_pen = p;
                }
            }
            if let Some(rt) = av.get("ratT").and_then(|x| x.as_i64()) {
                if rt > 0 {
                    a.effects |= EFF_RATTLED;
                    a.rattled_turns = rt.clamp(1, 5) as i8;
                }
            } else if av.get("isRat").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects |= EFF_RATTLED;
                a.rattled_turns = a.rattled_turns.max(1);
            }
            if av.get("isLind").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_LINDWURM_FLAG; }
            if av.get("immFire").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_IMM_FIRE; }
            if av.get("hasRes").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_RESILIENT; }
            if av.get("hasAil").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_AILING; }
            if let Some(nd) = av.get("negDur").and_then(|x| x.as_i64()) {
                a.neg_status_dur = nd.clamp(-4, 4) as i8;
            }
            if av.get("hasSng").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_SANGUINARY; }
            if av.get("hasBld").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_BLOODLUST; }
            if let Some(bs) = av.get("bldSt").and_then(|x| x.as_u64()) {
                a.bloodlust_stacks = bs.min(2) as u8;
                if a.bloodlust_stacks > 0 {
                    a.perks2 |= PERK2_BLOODLUST;
                }
            }
            if av.get("hasJug").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_JUGGERNAUT; }
            if av.get("hasIJug").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks2 |= PERK2_BGP_IRON_JUGGERNAUT;
                a.flags |= FL_IMM_KB;
                if a.ijug_dmg == 0 {
                    a.ijug_dmg = 8;
                }
            }
            if let Some(ijd) = av.get("ijDmg").and_then(|x| x.as_u64()) {
                a.ijug_dmg = ijd.min(60) as u8;
            }
            if av.get("ijChg").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_IJUG_CHARGED; }
            if av.get("hasPReg").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_PALE_REGEN; }
            if av.get("hasNReg").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_NECRO_REGEN; }
            if av.get("hasFoI").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_FLESH_OF_IRON; }
            if av.get("isNMin").and_then(|x| x.as_bool()).unwrap_or(false)
                || av.get("masterId").is_some()
            {
                a.effects2 |= EFF2_NECRO_MINION;
            }
            if let Some(mr) = av.get("minReg").and_then(|x| x.as_u64()) {
                a.minion_hp_regen = mr.min(120) as u8;
                if mr > 0 { a.effects2 |= EFF2_NECRO_MINION; }
            }
            if let Some(mar) = av.get("minAReg").and_then(|x| x.as_u64()) {
                a.minion_arm_regen = mar.min(120) as u8;
                if mar > 0 { a.effects2 |= EFF2_NECRO_MINION; }
            }
            if av.get("hasSoft").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_SOFTEN_BLOWS; }
            if av.get("softU").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.soften_blows_used = 1;
            }
            if let Some(pks) = av.get("perks").and_then(|x| x.as_array()) {
                for pk in pks {
                    let ps = pk.as_str().unwrap_or("");
                    a.perks |= perk_str_to_bit(ps);
                    a.perks2 |= perk2_str_to_bit(ps);
                    if ps == "perk.bgp_iron_juggernaut" {
                        a.flags |= FL_IMM_KB;
                        if a.ijug_dmg == 0 {
                            a.ijug_dmg = 8;
                        }
                    } else if ps == "perk.rf_fencer" {
                        a.passing_step_cfg &= !PSCFG_REQ_CUTTING;
                    } else if ps == "perk.rf_swordmaster_blade_dancer" {
                        a.passing_step_cfg &= !PSCFG_REQ_OFFHAND_FREE;
                    } else if ps == "perk.rf_offhand_training" || ps == "perk.rf_trip_artist" {
                        a.effects2 |= EFF2_TRIP_ARTIST;
                    } else if ps == "perk.mastery.dagger" {
                        a.dagger_master = true;
                    } else if ps == "perk.bgp_gods_gaze" {
                        a.effects2 |= EFF2_GODS_GAZE;
                    }
                }
            }
            if let Some(psc) = av.get("psCfg").and_then(|x| x.as_u64()) {
                a.passing_step_cfg = (psc & 0x07) as u8;
            }
            if (a.perks2 & PERK2_RESILIENT) != 0 && av.get("negDur").is_none() {
                a.neg_status_dur = -1;
            }
            if av.get("isCmd").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_RF_COMMANDED; }
            if av.get("isDent").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_DENTED_ARMOR; }
            if let Some(st_seal) = av.get("sealT").and_then(|x| x.as_u64()) {
                match st_seal {
                    1 => a.effects |= EFF_BGP_SEAL_VANGUARD,
                    2 => a.effects |= EFF_BGP_SEAL_CENTER,
                    3 => a.effects |= EFF_BGP_SEAL_SHADOW,
                    _ => {}
                }
            }
            if av.get("hasVes").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_BGP_VESSEL; }
            a.vessel_kind = av["vesK"].as_i64().unwrap_or(2) as i8;
            a.vessel_tier = av["vesT"].as_i64().unwrap_or(-1) as i8;
            if av["specSh"].as_i64() == Some(1) { a.perks |= PERK_SHIELD_MASTERY; }
            a.flee_rounds = av["fleeR"].as_u64().unwrap_or(0).min(200) as u8;
            a.zoc_pass = av["immZoc"].as_i64() == Some(1);
            if av.get("hasUnl").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.perks |= PERK_PALE_UNLIFE;
                if av.get("unlUsed").and_then(|x| x.as_bool()).unwrap_or(false) {
                    a.unlife_used = 1;
                }
            }
            if av.get("hasPlg").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_PALE_PLAGUE; }
            if av.get("hasRot").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_PALE_ROT_STENCH; }
            if av.get("hasSip").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_PALE_SOUL_SIPHON; }
            if av.get("hasFly").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_NECRO_FLY_SWARM; }
            if av.get("hasNGM").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_NECRO_GRANDMASTER; }
            if av.get("ngmPulsed").and_then(|x| x.as_bool()).unwrap_or(false) { a.ngm_pulse_round = state.round.max(1); }
            a.crusader_t4_aura_radius = av.get("crusAuraR").and_then(|x| x.as_u64()).unwrap_or(0).min(99) as u8;
            if av.get("isCrus").and_then(|x| x.as_bool()).unwrap_or(false) || a.crusader_t4_aura_radius > 0 {
                a.effects2 |= EFF2_CONSECRATED_CORPSE;
            }
            if av.get("crusBane").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_CRUS_BANE_UNDEAD;
            }
            if av.get("etPlate").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_ETERNAL_PLATE;
            }
            if av.get("etPlateUsed").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_ETERNAL_PLATE_USED;
            }
            if av.get("dawnstar").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_DAWNSTAR_SWORD;
            }
            if av.get("hasNSurge").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_NECRO_SURGE; }
            if av.get("hasPath").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_PATHFINDER; }
            if av.get("hasOvw").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_OVERWHELM; }
            if av.get("has9L").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_NINE_LIVES; }
            if av.get("hasSB").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks |= PERK_STEEL_BROW; }
            if av.get("nlUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.nine_lives_used = 1;
            }
            if av.get("is9LBuff").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_NINE_LIVES_BUFF;
                a.nine_lives_buff_turns = 1;
            }
            if av.get("hasJShell").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_PALE_JADE_SHELL;
                a.jade_shell_state = 1;
            }
            if av.get("jShellSp").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 &= !EFF2_PALE_JADE_SHELL;
                a.jade_shell_state = 2;
            }
            if let Some(ju) = av.get("jUndy").and_then(|x| x.as_u64()) {
                a.jade_undying_state = ju.min(2) as u8;
            }
            if let Some(sh) = av.get("shack").and_then(|x| x.as_u64()) {
                a.shackle_state = sh.min(2) as u8;
            }
            if let Some(jgt) = av.get("jGuardT").and_then(|x| x.as_i64()) {
                a.jade_guard_turns = jgt.clamp(0, 20) as i8;
                if a.jade_guard_turns > 0 {
                    a.effects2 |= EFF2_PALE_JADE_GUARD;
                } else {
                    a.effects2 &= !EFF2_PALE_JADE_GUARD;
                }
            } else if av.get("hasJGuard").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_PALE_JADE_GUARD;
                a.jade_guard_turns = 1;
            }
            // Round 14 (#149-#150, #152, #153-#163): Scourge Formation, Jade Leader, Marrow Paste, Crusader & Relics
            if av.get("sfElig").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_SCOURGE_FORM_ELIG;
                if av.get("sfArch").and_then(Value::as_bool).unwrap_or(false) {
                    a.effects2 |= EFF2_SCOURGE_FORM_ARCHER;
                }
                a.sf_applied_n = av.get("sfN").and_then(Value::as_u64).unwrap_or(0).min(63) as u8;
            }
            if av.get("isPaleUd").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_PALE_UD;
            }
            if let Some(ppu) = av.get("isPalePermUd").and_then(Value::as_bool) {
                a.effects2 |= EFF2_PALE_PERM_UD_KNOWN;
                if ppu { a.effects2 |= EFF2_PALE_PERM_UD; }
            }
            if let Some(pc) = av.get("isPaleChief").and_then(Value::as_bool) {
                a.effects2 |= EFF2_PALE_CHIEF_KNOWN;
                if pc { a.effects2 |= EFF2_PALE_CHIEF; }
            }
            if let Some(jl) = av.get("jLead").and_then(Value::as_u64) {
                a.jade_leader_type = jl.min(3) as u8;
            }
            if av.get("jLAuraOn").and_then(Value::as_bool).unwrap_or(false) {
                a.jade_aura_applied = true;
            }
            if av.get("hasLEcho").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_PALE_LEADER_ECHO;
            }
            if let Some(sm) = av.get("shotMarkT").and_then(Value::as_i64) {
                a.doom_mark_turns = sm.clamp(0, 20) as i8;
            }
            if av.get("doomMarkOn").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_PALE_DOOM_MARK;
            }
            if av.get("isNecHnd").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_PALE_NECRO_HANDLER;
            }
            if av.get("isPaleChmp").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_PALE_EXCLUSIVE_CHAMP;
            }
            if let Some(md) = av.get("mpDotMask").and_then(Value::as_u64) {
                a.mp_dot_mask = (md & 0x07) as u8;
            }
            if let Some(cu) = av.get("isCrusUd").and_then(Value::as_bool) {
                a.effects2 |= EFF2_CRUS_UD_KNOWN;
                if cu { a.effects2 |= EFF2_CRUS_UD_TARGET; }
            }
            if av.get("isHighPr").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_CRUS_HIGH_PRIEST;
            }
            if let Some(v) = av.get("crSanCd").and_then(Value::as_u64) { a.crus_sanctify_cd = v.min(20) as u8; }
            if let Some(v) = av.get("crMerCd").and_then(Value::as_u64) { a.crus_mercy_cd = v.min(20) as u8; }
            if let Some(v) = av.get("crRedCd").and_then(Value::as_u64) { a.crus_redemption_cd = v.min(20) as u8; }
            if let Some(v) = av.get("crRedU").and_then(Value::as_u64) { a.crus_redemption_uses = v.min(20) as u8; }
            if let Some(v) = av.get("crBleCd").and_then(Value::as_u64) { a.crus_blessing_cd = v.min(20) as u8; }
            if let Some(v) = av.get("crInsU").and_then(Value::as_u64) { a.crus_inspiration_uses = v.min(20) as u8; }
            if let Some(v) = av.get("crClnCd").and_then(Value::as_u64) { a.crus_cleanse_cd = v.min(20) as u8; }
            if let Some(v) = av.get("crFlgCd").and_then(Value::as_u64) { a.crus_flagellate_cd = v.min(20) as u8; }
            if let Some(v) = av.get("crIndU").and_then(Value::as_u64) { a.crus_indict_uses = v.min(20) as u8; }
            if let Some(v) = av.get("crIndLR").and_then(Value::as_i64) {
                a.crus_indict_last_round = v.clamp(-1, i16::MAX as i64) as i16;
            }
            if av.get("crIndXbow").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_CRUS_INDICT_XBOW;
            }
            if let Some(v) = av.get("crSancT").and_then(Value::as_i64) { a.crus_sanctified_turns = v.clamp(0, 20) as i8; }
            if let Some(v) = av.get("crLShT").and_then(Value::as_i64) { a.crus_light_shield_turns = v.clamp(0, 20) as i8; }
            if let Some(v) = av.get("crBaptT").and_then(Value::as_i64) { a.crus_baptism_burn_turns = v.clamp(0, 20) as i8; }
            if let Some(v) = av.get("crBlesT").and_then(Value::as_i64) {
                a.crus_blessed_turns = v.clamp(0, 20) as i8;
                if a.crus_blessed_turns > 0 {
                    a.crus_blessed_msk_bonus = av.get("crBlesM").and_then(Value::as_u64).unwrap_or(15).clamp(1, 50) as u8;
                }
            }
            if let Some(v) = av.get("crPrayT").and_then(Value::as_i64) { a.crus_prayer_turns = v.clamp(0, 20) as i8; }
            if let Some(v) = av.get("crZealT").and_then(Value::as_i64) { a.crus_zeal_turns = v.clamp(0, 20) as i8; }
            if let Some(v) = av.get("crFervT").and_then(Value::as_i64) { a.crus_fervor_turns = v.clamp(0, 20) as i8; }
            if let Some(v) = av.get("crIndT").and_then(Value::as_i64) {
                a.crus_indicted_turns = v.clamp(0, 20) as i8;
                if a.crus_indicted_turns > 0 {
                    a.effects |= EFF_CRUS_INDICTED;
                }
            }
            if av.get("hasGenPois").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_HAS_GEN_POISON;
            }
            if av.get("hasFlySwarm").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_HAS_FLY_SWARM;
            }
            if let Some(v) = av.get("rfDazeT").and_then(Value::as_i64) {
                a.rf_dazed_turns = v.clamp(0, 20) as i8;
            }
            if av.get("jCoat").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_CRUS_JUDGEMENT_COAT;
            }
            if av.get("cardVest").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_CRUS_CARDINAL_VEST;
            }
            if av.get("radScep").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_CRUS_RADIANT_SCEPTER;
            }
            if av.get("radScepOn").and_then(Value::as_bool).unwrap_or(false) {
                a.rad_scep_aura_applied = true;
            }
            if av.get("bfUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.battle_flow_spent = 1;
            }
            if let Some(kft) = av.get("kfT").and_then(|x| x.as_i64()) {
                a.kf_turns = kft.clamp(0, 10) as i8;
            }
            if let Some(sngu) = av.get("sngU").and_then(|x| x.as_u64()) {
                a.sanguinary_uses = sngu.min(4) as u8;
            }
            if let Some(hh) = av.get("hhSt").and_then(|x| x.as_u64()) {
                if hh > 0 { a.head_hunter_ready = 1; }
            }
            if av.get("isBtE").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_BETWEEN_THE_EYES; }
            if av.get("isCT").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_CHEAP_TRICK; }
            if av.get("ctUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.cheap_trick_spent = 1;
            }
            if av.get("isSpr").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_SPRINT; }
            if let Some(tst) = av.get("tmpSt").and_then(|x| x.as_u64()) {
                a.tempo_stacks = tst.min(20) as u8;
            }
            if av.get("tmpCarry").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.tempo_carry_over = 1;
            }
            if let Some(tap) = av.get("tmpApB").and_then(|x| x.as_i64()) {
                a.tempo_ap_bonus = tap.clamp(0, 6) as i8;
            }
            if let Some(tfat) = av.get("tmpFatSt").and_then(|x| x.as_u64()) {
                a.tempo_fat_stacks = tfat.min(20) as u8;
            } else if a.tempo_carry_over != 0 || a.tempo_ap_bonus > 0 {
                a.tempo_fat_stacks = a.tempo_stacks;
            }
            if av.get("isRotReg").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_PALE_ROT_REGEN; }
            if av.get("isDBurst").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_PALE_DEATH_BURST; }
            if av.get("dbUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.death_burst_used = 1;
            }
            if av.get("isFirstS").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_PALE_FIRST_STRIKE; }
            if av.get("isUny").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_UNYIELDING; }
            if av.get("isFleshF").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_PALE_FLESH_FRENZY; }
            if av.get("isDeadCmd").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_PALE_DEAD_CMD; }
            if let Some(dcd) = av.get("devCd").and_then(|x| x.as_u64()) {
                a.devastating_cd_until = dcd.min(u16::MAX as u64) as u16;
            }
            if let Some(dip) = av.get("diPct").and_then(|x| x.as_u64()) {
                if dip > 0 && dip < 100 {
                    a.effects |= EFF_DEEP_IMPACT;
                    a.deep_impact_pct = dip.clamp(50, 100) as u8;
                }
            } else if av.get("isDI").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects |= EFF_DEEP_IMPACT;
                a.deep_impact_pct = 85;
            }
            if av.get("isHookSh").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_HOOKED_SHIELD; }
            if av.get("hkRefUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.hook_ap_refund_used = 1;
            }
            if av.get("isCovAlly").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_COVERING_ALLY; }
            if av.get("isCovBy").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_COVERED_BY_ALLY; }
            if av.get("isFGuard").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects2 |= EFF2_FEINT_GUARD; }
            if av.get("isFHaste").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_FEINT_HASTE;
                a.feint_haste_round = av.get("fHasteR").and_then(|x| x.as_u64()).unwrap_or(state.round as u64).min(u16::MAX as u64) as u16;
            }
            if av.get("tempLB").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_ONSLAUGHT_TEMP_LB; }
            if let Some(onsr) = av.get("onsR").and_then(|x| x.as_i64()) {
                if onsr > 0 {
                    a.effects |= EFF_ONSLAUGHT;
                    a.onslaught_rounds = onsr.clamp(1, 10) as i8;
                }
            } else if av.get("isOns").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects |= EFF_ONSLAUGHT;
                a.onslaught_rounds = 1;
            }
            if let Some(adr_t) = av.get("adrT").and_then(|x| x.as_i64()) {
                if adr_t > 0 {
                    a.effects |= EFF_ADRENALINE;
                    a.adrenaline_turns = adr_t.clamp(1, 3) as i8;
                }
            } else if av.get("isAdr").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects |= EFF_ADRENALINE;
                a.adrenaline_turns = 1;
            }
            if let Some(hxt) = av.get("hexT").and_then(|x| x.as_i64()) {
                a.hex_turns = hxt.clamp(0, 10) as i8;
            }
            a.decisive_stacks = av.get("decSt").and_then(|x| x.as_u64()).unwrap_or(0).min(3) as u8;
            // As sent it holds the factors `effective_tgt_attr` puts on again.
            if let Some(lure) = av["tgtA"].as_f64() {
                a.tgt_attr = (lure * 0.01) as f32 / a.effective_tgt_attr();
            }
            if av.get("isNet").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_NET; }
            if av.get("isWeb").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_WEB; }
            if av.get("isRoot").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_ROOTED; }
            if av.get("isStun").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_STUNNED; a.stun_turns = 1; }
            if av.get("noWep").and_then(|x| x.as_bool()).unwrap_or(false) { a.pri_is_wep = 0; }
            if av.get("isDis").and_then(|x| x.as_bool()).unwrap_or(false) { a.disarm_turns = 1; }
            if av.get("isSW").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_SHIELDWALL; }
            if av.get("isRip").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_RIPOSTE; }
            if av.get("pounceSpent").and_then(Value::as_bool) == Some(true) {
                a.pounce_used_round = state.round;
            }
            if av.get("rotResc").and_then(Value::as_bool) == Some(true)
                || av.get("rotRescR").and_then(Value::as_u64) == Some(state.round as u64)
            {
                a.rot_rescued_round = state.round;
            }
            if av.get("hasEnG").and_then(|x| x.as_bool()).unwrap_or(false) { a.perks2 |= PERK2_EN_GARDE; }
            // New clients send the granted status separately from a permanent Rebuke perk.
            a.en_garde_rebuke = av.get("egReb").and_then(Value::as_bool).unwrap_or_else(||
                a.is_turn_done != 0 && a.is_2h() && a.perks2 & PERK2_EN_GARDE != 0
                && a.flags2 & FL2_HAS_SWORD_WEP != 0 && (a.fat_max - a.fat >= 15 || a.sm_stance == 3));
            if let Some(hstr) = av.get("hstR").and_then(|x| x.as_i64()) {
                if hstr > 0 {
                    a.effects |= EFF_HOLD_STEADY;
                    a.hold_steady_turns = hstr.clamp(1, 10) as i8;
                }
            } else if av.get("isHoldS").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects |= EFF_HOLD_STEADY;
                a.hold_steady_turns = a.hold_steady_turns.max(2);
            }
            if av.get("gBone").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects |= EFF_GRAFT_BONE;
                a.bone_arm_pool = av.get("gBoneP").and_then(|x| x.as_i64()).unwrap_or(60).max(0) as i16;
                a.bone_thorns = if a.bone_arm_pool > 0 {
                    av.get("gBoneT").and_then(|x| x.as_i64()).unwrap_or(15).max(0) as i16
                } else {
                    0
                };
            }
            if av.get("gTend").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_GRAFT_TENDON; }
            if av.get("livBond").and_then(|x| x.as_bool()).unwrap_or(false) { a.effects |= EFF_PALE_LIVING_BOND; }
            a.will = match av.get("will").and_then(|x| x.as_i64()) {
                Some(w) => w.clamp(0, 300) as i16,
                None => (a.brav - 20).max(0),
            };
            a.possessed_turns = av.get("posT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.possessed_turns > 0 {
                a.effects |= EFF_POSSESSED;
                a.possess_will = av.get("posW").and_then(|x| x.as_i64()).unwrap_or(0) as i16;
            }
            a.infusion_turns = av.get("infT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.infusion_turns > 0 { a.effects |= EFF_INFUSED; }
            a.curse_turns = av.get("curT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.curse_turns > 0 {
                a.effects |= EFF_CURSED;
                a.curse_decay = av.get("curD").and_then(|x| x.as_i64()).unwrap_or(10).clamp(0, 100) as i8;
            }
            a.prey_turns = av.get("preyT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.prey_turns > 0 { a.effects |= EFF_PALE_PREY; }
            a.knee_arrow_turns = av.get("kneeT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.knee_arrow_turns > 0 { a.effects |= EFF_KNEE_ARROW; }
            a.daze_turns = av.get("dazeT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.daze_turns > 0 { a.effects |= EFF_DAZED; }
            a.stagger_turns = av.get("stagT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            a.tier_last_next = a.stagger_turns > 0 && av["stagEndNext"].as_bool() == Some(true);
            if a.stagger_turns > 0 { a.effects |= EFF_STAGGERED; }
            a.max_foes = av.get("maxFoe").and_then(|x| x.as_i64()).unwrap_or(1).clamp(1, 6) as i8;
            a.no_zoc = av.get("noZoc").is_some();
            a.undead_poison_turns = av.get("uPoisT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.undead_poison_turns > 0 { a.effects |= EFF_UNDEAD_POISON; }
            a.corpse_poison_turns = av.get("cPoisT").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
            if a.corpse_poison_turns > 0 { a.effects2 |= EFF2_PALE_CORPSE_POISON; }
            if let Some(gp) = av.get("gPoisT").and_then(|x| x.as_i64()) {
                a.poison_turns = gp.clamp(0, 20) as i8;
                if a.poison_turns > 0 { a.effects |= EFF_POISONED; }
            } else if av.get("sPoisT").is_none() {
                a.poison_turns = av.get("poisT").and_then(|x| x.as_i64()).unwrap_or(0).clamp(0, 20) as i8;
                if a.poison_turns > 0 { a.effects |= EFF_POISONED; }
            }
            if let Some(sp) = av.get("sPoisT").and_then(|x| x.as_i64()) {
                if sp > 0 {
                    a.spider_poison_turns = sp.clamp(1, 20) as i8;
                    a.spider_poison_stacks = av.get("sPoisSt").and_then(|x| x.as_u64()).unwrap_or(1).clamp(1, 8) as u8;
                    a.effects2 |= EFF2_SPIDER_POISON;
                }
            }
            if av.get("sPoisTick").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                a.spider_poison_ticked_round = state.round.max(1);
            }
            if let Some(rem) = av.get("sPoisRemSt").and_then(|x| x.as_u64()) {
                a.spider_poison_unticked = rem.min(8) as u8;
            }

            a.parse_pale_combat(av, false);
            if av.get("hasKingF").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false)
                || av
                    .get("perks")
                    .and_then(Value::as_array)
                    .is_some_and(|arr| arr.iter().any(|p| p.as_str() == Some("perk.rf_kingfisher")))
            {
                a.talents.learn(super::Talent::Kingfisher);
                if av.get("kfSpent").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                    a.kingfisher_trapped_uid = -2;
                }
            }

            if let Some(aw) = av.get("armWt").and_then(|x| x.as_i64()) {
                a.armor_weight = aw.clamp(0, 200) as i16;
            }
            if let Some(fos) = av
                .get("fatOnSk")
                .or_else(|| av.get("fatAdd"))
                .or_else(|| av.get("skillFatAdd"))
                .and_then(|x| x.as_i64())
            {
                a.skill_fat_add = fos.clamp(-40, 40) as i8;
                a.slot_fat_add = [a.skill_fat_add; MAX_SKILL_SLOTS];
            }
            if av["mt"].is_object() {
                let mt = &av["mt"];
                a.mount = MountState::from_json(mt);
                let tile = |k: &str| match (mt[k][0].as_i64(), mt[k][1].as_i64()) {
                    (Some(x), Some(y)) if x >= 0 && y >= 0 && x < width as i64 && y < height as i64 => (x * height as i64 + y) as i16,
                    _ => -1,
                };
                a.mount.start_tile = tile("st");
                a.mount.own_tile = tile("ot");
            }
            let mt_giant_sz: Option<u8> = if a.mount.riding && a.mount.family.is_flying_family() {
                Some(a.mount.effective_size_value())
            } else {
                None
            };
            let cls_low = av["cls"]
                .as_str()
                .or_else(|| av["class"].as_str())
                .unwrap_or("")
                .to_ascii_lowercase();
            let role = av["fh"]["key"].as_str().unwrap_or(&cls_low);
            a.weaken_duelist = matches!(role, "desert_devil" | "swordmaster" | "executioner");
            let infer_rsw = |act: &FlatActor, cls_low: &str| -> i32 {
                if matches!(act.mount.rider, RiderKind::Ghost | RiderKind::Spectral)
                    || (act.effects & EFF_GHOST_RACIAL) != 0
                {
                    0
                } else if act.talents.has(super::Talent::FleshGolem)
                    || cls_low.contains("flesh_golem")
                    || cls_low.contains("colossus")
                {
                    6
                } else if cls_low.contains("orc")
                    || act.talents.has(super::Talent::Draugr)
                    || cls_low.contains("draugr")
                    || cls_low.contains("bloated")
                    || cls_low.contains("dread_corpse")
                {
                    5
                } else if (act.flags & (FL_IS_GOBLIN | FL_SKELETON | FL_LICH)) != 0
                    || cls_low.contains("goblin")
                    || cls_low.contains("skeleton")
                    || cls_low.contains("mummy")
                    || cls_low.contains("pale_lich")
                    || act.talents.has(super::Talent::LichWard)
                {
                    3
                } else {
                    4
                }
            };
            if av["fl"].is_object() {
                let fl = &av["fl"];
                a.flight = FlightState::from_json(fl);
                if fl.get("rsw").is_none() && !a.flight.is_solo() {
                    a.flight.rider_self_weight = infer_rsw(&a, &cls_low);
                }
                if let Some(msz) = mt_giant_sz {
                    if fl.get("sz").is_none() {
                        a.flight.size_value = msz;
                    }
                    if a.flight.size_value >= 9 {
                        a.flight.flags |= FL_FLIGHT_GIANT_NET_IMM;
                    }
                }
                if a.mount.riding && a.flight.can_fly() && !a.flight.is_solo() {
                    if let Some(ff) = fl.get("ffat").and_then(Value::as_i64) {
                        a.mount.fat = ff.clamp(0, 999) as i16;
                    }
                    if let Some(ffm) = fl.get("ffmax").and_then(Value::as_i64) {
                        a.mount.fat_max = ffm.clamp(1, 999) as i16;
                        a.mount.fat = a.mount.fat.min(a.mount.fat_max);
                    }
                    if a.mount.breed == crate::state::MountBreed::BoneDragon {
                        a.mount.tier = a.mount.tier.max(5);
                        a.mount.undead = true;
                        a.mount.skeletal_piercing = true;
                        a.mount.no_daze = true;
                        a.mount.keep_ap = true;
                        a.flight.flags |= FL_FLIGHT_GIANT_NET_IMM
                            | FL_FLIGHT_BONE_DRAGON_BREATH
                            | FL_FLIGHT_CAN_WING_BUFFET;
                        if fl.get("sz").is_none() {
                            a.flight.size_value = 11;
                        }
                        if fl.get("dvm").is_none() {
                            a.flight.dive_mult_pct = 120;
                        }
                        if fl.get("grm").is_none() {
                            a.flight.ground_ram_pct = 65;
                        }
                    } else {
                        if fl.get("dvm").is_none() && a.mount.family.is_flying_family() {
                            a.flight.dive_mult_pct = a.mount.family.default_dive_ram_pct();
                        }
                        if fl.get("grm").is_none() && a.mount.family.is_flying_family() {
                            a.flight.ground_ram_pct = a.mount.family.default_ground_ram_pct();
                        }
                    }
                    let sad_w = if a.mount.saddle > 0 { i32::from(a.mount.saddle_weight.max(0)) } else { 0 };
                    let w = i32::from(a.flight.size_value)
                        + a.flight.rider_self_weight.max(0)
                        + mount_floor((i32::from(a.mount.load.max(0)) + sad_w) as f32 * 0.15);
                    a.flight.root_hover_w = w.clamp(0, 200) as i16;
                } else if a.flight.is_solo() {
                    a.flight.root_hover_w = i16::from(a.flight.body_weight);
                    if let Some(ff) = fl.get("ffat").and_then(Value::as_i64) {
                        a.fat = ff.clamp(0, 999) as i16;
                    }
                    if let Some(ffm) = fl.get("ffmax").and_then(Value::as_i64) {
                        a.fat_max = ffm.clamp(1, 999) as i16;
                        a.fat = a.fat.min(a.fat_max);
                    }
                }
            } else if a.mount.riding && a.mount.family.is_flying_family() {
                a.flight.flags |= FL_FLIGHT_CAN_FLY;
                if a.mount.breed == crate::state::MountBreed::BoneDragon {
                    a.mount.tier = a.mount.tier.max(5);
                    a.mount.undead = true;
                    a.mount.skeletal_piercing = true;
                    a.mount.no_daze = true;
                    a.mount.keep_ap = true;
                    a.flight.dive_mult_pct = 120;
                    a.flight.ground_ram_pct = 65;
                    a.flight.flags |= FL_FLIGHT_GIANT_NET_IMM
                        | FL_FLIGHT_BONE_DRAGON_BREATH
                        | FL_FLIGHT_CAN_WING_BUFFET;
                } else {
                    a.flight.dive_mult_pct = a.mount.family.default_dive_ram_pct();
                    a.flight.ground_ram_pct = a.mount.family.default_ground_ram_pct();
                }
                a.flight.rider_self_weight = infer_rsw(&a, &cls_low);
                if let Some(msz) = mt_giant_sz {
                    a.flight.size_value = msz;
                    let sad_w = if a.mount.saddle > 0 { i32::from(a.mount.saddle_weight.max(0)) } else { 0 };
                    let w = i32::from(msz)
                        + a.flight.rider_self_weight.max(0)
                        + mount_floor((i32::from(a.mount.load.max(0)) + sad_w) as f32 * 0.15);
                    a.flight.body_weight = w.clamp(1, 60) as u8;
                    a.flight.root_hover_w = w.clamp(0, 200) as i16;
                    if msz >= 9 {
                        a.flight.flags |= FL_FLIGHT_GIANT_NET_IMM;
                    }
                }
            }
            // Preserve an explicit zero (pure spirit) in live snapshots.
            a.mass = av.get("mass").and_then(Value::as_i64)
                .unwrap_or(if a.mount.riding { 95 } else { 40 }).clamp(0, i16::MAX.into()) as i16;
            a.alternate_mass = av.get("footMass").and_then(Value::as_i64)
                .unwrap_or(if a.mount.riding { 40 } else { 95 }).clamp(0, i16::MAX.into()) as i16;
            if a.flight.can_fly() {
                if a.mount.family == crate::state::MountFamily::GiantBat
                    || (a.flight.is_solo() && cls_low.ends_with("vampiric_bat"))
                {
                    a.flight.flags |= super::flight::FL_FLIGHT_GIANT_BAT;
                }
                a.flight.dive_mult_pct = a.flight.stance_dive_pct();
                // Only Cloud Step on a Pegasus overrides the normal grounded charge stance.
                a.flight.ground_ram_pct = a.flight.stance_ground_pct(a.mount.family == crate::state::MountFamily::Pegasus);
            }
            if a.mount.riding && a.flight.can_fly() && !a.flight.is_solo() && a.effects & EFF_GHOST_RACIAL == 0 {
                if i32::from(a.mount.dur) * 100 <= i32::from(a.mount.dur_max.max(1)) * i32::from(a.flight.wing_pct) {
                    a.flight.flags |= FL_FLIGHT_WING_INJ;
                }
            } else if a.flight.is_solo() && a.effects & EFF_GHOST_RACIAL == 0 {
                if i32::from(a.hp) * 100 <= i32::from(a.hp_max.max(1)) * 30 {
                    a.flight.flags |= FL_FLIGHT_WING_INJ;
                }
            }
            a.flight.shriek_turns = av["batSh"].as_u64().unwrap_or(0).min(2) as u8;
            a.hide = Hide::from_code(av["rcR"].as_u64().unwrap_or(0));
            if let Some(fire) = av["fireM"].as_f64() {
                a.recv_fire = fire as f32;
            }
            a.mental_brav = av["brvM"].as_f64().unwrap_or(0.0).clamp(-999.0, 999.0).round() as i16;
            let mut actor_skill_map = LiveActorSkillMap::default();
            if let Some(sk_slots) = av.get("skSlots").and_then(|x| x.as_array()) {
                let priced = (a.side != 0 && ext_id != root_id_match).then(|| without_price_locks(sk_slots, &av["skWep"])).flatten();
                a.parse_live_skill_slots_with_map(priced.as_deref().unwrap_or(sk_slots), &mut actor_skill_map);
                let raw_cmb = a.root_combo_disc_mask;
                let raw_ot = a.root_offhand_train_disc_mask;
                let mut remapped_cmb = 0u32;
                let mut remapped_ot = 0u32;
                let bap_arr = av.get("skBaseAp").and_then(|x| x.as_array());
                let sw_arr = av.get("skWep").and_then(|x| x.as_array());
                let sfa_arr = av.get("skFatAdd").and_then(|x| x.as_array());
                let sfr_arr = av.get("skFatRaw").and_then(|x| x.as_array());
                let near_arr = av.get("skDist").and_then(|x| x.as_array());
                let n_sl = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
                for idx in 0..n_sl {
                    let ri_i8 = actor_skill_map.raw_row_idx[idx];
                    if ri_i8 < 0 { continue; }
                    let ri = ri_i8 as usize;
                    if let Some(arr) = bap_arr {
                        if let Some(v_ap) = arr.get(ri).and_then(|x| x.as_i64()) {
                            a.slot_base_ap[idx] = v_ap.clamp(-1, 12) as i8;
                        }
                    }
                    if let Some(arr) = sw_arr {
                        if let Some(v_w) = arr.get(ri).and_then(|x| x.as_u64()) {
                            a.slot_wep_meta[idx] = (v_w & 0xFF) as u16;
                        }
                    }
                    a.slot_wep_meta[idx] |= match sk_slots.get(ri).and_then(|row| row[0].as_str()) {
                        Some(SLAY_MOUNT_SID) => SWEP_SLAY_MOUNT,
                        Some(LANCE_THRUST_SID) => SWEP_LANCE_THRUST,
                        Some(LANCE_POKE_SID) => SWEP_LANCE_POKE,
                        Some(
                            "actives.ignite_firelance"
                            | "actives.pale_vulture_ember"
                            | "actives.pale_mount_vulture_ember"
                            | "actives.pale_flamewing_breath",
                        ) => SWEP_FLAMES,
                        Some("actives.bash" | "actives.knock_out" | "actives.knock_over" | "actives.crumble" | "actives.golem_bash"
                            | "actives.golem_batter" | "actives.golem_knock_out") => SWEP_TIRING,
                        Some("actives.cudgel" | "actives.strike_down") => SWEP_EXHAUSTING,
                        Some("actives.hammer" | "actives.batter") => SWEP_MIN_TEN,
                        Some("actives.ghastly_touch" | "actives.ph_champ_ghastly_touch" | "actives.pale_ghost_touch") => SWEP_GHASTLY,
                        Some("actives.greater_flesh_golem_attack") => SWEP_STUNS,
                        Some("actives.censer_strike") => SWEP_CENSER,
                        _ => 0,
                    };
                    let sid = sk_slots.get(ri).and_then(|row| row[0].as_str()).unwrap_or("");
                    if matches!(
                        sid,
                        "actives.orc_shaman_skull_crack"
                            | "actives.orc_shaman_totem_gaze"
                            | "actives.orc_shaman_ere_we_go"
                            | "actives.pale_orc_skull_crush"
                            | "actives.pale_orc_totem_gaze"
                            | "actives.pale_crusader_holy_smite"
                            | "actives.pale_crusader_holy_smite_skill"
                            | "actives.pale_crusader_sanctify"
                            | "actives.pale_crusader_sanctify_skill"
                            | "actives.pale_crusader_indictment"
                            | "actives.pale_crusader_indictment_skill"
                            | "actives.pale_crusader_redemption"
                            | "actives.pale_crusader_redemption_skill"
                            | "actives.pale_soul_strike"
                            | "actives.pale_corpse_shot"
                            | "actives.pale_corpse_hurl"
                            | "actives.pale_ghost_touch"
                            | "actives.ghastly_touch"
                            | "actives.ph_champ_ghastly_touch"
                            | "actives.pale_bat_shriek"
                            | "actives.pale_bat_blood_shriek"
                            | "actives.pale_mount_bat_shriek"
                            | "actives.pale_frost_raven_cry"
                            | "actives.pale_crow_blind"
                            | "actives.pale_barrow_crows_blind"
                            | "actives.pale_mount_bone_dragon_breath"
                    ) {
                        a.slot_dmg_meta[idx] =
                            (a.slot_dmg_meta[idx] & !(SDMG_CUTTING | SDMG_BLUNT | SDMG_PIERCING)) | SDMG_KNOWN;
                    }
                    if sid.starts_with("actives.golem_") || sid.contains("flesh_golem_attack") {
                        a.talents.learn(super::Talent::FleshGolem);
                    }
                    match sid {
                        "actives.slash_lightning" => a.talents.learn(super::Talent::Lightning),
                        "actives.sling_heavy_stone" => a.talents.learn(super::Talent::HeavyStone),
                        "actives.ph_champ_ghastly_touch" | "actives.ph_champ_horrific_scream" => a.talents.learn(super::Talent::GhostChampion),
                        _ => {}
                    }
                    if let Some(near) = near_arr.and_then(|arr| arr.get(ri)).and_then(|x| x.as_i64()) {
                        a.slot_dist[idx] = near.clamp(-128, 100) as i8;
                    }
                    if let Some(arr) = sfa_arr {
                        if let Some(v_fa) = arr.get(ri).and_then(|x| x.as_i64()) {
                            a.slot_fat_add[idx] = v_fa.clamp(-40, 40) as i8;
                        }
                    }
                    if let Some(arr) = sfr_arr {
                        if let Some(v_fr) = arr.get(ri).and_then(|x| x.as_f64()) {
                            if v_fr >= 0.0 && v_fr.is_finite() {
                                a.slot_fat_raw[idx] = v_fr.clamp(0.0, 300.0) as f32;
                            }
                        }
                    }
                    if ri < 24 {
                        if (raw_cmb & (1u32 << ri)) != 0 {
                            remapped_cmb |= 1u32 << idx;
                        }
                        if (raw_ot & (1u32 << ri)) != 0 {
                            remapped_ot |= 1u32 << idx;
                        }
                    }
                }
                if raw_cmb != 0 {
                    a.root_combo_disc_mask = remapped_cmb;
                }
                if raw_ot != 0 {
                    a.root_offhand_train_disc_mask = remapped_ot;
                }
                a.load_lance(av);
                actor_skill_map.root_lance = a.lance.held;
                actor_skill_map.spare_primary = match av["sprClass"].as_str() {
                    Some("arming_sword" | "noble_sword" | "shortsword" | "falchion" | "scimitar") => "actives.slash",
                    Some("hand_axe") => "actives.chop",
                    Some("military_pick" | "warhammer") => "actives.hammer",
                    Some("boar_spear" | "militia_spear" | "fighting_spear") => "actives.thrust",
                    // Older boards quote only a weapon family and an attack profile. Avoid using
                    // the old lance ID after a swap. Other ambiguous items remain unidentified.
                    None if a.spare.known && a.spare.types == 16 && !a.spare.two_handed
                        && a.spare.skills[0].max_r == 1 && a.spare.skills[0].hit == 5
                        && a.spare.skills[0].ap == 4 => "actives.slash",
                    _ => "",
                };
                // Gen 88 Round 6 (live unleash bug): If live `skSlots` are present, strip stale `FL2_HAS_UNLEASH_PET`
                // / `SK_UNLEASH_LICH` whenever no usable `unleash_*` skill was actually reported by the game!
                let has_usable_pet_slot = a
                    .find_skill_slot(SSID_UNLEASH_PET)
                    .map_or(false, |s| (s.flags & SSLOT_FL_USABLE) != 0);
                if !has_usable_pet_slot {
                    a.flags2 &= !FL2_HAS_UNLEASH_PET;
                }
                if a.is_chief() {
                    let has_usable_lich_row = actor_skill_map
                        .raw_rows
                        .iter()
                        .any(|(sid, _, _, fl)| sid == "actives.unleash_companion" && (*fl & SSLOT_FL_USABLE) != 0);
                    if !has_usable_lich_row {
                        a.skills &= !SK_UNLEASH_LICH;
                    }
                }
                if (av.get("noWep").and_then(|x| x.as_bool()).unwrap_or(false)
                    && !a.has_skill_slot(SSID_PRIMARY_MELEE))
                    || ((a.flags2 & FL2_LIVE_SKILLS) != 0
                        && !a.is_ranged()
                        && a.primary_attack_slot_idx().is_none())
                {
                    a.skills &= !SK_PRIMARY_MELEE;
                }
                if (a.perks2 & PERK2_OPPORTUNIST) != 0 && (a.flags & FL_IS_THROW) != 0 {
                    if a.opp_primed != 0 {
                        a.root_opp_state = 2;
                        if a.pri_ap < 4 { a.pri_ap = 4; }
                    } else if a.opp_attacks_rem > 0 && a.opp_turns_rem > 0 {
                        a.root_opp_state = 1;
                        if a.pri_ap <= 2 { a.pri_ap = (a.pri_ap * 2).max(4); }
                    }
                }
                if (a.effects & EFF_TAKE_AIM) != 0 {
                    for si in 0..(a.n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
                        if a.skill_slots[si].ssid == SSID_FIRE_HANDGONNE && a.skill_slots[si].max_r >= 3 {
                            a.skill_slots[si].max_r -= 1;
                        }
                    }
                }
            }
            // Parse Crusader Wrath after `skSlots` so legacy payloads lacking `crWrath` can inspect `SSLOT_FL_USABLE`.
            if let Some(w) = av.get("crWrath").and_then(Value::as_u64) {
                a.holy_wrath_max = av["crWrathM"].as_u64().map_or(3, |m| m.min(9) as u8);
                a.holy_wrath = w.min(a.holy_wrath_max.into()) as u8;
                a.wrath_root = a.holy_wrath;
                a.wrath_armor = av["crWrathS"][0].as_f64().unwrap_or(0.08) as f32;
                a.wrath_init = av["crWrathS"][1].as_f64().unwrap_or(4.0) as f32;
                a.holy_wrath_known = true;
            } else if let Some(sm_slot) = a.find_skill_slot(SSID_CRUS_HOLY_SMITE) {
                a.holy_wrath = if (sm_slot.flags & SSLOT_FL_USABLE) != 0 { 2 } else { 0 };
                a.holy_wrath_known = false;
            }
            // Gen 88 Round 6.2: Populate differentiated living & undead pet spawn profile (`petStats` / `petType` / skill ID fallback).
            let pet_type_kind = av
                .get("petType")
                .and_then(|x| x.as_str())
                .map(PetTemplateKind::from_tag_or_skill)
                .unwrap_or(PetTemplateKind::None);
            if let Some(ps) = av.get("petStats").and_then(|x| x.as_array()) {
                if ps.len() >= 14 {
                    let g = |idx: usize, def: i64| -> i64 {
                        ps.get(idx).and_then(|x| x.as_i64()).unwrap_or(def)
                    };
                    let kind = if pet_type_kind != PetTemplateKind::None {
                        pet_type_kind
                    } else {
                        PetTemplateKind::Wardog
                    };
                    let base_p = PetSpawnProfile::from_kind(kind);
                    let hp_max = g(1, i64::from(base_p.hp_max.max(1))).clamp(1, 5000) as i16;
                    let hp = g(0, i64::from(hp_max)).clamp(1, i64::from(hp_max)) as i16;
                    let mut b_arm = g(2, i64::from(base_p.body_arm)).clamp(0, 3000) as i16;
                    let mut h_arm = g(3, i64::from(base_p.head_arm)).clamp(0, 3000) as i16;
                    let mut ap_max = g(4, i64::from(base_p.ap_max.max(4))).clamp(4, 20) as i8;
                    let mut fat_max = g(5, i64::from(base_p.fat_max.max(40))).clamp(40, 600) as i16;
                    let msk = g(6, i64::from(base_p.msk)).clamp(20, 150) as i16;
                    let (rsk, mdef, rdef, mut init, brav, mut d_min, mut d_max, mut pri_ap, mut pri_fat, max_r, sh_mdef, pflags) =
                        if ps.len() >= 19 {
                            let rsk_v = g(7, i64::from(base_p.rsk)).clamp(0, 150) as i16;
                            let mdef_v = g(8, i64::from(base_p.mdef)).clamp(-20, 120) as i16;
                            let rdef_v = g(9, i64::from(base_p.rdef)).clamp(-20, 999) as i16;
                            let init_v = g(10, i64::from(base_p.init)).clamp(10, 300) as i16;
                            let brav_v = g(11, i64::from(base_p.brav)).clamp(10, 300) as i16;
                            let dmin_v = g(12, i64::from(base_p.dmg_min)).clamp(5, 300) as i16;
                            let dmax_v = g(13, i64::from(base_p.dmg_max)).clamp(i64::from(dmin_v), 400) as i16;
                            let pap_v = g(14, i64::from(base_p.pri_ap)).clamp(2, 9) as i8;
                            let pfat_v = g(15, i64::from(base_p.pri_fat)).clamp(0, 40) as i8;
                            let mr_v = g(16, i64::from(base_p.pri_max_r)).clamp(1, 9) as i8;
                            let sh_v = g(17, i64::from(base_p.sh_mdef)).clamp(0, 60) as i8;
                            let pf_v = (g(18, i64::from(base_p.pflags)) as i32) as u32;
                            (rsk_v, mdef_v, rdef_v, init_v, brav_v, dmin_v, dmax_v, pap_v, pfat_v, mr_v, sh_v, pf_v)
                        } else {
                            // 14-int compact layout: [hp, hpMax, bArm, hArm, ap, fatMax, msk, mdef, rdef, init, brav, dMin, dMax, pFlags]
                            let mdef_v = g(7, i64::from(base_p.mdef)).clamp(-20, 120) as i16;
                            let rdef_v = g(8, i64::from(base_p.rdef)).clamp(-20, 999) as i16;
                            let init_v = g(9, i64::from(base_p.init)).clamp(10, 300) as i16;
                            let brav_v = g(10, i64::from(base_p.brav)).clamp(10, 300) as i16;
                            let dmin_v = g(11, i64::from(base_p.dmg_min)).clamp(5, 300) as i16;
                            let dmax_v = g(12, i64::from(base_p.dmg_max)).clamp(i64::from(dmin_v), 400) as i16;
                            let pf_v = (g(13, i64::from(base_p.pflags)) as i32) as u32;
                            (
                                base_p.rsk,
                                mdef_v,
                                rdef_v,
                                init_v,
                                brav_v,
                                dmin_v,
                                dmax_v,
                                base_p.pri_ap.max(3),
                                base_p.pri_fat,
                                base_p.pri_max_r.max(1),
                                base_p.sh_mdef,
                                pf_v,
                            )
                        };
                    let fat_rec = if ps.len() >= 20 {
                        let raw_fr = g(19, 0);
                        if raw_fr > 0 {
                            raw_fr.clamp(5, 60) as i8
                        } else {
                            base_p.fat_rec.max(5)
                        }
                    } else {
                        base_p.fat_rec.max(5)
                    };
                    // #115: Normalize legacy pre-fix `petStats` payloads for Warhound/Wardog/Warwolf
                    // (bite is 5 AP / 10 Fat; heavy dog armor >=70 applies -15 stamina/init penalty)
                    // and Direwolf/Dreadwolf (natural [30, 30] armor, werewolf_bite 4 AP / 6 Fat).
                    // Unarmored Warhound/Wardog (`b_arm == 0`) keep 0 armor & unpenalized stamina/init.
                    let is_undead_pet = (pflags & crate::state::PFLAG_UNDEAD) != 0;
                    if !is_undead_pet {
                        if matches!(
                            kind,
                            PetTemplateKind::Wardog
                                | PetTemplateKind::ArmoredWardog
                                | PetTemplateKind::HeavyWardog
                                | PetTemplateKind::Warhound
                                | PetTemplateKind::ArmoredWarhound
                                | PetTemplateKind::HeavyWarhound
                                | PetTemplateKind::Warwolf
                        ) {
                            if pri_ap == 3 && pri_fat == 6 {
                                pri_ap = 5;
                                pri_fat = 10;
                            }
                            if ps.len() < 21 && b_arm >= 70 && fat_max == 140 && init == 110 {
                                fat_max = 125;
                                init = 95;
                            }
                        } else if kind == PetTemplateKind::Direwolf {
                            if b_arm == 0 && h_arm == 0 {
                                b_arm = 30;
                                h_arm = 30;
                            }
                            if pri_ap == 4 && pri_fat == 8 {
                                pri_fat = 6;
                            }
                        }
                    } else if matches!(kind, PetTemplateKind::UndeadWardog | PetTemplateKind::UndeadWarhound)
                        && ap_max == 9
                        && pri_ap == 4
                        && d_min == 30
                        && d_max == 45
                    {
                        if kind == PetTemplateKind::UndeadWardog {
                            ap_max = 12;
                            pri_ap = 5;
                            pri_fat = 10;
                            d_min = 20;
                            d_max = 35;
                        } else {
                            ap_max = 11;
                            pri_ap = 5;
                            pri_fat = 10;
                            d_min = 25;
                            d_max = 40;
                        }
                    }
                    let mut pflags2 = if ps.len() >= 21 { (g(20, 0) as i32) as u32 } else { 0 };
                    let mut fat_rec_v = fat_rec;
                    // V2.9 (f607fc2): Synchronize un-deployed Pale Barrow Guard / Medium Skeleton / Lich King fatigue rule.
                    let is_pale_skel_pet = (pflags & crate::state::PFLAG_LICH) != 0
                        || kind == PetTemplateKind::UndeadLichGuard
                        || (pflags2 & crate::state::PFLAG2_USES_FATIGUE) != 0
                        || (matches!(
                            kind,
                            PetTemplateKind::UndeadSkeletonLight | PetTemplateKind::UndeadSkeletonMedium
                        ) && (a.is_pale_chief() || a.is_pale_necro_handler()));
                    if is_pale_skel_pet {
                        pflags2 |= crate::state::PFLAG2_USES_FATIGUE;
                        fat_rec_v = fat_rec_v.max(15);
                    }
                    a.pet_profile = PetSpawnProfile {
                        kind,
                        hp,
                        hp_max,
                        body_arm: b_arm,
                        head_arm: h_arm,
                        ap_max,
                        fat_max,
                        msk,
                        rsk,
                        mdef,
                        rdef,
                        init,
                        brav,
                        dmg_min: d_min,
                        dmg_max: d_max,
                        pri_ap,
                        pri_fat,
                        pri_max_r: max_r,
                        sh_mdef,
                        pflags,
                        pflags2,
                        fat_rec: fat_rec_v,
                    };
                }
            }
            if !a.pet_profile.is_present() {
                let mut fallback_kind = pet_type_kind;
                if fallback_kind == PetTemplateKind::None {
                    if let Some(si) = a.find_skill_slot_idx(SSID_UNLEASH_PET) {
                        if let Some(sid) = actor_skill_map.slot_sids.get(si).filter(|s| !s.is_empty()) {
                            let k_sid = PetTemplateKind::from_tag_or_skill(sid);
                            if k_sid != PetTemplateKind::None {
                                fallback_kind = k_sid;
                            }
                        }
                    }
                }
                if fallback_kind == PetTemplateKind::None && a.is_chief() && (a.skills & SK_UNLEASH_LICH) != 0 {
                    fallback_kind = PetTemplateKind::UndeadLichGuard;
                } else if fallback_kind == PetTemplateKind::Wardog
                    && a.is_chief()
                    && (a.skills & SK_UNLEASH_LICH) != 0
                    && pet_type_kind == PetTemplateKind::None
                {
                    // Legacy chief payload sending `actives.unleash_companion` without `petType` / `petStats`.
                    fallback_kind = PetTemplateKind::UndeadLichGuard;
                } else if fallback_kind == PetTemplateKind::None && (a.flags2 & FL2_HAS_UNLEASH_PET) != 0 {
                    fallback_kind = PetTemplateKind::Wardog;
                }
                if fallback_kind != PetTemplateKind::None {
                    a.pet_profile = PetSpawnProfile::from_kind_and_owner(fallback_kind, &a);
                }
            }
            // Gen 88 (#63): Only fall back to base `TAC_MON_TAIL_SLAM` from legacy `canTail` when `skSlots` supplied no variant.
            if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_ANY) == 0
                && av.get("canTail").and_then(|x| x.as_bool()).unwrap_or(false)
            {
                a.tac_abil_mask |= TAC_MON_TAIL_SLAM;
            }
            if let Some(dr) = av.get("discRem").and_then(|x| x.as_u64()) {
                a.discerning_uses_left = dr.min(10) as u8;
            }
            if let Some(sbh) = av.get("sbHealC").and_then(|x| x.as_u64()) {
                a.sb_heal_charges = sbh.min(10) as u8;
            }
            // Gen 89 Block 0 (#125, #126): Parse `mod_undead_curse` state BEFORE dynamic_ap_max & unbake_live_actor_stats
            // so `EFF2_UC_DEATHLESS` and `EFF2_UC_FUNERAL_SHROUDS` participate in AP/Move/Initiative unbaking.
            a.uc_dread_baked = av.get("ucDread").and_then(Value::as_bool).unwrap_or(false);
            a.miasma_mult = av.get("miasmaMult").and_then(Value::as_f64).unwrap_or(1.0).max(0.0) as f32;
            if av.get("ucDL").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_UC_DEATHLESS;
                a.uc_attacked_this_turn = u8::from(av.get("ucAtk").and_then(Value::as_bool).unwrap_or(false));
                a.flags |= FL_UNDEAD | FL_IMM_BLEED;
                a.perks2 |= PERK2_IMM_POISON;
                a.morale = MORALE_IGNORE;
                a.undead_fatigue_rule = 1;
                a.skills &= !SK_RECOVER;
                a.hp_max = a.fat_max;
                if a.hp > 0 {
                    a.hp = (a.fat_max - a.fat).max(1);
                }
            }
            if let Some(uf) = av.get("ucForm").and_then(|x| x.as_u64()) {
                a.uc_form = uf.min(3) as u8;
            }
            if let Some(sh) = av.get("ucSh").and_then(|x| x.as_array()) {
                if sh.len() >= 2 {
                    a.uc_mummy_shell = [
                        sh[0].as_i64().unwrap_or(0).clamp(0, 1000) as i16,
                        sh[1].as_i64().unwrap_or(0).clamp(0, 1000) as i16,
                    ];
                }
            }
            if let Some(rc) = av.get("ucRise").and_then(|x| x.as_u64()) {
                a.uc_rise_charges = rc.min(10) as u8;
            }
            if av.get("ucPile").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_UC_BONE_PILE;
            }
            if let Some(sc) = av.get("ucSoul").and_then(|x| x.as_u64()) {
                a.uc_soul_charges = sc.min(3) as u8;
            }
            if let Some(pks) = av.get("ucPks").and_then(|x| x.as_u64()) {
                a.uc_perks = (pks & 0xFFFF) as u16;
                state.has_uc_dread |= a.uc_perks & UCPERK_HORRIFYING_PRESENCE != 0;
            }
            if let Some(cl) = av.get("ucCL").and_then(|x| x.as_u64()) {
                match cl {
                    1 => a.effects2 |= EFF2_UC_CONSUME_PENDING,
                    2 => a.effects2 |= EFF2_UC_CONSUME_PRIMED,
                    _ => {}
                }
            }
            if av.get("ucFS").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_UC_FUNERAL_SHROUDS;
            }
            if let Some(mn) = av.get("ucMin").and_then(|x| x.as_array()) {
                if mn.len() >= 2 {
                    a.uc_limit_known = true;
                        a.uc_minion_cnt = mn[0].as_u64().unwrap_or(0).min(16) as u8;
                    a.uc_minion_cap = mn[1].as_u64().unwrap_or(0).min(16) as u8;
                }
            }
            if av.get("ucEdge").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_UC_ON_THE_EDGE;
            }
            if av.get("ucDecr").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_UC_DECREPITUDE;
            }
            if let Some(ck) = av.get("cultK").and_then(Value::as_u64) {
                a.beast.cult_kind = ck.min(15) as u8;
            }
            if av.get("enlight").and_then(Value::as_bool).unwrap_or(false) {
                a.beast.enlightened = true;
            }
            if av.get("isCultBro").and_then(Value::as_bool).unwrap_or(false) {
                a.beast.is_cultist_bro = true;
            }
            if av.get("noCollarAcc").and_then(Value::as_bool).unwrap_or(false) {
                a.beast.no_collar_acc = true;
            }
            if let Some(sr) = av.get("sacR").and_then(Value::as_array).filter(|arr| arr.len() >= 5) {
                let kind = sr[0].as_i64().unwrap_or(0).clamp(-1, 1) as i8;
                if kind != 0 {
                    a.beast.rite = kind;
                    a.beast.rite_turns = sr[1].as_i64().unwrap_or(1).clamp(1, 99) as u8;
                    a.beast.rite_round = sr[2].as_i64().unwrap_or(0).clamp(0, 255) as u8;
                    a.beast.sac_ap_pen = if kind < 0 { sr[3].as_i64().unwrap_or(0).clamp(0, 9) as u8 } else { 0 };
                    a.beast.sac_vis_pen = if kind < 0 { sr[4].as_i64().unwrap_or(0).clamp(0, 15) as i8 } else { 0 };
                }
            }
            if let Some(cb) = av.get("champBrv").and_then(Value::as_f64) {
                a.champ_brav_baked = (cb as f32).clamp(0.0, 200.0);
            }
            if av.get("druidAuraOn").and_then(Value::as_bool).unwrap_or(false) {
                a.druid_aura_baked = true;
            }
            if let Some(dr) = av.get("davRes").and_then(Value::as_array).filter(|arr| arr.len() >= 3) {
                a.dav_res_src = [
                    dr[0].as_i64().unwrap_or(0).clamp(0, 12) as i16,
                    dr[1].as_i64().unwrap_or(0).clamp(0, 500) as i16,
                    dr[2].as_i64().unwrap_or(0).clamp(0, 200) as i16,
                ];
            }
            if let Some(db) = av.get("davResB").and_then(Value::as_array).filter(|arr| arr.len() >= 2) {
                a.dav_res_applied = [
                    db[0].as_i64().unwrap_or(0).clamp(0, 500) as i16,
                    db[1].as_i64().unwrap_or(0).clamp(0, 200) as i16,
                ];
            }
            let opt_live_ap_max = av.get("apMax").and_then(|x| x.as_i64()).map(|v| v.clamp(2, 30) as i16);
            let has_base_ap_max = if let Some(bam) = av.get("baseApMax").or_else(|| av.get("posBaseAP")).and_then(|x| x.as_i64()) {
                let bam_c = bam.clamp(2, 30) as i16;
                a.ap_max = bam_c;
                if let Some(live_apm) = opt_live_ap_max {
                    // Gen 88 (U1): Guard against legacy/broken clients sending already-modified `cp.ActionPoints`
                    // as `baseApMax` (`baseApMax == apMax` while active dynamic AP modifiers change `dynamic_ap_max()`).
                    if bam_c == live_apm && a.dynamic_ap_max() != live_apm {
                        a.ap_max = live_apm;
                        false
                    } else {
                        true
                    }
                } else {
                    true
                }
            } else {
                false
            };
            let has_live_vis = av.get("vis").is_some();
            let has_base_fat_rec = if let Some(bfr) = av.get("baseFatRec").and_then(|x| x.as_i64()) {
                a.fat_rec = bfr.clamp(0, 80) as i16;
                true
            } else {
                false
            };
            let has_live_reach = av.get("reach").is_some();
            if a.ammo_max < a.ammo {
                a.ammo_max = a.ammo.max(if (a.flags & FL_IS_THROW) != 0 { 5 } else { 0 });
            }
            has_live_reach_arr[uid] = has_live_reach;
            let mut has_live_mvc = false;
            if let Some(mvc) = av.get("mvC").and_then(|x| x.as_array()) {
                if mvc.len() >= 6 {
                    has_live_mvc = true;
                    a.mv_ap = [
                        mvc[0].as_u64().unwrap_or(2).clamp(1, 8) as u8,
                        mvc[2].as_u64().unwrap_or(3).clamp(1, 8) as u8,
                        mvc[4].as_u64().unwrap_or(4).clamp(1, 8) as u8,
                    ];
                    a.mv_fat = [
                        mvc[1].as_u64().unwrap_or(4).clamp(0, 40) as u8,
                        mvc[3].as_u64().unwrap_or(6).clamp(0, 40) as u8,
                        mvc[5].as_u64().unwrap_or(14).clamp(0, 40) as u8,
                    ];
                } else {
                    a.init_default_mv_costs();
                }
            } else {
                a.init_default_mv_costs();
            }
            if let Some(costs) = av.get("mvByType").and_then(|v| v.as_array()) {
                for (dst, pair) in a.mv_by_type.iter_mut().zip(costs.chunks_exact(2)) {
                    if let (Some(ap @ 1..=8), Some(fat @ 0..=40)) = (pair[0].as_u64(), pair[1].as_u64()) {
                        *dst = [ap as u8, fat as u8];
                    }
                }
            }
            a.level_ap_cost = av["lvlAp"].as_i64().map_or(-1, |v| v.clamp(0, 9) as i8);
            a.unhorsed = av["mt"]["unh"].as_bool().unwrap_or(false);
            a.level_fat_cost = av
                .get("lvlFat")
                .and_then(|x| x.as_u64())
                .map_or(4, |v| v.min(20) as u8);
            a.root_necro_fat_sig = a.current_necro_fat_sig();
            a.root_necro_fat_add = a.skill_fat_add;
            // mvC omits FatigueEffectMult. A fixed slot price (e.g. Rotation) and
            // accumulated fatigue can both be positive on fatigue-immune actors.
            if let Some(uf) = av.get("usesFat").and_then(Value::as_bool) {
                a.undead_fatigue_rule = if uf { 1 } else { 2 };
            } else if a.is_undead() && !a.is_pale_ghost() {
                // skFatRaw includes FatigueEffectMult before rounding and flat adjustments.
                // For older packets without that product, retain the legacy shieldwall case.
                let raw = av.get("skFatRaw").and_then(Value::as_array);
                let uses = match raw {
                    Some(costs) => costs.iter().any(|v| v.as_f64().is_some_and(|cost| cost > 0.0)),
                    None => a.fat > 0 && a.find_skill_slot(SSID_SHIELDWALL).is_some_and(|s| s.fat_cost > 0),
                };
                if uses { a.undead_fatigue_rule = 1; }
            }
            if a.is_uc_deathless() || (a.flight.flags & FL_FLIGHT_SOLO) != 0 {
                a.undead_fatigue_rule = 1;
            }
            // If solo flyer sent unbaked grounded baseFatRec via `fl.frec`, restore `a.fat_rec` directly after unbaking.
            let solo_base_frec = av["fl"].get("frec").and_then(Value::as_i64).map(|v| v.clamp(0, 80) as i16);
            // Gen 88 (#20 & U1-U3): centralized unbaking AFTER all perks, effects, turn counters, and skill slots are parsed.
            a.restore_skill_prices();
            a.unbake_live_actor_stats(!has_base_ap_max, has_live_mvc, has_live_vis, !has_base_fat_rec, has_base_fat_rec, has_live_reach);
            if let Some(frec) = solo_base_frec {
                a.fat_rec = frec;
            }
            // Cave bat mount grants natural night vision (immune to night vision & ranged defense penalties).
            if a.mount.riding && a.mount.breed == crate::state::MountBreed::CaveBat && (a.effects & EFF_SPECIAL_NIGHT) != 0 {
                a.effects &= !EFF_SPECIAL_NIGHT;
                if a.night_rdef_restore != 0 {
                    a.add_flat_defense(0, a.night_rdef_restore);
                    a.night_rdef_restore = 0;
                }
            }
            // T3 Raptor (`GoldenEagle` / `BoneEagle`) grants `+1` max range on ranged weapons when not already in live `skSlots`.
            if a.mount.riding
                && a.mount.family == crate::state::MountFamily::Raptor
                && (a.mount.tier >= 3
                    || matches!(
                        a.mount.breed,
                        crate::state::MountBreed::GoldenEagle | crate::state::MountBreed::BoneEagle
                    ))
                && a.is_ranged()
                && (a.flags2 & FL2_LIVE_SKILLS) == 0
            {
                a.pri_max_r = (a.pri_max_r + 1).min(12);
                a.wep_max_r = (a.wep_max_r + 1).min(12);
            }
            // What lasts of the turn order bonus: the first round's own rewards are over when the next one starts.
            a.init_order -= a.order_points();
            if a.exact_init && state.round <= 2 && a.flags & FL_IS_ARMORED_UNHOLD != 0 {
                a.init_order -= 40.0;
            }
            if state.round <= 1 && a.init_order >= 100.0 {
                a.init_order %= 100.0;
            }
            if !a.exact_init {
                a.init_order = 0.0;
            }
            if a.daze_turns > 0 && av["stmM"].is_null() {
                a.stam_mult = 0.75;
            }
            a.stamina = av["stmB"].as_f64().map_or_else(|| (f32::from(a.fat_max) / a.stam_mult).ceil(), |v| v as f32);
            if a.mount.riding {
                a.mount.foot.spearwall |= a.skills & SK_SPEARWALL != 0;
                a.skills &= !(SK_SPEARWALL | SK_PALE_NETHER_STEP);
                a.effects &= !EFF_SPEARWALL;
                a.tac_abil_mask &= !TAC_RF_SPRINT;
            }
            if let Some(stacks) = av["bersR"].as_u64() {
                a.berserk_rage_stacks = stacks.min(200) as u8;
                a.effects |= EFF_BERSERKER_RAGE;
            }
            a.withered_turns = av["withT"].as_i64().unwrap_or(0).clamp(0, 3) as i8;
            a.chilled_turns = av["chlT"].as_i64().unwrap_or(0).clamp(0, 9) as i8;
            if let Some(props) = av["dmgM"].as_array() {
                a.load_damage_properties(props);
            }
            a.fa_stacks = av["faSt"].as_i64().unwrap_or(0).clamp(0, FA_MOST.into()) as i8;
            a.hydrate_default_skill_slots();
            a.load_beast(av, state.round);
            if !has_explicit_bag_bombs && (a.bomb_mask & BOMB_IN_BAG) != 0 {
                let mut infer_bag = 0u8;
                for (bit, ssid) in [
                    (BOMB_FIRE, SSID_BOMB_FIRE),
                    (BOMB_DAZE, SSID_BOMB_DAZE),
                    (BOMB_SMOKE, SSID_BOMB_SMOKE),
                    (BOMB_ACID, SSID_BOMB_ACID),
                    (BOMB_HOLY, SSID_BOMB_HOLY),
                    (BOMB_GRAVE_CHILL, SSID_BOMB_GRAVE_CHILL),
                ] {
                    if (a.bomb_mask & bit) != 0 && a.find_skill_slot(ssid).is_none() {
                        infer_bag |= bit;
                    }
                }
                a.bag_bomb_mask = infer_bag;
            }
            a.init_default_blunt_inj_avail();
            if let Some(bbi) = av.get("bbInj").and_then(|x| x.as_u64()) {
                a.blunt_inj_avail = (bbi & 0xFF) as u8;
            }
            a.init_default_cut_inj_avail();
            if let Some(ci) = av.get("cutInj").and_then(|x| x.as_u64()) {
                a.cut_inj_avail = (ci & 0xFF) as u8;
            }
            a.init_swamp_state(
                state.tile_is_swamp(a.tile),
                av.get("inSwp").and_then(|x| x.as_bool()),
                av.get("immSwp").and_then(|x| x.as_bool()),
            );
            let is_orc = [SSID_CHARGE, SSID_LINE_BREAKER, SSID_WARCRY].into_iter().any(|s| a.has_skill_slot(s)) && a.tac_abil_mask & TAC_SM_TACKLE == 0;
            if av["ai"].is_null() && is_orc {
                a.taste = super::Taste::ORC;
            }
            if a.side == 1 || a.effects2 & EFF2_NON_PLAYER_CTRL != 0 {
                for (ssid, skill) in a.taste.idle_skills() {
                    // The independent mounted strike behavior also handles
                    // footmen facing cavalry, even without a stock behavior.
                    if mounted_field && av["fh"].is_object() && matches!(ssid,SSID_SPLIT_SHIELD|SSID_STUN|SSID_DECAPITATE) {
                        continue;
                    }
                    a.skills &= !skill;
                    for slot in a.skill_slots.iter_mut().filter(|s| s.ssid == ssid) {
                        *slot = SkillSlot::default();
                    }
                }
            }
            if av["burnt"].as_bool() == Some(true) {
                a.burn_out_lance();
            }
            explicit_lw[uid] = av.get("lwAct").and_then(|x| x.as_bool());
            a.load_enemy_contact(av, &state);
            a.load_elements(av, state.round);
            a.load_hand_grants(av);
            a.load_frontier(av, state.round);
            if av["fh"].is_object() {
                // A real zero limit is not a missing field. Keep projections of
                // unarmored actors repair-proof, including bare head or body.
                if av["bArmMax"].as_i64()==Some(0) && a.body_arm==0 {a.body_arm_max=0;}
                if av["hArmMax"].as_i64()==Some(0) && a.head_arm==0 {a.head_arm_max=0;}
                // Passive objectives stay targetable. They do not get a turn
                // from the normal two-AP floor for injured mobile actors.
                if av["apMax"].as_i64()==Some(0) && av["baseApMax"].as_i64().unwrap_or(0)<=0 {
                    a.ap=0; a.ap_max=0; a.is_turn_done=1;
                    if av["fatMax"].as_i64().is_some_and(|v|v<=0) {a.fat=0; a.fat_max=0;}
                    if av["brav"].as_i64()==Some(0) {a.brav=0;}
                    if av["hpMax"].as_i64()==Some(0) && a.hp==0 {
                        a.hp_max=0;
                        a.flags|=FL_NON_COMBATANT;
                    }
                }
            }
            if a.elem.enabled() {
                let key=av["el"]["key"].as_str().unwrap_or("");
                for (i,id) in actor_skill_map.slot_sids.iter().enumerate().take(a.n_skill_slots as usize) {
                    a.elem.skills[i]=super::ChannelRule::for_skill(id,key);
                }
            }
            // Type six can also be a bow or crossbow. Only the single
            // quoted one-handed spare is eligible for a bound live order.
            if a.n_bag_weapons == 1 && a.bag_weapons[0].kind == BAG_WEP_OTHER_MELEE
                && a.bag_weapons[0].flags & (BAG_FL_RANGED | BAG_FL_2H | BAG_FL_BOW | BAG_FL_XBOW) == 0
            {
                actor_skill_map.sidearm_id = av["bagSlots"][0][15].as_i64().filter(|&id| id != -1 && id != 0);
                if actor_skill_map.sidearm_id.is_some() { a.flags |= FL_BAG_1H_MELEE; }
            }
            state.actors[uid] = a;
            state.occ_actor[a.tile as usize] = uid as i16;
            state.n_actors += 1;
            skill_maps.push(actor_skill_map);
        }
        if root_id_match >= 0 {
            if !root_found {
                return Err(format!(
                    "root_actor_missing: rootId={} not found in {} actors",
                    root_id_match, state.n_actors
                ));
            }
        } else if let Some(raw_ruid) = v.get("rootUid").and_then(|x| x.as_i64()) {
            if raw_ruid < 0 || (raw_ruid as usize) >= state.n_actors {
                return Err(format!(
                    "root_uid_out_of_range: rootUid={} n_actors={}",
                    raw_ruid, state.n_actors
                ));
            }
            root_uid = raw_ruid as usize;
        }
        state.finalize_lone_wolf_root_states(&explicit_lw);
        if state.legacy_g82 {
            // Exact ac6a0fd Frozen Gen 82 turn-queue construction for head-to-head blind comparisons
            state.active_uid = -1;
            for j in 0..state.n_actors {
                state.push_tq(j as u16);
            }
        } else {
            state.active_uid = if root_uid < state.n_actors { root_uid as i16 } else { -1 };
            // An active turn bar can end at the root even when a new summon has
            // AP and no turnDone bit. Only trust an explicit empty tail witnessed
            // for this exact live actor and round. Older or incomplete packets
            // still need the Gen 86 initiative fallback.
            let observed_tail = !state.is_mirror && root_id_match >= 0 && root_uid < state.n_actors
                && state.actors[root_uid].side == 0 && state.actors[root_uid].turn_started != 0
                && v.get("tq").and_then(Value::as_array).is_some_and(Vec::is_empty)
                && v.get("tqEmptyAt").and_then(Value::as_array).is_some_and(|stamp| {
                    stamp.len() == 2 && stamp[0].as_i64() == Some(root_id_match)
                        && stamp[1].as_u64() == Some(u64::from(state.round))
                });
            let any_other_pending = (0..state.n_actors).any(|j| {
                if j == root_uid {
                    return false;
                }
                let aj = &state.actors[j];
                aj.alive() && !aj.non_combatant() && aj.is_turn_done == 0
            });
            if let Some(tq_arr) = v.get("tq").and_then(|x| x.as_array()) {
                let mut seen_tq = [false; MAX_ACTORS];
                if root_uid < MAX_ACTORS {
                    seen_tq[root_uid] = true;
                }
                for qv in tq_arr {
                    if let Some(qid) = qv.as_i64() {
                        for j in 0..state.n_actors {
                            if ext_ids[j] == qid {
                                if !seen_tq[j] && state.actors[j].alive() && state.actors[j].is_turn_done == 0 {
                                    seen_tq[j] = true;
                                    state.push_tq(j as u16);
                                }
                                break;
                            }
                        }
                    }
                }
            }
            if !observed_tail && state.tq_head == state.tq_tail && any_other_pending {
                LIVE_TQ_FALLBACK_COUNT.fetch_add(1, Ordering::Relaxed);
                let mut pend: Vec<(u8, f32, i64, usize)> = Vec::with_capacity(state.n_actors);
                for j in 0..state.n_actors {
                    if j == root_uid {
                        continue;
                    }
                    let aj = &state.actors[j];
                    if aj.alive() && !aj.non_combatant() && aj.is_turn_done == 0 {
                        pend.push((aj.wait_spent, aj.effective_initiative(), ext_ids[j], j));
                    }
                }
                pend.sort_by(|x, y| {
                    x.0.cmp(&y.0)
                        .then_with(|| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal))
                        .then(x.2.cmp(&y.2))
                });
                for (_, _, _, j) in pend {
                    state.push_tq(j as u16);
                }
            }
        }
        state.graves.barrows = v["barrows"].as_array().map(|rows| rows.iter().filter_map(|row| {
            let (x, y) = (row[0].as_u64()? as usize, row[1].as_u64()? as usize);
            (x < width && y < height).then_some((x * height + y) as i16)
        }).collect());
        for name in ["infectedTiles", "miasmaTiles"] {
        if let Some(rows) = v.get(name).and_then(Value::as_array) {
            for row in rows {
                let Some(r) = row.as_array().filter(|r| r.len() >= 3) else { continue };
                let (Some(x), Some(y)) = (r[0].as_u64(), r[1].as_u64()) else { continue };
                if x >= width as u64 || y >= height as u64 { continue; }
                let tile = x as usize * height + y as usize;
                if tile >= n_tiles { continue; }
                if name == "infectedTiles" {
                    let id = r[2].as_i64().unwrap_or(-1);
                    let owner = ext_ids[..state.n_actors].iter().position(|&e| id >= 0 && e == id).map_or(-1, |j| j as i16);
                    state.uc_infections.push((tile as i16, owner));
                } else {
                    let turns = r[2].as_u64().unwrap_or(0).min(255) as u8;
                    let exempt = r.get(3).and_then(Value::as_i64).unwrap_or(-1).clamp(-1, 255) as i16;
                    if turns > 0 { state.miasma.push((tile as i16, turns, exempt)); }
                }
            }
        }
    }
    restore_grips(&mut state);
    // Second mini-pass: restore cross-actor external ID references (`hitIds`, `expIds`, `hexTgt`, `charmBy`, `covTgt`, `covBy`, `hkLastTgt`, `masterId`, `soulMarkId`) & unbake live Fly Swarm aura
        let n_act_snap = state.n_actors;
        for (uid, av) in raw_a.iter().take(n_act_snap).enumerate() {
            let resolve_ext = |eid: i64| -> Option<usize> {
                if eid < 0 { return None; }
                (0..n_act_snap).find(|&j| ext_ids[j] == eid)
            };
            if let Some(refs)=av["el"]["vialSources"].as_array() {
            for (i,source) in refs.iter().take(2).enumerate() {
                if let Some(index)=source.as_i64().and_then(resolve_ext) {
                    state.actors[uid].elem.vial_source[i]=(index+1) as u8;
                }
            }
        }
        if let Some(refs)=av["el"]["sources"].as_array() {
            for (i,source) in refs.iter().take(6).enumerate() {
                if let Some(index)=source.as_i64().and_then(resolve_ext) {
                    state.actors[uid].elem.source[i]=(index+1) as u8;
                }
            }
        }
        if let Some(owner) = av.get("ucOwner").and_then(Value::as_i64).and_then(resolve_ext) {
            state.actors[uid].uc_owner = owner as i16;
        }
        if let Some(hids) = av.get("hitIds").and_then(|x| x.as_array()) {
                for hv in hids {
                    if let Some(j) = hv.as_i64().and_then(resolve_ext) {
                        state.actors[uid].hit_enemies_mask |= 1u64 << (j.min(63));
                    }
                }
            }
            if let Some(eids) = av.get("expIds").and_then(|x| x.as_array()) {
                for ev in eids {
                    if let Some(j) = ev.as_i64().and_then(resolve_ext) {
                        state.actors[uid].exploit_mask |= 1u64 << (j.min(63));
                    }
                }
            }
            if let Some(sids) = av.get("swpIds").and_then(|x| x.as_array()) {
                for sv in sids {
                    if let Some(j) = sv.as_i64().and_then(resolve_ext) {
                        state.actors[uid].sweeping_targets_mask |= 1u64 << (j.min(63));
                    }
                }
            }
            if let Some(j) = av.get("hexTgt").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].effects |= EFF_HEX_MASTER;
                state.actors[uid].hex_link_uid = j as i8;
                if state.actors[uid].hex_turns <= 0 {
                    state.actors[uid].hex_turns = 1;
                }
            }
            if let Some(j) = av.get("charmBy").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].charmed_by_uid = j as i16;
            } else if av.get("charmSong").and_then(|x| x.as_bool()).unwrap_or(false) {
                state.actors[uid].charmed_by_uid = CHARMED_BY_SONG;
            }
            if let Some(j) = av.get("covTgt").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                let had_cov = (state.actors[uid].effects2 & EFF2_COVERING_ALLY) != 0;
                state.actors[uid].cover_ally_uid = j as i16;
                state.actors[uid].effects2 |= EFF2_COVERING_ALLY;
                if !had_cov {
                    state.actors[uid].r1_msk_unbaked += 15.0;
                    state.actors[uid].r1_rsk_unbaked += 15.0;
                    state.actors[uid].r1_mdef_unbaked += 15.0;
                    state.actors[uid].r1_rdef_unbaked += 15.0;
                }
                state.actors[j].covered_by_uid = uid as i16;
                state.actors[j].effects |= EFF_COVERED_BY_ALLY;
            }
            if let Some(j) = av.get("covBy").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].covered_by_uid = j as i16;
                state.actors[uid].effects |= EFF_COVERED_BY_ALLY;
                if state.actors[j].cover_ally_uid < 0 {
                    state.actors[j].cover_ally_uid = uid as i16;
                    if (state.actors[j].effects2 & EFF2_COVERING_ALLY) == 0 {
                        state.actors[j].effects2 |= EFF2_COVERING_ALLY;
                        state.actors[j].r1_msk_unbaked += 15.0;
                        state.actors[j].r1_rsk_unbaked += 15.0;
                        state.actors[j].r1_mdef_unbaked += 15.0;
                        state.actors[j].r1_rdef_unbaked += 15.0;
                    }
                }
            }
            if let Some(j) = av.get("hkLastTgt").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].hook_last_target_uid = j as i16;
            }
            if let Some(j) = av.get("vip").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].vip_uid = j as i8;
                state.actors[uid].vip_radius = av.get("vipR").and_then(|x| x.as_i64()).unwrap_or(1).clamp(1, 9) as u8;
            }
            if let Some(j) = av.get("posBy").and_then(Value::as_i64).and_then(resolve_ext) {
                state.actors[uid].possessor = j as i16;
            }
            if let Some(j) = av.get("masterId").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].master_uid = j as i16;
                if state.actors[uid].is_undead() {
                    state.actors[uid].effects2 |= EFF2_NECRO_MINION;
                }
                if state.actors[uid].is_undead()
                    && state.actors[j].alive()
                    && (state.actors[j].perks & PERK_NECRO_FLY_SWARM) != 0
                {
                    state.actors[uid].perks2 |= PERK2_FLY_SWARM_MINION;
                }
            }
            // Gen 88 Round 5 (#66, #72, #81, A5): cross-actor external ID references
            if let Some(j) = av.get("sCurseBy").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].sanguine_caster_uid = j as i16;
                state.actors[j].sanguine_victim_uid = uid as i16;
            }
            if let Some(j) = av.get("sCurseVic").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].sanguine_victim_uid = j as i16;
                if state.actors[j].sanguine_caster_uid < 0 {
                    state.actors[j].sanguine_caster_uid = uid as i16;
                }
            }
            if let Some(j) = av.get("duoPid").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].duo_partner_uid = j as i16;
                if state.actors[j].duo_partner_uid < 0 {
                    state.actors[j].duo_partner_uid = uid as i16;
                }
            }
            if let Some(dids) = av.get("duoAtkIds").and_then(|x| x.as_array()) {
                for dv in dids {
                    if let Some(j) = dv.as_i64().and_then(resolve_ext) {
                        state.actors[uid].duo_atk_mask |= 1u64 << (j.min(63));
                    }
                }
            }
            if let Some(dids) = av.get("duoDefIds").and_then(|x| x.as_array()) {
                for dv in dids {
                    if let Some(j) = dv.as_i64().and_then(resolve_ext) {
                        state.actors[uid].duo_def_mask |= 1u64 << (j.min(63));
                    }
                }
            }
            if let Some(bids) = av.get("bbTurnIds").and_then(|x| x.as_array()) {
                for bv in bids {
                    if let Some(j) = bv.as_i64().and_then(resolve_ext) {
                        state.actors[uid].bone_breaker_turn_mask |= 1u64 << (j.min(63));
                    }
                }
            }
            if let Some(j) = av.get("tauntBy").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].taunted_by_uid = j as i16;
                state.actors[uid].effects2 |= EFF2_TAUNTED;
            }
            if let Some(j) = av.get("dCutTgt").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].deep_cuts_target_uid = j as i16;
            }
            if let Some(j) = av["fl"].get("mTgt").and_then(|x| x.as_i64()).and_then(resolve_ext) {
                state.actors[uid].flight.marked_target_uid = j as i8;
                if (state.actors[j].flight.flags & crate::state::FL_FLIGHT_EAGLE_MARKED) == 0 {
                    state.actors[j].flight.flags |= crate::state::FL_FLIGHT_EAGLE_MARKED;
                    state.actors[j].r1_rdef_unbaked += 10.0;
                }
            }
            // Gen 88 (#16/#26): Per-actor / per-player-roster / per-faction `IsSpent` propagation AFTER `skSlots`!
            if av.get("holdUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                state.mark_hold_steady_spent_for(uid);
            }
            if av.get("blitzUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                state.mark_blitzkrieg_spent_for(uid);
            }
            if av.get("onsUsed").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false) {
                state.mark_onslaught_spent_for(uid);
            }
            // Gen 88 Round 5.2: Parse live root per-skill/target legality map `"skTgtOk"`.
            if uid == root_uid {
                if let Some(ids) = av.get("bagDisTargets").and_then(|v| v.as_array()) {
                    let mut mask = 0u64;
                    for j in ids.iter().filter_map(|x| x.as_i64().and_then(resolve_ext)) {
                        if j < 64 { mask |= 1u64 << j; }
                    }
                    state.live_bag_disarm = Some(mask);
                    state.live_root_uid = uid as u16;
                    state.live_root_orig_tile = state.actors[uid].tile;
                    state.live_root_orig_ap = state.actors[uid].ap;
                    state.live_root_orig_fat = state.actors[uid].fat;
                    state.live_root_orig_us = state.actors[uid].used_skill;
                }
                if let Some(tok_obj) = av.get("skTgtOk").and_then(|x| x.as_object()) {
                    state.live_has_sk_tgt_ok = true;
                    state.live_root_uid = root_uid as u16;
                    state.live_root_orig_tile = state.actors[uid].tile;
                    state.live_root_orig_ap = state.actors[uid].ap;
                    state.live_root_orig_fat = state.actors[uid].fat;
                    state.live_root_orig_us = state.actors[uid].used_skill;
                    for (sid, arr_v) in tok_obj {
                        let mut mask = 0u64;
                        if let Some(arr) = arr_v.as_array() {
                            for idv in arr {
                                if let Some(j) = idv.as_i64().and_then(resolve_ext) {
                                    if j < 64 {
                                        mask |= 1u64 << j;
                                    }
                                }
                            }
                        }
                        if sid == "actives.companions_tame" {
                            state.live_tame = super::TameOffer::read(av, mask, state.round);
                        }
                        if arr_v.is_array() {
                            match super::RiderAction::from_sid(sid) {
                                Some(super::RiderAction::Charge) => state.live_charge_targets[0] = Some(mask),
                                Some(super::RiderAction::Spectral) => state.live_charge_targets[1] = Some(mask),
                                Some(super::RiderAction::Beast) => state.live_charge_targets[2] = Some(mask),
                                _ => {}
                            }
                        }
                        if uid < skill_maps.len() {
                            for si in 0..MAX_SKILL_SLOTS {
                                if skill_maps[uid].slot_sids[si] == *sid {
                                    state.live_root_slot_tgt_mask[si] = mask;
                                    state.live_root_slot_has_mask |= 1u32 << si;
                                }
                            }
                        }
                        let mut ss = ssid_from_name(sid);
                        if ss == SSID_NONE && uid < skill_maps.len() {
                            for si in 0..MAX_SKILL_SLOTS {
                                if skill_maps[uid].slot_sids[si] == *sid {
                                    ss = state.actors[uid].skill_slots[si].ssid;
                                    break;
                                }
                            }
                        }
                        if ss != SSID_NONE {
                            let mut seen = false;
                            for k in 0..(state.n_live_root_ssid_tgt_masks as usize).min(24) {
                                if state.live_root_ssid_tgt_masks[k].0 == ss {
                                    // Two distinct concrete skill IDs share this SSID: mark ambiguous instead of
                                    // OR-merging their legal target masks across different skills!
                                    state.live_root_ssid_tgt_masks[k].1 = 0;
                                    state.live_root_ssid_ambig_mask |= 1u32 << k;
                                    seen = true;
                                    break;
                                }
                            }
                            if !seen && (state.n_live_root_ssid_tgt_masks as usize) < 24 {
                                let k = state.n_live_root_ssid_tgt_masks as usize;
                                state.live_root_ssid_tgt_masks[k] = (ss, mask);
                                state.n_live_root_ssid_tgt_masks += 1;
                            }
                        }
                    }
                }
                if let Some(tile_obj) = av.get("skTileOk").or_else(|| v.get("skTileOk")).and_then(|x| x.as_object()) {
                    state.live_root_uid = root_uid as u16;
                    state.live_root_orig_tile = state.actors[uid].tile;
                    state.live_root_orig_ap = state.actors[uid].ap;
                    state.live_root_orig_fat = state.actors[uid].fat;
                    state.live_root_orig_us = state.actors[uid].used_skill;
                    let mut entries: Vec<(u8, Vec<i16>)> = Vec::new();
                    for (sid, arr_v) in tile_obj {
                        let ss = ssid_from_name(sid);
                        if ss == SSID_NONE {
                            continue;
                        }
                        let mut tiles: Vec<i16> = Vec::new();
                        if let Some(arr) = arr_v.as_array() {
                            for pt in arr {
                                if let Some(pair) = pt.as_array() {
                                    if pair.len() >= 2 {
                                        let tx = pair[0].as_i64().unwrap_or(-1);
                                        let ty = pair[1].as_i64().unwrap_or(-1);
                                        if tx >= 0 && ty >= 0 && (tx as usize) < width && (ty as usize) < height {
                                            let tidx = (tx as usize) * height + (ty as usize);
                                            if tidx < n_tiles {
                                                tiles.push(tidx as i16);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        if let Some((_, existing)) = entries.iter_mut().find(|(es, _)| *es == ss) {
                            for tidx in tiles {
                                if !existing.contains(&tidx) {
                                    existing.push(tidx);
                                }
                            }
                        } else {
                            entries.push((ss, tiles));
                        }
                    }
                    if !entries.is_empty() {
                        state.live_root_tile_ok = Some(Arc::new(entries));
                    }
                }
                // Gen 92 Step 0.2: Parse compact post-move ranged LOS map `"stepRngLos"`.
                if let Some(srl_arr) = av.get("stepRngLos").and_then(|x| x.as_array()) {
                    let mut los_entries: Vec<(i16, u64)> = Vec::with_capacity(srl_arr.len());
                    for row in srl_arr {
                        if let Some(ra) = row.as_array() {
                            if ra.len() >= 3 {
                                let rx = ra[0].as_i64().unwrap_or(-1);
                                let ry = ra[1].as_i64().unwrap_or(-1);
                                if rx >= 0 && ry >= 0 && rx < state.map.width as i64 && ry < state.map.height as i64 {
                                    let tidx = (rx as usize) * state.map.height + (ry as usize);
                                    if tidx < n_tiles {
                                        let mut mask = 0u64;
                                        if let Some(fids) = ra[2].as_array() {
                                            for fid in fids {
                                                if let Some(j) = fid.as_i64().and_then(resolve_ext) {
                                                    if j < 64 {
                                                        mask |= 1u64 << j;
                                                    }
                                                }
                                            }
                                        }
                                        los_entries.push((tidx as i16, mask));
                                    }
                                }
                            }
                        }
                    }
                    if !los_entries.is_empty() {
                        state.live_root_uid = root_uid as u16;
                        state.live_root_orig_tile = state.actors[uid].tile;
                        state.live_root_orig_ap = state.actors[uid].ap;
                        state.live_root_orig_fat = state.actors[uid].fat;
                        state.live_root_orig_us = state.actors[uid].used_skill;
                        state.live_root_step_rng_los = Some(Arc::new(los_entries));
                    }
                }
            }
        }
        // Legacy live packets also contain final bravery, but lack the receiver bit.
    if state.has_uc_dread {
        for (uid, av) in raw_a.iter().take(n_act_snap).enumerate() {
            if av.get("ucDread").is_none() {
                state.actors[uid].uc_dread_baked = state.uc_dread_at(uid);
            }
        }
    }
    // Unbake live Fly Swarm aura (-3k MSk/MDef/Bravery) after all actors/links are resolved
        for uid in 0..state.n_actors {
            let k = state.fly_swarm_adj_minions(uid);
            if k > 0 {
                state.actors[uid].fly_swarm_root_k = k.min(6) as u8;
                let add = (k * 3) as f32;
                state.actors[uid].r1_msk_unbaked += add;
                state.actors[uid].r1_mdef_unbaked += add;
                state.actors[uid].brav = (state.actors[uid].brav + (k * 3) as i16).min(500);
            }
            if has_live_reach_arr[uid] && (state.actors[uid].effects2 & EFF2_TRIP_ARTIST) != 0 {
                let has_net = (state.actors[uid].flags2 & FL2_HAS_OFFHAND_NET) != 0
                    || state.actors[uid].has_skill_slot(SSID_THROW_NET);
                if has_net && state.actors[uid].wep_reach > 0 && state.actors[uid].wep_reach < 4 {
                    state.actors[uid].root_trip_reach_bonus = 4 - state.actors[uid].wep_reach;
                }
            }
            if (state.actors[uid].perks2 & PERK2_STRENGTH_IN_NUMBERS) != 0 && state.actors[uid].sin_root_adj < 0 {
                state.actors[uid].sin_root_adj = state.count_adj_sin_allies(uid).min(6) as i8;
            }
        }
        if let Some(sm_id) = v.get("soulMarkId").and_then(|x| x.as_i64()) {
            if sm_id >= 0 {
                for j in 0..state.n_actors {
                    if ext_ids[j] == sm_id && state.actors[j].alive() {
                        state.soul_chain_marked_uid = j as i16;
                        if (state.actors[j].effects & EFF_PALE_BOUND_SOUL) == 0 {
                            state.actors[j].effects |= EFF_PALE_BOUND_SOUL;
                            state.actors[j].r1_mdef_unbaked += 10.0;
                        }
                        break;
                    }
                }
            }
        }
        // Resolve same-round Squad Coherence blackboard focus external ID if visible
        if let Some(sf_id) = v.get("squadFocusId").and_then(|x| x.as_i64()) {
            if sf_id >= 0 {
                for j in 0..state.n_actors {
                    if ext_ids[j] == sf_id && state.actors[j].alive() && state.actors[j].side == 1 {
                        state.squad_focus_uid = j as i16;
                        break;
                    }
                }
            }
        }
    }
    if root_id_match >= 0 && !root_found {
        return Err(format!(
            "root_actor_missing: rootId={} not found in {} actors",
            root_id_match, state.n_actors
        ));
    }
    state.init_actor_count = state.n_actors;
    // Gen 88 Scheme A: Always anchor root uid/orig_tile and parse optional same-turn vacated tiles (`turnPrevTiles` / `turnPrevTile`).
    if root_uid < state.n_actors {
        state.live_root_uid = root_uid as u16;
        state.live_root_orig_tile = state.actors[root_uid].tile;
        state.actors[root_uid].root_turn_started_guard = state.actors[root_uid].turn_started != 0;
        let map_w_p = state.map.width as i64;
        let map_h_p = state.map.height as i64;
        let mut push_prev_xy = |px: i64, py: i64| {
            if px >= 0 && px < map_w_p && py >= 0 && py < map_h_p {
                let tidx = (px as usize * state.map.height + py as usize) as i16;
                if tidx >= 0 && tidx != state.live_root_orig_tile {
                    let n = (state.n_turn_prev_tiles as usize).min(4);
                    if !state.turn_prev_tiles[..n].contains(&tidx) && n < 4 {
                        state.turn_prev_tiles[n] = tidx;
                        state.n_turn_prev_tiles = (n + 1) as u8;
                    }
                }
            }
        };
        if let Some(arr) = v.get("turnPrevTiles").and_then(|x| x.as_array()) {
            for item in arr {
                if let Some(pair) = item.as_array() {
                    if pair.len() >= 2 {
                        if let (Some(px), Some(py)) = (pair[0].as_i64(), pair[1].as_i64()) {
                            push_prev_xy(px, py);
                        }
                    }
                }
            }
        } else if let Some(pair) = v.get("turnPrevTile").and_then(|x| x.as_array()) {
            if pair.len() >= 2 {
                if let (Some(px), Some(py)) = (pair[0].as_i64(), pair[1].as_i64()) {
                    push_prev_xy(px, py);
                }
            }
        }
    }
    state.capture_wight_adjacency();
    let marks = |key: &str| {
        let ids = v["cavR"][key].as_array().map_or(&[][..], |a| a);
        (0..state.n_actors).filter(|&j| ids.iter().any(|id| id.as_i64() == Some(ext_ids[j]))).fold(0u64, |m, j| m | 1 << j.min(63))
    };
    state.cavalry_round = CavalryRound { braced: marks("b"), pincered: marks("p"), shaken: marks("s") };
    let n_actors = state.n_actors;
    let index = |id: &Value| (0..n_actors).find(|&j| id.as_i64() == Some(ext_ids[j]));
    let bodies: Vec<_> = v["actors"].as_array().into_iter().flatten().take(state.n_actors).map(|av| index(&av["bodyId"])).collect();
    state.join_lindwurms(|tail| bodies.get(tail).copied().flatten());
    let mask = |ids: &Value| ids.as_array().into_iter().flatten().filter_map(index).fold(0u64, |m, j| m | 1 << j.min(63));
    let links: Vec<_> = v["actors"].as_array().into_iter().flatten().take(state.n_actors).map(|av| {
        (mask(&av["met"]), mask(&av["gstl"]), index(&av["own"]).map(|j| j as u16), index(&av["pact"]).map(|j| j as u16))
    }).collect();
    for (a, (met, haunted, master, champion)) in state.actors.iter_mut().zip(links) {
        (a.talents.met, a.talents.haunted, a.talents.master, a.talents.champion) = (met, haunted, master, champion);
    }
    for (a, av) in state.actors.iter_mut().zip(v["actors"].as_array().into_iter().flatten()).take(state.n_actors) {
        let drive = &mut a.talents.drive;
        drive.at_bay = mask(&av["drv"]["appr"]);
        let known = av["drv"]["patt"].as_array().into_iter().flatten()
            .filter_map(|pair| Some([index(&pair[0])? as u8 + 1, pair[1].as_u64()?.min(99) as u8]));
        for pair in known {
            // Six opponents are remembered; the best known ones matter most.
            if let Some(slot) = drive.patterns.iter_mut().min_by_key(|p| p[1]).filter(|p| p[1] < pair[1]) {
                *slot = pair;
            }
        }
    }
    state.load_front_field(v);
    state.unbake_soul_fear(has_damage_properties(v));
    state.capture_postures(has_damage_properties(v));
    for side in 0..2 {
        let debuffed = state.actors[..state.n_actors].iter()
            .any(|a| a.alive() && usize::from(a.side & 1) == side && a.talents.has(super::Talent::BarrowChanted));
        let seen_shaman = state.actors[..state.n_actors].iter()
            .any(|a| a.alive() && usize::from(a.side & 1) != side && a.talents.has(super::Talent::ShamanChant));
        state.graves.unseen_chant[side] = debuffed && !seen_shaman;
    }
    state.hear_chants();
    state.refresh_dynamic_auras();
    crate::policy::refresh_public_focus_blackboard(&mut state);
    Ok((state, root_uid, skill_maps))
}

/// The skill rows of an enemy, with those counted as usable that it merely cannot pay for at the moment:
/// the simulator checks the price itself, when the enemy's own turn comes.
fn without_price_locks(rows: &[Value], meta: &Value) -> Option<Vec<Value>> {
    const PRICED_OUT: u64 = (SWEP_LIVE_UA_SPLIT | SWEP_LIVE_USABLE_ONLY) as u64;
    const MASK: u64 = PRICED_OUT | SWEP_LIVE_AFFORDABLE as u64;
    let locked = |i: usize| meta[i].as_u64().is_some_and(|m| m & MASK == PRICED_OUT);
    if !(0..rows.len()).any(locked) {
        return None;
    }
    let mut rows = rows.to_vec();
    for (i, row) in rows.iter_mut().enumerate() {
        if let Some(flags) = row.get(6).and_then(Value::as_u64).filter(|_| locked(i)) {
            row[6] = (flags | u64::from(SSLOT_FL_USABLE)).into();
        }
    }
    Some(rows)
}
