this.fr_north_crisis_3_3_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="tr33";
        this.fh_frontier_commission.create();
    }
});
