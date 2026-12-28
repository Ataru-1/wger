import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! The one menu used everywhere. Scrolling, touch and buttons are Garmin's, only the look is ours.
class PixelMenu extends WatchUi.CustomMenu {
    private var _title as String;

    function initialize(title as String) {
        var width = System.getDeviceSettings().screenWidth;
        _title = title;
        CustomMenu.initialize(width * 68 / 390, Palette.BLACK, { :titleItemHeight => width * 92 / 390 });
    }

    function add(id as Object, label as String, icon as Array<String>?) as PixelItem {
        var item = new PixelItem(id, label, icon);
        addItem(item);
        return item;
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
    private var _icon as Array<String>?;

    function initialize(id as Object, text as String, icon as Array<String>?) {
        CustomMenuItem.initialize(id, {});
        label = text;
        _icon = icon;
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
        if (icon != null) {
            Pixel.icon(dc, left + 4 * cell, cy, cell, icon, focused ? Palette.LIGHT : Palette.MID);
            left += 12 * cell;
        }
        var right = Screen.px(dc, 332);
        if (isChosen) {
            Pixel.icon(dc, right - 4 * cell, cy, cell, Pixel.ICON_CHECK, Palette.LIGHT);
            right -= 10 * cell;
        }
        var color = focused ? Palette.LIGHT : Palette.BRIGHT;
        if (value.length() == 0) {
            writeLeft(dc, left, cy, right - left, label, color);
        } else {
            writeLeft(dc, left, cy - Screen.px(dc, 12), right - left, label, color);
            writeLeft(dc, left, cy + Screen.px(dc, 13), right - left, value, Palette.MID);
        }
    }

    private function writeLeft(dc as Dc, left as Number, cy as Number, room as Number, text as String, color as Number) as Void {
        var cell = Screen.px(dc, 3);
        var width = Pixel.canWrite(text) ? Pixel.widthOf(text, cell) : dc.getTextWidthInPixels(text, Graphics.FONT_XTINY);
        if (width > room) {
            width = room;
        }
        Pixel.write(dc, left + width / 2, cy, width, cell, text, color);
    }
}
