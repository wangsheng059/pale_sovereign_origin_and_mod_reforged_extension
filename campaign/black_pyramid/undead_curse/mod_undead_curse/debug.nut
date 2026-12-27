// Отладка прототипа в бою: клавиши применяются к бойцу, чей сейчас ход.
// Ctrl+Shift+1/2/3 — некросавант / мумия / скелет, Ctrl+Shift+0 — снять форму,
// Ctrl+Shift+9 — вывести состояние в log.html.
local getActive = function()
{
	if (!("TurnSequenceBar" in ::Tactical) || ::Tactical.TurnSequenceBar == null) return null;
	local e = ::Tactical.TurnSequenceBar.getActiveEntity();
	return (e != null && e.isPlayerControlled()) ? e : null;
}

local bind = function( _id, _keys, _name, _fn )
{
	::UndeadCurse.Mod.Keybinds.addSQKeybind(_id, _keys, ::MSU.Key.State.Tactical, function() {
		local e = getActive();
		if (e == null) return false;
		_fn(e);
		e.setDirty(true);
		return true;
	}, _name);
}

bind("ucDebugNecro", "ctrl+shift+1", "UC debug: некросавант", function( e ) { ::UndeadCurse.transform(e, "uc_form_necrosavant_effect"); ::UndeadCurse.applyUndeadBackground(e); });
bind("ucDebugMummy", "ctrl+shift+2", "UC debug: мумия", function( e ) { ::UndeadCurse.transform(e, "uc_form_mummy_effect"); ::UndeadCurse.applyUndeadBackground(e); });
bind("ucDebugSkeleton", "ctrl+shift+3", "UC debug: скелет", function( e ) { ::UndeadCurse.transform(e, "uc_form_skeleton_effect"); ::UndeadCurse.applyUndeadBackground(e); });
bind("ucDebugRevert", "ctrl+shift+0", "UC debug: снять форму", @(e) ::UndeadCurse.revert(e));
bind("ucDebugLog", "ctrl+shift+9", "UC debug: состояние в лог", function( e ) {
	::logInfo("[UC] " + e.getName() + " deathless=" + e.m.UC_IsDeathless
		+ " HP=" + e.getHitpoints() + "/" + e.getHitpointsMax()
		+ " Fatigue=" + e.getFatigue() + "/" + e.getFatigueMax()
		+ " Wounds=" + e.m.UC_Wounds
		+ " Rot=" + (e.getFlags().has(::UndeadCurse.Const.FlagRot) ? e.getFlags().getAsInt(::UndeadCurse.Const.FlagRot) : 0));
});

// На карте мира: Ctrl+Shift+8 — пометить случайного брата укушенным вчера и сразу запустить событие
// (в обход проверки кризиса — только для теста).
::UndeadCurse.Mod.Keybinds.addSQKeybind("ucDebugEvent", "ctrl+shift+8", ::MSU.Key.State.World, function() {
	local roster = ::World.getPlayerRoster().getAll().filter(@(_, _b) !_b.getSkills().hasSkill("trait.uc_sanguine_affliction"));
	if (roster.len() == 0) return false;
	::MSU.Array.rand(roster).getFlags().set(::UndeadCurse.Const.FlagBittenDay, ::World.getTime().Days - 1);
	::UndeadCurse.DebugSkipInjuryCheck = true;
	::World.Events.fire("event.uc_sanguine_affliction");
	::UndeadCurse.DebugSkipInjuryCheck = false;
	return true;
}, "UC debug: событие заражения");

// На карте мира: Ctrl+Shift+7 — превратить случайного проклятого брата без формы в случайную форму
// и сразу показать событие пробуждения.
::UndeadCurse.Mod.Keybinds.addSQKeybind("ucDebugAwakening", "ctrl+shift+7", ::MSU.Key.State.World, function() {
	local roster = ::World.getPlayerRoster().getAll().filter(@(_, _b) _b.getSkills().hasSkill("trait.uc_sanguine_affliction") && !_b.getSkills().hasSkill("effects.uc_form"));
	if (roster.len() == 0) return false;
	local bro = ::MSU.Array.rand(roster);
	::UndeadCurse.transform(bro, ::MSU.Array.rand(["uc_form_skeleton_effect", "uc_form_mummy_effect", "uc_form_necrosavant_effect"]));
	::UndeadCurse.applyUndeadBackground(bro);
	bro.getFlags().set(::UndeadCurse.Const.FlagFormAwakening, true);
	bro.getSkills().update();
	::World.Events.fire("event.uc_form_awakening");
	return true;
}, "UC debug: пробуждение формы");

// На карте мира: Ctrl+Shift+6 — запустить следующее по кругу событие у костра (если для него есть участники).
::UndeadCurse.DebugCampfireIndex <- 0;
::UndeadCurse.Mod.Keybinds.addSQKeybind("ucDebugCampfire", "ctrl+shift+6", ::MSU.Key.State.World, function() {
	local ids = ["event.uc_campfire_witchhunter", "event.uc_campfire_cultist", "event.uc_skeleton_pirate",
		"event.uc_taster", "event.uc_night_watch", "event.uc_dog", "event.uc_pilgrims",
		"event.uc_skel_bone", "event.uc_skel_xylophone", "event.uc_skel_draft", "event.uc_skel_oath",
		"event.uc_necro_barber", "event.uc_necro_invitation", "event.uc_necro_garlic", "event.uc_necro_bats", "event.uc_necro_stranger", "event.uc_necro_donor",
		"event.uc_mummy_unwound", "event.uc_mummy_cats", "event.uc_mummy_read", "event.uc_mummy_embalmer",
		"event.uc_chat_skel_mummy", "event.uc_chat_skel_necro", "event.uc_chat_necro_mummy", "event.uc_chat_two_skel", "event.uc_chat_three", "event.uc_chat_risen",
		"event.uc_skel_graveyard", "event.uc_mummy_swamp", "event.uc_skel_glue", "event.uc_necro_coven"];
	for (local i = 0; i < ids.len(); i++)
	{
		local id = ids[(::UndeadCurse.DebugCampfireIndex + i) % ids.len()];
		local event = ::World.Events.getEvent(id);
		if (event == null) continue;
		event.onUpdateScore();
		if (event.m.Score <= 0) continue;
		::UndeadCurse.DebugCampfireIndex = (::UndeadCurse.DebugCampfireIndex + i + 1) % ids.len();
		::World.Events.fire(id);
		return true;
	}
	::logInfo("[UC] Ни для одного события у костра нет участников");
	return true;
}, "UC debug: событие у костра");
