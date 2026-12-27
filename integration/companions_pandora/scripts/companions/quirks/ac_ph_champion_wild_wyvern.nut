this.ac_ph_champion_wild_wyvern <- this.inherit("scripts/companions/quirks/ac_ph_champion", {
    m = {},
    function create()
    {
        this.ac_ph_champion.create();
        this.setChampion("wild_wyvern");
    }
});
