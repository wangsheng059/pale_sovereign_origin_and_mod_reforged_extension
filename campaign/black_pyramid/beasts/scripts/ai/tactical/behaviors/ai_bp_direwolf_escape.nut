// ================================================================
// ai_bp_direwolf_escape — прорыв ИЗ ОКРУЖЕНИЯ.
//
// Ванильный ai_line_breaker прорывается только ради достижения ценной цели
// за врагом. В окружении цель иная — вырваться на свободную клетку, и за ней
// нет «вкусной» цели, поэтому ванильный behavior прорыв не выбирает (в логе:
// 17 детектов окружения, лишь 2 прорыва).
//
// Этот behavior закрывает пробел: когда вожака окружают 4+ врага И есть враг,
// за которым свободная клетка (куда его можно откинуть и занять место) —
// напрямую бьём line_breaker по этому врагу. Явный onExecute, не полагается
// на ванильный скоринг.
// ================================================================
this.ai_bp_direwolf_escape <- this.inherit("scripts/ai/tactical/behavior", {
    m = {
        PossibleSkills = ["actives.direwolf_line_breaker"],
        Skill = null,
        TargetTile = null
    },

    function create()
    {
        this.m.ID = this.Const.AI.Behavior.ID.BP_DirewolfEscape;
        this.m.Order = this.Const.AI.Behavior.Order.BP_DirewolfEscape;
        this.behavior.create();
    }

    function onEvaluate( _entity )
    {
        this.m.Skill = null;
        this.m.TargetTile = null;

        if (_entity.getActionPoints() < this.Const.Movement.AutoEndTurnBelowAP)
            return this.Const.AI.Behavior.Score.Zero;

        // Считаем врагов вплотную.
        local myTile = _entity.getTile();
        if (myTile == null) return this.Const.AI.Behavior.Score.Zero;

        local adjacentEnemies = 0;
        for (local i = 0; i < 6; i++)
        {
            if (!myTile.hasNextTile(i)) continue;
            local nt = myTile.getNextTile(i);
            if (!nt.IsOccupiedByActor) continue;
            local e = nt.getEntity();
            if (e == null || !e.isAlive() || e.isDying()) continue;
            if (!e.isAlliedWith(_entity)) adjacentEnemies++;
        }

        // Только если окружён (4+ врага вплотную).
        if (adjacentEnemies < 4)
            return this.Const.AI.Behavior.Score.Zero;

        this.m.Skill = this.selectSkill(this.m.PossibleSkills);
        if (this.m.Skill == null)
            return this.Const.AI.Behavior.Score.Zero;

        // Ищем врага, за которым есть свободная клетка (куда откинуть и встать).
        // findTileToKnockBackTo вернёт != null, если прорыв физически возможен.
        for (local i = 0; i < 6; i++)
        {
            if (!myTile.hasNextTile(i)) continue;
            local nt = myTile.getNextTile(i);
            if (!nt.IsOccupiedByActor) continue;
            local e = nt.getEntity();
            if (e == null || !e.isAlive() || e.isDying()) continue;
            if (e.isAlliedWith(_entity)) continue;
            // Цель должна быть не-rooted и поддаваться откиданию.
            if (e.getCurrentProperties().IsRooted) continue;
            if (e.getCurrentProperties().IsImmuneToKnockBackAndGrab) continue;
            // Есть ли куда откинуть этого врага?
            if (this.m.Skill.findTileToKnockBackTo(myTile, nt) != null)
            {
                this.m.TargetTile = nt;
                break;
            }
        }

        if (this.m.TargetTile == null)
            return this.Const.AI.Behavior.Score.Zero;

        this.logInfo("black_pyramid | ai_bp_direwolf_escape: surrounded, breaking out!");

        // Очень высокий приоритет — побег из окружения важнее укуса.
        return this.Const.AI.Behavior.Score.BP_DirewolfEscape * 5.0;
    }

    function onExecute( _entity )
    {
        if (this.m.IsFirstExecuted)
        {
            this.getAgent().adjustCameraToTarget(_entity.getTile());
            this.m.IsFirstExecuted = false;
            return false;
        }

        if (this.m.TargetTile != null)
            this.m.Skill.use(this.m.TargetTile);

        if (!_entity.isHiddenToPlayer())
        {
            this.getAgent().declareAction();
            this.getAgent().declareEvaluationDelay(1000);
        }

        this.m.Skill = null;
        this.m.TargetTile = null;
        return true;
    }
});
