// Кнопка «Владение» / «Штурм» слева внизу экрана города.
var conquest_createDIV = WorldTownScreenMainDialogModule.prototype.createDIV;
WorldTownScreenMainDialogModule.prototype.createDIV = function (_parentDiv)
{
    conquest_createDIV.call(this, _parentDiv);
    var self = this;
    var footerButtonBar = this.mDialogContainer.findDialogFooterContainer().find('.l-button-bar');
    this.mConquestLayout = $('<div class="l-conquest-button display-none"/>');
    footerButtonBar.append(this.mConquestLayout);
    this.mConquestButton = this.mConquestLayout.createTextButton("Conquest", function ()
    {
        SQ.call(self.mSQHandle, 'onConquestButtonPressed');
    }, '', 1);
};

var conquest_destroyDIV = WorldTownScreenMainDialogModule.prototype.destroyDIV;
WorldTownScreenMainDialogModule.prototype.destroyDIV = function ()
{
    if (this.mConquestButton)
    {
        this.mConquestButton.remove();
        this.mConquestButton = null;
    }

    if (this.mConquestLayout)
    {
        this.mConquestLayout.remove();
        this.mConquestLayout = null;
    }

    conquest_destroyDIV.call(this);
};

var conquest_loadFromData = WorldTownScreenMainDialogModule.prototype.loadFromData;
WorldTownScreenMainDialogModule.prototype.loadFromData = function (_data)
{
    conquest_loadFromData.call(this, _data);

    if (this.mConquestLayout && 'ConquestOwned' in _data)
    {
        this.mConquestButton.changeButtonText(_data['ConquestLabel']);
        this.mConquestLayout.removeClass('display-none').addClass('display-block');
    }
    else if (this.mConquestLayout)
    {
        this.mConquestLayout.removeClass('display-block').addClass('display-none');
    }
};
