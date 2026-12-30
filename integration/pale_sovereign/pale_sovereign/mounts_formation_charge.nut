// A formation owns instructions, never a second charge or a second turn.
local S = ::PaleSovereign, M = S.Mounts, F = S.Flight, U = M.UI;
local Q = { Serial = 0 };
M.Formation <- Q;
local function session() { return M.Battle == null ? null : M.Battle.Formation; }
local function bar() { return ::Tactical.TurnSequenceBar; }
local function onMap(a) { return a != null && !::MSU.isNull(a) && a.isAlive() && !a.isDying() && a.isPlacedOnMap(); }
local function actor(id) { return U.unwrap(::Tactical.getEntityByID(id)); }
local function indexOf(id)
{
    foreach (i, a in bar().getCurrentEntities())
        if (a.getID() == id) return i;
    return -1;
}
local function controlled(a)
{
    return onMap(a) && a.isPlayerControlled() && a.getFaction() == ::Const.Faction.Player
        && bar().isHumanControlled(a) && !bar().m.IsOnAI && !bar().m.IsWaitingRound && !bar().m.IsSkippingRound
        && !("_isIgnored" in a.m && a.m._isIgnored) && a.getMoraleState() != ::Const.MoraleState.Fleeing;
}
local function reason(a, mode)
{
    if (!controlled(a)) return "不可指挥";
    if (indexOf(a.getID()) < 0 || a.isTurnDone()) return "本轮已结束";
    local st = M.getState(a);
    if (st == null || !st.Riding || st.Record.Dur <= 0) return "已下马";
    if (F.isFlyingMount(st.Mount.ID) != (mode != "ground") || F.isAirborne(a) != (mode != "ground"))
        return "地骑与飞行骑兵要分开编队，落地的飞行骑兵只能单骑冲锋";
    if (mode == "dive" && !F.canDiveChargeThisTurn(a)) return "本回合不可俯冲";
    local sk = a.getSkills().getSkillByID(M.ChargeID);
    if (sk == null || sk.m.SpectralPhase) return "缺少实体冲锋";
    local block = M.getChargeBlock(a);
    if (block != null) return block;
    if (a.getActionPoints() < sk.getActionPointCost() + a.getCurrentProperties().AdditionalActionPointCost) return "行动点不足";
    if (!sk.isAffordable()) return "骑手疲劳不足";
    return sk.isUsable() ? null : "冲锋不可用";
}
local function route(a, p, sk)
{
    local path = [], dangers = U.inspectPathHazards(a, p).hazards;
    foreach (tile in p.Path) path.push(tile.ID);
    local hover = "PostHoverTurns" in p ? p.PostHoverTurns : null;
    local zones = "Zones" in p ? p.Zones : 0;
    local risk = p.Hazard * 100 + (p.Brace ? 50 : 0) + (p.Startled ? 25 : 0) + zones * 5 + dangers.len() * 3 + (p.Turned ? 1 : 0);
    return { Target = p.Target.getID(), Land = p.Landing.ID, Path = path, Plan = p, Risk = risk,
        Costs = [sk.getActionPointCost() + a.getCurrentProperties().AdditionalActionPointCost, sk.getFatigueCost(), sk.getMountFatigueCost()],
        Threat = [p.Hazard, p.Brace ? 1 : 0, p.Startled ? 1 : 0, zones, hover != null && hover <= 0 ? 1 : 0],
        Terrain = dangers };
}
local function options(a, mode, enemies)
{
    local result = [], sk = a.getSkills().getSkillByID(M.ChargeID);
    foreach (t in enemies)
    {
        if (!onMap(t) || t.isAlliedWith(a) || !t.isAttackable() || t.isHiddenToPlayer() || !t.getTile().IsVisibleForPlayer
            || F.isAirborne(t) != (mode == "air") || a.getTile().getDistanceTo(t.getTile()) > sk.getMaxRange()
            || F.getChargeTargetBlock(a, t) != null) continue;
        // A waiting rider does not own the engine's IsVisibleForEntity mask yet.
        foreach (p in U.collectUniqueLandingPlans(sk.getPlans(t.getTile())))
            if (!("ChargeMode" in p) || p.ChargeMode == mode) result.push(route(a, p, sk));
    }
    return result;
}
local function sameRoute(p, old)
{
    if (old == null || p.Target != old.Target || p.Land != old.Land || p.Path.len() != old.Path.len()) return false;
    foreach (i, id in p.Path) if (id != old.Path[i]) return false;
    return true;
}
local function safe(p, old)
{
    foreach (i, value in p.Costs) if (value > old.Costs[i]) return false;
    foreach (i, value in p.Threat) if (value > old.Threat[i]) return false;
    foreach (label in p.Terrain) if (old.Terrain.find(label) == null) return false;
    return true;
}
local function match(row, old, limit = null)
{
    if (old != null)
        foreach (p in row.Options)
            if (sameRoute(p, old) && safe(p, old) && (limit == null || safe(p, limit))) return p;
    return null;
}
local function conflict(a, b, mode)
{
    if (a.Pick == null || b.Pick == null) return false;
    local earlier = a.Init == b.Init ? a.Index < b.Index : a.Init > b.Init;
    local first = earlier ? a.Pick : b.Pick, last = earlier ? b.Pick : a.Pick;
    return first.Land == last.Land || (mode != "dive" && last.Path.find(first.Land) != null);
}
local function compatible(row, others, mode)
{
    foreach (other in others) if (other != row && conflict(row, other, mode)) return false;
    return true;
}
local function linked(rows, leader)
{
    local seen = {}, queue = [leader];
    seen[leader] <- true;
    for (local i = 0; i < queue.len(); ++i)
    {
        local a = actor(queue[i]);
        foreach (r in rows)
            if (r.Block == null && !(r.ID in seen) && a.getTile().getDistanceTo(actor(r.ID).getTile()) == 1)
            {
                seen[r.ID] <- true;
                queue.push(r.ID);
            }
    }
    return seen;
}
local function selected(d)
{
    local rows = [];
    foreach (r in d.Rows) if (r.Selected && !r.Skip) rows.push(r);
    return rows;
}
local function number(d)
{
    local n = 0;
    foreach (r in d.Rows) r.Number = r.Selected ? ++n : 0;
}
local function refreshRow(r, mode, enemies)
{
    local a = actor(r.ID);
    r.Block = reason(a, mode);
    if (r.Block == null && (a.getTile().ID != r.From || M.getState(a).Record.UID != r.UID)) r.Block = "起点或坐骑已变";
    r.Options = r.Block == null ? options(a, mode, enemies) : [];
    if (r.Block == null && r.Options.len() == 0) r.Block = "没有本模式可冲的敌人";
}
local function defaultMode(a)
{
    if (!F.isAirborne(a)) return "ground";
    local sk = a.getSkills().getSkillByID(M.ChargeID);
    if (sk != null && !sk.m.SpectralPhase && options(a, "air", ::Tactical.Entities.getAllInstancesAsArray()).len() > 0)
        return "air";
    return F.canDiveChargeThisTurn(a) ? "dive" : "air";
}
Q.create <- function(a, mode)
{
    local d = { Round = ::Time.getRound(), Leader = a.getID(), Mode = mode, Phase = "single", Rows = [],
        Focus = a.getID(), Backup = false, Primary = null, Note = "", Revision = 0, Spent = [],
        Current = null, Completed = false, Waiting = null, Camera = null, Original = [] };
    local enemies = ::Tactical.Entities.getAllInstancesAsArray();
    foreach (i, w in bar().getCurrentEntities())
    {
        local u = U.unwrap(w);
        if (!onMap(u) || u.getFaction() != a.getFaction()) continue;
        local st = M.getState(u);
        if (st == null || !st.Riding) continue;
        local r = { ID = u.getID(), Name = u.getName(), Init = u.getTurnOrderInitiative(), Index = i, UID = st.Record.UID,
            From = u.getTile().ID, Number = 0, Options = [], Selected = u.getID() == d.Leader, Block = null,
            Pick = null, Alt = null, Locked = null, Old = null, Skip = false, Error = "", Reachable = false };
        refreshRow(r, mode, enemies);
        d.Rows.push(r);
    }
    d.Rows.sort(@(x,y) x.Init == y.Init ? x.Index <=> y.Index : y.Init <=> x.Init);
    local captain = null;
    foreach (r in d.Rows) if (r.ID == d.Leader) captain = r;
    if (captain != null && captain.Block != null)
        foreach (r in d.Rows) if (r.ID != d.Leader && r.Block == null) r.Block = "首骑无法出击";
    local connected = linked(d.Rows, d.Leader);
    foreach (r in d.Rows) r.Reachable = r.Block == null && r.ID in connected;
    d.Rows = d.Rows.filter(function(i,r) {
        if (r.ID == d.Leader || r.Reachable) return true;
        foreach (id, _ in connected) if (actor(id).getTile().getDistanceTo(actor(r.ID).getTile()) == 1) return true;
        return false;
    });
    number(d);
    return d;
};
local function findRow(d, id)
{
    foreach (r in d.Rows) if (r.ID == id) return r;
    return null;
}
// Reject impossible landing sets with augmenting paths before exploring corridor conflicts.
local augment = null;
augment = function(r, owners, visited, fixed, mode)
{
    foreach (p in r.Choices)
    {
        r.Pick = p;
        if (p.Land in visited || !compatible(r, fixed, mode)) continue;
        visited[p.Land] <- true;
        if (!(p.Land in owners) || augment(owners[p.Land], owners, visited, fixed, mode))
        {
            owners[p.Land] <- r;
            r.Pick = null;
            return true;
        }
    }
    r.Pick = null;
    return false;
}
local assign = null;
assign = function(rows, fixed, mode)
{
    if (rows.len() == 0) return true;
    local owners = {};
    foreach (r in rows) if (!augment(r, owners, {}, fixed, mode)) return false;
    local r = rows.pop();
    fixed.push(r);
    foreach (p in r.Choices)
    {
        r.Pick = p;
        if (compatible(r, fixed, mode) && assign(rows, fixed, mode)) return true;
    }
    fixed.pop();
    rows.push(r);
    r.Pick = null;
    return false;
}
local function recommend(d, id)
{
    local main = actor(id), rows = selected(d);
    if (!onMap(main)) return;
    d.Primary = id;
    foreach (r in rows)
    {
        r.Pick = null;
        r.Choices <- [];
        foreach (p in r.Options)
        {
            local dist = p.Plan.TargetTile.getDistanceTo(main.getTile());
            if (r.ID == d.Leader && p.Target != id) continue;
            local dir = actor(r.ID).getTile().getDirectionTo(p.Plan.TargetTile);
            local parallel = actor(d.Leader).getTile().getDirectionTo(main.getTile()) == dir;
            p.Rank <- (dist > 1 ? 10000000 + dist * 1000 : 0) + p.Risk * 10000 + (parallel ? 0 : 500) + (p.Target == id ? 100 : 0) - p.Plan.Score;
            r.Choices.push(p);
        }
        r.Choices.sort(@(x,y) x.Rank <=> y.Rank);
    }
    local work = clone rows;
    work.sort(@(x,y) y.Choices.len() <=> x.Choices.len());
    if (!assign(work, [], d.Mode))
        foreach (r in rows) r.Pick = r.Choices.len() ? r.Choices[0] : null;
}
local function validate(d)
{
    local rows = selected(d), draft = d.Phase == "draft";
    local ok = !draft || (rows.len() >= 3 && rows[0].ID == d.Leader);
    local connected = draft ? linked(rows, d.Leader) : null;
    foreach (r in d.Rows)
    {
        r.Error = "";
        if (!r.Selected || r.Skip) continue;
        if (r.Block != null) r.Error = r.Block;
        else if (draft && !(r.ID in connected)) r.Error = "与首骑断开";
        else if (draft && r.Init > findRow(d,d.Leader).Init) r.Error = "主动值高于首骑";
        else if (r.Pick == null) r.Error = "请选择目标和落点";
        else foreach (other in rows)
            if (other != r && conflict(r, other, d.Mode))
                r.Error = "与第 " + other.Number + " 骑" + (r.Pick.Land == other.Pick.Land ? "争用落点" : "路线互挡");
        if (r.Error != "") ok = false;
    }
    return ok;
}

// Reuse the native first-slot transition. CurrentEntities is a permutation of
// existing slots. Neither wait nor turn-end is involved in suspending a turn.
local function promote(d, id)
{
    local b = bar(), m = b.m, list = m.CurrentEntities;
    if (m.IsLocked || m.IsBattleEnded || m.IsInitNextRound || m.InShutdown || indexOf(id) < 0) return false;
    if (list[0].getID() == id) return true;
    if (m.OnNextTurnListener != null && !m.OnNextTurnListener()) return false;
    local next = actor(id);
    if (!next.isTurnStarted() && !next.isWaitActionSpent()) next.onBeforeActivation();
    if (m.IsLocked || indexOf(id) < 0) return false;
    // Place spent riders in order, then restore every unspent slot relative
    // to its surviving neighbours, including a failed first-slot activation.
    local order = [id];
    foreach (sid in d.Spent) if (sid != id) order.push(sid);
    if (d.Waiting != null && d.Waiting != id && d.Spent.find(d.Waiting) == null && indexOf(d.Waiting) >= 0)
    {
        local w = list.remove(indexOf(d.Waiting)), at = list.len();
        foreach (i, a in list)
            if (d.Original.find(a.getID()) != null && d.Original.find(a.getID()) > d.Original.find(d.Waiting))
            {
                at = i;
                break;
            }
        list.insert(at, w);
    }
    for (local i = order.len() - 1; i >= 0; --i)
    {
        local at = indexOf(order[i]);
        if (at >= 0) list.insert(0, list.remove(at));
    }
    m.IsLocked = true;
    m.JSHandle.call("clear", null);
    b.reloadVisibleEntities();
    return true;
}
local function reset(clearLanding = true)
{
    if (session() == null) return;
    M.Battle.Formation = null;
    U.clearChargeHover(true, clearLanding);
    ::Tactical.State.m.TacticalScreen.m.JSHandle.asyncCall("paleFormation", null);
}
Q.clear <- reset;
local function executing()
{
    local d = session();
    return d != null && d.Phase != "single" && d.Phase != "draft";
}
local function depart(d, r)
{
    local a = actor(r.ID), p = r.Pick;
    if (indexOf(r.ID) != 0 || reason(a, d.Mode) != null || p == null) return false;
    local sk = a.getSkills().getSkillByID(M.ChargeID), t = actor(p.Target);
    if (!onMap(t) || t.isHiddenToPlayer() || !t.getTile().IsVisibleForPlayer || t.isAlliedWith(a)
        || a.getTile().ID != r.From || M.getState(a).Record.UID != r.UID || F.getChargeTargetBlock(a,t) != null) return false;
    local tile = t.getTile(), ok = false;
    sk.m.PreferredLanding = p.Land;
    try
    {
        local plan = sk.getPlan(tile), found = plan == null ? null : route(a,plan,sk);
        if (plan != null && (!("ChargeMode" in plan) || plan.ChargeMode == d.Mode)
            && sameRoute(found, p) && safe(found, p)
            && sk.isUsable() && sk.isAffordable() && sk.isUsableOn(tile))
        {
            d.Phase = "charging";
            d.Current = r.ID;
            d.Completed = false;
            ok = sk.use(tile);
        }
    }
    catch (e) { sk.m.PreferredLanding = null; throw e; }
    sk.m.PreferredLanding = null;
    if (!ok) return false;
    M.Battle.FormationStarts[r.ID] <- d.Round;
    d.Spent.push(r.ID);
    d.Waiting = null;
    d.Rows.remove(0);
    if (onMap(a)) bar().updateEntity(r.ID);
    Q.show(d);
    return true;
}
local finishCharge = M.endCharge;
M.endCharge = function(c)
{
    local d = session(), owned = d != null && d.Phase == "charging" && M.Battle.Charge == c
        && c != null && c.Rider.getID() == d.Current && d.Round == ::Time.getRound();
    finishCharge.call(this, c);
    if (owned && session() == d && M.Battle.Charge == null) d.Completed = true;
};
local function logSkip(r, why)
{
    ::Tactical.EventLog.log("编队冲锋 · " + r.Name + " 未出发，保留原行动位（" + why + "）");
}
local function finish(d)
{
    foreach (id in d.Spent) if (indexOf(id) >= 0)
    {
        if (!promote(d, id)) return;
        break;
    }
    reset();
}
local function review(d)
{
    local enemies = ::Tactical.Entities.getAllInstancesAsArray(), kept = [];
    foreach (r in d.Rows)
    {
        refreshRow(r, d.Mode, enemies);
        r.Pick = match(r, r.Locked);
        r.Old = r.Locked;
        if (!r.Skip && r.Pick != null && compatible(r, kept, d.Mode)) kept.push(r);
        else r.Pick = null;
    }
    foreach (r in d.Rows)
    {
        if (r.Pick != null || r.Skip || r.Block != null) continue;
        r.Pick = match(r, r.Alt, r.Locked);
        if (r.Pick != null && compatible(r, kept, d.Mode)) kept.push(r);
        else r.Pick = null;
    }
    while (d.Rows.len() && (d.Rows[0].Skip || d.Rows[0].Block != null))
    {
        local gone = d.Rows.remove(0);
        logSkip(gone, gone.Skip ? "放弃" : gone.Block);
    }
    if (!d.Rows.len()) return finish(d);
    local next = d.Rows[0];
    if (next.Pick == null)
    {
        d.Phase = "pause";
        d.Focus = next.ID;
        d.Note = "原路线失效或风险提高。点行改派，或保留原行动位。";
        foreach (r in d.Rows)
        {
            r.Skip = r.Block != null;
            r.Saved <- r.Pick;
            r.SavedSkip <- r.Skip;
        }
        return Q.show(d);
    }
    if (promote(d, next.ID))
    {
        d.Waiting = next.ID;
        d.Phase = "activating";
        Q.show(d);
    }
}
Q.tick <- function(ts)
{
    local d = session(), b = bar();
    if (d == null) return;
    if (d.Round != ::Time.getRound() || ts.m.IsBattleEnded || ts.m.IsAutoRetreat || ts.isBattleEnded() || b.m.IsBattleEnded)
        return reset();
    if (!executing())
    {
        if (ts.m.SelectedSkillID != M.ChargeID || ts.getCurrentActionState() != ::Const.Tactical.ActionState.SkillSelected
            || indexOf(d.Leader) != 0 || !controlled(actor(d.Leader))) return reset();
    }
    if (d.Phase == "single") return;
    if (d.Phase == "pause" && (indexOf(d.Current) != 0 || !controlled(actor(d.Current)))) return reset();
    if (d.Phase == "draft" || d.Phase == "pause") return Q.project(d);
    if (ts.isPaused() || b.m.IsLocked || M.Battle.Charge != null || M.Battle.Reaction != null
        || ::Tactical.getNavigator().IsTravelling || ::Time.hasEventScheduled(::TimeUnit.Virtual)) return;
    local a = U.unwrap(b.getActiveEntity());
    if (!controlled(a)) return reset();
    if (a.getSkills().isBusy() || a.isPlayingRenderAnimation()) return;
    if (d.Phase == "activating")
    {
        if (d.Waiting != a.getID()) return reset();
        if (depart(d, d.Rows[0])) return;
        logSkip(d.Rows.remove(0), "行动开始后不再满足条件");
        d.Phase = "review";
    }
    if (d.Phase == "charging")
    {
        if (!d.Completed || a.getID() != d.Current) return reset();
        d.Phase = "review";
    }
    if (d.Phase == "review") review(d);
};
local function confirm(d)
{
    if (bar().m.IsLocked || ::Tactical.State.isPaused() || M.Battle.Charge != null
        || ::Tactical.getNavigator().IsTravelling || M.Battle.Reaction != null) return;
    local first = d.Phase == "draft", enemies = ::Tactical.Entities.getAllInstancesAsArray();
    if (first && (indexOf(d.Leader) != 0 || ::Tactical.State.m.SelectedSkillID != M.ChargeID)) return reset();
    local changed = false;
    foreach (r in d.Rows)
    {
        if (!r.Selected || r.Skip) continue;
        refreshRow(r, d.Mode, enemies);
        if (first && r.Block == null)
        {
            local init = actor(r.ID).getTurnOrderInitiative();
            changed = changed || init != r.Init || r.Index != indexOf(r.ID);
            r.Init = init;
            r.Index = indexOf(r.ID);
        }
        r.Pick = match(r, r.Pick);
        if (r.Alt != null && match(r, r.Alt) == null) { r.Alt = null; changed = true; }
    }
    if (changed && first)
    {
        d.Rows.sort(@(x,y) x.Init == y.Init ? x.Index <=> y.Index : y.Init <=> x.Init);
        number(d);
    }
    if (changed || !validate(d))
    {
        d.Note = "顺序或路线有变，请重新核对。";
        return Q.show(d);
    }
    foreach (r in d.Rows) if (!r.Skip) r.Locked = r.Pick;
    d.Backup = false;
    if (!first)
    {
        d.Phase = "review";
        return Q.show(d);
    }
    d.Rows = selected(d);
    foreach (u in bar().getCurrentEntities()) d.Original.push(u.getID());
    d.Phase = "starting";
    ::Tactical.State.cancelEntitySkill(actor(d.Leader));
    U.clearChargeHover(true, true);
    if (!depart(d,d.Rows[0])) reset();
}
local function choose(d, id)
{
    local r = findRow(d, d.Focus);
    if (r == null || !r.Selected || r.Block != null) return;
    foreach (p in r.Options) if (p.Target == id)
    {
        if (d.Backup) r.Alt = p;
        else if (d.Phase == "draft" && d.Primary == null && r.ID == d.Leader) recommend(d, id);
        else
        {
            r.Pick = p;
            r.Skip = false;
            local group = selected(d);
            foreach (choice in r.Options)
            {
                if (choice.Target != id) continue;
                r.Pick = choice;
                if (compatible(r,group,d.Mode)) break;
                r.Pick = p;
            }
            if (r.ID == d.Leader) d.Primary = id;
        }
        return;
    }
    d.Note = "该骑无法按本队模式冲击此目标。";
}
Q.act <- function(cmd, value, revision)
{
    local d = session();
    if (d == null || d.Round != ::Time.getRound() || d.Revision != revision || (executing() && d.Phase != "pause")) return;
    d.Note = "";
    local r = findRow(d, d.Focus), row = findRow(d, value);
    if (cmd == "single" && !executing())
    {
        local leader = actor(d.Leader);
        d = Q.create(leader, defaultMode(leader));
        M.Battle.Formation = d;
    }
    else if (cmd == "draft" && d.Phase == "single") d.Phase = "draft";
    else if (cmd == "mode" && d.Phase == "draft" && d.Mode != "ground")
    {
        d = Q.create(actor(d.Leader), d.Mode == "air" ? "dive" : "air");
        M.Battle.Formation = d;
        d.Phase = "draft";
    }
    else if (cmd == "toggle" && d.Phase == "draft" && row != null && row.ID != d.Leader && (row.Reachable || row.Selected))
    {
        row.Selected = !row.Selected;
        d.Focus = row.Selected ? row.ID : d.Leader;
        if (!row.Selected) { row.Pick = null; row.Alt = null; }
        number(d);
        d.Backup = false;
        if (d.Primary == null) d.Focus = d.Leader;
    }
    else if (cmd == "focus" && row != null && row.Selected) { d.Focus = row.ID; d.Backup = false; }
    else if (cmd == "backup" && d.Phase == "draft" && r.ID != d.Leader) d.Backup = !d.Backup;
    else if (cmd == "erase" && d.Phase == "draft") { r.Alt = null; d.Backup = false; }
    else if (cmd == "recommend" && d.Phase == "draft" && d.Primary != null) recommend(d, d.Primary);
    else if (cmd == "target" && d.Phase != "single") choose(d, value);
    else if ((cmd == "cycle" || cmd == "land") && d.Phase != "single")
    {
        local old = d.Backup ? r.Alt : r.Pick;
        if (old != null)
        {
            local pool = r.Options.filter(@(i,p) p.Target == old.Target);
            local i = pool.find(old);
            if (i != null) foreach (j,p in pool)
                if (cmd == "cycle" ? j == (i + value + pool.len()) % pool.len() : p.Land == value)
                {
                    if (d.Backup) r.Alt = p;
                    else { r.Pick = p; r.Skip = false; }
                    break;
                }
        }
    }
    else if (cmd == "skip" && d.Phase == "pause" && row != null && row.Block == null) row.Skip = !row.Skip;
    else if (cmd == "undo" && d.Phase == "pause")
        foreach (x in d.Rows) { x.Pick = x.Saved; x.Skip = x.SavedSkip; }
    else if ((cmd == "go" || cmd == "rest") && d.Phase != "single")
    {
        if (cmd == "rest" && d.Phase == "pause")
            foreach (x in d.Rows) if (x.Pick == null) x.Skip = true;
        return confirm(d);
    }
    Q.show(d);
};

// Read-only forecast. The real push resolver can inflict fatigue or unseat a rider.
local function forecast(d, row)
{
    local pick = row.Pick, t = actor(pick.Target), a = actor(row.ID);
    if (M.getState(a).Family.ID=="mammoth")
    {
        local F=::PaleSovereign.FH, predicted=F.mammothLine(a,t,pick.Plan.Landing,true);
        local note=F.mammothPreview(a,t,pick.Plan.Landing);
        foreach (r in d.Rows)
            if (r.Selected && !r.Skip && r.Number>row.Number && r.Pick!=null && (r.Pick.Path.find(predicted.End.ID)!=null || r.Pick.Target==pick.Target))
                note+="，第 "+r.Number+" 骑需复核落点";
        return "第 "+row.Number+" 骑　"+note;
    }
    local n = M.getState(a).Family.Charge.Push, props = t.getCurrentProperties();
    if (n <= 0 || props.IsRooted || props.IsImmuneToKnockBackAndGrab || M.hasPhysicalMount(t)) return "";
    local start = t.getTile(), tile = start, dir = pick.Plan.Landing.getDirectionTo(start);
    for (local i = 0; i < n; ++i)
    {
        local was = tile;
        foreach (off in (n == 1 ? [0,5,1] : [0]))
        {
            local way = (dir + off) % 6;
            if (!tile.hasNextTile(way)) continue;
            local dest = tile.getNextTile(way);
            if (!dest.IsVisibleForPlayer) return "击退方向超出视野";
            if (!dest.IsEmpty || dest.Level - tile.Level > 1) continue;
            tile = dest;
            break;
        }
        if (tile == was) break;
    }
    if (tile.ID == start.ID) return "";
    local warning = "";
    foreach (r in d.Rows)
    {
        if (!r.Selected || r.Skip || r.Number <= row.Number || r.Pick == null) continue;
        local why = "";
        if (r.Pick.Path.find(tile.ID) != null) why = "路线可能受阻";
        else if (r.Pick.Target == pick.Target)
        {
            local u = actor(r.ID);
            if (u.getTile().getDistanceTo(tile) > M.chargeRange(M.getState(u),u) + 1) why = "超出范围";
            else if (r.Pick.Plan.Landing.getDistanceTo(tile) != 1) why = "需换落点";
            else why = "须复核方向";
        }
        if (why != "") warning += " " + r.Number + "骑" + why;
    }
    return warning == "" ? "" : "若第" + row.Number + "骑击退" + tile.getDistanceTo(start) + "格，" + warning;
}
local function describe(p)
{
    return p == null ? "" : p.Plan.Target.getName() + " · " + U.dirLabel(p.Plan.TargetTile.getDirectionTo(p.Plan.Landing)) + "侧";
}
local function point(tile) { return { x = tile.Pos.X, y = tile.Pos.Y }; }
local function line(a, p)
{
    local path = [point(a.getTile())];
    foreach (t in p.Plan.Path) path.push(point(t));
    return path;
}
Q.project <- function(d)
{
    local cam = ::Tactical.getCamera(), size = ::Settings.getVideoMode();
    local p = cam.screenToWorld(0,0), corner = cam.screenToWorld(size.Width, size.Height);
    if (d.Camera != null && d.Camera.x == p.X && d.Camera.y == p.Y && d.Camera.right == corner.X && d.Camera.bottom == corner.Y) return;
    d.Camera = { x = p.X, y = p.Y, right = corner.X, bottom = corner.Y };
    ::Tactical.State.m.TacticalScreen.m.JSHandle.asyncCall("paleFormationCamera", d.Camera);
};
Q.show <- function(d)
{
    local single = d.Phase == "single", draft = d.Phase == "draft", pause = d.Phase == "pause";
    local dto = { phase = d.Phase, mode = d.Mode, focus = d.Focus, backup = d.Backup, note = d.Note, rows = [],
        ready = 0, count = 0, valid = (draft || pause) && validate(d), warnings = [], targets = [], lands = [],
        lead = d.Leader, rev = ++Q.Serial, done = d.Spent.len(), detail = "", massModPct = 0, massLabel = "" };
    d.Revision = dto.rev;
    foreach (r in d.Rows)
    {
        if (r.Reachable) ++dto.ready;
        if (r.Selected && !r.Skip) ++dto.count;
        local a = actor(r.ID);
        local out = { id = r.ID, name = r.Name, init = r.Init, number = r.Number, active = r.Selected, skip = r.Skip,
            reason = r.Block != null ? r.Block : r.Error, allowed = r.Reachable, target = "", backup = "", path = [], old = [], pos = null };
        dto.rows.push(out);
        if (single || (!draft && !pause) || !onMap(a) || r.Block != null) continue;
        if (r.Reachable && r.Block == null)
        {
            if (!r.Selected && d.Primary != null)
            {
                local group = selected(d);
                local fits = false;
                foreach (p in r.Options)
                {
                    r.Pick = p;
                    if (compatible(r,group,d.Mode)) { fits = true; break; }
                }
                r.Pick = null;
                if (!fits) out.reason = "现有路线阻塞";
                else out.pos = point(a.getTile());
            }
            else out.pos = point(a.getTile());
        }
        if (!r.Selected) continue;
        local p = r.Pick;
        if (r.Alt != null && draft) out.backup = describe(r.Alt);
        if (pause && r.Old != null && (p == null || !sameRoute(p,r.Old))) out.old = line(a, r.Old);
        if (p != null && !r.Skip)
        {
            out.target = describe(p);
            out.path = line(a,p);
            local warn = forecast(d, r);
            if (warn != "") dto.warnings.push(warn);
        }
        if (d.Focus != r.ID) continue;
        if (d.Backup) p = r.Alt;
        local seen = {};
        foreach (opt in r.Options)
        {
            if (!(opt.Target in seen))
            {
                seen[opt.Target] <- true;
                dto.targets.push({ id = opt.Target, name = opt.Plan.Target.getName(), current = p != null && p.Target == opt.Target });
            }
            if (p != null && p.Target == opt.Target) dto.lands.push({ id = opt.Land, name = U.dirLabel(opt.Plan.TargetTile.getDirectionTo(opt.Plan.Landing)) + "侧", current = p.Land == opt.Land });
        }
        if (p == null) continue;
        if (d.Backup) out.path = line(a,p);
        local plan = p.Plan;
        dto.massModPct = plan.Ram.MassModPct;
        dto.massLabel = M.collisionText(dto.massModPct);
        dto.detail = p.Costs[0] + "行动点 · 骑手疲劳 " + p.Costs[1] + " · 坐骑疲劳 " + p.Costs[2]
            + "\n" + plan.Distance + " 格 · 冲撞 " + plan.Ram.Total + " · 武器命中 " + M.getChargeWeaponHitchance(a,plan.Target,plan) + "%";
        if (plan.Brace)
        {
            dto.detail += " · 迎刺命中后 " + plan.Braced.Total;
            if (plan.Braced.MassModPct != dto.massModPct && plan.Braced.MassModPct < 0)
                dto.detail += "（" + M.collisionText(plan.Braced.MassModPct) + "）";
        }
        if (plan.Hazard)
        {
            dto.detail += " · 矛墙 ×" + plan.Hazard;
            if (F.resistsWallRepel(a,d.Mode)) dto.detail += "（2.00 倍伤害，不会被逼退）";
        }
        if (p.Threat[3]) dto.detail += " · 途经控制区 " + p.Threat[3];
        if (p.Threat[4]) dto.detail += " · 滞空不足，有坠落风险";
        if (d.Mode == "dive") dto.detail += " · 俯冲后落地";
        foreach (label in p.Terrain) dto.detail += " · " + label;
    }
    if (draft || pause)
    {
        U.clearChargeHover(true,true);
        ::Tactical.getHighlighter().clear();
    }
    ::Tactical.State.m.TacticalScreen.m.JSHandle.asyncCall("paleFormation", dto);
    if (draft || pause) { d.Camera = null; Q.project(d); }
};
local function guard(fn)
{
    try { fn(); }
    catch (e)
    {
        ::logError("[PaleFormation] " + e);
        reset();
    }
}
local function input(cmd, value = 0)
{
    local d = session();
    if (d != null) guard(@() Q.act(cmd, value, d.Revision));
}
local function back()
{
    local d = session();
    if (d == null || d.Phase == "single") return false;
    input(d.Phase == "draft" ? "single" : "undo");
    return true;
}
S.Mod.hook("scripts/ui/screens/tactical/tactical_screen", function(q)
{
    q.onPaleFormation <- function(data)
    {
        guard(@() Q.act(data.cmd, data.value.tointeger(), data.rev.tointeger()));
    };
});
S.Mod.hook("scripts/skills/actives/pale_mounted_charge", function(q)
{
    q.onTargetSelected = @(__original) function(tile)
    {
        if (session() == null || session().Phase == "single") return __original(tile);
    };
});
S.Mod.hook("scripts/ui/screens/tactical/modules/turn_sequence_bar/turn_sequence_bar", function(q)
{
    q.onEntityClicked = @(__original) function(id)
    {
        local d = session();
        if (d != null && (d.Phase == "pause" || d.Phase == "draft")) return input("focus", id);
        return __original(id);
    };
    q.initNextTurn = @(__original) function(force = false)
    {
        if (executing())
        {
            if (!force) return;
            reset();
        }
        return __original(force);
    };
    foreach (name in ["initNextTurnBecauseOfWait","onEndTurnAllButtonPressed","onOpenInventoryButtonPressed",
        "onWaitTurnAllButtonPressed","onAIButtonPressed","onShieldWallButtonPressed","onIgnoreButtonPressed","RF_onWaitTurnAllButtonPressed"])
        if (name in q) q[name] = @(__original) function(...)
        {
            if (executing()) return;
            local args = [this]; args.extend(vargv);
            return __original.acall(args);
        };
});
S.Mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.onBeforeActivation = @(__original) function()
    {
        if (M.Battle != null && this.isTurnStarted() && this.getID() in M.Battle.FormationStarts
            && M.Battle.FormationStarts[this.getID()] == ::Time.getRound()) return;
        return __original();
    };
});
S.Mod.hook("scripts/states/tactical_state", function(q)
{
    q.setActionStateBySkill = @(__original) function(a, sk)
    {
        if (executing()) return;
        reset();
        local result = __original(a,sk);
        if (this.m.SelectedSkillID == M.ChargeID && sk.getID() == M.ChargeID && !sk.m.SpectralPhase && controlled(a))
            guard(function() {
                local d = Q.create(a, defaultMode(a));
                M.Battle.Formation = d;
                Q.show(d);
            });
        return result;
    };
    q.executeEntitySkill = @(__original) function(a,tile)
    {
        if (executing() || (session() != null && session().Phase == "draft")) return;
        reset(false);
        return __original(a,tile);
    };
    q.onMouseInput = @(__original) function(mouse)
    {
        local d = session();
        if (d != null && d.Phase != "single" && mouse.getState() == 1 && (mouse.getID() == 1 || mouse.getID() == 2) && !this.isPaused())
        {
            if (mouse.getID() == 2) return back();
            if (d.Phase != "draft" && d.Phase != "pause") return true;
            local tile = ::Tactical.getTile(::Tactical.screenToTile(mouse.getX(), mouse.getY()));
            if (tile != null && tile.IsOccupiedByActor)
            {
                local id = tile.getEntity().getID(), row = findRow(d, id);
                input(row == null ? "target" : (row.Selected ? "focus" : "toggle"), id);
            }
            return true;
        }
        return __original(mouse);
    };
    q.onKeyInput = @(__original) function(key)
    {
        if (session() != null && session().Phase != "single" && !this.isPaused())
        {
            if (key.getKey() == 41) { if (key.getState() == 0) back(); return true; }
            if (executing()) return true;
        }
        return __original(key);
    };
    q.updateCurrentEntity = @(__original) function()
    {
        if (!executing()) return __original();
        local a = bar().getActiveEntity();
        if (a != null && !this.isPaused()) a.onUpdate();
    };
    q.onUpdate = @(__original) function()
    {
        local result = __original();
        if (session() != null) { local ts = this; guard(@() Q.tick(ts)); }
        return result;
    };
    q.onBattleEnded = @(__original) function(...)
    {
        reset();
        local args = [this]; args.extend(vargv);
        return __original.acall(args);
    };
});
