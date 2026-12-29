import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

// The background part of the app is only HeartService. The compiler must not expect the rest there.
(:background)
class HeartLinkApp extends Application.AppBase {
    private var _model as HeartModel? = null;

    function initialize() {
        AppBase.initialize();
    }

    //! Before the first view there is nothing to do. Later it means: back after a time in the background.
    (:typecheck(disableBackgroundCheck))
    function onStart(state as Dictionary?) as Void {
        var model = _model;
        if (model != null) {
            Schedule.update(false);
            model.start();
        }
    }

    (:typecheck(disableBackgroundCheck))
    function getInitialView() as [Views] or [Views, InputDelegates] {
        var old = _model;
        if (old != null) {
            old.stop();
        }
        Schedule.update(false);
        var model = new HeartModel();
        model.start();
        _model = model;
        var view = new MainView(model);
        return [view, new MainDelegate(model, view)];
    }

    function getServiceDelegate() as [System.ServiceDelegate] {
        return [new HeartService()];
    }

    (:typecheck(disableBackgroundCheck))
    function onStop(state as Dictionary?) as Void {
        var model = _model; // kept: the watch may bring the app back
        if (model != null) { // null in the background part
            model.stop();
            Schedule.update(true);
        }
    }

    //! The settings were changed in the phone app
    (:typecheck(disableBackgroundCheck))
    function onSettingsChanged() as Void {
        var model = _model;
        if (model != null) {
            model.link.refresh();
            WatchUi.requestUpdate();
        }
    }
}
