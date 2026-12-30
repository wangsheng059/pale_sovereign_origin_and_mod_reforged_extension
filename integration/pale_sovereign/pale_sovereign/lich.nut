local S = ::PaleSovereign;

// 1.7.7 尸妖王：放出时获得号令亡魂、冢王威压、换位；在场时导师每回合首次受击伤害 −20 并免疫爆头额外伤害与击退抓取
S.LichWardFlat <- 20;
S._LichLookLock <- false;

// Apply bespoke Barrow King sprites (brushes/pale_lich.brush) to the promoted Wight King entity.
S.applyLichLook <- function( _entity )
{
    if (_entity == null || ::MSU.isNull(_entity) || this._LichLookLock)
        return;
    if (!::doesBrushExist("pale_lich_body") || !::doesBrushExist("pale_lich_head"))
        return;

    this._LichLookLock = true;
    try
    {
        _entity.getFlags().set("PaleLichArt", true);
        local dirty = false;
        local white = ::createColor("#ffffff");

        if (_entity.hasSprite("body"))
        {
            local body = _entity.getSprite("body");
            if (this.setSpriteBrushIfChanged(body, "pale_lich_body"))
                dirty = true;
            body.Color = white;
            if (!body.Visible)
            {
                body.Visible = true;
                dirty = true;
            }
        }
        if (_entity.hasSprite("head"))
        {
            local head = _entity.getSprite("head");
            if (this.setSpriteBrushIfChanged(head, "pale_lich_head"))
                dirty = true;
            head.Color = white;
            if (!head.Visible)
            {
                head.Visible = true;
                dirty = true;
            }
        }

        local items = _entity.getItems();
        local bodyItem = items != null ? items.getItemAtSlot(::Const.ItemSlot.Body) : null;
        local headItem = items != null ? items.getItemAtSlot(::Const.ItemSlot.Head) : null;

        local injured = false;
        try { injured = _entity.getHitpointsPct() <= 0.5; } catch (eHp) {}
        foreach (injLayer in ["body_injury", "injury_body"])
        {
            if (!_entity.hasSprite(injLayer))
                continue;
            local sp = _entity.getSprite(injLayer);
            if (::doesBrushExist("pale_lich_body_injured"))
            {
                if (this.setSpriteBrushIfChanged(sp, "pale_lich_body_injured"))
                    dirty = true;
            }
            local wantVis = injured && bodyItem == null;
            if (sp.Visible != wantVis)
            {
                sp.Visible = wantVis;
                dirty = true;
            }
        }

        if (_entity.hasSprite("armor"))
        {
            local armorSp = _entity.getSprite("armor");
            if (bodyItem != null && ::doesBrushExist("pale_lich_armor"))
            {
                local bodyDamaged = false;
                try { bodyDamaged = bodyItem.getArmorMax() > 0 && (bodyItem.getArmor() * 1.0 / bodyItem.getArmorMax()) < 0.5; } catch (eA) {}
                local armorBrush = (bodyDamaged && ::doesBrushExist("pale_lich_armor_damaged")) ? "pale_lich_armor_damaged" : "pale_lich_armor";
                if (this.setSpriteBrushIfChanged(armorSp, armorBrush))
                    dirty = true;
                armorSp.Color = white;
                if (!armorSp.Visible)
                {
                    armorSp.Visible = true;
                    dirty = true;
                }
            }
            else if (armorSp.Visible)
            {
                armorSp.Visible = false;
                dirty = true;
            }
        }

        if (_entity.hasSprite("helmet"))
        {
            local helmSp = _entity.getSprite("helmet");
            if (headItem != null && ::doesBrushExist("pale_lich_helmet"))
            {
                local headDamaged = false;
                try { headDamaged = headItem.getArmorMax() > 0 && (headItem.getArmor() * 1.0 / headItem.getArmorMax()) < 0.5; } catch (eH) {}
                local helmBrush = (headDamaged && ::doesBrushExist("pale_lich_helmet_damaged")) ? "pale_lich_helmet_damaged" : "pale_lich_helmet";
                if (this.setSpriteBrushIfChanged(helmSp, helmBrush))
                    dirty = true;
                helmSp.Color = white;
                if (!helmSp.Visible)
                {
                    helmSp.Visible = true;
                    dirty = true;
                }
            }
            else if (helmSp.Visible)
            {
                helmSp.Visible = false;
                dirty = true;
            }
        }

        // Hide overlapping vanilla skeleton face / attachment / generic damage overlays.
        foreach (layer in ["face", "hair", "beard", "beard_top", "helmet_damage", "armor_upgrade_back", "armor_upgrade_front", "body_blood", "head_blood", "injury"])
        {
            if (!_entity.hasSprite(layer))
                continue;
            local sp = _entity.getSprite(layer);
            if (sp.Visible)
            {
                sp.Visible = false;
                dirty = true;
            }
        }

        if (items != null)
        {
            local app = items.getAppearance();
            if (app != null && ::doesBrushExist("pale_lich_body_dead"))
            {
                if ("Corpse" in app) app.Corpse = "pale_lich_body_dead";
                if ("CorpseArmor" in app) app.CorpseArmor = "";
                if ("CorpseArmorUpgrade" in app) app.CorpseArmorUpgrade = "";
                if ("CorpseArmorUpgradeFront" in app) app.CorpseArmorUpgradeFront = "";
                if ("CorpseArmorUpgradeBack" in app) app.CorpseArmorUpgradeBack = "";
                if ("HelmetCorpse" in app) app.HelmetCorpse = "";
            }
        }

        if (dirty)
            _entity.setDirty(true);
    }
    catch (e)
    {
        ::logError("Pale Sovereign: applyLichLook failed: " + e);
    }
    this._LichLookLock = false;
};

S.Mod.hook("scripts/entity/tactical/bgp_pet/bgp_pet_skeleton_medium", function(q)
{
    q.onAppearanceChanged = @(__original) function( _appearance, _setDirty = true )
    {
        __original(_appearance, _setDirty);
        if (this.getFlags().has("PaleLichArt"))
            S.applyLichLook(this);
    };

    q.onUpdateInjuryLayer = @(__original) function()
    {
        __original();
        if (this.getFlags().has("PaleLichArt"))
            S.applyLichLook(this);
    };

    q.onDeath = @(__original) function( _killer, _skill, _tile, _fatalityType )
    {
        if (!this.getFlags().has("PaleLichArt") || _tile == null || !::doesBrushExist("pale_lich_body_dead"))
            return __original(_killer, _skill, _tile, _fatalityType);

        ::BGP.NecroPet.releaseItem(this);

        local flip = ::Math.rand(0, 100) < 50;
        this.m.IsCorpseFlipped = flip;
        _tile.spawnDetail("pale_lich_body_dead", ::Const.Tactical.DetailFlag.Corpse, flip);

        if (_fatalityType == ::Const.FatalityType.Decapitated && ::doesBrushExist("pale_lich_head_dead"))
        {
            try
            {
                local pool=::doesBrushExist("fh_unit_skeleton_boss_head_dead_bloodpool") ? "fh_unit_skeleton_boss_head_dead_bloodpool" : "bust_head_dead_bloodpool";
                if (::doesBrushExist(pool)) ::Tactical.spawnHeadEffect(_tile, ["pale_lich_head_dead"], ::createVec(0, 0), 0.0, pool);
                else _tile.spawnDetail("pale_lich_head_dead", ::Const.Tactical.DetailFlag.Corpse, flip);
            }
            catch (e) {}
        }

        this.spawnTerrainDropdownEffect(_tile);

        local corpse = this.generateCorpse(_tile, _fatalityType, _killer);
        _tile.Properties.set("Corpse", corpse);
        ::Tactical.Entities.addCorpse(_tile);

        this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
    };
});

S.applyLichSkills <- function( _entity, _chief )
{
    S.applyLichLook(_entity);
    local skills = _entity.getSkills();
    if (!skills.hasSkill(this.tierTalentID("dead_command")))
    {
        local aura = ::new(this.SkillDir + this.TierTalents.dead_command.Script);
        aura.configure("dead_command");
        skills.add(aura);
    }
    if (!skills.hasSkill("effects.pale_barrow_dread"))
        skills.add(::new(this.SkillDir + "effects/pale_barrow_dread_effect"));
    if (!skills.hasSkill("actives.rotation"))
        skills.add(::new("scripts/skills/actives/rotation"));
    if (_chief != null && !::MSU.isNull(_chief))
    {
        local ward = _chief.getSkills().getSkillByID("effects.pale_lich_ward");
        if (ward == null)
        {
            ward = ::new(this.SkillDir + "effects/pale_lich_ward_effect");
            _chief.getSkills().add(ward);
        }
        ward.setLich(_entity);
    }
    skills.update();
    this.refreshDeadCommand();
};

// Only battlefield reanimations and origin companions receive the free elite perk.
S.EliteRaisedKinds <- {
    zombie_knight = true, rf_zombie_hero = true, rf_zombie_orc_warlord = true,
    skeleton_heavy = true, skeleton_heavy_polearm = true, rf_skeleton_heavy_elite = true,
    rf_skeleton_medium_elite = true, rf_skeleton_medium_elite_polearm = true,
    rf_skeleton_centurion = true, rf_skeleton_legatus = true,
    rr_skeleton_chief = true, rr_skeleton_executioner = true, rr_skeleton_skullwarrior = true,
    rf_draugr_hero = true, rf_draugr_huskarl = true,
    vampire = true, rf_vampire_lord = true, greater_flesh_golem = true
};

S.isEliteRaised <- function( _e )
{
    local name = null;
    try { name = _e.ClassName; } catch (e) { return false; }
    if (typeof name != "string")
        return false;
    foreach (prefix in ["bgp_undead_", "bgp_pet_"])
        if (name.find(prefix) == 0)
            return name.slice(prefix.len()) in this.EliteRaisedKinds;
    return false;
};

local oldMarkMinion = ::BGP.Necro.markMinion;
::BGP.Necro.markMinion = function( _user, _e )
{
    oldMarkMinion(_user, _e);
    try
    {
        if (_user != null && !::MSU.isNull(_user) && _user.isPlayerControlled() && !_e.getFlags().has("PaleSummoned") && S.isEliteRaised(_e)
            && !::BGP.Necro.isCapturedPet(_e))
        {
            S.grantVisage(_e, false);
            _e.getSkills().update();
        }
    }
    catch (e)
    {
        ::logError("Pale Sovereign: could not grant Terrifying Visage to a raised elite: " + e);
    }
};

// 1.6.33 我方阵营的亡灵：常驻亡灵、冠军、复活和召唤出的亡灵
S.isFriendlyUndead <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return false;
    local faction = _actor.getFaction();
    if (faction != ::Const.Faction.Player && faction != ::Const.Faction.PlayerAnimals)
        return false;
    return this.isPaleUndeadActor(_actor);
};

// 冢王威压标记的猎物：可以同时有多个，不挤掉导师标记的那一个
S.addPrey <- function( _target )
{
    if (this.Battle == null || _target == null || ::MSU.isNull(_target))
        return;
    local effect = _target.getSkills().getSkillByID("effects.pale_prey");
    if (effect == null)
    {
        effect = ::new(this.SkillDir + "effects/pale_prey_effect");
        _target.getSkills().add(effect);
    }
    effect.m.Turns = 2;
};
