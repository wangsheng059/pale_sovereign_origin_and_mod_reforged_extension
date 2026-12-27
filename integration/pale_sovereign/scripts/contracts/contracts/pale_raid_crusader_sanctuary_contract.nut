this.pale_raid_crusader_sanctuary_contract <- ::inherit("scripts/contracts/fh_commission", {
    m={},
    function create()
    {
        this.m.FH_Key="C8";
        this.fh_commission.create();
    }
});
