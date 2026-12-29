import Toybox.Lang;

//! Four greens for the interface, four reds for me, eight colors for friends
module Palette {
    const BLACK = 0x000000;

    const LIGHT = 0xDCF5A0;
    const BRIGHT = 0x9CCB4A;
    const MID = 0x6BA548;
    const DARK = 0x24471F;

    // Order: highlight, body, shade, edge
    const MINE = [0xFFD0C8, 0xF03048, 0xA81838, 0x5C0C28] as Array<Number>;
    // Friends.MAX of them. Chosen to differ also in brightness, for color blind eyes.
    const FRIENDS = [
        [0xC8E8FF, 0x3080F0, 0x1C54B8, 0x102C68], // blue
        [0xFFFFD8, 0xFFE030, 0xC8A010, 0x685008], // yellow
        [0xDCC0FF, 0x8038E0, 0x5820A8, 0x301060], // purple
        [0xFFE8C0, 0xFF9820, 0xC06408, 0x603000], // orange
        [0xE0FFFF, 0x30E8E8, 0x1494A8, 0x0C4854], // cyan
        [0xFFECF8, 0xFF90D0, 0xC85898, 0x602848], // pink
        [0xFFFFFF, 0xF4F4FF, 0xB4B4CC, 0x606078], // white
        [0xC8D0E0, 0x7C8494, 0x565C6C, 0x30343E]  // gray
    ] as Array<Array<Number>>;
    //! For a pulse that is not live
    function dim(colors as Array<Number>) as Array<Number> {
        return [colors[2], colors[2], colors[3], colors[3]] as Array<Number>;
    }

    const OLD = 0xA8B0A8;
    const NOBODY = [MID, 0x3A6A30, DARK, 0x16301A] as Array<Number>;
}
