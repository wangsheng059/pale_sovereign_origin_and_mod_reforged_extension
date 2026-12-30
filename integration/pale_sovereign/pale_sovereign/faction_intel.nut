local S = ::PaleSovereign, F = S.FH;
F.CounterMarks <- [
    ["air",35,15],["heavy",35,15],["ranged",40,15],["undead",60,15],["giant",25,10],["spirit",25,10],["armor",40,15],["pets",35,15]
];
F.Anti <- {
    north = { air=["arbalest",""], heavy=["heavy_bill",""], ranged=["heavy",""], undead=["sword",""], giant=["arbalest",""], spirit=["sergeant",""] },
    south = { air=["gunner",""], heavy=["polearm",""], ranged=["officer","war_camel"], undead=["gunner",""], giant=["gunner",""], spirit=["assassin",""] },
    holy = { air=["hunter",""], heavy=["templar",""], ranged=["oath",""], undead=["judge",""], giant=["judge",""], spirit=["inquisitor",""] },
    court = { air=["hunter","sky_hunter_bat"], heavy=["rider","venomfang_spider"], ranged=["rider","dire_mount_wolf"], undead=["shaman",""], giant=["overseer",""], spirit=["shaman",""] }
};
// Frontier counters use their own stores and specialist limits.
F.FrontAnti <- {
    barbarian={air="axe_hurler",heavy="ironbreaker",ranged="wolf_marauder",undead="chosen",giant="ironbreaker",spirit="skald",armor="firstborn",pets="axe_hurler"},
    orc_bloodfang={air="shaman",heavy="rock_guard",ranged="warrior",undead="berserker",giant="rock_guard",spirit="shaman",armor="berserker",pets="warrior"},
    orc_mirefang={air="sky_raider",heavy="bog_guard",ranged="sky_raider",undead="berserker",giant="bog_guard",spirit="shaman",armor="berserker",pets="warrior"},
    orc_skullsplitter={air="crimson_chanter",heavy="ironscar_ravager",ranged="feral_boar_reaver",undead="bone_flayer",giant="ironscar_ravager",spirit="crimson_chanter",armor="ironscar_ravager",pets="bone_flayer"},
    undead={air="priest",heavy="veteran_pole",ranged="undead_vampire",undead="honor_guard",giant="veteran_pole",spirit="priest",armor="honor_guard",pets="veteran_pole"}
};
F.counterUnit <- function( h, key, i, kind="" )
{
    if (h.Kind in this.FrontAnti)
    {
        local role=this.FrontAnti[h.Kind][key];
        if (role=="sky_raider") return [role,"wyvern_young"];
        if (role=="wolf_marauder") return [role,"tamed_direwolf"];
        if (role=="feral_boar_reaver" || role=="warrior" && key=="ranged") return [role,"war_boar"];
        return [role,""];
    }
    if (key=="air" && h.Kind=="south" && i%2==1 && S.Flight.isEnabled() && this.operating(h,0)) return ["eagle","golden_eagle"];
    if (key=="air" && h.Kind=="north" && i%2==1 && S.Flight.isEnabled() && this.operating(h,0)) return ["pegasus","royal_pegasus"];
    if (key=="heavy" && h.Kind=="court" && kind!="tide" && this.missionClass(kind)>=2 && i%2==1 && this.operating(h,2)) return ["spider","wild_giant_spider"];
    if (key=="pets") return ({north=["heavy_bill",""],south=["gunner",""],holy=["templar",""],court=["ambusher",""]})[h.Kind];
    if (key=="armor") return ({north=["heavy_bill",""],south=["polearm",""],holy=["judge",""],court=["overseer",""]})[h.Kind];
    return this.Anti[h.Kind][key];
};
F.counterChoices <- function( h, day )
{
    if (day<=100 || h.Profile==null || day<h.Profile.Ready || day-h.Profile.Seen>30) return [];
    local choices=[];
    foreach (r in this.CounterMarks)
    {
        if (!(r[0] in h.Profile.Ratios)) continue;
        local score = h.Profile.Ratios[r[0]]-r[1];
        if (score>=0) choices.push({ Key=r[0], Percent=r[2], Over=score, Day=h.Profile.Seen });
    }
    choices.sort(@(a,b) a.Over!=b.Over ? b.Over-a.Over : (a.Day!=b.Day ? b.Day-a.Day : a.Key<=>b.Key));
    if (choices.len()>(day<=150?1:2)) choices.resize(day<=150?1:2);
    return choices;
};
F.takeSample <- function( witnesses = null )
{
    local ratios={air=0,heavy=0,ranged=0,undead=0,giant=0,spirit=0,armor=0,pets=0}, n=0;
    local list=witnesses==null ? ::World.getPlayerRoster().getAll() : witnesses;
    foreach (a in list)
    {
        if (a==null || ::MSU.isNull(a) || !a.isAlive()) continue;
        if (witnesses==null && (a.getPlaceInFormation()<0 || a.getPlaceInFormation()>=18)) continue;
        ++n;
        local st=S.Mounts.getState(a), rec=st!=null && st.Riding ? st.Record : null;
        if (rec==null && witnesses==null) rec=S.Mounts.getBoundRecord(a);
        if (rec!=null && rec.Dur>0)
        {
            if (S.Flight.isFlyingMount(rec.Mount)) ++ratios.air;
            else if (S.Mounts.getWeight(a)>30 || rec.Armor in S.Mounts.Armors && S.Mounts.Armors[rec.Armor].Class=="heavy") ++ratios.heavy;
            if (S.Flight.getMountSizeValue(rec.Mount)>=9) ++ratios.giant;
        }
        local gear=a.getItems(), armor=gear.getItemAtSlot(::Const.ItemSlot.Body), pet=gear.getItemAtSlot(::Const.ItemSlot.Accessory);
        if (rec==null && armor!=null && armor.getCondition()>=200) ++ratios.armor;
        if (a.getFaction()==::Const.Faction.PlayerAnimals || pet!=null && (S.Mounts.Pets.isCompanionItem(pet) || pet.getID().find("coffin")!=null)) ++ratios.pets;
        local w=gear.getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (w!=null && w.isItemType(::Const.Items.ItemType.RangedWeapon)) ++ratios.ranged;
        if (S.isUndeadTarget(a)) ++ratios.undead;
        if (a.getSkills().hasSkill("racial.pale_ghost") || a.getFlags().has("ghost")) ++ratios.spirit;
    }
    if (n==0) return null;
    foreach (k,v in ratios) ratios[k]=v*100/n;
    return { Seen=this.D.Day, Count=n, Ratios=ratios, Ready=this.D.Day+::Math.rand(15,20) };
};
F.observe <- function( h, sample )
{
    if (sample==null || h==null || h.Frozen || this.D.Day-sample.Seen>15) return false;
    if (h.Profile!=null && (sample.Seen<=h.Profile.Seen || this.D.Day<=h.Profile.Seen+30)) return false;
    h.Profile=clone sample;
    h.Profile.Ready=::Math.max(sample.Ready,this.D.Day+15);
    return true;
};
F.report <- function( tag, h, target, day, party=0, mission="", ref="" )
{
    if (h==null) return;
    local site=this.site(h), known=site!=null && site.isDiscovered(), seen=false, label="边境", targetID=0;
    if (target!=null && !::MSU.isNull(target))
    {
        seen=target.isDiscovered();
        if (seen) { label=target.getName(); targetID=target.getID(); }
    }
    if (!known && !seen && tag!="warning" && tag!="distress" && tag!="escape") return;
    local source=known?h.Name:this.isFrontier(h.Kind)?this.SideNames[h.Kind]:({court="地精",north="北方",south="南方",holy="圣教军"})[h.Kind];
    local row={ UID=this.next("news"), Day=this.D.Day, Until=day, Key=tag, Source=source, Target=label, TargetID=targetID, Party=party,
        Mission=mission, ActionUID=ref, Hub=known?h.UID:"", Known=known, Seen=seen };
    this.D.News.push(row);
    if (this.D.News.len()>100) this.D.News.remove(0);
    if (tag=="warning" && seen && "notify" in this) this.notify(source+"已集结远征军，预计第 "+day+" 天出发，目标为"+label+"附近。");
};
F.Hooks.Init.push(function(h)
{
    h.Profile <- null;
    h.Suspended <- 0;
    h.CurrentDamage <- 0;
    h.IsAlert <- false;
    h.RaidedByPlayer <- {};
    h.CutOffSince <- 0;
    h.Watch <- null;
    h.Due.State <- 1;
    h.Due.Crusader <- 12+h.Order;
    h.Due.Coalition <- 104+h.Order*2;
    h.Due.Market <- 1;
    if (!("Faction" in F.D.Court))
    {
        local c=F.D.Court;
        c.Faction <- "spider";
        c.Trust <- 0;
        c.Dread <- 0;
        c.EverSigned <- false;
        c.Exposed <- false;
        c.Signed <- false;
    }
});
F.rotateState <- function( h )
{
    local d=this.D.Day, broken=0;
    foreach (a in h.Children) if (!a.Active) ++broken;
    h.CurrentDamage=broken;
    local pool=h.Balance, options=[], force="";
    if (h.Kind=="court")
    {
        if (this.isCrisis("greenskins")) force="mobilized";
        if (pool.BatBrood>=240 && S.Flight.isEnabled() && this.operating(h,0)) options.push("bat_season");
        if (pool.WolfPack>=240 && this.operating(h,1)) options.push("wolf_season");
        if (pool.SpiderBrood>=240 && this.operating(h,2)) options.push("molt");
        if (pool.Stockpile>=320 && pool.SpiderBrood>=160) options.push("poison_fair");
        if ("OrcPressure" in h.Scouting && h.Scouting.OrcPressure>=d) options.push("wyvern_pressure");
        options.push("strife");
    }
    if (h.Kind=="north")
    {
        if (broken>=2) force="isolated";
        else if (!this.operating(h,0)) force="aerie_raid";
        if (this.operating(h,1)) options.push("tourney");
        if (this.operating(h,2)) options.push("muster");
        if (this.getHub("holy")!=null && !this.inRift(h.Original)) options.push("levy");
    }
    if (h.Kind=="south")
    {
        if (broken>=2) force="embargo";
        else if (pool.AlchemyPowder<80 || !this.operating(h,2)) force="sulfur";
        if (pool.EaglePool>=240 && this.operating(h,0) && S.Flight.isEnabled()) options.push("eagle_season");
        if (pool.SpiceGold>=240 && this.operating(h,1)) options.push("arena");
        if (pool.CamelSerpentPool>=240 && this.operating(h,1)) options.push("camel_season");
    }
    if (force!="" || d>=h.StateUntil)
    {
        h.State=force!=""?force:options.len()==0?"ready":options[::Math.rand(0,options.len()-1)];
        h.StateUntil=d+::Math.rand(8,12);
    }
    if (broken>=2 && h.CutOffSince==0) h.CutOffSince=d;
    else if (broken<2) h.CutOffSince=0;
};
