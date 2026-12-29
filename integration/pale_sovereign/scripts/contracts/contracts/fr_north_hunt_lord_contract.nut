this.fr_north_hunt_lord_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="n10";
        this.fh_frontier_commission.create();
    }
});
