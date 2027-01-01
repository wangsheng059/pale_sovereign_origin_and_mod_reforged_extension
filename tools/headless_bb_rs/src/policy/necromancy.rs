//! Corpse actions, weakening, possession and mentor spells.

use super::threat::enemy_threat_score;
use crate::combat::{
    apply_corpse_blast_stage, apply_direct_hp_damage, apply_fly_swarm_action_fatigue,
    check_morale_dir, flush_pending_death_bursts, on_actor_used_active_skill,
    on_non_free_skill_executed,
};
use crate::state::*;

/// Canonical undead `(hp_max, ap_max)` templates shared across summon and raise paths
/// (live-verified on `R8_PAL_T4` / `R8_PAL_NOB`):
/// - Tier-4 Zombie (`bgp_undead_zombie_yeoman`): `130 HP / 6 AP`
/// - Tier-7 Zombie (`bgp_undead_zombie_knight`): `180 HP / 7 AP`
/// - Tier-4 Skeleton (`bgp_undead_skeleton_medium`): `55 HP / 9 AP`
/// - Tier-7 Skeleton (`bgp_undead_rf_skeleton_medium_elite`): `70 HP / 9 AP`
pub const ZOMBIE_YEOMAN_TEMPLATE: (i16, i16) = (130, 6);
pub const ZOMBIE_KNIGHT_TEMPLATE: (i16, i16) = (180, 7);
pub const SKELETON_MEDIUM_TEMPLATE: (i16, i16) = (55, 9);
pub const SKELETON_ELITE_TEMPLATE: (i16, i16) = (70, 9);

/// Exact `perk_bgp_necro_grandmaster.nut` + `necro.nut:1228-1258`:
/// Once per caster per round (`ngm_pulse_round != b.round`), after any spell in `::BGP.Necro.SpellIDs`
/// executes, heals all OTHER friendly undead within 4 tiles by up to +8 HP and applies non-stacking
/// `EFF2_NECRO_SURGE` (+5 MSk / +5 RSk until next round).
pub fn trigger_grandmaster_pulse(b: &mut FlatBattleState, caster_uid: usize) {
    if caster_uid >= b.n_actors {
        return;
    }
    let caster = b.actors[caster_uid];
    let cur_round = b.round.max(1);
    if !caster.alive_on_map()
        || (caster.perks & PERK_NECRO_GRANDMASTER) == 0
        || caster.ngm_pulse_round == cur_round
    {
        return;
    }
    b.actors[caster_uid].ngm_pulse_round = cur_round;
    let side = caster.side;
    let ctile = caster.tile;
    for i in 0..b.n_actors {
        if i == caster_uid {
            continue;
        }
        let a = b.actors[i];
        if !a.alive_on_map() || a.non_combatant() || a.side != side || !a.is_undead() {
            continue;
        }
        if b.map.tile_dist(ctile, a.tile) <= 4 {
            let refluxed = b.reflux_heal_amount(i, 8);
            let cap_heal = b.apply_crusader_t4_heal_suppression(i, refluxed);
            let heal = (a.hp_max - a.hp).clamp(0, cap_heal);
            if heal > 0 {
                b.actors[i].heal_hp_uc_aware(heal);
            }
            b.actors[i].effects2 |= EFF2_NECRO_SURGE;
        }
    }
}

/// Apply one `::BGP.Necro.applyBlast` hit (`DamageDirect = 0.0`, `BodyDamageMult = 1.0`, 25% head / 75% body).
/// Gen 87 Pillar 1 #4 + Gen 88 (#18/#43): Exact 1:1 `bgp_corpse_explosion_skill.nut` + `necro.nut::applyBlast` execution.
/// Reads `slot_ap_fat(SSID_CORPSE_EXPLOSION, 4, 12)` & `slot_range(..., 1, 6)`, allows occupied corpses,
/// never hits allies, applies Stage-1 Blunt (`floor(max_hp * (0.20 + W/400))`, `1.0x` armor, `0.0` direct, once-per-blast Curse decay) +
/// Stage-2 Cutting (`floor(rem_armor * 0.25)`, `1.5x` armor, `0.0` direct), Staggers 2 turns, and checks morale `-W/5`.
pub fn execute_corpse_explosion_skill(b: &mut FlatBattleState, uid: usize, ct: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || (b.actors[uid].skills & SK_CORPSE_EXP) == 0 {
        return false;
    }
    if ct < 0 || (ct as usize) >= b.map.n_tiles {
        return false;
    }
    let ctu = ct as usize;
    if (b.corpse_tile[ctu] & CORPSE_PRESENT) == 0 {
        return false;
    }
    if b.actors[uid].is_live_slot_root_unusable(SSID_CORPSE_EXPLOSION)
        || !b.is_root_skill_tile_ok(uid, SSID_CORPSE_EXPLOSION, ct)
    {
        return false;
    }
    let (ce_ap, ce_fat) = b.actors[uid].slot_ap_fat(SSID_CORPSE_EXPLOSION, 4, 12);
    let (ce_rmin, ce_rmax) = b.actors[uid].slot_range(SSID_CORPSE_EXPLOSION, 1, 6);
    let d = b.map.tile_dist(b.actors[uid].tile, ct);
    if d < ce_rmin || d > ce_rmax {
        return false;
    }
    if b.actors[uid].ap < ce_ap || !b.actors[uid].can_afford_skill_fat(ce_fat) {
        return false;
    }
    let side = b.actors[uid].side;
    let w = b.actors[uid].effective_necro_will() as i32;
    let c_hp = b.corpse_max_hp[ctu].max(1) as f32;
    let c_arm = b.corpse_armor[ctu].max(0) as f32;
    let blunt_dmg = (c_hp * (0.20 + (w as f32) * 0.0025)).floor() as i32;
    let cutting_dmg = if c_arm > 0.0 { (c_arm * 0.25).floor() as i32 } else { 0 };

    b.consume_corpse(ctu);
    b.actors[uid].ap -= ce_ap;
    b.actors[uid].pay_action_fatigue(ce_fat);
    on_actor_used_active_skill(b, uid, false);
    apply_fly_swarm_action_fatigue(b, uid);

    let morale_pen = -(w / 5);
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
    for i in 0..b.n_actors {
        if b.actors[i].alive()
            && !b.actors[i].non_combatant()
            && !b.actors[i].is_immobile_mortar()
            && b.actors[i].side != side
            && b.actors[i].tile >= 0
            && b.map.tile_dist(ct, b.actors[i].tile) <= 1
        {
            apply_corpse_blast_stage(b, uid, i, blunt_dmg, 1.0, true);
            if cutting_dmg > 0 && b.actors[i].alive() {
                apply_corpse_blast_stage(b, uid, i, cutting_dmg, 1.5, false);
            }
            if b.actors[i].alive() {
                b.stagger(i);
                check_morale_dir(b, i, -1, morale_pen);
            }
        }
    }
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
    if b.death_burst_defer_depth == 0 {
        flush_pending_death_bursts(b);
    }
    b.refresh_dynamic_auras();
    trigger_grandmaster_pulse(b, uid);
    true
}

/// Find a usable non-guard corpse on `tile` or any of its 6 neighbors (returns `-1` if none).
/// Exact `necro_champion.nut:794` (`isGraftableCorpse`): explicitly excludes `CORPSE_GUARD` (`isGuardCorpse`)!
#[inline]
pub fn find_adj_or_self_corpse(b: &FlatBattleState, tile: i16) -> i16 {
    if tile < 0 || (tile as usize) >= b.map.n_tiles {
        return -1;
    }
    let c0 = b.corpse_tile[tile as usize];
    if (c0 & CORPSE_PRESENT) != 0 && (c0 & CORPSE_GUARD) == 0 {
        return tile;
    }
    for dir in 0..6 {
        let nb = b.map.neighbors[tile as usize][dir];
        if nb >= 0 && (nb as usize) < b.map.n_tiles {
            let cn = b.corpse_tile[nb as usize];
            if (cn & CORPSE_PRESENT) != 0 && (cn & CORPSE_GUARD) == 0 {
                return nb;
            }
        }
    }
    -1
}

/// Exact local `bgp_necro_flesh_reforge_skill.nut` + `bgp_graft_bone_effect.nut`:
/// Uses per-actor `reforge_ap / reforge_fat / reforge_range` (base 4 AP / 15 Fat / Range 5;
/// with `perk.bgp_necro_mastery`: 3 AP / 11 Fat / Range 5). REQUIRES & consumes corpse on target or adjacent tile.
/// 1st graft: Bone Armor (`40 + floor(W/2)`) & Bone Thorns (`5 + floor(W/4)`), leaves HP & regular armor UNCHANGED!
/// 2nd graft: Tendon (`+2 AP`, `-1 AP/tile`, `+15%` head hit), leaves HP & regular armor UNCHANGED!
pub fn execute_flesh_reforge(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    if (b.actors[uid].skills & SK_FLESH_REFORGE) == 0 || !b.can_graft_to(uid, ti) {
        return false;
    }
    let rf_slot_opt = b.actors[uid].find_skill_slot_idx(SSID_FLESH_REFORGE);
    if b.actors[uid].is_live_slot_root_unusable(SSID_FLESH_REFORGE)
        || !b.is_root_skill_target_ok(uid, rf_slot_opt, SSID_FLESH_REFORGE, ti)
    {
        return false;
    }
    let has_bone = (b.actors[ti].effects & EFF_GRAFT_BONE) != 0;
    let has_tendon = (b.actors[ti].effects & EFF_GRAFT_TENDON) != 0;
    if has_bone && has_tendon {
        return false;
    }
    let (ap_c, fc) = b.actors[uid].necro_spell_ap_fat(
        SSID_FLESH_REFORGE,
        4,
        b.actors[uid].reforge_ap,
        b.actors[uid].reforge_fat,
    );
    let max_rng = (b.actors[uid].reforge_range as i32).max(1);
    if b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile) > max_rng {
        return false;
    }
    if b.actors[uid].ap < ap_c || !b.actors[uid].can_afford_skill_fat(fc) {
        return false;
    }
    let use_ct = find_adj_or_self_corpse(b, b.actors[ti].tile);
    if use_ct < 0 {
        return false;
    }
    let cu = use_ct as usize;
    #[cfg(feature="decision-trace")]
    super::observation::mark(b,uid,rf_slot_opt,"actives.bgp_necro_flesh_reforge",ti as i16,b.actors[ti].tile);
    b.consume_corpse(cu);
    b.actors[uid].ap -= ap_c;
    b.actors[uid].pay_action_fatigue(fc);
    b.actors[uid].used_skill = 1;
    let w = b.actors[uid].effective_necro_will();
    if !has_bone {
        b.actors[ti].effects |= EFF_GRAFT_BONE;
        b.actors[ti].bone_arm_pool = 40 + (w / 2);
        b.actors[ti].bone_thorns = 5 + (w / 4);
    } else {
        b.actors[ti].effects |= EFF_GRAFT_TENDON;
        if b.actors[ti].is_turn_done == 0 {
            b.actors[ti].ap += 2;
        }
        b.actors[ti].head_chance = (b.actors[ti].head_chance + 15).min(100);
    }
    trigger_grandmaster_pulse(b, uid);
    true
}

/// Shared Pale Summon Skeleton / Summon Zombie execution for BOTH explicit search (`kind=24`)
/// and base regime (`abilities.rs:5e`), using exact slot AP/Fatigue (`4 AP / 20 Fat` default per
/// `pale_summon_undead.nut:27-28`), per-actor free charges, mastery tier (`PERK2_BGP_SUMMON_MASTERY`),
/// and exact skill-to-kind binding (`want_zombie`: `Some(false)`=Skeleton, `Some(true)`=Zombie, `None`=legacy).
pub fn execute_pale_summon_rs(
    b: &mut FlatBattleState,
    uid: usize,
    st: i16,
    want_zombie: Option<bool>,
    slot_opt: Option<usize>,
) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.n_actors >= MAX_ACTORS {
        return false;
    }
    if st < 0 || (st as usize) >= b.map.n_tiles {
        return false;
    }
    let stu = st as usize;
    if b.occ_actor[stu] >= 0 || b.map.static_blocked[stu] != 0 {
        return false;
    }
    if b.actors[uid].tile < 0 || b.map.tile_dist(b.actors[uid].tile, st) != 1 {
        return false;
    }
    let extra = b.can_extra_summon(uid);
    let sk_free = b.actor_skel_free(uid) > 0;
    let zb_free = b.actor_zombie_free(uid) > 0;
    let sk_ok = (b.actors[uid].skills & SK_SUMMON_SKEL) != 0 && (sk_free || extra);
    let zb_ok = (b.actors[uid].skills & SK_SUMMON_ZOMBIE) != 0 && (zb_free || extra);
    let is_skel = match want_zombie {
        Some(false) => {
            if !sk_ok {
                return false;
            }
            true
        }
        Some(true) => {
            if !zb_ok {
                return false;
            }
            false
        }
        None => {
            if sk_ok && (sk_free || !zb_free || !zb_ok) {
                true
            } else if zb_ok {
                false
            } else {
                return false;
            }
        }
    };
    let ssid = if is_skel { SSID_PALE_SUMMON } else { SSID_PALE_SUMMON_ZOMBIE };
    if !b.is_root_skill_tile_ok(uid, ssid, st) {
        return false;
    }
    let eff_slot = slot_opt
        .filter(|&si| {
            si < (b.actors[uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS)
                && b.actors[uid].skill_slots[si].ssid == ssid
        })
        .or_else(|| b.actors[uid].find_skill_slot_idx(ssid));
    if let Some(si) = eff_slot {
        if b.actors[uid].is_live_slot_idx_root_unusable(si) {
            return false;
        }
    }
    let (ps_ap, ps_fat) = match eff_slot {
        Some(si) => b.actors[uid].slot_ap_fat_by_idx(si),
        None => b.actors[uid].slot_ap_fat(ssid, 4, 20),
    };
    if b.actors[uid].ap < ps_ap || !b.actors[uid].can_afford_skill_fat(ps_fat) {
        return false;
    }
    #[cfg(feature="decision-trace")]
    super::observation::mark(b,uid,eff_slot,
        if is_skel {"actives.pale_summon_skeleton"} else {"actives.pale_summon_zombie"},-1,st);
    if (is_skel && !sk_free) || (!is_skel && !zb_free) {
        b.corpse_pool -= 2;
        b.extra_summons -= 1;
    } else if is_skel {
        b.consume_actor_skel_free(uid);
    } else {
        b.consume_actor_zombie_free(uid);
    }
    b.actors[uid].ap -= ps_ap;
    b.actors[uid].spend_skill_fat(ps_fat);
    b.actors[uid].used_skill = 1;
    on_non_free_skill_executed(b, uid, ps_ap, false, false, false, false, false);
    let side = b.actors[uid].side;
    let tier7 = (b.actors[uid].perks2 & PERK2_BGP_SUMMON_MASTERY) != 0;
    let nu = b.n_actors;
    let mut m = FlatActor::default();
    m.uid = nu as u16;
    m.side = side;
    m.orig_side = side;
    m.tile = st;
    m.flags = FL_ALIVE | FL_UNDEAD | FL_SUMMON | if is_skel { FL_SKELETON | FL_HAS_SHIELD } else { FL_IS_ZOMBIE };
    m.effects2 |= EFF2_NECRO_MINION | EFF2_PALE_UD | EFF2_NON_PLAYER_CTRL;
    m.ally_role = AllyRole::Formation;
    m.faction = if b.actors[uid].faction == 1 { 2 } else { b.actors[uid].faction };
    m.master_uid = uid as i16;
    m.morale = MORALE_IGNORE;
    // Shared undead templates (live-verified on R8_PAL_T4 & R8_PAL_NOB before Flesh of Iron temp armor):
    // - Tier-4 Zombie Yeoman: 130 HP / 6 AP, ~60H/80B, msk 55, mdef -5, dmg 25-30
    // - Tier-7 Zombie Knight: 180 HP / 7 AP, ~230H/240B, msk 62, mdef 5, dmg 50-80
    // - Tier-4 Skeleton Medium: 55 HP / 9 AP, ~130H/100B, msk 70, mdef 18, rdef 25, dmg 25-35
    // - Tier-7 Skeleton Elite: 70 HP / 9 AP, ~130H/155B, msk 80, mdef 35 (incl. tower shield), rdef 25, dmg 38-43
    let (z_hp_max, z_ap_max) = if tier7 { ZOMBIE_KNIGHT_TEMPLATE } else { ZOMBIE_YEOMAN_TEMPLATE };
    let (s_hp_max, s_ap_max) = if tier7 { SKELETON_ELITE_TEMPLATE } else { SKELETON_MEDIUM_TEMPLATE };
    m.ap_max = if is_skel { s_ap_max } else { z_ap_max };
    m.ap = m.ap_max;
    m.hp_max = if is_skel { s_hp_max } else { z_hp_max };
    m.hp = m.hp_max;
    m.body_arm_max = if is_skel {
        if tier7 { 155 } else { 100 }
    } else if tier7 {
        240
    } else {
        80
    };
    m.body_arm = m.body_arm_max;
    m.head_arm_max = if is_skel {
        130
    } else if tier7 {
        230
    } else {
        60
    };
    m.head_arm = m.head_arm_max;
    if (b.actors[uid].perks & PERK_FLESH_OF_IRON) != 0 {
        let foi_bonus = 20 + (b.actors[uid].effective_necro_will() / 4);
        m.head_arm = m.head_arm.saturating_add(foi_bonus);
        m.head_arm_max = m.head_arm_max.saturating_add(foi_bonus);
        m.body_arm = m.body_arm.saturating_add(foi_bonus);
        m.body_arm_max = m.body_arm_max.saturating_add(foi_bonus);
    }
    m.rsk = 0;
    m.r1_rsk_unbaked = 0.0;
    m.init = if is_skel { 20 } else { 45 };
    m.base_init = m.init;
    m.set_init_base(m.init as f32);
    m.undead_fatigue_rule = 2; // Summoned skeletons & zombies are fatigue-exempt
    m.msk = if is_skel {
        if tier7 { 80 } else { 70 }
    } else if tier7 {
        62
    } else {
        55
    };
    m.r1_msk_unbaked = m.msk as f32;
    m.mdef = if is_skel {
        if tier7 { 20 } else { 18 }
    } else if tier7 {
        5
    } else {
        -5
    };
    m.r1_mdef_unbaked = m.mdef as f32;
    m.rdef = if is_skel { 25 } else if tier7 { 0 } else { -5 };
    m.r1_rdef_unbaked = m.rdef as f32;
    if is_skel {
        m.sh_cond = if tier7 { 48 } else { 32 };
        m.sh_mdef = 15;
        m.sh_rdef = 15;
        m.r1_sh_mdef = 15;
        m.r1_sh_rdef = 15;
        m.mdef += 15;
        m.r1_mdef_unbaked += 15.0;
        m.flags2 |= FL2_HAS_SWORD_WEP;
    }
    m.dmg_min = if is_skel {
        if tier7 { 38 } else { 25 }
    } else if tier7 {
        50
    } else {
        25
    };
    m.dmg_max = if is_skel {
        if tier7 { 43 } else { 35 }
    } else if tier7 {
        80
    } else {
        30
    };
    m.pri_ap = if is_skel && tier7 { 3 } else { 4 };
    m.pri_fat = 0;
    m.skills = SK_PRIMARY_MELEE
        | if is_skel {
            SK_SHIELDWALL | SK_KNOCK_BACK | if tier7 { SK_ROTATION } else { 0 }
        } else {
            0
        };
    m.master_uid = uid as i16;
    if (b.actors[uid].perks & PERK_NECRO_FLY_SWARM) != 0 {
        m.perks2 |= PERK2_FLY_SWARM_MINION;
    }
    m.hydrate_default_skill_slots();
    if is_skel {
        if tier7 {
            m.push_skill_slot(SkillSlot {
                ssid: SSID_SECONDARY_ATTACK,
                ap_cost: 4,
                fat_cost: 0,
                min_r: 1,
                max_r: 1,
                hit_bonus: 0,
                dmg_mult_pct: 100,
                arm_mult_pct: 0,
                flags: SSLOT_FL_ATK | SSLOT_FL_USABLE,
                dir_mult_pct: 0,
                sec_flags: 0,
            });
        }
        m.push_skill_slot(SkillSlot {
            ssid: SSID_COVER_ALLY,
            ap_cost: 4,
            fat_cost: 0,
            min_r: 1,
            max_r: 1,
            hit_bonus: 0,
            dmg_mult_pct: 100,
            arm_mult_pct: 0,
            flags: SSLOT_FL_USABLE,
            dir_mult_pct: 0,
            sec_flags: 0,
        });
    }
    b.actors[nu] = m;
    b.occ_actor[stu] = nu as i16;
    b.push_tq(nu as u16);
    b.n_actors += 1;
    b.refresh_dynamic_auras();
    trigger_grandmaster_pulse(b, uid);
    true
}

/// Exact Raise Undead execution distinguishing local `bgp_necro_raise` (`raise_ap/fat/range`, template HP/AP + 45% HP
/// on ordinary corpses, full 100 HP / 6 AP on Pale Corpse Shot, and `Flesh of Iron` flat temporary head/body armor)
/// vs vanilla enemy `raise_undead` (5 AP / 20 Fat / 9R).
pub fn execute_raise_undead_skill(b: &mut FlatBattleState, uid: usize, rt: i16, is_bgp: bool) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.n_actors >= MAX_ACTORS {
        return false;
    }
    if rt < 0 || (rt as usize) >= b.map.n_tiles {
        return false;
    }
    let rtu = rt as usize;
    let r_flags = b.corpse_raise_info(rtu).0;
    if (b.corpse_tile[rtu] & CORPSE_PRESENT) == 0
        || (b.corpse_tile[rtu] & CORPSE_GUARD) != 0
        || !can_raise_corpse(r_flags,is_bgp)
        || b.occ_actor[rtu] >= 0
    {
        return false;
    }
    if b.actors[uid].is_live_slot_root_unusable(SSID_RAISE_UNDEAD)
        || !b.is_root_skill_tile_ok(uid, SSID_RAISE_UNDEAD, rt)
    {
        return false;
    }
    let (ap_c, fc, near, far) = b.actors[uid].raise_terms(is_bgp);
    if !(near..=far).contains(&b.map.tile_dist(b.actors[uid].tile, rt)) {
        return false;
    }
    if b.actors[uid].ap < ap_c || !b.actors[uid].can_afford_skill_fat(fc) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    b.actors[uid].pay_action_fatigue(fc);
    b.actors[uid].used_skill = 1;
    #[cfg(feature="decision-trace")]
    super::observation::mark(b,uid,b.actors[uid].find_skill_slot_idx(SSID_RAISE_UNDEAD),
        if is_bgp {"actives.bgp_necro_raise"} else {"actives.raise_undead"},-1,rt);
    rise_from_corpse(b, uid, rt, is_bgp);
    true
}

/// Whoever lies on `rt` rises for the side of `uid`, dead or alive.
pub(crate) fn rise_from_corpse(b: &mut FlatBattleState, uid: usize, rt: i16, is_bgp: bool) {
    let rtu = rt as usize;
    let (r_flags, live_rhp, live_rap) = b.corpse_raise_info(rtu);
    let side = b.actors[uid].side;
    let sk = b.corpse_spawn_kind(rtu);
    let is_dog_corpse = sk == CORPSE_SPAWN_WARDOG || sk == CORPSE_SPAWN_WARHOUND;
    let is_pale_shot = b.corpse_tile[rtu] & CORPSE_PALE_SHOT != 0;
    let raw_hp = b.corpse_max_hp[rtu].max(1);
    let [head, body, head_max, body_max] = b.corpse_armor_parts[rtu];
    let legacy = b.corpse_armor[rtu].max(0);
    let (r_hp, r_hp_max, mut r_arm, mut r_arm_max, mut r_head, mut r_head_max, r_ap_max) = if is_dog_corpse {
        let is_wd = sk == CORPSE_SPAWN_WARDOG;
        let hp_m = if live_rhp > 0 {
            live_rhp
        } else if raw_hp > 1 {
            raw_hp
        } else if is_wd {
            50
        } else {
            70
        };
        let ap_m = if live_rap > 0 {
            live_rap as i16
        } else if is_wd {
            12
        } else {
            11
        };
        let rh = if head >= 0 { head } else { legacy * 3 / 4 };
        let rb = if body >= 0 { body } else { legacy };
        let hp_cur = if is_bgp {
            ((i32::from(hp_m) * 45 / 100) as i16).max(1)
        } else {
            hp_m
        };
        (hp_cur, hp_m, rb, body_max.max(rb), rh, head_max.max(rh), ap_m)
    } else if is_bgp && is_pale_shot {
        let ap_m = if live_rap > 0 { live_rap as i16 } else { 6 };
        (100, 100, 0, 0, 0, 0, ap_m)
    } else if is_bgp {
        let is_spawn_mode = (r_flags & CORPSE_RFLAG_SPAWN) != 0;
        let hp_m = if live_rhp > 0 {
            live_rhp
        } else if !is_spawn_mode && raw_hp <= 125 {
            // Vanilla human resurrection (`Tactical.Entities.onResurrect`) spawns a `zombie_yeoman` template.
            ZOMBIE_YEOMAN_TEMPLATE.0
        } else {
            raw_hp
        };
        let ap_m = if live_rap > 0 {
            live_rap as i16
        } else if !is_spawn_mode && raw_hp <= 125 {
            ZOMBIE_YEOMAN_TEMPLATE.1
        } else {
            9
        };
        let rh = if head >= 0 { head } else { legacy * 3 / 4 };
        let rb = if body >= 0 { body } else { legacy };
        (
            ((i32::from(hp_m) * 45 / 100) as i16).max(1),
            hp_m,
            rb,
            body_max.max(rb),
            rh,
            head_max.max(rh),
            ap_m,
        )
    } else {
        let hp = raw_hp.clamp(85, 220);
        let body_a = legacy.min(260);
        (hp, hp, body_a, body_a, body_a * 3 / 4, body_a * 3 / 4, 6)
    };
    // Exact `bgp_necro_minion_effect.nut:66-72`: Flesh of Iron adds flat temporary natural armor `20 + floor(W/4)`
    // to BOTH Head and Body on ALL raised units (including 0-armor Pale Corpse Shot zombies).
    if is_bgp && (b.actors[uid].perks & PERK_FLESH_OF_IRON) != 0 {
        let w = b.actors[uid].effective_necro_will();
        let foi_bonus = 20 + (w / 4);
        r_head = r_head.saturating_add(foi_bonus);
        r_head_max = r_head_max.saturating_add(foi_bonus);
        r_arm = r_arm.saturating_add(foi_bonus);
        r_arm_max = r_arm_max.saturating_add(foi_bonus);
    }
    let corpse_gear = b.corpse_gear_info(rtu);
    b.consume_corpse(rtu);
    let nu = b.n_actors;
    let mut z = FlatActor::default();
    z.uid = nu as u16;
    z.side = side;
    z.orig_side = side;
    z.tile = rt;
    z.skills = SK_PRIMARY_MELEE;
    z.morale = MORALE_IGNORE;
    z.hp_max = r_hp_max;
    z.hp = r_hp;
    z.body_arm_max = r_arm_max;
    z.body_arm = r_arm;
    z.head_arm_max = r_head_max;
    z.head_arm = r_head;
    if is_dog_corpse {
        // #124: Resurrected undead wardog / warhound inherits species template, bite slot, and fatigue rule.
        let is_wd = sk == CORPSE_SPAWN_WARDOG;
        let stam_pen = corpse_gear.map_or(0, |cg| cg.stam_pen.max(0));
        z.flags = FL_ALIVE | FL_UNDEAD | FL_BEAST | FL_SUMMON | FL_IMM_DISARM;
        z.undead_fatigue_rule = 1;
        z.ap_max = if r_ap_max > 0 { r_ap_max } else if is_wd { 12 } else { 11 };
        z.ap = z.ap_max;
        z.fat_max = (if is_wd { 130 } else { 140 } - stam_pen).max(40);
        z.base_stamina = z.fat_max;
        z.fat_rec = 15;
        z.msk = if is_wd { 55 } else { 60 };
        z.rsk = 0;
        z.mdef = if is_wd { 25 } else { 20 };
        z.rdef = if is_wd { 30 } else { 20 };
        z.init = (if is_wd { 130 } else { 110 } - stam_pen).max(10);
        z.brav = if is_wd { 50 } else { 60 };
        z.pri_ap = 5;
        z.pri_fat = 10;
        z.pri_min_r = 1;
        z.pri_max_r = 1;
        z.ideal_range = 1;
        z.dmg_min = if is_wd { 20 } else { 25 };
        z.dmg_max = if is_wd { 35 } else { 40 };
        z.arm_mult = 0.40;
        z.dir_mult = if is_wd { 0.10 } else { 0.15 };
        z.perks |= PERK_PATHFINDER | PERK_STEEL_BROW;
        z.perks2 |= PERK2_IMM_POISON;
    } else {
        z.flags = FL_ALIVE | FL_UNDEAD | FL_IS_ZOMBIE | FL_SUMMON;
        z.undead_fatigue_rule = 2; // Raised zombies are fatigue-exempt
        z.ap_max = r_ap_max;
        z.ap = r_ap_max;
        z.fat_rec = 15;
        if is_pale_shot {
            // Pale Corpse Shot spawns an unarmed zombie (`zombie_bite`: 15-35 dmg, 45 msk, -5/-5 def, 45 init).
            z.msk = 45;
            z.rsk = 5;
            z.mdef = -5;
            z.rdef = -5;
            z.init = 45;
            z.dmg_min = 15;
            z.dmg_max = 35;
            z.pri_ap = 4;
            z.pri_fat = 0;
            z.pri_is_wep = 0;
        } else if let Some(cg) = corpse_gear {
            // #116: Inherit actual shield, weapon damage/skills, and stamina-adjusted initiative from the fallen corpse.
            z.msk = if r_arm_max >= 120 { 60 } else { 50 };
            z.rsk = 0;
            let base_mdef = if r_arm_max >= 120 { 5i16 } else { -5i16 };
            let base_rdef = -5i16;
            z.mdef = base_mdef;
            z.rdef = base_rdef;
            z.init = (45 - cg.stam_pen).clamp(-40, 100);
            if cg.sh_mdef > 0 {
                let sm = i16::from(cg.sh_mdef);
                let sr = i16::from(cg.sh_rdef.max(cg.sh_mdef));
                z.flags |= FL_HAS_SHIELD;
                z.sh_cond = cg.sh_cond.max(16);
                z.sh_mdef = sm;
                z.sh_rdef = sr;
                z.r1_sh_mdef = sm;
                z.r1_sh_rdef = sr;
                z.mdef += sm;
                z.rdef += sr;
                z.skills |= SK_SHIELDWALL | SK_KNOCK_BACK;
            }
            if cg.dmg_max > 0 {
                z.dmg_min = cg.dmg_min.max(10);
                z.dmg_max = cg.dmg_max.max(z.dmg_min);
                z.pri_ap = cg.pri_ap.clamp(3, 6);
                z.pri_max_r = cg.max_r.clamp(1, 2);
                z.pri_is_wep = 1;
                if (cg.wep_flags & (1 << 0)) != 0 { z.flags |= FL_IS_2H; }
                if (cg.wep_flags & (1 << 1)) != 0 { z.flags2 |= FL2_HAS_FLAIL_WEP; }
                if (cg.wep_flags & (1 << 2)) != 0 { z.flags2 |= FL2_HAS_SWORD_WEP; }
                if (cg.wep_flags & (1 << 3)) != 0 { z.flags2 |= FL2_HAS_HAMMER_WEP; }
                if (cg.wep_flags & (1 << 4)) != 0 { z.flags2 |= FL2_HAS_MACE_WEP; }
                if (cg.wep_flags & (1 << 5)) != 0 { z.flags |= FL_HAS_CLEAVER_WEP; }
                if (cg.wep_flags & (1 << 6)) != 0 { z.flags2 |= FL2_HAS_SPEAR_WEP; }
                if (cg.wep_flags & (1 << 7)) != 0 { z.wep_is_axe = 1; }
            } else {
                z.dmg_min = 15;
                z.dmg_max = 35;
                z.pri_ap = 4;
                z.pri_is_wep = 0;
            }
            z.pri_fat = 0;
        } else {
            // Legacy payload without corpse gear breakdown.
            z.msk = if r_arm_max >= 120 { 60 } else { 50 };
            z.rsk = 0;
            z.mdef = if r_arm_max >= 120 { 5 } else { -5 };
            z.rdef = -5;
            z.init = 20;
            z.dmg_min = if r_arm_max >= 120 { 45 } else { 25 };
            z.dmg_max = if r_arm_max >= 120 { 65 } else { 45 };
            z.pri_ap = 4;
            z.pri_fat = 0;
        }
    }
    z.base_mdef = z.mdef;
    z.base_rdef = z.rdef;
    z.base_init = z.init;
    z.set_init_base(z.init as f32);
    z.r1_msk_unbaked = z.msk as f32;
    z.r1_rsk_unbaked = z.rsk as f32;
    z.r1_mdef_unbaked = z.mdef as f32;
    z.r1_rdef_unbaked = z.rdef as f32;
    z.master_uid = uid as i16;
    if is_bgp {
        z.effects2 |= EFF2_NECRO_MINION | EFF2_PALE_UD | EFF2_NON_PLAYER_CTRL;
        z.ally_role = AllyRole::Raised;
        z.faction = if b.actors[uid].faction == 1 { 2 } else { b.actors[uid].faction };
    }
    if (b.actors[uid].perks & PERK_NECRO_FLY_SWARM) != 0 {
        z.perks2 |= PERK2_FLY_SWARM_MINION;
    }
    z.hydrate_default_skill_slots();
    if !is_dog_corpse {
        if let Some(sec_sl) = z.secondary_attack_slot() {
            if !z.has_skill_slot(sec_sl.ssid) {
                let mut s2 = sec_sl;
                s2.fat_cost = 0;
                z.push_skill_slot(s2);
            }
        }
    }
    if !is_bgp && (side != 0 || b.actors[uid].enemy_reply) && r_flags & CORPSE_RFLAG_PALE_SOUL != 0 {
        z.effects |= EFF_PALE_BOUND_SOUL;
        b.soul_chain_marked_uid = nu as i16;
        b.soul_chain_avail = 0;
    }
    b.actors[nu] = z;
    b.occ_actor[rtu] = nu as i16;
    b.push_tq(nu as u16);
    b.n_actors += 1;
    b.refresh_dynamic_auras();
    if is_bgp {
        trigger_grandmaster_pulse(b, uid);
    }
}

/// `onActorKilled` of a zombie: the men it kills rise two or three rounds later.
pub fn raise_infected(b: &mut FlatBattleState) {
    if b.graves.infected.is_empty() {
        return;
    }
    let round = b.round;
    for (due, tile, killer) in std::mem::take(&mut b.graves.infected) {
        if due > round {
            b.graves.infected.push((due, tile, killer));
        } else if b.corpse_tile[tile as usize] & CORPSE_PRESENT != 0 && b.occ_actor[tile as usize] < 0 && b.n_actors < MAX_ACTORS {
            rise_from_corpse(b, killer as usize, tile, false);
        }
    }
}

/// A live slot and wkFat are already priced. Generated templates carry base fatigue.
pub(super) fn weaken_cost(a: &FlatActor) -> (i16, i16) {
    if let Some(i) = a.find_skill_slot_idx(SSID_PALE_WEAKEN) {
        return a.slot_ap_fat_by_idx(i);
    }
    let fat = i16::from(a.weaken_fat);
    (
        i16::from(a.weaken_ap),
        if a.weaken_fat_quoted {
            fat
        } else {
            a.active_skill_fat_cost(fat)
        },
    )
}

pub(super) fn can_cast_weaken(a: &FlatActor, round: u16) -> bool {
    if a.skills & SK_PALE_WEAKEN == 0
        || a.weaken_cast_round == round
        || a.is_stunned()
        || a.is_sleeping()
        || a.is_captive()
        || a.is_swallowed()
        || a.is_live_slot_root_unusable(SSID_PALE_WEAKEN)
    {
        return false;
    }
    let (ap, fat) = weaken_cost(a);
    a.ap >= ap && a.can_afford_skill_fat(fat)
}

pub(super) fn weaken_reaches(b: &FlatBattleState, uid: usize, ti: usize) -> bool {
    let a = &b.actors[uid];
    let t = &b.actors[ti];
    let (_, hi) = a.slot_range(SSID_PALE_WEAKEN, 2, i32::from(a.weaken_range));
    a.alive_on_map()
        && t.alive_on_map()
        && !t.non_combatant()
        && a.side != t.side
        && (2..=hi).contains(&b.map.tile_dist(a.tile, t.tile))
        && b.tracks_foe(uid, ti)
        && b.is_root_skill_target_ok(
            uid,
            a.find_skill_slot_idx(SSID_PALE_WEAKEN),
            SSID_PALE_WEAKEN,
            ti,
        )
}

pub fn execute_weaken(b: &mut FlatBattleState, uid: usize, target: usize) -> bool {
    if uid >= b.n_actors || target >= b.n_actors {
        return false;
    }
    let a = &b.actors[uid];
    let t = &b.actors[target];
    if !can_cast_weaken(a, b.round) || !weaken_reaches(b,uid,target) {
        return false;
    }
    let side = a.side;
    let aoe = a.weaken_aoe;
    let duration = if a.perks & PERK_NECRO_GRANDMASTER != 0 { 3 } else { 2 };
    let will = a.effective_necro_will();
    let penalty = (2 + will / 20).min(100) as i8;
    let adjacent = b.map.neighbors[t.tile as usize];
    let caster = &mut b.actors[uid];
    let (cost,w_fat) = weaken_cost(caster);
    caster.ap -= cost;
    caster.pay_action_fatigue(w_fat);
    caster.weaken_cast_round = b.round;
    caster.used_skill = 1;
    let damage = b.rng.randint(12, 20) as i16;
    let channels=b.actors[target].elem.enabled() || b.actors[uid].elem.enabled();
    let seq=if channels {crate::combat::elements::begin_action(b)} else {0};
    if channels {
        crate::combat::elements::deal(b,Some(uid),target,NECRO,damage as f32,0,crate::combat::elements::Mode::Direct,true,false,false,seq);
    } else {apply_direct_hp_damage(b, uid, target, damage);}
    if b.actors[target].alive() {
        b.actors[target].weaken_turns = duration;
        b.actors[target].weaken_penalty = penalty;
        for (i, actor) in b.actors[..b.n_actors].iter_mut().enumerate() {
            if i == target {
                actor.prey_turns = duration;
                actor.effects |= EFF_PALE_PREY;
            } else {
                actor.prey_turns = 0;
                actor.effects &= !EFF_PALE_PREY;
            }
        }
    }
    if aoe {
        for tile in adjacent.into_iter().filter(|&tile| tile >= 0) {
            let neighbor = b.occ_actor[tile as usize];
            if neighbor < 0 {
                continue;
            }
            let neighbor = neighbor as usize;
            if b.actors[neighbor].side == side || !b.actors[neighbor].alive_on_map() {
                continue;
            }
            if channels {
                crate::combat::elements::deal(b,Some(uid),neighbor,NECRO,(damage/2) as f32,0,crate::combat::elements::Mode::Direct,false,false,false,seq);
            } else {apply_direct_hp_damage(b, uid, neighbor, damage / 2);}
            if b.actors[neighbor].alive() {
                b.actors[neighbor].weaken_turns = duration;
                b.actors[neighbor].weaken_penalty = penalty;
            }
        }
    }
    b.refresh_dynamic_auras();
    trigger_grandmaster_pulse(b, uid);
    true
}

pub(super) fn weaken_target_score(b: &FlatBattleState, uid: usize, target: usize) -> f32 {
    let caster = &b.actors[uid];
    let enemy = &b.actors[target];
    if !weaken_reaches(b,uid,target) { return 0.0; }
    let splash_cnt = if caster.weaken_aoe {
        b.map.neighbors[enemy.tile as usize]
            .iter()
            .filter(|&&t| {
                t >= 0
                    && (t as usize) < b.map.n_tiles
                    && b.occ_actor[t as usize] >= 0
                    && {
                        let ou = b.occ_actor[t as usize] as usize;
                        b.actors[ou].alive_on_map() && b.actors[ou].side != caster.side
                    }
            })
            .count()
    } else {
        0
    };
    let splash = splash_cnt > 0;
    if enemy.hp <= 16 || splash || enemy.prey_turns == 0 {
        enemy_threat_score(enemy)
            + (splash_cnt as f32) * 25.0
            + if enemy.hp <= 16 { 25.0 } else { 0.0 }
    } else {
        0.0
    }
}

fn possession_quote(b: &FlatBattleState, uid: usize, ti: usize) -> Option<(Option<usize>, i16, i16)> {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return None;
    }
    let (caster, target) = (&b.actors[uid], &b.actors[ti]);
    if ti == uid || !target.alive_on_map() || !caster.alive_on_map() || caster.side != target.side
        || !target.is_undead() || target.possessed_turns > 0 || target.effects & EFF_POSSESSED != 0
        || b.holds_possession(uid) || (caster.skills & SK_POSSESS == 0 && !caster.has_skill_slot(SSID_POSSESS_UNDEAD))
        || (!caster.is_chief() && target.flags & FL_IS_ZOMBIE == 0) {
        return None;
    }
    let pos_slot_opt = caster.find_skill_slot_idx(SSID_POSSESS_UNDEAD);
    if b.actors[uid].is_live_slot_root_unusable(SSID_POSSESS_UNDEAD)
        || !b.is_root_skill_target_ok(uid, pos_slot_opt, SSID_POSSESS_UNDEAD, ti)
    {
        return None;
    }
    let (ap_c, fc) = if b.actors[uid].is_chief() || (b.actors[uid].live_necro_quotes & 2) != 0 {
        b.actors[uid].necro_spell_ap_fat(
            SSID_POSSESS_UNDEAD,
            2,
            b.actors[uid].possess_ap,
            b.actors[uid].possess_fat,
        )
    } else {
        b.actors[uid].slot_ap_fat(SSID_POSSESS_UNDEAD, 3, 10)
    };
    let max_rng = (b.actors[uid].possess_range as i32).max(1);
    if b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile) > max_rng {
        return None;
    }
    if b.actors[uid].ap < ap_c || !b.actors[uid].can_afford_skill_fat(fc) {
        return None;
    }
    Some((pos_slot_opt, ap_c, fc))
}

/// Execute the same quote used when considering a teammate's wait.
pub fn execute_possess_skill(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    let Some((_slot, ap_c, fc)) = possession_quote(b, uid, ti) else { return false };
    #[cfg(feature="decision-trace")]
    crate::policy::observation::mark(b,uid,_slot,"actives.possess_undead",ti as i16,b.actors[ti].tile);
    if !b.actors[uid].is_chief() {
        b.actors[uid].ap -= ap_c;
        b.actors[uid].pay_action_fatigue(fc);
        b.actors[uid].used_skill = 1;
        possess(b, uid, ti);
        return true;
    }
    let dur = 2 + if (b.actors[uid].perks & PERK_NECRO_GRANDMASTER) != 0 { 1 } else { 0 };
    let caster_w = b.actors[uid].effective_necro_will();
    b.actors[uid].ap -= ap_c;
    b.actors[uid].pay_action_fatigue(fc);
    b.actors[uid].used_skill = 1;
    b.actors[ti].possessed_turns = dur;
    b.actors[ti].possess_will = caster_w;
    b.actors[ti].effects |= EFF_POSSESSED;
    b.actors[ti].possessor = uid as i16;
    b.actors[ti].ap = b.actors[ti].dynamic_ap_max();
    trigger_grandmaster_pulse(b, uid);
    true
}

/// `onUse` of `actives.possess_undead`: 12 action points at once, until the end of the target's turn.
fn possess(b: &mut FlatBattleState, uid: usize, target: usize) {
    let t = &mut b.actors[target];
    t.possessed_turns = 1;
    t.possess_will = 0;
    t.possessor = uid as i16;
    t.effects |= EFF_POSSESSED;
    if t.is_turn_done == 0 {
        t.ap = t.dynamic_ap_max();
    }
}

/// Score all legal Curse of Ages center tiles within `[rmin, rmax]` (including empty & ally-occupied tiles
/// adjacent to at least 1 visible foe). Returns sorted `(score, center_tile, occ_enemy_uid_or_neg1)`.
pub fn score_curse_of_ages_centers(
    b: &FlatBattleState,
    uid: usize,
    foes: &[usize],
    slot_opt: Option<usize>,
    rmin: i32,
    rmax: i32,
    refresh_1_w: f32,
    refresh_hi_w: f32,
) -> Vec<(f32, i16, i16)> {
    if uid >= b.n_actors || foes.is_empty() {
        return Vec::new();
    }
    let a = b.actors[uid];
    if a.tile < 0 {
        return Vec::new();
    }
    let mut seen_tiles: Vec<i16> = Vec::with_capacity(foes.len() * 4);
    for &fi in foes {
        let et = b.actors[fi].tile;
        if et < 0 || (et as usize) >= b.map.n_tiles {
            continue;
        }
        let mut ring = [-1i16; 7];
        ring[0] = et;
        let mut nr = 1usize;
        for dir in 0..6 {
            let nb = b.map.neighbors[et as usize][dir];
            if nb >= 0 && (nb as usize) < b.map.n_tiles {
                ring[nr] = nb;
                nr += 1;
            }
        }
        for &ct in &ring[..nr] {
            let d = b.map.tile_dist(a.tile, ct);
            if d < rmin || d > rmax {
                continue;
            }
            if !b.is_root_skill_tile_ok(uid, SSID_CURSE_AGES, ct) {
                continue;
            }
            let occ_chk = b.occ_actor[ct as usize];
            if occ_chk >= 0
                && (occ_chk as usize) < b.n_actors
                && !b.is_root_skill_target_ok(uid, slot_opt, SSID_CURSE_AGES, occ_chk as usize)
            {
                continue;
            }
            if !seen_tiles.contains(&ct) {
                seen_tiles.push(ct);
            }
        }
    }
    let mut scored: Vec<(f32, i16, i16)> = Vec::with_capacity(seen_tiles.len());
    for ct in seen_tiles {
        let mut cl_sc = 0.0f32;
        let mut n_hit = 0u32;
        for &fj in foes {
            let ej = &b.actors[fj];
            if ej.tile >= 0 && b.map.tile_dist(ct, ej.tile) <= 1 {
                let fm = if ej.curse_turns == 0 {
                    1.0
                } else if ej.curse_turns <= 1 {
                    refresh_1_w
                } else {
                    refresh_hi_w
                };
                cl_sc += (super::threat::enemy_threat_score(ej) + 12.0) * fm;
                n_hit += 1;
            }
        }
        if cl_sc > 0.0 {
            let occ = b.occ_actor[ct as usize];
            let occ_enemy = if occ >= 0
                && (occ as usize) < b.n_actors
                && b.actors[occ as usize].alive()
                && !b.actors[occ as usize].non_combatant()
                && b.actors[occ as usize].side != a.side
            {
                occ as i16
            } else {
                -1
            };
            // Tiny deterministic tie-break favoring higher enemy hit count, then enemy-occupied center on exact tie
            let tie_b = (n_hit as f32) * 0.01 + if occ_enemy >= 0 { 0.001 } else { 0.0 };
            scored.push((cl_sc + tie_b, ct, occ_enemy));
        }
    }
    scored.sort_by(|x, y| y.0.total_cmp(&x.0).then(x.1.cmp(&y.1)));
    scored
}

/// Gen 88 (#18): Pale/BGP Curse of Ages centered on ANY legal tile `ct` (empty, ally-occupied, or enemy-occupied) —
/// 6 AP / 24 Fat (5/18 mastered), r=1..7 (8 Scourge), 7-hex AoE (center + 6 neighbors, friendly-safe), 3/4 turns,
/// armor decay `10 + W/4` per hit.
pub fn execute_curse_of_ages_tile_rs(b: &mut FlatBattleState, uid: usize, ct: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || ct < 0 || (ct as usize) >= b.map.n_tiles {
        return false;
    }
    let a = b.actors[uid];
    if (a.skills & SK_CURSE_AGES) == 0 || a.is_live_slot_root_unusable(SSID_CURSE_AGES) {
        return false;
    }
    let (cu_ap, cu_fat) = a.slot_ap_fat(SSID_CURSE_AGES, 6, 24);
    let (cu_rmin, cu_rmax) = a.slot_range(SSID_CURSE_AGES, 1, 7);
    let d = b.map.tile_dist(a.tile, ct);
    if d < cu_rmin || d > cu_rmax || a.ap < cu_ap || !a.can_afford_skill_fat(cu_fat) {
        return false;
    }
    b.actors[uid].ap -= cu_ap;
    b.actors[uid].pay_action_fatigue(cu_fat);
    on_actor_used_active_skill(b, uid, false);
    let dur: i8 = if (a.perks & PERK_NECRO_GRANDMASTER) != 0 { 4 } else { 3 };
    let w = a.effective_necro_will() as i32;
    let decay: i8 = (10 + w / 4).clamp(1, 120) as i8;
    let mut ring = [-1i16; 7];
    ring[0] = ct;
    let mut nr = 1usize;
    for dir in 0..6 {
        let nb = b.map.neighbors[ct as usize][dir];
        if nb >= 0 && (nb as usize) < b.map.n_tiles {
            ring[nr] = nb;
            nr += 1;
        }
    }
    for &t in &ring[..nr] {
        let occ = b.occ_actor[t as usize];
        if occ < 0 {
            continue;
        }
        let tu = occ as usize;
        if b.actors[tu].alive() && !b.actors[tu].non_combatant() && b.actors[tu].side != a.side {
            b.actors[tu].curse_turns = dur;
            // Gen 88 (#18): Exact `bgp_curse_of_ages_effect.nut:40-45` directly overwrites `Decay` on refresh!
            b.actors[tu].curse_decay = decay;
            b.actors[tu].effects |= EFF_CURSED;
        }
    }
    b.refresh_dynamic_auras();
    trigger_grandmaster_pulse(b, uid);
    true
}

/// Backward-compatible wrapper centering Curse of Ages on hostile actor `ti`'s tile.
pub fn execute_curse_of_ages_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    if b.actors[ti].side == b.actors[uid].side {
        return false;
    }
    execute_curse_of_ages_tile_rs(b, uid, b.actors[ti].tile)
}

/// Gen 88 (#19): Pale/BGP Necro Infusion — 4 AP / 16 Fat (3/12 mastered), r=1..8, 2/3 turns,
/// refreshable; heals `10 + W/4` HP & restores `10 + W/6` Fatigue every cast;
/// grants up to `+2 AP` ONLY on initial application (`!had_infusion`) when target has not ended turn.
fn infusion_quote(b: &FlatBattleState, uid: usize, ti: usize) -> Option<(Option<usize>, i16, i16)> {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return None;
    }
    let a = &b.actors[uid];
    let al = &b.actors[ti];
    let slot = a.find_skill_slot_idx(SSID_NECRO_INFUSION);
    if (a.skills & SK_INFUSE) == 0 || uid == ti || !a.alive_on_map() || !al.alive_on_map()
        || !b.is_root_skill_target_ok(uid, slot, SSID_NECRO_INFUSION, ti)
        || al.side != a.side
        || !al.is_undead()
        || a.is_live_slot_root_unusable(SSID_NECRO_INFUSION)
    {
        return None;
    }
    let (inf_ap, inf_fat) = a.slot_ap_fat(SSID_NECRO_INFUSION, 4, 16);
    let (inf_rmin, inf_rmax) = a.slot_range(SSID_NECRO_INFUSION, 1, 8);
    let d = b.map.tile_dist(a.tile, al.tile);
    if d < inf_rmin || d > inf_rmax || a.ap < inf_ap || !a.can_afford_skill_fat(inf_fat) {
        return None;
    }
    Some((slot, inf_ap, inf_fat))
}

/// At one AP, consider deferral only if a still-queued ally can already
/// afford a legal AP-granting spell at this position. Do not assume that
/// ally will actually cast it, reserve a target, or credit any AP here.
pub(super) fn pending_ap_support(b: &FlatBattleState, uid: usize) -> bool {
    let target = &b.actors[uid];
    if target.ap != 1 || target.side != 0 || b.is_mirror || !target.is_undead()
        || !b.may_defer(uid) { return false; }
    let fresh = target.infusion_turns == 0 && target.effects & EFF_INFUSED == 0;
    b.turn_queue[b.tq_head..b.tq_tail].iter().any(|&i| {
        let ally = usize::from(i);
        if ally >= b.n_actors || ally == uid { return false; }
        let a = &b.actors[ally];
        if a.side != target.side || a.is_turn_done != 0 || !a.alive_on_map() || a.non_combatant()
            || a.is_stunned() || a.is_sleeping() || a.is_swallowed() || a.is_captive()
            || a.morale == MORALE_FLEEING || a.is_rider_stunned_aloft() { return false; }
        possession_quote(b, ally, uid).is_some() || (fresh && infusion_quote(b, ally, uid).is_some())
    })
}

pub fn execute_necro_infusion_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    let Some((_slot, inf_ap, inf_fat)) = infusion_quote(b, uid, ti) else { return false };
    let a = b.actors[uid];
    #[cfg(feature="decision-trace")]
    super::observation::mark(b,uid,_slot,"actives.bgp_necro_infusion",ti as i16,b.actors[ti].tile);
    b.actors[uid].ap -= inf_ap;
    b.actors[uid].pay_action_fatigue(inf_fat);
    on_actor_used_active_skill(b, uid, false);
    let had_infusion = b.actors[ti].infusion_turns > 0 || (b.actors[ti].effects & EFF_INFUSED) != 0;
    let dur: i8 = if (a.perks & PERK_NECRO_GRANDMASTER) != 0 { 3 } else { 2 };
    let w = a.effective_necro_will() as i32;
    let reflux_hp = b.reflux_heal_amount(ti, (10 + w / 4) as i16);
    let heal_hp = b.apply_crusader_t4_heal_suppression(ti, reflux_hp);
    b.actors[ti].heal_hp_uc_aware(heal_hp);
    if b.actors[ti].fat > 0 {
        let rec_fat = (10 + w / 6) as i16;
        b.actors[ti].fat = (b.actors[ti].fat - rec_fat).max(0);
    }
    b.actors[ti].infusion_turns = dur;
    b.actors[ti].effects |= EFF_INFUSED;
    if !had_infusion && b.actors[ti].is_turn_done == 0 {
        let ap_cap = b.actors[ti].dynamic_ap_max();
        b.actors[ti].ap = (b.actors[ti].ap + 2).min(ap_cap);
    }
    trigger_grandmaster_pulse(b, uid);
    true
}
