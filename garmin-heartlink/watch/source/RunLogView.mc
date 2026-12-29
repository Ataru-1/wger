import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

//! One run of the log. It looks like the run screen: me on the left, the friend on the right. With
//! several friends, one page for each.
class RunLogView extends WatchUi.View {
    private var _run as LogRun;
    private var _people as Array<Friend?> = [] as Array<Friend?>; // null = removed since
    private var _page as Number = 0;

    function initialize(run as LogRun) {
        View.initialize();
        _run = run;
        var known = Friends.load();
        for (var i = 0; i < run.friends.size(); i++) {
            _people.add(RunLog.find(known, run.friends[i].id));
        }
    }

    function turn(step as Number) as Void {
        if (_people.size() > 1) {
            _page = (_page + step + _people.size()) % _people.size();
            WatchUi.requestUpdate();
        }
    }

    //! Tap or start button: the next friend, or close
    function select() as Void {
        if (_people.size() > 1) {
            turn(1);
        } else {
            WatchUi.popView(WatchUi.SLIDE_RIGHT);
        }
    }

    function onUpdate(dc as Dc) as Void {
        Screen.clear(dc);
        var isAlone = _people.size() == 0;
        write(dc, 195, 44, 200, 3, Texts.day(_run.day), Palette.BRIGHT);
        write(dc, 195, isAlone ? 88 : 84, 280, isAlone ? 6 : 5, Texts.distance(_run.meters > 0 ? _run.meters.toFloat() : null), Palette.LIGHT);
        write(dc, 195, isAlone ? 136 : 121, 200, isAlone ? 4 : 3, Texts.duration(_run.seconds), 0xFFFFFF);
        var pace = RunLog.averagePace(_run.seconds.toFloat(), _run.meters.toFloat());
        var cell = Screen.px(dc, 3);
        if (isAlone) {
            HeartArt.draw(dc, Screen.px(dc, 108), Screen.px(dc, 204), cell, cell, Palette.MINE, false);
            write(dc, 230, 204, 170, 9, known(_run.rate), 0xFFFFFF);
            Screen.pace(dc, Screen.px(dc, 195), Screen.px(dc, 282), Screen.px(dc, 4), cell, pace, 1);
        } else {
            var friend = _people[_page];
            var values = _run.friends[_page];
            drawRunner(dc, 108, Texts.get(Rez.Strings.Me), Palette.MINE, false, _run.rate, pace);
            drawRunner(dc, 282, Pixel.shorten(Texts.nameOr(friend != null ? friend.name : ""), 8),
                friend != null ? Palette.FRIENDS[friend.color] : Palette.NOBODY, true, values.rate, values.pace > 0 ? values.pace : null);
        }
        write(dc, 195, isAlone ? 252 : 262, 60, 2, Texts.get(Rez.Strings.AveragePace), Palette.MID);
        write(dc, 195, 341, 200, 3, Texts.get(isAlone ? Rez.Strings.Alone : Rez.Strings.Together), Palette.MID);
        if (_people.size() > 1) {
            var dot = Screen.px(dc, 5);
            for (var i = 0; i < _people.size(); i++) {
                dc.setColor(i == _page ? Palette.BRIGHT : Palette.DARK, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(dc.getWidth() / 2 + (6 * i - 3 * _people.size() + 1) * dot / 2, Screen.px(dc, 364), dot, dot);
            }
        }
    }

    private function drawRunner(dc as Dc, x as Number, name as String, colors as Array<Number>, isFriend as Boolean, rate as Number, pace as Numeric?) as Void {
        var cell = Screen.px(dc, 3);
        HeartArt.draw(dc, Screen.px(dc, x), Screen.px(dc, 172), cell, cell, colors, isFriend);
        write(dc, x, 222, 150, 3, name, Palette.BRIGHT);
        write(dc, x, 262, 150, 6, known(rate), 0xFFFFFF);
        Screen.pace(dc, Screen.px(dc, x), Screen.px(dc, 304), cell, Screen.px(dc, 2), pace, 1);
    }

    private function known(rate as Number) as String {
        return Texts.rate(rate > 0 ? rate : null);
    }

    private function write(dc as Dc, x as Number, y as Number, width as Number, cell as Number, text as String, color as Number) as Void {
        Pixel.write(dc, Screen.px(dc, x), Screen.px(dc, y), Screen.px(dc, width), Screen.px(dc, cell), text, color);
    }
}

class RunLogDelegate extends WatchUi.BehaviorDelegate {
    private var _view as RunLogView;

    function initialize(view as RunLogView) {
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

//! In place of the list as long as it is empty
class NoRunsView extends WatchUi.View {
    function initialize() {
        View.initialize();
    }

    function onUpdate(dc as Dc) as Void {
        Screen.clear(dc);
        var cell = Screen.px(dc, 7);
        HeartArt.draw(dc, dc.getWidth() / 2, Screen.px(dc, 160), cell, cell, Palette.NOBODY, false);
        Pixel.write(dc, dc.getWidth() / 2, Screen.px(dc, 272), Screen.px(dc, 300), Screen.px(dc, 4), Texts.get(Rez.Strings.NoRuns), Palette.LIGHT);
    }
}

class NoRunsDelegate extends WatchUi.BehaviorDelegate {
    function initialize() {
        BehaviorDelegate.initialize();
    }

    function onSelect() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}
