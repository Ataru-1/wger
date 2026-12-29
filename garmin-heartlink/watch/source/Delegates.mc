import Toybox.Lang;
import Toybox.WatchUi;

class MainDelegate extends WatchUi.BehaviorDelegate {
    private var _model as HeartModel;
    private var _view as MainView;

    function initialize(model as HeartModel, view as MainView) {
        BehaviorDelegate.initialize();
        _model = model;
        _view = view;
    }

    // onSelect is left alone on purpose: it would fire for a tap and for the button alike

    function onTap(event as ClickEvent) as Boolean {
        var point = event.getCoordinates();
        if (_model.link.viewed == null) {
            if (_model.run.isActive()) {
                return true; // no menu over the numbers by accident
            }
            Menus.openAdd(_model, false);
            return true;
        }
        if (_model.message != null && _model.run.isActive()) {
            _model.reply(); // the message on the run screen
            return true;
        }
        // While running, any tap counts: small targets are hard to hit
        if (_model.run.isActive() || _view.isOnHeart(point[0], point[1])) {
            _model.sendPulse();
        }
        return true;
    }

    //! Start button: the menu, or in a run its pause. Only START RUN in the menu starts one.
    function onKey(event as KeyEvent) as Boolean {
        if (event.getKey() != WatchUi.KEY_ENTER) {
            return false;
        }
        if (!_model.run.isActive()) {
            Menus.openMain(_model);
        } else if (!Press.isDouble()) {
            _model.run.pause();
            Menus.openRunPause(_model, false);
        }
        return true;
    }

    function onBack() as Boolean {
        if (_model.run.isActive()) {
            _model.showNotice(Texts.get(Rez.Strings.StopFirst));
            return true;
        }
        return false; // leave the app
    }

    function onHold(event as ClickEvent) as Boolean {
        Menus.openMain(_model);
        return true;
    }

    //! Swipe up or down: one heart or both. A run has its own screen with both.
    function onNextPage() as Boolean {
        if (!_model.run.isActive()) {
            _model.turnPage();
        }
        return true;
    }

    function onPreviousPage() as Boolean {
        return onNextPage();
    }

    //! Left swipe on the Venu 4
    function onActionMenu() as Boolean {
        Menus.openMain(_model);
        return true;
    }

    //! Not sent by the Venu 4, but costs nothing on a watch that does
    function onMenu() as Boolean {
        Menus.openMain(_model);
        return true;
    }
}
