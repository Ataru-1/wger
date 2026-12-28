import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! Shared by all screens
module Screen {
    //! All sizes are given for the 390 pixel watch
    function px(dc as Dc, size as Number) as Number {
        return (size * dc.getWidth() + 195) / 390;
    }

    function clear(dc as Dc) as Void {
        dc.setColor(Palette.BLACK, Palette.BLACK);
        dc.clear();
    }

    function title(dc as Dc, text as String) as Void {
        Pixel.write(dc, dc.getWidth() / 2, px(dc, 56), px(dc, 240), px(dc, 3), text, Palette.BRIGHT);
    }
}

class MainView extends WatchUi.View {
    private const HEART_Y = 184;
    private const HEART_CELL = 10;

    private var _model as HeartModel;
    private var _width as Number = 390;

    function initialize(model as HeartModel) {
        View.initialize();
        _model = model;
    }

    function onLayout(dc as Dc) as Void {
        _width = dc.getWidth();
    }

    function onShow() as Void {
        // The Venu 4 has no menu gesture of its own. This shows the hint for the left swipe.
        if (self has :setActionMenuIndicator) {
            setActionMenuIndicator({ :enabled => true });
        }
    }

    //! True if a touch at this point is on the big heart
    function isOnHeart(x as Number, y as Number) as Boolean {
        var reach = _width * 125 / 390;
        var dx = x - _width / 2;
        var dy = y - _width * HEART_Y / 390;
        return dx.abs() < reach && dy.abs() < reach;
    }

    function onUpdate(dc as Dc) as Void {
        Screen.clear(dc);
        if (_model.run.isActive()) {
            drawRun(dc);
        } else {
            drawHeart(dc);
        }
        var status = Texts.get(_model.getStatusText());
        Pixel.write(dc, _width / 2, Screen.px(dc, 341), Screen.px(dc, 256), Screen.px(dc, 3), status, Palette.MID);
    }

    private function drawHeart(dc as Dc) as Void {
        var cx = _width / 2;
        var cy = Screen.px(dc, HEART_Y);
        var showFriend = _model.getFeel() == Feel.FRIEND;
        var myRate = _model.sensor.getRate();
        var friendRate = _model.getFriendRate();
        var bpm = showFriend ? friendRate : myRate;
        var colors = showFriend ? Palette.FRIEND : Palette.MINE;
        var frame = showFriend ? _model.friendBeat.frame : _model.myBeat.frame;

        drawRoute(dc, cx, Screen.px(dc, 24));
        var title = showFriend ? Texts.nameOr(_model.link.friendName) : Texts.get(Rez.Strings.Me);
        Pixel.write(dc, cx, Screen.px(dc, 51), Screen.px(dc, 210), Screen.px(dc, 3), title, Palette.BRIGHT);

        if (bpm == null) {
            colors = Palette.NOBODY;
            frame = 0;
        }
        var cell = Screen.px(dc, HEART_CELL);
        // First thump: bigger all over. Second: only wider.
        HeartArt.draw(dc, cx, cy, cell + (frame > 0 ? 1 : 0), cell + (frame > 1 ? 1 : 0), colors, showFriend);
        if (frame == 2) {
            drawSparks(dc, cx, cy, cell, colors[1]);
        }
        drawEffect(dc, cx, cy, cell);
        Pixel.writeShadowed(dc, cx, cy - cell / 2, cell * 15, Screen.px(dc, 9), Texts.rate(bpm), 0xFFFFFF, Palette.BLACK);

        // The other person in one line
        var y = Screen.px(dc, 310);
        if (showFriend) {
            drawOther(dc, cx, y, Texts.get(Rez.Strings.Me), myRate, Pixel.ICON_HEART, Palette.MINE);
        } else if (_model.link.getStatus() != LinkStatus.NO_FRIENDS) {
            drawOther(dc, cx, y, Texts.nameOr(_model.link.friendName), friendRate, Pixel.ICON_FRIEND, Palette.FRIEND);
        }
    }

    //! Small heart (outlined = friend), name, rate. Only the name gives way when space is short.
    private function drawOther(dc as Dc, cx as Number, cy as Number, name as String, bpm as Number?, icon as Array<String>, colors as Array<Number>) as Void {
        var cell = Screen.px(dc, 3);
        var rate = Texts.rate(bpm);
        var iconWidth = 10 * cell;
        var rateWidth = Pixel.widthOf(rate, cell + 1);
        var room = Screen.px(dc, 290) - iconWidth - rateWidth - 3 * cell;
        name = Pixel.shorten(name, 9);
        var nameWidth = Pixel.canWrite(name) ? Pixel.widthOf(name, cell) : dc.getTextWidthInPixels(name, Graphics.FONT_XTINY);
        if (nameWidth > room) {
            nameWidth = room;
        }
        var left = cx - (iconWidth + nameWidth + 3 * cell + rateWidth) / 2;
        Pixel.icon(dc, left + 4 * cell, cy, cell, icon, bpm == null ? Palette.MID : colors[1]);
        Pixel.write(dc, left + iconWidth + nameWidth / 2, cy, nameWidth, cell, name, Palette.BRIGHT);
        Pixel.writeAt(dc, left + iconWidth + nameWidth + 3 * cell, cy - 7 * (cell + 1) / 2, cell + 1, rate, Palette.LIGHT);
    }

    //! How the friend's data gets here: radio waves, a phone, or a cross
    private function drawRoute(dc as Dc, cx as Number, cy as Number) as Void {
        var route = _model.link.route;
        var cell = Screen.px(dc, 3);
        if (route == Route.DIRECT) {
            Pixel.icon(dc, cx, cy, cell, Pixel.ICON_DIRECT, Palette.BRIGHT);
        } else if (route == Route.PHONE) {
            Pixel.icon(dc, cx, cy, cell, Pixel.ICON_PHONE, Palette.BRIGHT);
        } else {
            Pixel.icon(dc, cx, cy, cell, Pixel.ICON_ALONE, Palette.DARK);
        }
    }

    // Around the heart, in heart pixels from its center
    private const SPARKS = [[-14, -3], [13, -3], [-13, -9], [12, -9], [-10, 7], [9, 7]] as Array<Array<Number>>;

    private function drawSparks(dc as Dc, cx as Number, cy as Number, cell as Number, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < SPARKS.size(); i++) {
            dc.fillRectangle(cx + SPARKS[i][0] * cell, cy + SPARKS[i][1] * cell, cell, cell);
        }
    }

    // Six directions, times 10. Not up or down, where the texts are.
    private const RAYS = [[10, 0], [7, 6], [-7, 6], [-10, 0], [-8, -6], [8, -6]] as Array<Array<Number>>;

    //! Sending: my red pixels fly out. Receiving: the friend's blue ones come in, twice as large.
    private function drawEffect(dc as Dc, cx as Number, cy as Number, cell as Number) as Void {
        var effect = _model.getEffect();
        if (effect == Effect.NONE) {
            return;
        }
        var step = _model.getEffectStep();
        var sending = effect == Effect.SENDING;
        var distance = (sending ? 9 + step * 2 : 19 - step * 2) * cell;
        var size = sending ? cell : 2 * cell;
        dc.setColor(sending ? Palette.MINE[1] : Palette.FRIEND[1], Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < RAYS.size(); i++) {
            dc.fillRectangle(cx + RAYS[i][0] * distance / 10 - size / 2, cy + RAYS[i][1] * distance / 10 - size / 2, size, size);
        }
    }

    private function drawRun(dc as Dc) as Void {
        var cx = _width / 2;
        drawRoute(dc, cx, Screen.px(dc, 24));
        Pixel.write(dc, cx, Screen.px(dc, 64), Screen.px(dc, 240), Screen.px(dc, 5), duration(_model.run.getTimerMs()), Palette.LIGHT);
        drawRunner(dc, Screen.px(dc, 108), Texts.get(Rez.Strings.Me), _model.sensor.getRate(), Palette.MINE, false, _model.myBeat.frame);
        drawRunner(dc, Screen.px(dc, 282), Texts.nameOr(_model.link.friendName), _model.getFriendRate(), Palette.FRIEND, true, _model.friendBeat.frame);
        dc.setColor(Palette.DARK, Graphics.COLOR_TRANSPARENT);
        var cell = Screen.px(dc, 3);
        for (var y = Screen.px(dc, 108); y < Screen.px(dc, 268); y += 4 * cell) {
            dc.fillRectangle(cx - cell / 2, y, cell, 2 * cell);
        }
        Pixel.write(dc, cx, Screen.px(dc, 300), Screen.px(dc, 280), Screen.px(dc, 4), distance(_model.run.getDistance()), Palette.LIGHT);
    }

    private function drawRunner(dc as Dc, cx as Number, name as String, bpm as Number?, colors as Array<Number>, isFriend as Boolean, frame as Number) as Void {
        var cell = Screen.px(dc, 3);
        HeartArt.draw(dc, cx, Screen.px(dc, 134), cell, cell, bpm == null ? Palette.NOBODY : colors, isFriend);
        if (bpm != null && frame == 2) {
            drawSparks(dc, cx, Screen.px(dc, 134), cell, colors[1]);
        }
        Pixel.write(dc, cx, Screen.px(dc, 186), Screen.px(dc, 150), cell, Pixel.shorten(name, 8), Palette.BRIGHT);
        Pixel.write(dc, cx, Screen.px(dc, 238), Screen.px(dc, 150), Screen.px(dc, 8), Texts.rate(bpm), 0xFFFFFF);
    }

    private function duration(ms as Number) as String {
        var seconds = ms / 1000;
        var minutes = seconds / 60;
        var tail = (seconds % 60).format("%02d");
        if (minutes < 60) {
            return minutes.toString() + ":" + tail;
        }
        return (minutes / 60).toString() + ":" + (minutes % 60).format("%02d") + ":" + tail;
    }

    private function distance(meters as Float?) as String {
        var miles = System.getDeviceSettings().distanceUnits == System.UNIT_STATUTE;
        var unit = Texts.get(miles ? Rez.Strings.Miles : Rez.Strings.Km);
        if (meters == null) {
            return "-- " + unit;
        }
        return (meters / (miles ? 1609.344 : 1000.0)).format("%.2f") + " " + unit;
    }
}
