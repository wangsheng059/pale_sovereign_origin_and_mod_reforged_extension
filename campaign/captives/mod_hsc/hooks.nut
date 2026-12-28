local H = ::HumanSlaveCapture;
H.registerHooks <- function(mod)
{
    mod.hook("scripts/entity/tactical/human", function(q)
    {
        q.onDeath = @(__original) function(_killer, _skill, _tile, _fatalityType)
        {
            if (_fatalityType != ::Const.FatalityType.Unconscious)
            {
                try { H.onActorDeath(this, _killer); }
                catch (err) { ::logError("[HSC] Death registration: " + err); }
            }
            return __original(_killer, _skill, _tile, _fatalityType);
        };
    });
    mod.hook("scripts/states/tactical_state", function(q)
    {
        q.initMap = @(__original) function()
        {
            ::AC.Claims.reset();
            return __original();
        };
        // gatherLoot also runs when the player retreats. Use the engine result.
        q.gatherLoot = @(__original) function()
        {
            local result = __original();
            local p = this.m.StrategicProperties;
            local allow = !this.isScenarioMode() && (p == null || (!p.IsArenaMode && !p.IsLootingProhibited));
            H.onBattleEnded(allow && H.isVictory());
            return result;
        };
    });
};
