// ---------------------------------------------------------------------------
//  特质
// ---------------------------------------------------------------------------
::HumanSlaveCapture.isTraitExcluded <- function( _bg, _bro, _id )
{
	if (_bg != null)
	{
		try
		{
			if (_bg.isExcluded(_id)) return true;
		}
		catch (e)
		{
		}
	}

	try
	{
		local traits = _bro.getSkills().getSkillsByFunction(@( _s ) ::isKindOf(_s, "character_trait"));

		foreach (t in traits)
		{
			try
			{
				if (t.isExcluded(_id)) return true;
			}
			catch (e)
			{
			}
		}
	}
	catch (e)
	{
	}

	return false;
};

::HumanSlaveCapture.addRandomTraits <- function( _bro, _count )
{
	if (_bro == null || _count <= 0) return;

	local bg = null;

	try { bg = _bro.getBackground(); } catch (e) { bg = null; }

	local pool = [];

	try
	{
		foreach (traitEntry in ::Const.CharacterTraits)
		{
			if (traitEntry == null || traitEntry.len() < 2) continue;

			local id = traitEntry[0];
			local script = traitEntry[1];

			if (id == null || script == null || script == "") continue;

			// 玩家主角特质之类的东西不要随机给
			if (id == "trait.player") continue;
			if (id.find("player_character") != null) continue;

			if (_bro.getSkills().hasSkill(id)) continue;
			if (this.isTraitExcluded(bg, _bro, id)) continue;

			pool.push([id, script]);
		}
	}
	catch (e)
	{
		this.logError("Could not build the trait pool: " + e);
		return;
	}

	for (local i = 0; i < _count; i++)
	{
		if (pool.len() == 0) break;

		local idx = ::Math.rand(0, pool.len() - 1);
		local picked = pool[idx];
		pool.remove(idx);

		local trait = null;

		try
		{
			trait = ::new(picked[1]);
		}
		catch (e)
		{
			this.logError("Could not create trait '" + picked[1] + "': " + e);
			continue;
		}

		if (trait == null) continue;

		try
		{
			_bro.getSkills().add(trait);
		}
		catch (e)
		{
			this.logError("Could not add trait '" + picked[0] + "': " + e);
			continue;
		}

		try { trait.addTitle(); } catch (e) {}
		try { _bro.getSkills().update(); } catch (e) {}

		this.log("Trait gained: " + picked[0]);

		// 新特质可能排除掉其它特质
		local filtered = [];

		foreach (candidate in pool)
		{
			local excluded = false;

			try { excluded = trait.isExcluded(candidate[0]); } catch (err) {}

			if (!excluded) filtered.push(candidate);
		}

		pool = filtered;
	}
};


// ---------------------------------------------------------------------------
//  用正确的背景重建技能树（仅当 setStartValuesEx 被其它 mod 干扰时使用）
// ---------------------------------------------------------------------------
::HumanSlaveCapture.rebuildPerkTree <- function( _bro, _bg )
{
	local dp = null;

	try { dp = ::DynamicPerks; } catch (e) { dp = null; }

	if (dp == null) return;

	try
	{
		local tree = _bg.createPerkTreeBlueprint();

		if (tree == null) return;

		try { tree.setActor(_bro); } catch (e) {}
		tree.build();

		_bro.m.PerkTree = tree;
	}
	catch (e)
	{
		this.logError("Could not rebuild the perk tree: " + e);
	}
};

::HumanSlaveCapture.replaceBackground <- function( _bro, _bgName )
{
	local bg = ::new("scripts/skills/backgrounds/" + _bgName);
	local old = null;

	try { old = _bro.getBackground(); } catch (e) { old = null; }

	if (old != null)
	{
		try
		{
			_bro.getSkills().removeByID(old.getID());
		}
		catch (e)
		{
		}
	}

	_bro.getSkills().add(bg);
	_bro.m.Background = bg;

	try { _bro.m.Ethnicity = bg.getEthnicity(); } catch (e) {}
	try { bg.m.IsNew = false; } catch (e) {}
	try { bg.buildAttributes(); } catch (e) { this.logError("buildAttributes failed: " + e); }
	try { bg.buildDescription(); } catch (e) {}
	try { bg.buildDescription(true); } catch (e) {}
	try { _bro.getSkills().update(); } catch (e) {}

	this.rebuildPerkTree(_bro, bg);

	return bg;
};


// ---------------------------------------------------------------------------
//  初始属性随机浮动
// ---------------------------------------------------------------------------
::HumanSlaveCapture.applyAttributeVariance <- function( _bro )
{
	if (_bro == null) return;

	local variance = this.getCfg("AttributeVariance", this.Config.AttributeVariance);

	if (variance == null || variance <= 0) return;
	if (variance > 30) variance = 30;

	local props = null;

	try { props = _bro.getBaseProperties(); } catch (e) { props = null; }

	if (props == null) return;

	// 8 项基础属性各自随机浮动
	props.Hitpoints = ::Math.max(1, props.Hitpoints + ::Math.rand(-variance, variance));
	props.Stamina = ::Math.max(1, props.Stamina + ::Math.rand(-variance, variance));
	props.Bravery = ::Math.max(1, props.Bravery + ::Math.rand(-variance, variance));
	props.MeleeSkill = ::Math.max(1, props.MeleeSkill + ::Math.rand(-variance, variance));
	props.RangedSkill = ::Math.max(1, props.RangedSkill + ::Math.rand(-variance, variance));
	props.MeleeDefense = ::Math.max(1, props.MeleeDefense + ::Math.rand(-variance, variance));
	props.RangedDefense = ::Math.max(1, props.RangedDefense + ::Math.rand(-variance, variance));
	props.Initiative = ::Math.max(1, props.Initiative + ::Math.rand(-variance, variance));

	this.log("Attribute variance applied (±" + variance + ").");

	try { _bro.getSkills().update(); } catch (e) {}
};


// ---------------------------------------------------------------------------
//  招募时的伤与“害怕”状态
// ---------------------------------------------------------------------------
::HumanSlaveCapture.applyRecruitInjuries <- function( _bro )
{
	if (_bro == null) return;

	// 1) 临时伤 3~8 个
	if (this.getCfg("EnableTempInjuries", true) == true)
	{
		local count = ::Math.rand(this.Config.MinTempInjuries, this.Config.MaxTempInjuries);
		local added = 0;
		local attempts = 0;

		while (added < count && attempts < 60)
		{
			attempts++;

			local entry = null;

			try
			{
				local all = ::Const.Injury.All;

				if (all == null || all.len() == 0) break;

				entry = all[::Math.rand(0, all.len() - 1)];
			}
			catch (e)
			{
				break;
			}

			if (entry == null || entry.ID == null || entry.Script == null) continue;

			try
			{
				if (_bro.getSkills().hasSkill(entry.ID)) continue;
			}
			catch (e)
			{
			}

			local injury = null;

			try
			{
				injury = _bro.addInjury([
					{
						ID = entry.ID,
						Threshold = entry.Threshold == null ? 0.0 : entry.Threshold,
						Script = entry.Script
					}
				]);
			}
			catch (e)
			{
				this.logError("addInjury temp failed: " + e);
				continue;
			}

			if (injury != null) added++;
		}

		this.log("Temporary injuries added: " + added);
	}

	// 2) 永久伤：20% 一个 / 10% 两个，第一个必为脑损伤
	if (this.getCfg("EnablePermInjuries", true) == true)
	{
		local roll = ::Math.rand(1, 100);
		local permCount = 0;

		if (roll <= this.Config.PermanentInjuryChance1) permCount = 1;
		else if (roll <= this.Config.PermanentInjuryChance1 + this.Config.PermanentInjuryChance2) permCount = 2;

		if (permCount > 0)
		{
			local brain = {
				ID = "injury.brain_damage",
				Threshold = 0.0,
				Script = "injury_permanent/brain_damage_injury"
			};

			local added = 0;

			try
			{
				if (_bro.addInjury([brain]) != null) added++;
			}
			catch (e)
			{
				this.logError("addInjury brain damage failed: " + e);
			}

			local attempts = 0;

			while (added < permCount && attempts < 40)
			{
				attempts++;

				local entry = null;

				try
				{
					local all = ::Const.Injury.Permanent;

					if (all == null || all.len() == 0) break;

					entry = all[::Math.rand(0, all.len() - 1)];
				}
				catch (e)
				{
					break;
				}

				if (entry == null || entry.ID == null || entry.Script == null) continue;
				if (entry.ID == brain.ID) continue;

				try
				{
					if (_bro.getSkills().hasSkill(entry.ID)) continue;
				}
				catch (e)
				{
				}

				local injury = null;

				try
				{
					injury = _bro.addInjury([
						{
							ID = entry.ID,
							Threshold = ("Threshold" in entry && entry.Threshold != null) ? entry.Threshold : 0.0,
							Script = entry.Script
						}
					]);
				}
				catch (e)
				{
					this.logError("addInjury permanent failed: " + e);
					continue;
				}

				if (injury != null) added++;
			}

			this.log("Permanent injuries added: " + added);
		}
	}

	// 3) “害怕”状态
	local fearChance = this.getCfg("FearChance", this.Config.FearChance);

	if (fearChance > 0 && ::Math.rand(1, 100) <= fearChance)
	{
		try
		{
			if (!_bro.getSkills().hasSkill("effects.afraid"))
			{
				_bro.getSkills().add(::new("scripts/skills/effects_world/afraid_effect"));
				this.log("Afraid effect added.");
			}
		}
		catch (e)
		{
			this.logError("Could not add the afraid effect: " + e);
		}
	}

	try { _bro.getSkills().update(); } catch (e) {}
	try { _bro.m.Hitpoints = _bro.getHitpointsMax(); } catch (e) {}
};


// ---------------------------------------------------------------------------
//  由捕获记录创建一个兄弟（招募时调用）
// ---------------------------------------------------------------------------
::HumanSlaveCapture.createBrother <- function( _entry, _level, _extraPerkPoints )
{
	local roster = null;

	try { roster = ::World.getPlayerRoster(); } catch (e) { roster = null; }

	if (roster == null) return null;
	if (roster.getSize() >= this.getBrothersMax()) return null;

	local bgName = _entry.Background;
	local bro = null;

	if (bgName != null && bgName != "")
	{
		try
		{
			// roster.create() 会把新兄弟直接加入名册
			bro = roster.create("scripts/entity/tactical/player");
			bro.setStartValuesEx([bgName], false);
		}
		catch (e)
		{
			this.logError("setStartValuesEx('" + bgName + "') failed: " + e);

			if (bro != null)
			{
				try { roster.remove(bro); } catch (err) {}
				bro = null;
			}
		}
	}

	// 背景不可用时退回奴隶背景（正常情况下不会走到这里）
	if (bro == null)
	{
		bgName = "slave_background";

		try
		{
			bro = roster.create("scripts/entity/tactical/player");
			bro.setStartValuesEx([bgName], false);
		}
		catch (e)
		{
			this.logError("Fallback slave_background failed: " + e);

			if (bro != null)
			{
				try { roster.remove(bro); } catch (err) {}
			}

			return null;
		}
	}

	if (bro == null) return null;

	// 某些 mod 会改写 setStartValuesEx 使用的背景，这里做一次校验
	local wantedClass = bgName;
	local slash = wantedClass.find("/");

	if (slash != null) wantedClass = wantedClass.slice(slash + 1);

	local actualClass = null;

	try { actualClass = bro.getBackground().ClassName; } catch (e) { actualClass = null; }

	if (actualClass != null && actualClass != wantedClass)
	{
		this.log("Background mismatch (" + actualClass + " != " + wantedClass + "), forcing the original background.");

		try
		{
			this.replaceBackground(bro, bgName);
		}
		catch (e)
		{
			this.logError("replaceBackground('" + bgName + "') failed: " + e);
		}
	}

	// 初始属性在背景基础上随机浮动（默认 ±15）
	this.applyAttributeVariance(bro);

	// 等级（捕获时已经算好，范围 1~9）
	local level = _level == null ? 1 : _level;

	if (level < 1) level = 1;

	local cfgMaxLevel = this.getCfg("MaxLevel", this.Config.MaxLevel);

	if (cfgMaxLevel > this.Config.MaxLevel) cfgMaxLevel = this.Config.MaxLevel;
	if (cfgMaxLevel < 1) cfgMaxLevel = 1;
	if (level > cfgMaxLevel) level = cfgMaxLevel;

	// 天赋星与属性升级点数
	try { bro.fillTalentValues(); } catch (e) { this.logError("fillTalentValues failed: " + e); }

	// 兜底：保证天赋数组长度正确，避免角色界面读取越界
	try
	{
		if (bro.m.Talents == null || bro.m.Talents.len() < ::Const.Attributes.COUNT)
		{
			bro.m.Talents = [];
			bro.m.Talents.resize(::Const.Attributes.COUNT, 0);
		}
	}
	catch (e)
	{
	}

	local attributeRollsOk = false;

	try
	{
		bro.m.Attributes = [];
		bro.fillAttributeLevelUpValues(::Const.XP.MaxLevelWithPerkpoints - 1);
		attributeRollsOk = true;
	}
	catch (e)
	{
		this.logError("fillAttributeLevelUpValues failed: " + e);
	}

	// 兜底：即使升级点生成失败，也要保证 m.Attributes 的结构完整
	try
	{
		if (!attributeRollsOk || bro.m.Attributes == null || bro.m.Attributes.len() < ::Const.Attributes.COUNT)
		{
			attributeRollsOk = false;
			bro.m.Attributes = [];

			for (local i = 0; i < ::Const.Attributes.COUNT; i++)
			{
				bro.m.Attributes.push([]);
			}
		}
	}
	catch (e)
	{
	}

	bro.m.Level = level;

	try
	{
		bro.m.XP = level <= 1 ? 0 : ::Const.LevelXP[level - 1];
	}
	catch (e)
	{
		bro.m.XP = 0;
	}

	// 等级 - 1 个未分配属性点（与原版高等级开局一致，交给玩家分配）
	bro.m.LevelUps = attributeRollsOk ? (level - 1) : 0;

	// 特技点 = 等级 + 额外 0~3
	local extraPerkPoints = _extraPerkPoints == null ? 0 : _extraPerkPoints;

	if (extraPerkPoints < 0) extraPerkPoints = 0;

	// 其它 mod（例如“初始随机特技”）可能在 setStartValuesEx 期间已经赠送了特技，
	// 这里把它们算作已花费，避免凭空多出特技点。
	local perksTaken = 0;

	try
	{
		perksTaken = bro.getSkills().getSkillsByFunction(@( s ) s.isType(::Const.SkillType.Perk) && s.isRefundable()).len();
	}
	catch (e)
	{
		perksTaken = 0;
	}

	bro.m.PerkPointsSpent = perksTaken;
	bro.m.PerkPoints = ::Math.max(0, level + extraPerkPoints - perksTaken);

	// 根据背景随机 1~2 个特质
	this.addRandomTraits(bro, ::Math.rand(this.Config.MinTraits, this.Config.MaxTraits));

	// 冠军特质
	if (_entry.Champion)
	{
		try
		{
			bro.getSkills().add(::new("scripts/skills/racial/champion_racial"));
			this.log("Champion trait kept.");
		}
		catch (e)
		{
			this.logError("Could not add the champion trait: " + e);
		}
	}

	// 外貌
	this.restoreOrigin(bro,_entry);
	if (this.Config.CopyAppearance && _entry.Brushes != null) this.applyAppearance(bro, _entry.Brushes);

	// 招募时的伤与“害怕”状态
	this.applyRecruitInjuries(bro);

	// 收尾
	try { bro.getSkills().update(); } catch (e) {}
	try { bro.m.Hitpoints = bro.getHitpointsMax(); } catch (e) {}
	try { bro.m.ActionPoints = bro.getActionPointsMax(); } catch (e) {}
	try { bro.setFatigue(0); } catch (e) {}
	try { bro.m.HireTime = ::Time.getVirtualTimeF(); } catch (e) {}
	try { bro.improveMood(1.0, this.L("从俘虏变成了战团的一员", "freed from the chains and taken into the company")); } catch (e) {}

	// 放进队伍编制（强制为超过 18 人的后备兄弟分配槽位，避免 PlaceInFormation 残留 255 导致点名册越界）
	try { ::World.Assets.updateFormation(true); } catch (e) {}
	try
	{
		local pos = bro.getPlaceInFormation();
		if (pos < 0 || pos >= 27)
		{
			local used = {};
			foreach (rb in roster.getAll())
			{
				if (rb != bro)
				{
					local rp = rb.getPlaceInFormation();
					if (rp >= 0 && rp < 27) used[rp] <- true;
				}
			}
			for (local slot = 18; slot < 27; ++slot)
				if (!(slot in used)) { bro.setPlaceInFormation(slot); break; }
			if (bro.getPlaceInFormation() >= 27)
				for (local slot = 0; slot < 18; ++slot)
					if (!(slot in used)) { bro.setPlaceInFormation(slot); break; }
		}
	}
	catch (e) {}

	try { bro.onHired(); } catch (e) { this.logError("onHired failed: " + e); }

	// v5：俘虏入队时不带任何武器、盾牌、护甲与头盔
	if (this.Config.StripRecruitEquipment != false) this.stripRecruitEquipment(bro);

	this.log("Slave joined: " + bro.getName() + " | background=" + bgName + " | level=" + level + " | perkPoints=" + bro.m.PerkPoints);

	return bro;
};


// 清空一名兄弟身上的全部装备（含背包里的备用武器）
// 返回清掉的件数；任何一步失败都只是跳过，不会让招募流程中断。
::HumanSlaveCapture.stripRecruitEquipment <- function( _bro )
{
	if (_bro == null) return 0;

	local container = null;

	try { container = _bro.getItems(); } catch (e) { container = null; }

	if (container == null) return 0;

	local removed = 0;
	local items = [];

	try { items = container.getAllItems(); } catch (e) { items = []; }

	foreach (item in items)
	{
		if (item == null || item == -1) continue;

		local slot = ::Const.ItemSlot.None;

		try { slot = item.getCurrentSlotType(); } catch (e) { slot = ::Const.ItemSlot.None; }

		local ok = false;

		try
		{
			if (slot == ::Const.ItemSlot.Bag)
			{
				ok = container.removeFromBag(item);
			}
			else if (slot != ::Const.ItemSlot.None)
			{
				container.unequip(item);
				ok = true;
			}
			else
			{
				try { item.setContainer(null); ok = true; } catch (e) { ok = false; }
			}
		}
		catch (e)
		{
			this.log("stripRecruitEquipment: could not remove " + item.getName() + ": " + e);
		}

		if (ok) removed++;
	}

	// 兜底：把槽位里剩下的残留直接清掉
	try
	{
		for (local slotType = 0; slotType < ::Const.ItemSlot.COUNT; slotType++)
		{
			for (local i = 0; i < container.m.Items[slotType].len(); i++)
			{
				local item = container.m.Items[slotType][i];

				if (item != null && item != -1)
				{
					try { item.setContainer(null); } catch (e) {}
					container.m.Items[slotType][i] = null;
					removed++;
				}
			}
		}
	}
	catch (e)
	{
	}

	try { container.updateAppearance(); } catch (e) {}
	try { _bro.getSkills().update(); } catch (e) {}

	if (removed > 0) this.log("Stripped " + removed + " item(s) from " + _bro.getName() + ".");

	return removed;
};


// ---------------------------------------------------------------------------
//  创建“被俘的奴隶”货物 / 从货物招募
// ---------------------------------------------------------------------------
::HumanSlaveCapture.createCaptiveItem <- function( _entry )
{
	local level = this.rollCaptiveLevel();
	local minExtra = this.getCfg("MinExtraPerkPoints", this.Config.MinExtraPerkPoints);
	local maxExtra = this.getCfg("MaxExtraPerkPoints", this.Config.MaxExtraPerkPoints);

	if (minExtra < 0) minExtra = 0;
	if (maxExtra < minExtra) maxExtra = minExtra;

	local extraPerkPoints = ::Math.rand(minExtra, maxExtra);
	local value = this.computeCaptiveValue(_entry.Background, level, _entry.Champion);

	local item = ::new("scripts/items/misc/hsc_captive_item");

	item.HSC_setup(_entry.Background, _entry.BackgroundName, level, extraPerkPoints, _entry.Champion, _entry.Brushes, value);

	return item;
};

// 物品的 onUse() 调用这里
::HumanSlaveCapture.recruitCaptive <- function( _item )
{
	if (_item == null) return false;
	if (_item.m.HSC_Used == true) return false;

	// 战斗中不允许从仓库招募（新兄弟不参战，容易出问题）
	try
	{
		if (::Tactical != null && ::Tactical.isActive())
		{
			this.log("Cannot recruit a captive during battle.");
			return false;
		}
	}
	catch (e)
	{
	}

	local roster = null;

	try { roster = ::World.getPlayerRoster(); } catch (e) { roster = null; }

	if (roster == null) return false;

	if (roster.getSize() >= this.getBrothersMax())
	{
		this.log("Roster is full, cannot recruit the captive.");
		return false;
	}

	local entry = {
		Background = _item.m.HSC_Background,
		BackgroundName = _item.m.HSC_BackgroundName,
		Champion = _item.m.HSC_Champion,
		Brushes = _item.m.HSC_Brushes
	};

	local bro = this.createBrother(entry, _item.m.HSC_Level, _item.m.HSC_ExtraPerkPoints);

	if (bro == null) return false;

	// 标记为已使用；物品本身由原版“使用物品”流程从仓库移除
	_item.m.HSC_Used = true;

	this.log("Recruited captive: " + bro.getName() + " | level=" + bro.m.Level);

	return true;
};
