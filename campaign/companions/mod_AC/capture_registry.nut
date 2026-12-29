// Scoped to one tactical map. No actor or tile references cross a map transition.
// A pending prisoner is a reservation, not a second item on a resurrected actor.
::AC.Claims <- { Rows = {}, Settled = false, Pending = [], Report = {} };
local A = ::AC.Claims;

A.reset <- function()
{
    this.Rows.clear();
    this.Pending = [];
    this.Settled = false;
    this.Report = { Netted = 0, Stored = 0, Joined = 0, Lost = 0, Claimed = 0, Tamed = 0, Bound = 0, Handed = 0 };
    if ("HumanSlaveCapture" in ::getroottable()) ::HumanSlaveCapture.Pending = this.Pending;
};

A.protectedTarget <- function(actor)
{
    if (actor == null || ::MSU.isNull(actor)) return true;
    local f = actor.getFlags();
    foreach (key in ["FH_NoCapture","NoCapture","PaleLegendaryChampion","FH_Boss","FH_PatrolBoss","FH_Contestant","FH_Summon",
        "FH_Summoned","FH_Defector","FH_DuelMirror","FH_StoryCopy","FH_Mechanism",
        "PaleCrusaderBoss","PaleSummoned","PaleFormationSummon","PaleAggressiveSummon"])
        if (f.has(key) && f.get(key) != false) return true;
    if ("PaleSovereign" in ::getroottable() && ::isKindOf(actor, "player"))
    {
        local S = ::PaleSovereign;
        if (("isGoblinBrother" in S) && S.isGoblinBrother(actor)) return true;
        if (("isHumanBrother" in S) && !S.isHumanBrother(actor)) return true;
    }
    return false;
};

A.canStart <- function(id)
{
    return !this.Settled && id != null && !(id in this.Rows);
};

A.reserve <- function(id, entry)
{
    if (!this.canStart(id)) return false;
    entry.ActorID <- id;
    this.Rows[id] <- { State = "prisoner", Entry = entry };
    this.Pending.push(entry);
    if (entry.Netted) ++this.Report.Netted;
    return true;
};

A.withdraw <- function(id, reason)
{
    if (this.Settled || id == null || !(id in this.Rows)) return false;
    local row = this.Rows[id];
    if (row.State != "prisoner") return false;
    local i = this.Pending.find(row.Entry);
    if (i == null) return false;
    this.Pending.remove(i);
    row.State = reason;
    ++this.Report.Claimed;
    local name = row.Entry.BackgroundName;
    try
    {
        ::Tactical.EventLog.log(::HumanSlaveCapture.L(name + "的遗骸已被使用，战后不再作为俘虏。",
            name + " is no longer available as a prisoner."));
    }
    catch (ignored) {}
    return true;
};

A.corpseID <- function(corpse, info = null)
{
    if (typeof corpse == "table" && "PaleVictimID" in corpse) return corpse.PaleVictimID;
    if (info == null && typeof corpse == "table" && "BGP_Necro" in corpse) info = corpse.BGP_Necro;
    return typeof info == "table" && "DeathActorID" in info ? info.DeathActorID : null;
};

A.claimCorpse <- function(corpse, reason, info = null)
{
    return this.withdraw(this.corpseID(corpse, info), reason);
};

// Reserve before equipment hooks can re-enter. A failed transfer releases the identity.
A.begin <- function(id, method)
{
    if (!this.canStart(id)) return null;
    local ticket = { State = "transferring", ID = id, Method = method };
    this.Rows[id] <- ticket;
    return ticket;
};

A.finish <- function(ticket, success)
{
    if (ticket == null || !(ticket.ID in this.Rows) || this.Rows[ticket.ID] != ticket || ticket.State != "transferring")
        return false;
    if (!success)
    {
        delete this.Rows[ticket.ID];
        return false;
    }
    ticket.State = ticket.Method;
    if (ticket.Method == "bind") ++this.Report.Bound;
    else ++this.Report.Tamed;
    return true;
};

A.reset();
