//! Read full offline snapshots and reconstruct pre-modifier values.

use super::lance::LanceRules;
use super::flags::*;
use super::hide::Hide;
use super::skills::*;
use super::map::{FastRng, FlatMap};
use super::actor::{FlatActor, PetSpawnProfile, PetTemplateKind};
use super::battle::{CavalryRound, FlatBattleState};
use super::names::{
    eff2_str_to_bit, eff_str_to_bit, is_soul_species_cls, is_soulbound_cls, perk2_str_to_bit,
    perk_str_to_bit,
};
use super::{MAX_ACTORS, MAX_TILES, MAX_TQ};
use serde_json::Value;
use std::sync::Arc;

fn unbake_r1_stat(cur_v: i32, base_v: i32, mult_v: f32) -> f32 {
    if (mult_v - 1.0).abs() < 1e-6 {
        return cur_v as f32;
    }
    if ((base_v as f32) * mult_v + 1e-6).floor() as i32 == cur_v {
        return base_v as f32;
    }
    let cand = ((cur_v as f32) / mult_v - 1e-6).ceil() as i32;
    if ((cand as f32) * mult_v + 1e-6).floor() as i32 == cur_v {
        return cand as f32;
    }
    (cur_v as f32) / mult_v
}

/// Parse a canonical Battle Brothers snapshot JSON (from `snapshots_multi_v3.json`, `track_d`, etc.) into `FlatBattleState`.
pub fn parse_snapshot_json(json_str: &str, rng_seed: u64) -> Result<FlatBattleState, String> {
    let v: Value = serde_json::from_str(json_str).map_err(|e| format!("JSON parse error: {e}"))?;
    let m = v.get("map").ok_or("missing map")?;
    let width = m["width"].as_u64().unwrap_or(32) as usize;
    let height = m["height"].as_u64().unwrap_or(32) as usize;
    let raw_tiles = m["tiles"].as_array().ok_or("missing map.tiles")?;
    let n_tiles = raw_tiles.len().min(MAX_TILES);

    let mut fmap = FlatMap {
        width,
        height,
        n_tiles,
        is_night: m.get("isNight").and_then(|x| x.as_bool()).unwrap_or(false),
        pos_x: [0; MAX_TILES],
        pos_y: [0; MAX_TILES],
        levels: [0; MAX_TILES],
        tile_types: [0; MAX_TILES],
        bad_terrain: [0; MAX_TILES],
        static_blocked: [0; MAX_TILES],
        blocks_los: [0; MAX_TILES],
        hides_entity: [0; MAX_TILES],
        neighbors: [[-1; 6]; MAX_TILES],
        regular_hex_grid: false,
        dist_mat: Vec::new(),
        fort_choke_cover: [0.0; MAX_TILES],
    };

    let mut grid_lookup = vec![-1i16; width * height];
    for (idx, row) in raw_tiles.iter().take(n_tiles).enumerate() {
        let arr = row.as_array().ok_or("tile row not array")?;
        let x = arr[0].as_i64().unwrap_or(0) as usize;
        let y = arr[1].as_i64().unwrap_or(0) as usize;
        fmap.pos_x[idx] = x as i16;
        fmap.pos_y[idx] = y as i16;
        fmap.levels[idx] = arr[2].as_i64().unwrap_or(0) as i8;
        fmap.tile_types[idx] = arr[3].as_i64().unwrap_or(0).clamp(0, 15) as u8;
        let raw_bad = arr[4].as_i64().unwrap_or(0) as u8;
        fmap.bad_terrain[idx] = if matches!(fmap.tile_types[idx], 6 | 8 | 9) {
            2
        } else {
            raw_bad
        };
        fmap.static_blocked[idx] = arr[5].as_i64().unwrap_or(0) as u8;
        fmap.blocks_los[idx] = arr[6].as_i64().unwrap_or(0) as u8;
        if arr.len() >= 9 {
            fmap.hides_entity[idx] = arr[8].as_i64().unwrap_or(0) as u8;
        }
        if x < width && y < height {
            grid_lookup[x * height + y] = idx as i16;
        }
    }
    for (idx, row) in raw_tiles.iter().take(n_tiles).enumerate() {
        let arr = row.as_array().unwrap();
        if let Some(nbs) = arr.get(7).and_then(|x| x.as_array()) {
            for d in 0..6.min(nbs.len()) {
                if let Some(pair) = nbs[d].as_array() {
                    let nx = pair[0].as_i64().unwrap_or(-1);
                    let ny = pair[1].as_i64().unwrap_or(-1);
                    if nx >= 0 && ny >= 0 && (nx as usize) < width && (ny as usize) < height {
                        fmap.neighbors[idx][d] = grid_lookup[(nx as usize) * height + (ny as usize)];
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
        round: 0,
        oath: v.get("oath").and_then(|x| x.as_u64()).unwrap_or(0) as u8,
        gen82_living_tactics: v["g82Living"].as_bool().unwrap_or(false),
        g83_tac_mask: v.get("g83Tac").and_then(|x| x.as_u64()).unwrap_or(0) as u8,
        skel_free: 0,
        zombie_free: 0,
        corpse_pool: v.get("corpsePool").and_then(|x| x.as_u64()).unwrap_or(3) as u8,
        extra_summons: 0,
        smart_mentor: None,
        auto_equipped_net: None,
        cshot_rem: 3,
        cshot_free: false,
        lich_deployed: 0,
        rng: FastRng::new(rng_seed),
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
        tq_partial: v.get("tqPart").and_then(|x| x.as_bool()).unwrap_or(false),
        is_mirror: v.get("is_mirror").and_then(|x| x.as_bool()).unwrap_or(false)
            || v.get("kind").and_then(|x| x.as_str()) == Some("mirror"),
        legacy_g82: false,
        use_u_pve: {
            let ism = v.get("is_mirror").and_then(|x| x.as_bool()).unwrap_or(false)
                || v.get("kind").and_then(|x| x.as_str()) == Some("mirror");
            v.get("useUPve").and_then(|x| x.as_bool()).unwrap_or(!ism)
        },
        max_cands_override: v.get("maxCands").and_then(|x| x.as_u64()).unwrap_or(0).min(64) as u8,
        squad_focus_uid: -1,
        squad_line_anchor: 0,
        company_contact: false,
        enemies_at_start: 0,
        critical_budget_ms: v.get("criticalBudgetMs").and_then(|x| x.as_u64()).unwrap_or(0).min(4000) as u16,
        recent_kill_tile: -1,
        cavalry_round: CavalryRound::default(),
        lance_rules: LanceRules::default(),
        fire_tile_turns: [0; MAX_TILES],
        blitzkrieg_used: [0, 0],
        onslaught_used: [0, 0],
        soul_chain_avail: v["canSChain"].as_bool().unwrap_or(true) as u8,
        soul_chain_thr: v["sChainThr"].as_u64().unwrap_or(100).min(100) as u8,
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
        is_camp: v.get("isCamp").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false),
        is_ambush: v.get("isAmbush").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))).unwrap_or(false),
        graves: super::Graves::default(),
    };

    let mut explicit_lw: [Option<bool>; MAX_ACTORS] = [None; MAX_ACTORS];
    if let Some(raw_actors) = v.get("actors").and_then(|x| x.as_array()) {
        for a_val in raw_actors.iter().take(MAX_ACTORS) {
            let uid = state.n_actors;
            let mut a = FlatActor::default();
            a.uid = uid as u16;
            let side_v = a_val.get("side");
            let side: u8 = match side_v {
                Some(Value::String(s)) => if s == "P" { 0 } else { 1 },
                Some(Value::Number(n)) => if n.as_i64().unwrap_or(1) == 0 { 0 } else { 1 },
                _ => 1,
            };
            a.side = side;
            a.orig_side = side;
            a.faction = a_val.get("faction").and_then(|x| x.as_u64()).unwrap_or(side as u64) as u8;
            a.xp_val = a_val.get("xp").and_then(|x| x.as_i64()).unwrap_or(200).clamp(1, 3000) as i16;
            let ax = a_val["x"].as_i64().unwrap_or(0) as usize;
            let ay = a_val["y"].as_i64().unwrap_or(0) as usize;
            let t_idx = if ax < width && ay < height {
                grid_lookup[ax * height + ay]
            } else {
                -1
            };
            a.tile = t_idx;
            a.flags = FL_ALIVE;

            let cls = a_val["cls"].as_str().unwrap_or("");
            let cls_l = cls.to_lowercase();
            if cls_l.contains("zombie") {
                a.flags |= FL_IS_ZOMBIE | FL_UNDEAD;
                if cls == "zombie_knight" { a.flags2 |= FL2_ZOMBIE_KNIGHT; }
                if cls == "rf_zombie_hero" { a.flags2 |= FL2_ZOMBIE_HERO; }
            }
            if cls_l.contains("skeleton") {
                a.flags |= FL_SKELETON | FL_UNDEAD;
            }
            if cls_l.contains("unhold") {
                a.flags |= FL_BEAST | FL_HVT_ELITE;
                a.effects |= EFF_UNHOLD_RACIAL;
                a.perks2 |= PERK2_RATTLE_ANY_WEP;
                if cls_l.contains("armored") {
                    a.flags |= FL_IS_ARMORED_UNHOLD;
                }
            }
            if cls_l.contains("goblin") {
                a.flags |= FL_IS_GOBLIN;
                if cls_l.contains("ambusher") {
                    a.perks2 |= PERK2_GOBLIN_POISONER;
                }
            }
            if cls_l.contains("assassin") || cls_l.contains("desert_devil") || cls_l.contains("goblin_fighter") {
                a.passing_step_cfg = 0;
            }
            if matches!(cls, "necromancer" | "rf_banshee" | "ghost" | "skeleton_priest" | "goblin_shaman" | "goblin_overseer" | "desert_stalker") {
                a.flags |= FL_HVT_CASTER;
            }
            if matches!(cls, "ghost" | "rf_banshee") {
                a.flags2 |= FL2_IS_ENEMY_GHOST;
            }
            if cls == "orc_berserker" {
                a.flags2 |= FL2_IS_ORC_BERSERKER;
            }
            if matches!(cls, "executioner" | "desert_devil" | "nomad_leader" | "rf_zombie_hero" | "rf_zombie_hero_bodyguard" | "barbarian_champion" | "orc_warlord" | "orc_berserker" | "knight" | "rf_knight_anointed" | "swordmaster" | "hedge_knight") {
                a.flags |= FL_HVT_ELITE;
            }
            if cls_l.contains("hexe") {
                a.flags |= FL_HVT_CASTER;
                a.tac_abil_mask |= TAC_MON_HEX | TAC_MON_CHARM;
            }
            if cls_l.contains("ghoul") || cls_l.contains("nachzehrer") {
                a.flags |= FL_BEAST;
                a.tac_abil_mask |= TAC_MON_FEAST;
                if cls_l.contains("high") {
                    a.nach_tier = 3;
                    a.tac_abil_mask |= TAC_MON_SWALLOW;
                    a.flags |= FL_HVT_ELITE;
                } else if cls_l.contains("med") {
                    a.nach_tier = 2;
                } else {
                    a.nach_tier = 1;
                }
            }
            if cls_l.contains("serpent") {
                a.flags |= FL_BEAST;
                a.tac_abil_mask |= TAC_MON_SERPENT_HOOK;
            }
            if cls_l.contains("schrat") {
                a.flags |= FL_HVT_ELITE;
                a.tac_abil_mask |= TAC_MON_GROW_SHIELD;
                a.hide = Hide::Schrat;
            }
            if cls_l.contains("lindwurm") {
                a.flags |= FL_BEAST | FL_HVT_ELITE;
                a.effects2 |= EFF2_LINDWURM_FLAG;
                if cls_l.contains("tail") {
                    a.tac_abil_mask |= TAC_MON_TAIL_SLAM;
                }
            }
            if cls_l.contains("assassin") {
                a.flags |= FL_HVT_ELITE;
                a.bomb_mask |= BOMB_FIRE | BOMB_DAZE;
            }
            if a_val["isSoulCol"].as_bool().unwrap_or_else(|| is_soul_species_cls(cls)) {
                a.flags2 |= FL2_SOUL_COLLECTIBLE;
            }
            if is_soulbound_cls(cls) {
                a.flags2 |= FL2_SOULBOUND_CORPSE_SRC;
            }

            if let Some(fls) = a_val.get("flags").and_then(|x| x.as_array()) {
                for f in fls {
                    match f.as_str().unwrap_or("") {
                        "isChief" => a.flags |= FL_CHIEF,
                        "IsPlayerCharacter" => a.flags2 |= FL2_IS_PLAYER_AVATAR,
                        "undead" => a.flags |= FL_UNDEAD,
                        "skeleton" => a.flags |= FL_SKELETON,
                        "beast" => a.flags |= FL_BEAST,
                        "bgp_necro_minion" => a.flags |= FL_SUMMON | FL_UNDEAD,
                        _ => {}
                    }
                }
            }
            if cls_l.contains("lich") {
                a.flags |= FL_LICH | FL_UNDEAD;
                state.lich_deployed = 1;
            }
            a.will = a_val.get("will").and_then(|x| x.as_i64()).unwrap_or((a_val["props"]["brav"].as_i64().unwrap_or(50) - 20).max(0)) as i16;
            let mut has_bags_belts = false;
            if let Some(pks) = a_val.get("perks").and_then(|x| x.as_array()) {
                for pk in pks {
                    let ps = pk.as_str().unwrap_or("");
                    if ps == "perk.bags_and_belts" {
                        has_bags_belts = true;
                    }
                    a.perks |= perk_str_to_bit(ps);
                    a.perks2 |= perk2_str_to_bit(ps);
                    if ps == "perk.rf_fencer" {
                        a.passing_step_cfg &= !PSCFG_REQ_CUTTING;
                    } else if ps == "perk.rf_swordmaster_blade_dancer" {
                        a.passing_step_cfg &= !PSCFG_REQ_OFFHAND_FREE;
                    } else if ps == "perk.inspiring_presence" {
                        a.inspiring_presence = a.inspiring_presence.max(1);
                    }
                }
            }
            if a_val.get("unlifeSpent").or_else(|| a_val.get("unlUsed")).and_then(|x| x.as_bool()).unwrap_or(false) {
                a.unlife_used = 1;
            }
            a.decisive_stacks = a_val
                .get("decisive")
                .or_else(|| a_val.get("decSt"))
                .and_then(|x| x.as_u64())
                .unwrap_or(0)
                .min(3) as u8;
            if let Some(efs) = a_val.get("effects").and_then(|x| x.as_array()) {
                for ef in efs {
                    let es = ef.as_str().unwrap_or("");
                    a.effects |= eff_str_to_bit(es);
                    a.effects2 |= eff2_str_to_bit(es);
                    a.perks2 |= perk2_str_to_bit(es);
                }
            }
            if (a.effects & EFF_CHAMPION) != 0 {
                a.flags |= FL_HVT_ELITE;
                if a_val["paleOathChamp"].as_bool().unwrap_or(false) || a.is_lich() {
                    a.pale.oath_champ = true;
                }
            }

            a.hp = a_val["hp"].as_i64().unwrap_or(60) as i16;
            a.hp_max = a_val["hpMax"].as_i64().unwrap_or(a.hp as i64).max(1) as i16;
            a.fat = a_val["fat"].as_i64().unwrap_or(0) as i16;
            a.fat_max = a_val["fatMax"].as_i64().unwrap_or(100).max(1) as i16;
            a.fat_rec = a_val["fatRec"].as_i64().unwrap_or(15) as i16;
            a.ap = a_val["ap"].as_i64().unwrap_or(9) as i16;
            a.ap_max = a_val["apMax"].as_i64().unwrap_or(9) as i16;
            a.morale = a_val["morale"].as_i64().unwrap_or(MORALE_STEADY as i64) as i8;
            a.vision = a_val["vision"].as_i64().unwrap_or(7) as i8;
            a.ideal_range = a_val["idealRange"].as_i64().unwrap_or(1) as i8;

            let props = &a_val["props"];
            let bprops = &a_val["baseProps"];
            if state.map.is_night && (a.flags & FL_UNDEAD) == 0 && (a.effects & EFF_SPECIAL_NIGHT) == 0 {
                a.effects |= EFF_SPECIAL_NIGHT;
                a.vision = (a.vision - 2).max(1);
            }
            let p_msk = props["msk"].as_i64().or_else(|| bprops["msk"].as_i64()).unwrap_or(60) as i32;
            let p_rsk = props["rsk"].as_i64().or_else(|| bprops["rsk"].as_i64()).unwrap_or(40) as i32;
            let p_mdef = props["mdef"].as_i64().or_else(|| bprops["mdef"].as_i64()).unwrap_or(5) as i32;
            let p_rdef = props["rdef"].as_i64().or_else(|| bprops["rdef"].as_i64()).unwrap_or(5) as i32;
            let b_msk = bprops["msk"].as_i64().unwrap_or(p_msk as i64) as i32;
            let b_rsk = bprops["rsk"].as_i64().unwrap_or(p_rsk as i64) as i32;
            let b_mdef = bprops["mdef"].as_i64().unwrap_or(p_mdef as i64) as i32;
            let b_rdef = bprops["rdef"].as_i64().unwrap_or(p_rdef as i64) as i32;

            a.msk = p_msk as i16;
            a.rsk = p_rsk as i16;
            a.mdef = p_mdef as i16;
            a.rdef = p_rdef as i16;
            a.base_mdef = b_mdef as i16;
            a.base_rdef = b_rdef as i16;
            a.brav = props["brav"].as_i64().unwrap_or(50) as i16;
            a.base_init = bprops["init"].as_i64().unwrap_or(100) as i16;
            a.init = props["init"].as_i64().unwrap_or((a.base_init - a.fat) as i64) as i16;
            a.dmg_min = props["dmgMin"].as_i64().unwrap_or(20) as i16;
            a.dmg_max = props["dmgMax"].as_i64().unwrap_or(35) as i16;
            a.arm_mult = props["dmgArmMult"].as_f64().unwrap_or(1.0) as f32;
            a.dmg_reg_mult = props["dmgRegMult"].as_f64().unwrap_or(1.0) as f32;
            a.dmg_tot_mult = props["dmgTotMult"].as_f64().unwrap_or(1.0) as f32;
            a.melee_mult = props["meleeMult"].as_f64().unwrap_or(1.0) as f32;
            a.ranged_mult = props["rangedMult"].as_f64().unwrap_or(1.0) as f32;
            a.dir_mult = props["dirMult"].as_f64().unwrap_or(1.0) as f32;
            a.dir_add = props["dirAdd"].as_f64().unwrap_or(0.0) as f32;
            a.dir_melee_add = props["dirMeleeAdd"].as_f64().unwrap_or(0.0) as f32;
            a.dir_ranged_add = props["dirRangedAdd"].as_f64().unwrap_or(0.0) as f32;
            a.recv_tot = props["recvTot"].as_f64().unwrap_or(1.0) as f32;
            a.recv_reg = props["recvReg"].as_f64().unwrap_or(1.0) as f32;
            a.recv_arm = props["recvArm"].as_f64().unwrap_or(1.0) as f32;
            a.recv_melee = props["recvMelee"].as_f64().unwrap_or(1.0) as f32;
            a.recv_ranged = props["recvRanged"].as_f64().unwrap_or(1.0) as f32;
            a.head_chance = props["headChance"].as_i64().unwrap_or(25) as i16;
            a.head_mult = props["headMult"].as_f64().unwrap_or(1.5) as f32;
            a.reach = props["reach"].as_i64().unwrap_or(6) as i8;
            a.base_reach = bprops["reach"].as_i64().unwrap_or(2) as i8;
            a.tgt_attr = props["tgtAttr"].as_f64().unwrap_or(1.0) as f32;
            a.off_ri = props["offRI"].as_i64().unwrap_or(0) as i8;
            a.def_ri = props["defRI"].as_i64().unwrap_or(0) as i8;
            a.bonus_ra = props["bonusRA"].as_i64().unwrap_or(0) as i8;
            a.aff_reach = if props["affReach"].as_bool().unwrap_or(true) { 1 } else { 0 };
            a.surr_bonus = props["surrBonus"].as_f64().unwrap_or(5.0) as f32;
            a.surr_def = props["surrDef"].as_f64().unwrap_or(0.0) as f32;
            if props["immStun"].as_bool().unwrap_or(false) { a.flags |= FL_IMM_STUN; }
            if props["immKB"].as_bool().unwrap_or(false) { a.flags |= FL_IMM_KB; }
            if props["immRoot"].as_bool().unwrap_or(false) { a.flags |= FL_IMM_ROOT; }
            if props["immDisarm"].as_bool().unwrap_or(false) { a.flags |= FL_IMM_DISARM; }
            if props["immBleed"].as_bool().unwrap_or(false) { a.flags |= FL_IMM_BLEED; }
            if props["immDaze"].as_bool().unwrap_or(false) { a.flags2 |= FL2_IMM_DAZE; }
            if props["specShield"].as_bool().unwrap_or(false) { a.perks |= PERK_SHIELD_MASTERY; }

            // Natural BaseProperties armor (e.g. Unhold / Graft) + equipped armor
            let nat_body = bprops["bodyArm"].as_i64().unwrap_or(0).max(0) as i16;
            let nat_head = bprops["headArm"].as_i64().unwrap_or(0).max(0) as i16;
            let nat_body_max = bprops["bodyArmMax"].as_i64().unwrap_or(nat_body as i64).max(nat_body as i64) as i16;
            let nat_head_max = bprops["headArmMax"].as_i64().unwrap_or(nat_head as i64).max(nat_head as i64) as i16;
            a.body_arm = nat_body;
            a.body_arm_max = nat_body_max;
            a.head_arm = nat_head;
            a.head_arm_max = nat_head_max;

            let items = &a_val["items"];
            let mut arm_stam = 0i32;
            let mut tot_eq_stam = 0i32;
            if let Some(bd) = items.get("body").and_then(|x| x.as_object()) {
                let c = bd.get("cond").and_then(|x| x.as_i64()).unwrap_or(0) as i16;
                let cm = bd.get("condMax").and_then(|x| x.as_i64()).unwrap_or(c as i64) as i16;
                a.body_arm += c;
                a.body_arm_max += cm;
                let sm = bd.get("stamMod").and_then(|x| x.as_i64()).unwrap_or(0).abs() as i32;
                arm_stam += sm;
                tot_eq_stam += sm;
                let bd_id = bd.get("id").and_then(|x| x.as_str());
                if bd_id == Some("armor.pale_crusader_eternal_plate") {
                    a.effects2 |= EFF2_ETERNAL_PLATE;
                } else if bd_id == Some("armor.pale_crusader_judgement_coat") {
                    a.effects2 |= EFF2_CRUS_JUDGEMENT_COAT;
                } else if bd_id == Some("armor.pale_crusader_cardinal_vestment") {
                    a.effects2 |= EFF2_CRUS_CARDINAL_VEST;
                }
            }
            if let Some(hd) = items.get("head").and_then(|x| x.as_object()) {
                let c = hd.get("cond").and_then(|x| x.as_i64()).unwrap_or(0) as i16;
                let cm = hd.get("condMax").and_then(|x| x.as_i64()).unwrap_or(c as i64) as i16;
                a.head_arm += c;
                a.head_arm_max += cm;
                let sm = hd.get("stamMod").and_then(|x| x.as_i64()).unwrap_or(0).abs() as i32;
                arm_stam += sm;
                tot_eq_stam += sm;
            }
            if let Some(mn) = items.get("main").and_then(|x| x.as_object()) {
                tot_eq_stam += mn.get("stamMod").and_then(|x| x.as_i64()).unwrap_or(0).abs() as i32;
                if mn.get("is2H").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_2H; }
                if mn.get("isRanged").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_RANGED; }
                if mn.get("isBow").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_BOW; }
                if mn.get("isXbow").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_XBOW; }
                if mn.get("isThrow").and_then(|x| x.as_bool()).unwrap_or(false) { a.flags |= FL_IS_THROW; }
                if mn.get("isLoaded").and_then(|x| x.as_bool()).unwrap_or(true) { a.flags |= FL_IS_LOADED; }
                if a.dmg_min <= 1 && a.dmg_max <= 1 {
                    a.dmg_min = mn.get("dmgMin").and_then(|x| x.as_i64()).unwrap_or(20) as i16;
                    a.dmg_max = mn.get("dmgMax").and_then(|x| x.as_i64()).unwrap_or(35) as i16;
                }
                a.acc_add = mn.get("accAdd").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
                a.ammo = mn.get("ammo").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
                if let Some(sd) = mn.get("shieldDmg").and_then(|x| x.as_i64()) {
                    if sd > 0 { a.sh_dmg = sd as i16; }
                }
                if let Some(id_s) = mn.get("id").and_then(|x| x.as_str()) {
                    if id_s.contains("fencing") {
                        a.flags2 |= FL2_FENCING_SWORD;
                    }
                    if id_s.contains("banner") || id_s.contains("standard") {
                        a.flags2 |= FL2_HAS_BANNER;
                    }
                    if id_s == "weapon.pale_crusader_dawnstar_sword" {
                        a.effects2 |= EFF2_DAWNSTAR_SWORD;
                    }
                }
                if let Some(am) = mn.get("armMult").and_then(|x| x.as_f64()) {
                    if am > 0.05 { a.arm_mult = am as f32; }
                }
                if let Some(dm) = mn.get("dirMult").and_then(|x| x.as_f64()) {
                    if dm > 0.0 { a.dir_mult = dm as f32; }
                }
                if let Some(wts) = mn.get("wepTypes").and_then(|x| x.as_array()) {
                    for wt in wts {
                        match wt.as_str().unwrap_or("") {
                            "Polearm" => a.flags |= FL_HAS_POLEARM_WEP,
                            "Cleaver" => a.flags |= FL_HAS_CLEAVER_WEP,
                            "Mace" => a.flags2 |= FL2_HAS_MACE_WEP,
                            "Hammer" => a.flags2 |= FL2_HAS_HAMMER_WEP,
                            "Sword" => a.flags2 |= FL2_HAS_SWORD_WEP,
                            "Spear" => a.flags2 |= FL2_HAS_SPEAR_WEP,
                            "Flail" => a.flags2 |= FL2_HAS_FLAIL_WEP,
                            "Firearm" => a.flags2 |= FL2_HAS_FIREARM,
                            "Dagger" => a.flags2 |= FL2_HAS_DAGGER_WEP,
                            _ => {}
                        }
                    }
                }
            }
            if let Some(am_o) = items.get("ammo").and_then(|x| x.as_object()) {
                let q = am_o.get("ammo").and_then(|x| x.as_i64()).unwrap_or(0) as i8;
                if q > a.ammo { a.ammo = q; }
            }
            let mut has_off_net_item = false;
            if let Some(of) = items.get("off").and_then(|x| x.as_object()) {
                tot_eq_stam += of.get("stamMod").and_then(|x| x.as_i64()).unwrap_or(0).abs() as i32;
                if of.get("isShield").and_then(|x| x.as_bool()).unwrap_or(false) {
                    a.flags |= FL_HAS_SHIELD;
                    a.sh_cond = of.get("cond").and_then(|x| x.as_i64()).unwrap_or(32) as i16;
                    a.sh_mdef = of.get("mdef").and_then(|x| x.as_i64()).unwrap_or(15) as i16;
                    a.sh_rdef = of.get("rdef").and_then(|x| x.as_i64()).unwrap_or(15) as i16;
                } else if of.get("id").and_then(|x| x.as_str()).is_some_and(|s| s.to_lowercase().contains("throwing_net")) {
                    has_off_net_item = true;
                }
            }
            if let Some(ac) = items.get("acc").and_then(|x| x.as_object()) {
                tot_eq_stam += ac.get("stamMod").and_then(|x| x.as_i64()).unwrap_or(0).abs() as i32;
            }
            let base_s = bprops.get("stam").and_then(|x| x.as_i64()).unwrap_or((a.fat_max as i64) + (tot_eq_stam as i64)) as f32;
            a.base_stamina = base_s.round().max(1.0) as i16;
            if (a.perks & PERK_NIMBLE) != 0 {
                let thr = (0.15 * base_s).max(15.0);
                let over = ((arm_stam as f32) - thr).max(0.0);
                a.nimble_hp = (0.50 + over.powf(1.23) * 0.01).min(1.0);
                a.nimble_arm = (0.75 + over.powf(1.23) * 0.01).min(1.0);
            }
            if (a.perks & PERK_POISE) != 0 {
                let thr = (0.30 * base_s).max(35.0);
                let over = ((arm_stam as f32) - thr).max(0.0);
                a.poise_hp = (0.70 + over.powf(1.23) * 0.01).min(1.0);
                a.poise_arm = (0.80 + over.powf(1.23) * 0.01).min(1.0);
            }

            // Exact R1 stat unbaking matching `engine.py:1312-1325, 1548-1587`!
            let stam_init_pen = tot_eq_stam.max((base_s as i32) - (a.fat_max as i32));
            let r1_init_eff = if (a.init as i32) >= (a.base_init as i32) {
                ((a.init as i32) - stam_init_pen).max(0)
            } else {
                a.init as i32
            };
            let mut fat_init_m = 1.0f32;
            if a.is_uc_deathless() {
                fat_init_m = 0.0;
            } else {
                if (a.perks & PERK_RELENTLESS) != 0 { fat_init_m *= 0.50; }
                if (a.perks2 & PERK2_SKIRMISHER) != 0 { fat_init_m *= 0.50; }
            }
            a.set_init_base((r1_init_eff as f32) + (a.fat as f32) * fat_init_m);
            a.r1_dodge_bonus = if (a.perks & PERK_DODGE) != 0 {
                ((r1_init_eff.max(0) as f32) * 0.15).floor() as i16
            } else {
                0
            };
            let (sh_m0, sh_r0) = a.shield_live_def();
            a.r1_sh_mdef = sh_m0 as i16;
            a.r1_sh_rdef = sh_r0 as i16;
            let r1_mor = a.morale_mult();
            let r1_ch = if (a.effects & EFF_CHAMPION) != 0 { 1.15 } else { 1.0 };
            a.weaken_turns = a_val["wkTurns"].as_i64().unwrap_or(0).clamp(0, 20) as i8;
            if a.weaken_turns > 0 {
                a.weaken_penalty = a_val["wkPenalty"].as_i64().unwrap_or(2).clamp(0, 100) as i8;
            }
            a.prey_turns = a_val["preyT"].as_i64().unwrap_or(0).clamp(0, 20) as i8;
            a.wight_order = a_val["effects"].as_array().is_some_and(|effects| effects.iter().any(|id| id.as_str() == Some("effects.pale_wight_order")));
            a.r1_msk_unbaked = unbake_r1_stat(p_msk, b_msk, r1_mor * r1_ch)
                + f32::from(a.weaken_penalty) - if a.wight_order { 10.0 } else { 0.0 };
            a.r1_rsk_unbaked = unbake_r1_stat(p_rsk, b_rsk, r1_mor * r1_ch) + f32::from(a.weaken_penalty);
            a.r1_mdef_unbaked = unbake_r1_stat(p_mdef, b_mdef, r1_mor) + f32::from(a.weaken_penalty);
            a.r1_rdef_unbaked = unbake_r1_stat(p_rdef, b_rdef, r1_mor);
            // Unbake R1 Shield Sergeant auto-shieldwall from `r1_mdef_unbaked`/`r1_rdef_unbaked`
            if (a.effects & EFF_SHIELDWALL) != 0 && a.has_shield() {
                let sm = if (a.perks & PERK_SHIELD_MASTERY) != 0 { 1.25 } else { 1.0 };
                let dm = a.champion_def_mult();
                let sub_m = ((a.sh_mdef as f32 * sm).floor() * dm).floor();
                let sub_r = ((a.sh_rdef as f32 * sm).floor() * dm).floor();
                a.r1_mdef_unbaked = (a.r1_mdef_unbaked - sub_m).max(a.base_mdef as f32);
                a.r1_rdef_unbaked = (a.r1_rdef_unbaked - sub_r).max(a.base_rdef as f32);
            }
            let mut bag_len: usize = 0;
            if let Some(bg) = items.get("bag").and_then(|x| x.as_array()) {
                bag_len = bg.len();
                for bi in bg {
                    let bid = bi.get("id").and_then(|x| x.as_str()).unwrap_or("").to_lowercase();
                    if bid.contains("throwing_net") { a.flags |= FL_BAG_NET; }
                    if bid.contains("whip") { a.flags |= FL_BAG_WHIP; }
                    if bid.contains("billhook") || bid.contains("pike") || bid.contains("pole") || bid.contains("warscythe") || bid.contains("halberd") { a.flags |= FL_BAG_POLEARM; }
                    if bid.contains("javelin") || bid.contains("throwing_axe") || bid.contains("throwing_spear") { a.flags |= FL_BAG_JAVELIN; }
                    if bid.contains("throwing_axe") && bi.get("ammo").and_then(|x| x.as_i64()).unwrap_or(1) > 0 { a.flags2 |= FL2_BAG_THROW_AXE; }
                    if (bid.contains("dagger") || bid.contains("rondel") || bid.contains("qatal")) && !bid.contains("shield") { a.flags2 |= FL2_BAG_DAGGER; }
                    if bid.contains("handgonne") && bi.get("isLoaded").and_then(|x| x.as_bool()).unwrap_or(true) { a.flags2 |= FL2_BAG_HANDGONNE; }
                    if bi.get("isMelee").and_then(|x| x.as_bool()).unwrap_or(false) && !bi.get("is2H").and_then(|x| x.as_bool()).unwrap_or(false) {
                        a.flags |= FL_BAG_1H_MELEE;
                    }
                    let b_kind = if bid.contains("handgonne") || bid.contains("firelance") {
                        BAG_WEP_HANDGONNE
                    } else if bid.contains("billhook") || bid.contains("pike") || bid.contains("pole") || bid.contains("warscythe") || bid.contains("halberd") {
                        BAG_WEP_REACH_2H
                    } else if bid.contains("javelin") || bid.contains("throwing_axe") || bid.contains("throwing_spear") {
                        BAG_WEP_THROWING
                    } else if (bid.contains("dagger") || bid.contains("rondel") || bid.contains("qatal")) && !bid.contains("shield") {
                        BAG_WEP_DAGGER
                    } else if bid.contains("whip") {
                        BAG_WEP_WHIP
                    } else if bi.get("isMelee").and_then(|x| x.as_bool()).unwrap_or(false) {
                        BAG_WEP_OTHER_MELEE
                    } else {
                        BAG_WEP_EMPTY
                    };
                    if b_kind != BAG_WEP_EMPTY && (a.n_bag_weapons as usize) < MAX_BAG_WEAPON_SLOTS {
                        let b_2h = bi.get("is2H").and_then(|x| x.as_bool()).unwrap_or(matches!(b_kind, BAG_WEP_REACH_2H | BAG_WEP_HANDGONNE));
                        let b_rng = bi.get("isRanged").and_then(|x| x.as_bool()).unwrap_or(matches!(b_kind, BAG_WEP_THROWING | BAG_WEP_HANDGONNE));
                        let b_ld = bi.get("isLoaded").and_then(|x| x.as_bool()).unwrap_or(b_kind == BAG_WEP_HANDGONNE);
                        let (b_ap, b_fat, b_rmin, b_rmax, b_hb, def_dmin, def_dmax, def_am, def_dm) = match b_kind {
                            BAG_WEP_REACH_2H => (5, 12, 1, 2, 5, 55, 85, 130, 30),
                            BAG_WEP_THROWING => (4, 10, 2, 4, 20, 35, 50, 95, 45),
                            BAG_WEP_DAGGER => (4, 12, 1, 1, 0, 20, 40, 70, 20),
                            BAG_WEP_HANDGONNE => (3, 4, 1, 2, 0, 35, 75, 90, 25),
                            BAG_WEP_WHIP => (4, 12, 1, 3, 0, 15, 25, 25, 10),
                            _ => (if b_2h { 6 } else { 4 }, if b_2h { 15 } else { 10 }, 1, 1, 0, 35, 55, 100, 30),
                        };
                        let dmin = bi.get("dmgMin").and_then(|x| x.as_i64()).unwrap_or(def_dmin).clamp(1, 300) as i16;
                        let dmax = bi.get("dmgMax").and_then(|x| x.as_i64()).unwrap_or(def_dmax).clamp(1, 350) as i16;
                        let am = bi.get("armMult").and_then(|x| x.as_f64()).map(|v| (v * 100.0).round() as i64).unwrap_or(def_am).clamp(10, 255) as u8;
                        let dm = bi.get("dirMult").and_then(|x| x.as_f64()).map(|v| (v * 100.0).round() as i64).unwrap_or(def_dm).clamp(0, 100) as u8;
                        let is_tspear = bid.contains("throwing_spear");
                        let ammo = bi.get("ammo").and_then(|x| x.as_u64()).unwrap_or(if is_tspear { 1 } else if b_kind == BAG_WEP_THROWING { 5 } else { 0 }).min(30) as u8;
                        let bfl = (if b_2h { BAG_FL_2H } else { 0 })
                            | (if b_rng { BAG_FL_RANGED } else { 0 })
                            | (if b_ld { BAG_FL_LOADED } else { 0 })
                            | (if b_kind == BAG_WEP_HANDGONNE { BAG_FL_AOE } else { 0 })
                            | (if is_tspear { BAG_FL_SHIELD_BREAK } else { 0 });
                        let b_make = BagWeaponSlot::make_of(if bid.contains("throwing_axe") { 1 << 9 } else { 0 }, None);
                        a.push_bag_weapon(BagWeaponSlot {
                            kind: b_kind, ap_cost: b_ap, fat_cost: b_fat, min_r: b_rmin, max_r: b_rmax,
                            hit_bonus: b_hb, dmg_min: dmin, dmg_max: dmax, arm_mult_pct: am, dir_mult_pct: dm,
                            ammo, flags: bfl, make: b_make,
                        });
                    }
                }
            }
            let max_bag_slots: usize = if has_bags_belts { 4 } else { 2 };
            if has_off_net_item && bag_len < max_bag_slots {
                a.flags2 |= FL2_HAS_OFFHAND_NET;
            }

            // Skills & primary attack profile
            let mut set_primary = false;
            if let Some(sks) = a_val.get("skills").and_then(|x| x.as_array()) {
                for sk in sks {
                    let sid = sk["id"].as_str().unwrap_or("");
                    let is_atk = sk["isAtk"].as_bool().unwrap_or(false);
                    let is_rng = sk["isRanged"].as_bool().unwrap_or(false);
                    let is_aoe = sk["isAoE"]
                        .as_bool()
                        .or_else(|| sk["isAOE"].as_bool())
                        .unwrap_or(false);
                    match sid {
                        "actives.aimed_shot" => a.skills |= SK_AIMED_SHOT,
                        "actives.reload_bolt" | "actives.reload_handgonne" => a.skills |= SK_RELOAD,
                        "actives.knock_out" | "actives.strike_down" => a.skills |= SK_STUN,
                        "actives.disarm" => a.skills |= SK_DISARM,
                        "actives.throw_net" => a.skills |= SK_THROW_NET,
                        "actives.knock_back" => a.skills |= SK_KNOCK_BACK,
                        "actives.repel" => a.skills |= SK_KNOCK_BACK | SK_REPEL,
                        "actives.rf_pummel" => a.skills |= SK_KNOCK_BACK | SK_PUMMEL,
                        "actives.rf_shield_bash" => a.skills |= SK_SHIELD_BASH,
                        "actives.split_shield" => a.skills |= SK_SPLIT_SHIELD,
                        "actives.rf_pocket_sand_skill" => {
                            a.skills |= SK_POCKET_SAND;
                            let default_u = (if has_bags_belts { 4usize } else { 2usize }).saturating_sub(bag_len).max(1) as u64;
                            a.pocket_sand_uses = sk.get("remUses").and_then(|x| x.as_u64()).unwrap_or(default_u).min(8) as u8;
                        }
                        "actives.throw_dirt" => a.skills |= SK_THROW_DIRT,
                        "actives.rf_passing_step" => a.skills |= SK_PASSING_STEP,
                        "actives.rf_hold_steady" => a.skills |= SK_HOLD_STEADY,
                        "actives.root" => a.skills |= SK_SHAMAN_ROOT,
                        "actives.insects" | "actives.insect_swarm" => a.skills |= SK_INSECTS,
                        "actives.goblin_whip" => a.skills |= SK_GOBLIN_WHIP,
                        "actives.fire_handgonne" => { a.skills |= SK_FIRE_HANDGONNE; a.flags2 |= FL2_HAS_FIREARM; },
                        "actives.fire_mortar" => { a.skills |= SK_FIRE_MORTAR; a.mortar_loaded = 1; },
                        "actives.load_mortar" => a.skills |= SK_LOAD_MORTAR,
                        "actives.hook" => {
                            a.skills |= SK_HOOK;
                            a.hook_ap = sk["ap"].as_i64().unwrap_or(5).clamp(1, 9) as i8;
                            a.hook_fat = sk["fat"].as_i64().unwrap_or(if (a.perks & PERK_MAST_POLEARM) != 0 { 19 } else { 25 }).clamp(0, 40) as i8;
                        }
                        "actives.shieldwall" => a.skills |= SK_SHIELDWALL,
                        "actives.spearwall" => a.skills |= SK_SPEARWALL,
                        "actives.indomitable" => a.skills |= SK_INDOMITABLE,
                        "actives.adrenaline" => a.skills |= SK_ADRENALINE,
                        "actives.rotation" => a.skills |= SK_ROTATION,
                        "actives.recover" => a.skills |= SK_RECOVER,
                        "actives.rf_take_aim" => a.skills |= SK_TAKE_AIM,
                        "actives.decapitate" => a.skills |= SK_DECAPITATE,
                        "actives.shatter" | "actives.swing" | "actives.rf_cleaving_swing" | "actives.sweep" => a.skills |= SK_AOE_SWEEP,
                        "actives.split" | "actives.rf_cleaving_split" | "actives.split_axe" | "actives.ignite_firelance" => a.skills |= SK_AOE_SPLIT,
                        "actives.thresh" | "actives.round_swing" => a.skills |= SK_AOE_THRESH_REAP,
                        "actives.reap" => {
                            a.skills |= SK_AOE_THRESH_REAP;
                            a.flags2 |= FL2_AOE_IS_REAP;
                        }
                        "actives.rf_swordmaster_charge" => {
                            a.skills |= SK_JUGGERNAUT_CHARGE;
                            a.perks2 |= PERK2_JUGGERNAUT;
                        }
                        "actives.fling_back" => a.skills |= SK_FLING_BACK,
                        "actives.charge" => a.flags2 |= FL2_HAS_CHARGE,
                        "actives.line_breaker" | "actives.rf_line_breaker" | "actives.rf_line_breaker_onslaught" => a.flags2 |= FL2_HAS_LINE_BREAKER,
                        "actives.warcry" => a.flags2 |= FL2_HAS_WARCRY,
                        "actives.web" => a.skills |= SK_WEB,
                        "actives.raise_undead" => a.skills |= SK_RAISE_UNDEAD,
                        "actives.bgp_necro_raise" => {
                            a.skills |= SK_BGP_RAISE;
                            a.raise_ap = sk["ap"].as_i64().unwrap_or(3).clamp(1, 9) as i8;
                            a.raise_fat = sk["fat"].as_i64().unwrap_or(14).clamp(0, 40) as i8;
                            a.raise_range = sk["maxR"].as_i64().unwrap_or(99).clamp(1, 99) as i8;
                        }
                        "actives.pale_summon_skeleton" => a.skills |= SK_SUMMON_SKEL,
                        "actives.pale_summon_zombie" => a.skills |= SK_SUMMON_ZOMBIE,
                        "actives.bgp_corpse_explosion" => a.skills |= SK_CORPSE_EXP,
                        "actives.bgp_necro_curse_of_ages" => a.skills |= SK_CURSE_AGES,
                        "actives.bgp_necro_infusion" => a.skills |= SK_INFUSE,
                        "actives.bgp_necro_flesh_reforge" => {
                            a.skills |= SK_FLESH_REFORGE;
                            a.reforge_ap = sk["ap"].as_i64().unwrap_or(4).clamp(1, 9) as i8;
                            a.reforge_fat = sk["fat"].as_i64().unwrap_or(15).clamp(0, 40) as i8;
                            a.reforge_range = sk["maxR"].as_i64().unwrap_or(5).clamp(1, 9) as i8;
                        }
                        "actives.unleash_companion" if (a.flags & FL_CHIEF) != 0 => {
                            a.skills |= SK_UNLEASH_LICH;
                            a.flags2 |= FL2_HAS_UNLEASH_PET;
                            if !a.pet_profile.is_present() {
                                a.pet_profile = PetSpawnProfile::from_kind(PetTemplateKind::UndeadLichGuard);
                            }
                        }
                        "actives.unleash_companion" => {
                            a.flags2 |= FL2_HAS_UNLEASH_PET;
                            if !a.pet_profile.is_present() {
                                a.pet_profile = PetSpawnProfile::from_kind(PetTemplateKind::Wardog);
                            }
                        }
                        "actives.footwork" => a.skills |= SK_FOOTWORK,
                        "actives.rf_arrow_to_the_knee" => a.skills |= SK_ARROW_KNEE,
                        "actives.rf_cover_ally" => a.skills |= SK_COVER_ALLY,
                        "actives.puncture" => {
                            a.skills |= SK_PUNCTURE;
                            a.puncture_ap = sk["ap"].as_i64().unwrap_or(4).clamp(1, 9) as i8;
                            a.puncture_fat = sk["fat"].as_i64().unwrap_or(20).clamp(0, 50) as i8;
                        }
                        "actives.riposte" => a.skills |= SK_RIPOSTE,
                        "actives.rally_the_troops" => a.skills |= SK_RALLY,
                        "actives.horrific_scream" => a.flags2 |= FL2_HAS_HORRIFIC_SCREAM,
                        "actives.horror" => a.push_skill_slot(SkillSlot {
                            ssid: SSID_HORROR,
                            ap_cost: sk["ap"].as_i64().unwrap_or(6).clamp(1, 9) as i8,
                            fat_cost: sk["fat"].as_i64().unwrap_or(0).clamp(0, 40) as i8,
                            min_r: 1,
                            max_r: sk["maxR"].as_i64().unwrap_or(8).clamp(1, 12) as i8,
                            hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 0,
                            flags: SSLOT_FL_MORALE | SSLOT_FL_USABLE, dir_mult_pct: 0, sec_flags: 0,
                        }),
                        "actives.miasma" => a.push_skill_slot(SkillSlot {
                            ssid: SSID_MIASMA,
                            ap_cost: sk["ap"].as_i64().unwrap_or(6).clamp(1, 9) as i8,
                            fat_cost: sk["fat"].as_i64().unwrap_or(0).clamp(0, 40) as i8,
                            min_r: 1,
                            max_r: sk["maxR"].as_i64().unwrap_or(8).clamp(1, 12) as i8,
                            hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 0,
                            flags: SSLOT_FL_AOE | SSLOT_FL_USABLE, dir_mult_pct: 0, sec_flags: 0,
                        }),
                        "actives.spider_bite" | "actives.webknecht_bite" => a.skills |= SK_SPIDER_BITE,
                        "actives.hyena_bite" => a.skills |= SK_HYENA_BITE,
                        "actives.pale_weaken" => {
                            a.skills |= SK_PALE_WEAKEN;
                            let mh_id = items.get("main").and_then(|x| x.get("id")).and_then(Value::as_str);
                            let wk_rng_opt = sk["maxR"].as_i64();
                            a.weaken_aoe = match sk["wkAOE"].as_bool().or_else(|| sk["scourge"].as_bool()) {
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
                            a.weaken_ap = sk["ap"].as_i64().unwrap_or(if a.weaken_aoe { 4 } else { 5 }).clamp(0, 9) as i8;
                            a.weaken_range = wk_rng_opt.unwrap_or(if a.weaken_aoe { 6 } else { 5 }).clamp(2, 99) as i8;
                            a.weaken_fat = sk["bFat"].as_i64().or_else(|| sk["fat"].as_i64()).filter(|&fat| fat >= 0).unwrap_or(12).clamp(0, 40) as i8;
                            if sk["used"].as_bool().unwrap_or(false) {
                                a.weaken_cast_round = state.round.max(1);
                            }
                        }
                        "actives.pale_nether_step" => a.skills |= SK_PALE_NETHER_STEP,
                        "actives.pale_banshee_wail" => a.skills |= SK_PALE_BANSHEE_WAIL,
                        "actives.pale_horrific_wail" => a.skills |= SK_PALE_HORRIFIC_WAIL,
                        "actives.pale_ghost_touch" => a.skills |= SK_PALE_GHOST_TOUCH,
                        "actives.grant_night_vision" => {
                        a.night_vision_spent = sk["used"].as_bool().unwrap_or(false);
                        a.push_skill_slot(SkillSlot { ssid: SSID_GRANT_NIGHT_VISION, ap_cost: 3, fat_cost: 5,
                            min_r: 1, max_r: 7, ..SkillSlot::default() });
                    }
                    "actives.pale_corpse_shot" => {
                            a.skills |= SK_PALE_CORPSE_SHOT;
                            a.cshot_fat = sk["fat"].as_i64().unwrap_or(20).clamp(0, 40) as i8;
                        }
                        "actives.pale_soul_strike" => a.skills |= SK_PALE_SOUL_STRIKE,
                        "actives.pale_soul_chain" => a.skills |= SK_PALE_SOUL_CHAIN,
                        "actives.pale_soul_bind" => a.skills |= SK_PALE_SOUL_BIND,
                        "actives.possess_undead" => {
                            a.skills |= SK_POSSESS;
                            a.possess_ap = sk["ap"].as_i64().unwrap_or(4).clamp(1, 9) as i8;
                            a.possess_fat = sk["fat"].as_i64().unwrap_or(16).clamp(0, 40) as i8;
                            a.possess_range = sk["maxR"].as_i64().unwrap_or(99).clamp(1, 99) as i8;
                        }
                        _ => {}
                    }
                    let tac_b = tac_bit_from_sid(sid);
                    if tac_b != 0 {
                        a.tac_abil_mask |= tac_b;
                    }
                    let bomb_b = bomb_bit_from_sid(sid);
                    if bomb_b != 0 {
                        a.bomb_mask |= bomb_b;
                    }
                    if matches!(sid, "actives.rf_dynamic_duo_shuffle" | "actives.barbarian_fury") {
                        a.skills |= SK_ROTATION;
                    } else if sid == "actives.bgp_feint" {
                        a.tac_abil_mask |= TAC_BGP_FEINT;
                    } else if sid == "actives.rf_gain_ground" {
                        a.tac_abil_mask |= TAC_RF_GAIN_GROUND;
                    } else if sid == "actives.rf_move_under_cover" {
                        a.tac_abil_mask |= TAC_RF_MOVE_UNDER_COVER;
                    } else if sid == "actives.rf_swordmaster_kick" {
                        a.skills |= SK_KNOCK_BACK;
                    } else if sid == "actives.bgp_devastating_sweep" {
                        a.perks2 |= PERK2_BGP_DEVASTATING_BLOW;
                    } else if matches!(
                        sid,
                        "actives.unleash_wardog"
                            | "actives.unleash_armored_wardog"
                            | "actives.unleash_heavy_wardog"
                            | "actives.unleash_heavily_armored_wardog"
                            | "actives.unleash_hound"
                            | "actives.unleash_warhound"
                            | "actives.unleash_armored_warhound"
                            | "actives.unleash_heavy_warhound"
                            | "actives.unleash_heavily_armored_warhound"
                            | "actives.unleash_wolf"
                            | "actives.unleash_warwolf"
                            | "actives.unleash_wolfhound"
                            | "actives.unleash_direwolf"
                            | "actives.unleash_hyena"
                    ) {
                        a.flags2 |= FL2_HAS_UNLEASH_PET;
                        let pk = PetTemplateKind::from_tag_or_skill(sid);
                        if pk != PetTemplateKind::None {
                            a.pet_profile = PetSpawnProfile::from_kind_and_owner(pk, &a);
                        }
                    } else if matches!(sid, "actives.rf_swordmaster_push_through" | "actives.rf_swordmaster_push") {
                        a.flags2 |= FL2_HAS_LINE_BREAKER;
                    }
                    let mut sl_ssid = ssid_from_name(sid);
                    let mut sl_sec_fl = sec_flags_from_sid(sid);
                    if sid == "actives.rf_swordmaster_kick" {
                        sl_sec_fl |= 1;
                    }
                    if matches!(sl_ssid, SSID_PRIMARY_MELEE | SSID_PRIMARY_RANGED) && set_primary && !a.has_skill_slot(SSID_SECONDARY_ATTACK) {
                        sl_ssid = SSID_SECONDARY_ATTACK;
                    }
                    if sl_ssid != SSID_NONE && sl_ssid != SSID_PRIMARY_MELEE && sl_ssid != SSID_PRIMARY_RANGED {
                        let sh_rel = sk["shieldRel"].as_bool().or_else(|| sk["useSh"].as_bool()).unwrap_or(true);
                        let sl_fl = (if is_atk { SSLOT_FL_ATK } else { 0 })
                            | (if is_aoe { SSLOT_FL_AOE } else { 0 })
                            | (if is_rng { SSLOT_FL_RANGED } else { 0 })
                            | (if !sh_rel { SSLOT_FL_IGNORE_SH } else { 0 })
                            | SSLOT_FL_USABLE;
                        let dm_p = sk["dirMult"].as_f64().map(|v| (v * 100.0).round().clamp(0.0, 255.0) as u8).unwrap_or(0);
                        let raw_ap = sk["ap"].as_i64().unwrap_or(4);
                        let ap_cost = if is_zoc_strike(sl_ssid) {
                            raw_ap.clamp(0, 99) as i8
                        } else {
                            raw_ap.clamp(0, 12) as i8
                        };
                        a.push_skill_slot(
                            SkillSlot {
                                ssid: sl_ssid,
                                ap_cost,
                                fat_cost: sk["fat"].as_i64().unwrap_or(10).clamp(0, 80) as i8,
                                min_r: sk["minR"].as_i64().unwrap_or(1).clamp(0, 12) as i8,
                                max_r: sk["maxR"].as_i64().unwrap_or(1).clamp(0, 99) as i8,
                                hit_bonus: sk["hitBonus"].as_i64().or_else(|| sk["hitB"].as_i64()).unwrap_or(0).clamp(-30, 40) as i8,
                                dmg_mult_pct: if sid == "actives.bgp_devastating_blow" || sid == "actives.bgp_devastating_sweep" { 140 } else { 100 },
                                arm_mult_pct: if (sl_sec_fl & SEC_FL_MIN10_ARMOR_ONLY) != 0 { 200 } else { 0 },
                                flags: sl_fl,
                                dir_mult_pct: dm_p,
                                sec_flags: 0,
                            }
                            .with_sec_flags16(sl_sec_fl),
                        );
                    }
                    if is_atk && !is_aoe && sk["ap"].as_i64().unwrap_or(4) <= 12 && !is_zoc_strike(sl_ssid) && !matches!(sl_ssid, SSID_UPROOT..=SSID_KRAKEN_BITE | SSID_UC_BLOOD_FLIGHT..=SSID_UC_WAVE_OF_TERROR) && !matches!(sid, "actives.knock_out" | "actives.strike_down" | "actives.disarm" | "actives.knock_back" | "actives.rf_swordmaster_kick" | "actives.hook" | "actives.repel" | "actives.decapitate" | "actives.aimed_shot" | "actives.split_shield" | "actives.rf_arrow_to_the_knee" | "actives.crush_armor" | "actives.demolish_armor" | "actives.deathblow" | "actives.lash" | "actives.rf_lash_pole" | "actives.hail" | "actives.pound" | "actives.gash" | "actives.rf_gouge" | "actives.rupture" | "actives.lunge" | "actives.rf_halberd_sunder" | "actives.rf_sword_thrust" | "actives.estoc_stab" | "actives.bgp_devastating_blow" | "actives.rf_deep_impact" | "actives.rf_flaming_arrows" | "actives.puncture" | "actives.rf_shield_bash" | "actives.rf_pummel" | "actives.pale_crusader_sanctify" | "actives.pale_crusader_holy_smite") {
                        if !set_primary || (a.is_ranged() && is_rng) {
                            set_primary = true;
                            if sid == "actives.gorge" { a.set_gorge(); }
                            if is_rng { a.skills |= SK_PRIMARY_RANGED; } else { a.skills |= SK_PRIMARY_MELEE; }
                            a.pri_ap = sk["ap"].as_i64().unwrap_or(if a.is_2h() { 6 } else { 4 }) as i8;
                            a.pri_fat = sk["fat"].as_i64().unwrap_or(10) as i8;
                            a.pri_min_r = sk["minR"].as_i64().unwrap_or(1) as i8;
                            a.pri_max_r = sk["maxR"].as_i64().unwrap_or(1) as i8;
                            let mut hb = sk["hitBonus"].as_i64().or_else(|| sk["hitB"].as_i64()).unwrap_or(0) as i8;
                            if hb == 0 {
                                hb = match sid {
                                    "actives.thrust" | "actives.impale" | "actives.prong" => 10,
                                    "actives.slash" | "actives.strike" | "actives.overhead_strike" | "actives.gash" => 5,
                                    "actives.shoot_bolt" => 15,
                                    "actives.throw_javelin" | "actives.throw_axe" | "actives.throw_balls" | "actives.throw_spear" => 20,
                                    "actives.puncture" => -15,
                                    _ => 0,
                                };
                            }
                            let mut dp = sk["hitPerTile"].as_i64().or_else(|| sk["distPen"].as_i64()).unwrap_or(0) as i8;
                            if dp == 0 && is_rng {
                                dp = match sid {
                                    "actives.quick_shot" => -4,
                                    "actives.shoot_bolt" | "actives.shoot_stake" => -3,
                                    "actives.throw_javelin" | "actives.throw_axe" | "actives.throw_balls" | "actives.throw_spear" => -15,
                                    _ => 0,
                                };
                            }
                            a.pri_hit_b = hb;
                            a.pri_dist_pen = dp;
                            a.pri_use_sh = if sk["shieldRel"].as_bool().or_else(|| sk["useSh"].as_bool()).unwrap_or(true) { 1 } else { 0 };
                            a.pri_is_wep = if sk["isWep"].as_bool().unwrap_or(true) { 1 } else { 0 };
                            a.pri_is_pierce = if is_rng || matches!(sid, "actives.thrust" | "actives.impale" | "actives.prong" | "actives.puncture" | "actives.stab" | "actives.rf_sword_thrust" | "actives.rf_halberd_impale") { 1 } else { 0 };
                            a.pri_is_overhead = if matches!(sid, "actives.overhead_strike" | "actives.smite" | "actives.cudgel") { 1 } else { 0 };
                            a.pri_is_split_man = if sid == "actives.split_man" { 1 } else { 0 };
                            a.pri_is_cascade = sid == "actives.cascade";
                            a.pri_is_axe_chop = if matches!(sid, "actives.chop" | "actives.split_man") { 1 } else { 0 };
                            if let Some(dm) = sk["dirMult"].as_f64() {
                                if dm > 0.0 { a.dir_mult = dm as f32; }
                                if sid == "actives.ghastly_touch" { a.arm_mult = 0.0; }
                            } else if let Some(mn) = items.get("main").and_then(|x| x.as_object()) {
                                if let Some(dm) = mn.get("dirMult").and_then(|x| x.as_f64()) {
                                    if dm > 0.0 { a.dir_mult = dm as f32; }
                                }
                            }
                        }
                    }
                }
            }
            if !set_primary {
                // Fallback melee / sweep attack (e.g. Unhold uses sweep as primary!)
                a.skills |= SK_PRIMARY_MELEE;
                a.pri_ap = if a.is_2h() { 6 } else { 4 };
                a.pri_fat = 12;
                a.pri_min_r = 1;
                a.pri_max_r = 1;
            }
            if (a.flags & FL_CHIEF) != 0 && (a.skills & (SK_SUMMON_SKEL | SK_SUMMON_ZOMBIE)) != 0 {
                state.skel_free = 2;
                state.zombie_free = 2;
            }
            // Gen 88.5 optional snapshot parity fields (no-op on legacy snapshots):
            // explicit per-unit undead fatigue (`usesFat`), Crusader T4 anti-heal aura (`crusAuraR`),
            // and Crusader consecrated corpse marker (`isCrus`).
            if let Some(uf) = a_val.get("usesFat").and_then(|x| x.as_bool()) {
                a.undead_fatigue_rule = if uf { 1 } else { 2 };
            } else if a.side == 0
                && (cls_l == "bgp_pet_skeleton_light"
                    || cls_l == "bgp_pet_skeleton_medium"
                    || cls_l.contains("lich"))
                && (state.oath > 0 || state.lich_deployed != 0)
            {
                // V2.9 (f607fc2): Legacy snapshots lacking explicit `usesFat` on deployed Pale coffin guards/lich.
                a.undead_fatigue_rule = 1;
                a.fat_rec = a.fat_rec.max(15);
            }
            if let Some(cr) = a_val.get("crusAuraR").and_then(|x| x.as_u64()) {
                a.crusader_t4_aura_radius = cr.min(99) as u8;
                if a.crusader_t4_aura_radius > 0 {
                    a.effects2 |= EFF2_CONSECRATED_CORPSE;
                }
            }
            if a_val.get("isCrus").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_CONSECRATED_CORPSE;
            }
            if a_val.get("crusBane").and_then(|x| x.as_bool()).unwrap_or(false)
                || a_val["effects"].as_array().is_some_and(|efs| efs.iter().any(|e| e.as_str() == Some("racial.pale_crusader_bane_undead")))
            {
                a.effects2 |= EFF2_CRUS_BANE_UNDEAD;
            }
            if a_val.get("etPlate").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_ETERNAL_PLATE;
            }
            if a_val.get("etPlateUsed").and_then(|x| x.as_bool()).unwrap_or(false) {
                a.effects2 |= EFF2_ETERNAL_PLATE_USED;
            }
            if a_val.get("dawnstar").and_then(|x| x.as_bool()).unwrap_or(false)
                || a_val["effects"].as_array().is_some_and(|efs| efs.iter().any(|e| e.as_str() == Some("effects.pale_crusader_dawnstar")))
            {
                a.effects2 |= EFF2_DAWNSTAR_SWORD;
            }
            // Round 14 (#149-#163): Optional snapshot parity fields (exact match with live.rs).
            if a_val.get("hasJShell").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_PALE_JADE_SHELL;
                a.jade_shell_state = 1;
            }
            if a_val.get("jShellSp").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 &= !EFF2_PALE_JADE_SHELL;
                a.jade_shell_state = 2;
            }
            if let Some(ju) = a_val.get("jUndy").and_then(Value::as_u64) { a.jade_undying_state = ju.min(2) as u8; }
            if let Some(sh) = a_val.get("shack").and_then(Value::as_u64) { a.shackle_state = sh.min(2) as u8; }
            if let Some(jgt) = a_val.get("jGuardT").and_then(Value::as_i64) {
                a.jade_guard_turns = jgt.clamp(0, 20) as i8;
                if a.jade_guard_turns > 0 { a.effects2 |= EFF2_PALE_JADE_GUARD; } else { a.effects2 &= !EFF2_PALE_JADE_GUARD; }
            } else if a_val.get("hasJGuard").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_PALE_JADE_GUARD;
                a.jade_guard_turns = 1;
            }
            if a_val.get("sfElig").and_then(Value::as_bool).unwrap_or(false) {
                a.effects2 |= EFF2_SCOURGE_FORM_ELIG;
                if a_val.get("sfArch").and_then(Value::as_bool).unwrap_or(false) { a.effects2 |= EFF2_SCOURGE_FORM_ARCHER; }
                a.sf_applied_n = a_val.get("sfN").and_then(Value::as_u64).unwrap_or(0).min(63) as u8;
            }
            if a_val.get("isPaleUd").and_then(Value::as_bool).unwrap_or(false) { a.effects2 |= EFF2_PALE_UD; }
            if let Some(ppu) = a_val.get("isPalePermUd").and_then(Value::as_bool) {
                a.effects2 |= EFF2_PALE_PERM_UD_KNOWN;
                if ppu { a.effects2 |= EFF2_PALE_PERM_UD; }
            }
            if let Some(pc) = a_val.get("isPaleChief").and_then(Value::as_bool) {
                a.effects2 |= EFF2_PALE_CHIEF_KNOWN;
                if pc { a.effects2 |= EFF2_PALE_CHIEF; }
            }
            if let Some(jl) = a_val.get("jLead").and_then(Value::as_u64) { a.jade_leader_type = jl.min(3) as u8; }
            if a_val.get("jLAuraOn").and_then(Value::as_bool).unwrap_or(false) { a.jade_aura_applied = true; }
            if a_val.get("hasLEcho").and_then(Value::as_bool).unwrap_or(false) { a.effects2 |= EFF2_PALE_LEADER_ECHO; }
            if let Some(sm) = a_val.get("shotMarkT").and_then(Value::as_i64) { a.doom_mark_turns = sm.clamp(0, 20) as i8; }
            if a_val.get("doomMarkOn").and_then(Value::as_bool).unwrap_or(false) { a.effects2 |= EFF2_PALE_DOOM_MARK; }
            if a_val.get("isNecHnd").and_then(Value::as_bool).unwrap_or(false) { a.effects2 |= EFF2_PALE_NECRO_HANDLER; }
            if a_val.get("isPaleChmp").and_then(Value::as_bool).unwrap_or(false) { a.effects2 |= EFF2_PALE_EXCLUSIVE_CHAMP; }
            if let Some(md) = a_val.get("mpDotMask").and_then(Value::as_u64) { a.mp_dot_mask = (md & 0x07) as u8; }
            if let Some(cu) = a_val.get("isCrusUd").and_then(Value::as_bool) {
                a.effects2 |= EFF2_CRUS_UD_KNOWN;
                if cu { a.effects2 |= EFF2_CRUS_UD_TARGET; }
            }
            if a_val.get("isHighPr").and_then(Value::as_bool).unwrap_or(false) { a.effects2 |= EFF2_CRUS_HIGH_PRIEST; }
            if let Some(w) = a_val.get("crSanCd").and_then(Value::as_u64) { a.crus_sanctify_cd = w.min(20) as u8; }
            if let Some(w) = a_val.get("crMerCd").and_then(Value::as_u64) { a.crus_mercy_cd = w.min(20) as u8; }
            if let Some(w) = a_val.get("crRedCd").and_then(Value::as_u64) { a.crus_redemption_cd = w.min(20) as u8; }
            if let Some(w) = a_val.get("crRedU").and_then(Value::as_u64) { a.crus_redemption_uses = w.min(20) as u8; }
            if let Some(w) = a_val.get("crBleCd").and_then(Value::as_u64) { a.crus_blessing_cd = w.min(20) as u8; }
            if let Some(w) = a_val.get("crInsU").and_then(Value::as_u64) { a.crus_inspiration_uses = w.min(20) as u8; }
            if let Some(w) = a_val.get("crClnCd").and_then(Value::as_u64) { a.crus_cleanse_cd = w.min(20) as u8; }
            if let Some(w) = a_val.get("crFlgCd").and_then(Value::as_u64) { a.crus_flagellate_cd = w.min(20) as u8; }
            if let Some(w) = a_val.get("crIndU").and_then(Value::as_u64) { a.crus_indict_uses = w.min(20) as u8; }
            if let Some(w) = a_val.get("crIndLR").and_then(Value::as_i64) { a.crus_indict_last_round = w.clamp(-1, i16::MAX as i64) as i16; }
            if a_val.get("crIndXbow").and_then(Value::as_bool).unwrap_or(false) { a.effects2 |= EFF2_CRUS_INDICT_XBOW; }
            if let Some(w) = a_val.get("crSancT").and_then(Value::as_i64) { a.crus_sanctified_turns = w.clamp(0, 20) as i8; }
            if let Some(w) = a_val.get("crLShT").and_then(Value::as_i64) { a.crus_light_shield_turns = w.clamp(0, 20) as i8; }
            if let Some(w) = a_val.get("crBaptT").and_then(Value::as_i64) { a.crus_baptism_burn_turns = w.clamp(0, 20) as i8; }
            if let Some(w) = a_val.get("crBlesT").and_then(Value::as_i64) {
                a.crus_blessed_turns = w.clamp(0, 20) as i8;
                if a.crus_blessed_turns > 0 {
                    a.crus_blessed_msk_bonus = a_val.get("crBlesM").and_then(Value::as_u64).unwrap_or(15).clamp(1, 50) as u8;
                }
            }
            if let Some(w) = a_val.get("crPrayT").and_then(Value::as_i64) { a.crus_prayer_turns = w.clamp(0, 20) as i8; }
            if let Some(w) = a_val.get("crZealT").and_then(Value::as_i64) { a.crus_zeal_turns = w.clamp(0, 20) as i8; }
            if let Some(w) = a_val.get("crFervT").and_then(Value::as_i64) { a.crus_fervor_turns = w.clamp(0, 20) as i8; }
            if let Some(w) = a_val.get("crIndT").and_then(Value::as_i64) {
                a.crus_indicted_turns = w.clamp(0, 20) as i8;
                if a.crus_indicted_turns > 0 { a.effects |= EFF_CRUS_INDICTED; }
            }
            if a_val.get("hasGenPois").and_then(Value::as_bool).unwrap_or(false) { a.effects2 |= EFF2_HAS_GEN_POISON; }
            if a_val.get("hasFlySwarm").and_then(Value::as_bool).unwrap_or(false) { a.effects2 |= EFF2_HAS_FLY_SWARM; }
            if let Some(w) = a_val.get("rfDazeT").and_then(Value::as_i64) { a.rf_dazed_turns = w.clamp(0, 20) as i8; }
            if a_val.get("jCoat").and_then(Value::as_bool).unwrap_or(false) { a.effects2 |= EFF2_CRUS_JUDGEMENT_COAT; }
            if a_val.get("cardVest").and_then(Value::as_bool).unwrap_or(false) { a.effects2 |= EFF2_CRUS_CARDINAL_VEST; }
            if a_val.get("radScep").and_then(Value::as_bool).unwrap_or(false) { a.effects2 |= EFF2_CRUS_RADIANT_SCEPTER; }
            if a_val.get("radScepOn").and_then(Value::as_bool).unwrap_or(false) { a.rad_scep_aura_applied = true; }
            a.wait_spent = u8::from(a_val["ws"].as_u64() == Some(1) || a_val["ws"].as_bool() == Some(true));
            a.waited_last_round = a.wait_spent;
            a.is_turn_done = u8::from(a_val["turnDone"].as_u64() == Some(1) || a_val["turnDone"].as_bool() == Some(true));
            if a_val.get("turnStarted").and_then(|x| x.as_i64().or_else(|| x.as_bool().map(|b| if b { 1 } else { 0 }))).unwrap_or(0) != 0 {
                a.turn_started = 1;
            }

            let ghost = a_val["effects"].as_array().is_some_and(|effects| effects.iter()
                .any(|id| id.as_str() == Some("racial.pale_ghost")));
            a.parse_pale_combat(&a_val["paleCombat"], ghost);
            if let Some(turns) = a_val["paleCombat"]["gChill"].as_i64().filter(|&t| t > 0) {
                a.grave_chill_turns = turns.min(5) as i8;
                a.effects2 |= EFF2_GRAVE_CHILL;
            }
            let unchill = 1.0 / a.grave_chill_mult();
            let sf_n = a.sf_applied_n as i32;
            let sf_arch = (a.effects2 & EFF2_SCOURGE_FORM_ARCHER) != 0;
            let sf_msk_sub = if sf_n > 0 && !sf_arch { 2 * sf_n } else { 0 };
            let sf_rsk_sub = if sf_n > 0 && sf_arch { 2 * sf_n } else { 0 };
            let jade_msk_sub = if a.jade_aura_applied { 4 } else { 0 };
            let jade_rsk_sub = if a.jade_aura_applied { 4 } else { 0 };
            let aura_mdef_sub = (sf_msk_sub + if a.jade_aura_applied { 3 } else { 0 }) as f32 * a.champion_def_mult();
            a.r1_msk_unbaked = a.r1_msk_unbaked * unchill
                - (a.effective_blessed_msk() as f32)
                - if a.crus_prayer_turns > 0 { 15.0 } else { 0.0 }
                - if a.crus_fervor_turns > 0 { 9.0 } else { 0.0 }
                - (sf_msk_sub + jade_msk_sub) as f32;
            a.r1_rsk_unbaked = a.r1_rsk_unbaked * unchill - (sf_rsk_sub + jade_rsk_sub) as f32;
            a.r1_mdef_unbaked = a.r1_mdef_unbaked * unchill
                - a.pale.melee_defense_modifier()
                + if a.crus_indicted_turns > 0 || (a.effects & EFF_CRUS_INDICTED) != 0 { 22.0 } else { 0.0 }
                + if a.crus_sanctified_turns > 0 { 7.0 } else { 0.0 }
                - aura_mdef_sub;
            a.r1_rdef_unbaked = a.r1_rdef_unbaked * unchill
                + if a.crus_indicted_turns > 0 || (a.effects & EFF_CRUS_INDICTED) != 0 { 22.0 } else { 0.0 };
            if a.crus_blessed_turns > 0 { a.brav = (a.brav - 20).max(1); }
            if a.crus_zeal_turns > 0 { a.brav = (a.brav - 17).max(1); }
            if a.rad_scep_aura_applied {
                a.brav = (a.brav - 6).max(1);
                a.rad_scep_aura_applied = false;
            }
            if sf_n > 0 || a.jade_aura_applied {
                a.msk = (a.msk as i32 - sf_msk_sub - jade_msk_sub) as i16;
                a.rsk = (a.rsk as i32 - sf_rsk_sub - jade_rsk_sub) as i16;
                a.mdef -= aura_mdef_sub.round() as i16;
                a.sf_applied_n = 0;
                a.jade_aura_applied = false;
            }
            a.init_default_mv_costs();
            a.hydrate_default_skill_slots();
            a.recv_tot /= a.bark_shield_mult();
            a.load_beast(a_val, state.round);
            if let Some(w) = a_val.get("crWrath").and_then(Value::as_u64) {
                a.holy_wrath = w.min(3) as u8;
                a.holy_wrath_known = true;
            } else if let Some(sm_slot) = a.find_skill_slot(SSID_CRUS_HOLY_SMITE) {
                a.holy_wrath = if (sm_slot.flags & SSLOT_FL_USABLE) != 0 { 2 } else { 0 };
                a.holy_wrath_known = false;
            }
            let has_swamp_eff = a_val["effects"]
                .as_array()
                .is_some_and(|efs| efs.iter().any(|e| e.as_str() == Some("terrain.swamp")));
            let cls_swamp_imm = cls_l.contains("kraken") || cls_l.contains("alp");
            let opt_in_swp = a_val
                .get("inSwp")
                .and_then(|x| x.as_bool())
                .or(if has_swamp_eff { Some(true) } else { None });
            let opt_imm_swp = a_val
                .get("immSwp")
                .and_then(|x| x.as_bool())
                .or(if cls_swamp_imm { Some(true) } else { None });
            a.init_swamp_state(state.tile_is_swamp(a.tile), opt_in_swp, opt_imm_swp);
            explicit_lw[uid] = a_val.get("lwAct").and_then(|x| x.as_bool()).or_else(|| {
                if (a.perks & PERK_LONE_WOLF) != 0 {
                    let mult0 = r1_mor * r1_ch;
                    let exp_unbaked = ((b_msk as f32) * mult0 + 1e-4).floor() as i32;
                    let exp_baked = ((b_msk as f32) * mult0 * 1.15 + 1e-4).floor() as i32;
                    if (p_msk - exp_unbaked).abs() <= 1 && (p_msk - exp_baked).abs() >= 4 {
                        Some(false)
                    } else if (p_msk - exp_baked).abs() <= 2 {
                        Some(true)
                    } else {
                        None
                    }
                } else {
                    None
                }
            });
            for id in a_val["effects"].as_array().into_iter().flatten().filter_map(Value::as_str) {
                if let Some(talent) = super::talents::undead_talent(id) { a.talents.learn(talent); }
            }
            a.load_enemy_contact(a_val, &state);
            a.load_elements(a_val, state.round);
            a.load_hand_grants(a_val);
            a.load_frontier(a_val, state.round);
            state.actors[uid] = a;
            if t_idx >= 0 && (t_idx as usize) < n_tiles {
                state.occ_actor[t_idx as usize] = uid as i16;
            }
            state.n_actors += 1;
        }
        state.finalize_lone_wolf_root_states(&explicit_lw);
        if let Some(fs) = v.get("freeSkel").and_then(|x| x.as_u64()) {
            state.skel_free = fs.min(8) as u8;
        }
        if let Some(fz) = v.get("freeZomb").and_then(|x| x.as_u64()) {
            state.zombie_free = fz.min(8) as u8;
        }
        // Resolve same-round Squad Coherence blackboard focus external ID if visible
        if let Some(sf_id) = v.get("squadFocusId").and_then(|x| x.as_i64()) {
            if sf_id >= 0 && (sf_id as usize) < state.n_actors {
                let j = sf_id as usize;
                if state.actors[j].alive() && state.actors[j].side == 1 {
                    state.squad_focus_uid = j as i16;
                }
            }
        }
    }
    state.init_actor_count = state.n_actors;
    if let Some(raw_ruid) = v.get("rootUid").and_then(Value::as_u64) {
        let ruid = raw_ruid as usize;
        if ruid < state.n_actors {
            state.actors[ruid].root_turn_started_guard = state.actors[ruid].turn_started != 0;
        }
    }
    state.join_lindwurms(|_| None);
    state.capture_wight_adjacency();
    state.hear_chants();
    state.load_front_field(&v);
    state.refresh_dynamic_auras();
    crate::policy::refresh_public_focus_blackboard(&mut state);
    Ok(state)
}
