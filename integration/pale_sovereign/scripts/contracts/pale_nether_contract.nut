// Shared base class for Pale Sovereign repeatable Pale Castle (A1-A4) and Undead City / Ruled Town (B1-B4) contracts.
this.pale_nether_contract <- this.inherit("scripts/contracts/contract", {
    m = {
        Target = null,
        Destination = null,
        AuxParty = null,
        Title = "冥府军令"
    },

    function create()
    {
        this.contract.create();
        this.m.TimeOut = ::Time.getVirtualTimeF() + ::World.getTime().SecondsPerDay * 5.0;
        this.m.Flags.set("IsPaleContract", true);
    }

    function isPaleContract()
    {
        return true;
    }

    function getBanner()
    {
        return "ui/banners/" + ::World.Assets.getBanner() + "s";
    }

    function isValid()
    {
        if (!::PaleSovereign.isActive())
            return false;
        if (this.m.Home == null || this.m.Home.isNull() || !this.m.Home.isAlive())
            return false;
        return this.contract.isValid();
    }

    function getSkulls()
    {
        local s = this.m.Flags.getAsInt("PaleSkulls");
        if (s >= 1 && s <= 3)
            return s;
        local d = this.getDifficultyMult();
        return d < 0.90 ? 1 : (d <= 1.12 ? 2 : 3);
    }

    function setupPalePayment( _baseCrowns )
    {
        this.m.Payment.Pool = _baseCrowns * this.getPaymentMult() * ::Math.pow(this.getDifficultyMult(), ::Const.World.Assets.ContractRewardPOW) * this.getReputationToPaymentMult();
        this.m.Payment.Completion = 1.0;
        this.m.Payment.Advance = 0.0;
        this.m.Payment.Count = 0.0;
    }

    function onPrepareVariables( _vars )
    {
        local homeName = (this.m.Home != null && !this.m.Home.isNull()) ? this.m.Home.getName() : "据点";
        _vars.push(["home", homeName]);
        _vars.push(["townname", homeName]);
    }

    function cleanupSpawnedEntities()
    {
        if (this.m.Destination != null && !this.m.Destination.isNull())
        {
            try
            {
                this.m.Destination.getSprite("selection").Visible = false;
                this.m.Destination.setOnEnterCallback(null);
            }
            catch (e) {}
            if (this.m.Flags.get("PaleTempLocation") == true && this.m.Destination.isAlive())
            {
                try { this.m.Destination.die(); } catch (e) {}
            }
        }
        foreach (ref in [this.m.Target, this.m.AuxParty])
        {
            if (ref != null && !ref.isNull() && ref.isAlive())
            {
                try
                {
                    ref.getSprite("selection").Visible = false;
                    ref.setOnCombatWithPlayerCallback(null);
                    ref.die();
                }
                catch (e) {}
            }
        }
        if (this.m.Home != null && !this.m.Home.isNull())
        {
            try { this.m.Home.getSprite("selection").Visible = false; } catch (e) {}
        }
    }

    function onClear()
    {
        if (this.m.IsActive)
        {
            this.cleanupSpawnedEntities();
            local f = ::World.FactionManager.getFaction(this.getFaction());
            if (f != null)
                f.setActive(true);
        }
    }

    function cancel()
    {
        this.onCancel();
    }

    function onSerialize( _out )
    {
        _out.writeU32((this.m.Target != null && !this.m.Target.isNull() && this.m.Target.isAlive()) ? this.m.Target.getID() : 0);
        _out.writeU32((this.m.Destination != null && !this.m.Destination.isNull() && this.m.Destination.isAlive()) ? this.m.Destination.getID() : 0);
        _out.writeU32((this.m.AuxParty != null && !this.m.AuxParty.isNull() && this.m.AuxParty.isAlive()) ? this.m.AuxParty.getID() : 0);
        this.contract.onSerialize(_out);
    }

    function onDeserialize( _in )
    {
        local targetID = _in.readU32();
        local destID = _in.readU32();
        local auxID = _in.readU32();
        if (targetID != 0)
        {
            local e = ::World.getEntityByID(targetID);
            if (e != null)
                this.m.Target = ::WeakTableRef(e);
        }
        if (destID != 0)
        {
            local e = ::World.getEntityByID(destID);
            if (e != null)
                this.m.Destination = ::WeakTableRef(e);
        }
        if (auxID != 0)
        {
            local e = ::World.getEntityByID(auxID);
            if (e != null)
                this.m.AuxParty = ::WeakTableRef(e);
        }
        this.contract.onDeserialize(_in);
    }
});
