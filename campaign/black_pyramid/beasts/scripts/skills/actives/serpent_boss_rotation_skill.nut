// Serpent Boss Rotation — «Ловкость кобры».
//
// Наследуется от ВАНИЛЬНОГО scripts/skills/actives/rotation (как rf-скиллы
// наследуют line_breaker). Это критично: AI-behavior ai_defend_rotation
// распознаёт и использует скилл только если тот наследует ванильный rotation
// и имеет m.AIBehaviorID = Rotation (его проставляет hardened-хук в ванильном
// create). Прежняя версия наследовала базовый skill — поэтому ротация не
// срабатывала (змея не свапалась, хотя spit работал).
//
// Меняем только косметику (имя/иконка/звук) + ограничение «своп только между
// змеями» через onVerifyTarget.
this.serpent_boss_rotation_skill <- this.inherit("scripts/skills/actives/rotation", {
    m = {},

    function create()
    {
        this.rotation.create();  // вся ванильная механика rotation + AIBehaviorID

        this.m.ID          = "actives.serpent_boss_rotation";
        this.m.Name        = "蛇群换位";
        this.m.Description = "大蛇与友方大蛇互换位置，以占据更好的位置或逃离险境。";
        this.m.SoundOnUse  = [
            "sounds/enemies/dlc6/snake_idle_01.wav",
            "sounds/enemies/dlc6/snake_idle_02.wav",
            "sounds/enemies/dlc6/snake_idle_03.wav",
            "sounds/enemies/dlc6/snake_idle_04.wav"
        ];
        this.m.IsSerialized = false;  // пересоздаётся после save/load
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title",       text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() }
        ];
    }

    // Ограничиваем своп: только с другой ЖИВОЙ союзной ЗМЕЁЙ.
    function onVerifyTarget( _originTile, _targetTile )
    {
        if (!_targetTile.IsOccupiedByActor) return false;
        local target = _targetTile.getEntity();
        if (target == null) return false;
        if (!target.isAlliedWith(this.getContainer().getActor())) return false;
        if (target.getType() != this.Const.EntityType.Serpent) return false;
        return this.rotation.onVerifyTarget(_originTile, _targetTile);
    }
});
