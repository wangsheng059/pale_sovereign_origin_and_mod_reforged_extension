// Wyvern Bone Poison status effect: 6 poison damage per turn for 2 turns, -5 Initiative
this.pale_wyvern_bone_poison_effect <- ::inherit("scripts/skills/skill", {
    m = {
        TurnsLeft = 2,
        Damage = 6,
        LastRoundApplied = 0
    },

    function create()
    {
        this.m.ID = "effects.pale_wyvern_bone_poison";
        this.m.Name = "飞龙骨毒";
        this.m.Description = "被双足飞龙毒骨标枪蓄毒深槽中的浓缩骨毒浸入伤口，经脉刺痛发麻，动作明显迟缓。";
        this.m.Icon = "skills/pale_wyvern_poison.png";
        this.m.IconDisabled = "skills/pale_wyvern_poison.png";
        this.m.IconMini = "pale_wyvern_poison_mini";
        this.m.Overlay = "status_effect_54";
        this.m.SoundOnUse = [
            "sounds/enemies/dlc2/giant_spider_poison_01.wav",
            "sounds/enemies/dlc2/giant_spider_poison_02.wav"
        ];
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
            { id = 10, type = "text", icon = "ui/icons/regular_damage.png", text = "每回合受到 " + ::MSU.Text.colorDamage("" + this.m.Damage) + " 点毒素伤害（剩余 " + this.m.TurnsLeft + " 回合）" },
            { id = 11, type = "text", icon = "ui/icons/initiative.png", text = ::MSU.Text.colorNegative("−5") + " 主动值" }
        ];
    }

    function resetTime()
    {
        this.m.TurnsLeft = 2;
    }

    function onRefresh()
    {
        this.m.TurnsLeft = 2;
    }

    function onUpdate( _properties )
    {
        _properties.Initiative -= 5;
    }

    function applyDamage()
    {
        if (this.m.LastRoundApplied == ::Time.getRound())
            return;
        this.m.LastRoundApplied = ::Time.getRound();

        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || actor.isDying())
            return;
        if (actor.getCurrentProperties().IsImmuneToPoison || actor.getFlags().has("undead"))
        {
            this.removeSelf();
            return;
        }

        if (!actor.isHiddenToPlayer())
        {
            this.spawnIcon("status_effect_54", actor.getTile());
            if (this.m.SoundOnUse.len() > 0)
            {
                ::Sound.play(this.m.SoundOnUse[::Math.rand(0, this.m.SoundOnUse.len() - 1)], ::Const.Sound.Volume.RacialEffect, actor.getPos());
            }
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
