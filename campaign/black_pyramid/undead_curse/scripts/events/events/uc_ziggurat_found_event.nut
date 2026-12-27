// Возврат из похода: день возврата настал. Скелет возвращается, рассказывает, что нашёл
// зиккурат и научился записывать сознание павших на АЭОН-диски. Зиккурат появляется на карте.
this.uc_ziggurat_found_event <- this.inherit("scripts/events/event", {
	m = { Skeleton = null, Finder = "" },

	function create()
	{
		this.m.ID = "event.uc_ziggurat_found";
		this.m.IsSpecial = true;
		this.m.Title = ::UndeadCurse.L("The Ziggurat", "Зиккурат", "神塔");

		this.m.Screens.push({
			ID = "A",
			Text = ::UndeadCurse.L(
				"{%skeleton% returns to the company after twenty days.\n\n\"Captain, I have kept my promise. Now I understand what I was seeking. This place can return the dead. Here are born the AEON discs — empty vessels onto which a being's consciousness can be set, all that makes a person 'I'. I have learned to draw the minds of our brothers from their graves and set them upon a disc. The filled disc must then be brought to the ziggurat. That will let the brother rise again. And now give me back the disc I left you — it will serve me yet.\"}",
				"{%skeleton% возвращается к отряду через двадцать дней.\n\n«Капитан, я выполнил обещание. Теперь я понимаю, что искал зиккурат. Это место может возвращать умерших. Там рождаются некие АЭОН-диски, пустые носители, на которые можно поместить сознание индивида; всё, что составляет Я человека. Я научился извлекать сознание братьев из могил и помещать их на диск. После чего наполненный диск нужно отнести в зиккурат. Это поможет брату восстать. А теперь верни мне тот диск, что я оставил, — он мне ещё послужит.»}",
				"{%skeleton%在二十天后回到了队伍中。\n\n“队长，我兑现了承诺。现在我明白自己一直在寻找什么了。这个地方能让死者归来。AEON石盘就诞生在这里——它们是空的容器，可以承载一个生灵的意识，也就是构成一个人‘我’的全部。我已经学会从弟兄们的坟墓中汲取他们的意识，并把它写入石盘。写满的石盘必须送到神塔去，这样那位弟兄就能重新站起来。现在，把我留给你的那枚石盘还给我吧——我还用得着它。”}"),
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = ::UndeadCurse.L("\"Then we have work to do. Welcome back.\"", "«Значит, у нас есть дело. С возвращением.»", "“那我们有活干了。欢迎回来。”"),
					function getResult( _event ) { ::UndeadCurse.revealZiggurat(); return 0; }
				},
				{
					Text = ::UndeadCurse.L("\"The dead should stay dead. But... show me.\"", "«Мёртвым место в земле. Но... покажи.»", "“死者就该长眠。不过……给我看看吧。”"),
					function getResult( _event ) { ::UndeadCurse.revealZiggurat(); return 0; }
				}
			],
			function start( _event )
			{
				if (_event.m.Skeleton != null) this.Characters.push(_event.m.Skeleton.getImagePath());
			}
		});
	}

	function isValid() { return ::UndeadCurse.isSeekReturnDue(); }

	function onPrepare()
	{
		// Вернуть скелета из токена, поставить зиккурат, очистить флаги похода.
		this.m.Finder = ::UndeadCurse.completeSeek();
		this.m.Skeleton = ("_restoredBuilder" in ::UndeadCurse) ? ::UndeadCurse._restoredBuilder : null;
	}

	function onPrepareVariables( _vars )
	{
		_vars.push(["skeleton", this.m.Finder]);
	}
});
