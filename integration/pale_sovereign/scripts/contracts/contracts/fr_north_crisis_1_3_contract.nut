this.fr_north_crisis_1_3_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="tr13";
        this.fh_frontier_commission.create();
    }
});
