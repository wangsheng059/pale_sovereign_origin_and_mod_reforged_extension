// Keep the inventory gesture bound to the currently displayed captive only.
(function ()
{
	"use strict";

	function install()
	{
		if (typeof CharacterScreenInventoryListModule === "undefined" || typeof CharacterScreenIdentifier === "undefined")
		{
			window.setTimeout(install, 100);
			return;
		}

		var proto = CharacterScreenInventoryListModule.prototype;

		if (proto.HSC_DoubleClickHooked === true) return;
		proto.HSC_DoubleClickHooked = true;

		var originalAssignItemToSlot = proto.assignItemToSlot;

		proto.assignItemToSlot = function (_entityId, _owner, _slot, _item)
		{
			originalAssignItemToSlot.call(this, _entityId, _owner, _slot, _item);
			_slot.off("dblclick.hsc");

			try
			{
				if (_owner !== CharacterScreenIdentifier.ItemOwner.Stash) return;
				if (_item === null || _item === undefined) return;

				var imagePath = _item[CharacterScreenIdentifier.Item.ImagePath];

				// 只给本 mod 的“被俘的奴隶”绑定双击
				if (typeof imagePath !== "string" || (imagePath.indexOf("hsc_captive") < 0 && imagePath.indexOf("hsc_faces/") < 0)) return;

				var module = this;

				_slot.on("dblclick.hsc", function (event)
				{
					event.preventDefault();
					event.stopPropagation();

					try
					{
						var data = $(this).data("item");

						if (!data || data.itemId === null || data.itemId === undefined) return;

						var slot = $(this);
						var dataSource = module.mDataSource;
						if (!dataSource || !dataSource.mSQHandle) return;

						// 走原版装备/使用流程：对 Usable 物品，后端会调用 item.onUse()
						// 亡灵主宰：先告诉后端这是双击（后端据此转化为常驻亡灵），后端回调后再使用物品；右键不经过这里
						var useItem = function ()
						{
							var current = slot.data("item");
							if (!current || current.itemId !== data.itemId || !dataSource.mSQHandle) return;
							dataSource.equipInventoryItem(data.entityId, data.itemId, data.index);

							// 招募后刷新兄弟列表（新兄弟才会立刻出现）
							window.setTimeout(function ()
							{
								try
								{
									if (!dataSource.mSQHandle) return;

									var brothers = dataSource.notifyBackendQueryBrothersList();

									if (brothers !== null && brothers !== undefined)
									{
										dataSource.loadBrothersList(brothers);
									}
								}
								catch (err)
								{
								}
							}, 100);
						};

						try { SQ.call(dataSource.mSQHandle, 'pale_markCaptiveConvert', data.itemId, useItem); }
						catch (e) { console.error("HSC: conversion request failed: " + e); }
					}
					catch (err)
					{
						console.error("HSC: double-click recruit failed: " + err);
					}
				});
			}
			catch (err)
			{
				console.error("HSC: assignItemToSlot hook failed: " + err);
			}
		};
	}

	install();
})();
