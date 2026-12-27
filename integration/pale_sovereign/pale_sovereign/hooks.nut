local S = ::PaleSovereign;
local mod = S.Mod;

::BGP.hookExclusive(S.ChiefScript, ["pg.bgp_necro_champion", "pg.bgp_necro_scourge"]);

foreach (id in ::BGP.Necro.ChampionPerks)
{
    local perk = ::Const.Perks.findById(id);
    local original = perk.verifyPrerequisites;
    perk.verifyPrerequisites = function( _bro, _tooltip )
    {
        if (::PaleSovereign.isChief(_bro) && ::PaleSovereign.oath() == ::PaleSovereign.Oath.Scourge)
        {
            _tooltip.push({ id = 3, type = "hint", icon = "ui/icons/icon_locked.png", text = "誓约已定：本战役已立下亡灵天灾誓约。" });
            return false;
        }
        return original(_bro, _tooltip);
    };
}
foreach (id in ::BGP.Necro.ScourgePerks)
{
    local perk = ::Const.Perks.findById(id);
    local original = perk.verifyPrerequisites;
    perk.verifyPrerequisites = function( _bro, _tooltip )
    {
        if (::PaleSovereign.isChief(_bro) && ::PaleSovereign.oath() == ::PaleSovereign.Oath.Champion)
        {
            _tooltip.push({ id = 3, type = "hint", icon = "ui/icons/icon_locked.png", text = "誓约已定：本战役已立下亡灵勇士誓约。" });
            return false;
        }
        return original(_bro, _tooltip);
    };
}

local oldCanRaiseAll = ::BGP.Necro.canRaiseAll;
::BGP.Necro.canRaiseAll = function( _actor )
{
    return S.isChief(_actor) || oldCanRaiseAll(_actor);
};

// Enable temporary combat injuries for permanent undead using Reforged's undead exclusion lists.
S.ensureUndeadInjurySupport <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return;
    local bg = null;
    try { bg = _actor.getBackground(); } catch (e) { bg = null; }
    if (!this.isUndead(_actor) && (bg == null || !::isKindOf(bg, "pale_undead_background")))
        return;
    // Unrooted Ghosts are ethereal and strictly immune to temporary injuries.
    if (this.isGhost(_actor))
    {
        try
        {
            local b = _actor.getBaseProperties();
            b.IsAffectedByInjuries = false;
            b.IsAffectedByFreshInjuries = false;
            local skills = _actor.getSkills();
            if (skills.hasSkill("special.rf_undead_injury_receiver"))
                skills.removeByID("special.rf_undead_injury_receiver");
        }
        catch (e) {}
        return;
    }
    try
    {
        local b = _actor.getBaseProperties();
        b.IsAffectedByInjuries = true;
        b.IsAffectedByFreshInjuries = true;
        local skills = _actor.getSkills();
        local receiver = skills.getSkillByID("special.rf_undead_injury_receiver");
        if (receiver == null)
        {
            receiver = ::new("scripts/skills/special/rf_undead_injury_receiver");
            skills.add(receiver);
        }
        receiver.m.ThresholdToReceiveInjuryMult = 1.0;

        if ("ExcludedInjuries" in ::Const.Injury && "RF_Undead" in ::Const.Injury.ExcludedInjuries)
        {
            local isSkel = _actor.getFlags().has("skeleton");
            if (!isSkel && bg != null)
            {
                try { isSkel = bg.m.PaleSkeleton == true; } catch (e) {}
            }
            local listId = isSkel ? ::Const.Injury.ExcludedInjuries.RF_Skeleton : ::Const.Injury.ExcludedInjuries.RF_Undead;
            foreach (inj in ::Const.Injury.ExcludedInjuries.get(listId))
            {
                if (_actor.m.ExcludedInjuries.find(inj) == null)
                    _actor.m.ExcludedInjuries.push(inj);
            }
        }
    }
    catch (e)
    {
        ::logError("[PaleSovereign] ensureUndeadInjurySupport: " + e);
    }
};

local oldEquip = ::BGP.NecroPet.canEquip;
::BGP.NecroPet.canEquip = function( _actor, _item )
{
    return oldEquip(_actor, _item);
};


local oldScale = ::BGP.NecroPet.applyScaling;
::BGP.NecroPet.applyScaling = function( _entity )
{
    local item = _entity.m.Item;
    if (typeof item == "instance" && !::MSU.isNull(item))
        item = item.get();
    // 旧存档的尸妖王先补属性，再由原逻辑写进实体
    if (S.isActive() && S.isCoffin(item))
        S.upgradeLich(item);
    oldScale(_entity);
    if (!S.isActive() || !S.isCoffin(item))
        return;
    // Barrow Guard & Lich King consume fatigue normally instead of inheriting vanilla skeleton FatigueEffectMult = 0.0.
    local petClass = "";
    try { petClass = _entity.ClassName; } catch (e) {}
    if (petClass == "bgp_pet_skeleton_light" || petClass == "bgp_pet_skeleton_medium" || S.isLich(item))
    {
        local bp = _entity.m.BaseProperties;
        bp.FatigueEffectMult = 1.0;
        if (bp.FatigueRecoveryRate < 15)
            bp.FatigueRecoveryRate = 15;
        if (bp.MovementFatigueCostMult <= 0.0)
            bp.MovementFatigueCostMult = 1.0;
        if (bp.FatigueReceivedPerHitMult <= 0.0)
            bp.FatigueReceivedPerHitMult = 1.0;
        _entity.getSkills().update();
    }
    local chief = S.chief();
    if (chief == null || !::MSU.isEqual(S.mainPet(), item))
        return;
    S.petID(item);
    if (S.isTameEliteScript(::BGP.NecroPet.TypeDefs[item.getType()].Pet))
        S.petSet(item, "Elite", 1);
    ::BGP.Champion.promotePet(_entity, chief);
    ::BGP.Necro.copySocket(chief, _entity);
    ::BGP.Necro.markMinion(chief, _entity);
    S.applyPetProgress(item, _entity);
    if (S.petGet(item, "Gilded") != 0 && "gildArmor" in S)
        S.gildArmor(_entity);
    S.addBattleBoons(_entity);
    if (S.ambitionDone("immortal_guard") && !_entity.getSkills().hasSkill("effects.pale_guard_shield"))
        _entity.getSkills().add(::new(S.SkillDir + "effects/pale_guard_shield"));
    if (S.isLich(item))
        S.applyLichSkills(_entity, chief);
};

local oldFly = ::BGP.Necro.isFlySwarmMinion;
::BGP.Necro.isFlySwarmMinion = function( _actor )
{
    if (S.Battle != null && S.isUndead(_actor))
    {
        local chief = S.chief();
        return chief != null && chief.isAlive() && chief.getSkills().hasSkill(::BGP.Necro.FlySwarmPerk);
    }
    return oldFly(_actor);
};

local oldRaise = ::BGP.Necro.raise;
::BGP.Necro.raise = function( _actor, _tile )
{
    local entity = oldRaise(_actor, _tile);
    if (entity != null && S.Battle != null)
    {
        entity.getFlags().set("PaleRaised", true);
        if (_actor != null && _actor.isPlayerControlled())
            S.addBattleBoons(entity);
        if (S.isAscended() && S.oath() == S.Oath.Scourge && _actor != null && _actor.isPlayerControlled()
            && !entity.getSkills().hasSkill("effects.pale_dominion"))
            entity.getSkills().add(::new(S.SkillDir + "effects/pale_dominion_effect"));
        if ("refreshScourgeFormation" in S)
            S.refreshScourgeFormation();
    }
    return entity;
};

mod.hook("scripts/ui/global/data_helper", function(q)
{
    q.convertAssetsInformationToUIData = @(__original) function()
    {
        local data = __original();
        if (data != null)
        {
            data.PaleCampVisible <- S.isActive();
            data.PaleMountsVisible <- S.mountsButtonVisible();
        }
        return data;
    };

    q.convertEntityToUIData = @(__original) function( _entity, _activeEntity )
    {
        local data = __original(_entity, _activeEntity);
        if (data != null && S.isChief(_entity) && S.isActive())
            data.PaleOath <- S.oath();
        return data;
    };
});

mod.hook("scripts/ui/screens/character/character_screen", function(q)
{
    q.onDismissCharacter = @(__original) function( _data )
    {
        local bro = ::Tactical.getEntityByID(_data[0]);
        if (S.isActive() && S.isChief(bro))
            return null;
        return __original(_data);
    };
});

mod.hook("scripts/entity/tactical/player", function(q)
{
    q.unlockPerk = @(__original) function( _id )
    {
        if (!S.isActive() || !S.isChief(this))
            return __original(_id);
        local route = S.perkRoute(_id);
        if (route == S.Oath.None)
            return __original(_id);
        if (S.oath() != S.Oath.None && S.oath() != route)
            return false;
        if (this.hasPerk(_id))
            return true;
        if (this.getPerkPoints() == 0 || !this.isPerkUnlockable(_id))
            return false;
        local ok = __original(_id);
        if (ok && S.oath() == S.Oath.None)
        {
            S.set("Oath", route);
            S.applyRosterLimits();
            S.set("OathNotice", 1);
            if ("syncAllScourgeUndeadEffects" in S)
                S.syncAllScourgeUndeadEffects();
            if ("syncAllFollowerBuffs" in S)
                S.syncAllFollowerBuffs(false);
        }
        return ok;
    };

    q.isReallyKilled = @(__original) function( _fatality )
    {
        return S.isChief(this) || __original(_fatality);
    };

    q.getDailyCost = @(__original) function()
    {
        return S.isUndead(this) ? 0 : __original();
    };

    q.getDailyFood = @(__original) function()
    {
        return S.isUndead(this) ? 0 : "isGoblinBrother" in S && S.isGoblinBrother(this) ? 2 : __original();
    };

    q.setHitpoints = @(__original) function( _hp )
    {
        if (S.BlockWorldHealing && S.isUndead(this) && _hp > this.getHitpoints())
            return;
        __original(_hp);
    };

    q.recoverMood = @(__original) function()
    {
        if (!S.isUndead(this))
            return __original();
    };

    q.improveMood = @(__original) function( _value = 1.0, _reason = "" )
    {
        if (!S.isUndead(this))
            return __original(_value, _reason);
    };

    q.worsenMood = @(__original) function( _value = 1.0, _reason = "" )
    {
        if (!S.isUndead(this))
            return __original(_value, _reason);
    };

    q.setMoraleState = @(__original) function( _state )
    {
        if (!S.isUndead(this))
            return __original(_state);
        this.m.MoraleState = ::Const.MoraleState.Ignore;
    };

    q.onSerialize = @(__original) function( ... )
    {
        if (S.isActive() && (S.isUndead(this) || S.isSoulbound(this)))
            this.getFlags().set("PaleSavedHP", this.getHitpoints());
        local args = [this];
        args.extend(vargv);
        return __original.acall(args);
    };

    q.onDeserialize = @(__original) function( ... )
    {
        local args = [this];
        args.extend(vargv);
        __original.acall(args);
        if (S.isChief(this) && this.getTitle() == "亡者之主")
            S.nameChief(this);
        if (S.isUndead(this))
        {
            this.m.MoraleState = ::Const.MoraleState.Ignore;
            if (S.isHeadlessRider(this))
                this.getFlags().set("PaleHeadless", true);
            S.restoreTierSkills(this);
            S.applyUndeadLook(this);
            S.ensureUndeadInjurySupport(this);
        }
    };

    q.onUpdateInjuryLayer = @(__original) function()
    {
        if (!::BGP.NecroPet.IsLoading && S.isUndead(this))
            S.applyUndeadLook(this);
        else
            __original();
    };
});

S.PartyFigure <- "figure_necromancer_01";
S.applyPartyLook <- function()
{
    if (!this.isActive() || !("State" in ::World) || ::World.State == null)
        return;
    local player = ::World.State.getPlayer();
    if (player == null || ::MSU.isNull(player))
        return;
    try
    {
        local body = player.getSprite("body");
        body.setBrush(this.PartyFigure);
        body.setHorizontalFlipping(true);
    }
    catch (e) { ::logWarning("[PaleSovereign] party look: " + e); }
};

S.BlockWorldHealing <- false;
mod.hook("scripts/states/world/asset_manager", function(q)
{
    q.updateLook = @(__original) function( ... )
    {
        local args = [this];
        args.extend(vargv);
        local ret = __original.acall(args);
        S.applyPartyLook();
        return ret;
    };

    q.update = @(__original) function( _state )
    {
        if (!S.isActive())
            return __original(_state);
        local dayBefore = this.m.LastDayPaid;
        S.BlockWorldHealing = true;
        local recovery = this.m.HitpointsPerHourMult;
        if (S.followerLevel("blood_steward") >= 1)
            this.m.HitpointsPerHourMult *= 1.50;
        try { __original(_state); }
        catch (e)
        {
            this.m.HitpointsPerHourMult = recovery;
            S.BlockWorldHealing = false;
            throw e;
        }
        this.m.HitpointsPerHourMult = recovery;
        S.BlockWorldHealing = false;
        // Track daily rollover directly via World.getTime().Days so zero-wage all-undead rosters never miss daily repair.
        local today = ::World.getTime().Days;
        local hours = ::World.getTime().Hours;
        local lastDaily = S.get("LastDailyDay");
        if (lastDaily == 0)
        {
            lastDaily = this.m.LastDayPaid > 0 ? this.m.LastDayPaid : today;
            S.set("LastDailyDay", lastDaily);
        }
        local dailyDue = (this.m.LastDayPaid != dayBefore && today > lastDaily)
            || (today > lastDaily && hours > 8 && this.m.IsConsumingAssets);
        if (dailyDue)
        {
            S.set("LastDailyDay", today);
            S.castleDaily();
            S.conquestDay();
            foreach (hook in S.DailyHooks)
            {
                try { hook.call(S); } catch (e) { ::logError("[PaleSovereign] daily hook: " + e); }
            }
            if (S.get("StenchUntil") > S.worldHours())
                foreach (bro in S.humans())
                    S.undeadMood(bro, 0.35, "受不了缝合台的气味");
        }

        local now = ::World.getTime().Days + ::World.getTime().Hours / 24.0;
        foreach (key in ["RitualUntil", "WhispersUntil", "RefineWeakUntil"])
        {
            local ends = ::World.Flags.getAsFloat("Pale." + key);
            if (ends > 0 && now >= ends)
            {
                S.set(key, 0);
                local chief = S.chief();
                if (chief != null)
                    chief.getSkills().update();
            }
        }
    };
});

mod.hook("scripts/entity/world/player_party", function(q)
{
    q.getVisionRadius = @(__original) function()
    {
        local radius = __original();
        if (!S.isActive() || ::World.getTime().IsDaytime)
            return radius;
        radius *= S.followerLevel("banshee") >= 2 ? 1.5 : 1.0;
        local mult = ::World.getGlobalVisibilityMult();
        return mult > 0 && mult < 1.0 ? radius * ((1.0 + mult) * 0.5) / mult : radius;
    };
});

mod.hook("scripts/items/item_container", function(q)
{
    q.equip = @(__original) function( _item )
    {
        local tame = S.TameStash;
        if (tame != null && _item != null && tame.Item == null && this.m.Actor != null && !::MSU.isNull(this.m.Actor)
            && this.m.Actor.getID() == tame.Actor.getID() && ("getType" in _item) && ("setType" in _item)
            && this.getItemAtSlot(::Const.ItemSlot.Accessory) != null && ::World.Assets.getStash().hasEmptySlot())
        {
            ::World.Assets.getStash().add(_item);
            tame.Item = _item;
            return true;
        }
        if (!::BGP.NecroPet.IsLoading && _item != null && this.m.Actor != null && !::MSU.isNull(this.m.Actor))
        {
            local actor = this.m.Actor;
            if (S.isGhost(actor))
            {
                local slot = _item.getSlotType();
                if (slot == ::Const.ItemSlot.Body || slot == ::Const.ItemSlot.Head || slot == ::Const.ItemSlot.Offhand)
                    return false;
            }
            if (S.isHeadlessRider(actor) && _item.getSlotType() == ::Const.ItemSlot.Head)
                return false;
            if (_item.getID().find("weapon.pale_staff") == 0)
            {
                local background = actor.getSkills().getSkillByID(S.Chief);
                if (background == null)
                    return false;
            }
        }
        return __original(_item);
    };

    q.addToBag = @(__original) function( ... )
    {
        local item = vargv.len() > 0 ? vargv[0] : null;
        if (!::BGP.NecroPet.IsLoading && item != null && this.m.Actor != null && !::MSU.isNull(this.m.Actor))
        {
            if (item.getID().find("weapon.pale_staff") == 0 && this.m.Actor.getSkills().getSkillByID(S.Chief) == null)
                return false;
        }
        local args = [this];
        args.extend(vargv);
        return __original.acall(args);
    };
});

// Annotate Reforged Geist Tear tooltip with Champion-route Ghost promotion usage.
mod.hook("scripts/items/loot/rf_geist_tear_item", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (S.isActive() && ret != null)
            ret.push({ id = 68, type = "text", icon = "ui/icons/special.png", text = "勇士路线：可用于常驻「无根幽魂」升阶（每次消耗 1 颗）。" });
        return ret;
    };
});

// Reforged "Naked" (赤身裸体) penalty must not apply to undead units (ghosts, permanent undead, soulbound, minions).
mod.hook("scripts/skills/special/rf_naked", function(q)
{
    q.isEnabled = @(__original) function()
    {
        if (this.getContainer() != null)
        {
            local actor = this.getContainer().getActor();
            if (actor != null && !::MSU.isNull(actor)
                && (actor.getFlags().has("undead") || S.isUndead(actor) || S.isGhost(actor)))
                return false;
        }
        return __original();
    };
});

mod.hook("scripts/ui/screens/world/modules/world_town_screen/town_shop_dialog_module", function(q)
{
    q.onSwapItem = @(__original) function( _data )
    {
        if (_data[1] == "world-town-screen-shop-dialog-module.stash" && _data[3] != null && _data[3] != _data[1])
        {
            local entry = ::World.Assets.getStash().getItemAtIndex(_data[0]);
            local item = entry != null && typeof entry == "table" && !("m" in entry) && "item" in entry ? entry.item : entry;
            if (item != null && item.getID().find("weapon.pale_staff") == 0)
                return { Result = 1 };
        }
        return __original(_data);
    };
});

mod.hook("scripts/ui/screens/world/modules/topbar/world_screen_topbar_options_module", function(q)
{
    q.onPaleMountsButtonPressed <- function()
    {
        return S.mountsButtonVisible() && S.openEvent("x_mounts_prep", true);
    };

    q.onPaleCampButtonPressed <- function()
    {
        if (!S.isActive() || S.chief() == null)
            return false;
        S.clearStaleBattle();
        if (S.Battle != null)
            return false;
        if (S.openEvent("camp", true))
        {
            S.PendingCampUntil = 0;
            return true;
        }
        if (S.canQueueManualCamp())
        {
            S.PendingCampUntil = ::Time.getRealTimeF() + 1.5;
            return true;
        }
        return false;
    };
});

mod.hook("scripts/states/world_state", function(q)
{
    local nextRewardCheck = 0.0;
    q.onUpdate = @(__original) function()
    {
        __original();
        if (!S.isActive())
        {
            // Other origins have no mentor world tick. Only deliver shared encounter rewards.
            local now = ::Time.getRealTimeF();
            if (now < nextRewardCheck) return;
            nextRewardCheck = now + 1.0;
            if (this.getPlayer() == null || ::MSU.isNull(this.getPlayer()) || this.m.CombatProperties != null) return;
            local stash = ::World.Assets.getStash();
            if (stash != null && stash.hasEmptySlot()) S.deliverRewardItems(stash, S.sharedRewardPaths());
            return;
        }
        if (this.getPlayer() != null && !::MSU.isNull(this.getPlayer()))
        {
            S.clearStaleBattle();
            if (S.Battle == null)
            {
                S.tryOpenPendingCamp();
                S.worldEvent();
            }
        }
    };

    q.getLocalCombatProperties = @(__original) function( _pos, _ignoreNoEnemies = false )
    {
        local properties = __original(_pos, _ignoreNoEnemies);
        if (properties != null && S.isActive())
            properties.PaleNight <- !::World.getTime().IsDaytime;
        return properties;
    };

    q.onCombatFinished = @(__original) function()
    {
        local result = __original();
        if (S.isActive())
        {
            try
            {
                S.registerVictorySite();
            }
            catch (e)
            {
                ::logError("[PaleSovereign] onCombatFinished registerVictorySite failed: " + e);
            }
            if (S.get("FightingPet") != 0 && S.mainPet() == null)
                S.set("LostChampion", 1);
            S.set("FightingPet", 0);
            S.Battle = null;
        }
        return result;
    };

    q.onDeserialize = @(__original) function( ... )
    {
        local args = [this];
        args.extend(vargv);
        local ret = __original.acall(args);
        S.applyPartyLook();
        if (S.isActive())
        {
            S.applyRosterLimits();
            S.refreshUndeadLore();
            if ("repairSoulboundRoster" in S)
                S.repairSoulboundRoster();
            if ("ensureUndeadPerkGroups" in S)
                S.ensureUndeadPerkGroups();
            if ("ensureUndeadBaseAP" in S)
                S.ensureUndeadBaseAP();
            if ("syncAllScourgeUndeadEffects" in S)
                S.syncAllScourgeUndeadEffects();
            if ("syncAllFollowerBuffs" in S)
                S.syncAllFollowerBuffs(true);
        }
        return ret;
    };

    q.loadCampaign = @(__original) function( _file )
    {
        S.Battle = null;
        S.NextWorldCheck = 0;
        S.PendingCampUntil = 0;
        S.CastlePage = null;
        local result = __original(_file);
        if (this.m.WorldScreen != null)
            this.m.WorldScreen.updateAssetsInformation();
        return result;
    };
});

mod.hook("scripts/states/tactical_state", function(q)
{
    q.setStrategicProperties = @(__original) function( _properties )
    {
        local ret = __original(_properties);
        if (S.isActive() && _properties != null)
        {
            S.beginBattle("PaleNight" in _properties ? _properties.PaleNight : !::World.getTime().IsDaytime);
            S.Battle.SiegeFight = ["Stronghold", "ConquestSiege", "ConquestAssault"].find(_properties.CombatID) != null;
            local pet = S.mainPet();
            S.set("FightingPet", pet == null ? 0 : S.petID(pet));
        }
        return ret;
    };
});

mod.hookTree("scripts/entity/world/location", function(q)
{
    q.onBeforeCombatStarted = @(__original) function()
    {
        __original();
        if (S.isActive() && this.isAlive() && S.oath() == S.Oath.Champion)
            S.populateEliteLead(this);
    };

    q.onCombatLost = @(__original) function()
    {
        S.queuePostCampLoot(this);
        if (S.Battle != null && ::World.Statistics.getFlags().getAsInt("LastCombatResult") == 1)
            S.recordLegend(this);
        return __original();
    };

    q.onDropLootForPlayer = @(__original) function( _lootTable )
    {
        if (S.isActive() && ::World.Statistics.getFlags().getAsInt("LastCombatResult") == 1)
            S.recordLegend(this);
        return __original(_lootTable);
    };
});

// Event-driven legendary locations (e.g. Icy Cave, Abandoned Village, Witch Hut, Kraken, Watermill, Sunken Library)
// often destroy themselves via fadeOutAndDie() in post-event callbacks instead of calling onCombatLost().
// Hook location directly (not hookTree) so 1-arg overrides on Stronghold settlements are untouched.
mod.hook("scripts/entity/world/location", function(q)
{
    q.fadeOutAndDie = @(__original) function()
    {
        try
        {
            if (S.isActive() && this.isAlive() && this.isDiscovered() && ::World.State != null && ::World.State.getPlayer() != null)
            {
                local player = ::World.State.getPlayer();
                if (this.getTile() != null && player.getTile() != null && this.getTile().getDistanceTo(player.getTile()) <= 4)
                    S.recordLegend(this);
            }
        }
        catch (e)
        {
        }
        return __original();
    };
});

mod.hook("scripts/entity/world/locations/battlefield_location", function(q)
{
    q.onSpawned = @(__original) function()
    {
        __original();
        if (S.Battle != null && !("SiteRegistered" in S.Battle && S.Battle.SiteRegistered)
            && ::World.Statistics.getFlags().getAsInt("LastCombatResult") == 1)
        {
            S.registerSite(this.getTile(), 2, this.getName(), S.Battle.Uncollected, true);
            S.Battle.SiteRegistered <- true;
        }
    };
});

mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.kill = @(__original) function( _killer = null, _skill = null, _fatality = ::Const.FatalityType.None, _silent = false )
    {
        local battle = S.Battle;
        // Do not gate on isDying(): actor.onDamageReceived sets IsDying = true before calling kill().
        if (battle == null || !this.isAlive() || !this.isPlacedOnMap())
            return __original(_killer, _skill, _fatality, _silent);
        local former = battle.Death;
        local chief = S.chief();
        local info = ::BGP.Necro.makeDeathInfo(this);
        local eligible = chief != null && !this.isAlliedWith(chief) && this.getFaction() != ::Const.Faction.PlayerAnimals
            && !this.getFlags().has("PaleRaised");
        local death = {
            Eligible = eligible,
            ID = this.getID(),
            FormationSummon = this.getFlags().has("PaleFormationSummon"),
            AggressiveSummon = this.getFlags().has("PaleAggressiveSummon"),
            Info = info,
            Fatality = _fatality,
            FileName = eligible ? S.scriptBase(info.Script) : "",
            Champion = eligible && this.getSkills().hasSkill("racial.champion"),
            Human = eligible && info.IsHuman,
            Ghost = this.getFlags().has("ghost"),
            SoulCorpseTagged = false,
            HeadDestroyed = false
        };
        battle.Death = death;
        try
        {
            local result = __original(_killer, _skill, _fatality, _silent);
            battle.Death = former;
            if (!this.isAlive())
            {
                local governor = battle.Governor;
                if (governor != null && governor.EntityID == death.ID)
                    governor.Died = true;
                if (death.Eligible)
                {
                    if (death.Champion)
                        ++battle.Champions;
                    if (death.FileName == "trickster_god")
                        S.markLegend("Hunt");
                    else if (death.FileName == "barbarian_madman")
                        S.markMinorLegend("IcyCave");
                    else if (death.FileName == "kraken")
                        S.markMinorLegend("Kraken");
                    else if (death.FileName == "skeleton_lich")
                        S.markMinorLegend("SunkenLibrary");
                    ++battle.DefenseDead;
                    S.followerOnKill(_killer);
                    if (death.Champion)
                        S.followerChampionKill(_killer);
                    if (death.Human)
                        ++battle.HumanKills;
                }
                // Fallback soul capture for no-corpse enemies (e.g. Alp, 50% Hellhound) and stacked-corpse tiles.
                local mark = battle.Mark;
                if (mark != null && mark.Target == death.ID)
                {
                    // Ghostly enemies (e.g. rf_banshee) have no physical skull; exempt them from Decapitated/Smashed head loss.
                    local intact = death.Fatality != ::Const.FatalityType.Unconscious
                        && (death.Ghost || (death.Fatality != ::Const.FatalityType.Decapitated
                            && death.Fatality != ::Const.FatalityType.Smashed
                            && !death.HeadDestroyed));
                    if (intact)
                    {
                        if (!death.SoulCorpseTagged)
                        {
                            mark.Captured <- true;
                            ::Tactical.EventLog.log("黄铜缚魂锁链已锁住 " + mark.Name + " 的残魂，战胜即可注魂。");
                        }
                        else
                        {
                            ::Tactical.EventLog.log("黄铜缚魂锁链已锁住 " + mark.Name + " 的遗骸，保全遗骸并战胜即可注魂。");
                        }
                    }
                    else if (death.Fatality != ::Const.FatalityType.Unconscious)
                    {
                        ::Tactical.EventLog.log(mark.Name + " 的头颅已损毁，缚魂锁链未能锁住它的残魂。");
                    }
                }
            }
            return result;
        }
        catch (e)
        {
            battle.Death = former;
            throw e;
        }
    };
});

mod.hook("scripts/entity/tactical/tactical_entity_manager", function(q)
{
    q.spawn = @(__original) function( _properties )
    {
        local result = __original(_properties);
        if (S.Battle != null)
        {
            S.Battle.UndeadDeployed = this.getInstancesOfFaction(::Const.Faction.Player)
                .filter(@(_, actor) actor.isPlacedOnMap() && S.isUndead(actor)).len();
        }
        return result;
    };

    q.addCorpse = @(__original) function( _tile )
    {
        local result = __original(_tile);
        if (S.Battle != null && S.Battle.Death != null) {
            local corpse = _tile.Properties.get("Corpse");
            if (corpse != null && S.Battle.Death.FormationSummon) corpse.PaleFormationSummon <- true;
            if (corpse != null && S.Battle.Death.AggressiveSummon) corpse.PaleAggressiveSummon <- true;
            S.recordCorpse(corpse);
        }
        return result;
    };

    q.removeCorpse = @(__original) function( _tile )
    {
        local ret = __original(_tile);
        if (S.Battle != null && _tile.ID in S.Battle.QueuedShots)
            ::Time.scheduleEvent(::TimeUnit.Virtual, 1, @(_target) S.flushShot(_target), _tile);
        return ret;
    };

    q.onResurrect = @(__original) function( _corpse, _force = false )
    {
        if (_corpse != null && typeof _corpse == "table"
            && ((("PaleGhostDissipated" in _corpse) && _corpse.PaleGhostDissipated)
                || (("PaleConsecratedCorpse" in _corpse) && _corpse.PaleConsecratedCorpse)))
            return null;
        local actor = __original(_corpse, _force);
        if (actor != null && S.Battle != null)
        {
            actor.getFlags().set("PaleRaised", true);
            if (_corpse != null && "PaleFormationSummon" in _corpse && actor.getFaction() == ::Const.Faction.PlayerAnimals)
                actor.getFlags().set("PaleFormationSummon", true);
            if (_corpse != null && "PaleAggressiveSummon" in _corpse && actor.getFaction() == ::Const.Faction.PlayerAnimals)
            {
                actor.getFlags().set("PaleAggressiveSummon", true);
                if ("applyAggressiveSummonAI" in S)
                    S.applyAggressiveSummonAI(actor);
            }
            // If a soul-chained enemy auto-resurrects, keep the chain anchored to the risen actor.
            local mark = S.Battle.Mark;
            local chief = S.chief();
            if (_corpse != null && mark != null && ("PaleSoul" in _corpse) && _corpse.PaleSoul == mark.Target
                && chief != null && !actor.isAlliedWith(chief))
            {
                mark.Target = actor.getID();
                mark.Captured <- false;
                if (!actor.getSkills().hasSkill("effects.pale_bound_soul"))
                    actor.getSkills().add(::new(S.SkillDir + "effects/pale_bound_soul_effect"));
                if (!actor.getSkills().hasSkill("effects.pale_chain_hold"))
                    actor.getSkills().add(::new(S.SkillDir + "effects/pale_chain_hold_effect"));
                ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 挣扎着重新站起，但黄铜缚魂锁链仍死死锚定在它的残魂上。");
            }
        }
        return actor;
    };
});

// 1.6.15：复活技能拉起来的敌方遗骸战后照样计入防腐尸骸（原尸体被复活消耗掉，地上已经没有）
if ("Necro" in ::BGP && "raise" in ::BGP.Necro)
{
    local raise = ::BGP.Necro.raise;
    ::BGP.Necro.raise = function( _user, _tile )
    {
        local counted = false, formationSummon = false, aggressiveSummon = false;
        if (S.Battle != null && S.isActive())
        {
            try
            {
                local corpse = ::BGP.Necro.getCorpse(_tile);
                formationSummon = corpse != null && "PaleFormationSummon" in corpse;
                aggressiveSummon = corpse != null && "PaleAggressiveSummon" in corpse;
                counted = corpse != null && typeof corpse == "table" && !::BGP.Necro.isGuardCorpse(corpse)
                    && S.harvestReject(corpse) == null;
            }
            catch (e) { counted = false; }
        }
        local unit = raise(_user, _tile);
        if (unit != null && formationSummon) unit.getFlags().set("PaleFormationSummon", true);
        if (unit != null && aggressiveSummon)
        {
            unit.getFlags().set("PaleAggressiveSummon", true);
            if ("applyAggressiveSummonAI" in S)
                S.applyAggressiveSummonAI(unit);
        }
        if (unit != null && counted && S.Battle != null)
            ++S.Battle.RaisedHarvest;
        return unit;
    };
}

mod.hook("scripts/skills/skill_container", function(q)
{
    q.onCombatStarted = @(__original) function()
    {
        local actor = this.getActor();
        if (S.Battle != null && actor.isPlayerControlled())
        {
            if (S.isChief(actor) || S.isUndead(actor))
                S.addBattleBoons(actor);
            if ((S.isUndead(actor) || S.isSoulbound(actor)) && !this.hasSkill("effects.pale_follower_buffs"))
                this.add(::new(S.SkillDir + "effects/pale_follower_buffs_effect"));
            if (S.isGhost(actor))
                S.Battle.GhostDeployed = true;
            if (S.isSkeletonFamily(actor))
                S.Battle.SkeletonDeployed = true;
            if (S.oath() == S.Oath.Scourge && !this.hasSkill("actives.pale_corpse_shot"))
                this.add(::new(S.SkillDir + "actives/pale_corpse_shot"));
            if (S.isUndead(actor))
            {
                actor.m.MoraleState = ::Const.MoraleState.Ignore;
                S.applyUndeadLook(actor);
            }
        }
        __original();
    };

    q.buildPropertiesForUse = @(__original) function( _skill, _target )
    {
        local properties = __original(_skill, _target);
        if (_target == null || ::MSU.isNull(_target) || _skill == null || !_skill.isAttack())
            return properties;
        if ("applyDesecratedWeaponBonus" in S)
            S.applyDesecratedWeaponBonus(_skill, _target, properties);
        if (S.Battle == null || !_target.getSkills().hasSkill("effects.pale_prey"))
            return properties;
        local actor = this.getActor();
        // 1.6.33 所有友方亡灵（冠军、常驻亡灵、复活与召唤的亡灵）和导师都吃猎物加成
        if (S.isChief(actor) || S.isChampionActor(actor) || S.isFriendlyUndead(actor))
        {
            properties.MeleeSkill += 10;
            properties.RangedSkill += 10;
            properties.DamageTotalMult *= 1.2;
        }
        return properties;
    };
});

// All necromancers receive both summon skills (Mentor unlocks at Tier 4 Mastery or Tier 7 Summon Mastery; non-mentor necromancers unlock only at Tier 7 Summon Mastery).
local function ensureNecroSummons( _skills )
{
    if (_skills == null)
        return;
    foreach (summon in ["zombie", "skeleton"])
        if (!_skills.hasSkill("actives.pale_summon_" + summon))
            _skills.add(::new("scripts/skills/actives/pale_summon_" + summon));
}

mod.hook("scripts/skills/backgrounds/bgp_necromancer_background", function(q)
{
    q.onAdded = @(__original) function()
    {
        __original();
        ensureNecroSummons(this.getContainer());
    };
});

// Ensure existing saves & any brother learning Mastery / Summon Mastery / Grandmaster have both summon skills attached.
foreach (perkScript in [
    "scripts/skills/perks/perk_bgp_necro_mastery",
    "scripts/skills/perks/perk_bgp_necro_summon_mastery",
    "scripts/skills/perks/perk_bgp_necro_grandmaster"
])
{
    mod.hook(perkScript, function(q)
    {
        q.onAdded = @(__original) function()
        {
            __original();
            ensureNecroSummons(this.getContainer());
        };
        q.onCombatStarted = @(__original) function()
        {
            ensureNecroSummons(this.getContainer());
            __original();
        };
    });
}

mod.hook("scripts/skills/actives/bgp_necro_bind_skill", function(q)
{
    q.onUse = @(__original) function( _user, _tile )
    {
        local elite = S.Battle != null && _tile.IsOccupiedByActor && S.isElite(_tile.getEntity());
        if (!elite)
            return __original(_user, _tile);
        local previous = S.mainPet();
        local stash = ::World.Assets.getStash();
        local prior = clone stash.getItems();
        local ret = __original(_user, _tile);
        if (ret)
        {
            local pet = S.mainPet();
            if (pet != null && pet != previous)
                S.petSet(pet, "Elite", 1);
            else
                foreach (item in stash.getItems())
                    if (S.isCoffin(item) && prior.find(item) == null)
                        S.petSet(item, "Elite", 1);
        }
        return ret;
    };
});

// 导师的饰品栏已有死灵宠物时，驱役亡灵 / 驯服亡灵仍可使用，收服的亡灵放进仓库（普通亡灵法师不行）
S.TameStash <- null;
S.canStashPet <- function( _actor )
{
    if (!this.isActive() || !this.isChief(_actor))
        return false;
    local acc = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
    return acc != null && ::BGP.NecroPet.isOwnItem(acc) && ::World.Assets.getStash().hasEmptySlot();
};

mod.hook("scripts/skills/actives/bgp_necro_bind_skill", function(q)
{
    q.hasDestination = @(__original) function( _user )
    {
        return __original(_user) || S.canStashPet(_user);
    };

    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        local actor = this.getContainer().getActor();
        if (S.isActive() && S.isChief(actor))
        {
            local acc = actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
            local stashFull = acc != null && ::BGP.NecroPet.isOwnItem(acc) && !::World.Assets.getStash().hasEmptySlot();
            foreach (row in ret)
            {
                if (!("id" in row))
                    continue;
                if (row.id == 11)
                    row.text = "饰品栏空时收服并装备（本场不能再放出）；已装备亡灵宠物时收进仓库。生命上限 " + ::MSU.Text.colorNegative("−40%") + (::BGP.NecroPet.isPermanentInjuryEnabled() ? ("，随机 " + ::MSU.Text.colorNegative("1") + " 处永久伤") : "");
                else if (row.id == 20 && stashFull)
                    row.text = ::MSU.Text.colorNegative("仓库已满，无法收进仓库");
            }
        }
        return ret;
    };
});

mod.hook("scripts/companions/player/companions_tame", function(q)
{
    q.isStashMode <- function()
    {
        local actor = this.getContainer().getActor();
        return actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory) != null && actor.getSkills().hasSkill("perk.bgp_necro_grandmaster")
            && S.canStashPet(actor);
    };

    // Mentor can tame beasts normally and unlocks undead taming with Grandmaster; when holding an undead pet, tamed pets go to stash.
    q.isHidden = @(__original) function()
    {
        return __original() && !this.isStashMode();
    };

    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        local actor = this.getContainer().getActor();
        if (S.isActive() && S.isChief(actor) && actor.getSkills().hasSkill("perk.bgp_necro_grandmaster"))
        {
            foreach (row in ret)
            {
                if ("id" in row && row.id == 2)
                {
                    row.text = "可驯服敌方野兽或亡灵。饰品栏空时收服并装备；已装备亡灵宠物时收进仓库。";
                    break;
                }
            }
        }
        return ret;
    };

    q.onUse = @(__original) function( _user, _targetTile )
    {
        local actor = this.getContainer().getActor();
        local target = _targetTile.getEntity();
        local elite = S.Battle != null && target != null && S.isElite(target);
        if (!this.isStashMode())
        {
            local prev = S.mainPet();
            local ret = __original(_user, _targetTile);
            if (ret && elite && S.isChief(actor))
            {
                local pet = S.mainPet();
                if (pet != null && pet != prev)
                    S.petSet(pet, "Elite", 1);
            }
            return ret;
        }
        local unleash = actor.getSkills().getSkillByID("actives.unleash_companion");
        local used = unleash == null ? null : unleash.m.IsUsed;
        S.TameStash = { Actor = actor, Item = null };
        local ret = false;
        try { ret = __original(_user, _targetTile); }
        catch (e)
        {
            S.TameStash = null;
            throw e;
        }
        local item = S.TameStash.Item;
        S.TameStash = null;
        if (unleash != null)
        {
            unleash.m.IsUsed = used;
            unleash.m.IsHidden = unleash.isUsed();
        }
        if (item != null)
        {
            if (::BGP.NecroPet.isOwnItem(item))
            {
                try { ::BGP.NecroPet.fillFromEntity(item, target); } catch (e) { ::logError("[PaleSovereign] 驯服入库: " + e); }
                local inj = ::BGP.NecroPet.grantRandomPermanentInjury(item);
                if (elite)
                    S.petSet(item, "Elite", 1);
                ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + "把" + item.m.Name + "封进棺椁，放进了仓库" + (inj != null ? "（永久伤：" + ::MSU.Text.colorNegative(inj.Name) + "）" : ""));
                ::BGP.NecroPet.applyTamingUndeadDebuff(actor);
            }
            else
                ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + "驯服了" + item.m.Name + "，放进了仓库");
        }
        return ret;
    };
});

foreach (path in ["bgp_necro_curse_of_ages_skill", "bgp_corpse_explosion_skill"])
{
    mod.hook("scripts/skills/actives/" + path, function(q)
    {
        q.onAfterUpdate = @(__original) function( _properties )
        {
            __original(_properties);
            local wielder = this.getContainer().getActor();
            local weapon = S.isChief(wielder) ? S.equippedStaff(wielder) : null;
            local baseRange = this.getID() == "actives.bgp_necro_curse_of_ages" ? 7 : 6;
            this.m.MaxRange = baseRange + (weapon != null && weapon.getID() == "weapon.pale_staff_scourge" ? 1 : 0);
        };
    });
}

mod.rawHookTree("scripts/items/accessory/accessory", function(p)
{
    if (!("serializeCompanionName" in p) || !("deserializeCompanionName" in p) || "PaleID" in p.m)
        return;
    p.m.PaleID <- 0;
    local serialize = p.serializeCompanionName;
    p.serializeCompanionName <- function()
    {
        if (this.m.PaleID == 0)
            return serialize.call(this);
        local name = this.m.Name;
        this.m.Name = name + S.PetTag + this.m.PaleID;
        try
        {
            local result = serialize.call(this);
            this.m.Name = name;
            return result;
        }
        catch (e)
        {
            this.m.Name = name;
            throw e;
        }
    };
    local deserialize = p.deserializeCompanionName;
    p.deserializeCompanionName <- function( _name )
    {
        deserialize.call(this, _name);
        local cut = this.m.Name.find(S.PetTag);
        if (cut != null)
        {
            this.m.PaleID = this.m.Name.slice(cut + S.PetTag.len()).tointeger();
            this.m.Name = this.m.Name.slice(0, cut);
        }
    };
});

// Cascade executes three separately scheduled attackEntity calls. Track the segment
// on the skill instance so previews, AoE attacks, and subsequent uses stay independent.
S.Mod.hook("scripts/skills/actives/cascade_skill", function(q)
{
    q.m.PaleWardSegment <- 0;
    q.onUse = @(__original) function( _user, _targetTile )
    {
        this.m.PaleWardSegment = 0;
        return __original(_user, _targetTile);
    };
    q.attackEntity = @(__original) function( _user, _target, _allowDiversion = true )
    {
        local result = __original(_user, _target, _allowDiversion);
        ++this.m.PaleWardSegment;
        return result;
    };
});

// Synchronized audio cue bridge for the Plan-A promotion animation overlay.
S.Mod.hook("scripts/ui/screens/world/world_event_screen", function(q)
{
    q.onPalePromoSound <- function( _phaseKey )
    {
        try
        {
            if ("playPromotionSound" in S)
                S.playPromotionSound(_phaseKey);
        }
        catch (e) {}
    };
    q.onPalePromoCommitLook <- function( _token )
    {
        try
        {
            local tok = typeof _token == "integer" ? _token : _token.tointeger();
            local newPath = ("commitPendingPromoLook" in S) ? S.commitPendingPromoLook(tok) : "";
            if (typeof newPath == "string" && newPath.len() > 0 && this.m.JSHandle != null)
                this.m.JSHandle.asyncCall("palePromoSupplyNewPath", tok + "|" + S.promoEscape(newPath));
        }
        catch (e) {}
    };
    q.onPaleGetPetInspector <- function( _arg = null )
    {
        try
        {
            if ("buildPetInspectorData" in S)
                return S.buildPetInspectorData();
        }
        catch (e)
        {
            ::logError("[PaleSovereign] onPaleGetPetInspector: " + e);
        }
        return { pets = [], soulCodex = { souls = [] } };
    };
    q.onPaleGetTierAtlas <- function( _arg = null )
    {
        try
        {
            if ("buildTierAtlasData" in S)
                return S.buildTierAtlasData();
        }
        catch (e)
        {
            ::logError("[PaleSovereign] onPaleGetTierAtlas: " + e);
        }
        return { families = [] };
    };
    q.onPaleGetDashboard <- function( _arg = null )
    {
        try
        {
            if ("buildDashboardData" in S)
                return S.buildDashboardData();
        }
        catch (e)
        {
            ::logError("[PaleSovereign] onPaleGetDashboard: " + e);
        }
        return {};
    };
    q.onPaleGetSoulboundArchive <- function( _arg = null )
    {
        try
        {
            if ("buildSoulboundArchiveData" in S)
                return S.buildSoulboundArchiveData();
        }
        catch (e)
        {
            ::logError("[PaleSovereign] onPaleGetSoulboundArchive: " + e);
        }
        return { units = [], classes = [] };
    };
    q.onPaleGetMilitaryIntel <- function( _arg = null )
    {
        try
        {
            if ("buildMilitaryIntelData" in S)
                return S.buildMilitaryIntelData();
        }
        catch (e)
        {
            ::logError("[PaleSovereign] onPaleGetMilitaryIntel: " + e);
        }
        return { castles = [], cities = [], bossSets = [] };
    };
});

// Fix Reforged 0.9.3 typo in rf_draugr_fane_location.onDropLootForPlayer ("jeweled_crown_item" missing "loot/" prefix)
// which otherwise injects null into Tactical.CombatResultLoot and crashes EIMO smart-loot sorting on combat result.
S.Mod.hook("scripts/entity/world/locations/rf_draugr_fane_location", function(q)
{
    q.dropTreasure = @(__original) function( _num, _items, _lootTable )
    {
        if (typeof _items == "array")
        {
            for (local i = 0; i < _items.len(); ++i)
            {
                if (_items[i] == "jeweled_crown_item")
                    _items[i] = "loot/jeweled_crown_item";
            }
        }
        return __original(_num, _items, _lootTable);
    };
});

// Guard actor.setDirty() against teardown windows (e.g. TacticalState::onDestroyUI) where
// Tactical.TurnSequenceBar has already been cleared to null while actors are still placed on the map,
// preventing an uncaught exception from skipping Tactical.clearScene() / Tactical.setVisible(false).
S.Mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.setDirty = @(__original) function( _value )
    {
        if (_value && this.isPlacedOnMap() && (!("TurnSequenceBar" in ::Tactical) || ::Tactical.TurnSequenceBar == null))
        {
            this.m.IsDirty = true;
            return;
        }
        return __original(_value);
    };
});

// Self-healing guard for asset_manager.getFormation(): automatically assigns valid 0..26 slots to any roster brother
// left at PlaceInFormation == 255 (or colliding/out-of-bounds), preventing CharacterScreen click lockups and repairing old saves.
S.Mod.hook("scripts/states/world/asset_manager", function(q)
{
    q.getFormation = @(__original) function()
    {
        try
        {
            local roster = ::World.getPlayerRoster();
            if (roster != null)
            {
                local all = roster.getAll();
                local used = {};
                local bad = [];
                foreach (b in all)
                {
                    if (b == null)
                        continue;
                    local p = b.getPlaceInFormation();
                    if (p >= 0 && p < 27 && !(p in used))
                        used[p] <- true;
                    else
                        bad.push(b);
                }
                if (bad.len() > 0)
                {
                    foreach (b in bad)
                    {
                        local assigned = false;
                        for (local s = 18; s < 27; ++s)
                        {
                            if (!(s in used))
                            {
                                b.setPlaceInFormation(s);
                                used[s] <- true;
                                assigned = true;
                                break;
                            }
                        }
                        if (!assigned)
                        {
                            for (local s = 0; s < 18; ++s)
                            {
                                if (!(s in used))
                                {
                                    b.setPlaceInFormation(s);
                                    used[s] <- true;
                                    break;
                                }
                            }
                        }
                    }
                }
            }
        }
        catch (e)
        {
            ::logWarning("[PaleSovereign] getFormation self-heal: " + e);
        }
        return __original();
    };
});

// Installed in VeryLate so Headless Rider head-hit negation wraps outermost around Reforged, Modular Vanilla,
// Pandora's Hobby, and Late cavalry damage hooks — zeroing all damage, fatigue, injury, durability loss, and secondary
// effects (stun, daze, bleed, poison, Split Man follow-up) whenever BodyPart == Head.
S.HeadlessMissLast <- null;
S.HeadlessHooksInstalled <- false;
S.installHeadlessRiderHooks <- function()
{
    if (this.HeadlessHooksInstalled)
        return;
    this.HeadlessHooksInstalled = true;

    mod.hook("scripts/entity/tactical/actor", function(q)
    {
        q.onDamageReceived = @(__original) function( _attacker, _skill, _hitInfo )
        {
            if (_hitInfo != null && _hitInfo.BodyPart == ::Const.BodyPart.Head && S.isHeadlessRider(this))
            {
                _hitInfo.DamageRegular = 0;
                _hitInfo.DamageArmor = 0;
                _hitInfo.DamageInflictedHitpoints = 0;
                _hitInfo.DamageInflictedArmor = 0;
                _hitInfo.DamageFatigue = 0;
                _hitInfo.Injuries = null;
                _hitInfo.FatalityChanceMult = 0.0;
                _hitInfo.PaleHeadlessMiss <- true;
                S.HeadlessMissLast = {
                    TargetID = this.getID(),
                    Frame = ::Time.getFrame(),
                    Skill = _skill
                };
                if (::Tactical.isActive() && !this.isHiddenToPlayer())
                {
                    ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(this) + " 断颈无首，命中头部的攻击完全落空！");
                    try
                    {
                        local tile = this.getTile();
                        if (tile != null)
                        {
                            local sfx = "sounds/combat/swing_01.wav";
                            if (_skill != null && ("m" in _skill) && ("SoundOnMiss" in _skill.m) && _skill.m.SoundOnMiss.len() > 0)
                                sfx = _skill.m.SoundOnMiss[::Math.rand(0, _skill.m.SoundOnMiss.len() - 1)];
                            ::Sound.play(sfx, ::Const.Sound.Volume.Skill, tile.Pos);
                        }
                    }
                    catch (e) {}
                }
                return 0;
            }
            return __original(_attacker, _skill, _hitInfo);
        };
    });

    mod.hook("scripts/skills/skill_container", function(q)
    {
        q.onTargetHit = @(__original) function( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
        {
            if (_bodyPart == ::Const.BodyPart.Head && S.isHeadlessRider(_targetEntity))
                return;
            return __original(_skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor);
        };
    });

    mod.hook("scripts/skills/skill", function(q)
    {
        q.attackEntity = @(__original) function( _user, _targetEntity, _allowDiversion = true )
        {
            local ret = __original(_user, _targetEntity, _allowDiversion);
            if (ret && _targetEntity != null && !::MSU.isNull(_targetEntity) && S.HeadlessMissLast != null)
            {
                local last = S.HeadlessMissLast;
                if (last.Frame == ::Time.getFrame() && last.TargetID == _targetEntity.getID() && last.Skill == this)
                {
                    S.HeadlessMissLast = null;
                    return false;
                }
            }
            return ret;
        };
    });
};

// ---------------------------------------------------------------------------
// Davkul cultist conversion guard: permanent undead and soulbound cannot be proselytized.
// ---------------------------------------------------------------------------
S.isUndeadBrother <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro))
        return false;
    if (_bro instanceof ::WeakTableRef)
        _bro = _bro.get();
    if (_bro == null || typeof _bro != "table")
        return false;
    try
    {
        local flags = _bro.getFlags();
        if (flags != null && (flags.has("PalePermanentUndead") || flags.has("PaleSoulbound") || flags.has("undead")))
            return true;
    }
    catch (e) {}
    try
    {
        local bg = _bro.getBackground();
        if (bg != null && ::isKindOf(bg, "pale_undead_background"))
            return true;
    }
    catch (e) {}
    return false;
};

foreach (evPath in [
    "scripts/events/events/cultist_vs_uneducated_event",
    "scripts/events/events/cultist_vs_old_gods_event",
    "scripts/events/events/dlc4/cultist_origin_vs_uneducated_event",
    "scripts/events/events/dlc4/cultist_origin_vs_old_gods_event"
])
{
    mod.hook(evPath, function(q)
    {
        q.onUpdateScore = @(__original) function()
        {
            local origGetRoster = ::World.getPlayerRoster;
            local origGetAll = null;
            local wrappedRoster = null;
            local filteredGetAll = function()
            {
                local all = origGetAll.call(this);
                return all.filter(@(_, bro) !S.isUndeadBrother(bro));
            };
            ::World.getPlayerRoster = function()
            {
                local r = origGetRoster.call(::World);
                if (r != null && r.getAll != filteredGetAll)
                {
                    if (origGetAll == null)
                        origGetAll = r.getAll;
                    wrappedRoster = r;
                    r.getAll = filteredGetAll;
                }
                return r;
            };
            local err = null;
            try { __original(); }
            catch (e) { err = e; }
            ::World.getPlayerRoster = origGetRoster;
            if (wrappedRoster != null && origGetAll != null)
                wrappedRoster.getAll = origGetAll;
            if (err != null)
                throw err;
            if (this.m.Score > 0)
            {
                foreach (k, v in this.m)
                {
                    if (v != null && (typeof v == "table" || v instanceof ::WeakTableRef) && S.isUndeadBrother(v))
                    {
                        this.m.Score = 0;
                        try { this.onClear(); } catch (eClear) {}
                        break;
                    }
                }
            }
        };
    });
}

if ("PandorasHobby" in ::getroottable())
{
    mod.hook("scripts/items/special/ph_cultist_potion_item", function(q)
    {
        q.canBecomeCultist = @(__original) function( _actor )
        {
            if (S.isUndeadBrother(_actor))
                return false;
            return __original(_actor);
        };
    });
}
