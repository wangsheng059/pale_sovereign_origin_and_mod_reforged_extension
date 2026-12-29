this.fr_north_crisis_3_2_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="tr32";
        this.fh_frontier_commission.create();
    }
});
