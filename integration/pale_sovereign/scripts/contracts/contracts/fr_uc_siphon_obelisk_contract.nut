this.fr_uc_siphon_obelisk_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="uc1";
        this.fh_frontier_commission.create();
    }
});
