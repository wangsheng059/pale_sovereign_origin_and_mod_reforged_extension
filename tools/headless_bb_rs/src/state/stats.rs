//! Movement costs, derived actor properties and normalization of live values.

use super::hide::Hide;
use super::mount::{MountFamily, RiderKind};
use super::flags::*;
use super::actor::{CutShort, FlatActor};
use super::talents::Talent;

/// `rf_apply_init_mult`, floored. Keeps identity when `mult == 1.0`.
#[inline]
pub fn apply_pos_mult_f32(val: f32, mult: f32) -> f32 {
    if (mult - 1.0).abs() <= 1e-5 {
        val
    } else {
        (rf_apply_init_mult(val, mult) + 1e-4).floor()
    }
}

/// Exact Reforged `character.nut:44-51` (`__getValueWithMult`) initiative multiplier for signed values:
/// positive values multiply by `m`; non-positive values multiply by `1/m` when `m > 1` or `2 - m` when `m <= 1`.
#[inline]
pub fn rf_apply_init_mult(v: f32, m: f32) -> f32 {
    if (m - 1.0).abs() <= 1e-5 {
        return v;
    }
    if v > 0.0 {
        v * m
    } else {
        let neg_m = if m > 1.0 { 1.0 / m } else { 2.0 - m };
        v * neg_m
    }
}

/// Exact inverse of `rf_apply_init_mult` for signed initiative unbaking (sign-preserving bijection for all `m > 0`).
#[inline]
pub fn rf_unbake_init_mult(v: f32, m: f32) -> f32 {
    if (m - 1.0).abs() <= 1e-5 {
        return v;
    }
    let eff_m = if v > 0.0 {
        m
    } else if m > 1.0 {
        1.0 / m
    } else {
        2.0 - m
    };
    if eff_m.abs() < 1e-4 {
        v
    } else {
        v / eff_m
    }
}

/// `ActionPoints` of `effects.possessed_undead`.
const POSSESSED_AP: i16 = 12;

/// What is left of a live multiplier without its tracked part.
fn split_mult(live: f32, known: f32) -> f32 {
    let left = live / known;
    if (left - 1.0).abs() < 1e-4 { 1.0 } else { left }
}

impl FlatActor {
    #[inline]
    pub fn has_used_skill(&self) -> bool {
        self.prior_used_skill || self.used_skill != 0
    }

    #[inline]
    pub fn acted_this_turn(&self) -> bool {
        self.has_used_skill() || self.tiles_moved > 0
    }

    /// Populate default per-actor terrain movement costs (`[flat, rough/forest, swamp]`) when `mvC` is absent.
    #[inline]
    pub fn init_default_mv_costs(&mut self) {
        if (self.perks & PERK_PATHFINDER) != 0 {
            self.mv_ap = [2, 2, 3];
            self.mv_fat = [2, 3, 7];
        } else {
            self.mv_ap = [2, 3, 4];
            self.mv_fat = [4, 6, 14];
        }
    }

    /// A ghost on its own feet, or on a spectral mount.
    #[inline]
    pub fn floats(&self) -> bool {
        self.is_pale_ghost() && (!self.mount.riding || self.mount.rider == RiderKind::Spectral)
    }

    /// Highest step this actor can take.
    #[inline]
    pub fn climb(&self) -> i8 {
        if self.floats() || self.mount.riding && self.mount.rider == RiderKind::Spectral {
            3
        } else if self.mount.riding && self.mount.family == MountFamily::Spider {
            2
        } else {
            1
        }
    }

    /// Whether moving tires anyone: a rider's mount always, otherwise the actor itself.
    #[inline]
    pub fn moves_with_fatigue(&self) -> bool {
        self.mount.riding || self.uses_fatigue() && !self.is_uc_deathless()
    }

    /// The navigator must be able to pay the gross AP first. Only the
    /// post-walk balance can fund the next command. Flight already quotes
    /// discounted AP, whereas a light ground mount refunds at movement end.
    #[inline]
    pub(crate) fn net_move_ap(&self, gross: i16, steps: i8) -> i16 {
        if !self.mount.riding || !self.mount.light || self.is_airborne() {
            return gross;
        }
        let steps = i16::from(steps.max(0));
        let eligible = (2 - i16::from(self.mount.refunded.min(2))).min(steps);
        gross - eligible.min((gross - steps).max(0))
    }

    /// The movement grid prices the moving body. A mounted weapon attack
    /// spends the rider's fatigue, independently of the mount's path cost.
    #[inline]
    pub(crate) fn actor_move_fatigue(&self, cost: i16) -> i16 {
        if self.mount.riding || !self.moves_with_fatigue() { 0 } else { cost }
    }

    #[inline]
    pub fn fly_cost(&self, steps:i8) -> (i16,i16) {
        let d=i16::from(steps.max(0));
        let discounted=if self.is_flying_rider() && self.mount.light {
            (2-i16::from(self.mount.refunded)).clamp(0,d)
        } else {0};
        (2*d-discounted,3*d)
    }

    #[inline]
    pub fn move_fatigue_left(&self) -> i16 {
        if self.mount.riding {
            self.mount.fat_left()
        } else if self.uses_fatigue() {
            (self.fat_max - self.fat).max(0)
        } else {
            999
        }
    }

    pub fn spend_move_fatigue(&mut self, cost: i16) {
        if self.mount.riding {
            self.mount.add_fat(cost);
        } else if self.moves_with_fatigue() {
            self.fat = (self.fat + cost).min(self.fat_max);
        }
    }

    /// Compute exact single-step `(ap, fat)` cost into a neighbor tile with terrain class (`0=flat, 1=rough/forest, 2=swamp`)
    /// and elevation difference `dl = (nb_lvl - u_lvl)`.
    #[inline]
    pub fn step_ap_fat(&self, terr_bad: u8, dl: i8) -> (i16, i16) {
        let has_pf = (self.perks & PERK_PATHFINDER) != 0;
        let [ap, fat] = self.terrain_cost(terr_bad);
        let dl_abs = dl.abs();
        let floats = self.floats();
        let base_ap = if floats {
            2i16
        } else {
            (ap as i16).max(1)
        };
        let mut step_ap = base_ap
            + match (dl_abs, self.level_ap_cost) {
                (0, _) => 0,
                (_, -1) => i16::from(!has_pf),
                (_, cost) => cost.into(),
            }
            + i16::from(self.grave_chill_turns.max(0));
        if self.infusion_turns > 0 || (self.effects & EFF_INFUSED) != 0 {
            step_ap -= 1;
        }
        if (self.effects & EFF_GRAFT_TENDON) != 0 {
            step_ap -= 1;
        }
        if self.knee_arrow_turns > 0 || (self.effects & EFF_KNEE_ARROW) != 0 {
            step_ap += 2;
        }
        if (self.effects & EFF_SPRINT) != 0 {
            step_ap -= 1;
        }
        if (self.effects2 & EFF2_UC_FUNERAL_SHROUDS) != 0 {
            step_ap += 2;
        }
        if self.gods_gaze_new_move_stacks > 0 {
            step_ap -= i16::from(self.gods_gaze_new_move_stacks);
        }
        // Live movement quotes already include a grounded two-layer frost penalty.
        if !floats {step_ap -= i16::from(self.elem.frost_baked);}
        step_ap += i16::from(!self.is_airborne() && self.elem.count(super::ICE) >= 2);
        step_ap = step_ap.max(1);
        let mut base_fat = fat as i16;
        if self.gods_gaze_new_move_stacks > 0 && base_fat > 0 {
            let min_mv_fat = self.mv_fat.iter().copied().min().unwrap_or(2).max(1) as i16;
            let fat_red = (2 * i16::from(self.gods_gaze_new_move_stacks)).min((min_mv_fat - 1).max(0));
            base_fat = (base_fat - fat_red).max(1);
        }
        // Vanilla/Reforged `actor.nut:2466-2475`: Pathfinder zeroes `LevelActionPointCost` and halves terrain
        // `FatigueCosts`, but NEVER reduces `LevelFatigueCost` (default 4 on any elevation step, up or down).
        let elev_fat = if dl_abs > 0 { i16::from(self.level_fat_cost) } else { 0 };
        let mv_uses_fat = self.moves_with_fatigue();
        let mut step_fat = if mv_uses_fat {
            (f32::from(base_fat) * self.step_fatigue_mult()).round() as i16 + elev_fat
        } else {
            0
        };
        if mv_uses_fat && step_fat > 0 && !self.mount.riding {
            step_fat = ((step_fat as f32) * self.fat_effect_mult() * self.fat_left_mult).round() as i16;
        }
        (step_ap, step_fat)
    }

    /// `MovementFatigueCostMult`: terrain only, slopes cost the same.
    fn step_fatigue_mult(&self) -> f32 {
        let sprint = if (self.effects & EFF_SPRINT) != 0 { 1.5f32 } else { 1.0 };
        let vanguard = (self.effects & EFF_BGP_SEAL_VANGUARD) != 0 && !self.has_shield();
        if vanguard { sprint * 0.5 } else { sprint }
    }

    #[inline]
    pub fn non_combatant(&self) -> bool {
        (self.flags & FL_NON_COMBATANT) != 0
    }
    #[inline]
    pub fn is_undead(&self) -> bool {
        (self.flags & FL_UNDEAD) != 0
    }
    /// Racial resistance; older packets only tell skeletons apart.
    #[inline]
    pub fn hide(&self) -> Hide {
        if self.hide == Hide::None && self.flags & FL_SKELETON != 0 { Hide::Skeleton } else { self.hide }
    }

    /// Immune to hooks and pushes. Solid mounts answer those with their own rule (`M.suspendGrabImmunity`).
    #[inline]
    pub fn resists_pull(&self) -> bool {
        self.flags & FL_IMM_KB != 0 && !self.mount.is_solid()
    }

    /// `M.getSkillBlock`: no reloading of heavy weapons once the mount has moved.
    #[inline]
    pub fn cannot_reload_in_saddle(&self) -> bool {
        self.mount.riding && self.mount.moved && !self.mount.foot.light_crossbow
    }

    #[inline]
    pub fn is_summon(&self) -> bool {
        (self.flags & FL_SUMMON) != 0
    }
    #[inline]
    pub fn is_lich(&self) -> bool {
        (self.flags & FL_LICH) != 0
    }
    #[inline]
    pub fn is_chief(&self) -> bool {
        (self.flags & FL_CHIEF) != 0
    }
    #[inline]
    pub fn is_pale_mentor(&self) -> bool {
        self.is_chief() && (self.skills & SK_MENTOR_MASK) != 0
    }
    #[inline]
    /// Nobody shoots in the grip of an enemy but an archer with `perk.bp_aug.close_combat_archer`.
    pub fn may_shoot(&self, enemy_zoc: i32) -> bool {
        enemy_zoc == 0 || self.talents.has(Talent::CloseArcher)
    }

    /// A loaded bolt can be fired in melee. Reloading still requires a
    /// separate check. This exception does not apply to aiming or bows.
    #[inline]
    pub fn may_fire_primary(&self, enemy_zoc:i32)->bool {
        self.may_shoot(enemy_zoc) || (self.flags & (FL_IS_XBOW|FL_IS_LOADED)==(FL_IS_XBOW|FL_IS_LOADED)
            && self.flags2 & FL2_HAS_FIREARM==0)
    }

    pub fn is_ranged(&self) -> bool {
        (self.flags & FL_IS_RANGED) != 0
    }
    #[inline]
    pub fn is_2h(&self) -> bool {
        (self.flags & FL_IS_2H) != 0
    }
    #[inline]
    pub fn has_shield(&self) -> bool {
        (self.flags & FL_HAS_SHIELD) != 0 && self.sh_cond > 0
    }
    #[inline]
    pub fn is_rooted(&self) -> bool {
        (self.effects & (EFF_NET | EFF_ROOTED | EFF_WEB)) != 0
    }
    #[inline]
    pub fn is_stunned(&self) -> bool {
        self.stun_turns > 0 || (self.effects & EFF_STUNNED) != 0 || self.is_rider_stunned_aloft()
    }
    #[inline]
    pub fn is_sleeping(&self) -> bool {
        (self.effects & EFF_SLEEPING) != 0
    }
    #[inline]
    pub fn is_swallowed(&self) -> bool {
        (self.effects & EFF_SWALLOWED) != 0
    }
    /// `getFatigueMax` of the undead whom fatigue does not touch: their base value, whatever they carry or suffer.
    #[inline]
    pub fn has_fixed_stamina(&self) -> bool {
        self.is_undead() && !self.uses_fatigue()
    }

    #[inline]
    pub fn uses_fatigue(&self) -> bool {
        match self.undead_fatigue_rule {
            1 => true,
            2 => false,
            _ => !self.is_undead() || self.is_pale_ghost(),
        }
    }

    #[inline]
    pub(crate) fn has_live_step_quote(&self) -> bool {
        self.flags2 & FL2_LIVE_SKILLS != 0
            && self.live_step_tile >= 0
            && self.tile == self.live_step_tile
            && self.tiles_moved == self.live_tiles_moved_at_root as i8
    }

    #[inline]
    pub(super) fn terrain_cost(&self, key: u8) -> [u8; 2] {
        if let Some(&pair) = self.mv_by_type.get(((key >> 2) as usize).wrapping_sub(1)) {
            if pair[0] > 0 { return pair; }
        }
        let cls = (key & 3).min(2) as usize;
        [self.mv_ap[cls], self.mv_fat[cls]]
    }

    /// Unified `(ap, fat)` cost for `PASSING_STEP_KIND` modes (`1=Gain Ground, 2=Passing Step, 3=Move Under Cover`).
    /// When standing on the snapshotted live tile, prefers the exact live `skSlots` entry (`getActionPointCost()` /
    /// `getFatigueCost()`); otherwise computes Reforged `onAfterUpdate` (`standing_tile_cost + delta`) through
    /// `active_skill_fat_cost` so per-skill fatigue multipliers (`Decisive`/`Tempo`/`Worn Down`) stay exact.
    #[inline]
    pub fn passing_step_mode_ap_fat(&self, terr_bad: u8, mode: u8) -> (i16, i16) {
        let (ssid, ap_delta, fat_delta) = match mode {
            1 => (super::skills::SSID_GAIN_GROUND, -2i16, 0i16),
            2 => (super::skills::SSID_PASSING_STEP, -2i16, 2i16),
            _ => (super::skills::SSID_MOVE_UNDER_COVER, 0i16, 0i16),
        };
        let mv_uses_fat = self.uses_fatigue() && !self.is_uc_deathless();
        if self.has_live_step_quote() {
            if let Some(idx) = self.find_skill_slot_idx(ssid) {
                let (ap_s, fat_s) = self.slot_ap_fat_by_idx(idx);
                return (ap_s.max(0), if mv_uses_fat { fat_s.max(0) } else { 0 });
            }
        }
        let (base_ap, _) = self.step_ap_fat(terr_bad, 0);
        let eff_ap = (base_ap + ap_delta).max(0);
        let eff_fat = if mv_uses_fat {
            let mut step_base = self.terrain_cost(terr_bad)[1] as i16;
            if self.gods_gaze_new_move_stacks > 0 && step_base > 0 {
                let min_mv_fat = self.mv_fat.iter().copied().min().unwrap_or(2).max(1) as i16;
                let fat_red = (2 * i16::from(self.gods_gaze_new_move_stacks)).min((min_mv_fat - 1).max(0));
                step_base = (step_base - fat_red).max(1);
            }
            if (self.effects & EFF_SPRINT) != 0 {
                step_base = (step_base * 3 + 1) / 2;
            }
            self.active_skill_fat_cost((step_base + fat_delta).max(0))
        } else {
            0
        };
        (eff_ap, eff_fat)
    }
    #[inline]
    pub fn hp_pct(&self) -> f32 {
        (self.hp.max(0) as f32) / (self.hp_max.max(1) as f32)
    }
    /// Counts for `getSurroundedCount` of an adjacent foe. Zone of control does not matter here.
    pub fn surrounds(&self) -> bool {
        self.alive() && !self.non_combatant() && !self.is_stunned() && !self.is_sleeping() && !self.is_swallowed()
            && self.effects2 & EFF2_UC_BONE_PILE == 0 && !self.is_ranged()
    }

    /// In the grip of a tentacle or a serpent (`IsAbleToUseSkills`): he can only try to break free.
    pub fn is_captive(&self) -> bool {
        self.ensnared && self.effects & EFF_ROOTED != 0
    }

    #[inline]
    pub fn has_ground_zoc(&self) -> bool {
        !self.is_airborne() && self.has_zoc()
    }

    #[inline]
    pub fn has_air_zoc(&self) -> bool {
        self.is_airborne() && self.has_zoc()
    }

    #[inline]
    pub fn has_zoc_on_layer(&self, airborne: bool) -> bool {
        self.is_airborne() == airborne && self.has_zoc()
    }

    #[inline]
    pub fn has_zoc(&self) -> bool {
        if !self.alive()
            || self.non_combatant()
            || self.morale == MORALE_FLEEING
            || self.is_stunned()
            || self.is_sleeping()
            || self.is_swallowed()
            || self.disarm_turns > 0
            || self.lance.is_broken()
            || (self.effects2 & EFF2_UC_BONE_PILE) != 0
            || self.no_zoc
        {
            return false;
        }
        if self.is_ranged() {
            return false;
        }
        true
    }

    #[inline]
    pub fn morale_mult(&self) -> f32 {
        if self.is_undead() || self.morale == MORALE_IGNORE {
            return 1.0;
        }
        match self.morale {
            MORALE_CONFIDENT => 1.10,
            MORALE_WAVERING => 0.90,
            MORALE_BREAKING => 0.80,
            MORALE_FLEEING => 0.70,
            _ => 1.0,
        }
    }

    #[inline]
    pub fn champion_def_mult(&self) -> f32 {
        if (self.effects & EFF_CHAMPION) == 0 || self.exact_stats {
            return 1.0;
        }
        let high_def = self.base_mdef >= 20 || self.base_rdef >= 20 || (self.base_mdef >= 15 && self.base_rdef >= 15);
        if self.pale.oath_champ {
            if high_def { 1.3225 } else { 1.15 }
        } else if high_def {
            1.5625
        } else {
            1.25
        }
    }

    /// Adds a flat `MeleeDefense` / `RangedDefense` property bonus. The champion multiplier applies on top.
    pub fn add_flat_defense(&mut self, melee: i16, ranged: i16) {
        let mult = self.champion_def_mult();
        let (melee, ranged) = (f32::from(melee) * mult, f32::from(ranged) * mult);
        let shown = |a: &Self| {
            [(a.r1_mdef_unbaked, a.stat_mult[2]), (a.r1_rdef_unbaked, a.stat_mult[3])].map(|(v, m)| rf_apply_init_mult(v, m).round() as i16)
        };
        let before = shown(self);
        self.r1_mdef_unbaked += melee;
        self.r1_rdef_unbaked += ranged;
        let after = shown(self);
        self.mdef += after[0] - before[0];
        self.rdef += after[1] - before[1];
    }

    pub fn add_flat_skill(&mut self, melee: i16, ranged: i16) {
        self.r1_msk_unbaked += f32::from(melee);
        self.r1_rsk_unbaked += f32::from(ranged);
        self.msk += melee;
        self.rsk += ranged;
    }

    /// Handling gear or waiting ends what the last blow began: `perk.rf_swift_stabs`, `perk.rf_vanquisher`.
    pub fn break_rhythm(&mut self) {
        self.talents.drive.stabbing = false;
        self.talents.drive.vanquishing = false;
    }

    /// The shield's own `getMeleeDefense` / `getRangedDefense`: tired arms hold it lower.
    pub fn shield_item_defense(&self) -> (f32, f32) {
        let kept = if (self.effects & EFF_SHIELDWALL) != 0 {
            1.0
        } else {
            let pen = if (self.perks & PERK_SHIELD_MASTERY) != 0 { 0.25 } else { 0.50 };
            (1.0 - pen * (self.fat as f32) / (self.fat_max.max(1) as f32)).max(0.0)
        };
        ((f32::from(self.sh_mdef) * kept).floor(), (f32::from(self.sh_rdef) * kept).floor())
    }

    /// `getMeleeDefenseBonus` and `getRangedDefenseBonus` of the shield.
    pub fn shield_bonus(&self) -> (i32, i32) {
        if !self.has_shield() {
            return (0, 0);
        }
        let sm = if (self.perks & PERK_SHIELD_MASTERY) != 0 { 1.25 } else { 1.0 };
        let (melee, ranged) = self.shield_item_defense();
        ((melee * sm).floor() as i32, (ranged * sm).floor() as i32)
    }

    /// What a shield wall adds to the melee defense.
    pub fn shield_wall_bonus(&self, adj_sw_allies: i32) -> i32 {
        if self.effects & EFF_SHIELDWALL == 0 {
            return 0;
        }
        self.shield_bonus().0 + adj_sw_allies * 5
    }

    #[inline]
    pub fn shield_live_def(&self) -> (i32, i32) {
        if !self.has_shield() {
            return (0, 0);
        }
        let (mut md, mut rd) = self.shield_bonus();
        // Exact Reforged `rf_hooked_shield_effect.nut`: reduces shield MDef/RDef by floor(def * 0.75) (leaving 25%).
        if (self.effects & EFF_HOOKED_SHIELD) != 0 {
            md -= ((md as f32) * 0.75).floor() as i32;
            rd -= ((rd as f32) * 0.75).floor() as i32;
        }
        (md.max(0), rd.max(0))
    }

    /// Exact Reforged `bleeding_effect.nut` damage/debuff multiplier: Hold Out (0.5x) * Hyena Potion (0.5x) * Bleeder (2.0x).
    #[inline]
    pub fn rf_bleeding_mult(&self) -> f32 {
        let mut m = 1.0f32;
        if (self.perks & PERK_HOLD_OUT) != 0 { m *= 0.5; }
        if (self.effects2 & EFF2_HYENA_POTION) != 0 { m *= 0.5; }
        if (self.perks2 & PERK2_BLEEDER) != 0 { m *= 2.0; }
        m
    }

    #[inline]
    pub fn bleed_malus_mult(&self) -> f32 {
        if self.bleed_stacks <= 0 {
            return 1.0;
        }
        let bm = self.rf_bleeding_mult();
        let debuff = (2.0 * (self.bleed_stacks as f32) / (self.hp.max(1) as f32)).min(0.50) * bm;
        (1.0 - debuff).clamp(0.0, 1.0)
    }

    /// Dynamic `effects.rf_deep_impact` multiplier across all 5 stats (MSk, RSk, MDef, RDef, TotalDamage).
    #[inline]
    pub fn deep_impact_mult(&self) -> f32 {
        if (self.effects & EFF_DEEP_IMPACT) == 0 {
            return 1.0;
        }
        let pct = if self.deep_impact_pct == 0 || self.deep_impact_pct > 100 {
            85
        } else {
            self.deep_impact_pct.max(50)
        };
        (pct as f32) * 0.01
    }

    /// Gen 88 (#69): `effects.rf_grave_chill` (`1.0 - 0.15 * TurnsLeft`) across MSk/RSk/MDef/RDef.
    #[inline]
    pub fn grave_chill_mult(&self) -> f32 {
        if self.grave_chill_turns > 0 {
            (1.0 - 0.15 * (self.grave_chill_turns as f32)).max(0.10)
        } else {
            1.0
        }
    }

    /// Gen 88 (#76): `effects.shellshocked` (`1.0 - 0.05 * TurnsLeft`) across Damage/Init/Brav/MSk/RSk/MDef/RDef.
    #[inline]
    pub fn shellshocked_mult(&self) -> f32 {
        if self.shellshocked_turns > 0 {
            (1.0 - 0.05 * (self.shellshocked_turns as f32)).max(0.50)
        } else {
            1.0
        }
    }

    /// Gen 88 (#82): `perk.rf_battle_fervor` (`1.0 + 0.05 * stacks`, Confident-only) across Brav/MSk/RSk/MDef/RDef.
    #[inline]
    pub fn battle_fervor_mult(&self) -> f32 {
        if (self.perks2 & PERK2_BATTLE_FERVOR) != 0
            && self.morale == MORALE_CONFIDENT
            && self.battle_fervor_stacks > 0
        {
            1.0 + 0.05 * (self.battle_fervor_stacks.min(4) as f32)
        } else {
            1.0
        }
    }

    /// Exact Reforged `perk_rf_tempo.nut::isEnabled`: requires perk, not disarmed, sword mainhand.
    #[inline]
    pub fn is_tempo_enabled(&self) -> bool {
        (self.perks & PERK_TEMPO) != 0 && self.disarm_turns == 0 && (self.flags2 & FL2_HAS_SWORD_WEP) != 0
    }

    #[inline]
    pub fn add_gain_ground_tile(&mut self, tile: i16) {
        if tile < 0 {
            return;
        }
        let n = (self.n_gain_ground_tiles as usize).min(8);
        for i in 0..n {
            if self.gain_ground_tiles[i] == tile {
                return;
            }
        }
        if n < 8 {
            self.gain_ground_tiles[n] = tile;
            self.n_gain_ground_tiles = (n + 1) as u8;
        }
    }

    #[inline]
    pub fn clear_gain_ground_tiles(&mut self) {
        self.gain_ground_tiles = [-1; 8];
        self.n_gain_ground_tiles = 0;
    }

    #[inline]
    pub fn has_gain_ground_tile(&self, tile: i16) -> bool {
        if tile < 0 {
            return false;
        }
        let n = (self.n_gain_ground_tiles as usize).min(8);
        for i in 0..n {
            if self.gain_ground_tiles[i] == tile {
                return true;
            }
        }
        false
    }

    #[inline]
    pub fn effective_vision(&self) -> i32 {
        let g_pen = if self.poison_turns > 0 && !self.is_undead() {
            self.poison_turns as i32
        } else {
            0
        };
        ((self.vision as i32) - g_pen).max(1)
    }

    #[inline]
    pub fn effective_tgt_attr(&self) -> f32 {
        let mut t = if (self.perks & PERK_DECISIVE) != 0 && self.decisive_stacks >= 3 {
            self.tgt_attr * 1.10
        } else {
            self.tgt_attr
        };
        if (self.effects & EFF_BGP_SEAL_CENTER) != 0 {
            t *= 2.0;
        }
        t
    }

    /// Exact Reforged `rf_reach.nut`: halves effective reach when rooted (`ReachMult = 0.5`),
    /// adds `rf_sweeping_strikes` (+3), `rf_whirling_death`, `rf_phalanx`, subtracts `rf_rattled` (-3),
    /// and zeroes when disarmed or unable to AoO (ranged).
    #[inline]
    pub fn effective_reach(&self, phalanx_allies: i32) -> i32 {
        self.effective_reach_with(phalanx_allies, 0)
    }

    /// `extra` corrects the riding bonus inside `reach` for one attack.
    #[inline]
    pub fn effective_reach_with(&self, phalanx_allies: i32, extra: i32) -> i32 {
        if !self.alive() || self.non_combatant() || self.disarm_turns > 0 || self.is_ranged() || self.lance.is_broken() {
            return 0;
        }
        let mut r = (self.reach as i32) + extra + (self.whirling_death_stacks as i32);
        if (self.effects & EFF_SWEEPING_ACTIVE) != 0 {
            r += 3;
        }
        if self.rattled_turns > 0 || (self.effects & EFF_RATTLED) != 0 {
            r -= 3;
        }
        if (self.perks2 & PERK2_PHALANX) != 0 && phalanx_allies > 0 {
            r += phalanx_allies;
        }
        if (self.effects2 & EFF2_TRIP_ARTIST) != 0 {
            let has_net = (self.flags2 & FL2_HAS_OFFHAND_NET) != 0
                || (self.skills & SK_THROW_NET) != 0;
            let cur_trip = if has_net && self.wep_reach > 0 && self.wep_reach < 4 {
                (4 - self.wep_reach) as i32
            } else {
                0
            };
            r += cur_trip - (self.root_trip_reach_bonus as i32);
        }
        if self.is_rooted() {
            r = ((r as f32) * 0.5).floor() as i32;
        }
        r.max(0)
    }

    /// `actor.getInitiative`: fatigue and lost stamina come off after the multiplier.
    #[inline]
    pub fn stat_initiative(&self) -> f32 {
        self.initiative_at_fatigue(self.fat)
    }

    #[inline]
    pub(crate) fn initiative_at_fatigue(&self, fatigue: i16) -> f32 {
        let base = if self.has_r1_init_unbaked != 0
            && (self.r1_init_base as f32 - self.r1_init_unbaked.round()).abs() < 1.0
        {
            self.r1_init_unbaked
        } else {
            self.r1_init_base as f32
        };
        let value = (base + self.initiative_points()) * (self.initiative_mult() * self.init_mult)
            - (fatigue as f32) * self.fatigue_to_initiative()
            - self.init_loss;
        if self.exact_init { value.round() } else { value }
    }

    /// `FatigueToInitiativeRate`.
    #[inline]
    pub fn fatigue_to_initiative(&self) -> f32 {
        if self.is_uc_deathless() {
            return 0.0;
        }
        if self.exact_init {
            return self.init_rate;
        }
        let mut rate = 1.0f32;
        if (self.perks & PERK_RELENTLESS) != 0 { rate *= 0.50; }
        if (self.perks2 & PERK2_SKIRMISHER) != 0 { rate *= 0.50; }
        rate
    }

    /// `Initiative` points of the effects that come and go.
    fn initiative_points(&self) -> f32 {
        let mut v = 0.0f32;
        if self.is_tempo_enabled() { v += (self.tempo_stacks as f32) * 15.0; }
        if (self.perks2 & PERK2_UNSTOPPABLE) != 0 { v += (self.unstoppable_stacks as f32) * 10.0; }
        if self.poison_turns > 0 && !self.is_undead() { v -= 10.0 * (self.poison_turns as f32); }
        if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 { v += if self.possess_will > 0 { 30.0 } else { 50.0 }; }
        if self.infusion_turns > 0 || (self.effects & EFF_INFUSED) != 0 { v += 30.0; }
        if self.curse_turns > 0 || (self.effects & EFF_CURSED) != 0 { v -= 50.0; }
        if (self.effects & EFF_ONSLAUGHT) != 0 { v += 20.0; }
        if (self.effects2 & EFF2_FEINT_HASTE) != 0 { v += 30.0; }
        if (self.effects2 & EFF2_NINE_LIVES_BUFF) != 0 { v += 15.0; }
        if self.is_sleeping() { v -= 100.0; }
        if self.holy_wrath_known { v += self.wrath_init * f32::from(self.holy_wrath); }
        v
    }

    /// `DamageArmorMult` of the wrath stacks won or spent since the snapshot.
    pub fn wrath_armor_mult(&self) -> f32 {
        if !self.holy_wrath_known {
            return 1.0;
        }
        let of = |stacks: u8| 1.0 + self.wrath_armor * f32::from(stacks);
        of(self.holy_wrath) / of(self.wrath_root)
    }

    /// `InitiativeMult` of the effects that come and go.
    fn initiative_mult(&self) -> f32 {
        let mut m = self.bleed_malus_mult() * self.shellshocked_mult() * self.ensnared_mult(0.55, 0.65);
        if self.pale.malaise { m *= 0.50; }
        if (self.perks & PERK_DECISIVE) != 0 && self.decisive_stacks >= 1 { m *= 1.15; }
        if (self.perks2 & PERK2_BLOODLUST) != 0 && self.bloodlust_stacks > 0 {
            m *= 1.0 + 0.15 * (self.bloodlust_stacks as f32);
        }
        if self.daze_turns > 0 { m *= 0.75; }
        if self.stagger_turns > 0 { m *= 0.50; }
        if self.has_insects() { m *= 0.50; }
        if self.distracted_turns > 0 || (self.effects & EFF_DISTRACTED) != 0 { m *= 0.65; }
        if (self.perks2 & PERK2_CALCULATED_STRIKES) != 0 { m *= 0.80; }
        if (self.effects2 & EFF2_WORN_DOWN) != 0 { m *= 0.90; }
        m
    }

    #[inline]
    fn has_insects(&self) -> bool {
        self.insects_turns > 0 || (self.effects & EFF_INSECTS) != 0
    }

    /// The factor of each thing that holds the actor in place; webs always halve.
    fn ensnared_mult(&self, net: f32, rooted: f32) -> f32 {
        let mut m = 1.0f32;
        if (self.effects & EFF_NET) != 0 { m *= net; }
        if (self.effects & EFF_ROOTED) != 0 && !self.ensnared { m *= rooted; }
        if (self.effects & EFF_WEB) != 0 { m *= 0.50; }
        m
    }

    /// `effects.dazed` also takes a quarter of the stamina.
    pub fn daze(&mut self, turns: i8) {
        if self.daze_turns == 0 && (self.effects & EFF_DAZED) == 0 {
            self.scale_stamina(0.75);
        }
        self.daze_turns = self.daze_turns.max(turns);
        self.effects |= EFF_DAZED;
    }

    pub fn undaze(&mut self) {
        if self.daze_turns > 0 || (self.effects & EFF_DAZED) != 0 {
            self.scale_stamina(1.0 / 0.75);
        }
        self.daze_turns = 0;
        self.effects &= !EFF_DAZED;
    }

    /// `getFatigueMax` after another factor on `StaminaMult`.
    fn scale_stamina(&mut self, factor: f32) {
        if !self.has_fixed_stamina() {
            let before = self.whole_stamina();
            self.stam_mult *= factor;
            self.fat_max += self.whole_stamina() - before;
        }
    }

    pub fn whole_stamina(&self) -> i16 {
        (self.stamina * self.stam_mult + 1e-3).floor() as i16
    }

    /// Fatigue from being struck (`actor.onDamageReceived`); `dealt` is the attack's `FatigueDealtPerHitMult`.
    pub fn tire_struck(&mut self, dealt: f32) {
        self.tire_expected(dealt, 0.0);
    }

    /// Fatigue from evading a melee attack (`actor.onMissed`). Shield experts recover it at once.
    pub fn tire_evading(&mut self) {
        self.tire_expected(0.0, 1.0);
    }

    /// Both at once, for expected values.
    pub fn tire_expected(&mut self, struck: f32, evaded: f32) {
        let evaded = if (self.perks & PERK_SHIELD_MASTERY) == 0 { evaded } else { 0.0 };
        self.tire(5.0 * struck * self.fat_struck_mult + 2.0 * evaded * self.fat_evade_mult);
    }

    /// Fatigue that a skill sets outright (`setFatigue`): even those who never tire carry it.
    pub fn add_fatigue(&mut self, amount: i16) {
        if !self.is_uc_deathless() {
            self.fat = (self.fat + amount).min(self.fat_max);
        }
    }

    /// `applyFatigueDamage(target, 10)` of every skill that shoves somebody.
    pub fn tire_by_shove(&mut self) {
        self.add_fatigue((10.0 * self.fatigue_effect_mult()).round() as i16);
    }

    pub fn shed_fatigue(&mut self, amount: i16) {
        if !self.is_uc_deathless() {
            self.fat = (self.fat - amount).max(0);
        }
    }

    fn tire(&mut self, amount: f32) {
        if !self.is_uc_deathless() && self.uses_fatigue() {
            let total = (f32::from(self.fat) + amount * self.fat_effect_mult() * self.fat_left_mult).round() as i16;
            self.fat = total.min(self.fat_max).max(0);
        }
    }

    #[inline]
    pub fn effective_bravery(&self) -> f32 {
        self.effective_bravery_with_delta(0.0)
    }

    #[inline]
    pub fn effective_bravery_with_delta(&self, flat_delta: f32) -> f32 {
        let mut b = (self.brav as f32) + flat_delta;
        if self.hold_steady_turns > 0 || (self.effects & EFF_HOLD_STEADY) != 0 {
            b += 10.0;
        }
        if (self.effects2 & EFF2_NINE_LIVES_BUFF) != 0 {
            b += 15.0;
        }
        if self.crus_blessed_turns > 0 {
            b += 20.0;
        }
        if self.crus_zeal_turns > 0 {
            b += 17.0;
        }
        rf_apply_init_mult(b, self.bravery_mult() * self.brav_mult)
    }

    /// `BraveryMult` of the effects that come and go.
    fn bravery_mult(&self) -> f32 {
        let mut m = self.battle_fervor_mult() * self.shellshocked_mult() * self.bleed_malus_mult();
        // Low morale saps Resolve; confidence does not raise it.
        m *= self.morale_mult().min(1.0);
        if (self.perks & PERK_DECISIVE) != 0 && self.decisive_stacks >= 1 {
            m *= 1.15;
        }
        if (self.perks2 & PERK2_BLOODLUST) != 0 && self.bloodlust_stacks > 0 {
            m *= 1.0 + 0.15 * (self.bloodlust_stacks as f32);
        }
        m
    }

    /// `FatigueEffectMult`: `perk.rf_decisive`, `perk.rf_tempo`, `effects.rf_worn_down`.
    pub fn fatigue_effect_mult(&self) -> f32 {
        let mut mult = 1.0f32;
        if (self.perks & PERK_DECISIVE) != 0 && self.decisive_stacks >= 2 {
            mult *= 0.85;
        }
        if self.is_tempo_enabled() && self.tempo_fat_stacks > 0 {
            mult *= (1.0 - 0.05 * (self.tempo_fat_stacks as f32)).max(0.0);
        }
        mult * self.fat_effect_mult()
    }

    /// The part of a skill's price that a live quote is corrected for: `fat_effect_mult` and the rush of battle.
    #[inline]
    pub fn skill_fat_mult(&self) -> f32 {
        self.fat_effect_mult() * self.talents.drive.rush_mult()
    }

    /// `FatigueEffectMult` of `effects.rf_worn_down` and `effects.rf_grieving_malaise`: skills, steps and blows.
    #[inline]
    pub fn fat_effect_mult(&self) -> f32 {
        let mut worn = if (self.effects2 & EFF2_WORN_DOWN) != 0 { 1.1f32 } else { 1.0 };
        if self.front.active(super::frontier::WARCRY) && self.front.first(super::frontier::WARCRY) {worn*=0.8;}
        let vessel = if self.vessel(0) { 0.7f32 } else { 1.0 };
        if self.pale.malaise { worn * 1.2 * vessel } else { worn * vessel }
    }

    /// `effects.bgp_vessel` of `kind`: 0 the ascetic body, 1 the silent hunt, 2 the blood rite.
    #[inline]
    pub fn vessel(&self, kind: i8) -> bool {
        (self.effects & EFF_BGP_VESSEL) != 0 && self.vessel_kind == kind
    }

    /// `DamageReceivedTotalMult` of the ascetic body.
    #[inline]
    pub fn vessel_received(&self) -> f32 {
        if self.vessel(0) { 1.0 - 0.02 * f32::from(self.vessel_tier.clamp(0, 6)) } else { 1.0 }
    }

    /// `IsImmuneToZoneOfControl`.
    #[inline]
    pub fn ignores_zoc(&self) -> bool {
        self.pale.followers & FOLLOWER_IGNORE_ZOC != 0 || self.vessel(1) || self.zoc_pass
    }

    /// Exact BB/Reforged `skill.getFatigueCost()` from unrounded multiplicative base (`base_fat`):
    /// multiplies ONLY the multiplicative base by `FatigueEffectMult` (`perk.rf_decisive` 0.85x,
    /// `perk.rf_tempo`, `effects.rf_worn_down` 1.1x), adds flat `flat_add` OUTSIDE the product,
    /// rounds to 1 decimal place (`roundToDec(x, 1)`), then takes `ceil`.
    #[inline]
    pub fn active_skill_fat_cost_f32_with_add(&self, base_fat: f32, flat_add: i16) -> i16 {
        let base_c = base_fat.max(0.0);
        if base_c <= 0.0 && flat_add <= 0 {
            return 0;
        }
        let mult = self.fatigue_effect_mult() * self.talents.drive.rush_mult();
        let raw = base_c * mult + (flat_add as f32);
        let rounded = (raw * 10.0).round() / 10.0;
        rounded.ceil().max(0.0) as i16
    }

    /// Exact BB/Reforged `skill.getFatigueCost()`: multiplies ONLY the multiplicative base (`base_fat`)
    /// by `FatigueEffectMult` (`perk.rf_decisive` 0.85x, `perk.rf_tempo`, `effects.rf_worn_down` 1.1x)
    /// and adds flat `flat_add` (`FatigueOnSkillUse + SkillCostAdjustments.FatigueAdjust`) OUTSIDE the product.
    #[inline]
    pub fn active_skill_fat_cost_with_add(&self, base_fat: i16, flat_add: i16) -> i16 {
        if base_fat <= 0 && flat_add <= 0 {
            return 0;
        }
        let mult = self.fatigue_effect_mult() * self.talents.drive.rush_mult();
        if (mult - 1.0).abs() > 1e-4 {
            let raw = (base_fat.max(0) as f32) * mult + (flat_add as f32);
            let rounded = (raw * 10.0).round() / 10.0;
            rounded.ceil().max(0.0) as i16
        } else {
            (base_fat.max(0) + flat_add).max(0)
        }
    }

    /// Exact `pale_heavy_stomp.nut::getStompDamage`: `floor(hpMax / 4.0) + armorWeight`
    /// where `armorWeight` is the sum of `abs(item.getStaminaModifier())` across Head & Body armor
    /// (falls back to `floor((head_arm_max + body_arm_max) * 0.10)` when legacy payloads omit `armWt`).
    #[inline]
    pub fn pale_heavy_stomp_damage(&self) -> f32 {
        let wt = if self.armor_weight >= 0 {
            self.armor_weight as f32
        } else {
            ((self.head_arm_max.max(0) as f32 + self.body_arm_max.max(0) as f32) * 0.10).floor()
        };
        ((self.hp_max.max(0) as f32) / 4.0).floor() + wt
    }

    /// Exact Reforged `perk.rf_decisive` (2+ stacks: 0.85x), `perk.rf_tempo` (locked `tempo_fat_stacks`),
    /// and `effects.rf_worn_down` (#95: 1.1x FatigueEffectMult), keeping actor flat `skill_fat_add` outside the product.
    #[inline]
    pub fn active_skill_fat_cost(&self, base_fat: i16) -> i16 {
        self.active_skill_fat_cost_with_add(base_fat, self.skill_fat_add as i16)
    }

    /// Reforged `perk.rf_second_wind`: waiting recovers AP up to `min(4, dynamic_ap_max())` even when last in queue.
    #[inline]
    pub fn can_second_wind_wait(&self) -> bool {
        (self.perks & PERK_SECOND_WIND) != 0
            && self.wait_spent == 0
            && self.ap < 4i16.min(self.dynamic_ap_max())
    }

    /// Single-actor turn-loop continuation condition (A2: decouples `ap >= 2` for ANY affordable 0/1-AP action,
    /// including Adrenaline, Bestial Vigor, Opportunist primed throw, Dynamic Duo select, Cheap Trick, Sprint, Seal,
    /// Second Wind wait, 0-AP moves, or any usable affordable live `SkillSlot`).
    #[inline]
    pub fn can_continue_turn(&self) -> bool {
        if self.is_sleeping() || self.is_swallowed() || (self.effects2 & EFF2_UC_BONE_PILE) != 0 || self.cut_short == CutShort::Stopped {
            return false;
        }
        if self.ap >= 2 || self.can_second_wind_wait() {
            return true;
        }
        if (self.passing_step_ready != 0
            && (self.skills & SK_PASSING_STEP) != 0
            && !self.is_rooted()
            && !self.has_shield())
            || (self.n_gain_ground_tiles > 0
                && (self.tac_abil_mask & TAC_RF_GAIN_GROUND) != 0
                && !self.is_rooted())
            || (self.move_under_cover_ready != 0
                && (self.tac_abil_mask & TAC_RF_MOVE_UNDER_COVER) != 0
                && !self.is_rooted())
            || (self.ap >= 0 && (self.tac_abil_mask & TAC_BGP_SEAL_ANY) != 0)
            || (self.ap >= 0 && (self.tac_abil_mask & TAC_RF_BESTIAL_VIGOR) != 0 && self.bestial_vigor_spent == 0)
            || (self.ap >= 0 && (self.tac_abil_mask & TAC_DYNAMIC_DUO_SELECT) != 0 && self.duo_partner_uid < 0)
            || (self.ap >= 0
                && (self.perks2 & PERK2_OPPORTUNIST) != 0
                && self.opp_primed != 0
                && (self.flags & FL_IS_THROW) != 0
                && self.ammo > 0)
            || (self.ap >= 1 && (self.skills & SK_ADRENALINE) != 0 && (self.effects & EFF_ADRENALINE) == 0)
            || (self.ap >= 0
                && (self.tac_abil_mask & TAC_CHEAP_TRICK) != 0
                && self.cheap_trick_spent == 0
                && (self.effects & EFF_CHEAP_TRICK) == 0)
            || (self.ap >= 0
                && (self.tac_abil_mask & TAC_RF_SPRINT) != 0
                && (self.effects & EFF_SPRINT) == 0)
            || (self.ap >= 0
                && self.has_free_offhand_skill_ready()
                && (self.has_shield()
                    || (self.skills & SK_THROW_NET) != 0
                    || (self.bomb_mask & BOMB_ANY_MASK) != 0))
        {
            return true;
        }
        let n = (self.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
        for i in 0..n {
            let sl = &self.skill_slots[i];
            if sl.ssid == super::skills::SSID_NONE
                || sl.ssid == super::skills::SSID_RECOVER
                || sl.ssid == super::skills::SSID_PASSING_STEP
                || sl.ssid == super::skills::SSID_GAIN_GROUND
                || sl.ssid == super::skills::SSID_MOVE_UNDER_COVER
            {
                continue;
            }
            if (sl.flags & super::skills::SSLOT_FL_LIVE_CHECKED) != 0
                && (sl.flags & super::skills::SSLOT_FL_USABLE) == 0
                && self.used_skill == 0
                && self.tiles_moved == (self.live_tiles_moved_at_root as i8)
            {
                continue;
            }
            let (ap_c, fat_c) = self.slot_ap_fat_by_idx(i);
            if ap_c <= self.ap && self.can_afford_skill_fat(fat_c) {
                return true;
            }
        }
        false
    }

    /// Exact Reforged 0.9.3 `special.double_grip` bonuses baked into `(melee_mult, dir_add, head_chance)`
    /// for an actor holding a 1H melee weapon with an empty offhand (or mid-search `FL2_GAINED_DOUBLE_GRIP`).
    /// Used to unbake weapon double-grip leakage from non-weapon body attacks (`pale_heavy_stomp`, `pale_rending_pounce`).
    #[inline]
    pub fn double_grip_bonuses(&self) -> (f32, f32, i32) {
        if (self.flags2 & FL2_GAINED_DOUBLE_GRIP) != 0 {
            return self.double_grip_of_weapon();
        }
        if self.disarm_turns != 0
            || self.is_2h()
            || self.is_ranged()
            || self.has_shield()
            || (self.flags2 & FL2_HAS_OFFHAND_NET) != 0
            || self.pri_is_wep == 0
            || self.lance.held
        {
            return (1.0, 0.0, 0);
        }
        let (mm, da, ha) = self.double_grip_of_weapon();
        // Guard against over-unbaking synthetic unit-test actors whose `melee_mult`/`dir_add` never had double_grip baked in.
        let eff_mm = if mm > 1.0 && self.melee_mult >= mm - 0.02 { mm } else { 1.0 };
        let eff_da = if da > 0.0 && self.dir_add >= da - 0.02 { da } else { 0.0 };
        let eff_ha = if ha > 0 && (eff_mm > 1.0 || eff_da > 0.0) { ha } else { 0 };
        (eff_mm, eff_da, eff_ha)
    }

    /// `special.double_grip` with a dagger: defense against those who act after him in the round.
    pub fn dagger_grip_guard(&self) -> f32 {
        let acted = self.turn_started != 0 || self.is_turn_done != 0;
        if self.flags2 & FL2_HAS_DAGGER_WEP == 0 || !acted || self.double_grip_bonuses().0 <= 1.0 {
            return 0.0;
        }
        // The initiative of his properties, which fatigue does not lower.
        let rested = (self.stat_initiative() + f32::from(self.fat) * self.fatigue_to_initiative()).floor();
        (rested * 0.1).floor().max(0.0)
    }

    /// Reach and fatigue factor of `special.double_grip` for the weapon in hand. The type order is the skill's own.
    pub fn double_grip_handling(&self) -> (i8, f32) {
        let has = |flag: u32| self.flags2 & flag != 0;
        let cleaver = self.flags & FL_HAS_CLEAVER_WEP != 0;
        if self.wep_is_axe != 0 || has(FL2_HAS_DAGGER_WEP) {
            (0, 1.0)
        } else if has(FL2_HAS_FLAIL_WEP) {
            (1, 1.0)
        } else if has(FL2_HAS_HAMMER_WEP) {
            (0, 0.75)
        } else if has(FL2_HAS_MACE_WEP) {
            (0, 1.0)
        } else if has(FL2_HAS_SPEAR_WEP) {
            (1, 1.0)
        } else if has(FL2_HAS_SWORD_WEP) {
            // Southern swords (also cleavers) and fencing swords have their own bonus instead.
            (0, if cleaver || self.flags2 & FL2_FENCING_SWORD != 0 { 1.0 } else { 0.66 })
        } else if cleaver {
            (0, 0.75)
        } else {
            (0, 1.0)
        }
    }

    /// `onTurnEnd` of `effects.withered` and `effects.chilled`, whose weight the live values contain.
    pub fn recover_from_withering(&mut self) {
        if self.withered_turns > 0 {
            let left = |turns: i8| 1.0 - 0.25 * f32::from(turns);
            let gain = left(self.withered_turns - 1) / left(self.withered_turns);
            self.withered_turns -= 1;
            self.dmg_tot_mult *= gain;
            self.init_mult *= gain;
            self.fat_max = (f32::from(self.fat_max) * gain).round() as i16;
            self.fat_rec += 5;
        }
        if self.chilled_turns > 0 {
            self.chilled_turns -= 1;
            let last = i16::from(self.chilled_turns == 0);
            self.ap_max += 1 + last;
            self.add_init_base(20 + 10 * last);
        }
    }

    /// `effects.withered`: two turns as a rule.
    pub fn wither(&mut self) {
        let turns = self.status_turns(2).min(3);
        let more = turns - self.withered_turns;
        if more <= 0 {
            return;
        }
        let left = |turns: i8| 1.0 - 0.25 * f32::from(turns);
        let loss = left(turns) / left(self.withered_turns);
        self.withered_turns = turns;
        self.dmg_tot_mult *= loss;
        self.init_mult *= loss;
        self.fat_max = (f32::from(self.fat_max) * loss).round() as i16;
        self.fat_rec -= 5 * i16::from(more);
    }

    /// `effects.chilled` begins: fewer action points and less initiative, both back bit by bit.
    pub fn chill(&mut self) {
        if self.chilled_turns == 0 {
            self.chilled_turns = self.status_turns(2);
            let turns = i16::from(self.chilled_turns);
            self.ap_max -= 1 + turns;
            self.ap = self.ap.min(self.ap_max);
            self.add_init_base(-(10 + 20 * turns));
        }
    }

    /// Percent chance to shake off a new status. Daze, stun, stagger, withering, distraction and grave chill are
    /// physical; their scripts roll the 50% of general resistance and then the 33% on top of it.
    pub fn status_resistance(&self, physical: bool) -> f32 {
        let any = self.perks2 & PERK2_STATUS_RES != 0;
        match physical {
            true if self.perks2 & PERK2_PHYS_STATUS_RES != 0 => 33.0,
            true if any => 16.5,
            false if any => 50.0,
            _ => 0.0,
        }
    }

    /// What `special.double_grip` adds for the weapon in hand: `(damage multiplier, direct damage, head chance)`.
    pub fn double_grip_of_weapon(&self) -> (f32, f32, i32) {
        if self.wep_is_axe != 0 {
            (1.15, 0.15, 20)
        } else if (self.flags2 & FL2_HAS_DAGGER_WEP) != 0 {
            (1.25, 0.0, 0)
        } else if (self.flags2 & FL2_HAS_FLAIL_WEP) != 0 {
            (1.10, 0.20, 10)
        } else if (self.flags2 & FL2_HAS_HAMMER_WEP) != 0 {
            (1.25, 0.0, 0)
        } else if (self.flags2 & FL2_HAS_MACE_WEP) != 0 {
            (1.20, 0.0, 0)
        } else if (self.flags2 & FL2_HAS_SPEAR_WEP) != 0 {
            (1.10, 0.10, 0)
        } else if (self.flags2 & FL2_HAS_SWORD_WEP) != 0 {
            if (0..(self.n_skill_slots as usize).min(MAX_SKILL_SLOTS))
                .any(|i| (self.skill_slots[i].sec_flags16() & crate::state::SEC_FL_LUNGE) != 0)
            {
                (1.0, 0.25, 0)
            } else if (self.flags & FL_HAS_CLEAVER_WEP) != 0 {
                (1.25, 0.0, 0)
            } else {
                (1.10, 0.20, 0)
            }
        } else if (self.flags & FL_HAS_CLEAVER_WEP) != 0 {
            (1.30, 0.0, 0)
        } else if self.melee_mult >= 1.24 || self.flags2 & FL2_GAINED_DOUBLE_GRIP != 0 {
            (1.25, 0.0, 0)
        } else {
            (1.0, 0.0, 0)
        }
    }

    #[inline]
    pub fn effective_initiative(&self) -> f32 {
        self.stat_initiative() + self.init_order + self.order_points()
    }

    /// Per-attack properties, not permanent or displayed base skill.
    #[inline]
    pub fn fangs_bonus(&self) -> i32 {
        if self.fangs_ready { 15 } else { 0 }
    }

    /// Live TurnOrderInitiative is integral. A controlled 185 + 40 became
    /// 168 after waiting. Fatigue recovery occurs after the queue is built.
    #[inline]
    pub(crate) fn next_order(&self, fatigue: i16, wait: bool, extra: f32) -> f32 {
        if self.tier_last_next && self.stagger_turns > 0 { return -100000.0; }
        let value = self.initiative_at_fatigue(fatigue) + self.init_order + self.order_points() + extra;
        if (wait || self.waited_last_round != 0 || self.wait_spent != 0) && self.perks & PERK_RELENTLESS == 0 {
            (value * 0.75).trunc()
        } else { value.trunc() }
    }

    /// `InitiativeForTurnOrderAdditional` of the effects that come and go.
    pub fn order_points(&self) -> f32 {
        let mut v = 0.0f32;
        if (self.effects & EFF_COVERED_BY_ALLY) != 0 { v += 5000.0; }
        if (self.effects & EFF_ADRENALINE) != 0 { v += 2000.0; }
        if self.morale == MORALE_FLEEING { v -= 1000.0; }
        v
    }

    #[inline]
    pub fn dodge_bonus(&self) -> i32 {
        if (self.perks & PERK_DODGE) == 0 || self.morale == MORALE_FLEEING || self.is_stunned() {
            return 0;
        }
        (self.stat_initiative().max(0.0) * 0.15).floor() as i32
    }

    #[inline]
    pub fn skill_mult(&self) -> f32 {
        let mut m = self.morale_mult();
        if (self.effects & EFF_CHAMPION) != 0 {
            m *= 1.15;
        }
        if self.overwhelm_stacks > 0 {
            m *= (1.0 - 0.10 * (self.overwhelm_stacks as f32)).max(0.30);
        }
        m
    }

    /// A two-handed axe of a state without a skill list: its plain attack stands in for the split.
    pub fn splits_unlisted(&self) -> bool {
        self.pri_is_split_man != 0 && self.flags2 & FL2_LIVE_SKILLS == 0
    }

    /// `MeleeSkillMult` / `RangedSkillMult`. Grave chill scales the value itself.
    #[inline]
    pub fn skill_factor(&self, melee: bool) -> f32 {
        self.tracked_skill_mult() * self.stat_mult[usize::from(!melee)]
    }

    fn tracked_skill_mult(&self) -> f32 {
        let mut m = self.skill_mult() * self.deep_impact_mult() * self.shellshocked_mult() * self.battle_fervor_mult();
        if (self.effects & EFF_DENTED_ARMOR) != 0 {
            m *= 0.90;
        }
        if self.has_insects() {
            m *= 0.50;
        }
        m
    }

    #[inline]
    pub fn effective_msk_float(&self) -> f32 {
        self.raw_msk() * self.skill_factor(true)
    }

    #[inline]
    pub fn effective_rsk_float(&self) -> f32 {
        self.raw_rsk() * self.skill_factor(false)
    }

    /// `MeleeSkill` before its multiplier.
    #[inline]
    pub fn raw_msk(&self) -> f32 {
        let mut v = self.r1_msk_unbaked - f32::from(self.weaken_penalty) - self.soul.blind_penalty() - self.talents.skill_penalty();
        v += 10.0 * f32::from(self.beast.rite);
        if self.wight_order {
            v += 10.0;
        }
        if (self.effects & EFF_ONSLAUGHT) != 0 {
            v += 10.0;
        }
        if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 {
            v += if self.possess_will > 0 {
                (self.possess_will / 5) as f32
            } else {
                15.0
            };
        }
        if self.curse_turns > 0 || (self.effects & EFF_CURSED) != 0 {
            v -= 10.0;
        }
        if (self.effects2 & EFF2_COVERING_ALLY) != 0 {
            v -= 15.0;
        }
        if (self.effects2 & EFF2_NECRO_SURGE) != 0 {
            v += 5.0;
        }
        if self.crus_blessed_turns > 0 {
            v += self.effective_blessed_msk() as f32;
        }
        if self.crus_prayer_turns > 0 {
            v += 15.0;
        }
        if self.crus_fervor_turns > 0 {
            v += 9.0;
        }
        v * self.grave_chill_mult()
    }

    #[inline]
    pub fn effective_msk(&self) -> i32 {
        (self.effective_msk_float() + 1e-6).floor().max(5.0) as i32
    }

    /// `RangedSkill` before its multiplier.
    #[inline]
    pub fn raw_rsk(&self) -> f32 {
        let mut v = self.r1_rsk_unbaked - f32::from(self.weaken_penalty) - self.soul.blind_penalty() - self.talents.skill_penalty();
        v += 10.0 * f32::from(self.beast.rite.max(0));
        if self.curse_turns > 0 || (self.effects & EFF_CURSED) != 0 {
            v -= 10.0;
        }
        if (self.effects2 & EFF2_COVERING_ALLY) != 0 {
            v -= 15.0;
        }
        if (self.effects2 & EFF2_NECRO_SURGE) != 0 {
            v += 5.0;
        }
        v * self.grave_chill_mult()
    }

    #[inline]
    pub fn effective_rsk(&self) -> i32 {
        (self.effective_rsk_float() + 1e-6).floor().max(5.0) as i32
    }

    /// `MeleeDefenseMult` / `RangedDefenseMult` of the effects that come and go. Grave chill scales the value itself.
    fn defense_mult(&self, melee: bool) -> f32 {
        let mut m = self.morale_mult() * self.deep_impact_mult() * self.shellshocked_mult() * self.battle_fervor_mult();
        if self.has_insects() {
            m *= 0.50;
        }
        m *= self.ensnared_mult(if melee { 0.75 } else { 0.55 }, 0.65);
        m.max(0.05)
    }

    #[inline]
    pub fn effective_mdef(&self, adj_sw_allies: i32) -> i32 {
        self.mdef_against(adj_sw_allies, 0.0, 1.0)
    }

    /// `getMeleeDefense` with `extra` points and the multiplier `scale` of the moment.
    pub fn mdef_against(&self, adj_sw_allies: i32, extra: f32, scale: f32) -> i32 {
        if self.is_sleeping() {
            return 0;
        }
        let v = self.avenged(self.raw_mdef(adj_sw_allies));
        let mult = self.defense_mult(true) * self.stat_mult[2] * scale;
        let extra = extra + self.unchilled_defense(true);
        ((rf_apply_init_mult(v * self.grave_chill_mult() + extra, mult) * 10.0).round() * 0.1 + 1e-3).floor() as i32
    }

    /// `racial.pale_mounted` comes last and escapes the grave chill: what the chill must not take from it.
    fn unchilled_defense(&self, melee: bool) -> f32 {
        if !self.mount.riding {
            return 0.0;
        }
        (if melee { f32::from(self.mount.baked_def) } else { -10.0 }) * (1.0 - self.grave_chill_mult())
    }

    /// `effects.pale_crusader_vengeance` adds 3% per stack to the finished defense.
    fn avenged(&self, v: f32) -> f32 {
        let share = 0.03 * f32::from(self.talents.vengeance);
        if v > 0.0 { v + (v * share).floor() } else { v }
    }

    /// Takes the vengeance of the root out of the defenses that already contain it.
    pub(super) fn unbake_vengeance(&mut self) {
        if self.talents.vengeance == 0 {
            return;
        }
        let excess = |a: &Self, v: f32| {
            let miss = |k: &f32| (a.avenged(v - k) - v).abs();
            (0..=(v.max(0.0) as i32)).map(|k| k as f32).min_by(|x, y| miss(x).total_cmp(&miss(y))).unwrap_or(0.0)
        };
        let (melee, ranged) = (excess(self, self.raw_mdef(0)), excess(self, self.raw_rdef(0)));
        self.r1_mdef_unbaked -= melee;
        self.r1_rdef_unbaked -= ranged;
    }

    fn raw_mdef(&self, adj_sw_allies: i32) -> f32 {
        let mut v = self.r1_mdef_unbaked + (self.reach_adv_stacks as f32) * 5.0
            - f32::from(self.weaken_penalty) + self.pale.melee_defense_modifier()
            + 10.0 * f32::from(self.beast.rite.min(0));
        // A shield lost since the root leaves with its defense.
        v += (self.shield_live_def().0 - i32::from(self.r1_sh_mdef)) as f32;
        if (self.perks & PERK_DODGE) != 0 {
            v += (self.dodge_bonus() - self.r1_dodge_bonus as i32) as f32;
        }
        if (self.perks & PERK_SURVIVAL_INSTINCT) != 0 {
            let si = (self.si_miss_stacks as f32) * 2.0 + (self.si_hit_stacks as f32) * 5.0;
            v += si * self.champion_def_mult();
        }
        if self.from_all_sides_stacks > 0 {
            v -= 5.0 * (self.from_all_sides_stacks as f32);
        }
        if (self.effects & EFF_PALE_BOUND_SOUL) != 0 {
            v -= 10.0;
        }
        if self.hold_steady_turns > 0 || (self.effects & EFF_HOLD_STEADY) != 0 {
            v += 10.0;
        }
        if (self.effects & EFF_MUSHROOMS) != 0 {
            v -= 15.0;
        }
        if self.flight.is_eagle_marked() {
            v -= 10.0;
        }
        if self.crus_indicted_turns > 0 || (self.effects & EFF_CRUS_INDICTED) != 0 {
            v -= 22.0;
        }
        if self.crus_sanctified_turns > 0 {
            v -= 7.0;
        }
        if (self.effects2 & EFF2_COVERING_ALLY) != 0 {
            v -= 15.0;
        }
        if (self.effects2 & EFF2_FEINT_GUARD) != 0 {
            v += 15.0;
        }
        if (self.effects2 & EFF2_NINE_LIVES_BUFF) != 0 {
            v += 15.0;
        }
        if (self.effects2 & EFF2_TAUNTED) != 0 && self.taunt_def_pen > 0 {
            v -= self.taunt_def_pen as f32;
        }
        if (self.effects & EFF_SHIELDWALL) != 0 && self.has_shield() {
            let sm = if (self.perks & PERK_SHIELD_MASTERY) != 0 { 1.25 } else { 1.0 };
            let dm = self.champion_def_mult();
            let sw_b = (((self.sh_mdef as f32 * sm).floor() + (adj_sw_allies * 5) as f32) * dm).floor();
            v += sw_b + self.fortified_wall();
        }
        if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 {
            v += self.possessed_defense();
        }
        v
    }

    #[inline]
    pub fn effective_rdef(&self, adj_sw_allies: i32) -> i32 {
        self.rdef_against(adj_sw_allies, 0.0, 1.0)
    }

    /// `getRangedDefense` with `extra` points and the multiplier `scale` of the moment.
    pub fn rdef_against(&self, adj_sw_allies: i32, extra: f32, scale: f32) -> i32 {
        if self.is_sleeping() || self.effects & EFF_BGP_SEAL_VANGUARD != 0 && !self.has_shield() {
            return 0;
        }
        let v = self.avenged(self.raw_rdef(adj_sw_allies));
        let mult = self.defense_mult(false) * self.stat_mult[3] * scale;
        let extra = extra + self.unchilled_defense(false);
        ((rf_apply_init_mult(v * self.grave_chill_mult() + extra, mult) * 10.0).round() * 0.1 + 1e-3).floor() as i32
    }

    /// `trait.pale_co_fortification` behind a shield wall.
    fn fortified_wall(&self) -> f32 {
        if self.talents.has(Talent::OathFortified) { (5.0 * self.champion_def_mult()).floor() } else { 0.0 }
    }

    fn raw_rdef(&self, adj_sw_allies: i32) -> f32 {
        let mut v = self.r1_rdef_unbaked;
        v += (self.shield_live_def().1 - i32::from(self.r1_sh_rdef)) as f32;
        if (self.perks & PERK_DODGE) != 0 {
            v += (self.dodge_bonus() - self.r1_dodge_bonus as i32) as f32;
        }
        if (self.perks & PERK_SURVIVAL_INSTINCT) != 0 {
            let si = (self.si_miss_stacks as f32) * 2.0 + (self.si_hit_stacks as f32) * 5.0;
            v += si * self.champion_def_mult();
        }
        if self.from_all_sides_stacks > 0 {
            v -= 5.0 * (self.from_all_sides_stacks as f32);
        }
        if self.hold_steady_turns > 0 || (self.effects & EFF_HOLD_STEADY) != 0 {
            v += 10.0;
        }
        if (self.effects & EFF_MUSHROOMS) != 0 {
            v -= 15.0;
        }
        if self.flight.is_eagle_marked() {
            v -= 10.0;
        }
        if self.crus_indicted_turns > 0 || (self.effects & EFF_CRUS_INDICTED) != 0 {
            v -= 22.0;
        }
        if (self.effects2 & EFF2_COVERING_ALLY) != 0 {
            v -= 15.0;
        }
        if (self.effects2 & EFF2_NINE_LIVES_BUFF) != 0 {
            v += 15.0;
        }
        if (self.effects2 & EFF2_TAUNTED) != 0 && self.taunt_def_pen > 0 {
            v -= self.taunt_def_pen as f32;
        }
        if (self.effects & EFF_SHIELDWALL) != 0 && self.has_shield() {
            let sm = if (self.perks & PERK_SHIELD_MASTERY) != 0 { 1.25 } else { 1.0 };
            let dm = self.champion_def_mult();
            let sw_b = (((self.sh_rdef as f32 * sm).floor() + (adj_sw_allies * 5) as f32) * dm).floor();
            v += sw_b + self.fortified_wall();
        }
        if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 {
            v += self.possessed_defense();
        }
        v
    }

    /// True when Reforged `perk.inspiring_presence` is active on this actor
    /// (`IsForceEnabled == true` or holding a banner weapon).
    #[inline]
    pub fn has_inspiring_presence_active(&self) -> bool {
        self.inspiring_presence >= 2
            || (self.inspiring_presence == 1 && (self.flags2 & FL2_HAS_BANNER) != 0)
    }

    #[inline]
    pub fn dynamic_ap_max(&self) -> i16 {
        if self.ap_max==0 {return 0;}
        let tempo_ap = if self.is_tempo_enabled() { self.tempo_ap_bonus as i16 } else { 0 };
        let unst_ap = if (self.perks2 & PERK2_UNSTOPPABLE) != 0 { self.unstoppable_stacks as i16 } else { 0 };
        let mut m = self.ap_max - i16::from(self.elem.frozen)
            + (self.vigilant_ap_bonus as i16)
            + (self.frenzy_ap_bonus as i16)
            + (self.inspiring_ap_bonus as i16)
            + unst_ap
            + tempo_ap;
        if (self.effects & EFF_GRAFT_TENDON) != 0 {
            m += 2;
        }
        if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 {
            m += self.possessed_ap();
        }
        if self.infusion_turns > 0 || (self.effects & EFF_INFUSED) != 0 {
            m += 2;
        }
        if self.crus_prayer_turns > 0 {
            m += 3;
        }
        if self.curse_turns > 0 || (self.effects & EFF_CURSED) != 0 {
            m = (m - 1).max(2);
        }
        if (self.undead_poison_turns > 0 || (self.effects & EFF_UNDEAD_POISON) != 0) && !self.is_undead() {
            m = (m - 2).max(2);
        }
        if (self.corpse_poison_turns > 0 || (self.effects2 & EFF2_PALE_CORPSE_POISON) != 0) && !self.is_undead() {
            m = (m - 2).max(2);
        }
        if self.poison_turns > 0 && !self.is_undead() {
            m = (m - (self.poison_turns as i16)).max(2);
        }
        if (self.effects2 & EFF2_BESTIAL_VIGOR) != 0 {
            m += 3;
        }
        if (self.effects2 & EFF2_UC_FUNERAL_SHROUDS) != 0 {
            m = (m - 2).max(2);
        }
        if self.beast.rite < 0 && self.beast.sac_ap_pen > 0 {
            m = (m - i16::from(self.beast.sac_ap_pen)).max(2);
        }
        m
    }

    /// Centralized Gen 88 (#20 & U1-U3) live-state unbaking: call ONLY AFTER every perk, effect, turn counter, and skill slot is parsed.
    /// Inverts live-baked AP max, terrain movement costs, initiative, bravery, MSk/RSk/MDef/RDef, Dodge, Vision, FatRec, Reach, and Shield baselines
    /// so `dynamic_ap_max()`, `step_ap_fat()`, `stat_initiative()`, `effective_*()` match live stats at root with ZERO double-counting.
    /// Loads the live damage properties (`dmgM`) and takes out every factor that combat applies on
    /// its own while the matching effect lasts.
    pub fn load_damage_properties(&mut self, v: &[serde_json::Value]) {
        let n = |i: usize, default: f32| v.get(i).and_then(|x| x.as_f64()).map_or(default, |x| x as f32);
        let mut total = 1.0f32;
        total *= self.shellshocked_mult() * self.deep_impact_mult();
        if self.effects & EFF_DENTED_ARMOR != 0 { total *= 0.80; }
        if self.pale.numb_turns > 0 { total *= 0.75; }
        if self.has_leader_echo() { total *= 1.08; }
        if self.crus_fervor_turns > 0 { total *= 1.13; }
        if self.curse_turns > 0 || self.effects & EFF_CURSED != 0 { total *= 0.80; }
        if (self.undead_poison_turns > 0 || self.effects & EFF_UNDEAD_POISON != 0) && !self.is_undead() { total *= 0.85; }
        if self.kf_turns > 0 { total *= 1.25; }
        if self.perks & PERK_DECISIVE != 0 && self.decisive_stacks >= 3 { total *= 1.15; }
        if self.effects & EFF_DISTRACTED != 0 || self.distracted_turns > 0 { total *= 0.65; }
        if self.effects & EFF_DAZED != 0 || self.daze_turns > 0 { total *= 0.75; }
        if self.effects & EFF_WEB != 0 { total *= 0.50; }
        total *= self.soul.kills_mult() * self.standing_talent_mult();
        if self.soul.totem_on { total *= 1.08; }
        if self.soul.totem_hex > 0 { total *= 0.90; }
        self.dmg_tot_mult = n(0, 1.0) / total;
        self.dmg_reg_mult = 1.0;
        self.melee_mult = n(1, 1.0) / (self.soul.chosen_mult(self.hp, self.hp_max) * self.standing_melee_mult());
        self.ranged_mult = n(2, 1.0);
        self.dir_add = n(3, 0.0) - if self.vessel(1) { 0.15 } else { 0.0 };
        self.dir_melee_add = n(4, 0.0);
        self.dir_ranged_add = n(5, 0.0);

        let mut received = self.vessel_received();
        if self.effects & EFF_BGP_SEAL_CENTER != 0 { received *= 0.90; }
        if self.crus_light_shield_turns > 0 { received *= 0.85; }
        if self.crus_blessed_turns > 0 { received *= 0.83; }
        if self.crus_zeal_turns > 0 { received *= 0.90; }
        if self.crusader_aura_tier == 4 { received *= 0.95; }
        if self.soul.cleric_on { received *= 0.95; }
        received *= self.talents.stacks_received();
        if self.possessed_turns > 0 || self.effects & EFF_POSSESSED != 0 { received *= self.possessed_received_mult(); }
        if self.effects & EFF_PALE_GRAVE_BLADE != 0 { received *= 1.10; }
        if self.effects & EFF_INDOMITABLE != 0 { received *= 0.50; }
        received *= self.bark_shield_mult();
        self.recv_tot = n(6, 1.0) / received.max(0.01);
        self.recv_reg = n(7, 1.0);
        self.recv_arm = n(8, 1.0);
        self.recv_melee = n(9, 1.0);
        self.recv_ranged = n(10, 1.0);
        self.recv_direct = n(11, 1.0);
        self.head_mult = n(12, 1.5);
        self.def_ri = n(14, 0.0) as i8;
        // Combat adds the shield's share for duelists itself.
        let duelist = if self.perks & PERK_DUELIST != 0 && self.has_shield() { self.def_ri } else { 0 };
        self.off_ri = n(13, 0.0) as i8 - duelist;
        self.body_recv = [n(15, 1.0), n(16, 1.0), n(17, 1.0)];
        self.dir_factor = n(18, 1.0);
    }

    /// `racial.schrat`: the shield it grows takes 70% of all damage while it holds.
    pub(super) fn bark_shield_mult(&self) -> f32 {
        if self.hide == Hide::Schrat && self.has_shield() { 0.3 } else { 1.0 }
    }

    /// Factor on all damage taken, apart from the effects that combat applies on its own.
    pub fn taken_mult(&self) -> f32 {
        self.recv_tot * self.bark_shield_mult()
    }

    /// `effects.berserker_rage`: +1 damage, Resolve and Initiative and -2% damage taken per stack.
    pub fn add_rage(&mut self, change: i16) {
        let old = i16::from(self.berserk_rage_stacks);
        let new = (old + change).clamp(0, 200);
        let taken = |stacks: i16| (1.0 - 0.02 * f32::from(stacks)).max(0.3);
        self.berserk_rage_stacks = new as u8;
        self.dmg_min += new - old;
        self.dmg_max += new - old;
        self.brav += new - old;
        self.add_init_base(new - old);
        self.recv_tot *= taken(new) / taken(old);
        if new > 0 {
            self.effects |= EFF_BERSERKER_RAGE;
        } else {
            self.effects &= !EFF_BERSERKER_RAGE;
        }
    }

    fn possessed_defense(&self) -> f32 {
        if self.possess_will > 0 { 6.0 } else { 10.0 }
    }

    /// Both effects set the underlying allowance to twelve before other AP bonuses.
    fn possessed_ap(&self) -> i16 {
        POSSESSED_AP - self.ap_max
    }

    /// Action points of the zombie under a possession the client reports: 6, or 7 for the better armed.
    fn zombie_ap(&self) -> i16 {
        if self.flags2 & (FL2_ZOMBIE_KNIGHT | FL2_ZOMBIE_HERO) != 0 { 7 } else { 6 }
    }

    /// `effects.possessed_undead`: -25%, or the caster's Will in this mod's own version.
    pub fn possessed_received_mult(&self) -> f32 {
        if self.possess_will > 0 {
            1.0 - ((self.possess_will as f32) * 0.25 - 5.0).clamp(0.0, 15.0) * 0.01
        } else {
            0.75
        }
    }

    pub fn unbake_live_actor_stats(
        &mut self,
        has_live_ap_max: bool,
        has_live_mvc: bool,
        has_live_vis: bool,
        has_live_fat_rec: bool,
        has_base_fat_rec: bool,
        has_live_reach: bool,
    ) {
        // 1. Unbake AP max (`getActionPointsMax()` already includes active buffs/debuffs in live payloads)
        if has_live_ap_max {
            let mut ap_u = self.ap_max;
            if self.infusion_turns > 0 || (self.effects & EFF_INFUSED) != 0 { ap_u -= 2; }
            if self.crus_prayer_turns > 0 { ap_u -= 3; }
            if (self.effects & EFF_GRAFT_TENDON) != 0 { ap_u -= 2; }
            if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 {
                ap_u -= if self.possess_will > 0 && self.flags & FL_IS_ZOMBIE == 0 { 3 } else { POSSESSED_AP - self.zombie_ap() };
            }
            if (self.effects2 & EFF2_BESTIAL_VIGOR) != 0 { ap_u -= 3; }
            if self.curse_turns > 0 || (self.effects & EFF_CURSED) != 0 { ap_u += 1; }
            if (self.undead_poison_turns > 0 || (self.effects & EFF_UNDEAD_POISON) != 0) && !self.is_undead() {
                ap_u += 2;
            }
            if (self.corpse_poison_turns > 0 || (self.effects2 & EFF2_PALE_CORPSE_POISON) != 0) && !self.is_undead() {
                ap_u += 2;
            }
            if self.poison_turns > 0 && !self.is_undead() {
                ap_u += self.poison_turns as i16;
            }
            if self.is_tempo_enabled() && self.tempo_ap_bonus > 0 {
                ap_u -= self.tempo_ap_bonus as i16;
            }
            if self.vigilant_ap_bonus > 0 {
                ap_u -= self.vigilant_ap_bonus as i16;
            }
            if self.frenzy_ap_bonus > 0 {
                ap_u -= self.frenzy_ap_bonus as i16;
            }
            if self.inspiring_ap_bonus > 0 {
                ap_u -= self.inspiring_ap_bonus as i16;
            }
            if (self.perks2 & PERK2_UNSTOPPABLE) != 0 && self.unstoppable_stacks > 0 {
                ap_u -= self.unstoppable_stacks as i16;
            }
            if (self.effects2 & EFF2_UC_FUNERAL_SHROUDS) != 0 {
                ap_u += 2;
            }
            if self.beast.rite < 0 && self.beast.sac_ap_pen > 0 {
                ap_u += i16::from(self.beast.sac_ap_pen);
            }
            self.ap_max = ap_u.max(2);
        }

        // 1b. Unbake Vision (goblin poison -n), FatRec (U2/U3: bloodlust mult, corpse poison -5, sanguine curse -3), and Reach
        if has_live_vis && self.poison_turns > 0 && !self.is_undead() {
            self.vision = ((self.vision as i16) + (self.poison_turns as i16)).clamp(1, 16) as i8;
        }
        if has_base_fat_rec {
            // `baseFatRec` is `cp.FatigueRecoveryRate` (pre-Bloodlust multiplier, still has flat -5/-3 debuffs)
            let mut fr = self.fat_rec;
            if (self.corpse_poison_turns > 0 || (self.effects2 & EFF2_PALE_CORPSE_POISON) != 0) && !self.is_undead() {
                fr += 5;
            }
            if self.sanguine_turns > 0 || (self.effects2 & EFF2_SANGUINE_CURSE) != 0 {
                fr += 3;
            }
            self.fat_rec = fr.clamp(0, 80);
        } else if has_live_fat_rec {
            let mut fr = self.fat_rec;
            // U3: invert `floor(base * (1 + 0.15 * bloodlust_stacks))` before restoring flat debuffs
            if (self.perks2 & PERK2_BLOODLUST) != 0 && self.bloodlust_stacks > 0 {
                let bm = 1.0 + 0.15 * (self.bloodlust_stacks as f32);
                fr = (((fr as f32) + 0.999) / bm).floor() as i16;
            }
            if (self.corpse_poison_turns > 0 || (self.effects2 & EFF2_PALE_CORPSE_POISON) != 0) && !self.is_undead() {
                fr += 5;
            }
            if self.sanguine_turns > 0 || (self.effects2 & EFF2_SANGUINE_CURSE) != 0 {
                fr += 3;
            }
            self.fat_rec = fr.clamp(0, 80);
        }
        // Of whoever is held down, disarmed or has a broken lance, the packet gives the reach of the weapon apart.
        let held_down = self.raw_reach >= 0 && (self.is_rooted() || self.disarm_turns > 0 || self.lance.is_broken());
        if has_live_reach && (self.disarm_turns == 0 || held_down) && !self.is_ranged() {
            let mut r_u = match self.reach as i32 {
                _ if held_down => self.raw_reach as i32,
                reach if self.is_rooted() => reach * 2,
                reach => reach,
            };
            r_u -= self.whirling_death_stacks as i32;
            if (self.effects & EFF_SWEEPING_ACTIVE) != 0 {
                r_u -= 3;
            }
            if self.rattled_turns > 0 || (self.effects & EFF_RATTLED) != 0 {
                r_u += 3;
            }
            self.reach = r_u.clamp(0, 60) as i8;
        }

        // 2. Unbake per-terrain movement AP/Fat costs (`mvC` from `getActionPointCosts` / `getFatigueCosts`)
        if has_live_mvc {
            let has_inf = self.infusion_turns > 0 || (self.effects & EFF_INFUSED) != 0;
            let has_tend = (self.effects & EFF_GRAFT_TENDON) != 0;
            let has_knee = self.knee_arrow_turns > 0 || (self.effects & EFF_KNEE_ARROW) != 0;
            let has_spr = (self.effects & EFF_SPRINT) != 0;
            let gc_add = self.grave_chill_turns.max(0) as i16;
            let me = *self;
            let unbaked = |[ap, fat]: [u8; 2]| {
                if ap == 0 {
                    return [ap, fat];
                }
                let mut base_fat = fat;
                let mut ap_k = ap as i16;
                if has_spr { ap_k += 1; }
                if (me.effects2 & EFF2_UC_FUNERAL_SHROUDS) != 0 { ap_k -= 2; }
                if has_knee { ap_k -= 2; }
                if gc_add > 0 { ap_k -= gc_add; }
                if has_tend { ap_k += 1; }
                if has_inf { ap_k += 1; }
                let base_ap = ap_k.clamp(1, 8) as u8;
                if me.uses_fatigue() {
                    base_fat = (((base_fat as f32) / me.step_fatigue_mult()).round() as i32).clamp(0, 40) as u8;
                }
                [base_ap, base_fat]
            };
            for k in 0..3 {
                [self.mv_ap[k], self.mv_fat[k]] = unbaked([self.mv_ap[k], self.mv_fat[k]]);
                let foot = &mut self.mount.foot;
                [foot.mv_ap[k], foot.mv_fat[k]] = unbaked([foot.mv_ap[k], foot.mv_fat[k]]);
            }
            for pair in self.mv_by_type.iter_mut().chain(&mut self.mount.foot.mv_by_type) {
                *pair = unbaked(*pair);
            }
        }

        // 3. Unbake Initiative (`stat_initiative()` inverse)
        let known = self.initiative_mult().max(0.05);
        let raw = if self.exact_init {
            self.init_mult = split_mult(self.init_mult, known);
            self.r1_init_unbaked
        } else {
            (self.init as f32 + (self.fat as f32) * self.fatigue_to_initiative()) / known
        };
        self.set_init_base(raw - self.initiative_points());
        self.root_fat_effect = self.skill_fat_mult();
        if (self.perks2 & PERK2_UNSTOPPABLE) != 0 && self.unstoppable_stacks > 0 {
            self.base_init = self.base_init.saturating_sub(10 * (self.unstoppable_stacks as i16));
        }

        // 4. Unbake Bravery (`effective_bravery()` inverse)
        let known = self.bravery_mult().max(0.05);
        let mut br_u = if self.exact_init {
            self.brav_mult = split_mult(self.brav_mult, known);
            self.brav as f32
        } else {
            rf_unbake_init_mult(self.brav as f32, known)
        };
        if (self.effects2 & EFF2_NINE_LIVES_BUFF) != 0 { br_u -= 15.0; }
        if self.hold_steady_turns > 0 || (self.effects & EFF_HOLD_STEADY) != 0 { br_u -= 10.0; }
        if self.crus_blessed_turns > 0 { br_u -= 20.0; }
        if self.crus_zeal_turns > 0 { br_u -= 17.0; }
        // One-time root unbake for Radiant Scepter +6 Bravery aura (#163); refresh_dynamic_auras() re-applies live.
        if self.rad_scep_aura_applied {
            br_u -= 6.0;
            self.rad_scep_aura_applied = false;
        }
        if self.champ_brav_baked > 0.0 {
            br_u -= self.champ_brav_baked;
            self.champ_brav_baked = 0.0;
        }
        if self.druid_aura_baked {
            br_u -= 10.0;
            self.druid_aura_baked = false;
        }
        if self.dav_res_applied[0] > 0 {
            br_u -= f32::from(self.dav_res_applied[0]);
            self.dav_res_applied[0] = 0;
        }
        self.brav = br_u.round().clamp(1.0, 2000.0) as i16;

        // 5. Record Dodge & live Shield root anchors AFTER all effects (including EFF_HOOKED_SHIELD) are known
        if (self.perks & PERK_DODGE) != 0 && self.morale != MORALE_FLEEING && !self.is_stunned() {
            self.r1_dodge_bonus = ((self.init.max(0) as f32) * 0.15).floor() as i16;
        } else {
            self.r1_dodge_bonus = 0;
        }
        if self.has_shield() {
            let (sh_m0, sh_r0) = self.shield_live_def();
            self.r1_sh_mdef = sh_m0 as i16;
            self.r1_sh_rdef = sh_r0 as i16;
        } else {
            self.r1_sh_mdef = 0;
            self.r1_sh_rdef = 0;
        }

        // 6. Unbake MSk / RSk / MDef / RDef (`effective_*()` exact inverse)
        let unchill = 1.0 / self.grave_chill_mult().max(0.10);
        let tracked = [self.tracked_skill_mult(), self.tracked_skill_mult(), self.defense_mult(true), self.defense_mult(false)];
        if self.exact_stats {
            for (left, known) in self.stat_mult.iter_mut().zip(tracked) {
                *left = split_mult(*left, known.max(0.05));
            }
        } else {
            let sk_m = tracked[0].max(0.15);
            self.r1_msk_unbaked = f32::from(self.msk) / sk_m;
            self.r1_rsk_unbaked = f32::from(self.rsk) / sk_m;
            self.r1_mdef_unbaked = rf_unbake_init_mult(self.mdef.into(), tracked[2]);
            self.r1_rdef_unbaked = rf_unbake_init_mult(self.rdef.into(), tracked[3]);
        }
        let poss_msk = if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 {
            if self.possess_will > 0 { (self.possess_will / 5) as f32 } else { 15.0 }
        } else {
            0.0
        };
        let sf_n = self.sf_applied_n as i32;
        let sf_arch = (self.effects2 & EFF2_SCOURGE_FORM_ARCHER) != 0;
        let sf_msk_sub = if sf_n > 0 && !sf_arch { 2 * sf_n } else { 0 };
        let sf_rsk_sub = if sf_n > 0 && sf_arch { 2 * sf_n } else { 0 };
        let def_m = self.champion_def_mult();
        let jade_msk_sub = if self.jade_aura_applied { 4 } else { 0 };
        let jade_rsk_sub = if self.jade_aura_applied { 4 } else { 0 };
        let aura_mdef_sub = (sf_msk_sub + if self.jade_aura_applied { 3 } else { 0 }) as f32 * def_m;
        self.r1_msk_unbaked = self.r1_msk_unbaked * unchill
            + f32::from(self.weaken_penalty)
            + self.soul.blind_penalty()
            + self.talents.skill_penalty()
            - if self.wight_order { 10.0 } else { 0.0 }
            - if (self.effects & EFF_ONSLAUGHT) != 0 { 10.0 } else { 0.0 }
            + if self.curse_turns > 0 || (self.effects & EFF_CURSED) != 0 { 10.0 } else { 0.0 }
            + if (self.effects2 & EFF2_COVERING_ALLY) != 0 { 15.0 } else { 0.0 }
            - if (self.effects2 & EFF2_NECRO_SURGE) != 0 { 5.0 } else { 0.0 }
            - (self.effective_blessed_msk() as f32)
            - if self.crus_prayer_turns > 0 { 15.0 } else { 0.0 }
            - if self.crus_fervor_turns > 0 { 9.0 } else { 0.0 }
            - (sf_msk_sub + jade_msk_sub) as f32
            - poss_msk
            - 10.0 * f32::from(self.beast.rite);
        self.r1_rsk_unbaked = self.r1_rsk_unbaked * unchill
            + f32::from(self.weaken_penalty)
            + self.soul.blind_penalty()
            + self.talents.skill_penalty()
            + if self.curse_turns > 0 || (self.effects & EFF_CURSED) != 0 { 10.0 } else { 0.0 }
            + if (self.effects2 & EFF2_COVERING_ALLY) != 0 { 15.0 } else { 0.0 }
            - if (self.effects2 & EFF2_NECRO_SURGE) != 0 { 5.0 } else { 0.0 }
            - (sf_rsk_sub + jade_rsk_sub) as f32
            - 10.0 * f32::from(self.beast.rite.max(0));

        let mut md_u = (self.r1_mdef_unbaked - self.unchilled_defense(true)) * unchill;
        if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 { md_u -= self.possessed_defense(); }
        if (self.effects & EFF_SHIELDWALL) != 0 && self.has_shield() {
            let sm = if (self.perks & PERK_SHIELD_MASTERY) != 0 { 1.25 } else { 1.0 };
            let dm = self.champion_def_mult();
            md_u -= ((self.sh_mdef as f32 * sm).floor() * dm).floor() + self.fortified_wall();
        }
        if (self.effects2 & EFF2_TAUNTED) != 0 && self.taunt_def_pen > 0 { md_u += self.taunt_def_pen as f32; }
        if (self.effects2 & EFF2_NINE_LIVES_BUFF) != 0 { md_u -= 15.0; }
        if (self.effects2 & EFF2_FEINT_GUARD) != 0 { md_u -= 15.0; }
        if (self.effects2 & EFF2_COVERING_ALLY) != 0 { md_u += 15.0; }
        if self.crus_indicted_turns > 0 || (self.effects & EFF_CRUS_INDICTED) != 0 { md_u += 22.0; }
        if self.crus_sanctified_turns > 0 { md_u += 7.0; }
        if (self.effects & EFF_MUSHROOMS) != 0 { md_u += 15.0; }
        if self.hold_steady_turns > 0 || (self.effects & EFF_HOLD_STEADY) != 0 { md_u -= 10.0; }
        if (self.effects & EFF_PALE_BOUND_SOUL) != 0 { md_u += 10.0; }
        if self.from_all_sides_stacks > 0 { md_u += 5.0 * (self.from_all_sides_stacks as f32); }
        let dav_mdef_sub = self.dav_res_applied[1];
        self.r1_mdef_unbaked = md_u
            + f32::from(self.weaken_penalty)
            - self.pale.melee_defense_modifier()
            - 10.0 * f32::from(self.beast.rite.min(0))
            - aura_mdef_sub
            - f32::from(dav_mdef_sub);
        if dav_mdef_sub != 0 {
            self.mdef -= dav_mdef_sub;
            self.dav_res_applied[1] = 0;
        }
        if sf_n > 0 || self.jade_aura_applied {
            // Keep raw panel fields aligned with one-time aura unbaking; refresh_dynamic_auras() re-adds live values.
            self.msk = (self.msk as i32 - sf_msk_sub - jade_msk_sub) as i16;
            self.rsk = (self.rsk as i32 - sf_rsk_sub - jade_rsk_sub) as i16;
            self.mdef -= aura_mdef_sub.round() as i16;
            self.sf_applied_n = 0;
            self.jade_aura_applied = false;
        }

        let mut rd_u = (self.r1_rdef_unbaked - self.unchilled_defense(false)) * unchill;
        if self.possessed_turns > 0 || (self.effects & EFF_POSSESSED) != 0 { rd_u -= self.possessed_defense(); }
        if (self.effects & EFF_SHIELDWALL) != 0 && self.has_shield() {
            let sm = if (self.perks & PERK_SHIELD_MASTERY) != 0 { 1.25 } else { 1.0 };
            let dm = self.champion_def_mult();
            rd_u -= ((self.sh_rdef as f32 * sm).floor() * dm).floor() + self.fortified_wall();
        }
        if (self.effects2 & EFF2_TAUNTED) != 0 && self.taunt_def_pen > 0 { rd_u += self.taunt_def_pen as f32; }
        if (self.effects2 & EFF2_NINE_LIVES_BUFF) != 0 { rd_u -= 15.0; }
        if (self.effects2 & EFF2_COVERING_ALLY) != 0 { rd_u += 15.0; }
        if self.crus_indicted_turns > 0 || (self.effects & EFF_CRUS_INDICTED) != 0 { rd_u += 22.0; }
        if (self.effects & EFF_MUSHROOMS) != 0 { rd_u += 15.0; }
        if self.flight.is_eagle_marked() { rd_u += 10.0; }
        if self.hold_steady_turns > 0 || (self.effects & EFF_HOLD_STEADY) != 0 { rd_u -= 10.0; }
        if self.from_all_sides_stacks > 0 { rd_u += 5.0 * (self.from_all_sides_stacks as f32); }
        self.r1_rdef_unbaked = rd_u;
    }
}
