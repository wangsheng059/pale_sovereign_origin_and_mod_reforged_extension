// Beastmaster hide-in-Houndmaster + draft serialisation
::AC.HooksMod.hook("scripts/skills/backgrounds/houndmaster_background", function(q)
{
	q.applyBeastmasterModification <- function()
	{
		this.m.ID = "background.companions_beastmaster";
		this.m.Name = "驯兽师";
		this.m.Icon = "ui/backgrounds/background_beastmaster_ac.png";
		this.m.BackgroundDescription = "驯兽师擅长驯养各种野兽。";
		this.m.GoodEnding = "虽然%name%的头衔是“驯兽师”，但对他来说，野兽绝不仅仅是‘野兽’，它们是他生命中最忠实的朋友。离开战团后，他发现了一种根据贵族需求量身培育动物的巧妙方法。想要一头凶猛的野兽看家护院？他能做到。想要小巧可爱、适合孩子的东西？他也能做到。这位前佣兵如今靠着自己热爱的事业——与野兽打交道——赚取了惊人的收入。";
		this.m.BadEnding = "对别人来说不过是野兽，对%name%而言却是忠诚的伙伴。离开战团后，这位驯兽师去为贵族效力。不幸的是，他拒绝让数百头野兽被当作战斗先锋，为了一时的战术优势而白白送死。他因“叛徒思想”被处以绞刑。";
		this.m.HiringCost = 100;
		this.m.DailyCost = 21;
		this.m.Excluded = [
			"trait.fear_beasts",
			"trait.hate_beasts",
			"trait.craven",
			"trait.dastard",
			"trait.fainthearted",
			"trait.insecure",
			"trait.ailing",
			"trait.bleeder",
			"trait.tiny",
			"trait.fragile",
			"trait.asthmatic",
			"trait.clubfooted",
			"trait.clumsy",
			"trait.cocky"
		];
		this.m.ExcludedTalents = [
			this.Const.Attributes.RangedSkill,
			this.Const.Attributes.RangedDefense
		];
		this.m.Titles = [
			"驯兽师",
			"驯兽人"
		];
		this.m.Faces = this.Const.Faces.AllMale;
		this.m.Hairs = this.Const.Hair.UntidyMale;
		this.m.HairColors = this.Const.HairColors.All;
		this.m.Beards = this.Const.Beards.Untidy;
		this.m.Bodies = this.Const.Bodies.AllMale;
		this.m.IsLowborn = false;
		this.m.Level = this.Math.rand(1, 3);
	}

	// Beastmaster conversion lives here, not on player.setStartValuesEx.
	// mod_modular_vanilla *replaces* setStartValuesEx without calling __original,
	// which would silently drop a player-side wrap. onAdded is uncontested and
	// runs from Skills.add(background) inside every setStartValuesEx path
	// (vanilla and modular_vanilla), before attributes/equipment are built.
	q.onAdded = @(__original) function()
	{
		if (this.m.IsNew && this.m.ID == "background.houndmaster")
		{
			if (!(("State" in this.Tactical) && this.Tactical.State != null && this.Tactical.State.isScenarioMode()))
			{
				local town = null;
				if (("State" in this.World) && this.World.State != null)
					town = this.World.State.getCurrentTown();

				if (town != null && ("AC_isBeastmasterTown" in town) && town.AC_isBeastmasterTown())
					this.applyBeastmasterModification();
			}
		}

		__original();
	}

	// D10: match tooltip entries by id, not fixed array indices.
	q.getTooltip = @(__original) function()
	{
		local tooltip = __original();
		local insertAt = tooltip.len();

		foreach (i, entry in tooltip)
		{
			if (("id" in entry) && entry.id == 14)
			{
				entry.text = "此角色释放的伙伴会以“自信”士气开始战斗。";
				insertAt = i + 1;
				break;
			}
		}

		tooltip.insert(insertAt, { id = 4, type = "text", icon = "ui/icons/xp_received.png", text = "此角色驯养的伙伴获得更多经验。" });

		if (this.m.ID == "background.companions_beastmaster")
		{
			tooltip.insert(insertAt + 1, { id = 5, type = "text", icon = "ui/icons/special.png", text = "驯服野兽的成功率更高。" });
		}

		return tooltip;
	}

	q.onBuildDescription = @(__original) function()
	{
		if (this.m.ID == "background.companions_beastmaster")
		{
			return "{对野兽的喜爱，始于%name%的父亲在一次射击比赛中赢下的一条大蛇。 | 当一头恐狼从熊口下救了他之后，%name%便把一生都献给了各种各样的野兽。 | 看到一只蛛魔击退了一个想抢劫的人，%name%对野兽的喜爱与日俱增。 | 年轻时以猎鸟为乐的%name%，很快就见识到了训练有素的野兽所具有的荣誉感、忠诚与精湛技艺。 | 曾被野生鬣狗咬伤后，%name%通过学习驯服它们来直面自己对野兽的恐惧。} {这位驯兽师曾为当地领主效力多年。在领主仅仅为了取乐而打死他的一头驯化后的野兽后，他放弃了这份差事。 | 凭借训练野生动物的敏捷身手，这位驯兽师带着他的驯化后的野兽做起了利润丰厚的巡回表演。 | 此人在野兽搏斗巡回赛中赚了大钱，他的驯化后的野兽以服从命令、放出后凶猛无比而闻名。 | 受执法者雇佣，这位驯兽师用他嗅觉灵敏的驯化后的野兽追捕了许多罪犯。 | 受当地领主驱使，这位驯兽师的许多驯化后的野兽最终都上了战场。 | 多年来，这位驯兽师用他的驯化后的野兽帮助孤儿和残疾人士振作精神。} {不过现在，%name%想要换个行当。 | 听说佣兵的报酬后，%name%决定试着做一名佣兵。 | 一名佣兵来找他买下一头野兽，这反而让%name%对亲自当佣兵更感兴趣了。 | 厌倦了为这个或那个目的训练动物，%name%想训练一下自己，去干……嗯，这个或那个目的。 | 一个有趣的人选，你只能希望%name%像他曾经统御的野兽一样忠诚。}";
		}
		else
		{
			return __original();
		}
	}

	q.onChangeAttributes = @(__original) function()
	{
		if (this.m.ID == "background.companions_beastmaster")
		{
			local c = {
				Hitpoints = [10, 5],
				Bravery = [10, 10],
				Stamina = [10, 5],
				MeleeSkill = [0, 0],
				RangedSkill = [0, 0],
				MeleeDefense = [6, 6],
				RangedDefense = [0, 0],
				Initiative = [10, 5]
			};
			return c;
		}
		else
		{
			return __original();
		}
	}

	q.onAddEquipment = @(__original) function()
	{
		if (this.m.ID == "background.companions_beastmaster")
		{
			local items = this.getContainer().getActor().getItems();

			///// mainhand
			local r = this.Math.rand(1, 3);
			if (r == 1)
			{
				local rr;
				if (this.Const.DLC.Wildmen)
				{
					rr = this.Math.rand(1, 2);
				}
				else
				{
					rr = this.Math.rand(1, 1);
				}

				if (rr == 1)
				{
					items.equip(this.new("scripts/items/weapons/battle_whip"));
				}
				else if (rr == 2)
				{
					items.equip(this.new("scripts/items/weapons/barbarians/thorned_whip"));
				}
			}
			else
			{
				local rr;
				if (this.Const.DLC.Wildmen)
				{
					rr = this.Math.rand(1, 20);
				}
				else
				{
					rr = this.Math.rand(1, 15);
				}

				if (rr == 1)
				{
					items.equip(this.new("scripts/items/weapons/dagger"));
				}
				else if (rr == 2)
				{
					items.equip(this.new("scripts/items/weapons/shortsword"));
				}
				else if (rr == 3)
				{
					items.equip(this.new("scripts/items/weapons/falchion"));
				}
				else if (rr == 4)
				{
					items.equip(this.new("scripts/items/weapons/bludgeon"));
				}
				else if (rr == 5)
				{
					items.equip(this.new("scripts/items/weapons/morning_star"));
				}
				else if (rr == 6)
				{
					items.equip(this.new("scripts/items/weapons/militia_spear"));
				}
				else if (rr == 7)
				{
					items.equip(this.new("scripts/items/weapons/boar_spear"));
				}
				else if (rr == 8)
				{
					items.equip(this.new("scripts/items/weapons/hatchet"));
				}
				else if (rr == 9)
				{
					items.equip(this.new("scripts/items/weapons/hand_axe"));
				}
				else if (rr == 10)
				{
					items.equip(this.new("scripts/items/weapons/reinforced_wooden_flail"));
				}
				else if (rr == 11)
				{
					items.equip(this.new("scripts/items/weapons/flail"));
				}
				else if (rr == 12)
				{
					items.equip(this.new("scripts/items/weapons/butchers_cleaver"));
				}
				else if (rr == 13)
				{
					items.equip(this.new("scripts/items/weapons/scramasax"));
				}
				else if (rr == 14)
				{
					items.equip(this.new("scripts/items/weapons/pickaxe"));
				}
				else if (rr == 15)
				{
					items.equip(this.new("scripts/items/weapons/military_pick"));
				}
				else if (rr == 16)
				{
					items.equip(this.new("scripts/items/weapons/barbarians/claw_club"));
				}
				else if (rr == 17)
				{
					items.equip(this.new("scripts/items/weapons/barbarians/crude_axe"));
				}
				else if (rr == 18)
				{
					items.equip(this.new("scripts/items/weapons/barbarians/axehammer"));
				}
				else if (rr == 19)
				{
					items.equip(this.new("scripts/items/weapons/barbarians/antler_cleaver"));
				}
				else if (rr == 20)
				{
					items.equip(this.new("scripts/items/weapons/barbarians/blunt_cleaver"));
				}
			}

			///// offhand
			r = this.Math.rand(1, 3);
			if (r == 1)
			{
				items.equip(this.new("scripts/items/tools/throwing_net"));
			}
			else
			{
				local rr = this.Math.rand(1, 2);
				if (rr == 1)
				{
					items.equip(this.new("scripts/items/shields/buckler_shield"));
				}
				else if (rr == 2)
				{
					items.equip(this.new("scripts/items/shields/wooden_shield"));
				}
			}

			///// helmet
			if (this.Const.DLC.Wildmen)
			{
				r = this.Math.rand(1, 6);
			}
			else
			{
				r = this.Math.rand(1, 4);
			}

			if (r == 1)
			{
				items.equip(this.new("scripts/items/helmets/mouth_piece"));
			}
			else if (r == 2)
			{
				items.equip(this.new("scripts/items/helmets/open_leather_cap"));
			}
			else if (r == 3)
			{
				items.equip(this.new("scripts/items/helmets/full_leather_cap"));
			}
			else if (r == 4)
			{
				items.equip(this.new("scripts/items/helmets/rusty_mail_coif"));
			}
			else if (r == 5)
			{
				items.equip(this.new("scripts/items/helmets/barbarians/leather_headband"));
			}
			else if (r == 6)
			{
				items.equip(this.new("scripts/items/helmets/barbarians/bear_headpiece"));
			}

			///// armor
			if (this.Const.DLC.Wildmen)
			{
				r = this.Math.rand(1, 10);
			}
			else
			{
				r = this.Math.rand(1, 5);
			}

			if (r == 1)
			{
				items.equip(this.new("scripts/items/armor/ragged_surcoat"));
			}
			else if (r == 2)
			{
				items.equip(this.new("scripts/items/armor/blotched_gambeson"));
			}
			else if (r == 3)
			{
				items.equip(this.new("scripts/items/armor/padded_leather"));
			}
			else if (r == 4)
			{
				items.equip(this.new("scripts/items/armor/patched_mail_shirt"));
			}
			else if (r == 5)
			{
				items.equip(this.new("scripts/items/armor/worn_mail_shirt"));
			}
			else if (r == 6)
			{
				items.equip(this.new("scripts/items/armor/barbarians/thick_furs_armor"));
			}
			else if (r == 7)
			{
				items.equip(this.new("scripts/items/armor/barbarians/animal_hide_armor"));
			}
			else if (r == 8)
			{
				items.equip(this.new("scripts/items/armor/barbarians/reinforced_animal_hide_armor"));
			}
			else if (r == 9)
			{
				items.equip(this.new("scripts/items/armor/barbarians/scrap_metal_armor"));
			}
			else if (r == 10)
			{
				items.equip(this.new("scripts/items/armor/barbarians/hide_and_bone_armor"));
			}
		}
		else
		{
			__original();
		}
	}

	q.serializeRawDescription <- function()
	{
		if (this.m.ID == "background.companions_beastmaster")
		{
			local cloneRawDescription = this.m.RawDescription;
			local serializedRawDescription = cloneRawDescription + "\nmod_AC=Beastmaster";
			return serializedRawDescription;
		}

		return this.m.RawDescription;
	}

	q.deserializeRawDescription <- function(_rd)
	{
		local nameMod = "\nmod_AC=Beastmaster";
		local findMod = _rd.find(nameMod);
		if (findMod != null)
		{
			local slicedRaw = _rd.slice(0, findMod);
			this.m.RawDescription = slicedRaw;
			this.applyBeastmasterModification();
		}
		else
		{
			this.m.RawDescription = _rd;
		}
	}

	q.onSerialize <- function(_out)
	{
		this.skill.onSerialize(_out);
		_out.writeString(this.m.Description);
		_out.writeString(this.serializeRawDescription());
		_out.writeU8(this.m.Level);
		_out.writeBool(this.m.IsNew);
		_out.writeF32(this.m.DailyCostMult);
	}

	q.onDeserialize <- function(_in )
	{
		this.skill.onDeserialize(_in);
		this.m.Description = _in.readString();
		this.deserializeRawDescription(_in.readString());
		this.m.Level = _in.readU8();
		this.m.IsNew = _in.readBool();

		if (_in.getMetaData().getVersion() >= 39)
		{
			this.m.DailyCostMult = _in.readF32();
		}
		else
		{
			this.m.DailyCostMult = 1.0;
		}
	}
});
