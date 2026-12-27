// ЧЁРНЫЙ (обгорелый) скелет: чистая база + обгорелая голова/тело, без волос/бород/лица.
this.rr_charred_skeleton <- ::inherit("scripts/entity/tactical/enemies/rr_skeleton_base", {
	m = { CharredHead = "bust_skeleton_head_14" },

	function hideHumanRemnants()
	{
		// Волосы и бороды: resetBrush (браша нет совсем). Ванильный skeleton.nut везде
		// проверяет их через HasBrush (труп, отлетевшая голова, generateCorpse,
		// onResurrected), поэтому пустые слои безопасны и на отлетевшую голову не попадут.
		foreach (s in ["hair", "beard", "beard_top"])
			try { local spr = this.getSprite(s); spr.resetBrush(); spr.Visible = false; } catch (_e) {}

		// Лицо сбрасывать НЕЛЬЗЯ: ваниль берёт sprite_face.getBrush().Name без проверки
		// (труп, отлетевшая голова, generateCorpse) — пустое лицо роняет смерть.
		// Поэтому лицу ставим ту же обгорелую голову: та же картинка ровно поверх головы
		// (визуально ничего не меняется), а "_dead"-вариант у неё есть.
		// Важно: эта функция вызывается и из onUpdateInjuryLayer (при каждой смене облика,
		// в т.ч. когда при смерти выпадает шлем), так что лицо всегда остаётся валидным.
		try { local face = this.getSprite("face"); face.setBrush(this.m.CharredHead); face.Visible = false; } catch (_e) {}
	}

	function applyCharredLook()
	{
		this.m.CharredHead = "bust_skeleton_head_1" + ::Math.rand(4, 8);
		this.getSprite("head").setBrush(this.m.CharredHead);
		this.getSprite("body").setBrush("bust_skeleton_body_09");
		this.getSprite("body_injury").setBrush("bust_skeleton_body_09_injured");
		this.getSprite("injury").Visible = false;
		this.hideHumanRemnants();
	}

	function onInit()
	{
		this.rr_skeleton_base.onInit();
		this.applyCharredLook();
	}

	function onUpdateInjuryLayer()
	{
		this.getSprite("head").setBrush(this.m.CharredHead);
		this.getSprite("body").setBrush("bust_skeleton_body_09");
		this.getSprite("body_injury").setBrush("bust_skeleton_body_09_injured");
		this.getSprite("injury").Visible = false;
		this.getSprite("body_injury").Visible = (this.getHitpointsPct() <= 0.66);
		this.hideHumanRemnants();
		this.setDirty(true);
	}
});
