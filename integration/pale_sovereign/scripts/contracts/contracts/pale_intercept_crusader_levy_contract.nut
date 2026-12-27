this.pale_intercept_crusader_levy_contract <- ::inherit("scripts/contracts/fh_commission", {
    m={},
    function create()
    {
        this.m.FH_Key="C7";
        this.fh_commission.create();
    }
});
