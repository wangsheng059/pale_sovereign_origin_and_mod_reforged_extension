//! Battle storage, turn order, positional effects and public belief sampling.

use super::lance::LanceRules;
use super::mount::MountBreed;
use super::flags::*;
use super::soul::{SOUL_BANSHEE, SOUL_CLERIC, SOUL_TOTEM};
use super::talents::Talent;
use super::skills::{SSID_HOLD_STEADY, SSID_RF_BLITZKRIEG, SSID_RF_ONSLAUGHT, SSLOT_FL_USABLE};
use super::map::{FastRng, FlatMap};
use super::actor::FlatActor;
use super::stats::apply_pos_mult_f32;
use super::{MAX_ACTORS, MAX_SKILL_SLOTS, MAX_TILES, MAX_TQ};
use std::sync::Arc;

/// `M.Battle.*Rounds`: actors (one bit each) that already used these up this round.
#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub struct CavalryRound {
    /// Thrust at a charging rider.
    pub braced: u64,
    /// Suffered a rear charge.
    pub pincered: u64,
    /// Shaken by iron hooves.
    pub shaken: u64,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct CorpseGearInfo {
    pub sh_mdef: i8,
    pub sh_rdef: i8,
    pub sh_cond: i16,
    pub dmg_min: i16,
    pub dmg_max: i16,
    pub pri_ap: i8,
    pub max_r: i8,
    /// Bit 0=2H, 1=Flail, 2=Sword, 3=Hammer, 4=Mace, 5=Cleaver, 6=Spear, 7=Axe.
    pub wep_flags: u8,
    pub stam_pen: i16,
}

/// Keep only initialized actors in the hot clone path. Dead actors retain their
/// indices and full gear. Spare capacity is never read or copied between branches.
#[derive(Default, PartialEq)]
pub struct ActorRoster(Vec<FlatActor>);

impl Clone for ActorRoster {
    fn clone(&self) -> Self {
        Self(self.0.clone())
    }

    fn clone_from(&mut self, source: &Self) {
        self.0.clone_from(&source.0);
    }
}

impl ActorRoster {
    #[cold]
    fn grow(&mut self, index: usize) {
        assert!(index < MAX_ACTORS);
        self.0.resize(index + 1, FlatActor::default());
    }
}

impl std::ops::Deref for ActorRoster {
    type Target = [FlatActor];
    fn deref(&self) -> &Self::Target { &self.0 }
}

impl std::ops::DerefMut for ActorRoster {
    fn deref_mut(&mut self) -> &mut Self::Target { &mut self.0 }
}

impl std::ops::Index<usize> for ActorRoster {
    type Output = FlatActor;
    #[inline]
    fn index(&self, i: usize) -> &FlatActor { &self.0[i] }
}

impl std::ops::IndexMut<usize> for ActorRoster {
    #[inline]
    fn index_mut(&mut self, i: usize) -> &mut FlatActor {
        if i >= self.0.len() { self.grow(i); }
        &mut self.0[i]
    }
}

macro_rules! roster_range {
    ($ty:ty) => {
        impl std::ops::Index<$ty> for ActorRoster {
            type Output = [FlatActor];
            fn index(&self, range: $ty) -> &[FlatActor] { &self.0[range] }
        }
        impl std::ops::IndexMut<$ty> for ActorRoster {
            fn index_mut(&mut self, range: $ty) -> &mut [FlatActor] { &mut self.0[range] }
        }
    };
}
roster_range!(std::ops::RangeTo<usize>);
roster_range!(std::ops::Range<usize>);
roster_range!(std::ops::RangeInclusive<usize>);

#[derive(Clone, PartialEq)]
pub struct FlatBattleState {
    pub map: Arc<FlatMap>,
    pub actors: ActorRoster,
    pub n_actors: usize,
    pub init_actor_count: usize,
    pub occ_actor: [i16; MAX_TILES],
    pub corpse_tile: [u8; MAX_TILES],      // bit0=usable, bit1=isGuard, bit2=isPaleShot, bit3=isSoulbound
    pub corpse_max_hp: [i16; MAX_TILES],
    pub corpse_armor: [i16; MAX_TILES],
    // Per-corpse raise-plan metadata from live client: sparse `(tile, flags, hp_max, ap_max)`.
    // Empty in non-Necro battles -> zero fast_clone copy cost & auto-growing without truncation.
    pub has_uc_dread: bool,
    // Sparse public tile effects. Infection keys are (tile, owner uid); -1 means hidden owner.
    pub uc_infections: Vec<(i16, i16)>,
    // Tile, remaining rounds, exempt faction (-1 for none).
    pub miasma: Vec<(i16, u8, i16)>,
    pub field: super::frontier::FrontField,
    pub corpse_raise_meta: Vec<(i16, u8, i16, u8)>,
    pub corpse_gear_meta: Vec<(i16, CorpseGearInfo)>,
    // Head remaining, body remaining, head max, body max. -1 indicates a legacy aggregate.
    // Only occupied landing tiles need a queue. Most battles allocate nothing.
    pub queued_shots: Vec<(i16, u8)>,
    pub corpse_armor_parts: [[i16; 4]; MAX_TILES],
    pub turn_queue: [u16; MAX_TQ],
    pub tq_head: usize,
    pub tq_tail: usize,
    pub round: u16,
    pub cavalry_round: CavalryRound,
    pub lance_rules: LanceRules,
    pub oath: u8,
    pub gen82_living_tactics: bool,
    pub g83_tac_mask: u8,
    pub skel_free: u8,
    pub zombie_free: u8,
    pub corpse_pool: u8,
    pub extra_summons: u8,
    pub smart_mentor: Option<bool>,
    pub auto_equipped_net: Option<bool>,
    pub cshot_rem: u8,
    /// The anatomist's first corpse shot of the battle costs no embalmed corpse.
    pub cshot_free: bool,
    pub lich_deployed: u8,
    pub rng: FastRng,
    pub p_dmg: i32,
    pub e_dmg: i32,
    pub p_kills: i16,
    pub e_kills: i16,
    pub soul_chain_marked_uid: i16,
    pub soul_bind_used: u8,
    pub hold_steady_used: [u8; 2],
    // Compact scheduled undead self-resurrection queue: (due_round, tile, orig_uid, flags: bit0=decap)
    pub self_res: [(u16, i16, i16, u8); 16],
    pub n_self_res: u8,
    // Gen 82 Squad Focus Blackboard: up to 2 public focus targets per side (`focus_targets[side]` targets `1 - side`)
    pub focus_targets: [[i16; 2]; 2],
    // Gen 83: Explicit active actor UID (`-1` when between turns), partial FoW queue marker, and mirror battle tag
    pub active_uid: i16,
    pub tq_partial: bool,
    pub is_mirror: bool,
    pub legacy_g82: bool,
    // Gen 84: PvE asymmetric utility toggle (`is_mirror` always overrides to pure Q_sym), ablation cand cap, and same-round squad coherence blackboard
    pub use_u_pve: bool,
    pub max_cands_override: u8,
    pub squad_focus_uid: i16,
    pub squad_line_anchor: i8,
    /// `S.Battle.CompanyContact`: the lines have met, and the company's undead leave the formation.
    pub company_contact: bool,
    /// Enemies the battle began with, 0 if unknown.
    pub enemies_at_start: u16,
    pub critical_budget_ms: u16,
    pub recent_kill_tile: i16,
    // Gen 88 Stage 1: Fire ground tiles, team-wide 1/battle trackers, Pale resource gates & per-skill dedup seq
    pub fire_tile_turns: [u8; MAX_TILES],
    pub blitzkrieg_used: [u8; 2],
    pub onslaught_used: [u8; 2],
    pub soul_chain_avail: u8,
    pub soul_chain_thr: u8,
    pub soul_bind_avail: u8,
    pub skill_exec_seq: u32,
    // Gen 88 (#31): Deferred Pale Death Burst FIFO queue: (dead_uid, tile, dead_side, flags, will, c_hp, c_arm)
    pub pending_death_bursts: [(u16, i16, u8, u8, i16, i16, i16); 8],
    pub n_pending_death_bursts: u8,
    pub death_burst_defer_depth: u8,
    // Gen 88 Round 5.2: Live root per-skill/target legality masks from client `"skTgtOk"` (enforced only at unmutated root state).
    pub live_has_sk_tgt_ok: bool,
    pub live_root_uid: u16,
    pub live_root_orig_tile: i16,
    pub live_bag_disarm: Option<u64>,
    // Charge, spectral charge and beast charge are stored outside normal slots.
    // None means no observation. Some(0) is an authoritative empty menu.
    pub(crate) live_charge_targets: [Option<u64>; 3],
    pub(crate) live_tame: Option<super::TameOffer>,
    pub live_root_orig_ap: i16,
    pub live_root_orig_fat: i16,
    pub live_root_orig_us: u8,
    pub live_root_slot_tgt_mask: [u64; MAX_SKILL_SLOTS],
    pub live_root_slot_has_mask: u32,
    pub live_root_ssid_tgt_masks: [(u8, u64); 24],
    pub n_live_root_ssid_tgt_masks: u8,
    pub live_root_ssid_ambig_mask: u32, // Bit k set when live_root_ssid_tgt_masks[k] was hit by >1 distinct skill IDs
    // Gen 88 Stage 2: Deterministic expected-damage prior afterstate flag (ONLY active inside `compute_afterstate_rs(..., true)`).
    pub expected_afterstate_mode: bool,
    // Gen 88 Scheme A: Same-turn vacated tiles for root actor (`turnPrevTiles` -> forbids A->B->A pure-move bounce).
    pub turn_prev_tiles: [i16; 4],
    pub n_turn_prev_tiles: u8,
    // Round 7: Optional root-only per-skill legal tile lists from client `"skTileOk"` (Arc-shared, zero clone alloc).
    pub live_root_tile_ok: Option<Arc<Vec<(u8, Vec<i16>)>>>,
    // Gen 92 Step 0.2: Optional root-only exact C++ post-move ranged LOS masks (`"stepRngLos"`, Arc-shared, zero clone alloc).
    pub live_root_step_rng_los: Option<Arc<Vec<(i16, u64)>>>,
    // Gen 89 Block 0 (#124): Optional corpse spawn species kind (`CORPSE_SPAWN_*`).
    pub corpse_spawn_kind: [u8; MAX_TILES],
    // Gen 91 Block 0: Tactical camp-assault / ambush flags (backward-compatible default false).
    pub is_camp: bool,
    pub is_ambush: bool,
    pub graves: super::Graves,
}

impl FlatBattleState {
    /// A wait can leave AP, fatigue and location unchanged while other actors
    /// move. Root-only target lists cannot cross that activation boundary.
    #[inline]
    pub(crate) fn expire_live_targets(&mut self) {
        self.live_has_sk_tgt_ok = false;
        self.live_root_tile_ok = None;
        self.live_root_step_rng_los = None;
        self.live_bag_disarm = None;
        self.live_charge_targets = [None; 3];
    }

    #[inline]
    pub(crate) fn live_charge_allowed(&self, uid: usize, target: usize, spectral: bool) -> bool {
        if !self.live_has_sk_tgt_ok || uid != self.live_root_uid as usize { return true; }
        let a = &self.actors[uid];
        let kind = if spectral { 1 } else if a.is_solo_flyer() { 2 } else { 0 };
        let Some(mask) = self.live_charge_targets[kind] else { return true };
        if a.tile != self.live_root_orig_tile || a.ap != self.live_root_orig_ap
            || a.fat != self.live_root_orig_fat || a.used_skill != self.live_root_orig_us
            || a.sim_swapped_in_turn != 0 || a.quick_hands_spent != a.live_qhs_at_root {
            return true;
        }
        target < 64 && mask & (1u64 << target) != 0
    }

    pub(crate) fn can_graft_to(&self, uid: usize, ti: usize) -> bool {
        if ti >= self.n_actors || uid == ti { return false; }
        let t = &self.actors[ti];
        let owned = t.master_uid == uid as i16
            || (t.master_uid < 0 && !t.elem.enabled() && !t.is_summon());
        owned && t.alive_on_map() && t.side == self.actors[uid].side && t.is_undead()
            && t.effects & (EFF_GRAFT_BONE | EFF_GRAFT_TENDON) != (EFF_GRAFT_BONE | EFF_GRAFT_TENDON)
    }

    pub(crate) fn holds_possession(&self, uid: usize) -> bool {
        self.actors[..self.n_actors].iter().any(|t| t.possessor == uid as i16 && t.alive_on_map()
            && (t.possessed_turns > 0 || t.effects & EFF_POSSESSED != 0))
    }

    pub fn may_chain_soul(&self, target: &FlatActor) -> bool {
        // Current rules have no HP gate. Preserve an explicit old threshold
        // when replaying a historical snapshot, including the 30/50% presets.
        (target.flags2 & FL2_SOUL_COLLECTIBLE) != 0
            && (self.soul_chain_thr == 0 || self.soul_chain_thr >= 100
                || i32::from(target.hp) * 100 <= i32::from(target.hp_max.max(1)) * i32::from(self.soul_chain_thr))
    }

    // An empty live set is authoritative. A missing set is a legacy payload.
    pub fn bag_disarm_target_ok(&self, uid: usize, target: usize) -> bool {
        let Some(mask) = self.live_bag_disarm else { return true; };
        if uid != self.live_root_uid as usize { return true; }
        let a = &self.actors[uid];
        if !a.has_live_step_quote() || a.ap != self.live_root_orig_ap || a.fat != self.live_root_orig_fat
            || a.used_skill != self.live_root_orig_us || a.sim_swapped_in_turn != 0
            || a.quick_hands_spent != a.live_qhs_at_root { return true; }
        target < 64 && mask & (1u64 << target) != 0
    }

    pub fn place_shot(&mut self, tile: usize) {
        if self.corpse_tile[tile] != 0 {
            if let Some((_, n)) = self.queued_shots.iter_mut().find(|(t, _)| *t == tile as i16) {
                *n = n.saturating_add(1);
            } else {
                self.queued_shots.push((tile as i16, 1));
            }
            return;
        }
        self.corpse_tile[tile] = CORPSE_PRESENT | CORPSE_PALE_SHOT;
        self.corpse_max_hp[tile] = 100;
        self.corpse_armor[tile] = 0;
        self.set_corpse_raise_info(tile, CORPSE_RFLAG_KNOWN, 100, 6);
        self.corpse_armor_parts[tile] = [0; 4];
    }

    #[inline]
    pub fn corpse_raise_info(&self, tile: usize) -> (u8, i16, u8) {
        let ti = tile as i16;
        for &(t, fl, hp, ap) in &self.corpse_raise_meta {
            if t == ti {
                return (fl, hp, ap);
            }
        }
        (0, 0, 0)
    }

    #[inline]
    pub fn set_corpse_raise_info(&mut self, tile: usize, flags: u8, hp_max: i16, ap_max: u8) {
        let ti = tile as i16;
        if let Some(entry) = self.corpse_raise_meta.iter_mut().find(|e| e.0 == ti) {
            entry.1 = flags;
            entry.2 = hp_max;
            entry.3 = ap_max;
        } else {
            self.corpse_raise_meta.push((ti, flags, hp_max, ap_max));
        }
    }

    #[inline]
    pub fn clear_corpse_raise_info(&mut self, tile: usize) {
        let ti = tile as i16;
        if let Some(i) = self.corpse_raise_meta.iter().position(|e| e.0 == ti) {
            self.corpse_raise_meta.swap_remove(i);
        }
    }

    #[inline]
    pub fn corpse_gear_info(&self, tile: usize) -> Option<CorpseGearInfo> {
        let ti = tile as i16;
        for &(t, g) in &self.corpse_gear_meta {
            if t == ti {
                return Some(g);
            }
        }
        None
    }

    #[inline]
    pub fn set_corpse_gear_info(&mut self, tile: usize, gear: CorpseGearInfo) {
        let ti = tile as i16;
        if let Some(entry) = self.corpse_gear_meta.iter_mut().find(|e| e.0 == ti) {
            entry.1 = gear;
        } else {
            self.corpse_gear_meta.push((ti, gear));
        }
    }

    #[inline]
    pub fn clear_corpse_gear_info(&mut self, tile: usize) {
        let ti = tile as i16;
        if let Some(i) = self.corpse_gear_meta.iter().position(|e| e.0 == ti) {
            self.corpse_gear_meta.swap_remove(i);
        }
    }

    #[inline]
    pub fn corpse_spawn_kind(&self, tile_u: usize) -> u8 {
        if tile_u < MAX_TILES {
            self.corpse_spawn_kind[tile_u]
        } else {
            CORPSE_SPAWN_DEFAULT
        }
    }

    pub fn consume_corpse(&mut self, tile: usize) {
        if !self.field.guards.is_empty() { self.field.guards.retain(|&t| t as usize !=tile); }
        self.corpse_tile[tile] = 0;
        self.corpse_max_hp[tile] = 0;
        self.corpse_armor[tile] = 0;
        self.corpse_spawn_kind[tile] = CORPSE_SPAWN_DEFAULT;
        self.clear_corpse_raise_info(tile);
        self.clear_corpse_gear_info(tile);
        self.corpse_armor_parts[tile] = [-1; 4];
        if let Some(i) = self.queued_shots.iter().position(|(t, _)| *t == tile as i16) {
            self.queued_shots[i].1 -= 1;
            if self.queued_shots[i].1 == 0 {
                self.queued_shots.swap_remove(i);
            }
            self.place_shot(tile);
        }
    }

    pub fn wight_adjacent_allies(&self, uid: usize) -> u8 {
        let actor = &self.actors[uid];
        if actor.pale.followers & FOLLOWER_WIGHT == 0 || actor.tile < 0 {
            return 0;
        }
        self.map.neighbors[actor.tile as usize].iter().copied().filter(|&tile| {
            if tile < 0 || self.occ_actor[tile as usize] < 0 { return false; }
            let ally = &self.actors[self.occ_actor[tile as usize] as usize];
            ally.alive() && ally.side == actor.side && ally.is_undead()
        }).take(3).count() as u8
    }

    pub(super) fn capture_wight_adjacency(&mut self) {
        for uid in 0..self.n_actors {
            self.actors[uid].pale.wight_adjacency_at_capture = self.wight_adjacent_allies(uid);
        }
    }

    /// `perk.pale_ud_soul_fear`: shaken enemies within 3 tiles, at most 4 (+8% damage and +2 melee defense each).
    pub fn soul_fear_count(&self, uid: usize) -> u8 {
        let a = &self.actors[uid];
        if a.pale.traits & GHOST_SOUL_FEAR == 0 {
            return 0;
        }
        self.actors[..self.n_actors].iter()
            .filter(|t| t.alive() && t.side != a.side && t.morale != MORALE_IGNORE && t.morale < MORALE_STEADY
                && self.map.tile_dist(a.tile, t.tile) <= 3)
            .take(4).count() as u8
    }

    /// Live values already include the current soul fear bonus, which combat applies on its own.
    pub(super) fn unbake_soul_fear(&mut self, damage: bool) {
        for uid in 0..self.n_actors {
            let count = self.soul_fear_count(uid);
            if count > 0 {
                let a = &mut self.actors[uid];
                if damage {
                    a.dmg_tot_mult /= 1.0 + 0.08 * f32::from(count);
                }
                a.add_flat_defense(-2 * i16::from(count), 0);
            }
        }
    }

    // ---- Round 14 (#149-#153, #162-#163): Dynamic aura refresh & shared Pale/Crusader combat queries ----

    /// Recompute and apply dynamic positional auras strictly from current living on-map positions:
    /// - `#149` Scourge Formation (`+2 RSk` range 2 for archers, `+2 MSk/+2 MDef` range 1 for melee; excludes self)
    /// - `#150` Jade Leader base aura (`+4 MSk/+4 RSk/+3 MDef` range 2, non-stacking, excludes self, `isPalePermUd` only)
    /// - `#150` `EFF2_PALE_DOOM_MARK` snapshot sync (`jLead == 3` range 3 + one of the 4 doom debuffs)
    /// - `#163` Radiant Scepter aura (`+6 Bravery` range 4, non-stacking, includes self)
    ///
    /// Two-pass delta update guarantees order-independence and exact idempotency (zero double-baking).
    pub fn refresh_dynamic_auras(&mut self) {
        self.refresh_holy_presence();
        self.refresh_formation_and_leaders();
        self.refresh_davkul_resonance();
        self.refresh_received_auras();
        self.refresh_dead_command();
        self.refresh_postures();
        crate::combat::frontier::refresh(self);
    }

    fn refresh_formation_and_leaders(&mut self) {
        // Rebuild these masks on every refresh, including after a death, summon or side change.
        // A unit that left the board can still need a previously applied bonus removed.
        const { assert!(MAX_ACTORS <= u64::BITS as usize) };
        let n = self.n_actors.min(MAX_ACTORS);
        let (mut undead, mut leaders, mut scepters) = (0u64, 0u64, 0u64);
        let mut side_has_chief = [false; 2];
        let mut has_formation = false;
        let mut applied = false;
        for (i, a) in self.actors[..n].iter().enumerate() {
            applied |= a.sf_applied_n != 0 || a.jade_aura_applied || a.rad_scep_aura_applied
                || a.effects2 & EFF2_PALE_DOOM_MARK != 0;
            if a.is_pale_chief() {
                side_has_chief[a.side.min(1) as usize] = true;
            }
            if !a.alive_on_map() {
                continue;
            }
            has_formation |= a.effects2 & EFF2_SCOURGE_FORM_ELIG != 0;
            let bit = 1u64 << i;
            if a.is_pale_undead_actor() { undead |= bit; }
            if a.jade_leader_type > 0 { leaders |= bit; }
            if a.effects2 & EFF2_CRUS_RADIANT_SCEPTER != 0 { scepters |= bit; }
        }
        if !applied && leaders == 0 && scepters == 0 && (!has_formation || undead == 0) {
            return;
        }
        if side_has_chief == [false, false] {
            side_has_chief = [true, true];
        }
        let mut new_sf_n = [0u8; MAX_ACTORS];
        let mut new_jade = [false; MAX_ACTORS];
        let mut new_rad = [false; MAX_ACTORS];
        let mut new_doom = [false; MAX_ACTORS];

        for uid in 0..n {
            let a = &self.actors[uid];
            if !a.alive_on_map() {
                continue;
            }
            let sf_elig = (a.effects2 & EFF2_SCOURGE_FORM_ELIG) != 0;
            let sf_arch = (a.effects2 & EFF2_SCOURGE_FORM_ARCHER) != 0;
            let sf_dist = if sf_arch { 2 } else { 1 };
            let perm_ud = a.is_pale_perm_undead();
            let has_doom_debuff = a.doom_mark_turns > 0
                || a.weaken_turns > 0
                || a.corpse_poison_turns > 0
                || (a.effects2 & EFF2_PALE_CORPSE_POISON) != 0
                || a.curse_turns > 0
                || (a.effects & EFF_CURSED) != 0;
            let opp_side = 1 - a.side.min(1);
            let check_doom = has_doom_debuff && side_has_chief[opp_side as usize];

            let mut cnt_sf = 0u8;
            let mut has_j = false;
            let mut has_r = false;
            let mut has_d = false;
            let mut sources = scepters;
            if sf_elig { sources |= undead; }
            if perm_ud || check_doom { sources |= leaders; }
            while sources != 0 {
                let j = sources.trailing_zeros() as usize;
                sources &= sources - 1;
                let oa = &self.actors[j];
                let d = self.map.tile_dist(a.tile, oa.tile);
                if oa.side == a.side {
                    if !has_r && (oa.effects2 & EFF2_CRUS_RADIANT_SCEPTER) != 0 && d <= 4 {
                        has_r = true;
                    }
                    if j != uid {
                        if sf_elig && oa.is_pale_undead_actor() && d <= sf_dist {
                            cnt_sf = cnt_sf.saturating_add(1);
                        }
                        if perm_ud && !has_j && oa.jade_leader_type > 0 && d <= 2 {
                            has_j = true;
                        }
                    }
                } else if check_doom && !has_d && oa.jade_leader_type == 3 && d <= 3 {
                    has_d = true;
                }
            }
            new_sf_n[uid] = cnt_sf;
            new_jade[uid] = has_j;
            new_rad[uid] = has_r;
            new_doom[uid] = has_d;
        }

        for uid in 0..n {
            let a = &mut self.actors[uid];
            let sf_arch = (a.effects2 & EFF2_SCOURGE_FORM_ARCHER) != 0;
            let dn_sf = new_sf_n[uid] as i32 - a.sf_applied_n as i32;
            if dn_sf != 0 {
                if sf_arch {
                    a.r1_rsk_unbaked += (2 * dn_sf) as f32;
                    a.rsk = (a.rsk as i32 + 2 * dn_sf) as i16;
                } else {
                    a.r1_msk_unbaked += (2 * dn_sf) as f32;
                    a.msk = (a.msk as i32 + 2 * dn_sf) as i16;
                    a.add_flat_defense((2 * dn_sf) as i16, 0);
                }
                a.sf_applied_n = new_sf_n[uid];
            }
            if new_jade[uid] != a.jade_aura_applied {
                let d = if new_jade[uid] { 1i32 } else { -1i32 };
                a.r1_msk_unbaked += (4 * d) as f32;
                a.r1_rsk_unbaked += (4 * d) as f32;
                a.msk = (a.msk as i32 + 4 * d) as i16;
                a.rsk = (a.rsk as i32 + 4 * d) as i16;
                a.add_flat_defense((3 * d) as i16, 0);
                a.jade_aura_applied = new_jade[uid];
            }
            if new_rad[uid] != a.rad_scep_aura_applied {
                let d = if new_rad[uid] { 6i16 } else { -6i16 };
                a.brav = (a.brav + d).clamp(1, 2000);
                a.rad_scep_aura_applied = new_rad[uid];
            }
            if new_doom[uid] {
                a.effects2 |= EFF2_PALE_DOOM_MARK;
            } else {
                a.effects2 &= !EFF2_PALE_DOOM_MARK;
            }
        }
    }

    /// `perk.pale_davkul_abyssal_resonance`: Prophet / High Priest raises non-player living allies within `radius`
    /// (excluding self) to floor `brav >= target_brav` and `mdef >= target_mdef`.
    fn refresh_davkul_resonance(&mut self) {
        let n = self.n_actors.min(MAX_ACTORS);
        if !self.actors[..n].iter().any(|a| a.dav_res_src[0] > 0 || a.dav_res_applied != [0, 0]) {
            return;
        }
        let mut new_dav = [[0i16; 2]; MAX_ACTORS];
        for uid in 0..n {
            let a = &self.actors[uid];
            if !a.alive_on_map() || a.side != 1 || a.is_undead() {
                continue;
            }
            let own_brav = a.brav - a.dav_res_applied[0];
            let own_mdef = (a.r1_mdef_unbaked - f32::from(a.dav_res_applied[1])).round() as i16;
            let (mut best_b, mut best_m) = (0i16, 0i16);
            for j in 0..n {
                if j == uid {
                    continue;
                }
                let src = &self.actors[j];
                if src.alive_on_map() && src.side == a.side && src.dav_res_src[0] > 0
                    && self.map.tile_dist(a.tile, src.tile) <= i32::from(src.dav_res_src[0])
                {
                    best_b = best_b.max(src.dav_res_src[1]);
                    best_m = best_m.max(src.dav_res_src[2]);
                }
            }
            new_dav[uid] = [(best_b - own_brav).max(0), (best_m - own_mdef).max(0)];
        }
        for uid in 0..n {
            let a = &mut self.actors[uid];
            let [db, dm] = [new_dav[uid][0] - a.dav_res_applied[0], new_dav[uid][1] - a.dav_res_applied[1]];
            if db != 0 {
                a.brav = (a.brav + db).clamp(1, 2000);
            }
            if dm != 0 {
                a.r1_mdef_unbaked += f32::from(dm);
                a.mdef += dm;
            }
            a.dav_res_applied = new_dav[uid];
        }
    }

    /// `S.refreshDeadCommand`: undead within 4 tiles of an allied commander get +5 melee skill and +10% damage.
    /// Without a commander on the field the status goes away.
    fn refresh_dead_command(&mut self) {
        let n = self.n_actors.min(MAX_ACTORS);
        let commands = |a: &FlatActor| a.talents.has(Talent::DeadCommand);
        if !self.actors[..n].iter().any(commands) {
            return;
        }
        for uid in 0..n {
            let a = self.actors[uid];
            if !a.alive_on_map() {
                continue;
            }
            let led = a.is_pale_undead_actor() && self.actors[..n].iter()
                .any(|k| commands(k) && k.side == a.side && k.alive_on_map() && self.map.tile_dist(k.tile, a.tile) <= 4);
            if led != (a.effects & EFF_PALE_DEAD_CMD != 0) {
                let a = &mut self.actors[uid];
                a.effects ^= EFF_PALE_DEAD_CMD;
                a.r1_msk_unbaked += if led { 5.0 } else { -5.0 };
                a.msk += if led { 5 } else { -5 };
            }
        }
    }

    /// Auras that act through a receiver effect: crusader T3/T4 and the soul traits #19 and #22.
    /// A side without a visible source keeps what the live properties already contain.
    fn refresh_received_auras(&mut self) {
        let n = self.n_actors.min(MAX_ACTORS);
        let is_source = |a: &FlatActor| {
            a.crusader_t4_aura_radius > 0 || a.crusader_t3_aura_radius > 0 || (a.soul.has(SOUL_CLERIC) || a.soul.has(SOUL_BANSHEE) || a.soul.has(SOUL_TOTEM))
        };
        let totems = self.actors[..n].iter().any(|a| a.soul.has(SOUL_TOTEM));
        if totems {
            for uid in 0..n {
                let t = self.actors[uid];
                self.actors[uid].soul.totem_on = t.alive_on_map() && t.is_undead() && self.actors[..n].iter().any(|a|
                    a.alive_on_map() && a.side == t.side && a.soul.has(SOUL_TOTEM) && self.map.tile_dist(t.tile, a.tile) <= 3);
            }
        }
        if !self.actors[..n].iter().any(is_source) {
            return;
        }
        for uid in 0..n {
            let a = self.actors[uid];
            if !a.alive_on_map() || !(a.crusader_aura_rx || a.soul.cleric_rx || a.soul.banshee_rx) {
                continue;
            }
            let (mut tier, mut cleric, mut banshee) = (0u8, false, false);
            let (mut has_crusader, mut has_cleric, mut has_banshee) = (false, false, false);
            for src in &self.actors[..n] {
                if !is_source(src) {
                    continue;
                }
                let dist = if src.alive_on_map() { self.map.tile_dist(src.tile, a.tile) } else { 99 };
                let reaches = |radius: u8| src.alive_on_map() && radius > 0 && dist <= i32::from(radius);
                if src.side == a.side {
                    has_crusader |= src.crusader_t4_aura_radius > 0 || src.crusader_t3_aura_radius > 0;
                    if reaches(src.crusader_t4_aura_radius) {
                        tier = 4;
                    } else if reaches(src.crusader_t3_aura_radius) {
                        tier = tier.max(3);
                    }
                    if src.soul.has(SOUL_CLERIC) {
                        has_cleric = true;
                        cleric |= dist <= 3 && a.is_crusader_undead_target();
                    }
                } else if src.soul.has(SOUL_BANSHEE) {
                    has_banshee = true;
                    banshee |= dist <= 3;
                }
            }
            let a = &mut self.actors[uid];
            if a.crusader_aura_rx && has_crusader && tier != a.crusader_aura_tier {
                let of = |tier: u8| match tier { 4 => (28i16, 9i16), 3 => (18, 6), _ => (0, 0) };
                let (new, old) = (of(tier), of(a.crusader_aura_tier));
                a.brav = (a.brav + new.0 - old.0).clamp(1, 2000);
                a.add_flat_defense(new.1 - old.1, new.1 - old.1);
                a.crusader_aura_tier = tier;
            }
            if a.soul.cleric_rx && has_cleric && cleric != a.soul.cleric_on {
                let d = if cleric { 5.0 } else { -5.0 };
                a.r1_msk_unbaked += d;
                a.msk += d as i16;
                a.soul.cleric_on = cleric;
            }
            if a.soul.banshee_rx && has_banshee && banshee != a.soul.banshee_on {
                a.brav = (a.brav + if banshee { -10 } else { 10 }).clamp(1, 2000);
                a.soul.banshee_on = banshee;
            }
        }
    }

    /// Sanctum warhorses: enemy undead next to one lose 5 melee skill.
    fn refresh_holy_presence(&mut self) {
        let n = self.n_actors.min(MAX_ACTORS);
        let holds = |a: &FlatActor| a.mount.riding && a.mount.breed == MountBreed::SanctumWarhorse && a.alive_on_map();
        if !self.actors[..n].iter().any(|a| holds(a) || a.mount.holy_presence) {
            return;
        }
        for uid in 0..n {
            let a = &self.actors[uid];
            if !a.alive_on_map() || !a.is_undead() {
                continue;
            }
            let on = self.actors[..n].iter().any(|h| holds(h) && h.side != a.side && self.map.tile_dist(h.tile, a.tile) == 1);
            let a = &mut self.actors[uid];
            if on != a.mount.holy_presence {
                let change = if on { -5 } else { 5 };
                a.msk += change;
                a.r1_msk_unbaked += f32::from(change);
                a.mount.holy_presence = on;
            }
        }
    }

    /// Hands the receiver effect to units summoned after the aura holder last acted.
    pub fn sync_aura_receivers(&mut self, holder: usize) {
        let h = self.actors[holder];
        let crusader = h.crusader_t4_aura_radius > 0 || h.crusader_t3_aura_radius > 0;
        if !h.alive_on_map() || !(crusader || (h.soul.has(SOUL_CLERIC) || h.soul.has(SOUL_BANSHEE) || h.soul.has(SOUL_TOTEM))) {
            return;
        }
        for a in &mut self.actors[..self.n_actors] {
            if !a.alive_on_map() {
                continue;
            }
            let ally = a.side == h.side;
            a.crusader_aura_rx |= crusader && ally;
            a.soul.cleric_rx |= h.soul.has(SOUL_CLERIC) && ally && a.is_crusader_undead_target();
            a.soul.banshee_rx |= h.soul.has(SOUL_BANSHEE) && !ally;
        }
    }

    /// True iff a living on-map Pale Chief exists on `side` (required for `#151` Jade Undying).
    #[inline]
    pub fn has_living_pale_chief_on_map(&self, side: u8) -> bool {
        (0..self.n_actors).any(|k| {
            let a = &self.actors[k];
            a.alive_on_map() && a.side == side && a.is_pale_chief()
        })
    }

    /// Nearby allied living on-map Reflux leader (`jLead == 2`) within `dist <= 2`, excluding `actor_uid`.
    /// Matches `S.nearLeader(_a, 2, 2)` for `BGP.heal` (`#150`).
    #[inline]
    pub fn nearby_reflux_leader_excl_self(&self, actor_uid: usize) -> Option<usize> {
        if actor_uid >= self.n_actors {
            return None;
        }
        let a = &self.actors[actor_uid];
        if !a.alive_on_map() {
            return None;
        }
        for j in 0..self.n_actors {
            if j == actor_uid {
                continue;
            }
            let oa = &self.actors[j];
            if oa.alive_on_map()
                && oa.side == a.side
                && oa.jade_leader_type == 2
                && self.map.tile_dist(a.tile, oa.tile) <= 2
            {
                return Some(j);
            }
        }
        None
    }

    /// Reflux kill leader lookup (`jade_ops.nut:563-577`): prefers a nearby living on-map allied
    /// `jLead == 2` leader (`uid != killer_uid && dist <= 2`), falling back to `killer_uid` when the
    /// killer itself is a `jLead == 2` leader (solo leader kill heals `+12 + +8 = +20` HP).
    #[inline]
    pub fn nearby_reflux_leaders(&self, killer_uid: usize) -> Option<usize> {
        if killer_uid >= self.n_actors {
            return None;
        }
        let k = &self.actors[killer_uid];
        if !k.alive_on_map() || !k.is_pale_undead_actor() {
            return None;
        }
        if let Some(other) = self.nearby_reflux_leader_excl_self(killer_uid) {
            return Some(other);
        }
        if k.jade_leader_type == 2 {
            Some(killer_uid)
        } else {
            None
        }
    }

    /// Exact `jade_ops.nut:651-663` `BGP.heal` Reflux amplification:
    /// `floor(amount * 1.25)` ONLY for `isPalePermUd` targets with a nearby (`dist <= 2`, excl. self) `jLead == 2` leader.
    #[inline]
    pub fn reflux_heal_amount(&self, target_uid: usize, amount: i16) -> i16 {
        if amount > 0
            && target_uid < self.n_actors
            && self.actors[target_uid].is_pale_perm_undead()
            && self.nearby_reflux_leader_excl_self(target_uid).is_some()
        {
            ((amount as f32) * 1.25).floor() as i16
        } else {
            amount
        }
    }

    /// Exact `#150` Doom Guidance multiplier (`pale_doom_mark_effect.nut:25-31`, `jade_ops.nut:507-517`):
    /// returns `1.25` for `actives.bgp_corpse_explosion`, else `1.15` for allied `isPaleUd` attacker
    /// (mutually exclusive), else `1.0`.
    #[inline]
    pub fn doom_guidance_mult(
        &self,
        target_uid: usize,
        attacker_uid: Option<usize>,
        is_corpse_explosion: bool,
    ) -> f32 {
        if target_uid >= self.n_actors {
            return 1.0;
        }
        let t = &self.actors[target_uid];
        if !t.alive_on_map() {
            return 1.0;
        }
        let has_doom_debuff = t.doom_mark_turns > 0
            || t.weaken_turns > 0
            || t.corpse_poison_turns > 0
            || (t.effects2 & EFF2_PALE_CORPSE_POISON) != 0
            || t.curse_turns > 0
            || (t.effects & EFF_CURSED) != 0;
        if !has_doom_debuff {
            return 1.0;
        }
        let opp_side = 1 - t.side.min(1);
        let any_chief = (0..self.n_actors).any(|k| self.actors[k].is_pale_chief());
        if any_chief && !(0..self.n_actors).any(|k| self.actors[k].side == opp_side && self.actors[k].is_pale_chief()) {
            return 1.0;
        }
        let has_doom_leader = (0..self.n_actors).any(|j| {
            let oa = &self.actors[j];
            oa.alive_on_map()
                && oa.side == opp_side
                && oa.jade_leader_type == 3
                && self.map.tile_dist(oa.tile, t.tile) <= 3
        });
        if !has_doom_leader {
            return 1.0;
        }
        if is_corpse_explosion {
            return 1.25;
        }
        if let Some(au) = attacker_uid {
            if au < self.n_actors {
                let atk = &self.actors[au];
                if atk.side == opp_side && atk.is_pale_undead_actor() {
                    return 1.15;
                }
            }
        }
        1.0
    }

    /// Exact `pale_crusader_sanctify_skill.nut:61-77` corpse purification eligibility (`#153`).
    /// Excludes consumed/absent, guard, unconscious, and `PaleSoul` corpses.
    #[inline]
    pub fn can_sanctify_corpse_tile(&self, tile: usize) -> bool {
        if tile >= self.map.n_tiles {
            return false;
        }
        let c = self.corpse_tile[tile];
        if (c & CORPSE_PRESENT) == 0 || (c & CORPSE_GUARD) != 0 {
            return false;
        }
        let (rf, _, _) = self.corpse_raise_info(tile);
        if (rf & CORPSE_RFLAG_PALE_SOUL) != 0 {
            return false;
        }
        if (rf & CORPSE_RFLAG_SANCT_KNOWN) != 0 {
            return (rf & CORPSE_RFLAG_SANCTIFIABLE) != 0;
        }
        true
    }

    /// Purify a single corpse tile if eligible (`#153`), returning `true` iff a corpse was removed.
    #[inline]
    pub fn purify_corpse_tile(&mut self, tile: usize) -> bool {
        if !self.can_sanctify_corpse_tile(tile) {
            return false;
        }
        self.consume_corpse(tile);
        true
    }

    /// Exact `pale_crusader_sanctify_skill.nut:121-140` multi-corpse purification order:
    /// center tile first, then neighbor directions `0..6` up to `2` corpses if `is_high_priest` (else `1`).
    pub fn purify_corpses_for_sanctify(&mut self, center_tile: usize, is_high_priest: bool) -> u8 {
        if center_tile >= self.map.n_tiles {
            return 0;
        }
        let cap = if is_high_priest { 2u8 } else { 1u8 };
        let mut purified = 0u8;
        if self.purify_corpse_tile(center_tile) {
            purified += 1;
        }
        if is_high_priest && purified < cap {
            for d in 0..6 {
                let adj = self.map.neighbors[center_tile][d];
                if adj >= 0 && self.purify_corpse_tile(adj as usize) {
                    purified += 1;
                    if purified >= cap {
                        break;
                    }
                }
            }
        }
        purified
    }

    /// Exact `#162` Judgement Coat ranged bonus (`pale_crusader_judgement_coat.nut:54-82`):
    /// returns `(dmg_tot_mult, dir_add)` = `(1.10, 0.10)` non-stacking vs living target with any of the 10 debuffs,
    /// else `(1.0, 0.0)`.
    #[inline]
    pub fn judgement_coat_ranged_bonus(
        &self,
        attacker_uid: usize,
        target_uid: usize,
        is_ranged_skill: bool,
    ) -> (f32, f32) {
        if !is_ranged_skill || attacker_uid >= self.n_actors || target_uid >= self.n_actors {
            return (1.0, 0.0);
        }
        let atk = &self.actors[attacker_uid];
        let tgt = &self.actors[target_uid];
        if atk.has_judgement_coat() && tgt.is_judgement_coat_target() {
            (1.10, 0.10)
        } else {
            (1.0, 0.0)
        }
    }

    #[inline]
    pub fn tile_is_swamp(&self, tile: i16) -> bool {
        // Water is as hard to cross as a swamp, but nothing sinks into it.
        tile >= 0 && (tile as usize) < self.map.n_tiles && self.map.bad_terrain[tile as usize] == 2
            && !matches!(self.map.tile_types[tile as usize], 8 | 9)
    }

    /// Exact `crusader_config.nut:625-671`: true iff an enemy carrying `effects.pale_crusader_aura_t4`
    /// is alive on map within its effective aura radius of undead actor `uid`.
    #[inline]
    pub fn is_suppressed_by_crusader_t4_aura(&self, uid: usize) -> bool {
        if uid >= self.n_actors {
            return false;
        }
        let a = &self.actors[uid];
        if !a.alive_on_map() || !a.is_undead() {
            return false;
        }
        for j in 0..self.n_actors {
            let src = &self.actors[j];
            if src.crusader_t4_aura_radius > 0
                && src.alive_on_map()
                && src.side != a.side
                && self.map.tile_dist(src.tile, a.tile) <= src.crusader_t4_aura_radius as i32
            {
                return true;
            }
        }
        false
    }

    /// Applies `crusader_config.nut:651,666` (`max(1, round(amount * 0.65))`) to undead HP/armor heals.
    #[inline]
    pub fn apply_crusader_t4_heal_suppression(&self, uid: usize, amount: i16) -> i16 {
        if amount > 0 && self.is_suppressed_by_crusader_t4_aura(uid) {
            ((amount as f32) * 0.65).round().max(1.0) as i16
        } else {
            amount
        }
    }

    /// True iff `tile` is one of the tiles the live root actor already vacated earlier in the SAME turn segment
    /// (zero fog change), preventing A -> B -> A oscillation without affecting deeper rollout turns.
    #[inline]
    pub fn is_root_turn_prev_tile(&self, uid: usize, tile: i16) -> bool {
        if self.n_turn_prev_tiles == 0
            || uid != self.live_root_uid as usize
            || tile < 0
            || uid >= self.n_actors
            || self.actors[uid].tile != self.live_root_orig_tile
        {
            return false;
        }
        let n = (self.n_turn_prev_tiles as usize).min(4);
        self.turn_prev_tiles[..n].contains(&tile)
    }

    #[inline]
    pub fn actor_has_active_swamp_penalty(&self, uid: usize) -> bool {
        let a = &self.actors[uid];
        !a.is_airborne() && (a.pos_buff_state & POS_SWAMP_IMMUNE) == 0 && self.tile_is_swamp(a.tile)
    }

    /// Dynamic `terrain.swamp` (`bad_terrain == 2`) delta multiplier relative to root-serialized stats:
    /// dry->swamp = `0.75`, swamp(baked)->dry = `1.0 / 0.75`, same-state or immune = `1.0`.
    #[inline]
    pub fn actor_swamp_stat_mult(&self, uid: usize) -> f32 {
        let a = &self.actors[uid];
        if (a.pos_buff_state & POS_SWAMP_IMMUNE) != 0 {
            return 1.0;
        }
        let root_baked = (a.pos_buff_state & POS_SWAMP_ROOT_BAKED) != 0;
        let now_swamp = !a.is_airborne() && self.tile_is_swamp(a.tile);
        match (root_baked, now_swamp) {
            (false, true) => 0.75,
            (true, false) => 1.0 / 0.75,
            _ => 1.0,
        }
    }

    /// Exact Reforged 0.9.3 `lone_wolf_effect.nut::isInValidPosition`:
    /// 0 living same-faction allies at distance 1, and <= 1 living same-faction ally at distance 2 (distance >= 3 unlimited).
    #[inline]
    pub fn tile_satisfies_own_lone_wolf(&self, uid: usize, cand_tile: i16) -> bool {
        if cand_tile < 0 {
            return false;
        }
        let a = &self.actors[uid];
        let mut d2_cnt = 0u8;
        for j in 0..self.n_actors {
            if j == uid {
                continue;
            }
            let al = &self.actors[j];
            if !al.alive() || al.tile < 0 || al.side != a.side || al.faction != a.faction || !a.same_layer(al) {
                continue;
            }
            match self.map.tile_dist(cand_tile, al.tile) {
                1 => return false,
                2 => {
                    d2_cnt += 1;
                    if d2_cnt > 1 {
                        return false;
                    }
                }
                _ => {}
            }
        }
        true
    }

    #[inline]
    pub fn actor_lone_wolf_valid_pos(&self, uid: usize) -> bool {
        let a = &self.actors[uid];
        (a.perks & PERK_LONE_WOLF) != 0 && a.alive() && a.tile >= 0 && self.tile_satisfies_own_lone_wolf(uid, a.tile)
    }

    #[inline]
    pub fn actor_has_active_lone_wolf(&self, uid: usize) -> bool {
        self.actor_lone_wolf_valid_pos(uid)
    }

    /// Dynamic Reforged `perk.lone_wolf` (`1.15x`) delta multiplier relative to root-serialized stats:
    /// broken->active = `1.15`, active(baked)->broken = `1.0 / 1.15`, same-state or no perk = `1.0`.
    #[inline]
    pub fn actor_lone_wolf_stat_mult(&self, uid: usize) -> f32 {
        let a = &self.actors[uid];
        if (a.perks & PERK_LONE_WOLF) == 0 || !a.alive() || a.tile < 0 {
            return 1.0;
        }
        let root_baked = (a.pos_buff_state & POS_LW_ROOT_BAKED) != 0;
        let now_act = self.tile_satisfies_own_lone_wolf(uid, a.tile);
        match (root_baked, now_act) {
            (false, true) => 1.15,
            (true, false) => 1.0 / 1.15,
            _ => 1.0,
        }
    }

    /// Exact BGP `perk.bgp_necro_fly_swarm` (#43): count living eligible enemy minions (NOT master!) adjacent to `uid`.
    #[inline]
    pub fn fly_swarm_adj_minions(&self, uid: usize) -> i32 {
        let a = &self.actors[uid];
        if !a.alive() || a.is_undead() || a.tile < 0 {
            return 0;
        }
        let mut cnt = 0i32;
        let tu = a.tile as usize;
        for d in 0..6 {
            let nb = self.map.neighbors[tu][d];
            if nb >= 0 && self.occ_actor[nb as usize] >= 0 {
                let ou = self.occ_actor[nb as usize] as usize;
                let oa = &self.actors[ou];
                if oa.alive() && oa.side != a.side && a.same_layer(oa) && (oa.perks2 & PERK2_FLY_SWARM_MINION) != 0 {
                    let master_ok = if oa.master_uid < 0 {
                        true
                    } else {
                        let mu = oa.master_uid as usize;
                        mu < self.n_actors
                            && self.actors[mu].alive()
                            && (self.actors[mu].perks & PERK_NECRO_FLY_SWARM) != 0
                    };
                    if master_ok {
                        cnt += 1;
                    }
                }
            }
        }
        cnt
    }

    /// Gen 88 (#92): `perk.rf_strength_in_numbers` living allied combatant count at tile distance 1.
    #[inline]
    pub fn count_adj_sin_allies(&self, uid: usize) -> i32 {
        let a = &self.actors[uid];
        if !a.alive() || a.tile < 0 {
            return 0;
        }
        let mut cnt = 0i32;
        let tu = a.tile as usize;
        for d in 0..6 {
            let nb = self.map.neighbors[tu][d];
            if nb >= 0 && self.occ_actor[nb as usize] >= 0 {
                let ou = self.occ_actor[nb as usize] as usize;
                if ou != uid {
                    let oa = &self.actors[ou];
                    if oa.alive() && !oa.non_combatant() && oa.side == a.side && a.same_layer(oa) {
                        cnt += 1;
                    }
                }
            }
        }
        cnt
    }

    /// Dynamic `perk.rf_strength_in_numbers` adjacent-ally count delta relative to root snapshot (`0` if perk absent).
    #[inline]
    pub fn sin_stat_delta(&self, uid: usize) -> i32 {
        let a = &self.actors[uid];
        if (a.perks2 & PERK2_STRENGTH_IN_NUMBERS) == 0 || !a.alive() || a.tile < 0 {
            return 0;
        }
        let cur = self.count_adj_sin_allies(uid);
        let base = a.sin_root_adj.max(0) as i32;
        cur - base
    }

    #[inline]
    pub fn uc_dread_at(&self, uid: usize) -> bool {
        let a = &self.actors[uid];
        if !self.has_uc_dread || a.is_undead() || !a.alive_on_map() { return false; }
        self.map.neighbors[a.tile as usize].iter().any(|&tile| {
            if tile < 0 { return false; }
            let source = self.occ_actor[tile as usize];
            if source < 0 { return false; }
            let other = &self.actors[source as usize];
            a.same_layer(other)
                && other.uc_perks & (UCPERK_HORRIFYING_PRESENCE | UCPERK_ROT_RESTRAINT) == UCPERK_HORRIFYING_PRESENCE
                && other.is_uc_deathless() && other.side == a.side && other.alive()
                && other.effects2 & EFF2_UC_BONE_PILE == 0
        })
    }

    /// True iff `uid` carries `effects.druid_beast_aura` and has a living allied `perk.druid.beast_aura` within 2 tiles.
    #[inline]
    pub fn has_druid_beast_aura(&self, uid: usize) -> bool {
        let a = &self.actors[uid];
        if !a.alive_on_map() || !a.talents.has(Talent::DruidBeast) {
            return false;
        }
        self.actors[..self.n_actors].iter().enumerate().any(|(j, o)| {
            j != uid && o.alive_on_map() && o.side == a.side && o.talents.has(Talent::DruidAura)
                && self.map.tile_dist(a.tile, o.tile) <= 2
        })
    }

    #[inline]
    fn actor_pre_champion_bravery(&self, uid: usize) -> f32 {
        let fly_pen = (self.fly_swarm_adj_minions(uid) * 3) as f32;
        let sin_add = (self.sin_stat_delta(uid) * 5) as f32;
        // The live bravery field already includes this aura. Apply only the change since capture.
        let dread_delta = 10.0 * (i32::from(self.actors[uid].uc_dread_baked) - i32::from(self.uc_dread_at(uid))) as f32;
        let druid_add = if self.has_druid_beast_aura(uid) { 10.0 } else { 0.0 };
        let base_b = (self.actors[uid].effective_bravery_with_delta(sin_add + dread_delta + druid_add) - fly_pen).max(1.0);
        let lw_m = self.actor_lone_wolf_stat_mult(uid);
        apply_pos_mult_f32(base_b, lw_m)
    }

    #[inline]
    pub fn actor_effective_bravery(&self, uid: usize) -> f32 {
        if self.actors[uid].ap_max==0 && self.actors[uid].brav==0 {return 0.;}
        let own = self.actor_pre_champion_bravery(uid);
        let a = &self.actors[uid];
        if !a.alive_on_map() || a.morale == MORALE_IGNORE {
            return own;
        }
        let mut best_champ = 0.0f32;
        for j in 0..self.n_actors {
            if j == uid {
                continue;
            }
            let oa = &self.actors[j];
            if oa.alive_on_map()
                && oa.side == a.side
                && oa.faction == a.faction
                && (oa.effects & EFF_CHAMPION) != 0
                && self.map.tile_dist(a.tile, oa.tile) <= 4
            {
                best_champ = best_champ.max(self.actor_pre_champion_bravery(j));
            }
        }
        if best_champ <= own {
            return own;
        }
        let champ_diff = (best_champ * 0.15).min(best_champ - own);
        let fly_pen = (self.fly_swarm_adj_minions(uid) * 3) as f32;
        let sin_add = (self.sin_stat_delta(uid) * 5) as f32;
        let dread_delta = 10.0 * (i32::from(a.uc_dread_baked) - i32::from(self.uc_dread_at(uid))) as f32;
        let druid_add = if self.has_druid_beast_aura(uid) { 10.0 } else { 0.0 };
        let base_b = (a.effective_bravery_with_delta(sin_add + dread_delta + druid_add + champ_diff) - fly_pen).max(1.0);
        apply_pos_mult_f32(base_b, self.actor_lone_wolf_stat_mult(uid))
    }

    /// Returns `true` if moving `mover_uid` to `cand_tile` breaks ANY currently-valid allied Lone Wolf's +15% buff.
    #[inline]
    pub fn tile_breaks_allied_lone_wolf(&self, mover_uid: usize, cand_tile: i16) -> bool {
        if cand_tile < 0 {
            return false;
        }
        let m = &self.actors[mover_uid];
        for j in 0..self.n_actors {
            if j == mover_uid {
                continue;
            }
            let lw = &self.actors[j];
            if !lw.alive() || (lw.perks & PERK_LONE_WOLF) == 0 || lw.tile < 0 || lw.side != m.side || lw.faction != m.faction || !m.same_layer(lw) {
                continue;
            }
            if !self.tile_satisfies_own_lone_wolf(j, lw.tile) {
                continue;
            }
            let new_d = self.map.tile_dist(lw.tile, cand_tile);
            if new_d == 1 {
                return true;
            }
            if new_d == 2 {
                let mut d2_other = 0u8;
                for k in 0..self.n_actors {
                    if k == j || k == mover_uid {
                        continue;
                    }
                    let al = &self.actors[k];
                    if al.alive() && al.tile >= 0 && al.side == lw.side && al.faction == lw.faction
                        && self.map.tile_dist(lw.tile, al.tile) == 2
                    {
                        d2_other += 1;
                    }
                }
                if d2_other >= 1 {
                    return true;
                }
            }
        }
        false
    }

    /// Finalize root Lone Wolf baked flags after all actors are placed on the map.
    pub fn finalize_lone_wolf_root_states(&mut self, explicit_lw: &[Option<bool>; MAX_ACTORS]) {
        for uid in 0..self.n_actors {
            if (self.actors[uid].perks & PERK_LONE_WOLF) != 0 {
                let baked = explicit_lw[uid].unwrap_or_else(|| self.actor_lone_wolf_valid_pos(uid));
                self.actors[uid].pos_buff_state &= !(POS_LW_ROOT_BAKED | POS_LW_ROOT_KNOWN);
                self.actors[uid].pos_buff_state |= POS_LW_ROOT_KNOWN | if baked { POS_LW_ROOT_BAKED } else { 0 };
            }
        }
    }

    /// Gen 88 Round 5.2: Enforce live client `"skTgtOk"` per-skill/target legality ONLY at the unmutated root state.
    #[inline]
    pub fn is_root_skill_target_ok(&self, uid: usize, slot_idx: Option<usize>, ssid: u8, target_uid: usize) -> bool {
        if !self.live_has_sk_tgt_ok || uid != self.live_root_uid as usize || target_uid >= 64 || uid >= self.n_actors {
            return true;
        }
        let a = &self.actors[uid];
        if a.tile != self.live_root_orig_tile
            || a.ap != self.live_root_orig_ap
            || a.fat != self.live_root_orig_fat
            || a.used_skill != self.live_root_orig_us
        {
            return true;
        }
        let bit = 1u64 << target_uid;
        if let Some(si) = slot_idx {
            if si < MAX_SKILL_SLOTS {
                if (self.live_root_slot_has_mask & (1u32 << si)) != 0 {
                    return (self.live_root_slot_tgt_mask[si] & bit) != 0;
                }
                if (a.flags2 & FL2_LIVE_SKILLS) != 0 {
                    if a.is_live_slot_idx_root_unusable(si) {
                        return false;
                    }
                    // When live per-slot legality maps exist, never let a concrete slot borrow another slot's SSID mask.
                    if self.live_root_slot_has_mask != 0 {
                        return true;
                    }
                }
            }
        }
        if ssid != 0 {
            for k in 0..(self.n_live_root_ssid_tgt_masks as usize).min(24) {
                if self.live_root_ssid_tgt_masks[k].0 == ssid {
                    if (self.live_root_ssid_ambig_mask & (1u32 << k)) != 0 {
                        return false;
                    }
                    return (self.live_root_ssid_tgt_masks[k].1 & bit) != 0;
                }
            }
        }
        true
    }

    /// Per-actor remaining free Skeleton summon charges (falls back to battle-wide `self.skel_free` on legacy states).
    #[inline]
    pub(crate) fn auto_mentor(&self, uid: usize) -> bool {
        let a = &self.actors[uid];
        a.is_pale_mentor() && a.is_pale_chief() && a.side == 0 && !a.enemy_reply && !self.is_mirror
            && self.smart_mentor.unwrap_or(a.effects2 & EFF2_PALE_CHIEF_KNOWN != 0)
    }

    pub fn can_extra_summon(&self, uid: usize) -> bool {
        self.extra_summons > 0 && self.corpse_pool >= 2 && self.actors[uid].is_pale_chief()
    }

    #[inline]
    pub fn actor_skel_free(&self, uid: usize) -> u8 {
        if uid >= self.n_actors {
            return 0;
        }
        let a = &self.actors[uid];
        if a.has_actor_summon_free != 0 {
            a.skel_free
        } else {
            self.skel_free
        }
    }

    /// Per-actor remaining free Zombie summon charges (falls back to battle-wide `self.zombie_free` on legacy states).
    #[inline]
    pub fn actor_zombie_free(&self, uid: usize) -> u8 {
        if uid >= self.n_actors {
            return 0;
        }
        let a = &self.actors[uid];
        if a.has_actor_summon_free != 0 {
            a.zombie_free
        } else {
            self.zombie_free
        }
    }

    #[inline]
    pub fn consume_actor_skel_free(&mut self, uid: usize) {
        if uid < self.n_actors && self.actors[uid].has_actor_summon_free != 0 {
            self.actors[uid].skel_free = self.actors[uid].skel_free.saturating_sub(1);
        } else {
            self.skel_free = self.skel_free.saturating_sub(1);
        }
    }

    #[inline]
    pub fn consume_actor_zombie_free(&mut self, uid: usize) {
        if uid < self.n_actors && self.actors[uid].has_actor_summon_free != 0 {
            self.actors[uid].zombie_free = self.actors[uid].zombie_free.saturating_sub(1);
        } else {
            self.zombie_free = self.zombie_free.saturating_sub(1);
        }
    }

    /// Round 7: Enforce live client `"skTileOk"` per-skill tile legality ONLY at the unmutated root state.
    #[inline]
    pub fn is_root_skill_tile_ok(&self, uid: usize, ssid: u8, tile: i16) -> bool {
        let Some(ref map) = self.live_root_tile_ok else {
            return true;
        };
        if uid != self.live_root_uid as usize || uid >= self.n_actors || tile < 0 {
            return true;
        }
        let a = &self.actors[uid];
        if a.tile != self.live_root_orig_tile
            || a.ap != self.live_root_orig_ap
            || a.fat != self.live_root_orig_fat
            || a.used_skill != self.live_root_orig_us
        {
            return true;
        }
        for (entry_ssid, tiles) in map.iter() {
            if *entry_ssid == ssid {
                return tiles.contains(&tile);
            }
        }
        true
    }

    /// Gen 92 Step 0.2: Enforce exact C++ post-move ranged LOS from `"stepRngLos"` ONLY at the unmutated root state.
    #[inline]
    pub fn is_root_step_ranged_los_ok(&self, uid: usize, dest_tile: i16, target_uid: usize) -> bool {
        let Some(ref list) = self.live_root_step_rng_los else {
            return true;
        };
        if uid != self.live_root_uid as usize || uid >= self.n_actors || target_uid >= 64 || dest_tile < 0 {
            return true;
        }
        let a = &self.actors[uid];
        if a.tile != self.live_root_orig_tile
            || a.ap != self.live_root_orig_ap
            || a.fat != self.live_root_orig_fat
            || a.used_skill != self.live_root_orig_us
        {
            return true;
        }
        for &(dt, mask) in list.iter() {
            if dt == dest_tile {
                return (mask & (1u64 << target_uid)) != 0;
            }
        }
        true
    }

    /// Zero-heap-allocation `memcpy` state clone (only bumps 1 atomic refcount on `Arc<FlatMap>`!).
    // Reuse owned buffers only after the previous wave has finished reading this slot.
    // Exhaustive destructuring makes adding a field without a reset a compile error.
    pub(crate) fn reset_from_belief(&mut self, source: &Self, seed: u64) {
        macro_rules! reset {
            ($($field:ident),* $(,)?) => {
                let Self { $($field,)* rng: _, graves } = source;
                $(self.$field.clone_from($field);)*
                self.graves.reset_from(graves);
            };
        }
        reset!(
            map, actors, n_actors, init_actor_count, occ_actor, corpse_tile, corpse_max_hp,
            corpse_armor, has_uc_dread, uc_infections, miasma, field, corpse_raise_meta, corpse_gear_meta,
            queued_shots, corpse_armor_parts, turn_queue, tq_head, tq_tail, round, cavalry_round,
            lance_rules, oath, gen82_living_tactics, g83_tac_mask, skel_free, zombie_free,
            corpse_pool, extra_summons, smart_mentor, auto_equipped_net, cshot_rem, cshot_free, lich_deployed, p_dmg, e_dmg, p_kills, e_kills,
            soul_chain_marked_uid, soul_bind_used, hold_steady_used, self_res, n_self_res,
            focus_targets, active_uid, tq_partial, is_mirror, legacy_g82, use_u_pve,
            max_cands_override, squad_focus_uid, squad_line_anchor, company_contact,
            enemies_at_start, critical_budget_ms, recent_kill_tile, fire_tile_turns, blitzkrieg_used,
            onslaught_used, soul_chain_avail, soul_chain_thr, soul_bind_avail, skill_exec_seq,
            pending_death_bursts, n_pending_death_bursts, death_burst_defer_depth,
            live_has_sk_tgt_ok, live_root_uid, live_root_orig_tile, live_bag_disarm, live_charge_targets, live_tame,
            live_root_orig_ap, live_root_orig_fat, live_root_orig_us, live_root_slot_tgt_mask,
            live_root_slot_has_mask, live_root_ssid_tgt_masks, n_live_root_ssid_tgt_masks,
            live_root_ssid_ambig_mask, expected_afterstate_mode, turn_prev_tiles, n_turn_prev_tiles,
            live_root_tile_ok, live_root_step_rng_los, corpse_spawn_kind, is_camp, is_ambush,
        );
        self.rng = FastRng::new(seed);
    }

    #[inline]
    pub fn fast_clone(&self, new_seed: u64) -> Self {
        let mut c = self.clone();
        c.rng = FastRng::new(new_seed);
        c
    }

    #[inline]
    pub fn has_pending_other(&self, uid: usize) -> bool {
        self.turn_queue[self.tq_head..self.tq_tail].iter().any(|&id| {
            let i = usize::from(id);
            i != uid && i < self.n_actors && self.actors[i].alive_on_map()
                && self.actors[i].is_turn_done == 0 && !self.actors[i].non_combatant()
        })
    }

    pub fn may_defer(&self, uid: usize) -> bool {
        if uid >= self.n_actors { return false; }
        let a = &self.actors[uid];
        a.alive_on_map() && a.wait_spent == 0 && a.is_turn_done == 0 && !a.is_solo_flyer()
            && !a.is_stunned() && !a.is_sleeping() && !a.is_swallowed()
            && (a.can_second_wind_wait() || self.has_pending_other(uid))
    }

    #[inline]
    pub fn push_tq(&mut self, uid: u16) {
        if self.tq_tail == MAX_TQ && self.tq_head > 0 {
            self.turn_queue.copy_within(self.tq_head..self.tq_tail, 0);
            self.tq_tail -= self.tq_head;
            self.tq_head = 0;
        }
        if self.tq_tail < MAX_TQ {
            self.turn_queue[self.tq_tail] = uid;
            self.tq_tail += 1;
        }
    }

    #[inline]
    pub fn pop_tq(&mut self) -> Option<u16> {
        if self.tq_head < self.tq_tail {
            let u = self.turn_queue[self.tq_head];
            self.tq_head += 1;
            self.active_uid = u as i16;
            #[cfg(feature = "decision-trace")]
            if (u as usize) < self.n_actors {
                if self.live_root_uid != u && (self.live_root_uid as usize) < self.n_actors
                    && self.actors[u as usize].alive() && self.actors[u as usize].is_turn_done == 0 {
                    let active_side = self.actors[u as usize].side;
                    let root = &mut self.actors[self.live_root_uid as usize];
                    let trace = &mut root.wait_trace;
                    if trace.resumed && !trace.next && self.round <= trace.round + 1 {
                        trace.intervening += 1;
                        trace.hostile_between += u16::from(active_side != root.side);
                    }
                }
                let a = &mut self.actors[u as usize];
                if a.wait_trace.round != 0 && a.alive() && a.is_turn_done == 0 {
                    if self.round == a.wait_trace.round && a.wait_spent != 0 {
                        a.wait_trace.resumed = true;
                        a.wait_trace.resume_ap = a.ap;
                        a.wait_trace.hp_resume = a.hp;
                    } else if self.round == a.wait_trace.round + 1 {
                        a.wait_trace.next = true;
                    }
                }
            }
            Some(u)
        } else {
            self.active_uid = -1;
            None
        }
    }

    /// `TurnSequenceBar.pushEntityBack`: a unit yet to act this round acts last.
    pub fn push_back_tq(&mut self, uid: usize) {
        let pending = self.tq_head..self.tq_tail;
        let waiting = self.turn_queue[pending.clone()].iter().filter(|&&u| self.actors[usize::from(u)].alive()).count();
        if waiting + usize::from(self.active_uid >= 0) <= 2 {
            return;
        }
        if let Some(i) = self.turn_queue[pending.clone()].iter().position(|&u| usize::from(u) == uid) {
            self.turn_queue[pending.start + i..pending.end].rotate_left(1);
        } else if self.active_uid == uid as i16 {
            self.actors[uid].cut_short = super::CutShort::Stopped;
        }
    }

    /// `effects.staggered`: until the end of the victim's second turn, which comes last in the round.
    pub fn stagger(&mut self, uid: usize) {
        if self.actors[uid].effects & EFF_STAGGERED == 0 && self.resists_status(uid, true) {
            return;
        }
        self.actors[uid].stagger();
        self.push_back_tq(uid);
    }

    /// Whether a new status rolls off (`IsResistantToAnyStatuses`, `IsResistantToPhysicalStatuses`). Refreshing one
    /// never asks, and the expected-value mode counts on no luck.
    pub fn resists_status(&mut self, uid: usize, physical: bool) -> bool {
        let chance = self.actors[uid].status_resistance(physical);
        chance > 0.0 && !self.expected_afterstate_mode && self.rng.randint(1, 1000) as f32 <= chance * 10.0
    }

    pub fn daze(&mut self, uid: usize, turns: i8) {
        if self.actors[uid].daze_turns == 0 && self.resists_status(uid, true) {
            return;
        }
        self.actors[uid].daze(turns);
    }

    /// `effects.stunned`: every stance ends.
    pub fn stun(&mut self, uid: usize, turns: i8) {
        self.stun_part(uid, turns, false);
    }

    /// Body-part-aware stun (§2.6): head stun on an airborne flying rider sets `FL_FLIGHT_RSA` without crashing or
    /// clearing AP; body stun on an airborne rider or any stun on an airborne solo flyer forces crash landing + `50% Full`.
    pub fn stun_part(&mut self, uid: usize, turns: i8, is_head: bool) {
        if !self.actors[uid].is_stunned() && self.resists_status(uid, true) {
            return;
        }
        if self.actors[uid].is_airborne() {
            if is_head && self.actors[uid].is_flying_rider() {
                let a = &mut self.actors[uid];
                a.talents.drive.at_bay = 0;
                a.stun_turns = a.stun_turns.max(turns.max(1));
                a.flight.flags |= super::FL_FLIGHT_RSA;
                a.effects &= !(EFF_STUNNED | EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                a.effects2 &= !EFF2_BEARDED_BLADE;
                crate::combat::validate_cover_ally_links(self, uid);
                return;
            }
            {
                let a = &mut self.actors[uid];
                a.talents.drive.at_bay = 0;
                a.stun_turns = a.stun_turns.max(turns);
                a.effects |= EFF_STUNNED;
                a.effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                a.effects2 &= !EFF2_BEARDED_BLADE;
            }
            crate::combat::validate_cover_ally_links(self, uid);
            crate::combat::apply_shared_crash_fall(self, None, uid, false, false);
            return;
        }
        let a = &mut self.actors[uid];
        a.talents.drive.at_bay = 0;
        a.stun_turns = a.stun_turns.max(turns);
        a.effects |= EFF_STUNNED;
        a.effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
        a.effects2 &= !EFF2_BEARDED_BLADE;
        crate::combat::validate_cover_ally_links(self, uid);
    }

    pub fn distract(&mut self, uid: usize) {
        if self.actors[uid].distracted_turns == 0 && self.resists_status(uid, true) {
            return;
        }
        let a = &mut self.actors[uid];
        a.effects |= EFF_DISTRACTED;
        a.distracted_turns = a.distracted_turns.max(1);
    }

    pub fn disarm(&mut self, uid: usize, turns: i8) {
        if self.actors[uid].disarm_turns == 0 && self.resists_status(uid, false) {
            return;
        }
        let a = &mut self.actors[uid];
        a.disarm_turns = a.disarm_turns.max(turns);
    }

    pub fn swarm(&mut self, uid: usize) {
        if self.actors[uid].insects_turns == 0 && self.resists_status(uid, false) {
            return;
        }
        self.actors[uid].insects_turns = 3;
        self.actors[uid].effects |= EFF_INSECTS;
    }

    pub fn overwhelm(&mut self, uid: usize) {
        if !self.resists_status(uid, false) {
            let a = &mut self.actors[uid];
            a.overwhelm_stacks = (a.overwhelm_stacks + 1).min(7);
        }
    }

    /// Gen 88 (#72): `TurnSequenceBar.moveEntityToFront(partner)` for `actives.rf_dynamic_duo_shuffle`.
    /// Moves an unacted living `uid` within `turn_queue[tq_head..tq_tail]` directly to `tq_head`
    /// (or prepends it if unacted and pending).
    #[inline]
    pub fn move_actor_to_tq_front(&mut self, uid: usize) {
        if uid >= self.n_actors || !self.actors[uid].alive() || self.actors[uid].is_turn_done != 0 {
            return;
        }
        let target = uid as u16;
        for qi in self.tq_head..self.tq_tail {
            if self.turn_queue[qi] == target {
                for k in (self.tq_head + 1..=qi).rev() {
                    self.turn_queue[k] = self.turn_queue[k - 1];
                }
                self.turn_queue[self.tq_head] = target;
                return;
            }
        }
        if self.tq_head > 0 {
            self.tq_head -= 1;
            self.turn_queue[self.tq_head] = target;
        } else if self.tq_tail < MAX_TQ {
            for k in (self.tq_head..self.tq_tail).rev() {
                self.turn_queue[k + 1] = self.turn_queue[k];
            }
            self.turn_queue[self.tq_head] = target;
            self.tq_tail += 1;
        }
    }

    /// Gen 88 (#72): Count living placed same-side allies adjacent (`d == 1`) to `uid` (excluding `uid`).
    #[inline]
    pub fn same_side_adj_count(&self, uid: usize) -> i32 {
        if uid >= self.n_actors || !self.actors[uid].alive() || self.actors[uid].tile < 0 {
            return 0;
        }
        let a = &self.actors[uid];
        let tu = a.tile as usize;
        let mut cnt = 0i32;
        for d in 0..6 {
            let nb = self.map.neighbors[tu][d];
            if nb >= 0 && self.occ_actor[nb as usize] >= 0 {
                let ou = self.occ_actor[nb as usize] as usize;
                if ou != uid && self.actors[ou].alive() && self.actors[ou].side == a.side && self.actors[ou].faction == a.faction && a.same_layer(&self.actors[ou]) {
                    cnt += 1;
                }
            }
        }
        cnt
    }

    /// Gen 88 (#72): Exact `perk_rf_dynamic_duo_abstract.nut::isEnabled()`:
    /// partner is alive, placed, same side/faction, distance == 1, AND neither actor has any other adjacent ally!
    #[inline]
    pub fn is_dynamic_duo_enabled(&self, uid: usize) -> Option<usize> {
        if uid >= self.n_actors || !self.actors[uid].alive() || self.actors[uid].tile < 0 {
            return None;
        }
        let pid = self.actors[uid].duo_partner_uid;
        if pid < 0 || (pid as usize) >= self.n_actors || (pid as usize) == uid {
            return None;
        }
        let pu = pid as usize;
        let a = &self.actors[uid];
        let p = &self.actors[pu];
        if !p.alive() || p.tile < 0 || p.side != a.side || p.faction != a.faction {
            return None;
        }
        if self.map.tile_dist(a.tile, p.tile) != 1 {
            return None;
        }
        if self.same_side_adj_count(uid) == 1 && self.same_side_adj_count(pu) == 1 {
            Some(pu)
        } else {
            None
        }
    }

    /// Insert a fog-belief spawned enemy into `turn_queue[tq_head..tq_tail]` at a belief-sampled slot
    /// consistent with `sampled_init`, strictly preserving the relative order of all visible units!
    #[inline]
    pub fn insert_tq_belief_sampled(&mut self, uid: u16, sampled_init: f32) {
        if self.tq_tail >= MAX_TQ {
            return;
        }
        let mut ins = self.tq_tail;
        for qi in self.tq_head..self.tq_tail {
            let u = self.turn_queue[qi] as usize;
            if u < self.n_actors && self.actors[u].alive() {
                if self.actors[u].wait_spent != 0 || self.actors[u].effective_initiative() < sampled_init {
                    ins = qi;
                    break;
                }
            }
        }
        for qi in (ins..self.tq_tail).rev() {
            self.turn_queue[qi + 1] = self.turn_queue[qi];
        }
        self.turn_queue[ins] = uid;
        self.tq_tail += 1;
    }

    /// Flip Side 0 <-> Side 1 in-place for exact mirror perspective symmetry.
    pub fn flip_perspective(&mut self) {
        for goal in &mut self.field.goals { goal.team^=1; }
        for i in 0..self.n_actors {
            self.actors[i].side = 1 - self.actors[i].side;
        }
        std::mem::swap(&mut self.p_dmg, &mut self.e_dmg);
        std::mem::swap(&mut self.p_kills, &mut self.e_kills);
        self.hold_steady_used.swap(0, 1);
        self.blitzkrieg_used.swap(0, 1);
        self.onslaught_used.swap(0, 1);
        self.focus_targets.swap(0, 1);
        let n_pb = (self.n_pending_death_bursts as usize).min(self.pending_death_bursts.len());
        for i in 0..n_pb {
            self.pending_death_bursts[i].2 = 1 - self.pending_death_bursts[i].2;
        }
        self.squad_focus_uid = -1;
        self.squad_line_anchor = 0;
    }

    /// A pet, raised undead or guest on the company's side (`nonPC`). The live game moves it with an AI of its own, so the search
    /// must not choose for it. In mirror battles both sides are played alike.
    #[inline]
    pub fn is_ai_ally(&self, uid: usize) -> bool {
        let a = &self.actors[uid];
        a.side == 0 && (a.effects2 & EFF2_NON_PLAYER_CTRL) != 0 && !self.is_mirror
    }

    /// An enemy or an `is_ai_ally`.
    #[inline]
    pub fn has_own_ai(&self, uid: usize) -> bool {
        self.actors[uid].side == 1 || self.is_ai_ally(uid)
    }

    #[inline]
    pub fn actor_is_player_controlled(&self, uid: usize) -> bool {
        let a = &self.actors[uid];
        a.side == 0 && (a.effects2 & EFF2_NON_PLAYER_CTRL) == 0
    }

    #[inline]
    pub fn clear_actor_skill_slot_usable(a: &mut FlatActor, ssid: u8) {
        let n = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for i in 0..n {
            if a.skill_slots[i].ssid == ssid {
                a.skill_slots[i].flags &= !SSLOT_FL_USABLE;
            }
        }
    }

    /// Exact Reforged `rf_hold_steady_skill.nut:507-528` `IsSpent` propagation:
    /// marks `_user`, all player-controlled roster allies (if `_user` is player-controlled),
    /// AND all non-noncombatant units of `_user.faction` (never touches another allied faction).
    pub fn mark_hold_steady_spent_for(&mut self, uid: usize) {
        if uid >= self.n_actors {
            return;
        }
        let is_pc = self.actor_is_player_controlled(uid);
        let fac = self.actors[uid].faction;
        if is_pc {
            self.hold_steady_used[(self.actors[uid].side as usize).min(1)] = 1;
        }
        for j in 0..self.n_actors {
            let aj = &mut self.actors[j];
            let same_roster = is_pc && aj.side == 0 && (aj.effects2 & EFF2_NON_PLAYER_CTRL) == 0;
            let same_fac = !aj.non_combatant() && aj.faction == fac;
            if j == uid || same_roster || same_fac {
                aj.skills &= !SK_HOLD_STEADY;
                Self::clear_actor_skill_slot_usable(aj, SSID_HOLD_STEADY);
            }
        }
    }

    /// Exact Reforged `rf_blitzkrieg_skill.nut:387-397` `IsSpent` propagation:
    /// marks `_user` and (ONLY if player-controlled) all player-controlled roster allies; AI/non-PC marks ONLY `_user`.
    pub fn mark_blitzkrieg_spent_for(&mut self, uid: usize) {
        if uid >= self.n_actors {
            return;
        }
        let is_pc = self.actor_is_player_controlled(uid);
        if is_pc {
            self.blitzkrieg_used[(self.actors[uid].side as usize).min(1)] = 1;
        }
        for j in 0..self.n_actors {
            let aj = &mut self.actors[j];
            let same_roster = is_pc && aj.side == 0 && (aj.effects2 & EFF2_NON_PLAYER_CTRL) == 0;
            if j == uid || same_roster {
                aj.tac_abil_mask &= !TAC_RF_BLITZKRIEG;
                Self::clear_actor_skill_slot_usable(aj, SSID_RF_BLITZKRIEG);
            }
        }
    }

    /// Exact Reforged `rf_onslaught_skill.nut:618-628` `IsSpent` propagation:
    /// marks `_user` and (ONLY if player-controlled) all player-controlled roster allies; AI/non-PC marks ONLY `_user`.
    pub fn mark_onslaught_spent_for(&mut self, uid: usize) {
        if uid >= self.n_actors {
            return;
        }
        let is_pc = self.actor_is_player_controlled(uid);
        if is_pc {
            self.onslaught_used[(self.actors[uid].side as usize).min(1)] = 1;
        }
        for j in 0..self.n_actors {
            let aj = &mut self.actors[j];
            let same_roster = is_pc && aj.side == 0 && (aj.effects2 & EFF2_NON_PLAYER_CTRL) == 0;
            if j == uid || same_roster {
                aj.tac_abil_mask &= !TAC_RF_ONSLAUGHT;
                Self::clear_actor_skill_slot_usable(aj, SSID_RF_ONSLAUGHT);
            }
        }
    }

    /// Build a strictly public-observation clone for search rollouts (strips all enemies outside Side-0 vision!).
    pub fn clone_public_belief(&self, rng_seed: u64, sample_fog_belief: bool) -> Self {
        let mut c = self.fast_clone(rng_seed);
        let mut vis_mask = [false; MAX_ACTORS];
        let mut n_vis_e = 0usize;
        let mut had_hidden = false;

        for ei in 0..c.n_actors {
            let e = &c.actors[ei];
            if !e.alive() || e.non_combatant() || e.side == 0 || e.tile < 0 {
                continue;
            }
            let mut seen = (e.flags2 & FL2_PUBLIC_VIS_ROUND) != 0 || (e.enemy_reply && !c.is_mirror);
            if !seen {
                for ai in 0..c.n_actors {
                    let a = &c.actors[ai];
                    if !a.alive() || a.side != 0 || a.tile < 0 {
                        continue;
                    }
                    let d = c.map.tile_dist(a.tile, e.tile);
                    let lvl_b = (c.map.levels[a.tile as usize] - c.map.levels[e.tile as usize]).max(0) as i32;
                    let ev = a.effective_vision() + lvl_b;
                    let los_ok = a.is_airborne() || e.is_airborne() || crate::hex::has_los(&c.map, a.tile, e.tile);
                    if d <= ev && los_ok {
                        if e.is_airborne() || c.map.hides_entity[e.tile as usize] == 0 || d <= 1 {
                            seen = true;
                            break;
                        }
                    }
                }
            }
            if seen {
                vis_mask[ei] = true;
                n_vis_e += 1;
            } else {
                had_hidden = true;
            }
        }

        // Permanently strip every fog-hidden enemy so ZERO hidden data survives
        for ei in 0..c.n_actors {
            if c.actors[ei].side != 0 && !vis_mask[ei] && c.actors[ei].alive() && c.actors[ei].tile >= 0 {
                let t = c.actors[ei].tile;
                if t >= 0 && (t as usize) < c.map.n_tiles && c.occ_actor[t as usize] == ei as i16 {
                    c.occ_actor[t as usize] = -1;
                }
                c.actors[ei] = FlatActor::default();
                c.actors[ei].uid = ei as u16;
                c.actors[ei].side = 1;
                c.actors[ei].flags = FL_NON_COMBATANT;
            }
        }
        // Strictly strip any corpse outside Side-0 public vision (zero FoW leakage!)
        for t in 0..c.map.n_tiles {
            if c.corpse_tile[t] == 0 {
                continue;
            }
            let mut tile_vis = false;
            for ai in 0..c.n_actors {
                let a = &c.actors[ai];
                if !a.alive() || a.side != 0 || a.tile < 0 {
                    continue;
                }
                let d = c.map.tile_dist(a.tile, t as i16);
                let lvl_b = (c.map.levels[a.tile as usize] - c.map.levels[t]).max(0) as i32;
                let ev = a.effective_vision() + lvl_b;
                if d <= ev && crate::hex::has_los(&c.map, a.tile, t as i16) {
                    tile_vis = true;
                    break;
                }
            }
            if !tile_vis {
                c.corpse_tile[t] = 0;
                c.corpse_max_hp[t] = 0;
                c.corpse_armor[t] = 0;
                c.corpse_spawn_kind[t] = CORPSE_SPAWN_DEFAULT;
                c.clear_corpse_raise_info(t);
                c.clear_corpse_gear_info(t);
                c.corpse_armor_parts[t] = [-1; 4];
            }
        }
        c.queued_shots.retain(|&(t, _)| c.corpse_tile[t as usize] != 0);
        c.uc_infections.retain_mut(|entry| {
            let keep = entry.0 >= 0
                && (entry.0 as usize) < c.map.n_tiles
                && (c.corpse_tile[entry.0 as usize] & CORPSE_PRESENT) != 0;
            if keep && entry.1 >= 0 {
                let ou = entry.1 as usize;
                if ou >= c.n_actors || !c.actors[ou].alive() || c.actors[ou].non_combatant() {
                    entry.1 = -1;
                }
            }
            keep
        });
        // Compact turn queue to living visible actors only
        let mut ntq = [0u16; MAX_TQ];
        let mut nt = 0usize;
        for qi in c.tq_head..c.tq_tail {
            let u = c.turn_queue[qi] as usize;
            if u < c.n_actors && c.actors[u].alive() {
                ntq[nt] = u as u16;
                nt += 1;
            }
        }
        c.turn_queue = ntq;
        c.tq_head = 0;
        c.tq_tail = nt;
        if c.active_uid >= 0 {
            let au = c.active_uid as usize;
            if au >= c.n_actors || !c.actors[au].alive() || c.actors[au].non_combatant() {
                c.active_uid = -1;
            }
        }
        crate::policy::refresh_public_focus_blackboard(&mut c);

        // Public rear-guard belief prior strictly from visible enemies (0 hidden data -> 100% FoW invariant!)
        if sample_fog_belief && had_hidden && c.round <= 4 && n_vis_e > 0 {
            let mut my_core = 0usize;
            let mut vis_e_idxs = [0usize; MAX_ACTORS];
            let mut nv = 0usize;
            let mut is_zombie_front = false;
            let mut has_necro_vis = false;
            let mut e_cx = 0.0f32;
            let mut e_cy = 0.0f32;
            for i in 0..c.n_actors {
                let a = &c.actors[i];
                if !a.alive() || a.non_combatant() || a.tile < 0 {
                    continue;
                }
                if a.side == 0 && !a.is_summon() {
                    my_core += 1;
                } else if a.side == 1 {
                    vis_e_idxs[nv] = i;
                    nv += 1;
                    if (a.flags & FL_IS_ZOMBIE) != 0 {
                        is_zombie_front = true;
                    }
                    if (a.skills & SK_RAISE_UNDEAD) != 0 {
                        has_necro_vis = true;
                    }
                    e_cx += c.map.pos_x[a.tile as usize] as f32;
                    e_cy += c.map.pos_y[a.tile as usize] as f32;
                }
            }
            if nv > 0 {
                e_cx /= nv as f32;
                e_cy /= nv as f32;
                let zf = is_zombie_front && !has_necro_vis;
                let target_tot = ((my_core as f32) * if zf { 2.0 } else { 1.65 }).round() as usize;
                let n_bel = target_tot.saturating_sub(nv).clamp(2, 7).min(MAX_ACTORS - c.n_actors);
                let mut fog_ts = [0i16; 64];
                let mut nf = 0usize;
                for t in 0..c.map.n_tiles {
                    if nf >= 64 {
                        break;
                    }
                    if c.occ_actor[t] >= 0 || c.map.static_blocked[t] != 0 {
                        continue;
                    }
                    let mut out_vis = true;
                    for ai in 0..c.n_actors {
                        let a = &c.actors[ai];
                        if a.alive() && a.side == 0 && a.tile >= 0 {
                            let d = c.map.tile_dist(t as i16, a.tile);
                            if d <= a.effective_vision() + 1 {
                                out_vis = false;
                                break;
                            }
                        }
                    }
                    if out_vis {
                        let dx = (c.map.pos_x[t] as f32) - e_cx;
                        let dy = (c.map.pos_y[t] as f32) - e_cy;
                        if dx * dx + dy * dy <= 121.0 {
                            fog_ts[nf] = t as i16;
                            nf += 1;
                        }
                    }
                }
                let mut brng = FastRng::new(rng_seed ^ 0x4B1D_9F33);
                for b_i in 0..n_bel.min(nf) {
                    let pick = (brng.next_u64() as usize) % (nf - b_i);
                    let ft = fog_ts[b_i + pick];
                    fog_ts.swap(b_i, b_i + pick);
                    let proto_i = vis_e_idxs[(brng.next_u64() as usize) % nv];
                    let mut na = c.actors[proto_i];
                    let nuid = c.n_actors;
                    na.uid = nuid as u16;
                    na.tile = ft;
                    na.fat = 0;
                    na.is_turn_done = 0;
                    na.wait_spent = 0;
                    if zf && b_i == 0 {
                        na.hp_max = 95;
                        na.hp = 95;
                        na.mdef = 15;
                        na.rdef = 15;
                        na.skills |= SK_RAISE_UNDEAD;
                        na.flags |= FL_HVT_CASTER;
                    } else if zf && b_i <= 4 {
                        na.hp_max = 180;
                        na.hp = 180;
                        na.msk = na.msk.max(75);
                        na.body_arm_max = 240;
                        na.body_arm = 240;
                        na.head_arm_max = 220;
                        na.head_arm = 220;
                        na.dmg_min = 75;
                        na.dmg_max = 100;
                        na.arm_mult = 1.40;
                        na.dir_mult = 0.45;
                        na.pri_ap = 6;
                        na.flags |= FL_IS_2H | FL_HVT_ELITE;
                        na.perks |= PERK_BATTLE_FORGED;
                    } else {
                        na.hp_max = ((na.hp_max as f32) * 1.25).round() as i16;
                        na.hp = na.hp_max;
                        na.msk += 8;
                        na.mdef += 5;
                    }
                    let sampled_init = na.effective_initiative() + (brng.randint(-12, 12) as f32);
                    c.actors[nuid] = na;
                    c.occ_actor[ft as usize] = nuid as i16;
                    c.insert_tq_belief_sampled(nuid as u16, sampled_init);
                    c.n_actors += 1;
                }
                c.init_actor_count = c.n_actors;
            }
        }
        c
    }
}
