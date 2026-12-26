// Orc Shaman Racial Aura: (+5 Resolve to allied Orcs & Wyverns within 6 tiles; on death triggers negative morale check on allied Orcs)
this.orc_shaman_racial <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "racial.orc_shaman";
        this.m.Name = "萨满图腾光环";
        this.m.Description = "兽人萨满掌管部族图腾与驯龙秘仪，6 格内的兽人与飞龙在图腾鼓舞下决心提升；一旦萨满毙命，周围兽人将陷入动摇。";
        this.m.Icon = "skills/orc_shaman_ere_we_go.png";
        this.m.IconDisabled = "skills/orc_shaman_ere_we_go.png";
        this.m.Type = ::Const.SkillType.Racial | ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.Last;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsHidden = true;
    }

    function isOrcOrWyvernAlly( _shaman, _other )
    {
        if (_other == null || ::MSU.isNull(_other) || !_other.isAlive() || _other.isDying())
            return false;
        if (!_other.isAlliedWith(_shaman))
            return false;
        local flags = _other.getFlags();
        if (flags != null && (flags.has("orc") || flags.has("wyvern")))
            return true;
        if (_other.getSkills().hasSkill("racial.rf_orc"))
            return true;
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && ::PaleSovereign.Mounts.isMounted(_other))
        {
            local st = ::PaleSovereign.Mounts.getState(_other);
            if (st != null && st.Family != null && st.Family.ID == "wyvern")
                return true;
        }
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isSoloFlyer(_other))
        {
            local fst = ::PaleSovereign.Flight.getState(_other);
            if (fst != null && (fst.SoloKey == "wild_wyvern" || fst.SoloKey == "wild_wyvern_young"))
                return true;
        }
        return false;
    }

    function distributeAura()
    {
        if (!::Tactical.isActive())
            return;
        local shaman = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (shaman == null || ::MSU.isNull(shaman) || !shaman.isAlive() || shaman.isDying())
            return;
        local allActors = ::Tactical.Entities.getAllInstancesAsArray();
        foreach (a in allActors)
        {
            if (!this.isOrcOrWyvernAlly(shaman, a))
                continue;
            if (!a.getSkills().hasSkill("effects.orc_shaman_aura"))
            {
                a.getSkills().add(::new("scripts/skills/effects/orc_shaman_aura_effect"));
            }
        }
    }

    function onCombatStarted()
    {
        this.distributeAura();
    }

    function onNewRound()
    {
        this.distributeAura();
    }

    function onTurnStart()
    {
        this.distributeAura();
    }

    function onDeath( _fatalityType )
    {
        local shaman = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (shaman == null || ::MSU.isNull(shaman) || !::Tactical.isActive())
            return;
        local allActors = ::Tactical.Entities.getAllInstancesAsArray();
        foreach (a in allActors)
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || a.getID() == shaman.getID())
                continue;
            if (!a.isAlliedWith(shaman))
                continue;
            a.getSkills().update();
            if (a.getSkills().hasSkill("racial.rf_orc") || (a.getFlags() != null && a.getFlags().has("orc")))
            {
                a.checkMorale(-1, -10);
            }
        }
    }
});
