// Spectral Knight Tier-3 exclusive passive: Spectral Ride & Phase Charge (魂骑贯阵).
// Preserves ghost movement (2 AP all terrain, 3 elevation levels), knockback/grab immunity,
// and root/net immunity on any undead mount; caps mount damage share at 30%.
// On durability hitting 0, cancels normal dismount (no Daze, no AP clear, interrupts active charge,
// no wreck decal) and dissipates to mist; re-condenses once per battle at 30% temporary durability
// on the 3rd own turn start via M.attach(..., { Rider = "spectral", Temporary = true }).
// Also manages granting/hiding the paired Spectral Phase Charge skill (actives.pale_spectral_charge).
this.pale_spectral_ride_effect <- ::inherit("scripts/skills/effects/pale_tier_passive", {
    m = {
        Dissipated = false,
        DissipateTurnsWaited = 0,
        Recondensed = false,
        OrigMount = null,
        OrigVariant = 0,
        OrigSpectralVariant = 0,
        OrigDurMax = 0,
        OrigArmor = "",
        OrigArmorVal = 0,
        SavedChargeRound = null,
        SavedWheelUntil = null
    },

    function configure( _key )
    {
        this.pale_tier_passive.configure(_key);
        this.m.Icon = "skills/pale_spectral_ride_status.png";
        this.m.IconDisabled = "skills/pale_spectral_ride_status.png";
    }

    function getOwner()
    {
        local container = this.getContainer();
        if (container == null || ::MSU.isNull(container))
            return null;
        local actor = container.getActor();
        if (actor == null || ::MSU.isNull(actor))
            return null;
        return actor instanceof ::WeakTableRef ? actor.get() : actor;
    }

    function applyGhostMovement( _actor )
    {
        if (_actor == null)
            return;
        _actor.m.ActionPointCosts = ::Const.SameMovementAPCost;
        _actor.m.MaxTraversibleLevels = 3;
    }

    function ensureSpectralChargeSkill( _actor )
    {
        if (_actor == null)
            return;
        local M = ::PaleSovereign.Mounts;
        local state = M.getState(_actor);
        local skills = _actor.getSkills();
        if (state != null && state.Riding && state.Family.Charge != null)
        {
            if (!skills.hasSkill("actives.pale_spectral_charge"))
            {
                local sk = ::new("scripts/skills/actives/pale_mounted_charge");
                try
                {
                    sk.configureSpectralPhase();
                }
                catch (e)
                {
                    ::logError("[PaleSovereign] configureSpectralPhase failed: " + e);
                }
                skills.add(sk);
            }
        }
    }

    function snapshotMount( _state )
    {
        if (_state == null || _state.Record == null)
            return;
        if (!_state.Temporary)
        {
            this.m.OrigMount = _state.Record.Mount;
            this.m.OrigVariant = ("Variant" in _state.Record) ? _state.Record.Variant : 0;
            this.m.OrigSpectralVariant = ("SpectralVariant" in _state.Record) ? _state.Record.SpectralVariant : 0;
            this.m.OrigDurMax = _state.Record.DurMax;
            this.m.OrigArmor = _state.Record.Armor;
            this.m.OrigArmorVal = _state.Record.ArmorVal;
        }
        this.m.SavedChargeRound = _state.ChargeRound;
        this.m.SavedWheelUntil = _state.WheelUntil;
    }

    function onCombatStarted()
    {
        this.m.Dissipated = false;
        this.m.DissipateTurnsWaited = 0;
        this.m.Recondensed = false;
        this.m.OrigMount = null;
        this.m.OrigVariant = 0;
        this.m.OrigSpectralVariant = 0;
        this.m.OrigDurMax = 0;
        this.m.OrigArmor = "";
        this.m.OrigArmorVal = 0;
        this.m.SavedChargeRound = null;
        this.m.SavedWheelUntil = null;

        local actor = this.getOwner();
        if (actor == null)
            return;
        local M = ::PaleSovereign.Mounts;
        local state = M.getState(actor);
        if (state != null && state.Riding)
        {
            state.Rider = "spectral";
            this.snapshotMount(state);
            this.ensureSpectralChargeSkill(actor);
        }
        this.applyGhostMovement(actor);
    }

    function onCombatFinished()
    {
        this.m.Dissipated = false;
        this.m.DissipateTurnsWaited = 0;
        this.m.Recondensed = false;
        this.m.OrigMount = null;
        local actor = this.getOwner();
        if (actor != null)
        {
            actor.getSkills().removeByID("actives.pale_spectral_charge");
            this.applyGhostMovement(actor);
        }
    }

    function onRemoved()
    {
        local actor = this.getOwner();
        if (actor != null)
            actor.getSkills().removeByID("actives.pale_spectral_charge");
    }

    // Invoked by mounts_content.nut listener on M.on("rider.dismounting", ...).
    // Cancels physical dismount so the mount dissipates to mist without Daze or AP loss.
    function handleDismounting( _context )
    {
        local actor = _context.Actor;
        local state = _context.State;
        if (actor == null || state == null)
            return false;

        _context.Cancel = true;
        this.snapshotMount(state);

        local M = ::PaleSovereign.Mounts;
        local mountName = state.Mount.Name;
        state.Riding = false;
        state.Dismounted = true;
        state.DismountReason = "spectral_dissipated";
        state.PendingDismount = null;

        // Interrupt any ongoing charge cleanly without leaving the container busy.
        if (M.Battle != null && M.Battle.Charge != null && ::MSU.isEqual(M.Battle.Charge.Rider, actor))
            M.endCharge(M.Battle.Charge);

        this.applyGhostMovement(actor);
        if ("Content" in M && "syncFamilySkills" in M.Content)
            M.Content.syncFamilySkills(actor, null);

        if (!this.m.Recondensed && !state.Temporary && this.m.OrigMount != null)
        {
            this.m.Dissipated = true;
            this.m.DissipateTurnsWaited = 0;
        }
        else
        {
            this.m.Dissipated = false;
        }

        try { ::Sound.play("sounds/enemies/ghost_death_01.wav", ::Const.Sound.Volume.Skill, actor.getPos()); } catch (e) {}
        if (::Tactical.isActive() && !actor.isHiddenToPlayer())
        {
            local suffix = this.m.Dissipated ? "（将在第 3 个己方回合开始时以 30% 临时耐久重新凝聚）" : "（本场不再重新凝聚）";
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 的" + mountName + "化作寒雾消散" + suffix);
        }

        actor.getSkills().update();
        actor.setDirty(true);
        M.refreshRiders();
        return true;
    }

    function recondenseMount( _actor )
    {
        if (_actor == null || !_actor.isAlive() || _actor.isDying() || this.m.OrigMount == null)
            return false;
        local M = ::PaleSovereign.Mounts;
        if (!(this.m.OrigMount in M.Mounts))
            return false;

        local durMax = ::Math.max(1, this.m.OrigDurMax);
        local tempDur = ::Math.max(1, M.floor(durMax * 0.30).tointeger());
        local tempRec = M.newRecord(this.m.OrigMount, {
            Dur = tempDur,
            DurMax = durMax,
            Variant = this.m.OrigVariant,
            SpectralVariant = this.m.OrigSpectralVariant,
            Armor = this.m.OrigArmor,
            ArmorVal = this.m.OrigArmorVal,
            Temporary = true,
            FactoryGiven = true,
            Source = "spectral_recondense"
        });

        local newState = M.attach(_actor, tempRec, { Rider = "spectral", Temporary = true });
        if (newState == null)
            return false;

        // Preserve cooldowns and wheel bonus across dissipation/re-condensation.
        newState.ChargeRound = this.m.SavedChargeRound;
        newState.WheelUntil = this.m.SavedWheelUntil;
        newState.Turn = M.newTurnState();
        newState.Turn.StartTile = _actor.isPlacedOnMap() ? _actor.getTile() : null;

        this.m.Recondensed = true;
        this.m.Dissipated = false;
        this.applyGhostMovement(_actor);
        this.ensureSpectralChargeSkill(_actor);

        if (::Tactical.isActive() && !_actor.isHiddenToPlayer())
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_actor) + " 周身寒雾重新凝成" + newState.Mount.Name + "（临时耐久 " + tempDur + " / " + durMax + "）");

        _actor.getSkills().update();
        _actor.setDirty(true);
        M.refreshRiders();
        return true;
    }

    function onTurnStart()
    {
        local actor = this.getOwner();
        if (actor == null)
            return;
        this.applyGhostMovement(actor);
        if (!::Tactical.isActive())
            return;

        local M = ::PaleSovereign.Mounts;
        if (this.m.Dissipated && !this.m.Recondensed && !M.isMounted(actor))
        {
            this.m.DissipateTurnsWaited += 1;
            if (this.m.DissipateTurnsWaited >= 3)
                this.recondenseMount(actor);
        }
    }

    function onUpdate( _properties )
    {
        _properties.IsImmuneToKnockBackAndGrab = true;
        _properties.IsImmuneToRoot = true;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        if (!::Tactical.isActive())
            return ret;
        local actor = this.getOwner();
        local M = ::PaleSovereign.Mounts;
        if (this.m.Dissipated && !this.m.Recondensed)
        {
            local left = ::Math.max(1, 3 - this.m.DissipateTurnsWaited);
            ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = "灵马已化雾消散，" + left + " 回合后以 30% 临时耐久重凝" });
        }
        else if (this.m.Recondensed && actor != null && M.isMounted(actor))
        {
            ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = "当前为临时凝聚灵马，战后按原耐久结算" });
        }
        else if (this.m.Recondensed)
        {
            ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = "本场重凝已用尽，余下战斗保持步战" });
        }
        return ret;
    }
});
