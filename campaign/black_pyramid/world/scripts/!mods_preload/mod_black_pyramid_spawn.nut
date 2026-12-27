::mods_registerMod("mod_black_pyramid", "1.4.5", "Black Pyramid");

// Регистрируем faction_action для спавна Черной Пирамиды.
// Используем getTileToSpawnLocation вместо ручного перебора тайлов —
// это надёжнее и не зависит от расположения пустыни на карте.

::mods_hookExactClass("factions/actions/build_unique_locations_action", function(o)
{
	local onExecute = o.onExecute;
	o.onExecute = function(_faction)
	{
		// Проверяем, не заспавнена ли пирамида уже (на случай загрузки сохранения)
		if (!::World.Flags.get("mod_black_pyramid_spawned"))
		{
			local world = ::World;

			// Ищем тайл: избегаем горы и воду, без ограничений по Y-координате
			// getTileToSpawnLocation(попыток, избегаемые_типы, мин_дистанция_от_края,
			//                        мин_от_городов, мин_от_локаций, мин_X, мин_Y)
			local avoidTerrain = [
				::Const.World.TerrainType.Mountains,
				::Const.World.TerrainType.Ocean,
				::Const.World.TerrainType.Shore
			];

			// Сначала пробуем найти именно пустынный тайл
			local tile = null;
			local desertTypes = [
				::Const.World.TerrainType.Desert,
				::Const.World.TerrainType.Steppe
			];

			local mapSize = world.getMapSize();
			local w = mapSize.X;
			local h = mapSize.Y;
			local candidates = [];

			for (local y = 2; y < h - 2; y++)
			{
				for (local x = 2; x < w - 2; x++)
				{
					local t = world.getTileSquare(x, y);
					if (t == null) continue;
					if (t.IsOccupied || t.HasRoad || t.HasRiver) continue;

					local isDesert = false;
					foreach (dt in desertTypes)
					{
						if (t.Type == dt) { isDesert = true; break; }
					}
					if (!isDesert) continue;

					// Минимальная дистанция от других локаций
					local tooClose = false;
					foreach (v in world.EntityManager.getLocations())
					{
						if (t.getDistanceTo(v.getTile()) < 8)
						{
							tooClose = true;
							break;
						}
					}
					if (tooClose) continue;

					candidates.push(t);
				}
			}

			if (candidates.len() > 0)
			{
				tile = candidates[::Math.rand(0, candidates.len() - 1)];
			}
			else
			{
				// Пустыни нет на карте — фоллбэк: любой подходящий тайл
				::logInfo("mod_black_pyramid: пустынных тайлов нет, используем fallback-спавн.");
				tile = _faction.getTileToSpawnLocation(500, avoidTerrain, 5, 300, 150, 5, 5);
			}

			if (tile != null)
			{
				local loc = world.spawnLocation(
					"scripts/entity/world/locations/legendary/black_pyramid_location",
					tile.Coords
				);
				if (loc != null)
				{
					loc.onSpawned();
					::World.Flags.set("mod_black_pyramid_spawned", true);
					::logInfo("mod_black_pyramid: Черная Пирамида успешно заспавнена!");
				}
				else
				{
					::logError("mod_black_pyramid: spawnLocation вернул null!");
				}
			}
			else
			{
				::logError("mod_black_pyramid: не удалось найти тайл для спавна даже через fallback!");
			}
		}

		onExecute(_faction);
	};
});
