import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! Adding a friend: finding the other watch, then the code, then the result
class PairView extends WatchUi.View {
    private const KEY_LEFT = 72;
    private const KEY_TOP = 104;
    private const KEY_WIDTH = 82;
    private const KEY_HEIGHT = 62;

    private var _model as HeartModel;
    private var _pairing as Pairing;
    private var _typed as String = "";
    private var _wrong as Boolean = false;
    private var _width as Number = 390;

    function initialize(model as HeartModel, shows as Boolean) {
        View.initialize();
        _model = model;
        _pairing = model.startPairing(shows);
    }

    function onLayout(dc as Dc) as Void {
        _width = dc.getWidth();
    }

    function onShow() as Void {
        _model.isAnimated = true;
    }

    function onHide() as Void {
        _model.isAnimated = false;
    }

    function leave() as Void {
        _model.leavePairing();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }

    private function isTyping() as Boolean {
        return !_pairing.shows && _pairing.exchange.state == PairState.CODE;
    }

    private function isAsking() as Boolean {
        return _pairing.shows && _pairing.exchange.state == PairState.ASK;
    }

    function onTapAt(x as Number, y as Number) as Void {
        x = x * 390 / _width;
        y = y * 390 / _width;
        var state = _pairing.exchange.state;
        if (isTyping()) {
            onKeypad(x, y);
        } else if (isAsking()) {
            if (y > 225 && y < 335) {
                if (x < 195) {
                    leave();
                } else {
                    _pairing.exchange.accept();
                }
            }
        } else if (state == PairState.DONE || state == PairState.FAILED) {
            leave();
        }
    }

    private function onKeypad(x as Number, y as Number) as Void {
        if (x < KEY_LEFT || y < KEY_TOP) {
            return;
        }
        var column = (x - KEY_LEFT) / KEY_WIDTH;
        var row = (y - KEY_TOP) / KEY_HEIGHT;
        if (column > 2 || row > 3) {
            return;
        }
        var digit = row * 3 + column + 1;
        _wrong = false;
        if (digit == 10) {
            if (_typed.length() > 0) {
                _typed = _typed.substring(0, _typed.length() - 1) as String;
            }
        } else if (digit != 12) {
            _typed += (digit == 11 ? 0 : digit).toString();
        }
        if (_typed.length() == 6) {
            _wrong = !_pairing.exchange.enter(_typed);
            _typed = "";
        }
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Dc) as Void {
        Screen.clear(dc);
        var state = _pairing.exchange.state;
        if (state == PairState.DONE) {
            drawResult(dc, Pixel.ICON_CHECK, Rez.Strings.Paired, Rez.Strings.PairedHint);
        } else if (state == PairState.FAILED) {
            drawResult(dc, Pixel.ICON_ALONE, Rez.Strings.PairFailed, Rez.Strings.PairFailedHint);
        } else if (_pairing.radio.failures >= 3) {
            drawResult(dc, Pixel.ICON_ALONE, Rez.Strings.NoRadio, Rez.Strings.NoRadioHint);
        } else if (isTyping()) {
            drawKeypad(dc);
        } else if (isAsking()) {
            drawQuestion(dc);
        } else if (state == PairState.ASK) {
            drawResult(dc, Pixel.ICON_CHECK, Rez.Strings.CodeRight, Rez.Strings.CodeRightHint);
        } else if (state == PairState.CODE) {
            drawCode(dc);
        } else {
            drawSearch(dc);
        }
    }

    private function drawResult(dc as Dc, icon as Array<String>, title as ResourceId, hint as ResourceId) as Void {
        var cx = dc.getWidth() / 2;
        Pixel.icon(dc, cx, Screen.px(dc, 105), Screen.px(dc, 9), icon, Palette.BRIGHT);
        Pixel.write(dc, cx, Screen.px(dc, 180), Screen.px(dc, 330), Screen.px(dc, 5), Texts.get(title), Palette.LIGHT);
        Pixel.paragraph(dc, cx, Screen.px(dc, 218), Graphics.FONT_XTINY, Screen.px(dc, 290), Texts.get(hint), Palette.BRIGHT);
    }

    //! Two watches with waves between them, in three frames
    private function drawSearch(dc as Dc) as Void {
        var cx = dc.getWidth() / 2;
        Screen.title(dc, Texts.get(Rez.Strings.AddFriend));
        var cell = Screen.px(dc, 6);
        var cy = Screen.px(dc, 142);
        for (var side = -1; side <= 1; side += 2) {
            var x = cx + side * 14 * cell;
            dc.setColor(Palette.MID, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(x - 2 * cell, cy - 6 * cell, 4 * cell, 12 * cell);
            Pixel.frame(dc, x - 4 * cell, cy - 4 * cell, 8 * cell, 8 * cell, cell, Palette.BRIGHT);
        }
        var step = System.getTimer() / 400 % 3;
        for (var i = 0; i < 3; i++) {
            dc.setColor(i <= step ? Palette.LIGHT : Palette.DARK, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(cx + (i * 5 - 6) * cell, cy - cell, 2 * cell, 2 * cell);
        }
        var hint = _pairing.shows ? Rez.Strings.SearchShowHint : Rez.Strings.SearchEnterHint;
        if (_pairing.exchange.isConnected) {
            hint = Rez.Strings.SearchFound;
        }
        Pixel.paragraph(dc, cx, Screen.px(dc, 212), Graphics.FONT_XTINY, Screen.px(dc, 290), Texts.get(hint), Palette.LIGHT);
    }

    private function drawCode(dc as Dc) as Void {
        var cx = dc.getWidth() / 2;
        Screen.title(dc, Texts.get(Rez.Strings.YourCode));
        Pixel.frame(dc, Screen.px(dc, 25), Screen.px(dc, 112), Screen.px(dc, 340), Screen.px(dc, 96), Screen.px(dc, 4), Palette.BRIGHT);
        var code = _pairing.exchange.code;
        var text = (code.substring(0, 3) as String) + " " + (code.substring(3, 6) as String);
        Pixel.write(dc, cx, Screen.px(dc, 160), Screen.px(dc, 300), Screen.px(dc, 7), text, 0xFFFFFF);
        Pixel.paragraph(dc, cx, Screen.px(dc, 226), Graphics.FONT_XTINY, Screen.px(dc, 290), Texts.get(Rez.Strings.CodeHint), Palette.LIGHT);
    }

    private function drawKeypad(dc as Dc) as Void {
        var cx = dc.getWidth() / 2;
        var title = _wrong ? Rez.Strings.WrongCode : Rez.Strings.FriendsCode;
        Pixel.write(dc, cx, Screen.px(dc, 38), Screen.px(dc, 210), Screen.px(dc, 3), Texts.get(title), _wrong ? Palette.LIGHT : Palette.MID);
        var shown = _typed;
        while (shown.length() < 6) {
            shown += "-";
        }
        Pixel.write(dc, cx, Screen.px(dc, 76), Screen.px(dc, 270), Screen.px(dc, 5), shown, 0xFFFFFF);
        for (var i = 0; i < 11; i++) {
            var left = Screen.px(dc, KEY_LEFT + (i % 3) * KEY_WIDTH + 3);
            var top = Screen.px(dc, KEY_TOP + (i / 3) * KEY_HEIGHT + 3);
            var width = Screen.px(dc, KEY_WIDTH - 6);
            var height = Screen.px(dc, KEY_HEIGHT - 6);
            Pixel.border(dc, left, top, width, height, Screen.px(dc, 3), Palette.MID);
            var key = i == 9 ? Texts.get(Rez.Strings.Delete) : (i == 10 ? "0" : (i + 1).toString());
            Pixel.write(dc, left + width / 2, top + height / 2, width - Screen.px(dc, 14), Screen.px(dc, i == 9 ? 3 : 5), key, Palette.LIGHT);
        }
    }

    private function drawQuestion(dc as Dc) as Void {
        var cx = dc.getWidth() / 2;
        Screen.title(dc, Texts.get(Rez.Strings.AlmostDone));
        Pixel.paragraph(dc, cx, Screen.px(dc, 98), Graphics.FONT_XTINY, Screen.px(dc, 300), Texts.get(Rez.Strings.AskHint), Palette.LIGHT);
        var labels = [Rez.Strings.No, Rez.Strings.Yes] as Array<ResourceId>;
        for (var i = 0; i < 2; i++) {
            var left = Screen.px(dc, i == 0 ? 50 : 202);
            Pixel.border(dc, left, Screen.px(dc, 236), Screen.px(dc, 138), Screen.px(dc, 76), Screen.px(dc, 4), i == 0 ? Palette.MID : Palette.LIGHT);
            Pixel.write(dc, left + Screen.px(dc, 69), Screen.px(dc, 274), Screen.px(dc, 120), Screen.px(dc, 5), Texts.get(labels[i]), Palette.LIGHT);
        }
    }
}

class PairDelegate extends WatchUi.BehaviorDelegate {
    private var _view as PairView;

    function initialize(view as PairView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    function onTap(event as ClickEvent) as Boolean {
        var point = event.getCoordinates();
        _view.onTapAt(point[0], point[1]);
        return true;
    }

    function onBack() as Boolean {
        _view.leave();
        return true;
    }
}
