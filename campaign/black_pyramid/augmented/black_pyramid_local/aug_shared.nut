local BP = ::LocalBlackPyramid;

BP.isRiding <- function( actor )
{
    if (actor == null || ::MSU.isNull(actor)) return false;
    if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && ::PaleSovereign.Mounts.isMounted(actor))
        return true;
    local horse = actor.getSkills().getSkillByID("perk.horsemanship");
    if (horse == null) return false;
    try { return horse.m.Ride == 1; } catch (e) { return false; }
};

// Some dual-wield paths place an offhand directly. Run the same checks as the
// origin's equip hooks before altering the mainhand or moving the source item.
BP.allowHand <- function( actor, item )
{
    if (actor == null || ::MSU.isNull(actor) || !("PaleSovereign" in ::getroottable())) return true;
    if ("BGP" in ::getroottable() && "NecroPet" in ::BGP && ::BGP.NecroPet.IsLoading) return true;
    local S = ::PaleSovereign;
    if (S.isGhost(actor)) return false;
    if (item.getID().find("weapon.pale_staff") == 0 && !actor.getSkills().hasSkill(S.Chief)) return false;
    return !S.isConsecratedItem(item) || !S.isForbiddenFromConsecrated(actor);
};

BP.stopFollowUp <- function( tag )
{
    if (tag.Container != null && !::MSU.isNull(tag.Container)) tag.Container.setBusy(false);
    return false;
};

// Re-check both actors after knockback or travel. Never apply the follow-up to
// a new occupant of the old hex. Only the follow-up owns the busy flag.
BP.readyFollowUp <- function( tag, retry )
{
    if (::MSU.isNull(tag.Actor) || !tag.Actor.isAlive() || tag.Actor.isDying()
        || ::MSU.isNull(tag.TargetEntity) || !tag.TargetEntity.isAlive() || tag.TargetEntity.isDying()
        || ::MSU.isNull(tag.Skill) || tag.Skill.isGarbage() || ::MSU.isNull(tag.Skill.getContainer())
        || ::MSU.isNull(tag.Container) || ::MSU.isNull(tag.Self) || tag.Self.isGarbage())
        return BP.stopFollowUp(tag);
    if (tag.Skill.RF_isExecuting() || ::Tactical.getNavigator().isTravelling(tag.TargetEntity)
        || ::Tactical.getNavigator().isTravelling(tag.Actor))
    {
        tag.Waits <- ("Waits" in tag) ? tag.Waits + 1 : 1;
        if (tag.Waits > 600) return BP.stopFollowUp(tag);
        ::Time.scheduleEvent(::TimeUnit.Virtual, 1, retry, tag);
        return false;
    }
    if (!tag.Actor.isPlacedOnMap() || !tag.TargetEntity.isPlacedOnMap() || tag.TargetTile == null
        || tag.TargetEntity.getTile().ID != tag.TargetTile.ID || !tag.TargetTile.IsOccupiedByActor
        || tag.TargetTile.getEntity().getID() != tag.TargetEntity.getID()
        || !::MSU.isEqual(tag.Skill.getContainer().getActor(), tag.Actor)) return BP.stopFollowUp(tag);

    local borrowed = "Borrowed" in tag && tag.Borrowed != null;
    if ("Offhand" in tag && tag.Offhand != null)
    {
        if (::MSU.isNull(tag.Offhand) || !::MSU.isEqual(tag.Offhand, tag.Actor.getItems().getItemAtSlot(::Const.ItemSlot.Offhand)))
            return BP.stopFollowUp(tag);
    }
    local usable = false;
    if (borrowed && (::MSU.isNull(tag.Borrowed) || ::MSU.isNull(tag.BorrowedFrom))) return BP.stopFollowUp(tag);
    try
    {
        if (borrowed) tag.Borrowed.setItem(tag.Offhand);
        usable = tag.Skill.isUsable() && tag.Skill.verifyTargetAndRange(tag.TargetTile, tag.Actor.getTile());
    }
    catch (err)
    {
        ::logWarning("[Black Pyramid] Follow-up revalidation failed: " + err);
    }
    if (borrowed) tag.Borrowed.setItem(tag.BorrowedFrom);
    return usable || BP.stopFollowUp(tag);
};

BP.freeStrike <- function( tag, penalty )
{
    local prevBonus = tag.Skill.m.HitChanceBonus;
    local ok = true;
    tag.Skill.m.HitChanceBonus -= penalty;
    try { tag.Skill.useForFree(tag.TargetTile); }
    catch (err)
    {
        tag.Self.m.FollowUpInProgress = false;
        ::logWarning("[Black Pyramid] Unarmed follow-up failed: " + err);
        ok = false;
    }
    tag.Skill.m.HitChanceBonus = prevBonus;
    BP.stopFollowUp(tag);
    return ok;
};
