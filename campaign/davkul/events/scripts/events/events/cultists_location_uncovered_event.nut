this.cultists_location_uncovered_event <- this.inherit("scripts/events/event", {
	m = {
		Location = null,
		Dude = null
	},
	function create()
	{
		this.m.ID = "event.cultists_location_uncovered";
		this.m.Title = "在路上……";
		this.m.Cooldown = 99999 * this.World.getTime().SecondsPerDay;
		this.m.Screens.push({
			ID = "A",
			Text = "[img]gfx/ui/events/event_108.png[/img]你们沿着道路行军时，你突然注意到周围的世界变得一片寂静。你打了几个手势，让佣兵团停下并准备战斗。一阵低沉的笑声打破了沉默，道路两旁的灌木丛中冒出了一支杂七杂八的野蛮人战团。一个身材魁梧、满身刺青的男人朝你走来。%SPEECH_ON%北方之王向你致意。古神似乎对一个远古邪恶的崛起很不满，王选中了你和你的佣兵团来协助终结这一威胁。你们那些小家子气的贵族把太多时间花在像老妇人一样互相拌嘴上，派不上什么用场，而其他那些所谓的精英佣兵团，尸骨像春天的花一样撒满了北方大地。王原本打算亲自应对这一威胁，但古神在梦中对他说了话。他派我带着一张标有敌人位置的地图来找你，还有这句简单的话：杀光他们。%SPEECH_OFF%那野蛮人把手伸进腰间的袋子，递给你一张羊皮纸，上面似乎画着一张地图。%SPEECH_ON%这是王的萨满亲手画的，好好保管。我已获准，如果你愿意，可以加入你们完成这项任务，我和这些邪恶之徒也有一笔账要算。%SPEECH_OFF%",
			Image = "",
			List = [],
			Characters = [],
			Options = [
					{
						Text = "如果你能听从一个王土人的命令，那就加入我们吧。",
						function getResult( _event )
						{
							return "B"
						}
					},	

					{
						Text = "谢了，不过我们自己就行。",
						function getResult( _event )
						{
												
							_event.uncoverLocation()

							this.World.getTemporaryRoster().clear();
							_event.m.Dude = null;
							return 0;
						}
					}
			],
			function start( _event )
			{
				local roster = this.World.getTemporaryRoster();
				_event.m.Dude = roster.create("scripts/entity/tactical/player");
				_event.m.Dude.setStartValuesEx([
					"barbarian_background"
				]);
				_event.m.Dude.getBackground().m.RawDescription = "%name%是北方颇有名望的战士，受蛮王派遣，协助你铲除邪教徒的威胁。";
				_event.m.Dude.getBackground().buildDescription(true);
				
				if (_event.m.Dude.getItems().getItemAtSlot(this.Const.ItemSlot.Mainhand) != null)
				{
					_event.m.Dude.getItems().getItemAtSlot(this.Const.ItemSlot.Mainhand).removeSelf();
				}

				if (_event.m.Dude.getItems().getItemAtSlot(this.Const.ItemSlot.Offhand) != null)
				{
					_event.m.Dude.getItems().getItemAtSlot(this.Const.ItemSlot.Offhand).removeSelf();
				}

				if (_event.m.Dude.getItems().getItemAtSlot(this.Const.ItemSlot.Head) != null)
				{
					_event.m.Dude.getItems().getItemAtSlot(this.Const.ItemSlot.Head).removeSelf();
				}
				
				this.Characters.push(_event.m.Dude.getImagePath());
			}
			
		});
	        this.m.Screens.push({
			ID = "B",
			Text = "[img]gfx/ui/events/event_139.png[/img]{你看着那名战士把一把看着就很邪恶的砍刀递给了一个同伴。你给了他一把普通武器，看到他握持时那份老练从容，满意地点了点头。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "欢迎加入%companyname%！",
					function getResult( _event )
					{
						_event.uncoverLocation()
						this.World.getPlayerRoster().add(_event.m.Dude);
						this.World.getTemporaryRoster().clear();
						_event.m.Dude.onHired();
						_event.m.Dude = null;
						return 0;
					}

				}
			],
			function start( _event )
			{
			}
		});
	}
	function uncoverLocation()
	{
							
		this.World.uncoverFogOfWar(this.m.Location.getTile().Pos, 700.0);
		this.m.Location.getFlags().set("IsEventLocation", true);
		this.m.Location.setDiscovered(true);
		this.World.getCamera().moveTo(this.m.Location);
					
	}
	function onUpdateScore()
	{
		local cultists;
		foreach (location in this.World.EntityManager.getLocations()){
			if (location.getTypeID() == "location.cultist_legendary_camp"){
				cultists = location
				break;
			}
		}
		if (cultists == null || cultists.isDiscovered()) return
		if (!this.World.getTime().IsDaytime)
		{
			return;
		}

		if (this.World.getTime().Days < 100)
		{
			return;
		}
		
		if (this.World.State.getEscortedEntity() != null)
		{
			return;
		}
		this.m.Score = 10

	}

	function onPrepare()
	{
		foreach (location in this.World.EntityManager.getLocations()){
			if (location.getTypeID() == "location.cultist_legendary_camp"){
				this.m.Location = location
				break;
			}
		}
		
	}

	function onClear()
	{
		this.m.Location = null;
		this.m.Dude = null;
	}

});

