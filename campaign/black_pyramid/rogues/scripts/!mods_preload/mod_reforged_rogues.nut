// =============================================================================
//  Reforged Rogues — late-game brigand archetypes for Hardened/Reforged
//  Entry point: registers the mod and queues loading of content files
// =============================================================================

::ReforgedRogues <- {
	ID       = "mod_reforged_rogues",
	Name     = "重铸恶徒（已合并黑色金字塔增强补丁）",
	Version  = "1.7.1",
	Const    = {},
};

::ReforgedRogues.HooksMod <- ::Hooks.register(::ReforgedRogues.ID, ::ReforgedRogues.Version, ::ReforgedRogues.Name);
// mod_hardened НЕ в require: мод работает и на связке Reforged + Augmenteds
// (без Hardened). Hardened-специфика (агент hd_nomad_ranged_agent, hd-перки)
// подстрахована фолбэками / tryAddPerk.
::ReforgedRogues.HooksMod.require([
	"mod_msu >= 1.2.6",
	"mod_reforged >= 0.7.23",
]);

// Лагеря/логова проходимее без удара по бродячим: во время createDefenders локации
// временно зажимаем мировой множитель до LocationScalingMax (по умолч. 2.0), а всё
// остальное (бродячие, контракты, наёмники) продолжает использовать глобальный
// WorldScalingMax из _config.nut. try/catch — на случай отсутствия Hardened.
try {
	::mods_hookExactClass("entity/world/location", function( cls ) {
		local __createDefenders = cls.createDefenders;
		cls.createDefenders = function()
		{
			if (!("Hardened" in ::getroottable()) || !("Global" in ::Hardened) || !("getWorldDifficultyMult" in ::Hardened.Global))
				return __createDefenders.call(this);
			local realMult = ::Hardened.Global.getWorldDifficultyMult;
			local cap = ("LocationScalingMax" in ::Hardened.Global) ? ::Hardened.Global.LocationScalingMax : 2.0;
			::Hardened.Global.getWorldDifficultyMult = function() { return ::Math.minf(realMult(), cap); };
			local ret;
			try { ret = __createDefenders.call(this); }
			catch (_e) { ::Hardened.Global.getWorldDifficultyMult = realMult; throw _e; }
			::Hardened.Global.getWorldDifficultyMult = realMult;
			return ret;
		}
	});
} catch (_e) {}

// ---------------------------------------------------------------------------
// Mod detection flags — populated in the queued hook below.
// ---------------------------------------------------------------------------
::ReforgedRogues.HasAugmenteds <- false;
::ReforgedRogues.HasElemental  <- false;
::ReforgedRogues.HasHardened   <- false;

// ---------------------------------------------------------------------------
// Hardened: где Hardened поставил свой перк в той же группе (на той же
// ступени) вместо перка Reforged, роль получает ОБА — Hardened должен
// усложнять игру. Без Hardened всё как в Reforged.
//   Tough:   Colossus + Survival Instinct (Hardened поставил его вместо Колосса, 1-я ступень)
// Остальные замены завязаны на снаряжение роли и сделаны в самих файлах ролей
// через applyHardenedPerks (Warden и One with the Shield у щитоносцев,
// Parry у бойцов с двумя одноручниками) и addPerkHD.
// Ветка метания в Hardened та же: Hybridization там называется Toolbox
// (Hardened перехватывает сам скрипт perk_rf_hybridization), Throwing Mastery,
// Opportunist — поэтому её перки выдаются без замены.
// ---------------------------------------------------------------------------
::ReforgedRogues.HardenedExtra <- {
	"scripts/skills/perks/perk_colossus" : "scripts/skills/perks/perk_rf_survival_instinct"
};

// Silently add a perk by script path. No-op if the script doesn't exist
// (e.g. when the originating mod is not installed) or the actor already has it.
// With Hardened, perks from HardenedExtra also bring their Hardened pair (unless _noExtra).
::ReforgedRogues.tryAddPerk <- function( _actor, _perkScript, _noExtra = false )
{
	// Gifted only hands out a level-up, which enemies do not have: adding it just threw an error into the log.
	if (_perkScript == "scripts/skills/perks/perk_gifted" && !::isKindOf(_actor, "player")) return false;
	// perk_hd_* belongs to the Hardened mod; without it every spawn logged "Failed to load script file".
	if (!::ReforgedRogues.HasHardened && typeof _perkScript == "string" && _perkScript.find("/perk_hd_") != null) return false;
	if (!_noExtra && ::ReforgedRogues.HasHardened && (_perkScript in ::ReforgedRogues.HardenedExtra))
		::ReforgedRogues.tryAddPerk(_actor, ::ReforgedRogues.HardenedExtra[_perkScript], true);
	try {
		local perk = ::new(_perkScript);
		if (_actor.m.Skills.hasSkill(perk.getID())) return false;
		_actor.m.Skills.add(perk);
		return true;
	} catch (_e) {
		return false;
	}
}

// Hardened, по снаряжению (вызывается из onSpawned, когда оружие уже надето):
//   щит           -> One with the Shield (Hardened поставил его в Shield вместо Duelist)
//                    и Warden (Hardened поставил его в Trained вместо Rotation);
//                    Rotation и прочее остаются
//   одноручник без щита (бойцы с двумя клинками) -> Parry (новый перк Swift в Hardened)
::ReforgedRogues.applyHardenedPerks <- function( _actor )
{
	if (!::ReforgedRogues.HasHardened) return;
	try
	{
		local main = _actor.getMainhandItem();
		local off = _actor.getOffhandItem();
		local hasShield = off != null && off.isItemType(::Const.Items.ItemType.Shield);
		if (hasShield)
		{
			::ReforgedRogues.tryAddPerk(_actor, "scripts/skills/perks/perk_hd_one_with_the_shield", true);
			::ReforgedRogues.tryAddPerk(_actor, "scripts/skills/perks/perk_hd_warden", true);
		}
		else if (main != null && main.isItemType(::Const.Items.ItemType.MeleeWeapon) && main.isItemType(::Const.Items.ItemType.OneHanded))
		{
			::ReforgedRogues.tryAddPerk(_actor, "scripts/skills/perks/perk_hd_parry", true);
		}
	}
	catch (e)
	{
		::logWarning("[Reforged Rogues] Hardened perks: " + e);
	}
}

// Hardened's perk if Hardened is installed, otherwise the Reforged one (or nothing).
::ReforgedRogues.addPerkHD <- function( _actor, _hardenedScript, _reforgedScript = null )
{
	if (::ReforgedRogues.HasHardened) return ::ReforgedRogues.tryAddPerk(_actor, _hardenedScript, true);
	if (_reforgedScript != null) return ::ReforgedRogues.tryAddPerk(_actor, _reforgedScript, true);
	return false;
}

// ---------------------------------------------------------------------------
// Внешний вид монахов: любая раса, лысые и безбородые; при желании татуировки.
// ---------------------------------------------------------------------------
::ReforgedRogues.setMonkAppearance <- function( _e )
{
	local C = ::Const;
	// Пул рас: northern (+asian через More Heads) всегда; arab/african/asian —
	// если установлен More Heads (эти пулы определяет он).
	local races = [];
	if ("Arab"      in C.Faces) races.push(["Arab",      C.HairColors.Southern]);
	if ("African"   in C.Faces) races.push(["African",   C.HairColors.Southern]);
	if ("AsianMale" in C.Faces) races.push(["AsianMale", C.HairColors.All]);
	races.push(["AllMale", C.HairColors.All]);
	local pick = races[::Math.rand(0, races.len() - 1)];
	_e.m.Faces      = C.Faces[pick[0]];
	_e.m.HairColors = pick[1];
	if ((pick[0] in C.Bodies) && C.Bodies[pick[0]].len() > 0)
	{
		_e.m.Bodies = C.Bodies[pick[0]];
		_e.m.Body   = ::Math.rand(0, _e.m.Bodies.len() - 1);
	}
	// Волосы/борода задаются валидными пулами (чтобы ролл не падал), но затем
	// скрываются в onInit -> все монахи лысые и безбородые.
	_e.m.Hairs      = C.Hair.UntidyMale;
	_e.m.Beards     = C.Beards.All;
	_e.m.BeardChance = 0;
}

::ReforgedRogues.finishMonkLook <- function( _e, _tattooed )
{
	// Лысые + безбородые: прячем спрайты волос и бороды.
	try { local h = _e.getSprite("hair");  if (h != null) h.Visible = false; } catch (_x) {}
	try { local b = _e.getSprite("beard"); if (b != null) b.Visible = false; } catch (_x) {}
	if (!_tattooed) return;
	// Татуировки по образцу варваров (тело + голова). Обёрнуто в try/catch:
	// если для конкретного тела нет ассета тату — просто не отрисуется, без краша.
	local t = [3, 4, 5, 6];
	try {
		local tb   = _e.getSprite("tattoo_body");
		local body = _e.getSprite("body");
		tb.setBrush("tattoo_0" + t[::Math.rand(0, t.len()-1)] + "_" + body.getBrush().Name);
		tb.Visible = true;
	} catch (_x) {}
	try {
		local th = _e.getSprite("tattoo_head");
		th.setBrush("tattoo_0" + t[::Math.rand(0, t.len()-1)] + "_head");
		th.Visible = true;
	} catch (_x) {}
}

::ReforgedRogues.equipMonkGarb <- function( _e, _headChance )
{
	// Тело (Hardened, conditionMax 10..20 — в пределах монашеской стойки), всегда.
	local bodies = ::MSU.Class.WeightedContainer([
		[2, "scripts/items/armor/tattered_sackcloth"],  // 10
		[3, "scripts/items/armor/linen_tunic"],          // 20
		[3, "scripts/items/armor/leather_wraps"],        // 20
		[1, "scripts/items/armor/sackcloth"],            // 20
	]);
	_e.m.Items.equip(::new(bodies.roll()));
	// Головной убор (Hardened, conditionMax 20..30), с шансом _headChance.
	if (::Math.rand(1, 100) > _headChance) return;
	local heads = ::MSU.Class.WeightedContainer([
		[3, "scripts/items/helmets/dark_cowl"],          // 30
		[2, "scripts/items/helmets/hood"],               // 30
		[2, "scripts/items/helmets/headscarf"],          // 20
		[1, "scripts/items/helmets/oriental/southern_head_wrap"], // 30
	]);
	_e.m.Items.equip(::new(heads.roll()));
}

// ---------------------------------------------------------------------------
// Ритуальные маски — акцент ТОЛЬКО для элитных монахов (Acolyte / Prior).
// 6 вариантов, все уже есть в игре. Пути правятся здесь, в одном месте.
// ВАЖНО: держи прочность масок ≤30, иначе надетая маска ломает монашескую
// стойку (отключает Qi/Spiritual Armor/Monastery Training) на этих 25%.
// equip обёрнут в try/catch: неверный путь -> маска просто не наденется.
// ---------------------------------------------------------------------------
// 4 скрипта = 6 визуалов (ritual_mask_pilgrim сам роллит 1 из 3 своих вариантов).
// pilgrim указан ×3, чтобы все 6 визуалов встречались примерно поровну.
// Прочность всех масок = 30 -> монашеская стойка остаётся активной.
::ReforgedRogues.RitualMasks <- [
	"scripts/items/helmets/ritual_mask_prior",
	"scripts/items/helmets/ritual_mask_mercy",
	"scripts/items/helmets/ritual_mask_acolyte",
	"scripts/items/helmets/ritual_mask_pilgrim",
	"scripts/items/helmets/ritual_mask_pilgrim",
	"scripts/items/helmets/ritual_mask_pilgrim",
];
::ReforgedRogues.equipRitualMask <- function( _e )
{
	local pool = ::ReforgedRogues.RitualMasks;
	if (pool.len() == 0) return;
	local path = pool[::Math.rand(0, pool.len() - 1)];
	try {
		_e.m.Items.equip(::new(path));
	} catch (_x) {
		::logWarning("[Reforged Rogues] ritual mask not found (проверь путь): " + path);
	}
}

// ---------------------------------------------------------------------------
// New AI Behavior slot: RRHeal (used by Hand of Mercy for Laying on Hands).
//
// Behaviors in BB look up m.Properties.BehaviorMult[m.ID] during evaluate().
// That means m.ID has to be an integer that exists in Const.AI.Behavior.ID,
// AND BehaviorMult has to be wide enough to index it.
//
// Order = 4 puts it ABOVE attacks (Order 5+) but BELOW Recover (Order 2-3),
// so a wounded ally heals before a casual attack but resting still wins when
// the healer himself is exhausted.
// ---------------------------------------------------------------------------
// Registered through MSU: the next free ID, with Name / Order / Score kept in step.
// (The old way — a fixed ID 200 and padding Const.AI.Behavior.Name with nulls —
// shifted the names of every behavior other mods registered afterwards; their
// getName() returned null and Reforged's AI debug format() crashed with
// "string expected for the specified format", e.g. on a Caravan Hand's turn.)
::ReforgedRogues.padBehaviorMult <- function( _props )
{
	while (_props.BehaviorMult.len() < ::Const.AI.Behavior.ID.COUNT) _props.BehaviorMult.push(1.0);
};

::ReforgedRogues.HooksMod.queue([">mod_msu"], function() {
	if (!("RRHeal" in ::Const.AI.Behavior.ID))
		::MSU.AI.addBehavior("RRHeal", "RR Heal Wounded Ally", 4, 1500.0);
	::logInfo("mod_reforged_rogues | RRHeal behavior registered (ID=" + ::Const.AI.Behavior.ID.RRHeal + ").");

	// Monk's Kick for enemy monks (behaviors/ai_rr_monk_kick.nut). Same order and
	// base score as the vanilla shield Knock Back.
	if (!("RRKick" in ::Const.AI.Behavior.ID))
	{
		local B = ::Const.AI.Behavior;
		local order = ("KnockBack" in B.Order) ? B.Order.KnockBack : B.Order.AttackDefault;
		local score = ("KnockBack" in B.Score) ? B.Score.KnockBack : B.Score.Attack;
		::MSU.AI.addBehavior("RRKick", "RR Monk Kick", order, score);
	}

	// Indomitable of Rogues champions (behaviors/ai_rr_indomitable.nut, see champions.nut).
	// Same order as the vanilla Indomitable, but a higher score: when its conditions
	// are met it comes before any attack.
	if (!("RRIndomitable" in ::Const.AI.Behavior.ID))
	{
		local B = ::Const.AI.Behavior;
		local order = ("Indomitable" in B.Order) ? B.Order.Indomitable : B.Order.AttackDefault;
		local baseScore = ("Indomitable" in B.Score) ? ::Math.maxf(B.Score.Indomitable, B.Score.Attack) : B.Score.Attack;
		::MSU.AI.addBehavior("RRIndomitable", "RR Champion Indomitable", order, baseScore * 3.0);
	}
});

// Content loading — runs LATE, after Reforged and Hardened set up entities/spawns.
::ReforgedRogues.HooksMod.queue([">mod_reforged", ">mod_hardened"], function() {
	local rt = ::getroottable();
	::ReforgedRogues.HasAugmenteds = ("BP_Augmenteds_rf" in rt);
	::ReforgedRogues.HasElemental  = ("Elemental" in rt);
	::ReforgedRogues.HasHardened   = ("Hardened" in rt);

	if (::ReforgedRogues.HasAugmenteds) ::logInfo("[Reforged Rogues] BP Augmenteds detected — integrating perks.");
	if (::ReforgedRogues.HasElemental)  ::logInfo("[Reforged Rogues] Black Pyramid (Elemental) detected — integrating perks.");
	::logInfo("[Reforged Rogues] Hardened " + (::ReforgedRogues.HasHardened ? "detected" : "NOT present — running on Reforged + Augmenteds"));

	::include("mod_reforged_rogues/name_lists");
	::include("mod_reforged_rogues/entities");
	::include("mod_reforged_rogues/unit_blocks");
	::include("mod_reforged_rogues/party_integration");
	::include("mod_reforged_rogues/size_overlay");
	::include("mod_reforged_rogues/skeleton_entities");
	::include("mod_reforged_rogues/balance_tweaks");
	::include("mod_reforged_rogues/champions");
	::logInfo("[Reforged Rogues] loaded " + ::ReforgedRogues.Version + " (20 archetypes — 15 rogues + 5 Hollow Hand cultists)");
}, ::Hooks.QueueBucket.Late);
