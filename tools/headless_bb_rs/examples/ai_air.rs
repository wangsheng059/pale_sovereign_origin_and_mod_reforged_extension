//! Cross-check the real action prices and state captured by ai_parity/air.nut.
//! cargo run --offline --no-default-features --example ai_air -- ../../dist/ai_v63/air2
use headless_bb_rs::{combat::*, policy::*, state::*};
use serde_json::{json, Value};
fn n(v: &Value) -> i16 {
    v.as_str().unwrap().parse().unwrap()
}
fn main() {
    std::thread::Builder::new().stack_size(32<<20).spawn(||{
        for prefix in std::env::args().skip(1){
            let data:Value=serde_json::from_slice(&std::fs::read(format!("{prefix}.json")).unwrap()).unwrap();
            assert_eq!(data["rc"],0);
            let board=|label:&str|{
                let raw=std::fs::read(format!("{prefix}_{label}.board")).unwrap();
                let v:Value=serde_json::from_slice(&raw).unwrap();
                let (b,_,m)=parse_live_public_value_with_skill_maps(&v,63).unwrap();
                (v,b,m)
            };
            let mut checked=0;
            for row in data["pairs"].as_array().unwrap(){
                let Some(mid)=row["scenario"].as_str().unwrap().strip_prefix("ability_") else {continue;};
                let sid=row["key"].as_str().unwrap();
                let id=row["id"].as_str().unwrap().parse::<i64>().unwrap();
                for label in [mid.to_string(),format!("{mid}_low"),format!("{mid}_cd")]{
                    if data["boards"][&label].is_null(){continue;}
                    let (v,b,m)=board(&label);
                    let uid=v["actors"].as_array().unwrap().iter().position(|a|a["id"]==id).unwrap();
                    let tid=if label.ends_with("_low"){v["rootId"].as_i64().unwrap()}else{row["target"].as_str().unwrap().parse().unwrap()};
                    let ti=v["actors"].as_array().unwrap().iter().position(|a|a["id"]==tid).unwrap();
                    let a=&b.actors[uid];
                    let actions=generate_candidates_unpruned_rs(&b,uid);
                    let pick=actions.iter().find(|c|c.target_uid==ti as i16 && m[uid].resolve_selected_skill_id(a,c)==sid);
                    println!("{}",json!({"test":label,"key":sid,"available":pick.is_some(),"air":a.is_airborne(),"distance":b.map.tile_dist(a.tile,b.actors[ti].tile),"cooldown":a.flight.breath_cd}));
                    if label.ends_with("_cd"){assert!(pick.is_none());checked+=1;continue;}
                    let c=pick.expect("direct action on a live target");
                    let mut branch=b.fast_clone(44);
                    assert_eq!(execute_candidate_rs(&mut branch,uid,c,REGIME_NO_FALLBACK),1);
                    let after=&branch.actors[uid];
                    assert_eq!(a.ap-after.ap,n(&row["ap"]),"{label}");
                    assert_eq!(after.mount.fat-a.mount.fat,n(&row["fat"]),"{label}");
                    assert_eq!(after.ammo,a.ammo);
                    assert_eq!(after.fat,a.fat);
                    checked+=1;
                    if label!=mid{continue;}
                    for (i,p) in row["steps"].as_str().unwrap().trim_end_matches(',').split(',').enumerate() {
                        let steps=(i+1) as i8;
                        let ap=p.parse::<i16>().unwrap();
                        assert_eq!(a.fly_cost(steps),(ap,3*i16::from(steps)));
                        let Some(over)=actions.iter().find(|c|c.kind==RiderAction::Over as u8 && b.map.tile_dist(a.tile,c.dest_tile)==steps as i32) else {panic!("{mid} no legal path at {steps}")};
                        let mut flight=b.fast_clone(63);
                        assert_eq!(execute_candidate_rs(&mut flight,uid,over,REGIME_NO_FALLBACK),1);
                        assert_eq!(flight.actors[uid].tile,over.dest_tile);
                        assert_eq!(a.ap-flight.actors[uid].ap,ap);
                        assert_eq!(flight.actors[uid].mount.fat-a.mount.fat,3*i16::from(steps));
                        checked+=1;
                    }
                }
            }
            let row=data["pairs"].as_array().unwrap().iter().find(|r|r["scenario"]=="poison").unwrap();
            let (v,mut b,_)=board("afflicted");
            let ti=v["actors"].as_array().unwrap().iter().position(|a|a["id"]==v["rootId"]).unwrap();
            let (_,mut post,_)=board("ticked");
            assert_eq!(b.actors[ti].soul.venom,3);
            assert_eq!(b.actors[ti].flight.shriek_turns,2);
            assert_eq!(post.actors[ti].soul.venom,2);
            let (hp,hp_post)=(b.actors[ti].hp,post.actors[ti].hp);
            wait_actor_turn(&mut b,ti);
            assert_eq!(hp-b.actors[ti].hp,n(&row["loss"]));
            b.actors[ti].is_turn_done=1;
            post.actors[ti].is_turn_done=1;
            on_actor_turn_end(&mut b,ti);
            on_actor_turn_end(&mut post,ti);
            assert_eq!(hp-b.actors[ti].hp,n(&row["loss"]));
            assert_eq!(hp_post,post.actors[ti].hp);
            assert_eq!(b.actors[ti].soul.venom,post.actors[ti].soul.venom);
            assert!(checked>=30);
            println!("{}",json!({"test":"summary","verified":checked,"poison":hp-b.actors[ti].hp,"doubleTick":hp_post-post.actors[ti].hp}));
        }
    }).unwrap().join().unwrap();
}
