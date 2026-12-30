this.fh_frontier_field <- ::inherit("scripts/skills/skill",{
    m={},
    function create()
    {
        this.m.ID="effects.fh_frontier_field";this.m.Name="战场号令";
        this.m.Type=::Const.SkillType.StatusEffect;this.m.Order=::Const.SkillOrder.Last;
        this.m.IsActive=false;this.m.IsHidden=true;this.m.IsStacking=false;
        this.m.IsRemovedAfterBattle=true;this.m.IsSerialized=false;
    }
    function onUpdate(p)
    {
        local a=this.getContainer().getActor(), f=::PaleSovereign.FH;
        if (!f.frontLive(a)) return;
        local tile=a.getTile(), flags=a.getFlags();
        if (tile.Properties.has("FH_MudUntil") && tile.Properties.FH_MudUntil>::Time.getRound() && !::PaleSovereign.Flight.isAirborne(a)
            && !this.getContainer().hasSkill("racial.bog_unhold")) { p.MeleeDefense-=10; p.MovementAPCostAdditional+=2; }
        if (f.totemBuff(a)) p.Bravery+=6;
        if (flags.get("FH_Kind")=="undead" && !flags.has("FH_Defector") && !flags.has("FH_Boss")
            && !(this.getContainer().hasSkill("effects.fh_shaken") && ::Time.getRound()<=1) && f.nearRace(a,"conqueror_imperium",4)!=null)
        {p.MeleeSkill+=8;p.MeleeDefense+=6;}
        if ("imperialBonus" in f) f.imperialBonus(a,p);
    }
    function onAnySkillUsed(sk,t,p)
    {
        if (sk==null || !sk.isAttack() || t==null || ::MSU.isNull(t)) return;
        local a=this.getContainer().getActor(), F=::PaleSovereign.FH;
        if (sk.isRanged() && this.getContainer().hasSkill("racial.barbarian_diver") && ::PaleSovereign.Flight.isAirborne(a)
            && !::PaleSovereign.Flight.isAirborne(t)) p.RangedSkill-=5;
        if (!sk.isRanged() && a.getFlags().get("FH_Tribe")=="orc_bloodfang" && (a.ClassName.find("orc_warrior")!=null || a.ClassName=="orc_rock_unhold")
            && F.exposed(t)) {p.MeleeSkill+=10;p.DamageArmorMult*=1.20;}
    }
    function onTurnStart()
    {
        local a=this.getContainer().getActor();
        if (::PaleSovereign.FH.frontLive(a)) ::PaleSovereign.FH.drinkMushroom(a);
    }
    function onMovementFinished()
    {
        local a=this.getContainer().getActor();
        if (::PaleSovereign.FH.frontLive(a)) ::PaleSovereign.FH.drinkMushroom(a);
    }
});
