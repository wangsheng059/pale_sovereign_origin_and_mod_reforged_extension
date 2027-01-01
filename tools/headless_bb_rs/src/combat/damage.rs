//! Armor, direct damage and expected damage calculations.

use super::profile::{AttackProfile, deathblow_applies, find_ranged_cover_blocker};
use super::ghost::{pale_attack_mult, pale_direct_bonus};
use super::mount::{fire_chance, mount_attack_mult, share_hit, strike_damage};
use super::soul::soul_received_mult;
use super::talents;
use crate::hex::surrounded_count;
use crate::state::*;

/// Gen 88 (#80): Exact `perk_rf_bear_down.nut` 8-status eligibility check.
#[inline]
pub fn target_has_bear_down_status(tgt: &FlatActor) -> bool {
    tgt.is_stunned()
        || tgt.daze_turns > 0
        || tgt.stagger_turns > 0
        || tgt.rattled_turns > 0
        || tgt.is_rooted()
        || tgt.is_sleeping()
        || (tgt.effects & (EFF_STUNNED | EFF_DAZED | EFF_RATTLED | EFF_NET | EFF_SLEEPING | EFF_STAGGERED | EFF_ROOTED | EFF_WEB)) != 0
}

/// Gen 88 (#81): Exact `perk_rf_bone_breaker.nut` 5-status eligibility check.
#[inline]
pub fn target_has_bone_breaker_status(tgt: &FlatActor) -> bool {
    tgt.is_stunned()
        || tgt.is_sleeping()
        || tgt.is_rooted()
        || (tgt.effects & (EFF_SLEEPING | EFF_STUNNED | EFF_NET | EFF_WEB | EFF_ROOTED)) != 0
}

/// Gen 88 (#94): Exact `perk_rf_leverage.nut` check (`+20` head chance on non-ranged attack at exact `dist == 2`
/// when `IsForceEnabled` or `!disarmed && 2H weapon && weapon_max_range == 2`).
#[inline]
pub fn leverage_applies(b: &FlatBattleState, atk_uid: usize, tgt_uid: usize, prof: &AttackProfile) -> bool {
    let atk = &b.actors[atk_uid];
    let tgt = &b.actors[tgt_uid];
    if prof.is_ranged
        || (atk.perks2 & PERK2_LEVERAGE) == 0
        || atk.tile < 0
        || tgt.tile < 0
        || b.map.tile_dist(atk.tile, tgt.tile) != 2
    {
        return false;
    }
    if (atk.effects2 & EFF2_LEVERAGE_FORCED) != 0 {
        return true;
    }
    if atk.disarm_turns > 0 || !atk.is_2h() || atk.pri_is_wep == 0 {
        return false;
    }
    let rmax = if atk.wep_max_r > 0 { atk.wep_max_r } else { atk.pri_max_r.max(0) as u8 };
    rmax == 2
}

/// Gen 88 (#85): Exact `perk_rf_between_the_ribs.nut` multiplier (`1.0 + 0.10 * getSurroundedCount()`),
/// returning `1.0` unless melee Dagger Piercing attack vs target not immune to surrounding.
#[inline]
pub fn between_the_ribs_mult(b: &FlatBattleState, atk_uid: usize, tgt_uid: usize, prof: &AttackProfile) -> f32 {
    let atk = &b.actors[atk_uid];
    let tgt = &b.actors[tgt_uid];
    if prof.is_ranged
        || (atk.perks2 & PERK2_BETWEEN_THE_RIBS) == 0
        || ((atk.flags2 & FL2_HAS_DAGGER_WEP) == 0 && !prof.is_spider_bite)
        || (tgt.perks & PERK_UNDERDOG) != 0
        || (tgt.perks2 & PERK2_IMM_SURROUND) != 0
    {
        return 1.0;
    }
    let has_sdmg = (prof.dmg_meta & SDMG_KNOWN) != 0;
    let is_pierce = if prof.is_spider_bite {
        // Spiders have the perk without its demands.
        true
    } else if has_sdmg {
        (prof.dmg_meta & SDMG_PIERCING) != 0
    } else {
        atk.pri_is_pierce != 0 || prof.is_puncture
    };
    if !is_pierce {
        return 1.0;
    }
    let sc = (surrounded_count(b, tgt_uid) - 1).max(0);
    if sc > 0 {
        1.0 + 0.10 * (sc as f32)
    } else {
        1.0
    }
}

/// `racial.spider`: twice the direct damage against anyone in a web.
pub(super) fn webbed_prey_mult(tgt: &FlatActor, prof: &AttackProfile) -> f32 {
    if prof.is_spider_bite && tgt.effects & EFF_WEB != 0 { 2.0 } else { 1.0 }
}

/// Exact Reforged `onDamageReceived` (Armor + HP resolution) matching `engine.py:calc_hit_damage_received`.
#[inline]
pub fn calc_hit_damage_received(
    tgt: &FlatActor,
    atk: &FlatActor,
    prof: &AttackProfile,
    is_head: bool,
    raw_reg: f32,
    raw_arm: f32,
    dir_frac: f32,
) -> (i32, i32) {
    calc_hit_damage_received_opts(tgt, atk, prof, is_head, raw_reg, raw_arm, dir_frac, true, 1.0)
}

/// One hit after every multiplier of the defender, before armor and hitpoints are resolved.
#[derive(Copy, Clone, Debug, Default)]
pub(super) struct ReceivedHit {
    pub armor: f32,
    /// Regular damage before the target's own multipliers.
    pub raw: f32,
    pub arm: f32,
    pub reg: f32,
    pub direct: f32,
    /// `direct` times the received multiplier, not capped.
    pub pierce: f32,
    pub total: f32,
    /// `[armor, hitpoints, direct]` factors that come from damage-reduction perks.
    pub perk: [f32; 3],
}

impl ReceivedHit {
    /// `M.getUnperkedHit`: `(hitpoints, armor wear)` of a body hit without those perks.
    pub fn unperked(&self, hp: i32, wear: i32, fixed: bool) -> (i32, i32) {
        let [arm, reg, dir] = self.perk.map(|m| m.max(0.01));
        let mut wear = wear;
        let mut remaining = if self.direct < 1.0 { self.armor.floor() - wear as f32 } else { 0.0 };
        if self.direct < 1.0 {
            let armor = remaining + wear as f32;
            wear = wear.max(armor.min((self.arm / arm).floor()) as i32);
            remaining = armor - wear as f32;
        }
        let regular = self.reg / reg;
        let pierce = self.pierce / dir;
        let mut damage = (regular * pierce - remaining * 0.10).max(0.0);
        if remaining <= 0.0 || self.direct >= 1.0 {
            damage += (regular * (1.0 - pierce).max(0.0) - wear as f32).max(0.0);
        }
        let whole = if fixed && remaining <= 0.0 && pierce < 1.0 { damage.floor() } else { damage.round() };
        (hp.max(whole as i32), wear)
    }
}

#[inline]
pub(super) fn receive_hit(
    tgt: &FlatActor,
    atk: &FlatActor,
    prof: &AttackProfile,
    is_head: bool,
    raw_reg: f32,
    raw_arm: f32,
    dir_frac: f32,
    extra_recv_mult: f32,
) -> ReceivedHit {
    let mummy_cov = tgt.is_uc_mummy_part_covered(is_head);
    let cur_arm = if mummy_cov {
        tgt.uc_mummy_shell[usize::from(is_head)].max(0) as f32
    } else if is_head {
        tgt.head_arm as f32
    } else {
        tgt.body_arm as f32
    };
    let arm_tot = (tgt.body_arm + tgt.head_arm) as f32 + (tgt.uc_mummy_wraps_armor() as f32);

    let mut ob_tot = 1.0f32;
    let mut ob_reg = 1.0f32;
    let mut ob_arm = 1.0f32;
    let mut ob_dir = tgt.recv_direct;
    let mut perk = if tgt.mount.riding { tgt.mount.perk_recv } else { [1.0; 3] };
    if !is_head {
        ob_tot *= tgt.body_recv[usize::from(prof.is_ranged)];
        ob_dir *= tgt.body_recv[2];
    }

    if tgt.is_uc_deathless() && tgt.uc_form == 2 && (prof.sec_flags & SEC_FL_FLAMING_ARROWS) != 0 {
        ob_tot *= 1.25;
    }
    if mummy_cov {
        ob_tot *= 0.75;
    }
    if (tgt.perks & PERK_BATTLE_FORGED) != 0 {
        let forged = (1.0 - 0.0005 * arm_tot).max(0.0);
        ob_arm *= forged;
        perk[0] *= forged;
    }
    if (tgt.perks & PERK_NIMBLE) != 0 && !mummy_cov {
        ob_reg *= tgt.nimble_hp;
        ob_arm *= tgt.nimble_arm;
        perk[0] *= tgt.nimble_arm;
        perk[1] *= tgt.nimble_hp;
    }
    let spirit = super::doubles::spirit(tgt);
    ob_reg *= spirit;
    perk[1] *= spirit;
    if (tgt.perks & PERK_POISE) != 0 {
        ob_reg *= tgt.poise_hp;
        ob_arm *= tgt.poise_arm;
        perk[0] *= tgt.poise_arm;
        perk[1] *= tgt.poise_hp;
    }
    if tgt.is_uc_deathless() && tgt.uc_form == 1 && !prof.is_handgonne {
        let is_pierce = if (prof.dmg_meta & SDMG_KNOWN) != 0 {
            (prof.dmg_meta & SDMG_PIERCING) != 0
        } else {
            atk.pri_is_pierce != 0 || prof.is_puncture
        };
        if prof.is_ranged || is_pierce {
            ob_reg *= 0.75;
        }
    }
    let types = if prof.is_handgonne {
        SDMG_PIERCING
    } else if prof.dmg_meta & SDMG_KNOWN != 0 {
        prof.dmg_meta
    } else if atk.pri_is_pierce != 0 || prof.is_puncture {
        SDMG_PIERCING
    } else {
        0
    };
    let bite = atk.flags & FL_BEAST != 0 && prof.dmg_meta & SDMG_IS_WEAPON == 0;
    ob_reg *= tgt.hide().factor_of(types, prof.is_handgonne, prof.is_ranged, bite);
    if ((tgt.perks & PERK_SOFTEN_BLOWS) != 0 || (tgt.effects & EFF_SOFTEN_QUIRK) != 0)
        && tgt.soften_blows_used == 0
        && !tgt.is_stunned()
        && tgt.morale != MORALE_FLEEING
        && atk.uid != tgt.uid
    {
        ob_tot *= 0.75;
    }
    if (tgt.effects & EFF_UNYIELDING) != 0 && tgt.hp_pct() < 0.5 {
        ob_tot *= 0.85;
    }
    if (tgt.effects & EFF_BGP_SEAL_CENTER) != 0 {
        ob_tot *= 0.90;
    }
    if (tgt.effects & EFF_CRUS_WARD) != 0 {
        ob_tot *= 0.85;
    }
    if tgt.crus_light_shield_turns > 0 {
        ob_tot *= 0.85;
    }
    ob_tot *= tgt.vessel_received();
    if tgt.crus_blessed_turns > 0 {
        ob_tot *= 0.83;
    }
    if tgt.crus_zeal_turns > 0 {
        ob_tot *= 0.90;
    }
    if (tgt.effects2 & EFF2_ETERNAL_PLATE) != 0
        && (tgt.effects2 & EFF2_ETERNAL_PLATE_USED) == 0
        && atk.uid != tgt.uid
    {
        ob_tot *= 0.85;
    }
    if tgt.possessed_turns > 0 || (tgt.effects & EFF_POSSESSED) != 0 {
        ob_tot *= tgt.possessed_received_mult();
    }
    if (tgt.perks & PERK_MAN_OF_STEEL) != 0 && cur_arm > 0.0 && atk.uid != tgt.uid && !prof.no_hitchance {
        let mos_pct = (cur_arm * 0.1).min(100.0);
        let steel = (1.0 - mos_pct * 0.01).max(0.0);
        ob_dir *= steel;
        perk[2] *= steel;
    }
    // Gen 88 (#97): `effects.rf_dismantled` increases incoming direct damage per head/body stack by +20% (external attacks only).
    if atk.uid != tgt.uid {
        let d_cnt = if is_head { tgt.dismantled_head } else { tgt.dismantled_body };
        if d_cnt > 0 {
            ob_dir *= 1.0 + 0.20 * (d_cnt as f32);
        }
    }

    ob_reg *= talents::pact_mult(tgt) * super::veterans::draugr_mult(tgt, atk, prof);
    let faith = talents::faith_mult(tgt);
    ob_tot *= faith * talents::received_mult(tgt, prof, is_head);
    perk[0] *= faith;
    perk[1] *= faith;

    let mut recv_tot = tgt.taken_mult() * if prof.is_ranged { tgt.recv_ranged } else { tgt.recv_melee } * ob_tot * extra_recv_mult;
    // Use the attack's physical classification. A depleted ward does not
    // remove resistance, and a guard's single shield does not grant it.
    if !tgt.elem.enabled() && tgt.pale.traits & GHOST_PHYSICAL_RESIST != 0 && prof.is_physical_for_ghost_ward() {
        recv_tot *= 0.50;
    }
    if (tgt.effects & EFF_PALE_GRAVE_BLADE) != 0 {
        recv_tot *= 1.10;
    }
    if (tgt.effects & EFF_INDOMITABLE) != 0 {
        recv_tot *= 0.50;
    }
    if tgt.jade_guard_turns > 0 || (tgt.effects2 & EFF2_PALE_JADE_GUARD) != 0 {
        recv_tot *= 0.50;
    }

    ReceivedHit {
        armor: cur_arm,
        raw: raw_reg,
        arm: raw_arm * tgt.recv_arm * ob_arm * recv_tot,
        reg: raw_reg * tgt.recv_reg * ob_reg * recv_tot,
        direct: dir_frac,
        pierce: dir_frac * ob_dir,
        total: recv_tot,
        perk,
    }
}

#[inline]
fn head_multiplier(tgt: &FlatActor, atk: &FlatActor, prof: &AttackProfile) -> f32 {
    if (tgt.perks & PERK_STEEL_BROW) != 0 || (tgt.flags & FL_SKELETON) != 0 {
        return 1.0;
    }
    let mut mult = atk.head_mult;
    if !prof.is_ranged && atk.pri_is_axe_chop != 0 {
        mult += 0.5;
    }
    if !prof.is_ranged && (atk.effects & EFF_BETWEEN_THE_EYES) != 0 {
        mult *= 1.5;
    }
    if !prof.is_ranged && atk.talents.has(Talent::Brute) {
        mult += 0.15;
    }
    talents::skull_mult(tgt, mult)
}

#[inline]
pub(super) fn calc_hit_damage_received_opts(
    tgt: &FlatActor,
    atk: &FlatActor,
    prof: &AttackProfile,
    is_head: bool,
    raw_reg: f32,
    raw_arm: f32,
    dir_frac: f32,
    apply_head_mult: bool,
    extra_recv_mult: f32,
) -> (i32, i32) {
    let hit = receive_hit(tgt, atk, prof, is_head, raw_reg, raw_arm, dir_frac, extra_recv_mult);
    resolve_hit(tgt, atk, prof, is_head && apply_head_mult, &hit)
}

/// `(hitpoints, armor wear)` of a rolled hit.
pub(super) fn resolve_hit(tgt: &FlatActor, atk: &FlatActor, prof: &AttackProfile, head_mult: bool, hit: &ReceivedHit) -> (i32, i32) {
    let cur_arm = hit.armor;
    // `Math.min` / `Math.max` are the integer versions: the hit counts whole armor points, while the
    // item's condition is floored after subtracting the fractional damage.
    let (a_hit, rem_a, arm_loss) = if hit.direct < 1.0 {
        let worn = hit.arm.max(0.0).min(cur_arm);
        // The V6.3 damage hook replaces the packet's wear with the whole
        // physical points before adding the fractional elemental channels.
        let worn = if tgt.elem.enabled() { worn.floor() } else { worn };
        (worn.floor(), cur_arm - worn.floor(), (worn.ceil() as i32).min(cur_arm as i32))
    } else {
        (0.0, 0.0, 0)
    };
    let pierce = hit.pierce.min(1.0);
    let mut dmg = (hit.reg * pierce - rem_a * 0.10).max(0.0);
    if rem_a <= 0.0 || hit.direct >= 1.0 {
        dmg += (hit.reg * (1.0 - pierce).max(0.0) - a_hit).max(0.0).floor();
    }
    if head_mult {
        dmg *= head_multiplier(tgt, atk, prof);
    }
    ((dmg.round() as i32).max(minimum_damage(tgt, prof, hit) as i32), arm_loss)
}

/// `Math.min(DamageMinimum, DamageMinimum * DamageReceivedTotalMult)`, which knows nothing of the melee multiplier.
#[inline]
fn minimum_damage(tgt: &FlatActor, prof: &AttackProfile, hit: &ReceivedHit) -> f32 {
    let crushes = prof.is_crush_armor && (tgt.effects & EFF_GHOST_RACIAL) == 0;
    if !crushes && prof.slot_wep_meta & SWEP_MIN_TEN == 0 {
        return 0.0;
    }
    let style = if prof.is_ranged { tgt.recv_ranged } else { tgt.recv_melee };
    (10.0 * hit.total / style.max(0.01)).round().clamp(0.0, 10.0)
}

/// Exact continuous-float expected `(hp_dmg, arm_dmg)` helper matching `engine.py:expected_damage_against`
/// (avoids integer `ceil`/`floor` truncation bias on armor & HP preview!).
#[inline]
pub(super) fn calc_expected_damage_part_f32(
    tgt: &FlatActor,
    atk: &FlatActor,
    prof: &AttackProfile,
    is_head: bool,
    raw_reg: f32,
    raw_arm: f32,
    dir_frac: f32,
    apply_head_mult: bool,
    extra_recv_mult: f32,
) -> (f32, f32) {
    let hit = receive_hit(tgt, atk, prof, is_head, raw_reg, raw_arm, dir_frac, extra_recv_mult);
    let (a_hit, rem_a) = if dir_frac < 1.0 {
        let worn = hit.arm.max(0.0).min(hit.armor);
        let worn = if tgt.elem.enabled() { worn.floor() } else { worn };
        (worn, hit.armor - worn)
    } else {
        (0.0, 0.0)
    };
    let pierce = hit.pierce.min(1.0);
    let mut dmg = (hit.reg * pierce - rem_a * 0.10).max(0.0);
    if rem_a <= 0.0 || dir_frac >= 1.0 {
        dmg += (hit.reg * (1.0 - pierce).max(0.0) - a_hit).max(0.0);
    }
    if apply_head_mult && is_head {
        dmg *= head_multiplier(tgt, atk, prof);
    }
    (dmg.max(minimum_damage(tgt, prof, &hit)), a_hit.max(0.0))
}

/// Deterministic expected `(hp_dmg, arm_dmg)` preview matching `engine.py:expected_damage_against`.
pub fn expected_damage_against(b: &FlatBattleState, atk_uid: usize, tgt_uid: usize, prof: &AttackProfile) -> (f32, f32) {
    let (hp,wear,_)=scored_damage(b,atk_uid,tgt_uid,prof);
    (hp,wear)
}

/// Immediate damage is kept separate from the value of projected effects.
pub fn scored_damage(b: &FlatBattleState, atk_uid: usize, tgt_uid: usize, prof: &AttackProfile) -> (f32, f32, f32) {
    if prof.lodges_in_shield_of(&b.actors[tgt_uid]) {
        return (0.0, 0.0, 0.0);
    }
    let hit = expected_hit_against(b, atk_uid, tgt_uid, prof);
    (hit.hp, hit.wear, hit.followup)
}

/// `skill.getExpectedDamage`, the forecast by which the live AI judges its blows: `(hitpoints, armor wear)`.
///
/// It is rosier than the blow itself. Whatever the armor does not lose counts as damage to the man, also where
/// the armor would hold.
pub fn forecast_damage(b: &FlatBattleState, atk_uid: usize, tgt_uid: usize, prof: &AttackProfile) -> (f32, f32) {
    let hit = expected_hit_against(b, atk_uid, tgt_uid, prof);
    if b.actors[tgt_uid].elem.enabled() || b.actors[atk_uid].elem.enabled() {
        return (hit.hp,hit.wear);
    }
    let (body, head, p) = (&hit.parts[0], &hit.parts[1], hit.p_head);
    let mean = |of: fn(&ReceivedHit) -> f32| of(body) * (1.0 - p) + of(head) * p;
    let critical = 1.0 + p * (head_multiplier(&b.actors[tgt_uid], &b.actors[atk_uid], prof) - 1.0);
    let (armor, regular) = (mean(|h| h.armor), mean(|h| h.reg) * critical);
    let wear = mean(|h| h.arm).clamp(0.0, armor.max(0.0));
    let held = if body.direct < 1.0 { (armor - wear) * 0.1 } else { 0.0 };
    let direct = (regular * mean(|h| h.pierce).min(1.0) - held).max(0.0);
    ((regular - direct - wear).max(0.0) + direct, wear)
}

/// Average outcome of a landed hit.
#[derive(Copy, Clone, Debug, Default)]
pub struct ExpectedHit {
    pub hp: f32,
    pub followup:f32,
    /// Armor wear, with whatever the mount takes off its rider.
    pub wear: f32,
    /// Hitpoints and armor wear of a body hit before the mount takes its share.
    pub unshared: (f32, f32),
    /// How rider, saddle and mount divide the body hit.
    pub split: Option<SplitOutput>,
    /// What arrives at body and head, and the chance of the head.
    parts: [ReceivedHit; 2],
    p_head: f32,
}

pub fn expected_hit_against(b: &FlatBattleState, atk_uid: usize, tgt_uid: usize, prof: &AttackProfile) -> ExpectedHit {
    let atk = &b.actors[atk_uid];
    let tgt = &b.actors[tgt_uid];
    let mut avg_base = if prof.ghost_touch {
        20.0
    } else if prof.is_corpse_shot {
        25.0
    } else if prof.is_vampire_bite {
        27.5
    } else if prof.is_zombie_orc_bite {
        37.5
    } else if prof.is_heavy_stomp {
        atk.pale_heavy_stomp_damage()
    } else if prof.is_rending_pounce {
        44.0
    } else if let Some((lo, hi)) = strike_damage(atk, prof) {
        0.5 * (lo + hi) as f32
    } else {
        0.5 * ((atk.dmg_min + atk.dmg_max) as f32)
    };
    if prof.is_great_cleave {
        avg_base += 20.0;
    }
    if prof.falls_from_above(atk) {
        avg_base += 20.0;
    }
    let (dg_mm, dg_da, dg_ha) = if prof.drops_double_grip() {
        atk.double_grip_bonuses()
    } else {
        (1.0, 0.0, 0)
    };
    let mut mult = prof.dmg_mult * atk.dmg_tot_mult * if prof.is_ranged { atk.ranged_mult } else { atk.melee_mult / dg_mm };
    if prof.is_rending_pounce {
        let pounce_hits = (atk.stat_initiative() / 60.0).floor().max(1.0);
        mult *= pounce_hits;
    }
    if (atk.perks2 & PERK2_RETRIBUTION) != 0 && atk.retribution_stacks != atk.root_retrib_stacks {
        let old_m = 1.0 + 0.25 * (atk.root_retrib_stacks as f32);
        let new_m = 1.0 + 0.25 * (atk.retribution_stacks as f32);
        mult *= new_m / old_m;
    }
    mult *= atk.shellshocked_mult();
    mult *= pale_attack_mult(b, atk_uid, tgt_uid, prof) * mount_attack_mult(b, atk_uid, tgt_uid, prof);
    if atk.has_leader_echo() { mult *= 1.08; }
    if atk.crus_fervor_turns > 0 { mult *= 1.13; }
    let (jc_mult, jc_dir) = b.judgement_coat_ranged_bonus(atk_uid, tgt_uid, prof.is_ranged);
    mult *= jc_mult;
    let doom_m = b.doom_guidance_mult(tgt_uid, Some(atk_uid), false) * soul_received_mult(b, tgt_uid, atk_uid);
    if !prof.is_vampire_bite && !prof.is_zombie_orc_bite && !prof.is_body_attack() && !prof.is_split_man && atk.splits_unlisted() && !prof.is_slay_mount() && !prof.is_ranged && !prof.is_aoe { mult *= 1.35; }
    // Gen 88 (#74): `perk.rf_double_strike` (+20% melee single-target dmg after previous melee single-target hit)
    if !prof.is_ranged && !prof.is_aoe && (atk.perks2 & PERK2_DOUBLE_STRIKE) != 0 && atk.double_strike_active != 0 {
        mult *= 1.20;
    }
    // Gen 88 (#83): `perk.rf_calculated_strikes` (+20% dmg vs targets that have NOT started or finished turn; Wait keeps turn_started==1)
    if (atk.perks2 & PERK2_CALCULATED_STRIKES) != 0 && tgt.turn_started == 0 && tgt.is_turn_done == 0 {
        mult *= 1.20;
    }
    // Gen 88 (#84): `perk.rf_death_dealer` (+10% total dmg on melee AoE)
    if !prof.is_ranged && prof.is_aoe && (atk.perks2 & PERK2_DEATH_DEALER) != 0 {
        mult *= 1.10;
    }
    // Gen 88 (#86): `perk.rf_bully` (+10% melee dmg per positive morale tier lead)
    if !prof.is_ranged
        && (atk.perks2 & PERK2_BULLY) != 0
        && atk.morale != MORALE_IGNORE
        && tgt.morale != MORALE_IGNORE
    {
        let m_diff = (atk.morale as i32) - (tgt.morale as i32);
        if m_diff > 0 {
            mult *= 1.0 + 0.10 * (m_diff as f32);
        }
    }
    if (atk.effects & EFF_PALE_DEAD_CMD) != 0 && atk.side != tgt.side { mult *= 1.10; }
    if (atk.effects & EFF_PALE_FIRST_STRIKE) != 0 && atk.side != tgt.side && tgt.turn_started == 0 && tgt.is_turn_done == 0 { mult *= 1.25; }
    if (atk.effects & EFF_PALE_FLESH_FRENZY) != 0 {
        let st = (((1.0 - atk.hp_pct()) * 10.0 + 1e-4).floor() as i32).clamp(0, 6);
        mult *= 1.0 + (st as f32) * 0.05;
    }
    if atk.curse_turns > 0 || (atk.effects & EFF_CURSED) != 0 { mult *= 0.80; }
    if !prof.is_ranged && (atk.perks2 & PERK2_EXPLOIT_OPENING) != 0 && (atk.exploit_mask & (1u64 << (tgt_uid.min(63)))) != 0 { mult *= 1.20; }
    if (atk.effects & EFF_PALE_BOUND_SOUL) != 0 && tgt.is_chief() { mult *= 0.80; }
    if (atk.undead_poison_turns > 0 || (atk.effects & EFF_UNDEAD_POISON) != 0) && !atk.is_undead() { mult *= 0.85; }
    if atk.kf_turns > 0 { mult *= 1.25; }
    if (atk.perks & PERK_DECISIVE) != 0 && atk.decisive_stacks >= 3 { mult *= 1.15; }
    if (atk.effects & EFF_DISTRACTED) != 0 || atk.distracted_turns > 0 { mult *= 0.65; }
    mult *= vessel_rite(b, atk_uid);
    if (atk.effects & EFF_DAZED) != 0 || atk.daze_turns > 0 { mult *= 0.75; }
    if (atk.effects & EFF_DEEP_IMPACT) != 0 { mult *= atk.deep_impact_mult(); }
    if (atk.effects & EFF_CHEAP_TRICK) != 0 { mult *= 0.50; }
    if (atk.effects & EFF_DENTED_ARMOR) != 0 { mult *= 0.80; }
    if !prof.is_ranged && (atk.effects & EFF_MUSHROOMS) != 0 { mult *= 1.25; }
    if (tgt.effects & EFF_BGP_SEAL_CENTER) == 0 && (tgt.flags & (FL_BEAST | FL_SUMMON)) == 0 && tgt.tile >= 0 {
        for dir in 0..6 {
            let nb = b.map.neighbors[tgt.tile as usize][dir];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let ou = b.occ_actor[nb as usize] as usize;
                let oa = &b.actors[ou];
                if oa.alive() && oa.side == tgt.side && !oa.is_stunned() && oa.morale != MORALE_FLEEING && (oa.effects & EFF_BGP_SEAL_CENTER) != 0 {
                    mult *= 0.80;
                    break;
                }
            }
        }
    }
    if (prof.sec_flags & SEC_FL_DEATHBLOW) != 0 && deathblow_applies(tgt) { mult *= 1.33; }
    if (atk.perks & PERK_COUP_DE_GRACE) != 0 && (tgt.injury_count > 0 || tgt.is_stunned() || tgt.is_rooted()) { mult *= 1.20; }
    let d = b.map.tile_dist(atk.tile, tgt.tile);
    if prof.is_ranged && (atk.flags & FL_IS_THROW) != 0 && (atk.perks & PERK_MAST_THROWING) != 0 {
        if d <= 2 { mult *= 1.30; } else if d == 3 { mult *= 1.20; }
    }
    let mut eff_dir_add = atk.dir_add + if prof.is_ranged { atk.dir_ranged_add } else { atk.dir_melee_add };
    if prof.is_zombie_orc_bite || prof.is_body_attack() {
        eff_dir_add -= (atk.wep_dir_add_pct as f32) * 0.01 + dg_da;
    }
    eff_dir_add += pale_direct_bonus(b, atk, tgt, prof);
    eff_dir_add += jc_dir;
    if (prof.sec_flags & SEC_FL_DEATHBLOW) != 0 && deathblow_applies(tgt) {
        eff_dir_add += 0.20;
    }
    if atk.vessel(1) {
        eff_dir_add += 0.15;
    }
    if (atk.effects & EFF_BGP_SEAL_SHADOW) != 0
        && tgt.hp >= tgt.hp_max
        && tgt.body_arm >= tgt.body_arm_max
        && tgt.head_arm >= tgt.head_arm_max
    {
        eff_dir_add += 0.20;
    }
    if prof.is_duel_blow() && (atk.perks & PERK_DUELIST) != 0 && atk.pri_is_wep != 0 {
        if !atk.is_2h() {
            eff_dir_add += if atk.has_shield() { 0.35 } else { 0.25 };
        } else if prof.ap_cost <= 4 {
            eff_dir_add += 0.15;
        }
    }
    if prof.is_ranged
        && (atk.perks & PERK_STEADY_BRACE) != 0
        && (atk.flags & FL_IS_XBOW) != 0
        && atk.tiles_moved == 0
        && (atk.effects2 & EFF2_STEADY_BRACE_BROKEN) == 0
    {
        eff_dir_add += 0.10;
    }
    // Exact Reforged `perk_bullseye`: unobstructed ranged shot gains +0.10 (Bow) or +0.20 (other ranged) direct damage
    if prof.is_ranged && (atk.perks & PERK_BULLSEYE) != 0 {
        let used_ta = (atk.effects & EFF_TAKE_AIM) != 0 && (atk.flags & FL_IS_XBOW) != 0;
        if used_ta || find_ranged_cover_blocker(b, atk_uid, tgt_uid).is_none() {
            eff_dir_add += if (atk.flags & FL_IS_BOW) != 0 { 0.10 } else { 0.20 };
        }
    }
    // Exact Reforged `special.rf_direct_damage_limiter` + Gen 88 (#85) `perk.rf_between_the_ribs` (DamageRegularMult & DamageDirectMult)
    let rib_m = between_the_ribs_mult(b, atk_uid, tgt_uid, prof);
    let raw_dir = ((prof.dir_mult + eff_dir_add) * atk.dir_factor * rib_m * webbed_prey_mult(tgt, prof)).max(0.0);
    let dir_m = if prof.dir_mult < 0.999 && raw_dir > 0.95 {
        let p_full = (raw_dir - 0.95).min(0.95);
        0.95 * (1.0 - p_full) + 1.0 * p_full
    } else {
        raw_dir.min(1.0)
    };
    let mut eff_avg_base = avg_base;
    if !prof.is_ranged && (atk.effects & EFF_IJUG_CHARGED) != 0 {
        eff_avg_base += (atk.ijug_dmg.max(6)) as f32;
    }
    let mut raw_reg = if prof.is_crush_armor { 0.0 } else { eff_avg_base * mult * atk.dmg_reg_mult * rib_m };
    let mut raw_arm = eff_avg_base * mult * prof.arm_mult * atk.wrath_armor_mult() * talents::armor_mult(atk, prof) * atk.front_armor_mult(tgt,prof);
    let prepared=super::elements::prepare_physical(atk,tgt,prof,raw_reg,raw_arm);
    (raw_reg,raw_arm)=(prepared.reg,prepared.arm);
    if tgt.bone_arm_pool > 0 && raw_reg > 0.0 {
        let absorb = (tgt.bone_arm_pool as f32).min(raw_reg);
        let frac_rem = ((raw_reg - absorb) / raw_reg).max(0.0);
        raw_reg -= absorb;
        raw_arm *= frac_rem;
    }
    let (mut bh, mut ba) = calc_expected_damage_part_f32(tgt, atk, prof, false, raw_reg, raw_arm, dir_m, true, doom_m);
    let unshared = (bh, ba);
    let mut split = None;
    let blocked = prepared.active && (tgt.elem.guarded ||
        (tgt.pale.ward > 0 && prof.is_physical_for_ghost_ward() && !prof.later_hit));
    if tgt.mount.riding && prepared.rule_is_physical() && !blocked {
        // What the mount takes off its rider counts like worn armor.
        let hit = receive_hit(tgt, atk, prof, false, raw_reg, raw_arm, dir_m, doom_m);
        let (hp, wear) = (bh.round() as i32, ba.ceil() as i32);
        if let Some(out) = share_hit(b, atk_uid, tgt_uid, prof, &hit, hp, wear, false, fire_chance(prof)) {
            bh = (bh - (hp - out.rider_hp) as f32).max(0.0);
            ba += (out.rider_wear - wear + out.saddle_share + out.saddle_block + out.durability_loss) as f32;
            split = Some(out);
        }
    }
    let (mut hh, mut ha) = calc_expected_damage_part_f32(tgt, atk, prof, true, raw_reg, raw_arm, dir_m, true, doom_m);
    let mut followup=[0.0;2];
    if prepared.active {
        use super::elements::{strike_packet,resolve,Impact};
        let packet=strike_packet(b,atk_uid,tgt_uid,prof,prepared,0,None);
        let spent=split.as_ref().map_or(0.0,|s|(s.saddle_share+s.saddle_block+s.durability_loss) as f32);
        let bp=if blocked {(0.0,0.0)} else {(bh,(ba-spent).max(0.0))};
        let hp=if blocked {(0.0,0.0)} else {(hh,ha)};
        let body=resolve(b,Impact::strike(atk_uid,tgt_uid,false,prof),&packet,bp,None);
        let head=resolve(b,Impact::strike(atk_uid,tgt_uid,true,prof),&packet,hp,None);
        followup=[super::elements::followup_value(b,atk_uid,tgt_uid,false,body),
            super::elements::followup_value(b,atk_uid,tgt_uid,true,head)];
        bh=body.hp;
        ba=body.wear+spent+f32::from(body.saddle)+f32::from(body.mount);
        hh=head.hp;
        ha=head.wear;
    }
    if prof.is_split_man && prepared.rule_is_physical() && !blocked {
        // Exact vanilla/Reforged `split_man`: 100% primary bodypart + 50% opposite bodypart (no extra head crit mult on secondary hit).
        let (sh_h, sh_a) = calc_expected_damage_part_f32(tgt, atk, prof, true, raw_reg * 0.50, raw_arm * 0.50, dir_m, false, doom_m);
        let (sb_h, sb_a) = calc_expected_damage_part_f32(tgt, atk, prof, false, raw_reg * 0.50, raw_arm * 0.50, dir_m, false, doom_m);
        bh += sh_h;
        ba += sh_a;
        hh += sb_h;
        ha += sb_a;
    }
    let p_head = if prof.is_knee_arrow || (prof.slot_wep_meta & SWEP_SLAY_MOUNT) != 0 {
        0.0
    } else if prof.is_lash
        || (atk.head_hunter_ready != 0 && (tgt.perks2 & PERK2_IMM_HEAD) == 0)
        || ((atk.effects & EFF_PALE_FIRST_STRIKE) != 0
            && atk.side != tgt.side
            && tgt.hp_pct() < 0.50
            && (tgt.perks2 & PERK2_IMM_HEAD) == 0)
    {
        1.0
    } else {
        let mut hc_v = atk.head_chance as i32 + atk.fangs_bonus();
        if prof.is_zombie_orc_bite {
            hc_v = (hc_v - atk.wep_head_add as i32) + 15;
        } else if prof.is_body_attack() {
            hc_v -= atk.wep_head_add as i32 + dg_ha;
        }
        if !prof.is_ranged && (atk.effects & EFF_BETWEEN_THE_EYES) != 0 {
            hc_v += (0.5 * atk.effective_msk_float()).round() as i32;
        }
        if !prof.is_ranged && (prof.is_devastating || (prof.sec_flags & SEC_FL_DEVASTATING_BLOW) != 0) {
            hc_v += 35;
        }
        if prof.is_vampire_bite {
            hc_v += 35;
        }
        if leverage_applies(b, atk_uid, tgt_uid, prof) {
            hc_v += 20;
        }
        hc_v += talents::head_bonus(b, atk_uid, tgt_uid, prof);
        if prof.is_ranged
            && (atk.perks2 & PERK2_IRON_SIGHTS) != 0
            && ((atk.flags & FL_IS_XBOW) != 0 || (atk.flags2 & FL2_HAS_FIREARM) != 0)
        {
            hc_v += 25;
        }
        if !prof.is_ranged
            && (atk.perks2 & PERK2_BEAR_DOWN) != 0
            && (atk.flags2 & FL2_HAS_MACE_WEP) != 0
            && target_has_bear_down_status(tgt)
        {
            hc_v += 15;
        }
        (super::veterans::steer(b, atk_uid, tgt_uid, prof, hc_v.clamp(0, 95)) as f32) * 0.01
    };
    ExpectedHit {
        hp: bh * (1.0 - p_head) + hh * p_head,
        followup:followup[0]*(1.0-p_head)+followup[1]*p_head,
        wear: ba * (1.0 - p_head) + ha * p_head,
        unshared,
        split,
        parts: [false, true].map(|head| receive_hit(tgt, atk, prof, head, raw_reg, raw_arm, dir_m, doom_m)),
        p_head,
    }
}

/// `effects.bgp_vessel`, the blood rite: 8% more damage for each neighbour the foes are ahead, up to three.
pub(super) fn vessel_rite(b: &FlatBattleState, uid: usize) -> f32 {
    let a = &b.actors[uid];
    if !a.vessel(2) || a.tile < 0 {
        return 1.0;
    }
    let mut ahead = 0i32;
    for next in b.map.neighbors[a.tile as usize] {
        if next >= 0 && b.occ_actor[next as usize] >= 0 {
            let other = &b.actors[b.occ_actor[next as usize] as usize];
            if other.alive() {
                ahead += if other.side == a.side { -1 } else { 1 };
            }
        }
    }
    1.0 + 0.08 * ahead.clamp(0, 3) as f32
}
