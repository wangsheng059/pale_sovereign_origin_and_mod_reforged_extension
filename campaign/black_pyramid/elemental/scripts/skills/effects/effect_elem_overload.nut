// ============================================================
// Elemental Reforged — Overload (Перегрузка)
//
// Видимый эффект на бойце: его оружие набрало 3 заряда и до конца
// боя наносит урон основной стихией ×2 (см. core/weapon_charge.nut).
// Сам множитель считается по состоянию оружия; эффект — индикатор
// с тултипом. Снимается, если в руке больше нет перегруженного оружия.
// ============================================================

this.effect_elem_overload <- ::inherit("scripts/skills/skill", {
    m = { Element = "Thunder" },

    IconByElement = {
        Fire    = "skills/status_effect_116.png",
        Ice     = "skills/status_effect_109.png",
        Thunder = "skills/status_effect_111.png"
    },
    MiniByElement = {
        Fire    = "status_effect_116_mini",
        Ice     = "status_effect_109_mini",
        Thunder = "status_effect_111_mini"
    },

    function create()
    {
        this.m.ID       = "effects.elem_overload";
        this.m.Name     = ::Elemental.L("Overload", "Перегрузка", "过载");
        this.m.Type     = this.Const.SkillType.StatusEffect;
        this.m.Order    = this.Const.SkillOrder.Perk;   // SkillOrder.StatusEffect в игре нет (как у ванильных эффектов)
        this.m.IsRemovedAfterBattle = true;
        this.m.IsActive    = false;
        this.m.IsStacking  = false;
        this.setElement("Thunder");
    }

    function setElement( _eType )
    {
        this.m.Element  = _eType;
        this.m.Icon     = (_eType in this.IconByElement) ? this.IconByElement[_eType] : this.IconByElement.Thunder;
        this.m.IconMini = (_eType in this.MiniByElement) ? this.MiniByElement[_eType] : this.MiniByElement.Thunder;
    }

    function _getWeaponState()
    {
        if (this.getContainer() == null) return null;
        local actor = this.getContainer().getActor();
        if (actor == null) return null;
        local weapon = null;
        try { weapon = actor.getMainhandItem(); } catch(e) {}
        if (weapon == null) return null;
        local st = ::Elemental.Charge.getState(weapon, false);
        if (st == null || st.Element == null || st.Charges < ::Elemental.Config.Charge.MaxCharges) return null;
        return { Weapon = weapon, State = st };
    }

    function getName()
    {
        return ::Elemental.L("Overload", "Перегрузка", "过载") + " (" + ::Elemental.Charge.elemName(this.m.Element) + ")";
    }

    function getDescription()
    {
        local C   = ::Elemental.Config.Charge;
        local c   = (this.m.Element in ::Const.ElementInfo) ? ::Const.ElementInfo[this.m.Element].Color : "#C9C901";
        local nm  = ::Elemental.Charge.elemName(this.m.Element);
        local ws  = this._getWeaponState();
        local progress = "";
        if (ws != null)
        {
            local req = ::Elemental.Charge.getDischargeReq(ws.Weapon, this.m.Element);
            progress = ::Elemental.L(
                "\n\nDischarge: [color=" + c + "]" + ws.State.Discharge + "/" + req + "[/color] (" + ws.Weapon.getName() + ")",
                "\n\nРазрядка: [color=" + c + "]" + ws.State.Discharge + "/" + req + "[/color] (" + ws.Weapon.getName() + ")",
                "\n\n释放：[color=" + c + "]" + ws.State.Discharge + "/" + req + "[/color]（" + ws.Weapon.getName() + "）");
        }
        return ::Elemental.L(
            "The weapon is fully charged and stays overloaded until the end of the battle: " + nm + " damage it deals is [color=" + c + "]×"
                + C.OverchargeMult + "[/color]. That damage fills the discharge pool; every time it is full, the weapon discharges on the target.",
            "Оружие полностью заряжено и остаётся в перегрузке до конца боя: урон стихией " + nm + " с него [color=" + c + "]×"
                + C.OverchargeMult + "[/color]. Этот урон заполняет копилку разрядки; каждый раз, когда она полна, оружие разряжается в цель.",
            "武器已完全充能，并在战斗结束前保持过载：其造成的" + nm + "伤害为 [color=" + c + "]×"
                + C.OverchargeMult + "[/color]。这些伤害会填充释放槽；每次填满，武器就会对目标释放一次。")
            + progress;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title",       text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() }
        ];
    }

    function onUpdate( _properties )
    {
        // Оружие сменили (или заряд сброшен) — индикатор больше не нужен
        if (this._getWeaponState() == null) this.removeSelf();
    }
});
