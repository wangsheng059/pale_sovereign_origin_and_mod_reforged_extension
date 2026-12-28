// Shares refer to flexible seats only. A mounted fighter occupies one seat.
local S=::PaleSovereign, F=S.FH;
F.Lines <- {
    north=[
        ["护路队","foot",35,"bill",15,"crossbow",15,"horse",25,"sky",10],
        ["巡边队","horse",40,"sky",35,"crossbow",10,"foot",15],
        ["皇家突击队","horse",40,"wing",30,"claw",10,"heavy",20],
        ["堡门","heavy",35,"heavy_bill",25,"arbalest",20,"sword",10,"horse",10],
        ["鹰巢","heavy",30,"heavy_bill",15,"arbalest",15,"horse",10,"wing",25,"claw",5]],
    south=[
        ["商路护军","conscript",30,"polearm",15,"dromedary",25,"gunner",15,"sky",15],
        ["沙海追袭","dromedary",30,"snake",20,"sky",25,"assassin",10,"conscript",15],
        ["炮队","conscript",35,"polearm",20,"gunner",20,"engineer",10,"mortar",5,"sky",10],
        ["城墙","conscript",35,"polearm",20,"gunner",20,"engineer",10,"mortar",5,"officer",10],
        ["绿洲","conscript",30,"polearm",15,"gunner",10,"dromedary",15,"snake",10,"sky",20]],
    court=[
        ["林路伏击","skirmisher",35,"ambusher",35,"wolf",20,"sky",10],
        ["狼骑派","wolf",80,"skirmisher",10,"ambusher",10],
        ["夜蝠派","bat",35,"batElite",35,"ambusher",20,"skirmisher",10],
        ["箭寨","skirmisher",30,"ambusher",35,"wolf",10,"sky",20,"overseer",5],
        ["蛛巢","skirmisher",25,"ambusher",25,"web",20,"wolf",10,"sky",10,"sapper",10]],
    holy=[
        ["审判步阵","penitent",25,"monk",20,"oath",20,"hunter",20,"priest",10,"templar",5],
        ["猎巫快队","hunter",30,"horse",30,"sky",20,"monk",15,"priest",5],
        ["纯骑讨伐","horse",70,"sky",30],
        ["修道院","monk",30,"oath",20,"hunter",25,"priest",10,"templar",15],
        ["飞马圣厩","oath",25,"monk",20,"hunter",20,"priest",10,"sky",25]]
};
F.seats <- function(line,n)
{
    local list=[], remain=[];
    for(local i=1;i<line.len();i+=2)
    {
        local points=n*line[i+1];
        for(local j=0;j<points/100;++j) list.push(line[i]);
        remain.push([points%100,i]);
    }
    remain.sort(@(a,b) a[0]==b[0]?a[1]<=>b[1]:b[0]<=>a[0]);
    for(local i=0;list.len()<n;++i) list.push(line[remain[i][1]]);
    return list;
};
F.lineEra <- @(day) day<=30?0:day<=60?1:day<=100?2:day<=150?3:day<=200?4:5;
F.lineDraw <- function(rng,b,c,last)
{
    local weights=[100-b-c,b,c];
    if(last>=0 && last<3) weights[last]/=2;
    local pick=rng.nextInt(1,weights[0]+weights[1]+weights[2]);
    return pick<=weights[0]?0:pick<=weights[0]+weights[1]?1:2;
};
F.pureOpen <- function(h,kind)
{
    if(h.Kind!="holy" || this.D.Day<101 || ["raid","purge","hunt","expedition","pursuit"].find(kind)==null ||
        !this.operating(h,0) || !this.operating(h,1) || !S.Flight.isEnabled() || !S.Mounts.Enemies.isEnemyMountsEnabled() ||
        ("LastLine" in h && h.LastLine==2) || (kind=="expedition" && "LastExpedition" in h && h.LastExpedition==2)) return false;
    foreach(p in this.D.Plans) if(p.State=="reserved" && "Pure" in p && p.Pure) return false;
    foreach(g in this.D.Parties) if("Pure" in g && g.Pure && g.State!="closing") return false;
    return true;
};
F.pickLine <- function(h,kind,crisis=false)
{
    if(["patrol","raid","hunt","purge","expedition","pursuit","relief","joint","reconquest","counter"].find(kind)==null) return null;
    local home=h.Kind, day=this.D.Day, era=this.lineEra(day), rng=S.Mounts.Enemies.makeRng(::Math.rand(1,2147483646));
    crisis=crisis || (home=="north" && this.isCrisis("noble")) || (home=="court" && this.isCrisis("greenskins")) ||
        ((home=="holy" || home=="south") && this.isCrisis("holy")) || (home=="holy" && this.isCrisis("undead"));
    local air=this.operating(h,0) && S.Flight.isEnabled() && S.Mounts.Enemies.isEnemyMountsEnabled();
    local speed=[10,25,30,35,40,40][era], rare=[0,4,8,10,15,17][era], last="LastLine" in h?h.LastLine:-1;
    if(kind=="raid" || kind=="hunt" || kind=="pursuit") speed+=10;
    if(era>0 && S.Difficulty.getIntensityScalar()>1.0) rare+=5;
    if(era>0 && crisis) rare+=5;
    if(home=="north" && (!air || day<100 || !this.operating(h,1) || !this.operating(h,2))) rare=0;
    if(home=="south") rare=day<61 || !this.operating(h,2) || this.available(h,"AlchemyPowder")<40?0:rare+5;
    if(home=="court")
    {
        if(!air || day<60) rare=0;
        else if(this.D.Court.Faction=="bat" && !::World.getTime().IsDaytime) rare+=day>150?10:5;
        if(!this.operating(h,1)) speed=0;
    }
    if(home=="holy") { rare=0; if(crisis && era>0) speed+=5; }
    local index=this.lineDraw(rng,speed,::Math.min(crisis || kind!="patrol"?25:20,rare),last);
    // Keep the conditional probability independent of the repeat penalty on A/B.
    if(this.pureOpen(h,kind) && rng.nextInt(1,100)<=[0,0,0,8,12,15][era]) index=2;
    return {Index=index,Seed=rng.nextInt(1,2147483646)};
};
F.lineSpec <- function(h,key,i,strength,d,kind,rng)
{
    local home=h.Kind;
    switch(key)
    {
        case "sky": return this.chooseRider(h,true,i,strength,d,kind,rng);
        case "horse": return this.chooseRider(h,false,i,strength,d,kind,rng);
        case "wing": return d>=65 && strength>=260?["pegasus","royal_pegasus"]:null;
        case "claw": return d>=100 && strength>=420?["gryphon","royal_gryphon"]:null;
        case "dromedary": return ["camel",d<61?"camel":"war_camel"];
        case "snake": return d>=61?["serpent","serpent_mount"]:null;
        case "wolf": return ["rider","dire_mount_wolf"];
        case "web": return ["rider","venomfang_spider"];
        case "bat": return d>=45 && strength>=150?["bat_rider","cave_bat"]:null;
        case "batElite": return d>=60 && strength>=220?["hunter","sky_hunter_bat"]:null;
    }
    if(d<=30 && ["assassin","gunner","templar","oath","priest"].find(key)!=null)
        return [home=="holy"?"monk":"conscript",""];
    return [key,""];
};
// A plan draws once. Size and funding retries reuse the same seed and doctrine.
F.lineTemplate <- function(h,kind,n,tier,share,choice,index,requested=0)
{
    local home=h.Kind, d=this.D.Day, rng=S.Mounts.Enemies.makeRng(choice.Seed), k=this.missionClass(kind);
    local pure=home=="holy" && index==2, rare=index==2;
    if(rare && tier>0 || pure && !this.pureOpen(h,kind)) return null;
    local line=this.Lines[home][index], raw=0.0, members=[], costs={}, air=0, ground=0, counter=0;
    local normal=this.BasicLine[home], defs=::Const.World.Spawn.Troops;
    for(local i=0;i<::Math.max(n,requested);++i) raw+=defs[this.Troop[home][normal[i%normal.len()]]].Strength;
    local mult=S.isActive()?S.Difficulty.getExtraMult("party",d):1.0;
    local budget=S.Difficulty.applySoftCap(raw,raw*(mult+tier*0.05),"party",d).Effective;
    local pressure=S.Difficulty.fieldPressure(d);
    // Keep the headcount expansion inside the same scaled budget, including riders.
    local seats=n;
    if(!rare && pressure>0)
        seats=::Math.max(n,::Math.min((k==1?28:k==2?34:42)*share/100,n+::Math.floor(n*pressure*0.35).tointeger()));
    local power=0.0, changes=0, upgrades=this.EliteLine[home], owner=this;
    local strength=::Math.minf(budget,raw*(1.0+pressure*0.5));
    local options=this.seats(line,seats);
    local fallback={north="foot",south="conscript",court="skirmisher",holy="penitent"};
    local fixed=[];
    if(!rare) foreach(r in this.counterChoices(h,d))
        for(local j=0;j<seats*r.Percent/100 && fixed.len()<seats*(d<=150?15:20)/100;++j)
            fixed.push(this.counterUnit(h,r.Key,j,kind));
    local nUp=::Math.floor(n*pressure*(d>150?0.3:0.15)).tointeger()+tier;
    local pace=[25,60,85,100,100,100][this.lineEra(d)]*S.Mounts.Enemies.getEnemyRateMult();
    local put=function(spec,champ=false)
    {
        if(spec==null) return false;
        local u=owner.unit(h,spec[0],spec[1],champ);
        if(!owner.readyRole(h,u)) return false;
        local price=owner.priceUnit(h,u.Role,u.Mount,u.Champion,u.Bloodline);
        if(price==null) return false;
        local cost=owner.plus(clone costs,price.Cost);
        if(!owner.quote(h,cost)) return false;
        owner.chargeUnit(h,u,price);
        costs=cost;
        power+=owner.rolePower(h,u);
        members.push(u);
        if(u.Mount!="") { if(S.Flight.isFlyingMount(u.Mount)) ++air; else ++ground; }
        return true;
    };
    foreach(i,key in options)
    {
        local spec=this.lineSpec(h,key,i,strength,d,kind,rng);
        if(!rare && spec!=null && spec[1]=="" && counter<fixed.len() && put(fixed[counter])) { ++counter; continue; }
        if(spec!=null && spec[1]!="" && rng.nextInt(1,100)>pace)
        {
            if(rare) return null;
            spec=null;
        }
        if(!rare && spec!=null && spec[1]=="" && changes<nUp && key in upgrades && key!="guerrilla" &&
            !(home=="south" && key=="gunner") && !(home=="court" && changes>=::Math.max(1,n/10)) &&
            (changes<tier || rng.nextInt(1,100)<=40) && put([upgrades[key],""],tier>=2 && changes==0))
        { ++changes; continue; }
        if(put(spec)) continue;
        if(rare && !(home=="south" && key=="sky")) return null;
        local sub=key=="sky" || key=="wing" || key=="claw" ?
            {north="crossbow",court="ambusher",south="polearm",holy="hunter"}[home] : fallback[home];
        if(!put([sub,""]) && !put([home=="south"?"aux":fallback[home],""])) return null;
    }
    if(changes<tier || home=="north" && rare && strength<420 || home=="south" && rare && options.find("mortar")==null) return null;
    // Remove optional rank-and-file only, never split a specialist or fall below mission size.
    for(local i=members.len()-1;i>=0 && power>budget+0.01 && !rare && members.len()>n;--i)
    {
        local u=members[i];
        if(u.Champion || u.Mount!="" || u.Role=="mortar" || u.Role=="engineer" || pure) continue;
        power-=this.rolePower(h,u);
        foreach(pool,qty in u.Paid) costs[pool]-=qty;
        members.remove(i);
    }
    // Preserve minimum headcount. When the day budget is tight, step down
    // expensive seats rather than cancelling an entire early patrol.
    if(!rare && tier==0 && power>budget+0.01)
    {
        for(local pass=0;pass<2 && power>budget+0.01;++pass)
        for(local i=members.len()-1;i>=0 && power>budget+0.01;--i)
        {
            local u=members[i];
            if(u.Champion || (pass==0 && u.Mount!="")) continue;
            local v=this.unit(h,home=="south"?"slave":fallback[home]);
            local gain=this.rolePower(h,u)-this.rolePower(h,v);
            if(gain<=0) continue;
            local after=clone costs;
            foreach(pool,qty in u.Paid) after[pool]-=qty;
            this.plus(after,this.listCost([v],h));
            if(!this.quote(h,after)) continue;
            if(u.Mount!="") { if(S.Flight.isFlyingMount(u.Mount)) --air; else --ground; }
            costs=after; power-=gain; members[i]=v;
        }
    }
    if(power>budget+0.01 || pure && (ground+air!=n || !ground || !air)) return null;
    if (tier>=2 && this.scoutCommand(h,members,budget,choice.Seed))
    {
        power=this.formationPower(members);
        costs=this.listCost(members,h);
    }
    return {Members=members,Cost=costs,Power=power,Raw=raw,Budget=budget,Count=members.len(),Riders=ground+air,
        Air=air,Ground=ground,Changes=changes,Counter=counter,Tier=tier,Line=index,Pure=pure};
};
F.guardLine <- function(h)
{
    local home=h.Kind, gate=home=="court"?2:0;
    local side=::Math.rand(1,100)<=(this.operating(h,gate)?65:35)?4:3;
    if(!this.operating(h,gate) || home!="court" && !S.Flight.isEnabled()) side=3;
    if(home=="south" && !this.operating(h,2) && this.operating(h,0)) side=4;
    h.DefenseLine <- side;
    local free=[], command=["sergeant","standard","fencer","paladin","spider","shaman","judge","inquisitor","hunter_champ"];
    foreach(i,u in h.Roster)
        if(!u.Boss && !u.Champion && u.Facility<0 && command.find(u.Role)==null) free.push(i);
    local rng=S.Mounts.Enemies.makeRng(::Math.rand(1,2147483646));
    foreach(j,key in this.seats(this.Lines[home][side],free.len()))
    {
        local i=free[j], old=h.Roster[i];
        // These are permanent jobs. Late recruits are paid for only when the job opens.
        local spec=this.lineSpec(h,key,j,1000,150,"guard",rng);
        if(spec==null) spec=[this.supplyRole[home],""];
        local unlock=spec[0]=="gryphon"?100:spec[0]=="pegasus" || spec[1]=="sanctum_pegasus"?65:
            spec[1]=="golden_eagle"?100:spec[0]=="eagle" || spec[1]=="sky_hunter_bat"?60:
            spec[1]=="cave_bat"?45:spec[0]=="gunner" || spec[0]=="mortar" || spec[0]=="engineer"?31:1;
        local job=this.unit(h,spec[0],spec[1],false,old.Slot,j);
        if(unlock>this.D.Day || !this.readyRole(h,job))
        {
            local role={north="arbalest",court="ambusher",south="polearm",holy="oath"}[home];
            job=this.unit(h,role,"",false,old.Slot,j);
            job.Training <- {Role=spec[0],Mount=spec[1],Day=unlock};
        }
        h.Roster[i]=job;
    }
};
// Retrain only an intact seat. Losses follow the normal, slower replacement path.
F.trainGuard <- function(h,i,u,day)
{
    if(!("Training" in u) || day<u.Training.Day || day<=h.LastBattle+2 || u.HP<1000 || !u.Alive || !u.InService) return false;
    local task=u.Training, v=this.unit(h,task.Role,task.Mount,false,u.Slot,u.Index);
    if(!this.readyRole(h,v)) return false;
    local price=this.priceUnit(h,v.Role,v.Mount);
    if(price==null || !this.debit(h,"train."+u.UID,price.Cost,true)) return false;
    this.chargeUnit(h,v,price);
    h.Roster[i]=v;
    return true;
};
