//! Compare the inventory transition to the next actual actor snapshot.
//! Run with a prefix such as dist/accept/hands, followed by the second prefix.
use headless_bb_rs::state::*;
use serde_json::{json, Value};

fn read(prefix: &str, key: &str) -> FlatActor {
    let data = std::fs::read_to_string(format!("{prefix}_{key}.board")).unwrap();
    let (board, uid) = parse_live_public_json(&data, 64).unwrap();
    board.actors[uid]
}

fn view(a: &FlatActor) -> Value {
    let price = |id| a.find_skill_slot_idx(id).map(|i| a.slot_ap_fat_by_idx(i));
    json!({"sword":a.perks&PERK_MAST_SWORD!=0,"axe":a.perks2&PERK2_MAST_AXE!=0,
        "hammer":a.perks&PERK_MAST_HAMMER!=0,"pummel":price(SSID_PUMMEL),
        "blade":price(SSID_RF_BEARDED_BLADE),"hook":price(SSID_HOOK_SHIELD),
        "aim":price(SSID_TAKE_AIM),"knee":price(SSID_ARROW_KNEE),
        "reserve":if a.is_ranged() { a.ammo } else { 0 },
        "loaded":a.flags & FL_IS_LOADED != 0,
        "slay":a.slay_mount_slot_idx().map(|i|a.slot_ap_fat_by_idx(i))})
}
fn run() {
    let mut failures = 0;
    for prefix in std::env::args().skip(1) {
        let dual = read(&prefix, "dual");
        let off = dual.find_skill_slot_idx(SSID_PUMMEL).unwrap();
        assert_ne!(dual.slot_wep_meta[off] & SWEP_OFFHAND_ITEM, 0);
        assert!(dual.has_skill_slot(SSID_HOOK_SHIELD));
        for (src, dest) in (0..4)
            .map(|i| (format!("axe{i}_bag"), format!("axe{i}_held")))
            .chain(["bow", "xbow", "gun"].map(|k| (format!("{k}_bag"), format!("{k}_held"))))
            .chain([(String::from("master_axe"), String::from("master_hammer"))])
        {
            let mut a = read(&prefix, &src);
            assert!(a.n_bag_weapons > 0, "{src}");
            let start = view(&a);
            a.draw_from_bag(0);
            let mut after = view(&a);
            let held = read(&prefix, &dest);
            let mut real = view(&held);
            if src.starts_with("axe") || src == "master_axe" || src == "xbow_bag" {
                after["primary"] = json!([a.pri_ap, a.pri_fat]);
                real["primary"] = json!([held.pri_ap, held.pri_fat]);
            }
            a.draw_from_bag(0);
            let back = view(&a);
            let ok = after == real && back == start;
            failures += usize::from(!ok);
            println!(
                "{}",
                json!({"sample":prefix,"src":src,"start":start,"sim":after,
              "game":real,"return":back,"ok":ok})
            );
        }
    }
    assert_eq!(failures, 0, "weapon state mismatches");
}
fn main() {
    assert!(std::env::args().len() > 1);
    std::thread::Builder::new()
        .stack_size(32 << 20)
        .spawn(run)
        .unwrap()
        .join()
        .unwrap();
}
