// ============================================================
//  bp_ring_finesse_effect.nut  →  scripts/skills/effects/
//
//  Hidden status effect that reduces the fatigue cost of attacks
//  and skills for the wearer (StatID 11 of the BP_jewelry ring).
//
//  WHY A SEPARATE EFFECT instead of handling it in onUpdateProperties:
//   - FatigueCostMult is a field on each ACTIVE SKILL
//     (skill.m.FatigueCostMult), not a character property (_p).
//     The item's onUpdateProperties has no access to the skill list.
//   - The correct hook is onAfterUpdate: called after all character
//     properties have been assembled, at which point active skills
//     can be iterated and their FatigueCostMult modified. This is
//     exactly how the Finesse perk works in Reforged
//     (perk_rf_finesse.nut: onAfterUpdate →
//     skill.m.FatigueCostMult *= 0.8).
//
//  STATELESS EFFECT: the reduction value is read from the equipped
//  ring each tick (getFinesseTotal), so nothing needs to be
//  serialised and the effect self-corrects if no ring is present.
//
//  The ring adds this effect in onEquip/appraise and removes it in
//  onUnequip (see bp_ring.nut).
// ============================================================

this.bp_ring_finesse_effect <- this.inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID                   = "effects.bp_ring_finesse";
        this.m.Name                 = "戒指：轻盈步伐";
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

    // onAfterUpdate fires after all character properties are assembled —
    // the safe place to touch FatigueCostMult on active skills
    // (same pattern as Finesse in Reforged).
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

        local val = ring.getFinesseTotal();
        if (val <= 0) { return; }

        // val percent reduction → multiplier (floor at 10%)
        local mult = this.Math.maxf(0.1, 1.0 - val * 0.01);

        foreach (skill in container.getAllSkillsOfType(
                              this.Const.SkillType.Active))
        {
            skill.m.FatigueCostMult *= mult;
        }
    }
});
