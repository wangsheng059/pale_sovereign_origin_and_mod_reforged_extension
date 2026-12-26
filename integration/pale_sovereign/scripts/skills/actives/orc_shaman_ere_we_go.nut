// Orc Shaman Spell #1: (5 AP, 22 Fatigue, range 7, 3T CD; target ally + adjacent 1-tile allies incl. airborne wyverns get 2T +10 MSk & -1 move AP min 1)
this.orc_shaman_ere_we_go <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0,
        IsSpell = true,
        IsPaleNonPhysical = true
    },

    function create()
    {
        this.m.ID = "actives.orc_shaman_ere_we_go";
        this.m.Name = "跟我上！";
        this.m.Description = "高举图腾骨杖发出震天战吼，令指定友军及其周围 1 格内的所有友方单位（含空中飞龙）在 2 回合内获得 +10 近战技能，且每格移动消耗 −1 行动点数（最低 1 点/格）。";
        this.m.Icon = "skills/orc_shaman_ere_we_go.png";
        this.m.IconDisabled = "skills/orc_shaman_ere_we_go_sw.png";
        this.m.Overlay = "orc_shaman_ere_we_go";
        this.m.SoundOnUse = [
            "sounds/enemies/warcry_01.wav",
            "sounds/enemies/orc_charge_01.wav",
            "sounds/enemies/orc_charge_02.wav",
            "sounds/enemies/orc_charge_03.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsRanged = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsVisibleTileNeeded = false;
        this.m.ActionPointCost = 5;
        this.m.FatigueCost = 22;
        this.m.MinRange = 0;
        this.m.MaxRange = 7;
        this.m.MaxLevelDifference = 4;

        if ("PaleSovereign" in ::getroottable())
        {
            if ("Flight" in ::PaleSovereign && "registerSkillLayerRule" in ::PaleSovereign.Flight)
                ::PaleSovereign.Flight.registerSkillLayerRule(this.m.ID, "spell_cross_layer");
            if ("Mounts" in ::PaleSovereign)
            {
                if (!("NonPhysicalSkills" in ::PaleSovereign.Mounts))
                    ::PaleSovereign.Mounts.NonPhysicalSkills <- {};
                ::PaleSovereign.Mounts.NonPhysicalSkills[this.m.ID] <- true;
            }
        }
    }

    function addResources()
    {
        this.skill.addResources();
        if ("PaleSovereign" in ::getroottable() && "addFlightSkillFXResources" in ::PaleSovereign)
            ::PaleSovereign.addFlightSkillFXResources();
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        ret.push({
            id = 6,
            type = "text",
            icon = "ui/icons/vision.png",
            text = "施放距离为 " + ::MSU.Text.colorPositive("" + this.getMaxRange()) + " 格（可跨层激励升空友军）"
        });
        ret.push({
            id = 7,
            type = "text",
            icon = "ui/icons/melee_skill.png",
            text = "目标友军及相邻 1 格友军获得 2 回合 " + ::MSU.Text.colorPositive("+10") + " 近战技能，移动消耗 " + ::MSU.Text.colorPositive("−1") + " 行动点数（最低 1 点/格）"
        });
        if (this.m.CooldownLeft > 0)
        {
            ret.push({
                id = 9,
                type = "text",
                icon = "ui/tooltips/warning.png",
                text = ::MSU.Text.colorNegative("还需冷却 " + this.m.CooldownLeft + " 回合")
            });
        }
        return ret;
    }

    function onCombatStarted()
    {
        this.m.CooldownLeft = 0;
    }

    function onTurnStart()
    {
        if (this.m.CooldownLeft > 0)
            this.m.CooldownLeft -= 1;
    }

    function isUsable()
    {
        if (this.m.CooldownLeft > 0)
            return false;
        return this.skill.isUsable();
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (!this.skill.onVerifyTarget(_originTile, _targetTile))
            return false;
        if (!_targetTile.IsOccupiedByActor)
            return false;
        local target = _targetTile.getEntity();
        if (target == null || !target.isAlive() || target.isDying())
            return false;
        local user = this.getContainer().getActor();
        return target.isAlliedWith(user);
    }

    function applyBuffToTile( _user, _tile, _buffedTiles = null )
    {
        if (_tile == null || !_tile.IsOccupiedByActor)
            return 0;
        local ally = _tile.getEntity();
        if (ally == null || ::MSU.isNull(ally) || !ally.isAlive() || ally.isDying())
            return 0;
        if (!ally.isAlliedWith(_user))
            return 0;

        ally.getSkills().add(::new("scripts/skills/effects/orc_shaman_ere_we_go_effect"));
        if (_buffedTiles != null)
            _buffedTiles.push(_tile);
        if (!ally.isHiddenToPlayer())
        {
            this.spawnIcon("status_effect_94", _tile);
        }
        return 1;
    }

    function onUse( _user, _targetTile )
    {
        this.m.CooldownLeft = 3;
        local buffedTiles = [];
        local count = this.applyBuffToTile(_user, _targetTile, buffedTiles);
        for (local dir = 0; dir < 6; ++dir)
        {
            if (_targetTile.hasNextTile(dir))
            {
                count += this.applyBuffToTile(_user, _targetTile.getNextTile(dir), buffedTiles);
            }
        }
        if (count > 0 && "PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
        {
            ::PaleSovereign.playFlightSkillFX("orc_ere_we_go", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile, { BuffedTiles = buffedTiles });
        }
        if (!_user.isHiddenToPlayer() && count > 0)
        {
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + " 咆哮施展【跟我上！】，激励了 " + count + " 名部族战士！");
        }
        return count > 0;
    }
});
