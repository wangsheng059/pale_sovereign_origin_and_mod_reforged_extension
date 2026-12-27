// ============================================================
// Elemental Reforged — Event: A Barbarian's Tale
// A barbarian helps a brother with Cryophobia overcome his fear.
// ============================================================

this.elem_fear_ice_removed_event <- this.inherit("scripts/events/event", {
    m = {
        Barbarian = null,
        Phobic    = null
    },

    function create()
    {
        this.m.ID      = "event.elem_fear_ice_removed";
        this.m.Title   = ::Elemental.L("A Cold Morning...", "Холодное утро...", "寒冷的清晨……");
        this.m.Cooldown = 50.0 * this.World.getTime().SecondsPerDay;

        this.m.Screens.push({
            ID         = "A",
            Text       = ::Elemental.L(
                "[img]gfx/ui/events/event_43.png[/img]On the morning after a cold night, the barbarian %barbarian% sits by the fire with one of the men — %phobic%, who shivers badly and wraps himself in several blankets.\n\nThe barbarian shoves his shoulder and growls:\n\n%SPEECH_ON%Oi, you. You afraid of the cold, eh? Ha! Listen. Once on a hunt in the Fanged Mountains I got separated from my tribe...%SPEECH_OFF%\n\n%phobic% immediately snaps back, wrapping tighter in the blankets:\n\n%SPEECH_ON%Easy for you to say, northerner! You were born in the snow. I'm a normal man, not a bear in human skin. This cold cuts me to the bone!%SPEECH_OFF%\n\nThe barbarian lets out a loud laugh and continues, ignoring the protest:\n\n%SPEECH_ON%Cursed Fanged Mountains... A blizzard so thick you couldn't see a thing. I had no food, no fire, not even a knife — I dropped it in the snow and never found it. For three days I dug pits in the snow with my bare hands to sleep in. I ate raw meat from a hare I caught and strangled with my own hands. I drank melted snow. And every evening I thought — this is it, this is the end. But each morning I rose and moved on. The cold nearly killed me. But that's when I learned what I'm made of.%SPEECH_OFF%\n\nThe barbarian grins and adds:\n\n%SPEECH_ON%You're no worse than me. Just stop shivering and start living.%SPEECH_OFF%\n\n%phobic% stares at his hands for a minute. Then shyly sheds one of the blankets.\n\n%SPEECH_ON%Fine... I'll try. But if I die — I'll curse you from the grave, barbarian! So I'm no worse than you, eh?%SPEECH_OFF%",
                "[img]gfx/ui/events/event_43.png[/img]寒夜过后的清晨，野蛮人%barbarian%正坐在篝火旁，陪着一名战士%phobic%。后者冻得直打哆嗦，身上裹了好几条毯子。\n\n野蛮人推了推他的肩膀，粗声说道：\n\n%SPEECH_ON%喂，你！怕冷吗？哈！听着，有一次我在獠牙山脉打猎时和部族走散了……%SPEECH_OFF%\n\n%phobic%立刻顶了回去，把毯子裹得更紧：\n\n%SPEECH_ON%你当然说得轻巧，北方佬！你生在雪地里。我是个正常人，可不是披着人皮的熊。这寒气都钻进骨头里了！%SPEECH_OFF%\n\n野蛮人放声大笑，不理会他的抗议，继续说道：\n\n%SPEECH_ON%该死的獠牙山脉……暴风雪大得伸手不见五指。我没有食物，没有火，甚至连刀都没有——刀掉进雪里，再也没找回来。整整三天，我徒手在雪里挖坑睡觉。我吃了只被我抓住并亲手掐死的野兔的生肉，喝融化的雪水。每天晚上我都觉得自己完了，活不过去了。可每个清晨，我还是爬起来继续赶路。寒冷差点要了我的命，但也正是在那时，我才明白自己是什么样的人。%SPEECH_OFF%\n\n野蛮人咧嘴一笑，又补充道：\n\n%SPEECH_ON%你不比我差。别再发抖了，振作起来，好好活着。%SPEECH_OFF%\n\n%phobic%盯着自己的双手看了一会儿，随后怯生生地脱下了一条毯子。\n\n%SPEECH_ON%好吧……我试试。但要是我死了，我就从坟墓里诅咒你，野蛮人！你说我不比你差，对吧？%SPEECH_OFF%"),
            Image      = "",
            List       = [],
            Characters = [],
            Options    = [
                {
                    Text = ::Elemental.L(
                        "Barbarians have their own way of persuading.",
                        "Варвары умеют убеждать по-своему.",
                        "野蛮人自有一套说服人的办法。"),
                    function getResult( _event )
                    {
                        return 0;
                    }
                }
            ],
            function start( _event )
            {
                this.Characters.push(_event.m.Barbarian.getImagePath());
                this.Characters.push(_event.m.Phobic.getImagePath());

                _event.m.Phobic.getSkills().removeByID("trait.elem_fear_ice");

                this.List = [
                    {
                        id   = 10,
                        icon = "ui/perks/perk_552.png",
                        text = ::Elemental.L(
                            _event.m.Phobic.getName() + " has overcome Cryophobia",
                            "У " + _event.m.Phobic.getName() + " снята фобия «Криофобия»",
                            _event.m.Phobic.getName() + "克服了恐寒症")
                    }
                ];
            }
        });
    }

    function onUpdateScore()
    {
        local brothers = this.World.getPlayerRoster().getAll();
        if (brothers.len() < 2) return;

        local candidates_barbarian = [];
        local candidates_phobic    = [];

        foreach (bro in brothers)
        {
            if (bro.getBackground().getID() == "background.barbarian"
                || bro.getBackground().getID() == "background.slave_barbarian")
                candidates_barbarian.push(bro);
            else if (bro.getSkills().hasSkill("trait.elem_fear_ice") && bro.getLevel() >= 2)
                candidates_phobic.push(bro);
        }

        if (candidates_barbarian.len() == 0 || candidates_phobic.len() == 0) return;

        this.m.Barbarian = candidates_barbarian[this.Math.rand(0, candidates_barbarian.len() - 1)];
        this.m.Phobic    = candidates_phobic[this.Math.rand(0, candidates_phobic.len() - 1)];
        this.m.Score     = candidates_phobic.len() * 8;
    }

    function onPrepare() {}

    function onPrepareVariables( _vars )
    {
        _vars.push(["barbarian", this.m.Barbarian.getName()]);
        _vars.push(["phobic",    this.m.Phobic.getName()]);
    }

    function onDetermineStartScreen() { return "A"; }

    function onClear()
    {
        this.m.Barbarian = null;
        this.m.Phobic    = null;
    }
});
