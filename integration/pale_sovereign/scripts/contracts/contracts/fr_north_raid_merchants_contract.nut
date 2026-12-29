this.fr_north_raid_merchants_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="n4";
        this.fh_frontier_commission.create();
    }
});
