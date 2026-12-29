this.fr_north_break_trolls_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="n1";
        this.fh_frontier_commission.create();
    }
});
