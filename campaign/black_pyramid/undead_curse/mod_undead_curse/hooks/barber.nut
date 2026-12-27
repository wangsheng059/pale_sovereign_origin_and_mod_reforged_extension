// Цирюльня: братья в форме нежити в её списке не появляются, а если всё же попадут туда
// (другой мод пересобрал список) — применение изменений для них блокируется.
::UndeadCurse.isFormBro <- function( _id )
{
	local bro = ::Tactical.getEntityByID(_id);
	return bro != null && bro.getSkills().hasSkill("effects.uc_form");
}

::UndeadCurse.MH.hook("scripts/ui/screens/world/modules/world_town_screen/town_barber_dialog_module", function(q) {
	q.queryRosterInformation = @(__original) function()
	{
		local ret = __original();
		ret.Roster = ret.Roster.filter(@(_, _e) !::UndeadCurse.isFormBro(_e.ID));
		return ret;
	}

	q.onChangeAppearance = @(__original) function( _entityID )
	{
		if (::UndeadCurse.isFormBro(_entityID))
			return ::Tactical.getEntityByID(_entityID).getImagePath();   // вид нежити не трогаем
		return __original(_entityID);
	}
});
