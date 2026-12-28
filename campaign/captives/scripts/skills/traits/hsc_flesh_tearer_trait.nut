// 永久特质：撕肉者 / Flesh Tearer（恐虐赐福的副作用）
// 持有近战武器时，每回合结束有 Config.FleshTearerChance（默认 40%）概率对相邻 1 格内所有对象（无论敌友）
// 各发动一次主手攻击。
this.hsc_flesh_tearer_trait <- this.inherit("scripts/skills/traits/character_trait", {
	m = {
		Chance = 40,
		HasTriggered = false
	},

	function create()
	{
		this.character_trait.create();
		this.m.ID = "trait.hsc_flesh_tearer";
		this.m.Name = "撕肉者";
		this.m.Description = "血神在他耳边低语，于是他的手会自己动。每回合结束时，他会对相邻的所有人各挥出一刀——不分敌友。";
		this.m.Icon = "ui/traits/trait_icon_51.png";
		this.m.Excluded = [];
	},

	function getName()
	{
		return ::HumanSlaveCapture.L("撕肉者", "Flesh Tearer");
	},

	// 概率以模组设置为准（v5 默认 40%），说明文字跟着变
	function getChance()
	{
		local c = this.m.Chance;

		try
		{
			c = ::HumanSlaveCapture.getCfg("FleshTearerChance", this.m.Chance);
		}
		catch (e)
		{
			c = this.m.Chance;
		}

		if (c == null) c = this.m.Chance;

		return c;
	},

	function getDescription()
	{
		local c = this.getChance();

		return ::HumanSlaveCapture.L("血神在他耳边低语，于是他的手会自己动。每回合结束时，有 " + c + "% 概率对相邻的所有人各挥出一刀——不分敌友。",
			"The Blood God whispers, and his hands move on their own. At the end of each turn there is a " + c + "% chance he swings at everyone beside him — friend or foe.");
	},

	function setChance( _chance )
	{
		local c = _chance;

		if (c == null || c < 0) c = 0;
		if (c > 100) c = 100;

		this.m.Chance = c;
	},

	function getTooltip()
	{
		local ret = [
			{
				id = 1,
				type = "title",
				text = this.getName()
			},
			{
				id = 2,
				type = "description",
				text = this.getDescription()
			},
			{
				id = 10,
				type = "text",
				icon = "ui/icons/special.png",
				text = ::HumanSlaveCapture.L("持近战武器时，每回合结束有 [color=" + this.Const.UI.Color.PositiveValue + "]" + this.m.Chance + "%[/color] 概率对相邻 1 格内所有对象发动一次主手攻击", "While wielding a melee weapon, at the end of each turn there is a [color=" + this.Const.UI.Color.PositiveValue + "]" + this.m.Chance + "%[/color] chance to attack every adjacent target with his main hand")
			},
			{
				id = 11,
				type = "text",
				icon = "ui/icons/warning.png",
				text = ::HumanSlaveCapture.L("攻击不会区分敌友", "The attacks make no distinction between friend and foe")
			}
		];

		return ret;
	},

	function isMeleeEquipped( _actor )
	{
		local item = null;

		try
		{
			item = _actor.getItems().getItemAtSlot(this.Const.ItemSlot.Mainhand);
		}
		catch (e)
		{
			return false;
		}

		if (item == null) return false;

		try
		{
			return item.isItemType(this.Const.Items.ItemType.MeleeWeapon);
		}
		catch (e)
		{
			return false;
		}
	},

	function onTurnEnd()
	{
		try
		{
			local actor = this.getContainer().getActor();

			if (actor == null) return;
			if (!actor.isAlive()) return;

			try
			{
				if (actor.isDying()) return;
			}
			catch (e)
			{
			}

			if (!this.isMeleeEquipped(actor)) return;
			if (::Math.rand(1, 100) > this.m.Chance) return;

			local tile = null;

			try
			{
				tile = actor.getTile();
			}
			catch (e)
			{
				tile = null;
			}

			if (tile == null) return;

			local targets = [];

			for (local i = 0; i < 6; i++)
			{
				local next = null;

				try
				{
					if (!tile.hasNextTile(i)) continue;

					next = tile.getNextTile(i);
				}
				catch (e)
				{
					next = null;
				}

				if (next == null) continue;
				if (!next.IsOccupiedByActor) continue;

				local target = null;

				try
				{
					target = next.getEntity();
				}
				catch (e)
				{
					target = null;
				}

				if (target == null) continue;
				if (target == actor) continue;

				try
				{
					if (!target.isAlive() || target.isDying()) continue;
				}
				catch (e)
				{
					continue;
				}

				targets.push(target);
			}

			if (targets.len() == 0) return;

			this.logFleshTearer(actor, targets.len());

			foreach (target in targets)
			{
				try
				{
					if (target == null) continue;
					if (!target.isAlive() || target.isDying()) continue;

					this.attackEntity(actor, target, false);
				}
				catch (e)
				{
					if (::HumanSlaveCapture != null) ::HumanSlaveCapture.logError("flesh tearer attack failed: " + e);
				}
			}
		}
		catch (e)
		{
			if (::HumanSlaveCapture != null) ::HumanSlaveCapture.logError("flesh tearer turn end failed: " + e);
		}
	},

	function logFleshTearer( _actor, _count )
	{
		try
		{
			local text = ::HumanSlaveCapture.L(
				"[color=" + this.Const.UI.Color.PositiveEventValue + "]撕肉者[/color]：" + this.Const.UI.getColorizedEntityName(_actor) + " 在回合结束时失控，向相邻的 " + _count + " 个目标各挥出一刀",
				"[color=" + this.Const.UI.Color.PositiveEventValue + "]Flesh Tearer[/color]: " + this.Const.UI.getColorizedEntityName(_actor) + " loses control at the end of the turn and swings at " + _count + " adjacent targets"
			);

			this.Tactical.EventLog.log(text);
		}
		catch (e)
		{
		}
	}
});
