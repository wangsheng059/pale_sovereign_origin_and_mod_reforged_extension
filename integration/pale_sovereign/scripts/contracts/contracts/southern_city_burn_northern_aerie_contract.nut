this.southern_city_burn_northern_aerie_contract <- ::inherit("scripts/contracts/fh_commission", {
    m={},
    function create()
    {
        this.m.FH_Key="C6";
        this.fh_commission.create();
    }
});
