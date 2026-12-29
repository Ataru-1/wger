import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

// The background part of the app is only MoveService. The compiler must not expect the rest there.
(:background)
class HeartLinkApp extends Application.AppBase {
    private var _model as HeartModel? = null;

    function initialize() {
        AppBase.initialize();
    }

    (:typecheck(disableBackgroundCheck))
    function getInitialView() as [Views] or [Views, InputDelegates] {
        var model = new HeartModel();
        model.start();
        _model = model;
        var view = new MainView(model);
        return [view, new MainDelegate(model, view)];
    }

    function getServiceDelegate() as [System.ServiceDelegate] {
        return [new MoveService()];
    }

    (:typecheck(disableBackgroundCheck))
    function onStop(state as Dictionary?) as Void {
        var model = _model;
        _model = null;
        if (model != null) {
            model.stop();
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
