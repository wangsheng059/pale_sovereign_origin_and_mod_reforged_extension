//! Shared V6.3 channel resolution. Armor loss, HP loss and eligibility to
//! stack are decided in one pass. Preview never spends charges or advances RNG.
mod status;
mod strike;
pub(super) use status::followup_value;

use super::{
    effects::{apply_direct_hp_damage, apply_unowned_damage},
    flight, mount, AttackProfile,
};
use crate::state::*;
pub use status::{apply_vial, next_round, tick};
pub use strike::forecast_element;
pub(super) use strike::{prepare_physical, strike_packet};

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Mode {
    Direct,
    Burst,
    Periodic,
    Reflect,
    Ground,
}

#[derive(Clone, Copy, Default, Debug)]
struct Part {
    col: u8,
    amount: f32,
    extra: f32,
    armor: u8,
    stack: bool,
}

#[derive(Clone, Copy, Debug, Default)]
pub(super) struct Packet {
    parts: [Part; 12],
    len: usize,
    pub(super) full: bool,
    pub(super) weapon: bool,
    pub(super) spent: u8,
    pub(super) spent_fh: u32,
    pub(super) crushed: bool,
    pub(super) hammer: bool,
    pub(super) pierce: i16,
    pub(super) fracture: u8,
    pub(super) blocked: bool,
}

#[derive(Default, Clone, Copy, Debug)]
pub(super) struct Loss {
    pub hp: f32,
    pub wear: f32,
    pub mount: i16,
    pub saddle: i16,
    pub breach: bool,
    pub stack: u8,
    pub fracture: u8,
    pub reflect: bool,
    pub linked: Option<usize>,
    pub transfer: i16,
    pub blocked: bool,
}

impl Packet {
    fn push(&mut self, col: usize, amount: f32, extra: f32, armor: u8, stack: bool) {
        if amount <= 0.0 && extra <= 0.0 {
            return;
        }
        let mut i = self.len;
        debug_assert!(
            i < self.parts.len(),
            "a strike exceeded its channel capacity"
        );
        if i >= self.parts.len() {
            return;
        }
        while i > 0 && self.parts[i - 1].col > col as u8 {
            self.parts[i] = self.parts[i - 1];
            i -= 1;
        }
        self.parts[i] = Part {
            col: col as u8,
            amount,
            extra,
            armor,
            stack,
        };
        self.len += 1;
    }
    fn one(col: usize, amount: f32, armor: u8, stack: bool) -> Self {
        let mut packet = Self {
            full: true,
            ..Default::default()
        };
        packet.push(col, amount, 0.0, armor, stack);
        packet
    }
}

#[inline]
pub(super) fn hp_loss(n: f32, minimum: bool) -> i16 {
    if n <= 0.0 {
        0
    } else {
        (n.round() as i16).max(i16::from(minimum))
    }
}

#[inline]
fn distribute(amount: f32, armor: f32, pct: u8) -> (f32, f32) {
    let wear = (amount * (pct as f32) * 0.01).min(armor).max(0.0);
    (
        if pct == 100 {
            0.0
        } else {
            (amount - wear).max(0.0)
        },
        wear,
    )
}

fn link(b: &FlatBattleState, target: usize, rng: Option<&mut FastRng>) -> Option<usize> {
    let t = &b.actors[target];
    if !t.elem.soul_link || t.tile < 0 {
        return None;
    }
    let mut count = 0;
    let mut options = [0usize; 6];
    for tile in b.map.neighbors[t.tile as usize] {
        if tile < 0 {
            continue;
        }
        let uid = b.occ_actor[tile as usize] as usize;
        if uid < b.n_actors
            && b.actors[uid].alive_on_map()
            && b.actors[uid].side == t.side
            && !b.actors[uid].elem.soul_link
        {
            options[count] = uid;
            count += 1;
        }
    }
    if count == 0 {
        None
    } else {
        Some(options[rng.map_or(0, |r| r.randint(0, count as i32 - 1) as usize)])
    }
}

pub(super) fn armor(t: &FlatActor, head: bool) -> f32 {
    if t.is_uc_mummy_part_covered(head) {
        t.uc_mummy_shell[usize::from(head)] as f32
    } else if head {
        t.head_arm as f32
    } else {
        t.body_arm as f32
    }
}

fn apply_to_mount(
    t: &FlatActor,
    col: usize,
    incoming: f32,
    pct: u8,
    out: &mut Loss,
    spider: &mut bool,
    tide: bool,
) -> (f32, bool) {
    let e = &t.elem;
    let dur = t.mount.dur - out.mount;
    if incoming <= 0.0 || dur <= 0 {
        return (0.0, false);
    }
    let saddle = (t.mount.saddle - out.saddle).max(0);
    let mut r = i16::from(e.mount[col]);
    if col == THUNDER && e.metal && t.mount.saddle <= 0 {
        r += 15;
    }
    let mut value = incoming * (100 - r.clamp(-50, 60)) as f32 * 0.01;
    if col == FIRE && e.shell && t.mount.saddle > 0 {
        value *= 0.75;
    }
    let (hp, wear) = distribute(value, saddle as f32, pct);
    let scale = if e.soul33 { 0.90 } else { 1.0 };
    let mut wear = ((wear * scale).ceil() as i16).min(saddle);
    let raw = hp * scale * if tide && t.is_airborne() { 1.15 } else { 1.0 };
    let mut hp = raw.round() as i16;
    if e.old_scales {
        wear = (wear as f32 * 0.92).floor() as i16;
    }
    if e.delicate && hp > 0 && pct < 100 {
        hp += (hp as f32 * 0.06).round() as i16;
    }
    let extra = if col == FIRE && e.spider && !(e.shell && t.mount.saddle > 0) && !*spider {
        *spider = true;
        if e.dry_shell {
            8
        } else {
            5
        }
    } else {
        0
    };
    let overflow = f32::from((hp - dur).max(0)) / (f32::from(wear) + f32::from(hp)).max(1.0);
    out.mount += dur.min(hp.saturating_add(extra));
    out.saddle += wear;
    (overflow, raw > 0.0 && hp == 0)
}

#[derive(Clone, Copy)]
pub(super) struct Impact {
    pub source: Option<usize>,
    pub target: usize,
    pub head: bool,
    pub mode: Mode,
    pub share: bool,
    pub melee: bool,
}

impl Impact {
    pub(super) fn strike(source: usize, target: usize, head: bool, p: &AttackProfile) -> Self {
        Self {
            source: Some(source),
            target,
            head,
            mode: Mode::Direct,
            share: true,
            melee: !p.is_ranged,
        }
    }
}

pub(super) fn resolve(
    b: &FlatBattleState,
    ctx: Impact,
    parts: &Packet,
    physical: (f32, f32),
    rng: Option<&mut FastRng>,
) -> Loss {
    let target = ctx.target;
    let t = &b.actors[target];
    let e = &t.elem;
    let direct = ctx.mode == Mode::Direct;
    let mut out = Loss::default();
    if parts.blocked {
        out.blocked = true;
        return out;
    }
    let a = ctx.source.map(|i| &b.actors[i]);
    let armor_total = i32::from(t.body_arm) + i32::from(t.head_arm);
    if !parts.full {
        out.hp = physical.0 * (100 - e.physical(armor_total, parts.pierce)) as f32 * 0.01;
        out.wear = physical.1;
        if direct && (out.hp > 0.0 || out.wear > 0.0) {
            let mastered = a.is_some_and(|a| a.elem.hammer_mastery);
            out.fracture = parts.fracture;
            if parts.hammer && out.wear >= if mastered { 20.0 } else { 30.0 } {
                out.fracture = out.fracture.max(if mastered { 12 } else { 8 });
            }
            out.breach = e.rock && parts.hammer && out.wear >= 30.0;
        }
    }
    out.linked = link(b, target, rng);
    let mut remaining = (armor(t, ctx.head) - out.wear).max(0.0);
    if parts.len > 0 {
        let split = ctx.share && !ctx.head && t.mount.riding && t.mount.dur > 0;
        let share = if split { t.mount.share * 0.01 } else { 0.0 };
        let magic = b.magic_bonus(target);
        let near = ctx.source.is_some_and(|uid| b.near_necro_master(uid));
        let mut spider = false;
        let mut fractional = false;
        let mut rock = [0.0f32; 2];
        let mut mitigation = if e.flesh { 0.90 } else { 1.0 };
        if e.light || t.crus_light_shield_turns > 0 {
            mitigation *= 0.85;
        }
        if e.petrified {
            mitigation *= 0.75;
        }
        if e.hold_out && ctx.mode == Mode::Periodic {
            mitigation *= 0.85;
        }
        for p in &parts.parts[..parts.len] {
            if (out.hp * if out.linked.is_some() { 0.6 } else { 1.0 }).round() >= f32::from(t.hp) {
                break;
            }
            let col = p.col as usize;
            let mut bonus = a.map_or(0, |x| i16::from(x.elem.bonus[col]));
            if near && matches!(col, ICE | NECRO) {
                bonus += 15;
            }
            if col == NECRO
                && direct
                && !e.undead
                && e.count(NECRO) > 0
                && a.is_some_and(|x| x.side != t.side)
            {
                bonus += 10;
            }
            if ctx.mode == Mode::Burst && a.is_some_and(|x| x.elem.mastery) {
                bonus += 35;
            }
            let factor = (100 + bonus) as f32 * 0.01;
            let mut raw = p.amount;
            let mut extra = p.extra;
            if share > 0.0 && out.mount < t.mount.dur {
                let m = (raw * share).floor();
                let v = (extra * share).floor();
                let tide = a.is_some_and(|x| x.elem.weapon.bits & W_TIDE != 0) && !ctx.melee;
                let (overflow, frac) = apply_to_mount(
                    t,
                    col,
                    (m + if e.mount_undead { v } else { 0.0 }) * factor,
                    p.armor,
                    &mut out,
                    &mut spider,
                    tide,
                );
                fractional |= frac;
                if ctx.mode != Mode::Ground {
                    raw -= m - (m * overflow).floor();
                    extra -= v - (v * overflow).floor();
                }
            }
            if e.immune & (1 << col) != 0 {
                continue;
            }
            if e.undead {
                raw += extra;
            }
            let pierce = if parts.full
                && matches!(col, ICE | NECRO)
                && a.is_some_and(|x| x.elem.grandmaster)
            {
                15
            } else {
                0
            };
            let amount = raw
                * factor
                * (100 - e.resist_at(col, magic, pierce, ctx.mode == Mode::Ground, t.body_arm > 0)) as f32
                * 0.01
                * mitigation;
            let (hp, wear) = if ctx.mode == Mode::Ground && col == FIRE {
                let wear = raw.min(remaining);
                let hp = (0.10 * amount - (remaining - wear) * 0.10).max(0.0)
                    + if wear >= remaining {
                        (0.90 * amount - wear).max(0.0)
                    } else {
                        0.0
                    };
                (hp, wear)
            } else {
                distribute(amount, remaining, p.armor)
            };
            out.hp += hp;
            out.wear += wear;
            remaining -= wear;
            if direct && p.stack && col >= FIRE && hp + wear >= 4.0 - 0.001 {
                out.stack |= 1 << col;
            }
            if e.rock && matches!(col, THUNDER | ACID) {
                rock[col - THUNDER] += hp + wear;
                out.breach |= rock[col - THUNDER] >= 24.999;
            }
        }
        if fractional && out.mount == 0 && e.minimum {
            out.mount = 1;
        }
        out.reflect = direct
            && ctx.melee
            && split
            && e.bone_armor
            && t.mount.saddle > 0
            && out.mount + out.saddle > 0;
    }
    if out.linked.is_some() && out.hp > 0.0 {
        out.transfer = hp_loss(out.hp, e.minimum) - hp_loss(out.hp * 0.6, e.minimum);
        out.hp *= 0.6;
    }
    out
}

pub(super) fn pay_mount(b: &mut FlatBattleState, t: usize, d: &Loss, weight: f32) {
    if d.mount == 0 && d.saddle == 0 {
        return;
    }
    let m = &mut b.actors[t].mount;
    m.saddle = (m.saddle - (weight * f32::from(d.saddle)).round() as i16).max(0);
    m.dur = (m.dur - (weight * f32::from(d.mount)).round() as i16).max(0);
    flight::check_wing_injury(b, t);
}

fn hurt(b: &mut FlatBattleState, source: Option<usize>, t: usize, hp: i16) {
    if let Some(a) = source {
        apply_direct_hp_damage(b, a, t, hp);
    } else {
        apply_unowned_damage(b, t, hp);
    }
}

pub(super) fn strip(b: &mut FlatBattleState, source: Option<usize>, target: usize, head: bool, dmg: i16) {
    if dmg <= 0 {
        return;
    }
    let t = &mut b.actors[target];
    let part = if t.is_uc_mummy_part_covered(head) {
        &mut t.uc_mummy_shell[usize::from(head)]
    } else if head {
        &mut t.head_arm
    } else {
        &mut t.body_arm
    };
    let wear = (*part).max(0).min(dmg);
    *part -= wear;
    if source.map_or(b.actors[target].side != 0, |a| b.actors[a].side == 0) {
        b.p_dmg += i32::from(wear);
    } else {
        b.e_dmg += i32::from(wear);
    }
}

pub(super) fn after(b: &mut FlatBattleState, ctx: Impact, loss: &Loss, seq: u32) {
    if let Some(link) = loss.linked {
        if loss.transfer > 0 && b.actors[link].alive_on_map() {
            hurt(b, ctx.source, link, loss.transfer);
        }
    }
    let t = ctx.target;
    if !b.actors[t].alive_on_map() || b.actors[t].hp <= 0 || ctx.mode != Mode::Direct {
        return;
    }
    if loss.blocked {
        b.actors[t].elem.guarded = false;
        return;
    }
    if loss.fracture > 0 {
        let e = &mut b.actors[t].elem;
        e.fracture = e.fracture.max(loss.fracture);
        e.fracture_turns = 2;
        e.status_tick = false;
    }
    if loss.breach {
        b.actors[t].elem.rock_turns = 2;
        b.actors[t].elem.status_tick = false;
    }
    let mut bits = loss.stack;
    while bits != 0 && b.actors[t].alive_on_map() && b.actors[t].hp > 0 {
        let col = bits.trailing_zeros() as usize;
        bits &= bits - 1;
        status::stack(b, ctx, col, seq);
    }
    if loss.reflect && b.actors[t].alive_on_map() {
        if let Some(a) = ctx
            .source
            .filter(|&a| b.actors[a].alive_on_map() && b.actors[a].side != b.actors[t].side)
        {
            let n = roll(b, 8, 12);
            deal(
                b,
                Some(t),
                a,
                NECRO,
                n,
                0,
                Mode::Reflect,
                false,
                false,
                false,
                seq,
            );
        }
    }
}

fn roll(b: &mut FlatBattleState, lo: i32, hi: i32) -> f32 {
    if b.expected_afterstate_mode || lo == hi {
        (lo + hi) as f32 * 0.5
    } else {
        b.rng.randint(lo, hi) as f32
    }
}

/// Group every hit belonging to one skill under this sequence number.
pub fn begin_action(b: &mut FlatBattleState) -> u32 {
    b.skill_exec_seq = b.skill_exec_seq.wrapping_add(1).max(1);
    b.skill_exec_seq
}

/// One explicit elemental channel. A burst, tick or reflection must use its
/// own mode so the secondary damage cannot stack or start another burst.
pub fn deal(
    b: &mut FlatBattleState,
    source: Option<usize>,
    target: usize,
    col: usize,
    amount: f32,
    pct: u8,
    mode: Mode,
    stack: bool,
    share: bool,
    head: bool,
    seq: u32,
) -> i16 {
    if target >= b.n_actors
        || !b.actors[target].alive_on_map()
        || b.actors[target].hp <= 0
        || amount <= 0.0
        || !(1..8).contains(&col)
    {
        return 0;
    }
    let source = source.filter(|&i| i < b.n_actors && b.actors[i].alive());
    let ctx = Impact {
        source,
        target,
        head,
        mode,
        share,
        melee: false,
    };
    let mut packet = Packet::one(col, amount, pct.min(100), stack);
    packet.blocked = mode == Mode::Direct
        && b.actors[target].elem.guarded
        && source.is_some()
        && b.actors[target].elem.immune & (1 << col) == 0;
    let mut rng = b.rng;
    let loss = resolve(
        b,
        ctx,
        &packet,
        (0.0, 0.0),
        (!b.expected_afterstate_mode).then_some(&mut rng),
    );
    b.rng = rng;
    let old = b.actors[target].hp;
    let hp = hp_loss(loss.hp, b.actors[target].elem.minimum);
    pay_mount(b, target, &loss, 1.0);
    strip(b, source, target, head, loss.wear.ceil() as i16);
    hurt(b, source, target, hp);
    let lost = (old - b.actors[target].hp).max(0).min(old);
    if hp < old || loss.linked.is_some() {
        let mut follow = loss;
        if hp >= old {
            follow.stack = 0;
        }
        after(b, ctx, &follow, seq);
    }
    if b.actors[target].alive() && (loss.mount > 0 || loss.saddle > 0) {
        mount::settle(b, target);
    }
    lost
}

pub fn direct(
    b: &mut FlatBattleState,
    source: usize,
    target: usize,
    col: usize,
    amount: f32,
    seq: u32,
) -> i16 {
    if col >= ARMOR_SHARE.len() {
        return 0;
    }
    deal(
        b,
        Some(source),
        target,
        col,
        amount,
        ARMOR_SHARE[col],
        Mode::Direct,
        true,
        true,
        false,
        seq,
    )
}

pub(super) fn spend_channels(
    b: &mut FlatBattleState,
    source: usize,
    target: usize,
    packet: &Packet,
    seq: u32,
) {
    b.actors[source].front.spent |= packet.spent_fh;
    if packet.spent&64!=0 {b.actors[source].front.returned_ijirok=false;}
    if packet.crushed {b.actors[source].front.crush_ready=false;}
    let owner = &mut b.actors[source].elem;
    owner.begin_owner(seq);
    owner.used_round |= packet.spent;
    if packet.weapon && !owner.oil_used && owner.weapon.oil > 0 {
        owner.weapon.oil -= 1;
        owner.oil_used = true;
    }
    let t = &mut b.actors[target].elem;
    t.begin_target(seq);
    t.weapon_hit |= packet.weapon;
}

/// Fixed hits (ram, fall, area impact) have no weapon channel. The impact
/// itself may carry an explicit once-per-round holy or frost component.
pub(super) fn fixed_packet(
    b: &mut FlatBattleState,
    source: usize,
    target: usize,
    raw: f32,
    physical: (i32, i32),
    ram: Option<bool>,
) -> (i32, i32, Loss) {
    let mut parts = Packet::default();
    if let Some(holy) = ram {
        let u = &mut b.actors[source];
        if holy && u.elem.used_round & 16 == 0 {
            u.elem.used_round |= 16;
            parts.push(HOLY, roll(b, 6, 10), 0.0, ARMOR_SHARE[HOLY], true);
        }
        if b.actors[source].elem.soul36 {
            parts.push(ICE, (raw * 0.15).floor(), 0.0, 0, false);
        }
    }
    let ctx = Impact {
        source: Some(source),
        target,
        head: false,
        mode: Mode::Direct,
        share: true,
        melee: true,
    };
    let mut rng = b.rng;
    let x = resolve(
        b,
        ctx,
        &parts,
        (physical.0 as f32, physical.1 as f32),
        (!b.expected_afterstate_mode).then_some(&mut rng),
    );
    b.rng = rng;
    pay_mount(b, target, &x, 1.0);
    (
        hp_loss(x.hp, b.actors[target].elem.minimum) as i32,
        x.wear.ceil() as i32,
        x,
    )
}
