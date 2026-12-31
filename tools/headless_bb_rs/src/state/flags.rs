//! Bit masks and limits shared by live and generated battles.


// ---- Morale states ----
pub const MORALE_FLEEING: i8 = 0;
pub const MORALE_BREAKING: i8 = 1;
pub const MORALE_WAVERING: i8 = 2;
pub const MORALE_STEADY: i8 = 3;
pub const MORALE_CONFIDENT: i8 = 4;
pub const MORALE_IGNORE: i8 = 5;

// ---- Perk bitmasks (u64) ----
pub const PERK_BATTLE_FORGED: u64 = 1 << 0;
pub const PERK_NIMBLE: u64 = 1 << 1;
pub const PERK_DODGE: u64 = 1 << 2;
pub const PERK_RELENTLESS: u64 = 1 << 3;
pub const PERK_UNDERDOG: u64 = 1 << 4;
pub const PERK_BACKSTABBER: u64 = 1 << 5;
pub const PERK_BERSERK: u64 = 1 << 6;
pub const PERK_KILLING_FRENZY: u64 = 1 << 7;
pub const PERK_QUICK_HANDS: u64 = 1 << 8;
pub const PERK_DUELIST: u64 = 1 << 9;
pub const PERK_BULLSEYE: u64 = 1 << 10;
pub const PERK_STEEL_BROW: u64 = 1 << 11;
pub const PERK_INDOMITABLE: u64 = 1 << 12;
pub const PERK_ADRENALINE: u64 = 1 << 13;
pub const PERK_ROTATION: u64 = 1 << 14;
pub const PERK_RECOVER: u64 = 1 << 15;
pub const PERK_SHIELD_MASTERY: u64 = 1 << 16;
pub const PERK_SHIELD_SERGEANT: u64 = 1 << 17;
pub const PERK_PATHFINDER: u64 = 1 << 18;
pub const PERK_OVERWHELM: u64 = 1 << 19;
pub const PERK_FAST_ADAPTION: u64 = 1 << 20;
pub const PERK_COUP_DE_GRACE: u64 = 1 << 21;
pub const PERK_REACH_ADV: u64 = 1 << 22;
pub const PERK_DECISIVE: u64 = 1 << 23;
pub const PERK_POISE: u64 = 1 << 24;
pub const PERK_HEAD_HUNTER: u64 = 1 << 25;
pub const PERK_LONE_WOLF: u64 = 1 << 26;
pub const PERK_EXECUTIONER: u64 = 1 << 27;
pub const PERK_MAST_POLEARM: u64 = 1 << 28;
pub const PERK_MAST_CLEAVER: u64 = 1 << 29;
pub const PERK_MAST_MACE: u64 = 1 << 30;
pub const PERK_MAST_HAMMER: u64 = 1 << 31;
pub const PERK_MAST_SPEAR: u64 = 1 << 32;
pub const PERK_MAST_SWORD: u64 = 1 << 33;
pub const PERK_MAST_THROWING: u64 = 1 << 34;
pub const PERK_MAST_XBOW: u64 = 1 << 35;
pub const PERK_MAST_BOW: u64 = 1 << 36;
pub const PERK_HYBRIDIZATION: u64 = 1 << 37;
pub const PERK_NINE_LIVES: u64 = 1 << 38;
pub const PERK_CRIPPLING: u64 = 1 << 39;
pub const PERK_FEARSOME: u64 = 1 << 40;
pub const PERK_PALE_REGEN: u64 = 1 << 41;
pub const PERK_ANTICIPATION: u64 = 1 << 42;
pub const PERK_SWEEPING_STRIKES: u64 = 1 << 43;
pub const PERK_HOLD_OUT: u64 = 1 << 44;
pub const PERK_MAN_OF_STEEL: u64 = 1 << 45;
pub const PERK_SOFTEN_BLOWS: u64 = 1 << 46;
pub const PERK_TARGET_PRACTICE: u64 = 1 << 47;
pub const PERK_STEADY_BRACE: u64 = 1 << 48;
pub const PERK_VIGOROUS_ASSAULT: u64 = 1 << 49;
pub const PERK_FLESH_OF_IRON: u64 = 1 << 50;
pub const PERK_NECRO_GRANDMASTER: u64 = 1 << 51;
pub const PERK_SECOND_WIND: u64 = 1 << 52;
pub const PERK_EXUDE_CONFIDENCE: u64 = 1 << 53;
pub const PERK_MENACING: u64 = 1 << 54;
pub const PERK_BATTLE_FLOW: u64 = 1 << 55;
pub const PERK_PALE_UNLIFE: u64 = 1 << 56;
pub const PERK_PALE_PLAGUE: u64 = 1 << 57;
pub const PERK_PALE_ROT_STENCH: u64 = 1 << 58;
pub const PERK_PALE_SOUL_SIPHON: u64 = 1 << 59;
pub const PERK_NECRO_FLY_SWARM: u64 = 1 << 60;
pub const PERK_SURVIVAL_INSTINCT: u64 = 1 << 61;
pub const PERK_CONCUSSIVE_STRIKES: u64 = 1 << 62;
pub const PERK_TEMPO: u64 = 1 << 63;

// ---- Secondary Perk bitmasks (perks2: u64) ----
pub const PERK2_EXPLOIT_OPENING: u64 = 1 << 0;
pub const PERK2_SKIRMISHER: u64 = 1 << 1;
pub const PERK2_BOLSTER: u64 = 1 << 2;
pub const PERK2_PHALANX: u64 = 1 << 3;
pub const PERK2_RATTLE: u64 = 1 << 4;
pub const PERK2_REBUKE: u64 = 1 << 5;
pub const PERK2_VIGILANT: u64 = 1 << 6;
pub const PERK2_SANGUINARY: u64 = 1 << 7;
pub const PERK2_BLOODLUST: u64 = 1 << 8;
pub const PERK2_FROM_ALL_SIDES: u64 = 1 << 9;
pub const PERK2_WHIRLING_DEATH: u64 = 1 << 10;
pub const PERK2_LONG_REACH: u64 = 1 << 11;
pub const PERK2_NECRO_REGEN: u64 = 1 << 12;
pub const PERK2_MAST_DAGGER: u64 = 1 << 13;
pub const PERK2_MAST_AXE: u64 = 1 << 14;
pub const PERK2_JUGGERNAUT: u64 = 1 << 15;
pub const PERK2_BGP_IRON_JUGGERNAUT: u64 = 1 << 16;
pub const PERK2_BGP_SUMMON_MASTERY: u64 = 1 << 17;
pub const PERK2_THROUGH_THE_RANKS: u64 = 1 << 18;
pub const PERK2_MAST_FLAIL: u64 = 1 << 19;
pub const PERK2_EN_GARDE: u64 = 1 << 20;
pub const PERK2_ONSLAUGHT_TEMP_LB: u64 = 1 << 21;
pub const PERK2_FLY_SWARM_MINION: u64 = 1 << 22;
pub const PERK2_BLEEDER: u64 = 1 << 23;
pub const PERK2_STATUS_RES: u64 = 1 << 24;
pub const PERK2_IMM_POISON: u64 = 1 << 25;
pub const PERK2_IMM_LEG: u64 = 1 << 26;
pub const PERK2_IMM_HEAD: u64 = 1 << 27;
pub const PERK2_FRIENDLY_BEAST: u64 = 1 << 28;
pub const PERK2_BGP_DEVASTATING_BLOW: u64 = 1 << 29;
pub const PERK2_ANGLER: u64 = 1 << 30;
pub const PERK2_FOLLOW_UP: u64 = 1 << 31;
pub const PERK2_AILING: u64 = 1 << 32;
pub const PERK2_RESILIENT: u64 = 1 << 33;
pub const PERK2_GOBLIN_POISONER: u64 = 1 << 34; // racial.goblin_ambusher / effects.goblin_poison_coat
pub const PERK2_RATTLE_ANY_WEP: u64 = 1 << 35;  // Unhold perk.rf_rattle with RequiredWeaponType == null
// Gen 88 Round 5 (#72-#86 & #69/#81/#85) secondary perks & immunities
pub const PERK2_DYNAMIC_DUO: u64 = 1 << 36;
pub const PERK2_COMBO: u64 = 1 << 37;
pub const PERK2_DOUBLE_STRIKE: u64 = 1 << 38;
pub const PERK2_HIP_SHOOTER: u64 = 1 << 39;
pub const PERK2_IRON_SIGHTS: u64 = 1 << 40;
pub const PERK2_OPPORTUNIST: u64 = 1 << 41;
pub const PERK2_FLAIL_SPINNER: u64 = 1 << 42;
pub const PERK2_DENT_ARMOR: u64 = 1 << 43;
pub const PERK2_BEAR_DOWN: u64 = 1 << 44;
pub const PERK2_BONE_BREAKER: u64 = 1 << 45;
pub const PERK2_BATTLE_FERVOR: u64 = 1 << 46;
pub const PERK2_CALCULATED_STRIKES: u64 = 1 << 47;
pub const PERK2_DEATH_DEALER: u64 = 1 << 48;
pub const PERK2_BETWEEN_THE_RIBS: u64 = 1 << 49;
pub const PERK2_BULLY: u64 = 1 << 50;
pub const PERK2_PHYS_STATUS_RES: u64 = 1 << 51;
pub const PERK2_IMM_SURROUND: u64 = 1 << 52;
pub const PERK2_IMM_INJURY: u64 = 1 << 53;
// Gen 88 Round 6 (#89-#97): All 9 Reforged perks packed directly in `perks2: u64`
pub const PERK2_FRESH_AND_FURIOUS: u64 = 1 << 54;
pub const PERK2_UNSTOPPABLE: u64 = 1 << 55;
pub const PERK2_OFFHAND_TRAINING: u64 = 1 << 56;
pub const PERK2_DEEP_CUTS: u64 = 1 << 57;
pub const PERK2_STRENGTH_IN_NUMBERS: u64 = 1 << 58;
pub const PERK2_RETRIBUTION: u64 = 1 << 59;
pub const PERK2_LEVERAGE: u64 = 1 << 60;
pub const PERK2_WEAR_THEM_DOWN: u64 = 1 << 61;
pub const PERK2_MAULER: u64 = 1 << 62;
pub const PERK2_DISMANTLE: u64 = 1 << 63;

// ---- Active status effect bitmasks (u64) ----
pub const EFF_SHIELDWALL: u64 = 1 << 0;
pub const EFF_SPEARWALL: u64 = 1 << 1;
pub const EFF_RIPOSTE: u64 = 1 << 2;
pub const EFF_INDOMITABLE: u64 = 1 << 3;
pub const EFF_ADRENALINE: u64 = 1 << 4;
pub const EFF_NET: u64 = 1 << 5;
pub const EFF_ROOTED: u64 = 1 << 6;
pub const EFF_WEB: u64 = 1 << 7;
pub const EFF_STUNNED: u64 = 1 << 8;
pub const EFF_DAZED: u64 = 1 << 9;
pub const EFF_STAGGERED: u64 = 1 << 10;
pub const EFF_DISTRACTED: u64 = 1 << 11;
pub const EFF_TAKE_AIM: u64 = 1 << 12;
pub const EFF_CHAMPION: u64 = 1 << 13;
pub const EFF_UNHOLD_RACIAL: u64 = 1 << 14;
pub const EFF_WITHERED: u64 = 1 << 15;
pub const EFF_POISONED: u64 = 1 << 16;
pub const EFF_POSSESSED: u64 = 1 << 17;
pub const EFF_INFUSED: u64 = 1 << 18;
pub const EFF_CURSED: u64 = 1 << 19;
pub const EFF_UNYIELDING: u64 = 1 << 20;
pub const EFF_PALE_DEAD_CMD: u64 = 1 << 21;
pub const EFF_GHOST_RACIAL: u64 = 1 << 22;
pub const EFF_SPECIAL_NIGHT: u64 = 1 << 23;
pub const EFF_SOFTEN_QUIRK: u64 = 1 << 24;
pub const EFF_PALE_FIRST_STRIKE: u64 = 1 << 25;
pub const EFF_PALE_FLESH_FRENZY: u64 = 1 << 26;
pub const EFF_PALE_GRAVE_BLADE: u64 = 1 << 27;
pub const EFF_PALE_LIVING_BOND: u64 = 1 << 28;
pub const EFF_PALE_PREY: u64 = 1 << 29;
pub const EFF_KNEE_ARROW: u64 = 1 << 30;
pub const EFF_COVERED_BY_ALLY: u64 = 1 << 31;
pub const EFF_GRAFT_BONE: u64 = 1 << 32;
pub const EFF_GRAFT_TENDON: u64 = 1 << 33;
pub const EFF_RATTLED: u64 = 1 << 34;
pub const EFF_HOLD_STEADY: u64 = 1 << 35;
pub const EFF_PALE_BOUND_SOUL: u64 = 1 << 36;
pub const EFF_INSECTS: u64 = 1 << 37;
pub const EFF_UNDEAD_POISON: u64 = 1 << 38;
pub const EFF_SWEEPING_ACTIVE: u64 = 1 << 39;
pub const EFF_BERSERKER_RAGE: u64 = 1 << 40;
pub const EFF_WARCRY_USED: u64 = 1 << 41;
pub const EFF_HOOKED_SHIELD: u64 = 1 << 42;
pub const EFF_BETWEEN_THE_EYES: u64 = 1 << 43;
pub const EFF_CHEAP_TRICK: u64 = 1 << 44;
pub const EFF_SPRINT: u64 = 1 << 45;
pub const EFF_ONSLAUGHT: u64 = 1 << 46;
pub const EFF_DEEP_IMPACT: u64 = 1 << 47;
pub const EFF_SLEEPING: u64 = 1 << 48;
pub const EFF_CHARMED: u64 = 1 << 49;
pub const EFF_HEX_MASTER: u64 = 1 << 50;
pub const EFF_SWALLOWED: u64 = 1 << 51;
pub const EFF_BGP_VESSEL: u64 = 1 << 52;
pub const EFF_MUSHROOMS: u64 = 1 << 53;
pub const EFF_RF_COMMANDED: u64 = 1 << 54;
pub const EFF_DENTED_ARMOR: u64 = 1 << 55;
pub const EFF_BGP_SEAL_VANGUARD: u64 = 1 << 56;
pub const EFF_BGP_SEAL_CENTER: u64 = 1 << 57;
pub const EFF_BGP_SEAL_SHADOW: u64 = 1 << 58;
pub const EFF_BGP_SEAL_ANY: u64 = EFF_BGP_SEAL_VANGUARD | EFF_BGP_SEAL_CENTER | EFF_BGP_SEAL_SHADOW;
pub const EFF_CRUS_INDICTED: u64 = 1 << 59;
pub const EFF_CRUS_WARD: u64 = 1 << 60;
pub const EFF_IJUG_CHARGED: u64 = 1 << 61;
pub const EFF_ENCOURAGE_SPENT: u64 = 1 << 62;
pub const EFF_VANGUARD_KILL_USED: u64 = 1 << 63;

// ---- Secondary active status effect bitmasks (`FlatActor::effects2: u64`) ----
pub const EFF2_COVERING_ALLY: u64 = 1 << 0;
pub const EFF2_FEINT_GUARD: u64 = 1 << 1;
pub const EFF2_FEINT_HASTE: u64 = 1 << 2;
pub const EFF2_PALE_ROT_REGEN: u64 = 1 << 3;
pub const EFF2_PALE_DEATH_BURST: u64 = 1 << 4;
pub const EFF2_HYENA_POTION: u64 = 1 << 5;
pub const EFF2_NINE_LIVES_BUFF: u64 = 1 << 6;
pub const EFF2_PALE_CORPSE_POISON: u64 = 1 << 7;
pub const EFF2_SPIDER_POISON: u64 = 1 << 8;
pub const EFF2_BEARDED_BLADE: u64 = 1 << 9;
pub const EFF2_FOLLOW_UP: u64 = 1 << 10;
pub const EFF2_STEADY_BRACE_BROKEN: u64 = 1 << 11;
pub const EFF2_ANGLER_NET_6AP: u64 = 1 << 12;
pub const EFF2_LINDWURM_FLAG: u64 = 1 << 13;
pub const EFF2_NON_PLAYER_CTRL: u64 = 1 << 14;
pub const EFF2_IMM_FIRE: u64 = 1 << 15;
pub const EFF2_BESTIAL_VIGOR: u64 = 1 << 16;
pub const EFF2_SANGUINE_CURSE: u64 = 1 << 17;
pub const EFF2_GRAVE_CHILL: u64 = 1 << 18;
pub const EFF2_SHELLSHOCKED: u64 = 1 << 19;
pub const EFF2_TAUNTED: u64 = 1 << 20;
// Gen 88 Round 6 (#90, #94-#97) status effects & monster perk overrides
pub const EFF2_TRIP_ARTIST: u64 = 1 << 21;
pub const EFF2_WORN_DOWN: u64 = 1 << 22;
pub const EFF2_DISMANTLE_ANY_WEP: u64 = 1 << 23;
pub const EFF2_LEVERAGE_FORCED: u64 = 1 << 24;
pub const EFF2_MAULER_ANY_WEP: u64 = 1 << 25;
// Gen 88 Round 6.2: `perk.bgp_gods_gaze` (诸神注视)
pub const EFF2_GODS_GAZE: u64 = 1 << 26;
// Gen 88 Round 8 (#99, #100): Necromancy Grandmaster Surge (`effects.bgp_necro_surge`) & Necro Minion binding (`effects.bgp_necro_minion`)
pub const EFF2_NECRO_SURGE: u64 = 1 << 27;
pub const EFF2_NECRO_MINION: u64 = 1 << 28;
// Gen 88 Round 9b (#111): Consecrated Crusader actor whose corpse is unraisable (still usable for Corpse Explosion / Flesh Reforge)
pub const EFF2_CONSECRATED_CORPSE: u64 = 1 << 29;
// Gen 89 Block 0 (#125, #126): `mod_undead_curse` (Undead Curse) status flags
pub const EFF2_UC_DEATHLESS: u64 = 1 << 30;
pub const EFF2_UC_FUNERAL_SHROUDS: u64 = 1 << 31;
pub const EFF2_UC_CONSUME_PRIMED: u64 = 1 << 32;
pub const EFF2_UC_CONSUME_PENDING: u64 = 1 << 33;
pub const EFF2_UC_BONE_PILE: u64 = 1 << 34;
pub const EFF2_UC_ON_THE_EDGE: u64 = 1 << 35;
pub const EFF2_UC_DECREPITUDE: u64 = 1 << 36;
// Gen 91 Block 0: Tier-2 Immortal Jade Shell (cheat-death -> 20% HP + 1-turn 50% damage guard)
pub const EFF2_PALE_JADE_SHELL: u64 = 1 << 37;
pub const EFF2_PALE_JADE_GUARD: u64 = 1 << 38;
// Pale Crusader racial & HQ legendary equipment parity flags
pub const EFF2_CRUS_BANE_UNDEAD: u64 = 1 << 39;
pub const EFF2_ETERNAL_PLATE: u64 = 1 << 40;
pub const EFF2_ETERNAL_PLATE_USED: u64 = 1 << 41;
pub const EFF2_DAWNSTAR_SWORD: u64 = 1 << 42;
// Round 14 (#149-#163): Pale Sovereign & Crusader eligibility, equipment, and snapshot flags
pub const EFF2_PALE_UD: u64 = 1 << 43;               // PaleSovereign.isPaleUndeadActor(u)
pub const EFF2_PALE_PERM_UD: u64 = 1 << 44;          // PaleSovereign.isUndead(u) (PalePermanentUndead)
pub const EFF2_PALE_PERM_UD_KNOWN: u64 = 1 << 45;    // isPalePermUd explicitly provided in payload
pub const EFF2_PALE_CHIEF: u64 = 1 << 46;            // PaleSovereign.isChief(u)
pub const EFF2_PALE_CHIEF_KNOWN: u64 = 1 << 47;      // isPaleChief explicitly provided in payload
pub const EFF2_PALE_NECRO_HANDLER: u64 = 1 << 48;    // PaleSovereign.isNecroHandler(u)
pub const EFF2_PALE_EXCLUSIVE_CHAMP: u64 = 1 << 49;  // PaleSovereign.isChampionActor(u)
pub const EFF2_PALE_LEADER_ECHO: u64 = 1 << 50;      // effects.pale_leader_echo
pub const EFF2_PALE_DOOM_MARK: u64 = 1 << 51;        // effects.pale_doom_mark (recomputed on refresh)
pub const EFF2_CRUS_UD_TARGET: u64 = 1 << 52;        // PaleSovereign.isUndeadTarget(u)
pub const EFF2_CRUS_UD_KNOWN: u64 = 1 << 53;         // isCrusUd explicitly provided in payload
pub const EFF2_CRUS_HIGH_PRIEST: u64 = 1 << 54;      // sanctify/blessing m.IsHighPriest
pub const EFF2_CRUS_INDICT_XBOW: u64 = 1 << 55;      // indictment.isDesecratedCrossbowCast()
pub const EFF2_CRUS_JUDGEMENT_COAT: u64 = 1 << 56;   // armor.pale_crusader_judgement_coat
pub const EFF2_CRUS_CARDINAL_VEST: u64 = 1 << 57;    // armor.pale_crusader_cardinal_vestment
pub const EFF2_CRUS_RADIANT_SCEPTER: u64 = 1 << 58;  // effects.pale_crusader_radiant_scepter
pub const EFF2_HAS_GEN_POISON: u64 = 1 << 59;        // effects.poison
pub const EFF2_HAS_FLY_SWARM: u64 = 1 << 60;         // effects.bgp_fly_swarm
pub const EFF2_SCOURGE_FORM_ELIG: u64 = 1 << 61;     // effects.pale_scourge_formation active
pub const EFF2_SCOURGE_FORM_ARCHER: u64 = 1 << 62;   // scourgeRefineKind(u) == "archer"

// ---- Marrow Paste cleanseable DoT mask (`FlatActor::mp_dot_mask: u8`, #152) ----
pub const MP_DOT_BLEED: u8 = 1 << 0;
pub const MP_DOT_ACID: u8 = 1 << 1;
pub const MP_DOT_BURN: u8 = 1 << 2;

// ---- `mod_undead_curse` perk bitflags (`FlatActor::uc_perks: u16`) ----
pub const UCPERK_NECROTIC_RESONANCE: u16 = 1 << 0;
pub const UCPERK_CHILD_OF_NIGHT: u16 = 1 << 1;
pub const UCPERK_ROT_RESTRAINT: u16 = 1 << 2;
pub const UCPERK_DOMINION: u16 = 1 << 3;
pub const UCPERK_GRAVE_COLD: u16 = 1 << 4;
pub const UCPERK_GRAVE_MIASMA: u16 = 1 << 5;
pub const UCPERK_HORRIFYING_PRESENCE: u16 = 1 << 6;
pub const UCPERK_DECREPITUDE: u16 = 1 << 7;
pub const UCPERK_DEFERRED_DEATH: u16 = 1 << 8;
pub const UCPERK_SOUL_HARVEST: u16 = 1 << 9;

// ---- Category 2-4 Tactical & Monster Capability Bitmask (`FlatActor::tac_abil_mask: u64`) ----
pub const TAC_HOOK_SHIELD: u64 = 1 << 0;
pub const TAC_SM_TACKLE: u64 = 1 << 1;
pub const TAC_SM_STANCE_HS: u64 = 1 << 2;
pub const TAC_SM_STANCE_RG: u64 = 1 << 3;
pub const TAC_SM_STANCE_MH: u64 = 1 << 4;
pub const TAC_RF_COMMAND: u64 = 1 << 5;
pub const TAC_RF_ENCOURAGE: u64 = 1 << 6;
pub const TAC_BGP_DISCERNING: u64 = 1 << 7;
pub const TAC_BGP_SEAL_VANGUARD: u64 = 1 << 8;
pub const TAC_RF_BLITZKRIEG: u64 = 1 << 9;
pub const TAC_RF_ONSLAUGHT: u64 = 1 << 10;
pub const TAC_BGP_HUNTING_HOUR: u64 = 1 << 11;
pub const TAC_VOICE_DAVKUL: u64 = 1 << 12;
pub const TAC_BETWEEN_EYES: u64 = 1 << 13;
pub const TAC_CHEAP_TRICK: u64 = 1 << 14;
pub const TAC_RF_SPRINT: u64 = 1 << 15;
pub const TAC_TAUNT: u64 = 1 << 16;
pub const TAC_FALCON: u64 = 1 << 17;
pub const TAC_MUSHROOMS: u64 = 1 << 18;
pub const TAC_ANTIDOTE: u64 = 1 << 19;
pub const TAC_ADJUST_ARMOR: u64 = 1 << 20;
pub const TAC_BREAK_ALLY_FREE: u64 = 1 << 21;
pub const TAC_WAKE_ALLY: u64 = 1 << 22;
pub const TAC_BANDAGE_ALLY: u64 = 1 << 23;
pub const TAC_MON_HEX: u64 = 1 << 24;
pub const TAC_MON_CHARM: u64 = 1 << 25;
pub const TAC_MON_FEAST: u64 = 1 << 26;
pub const TAC_MON_SWALLOW: u64 = 1 << 27;
pub const TAC_MON_SERPENT_HOOK: u64 = 1 << 28;
pub const TAC_MON_GROW_SHIELD: u64 = 1 << 29;
pub const TAC_MON_TAIL_SLAM: u64 = 1 << 30;
pub const TAC_RF_GAIN_GROUND: u64 = 1 << 31;
pub const TAC_RF_MOVE_UNDER_COVER: u64 = 1 << 32;
pub const TAC_ADJUST_ARMOR_ALLY: u64 = 1 << 33;
pub const TAC_BGP_FEINT: u64 = 1 << 34;
pub const TAC_SM_KICK: u64 = 1 << 35;
pub const TAC_BGP_SEAL_CENTER: u64 = 1 << 36;
pub const TAC_BGP_SEAL_SHADOW: u64 = 1 << 37;
pub const TAC_BGP_SEAL_ANY: u64 = TAC_BGP_SEAL_VANGUARD | TAC_BGP_SEAL_CENTER | TAC_BGP_SEAL_SHADOW;
pub const TAC_BGP_SEAL: u64 = TAC_BGP_SEAL_ANY;
pub const TAC_SB_HEAL: u64 = 1 << 38;
pub const TAC_SB_MIRACLE: u64 = 1 << 39;
pub const TAC_MARROW_PASTE: u64 = 1 << 40;
pub const TAC_ANCESTRAL_SUMMONS: u64 = 1 << 41;
pub const TAC_CRUS_SANCTIFY: u64 = 1 << 42;
pub const TAC_CRUS_HOLY_SMITE: u64 = 1 << 43;
pub const TAC_CRUS_INDICTMENT: u64 = 1 << 44;
pub const TAC_CRUS_REDEMPTION: u64 = 1 << 45;
pub const TAC_CRUS_BLESSING: u64 = 1 << 46;
pub const TAC_CRUS_INSPIRATION: u64 = 1 << 47;
pub const TAC_CRUS_MERCY: u64 = 1 << 48;
pub const TAC_CRUS_CLEANSE: u64 = 1 << 49;
pub const TAC_CRUS_FLAGELLATE: u64 = 1 << 50;
pub const TAC_RF_BEARDED_BLADE: u64 = 1 << 51;
pub const TAC_RF_FOLLOW_UP: u64 = 1 << 52;
pub const TAC_RF_NET_PULL: u64 = 1 << 53;
pub const TAC_MON_TAIL_SLAM_BIG: u64 = 1 << 54;
pub const TAC_MON_TAIL_SLAM_SPLIT: u64 = 1 << 55;
pub const TAC_MON_TAIL_SLAM_ZOC: u64 = 1 << 56;
pub const TAC_RF_BESTIAL_VIGOR: u64 = 1 << 57;
pub const TAC_RF_SANGUINE_CURSE: u64 = 1 << 58;
pub const TAC_RF_WAIL: u64 = 1 << 59;
pub const TAC_SCHRAT_SMALL_ROOT: u64 = 1 << 60;
pub const TAC_VAMPIRE_BITE: u64 = 1 << 61;
pub const TAC_DYNAMIC_DUO_SHUFFLE: u64 = 1 << 62;
pub const TAC_DYNAMIC_DUO_SELECT: u64 = 1 << 63;
pub const TAC_MON_TAIL_SLAM_ANY: u64 = TAC_MON_TAIL_SLAM | TAC_MON_TAIL_SLAM_BIG | TAC_MON_TAIL_SLAM_SPLIT;
pub const TAC_CRUS_ANY: u64 = TAC_CRUS_SANCTIFY
    | TAC_CRUS_HOLY_SMITE
    | TAC_CRUS_INDICTMENT
    | TAC_CRUS_REDEMPTION
    | TAC_CRUS_BLESSING
    | TAC_CRUS_INSPIRATION
    | TAC_CRUS_MERCY
    | TAC_CRUS_CLEANSE
    | TAC_CRUS_FLAGELLATE
    | TAC_ANCESTRAL_SUMMONS;

// ---- Alchemy Bomb & Flask Bitmask (`FlatActor::bomb_mask: u8`) ----
pub const BOMB_FIRE: u8 = 1 << 0;
pub const BOMB_DAZE: u8 = 1 << 1;
pub const BOMB_SMOKE: u8 = 1 << 2;
pub const BOMB_ACID: u8 = 1 << 3;
pub const BOMB_HOLY: u8 = 1 << 4;
pub const BOMB_SLING_RANGE: u8 = 1 << 5;
pub const BOMB_IN_BAG: u8 = 1 << 6;
pub const BOMB_GRAVE_CHILL: u8 = 1 << 7;
pub const BOMB_ANY_MASK: u8 = BOMB_FIRE | BOMB_DAZE | BOMB_SMOKE | BOMB_ACID | BOMB_HOLY | BOMB_GRAVE_CHILL;

// ---- Actor skill capability bitmasks (u64) ----
pub const SK_PRIMARY_MELEE: u64 = 1 << 0;
pub const SK_PRIMARY_RANGED: u64 = 1 << 1;
pub const SK_AIMED_SHOT: u64 = 1 << 2;
pub const SK_RELOAD: u64 = 1 << 3;
pub const SK_STUN: u64 = 1 << 4;         // knock_out / strike_down
pub const SK_DISARM: u64 = 1 << 5;       // whip disarm (5 AP, r=1..3)
pub const SK_THROW_NET: u64 = 1 << 6;    // throw_net (5 AP, r=1..2)
pub const SK_KNOCK_BACK: u64 = 1 << 7;   // knock_back / repel / shield_bash / pummel
pub const SK_HOOK: u64 = 1 << 8;         // billhook pull
pub const SK_SHIELDWALL: u64 = 1 << 9;
pub const SK_SPEARWALL: u64 = 1 << 10;
pub const SK_INDOMITABLE: u64 = 1 << 11;
pub const SK_ADRENALINE: u64 = 1 << 12;
pub const SK_ROTATION: u64 = 1 << 13;
pub const SK_RECOVER: u64 = 1 << 14;
pub const SK_TAKE_AIM: u64 = 1 << 15;
pub const SK_DECAPITATE: u64 = 1 << 16;
pub const SK_AOE_SWEEP: u64 = 1 << 17;   // shatter / swing / split / sweep
pub const SK_FLING_BACK: u64 = 1 << 18;
pub const SK_WEB: u64 = 1 << 19;
pub const SK_RAISE_UNDEAD: u64 = 1 << 20;
pub const SK_SUMMON_SKEL: u64 = 1 << 21;
pub const SK_SUMMON_ZOMBIE: u64 = 1 << 22;
pub const SK_CORPSE_EXP: u64 = 1 << 23;
pub const SK_SPIDER_BITE: u64 = 1 << 24;
pub const SK_HYENA_BITE: u64 = 1 << 25;
pub const SK_PALE_WEAKEN: u64 = 1 << 26;
pub const SK_POSSESS: u64 = 1 << 27;
pub const SK_CURSE_AGES: u64 = 1 << 28;
pub const SK_INFUSE: u64 = 1 << 29;
pub const SK_FLESH_REFORGE: u64 = 1 << 30;
pub const SK_UNLEASH_LICH: u64 = 1 << 31;
pub const SK_FOOTWORK: u64 = 1 << 32;
pub const SK_ARROW_KNEE: u64 = 1 << 33;
pub const SK_COVER_ALLY: u64 = 1 << 34;
pub const SK_RIPOSTE: u64 = 1 << 35;
pub const SK_SHIELD_BASH: u64 = 1 << 36;
pub const SK_SPLIT_SHIELD: u64 = 1 << 37;
pub const SK_POCKET_SAND: u64 = 1 << 38;
pub const SK_RALLY: u64 = 1 << 39;
pub const SK_BGP_RAISE: u64 = 1 << 40;
pub const SK_THROW_DIRT: u64 = 1 << 41;
pub const SK_REPEL: u64 = 1 << 42;
pub const SK_PUMMEL: u64 = 1 << 43;
pub const SK_PASSING_STEP: u64 = 1 << 44;
pub const SK_HOLD_STEADY: u64 = 1 << 45;
pub const SK_SHAMAN_ROOT: u64 = 1 << 46;
pub const SK_INSECTS: u64 = 1 << 47;
pub const SK_GOBLIN_WHIP: u64 = 1 << 48;
pub const SK_FIRE_HANDGONNE: u64 = 1 << 49;
pub const SK_FIRE_MORTAR: u64 = 1 << 50;
pub const SK_LOAD_MORTAR: u64 = 1 << 51;
pub const SK_PALE_CORPSE_SHOT: u64 = 1 << 52;
pub const SK_PALE_SOUL_STRIKE: u64 = 1 << 53;
pub const SK_PALE_SOUL_CHAIN: u64 = 1 << 54;
pub const SK_PALE_SOUL_BIND: u64 = 1 << 55;
pub const SK_PALE_NETHER_STEP: u64 = 1 << 56;
pub const SK_PALE_BANSHEE_WAIL: u64 = 1 << 57;
pub const SK_PALE_HORRIFIC_WAIL: u64 = 1 << 58;
pub const SK_PALE_GHOST_TOUCH: u64 = 1 << 59;
pub const SK_PUNCTURE: u64 = 1 << 60;
pub const SK_AOE_SPLIT: u64 = 1 << 61;       // split / rf_cleaving_split / split_axe / ignite_firelance
pub const SK_AOE_THRESH_REAP: u64 = 1 << 62; // thresh / round_swing / reap
pub const SK_JUGGERNAUT_CHARGE: u64 = 1 << 63; // rf_swordmaster_charge
pub const SK_MENTOR_MASK: u64 = SK_SUMMON_SKEL
    | SK_SUMMON_ZOMBIE
    | SK_RAISE_UNDEAD
    | SK_BGP_RAISE
    | SK_CORPSE_EXP
    | SK_CURSE_AGES
    | SK_PALE_WEAKEN
    | SK_INFUSE
    | SK_POSSESS
    | SK_FLESH_REFORGE
    | SK_PALE_SOUL_CHAIN
    | SK_PALE_SOUL_BIND;

// ---- Actor role / flag bitmasks (u32) ----
pub const FL_ALIVE: u32 = 1 << 0;
pub const FL_NON_COMBATANT: u32 = 1 << 1;
pub const FL_SUMMON: u32 = 1 << 2;
pub const FL_LICH: u32 = 1 << 3;
pub const FL_CHIEF: u32 = 1 << 4;
pub const FL_UNDEAD: u32 = 1 << 5;
pub const FL_SKELETON: u32 = 1 << 6;
pub const FL_BEAST: u32 = 1 << 7;
pub const FL_IS_2H: u32 = 1 << 8;
pub const FL_IS_RANGED: u32 = 1 << 9;
pub const FL_IS_BOW: u32 = 1 << 10;
pub const FL_IS_XBOW: u32 = 1 << 11;
pub const FL_IS_THROW: u32 = 1 << 12;
pub const FL_HAS_SHIELD: u32 = 1 << 13;
pub const FL_IS_LOADED: u32 = 1 << 14;
pub const FL_IMM_STUN: u32 = 1 << 15;
pub const FL_IMM_KB: u32 = 1 << 16;
pub const FL_IMM_ROOT: u32 = 1 << 17;
pub const FL_IMM_DISARM: u32 = 1 << 18;
pub const FL_IMM_BLEED: u32 = 1 << 19;
pub const FL_BAG_NET: u32 = 1 << 20;
pub const FL_BAG_WHIP: u32 = 1 << 21;
pub const FL_BAG_POLEARM: u32 = 1 << 22;
pub const FL_BAG_JAVELIN: u32 = 1 << 23;
pub const FL_BAG_1H_MELEE: u32 = 1 << 24;
pub const FL_HVT_CASTER: u32 = 1 << 25;   // Necromancer / Banshee / Ghost / Shaman / Priest
pub const FL_HVT_ELITE: u32 = 1 << 26;    // Champion / Fallen Hero / Executioner / Desert Devil / Unhold / Knight
pub const FL_IS_ZOMBIE: u32 = 1 << 27;
pub const FL_IS_ARMORED_UNHOLD: u32 = 1 << 28;
pub const FL_IS_GOBLIN: u32 = 1 << 29;
pub const FL_HAS_POLEARM_WEP: u32 = 1 << 30;
pub const FL_HAS_CLEAVER_WEP: u32 = 1 << 31;

// ---- Secondary Actor flags (flags2: u32) ----
pub const FL2_IMM_DAZE: u32 = 1 << 0;
pub const FL2_HAS_MACE_WEP: u32 = 1 << 1;
pub const FL2_HAS_HAMMER_WEP: u32 = 1 << 2;
pub const FL2_HAS_SWORD_WEP: u32 = 1 << 3;
pub const FL2_HAS_SPEAR_WEP: u32 = 1 << 4;
pub const FL2_HAS_FLAIL_WEP: u32 = 1 << 5;
pub const FL2_HAS_FIREARM: u32 = 1 << 6;
pub const FL2_HAS_DAGGER_WEP: u32 = 1 << 7;
pub const FL2_ZOMBIE_KNIGHT: u32 = 1 << 8;
pub const FL2_ZOMBIE_HERO: u32 = 1 << 9;
pub const FL2_HAS_SELF_RES: u32 = 1 << 10;
pub const FL2_SOUL_COLLECTIBLE: u32 = 1 << 11;
pub const FL2_SOULBOUND_CORPSE_SRC: u32 = 1 << 12;
pub const FL2_PALE_GHOST: u32 = 1 << 13;
pub const FL2_BAG_DAGGER: u32 = 1 << 14;
pub const FL2_BAG_THROW_AXE: u32 = 1 << 15;
pub const FL2_BAG_HANDGONNE: u32 = 1 << 16;
pub const FL2_HAS_OFFHAND_NET: u32 = 1 << 17;
pub const FL2_GAINED_DOUBLE_GRIP: u32 = 1 << 18;
pub const FL2_AOE_IS_REAP: u32 = 1 << 19;
pub const FL2_FENCING_SWORD: u32 = 1 << 20;
pub const FL2_HAS_UNLEASH_PET: u32 = 1 << 21;
pub const FL2_IS_ENEMY_GHOST: u32 = 1 << 22;
pub const FL2_IS_ORC_BERSERKER: u32 = 1 << 23;
pub const FL2_PUBLIC_VIS_ROUND: u32 = 1 << 24;
pub const FL2_HAS_CHARGE: u32 = 1 << 25;
pub const FL2_HAS_LINE_BREAKER: u32 = 1 << 26;
pub const FL2_HAS_WARCRY: u32 = 1 << 27;
pub const FL2_IS_PLAYER_AVATAR: u32 = 1 << 28;
pub const FL2_HAS_BANNER: u32 = 1 << 29;
pub const FL2_LIVE_SKILLS: u32 = 1 << 30;
pub const FL2_HAS_HORRIFIC_SCREAM: u32 = 1 << 31;

// ---- Gen 87/88 Protocol Version & Fixed-Size Zero-Heap SkillSlot ([SkillSlot; 16]) + BagWeaponSlot ([BagWeaponSlot; 2]) ----
pub const GEN87_PROTOCOL_VERSION: &str = "gen87.skillslot16_bag2_ebc3.v1";
pub const GEN88_PROTOCOL_VERSION: &str = "gen88.round6.v1";
pub const MAX_SKILL_SLOTS: usize = 24;
/// `perk.fast_adaption` has no limit of its own; more misses in a row than this do not happen.
pub const FA_MOST: i8 = 20;
pub const MAX_BAG_WEAPON_SLOTS: usize = 2;

// ---- Dynamic positional buff/terrain state bitflags (`FlatActor::pos_buff_state: u8`) ----
pub const POS_SWAMP_ROOT_BAKED: u8 = 1 << 0;
pub const POS_SWAMP_IMMUNE: u8 = 1 << 1;
pub const POS_LW_ROOT_BAKED: u8 = 1 << 2;
pub const POS_LW_ROOT_KNOWN: u8 = 1 << 3;

pub const GHOST_PHASE_SHIFT: u16 = 1 << 0;
pub const GHOST_ETHEREAL_VEIL: u16 = 1 << 1;
pub const GHOST_GHASTLY_EDGE: u16 = 1 << 2;
pub const GHOST_SOUL_FEAR: u16 = 1 << 3;
pub const GHOST_SOUL_REND: u16 = 1 << 4;
pub const GHOST_REFORM: u16 = 1 << 5;
pub const GHOST_GRIEF_ECHO: u16 = 1 << 6;
pub const GHOST_COLD_PIERCE: u16 = 1 << 7;
pub const GHOST_MIST_WARD: u16 = 1 << 8;
pub const GHOST_VOID_DUALITY: u16 = 1 << 9;
pub const GHOST_WAILING: u16 = 1 << 10;
pub const GHOST_PHYSICAL_RESIST: u16 = 1 << 11;

// Follower bonuses (`flwFlags`), one bit per follower-level threshold in `pale_follower_buffs_effect.nut`.
/// Banshee level >= 2: +5% melee direct damage for ghosts.
pub const FOLLOWER_BANSHEE: u16 = 1;
/// `charmed_by_uid` of the banshee follower's opening charm: no caster can end it by dying.
pub const CHARMED_BY_SONG: i16 = -2;
/// Embalmer level >= 4: zombies regain 4% max HP at turn start.
pub const FOLLOWER_EMBALMER: u16 = 2;
/// Wight Captain level >= 3: skeletons gain +2 melee/ranged defense per adjacent allied undead (max 3).
pub const FOLLOWER_WIGHT: u16 = 8;
/// Blood Steward level >= 3: +10 HP on each enemy kill for undead and soulbound.
pub const FOLLOWER_BLOOD: u16 = 16;
/// `IsImmuneToZoneOfControl` (Banshee level >= 3 for ghosts, or any other source).
pub const FOLLOWER_IGNORE_ZOC: u16 = 64;
/// Banshee level >= 4: ghosts deal +10% damage to targets below Steady morale.
pub const FOLLOWER_BANSHEE_DREAD: u16 = 128;

// ---- Corpse tile bitflags (u8) ----
pub const CORPSE_PRESENT: u8 = 1 << 0;
pub const CORPSE_GUARD: u8 = 1 << 1;
pub const CORPSE_PALE_SHOT: u8 = 1 << 2;
pub const CORPSE_SOULBIND: u8 = 1 << 3;
pub const CORPSE_SELF_RES: u8 = 1 << 4;
pub const CORPSE_HIGH_WEP: u8 = 1 << 5;
pub const CORPSE_OPPORTUNIST_USED: u8 = 1 << 6;
pub const CORPSE_SIDE1: u8 = 1 << 7;

// ---- Per-corpse live raise-plan metadata bitflags (`FlatBattleState::corpse_raise_meta`) ----
pub const CORPSE_RFLAG_UNRAISABLE: u8 = 1 << 0;
pub const CORPSE_RFLAG_SPAWN: u8 = 1 << 1;
pub const CORPSE_RFLAG_KNOWN: u8 = 1 << 2;
pub const CORPSE_RFLAG_PALE_SOUL: u8 = 1 << 3;
pub const CORPSE_RFLAG_SANCT_KNOWN: u8 = 1 << 4;
pub const CORPSE_RFLAG_SANCTIFIABLE: u8 = 1 << 5;
pub const CORPSE_RFLAG_NATIVE_KNOWN: u8 = 1 << 6;
pub const CORPSE_RFLAG_NATIVE_ALLOWED: u8 = 1 << 7;

#[inline]
pub fn can_raise_corpse(flags:u8, bgp:bool)->bool {
    if !bgp && flags & CORPSE_RFLAG_NATIVE_KNOWN != 0 {
        flags & CORPSE_RFLAG_NATIVE_ALLOWED != 0
    } else {
        flags & CORPSE_RFLAG_UNRAISABLE == 0
    }
}

// ---- Per-corpse spawn species kind (`FlatBattleState::corpse_spawn_kind`) ----
pub const CORPSE_SPAWN_DEFAULT: u8 = 0;
pub const CORPSE_SPAWN_WARDOG: u8 = 1;
pub const CORPSE_SPAWN_WARHOUND: u8 = 2;

// ---- Negative subtype sentinels for `kind == 24` (`mentor_summon`) so `target_uid` is NEVER a valid actor index ----
pub const SUMMON_SUB_SKELETON: i16 = -1;
pub const SUMMON_SUB_ZOMBIE: i16 = -2;
