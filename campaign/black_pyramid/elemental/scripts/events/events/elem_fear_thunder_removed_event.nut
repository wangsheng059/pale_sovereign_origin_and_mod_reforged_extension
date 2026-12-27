// ============================================================
// Elemental Reforged — Event: Explaining the Thunder
// An anatomist helps a brother with Keraunophobia overcome his fear.
// ============================================================

this.elem_fear_thunder_removed_event <- this.inherit("scripts/events/event", {
    m = {
        Anatomist = null,
        Phobic    = null
    },

    function create()
    {
        this.m.ID      = "event.elem_fear_thunder_removed";
        this.m.Title   = ::Elemental.L("After the Storm...", "После грозы...", "风暴过后……");
        this.m.Cooldown = 50.0 * this.World.getTime().SecondsPerDay;

        this.m.Screens.push({
            ID         = "A",
            Text       = ::Elemental.L(
                "[img]gfx/ui/events/event_51.png[/img]In the evening after a storm, while the last rumbles still grumble over the hills, the anatomist %anatomist% notices %phobic% hiding under a wagon at every crash of thunder.\n\nThe scholar walks over, sits down next to him, and begins in his usual dull tone:\n\n%SPEECH_ON%Listen, %phobic%. What you call 'the wrath of the heavens' is merely nature. Lightning is a discharge between clouds, when they rub against each other like two pieces of amber. Thunder is merely the sound that...%SPEECH_OFF%\n\n%phobic% cuts him off irritably, not crawling out from under the wagon:\n\n%SPEECH_ON%Nature, you say? Tell that to those the gods struck down! Say it to those whom lightning turned to charcoal! I saw it strike a tree ten paces away — all that was left of the man was smoke and a chunk of burned meat. Leave me alone!%SPEECH_OFF%\n\nThe anatomist is unmoved. He continues calmly:\n\n%SPEECH_ON%I have dissected men killed by lightning myself. Inside — the same meat, bones, and blood as anyone else. No trace of divine wrath. No gods, no curses. Just water, air, and electricity. Fear is born of ignorance. Now you know.%SPEECH_OFF%\n\n%phobic% sits in silence for a while, then slowly crawls out from under the wagon. When thunder rolls again, he still flinches, but much less. Gritting his teeth, he mutters:\n\n%SPEECH_ON%Damn you... maybe it really is just noise.%SPEECH_OFF%",
                "[img]gfx/ui/events/event_51.png[/img]暴风雨后的傍晚，山丘上仍回荡着最后几声雷鸣。解剖学家%anatomist%发现，每当雷声炸响，%phobic%就会躲到马车底下。\n\n学者走过去，在他身旁坐下，用一贯枯燥的语气说道：\n\n%SPEECH_ON%听着，%phobic%。你所谓的“上天震怒”，不过是自然现象。闪电是云层之间的放电，就像两块琥珀相互摩擦。雷声不过是那种……%SPEECH_OFF%\n\n%phobic%仍躲在车底，恼火地打断了他：\n\n%SPEECH_ON%自然现象？那你去跟被诸神惩罚的人说啊！去跟那些被闪电烧成焦炭的人说！我亲眼见过闪电击中十步外的一棵树，那个男人只剩下一缕烟和一块焦肉。别来烦我！%SPEECH_OFF%\n\n解剖学家不为所动，平静地继续说道：\n\n%SPEECH_ON%我亲自解剖过被闪电击毙的人。他们体内的血肉、骨骼和其他人没有区别。没有任何神罚的痕迹，没有诸神，也没有诅咒。只有水、空气和电。恐惧源于无知。现在你明白了。%SPEECH_OFF%\n\n%phobic%沉默了一会儿，才慢慢从马车底下爬出来。雷声再次响起时，他仍然缩了一下，但已经镇定了许多。他咬着牙嘟囔道：\n\n%SPEECH_ON%见鬼……也许那真的只是声音。%SPEECH_OFF%"),
            Image      = "",
            List       = [],
            Characters = [],
            Options    = [
                {
                    Text = ::Elemental.L(
                        "It seems science is stronger than superstition.",
                        "Похоже, наука сильнее суеверий.",
                        "看来科学胜过了迷信。"),
                    function getResult( _event )
                    {
                        return 0;
                    }
                }
            ],
            function start( _event )
            {
                this.Characters.push(_event.m.Anatomist.getImagePath());
                this.Characters.push(_event.m.Phobic.getImagePath());

                _event.m.Phobic.getSkills().removeByID("trait.elem_fear_thunder");

                this.List = [
                    {
                        id   = 10,
                        icon = "ui/perks/perk_550.png",
                        text = ::Elemental.L(
                            _event.m.Phobic.getName() + " has overcome Keraunophobia",
                            "У " + _event.m.Phobic.getName() + " снята фобия «Кераунофобия»",
                            _event.m.Phobic.getName() + "克服了恐雷症")
                    }
                ];
            }
        });
    }

    function onUpdateScore()
    {
        local brothers = this.World.getPlayerRoster().getAll();
        if (brothers.len() < 2) return;

        local candidates_anatomist = [];
        local candidates_phobic    = [];

        foreach (bro in brothers)
        {
            if (bro.getBackground().getID() == "background.anatomist")
                candidates_anatomist.push(bro);
            else if (bro.getSkills().hasSkill("trait.elem_fear_thunder") && bro.getLevel() >= 2)
                candidates_phobic.push(bro);
        }

        if (candidates_anatomist.len() == 0 || candidates_phobic.len() == 0) return;

        this.m.Anatomist = candidates_anatomist[this.Math.rand(0, candidates_anatomist.len() - 1)];
        this.m.Phobic    = candidates_phobic[this.Math.rand(0, candidates_phobic.len() - 1)];
        this.m.Score     = candidates_phobic.len() * 8;
    }

    function onPrepare() {}

    function onPrepareVariables( _vars )
    {
        _vars.push(["anatomist", this.m.Anatomist.getName()]);
        _vars.push(["phobic",    this.m.Phobic.getName()]);
    }

    function onDetermineStartScreen() { return "A"; }

    function onClear()
    {
        this.m.Anatomist = null;
        this.m.Phobic    = null;
    }
});
