import Toybox.Application;
import Toybox.Lang;

//! Choices made on the watch
module Settings {
    const NAME = "myName";
    const RUN_LIMIT = "runLimit";   // beats per minute, AUTO or OFF
    const REST_LIMIT = "restLimit"; // beats per minute or OFF
    const MOVE = "move";
    const PAGE = "page";
    const HEARTBEAT = "heartbeat"; // one of Feel
    const BUZZING = "buzzing";     // OFF or 1
    // Sharing while closed: Closed.SETTING

    const OFF = 0;
    const AUTO = -1;
    const DEFAULT_REST_LIMIT = 120;

    const MOVE_OPEN = 1;   // remind only while the app is open
    const MOVE_ALWAYS = 2; // also when it is closed

    function getNumber(key as String, preset as Number) as Number {
        var value = Application.Storage.getValue(key);
        return (value instanceof Number) ? value : preset;
    }

    function set(key as String, value as Number or String) as Void {
        Application.Storage.setValue(key, value);
    }
}

//! Settings that come from the phone or from properties.xml. All optional.
module PhoneSettings {
    function read(key as String) as String {
        var value = Application.Properties.getValue(key);
        return (value instanceof String) ? trim(value) : "";
    }

    //! Typing on a phone easily adds a space at the end
    function trim(text as String) as String {
        while (text.length() > 0 && " ".equals(text.substring(text.length() - 1, text.length()))) {
            text = text.substring(0, text.length() - 1) as String;
        }
        return text;
    }

    //! My name: what was entered on the watch goes first
    function myName() as String {
        var stored = Application.Storage.getValue(Settings.NAME);
        var name = (stored instanceof String) ? trim(stored) : read("myName");
        return name.length() > 12 ? name.substring(0, 12) as String : name;
    }

    //! Address without a slash at the end, "" = no server
    function serverUrl() as String {
        var url = read("serverUrl");
        while (url.length() > 0 && "/".equals(url.substring(url.length() - 1, url.length()))) {
            url = url.substring(0, url.length() - 1) as String;
        }
        return url;
    }

    //! 16 to 64 letters, digits, - or _, at least 6 different ones
    function isCodeValid(code as String) as Boolean {
        var bytes = code.toUtf8Array();
        var seen = {} as Dictionary<Number, Boolean>;
        for (var i = 0; i < bytes.size(); i++) {
            var c = bytes[i];
            if (!((c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 45 || c == 95)) {
                return false;
            }
            seen.put(c, true);
        }
        return bytes.size() >= 16 && bytes.size() <= 64 && seen.size() >= 6;
    }
}
