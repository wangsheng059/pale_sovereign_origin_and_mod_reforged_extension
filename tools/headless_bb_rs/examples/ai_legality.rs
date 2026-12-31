//! Diagnose the gap between an observed order and the tactical shortlist.
//! Forced attempts are reported separately and never fed to the AI score.
use headless_bb_rs::{combat::*, policy::*, state::*};
use serde_json::{json, Value};

fn n(v: &Value) -> i64 {
    v.as_i64()
        .or_else(|| v.as_str()?.parse().ok())
        .unwrap_or(-1)
}
fn trace(file: &str, row: usize, frame: &Value) {
    let (o, v) = (&frame["observed"], &frame["state"]);
    let sid = o["skill"].as_str().unwrap();
    if !matches!(
        sid,
        "actives.spearwall" | "actives.slash" | "actives.raise_undead" | "actives.companions_tame"
    ) {
        return;
    }
    let actors = v["actors"].as_array().unwrap();
    let actor = |id| actors.iter().position(|a| n(&a["id"]) == id);
    let uid = actor(n(&o["actor"])).unwrap();
    let ti = actor(n(&o["target"]));
    let (mut b, _, maps) = parse_live_public_value_with_skill_maps(v, 63017).unwrap();
    b.active_uid = uid as i16;
    let a = &b.actors[uid];
    let tile = (n(&o["toX"]) * b.map.height as i64 + n(&o["toY"])) as i16;
    let slot = maps[uid]
        .slot_sids
        .iter()
        .position(|x| x == sid)
        .map_or(-1, |i| i as i8);
    let mut veto = None;
    let mut potential = None;
    let mut native = None;
    let c = match sid {
        "actives.spearwall" => {
            potential = Some(evaluate_spearwall_potential_rs(&b, uid).valid_for_cand);
            CandidateAction::with_slot(35, slot, a.tile, -1, 0)
        }
        "actives.slash"
            if ti.is_some() && a.primary_attack_slot_idx() == usize::try_from(slot).ok() =>
        {
            let t = ti.unwrap();
            let p = AttackProfile::primary_slot_of(a, slot);
            veto = Some(riposte_counter_risk_rs(&b, uid, t, a.tile, &p).0);
            CandidateAction::with_slot(ATTACK_PRIMARY_KIND, slot, a.tile, t as i16, 0)
        }
        "actives.raise_undead" if tile >= 0 && (tile as usize) < b.map.n_tiles => {
            let flags = b.corpse_raise_info(tile as usize).0;
            native = Some(json!({"known":flags&CORPSE_RFLAG_NATIVE_KNOWN!=0,
                "allowed":can_raise_corpse(flags,false),"range":b.map.tile_dist(a.tile,tile),
                "far":a.slot_range(SSID_RAISE_UNDEAD,1,99).1}));
            CandidateAction::new(25, tile, -1, 0)
        }
        "actives.companions_tame" if ti.is_some() => {
            CandidateAction::new(TAME_KIND, tile, ti.unwrap() as i16, 0)
        }
        _ => return,
    };
    let listed = generate_candidates_unpruned_rs(&b, uid)
        .iter()
        .any(|x| x.kind == c.kind && x.dest_tile == c.dest_tile && x.target_uid == c.target_uid);
    if listed && native.is_none() && sid != "actives.companions_tame" {
        return;
    }
    let resolved = maps[uid].resolve_selected_skill_id(a, &c);
    let mut end = b.fast_clone(63017);
    let ok = resolved == sid && execute_candidate_rs(&mut end, uid, &c, REGIME_NO_FALLBACK) == 1;
    // Reuse the same seed and change one stance in an isolated branch.
    // This counterfactual is excluded from the live decision comparison.
    let mut without_counter = None;
    if let Some(t) = ti.filter(|&t| veto == Some(true) && b.actors[t].effects & EFF_RIPOSTE != 0) {
        let mut alternate = b.fast_clone(63017);
        alternate.actors[t].effects &= !EFF_RIPOSTE;
        if execute_candidate_rs(&mut alternate, uid, &c, REGIME_NO_FALLBACK) == 1 {
            without_counter = Some([
                a.ap - alternate.actors[uid].ap,
                alternate.actors[uid].fat - a.fat,
            ]);
        }
    }
    println!(
        "{}",
        json!({"source":file,"row":row,"n":n(&o["n"]),"skill":sid,"listed":listed,
        "resolved":resolved,"executed":ok,"live":[n(&o["before"])-n(&o["after"]),n(&o["afterFat"])-n(&o["beforeFat"])],
        "paid":[a.ap-end.actors[uid].ap,end.actors[uid].fat-a.fat],
        "withoutRiposte":without_counter,"riposteVeto":veto,"stancePotential":potential,"nativeCorpse":native})
    );
}
fn main() {
    std::thread::Builder::new()
        .stack_size(32 << 20)
        .spawn(|| {
            for file in std::env::args().skip(1) {
                let raw: Value = serde_json::from_slice(&std::fs::read(&file).unwrap()).unwrap();
                for (i, f) in raw["frames"].as_array().unwrap().iter().enumerate() {
                    trace(&file, i, f);
                }
            }
        })
        .unwrap()
        .join()
        .unwrap();
}
