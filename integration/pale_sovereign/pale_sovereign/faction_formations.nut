// Shares refer to flexible seats only. A mounted fighter occupies one seat.
local S=::PaleSovereign, F=S.FH;
F.Lines <- {
    north={
        Field={
            [0]=["护路队","foot",35,"bill",15,"crossbow",15,"horse",25,"sky",10],
            [1]=["巡边队","horse",40,"sky",35,"crossbow",10,"foot",15],
            [2]=["皇家突击队","horse",40,"wing",30,"claw",10,"heavy",20],
            [3]=["破甲重锤方阵","heavy",40,"heavy_bill",20,"arbalest",20,"sword",10,"herald",10]
        },
        Guard={
            [0]=["堡门重阵","heavy",35,"heavy_bill",25,"arbalest",20,"sword",10,"horse",10],
            [1]=["鹰巢空防","heavy",30,"heavy_bill",15,"arbalest",15,"horse",10,"wing",25,"claw",5],
            [2]=["矿炉工坊守卫","heavy",35,"foot",25,"arbalest",25,"sergeant",15]
        }
    },
    south={
        Field={
            [0]=["商路护军","conscript",30,"polearm",15,"dromedary",25,"gunner",15,"sky",15],
            [1]=["沙海追袭","dromedary",30,"snake",20,"sky",25,"assassin",10,"conscript",15],
            [2]=["火药炮队","conscript",35,"polearm",20,"gunner",20,"engineer",10,"mortar",5,"sky",10],
            [3]=["炼金焚焰突击队","assassin",25,"gunner",25,"officer",15,"snake",15,"conscript",20]
        },
        Guard={
            [0]=["城墙炮阵","conscript",35,"polearm",20,"gunner",20,"engineer",10,"mortar",5,"officer",10],
            [1]=["绿洲金鹰卫队","conscript",30,"polearm",15,"gunner",10,"dromedary",15,"snake",10,"sky",20],
            [2]=["炼金坊守军","conscript",30,"gunner",30,"assassin",20,"officer",10,"engineer",10]
        }
    },
    court={
        Field={
            [0]=["林路伏击","skirmisher",35,"ambusher",35,"wolf",20,"sky",10],
            [1]=["狼骑派奔袭队","wolf",80,"skirmisher",10,"ambusher",10],
            [2]=["夜蝠派猎空群","bat",35,"batElite",35,"ambusher",20,"skirmisher",10],
            [3]=["毒蛛缚阵队","brood",35,"independent",15,"ambusher",25,"shaman",10,"skirmisher",15]
        },
        Guard={
            [0]=["箭寨毒阵","skirmisher",30,"ambusher",35,"wolf",10,"sky",20,"overseer",5],
            [1]=["蛛巢深穴","skirmisher",25,"ambusher",25,"web",20,"wolf",10,"sky",10,"sapper",10],
            [2]=["夜蝠哨巢","ambusher",35,"sapper",15,"wolf",15,"bat",20,"batElite",10,"overseer",5]
        }
    },
    holy={
        Field={
            [0]=["审判步阵","penitent",25,"monk",20,"oath",20,"hunter",20,"priest",10,"templar",5],
            [1]=["猎巫快队","hunter",30,"horse",30,"sky",20,"monk",15,"priest",5],
            [2]=["纯骑讨伐","horse",70,"sky",30],
            [3]=["终焉圣焰远征队","templar",25,"judge",10,"priest",20,"oath",25,"hunter",20]
        },
        Guard={
            [0]=["修道院圣坛","monk",30,"oath",20,"hunter",25,"priest",10,"templar",15],
            [1]=["飞马圣厩","oath",25,"monk",20,"hunter",20,"priest",10,"sky",25],
            [2]=["圣火守卫","oath",30,"monk",20,"hunter",25,"priest",15,"templar",10]
        }
    }
};
F.LineID <- { Basic=0, Mobile=1, Elite=2, Counter=3, Pure=2, Gate=0, Wing=1, Outpost=2 };
F.LineWeights <- [[90,10,0,0],[72,23,5,0],[58,28,9,5],[45,30,15,10],[38,30,20,12],[33,30,22,15]];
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
F.lineDraw <- function(rng,day,allow)
{
    local weights=clone this.LineWeights[this.lineEra(day)], total=0;
    if (day>30 && allow[this.LineID.Elite] && S.Difficulty.getIntensityScalar()>1.0)
    {
        weights[this.LineID.Basic]-=5;
        weights[this.LineID.Elite]+=5;
    }
    foreach (id,w in weights) if (allow[id]) total+=w;
    if (total==0) return this.LineID.Basic;
    local roll=rng.nextInt(1,total);
    foreach (id,w in weights) if (allow[id])
    {
        roll-=w;
        if (roll<=0) return id;
    }
    return this.LineID.Basic;
};
F.lineSeed <- function(h,kind)
{
    if (!("LineSeed" in h)) h.LineSeed <- ::Math.rand(1,99991);
    local n=(h.LineSeed+this.D.Day*37)%99991;
    for (local i=0;i<kind.len();++i) n=(n*31+kind[i])%99991;
    return n*17011+1;
};
F.counterLine <- function(home,h=null,wet=false)
{
    local giant=false, dead=this.isCrisis("undead");
    if (h!=null && "Profile" in h && h.Profile!=null && this.D.Day-h.Profile.Seen<=30 && this.D.Day>=h.Profile.Ready)
    {
        local r=h.Profile.Ratios;
        giant="giant" in r && r.giant>=25;
        dead=dead || "undead" in r && r.undead>=60;
    }
    if (home=="north") return giant || dead || this.isCrisis("barbarian");
    if (home=="south") return giant || dead || this.isCrisis("barbarian");
    if (home=="holy") return this.isCrisis("undead");
    return home=="court" && (wet || this.D.Court.Faction=="spider");
};
F.pureOpen <- function(h,kind)
{
    if(h.Kind!="holy" || this.D.Day<101 || ["raid","purge","hunt","expedition","pursuit"].find(kind)==null ||
        !this.operating(h,0) || !this.operating(h,1) || !S.Flight.isEnabled() || !S.Mounts.Enemies.isEnemyMountsEnabled() ||
        !this.supplied(h,"SanctumAerie") || ("LastLine" in h && h.LastLine==this.LineID.Pure) || (kind=="expedition" && "LastExpedition" in h && h.LastExpedition==this.LineID.Pure)) return false;
    foreach(p in this.D.Plans) if(p.State=="reserved" && "Pure" in p && p.Pure) return false;
    foreach(g in this.D.Parties) if("Pure" in g && g.Pure && g.State!="closing") return false;
    return true;
};
F.pickLine <- function(h,kind,crisis=false)
{
    if(["patrol","raid","hunt","purge","expedition","pursuit","relief","joint","reconquest","counter"].find(kind)==null) return null;
    local home=h.Kind, day=this.D.Day, era=this.lineEra(day), seed=this.lineSeed(h,kind);
    local rng=S.Mounts.Enemies.makeRng(seed), ride=S.Mounts.Enemies.isEnemyMountsEnabled();
    local air=ride && this.operating(h,0) && S.Flight.isEnabled();
    if (this.pureOpen(h,kind) && rng.nextInt(1,100)<=[0,0,0,8,12,15][era])
        return {Index=this.LineID.Pure,Seed=seed,Crisis=crisis};
    local wet=false;
    if (home=="court")
    {
        local site=this.site(h), tt=::Const.World.TerrainType;
        if (site!=null) wet=[tt.Forest,tt.AutumnForest,tt.Swamp,tt.LeaveForest].find(site.getTile().Type)!=null;
    }
    local allow=[true,true,false,this.counterLine(home,h,wet)];
    if (home=="north")
    {
        allow[1]=ride && this.operating(h,1);
        allow[2]=day>=100 && air && this.operating(h,1) && this.operating(h,2) && this.available(h,"SkyAeriePool")>=28;
        allow[3]=allow[3] && this.operating(h,2);
    }
    if (home=="south")
    {
        allow[1]=ride && this.operating(h,1);
        allow[2]=day>=61 && this.operating(h,2) && this.available(h,"AlchemyPowder")>=80;
        allow[3]=allow[3] && allow[2];
    }
    if (home=="court")
    {
        allow[1]=ride && this.operating(h,1);
        allow[2]=air && day>=60 && (!::World.getTime().IsDaytime || this.D.Court.Faction=="bat");
        allow[3]=allow[3] && this.operating(h,2) && this.available(h,"SpiderBrood")>=16;
    }
    if (home=="holy") allow[1]=air && this.operating(h,1);
    return {Index=this.lineDraw(rng,day,allow),Seed=seed,Crisis=crisis};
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
        case "brood": return ["rider",d>=61 && rng.nextInt(1,100)<=40?"giant_spider":"venomfang_spider"];
        case "independent": return strength>=150?["spider","wild_giant_spider"]:null;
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
    local pure=home=="holy" && index==this.LineID.Pure, rare=index==this.LineID.Elite, counterLine=index==this.LineID.Counter;
    if(rare && tier>0 || pure && !this.pureOpen(h,kind)) return null;
    local line=this.Lines[home].Field[index], raw=0.0, members=[], costs={}, air=0, ground=0, counter=0;
    local normal=this.BasicLine[home], defs=::Const.World.Spawn.Troops;
    for(local i=0;i<::Math.max(n,requested);++i) raw+=defs[this.Troop[home][normal[i%normal.len()]]].Strength;
    local mult=S.Difficulty.getArmyMult(d);
    local budget=S.Difficulty.applySoftCap(raw,raw*(mult+tier*0.05),"party",d).Effective;
    local pressure=S.Difficulty.fieldPressure(d);
    // Keep the headcount expansion inside the same scaled budget, including riders.
    local seats=n;
    if(!rare && pressure>0)
        seats=::Math.max(n,::Math.min((k==1?28:k==2?34:("Crisis" in choice && choice.Crisis?48:46))*share/100,n+::Math.floor(n*pressure*0.35).tointeger()));
    local power=0.0, changes=0, upgrades=this.EliteLine[home], owner=this;
    local strength=::Math.minf(budget,raw*(1.0+pressure*0.5));
    local options=this.seats(line,seats);
    local fallback={north="foot",south="conscript",court="ambusher",holy="penitent"};
    local weakLeft=this.weakMaximum("skirmisher",seats,d,rare || k>=3);
    local kit=this.lineEquipment(home,index,false);
    local fixed=[];
    if(!rare && !counterLine) foreach(r in this.counterChoices(h,d))
        for(local j=0;j<seats*r.Percent/100 && fixed.len()<seats*(d<=150?15:20)/100;++j)
            fixed.push(this.counterUnit(h,r.Key,j,kind));
    local nUp=::Math.floor(n*pressure*(d>150?0.3:0.15)).tointeger()+tier;
    local pace=[25,60,85,100,100,100][this.lineEra(d)]*S.Mounts.Enemies.getEnemyRateMult();
    local put=function(spec,champ=false)
    {
        if(spec==null) return false;
        if (home=="court" && spec[0]=="skirmisher" && weakLeft<=0) spec=["ambusher",""];
        local u=owner.unit(h,spec[0],spec[1],champ);
        owner.lineKit(u,kit,rng);
        if(!owner.readyRole(h,u)) return false;
        local price=owner.priceUnit(h,u.Role,u.Mount,u.Champion,u.Bloodline);
        if(price==null) return false;
        local cost=owner.plus(clone costs,price.Cost);
        if(!owner.quote(h,cost)) return false;
        owner.chargeUnit(h,u,price);
        costs=cost;
        power+=owner.rolePower(h,u);
        members.push(u);
        if (home=="court" && u.Role=="skirmisher") --weakLeft;
        if(u.Mount!="" && u.Role!="spider") { if(S.Flight.isFlyingMount(u.Mount)) ++air; else ++ground; }
        return true;
    };
    foreach(i,key in options)
    {
        local spec=this.lineSpec(h,key,i,strength,d,kind,rng);
        if(!rare && spec!=null && spec[1]=="" && counter<fixed.len() && put(fixed[counter])) { ++counter; continue; }
        if (pure && spec!=null && spec[1]=="sanctum_pegasus" && strength>=420 && rng.nextInt(1,100)<=25) spec=["templar","sanctum_gryphon"];
        if(spec!=null && spec[1]!="" && spec[0]!="spider" && rng.nextInt(1,100)>pace)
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
            local stepRole=home=="south"?"slave":(home=="court"?"skirmisher":fallback[home]);
            local v=this.unit(h,stepRole);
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
    local home=h.Kind, rng=S.Mounts.Enemies.makeRng(this.lineSeed(h,"guard"));
    local air=S.Flight.isEnabled() && S.Mounts.Enemies.isEnemyMountsEnabled() && this.operating(h,0);
    local gate=home=="court"?this.operating(h,2):air, side=this.LineID.Gate;
    local post=home=="court"?air && !::World.getTime().IsDaytime:
        home=="holy"?this.isCrisis("undead"):this.operating(h,2);
    if (post && (home=="holy" || rng.nextInt(1,100)<=35)) side=this.LineID.Outpost;
    else if (gate && rng.nextInt(1,100)<=65) side=this.LineID.Wing;
    h.DefenseLine <- side;
    local free=[], command=["sergeant","standard","fencer","paladin","spider","shaman","judge","inquisitor","hunter_champ"];
    foreach(i,u in h.Roster)
        if(!u.Boss && !u.Champion && u.Facility<0 && command.find(u.Role)==null) free.push(i);
    local weak=this.weakMaximum("skirmisher",free.len(),this.D.Day,true);
    foreach(j,key in this.seats(this.Lines[home].Guard[side],free.len()))
    {
        local i=free[j], old=h.Roster[i];
        // These are permanent jobs. Late recruits are paid for only when the job opens.
        if (home=="court" && key=="skirmisher" && weak--<=0) key=j%3==0?"sapper":"ambusher";
        local spec=this.lineSpec(h,key,j,1000,::Math.max(150,this.D.Day),"guard",rng);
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
        this.lineKit(job,this.lineEquipment(home,side,true),rng);
        h.Roster[i]=job;
    }
};
// Retrain only an intact seat. Losses follow the normal, slower replacement path.
F.trainGuard <- function(h,i,u,day)
{
    if(!("Training" in u) || day<u.Training.Day || day<=h.LastBattle+2 || u.HP<1000 || !u.Alive || !u.InService) return false;
    local task=u.Training, v=this.unit(h,task.Role,task.Mount,u.Champion,u.Slot,u.Index);
    if(!this.readyRole(h,v)) return false;
    local price=this.priceUnit(h,v.Role,v.Mount,v.Champion,v.Bloodline);
    if(price==null || !this.debit(h,"train."+u.UID,price.Cost,true)) return false;
    this.chargeUnit(h,v,price);
    h.Roster[i]=v;
    return true;
};

// Equipment choices are part of a job, not a battle-time reroll.
F.lineEquipment <- function(home,index,guard)
{
    if (!guard && index==this.LineID.Counter && home=="north") return "hammer";
    if (home=="south" && index==(guard?this.LineID.Outpost:this.LineID.Counter)) return "alchemy";
    return "";
};
F.lineKit <- function(u,mode,rng)
{
    local role="Role" in u ? u.Role : u.Key;
    if (mode=="hammer" && (role=="heavy" || role=="RF_FootmanHeavy") && rng.nextInt(1,100)<=45)
        u.EquipmentMode <- rng.nextInt(1,2)==1?"warhammer":"two_handed_hammer";
    if (mode=="alchemy")
    {
        if (role=="assassin" || role=="Assassin") u.EquipmentMode <- rng.nextInt(1,2)==1?"fire_bomb_item":"daze_bomb_item";
        if (role=="officer" || role=="Officer") u.EquipmentMode <- "fire_oil";
    }
};
F.applyLineKit <- function(actor,mode)
{
    if (actor==null || ::MSU.isNull(actor) || mode=="" || actor.getFlags().has("FH_LineKit")) return;
    local items=actor.getItems(), slot=::Const.ItemSlot, main=items.getItemAtSlot(slot.Mainhand);
    actor.getFlags().set("FH_LineKit",mode);
    if (mode=="fire_oil")
    {
        if (main!=null) ::Elemental.coat(main,0);
        return;
    }
    if (mode=="fire_bomb_item" || mode=="daze_bomb_item")
    {
        if (items.hasEmptySlot(slot.Bag)) this.give(actor,"tools/"+mode,true,false);
        return;
    }
    if (mode!="warhammer" && mode!="two_handed_hammer") return;
    if (main!=null) items.unequip(main);
    local other=items.getItemAtSlot(slot.Offhand);
    if (other!=null && mode=="two_handed_hammer") items.unequip(other);
    this.give(actor,"weapons/"+mode,false,false);
};
F.localKitCallback <- function(t,u)
{
    if (!("EquipmentMode" in u)) return;
    local mode=u.EquipmentMode, old="Callback" in t?t.Callback:null;
    t.Callback <- function(a,tag)
    {
        if (old!=null) old(a,tag);
        F.applyLineKit(a,mode);
    };
};
F.replacementJob <- function(h,u,day)
{
    if (u.Facility>=0 || u.Champion || u.Boss || !(u.Role in this.WeakLimit)) return u.Role;
    local n=0, low=0;
    foreach (other in h.Roster)
    {
        if (other.Boss || other.Champion || other.Facility>=0) continue;
        ++n;
        if (other!=u && other.Alive && other.InService && other.Role==u.Role) ++low;
    }
    if (low<this.weakMaximum(u.Role,n,day,true)) return u.Role;
    if (h.Kind=="court") return u.Index%3==1?"sapper":"ambusher";
    if (this.isFrontier(h.Kind)) return this.frontierFoot(h,u.Index);
    return u.Role;
};
