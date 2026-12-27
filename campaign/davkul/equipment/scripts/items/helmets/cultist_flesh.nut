this.cultist_flesh <- this.inherit("scripts/items/helmets/helmet", {
	m = {
	},
	function create()
	{
		this.helmet.create();
		this.m.ShowOnCharacter = true;
		this.m.IsDroppedAsLoot = true;
		this.m.HideHair = true;
		this.m.HideBeard = true;
		this.m.ReplaceSprite = true;
		this.m.ImpactSound = this.Const.Sound.ArmorLeatherImpact;
		this.m.InventorySound = this.Const.Sound.ClothEquip;
		this.m.ItemType = this.m.ItemType | this.Const.Items.ItemType.Cultist
	}

	function updateVariant()
	{
		// BUGFIX: m.Variant must always be an integer because the helmet
		// onSerialize chain (item.nut:474 -> _out.writeU16) is type-strict
		// since MSU 1.8. The original code returned a STRING ("01".."09")
		// whenever variant < 10 (zero-padded for sprite/icon filenames),
		// which crashed serialization on item tooltips after combat.
		// Now we store the integer and pad locally for sprite paths only.
		local variant = this.Math.rand(1, this.m.MaxVariant);
		this.m.Variant = variant;
		local padded = variant < 10 ? ("0" + variant) : ("" + variant);
		this.m.Sprite = this.m.VariantString + padded;
		this.m.SpriteDamaged = this.m.Sprite + "_damaged"
		this.m.SpriteCorpse = this.m.Sprite + "_dead"
		this.m.IconLarge = "";
		this.m.Icon = "helmets/" + this.m.VariantString + padded + "_icon.png";
	}

});

