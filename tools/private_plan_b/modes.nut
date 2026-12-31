// Only loaded by the private mirror.
local F = ::BGP.Autopilot.Frontline;
F.Private <- {
    Modes = ["纯 Plan A", "Plan B 辅助", "Plan B 主导", "后台对照"],
    LastMode = -1, ShadowID = -1, ShadowStart = 0.0, LastKey = "",
    Calls = 0, Hits = 0, Stale = 0, ShadowSent = 0, ShadowHits = 0, PetCalls = 0, PetExec = 0, Executed = 0, Rejected = 0, LastProbe = -100.0
};
F.privateMode <- function() {
    try {
        local idx = this.Private.Modes.find(::Autopilot.msu.ModSettings.getSetting("bgpPrivatePlanMode").getValue());
        if (idx != null) return idx;
    } catch (err) {}
    return 0;
};
F.privateControlled <- function(actor) {
    if (actor == null || ::MSU.isNull(actor) || !actor.isAlive()) return false;
    if (actor.getFaction() == ::Const.Faction.Player) return ::Autopilot.isUnderAIControl(actor);
    if (actor.getFaction() != ::Const.Faction.PlayerAnimals) return false;
    return !actor.isPlayerControlled();
};
F.privateModeSync <- function() {
    local mode = this.privateMode(), p = this.Private;
    if (mode != p.LastMode) {
        p.LastMode = mode;
        p.ShadowID = -1;
        p.LastKey = "";
        this.PlanB.InFlightKey = "";
        this.PlanB.DoneKeys = {};
        local st = this.battleState();
        if (st != null) {
            st.PlanBAtomicCmd = null;
            st.PlanBFollowUp = null;
            st.PlanBParked = {};
            st.PlanBAtomicDone = {};
            st.PlanBMacroRounds = {};
            st.PlanBRegimeIdx = 0;
            st.PlanBActiveRegime = "R0_gen75_default";
            st.PlanBSquadRound = -1;
        }
        ::logInfo("[PrivatePB] mode=" + mode);
    }
    return mode;
};
F.privateActive <- function() {
    local m = this.privateModeSync();
    return (m == 1 || m == 2) && this.Rollout.ServerOnline && ::Autopilot.conf("bgpSmartFrontline");
};
F.privateObserve <- function(agent) {
    // Compare after native ranking. Never wait, lock the turn or install a command.
    if (this.privateMode() != 3 || !this.Rollout.ServerOnline || this.isAirborneFallbackActive()) return;
    local a = agent.getActor(), p = this.Private;
    if (!this.privateControlled(a) || !a.isPlacedOnMap() || a.getActionPoints() <= 0) return;
    local now = ::Time.getExactTime();
    if (p.ShadowID >= 0 && now - p.ShadowStart < 2.0) return;
    local key = ::Time.getRound()+":"+a.getID()+":"+a.getActionPoints()+":"+a.getTile().ID+":"+a.getFatigue();
    if (p.LastKey == key) return;
    local best = null, score = 0;
    foreach (b in agent.m.Behaviors)
        if (b.getScore() > score) { best = b; score = b.getScore(); }
    if (best == null) return;
    local name = best.ClassName, x = -1, y = -1;
    try { if (best.m.Skill != null) name = best.m.Skill.getID(); } catch (ignored) {}
    try { if (best.m.TargetTile != null) { x = best.m.TargetTile.SquareCoords.X; y = best.m.TargetTile.SquareCoords.Y; } } catch (ignored) {}
    local req = ++this.PlanB.NextReqID;
    local raw = this.serializePublicLiveJsonStr(a, agent, false, req);
    if (raw == null || raw.len() < 16) return;
    p.LastKey = key;
    p.ShadowStart = now;
    p.ShadowID = req;
    ++p.ShadowSent;
    ::logInfo("[PrivatePB] shadow="+req+" state="+key+" A="+name+" x="+x+" y="+y);
    ::Time.scheduleEvent(::TimeUnit.Real, 1, function(tag) {
        if (F.Private.ShadowID != tag.reqId || F.privateMode() != 3) return;
        try { ::Tactical.State.m.TacticalScreen.m.JSHandle.asyncCall("bgpPlanBRequest", tag); }
        catch (err) { F.Private.ShadowID = -1; }
    }, {reqId=req,raw=raw});
};
