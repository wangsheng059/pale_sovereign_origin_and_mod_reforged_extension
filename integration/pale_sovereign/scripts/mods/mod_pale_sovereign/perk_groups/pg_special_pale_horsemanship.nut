// Horsemanship special perk group (pg.special.pale_horsemanship).
// Uses integer 10,000-basis-point rolling (1..10000) so half-rate promotion rolls
// such as 7.5% (750/10000) and 12.5% (1250/10000) never degenerate due to 1..100 integer truncation.
this.pg_special_pale_horsemanship <- ::inherit(::DynamicPerks.Class.SpecialPerkGroup, {
    m = {},

    function create()
    {
        this.special_perk_group.create();
        local perk = ::PaleSovereign.Mounts.Perk;
        this.m.ID = ::PaleSovereign.Mounts.PerkGroupID;
        this.m.Name = "骑术";
        this.m.Icon = "ui/perks/pale_pg_horsemanship.png";
        this.m.Chance = 1;
        this.m.Tree = [[], [perk.Combat], [perk.Archery], [perk.Trample], [perk.Wheel], [perk.Hooves], []];
    }

    function unwrapActor( _actor )
    {
        if (_actor == null || ::MSU.isNull(_actor))
            return null;
        return _actor instanceof ::WeakTableRef ? _actor.get() : _actor;
    }

    function hasOwnedHorsemanship( _actor )
    {
        if (_actor == null)
            return false;
        local flags = _actor.getFlags();
        if (flags.has("PaleHorsemanshipOwned") || flags.has("PaleHorsemanshipTaught") || flags.has("PaleHorsemanshipForced"))
            return true;
        local skills = _actor.getSkills();
        foreach (key, perkID in ::PaleSovereign.Mounts.Perk)
            if (skills.hasSkill(perkID))
                return true;
        return false;
    }

    function calculateChance( _perkTree )
    {
        local M = ::PaleSovereign.Mounts;
        local actor = this.unwrapActor(_perkTree != null ? _perkTree.getActor() : null);
        if (actor == null)
            return 0.0;

        // Always retain if already owned, taught, or forced (even across perk-tree rebuilds or when rolls are paused).
        if (this.hasOwnedHorsemanship(actor))
            return 100.0;

        local flags = actor.getFlags();
        // Promotion performs its own single 10,000-based half-rate roll before tree.build(),
        // so native SpecialPerkGroup.roll must not double-roll during promotion rebuilds.
        if (flags.has("PaleHorsemanshipSuppressRoll"))
            return 0.0;

        if (!M.NaturalPerkRolls)
            return 0.0;

        // If MSU toggle disables horsemanship rolls, respect it while keeping already-owned groups above.
        if ("Content" in M && "arePerkRollsEnabled" in M.Content && !M.Content.arePerkRollsEnabled())
            return 0.0;

        local chance = M.getPerkChance(actor) * 1.0;
        if (chance < 0.0)
            return 100.0;

        local selfMult = this.getSelfMultiplier(_perkTree);
        if (selfMult < 0)
            return 100.0;
        chance *= selfMult;

        local myID = this.getID();
        foreach (skill in actor.getSkills().m.Skills)
        {
            if (skill.isGarbage())
                continue;
            local mult = skill.getPerkGroupMultiplier(myID, _perkTree);
            if (mult == null)
                continue;
            if (mult < 0)
                return 100.0;
            chance *= mult;
        }

        foreach (perkGroupID in _perkTree.getPerkGroups())
        {
            local pg = ::DynamicPerks.PerkGroups.findById(perkGroupID);
            if (pg == null)
                continue;
            local mult = pg.getPerkGroupMultiplier(myID, _perkTree);
            if (mult == null)
                continue;
            if (mult < 0)
                return 100.0;
            chance *= mult;
        }

        if (chance < 0.0)
            return 0.0;
        if (chance > 100.0)
            return 100.0;
        return chance;
    }

    // Override DynamicPerks 1..100 integer roll with exact 1..10000 basis-point roll.
    function roll( _perkTree )
    {
        local actor = this.unwrapActor(_perkTree != null ? _perkTree.getActor() : null);
        local chance = this.calculateChance(_perkTree);
        local bps = ::Math.floor(chance * 100.0 + 0.5).tointeger();
        local won = false;
        if (bps >= 10000)
            won = true;
        else if (bps > 0)
            won = ::Math.rand(1, 10000) <= bps;

        if (actor != null)
        {
            local flags = actor.getFlags();
            if (!flags.has("PaleHorsemanshipSuppressRoll") && ::PaleSovereign.Mounts.NaturalPerkRolls)
                flags.set("PaleHorsemanshipRolled", true);
            if (won)
                flags.set("PaleHorsemanshipOwned", true);
        }
        return won;
    }
});
