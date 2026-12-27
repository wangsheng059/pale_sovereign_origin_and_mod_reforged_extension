// «Мешок с костями» — приспешник скелета как предмет. Лежит в сумке бойца или в обозе.
// В сумке у скелета с «Поднять мёртвого» даёт кнопку «Призвать: <имя>». Носить может кто угодно, призвать — только скелет.
// Продаётся за 0 (чтобы выкинуть лишних из обоза), не выпадает добычей.
this.uc_bone_bag_item <- this.inherit("scripts/items/item", {
	m = { MinionName = "", MinionXP = 0, MinionWeapon = "" },

	function create()
	{
		this.item.create();
		this.m.ID = "misc.uc_bone_bag";
		this.m.Name = ::UndeadCurse.L("Bag of Bones", "Мешок с костями", "骨袋");
		this.m.Description = ::UndeadCurse.L("A canvas sack stuffed tight with bones. Listen closely and you can hear them rattle softly inside — as if waiting to be called.", "Холщовый мешок, туго набитый костями. Если прислушаться, кости внутри тихо постукивают — будто ждут, когда их позовут.", "一个塞满骨头的帆布袋。仔细听，能听见里面的骨头轻轻碰撞，仿佛正等待着被召唤。");
		this.m.Icon = "misc/inventory_bag_of_bones.png";
		this.m.SlotType = ::Const.ItemSlot.Bag;
		this.m.ItemType = ::Const.Items.ItemType.Misc;
		this.m.IsAllowedInBag = true;     // ванильное поле item.nut (SlotType = Bag)
		this.m.IsDroppedAsLoot = false;
		this.m.IsSellable = true;         // продаётся за 0 — чтобы избавиться от лишних мешков
		this.m.Value = 0;
	}

	// Как ванильные предметы сумки: кладём — даём кнопку (addSkill), вынимаем — ванильный onRemovedFromBag
	// сам убирает её (clearSkills). Кнопка есть только у скелета с «Поднять мёртвого».
	function onPutIntoBag()
	{
		this.item.onPutIntoBag();
		local c = this.getContainer();
		if (c == null || c.getActor() == null || c.getActor().isNull()) return;
		if (!c.getActor().getSkills().hasSkill("actives.uc_raise_dead")) return;
		local skill = ::new("scripts/skills/actives/uc_summon_minion_skill");
		skill.m.ID = "actives.uc_summon_minion_" + this.getInstanceID();
		skill.m.Name = ::UndeadCurse.L("Summon: ", "Призвать: ", "召唤：") + this.m.MinionName;
		this.addSkill(skill);
	}

	function setMinion( _name, _xp, _weapon )
	{
		this.m.MinionName = _name;
		this.m.MinionXP = _xp;
		this.m.MinionWeapon = _weapon;
	}

	// Вес 5: четыре мешка в сумке — уже ощутимая ноша (у нежити вес режет и пул «здоровья-выносливости»).
	function getStaminaModifier() { return -::UndeadCurse.Const.Skeleton.BoneBagWeight; }

	// Звук как у костяной добычи Reforged (кости Hollenhund).
	function playInventorySound( _eventType )
	{
		::Sound.play("sounds/combat/armor_leather_impact_03.wav", ::Const.Sound.Volume.Inventory);
	}

	function getMinionName() { return this.m.MinionName; }
	function getMinionXP() { return this.m.MinionXP; }
	function getMinionWeapon() { return this.m.MinionWeapon; }
	function getMinionTier() { return ::UndeadCurse.getMinionTier(this.m.MinionXP); }

	function getName()
	{
		return this.m.MinionName == "" ? this.m.Name : ::UndeadCurse.L("Bag of Bones: ", "Мешок с костями: ", "骨袋：") + this.m.MinionName;
	}

	function getTooltip()
	{
		local tier = this.getMinionTier();
		local ret = [
			{ id = 1, type = "title", text = this.getName() },
			{ id = 2, type = "description", text = this.m.Description },
			{ id = 10, type = "text", icon = "ui/icons/special.png", text = ::UndeadCurse.L("Minion: ", "Приспешник: ", "骷髅随从：") + this.m.MinionName + ::UndeadCurse.L(", level ", ", уровень ", "，等级 ") + tier + ::UndeadCurse.L(" (battles: ", " (боёв: ", "（战斗次数：") + this.m.MinionXP + "）" }
		];
		if (this.m.MinionWeapon != "")
		{
			local weapon = null;
			try { weapon = ::new(this.m.MinionWeapon); } catch (err) {}
			if (weapon != null) ret.push({ id = 11, type = "text", icon = "ui/icons/melee_skill.png", text = ::UndeadCurse.L("Weapon: ", "Оружие: ", "武器：") + weapon.getName() });
		}
		local perks = ["", ::UndeadCurse.L("Nimble, light armor", "Ловкач, лёгкая броня", "灵巧、轻型护甲"), ::UndeadCurse.L("Nimble, Colossus, Steel Brow, ancient mail", "Ловкач, Колосс, Стальной лоб, древняя кольчуга", "灵巧、巨人、钢铁之眉、古代锁甲"), ::UndeadCurse.L("Nimble, Colossus, Steel Brow, ancient mail, all perks of its weapon group", "Ловкач, Колосс, Стальной лоб, древняя кольчуга, все перки своего оружия", "灵巧、巨人、钢铁之眉、古代锁甲，以及该武器类别的全部特技")];
		local st = ::UndeadCurse.Const.Skeleton.MinionLevels[::Math.min(tier, 4) - 1];
		ret.push({ id = 14, type = "text", icon = "ui/icons/special.png", text = ::UndeadCurse.L("Hitpoints ", "Здоровье ", "生命值 ") + st.HP + ::UndeadCurse.L(", melee skill ", ", атака ", "，近战技能 ") + st.Melee + ::UndeadCurse.L(", defense ", ", защита ", "，防御 ") + st.MeleeDef + " / " + st.RangedDef + ::UndeadCurse.L(", initiative ", ", инициатива ", "，主动值 ") + st.Init + (perks[::Math.min(tier, 4) - 1] != "" ? "；" + perks[::Math.min(tier, 4) - 1] : "") });
		ret.push({ id = 13, type = "text", icon = "ui/icons/fatigue.png",
			text = ::UndeadCurse.L("Weight: [color=", "Вес: [color=", "重量：[color=") + ::Const.UI.Color.NegativeValue + "]" + ::UndeadCurse.Const.Skeleton.BoneBagWeight + "[/color]" });
		ret.push({ id = 12, type = "hint", icon = "ui/icons/mouse_right_button.png", text = ::UndeadCurse.L("In a skeleton's bag it grants the Summon skill. Any brother can carry it", "В сумке у скелета даёт навык «Призвать». Носить может любой брат", "放在骷髅的背包中会提供“召唤”技能。任何兄弟都可以携带。") });
		return ret;
	}

	function onSerialize( _out )
	{
		this.item.onSerialize(_out);
		_out.writeString(this.m.MinionName);
		_out.writeU16(this.m.MinionXP);
		_out.writeString(this.m.MinionWeapon);
	}

	function onDeserialize( _in )
	{
		this.item.onDeserialize(_in);
		this.m.MinionName = _in.readString();
		this.m.MinionXP = _in.readU16();
		this.m.MinionWeapon = _in.readString();
	}
});
