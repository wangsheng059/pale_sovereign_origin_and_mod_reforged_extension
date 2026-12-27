// Eagle Mark target debuff (-10 RangedDefense, non-stacking, persists while at least one marking raptor caster remains airborne).
this.pale_eagle_marked_effect <- ::inherit("scripts/skills/skill", {
    m = {
        CasterIDs = null,
        FH_BowTurns = 0
    },

    function create()
    {
        this.m.ID = "effects.pale_eagle_marked";
        this.m.Name = "巨鹰标记";
        this.m.Description = "被高空巨鹰锁定行踪，更难闪避箭矢、弩矢与投网。";
        this.m.Icon = "skills/pale_eagle_marked.png";
        this.m.IconDisabled = "skills/pale_eagle_marked.png";
        this.m.IconMini = "pale_eagle_marked_mini";
        this.m.Overlay = "pale_eagle_marked";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.CasterIDs = [];
    }

    function getActorSafe()
    {
        local container = this.getContainer();
        if (container == null || ::MSU.isNull(container))
            return null;
        local actor = container.getActor();
        if (actor == null || ::MSU.isNull(actor))
            return null;
        return actor instanceof ::WeakTableRef ? actor.get() : actor;
    }

    function addCaster( _casterID )
    {
        if (this.m.CasterIDs == null)
            this.m.CasterIDs = [];
        if (this.m.CasterIDs.find(_casterID) == null)
            this.m.CasterIDs.push(_casterID);
    }

    function removeCaster( _casterID )
    {
        if (this.m.CasterIDs == null)
            return;
        local idx = this.m.CasterIDs.find(_casterID);
        if (idx != null)
            this.m.CasterIDs.remove(idx);
        if (this.m.CasterIDs.len() == 0 && this.m.FH_BowTurns == 0)
            this.removeSelf();
    }

    function pruneInvalidCasters()
    {
        if (this.m.CasterIDs == null || !("Flight" in ::PaleSovereign))
            return false;
        local F = ::PaleSovereign.Flight;
        local me = this.getActorSafe();
        if (me == null)
            return false;
        local myID = me.getID();
        local valid = [];
        foreach (cid in this.m.CasterIDs)
        {
            local caster = ::Tactical.getEntityByID(cid);
            if (caster == null || ::MSU.isNull(caster) || !caster.isAlive() || !caster.isPlacedOnMap())
                continue;
            if (!F.isAirborne(caster))
                continue;
            local st = F.getState(caster);
            if (st == null || st.MarkedTargetID != myID)
                continue;
            valid.push(cid);
        }
        this.m.CasterIDs = valid;
        return valid.len() > 0 || this.m.FH_BowTurns > 0;
    }

    function onUpdate( _properties )
    {
        if (!this.pruneInvalidCasters())
        {
            this.removeSelf();
            return;
        }
        _properties.RangedDefense -= 10;
    }

    function onTurnEnd()
    {
        if (this.m.FH_BowTurns > 0 && --this.m.FH_BowTurns == 0 && !this.pruneInvalidCasters()) this.removeSelf();
    }

    function onTurnStart()
    {
        if (!this.pruneInvalidCasters())
            this.removeSelf();
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/ranged_defense.png", text = ::MSU.Text.colorNegative("−10") + " 远程防御（对远程武器与投网均生效，不叠加）" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/special.png", text = "施法者保持高空飞行期间持续生效；施法者落地、迫降、阵亡或转标后自动解除" });
        return ret;
    }
});
