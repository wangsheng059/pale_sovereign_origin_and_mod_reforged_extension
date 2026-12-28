local S = ::PaleSovereign, F = S.FH;
F.lossBands <- [[110,30,45,40,60],[125,22,35,50,70],[150,15,28,60,80],[200,10,20,70,90],[300,5,15,80,100],[10000000,0,8,90,100]];
F.battleRoll <- function( b, low, high )
{
    b.Cursor = (b.Cursor * 251 + 197) % 32749;
    return low + b.Cursor % (1 + high - low);
};
F.environment <- function( tile )
{
    local mode = "other", t = ::Const.World.TerrainType, id=tile.Type;
    foreach (n in ["Plains","Steppe","Farmland"]) if (n in t && id==t[n]) mode="open";
    foreach (n in ["Forest","LeaveForest","AutumnForest","SnowyForest"]) if (n in t && id==t[n]) mode="forest";
    foreach (n in ["Mountains","Hills","DesertHills"]) if (n in t && id==t[n]) mode="hill";
    foreach (n in ["Desert","Oasis","Badlands"]) if (n in t && id==t[n]) mode="sand";
    if (id==t.Swamp) mode="swamp";
    return { Ground=mode, Night=!::World.getTime().IsDaytime };
};
F.wallFactor <- function( h )
{
    if (h==null) return 1.05;
    local gone=0;
    foreach (a in h.Children) if (!a.Active) ++gone;
    if (gone==0) return this.isLocation(h)?1.40:1.35;
    if (gone==1) return 1.25;
    return gone==2 ? 1.12 : 1.05;
};
F.measureUnit <- function( u )
{
    if (!u.Alive || !u.InService || u.HP<=0) return 0.0;
    local h=this.getHub(u.SourceHubUID);
    if (h==null) return 0.0;
    local hp=0.4 + 0.6*u.HP/1000.0;
    local head=1, body=1;
    if (u.Role in this.Kits)
    {
        local kit = this.Kits[u.Role].Values;
        head=kit[0]; body=kit[2];
    }
    if (u.Role=="spider") { head=110; body=135; }
    if ("HeadMax" in u && "BodyMax" in u) { head=u.HeadMax; body=u.BodyMax; }
    local armor=(head+body)==0 ? 1.0 : 0.70+0.30*(u.Head*head+u.Body*body)/(1000.0*(head+body));
    return hp*armor*this.rolePower(h,u);
};
F.powerScan <- function( members, env, defending )
{
    local result={ Units=[], Raw=0.0, Air=0.0, AA=0.0, Mod=0.0, Count=0, Score=0.0, Environment=1.0 };
    foreach (u in members)
    {
        local power=this.measureUnit(u);
        if (power<=0) continue;
        local role=u.Role, mount=u.Durability>0?u.Mount:"";
        local air=mount!="" && S.Flight.isFlyingMount(mount) && !u.WoundedWing, spider=mount.find("spider")!=null;
        local armored=["knight_warhorse","warhorse","war_camel","giant_spider","sanctum_warhorse"].find(mount)!=null;
        local rear=["gunner","mortar","ambusher","hunter","arbalest","crossbow","eagle","engineer","priest","shaman","inquisitor"].find(role)!=null;
        local mod=1.0;
        if (env.Ground=="open" && armored) mod+=0.10;
        if (env.Ground=="forest" && (u.Kind=="court" || spider)) mod+=0.12;
        if (env.Ground=="swamp" && (spider || mount=="serpent_mount")) mod+=0.15;
        if (env.Ground=="sand" && u.Kind=="south") mod+=0.12;
        if (env.Ground=="hill" && defending) mod+=0.10;
        if ((env.Ground=="swamp" || env.Ground=="forest") && armored && !air) mod-=0.10;
        if (env.Night && (u.Kind=="court" || mount.find("bat")!=null || mount.find("undead")!=null)) mod+=0.12;
        if (air) result.Air+=power;
        if (["arbalest","crossbow","hunter","eagle","gunner","spider","ambusher","hunter_champ"].find(role)!=null) result.AA+=power;
        result.Mod+=mod*power;
        result.Raw+=power;
        ++result.Count;
        local weight=(1000+(1000-u.HP)*2)*(rear?1:2);
        result.Units.push({ UID=u.UID, Power=power, Weight=weight, Boss=u.Boss });
    }
    return result;
};
F.powerScore <- function( src, opp, env, fort, hungry, random )
{
    if (src.Raw<=0) return 0.0;
    local factor=src.Mod/src.Raw, control=src.Air-opp.Air, cover=src.AA-opp.AA;
    if (control>0 && src.Air>opp.AA) factor+=::Math.minf(0.15,control/src.Raw*0.25+(env.Ground=="open"?0.08:0.0));
    if (cover>0 && opp.Air>0) factor+=::Math.minf(0.12,::Math.minf(cover,opp.Air)/src.Raw*0.30);
    src.Environment=::Math.maxf(0.75,::Math.minf(1.35,factor));
    src.Score=src.Raw*src.Environment*fort*(hungry>10?0.8:hungry>5?0.9:1.0)*random/100.0;
    return src.Score;
};
F.rollLoss <- function( record, army, pct, protected )
{
    local wanted=army.Raw*pct/100.0, dead=[], deck=[];
    foreach (entry in army.Units) if (!(protected && entry.Boss)) deck.push(entry);
    while (wanted>0 && deck.len()>0)
    {
        local total=0;
        foreach (entry in deck) total+=entry.Weight;
        local ticket=this.battleRoll(record,1,total), index=0;
        foreach (i,entry in deck)
        {
            ticket-=entry.Weight;
            if (ticket<=0) { index=i; break; }
        }
        local chosen=deck.remove(index);
        if (wanted>=chosen.Power || this.battleRoll(record,1,10000)<=wanted/chosen.Power*10000.0) dead.push(chosen.UID);
        wanted-=chosen.Power;
    }
    return dead;
};
F.offscreen <- function( id, attackers, defenders, env, fort=1.0, hunger=0, protect=false, seed=null )
{
    if (id in this.D.History) return this.D.History[id];
    local r={ Day=this.D.Day,BattleUID=id, Authority="managed", State="proposed", Cursor=seed==null?::Math.rand(1,32748):seed, AttackerWins=false,
        AttackLoss=[], DefenseLoss=[], AttackPct=0, DefensePct=0, AttackScore=0.0, DefenseScore=0.0, Fort=fort, Ground=env.Ground, Night=env.Night };
    r.Seed <- r.Cursor;
    local attack=this.powerScan(attackers,env,false), defense=this.powerScan(defenders,env,true);
    r.AttackScore=this.powerScore(attack,defense,env,1.0,0,this.battleRoll(r,90,110));
    r.DefenseScore=this.powerScore(defense,attack,env,fort,hunger,this.battleRoll(r,90,110));
    r.AttackerWins=r.AttackScore>r.DefenseScore || r.AttackScore>0 && r.AttackScore==r.DefenseScore && this.battleRoll(r,0,1)==1;
    local high=::Math.maxf(r.AttackScore,r.DefenseScore), low=::Math.minf(r.AttackScore,r.DefenseScore);
    if (low>0)
    {
        local band=this.lossBands.top();
        foreach (row in this.lossBands) if (high*100 < low*row[0]) { band=row; break; }
        local strong=this.battleRoll(r,band[1],band[2]), weak=this.battleRoll(r,band[3],band[4]);
        r.AttackPct=r.AttackerWins ? strong : weak;
        r.DefensePct=r.AttackerWins ? weak : strong;
        r.AttackLoss=this.rollLoss(r,attack,r.AttackPct,false);
        r.DefenseLoss=this.rollLoss(r,defense,r.DefensePct,protect);
    }
    this.D.History[id] <- r;
    return r;
};
F.applyLoss <- function( members, dead, pct )
{
    foreach (u in members)
    {
        if (!u.Alive) continue;
        u.LastHit=this.D.Day;
        if (dead.find(u.UID)!=null)
        {
            u.Alive=false;
            u.InService=false;
            u.HP=0;
            this.refundMount(u,true);
            continue;
        }
        u.HP=::Math.max(100,u.HP-pct*2);
        u.Body=::Math.max(0,u.Body-pct*3);
        u.Head=::Math.max(0,u.Head-pct);
        if (u.Mount!="" && u.Durability>0)
        {
            u.Durability=::Math.max(1,u.Durability-pct*2);
            u.ArmorHP=::Math.max(0,u.ArmorHP-pct*3);
            u.WoundedWing=S.Flight.isFlyingMount(u.Mount) && u.Durability<=350;
        }
    }
};
F.commitLoss <- function( receipt, attack, defense, native=false )
{
    if (receipt.State!="proposed" || receipt.Authority!="managed") return false;
    if (native) { receipt.Authority="native"; receipt.State="cancelled"; return false; }
    receipt.State="committed";
    this.applyLoss(attack,receipt.AttackLoss,receipt.AttackPct);
    this.applyLoss(defense,receipt.DefenseLoss,receipt.DefensePct);
    return true;
};
F.retreatThreshold <- function( g )
{
    local live=0, power=0.0;
    foreach (u in g.Members) if (u.Alive) { ++live; power+=this.measureUnit(u); }
    g.Power=power;
    return live==0 || power<g.StartPower*0.30 || live*100<=g.OriginSize*60 || g.Source=="court" && live*4<g.OriginSize*3;
};
