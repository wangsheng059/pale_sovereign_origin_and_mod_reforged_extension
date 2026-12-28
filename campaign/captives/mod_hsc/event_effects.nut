// ===========================================================================
//  v4：8 个平衡事件共用的工具函数
// ===========================================================================

// ---------------------------------------------------------------------------
//  金钱
// ---------------------------------------------------------------------------
::HumanSlaveCapture.getMoney <- function()
{
	try
	{
		return ::World.Assets.getMoney();
	}
	catch (e)
	{
		return 0;
	}
};

::HumanSlaveCapture.canAfford <- function( _cost )
{
	if (_cost == null || _cost <= 0) return true;

	return this.getMoney() >= _cost;
};

::HumanSlaveCapture.payMoney <- function( _cost )
{
	if (_cost == null || _cost <= 0) return true;
	if (!this.canAfford(_cost)) return false;

	try
	{
		::World.Assets.addMoney(-_cost);
		return true;
	}
	catch (e)
	{
		this.logError("payMoney failed: " + e);
		return false;
	}
};

::HumanSlaveCapture.gainMoney <- function( _amount )
{
	if (_amount == null || _amount == 0) return;

	try
	{
		::World.Assets.addMoney(_amount);
	}
	catch (e)
	{
		this.logError("gainMoney failed: " + e);
	}
};

// 安全读取表里的字段（Squirrel 访问不存在的键会抛异常）
::HumanSlaveCapture.pick <- function( _table, _name, _default )
{
	try
	{
		if (_name in _table) return _table[_name];
	}
	catch (e)
	{
	}

	return _default;
};


// ---------------------------------------------------------------------------
//  兄弟
// ---------------------------------------------------------------------------
::HumanSlaveCapture.getAliveBrothers <- function()
{
	local ret = [];

	try
	{
		foreach (bro in ::World.getPlayerRoster().getAll())
		{
			if (bro == null) continue;

			local alive = true;

			try { alive = bro.isAlive(); } catch (e) { alive = true; }

			if (!alive) continue;

			ret.push(bro);
		}
	}
	catch (e)
	{
	}

	return ret;
};

::HumanSlaveCapture.getBrotherSkillID <- function( _bro )
{
	if (_bro == null) return "";

	try
	{
		local bg = _bro.getBackground();

		if (bg == null) return "";

		return ("" + bg.getID()).tolower();
	}
	catch (e)
	{
		return "";
	}
};

// 背景关键字匹配（僧侣、誓约者、十字军……）
::HumanSlaveCapture.hasBackgroundIn <- function( _bro, _keywords )
{
	local id = this.getBrotherSkillID(_bro);

	if (id == "") return false;

	foreach (k in _keywords)
	{
		if (id.find(k) != null) return true;
	}

	return false;
};

::HumanSlaveCapture.getBrothersWithBackground <- function( _keywords )
{
	local ret = [];

	foreach (bro in this.getAliveBrothers())
	{
		if (this.hasBackgroundIn(bro, _keywords)) ret.push(bro);
	}

	return ret;
};

::HumanSlaveCapture.getBrothersWithSkill <- function( _id )
{
	local ret = [];

	foreach (bro in this.getAliveBrothers())
	{
		if (this.safeHasSkill(bro, _id)) ret.push(bro);
	}

	return ret;
};

// ---------------------------------------------------------------------------
//  心情（士气）：_points 按“士气点”计，5 点大致相当于原版一次心情变化
// ---------------------------------------------------------------------------
::HumanSlaveCapture.changeMood <- function( _bro, _points, _reason )
{
	if (_bro == null || _points == null || _points == 0) return;

	local amount = _points / 5.0;
	local reason = _reason == null ? this.L("战团事务", "company business") : _reason;

	if (amount > 2.0) amount = 2.0;
	if (amount < -2.0) amount = -2.0;

	try
	{
		if (amount > 0) _bro.improveMood(amount, reason);
		else _bro.worsenMood(-amount, reason);
	}
	catch (e)
	{
		this.log("changeMood failed: " + e);
	}
};

::HumanSlaveCapture.changeCompanyMood <- function( _points, _reason )
{
	foreach (bro in this.getAliveBrothers())
	{
		this.changeMood(bro, _points, _reason);
	}
};

// ---------------------------------------------------------------------------
//  伤
// ---------------------------------------------------------------------------
::HumanSlaveCapture.addTempInjuries <- function( _bro, _count )
{
	if (_bro == null || _count == null || _count <= 0) return 0;

	local added = 0;
	local attempts = 0;
	local maxAttempts = _count * 15 + 20;

	while (added < _count && attempts < maxAttempts)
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
			continue;
		}

		if (injury != null) added++;
	}

	try { _bro.getSkills().update(); } catch (e) {}

	return added;
};

::HumanSlaveCapture.addPermanentInjury <- function( _bro, _id, _script )
{
	if (_bro == null) return null;

	local injury = null;

	try
	{
		injury = _bro.addInjury([
			{
				ID = _id,
				Threshold = 0.0,
				Script = _script
			}
		]);
	}
	catch (e)
	{
		this.logError("addPermanentInjury " + _id + " failed: " + e);
		return null;
	}

	try { _bro.getSkills().update(); } catch (e) {}

	return injury;
};

::HumanSlaveCapture.addBrainDamage <- function( _bro )
{
	return this.addPermanentInjury(_bro, "injury.brain_damage", "injury_permanent/brain_damage_injury");
};

// 移除一处伤（优先用技能自身的 removeSelf，必要时再清 m.Injuries）
::HumanSlaveCapture.removeInjury <- function( _bro, _id )
{
	if (_bro == null) return false;

	local removed = false;

	try
	{
		local skill = _bro.getSkills().getSkillByID(_id);

		if (skill != null)
		{
			skill.removeSelf();
			removed = true;
		}
	}
	catch (e)
	{
		this.log("removeInjury skill failed: " + e);
	}

	try
	{
		local list = _bro.m.Injuries;

		if (list != null)
		{
			for (local i = list.len() - 1; i >= 0; i--)
			{
				local entry = list[i];

				if (entry == null) continue;

				local id = "";

				try { id = entry.ID; } catch (e) { id = ""; }

				if (id == _id)
				{
					list.remove(i);
					removed = true;
				}
			}
		}
	}
	catch (e)
	{
	}

	try { _bro.getSkills().update(); } catch (e) {}

	return removed;
};

::HumanSlaveCapture.hasInjury <- function( _bro, _id )
{
	return this.safeHasSkill(_bro, _id);
};

::HumanSlaveCapture.addAfraid <- function( _bro )
{
	if (_bro == null) return false;

	if (this.safeHasSkill(_bro, "effects.afraid")) return false;

	try
	{
		_bro.getSkills().add(::new("scripts/skills/effects_world/afraid_effect"));
		_bro.getSkills().update();
		return true;
	}
	catch (e)
	{
		this.logError("Could not add the afraid effect: " + e);
		return false;
	}
};

// ---------------------------------------------------------------------------
//  技能 / 特质 / 临时状态
// ---------------------------------------------------------------------------
::HumanSlaveCapture.addSkill <- function( _bro, _id, _script )
{
	if (_bro == null) return null;

	try
	{
		if (_bro.getSkills().hasSkill(_id)) return _bro.getSkills().getSkillByID(_id);
	}
	catch (e)
	{
	}

	local skill = null;

	try
	{
		skill = ::new(_script);
		_bro.getSkills().add(skill);
		_bro.getSkills().update();
	}
	catch (e)
	{
		this.logError("addSkill " + _id + " failed: " + e);
		return null;
	}

	return skill;
};

::HumanSlaveCapture.addTimedEffect <- function( _bro, _id, _script, _days )
{
	local skill = this.addSkill(_bro, _id, _script);

	if (skill == null) return null;

	try { skill.setDays(_days); } catch (e) {}

	try { _bro.getSkills().update(); } catch (e) {}

	return skill;
};

::HumanSlaveCapture.removeSkill <- function( _bro, _id )
{
	if (_bro == null) return false;

	try
	{
		_bro.getSkills().removeByID(_id);
		_bro.getSkills().update();
		return true;
	}
	catch (e)
	{
		this.log("removeSkill " + _id + " failed: " + e);
		return false;
	}
};

// 原名：心安 / 内疚 / 精疲力竭
::HumanSlaveCapture.addCalm <- function( _bro, _days )
{
	return this.addTimedEffect(_bro, "effects.hsc_calm", "scripts/skills/effects/hsc_calm_effect", _days == null ? 10 : _days);
};

::HumanSlaveCapture.addGuilt <- function( _bro, _days )
{
	return this.addTimedEffect(_bro, "effects.hsc_guilt", "scripts/skills/effects/hsc_guilt_effect", _days == null ? 10 : _days);
};

::HumanSlaveCapture.addFatigued <- function( _bro, _days )
{
	return this.addTimedEffect(_bro, "effects.hsc_fatigued", "scripts/skills/effects/hsc_fatigued_effect", _days == null ? 3 : _days);
};

::HumanSlaveCapture.addFleshTearer <- function( _bro )
{
	local trait = this.addSkill(_bro, "trait.hsc_flesh_tearer", "scripts/skills/traits/hsc_flesh_tearer_trait");

	if (trait == null) return null;

	try { trait.setChance(this.getCfg("FleshTearerChance", this.Config.FleshTearerChance)); } catch (e) {}

	return trait;
};

::HumanSlaveCapture.addLoyal <- function( _bro )
{
	return this.addSkill(_bro, "trait.hsc_loyal", "scripts/skills/traits/hsc_loyal_trait");
};

::HumanSlaveCapture.addMadTrait <- function( _bro )
{
	return this.addSkill(_bro, "trait.mad", "scripts/skills/traits/mad_trait");
};

// 决心判定：d100 + (决心-50)/2 >= 难度
::HumanSlaveCapture.resolveCheck <- function( _bro, _difficulty )
{
	local bravery = 50;

	try { bravery = _bro.getCurrentProperties().Bravery; } catch (e) { bravery = 50; }

	local roll = ::Math.rand(1, 100) + ((bravery - 50) / 2);

	this.log("Resolve check: " + (_bro == null ? "?" : _bro.getName()) + " bravery=" + bravery + " roll=" + roll + " vs " + _difficulty);

	return roll >= _difficulty;
};
