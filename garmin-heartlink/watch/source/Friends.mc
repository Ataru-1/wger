import Toybox.Application;
import Toybox.Lang;

class Friend {
    var id as String;
    var name as String;
    var root as ByteArray; // radio key
    var room as String;    // name of our room on the server, the only one of these it gets
    var serverRoot as ByteArray; // key for messages through the server

    function initialize(friendId as String, friendName as String, radioRoot as ByteArray, serverRoom as String, serverKey as ByteArray) {
        id = friendId;
        name = friendName;
        root = radioRoot;
        room = serverRoom;
        serverRoot = serverKey;
    }
}

//! The friend list. Kept in the app's storage on the watch, which other apps cannot read.
module Friends {
    const MAX = 8;
    const LIST = "friends";
    const ACTIVE = "activeFriend";
    //! The friend from the long shared code in the settings, if there is one. Not in the list.
    const CODE_ID = "code";

    function load() as Array<Friend> {
        var result = [] as Array<Friend>;
        var stored = Application.Storage.getValue(LIST);
        if (stored instanceof Array) {
            for (var i = 0; i < stored.size(); i++) {
                var item = stored[i] as Dictionary<String, String>;
                result.add(new Friend(item["id"] as String, item["name"] as String,
                    Keys.fromHex(item["root"] as String), item["room"] as String,
                    Keys.fromHex(item["serverRoot"] as String)));
            }
        }
        var code = PhoneSettings.read("pairCode");
        if (PhoneSettings.isCodeValid(code)) {
            result.add(fromSecret(CODE_ID, Keys.fromCode(code)));
        }
        return result;
    }

    function fromSecret(id as String, secret as ByteArray) as Friend {
        return new Friend(id, "", Keys.radioRoot(secret), Keys.serverRoom(secret), Keys.serverRoot(secret));
    }

    function save(friends as Array<Friend>) as Void {
        var list = [] as Array<Dictionary<String, String>>;
        for (var i = 0; i < friends.size(); i++) {
            var friend = friends[i];
            if (!friend.id.equals(CODE_ID)) {
                list.add({
                    "id" => friend.id,
                    "name" => friend.name,
                    "root" => Keys.toHex(friend.root),
                    "room" => friend.room,
                    "serverRoot" => Keys.toHex(friend.serverRoot)
                } as Dictionary<String, String>);
            }
        }
        Application.Storage.setValue(LIST, list as Array<Application.PropertyValueType>);
    }

    function isFull() as Boolean {
        return load().size() >= MAX;
    }

    //! Save a new friend for good and make it the active one
    function add(secret as ByteArray) as Void {
        var friends = load();
        var friend = fromSecret(Keys.toHex(Keys.derive(secret, 0x12).slice(0, 4)), secret);
        friends.add(friend);
        save(friends);
        activate(friend.id);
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
    }

    function rename(id as String, name as String) as Void {
        var friends = load();
        for (var i = 0; i < friends.size(); i++) {
            if (friends[i].id.equals(id)) {
                friends[i].name = name;
            }
        }
        save(friends);
    }

    function activate(id as String) as Void {
        Application.Storage.setValue(ACTIVE, id);
    }

    //! The one friend we share with now. Null after that friend was removed: the user has to pick
    //! the next one, nobody gets a heart rate by accident.
    function getActive() as Friend? {
        var friends = load();
        var id = Application.Storage.getValue(ACTIVE);
        if (!(id instanceof String)) {
            return friends.size() > 0 ? friends[0] : null;
        }
        for (var i = 0; i < friends.size(); i++) {
            if (friends[i].id.equals(id)) {
                return friends[i];
            }
        }
        return null;
    }
}
