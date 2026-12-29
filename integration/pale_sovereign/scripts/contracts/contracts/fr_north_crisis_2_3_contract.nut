this.fr_north_crisis_2_3_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="tr23";
        this.fh_frontier_commission.create();
    }
});
