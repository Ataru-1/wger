import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

//! "SAM SENT YOU A HEART PULSE", over whatever screen is open. That one stays as it is underneath.
class MessageView extends WatchUi.View {
    private static var _isOpen as Boolean = false;
    private var _model as HeartModel;

    function initialize(model as HeartModel) {
        View.initialize();
        _model = model;
    }

    static function open(model as HeartModel) as Void {
        _isOpen = true;
        WatchUi.pushView(new MessageView(model), new MessageDelegate(model), WatchUi.SLIDE_UP);
    }

    static function close() as Void {
        if (_isOpen) {
            _isOpen = false;
            WatchUi.popView(WatchUi.SLIDE_DOWN);
        }
    }

    //! True if the message was open and its place on the screen is free for something else
    static function giveWay() as Boolean {
        var wasOpen = _isOpen;
        _isOpen = false;
        return wasOpen;
    }

    function onUpdate(dc as Dc) as Void {
        Screen.clear(dc);
        var pulse = _model.message;
        if (pulse == null) {
            return; // about to close
        }
        var cx = dc.getWidth() / 2;
        var cell = Screen.px(dc, 6);
        var frame = _model.pulseBeat.frame;
        HeartArt.draw(dc, cx, Screen.px(dc, 94), cell + (frame > 0 ? 1 : 0), cell + (frame > 1 ? 1 : 0), Palette.FRIENDS[pulse.from.friend.color], true);
        Pixel.writeOutlined(dc, cx, Screen.px(dc, 90), cell * 15, Screen.px(dc, 6), Texts.rate(pulse.hr), 0xFFFFFF);

        Pixel.frame(dc, Screen.px(dc, 39), Screen.px(dc, 172), Screen.px(dc, 312), Screen.px(dc, 136), Screen.px(dc, 4), Palette.LIGHT);
        var width = Screen.px(dc, 284);
        var reply = _model.replyText;
        if (reply != null) {
            Pixel.write(dc, cx, Screen.px(dc, 240), width, Screen.px(dc, 5), reply, Palette.LIGHT);
            return;
        }
        Pixel.write(dc, cx, Screen.px(dc, 206), width, Screen.px(dc, 5), Texts.nameOr(pulse.from.friend.name), 0xFFFFFF);
        Pixel.write(dc, cx, Screen.px(dc, 243), width, Screen.px(dc, 4), Texts.get(Rez.Strings.SentYouA), Palette.LIGHT);
        Pixel.write(dc, cx, Screen.px(dc, 277), width, Screen.px(dc, 4), Texts.get(Rez.Strings.HeartPulse), Palette.LIGHT);
        Pixel.write(dc, cx, Screen.px(dc, 331), Screen.px(dc, 256), Screen.px(dc, 3), Texts.get(Rez.Strings.TapToReply), Palette.BRIGHT);
    }
}

class MessageDelegate extends WatchUi.BehaviorDelegate {
    private var _model as HeartModel;

    function initialize(model as HeartModel) {
        BehaviorDelegate.initialize();
        _model = model;
    }

    //! Tap or start button
    function onSelect() as Boolean {
        _model.reply();
        return true;
    }

    //! Back to where I was. The heartbeat goes on.
    function onBack() as Boolean {
        _model.closeMessage();
        return true;
    }
}
