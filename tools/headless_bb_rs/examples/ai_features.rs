//! Compare zero-copy and explicitly masked model inputs on the same public positions.
//! Accept one board, JSONL boards or frames from tools/ai_parity/decisions.py.
use headless_bb_rs::{search::*, state::*};
use serde_json::{json, Value};

fn finite_equal(left: &[f32], right: &[f32], label: &str, column: &str) {
    assert_eq!(left.len(), right.len(), "{label} {column}");
    for (i, (&x, &y)) in left.iter().zip(right.iter()).enumerate() {
        assert!(
            x.is_finite() && x.to_bits() == y.to_bits(),
            "{label} {column}[{i}] {x} != {y}"
        );
    }
}

fn verify(board: &Value, observed: Option<&Value>, name: &str) -> (usize, usize, usize) {
    let (mut b, mut root, _) =
        parse_live_public_value_with_skill_maps(board, 63017).expect("live board");
    if let Some(id) = observed {
        let id = id
            .as_i64()
            .or_else(|| id.as_str()?.parse().ok())
            .expect("live actor ID");
        root = board["actors"]
            .as_array()
            .unwrap()
            .iter()
            .position(|a| a["id"] == id)
            .expect("observed actor");
        b.active_uid = root as i16;
    }
    assert!(
        root < b.n_actors && b.actors[root].alive_on_map(),
        "{name} invalid root"
    );
    if b.actors[root].side != 0 {
        b.flip_perspective();
    }
    let masked = b.clone_public_belief(0, false);
    let view = PublicBoardView::from_state(&b);
    let new = extract_compact_board(&b);
    let (old, _) = extract_compact_board_from_public(&masked, None);
    assert_eq!(new.n_ent, old.n_ent, "{name}");
    assert_eq!(new.geom, old.geom, "{name}");
    assert_eq!(new.los_u64, old.los_u64, "{name}");
    finite_equal(&new.ent, &old.ent, name, "entity");
    finite_equal(&new.glob, &old.glob, name, "global");
    let (cs, features, n) = extract_public_cands_meta_view(&view, root, None, false);
    let (_, copy, n_ref) = extract_public_cands_meta_from_public(&masked, root, Some(&cs), false);
    assert_eq!(n, n_ref, "{name}");
    finite_equal(&features, &copy, name, "candidate");
    (
        n,
        usize::from(new.n_ent),
        cs.iter()
            .filter(|c| (RIDER_FIRST..=RIDER_LAST).contains(&c.kind))
            .count(),
    )
}

fn run() {
    assert_eq!(
        (
            F_ENT,
            F_PAIR,
            F_GLOBAL,
            F_CAND,
            MAX_NN_ENTITIES,
            MAX_NN_CANDS
        ),
        (68, 8, 16, 36, 64, 32)
    );
    let mut sources = 0;
    for path in std::env::args().skip(1) {
        sources += 1;
        let data = std::fs::read(&path).unwrap();
        let mut frames = 0;
        let mut actions = 0;
        let mut riders = 0;
        let mut max_n = 0;
        let mut record = |board: &Value, actor: Option<&Value>| {
            frames += 1;
            let (n, entities, mounts) = verify(board, actor, &format!("{path}#{frames}"));
            actions += n;
            riders += mounts;
            max_n = max_n.max(entities);
        };
        for raw in serde_json::Deserializer::from_slice(&data).into_iter::<Value>() {
            let v = raw.unwrap();
            if let Some(samples) = v["frames"].as_array() {
                for sample in samples {
                    record(&sample["state"], Some(&sample["observed"]["actor"]));
                }
            } else {
                record(&v, None);
            }
        }
        assert!(frames > 0, "{path} no input");
        println!(
            "{}",
            json!({"file":path,"frames":frames,"candidates":actions,"rider":riders,"maxEntities":max_n})
        );
    }
    assert!(sources > 0, "pass one or more public board files");
}

fn main() {
    std::thread::Builder::new()
        .stack_size(32 << 20)
        .spawn(run)
        .unwrap()
        .join()
        .unwrap();
}
