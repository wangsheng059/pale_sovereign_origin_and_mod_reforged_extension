this.fr_north_ambush_patrol_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="n5";
        this.fh_frontier_commission.create();
    }
});
