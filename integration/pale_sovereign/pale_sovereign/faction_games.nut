local S=::PaleSovereign,F=S.FH,M=S.Mounts;
F.Games <- {
    duel=["骑士单挑",30,1,600,3,1], lance=["枪骑对决",50,3,1200,5,1], sky=["皇家空中演武",75,3,1800,7,1],
    final=["皇家团体决赛",100,6,3000,10,2], crown=["冠军挑战赛",150,6,4000,12,3],
    cage=["千窟暗洞斗笼",1,3,850,0,0]
};
F.Sparring <- [];
F.inContest <- function()
{
    return this.Enabled && this.D!=null && this.D.Encounter!=null && this.D.Encounter.Temp;
};
F.selectHost <- function()
{
    if (!this.on("NobleCitadels") || !("Next" in this.D.Tourney)) return false;
    local t=this.D.Tourney,d=this.D.Day,houses=this.hubs("north");
    if (t.Next>d || houses.len()==0 || this.inContest()) return false;
    for (local i=1;i<=houses.len();++i)
    {
        local index=(t.Last+i)%houses.len(), h=houses[index];
        if (!this.freshHome(h) || h.Siege) continue;
        t.Host=h.UID;
        t.Last=index;
        t.Next=d+20;
        t.Deadline=t.Next;
        t.Current={ Day=d,Epoch=h.Epoch,Owner=h.Owner };
        t.Winner="";
        ++t.Cycle;
        this.report("tournament",h,this.site(h),t.Deadline,0,"tournament","tourney."+t.Cycle);
        return true;
    }
    t.Host="";
    return false;
};
F.contestBlock <- function( h, code, ids=null )
{
    if (!(code in this.Games) || !this.freshHome(h) || h.Siege || this.travelDist(this.site(h))>1) return "需要靠近本届主办地，且主办地未被围困。";
    local t=this.D.Tourney, spec=this.Games[code];
    if (code=="cage")
    {
        if (h.Kind!="court" || !this.canCourt("market")) return "仅向密约战团开放。";
        if ("NextCage" in this.D.Court && this.D.Court.NextCage>this.D.Day) return "斗笼尚未重新开放。";
    }
    else
    {
        if (!this.tolerates(h) || t.Host!=h.UID || t.Current==null || t.Current.Epoch!=h.Epoch || t.Deadline<=this.D.Day) return "这座主堡没有举办比武。";
        if (t.Winner!="") return "本届已经领取过主项目奖励。";
    }
    if (this.D.Day<spec[1]) return "第 "+spec[1]+" 天起开放。";
    if (ids==null) return "";
    if (ids.len()!=spec[2]) return "需要选出 "+spec[2]+" 名参赛者。";
    local taken={};
    foreach (id in ids)
    {
        if (id in taken || this.traveller(id)==null) return "参赛名单失效，请重新选择。";
        taken[id] <- true;
    }
    return "";
};
F.validateContest <- function( b )
{
    local h=this.getHub(b.Home);
    if (!this.inContest() || b!=this.D.Encounter || h==null || h.Epoch!=b.Epoch || this.contestBlock(h,b.Game,b.Seats)!="") return false;
    return b.Game=="cage"?this.D.Court.Epoch==b.Cycle:this.D.Tourney.Cycle==b.Cycle;
};
F.newContest <- function( h,code,ids )
{
    if (this.D.Encounter!=null || this.contestBlock(h,code,ids)!="") return false;
    local cage=code=="cage", v=this.link("Games",h);
    v.UID=this.next("match");
    local b=this.formBattle(v,0), n=this.Games[code][2], flight=S.Flight.isEnabled() && M.Enemies.isEnemyMountsEnabled();
    b.Temp=true;
    b.Home <- h.UID;
    b.Epoch <- h.Epoch;
    b.Game <- code;
    b.Seats <- clone ids;
    b.Cycle <- cage?this.D.Court.Epoch:this.D.Tourney.Cycle;
    b.Night=cage;
    b.Scene=cage?"court":"citadel";
    if (cage) b.Terrain=::Const.World.TerrainTacticalTemplate[::Const.World.TerrainTacticalType.Swamp];
    for (local i=0;i<n;++i)
    {
        local role="knight", mount="knight_warhorse";
        if (cage)
        {
            role=i==0?"rider":i==1 && flight?"bat_rider":"ambusher";
            mount=i==0?"venomfang_spider":i==1 && flight?"cave_bat":"";
        }
        else if (code=="duel")
        {
            role=["knight","fencer","paladin"][::Math.rand(0,2)];
            if (role=="fencer") mount="";
        }
        else if ((code=="sky" || (code=="final" || code=="crown") && i>=3) && flight)
        {
            role=i%3==2?"pegasus":"scout";
            mount=role=="pegasus"?"royal_pegasus":"pegasus";
        }
        else if (i%3>0) { role="squire"; mount="warhorse"; }
        local u=this.unit(h,role,mount,code=="crown" && i==0);
        u.Team <- ::Const.Faction.Enemy;
        u.Tournament <- true;
        b.Units.push(u);
    }
    return this.assemble(b);
};
F.copyPlayer <- function( original, pos )
{
    // Round-trip a complete player through an in-memory stream. Only the copy,
    // with fresh actor and mount identities, is placed into the tactical roster.
    local flags=::new("scripts/tools/tag_collection"),meta=S.governorMetadata();
    foreach (mod in ::MSU.System.Serialization.Mods) meta.setString(mod.getID()+"Version",mod.getVersionString());
    local writer=::MSU.Class.FlagSerializationEmulator(::Conquest.Mod,"FHTournament",flags,meta);
    local attributes=original.m.Attributes, talents=original.m.Talents, error=null;
    original.m.Attributes=clone attributes;
    original.m.Talents=clone talents;
    while (original.m.Attributes.len()<::Const.Attributes.COUNT) original.m.Attributes.push([]);
    while (original.m.Talents.len()<::Const.Attributes.COUNT) original.m.Talents.push(0);
    try { original.onSerialize(writer); } catch (problem) { error=problem; }
    original.m.Attributes=attributes;original.m.Talents=talents;
    if (error!=null) throw error;
    writer.storeDataInFlagContainer();
    local reader=::MSU.Class.FlagDeserializationEmulator(::Conquest.Mod,"FHTournament",flags,meta);
    if (!reader.loadDataFromFlagContainer()) return null;
    local copy=::World.getTemporaryRoster().create("scripts/entity/tactical/player");
    this.Sparring.push(copy);
    copy.onDeserialize(reader);
    copy.setPlaceInFormation(pos);
    copy.setFaction(::Const.Faction.Player);
    local f=copy.getFlags();
    f.set("FH_NoCapture",true);
    f.set("FH_NoSoul",true);
    f.set("FH_Contestant",true);
    f.set("FH_Original",original.getID());
    if (S.isGoblinBrother(copy)) this.fitGoblin(copy,f.get("FH_GoblinBrother"));
    local mount=M.getBoundRecord(copy);
    if (mount!=null)
    {
        mount.UID=this.next("practice");
        if (mount.ArmorUID!="") mount.ArmorUID=this.next("practiceArmor");
        mount.FH_NoCapture <- true;
        M.updateBoundRecord(copy,mount);
    }
    copy.getSkills().update();
    copy.setHitpoints(original.getHitpoints());
    return copy;
};
F.clearContest <- function()
{
    local roster=::World.getTemporaryRoster();
    foreach (a in this.Sparring)
    {
        if (a==null || ::MSU.isNull(a)) continue;
        if (roster.getAll().find(a)!=null) roster.remove(a);
    }
    this.Sparring.clear();
};
F.contestProps <- function( b,props )
{
    if (!this.validateContest(b)) return false;
    this.clearContest();
    props.IsUsingSetPlayers=true;
    props.IsArenaMode=true;
    props.IsLootingProhibited=true;
    props.FH_Contest <- b.UID;
    props.Players=[];
    try
    {
        foreach (i,id in b.Seats)
        {
            local copy=this.copyPlayer(this.traveller(id),i);
            if (copy==null) {this.clearContest();return false;}
            props.Players.push(copy);
        }
    }
    catch(e)
    {
        this.clearContest();
        ::logError("[FactionHub] tournament roster cloning failed: "+e);
        return false;
    }
    return props.Players.len()==b.Seats.len();
};
F.restoreContest <- function( b )
{
    // Suppress the normal spoils path before gatherLoot runs.
    if (M.Battle!=null) M.Battle.IsSettled=true;
    if (S.Battle!=null)
    {
        S.Battle.Mark=null;
        S.Battle.Champions=0;
        S.Battle.Uncollected=0;
    }
};
F.closeContest <- function( b, won )
{
    this.clearContest();
    local h=this.getHub(b.Home);
    if (!this.freshHome(h) || h.Epoch!=b.Epoch || !(b.Game in this.Games)) return false;
    local def=this.Games[b.Game], t=this.D.Tourney, cage=b.Game=="cage";
    local key=(cage?"Cage.":"Tourney.")+b.Cycle+(cage?"."+this.D.Day:"");
    if (key in this.D.Rewards) return false;
    if (!won)
    {
        if (b.Started) this.notice("演武结束，参赛者与装备都已归队，本场未获得奖励。",b.UID);
        return false;
    }
    if (cage)
    {
        if (!this.signed() || this.D.Court.Epoch!=b.Cycle) return false;
        this.D.Court.NextCage <- this.D.Day+7;
    }
    else
    {
        if (t.Cycle!=b.Cycle || t.Host!=h.UID || t.Winner!="") return false;
        t.Winner=b.Game;
        t.Marks+=def[5];
        this.relate(h.Owner,def[4],"皇家比武");
    }
    local r=this.prize(key,"contest",b.Game);
    r.State="delivered";
    r.Receipt=b.UID;
    ::World.Assets.addMoney(def[3]);
    this.notice(def[0]+"获胜，奖金 "+def[3]+" 克朗"+(cage?"。":"，比武凭证 +"+def[5]+"，主办家族关系 +"+def[4]+"。"),b.UID);
    return true;
};
F.Hooks.Day.push(function(h,d)
{
    if (h.Kind=="north" && !F.IsPreSim) F.selectHost();
});
F.Hooks.Rebind.push(function(){F.Sparring.clear();});
S.Mod.hook("scripts/entity/tactical/player",function(q)
{
    q.kill = @(__original) function(...)
    {
        if (F.inContest() && this.getFlags().has("FH_Contestant"))
        {
            this.setHitpoints(1);
            if (this.isPlacedOnMap()) this.retreat();
            return;
        }
        local args=[this];args.extend(vargv);
        return __original.acall(args);
    };
});
