//! What only monsters have: their kind, the two halves of a lindwurm, the size of a golem, a few counters.

use super::*;
use serde_json::Value;

#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub enum BeastKind {
    #[default]
    None,
    Alp,
    Eggs,
    Ghoul,
    GhoulBoss,
    Golem,
    Hexe,
    Hollenhund,
    Kraken,
    LindwurmHead,
    LindwurmTail,
    Sapling,
    Schrat,
    SerpentBoss,
    Spider,
    SpiderBoss,
    Tentacle,
    Trickster,
    Unhold,
}

#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub struct BeastState {
    pub kind: BeastKind,
    /// The other half of a lindwurm, or whom a tentacle holds; -1 without one.
    pub other_half: i8,
    /// Size of a sand golem, 1..=3; a ghoul keeps his in `nach_tier`. Of others a count: spiders hatched from
    /// the eggs, tentacles the kraken has lost, elites its matriarch has laid.
    pub size: u8,
    /// Turns left of `effects.sleeping`.
    pub sleep_turns: i8,
    /// Turns left of `effects.lindwurm_acid`.
    pub acid_turns: i8,
    /// First round in which a skill with a cooldown can be used again: the web, the hex. Eggs hatch in it.
    pub ready_round: u8,
    /// Uses this turn of a skill with a limit per turn.
    pub uses: u8,
    /// Low byte of `skill_exec_seq` of the skill that shook off the last sapling.
    pub shed_seq: u8,
    /// Whom a cultist holds with a man catcher, -1 without one.
    pub holds: i8,
    /// First round in which the high priest can call for help again or the lich move the ground, and the last in which a priest chanted.
    pub call_round: u8,
    pub chant_round: u8,
    /// `effects.sacrificed`: 1 drives a cultist on, -1 blinds his enemy, from the round it was put on to the end of
    /// his turn in the next (or `rite_turns` turns when refreshed).
    pub rite: i8,
    pub rite_turns: u8,
    pub rite_round: u8,
    pub sac_ap_pen: u8,
    pub sac_vis_pen: i8,
    /// Davkul cultist subtype (`1..=4` priests, `5` Acolyte, `6` Fanatic, `7` Defiler, `8` Sacrifice).
    pub cult_kind: u8,
    /// `effects.sacrificed_effect_enlightened` is already active (`IsStacking = false`).
    pub enlightened: bool,
    /// Player brother with `background.cultist` or `background.converted_cultist`.
    pub is_cultist_bro: bool,
    /// Holds a non-`sacrificial_collar` accessory (eligible for High Priest `-3 AP` on `effects.sacrified_enemy`).
    pub no_collar_acc: bool,
    /// Column of the field a lich has marked for his lightning, -1 without one.
    pub storm: i8,
    /// His wolf bites for free once a turn beside a goblin's own blows (`actives.wolf_bite`); `uses` counts the bite.
    pub steed_bites: bool,
}

impl Default for BeastState {
    fn default() -> Self {
        Self {
            kind: BeastKind::None, other_half: -1, size: 0, sleep_turns: 0, acid_turns: 0, ready_round: 0, uses: 0, shed_seq: 0, holds: -1, call_round: 0, chant_round: 0,
            rite: 0, rite_turns: 0, rite_round: 0, sac_ap_pen: 0, sac_vis_pen: 0, cult_kind: 0, enlightened: false, is_cultist_bro: false, no_collar_acc: false,
            storm: -1, steed_bites: false,
        }
    }
}

/// What a monster of one size has, as probed in the game.
pub struct Stage {
    hp: i16,
    damage: [i16; 2],
    arm_mult: f32,
    skill: [i16; 2],
    defense: [i16; 2],
    init: i16,
    bravery: i16,
    reach: i8,
}

const GHOUL: [Stage; 3] = [
    Stage { hp: 80, damage: [25, 40], arm_mult: 0.75, skill: [60, 0], defense: [10, 15], init: 125, bravery: 50, reach: 4 },
    Stage { hp: 200, damage: [40, 60], arm_mult: 0.75, skill: [70, 0], defense: [15, 10], init: 110, bravery: 80, reach: 6 },
    Stage { hp: 380, damage: [55, 80], arm_mult: 0.75, skill: [80, 0], defense: [20, 5], init: 95, bravery: 110, reach: 8 },
];
const GOLEM: [Stage; 3] = [
    Stage { hp: 110, damage: [35, 45], arm_mult: 0.60, skill: [65, 60], defense: [-5, -5], init: 60, bravery: 999, reach: 4 },
    Stage { hp: 220, damage: [70, 90], arm_mult: 0.65, skill: [75, 70], defense: [0, -10], init: 50, bravery: 999, reach: 7 },
    Stage { hp: 440, damage: [105, 135], arm_mult: 0.70, skill: [80, 80], defense: [5, -15], init: 40, bravery: 999, reach: 10 },
];

/// The size whose hitpoints come closest.
fn size_by_hp(stages: &[Stage; 3], hp_max: i16) -> u8 {
    (0..3).min_by_key(|&i| (stages[i].hp - hp_max).abs()).unwrap_or(0) as u8 + 1
}

/// Kind of whoever was sent with one of these skills, the telling ones first.
const KIND_BY_SKILL: [(u8, BeastKind); 24] = [
    (SSID_SLEEP, BeastKind::Alp),
    (SSID_NIGHTMARE, BeastKind::Alp),
    (SSID_UPROOT, BeastKind::Schrat),
    (SSID_GROW_SHIELD, BeastKind::Schrat),
    (SSID_SCHRAT_SMALL_ROOT, BeastKind::Sapling),
    (SSID_MERGE_GOLEM, BeastKind::Golem),
    (SSID_THROW_GOLEM, BeastKind::Golem),
    (SSID_UNSTOPPABLE_CHARGE, BeastKind::Unhold),
    (SSID_SWEEP_ZOC, BeastKind::Unhold),
    (SSID_FLING_BACK, BeastKind::Unhold),
    (SSID_WEB_SPAWN, BeastKind::SpiderBoss),
    (SSID_WEB, BeastKind::Spider),
    (SSID_HEX, BeastKind::Hexe),
    (SSID_CHARM, BeastKind::Hexe),
    (SSID_BOSS_SWALLOW, BeastKind::GhoulBoss),
    (SSID_BOSS_DEVOUR_ALLY, BeastKind::GhoulBoss),
    (SSID_GRUESOME_FEAST, BeastKind::Ghoul),
    (SSID_SWALLOW_WHOLE, BeastKind::Ghoul),
    (SSID_KRAKEN_DEVOUR, BeastKind::Kraken),
    (SSID_KRAKEN_ENSNARE, BeastKind::Tentacle),
    (SSID_KRAKEN_MOVE, BeastKind::Tentacle),
    (SSID_GORE, BeastKind::Trickster),
    (SSID_TELEPORT, BeastKind::Trickster),
    (SSID_BOSS_SPIT, BeastKind::SerpentBoss),
];

impl FlatActor {
    /// Takes the kind from the skills it was sent with, and the counters if the client knows them.
    pub(super) fn load_beast(&mut self, av: &Value, round: u16) {
        let has = |ssid| self.has_skill_slot(ssid);
        if self.effects2 & EFF2_LINDWURM_FLAG != 0 {
            let tail = has(SSID_MOVE_TAIL) || has(SSID_TAIL_SLAM);
            self.beast.kind = if tail { BeastKind::LindwurmTail } else { BeastKind::LindwurmHead };
        } else if self.side == 1 {
            if let Some(&(_, kind)) = KIND_BY_SKILL.iter().find(|(ssid, _)| has(*ssid)) {
                self.beast.kind = kind;
            } else if self.tac_abil_mask & (TAC_MON_HEX | TAC_MON_CHARM) != 0 {
                self.beast.kind = BeastKind::Hexe;
            } else if self.tac_abil_mask & TAC_MON_FEAST != 0 {
                self.beast.kind = BeastKind::Ghoul;
            } else if self.skills & SK_WEB != 0 {
                self.beast.kind = BeastKind::Spider;
            } else if self.is_like_eggs(av) {
                self.beast.kind = BeastKind::Eggs;
            }
        }
        let n = |key: &str| av[key].as_i64();
        // The column a lich has marked on an earlier turn, and which of his spells for one battle are spent.
        self.beast.storm = n("stormX").unwrap_or(-1).clamp(-1, 127) as i8;
        let spent_once = n("lichS").unwrap_or(0);
        for (bit, ssid) in [(1, SSID_RAISE_ALL), (2, SSID_GEOMANCY_ONCE)] {
            if spent_once & bit != 0 {
                if let Some(slot) = self.find_skill_slot_idx(ssid) {
                    self.skill_slots[slot].ssid = SSID_NONE;
                }
            }
        }
        if self.talents.has(Talent::MummyMiasma) {
            self.beast.size = n("beastN").unwrap_or(0).clamp(0, 99) as u8;
        }
        match self.beast.kind {
            BeastKind::Golem => {
                self.beast.size = n("beastN").map_or(size_by_hp(&GOLEM, self.hp_max), |size| size.clamp(1, 3) as u8);
            }
            // The client tells only the largest apart.
            BeastKind::Ghoul => {
                self.nach_tier = self.nach_tier.max(size_by_hp(&GHOUL, self.hp_max));
                // His belly is full: he will not swallow another in this battle.
                if self.nach_tier == 3 && self.find_skill_slot(SSID_SWALLOW_WHOLE).is_some_and(|slot| slot.flags & SSLOT_FL_USABLE == 0) {
                    self.tac_abil_mask &= !TAC_MON_SWALLOW;
                }
            }
            BeastKind::Eggs | BeastKind::Kraken | BeastKind::SpiderBoss => {
                self.beast.size = n("beastN").unwrap_or(0).clamp(0, 99) as u8;
            }
            BeastKind::LindwurmTail => {
                // A blow at the tail always lands on the body.
                self.perks2 |= PERK2_IMM_HEAD;
                // The slams bring their own damage; the body has none.
                if self.dmg_max <= 1 {
                    [self.dmg_min, self.dmg_max] = SLAM_DAMAGE;
                    self.arm_mult = SLAM_ARMOR_MULT;
                }
            }
            _ => {}
        }
        // Of the three turns an old client leaves open, the middle.
        self.beast.sleep_turns = n("sleepT").unwrap_or(2 * i64::from(self.is_sleeping())).clamp(0, 20) as i8;
        self.beast.acid_turns = n("acidT").unwrap_or(0).clamp(0, 20) as i8;
        // An old client does not say how long; the middle of the turns is the best guess.
        let spent = |ssid| self.find_skill_slot(ssid).is_some_and(|slot| slot.flags & SSLOT_FL_USABLE == 0);
        let guess = if spent(SSID_WEB) { 2 } else { i64::from(spent(SSID_HEX)) };
        let cooldown = n("coolT").unwrap_or(guess).clamp(0, 3);
        // It counts down as a turn starts, so the turn still to come this round already takes one off.
        let to_come = i64::from(cooldown > 0 && self.is_turn_done == 0 && self.wait_spent == 0);
        self.beast.ready_round = (i64::from(round) + cooldown - to_come).min(255) as u8;
        if self.beast.kind == BeastKind::Eggs {
            self.beast.ready_round = 0;
        }
        // A column marked on this very turn waits for the next one.
        if self.beast.storm >= 0 && self.find_skill_slot(SSID_LIGHTNING_STORM).is_some_and(|slot| slot.flags & SSLOT_FL_USABLE == 0) {
            self.beast.ready_round = (round + 1).min(255) as u8;
        }
        // `sacrifice_ally` and `summon_reinforcements` tick cooldowns at `onTurnEnd`.
        if let Some(sac_cd) = n("sacCd") {
            let cd = sac_cd.max(0) as u16;
            self.beast.ready_round = if cd > 0 { (round + cd + u16::from(self.is_turn_done != 0)).min(255) as u8 } else { 0 };
        }
        if let Some(call_cd) = n("callCd") {
            let cd = call_cd.max(0) as u16;
            self.beast.call_round = if cd > 0 { (round + cd + u16::from(self.is_turn_done != 0)).min(255) as u8 } else { 0 };
        }
    }

    /// `enemies/spider_eggs`: no skills, no action points, and the defense that only they have.
    fn is_like_eggs(&self, av: &Value) -> bool {
        self.flags & FL_BEAST != 0 && av["apMax"].as_i64() == Some(0) && self.hp_max == 20 && av["mdef"].as_i64() == Some(-50)
    }

    pub fn is_eggs(&self) -> bool {
        self.beast.kind == BeastKind::Eggs
    }

    pub fn is_lindwurm_tail(&self) -> bool {
        self.beast.kind == BeastKind::LindwurmTail
    }

    /// Uid of the other half of a lindwurm.
    pub fn other_half(&self) -> Option<usize> {
        usize::try_from(self.beast.other_half).ok()
    }

    /// One like this, unhurt and with its turn before it.
    pub fn renewed(&self) -> Self {
        const PASSING: u64 = EFF_ROOTED | EFF_NET | EFF_WEB | EFF_DAZED | EFF_STAGGERED | EFF_STUNNED | EFF_SLEEPING;
        FlatActor {
            flags: self.flags | FL_ALIVE,
            hp: self.hp_max,
            fat: 0,
            ap: self.ap_max,
            effects: self.effects & !PASSING,
            is_turn_done: 0,
            turn_started: 0,
            wait_spent: 0,
            stun_turns: 0,
            daze_turns: 0,
            stagger_turns: 0,
            overwhelm_stacks: 0,
            bleed_stacks: 0,
            bleed_turns: 0,
            ..*self
        }
    }

    /// Whether the skill with a cooldown can be used again.
    pub fn is_ready(&self, round: u16) -> bool {
        round >= u16::from(self.beast.ready_round)
    }

    /// `ghoul.grow`, after a meal: a size bigger and unhurt.
    pub fn grow_ghoul(&mut self) {
        let from = self.nach_tier.clamp(1, 3);
        self.nach_tier = (from + 1).min(3);
        self.resize(&GHOUL, from, self.nach_tier);
        self.perks |= PERK_COUP_DE_GRACE;
        if self.nach_tier == 3 {
            self.perks |= PERK_FEARSOME | PERK_MENACING;
            self.flags |= FL_HVT_ELITE;
            self.tac_abil_mask |= TAC_MON_SWALLOW;
            self.push_skill_slot(SkillSlot {
                ssid: SSID_SWALLOW_WHOLE, ap_cost: 9, fat_cost: 25, min_r: 1, max_r: 1, hit_bonus: 0, dmg_mult_pct: 100,
                arm_mult_pct: 0, flags: SSLOT_FL_ATK | SSLOT_FL_USABLE, dir_mult_pct: 0, sec_flags: 0,
            });
        }
    }

    /// `sand_golem.grow` and `shrink`: another size, always whole again.
    pub fn resize_golem(&mut self, size: u8) {
        self.resize(&GOLEM, self.beast.size.clamp(1, 3), size);
        self.beast.size = size;
        self.body_arm = self.body_arm_max;
        self.head_arm = self.head_arm_max;
        self.flags = self.flags & !FL_IMM_KB | if size == 3 { FL_IMM_KB } else { 0 };
    }

    fn resize(&mut self, stages: &[Stage; 3], from: u8, to: u8) {
        let (from, to) = (&stages[usize::from(from) - 1], &stages[usize::from(to) - 1]);
        self.hp_max = (self.hp_max + to.hp - from.hp).max(1);
        self.hp = self.hp_max;
        self.dmg_min = (self.dmg_min + to.damage[0] - from.damage[0]).max(1);
        self.dmg_max = (self.dmg_max + to.damage[1] - from.damage[1]).max(self.dmg_min);
        self.arm_mult *= to.arm_mult / from.arm_mult;
        self.add_flat_skill(to.skill[0] - from.skill[0], to.skill[1] - from.skill[1]);
        self.add_flat_defense(to.defense[0] - from.defense[0], to.defense[1] - from.defense[1]);
        self.add_init_base(to.init - from.init);
        self.brav += to.bravery - from.bravery;
        self.base_reach += to.reach - from.reach;
        self.reach += to.reach - from.reach;
    }

    /// `enemies/spider`, as probed in the game, on the side of `parent`.
    pub fn spider(parent: &FlatActor, brood: Brood) -> Self {
        let mut m = FlatActor { side: parent.side, orig_side: parent.orig_side, faction: parent.faction, ..FlatActor::default() };
        let (hp, skill, defense, bravery, ap, direct) = match brood {
            Brood::Hatched => (60, 60, 15, 75, 11, 1.0),
            // `spider_boss_web_spawn`.
            Brood::Spiderling => (25, 40, 10, 200, 11, 0.4),
            Brood::Elite => (300, 85, 40, 300, 12, 1.8),
        };
        m.flags = FL_ALIVE | FL_BEAST | FL_IMM_DISARM;
        m.flags2 = FL2_LIVE_SKILLS;
        m.perks = PERK_BACKSTABBER | PERK_PATHFINDER;
        m.perks2 = PERK2_IMM_POISON | PERK2_BETWEEN_THE_RIBS;
        m.effects2 |= EFF2_NON_PLAYER_CTRL;
        m.beast.kind = BeastKind::Spider;
        m.skills = SK_PRIMARY_MELEE | SK_SPIDER_BITE | SK_WEB | SK_FOOTWORK;
        [m.hp, m.hp_max] = [hp; 2];
        [m.body_arm, m.body_arm_max, m.head_arm, m.head_arm_max] = [20; 4];
        [m.ap, m.ap_max] = [ap; 2];
        [m.fat_max, m.base_stamina] = [130; 2];
        m.fat_rec = 20;
        m.morale = MORALE_STEADY;
        m.brav = bravery;
        [m.msk, m.mdef, m.rdef] = [skill, defense, 25];
        [m.base_mdef, m.base_rdef] = [defense, 25];
        [m.r1_msk_unbaked, m.r1_mdef_unbaked, m.r1_rdef_unbaked] = [f32::from(skill), f32::from(defense), 25.0];
        [m.init, m.base_init] = [150; 2];
        m.set_init_base(150.0);
        [m.dmg_min, m.dmg_max] = [20, 40];
        m.arm_mult = 0.7;
        [m.reach, m.base_reach] = [3; 2];
        m.ideal_range = 1;
        m.pri_ap = 6;
        m.pri_fat = 10;
        // Hatched ones are worth half.
        m.xp_val = if brood == Brood::Hatched { 50 } else { 100 };
        for (ssid, ap_cost, fat_cost, flags, dir_mult_pct) in [
            (SSID_PRIMARY_MELEE, 6, 10, SSLOT_FL_ATK, (30.0 * direct) as u8),
            (SSID_WEB, 6, 25, SSLOT_FL_ATK, 0),
            (SSID_FOOTWORK, 3, 20, 0, 0),
        ] {
            m.push_skill_slot(SkillSlot {
                ssid, ap_cost, fat_cost, min_r: 1, max_r: 1, hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 0,
                flags: flags | SSLOT_FL_USABLE, dir_mult_pct, sec_flags: 0,
            });
        }
        m
    }

    /// `enemies/schrat_small`, as probed in the game.
    pub fn sapling(parent: &FlatActor) -> Self {
        let mut m = FlatActor { side: parent.side, orig_side: parent.orig_side, faction: parent.faction, ..FlatActor::default() };
        // Shed by a wounded schrat, so no unit of its own in the score.
        m.flags = FL_ALIVE | FL_SUMMON | FL_IMM_STUN | FL_IMM_KB | FL_IMM_ROOT | FL_IMM_DISARM | FL_IMM_BLEED;
        m.flags2 = FL2_LIVE_SKILLS;
        m.perks = PERK_CRIPPLING | PERK_STEEL_BROW;
        m.perks2 = PERK2_IMM_POISON | PERK2_IMM_HEAD | PERK2_IMM_LEG | PERK2_IMM_INJURY;
        m.effects2 |= EFF2_NON_PLAYER_CTRL;
        m.hide = parent.hide;
        m.beast.kind = BeastKind::Sapling;
        [m.hp, m.hp_max] = [75; 2];
        [m.ap, m.ap_max] = [7; 2];
        [m.fat_max, m.base_stamina] = [400; 2];
        m.fat_rec = 15;
        m.morale = MORALE_STEADY;
        m.brav = 150;
        [m.msk, m.mdef, m.rdef] = [80, 15, 15];
        [m.base_mdef, m.base_rdef] = [15; 2];
        [m.r1_msk_unbaked, m.r1_mdef_unbaked, m.r1_rdef_unbaked] = [80.0, 15.0, 15.0];
        [m.init, m.base_init] = [80; 2];
        m.set_init_base(80.0);
        [m.dmg_min, m.dmg_max] = [0; 2];
        [m.reach, m.base_reach] = [3; 2];
        m.ideal_range = 1;
        m.xp_val = 50;
        m.skills = 0;
        m.tac_abil_mask = TAC_SCHRAT_SMALL_ROOT;
        for (ssid, ap_cost, flags) in [
            (SSID_UPROOT_ZOC, 5, SSLOT_FL_ATK | SSLOT_FL_AOE),
            (SSID_SCHRAT_SMALL_ROOT, 6, SSLOT_FL_ATK),
        ] {
            m.push_skill_slot(SkillSlot {
                ssid, ap_cost, fat_cost: 25, min_r: 1, max_r: 1, hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 0,
                flags: flags | SSLOT_FL_USABLE, dir_mult_pct: 0, sec_flags: 0,
            });
        }
        m
    }
}

/// Where a new spider comes from.
#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub enum Brood {
    Hatched,
    Spiderling,
    Elite,
}

/// `actives.tail_slam` and its kin, as probed in the game.
const SLAM_DAMAGE: [i16; 2] = [60, 120];
const SLAM_ARMOR_MULT: f32 = 1.5;

impl FlatBattleState {
    /// Joins every tail to its body: the one the client names, else the nearest that has none.
    pub(super) fn join_lindwurms(&mut self, body_of: impl Fn(usize) -> Option<usize>) {
        for tail in 0..self.n_actors {
            let t = self.actors[tail];
            if !t.is_lindwurm_tail() || !t.alive() {
                continue;
            }
            let free = |head: &usize| {
                let h = &self.actors[*head];
                h.beast.kind == BeastKind::LindwurmHead && h.side == t.side && h.beast.other_half < 0 && h.alive()
            };
            let body = body_of(tail)
                .filter(free)
                .or_else(|| (0..self.n_actors).filter(free).min_by_key(|&h| self.map.tile_dist(self.actors[h].tile, t.tile)));
            if let Some(body) = body {
                self.actors[tail].beast.other_half = body as i8;
                self.actors[body].beast.other_half = tail as i8;
            }
        }
    }

    /// Puts a new unit on the map to act last this round. Its uid, or `None` without room.
    pub fn add_actor(&mut self, mut m: FlatActor, tile: i16) -> Option<usize> {
        let uid = self.n_actors;
        if uid >= MAX_ACTORS || tile < 0 || self.occ_actor[tile as usize] >= 0 {
            return None;
        }
        m.uid = uid as u16;
        m.tile = tile;
        self.actors[uid] = m;
        self.occ_actor[tile as usize] = uid as i16;
        self.push_tq(uid as u16);
        self.n_actors += 1;
        self.refresh_dynamic_auras();
        Some(uid)
    }

    /// Whether anybody could be put on the tile.
    pub fn is_tile_free(&self, tile: i16) -> bool {
        tile >= 0 && self.occ_actor[tile as usize] < 0 && self.map.static_blocked[tile as usize] == 0
    }
}
