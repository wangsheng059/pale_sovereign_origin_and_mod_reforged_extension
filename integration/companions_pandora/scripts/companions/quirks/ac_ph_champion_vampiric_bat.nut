this.ac_ph_champion_vampiric_bat <- this.inherit("scripts/companions/quirks/ac_ph_champion", {
    m = {},
    function create()
    {
        this.ac_ph_champion.create();
        this.setChampion("vampiric_bat");
    }
});
