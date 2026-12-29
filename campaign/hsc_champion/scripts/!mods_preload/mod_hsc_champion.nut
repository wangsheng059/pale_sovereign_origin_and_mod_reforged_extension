// HSC Champion Rules Extension
// 1. Captured champions recruited via Human Slave Capture receive trait.hsc_tarnished_champion
//    ("蒙尘冠军") instead of vanilla/Reforged racial.champion (racial.champion is left untouched
//    for enemies, Pit Fight rewards, and other mods).
// 2. Recognizes both Tarnished Champion and human racial.champion across HSC events (06/07/08,
//    Pit Fight eligibility, defeat penalty) and enables event.hsc_champion_duel to softly
//    limit the company to at most 1 living champion.

::HSC_ChampionRules <- {
	ID = "mod_hsc_champion",
	Version = "1.2.0",
	Name = "捕奴冠军规则扩展",
	SettingsRegistered = false,
	Defaults = {
		TarnishedChampionRecruit = true,
		ChampionDuelLimit = true
	}
};

::HSC_ChampionRules.Mod <- ::Hooks.register(::HSC_ChampionRules.ID, ::HSC_ChampionRules.Version, ::HSC_ChampionRules.Name);
::HSC_ChampionRules.Mod.require("hsc_human_slave_capture");

::HSC_ChampionRules.getSetting <- function( _id, _fallback = true )
{
	try
	{
		if (("HumanSlaveCapture" in ::getroottable()) && ::HumanSlaveCapture != null && ::HumanSlaveCapture.MSUMod != null)
		{
			local s = ::HumanSlaveCapture.MSUMod.ModSettings.getSetting(_id);
			if (s != null)
				return s.getValue();
		}
	}
	catch (e) {}
	if (_id in ::HSC_ChampionRules.Defaults)
		return ::HSC_ChampionRules.Defaults[_id];
	return _fallback;
};

::HSC_ChampionRules.attachSettings <- function( _H )
{
	if (::HSC_ChampionRules.SettingsRegistered || _H == null || _H.MSUSettingPage == null)
		return;
	try
	{
		local page = _H.MSUSettingPage;
		local sTarnished = page.addBooleanSetting(
			"TarnishedChampionRecruit",
			true,
			_H.L("俘虏冠军转为蒙尘冠军", "Convert Recruited Champions to Tarnished Champion"),
			_H.L(
				"开启时，通过捕奴招募的敌方冠军改为获得专属「蒙尘冠军」特质（不影响敌方冠军与地下死斗奖励）；关闭后保留原版「冠军」特质。",
				"When enabled, captured champions recruited via Slave Capture receive the Tarnished Champion trait instead of the full Champion trait."
			)
		);
		local sDuel = page.addBooleanSetting(
			"ChampionDuelLimit",
			true,
			_H.L("启用双冠死斗事件", "Enable Duel of Champions Soft Cap"),
			_H.L(
				"开启时，战团内活人冠军达到 2 人及以上会高频触发「双冠死斗」事件（仅留 1 人；公平死斗胜者将令「蒙尘冠军」正向加成翻倍并免除决心惩罚）；关闭后取消人数软上限，不再触发该事件。",
				"When enabled, having 2 or more living champions in the company triggers Duel of Champions so only one remains (the fair-duel victor doubles Tarnished Champion bonuses and removes its Resolve penalty); disable to allow multiple champions."
			)
		);
		::HSC_ChampionRules.SettingsRegistered = true;

		local origRefresh = _H.refreshMSUSettings;
		_H.refreshMSUSettings = function()
		{
			origRefresh.call(this);
			try
			{
				sTarnished.setName(this.L("俘虏冠军转为蒙尘冠军", "Convert Recruited Champions to Tarnished Champion"));
				sTarnished.setDescription(this.L(
					"开启时，通过捕奴招募的敌方冠军改为获得专属「蒙尘冠军」特质（不影响敌方冠军与地下死斗奖励）；关闭后保留原版「冠军」特质。",
					"When enabled, captured champions recruited via Slave Capture receive the Tarnished Champion trait instead of the full Champion trait."
				));
				sDuel.setName(this.L("启用双冠死斗事件", "Enable Duel of Champions Soft Cap"));
				sDuel.setDescription(this.L(
					"开启时，战团内活人冠军达到 2 人及以上会高频触发「双冠死斗」事件（仅留 1 人；公平死斗胜者将令「蒙尘冠军」正向加成翻倍并免除决心惩罚）；关闭后取消人数软上限，不再触发该事件。",
					"When enabled, having 2 or more living champions in the company triggers Duel of Champions so only one remains (the fair-duel victor doubles Tarnished Champion bonuses and removes its Resolve penalty); disable to allow multiple champions."
				));
			}
			catch (e) {}
		};
	}
	catch (e)
	{
		::logError("[HSC] Failed to attach champion rule settings: " + e);
	}
};

::HSC_ChampionRules.replaceText <- function( _str, _old, _new )
{
	if (_str == null || _old == null || _old == "") return _str;
	local idx = _str.find(_old);
	if (idx == null) return _str;
	return _str.slice(0, idx) + _new + _str.slice(idx + _old.len());
};

::HSC_ChampionRules.Mod.queue([">mod_msu", ">hsc_human_slave_capture", ">mod_hsc_bg_ext"], function()
{
	local H = ::HumanSlaveCapture;
	local mod = ::HSC_ChampionRules.Mod;

	if ("registerMSU" in H)
	{
		local origRegisterMSU = H.registerMSU;
		H.registerMSU = function()
		{
			origRegisterMSU.call(this);
			::HSC_ChampionRules.attachSettings(this);
		};
	}
	::HSC_ChampionRules.attachSettings(H);

	H.TarnishedChampionID <- "trait.hsc_tarnished_champion";
	::HSC_ChampionRules.MaxRecruitLevel <- 5;

	// Cap rolled captive level to <= 5 so newly captured prisoners match the recruited cap.
	if ("rollCaptiveLevel" in H)
	{
		local origRollCaptiveLevel = H.rollCaptiveLevel;
		H.rollCaptiveLevel = function()
		{
			local lvl = origRollCaptiveLevel.call(this);
			if (lvl == null || lvl < 1)
				return 1;
			return ::Math.min(::HSC_ChampionRules.MaxRecruitLevel, lvl);
		};
	}

	mod.hook("scripts/items/misc/hsc_captive_item", function( q )
	{
		q.getTooltip = @(__original) function()
		{
			local ret = __original();
			try
			{
				local lvl = this.m.HSC_Level == null ? 1 : this.m.HSC_Level;
				if (lvl > ::HSC_ChampionRules.MaxRecruitLevel)
				{
					ret.push({
						id = 66,
						type = "text",
						icon = "ui/icons/special.png",
						text = this.HSC_L(
							"招募或转化后最高等级为 " + ::HSC_ChampionRules.MaxRecruitLevel + " 级。",
							"Recruited or converted level is capped at " + ::HSC_ChampionRules.MaxRecruitLevel + "."
						)
					});
				}
			}
			catch (e) {}
			return ret;
		};
	});

	// Returns true for undead permanent roster entities (e.g. Pale Sovereign zombies/skeletons)
	// so human champion rivalry events never pull mindless undead into duels.
	H.isLivingUndead <- function( _bro )
	{
		if (_bro == null) return false;
		try
		{
			local flags = _bro.getFlags();
			if (flags.has("undead") || flags.has("PalePermanentUndead")) return true;
		}
		catch (e)
		{
		}
		try
		{
			if (_bro.getCurrentProperties().IsUndead) return true;
		}
		catch (e)
		{
		}
		return false;
	};

	// Returns true if _bro is an alive living brother with either Tarnished Champion or racial.champion.
	H.isChampionBro <- function( _bro )
	{
		if (_bro == null) return false;
		try
		{
			if (!_bro.isAlive()) return false;
		}
		catch (e)
		{
		}
		if (this.isLivingUndead(_bro) || !this.isHumanCandidate(_bro)) return false;
		return this.safeHasSkill(_bro, this.TarnishedChampionID) || this.safeHasSkill(_bro, "racial.champion");
	};

	// Returns all alive living brothers counted toward the 1-champion soft limit.
	H.getChampionBrothers <- function()
	{
		local ret = [];
		foreach (bro in this.getAliveBrothers())
		{
			if (this.isChampionBro(bro)) ret.push(bro);
		}
		return ret;
	};

	// Wrap createBrother so all recruited captives are capped at level 5 and captured champions
	// receive trait.hsc_tarnished_champion instead of racial.champion.
	local origCreateBrother = H.createBrother;
	H.createBrother = function( _entry, _level, _extraPerkPoints )
	{
		local cappedLevel = _level == null ? 1 : ::Math.min(::HSC_ChampionRules.MaxRecruitLevel, ::Math.max(1, _level));
		local isChampion = false;
		try
		{
			isChampion = (_entry != null && "Champion" in _entry && _entry.Champion == true);
		}
		catch (e)
		{
		}

		if (!isChampion || !::HSC_ChampionRules.getSetting("TarnishedChampionRecruit", true))
			return origCreateBrother.call(this, _entry, cappedLevel, _extraPerkPoints);

		local entry = clone _entry;
		entry.Champion = false;

		local bro = origCreateBrother.call(this, entry, cappedLevel, _extraPerkPoints);
		if (bro != null)
		{
			try
			{
				if (!this.safeHasSkill(bro, this.TarnishedChampionID))
				{
					bro.getSkills().add(::new("scripts/skills/traits/hsc_tarnished_champion_trait"));
					bro.getSkills().update();
					bro.m.Hitpoints = bro.getHitpointsMax();
					bro.m.ActionPoints = bro.getActionPointsMax();
					bro.setFatigue(0);
					this.log("Tarnished Champion trait granted.");
				}
			}
			catch (e)
			{
				this.logError("Could not add the tarnished champion trait: " + e);
			}
		}
		return bro;
	};

	// Prevent brothers who already have Tarnished Champion (or racial.champion) from entering
	// the Pit Fight and stacking two champion traits on one brother.
	H.getEligibleBrosForTrial = function()
	{
		local all = [];
		try
		{
			foreach (bro in ::World.getPlayerRoster().getAll())
			{
				if (bro == null) continue;
				local alive = true;
				try { alive = bro.isAlive(); } catch (e) { alive = true; }
				if (!alive) continue;
				if (!this.isHumanCandidate(bro,true) || this.isChampionBro(bro) || this.safeHasSkill(bro, "racial.champion")) continue;
				all.push(bro);
			}
		}
		catch (e)
		{
		}

		all.sort(@(a, b) b.getLevel() <=> a.getLevel());

		local ret = [];
		for (local i = 0; i < all.len() && i < this.Config.TrialMaxSelectable; i++)
		{
			ret.push(all[i]);
		}
		return ret;
	};

	// Keep event 07 Suppress (10% chance to strip champion trait) working for Tarnished Champion too.
	local origRemoveSkill = H.removeSkill;
	H.removeSkill = function( _bro, _id )
	{
		if (_id == "racial.champion" && _bro != null && !this.safeHasSkill(_bro, "racial.champion") && this.safeHasSkill(_bro, this.TarnishedChampionID))
		{
			local ok = origRemoveSkill.call(this, _bro, this.TarnishedChampionID);
			try { _bro.getFlags().remove("HSC_DuelVictor"); } catch (e) {}
			try
			{
				if (_bro.getHitpoints() > _bro.getHitpointsMax())
					_bro.setHitpoints(_bro.getHitpointsMax());
			}
			catch (e)
			{
			}
			return ok;
		}
		return origRemoveSkill.call(this, _bro, _id);
	};

	// Protect Tarnished Champion brothers from random defeat disappearance the same way as racial.champion.
	H.applyDefeatPenalty = function()
	{
		local result = {
			Money = 0,
			Brother = null
		};

		try
		{
			local money = this.getMoney();
			local cost = ::Math.round(money * 0.15) + 200;
			if (cost > money) cost = money;
			if (cost < 0) cost = 0;
			if (cost > 0)
			{
				this.payMoney(cost);
				result.Money = cost;
			}
		}
		catch (e)
		{
		}

		local victims = [];
		foreach (bro in this.getLivingHumanCandidates())
		{
			if (this.isChampionBro(bro)) continue;
			victims.push(bro);
		}

		if (victims.len() > 0 && ::Math.rand(1, 100) <= 40)
		{
			local victim = victims[::Math.rand(0, victims.len() - 1)];
			try
			{
				::World.getPlayerRoster().remove(victim);
				result.Brother = victim;
				this.log("Defeat penalty: " + victim.getName() + " is gone.");
			}
			catch (e)
			{
				this.logError("Defeat penalty could not remove a brother: " + e);
			}
		}

		return result;
	};

	// Update captive item description and tooltip to reflect Tarnished Champion and soft-cap warning.
	mod.hook("scripts/items/misc/hsc_captive_item", function( q )
	{
		q.HSC_buildDescription = @(__original) function()
		{
			local desc = __original();
			local tarnishedOn = ::HSC_ChampionRules.getSetting("TarnishedChampionRecruit", true);
			local duelOn = ::HSC_ChampionRules.getSetting("ChampionDuelLimit", true);
			if (!tarnishedOn && !duelOn)
				return desc;

			local zhNew = tarnishedOn
				? (duelOn
					? "冠军：是（招募后获得「蒙尘冠军」特质；队伍冠军人数大于等于两人时，会有意想不到的负面结果。）"
					: "冠军：是（招募后获得「蒙尘冠军」特质）")
				: "冠军：是（保留冠军特质；队伍冠军人数大于等于两人时，会有意想不到的负面结果。）";
			local enNew = tarnishedOn
				? (duelOn
					? "Champion: yes (gains the Tarnished Champion trait; having two or more Champions in the company will lead to unexpected negative consequences.)"
					: "Champion: yes (gains the Tarnished Champion trait)")
				: "Champion: yes (keeps the Champion trait; having two or more Champions in the company will lead to unexpected negative consequences.)";

			desc = ::HSC_ChampionRules.replaceText(desc, "冠军：是（保留冠军特质）", zhNew);
			desc = ::HSC_ChampionRules.replaceText(desc, "Champion: yes (keeps the Champion trait)", enNew);
			return desc;
		};

		q.getTooltip = @(__original) function()
		{
			local ret = __original();
			if (this.m.HSC_Champion && ::HSC_ChampionRules.getSetting("ChampionDuelLimit", true))
			{
				ret.push({
					id = 68,
					type = "hint",
					icon = "ui/icons/warning.png",
					text = this.HSC_L(
						"队伍冠军人数大于等于两人时，会有意想不到的负面结果。",
						"Having two or more Champions in the company will lead to unexpected negative consequences."
					)
				});
			}
			return ret;
		};
	});

	// Event 06: Old Master's Revenge recognizes Tarnished Champion brothers.
	mod.hook("scripts/events/events/hsc_event_06_old_master_revenge", function( q )
	{
		q.prepare = @(__original) function()
		{
			this.m.Bro = null;
			this.m.ChampionCaptives = ::HumanSlaveCapture.getChampionCaptives().len();

			local champions = ::HumanSlaveCapture.getChampionBrothers();
			if (champions.len() > 0)
			{
				this.m.Bro = champions[::Math.rand(0, champions.len() - 1)];
			}
		};

		q.onUpdateScore = @(__original) function()
		{
			this.m.Score = 0;

			if (::HumanSlaveCapture == null) return;
			this.m.Title = ::HumanSlaveCapture.L("旧主的复仇", "The Old Master's Revenge");
			if (!::HumanSlaveCapture.canRunStoryEvents()) return;

			local hasChampionBro = ::HumanSlaveCapture.getChampionBrothers().len() > 0;
			local hasChampionCaptive = ::HumanSlaveCapture.getChampionCaptives().len() > 0;
			if (!hasChampionBro && !hasChampionCaptive) return;

			this.m.Score = 30;
		};
	});

	// Event 07: Call of the Eightfold Path recognizes Tarnished Champion brothers.
	mod.hook("scripts/events/events/hsc_event_07_call_of_eightfold", function( q )
	{
		q.prepare = @(__original) function()
		{
			this.m.Bro = null;

			foreach (bro in ::HumanSlaveCapture.getChampionBrothers())
			{
				if (::HumanSlaveCapture.safeHasSkill(bro, "trait.hsc_flesh_tearer")) continue;
				this.m.Bro = bro;
				break;
			}

			if (this.m.Bro == null)
			{
				local all = ::HumanSlaveCapture.getLivingHumanCandidates();
				if (all.len() > 0) this.m.Bro = all[::Math.rand(0, all.len() - 1)];
			}
		};

		q.onUpdateScore = @(__original) function()
		{
			this.m.Score = 0;

			if (::HumanSlaveCapture == null) return;
			this.m.Title = ::HumanSlaveCapture.L("血斗狂躁", "Pit Frenzy");
			if (!::HumanSlaveCapture.canRunStoryEvents()) return;

			foreach (bro in ::HumanSlaveCapture.getChampionBrothers())
			{
				if (::HumanSlaveCapture.safeHasSkill(bro, "trait.hsc_flesh_tearer")) continue;
				this.m.Score = 30;
				return;
			}
		};
	});

	// Event 08: The Torn Shackle recognizes Tarnished Champion brothers.
	mod.hook("scripts/events/events/hsc_event_08_torn_shackles", function( q )
	{
		q.prepare = @(__original) function()
		{
			this.m.Bro = null;
			this.m.Cleanser = null;
			this.m.CanCleanse = false;

			foreach (bro in ::HumanSlaveCapture.getBrothersWithSkill("trait.hsc_flesh_tearer"))
			{
				if (!::HumanSlaveCapture.isChampionBro(bro)) continue;
				this.m.Bro = bro;
				break;
			}

			local cleansers = ::HumanSlaveCapture.getBrothersWithBackground([
				"monk",
				"priest",
				"flagellant",
				"oath",
				"paladin",
				"cultist"
			]);

			if (cleansers.len() > 0)
			{
				this.m.CanCleanse = true;
				this.m.Cleanser = cleansers[::Math.rand(0, cleansers.len() - 1)];
			}

			if (this.m.Bro == null)
			{
				local all = ::HumanSlaveCapture.getLivingHumanCandidates();
				if (all.len() > 0) this.m.Bro = all[::Math.rand(0, all.len() - 1)];
			}
		};

		q.onUpdateScore = @(__original) function()
		{
			this.m.Score = 0;

			if (::HumanSlaveCapture == null) return;
			this.m.Title = ::HumanSlaveCapture.L("裂枷嗜杀", "The Torn Shackle");
			if (!::HumanSlaveCapture.canRunStoryEvents()) return;

			foreach (bro in ::HumanSlaveCapture.getBrothersWithSkill("trait.hsc_flesh_tearer"))
			{
				if (!::HumanSlaveCapture.isChampionBro(bro)) continue;
				this.m.Score = 30;
				return;
			}
		};
	});

	::logInfo("[HSC] 捕奴冠军规则扩展 v" + ::HSC_ChampionRules.Version + " 已加载。");
});
