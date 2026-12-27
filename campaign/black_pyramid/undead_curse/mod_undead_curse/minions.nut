// ── Приспешники скелета: имена, «сумка», ступени ─────────────────────────────

// Пул имён (в духе Ram: Альбрехт, Дрейфус, Вацлав...). Берём наименее использованные, чтобы имена не повторялись часто (счётчики во флагах мира).
::UndeadCurse.getMinionNames <- function()
{
	return [
	::UndeadCurse.L("Albrecht", "Альбрехт", "阿尔布雷希特"), ::UndeadCurse.L("Dreyfus", "Дрейфус", "德雷福斯"), ::UndeadCurse.L("Wenzel", "Вацлав", "文策尔"), ::UndeadCurse.L("Meyer", "Мейер", "迈耶"), ::UndeadCurse.L("Kestler", "Кестлер", "凯斯特勒"), ::UndeadCurse.L("Brennan", "Бреннан", "布伦南"), ::UndeadCurse.L("Cornelius", "Корнелиус", "科尔内利乌斯"), ::UndeadCurse.L("Hartmann", "Хартман", "哈特曼"), ::UndeadCurse.L("Brandt", "Брандт", "布兰特"), ::UndeadCurse.L("Stein", "Штейн", "施泰因"),
	::UndeadCurse.L("Weiss", "Вайсс", "魏斯"), ::UndeadCurse.L("Ulrich", "Ульрих", "乌尔里希"), ::UndeadCurse.L("Ortlieb", "Ортлиб", "奥特利布"), ::UndeadCurse.L("Berg", "Берг", "贝格"), ::UndeadCurse.L("Gunther", "Гюнтер", "君特"), ::UndeadCurse.L("Brokk", "Брокк", "布洛克"), ::UndeadCurse.L("Anselm", "Ансельм", "安塞尔姆"), ::UndeadCurse.L("Gottfried", "Готфрид", "戈特弗里德"), ::UndeadCurse.L("Leopold", "Леопольд", "利奥波德"), ::UndeadCurse.L("Reinhard", "Рейнхард", "莱因哈德"),
	::UndeadCurse.L("Siegmund", "Зигмунд", "齐格蒙德"), ::UndeadCurse.L("Volker", "Фолькер", "福尔克"), ::UndeadCurse.L("Eberhard", "Эберхард", "埃伯哈德"), ::UndeadCurse.L("Helmut", "Хельмут", "赫尔穆特"), ::UndeadCurse.L("Konrad", "Конрад", "康拉德"), ::UndeadCurse.L("Thaddeus", "Таддеус", "撒迪厄斯"), ::UndeadCurse.L("Lambert", "Ламберт", "兰伯特"), ::UndeadCurse.L("Wendel", "Вендель", "温德尔"), ::UndeadCurse.L("Rupert", "Руперт", "鲁珀特"), ::UndeadCurse.L("Dietrich", "Дитрих", "迪特里希")
];
}

::UndeadCurse.pickMinionName <- function()
{
	local names = ::UndeadCurse.getMinionNames();
	local min = 999999, candidates = [];
	foreach (i, name in names)
	{
		local key = "uc.MinionName." + i;
		local used = ::World.Flags.has(key) ? ::World.Flags.getAsInt(key) : 0;
		if (used < min) { min = used; candidates = [i]; }
		else if (used == min) candidates.push(i);
	}
	local idx = ::MSU.Array.rand(candidates);
	::World.Flags.set("uc.MinionName." + idx, min + 1);
	return names[idx];
}

// Ступень по опыту: опыт = пережитые бои + убийства.
// Уровень приспешника — по числу боёв, в которых он побывал (поле MinionXP = «бои»): 20 → 2, 50 → 3, 100 → 4.
::UndeadCurse.getMinionTier <- function( _battles )
{
	local t = ::UndeadCurse.Const.Skeleton.MinionLevelBattles;
	local level = 1;
	foreach (i, need in t) if (_battles >= need) level = i + 2;
	return level;
}

// Ветки оружия Reforged: на 4-м уровне приспешник получает все перки ветки того оружия, что у него в руках.
::UndeadCurse.Const.WeaponGroups <- [
	[::Const.Items.WeaponType.Axe, "pg.rf_axe"], [::Const.Items.WeaponType.Cleaver, "pg.rf_cleaver"],
	[::Const.Items.WeaponType.Dagger, "pg.rf_dagger"], [::Const.Items.WeaponType.Flail, "pg.rf_flail"],
	[::Const.Items.WeaponType.Hammer, "pg.rf_hammer"], [::Const.Items.WeaponType.Mace, "pg.rf_mace"],
	[::Const.Items.WeaponType.Polearm, "pg.rf_polearm"], [::Const.Items.WeaponType.Spear, "pg.rf_spear"],
	[::Const.Items.WeaponType.Sword, "pg.rf_sword"]
];

::UndeadCurse.addPerkByID <- function( _e, _perkID )
{
	if (_e.getSkills().hasSkill(_perkID)) return;
	local def = ::Const.Perks.findById(_perkID);
	if (def == null) return;
	try { _e.getSkills().add(::new(def.Script)); } catch (err) { ::logWarning("[UC] перк приспешника " + _perkID + ": " + err); }
}

// Уровень приспешника: характеристики задаются целиком (таблица MinionLevels), броня и перки по уровню:
// 2 — Ловкач и лёгкая броня (как у Auxiliary, без шлема); 3 — Колосс, Стальной лоб, броня ~80;
// 4 — все перки ветки Reforged того оружия, что в руках.
::UndeadCurse.applyMinionLevel <- function( _e, _level )
{
	local c = ::UndeadCurse.Const.Skeleton;
	local lv = ::Math.max(1, ::Math.min(_level, c.MinionLevels.len()));
	local stats = c.MinionLevels[lv - 1];
	local b = _e.getBaseProperties();
	b.Hitpoints = stats.HP;
	b.MeleeSkill = stats.Melee;
	b.MeleeDefense = stats.MeleeDef;
	b.RangedDefense = stats.RangedDef;
	b.Initiative = stats.Init;

	local items = _e.getItems();
	local armor = c.MinionArmor[lv - 1];
	if (armor != "" && items.getItemAtSlot(::Const.ItemSlot.Body) == null)
		try { items.equip(::new(armor)); } catch (err) { ::logWarning("[UC] броня приспешника: " + err); }

	if (lv >= 2) ::UndeadCurse.addPerkByID(_e, "perk.nimble");
	if (lv >= 3) { ::UndeadCurse.addPerkByID(_e, "perk.colossus"); ::UndeadCurse.addPerkByID(_e, "perk.steel_brow"); }
	if (lv >= 4)
	{
		local weapon = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
		if (weapon != null)
			foreach (pair in ::UndeadCurse.Const.WeaponGroups)
			{
				if (!weapon.isWeaponType(pair[0])) continue;
				local group = ::DynamicPerks.PerkGroups.findById(pair[1]);
				if (group != null)
					foreach (row in group.getTree())
						foreach (perkID in row) ::UndeadCurse.addPerkByID(_e, perkID);
				break;
			}
	}
	_e.getSkills().update();
	_e.setHitpoints(_e.getHitpointsMax());
}

// «Сумка» — это настоящие предметы «Мешок с костями» (uc_bone_bag_item) в слотах сумки бойца.
::UndeadCurse.getBagItems <- function( _actor )
{
	local ret = [];
	foreach (item in _actor.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
		if (item != null && item.getID() == "misc.uc_bone_bag") ret.push(item);
	return ret;
}

// Данные мешков (для тултипов и сценок): [{ Name, XP, Weapon, Item }]
::UndeadCurse.getBag <- function( _actor )
{
	local ret = [];
	foreach (item in ::UndeadCurse.getBagItems(_actor))
		ret.push({ Name = item.getMinionName(), XP = item.getMinionXP(), Weapon = item.getMinionWeapon(), Item = item });
	return ret;
}

::UndeadCurse.makeBagItem <- function( _name, _xp, _weapon )
{
	local item = ::new("scripts/items/misc/uc_bone_bag_item");
	item.setMinion(_name, _xp, _weapon);
	return item;
}

::UndeadCurse.removeBagItem <- function( _actor, _item )
{
	_actor.getItems().removeFromBag(_item);   // ванильный item_container: сам вызовет onRemovedFromBag
}

// Пересоздать кнопки «Призвать» (например, если брат стал скелетом, когда мешки уже лежали в сумке).
::UndeadCurse.syncSummonSkills <- function( _actor )
{
	foreach (item in ::UndeadCurse.getBagItems(_actor))
	{
		item.clearSkills();
		item.onPutIntoBag();
	}
}

// Переезд со старой «сумки во флагах» (до 0.24): каждый приспешник становится мешком — в сумку, а не влез — в обоз.
::UndeadCurse.migrateFlagBag <- function( _actor )
{
	local flags = _actor.getFlags();
	if (!flags.has("uc.Bag.Count")) return;
	local n = flags.getAsInt("uc.Bag.Count");
	for (local i = 0; i < n; i++)
	{
		local k = "uc.Bag." + i + ".";
		local item = ::UndeadCurse.makeBagItem(flags.has(k + "Name") ? flags.get(k + "Name") : ::UndeadCurse.L("Skeleton", "Скелет", "骷髅"),
			flags.has(k + "XP") ? flags.getAsInt(k + "XP") : 0, flags.has(k + "Weapon") ? flags.get(k + "Weapon") : "");
		if (_actor.getItems().hasEmptySlot(::Const.ItemSlot.Bag)) _actor.getItems().addToBag(item);
		else ::UndeadCurse.toStash(item);	// сверх лимита, не теряется
		foreach (f in ["Name", "XP", "Weapon"]) if (flags.has(k + f)) flags.remove(k + f);
	}
	flags.remove("uc.Bag.Count");
}

// Сколько скелет держит на поле одновременно (приспешники + поднятые братья): 1, Власть Могилы +1,
// Жатва душ +2 — только пока накоплено 3 заряда душ.
::UndeadCurse.getMinionLimit <- function( _owner )
{
	local skills = _owner.getSkills();
	local c = ::UndeadCurse.Const.Skeleton;
	return c.ControlBase + (skills.hasSkill("perk.uc_dominion") ? c.ControlDominion : 0) + (::UndeadCurse.isSoulHarvestFull(_owner) ? c.ControlSoulHarvest : 0);
}

// Все, кого скелет держит на поле: приспешники и поднятые им братья-скелеты.
::UndeadCurse.getMinionsOnField <- function( _owner, _includeShells = true )
{
	local ret = [];
	if (!::Tactical.isActive()) return ret;
	local id = _owner.getID();
	foreach (e in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
	{
		if (e == null || !e.isAlive()) continue;
		local f = e.getFlags();
		if (!f.has("uc.MinionOwner") || f.getAsInt("uc.MinionOwner") != id) continue;
		if (f.has("uc.Minion") || (_includeShells && f.has("uc.FallenShell"))) ret.push(e);
	}
	return ret;
}

// Снаряжение приспешника: всегда голый скелет со своим оружием; уровень растит характеристики и даёт перки
// соответствующего уровня (assignRandomEquipment ванили / Reforged / Hardened).
// С Властью Могилы: ветхий круглый щит при каждом вызове, если оружие не двуручное, и охрана.
::UndeadCurse.equipMinion <- function( _e, _owner, _tier, _weaponScript )
{
	// Всегда своё оружие (то, с которым встал впервые); рост — через характеристики и перки, не через броню.
	local items = _e.getItems();
	items.clear();
	if (_weaponScript != "")
	{
		try { items.equip(::new(_weaponScript)); } catch (err) { ::logWarning("[UC] оружие приспешника: " + err); }
	}

	local offhand = items.getItemAtSlot(::Const.ItemSlot.Offhand);
	if (offhand != null && offhand.isItemType(::Const.Items.ItemType.Shield)) { items.unequip(offhand); }

	if (_owner.getSkills().hasSkill("perk.uc_dominion"))
	{
		local weapon = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
		if ((weapon == null || !weapon.isItemType(::Const.Items.ItemType.TwoHanded)) && items.getItemAtSlot(::Const.ItemSlot.Offhand) == null)
			items.equip(::new(::UndeadCurse.Const.Skeleton.MinionShield));   // всегда ветхий круглый; разбили — до конца боя без щита
		local guard = ::new("scripts/skills/special/rf_bodyguard");
		_e.getSkills().add(guard);
		guard.setVIP(_owner);
	}

	try { _e.getAIAgent().addBehavior(::new("scripts/ai/tactical/behaviors/ai_pickup_weapon")); } catch (err) {}
	::UndeadCurse.applyMinionLevel(_e, _tier);
}

// Общая часть спавна приспешника на клетке.
::UndeadCurse.spawnMinionEntity <- function( _owner, _tile, _tier, _name, _xp )
{
	::Const.Movement.AnnounceDiscoveredEntities = false;
	local e = ::Tactical.spawnEntity(::UndeadCurse.Const.Skeleton.MinionScript, _tile.Coords.X, _tile.Coords.Y);
	::Const.Movement.AnnounceDiscoveredEntities = true;
	if (e == null) return null;
	e.setFaction(::Const.Faction.PlayerAnimals);
	e.m.Name = _name;
	e.getFlags().add("uc.Minion");
	e.getFlags().set("uc.MinionOwner", _owner.getID());
	e.getFlags().set("uc.MinionXP", _xp);
	return e;
}

// Конец боя: выжившие приспешники (не братья-скелеты) становятся «Мешками с костями» в свободных слотах сумки
// своего скелета — старшие по уровню первыми. Не влез — рассыпается.
::UndeadCurse.storeMinionsAfterBattle <- function()
{
	foreach (owner in ::World.getPlayerRoster().getAll())
	{
		if (!owner.getSkills().hasSkill("actives.uc_raise_dead")) continue;
		local survivors = [];
		foreach (e in ::UndeadCurse.getMinionsOnField(owner, false))
		{
			local weapon = e.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
			survivors.push({ Name = e.getName(), XP = e.getFlags().getAsInt("uc.MinionXP") + 1,
				Weapon = weapon != null ? ::IO.scriptFilenameByHash(weapon.ClassNameHash) : "" });
		}
		survivors.sort(@(_a, _b) ::UndeadCurse.getMinionTier(_b.XP) <=> ::UndeadCurse.getMinionTier(_a.XP));
		foreach (m in survivors)
		{
			// Только в сумку своего скелета; в обоз — никогда. Нет места — рассыпается навсегда.
			local ok = false;
			if (owner.getItems().hasEmptySlot(::Const.ItemSlot.Bag))
				ok = owner.getItems().addToBag(::UndeadCurse.makeBagItem(m.Name, m.XP, m.Weapon));
			::logInfo("[UC bag] " + m.Name + (ok ? " ложится в сумку " + owner.getName() : " рассыпается: в сумке " + owner.getName() + " нет места"));
		}
	}
}

// Разбитый приспешник: на его трупе остаются имя и бои, сниженные на уровень. Поднять его снова — тот же скелет,
// но на уровень ниже (1-й уровень остаётся 1-м, бои обнуляются).
::UndeadCurse.demoteBattles <- function( _battles )
{
	local level = ::UndeadCurse.getMinionTier(_battles);
	if (level <= 2) return 0;
	return ::UndeadCurse.Const.Skeleton.MinionLevelBattles[level - 3];
}

::UndeadCurse.MH.hook("scripts/entity/tactical/actor", function(q) {
	q.onDeath = @(__original) function( _killer, _skill, _tile, _fatalityType )
	{
		__original(_killer, _skill, _tile, _fatalityType);
		if (!this.getFlags().has("uc.Minion") || _tile == null) return;
		local corpse = _tile.Properties.get("Corpse");
		if (corpse == null) return;
		local data = { Name = this.getName(), Battles = ::UndeadCurse.demoteBattles(this.getFlags().getAsInt("uc.MinionXP")) };
		if ("UC_Minion" in corpse) corpse.UC_Minion = data; else corpse.UC_Minion <- data;
	}
});

::UndeadCurse.isSoulHarvestFull <- function( _actor )
{
	local h = _actor.getSkills().getSkillByID("perk.uc_soul_harvest");
	return h != null && h.isFull();
}
