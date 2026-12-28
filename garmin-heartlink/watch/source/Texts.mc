import Toybox.Lang;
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

    function rate(bpm as Number?) as String {
        return bpm == null ? "--" : bpm.toString();
    }
}
