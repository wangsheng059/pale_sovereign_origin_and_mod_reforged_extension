// ================================================================
// black_pyramid_beasts — BEAST / UNDEAD CHAMPIONS
// Load order: second (after tnf_newChampions, if present)
// Works standalone even without tnf_newChampions.
// ================================================================
::mods_registerMod("black_pyramid_beasts", 1.0, "新冠军：野兽");

::include("black_pyramid_local/compat");
::include("black_pyramid_local/beasts");
::include("black_pyramid_local/rewards");
::include("black_pyramid_local/deaths");

::mods_queue("black_pyramid_beasts", null, function()
{
    ::include("black_pyramid_local/champions");

    // Named throwing weapons (named_javelin / named_throwing_axe) should drop as
    // loot even when the stack has been thrown empty (0/AmmoMax), where vanilla
    // drops nothing. That is the ONLY behavioural difference from vanilla here.
    //
    // FIX: this used to OVERWRITE isDroppedAsLoot with a full copy of the vanilla
    // body. mods_hookBaseClass fires at inherit time — AFTER Modern Hooks has
    // already patched the class — so that assignment lands last and silently
    // wipes every other mod's wrapper on weapon.isDroppedAsLoot (Reforged's
    // guaranteed player-weapon drops, Challenges' drop-chance setting, Proper
    // Necro's raise-without-losing-loot logic, etc.). It is now a WRAPPER: we
    // capture the current isDroppedAsLoot (with all other mods' wrappers intact)
    // and delegate to it, only temporarily faking Ammo for named throwables. The
    // mod's behaviour is preserved, the hook chain is not broken, and this
    // survives future vanilla changes to isDroppedAsLoot.
    ::mods_hookBaseClass("items/weapons/weapon", function (o) {
      while (!("isDroppedAsLoot" in o)) o = o[o.SuperName];
      local isDroppedAsLoot = o.isDroppedAsLoot;
      o.isDroppedAsLoot = function ()
      {
        if (this.m.AmmoMax <= 1 || !this.isItemType(this.Const.Items.ItemType.Named))
          return isDroppedAsLoot.call(this);
        local ammo = this.m.Ammo;
        this.m.Ammo = 1;   // named throwing weapon drops regardless of stack state
        local res = null;
        try { res = isDroppedAsLoot.call(this); }
        catch (e) { this.m.Ammo = ammo; throw e; }
        this.m.Ammo = ammo;
        return res;
      }
    });
});
