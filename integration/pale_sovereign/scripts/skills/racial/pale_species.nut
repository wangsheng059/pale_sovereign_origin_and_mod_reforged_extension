this.pale_species <- ::inherit("scripts/skills/skill",{
    m={Key=""},
    function create()
    {
        this.m.Type=::Const.SkillType.Racial;
        this.m.IsActive=false;
        this.m.IsSerialized=false;
        this.m.IsStacking=false;
    }
    function configure(key)
    {
        local spec=::PaleSovereign.Species[key];
        this.m.Key=key;
        this.m.ID="racial.pale_"+key;
        this.m.Name=spec[0];
        if(key=="flamewing_boss") this.m.DamageType.add(::Const.Damage.DamageType.Burning);
        this.m.Description=spec[1];
        this.m.Icon="skills/pale_"+(key=="flamewing_boss"?"flamewing_scales":key)+".png";
        this.m.IconDisabled=this.m.Icon;
    }
    function onUpdate(p)
    {
        switch(this.m.Key)
        {
            case "wyvern_scales": p.IsImmuneToPoison=true; p.IsImmuneToDisarm=true; break;
            case "flamewing_boss": p.IsImmuneToFire=true; p.IsImmuneToPoison=true; p.IsImmuneToRoot=true; break;
            case "gargoyle_stone":
                p.IsImmuneToBleeding=true; p.IsImmuneToPoison=true; p.IsAffectedByInjuries=false; p.IsAffectedByNight=false; break;
            case "vampiric_bat":
                p.IsAffectedByNight=false;
                if(::Tactical.isActive() && ::PaleSovereign.Flight.isNightBattle()) p.Initiative+=15;
                break;
            case "vulture_carrion": p.IsImmuneToFire=true;break;
            case "barrow_crows": p.IsImmuneToKnockBackAndGrab=true; p.IsImmuneToRoot=true;break;
        }
    }
    function onBeforeDamageReceived(a,s,h,p)
    {
        local ranged=s!=null && s.isRanged();
        switch(this.m.Key)
        {
            case "wyvern_scales": if(ranged) p.DamageReceivedTotalMult*=0.85;break;
            case "flamewing_boss": if(ranged) p.DamageReceivedTotalMult*=0.8;break;
            case "barrow_crows": if(ranged) p.DamageReceivedTotalMult*=0.7;break;
            case "gargoyle_stone":
                if(ranged || (s!=null && s.getDamageType().contains(::Const.Damage.DamageType.Piercing)))
                    p.DamageReceivedTotalMult*=0.75;
                break;
        }
    }
    function onAnySkillUsed(s,t,p)
    {
        if(s==null || !s.isAttack() || t==null || ::MSU.isNull(t)) return;
        local S=::PaleSovereign;
        switch(this.m.Key)
        {
            case "wyvern_scales":
                if (["actives.pale_wyvern_bite","actives.pale_wyvern_tail_sting","actives.pale_wyvern_spit"].find(s.getID())!=null && S.hasVenom(t)) p.DamageTotalMult*=1.10;
                break;
            case "gryphon_apex":
                if(t.getHitpointsPct()>0.75 || "SoloDiver" in S.Flight && S.Flight.SoloDiver==this.getContainer().getActor().getID())
                {
                    p.DamageArmorMult*=1.15;
                    p.HitChance[::Const.BodyPart.Head]+=10;
                }
                break;
            case "eagle_eyes":
            case "frost_eagle":
                if(t.getSkills().hasSkill("effects.pale_eagle_marked"))
                { S.Mounts.addHitChance(p,10,s.isRanged()); p.DamageTotalMult*=1.10; }
                break;
            case "vulture_carrion":
                if(t.getHitpointsPct()<0.5 || t.getSkills().hasSkill("effects.bleeding")) p.DamageTotalMult*=1.10;
                break;
            case "frost_raven":
                if(t.getSkills().hasSkill("effects.rf_grave_chill")) S.Mounts.addHitChance(p,10,s.isRanged());
                break;
        }
    }
    function onTargetHit(s,t,part,hp,armor)
    {
        if(this.m.Key!="frost_eagle" || s==null || s.getID()!="actives.pale_frost_peck" || t==null || !t.isAlive() || t.isDying()) return;
        ::PaleSovereign.applyBriefEffect(t,"frost_peck");
        ::PaleSovereign.playBalanceFX("frost",t.getTile());
    }
    function onTurnStart()
    {
        if(this.m.Key!="flamewing_boss") return;
        local a=this.getContainer().getActor();
        if(!a.isPlacedOnMap()) return;
        local tile=a.getTile();
        for(local d=0;d<6;++d)
        {
            if(!tile.hasNextTile(d)) continue;
            local next=tile.getNextTile(d);
            if(!next.IsOccupiedByActor) continue;
            local t=next.getEntity();
            if(a.isAlliedWith(t) || !t.isAlive() || t.isDying() || t.getCurrentProperties().IsImmuneToFire) continue;
            ::PaleSovereign.playBalanceFX("burn",next);
            if (::Elemental.enabled())
            {
                if (::Elemental.once(a,"scales."+t.getID(),true))
                    ::Elemental.deal(t,a,this,2,6,"periodic",0,false);
            }
            else ::PaleSovereign.directDamage(a,this,t,6);
        }
    }
});
