import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! Positions as a share of the screen size. tools/preview.py reads these numbers too.
module Layout {
    const HEART_SIZE = 0.56;
    const HEART_Y = 0.46;
    const HEART_BPM_Y = 0.49;
    const TITLE_Y = 0.12;
    const FRIEND_Y = 0.79;
    const STATUS_Y = 0.89;

    const RUN_HEART_SIZE = 0.20;
    const RUN_HEART_Y = 0.36;
    const RUN_NAME_Y = 0.50;
    const RUN_BPM_Y = 0.63;
    const RUN_LEFT_X = 0.28;
    const RUN_RIGHT_X = 0.72;
    const RUN_TIME_Y = 0.15;
    const RUN_DISTANCE_Y = 0.79;
}

class MainView extends WatchUi.View {
    private const GRAY = 0xAAAAAA;
    private const CENTER = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;

    private var _model as HeartModel;
    private var _texts as Dictionary<ResourceId, String> = {} as Dictionary<ResourceId, String>;
    private var _width as Number = 0;
    private var _height as Number = 0;

    function initialize(model as HeartModel) {
        View.initialize();
        _model = model;
    }

    function onLayout(dc as Dc) as Void {
        _width = dc.getWidth();
        _height = dc.getHeight();
    }

    function onShow() as Void {
        // The Venu 4 has no menu gesture of its own. This shows the hint for the left swipe.
        if (self has :setActionMenuIndicator) {
            setActionMenuIndicator({ :enabled => true });
        }
    }

    //! True if a touch at this point is on the big heart
    function isOnHeart(x as Number, y as Number) as Boolean {
        var reach = _width * (Layout.HEART_SIZE / 2 + 0.04);
        var dx = (x - _width / 2).toFloat();
        var dy = (y - _height * Layout.HEART_Y).toFloat();
        return dx.abs() < reach && dy.abs() < reach;
    }

    function onUpdate(dc as Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        if (_model.run.isActive()) {
            drawRun(dc);
        } else {
            drawHeart(dc);
        }
        text(dc, 0.5, Layout.STATUS_Y, 0.52, [Graphics.FONT_XTINY], str(_model.getStatusText()), GRAY);
    }

    private function drawHeart(dc as Dc) as Void {
        var showFriend = _model.getFeel() == Feel.FRIEND;
        var bpm = showFriend ? _model.getFriendRate() : _model.sensor.getRate();
        var colors = showFriend ? HeartArt.FRIEND : HeartArt.MINE;
        var beat = showFriend ? _model.friendBeat : _model.myBeat;

        var title = str(Rez.Strings.MyPulse);
        if (showFriend) {
            title = str(Rez.Strings.PulseOf) + " " + friendName();
        }
        text(dc, 0.5, Layout.TITLE_Y, 0.60, SMALL_FONTS, title, colors[1]);
        heart(dc, 0.5, Layout.HEART_Y, Layout.HEART_SIZE, bpm, colors, beat.frame);
        text(dc, 0.5, Layout.HEART_BPM_Y, 0.36, NUMBER_FONTS, rate(bpm), Graphics.COLOR_WHITE);

        // The other person in one line
        if (showFriend) {
            var mine = str(Rez.Strings.Me) + " " + rate(_model.sensor.getRate());
            text(dc, 0.5, Layout.FRIEND_Y, 0.70, SMALL_FONTS, mine, HeartArt.MINE[1]);
        } else {
            var friend = friendName() + " " + rate(_model.getFriendRate());
            text(dc, 0.5, Layout.FRIEND_Y, 0.70, SMALL_FONTS, friend, HeartArt.FRIEND[1]);
        }
    }

    private function drawRun(dc as Dc) as Void {
        text(dc, 0.5, Layout.RUN_TIME_Y, 0.55, TIME_FONTS, duration(_model.run.getTimerMs()), Graphics.COLOR_WHITE);
        person(dc, Layout.RUN_LEFT_X, str(Rez.Strings.Me), _model.sensor.getRate(), HeartArt.MINE, _model.myBeat.frame);
        person(dc, Layout.RUN_RIGHT_X, friendName(), _model.getFriendRate(), HeartArt.FRIEND, _model.friendBeat.frame);
        text(dc, 0.5, Layout.RUN_DISTANCE_Y, 0.70, SMALL_FONTS, distance(_model.run.getDistance()), Graphics.COLOR_WHITE);
    }

    private function person(dc as Dc, x as Float, name as String, bpm as Number?, colors as Array<Number>, frame as Number) as Void {
        heart(dc, x, Layout.RUN_HEART_Y, Layout.RUN_HEART_SIZE, bpm, colors, frame / 2);
        text(dc, x, Layout.RUN_NAME_Y, 0.42, [Graphics.FONT_XTINY], name, colors[1]);
        text(dc, x, Layout.RUN_BPM_Y, 0.38, NUMBER_FONTS, rate(bpm), Graphics.COLOR_WHITE);
    }

    //! A gray, still heart means that there is no current pulse to show
    private function heart(dc as Dc, x as Float, y as Float, size as Float, bpm as Number?, colors as Array<Number>, frame as Number) as Void {
        var cell = (_width * size / HeartArt.COLS + 0.5).toNumber() + frame;
        HeartArt.draw(dc, (_width * x).toNumber(), (_height * y).toNumber(), cell, bpm == null ? HeartArt.GRAY : colors);
    }

    // Largest first: text() takes the first one that fits
    private const NUMBER_FONTS = [Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_NUMBER_MILD, Graphics.FONT_LARGE, Graphics.FONT_SMALL] as Array<FontDefinition>;
    private const TIME_FONTS = [Graphics.FONT_NUMBER_MILD, Graphics.FONT_LARGE, Graphics.FONT_SMALL] as Array<FontDefinition>;
    private const SMALL_FONTS = [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY] as Array<FontDefinition>;

    //! Centered text in the largest given font that is not wider than the share maxWidth
    private function text(dc as Dc, x as Float, y as Float, maxWidth as Float, fonts as Array<FontDefinition>, value as String, color as Number) as Void {
        var font = fonts[fonts.size() - 1];
        for (var i = 0; i < fonts.size(); i++) {
            if (dc.getTextWidthInPixels(value, fonts[i]) <= _width * maxWidth) {
                font = fonts[i];
                break;
            }
        }
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(_width * x, _height * y, font, value, CENTER);
    }

    private function str(id as ResourceId) as String {
        var value = _texts[id];
        if (value == null) {
            value = WatchUi.loadResource(id) as String;
            _texts[id] = value;
        }
        return value;
    }

    private function friendName() as String {
        return _model.link.friendName.length() > 0 ? _model.link.friendName : str(Rez.Strings.Friend);
    }

    private function rate(bpm as Number?) as String {
        return bpm == null ? "--" : bpm.toString();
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
        var unit = str(miles ? Rez.Strings.Miles : Rez.Strings.Km);
        if (meters == null) {
            return "-- " + unit;
        }
        return (meters / (miles ? 1609.344 : 1000.0)).format("%.2f") + " " + unit;
    }
}
