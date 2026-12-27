// ============================================================
// Elemental Reforged — Event: Overcoming Fear of Fire
// A monk helps a brother with Pyrophobia overcome his fear.
// ============================================================

this.elem_fear_fire_removed_event <- this.inherit("scripts/events/event", {
    m = {
        Monk   = null,
        Phobic = null
    },

    function create()
    {
        this.m.ID      = "event.elem_fear_fire_removed";
        this.m.Title   = ::Elemental.L("By the Campfire...", "У костра...", "篝火旁……");
        this.m.Cooldown = 50.0 * this.World.getTime().SecondsPerDay;

        this.m.Screens.push({
            ID         = "A",
            Text       = ::Elemental.L(
                "[img]gfx/ui/events/event_58.png[/img]While the company rests by the fire, the monk %monk% takes aside brother %phobic%, who flinches every time the flames crackle or sparks fly.\n\nThe monk lays a hand on his shoulder and says calmly:\n\n%SPEECH_ON%Brother, why do you fear what the Creator Himself gave to man? Fire is not a curse. It is light in darkness, warmth in the frost...%SPEECH_OFF%\n\n%phobic% jerks his shoulder away and mutters:\n\n%SPEECH_ON%Easy for you to say. You never watched fire devour men alive and seen them writhe in it. You never heard them scream.%SPEECH_OFF%\n\nThe monk does not look away and continues, quiet but firm:\n\n%SPEECH_ON%I have seen screams and death. But I have also seen fire warm the wounded, forge the swords that protect us, cook the food that saves us from starvation. Fear makes you weak, brother. Faith and reason make you strong. Flame is not your enemy.%SPEECH_OFF%\n\n%phobic% stays silent for a long time, staring grimly into the fire. Finally he sighs heavily and gives a reluctant nod. For the first time in a long while, something like peace appears in his eyes.",
                "[img]gfx/ui/events/event_58.png[/img]佣兵团在篝火旁休息时，僧侣%monk%把弟兄%phobic%叫到一旁。每当火焰噼啪作响或火星飞溅，他都会惊慌地缩一下。\n\n僧侣把手放在他的肩上，平静地说道：\n\n%SPEECH_ON%弟兄，你为何害怕造物主亲自赐予人类的东西？火焰不是诅咒。它是黑暗中的光，是严寒中的暖意……%SPEECH_OFF%\n\n%phobic%猛地甩开他的手，嘟囔道：\n\n%SPEECH_ON%你当然说得轻巧。你没见过火焰活活吞噬人，也没见过他们在烈焰中痛苦挣扎。你没听过他们的惨叫。%SPEECH_OFF%\n\n僧侣没有移开目光，继续轻声而坚定地说道：\n\n%SPEECH_ON%我见过惨叫，也见过死亡。但我也见过火焰为伤者取暖，锻造守护我们的利剑，烹煮让我们免于饥饿的食物。恐惧会让你软弱，信仰与理性会让你坚强。火焰不是你的敌人。%SPEECH_OFF%\n\n%phobic%沉默了许久，阴沉地凝视着火堆。最后，他沉重地叹了口气，不情愿地点点头。许久未曾出现的平静，终于重新浮现在他的眼中。"),
            Image      = "",
            List       = [],
            Characters = [],
            Options    = [
                {
                    Text = ::Elemental.L(
                        "The monk seems to have found the right words.",
                        "Кажется, у монаха нашлись нужные слова.",
                        "僧侣似乎找到了恰当的话语。"),
                    function getResult( _event )
                    {
                        return 0;
                    }
                }
            ],
            function start( _event )
            {
                this.Characters.push(_event.m.Monk.getImagePath());
                this.Characters.push(_event.m.Phobic.getImagePath());

                _event.m.Phobic.getSkills().removeByID("trait.elem_fear_fire");

                this.List = [
                    {
                        id   = 10,
                        icon = "ui/perks/perk_551.png",
                        text = ::Elemental.L(
                            _event.m.Phobic.getName() + " has overcome Pyrophobia",
                            "У " + _event.m.Phobic.getName() + " снята фобия «Пирофобия»",
                            _event.m.Phobic.getName() + "克服了恐火症")
                    }
                ];
            }
        });
    }

    function onUpdateScore()
    {
        local brothers = this.World.getPlayerRoster().getAll();
        if (brothers.len() < 2) return;

        local candidates_monk   = [];
        local candidates_phobic = [];

        foreach (bro in brothers)
        {
            if (bro.getBackground().getID() == "background.monk")
                candidates_monk.push(bro);
            else if (bro.getSkills().hasSkill("trait.elem_fear_fire") && bro.getLevel() >= 2)
                candidates_phobic.push(bro);
        }

        if (candidates_monk.len() == 0 || candidates_phobic.len() == 0) return;

        this.m.Monk   = candidates_monk[this.Math.rand(0, candidates_monk.len() - 1)];
        this.m.Phobic = candidates_phobic[this.Math.rand(0, candidates_phobic.len() - 1)];
        this.m.Score  = candidates_phobic.len() * 8;
    }

    function onPrepare() {}

    function onPrepareVariables( _vars )
    {
        _vars.push(["monk",   this.m.Monk.getName()]);
        _vars.push(["phobic", this.m.Phobic.getName()]);
    }

    function onDetermineStartScreen() { return "A"; }

    function onClear()
    {
        this.m.Monk   = null;
        this.m.Phobic = null;
    }
});
