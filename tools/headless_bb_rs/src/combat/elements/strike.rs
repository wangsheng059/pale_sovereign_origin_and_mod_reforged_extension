//! Split physical and converted damage before armor. Weapon channels are
//! applied once per action/target, with a shared oil charge for the whole swing.
use super::*;
use crate::combat::profile::MountStrike;

#[derive(Default, Clone, Copy)]
pub(in crate::combat) struct Prepared {
    pub reg: f32,
    pub arm: f32,
    rule: ChannelRule,
    converted: f32,
    pub active: bool,
}

#[inline]
pub(in crate::combat) fn prepare_physical(
    a: &FlatActor,
    t: &FlatActor,
    p: &AttackProfile,
    reg: f32,
    arm: f32,
) -> Prepared {
    let mut raw = Prepared {
        reg,
        arm,
        ..Default::default()
    };
    if !a.elem.enabled() && !t.elem.enabled() {
        return raw;
    }
    raw.active = true;
    let rule = if p.ghost_touch {
        ChannelRule::PureNecro
    } else if p.is_soul_strike {
        ChannelRule::SoulStrike
    } else if p.mount_strike == MountStrike::DragonBreath {
        ChannelRule::Necro
    } else if p.is_vampire_bite && !a.elem.is_vampire_low {
        ChannelRule::VampireBite
    } else if p.sec_flags & SEC_FL_FLAMING_ARROWS != 0 {
        ChannelRule::FlamingArrows
    } else if p.is_flames() {
        ChannelRule::Fire
    } else {
        p.channel
    };
    raw.rule = rule;
    if let Some((_, share)) = rule.full() {
        raw.converted = if share == 100 { arm.max(reg) } else { reg };
        raw.reg = 0.0;
        raw.arm = 0.0;
    } else if reg > 0.0 && matches!(rule, ChannelRule::FrostPeck | ChannelRule::VampireBite) {
        raw.converted = (reg * 0.25).floor();
        raw.reg = reg - raw.converted;
        raw.arm *= raw.reg / reg;
    }
    raw
}

pub(in crate::combat) fn strike_packet(
    b: &FlatBattleState,
    source: usize,
    target: usize,
    p: &AttackProfile,
    raw: Prepared,
    seq: u32,
    mut rng: Option<&mut FastRng>,
) -> Packet {
    let a = &b.actors[source];
    let t = &b.actors[target];
    let mut packet = Packet::default();
    if !raw.active {
        return packet;
    }
    let rule = raw.rule;
    if let Some((col, pct)) = rule.full() {
        let mut packet = Packet::one(col, raw.converted, pct, pct != 100);
        packet.blocked =
            t.elem.guarded && t.elem.immune & (1 << col) == 0 && (pct != 100 || t.body_arm > 0);
        return packet;
    }
    packet.blocked = t.elem.guarded;
    if raw.converted > 0.0 {
        let col = if rule == ChannelRule::FrostPeck {
            ICE
        } else {
            NECRO
        };
        packet.push(col, raw.converted, 0.0, ARMOR_SHARE[col], true);
    }
    let mut roll = |lo: u8, hi: u8| {
        if lo == hi || rng.is_none() {
            (f32::from(lo) + f32::from(hi)) * 0.5
        } else {
            rng.as_mut().unwrap().randint(i32::from(lo), i32::from(hi)) as f32
        }
    };
    let weapon = mount::mainhand_hit(a, p);
    let w = &a.elem.weapon;
    let secondary = p.is_whirl_extra || p.is_flail_spin_extra || p.astray;
    if weapon {
        packet.hammer = w.bits & W_HAMMER != 0;
        if w.bits & W_SUNDER != 0 {
            packet.pierce = 8;
        }
        if w.bits & W_SKULLSPLITTER != 0 {
            packet.fracture = 12;
        }
        if a.elem.necro_rate > 0 {
            packet.push(
                NECRO,
                (raw.reg * f32::from(a.elem.necro_rate) * 0.01).floor(),
                0.0,
                0,
                false,
            );
        }
    }
    if weapon && (seq == 0 || t.elem.action != seq || !t.elem.weapon_hit) {
        packet.weapon = true;
        let same = a.elem.owner_action == seq && seq != 0;
        let rows = if w.oil == 0 && a.elem.oil_used && !same {
            &w.clean
        } else {
            &w.active
        };
        let mut has_fire = false;
        let mut has_holy = false;
        for part in rows {
            let col = part.col as usize;
            if col < FIRE || (rule == ChannelRule::Obelisk && col == NECRO) {
                continue;
            }
            let d = if secondary { 2 } else { 1 };
            let dmg = roll(part.lo / d, part.hi / d);
            packet.push(col, dmg, f32::from(part.undead / d), ARMOR_SHARE[col], true);
            has_fire |= col == FIRE;
            has_holy |= col == HOLY;
        }
        if rule == ChannelRule::FlamingArrows && !has_fire {
            packet.push(FIRE, roll(6, 9), 0.0, 75, true);
        }
        if !secondary && !p.is_ranged && a.elem.racial.col != 0 && a.elem.used_round & 1 == 0 {
            let r = a.elem.racial;
            let col = r.col as usize;
            if col != HOLY || t.elem.undead && !has_holy {
                packet.push(col, roll(r.lo, r.hi), 0.0, ARMOR_SHARE[col], true);
                packet.spent |= 1;
            }
        }
        use crate::state::frontier::{AXE_CHILL, BOILING, CARRIES_AXE, DIVER, WYVERN_HOWL};
        if !secondary && !p.is_ranged {
            for (k,col) in [(BOILING,NECRO),(WYVERN_HOWL,ACID),(AXE_CHILL,ICE)] {
                if !a.front.ready(k) || k==AXE_CHILL && !a.front.has(CARRIES_AXE) && a.wep_is_axe==0 {continue;}
                packet.push(col,roll(5,8),0.,ARMOR_SHARE[col],false);
                packet.spent_fh|=1<<k;
            }
        }
        if a.front.hunter_bat && a.mount.riding && a.mount.breed==MountBreed::HunterBat && b.map.is_night
            && !p.is_ranged && a.elem.used_round&32==0 {
            packet.push(NECRO,roll(3,5),0.,20,true);
            packet.spent|=32;
        }
        if a.front.has(DIVER) && a.mount.riding && a.mount.breed==MountBreed::FrostEagle && a.is_airborne()
            && p.is_ranged && !t.is_airborne() && a.flags&FL_IS_THROW!=0 && a.elem.used_round&16==0 {
            packet.push(ICE,roll(4,7),0.,35,true);
            packet.spent|=16;
        }
        if !secondary && w.bits & W_SUN_BOW != 0 && a.elem.used_round & 2 == 0 {
            packet.push(FIRE, roll(7, 11), 0.0, 75, true);
            packet.spent |= 2;
        }
        if b.map.is_night
            && w.bits & W_MOON != 0
            && a.elem.used_round & 4 == 0
            && !rows.iter().any(|r| r.col == ICE as u8)
        {
            packet.push(ICE, roll(6, 10), 0.0, 35, true);
            packet.spent |= 4;
        }
    }
    if a.front.returned_ijirok && !p.is_ranged && a.elem.used_round&64==0 {
        packet.push(ICE,roll(12,18),0.,35,true);
        packet.spent|=64;
    }
    if a.elem.soul36 && (p.is_knockback || p.is_shield_bash) {
        packet.push(ICE, (raw.reg * 0.15).floor(), 0.0, 0, false);
    }
    match rule {
        ChannelRule::SoulStrike => packet.push(
            NECRO,
            (a.effective_necro_will() as f32 * 0.2).floor(),
            0.0,
            0,
            true,
        ),
        ChannelRule::HolySmite => packet.push(HOLY, 16.0, 0.0, 0, true),
        ChannelRule::MireSlam => packet.push(ACID, roll(8, 12), 0.0, 85, true),
        ChannelRule::Obelisk => packet.push(NECRO, roll(20, 30), 0.0, 20, true),
        ChannelRule::SkullCrush if t.bleed_stacks > 0 || a.front.crush_ready => {
            packet.crushed=true;
            packet.push(NECRO, roll(10, 14), 0.0, 20, true)
        }
        ChannelRule::IronscarSlam => packet.fracture = packet.fracture.max(10),
        ChannelRule::AcidBite | ChannelRule::FlameBite | ChannelRule::FrostFist
            if a.elem.used_round & 8 == 0 =>
        {
            let (col, n) = match rule {
                ChannelRule::FrostFist => (ICE, roll(6, 10)),
                ChannelRule::AcidBite => (ACID, roll(8, 12)),
                _ => (FIRE, roll(8, 12)),
            };
            packet.push(col, n, 0.0, ARMOR_SHARE[col], true);
            packet.spent |= 8;
        }
        _ => {}
    }
    packet
}

/// Preview an explicit skill packet, including the durability absorbed by
/// the current saddle and mount. It never changes the board or action ledger.
pub fn forecast_element(
    b: &FlatBattleState,
    source: usize,
    target: usize,
    col: usize,
    amount: f32,
    pct: u8,
    share: bool,
) -> (f32, f32, f32) {
    if source >= b.n_actors || target >= b.n_actors || !(1..8).contains(&col) {
        return (0.0, 0.0, 0.0);
    }
    let ctx = Impact {
        source: Some(source),
        target,
        head: false,
        mode: Mode::Direct,
        share,
        melee: false,
    };
    let mut packet = Packet::one(col, amount, pct.min(100), true);
    packet.blocked =
        b.actors[target].elem.guarded && b.actors[target].elem.immune & (1 << col) == 0;
    let x = resolve(b, ctx, &packet, (0.0, 0.0), None);
    (x.hp, x.wear, f32::from(x.mount) + f32::from(x.saddle))
}

impl Prepared {
    #[inline]
    pub(in crate::combat) fn rule_is_physical(self) -> bool {
        !self.active || self.rule.full().is_none()
    }
}
