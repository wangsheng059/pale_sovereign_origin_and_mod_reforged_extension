// Camps may send out additional local bands. Count real world parties only and
// leave native limits, contracts, headquarters accounts and battle waves intact.
local S=::PaleSovereign, F=S.FH;
F.Outriders <- [
    ["Bandits",["BanditRoamers","BanditRaiders"],"强盗游掠队","figure_bandit_01"],
    ["OrientalBandits",["NomadRoamers","NomadRaiders"],"游牧劫掠队","figure_nomad_01"],
    ["Barbarians",["BarbarianRoamers","Barbarians","BarbarianRaiders"],"野蛮人狩猎队","figure_barbarian_01"],
    ["Orcs",["OrcRoamers","OrcScouts","OrcRaiders"],"兽人游猎队","figure_orc_04"],
    ["Goblins",["GoblinRoamers","GoblinScouts","GoblinRaiders"],"地精巡猎队","figure_goblin_05"],
    ["Zombies",["Zombies","Necromancer"],"游荡尸群","figure_zombie_01"],
    ["Undead",["UndeadArmy","UndeadScourge"],"古代亡灵巡卫","figure_skeleton_01"]
];
F.fieldTarget <- function(day)
{
    if (day<50) return 0;
    return 70+::Math.round(56*S.Difficulty.midgameRamp(day)).tointeger();
};
F.fieldTile <- function(home,player,occupied,towns)
{
    local map=::World.getMapSize(), tt=::Const.World.TerrainType;
    for (local n=0;n<7;++n)
    {
        local x=home.SquareCoords.X+::Math.rand(-5,5), y=home.SquareCoords.Y+::Math.rand(-5,5);
        if (x<2 || y<2 || x>=map.X-2 || y>=map.Y-2) continue;
        local tile=::World.getTileSquare(x,y);
        if (tile==null || tile.HasRoad || tile.IsOccupied || tile.Type==tt.Ocean || tile.Type==tt.Shore ||
            tile.Type==tt.Mountains || ("Impassable" in tt && tile.Type==tt.Impassable)) continue;
        local d=home.getDistanceTo(tile);
        if (d<2 || d>5 || player.getDistanceTo(tile)<16) continue;
        local free=true;
        foreach (other in occupied) if (tile.getDistanceTo(other)<5) { free=false; break; }
        if (!free) continue;
        foreach (town in towns) if (tile.getDistanceTo(town)<5) { free=false; break; }
        if (!free) continue;
        // Require a connected walk back towards the source; never place on a coastal islet.
        local cell=tile;
        for (local k=0;k<d;++k)
        {
            local step=null;
            for (local dir=0;dir<6;++dir) if (cell.hasNextTile(dir))
            {
                local a=cell.getNextTile(dir);
                if (a.Type!=tt.Ocean && a.Type!=tt.Shore && a.Type!=tt.Mountains &&
                    (!("Impassable" in tt) || a.Type!=tt.Impassable) && a.getDistanceTo(home)<d-k) { step=a;break; }
            }
            if (step==null) break;
            cell=step;
        }
        if (cell.getDistanceTo(home)==0) return tile;
    }
    return null;
};
F.sendFieldBand <- function(faction,def,tile,origin,day)
{
    local roster=null, spawn=::Const.World.Spawn;
    foreach (key in def[1]) if (key in spawn && spawn[key]!=null) { roster=spawn[key]; break; }
    // Reforged roamers above 160 resources contain only wolves. Let half the
    // local goblin patrols roll the mixed scout table, keeping the same budget.
    if (def[0]=="Goblins" && day>=45 && (origin+day)%2==0 && "GoblinScouts" in spawn && spawn.GoblinScouts!=null)
        roster=spawn.GoblinScouts;
    if (roster==null) return null;
    // These are local patrols, not extra crisis stacks. The normal spawn hook applies
    // the active origin's day curve once, including its preset and veteran rules.
    local budget=::Math.rand(84,134)+::Math.min(65,(day-50)/3);
    local p=faction.spawnEntity(tile,def[2],false,roster,budget);
    if (p==null) return null;
    if (p.getTroops().len()==0) { p.die();return null; }
    local flags=p.getFlags();
    flags.set("IsRandomlySpawned",true);
    flags.set("FH_FieldHome",origin);
    flags.set("FH_FieldDay",day);
    p.setDescription("这支队伍从附近的营地出发，沿途搜寻猎物和落单的旅人。");
    if (::doesBrushExist(def[3])) p.getSprite("body").setBrush(def[3]);
    p.setUsingGlobalVision(false);
    p.setLooting(false);
    p.updateStrength();
    local order=::new("scripts/ai/world/orders/roam_order");
    p.getController().addOrder(order);
    return p;
};
F.fieldWatch <- function(day,hour)
{
    if (!this.Enabled || this.Creating || this.IsPreSim || this.Loading || day<50 || hour%6!=2) return;
    local stamp=day*24+hour;
    if ("FieldStamp" in this.D && this.D.FieldStamp==stamp) return;
    this.D.FieldStamp <- stamp;
    local player=::World.State.getPlayer();
    if (player==null || ::MSU.isNull(player) || !player.isAlive()) return;
    local pt=player.getTile(), target=this.fieldTarget(day), seen={}, homes={}, tiles=[], bands=[], sources={};
    local types=::Const.FactionType;
    foreach (def in this.Outriders)
    {
        if (!(def[0] in types) || (def[0]=="Goblins" && !this.on("GoblinEcology"))) continue;
        sources[types[def[0]]] <- def;
    }
    local factions={}, count=0, localCount={};
    foreach (f in ::World.FactionManager.getFactions())
    {
        if (f==null || ::MSU.isNull(f)) continue;
        local id=f.getID();
        if (f.getType() in sources && !f.isAlliedWithPlayer()) factions[id] <- f;
        localCount[id] <- 0;
        foreach (p in f.getUnits())
        {
            if (p==null || ::MSU.isNull(p) || !p.isAlive() || !p.isParty() || p.getID() in seen) continue;
            seen[p.getID()] <- true;
            ++count;
            tiles.push(p.getTile());
            local flags=p.getFlags();
            if (!flags.has("FH_FieldHome")) continue;
            local origin=flags.getAsInt("FH_FieldHome");
            homes[origin] <- (origin in homes?homes[origin]:0)+1;
            ++localCount[id];
            bands.push(p);
        }
    }
    // Withdraw only our remote idle extras. Never dismiss a visible party, a contract,
    // a party in combat, or a native party when a crisis temporarily fills the map.
    if (count>145)
    {
        local released=0;
        foreach (p in bands)
        {
            if (count<=145 || released>=3) break;
            if (p.isInCombat() || pt.getDistanceTo(p.getTile())<20 || day-p.getFlags().getAsInt("FH_FieldDay")<5) continue;
            if (p.getFlags().has("IsContractParty") || p.getFlags().has("IsQuestParty")) continue;
            local idle=true;
            foreach (order in p.getController().getOrders()) if (order.ClassName!="roam_order") {idle=false;break;}
            if (!idle) continue;
            p.die();
            --count;
            ++released;
        }
        return;
    }
    if (count>=target || bands.len()>=92) return;
    local sites=[], towns=[];
    foreach (s in ::World.EntityManager.getSettlements())
        if (s!=null && !::MSU.isNull(s) && s.isAlive()) towns.push(s.getTile());
    foreach (s in ::World.EntityManager.getLocations())
    {
        if (s==null || ::MSU.isNull(s) || !s.isAlive() || !(s.getFaction() in factions) ||
            !s.isLocationType(::Const.World.LocationType.Lair) || s.isLocationType(::Const.World.LocationType.Unique) ||
            s.getFlags().has("FH_UID") || s.getFlags().has("FH_ManagedFacility")) continue;
        if (s.getID() in homes && homes[s.getID()]>=2) continue;
        sites.push(s);
    }
    if (!sites.len()) return;
    local start=::Math.rand(0,sites.len()-1), made=0;
    for (local i=0;i<sites.len() && i<30 && made<4 && count<target && bands.len()+made<92;++i)
    {
        local s=sites[(start+i)%sites.len()], id=s.getFaction();
        if (localCount[id]>=16 || (s.getID() in homes && count>=target-6 && i<12)) continue;
        local tile=this.fieldTile(s.getTile(),pt,tiles,towns);
        if (tile==null) continue;
        local fac=factions[id];
        local p=this.sendFieldBand(fac,sources[fac.getType()],tile,s.getID(),day);
        if (p==null) continue;
        ++localCount[id];
        tiles.push(tile);
        ++made;
        ++count;
    }
};
F.Hooks.Hour.push(function(){F.fieldWatch(F.D.Day,::World.getTime().Hours);});
