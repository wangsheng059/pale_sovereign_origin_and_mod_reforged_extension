use super::*;

fn setup(incoming: Value, types: u16, flags: u8) -> FlatBattleState {
    let mut u = unit(1, 0, 4, 3);
    u["perks"] = json!(["perk.mastery.sword", "perk.mastery.axe"]);
    u["hasCrossbowMastery"] = json!(false);
    u["handGrant"] = json!({"grants":["perk.mastery.axe","perk.rf_dismantle"]});
    u["skSlots"] = json!([
        ["actives.split_man", 6, 12, 1, 1, 0, 9, 100, 0, 40, 131],
        ["actives.rf_bearded_blade", 3, 12, 0, 0, 0, 8, 100, 0, 0, 0],
        ["actives.rf_hook_shield", 3, 19, 1, 1, 0, 9, 100, 0, 0, 0],
        [
            "actives.pale_slay_mount",
            6,
            15,
            1,
            1,
            0,
            9,
            100,
            0,
            40,
            131
        ],
        ["actives.recover", 9, 0, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    u["skWep"] = json!([57, 57, 57, 57, 56]);
    u["bagSlots"] =
        json!([[6, 6, 15, 1, 1, 0, 45, 75, 120, 35, 5, flags, types, 3, null, 123, incoming]]);
    let mut b = board(vec![u, unit(2, 1, 4, 4)], vec![]);
    b.actors[0].pri_is_wep = 1;
    b.actors[0].wep_is_axe = 1;
    b
}

#[test]
fn temporary_perks_follow_mainhand_and_restore_once() {
    let mut b = setup(
        json!({"grants":["perk.mastery.hammer","perk.rf_rattle"]}),
        8,
        1,
    );
    let a = &mut b.actors[0];
    assert!(a.slay_mount_slot_idx().is_some());
    let count = a.n_skill_slots;
    for _ in 0..3 {
        a.draw_from_bag(0);
        assert!(a.slay_mount_slot_idx().is_none());
        assert!(!a.has_skill_slot(SSID_RF_BEARDED_BLADE) && !a.has_skill_slot(SSID_HOOK_SHIELD));
        assert_eq!(
            a.tac_abil_mask & (TAC_RF_BEARDED_BLADE | TAC_HOOK_SHIELD),
            0
        );
        assert_eq!(a.perks2 & (PERK2_MAST_AXE | PERK2_DISMANTLE), 0);
        assert_ne!(a.perks & PERK_MAST_SWORD, 0);
        assert_ne!(a.perks2 & PERK2_RATTLE, 0);
        assert!(a.elem.hammer_mastery && a.has_skill_slot(SSID_PUMMEL));
        assert_eq!(a.slot_ap_fat(SSID_PUMMEL, 0, 0), (6, 19));
        a.draw_from_bag(0);
        assert!(a.slay_mount_slot_idx().is_some());
        assert!(!a.elem.hammer_mastery && !a.has_skill_slot(SSID_PUMMEL));
        assert_eq!(a.perks2 & PERK2_RATTLE, 0);
        assert_ne!(a.perks2 & PERK2_MAST_AXE, 0);
        assert_ne!(a.tac_abil_mask & TAC_HOOK_SHIELD, 0);
        assert_eq!(a.n_skill_slots, count + 2);
    }
}

#[test]
fn learned_axe_and_offhand_are_independent_of_weapon_master() {
    let mut b = setup(json!({"grants":[],"slay":[5,15,1,40]}), 512, 1);
    let a = &mut b.actors[0];
    a.hand_grant = Default::default();
    a.push_skill_slot(SkillSlot {
        ssid: SSID_RIPOSTE,
        ap_cost: 4,
        flags: SSLOT_FL_USABLE,
        ..Default::default()
    });
    let i = a.find_skill_slot_idx(SSID_RIPOSTE).unwrap();
    a.slot_wep_meta[i] = SWEP_OFFHAND_ITEM;
    a.draw_from_bag(0);
    assert!(a.has_skill_slot(SSID_RIPOSTE));
    assert_eq!(
        a.slot_ap_fat_by_idx(a.slay_mount_slot_idx().unwrap()),
        (5, 15)
    );
    assert!(a.has_skill_slot(SSID_HOOK_SHIELD) && a.has_skill_slot(SSID_RF_BEARDED_BLADE));
    a.draw_from_bag(0);
    assert!(a.has_skill_slot(SSID_RIPOSTE));
    assert_ne!(a.perks2 & PERK2_MAST_AXE, 0);
}

#[test]
fn affix_reduction_is_applied_after_mastery_and_item_cost() {
    for (discount, pct, blade, hook, slay) in [(1, 0, 14, 22, 22), (10, 1, 13, 21, 21)] {
        let mut b = setup(
            json!({"own":5,"discount":discount,"pct":pct,"slay":[6,23,1,40]}),
            512,
            1,
        );
        let a = &mut b.actors[0];
        a.hand_grant = Default::default();
        a.draw_from_bag(0);
        assert_eq!(a.slot_ap_fat(SSID_RF_BEARDED_BLADE, 0, 0), (3, blade));
        assert_eq!(a.slot_ap_fat(SSID_HOOK_SHIELD, 0, 0), (3, hook));
        assert_eq!(
            a.slot_ap_fat_by_idx(a.slay_mount_slot_idx().unwrap()),
            (6, slay)
        );
        a.draw_from_bag(0);
        assert_eq!(a.slot_ap_fat(SSID_HOOK_SHIELD, 0, 0), (3, 19));
    }
}

#[test]
fn crossbow_training_is_not_inherited_from_a_stowed_weapon() {
    for trained in [true, false] {
        let g = if trained {
            json!({"grants":["perk.mastery.crossbow"],"aim":1})
        } else {
            json!({"aim":1})
        };
        let mut b = setup(g, 128, 3);
        let a = &mut b.actors[0];
        a.bag_weapons[0].kind = BAG_WEP_HANDGONNE;
        a.draw_from_bag(0);
        assert_eq!(a.has_skill_slot(SSID_TAKE_AIM), trained);
        assert_eq!(a.reload_quote().unwrap().0, if trained { 6 } else { 9 });
        a.draw_from_bag(0);
        assert!(!a.has_skill_slot(SSID_TAKE_AIM));
        assert_eq!(a.perks & PERK_MAST_XBOW, 0);
        assert!(a.reload_quote().is_none());
    }
}

#[test]
fn a_bow_only_gives_the_knee_shot_while_equipped() {
    let mut b = setup(
        json!({"grants":["perk.mastery.bow"]}),
        0,
        BAG_FL_BOW | BAG_FL_RANGED,
    );
    let a = &mut b.actors[0];
    a.draw_from_bag(0);
    assert!(a.has_skill_slot(SSID_ARROW_KNEE));
    a.draw_from_bag(0);
    assert_eq!(a.perks & PERK_MAST_BOW, 0);
    assert!(!a.has_skill_slot(SSID_ARROW_KNEE));
}
