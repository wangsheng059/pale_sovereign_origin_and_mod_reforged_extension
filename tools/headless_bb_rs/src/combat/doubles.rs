//! Second blows for free after an attack of one's own turn, and what a monk's fists add: the perks of BP Augmenteds.

use super::{apply_direct_hp_damage, attack::execute_attack, profile::AttackProfile};
use crate::state::*;

/// `perk.bp_aug.two_weapon_fighter`, with `perk.bp_aug.florentine_stance`.
const OTHER_HAND: [f32; 2] = [0.20, 0.25];
/// `perk.bp_aug.monk_training`, with `perk.bp_aug.qi_energy`; its second blow has 5 less to hit and may daze.
const FISTS: [f32; 2] = [0.55, 0.80];
const FISTS_DAZE: f32 = 0.15;
/// `perk.bp_aug.qi_energy` strikes at another neighbor.
const THIRD_BLOW: f32 = 0.15;
const QI_SHARE: [i32; 2] = [18, 23];
const QI_MOST: i32 = 40;
/// `perk.hr.woe_of_iron`.
const WOE: f32 = 0.08;

/// `onAnySkillExecutedFully` of these perks.
pub(super) fn after_attack(b: &mut FlatBattleState, atk: usize, tgt: usize, tile: i16, prof: &AttackProfile) {
    let own = b.actors[atk].talents;
    if !own.has_any(&[Talent::Twin, Talent::Monk]) || prof.is_ranged || prof.later_hit || prof.is_free_counter || prof.is_follow_up
        || prof.is_whirl_extra || prof.is_flail_spin_extra || b.active_uid != atk as i16 || !b.actors[atk].alive()
    {
        return;
    }
    if own.has(Talent::Twin) {
        let other = other_hand(&b.actors[atk], prof);
        again(b, atk, tgt, tile, &other, OTHER_HAND[usize::from(own.has(Talent::Florentine))], 0, 0);
        return;
    }
    if b.actors[atk].pri_is_wep != 0 || (prof.dmg_meta & SDMG_IS_WEAPON) != 0 {
        return;
    }
    let cost = fists_fat_cost(&b.actors[atk], prof);
    if again(b, atk, tgt, tile, prof, FISTS[usize::from(own.has(Talent::Qi))], 5, cost) {
        fists_daze(b, tgt);
    }
    if own.has(Talent::Qi) && b.actors[atk].alive() {
        let (a, map) = (&b.actors[atk], &b.map);
        let others: Vec<usize> = (0..b.n_actors).filter(|&i| {
            let o = &b.actors[i];
            i != tgt && o.side != a.side && o.alive_on_map() && map.tile_dist(a.tile, o.tile) == 1
        }).collect();
        if !others.is_empty() {
            let other = others[b.rng.randint(0, others.len() as i32 - 1) as usize];
            again(b, atk, other, b.actors[other].tile, prof, THIRD_BLOW, 0, 0);
        }
    }
}

/// Whether the monk's fists repeat a kick, and how much worse it is aimed.
pub(crate) fn kicks_again(b: &mut FlatBattleState, uid: usize) -> Option<i32> {
    let own = b.actors[uid].talents;
    (own.has(Talent::Monk) && !own.has(Talent::Twin) && chance(b, FISTS[usize::from(own.has(Talent::Qi))])).then_some(5)
}

/// Fatigue cost of a `perk.bp_aug.monk_training` follow-up blow (`skill.getFatigueCost()`), avoiding double scaling.
pub(crate) fn fists_fat_cost(a: &FlatActor, prof: &AttackProfile) -> i16 {
    if prof.fat_is_final {
        prof.fat_cost
    } else {
        a.active_skill_fat_cost(prof.fat_cost)
    }
}

/// The second blow may daze for 1 turn whether it lands or not.
pub(crate) fn fists_daze(b: &mut FlatBattleState, tgt: usize) {
    if b.actors[tgt].alive() && (b.actors[tgt].flags2 & FL2_IMM_DAZE) == 0 && chance(b, FISTS_DAZE) {
        b.daze(tgt, 1);
    }
}

/// The basic attack of the weapon that did not strike just now.
fn other_hand(a: &FlatActor, prof: &AttackProfile) -> AttackProfile {
    if prof.slot_wep_meta & SWEP_OFFHAND_ITEM != 0 {
        return AttackProfile::primary_of(a);
    }
    let basic = |i: &usize| a.slot_wep_meta[*i] & SWEP_OFFHAND_ITEM != 0 && matches!(a.skill_slots[*i].ssid, SSID_PRIMARY_MELEE | SSID_SECONDARY_ATTACK);
    match (0..a.skill_slots.len()).find(basic) {
        Some(i) => AttackProfile::from_secondary_slot(a, a.skill_slots[i], a.slot_dmg_meta[i], Some(i)),
        None => *prof,
    }
}

/// The dice of the expected afterstate never fall: there a rare event does not happen.
fn chance(b: &mut FlatBattleState, share: f32) -> bool {
    !b.expected_afterstate_mode && b.rng.next_f32() < share
}

fn again(b: &mut FlatBattleState, atk: usize, tgt: usize, tile: i16, prof: &AttackProfile, share: f32, worse: i32, fat_cost: i16) -> bool {
    let t = &b.actors[tgt];
    if !t.alive_on_map() || t.tile != tile || !b.expected_afterstate_mode && b.rng.next_f32() >= share {
        return false;
    }
    if fat_cost > 0 {
        let paid = if b.expected_afterstate_mode { (f32::from(fat_cost) * share).round() as i16 } else { fat_cost };
        b.actors[atk].add_fatigue(paid);
    }
    let mut second = *prof;
    (second.ap_cost, second.fat_cost, second.fat_is_final, second.is_follow_up) = (0, 0, true, true);
    second.hit_bonus -= worse;
    if b.expected_afterstate_mode {
        second.dmg_mult *= share;
    }
    execute_attack(b, atk, tgt, &second);
    true
}

const VENOM_TURNS: i8 = 3;
/// `Const.Combat.PoisonEffectMinDamage`.
const VENOM_WOUND: i32 = 6;

/// The mummy lets out a cloud after every 200 hitpoints it lost, counted in pairs.
const MUMMY_WOUNDS: i32 = 100;
const MUMMY_CLOUD: u8 = 3;

/// `onTargetHit` of Pandora's champions: the ghost withers whom it touches, the spider poisons with 6 a turn. And
/// `onDamageReceived` of the mummy.
pub(super) fn champion_hit(b: &mut FlatBattleState, atk: usize, tgt: usize, hp_dmg: i32) {
    let own = b.actors[atk].talents;
    let t = &mut b.actors[tgt];
    if !t.alive() || t.hp <= 0 {
        return;
    }
    if t.talents.has(Talent::MummyMiasma) && hp_dmg > 0 {
        let pairs = i32::from(t.beast.size) + hp_dmg / 2;
        t.beast.size = if pairs >= MUMMY_WOUNDS { 0 } else { pairs as u8 };
        if pairs >= MUMMY_WOUNDS {
            super::uc_cloud::spawn(b, b.actors[tgt].tile, MUMMY_CLOUD, -1);
        }
        return;
    }
    if own.has(Talent::GhostChampion) {
        t.wither();
    }
    if own.has(Talent::ChampionVenom) && hp_dmg >= VENOM_WOUND && !t.is_undead() {
        t.spider_poison_turns = t.spider_poison_turns.max(VENOM_TURNS);
        // Beside the poison of the bite itself.
        t.spider_poison_stacks = t.spider_poison_stacks.max(2);
        t.effects2 |= EFF2_SPIDER_POISON;
    }
}

/// `onTargetHit` of the same perks.
pub(super) fn after_hit(b: &mut FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile, is_head: bool) {
    let own = b.actors[atk].talents;
    if prof.is_ranged || !own.has_any(&[Talent::Woe, Talent::Qi]) || !b.actors[tgt].alive() || b.actors[tgt].hp <= 0 {
        return;
    }
    if own.has(Talent::Woe) {
        let t = &mut b.actors[tgt];
        let armor = if is_head { &mut t.head_arm } else { &mut t.body_arm };
        *armor -= (f32::from(*armor) * WOE).floor() as i16;
    }
    // The kick (`actives.bp_aug.monk_kick`) brings its own.
    if own.has(Talent::Qi) && prof.dmg_mult > 0.0 {
        let a = &b.actors[atk];
        let breath = i32::from(a.fat_max - a.fat).max(0);
        let share = if b.expected_afterstate_mode { (QI_SHARE[0] + QI_SHARE[1]) / 2 } else { b.rng.randint(QI_SHARE[0], QI_SHARE[1]) };
        apply_direct_hp_damage(b, atk, tgt, (breath * share / 100).min(QI_MOST) as i16);
    }
}

/// `perk.bp_aug.spiritual_armor`: what is left of the wound.
pub(super) fn spirit(t: &FlatActor) -> f32 {
    if t.talents.has(Talent::Spirit) { 1.0 - (t.effective_bravery_with_delta(0.0).floor() * 0.0055).clamp(0.0, 0.8) } else { 1.0 }
}
