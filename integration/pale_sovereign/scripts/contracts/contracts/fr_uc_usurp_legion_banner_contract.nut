this.fr_uc_usurp_legion_banner_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="uc3";
        this.fh_frontier_commission.create();
    }
});
