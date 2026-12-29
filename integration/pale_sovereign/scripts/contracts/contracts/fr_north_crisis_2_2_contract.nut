this.fr_north_crisis_2_2_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="tr22";
        this.fh_frontier_commission.create();
    }
});
