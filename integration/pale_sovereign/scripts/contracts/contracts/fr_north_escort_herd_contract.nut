this.fr_north_escort_herd_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="n8";
        this.fh_frontier_commission.create();
    }
});
