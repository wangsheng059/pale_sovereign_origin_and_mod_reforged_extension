// ================================================================
// Mummy Boss — Miasma Aura (passive)
//
// Tracks cumulative damage received. When 200+ HP damage
// accumulated, releases miasma cloud centered on the mummy
// (same as skeleton priest's miasma_skill — 7 tiles, 3 rounds).
// Resets counter after each trigger — can fire multiple times.
// Does not affect undead (mummy's allies are safe).
// ================================================================

this.mummy_miasma_aura_skill <- this.inherit("scripts/skills/skill", {
    m = {
        DamageAccumulated = 0,
        DamageThreshold = 200,
        TimesTriggered = 0
    },

    function create()
    {
        this.m.ID = "effects.mummy_miasma_aura";
        this.m.Name = "陵墓瘴气";
        this.m.Description = "远古的诅咒从木乃伊的伤口中渗出。承受足够的伤害后，周围会爆发出一团瘴气。";
        this.m.Icon = "skills/active_101.png";
        this.m.IconMini = "status_effect_55_mini";
        this.m.Type = this.Const.SkillType.StatusEffect;
        this.m.Order = this.Const.SkillOrder.VeryLast;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsHidden = false;
    }

    function getTooltip()
    {
        local remaining = this.m.DamageThreshold - this.m.DamageAccumulated;
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            {
                id = 10, type = "text",
                icon = "ui/icons/special.png",
                text = "再受到 [color=" + this.Const.UI.Color.NegativeValue + "]"
                    + remaining + "[/color] 点伤害后，瘴气将会爆发。"
            }
        ];
    }

    function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
    {
        if (_damageHitpoints <= 0 || ::Elemental.enabled()) return;
        this.countLoss(_damageHitpoints);
    }

    function countLoss(_damageHitpoints)
    {

        this.m.DamageAccumulated += _damageHitpoints;

        local actor = this.getContainer().getActor();
        this.logInfo("black_pyramid | Mummy miasma: +" + _damageHitpoints
            + " dmg, accumulated=" + this.m.DamageAccumulated
            + "/" + this.m.DamageThreshold);

        if (this.m.DamageAccumulated >= this.m.DamageThreshold)
        {
            this.m.DamageAccumulated = 0;
            this.m.TimesTriggered++;
            this._releaseMiasma(actor);
        }
    }

    function _releaseMiasma( _actor )
    {
        if (!_actor.isAlive() || _actor.isDying()) return;
        if (_actor.getTile() == null) return; // vanilla-совместимо (isPlacedOnMap не существует в ванилле)

        local myTile = _actor.getTile();

        this.logInfo("black_pyramid | Mummy releases MIASMA! (trigger #" + this.m.TimesTriggered + ")");

        // Play miasma sound
        local sounds = [
            "sounds/enemies/miasma_spell_01.wav",
            "sounds/enemies/miasma_spell_02.wav",
            "sounds/enemies/miasma_spell_03.wav"
        ];
        this.Sound.play(sounds[this.Math.rand(0, sounds.len() - 1)],
            this.Const.Sound.Volume.Skill * 1.2, _actor.getPos());

        // Collect target tiles: center + 6 neighbors
        local targets = [];
        targets.push(myTile);

        for (local i = 0; i < 6; i++)
        {
            if (!myTile.hasNextTile(i)) continue;
            targets.push(myTile.getNextTile(i));
        }

        // Create miasma tile effect (identical to skeleton priest's miasma_skill)
        local p = {
            Type = "miasma",
            Tooltip = "瘴气在此弥漫，对任何活物都很危险",
            IsPositive = false,
            IsAppliedAtRoundStart = false,
            IsAppliedAtTurnEnd = true,
            IsAppliedOnMovement = false,
            IsAppliedOnEnter = false,
            IsByPlayer = false,
            Timeout = this.Time.getRound() + 3,
            Callback = this.Const.Tactical.Common.onApplyMiasma,
            function Applicable( _a )
            {
                return !_a.getFlags().has("undead");
            }
        };

        foreach (tile in targets)
        {
            if (tile.Properties.Effect != null && tile.Properties.Effect.Type == "miasma")
            {
                // Refresh existing miasma
                tile.Properties.Effect.Timeout = this.Time.getRound() + 3;
            }
            else
            {
                if (tile.Properties.Effect != null)
                {
                    this.Tactical.Entities.removeTileEffect(tile);
                }

                tile.Properties.Effect = clone p;
                local particles = [];

                for (local i = 0; i < this.Const.Tactical.MiasmaParticles.len(); i++)
                {
                    particles.push(this.Tactical.spawnParticleEffect(
                        true,
                        this.Const.Tactical.MiasmaParticles[i].Brushes,
                        tile,
                        this.Const.Tactical.MiasmaParticles[i].Delay,
                        this.Const.Tactical.MiasmaParticles[i].Quantity,
                        this.Const.Tactical.MiasmaParticles[i].LifeTimeQuantity,
                        this.Const.Tactical.MiasmaParticles[i].SpawnRate,
                        this.Const.Tactical.MiasmaParticles[i].Stages
                    ));
                }

                this.Tactical.Entities.addTileEffect(tile, tile.Properties.Effect, particles);
            }
        }

        // Event log
        if (!_actor.isHiddenToPlayer())
        {
            this.Tactical.EventLog.log(
                this.Const.UI.getColorizedEntityName(_actor) + " 释放出一团有毒的瘴气！"
            );
        }
    }
});
