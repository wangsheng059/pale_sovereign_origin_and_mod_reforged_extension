this.barbarian_chosen_background <- this.inherit("scripts/skills/backgrounds/character_background", {
	m = {
		Tattoo = 0
	},
	function create()
	{
		this.character_background.create();
		this.m.ID = "background.nor_chosen";
		this.m.Name = "神选者";
		this.m.Icon = "ui/backgrounds/background_a1.png";
		this.m.BackgroundDescription = "这些战士将毕生献给北方诸神，以换取战场上神恩的眷顾。有时，他们也会投身佣兵战团，既为部族奔走，也借杀戮侍奉诸神。";
		this.m.GoodEnding = "%name% 终究成就了神选者的荣光。历经无数血战，他所侍奉的神明不断赐下异变，他也坦然接纳；当大限将至时，英灵殿敞开大门，热忱迎他归位。";
		this.m.BadEnding = "还能说些什么呢？屡遭屈辱败绩之后，%name% 再也配不上神明的垂青。失去赐福异变的他彻底癫狂，最终沦为自己最不齿的存在——一名堕落者。";
		this.m.HiringCost = 250;
		this.m.DailyCost = 28;
		this.m.Excluded = [
			"trait.weasel",
			"trait.hate_undead",
			"trait.night_blind",
			"trait.ailing",
			"trait.asthmatic",
			"trait.clubfooted",
			"trait.hesitant",
			"trait.loyal",
			"trait.tiny",
			"trait.fragile",
			"trait.clumsy",
			"trait.fainthearted",
			"trait.craven",
			"trait.bleeder",
			"trait.dastard",
			"trait.insecure",
			"trait.fat",
			"trait.short_sighted",
			"trait.fear_beasts",
			"trait.fear_undead",
			"trait.fear_greenskins"
		];
		this.m.ExcludedTalents = [
			this.Const.Attributes.RangedSkill
			this.Const.Attributes.RangedDefense
		];
		this.m.Titles = this.Const.Strings.BarbarianTitles;
		this.m.Faces = this.Const.Faces.WildMale;
		this.m.Hairs = this.Const.Hair.WildMale;
		this.m.HairColors = this.Const.HairColors.All;
		this.m.Beards = this.Const.Beards.WildExtended;
		this.m.Bodies = this.Const.Bodies.Muscular;
		this.m.Level = this.Math.rand(3, 5);
		this.m.IsCombatBackground = true;
	}

	function getTooltip()
	{
		return [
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
				id = 11
				type = "text",
				icon = "ui/icons/health.png",
				text = "[color=" + this.Const.UI.Color.PositiveValue + "]+3[/color] 生命值"
			},
			{
				id = 11
				type = "text",
				icon = "ui/icons/fatigue.png",
				text = "[color=" + this.Const.UI.Color.PositiveValue + "]+6[/color] 疲劳值上限"
			},
			{
				id = 11
				type = "text",
				icon = "ui/icons/bravery.png",
				text = "[color=" + this.Const.UI.Color.PositiveValue + "]+5[/color] 决心"
			},
			{
				id = 12,
				type = "text",
				icon = "ui/icons/damage_dealt.png",
				text = "造成更多的 [color=" + this.Const.UI.Color.PositiveValue + "]5%[/color] 近战伤害"
			}
		];
	}

	function onBuildDescription()
	{
		return "{%name% 便是世人所称的神选者——将性命献给北方某位古神、以期换取神赐异变的战士。%name% 原本只是一名寻常劫掠者，直到{某夜沉睡时一道阴暗低语在他脑海中响起，命他杀戮与劫掠 | 大白日里一道神谕之声突兀降临，命他遍战天下强者 | 天际显现神兆，指引他启程南下}。}";
	}

	function onAdded()
	{
		if (this.m.IsNew)
		{
			this.getContainer().getActor().setName(this.Const.Strings.BarbarianNames[this.Math.rand(0, this.Const.Strings.BarbarianNames.len() - 1)]);
		}

		this.character_background.onAdded();
	}

	function onSetAppearance()
	{
		local actor = this.getContainer().getActor();
		local tattoos = [
			3,
			4,
			5,
			6
		];

		if (this.Math.rand(1, 100) <= 66)
		{
			this.m.Tattoo = tattoos[this.Math.rand(0, tattoos.len() - 1)];
			local tattoo_body = actor.getSprite("tattoo_body");
			local body = actor.getSprite("body");
			tattoo_body.setBrush("tattoo_0" + this.m.Tattoo + "_" + body.getBrush().Name);
			tattoo_body.Visible = true;
		}

		if (this.Math.rand(1, 100) <= 66)
		{
			local tattoo_head = actor.getSprite("tattoo_head");
			tattoo_head.setBrush("tattoo_0" + tattoos[this.Math.rand(0, tattoos.len() - 1)] + "_head");
			tattoo_head.Visible = true;
		}
	}

	function updateAppearance()
	{
		local actor = this.getContainer().getActor();
		local tattoo_body = actor.getSprite("tattoo_body");

		if (tattoo_body.HasBrush)
		{
			local body = actor.getSprite("body");
			tattoo_body.setBrush("tattoo_0" + this.m.Tattoo + "_" + body.getBrush().Name);
		}
	}

	function onChangeAttributes()
	{
		local c = {
			Hitpoints = [
				15,
				17
			],
			Bravery = [
				8,
				3
			],
			Stamina = [
				15,
				12
			],
			MeleeSkill = [
				15,
				10
			],
			RangedSkill = [
				0,
				0
			],
			MeleeDefense = [
				2,
				4
			],
			RangedDefense = [
				0,
				-3
			],
			Initiative = [
				5,
				0
			]
		};
		return c;
	}

	function onAddEquipment()
	{
		local items = this.getContainer().getActor().getItems();

		local weapons = [
			"weapons/barbarians/skull_hammer",
			"weapons/barbarians/heavy_rusty_axe",
			"weapons/barbarians/rusty_warblade"];

		items.equip(this.new("scripts/items/" + weapons[this.Math.rand(0, weapons.len() - 1)]));

		local armours = [
			"armor/barbarians/thick_plated_barbarian_armor",
			"armor/barbarians/heavy_iron_armor"];

		items.equip(this.new("scripts/items/" + armours[this.Math.rand(0, armours.len() - 1)]));

		local helmets = [
			"helmets/barbarians/crude_faceguard_helmet",
			"helmets/barbarians/heavy_horned_plate_helmet"];

		items.equip(this.new("scripts/items/" + helmets[this.Math.rand(0, helmets.len() - 1)]));
	}

	function onUpdate( _properties )
	{
		_properties.Hitpoints += 3;
		_properties.Bravery += 5;
		_properties.Stamina += 6;
		_properties.MeleeDamageMult += 0.05;
		this.character_background.onUpdate(_properties);
	}

	function onSerialize( _out )
	{
		this.character_background.onSerialize(_out);
		_out.writeU8(this.m.Tattoo);
	}

	function onDeserialize( _in )
	{
		this.character_background.onDeserialize(_in);
		this.m.Tattoo = _in.readU8();
	}

});
