//! Ally rescue, consumables, pets and cover.

use super::actions::*;
use super::control::clear_angler_net_6ap;
use crate::combat::{
    apply_fire_tile_damage, apply_fly_swarm_action_fatigue, check_morale_dir,
    clear_cover_ally_link, consume_free_item_swap, consume_offhand_training_if_active,
    flush_pending_death_bursts, is_grave_chill_valid, on_actor_killed,
    on_actor_used_active_skill, on_non_free_skill_executed, quick_hands_swap_ap,
    try_apply_grave_chill,
};
use crate::hex::{has_los, zoc_count_at};
use crate::state::*;

/// Ally rescue / first-aid / heals (`1=break_ally_free`, `2=wake_ally`, `3=bandage_ally`, `4=rf_adjust_dented_armor_ally`, `5=sb_heal_skill`, `6=pale_marrow_paste`).
pub fn execute_ally_rescue_rs(b: &mut FlatBattleState, uid: usize, au: usize, sub: i16) -> bool {
    if uid >= b.n_actors || au >= b.n_actors || !b.actors[uid].alive() || !b.actors[au].alive() {
        return false;
    }
    let a = b.actors[uid];
    if b.actors[au].side != a.side {
        return false;
    }
    let d = b.map.tile_dist(a.tile, b.actors[au].tile);
    if sub != RESC_SUB_SB_HEAL && (b.map.levels[a.tile as usize] - b.map.levels[b.actors[au].tile as usize]).abs() > 1 {
        return false;
    }
    match sub {
        RESC_SUB_BREAK_FREE => {
            if uid == au || d != 1 || !b.actors[au].is_rooted() || a.is_live_slot_root_unusable(SSID_BREAK_ALLY_FREE) {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_BREAK_ALLY_FREE, 4, 15);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[au].effects &= !(EFF_NET | EFF_WEB | EFF_ROOTED);
            clear_angler_net_6ap(&mut b.actors[au]);
            on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            true
        }
        RESC_SUB_WAKE_ALLY => {
            if uid == au || d != 1 || !b.actors[au].is_sleeping() || a.is_live_slot_root_unusable(SSID_WAKE_ALLY) {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_WAKE_ALLY, 4, 10);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[au].effects &= !EFF_SLEEPING;
            on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            true
        }
        RESC_SUB_BANDAGE => {
            if (a.tac_abil_mask & TAC_BANDAGE_ALLY) == 0 || d > 1 || b.actors[au].bleed_stacks == 0 || a.is_live_slot_root_unusable(SSID_BANDAGE_ALLY) {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_BANDAGE_ALLY, 4, 10);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[au].bleed_stacks = 0;
            b.actors[au].bleed_turns = 0;
            on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            true
        }
        RESC_SUB_ADJUST_ARMOR_ALLY => {
            if uid == au
                || (a.tac_abil_mask & TAC_ADJUST_ARMOR_ALLY) == 0
                || a.is_live_slot_root_unusable(SSID_ADJUST_ARMOR_ALLY)
                || d != 1
                || (b.actors[au].effects & EFF_DENTED_ARMOR) == 0
                || zoc_count_at(b, a.tile, a.side) > 0
                || zoc_count_at(b, b.actors[au].tile, b.actors[au].side) > 0
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_ADJUST_ARMOR_ALLY, 7, 20);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            // Exact `rf_adjust_dented_armor_ally_skill.nut`: ONLY removes `effects.rf_dented_armor`; NEVER adds armor durability!
            b.actors[au].effects &= !EFF_DENTED_ARMOR;
            b.actors[au].tac_abil_mask &= !TAC_ADJUST_ARMOR;
            on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            true
        }
        RESC_SUB_SB_HEAL => {
            let (rmin, rmax) = a.slot_range(SSID_SB_HEAL, 0, 5);
            if (a.tac_abil_mask & TAC_SB_HEAL) == 0
                || a.is_live_slot_root_unusable(SSID_SB_HEAL)
                || ((a.flags2 & FL2_LIVE_SKILLS) != 0 && a.sb_heal_charges == 0)
                || (d > 0 && !(rmin..=rmax).contains(&d))
                || (d == 0 && rmin > 0 && a.find_skill_slot(SSID_SB_HEAL).map_or(false, |sl| sl.min_r > 0))
            {
                return false;
            }
            let tgt = &b.actors[au];
            if tgt.hp >= tgt.hp_max && tgt.body_arm >= tgt.body_arm_max && tgt.head_arm >= tgt.head_arm_max && tgt.bleed_stacks == 0 {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_SB_HEAL, 3, 15);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            if b.actors[uid].sb_heal_charges > 0 {
                b.actors[uid].sb_heal_charges -= 1;
                if b.actors[uid].sb_heal_charges == 0 {
                    b.actors[uid].tac_abil_mask &= !TAC_SB_HEAL;
                }
            }
            // Exact `sb_heal_skill.nut`: heals `20 + floor(bravery * 0.5)` HP and repairs `80 + floor(bravery * 0.5)` head/body armor
            let brv_half = (b.actor_effective_bravery(uid).max(0.0) * 0.5).floor() as i16;
            let hp_add = 20 + brv_half;
            let arm_add = 80 + brv_half;
            b.actors[au].hp = (b.actors[au].hp + hp_add).min(b.actors[au].hp_max);
            b.actors[au].body_arm = (b.actors[au].body_arm + arm_add).min(b.actors[au].body_arm_max);
            b.actors[au].head_arm = (b.actors[au].head_arm + arm_add).min(b.actors[au].head_arm_max);
            b.actors[au].bleed_stacks = 0;
            b.actors[au].bleed_turns = 0;
            on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            true
        }
        RESC_SUB_MARROW_PASTE => {
            if (a.tac_abil_mask & TAC_MARROW_PASTE) == 0
                || a.is_live_slot_root_unusable(SSID_MARROW_PASTE)
                || d > 1
                || !b.actors[au].is_undead()
                || (b.actors[au].hp >= b.actors[au].hp_max && b.actors[au].bleed_stacks == 0)
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_MARROW_PASTE, 4, 10);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[uid].tac_abil_mask &= !TAC_MARROW_PASTE;
            let heal = ((b.actors[au].hp_max as i32) / 4).max(10) as i16;
            b.actors[au].hp = (b.actors[au].hp + heal).min(b.actors[au].hp_max);
            b.actors[au].bleed_stacks = 0;
            b.actors[au].bleed_turns = 0;
            on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            true
        }
        _ => false,
    }
}

/// Source, cost and targeting must agree between search and the simulated action.
pub(super) struct BombAction {
    bit: u8,
    sub: i16,
    in_bag: bool,
    sling: bool,
    sw_ap: i16,
    ap_c: i16,
    fat_c: i16,
    min_r: i32,
    max_r: i32,
}

impl BombAction {
    pub(super) fn prepare(b: &FlatBattleState, uid: usize, sub: i16) -> Option<Self> {
        let a = &b.actors[uid];
        let bit = match sub {
            BOMB_SUB_FIRE => BOMB_FIRE,
            BOMB_SUB_DAZE => BOMB_DAZE,
            BOMB_SUB_SMOKE => BOMB_SMOKE,
            BOMB_SUB_ACID => BOMB_ACID,
            BOMB_SUB_HOLY => BOMB_HOLY,
            BOMB_SUB_GRAVE_CHILL => BOMB_GRAVE_CHILL,
            _ => return None,
        };
        if a.bomb_mask & bit == 0 || a.tile < 0 {
            return None;
        }
        let ssid = bomb_ssid_from_sub(sub);
        let slot = a.find_skill_slot(ssid);
        if slot.is_some() && a.is_live_slot_root_unusable(ssid) {
            return None;
        }
        let in_bag = slot.is_none() && a.bag_bomb_mask & bit != 0;
        // Old payloads with no slot may identify a single equipped sling subtype.
        let equipped = a.bomb_mask & BOMB_ANY_MASK & !a.bag_bomb_mask & !BOMB_GRAVE_CHILL;
        let legacy_sling = slot.is_none() && a.sling_bomb_mask == 0
            && equipped == bit && a.bomb_mask & BOMB_SLING_RANGE != 0;
        let sling = !in_bag && sub != BOMB_SUB_GRAVE_CHILL
            && (a.sling_bomb_mask & bit != 0 || legacy_sling
                || slot.is_some_and(|s| s.flags & SSLOT_FL_LIVE_CHECKED == 0 && (s.min_r >= 2 || s.max_r >= 5)));
        if sling && zoc_count_at(b, a.tile, a.side) > 0 {
            return None;
        }
        let sw_ap = if in_bag { quick_hands_swap_ap(a, false, false) } else { 0 };
        let def_fat = if sling { 25 } else if sub == BOMB_SUB_GRAVE_CHILL && a.perks & PERK_MAST_THROWING != 0 {
            15
        } else {
            20
        };
        let (mut ap_c, fat_c) = a.slot_ap_fat(ssid, 5, def_fat);
        if in_bag
            && (a.perks2 & PERK2_OFFHAND_TRAINING) != 0
            && a.offhand_train_spent == 0
            && !a.is_2h()
            && !a.has_shield()
            && (a.bag_bomb_light_mask & bit) != 0
        {
            ap_c = 0;
        }
        if a.ap < sw_ap + ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
            return None;
        }
        let (min_r, max_r) = a.slot_range(ssid, if sling { 2 } else { 1 }, if sling { 6 } else { 3 });
        Some(Self { bit, sub, in_bag, sling, sw_ap, ap_c, fat_c, min_r, max_r })
    }

    pub(super) fn can_target(&self, b: &FlatBattleState, uid: usize, tile: i16) -> bool {
        if tile < 0 || tile as usize >= b.map.n_tiles {
            return false;
        }
        let origin = b.actors[uid].tile;
        if tile == origin {
            return self.sub == BOMB_SUB_SMOKE && !self.sling;
        }
        let delta = b.map.levels[origin as usize] - b.map.levels[tile as usize];
        let extra = if self.sling { delta.max(0) as i32 } else { 0 };
        let d = b.map.tile_dist(origin, tile);
        if d < self.min_r || d > self.max_r + extra || !has_los(&b.map, origin, tile) {
            return false;
        }
        let occ = b.occ_actor[tile as usize];
        match self.sub {
            BOMB_SUB_GRAVE_CHILL => (0..=3).contains(&delta) && occ >= 0 && is_grave_chill_valid(&b.actors[occ as usize]),
            BOMB_SUB_ACID | BOMB_SUB_HOLY => occ >= 0,
            _ => true,
        }
    }
}

pub fn execute_throw_bomb_rs(b: &mut FlatBattleState, uid: usize, dest_tile: i16, bomb_sub: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return false;
    }
    let Some(action) = BombAction::prepare(b, uid, bomb_sub) else { return false; };
    if !action.can_target(b, uid, dest_tile) { return false; }
    let BombAction { bit, in_bag, sling, sw_ap, ap_c, fat_c, .. } = action;
    let a = b.actors[uid];
    if in_bag {
        if sw_ap == 0 {
            consume_free_item_swap(&mut b.actors[uid], false, false);
        }
        b.actors[uid].deep_cuts_target_uid = -1;
    }
    b.actors[uid].ap -= sw_ap + ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    on_actor_used_active_skill(b, uid, false);
    if !sling {
        consume_offhand_training_if_active(b, uid);
    }
    on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
    apply_fly_swarm_action_fatigue(b, uid);
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    b.actors[uid].bomb_mask &= !bit;
    b.actors[uid].sling_bomb_mask &= !bit;
    if b.actors[uid].sling_bomb_mask == 0 {
        b.actors[uid].bomb_mask &= !BOMB_SLING_RANGE;
    }
    b.actors[uid].bag_bomb_mask &= !bit;
    if b.actors[uid].bag_bomb_mask == 0 {
        b.actors[uid].bomb_mask &= !BOMB_IN_BAG;
    }
    if bomb_sub == BOMB_SUB_GRAVE_CHILL {
        // Offhand consumption grants Double Grip (+25% melee) when holding 1H mainhand without shield
        if !in_bag && !a.is_2h() && !a.has_shield() && (b.actors[uid].flags2 & FL2_GAINED_DOUBLE_GRIP) == 0 {
            b.actors[uid].melee_mult *= 1.25;
            b.actors[uid].flags2 |= FL2_GAINED_DOUBLE_GRIP;
        }
        let center_u = b.occ_actor[dest_tile as usize] as usize;
        try_apply_grave_chill(b, center_u);
        let dest_lvl = b.map.levels[dest_tile as usize];
        for dir in 0..6 {
            let nb = b.map.neighbors[dest_tile as usize][dir];
            if nb < 0 || (nb as usize) >= b.map.n_tiles {
                continue;
            }
            if b.rng.randint(1, 100) <= 33 && b.map.levels[nb as usize] <= dest_lvl {
                let nb_occ = b.occ_actor[nb as usize];
                if nb_occ >= 0 {
                    try_apply_grave_chill(b, nb_occ as usize);
                }
            }
        }
        return true;
    }
    let side = a.side;
    let mut ring = [-1i16; 7];
    ring[0] = dest_tile;
    let mut nr = 1usize;
    for dir in 0..6 {
        let nb = b.map.neighbors[dest_tile as usize][dir];
        if nb >= 0 && (nb as usize) < b.map.n_tiles {
            ring[nr] = nb;
            nr += 1;
        }
    }
    if bomb_sub == BOMB_SUB_FIRE {
        for &t in &ring[..nr] {
            b.fire_tile_turns[t as usize] = b.fire_tile_turns[t as usize].max(2);
        }
    }
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
    for (idx, &t) in ring[..nr].iter().enumerate() {
        let occ = b.occ_actor[t as usize];
        if occ < 0 {
            continue;
        }
        let tu = occ as usize;
        if !b.actors[tu].alive() || b.actors[tu].is_immobile_mortar() {
            continue;
        }
        match bomb_sub {
            BOMB_SUB_FIRE => {
                apply_fire_tile_damage(b, tu);
            }
            BOMB_SUB_DAZE => {
                if (b.actors[tu].flags2 & FL2_IMM_DAZE) == 0 {
                    b.actors[tu].daze_turns = b.actors[tu].daze_turns.max(2);
                    b.actors[tu].effects |= EFF_DAZED;
                }
                if !b.actors[tu].is_undead() {
                    check_morale_dir(b, tu, -1, -10);
                }
            }
            BOMB_SUB_SMOKE => {
                if b.actors[tu].side == side {
                    b.actors[tu].effects |= EFF_COVERED_BY_ALLY;
                }
            }
            BOMB_SUB_ACID => {
                let frac = if idx == 0 { 0.22f32 } else { 0.12f32 };
                let min_d = if idx == 0 { 25i16 } else { 12i16 };
                let bd = ((b.actors[tu].body_arm_max as f32) * frac).round().max(min_d as f32) as i16;
                let hd = ((b.actors[tu].head_arm_max as f32) * frac).round().max((min_d / 2) as f32) as i16;
                let b_loss = bd.min(b.actors[tu].body_arm);
                let h_loss = hd.min(b.actors[tu].head_arm);
                b.actors[tu].body_arm = (b.actors[tu].body_arm - b_loss).max(0);
                b.actors[tu].head_arm = (b.actors[tu].head_arm - h_loss).max(0);
                if b.actors[tu].side != side {
                    if side == 0 { b.p_dmg += (b_loss + h_loss) as i32; } else { b.e_dmg += (b_loss + h_loss) as i32; }
                }
            }
            BOMB_SUB_HOLY => {
                if b.actors[tu].is_undead() {
                    let hp_d = if idx == 0 { b.rng.randint(45, 60) } else { b.rng.randint(20, 30) };
                    b.actors[tu].hp -= hp_d as i16;
                    if b.actors[tu].side != side {
                        if side == 0 { b.p_dmg += hp_d; } else { b.e_dmg += hp_d; }
                    }
                    if b.actors[tu].hp <= 0 {
                        on_actor_killed(b, Some(uid), tu, false);
                    }
                }
            }
            _ => {}
        }
    }
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
    if b.death_burst_defer_depth == 0 {
        flush_pending_death_bursts(b);
    }
    true
}

/// Unleash allied Wardog / Wolf / Direwolf on adjacent empty tile (`3 AP, 0 Fat, r=1`).
pub fn execute_unleash_pet_rs(b: &mut FlatBattleState, uid: usize, dest_tile: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.n_actors >= MAX_ACTORS {
        return false;
    }
    let a = b.actors[uid];
    if (a.flags2 & FL2_HAS_UNLEASH_PET) == 0 || dest_tile < 0 || (dest_tile as usize) >= b.map.n_tiles {
        return false;
    }
    if b.occ_actor[dest_tile as usize] >= 0 || b.map.static_blocked[dest_tile as usize] != 0 {
        return false;
    }
    if b.map.tile_dist(a.tile, dest_tile) != 1 || (b.map.levels[a.tile as usize] - b.map.levels[dest_tile as usize]).abs() > 1 {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_UNLEASH_PET, 3, 0);
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.actors[uid].flags2 &= !FL2_HAS_UNLEASH_PET;
    for si in 0..(b.actors[uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
        if b.actors[uid].skill_slots[si].ssid == SSID_UNLEASH_PET {
            b.actors[uid].skill_slots[si].flags &= !SSLOT_FL_USABLE;
        }
    }
    on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
    let nu = b.n_actors;
    let mut pet = FlatActor::default();
    pet.uid = nu as u16;
    pet.side = a.side;
    pet.orig_side = a.side;
    pet.faction = a.faction;
    pet.tile = dest_tile;
    pet.flags = FL_ALIVE | FL_SUMMON | FL_BEAST;
    pet.skills = SK_PRIMARY_MELEE;
    pet.hp_max = 60;
    pet.hp = 60;
    pet.body_arm_max = 35;
    pet.body_arm = 35;
    pet.head_arm_max = 25;
    pet.head_arm = 25;
    pet.ap_max = 12;
    pet.ap = 12;
    pet.msk = 65;
    pet.r1_msk_unbaked = 65.0;
    pet.mdef = 12;
    pet.r1_mdef_unbaked = 12.0;
    pet.rdef = 12;
    pet.r1_rdef_unbaked = 12.0;
    pet.init = 125;
    pet.base_init = 125;
    pet.r1_init_base = 125;
    pet.dmg_min = 25;
    pet.dmg_max = 40;
    pet.pri_ap = 4;
    pet.pri_fat = 8;
    pet.hydrate_default_skill_slots();
    b.actors[nu] = pet;
    b.occ_actor[dest_tile as usize] = nu as i16;
    b.push_tq(nu as u16);
    b.n_actors += 1;
    true
}

/// Gen 88 (#37): Reforged `actives.rf_cover_ally` — bidirectional binding, provider -15 four-stat penalty,
/// ally +5000 initiative & immediate `move_under_cover_ready = 1`.
pub fn execute_cover_ally_rs(b: &mut FlatBattleState, uid: usize, au: usize) -> bool {
    if uid >= b.n_actors || au >= b.n_actors || uid == au || !b.actors[uid].alive() || !b.actors[au].alive() {
        return false;
    }
    let a = b.actors[uid];
    let al = b.actors[au];
    if (a.skills & SK_COVER_ALLY) == 0
        || al.side != a.side
        || !a.has_shield()
        || a.is_rooted()
        || al.is_rooted()
        || al.is_stunned()
        || a.is_live_slot_root_unusable(SSID_COVER_ALLY)
    {
        return false;
    }
    let (cov_ap, cov_fat) = a.slot_ap_fat(SSID_COVER_ALLY, 4, 20);
    if b.map.tile_dist(a.tile, al.tile) != 1
        || (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() > 1
        || a.ap < cov_ap
        || (a.uses_fatigue() && a.fat + cov_fat > a.fat_max)
    {
        return false;
    }
    b.actors[uid].ap -= cov_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + cov_fat).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    consume_offhand_training_if_active(b, uid);
    on_non_free_skill_executed(b, uid, cov_ap, false, false, false, false, false);
    clear_cover_ally_link(b, uid);
    clear_cover_ally_link(b, au);
    b.actors[uid].cover_ally_uid = au as i16;
    b.actors[uid].effects2 |= EFF2_COVERING_ALLY;
    b.actors[au].covered_by_uid = uid as i16;
    b.actors[au].effects |= EFF_COVERED_BY_ALLY;
    b.actors[au].move_under_cover_ready = 1;
    true
}
