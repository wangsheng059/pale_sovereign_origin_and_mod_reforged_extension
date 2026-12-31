// Force composition is independent of the global spawn tables. All prices except crowns are in quarters.
local S = ::PaleSovereign, F = S.FH, M = S.Mounts;
F.Orders <- [
    [30,  [5,8],  [0,0],   [0,0],   [0,0],   [10,0,10],  [1,0,0,0],0,6,4],
    [60,  [7,11], [8,12],  [0,0],   [0,0],   [15,10,20], [1,1,0,0],0,9,6],
    [100, [9,14], [12,17], [18,22], [0,0],   [25,15,30], [2,1,1,0],1,13,8],
    [150, [11,16],[15,20], [22,28], [26,32], [30,20,40], [2,1,1,1],2,18,12],
    [200, [13,18],[17,23], [26,32], [30,36], [35,25,50], [2,2,1,1],3,24,16],
    [300, [14,20],[18,25], [28,36], [34,40], [40,30,55], [3,2,2,1],5,24,16],
    [999999, [15,22],[20,26],[30,38],[36,42],[40,30,55],[3,2,2,1],5,24,16]
];
F.period <- function( d )
{
    foreach (p in this.Orders) if (d <= p[0]) return p;
    return this.Orders.top();
};
F.missionClass <- function( kind )
{
    if (kind=="joint") return 4;
    if (kind=="expedition" || kind=="tide" || kind=="counter" || kind=="reconquest") return 3;
    if (kind=="raid" || kind=="wing_raid" || kind=="hunt" || kind=="purge") return 2;
    return 1;
};
F.dispatched <- function( h )
{
    local list = [];
    foreach (g in this.D.Parties)
        if (g.Contributors.find(h.UID)!=null && g.Cargo=="" && g.Kind!="engineers" && g.State!="closing") list.push(g);
    return list;
};
F.canDispatch <- function( h, kind, target, crisis = false, order = "" )
{
    if (h == null || h.Frozen || h.Destroyed || h.Siege || target == null || ::MSU.isNull(target) || this.site(h)==null) return false;
    local d = this.D.Day, p=this.period(d), k=this.missionClass(kind);
    if (p[k][0]<=0 || k>=3 && d<=100 && !crisis || k==4 && d<101) return false;
    local n = [0,0,0,0], big=0, own=this.site(h), t=target.getTile();
    foreach (g in this.D.Parties)
    {
        if (g.Cargo!="" || g.Kind=="engineers" || g.State=="closing") continue;
        local c=this.missionClass(g.Kind);
        if (g.Contributors.find(h.UID)!=null) { ++n[c-1]; if (c==4) ++n[2]; }
        if (c>=3) ++big;
        if (c>=3 && k>=3 && g.Target==target.getID()) return false;
        if (d<=100 && c>=2 && k>=2 && g.State!="returning")
        {
            local dest=this.entity(g.Target);
            if (dest!=null && dest.getTile().getDistanceTo(t)<=8) return false;
        }
    }
    foreach (id,plan in this.D.Plans)
    {
        if (id==order || plan.State!="reserved") continue;
        local c=this.missionClass(plan.Kind);
        if (plan.Contributors.find(h.UID)!=null) { ++n[c-1]; if (c==4) ++n[2]; }
        if (c>=3) ++big;
        if (c>=3 && k>=3 && plan.Target==target.getID()) return false;
    }
    if (k>=3 && (big>=p[7] || n[2]>=p[6][2])) return false;
    local faction=::World.FactionManager.getFaction(h.Owner);
    if (faction==null) return false;
    if (h.Kind=="holy" && faction.getUnits().len()>=S.crusaderPartyCaps().MaxUnits) return false;
    local native = 0;
    foreach (unit in faction.getUnits())
    {
        if (unit==null || ::MSU.isNull(unit) || !unit.isAlive() || unit.getFlags().has("FH_Group")) continue;
        local flags=unit.getFlags();
        if (flags.get("IsPatrol")==true || flags.get("PaleCrusaderPatrol")==true) ++native;
        if (k>=3 && flags.get("IsCrisisArmy")==true && unit.getTile().getDistanceTo(t)<8) return false;
    }
    if (k==1) n[0]+=native;
    if (k==1 && own.getTile().getDistanceTo(t)>p[8]) return false;
    local limit=p[6][k-1];
    if (h.Kind=="holy" && k==1)
    {
        // Align Pale Crusader patrol quota with crusaderPartyCaps() instead of hard-capping at 1-2.
        local cap=S.crusaderPartyCaps().MaxUnits;
        limit=::Math.max(limit,::Math.min(cap,::Math.max(3,cap-2)));
    }
    return n[k-1]<limit;
};
F.BasicLine <- {
    north = ["foot","foot","crossbow","bill","foot","foot","bill","foot","crossbow","foot"],
    south = ["conscript","conscript","polearm","gunner","aux","conscript","conscript","polearm","slave","conscript"],
    court = ["skirmisher","ambusher","skirmisher","guerrilla","skirmisher","skirmisher","ambusher","skirmisher","skirmisher","ambusher"],
    holy = ["penitent","monk","penitent","aux","penitent","hunter","penitent","monk","penitent","priest"]
};
F.EliteLine <- {
    north = { foot="heavy",bill="heavy_bill",crossbow="arbalest",heavy="sword",squire="knight" },
    south = { conscript="officer",aux="conscript",slave="conscript",polearm="officer",gunner="assassin" },
    court = { skirmisher="overseer",guerrilla="hunter",ambusher="overseer" },
    holy = { penitent="monk",monk="templar",aux="oath",hunter="judge",priest="inquisitor" }
};
F.FieldCaps <- {
    north = [[24,32],[104,112,80,60]], south = [[24,24],[100,96,72,60]],
    court = [[40,0],[140,0,88,88,88]], holy = [[72,64],[72,64,48]]
};
F.rolePower <- function( h, u )
{
    return this.rosterPrice(h,u,this.resolveUnit(h,u)).Strength;
};
F.formationPower <- function( members )
{
    local total=0.0;
    foreach (u in members) if (u.Alive) total+=this.rolePower(this.getHub(u.SourceHubUID),u);
    return total;
};
F.roleCap <- function( h, k, tier, share, cost, field=100 )
{
    if (cost==null) return false;
    // A regular noble or city patrol pays the real ledger cost. A static per-party
    // quota would be lower than the minimum infantry cost from day 151 onward.
    if (k==1 && (h.Kind=="north" || h.Kind=="south")) return this.quote(h,cost);
    local row=this.FieldCaps[h.Kind][k>=3?1:0], pools=this.Pools[h.Kind], mounts=0;
    foreach (i,pool in pools)
    {
        if (pool=="" || !(pool in cost)) continue;
        // Bat and Sanctum flight slots double. The ledger still charges each mount in full.
        if (i>=2 && k<3) { mounts+=(pool=="BatBrood" || pool=="SanctumAerie")?(cost[pool]+1)/2:cost[pool]; continue; }
        local limit=row[i]*share*(k==2?150:100)/10000;
        if (pool=="BatBrood" || pool=="SanctumAerie") limit*=2;
        else if (i>=2 && (h.Kind=="north" || h.Kind=="south")) limit=limit*3/2;
        if (i<2) limit=limit*(100+5*tier)*field/10000;
        // A mounted raid needs room for a rider's equipment as well as its beast.
        // Reserve only the two-quarter foot-to-knight difference. All costs are paid.
        if (i<2 && k==2 && (h.Kind=="north" || h.Kind=="south") &&
            ((pools[2] in cost && cost[pools[2]]>0) || (pools[3] in cost && cost[pools[3]]>0))) limit+=2;
        if (cost[pool]>limit) return false;
    }
    local mountedAllowance=k==2?72:48;
    if (h.Kind=="north" || h.Kind=="south") mountedAllowance=mountedAllowance*3/2;
    if (k<3 && mounts>mountedAllowance) return false;
    return this.quote(h,cost);
};
F.readyRole <- function( h, u )
{
    if (this.isFrontier(h.Kind)) return this.frontierReady(h,u);
    if (u.Mount!="")
    {
        local pool=this.beastPool(h,u.Mount);
        if (pool==null || !this.supplied(h,pool)) return false;
        if (this.AirPools.find(pool)!=null && !S.Flight.isEnabled()) return false;
        if (!M.Enemies.isEnemyMountsEnabled() && u.Mount!="wild_giant_spider") return false;
    }
    if (h.Kind=="north" && !this.operating(h,2) && ["heavy","heavy_bill","arbalest","paladin"].find(u.Role)!=null) return false;
    if (h.Kind=="south" && (u.Role=="gunner" || u.Role=="mortar") && (!this.operating(h,2) || h.Balance.AlchemyPowder<80)) return false;
    return true;
};
F.chooseRider <- function( h, air, i, strength, day, kind="patrol", rng=null )
{
    if (air && (!S.Flight.isEnabled() || day<45)) return null;
    local late=day>=150;
    local roll=function(n){return rng==null?::Math.rand(1,n):rng.nextInt(1,n);};
    switch (h.Kind)
    {
        case "court":
            if (air)
            {
                if (strength<150) return null;
                local elite=this.D.Court.Faction=="bat" && (kind=="wing_raid" || kind=="joint" || kind=="hunt" || kind=="expedition");
                if (day>=60 && strength>=220 && roll(100)<=(elite?55:30)) return ["hunter","sky_hunter_bat"];
                return ["bat_rider","cave_bat"];
            }
            return i%2==0 ? ["rider","dire_mount_wolf"] : ["rider","venomfang_spider"];
        case "north":
        {
            if (!air) return day>=60 ? ["knight","knight_warhorse"] : ["squire","warhorse"];
            if (day<50 || strength<200) return null;
            local light=late?30:50, mid=day>=65 && strength>=260?(late?45:35):0, high=day>=100 && strength>=420?(late?25:15):0;
            local draw=roll(light+mid+high);
            if (draw<=light) return ["scout","pegasus"];
            if (draw<=light+mid) return ["pegasus","royal_pegasus"];
            return ["gryphon","royal_gryphon"];
        }
        case "south":
            if (air)
            {
                if (day<60 || strength<220) return null;
                return ["eagle",day>=100 && roll(100)<=(late?35:25)?"golden_eagle":"desert_eagle"];
            }
            return i%3==1 ? ["serpent","serpent_mount"] : ["camel","war_camel"];
        case "holy":
            if (air) return day>=65 ? ["templar","sanctum_pegasus"] : null;
            return ["oath","sanctum_warhorse"];
    }
    return null;
};
F.limits <- function( n, day, house="", mission="" )
{
    local r=this.period(day)[5], paired=(house=="court" && day>=45) || (house=="holy" && day>=65);
    if (mission=="scout" || mission=="wing_raid")
    {
        local wing=::Math.min(n,paired?8:house=="north" || house=="south"?6:4);
        return [0,wing,wing];
    }
    if (mission=="wolves") return [::Math.min(n,6),0,::Math.min(n,6)];
    local air=n*r[1]/100, total=n*r[2]/100;
    if (paired) { total=::Math.min(n,total+air); air*=2; }
    if (mission=="patrol" && ((house=="north" && day>=50) || (house=="south" && day>=60)))
    {
        air=::Math.min(n,air+1);
        total=::Math.min(n,total+1);
    }
    local ground=n*r[0]/100;
    if (house=="north" || house=="south")
    {
        // Scale each eligible slot type once, then apply their shared cap.
        ground=(ground*3+1)/2;
        air=(air*3+1)/2;
        total=::Math.min(n,(total*3+1)/2);
    }
    return [ground,air,total];
};
F.template <- function( h, kind, n, tier = 0, share = 100, choice = null )
{
    if(choice==null) choice=this.pickLine(h,kind);
    if(choice!=null)
    {
        local result=this.lineTemplate(h,kind,n,tier,share,choice,choice.Index);
        if(result!=null) return result;
        if(choice.Index==this.LineID.Elite && tier>0) return null;
        if(choice.Index==this.LineID.Elite || choice.Index==this.LineID.Counter)
        {
            // Reapportion a smaller specialist force without rolling a new doctrine.
            local least=(this.period(this.D.Day)[this.missionClass(kind)][0]*share+99)/100;
            for(local size=n-1;size>=::Math.max(5,least);--size)
            {
                result=this.lineTemplate(h,kind,size,tier,share,choice,choice.Index,n);
                if(result!=null) return result;
            }
            result=this.lineTemplate(h,kind,n,tier,share,choice,1);
            if(result!=null) return result;
        }
        if(choice.Index!=0) return this.lineTemplate(h,kind,n,tier,share,choice,0);
        return null;
    }
    return this.specialTemplate(h,kind,n,tier,share);
};
F.specialTemplate <- function(h,kind,n,tier=0,share=100)
{
    local line=this.BasicLine[h.Kind], k=this.missionClass(kind), members=[], d=this.D.Day;
    for (local i=0;i<n;++i)
    {
        local key=line[i%line.len()];
        if (h.Kind=="south" && key=="gunner" && (!this.operating(h,2) || h.Balance.AlchemyPowder<80)) key="polearm";
        members.push(this.unit(h,key));
    }
    if (kind=="tide")
    {
        if (n<28 || n>40 || !this.operating(h,2)) return null;
        for (local i=0;i<::Math.min(4,2+(n-28)/4);++i) members[i] = this.unit(h,"spider","wild_giant_spider");
    }
    if (kind=="wing_raid" && (!S.Flight.isEnabled() || d<45 || !this.operating(h,0))) return null;
    local force=this.formationPower(members), limits=this.limits(n,d,h.Kind,kind);
    local riders=0, grounded=0, air=0, first=kind=="tide"?4:0;
    // Each trial changes one seat. Compute its net cost without repricing the full roster.
    // Keep the final quote independent, so no provisional charge reaches a real ledger.
    local cost=this.listCost(members,h), owner=this;
    if (cost==null) return null;
    local accept=function(i,u,partial=false)
    {
        local price=owner.priceUnit(h,u.Role=="hunter_champ"?"hunter":u.Role,u.Mount,u.Champion,u.Bloodline,u.Boss);
        if (price==null) return false;
        local net=clone cost;
        foreach (key,v in members[i].Paid) net[key]-=v;
        owner.plus(net,price.Cost);
        if (!partial && !owner.roleCap(h,k,tier,share,net)) return false;
        owner.chargeUnit(h,u,price);
        cost=net;
        members[i]=u;
        return true;
    };
    local counter=this.counterChoices(h,d), wanted=0;
    foreach (change in counter)
    {
        local add=::Math.min(n*change.Percent/100,n*(d<=150?15:20)/100-wanted);
        for (local j=0;j<add && first<n;++j)
        {
            local spec=this.counterUnit(h,change.Key,j,kind), u=this.unit(h,spec[0],spec[1]);
            if (!this.readyRole(h,u)) continue;
            local mounted=u.Mount!="" && u.Role!="spider", flying=mounted && S.Flight.isFlyingMount(u.Mount);
            if (mounted && (riders>=limits[2] || (flying?air>=limits[1]:grounded>=limits[0]))) continue;
            if (!accept(first,u)) continue;
            if (mounted) { ++riders; if (flying) ++air; else ++grounded; }
            ++wanted;
            ++first;
        }
    }
    if (this.D.Court.Faction=="spider" && h.Kind=="court" && d>100 && kind!="tide" && k==3 && first<n && this.operating(h,2))
    {
        if (accept(first,this.unit(h,"spider","wild_giant_spider"))) ++first;
    }
    for (local i=first;i<n && riders<limits[2];++i)
    {
        local fly=air<limits[1] && (grounded>=limits[0] || ((h.Kind=="court" && d>=45 || h.Kind=="holy" && d>=65)?riders%3<2:riders%2==0));
        if (!fly && grounded>=limits[0]) break;
        local spec=this.chooseRider(h,fly,fly?air:grounded,force,d,kind);
        if (spec==null && fly && grounded<limits[0]) { spec=this.chooseRider(h,false,grounded,force,d); fly=false; }
        if (spec==null) continue;
        local u=this.unit(h,spec[0],spec[1]);
        if (!this.readyRole(h,u)) continue;
        if (!accept(i,u))
        {
            if (kind=="scout" || kind=="wing_raid") continue;
            local sub=fly ? { north=["scout","pegasus"],south=["eagle","desert_eagle"],court=["bat_rider","cave_bat"] }
                : { north=["squire","nag"],south=["camel","camel"],court=["rider","dire_mount_wolf"] };
            if (!(h.Kind in sub)) continue;
            u=this.unit(h,sub[h.Kind][0],sub[h.Kind][1]);
            if (!this.readyRole(h,u) || !accept(i,u)) continue;
        }
        ++riders;
        if (fly) ++air; else ++grounded;
    }
    // Each ordinary Pegasus scout is eligible for a wingmate. Do not roll a
    // second knight or gryphon, and keep the same inventory and facility checks.
    if (h.Kind=="north" && air>0)
    {
        local extra=0;
        foreach (u in members) if (u.Role=="scout" && u.Mount=="pegasus") ++extra;
        for (local i=n-1;i>=first && extra>0 && riders<n*3/4;--i)
        {
            if (members[i].Mount!="" || members[i].Champion || members[i].Boss) continue;
            local u=this.unit(h,"scout","pegasus");
            if (!this.readyRole(h,u) || !accept(i,u)) continue;
            ++air; ++riders; --extra;
        }
    }
    if ((kind=="scout" || kind=="wing_raid") && air==0 || kind=="wolves" && grounded==0) return null;
    if (h.Kind=="south" && !this.roleCap(h,k,tier,share,cost))
    {
        for (local i=n-1; i>=first && !this.roleCap(h,k,tier,share,cost); --i)
        {
            if (members[i].Mount!="" || members[i].Role=="eagle") continue;
            if (!accept(i,this.unit(h,"aux"),true)) return null;
        }
    }
    if (!this.roleCap(h,k,tier,share,cost)) return null;
    local power = this.formationPower(members);
    local mult = S.Difficulty.getArmyMult(d);
    local raw = power * mult + power * tier * 0.05;
    local scaled = S.Difficulty.applySoftCap(power,raw,"party",d);
    local upgrades=this.EliteLine[h.Kind], changes=0, promoted=false;
    local powers=[];
    if (tier>0) foreach (u in members) powers.push(this.rolePower(h,u));
    local promote=function(i,u)
    {
        local value=owner.rolePower(h,u), sum=0.0;
        // Preserve the original floating-point addition order at budget boundaries.
        foreach (j,p in powers) sum+=i==j?value:p;
        if (sum>scaled.Effective || !accept(i,u)) return false;
        powers[i]=value;
        return true;
    };
    for (local i=n-1;i>=0 && changes<tier;--i)
    {
        local old=members[i];
        if (old.Mount!="" || !(old.Role in upgrades)) continue;
        local u=this.unit(h,upgrades[old.Role]);
        if (tier>=2 && !promoted && scaled.BonusChamp==0) u.Champion=true;
        if (!this.readyRole(h,u)) continue;
        if (!promote(i,u))
        {
            if (!u.Champion) continue;
            u.Champion=false;
            if (!promote(i,u)) continue;
        }
        promoted = promoted || u.Champion;
        ++changes;
    }
    if (changes<tier) return null;
    if (tier>=2 && h.Kind=="north") this.scoutCommand(h,members,scaled.Effective,::Math.rand(0,799));
    cost=this.listCost(members,h);
    return { Members=members, Cost=cost, Power=this.formationPower(members), Raw=power, Budget=scaled.Effective,
        Count=n, Riders=riders, Air=air, Ground=grounded, Changes=changes, Counter=wanted, Tier=tier };
};
// Spend the extra day budget on actual line troops. Existing mounts, named leaders,
// specialist operations and funded mobilization slots keep their original rolls.
F.FieldLine <- {
    north = ["heavy","heavy_bill","arbalest","foot","heavy","bill","sergeant","crossbow"],
    south = ["polearm","gunner","conscript","officer","conscript","polearm","assassin","conscript"],
    court = ["ambusher","skirmisher","guerrilla","skirmisher","ambusher","skirmisher","overseer","skirmisher"],
    holy = ["oath","monk","hunter","penitent","templar","monk","hunter","penitent"]
};
F.reinforceLine <- function(h,kind,q,share=100)
{
    local d=this.D.Day, ramp=S.Difficulty.fieldPressure(d);
    if (q==null || "Line" in q || ramp<=0 || kind=="tide" || kind=="scout" || kind=="wing_raid" || kind=="wolves") return q;
    local k=this.missionClass(kind), n=q.Count, owner=this;
    local ceiling=::Math.minf(q.Budget,q.Power*(1.0+0.50*ramp));
    if (ceiling<=q.Power+1.0) return q;
    local cap=::Math.min((k==1?28:k==2?34:46)*share/100,n+::Math.ceil(n*ramp*0.50).tointeger());
    local field=100+::Math.round(85*ramp).tointeger();
    local line=this.FieldLine[h.Kind], upgrades=this.EliteLine[h.Kind], changes=0, commanders=0;
    foreach (u in q.Members) if (u.Role=="officer" || u.Role=="overseer" || u.Role=="judge") ++commanders;
    local offer=function(index,role)
    {
        local senior=role=="officer" || role=="overseer" || role=="judge";
        if (senior && commanders>=::Math.max(1,n/6)) return false;
        local old=index<n?q.Members[index]:null, recruit=owner.unit(h,role);
        if (!owner.readyRole(h,recruit)) return false;
        local gain=owner.rolePower(h,recruit)-(old==null?0.0:owner.rolePower(h,old));
        if (gain<=0 || q.Power+gain>ceiling+0.01) return false;
        local price=owner.priceUnit(h,role);
        if (price==null) return false;
        local cost=clone q.Cost;
        if (old!=null) foreach (pool,value in old.Paid) cost[pool]-=value;
        owner.plus(cost,price.Cost);
        if (!owner.roleCap(h,k,q.Tier,share,cost,field)) return false;
        owner.chargeUnit(h,recruit,price);
        if (old!=null) q.Members[index]=recruit;
        else { q.Members.push(recruit); ++q.Count; }
        q.Cost=cost;
        q.Power+=gain;
        if (senior) ++commanders;
        return true;
    };
    local limit=::Math.ceil(0.35*n*ramp).tointeger();
    for (local i=n-1;i>=0 && changes<limit;--i)
    {
        local u=q.Members[i];
        if (u.Mount!="" || u.Champion || u.Boss || !(u.Role in upgrades)) continue;
        // A bat rider cannot be bought as dismounted infantry.
        if (h.Kind=="court" && u.Role=="guerrilla") continue;
        if (offer(i,upgrades[u.Role])) ++changes;
    }
    local missed=0;
    for (local j=0;q.Count<cap && missed<line.len();++j)
        if (offer(n,line[j%line.len()])) missed=0; else ++missed;
    q.Power=this.formationPower(q.Members);
    return q;
};
F.jointShare <- function( main, aux )
{
    local total=main.Power+aux.Power;
    if (total<=0) return false;
    return main.Power>=total*0.50 && main.Power<=total*0.70;
};
F.buildOperation <- function( h, kind, target, ally=null, crisis=false )
{
    if (this.isFrontier(h.Kind)) return this.frontierOrder(h,kind,target,crisis);
    local k=this.missionClass(kind), day=this.D.Day, band=this.period(day), team=ally!=null;
    if (team!=(k==4) || !this.canDispatch(h,kind,target,crisis) || team && (!this.allied(h,ally) || !this.canDispatch(ally,kind,target,crisis))) return this.deferredOrder(h,kind,"capacity");
    local highest=this.tier(h,day,k>=3);
    if (team) highest=::Math.min(highest,this.tier(ally,day,true));
    local lo=band[k][0], hi=band[k][1];
    if (kind=="tide") { lo=::Math.max(28,lo); hi=::Math.min(40,hi+::Math.floor(4*S.Difficulty.fieldPressure(day)).tointeger()); }
    if (lo>hi || lo<1) return this.deferredOrder(h,kind,"day_band");
    local desired=::Math.rand(lo,hi), choice=this.pickLine(h,kind,crisis);
    local partner=team?this.pickLine(ally,kind,crisis):null;
    for (local n=desired;n>=lo;--n)
    for (local tier=highest;tier>=0;--tier)
    {
        local n1=team ? (n*60+50)/100 : n, main=this.template(h,kind,n1,tier,team?60:100,choice);
        if (main==null) continue;
        this.reinforceLine(h,kind,main,team?60:100);
        local payers = [h], quotes=[main], source=[h.UID];
        if (team)
        {
            local second=this.template(ally,kind,n-n1,tier,40,partner);
            this.reinforceLine(ally,kind,second,40);
            if (second==null || !this.jointShare(main,second)) continue;
            payers.push(ally); quotes.push(second); source.push(ally.UID);
        }
        local id=this.next("order"), holds={}, release=[], valid=true, members=[], total=0.0, donor=[];
        foreach (i,owner in payers)
        {
            local q=quotes[i], key=id+"."+owner.UID, charge=clone q.Cost;
            charge.StrategicCrowns <- this.Levy[tier]*(team?(i==0?60:40):100)/100;
            if (!this.reserve(owner,key,charge)) { valid=false; break; }
            release.push([owner,key]);
            holds[owner.UID] <- { Hold=key, Cost=charge, Epoch=owner.Epoch, Owner=owner.Owner, Count=q.Count, Line="Line" in q?q.Line:-1 };
            members.extend(q.Members);
            donor.push(owner.Name);
            total+=q.Power;
        }
        if (!valid) { foreach (pair in release) this.cancel(pair[0],pair[1]); continue; }
        local warn = tier>=2 || team || k>=3;
        local plan={ UID=id, Source=h.UID, Target=target.getID(), Kind=kind, Class=k, Tier=tier, Created=day, Day=day+(warn?5:0), Deadline=day+10,
            State="reserved", Contributors=source, Holds=holds, Members=members, Crisis=crisis, Power=total, Donors=donor,
            Seen=target.isDiscovered(), TargetEpoch=target.getFlags().getAsInt("FH_Epoch") };
        plan.Pure <- "Pure" in main && main.Pure;
        this.bindRaid(plan,target);
        if (kind=="purge" && h.Kind=="holy")
        {
            local court=this.getHub("court");
            if (court!=null) foreach (slot in court.Children)
                if (slot.ID==plan.Target)
                {
                    plan.PurgeNest <- {Slot=slot.UID,Damage=slot.Damage,Pact=this.D.Court.Epoch};
                    break;
                }
        }
        this.D.Plans[id] <- plan;
        if (warn) this.report("warning",h,target,plan.Day,0,plan.Kind,id);
        return plan;
    }
    return this.deferredOrder(h,kind,"budget_or_stock");
};
F.cancelPlan <- function( plan )
{
    if (plan==null || plan.State!="reserved") return;
    foreach (uid,part in plan.Holds)
    {
        local h=this.getHub(uid);
        if (h!=null) this.cancel(h,part.Hold);
    }
    plan.State="cancelled";
    if (plan.UID in this.D.Plans) delete this.D.Plans[plan.UID];
};
F.orderName <- function(h,key)
{
    local dict={patrol="巡逻队",scout="空中巡哨",raid="突袭队",wing_raid="午夜黑潮",wolves="狼骑突击队",hunt="巡猎队",expedition="远征大军",joint="联合远征军",
        tide="地精潮大军",relief="驰援队",counter="反制军",purge="净世焚巢队",reconquest="复国军"};
    return (this.isFrontier(h.Kind)?this.SideNames[h.Kind]:h.Kind=="north"?h.Name:h.Kind=="south"?"城邦":h.Kind=="holy"?"圣廷":"王庭") + (key in dict?dict[key]:"行军队");
};
F.launchPlan <- function( plan )
{
    if (plan==null || plan.State!="reserved" || plan.Day>this.D.Day) return null;
    local h=this.getHub(plan.Source);
    if (h!=null && !this.checkRaid(h,plan,false)) {this.cancelPlan(plan);return null;}
    local dest=this.entity(plan.Target), ok=h!=null && dest!=null && this.D.Day<=plan.Deadline;
    if (ok && dest.getFlags().getAsInt("FH_Epoch")!=plan.TargetEpoch) ok=false;
    if (ok && "PurgeNest" in plan && (!this.validPurgeNest(plan) || dest.isInCombat())) ok=false;
    if (ok && "FrontTask" in plan && !this.validFrontTask(plan.FrontTask)) ok=false;
    if (ok && "Frontier" in plan) ok=this.validateFrontierOrder(plan,h,dest);
    if (ok && "Treaty" in plan)
    {
        local target=this.getHub(dest.getFlags().get("FH_Parent")), slot=this.findChild(target,plan.RaidSlot);
        if (!this.signed() || this.D.Court.Epoch!=plan.Treaty || slot==null || !slot.Active || !this.enemyHub(h,target)) ok=false;
    }
    foreach (uid,part in plan.Holds)
    {
        local other=this.getHub(uid);
        if (!ok || other==null || !(part.Hold in other.Holds) || part.Epoch!=other.Epoch || !this.allied(h,other)
            || !this.canDispatch(other,plan.Kind,dest,plan.Crisis,plan.UID)
            || plan.Tier>this.tier(other,this.D.Day,plan.Class>=3,part.Cost.StrategicCrowns))
        { ok=false; break; }
        foreach (u in plan.Members) if (u.SourceHubUID==uid && !this.readyRole(other,u)) ok=false;
    }
    if (!ok) { this.cancelPlan(plan); return null; }
    local name=this.orderName(h,plan.Kind), g=this.newParty(h,this.site(h),dest,plan.Kind,name,plan.UID in this.D.Parties ? [] : plan.Members,plan.UID);
    if (g==null) { this.cancelPlan(plan); return null; }
    foreach (uid,part in plan.Holds)
    {
        local other=this.getHub(uid);
        this.commit(other,part.Hold,null,g.UID);
        if ("Line" in part && part.Line>=0)
        {
            other.LastLine <- part.Line;
            if(plan.Kind=="expedition") other.LastExpedition <- part.Line;
            if(other==h) g.Line <- part.Line;
        }
        if (plan.Tier>0) other.LastMobilized=this.D.Day;
        if (plan.Tier==3) other.LastTotal=this.D.Day;
    }
    if ("Aim" in plan) {g.Aim <- clone plan.Aim;g.Facility=plan.Aim.Ref;}
    if ("HuntFrom" in plan)
    {
        g.HuntFrom <- clone plan.HuntFrom;
        this.route(this.entity(g.ID),::World.getTileSquare(g.HuntFrom.X,g.HuntFrom.Y),g);
    }
    if ("RaidSlot" in plan)
    {
        g.Treaty <- plan.Treaty;
        g.Facility=plan.RaidSlot;
        g.Objective=plan.Kind;
    }
    if ("PurgeNest" in plan) g.PurgeNest <- plan.PurgeNest;
    g.Pure <- "Pure" in plan && plan.Pure;
    g.Contributors=plan.Contributors;
    if ("Frontier" in plan) this.launchFrontier(plan,g);
    else if ("FrontTask" in plan) this.bindFrontTask(plan,g);
    this.markCompany(g,this.entity(g.ID));
    g.Mission="SpecialOrder" in plan?plan.SpecialOrder:plan.Kind;
    g.CrisisEpoch <- plan.Crisis && "Epoch" in this.D.Crises ? this.D.Crises.Epoch : 0;
    g.StartPower=plan.Power;
    g.Power=plan.Power;
    g.Ends=this.journeyLimit(g,plan.Class>=3?26:14);
    g.Tier <- plan.Tier;
    g.Limit <- this.period(this.D.Day)[9];
    g.Chase <- null;
    g.Contact <- null;
    g.Intel <- null;
    g.PlanBanned <- false;
    g.Objective=g.Mission;
    g.Away <- 0;
    plan.State="sent";
    delete this.D.Plans[plan.UID];
    // Delayed operations have no world party ID until launch.
    if (g.Kind=="purge" && g.Source=="holy")
    {
        local court=this.getHub("court");
        if (court!=null) foreach (a in court.Children)
            if (a.ID==g.Target && a.Active)
            {
                g.Facility=a.UID;
                this.requestRelief(court,a,g);
                break;
            }
    }
    this.report("departed",h,dest,this.D.Day,g.ID,g.Kind,g.UID);
    return g;
};
