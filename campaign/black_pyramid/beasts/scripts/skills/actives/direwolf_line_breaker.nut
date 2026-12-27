// Прорыв стаи — волк-вожак таранит врага и занимает его место.
//
// Наследуется от ванильного scripts/skills/actives/line_breaker (тот сам
// наследует scripts/skills/skill). Вся механика прорыва — knockback, follow,
// onVerifyTarget, findTileToKnockBackTo — берётся из ванильного класса без
// изменений. Мы меняем только косметику (имя/описание/звук волчий).
//
// ВАЖНО: ванильный AI-behavior ai_line_breaker ищет скиллы по списку
// PossibleSkills (по умолчанию ["actives.line_breaker"]). Наш ID отличается,
// поэтому в агенте мы ПУШИМ "actives.direwolf_line_breaker" в этот список
// (как Reforged пушит свои rf_line_breaker). Тогда behavior видит наш скилл.
this.direwolf_line_breaker <- this.inherit("scripts/skills/actives/line_breaker", {
    m = {},

    function create()
    {
        this.line_breaker.create();  // вся ванильная механика line_breaker

        this.m.ID          = "actives.direwolf_line_breaker";
        this.m.Name        = "破阵冲撞";
        this.m.Description = "头狼猛撞向敌人，将其甩到一旁并占据其位置，冲垮阵线。";
        this.m.SoundOnUse  = [
            "sounds/enemies/wolf_idle_00.wav",
            "sounds/enemies/wolf_idle_01.wav",
            "sounds/enemies/wolf_idle_02.wav",
            "sounds/enemies/wolf_idle_03.wav"
        ];
        this.m.IsSerialized = false;  // пересоздаётся после save/load

        // Снижаем стоимость относительно ванильной (AP 4->3, усталость 30->15),
        // чтобы вожак успевал ещё и кусать после прорыва.
        this.m.ActionPointCost = 3;
        this.m.FatigueCost     = 15;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title",       text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() }
        ];
    }
});
