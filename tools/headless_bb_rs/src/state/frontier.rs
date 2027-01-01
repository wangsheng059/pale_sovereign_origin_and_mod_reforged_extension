//! Compact V6.3 tactical roles, action locks and time-limited modifiers.
//! The live snapshot carries final stats. A status change adds only its delta.
use super::{FlatActor, FlatBattleState, FrontSkill, MountFamily, MAX_SKILL_SLOTS};
use serde_json::Value;
use std::sync::Arc;

#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub enum FrontMode {
    Rush,
    Arc,
    Pulse,
    Hit,
    Call,
    Throw,
    Bless,
    Spell,
    Line,
    Wake,
    Gaze,
    Crack,
    Chant,
    Sabotage,
    Order,
}

#[cfg_attr(feature = "decision-trace", derive(PartialEq))]
#[derive(Clone, Copy, Debug)]
pub struct FrontAction {
    pub skill: FrontSkill,
    pub id: &'static str,
    pub mode: FrontMode,
    pub ap: i16,
    pub fatigue: i16,
    pub cooldown: u8,
    pub min: i32,
    pub max: i32,
    pub damage: [i16; 2],
    pub wear: f32,
    pub direct: f32,
}

pub const MAMMOTH: u32 = 1 << 0;
pub const ROCK: u32 = 1 << 1;
pub const BOG: u32 = 1 << 2;
pub const SKALD: u32 = 1 << 3;
pub const ANCESTOR: u32 = 1 << 4;
pub const PACK: u32 = 1 << 5;
pub const DIVER: u32 = 1 << 6;
pub const SCAR: u32 = 1 << 7;
pub const FLAYER: u32 = 1 << 8;
pub const IRONSCAR: u32 = 1 << 9;
pub const REAVER: u32 = 1 << 10;
pub const CHANTER: u32 = 1 << 11;
pub const KHAN: u32 = 1 << 12;
pub const BLOODFANG: u32 = 1 << 13;
pub const MIREFANG: u32 = 1 << 14;
pub const SCAR_LORD: u32 = 1 << 15;
pub const EMPEROR: u32 = 1 << 16;
pub const WOLF: u32 = 1 << 17;
pub const BARBARIAN: u32 = 1 << 18;
pub const NORD_CHOSEN: u32 = 1 << 19;
pub const ORC: u32 = 1 << 20;
pub const WYVERN_OR_UNHOLD: u32 = 1 << 21;
pub const TRIBE_INFANTRY: u32 = 1 << 22;
pub const UNDEAD_LEGION: u32 = 1 << 23;
pub const NORTH: u32 = 1 << 24;
pub const SOUTH: u32 = 1 << 25;
pub const SHAMAN: u32 = 1 << 26;
pub const INDESTRUCTIBLE: u32 = 1 << 27;
pub const DUAL_CLEAVER: u32 = 1 << 28;
pub const CARRIES_AXE: u32 = 1 << 29;
pub const IMMUNE_PUSH: u32 = 1 << 30;
pub const SKEL_GUARD: u32 = 1 << 31;

pub const SONG: usize = 0;
pub const AXE_CHILL: usize = 1;
pub const HOWL: usize = 2;
pub const WARCRY: usize = 3;
pub const PRIORITY: usize = 4;
pub const PAIN: usize = 5;
pub const BLOOD_ROAR: usize = 6;
pub const WYVERN_HOWL: usize = 7;
pub const BOILING: usize = 8;
pub const EDICT: usize = 9;
pub const HOOKED: usize = 10;
pub const MUD_HIT: usize = 11;
pub const TROPHY: usize = 12;
pub const MUSHROOM: usize = 13;
pub const SHAKEN: usize = 14;
pub const AMBUSH: usize = 15;
pub const RED_EYE: usize = 16;
pub const RALLY: usize = 17;
pub const DECREE: usize = 18;
pub const ERE_WE_GO: usize = 19;
pub const N_FRONT_EFFECTS: usize = 20;

#[cfg_attr(feature = "decision-trace", derive(PartialEq))]
#[derive(Default, Debug, Copy, Clone)]
pub struct FrontUnit {
    pub roles: u32,
    // Offhand minus main-hand damage, head, reach and accuracy. Percentages
    // are expressed relative to the live main-hand sheet.
    pub off_delta: [i8; 5],
    pub off_wear: u8,
    pub off_direct: u8,
    pub main_direct: u8,
    pub eligible_guard: bool,
    pub size: u8,
    pub has_actions: bool,
    pub locked: [u8; MAX_SKILL_SLOTS],
    pub duration: [u8; N_FRONT_EFFECTS],
    pub fresh: u32,
    pub spent: u32,
    pub ire: u8,
    pub pain_uses: u8,
    pub pain_round: u16,
    pub reaver_steps: u8,
    pub defied: bool,
    pub recovered: u16,
    pub loaded_round: u16,
    pub crush_ready: bool,
    pub phase: u8,
    pub mounted_emperor: bool,
    pub wakes_left: u8,
    pub emperor_aura: bool,
    pub totem_aura: bool,
    pub thick_mud: bool,
    pub mud_baked: bool,
    pub low_hp_fury: bool,
    pub tribe: bool,
    pub greenskin: bool,
    pub bow: bool,
    pub hunter_bat: bool,
    pub sky_hunter: bool,
    pub returned_ijirok: bool,
    pub root_effects: u32,
    pub no_raise: bool,
}

#[derive(Debug, Default, Copy, Clone)]
pub struct Modifiers {
    pub melee: i16,
    pub ranged: i16,
    pub defense: i16,
    pub resolve: i16,
    pub initiative: i16,
    pub strike: f32,
    pub armor: f32,
    pub physical: i16,
}

#[cfg_attr(feature = "decision-trace", derive(PartialEq))]
#[derive(Clone, Debug, Default)]
pub struct Terrain {
    pub snow: [u64; 16],
    pub swamp: [u64; 16],
    pub impassable: [u64; 16],
}
impl Terrain {
    #[inline]
    pub fn has(bits: &[u64; 16], tile: i16) -> bool {
        tile >= 0 && (tile as usize) < 1024 && bits[tile as usize / 64] & (1u64 << (tile % 64)) != 0
    }
    fn mark(bits: &mut [u64; 16], tile: usize) {
        bits[tile / 64] |= 1 << (tile % 64);
    }
}

#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub enum ObjectiveKind {
    Totem,
    Mushroom,
    Trophy,
    Other,
}

#[cfg_attr(feature = "decision-trace", derive(PartialEq))]
#[derive(Clone, Debug)]
pub struct Objective {
    pub kind: ObjectiveKind,
    pub tile: i16,
    pub team: u8,
    pub hp: i16,
}

#[cfg_attr(feature = "decision-trace", derive(PartialEq))]
#[derive(Default, Clone, Debug)]
pub struct FrontField {
    pub terrain: Option<Arc<Terrain>>,
    pub mud: Vec<(i16, u16)>,
    pub guards: Vec<i16>,
    pub goals: Vec<Objective>,
    pub seat_limit: bool,
    pub active: bool,
}

fn yes(v: &Value) -> bool {
    v.as_bool()
        .unwrap_or_else(|| v.as_i64().is_some_and(|n| n > 0))
}
fn n(v: &Value) -> u8 {
    v.as_u64().unwrap_or(0).min(255) as u8
}

impl FrontUnit {
    #[inline]
    pub fn has(&self, bits: u32) -> bool {
        self.roles & bits != 0
    }
    #[inline]
    pub fn active(&self, k: usize) -> bool {
        self.duration[k] > 0
    }
    #[inline]
    pub fn first(&self, k: usize) -> bool {
        self.fresh & (1 << k) != 0
    }
    #[inline]
    pub fn ready(&self, k: usize) -> bool {
        self.active(k) && self.spent & (1 << k) == 0
    }
    pub fn immune_to_push(&self) -> bool {
        self.has(IMMUNE_PUSH | MAMMOTH | ROCK | BOG | EMPEROR)
            || self.active(BLOOD_ROAR)
            || self.active(EDICT)
    }
    pub fn role(name: &str) -> u32 {
        match name.trim_start_matches("racial.") {
            "tundra_mammoth" => MAMMOTH,
            "rock_unhold" => ROCK,
            "bog_unhold" => BOG,
            "barbarian_song" => SKALD,
            "barbarian_ancestor" => ANCESTOR,
            "barbarian_pack" => PACK,
            "barbarian_diver" => DIVER,
            "orc_scarhide" => SCAR,
            "orc_flayer" => FLAYER,
            "orc_ironscar_berserk" => IRONSCAR,
            "orc_feral_reaver" => REAVER,
            "orc_blood_totem" => CHANTER,
            "khan" => KHAN,
            "orc_bloodfang_lord" => BLOODFANG,
            "orc_mirefang_lord" => MIREFANG,
            "orc_scarhide_lord" => SCAR_LORD,
            "conqueror_imperium" => EMPEROR,
            _ => 0,
        }
    }
    pub fn root_armor(&self) -> f32 {
        let mut factor = 1.;
        if self.root_effects & (1 << BLOOD_ROAR) != 0 {
            factor *= 1.2;
        }
        if self.root_effects & (1 << EDICT) != 0 {
            factor *= 1.15;
        }
        factor
    }
    pub fn modifiers(&self) -> Modifiers {
        let mut m = Modifiers {
            strike: 1.0,
            armor: 1.0,
            ..Default::default()
        };
        if self.active(SONG) {
            m.resolve += 8;
        }
        if self.active(HOWL) && !self.first(HOWL) {
            m.initiative += 10;
        }
        if self.active(WARCRY) && !self.first(WARCRY) {
            m.initiative += 35;
        }
        if self.active(PRIORITY) && !self.first(PRIORITY) {
            m.initiative += 2000;
        }
        if self.active(PAIN) {
            let count = i16::from(self.pain_uses.max(1));
            m.initiative += 8 * count;
            m.strike *= 1.0 + 0.08 * count as f32;
        }
        if self.active(BLOOD_ROAR) {
            m.armor *= 1.20;
        }
        if self.active(WYVERN_HOWL) {
            m.initiative += 15;
        }
        if self.active(BOILING) {
            m.strike *= 1.15;
            m.physical += 5;
        }
        if self.active(EDICT) {
            m.armor *= 1.15;
        }
        if self.active(HOOKED) {
            m.defense -= 8;
        }
        if self.active(MUD_HIT) {
            m.defense -= 8;
        }
        if self.active(TROPHY) {
            m.melee += 8;
            m.resolve += 10;
            m.physical += 5;
        }
        if self.active(MUSHROOM) {
            m.strike *= 1.2;
            m.defense -= 15;
        }
        if self.active(SHAKEN) {
            m.defense -= 5;
            m.initiative -= 15;
        }
        if self.active(AMBUSH) {
            m.initiative -= 25;
        }
        if self.active(RED_EYE) {
            m.defense -= 10;
        }
        if self.active(RALLY) {
            m.defense += 6;
        }
        if self.active(ERE_WE_GO) {
            m.melee += 10;
        }
        if self.active(DECREE) {
            m.melee += 6;
            m.initiative += 20;
        }
        if self.low_hp_fury {
            m.initiative += 15;
            m.strike *= 1.2;
        }
        if self.phase == 2 {
            m.strike *= 1.2;
        }
        if self.thick_mud {
            m.defense -= 10;
        }
        if self.emperor_aura {
            m.melee += 8;
            m.defense += 6;
        }
        if self.totem_aura {
            m.resolve += 6;
        }
        m.strike *= 1.0 + 0.05 * f32::from(self.ire);
        m.physical += 2 * i16::from(self.ire);
        m
    }
}

impl FlatActor {
    pub(crate) fn load_frontier(&mut self, row: &Value, round: u16) {
        let v = &row["fh"];
        let mut f = FrontUnit::default();
        let key = v["key"]
            .as_str()
            .or_else(|| row["el"]["key"].as_str())
            .unwrap_or("");
        f.loaded_round = round;
        f.roles = v["tags"].as_u64().unwrap_or(0) as u32;
        if yes(&v["guard"]) {
            f.roles |= SKEL_GUARD;
        }
        for s in v["races"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
        {
            f.roles |= FrontUnit::role(s);
        }
        f.size = n(&v["size"]);
        if f.size == 0 && f.has(MAMMOTH) {
            f.size = 9;
        }
        f.ire = n(&v["ire"]).min(4);
        f.pain_round = v["pain"].as_u64().unwrap_or(0) as u16;
        f.pain_uses = n(&v["count"]).min(2);
        f.defied = yes(&v["defied"]);
        f.reaver_steps = n(&v["steps"]);
        f.recovered = v["recover"].as_u64().unwrap_or(0) as u16;
        f.crush_ready = yes(&v["crush"]);
        f.phase = n(&v["phase"]);
        f.mounted_emperor = yes(&v["wasMounted"]);
        f.wakes_left = n(&v["wakes"]).min(2);
        f.emperor_aura = yes(&v["imperium"]);
        f.totem_aura = yes(&v["totem"]);
        f.thick_mud = yes(&v["mud"]);
        f.mud_baked = f.thick_mud;
        f.low_hp_fury = f.has(SCAR_LORD) && self.hp * 2 < self.hp_max;
        f.no_raise = yes(&v["sealed"]);
        f.eligible_guard = yes(&v["eligible"]);
        if let Some(w) = v["off"].as_array().filter(|w| w.len() >= 8) {
            let delta = |k: usize| w[k].as_i64().unwrap_or(0).clamp(-127, 127) as i8;
            let pct = |k: usize| (w[k].as_f64().unwrap_or(0.) * 100.).round().clamp(0., 255.) as u8;
            f.off_delta = [delta(0), delta(1), delta(4), delta(5), delta(6)];
            f.off_wear = pct(2);
            f.off_direct = pct(3);
            f.main_direct = pct(7);
        }
        if self.mount.riding {
            f.size = if key.contains("goblin") || key.contains("wolf") {
                3
            } else if key.contains("unhold") {
                7
            } else {
                5
            };
        }
        f.tribe = yes(&v["tribe"]);
        f.greenskin = yes(&v["green"]) || f.has(ORC) || key.starts_with("goblin_");
        f.bow = yes(&v["bow"]);
        f.hunter_bat = key == "goblin_sky_hunter";
        // Prepared undead and companion hunters keep the aerial interception role.
        // Weapon-specific damage bonuses still use the original breed restriction.
        f.sky_hunter = yes(&v["skyHunter"])
            || matches!(
                v["key"].as_str().or_else(|| row["cls"].as_str()).unwrap_or(key),
                "goblin_sky_hunter" | "bgp_undead_goblin_sky_hunter" | "bgp_pet_goblin_sky_hunter"
            );
        f.returned_ijirok = yes(&v["returned"]);
        for status in v["status"].as_array().into_iter().flatten() {
            let Some(i) = status[0].as_u64().filter(|x| *x < N_FRONT_EFFECTS as u64) else {
                continue;
            };
            f.duration[i as usize] = n(&status[1]);
            if yes(&status[2]) {
                f.fresh |= 1 << i;
            }
            if yes(&status[3]) {
                f.spent |= 1 << i;
            }
        }
        for (i, slot) in self.skill_slots[..self.n_skill_slots as usize]
            .iter()
            .enumerate()
        {
            let Some(id) = FrontSkill::from_ssid(slot.ssid) else {
                continue;
            };
            f.has_actions = true;
            f.locked[i] = n(&v["cd"][id.data().id]);
            if self.elem.enabled() {
                self.elem.skills[i] = super::ChannelRule::for_skill(id.data().id, key);
            }
        }
        if f.has(SCAR) && f.pain_round == 0 && round == 0 {
            f.pain_round = u16::MAX;
        }
        for k in 0..N_FRONT_EFFECTS {
            if f.active(k) {
                f.root_effects |= 1 << k;
            }
        }
        if f.has(EMPEROR | SCAR_LORD) {
            self.flags |= super::FL_IMM_STUN;
        }
        if f.has(EMPEROR) {
            self.flags |= super::FL_IMM_DISARM | super::FL_IMM_BLEED;
        }
        if f.immune_to_push() {
            self.flags |= super::FL_IMM_KB;
        }
        if f.has(EMPEROR | MIREFANG) {
            self.perks2 |= super::PERK2_IMM_POISON;
        }
        if f.has(BOG) {
            self.pos_buff_state |= super::POS_SWAMP_IMMUNE;
        }
        self.front = f;
    }
    pub fn front_size(&self) -> u8 {
        if self.mount.riding {
            self.mount.effective_size_value()
        } else if self.front.size > 0 {
            self.front.size
        } else if self.is_solo_flyer() {
            self.flight.size_value
        } else if self.base_reach >= 9 {
            9
        } else {
            5
        }
    }
}

impl FlatBattleState {
    pub(crate) fn load_front_field(&mut self, v: &Value) {
        let mut f = FrontField {
            seat_limit: yes(&v["frontLimit"]),
            ..Default::default()
        };
        let mut terrain = Terrain::default();
        let mut have_terrain = false;
        for row in v["frontTiles"].as_array().into_iter().flatten() {
            let Some(r) = row.as_array().filter(|r| r.len() >= 3) else {
                continue;
            };
            let (Some(x), Some(y)) = (r[0].as_u64(), r[1].as_u64()) else {
                continue;
            };
            if x >= self.map.width as u64 || y >= self.map.height as u64 {
                continue;
            }
            let t = x as usize * self.map.height + y as usize;
            if t >= self.map.n_tiles {
                continue;
            }
            let bits = n(&r[2]);
            if bits & 1 != 0 {
                Terrain::mark(&mut terrain.snow, t);
            }
            if bits & 2 != 0 {
                Terrain::mark(&mut terrain.swamp, t);
            }
            if bits & 4 != 0 {
                Terrain::mark(&mut terrain.impassable, t);
            }
            have_terrain |= bits & 7 != 0;
            if bits & 8 != 0 {
                f.guards.push(t as i16);
            }
            let rem = n(&row[3]);
            if rem > 0 {
                f.mud
                    .push((t as i16, self.round.saturating_add(rem as u16)));
            }
            let key = n(&row[4]);
            if key > 0 {
                let kind = match key {
                    1 => ObjectiveKind::Totem,
                    2 => ObjectiveKind::Mushroom,
                    3 => ObjectiveKind::Trophy,
                    _ => ObjectiveKind::Other,
                };
                f.goals.push(Objective {
                    kind,
                    tile: t as i16,
                    team: n(&row[5]).min(1),
                    hp: row[6].as_i64().unwrap_or(1).clamp(1, 30000) as i16,
                });
            }
        }
        if have_terrain {
            f.terrain = Some(Arc::new(terrain));
        }
        f.active = !f.mud.is_empty()
            || !f.goals.is_empty()
            || !f.guards.is_empty()
            || self.actors[..self.n_actors].iter().any(|a| {
                a.front.has_actions
                    || a.front.roles & 0x1ffff != 0
                    || a.front.emperor_aura
                    || a.front.totem_aura
                    || a.front.thick_mud
                    || a.front.duration.iter().any(|&t| t != 0)
            });
        self.field = f;
    }
    #[inline]
    pub fn front_step_cost(
        &self,
        a: &FlatActor,
        from: i16,
        to: i16,
        original: (i16, i16),
    ) -> (i16, i16) {
        if a.is_airborne() {
            return original;
        }
        let (mut ap, mut fat) = original;
        if (a.front.root_effects & (1 << ERE_WE_GO) != 0) != a.front.active(ERE_WE_GO) {
            ap = (ap + if a.front.active(ERE_WE_GO) { -1 } else { 1 }).max(1);
        }
        if !self.field.mud.is_empty() || a.front.mud_baked {
            let now = !a.front.has(BOG) && self.field.muddy(from, self.round);
            ap = (ap + 2 * (i16::from(now) - i16::from(a.front.mud_baked))).max(1);
        }
        if (a.mount.riding && a.mount.family == MountFamily::Mammoth)
            || (!a.mount.riding && a.front.has(MAMMOTH))
        {
            if self.field.snow(to) {
                let safe = self.field.terrain.as_deref().is_some_and(|m| {
                    !Terrain::has(&m.swamp, to) && !Terrain::has(&m.impassable, to)
                });
                if safe {
                    let key = self.map.movement_key(to as usize);
                    let base = a.terrain_cost(key)[0] as i16;
                    ap = (ap + (base - 1).max(2) - base).max(1);
                }
                if a.mount.mammoth_trait(super::MountState::WINTER_FLEECE) {
                    fat = (fat - 2).max(0);
                }
            } else if a.mount.mammoth_trait(super::MountState::OLD_KNEE) {
                fat += 2;
            }
        }
        (ap, fat)
    }
    #[inline]
    pub fn step_price(&self, a: &FlatActor, from: i16, to: i16, dl: i8) -> (i16, i16) {
        self.front_step_cost(
            a,
            from,
            to,
            a.step_ap_fat(self.map.movement_key(to as usize), dl),
        )
    }
}
impl FrontField {
    #[inline]
    pub fn snow(&self, t: i16) -> bool {
        self.terrain
            .as_deref()
            .is_some_and(|m| Terrain::has(&m.snow, t))
    }
    #[inline]
    pub fn muddy(&self, t: i16, round: u16) -> bool {
        self.mud
            .iter()
            .any(|&(tile, until)| tile == t && until > round)
    }
    #[inline]
    pub fn snow_charge(&self, t: i16) -> bool {
        self.terrain
            .as_deref()
            .is_some_and(|m| Terrain::has(&m.snow, t) && !Terrain::has(&m.impassable, t))
    }
}
