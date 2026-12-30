// 配件兄弟 × 潘多拉的嗜好 兼容补丁
// 1. 驯服潘多拉的冠军野兽后，宠物保留冠军加成（以“冠军”特质存储，放出时生效）。
// 2. 恐惧战狼接入配件兄弟的宠物系统（等级、特质、属性成长、存档）。
// 3. 用宠物制作恐惧战狼时，继承原宠物的名字、等级、经验、成长属性和后天特质。
// 4. 重铸的地狱犬可以驯服（新宠物种类）。
// 5. 修复北境扩张的冰原狼白灵（原名 Ghost；接入配件兄弟宠物系统，仍只有驯狼者能装备）。
// 6. 德鲁伊召唤的野兽按德鲁伊等级成长，并随机获得配件兄弟的宠物特质。
// 7. 特质池新增 5 个通用重铸特技，以及按野兽种类的专属特技（1.2.1 起在 11 级一次性获得）。
// 8. 装了重铸时战狼也接入配件兄弟宠物系统，并补回重铸、潘多拉给战狼的加成（1.2.2）。
// 9. 重铸经验：有主人的宠物造成的伤害记到主人名下，宠物击杀时兄弟拿到完整经验（1.2.3）。

::AC_PH_Compat <- {
	ID = "mod_ac_ph_compat",
	Version = "1.2.7",
	Name = "配件兄弟×潘多拉兼容补丁",
	PetHpMult = 1.0,
	DefaultStatPenaltyPct = 20,
	// Fixed order strictly appended after BPBossOrder in Const.Companions.SerializeQuirks (indices 96..106) so existing save indices never shift.
	PermanentInjuries = [
		["injury.missing_nose",        "scripts/skills/injury_permanent/missing_nose_injury"],
		["injury.missing_eye",         "scripts/skills/injury_permanent/missing_eye_injury"],
		["injury.missing_ear",         "scripts/skills/injury_permanent/missing_ear_injury"],
		["injury.brain_damage",        "scripts/skills/injury_permanent/brain_damage_injury"],
		["injury.traumatized",         "scripts/skills/injury_permanent/traumatized_injury"],
		["injury.broken_knee",         "scripts/skills/injury_permanent/broken_knee_injury"],
		["injury.weakened_heart",      "scripts/skills/injury_permanent/weakened_heart_injury"],
		["injury.collapsed_lung_part", "scripts/skills/injury_permanent/collapsed_lung_part_injury"],
		["injury.missing_finger",      "scripts/skills/injury_permanent/missing_finger_injury"],
		["injury.maimed_foot",         "scripts/skills/injury_permanent/maimed_foot_injury"],
		["injury.broken_elbow_joint",  "scripts/skills/injury_permanent/broken_elbow_joint_injury"]
	]
};

::include("mod_ac_ph_compat/pet_skills");
::include("mod_ac_ph_compat/flight_pet_entities");

::AC_PH_Compat.HooksMod <- ::Hooks.register(::AC_PH_Compat.ID, ::AC_PH_Compat.Version, ::AC_PH_Compat.Name);
::AC_PH_Compat.HooksMod.require("mod_AC", "mod_pandoras_hobby");

::AC_PH_Compat.HooksMod.queue([">mod_msu", ">mod_AC", ">mod_pandoras_hobby", ">mod_reforged", ">mod_druid", ">mod_north_expansion"], function()
{
	// Register pet permanent-injury toggle under Accessories Companions ("配件兄弟 -> 驯兽"), default ON.
	try
	{
		if (("AC" in ::getroottable()) && ::AC != null && ("Mod" in ::AC) && ::AC.Mod != null && ::AC.Mod.ModSettings != null)
		{
			local acPage = ::AC.Mod.ModSettings.getPage("General");
			if (acPage != null)
			{
				acPage.addBooleanSetting(
					"PetTamePermanentInjury",
					true,
					"驯服/驱役宠物随机永久伤",
					"开启时，通过「驯服」获得的野兽或亡灵宠物，以及通过「驱役亡灵」获得的亡灵宠物，均会随机附带 1 处永久伤（商店犬、合成狼、白灵与锁链单位不受影响；亡灵主宰起源可在亡者营地花费 8 点防腐尸骸移除）。关闭后新收服的宠物不再附带永久伤。"
				);
				acPage.addRangeSetting(
					"PetTameStatPenaltyPct",
					::AC_PH_Compat.DefaultStatPenaltyPct,
					0,
					30,
					1,
					"驯服/驱役宠物属性制约（%）",
					"出战时，对驯服的野生野兽（含地狱犬）及驯服/驱役的亡灵宠物削弱生命值以外的 7 项正值属性（近战技能、远程技能、近战防御、远程防御、主动值、决心、疲劳值上限；负值防御不受影响，伤害倍率与护甲不变；商店犬、合成狼、白灵与荒坟守卫/尸妖王不受影响）。设为 0 关闭，默认 20%。"
				);
			}
		}
	}
	catch (e)
	{
		::logError("mod_ac_ph_compat: 注册宠物永久伤设置失败: " + e);
	}

	::include("mod_ac_ph_compat/champions");
	::include("mod_ac_ph_compat/hooks");
	::include("mod_ac_ph_compat/hooks_more");
	if (::Hooks.hasMod("mod_reforged"))
		::include("mod_ac_ph_compat/xp_share");
});

// 配件兄弟的宠物库和特质表定义在 scripts/companions 下，要等全部脚本加载完才存在。
::AC_PH_Compat.HooksMod.queue([">mod_AC", ">mod_pandoras_hobby", ">mod_reforged"], function()
{
	::include("mod_ac_ph_compat/library");
	::include("mod_ac_ph_compat/beast_champion_cap");
	::include("mod_ac_ph_compat/flight_pets");
}, ::Hooks.QueueBucket.AfterHooks);
