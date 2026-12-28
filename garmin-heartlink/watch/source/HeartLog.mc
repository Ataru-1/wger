import Toybox.Application;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Time;
import Toybox.UserProfile;

module Trend {
    const NEEDS_DAYS = 0; // value: how many more days
    const STEADY = 1;
    const LOWER = 2;      // value: by how many beats per minute
    const HIGHER = 3;
}

//! One resting heart rate per day, kept on the watch only. Garmin gives apps no long history.
module HeartLog {
    const KEY = "resting";
    const MAX_DAYS = 120;

    const RECENT_DAYS = 14;  // compared with the 28 days before
    const BEFORE_DAYS = 28;
    const MIN_VALUES = 7;    // in each of the two
    const MIN_CHANGE = 2.0;  // beats per minute

    //! Days since 1970 in local time
    function today() as Number {
        return (Time.now().value() + System.getClockTime().timeZoneOffset) / 86400;
    }

    //! Day and value in turns, oldest first
    function load() as Array<Number> {
        var stored = Application.Storage.getValue(KEY);
        return (stored instanceof Array) ? stored as Array<Number> : [] as Array<Number>;
    }

    //! Remember today's value from the watch, if it has one
    function record() as Void {
        var resting = UserProfile.getProfile().restingHeartRate;
        if (resting != null && resting >= 25 && resting <= 150) {
            var log = add(load(), today(), resting);
            Application.Storage.setValue(KEY, log as Array<Application.PropertyValueType>);
        }
    }

    function add(log as Array<Number>, day as Number, value as Number) as Array<Number> {
        var size = log.size();
        if (size >= 2 && log[size - 2] >= day) {
            log[size - 1] = value; // the watch corrects the value during the day
            return log;
        }
        log.add(day);
        log.add(value);
        return log.size() > MAX_DAYS * 2 ? log.slice(2, null) as Array<Number> : log;
    }

    //! Values with from <= day < to
    function between(log as Array<Number>, from as Number, to as Number) as Array<Number> {
        var values = [] as Array<Number>;
        for (var i = 0; i < log.size(); i += 2) {
            if (log[i] >= from && log[i] < to) {
                values.add(log[i + 1]);
            }
        }
        return values;
    }

    function mean(values as Array<Number>) as Float {
        var sum = 0.0;
        for (var i = 0; i < values.size(); i++) {
            sum += values[i];
        }
        return sum / values.size();
    }

    //! Variance of the mean: how far it may be off because of normal ups and downs
    function doubt(values as Array<Number>) as Float {
        var middle = mean(values);
        var sum = 0.0;
        for (var i = 0; i < values.size(); i++) {
            sum += (values[i] - middle) * (values[i] - middle);
        }
        return sum / (values.size() - 1) / values.size();
    }

    //! Returns a Trend kind and its value. Says "steady" unless the change is clearly more than the
    //! usual ups and downs: at least 2 beats, and at least twice the standard error.
    function trend(log as Array<Number>, day as Number) as Array<Number> {
        var split = day + 1 - RECENT_DAYS;
        var recent = between(log, split, day + 1);
        var before = between(log, split - BEFORE_DAYS, split);
        if (recent.size() < MIN_VALUES || before.size() < MIN_VALUES) {
            return [Trend.NEEDS_DAYS, daysMissing(log, day)] as Array<Number>;
        }
        var change = mean(recent) - mean(before);
        var error = 2.0 * Math.sqrt(doubt(recent) + doubt(before));
        var size = change.abs();
        if (size < MIN_CHANGE || size < error) {
            return [Trend.STEADY, 0] as Array<Number>;
        }
        return [change < 0 ? Trend.LOWER : Trend.HIGHER, Math.round(size).toNumber()] as Array<Number>;
    }

    //! After how many more days with a value there is enough to compare
    function daysMissing(log as Array<Number>, day as Number) as Number {
        for (var more = 1; more < RECENT_DAYS + BEFORE_DAYS; more++) {
            var split = day + more + 1 - RECENT_DAYS;
            var recent = between(log, split, day + 1).size() + (more < RECENT_DAYS ? more : RECENT_DAYS);
            var before = between(log, split - BEFORE_DAYS, split).size();
            if (split > day + 1) {
                before += split - day - 1; // new values that have moved on by then
            }
            if (recent >= MIN_VALUES && before >= MIN_VALUES) {
                return more;
            }
        }
        return RECENT_DAYS + BEFORE_DAYS;
    }
}
