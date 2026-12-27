this.southern_city_recover_gilded_mortar_contract <- ::inherit("scripts/contracts/fh_commission", {
    m={},
    function create()
    {
        this.m.FH_Key="C5";
        this.fh_commission.create();
    }
});
