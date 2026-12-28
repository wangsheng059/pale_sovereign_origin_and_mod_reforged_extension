// 坐骑撕裂的伤口。重铸的流血按层数永久叠加，坐骑流血要求固定数值、固定回合，所以单独一份。
this.pale_mounted_bleed_effect <- ::inherit("scripts/skills/skill", {
    m = {
        Damage = 5,
        TurnsLeft = 2,
        LastRound = 0
    },

    function create()
    {
        this.m.ID = "effects.pale_mounted_bleed";
        this.m.Name = "撕裂伤口";
        this.m.Description = "利齿撕开深创，鲜血直流。";
        this.m.KilledString = "失血而死";
        this.m.Icon = "skills/pale_mounted_bleed.png";
        this.m.IconDisabled = "skills/pale_mounted_bleed.png";
        this.m.IconMini = "pale_mounted_bleed_mini";
        this.m.Overlay = "pale_mounted_bleed";
        this.m.Type = ::Const.SkillType.StatusEffect | ::Const.SkillType.DamageOverTime;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    // 原版反击 AI 会对身上每个持续伤害效果调用它，缺了会卡死战斗
    function getDamage()
    {
        return this.m.Damage;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/health.png", text = "每回合失去 " + ::MSU.Text.colorNegative("" + this.m.Damage) + " 点生命值（余 " + this.m.TurnsLeft + " 回合）" });
        return ret;
    }

    function onRefresh()
    {
        this.m.TurnsLeft = 2;
        this.spawnIcon(this.m.Overlay, this.getContainer().getActor().getTile());
    }

    function applyDamage()
    {
        if (this.m.LastRound == ::Time.getRound())
            return;
        this.m.LastRound = ::Time.getRound();
        local actor = this.getContainer().getActor();
        this.spawnIcon(this.m.Overlay, actor.getTile());
        local hit = clone ::Const.Tactical.HitInfo;
        hit.DamageRegular = this.m.Damage;
        hit.DamageDirect = 1.0;
        hit.BodyPart = ::Const.BodyPart.Body;
        hit.BodyDamageMult = 1.0;
        hit.FatalityChanceMult = 0.0;
        if (--this.m.TurnsLeft <= 0)
            this.removeSelf();
        actor.onDamageReceived(actor, this, hit);
    }

    function onTurnEnd()
    {
        this.applyDamage();
    }

    function onWaitTurn()
    {
        this.applyDamage();
    }
});
