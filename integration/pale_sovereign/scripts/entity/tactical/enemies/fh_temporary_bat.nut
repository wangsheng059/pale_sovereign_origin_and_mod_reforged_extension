this.fh_temporary_bat <- ::inherit("scripts/entity/tactical/enemies/vampiric_bat", {
    m = {},
    function create()
    {
        this.vampiric_bat.create();
        this.m.XP = 0;
        this.m.Name = "蝠潮幻影";
        foreach (k in ["PaleSummoned","FH_Summoned","FH_NoLoot","FH_NoSoul","FH_NoCapture"]) this.getFlags().set(k,true);
    }
    function makeMiniboss() { return false; }
    function onDeath( killer, skill, tile, fatality ) { this.actor.onDeath(killer,skill,null,fatality); }
    function getLootForTile( killer, loot ) {}
    function onBeforeCombatResult() {}
});
