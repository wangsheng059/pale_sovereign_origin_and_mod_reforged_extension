local S=::PaleSovereign,F=S.FH,M=S.Mounts;
F.spawnSource <- function( h, roster, kind, fixed=false )
{
    if (h==null || h.Frozen || h.Destroyed || this.getHub(h.UID)!=h) return null;
    return { SpawnTxID=this.next("spawn"), RosterID=roster, SourceHubUID=h.UID, SourceEpoch=h.Epoch,
        PoolAuth=true, Fixed=fixed, Kind=kind, Owner=h.Owner, Party=0, Stage="quoted", Air=0, AirCost={}, Limit=0, Members=[] };
};
F.withSpawn <- function( ctx, callback )
{
    if (ctx==null) return null;
    local previous=this.SpawnCtx;
    this.SpawnCtx=ctx;
    local value=null, caught=null;
    try { value=callback.pacall([this]); }
    catch (e) { caught=e; }
    this.SpawnCtx=previous;
    if (caught!=null) throw caught;
    return value;
};
F.spawnHome <- function( ctx )
{
    if (ctx==null || !ctx.PoolAuth) return null;
    local h=this.getHub(ctx.SourceHubUID);
    if (h==null || h.Frozen || h.Destroyed || h.Epoch!=ctx.SourceEpoch || h.Owner!=ctx.Owner) return null;
    return h;
};
F.AirSupply <- {
    GoblinBatRider=["court","bat_rider","cave_bat"], GoblinSkyHunter=["court","hunter","sky_hunter_bat"],
    NoblePegasusScout=["north","scout","pegasus"], NoblePegasusKnight=["north","pegasus","royal_pegasus"],
    NobleGryphonKnight=["north","gryphon","royal_gryphon"]
};
F.airQuote <- function( party, key, commit=false )
{
    local ctx=this.SpawnCtx;
    if (ctx==null || !("Party" in ctx) || ctx.Party!=party.getID()) return true;
    local h=this.spawnHome(ctx);
    if (h==null || ctx.Fixed || ctx.Air>=ctx.Limit || !(key in this.AirSupply) || !S.Flight.isEnabled() || !M.Enemies.isEnemyMountsEnabled()) return false;
    local row=this.AirSupply[key];
    if (row[0]!=h.Kind || !this.operating(h,0)) return false;
    local cost=clone ctx.AirCost;
    this.plus(cost,this.priceUnit(h,row[1],row[2]).Cost);
    if (!this.quote(h,cost)) return false;
    if (commit) { ++ctx.Air; ctx.AirCost=cost; }
    return true;
};
F.restoreTroops <- function( troops, original )
{
    troops.clear();
    troops.extend(original);
};
F.nativeMember <- function( h, t, allowMount=true )
{
    local E=M.Enemies, script=E.baseScriptOf(t.Script), meta=E.getMountedMeta(t.Script);
    local key=this.supplyRole[h.Kind], mount="";
    foreach (name,k in this.Troop[h.Kind])
        if (k in ::Const.World.Spawn.Troops && ::Const.World.Spawn.Troops[k].Script==script) { key=name; break; }
    if (h.Kind=="holy" && key=="penitent" && ::Const.World.Spawn.Troops.PaleCrusaderMonk.Script!=script) key="aux";
    if (this.isBoss(key)) return null;
    local locked=false;
    foreach (code,row in this.AirSupply)
        if (code in ::Const.World.Spawn.Troops && ::Const.World.Spawn.Troops[code].Script==script)
        {
            if (row[0]!=h.Kind || !allowMount || !M.Enemies.isEnemyMountsEnabled() || !S.Flight.isEnabled()) return null;
            key=row[1]; mount=row[2]; locked=true; break;
        }
    if (allowMount && !locked && meta!=null && M.Enemies.isEnemyMountsEnabled())
    {
        mount=meta.Mount;
        if (!(mount in this.BeastPrice) || this.beastPool(h,mount)==null ||
            S.Flight.isFlyingMount(mount) && !S.Flight.isEnabled()) mount="";
        if (h.Kind=="holy" && meta.Mount in M.Mounts && M.Mounts[meta.Mount].Family=="horse") mount="sanctum_warhorse";
        if (mount=="royal_gryphon" && this.D.Day<100 && !E.isTroopChampion(t)) mount="";
    }
    if (mount!="" && !this.supplied(h,this.beastPool(h,mount))) return null;
    local u=this.unit(h,key,mount,E.isTroopChampion(t));
    u.BaseScript <- script;
    u.PurchasedSeat=locked ? key : "";
    if ("Cost" in t) u.BaseCost <- t.Cost;
    u.BasePower <- "PaleMountBaseStrength" in t?t.PaleMountBaseStrength:"Strength" in t?t.Strength:20;
    if ("ID" in t && typeof t.ID=="integer") u.WorldID <- t.ID;
    if ("Name" in t && typeof t.Name=="string") u.OriginalName <- t.Name;
    if ("Variant" in t && typeof t.Variant=="integer") u.OriginalVariant <- t.Variant;
    return u;
};
F.authorizeRecruits <- function( ctx, input, tracked=[] )
{
    local h=this.spawnHome(ctx);
    if (h==null || ctx.Stage=="committed") return false;
    local soldiers=[], cost={}, limits=this.limits(input.len()+tracked.len(),this.D.Day,h.Kind,ctx.Kind), ground=0, air=0;
    foreach (u in tracked)
        if (u.Alive && u.Mount!="" && u.Role!="spider") { if (S.Flight.isFlyingMount(u.Mount)) ++air; else ++ground; }
    foreach (t in input)
    {
        if ("FH_UnitUID" in t) continue;
        local u=this.nativeMember(h,t);
        if (u==null) u=this.nativeMember(h,t,false);
        if (u==null) return false;
        local flying=S.Flight.isFlyingMount(u.Mount);
        if (u.Mount!="" && (ground+air>=limits[2] || (flying?air>=limits[1]:ground>=limits[0])))
            u=this.nativeMember(h,t,false);
        if (u==null) return false;
        if (u.Role=="scout" && u.Champion) this.royalScout(h,u,cost,::Math.rand(1,100));
        local sub=this.listCost([u],h);
        if (sub==null) return false;
        local next=clone cost;
        this.plus(next,sub);
        if (!this.roleCap(h,this.missionClass(ctx.Kind),0,100,next) && u.Mount!="")
        {
            u=this.nativeMember(h,t,false);
            if (u==null) return false;
            next=clone cost;
            this.plus(next,this.listCost([u],h));
        }
        if (!this.roleCap(h,this.missionClass(ctx.Kind),0,100,next)) return false;
        cost=next;
        if (u.Mount!="") { if (flying) ++air; else ++ground; }
        soldiers.push(u);
    }
    if (soldiers.len()==0 || !this.reserve(h,ctx.SpawnTxID,cost)) return false;
    ctx.Members=soldiers;
    ctx.Stage="authorized";
    return true;
};
// Native edicts have their own targets and controllers. Price their flexible
// seats against the same supplies, retaining named officers and mandatory escorts.
F.authorizeEdict <- function(ctx,h,old)
{
    local kind=ctx.Kind, E=M.Enemies;
    if(h.Kind!="holy" || ctx.Fixed || !("Template" in ctx) || old.len()<5) return false;
    if("Hunt" in ctx)
    {
        local q=ctx.Hunt;
        if(!this.reserve(h,ctx.SpawnTxID,q.Cost)) return false;
        ctx.Members=q.Members; ctx.Line <- 2; ctx.Pure <- true; ctx.Stage="authorized";
        return true;
    }
    local choice="Choice" in ctx?ctx.Choice:this.pickLine(h,kind);
    if(kind=="purge" && choice!=null && choice.Index==2) choice.Index=1;
    if(choice==null) return false;
    local fixed=[], budget=0.0, available=0, escort=false;
    foreach(t in old)
    {
        local script=E.baseScriptOf(t.Script);
        if(script.find("_boss_")!=null) return false;
        local priest=kind=="hunt" && !escort && script.find("_priest")!=null;
        if(priest) escort=true;
        if(priest || E.isTroopChampion(t) || script.find("_witch_hunter_champion")!=null ||
            "Name" in t && typeof t.Name=="string" && t.Name!="")
        {
            local u=this.nativeMember(h,t,false);
            if(u==null) return false;
            fixed.push(u);
        }
        else { budget+=t.Strength; ++available; }
    }
    if(available<4) return false;
    local minCount=::Math.max(4,::Math.min(available,this.period(this.D.Day)[this.missionClass(kind)][0]-fixed.len()));
    if(choice.Index==2 && fixed.len()>0) choice.Index=1;
    for(local n=available;n>=minCount;--n)
    {
        local line=this.template(h,kind,n,0,100,choice);
        if(line==null || line.Power>budget || line.Count>available) continue;
        local members=clone fixed;
        members.extend(line.Members);
        local cost=this.listCost(members,h);
        if(cost==null || !this.reserve(h,ctx.SpawnTxID,cost)) continue;
        ctx.Members=members;
        ctx.Line <- line.Line;
        ctx.Pure <- line.Pure;
        ctx.Stage="authorized";
        return true;
    }
    return false;
};
F.chargeNative <- function( ctx, p, extra=false )
{
    local h=this.spawnHome(ctx);
    if (h==null || p==null || ::MSU.isNull(p) || !p.isAlive() || p.getFaction()!=h.Owner || ctx.Stage=="committed") return false;
    local flags=p.getFlags(), old=clone p.getTroops(), id=ctx.RosterID, E=M.Enemies;
    local known=extra && id in this.D.Parties ? this.D.Parties[id] : null;
    if (extra && (known==null || known.Source!=h.UID || known.Epoch!=h.Epoch || known.ID!=p.getID())) return false;
    local tracked=known==null?[]:known.Members;
    local complete=old.filter(@(_,t) !("FH_UnitUID" in t));
    if (complete.len()==0) return false;
    local restore=[];
    foreach (t in old) restore.push(clone t);
    ctx.Party=p.getID();
    ctx.Limit=this.limits(old.len(),this.D.Day,h.Kind,ctx.Kind)[1];
    local authorized=false, failed=null, depth=E.BatchDepth;
    try
    {
        ++E.BatchDepth;
        if (!extra) authorized=this.authorizeEdict(ctx,h,old);
        if (!authorized && !extra && !ctx.Fixed && !flags.has("PaleFlightSpawnInjected") && ctx.Limit>0)
            S.FlightContent.injectFactionAirSupport(p,ctx.Kind);
        flags.set("PaleFlightSpawnInjected",true);
        local troops=p.getTroops();
        if (!authorized && !ctx.Fixed) E.rollTroopArray(troops,{ Days=this.D.Day, RateMult=E.fieldMountRate(p) });
        if (!authorized) authorized=this.authorizeRecruits(ctx,troops,tracked);
        if (!authorized)
        {
            this.restoreTroops(troops,restore);
            authorized=this.authorizeRecruits(ctx,restore,tracked);
        }
    }
    catch(e) { failed=e; }
    E.BatchDepth=depth;
    if (!authorized || failed!=null)
    {
        this.cancel(h,ctx.SpawnTxID);
        this.restoreTroops(p.getTroops(),restore);
        p.updateStrength();
        if (failed!=null) throw failed;
        return false;
    }
    local g=known==null?{ UID=id, ID=p.getID(), Kind=ctx.Kind, Name=p.getName(), Source=h.UID, Owner=h.Owner, Epoch=h.Epoch,
        Target=h.ID, Destination=h.ID, Contributors=[h.UID], Members=[], Start=this.D.Day, Ends=this.D.Day+30,
        LastMove=this.D.Day, LastTile=this.worldTileKey(p.getTile()), Hours=0, State="native", Battle="", Cargo="", Facility="", PatrolRole="", OriginSize=0, Power=0, Objective="", Committed=false,
        Mission=ctx.Kind, Bonus=0, Allies=[], Part=0, StartPower=0, Recall=false, Native=true, Tier=0, CrisisEpoch=0, Intel=null, Chase=null, Limit=this.period(this.D.Day)[9] }:clone known;
    g.Members=clone g.Members;
    g.Members.extend(ctx.Members);
    g.OriginSize+=ctx.Members.len();
    g.Power=this.formationPower(g.Members);
    g.StartPower=g.Power;
    local completeList=null;
    try
    {
        this.writeTroops(g,p);
        completeList=p.getTroops();
    }
    catch(e) { failed=e; }
    if (failed!=null || completeList==null || completeList.len()<ctx.Members.len() || this.commit(h,ctx.SpawnTxID,null,id)==null)
    {
        this.cancel(h,ctx.SpawnTxID);
        this.restoreTroops(p.getTroops(),restore);
        p.updateStrength();
        if (failed!=null) throw failed;
        return false;
    }
    if("Line" in ctx)
    {
        g.Line <- ctx.Line;
        g.Pure <- ctx.Pure;
        h.LastLine <- ctx.Line;
    }
    this.D.Parties[id] <- g;
    flags.set("FH_RosterID",id);
    flags.set("FH_Source",h.UID);
    flags.set("FH_Group",id);
    p.setOriginalStrength(g.Power);
    ctx.Stage="committed";
    return true;
};
F.spawnFromTemplate <- function( h, kind, fac, tile, name, template, budget, elite, prepare=null )
{
    if (h==null || h.Owner!=fac.getID() || h.Siege || this.IsPreSim || this.Loading || h.Destroyed || h.Frozen) return null;
    if (kind=="patrol" && !this.canDispatch(h,kind,this.site(h))) return null;
    local ctx=this.spawnSource(h,this.next("company"),kind);
    if (ctx==null) return null;
    ctx.Template <- template;
    local party=null;
    local done=this.withSpawn(ctx,function()
    {
        party=fac.spawnEntity(tile,name,false,template,budget,elite);
        if (party==null) return false;
        ctx.Party=party.getID();
        // Draw a chase before adding the regular inquisitor and priest. A
        // scripted escort already on the roster cannot be bought out.
        if(kind=="hunt" && h.Kind=="holy")
        {
            ctx.Choice <- F.pickLine(h,kind);
            if(ctx.Choice.Index==2)
            {
                local force=0.0, protectedSeat=false, seats=party.getTroops(), veterans=[];
                foreach(t in seats)
                {
                    force+=t.Strength;
                    if(M.Enemies.isTroopChampion(t)) veterans.push(t);
                    if(t.Script.find("_boss_")!=null || ("Name" in t && typeof t.Name=="string" && t.Name!="" && !M.Enemies.isTroopChampion(t)))
                        protectedSeat=true;
                }
                local n=::Math.min(17,seats.len());
                for(;!protectedSeat && n>=10 && n>=veterans.len();--n)
                {
                    local q=F.lineTemplate(h,kind,n,0,100,ctx.Choice,2);
                    if(q==null) continue;
                    foreach(i,t in veterans)
                    {
                        local u=q.Members[i];
                        u.Champion=true;
                        u.Bloodline=M.Enemies.rollBloodline(false,true,u.Mount);
                        if("Name" in t && typeof t.Name=="string") u.OriginalName <- t.Name;
                        if("Variant" in t) u.OriginalVariant <- t.Variant;
                    }
                    q.Cost=F.listCost(q.Members,h);
                    if(F.formationPower(q.Members)<=force && F.quote(h,q.Cost)) { ctx.Hunt <- q; break; }
                }
                if(!("Hunt" in ctx)) ctx.Choice.Index=1;
            }
        }
        if (prepare!=null && !("Hunt" in ctx)) prepare(party);
        local cap=F.period(F.D.Day)[F.missionClass(kind)], ts=party.getTroops();
        if (cap[1]>0 && cap[0]>0)
        {
            while (ts.len()>cap[1]) ts.pop();
            if (ts.len()<cap[0] && kind=="patrol") return false;
        }
        if (ts.len()==0) return false;
        return F.chargeNative(ctx,party);
    });
    if (done!=true)
    {
        this.cancel(h,ctx.SpawnTxID);
        if (party!=null && !::MSU.isNull(party) && party.isAlive()) party.die();
        return null;
    }
    return party;
};
F.nativeIncrement <- function( party )
{
    if (this.IsPreSim || this.Loading || !this.Enabled || party.isInCombat()) return false;
    local id=party.getFlags().get("FH_Group");
    if (id==null || !(id in this.D.Parties)) return false;
    local g=this.D.Parties[id], h=this.getHub(g.Source);
    if (h==null || g.ID!=party.getID()) return false;
    local fresh=false;
    foreach (t in party.getTroops()) if (!("FH_UnitUID" in t)) { fresh=true; break; }
    if (!fresh) return false;
    if ("Native" in g && h.Epoch==g.Epoch && !("Pure" in g && g.Pure))
    {
        this.checkOffscreen(g,party);
        local ctx=this.spawnSource(h,id,g.Kind);
        if (ctx!=null && this.withSpawn(ctx,@() F.chargeNative(ctx,party,true))==true) return true;
    }
    this.writeTroops(g,party);
    return false;
};
F.deferRoll <- function( party, options )
{
    if (!this.Enabled || party==null || ::MSU.isNull(party)) return false;
    if (this.nativeOrcBand(party)) return true;
    local flags=party.getFlags(), ctx=this.SpawnCtx;
    if (flags!=null && flags.has("FH_RosterID"))
    {
        if (options!=null && "Incremental" in options && options.Incremental && ctx==null) this.nativeIncrement(party);
        return true;
    }
    if (ctx==null || !("Template" in ctx) || ctx.Stage!="quoted" || ctx.Fixed) return false;
    if (ctx.Party==party.getID()) return true;
    if (ctx.Party!=0 || options==null || !("SpawnListID" in options) || !(options.SpawnListID in ::Const.World.Spawn)
        || ::Const.World.Spawn[options.SpawnListID]!=ctx.Template) return false;
    ctx.Party=party.getID();
    return true;
};
F.arenaAllowed <- function( contract, key )
{
    if (!this.on("SouthernCities") || contract==null) return true;
    local town=null;
    try { town=contract.getHome(); } catch(e) {}
    if (town==null) try { town=contract.m.Home; } catch(e) {}
    local h=this.of(town);
    if (h==null || h.Kind!="south") return true;
    if (key=="desert_hawk") return h.Balance.EaglePool>=60 && this.operating(h,0);
    if (["wild_eagle","bp_ash_vulture","wild_wyvern_young","wild_wyvern","wild_gryphon"].find(key)!=null) return this.operating(h,1);
    return true;
};
F.nativeDay <- function( g, h, p )
{
    if (p==null || p.isInCombat()) return;
    if (p.getTroops().len()==0) { this.partyLost(g); return; }
    if (g.Recall && this.site(h)!=null)
    {
        if (this.position(p,this.site(h).getTile())<=1) this.settleParty(h,g,p);
        else if (g.State!="returning") this.goHome(g,p);
        return;
    }
    if (g.Kind=="patrol")
    {
        local s=this.site(h), dist=s==null?999:this.position(p,s.getTile());
        if (dist>this.period(this.D.Day)[8]+1 || this.D.Day>=g.Ends) g.Recall=true;
    }
};
S.Mod.hook("scripts/entity/world/party",function(q)
{
    q.onBeforeCombatStarted = @(__original) function()
    {
        // startCombat calls both sides again when a third army joins an existing battle.
        // The combat manager still holds each troop table by identity, including current HP.
        if (F.Enabled && !this.isInCombat())
        {
            local id=this.getFlags().get("FH_Group");
            if (id!=null && id in F.D.Parties)
            {
                F.nativeIncrement(this);
                F.writeTroops(F.D.Parties[id],this);
            }
        }
        return __original();
    };
});
