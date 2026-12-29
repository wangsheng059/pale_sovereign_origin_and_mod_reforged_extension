// Native forces pay with the generated roster's strength, not a second difficulty roll.
local S=::PaleSovereign,F=S.FH;
F.WildLines <- {
    orc=[
        ["战猪突击","boar",35,"OrcWarrior",30,"OrcYoung",20,"OrcBerserker",15],
        ["翼袭","OrcSkyRaider",25,"OrcWyvernRider",10,"WildWyvernYoung",15,"OrcWarrior",30,"OrcYoung",20],
        ["军阀营","OrcWarrior",45,"OrcBerserker",20,"OrcYoung",20,"boar",15],
        ["龙巢","OrcWarrior",35,"OrcYoung",20,"dragon",20,"wyvern",20,"OrcBerserker",5]],
    barbarian=[
        ["追猎","BarbarianMarauder",50,"BarbarianThrall",20,"Warhound",20,"FrostEagle",10],
        ["破阵","BarbarianChampion",35,"BarbarianMarauder",45,"BarbarianDrummer",5,"pack",15],
        ["山寨","BarbarianMarauder",45,"BarbarianThrall",15,"BarbarianChampion",25,"BarbarianDrummer",5,"Warhound",10],
        ["鹰巢","BarbarianMarauder",45,"BarbarianChampion",20,"Warhound",15,"FrostEagle",20]],
    bandit=[
        ["拦路","BanditThug",40,"BanditRaider",35,"BanditMarksmanLOW",25],
        ["劫货","BanditRaider",40,"nag",30,"BanditMarksman",20,"RF_BanditMarauderTough",10],
        ["木寨","RF_BanditRaiderTough",40,"BanditMarksman",35,"RF_BanditPillager",15,"RR_BanditVeteran",10],
        ["盗匪据点","BanditRaider",40,"RF_BanditMarauderTough",25,"BanditMarksman",20,"nag",15]],
    nomad=[
        ["沙路劫掠","NomadCutthroat",30,"NomadOutlaw",35,"NomadSlinger",15,"NomadArcher",20],
        ["追猎","NomadOutlaw",35,"beast",25,"NomadArcher",30,"DesertStalker",10],
        ["帐营","NomadOutlaw",45,"NomadArcher",30,"NomadSlinger",15,"DesertDevil",10],
        ["精锐营","NomadOutlaw",40,"NomadArcher",25,"Executioner",10,"DesertDevil",10,"beast",15]],
    ancient=[
        ["军团巡行","SkeletonLight",40,"SkeletonMedium",35,"SkeletonMediumPolearm",25],
        ["仪仗卫队","SkeletonMedium",40,"SkeletonMediumPolearm",30,"SkeletonHeavy",25,"SkeletonPriest",5],
        ["墓门","SkeletonMedium",55,"SkeletonMediumPolearm",35,"SkeletonHeavy",10],
        ["神殿","SkeletonMedium",35,"SkeletonMediumPolearm",30,"SkeletonHeavy",25,"SkeletonPriest",10]],
    zombie=[
        ["尸潮","Zombie",65,"ZombieYeoman",25,"PaleBarrowCrows",10],
        ["亡者护送","Zombie",35,"ZombieYeoman",35,"ZombieKnight",15,"Ghost",10,"Necromancer",5],
        ["荒坟","Zombie",50,"ZombieYeoman",25,"Ghost",10,"PaleBarrowCrows",15],
        ["死灵巢穴","ZombieYeoman",50,"ZombieKnight",20,"Ghost",10,"Zombie",15,"Necromancer",5]],
    draugr=[
        ["古道巡卫","RF_DraugrWarrior",60,"RF_DraugrHuskarl",25,"RFDraugrFrostRaven",15],
        ["鸦群猎队","RF_DraugrWarrior",40,"RF_DraugrHuskarl",20,"RFDraugrFrostRaven",40],
        ["墓室","RF_DraugrWarrior",50,"RF_DraugrHuskarl",30,"RFDraugrFrostRaven",20],
        ["外庭鸦巢","RF_DraugrWarrior",35,"RF_DraugrHuskarl",20,"RFDraugrFrostRaven",45]],
    blood=[
        ["陵卫","PaleMummyGuard",65,"Vampire",25,"VampiricBat",10],
        ["夜猎","PaleMummyGuard",40,"Vampire",40,"VampiricBat",20],
        ["内陵","PaleMummyGuard",70,"Vampire",25,"VampiricBat",5],
        ["血巢","PaleMummyGuard",50,"Vampire",35,"VampiricBat",15]],
    cult=[
        ["猎俘","Cultist_Fanatic",40,"Cultist_Hunter",30,"Cultist_Mancatcher",20,"Cultist_Preacher",10],
        ["行祭","Cultist_Fanatic",40,"Cultist_Fanatic_Enlightened",25,"Cultist_Acolyte",15,"Cultist_Defiler",10,"Cultist_Hunter",10],
        ["祭坛","Cultist_Fanatic",40,"Cultist_Fanatic_Enlightened",20,"Cultist_Acolyte",15,"Cultist_Hunter",20,"Cultist_High_Priest",5],
        ["囚营","Cultist_Fanatic",45,"Cultist_Mancatcher",25,"Cultist_Hunter",20,"Cultist_Preacher",10]]
};
F.LocalFoot <- { orc="OrcYoung",barbarian="BarbarianThrall",bandit="BanditThug",nomad="NomadCutthroat",
    ancient="SkeletonLight",zombie="Zombie",draugr="RF_DraugrThrall",blood="PaleMummyGuard",cult="Cultist_Fanatic",
    court="GoblinSkirmisher",north="Footman",south="Conscript",holy="PaleCrusaderMonk" };
// Only these ordinary troops can be exchanged. Unique actors, escorts, standard bearers,
// officers, named leaders, quest actors and pre-mounted variants stay in place.
F.lineKeys <- function()
{
    if("LineScripts" in this) return this.LineScripts;
    local defs=::Const.World.Spawn.Troops, keys={};
    local add=function(home,key){ if(key in defs) keys[defs[key].Script] <- home; };
    foreach(home,rows in this.WildLines)
        foreach(line in rows) for(local i=1;i<line.len();i+=2) add(home,line[i]);
    foreach(home,tags in {
        orc="OrcYoungLOW OrcWarriorLOW",barbarian="RR_BarbarianAxeHurler RR_BarbarianIronbreaker",
        bandit="BanditRaiderLOW RF_BanditThugTough RF_BanditPillagerTough RF_BanditMarauder RF_BanditOutlaw RF_BanditVandal RF_BanditHighwayman RF_BanditSharpshooter RR_BanditSkirmisher RR_BanditCrossbowman",
        nomad="RR_NomadDervish RR_NomadSandStalker RR_NomadDesertHawk",ancient="SkeletonHeavyPolearm RF_SkeletonMediumElite RF_SkeletonMediumElitePolearm RF_SkeletonHeavyElite",
        draugr="RF_DraugrThrall",blood="VampireLOW",
        court="GoblinAmbusher GoblinSkirmisher GoblinAmbusherLOW GoblinSkirmisherLOW",
        north="Footman Arbalester Billman Greatsword RF_FootmanHeavy RF_ArbalesterHeavy RF_BillmanHeavy RF_Squire Knight",
        south="Conscript ConscriptPolearm Gunner Slave Assassin",
        holy="PaleCrusaderBattleMonk PaleCrusaderMonk PaleCrusaderOathbringer PaleCrusaderWitchHunter PaleCrusaderPriest PaleCrusaderPaladin"
    }) foreach(key in ::split(tags," ")) add(home,key);
    this.LineScripts <- keys;
    return keys;
};
F.localLine <- function(p,home,d,guard,rng,s)
{
    local flags=p.getFlags(), id="FH_Defense_"+home, central=home in this.Lines;
    if(guard && flags.has(id)) return flags.getAsInt(id);
    local tt=::Const.World.TerrainType,t=p.getTile().Type, night=!::World.getTime().IsDaytime;
    local high=t==tt.Mountains || t==tt.Hills, wet=t==tt.Swamp || t==tt.Forest || t==tt.AutumnForest || t==tt.LeaveForest;
    local fit=home=="court" || home=="orc"?wet:home=="barbarian" || home=="draugr" || home=="north"?high:
        home=="south" || home=="nomad"?t==tt.Oasis || t==tt.Desert:home=="blood" || home=="zombie"?night:home=="bandit"?p.getTile().HasRoad:false;
    local flight=S.Flight.isEnabled(), mounts=S.Mounts.Enemies.isEnemyMountsEnabled();
    if (guard)
    {
        if (!central) return rng.nextInt(1,100)<=(fit?65:35)?3:2;
        local post=home=="court"?night && flight && mounts:home=="holy"?this.isCrisis("undead"):high || home=="south" && t==tt.Desert;
        if (post && rng.nextInt(1,100)<=(home=="holy"?90:45)) return this.LineID.Outpost;
        if ((home=="court" && wet || flight && mounts) && rng.nextInt(1,100)<=(fit?65:35)) return this.LineID.Wing;
        return this.LineID.Gate;
    }
    local allow=[true,true,false,false];
    if (central)
    {
        allow[1]=mounts;
        allow[2]=home=="north"?d>=100 && s>=420 && flight && mounts:
            home=="south"?d>=61 && s>=300:home=="court" && d>=60 && s>=220 && flight && mounts && (night || this.D.Court.Faction=="bat");
        allow[3]=this.counterLine(home,null,wet) && (home!="court" || s>=150 && mounts) && (home!="south" || d>=61 && s>=300);
    }
    if(home=="orc" && (d<50 || s<210 || !flight || !mounts)) allow[1]=false;
    if(home=="barbarian" && (d<61 || s<220)) allow[1]=false;
    if((home=="ancient" || home=="cult") && d<31) allow[1]=false;
    return this.lineDraw(rng,d,allow);
};
F.localSpec <- function(home,key,ctx)
{
    local d=ctx.Day,s=ctx.Strength,rng=ctx.Rng,fly=ctx.Fly,ride=ctx.Ride,code=key, mount="", seat="";
    if(home in this.Lines && !(key in ::Const.World.Spawn.Troops))
    {
        local pair=this.lineSpec({Kind=home},key,0,s,d,"patrol",rng);
        if(pair==null) return null;
        code=this.Troop[home][pair[0]];
        mount=pair[1];
        if (mount!="") seat=pair[0];
        if(mount!="" && (!ride || S.Flight.isFlyingMount(mount) && !fly)) return null;
        if(key=="independent") {code="WildGiantSpider";mount="";seat="";}
        if(key=="wolf") {code="GoblinWolfrider";mount="";}
        if(key=="snake") code="Assassin";
        if(code=="GoblinBatRider" || code=="GoblinSkyHunter" || code=="NoblePegasusKnight" ||
            code=="NoblePegasusScout" || code=="NobleGryphonKnight") mount="";
        if(pair[0]=="eagle") code="CityArcher";
        if(pair[0]=="oath" && mount!="") mount="warhorse";
        if(pair[0]=="squire" && !ctx.Knight) return null;
        if(pair[0]=="knight") ctx.Knight=true;
    }
    else switch(key)
    {
        case "boar": code="OrcWarrior";mount="war_boar";break;
        case "nag": code="BanditRaider";mount="nag";break;
        case "beast": code="NomadOutlaw";mount=rng.nextInt(1,100)<=70?"camel":"tamed_hyena";break;
        case "NomadArcher": if(ride && fly && d>=60 && s>=220 && rng.nextInt(1,100)<=3) mount="desert_eagle";break;
        case "wyvern":
        case "OrcWyvernRider":
        case "OrcSkyRaider":
        case "dragon":
        case "WildWyvernYoung":
        {
            local rider=key!="dragon" && key!="WildWyvernYoung";
            if(!fly || (rider?(!ride || d<50 || s<210):(d<30 || s<115)) || ctx.Support>=ctx.Cap.All) return null;
            local adult=rider?(d>=85 && s>=300 && (rng.nextInt(1,100)<=(d>=150?40:35))):
                (key=="dragon" && s>=160 && d>=65 && rng.nextInt(1,100)<=(d>=100?45:25));
            if(ctx.Elite>=ctx.Cap.Elite) adult=false;
            ++ctx.Support;
            if(adult) ++ctx.Elite;
            code=rider?(adult?"OrcWyvernRider":"OrcSkyRaider"):(adult?"WildWyvern":"WildWyvernYoung");
            break;
        }
        case "OrcShaman": ++ctx.Support;++ctx.Elite;break;
        case "FrostEagle": if(!fly || d<50 || s<200) return null;break;
        case "RFDraugrFrostRaven": if(!fly || d<50 || s<160) return null;break;
        case "PaleBarrowCrows": if(!fly || d<35 || s<140) return null;break;
        case "VampiricBat": if(!fly || d<50 || s<160 || ++ctx.Bats>3) return null;break;
        case "BarbarianDrummer": if(d<31 || ++ctx.Drums>1) return null;break;
        case "BarbarianChampion":
        case "SkeletonHeavy":
        case "RR_BanditVeteran":
        case "Executioner":
        case "DesertDevil":
        case "DesertStalker":
        case "Cultist_Defiler": if(d<61 || s<180) return null;break;
        case "Necromancer":
        case "Cultist_High_Priest":
        case "SkeletonPriest":
        case "Cultist_Preacher": if(d<31 || ctx.Size<8 || ++ctx.Casters>(ctx.Size<25?1:2)) return null;break;
    }
    if(mount!="" && (!ride || ctx.Rate<1.0 && rng.nextInt(1,100)>ctx.Rate*100)) return null;
    local E=S.Mounts.Enemies, defs=::Const.World.Spawn.Troops, src=code=="CityArcher"?"Conscript":code;
    if(!(src in defs)) return null;
    local def=defs[src], script=code=="CityArcher"?"scripts/entity/tactical/enemies/southern_eagle_archer":def.Script;
    if(mount!="")
    {
        if(!(script in E.BaseToUnit)) return null;
        script=E.mountedScriptOf(E.BaseToUnit[script],mount);
        if(!(script in E.MountedToMeta)) return null;
    }
    return {Key=src,Script=script,Strength=this.mountedPrice(def.Strength,seat,mount),PurchasedSeat=seat,
        Mounted=mount!="",Pair=false};
};
F.prepareLocal <- function(home,line,n,guard,d,s,flags,list,rng,locked,minimum=0)
{
    local fc=S.FlightContent, E=S.Mounts.Enemies, opts=this.seats(line,n), support=fc.orcSupportSlots(s,n+locked,guard || fc.orcExpedition(list,flags));
    local ctx={Day=d,Strength=s,Rng=rng,Size=n,Fly=S.Flight.isEnabled(),Ride=E.isEnemyMountsEnabled(),
        Rate=E.getEnemyRateMult(),Support=0,Elite=0,Cap=support,Drums=0,Casters=0,Bats=0,Knight=false};
    local pack=0, slots=[], total=0, poor=this.LocalFoot[home];
    if(home=="orc" && d>=45 && s>=250)
    {
        local count=0;
        for(local j=0;j<support.Shamans;++j) if(rng.nextInt(1,100)<=(d<60?40:60)) ++count;
        for(local j=0;j<count;++j) opts[j]="OrcShaman";
    }
    if(home=="ancient" && ctx.Fly && s>=200 && d>=70 && rng.nextInt(1,100)<=55)
    {
        local gargoyles=s<360?rng.nextInt(1,2):rng.nextInt(2,::Math.min(6,(s/180).tointeger()+1));
        for(local j=0;j<::Math.min(gargoyles,n/3);++j) opts[j]="BPGargoyle";
    }
    local basics={bandit="BanditRaider",nomad="NomadOutlaw",orc="OrcWarrior",barbarian="BarbarianMarauder",
        zombie="ZombieYeoman",ancient="SkeletonMedium",draugr="RF_DraugrWarrior",cult="Cultist_Fanatic_Enlightened",
        north="RF_FootmanHeavy",south="ConscriptPolearm",holy="PaleCrusaderBattleMonk",court="GoblinAmbusher",blood="Vampire"};
    local weakType={orc="young",barbarian="thrall",court="skirmisher",zombie="zombie",ancient="aux_light",draugr="draugr_thrall"};
    local low=home in weakType ? this.weakMaximum(weakType[home],n,d,guard || flags.get("IsCrisisArmy")==true || fc.orcExpedition(list,flags)) : n;
    local fallback=this.localSpec(home,low==0?basics[home]:poor,ctx);
    if(fallback==null) return null;
    local major=this.localSpec(home,basics[home],ctx);
    foreach(key in opts) if(key=="pack") ++pack;
    local pair=pack>=2 && s>=300 && d>=61;
    // Interleave independent beasts and riders before spending the shared orc cap.
    for(local i=opts.len()-1;i>0;--i)
    {
        local j=rng.nextInt(0,i), swap=opts[j];
        opts[j]=opts[i]; opts[i]=swap;
    }
    if(home=="orc") opts.sort(@(a,b) (a=="OrcShaman"?0:1)<=>(b=="OrcShaman"?0:1));
    foreach(i,tag in opts)
    {
        local key=tag;
        if(tag=="pack") key=pair && pack==2?"BarbarianBeastmaster":pair && pack==1?"BarbarianUnhold":"BarbarianMarauder";
        if(tag=="pack") --pack;
        if(key==poor && d>150 && rng.nextInt(1,100)<=25) key=basics[home];
        local item=this.localSpec(home,key,ctx);
        if(item==null) item=major==null?fallback:major;
        if(tag=="pack" && pair && pack<2) item.Pair=true;
        slots.push(item);
        total+=item.Strength;
    }
    // Spend only the original unprotected strength. Keep groups intact and
    // buy cheaper troops first, shrinking a formation only as a last resort.
    local strength=s, floorSeats=minimum>0?minimum : ::Math.max(4,(n+1)/2);
    if(minimum==0 && total>strength && n>floorSeats)
    {
        local smaller=::Math.max(floorSeats,(n*strength/total).tointeger());
        return this.prepareLocal(home,line,smaller,guard,d,s,flags,list,rng,locked,floorSeats);
    }
    local shamans=0;
    foreach(item in slots) if(item.Key=="OrcShaman") ++shamans;
    floorSeats=::Math.max(floorSeats,15*shamans-locked);
    for(local pass=0;pass<2 && total>strength;++pass)
    for(local i=n-1;i>=0 && total>strength;--i)
    {
        local u=slots[i];
        if(u.Key=="OrcShaman" || u.Pair || u.Strength<=fallback.Strength) continue;
        if(pass==0 && (u.Mounted || u.Key.find("Rider")!=null || u.Key=="OrcSkyRaider" || u.Key=="FrostEagle" ||
            u.Key=="GoblinSkyHunter" || u.Key.find("WildWyvern")!=null || u.Key.find("Noble")==0)) continue;
        local cheaper=pass==0 && major!=null && major.Strength<u.Strength?major:fallback;
        slots[i]=cheaper;
        total+=cheaper.Strength-u.Strength;
    }
    if(total>strength && pair)
        foreach(i,u in slots) if(u.Pair) { slots[i]=fallback;total+=fallback.Strength-u.Strength; }
    while(total>strength && slots.len()>floorSeats) total-=slots.pop().Strength;
    if(total>strength) return null;
    // Spend residual points on era-appropriate line upgrades, never on extra bodies.
    if (home in weakType && major!=null)
    {
        local cap=::Math.min(low,this.weakMaximum(weakType[home],slots.len(),d,guard || flags.get("IsCrisisArmy")==true));
        foreach (i,item in slots)
        {
            if (item.Key!=poor) continue;
            if (cap>0) {--cap;continue;}
            slots[i]=major; total+=major.Strength-item.Strength;
        }
        while (total>strength && slots.len()>floorSeats) total-=slots.pop().Strength;
        if (total>strength) return null;
    }
    local veteran={north="RF_FootmanHeavy",south="Assassin",holy="PaleCrusaderPaladin",court="GoblinAmbusher",
        bandit="RF_BanditMarauderTough",nomad="NomadOutlaw",barbarian="BarbarianChampion",orc="OrcWarrior",
        ancient="RF_SkeletonMediumElite",zombie="ZombieKnight",draugr="RF_DraugrHuskarl",cult="Cultist_Fanatic_Enlightened",blood="Vampire"};
    local heavy=d>=61?this.localSpec(home,veteran[home],ctx):null;
    local promotions=d<=60?0:d<=150?n/20:n/10;
    foreach(up in [heavy,major])
    {
        if(up==null) continue;
        foreach(i,u in slots)
        {
            if(promotions<=0) break;
            if(u.Pair || u.Mounted || u.Key!=poor && u.Key!=basics[home]) continue;
            local gain=up.Strength-u.Strength;
            if(gain>0 && total+gain<=strength) { slots[i]=up; total+=gain; --promotions; }
        }
    }
    return slots;
};
F.arrangeLocal <- function(p,list,guard)
{
    if(!this.Enabled || this.Loading || this.IsPreSim || this.D==null || this.SpawnCtx!=null || S.Difficulty.InContractDepth>0 ||
        list in S.Difficulty.ExemptSpawnListKeys || this.nativeOrcBand(p)) return false;
    try { if(p.isPlayerControlled()) return false; } catch(ignored) {}
    local flags=p.getFlags(), troops=p.getTroops(), E=S.Mounts.Enemies;
    if(flags==null || troops==null || troops.len()<5 || flags.has("PaleFlightSpawnInjected") || flags.has("FH_UID") ||
        flags.has("FH_ManagedFacility") || flags.has("FH_RosterID") || flags.has("FH_Group") || flags.has("IsCaravan") ||
        flags.get("IsQuestLocation")==true || flags.get("IsContractParty")==true || flags.has("PaleFlamewingRoamer")) return false;
    if(guard)
    {
        if(p.isLocationType(::Const.World.LocationType.Unique) || !p.isLocationType(::Const.World.LocationType.Lair)) return false;
    }
    else if(!p.isParty() || list=="") return false;
    foreach(part in ["Caravan","Escort","Contract","Unique","Quest","Arena","Legendary","Boss","Ritual","Prophet","Siege","Mercenar","NobleHouseWar"])
        if(list.find(part)!=null) return false;
    local keys=this.lineKeys(), home="", fixed=[], free=[], budget=0, mounted=false;
    foreach(t in troops)
    {
        if(t==null || !("Script" in t) || typeof t.Script!="string" || !("Strength" in t)) return false;
        local sc=t.Script;
        if(sc.find("_boss")!=null || sc.find("_prophet")!=null || sc.find("_sacrifice")!=null ||
            sc.find("barbarian_chosen")!=null || sc.find("donkey")!=null || sc.find("caravan")!=null ||
            sc.find("pharaoh")!=null || sc.find("_bodyguard")!=null || "FH_Profile" in t) return false;
        if(!(sc in keys) || E.isTroopChampion(t) || "BPChampion" in t && t.BPChampion ||
            "Name" in t && typeof t.Name=="string" && t.Name!="" || "PaleMountDecided" in t && t.PaleMountDecided)
        {
            if(E.isMountedScript(sc) || sc.find("goblin_wolfrider")!=null) mounted=true;
            fixed.push(t); continue;
        }
        if(home!="" && home!=keys[sc]) return false;
        home=keys[sc]; free.push(t);budget+=t.Strength;
    }
    if(free.len()<4 || budget<=0 || free.len()*2<troops.len()) return false;
    if(home=="court" && !this.on("GoblinEcology") || home=="holy" && !this.on("CrusaderLink") ||
        home=="north" && !this.on("NobleCitadels") || home=="south" && !this.on("SouthernCities") ||
        home=="cult" && !this.on("DavkulLink")) return false;
    if (home=="orc" && this.on("OrcHub") || home=="barbarian" && this.on("BarbarianHub"))
        if (this.localFrontier(p,home,guard,free,fixed,budget,list)) return true;
    local d=E.getWorldDays(), rng=E.makeRng(E.getOrCreateSeed(p));
    local index=this.localLine(p,home,d,guard,rng,budget), lines=home in this.Lines?(guard?this.Lines[home].Guard:this.Lines[home].Field):this.WildLines[home];
    if(mounted && home=="court" && !guard && index==1) index=0;
    local slots=this.prepareLocal(home,lines[index],free.len(),guard,d,budget,flags,list,rng,fixed.len());
    if(slots==null) return false;
    local original=clone troops, spent=0, kit=this.lineEquipment(home,index,guard);
    try
    {
        troops.clear();troops.extend(fixed);
        foreach(u in slots)
        {
            local def=::Const.World.Spawn.Troops[u.Key];
            local t=::Const.World.Common.addTroop(p,{Type=def},false,0);
            if(t==null || troops.top()!=t) throw "unavailable troop "+u.Key;
            t.Script=u.Script;
            if (kit!="") { this.lineKit(u,kit,rng);this.localKitCallback(t,u); }
            if(u.Mounted) { t.PaleMountBaseStrength <- def.Strength; t.PaleMountStrengthApplied <- true; }
            t.Strength=u.Strength;
            if ("PurchasedSeat" in u) t.FH_PurchasedSeat <- u.PurchasedSeat;
            t.PaleMountDecided <- true;
            spent+=t.Strength;
        }
        if(spent>budget) throw "formation exceeded original strength";
    }
    catch(e) { this.restoreTroops(troops,original);throw e; }
    flags.set("PaleFlightSpawnInjected",true);
    flags.set("FH_LocalLine",lines[index][0]);
    if(guard) flags.set("FH_Defense_"+home,index);
    else
    {
        if(!("PreviousLines" in this.D)) this.D.PreviousLines <- {};
        this.D.PreviousLines[home+"_"+p.getFaction()] <- index;
    }
    return true;
};
// Ordinary towns have no hub roster. Store the resolved scripts and champion
// identities on the campaign tree so reopening an assault cannot reroll them.
F.townDefense <- function(s,p)
{
    local south=::isKindOf(s,"city_state"), military=s.isMilitary(), home=south?"south":"north";
    if(!this.on(south?"SouthernCities":"NobleCitadels") || ::Conquest.isOwnedByPlayer(s)) return false;
    local defs=::Const.World.Spawn.Troops, id="t"+s.getID(), flags=s.getFlags(), E=S.Mounts.Enemies;
    if(!("TownDefenses" in this.D)) this.D.TownDefenses <- {};
    if(!(id in this.D.TownDefenses))
    {
        local raw=[], fixed=[], s0=0, eligible=0, rng=E.makeRng(E.getOrCreateSeed(s));
        local index=this.localLine(s,home,this.D.Day,true,rng,0);
        ::Const.World.Common.addUnitsToCombat(raw,::Conquest.getGarrisonTemplate(s),::Conquest.getGarrisonStrength(s),::Const.Faction.Enemy);
        local codes={}, keys=this.lineKeys();
        foreach(key,t in defs) if(typeof t=="table" && "Script" in t && typeof t.Script=="string") codes[t.Script] <- key;
        foreach(t in raw)
        {
            local sc=E.baseScriptOf(t.Script);
            if(!(sc in codes)) {p.Entities=raw;return true;}
            local named=E.isTroopChampion(t) || ("Name" in t && typeof t.Name=="string" && t.Name!="");
            if(named || (military || south) && !(sc in keys) || (!military && !south && codes[sc]=="MilitiaCaptain"))
            {
                fixed.push({Key=codes[sc],Script=t.Script,Strength=t.Strength,Variant="Variant" in t?t.Variant:0,Name="Name" in t?t.Name:""});
                continue;
            }
            ++eligible; s0+=t.Strength;
        }
        local jobs=[];
        if(eligible>0 && (south || military))
            jobs=this.prepareLocal(home,this.Lines[home].Guard[index],eligible,true,this.D.Day,s0,flags,"garrison",rng,fixed.len());
        else if(eligible>0)
        {
            local archers=eligible*(index==this.LineID.Gate?25:45)/100;
            for(local i=0;i<eligible;++i)
            {
                local key=i<archers?"MilitiaRanged":this.D.Day>60 && s0>=9*(eligible-i)+5?"MilitiaVeteran":"Militia";
                if(s0<defs[key].Strength) break;
                jobs.push({Key=key,Script=defs[key].Script,Strength=defs[key].Strength});
                s0-=defs[key].Strength;
            }
        }
        if(jobs==null || jobs.len()+fixed.len()==0) { p.Entities=raw; return true; }
        foreach (u in jobs) this.lineKit(u,this.lineEquipment(home,index,true),rng);
        fixed.extend(jobs);
        this.D.TownDefenses[id] <- fixed;
        flags.set("FH_Defense_"+home,index);
    }
    foreach(u in this.D.TownDefenses[id])
    {
        local t=clone defs[u.Key];
        t.Script <- u.Script; t.Strength <- u.Strength;
        if ("PurchasedSeat" in u) t.FH_PurchasedSeat <- u.PurchasedSeat;
        t.Name <- "Name" in u?u.Name:""; t.Variant <- "Variant" in u?u.Variant:0;
        t.PaleMountDecided <- true; t.Faction <- ::Const.Faction.Enemy;
        this.localKitCallback(t,u);
        p.Entities.push(t);
    }
    return true;
};
// Promote a small counterweight into the second wave without changing any
// seat, casualty token, protected command post or the number of defenders.
F.orderReserve <- function(h,troops,first)
{
    if(this.D.Day<=100 || !("DefenseLine" in h) || first<6 || troops.len()<=first) return;
    local support=h.DefenseLine==3?
        {north=["knight","pegasus"],south=["eagle","assassin"],court=["rider","sapper"],holy=["oath","templar"]}:
        {north=["heavy_bill","arbalest"],south=["polearm","gunner"],court=["ambusher","skirmisher"],holy=["monk","hunter"]};
    local roles=support[h.Kind], remaining=::Math.min(this.D.Day>150?4:2,(troops.len()-first+1)/2);
    local j=first;
    for(local i=first-1;i>=0 && remaining>0;--i)
    {
        local t=troops[i].FH_Profile;
        if(t.Boss || t.Champion || roles.find(t.Role)==null) continue;
        while(j<troops.len() && (troops[j].FH_Profile.Boss || troops[j].FH_Profile.Champion ||
            roles.find(troops[j].FH_Profile.Role)!=null || troops[j].FH_Profile.SourceHubUID!=h.UID)) ++j;
        if(j>=troops.len()) break;
        local backup=troops[j];
        troops[j++]=troops[i]; troops[i]=backup; --remaining;
    }
};
