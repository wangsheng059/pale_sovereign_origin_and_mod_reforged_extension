// Spawns Pale Crusader roaming patrol and crusade armies across Stages 0, 1, and 2.
this.pale_crusader_send_patrol_action <- ::inherit("scripts/factions/faction_action", {
    m = {},

    function create()
    {
        this.m.ID = "pale_crusader_send_patrol_action";
        this.m.Cooldown = 2.0 * ::World.getTime().SecondsPerDay;
        this.m.IsSettlementsRequired = true;
        this.faction_action.create();
    }

    function onUpdate( _faction )
    {
        if (!::PaleSovereign.isCrusadersEnabled())
            return;
        local caps = ::PaleSovereign.crusaderPartyCaps();
        if (_faction.getUnits().len() >= caps.MaxUnits)
            return;
        if (!::PaleSovereign.isCrusaderPatrolCooldownReady())
            return;
        if (_faction.getSettlements().len() == 0)
            return;
        this.m.Score = 15;
    }

    function onClear()
    {
    }

    function onExecute( _faction )
    {
        local settlements = [];
        foreach (s in _faction.getSettlements())
        {
            if (s != null && !::MSU.isNull(s) && s.isAlive())
                settlements.push(s);
        }
        if (settlements.len() == 0)
            return;

        local origin = settlements[::Math.rand(0, settlements.len() - 1)];
        local stage = ::PaleSovereign.crusaderStage();
        local mult = this.getScaledDifficultyMult() * ::PaleSovereign.crusaderIntensityMult();
        local lateMult = ::PaleSovereign.crusaderLateGameResourceMult();
        local res = 180.0;
        local tmpl = ::Const.World.Spawn.PaleCrusaderPatrol;
        local pName = "圣教军巡逻队";

        if (stage == 0)
        {
            res = ::Math.minf(260.0 * lateMult, ::Math.maxf(150.0 * lateMult, 210.0 * 0.85 * mult * lateMult));
            tmpl = ::Const.World.Spawn.PaleCrusaderPatrol;
            pName = "圣教军巡查队";
        }
        else if (stage == 1)
        {
            res = ::Math.minf(550.0 * lateMult, ::Math.maxf(320.0 * lateMult, 340.0 * 1.30 * mult * lateMult));
            tmpl = ::Math.rand(1, 100) <= 65 ? ::Const.World.Spawn.PaleCrusaderCrusade : ::Const.World.Spawn.PaleCrusaderPatrol;
            pName = tmpl == ::Const.World.Spawn.PaleCrusaderCrusade ? "圣教围剿大军" : "圣教精锐巡逻队";
        }
        else
        {
            res = ::Math.minf(480.0 * lateMult, ::Math.maxf(300.0 * lateMult, 320.0 * 1.15 * mult * lateMult));
            tmpl = ::Math.rand(1, 100) <= 55 ? ::Const.World.Spawn.PaleCrusaderCrusade : ::Const.World.Spawn.PaleCrusaderPatrol;
            pName = "圣廷复仇残部";
        }

        local bonusMiniboss = stage == 1 ? 15 : (stage == 2 ? 8 : 0);
        local roundedRes = ::Math.round(res);
        local party = _faction.spawnEntity(origin.getTile(), pName, false, tmpl, roundedRes, bonusMiniboss);
        if (party == null)
            return;

        ::PaleSovereign.enforceCrusaderPatrolAuxRatio(party, roundedRes);
        party.setDescription("奉圣廷敕令巡弋荒野的净世圣教军联合讨伐队，随军编入北方贵族与南方城邦正规协军。");
        party.m.IsAttackableByAI = true;
        party.setMovementSpeed(96.0);

        // Assign patrol waypoints across Northern settlements and Crusader camps.
        local c = party.getController();
        local waypoints = ::PaleSovereign.pickCrusaderPatrolTiles(origin.getTile(), 3);
        foreach (wt in waypoints)
        {
            local move = ::new("scripts/ai/world/orders/roam_order");
            move.setPivot(origin);
            move.setMinRange(4);
            move.setMaxRange(18);
            move.setTime(90.0);
            c.addOrder(move);
            local wait = ::new("scripts/ai/world/orders/wait_order");
            wait.setTime(12.0);
            c.addOrder(wait);
        }
        local retMove = ::new("scripts/ai/world/orders/move_order");
        retMove.setDestination(origin.getTile());
        c.addOrder(retMove);
        c.addOrder(::new("scripts/ai/world/orders/despawn_order"));

        local cdDays = ::PaleSovereign.crusaderPatrolSpawnCooldownDays();
        ::PaleSovereign.setCrusaderPatrolCooldown(cdDays);
        this.m.Cooldown = cdDays * ::World.getTime().SecondsPerDay;
    }
});
