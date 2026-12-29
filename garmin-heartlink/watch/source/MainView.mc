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
    private const BOTH_Y = 164;
    private const BOTH_CELL = 6;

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
        _model.isMainVisible = true;
        _model.isTyping = false;
        // The Venu 4 has no menu gesture of its own. This shows the hint for the left swipe.
        if (self has :setActionMenuIndicator) {
            setActionMenuIndicator({ :enabled => true });
        }
    }

    function onHide() as Void {
        _model.isMainVisible = false;
    }

    //! True if a touch at this point is on the big heart, or on one of both
    function isOnHeart(x as Number, y as Number) as Boolean {
        var isOne = _model.getPage() == Page.ONE;
        var dx = x - _width / 2;
        var dy = y - _width * (isOne ? HEART_Y : BOTH_Y) / 390;
        return dx.abs() < _width * (isOne ? 125 : 170) / 390 && dy.abs() < _width * (isOne ? 125 : 95) / 390;
    }

    function onUpdate(dc as Dc) as Void {
        Screen.clear(dc);
        if (_model.run.isActive()) {
            drawRun(dc);
        } else {
            if (_model.getPage() == Page.ONE) {
                drawHeart(dc);
            } else {
                drawBoth(dc);
            }
            drawPages(dc);
        }
        var status = _model.run.isActive() ? getRunStatus() : _model.getStatusText();
        Pixel.write(dc, _width / 2, Screen.px(dc, 341), Screen.px(dc, 256), Screen.px(dc, 3), status, Palette.MID);
    }

    private function drawHeart(dc as Dc) as Void {
        var cx = _width / 2;
        var cy = Screen.px(dc, HEART_Y);
        var showFriend = _model.isViewedPlaying() || _model.getFeelChoice() == Feel.FRIEND;
        var myRate = _model.sensor.getRate();
        var friendRate = _model.getFriendRate();
        var bpm = showFriend ? friendRate : myRate;
        var colors = showFriend ? _model.getFriendColors() : Palette.MINE;
        var frame = showFriend ? _model.getFriendFrame() : _model.myBeat.frame;

        drawRoute(dc, cx, Screen.px(dc, 24));
        var title = showFriend ? _model.getViewedName() : Texts.get(Rez.Strings.Me);
        Pixel.write(dc, cx, Screen.px(dc, 51), Screen.px(dc, 210), Screen.px(dc, 3), title, Palette.BRIGHT);

        var numbers = 0xFFFFFF;
        if (bpm == null) {
            bpm = showFriend ? _model.getClosedRate() : null;
            colors = bpm != null ? Palette.dim(colors) : Palette.NOBODY;
            numbers = Palette.OLD;
            frame = 0;
        }
        var cell = Screen.px(dc, HEART_CELL);
        // First thump: bigger all over. Second: only wider.
        HeartArt.draw(dc, cx, cy, cell + (frame > 0 ? 1 : 0), cell + (frame > 1 ? 1 : 0), colors, showFriend);
        if (frame == 2) {
            drawSparks(dc, cx, cy, cell, colors[1]);
        }
        drawSending(dc, cx, cy, cell);
        Pixel.writeOutlined(dc, cx, cy - cell / 2, cell * 15, Screen.px(dc, 9), Texts.rate(bpm), numbers);

        // The other person in one line
        var y = Screen.px(dc, 310);
        if (showFriend) {
            drawOther(dc, cx, y, Texts.get(Rez.Strings.Me), myRate, Palette.MINE, false);
        } else if (_model.link.viewed != null) {
            drawOther(dc, cx, y, _model.getViewedName(), friendRate, _model.getFriendColors(), true);
        }
    }

    //! Mine and the friend's, each with its own beat
    private function drawBoth(dc as Dc) as Void {
        var cy = Screen.px(dc, BOTH_Y);
        var cell = Screen.px(dc, BOTH_CELL);
        drawRoute(dc, _width / 2, Screen.px(dc, 30));
        drawOne(dc, Screen.px(dc, 115), cy, cell, Texts.get(Rez.Strings.Me), _model.sensor.getRate(), Palette.MINE, false, _model.myBeat.frame);
        drawOne(dc, Screen.px(dc, 275), cy, cell, _model.getViewedName(), _model.getFriendRate(), _model.getFriendColors(), true, _model.getFriendFrame());
        if (_model.isSending()) {
            // From my heart to the other
            dc.setColor(Palette.MINE[0], Graphics.COLOR_TRANSPARENT);
            var x = Screen.px(dc, 130) + _model.getSendingStep() * Screen.px(dc, 24);
            for (var i = 0; i < 3; i++) {
                dc.fillRectangle(x - i * 3 * cell, cy + Screen.px(dc, 46), 2 * cell, 2 * cell);
            }
        }
    }

    private function drawOne(dc as Dc, cx as Number, cy as Number, cell as Number, name as String, bpm as Number?, colors as Array<Number>, isFriend as Boolean, frame as Number) as Void {
        frame = bpm == null ? 0 : frame;
        var old = isFriend && bpm == null ? _model.getClosedRate() : null;
        HeartArt.draw(dc, cx, cy, cell + (frame > 0 ? 1 : 0), cell + (frame > 1 ? 1 : 0), old != null ? Palette.dim(colors) : (bpm == null ? Palette.NOBODY : colors), isFriend);
        Pixel.write(dc, cx, Screen.px(dc, 254), Screen.px(dc, 138), Screen.px(dc, 3), Pixel.shorten(name, 8), Palette.BRIGHT);
        Pixel.write(dc, cx, Screen.px(dc, 296), Screen.px(dc, 130), Screen.px(dc, 7), Texts.rate(old != null ? old : bpm), old != null ? Palette.OLD : 0xFFFFFF);
    }

    //! Two dots: swipe up or down for the other page
    private function drawPages(dc as Dc) as Void {
        var cell = Screen.px(dc, 5);
        for (var i = 0; i < 2; i++) {
            dc.setColor(i == _model.getPage() ? Palette.BRIGHT : Palette.DARK, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(_width / 2 + (i == 0 ? -2 * cell : cell), Screen.px(dc, 364), cell, cell);
        }
    }

    //! Small heart, name, rate. Only the name gives way when space is short.
    private function drawOther(dc as Dc, cx as Number, cy as Number, name as String, bpm as Number?, colors as Array<Number>, isFriend as Boolean) as Void {
        var cell = Screen.px(dc, 3);
        var old = isFriend && bpm == null ? _model.getClosedRate() : null;
        if (old != null) {
            bpm = old;
            colors = Palette.dim(colors);
        }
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
        var dot = Screen.px(dc, 1);
        HeartArt.draw(dc, left + 4 * cell, cy, dot, dot, bpm == null ? Palette.NOBODY : colors, isFriend);
        Pixel.write(dc, left + iconWidth + nameWidth / 2, cy, nameWidth, cell, name, Palette.BRIGHT);
        Pixel.writeAt(dc, left + iconWidth + nameWidth + 3 * cell, cy - 7 * (cell + 1) / 2, cell + 1, rate, old != null ? Palette.OLD : Palette.LIGHT);
    }

    //! How the friend's data gets here: radio waves, a phone, or a cross
    private function drawRoute(dc as Dc, cx as Number, cy as Number) as Void {
        var link = _model.link.viewed;
        var route = link != null ? link.route : Route.NONE;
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

    //! Sending: my red pixels fly out
    private function drawSending(dc as Dc, cx as Number, cy as Number, cell as Number) as Void {
        if (!_model.isSending()) {
            return;
        }
        var distance = (9 + _model.getSendingStep() * 2) * cell;
        dc.setColor(Palette.MINE[1], Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < RAYS.size(); i++) {
            dc.fillRectangle(cx + RAYS[i][0] * distance / 10 - cell / 2, cy + RAYS[i][1] * distance / 10 - cell / 2, cell, cell);
        }
    }

    private function drawRun(dc as Dc) as Void {
        var cx = _width / 2;
        drawRoute(dc, cx, Screen.px(dc, 24));
        Pixel.write(dc, cx, Screen.px(dc, 58), Screen.px(dc, 240), Screen.px(dc, 5), duration(_model.run.getTimerMs()), Palette.LIGHT);
        var friendPace = _model.getFriendPace();
        if (_model.getFriendRate() == null && friendPace == null && _model.message == null) {
            drawAlone(dc, cx);
            return;
        }
        if (_model.message == null) {
            var tiny = Screen.px(dc, 3);
            drawPace(dc, Screen.px(dc, 108), Screen.px(dc, 90), tiny, Screen.px(dc, 2), _model.run.getPace());
            drawPace(dc, Screen.px(dc, 282), Screen.px(dc, 90), tiny, Screen.px(dc, 2), friendPace);
        }
        drawRunner(dc, Screen.px(dc, 108), Texts.get(Rez.Strings.Me), _model.sensor.getRate(), Palette.MINE, false, _model.myBeat.frame);
        drawRunner(dc, Screen.px(dc, 282), _model.getViewedName(), _model.getFriendRate(), _model.getFriendColors(), true, _model.getFriendFrame());
        dc.setColor(Palette.DARK, Graphics.COLOR_TRANSPARENT);
        var cell = Screen.px(dc, 3);
        for (var y = Screen.px(dc, 108); y < Screen.px(dc, 268); y += 4 * cell) {
            dc.fillRectangle(cx - cell / 2, y, cell, 2 * cell);
        }
        Pixel.write(dc, cx, Screen.px(dc, 300), Screen.px(dc, 280), Screen.px(dc, 4), distance(_model.run.getDistance()), Palette.LIGHT);
        if (_model.message != null) {
            drawMessage(dc, cx);
        }
    }

    //! A run without a friend's pulse: my own numbers, large
    private function drawAlone(dc as Dc, cx as Number) as Void {
        var bpm = _model.sensor.getRate();
        var frame = bpm == null ? 0 : _model.myBeat.frame;
        var cell = Screen.px(dc, 3);
        var cy = Screen.px(dc, 189);
        drawPace(dc, cx, Screen.px(dc, 110), Screen.px(dc, 6), cell, _model.run.getPace());
        HeartArt.draw(dc, Screen.px(dc, 77), cy, cell + (frame > 0 ? 1 : 0), cell + (frame > 1 ? 1 : 0), bpm == null ? Palette.NOBODY : Palette.MINE, false);
        Pixel.write(dc, Screen.px(dc, 228), cy, Screen.px(dc, 210), Screen.px(dc, 12), Texts.rate(bpm), 0xFFFFFF);
        Pixel.write(dc, cx, Screen.px(dc, 278), Screen.px(dc, 290), Screen.px(dc, 5), distance(_model.run.getDistance()), Palette.LIGHT);
    }

    //! Minutes and seconds with a smaller unit behind them, on one baseline
    private function drawPace(dc as Dc, cx as Number, cy as Number, cell as Number, unitCell as Number, seconds as Number?) as Void {
        var digits = Texts.pace(seconds, Pace.STEP);
        var unit = seconds != null ? Texts.paceUnit() : "";
        var gap = seconds != null ? 2 * unitCell : 0;
        var digitsWidth = Pixel.widthOf(digits, cell);
        var left = cx - (digitsWidth + gap + Pixel.widthOf(unit, unitCell)) / 2;
        var bottom = cy - Pixel.GLYPH_ROWS * cell / 2 + Pixel.GLYPH_ROWS * cell;
        Pixel.writeAt(dc, left, bottom - Pixel.GLYPH_ROWS * cell, cell, digits, Palette.LIGHT);
        Pixel.writeAt(dc, left + digitsWidth + gap, bottom - Pixel.GLYPH_ROWS * unitCell, unitCell, unit, Palette.LIGHT);
    }

    //! In a run the lowest line is only for what needs attention
    private function getRunStatus() as String {
        if (_model.run.isPaused()) {
            return Texts.get(Rez.Strings.RunTitle);
        }
        var text = _model.getStatusText();
        if (text.equals(Texts.get(Rez.Strings.TapToSend)) || text.equals(Texts.get(Rez.Strings.AddAFriend))) {
            return "";
        }
        if (_model.link.viewed != null && _model.sensor.getRate() != null && text.equals(Texts.get(Rez.Strings.FriendNoPulse))) {
            return Pixel.shorten(_model.getViewedName(), 9) + " --"; // whose pulse is missing
        }
        return text;
    }

    //! A friend's pulse in a run: over hearts, names and pace. Pulses, time and distance stay visible.
    private function drawMessage(dc as Dc, cx as Number) as Void {
        var pulse = _model.message as Pulse;
        var reply = _model.replyText;
        Pixel.frame(dc, Screen.px(dc, 35), Screen.px(dc, 92), Screen.px(dc, 320), Screen.px(dc, 112), Screen.px(dc, 4), Palette.FRIENDS[pulse.from.friend.color][1]);
        var width = Screen.px(dc, 286);
        if (reply != null) {
            Pixel.write(dc, cx, Screen.px(dc, 148), width, Screen.px(dc, 4), reply, Palette.LIGHT);
            return;
        }
        Pixel.write(dc, cx, Screen.px(dc, 122), width, Screen.px(dc, 4), Texts.nameOr(pulse.from.friend.name), 0xFFFFFF);
        Pixel.write(dc, cx, Screen.px(dc, 150), width, Screen.px(dc, 3), Texts.get(Rez.Strings.SentPulse), Palette.LIGHT);
        Pixel.write(dc, cx, Screen.px(dc, 177), width, Screen.px(dc, 3), Texts.get(Rez.Strings.TapToReply), Palette.BRIGHT);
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
