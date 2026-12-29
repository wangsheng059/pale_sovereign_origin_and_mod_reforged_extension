this.fr_bc_burn_mammoth_pen_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="bc2";
        this.fh_frontier_commission.create();
    }
});
