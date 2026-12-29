import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! One press does one thing. The rest of it, or a quick second one, must not choose a row of the
//! menu that has just opened, or act on the screen behind a menu that has just closed.
module Press {
    const GUARD_MS = 700;
    var _at as Number? = null;

    function mark() as Void {
        _at = System.getTimer();
    }

    function isDouble() as Boolean {
        var at = _at;
        return at != null && System.getTimer() - at < GUARD_MS;
    }
}

//! What each menu contains
module Menus {
    const LOG_LETTERS = 17; // so many fit beside the heart

    function open(menu as PixelMenu, delegate as WatchUi.Menu2InputDelegate) as Void {
        WatchUi.pushView(menu, delegate, WatchUi.SLIDE_LEFT);
    }

    //! In place of the open menu: one step back then leads to the heart
    function replace(menu as PixelMenu, delegate as WatchUi.Menu2InputDelegate) as Void {
        WatchUi.switchToView(menu, delegate, WatchUi.SLIDE_LEFT);
    }

    function show(menu as PixelMenu, delegate as WatchUi.Menu2InputDelegate, fromMenu as Boolean) as Void {
        if (fromMenu) {
            replace(menu, delegate);
        } else {
            open(menu, delegate);
        }
    }

    function openMain(model as HeartModel) as Void {
        if (Press.isDouble()) {
            return;
        }
        Press.mark();
        var menu = new PixelMenu(Texts.get(Rez.Strings.MenuTitle));
        if (!model.run.isActive()) {
            menu.add(:run, Texts.get(Rez.Strings.StartRun), Pixel.ICON_PLAY);
            menu.add(:log, Texts.get(Rez.Strings.RunLogTitle), Pixel.ICON_LIST);
        }
        menu.add(:feel, Texts.get(Rez.Strings.FeelTitle), Pixel.ICON_HEART).value = describeFeel(model.getFeelChoice());
        menu.add(:buzz, Texts.get(Rez.Strings.Buzzing), Pixel.ICON_BUZZ).value = describeBuzzing();
        menu.add(:friends, Texts.get(Rez.Strings.FriendsTitle), Pixel.ICON_FRIEND);
        menu.add(:progress, Texts.get(Rez.Strings.ProgressTitle), Pixel.ICON_CHART);
        menu.add(:breathe, Texts.get(Rez.Strings.BreatheTitle), Pixel.ICON_BREATH);
        menu.add(:alerts, Texts.get(Rez.Strings.AlertsTitle), Pixel.ICON_BELL);
        menu.add(:closed, Texts.get(Rez.Strings.Sharing), Pixel.ICON_PHONE).value = describeClosed();
        menu.add(:name, Texts.get(Rez.Strings.NameTitle), Pixel.ICON_PLUS);
        open(menu, new MainMenuDelegate(model));
    }

    //! The newest run first
    function openRunLog() as Void {
        var runs = RunLog.load();
        if (runs.size() == 0) {
            WatchUi.pushView(new NoRunsView(), new NoRunsDelegate(), WatchUi.SLIDE_LEFT);
            return;
        }
        var known = Friends.load();
        var menu = new PixelMenu(Texts.get(Rez.Strings.RunLogTitle));
        for (var i = runs.size() - 1; i >= 0; i--) {
            var run = runs[i];
            var item = menu.add(i, Texts.distance(run.meters > 0 ? run.meters.toFloat() : null), null);
            item.isSmall = true;
            var day = Texts.day(run.day) + " - ";
            var count = run.friends.size();
            if (count == 0) {
                item.heart = Palette.MINE;
                item.isMine = true;
                item.value = day + Texts.get(Rez.Strings.Alone);
                continue;
            }
            // The first one who is still in the friend list
            var friend = null as Friend?;
            for (var j = 0; j < count; j++) {
                friend = RunLog.find(known, run.friends[j].id);
                if (friend != null) {
                    break;
                }
            }
            var more = count > 1 ? " +" + (count - 1).toString() : "";
            var name = Pixel.shorten(Texts.nameOr(friend != null ? friend.name : ""), LOG_LETTERS - day.length() - more.length());
            item.heart = friend != null ? Palette.FRIENDS[friend.color] : Palette.NOBODY;
            item.value = day + name + more;
        }
        open(menu, new RunLogMenuDelegate(runs));
    }

    function openFeel(model as HeartModel) as Void {
        var menu = new PixelMenu(Texts.get(Rez.Strings.FeelTitle));
        for (var i = 0; i <= Feel.OFF; i++) {
            menu.add(i, describeFeel(i), null).isChosen = i == model.getFeelChoice();
        }
        replace(menu, new FeelMenuDelegate(model));
    }

    //! fromMenu: this one takes the place of an open menu
    function openFriends(model as HeartModel, fromMenu as Boolean) as Void {
        var menu = new PixelMenu(Texts.get(Rez.Strings.FriendsTitle));
        var viewed = model.link.viewed;
        for (var i = 0; i < model.link.friends.size(); i++) {
            var friend = model.link.friends[i].friend;
            var isViewed = viewed != null && viewed.friend.id.equals(friend.id);
            var item = menu.add(friend.id, Texts.nameOr(friend.name), isViewed ? Pixel.ICON_CHECK : null);
            item.heart = Palette.FRIENDS[friend.color];
            item.source = model.link;
            item.value = friend.isPaused ? Texts.get(Rez.Strings.SharingPaused) : "";
        }
        menu.add(:add, Texts.get(Rez.Strings.AddFriend), Pixel.ICON_PLUS);
        model.friendMenu = menu;
        show(menu, new FriendsMenuDelegate(model), fromMenu);
    }

    function openFriend(model as HeartModel, friend as Friend) as Void {
        var menu = new PixelMenu(Texts.nameOr(friend.name));
        menu.add(:view, Texts.get(Rez.Strings.ViewHeart), null).heart = Palette.FRIENDS[friend.color];
        menu.add(:share, Texts.get(Rez.Strings.MyPulse), Pixel.ICON_HEART).value = describeSharing(friend);
        if (!friend.id.equals(Friends.CODE_ID)) {
            menu.add(:remove, Texts.get(Rez.Strings.RemoveFriend), Pixel.ICON_ALONE);
        }
        replace(menu, new FriendMenuDelegate(model, friend));
    }

    function describeFeel(feel as Number) as String {
        if (feel == Feel.OFF) {
            return Texts.get(Rez.Strings.Off);
        }
        return Texts.get(feel == Feel.FRIEND ? Rez.Strings.FeelFriend : Rez.Strings.FeelMine);
    }

    function describeBuzzing() as String {
        return Texts.get(Buzz.isOn ? Rez.Strings.On : Rez.Strings.Off);
    }

    function describeClosed() as String {
        return Texts.get(Closed.isOn() ? Rez.Strings.AlsoClosed : Rez.Strings.OnlyOpen);
    }

    function describeSharing(friend as Friend) as String {
        return Texts.get(friend.isPaused ? Rez.Strings.SharingPaused : Rez.Strings.SharingOn);
    }

    //! Going back is the first choice, so that a double tap removes nobody
    function openRemove(model as HeartModel, friend as Friend) as Void {
        var menu = new PixelMenu(Texts.get(Rez.Strings.RemoveTitle));
        menu.add(:keep, Texts.get(Rez.Strings.Keep), Pixel.ICON_CHECK).value = Texts.nameOr(friend.name);
        menu.add(:remove, Texts.get(Rez.Strings.RemoveForGood), Pixel.ICON_ALONE);
        replace(menu, new RemoveMenuDelegate(model, friend));
    }

    function openAdd(model as HeartModel, fromMenu as Boolean) as Void {
        var menu = new PixelMenu(Texts.get(Rez.Strings.AddFriend));
        menu.add(true, Texts.get(Rez.Strings.ShowCode), null);
        menu.add(false, Texts.get(Rez.Strings.EnterCode), null);
        show(menu, new AddMenuDelegate(model), fromMenu);
    }

    function openRunPause(model as HeartModel, fromMenu as Boolean) as Void {
        Press.mark();
        var menu = new PixelMenu(Texts.get(Rez.Strings.RunTitle));
        menu.add(:resume, Texts.get(Rez.Strings.RunResume), Pixel.ICON_PLAY);
        var save = menu.add(:save, Texts.get(Rez.Strings.RunSave), Pixel.ICON_CHECK);
        var average = model.run.getAveragePace();
        if (average != null) {
            save.value = Texts.get(Rez.Strings.AveragePace) + " " + Texts.pace(average, 1) + Texts.paceUnit();
        }
        menu.add(:discard, Texts.get(Rez.Strings.RunDiscard), Pixel.ICON_ALONE);
        show(menu, new RunMenuDelegate(model), fromMenu);
    }

    function openDiscard(model as HeartModel) as Void {
        Press.mark();
        var menu = new PixelMenu(Texts.get(Rez.Strings.DiscardTitle));
        menu.add(:keep, Texts.get(Rez.Strings.Keep), Pixel.ICON_CHECK);
        menu.add(:discard, Texts.get(Rez.Strings.DiscardForGood), Pixel.ICON_ALONE);
        replace(menu, new DiscardMenuDelegate(model));
    }

    function openAlerts(model as HeartModel) as Void {
        var menu = new PixelMenu(Texts.get(Rez.Strings.AlertsTitle));
        var labels = [Rez.Strings.RunLimit, Rez.Strings.RestLimit, Rez.Strings.MoveTitle] as Array<ResourceId>;
        var keys = [Settings.RUN_LIMIT, Settings.REST_LIMIT, Settings.MOVE] as Array<String>;
        for (var i = 0; i < keys.size(); i++) {
            menu.add(keys[i], Texts.get(labels[i]), null).value = describe(model, keys[i], current(keys[i]));
        }
        open(menu, new AlertsMenuDelegate(model));
    }

    //! All values one setting can have
    function openValues(model as HeartModel, parent as PixelItem) as Void {
        var key = parent.getId() as String;
        var values = [] as Array<Number>;
        if (key.equals(Settings.MOVE)) {
            values = [Settings.MOVE_OPEN, Settings.MOVE_ALWAYS, Settings.OFF] as Array<Number>;
        } else {
            var isRun = key.equals(Settings.RUN_LIMIT);
            if (isRun) {
                values.add(Settings.AUTO);
            }
            values.add(Settings.OFF);
            for (var bpm = isRun ? 130 : 100; bpm <= (isRun ? 200 : 150); bpm += 5) {
                values.add(bpm);
            }
        }
        var menu = new PixelMenu(parent.label);
        for (var i = 0; i < values.size(); i++) {
            menu.add(values[i], describe(model, key, values[i]), null).isChosen = values[i] == current(key);
        }
        open(menu, new ValuesMenuDelegate(model, parent));
    }

    function current(key as String) as Number {
        if (key.equals(Settings.MOVE)) {
            return Settings.getNumber(key, Settings.MOVE_OPEN);
        }
        return Settings.getNumber(key, key.equals(Settings.RUN_LIMIT) ? Settings.AUTO : Settings.DEFAULT_REST_LIMIT);
    }

    function describe(model as HeartModel, key as String, value as Number) as String {
        if (value == Settings.OFF) {
            return Texts.get(Rez.Strings.Off);
        }
        if (key.equals(Settings.MOVE)) {
            return Texts.get(value == Settings.MOVE_ALWAYS ? Rez.Strings.MoveAlways : Rez.Strings.MoveOpen);
        }
        if (value == Settings.AUTO) {
            return Texts.get(Rez.Strings.Auto) + " " + model.getAutoRunLimit().toString();
        }
        return value.toString();
    }
}

class MainMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _model as HeartModel;

    function initialize(model as HeartModel) {
        Menu2InputDelegate.initialize();
        _model = model;
    }

    function onSelect(item as MenuItem) as Void {
        if (Press.isDouble()) {
            return;
        }
        var id = item.getId();
        if (id == :run) {
            Press.mark();
            WatchUi.popView(WatchUi.SLIDE_RIGHT);
            _model.startRun();
        } else if (id == :log) {
            Menus.openRunLog();
        } else if (id == :feel) {
            Menus.openFeel(_model);
        } else if (id == :buzz) {
            _model.setBuzzing(!Buzz.isOn);
            (item as PixelItem).value = Menus.describeBuzzing();
            WatchUi.requestUpdate();
        } else if (id == :friends) {
            Menus.openFriends(_model, true);
        } else if (id == :progress) {
            var view = new ProgressView();
            WatchUi.pushView(view, new ProgressDelegate(view), WatchUi.SLIDE_LEFT);
        } else if (id == :breathe) {
            WatchUi.pushView(new BreatheView(_model), new BreatheDelegate(), WatchUi.SLIDE_LEFT);
        } else if (id == :alerts) {
            Menus.openAlerts(_model);
        } else if (id == :closed) {
            var row = item as PixelItem;
            if (Closed.isOn()) {
                _model.setClosed(false);
                row.value = Menus.describeClosed();
                WatchUi.requestUpdate();
            } else {
                var hasServer = PhoneSettings.serverUrl().length() > 0;
                WatchUi.pushView(new ClosedInfoView(hasServer), new ClosedInfoDelegate(hasServer, _model, row), WatchUi.SLIDE_LEFT);
            }
        } else if (id == :name) {
            _model.isTyping = true;
            WatchUi.pushView(new WatchUi.TextPicker(PhoneSettings.myName()), new NameDelegate(_model), WatchUi.SLIDE_LEFT);
        }
    }
}

class RunLogMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _runs as Array<LogRun>;

    function initialize(runs as Array<LogRun>) {
        Menu2InputDelegate.initialize();
        _runs = runs;
    }

    function onSelect(item as MenuItem) as Void {
        var view = new RunLogView(_runs[item.getId() as Number]);
        WatchUi.pushView(view, new RunLogDelegate(view), WatchUi.SLIDE_LEFT);
    }
}

//! Garmin's own keyboard
class NameDelegate extends WatchUi.TextPickerDelegate {
    private var _model as HeartModel;

    function initialize(model as HeartModel) {
        TextPickerDelegate.initialize();
        _model = model;
    }

    function onTextEntered(text as String, changed as Boolean) as Boolean {
        Settings.set(Settings.NAME, text);
        _model.link.refresh();
        _model.isTyping = false;
        return true;
    }

    function onCancel() as Boolean {
        _model.isTyping = false;
        return true;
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

class FriendsMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _model as HeartModel;

    function initialize(model as HeartModel) {
        Menu2InputDelegate.initialize();
        _model = model;
    }

    function onSelect(item as MenuItem) as Void {
        _model.friendMenu = null;
        var id = item.getId();
        var link = id instanceof String ? _model.link.find(id) : null;
        if (link != null) {
            Menus.openFriend(_model, link.friend);
        } else {
            Menus.openAdd(_model, true);
        }
    }

    function onBack() as Void {
        _model.friendMenu = null;
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}

class FriendMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _model as HeartModel;
    private var _friend as Friend;

    function initialize(model as HeartModel, friend as Friend) {
        Menu2InputDelegate.initialize();
        _model = model;
        _friend = friend;
    }

    function onSelect(item as MenuItem) as Void {
        var id = item.getId();
        if (id == :remove) {
            Menus.openRemove(_model, _friend);
        } else if (id == :share) {
            _friend.isPaused = !_friend.isPaused;
            _model.setPaused(_friend.id, _friend.isPaused);
            (item as PixelItem).value = Menus.describeSharing(_friend);
            WatchUi.requestUpdate();
        } else {
            _model.viewFriend(_friend.id);
            WatchUi.popView(WatchUi.SLIDE_RIGHT);
        }
    }
}

class RemoveMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _model as HeartModel;
    private var _friend as Friend;

    function initialize(model as HeartModel, friend as Friend) {
        Menu2InputDelegate.initialize();
        _model = model;
        _friend = friend;
    }

    function onSelect(item as MenuItem) as Void {
        if (item.getId() == :remove) {
            _model.removeFriend(_friend.id);
        }
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}

class AddMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _model as HeartModel;

    function initialize(model as HeartModel) {
        Menu2InputDelegate.initialize();
        _model = model;
    }

    function onSelect(item as MenuItem) as Void {
        if (Friends.isFull()) {
            WatchUi.popView(WatchUi.SLIDE_RIGHT);
            _model.showNotice(Texts.get(Rez.Strings.ListFull));
            return;
        }
        var view = new PairView(_model, item.getId() == true);
        WatchUi.switchToView(view, new PairDelegate(view), WatchUi.SLIDE_LEFT);
    }
}

class RunMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _model as HeartModel;

    function initialize(model as HeartModel) {
        Menu2InputDelegate.initialize();
        _model = model;
    }

    function onSelect(item as MenuItem) as Void {
        if (Press.isDouble()) {
            return;
        }
        var choice = item.getId();
        if (choice == :discard) {
            Menus.openDiscard(_model);
            return;
        }
        Press.mark();
        if (choice == :save) {
            _model.finishRun(true);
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

class DiscardMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _model as HeartModel;

    function initialize(model as HeartModel) {
        Menu2InputDelegate.initialize();
        _model = model;
    }

    function onSelect(item as MenuItem) as Void {
        if (Press.isDouble()) {
            return;
        }
        if (item.getId() == :discard) {
            Press.mark();
            _model.finishRun(false);
            WatchUi.popView(WatchUi.SLIDE_DOWN);
        } else {
            onBack();
        }
    }

    //! The run is still paused, so return to the pause menu
    function onBack() as Void {
        Menus.openRunPause(_model, true);
    }
}

class AlertsMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _model as HeartModel;

    function initialize(model as HeartModel) {
        Menu2InputDelegate.initialize();
        _model = model;
    }

    function onSelect(item as MenuItem) as Void {
        Menus.openValues(_model, item as PixelItem);
    }
}

class ValuesMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _model as HeartModel;
    private var _parent as PixelItem;

    function initialize(model as HeartModel, parent as PixelItem) {
        Menu2InputDelegate.initialize();
        _model = model;
        _parent = parent;
    }

    function onSelect(item as MenuItem) as Void {
        var key = _parent.getId() as String;
        var value = item.getId() as Number;
        Settings.set(key, value);
        if (key.equals(Settings.MOVE)) {
            Schedule.update(false);
        }
        _parent.value = Menus.describe(_model, key, value);
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}
