local H = ::HumanSlaveCapture, A = ::AC.Claims;

H.isVictory <- function()
{
    local result = ::Tactical.Entities.getCombatResult(), C = ::Const.Tactical.CombatResult;
    return result == C.EnemyDestroyed || result == C.EnemyRetreated;
};

H.deliver <- function(entry, stash, roster)
{
    local item = this.createCaptiveItem(entry);
    if (item == null) return "Lost";
    if (this.Config.RecruitToStash && stash != null && stash.hasEmptySlot())
    {
        stash.add(item);
        if (stash.getItems().find(item) != null) return "Stored";
    }
    if (this.Config.FallbackToRosterIfStashFull && roster != null && roster.getSize() < this.getBrothersMax()
        && !("PaleCrusader" in entry && entry.PaleCrusader)
        && this.createBrother(entry, item.m.HSC_Level, item.m.HSC_ExtraPerkPoints) != null)
        return "Joined";
    return "Lost";
};

H.onBattleEnded <- function(victory)
{
    if (A.Settled) return;
    A.Settled = true;
    this.EventCombat.Armed = false;
    this.EventCombat.Active = false;
    this.EventCombat.NoCapture = false;
    local queue = clone A.Pending;
    A.Pending.clear();
    if (!victory) return;
    local stash = ::World.Assets.getStash(), roster = ::World.getPlayerRoster();
    foreach (entry in queue)
    {
        local id = entry.ActorID;
        if (!(id in A.Rows) || A.Rows[id].State != "prisoner" || A.Rows[id].Entry != entry) continue;
        local outcome = "Lost";
        try { outcome = this.deliver(entry, stash, roster); }
        catch (e) { this.logError("Prisoner delivery failed for " + id + ": " + e); }
        A.Rows[id].State = outcome;
        ++A.Report[outcome];
    }
    local r = A.Report;
    if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.isActive())
    {
        ::PaleSovereign.set("Acquisition.Day", ::World.getTime().Days);
        foreach (key, count in r) ::PaleSovereign.set("Acquisition." + key, count);
    }
    if (queue.len() == 0) return;
    local msg = this.L("俘虏已送回营地。入库 " + r.Stored + " 人，直接入队 " + r.Joined + " 人。",
        "Prisoners sent to camp. Stored " + r.Stored + ", recruited " + r.Joined + ".");
    if (r.Lost != 0) msg += this.L("另有 " + r.Lost + " 人未能收容。", " Unplaced " + r.Lost + ".");
    ::Tactical.EventLog.log(msg);
};
