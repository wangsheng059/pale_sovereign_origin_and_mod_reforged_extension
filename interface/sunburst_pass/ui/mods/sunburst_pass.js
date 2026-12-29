(function () {
    "use strict";
    var backgrounds = [
        "ui/screens/sunburst_pass.jpg",
        "ui/screens/sunburst_twilight.jpg"
    ];
    var chosen = backgrounds[Math.floor(Math.random() * backgrounds.length)];
    var originalShow = MainMenuScreen.prototype.show;
    MainMenuScreen.prototype.show = function () {
        var result = originalShow.apply(this, arguments);
        this.mBackgroundImage.attr("src", Path.GFX + chosen);
        return result;
    };
}());
