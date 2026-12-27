// ============================================================
//  bp_ring_travel_effect.nut  →  scripts/skills/effects/
//
//  Hidden status effect: reduces the Fatigue built per tile
//  travelled for the wearer (StatID 17 of the BP_jewelry ring,
//  "Travelling costs -1..-2 Fatigue per tile").
//
//  HOW THE ENGINE COUNTS IT (vanilla actor.nut, getFatigueCosts /
//  onMovementStep / onMovementUndo):
//    cost = round((FatigueCosts[tile] + MovementFatigueCostAdditional)
//                 * MovementFatigueCostMult)
//  AP cost is clamped with max(1, ...), Fatigue cost is NOT clamped.
//  The cheapest tiles cost 2 (both Default and Pathfinder tables),
//  so ring -2 stacked with Hardened's Opportunist (-2) would give
//  -2 per step: walking would REMOVE fatigue.
//
//  WHY A SEPARATE EFFECT AND onAfterUpdate:
//    onAfterUpdate runs after every skill's onUpdate, so perks that
//    add to MovementFatigueCostAdditional (Opportunist, Reforged
//    encumbrance) are already counted. The ring's reduction is cut
//    down so the cheapest passable tile stays at >= 0. Outside that
//    stacking case the ring always works at full strength.
//
//  STATELESS: the value is read from the equipped ring each update
//  (getTravelTotal), nothing is serialised. The ring adds this effect
//  in onEquip/appraise and removes it in onUnequip (see bp_ring.nut).
// ============================================================

this.bp_ring_travel_effect <- this.inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID                   = "effects.bp_ring_travel";
        this.m.Name                 = "戒指：漫漫长路";
        this.m.Icon                 = "";
        this.m.IconMini             = "";
        this.m.Overlay              = "";
        this.m.Type                 = this.Const.SkillType.StatusEffect;
        this.m.Order                = this.Const.SkillOrder.Perk;
        this.m.IsActive             = false;
        this.m.IsRemovedAfterBattle = false;
        this.m.IsStacking           = false;
        this.m.IsHidden             = true;   // hidden from UI
    }

    function onAfterUpdate( _properties )
    {
        local container = this.getContainer();
        if (container == null) { return; }

        local actor = container.getActor();
        if (actor == null) { return; }

        local ring = actor.getItems().getItemAtSlot(
                         this.Const.ItemSlot.Accessory);
        if (ring == null) { return; }
        if (ring.getID() != "accessory.bp_ring") { return; }
        if (!ring.isAppraised()) { return; }

        local val = ring.getTravelTotal();
        if (val <= 0) { return; }

        // Cheapest passable tile of this actor's current cost table
        // (index 0 / zero entries = impassable or free — skipped).
        // m.FatigueCosts is swapped by Pathfinder, so read it live.
        local minCost = 9999;
        foreach( c in actor.m.FatigueCosts )
        {
            if (c > 0 && c < minCost) { minCost = c; }
        }
        if (minCost == 9999) { return; }   // no movement costs at all

        // How much can still be taken off before the cheapest tile
        // drops below 0, given what other skills already added.
        local headroom = minCost + _properties.MovementFatigueCostAdditional;
        if (headroom <= 0) { return; }

        _properties.MovementFatigueCostAdditional -= this.Math.min(val, headroom);
    }
});
