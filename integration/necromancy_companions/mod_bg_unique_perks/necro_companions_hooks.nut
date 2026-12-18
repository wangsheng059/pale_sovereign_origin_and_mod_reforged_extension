// 1.5.0 死灵精通 × 配件兄弟：驯服亡灵
// 配件兄弟的 resolveTameType 不知道是谁在驯服，这里在驯服技能判断目标 / 使用时记下使用者（necro_ac_library.nut 里读取）；
// 驯服成功后把配件的属性、名字改成被驯服的亡灵自己的
if (::BGP.HasAC)
{
	::LocalNecroAC.hook("scripts/companions/player/companions_tame", function(q)
	{
		q.onVerifyTarget = @(__original) function( _originTile, _targetTile )
		{
			local prev = ::BGP.NecroPet.TamingActor;
			::BGP.NecroPet.TamingActor = this.getContainer().getActor();
			local ret = false;
			try
			{
				ret = __original(_originTile, _targetTile);
			}
			catch (e)
			{
				::BGP.NecroPet.TamingActor = prev;
				throw e;
			}
			::BGP.NecroPet.TamingActor = prev;
			return ret;
		}

		q.onUse = @(__original) function( _user, _targetTile )
		{
			local actor = this.getContainer().getActor();
			local target = null;
			local before = null;
			try { target = _targetTile.getEntity(); } catch (e) { target = null; }
			try { before = actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory); } catch (e) { before = null; }

			local prev = ::BGP.NecroPet.TamingActor;
			::BGP.NecroPet.TamingActor = actor;
			local ret = false;
			try
			{
				ret = __original(_user, _targetTile);
			}
			catch (e)
			{
				::BGP.NecroPet.TamingActor = prev;
				throw e;
			}
			::BGP.NecroPet.TamingActor = prev;

			try
			{
				local acc = actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
				if (target != null && !target.isAlive() && acc != null && acc != before && ("getType" in acc) && ::BGP.NecroPet.isOwnType(acc.getType()))
				{
					::BGP.NecroPet.fillFromEntity(acc, target);
					local inj = ::BGP.NecroPet.grantRandomPermanentInjury(acc);
					if (inj != null && !actor.isHiddenToPlayer())
						::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 驯服的 " + acc.m.Name + " 带有永久伤：" + ::MSU.Text.colorNegative(inj.Name));
					::BGP.NecroPet.applyTamingUndeadDebuff(actor);
				}
			}
			catch (e)
			{
				::logError("mod_bg_unique_perks: 驯服亡灵后设置配件失败: " + e);
			}
			return ret;
		}
	});

	// 1.5.1 死灵宠物的装备记录跟着配件兄弟的名字串存档（配件兄弟的 rawHookTree 先给每个宠物配件类装上
	// serializeCompanionName / deserializeCompanionName，这里再包一层；本队列排在 mod_AC 之后注册）
	::LocalNecroAC.rawHookTree("scripts/items/accessory/accessory", function(p)
	{
		if (!("serializeCompanionName" in p) || !("deserializeCompanionName" in p))
			return;
		if ("BGP_GearApplied" in p.m)
			return;
		p.m.BGP_GearApplied <- true;
		p.m.BGP_Gear <- null;
		// 1.6.0 永恒禁卫宠物倒下、等待下一回合自动复活时为 true（只在战斗中有意义，不存档）
		p.m.BGP_GuardDown <- false;

		if ("onCombatFinished" in p)
		{
			local fin = p.onCombatFinished;
			p.onCombatFinished <- function()
			{
				local down = this.m.BGP_GuardDown;
				fin.call(this);
				if (down)
				{
					// 主人活到战斗结束，倒下的永恒禁卫保留，伤势记为 50%
					this.m.BGP_GuardDown = false;
					this.m.Wounds = 50;
				}
			}
		}

		local getPetItemName = p.getName;
		p.getName <- function()
		{
			if (!::BGP.NecroPet.isOwnType(this.m.Type))
				return getPetItemName.call(this);
			return this.m.Entity == null ? "棺椁（" + this.m.Name + "）" : "棺椁";
		}

		local ser = p.serializeCompanionName;
		p.serializeCompanionName <- function()
		{
			return ::BGP.NecroPet.serializeName(this, ser);
		}

		local des = p.deserializeCompanionName;
		p.deserializeCompanionName <- function( _cn )
		{
			::BGP.NecroPet.deserializeName(this, des, _cn);
		}

		// 1.5.2 死灵宠物升级时用亡灵特质池，11 级的好孩子换成死灵契约
		if ("updateLevel" in p)
		{
			local upd = p.updateLevel;
			p.updateLevel <- function()
			{
				::BGP.NecroPet.updateLevel(this, upd);
			}
		}

		// Refresh owner's Mind Meld attribute bonus whenever an equipped undead pet updates its stats.
		if ("updateCompanion" in p)
		{
			local updComp = p.updateCompanion;
			p.updateCompanion <- function()
			{
				updComp.call(this);
				if (!::BGP.NecroPet.isOwnType(this.m.Type))
					return;
				try
				{
					local container = this.getContainer();
					if (container == null || this.getCurrentSlotType() != ::Const.ItemSlot.Accessory)
						return;
					local actor = container.getActor();
					if (actor == null || ::MSU.isNull(actor))
						return;
					local skills = actor.getSkills();
					if (skills != null && !skills.m.IsUpdating && skills.hasSkill("perk.bgp_necro_mind_meld"))
						skills.update();
				}
				catch (e)
				{
				}
			}
		}
	});

	// 1.5.1 只有死灵法师能装备死灵宠物（和重铸老剑师起源、德鲁伊 mod 一样，在装备时拒绝）
	// 读档时原版也是用 equip 把物品放回身上，读档过程中不拦，免得 1.5.0 存档里别人身上的死灵宠物丢失
	::LocalNecroAC.hook("scripts/items/item_container", function(q)
	{
		q.equip = @(__original) function( _item )
		{
			try
			{
				if (!::BGP.NecroPet.IsLoading && _item != null && this.m.Actor != null && !::MSU.isNull(this.m.Actor) && !::BGP.NecroPet.canEquip(this.m.Actor, _item))
					return false;
			}
			catch (e)
			{
			}
			return __original(_item);
		}

		q.onDeserialize = @(__original) function( _in )
		{
			local prev = ::BGP.NecroPet.IsLoading;
			::BGP.NecroPet.IsLoading = true;
			try
			{
				__original(_in);
			}
			catch (e)
			{
				::BGP.NecroPet.IsLoading = prev;
				throw e;
			}
			::BGP.NecroPet.IsLoading = prev;
		}
	});

	// Ensure bespoke undead sprite sheets are preloaded even when a non-necromancer brother equips a coffin pet.
	::LocalNecroAC.hook("scripts/companions/onequip/companions_unleash", function(q)
	{
		q.addResources = @(__original) function()
		{
			__original();
			try
			{
				if (this.m.Item != null && !this.m.Item.isNull() && ::BGP.NecroPet.isOwnType(this.m.Item.m.Type))
				{
					::Tactical.addResource("gfx/bgp_necro_bp_champions.png");
					::Tactical.addResource("gfx/bgp_necro_dogs.png");
				}
			}
			catch (e)
			{
			}
		};
	});

	// Restore active 3-day "驯化亡灵" world/tactical debuff from brother flags on save load.
	::LocalNecroAC.hook("scripts/entity/tactical/player", function(q)
	{
		q.onDeserialize = @(__original) function( _in )
		{
			__original(_in);
			try
			{
				local days = this.getFlags().getAsInt("BGP_TamingUndeadDays");
				if (days > 0 && !this.getSkills().hasSkill("effects.bgp_taming_undead"))
				{
					local fx = ::new("scripts/skills/effects_world/bgp_taming_undead_effect");
					this.getSkills().add(fx);
					fx.setDays(days);
					this.getSkills().update();
				}
			}
			catch (e)
			{
				::logError("mod_bg_unique_perks: 读档恢复驯化亡灵状态失败: " + e);
			}
		};
	});

	// Carrying any beast or undead pet reduces owner's max fatigue by 10 (excludes Tome of Reanimation spellbook).
	::BGP.NecroPet.PetStaminaPenalty <- -10;
	::BGP.NecroPet.isTaxedPetAccessory <- function( _item )
	{
		if (_item == null)
			return false;
		try
		{
			if (("Type" in _item.m) && _item.m.Type != null
				&& ("Companions" in ::Const) && ("TypeList" in ::Const.Companions)
				&& ("TomeReanimation" in ::Const.Companions.TypeList)
				&& _item.m.Type == ::Const.Companions.TypeList.TomeReanimation)
				return false;
		}
		catch (e) {}
		return true;
	};

	::LocalNecroAC.rawHookTree("scripts/items/accessory/accessory", function(p)
	{
		if (!("setEntity" in p))
			return;
		if ("BGP_PetStaminaApplied" in p.m)
			return;
		p.m.BGP_PetStaminaApplied <- true;

		if ("create" in p)
		{
			local origCreate = p.create;
			p.create <- function()
			{
				origCreate.call(this);
				this.m.StaminaModifier = ::BGP.NecroPet.isTaxedPetAccessory(this) ? ::BGP.NecroPet.PetStaminaPenalty : 0;
			};
		}
		if ("setType" in p)
		{
			local origSetType = p.setType;
			p.setType <- function( _t )
			{
				origSetType.call(this, _t);
				this.m.StaminaModifier = ::BGP.NecroPet.isTaxedPetAccessory(this) ? ::BGP.NecroPet.PetStaminaPenalty : 0;
			};
		}
		if ("updateCompanion" in p)
		{
			local origUpdComp = p.updateCompanion;
			p.updateCompanion <- function()
			{
				origUpdComp.call(this);
				this.m.StaminaModifier = ::BGP.NecroPet.isTaxedPetAccessory(this) ? ::BGP.NecroPet.PetStaminaPenalty : 0;
			};
		}
		p.getStaminaModifier <- function()
		{
			return ::BGP.NecroPet.isTaxedPetAccessory(this) ? ::BGP.NecroPet.PetStaminaPenalty : 0;
		};
	});

	if ("AC" in ::getroottable() && ::AC != null && "buildCompanionItemTooltip" in ::AC)
	{
		local origBuildPetTooltip = ::AC.buildCompanionItemTooltip;
		::AC.buildCompanionItemTooltip = function( _item )
		{
			local ret = origBuildPetTooltip(_item);
			try
			{
				if (_item != null && _item.getStaminaModifier() < 0)
				{
					local hasFat = false;
					foreach (row in ret)
					{
						if (typeof row == "table" && "icon" in row && row.icon == "ui/icons/fatigue.png" && "text" in row && row.text.find("疲劳") != null)
						{
							hasFat = true;
							break;
						}
					}
					if (!hasFat)
					{
						local insertAt = ::Math.min(5, ret.len());
						ret.insert(insertAt, {
							id = 15,
							type = "text",
							icon = "ui/icons/fatigue.png",
							text = "疲劳值上限 " + ::MSU.Text.colorNegative("" + _item.getStaminaModifier())
						});
					}
				}
			}
			catch (e) {}
			return ret;
		};
	}
}
