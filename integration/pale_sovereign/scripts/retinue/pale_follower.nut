// Pale Sovereign exclusive retinue follower base class aligned with Pandora Followers pricing, prerequisites, and 6-level / 3-rank XP progression.
this.pale_follower <- ::inherit("scripts/retinue/ph_follower", {
    m = { PaleKey = "", IsUnlocked = true },

    function setup( _key )
    {
        this.ph_follower.create();
        this.m.PaleKey = _key;
        this.m.ID = "follower.pale_" + _key;
        local data = ::PaleSovereign.FollowerData[_key];
        this.m.Name = data.Name;
        this.m.Archetype = ::PandorasHobby.Follower.Archetype[data.Archetype];
        this.m.BaseCost = data.BaseCost;
        this.m.Cost = this.m.BaseCost;
        this.m.Age = ::PandorasHobby.Follower.Age.Young;
        this.m.Level = 1;
        this.m.LevelsSpent = 1;
        this.m.XP = 0;
        this.m.Skills = 4194304;
        this.m.Requirements = [{ Text = "亡灵主宰专属随从", IsSatisfied = false }];
    }

    function onEvaluate()
    {
        ::PaleSovereign.followerEvaluate(this);
    }

    function isVisible()
    {
        return ::PaleSovereign.isActive();
    }

    function getName()
    {
        return this.m.Name + "（" + this.m.Level + " / 6 级）";
    }

    function getImage()
    {
        return ::PaleSovereign.FollowerData[this.m.PaleKey].Image;
    }

    function getDescription()
    {
        return ::PaleSovereign.FollowerData[this.m.PaleKey].Description;
    }

    function getXPHintText()
    {
        return ::PaleSovereign.FollowerData[this.m.PaleKey].XPHint;
    }

    function isMaxLevel()
    {
        return this.m.Level >= 6;
    }

    function getXPForNextLevel()
    {
        // 5x Pandora base follower XP curve: 50, 75 (125 total -> R2), 100, 125, 150 (500 total -> R3).
        return (10 + (this.m.Level - 1) * 5) * 5;
    }

    function getPaleLevel()
    {
        return ::Math.max(1, ::Math.min(6, this.m.Level));
    }

    function getPaleRank()
    {
        if (this.m.Level >= 6 || (this.m.Skills & 16777216) != 0)
            return 3;
        if (this.m.Level >= 3 || (this.m.Skills & 8388608) != 0)
            return 2;
        return 1;
    }

    function syncRankFlags()
    {
        local rank = this.getPaleRank();
        local mask = 4194304;
        if (rank >= 2)
            mask = mask | 8388608;
        if (rank >= 3)
            mask = mask | 16777216;
        this.m.Skills = mask;
        this.m.Age = rank >= 3 ? ::PandorasHobby.Follower.Age.Old : (rank >= 2 ? ::PandorasHobby.Follower.Age.Adult : ::PandorasHobby.Follower.Age.Young);
        this.m.LevelsSpent = this.m.Level;
        this.setFlag("LVL", this.m.Level);
        this.setFlag("LVLSpent", this.m.LevelsSpent);
        this.setFlag("Age", this.m.Age);
        this.setFlag("Skills", this.m.Skills);
        this.m.XP = ::Math.floor(this.m.XP).tointeger();
        this.setFlag("XP", this.m.XP);
    }

    function updateBasicInfo( _flags )
    {
        foreach (suffix in ["XP", "LVL", "LVLSpent", "Age", "Skills"])
        {
            local k = this.getKeyName(suffix);
            if (_flags.has(k))
            {
                local raw = _flags.get(k);
                if (typeof raw == "float")
                    _flags.set(k, ::Math.floor(raw + 0.0001).tointeger());
            }
        }
        this.ph_follower.updateBasicInfo(_flags);
        // Smooth one-time migration from legacy 3-level pale_follower (Rank 1/2/3 -> Level 1/3/6).
        local migKey = this.getKeyName("MigratedV18");
        if (_flags.getAsInt(migKey) == 0)
        {
            if ((this.m.Skills & 16777216) != 0 && this.m.Level < 6)
            {
                this.m.Level = 6;
                this.m.XP = 0;
            }
            else if ((this.m.Skills & 8388608) != 0 && this.m.Level < 3)
            {
                this.m.Level = 3;
            }
            this.m.Age = this.m.Level >= 6 ? ::PandorasHobby.Follower.Age.Old
                : (this.m.Level >= 3 ? ::PandorasHobby.Follower.Age.Adult : ::PandorasHobby.Follower.Age.Young);
            this.m.LevelsSpent = this.m.Level;
            _flags.set(this.getKeyName("LVL"), this.m.Level);
            _flags.set(this.getKeyName("LVLSpent"), this.m.LevelsSpent);
            _flags.set(this.getKeyName("Age"), this.m.Age);
            _flags.set(this.getKeyName("XP"), this.m.XP);
            _flags.set(migKey, 1);
        }
        this.updateEffects();
    }

    function onUpdate()
    {
        ::PaleSovereign.followerAssets(this.m.PaleKey, this.getPaleLevel());
    }

    function getMovementSpeedMult()
    {
        return ::PaleSovereign.followerMovementMult(this.m.PaleKey);
    }

    function addPaleXP( _amount )
    {
        _amount = ::Math.floor(_amount).tointeger();
        if (_amount <= 0 || this.isMaxLevel())
            return;
        local oldLevel = this.m.Level;
        this.m.XP = ::Math.floor(this.m.XP).tointeger() + _amount;
        while (!this.isMaxLevel())
        {
            local needed = this.getXPForNextLevel();
            if (this.m.XP < needed)
                break;
            this.m.XP -= needed;
            ++this.m.Level;
        }
        if (this.isMaxLevel())
            this.m.XP = 0;
        this.syncRankFlags();
        if (this.m.Level != oldLevel)
        {
            ::World.Assets.resetToDefaults();
            if ("syncAllFollowerBuffs" in ::PaleSovereign)
                ::PaleSovereign.syncAllFollowerBuffs(false);
        }
        this.updateEffects();
    }

    function earnDailyXP()
    {
        if (!::PaleSovereign.isActive() || this.isMaxLevel())
            return;
        local gain = ::PaleSovereign.followerDailyXP(this.m.PaleKey);
        if (gain > 0)
            this.addPaleXP(gain);
    }

    function earnVictoryXP()
    {
        // Replaced by thematic XP triggers in PaleSovereign.followerVictory() / sites.nut.
    }

    function updateValueTrackers()
    {
        if (this.m.PaleKey == "gravekeeper")
        {
            try
            {
                this.setFlag("PaleLocsInit", 1);
                this.setFlag("PaleLocsTracked", ::World.Statistics.getFlags().getAsInt("LocationsDiscovered"));
            }
            catch (e) {}
        }
    }

    function onLocationDiscovered( _location )
    {
        if ("followerOnLocationDiscovered" in ::PaleSovereign)
            ::PaleSovereign.followerOnLocationDiscovered(this, _location);
    }

    function updateEffects()
    {
        local curLv = this.getPaleLevel();
        this.m.Effects = [];
        foreach (index, effect in ::PaleSovereign.FollowerData[this.m.PaleKey].Effects)
        {
            local req = index + 1;
            this.m.Effects.push((req <= curLv ? ("[" + req + " 级] ") : ("（" + req + " 级解锁）")) + effect);
        }
        this.m.TooltipEffects = clone this.m.Effects;
    }
});
