import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class HeartLinkApp extends Application.AppBase {
    private var _model as HeartModel? = null;

    function initialize() {
        AppBase.initialize();
    }

    function getInitialView() as [Views] or [Views, InputDelegates] {
        var model = new HeartModel();
        model.start();
        _model = model;
        var view = new MainView(model);
        return [view, new MainDelegate(model, view)];
    }

    function onStop(state as Dictionary?) as Void {
        var model = _model;
        _model = null;
        if (model != null) {
            model.stop();
        }
    }

    //! The settings were changed in the phone app
    function onSettingsChanged() as Void {
        var model = _model;
        if (model != null) {
            model.link.loadSettings();
            WatchUi.requestUpdate();
        }
    }
}
