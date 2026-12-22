// Deprecated charge movement lock stub (removed per player feedback).
// Immediately releases itself if ever instantiated by legacy paths or old state.
this.pale_mounted_charge_lock_effect <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = ::PaleSovereign.Mounts.LockID;
        this.m.Name = "冲势已尽";
        this.m.Description = "刚完成一次冲锋。";
        this.m.Icon = "skills/pale_mounted_charge_lock.png";
        this.m.IconDisabled = "skills/pale_mounted_charge_lock.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsHidden = true;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function onAdded()
    {
        this.release();
    }

    function onUpdate( _properties )
    {
    }

    function release()
    {
        local container = this.getContainer();
        if (container != null && !::MSU.isNull(container))
        {
            local actor = container.getActor();
            if (actor != null && !::MSU.isNull(actor))
            {
                local state = ::PaleSovereign.Mounts.getState(actor);
                if (state != null)
                    state.Locked = false;
            }
        }
        this.removeSelf();
    }

    function onTurnEnd()
    {
        this.release();
    }

    function onTurnStart()
    {
        this.release();
    }
});
