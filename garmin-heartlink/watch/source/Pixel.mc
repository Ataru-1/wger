import Toybox.Graphics;
import Toybox.Lang;

//! Blocky text, icons and frames, drawn as small squares.
//! Sizes: "cell" is the side of one square in screen pixels.
module Pixel {
    const GLYPH_COLS = 5;
    const GLYPH_ROWS = 7;

    // One number per row, 5 bits wide, the left pixel is worth 16. Keys are character codes.
    const FONT = {
        48 => [14, 17, 19, 21, 25, 17, 14],
        49 => [4, 12, 4, 4, 4, 4, 14],
        50 => [14, 17, 1, 6, 8, 16, 31],
        51 => [30, 1, 1, 14, 1, 1, 30],
        52 => [2, 6, 10, 18, 31, 2, 2],
        53 => [31, 16, 30, 1, 1, 17, 14],
        54 => [6, 8, 16, 30, 17, 17, 14],
        55 => [31, 1, 2, 4, 8, 8, 8],
        56 => [14, 17, 17, 14, 17, 17, 14],
        57 => [14, 17, 17, 15, 1, 2, 12],
        65 => [14, 17, 17, 31, 17, 17, 17],
        66 => [30, 17, 17, 30, 17, 17, 30],
        67 => [14, 17, 16, 16, 16, 17, 14],
        68 => [30, 17, 17, 17, 17, 17, 30],
        69 => [31, 16, 16, 30, 16, 16, 31],
        70 => [31, 16, 16, 30, 16, 16, 16],
        71 => [14, 17, 16, 23, 17, 17, 14],
        72 => [17, 17, 17, 31, 17, 17, 17],
        73 => [14, 4, 4, 4, 4, 4, 14],
        74 => [7, 2, 2, 2, 2, 18, 12],
        75 => [17, 18, 20, 24, 20, 18, 17],
        76 => [16, 16, 16, 16, 16, 16, 31],
        77 => [17, 27, 21, 21, 17, 17, 17],
        78 => [17, 25, 21, 19, 17, 17, 17],
        79 => [14, 17, 17, 17, 17, 17, 14],
        80 => [30, 17, 17, 30, 16, 16, 16],
        81 => [14, 17, 17, 17, 21, 18, 13],
        82 => [30, 17, 17, 30, 20, 18, 17],
        83 => [15, 16, 16, 14, 1, 1, 30],
        84 => [31, 4, 4, 4, 4, 4, 4],
        85 => [17, 17, 17, 17, 17, 17, 14],
        86 => [17, 17, 17, 17, 17, 10, 4],
        87 => [17, 17, 17, 21, 21, 27, 17],
        88 => [17, 17, 10, 4, 10, 17, 17],
        89 => [17, 17, 10, 4, 4, 4, 4],
        90 => [31, 1, 2, 4, 8, 16, 31],
        32 => [0, 0, 0, 0, 0, 0, 0],
        43 => [0, 4, 4, 31, 4, 4, 0],
        46 => [0, 0, 0, 0, 0, 12, 12],
        58 => [0, 12, 12, 0, 12, 12, 0],
        45 => [0, 0, 0, 31, 0, 0, 0],
        47 => [1, 1, 2, 4, 8, 16, 16],
        33 => [4, 4, 4, 4, 4, 0, 4],
        63 => [14, 17, 1, 6, 4, 0, 4],
        44 => [0, 0, 0, 0, 6, 4, 8],
        39 => [4, 4, 8, 0, 0, 0, 0]
    } as Dictionary<Number, Array<Number>>;

    // Icons: one string per row, # is drawn
    const ICON_DIRECT = [".#.......#.", "#..#...#..#", "#.#.###.#.#", "#.#.###.#.#", "#.#.###.#.#", "#..#...#..#", ".#.......#."] as Array<String>;
    const ICON_PHONE = [".#####.", ".#...#.", ".#...#.", ".#...#.", ".#####.", ".##.##.", ".#####."] as Array<String>;
    const ICON_ALONE = ["#.....#", ".#...#.", "..#.#..", "...#...", "..#.#..", ".#...#.", "#.....#"] as Array<String>;
    const ICON_HEART = [".##.##.", "#######", "#######", "#######", ".#####.", "..###..", "...#..."] as Array<String>;
    const ICON_FRIEND = [".##.##.", "#..#..#", "#.....#", "#.....#", ".#...#.", "..#.#..", "...#..."] as Array<String>;
    const ICON_CHART = ["......#", "....#.#", "....#.#", "..#.#.#", "#.#.#.#", "#.#.#.#", "#######"] as Array<String>;
    const ICON_BREATH = ["..##...", ".#..#..", "....#..", "####..#", "......#", "######.", "......."] as Array<String>;
    const ICON_BELL = ["...#...", "..###..", ".#####.", ".#####.", ".#####.", "#######", "...#..."] as Array<String>;
    const ICON_PLUS = ["...#...", "...#...", "...#...", "#######", "...#...", "...#...", "...#..."] as Array<String>;
    const ICON_CHECK = ["......#", ".....##", "#...##.", "##.##..", ".###...", "..#....", "......."] as Array<String>;
    const ICON_PLAY = ["##.....", "####...", "######.", "#######", "######.", "####...", "##....."] as Array<String>;
    const ICON_PAUSE = ["##...##", "##...##", "##...##", "##...##", "##...##", "##...##", "##...##"] as Array<String>;
    const ICON_WARN = ["....#....", "...###...", "...#.#...", "..##.##..", "..##.##..", ".#######.", ".###.###.", "#########"] as Array<String>;
    const ICON_DOWN = ["..###..", "..###..", "..###..", "#######", ".#####.", "..###..", "...#..."] as Array<String>;
    const ICON_CURSOR = ["#...", "##..", "###.", "####", "###.", "##..", "#..."] as Array<String>;

    var _outline as Number = 0; // pixels that drawBits adds on every side

    //! False if the text needs a character that only Garmin's own font has
    function canWrite(text as String) as Boolean {
        var chars = text.toUpper().toCharArray();
        for (var i = 0; i < chars.size(); i++) {
            if (!FONT.hasKey(chars[i].toNumber())) {
                return false;
            }
        }
        return true;
    }

    function widthOf(text as String, cell as Number) as Number {
        return text.length() == 0 ? 0 : (text.length() * (GLYPH_COLS + 1) - 1) * cell;
    }

    //! Text in capitals with its top left corner at (left, top)
    function writeAt(dc as Dc, left as Number, top as Number, cell as Number, text as String, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        var chars = text.toUpper().toCharArray();
        for (var i = 0; i < chars.size(); i++) {
            var glyph = FONT[chars[i].toNumber()];
            if (glyph != null) {
                for (var row = 0; row < GLYPH_ROWS; row++) {
                    drawBits(dc, left + i * (GLYPH_COLS + 1) * cell, top + row * cell, cell, glyph[row]);
                }
            }
        }
    }

    function drawBits(dc as Dc, left as Number, top as Number, cell as Number, bits as Number) as Void {
        var start = -1;
        for (var col = 0; col <= GLYPH_COLS; col++) {
            var on = col < GLYPH_COLS && (bits & (16 >> col)) != 0;
            if (on && start < 0) {
                start = col;
            } else if (!on && start >= 0) {
                dc.fillRectangle(left + start * cell - _outline, top - _outline, (col - start) * cell + 2 * _outline, cell + 2 * _outline);
                start = -1;
            }
        }
    }

    //! Shorten a name so that it fits, for texts that have something behind the name
    function shorten(text as String, length as Number) as String {
        return text.length() > length ? (text.substring(0, length - 1) as String) + "." : text;
    }

    //! Any text centered on (cx, cy), as large as wanted but never wider than maxWidth.
    //! Uses the pixel font if it has all characters, else Garmin's font.
    function write(dc as Dc, cx as Number, cy as Number, maxWidth as Number, cell as Number, text as String, color as Number) as Void {
        if (canWrite(text)) {
            while (cell > 2 && widthOf(text, cell) > maxWidth) {
                cell--;
            }
            var fitting = (maxWidth / cell + 1) / (GLYPH_COLS + 1);
            if (text.length() > fitting) {
                text = text.substring(0, fitting - 1) + ".";
            }
            writeAt(dc, cx - widthOf(text, cell) / 2, cy - GLYPH_ROWS * cell / 2, cell, text, color);
            return;
        }
        var font = cell > 3 ? Graphics.FONT_TINY : Graphics.FONT_XTINY;
        if (dc.getTextWidthInPixels(text, font) > maxWidth) {
            font = Graphics.FONT_XTINY;
            while (text.length() > 1 && dc.getTextWidthInPixels(text + ".", font) > maxWidth) {
                text = text.substring(0, text.length() - 1) as String;
            }
            text = text + ".";
        }
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, cy, font, text, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    //! Like write, but beginning at left
    function writeLeft(dc as Dc, left as Number, cy as Number, room as Number, text as String, color as Number) as Void {
        var cell = Screen.px(dc, 3);
        var isOurs = canWrite(text);
        while (isOurs && cell > 2 && widthOf(text, cell) > room) {
            cell--;
        }
        var width = isOurs ? widthOf(text, cell) : dc.getTextWidthInPixels(text, Graphics.FONT_XTINY);
        if (width > room) {
            width = room;
        }
        write(dc, left + width / 2, cy, width, cell, text, color);
    }

    //! Large digits with a black outline, readable on a heart of any color
    function writeOutlined(dc as Dc, cx as Number, cy as Number, maxWidth as Number, cell as Number, text as String, color as Number) as Void {
        while (cell > 2 && widthOf(text, cell) > maxWidth) {
            cell--;
        }
        var left = cx - widthOf(text, cell) / 2;
        var top = cy - GLYPH_ROWS * cell / 2;
        _outline = (cell + 1) / 3;
        writeAt(dc, left, top, cell, text, Palette.BLACK);
        _outline = 0;
        writeAt(dc, left, top, cell, text, color);
    }

    function icon(dc as Dc, cx as Number, cy as Number, cell as Number, rows as Array<String>, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        var left = cx - rows[0].length() * cell / 2;
        var top = cy - rows.size() * cell / 2;
        for (var row = 0; row < rows.size(); row++) {
            var line = rows[row].toCharArray();
            var start = -1;
            for (var col = 0; col <= line.size(); col++) {
                var on = col < line.size() && line[col] == '#';
                if (on && start < 0) {
                    start = col;
                } else if (!on && start >= 0) {
                    dc.fillRectangle(left + start * cell, top + row * cell, (col - start) * cell, cell);
                    start = -1;
                }
            }
        }
    }

    //! Dialog box: black inside, a light and a dark line, cut corners
    function frame(dc as Dc, left as Number, top as Number, width as Number, height as Number, cell as Number, color as Number) as Void {
        dc.setColor(Palette.BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(left, top, width, height);
        border(dc, left, top, width, height, cell, color);
        border(dc, left + 2 * cell, top + 2 * cell, width - 4 * cell, height - 4 * cell, cell, Palette.DARK);
    }

    function border(dc as Dc, left as Number, top as Number, width as Number, height as Number, cell as Number, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(left + cell, top, width - 2 * cell, cell);
        dc.fillRectangle(left + cell, top + height - cell, width - 2 * cell, cell);
        dc.fillRectangle(left, top + cell, cell, height - 2 * cell);
        dc.fillRectangle(left + width - cell, top + cell, cell, height - 2 * cell);
    }

    //! Break text into lines that fit. Uses Garmin's font, which is the easiest to read.
    function wrap(dc as Dc, text as String, font as FontDefinition, maxWidth as Number) as Array<String> {
        var lines = [] as Array<String>;
        var line = "";
        while (text.length() > 0) {
            var space = text.find(" ");
            var word = space != null ? text.substring(0, space) as String : text;
            text = space != null ? text.substring(space + 1, text.length()) as String : "";
            var longer = line.length() > 0 ? line + " " + word : word;
            if (line.length() > 0 && dc.getTextWidthInPixels(longer, font) > maxWidth) {
                lines.add(line);
                line = word;
            } else {
                line = longer;
            }
        }
        lines.add(line);
        return lines;
    }

    //! Wrapped lines from the given top. Returns the y below the last line.
    function paragraph(dc as Dc, cx as Number, top as Number, font as FontDefinition, maxWidth as Number, text as String, color as Number) as Number {
        var lines = wrap(dc, text, font, maxWidth);
        var height = dc.getFontHeight(font);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < lines.size(); i++) {
            dc.drawText(cx, top, font, lines[i], Graphics.TEXT_JUSTIFY_CENTER);
            top += height;
        }
        return top;
    }
}
