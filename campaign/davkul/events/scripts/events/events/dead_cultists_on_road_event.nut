this.dead_cultists_on_road_event <- this.inherit("scripts/events/event", {
	m = {},
	function create()
	{
		this.m.ID = "event.dead_cultists_on_road";
		this.m.Title = "在路上……";
		this.m.Cooldown = 9999.0 * this.World.getTime().SecondsPerDay;
		this.m.Screens.push({
			ID = "A",
			Text = "[img]gfx/ui/events/event_70.png[/img] {一个一只眼睛缠着绷带的老人坐在一辆半毁的马车上，马车有一半被赶出了道路。他周围遍布着战斗留下的屠戮痕迹。死马和死骡、商队车夫和护卫，还有戴着兜帽的死人，横七竖八地散落在路上和两旁的沟渠里。一旁似乎是一座火葬堆的残骸。你转向老人，问他是否知道这里发生了什么。%SPEECH_ON%这还不明显吗？邪教徒袭击了商队，就在屠杀之际，邪教徒自己又遭到一支战团的伏击，结束了他们可悲的性命。倒下的几名氏族战士被火送去见了诸神，其余的就留给食腐动物吧。%SPEECH_OFF%一只盘旋的渡鸦降落下来，加入了几只早已在啄食一具邪教徒尸体的乌鸦。你正看着，那只渡鸦若无其事地从眼窝里叼出了邪教徒的一只眼睛。老人看着渡鸦，咯咯笑着开口说道。%SPEECH_ON%一个远古的邪恶正试图复苏，从祭品的鲜血和这些邪教徒的狂热中汲取力量。他们一直在各地抓捕倒霉的受害者，在人类聚居地附近安营扎寨，像寄生虫一样以人为食。随着力量增长，他们会越来越大胆，把目标转向更大的聚居地。那些氏族战士似乎想阻止邪教徒达成目的。据说很久以前，古神击败并封印了这个邪恶，看来我们得再来一次了。%SPEECH_OFF%远处传来隆隆雷声，正啄食邪教徒尸体的渡鸦和乌鸦尖叫着飞上天空。你惊恐地看着那具死去的邪教徒把血淋淋的脸转向你，它剩下的那只眼睛似乎在泛着红光跳动。你后颈的汗毛竖了起来，那具尸体开始说话。%SPEECH_ON%你的时代已经过去，我的时代才刚刚开始。%SPEECH_OFF%雷声炸得更响了，这次更近。你看着地上那个恐怖之物开始朝你爬来。那邪教徒显然还没死，他咕噜咕噜地笑着，用剩下的那只眼睛盯着你。老人慢慢站起身，朝你眨了眨眼，踱步走到那恐怖的邪教徒跟前，用一把斧锤砸碎了它的头骨。%SPEECH_ON%走着瞧吧。%SPEECH_OFF%}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "看来那些氏族战士和这些邪教徒有一笔账要算。",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
			}

		});
	}

	function onUpdateScore()
	{
		if (this.World.getTime().Days < 5) return 
		local currentTile = this.World.State.getPlayer().getTile();

		if (!currentTile.HasRoad)
		{
			return;
		}


		this.m.Score = 20;
	}

	function onPrepare()
	{
	}

	function onPrepareVariables( _vars )
	{
	}

	function onClear()
	{
	}

});

