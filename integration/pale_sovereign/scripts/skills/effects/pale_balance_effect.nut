this.pale_balance_effect <- ::inherit("scripts/skills/skill",{
    m={Key="",Turns=0},
    function create()
    {
        this.m.Type=::Const.SkillType.StatusEffect;
        this.m.IsActive=false;
        this.m.IsSerialized=false;
        this.m.IsStacking=false;
        this.m.IsRemovedAfterBattle=true;
    }
    function configure(key)
    {
        local spec=::PaleSovereign.BriefEffects[key];
        this.m.Key=key;
        this.m.ID="effects.pale_"+key;
        this.m.Name=spec[0]; this.m.Description=spec[1];
        this.m.Turns=spec[2];
        local order=key=="fh_marshal_rally" || key=="fh_vizier_decree";
        this.m.Icon="skills/pale_"+key+(order?"_status":"")+".png";
        if(order || key=="flamewing_phase2") this.m.IconMini="mini_pale_"+key;
        this.m.IconDisabled=this.m.Icon;
    }
    function getDescription()
    {
        return this.m.Description+(this.m.Turns>0?"剩余 "+this.m.Turns+" 回合。":"");
    }
    function onTurnEnd()
    {
        if(this.m.Turns>0 && --this.m.Turns==0) this.removeSelf();
    }
    function onUpdate(p)
    {
        switch(this.m.Key)
        {
            case "fh_marshal_rally": p.MeleeDefense+=6;break;
            case "fh_vizier_decree": p.Initiative+=20;p.MeleeSkill+=6;break;
            case "frost_peck": p.Initiative-=15;break;
        }
    }
    function onBeforeDamageReceived(a,s,h,p)
    {
        if(this.m.Key=="fh_king_bane" && ::PaleSovereign.hasVenom(a) && !a.isAlliedWith(this.getContainer().getActor()))
            p.DamageReceivedTotalMult*=0.85;
    }
    function marked(s,t)
    {
        return this.m.Key=="fh_eagle_snipe" && s!=null && s.isAttack() && s.isRanged() && t!=null &&
            t.getSkills().hasSkill("effects.pale_eagle_marked");
    }
    function onAnySkillUsed(s,t,p)
    {
        if(this.marked(s,t)) { p.DamageTotalMult*=1.15; p.DamageDirectAdd+=0.10; }
    }
    function onTargetHit(s,t,part,hp,armor)
    {
        if(t==null || ::MSU.isNull(t) || !t.isAlive() || t.isDying() || !t.isPlacedOnMap()) return;
        local S=::PaleSovereign;
        if(this.marked(s,t)) S.playBalanceFX("snipe",t.getTile());
        if(this.m.Key!="fh_aerie_dive" || S.Mounts.Battle==null) return;
        local c=S.Mounts.Battle.Charge;
        if(c==null || !("ChargeMode" in c) || c.ChargeMode!="dive" || c.Phase!="weapon" ||
            !::MSU.isEqual(c.Rider,this.getContainer().getActor()) || !::MSU.isEqual(c.Target,t) || "FH_DiveHit" in c) return;
        c.FH_DiveHit <- true;
        if(t.getMoraleState()!=::Const.MoraleState.Ignore) t.checkMorale(-1,-10);
        t.getSkills().add(::new("scripts/skills/effects/staggered_effect"));
        S.playBalanceFX("dive",t.getTile());
    }
});
