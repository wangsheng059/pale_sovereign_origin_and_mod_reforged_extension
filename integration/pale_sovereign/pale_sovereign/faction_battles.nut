local S = ::PaleSovereign, F = S.FH, C = ::Conquest, M = S.Mounts;

F.waveBudget <- function( players, allies, pets, enemies, reserved = 8, legal = 32 )
{
    local room = ::Math.max(0,56 - players - allies - pets - ::Math.max(8,reserved));
    local count = ::Math.max(0,::Math.min(32,::Math.min(legal,::Math.min(room,enemies))));
    local fallback = count < 8 && enemies > 0;
    if (fallback) count = ::Math.min(room,::Math.max(0,::Math.min(legal,::Math.min(12,enemies))));
    return { First = count, PlanA = fallback || count < enemies || players + allies + pets + enemies > 57, Soft = room };
};
F.waveSeats <- function(live,reserve,waiting,open,empty)
{
    if (!empty && live>=46) return 0;
    return ::Math.max(0,::Math.min(12,::Math.min(waiting,::Math.min(open,57-live-reserve))));
};
F.optionalSeat <- function(n=1)
{
    local b=this.Active;
    if (b==null || b.Completed) return true;
    local keep=b.PendingWaves.len()>0?1:0;
    return this.activeCount()+b.Reserved.len()+keep+n<=57;
};
F.battleSession <- function( uid, h, role, team, group = null )
{
    local scene = h.Kind == "court" ? "court" : (h.Kind == "north" ? "citadel" : (h.Kind == "south" ? "city" : "aerie"));
    if (this.isFrontier(h.Kind)) scene=h.Kind;
    return { UID = uid, Hub = h.UID, Epoch = h.Epoch, Kind = role, Team = team, Group = group, Scene = scene,
        PendingWaves = [], Waiting = {}, Actors = {}, Outcomes = {}, Enlisted = {}, PlanA = false, Blocked = 0,
        Round = 0, Next = 2, Reserved = {}, InWave = false, Started = false, Completed = false, Unresolved = false, Disengaged = false,
        Mist = false, BatReserve = 0, BatUsed = 0, BatActors = [], Deferred = [], Additional = {}, Exchanged = false, ThreeWay = false };
};
F.playerCount <- function()
{
    local n = 0;
    foreach (a in ::World.getPlayerRoster().getAll())
        if (a != null && !::MSU.isNull(a) && a.isAlive() && a.getPlaceInFormation() >= 0 && a.getPlaceInFormation() < 18) ++n;
    return n;
};
F.battleList <- function( h )
{
    if (this.occupied(h)) return this.occupiers(h);
    local out = [];
    foreach (u in h.Roster)
        if (this.present(h,u)) out.push(u);
    return out;
};
F.preflight <- function( site, r )
{
    local h = this.of(site);
    if (h == null || r.Defense) return true;
    if (this.Active != null || h.Destroyed || h.Frozen && !this.occupied(h) || h.Epoch != r.ExpectedEpoch) return false;
    // An occupied citadel without a recorded garrison falls back to the ordinary town defense.
    if (this.battleList(h).len() == 0) return h.Frozen;
    r.FH_Hub <- h.UID;
    return true;
};
F.lockBats <- function( h, b )
{
    if (h.Kind != "court" || !this.operating(h,0) || !S.Flight.isEnabled()) return;
    local n = ::Math.min(4,this.available(h,"BatBrood",true)/4);
    if (n <= 0) return;
    if (this.reserve(h,"bats." + b.UID,{ BatBrood = n * 4 },true)) b.BatReserve = n;
};
F.closeBats <- function( b )
{
    if (b.BatReserve <= 0) return;
    local h = this.getHub(b.Hub);
    if (h != null && b.Epoch == h.Epoch)
    {
        if (b.BatUsed == 0) this.cancel(h, "bats." + b.UID);
        else this.commit(h, "bats." + b.UID, { BatBrood = b.BatUsed * 4 }, "bat_summon");
    }
    b.BatReserve = 0;
};
F.prepareWaves <- function( h, b, troops, players, allies, pets, legal = 32 )
{
    local garrison=h!=null && "Kind" in b && (b.Kind=="location" || b.Kind=="assault");
    local plan=garrison ? {First=troops.len(),PlanA=troops.len()>32 || players+allies+pets+troops.len()>48}
        : this.waveBudget(players,allies,pets,troops.len(),8,legal);
    b.PlanA=b.PlanA || plan.PlanA;
    if (garrison && "Insider" in b) this.orderReserve(h,troops,24);
    local ready = [];
    foreach (i,t in troops)
    {
        local key = t.FH_UnitUID;
        b.Enlisted[key] <- true;
        if (garrison && "Insider" in b && i>=24) b.Insider[key] <- true;
        if (i < plan.First) ready.push(t);
        else { b.PendingWaves.push(t); b.Waiting[key] <- true; }
    }
    foreach (t in troops)
        if (plan.First>0 && t.FH_Profile.Role == "goblin_arch_shaman_boss") { this.lockBats(h,b); break; }
    return ready;
};
F.deploy <- function( s, r, p )
{
    local h = this.of(s);
    if (r.Defense) return false;
    if (h == null || h.Frozen && this.battleList(h).len() == 0) return this.townDefense(s,p);
    local b = this.battleSession(r.BattleUID,h,"assault",::Const.Faction.Enemy);
    local troops = [];
    foreach (u in this.battleList(h)) troops.push(this.troop(h.Frozen ? this.getHub(u.SourceHubUID) : h,u,b.Team));
    local watch=this.citadelWatch(h);
    if (watch!=null)
    {
        local source=this.getHub(watch.Source);
        b.Watch <- watch.UID;
        foreach (u in watch.Members) if (u.Alive) troops.push(this.troop(source,u,b.Team));
    }
    this.Active = b;
    this.observe(h,this.takeSample());
    if (this.gateReady(h) && troops.len()>24) b.Insider <- {};
    p.Entities = this.prepareWaves(h,b,troops,this.playerCount(),0,0);
    if (p.Entities.len()==0) { this.cancelBattle(r);return false; }
    p.FH_SiegeBossInjected <- true;
    p.FH_Scene <- b.Scene;
    return true;
};
F.cancelBattle <- function( r )
{
    if (this.Active == null || this.Active.UID != r.BattleUID) return;
    this.closeBats(this.Active);
    this.Active = null;
};
F.activeCount <- function()
{
    local n = 0;
    foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        if (a != null && !::MSU.isNull(a) && a.isAlive() && !a.isDying() && a.isPlacedOnMap()) ++n;
    return n;
};
F.openTile <- function( tile )
{
    if (tile == null || !tile.IsEmpty || tile.IsOccupiedByActor || tile.Type == ::Const.Tactical.TerrainType.Impassable
        || tile.Type == ::Const.Tactical.TerrainType.DeepWater || this.Active != null && tile.ID in this.Active.Reserved) return false;
    if (tile.Properties.Effect != null && tile.Properties.Effect.Type == "fire") return false;
    return true;
};
F.edgeSlots <- function( expanded )
{
    local size = ::Tactical.getMapSize(), seats = [], friends = ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player);
    for (local x = size.X - 2; x >= (expanded ? 1 : ::Math.max(1,size.X-4)); --x)
    for (local y = 1; y < size.Y-1; ++y)
    {
        if (expanded && x>3 && x<size.X-4 && y>3 && y<size.Y-4) continue;
        local tile = ::Tactical.getTileSquare(x,y);
        if (!this.openTile(tile)) continue;
        local safe = false;
        for (local i=0;i<6;++i)
            if (tile.hasNextTile(i) && ::Math.abs(tile.getNextTile(i).Level - tile.Level) <= 1 && tile.getNextTile(i).Type != ::Const.Tactical.TerrainType.Impassable && tile.getNextTile(i).Type != ::Const.Tactical.TerrainType.DeepWater) { safe = true; break; }
        if (!safe) continue;
        foreach (a in friends)
            if (a != null && !::MSU.isNull(a) && a.isPlacedOnMap() && a.getTile().getDistanceTo(tile) < (expanded ? 2 : 3)) { safe = false; break; }
        if (safe) seats.push(tile);
    }
    return seats;
};
F.findUnit <- function( hubID, key, group = "" )
{
    local h = this.getHub(hubID);
    if (h == null) return null;
    if (this.D.Encounter!=null)
        foreach (u in this.D.Encounter.Units)
            if (u.UID==key && "Role" in u) return u;
    if (group != "" && group in this.D.Parties)
        foreach (u in this.D.Parties[group].Members) if (u.UID == key) return u;
    foreach (u in h.Roster) if (u.UID == key) return u;
    foreach (other in this.D.Hubs)
        if ("Occupiers" in other) foreach (u in other.Occupiers) if (u.UID == key) return u;
    if ("Front" in this.D) foreach (r in this.D.Front.Camps)
        if (r.Home==hubID) foreach (u in r.Members) if (u.UID==key) return u;
    foreach (g in this.D.Parties)
        foreach (u in g.Members) if (u.UID == key) return u;
    return null;
};
F.applyRecord <- function( a, u, d, st )
{
    if (u == null) return;
    if (d.Kind=="court" && this.D.Day<this.D.Court.AlertUntil && !a.getFlags().has("FH_Alert"))
    {
        local home=this.getHub("court");
        if (home.Roster.find(u)!=null)
        {
            a.getBaseProperties().Bravery+=10;
            a.getBaseProperties().Initiative+=10;
            a.getFlags().set("FH_Alert",true);
        }
    }
    local ratio = @(x,r) ::Math.max(0,::Math.floor((x*r+999)/1000).tointeger());
    a.setHitpoints(::Math.max(1,ratio(a.getHitpointsMax(),u.HP)));
    foreach (row in [[::Const.ItemSlot.Head,u.Head],[::Const.ItemSlot.Body,u.Body]])
    {
        local it = a.getItems().getItemAtSlot(row[0]);
        if (it == null) continue;
        local limit = ::Math.min(row[1],1000-d.Penalty);
        it.setCondition(ratio(it.getConditionMax(),limit));
    }
    if (st != null && st.Riding && st.Record != null)
    {
        local rec = st.Record;
        rec.Dur = ::Math.max(1, ratio(rec.DurMax,u.Durability));
        if (rec.Armor != null && rec.Armor in M.Armors)
            rec.ArmorVal = ratio(M.Armors[rec.Armor].Armor,u.ArmorHP);
    }
    a.getSkills().update();
};
F.approveActor <- function( actor, d )
{
    local a = actor instanceof ::WeakTableRef ? actor.get() : actor;
    if (a == null || ::MSU.isNull(a) || !a.isAlive()) return false;
    if (a.m.PaleApprovedMountID != null) return true;
    local m = d.Mount, armor = d.Armor, unit = this.findUnit(d.SourceHubUID,d.UnitUID);
    local st = M.getState(a);
    if (m != "" && (!(m in M.Mounts) || !M.Enemies.isEnemyMountsEnabled() && !("Friendly" in d) && d.Role != "grandmaster" || M.getEffectiveMountProps(m).LimitWeight && M.getWeight(a)>30)) m = "";
    if (st != null && st.Riding && st.Mount.ID != m) { M.detach(a); st = null; }
    if (m != "" && (st == null || !st.Riding))
    {
        local opts={Source="enemy",FactoryGiven=true,Champ=M.Enemies.bloodlineFor(a,d.Role,d),
            TraitChampion=d.Champion || a.m.IsMiniboss};
        if (unit!=null && "MountTraits" in unit && m in unit.MountTraits) opts.Traits <- unit.MountTraits[m];
        if (d.Role=="barbarian_khan_boss" && m=="war_mammoth") opts.Traits <- "siege_tusks";
        local rec = M.newRecord(m,opts);
        if (armor != "" && armor in M.Armors && M.checkArmor(m,armor) == null) M.putArmor(rec,M.newArmorRecord(armor,{ Source = "enemy" }));
        if (!d.Boss && !a.getSkills().hasSkill("perk.pale_mounted_combat"))
            this.giveSkill(a,"perks/perk_pale_mounted_combat");
        st = M.attach(a,rec,{ Unit = d.Role, IsEnemyMount = true });
    }
    M.Enemies.syncBloodline(a,d);
    local approved = st != null && st.Riding ? st.Mount.ID : "";
    if (unit!=null && approved!="")
    {
        if (!("MountTraits" in unit)) unit.MountTraits <- {};
        if (!(approved in unit.MountTraits)) unit.MountTraits[approved] <- st.Record.Traits;
        else if (st.Record.Traits!=unit.MountTraits[approved])
        {
            M.Traits.replaceKeys(st.Record,M.Traits.index({Traits=unit.MountTraits[approved]}).Keys);
            M.refreshMountFatigue(a);
        }
    }
    if (d.Boss)
    {
        local h=this.getHub(d.SourceHubUID);
        if (h!=null && "Commanders" in h && d.Role in h.Commanders && h.Commanders[d.Role].Title!="")
            a.setName(a.getName()+"「"+h.Commanders[d.Role].Title+"」");
    }
    a.m.PaleApprovedMountID = approved;
    a.getFlags().set("FH_Approved",approved);
    if ("Friendly" in d)
    {
        S.lockAllyLoot(a);
        a.getFlags().set("FH_NoCapture",true);
        if (st!=null && st.Record!=null) st.Record.FH_NoCapture <- true;
    }
    if ("PatrolID" in d)
    {
        a.getFlags().set("FH_PatrolBoss",d.PatrolID);
        a.getFlags().remove("PaleLegendaryChampion");
        foreach (item in a.getItems().getAllItems()) this.makeUnique(item);
    }
    if (d.Boss && (d.Role in this.BossData || "PatrolID" in d))
    {
        a.getFlags().set("FH_NoCapture",true);
        if (st != null && st.Record != null) st.Record.FH_NoCapture <- true;
    }
    if (unit!=null && !unit.Boss && unit.Allocation=="allocated" && d.Mount!="" && approved=="") this.refundMount(unit);
    this.applyRecord(a,unit,d,st);
    if (!a.isAlliedWithPlayer() && a.isPlacedOnMap() && S.Flight.isFlyer(a))
    {
        S.Flight.grantFlightSkills(a);
        S.Flight.startEntryFlight(a);
    }
    local b = this.Active;
    if (b != null && d.UnitUID in b.Enlisted)
    {
        if (!b.Started && "Insider" in b)
        {
            local target=this.getHub(b.Hub);
            if (target!=null && target.Epoch==b.Epoch) target.GateUsed <- b.Epoch;
        }
        b.Started = true;
        b.Actors[d.UnitUID] <- ::WeakTableRef(a);
        b.Outcomes[d.UnitUID] <- { ActorID = a.getID(), Name=a.getName(), Role = d.Role, Boss = d.Boss, Mount = approved, Expected = d.Mount, Dead = false,
            HP = 1000, Head = 1000, Body = 1000, Durability = 1000, ArmorHP = 1000, WoundedWing = false, Source = d.SourceHubUID };
        if (d.UnitUID in b.Waiting) delete b.Waiting[d.UnitUID];
    }
    return true;
};
F.lockOrdinaryMount <- function( a )
{
    if (a == null || ::MSU.isNull(a) || a.m.PaleApprovedMountID != null || !a.isAlive()) return;
    local st = M.getState(a);
    a.m.PaleApprovedMountID = st != null && st.Riding ? st.Mount.ID : "";
};
F.snapActor <- function( a, dead = false )
{
    local b = this.Active;
    if (b == null || a == null || ::MSU.isNull(a)) return;
    local key = a.getFlags().get("FH_UnitUID");
    if (key == null || !(key in b.Outcomes)) return;
    local o = b.Outcomes[key];
    if (o.ActorID != a.getID() || o.Dead) return;
    local pct = @(n,denom) denom <= 0 ? 0 : ::Math.max(0,::Math.min(1000,::Math.floor(n * 1000.0 / denom).tointeger()));
    if (a.getFlags().has("FH_Escaped")) o.Escaped <- true;
    o.Dead = dead || !a.isAlive() || a.isDying();
    if (o.Role=="skeleton_boss") this.emperorSnapshot(a);
    o.HP = o.Dead ? 0 : pct(a.getHitpoints(),a.getHitpointsMax());
    foreach (entry in [["Head",::Const.ItemSlot.Head],["Body",::Const.ItemSlot.Body]])
    {
        local it = a.getItems().getItemAtSlot(entry[1]);
        if (it != null) o[entry[0]] = pct(it.getCondition(),it.getConditionMax());
        else if (o.Role == "spider") o[entry[0]] = pct(a.getArmor(entry[0] == "Head" ? ::Const.BodyPart.Head : ::Const.BodyPart.Body),entry[0] == "Head" ? 110 : 135);
        else o[entry[0]] = 0;
    }
    if (o.Mount != "")
    {
        local st = M.getState(a);
        if (st == null || st.Record == null || st.Record.Dur <= 0) { o.Durability = 0; o.ArmorHP = 0; }
        else
        {
            o.Durability = pct(st.Record.Dur,st.Record.DurMax);
            o.ArmorHP = st.Record.Armor in M.Armors ? pct(st.Record.ArmorVal,M.Armors[st.Record.Armor].Armor) : 0;
            o.WoundedWing = S.Flight.isFlyingMount(o.Mount) && o.Durability <= 350;
        }
    }
};
F.beginWave <- function( b, round, force = false )
{
    if (b == null || b.InWave || b.Completed || b.Disengaged || b.PendingWaves.len() == 0 || !force && b.Round == round
        || !force && round < b.Next || ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player).len() == 0) return 0;
    local live=this.activeCount();
    if (!force && live>=46) { b.Next=round+1;return 0; }
    b.InWave = true;
    b.Round = round;
    local entered = 0, failed = null;
    try
    {
        local seats = this.edgeSlots(force || b.Blocked >= 2);
        local budget = this.waveSeats(live,b.Reserved.len(),b.PendingWaves.len(),seats.len(),force);
        local selected=[];
        while (selected.len()<budget && seats.len()>0)
        {
            local tile=seats.remove(0);
            if (this.openTile(tile)) { b.Reserved[tile.ID] <- true; selected.push(tile); }
        }
        while (b.PendingWaves.len() > 0 && entered < budget && selected.len() > 0)
        {
            local tile=selected.remove(0);
            if (!tile.IsEmpty || tile.IsOccupiedByActor) { delete b.Reserved[tile.ID]; continue; }
            local t = b.PendingWaves[0];
            if (!force && "DelayUntil" in b && round<b.DelayUntil && this.delayAir(t)) break;
            local a = ::Tactical.spawnEntity(t.Script,tile.Coords.X,tile.Coords.Y);
            delete b.Reserved[tile.ID];
            if (a == null || ::MSU.isNull(a)) continue;
            ::Tactical.Entities.setupEntity(a,t);
            this.approveActor(a,t.FH_Profile);
            b.PendingWaves.remove(0);
            a.getSkills().onCombatStarted();
            if (this.brokenObjective("banner")) this.shakeGuard(a);
            a.setActionPoints(0);
            a.setDirty(true);
            ++entered;
        }
    }
    catch (e) { failed=e; }
    b.Reserved.clear();
    b.InWave = false;
    b.Next = round + (entered > 0 ? 2 : 1);
    b.Blocked = entered > 0 ? 0 : b.Blocked+1;
    if (b.Blocked >= 3 || force && entered==0 || failed != null)
    {
        foreach (t in b.PendingWaves)
            if (t.FH_UnitUID in b.Waiting) b.Deferred.push(t.FH_UnitUID);
        b.Unresolved = b.Deferred.len() != 0;
        b.PendingWaves.clear();
        if (b.Unresolved) ::Tactical.EventLog.log("增援在战场外受阻，尚有 " + b.Deferred.len() + " 名守军退守内城。");
    }
    if (failed != null) ::logWarning("[FactionHub] wave deferred: "+failed);
    if (entered > 0) ::Tactical.EventLog.log("守军派出 " + entered + " 名增援。");
    return entered;
};
F.collectBattle <- function( b )
{
    if (b == null || b.Completed) return;
    foreach (key,ref in b.Actors)
        if (ref != null && !ref.isNull()) this.snapActor(ref.get());
    b.Completed = true;
};
F.settleRoster <- function( b, result )
{
    if (b == null || b.Exchanged) return;
    local h = this.getHub(b.Hub);
    if (h == null || h.Epoch != b.Epoch) { result.Valid = false; this.closeBats(b); return; }
    b.Exchanged = true;
    ++this.Track.Managed;
    this.collectBattle(b);
    this.closeBats(b);
    foreach (key,_ in b.Enlisted)
    {
        if (!(key in b.Outcomes))
        {
            result.Absent.push(key);
            b.Unresolved = true;
            continue;
        }
        local out = b.Outcomes[key], u = this.findUnit(out.Source,key,b.Group == null ? "" : b.Group);
        if (u == null) { b.Unresolved = true; continue; }
        result.Entered.push(key);
        u.LastHit = this.D.Day;
        if ("Defector" in out && out.Defector)
        {
            if (!("Turncoats" in result)) result.Turncoats <- [];
            result.Turncoats.push(key);
            u.Alive=false;u.InService=false;u.HP=0;
            if (u.Mount!="") this.refundMount(u,true);
            continue;
        }
        if (out.Dead)
        {
            result.Dead.push(key);
            if ("Escaped" in out && out.Mount!="" && out.Durability==0) u.Durability=0;
            if (out.Boss && out.Role in this.BossData && (b.Kind == "location" || b.Kind == "assault"))
                h.FirstKills[out.Role] <- b.UID;
            u.Alive = false;
            u.InService = false;
            u.HP = 0;
            if (u.Mount != "") this.refundMount(u,true);
        }
        else
        {
            result.Retreated.push(key);
            foreach (field in ["HP","Head","Body"]) u[field] = out[field];
            if (out.Mount != "")
            {
                u.Durability = out.Durability;
                u.ArmorHP = out.ArmorHP;
                u.WoundedWing = out.WoundedWing;
                if (u.Durability == 0) this.refundMount(u,true);
            }
        }
        if (out.Role != u.Role || out.Mount != u.Mount) result.Downgraded.push(key);
    }
    if (b.Unresolved || b.PendingWaves.len() > 0 || result.Entered.len() == 0 || b.Disengaged)
    {
        result.Valid = false;
        result.Outcome = b.Disengaged ? "retreat" : "partial";
        if (b.Kind=="location" || b.Kind=="assault")
        {
            h.Continuation <- { Battle=b.UID, Epoch=h.Epoch, Remaining=[], Deferred=clone b.Deferred };
            foreach (u in this.battleList(h)) h.Continuation.Remaining.push(u.UID);
        }
    }
    if (result.Valid && "Continuation" in h && (b.Kind=="location" || b.Kind=="assault")) delete h.Continuation;
    if ("Watch" in b && b.Watch in this.D.Parties) this.updateWatch(this.D.Parties[b.Watch]);
    h.LastBattle = this.D.Day;
    result.SourceEpoch <- b.Epoch;
    result.Bosses <- [];
    foreach (key,o in b.Outcomes)
        if (o.Boss && o.Dead) result.Bosses.push(o.Role);
    this.finishScores(h,b,result);
    this.rememberCommanders(b,result);
    result.Day <- this.D.Day;
    this.D.History[b.UID] <- result;
    if ("rewardBattle" in this && result.Valid) this.rewardBattle(h,b,result);
    foreach (member in this.D.Parties)
        if (member.Battle==b.UID && member.PatrolRole!="") this.resolveBorderBattle(member,result.Valid && result.Outcome=="victory");
    if (b.Group!=null && b.Group in this.D.Parties)
    {
        local g=this.D.Parties[b.Group], party=this.entity(g.ID);
        if (result.Valid && result.Outcome=="victory" || b.Disengaged || result.Outcome=="defeat")
            this.fieldOutcome(g,result.Valid && result.Outcome=="victory",b.UID);
        if (!(g.UID in this.D.Parties)) party=null;
        if (this.retreatThreshold(g)) g.Recall=true;
        if (party!=null && g.Power>0) this.writeTroops(g,party);
    }
    if (this.isLocation(h)) this.refreshLocation(h);
};
F.finishBattle <- function( request, result )
{
    local b = this.Active;
    if (b == null || request.BattleUID != b.UID) return;
    this.settleRoster(b,result);
    this.Active = null;
};
F.endDirect <- function( victory )
{
    local b = this.Active;
    if (b == null || b.Kind == "assault" || b.Kind == "defense") return null;
    local result = { BattleUID = b.UID, TargetHubUID = b.Hub, Outcome = victory ? "victory" : "defeat",
        Valid = true, Captured = false, Entered = [], Dead = [], Retreated = [], Downgraded = [], Absent = [] };
    this.settleRoster(b,result);
    this.Active = null;
    return result;
};
F.directTroops <- function( p )
{
    if (!this.Enabled || this.Active != null || !("Entities" in p) || p.Entities == null || p.Entities.len() == 0) return;
    local mine = [], other = [], h = null, group = null, location = null, allies = 0, pets = 0;
    foreach (t in p.Entities)
    {
        if ("FH_Profile" in t && "FH_UnitUID" in t && !("FH_Ally" in t))
        {
            local source = this.getHub(t.FH_Profile.SourceHubUID);
            if (source != null)
            {
                if (h == null) h = source;
                if ("Party" in t && t.Party != null && !::MSU.isNull(t.Party))
                {
                    local flags = t.Party.getFlags();
                    if (this.isLocation(source) && t.Party.getID() == source.ID) location = source;
                    else if (flags.has("FH_Group"))
                    {
                        local v = flags.get("FH_Group");
                        if (v in this.D.Parties) group = v;
                    }
                }
                mine.push(t);
                if (location == null && this.isLocation(source) && source.Roster.find(this.findUnit(source.UID,t.FH_UnitUID)) != null) location = source;
                continue;
            }
        }
        if ("Faction" in t && t.Faction == ::Const.Faction.PlayerAnimals) ++pets;
        else ++allies;
        other.push(t);
    }
    if (mine.len() == 0 || h == null) return;
    if (location != null) { h = location; group = null; }
    local b = this.battleSession(this.next("field"),h,location!=null ? "location" : "party",mine[0].Faction,group);
    if (location==null && "LocalID" in mine[0].FH_Profile) b.LocalID <- mine[0].FH_Profile.LocalID;
    if (group != null)
    {
        b.Scene = "hunt";
        foreach (t in mine)
            if (t.Party != null && !::MSU.isNull(t.Party))
            {
                local id=t.Party.getFlags().get("FH_Group");
                if (id!=null && id in this.D.Parties) this.D.Parties[id].Battle=b.UID;
            }
    }
    if ("FH_ThreeWay" in p && p.FH_ThreeWay) { b.PlanA = true; b.ThreeWay = true; }
    this.observe(h,this.takeSample());
    local first = this.prepareWaves(h,b,mine,this.playerCount(),allies,pets);
    if (first.len()==0)
    {
        p.FH_NoSpace <- true;
        local ids=[]; foreach (id,_ in b.Enlisted) ids.push(id);
        if (location!=null) location.Continuation <- {Battle=b.UID,Epoch=location.Epoch,Remaining=ids,Deferred=clone ids};
        return;
    }
    other.extend(first);
    this.Active = b;
    p.Entities = other;
    p.FH_Scene <- b.Scene;
};
F.stampRoster <- function( item )
{
    if (!this.Enabled || this.D == null || item == null || ::MSU.isNull(item)) return false;
    local id = item.getFlags().get("FH_RosterID");
    return id != null && (id in this.D.Hubs || id in this.D.Parties);
};
S.Mod.hook("scripts/entity/tactical/tactical_entity_manager", function(q)
{
    q.spawn = @(__original) function( p )
    {
        if (F.Enabled && "FH_Encounter" in p && F.D.Encounter!=null && p.FH_Encounter==F.D.Encounter.UID)
        {
            local encounter=F.D.Encounter;
            if (!F.payEncounter(encounter)) throw "Faction encounter reservation is no longer valid";
            encounter.Stage="running";
        }
        else F.directTroops(p);
        if ("FH_NoSpace" in p) { ::logWarning("[FactionHub] no safe first wave");return false; }
        F.beginTrick(p);
        local result = __original(p);
        local b=F.Active;
        if (b!=null && (b.Kind=="assault" || b.Kind=="location"))
            foreach (uid,_ in b.Enlisted) if (!(uid in b.Outcomes)) {b.Unresolved=true;b.Deferred.push(uid);}
        return result;
    };
    q.checkCombatFinished = @(__original) function( _forceFinish = false )
    {
        if (!_forceFinish && F.Enabled && F.D.Encounter!=null && F.D.Encounter.Key=="C1" && F.releaseMother(F.D.Encounter)) return;
        local b = F.Active;
        if (b != null && b.Started && !b.Completed && !b.Disengaged && !_forceFinish && b.PendingWaves.len() > 0
            && this.getInstancesOfFaction(::Const.Faction.Player).len() > 0)
        {
            if (!b.InWave && this.getHostilesNum() == 0) F.beginWave(b,::Time.getRound(),true);
            if (b.PendingWaves.len() > 0 || b.InWave) return;
        }
        return __original(_forceFinish);
    };
});
S.Mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.onRoundStart = @(__original) function()
    {
        local r = __original();
        local b = F.Active;
        if (b!=null && b.Started && !("Objectives" in b) && ::Time.getRound()<=1) F.installObjectives(b);
        if (b != null && b.Started && !b.Completed && b.PendingWaves.len() > 0 && ::Time.getRound() >= b.Next)
            F.beginWave(b,::Time.getRound());
        return r;
    };
    q.kill = @(__original) function( ... )
    {
        local args = [this]; args.extend(vargv);
        if (F.Enabled && this.getFlags().has("FH_PatrolBoss") && F.borderRetreat(this,vargv.len()>0?vargv[0]:null,true)) return;
        if (F.Active != null) F.snapActor(this);
        local killer=vargv.len()>0?vargv[0]:null;
        local track=F.Enabled && this.isAlive();
        local proof=track && this.isPlacedOnMap() && F.realKiller(killer) && !this.isAlliedWithPlayer();
        local trophy=track && this.isPlacedOnMap() && killer!=null && !::MSU.isNull(killer)
            && F.frontLive(killer) && killer!=this && !killer.isAlliedWith(this);
        local r = __original.acall(args);
        if (track && !this.isAlive())
        {
            if (proof) F.dropProof(this,killer);
            F.killCredit(this,vargv.len()>0?vargv[0]:null);
            if (trophy) F.triumph(killer,this);
            F.recordKill(this,vargv.len()>0?vargv[0]:null);
            F.actorResult(this,true);
            F.courtProof(this,vargv.len()>0?vargv[0]:null);
        }
        if (F.Active != null && !this.isAlive()) F.snapActor(this,true);
        return r;
    };
});
S.Mod.hook("scripts/states/tactical_state",function(q)
{
    q.onBattleEnded = @(__original) function( ... )
    {
        local b = F.Active;
        if (b != null)
        {
            local result = ::Tactical.Entities.getCombatResult();
            b.Victory <- result == ::Const.Tactical.CombatResult.EnemyDestroyed || result == ::Const.Tactical.CombatResult.EnemyRetreated;
            if (!b.Victory && this.m.IsFleeing)
                b.Disengaged = true;
            if (C.Battle != null && b.Disengaged) C.Battle.Retreat <- true;
            F.collectBattle(b);
        }
        local args = [this]; args.extend(vargv);
        return __original.acall(args);
    };
});
S.Mod.hook("scripts/entity/world/locations/legendary/unique_goblin_city_location",function(q)
{
    q.onBeforeCombatStarted = @(__original) function()
    {
        if (!F.stampRoster(this)) return __original();
        local h = F.of(this);
        if (h == null || h.Frozen) return;
        F.refreshLocation(h);
        if (this.m.Troops.len() != 0) this.location.onBeforeCombatStarted();
    };
    q.onDropLootForPlayer = @(__original) function( table )
    {
        if (!F.stampRoster(this)) return __original(table);
        local start = table.len();
        __original(table);
        for (local i = table.len()-1; i >= start; --i)
        {
            local it = table[i];
            if (it != null && !::MSU.isNull(it) && S.scriptBase(::IO.scriptFilenameByHash(it.ClassNameHash)) == "emperors_countenance") table.remove(i);
        }
    };
});
S.Mod.hook("scripts/entity/world/location", function(q)
{
    q.createDefenders = @(__original) function()
    {
        if (F.stampRoster(this)) { F.refreshLocation(F.of(this)); return; }
        return __original();
    };
    q.onCombatLost = @(__original) function()
    {
        if (!F.stampRoster(this)) return __original();
        local h = F.of(this);
        if (h == null || h.Frozen) return;
        if (F.Active != null && F.Active.Hub == h.UID)
        {
            local r = F.endDirect(true);
            if (r != null && r.Valid && "onLocationVictory" in F) F.onLocationVictory(h,r);
        }
        F.refreshLocation(h);
    };
    q.onCombatWon = @(__original) function()
    {
        if (F.stampRoster(this) && F.Active != null && F.Active.Hub == this.getFlags().get("FH_RosterID")) F.endDirect(false);
        return __original();
    };
});

S.Mod.hook("scripts/states/world_state",function(q)
{
    q.onCombatFinished = @(__original) function()
    {
        local b = F.Active;
        if (b != null && b.Completed && b.Kind != "assault" && b.Kind != "defense")
        {
            local h = F.getHub(b.Hub);
            local result = F.endDirect("Victory" in b && b.Victory);
            if (h != null && result != null && result.Valid && result.Outcome == "victory" && b.Kind == "location" && "onLocationVictory" in F)
                F.onLocationVictory(h,result);
        }
        local r=__original();
        if ("checkFrontJobs" in F) F.checkFrontJobs();
        return r;
    };
});
S.Mod.hook("scripts/skills/skill_container",function(q)
{
    q.onMovementFinished = @(__original) function()
    {
        local r = __original();
        if (F.Active != null && F.Active.Mist) F.syncMist();
        return r;
    };
});

// A bribed gate delays the rear guard's actions without creating a second spawn.
S.Mod.hook("scripts/entity/tactical/actor",function(q)
{
    q.onTurnStart = @(__original) function()
    {
        local result=__original(), b=F.Active;
        if (b!=null && "Insider" in b && ::Time.getRound()<4)
        {
            local uid=this.getFlags().get("FH_UnitUID");
            if (uid!=null && uid in b.Insider && uid in b.Outcomes && b.Outcomes[uid].ActorID==this.getID()) this.setActionPoints(0);
        }
        return result;
    };
});
