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
        var status = _model.link.getStatus();
        if (status == LinkStatus.NO_FRIENDS) {
            Menus.openAdd(_model, false);
            return true;
        }
        if (status == LinkStatus.PICK_FRIEND) {
            Menus.openFriends(_model, false);
            return true;
        }
        // While running, any tap counts: small targets are hard to hit
        if (_model.run.isActive() || _view.isOnHeart(point[0], point[1])) {
            _model.sendPulse();
        }
        return true;
    }

    function onKey(event as KeyEvent) as Boolean {
        if (event.getKey() != WatchUi.KEY_ENTER) {
            return false;
        }
        if (_model.run.isActive()) {
            _model.run.pause();
            Menus.openRunPause(_model, false);
        } else {
            _model.startRun();
        }
        return true;
    }

    function onBack() as Boolean {
        if (_model.run.isActive()) {
            _model.showNotice(Rez.Strings.StopFirst);
            return true;
        }
        return false; // leave the app
    }

    function onHold(event as ClickEvent) as Boolean {
        Menus.openMain(_model);
        return true;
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
