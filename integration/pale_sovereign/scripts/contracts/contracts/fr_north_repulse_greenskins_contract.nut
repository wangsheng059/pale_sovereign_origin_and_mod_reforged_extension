this.fr_north_repulse_greenskins_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="n7";
        this.fh_frontier_commission.create();
    }
});
