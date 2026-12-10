this.pale_ambition <- ::inherit("scripts/ambitions/ambition", {
    m = { Goal = "" },

    function setup( _key )
    {
        this.ambition.create();
        local goal = ::PaleSovereign.AmbitionData[_key];
        this.m.Goal = _key;
        this.m.ID = "ambition.ps_" + _key;
        this.m.UIText = goal.Name;
        this.m.ButtonText = goal.Task;
        this.m.TooltipText = goal.Task;
        this.m.TaskTooltip = goal.Task;
        this.m.RewardTooltip = goal.Reward;
        this.m.SuccessText = goal.Story;
        if ("SuccessIllustration" in goal)
            this.m.SuccessText = "[img]" + goal.SuccessIllustration + "[/img]" + this.m.SuccessText;
        this.m.SuccessButtonText = "让亡者记住此刻。";
        this.m.IsShowingMood = false;
        this.m.ButtonIcon = goal.Icon;
    }

    function getAbandonText()
    {
        return ::PaleSovereign.AmbitionData[this.m.Goal].Abandon;
    }

    function getRenownOnSuccess()
    {
        return ::PaleSovereign.AmbitionData[this.m.Goal].Renown;
    }

    function onStart()
    {
        if (this.m.Goal == "night_walker")
            ::PaleSovereign.set("NightGoalStart", ::PaleSovereign.get("NightWins"));
        else if (this.m.Goal == "castle_taken")
            ::PaleSovereign.set("CastleGoalStart", ::PaleSovereign.get("CastleConquests"));
        else if (this.m.Goal == "avenge_sanctum" && ("ensureCrusadersInitialized" in ::PaleSovereign))
        {
            local fac = ::PaleSovereign.ensureCrusadersInitialized(false);
            local hq = ::PaleSovereign.ensureCrusaderHQ(fac);
            if (hq != null)
            {
                hq.setDiscovered(true);
                try { ::World.uncoverFogOfWar(hq.getTile().Pos, 450.0); } catch (e) {}
            }
        }
    }

    function onUpdateScore()
    {
        this.m.Score = ::PaleSovereign.ambitionScore(this.m.Goal);
    }

    function onCheckSuccess()
    {
        return ::PaleSovereign.ambitionComplete(this.m.Goal);
    }

    function onReward()
    {
        ::PaleSovereign.rewardAmbition(this, this.m.Goal);
    }
});
