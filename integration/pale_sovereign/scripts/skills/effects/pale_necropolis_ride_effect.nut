// Necropolis Knight Tier-3 exclusive passive: Sand-Tomb Halberd Edge (沙冢戟锋).
// - With Polearm or Spear: +15% damage against Cavalry and Large Monsters (explicit whitelist; Direwolves excluded).
// - Against Poisoned targets: +5% MeleeSkill hit chance and +10% melee damage.
this.pale_necropolis_ride_effect <- ::inherit("scripts/skills/effects/pale_tier_passive", {
    m = {},

    function configure( _key )
    {
        this.pale_tier_passive.configure(_key);
        this.m.Icon = "skills/pale_necropolis_ride_status.png";
        this.m.IconDisabled = "skills/pale_necropolis_ride_status.png";
    }

    function isLargeMonster( _target )
    {
        if (_target == null || ::MSU.isNull(_target))
            return false;
        local ET = ::Const.EntityType;
        local t = -1;
        try { t = _target.getType(); } catch (e) { t = -1; }
        local sc = "";
        try { sc = ::IO.scriptFilenameByHash(_target.ClassNameHash); } catch (e) { sc = ""; }
        if (typeof sc != "string")
            sc = "";

        // Explicitly exclude Direwolves (incl. Frenzied & Black Pyramid Champion), Hyenas, Spiders, Mummies, Schrat saplings.
        if (("Direwolf" in ET && t == ET.Direwolf)
            || ("Hyena" in ET && t == ET.Hyena)
            || ("Spider" in ET && t == ET.Spider)
            || ("SchratSmall" in ET && t == ET.SchratSmall)
            || sc.find("direwolf") != null
            || sc.find("hyena") != null
            || sc.find("spider") != null
            || sc.find("schrat_small") != null
            || sc.find("mummy") != null)
            return false;

        // 1. Unhold (all variants, incl. armored / bog / frost / undead)
        foreach (k in ["Unhold", "UnholdFrost", "UnholdBog", "BarbarianUnhold", "BarbarianUnholdFrost"])
            if (k in ET && t == ET[k])
                return true;
        if (sc.find("unhold") != null)
            return true;

        // 2. Lindwurm (head & tail, incl. Black Pyramid / companion)
        foreach (k in ["Lindwurm", "LindwurmTail"])
            if (k in ET && t == ET[k])
                return true;
        if (sc.find("lindwurm") != null || sc.find("companions_noodle") != null)
            return true;

        // 3. Adult Schrat (saplings already excluded above)
        if (("Schrat" in ET && t == ET.Schrat) || sc.find("schrat") != null)
            return true;

        // 4. Serpent (living / undead / Black Pyramid / companion)
        if (("Serpent" in ET && t == ET.Serpent) || sc.find("serpent") != null || sc.find("companions_snake") != null)
            return true;

        // 5. Tier-3 Ghoul only (exclude T1 & T2)
        if (("Ghoul" in ET && t == ET.Ghoul) || sc.find("ghoul") != null)
        {
            if (sc.find("ghoul_high") != null)
                return true;
            local sz = 0;
            try { sz = _target.getSize(); }
            catch (e)
            {
                try { sz = _target.m.Size; } catch (e2) { sz = 0; }
            }
            return sz >= 3;
        }

        // 6. Greater Flesh Golem (exclude Lesser Flesh Golem)
        if (("GreaterFleshGolem" in ET && t == ET.GreaterFleshGolem) || sc.find("greater_flesh_golem") != null)
            return true;

        // 7. Kraken (body & tentacles)
        foreach (k in ["Kraken", "KrakenTentacle"])
            if (k in ET && t == ET[k])
                return true;
        if (sc.find("kraken") != null)
            return true;

        return false;
    }

    function isTargetPoisoned( _target )
    {
        if (_target == null || ::MSU.isNull(_target))
            return false;
        local skills = _target.getSkills();
        if (skills == null)
            return false;
        foreach (id in [
            "effects.poison",
            "effects.spider_poison",
            "effects.goblin_poison",
            "effects.pale_corpse_poison",
            "effects.bgp_undead_poison",
            "effects.pale_mount_serpent_venom_status"
        ])
        {
            if (skills.hasSkill(id))
                return true;
        }
        return false;
    }

    function onAnySkillUsed( _skill, _target, _properties )
    {
        if (_skill == null || !_skill.isAttack() || _target == null || ::MSU.isNull(_target))
            return;
        local c = this.getContainer();
        if (c == null || ::MSU.isNull(c))
            return;
        local actor = c.getActor();
        if (actor == null || ::MSU.isNull(actor) || _target.isAlliedWith(actor))
            return;

        local item = _skill.getItem();
        if ((item == null || ::MSU.isNull(item)) && _skill.m.IsWeaponSkill)
            item = actor.getMainhandItem();
        if (item != null && !::MSU.isNull(item) && ::MSU.isKindOf(item, "weapon")
            && (item.isWeaponType(::Const.Items.WeaponType.Polearm) || item.isWeaponType(::Const.Items.WeaponType.Spear)))
        {
            local isCav = ("Mounts" in ::PaleSovereign) && ::PaleSovereign.Mounts.isCavalry(_target);
            if (isCav || this.isLargeMonster(_target))
                _properties.DamageTotalMult *= 1.15;
        }

        if (!_skill.isRanged() && this.isTargetPoisoned(_target))
        {
            _properties.MeleeSkill += 5;
            _properties.DamageTotalMult *= 1.10;
        }
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/regular_damage.png", text = "持长柄或长矛武器攻击骑兵或大型怪物时伤害 +15%（不含恐狼）" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/melee_skill.png", text = "近战攻击中毒目标时命中 +5%、伤害 +10%" });
        return ret;
    }
});
