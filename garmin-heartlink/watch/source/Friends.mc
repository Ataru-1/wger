import Toybox.Application;
import Toybox.Cryptography;
import Toybox.Lang;

class Friend {
    var id as String;
    var name as String;
    var root as ByteArray; // radio key
    var room as String;    // name of our room on the server, the only one of these it gets
    var serverRoot as ByteArray; // key for messages through the server
    var number as Number = 0;    // where the friend's watch transmits, 0 = not known yet
    var isPaused as Boolean = false; // this friend does not get my pulse
    var color as Number = -1;    // place in Palette.FRIENDS. Only for my screen, sent to nobody.

    function initialize(friendId as String, friendName as String, radioRoot as ByteArray, serverRoom as String, serverKey as ByteArray) {
        id = friendId;
        name = friendName;
        root = radioRoot;
        room = serverRoom;
        serverRoot = serverKey;
    }

    //! For my statistics. With another shared code it is another friend.
    function statsId() as String {
        return id.equals(Friends.CODE_ID) ? id + "-" + (room.substring(0, 8) as String) : id;
    }
}

//! The friend list. Kept in the app's storage on the watch, which other apps cannot read.
module Friends {
    const MAX = 8;
    const LIST = "friends";
    const VIEWED = "activeFriend";
    const NUMBER = "radioNumber";
    //! The friend from the long shared code in the settings, if there is one
    const CODE_ID = "code";
    const CODE_FRIEND = "codeFriend";

    function load() as Array<Friend> {
        var result = [] as Array<Friend>;
        var stored = Application.Storage.getValue(LIST);
        if (stored instanceof Array) {
            for (var i = 0; i < stored.size(); i++) {
                var item = stored[i] as Dictionary<String, String or Number or Boolean>;
                var friend = new Friend(item["id"] as String, item["name"] as String,
                    Keys.fromHex(item["root"] as String), item["room"] as String,
                    Keys.fromHex(item["serverRoot"] as String));
                friend.number = item["number"] as Number;
                friend.isPaused = item["paused"] as Boolean;
                friend.color = readColor(item["color"]);
                result.add(friend);
            }
        }
        var code = PhoneSettings.read("pairCode");
        if (result.size() < MAX && PhoneSettings.isCodeValid(code)) {
            var friend = fromSecret(CODE_ID, Keys.fromCode(code));
            var known = Application.Storage.getValue(CODE_FRIEND);
            if (known instanceof Dictionary && friend.room.equals(known["room"] as String)) {
                friend.name = known["name"] as String;
                friend.number = known["number"] as Number;
                friend.isPaused = known["paused"] as Boolean;
                friend.color = readColor(known["color"]);
            }
            result.add(friend);
        }
        if (giveColors(result)) {
            save(result);
        }
        return result;
    }

    function readColor(value as Object?) as Number {
        return value instanceof Number && value >= 0 && value < MAX ? value : -1;
    }

    //! A random free color for everybody who has none of their own. Returns true if something changed.
    function giveColors(friends as Array<Friend>) as Boolean {
        var used = [] as Array<Number>;
        var without = [] as Array<Friend>;
        for (var i = 0; i < friends.size(); i++) {
            if (friends[i].color >= 0 && used.indexOf(friends[i].color) < 0) {
                used.add(friends[i].color);
            } else {
                without.add(friends[i]);
            }
        }
        for (var i = 0; i < without.size(); i++) {
            var free = [] as Array<Number>;
            for (var color = 0; color < MAX; color++) {
                if (used.indexOf(color) < 0) {
                    free.add(color);
                }
            }
            without[i].color = free[(Cryptography.randomBytes(1)[0] & 0xFF) % free.size()];
            used.add(without[i].color);
        }
        return without.size() > 0;
    }

    function fromSecret(id as String, secret as ByteArray) as Friend {
        return new Friend(id, "", Keys.radioRoot(secret), Keys.serverRoom(secret), Keys.serverRoot(secret));
    }

    function save(friends as Array<Friend>) as Void {
        var list = [] as Array<Dictionary<String, String or Number or Boolean>>;
        for (var i = 0; i < friends.size(); i++) {
            var friend = friends[i];
            var item = {
                "id" => friend.id,
                "name" => friend.name,
                "room" => friend.room,
                "number" => friend.number,
                "paused" => friend.isPaused,
                "color" => friend.color
            } as Dictionary<String, String or Number or Boolean>;
            if (friend.id.equals(CODE_ID)) {
                Application.Storage.setValue(CODE_FRIEND, item as Dictionary<Application.PropertyKeyType, Application.PropertyValueType>);
            } else {
                item.put("root", Keys.toHex(friend.root));
                item.put("serverRoot", Keys.toHex(friend.serverRoot));
                list.add(item);
            }
        }
        Application.Storage.setValue(LIST, list as Array<Application.PropertyValueType>);
    }

    //! Null: removed since
    function findStats(friends as Array<Friend>, statsId as String) as Friend? {
        for (var i = 0; i < friends.size(); i++) {
            if (friends[i].statsId().equals(statsId)) {
                return friends[i];
            }
        }
        return null;
    }

    function isFull() as Boolean {
        return load().size() >= MAX;
    }

    //! Save a new friend for good and view that heart
    function add(secret as ByteArray, number as Number) as Void {
        var friends = load();
        var friend = fromSecret(Keys.toHex(Keys.derive(secret, 0x12).slice(0, 4)), secret);
        friend.number = number;
        friends.add(friend);
        giveColors(friends);
        save(friends);
        view(friend.id);
    }

    //! Forget a friend and the keys. Neither watch can read anything of the other after that.
    function remove(id as String) as Void {
        var friends = load();
        var kept = [] as Array<Friend>;
        for (var i = 0; i < friends.size(); i++) {
            if (!friends[i].id.equals(id)) {
                kept.add(friends[i]);
            }
        }
        save(kept);
        Application.Storage.deleteValue(tapKey(id));
        Application.Storage.deleteValue(Closed.stateKey(id));
    }

    //! Save the name, number and pause of one friend
    function update(changed as Friend) as Void {
        var friends = load();
        for (var i = 0; i < friends.size(); i++) {
            if (friends[i].id.equals(changed.id)) {
                friends[i] = changed;
            }
        }
        save(friends);
    }

    function view(id as String) as Void {
        Application.Storage.setValue(VIEWED, id);
    }

    //! Id of the friend whose heart I see. "" before the first choice.
    function getViewed() as String {
        var id = Application.Storage.getValue(VIEWED);
        return id instanceof String ? id : "";
    }

    //! Each friend counts my taps separately, or they could see that there are others
    function tapKey(id as String) as String {
        return "tap-" + id;
    }

    //! Where my watch transmits: a random number made on first start
    function myNumber() as Number {
        var stored = Application.Storage.getValue(NUMBER);
        if (stored instanceof Number) {
            return stored;
        }
        var number = Envelope.numberAt(Cryptography.randomBytes(2), 0, 2);
        number = number == 0 ? 1 : number; // 0 means "any"
        Application.Storage.setValue(NUMBER, number);
        return number;
    }
}
