this.fr_north_crisis_3_1_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="tr31";
        this.fh_frontier_commission.create();
    }
});
