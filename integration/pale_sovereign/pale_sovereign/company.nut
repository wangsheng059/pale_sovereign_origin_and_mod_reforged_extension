local S = ::PaleSovereign;

S.isActive <- function()
{
    if (!("Assets" in ::World) || ::World.Assets == null)
        return false;
    local origin = ::World.Assets.getOrigin();
    // MSU probes world serialization with a placeholder origin during startup.
    local kind = typeof origin;
    return (kind == "table" || kind == "instance") && origin.getID() == this.ID;
};

// 1.7.0 两条路线名册都是 24 人；部署：未立誓 / 冠军 9 人，天灾 13 人，完成「禁忌的初窥」14 人，飞升 16 人
S.applyRosterLimits <- function()
{
    if (!("Assets" in ::World) || ::World.Assets == null)
        return;
    local scourge = false;
    try { scourge = this.oath() == this.Oath.Scourge; } catch (e) { scourge = false; }
    ::World.Assets.m.BrothersMax = scourge ? this.ScourgeRosterLimit : this.RosterLimit;
    local ascended = false;
    try { ascended = this.get("Ascended") == 1; } catch (e) { ascended = false; }
    ::World.Assets.m.BrothersMaxInCombat = !scourge ? this.CombatLimit : ascended ? 16 : this.ambitionDone("forbidden_glimpse") ? 14 : this.ScourgeCombatLimit;
};

S.get <- function( _key )
{
    return ::World.Flags.getAsInt("Pale." + _key);
};

S.set <- function( _key, _value )
{
    ::World.Flags.set("Pale." + _key, _value);
};

S.oath <- function()
{
    return this.get("Oath");
};

S.isChief <- function( _actor )
{
    return _actor != null && _actor.getFlags().has("PaleChief");
};

S.nameChief <- function( _chief )
{
    _chief.setName(this.ChiefName);
    _chief.setTitle("");
};

S.chief <- function()
{
    foreach (bro in ::World.getPlayerRoster().getAll())
        if (this.isChief(bro))
            return bro;
    return null;
};

S.perkRoute <- function( _id )
{
    if (::BGP.Necro.ChampionPerks.find(_id) != null)
        return this.Oath.Champion;
    if (::BGP.Necro.ScourgePerks.find(_id) != null)
        return this.Oath.Scourge;
    return this.Oath.None;
};

S.isUndead <- function( _bro )
{
    return _bro.getFlags().has("PalePermanentUndead");
};

// Return pure Trait skills only, excluding backgrounds, special skills, racials, perks, injuries, and status effects.
S.pureTraits <- function( _bro, _includeHidden = false )
{
    return _bro.getSkills().query(::Const.SkillType.Trait, _includeHidden).filter(@(_, s)
        s.getType() == ::Const.SkillType.Trait
        && !s.isType(::Const.SkillType.Background)
        && !s.isType(::Const.SkillType.Special));
};

S.humans <- function()
{
    return ::World.getPlayerRoster().getAll().filter(@(_, bro) !bro.getFlags().has("undead"));
};

S.undead <- function()
{
    return ::World.getPlayerRoster().getAll().filter(@(_, bro) ::PaleSovereign.isUndead(bro));
};

S.permanentUndeadLimit <- function()
{
    // 1.7.0 两条路线都不限制常驻亡灵数量，只受名册上限约束
    return null;
};

S.reserveLimit <- function()
{
    return this.ReserveLimit + (this.get("Ascended") == 1 && this.oath() != this.Oath.None ? 40 : 0)
        + (this.ambitionDone("laden_cart") ? 25 : 0) + (this.ambitionDone("avenge_sanctum") ? 30 : 0)
        + this.castleReserveBonus() + this.conquestReserveBonus();
};

S.changeReserve <- function( _delta )
{
    if ("FH" in this && "inContest" in this.FH && this.FH.inContest()) return false;
    local before = this.get("Reserve");
    if (before + _delta < 0)
        return false;
    if (_delta < 0) this.set("Reserve", before + _delta);
    else if (_delta > 0)
    {
        local limit = this.reserveLimit();
        if (before < limit) this.set("Reserve", ::Math.min(limit, before + _delta));
    }
    return true;
};

// Safely grow stash capacity from the larger of getCapacity() and items.len() so a mismatched
// capacity value from external mods or deserialization can never truncate existing items.
S.growStash <- function( _delta )
{
    local stash = ::World.Assets.getStash();
    if (stash == null || _delta <= 0)
        return false;
    local current = ::Math.max(stash.getCapacity(), stash.getItems().len());
    stash.resize(current + _delta);
    return true;
};

// 1.7.0 其他模块追加的每日处理（world_state 每天第一次结算时调用）
S.DailyHooks <- [];

S.isGhost <- @(_bro) false;
S.isGhostFamily <- @(_bro) false;
S.isSkeletonFamily <- @(_bro) false;
S.isZombieFamily <- @(_bro) false;
S.isRangedSkeleton <- @(_bro) false;
S.isBloodSoulbound <- @(_bro) false;
S.followerRank <- @(_key) 0;
S.followerLevel <- @(_key) 0;
S.followerAwardXP <- @(_key, _amount) null;
S.followerBloodHealXP <- @() null;
S.castleReserveBonus <- @() 0;
S.conquestReserveBonus <- @() 0;
S.castleWorldTick <- @() null;
S.castleHere <- @() null;
S.findPaleTown <- @() null;
S.conquestMode <- @(_town) 0;
S.conquestSpec <- @(_town) { Governed = false, Undead = false, Tax = false, Capital = false, Label = "", Mode = 0 };
S.conquestDay <- @() null;
S.conquestWorldTick <- @() null;
S.castleDefenseLoot <- @(_properties, _count) false;
S.CastlePage <- null;
S.castleDaily <- function()
{
    this.repairUndead();
};
S.followerVictory <- @() null;
S.followerWorldTick <- @() null;
S.followerOnKill <- @(_killer) null;
S.followerChampionKill <- @(_killer) null;
S.followerAssets <- @(_key, _rank) null;
S.followerMovementMult <- @(_key) 1.0;
S.isAmbushSafe <- @() false;
S.isWaryHumanParty <- @(_party) false;
S.followerLoot <- @(_loot) null;

S.repairUndead <- function( _free = false )
{
    local injured = this.undead().filter(@(_, bro) bro.getHitpoints() < bro.getHitpointsMax());
    if (injured.len() == 0)
        return;
    // Prioritize most severely injured permanent undead when preserved corpse reserve is partially insufficient.
    injured.sort(@(a, b) a.getHitpointsPct() <=> b.getHitpointsPct());
    // Base 30% (35% after Ranks of the Dead); Embalmer Lv 3 adds +10% on top.
    local ratio = (this.ambitionDone("ranks_of_dead") ? 0.35 : 0.30) + (this.followerLevel("embalmer") >= 3 ? 0.10 : 0.0);
    local tailorChance = ("tailorFreeRepairChance" in this) ? this.tailorFreeRepairChance() : 0;
    foreach (bro in injured)
    {
        local waived = _free || (tailorChance > 0 && ::Math.rand(1, 100) <= tailorChance);
        if (!waived && !this.changeReserve(-1))
            break;
        local bonus = bro.getSkills().hasSkill("trait.pale_embalmed") ? 0.10 : 0.0;
        bro.setHitpoints(::Math.minf(bro.getHitpointsMax(), bro.getHitpoints() + bro.getHitpointsMax() * (ratio + bonus)));
    }
};

S.spawnBrother <- function( _background, _gear, _position = -1, _traits = true, _roster = null, _suppressHorsemanshipRoll = false )
{
    local bro = (_roster != null ? _roster : ::World.getPlayerRoster()).create("scripts/entity/tactical/player");
    // Suppress pg_special_pale_horsemanship rolling during throwaway setStartValuesEx trees when caller rebuilds PerkTree after setting undead/soulbound flags.
    if (_suppressHorsemanshipRoll)
        bro.getFlags().set("PaleHorsemanshipSuppressRoll", true);
    try
    {
        bro.setStartValuesEx([_background], _traits);
    }
    catch (e)
    {
        if (_suppressHorsemanshipRoll)
            bro.getFlags().remove("PaleHorsemanshipSuppressRoll");
        throw e;
    }
    if (_suppressHorsemanshipRoll)
        bro.getFlags().remove("PaleHorsemanshipSuppressRoll");
    if (bro.getTalents().len() == 0)
        bro.getTalents().resize(::Const.Attributes.COUNT, 0);
    bro.m.HireTime = ::Time.getVirtualTimeF();
    if (_position != -1)
        bro.setPlaceInFormation(_position);
    if (_gear != null)
    {
        local items = bro.getItems();
        foreach (item in items.getAllItems())
            items.unequip(item);
        foreach (path in _gear)
            items.equip(::new(this.ItemDir + path));
    }
    bro.getSkills().update();
    bro.setHitpointsPct(1.0);
    return bro;
};

S.countItems <- function( _id )
{
    return ::World.Assets.getStash().getItems().filter(@(_, item) item != null && item.getID() == _id).len();
};

S.addMaterials <- function( _name, _count )
{
    local stash = ::World.Assets.getStash();
    local empty = stash.getItems().filter(@(_, item) item == null).len();
    if (empty < _count)
        return false;
    for (local i = 0; i < _count; ++i)
        stash.add(::new(this.ItemDir + "misc/pale_" + _name + "_item"));
    return true;
};

S.removeMaterial <- function( _name )
{
    local stash = ::World.Assets.getStash();
    foreach (item in stash.getItems())
    {
        if (item == null || item.getID() != "misc.pale_" + _name)
            continue;
        stash.remove(item);
        return true;
    }
    return false;
};

S.equippedStaff <- function( _bro )
{
    local weapon = _bro.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
    return weapon != null && weapon.getID().find("weapon.pale_staff") == 0 ? weapon : null;
};

S.findStaff <- function()
{
    local chief = this.chief();
    if (chief == null)
        return null;
    local staff = this.equippedStaff(chief);
    if (staff != null && staff.getID() == "weapon.pale_staff")
        return staff;
    foreach (item in chief.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
        if (item != null && item.getID() == "weapon.pale_staff")
            return item;
    foreach (item in ::World.Assets.getStash().getItems())
        if (item != null && item.getID() == "weapon.pale_staff")
            return item;
    return null;
};

S.canEvolve <- function()
{
    local chief = this.chief();
    if (chief == null || this.get("Evolved") != 0)
        return false;
    local ready = this.oath() == this.Oath.Champion
        ? chief.getSkills().hasSkill("perk.bgp_necro_infusion")
        : this.oath() == this.Oath.Scourge && chief.getSkills().hasSkill("perk.bgp_necro_curse_of_ages");
    return ready && this.findStaff() != null;
};

S.evolveStaff <- function()
{
    if (!this.canEvolve())
        return false;
    local staff = this.findStaff();
    local chief = this.chief();
    local items = chief.getItems();
    local upgraded = ::new(this.ItemDir + "weapons/pale_staff_" + (this.oath() == this.Oath.Champion ? "champion" : "scourge"));
    local conditionRatio = staff.getCondition() / staff.getConditionMax();
    if (this.equippedStaff(chief) == staff)
    {
        items.unequip(staff);
        if (!items.equip(upgraded))
        {
            items.equip(staff);
            return false;
        }
    }
    else if (staff.getCurrentSlotType() == ::Const.ItemSlot.Bag && items.getAllItemsAtSlot(::Const.ItemSlot.Bag).find(staff) != null)
    {
        items.removeFromBag(staff);
        if (!items.addToBag(upgraded))
        {
            items.addToBag(staff);
            return false;
        }
    }
    else
    {
        local stash = ::World.Assets.getStash();
        stash.remove(staff);
        stash.add(upgraded);
    }
    upgraded.setCondition(upgraded.getConditionMax() * conditionRatio);
    this.set("Evolved", 1);
    chief.getSkills().update();
    return true;
};

S.isRejected <- function( _id )
{
    return [
        "background.adventurous_noble", "background.disowned_noble", "background.bastard",
        "background.paladin", "background.oathtaker", "background.bgp_old_oathtaker",
        "background.monk", "background.priest", "background.witchhunter",
        "background.swordmaster", "background.rf_renowned_swordmaster",
        "background.hedge_knight", "background.bgp_commander", "background.bgp_necromancer",
        "background.pale_necromancer", "background.pale_skeleton", "background.pale_zombie"
    ].find(_id) != null;
};
