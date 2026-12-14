// Language- and markup-independent combat attack log parser.
// Supports both Chinese full-width brackets "（几率：X，掷出：Y）" and ASCII "(Chance: X, Rolled: Y)".

local function stripMarkup( _s )
{
	local pos = _s.find("[");
	if (pos == null) return _s;

	local parts = [];
	local start = 0;
	local n = _s.len();
	while (pos != null)
	{
		if (pos > start) parts.push(_s.slice(start, pos));
		local close = _s.find("]", pos + 1);
		if (close == null)
		{
			start = n;
			break;
		}
		start = close + 1;
		pos = _s.find("[", start);
	}
	if (start < n) parts.push(_s.slice(start, n));
	if (parts.len() == 0) return "";
	if (parts.len() == 1) return parts[0];

	while (parts.len() > 1)
	{
		local merged = [];
		for (local i = 0; i < parts.len(); i += 2)
			merged.push(i + 1 < parts.len() ? parts[i] + parts[i + 1] : parts[i]);
		parts = merged;
	}
	return parts[0];
}

local function lastParenTwoInts( _s )
{
	local close = -1;
	for (local k = _s.len() - 1; k >= 0; k--)
	{
		if (_s[k] == ')') { close = k; break; }
	}
	if (close < 1) return null;

	local open = -1;
	for (local k = close - 1; k >= 0; k--)
	{
		if (_s[k] == '(') { open = k; break; }
	}
	if (open < 0) return null;

	local inside = _s.slice(open + 1, close);
	local nums = [];
	local cur = "";
	local n = inside.len();
	for (local i = 0; i < n; i++)
	{
		local c = inside[i];
		if (c >= '0' && c <= '9')
		{
			cur += inside.slice(i, i + 1);
		}
		else if (cur.len() > 0)
		{
			nums.push(cur.tointeger());
			cur = "";
			if (nums.len() >= 2) break;
		}
	}
	if (cur.len() > 0 && nums.len() < 2) nums.push(cur.tointeger());
	if (nums.len() < 2) return null;

	return { chance = nums[0], rolled = nums[1] };
}

// Parse Chinese full-width attack roll brackets: "...（几率：75，掷出：32）".
local function lastFullwidthParenTwoInts( _s )
{
	local OPEN = "（";
	local CLOSE = "）";

	local close = null;
	local idx = _s.find(CLOSE);
	while (idx != null)
	{
		close = idx;
		idx = _s.find(CLOSE, idx + CLOSE.len());
	}
	if (close == null) return null;

	local open = null;
	idx = _s.find(OPEN);
	while (idx != null && idx < close)
	{
		open = idx;
		idx = _s.find(OPEN, idx + OPEN.len());
	}
	if (open == null) return null;

	local inside = _s.slice(open + OPEN.len(), close);
	if (inside.find("几率") == null || inside.find("掷出") == null) return null;

	return lastParenTwoInts("(" + inside + ")");
}

::CareerStats.MH.hook("scripts/ui/screens/tactical/modules/topbar/tactical_screen_topbar_event_log", function(q)
{
	q.logEx = @(__original) function( _text )
	{
		// Fast path: skip non-roll combat log lines before stripping BBCode markup.
		if (typeof _text == "string" && (_text.find("（") != null || _text.find("(") != null))
		{
			local text = stripMarkup(_text);
			local roll = lastFullwidthParenTwoInts(text);
			if (roll == null) roll = lastParenTwoInts(text);
			if (roll != null)
			{
				local chance = roll.chance;
				local hits = roll.rolled <= chance;

				if (::MSU.isKindOf(::CareerStats.ActiveUser, "player")
					&& ("CareerStats_Stats" in ::CareerStats.ActiveUser.m)
					&& ::CareerStats.ActiveUser.m.CareerStats_Stats != null)
				{
					local st = ::CareerStats.ActiveUser.m.CareerStats_Stats.m.Stats;
					if (hits)
					{
						if (chance <= ::CareerStats.MinHitChance) ++st.Num5PercentHits;
						++st.NumAccuracyHits;
					}
					else
					{
						if (chance >= ::CareerStats.MaxHitChance) ++st.Num95PercentMisses;
						++st.NumAccuracyMisses;
					}
				}

				if (::MSU.isKindOf(::CareerStats.ActiveTarget, "player")
					&& ("CareerStats_Stats" in ::CareerStats.ActiveTarget.m)
					&& ::CareerStats.ActiveTarget.m.CareerStats_Stats != null)
				{
					local st = ::CareerStats.ActiveTarget.m.CareerStats_Stats.m.Stats;
					if (hits) ++st.NumAccuracyHitsReceived;
					else ++st.NumAccuracyDodges;
				}
			}
		}

		return __original(_text);
	};
});
