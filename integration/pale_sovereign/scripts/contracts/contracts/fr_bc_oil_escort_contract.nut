this.fr_bc_oil_escort_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="oil";
        this.fh_frontier_commission.create();
    }
});
