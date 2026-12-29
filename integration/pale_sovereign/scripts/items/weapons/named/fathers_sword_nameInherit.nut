this.fathers_sword_nameInherit <- this.inherit("scripts/items/weapons/named/fathers_sword", {

	function create()
	{
        this.m.BBF_SkipBaseBake <- true;
		this.fathers_sword.create();
		this.m.Description = "";
	}

	function onSerialize( _out )
	{
		this.fathers_sword.onSerialize(_out);
		_out.writeString(this.m.Description);
	}

	function onDeserialize( _in )
	{
		this.fathers_sword.onDeserialize(_in);
		this.m.Description = _in.readString();
	}

});
