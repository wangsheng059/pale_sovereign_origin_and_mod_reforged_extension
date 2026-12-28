(function () {
    "use strict";
    var originalShow = MainMenuScreen.prototype.show;
    MainMenuScreen.prototype.show = function () {
        var result = originalShow.apply(this, arguments);
        this.mBackgroundImage.attr("src", Path.GFX + "ui/screens/sunburst_pass.jpg");
        return result;
    };
}());
