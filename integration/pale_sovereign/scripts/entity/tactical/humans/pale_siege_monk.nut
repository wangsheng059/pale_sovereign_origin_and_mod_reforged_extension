this.pale_siege_monk <- ::inherit("scripts/entity/tactical/humans/standard_bearer", {
    m = {},

    function create()
    {
        this.standard_bearer.create();
        this.m.Name = "随军僧侣";
    }

    function onInit()
    {
        this.standard_bearer.onInit();
        this.addSprite("pale_reliquary").setBrush("pale_reliquary_monk");
    }

    function assignRandomEquipment()
    {
        // Vanilla faction_banner_01..10 and surcoat_01..10 brushes only exist for noble banners 1..10.
        // Clamp out-of-range banners (e.g. Southern City-State 12..14 in castle_siege) temporarily so the monk
        // always gets a valid banner cloth and surcoat without altering the host faction's actual banner.
        local fac = null;
        local origBanner = null;
        try
        {
            if (!::Tactical.State.isScenarioMode() && ("World" in ::getroottable()) && ::World != null
                && ("FactionManager" in ::World) && ::World.FactionManager != null)
            {
                fac = ::World.FactionManager.getFaction(this.getFaction());
                if (fac != null)
                    origBanner = fac.getBanner();
            }
        }
        catch (e)
        {
            fac = null;
            origBanner = null;
        }

        if (fac != null && (origBanner == null || origBanner < 1 || origBanner > 10))
        {
            local safeBanner = null;
            try
            {
                if (("PaleSovereign" in ::getroottable()) && ::PaleSovereign != null && ("resolveCrusaderAuxBanner" in ::PaleSovereign))
                    safeBanner = ::PaleSovereign.resolveCrusaderAuxBanner(false);
            }
            catch (e)
            {
                safeBanner = null;
            }
            if (safeBanner == null || safeBanner < 1 || safeBanner > 10)
                safeBanner = (origBanner != null && origBanner > 0) ? (((origBanner - 1) % 10) + 1) : 1;

            local savedRawBanner = null;
            local hasRawBanner = false;
            try { savedRawBanner = fac.m.Banner; hasRawBanner = true; } catch (e) {}
            if (hasRawBanner)
            {
                fac.m.Banner = safeBanner;
                try
                {
                    this.standard_bearer.assignRandomEquipment();
                }
                catch (e)
                {
                    fac.m.Banner = savedRawBanner;
                    throw e;
                }
                fac.m.Banner = savedRawBanner;
                return;
            }
        }

        this.standard_bearer.assignRandomEquipment();
    }
});
