import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! The one menu used everywhere. Scrolling, touch and buttons are Garmin's, only the look is ours.
class PixelMenu extends WatchUi.CustomMenu {
    private var _title as String;
    private var _rows as Array<PixelItem> = [] as Array<PixelItem>;

    function initialize(title as String) {
        var width = System.getDeviceSettings().screenWidth;
        _title = title;
        CustomMenu.initialize(width * 68 / 390, Palette.BLACK, { :titleItemHeight => width * 92 / 390 });
    }

    function add(id as Object, label as String, icon as Array<String>?) as PixelItem {
        var item = new PixelItem(id, label, icon);
        addItem(item);
        _rows.add(item);
        return item;
    }

    //! A watch may keep the picture of a row, so say which ones have changed
    function refreshRates() as Void {
        for (var i = 0; i < _rows.size(); i++) {
            if (_rows[i].hasNewRate()) {
                updateItem(_rows[i], i);
            }
        }
    }

    function drawTitle(dc as Dc) as Void {
        Screen.clear(dc);
        var cell = Screen.px(dc, 3);
        Pixel.write(dc, dc.getWidth() / 2, dc.getHeight() * 6 / 10, Screen.px(dc, 240), Screen.px(dc, 4), _title, Palette.BRIGHT);
        dc.setColor(Palette.DARK, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(Screen.px(dc, 90), dc.getHeight() - 2 * cell, Screen.px(dc, 210), cell);
    }
}

class PixelItem extends WatchUi.CustomMenuItem {
    var label as String;
    //! Small second line, "" = none
    var value as String = "";
    //! Marks the current choice
    var isChosen as Boolean = false;
    //! In the friend list: where to find the friend's pulse, which is then shown live
    var source as Link? = null;
    //! Heart colors: a small heart in front, with the icon on it
    var heart as Array<Number>? = null;
    //! My heart has no checkered edge
    var isMine as Boolean = false;
    //! A list whose second lines differ in length looks calmer with all of them small
    var isSmall as Boolean = false;
    private var _icon as Array<String>?;
    private var _rate as Number? = null;
    private var _age as Number? = null;

    function initialize(id as Object, text as String, icon as Array<String>?) {
        CustomMenuItem.initialize(id, {});
        label = text;
        _icon = icon;
    }

    private function getRate() as Number? {
        var link = source;
        var friend = link != null ? link.find(getId() as String) : null;
        return friend != null ? friend.getRate() : null;
    }

    //! Different from what is drawn
    function hasNewRate() as Boolean {
        return source != null && (getRate() != _rate || getAge() != _age);
    }

    //! Minutes, if the friend's app is closed and there is a pulse from then
    private function getAge() as Number? {
        var link = source;
        var friend = link != null ? link.find(getId() as String) : null;
        return friend != null ? friend.getClosedAge() : null;
    }

    function draw(dc as Dc) as Void {
        var cell = Screen.px(dc, 3);
        var height = dc.getHeight();
        var cy = height / 2;
        var focused = isFocused();
        dc.setColor(Palette.BLACK, Palette.BLACK);
        dc.clear();
        if (focused) {
            Pixel.border(dc, Screen.px(dc, 44), cell, Screen.px(dc, 302), height - 2 * cell, cell, Palette.BRIGHT);
            Pixel.icon(dc, Screen.px(dc, 64), cy, cell, Pixel.ICON_CURSOR, Palette.LIGHT);
        }
        var left = Screen.px(dc, 84);
        var icon = _icon;
        var colors = heart;
        if (colors != null) {
            var small = Screen.px(dc, 2);
            HeartArt.draw(dc, left + 11 * small, cy, small, small, getAge() != null ? Palette.dim(colors) : colors, !isMine);
            if (icon != null) {
                Pixel.icon(dc, left + 11 * small, cy, cell + 1, icon, Palette.BLACK);
                Pixel.icon(dc, left + 11 * small, cy, small, icon, 0xFFFFFF);
            }
            left += 25 * small;
        } else if (icon != null) {
            Pixel.icon(dc, left + 4 * cell, cy, cell, icon, focused ? Palette.LIGHT : Palette.MID);
            left += 12 * cell;
        }
        var right = Screen.px(dc, isSmall ? 338 : 332);
        if (isChosen) {
            Pixel.icon(dc, right - 4 * cell, cy, cell, Pixel.ICON_CHECK, Palette.LIGHT);
            right -= 10 * cell;
        }
        var color = focused ? Palette.LIGHT : Palette.BRIGHT;
        var second = value;
        var links = source;
        if (links != null) {
            var bpm = getRate();
            _rate = bpm;
            var age = getAge();
            _age = age;
            var friend = links.find(getId() as String);
            if (age != null && friend != null) {
                bpm = friend.closed.rate;
                second = Texts.minutesAgo(age); // instead of NOT SHARING: an old pulse never without its age
            }
            var rate = Texts.rate(bpm);
            right -= Screen.px(dc, 12); // the rows above and below are shorter
            Pixel.writeAt(dc, right - Pixel.widthOf(rate, cell), cy - 7 * cell / 2, cell, rate, bpm == null ? Palette.MID : (age != null ? Palette.OLD : 0xFFFFFF));
            right -= Pixel.widthOf("000", cell) + 3 * cell;
        }
        if (second.length() == 0) {
            writeLeft(dc, left, cy, right - left, 3, label, color);
        } else {
            writeLeft(dc, left, cy - Screen.px(dc, 12), right - left, 3, label, color);
            writeLeft(dc, left, cy + Screen.px(dc, 13), right - left, isSmall ? 2 : 3, second, Palette.MID);
        }
    }

    private function writeLeft(dc as Dc, left as Number, cy as Number, room as Number, size as Number, text as String, color as Number) as Void {
        var cell = Screen.px(dc, size);
        var canWrite = Pixel.canWrite(text);
        while (canWrite && cell > 2 && Pixel.widthOf(text, cell) > room) {
            cell--;
        }
        var width = canWrite ? Pixel.widthOf(text, cell) : dc.getTextWidthInPixels(text, Graphics.FONT_XTINY);
        if (width > room) {
            width = room;
        }
        Pixel.write(dc, left + width / 2, cy, width, cell, text, color);
    }
}
