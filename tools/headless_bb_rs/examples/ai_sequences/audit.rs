//! Set AI_SEQUENCE_AUDIT to 1..64. Keep the fixed-seed result for every
//! adjacent pair, and branch only failed pairs for cause analysis. Longer
//! runs use the first board throughout. All later boards are held out.
use super::*;

fn consistent(b: &FlatBattleState) -> bool {
    b.actors[..b.n_actors].iter().enumerate().all(|(i, a)| {
        a.ap >= 0 && a.fat >= 0 && (!a.alive_on_map() || b.occ_actor[a.tile as usize] == i as i16)
    }) && b.occ_actor[..b.map.n_tiles]
        .iter()
        .enumerate()
        .all(|(t, &i)| {
            i < 0
                || (i as usize) < b.n_actors
                    && b.actors[i as usize].alive_on_map()
                    && b.actors[i as usize].tile as usize == t
        })
}

fn subject(b: &FlatBattleState, i: usize, initial: i16, id: i64) -> Value {
    let u = &b.actors[i];
    let seat = if u.tile >= 0 { u.tile } else { initial };
    let corpse =
        |t: i16| (t >= 0 && (t as usize) < b.map.n_tiles).then(|| b.corpse_tile[t as usize]);
    json!({"id":id, "alive":u.alive_on_map(), "tile":u.tile, "hp":u.hp, "body":u.body_arm,
        "head":u.head_arm, "air":u.is_airborne(), "riding":u.mount.riding, "durability":u.mount.dur,
        "nine":u.nine_lives_used, "atOrigin":corpse(initial), "atEnd":corpse(seat)})
}

fn attempt(
    b: &mut FlatBattleState,
    uid: usize,
    actors: &[Value],
    map: &LiveActorSkillMap,
    row: &Value,
    first: bool,
    detailed: bool,
) -> Value {
    let a = &b.actors[uid];
    let (from, hp, ap, fat, mf) = (a.tile, a.hp, a.ap, a.fat, a.mount.fat);
    let id = number(&row["target"]);
    let target = actors.iter().position(|v| v["id"] == id);
    let before = target.map_or(-1, |i| b.actors[i].tile);
    let old = detailed.then(|| target.map(|i| subject(b, i, before, id)));
    let rng = b.rng.state;
    let (result, swap) = if first {
        (fire(b, uid, row, actors, map), false)
    } else {
        follow(b, uid, row, actors, map)
    };
    let u = &b.actors[uid];
    let paid = result == "ok"
        && i64::from(u.ap) == number(&row["after"])
        && i64::from(u.fat) == number(&row["afterFat"]);
    let mut out = json!({"result":result,"paid":paid,"ap":u.ap,"fat":u.fat,"hp":u.hp,"end":u.tile,
        "living":target.map(|i|b.actors[i].alive_on_map()),"targetHp":target.map(|i|b.actors[i].hp),
        "targetTile":target.map(|i|b.actors[i].tile),"random":rng!=b.rng.state,"valid":consistent(b)});
    if detailed {
        out["trace"] = json!({"actor":actors[uid]["id"],"skill":row["skill"],"from":from,"hpBefore":hp,
            "apCost":ap-u.ap,"fatCost":u.fat-fat,"mountFatCost":u.mount.fat-mf,
            "spentBerserk":u.berserk_spent,"swap":swap,"before":old,
            "target":target.map(|i|subject(b,i,before,id)),
            "requestedId":id,"expected":[number(&row["after"]),number(&row["afterFat"])],
            "settled":row["chargeSettled"],"immediate":[row["paidAP"],row["paidFat"]]});
    }
    out
}

pub(super) fn run(frames: &[Value], file: &str, trials: usize) {
    assert!((1..=64).contains(&trials));
    for start in 0..frames.len().saturating_sub(1) {
        let mut stop = start + 1;
        while stop < frames.len()
            && same_turn(&frames[stop - 1]["observed"], &frames[stop]["observed"])
        {
            stop += 1;
        }
        if stop <= start + 1 {
            continue;
        }
        let snapshot = &frames[start]["state"];
        let first = &frames[start]["observed"];
        let actors = snapshot["actors"].as_array().unwrap();
        let uid = actors
            .iter()
            .position(|o| o["id"] == number(&first["actor"]))
            .unwrap();
        let seed = number(&first["turn"]) as u64;
        let (mut root, _, maps) = parse_live_public_value_with_skill_maps(snapshot, seed).unwrap();
        root.active_uid = uid as i16;
        let play = |trial: usize, end: usize| {
            let mut b =
                root.fast_clone(seed.wrapping_add((trial as u64).wrapping_mul(0x9e3779b97f4a7c15)));
            let mut line = Vec::new();
            for frame in &frames[start..end] {
                let v = attempt(
                    &mut b,
                    uid,
                    actors,
                    &maps[uid],
                    &frame["observed"],
                    line.is_empty(),
                    trial == 0,
                );
                let ok = v["result"] == "ok";
                line.push(v);
                if !ok {
                    break;
                }
            }
            line
        };
        let fixed = play(0, stop);
        let exact = fixed.len() >= 2 && fixed[..2].iter().all(|v| v["paid"] == true);
        let mut branches = Vec::new();
        if !exact {
            for i in 1..trials {
                branches.push(play(i, start + 2));
            }
        }
        let out = json!({"source":file,"id":number(&first["n"]),"seed":seed,"class":first["cls"],
            "actions":stop-start,"first":first["skill"],"second":frames[start+1]["observed"]["skill"],
            "fixed":fixed,"alternatives":branches});
        println!("{out}");
    }
}
