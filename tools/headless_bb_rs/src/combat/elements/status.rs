//! Per-action stacking and once-per-round effects of the six schools.
use super::*;

pub(super) fn stack(b: &mut FlatBattleState, ctx: Impact, col: usize, seq: u32) {
    let t = ctx.target;
    let master = ctx.source.is_some_and(|s| b.actors[s].elem.mastery);
    let old = b.actors[t].elem.layers;
    let e = &mut b.actors[t].elem;
    e.begin_target(seq);
    let mask = 1u8 << col;
    if e.stacked & mask != 0 {
        return;
    }
    e.stacked |= mask;
    if (col == HOLY && !e.holy_target) || (col == FIRE && e.ash_vulture) || (col == ICE && e.warmth)
    {
        return;
    }
    if let Some(a) = ctx.source {
        e.source[col - 2] = (a + 1) as u8;
    }
    let n = e.count(col);
    if n == 0 {
        e.ticked &= !mask;
    }
    if n < 3 {
        let life = if col == ICE && e.cloak { 1 } else { 2 };
        e.layers[col - 2] |= life << (n * 2);
    }
    let n = e.count(col);
    if matches!(col, ACID | THUNDER) && n >= 2 && e.rock {
        e.rock_turns = 2;
        e.status_tick = false;
    }
    let burst = !e.burst && n >= if master { 2 } else { 3 };
    if burst {
        e.burst = true;
        e.layers[col - 2] = 0;
    }
    b.actors[t].apply_layer_change(old);
    if !burst {
        return;
    }
    if let Some(a) = ctx.source.filter(|_| master) {
        let u = &mut b.actors[a];
        u.elem.begin_owner(seq);
        let restored = (4 - u.elem.restored).min(u.fat.clamp(0, 4) as u8);
        u.fat -= i16::from(restored);
        u.elem.restored += restored;
    }
    burst_effect(b, ctx, col, seq);
}

fn burst_effect(b: &mut FlatBattleState, ctx: Impact, col: usize, seq: u32) {
    let t = ctx.target;
    let (lo, hi) = [
        (0, 0),
        (0, 0),
        (12, 18),
        (8, 14),
        (10, 16),
        (0, 0),
        (14, 22),
        (12, 18),
    ][col];
    let n = roll(b, lo, hi);
    if col == ACID {
        let wear = (armor(&b.actors[t], ctx.head) * 0.15).floor().min(35.0) as i16;
        strip(b, ctx.source, t, ctx.head, wear);
        let u = &mut b.actors[t];
        if u.effects & EFF_DENTED_ARMOR == 0 || u.elem.dent_turns > 0 {
            u.elem.dent_turns = 2;
        }
        u.effects |= EFF_DENTED_ARMOR;
        return;
    }
    // Select the victims before primary death. Fire can hit friends. Lightning
    // jumps to at most two enemies sorted by distance, health fraction and id.
    let mut victims = Vec::new();
    if matches!(col, FIRE | THUNDER) {
        let center = &b.actors[t];
        for (id, u) in b.actors[..b.n_actors].iter().enumerate() {
            if id == t || !u.alive_on_map() || !u.same_layer(center) || u.non_combatant() {
                continue;
            }
            if col == THUNDER && ctx.source.is_none_or(|a| u.side == b.actors[a].side) {
                continue;
            }
            let d = b.map.tile_dist(center.tile, u.tile);
            if d > if col == FIRE { 1 } else { 2 }
                || (b.map.levels[center.tile as usize] - b.map.levels[u.tile as usize]).abs() > 1
            {
                continue;
            }
            victims.push((d, u.hp_pct(), id));
        }
        victims.sort_unstable_by(|x, y| {
            x.0.cmp(&y.0)
                .then_with(|| x.1.total_cmp(&y.1))
                .then(x.2.cmp(&y.2))
        });
        if col == THUNDER {
            victims.truncate(2);
        }
    }
    let pct = if matches!(col, HOLY | NECRO) {
        0
    } else {
        ARMOR_SHARE[col]
    };
    let lost = deal(
        b,
        ctx.source,
        t,
        col,
        n,
        pct,
        Mode::Burst,
        false,
        false,
        false,
        seq,
    );
    if let Some(a) = ctx.source.filter(|&a| col == NECRO && b.actors[a].alive()) {
        let owner = &mut b.actors[a];
        owner.elem.begin_owner(seq);
        let heal = (lost * 3 / 10).min(10 - i16::from(owner.elem.drained));
        if heal > 0 {
            owner.elem.drained += heal as u8;
            owner.heal_hp_uc_aware(heal);
        }
    }
    for (_, _, other) in victims {
        deal(
            b,
            ctx.source,
            other,
            col,
            n * if col == FIRE { 0.4 } else { 0.5 },
            pct,
            Mode::Burst,
            false,
            false,
            false,
            seq,
        );
    }
    if !b.actors[t].alive_on_map() {
        return;
    }
    if col == ICE {
        let e = &mut b.actors[t].elem;
        if e.boss && e.freeze_lock > 0 {
            return;
        }
        e.freeze_lock = 2;
        e.pending_freeze = if e.boss { 1 } else { 2 };
    }
    if col == HOLY {
        crate::combat::morale::check_mental(b, t, -1, -8);
        let u = &mut b.actors[t];
        if u.berserk_rage_stacks > 0 {
            u.berserk_rage_stacks = 0;
        } else if u.effects & EFF_ADRENALINE != 0 {
            u.effects &= !EFF_ADRENALINE;
            u.adrenaline_turns = 0;
        } else if u.effects & EFF_INDOMITABLE != 0 {
            u.effects &= !EFF_INDOMITABLE;
        } else {
            u.effects &= !EFF_SHIELDWALL;
        }
    }
}

pub fn tick(b: &mut FlatBattleState, uid: usize) {
    if !b.actors[uid].alive_on_map() || !b.actors[uid].elem.enabled() {
        return;
    }
    vial_tick(b, uid, 0);
    vial_tick(b, uid, 1);
    if !b.actors[uid].alive_on_map() {
        return;
    }
    let e = &mut b.actors[uid].elem;
    if !e.status_tick {
        e.status_tick = true;
        e.rock_turns = e.rock_turns.saturating_sub(1);
        e.fracture_turns = e.fracture_turns.saturating_sub(1);
        if e.fracture_turns == 0 {
            e.fracture = 0;
        }
    }
    for col in FIRE..=NECRO {
        let e = &mut b.actors[uid].elem;
        let n = e.count(col);
        if n == 0 || e.ticked & (1 << col) != 0 {
            continue;
        }
        e.ticked |= 1 << col;
        let src = e.source[col - 2].checked_sub(1).map(usize::from);
        let src = src.filter(|&v| v < b.n_actors && b.actors[v].alive());
        if col == FIRE || col == HOLY && b.actors[uid].elem.holy_target {
            let mut amount = 0.0;
            for _ in 0..n {
                amount += roll(b, 4, if col == FIRE { 5 } else { 6 });
            }
            deal(
                b,
                src,
                uid,
                col,
                amount,
                ARMOR_SHARE[col],
                Mode::Periodic,
                false,
                false,
                false,
                b.skill_exec_seq,
            );
        }
        if col == ACID {
            for head in [true, false] {
                strip(b, src, uid, head, i16::from(n) * 5);
            }
        }
        if !b.actors[uid].alive_on_map() {
            return;
        }
        let before = b.actors[uid].elem.layers;
        let mut cell = 0;
        let mut shift = 0;
        for i in 0..n {
            let life = (before[col - 2] >> (2 * i)) & 3;
            if life > 1 {
                cell |= (life - 1) << shift;
                shift += 2;
            }
        }
        b.actors[uid].elem.layers[col - 2] = cell;
        b.actors[uid].apply_layer_change(before);
    }
}

pub fn next_round(a: &mut FlatActor) {
    let e = &mut a.elem;
    if !e.enabled() {
        return;
    }
    e.freeze_lock = e.freeze_lock.saturating_sub(1);
    e.frozen = std::mem::take(&mut e.pending_freeze);
    if e.dent_turns > 0 {
        e.dent_turns -= 1;
        if e.dent_turns == 0 {
            a.effects &= !EFF_DENTED_ARMOR;
        }
    }
    e.vial_ticked = 0;
    e.ticked = 0;
    e.status_tick = false;
    e.used_round = 0;
}

/// A vial has its own periodic effect, independent of a direct school's stacks.
/// Holy water applies its first pulse immediately. Acid begins on wait/end.
pub fn apply_vial(b: &mut FlatBattleState, uid: usize, target: usize, holy: bool) {
    let t = &mut b.actors[target];
    if !t.alive_on_map() {
        return;
    }
    let i = usize::from(holy);
    if (holy && !(t.elem.undead || t.is_undead())) || (!holy && t.body_arm <= 0 && t.head_arm <= 0)
    {
        return;
    }
    t.elem.vial_source[i] = (uid + 1) as u8;
    t.elem.vial_turns[i] = 3;
    if holy {
        vial_tick(b, target, i);
    }
}

fn vial_tick(b: &mut FlatBattleState, target: usize, i: usize) {
    let e = &mut b.actors[target].elem;
    if e.vial_turns[i] == 0 || e.vial_ticked & (1 << i) != 0 {
        return;
    }
    e.vial_ticked |= 1 << i;
    e.vial_turns[i] -= 1;
    let src = e.vial_source[i].checked_sub(1).map(usize::from);
    let seq = b.skill_exec_seq;
    if i == 1 {
        deal(
            b,
            src,
            target,
            HOLY,
            20.0,
            ARMOR_SHARE[HOLY],
            Mode::Periodic,
            false,
            true,
            false,
            seq,
        );
    } else {
        for head in [true, false] {
            let raw = armor(&b.actors[target], head) * 0.20;
            deal(
                b,
                src,
                target,
                ACID,
                raw,
                100,
                Mode::Periodic,
                false,
                true,
                head,
                seq,
            );
        }
    }
}

/// Keep delayed value separate from direct HP. In particular, a splash or
/// next-turn burn must never make a lethal-hit test succeed on this strike.
pub(in crate::combat) fn followup_value(
    b: &FlatBattleState,
    actor: usize,
    target: usize,
    head: bool,
    hit: Loss,
) -> f32 {
    let a = &b.actors[actor];
    let t = &b.actors[target];
    if hit.stack == 0 || hit.hp.round() >= f32::from(t.hp) {
        return 0.0;
    }
    let mut extra = 0.0;
    let mut burst = false;
    let mut bits = hit.stack;
    while bits != 0 {
        let col = bits.trailing_zeros() as usize;
        bits &= bits - 1;
        if (col == HOLY && !t.elem.holy_target)
            || (col == FIRE && t.elem.ash_vulture)
            || (col == ICE && t.elem.warmth)
        {
            continue;
        }
        if burst || t.elem.count(col) < if a.elem.mastery { 1 } else { 2 } {
            extra += [0.0, 0.0, 4.0, 3.0, 3.0, 4.0, 6.0, 3.0][col];
            continue;
        }
        burst = true;
        if col == ACID {
            extra += ((armor(t, head) - hit.wear).max(0.0) * 0.15)
                .floor()
                .min(35.0)
                * 0.6;
            continue;
        }
        let mean = [0.0, 0.0, 15.0, 11.0, 13.0, 0.0, 18.0, 15.0][col];
        let forecast = |i: usize, base: f32, remaining: f32| {
            let unit = &b.actors[i];
            let e = &unit.elem;
            if e.immune & (1 << col) != 0 {
                return (0.0, 0.0);
            }
            let mut bonus = i16::from(a.elem.bonus[col]) + if a.elem.mastery { 35 } else { 0 };
            if matches!(col, ICE | NECRO) && b.near_necro_master(actor) {
                bonus += 15;
            }
            let mut n = base
                * (100 + bonus) as f32
                * 0.01
                * (100 - e.resist_at(col, b.magic_bonus(i), 0, false, unit.body_arm > 0)) as f32
                * 0.01;
            if e.flesh {
                n *= 0.9;
            }
            if e.light || unit.crus_light_shield_turns > 0 {
                n *= 0.85;
            }
            if e.petrified {
                n *= 0.75;
            }
            let (hp, wear) = distribute(
                n,
                remaining,
                if matches!(col, HOLY | NECRO) {
                    0
                } else {
                    ARMOR_SHARE[col]
                },
            );
            let hp = hp.min(f32::from(unit.hp));
            (hp, hp + wear * 0.35)
        };
        let remaining = (armor(t, false) - if head { 0.0 } else { hit.wear }).max(0.0);
        let (loss, score) = forecast(target, mean, remaining);
        extra += score;
        if col == NECRO {
            let heal = ((loss * 0.30).floor() as i16).min(10).min(a.hp_max - a.hp);
            extra += f32::from(a.elem.heal(heal));
        }
        if matches!(col, FIRE | THUNDER) {
            let mut nearest = [(i32::MAX, 2.0, usize::MAX); 2];
            for (i, u) in b.actors[..b.n_actors].iter().enumerate() {
                if i == target || !u.alive_on_map() || u.non_combatant() || !u.same_layer(t) {
                    continue;
                }
                let friend = u.side == a.side;
                if col == THUNDER && friend || !friend && !b.tracks_foe(actor, i) {
                    continue;
                }
                let distance = b.map.tile_dist(t.tile, u.tile);
                if distance > if col == FIRE { 1 } else { 2 }
                    || (b.map.levels[t.tile as usize] - b.map.levels[u.tile as usize]).abs() > 1
                {
                    continue;
                }
                if col == FIRE {
                    let splash = forecast(i, mean * 0.4, armor(u, false)).1;
                    extra += if friend { -splash } else { splash };
                } else {
                    let key = (distance, u.hp_pct(), i);
                    if key < nearest[0] {
                        nearest[1] = nearest[0];
                        nearest[0] = key;
                    } else if key < nearest[1] {
                        nearest[1] = key;
                    }
                }
            }
            for (_, _, i) in nearest {
                if i < b.n_actors {
                    extra += forecast(i, mean * 0.5, armor(&b.actors[i], false)).1;
                }
            }
        }
    }
    extra
}
