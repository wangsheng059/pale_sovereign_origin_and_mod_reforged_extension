this.ac_ph_champion_frost_eagle <- this.inherit("scripts/companions/quirks/ac_ph_champion", {
    m = {},
    function create()
    {
        this.ac_ph_champion.create();
        this.setChampion("frost_eagle");
    }
});
