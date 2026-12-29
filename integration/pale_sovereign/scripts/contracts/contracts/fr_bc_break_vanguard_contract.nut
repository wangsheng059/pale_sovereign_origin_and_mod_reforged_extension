this.fr_bc_break_vanguard_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="bc1";
        this.fh_frontier_commission.create();
    }
});
