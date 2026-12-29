import Toybox.ActivityMonitor;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.UserProfile;
import Toybox.WatchUi;

//! How my heart is doing over the weeks. Only from my own watch, and only for me.
class ProgressView extends WatchUi.View {
    private const CHART_DAYS = 42;

    private var _page as Number = 0;
    private var _log as Array<Number> = [] as Array<Number>;

    function initialize() {
        View.initialize();
    }

    function onShow() as Void {
        HeartLog.record();
        _log = HeartLog.load();
    }

    function turnPage() as Void {
        _page = 1 - _page;
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Dc) as Void {
        Screen.clear(dc);
        if (_page == 0) {
            drawResting(dc);
        } else {
            drawFitness(dc);
        }
        var cell = Screen.px(dc, 6);
        for (var i = 0; i < 2; i++) {
            dc.setColor(i == _page ? Palette.LIGHT : Palette.DARK, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(dc.getWidth() / 2 - 2 * cell + i * 3 * cell, Screen.px(dc, 361), cell, cell);
        }
    }

    private function drawResting(dc as Dc) as Void {
        var cx = dc.getWidth() / 2;
        Screen.title(dc, Texts.get(Rez.Strings.RestingTitle));
        var profile = UserProfile.getProfile();
        drawValue(dc, Screen.px(dc, 123), Texts.rate(profile.restingHeartRate), Texts.get(Rez.Strings.Today));
        drawValue(dc, Screen.px(dc, 264), Texts.rate(profile.averageRestingHeartRate), Texts.get(Rez.Strings.Average));

        drawChart(dc, Screen.px(dc, 69), Screen.px(dc, 166), Screen.px(dc, 78));

        var today = HeartLog.today();
        var trend = HeartLog.trend(_log, today);
        var first = Rez.Strings.TrendSteady;
        var second = Texts.get(Rez.Strings.TrendSteadyHint);
        if (trend[0] == Trend.NEEDS_DAYS) {
            first = Rez.Strings.TrendWait;
            second = trend[1].toString() + " " + Texts.get(trend[1] == 1 ? Rez.Strings.MoreDay : Rez.Strings.MoreDays);
        } else if (trend[0] == Trend.LOWER) {
            first = Rez.Strings.TrendLower;
            second = Texts.get(Rez.Strings.TrendLowerHint);
        } else if (trend[0] == Trend.HIGHER) {
            first = Rez.Strings.TrendHigher;
            second = Texts.get(Rez.Strings.TrendHigherHint);
        }
        var text = Texts.get(first);
        if (trend[0] == Trend.LOWER || trend[0] == Trend.HIGHER) {
            text = text + " " + trend[1].toString();
        }
        Pixel.write(dc, cx, Screen.px(dc, 276), Screen.px(dc, 310), Screen.px(dc, 3), text, Palette.LIGHT);
        dc.setColor(Palette.BRIGHT, Graphics.COLOR_TRANSPARENT);
        Pixel.paragraph(dc, cx, Screen.px(dc, 292), Graphics.FONT_XTINY, Screen.px(dc, 250), second, Palette.BRIGHT);
    }

    private function drawValue(dc as Dc, cx as Number, value as String, label as String) as Void {
        Pixel.write(dc, cx, Screen.px(dc, 103), Screen.px(dc, 120), Screen.px(dc, 5), value, 0xFFFFFF);
        Pixel.write(dc, cx, Screen.px(dc, 137), Screen.px(dc, 126), Screen.px(dc, 3), label, Palette.MID);
    }

    //! One square per day for six weeks, today on the right. A day without a value stays empty.
    private function drawChart(dc as Dc, left as Number, top as Number, height as Number) as Void {
        var step = (dc.getWidth() - 2 * left) / CHART_DAYS;
        var width = step * CHART_DAYS;
        left = (dc.getWidth() - width) / 2;
        var today = HeartLog.today();
        var values = HeartLog.between(_log, today + 1 - CHART_DAYS, today + 1);
        dc.setColor(Palette.DARK, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < 6; i++) {
            // One tick per week
            dc.fillRectangle(left + i * 7 * step, top + height + step / 2, 6 * step, step / 2);
        }
        if (values.size() == 0) {
            Pixel.write(dc, dc.getWidth() / 2, top + height / 2, width, Screen.px(dc, 3), Texts.get(Rez.Strings.NoValues), Palette.MID);
            return;
        }
        var low = values[0];
        var high = values[0];
        for (var i = 1; i < values.size(); i++) {
            if (values[i] < low) { low = values[i]; }
            if (values[i] > high) { high = values[i]; }
        }
        // At least 10 beats high, so that small ups and downs look small
        var range = high - low < 10 ? 10 : high - low;
        low = (low + high - range) / 2;
        for (var i = 0; i < _log.size(); i += 2) {
            var day = _log[i] - (today + 1 - CHART_DAYS);
            if (day >= 0 && day < CHART_DAYS) {
                var y = top + height - step - (_log[i + 1] - low) * (height - step) / range;
                dc.setColor(day >= CHART_DAYS - HeartLog.RECENT_DAYS ? Palette.LIGHT : Palette.MID, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(left + day * step, y, step, step);
            }
        }
    }

    private function drawFitness(dc as Dc) as Void {
        var cx = dc.getWidth() / 2;
        Screen.title(dc, Texts.get(Rez.Strings.FitnessTitle));

        var profile = UserProfile.getProfile();
        var vo2 = (profile has :vo2maxRunning) ? profile.vo2maxRunning : null;
        drawRow(dc, 98, Texts.get(Rez.Strings.Vo2), Texts.rate(vo2));

        var info = ActivityMonitor.getInfo();
        var week = info.activeMinutesWeek;
        var goal = info.activeMinutesWeekGoal;
        var minutes = week == null ? null : week.total;
        drawRow(dc, 164, Texts.get(Rez.Strings.ActiveWeek), Texts.rate(minutes) + "/" + Texts.rate(goal));
        if (minutes != null && goal != null && goal > 0) {
            drawBlocks(dc, cx, 212, 10, minutes >= goal ? 10 : minutes * 10 / goal, Palette.BRIGHT);
        }

        // Garmin's move bar: fills up while you sit, empties when you walk
        var level = MoveReminder.level();
        Pixel.write(dc, cx, Screen.px(dc, 254), Screen.px(dc, 280), Screen.px(dc, 3), Texts.get(Rez.Strings.MoveBar), Palette.MID);
        drawBlocks(dc, cx, 271, 5, level, Palette.LIGHT);
        Pixel.write(dc, cx, Screen.px(dc, 314), Screen.px(dc, 270), Screen.px(dc, 3),
            Texts.get(level > 0 ? Rez.Strings.TimeToMove : Rez.Strings.MovedLately), Palette.LIGHT);
    }

    private function drawRow(dc as Dc, y as Number, label as String, value as String) as Void {
        var top = Screen.px(dc, y);
        Pixel.write(dc, dc.getWidth() / 2, top, Screen.px(dc, 300), Screen.px(dc, 3), label, Palette.MID);
        Pixel.write(dc, dc.getWidth() / 2, top + Screen.px(dc, 29), Screen.px(dc, 280), Screen.px(dc, 4), value, 0xFFFFFF);
    }

    private function drawBlocks(dc as Dc, cx as Number, y as Number, count as Number, filled as Number, color as Number) as Void {
        var size = Screen.px(dc, 15);
        var gap = Screen.px(dc, 5);
        var left = cx - (count * (size + gap) - gap) / 2;
        for (var i = 0; i < count; i++) {
            dc.setColor(i < filled ? color : Palette.DARK, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(left + i * (size + gap), Screen.px(dc, y), size, size);
        }
    }
}

class ProgressDelegate extends WatchUi.BehaviorDelegate {
    private var _view as ProgressView;

    function initialize(view as ProgressView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    function onTap(event as ClickEvent) as Boolean {
        _view.turnPage();
        return true;
    }

    function onNextPage() as Boolean {
        _view.turnPage();
        return true;
    }

    function onPreviousPage() as Boolean {
        _view.turnPage();
        return true;
    }
}

//! Slow breathing: 5 seconds in, 5 seconds out, no holding. The heart grows and shrinks with it.
class BreatheView extends WatchUi.View {
    private const HALF_MS = 5000;

    private var _model as HeartModel;
    private var _startedAt as Number;
    private var _half as Number = -1;

    function initialize(model as HeartModel) {
        View.initialize();
        _model = model;
        _startedAt = System.getTimer();
    }

    function onShow() as Void {
        _model.isBreathing = true;
        _model.isAnimated = true;
    }

    function onHide() as Void {
        _model.isBreathing = false;
        _model.isAnimated = false;
    }

    function onUpdate(dc as Dc) as Void {
        var time = System.getTimer() - _startedAt;
        var half = time / HALF_MS;
        var isIn = half % 2 == 0;
        if (half != _half) {
            _half = half;
            _model.breatheCue(isIn);
        }

        Screen.clear(dc);
        var cx = dc.getWidth() / 2;
        Pixel.write(dc, cx, Screen.px(dc, 55), Screen.px(dc, 240), Screen.px(dc, 5),
            Texts.get(isIn ? Rez.Strings.BreatheIn : Rez.Strings.BreatheOut), Palette.LIGHT);

        // Width and height take turns, so the heart grows in many small steps
        var grown = (time % HALF_MS) * 11 / HALF_MS;
        if (!isIn) {
            grown = 10 - grown;
        }
        var cell = Screen.px(dc, 4);
        var rate = _model.sensor.getRate();
        HeartArt.draw(dc, cx, Screen.px(dc, 178), cell + (grown + 1) / 2, cell + grown / 2,
            rate == null ? Palette.NOBODY : Palette.MINE, false);

        Pixel.write(dc, cx, Screen.px(dc, 308), Screen.px(dc, 200), Screen.px(dc, 5), Texts.rate(rate), 0xFFFFFF);
        Pixel.write(dc, cx, Screen.px(dc, 348), Screen.px(dc, 230), Screen.px(dc, 3), Texts.get(Rez.Strings.TapToEnd), Palette.MID);
    }
}

class BreatheDelegate extends WatchUi.BehaviorDelegate {
    private var _model as HeartModel;

    function initialize(model as HeartModel) {
        BehaviorDelegate.initialize();
        _model = model;
    }

    //! Tap or start button
    function onSelect() as Boolean {
        _model.endBreathing();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }

    function onBack() as Boolean {
        return onSelect();
    }
}

//! The high heart rate message
class AlertView extends WatchUi.View {
    private const SHORT_MS = 12000;

    var kind as Number;
    private var _model as HeartModel;
    var shownAt as Number;
    private var _isVisible as Boolean = false;
    private static var _open as AlertView? = null;

    function initialize(model as HeartModel, alert as Number) {
        View.initialize();
        _model = model;
        kind = alert;
        shownAt = System.getTimer();
    }

    static function isOpen() as Boolean {
        return _open != null;
    }

    //! Open the message, or change the one that is still open
    static function show(model as HeartModel, alert as Number) as Void {
        var open = _open;
        if (open != null) {
            open.kind = alert;
            open.shownAt = System.getTimer();
            WatchUi.requestUpdate();
            return;
        }
        var view = new AlertView(model, alert);
        _open = view;
        if (MessageView.giveWay()) {
            WatchUi.switchToView(view, new AlertDelegate(model, view), WatchUi.SLIDE_UP);
        } else {
            WatchUi.pushView(view, new AlertDelegate(model, view), WatchUi.SLIDE_UP);
        }
    }

    //! Nobody wants to press buttons on a run: "slow down" goes away by itself
    static function expire(now as Number) as Void {
        var open = _open;
        if (open != null && open.isOver(now)) {
            close();
        }
    }

    function isOver(now as Number) as Boolean {
        return _isVisible && kind == Alert.SLOW_DOWN && now - shownAt > SHORT_MS;
    }

    function onShow() as Void {
        _isVisible = true;
    }

    function onHide() as Void {
        _isVisible = false;
    }

    static function close() as Void {
        if (_open != null) {
            _open = null;
            WatchUi.popView(WatchUi.SLIDE_DOWN);
        }
    }

    static function replaceWith(view as WatchUi.View, delegate as WatchUi.BehaviorDelegate) as Void {
        _open = null;
        WatchUi.switchToView(view, delegate, WatchUi.SLIDE_UP);
    }

    function onUpdate(dc as Dc) as Void {
        var age = System.getTimer() - shownAt;
        Screen.clear(dc);
        var cx = dc.getWidth() / 2;
        if (kind == Alert.HELP) {
            drawHelp(dc, cx);
            return;
        }
        var color = age / 1000 % 2 == 0 ? Palette.LIGHT : Palette.MID;
        var cell = Screen.px(dc, 4);
        Pixel.frame(dc, Screen.px(dc, 41), Screen.px(dc, 77), Screen.px(dc, 308), Screen.px(dc, 236), cell, color);
        Pixel.icon(dc, cx, Screen.px(dc, 42), Screen.px(dc, 5), kind == Alert.REST ? Pixel.ICON_WARN : Pixel.ICON_DOWN, color);
        var title = kind == Alert.REST ? Rez.Strings.HighPulse : Rez.Strings.SlowDown;
        Pixel.write(dc, cx, Screen.px(dc, 116), Screen.px(dc, 250), Screen.px(dc, 5), Texts.get(title), Palette.LIGHT);
        Pixel.write(dc, cx, Screen.px(dc, 176), Screen.px(dc, 200), Screen.px(dc, 8), Texts.rate(_model.sensor.getRate()), 0xFFFFFF);

        var text = Rez.Strings.SlowDownHint;
        if (kind == Alert.EASE_OFF) {
            text = Rez.Strings.EaseOffHint;
        } else if (kind == Alert.REST) {
            text = Rez.Strings.RestHint;
        }
        Pixel.paragraph(dc, cx, Screen.px(dc, 218), Graphics.FONT_XTINY, Screen.px(dc, 262), Texts.get(text), Palette.LIGHT);
        var hint = kind == Alert.SLOW_DOWN ? Rez.Strings.TapToClose : Rez.Strings.TapToBreathe;
        Pixel.write(dc, cx, Screen.px(dc, 336), Screen.px(dc, 250), Screen.px(dc, 3), Texts.get(hint), Palette.BRIGHT);
    }

    //! In Garmin's font and without any decoration: this must be easy to read
    private function drawHelp(dc as Dc, cx as Number) as Void {
        var font = Graphics.FONT_XTINY;
        var texts = [Rez.Strings.HelpRest, Rez.Strings.HelpUnwell, Rez.Strings.HelpEmergency] as Array<ResourceId>;
        var widths = [Screen.px(dc, 290), Screen.px(dc, 330), Screen.px(dc, 310)] as Array<Number>;
        var gap = Screen.px(dc, 10);
        var height = 2 * gap;
        for (var i = 0; i < 3; i++) {
            height += Pixel.wrap(dc, Texts.get(texts[i]), font, widths[i]).size() * dc.getFontHeight(font);
        }
        var top = (dc.getHeight() - height) / 2;
        for (var i = 0; i < 3; i++) {
            top = gap + Pixel.paragraph(dc, cx, top, font, widths[i], Texts.get(texts[i]), i == 2 ? 0xFFFFFF : Palette.LIGHT);
        }
    }
}

class AlertDelegate extends WatchUi.BehaviorDelegate {
    private var _model as HeartModel;
    private var _view as AlertView;

    function initialize(model as HeartModel, view as AlertView) {
        BehaviorDelegate.initialize();
        _model = model;
        _view = view;
    }

    function onSelect() as Boolean {
        var offerBreathing = _view.kind == Alert.EASE_OFF || _view.kind == Alert.REST;
        if (offerBreathing) {
            AlertView.replaceWith(new BreatheView(_model), new BreatheDelegate(_model));
        } else {
            AlertView.close();
        }
        return true;
    }

    function onBack() as Boolean {
        AlertView.close();
        return true;
    }
}
