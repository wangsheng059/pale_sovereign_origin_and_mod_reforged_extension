this.fr_north_crisis_4_2_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="tr42";
        this.fh_frontier_commission.create();
    }
});
