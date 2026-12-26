// 1-turn 5-damage reflected poison from Wyvern Scale Shield
this.pale_wyvern_thorns_poison_effect <- ::inherit("scripts/skills/skill", {
    m = {
        TurnsLeft = 1,
        Damage = 5,
        LastRoundApplied = 0
    },

    function create()
    {
        this.m.ID = "effects.pale_wyvern_thorns_poison";
        this.m.Name = "毒鳞蛰伤";
        this.m.Description = "被双足飞龙鳞盾边缘残留的毒腺棘刺划伤，体表正泛起阵阵灼麻。";
        this.m.Icon = "skills/pale_wyvern_poison.png";
        this.m.IconDisabled = "skills/pale_wyvern_poison.png";
        this.m.IconMini = "status_effect_54_mini";
        this.m.Overlay = "status_effect_54";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/regular_damage.png", text = "本回合结束时受到 " + ::MSU.Text.colorNegative("" + this.m.Damage) + " 点毒素伤害（剩余 " + this.m.TurnsLeft + " 回合）" }
        ];
    }

    function onRefresh()
    {
        this.m.TurnsLeft = 1;
    }

    function applyDamage()
    {
        if (this.m.LastRoundApplied == ::Time.getRound())
            return;
        this.m.LastRoundApplied = ::Time.getRound();

        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || actor.isDying())
            return;

        if (!actor.isHiddenToPlayer())
        {
            this.spawnIcon("status_effect_54", actor.getTile());
        }

        local hitInfo = clone ::Const.Tactical.HitInfo;
        hitInfo.DamageRegular = this.m.Damage;
        hitInfo.DamageDirect = 1.0;
        hitInfo.BodyPart = ::Const.BodyPart.Body;
        hitInfo.BodyDamageMult = 1.0;
        hitInfo.FatalityChanceMult = 0.0;
        actor.onDamageReceived(actor, this, hitInfo);

        if (--this.m.TurnsLeft <= 0)
        {
            this.removeSelf();
        }
    }

    function onWaitTurn()
    {
        this.applyDamage();
    }

    function onTurnEnd()
    {
        this.applyDamage();
    }
});
