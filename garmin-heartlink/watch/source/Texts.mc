import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! Texts from strings.xml, loaded once
module Texts {
    var _loaded as Dictionary<ResourceId, String> = {} as Dictionary<ResourceId, String>;

    function get(id as ResourceId) as String {
        var text = _loaded[id];
        if (text == null) {
            text = WatchUi.loadResource(id) as String;
            _loaded.put(id, text);
        }
        return text;
    }

    function nameOr(name as String) as String {
        return name.length() > 0 ? name : get(Rez.Strings.Friend);
    }

    //! With the name while that fits into the lowest line
    function felt(name as String) as String {
        return Lang.format(get(Rez.Strings.Felt), [name.length() > 0 && name.length() <= 6 ? name : get(Rez.Strings.Friend)]);
    }

    function got(name as String) as String {
        return Lang.format(get(Rez.Strings.GotIt), [name.length() > 0 && name.length() <= 6 ? name : get(Rez.Strings.Friend)]);
    }

    function minutesAgo(minutes as Number) as String {
        return Lang.format(get(Rez.Strings.MinutesAgo), [minutes.toString()]);
    }

    function sendingTo(name as String) as String {
        return Lang.format(get(Rez.Strings.SendingTo), [nameOr(name)]);
    }

    function rate(bpm as Number?) as String {
        return bpm == null ? "--" : bpm.toString();
    }

    //! From seconds for a kilometer to minutes and seconds in the unit of this watch, rounded to
    //! a multiple of step seconds
    function pace(seconds as Numeric?, step as Number) as String {
        if (seconds == null) {
            return "--";
        }
        var inUnit = isPaceInMiles() ? seconds * 1.609344 : seconds;
        var rounded = (inUnit + step / 2.0).toNumber() / step * step;
        return (rounded / 60).toString() + ":" + (rounded % 60).format("%02d");
    }

    function paceUnit() as String {
        return "/" + get(isPaceInMiles() ? Rez.Strings.Miles : Rez.Strings.Km);
    }

    function isPaceInMiles() as Boolean {
        return System.getDeviceSettings().paceUnits == System.UNIT_STATUTE;
    }
}
