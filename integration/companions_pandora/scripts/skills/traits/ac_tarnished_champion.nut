// A tactical view of a captured champion's durable lineage. No new
// companion save index and no participation in the human duel system.
this.ac_tarnished_champion <- ::inherit("scripts/skills/traits/hsc_tarnished_champion_trait", {
    m = { Bound=false },

    function create()
    {
        this.hsc_tarnished_champion_trait.create();
        this.m.IsSerialized=false;
        this.m.IsStacking=false;
    }

    function isUndeadBearer() { return this.m.Bound; }
    function isDuelVictor() { return false; }

    function getDescription()
    {
        return this.isEN() ? "A captured champion retains part of its former prowess. If eligible for saddling, it counts as a champion for bloodline and tier progression."
            : "曾经的冠军虽已受缚，仍保留部分实力。若该物种能转为坐骑，血脉与升阶资格仍按冠军计算。";
    }

    function getTooltip()
    {
        local list=this.hsc_tarnished_champion_trait.getTooltip();
        return list.filter(@(_,row) !("id" in row) || row.id!=19);
    }

    function onUpdate(p)
    {
        local sc=this.getContainer();
        if (sc==null || ::MSU.isNull(sc) || sc.hasSkill("racial.champion")) return;
        this.hsc_tarnished_champion_trait.onUpdate(p);
    }
});
