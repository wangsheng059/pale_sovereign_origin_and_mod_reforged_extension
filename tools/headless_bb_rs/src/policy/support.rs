//! Ally rescue, consumables, pets and cover.

use super::actions::*;
use super::control::clear_angler_net_6ap;
use crate::combat::{
    free_captive,
    apply_fire_tile_damage, apply_fly_swarm_action_fatigue, check_morale_dir,
    clear_cover_ally_link, consume_free_item_swap, consume_offhand_training_if_active,
    flush_pending_death_bursts, is_grave_chill_valid, on_actor_killed,
    on_actor_used_active_skill, on_non_free_skill_executed,
    try_apply_grave_chill,
};
use crate::hex::{has_los, zoc_count_at, zoc_count_at_layer};
use crate::state::*;

/// Ally rescue / first-aid / heals (`1=break_ally_free`, `2=wake_ally`, `3=bandage_ally`, `4=rf_adjust_dented_armor_ally`, `5=sb_heal_skill`, `6=pale_marrow_paste`).
pub fn execute_ally_rescue_rs(b: &mut FlatBattleState, uid: usize, au: usize, sub: i16) -> bool {
    if uid >= b.n_actors || au >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[au].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    if b.actors[au].side != a.side {
        return false;
    }
    // Airborne units cannot bandage, feed potions, or perform physical first-aid on grounded allies; self-bandage is allowed (§2.9.4 #5).
    if uid != au && sub != RESC_SUB_SB_HEAL && !a.same_layer(&b.actors[au]) {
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
            if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            b.actors[uid].spend_skill_fat(fat_c);
            b.actors[uid].used_skill = 1;
            b.actors[au].effects &= !(EFF_NET | EFF_WEB | EFF_ROOTED);
            clear_angler_net_6ap(&mut b.actors[au]);
            if b.actors[au].ensnared {
                free_captive(b, au, true);
            }
            on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            true
        }
        RESC_SUB_WAKE_ALLY => {
            if uid == au || d != 1 || !b.actors[au].is_sleeping() || a.is_live_slot_root_unusable(SSID_WAKE_ALLY) {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_WAKE_ALLY, 4, 10);
            if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            b.actors[uid].spend_skill_fat(fat_c);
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
            if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            b.actors[uid].spend_skill_fat(fat_c);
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
            if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            b.actors[uid].spend_skill_fat(fat_c);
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
            if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            b.actors[uid].spend_skill_fat(fat_c);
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
            b.actors[au].heal_hp_uc_aware(hp_add);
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
                || !b.actors[au].can_receive_marrow_paste()
            {
                return false;
            }
            let is_handler = a.is_pale_necro_handler();
            let def_ap = if is_handler { 3 } else { 4 };
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_MARROW_PASTE, def_ap, 10);
            if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            b.actors[uid].spend_skill_fat(fat_c);
            b.actors[uid].used_skill = 1;
            b.actors[uid].tac_abil_mask &= !TAC_MARROW_PASTE;
            let pct = if is_handler { 0.3125f32 } else { 0.25f32 };
            let heal = ((b.actors[au].hp_max as f32) * pct).floor().max(1.0) as i16;
            b.actors[au].heal_hp_uc_aware(heal);
            b.actors[au].cleanse_marrow_paste();
            on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            true
        }
        _ => false,
    }
}

/// Source, cost and targeting must agree between search and the simulated action.
#[derive(Copy, Clone)]
pub(super) struct BombAction {
    bit: u8,
    sub: i16,
    pub(super) in_bag: bool,
    pub(super) sling: bool,
    pub(super) slot_idx: Option<usize>,
    sw_ap: i16,
    ap_c: i16,
    fat_c: i16,
    min_r: i32,
    max_r: i32,
}

impl BombAction {
    #[inline]
    fn bit_from_sub(sub: i16) -> Option<u8> {
        match sub {
            BOMB_SUB_FIRE => Some(BOMB_FIRE),
            BOMB_SUB_DAZE => Some(BOMB_DAZE),
            BOMB_SUB_SMOKE => Some(BOMB_SMOKE),
            BOMB_SUB_ACID => Some(BOMB_ACID),
            BOMB_SUB_HOLY => Some(BOMB_HOLY),
            BOMB_SUB_GRAVE_CHILL => Some(BOMB_GRAVE_CHILL),
            _ => None,
        }
    }

    pub(super) fn prepare_for_slot(
        b: &FlatBattleState,
        uid: usize,
        sub: i16,
        slot_opt: Option<usize>,
    ) -> Option<Self> {
        let a = &b.actors[uid];
        let bit = Self::bit_from_sub(sub)?;
        if a.bomb_mask & bit == 0 || a.tile < 0 {
            return None;
        }
        let ssid = bomb_ssid_from_sub(sub);
        if let Some(si) = slot_opt {
            let n_sl = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
            if si >= n_sl || a.skill_slots[si].ssid != ssid {
                return None;
            }
            if a.is_live_slot_idx_root_unusable(si) {
                return None;
            }
            let sl = a.skill_slots[si];
            if (sl.flags & SSLOT_FL_USABLE) == 0 {
                return None;
            }
            let sling = sub != BOMB_SUB_GRAVE_CHILL
                && ((sl.sec_flags & BOMB_SLOT_FL_SLING) != 0
                    || ((sl.flags & SSLOT_FL_LIVE_CHECKED) == 0 && (sl.min_r >= 2 || sl.max_r >= 5)));
            if sling && zoc_count_at_layer(b, a.tile, a.side, a.is_airborne()) > 0 {
                return None;
            }
            let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
            if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
                return None;
            }
            let (min_r, max_r) = a.slot_range_by_idx(si, if sling { 2 } else { 1 }, if sling { 6 } else { 3 });
            return Some(Self {
                bit,
                sub,
                in_bag: false,
                sling,
                slot_idx: Some(si),
                sw_ap: 0,
                ap_c,
                fat_c,
                min_r,
                max_r,
            });
        }

        let (slots, n_slots) = a.matching_skill_slot_indices(&[ssid]);
        for &si in &slots[..n_slots] {
            if let Some(act) = Self::prepare_for_slot(b, uid, sub, Some(si)) {
                return Some(act);
            }
        }
        if (a.bag_bomb_mask & bit) != 0 {
            return Self::prepare_bag(b, uid, sub);
        }
        if n_slots > 0 {
            return None;
        }
        // Old payloads with no slot may identify a single equipped sling subtype.
        let equipped = a.bomb_mask & BOMB_ANY_MASK & !a.bag_bomb_mask & !BOMB_GRAVE_CHILL;
        let legacy_sling = a.sling_bomb_mask == 0
            && equipped == bit && a.bomb_mask & BOMB_SLING_RANGE != 0;
        let sling = sub != BOMB_SUB_GRAVE_CHILL
            && (a.sling_bomb_mask & bit != 0 || legacy_sling);
        if sling && zoc_count_at_layer(b, a.tile, a.side, a.is_airborne()) > 0 {
            return None;
        }
        let def_fat = if sling { 25 } else if sub == BOMB_SUB_GRAVE_CHILL && a.perks & PERK_MAST_THROWING != 0 {
            15
        } else {
            20
        };
        let (ap_c, fat_c) = a.slot_ap_fat(ssid, 5, def_fat);
        if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
            return None;
        }
        let (min_r, max_r) = a.slot_range(ssid, if sling { 2 } else { 1 }, if sling { 6 } else { 3 });
        Some(Self { bit, sub, in_bag: false, sling, slot_idx: None, sw_ap: 0, ap_c, fat_c, min_r, max_r })
    }

    /// Prepare a hand-thrown bomb directly from the actor's bag (`in_bag = true`),
    /// completely ignoring any coexisting equipped/sling `SkillSlot` fatigue cost or range.
    pub(super) fn prepare_bag(b: &FlatBattleState, uid: usize, sub: i16) -> Option<Self> {
        let a = &b.actors[uid];
        let bit = Self::bit_from_sub(sub)?;
        if a.tile < 0 || (a.bomb_mask & bit) == 0 || (a.bag_bomb_mask & bit) == 0 {
            return None;
        }
        let ssid = bomb_ssid_from_sub(sub);
        let (sw_ap, ap_c, fat_c) = a.bag_bomb_ap_fat(sub, bit, ssid);
        if a.ap < sw_ap + ap_c || !a.can_afford_skill_fat(fat_c) {
            return None;
        }
        Some(Self {
            bit,
            sub,
            in_bag: true,
            sling: false,
            slot_idx: None,
            sw_ap,
            ap_c,
            fat_c,
            min_r: 1,
            max_r: 3,
        })
    }

    pub(super) fn prepare(b: &FlatBattleState, uid: usize, sub: i16) -> Option<Self> {
        let (all, cnt) = Self::prepare_all(b, uid, sub);
        if cnt > 0 { all[0] } else { None }
    }

    /// Return all distinct delivery actions for bomb subtype `sub` (hand-thrown 1-3 AND sling 2-6 when both coexist,
    /// or bag/legacy fallback when no concrete equipped slot exists).
    pub(super) fn prepare_all(b: &FlatBattleState, uid: usize, sub: i16) -> ([Option<Self>; 3], usize) {
        let mut out: [Option<Self>; 3] = [None; 3];
        let mut cnt = 0usize;
        let a = &b.actors[uid];
        let bit = Self::bit_from_sub(sub).unwrap_or(0);
        let ssid = bomb_ssid_from_sub(sub);
        let (slots, n_slots) = a.matching_skill_slot_indices(&[ssid]);
        if n_slots > 0 {
            for &si in &slots[..n_slots] {
                if cnt >= out.len() {
                    break;
                }
                if let Some(act) = Self::prepare_for_slot(b, uid, sub, Some(si)) {
                    out[cnt] = Some(act);
                    cnt += 1;
                }
            }
            if cnt > 0 || (a.bag_bomb_mask & bit) == 0 {
                return (out, cnt);
            }
        }
        if let Some(act) = Self::prepare_for_slot(b, uid, sub, None) {
            out[0] = Some(act);
            cnt = 1;
        }
        (out, cnt)
    }

    pub(super) fn can_target(&self, b: &FlatBattleState, uid: usize, tile: i16) -> bool {
        if tile < 0 || tile as usize >= b.map.n_tiles {
            return false;
        }
        let user_air = b.actors[uid].is_airborne();
        if user_air && matches!(self.sub, BOMB_SUB_FIRE | BOMB_SUB_SMOKE) {
            return false;
        }
        let origin = b.actors[uid].tile;
        if tile == origin {
            return self.sub == BOMB_SUB_SMOKE && !self.sling;
        }
        let delta = b.map.levels[origin as usize] - b.map.levels[tile as usize];
        let extra = if self.sling { delta.max(0) as i32 } else { 0 };
        let d = b.map.tile_dist(origin, tile);
        let occ = b.occ_actor[tile as usize];
        let occ_air = occ >= 0 && b.actors[occ as usize].alive() && b.actors[occ as usize].is_airborne();
        if d < self.min_r || d > self.max_r + extra || (!user_air && !occ_air && !has_los(&b.map, origin, tile)) {
            return false;
        }
        match self.sub {
            BOMB_SUB_FIRE | BOMB_SUB_SMOKE => !occ_air,
            BOMB_SUB_GRAVE_CHILL => {
                let lvl_ok = if occ_air { delta.abs() <= 3 } else { (0..=3).contains(&delta) };
                lvl_ok && occ >= 0 && is_grave_chill_valid(&b.actors[occ as usize])
            }
            BOMB_SUB_ACID | BOMB_SUB_HOLY => occ >= 0,
            _ => true,
        }
    }
}

pub fn execute_throw_bomb_rs(b: &mut FlatBattleState, uid: usize, dest_tile: i16, bomb_sub: i16) -> bool {
    execute_throw_bomb_slot_rs(b, uid, dest_tile, bomb_sub, None)
}

pub fn execute_throw_bomb_bag_rs(b: &mut FlatBattleState, uid: usize, dest_tile: i16, bomb_sub: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() {
        return false;
    }
    let Some(action) = BombAction::prepare_bag(b, uid, bomb_sub) else { return false; };
    if !action.can_target(b, uid, dest_tile) {
        return false;
    }
    execute_throw_bomb_action_rs(b, uid, dest_tile, bomb_sub, action)
}

pub fn execute_throw_bomb_slot_rs(
    b: &mut FlatBattleState,
    uid: usize,
    dest_tile: i16,
    bomb_sub: i16,
    slot_opt: Option<usize>,
) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() {
        return false;
    }
    let action = if let Some(si) = slot_opt {
        let Some(act) = BombAction::prepare_for_slot(b, uid, bomb_sub, Some(si)) else { return false; };
        if !act.can_target(b, uid, dest_tile) { return false; }
        act
    } else {
        let (acts, n_acts) = BombAction::prepare_all(b, uid, bomb_sub);
        let mut chosen: Option<BombAction> = None;
        for act in acts[..n_acts].iter().flatten() {
            if act.can_target(b, uid, dest_tile) {
                chosen = Some(*act);
                break;
            }
        }
        let Some(act) = chosen else { return false; };
        act
    };
    execute_throw_bomb_action_rs(b, uid, dest_tile, bomb_sub, action)
}

fn execute_throw_bomb_action_rs(
    b: &mut FlatBattleState,
    uid: usize,
    dest_tile: i16,
    bomb_sub: i16,
    action: BombAction,
) -> bool {
    let BombAction { bit, in_bag, sling, slot_idx, sw_ap, ap_c, fat_c, .. } = action;
    let a = b.actors[uid];
    if in_bag {
        if sw_ap == 0 {
            consume_free_item_swap(&mut b.actors[uid], false, false);
        } else {
            b.actors[uid].sim_swapped_in_turn = 1;
        }
        b.actors[uid].deep_cuts_target_uid = -1;
    }
    b.actors[uid].ap -= sw_ap + ap_c;
    b.actors[uid].spend_skill_fat(fat_c);
    b.actors[uid].used_skill = 1;
    on_actor_used_active_skill(b, uid, false);
    if !sling {
        consume_offhand_training_if_active(b, uid);
    }
    on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
    apply_fly_swarm_action_fatigue(b, uid);
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    // Deduct ONLY the chosen bomb source (hand slot / sling slot / bag), then recompute `bomb_mask`
    // and `sling_bomb_mask` from remaining USABLE slots of this subtype + `bag_bomb_mask`.
    let bomb_ssid = bomb_ssid_from_sub(bomb_sub);
    let n_sl = (b.actors[uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS);
    let slot_is_sling = |sl: SkillSlot| -> bool {
        bomb_sub != BOMB_SUB_GRAVE_CHILL
            && ((sl.sec_flags & BOMB_SLOT_FL_SLING) != 0
                || ((sl.flags & SSLOT_FL_LIVE_CHECKED) == 0 && (sl.min_r >= 2 || sl.max_r >= 5)))
    };
    if in_bag {
        b.actors[uid].bag_bomb_mask &= !bit;
    } else if let Some(si) = slot_idx {
        if si < n_sl && b.actors[uid].skill_slots[si].ssid == bomb_ssid {
            b.actors[uid].skill_slots[si].flags &= !SSLOT_FL_USABLE;
        }
    } else {
        let mut cleared_slot = false;
        for i in 0..n_sl {
            let sl = b.actors[uid].skill_slots[i];
            if sl.ssid == bomb_ssid && (sl.flags & SSLOT_FL_USABLE) != 0 && slot_is_sling(sl) == sling {
                b.actors[uid].skill_slots[i].flags &= !SSLOT_FL_USABLE;
                cleared_slot = true;
                break;
            }
        }
        if !cleared_slot {
            if sling {
                b.actors[uid].sling_bomb_mask &= !bit;
            } else {
                b.actors[uid].bomb_mask &= !bit;
            }
        }
    }
    let mut has_any_slot_for_ssid = false;
    let mut rem_usable_any = false;
    let mut rem_usable_sling = false;
    for i in 0..n_sl {
        let sl = b.actors[uid].skill_slots[i];
        if sl.ssid == bomb_ssid {
            has_any_slot_for_ssid = true;
            if (sl.flags & SSLOT_FL_USABLE) != 0 {
                rem_usable_any = true;
                if slot_is_sling(sl) {
                    rem_usable_sling = true;
                }
            }
        }
    }
    let rem_bag = (b.actors[uid].bag_bomb_mask & bit) != 0;
    if has_any_slot_for_ssid || in_bag {
        if rem_usable_any || rem_bag {
            b.actors[uid].bomb_mask |= bit;
        } else {
            b.actors[uid].bomb_mask &= !bit;
        }
        if rem_usable_sling {
            b.actors[uid].sling_bomb_mask |= bit;
        } else if has_any_slot_for_ssid {
            b.actors[uid].sling_bomb_mask &= !bit;
        }
    } else if rem_bag || (!sling && (b.actors[uid].sling_bomb_mask & bit) != 0) {
        b.actors[uid].bomb_mask |= bit;
    } else if sling {
        // Legacy slotless sling-only bomb consumed.
        b.actors[uid].bomb_mask &= !bit;
    }
    if b.actors[uid].sling_bomb_mask != 0 {
        b.actors[uid].bomb_mask |= BOMB_SLING_RANGE;
    } else {
        b.actors[uid].bomb_mask &= !BOMB_SLING_RANGE;
    }
    if b.actors[uid].bag_bomb_mask == 0 {
        b.actors[uid].bomb_mask &= !BOMB_IN_BAG;
    }
    // Offhand consumption grants Double Grip (+25% melee) when holding 1H mainhand without shield
    if !in_bag && !sling && !a.is_2h() && !a.has_shield() && (b.actors[uid].flags2 & FL2_GAINED_DOUBLE_GRIP) == 0 {
        b.actors[uid].lose_offhand();
    }
    let aimed_air = b.occ_actor[dest_tile as usize] >= 0
        && b.actors[b.occ_actor[dest_tile as usize] as usize].alive()
        && b.actors[b.occ_actor[dest_tile as usize] as usize].is_airborne();
    if bomb_sub == BOMB_SUB_GRAVE_CHILL {
        let center_u = b.occ_actor[dest_tile as usize] as usize;
        try_apply_grave_chill(b, center_u);
        // Aiming at an airborne target deals a single-tile direct hit with zero ground splash;
        // aiming at a ground target splashes only grounded neighbors (§2.2 / §2.8).
        if !aimed_air {
            let dest_lvl = b.map.levels[dest_tile as usize];
            for dir in 0..6 {
                let nb = b.map.neighbors[dest_tile as usize][dir];
                if nb < 0 || (nb as usize) >= b.map.n_tiles {
                    continue;
                }
                if b.rng.randint(1, 100) <= 33 && b.map.levels[nb as usize] <= dest_lvl {
                    let nb_occ = b.occ_actor[nb as usize];
                    if nb_occ >= 0 && !b.actors[nb_occ as usize].is_airborne() {
                        try_apply_grave_chill(b, nb_occ as usize);
                    }
                }
            }
        }
        return true;
    }
    let side = a.side;
    let mut ring = [-1i16; 7];
    ring[0] = dest_tile;
    let mut nr = 1usize;
    let single_air_flask = aimed_air && matches!(bomb_sub, BOMB_SUB_ACID | BOMB_SUB_HOLY);
    if !single_air_flask {
        for dir in 0..6 {
            let nb = b.map.neighbors[dest_tile as usize][dir];
            if nb >= 0 && (nb as usize) < b.map.n_tiles {
                ring[nr] = nb;
                nr += 1;
            }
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
        let tu_air = b.actors[tu].is_airborne();
        if b.actors[tu].elem.enabled() && matches!(bomb_sub,BOMB_SUB_ACID|BOMB_SUB_HOLY) {
            if tu_air==aimed_air {
                crate::combat::elements::apply_vial(b,uid,tu,bomb_sub==BOMB_SUB_HOLY);
            }
            continue;
        }
        match bomb_sub {
            BOMB_SUB_FIRE => {
                if !tu_air {
                    apply_fire_tile_damage(b, tu);
                }
            }
            BOMB_SUB_DAZE => {
                if (b.actors[tu].flags2 & FL2_IMM_DAZE) == 0 {
                    b.daze(tu, 2);
                }
                if !b.actors[tu].is_undead() {
                    check_morale_dir(b, tu, -1, -10);
                }
            }
            BOMB_SUB_SMOKE => {
                if !tu_air && b.actors[tu].side == side {
                    b.actors[tu].effects |= EFF_COVERED_BY_ALLY;
                }
            }
            BOMB_SUB_ACID => {
                if tu_air != aimed_air {
                    continue;
                }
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
                if tu_air != aimed_air {
                    continue;
                }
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

/// Spawn an allied living or undead pet onto `dest_tile` from `b.actors[uid].pet_profile`
/// (falling back to a mod-accurate Wardog or Pale Lich Guard template if unpopulated).
pub fn spawn_pet_from_profile(b: &mut FlatBattleState, uid: usize, dest_tile: i16) -> bool {
    if uid >= b.n_actors
        || b.n_actors >= MAX_ACTORS
        || dest_tile < 0
        || (dest_tile as usize) >= b.map.n_tiles
        || b.occ_actor[dest_tile as usize] >= 0
        || b.map.static_blocked[dest_tile as usize] != 0
    {
        return false;
    }
    let owner = b.actors[uid];
    let prof = if owner.pet_profile.is_present() {
        owner.pet_profile
    } else if owner.is_chief() && (owner.skills & SK_UNLEASH_LICH) != 0 {
        PetSpawnProfile::from_kind_and_owner(PetTemplateKind::UndeadLichGuard, &owner)
    } else {
        PetSpawnProfile::from_kind_and_owner(PetTemplateKind::Wardog, &owner)
    };
    let pf = prof.pflags;
    let is_undead = (pf & PFLAG_UNDEAD) != 0;
    let is_lich = (pf & PFLAG_LICH) != 0;
    let is_ranged = (pf & PFLAG_RANGED) != 0;

    let nu = b.n_actors;
    let mut pet = FlatActor::default();
    pet.uid = nu as u16;
    pet.side = owner.side;
    pet.orig_side = owner.orig_side;
    // Gen 91 Block 0: Non-Lich pets belong to PlayerAnimals (faction 2 for Player faction 1; faction 22 for mirror faction 2)
    // and are non-player-controlled AI units, keeping `FL_SUMMON` so `eval_pve_utility_terminal` stays untouched.
    pet.faction = if !is_lich && owner.faction == 1 {
        2
    } else if !is_lich && owner.faction == 2 {
        22
    } else if owner.faction != 0 {
        owner.faction
    } else {
        2
    };
    pet.tile = dest_tile;
    pet.flags = FL_ALIVE | if is_lich { 0 } else { FL_SUMMON };
    pet.effects2 |= EFF2_NON_PLAYER_CTRL;
    // `wardog.nut`, `warhound.nut` and `warwolf.nut` of Reforged.
    pet.tgt_attr = if is_lich { 1.0 } else { 0.1 };
    if is_lich {
        pet.ally_role = AllyRole::Champion;
        pet.master_uid = uid as i16;
    }
    if (pf & PFLAG_BEAST) != 0 {
        pet.flags |= FL_BEAST;
        if !is_undead {
            pet.perks2 |= PERK2_FRIENDLY_BEAST;
            pet.xp_val = 150;
        }
    }
    if (pf & PFLAG_GOBLIN) != 0 {
        pet.flags |= FL_IS_GOBLIN;
    }
    if (pf & PFLAG_2H) != 0 {
        pet.flags |= FL_IS_2H;
    }
    if (pf & PFLAG_IMM_STUN) != 0 {
        pet.flags |= FL_IMM_STUN;
    }
    if (pf & PFLAG_IMM_KB) != 0 {
        pet.flags |= FL_IMM_KB;
    }
    if (pf & PFLAG_UNHOLD_REGEN) != 0 {
        pet.effects |= EFF_UNHOLD_RACIAL;
    }
    if (pf & PFLAG_LINDWURM) != 0 {
        pet.effects2 |= EFF2_LINDWURM_FLAG;
    }
    if (pf & PFLAG_PATHFINDER) != 0 {
        pet.perks |= PERK_PATHFINDER;
    }
    if (pf & PFLAG_STEEL_BROW) != 0 {
        pet.perks |= PERK_STEEL_BROW;
    }
    if (pf & PFLAG_FEARSOME) != 0 {
        pet.perks |= PERK_FEARSOME;
    }
    if (pf & PFLAG_BATTLE_FORGED) != 0 {
        pet.perks |= PERK_BATTLE_FORGED;
    }
    if (pf & PFLAG_NIMBLE) != 0 {
        pet.perks |= PERK_NIMBLE;
    }
    if (pf & PFLAG_UNDERDOG) != 0 {
        pet.perks |= PERK_UNDERDOG;
    }
    if (pf & PFLAG_NINE_LIVES) != 0 {
        pet.perks |= PERK_NINE_LIVES;
    }
    if (pf & PFLAG_SHIELD_EXP) != 0 {
        pet.perks |= PERK_SHIELD_MASTERY;
    }
    if (pf & PFLAG_DODGE) != 0 {
        pet.perks |= PERK_DODGE;
    }

    if is_undead {
        pet.flags |= FL_UNDEAD | FL_IMM_BLEED;
        pet.perks2 |= PERK2_IMM_POISON;
        pet.morale = MORALE_IGNORE;
        if (pf & PFLAG_SKELETON) != 0 {
            pet.flags |= FL_SKELETON;
        }
        if (pf & PFLAG_ZOMBIE) != 0 {
            pet.flags |= FL_IS_ZOMBIE;
        }
        if is_lich {
            pet.flags |= FL_LICH;
            pet.effects |= EFF_UNYIELDING;
            pet.reach += 1;
            pet.talents.learn(Talent::BarrowDread);
            pet.talents.learn(Talent::DeadCommand);
            b.lich_deployed = 1;
        }
        if (pf & PFLAG_GHOST) != 0 {
            pet.effects |= EFF_GHOST_RACIAL;
            pet.flags |= FL_IMM_ROOT | FL_IMM_DISARM;
        }
        if (pf & PFLAG_VAMPIRE) != 0 {
            pet.perks2 |= PERK2_SANGUINARY;
            pet.perks |= PERK_MAST_CLEAVER;
        }
        if (pf & PFLAG_NECRO_MINION) != 0 {
            pet.master_uid = uid as i16;
            pet.effects2 |= EFF2_NECRO_MINION;
            if (owner.perks & PERK_NECRO_FLY_SWARM) != 0 {
                pet.perks2 |= PERK2_FLY_SWARM_MINION;
            }
        }
        if owner.is_pale_chief() || is_lich || (pf & PFLAG_NECRO_MINION) != 0 {
            pet.effects2 |= EFF2_PALE_UD;
        }
        if owner.is_pale_chief() && (is_lich || (pf & PFLAG_NECRO_MINION) != 0) {
            pet.effects2 |= EFF2_PALE_EXCLUSIVE_CHAMP;
        }
        if (pf & PFLAG_UNDYING_FLESH) != 0 {
            pet.recv_tot *= 0.9;
        }
        if (pf & PFLAG_UNLIFE) != 0 {
            pet.perks |= PERK_PALE_UNLIFE;
        }
        if (pf & PFLAG_PLAGUE) != 0 {
            pet.perks |= PERK_PALE_PLAGUE;
        }
        if (pf & PFLAG_ROT_STENCH) != 0 {
            pet.perks |= PERK_PALE_ROT_STENCH;
        }
        if (pf & PFLAG_SOUL_SIPHON) != 0 {
            pet.perks |= PERK_PALE_SOUL_SIPHON;
            pet.soul.endless_siphon = true;
        }
        if (pf & PFLAG_NECRO_REGEN) != 0 {
            pet.perks2 |= PERK2_NECRO_REGEN;
        }
        // #124: Undead beasts inheriting living dog/wolf/hyena/ghoul bases use fatigue in BB and cannot be disarmed.
        if matches!(
            prof.kind,
            PetTemplateKind::UndeadWardog
                | PetTemplateKind::UndeadWarhound
                | PetTemplateKind::UndeadBeastFast
                | PetTemplateKind::UndeadGhoul
        ) {
            pet.undead_fatigue_rule = 1;
            pet.flags |= FL_IMM_DISARM;
        }
        // V2.9 (f607fc2): Pale coffin Barrow Guard / Medium Skeleton / Lich King use fatigue (rec >= 15); they carry weapons so NO FL_IMM_DISARM.
        let is_pale_side = owner.is_pale_chief()
            || owner.is_pale_necro_handler()
            || b.oath > 0
            || (0..b.n_actors).any(|k| {
                b.actors[k].side == owner.side
                    && (b.actors[k].is_pale_chief()
                        || b.actors[k].is_pale_perm_undead()
                        || b.actors[k].is_pale_ghost())
            });
        if is_lich
            || (prof.pflags2 & PFLAG2_USES_FATIGUE) != 0
            || (matches!(
                prof.kind,
                PetTemplateKind::UndeadLichGuard
                    | PetTemplateKind::UndeadSkeletonLight
                    | PetTemplateKind::UndeadSkeletonMedium
            ) && is_pale_side)
        {
            pet.undead_fatigue_rule = 1;
        }
    } else {
        pet.morale = if (pf & PFLAG_CONFIDENT) != 0 {
            MORALE_CONFIDENT
        } else {
            MORALE_STEADY
        };
        if b.map.is_night {
            pet.effects |= EFF_SPECIAL_NIGHT;
            pet.vision = (pet.vision - 2).max(2);
        }
    }

    pet.hp_max = prof.hp_max.max(1);
    pet.hp = prof.hp.clamp(1, pet.hp_max);
    // Gen 91 Block 0: Swallowed soul traits (Unhold 10% turn-start heal, Schrat 0.75x ranged dmg taken) & Tier-2 Jade Shell.
    if (prof.pflags2 & PFLAG2_TROLL_REGEN10) != 0 {
        pet.minion_hp_regen = ((pet.hp_max as f32 * 0.10).floor() as i32).clamp(1, 255) as u8;
    }
    if (prof.pflags2 & PFLAG2_SCHRAT_RANGED75) != 0 {
        pet.recv_ranged *= 0.75;
    }
    if (prof.pflags2 & PFLAG2_JADE_SHELL) != 0 {
        pet.effects2 |= EFF2_PALE_JADE_SHELL;
    }
    pet.body_arm_max = prof.body_arm.max(0);
    pet.body_arm = pet.body_arm_max;
    pet.head_arm_max = prof.head_arm.max(0);
    pet.head_arm = pet.head_arm_max;
    pet.ap_max = i16::from(prof.ap_max.clamp(4, 20));
    pet.ap = pet.ap_max;
    pet.fat_max = prof.fat_max.clamp(40, 600);
    pet.base_stamina = pet.fat_max;
    let rec_def = prof.kind.default_fat_rec();
    pet.fat_rec = i16::from(if prof.fat_rec > 0 { prof.fat_rec } else { rec_def }.clamp(5, 60));
    if pet.undead_fatigue_rule == 1
        && (is_lich
            || (prof.pflags2 & PFLAG2_USES_FATIGUE) != 0
            || matches!(
                prof.kind,
                PetTemplateKind::UndeadLichGuard
                    | PetTemplateKind::UndeadSkeletonLight
                    | PetTemplateKind::UndeadSkeletonMedium
            ))
    {
        pet.fat_rec = pet.fat_rec.max(15);
    }
    pet.msk = prof.msk.clamp(20, 150);
    pet.rsk = prof.rsk.clamp(0, 150);
    pet.mdef = prof.mdef.clamp(-20, 120);
    pet.rdef = prof.rdef.clamp(-20, 999);
    pet.base_mdef = pet.mdef;
    pet.base_rdef = pet.rdef;
    pet.r1_msk_unbaked = pet.msk as f32;
    pet.r1_rsk_unbaked = pet.rsk as f32;
    pet.r1_mdef_unbaked = pet.mdef as f32;
    pet.r1_rdef_unbaked = pet.rdef as f32;
    pet.init = prof.init.clamp(10, 300);
    pet.base_init = pet.init;
    pet.set_init_base(pet.init as f32);
    pet.brav = prof.brav.clamp(10, 300);
    pet.dmg_min = prof.dmg_min.max(5);
    pet.dmg_max = prof.dmg_max.max(pet.dmg_min);
    pet.pri_ap = prof.pri_ap.clamp(2, 9);
    pet.pri_fat = prof.pri_fat.clamp(0, 40);

    if prof.sh_mdef > 0 {
        let sm = i16::from(prof.sh_mdef);
        pet.flags |= FL_HAS_SHIELD;
        pet.sh_cond = if is_lich { 60 } else { 32 };
        pet.sh_mdef = sm;
        pet.sh_rdef = sm;
        pet.r1_sh_mdef = sm;
        pet.r1_sh_rdef = sm;
        pet.r1_mdef_unbaked += sm as f32;
        pet.r1_rdef_unbaked += sm as f32;
        pet.skills |= SK_SHIELDWALL;
    }

    if is_ranged {
        pet.flags |= FL_IS_RANGED | FL_IS_BOW;
        pet.skills |= SK_PRIMARY_RANGED | SK_PRIMARY_MELEE;
        pet.pri_min_r = 2;
        pet.pri_max_r = prof.pri_max_r.clamp(4, 9);
        pet.ideal_range = pet.pri_max_r;
        pet.ammo = 10;
        pet.ammo_max = 10;
        if (pf & PFLAG_GOBLIN) != 0 {
            pet.perks2 |= PERK2_GOBLIN_POISONER;
        }
    } else {
        pet.skills |= SK_PRIMARY_MELEE;
        pet.pri_min_r = 1;
        pet.pri_max_r = prof.pri_max_r.clamp(1, 2);
        pet.ideal_range = pet.pri_max_r;
        if pet.pri_max_r == 2 {
            pet.flags |= FL_HAS_POLEARM_WEP;
        }
    }

    match prof.kind {
        PetTemplateKind::Wardog
        | PetTemplateKind::ArmoredWardog
        | PetTemplateKind::HeavyWardog
        | PetTemplateKind::UndeadWardog => {
            pet.arm_mult = 0.40;
            pet.dir_mult = 0.10;
        }
        PetTemplateKind::Warhound
        | PetTemplateKind::ArmoredWarhound
        | PetTemplateKind::HeavyWarhound
        | PetTemplateKind::UndeadWarhound => {
            pet.arm_mult = 0.40;
            pet.dir_mult = 0.15;
        }
        _ if is_lich => {
            pet.arm_mult = 1.15;
            pet.dir_mult = 0.35;
        }
        _ if is_undead => {
            pet.arm_mult = 0.90;
            pet.dir_mult = 0.25;
        }
        _ => {
            pet.arm_mult = 0.60;
            pet.dir_mult = 0.25;
        }
    }
    pet.init_default_blunt_inj_avail();
    pet.init_default_cut_inj_avail();
    pet.hydrate_default_skill_slots();

    b.actors[nu] = pet;
    b.occ_actor[dest_tile as usize] = nu as i16;
    b.push_tq(nu as u16);
    b.n_actors += 1;
    b.refresh_dynamic_auras();
    true
}

/// Unleash allied living or undead pet on adjacent empty tile using concrete `slot_opt` when present.
pub fn execute_unleash_pet_slot_rs(
    b: &mut FlatBattleState,
    uid: usize,
    dest_tile: i16,
    slot_opt: Option<usize>,
) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() || b.n_actors >= MAX_ACTORS {
        return false;
    }
    let a = b.actors[uid];
    if a.is_airborne() {
        return false;
    }
    let can_pet = (a.flags2 & FL2_HAS_UNLEASH_PET) != 0
        || (a.is_chief() && (a.skills & SK_UNLEASH_LICH) != 0 && b.lich_deployed == 0);
    if !can_pet || dest_tile < 0 || (dest_tile as usize) >= b.map.n_tiles {
        return false;
    }
    if b.occ_actor[dest_tile as usize] >= 0 || b.map.static_blocked[dest_tile as usize] != 0 {
        return false;
    }
    if b.map.tile_dist(a.tile, dest_tile) != 1 || (b.map.levels[a.tile as usize] - b.map.levels[dest_tile as usize]).abs() > 1 {
        return false;
    }
    let (ap_c, fat_c) = match slot_opt {
        Some(si) if si < (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS) => a.slot_ap_fat_by_idx(si),
        _ => a.slot_ap_fat(SSID_UNLEASH_PET, 3, 0),
    };
    if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
        return false;
    }
    if !spawn_pet_from_profile(b, uid, dest_tile) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    b.actors[uid].spend_skill_fat(fat_c);
    b.actors[uid].used_skill = 1;
    b.actors[uid].flags2 &= !FL2_HAS_UNLEASH_PET;
    b.actors[uid].skills &= !SK_UNLEASH_LICH;
    for si in 0..(b.actors[uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
        if b.actors[uid].skill_slots[si].ssid == SSID_UNLEASH_PET {
            b.actors[uid].skill_slots[si].flags &= !SSLOT_FL_USABLE;
        }
    }
    on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
    true
}

/// Unleash allied living or undead pet on adjacent empty tile (`3 AP, 0/15 Fat, r=1`).
pub fn execute_unleash_pet_rs(b: &mut FlatBattleState, uid: usize, dest_tile: i16) -> bool {
    execute_unleash_pet_slot_rs(b, uid, dest_tile, None)
}

/// Gen 88 (#37): Reforged `actives.rf_cover_ally` — bidirectional binding, provider -15 four-stat penalty,
/// ally +5000 initiative & immediate `move_under_cover_ready = 1`.
pub fn execute_cover_ally_rs(b: &mut FlatBattleState, uid: usize, au: usize) -> bool {
    if uid >= b.n_actors || au >= b.n_actors || uid == au || !b.actors[uid].alive_on_map() || !b.actors[au].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let al = b.actors[au];
    if (a.skills & SK_COVER_ALLY) == 0
        || a.is_airborne()
        || al.is_airborne()
        || al.side != a.side
        || !a.has_shield()
        || a.is_rooted()
        || al.is_rooted()
        || al.is_stunned() || a.is_stunned()
        || a.effects2 & EFF2_COVERING_ALLY != 0 || al.effects2 & EFF2_COVERING_ALLY != 0
        || al.effects & EFF_COVERED_BY_ALLY != 0
        || !b.is_root_skill_target_ok(uid,a.find_skill_slot_idx(SSID_COVER_ALLY),SSID_COVER_ALLY,au)
        || a.is_live_slot_root_unusable(SSID_COVER_ALLY)
    {
        return false;
    }
    let (cov_ap, cov_fat) = a.slot_ap_fat(SSID_COVER_ALLY, 4, 20);
    if b.map.tile_dist(a.tile, al.tile) != 1
        || (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() > 1
        || a.ap < cov_ap
        || !a.can_afford_skill_fat(cov_fat)
    {
        return false;
    }
    b.actors[uid].ap -= cov_ap;
    b.actors[uid].spend_skill_fat(cov_fat);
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
