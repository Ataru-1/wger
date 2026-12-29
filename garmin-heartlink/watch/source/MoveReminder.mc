import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.Notifications;
import Toybox.System;
import Toybox.Time;
import Toybox.UserProfile;

//! Has the user been sitting for long, and is it a good time to say so?
(:background)
module MoveReminder {
    //! 0 to 5, from Garmin's own move bar
    function level() as Number {
        var level = ActivityMonitor.getInfo().moveBarLevel;
        return level == null ? 0 : level;
    }

    //! Asleep by the user's usual hours, or Do Not Disturb is on
    function isQuietTime() as Boolean {
        var settings = System.getDeviceSettings();
        if ((settings has :doNotDisturb) && settings.doNotDisturb) {
            return true;
        }
        var profile = UserProfile.getProfile();
        var sleep = profile.sleepTime;
        var wake = profile.wakeTime;
        var clock = System.getClockTime();
        var time = clock.hour * 3600 + clock.min * 60;
        if (sleep == null || wake == null) {
            return time < 8 * 3600 || time >= 22 * 3600;
        }
        return isBetween(time, sleep.value(), wake.value());
    }

    //! Also right when the night goes over midnight
    function isBetween(time as Number, from as Number, to as Number) as Boolean {
        return from <= to ? (time >= from && time < to) : (time >= from || time < to);
    }

    function isDue() as Boolean {
        return level() > ActivityMonitor.MOVE_BAR_LEVEL_MIN && !isQuietTime();
    }

    //! Remind also while the app is closed
    function isAlways() as Boolean {
        var value = Application.Storage.getValue("move"); // Settings.MOVE is not loaded here
        return value instanceof Number && value == 2;
    }

    //! In the background: once an hour, however often that runs
    function isTimeToLook() as Boolean {
        var now = Time.now().value();
        var last = Application.Storage.getValue("moveLooked");
        if (!isAlways() || (last instanceof Number && now - last >= 0 && now - last < 3500)) {
            return false;
        }
        Application.Storage.setValue("moveLooked", now);
        return true;
    }
}

//! Runs for a moment while the app is closed, if the user has asked for it
(:background)
class HeartService extends System.ServiceDelegate {
    function initialize() {
        ServiceDelegate.initialize();
    }

    function onTemporalEvent() as Void {
        if (MoveReminder.isTimeToLook() && (Toybox has :Notifications) && MoveReminder.isDue()) {
            // Plain text: resources of the app are not loaded here
            Notifications.showNotification("Time to move", "A short walk is enough", { :dismissPrevious => false });
        }
        if (Closed.isSet(Closed.ACTIVE)) {
            new ClosedRun().start(); // ends the run itself
        } else {
            Background.exit(null);
        }
    }
}
