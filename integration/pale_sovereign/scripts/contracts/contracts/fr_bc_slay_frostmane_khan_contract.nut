this.fr_bc_slay_frostmane_khan_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="bc4";
        this.fh_frontier_commission.create();
    }
});
