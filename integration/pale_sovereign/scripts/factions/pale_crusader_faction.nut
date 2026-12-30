// Pale Crusaders faction: allied with Northern Noble Houses & Northern Settlements, hostile to all other factions.
this.pale_crusader_faction <- ::inherit("scripts/factions/faction", {
    m = {
        CanSpawnSettlement = true,
        LastSyncHour = -1,
        LastSyncFactions = -1,
        LastBannerHour = -1,
        LastSyncUnits = -1,
        LastSyncSites = -1
    },

    function create()
    {
        this.faction.create();
        this.m.Type = ::Const.FactionType.PaleCrusaders;
        this.m.Base = "world_base_pale_crusader";
        this.m.TacticalBase = "bust_base_pale_crusader";
        this.m.CombatMusic = ("PaleCrusaderTracks" in ::Const.Music) ? ::Const.Music.PaleCrusaderTracks : ::Const.Music.NobleTracks;
        this.m.PlayerRelation = 0.0;
        this.m.IsHidden = true;
        this.m.IsRelationDecaying = false;
        this.m.Banner = 91;
        this.m.BannerPrefix = "";
    }

    function getType()
    {
        // Use NobleHouse fallback during tavern rumor generation so vanilla rumor strings never fail on custom FactionType.
        if (("Reforged" in ::getroottable()) && ("__IsDuringGetRumor" in ::Reforged) && ::Reforged.__IsDuringGetRumor)
            return ::Const.FactionType.NobleHouse;
        return this.m.Type;
    }

    function getBanner()
    {
        if (("ActiveAuxBannerOverride" in ::PaleSovereign) && ::PaleSovereign.ActiveAuxBannerOverride != null)
            return ::PaleSovereign.ActiveAuxBannerOverride;
        return this.m.Banner;
    }

    function getBannerSmall()
    {
        return "banner_pale_crusader";
    }

    function getBannerString()
    {
        return "banner_pale_crusader";
    }

    function applyBannerAndSprites()
    {
        local bannerBrush = this.getBannerSmall();
        foreach (u in this.m.Units)
        {
            if (u == null || ::MSU.isNull(u))
                continue;
            try
            {
                local bs = u.getSprite("banner");
                if (bs != null && (!bs.HasBrush || bs.getBrush().Name != bannerBrush))
                    bs.setBrush(bannerBrush);
                local baseSpr = u.getSprite("base");
                if (baseSpr != null && (!baseSpr.HasBrush || baseSpr.getBrush().Name != this.m.Base))
                    baseSpr.setBrush(this.m.Base);
            }
            catch (e) {}
        }
        foreach (s in this.getSettlements())
        {
            if (s == null || ::MSU.isNull(s))
                continue;
            try { if (s.getBanner() != bannerBrush) s.setBanner(bannerBrush); } catch (e2) {}
        }
    }

    function onUpdate()
    {
        if (!::PaleSovereign.isCrusadersEnabled())
            return;
        local tm = ::World.getTime();
        local hour = tm.Days * 24 + tm.Hours;
        local fCount = ::World.FactionManager.m.Factions.len();
        if (this.m.LastSyncHour != hour || this.m.LastSyncFactions != fCount)
        {
            ::PaleSovereign.syncCrusaderAlliances(this);
            this.m.LastSyncHour = hour;
            this.m.LastSyncFactions = fCount;
        }
        this.faction.onUpdate();
        local uCount = this.m.Units.len(), sCount = this.m.Settlements.len();
        if (this.m.LastBannerHour != hour || this.m.LastSyncUnits != uCount || this.m.LastSyncSites != sCount)
        {
            this.applyBannerAndSprites();
            this.m.LastBannerHour = hour;
            this.m.LastSyncUnits = uCount;
            this.m.LastSyncSites = sCount;
        }
    }

    // Explicitly declare 6th parameter _minibossify = 0 for Reforged hookTree compatibility.
    function spawnEntity( _tile, _name, _uniqueName, _template, _resources, _minibossify = 0 )
    {
        local stage = ::PaleSovereign.crusaderStage();
        local bonusChamp = _minibossify;
        if (stage == 1)
            bonusChamp += 15;
        else if (stage >= 2)
            bonusChamp += 8;

        local party = ::World.spawnEntity("scripts/entity/world/party", _tile.Coords);
        party.setFaction(this.getID());
        if (_uniqueName)
            _name = this.getUniqueName(_name);
        party.setName(_name);
        party.setDescription("奉圣廷敕令巡弋北境、清剿亡者与异端的净世圣教军精锐。");
        party.setFootprintType(::Const.World.FootprintsType.Nobles);

        local figure = "figure_pale_crusader_01";
        if (_template != null)
        {
            local t = ::Const.World.Common.assignTroops(party, _template, _resources, bonusChamp);
            if (t != null && ("Body" in t) && t.Body != null && t.Body != "")
                figure = t.Body;
        }
        if (_resources >= 440)
            figure = "figure_pale_crusader_03";
        else if (_resources >= 300)
            figure = "figure_pale_crusader_02";

        // Ensure any Witch Hunter Champion troop entry displays champion status on the world map.
        ::PaleSovereign.promoteWitchHunterChampsInTroops(party);

        party.getSprite("base").setBrush(this.m.Base);
        party.getSprite("body").setBrush(figure);
        party.getSprite("banner").setBrush(this.getBannerSmall());
        party.updateStrength();

        this.addUnit(party);
        return party;
    }

    function onSerialize( _out )
    {
        this.faction.onSerialize(_out);
        _out.writeBool(this.m.CanSpawnSettlement);
    }

    function onDeserialize( _in )
    {
        this.faction.onDeserialize(_in);
        try { this.m.CanSpawnSettlement = _in.readBool(); } catch (e) { this.m.CanSpawnSettlement = true; }
        // Re-assert enum ID and action deck against mod-order shifts across sessions.
        this.m.Type = ::Const.FactionType.PaleCrusaders;
        this.m.Base = "world_base_pale_crusader";
        this.m.TacticalBase = "bust_base_pale_crusader";
        this.m.Banner = 91;
        this.m.BannerPrefix = "";
        this.m.LastSyncHour = -1;
        this.m.LastSyncFactions = -1;
        this.m.LastBannerHour = -1;
        this.m.LastSyncUnits = -1;
        this.m.LastSyncSites = -1;
        this.addTrait(::Const.FactionTrait.PaleCrusaders);
        try { ::PaleSovereign.syncCrusaderAlliances(this); } catch (e2) {}
    }
});
