this.noble_citadel_escort_pegasus_foal_contract <- ::inherit("scripts/contracts/fh_commission", {
    m={},
    function create()
    {
        this.m.FH_Key="C3";
        this.fh_commission.create();
    }
});
