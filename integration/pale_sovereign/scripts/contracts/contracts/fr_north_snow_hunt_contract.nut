this.fr_north_snow_hunt_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="n3";
        this.fh_frontier_commission.create();
    }
});
