this.fr_north_crisis_1_2_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="tr12";
        this.fh_frontier_commission.create();
    }
});
