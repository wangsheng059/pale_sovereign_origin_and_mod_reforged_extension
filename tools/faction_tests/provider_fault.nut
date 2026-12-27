// Run with sq.exe from the source root. The game reports even caught acall exceptions as script errors.
::Stronghold <- {};
dofile("campaign/stronghold/mod_stronghold/site_services.nut");
local manager = { getSettlements = function() { return []; } };
local original = manager.getSettlements, caught = false;
try
{
    ::Stronghold.withoutBases(manager, function()
    {
        assert(manager.getSettlements != original);
        ::Stronghold.withoutBases(manager, function() { throw "nested stop"; }, [this]);
    }, [this]);
}
catch (e) { caught = e == "nested stop"; }
assert(caught && manager.getSettlements == original);
print("nested exception restored original enumeration\\n");
