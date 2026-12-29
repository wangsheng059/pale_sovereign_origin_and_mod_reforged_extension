// Resolve the eligible source at entry, before a mount can be killed or replaced.
local S = ::PaleSovereign;
S.soulSpeciesOfActor <- function( a )
{
    if ("FH" in this && "inContest" in this.FH && this.FH.inContest()) return 0;
    if (a==null || ::MSU.isNull(a)) return 0;
    local stamp=a.getFlags();
    foreach (k in ["FH_NoSoul","FH_NoCredit","FH_DuelMirror","FH_Defector","FH_Summoned","FH_StoryCopy","PaleTemporary"])
        if (stamp.get(k)==true) return 0;
    if (stamp.has("FH_PatrolBoss")) return 0;
    if (stamp.has("FH_EntrySoul")) return stamp.getAsInt("FH_EntrySoul");
    if (a.isPlayerControlled() || a.getFaction() == ::Const.Faction.Player || a.getFaction() == ::Const.Faction.PlayerAnimals) return 0;
    local f = a.getFlags();
    if (f.get("FH_NoSoul") == true || f.has("FH_PatrolBoss") || f.get("FH_Summoned") == true) return 0;
    local path=::IO.scriptFilenameByHash(a.ClassNameHash);
    local file=this.scriptBase(this.Mounts.Enemies.baseScriptOf(path));
    local role=f.get("FH_Role");
    if (role=="barbarian_khan_boss" && f.has("FH_Boss")) return 36;
    if (["orc_bloodfang_boss","orc_mirefang_boss","orc_skullsplitter_boss"].find(role)!=null && f.has("FH_Boss")) return 37;
    if (file=="skeleton_boss" && f.get("FH_AscendedEmperor")==true && f.get("FH_Source")=="undead") return 38;
    if (file=="wild_tundra_mammoth" || file=="barbarian_tundra_mammoth")
        return a.getSkills().hasSkill("racial.champion") || f.get("PaleWasChampion")==true?36:0;
    if (file == "noble_pegasus_scout")
    {
        // A royal mount alone does not make the scout a champion. Lock the mount at entry.
        local champion = a.m.IsMiniboss || a.getSkills().hasSkill("racial.champion") || f.get("PaleWasChampion") == true;
        return champion && a.m.PaleApprovedMountID == "royal_pegasus" ? 34 : 0;
    }
    if (file == "southern_eagle_archer")
    {
        // The conscript fallback uses this archer model too. Only the eagle role awards a soul.
        return f.has("FH_Role") && f.get("FH_Role") != "eagle" ? 0 : 30;
    }
    if (["noble_pegasus_knight","noble_gryphon_knight","noble_citadel_marshal_boss","noble_aerie_commander_boss","knight","rf_knight_anointed","rf_marshal"].find(file) != null)
    {
        local id = null;
        try { id = a.m.PaleApprovedMountID; } catch (e) {}
        if (id == "royal_gryphon") return 33;
        if (id == "royal_pegasus") return 34;
        return 15;
    }
    if (file == "wild_giant_spider" && !a.getSkills().hasSkill("racial.champion") && f.get("PaleWasChampion") != true) return 0;
    return this.soulSpecies(file);
};

S.soulPoisoned <- function( a )
{
    foreach (id in ["effects.goblin_poison","effects.poisoned","effects.spider_poison","effects.pale_wyvern_poison","effects.pale_goblin_court_poison","effects.pale_giant_spider_poison"])
        if (a.getSkills().hasSkill(id)) return true;
    return false;
};
S.soulGoldTarget <- function( a )
{
    if (this.soulPoisoned(a)) return true;
    foreach (id in ["effects.pale_eagle_marked","effects.pale_soul_eagle_offbalance","effects.elem_burning","effects.burning","effects.on_fire","effects.pale_burning"])
        if (a.getSkills().hasSkill(id)) return true;
    if (!a.isPlacedOnMap() || this.Flight.isAirborne(a) || a.getCurrentProperties().IsImmuneToFire) return false;
    local fx=a.getTile().Properties.Effect;
    if (fx==null || ::Elemental.enabled() && ::Elemental.sheet(a).Immune[2]) return false;
    return fx.Type=="fire" || fx.Type=="pale_coldfire" && this.coldfireCanBurn(a);
};
S.fhApplyStatus <- function( a, id, turns = 1 )
{
    if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying()) return false;
    local sk = a.getSkills(), eff = sk.getSkillByID("effects." + id);
    if (eff != null) eff.m.Turns = ::Math.max(eff.m.Turns, turns);
    else
    {
        eff = ::new("scripts/skills/effects/" + id + "_effect");
        eff.m.Turns = turns;
        sk.add(eff);
    }
    a.setDirty(true);
    return true;
};
S.fhSwarm <- function( a, tile, radius = 1 )
{
    if (a == null || ::MSU.isNull(a) || tile == null) return 0;
    local hits = 0;
    foreach (other in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (other == null || ::MSU.isNull(other) || !other.isAlive() || other.isDying() || !other.isPlacedOnMap() || other.isAlliedWith(a) || other.getFlags().has("undead")) continue;
            if (tile.getDistanceTo(other.getTile()) <= radius && this.fhApplyStatus(other, "pale_arch_swarm")) ++hits;
        }
    if (hits>0 && "FH" in this && "effect" in this.FH) this.FH.effect("swarm",tile,a);
    return hits;
};
S.soulStride <- function( a )
{
    if (a == null || ::MSU.isNull(a) || a.getSkills() == null) return null;
    return a.getSkills().getSkillByID("trait.pale_soul_34");
};

S.soulTerrain <- function( a )
{
    if (a == null || ::MSU.isNull(a) || a.getSkills() == null) return;
    local forest = a.getSkills().hasSkill("trait.pale_soul_31"), dunes = a.getSkills().hasSkill("trait.pale_soul_35");
    if (!forest && !dunes) return;
    local t = ::Const.Tactical.TerrainType;
    foreach (name in ["ActionPointCosts", "FatigueCosts"])
    {
        local key = "PaleSoul" + name, src = a.m[name];
        if (src == null || key in a.m && src == a.m[key]) continue;
        local values = clone src, flat = src[t.FlatGround];
        if (forest)
            foreach (i in [t.Forest, t.Swamp])
                if (values[i] > flat && values[i] < 99) values[i] = flat + (values[i] - flat) / 2;
        if (dunes)
            foreach (i in [t.Sand, t.RoughGround]) values[i] = ::Math.min(flat, values[i]);
        a.m[key] <- values;
        a.m[name] = values;
    }
};
S.Mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.m.PaleApprovedMountID <- null;
    q.m.FH_LastMark <- -10;
    q.m.FH_LastScimitar <- -10;
    q.onMovementUndo = @(__original) function( _tile, _levelDifference )
    {
        local ok = __original(_tile, _levelDifference);
        local soul = S.soulStride(this);
        if (soul != null && ok != false) soul.stride(-1);
        return ok;
    };
});
S.Mod.hook("scripts/skills/skill", function(q)
{
    q.getFatigueCost = @(__original) function()
    {
        local n = __original();
        if (n>0 && this.m.Container!=null && this.getContainer().hasSkill("trait.pale_soul_37")) n=::Math.round(n*0.85).tointeger();
        if (n <= 0 || this.m.Container == null || !this.isAttack() || this.getID() == "actives.pale_mounted_charge") return n;
        local s = S.soulStride(this.getContainer().getActor());
        return s != null && s.stride() > 0 ? ::Math.round(n * 0.8).tointeger() : n;
    };
    q.use = @(__original) function( _targetTile, _forFree = false )
    {
        local soul = !this.isAttack() || this.m.Container == null || this.getID() == "actives.pale_mounted_charge" ? null : S.soulStride(this.getContainer().getActor());
        local ok = __original(_targetTile, _forFree);
        if (ok && soul != null && !::MSU.isNull(soul))
        {
            local b = S.Mounts.Battle;
            if (b == null || b.Charge == null || b.Charge.Rider.getID() != this.getContainer().getActor().getID())
                soul.m.StrideSteps = 0;
        }
        return ok;
    };
});

S.Mod.hook("scripts/skills/skill_container", function(q)
{
    q.onCombatStarted = @(__original) function()
    {
        local a = this.getActor();
        if (a != null && !::MSU.isNull(a))
        {
            a.m.FH_LastMark = -10;
            a.m.FH_LastScimitar = -10;
            if (!a.isPlayerControlled() && S.isActive() && !a.getFlags().has("FH_EntrySoul"))
                a.getFlags().set("FH_EntrySoul",S.soulSpeciesOfActor(a));
        }
        return __original();
    };
});
