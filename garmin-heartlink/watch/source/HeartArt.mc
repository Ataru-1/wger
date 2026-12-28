import Toybox.Graphics;
import Toybox.Lang;

//! The big heart sprite
module HeartArt {
    const COLS = 22;
    const ROWS = 20;

    // . empty   h highlight   b body   s shade   d dark edge
    const GRID = [
        "....dddd......dddd....",
        "..ddbbbbdd..ddbbbbdd..",
        ".dbbbbbbbbddbbbbbbbbd.",
        ".dbbhhhbbbbbbbbbbbbsd.",
        "dbbhhhbbbbbbbbbbbbbssd",
        "dbbhhbbbbbbbbbbbbbbssd",
        "dbbbbbbbbbbbbbbbbbbssd",
        "dbbbbbbbbbbbbbbbbbbssd",
        "dbbbbbbbbbbbbbbbbbsssd",
        ".dbbbbbbbbbbbbbbbsssd.",
        "..dbbbbbbbbbbbbbsssd..",
        "..dbbbbbbbbbbbbssssd..",
        "...dbbbbbbbbbbssssd...",
        "....dbbbbbbbbssssd....",
        ".....dbbbbbbssssd.....",
        "......dbbbbssssd......",
        ".......dbbssssd.......",
        "........dssssd........",
        ".........dssd.........",
        "..........dd.........."
    ] as Array<String>;

    // Each run is column, row, length, color index. Worked out once, then drawn on every beat.
    var _plain as Array<Array<Number>>? = null;
    var _checked as Array<Array<Number>>? = null;

    //! Draw the heart centered on (cx, cy). Its pixels are cellW x cellH, so it can be squashed.
    //! The friend's heart has a checkered shade: it differs from mine by more than its color.
    function draw(dc as Dc, cx as Number, cy as Number, cellW as Number, cellH as Number, colors as Array<Number>, checkered as Boolean) as Void {
        var runs = getRuns(checkered);
        var left = cx - COLS * cellW / 2;
        var top = cy - ROWS * cellH / 2;
        for (var i = 0; i < runs.size(); i++) {
            var run = runs[i];
            dc.setColor(colors[run[3]], Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(left + run[0] * cellW, top + run[1] * cellH, run[2] * cellW, cellH);
        }
    }

    function getRuns(checkered as Boolean) as Array<Array<Number>> {
        var known = checkered ? _checked : _plain;
        if (known != null) {
            return known;
        }
        var runs = [] as Array<Array<Number>>;
        for (var row = 0; row < ROWS; row++) {
            var line = GRID[row].toCharArray();
            var start = 0;
            var current = colorAt(line[0], 0, row, checkered);
            for (var col = 1; col <= COLS; col++) {
                var next = col < COLS ? colorAt(line[col], col, row, checkered) : -2;
                if (next != current) {
                    if (current >= 0) {
                        runs.add([start, row, col - start, current] as Array<Number>);
                    }
                    start = col;
                    current = next;
                }
            }
        }
        if (checkered) {
            _checked = runs;
        } else {
            _plain = runs;
        }
        return runs;
    }

    function colorAt(pixel as Char, col as Number, row as Number, checkered as Boolean) as Number {
        if (pixel == 'h') { return 0; }
        if (pixel == 'b') { return 1; }
        if (pixel == 's') { return (checkered && (col + row) % 2 == 0) ? 1 : 2; }
        if (pixel == 'd') { return 3; }
        return -1;
    }
}
