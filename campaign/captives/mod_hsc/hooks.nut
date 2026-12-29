local H = ::HumanSlaveCapture;
H.registerHooks <- function(mod)
{
    mod.hook("scripts/skills/skill_container",function(q)
    {
        q.onCombatStarted = @(__original) function()
        {
            local a=this.getActor();
            if (a!=null && !::MSU.isNull(a) && !a.isPlayerControlled() && ::isKindOf(a,"human") && ::Tactical.isActive()) H.recordOrigin(a);
            return __original();
        };
    });
    mod.hook("scripts/entity/tactical/human", function(q)
    {
        q.onDamageReceived = @(__original) function(_attacker,_skill,_hitInfo)
        {
            local f=this.getFlags(), old=this.getSkills().hasSkill("injury.brain_damage");
            if (!old) H.recordHurt(this,_attacker,_skill,_hitInfo);
            return __original(_attacker,_skill,_hitInfo);
        };
        q.onDeath = @(__original) function(_killer, _skill, _tile, _fatalityType)
        {
            if (H.Trial.Active && this.getFlags().has("HSC_PitVictim") && _killer!=null && !::MSU.isNull(_killer) &&
                _killer.isAlliedWithPlayer() && "FrontKills" in H.Trial) ++H.Trial.FrontKills;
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
