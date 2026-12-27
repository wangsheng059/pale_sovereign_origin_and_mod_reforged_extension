this.goblin_court_escort_brood_caravan_contract <- ::inherit("scripts/contracts/fh_commission", {
    m={},
    function create()
    {
        this.m.FH_Key="G3";
        this.fh_commission.create();
    }
});
