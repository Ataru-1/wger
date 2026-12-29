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

    //! A stored number, where 0 means that there was none
    function known(value as Number) as String {
        return value > 0 ? value.toString() : "--";
    }

    function duration(seconds as Number) as String {
        var minutes = seconds / 60;
        var tail = (seconds % 60).format("%02d");
        if (minutes < 60) {
            return minutes.toString() + ":" + tail;
        }
        return (minutes / 60).toString() + ":" + (minutes % 60).format("%02d") + ":" + tail;
    }

    //! For long totals, without seconds
    function hours(seconds as Number) as String {
        var minutes = seconds / 60;
        return minutes < 60 ? minutes.toString() + " MIN" : (minutes / 60).toString() + "H " + (minutes % 60).format("%02d") + "M";
    }

    function distance(meters as Float?) as String {
        return meters == null ? "-- " + distanceUnit() : (meters / unitMeters()).format("%.2f") + " " + distanceUnit();
    }

    function totalDistance(meters as Number) as String {
        return (meters / unitMeters()).format(meters < 1000000 ? "%.1f" : "%.0f") + " " + distanceUnit();
    }

    function isDistanceInMiles() as Boolean {
        return System.getDeviceSettings().distanceUnits == System.UNIT_STATUTE;
    }

    function unitMeters() as Float {
        return isDistanceInMiles() ? 1609.344 : 1000.0;
    }

    function distanceUnit() as String {
        return get(isDistanceInMiles() ? Rez.Strings.Miles : Rez.Strings.Km);
    }

    function daysAgo(days as Number) as String {
        if (days <= 1) {
            return get(days == 1 ? Rez.Strings.Yesterday : Rez.Strings.Today);
        }
        return Lang.format(get(Rez.Strings.DaysAgo), [days.toString()]);
    }

    function paceUnit() as String {
        return "/" + get(isPaceInMiles() ? Rez.Strings.Miles : Rez.Strings.Km);
    }

    function isPaceInMiles() as Boolean {
        return System.getDeviceSettings().paceUnits == System.UNIT_STATUTE;
    }
}
