import Toybox.Lang;

//! Four greens for the interface, four reds for me, four blues for the friend
module Palette {
    const BLACK = 0x000000;

    const LIGHT = 0xDCF5A0;
    const BRIGHT = 0x9CCB4A;
    const MID = 0x6BA548;
    const DARK = 0x24471F;

    // Order: highlight, body, shade, edge
    const MINE = [0xFFD0C8, 0xF03048, 0xA81838, 0x5C0C28] as Array<Number>;
    const FRIEND = [0xD0F4FF, 0x3CA0F8, 0x1C64C0, 0x103470] as Array<Number>;
    const NOBODY = [MID, 0x3A6A30, DARK, 0x16301A] as Array<Number>;
}
