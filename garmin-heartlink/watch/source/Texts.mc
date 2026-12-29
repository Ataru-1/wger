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

    function duration(seconds as Number) as String {
        var minutes = seconds / 60;
        var tail = (seconds % 60).format("%02d");
        if (minutes < 60) {
            return minutes.toString() + ":" + tail;
        }
        return (minutes / 60).toString() + ":" + (minutes % 60).format("%02d") + ":" + tail;
    }

    function distance(meters as Float?) as String {
        var miles = System.getDeviceSettings().distanceUnits == System.UNIT_STATUTE;
        var unit = get(miles ? Rez.Strings.Miles : Rez.Strings.Km);
        if (meters == null) {
            return "-- " + unit;
        }
        return (meters / (miles ? 1609.344 : 1000.0)).format("%.2f") + " " + unit;
    }

    //! TODAY, or day and month. From days since 1970, which are local days already.
    function day(days as Number) as String {
        if (days == HeartLog.today()) {
            return get(Rez.Strings.Today);
        }
        // Counted in years that begin in March, so that the leap day comes last
        var rest = (days + 719468) % 146097;
        var year = (rest - rest / 1460 + rest / 36524 - rest / 146096) / 365;
        rest -= 365 * year + year / 4 - year / 100;
        var month = (5 * rest + 2) / 153;
        var date = rest - (153 * month + 2) / 5 + 1;
        var first = (month + 2) % 12 * 3;
        return date.toString() + " " + (get(Rez.Strings.Months).substring(first, first + 3) as String);
    }

    function paceUnit() as String {
        return "/" + get(isPaceInMiles() ? Rez.Strings.Miles : Rez.Strings.Km);
    }

    function isPaceInMiles() as Boolean {
        return System.getDeviceSettings().paceUnits == System.UNIT_STATUTE;
    }
}
