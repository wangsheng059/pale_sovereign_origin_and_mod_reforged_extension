// T4 High Priest & Boss Cardinal Round-1 auto-bestowal (0 AP, adapted from perk.bgp_bestow):
// Bestows "先锋圣印" onto strongest allied Paladin/Oathbringer, and "审判圣印" onto strongest allied Witch Hunter / Champion.
this.pale_crusader_holy_seal_skill <- ::inherit("scripts/skills/skill", {
    m = {
        Bestowed = false
    },
    function create()
    {
        this.m.ID = "actives.pale_crusader_holy_seal";
        this.m.Name = "圣廷授印";
        this.m.Description = "战斗开始时，自动（0 行动点）为麾下最强圣骑士/执誓者赐予【先锋圣印】，并为猎巫人/猎巫人冠军赐予【审判圣印】。";
        this.m.Icon = "skills/pale_crusader_aura_t4.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.Perk;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsHidden = false;
        this.m.IsSerialized = false;
    }

    function addResources()
    {
        this.skill.addResources();
        ::Tactical.addResource("gfx/pale_crusader_fx.png");
    }

    function tryBestowSeals()
    {
        if (this.m.Bestowed)
            return true;
        if (!("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return false;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || !actor.isPlacedOnMap())
            return false;

        local bestVanguard = null;
        local bestVanguardScore = -1;
        local bestInquisitor = null;
        local bestInquisitorScore = -1;

        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap())
                continue;
            if (::MSU.isEqual(a, actor) || !a.isAlliedWith(actor))
                continue;

            local p = a.getBaseProperties();
            if (!a.getSkills().hasSkill("effects.pale_crusader_seal_vanguard") && p.RangedSkill < 80)
            {
                local vScore = p.MeleeSkill * 2 + p.MeleeDefense + p.Hitpoints;
                if (vScore > bestVanguardScore)
                {
                    bestVanguardScore = vScore;
                    bestVanguard = a;
                }
            }
            if (!a.getSkills().hasSkill("effects.pale_crusader_seal_inquisitor") && p.RangedSkill >= 80)
            {
                local iScore = p.RangedSkill * 3 + p.Initiative;
                if (iScore > bestInquisitorScore)
                {
                    bestInquisitorScore = iScore;
                    bestInquisitor = a;
                }
            }
        }

        if (bestVanguard == null && bestInquisitor == null)
            return false;

        if (bestVanguard != null)
        {
            local sv = ::new("scripts/skills/effects/pale_crusader_seal_vanguard_effect");
            sv.setGranter(actor);
            bestVanguard.getSkills().add(sv);
            bestVanguard.setDirty(true);
        }
        if (bestInquisitor != null)
        {
            local si = ::new("scripts/skills/effects/pale_crusader_seal_inquisitor_effect");
            si.setGranter(actor);
            bestInquisitor.getSkills().add(si);
            bestInquisitor.setDirty(true);
        }
        this.m.Bestowed = true;
        ::PaleSovereign.playCrusaderSkillFX("holy_seal", actor.isPlacedOnMap() ? actor.getTile() : null, null, {
            VanguardTile = bestVanguard != null && bestVanguard.isPlacedOnMap() ? bestVanguard.getTile() : null,
            InquisitorTile = bestInquisitor != null && bestInquisitor.isPlacedOnMap() ? bestInquisitor.getTile() : null
        });
        if (!actor.isHiddenToPlayer())
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 颁下【圣廷授印】，赐予先锋与审判圣辉！");
        return true;
    }

    function onCombatStarted() { this.m.Bestowed = false; this.tryBestowSeals(); }
    function onNewRound() { if (!this.m.Bestowed) this.tryBestowSeals(); }
    function onTurnStart() { if (!this.m.Bestowed) this.tryBestowSeals(); }
    function onCombatFinished()
    {
        this.skill.onCombatFinished();
        this.m.Bestowed = false;
    }
});
