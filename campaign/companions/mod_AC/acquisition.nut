// One authoritative target resolver, slot check and delivery for live and bound companions.
::AC.Acquire <- {};
local Q = ::AC.Acquire, A = ::AC.Claims;
Q.pale <- function()
{
    return "PaleSovereign" in ::getroottable() ? ::PaleSovereign : null;
};

Q.actor <- function(actor)
{
    if (actor == null || ::MSU.isNull(actor)) return null;
    if (actor instanceof ::WeakTableRef) return actor.get();
    return typeof actor == "weakref" ? actor.ref() : actor;
};

Q.canTame <- function(actor)
{
    actor = this.actor(actor);
    if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || actor.isDying()) return false;
    if (actor.getFaction() != ::Const.Faction.Player || !::isKindOf(actor, "player")) return false;
    local S = this.pale();
    if (S != null && "isHumanBrother" in S && !S.isHumanBrother(actor)) return false;
    return !::BGP.Tame.isUndeadTamer(actor);
};

Q.destination <- function(actor, method)
{
    actor = this.actor(actor);
    if (actor == null || ::MSU.isNull(actor)) return "";
    local item = actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
    if (item == null) return "equip";
    // A bound flyer uses the companion library rather than a native coffin type.
    if (method == "bind" && actor.getFaction() == ::Const.Faction.Player && "getType" in item && "setType" in item)
    {
        local type = item.getType(), compat = ::AC_PH_Compat;
        if (::BGP.NecroPet.isOwnType(type) || ("FlightBoundPetTypes" in compat && type in compat.FlightBoundPetTypes))
            return ::World.Assets.getStash().hasEmptySlot() ? "stash" : "";
    }
    local S = this.pale();
    if (S == null || !S.canStashPet(actor)) return "";
    if (method == "tame" && !actor.getSkills().hasSkill("perk.bgp_necro_grandmaster")) return "";
    return "stash";
};

Q.eligible <- function(actor, target, method)
{
    actor = this.actor(actor);
    target = this.actor(target);
    if (actor == null || target == null || ::MSU.isNull(target) || ::MSU.isNull(actor) || A.protectedTarget(target)) return false;
    if (!actor.isAlive() || actor.isDying() || !target.isAlive() || target.isDying() || !target.isPlacedOnMap() ||
        target.getHitpoints() <= 0 || !A.canStart(target.getID())) return false;
    if (target.getFlags().get("FH_SoulMark")==true || method == "tame" && ::BGP.NecroPet.requiresBind(target)) return false;
    local S = this.pale();
    if (S != null && "Mounts" in S)
    {
        local M = S.Mounts, R = M.Raise;
        if (M.isArenaMode() || R.isPendingSoulboundActor(target) || R.isSummonedOrPermanent(target)) return false;
        if (target.getID() in R.battle().CapturedEntities || (method == "tame" && R.isPlayerRaisedMinion(target))) return false;
    }
    return method != "tame" || this.canTame(actor);
};

Q.sameType <- function(type, other)
{
    if (type == other) return true;
    local T = ::Const.Companions.TypeList;
    return (type == T.Unhold || type == T.UnholdArmor) && (other == T.Unhold || other == T.UnholdArmor);
};

Q.count <- function(type, ground = true, ignoreUID = "")
{
    if (type == null || type < 0) return 0;
    local n = 0, S = this.pale(), seen = {}, seenMounts = {};
    local M = S != null && "Mounts" in S ? S.Mounts : null;
    local checkMount = function(rec)
    {
        if (M == null || !M.Pets.isPetMountRecord(rec) || rec.UID == ignoreUID || rec.UID in seenMounts) return;
        seenMounts[rec.UID] <- true;
        if (Q.sameType(type, rec.PetType)) ++n;
    };
    local checkItem = function(it)
    {
        if (it == null || ::MSU.isNull(it)) return;
        local key = it.getInstanceID();
        if (key in seen) return;
        seen[key] <- true;
        if (M != null && it.getID() == M.MountItemID) { checkMount(it.getRecord()); return; }
        if (it.getSlotType() != ::Const.ItemSlot.Accessory) return;
        local t = null;
        try { t = it.getType(); } catch (notCompanion) { return; }
        if (Q.sameType(type, t)) ++n;
    };
    foreach (it in ::World.Assets.getStash().getItems()) checkItem(it);
    foreach (bro in ::World.getPlayerRoster().getAll())
    {
        if (bro == null || ::MSU.isNull(bro)) continue;
        local gear = bro.getItems();
        checkItem(gear.getItemAtSlot(::Const.ItemSlot.Accessory));
        foreach (it in gear.getAllItemsAtSlot(::Const.ItemSlot.Bag)) checkItem(it);
        if (M != null) checkMount(M.getBoundRecord(bro));
    }
    if (ground && ::Tactical != null && ::Tactical.isActive())
    {
        local size = ::Tactical.getMapSize();
        for (local x=0; x<size.X; ++x)
            for (local y=0; y<size.Y; ++y)
            {
                local tile = ::Tactical.getTileSquare(x, y);
                if (tile.IsContainingItems) foreach (it in tile.Items) checkItem(it);
            }
    }
    return n;
};

Q.atLimit <- function(type)
{
    if (type == null || type < 0 || type >= ::Const.Companions.Library.len()) return true;
    local def = ::Const.Companions.Library[type];
    return "MaxPerCompany" in def && this.count(type) >= def.MaxPerCompany;
};

Q.inspect <- function(actor, target, method, type)
{
    local S = this.pale(), N = ::BGP.NecroPet, C = ::AC_PH_Compat;
    local key = C.getChampionKey(target), flags = target.getFlags();
    local v = flags.has("pale_flyer_variant") ? flags.getAsInt("pale_flyer_variant") : null;
    try { v = target.getFlyerVariant(); } catch (notFlyer) {}
    local isCoffin = N.isOwnType(type);
    local bound = isCoffin || ("FlightBoundPetTypes" in C && type in C.FlightBoundPetTypes);
    local out = {
        ID = target.getID(), Kind = method, Type = type, Name = target.getName(), Tile = target.getTile(),
        Dest = this.destination(actor, method), Coffin = isCoffin, Undead = bound, FlyerVariant = v, ChampionKey = key,
        Champion = key != null || target.m.IsMiniboss || (flags.has("PaleWasChampion") && flags.get("PaleWasChampion")),
        Elite = S != null && S.Battle != null && S.isElite(target), Proof = null, MountUID = "", Mounted = false,
        Injury = null, Item = null
    };
    if (S != null)
    {
        local st = S.Mounts.getState(target);
        if (st != null && st.Record != null) { out.MountUID = st.Record.UID; out.Mounted = st.Riding; }
        if ("FH" in S) out.Proof = S.FH.captureDestination(actor, target);
    }
    return out;
};

Q.prepare <- function(t, target)
{
    local item = ::new("scripts/items/accessory/wardog_item"), S = this.pale();
    t.Item = item;
    item.setType(t.Type);
    if (t.Coffin) ::BGP.NecroPet.fillFromEntity(item, target);
    else
    {
        local E = ::Const.EntityType, et = target.getType();
        local skins = [E.UnholdFrost,E.Unhold,E.UnholdBog,E.BarbarianUnhold,E.BarbarianUnholdFrost];
        local i = skins.find(et);
        if (i != null) item.setVariant(i + 1);
        item.m.Wounds = ::Math.floor((1.0 - target.getHitpointsPct()) * 100.0);
    }
    local C = ::AC_PH_Compat;
    if (t.Kind == "tame") C.stripTamedStartingQuirks(item);
    if (t.Undead) C.stripBoundChampion(item);
    else if (t.ChampionKey != null)
    {
        local script = C.getChampionQuirkScript(t.ChampionKey);
        if (item.m.Quirks.find(script) == null) item.m.Quirks.push(script);
    }
    if (t.FlyerVariant != null)
    {
        local v = ::Math.max(0, ::Math.min(3, t.FlyerVariant.tointeger()));
        item.m.Variant = v + 1;
        if (S != null)
        {
            S.Mounts.Pets.setPetMetaField(item, "fv", "" + v);
            S.Mounts.Pets.setPetMetaField(item, "mv", "" + v);
        }
    }
    if (S != null)
    {
        S.Mounts.Pets.ensurePetUID(item);
        if (t.Champion) S.Mounts.Pets.setPetMetaField(item, "ch", "1");
    }
    t.Injury = t.Coffin ? ::BGP.NecroPet.grantRandomPermanentInjury(item) : C.grantRandomPermanentInjury(item);
    item.updateCompanion();
    return item;
};

Q.commit <- function(actor,target,type,method)
{
    actor = this.actor(actor);
    target = this.actor(target);
    if (!this.eligible(actor, target, method)) return false;
    local t = this.inspect(actor, target, method, type);
    if (method == "tame" && (t.Undead || type == ::Const.Companions.TypeList.Hollenhund)) return false;
    if (t.Dest == "") return false;
    local token = A.begin(t.ID,method);
    if (token == null) return false;
    local items = actor.getItems(), slot = ::Const.ItemSlot.Accessory, stash = ::World.Assets.getStash();
    local success = false, fault = null;
    try
    {
        local item = this.prepare(t, target);
        if (this.destination(actor,method) == t.Dest)
        {
            if (t.Dest == "equip")
            {
                items.equip(item);
                success = items.getItemAtSlot(slot) == item;
            }
            else
            {
                stash.add(item);
                success = stash.getItems().find(item) != null;
            }
        }
        if (success)
        {
            if (::isKindOf(target, "lindwurm") && target.m.Tail != null && !target.m.Tail.isNull() && target.m.Tail.isAlive())
            {
                local tail = target.m.Tail;
                tail.m.IsDying = true;
                tail.m.IsAlive = false;
                tail.removeFromMap();
                target.m.Tail = null;
            }
            ::BGP.NecroPet.removeEntity(target);
            success = !target.isAlive();
        }
    }
    catch (e)
    {
        fault = e;
        success = success && !target.isAlive();
    }
    if (!A.finish(token,success))
    {
        if (t.Item != null)
        {
            if (items.getItemAtSlot(slot) == t.Item) items.unequip(t.Item);
            if (stash.getItems().find(t.Item) != null) stash.remove(t.Item);
        }
        if (fault != null) ::logError("[AC] Companion not transferred: " + fault);
        return false;
    }
    if (fault != null) ::logError("[AC] Post-removal failure: " + fault);
    this.complete(t, actor, target);
    return true;
};

Q.complete <- function(t, actor, target)
{
    local S = this.pale(), N = ::BGP.NecroPet;
    if (t.Dest == "equip")
    {
        local release = actor.getSkills().getSkillByID("actives.unleash_companion");
        if (release != null)
        {
            release.m.IsUsed = true;
            release.m.IsHidden = release.isUsed();
        }
    }
    if (t.Proof != null) t.Proof.Item <- t.Item;
    if (S != null)
    {
        if (t.Elite && t.Coffin && S.isChief(actor) && t.Proof == null) S.petSet(t.Item, "Elite", 1);
        if (t.Kind=="tame" && "FH" in S && "frontContact" in S.FH) S.FH.frontContact(target,true);
        S.Mounts.Raise.finalizeCaptureSuccess(target, t.Kind, t.Mounted, t.MountUID, t.Proof);
    }
    if (t.Undead) N.applyTamingUndeadDebuff(actor);
    else ::AC_PH_Compat.applyTamingBeastDebuff(actor);
    if (t.Kind == "tame" && t.ChampionKey != null)
        ::AC_PH_Compat.dropTameRewards(t.ChampionKey, t.Name, actor, t.Tile);
    if (!actor.isHiddenToPlayer())
    {
        local subject = ::Const.UI.getColorizedEntityName(actor);
        local verb = t.Kind == "bind" ? "将" + t.Name + "封入棺椁" : "驯服了" + t.Name;
        local note = t.Proof != null ? "" : (t.Dest == "stash" ? "，已送入仓库" : "，已装备，本场无法放出");
        if (t.Injury != null) note += "（永久伤：" + ::MSU.Text.colorNegative(t.Injury.Name) + "）";
        ::Tactical.EventLog.logEx(subject + verb + note + "。");
    }
};
