// Legendary HQ "圣廷祝圣结界": +15 Bravery, +5 MeleeDefense, +5 RangedDefense & -5% damage received while Grandmaster Valerian OR Cardinal Sebastian lives.
// When BOTH bosses fall, shatters dramatically and inflicts a -20 Bravery MentalAttack morale check on all remaining Crusaders!
this.pale_crusader_hq_sanctuary_effect <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "effects.pale_crusader_hq_sanctuary";
        this.m.Name = "圣廷祝圣结界";
        this.m.Description = "只要圣廷大团长瓦勒里安或红衣主教塞巴斯蒂安任一人存活，净世圣廷主祭坛的金辉结界便持续庇护全军（决心 +15、近战防御 +5、远程防御 +5、受总伤害 −5%）；若二者皆殁，结界当场崩裂反噬全军士气！";
        this.m.Icon = "skills/pale_crusader_aura_t4.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function arePillarsAlive( _excludeVictim = null )
    {
        if (!("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return true;
        local actor = this.getContainer().getActor();
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying())
                continue;
            if (_excludeVictim != null && !::MSU.isNull(_excludeVictim) && ::MSU.isEqual(a, _excludeVictim))
                continue;
            if (actor != null && !::MSU.isNull(actor) && !a.isAlliedWith(actor))
                continue;
            local t = a.getType();
            if (t == ::Const.EntityType.PaleCrusaderBossGrandmaster || t == ::Const.EntityType.PaleCrusaderBossCardinal)
                return true;
        }
        return false;
    }

    function onUpdate( _properties )
    {
        if (this.arePillarsAlive())
        {
            _properties.Bravery += 15;
            _properties.MeleeDefense += 5;
            _properties.RangedDefense += 5;
            _properties.DamageReceivedTotalMult *= 0.95;
        }
    }

    function onOtherActorDeath( _killer, _victim, _skill, _deathTile, _corpseTile, _fatalityType )
    {
        if (_victim == null || ::MSU.isNull(_victim))
            return;
        local vt = _victim.getType();
        if (vt != ::Const.EntityType.PaleCrusaderBossGrandmaster && vt != ::Const.EntityType.PaleCrusaderBossCardinal)
            return;
        if (this.arePillarsAlive(_victim))
            return;

        // First surviving sanctuary holder triggers the global shatter broadcast & cleanup across all remaining Crusaders.
        local myActor = this.getContainer().getActor();
        ::Tactical.EventLog.log("[color=#d49b2a]【圣廷祝圣结界崩裂】[/color] 圣廷大团长与红衣主教双双陨落，主祭坛的金辉结界轰然炸碎，残存圣教军士气剧震！");
        try { ::Tactical.CameraDirector.addCameraShake(::Tactical.getCamera(), ::Const.Tactical.ShakeLayers.Quake, 6, 1.0, 0.35); } catch (e) {}

        local survivors = [];
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying())
                continue;
            if (myActor != null && !::MSU.isNull(myActor) && a.isAlliedWith(myActor))
                survivors.push(a);
        }
        foreach (s in survivors)
        {
            local eff = s.getSkills().getSkillByID("effects.pale_crusader_hq_sanctuary");
            if (eff != null)
                eff.removeSelf();
            s.setDirty(true);
            if (s.getMoraleState() != ::Const.MoraleState.Ignore)
                s.checkMorale(-1, -20, ::Const.MoraleCheckType.MentalAttack);
        }
    }
});
