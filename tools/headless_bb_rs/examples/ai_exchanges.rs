//! Compare a native before/after weapon change with a single generated swap.
use headless_bb_rs::{combat::*, policy::*, state::*};
use serde_json::{json, Value};

fn main() {
    std::thread::Builder::new().stack_size(32<<20).spawn(|| {
        for file in std::env::args().skip(1) {
            assert!(file.ends_with("_pre.board"));
            let input: Value = serde_json::from_slice(&std::fs::read(&file).unwrap()).unwrap();
            let (b, uid, maps)=parse_live_public_value_with_skill_maps(&input,63).unwrap();
            let (after, other, names)=parse_live_public_json_with_skill_maps(
                &std::fs::read_to_string(file.replace("_pre.board","_post.board")).unwrap(),63).unwrap();
            let is_swap=|c:&CandidateAction| c.kind==QH_SWAP_KIND && c.dest_tile==QH_SUB_LANCE;
            let exchange=generate_candidates_rs(&b,uid,32).into_iter().find(is_swap)
                .unwrap_or_else(|| panic!("missing switch in {file}"));
            let mut end=b.fast_clone(63);
            assert_eq!(execute_candidate_rs(&mut end,uid,&exchange,REGIME_NO_FALLBACK),1);
            let stats=|a:&FlatActor| {
                let p=AttackProfile::primary_of(a);
                json!({"ap":a.ap,"fat":a.fat,"maxFat":a.fat_max,"lance":a.lance.held,
                    "skillAP":p.ap_cost,"skillFat":p.fat_cost,"min":a.dmg_min,"max":a.dmg_max,
                    "reach":a.wep_reach,"maxRange":p.max_r,"quick":a.quick_hands_spent,
                    "school":a.elem.weapon.active.map(|f|[f.col,f.lo,f.hi,f.undead])})
            };
            let (a,z)=(&end.actors[uid],&after.actors[other]);
            let action=|a:&FlatActor| CandidateAction::with_slot(ATTACK_PRIMARY_KIND,
                a.primary_attack_slot_idx().unwrap() as i8,a.tile,-1,0);
            let new_id=maps[uid].resolve_selected_skill_id(a,&action(a));
            let observed=names[other].resolve_selected_skill_id(z,&action(z));
            let again=generate_candidates_unpruned_rs(&end,uid).iter().any(is_swap);
            let mut result=json!({"case":std::path::Path::new(&file).file_stem().unwrap().to_string_lossy(),
                "before":stats(&b.actors[uid]),"expected":stats(z),"sim":stats(a),
                "skill":new_id,"actual":observed,"secondSwitch":again});
            let ok=!again && !new_id.is_empty() && new_id==observed && stats(a)==stats(z);
            result["ok"]=json!(ok);
            println!("{result}");
                assert!(ok, "the simulated exchange diverged from {file}");
            assert!(!again && a.lance.held != b.actors[uid].lance.held);
            assert_eq!(execute_candidate_rs(&mut end,uid,&exchange,REGIME_NO_FALLBACK),0);
        }
    }).unwrap().join().unwrap();
}
