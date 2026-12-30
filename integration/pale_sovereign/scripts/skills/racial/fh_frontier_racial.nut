this.fh_frontier_racial <- ::inherit("scripts/skills/skill",{
    m={Race="",Ire=0,Pain=-1,Steps=0,LastMorale=0,Defied=false,Recover=-1},
    function init(id)
    {
        local spec=::PaleSovereign.FH.Racials[id];
        this.m.Race=id;
        this.m.ID="racial."+id;
        this.m.Name=spec[0];this.m.Description=spec[1];
        this.m.Icon="skills/fh_"+spec[2]+".png";
        this.m.Type=::Const.SkillType.Racial;
        this.m.Order=::Const.SkillOrder.First+5;
        this.m.IsActive=false;
        this.m.IsStacking=false;
        this.m.IsRemovedAfterBattle=false;
        this.m.IsHidden=false;
    }
    function getName() { return this.m.Name+(this.m.Ire>0?" · 铁怒 "+this.m.Ire:""); }
    function getTooltip() { return this.getDefaultTooltip(); }
    function onCombatStarted()
    {
        this.m.Ire=0;this.m.Pain=-1;this.m.Steps=0;this.m.Defied=false;this.m.Recover=-1;
        this.m.LastMorale=this.getContainer().getActor().getMoraleState();
        ::PaleSovereign.FH.paintBeast(this.getContainer().getActor());
    }
    function onCombatFinished() { this.m.Ire=0;this.m.Pain=-1;this.m.Steps=0; }
    function onMovementStep(tile,level)
    {
        if (this.m.Race=="orc_feral_reaver" && ::PaleSovereign.Mounts.isMounted(this.getContainer().getActor())) ++this.m.Steps;
    }
    function onTurnStart()
    {
        this.m.Steps=0;
        local a=this.getContainer().getActor(), F=::PaleSovereign.FH, race=this.m.Race;
        if (race=="conqueror_imperium") F.checkEmperor(a);
        if (race=="orc_mirefang_lord" && ::PaleSovereign.Flight.isAirborne(a)) a.setFatigue(::Math.max(0,a.getFatigue()-6));
        if (this.m.Recover==::Time.getRound()) return;
        this.m.Recover=::Time.getRound();
        if (race=="rock_unhold" || race=="bog_unhold")
        {
            local rock=race=="rock_unhold", acid=this.getContainer().hasSkill("effects.elem_acid"), burn=this.getContainer().hasSkill("effects.elem_burning");
            local heal=::Math.floor(a.getHitpointsMax()*(rock?0.05:0.1));
            if (rock && acid && !burn) heal=::Math.floor(heal/2);
            a.setHitpoints(::Math.min(a.getHitpointsMax(),a.getHitpoints()+heal));
            if (rock) F.repairHide(a,burn || acid?7:15);
        }
    }
    function onUpdate(p)
    {
        local a=this.getContainer().getActor(), r=this.m.Race;
        if (r=="tundra_mammoth" || r=="rock_unhold" || r=="bog_unhold" || r=="conqueror_imperium") p.IsImmuneToKnockBackAndGrab=true;
        if (r=="conqueror_imperium")
        {
            p.IsImmuneToStun=true;p.IsImmuneToBleeding=true;p.IsImmuneToPoison=true;p.IsImmuneToDisarm=true;
            if (a.getFlags().getAsInt("FH_EmperorPhase")==2) {p.ActionPoints=12;p.MeleeDamageMult*=1.2;}
        }
        if (r=="orc_scarhide_lord")
        {
            p.IsImmuneToStun=true;
            if (a.getHitpointsPct()<0.5) {p.Initiative+=15;p.MeleeDamageMult*=1.2;}
        }
        if (r=="orc_scarhide") p.ThresholdToReceiveInjuryMult*=1.25;
        if (r=="orc_ironscar_berserk" && this.m.Ire>0) p.MeleeDamageMult*=1.0+0.05*this.m.Ire;
        if (r=="orc_mirefang_lord") p.IsImmuneToPoison=true;
    }
    function onAnySkillUsed(sk,t,p)
    {
        if (sk==null || t==null || ::MSU.isNull(t) || !sk.isAttack() || sk.isRanged()) return;
        local a=this.getContainer().getActor(), r=this.m.Race, F=::PaleSovereign.FH;
        if (r=="orc_flayer" && F.openFlesh(t)) p.MeleeSkill+=8;
        if (r=="barbarian_pack" && F.packAttack(a,t)) p.MeleeSkill+=5;
        if (r=="orc_bloodfang_lord" && F.exposed(t)) p.DamageArmorMult*=1.25;
    }
    function onTargetKilled(t,sk)
    {
        if (this.m.Race=="orc_ironscar_berserk" && ::BGP.wasEnemyKill(this.getContainer().getActor(),t)) this.m.Ire=::Math.min(4,this.m.Ire+1);
    }
    function onDamageReceived(attacker,hp,armor)
    {
        local a=this.getContainer().getActor(), r=this.m.Race, F=::PaleSovereign.FH;
        if (r=="orc_ironscar_berserk" && hp>=25) this.m.Ire=::Math.min(4,this.m.Ire+1);
        if (r=="orc_scarhide" && hp>0 && this.m.Pain!=::Time.getRound() && attacker!=null && !::MSU.isNull(attacker) && attacker!=a)
        {
            this.m.Pain=::Time.getRound();
            local buff=F.frontStatus(a,"pain",2);
            if (buff.m.Start!=this.m.Pain) {buff.m.Secondary=this.m.Pain+1;buff.m.Count=2;buff.m.Start=this.m.Pain;}
            if (F.nearRace(a,"orc_blood_totem",3)!=null) a.setFatigue(::Math.max(0,a.getFatigue()-6));
        }
        if (r=="bog_unhold" && F.adjacent(a,attacker) && ::Math.rand(1,100)<=35) F.frontStatus(attacker,"mud",1);
    }
});
