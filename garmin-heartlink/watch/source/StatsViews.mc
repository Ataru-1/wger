import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

//! What all dashboards share: a title, values with a label, pages
class DashView extends WatchUi.View {
    protected const LEFT = 112;
    protected const RIGHT = 278;
    protected const WIDTH = 158;

    protected var _page as Number = 0;
    protected var _pages as Number = 1;

    function initialize() {
        View.initialize();
    }

    function turn(step as Number) as Void {
        _page = (_page + step + _pages) % _pages;
        WatchUi.requestUpdate();
    }

    //! Tap or start button
    function select() as Void {
        if (_pages > 1) {
            turn(1);
        } else {
            WatchUi.popView(WatchUi.SLIDE_DOWN);
        }
    }

    function onUpdate(dc as Dc) as Void {
        Screen.clear(dc);
        drawPage(dc);
        if (_pages > 1) {
            var cell = Screen.px(dc, 5);
            for (var i = 0; i < _pages; i++) {
                dc.setColor(i == _page ? Palette.LIGHT : Palette.DARK, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(dc.getWidth() / 2 + (6 * i - 3 * _pages + 1) * cell / 2, Screen.px(dc, 364), cell, cell);
            }
        }
    }

    protected function drawPage(dc as Dc) as Void {
    }

    protected function write(dc as Dc, x as Number, y as Number, width as Number, cell as Number, text as String, color as Number) as Void {
        Pixel.write(dc, Screen.px(dc, x), Screen.px(dc, y), Screen.px(dc, width), Screen.px(dc, cell), text, color);
    }

    protected function title(dc as Dc, text as String) as Void {
        write(dc, 195, 48, 220, 3, text, Palette.BRIGHT);
    }

    protected function value(dc as Dc, x as Number, y as Number, width as Number, label as ResourceId, text as String) as Void {
        write(dc, x, y, width, 3, Texts.get(label), Palette.MID);
        write(dc, x, y + 28, width, 4, text, 0xFFFFFF);
    }

    protected function hint(dc as Dc, text as ResourceId) as Void {
        write(dc, 195, 341, 236, 3, Texts.get(text), Palette.BRIGHT);
    }

    //! Nothing to show yet, and how to change that
    protected function drawEmpty(dc as Dc, text as ResourceId, how as ResourceId) as Void {
        var cell = Screen.px(dc, 6);
        HeartArt.draw(dc, dc.getWidth() / 2, Screen.px(dc, 144), cell, cell, Palette.NOBODY, false);
        write(dc, 195, 236, 300, 4, Texts.get(text), Palette.LIGHT);
        Pixel.paragraph(dc, dc.getWidth() / 2, Screen.px(dc, 262), Graphics.FONT_XTINY, Screen.px(dc, 270), Texts.get(how), Palette.BRIGHT);
    }
}

class DashDelegate extends WatchUi.BehaviorDelegate {
    private var _view as DashView;

    function initialize(view as DashView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    function onSelect() as Boolean {
        _view.select();
        return true;
    }

    function onNextPage() as Boolean {
        _view.turn(1);
        return true;
    }

    function onPreviousPage() as Boolean {
        _view.turn(-1);
        return true;
    }
}

//! One run: right after it was saved, or again from the list. With several friends they have pages
//! of their own.
class RunResultView extends DashView {
    private const LINES = 4; // friends on one page
    private const X1 = 104;
    private const X2 = 286;
    private const ROOM = 168;

    private var _run as RunResult;
    private var _title as String;
    private var _people as Array<Friend?> = [] as Array<Friend?>;

    function initialize(run as RunResult, isNew as Boolean) {
        DashView.initialize();
        _run = run;
        _title = isNew ? Texts.get(Rez.Strings.RunSaved) : Texts.daysAgo(HeartLog.today() - run.day);
        var friends = Friends.load();
        for (var i = 0; i < run.friends.size(); i++) {
            _people.add(Friends.findStats(friends, run.friends[i].id));
        }
        if (_people.size() > 1) {
            _pages = 1 + (_people.size() + LINES - 1) / LINES;
        }
    }

    //! Swipe for the friends, tap to close
    function select() as Void {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
    }

    protected function drawPage(dc as Dc) as Void {
        hint(dc, _page < _pages - 1 ? Rez.Strings.SwipeForMore : Rez.Strings.TapToClose);
        if (_page > 0) {
            drawFriends(dc);
            return;
        }
        title(dc, _title);
        write(dc, 195, 87, 280, 6, Texts.distance(_run.meters > 0 ? _run.meters.toFloat() : null), Palette.LIGHT);
        value(dc, X1, 128, ROOM, Rez.Strings.RunTime, Texts.duration(_run.seconds));
        var pace = _run.getPace();
        value(dc, X2, 128, ROOM, Rez.Strings.RunPace, Texts.pace(pace, 1) + (pace != null ? Texts.paceUnit() : ""));
        value(dc, X1, 192, ROOM, Rez.Strings.RunPulse, Texts.known(_run.rate));
        value(dc, X2, 192, ROOM, Rez.Strings.RunHighest, Texts.known(_run.highest));
        var count = _people.size();
        if (count == 0) {
            return;
        }
        write(dc, 195, 263, 300, 3, Texts.get(Rez.Strings.TogetherWith), Palette.MID);
        if (count == 1) {
            drawHeart(dc, 56, 299, 1, 0);
            drawName(dc, 74, 299, 0);
            drawValues(dc, 226, 300, 299, 0);
            return;
        }
        for (var i = 0; i < count; i++) {
            drawHeart(dc, 195 + 32 * i - 16 * (count - 1), 299, 1, i);
        }
    }

    private function drawFriends(dc as Dc) as Void {
        title(dc, Texts.get(Rez.Strings.Together));
        write(dc, 236, 94, 64, 2, Texts.get(Rez.Strings.Pulse), Palette.MID);
        write(dc, 315, 94, 64, 2, Texts.get(Rez.Strings.Pace), Palette.MID);
        for (var i = 0; i < LINES; i++) {
            var index = (_page - 1) * LINES + i;
            if (index < _people.size()) {
                drawHeart(dc, 58, 134 + 50 * i, 2, index);
                drawName(dc, 86, 134 + 50 * i, index);
                drawValues(dc, 236, 315, 134 + 50 * i, index);
            }
        }
    }

    private function drawHeart(dc as Dc, x as Number, y as Number, size as Number, index as Number) as Void {
        var friend = _people[index];
        var cell = Screen.px(dc, size);
        HeartArt.draw(dc, Screen.px(dc, x), Screen.px(dc, y), cell, cell, friend != null ? Palette.FRIENDS[friend.color] : Palette.NOBODY, true);
    }

    private function drawName(dc as Dc, x as Number, y as Number, index as Number) as Void {
        var friend = _people[index];
        Pixel.writeLeft(dc, Screen.px(dc, x), Screen.px(dc, y), Screen.px(dc, 122), Texts.nameOr(friend != null ? friend.name : ""), Palette.BRIGHT);
    }

    //! Average pulse and average pace
    private function drawValues(dc as Dc, x1 as Number, x2 as Number, y as Number, index as Number) as Void {
        var result = _run.friends[index];
        write(dc, x1, y, 54, 3, Texts.known(result.rate), 0xFFFFFF);
        write(dc, x2, y, 90, 3, Texts.pace(result.pace > 0 ? result.pace : null, 1), Palette.LIGHT);
    }
}

//! All runs in numbers, the last ones as bars
class RunsView extends DashView {
    private var _stats as RunStats;

    function initialize() {
        DashView.initialize();
        _stats = new RunStats();
    }

    function select() as Void {
        if (_stats.runs.size() > 0) {
            Menus.openRuns(_stats.runs);
        } else {
            WatchUi.popView(WatchUi.SLIDE_DOWN);
        }
    }

    protected function drawPage(dc as Dc) as Void {
        title(dc, Texts.get(Rez.Strings.RunsTitle));
        if (_stats.count == 0) {
            drawEmpty(dc, Rez.Strings.NoRuns, Rez.Strings.NoRunsHint);
            return;
        }
        value(dc, LEFT, 88, WIDTH, Rez.Strings.RunsTitle, _stats.count.toString());
        value(dc, RIGHT, 88, WIDTH, Rez.Strings.Together, _stats.together.toString());
        value(dc, LEFT, 149, WIDTH, Rez.Strings.Distance, Texts.totalDistance(_stats.meters));
        value(dc, RIGHT, 149, WIDTH, Rez.Strings.RunTime, Texts.hours(_stats.seconds));
        value(dc, 195, 210, 170, Rez.Strings.BestPace, _stats.best > 0 ? Texts.pace(_stats.best, 1) + Texts.paceUnit() : "--");
        drawBars(dc);
        hint(dc, Rez.Strings.TapForRuns);
    }

    //! The distance of each run, the newest on the right. Runs together are brighter.
    private function drawBars(dc as Dc) as Void {
        var cell = Screen.px(dc, 4);
        var bottom = Screen.px(dc, 312);
        var left = dc.getWidth() / 2 - RunStats.MAX * 3 * cell / 2;
        var longest = 1;
        var runs = _stats.runs;
        for (var i = 0; i < runs.size(); i++) {
            longest = runs[i].meters > longest ? runs[i].meters : longest;
        }
        dc.setColor(Palette.DARK, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(left, bottom + cell / 2, (RunStats.MAX * 3 - 1) * cell, cell / 2);
        for (var i = 0; i < runs.size(); i++) {
            var height = 1 + (12.0 * runs[i].meters / longest).toNumber();
            dc.setColor(runs[i].friends.size() > 0 ? Palette.LIGHT : Palette.MID, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(left + (RunStats.MAX - runs.size() + i) * 3 * cell, bottom - height * cell, 2 * cell, height * cell);
        }
    }
}

//! Heart pulses: all, then friend by friend
class PulsesView extends DashView {
    private const LINES = 4;

    private var _counts as Array<TapCount>;
    private var _people as Array<Friend> = [] as Array<Friend>;

    function initialize() {
        DashView.initialize();
        _counts = TapStats.load();
        var friends = Friends.load();
        for (var i = 0; i < friends.size(); i++) {
            if (TapStats.find(_counts, friends[i].statsId()) != null) {
                _people.add(friends[i]);
            }
        }
        _pages = 1 + (_people.size() + LINES - 1) / LINES;
    }

    protected function drawPage(dc as Dc) as Void {
        title(dc, Texts.get(Rez.Strings.PulsesTitle));
        var total = _counts[0].counts;
        if (total[TapStats.SENT] == 0 && total[TapStats.RECEIVED] == 0) {
            drawEmpty(dc, Rez.Strings.NoPulses, Rez.Strings.NoPulsesHint);
            return;
        }
        if (_page == 0) {
            drawTotal(dc, 96, Rez.Strings.PulsesSent, total[TapStats.SENT]);
            drawTotal(dc, 174, Rez.Strings.PulsesDelivered, total[TapStats.DELIVERED]);
            drawTotal(dc, 252, Rez.Strings.PulsesReceived, total[TapStats.RECEIVED]);
            return;
        }
        write(dc, 240, 94, 60, 3, Texts.get(Rez.Strings.PulsesTo), Palette.MID);
        write(dc, 310, 94, 72, 3, Texts.get(Rez.Strings.PulsesFrom), Palette.MID);
        for (var i = 0; i < LINES && (_page - 1) * LINES + i < _people.size(); i++) {
            var friend = _people[(_page - 1) * LINES + i];
            var item = TapStats.find(_counts, friend.statsId());
            if (item == null) {
                continue;
            }
            var y = 134 + 50 * i;
            var cell = Screen.px(dc, 2);
            HeartArt.draw(dc, Screen.px(dc, 58), Screen.px(dc, y), cell, cell, Palette.FRIENDS[friend.color], true);
            Pixel.writeLeft(dc, Screen.px(dc, 86), Screen.px(dc, y), Screen.px(dc, 126), Texts.nameOr(friend.name), Palette.BRIGHT);
            write(dc, 240, y, 58, 3, item.counts[TapStats.SENT].toString(), 0xFFFFFF);
            write(dc, 310, y, 58, 3, item.counts[TapStats.RECEIVED].toString(), 0xFFFFFF);
        }
    }

    private function drawTotal(dc as Dc, y as Number, label as ResourceId, count as Number) as Void {
        write(dc, 195, y, 300, 3, Texts.get(label), Palette.MID);
        write(dc, 195, y + 37, 260, 6, count.toString(), 0xFFFFFF);
    }
}

//! Slow breathing. Only what was measured: my pulse at the start and at the end.
class BreathStatsView extends DashView {
    private var _stats as BreathStats;

    function initialize() {
        DashView.initialize();
        _stats = new BreathStats();
    }

    protected function drawPage(dc as Dc) as Void {
        title(dc, Texts.get(Rez.Strings.BreatheTitle));
        if (_stats.sessions == 0) {
            drawEmpty(dc, Rez.Strings.NoBreathing, Rez.Strings.NoBreathingHint);
            return;
        }
        value(dc, LEFT, 88, WIDTH, Rez.Strings.Sessions, _stats.sessions.toString());
        value(dc, RIGHT, 88, WIDTH, Rez.Strings.Minutes, (_stats.seconds / 60).toString());
        write(dc, 195, 160, 300, 3, Texts.get(Rez.Strings.AveragePulse), Palette.BRIGHT);
        var start = Stored.mean(_stats.starts, _stats.measured);
        var end = Stored.mean(_stats.ends, _stats.measured);
        value(dc, LEFT, 188, WIDTH, Rez.Strings.AtStart, Texts.known(start));
        value(dc, RIGHT, 188, WIDTH, Rez.Strings.AtEnd, Texts.known(end));
        write(dc, 195, 248, 300, 3, Texts.get(Rez.Strings.Change), Palette.MID);
        var change = end - start;
        write(dc, 195, 286, 200, 6, _stats.measured == 0 ? "--" : (change > 0 ? "+" : "") + change.toString(), Palette.LIGHT);
        hint(dc, Rez.Strings.TapToClose);
    }
}

//! How often there was a warning lately
class AlertStatsView extends DashView {
    private var _list as Array<Number>;

    function initialize() {
        DashView.initialize();
        _list = AlertStats.load();
    }

    protected function drawPage(dc as Dc) as Void {
        title(dc, Texts.get(Rez.Strings.AlertsTitle));
        if (_list.size() == 0) {
            drawEmpty(dc, Rez.Strings.NoAlerts, Rez.Strings.NoAlertsHint);
            return;
        }
        drawKind(dc, 98, Rez.Strings.HighPulse, AlertStats.HIGH_PULSE);
        drawKind(dc, 212, Rez.Strings.SlowDown, AlertStats.SLOW_DOWN);
        hint(dc, Rez.Strings.TapToClose);
    }

    private function drawKind(dc as Dc, y as Number, label as ResourceId, what as Number) as Void {
        write(dc, 195, y, 300, 3, Texts.get(label), Palette.BRIGHT);
        write(dc, LEFT, y + 38, 156, 6, AlertStats.count(_list, what, 7).toString(), 0xFFFFFF);
        write(dc, RIGHT, y + 38, 156, 6, AlertStats.count(_list, what, AlertStats.DAYS).toString(), 0xFFFFFF);
        write(dc, LEFT, y + 74, 156, 3, Texts.get(Rez.Strings.SevenDays), Palette.MID);
        write(dc, RIGHT, y + 74, 156, 3, Texts.get(Rez.Strings.ThirtyDays), Palette.MID);
    }
}
