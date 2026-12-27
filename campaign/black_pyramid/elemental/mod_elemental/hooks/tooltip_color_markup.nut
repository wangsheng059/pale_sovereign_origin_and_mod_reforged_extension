// Strip literal item color markup from both descriptions and tooltip structures.
// Hook the item class tree because some blueprint components override these methods.
::Elemental.stripBPColorMarkup <- function( _value )
{
    if (typeof _value == "string")
    {
        local ret = ::MSU.String.replace(_value, "[color=#8f1e1e]", "", true);
        ret = ::MSU.String.replace(ret, "[/color]", "", true);
        return ret;
    }
    if (typeof _value == "array")
    {
        for (local i = 0; i < _value.len(); ++i)
            _value[i] = ::Elemental.stripBPColorMarkup(_value[i]);
        return _value;
    }
    if (typeof _value == "table")
    {
        foreach (key, value in _value)
            _value[key] = ::Elemental.stripBPColorMarkup(value);
        return _value;
    }
    return _value;
};

::logInfo("Black Pyramid: item description/tooltip markup fix installed.");
::Elemental.HooksMod.hookTree("scripts/items/item", function(q)
{
    if ("getDescription" in q)
    {
        q.getDescription = @(__original) function()
        {
            return ::Elemental.stripBPColorMarkup(__original());
        };
    }
    if ("getTooltip" in q)
    {
        q.getTooltip = @(__original) function()
        {
            return ::Elemental.stripBPColorMarkup(__original());
        };
    }
});

// MSU ExpandedItemTooltips adds a red item-type prefix via getColorized().
// Crafting recipe panels render these tags literally, so keep the type labels
// while omitting only their color wrapper. Other red UI text is unchanged.
local oldGetColorized = ::Const.UI.getColorized;
::Const.UI.getColorized = function( _text, _color )
{
    if (typeof _text == "string" && _color == "#8f1e1e")
    {
        local itemTypeNames = ["传奇物品", "著名物品", "工具", "制作原料", "贸易商品"];
                local remaining = _text;
        local isOnlyItemTypeLabels = remaining.len() > 0;
        while (isOnlyItemTypeLabels)
        {
            local separator = remaining.find(", ");
            local label = separator == null ? remaining : remaining.slice(0, separator);
            if (itemTypeNames.find(label) == null)
            {
                isOnlyItemTypeLabels = false;
                break;
            }
            if (separator == null) break;
            remaining = remaining.slice(separator + 2);
        }
        if (isOnlyItemTypeLabels) return _text;
    }
    return oldGetColorized(_text, _color);
};
