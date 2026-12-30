local S = ::PaleSovereign;

// Soul Chain mechanics (2.0.0): targeted body infusion, mark-and-pin, devour stripping, twin-coffin link,
// and soul recall (the legacy 1.7.0 50% soul-jade refund on devour/oath was removed in aacce73).

// ---------------- Soul Infusion: Targeted 3-Stat Body Upgrade by Elite Species Group ----------------
// Fixed 3-stat groups across all 21 bindable elite species (indices 1..21):
//   Group A (HP / Stamina / MeleeDefense): heavy armor, Orc Warlord, Unhold, Lindwurm, Schrat, Flesh Golem, etc.
//   Group B (MeleeSkill / MeleeDefense / Initiative): Swordmaster, Knight, Vampire/Necrosavant, Honor Guard,
//            Templar (18), Witch Hunter Champion (20).
//   Group C (Bravery / Hitpoints / MeleeDefense): Priest, Alp/Nightmare, Mythic Beast, Cleric (19),
//            Davkul High Priest (21).
S.SoulBodyStats <- {
    A = ["Hitpoints", "Stamina", "MeleeDefense"],
    B = ["MeleeSkill", "MeleeDefense", "Initiative"],
    C = ["Bravery", "Hitpoints", "MeleeDefense"]
};
// Tail-appended indices 18..21: 18 Templar (B), 19 Cleric (C), 20 Witch Hunter Champ (B), 21 Davkul High Priest (C).
S.SoulBodyGroup <- [
    "A", "B", "A", "B", "A", "A", "C", "A", "A", "A", "A", "A", "C", "B", "B", "B", "B", "C", "B", "C", "B", "C",
    "C", "C", "A", "B", "A", "B", "C", "B", "B", "B", "C", "A", "B", "B"
];
S.soulBodyKeys <- function( _species )
{
    local group = _species > 0 && _species < this.SoulBodyGroup.len() ? this.SoulBodyGroup[_species] : "A";
    return this.SoulBodyStats[group];
};
S.soulBodyGain <- function()
{
    return (this.isAscended() && this.oath() == this.Oath.Champion ? 4 : 3) + (this.get("SoulChampionKill") != 0 ? 1 : 0);
};
S.soulBodyText <- function()
{
    local names = "";
    foreach (i, key in this.soulBodyKeys(this.get("SoulSpecies")))
        names += (i == 0 ? "" : "、") + this.AttributeNames[key];
    return names + " 各 +" + this.soulBodyGain() + (this.get("SoulChampionKill") != 0 ? "（勇士亲手斩杀，+1）" : "");
};

// Legacy hook kept empty: soul-jade refund on devour/oath is disabled in 2.0.0.
S.soulJadeText <- @() "";

local resolveSoulChain = S.resolveSoul;
S.resolveSoul = function( _choice )
{
    if (_choice == "body")
    {
        if (!this.canUseSoul())
            return false;
        local pet = this.mainPet();
        local gain = this.soulBodyGain();
        foreach (key in this.soulBodyKeys(this.get("SoulSpecies")))
            pet.m.Attributes[key] += gain;
        this.removeMaterial("chain");
        this.set("SoulInfusions", this.get("SoulInfusions") + 1);
        this.set("PendingSoul", 0);
        this.set("SoulChampionKill", 0);
        pet.updateCompanion();
        return true;
    }
    local ok = resolveSoulChain.call(this, _choice);
    if (ok)
        this.set("SoulChampionKill", 0);
    return ok;
};

// ---------------- 标记牵制；勇士亲手斩杀被标记者 ----------------
local markSoulChain = S.markSoul;
S.markSoul = function( _target )
{
    local ok = markSoulChain.call(this, _target);
    if (ok && !_target.getSkills().hasSkill("effects.pale_chain_hold"))
    {
        _target.getSkills().add(::new(this.SkillDir + "effects/pale_chain_hold_effect"));
        if (_target.getMoraleState()==::Const.MoraleState.Fleeing) _target.setMoraleState(::Const.MoraleState.Breaking);
    }
    return ok;
};

S.Mod.hook("scripts/entity/tactical/actor",function(q)
{
    q.setMoraleState = @(__original) function(state)
    {
        if (state==::Const.MoraleState.Fleeing && this.getSkills().hasSkill("effects.pale_chain_hold"))
            state=::Const.MoraleState.Breaking;
        return __original(state);
    };
});

S.KillHooks.push(function( _killer, _victim )
{
    local mark = this.Battle == null ? null : this.Battle.Mark;
    if (mark != null && mark.Target == _victim.getID() && _killer != null && !::MSU.isNull(_killer) && this.isChampionActor(_killer))
        mark.ChampionKill <- true;
});

local saveSoulChain = S.saveSoul;
S.saveSoul = function( _mark )
{
    saveSoulChain.call(this, _mark);
    this.set("SoulChampionKill", "ChampionKill" in _mark && _mark.ChampionKill ? 1 : 0);
};

// ---------------- 剥离吞魂 ----------------
S.petSouls <- function( _pet )
{
    local ret = [];
    for (local species = 1; species < this.Souls.len(); ++species)
        if (this.petGet(_pet, "Species." + species) != 0)
            ret.push(species);
    return ret;
};

S.StripSoulCost <- 500;

S.stripSoulPanel <- function( _event, _screen )
{
    local pet = this.mainPet(), souls = pet == null ? [] : this.petSouls(pet).filter(@(_, i) i != 4);
    this.craftPage(_screen, "剥离勇士吞下的 1 条魂质，返还 1 次吞魂次数。", souls.len() == 0 ? "勇士身上没有可剥离的魂质。" : "");
    foreach (species in souls)
    {
        local index = species, soul = this.Souls[species];
        this.craftRow(_screen, { verb = "剥离", name = soul.Name, icon = soul.Icon + ".png", sub = "吞魂特质", kind = "吞魂特质", traits = [{ name = "剥离后失去", desc = this.stripBBCodeSimple(soul.Desc), bad = true }], cost = this.craftCost(0, this.StripSoulCost) }, function()
        {
            if (S.petGet(pet, "Species." + index) == 0 || ::World.Assets.getMoney() < S.StripSoulCost)
                return null;
            ::World.Assets.addMoney(-S.StripSoulCost);
            S.petSet(pet, "Species." + index, 0);
            S.petSet(pet, "Devours", ::Math.max(0, S.petGet(pet, "Devours") - 1));
            pet.updateCompanion();
            return "黄铜锁链从勇士的胸腔里拖出一缕挣扎的残魂，在火光里散成了灰。\n\n（" + pet.m.Name + " 失去【" + soul.Name + "】，吞魂 " + S.petGet(pet, "Devours") + " / " + S.devourCap(pet) + "）";
        });
    }
};

// ---------------- 双生魂链 ----------------
S.twinPet <- function()
{
    local id = this.get("TwinID");
    if (id == 0)
        return null;
    local reserve = this.reservePet();
    return reserve != null && reserve.m.PaleID == id ? reserve : null;
};

S.twinPanel <- function( _event, _screen )
{
    local pet = this.mainPet(), reserve = this.reservePet(), twin = this.twinPet(), mode = this.get("TwinMode"), ready = pet != null && reserve != null;
    this.craftPage(_screen, "首次锚定 2 根缚魂锁链，之后切换效果或改换候补 1 条。" + (twin != null ? "当前锚定：" + twin.m.Name + "（" + (mode == 1 ? "借魂" : "替战") + "）。" : ""),
        ready ? "" : "先把勇士的棺椁装进导师的饰品栏，再登记 1 口候补棺椁。");
    if (!ready)
        return;
    foreach (choice in [1, 2])
    {
        local value = choice, active = twin != null && mode == choice, cost = twin == null && this.get("TwinID") == 0 ? 2 : 1;
        this.craftRow(_screen, { verb = "锚定", name = value == 1 ? "借魂" : "替战", icon = value == 1 ? "skills/pale_soul_bind.png" : "skills/pale_summon_skeleton.png", sub = "候补 · " + reserve.m.Name, kind = "双生魂链 · 候补 " + reserve.m.Name, cost = [this.craftChain(cost)],
            traits = [{ name = "", desc = value == 1 ? "勇士额外获得候补棺椁的第 1 个吞魂特质，这一条单独计算，吞魂上限照旧。" : "勇士阵亡后，候补棺椁立刻挂上导师的饰品栏，导师可当场放出它接战，每场 1 次。", bad = false }],
            state = active ? "使用中" : "", off = active ? "正在使用这种锚定" : "" }, function()
            {
                if (S.countItems("misc.pale_chain") < cost)
                    return null;
                for (local i = 0; i < cost; ++i)
                    S.removeMaterial("chain");
                S.set("TwinID", S.petID(reserve));
                S.set("TwinMode", value);
                return "锁链在两口棺椁的铜箍之间绕了三圈。\n\n（" + reserve.m.Name + " 锚定为" + (value == 1 ? "借魂" : "替战") + "）";
            });
    }
};

// 借魂：放出勇士时加上候补的第 1 个吞魂特质（不写进存档）
local applyJadePetChain = S.applyJadePet;
S.applyJadePet = function( _pet, _entity )
{
    applyJadePetChain.call(this, _pet, _entity);
    if (this.get("TwinMode") != 1 || !::MSU.isEqual(this.mainPet(), _pet))
        return;
    local twin = this.twinPet();
    if (twin == null)
        return;
    foreach (species in this.petSouls(twin))
    {
        if (this.petGet(_pet, "Species." + species) != 0)
            continue;
        local trait = ::new(this.SkillDir + "effects/pale_pet_trait");
        trait.configure(species);
        _entity.getSkills().add(trait);
        break;
    }
};

// 替战：勇士阵亡后把候补棺椁挂到导师身上
local releaseItemChain = ::BGP.NecroPet.releaseItem;
::BGP.NecroPet.releaseItem = function( _e )
{
    local wasMain = false;
    try
    {
        local item = _e.m.Item;
        if (typeof item == "instance")
            item = item.get();
        wasMain = S.isActive() && S.Battle != null && item != null && item == S.mainPet();
    }
    catch (e)
    {
        wasMain = false;
    }
    releaseItemChain(_e);
    if (!wasMain || S.get("TwinMode") != 2 || ("TwinUsed" in S.Battle && S.Battle.TwinUsed))
        return;
    local twin = S.twinPet();
    local chief = S.chief();
    if (twin == null || chief == null || !chief.isAlive() || !chief.isPlacedOnMap())
        return;
    local items = chief.getItems();
    if (items.getItemAtSlot(::Const.ItemSlot.Accessory) != null)
        return;
    ::World.Assets.getStash().remove(twin);
    if (!items.equip(twin))
    {
        ::World.Assets.getStash().add(twin);
        return;
    }
    local unleash = chief.getSkills().getSkillByID("actives.unleash_companion");
    if (unleash != null)
    {
        unleash.m.IsUsed = false;
        unleash.m.IsHidden = false;
    }
    chief.getSkills().update();
    S.Battle.TwinUsed <- true;
    S.set("ReservePetID", 0);
    S.set("TwinID", 0);
    S.set("TwinMode", 0);
    ::Tactical.EventLog.log("双生魂链一紧，" + twin.m.Name + " 的棺椁落到了导师手边。");
};

// ---------------- 锁魂召返 ----------------
S.RecallCost <- { Chain = 1, Reserve = 4 };
S.RecallFields <- ["Name", "Title", "Background", "Kind", "Level", "XP", "Stats", "Traits", "Talents", "Flags", "Kills", "Soulbound", "ExtraPerks", "ChampionRacial", "LegacyScript", "PerkTree", "LearnedPerks", "PerkPoints", "PerkPointsSpent", "FallenSoul", "DeathTicket", "FallenStage", "FallenTier", "FallenID"];
S.RecallStatKeys <- ["Hitpoints", "Stamina", "Bravery", "Initiative", "MeleeSkill", "RangedSkill", "MeleeDefense", "RangedDefense", "ActionPoints"];
S.RecallFlagKeys <- ["PaleUndeadKind", "PaleGhost", "PaleMiddleBranch", "PaleRetainedPerks", "PaleHeadVariant", "PaleBodyVariant", "PaleDetailVariant", "PaleLeader", "PaleLimitBreak", "PaleGraftCount", "PaleStripCount", "PaleSoulbound", "PaleLegacy", "PaleLegacyScript", "PaleCaptiveChampion", "HSC_DuelVictor", "PaleGilded", "PaleGemEyes", "PaleWash", "PaleFormerLiving", "PaleFormerCraft", "PaleFallenSoul", "PaleFallenStage", "PaleFormerGraverobber", "PaleLoreOrigin", "PaleLoreLivingOrigin", "PaleLoreBranch", "PaleLoreForm", "PaleLoreCamp", "PaleLoreVer", "PaleTitleTrait", "PaleAPv2", "PaleAPv3", "mpt_veteran_points"];

S.canRecall <- function( _bro )
{
    // A former human uses the conversion queue exclusively, even after promotion.
    if (this.isReturnedComrade(_bro) || !this.isUndead(_bro) || _bro.getSkills().hasSkill("trait.pale_soul_scar"))
        return false;
    return this.isSoulbound(_bro) || this.getUndeadTier(_bro) >= 2;
};

S.snapshotBro <- function( _bro )
{
    local b = _bro.getBaseProperties();
    local stats = [];
    foreach (key in this.RecallStatKeys)
        stats.push(b[key]);
    local traits = [];
    // Snapshot pure Trait skills only so background/special/status skills are excluded.
    foreach (trait in this.pureTraits(_bro, true))
    {
        if (trait.isGarbage() || ("PaleShared" in trait.m))
            continue;
        try { traits.push(::IO.scriptFilenameByHash(trait.ClassNameHash)); } catch (e) {}
    }
    local flags = [];
    local savedKeys=clone this.RecallFlagKeys;
    savedKeys.extend(["PaleEvt.StatPts","PaleEvt.LastGrowDay","PaleEvt.Keys"]);
    if (_bro.getFlags().has("PaleEvt.Keys"))
        foreach (k in ::split(_bro.getFlags().get("PaleEvt.Keys")," ")) savedKeys.push("PaleEvt."+k);
    foreach (key in savedKeys)
        if (_bro.getFlags().has(key))
            flags.push(key + "=" + _bro.getFlags().get(key));
    local kills = 0;
    try { kills = _bro.getLifetimeStats().Kills; } catch (e) { kills = 0; }
    local background = "";
    try { background = this.scriptBase(::IO.scriptFilenameByHash(_bro.getBackground().ClassNameHash)); } catch (e) { background = ""; }
    local basePerks = ::Math.min(_bro.getLevel(), ::Const.XP.MaxLevelWithPerkpoints) - 1;
    local totalPerks = _bro.m.PerkPoints + _bro.m.PerkPointsSpent;
    local extraPerks = ::Math.max(0, totalPerks - basePerks);
    local legacyScript = "";
    if (_bro.getFlags().has("PaleLegacyScript"))
    {
        local v = _bro.getFlags().get("PaleLegacyScript");
        if (typeof v == "string")
            legacyScript = v;
    }
    if (legacyScript == "" && this.isSoulbound(_bro))
    {
        local tree = null;
        try { tree = _bro.getPerkTree(); } catch (e) { tree = null; }
        foreach (skill in _bro.getSkills().m.Skills)
        {
            if (skill.isGarbage() || !skill.isType(::Const.SkillType.Perk) || !::MSU.isNull(skill.getItem()))
                continue;
            local id = skill.getID();
            if (id.find("perk.pale_") == 0 || id == this.VisageID || (tree != null && tree.hasPerk(id)))
                continue;
            try { legacyScript = ::IO.scriptFilenameByHash(skill.ClassNameHash); break; } catch (e) {}
        }
    }
    local perkTreeStr = "";
    try
    {
        local tree = _bro.getPerkTree();
        if (tree != null)
        {
            local groupIDs = [];
            try
            {
                if ("m" in tree && "PerkGroupIDs" in tree.m && tree.m.PerkGroupIDs != null)
                    foreach (pgID in tree.m.PerkGroupIDs)
                        if (pgID != "" && groupIDs.find(pgID) == null)
                            groupIDs.push(pgID);
            }
            catch (eG0) {}
            try
            {
                foreach (pgID in tree.getPerkGroups())
                    if (pgID != "" && groupIDs.find(pgID) == null)
                        groupIDs.push(pgID);
            }
            catch (eG1) {}
            local groupStr = this.joinList(groupIDs, ",");
            local tpl = tree.toTemplate();
            local rowStrs = [];
            foreach (row in tpl)
                rowStrs.push(this.joinList(row, ","));
            perkTreeStr = groupStr + "#" + this.joinList(rowStrs, "|");
        }
    }
    catch (eTree) { perkTreeStr = ""; }
    local learnedPerks = [];
    try
    {
        foreach (skill in _bro.getSkills().m.Skills)
        {
            if (skill == null || skill.isGarbage() || !skill.isType(::Const.SkillType.Perk) || !::MSU.isNull(skill.getItem()))
                continue;
            if (("PaleTierSkill" in skill.m) && skill.m.PaleTierSkill)
                continue;
            local script = "";
            try { script = ::IO.scriptFilenameByHash(skill.ClassNameHash); } catch (eSc) { script = ""; }
            if (script == "")
                continue;
            local refFlag = "1";
            try { refFlag = skill.m.IsRefundable ? "1" : "0"; } catch (eRef) { refFlag = "1"; }
            learnedPerks.push(script + ":" + refFlag);
        }
    }
    catch (eLP) {}
    return {
        Name = _bro.getName(), Title = _bro.getTitle(), Background = background,
        Kind = _bro.getFlags().has("PaleUndeadKind") ? _bro.getFlags().get("PaleUndeadKind") : "skeleton",
        Level = _bro.getLevel(), XP = _bro.getXP(), Stats = this.joinList(stats), Traits = this.joinList(traits, ";"),
        Talents = this.joinList(_bro.getTalents()), Flags = this.joinList(flags, ";"), Kills = kills,
        Soulbound = this.isSoulbound(_bro) ? "1" : "", ExtraPerks = extraPerks,
        ChampionRacial = _bro.getSkills().hasSkill("racial.champion") ? "1" : "",
        LegacyScript = legacyScript,
        PerkTree = perkTreeStr,
        LearnedPerks = this.joinList(learnedPerks, ";"),
        PerkPoints = "" + _bro.m.PerkPoints,
        PerkPointsSpent = "" + _bro.m.PerkPointsSpent
    };
};

S.joinList <- function( _list, _sep = "," )
{
    local text = "";
    foreach (i, value in _list)
        text += (i == 0 ? "" : _sep) + value;
    return text;
};

S.splitList <- function( _text, _sep = "," )
{
    return typeof _text == "string" && _text != "" ? split(_text, _sep) : [];
};

S.pendingList <- function( _prefix )
{
    local flags = ::World.Flags;
    local count = flags.getAsInt("Pale." + _prefix + ".Count");
    local list = [];
    for (local i = 0; i < count; ++i)
    {
        local rec = {};
        foreach (field in this.RecallFields)
        {
            local value = flags.get("Pale." + _prefix + "." + i + "." + field);
            rec[field] <- value == null || typeof value == "bool" ? "" : value;
        }
        list.push(rec);
    }
    return list;
};

S.savePendingList <- function( _prefix, _list )
{
    local flags = ::World.Flags;
    local old = flags.getAsInt("Pale." + _prefix + ".Count");
    for (local i = 0; i < old; ++i)
        foreach (field in this.RecallFields)
            flags.remove("Pale." + _prefix + "." + i + "." + field);
    foreach (i, rec in _list)
        foreach (field in this.RecallFields)
            flags.set("Pale." + _prefix + "." + i + "." + field, field in rec ? rec[field] : "");
    flags.set("Pale." + _prefix + ".Count", _list.len());
};

// 按快照重建一名常驻亡灵；装备已在战场上丢失
S.rebuildUndead <- function( _rec, _roster = null )
{
    local background = typeof _rec.Background == "string" && _rec.Background != "" ? _rec.Background : this.UndeadKinds[this.undeadKindOf(_rec.Kind)].Background;
    local bro = this.spawnBrother(background, null, -1, false, _roster, true);
    local flags = bro.getFlags();
    flags.set("PalePermanentUndead", true);
    flags.set("undead", true);
    foreach (entry in this.splitList(_rec.Flags, ";"))
    {
        local at = entry.find("=");
        if (at == null)
            continue;
        local key = entry.slice(0, at);
        local value = entry.slice(at + 1);
        local number = null;
        try { number = value.tointeger(); } catch (e) { number = null; }
        flags.set(key, number != null && (number + "") == value ? number : value);
    }
    local skills = bro.getSkills();
    // Clear pure Trait skills only so the rebuilt undead keeps its background intact.
    foreach (trait in this.pureTraits(bro, true))
        if (trait.getID() != "trait.player_character")
            skills.removeByID(trait.getID());
    skills.collectGarbage();
    foreach (script in this.splitList(_rec.Traits, ";"))
    {
        try
        {
            local trait = ::new(script);
            if (!skills.hasSkill(trait.getID()))
                skills.add(trait);
        }
        catch (e)
        {
        }
    }
    local props = bro.getBaseProperties();
    foreach (i, value in this.splitList(_rec.Stats))
        if (i < this.RecallStatKeys.len())
            props[this.RecallStatKeys[i]] = value.tointeger();
    local talents = this.splitList(_rec.Talents);
    if (talents.len() > 0)
    {
        local own = bro.getTalents();
        own.resize(::Const.Attributes.COUNT, 0);
        foreach (i, value in talents)
            if (i < own.len())
                own[i] = value.tointeger();
    }
    if (!this.hasAnyTalent(bro))
        try { bro.fillTalentValues(); } catch (e) {}
    local level = 1;
    try { level = typeof _rec.Level == "integer" ? _rec.Level : _rec.Level.tointeger(); } catch (e) { level = 1; }
    bro.m.Level = ::Math.max(1, level);
    try { bro.m.XP = typeof _rec.XP == "integer" ? _rec.XP : _rec.XP.tointeger(); } catch (e) { bro.m.XP = ::Const.LevelXP[bro.m.Level - 1]; }
    bro.m.LevelUps = 0;
    bro.m.LevelUpsSpent = 0;
    local extraPerks = 0;
    if ("ExtraPerks" in _rec)
        try { extraPerks = typeof _rec.ExtraPerks == "integer" ? _rec.ExtraPerks : (_rec.ExtraPerks == "" ? 0 : _rec.ExtraPerks.tointeger()); } catch (e) { extraPerks = 0; }
    bro.m.PerkPoints = ::Math.min(bro.m.Level, ::Const.XP.MaxLevelWithPerkpoints) - 1 + ::Math.max(0, extraPerks);
    bro.m.PerkPointsSpent = 0;
    bro.m.Attributes = [];
    bro.fillAttributeLevelUpValues(::Const.XP.MaxLevelWithPerkpoints - 1);
    local bg = bro.getBackground();
    local savedTreeStr = ("PerkTree" in _rec && typeof _rec.PerkTree == "string") ? _rec.PerkTree : "";
    local restoredTree = false;
    if (savedTreeStr != "")
    {
        try
        {
            local sep = savedTreeStr.find("#");
            local groupPart = sep != null ? savedTreeStr.slice(0, sep) : "";
            local rowsPart = sep != null ? savedTreeStr.slice(sep + 1) : savedTreeStr;
            local tree = ::new(::DynamicPerks.Class.PerkTree);
            tree.setActor(bro);
            bro.m.PerkTree = tree;
            if (rowsPart != "")
            {
                local rowStrs = [];
                local cursor = 0;
                while (cursor <= rowsPart.len())
                {
                    local bar = rowsPart.find("|", cursor);
                    rowStrs.push(bar != null ? rowsPart.slice(cursor, bar) : rowsPart.slice(cursor));
                    if (bar == null)
                        break;
                    cursor = bar + 1;
                }
                if ("m" in tree && "Tree" in tree.m)
                    while (tree.m.Tree.len() < rowStrs.len())
                        tree.m.Tree.push([]);
                foreach (rowIdx, rowStr in rowStrs)
                {
                    foreach (perkID in this.splitList(rowStr, ","))
                    {
                        if (perkID != "" && !tree.hasPerk(perkID) && ::Const.Perks.findById(perkID) != null)
                            tree.addPerk(perkID, rowIdx + 1, true);
                    }
                }
            }
            foreach (pgID in this.splitList(groupPart, ","))
            {
                if (pgID != "" && ::DynamicPerks.PerkGroups.findById(pgID) != null && !tree.hasPerkGroup(pgID))
                {
                    if ("m" in tree && "PerkGroupIDs" in tree.m)
                    {
                        if (tree.m.PerkGroupIDs.find(pgID) == null)
                            tree.m.PerkGroupIDs.push(pgID);
                    }
                    else
                    {
                        tree.addPerkGroup(pgID);
                    }
                }
            }
            restoredTree = tree.getTree().len() > 0;
        }
        catch (eRestTree)
        {
            restoredTree = false;
        }
    }
    if (!restoredTree)
    {
        local alreadyRolled = flags.has("PaleHorsemanshipRolled");
        if (alreadyRolled)
            flags.set("PaleHorsemanshipSuppressRoll", true);
        try
        {
            local tree = bg.createPerkTreeBlueprint();
            tree.setActor(bro);
            bro.m.PerkTree = tree;
            tree.build();
        }
        catch (eFallbackTree)
        {
            if (alreadyRolled)
                flags.remove("PaleHorsemanshipSuppressRoll");
            throw eFallbackTree;
        }
        if (alreadyRolled)
            flags.remove("PaleHorsemanshipSuppressRoll");
    }
    bro.resetPerkTier();
    local hasSavedPerkMeta = ("LearnedPerks" in _rec && typeof _rec.LearnedPerks == "string" && _rec.LearnedPerks != "")
        || ("PerkPoints" in _rec && ((typeof _rec.PerkPoints == "string" && _rec.PerkPoints != "") || typeof _rec.PerkPoints == "integer"));
    if (hasSavedPerkMeta)
    {
        local savedLP = ("LearnedPerks" in _rec && typeof _rec.LearnedPerks == "string") ? _rec.LearnedPerks : "";
        foreach (entry in this.splitList(savedLP, ";"))
        {
            local colon = entry.find(":");
            local scriptPath = colon != null ? entry.slice(0, colon) : entry;
            local refStr = colon != null ? entry.slice(colon + 1) : "1";
            if (scriptPath == "")
                continue;
            try
            {
                local pSkill = ::new(scriptPath);
                if (!skills.hasSkill(pSkill.getID()))
                {
                    try { pSkill.m.IsRefundable = (refStr != "0"); } catch (eR) {}
                    skills.add(pSkill);
                }
            }
            catch (eAddP) {}
        }
        try
        {
            if ("PerkPoints" in _rec && _rec.PerkPoints != "")
                bro.m.PerkPoints = typeof _rec.PerkPoints == "integer" ? _rec.PerkPoints : _rec.PerkPoints.tointeger();
            if ("PerkPointsSpent" in _rec && _rec.PerkPointsSpent != "")
                bro.m.PerkPointsSpent = typeof _rec.PerkPointsSpent == "integer" ? _rec.PerkPointsSpent : _rec.PerkPointsSpent.tointeger();
        }
        catch (ePP) {}
        bro.resetPerkTier();
    }
    if (flags.has("PaleCaptiveChampion"))
    {
        if ("ensureCaptiveChampion" in this)
            this.ensureCaptiveChampion(bro);
    }
    else if ("ChampionRacial" in _rec && (_rec.ChampionRacial == "1" || _rec.ChampionRacial == 1))
    {
        if (!skills.hasSkill("racial.champion"))
            try { skills.add(::new("scripts/skills/racial/champion_racial")); } catch (e) {}
    }
    local legacy = "LegacyScript" in _rec && typeof _rec.LegacyScript == "string" ? _rec.LegacyScript : "";
    if (legacy == "" && flags.has("PaleLegacyScript") && typeof flags.get("PaleLegacyScript") == "string")
        legacy = flags.get("PaleLegacyScript");
    if (legacy != "")
    {
        try
        {
            local perk = ::new(legacy);
            if (!skills.hasSkill(perk.getID()))
            {
                perk.m.IsRefundable = false;
                skills.add(perk);
            }
        }
        catch (e) {}
    }
    try { bro.getLifetimeStats().Kills = typeof _rec.Kills == "integer" ? _rec.Kills : _rec.Kills.tointeger(); } catch (e) {}
    bro.setName(_rec.Name);
    bro.setTitle(_rec.Title);
    bro.m.MoraleState = ::Const.MoraleState.Ignore;
    this.rebuildUndeadDescription(bg);
    this.restoreTierSkills(bro);
    this.applyUndeadLook(bro);
    skills.update();
    if ("markFollowerHPApplied" in this)
        this.markFollowerHPApplied(bro);
    if (_roster == null) ::World.Assets.updateFormation(true);
    return bro;
};

// Record tactical death snapshots for Soul Recall (and delegate living-brother fallen tracking to S.onLivingDeath).
S.Mod.hook("scripts/entity/tactical/player", function(q)
{
    q.onDeath = @(__original) function( _killer, _skill, _tile, _fatality )
    {
        // The engine also calls onDeath for survivors at one HP.
        if (S.Battle != null && S.isActive() && _fatality != ::Const.FatalityType.Unconscious && !this.isGuest())
        {
            try
            {
                if (S.canRecall(this) && _fatality != ::Const.FatalityType.Smashed)
                {
                    if (!("FallenUndead" in S.Battle))
                        S.Battle.FallenUndead <- [];
                    S.Battle.FallenUndead.push(S.snapshotBro(this));
                }
                S.onLivingDeath(this, _fatality);
            }
            catch (e)
            {
                ::logError("[PaleSovereign] death snapshot: " + e);
            }
        }
        return __original(_killer, _skill, _tile, _fatality);
    };
});

// Default no-op stub; overridden at load time by living_bond.nut to populate Battle.FallenLiving.
S.onLivingDeath <- function( _bro, _fatality ) {};

S.VictoryHooks.push(function()
{
    if (!("FallenUndead" in this.Battle) || this.Battle.FallenUndead.len() == 0)
        return;
    this.savePendingList("Recall", this.Battle.FallenUndead);
    this.set("RecallNotice", 1);
});

// 残魂快照里的锁魂者类别；普通常驻亡灵返回空串
S.recallClass <- function( _rec )
{
    foreach (entry in this.splitList(_rec.Flags, ";"))
        if (entry.find("PaleSoulbound=") == 0)
            return entry.slice(14);
    return "";
};

S.recallPanel <- function( _event, _screen )
{
    local list = this.pendingList("Recall"), cost = [this.craftChain(this.RecallCost.Chain)];
    cost.extend(this.craftCost(this.RecallCost.Reserve));
    this.craftPage(_screen, "把阵亡亡灵的魂火拘回来，下一场战斗开始前有效。", list.len() == 0 ? "没有可以召返的残魂。" : "");
    foreach (i, rec in list)
    {
        local index = i, entry = rec, cls = this.recallClass(rec), need = [{ text = "名册空位", short = "名册已满", ok = ::World.getPlayerRoster().getSize() < ::World.Assets.getBrothersMax() }];
        if (cls != "")
            need.push(this.soulboundSeat(cls));
        this.craftRow(_screen, { verb = "召返", name = entry.Name, icon = "skills/pale_chain.png", sub = entry.Level + " 级", kind = "残魂 · " + entry.Level + " 级", cost = cost, need = need,
            traits = [{ name = "归队", desc = "生命值 10%，保留全部成长，装备遗失", bad = false }, { name = "裂魂印记", desc = "每名亡灵一生只能召返 1 次", bad = true }] }, function()
        {
            local pending = S.pendingList("Recall");
            if (index >= pending.len() || S.countItems("misc.pale_chain") < S.RecallCost.Chain || S.get("Reserve") < S.RecallCost.Reserve
                || ::World.getPlayerRoster().getSize() >= ::World.Assets.getBrothersMax())
                return "缚魂锁链或防腐尸骸不够，或者名册已满。";
            if (S.soulboundFull(cls))
                return "队伍里已有 1 名同类锁魂者，导师飞升前每类限 1 名。未消耗锁链与防腐尸骸。";
            S.removeMaterial("chain");
            S.changeReserve(-S.RecallCost.Reserve);
            local rec = pending.remove(index);
            S.savePendingList("Recall", pending);
            local bro = S.rebuildUndead(rec);
            bro.getSkills().add(::new("scripts/skills/traits/pale_undead_soul_scar_trait"));
            bro.getSkills().update();
            bro.setHitpointsPct(0.1);
            return "锁链收紧，那缕魂火被硬生生拖回一副新拼的骨架里。" + bro.getName() + " 晃了晃，重新站进队列。\n\n（" + bro.getName() + " 回到名册，生命值 10%，获得【裂魂印记】）";
        });
    }
    if (list.len() > 0)
        this.option(_screen, "放走这些残魂", function() { S.savePendingList("Recall", []); return "你松开锁链，那几缕魂火在夜风里散尽了。"; });
};

// 新一场战斗开始时，上一场没召返的残魂散去
local beginBattleChain = S.beginBattle;
S.beginBattle = function( _night )
{
    beginBattleChain.call(this, _night);
    if (::World.Flags.getAsInt("Pale.Recall.Count") > 0)
        this.savePendingList("Recall", []);
    this.set("RecallNotice", 0);
};

S.addPage("x_strip_soul", "剥离吞魂", "chain_strip_soul", @(_event, _screen) S.stripSoulPanel(_event, _screen));
S.addPage("x_twin", "双生魂链", "chain_twin", @(_event, _screen) S.twinPanel(_event, _screen));
S.addPage("x_recall", "锁魂召返", "chain_recall", @(_event, _screen) S.recallPanel(_event, _screen));

local campPanelChain = S.campPanel;
S.campPanel = function( _event, _screen )
{
    local pending = ::World.Flags.getAsInt("Pale.Recall.Count");
    if (pending > 0)
        this.option(_screen, "锁魂召返（" + pending + "）", @() "@x_recall");
    if (this.oath() == this.Oath.Champion)
    {
        local pet = this.mainPet();
        if (pet != null && this.petGet(pet, "Devours") > 0)
            this.option(_screen, "剥离吞魂 · " + this.StripSoulCost + " 克朗", @() "@x_strip_soul");
        if (pet != null && this.reservePet() != null)
            this.option(_screen, "双生魂链", @() "@x_twin");
    }
    return campPanelChain.call(this, _event, _screen);
};

local worldEventChain = S.worldEvent;
S.worldEvent = function()
{
    if (this.get("RecallNotice") != 0 && this.chief() != null && ::World.State.m.LastEnteredTown == null)
    {
        if (::World.Flags.getAsInt("Pale.Recall.Count") == 0)
            this.set("RecallNotice", 0);
        else if (this.openEvent("x_recall"))
        {
            this.set("RecallNotice", 0);
            return;
        }
    }
    return worldEventChain.call(this);
};

// ---------------- Enemy Bindable Soul Elite Indicator ----------------
// At the start of each round on the Champion path, tag eligible bindable enemies (including mid-battle reinforcements)
// with `effects.pale_soul_elite` and log a one-time tactical reminder.
S.inheritPreview <- function( _actor )
{
    local parts = [];
    local pet = this.mainPet();
    local hasChamp = pet != null && this.petGet(pet, "ChampionRacial") != 0;
    if (_actor.getSkills().hasSkill("racial.champion") && !hasChamp)
        parts.push("冠军加成");
    local weapon = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
    if (weapon != null && weapon.isItemType(::Const.Items.ItemType.Named))
        parts.push("名器【" + weapon.getName() + "】");
    local text = "";
    foreach (i, part in parts)
        text += (i == 0 ? "" : "、") + part;
    return text;
};

S.hintSoulElite <- function( _actor )
{
    if (this.Battle == null || !this.isActive() || this.oath() == this.Oath.None || !_actor.isPlacedOnMap()
        || _actor.getSkills().hasSkill("effects.pale_soul_elite") || _actor.getSkills().hasSkill("effects.pale_bound_soul"))
        return;
    local chief = this.chief();
    if (chief == null || _actor.isAlliedWith(chief) || this.chainClass(_actor)==null)
        return;
    _actor.getSkills().add(::new(this.SkillDir + "effects/pale_soul_elite_effect"));
    ::Tactical.EventLog.log("[color=#bcad8c]可缚之魂：[/color]" + ::Const.UI.getColorizedEntityName(_actor)
        + (this.canMarkWithoutLowHP(_actor)
            ? "，导师可直接对其使用「缚魂锁链」。"
            : "，生命值不高于 " + this.markThreshold() + "% 时，导师可对其使用「缚魂锁链」。"));
};

S.Mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.onRoundStart = @(__original) function()
    {
        __original();
        try { S.hintSoulElite(this); } catch (e) { ::logError("[PaleSovereign] soul elite hint: " + e); }
    };
});

local markSoulHint = S.markSoul;
S.markSoul = function( _target )
{
    local ok = markSoulHint.call(this, _target);
    if (ok)
        _target.getSkills().removeByID("effects.pale_soul_elite");
    return ok;
};
