//! Gen 85 Stage 1 Deterministic Regression Probes (22 probes covering `[SkillSlot; 8]` & Top-20 Live-Replay Diff fixes).

use crate::combat::*;
use crate::policy::*;
use crate::procgen::*;
use crate::state::*;
use std::sync::Arc;

fn flat_open_state(seed: u64) -> FlatBattleState {
    let mut b = generate_procedural_battle(seed, 1, 0, 0);
    let mut rng = FastRng::new(seed);
    let mut map = generate_procedural_map(&mut rng, 16, 16, 0.0);
    for i in 0..map.n_tiles {
        map.levels[i] = 0;
        map.bad_terrain[i] = 0;
        map.static_blocked[i] = 0;
        map.blocks_los[i] = 0;
        map.hides_entity[i] = 0;
    }
    b.map = Arc::new(map);
    b.n_actors = 0;
    b.init_actor_count = 0;
    b.occ_actor = [-1; MAX_TILES];
    b.corpse_tile = [0; MAX_TILES];
    b.tq_head = 0;
    b.tq_tail = 0;
    b.rng = FastRng::new(seed);
    b.round = 2;
    b
}

fn tile_xy(b: &FlatBattleState, x: usize, y: usize) -> i16 {
    (x * b.map.height + y) as i16
}

fn add_unit(b: &mut FlatBattleState, side: u8, x: usize, y: usize, mut a: FlatActor) -> usize {
    let uid = b.n_actors;
    let t = tile_xy(b, x, y);
    a.uid = uid as u16;
    a.side = side;
    a.orig_side = side;
    a.tile = t;
    a.flags |= FL_ALIVE;
    a.hp = a.hp.max(1);
    a.hp_max = a.hp_max.max(a.hp);
    a.hydrate_default_skill_slots();
    b.actors[uid] = a;
    b.occ_actor[t as usize] = uid as i16;
    b.n_actors += 1;
    uid
}

#[test]
fn probe_01_skill_slot_size_and_copy() {
    assert_eq!(std::mem::size_of::<SkillSlot>(), 12);
    let s1 = SkillSlot { ssid: SSID_SHIELDWALL, ap_cost: 4, fat_cost: 12, ..SkillSlot::default() };
    let s2 = s1; // Copy check
    assert_eq!(s1, s2);
}

#[test]
fn probe_02_skill_slot_dedup_and_cap_8() {
    let mut a = FlatActor::default();
    for ssid in 1u8..=28u8 {
        a.push_skill_slot(SkillSlot { ssid, ap_cost: 4, fat_cost: 10, ..SkillSlot::default() });
    }
    assert_eq!(a.n_skill_slots as usize, MAX_SKILL_SLOTS);
    // Update existing slot without growing
    a.push_skill_slot(SkillSlot { ssid: 3, ap_cost: 2, fat_cost: 5, ..SkillSlot::default() });
    assert_eq!(a.n_skill_slots as usize, MAX_SKILL_SLOTS);
    assert_eq!(a.find_skill_slot(3).unwrap().ap_cost, 2);
}

#[test]
fn probe_03_live_skslots_direct_pass_and_no_double_discount() {
    let live = r#"{
        "round": 2, "w": 16, "h": 16, "rootUid": 0,
        "actors": [
            {"id": 100, "side": 0, "x": 6, "y": 6, "hp": 90, "hpMax": 90, "bArm": 150, "bArmMax": 150, "hArm": 120, "hArmMax": 120,
             "fat": 0, "fatMax": 100, "ap": 9, "msk": 80, "rsk": 40, "mdef": 20, "rdef": 10, "init": 100, "dMin": 50, "dMax": 70,
             "armM": 1.35, "dirM": 0.40, "mor": 3, "pAp": 4, "pFat": 9, "pHitB": 10, "pMaxR": 1, "hasBan": true, "hasDec": true, "decSt": 2,
             "skSlots": [["actives.thrust", 4, 9, 1, 1, 10, 9], ["actives.shieldwall", 4, 15, 0, 0, 0, 8], ["actives.rally_the_troops", 5, 25, 0, 4, 0, 8]]},
            {"id": 200, "side": 1, "x": 8, "y": 6, "hp": 120, "hpMax": 120, "bArm": 100, "bArmMax": 100, "hArm": 80, "hArmMax": 80,
             "fat": 0, "fatMax": 100, "ap": 9, "msk": 70, "rsk": 30, "mdef": 10, "rdef": 5, "init": 90, "dMin": 40, "dMax": 60,
             "mor": 3, "pAp": 4, "pMaxR": 1, "canWC": true, "wcUsed": true,
             "skSlots": [["actives.chop", 4, 13, 1, 1, 0, 9], ["actives.charge", 4, 25, 1, 2, 0, 8]]}
        ], "tiles": [], "corpses": []
    }"#;
    let (b, ruid) = parse_live_public_json(live, 8501).expect("parse live");
    assert_eq!(ruid, 0);
    let p0 = &b.actors[0];
    assert!((p0.arm_mult - 1.35).abs() < 1e-4);
    assert!((p0.dir_mult - 0.40).abs() < 1e-4);
    assert_ne!(p0.flags2 & FL2_HAS_BANNER, 0);
    assert_ne!(p0.flags2 & FL2_LIVE_SKILLS, 0);
    // Live slot fat_cost=15 must NOT be double-discounted by Decisive 2-stack (0.85x)
    assert_eq!(p0.slot_ap_fat(SSID_SHIELDWALL, 4, 20), (4, 15));
    let prof = AttackProfile::primary_of(p0);
    assert_eq!(prof.ap_cost, 4);
    assert_eq!(prof.fat_cost, 9);
    assert_eq!(prof.hit_bonus, 10);
    // Orc wcUsed=true must set EFF_WARCRY_USED
    assert_ne!(b.actors[1].effects & EFF_WARCRY_USED, 0);
    assert_eq!(b.actors[1].slot_ap_fat(SSID_CHARGE, 4, 15), (4, 25));
}

#[test]
fn probe_04_banner_aura_4hex_bonus_and_range_cutoff() {
    let mut b = flat_open_state(8502);
    let mut ban = FlatActor::default();
    ban.brav = 104;
    ban.flags2 |= FL2_HAS_BANNER;
    let bu = add_unit(&mut b, 0, 5, 5, ban);

    let mut near = FlatActor::default();
    near.brav = 50;
    let nu = add_unit(&mut b, 0, 9, 5, near); // dist == 4

    let mut far = FlatActor::default();
    far.brav = 50;
    let fu = add_unit(&mut b, 0, 10, 5, far); // dist == 5

    assert_eq!(banner_resolve_aura_bonus(&b, bu), 0);   // bearer does not buff self
    assert_eq!(banner_resolve_aura_bonus(&b, nu), 10);  // floor(104 * 0.10) = 10
    assert_eq!(banner_resolve_aura_bonus(&b, fu), 0);   // > 4 hexes -> 0
}

#[test]
fn probe_05_banner_aura_non_stacking_fleeing_and_undead_immune() {
    let mut b = flat_open_state(8503);
    let mut b1 = FlatActor::default(); b1.brav = 85; b1.flags2 |= FL2_HAS_BANNER;
    let mut b2 = FlatActor::default(); b2.brav = 112; b2.flags2 |= FL2_HAS_BANNER;
    let u1 = add_unit(&mut b, 0, 5, 5, b1);
    let u2 = add_unit(&mut b, 0, 6, 5, b2);
    let mut ally = FlatActor::default(); ally.brav = 50;
    let au = add_unit(&mut b, 0, 7, 5, ally);
    let mut ud = FlatActor::default(); ud.brav = 50; ud.flags |= FL_UNDEAD;
    let uu = add_unit(&mut b, 0, 7, 6, ud);

    // Non-stacking: takes max(8, 11) = 11
    assert_eq!(banner_resolve_aura_bonus(&b, au), 11);
    assert_eq!(banner_resolve_aura_bonus(&b, uu), 0); // undead gets 0
    // If stronger banner flees, falls back to b1 (8)
    b.actors[u2].morale = MORALE_FLEEING;
    assert_eq!(banner_resolve_aura_bonus(&b, au), 8);
    b.actors[u1].morale = MORALE_FLEEING;
    assert_eq!(banner_resolve_aura_bonus(&b, au), 0);
}

#[test]
fn probe_06_banner_aura_protects_morale_checks() {
    // Low-bravery bro (50) with -45 penalty -> without banner threshold=5 (almost always drops);
    // with 120-brav banner (+12), threshold rises to 17. Verify statistically over 200 seeds.
    let mut drops_no_ban = 0;
    let mut drops_with_ban = 0;
    for s in 1u64..=200 {
        let mut b0 = flat_open_state(9000 + s);
        let mut a = FlatActor::default(); a.brav = 50; a.morale = MORALE_STEADY;
        let u = add_unit(&mut b0, 0, 5, 5, a);
        check_morale_dir(&mut b0, u, -1, -20);
        if b0.actors[u].morale < MORALE_STEADY { drops_no_ban += 1; }

        let mut b1 = flat_open_state(9000 + s);
        let u1 = add_unit(&mut b1, 0, 5, 5, a);
        let mut ban = FlatActor::default(); ban.brav = 120; ban.flags2 |= FL2_HAS_BANNER;
        add_unit(&mut b1, 0, 7, 5, ban);
        check_morale_dir(&mut b1, u1, -1, -20);
        if b1.actors[u1].morale < MORALE_STEADY { drops_with_ban += 1; }
    }
    assert!(drops_with_ban + 12 < drops_no_ban, "drops_with_ban={drops_with_ban} vs drops_no_ban={drops_no_ban}");
}

#[test]
fn probe_07_orc_warcry_not_spammed_when_engaged_or_used() {
    let mut b = flat_open_state(8507);
    b.round = 2;
    let mut wl = FlatActor::default();
    wl.ap = 9; wl.ap_max = 9; wl.fat = 0; wl.fat_max = 120; wl.dmg_min = 60; wl.dmg_max = 90;
    wl.flags2 |= FL2_HAS_WARCRY;
    wl.skills |= SK_PRIMARY_MELEE;
    let wu = add_unit(&mut b, 1, 8, 6, wl);
    let mut foe = FlatActor::default(); foe.hp = 100; foe.hp_max = 100;
    add_unit(&mut b, 0, 7, 6, foe); // adjacent (engaged!)
    let mut orc_ally = FlatActor::default(); orc_ally.morale = MORALE_STEADY;
    add_unit(&mut b, 1, 9, 6, orc_ally);

    let _ = step_actor_regime(&mut b, wu, REGIME_ENEMY_AGGRO);
    // Engaged Warlord must NOT waste 6 AP on Warcry!
    assert_eq!(b.actors[wu].effects & EFF_WARCRY_USED, 0);
}

#[test]
fn probe_08_orc_warcry_fires_when_unengaged_early_and_marks_used() {
    let mut b = flat_open_state(8508);
    b.round = 2;
    let mut wl = FlatActor::default();
    wl.ap = 9; wl.ap_max = 9; wl.fat = 0; wl.fat_max = 120;
    wl.flags2 |= FL2_HAS_WARCRY;
    wl.skills |= SK_PRIMARY_MELEE;
    let wu = add_unit(&mut b, 1, 10, 6, wl);
    let mut foe = FlatActor::default(); foe.hp = 100; foe.hp_max = 100;
    add_unit(&mut b, 0, 5, 6, foe); // dist 5 (unengaged!)
    let mut orc_ally = FlatActor::default(); orc_ally.morale = MORALE_STEADY;
    add_unit(&mut b, 1, 11, 6, orc_ally);

    let _ = step_actor_regime(&mut b, wu, REGIME_ENEMY_AGGRO);
    assert_ne!(b.actors[wu].effects & EFF_WARCRY_USED, 0);
    assert_eq!(b.actors[wu].ap, 3);
    assert_eq!(b.actors[wu].fat, 30);
}

#[test]
fn probe_09_orc_charge_uses_25_fat_and_2hex_range() {
    let mut b = flat_open_state(8509);
    let mut oy = FlatActor::default();
    oy.ap = 9; oy.ap_max = 9; oy.fat = 0; oy.fat_max = 100;
    oy.flags2 |= FL2_HAS_CHARGE;
    oy.skills |= SK_PRIMARY_MELEE;
    let ou = add_unit(&mut b, 1, 9, 6, oy);
    let mut p = FlatActor::default(); p.hp = 90; p.hp_max = 90;
    add_unit(&mut b, 0, 6, 6, p); // dist 3 -> lands adjacent at dist 2!

    let res = step_actor_regime(&mut b, ou, REGIME_ENEMY_AGGRO);
    assert_eq!(res, 1);
    assert_eq!(b.map.tile_dist(b.actors[ou].tile, b.actors[1].tile), 1);
    assert_eq!(b.actors[ou].ap, 5);   // 9 - 4 AP
    assert_eq!(b.actors[ou].fat, 25); // live Reforged 25 Fat (not 15!)
}

#[test]
fn probe_10_orc_line_breaker_uses_4ap_30fat() {
    let mut b = flat_open_state(8510);
    let mut ow = FlatActor::default();
    ow.ap = 9; ow.ap_max = 9; ow.fat = 0; ow.fat_max = 120;
    ow.flags2 |= FL2_HAS_LINE_BREAKER;
    ow.skills |= SK_PRIMARY_MELEE;
    let ou = add_unit(&mut b, 1, 8, 6, ow);
    let mut front = FlatActor::default(); front.hp = 100; front.hp_max = 100;
    add_unit(&mut b, 0, 7, 6, front); // blocker at dist 1
    let mut arch = FlatActor::default(); arch.hp = 70; arch.hp_max = 70; arch.flags |= FL_IS_RANGED;
    add_unit(&mut b, 0, 5, 6, arch); // backliner behind blocker

    let res = step_actor_regime(&mut b, ou, REGIME_ENEMY_AGGRO);
    assert_eq!(res, 1);
    assert_eq!(b.actors[ou].ap, 5);   // 9 - 4 AP (not 5 AP!)
    assert_eq!(b.actors[ou].fat, 30); // 30 Fat (not 25 Fat!)
}

#[test]
fn probe_11_player_spearwall_conservative_no_spam_vs_single_foe() {
    let mut b = flat_open_state(8511);
    b.round = 5; // late round -> should NOT spam Spearwall!
    let mut sp = FlatActor::default();
    sp.ap = 9; sp.ap_max = 9; sp.fat = 0; sp.fat_max = 100;
    sp.skills |= SK_PRIMARY_MELEE | SK_SPEARWALL;
    sp.flags2 |= FL2_HAS_SPEAR_WEP;
    let su = add_unit(&mut b, 0, 6, 6, sp);
    let mut foe = FlatActor::default(); foe.hp = 90; foe.hp_max = 90;
    add_unit(&mut b, 1, 9, 6, foe); // single foe at dist 3

    let _ = step_actor_regime(&mut b, su, REGIME_DEFAULT);
    assert_eq!(b.actors[su].effects & EFF_SPEARWALL, 0);
}

#[test]
fn probe_12_player_spearwall_fires_early_vs_multi_foes_with_30_fat() {
    let mut b = flat_open_state(8512);
    b.round = 2;
    let mut sp = FlatActor::default();
    sp.ap = 9; sp.ap_max = 9; sp.fat = 0; sp.fat_max = 100;
    sp.skills |= SK_PRIMARY_MELEE | SK_SPEARWALL;
    sp.flags2 |= FL2_HAS_SPEAR_WEP;
    let su = add_unit(&mut b, 0, 6, 6, sp);
    let mut f1 = FlatActor::default(); f1.hp = 90; f1.hp_max = 90;
    let mut f2 = FlatActor::default(); f2.hp = 90; f2.hp_max = 90;
    add_unit(&mut b, 1, 8, 6, f1); // dist 2
    add_unit(&mut b, 1, 8, 7, f2); // dist 2..3

    let res = step_actor_regime(&mut b, su, REGIME_DEFAULT);
    assert_eq!(res, 1);
    assert_ne!(b.actors[su].effects & EFF_SPEARWALL, 0);
    assert_eq!(b.actors[su].fat, 30); // live 30 Fat!
}

#[test]
fn probe_13_ancient_undead_phalanx_shieldwall_when_closing() {
    let mut b = flat_open_state(8513);
    let mut sk = FlatActor::default();
    sk.ap = 9; sk.ap_max = 9; sk.fat = 0; sk.fat_max = 100;
    sk.flags |= FL_UNDEAD | FL_SKELETON | FL_HAS_SHIELD;
    sk.skills |= SK_PRIMARY_MELEE | SK_SHIELDWALL;
    sk.sh_mdef = 15; sk.sh_rdef = 15; sk.sh_cond = 32;
    let su = add_unit(&mut b, 1, 9, 6, sk);
    let mut p = FlatActor::default(); p.hp = 90; p.hp_max = 90;
    add_unit(&mut b, 0, 6, 6, p); // dist 3 (not yet adjacent!)

    let res = step_actor_regime(&mut b, su, REGIME_ENEMY_AGGRO);
    assert_eq!(res, 1);
    assert_ne!(b.actors[su].effects & EFF_SHIELDWALL, 0);
}

#[test]
fn probe_14_enemy_shieldwall_fat_12_vs_player_20() {
    let mut b = flat_open_state(8514);
    let mut p = FlatActor::default(); p.flags |= FL_HAS_SHIELD; p.skills |= SK_SHIELDWALL;
    let mut e = FlatActor::default(); e.flags |= FL_HAS_SHIELD; e.skills |= SK_SHIELDWALL;
    let pu = add_unit(&mut b, 0, 5, 5, p);
    let eu = add_unit(&mut b, 1, 9, 5, e);
    assert_eq!(shieldwall_costs(&b, pu), (4, 20));
    assert_eq!(shieldwall_costs(&b, eu), (4, 12));
}

#[test]
fn probe_15_enemy_necro_raise_and_possess_3ap_10fat() {
    let mut b = flat_open_state(8515);
    let mut nec = FlatActor::default();
    nec.ap = 9; nec.ap_max = 9; nec.fat = 0; nec.fat_max = 100;
    nec.skills |= SK_RAISE_UNDEAD | SK_POSSESS;
    nec.possess_range = 99;
    let nu = add_unit(&mut b, 1, 10, 6, nec);
    let ct = tile_xy(&b, 7, 6);
    b.corpse_tile[ct as usize] = CORPSE_PRESENT;
    b.corpse_max_hp[ct as usize] = 100;
    b.corpse_armor[ct as usize] = 80;

    // Can Raise (3 AP / 10 Fat) AND Possess the newly raised zombie (3 AP / 10 Fat) in ONE turn!
    assert!(execute_raise_undead_skill(&mut b, nu, ct, false));
    assert_eq!(b.actors[nu].ap, 6);
    assert_eq!(b.actors[nu].fat, 10);
    assert_eq!(b.corpse_tile[ct as usize], 0); // corpse cleanly consumed!
    let zu = b.n_actors - 1;
    assert!(execute_possess_skill(&mut b, nu, zu));
    assert_eq!(b.actors[nu].ap, 3);
    assert_eq!(b.actors[nu].fat, 20);
    assert_ne!(b.actors[zu].effects & EFF_POSSESSED, 0);
}

#[test]
fn probe_16_ghost_horrific_scream_6ap_0fat_drops_morale() {
    let mut b = flat_open_state(8516);
    let mut gh = FlatActor::default();
    gh.ap = 9; gh.ap_max = 9; gh.fat = 0; gh.fat_max = 100;
    gh.flags |= FL_UNDEAD | FL_HVT_CASTER;
    gh.flags2 |= FL2_IS_ENEMY_GHOST | FL2_HAS_HORRIFIC_SCREAM;
    gh.effects |= EFF_GHOST_RACIAL;
    let gu = add_unit(&mut b, 1, 9, 6, gh);
    let mut victim = FlatActor::default();
    victim.brav = 10; victim.morale = MORALE_STEADY; victim.hp = 90; victim.hp_max = 90;
    let vu = add_unit(&mut b, 0, 6, 6, victim); // dist 3 <= 4

    let res = step_actor_regime(&mut b, gu, REGIME_ENEMY_AGGRO);
    assert_eq!(res, 1);
    assert_eq!(b.actors[gu].ap, 3); // 9 - 6 AP
    assert_eq!(b.actors[gu].fat, 0);
    assert!(b.actors[vu].morale <= MORALE_STEADY);
}

#[test]
fn probe_17_ancient_priest_horror_and_miasma() {
    let mut b = flat_open_state(8517);
    let mut pr = FlatActor::default();
    pr.ap = 9; pr.ap_max = 9; pr.flags |= FL_UNDEAD | FL_SKELETON | FL_HVT_CASTER;
    pr.push_skill_slot(SkillSlot { ssid: SSID_MIASMA, ap_cost: 6, fat_cost: 0, min_r: 1, max_r: 8, hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 0, flags: SSLOT_FL_AOE | SSLOT_FL_USABLE, dir_mult_pct: 0, sec_flags: 0 });
    let pu = add_unit(&mut b, 1, 11, 6, pr);
    let mut p1 = FlatActor::default(); p1.hp = 80; p1.hp_max = 80;
    let mut p2 = FlatActor::default(); p2.hp = 80; p2.hp_max = 80;
    let u1 = add_unit(&mut b, 0, 6, 6, p1);
    let u2 = add_unit(&mut b, 0, 6, 7, p2);

    let res = step_actor_regime(&mut b, pu, REGIME_ENEMY_AGGRO);
    assert_eq!(res, 1);
    assert_eq!(b.actors[pu].ap, 3);
    assert!(b.actors[u1].hp < 80 && b.actors[u2].hp < 80);
}

#[test]
fn probe_18_enemy_handgonne_fire_3ap_4fat_and_reload_6ap_15fat() {
    let mut b = flat_open_state(8518);
    let mut g = FlatActor::default();
    g.ap = 9; g.ap_max = 9; g.fat = 0; g.fat_max = 100; g.rsk = 80; g.ammo = 10;
    g.flags |= FL_IS_RANGED | FL_IS_LOADED;
    g.flags2 |= FL2_HAS_FIREARM;
    g.skills |= SK_PRIMARY_RANGED | SK_FIRE_HANDGONNE | SK_RELOAD;
    let gu = add_unit(&mut b, 1, 9, 6, g);
    let mut p1 = FlatActor::default(); p1.hp = 90; p1.hp_max = 90;
    let mut p2 = FlatActor::default(); p2.hp = 90; p2.hp_max = 90;
    add_unit(&mut b, 0, 7, 6, p1);
    add_unit(&mut b, 0, 6, 6, p2);

    let res1 = step_actor_regime(&mut b, gu, REGIME_ENEMY_AGGRO);
    assert_eq!(res1, 1);
    assert_eq!(b.actors[gu].flags & FL_IS_LOADED, 0);
    assert_eq!(b.actors[gu].ap, 6);
    assert_eq!(b.actors[gu].fat, 4); // live 4 Fat!
    let res2 = step_actor_regime(&mut b, gu, REGIME_ENEMY_AGGRO);
    assert_eq!(res2, 1);
    assert_ne!(b.actors[gu].flags & FL_IS_LOADED, 0);
    assert_eq!(b.actors[gu].ap, 0);  // 6 - 6 AP
    assert_eq!(b.actors[gu].fat, 19); // 4 + 15 Fat!
}

#[test]
fn probe_19_nomad_throw_dirt_full_ap_3ap_5fat() {
    let mut b = flat_open_state(8519);
    let mut nom = FlatActor::default();
    nom.ap = 9; nom.ap_max = 9; nom.fat = 0; nom.fat_max = 100;
    nom.skills |= SK_PRIMARY_MELEE | SK_THROW_DIRT;
    let nu = add_unit(&mut b, 1, 8, 6, nom);
    let mut p = FlatActor::default(); p.hp = 90; p.hp_max = 90;
    let pu = add_unit(&mut b, 0, 7, 6, p);

    let res = step_actor_regime(&mut b, nu, REGIME_ENEMY_AGGRO);
    assert_eq!(res, 1);
    assert_ne!(b.actors[pu].effects & EFF_DISTRACTED, 0);
    assert_eq!(b.actors[nu].ap, 6);
    assert_eq!(b.actors[nu].fat, 5);
}

#[test]
fn probe_20_rally_the_troops_enemy_officer_and_player_bannerman() {
    let mut b = flat_open_state(8520);
    let mut off = FlatActor::default();
    off.ap = 9; off.ap_max = 9; off.fat = 0; off.fat_max = 100; off.brav = 100;
    off.skills |= SK_RALLY;
    off.flags2 |= FL2_HAS_BANNER;
    let ou = add_unit(&mut b, 1, 9, 6, off);
    let mut broken = FlatActor::default();
    broken.brav = 80; broken.morale = MORALE_BREAKING;
    let bu = add_unit(&mut b, 1, 10, 6, broken);
    let mut p = FlatActor::default(); p.hp = 90; p.hp_max = 90;
    add_unit(&mut b, 0, 5, 6, p);

    let res = step_actor_regime(&mut b, ou, REGIME_ENEMY_AGGRO);
    assert_eq!(res, 1);
    assert_eq!(b.actors[ou].ap, 4);   // 9 - 5 AP
    assert_eq!(b.actors[ou].fat, 25); // 25 Fat
    assert!(b.actors[bu].morale >= MORALE_BREAKING);
}

#[test]
fn probe_21_procgen_single_source_skill_slots_and_gladiator_bannerman() {
    for style in [0u8, 3, 4, 8, 9] {
        let st = generate_procedural_battle(85210 + style as u64, 1, style, 0);
        assert!(st.n_actors >= 12);
        let mut has_player_banner = false;
        for i in 0..st.n_actors {
            let a = &st.actors[i];
            assert!(a.n_skill_slots >= 1, "style={style} actor={i} missing SkillSlot hydration");
            if a.side == 0 && (a.flags2 & FL2_HAS_BANNER) != 0 && (a.skills & SK_RALLY) != 0 {
                has_player_banner = true;
            }
        }
        assert!(has_player_banner, "style={style} missing player Bannerman!");
    }
}

#[test]
fn probe_22_ssid_from_name_covers_live_reforged_skills() {
    let cases = [
        ("actives.shieldwall", SSID_SHIELDWALL),
        ("actives.spearwall", SSID_SPEARWALL),
        ("actives.charge", SSID_CHARGE),
        ("actives.line_breaker", SSID_LINE_BREAKER),
        ("actives.warcry", SSID_WARCRY),
        ("actives.fire_handgonne", SSID_FIRE_HANDGONNE),
        ("actives.reload_handgonne", SSID_RELOAD_HANDGONNE),
        ("actives.throw_dirt", SSID_THROW_DIRT),
        ("actives.rf_pocket_sand_skill", SSID_POCKET_SAND),
        ("actives.horrific_scream", SSID_HORRIFIC_SCREAM),
        ("actives.horror", SSID_HORROR),
        ("actives.miasma", SSID_MIASMA),
        ("actives.rally_the_troops", SSID_RALLY),
        ("actives.rf_passing_step", SSID_PASSING_STEP),
        ("actives.rf_cover_ally", SSID_COVER_ALLY),
        ("actives.fling_back", SSID_FLING_BACK),
    ];
    for (name, exp) in cases {
        assert_eq!(ssid_from_name(name), exp, "mismatch for {name}");
    }
}

#[test]
fn probe_23_ebc_binary_roundtrip_and_zero_heap_score() {
    use crate::enemy_bc::*;
    let mut m = EnemyBcModel::default();
    m.w1[0][0] = 0.5;
    m.b1[0] = 0.25;
    m.w2[0] = 1.5;
    m.b2 = -0.1;
    m.fam_act_bias[EFAM_ORCS][EACT_CHARGE_OR_LB as usize] = 0.85;
    let bytes = m.to_bytes();
    assert_eq!(bytes.len(), 8 + EBC_PARAM_COUNT * 4);
    let m2 = EnemyBcModel::from_bytes(&bytes).expect("roundtrip decode");
    let mut feat = [0.0f32; EBC_FEAT_DIM];
    feat[0] = 0.8;
    let s1 = m.score_cand(EFAM_ORCS, EACT_CHARGE_OR_LB as usize, &feat);
    let s2 = m2.score_cand(EFAM_ORCS, EACT_CHARGE_OR_LB as usize, &feat);
    assert!((s1 - s2).abs() < 1e-6);
    assert!((s1 - (0.85 - 0.1 + 1.5 * (0.25 + 0.5 * 0.8))).abs() < 1e-5);
}

#[test]
fn probe_24_ebc_cands_and_48dim_features_all_6_families() {
    use crate::enemy_bc::*;
    for ef in [0u8, 1, 2, 3, 4, 8, 10] {
        let b = generate_procedural_battle(85240 + ef as u64, 1, 0, ef);
        let mut checked = 0;
        for uid in 0..b.n_actors {
            if b.actors[uid].side == 1 && b.actors[uid].alive() {
                let (cands, nc) = generate_enemy_bc_cands(&b, uid);
                assert!(nc >= 1 && nc <= MAX_EBC_CANDS);
                let feat = extract_ebc_features(&b, uid, &cands[0]);
                for &v in &feat {
                    assert!(v.is_finite(), "non-finite feature in ef={ef}");
                }
                checked += 1;
            }
        }
        assert!(checked >= 4);
    }
}

#[test]
#[ignore = "heavy throughput/full-battle benchmark; run with cargo test --release -- --ignored"]
fn probe_25_ebc_mixed_step_and_playout_stability() {
    use crate::enemy_bc::*;
    let _ebc_guard = lock_ebc_for_test();
    set_ebc_runtime_params(0.55, 0.30);
    let m = EnemyBcModel::default();
    assert!(load_enemy_bc_bytes(&m.to_bytes()).is_ok());
    let mut b = generate_procedural_battle(85250, 1, 0, 3);
    let (w, u, r) = playout_battle(&mut b, REGIME_DEFAULT, REGIME_ENEMY_BC, 24, 85250);
    assert!(w == -1 || w == 0 || w == 1);
    assert!(u.is_finite());
    assert!(r >= 1);
    clear_enemy_bc_model();
}

#[test]
fn probe_26_overhead_no_120_stacking_and_is_aoe_case_compat() {
    use serde_json::json;

    // 1. Live `parse_live_skill_slots`: smite/overhead_strike must use dmg_mult_pct=100 (+20 flat only), aimed_shot=110
    let mut a_live = FlatActor::default();
    a_live.parse_live_skill_slots(&[
        json!(["actives.smite", 6, 12, 1, 1, 0, 9]),
        json!(["actives.aimed_shot", 7, 20, 2, 7, 10, 13]),
    ]);
    assert_eq!(a_live.find_skill_slot(SSID_PRIMARY_MELEE).unwrap().dmg_mult_pct, 100);
    assert_eq!(a_live.find_skill_slot(SSID_AIMED_SHOT).unwrap().dmg_mult_pct, 110);

    // 2. Snapshot parsing + `hydrate_default_skill_slots`:
    //    - `isAOE: true` (uppercase, enemy snapshot style) must NOT hijack primary attack slot!
    //    - `smite` (`pri_is_overhead=1`, 60-90 dmg, armMult=2.0) must deal (75+20)*2.0 = 190.0 expected armor dmg (NOT 228.0!)
    let snap = json!({
        "map": {
            "width": 8, "height": 8, "isNight": false,
            "tiles": (0..64).map(|idx| {
                let x = idx / 8;
                let y = idx % 8;
                json!([x, y, 0, 0, 0, 0, 0, []])
            }).collect::<Vec<_>>()
        },
        "actors": [
            {
                "id": 0, "side": "P", "cls": "player", "x": 2, "y": 2,
                "hp": 90, "hpMax": 90, "fat": 0, "fatMax": 80, "ap": 9, "apMax": 9, "morale": 3,
                "baseProps": {"msk": 80, "rsk": 40, "mdef": 20, "rdef": 10, "brav": 60, "init": 100, "bodyArm": 0, "headArm": 0},
                "props": {"msk": 80, "rsk": 40, "mdef": 20, "rdef": 10, "brav": 60, "init": 100, "dmgMin": 60, "dmgMax": 90, "dmgArmMult": 2.0, "dirMult": 1.0, "dmgTotMult": 1.0},
                "items": {"main": {"id": "weapon.two_handed_hammer", "is2H": true, "dmgMin": 60, "dmgMax": 90, "armMult": 2.0, "dirMult": 0.5}},
                "skills": [
                    {"id": "actives.shatter", "ap": 6, "fat": 28, "minR": 1, "maxR": 1, "isAtk": true, "isAOE": true, "isRanged": false},
                    {"id": "actives.smite", "ap": 6, "fat": 12, "minR": 1, "maxR": 1, "isAtk": true, "isAOE": false, "isRanged": false, "dirMult": 0.5}
                ]
            },
            {
                "id": 1, "side": "E", "cls": "orc_warrior", "x": 3, "y": 2,
                "hp": 360, "hpMax": 360, "fat": 0, "fatMax": 150, "ap": 8, "apMax": 8, "morale": 3,
                "baseProps": {"msk": 70, "rsk": 30, "mdef": 10, "rdef": 0, "brav": 75, "init": 100, "bodyArm": 0, "headArm": 0},
                "props": {"msk": 70, "rsk": 30, "mdef": 10, "rdef": 0, "brav": 75, "init": 100, "dmgMin": 35, "dmgMax": 65, "dmgArmMult": 1.3, "dirMult": 1.0, "dmgTotMult": 1.0},
                "items": {"body": {"cond": 400, "condMax": 400}, "head": {"cond": 400, "condMax": 400}},
                "skills": [
                    {"id": "actives.chop", "ap": 4, "fat": 18, "minR": 1, "maxR": 1, "isAtk": true, "isAOE": false, "isRanged": false, "dirMult": 0.3}
                ]
            }
        ]
    }).to_string();

    let b = parse_snapshot_json(&snap, 85260).expect("parse snap");
    let p0 = &b.actors[0];
    assert_eq!(p0.pri_is_overhead, 1, "isAOE:true shatter must NOT hijack smite primary slot");
    assert_eq!(p0.find_skill_slot(SSID_PRIMARY_MELEE).unwrap().dmg_mult_pct, 100);
    let prof = AttackProfile::primary_of(p0);
    assert!((prof.dmg_mult - 1.0).abs() < 1e-6, "smite prof.dmg_mult must be 1.0, got {}", prof.dmg_mult);
    let (_ehp, earm) = expected_damage_against(&b, 0, 1, &prof);
    assert!(
        (earm - 190.0).abs() < 1e-3,
        "Expected exact (75+20)*2.0=190.0 armor dmg (no 1.20x stacking), got {earm}"
    );
}
