this.fr_bc_defend_northern_keep_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="bc3";
        this.fh_frontier_commission.create();
    }
});
