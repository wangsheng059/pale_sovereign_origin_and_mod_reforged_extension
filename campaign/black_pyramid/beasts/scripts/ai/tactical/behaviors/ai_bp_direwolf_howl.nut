// ================================================================
// ai_bp_direwolf_howl — AI Behavior для рыка вожака.
// Self-targeted способность (как ai_rf_hold_steady в Reforged).
// onEvaluate даёт высокий счёт, когда рядом есть союзники с просевшей
// моралью или враги; onExecute использует скилл.
// ================================================================
this.ai_bp_direwolf_howl <- this.inherit("scripts/ai/tactical/behavior", {
    m = {
        PossibleSkills = ["actives.direwolf_warcry"],
        Skill = null
    },

    function create()
    {
        this.m.ID = this.Const.AI.Behavior.ID.BP_DirewolfHowl;
        this.m.Order = this.Const.AI.Behavior.Order.BP_DirewolfHowl;
        this.behavior.create();
    }

    function onEvaluate( _entity )
    {
        this.m.Skill = null;
        local score = this.getProperties().BehaviorMult[this.m.ID];

        if (_entity.getActionPoints() < this.Const.Movement.AutoEndTurnBelowAP)
            return this.Const.AI.Behavior.Score.Zero;

        if (_entity.getMoraleState() == this.Const.MoraleState.Fleeing)
            return this.Const.AI.Behavior.Score.Zero;

        this.m.Skill = this.selectSkill(this.m.PossibleSkills);
        if (this.m.Skill == null)
            return this.Const.AI.Behavior.Score.Zero;

        score = score * this.getFatigueScoreMult(this.m.Skill);

        // Считаем союзников с просевшей моралью и врагов поблизости.
        local myTile = _entity.getTile();
        local needFactor = 0;

        foreach (e in this.Tactical.Entities.getInstancesOfFaction(_entity.getFaction()))
        {
            if (e.getID() == _entity.getID()) continue;
            if (!e.isAlive() || e.isDying()) continue;
            if (e.getTile().getDistanceTo(myTile) > 5) continue;
            if (e.getMoraleState() <= this.Const.MoraleState.Wavering)
                needFactor += 2;
        }

        // Враги рядом — рык как «боевой клич» перед схваткой
        local enemiesNear = 0;
        for (local i = 0; i < 6; i++)
        {
            if (!myTile.hasNextTile(i)) continue;
            local nt = myTile.getNextTile(i);
            if (!nt.IsOccupiedByActor) continue;
            local e = nt.getEntity();
            if (e != null && e.isAlive() && !e.isAlliedWith(_entity))
                enemiesNear++;
        }
        if (enemiesNear > 0) needFactor += 1;

        if (needFactor <= 0)
            return this.Const.AI.Behavior.Score.Zero;

        return this.Const.AI.Behavior.Score.BP_DirewolfHowl * score * needFactor;
    }

    function onExecute( _entity )
    {
        if (this.m.IsFirstExecuted)
        {
            this.getAgent().adjustCameraToTarget(_entity.getTile());
            this.m.IsFirstExecuted = false;
            return false;
        }

        this.m.Skill.use(_entity.getTile());

        if (!_entity.isHiddenToPlayer())
        {
            this.getAgent().declareAction();
            this.getAgent().declareEvaluationDelay(1000);
        }

        this.m.Skill = null;
        return true;
    }
});
