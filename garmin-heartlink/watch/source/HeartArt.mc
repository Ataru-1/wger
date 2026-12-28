import Toybox.Graphics;
import Toybox.Lang;

//! The pixel heart. tools/preview.py and the launcher icon read this same grid.
module HeartArt {
    const COLS = 16;
    const ROWS = 14;

    // . empty   h highlight   b body   s shade   d dark edge
    const GRID = [
        "...ddd....ddd...",
        "..dbbbd..dbbbd..",
        ".dbbbbbddbbbbbd.",
        "dbbhhbbbbbbbbbsd",
        "dbhhhbbbbbbbbbsd",
        "dbhhbbbbbbbbbssd",
        "dbbbbbbbbbbbbssd",
        ".dbbbbbbbbbbssd.",
        "..dbbbbbbbbssd..",
        "...dbbbbbbssd...",
        "....dbbbbssd....",
        ".....dbbssd.....",
        "......dssd......",
        ".......dd......."
    ] as Array<String>;

    // Order: h, b, s, d
    const MINE = [0xFFC2CC, 0xFF2045, 0xC00A35, 0x6E0020] as Array<Number>;
    const FRIEND = [0xC8F4FF, 0x1E9BFF, 0x0B66CC, 0x083A78] as Array<Number>;
    const GRAY = [0xAAAAAA, 0x666666, 0x4A4A4A, 0x2C2C2C] as Array<Number>;

    //! Draw the heart centered on (cx, cy) with square pixels of the given size.
    function draw(dc as Dc, cx as Number, cy as Number, cell as Number, colors as Array<Number>) as Void {
        var left = cx - COLS * cell / 2;
        var top = cy - ROWS * cell / 2;
        for (var row = 0; row < ROWS; row++) {
            var line = GRID[row].toCharArray();
            var start = 0;
            // Join equal neighbours into one rectangle
            for (var col = 1; col <= COLS; col++) {
                if (col == COLS || line[col] != line[start]) {
                    var color = colorOf(line[start], colors);
                    if (color != null) {
                        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
                        dc.fillRectangle(left + start * cell, top + row * cell, (col - start) * cell, cell);
                    }
                    start = col;
                }
            }
        }
    }

    function colorOf(pixel as Char, colors as Array<Number>) as Number? {
        if (pixel == 'h') { return colors[0]; }
        if (pixel == 'b') { return colors[1]; }
        if (pixel == 's') { return colors[2]; }
        if (pixel == 'd') { return colors[3]; }
        return null;
    }
}
