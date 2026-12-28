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
            pushRunMenu();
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
        return pushFeelMenu();
    }

    //! Left swipe on the Venu 4
    function onActionMenu() as Boolean {
        return pushFeelMenu();
    }

    //! Not sent by the Venu 4, but costs nothing on a watch that does
    function onMenu() as Boolean {
        return pushFeelMenu();
    }

    private function pushFeelMenu() as Boolean {
        var menu = new WatchUi.Menu2({ :title => Rez.Strings.FeelTitle });
        var labels = [Rez.Strings.FeelMine, Rez.Strings.FeelFriend, Rez.Strings.FeelOff] as Array<ResourceId>;
        var values = [Feel.MINE, Feel.FRIEND, Feel.OFF] as Array<Number>;
        for (var i = 0; i < values.size(); i++) {
            var mark = values[i] == _model.getFeelChoice() ? Rez.Strings.Selected : null;
            menu.addItem(new WatchUi.MenuItem(labels[i], mark, values[i], null));
        }
        WatchUi.pushView(menu, new FeelMenuDelegate(_model), WatchUi.SLIDE_LEFT);
        return true;
    }

    private function pushRunMenu() as Void {
        var menu = new WatchUi.Menu2({ :title => Rez.Strings.RunTitle });
        menu.addItem(new WatchUi.MenuItem(Rez.Strings.RunResume, null, :resume, null));
        menu.addItem(new WatchUi.MenuItem(Rez.Strings.RunSave, null, :save, null));
        menu.addItem(new WatchUi.MenuItem(Rez.Strings.RunDiscard, null, :discard, null));
        WatchUi.pushView(menu, new RunMenuDelegate(_model), WatchUi.SLIDE_UP);
    }
}

class FeelMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _model as HeartModel;

    function initialize(model as HeartModel) {
        Menu2InputDelegate.initialize();
        _model = model;
    }

    function onSelect(item as MenuItem) as Void {
        _model.setFeel(item.getId() as Number);
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}

class RunMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _model as HeartModel;

    function initialize(model as HeartModel) {
        Menu2InputDelegate.initialize();
        _model = model;
    }

    function onSelect(item as MenuItem) as Void {
        var choice = item.getId();
        if (choice == :save) {
            _model.run.finish(true);
        } else if (choice == :discard) {
            _model.run.finish(false);
        } else {
            _model.run.resume();
        }
        WatchUi.popView(WatchUi.SLIDE_DOWN);
    }

    //! Going back without choosing keeps the run going, so nothing is lost by accident
    function onBack() as Void {
        _model.run.resume();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
    }
}
