//! Shared high-mass collision geometry for the cavalry AI and the actual hit.
use super::charge::place;
use super::mount::fixed_hit;
use super::movement::settle_push;
use crate::state::{frontier::INDESTRUCTIBLE, *};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Stop {
    Free,
    Wall,
    Actor(usize),
    Resist,
    Fixed,
}

#[derive(Clone, Copy, Debug)]
pub(crate) struct Line {
    pub end: i16,
    pub steps: i32,
    pub left: i32,
    pub fall: i32,
    pub dir: usize,
    pub stop: Stop,
}

impl Line {
    pub fn bonus(self, b: &FlatBattleState, uid: usize) -> f32 {
        match self.stop {
            Stop::Actor(t) if b.actors[t].side == b.actors[uid].side => -1.8,
            Stop::Wall => 1.1,
            Stop::Actor(_) => 0.8,
            _ => 0.2 * self.steps as f32 + 0.4 * self.fall as f32,
        }
    }
}

fn fixed(a: &FlatActor) -> bool {
    a.is_airborne() || a.front_size() >= 9
}
fn hard(a: &FlatActor) -> bool {
    a.flags & FL_IMM_KB != 0 || a.front.immune_to_push()
}
fn mounted(a: &FlatActor) -> bool {
    a.mount.riding && a.mount.rider != RiderKind::Spectral
}

pub(crate) fn line(
    b: &FlatBattleState,
    uid: usize,
    target: usize,
    origin: i16,
    preview: bool,
) -> Line {
    let t = &b.actors[target];
    let mut here = t.tile;
    let mut out = Line {
        end: here,
        steps: 0,
        left: 0,
        fall: 0,
        dir: 0,
        stop: Stop::Fixed,
    };
    if !t.alive_on_map() || origin < 0 || fixed(t) || t.is_rooted() {
        return out;
    }
    let Some(dir) = b.map.neighbors[origin as usize]
        .iter()
        .position(|&v| v == here)
    else {
        return out;
    };
    out.dir = dir;
    if hard(t) {
        out.stop = Stop::Resist;
        return out;
    }
    out.stop = Stop::Free;
    let limit = if t.front_size() > 5 || mounted(t) {
        1
    } else {
        3
    };
    out.left = limit;
    let mut descent = 0;
    for i in 1..=limit {
        let next = b.map.neighbors[here as usize][dir];
        if next < 0 {
            out.stop = Stop::Wall;
            break;
        }
        let nt = next as usize;
        let dl = i32::from(b.map.levels[nt]) - i32::from(b.map.levels[here as usize]);
        if dl >= 2
            || matches!(super::terrain_type(b, next), Some(0 | 9))
            || b.map.static_blocked[nt] != 0
            || b.field
                .terrain
                .as_deref()
                .is_some_and(|m| frontier::Terrain::has(&m.impassable, next))
        {
            out.stop = Stop::Wall;
            break;
        }
        descent += (-dl - 1).max(0);
        if let Ok(k) = usize::try_from(b.occ_actor[nt]) {
            let other = &b.actors[k];
            if !other.alive_on_map()
                || (preview && other.side != b.actors[uid].side && !b.can_pinpoint(uid, origin, k))
            {
                break;
            }
            if other.is_airborne() {
                if i == limit {
                    break;
                }
                here = next;
                continue;
            }
            out.stop = if b.map.levels[nt] == b.map.levels[out.end as usize] {
                Stop::Actor(k)
            } else {
                Stop::Wall
            };
            break;
        }
        here = next;
        out.end = next;
        out.steps = i;
        out.left = limit - i;
        out.fall = descent;
    }
    out
}

fn crush(b: &mut FlatBattleState, a: usize, t: usize, raw: i32, stun: bool) {
    if !b.actors[t].alive_on_map() || fixed(&b.actors[t]) || b.actors[t].front.has(INDESTRUCTIBLE) {
        return;
    }
    fixed_hit(b, a, t, raw, 0.45, false);
    if !b.actors[t].alive() {
        return;
    }
    if stun && b.actors[t].flags & FL_IMM_STUN == 0 {
        b.stun(t, 1);
    } else {
        b.stagger(t);
    }
}

pub(crate) fn push(b: &mut FlatBattleState, a: usize, t: usize, power: i32) -> bool {
    let p = line(b, a, t, b.actors[a].tile, false);
    let minor = ((power * 15 + 50) / 100).max(1);
    if p.stop == Stop::Fixed {
        return false;
    }
    if p.stop == Stop::Resist {
        crush(b, a, t, minor, false);
        return false;
    }
    if p.steps > 0 {
        b.actors[t].effects &= !(EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE);
        place(b, t, p.end);
        settle_push(b, t);
        if !b.actors[t].alive_on_map() || b.actors[t].tile != p.end {
            return false;
        }
        if p.fall > 0 {
            fixed_hit(b, a, t, p.fall * 10, 1.0, false);
        }
        if !b.actors[t].alive_on_map() {
            return false;
        }
    }
    match p.stop {
        Stop::Wall => {
            crush(b, a, t, 20 + 10 * p.left, true);
            true
        }
        Stop::Actor(k) => {
            let other = b.map.neighbors[p.end as usize][p.dir];
            if other < 0
                || b.occ_actor[other as usize] != k as i16
                || !b.actors[k].alive_on_map()
                || b.actors[k].is_airborne()
            {
                return false;
            }
            let raw = 18 + 8 * p.left;
            crush(b, a, t, raw, false);
            if fixed(&b.actors[k]) || b.actors[k].front.has(INDESTRUCTIBLE) {
                return false;
            }
            let rooted = b.actors[k].is_rooted();
            let immune = hard(&b.actors[k]);
            crush(b, a, k, if immune && !rooted { minor } else { raw }, false);
            let second = &b.actors[k];
            if !rooted && !immune && second.alive_on_map() && !mounted(second) && second.mass <= 60
            {
                let tile = second.tile as usize;
                let dest = b.map.neighbors[tile][p.dir];
                if dest >= 0
                    && b.occ_actor[dest as usize] < 0
                    && b.map.static_blocked[dest as usize] == 0
                    && !matches!(super::terrain_type(b, dest), Some(0 | 9))
                    && b.map.levels[dest as usize] == b.map.levels[tile]
                {
                    place(b, k, dest);
                    settle_push(b, k);
                }
            }
            false
        }
        _ => false,
    }
}
