this.pale_fh_weapon_effect <- ::inherit("scripts/skills/skill", {
    m = { Kind = "" },
    function create()
    {
        this.m.ID = "effects.pale_fh_weapon";
        this.m.Name = "传奇兵器";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsHidden = true;
        this.m.IsSerialized = false;
    }
    function onUpdate( p )
    {
        if (this.m.Kind == "bat_staff") p.IsAffectedByNight = false;
    }
    function matches( skill )
    {
        if (skill == null || ::MSU.isNull(skill) || !skill.isAttack()) return false;
        local item = skill.getItem();
        return item != null && !::MSU.isNull(item) && item.getID() == "weapon.pale_fh_" + this.m.Kind;
    }
    function onAnySkillUsed( skill, target, p )
    {
        if (!this.matches(skill) || target == null || ::MSU.isNull(target)) return;
        local a = this.getContainer().getActor(), s = ::PaleSovereign, m = s.Mounts;
        local air = s.Flight.isAirborne(target);
        switch (this.m.Kind)
        {
            case "thorn_halberd":
                if (s.soulPoisoned(target)) p.MeleeSkill += 8;
                break;
            case "tide_crossbow":
                if (air) p.RangedSkill += 10;
                break;
            case "heraldic_greatsword":
                if (m.isMounted(target)) p.DamageTotalMult *= 1.15;
                if (!m.isMounted(a) && skill.getID() == "actives.pale_slay_mount") p.MeleeSkill += 10;
                break;
            case "royal_wing_lance":
                local c = m.Battle == null ? null : m.Battle.Charge;
                if (c != null && c.Phase == "weapon" && c.ChargeMode != "ground" && c.Rider.getID() == a.getID()) p.DamageTotalMult *= 1.15;
                break;
            case "gilded_scimitar":
                if (s.soulPoisoned(target) || target.getSkills().hasSkill("effects.bleeding")) p.DamageTotalMult *= 1.15;
                if (a.isPlacedOnMap() && (a.getTile().Type == ::Const.Tactical.TerrainType.Sand || a.getTile().Type == ::Const.Tactical.TerrainType.RoughGround)) p.MeleeSkill += 5;
                break;
            case "sun_bow":
                if (air) p.RangedSkill += 10;
                if (target.getSkills().hasSkill("effects.pale_eagle_marked")) p.DamageTotalMult *= 1.10;
                break;
        }
    }
    function onTargetHit( skill, target, part, hp, armor )
    {
        if (!this.matches(skill) || target == null || ::MSU.isNull(target)) return;
        local a = this.getContainer().getActor(), s = ::PaleSovereign;
        if (this.m.Kind == "royal_wing_lance")
        {
            local m = s.Mounts, c = m.Battle == null ? null : m.Battle.Charge;
            if (c != null && c.Phase == "weapon" && c.Rider.getID() == a.getID() && !("WingLancePaid" in c))
            {
                c.WingLancePaid <- true;
                m.addMountFatigue(a,-5);
            }
        }
        if (hp <= 0 || target.isAlliedWith(a) || !target.isAlive() || target.isDying()) return;
        if (this.m.Kind == "thorn_halberd") s.giveSpiderPoison(target,false);
        if (this.m.Kind == "sun_bow" && a.m.FH_LastMark != ::Time.getRound())
        {
            a.m.FH_LastMark = ::Time.getRound();
            local e = target.getSkills().getSkillByID("effects.pale_eagle_marked");
            if (e == null)
            {
                e = ::new("scripts/skills/effects/pale_eagle_marked_effect");
                e.m.FH_BowTurns = 1;
                target.getSkills().add(e);
            }
            else e.m.FH_BowTurns = 1;
            target.setDirty(true);
        }
    }
    function onTargetKilled( target, skill )
    {
        if (this.m.Kind != "gilded_scimitar" || !this.matches(skill)) return;
        local a = this.getContainer().getActor();
        if (a.m.FH_LastScimitar != ::Time.getRound() && ::BGP.wasEnemyKill(a, target))
        {
            a.m.FH_LastScimitar = ::Time.getRound();
            a.setFatigue(::Math.max(0, a.getFatigue() - 8));
            a.setDirty(true);
        }
    }
});
