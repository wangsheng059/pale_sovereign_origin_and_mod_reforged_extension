// ================================================================
// Ghoul Boss — Enhanced Swallow Whole
// Can swallow up to 2 player bros (vanilla = 1).
// Does NOT change boss sprites (boss keeps its unique look).
// All swallowed entities released on boss death.
// Only available in Phase 2+ (checked via phases skill).
// ================================================================

this.ghoul_boss_swallow_skill <- this.inherit("scripts/skills/skill", {
    m = {
        SwallowedEntities = null,
        MaxSwallowed = 1
    },

    function create()
    {
        this.m.ID = "actives.ghoul_boss_swallow";
        this.m.Name = "整吞";
        this.m.Description = "野兽的巨口猛然脱开，把一个人整个吞了下去。";
        this.m.Icon = "skills/active_103.png";
        this.m.IconDisabled = "skills/active_103.png";
        this.m.Overlay = "active_103";
        this.m.SoundOnHit = [
            "sounds/enemies/swallow_whole_01.wav",
            "sounds/enemies/swallow_whole_02.wav",
            "sounds/enemies/swallow_whole_03.wav"
        ];
        this.m.SoundOnMiss = [
            "sounds/enemies/swallow_whole_miss_01.wav",
            "sounds/enemies/swallow_whole_miss_02.wav",
            "sounds/enemies/swallow_whole_miss_03.wav"
        ];
        this.m.Type = this.Const.SkillType.Active;
        this.m.Order = this.Const.SkillOrder.UtilityTargeted;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsIgnoredAsAOO = true;
        this.m.ActionPointCost = 7;
        this.m.FatigueCost = 20;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
        this.m.SwallowedEntities = [];
    }

    function getSwallowedEntities()
    {
        return this.m.SwallowedEntities;
    }

    function getSwallowedCount()
    {
        return this.m.SwallowedEntities.len();
    }

    function isUsable()
    {
        if (!this.skill.isUsable()) return false;
        if (this.m.SwallowedEntities.len() >= this.m.MaxSwallowed) return false;

        // Only in phase 2+
        local phases = this.getContainer().getActor().getSkills().getSkillByID("effects.ghoul_boss_phases");
        if (phases == null) return false;
        if (phases.getPhase() < 2) return false;

        return true;
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (!this.skill.onVerifyTarget(_originTile, _targetTile)) return false;
        local entity = _targetTile.getEntity();
        if (entity == null) return false;
        if (!entity.isPlayerControlled()) return false;
        if (!entity.isAlive() || entity.isDying()) return false;
        return true;
    }

    function onUse( _user, _targetTile )
    {
        local target = _targetTile.getEntity();

        if (!_user.isHiddenToPlayer() && _targetTile.IsVisibleForPlayer)
        {
            this.Tactical.EventLog.log(
                this.Const.UI.getColorizedEntityName(_user) + " 吞下了 " +
                this.Const.UI.getColorizedEntityName(target)
            );
        }

        // Remove defensive stances
        local skills = target.getSkills();
        local stancesToRemove = ["effects.shieldwall", "effects.spearwall", "effects.riposte"];
        foreach (sid in stancesToRemove)
        {
            local s = skills.getSkillByID(sid);
            if (s != null) skills.remove(s);
        }

        if (target.getMoraleState() != this.Const.MoraleState.Ignore)
        {
            target.setMoraleState(this.Const.MoraleState.Breaking);
        }

        // Deal some damage to the swallowed bro
        target.setHitpoints(this.Math.max(5, target.getHitpoints() - this.Math.rand(10, 20)));
        target.getFlags().set("Devoured", true);
        target.removeFromMap();

        this.m.SwallowedEntities.push(target);

        // NO sprite change — boss keeps its unique champion look

        // Play sound
        if (this.m.SoundOnHit.len() != 0)
        {
            this.Sound.play(this.m.SoundOnHit[this.Math.rand(0, this.m.SoundOnHit.len() - 1)],
                this.Const.Sound.Volume.Skill, _user.getPos());
        }

        // Add status effect showing who is swallowed
        local effect = this.new("scripts/skills/effects/swallowed_whole_effect");
        effect.setName(target.getName());
        _user.getSkills().add(effect);

        // Boss heals a chunk from eating
        local healAmt = this.Math.min(80, _user.getHitpointsMax() - _user.getHitpoints());
        if (healAmt > 0) _user.setHitpoints(_user.getHitpoints() + healAmt);

        this.logInfo("black_pyramid | Ghoul boss swallowed: " + target.getName()
            + " (" + this.m.SwallowedEntities.len() + "/" + this.m.MaxSwallowed + ")");
        return true;
    }

    // Called from onAfterDeath hook — release all swallowed entities
    function releaseAll( _tile )
    {
        foreach (e in this.m.SwallowedEntities)
        {
            if (e == null) continue;
            try
            {
                this.Tactical.addEntityToMap(e, _tile.Coords.X, _tile.Coords.Y);
                e.getFlags().set("Devoured", false);
                local slime = e.getSprite("dirt");
                slime.setBrush("bust_slime");
                slime.Visible = true;
                this.logInfo("black_pyramid | Ghoul boss released: " + e.getName());
            }
            catch (err)
            {
                this.logError("black_pyramid | Failed to release swallowed entity: " + err);
            }
        }
        this.m.SwallowedEntities = [];
    }
});
