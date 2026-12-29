this.fr_north_crisis_5_1_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="tr51";
        this.fh_frontier_commission.create();
    }
});
