this.fr_north_feud_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="n6";
        this.fh_frontier_commission.create();
    }
});
