//! Gen 80 Phase 1 Upgraded Procedural Random Map, Elevation, Obstacle, Night, Cross-Roster & Multi-Mirror Generator.
//! Eliminates snapshot overfitting during RTX 4090 training while keeping 0 overlap with frozen Three-Track,
//! Living Track B, Track D, and Blind65..80 benchmarks.
//!
//! Gen 80 upgrades:
//!   - Player roles: solidified `p_style=3` Heavy 2H Frontline, explicit Bannerman (`SK_RALLY + FL_BAG_WHIP + SK_DISARM`),
//!     Javelin/Thrower Hybrid (`FL_IS_THROW + PERK_QUICK_HANDS + PERK_DUELIST`), and authentic low-armor `tier=0` (65-110 armor + Spearwall + Net).
//!   - Enemy families (`0..=9`, scheduled via `GEN80_ENEMY_SCHED`):
//!       * Beasts 25% split 3 ways: `4` Pure Unholds (`SK_FLING_BACK`), `5` Spider+Direwolf Swarm, `6` Unhold+Hyena Mix.
//!       * Goblins 10% (`7`): Shaman (`SK_WEB` root) + Overseer (Heavy Xbow) + Net Skirmishers + Poison Ambushers.
//!       * Southern High-Ranged / Assassins + `tier=2` 2-4 Champion High-Pressure 20% (`8`).
//!       * Nomad (`0`), Necro (`1`), Noble (`2`), Orc/Barbarian (`3`), Ancient (`9`) = 45%.
//!   - Self-play modes:
//!       * `p_style=5`: Real Camp Template Mirrors (`Noble19 / Nomad20 / Barbarian18 / Southern19 / Orc17`, symmetric!).
//!       * `p_style=6`: Cross-Archetype Pure-Living Civil War (e.g., HeavyFront2H vs RangedSkirmish, Balanced vs Anatomist).
//!       * `p_style=7`: Pale Sovereign Champion (`oath=1`) vs Scourge (`oath=2`) Civil War.

use crate::state::*;
use std::sync::Arc;

mod enemy;
mod pale;
mod player;
mod terrain;

use enemy::make_enemy_unit;
#[cfg(test)]
pub fn test_make_enemy_unit(
    uid: u16,
    side: u8,
    family: u8,
    sub: u8,
    tier: u8,
    make_champ: bool,
    rng: &mut FastRng,
    is_night: bool,
) -> FlatActor {
    make_enemy_unit(uid, side, family, sub, tier, make_champ, rng, is_night)
}
use pale::{make_pale_ghost, make_pale_mentor};
#[cfg(test)]
pub fn test_make_pale_mentor(uid: u16, side: u8, tier: u8, oath: u8, is_night: bool) -> FlatActor {
    make_pale_mentor(uid, side, tier, oath, is_night)
}
#[cfg(test)]
pub fn test_make_pale_ghost(uid: u16, branch: usize) -> FlatActor {
    make_pale_ghost(uid, branch)
}
use player::make_player_unit;
pub use terrain::generate_procedural_map;

/// Exact Gen 80 Enemy Family Schedule (length 20):
/// Beasts 25% (`4,4,5,5,6`), Goblins 10% (`7,7`), Southern/High-Ranged/Multi-Champ 20% (`8,8,8,8`),
/// Nomad/Necro/Noble/Orc-Barb/Ancient 45% (`0,0,1,1,2,2,3,3,9`).
pub const GEN80_ENEMY_SCHED: [u8; 20] = [
    4, 0, 8, 1, 5, 2, 7, 3, 4, 8,
    0, 6, 9, 8, 5, 1, 7, 2, 8, 3,
];

/// Gen 81 Expanded Enemy Family Schedule (length 24):
/// Adds family `10` (18+ Heavy Armored Orc Warriors Assault) and `11` (Multi-Champion Brawl / Ghoul-Nomad Ambush)
/// while keeping Beasts ~21%, Goblins ~8%, Southern+Champs ~17%, and core human/undead/orc/ancient camps balanced.
pub const GEN81_ENEMY_SCHED: [u8; 24] = [
    4, 0, 8, 10, 5, 2, 7, 11, 4, 8, 1, 6,
    9, 10, 5, 3, 7, 2, 8, 11, 0, 4, 1, 8,
];

/// Gen 84 6-Origin Balanced + 2.0x Orcs (`3`, `10`) & Undead (`1`, `9`) Oversampled Enemy Schedule (length 24):
/// Orcs = 8/24 (33.3%), Undead = 6/24 (25.0%), Nobles/Nomads/Southern/Beasts/Goblins = 10/24 (41.7%).
pub const GEN84_ENEMY_SCHED: [u8; 24] = [
    10, 1, 3, 9, 0, 10, 2, 1, 10, 8, 3, 9,
    4, 10, 1, 0, 3, 9, 2, 10, 7, 1, 8, 5,
];

fn finalize_proc_actor(a: &mut FlatActor, is_night: bool) {
    a.hp = a.hp_max;
    a.body_arm = a.body_arm_max;
    a.head_arm = a.head_arm_max;
    a.base_mdef = a.mdef;
    a.base_rdef = a.rdef;
    a.base_init = a.init;
    a.set_init_base(a.init as f32);
    a.aff_reach = 1;
    a.surr_bonus = 5.0;
    a.dmg_reg_mult = 1.0;
    a.dmg_tot_mult = 1.0;
    a.melee_mult = 1.0;
    a.ranged_mult = 1.0;
    a.recv_tot = 1.0;
    a.recv_reg = 1.0;
    a.recv_arm = 1.0;
    a.recv_melee = 1.0;
    a.recv_ranged = 1.0;
    if a.head_chance == 0 {
        a.head_chance = 25;
    }
    a.head_mult = 1.5;
    if is_night && !a.is_undead() {
        a.effects |= EFF_SPECIAL_NIGHT;
        a.vision = (a.vision - 2).max(1);
    }
    if (a.perks & PERK_NIMBLE) != 0 {
        a.nimble_hp = 0.52;
        a.nimble_arm = 0.77;
    }
    if (a.perks & PERK_POISE) != 0 {
        a.poise_hp = 0.72;
        a.poise_arm = 0.82;
    }
    let (shm, shr) = a.shield_live_def();
    a.r1_sh_mdef = shm as i16;
    a.r1_sh_rdef = shr as i16;
    a.r1_dodge_bonus = a.dodge_bonus() as i16;
    a.r1_msk_unbaked = a.msk as f32;
    a.r1_rsk_unbaked = a.rsk as f32;
    a.r1_mdef_unbaked = (a.mdef + a.r1_sh_mdef + a.r1_dodge_bonus) as f32;
    a.r1_rdef_unbaked = (a.rdef + a.r1_sh_rdef + a.r1_dodge_bonus) as f32;
}

fn place_unit_column(state: &mut FlatBattleState, mut a: FlatActor, col_x: usize, row_y: usize) {
    let uid = state.n_actors;
    if uid >= MAX_ACTORS {
        return;
    }
    let width = state.map.width;
    let height = state.map.height;
    let n_tiles = state.map.n_tiles;
    let cx0 = col_x.clamp(1, width - 2);
    let cy0 = row_y.clamp(1, height - 2);
    let mut t_idx = (cx0 * height + cy0) as i16;
    if state.occ_actor[t_idx as usize] >= 0 || state.map.static_blocked[t_idx as usize] != 0 {
        'search: for dx_step in 0..4usize {
            let cx = if a.side == 0 {
                cx0.saturating_sub(dx_step).max(1)
            } else {
                (cx0 + dx_step).min(width - 2)
            };
            for dy in 0..height {
                let cy = ((cy0 + dy) % (height - 2)) + 1;
                let cand = (cx * height + cy) as i16;
                if (cand as usize) < n_tiles && state.occ_actor[cand as usize] < 0 && state.map.static_blocked[cand as usize] == 0 {
                    t_idx = cand;
                    break 'search;
                }
            }
        }
    }
    a.uid = uid as u16;
    a.tile = t_idx;
    a.hydrate_default_skill_slots();
    state.actors[uid] = a;
    state.occ_actor[t_idx as usize] = uid as i16;
    state.n_actors += 1;
}

fn mirror_side0_to_side1(state: &mut FlatBattleState, n_side0: usize) {
    let width = state.map.width;
    let height = state.map.height;
    let n_tiles = state.map.n_tiles;
    for i in 0..n_side0 {
        let uid = state.n_actors;
        if uid >= MAX_ACTORS {
            break;
        }
        let mut e = state.actors[i];
        e.uid = uid as u16;
        e.side = 1;
        e.orig_side = 1;
        let px = state.map.pos_x[e.tile as usize] as usize;
        let py = state.map.pos_y[e.tile as usize] as usize;
        let ex = (width - 1).saturating_sub(px).clamp(1, width - 2);
        let mut t_idx = (ex * height + py) as i16;
        if state.occ_actor[t_idx as usize] >= 0 || state.map.static_blocked[t_idx as usize] != 0 {
            for dy in 0..height {
                let cand = (ex * height + ((py + dy) % (height - 2) + 1)) as i16;
                if (cand as usize) < n_tiles && state.occ_actor[cand as usize] < 0 && state.map.static_blocked[cand as usize] == 0 {
                    t_idx = cand;
                    break;
                }
            }
        }
        e.tile = t_idx;
        state.actors[uid] = e;
        state.occ_actor[t_idx as usize] = uid as i16;
        state.n_actors += 1;
    }
}

/// Generate a balanced, non-trivial procedural battle state (`0` overlap with frozen snapshots!).
/// - `p_style`:
///     `0` = Balanced Living (w/ Bannerman + Javelin Thrower)
///     `1` = Anatomist / Late Tempo Meta
///     `2` = Ranged-Heavy Skirmish
///     `3` = Solidified Heavy 2H Frontline (p_style=3!)
///     `4` = Pale Sovereign (Champion/Scourge Mentor + Guards)
///     `5` = Real Camp Template Mirror (`Noble19 / Nomad20 / Barbarian18 / Southern19 / Orc17`, symmetric!)
///     `6` = Cross-Archetype Pure-Living Civil War (incl. Peasant16 & GladElite12!)
///     `7` = Pale Champion (`oath=1`) vs Pale Scourge (`oath=2`) Civil War
///     `8` = Gen 81 `Peasant16` (14-16 man Peasant Militia + Handgonne + Headshot Flail + Active BF Greatsword)
///     `9` = Gen 81 `GladElite12` (10-12 man Elite Gladiators + 0-AP Mace/Dagger + Flail Duelist + High-MDef Tanks)
///     `10` = explicit V1.8.0 rules/strategy fixture with the base ghost and all six promotion branches.
/// - `e_family`: `0..=11` (see `GEN81_ENEMY_SCHED`).
pub fn generate_procedural_battle(seed: u64, tier: u8, p_style: u8, e_family: u8) -> FlatBattleState {
    let mut rng = FastRng::new(seed ^ 0xA5A5_1337_CAFE_BABE);
    let ghost_fixture = p_style == 10;
    let ps = if ghost_fixture { 10 } else { p_style % 10 };
    let is_camp_mirror = ps == 5;
    let is_large_line = is_camp_mirror || ps == 8 || (e_family % 12) == 10;
    let width = if is_large_line { 28usize } else { 26usize };
    let height = if is_large_line { 20usize } else { 18usize };
    let fmap = generate_procedural_map(&mut rng, width, height, 0.22);
    let is_night = fmap.is_night;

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
        round: 0,
        oath: if ps == 4 { if rng.randint(0, 1) == 0 { 1 } else { 2 } } else if ps == 7 || ghost_fixture { 1 } else { 0 },
        gen82_living_tactics: false,
        g83_tac_mask: 0,
        skel_free: if ps == 4 || ps == 7 { 2 } else { 0 },
        zombie_free: if ps == 4 || ps == 7 { 2 } else { 0 },
        corpse_pool: if ps == 4 { 3 } else { 0 },
        extra_summons: 0,
        smart_mentor: None,
        auto_equipped_net: None,
        cshot_rem: 3,
        cshot_free: false,
        lich_deployed: 0,
        rng: FastRng::new(seed),
        p_dmg: 0,
        e_dmg: 0,
        p_kills: 0,
        e_kills: 0,
        soul_chain_marked_uid: -1,
        soul_bind_used: 0,
        hold_steady_used: [0, 0],
        self_res: [(0, -1, -1, 0); 16],
        n_self_res: 0,
        focus_targets: [[-1, -1], [-1, -1]],
        active_uid: -1,
        tq_partial: false,
        is_mirror: is_camp_mirror || ps == 6 || ps == 7,
        legacy_g82: false,
        use_u_pve: !(is_camp_mirror || ps == 6 || ps == 7),
        max_cands_override: 0,
        squad_focus_uid: -1,
        squad_line_anchor: 0,
        company_contact: false,
        enemies_at_start: 0,
        critical_budget_ms: 0,
        recent_kill_tile: -1,
        cavalry_round: CavalryRound::default(),
        lance_rules: LanceRules::default(),
        fire_tile_turns: [0; MAX_TILES],
        blitzkrieg_used: [0, 0],
        onslaught_used: [0, 0],
        soul_chain_avail: 1,
        soul_chain_thr: 100,
        soul_bind_avail: 1,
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
        is_camp: false,
        is_ambush: false,
        graves: Graves::default(),
    };

    // === MODE 5: Real Camp Template Symmetric Mirrors (`Noble19 / Nomad20 / Barbarian18 / Southern19 / Orc17`) ===
    if is_camp_mirror {
        let tmpl = e_family % 5; // 0=Noble19, 1=Nomad20, 2=Barbarian18, 3=Southern19, 4=Orc17
        let (fam_id, n_side, subs): (u8, usize, &[u8]) = match tmpl {
            0 => (2, 16, &[0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2]), // Noble19-style
            1 => (0, 16, &[0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2]), // Nomad20-style
            2 => (3, 15, &[0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2]),    // Barbarian18-style
            3 => (8, 16, &[0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2]), // Southern19-style
            _ => (3, 15, &[0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2]),    // Orc17-style
        };
        let eff_t = tier.max(1);
        for i in 0..n_side {
            let sub = subs[i % subs.len()];
            let is_ch = sub == 2 && i >= n_side.saturating_sub(2);
            let mut u = make_enemy_unit(state.n_actors as u16, 0, fam_id, sub, eff_t, is_ch, &mut rng, is_night);
            // Add Bannerman (`SK_RALLY`) to Noble/Southern camp mirrors for authentic morale dynamics
            if (tmpl == 0 || tmpl == 3) && i == n_side - 3 {
                u.skills |= SK_RALLY;
                u.flags2 |= FL2_HAS_BANNER;
                u.brav = 95;
            }
            let is_back = u.is_ranged() || (u.flags & FL_HVT_CASTER) != 0 || u.pri_max_r >= 2;
            let px = if is_back { 6 } else { 8 };
            let py = 2 + (i * (height - 4)) / n_side.max(1);
            place_unit_column(&mut state, u, px, py);
        }
        let n0 = state.n_actors;
        mirror_side0_to_side1(&mut state, n0);
        state.init_actor_count = state.n_actors;
        return state;
    }

    // === Player Role Rosters (all living styles include Bannerman `6`, Thrower `7`, plus Gen 81 Peasant16 & GladElite12!) ===
    let roster_for = |st: u8| -> [u8; 16] {
        match st {
            0 => [0, 0, 0, 1, 1, 2, 3, 6, 7, 4, 1, 2, 0, 1, 3, 4],     // Balanced Living + Banner + Thrower
            1 => [0, 0, 1, 1, 2, 2, 3, 6, 7, 4, 10, 9, 1, 2, 3, 7],    // Anatomist / High-Tempo Duelist + Thrower
            2 => [0, 0, 0, 3, 3, 6, 7, 8, 4, 4, 2, 4, 0, 3, 7, 8],     // Ranged-Heavy Skirmish + Handgonne + Thrower
            3 => [0, 0, 0, 1, 1, 11, 6, 1, 2, 1, 3, 7, 0, 1, 11, 3],   // Solidified p_style=3 Heavy 2H Frontline (Bannerman inside top 8!)
            8 => [0, 0, 0, 0, 11, 11, 6, 9, 9, 2, 3, 3, 8, 8, 7, 4],   // Gen 81 Peasant16 (14-16 Militia + Bannerman + Handgonne + Flail + BF GS!)
            9 => [0, 0, 1, 1, 11, 10, 6, 9, 9, 2, 10, 7, 1, 10, 9, 3], // Gen 85 GladElite12 (Bannerman at idx 6 so 9-man squads never lose Bannerman!)
            _ => [5, 5, 5, 0, 0, 1, 6, 2, 3, 7, 4, 5, 5, 0, 1, 5],     // Pale Sovereign Champion/Scourge (living Bannerman inside 9-man squad!)
        }
    };

    // Apply authentic Peasant16 / GladElite12 origin stat flavor cleanly before placement
    let apply_origin_flavor = |a: &mut FlatActor, style: u8| {
        if style == 8 {
            // Peasant Militia: lower individual MSk/MDef offset by 14-16 headcount!
            a.msk = (a.msk - 5).max(40);
            a.mdef = (a.mdef - 3).max(0);
            a.r1_msk_unbaked = a.msk as f32;
            a.r1_mdef_unbaked = (a.mdef + a.r1_sh_mdef + a.r1_dodge_bonus) as f32;
        } else if style == 9 {
            // Elite Gladiators: crisp INI/MSk/MDef tempo edge!
            a.msk += 3;
            a.mdef += 2;
            a.init += 5;
            a.base_init = a.init;
            a.set_init_base(a.init as f32);
            a.r1_msk_unbaked = a.msk as f32;
            a.r1_mdef_unbaked = (a.mdef + a.r1_sh_mdef + a.r1_dodge_bonus) as f32;
        }
    };

    // === MODE 6: Cross-Archetype Pure-Living Civil War (includes Peasant16 & GladElite12!) ===
    if ps == 6 {
        const LIV_STYLES: [u8; 6] = [0, 1, 2, 3, 8, 9];
        let idx0 = (e_family as usize) % LIV_STYLES.len();
        let idx1 = (idx0 + 1 + ((rng.next_u64() as usize) % (LIV_STYLES.len() - 1))) % LIV_STYLES.len();
        let s0 = LIV_STYLES[idx0];
        let s1 = LIV_STYLES[idx1];
        let n_for = |st: u8| -> usize {
            if st == 8 {
                if tier == 0 { 12 } else if tier == 1 { 14 } else { 15 }
            } else if tier == 0 {
                9
            } else if tier == 1 {
                10
            } else {
                12
            }
        };
        let n0 = n_for(s0);
        let n1 = n_for(s1);
        let r0 = roster_for(s0);
        let r1 = roster_for(s1);
        for i in 0..n0 {
            let role = r0[i];
            let mut a = make_player_unit(state.n_actors as u16, 0, role, tier, &mut rng, is_night);
            apply_origin_flavor(&mut a, s0);
            let is_back = matches!(role, 3 | 4 | 6 | 7 | 8);
            place_unit_column(&mut state, a, if is_back { 4 } else { 6 }, 2 + (i * (height - 4)) / n0.max(1));
        }
        for i in 0..n1 {
            let role = r1[i];
            let mut a = make_player_unit(state.n_actors as u16, 1, role, tier, &mut rng, is_night);
            apply_origin_flavor(&mut a, s1);
            let is_back = matches!(role, 3 | 4 | 6 | 7 | 8);
            place_unit_column(&mut state, a, if is_back { width - 5 } else { width - 7 }, 2 + (i * (height - 4)) / n1.max(1));
        }
        state.init_actor_count = state.n_actors;
        return state;
    }

    // === MODE 7: Pale Champion (`oath=1`) vs Pale Scourge (`oath=2`) Civil War ===
    if ps == 7 {
        let n_p: usize = if tier == 0 { 8 } else if tier == 1 { 10 } else { 11 };
        let r_pale = roster_for(4);
        for side in 0..2u8 {
            let oath_s = if side == 0 { 1u8 } else { 2u8 };
            for i in 0..n_p {
                let u = if i == n_p - 1 {
                    make_pale_mentor(state.n_actors as u16, side, tier, oath_s, is_night)
                } else {
                    make_player_unit(state.n_actors as u16, side, r_pale[i], tier, &mut rng, is_night)
                };
                let is_back = u.is_chief() || matches!(r_pale[i], 3 | 4 | 6 | 7);
                let cx = if side == 0 {
                    if is_back { 4 } else { 6 }
                } else if is_back {
                    width - 5
                } else {
                    width - 7
                };
                place_unit_column(&mut state, u, cx, 3 + (i * 11) / n_p.max(1));
            }
        }
        state.init_actor_count = state.n_actors;
        return state;
    }

    // === STANDARD PvE (`p_style` 0..=4, 8=Peasant16, 9=GladElite12 vs Enemy Family `0..=11`) ===
    let p_roles = roster_for(ps);
    let n_player: usize = if ps == 8 {
        if tier == 0 { 14 } else if tier == 1 { 15 } else { 16 }
    } else if ps == 9 {
        if tier == 0 { 9 } else if tier == 1 { 10 } else { 12 }
    } else if tier == 0 {
        9
    } else if tier == 1 {
        11
    } else {
        12
    };
    let wounded_early = tier == 0 && rng.next_f32() < 0.22;
    for i in 0..n_player {
        let role = p_roles[i];
        let mut a = if ghost_fixture && i < 7 {
            make_pale_ghost(state.n_actors as u16, i)
        } else if (ps == 4 || ghost_fixture) && i == n_player - 1 {
            make_pale_mentor(state.n_actors as u16, 0, tier, state.oath, is_night)
        } else {
            let mut u = make_player_unit(state.n_actors as u16, 0, role, tier, &mut rng, is_night);
            apply_origin_flavor(&mut u, ps);
            if ghost_fixture && i == 7 {
                // Non-blood Soulbound post-roll adjustments (V1.8.0).
                u.hp_max += 10;
                u.hp += 10;
                u.msk += 8;
                u.r1_msk_unbaked += 8.0;
                u.mdef += 5;
                u.base_mdef += 5;
                u.r1_mdef_unbaked += 5.0;
            }
            u
        };
        // Authentic early-game long-tail: back-to-back contract wounded/damaged-armor start (~22% of tier=0)
        if wounded_early && !a.is_chief() && rng.next_f32() < 0.45 {
            let keep_frac = 0.68 + rng.next_f32() * 0.20;
            a.hp = ((a.hp_max as f32) * keep_frac).round().max(18.0) as i16;
            a.body_arm = ((a.body_arm_max as f32) * keep_frac).round() as i16;
            a.head_arm = ((a.head_arm_max as f32) * keep_frac).round() as i16;
        }
        let is_back = a.is_chief() || matches!(role, 3 | 4 | 6 | 7 | 8);
        place_unit_column(&mut state, a, if is_back { 4 } else { 6 }, 2 + (i * (height - 4)) / n_player.max(1));
    }

    let ef = e_family % 12;
    // Calibrated enemy headcounts across all 12 families so Plan A WR sits cleanly in 25%-68% across every family!
    let base_enemy: usize = match (ef, tier) {
        (0, 0) => 8,  (0, 1) => 10, (0, _) => 12, // Nomad
        (1, 0) => 12, (1, 1) => 15, (1, _) => 18, // Necro
        (2, 0) => 10, (2, 1) => 13, (2, _) => 16, // Noble
        (3, 0) => 7,  (3, 1) => 9,  (3, _) => 11, // Orc/Barbarian
        (4, 0) => 3,  (4, 1) => 4,  (4, _) => 5,  // Beasts A: Pure Unholds (SK_FLING_BACK!)
        (5, 0) => 11, (5, 1) => 14, (5, _) => 17, // Beasts B: Spider + Direwolf Swarm
        (6, 0) => 8,  (6, 1) => 11, (6, _) => 13, // Beasts C: Unhold + Hyena Mix
        (7, 0) => 13, (7, 1) => 17, (7, _) => 20, // Goblins (Shaman + Overseer + Net + Ambushers)
        (8, 0) => 8,  (8, 1) => 11, (8, _) => 13, // Southern High-Ranged / Assassins + Multi-Champ
        (9, 0) => 9,  (9, 1) => 12, (9, _) => 15, // Ancient Legion
        (10, 0) => 8, (10, 1) => 12, (10, _) => 15, // Gen 81: Heavy Armored Orc Assault (18+ vs Peasant16!)
        (_, 0) => 10, (_, 1) => 13, (_, _) => 15, // Gen 81: Multi-Champion Brawl / Ghoul-Nomad Ambush!
    };
    let scaled_enemy = if ps == 8 {
        ((base_enemy as f32) * 1.24).round() as usize
    } else if ps == 9 {
        ((base_enemy as f32) * 1.18).round() as usize
    } else {
        base_enemy
    };
    let n_enemy = scaled_enemy.min(MAX_ACTORS - state.n_actors);

    // Tier=2 high-pressure: promote 2-4 Champions on elite human/orc/nomad/southern/boss camps!
    let n_champs: usize = if ef == 11 {
        if tier == 0 { 1 } else if tier == 1 { 2 } else { 3 }
    } else if tier >= 2 && matches!(ef, 0 | 2 | 3 | 8 | 10) {
        rng.randint(2, 4) as usize
    } else if tier == 1 && matches!(ef, 0 | 2 | 3 | 8 | 10) {
        1
    } else {
        0
    };
    let mut champs_placed = 0usize;

    for i in 0..n_enemy {
        let sub = match ef {
            1 => {
                if i == n_enemy - 1 { 2 } else if i % 4 == 3 { 1 } else { 0 }
            }
            4 => {
                if i < (n_enemy / 2).max(1) { 0 } else { 2 }
            }
            5 => {
                if i % 2 == 0 { 0 } else { 1 }
            }
            6 => {
                let n_u = if tier == 0 { 1 } else if tier == 1 { 2 } else { 3 };
                if i < n_u { 2 } else { 0 }
            }
            7 => {
                if i >= n_enemy.saturating_sub(2) { 2 } else if i % 2 == 1 { 1 } else { 0 }
            }
            8 => {
                if i % 4 == 3 { 2 } else if i % 3 == 2 { 1 } else { 0 }
            }
            10 => {
                // Heavy Orc Assault: 2-3 Warlord/Berserkers + ~50% Heavy Armored Warriors + Young chargers
                if i >= n_enemy.saturating_sub(3) { 2 } else if i % 2 == 0 { 1 } else { 0 }
            }
            11 => {
                // Multi-Champ Brawl + Ghoul/Marksman mix: top 3 slots are Champion bosses, rest Ghouls + Snipers
                if i >= n_enemy.saturating_sub(3) { 2 } else if i % 3 == 2 { 1 } else { 0 }
            }
            _ => {
                if i % 4 == 3 { 2 } else if i % 3 == 2 { 1 } else { 0 }
            }
        };
        let make_ch = sub == 2 && champs_placed < n_champs;
        if make_ch {
            champs_placed += 1;
        }
        let e = make_enemy_unit(state.n_actors as u16, 1, ef, sub, tier, make_ch, &mut rng, is_night);
        let is_back = e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0;
        place_unit_column(&mut state, e, if is_back { width - 5 } else { width - 7 }, 2 + (i * (height - 4)) / n_enemy.max(1));
    }

    state.init_actor_count = state.n_actors;
    crate::policy::refresh_public_focus_blackboard(&mut state);
    state
}
