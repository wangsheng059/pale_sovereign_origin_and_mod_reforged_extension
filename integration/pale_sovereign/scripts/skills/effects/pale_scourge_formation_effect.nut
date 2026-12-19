// Scourge-route passive: uncapped proximity bonus for regular permanent undead.
this.pale_scourge_formation_effect <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "effects.pale_scourge_formation";
        this.m.Name = "亡潮列阵";
        this.m.Description = "亡灵天灾路线常驻亡灵专属（不含锁魂者）：友方亡灵结阵越多，战力越强，不设上限。";
        this.m.Icon = "skills/pale_unbreakable_status.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.Background + 3;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = false;
        this.m.IsStacking = false;
    }

    function isActiveFor( _actor )
    {
        if (_actor == null || ::MSU.isNull(_actor))
            return false;
        local S = ::PaleSovereign;
        return S.isActive() && S.oath() == S.Oath.Scourge && S.isUndead(_actor) && !S.isSoulbound(_actor);
    }

    function isHidden()
    {
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        return !this.isActiveFor(actor);
    }

    function isRangedUnit( _actor )
    {
        if ("scourgeRefineKind" in ::PaleSovereign)
            return ::PaleSovereign.scourgeRefineKind(_actor) == "archer";
        return ::PaleSovereign.isRangedSkeleton(_actor);
    }

    function countNearbyFriendlyUndead( _actor, _maxDist )
    {
        if (_actor == null || ::MSU.isNull(_actor) || !::Tactical.isActive() || !_actor.isPlacedOnMap())
            return 0;
        local myTile = _actor.getTile();
        if (myTile == null)
            return 0;
        local count = 0;
        local all = ::Tactical.Entities.getAllInstancesAsArray();
        foreach (other in all)
        {
            if (other == null || ::MSU.isNull(other) || other.getID() == _actor.getID() || !other.isAlive() || other.isDying() || !other.isPlacedOnMap())
                continue;
            if (!::PaleSovereign.isFriendlyUndead(other))
                continue;
            local oTile = other.getTile();
            if (oTile != null && myTile.getDistanceTo(oTile) <= _maxDist)
                ++count;
        }
        return count;
    }

    function onUpdate( _properties )
    {
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (!this.isActiveFor(actor))
            return;
        if (this.isRangedUnit(actor))
        {
            local n = this.countNearbyFriendlyUndead(actor, 2);
            if (n > 0)
                _properties.RangedSkill += 2 * n;
        }
        else
        {
            local n = this.countNearbyFriendlyUndead(actor, 1);
            if (n > 0)
            {
                _properties.MeleeSkill += 2 * n;
                _properties.MeleeDefense += 2 * n;
            }
        }
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (!this.isActiveFor(actor))
            return ret;
        local ranged = this.isRangedUnit(actor);
        local maxDist = ranged ? 2 : 1;
        if (ranged)
            ret.push({ id = 10, type = "text", icon = "ui/icons/ranged_skill.png", text = "2 格内每有 1 名其他友方亡灵，远程技能 [color=" + ::Const.UI.Color.PositiveValue + "]+2[/color]（不设上限）" });
        else
        {
            ret.push({ id = 10, type = "text", icon = "ui/icons/melee_skill.png", text = "相邻每有 1 名其他友方亡灵，近战技能 [color=" + ::Const.UI.Color.PositiveValue + "]+2[/color]（不设上限）" });
            ret.push({ id = 11, type = "text", icon = "ui/icons/melee_defense.png", text = "相邻每有 1 名其他友方亡灵，近战防御 [color=" + ::Const.UI.Color.PositiveValue + "]+2[/color]（不设上限）" });
        }
        if (::Tactical.isActive() && actor.isPlacedOnMap())
        {
            local n = this.countNearbyFriendlyUndead(actor, maxDist);
            if (ranged)
                ret.push({ id = 12, type = "text", icon = "ui/icons/ranged_skill.png", text = "当前：" + maxDist + " 格内友方亡灵 " + n + " 名 → 远程技能 [color=" + ::Const.UI.Color.PositiveValue + "]+" + (2 * n) + "[/color]" });
            else
                ret.push({ id = 12, type = "text", icon = "ui/icons/melee_defense.png", text = "当前：相邻友方亡灵 " + n + " 名 → 近战技能 [color=" + ::Const.UI.Color.PositiveValue + "]+" + (2 * n) + "[/color]，近战防御 [color=" + ::Const.UI.Color.PositiveValue + "]+" + (2 * n) + "[/color]" });
        }
        else
            ret.push({ id = 12, type = "hint", icon = "ui/icons/info.png", text = "战斗中根据实时站位自动生效（含常驻亡灵、锁魂者、亡灵宠物与召唤物）。" });
        return ret;
    }
});
