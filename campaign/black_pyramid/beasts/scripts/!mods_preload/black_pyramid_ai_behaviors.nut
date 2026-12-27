// ================================================================
// black_pyramid_ai_behaviors
//
// Регистрирует кастомные AI-Behavior ID для боссов-зверей, чтобы их
// активные способности использовались НАСТОЯЩЕЙ AI-системой поведений
// (как rf_ancestral_summons у драугр-шамана в Reforged).
//
// Использует Modern Hooks register/require/queue (тот же надёжный паттерн,
// что и mod_elemental_reforged в этом же моде), чтобы гарантированно
// выполниться ПОСЛЕ инициализации MSU — иначе ::MSU.AI не существует.
// ================================================================
::BP_AIBehaviors <- {
    ID = "black_pyramid_ai_behaviors",
    Version = "1.0.0",
    Name = "黑色金字塔 - AI行为"
};

::BP_AIBehaviors.HooksMod <- ::Hooks.register(
    ::BP_AIBehaviors.ID, ::BP_AIBehaviors.Version, ::BP_AIBehaviors.Name
);
::BP_AIBehaviors.HooksMod.require(
    "mod_modern_hooks >= 0.4.10",
    "mod_msu >= 1.7.2"
);

::BP_AIBehaviors.HooksMod.queue([">mod_msu"], function()
{
    // Сигнатура addBehavior(_id, _langKey, _order, _score) — как в Reforged
    // config/ai.nut. Создаёт ::Const.AI.Behavior.ID.<_id>, .Order.<_id>, .Score.<_id>.
    // Базируемся на ванильном RaiseUndead (призыв/utility).
    if (!("BP_SpiderSpawn" in ::Const.AI.Behavior.ID))
    {
        ::MSU.AI.addBehavior("BP_SpiderSpawn", "BP.SpiderSpawn",
            ::Const.AI.Behavior.Order.RaiseUndead, ::Const.AI.Behavior.Score.RaiseUndead);
    }

    if (!("BP_DirewolfHowl" in ::Const.AI.Behavior.ID))
    {
        ::MSU.AI.addBehavior("BP_DirewolfHowl", "BP.DirewolfHowl",
            ::Const.AI.Behavior.Order.RaiseUndead, ::Const.AI.Behavior.Score.RaiseUndead);
    }

    if (!("BP_GhoulDevour" in ::Const.AI.Behavior.ID))
    {
        ::MSU.AI.addBehavior("BP_GhoulDevour", "BP.GhoulDevour",
            ::Const.AI.Behavior.Order.RaiseUndead, ::Const.AI.Behavior.Score.RaiseUndead);
    }

    if (!("BP_DirewolfEscape" in ::Const.AI.Behavior.ID))
    {
        // Прорыв из окружения. Order как у LineBreaker (атака-перемещение).
        ::MSU.AI.addBehavior("BP_DirewolfEscape", "BP.DirewolfEscape",
            ::Const.AI.Behavior.Order.LineBreaker, ::Const.AI.Behavior.Score.LineBreaker);
    }

    ::logInfo("black_pyramid | AI behaviors registered: BP_SpiderSpawn, BP_DirewolfHowl, BP_GhoulDevour, BP_DirewolfEscape");
});
