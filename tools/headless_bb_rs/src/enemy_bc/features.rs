use super::model::*;
use crate::combat::*;
use crate::hex::zoc_count_at;
use crate::policy::*;
use crate::state::*;

/// Stack-allocated per-turn context hoisted ONCE across all `K_e <= 24` candidates (zero heap!).
pub struct EbcTurnCtx {
    pub fam: usize,
    pub role: usize,
    pub min_cur: i32,
    pub my_zoc: i32,
    pub my_allies: i32,
    pub my_sh_allies: i32,
    pub my_sh_in_front: bool,
    pub n_foe_ranged: i32,
    pub n_foe_spearwall: i32,
    pub has_near_necro: bool,
    pub foe_tiles: [i16; MAX_ACTORS],
    /// Bit 0 = fragile foe (ranged/chief/low-armor); Bit 1 = melee shield foe.
    pub foe_meta: [u8; MAX_ACTORS],
    pub n_foes: usize,
    pub n_fragile: usize,
    pub min_fragile_cur: i32,
    pub base_f: [f32; 21],
    /// Gen 90 EBC5 turn-context base features (`14..21` repurposed with ranged superiority & tactical context).
    pub base_f_v5: [f32; 21],
    /// Gen 91 EBC6 24-dim turn-context base features (`0..21` == `base_f_v5`, `21..24` = camp defense, ally ranged/caster ratio, hostile spearwall density).
    pub base_f_v6: [f32; EBC6_BASE_DIM],
}

impl EbcTurnCtx {
    #[inline]
    pub fn build(b: &FlatBattleState, uid: usize, fam_override: Option<usize>) -> Self {
        let mut ctx = Self {
            fam: 0,
            role: EROLE_FRONT_SHIELD,
            min_cur: 99,
            my_zoc: 0,
            my_allies: 0,
            my_sh_allies: 0,
            my_sh_in_front: false,
            n_foe_ranged: 0,
            n_foe_spearwall: 0,
            has_near_necro: false,
            foe_tiles: [-1; MAX_ACTORS],
            foe_meta: [0; MAX_ACTORS],
            n_foes: 0,
            n_fragile: 0,
            min_fragile_cur: 99,
            base_f: [0.0; 21],
            base_f_v5: [0.0; 21],
            base_f_v6: [0.0; EBC6_BASE_DIM],
        };
        if uid >= b.n_actors {
            return ctx;
        }
        let a = &b.actors[uid];
        let side = a.side;
        ctx.fam = fam_override.unwrap_or_else(|| infer_battle_enemy_family(b, uid));
        ctx.role = infer_enemy_role(a);
        let mut nearest_ft = -1i16;
        let mut foe_ranged_power = 0.0f32;
        let mut ally_ranged_power = 0.0f32;
        let mut n_allies_alive = 0i32;
        let mut n_allies_dead = 0i32;
        let mut n_allies_ranged_caster = 0i32;
        let mut n_foes_unacted = 0i32;
        let mut n_foes_near_unacted = 0i32;
        let mut n_allies_unacted = 0i32;
        for i in 0..b.n_actors {
            let o = &b.actors[i];
            if !o.alive() {
                if o.side == side && !o.non_combatant() {
                    n_allies_dead += 1;
                }
                continue;
            }
            if o.non_combatant() || o.tile < 0 {
                continue;
            }
            if o.side != side {
                let fi = ctx.n_foes;
                ctx.foe_tiles[fi] = o.tile;
                let mut meta = 0u8;
                let d = b.map.tile_dist(a.tile, o.tile);
                if d < ctx.min_cur {
                    ctx.min_cur = d;
                    nearest_ft = o.tile;
                }
                if (o.effects & EFF_SPEARWALL) != 0 {
                    ctx.n_foe_spearwall += 1;
                }
                if o.is_turn_done == 0 {
                    n_foes_unacted += 1;
                    if d <= 4 {
                        n_foes_near_unacted += 1;
                    }
                }
                if o.is_ranged() || (o.flags2 & FL2_HAS_FIREARM) != 0 {
                    ctx.n_foe_ranged += 1;
                    if o.ammo > 0 || (o.flags & FL_IS_LOADED) != 0 {
                        foe_ranged_power += (o.rsk as f32 / 85.0).clamp(0.4, 1.25);
                    }
                }
                if o.is_ranged() || o.is_chief() || (o.body_arm + o.head_arm) <= 180 {
                    meta |= 1;
                    ctx.n_fragile += 1;
                    if d < ctx.min_fragile_cur {
                        ctx.min_fragile_cur = d;
                    }
                }
                if o.has_shield() && !o.is_ranged() {
                    meta |= 2;
                }
                ctx.foe_meta[fi] = meta;
                ctx.n_foes = fi + 1;
            } else {
                n_allies_alive += 1;
                if i != uid && o.is_turn_done == 0 {
                    n_allies_unacted += 1;
                }
                if o.is_ranged()
                    || (o.flags2 & FL2_HAS_FIREARM) != 0
                    || (o.flags & FL_HVT_CASTER) != 0
                    || (o.skills & (SK_RAISE_UNDEAD | SK_POSSESS | SK_SHAMAN_ROOT | SK_INSECTS | SK_FIRE_MORTAR)) != 0
                {
                    n_allies_ranged_caster += 1;
                }
                if (o.is_ranged() || (o.flags2 & FL2_HAS_FIREARM) != 0) && (o.ammo > 0 || (o.flags & FL_IS_LOADED) != 0) {
                    ally_ranged_power += (o.rsk as f32 / 85.0).clamp(0.4, 1.25);
                }
                if i != uid
                    && ((o.skills & (SK_RAISE_UNDEAD | SK_POSSESS)) != 0)
                    && b.map.tile_dist(a.tile, o.tile) <= 9
                {
                    ctx.has_near_necro = true;
                }
            }
        }
        ctx.my_zoc = zoc_count_at(b, a.tile, side);
        if a.tile >= 0 {
            for dir in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if ou != uid && b.actors[ou].alive() && b.actors[ou].side == side {
                        ctx.my_allies += 1;
                        if b.actors[ou].has_shield() {
                            ctx.my_sh_allies += 1;
                            if nearest_ft >= 0 && b.map.tile_dist(b.actors[ou].tile, nearest_ft) < ctx.min_cur {
                                ctx.my_sh_in_front = true;
                            }
                        }
                    }
                }
            }
        }
        let arm_cur = (a.body_arm + a.head_arm) as f32;
        let arm_max = (a.body_arm_max + a.head_arm_max).max(1) as f32;
        // 0..14: Rich actor self features (incl. `is_loaded/ammo` & `wait_spent`!)
        ctx.base_f[0] = a.hp_pct().clamp(0.0, 1.0);
        ctx.base_f[1] = (arm_cur / arm_max).clamp(0.0, 1.0);
        ctx.base_f[2] = if a.fat_max > 0 { (a.fat as f32 / a.fat_max as f32).clamp(0.0, 1.0) } else { 0.0 };
        ctx.base_f[3] = (a.ap as f32 / 9.0).clamp(0.0, 1.5);
        ctx.base_f[4] = (a.morale as f32 / 5.0).clamp(0.0, 1.0);
        ctx.base_f[5] = if a.is_ranged() { 1.0 } else { 0.0 };
        ctx.base_f[6] = if a.is_2h() { 1.0 } else { 0.0 };
        ctx.base_f[7] = if a.has_shield() { 1.0 } else { 0.0 };
        ctx.base_f[8] = if (a.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 { 1.0 } else { 0.0 };
        ctx.base_f[9] = if has_usable_ammo(a) && (a.is_ranged() || (a.flags2 & FL2_HAS_FIREARM) != 0) { 1.0 } else { 0.0 };
        ctx.base_f[10] = if a.wait_spent != 0 { 1.0 } else { 0.0 };
        ctx.base_f[11] = (ctx.my_zoc as f32 / 4.0).clamp(0.0, 1.0);
        ctx.base_f[12] = (ctx.min_cur.min(12) as f32) / 12.0;
        ctx.base_f[13] = (b.round.min(20) as f32) / 20.0;
        let cf = ebc_coarse_fam(ctx.fam);
        if cf < EBC_NUM_FAMILIES_V12 {
            ctx.base_f[14 + cf] = 1.0;
        }
        // Gen 90 EBC5: `base_f_v5[0..14]` identical; `14..21` = 7 high-signal turn-context features (ranged superiority + turn-order + threat/MDef!)
        ctx.base_f_v5[..14].copy_from_slice(&ctx.base_f[..14]);
        ctx.base_f_v5[14] = ((ally_ranged_power - foe_ranged_power) * 0.75).clamp(-1.0, 1.0);
        ctx.base_f_v5[15] = (foe_ranged_power / 4.0).clamp(0.0, 1.25);
        ctx.base_f_v5[16] = ((n_allies_alive - ctx.n_foes as i32) as f32 / 10.0).clamp(-1.0, 1.0);
        ctx.base_f_v5[17] = (n_foes_unacted as f32) / (ctx.n_foes.max(1) as f32);
        ctx.base_f_v5[18] = ((n_foes_near_unacted.min(4) as f32) / 4.0) - (a.mdef.clamp(-10, 60) as f32 / 120.0);
        let cur_elev = if a.tile >= 0 { b.map.levels[a.tile as usize] as f32 } else { 0.0 };
        let local_eng = if ctx.my_zoc > 0 { 0.5 } else if ctx.min_cur <= 2 { 0.25 } else { 0.0 };
        ctx.base_f_v5[19] = (cur_elev / 3.0).clamp(0.0, 1.0) - local_eng;
        let need_reload = ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0)
            && (a.flags & FL_IS_LOADED) == 0
            && a.ammo > 0;
        ctx.base_f_v5[20] = if a.used_skill != 0 || a.tiles_moved > 0 {
            -1.0
        } else if need_reload || (a.is_ranged() && ctx.min_cur <= 3) {
            1.0
        } else {
            ((n_allies_unacted as f32) / (n_allies_alive.max(1) as f32)) * 0.5
        };
        // Gen 91 EBC6: `base_f_v6[0..21]` == `base_f_v5[0..21]`; `21..24` = camp defense flip, ally ranged/caster support, hostile spearwall front density.
        ctx.base_f_v6[..21].copy_from_slice(&ctx.base_f_v5);
        let tot_side = (n_allies_alive + n_allies_dead).max(1) as f32;
        let cas_ratio = (n_allies_dead as f32) / tot_side;
        ctx.base_f_v6[21] = if b.is_camp {
            let cas_decay = ((0.45f32 - cas_ratio) / 0.15f32).clamp(0.0, 1.0);
            let breach_decay = if ctx.min_cur <= 2 { 0.25f32 } else if ctx.min_cur <= 3 { 0.70f32 } else { 1.0f32 };
            (cas_decay * breach_decay).clamp(0.0, 1.0)
        } else {
            0.0
        };
        ctx.base_f_v6[22] = (n_allies_ranged_caster as f32 / n_allies_alive.max(1) as f32).clamp(0.0, 1.0);
        ctx.base_f_v6[23] = (ctx.n_foe_spearwall as f32 / (ctx.n_foes.clamp(1, 4) as f32)).clamp(0.0, 1.0);
        ctx
    }
}

/// Extract the exact 27 candidate-specific tail features (`feat[37..64]`, padded to 28 floats with `t[27]=0.0`)
/// in a single fused foe-distance pass (zero Train-Serve skew with `extract_ebc_features_ctx`!).
#[inline]
pub fn extract_ebc_tail_ctx(
    b: &FlatBattleState,
    uid: usize,
    ctx: &EbcTurnCtx,
    cand: &EnemyBcCand,
) -> [f32; 28] {
    const OFF: usize = 37;
    let mut t = [0.0f32; 28];
    if uid >= b.n_actors {
        return t;
    }
    let a = &b.actors[uid];
    let side = a.side;

    // 37..48: Candidate tactical context (11) + 48..56: Gen 87 EBC2 8 directed public features
    let dst = if cand.dest_tile >= 0 && (cand.dest_tile as usize) < b.map.n_tiles { cand.dest_tile } else { a.tile };
    let moved = dst != a.tile;
    let (d_moved, elev_diff, dst_zoc, dst_allies, dst_sh_allies, dst_sh_in_front, min_dst, min_fd, adj_fsh) = if !moved {
        (
            0i32,
            if a.tile >= 0 { b.map.levels[a.tile as usize] as f32 * 0.5 } else { 0.0 },
            ctx.my_zoc,
            ctx.my_allies,
            ctx.my_sh_allies,
            ctx.my_sh_in_front,
            ctx.min_cur,
            99i32,
            false,
        )
    } else {
        let dm = b.map.tile_dist(a.tile, dst);
        let ed = if a.tile >= 0 { (b.map.levels[dst as usize] - b.map.levels[a.tile as usize]) as f32 } else { 0.0 };
        let dz = zoc_count_at(b, dst, side);
        let mut md = 99i32;
        let mut near_ft = -1i16;
        let mut mfd = 99i32;
        let mut afsh = false;
        for fi in 0..ctx.n_foes {
            let ft_i = ctx.foe_tiles[fi];
            let d = b.map.tile_dist(dst, ft_i);
            if d < md {
                md = d;
                near_ft = ft_i;
            }
            let meta = ctx.foe_meta[fi];
            if (meta & 1) != 0 && d < mfd {
                mfd = d;
            }
            if (meta & 2) != 0 && d <= 1 {
                afsh = true;
            }
        }
        let mut da = 0i32;
        let mut dsh = 0i32;
        let mut sh_front = false;
        for dir in 0..6 {
            let nb = b.map.neighbors[dst as usize][dir];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let ou = b.occ_actor[nb as usize] as usize;
                if ou != uid && b.actors[ou].alive() && b.actors[ou].side == side {
                    da += 1;
                    if b.actors[ou].has_shield() {
                        dsh += 1;
                        if near_ft >= 0 && b.map.tile_dist(b.actors[ou].tile, near_ft) < md {
                            sh_front = true;
                        }
                    }
                }
            }
        }
        (dm, ed, dz, da, dsh, sh_front, md, mfd, afsh)
    };
    t[37 - OFF] = (d_moved as f32 / 4.0).clamp(0.0, 1.5);
    t[38 - OFF] = (elev_diff / 2.0).clamp(-1.0, 1.0);
    t[39 - OFF] = (dst_zoc as f32 / 4.0).clamp(0.0, 1.0);
    t[40 - OFF] = (dst_allies as f32 / 4.0).clamp(0.0, 1.0);
    t[41 - OFF] = (min_dst.min(12) as f32) / 12.0;
    t[42 - OFF] = if moved {
        ((ctx.min_cur - min_dst) as f32 / 4.0).clamp(-1.0, 1.0)
    } else {
        // Disambiguate critical sub-ops cleanly on in-place actions (`Wait vs Pass`, `Aimed vs Quick`, `Fire vs Reload`!)
        match cand.sub_op {
            ESUB_WAIT => 0.85,
            ESUB_AIMED_SHOT => 0.70,
            ESUB_FIRE_HANDGONNE | ESUB_FIRE_MORTAR => 0.90,
            ESUB_RELOAD | ESUB_LOAD_MORTAR => -0.80,
            ESUB_RAISE_UNDEAD => 0.75,
            ESUB_POSSESS => -0.65,
            ESUB_HORROR | ESUB_HORRIFIC_SCREAM => 0.80,
            ESUB_MIASMA => -0.60,
            ESUB_CHARGE => 0.75,
            ESUB_LINE_BREAKER => -0.75,
            ESUB_RECOVER => 0.65,
            ESUB_BREAK_FREE => -0.70,
            ESUB_THROW_NET => 0.55,
            ESUB_INSECTS => 0.45,
            ESUB_WEB => -0.45,
            ESUB_STUN => -0.55,
            ESUB_AOE_SWEEP => 0.60,
            ESUB_FLING_BACK => -0.50,
            ESUB_SHAMAN_ROOT => 0.35,
            ESUB_THROW_DIRT => -0.35,
            ESUB_CRUS_SANCTIFY | ESUB_CRUS_HOLY_SMITE | ESUB_CRUS_MERCY => 0.85,
            ESUB_CRUS_INDICTMENT | ESUB_CRUS_CLEANSE | ESUB_CRUS_REDEMPTION => 0.50,
            ESUB_CRUS_BLESSING | ESUB_CRUS_INSPIRATION | ESUB_CRUS_FLAGELLATE | ESUB_CRUS_ANCESTRAL => -0.40,
            ESUB_RF_NET_PULL | ESUB_RF_BESTIAL_VIGOR => 0.90,
            ESUB_RF_BEARDED_BLADE | ESUB_RF_FOLLOW_UP | ESUB_RIPOSTE => 0.40,
            ESUB_TAIL_SLAM_STD | ESUB_TAIL_SLAM_BIG | ESUB_TAIL_SLAM_SPLIT => 0.80,
            ESUB_RF_SANGUINE_CURSE | ESUB_RF_WAIL | ESUB_SCHRAT_SMALL_ROOT => 0.70,
            ESUB_BOMB_FIRE | ESUB_BOMB_DAZE | ESUB_BOMB_ACID | ESUB_BOMB_HOLY | ESUB_BOMB_GRAVE_CHILL => 0.85,
            ESUB_VAMPIRE_BITE | ESUB_ZOMBIE_ORC_BITE | ESUB_HEAVY_CLEAVE | ESUB_GREAT_CLEAVE => 0.75,
            ESUB_TAUNT | ESUB_HOOK_SHIELD | ESUB_SPLIT_SHIELD => 0.55,
            ESUB_MON_HEX | ESUB_MON_CHARM | ESUB_MON_SERPENT_HOOK | ESUB_MON_GROW_SHIELD | ESUB_MON_FEAST | ESUB_MON_SWALLOW | ESUB_GOBLIN_WHIP => 0.65,
            ESUB_RELOAD_AND_SHOOT | ESUB_ATK_AND_RETREAT | ESUB_LUNGE => 0.92,
            ESUB_STEP_AND_RELOAD | ESUB_FOOTWORK | ESUB_ROTATION | ESUB_DARKFLIGHT => -0.72,
            ESUB_SWAP_THROW | ESUB_SWAP_NET | ESUB_SWAP_BOMB | ESUB_SWAP_WHIP_DISARM => 0.78,
            ESUB_PUNCTURE | ESUB_DECAPITATE | ESUB_DISARM | ESUB_KNOCK_BACK | ESUB_HOOK | ESUB_REPEL => 0.62,
            ESUB_SPEARWALL | ESUB_INDOMITABLE | ESUB_ADRENALINE | ESUB_OFFICER_CMD | ESUB_SCHRAT_UPROOT => 0.72,
            _ => 0.0,
        }
    };

    if cand.target_uid >= 0 && (cand.target_uid as usize) < b.n_actors {
        let tgt = &b.actors[cand.target_uid as usize];
        let t_arm = (tgt.body_arm + tgt.head_arm) as f32;
        let t_amax = (tgt.body_arm_max + tgt.head_arm_max).max(1) as f32;
        t[43 - OFF] = tgt.hp_pct().clamp(0.0, 1.0);
        t[44 - OFF] = (t_arm / t_amax).clamp(0.0, 1.0);
        let eff_def = (if a.is_ranged() { tgt.rdef } else { tgt.mdef }) as f32
            + if (tgt.effects & EFF_SHIELDWALL) != 0 { 15.0 } else { 0.0 };
        t[45 - OFF] = ((if tgt.is_ranged() || tgt.is_chief() || (tgt.flags2 & FL2_HAS_BANNER) != 0 { 0.5 } else { 0.0 })
            + (1.0 - (eff_def / 55.0).clamp(0.0, 1.0)) * 0.5).clamp(0.0, 1.0);
        let avg_dmg = 0.5 * (a.dmg_min + a.dmg_max) as f32 * (1.0 - (eff_def / 110.0).clamp(0.0, 0.7));
        t[46 - OFF] = (avg_dmg / tgt.hp.max(1) as f32).clamp(0.0, 2.0) * 0.5;
    } else {
        t[43 - OFF] = if (a.effects & EFF_SHIELDWALL) != 0 { 1.0 } else { 0.0 };
        t[44 - OFF] = (cand.fat_cost as f32 / 30.0).clamp(0.0, 1.5);
        t[45 - OFF] = (cand.ap_cost as f32 / 9.0).clamp(0.0, 1.0);
        t[46 - OFF] = if cand.act_type == EACT_SHIELDWALL || cand.act_type == EACT_STEP_AND_SHIELDWALL {
            if (a.effects & EFF_SHIELDWALL) == 0 {
                let mut adj_sw = 0i32;
                if dst >= 0 {
                    for dir in 0..6 {
                        let nb = b.map.neighbors[dst as usize][dir];
                        if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                            let ou = b.occ_actor[nb as usize] as usize;
                            if ou != uid && b.actors[ou].alive() && b.actors[ou].side == side && (b.actors[ou].effects & EFF_SHIELDWALL) != 0 {
                                adj_sw += 1;
                            }
                        }
                    }
                }
                let prox = if min_dst <= 2 { 0.40 } else if min_dst <= 4 { 0.25 } else { 0.05 };
                (0.25 + prox + (adj_sw.min(2) as f32) * 0.175).clamp(0.0, 1.0)
            } else {
                0.0
            }
        } else {
            0.0
        };
    }
    t[47 - OFF] = ((a.ap as i32 - cand.ap_cost as i32).max(0) as f32 / 9.0).clamp(0.0, 1.0);

    // 48..56: Gen 87 EBC2 8 directed public features
    t[48 - OFF] = (dst_sh_allies as f32 / 3.0).clamp(0.0, 1.0);
    t[49 - OFF] = if dst_sh_in_front { 1.0 } else { 0.0 };
    let is_sec_45 = (a.used_skill != 0 || a.tiles_moved > 0) && (4..=5).contains(&a.ap);
    t[50 - OFF] = if is_sec_45 {
        if cand.act_type == EACT_SHIELDWALL {
            1.0
        } else if cand.act_type == EACT_WAIT_OR_PASS {
            -0.5
        } else {
            0.0
        }
    } else {
        0.0
    };
    t[51 - OFF] = if a.has_shield() {
        (a.sh_cond as f32 / 48.0).clamp(0.0, 1.0) * (ctx.n_foe_ranged as f32 / 4.0).clamp(0.0, 1.0)
    } else {
        0.0
    };
    if moved && dst_zoc == 0 && ctx.n_fragile > 0 && min_fd < ctx.min_fragile_cur {
        t[52 - OFF] = ((ctx.min_fragile_cur - min_fd) as f32 / 4.0).clamp(0.0, 1.0) * if adj_fsh { 0.4 } else { 1.0 };
    }
    t[53 - OFF] = if (a.effects & EFF_POSSESSED) != 0 || a.possessed_turns > 0 {
        1.0
    } else if ctx.has_near_necro {
        0.5
    } else {
        0.0
    };
    if cand.target_uid >= 0 && (cand.target_uid as usize) < b.n_actors {
        let tgt = &b.actors[cand.target_uid as usize];
        if (tgt.effects & (EFF_DAZED | EFF_STAGGERED | EFF_NET | EFF_WEB | EFF_ROOTED | EFF_STUNNED)) != 0
            || tgt.daze_turns > 0
            || tgt.stagger_turns > 0
            || tgt.morale <= MORALE_BREAKING
        {
            t[54 - OFF] = 1.0;
        }
    }
    if moved && a.uses_fatigue() {
        let rem_fat = (a.fat_max - a.fat).max(1) as f32;
        t[55 - OFF] = ((cand.fat_cost.max(0) as f32) / rem_fat).clamp(0.0, 1.5) * 0.5;
    }

    // 56..64: Gen 88 EBC3 8 tactical features
    t[56 - OFF] = match cand.sub_op {
        ESUB_TAUNT => 1.0,
        ESUB_RIPOSTE => if ctx.my_zoc >= 1 { 0.90 } else { 0.45 },
        ESUB_RF_BEARDED_BLADE => if ctx.my_zoc >= 1 { 0.85 } else { 0.40 },
        ESUB_RF_FOLLOW_UP => if ctx.my_zoc == 0 && ctx.min_cur <= 2 { 0.80 } else { 0.35 },
        _ => {
            if cand.target_uid >= 0 && (cand.target_uid as usize) < b.n_actors {
                let tgt = &b.actors[cand.target_uid as usize];
                let mut v = 0.0f32;
                if (tgt.effects & EFF_RIPOSTE) != 0
                    || ((tgt.perks2 & PERK2_EN_GARDE) != 0
                        && tgt.is_2h()
                        && (tgt.flags2 & FL2_HAS_SWORD_WEP) != 0
                        && tgt.is_turn_done != 0)
                {
                    v -= 0.85;
                }
                if (tgt.effects2 & EFF2_BEARDED_BLADE) != 0 {
                    v -= 0.35;
                }
                if (a.effects2 & EFF2_TAUNTED) != 0 {
                    v += if a.taunted_by_uid == cand.target_uid { 0.40 } else { -0.40 };
                }
                v.clamp(-1.0, 1.0)
            } else {
                0.0
            }
        }
    };
    if a.is_ranged() || (a.flags2 & FL2_HAS_FIREARM) != 0 {
        if cand.sub_op == ESUB_RELOAD {
            t[57 - OFF] = if (a.flags & FL_IS_LOADED) == 0 && a.ammo > 0 { 1.0 } else { 0.0 };
        } else if matches!(cand.act_type, EACT_ATTACK_RANGED | EACT_STEP_AND_ATTACK)
            && cand.target_uid >= 0
            && (cand.target_uid as usize) < b.n_actors
        {
            let tgt = &b.actors[cand.target_uid as usize];
            let mut v: f32 = if !tgt.has_shield() { 0.65 } else { 0.0 };
            if tgt.is_ranged() || tgt.is_chief() || (tgt.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 {
                v += 0.35;
            }
            if (tgt.effects & EFF_SHIELDWALL) != 0 {
                v -= 0.35;
            }
            t[57 - OFF] = v.clamp(-1.0, 1.0);
        } else if moved && (a.flags & FL_IS_XBOW) != 0 && (a.flags & FL_IS_LOADED) != 0 && (a.ap as i32 - cand.ap_cost as i32) < 7 {
            t[57 - OFF] = -0.50;
        }
    }
    t[58 - OFF] = match cand.sub_op {
        ESUB_AOE_SWEEP | ESUB_AOE_SPLIT => 0.85,
        ESUB_ZOMBIE_ORC_BITE | ESUB_HEAVY_CLEAVE | ESUB_GREAT_CLEAVE => {
            if cand.target_uid >= 0 && (cand.target_uid as usize) < b.n_actors {
                let tgt = &b.actors[cand.target_uid as usize];
                let bleed_b = if (tgt.flags & FL_IMM_BLEED) == 0 { 0.25 } else { 0.0 };
                (0.45 + 0.50 * (1.0 - tgt.hp_pct()) + bleed_b).clamp(0.0, 1.0)
            } else {
                0.60
            }
        }
        _ => 0.0,
    };
    t[59 - OFF] = match cand.sub_op {
        ESUB_HOOK_SHIELD | ESUB_SPLIT_SHIELD => {
            if cand.target_uid >= 0 && (cand.target_uid as usize) < b.n_actors {
                let tgt = &b.actors[cand.target_uid as usize];
                let sw_b: f32 = if (tgt.effects & EFF_SHIELDWALL) != 0 { 0.45 } else { 0.0 };
                let brk_b: f32 = if tgt.sh_cond <= 36 { 0.15 } else { 0.0 };
                (0.40f32 + sw_b + brk_b).clamp(0.0, 1.0)
            } else {
                0.40
            }
        }
        _ => {
            if cand.target_uid >= 0
                && (cand.target_uid as usize) < b.n_actors
                && (b.actors[cand.target_uid as usize].effects & EFF_HOOKED_SHIELD) != 0
            {
                0.50
            } else {
                0.0
            }
        }
    };
    t[60 - OFF] = if matches!(
        cand.sub_op,
        ESUB_BOMB_FIRE | ESUB_BOMB_DAZE | ESUB_BOMB_ACID | ESUB_BOMB_HOLY | ESUB_BOMB_GRAVE_CHILL
    ) && cand.aux_tile >= 0
    {
        let mut nf_b = 0i32;
        let mut na_b = 0i32;
        for fi in 0..ctx.n_foes {
            if b.map.tile_dist(cand.aux_tile, ctx.foe_tiles[fi]) <= 1 {
                nf_b += 1;
            }
        }
        for dir in 0..6 {
            let nb = b.map.neighbors[cand.aux_tile as usize][dir];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let ou = b.occ_actor[nb as usize] as usize;
                if b.actors[ou].alive() && b.actors[ou].side == side {
                    na_b += 1;
                }
            }
        }
        let extra = if cand.sub_op == ESUB_BOMB_GRAVE_CHILL { 0.25 } else { 0.0 };
        (((nf_b - na_b) as f32) / 3.0 + extra).clamp(-1.0, 1.0)
    } else if dst >= 0 && (dst as usize) < b.fire_tile_turns.len() && b.fire_tile_turns[dst as usize] > 0 && (a.effects2 & EFF2_IMM_FIRE) == 0 {
        -0.75
    } else {
        0.0
    };
    t[61 - OFF] = if cand.sub_op == ESUB_RF_NET_PULL {
        0.95
    } else if cand.sub_op == ESUB_GOBLIN_WHIP {
        0.75
    } else if (a.flags & FL_IS_GOBLIN) != 0 {
        if (a.perks2 & PERK2_GOBLIN_POISONER) != 0
            && cand.target_uid >= 0
            && (cand.target_uid as usize) < b.n_actors
            && !b.actors[cand.target_uid as usize].is_undead()
            && b.actors[cand.target_uid as usize].poison_turns == 0
        {
            0.70
        } else if (a.flags & (FL_IS_XBOW | FL_HVT_ELITE)) == (FL_IS_XBOW | FL_HVT_ELITE)
            && cand.act_type == EACT_ATTACK_RANGED
            && ctx.min_cur <= 4
        {
            0.80
        } else if (a.ap_max >= 12 || a.init >= 120) && matches!(cand.act_type, EACT_MOVE_FLANK | EACT_STEP_AND_ATTACK) {
            0.65
        } else {
            0.0
        }
    } else {
        0.0
    };
    t[62 - OFF] = match cand.sub_op {
        ESUB_MON_HEX | ESUB_MON_CHARM => 0.90,
        ESUB_RF_WAIL => (ctx.n_foes.min(5) as f32 / 5.0).clamp(0.35, 1.0),
        ESUB_SCHRAT_SMALL_ROOT => 0.85,
        ESUB_RF_SANGUINE_CURSE => 0.85,
        ESUB_VAMPIRE_BITE => 0.90,
        ESUB_TAIL_SLAM_STD | ESUB_TAIL_SLAM_BIG | ESUB_TAIL_SLAM_SPLIT => 0.90,
        ESUB_RF_BESTIAL_VIGOR => {
            let fat_r = if a.fat_max > 0 { a.fat as f32 / a.fat_max as f32 } else { 0.0 };
            (0.35 + 0.50 * fat_r + if a.ap <= 5 { 0.25 } else { 0.0 }).clamp(0.0, 1.0)
        }
        ESUB_MON_SERPENT_HOOK | ESUB_MON_GROW_SHIELD | ESUB_MON_FEAST | ESUB_MON_SWALLOW => 0.85,
        _ => 0.0,
    };
    t[63 - OFF] = match cand.sub_op {
        ESUB_CRUS_MERCY => 1.0,
        ESUB_CRUS_CLEANSE | ESUB_CRUS_SANCTIFY => 0.95,
        ESUB_CRUS_HOLY_SMITE | ESUB_CRUS_REDEMPTION => 0.90,
        ESUB_CRUS_INDICTMENT | ESUB_CRUS_ANCESTRAL => 0.85,
        ESUB_CRUS_BLESSING | ESUB_CRUS_INSPIRATION => 0.75,
        ESUB_CRUS_FLAGELLATE => 0.70,
        _ => {
            if cand.target_uid >= 0
                && (cand.target_uid as usize) < b.n_actors
                && (b.actors[cand.target_uid as usize].effects & EFF_CRUS_INDICTED) != 0
            {
                0.35
            } else {
                0.0
            }
        }
    };
    t
}

/// Extract the exact 64-dimensional tactical feature vector using hoisted `EbcTurnCtx` (O(1) for non-moving cands!).
#[inline]
pub fn extract_ebc_features_ctx(
    b: &FlatBattleState,
    uid: usize,
    ctx: &EbcTurnCtx,
    cand: &EnemyBcCand,
) -> [f32; EBC_FEAT_DIM] {
    let mut f = [0.0f32; EBC_FEAT_DIM];
    if uid >= b.n_actors {
        return f;
    }
    f[..21].copy_from_slice(&ctx.base_f);
    let at = cand.act_type as usize;
    if at < EBC_NUM_ACT_TYPES {
        f[21 + at] = 1.0;
    }
    let tail = extract_ebc_tail_ctx(b, uid, ctx, cand);
    f[37..64].copy_from_slice(&tail[..27]);
    f
}

/// Extract the exact 64-dimensional tactical feature vector for `(b, uid, cand)` (legacy `base_f`, stack-allocated, zero heap!).
pub fn extract_ebc_features(b: &FlatBattleState, uid: usize, cand: &EnemyBcCand) -> [f32; EBC_FEAT_DIM] {
    let ctx = EbcTurnCtx::build(b, uid, None);
    extract_ebc_features_ctx(b, uid, &ctx, cand)
}

/// Extract EBC5-enriched 27-dim tail features (exact target hitchance, 2-shot expected damage, target distance & lethal signal).
#[inline]
pub fn extract_ebc_tail_ctx_v5(
    b: &FlatBattleState,
    uid: usize,
    ctx: &EbcTurnCtx,
    cand: &EnemyBcCand,
) -> [f32; 28] {
    const OFF: usize = 37;
    let mut t = extract_ebc_tail_ctx(b, uid, ctx, cand);
    if uid >= b.n_actors {
        return t;
    }
    let a = &b.actors[uid];
    if cand.target_uid >= 0
        && (cand.target_uid as usize) < b.n_actors
        && matches!(
            cand.act_type,
            EACT_ATTACK_MELEE | EACT_ATTACK_RANGED | EACT_STEP_AND_ATTACK | EACT_AOE_OR_SPECIAL | EACT_CHARGE_OR_LB
        )
    {
        let tu = cand.target_uid as usize;
        let tgt = &b.actors[tu];
        let dst = if cand.dest_tile >= 0 && (cand.dest_tile as usize) < b.map.n_tiles {
            cand.dest_tile
        } else {
            a.tile
        };
        let d_tgt = if tgt.tile >= 0 && dst >= 0 {
            b.map.tile_dist(dst, tgt.tile)
        } else {
            ctx.min_cur
        };
        let mut prof = AttackProfile::primary_of(a);
        if cand.sub_op == ESUB_AIMED_SHOT {
            prof.ap_cost = cand.ap_cost.max(6) as i16;
            prof.hit_bonus += 10;
            prof.dmg_mult *= 1.10;
        }
        let (hc, ehp, earm) = if dst == a.tile {
            let hc_v = calc_hitchance(b, uid, tu, &prof) as f32;
            let (eh, ea) = expected_damage_against(b, uid, tu, &prof);
            (hc_v, eh, ea)
        } else {
            let def_t = if prof.is_ranged {
                tgt.rdef + (d_tgt as i16) * 4
            } else {
                tgt.mdef
            };
            let atk_s = if prof.is_ranged { a.rsk } else { a.msk };
            let hc_v = (atk_s - def_t + prof.hit_bonus as i16).clamp(5, 95) as f32;
            let base_d = 0.5 * (a.dmg_min + a.dmg_max) as f32 * prof.dmg_mult * (hc_v / 100.0);
            (hc_v, base_d * 0.65, base_d * prof.arm_mult * 0.70)
        };
        let two_shots = dst == a.tile && cand.ap_cost > 0 && a.ap >= (cand.ap_cost as i16) * 2;
        let shots_mult = if two_shots {
            if (a.perks2 & PERK2_GOBLIN_POISONER) != 0 {
                1.85
            } else {
                1.65
            }
        } else {
            1.0
        };
        t[43 - OFF] = (hc / 100.0).clamp(0.0, 1.0);
        t[44 - OFF] = ((ehp * shots_mult) / (tgt.hp.max(1) as f32)).clamp(0.0, 2.0) * 0.5;
        t[45 - OFF] = (d_tgt.min(10) as f32) / 10.0;
        t[46 - OFF] = ((earm * shots_mult) / 90.0).clamp(0.0, 1.2) * 0.5
            + if ehp * shots_mult >= tgt.hp as f32 { 0.5 } else { 0.0 };
    }
    t
}

/// Extract the exact 64-dimensional EBC5 tactical feature vector using `ctx.base_f_v5` and `extract_ebc_tail_ctx_v5`.
#[inline]
pub fn extract_ebc_features_ctx_v5(
    b: &FlatBattleState,
    uid: usize,
    ctx: &EbcTurnCtx,
    cand: &EnemyBcCand,
) -> [f32; EBC_FEAT_DIM] {
    let mut f = [0.0f32; EBC_FEAT_DIM];
    if uid >= b.n_actors {
        return f;
    }
    f[..21].copy_from_slice(&ctx.base_f_v5);
    let at = cand.act_type as usize;
    if at < EBC_NUM_ACT_TYPES {
        f[21 + at] = 1.0;
    }
    let tail = extract_ebc_tail_ctx_v5(b, uid, ctx, cand);
    f[37..64].copy_from_slice(&tail[..27]);
    f
}

/// Gen 91 EBC6: Two-pass zero-heap extraction of 36-dim cross-candidate relative tail features (`tail[0..36]`).
/// Pass 1 computes base 27-dim `v5` tail + raw `(exp_dmg, vanilla_tv, dst_danger)` and batch extrema;
/// Pass 2 fills relative rank trio (`tail[28..30]`), `fort_choke_cover` (`tail[31]`), `hostile_spearwall_interaction` (`tail[32]`),
/// follow-up AP/Fat chainability (`tail[33]`), ally LoF clarity (`tail[34]`), and anti-redundant CC (`tail[35]`).
pub fn extract_ebc_tails_v6(
    b: &FlatBattleState,
    uid: usize,
    ctx: &EbcTurnCtx,
    cands: &[EnemyBcCand],
    tails_out: &mut [[f32; EBC6_TAIL_DIM]; MAX_EBC_CANDS],
) {
    let nc = cands.len().min(MAX_EBC_CANDS);
    if nc == 0 || uid >= b.n_actors {
        return;
    }
    let a = &b.actors[uid];
    let side = a.side;
    let pri = AttackProfile::primary_of(a);
    let mut exp_dmgs = [0.0f32; MAX_EBC_CANDS];
    let mut vanilla_tvs = [0.0f32; MAX_EBC_CANDS];
    let mut dst_dangers = [0.0f32; MAX_EBC_CANDS];
    let mut max_exp_dmg = 0.0f32;
    let mut max_vanilla_tv = 0.0f32;
    let mut min_dst_danger = 1e9f32;

    // Pass 1: extract v5 27-dim tail + raw attack/target-value/danger metrics
    for ci in 0..nc {
        let c = &cands[ci];
        let t5 = extract_ebc_tail_ctx_v5(b, uid, ctx, c);
        let t = &mut tails_out[ci];
        t[..27].copy_from_slice(&t5[..27]);
        for j in 27..EBC6_TAIL_DIM {
            t[j] = 0.0;
        }
        let dst = if c.dest_tile >= 0 && (c.dest_tile as usize) < b.map.n_tiles {
            c.dest_tile
        } else {
            a.tile
        };
        let moved = dst != a.tile;
        let dst_zoc = if moved { zoc_count_at(b, dst, side) } else { ctx.my_zoc };
        let spw_adj = if dst >= 0 && ctx.n_foe_spearwall > 0 {
            crate::policy::adj_hostile_spearwall_count(b, dst, side)
        } else {
            0
        };
        let elev = if dst >= 0 { b.map.levels[dst as usize] as f32 } else { 0.0 };
        let fort_cov = if dst >= 0 && (dst as usize) < b.map.fort_choke_cover.len() {
            b.map.fort_choke_cover[dst as usize]
        } else {
            0.0
        };
        let fire_pen = if dst >= 0
            && (dst as usize) < b.fire_tile_turns.len()
            && b.fire_tile_turns[dst as usize] > 0
            && (a.effects2 & EFF2_IMM_FIRE) == 0
        {
            0.65
        } else {
            0.0
        };
        let dst_sh_al = t5[48 - 37] * 3.0;
        let danger = (dst_zoc as f32) * 0.35 + (spw_adj as f32) * 0.55 + fire_pen
            - elev * 0.15
            - fort_cov * 0.25
            - dst_sh_al * 0.10;
        dst_dangers[ci] = danger;
        if danger < min_dst_danger {
            min_dst_danger = danger;
        }

        // Vanilla `ai_attack_default::queryTargetValue` proxy + expected damage
        let mut edmg = 0.0f32;
        let mut vtv = 0.0f32;
        if c.target_uid >= 0
            && (c.target_uid as usize) < b.n_actors
            && matches!(
                c.act_type,
                EACT_ATTACK_MELEE | EACT_ATTACK_RANGED | EACT_STEP_AND_ATTACK | EACT_AOE_OR_SPECIAL | EACT_CHARGE_OR_LB
            )
        {
            let tu = c.target_uid as usize;
            let tgt = &b.actors[tu];
            if tgt.alive() && tgt.side != side {
                let mut prof = pri;
                if c.sub_op == ESUB_AIMED_SHOT {
                    prof.hit_bonus += 10;
                    prof.dmg_mult *= 1.10;
                } else if c.sub_op == ESUB_PUNCTURE {
                    prof.hit_bonus -= 15;
                    prof.dir_mult = 1.0;
                    prof.arm_mult = 0.0;
                }
                let (ehp, earm) = if !moved {
                    expected_damage_against(b, uid, tu, &prof)
                } else {
                    let hc = (t5[43 - 37] * 100.0).clamp(5.0, 95.0);
                    let base_d = 0.5 * (a.dmg_min + a.dmg_max) as f32 * prof.dmg_mult * (hc / 100.0);
                    (base_d * 0.65, base_d * prof.arm_mult * 0.70)
                };
                edmg = ehp + 0.35 * earm;
                let kill_mult = if ehp >= tgt.hp as f32 {
                    1.65
                } else if tgt.hp_pct() < 0.40 {
                    1.25
                } else {
                    1.0
                };
                let hvt_mult = if tgt.is_ranged() || tgt.is_chief() || (tgt.flags2 & FL2_HAS_BANNER) != 0 || (tgt.flags & FL_HVT_CASTER) != 0 {
                    1.30
                } else {
                    1.0
                };
                let mut def_mult = 1.0f32;
                if (tgt.effects & EFF_SHIELDWALL) != 0 {
                    def_mult *= 0.72;
                }
                if (tgt.effects & EFF_RIPOSTE) != 0 && !prof.is_ranged {
                    def_mult *= 0.55;
                }
                if (tgt.effects & EFF_INDOMITABLE) != 0 {
                    def_mult *= 0.58;
                }
                if (tgt.effects & EFF_SPEARWALL) != 0 {
                    def_mult *= 1.12;
                }
                vtv = edmg * kill_mult * hvt_mult * def_mult;
            }
        }
        exp_dmgs[ci] = edmg;
        vanilla_tvs[ci] = vtv;
        if edmg > max_exp_dmg {
            max_exp_dmg = edmg;
        }
        if vtv > max_vanilla_tv {
            max_vanilla_tv = vtv;
        }
    }

    // Pass 2: fill cols 27..36 (relative ranking + camp choke + spearwall interaction + AP chain + LoF + anti-redundant CC)
    let has_hostile_spw = ctx.n_foe_spearwall > 0;
    for ci in 0..nc {
        let c = &cands[ci];
        let t = &mut tails_out[ci];
        let dst = if c.dest_tile >= 0 && (c.dest_tile as usize) < b.map.n_tiles {
            c.dest_tile
        } else {
            a.tile
        };
        let moved = dst != a.tile;

        // tail[27]: vanilla target value normalized
        t[27] = (vanilla_tvs[ci] / 90.0).clamp(0.0, 1.5);
        // tail[28..30]: cross-candidate relative ranking trio
        t[28] = if max_exp_dmg > 1e-3 {
            ((exp_dmgs[ci] - max_exp_dmg) / max_exp_dmg).clamp(-1.0, 0.0)
        } else {
            0.0
        };
        t[29] = if max_vanilla_tv > 1e-3 {
            ((vanilla_tvs[ci] - max_vanilla_tv) / max_vanilla_tv).clamp(-1.0, 0.0)
        } else {
            0.0
        };
        t[30] = ((dst_dangers[ci] - min_dst_danger) * 0.5).clamp(0.0, 1.5);

        // tail[31]: camp fortification choke / watchtower / shooting window cover
        let fc = if dst >= 0 && (dst as usize) < b.map.fort_choke_cover.len() {
            b.map.fort_choke_cover[dst as usize]
        } else {
            0.0
        };
        let camp_elev_b = if b.is_camp && dst >= 0 && b.map.levels[dst as usize] > 0 {
            0.25 * (b.map.levels[dst as usize] as f32).min(2.0)
        } else {
            0.0
        };
        t[31] = (fc + camp_elev_b).clamp(0.0, 1.2);

        // tail[32]: hostile spearwall interaction (step into spearwall = -1.0, flank bypass = +0.75, anti-spearwall breaker/ranged = +1.0)
        let mut spw_sig = 0.0f32;
        if has_hostile_spw {
            let dst_spw = if dst >= 0 { crate::policy::adj_hostile_spearwall_count(b, dst, side) } else { 0 };
            let tgt_is_spw = c.target_uid >= 0
                && (c.target_uid as usize) < b.n_actors
                && (b.actors[c.target_uid as usize].effects & EFF_SPEARWALL) != 0;
            if moved && dst_spw > 0 && c.sub_op != ESUB_CHARGE && c.sub_op != ESUB_LINE_BREAKER {
                spw_sig = -1.0;
            } else if tgt_is_spw
                && (c.act_type == EACT_ATTACK_RANGED
                    || matches!(
                        c.sub_op,
                        ESUB_KNOCK_BACK
                            | ESUB_SPLIT_SHIELD
                            | ESUB_HOOK
                            | ESUB_HOOK_SHIELD
                            | ESUB_STUN
                            | ESUB_THROW_NET
                            | ESUB_CHARGE
                            | ESUB_LINE_BREAKER
                            | ESUB_FLING_BACK
                            | ESUB_BOMB_DAZE
                            | ESUB_BOMB_FIRE
                    ))
            {
                spw_sig = 1.0;
            } else if moved && dst_spw == 0 && t[42 - 37] >= 0.0 {
                spw_sig = 0.75;
            }
        }
        t[32] = spw_sig;

        // tail[33]: post-microstep follow-up AP/Fat readiness
        t[33] = if c.act_type == EACT_WAIT_OR_PASS {
            0.0
        } else {
            let rem_ap = (a.ap as i32 - c.ap_cost as i32).max(0);
            let rem_fat = if a.uses_fatigue() {
                (a.fat_max as i32 - (a.fat as i32 + c.fat_cost as i32)).max(0)
            } else {
                999
            };
            if rem_ap >= pri.ap_cost as i32 && rem_fat >= pri.fat_cost as i32 {
                1.0
            } else if (rem_ap >= 4 && a.has_shield() && (a.effects & EFF_SHIELDWALL) == 0 && rem_fat >= 15)
                || (rem_ap >= 2 && !moved)
            {
                0.5
            } else if rem_ap >= 1 && rem_ap <= 3 {
                -0.3
            } else {
                0.0
            }
        };

        // tail[34]: ally LoF obstruction / firing lane clarity
        let mut lof_sig = 0.0f32;
        if c.act_type == EACT_ATTACK_RANGED && c.target_uid >= 0 && (c.target_uid as usize) < b.n_actors && a.tile >= 0 {
            let ft = b.actors[c.target_uid as usize].tile;
            let d_ft = b.map.tile_dist(a.tile, ft);
            let mut blk_allies = 0i32;
            for dir in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if b.actors[ou].alive() && b.actors[ou].side == side && b.map.tile_dist(nb, ft) < d_ft {
                        blk_allies += 1;
                    }
                }
            }
            lof_sig = if blk_allies == 0 { 0.5 } else { -(blk_allies.min(2) as f32) * 0.5 };
        } else if moved && ctx.base_f_v6[22] > 0.15 && dst >= 0 {
            let mut behind_ranged = 0i32;
            for dir in 0..6 {
                let nb = b.map.neighbors[dst as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if ou != uid && b.actors[ou].alive() && b.actors[ou].side == side && b.actors[ou].is_ranged() {
                        behind_ranged += 1;
                    }
                }
            }
            if behind_ranged > 0 && !a.is_ranged() {
                lof_sig = -0.45;
            }
        }
        t[34] = lof_sig;

        // tail[35]: anti-redundant CC / debuff signal
        let mut cc_sig = 0.0f32;
        if c.act_type == EACT_CC_DEBUFF && c.target_uid >= 0 && (c.target_uid as usize) < b.n_actors {
            let tgt = &b.actors[c.target_uid as usize];
            let redundant = match c.sub_op {
                ESUB_STUN => tgt.is_stunned(),
                ESUB_THROW_NET | ESUB_SWAP_NET | ESUB_WEB | ESUB_SHAMAN_ROOT | ESUB_SCHRAT_SMALL_ROOT => tgt.is_rooted(),
                ESUB_DISARM | ESUB_SWAP_WHIP_DISARM => tgt.disarm_turns > 0,
                ESUB_THROW_DIRT => (tgt.effects & EFF_DISTRACTED) != 0,
                ESUB_INSECTS => tgt.insects_turns > 0 || (tgt.effects & EFF_INSECTS) != 0,
                ESUB_TAUNT => (tgt.effects2 & EFF2_TAUNTED) != 0,
                ESUB_CRUS_INDICTMENT => (tgt.effects & EFF_CRUS_INDICTED) != 0,
                _ => false,
            };
            cc_sig = if redundant {
                -1.0
            } else if tgt.is_2h() || tgt.is_chief() || tgt.is_ranged() || (tgt.effects & EFF_SPEARWALL) != 0 {
                0.85
            } else {
                0.40
            };
        }
        t[35] = cc_sig;
    }
}

/// Pack exact 76-dim EBC6 features (`[24 Base | 16 Act | 36 Rel-Tail]`) for all `cands[..nc]` (1:1 shared between training & runtime!).
pub fn extract_ebc_features_v6_all(
    b: &FlatBattleState,
    uid: usize,
    ctx: &EbcTurnCtx,
    cands: &[EnemyBcCand],
    feats_out: &mut [[f32; EBC6_FEAT_DIM]; MAX_EBC_CANDS],
) {
    let nc = cands.len().min(MAX_EBC_CANDS);
    if nc == 0 || uid >= b.n_actors {
        return;
    }
    let mut tails = [[0.0f32; EBC6_TAIL_DIM]; MAX_EBC_CANDS];
    extract_ebc_tails_v6(b, uid, ctx, &cands[..nc], &mut tails);
    for ci in 0..nc {
        let f = &mut feats_out[ci];
        f.fill(0.0);
        f[..EBC6_BASE_DIM].copy_from_slice(&ctx.base_f_v6);
        let at = cands[ci].act_type as usize;
        if at < EBC_NUM_ACT_TYPES {
            f[EBC6_BASE_DIM + at] = 1.0;
        }
        f[EBC6_BASE_DIM + EBC_NUM_ACT_TYPES..EBC6_FEAT_DIM].copy_from_slice(&tails[ci]);
    }
}
