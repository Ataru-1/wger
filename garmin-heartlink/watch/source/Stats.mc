import Toybox.Application;
import Toybox.Lang;

//! Reading what an older version or a fault may have left: a missing or strange number is 0
module Stored {
    function read(key as String) as Array {
        var value = Application.Storage.getValue(key);
        return value instanceof Array ? value as Array : [] as Array;
    }

    function number(list as Array, index as Number) as Number {
        var value = index < list.size() ? list[index] as Object? : null;
        if (value instanceof Number) {
            return value > 0 ? value : 0;
        }
        return 0;
    }

    function text(list as Array, index as Number) as String {
        var value = index < list.size() ? list[index] as Object? : null;
        if (value instanceof String) {
            return value;
        }
        return "";
    }

    function part(list as Array, index as Number) as Array {
        var value = index < list.size() ? list[index] as Object? : null;
        return value instanceof Array ? value as Array : [] as Array;
    }

    //! Rounded, 0 without values
    function mean(sum as Number, count as Number) as Number {
        return count == 0 ? 0 : (2 * sum + count) / (2 * count);
    }
}

//! All of this stays on the watch and is sent to nobody. The numbers behind MY STATS.
module Stats {
    function reset() as Void {
        Application.Storage.deleteValue(RunStats.KEY);
        Application.Storage.deleteValue(TapStats.KEY);
        Application.Storage.deleteValue(BreathStats.KEY);
        Application.Storage.deleteValue(AlertStats.KEY);
    }

    //! A removed friend: the totals stay, what belongs to that friend goes
    function forgetStrangers() as Void {
        var friends = Friends.load();
        var ids = [] as Array<String>;
        for (var i = 0; i < friends.size(); i++) {
            ids.add(friends[i].statsId());
        }
        RunStats.keepOnly(ids);
        TapStats.keepOnly(ids);
    }
}

//! A friend who ran with me. 0 = not known.
class RunFriend {
    var id as String; // "" = removed since
    var rate as Number;
    var pace as Number; // seconds for a kilometer

    function initialize(friendId as String, averageRate as Number, averagePace as Number) {
        id = friendId;
        rate = averageRate;
        pace = averagePace;
    }
}

//! One saved run. 0 = not known.
class RunResult {
    var day as Number;
    var seconds as Number; // without pauses
    var meters as Number;
    var rate as Number;
    var highest as Number;
    var friends as Array<RunFriend> = [] as Array<RunFriend>;

    function initialize(date as Number, time as Number, distance as Number, averageRate as Number, highestRate as Number) {
        day = date;
        seconds = time;
        meters = distance;
        rate = averageRate;
        highest = highestRate;
    }

    //! Seconds for a kilometer, or null
    function getPace() as Float? {
        return averagePace(seconds.toFloat(), meters.toFloat());
    }

    //! Null below 100 meters, and slower than 20 minutes for a kilometer
    static function averagePace(time as Float, distance as Float) as Float? {
        if (distance < 100) {
            return null;
        }
        var pace = time * 1000 / distance;
        return pace > 0 && pace <= 1200 ? pace : null;
    }
}

//! What is collected about one friend while I run
class RunCompany {
    var id as String;
    var ms as Number = 0;
    var count as Number = 0;
    var rates as Number = 0;
    var speeds as Float = 0.0; // kilometers per second, added up: the mean of a pace needs the speed

    function initialize(friendId as String) {
        id = friendId;
    }
}

//! Collects my pulse and the friends' pulse and pace, once a second. Only values that were really
//! measured or received, and nothing while the run is paused.
class RunRecord {
    private const STEP_MS = 2000; // a longer gap counts only as much

    private var _count as Number = 0;
    private var _rates as Number = 0;
    private var _highest as Number = 0;
    private var _lastAt as Number? = null;
    private var _company as Array<RunCompany> = [] as Array<RunCompany>;

    function initialize() {
    }

    function pause() as Void {
        _lastAt = null;
    }

    function tick(now as Number, rate as Number?, links as Array<FriendLink>) as Void {
        var lastAt = _lastAt;
        var step = lastAt == null ? 0 : now - lastAt;
        step = step > STEP_MS ? STEP_MS : step;
        _lastAt = now;
        if (rate != null) {
            _count++;
            _rates += rate;
            _highest = rate > _highest ? rate : _highest;
        }
        for (var i = 0; i < links.size(); i++) {
            var friendRate = links[i].getRate();
            var pace = links[i].getPace();
            // A pace means that the friend's run mode is on. Sitting with the app open does not count.
            if (friendRate != null && pace != null) {
                var company = find(links[i].friend.statsId());
                company.ms += step;
                company.count++;
                company.rates += friendRate;
                company.speeds += 1.0 / pace;
            }
        }
    }

    private function find(id as String) as RunCompany {
        for (var i = 0; i < _company.size(); i++) {
            if (_company[i].id.equals(id)) {
                return _company[i];
            }
        }
        var added = new RunCompany(id);
        _company.add(added);
        return added;
    }

    //! At least 5 minutes, or half of a shorter run, but not less than one minute
    static function isTogether(seconds as Number, runSeconds as Number) as Boolean {
        return seconds >= 60 && (seconds >= 300 || 2 * seconds >= runSeconds);
    }

    function finish(timerMs as Number, meters as Float?) as RunResult {
        var seconds = timerMs / 1000;
        var result = new RunResult(HeartLog.today(), seconds, meters == null ? 0 : (meters + 0.5).toNumber(),
            Stored.mean(_rates, _count), _highest);
        for (var i = 0; i < _company.size(); i++) {
            var company = _company[i];
            if (isTogether(company.ms / 1000, seconds)) {
                result.friends.add(new RunFriend(company.id, Stored.mean(company.rates, company.count),
                    (company.count / company.speeds + 0.5).toNumber()));
            }
        }
        return result;
    }
}

//! Totals of all runs, and the last ones. One write for each saved run.
class RunStats {
    static const KEY = "runStats";
    static const MAX = 20;
    static const BEST_FROM = 1000; // meters: a sprint is no best pace

    var count as Number = 0;
    var together as Number = 0;
    var meters as Number = 0;
    var seconds as Number = 0;
    var best as Number = 0; // seconds for a kilometer, 0 = none
    var runs as Array<RunResult> = [] as Array<RunResult>; // oldest first

    function initialize() {
        var stored = Stored.read(KEY);
        count = Stored.number(stored, 0);
        together = Stored.number(stored, 1);
        meters = Stored.number(stored, 2);
        seconds = Stored.number(stored, 3);
        best = Stored.number(stored, 4);
        var list = Stored.part(stored, 5);
        for (var i = 0; i < list.size(); i++) {
            var item = Stored.part(list, i);
            if (item.size() < 3) {
                continue;
            }
            var run = new RunResult(Stored.number(item, 0), Stored.number(item, 1), Stored.number(item, 2),
                Stored.number(item, 3), Stored.number(item, 4));
            var friends = Stored.part(item, 5);
            for (var j = 0; j + 2 < friends.size(); j += 3) {
                run.friends.add(new RunFriend(Stored.text(friends, j), Stored.number(friends, j + 1), Stored.number(friends, j + 2)));
            }
            runs.add(run);
        }
    }

    function add(run as RunResult) as Void {
        count++;
        meters += run.meters;
        seconds += run.seconds;
        if (run.friends.size() > 0) {
            together++;
        }
        var pace = run.getPace();
        if (pace != null && run.meters >= BEST_FROM) {
            var rounded = (pace + 0.5).toNumber();
            best = best == 0 || rounded < best ? rounded : best;
        }
        runs.add(run);
        if (runs.size() > MAX) {
            runs = runs.slice(runs.size() - MAX, null) as Array<RunResult>;
        }
        save();
    }

    function save() as Void {
        var list = [] as Array<Application.PropertyValueType>;
        for (var i = 0; i < runs.size(); i++) {
            var run = runs[i];
            var friends = [] as Array<Application.PropertyValueType>;
            for (var j = 0; j < run.friends.size(); j++) {
                friends.add(run.friends[j].id);
                friends.add(run.friends[j].rate);
                friends.add(run.friends[j].pace);
            }
            list.add([run.day, run.seconds, run.meters, run.rate, run.highest, friends] as Array<Application.PropertyValueType>);
        }
        Application.Storage.setValue(KEY, [count, together, meters, seconds, best, list] as Array<Application.PropertyValueType>);
    }

    //! Runs with somebody else stay runs together, but do not say any more with whom
    static function keepOnly(ids as Array<String>) as Void {
        var stats = new RunStats();
        var isChanged = false;
        for (var i = 0; i < stats.runs.size(); i++) {
            var friends = stats.runs[i].friends;
            for (var j = 0; j < friends.size(); j++) {
                if (friends[j].id.length() > 0 && ids.indexOf(friends[j].id) < 0) {
                    friends[j] = new RunFriend("", 0, 0);
                    isChanged = true;
                }
            }
        }
        if (isChanged) {
            stats.save();
        }
    }
}

//! Heart pulses sent and received: of one friend, or of all
class TapCount {
    var id as String; // "" = all, also those of removed friends
    var counts as Array<Number>; // in the order of TapStats.SENT and so on

    function initialize(friendId as String, values as Array<Number>) {
        id = friendId;
        counts = values;
    }
}

module TapStats {
    const KEY = "tapStats";
    const SENT = 0;
    const DELIVERED = 1; // the friend's watch has said so
    const RECEIVED = 2;

    //! The first one is the total
    function load() as Array<TapCount> {
        var stored = Stored.read(KEY);
        var result = [] as Array<TapCount>;
        for (var i = 0; i < stored.size(); i++) {
            var item = Stored.part(stored, i);
            result.add(new TapCount(Stored.text(item, 0),
                [Stored.number(item, 1), Stored.number(item, 2), Stored.number(item, 3)] as Array<Number>));
        }
        if (result.size() == 0) {
            result.add(new TapCount("", [0, 0, 0] as Array<Number>));
        }
        return result;
    }

    function save(list as Array<TapCount>) as Void {
        var items = [] as Array<Application.PropertyValueType>;
        for (var i = 0; i < list.size(); i++) {
            var counts = list[i].counts;
            items.add([list[i].id, counts[SENT], counts[DELIVERED], counts[RECEIVED]] as Array<Application.PropertyValueType>);
        }
        Application.Storage.setValue(KEY, items);
    }

    function find(list as Array<TapCount>, id as String) as TapCount? {
        for (var i = 1; i < list.size(); i++) {
            if (list[i].id.equals(id)) {
                return list[i];
            }
        }
        return null;
    }

    function add(id as String, what as Number) as Void {
        var list = load();
        var friend = find(list, id);
        if (friend == null) {
            friend = new TapCount(id, [0, 0, 0] as Array<Number>);
            list.add(friend);
        }
        list[0].counts[what] += 1;
        friend.counts[what] += 1;
        save(list);
    }

    function keepOnly(ids as Array<String>) as Void {
        var list = load();
        var kept = [list[0]] as Array<TapCount>;
        for (var i = 1; i < list.size(); i++) {
            if (ids.indexOf(list[i].id) >= 0) {
                kept.add(list[i]);
            }
        }
        if (kept.size() < list.size()) {
            save(kept);
        }
    }
}

//! One time of slow breathing: how long, and my pulse at both ends of it
class BreathSession {
    static const LEAST_MS = 60000; // a shorter one does not count
    private const WINDOW = 15;     // seconds at the start and at the end
    private const LEAST_VALUES = 5; // in each of the two

    var ms as Number = 0;
    private var _lastAt as Number? = null;
    private var _first as Array<Number> = [] as Array<Number>; // 0 = no reading in that second
    private var _latest as Array<Number> = [] as Array<Number>;

    function initialize() {
    }

    //! Something else is on the screen
    function pause() as Void {
        _lastAt = null;
    }

    function tick(now as Number, rate as Number?) as Void {
        var lastAt = _lastAt;
        var step = lastAt == null ? 0 : now - lastAt;
        ms += step > 2000 ? 2000 : step;
        _lastAt = now;
        var value = rate == null ? 0 : rate;
        if (_first.size() < WINDOW) {
            _first.add(value);
        }
        _latest.add(value);
        if (_latest.size() > WINDOW) {
            _latest = _latest.slice(1, null) as Array<Number>;
        }
    }

    function getStart() as Number {
        return mean(_first);
    }

    function getEnd() as Number {
        return mean(_latest);
    }

    private function mean(values as Array<Number>) as Number {
        var sum = 0;
        var count = 0;
        for (var i = 0; i < values.size(); i++) {
            if (values[i] > 0) {
                sum += values[i];
                count++;
            }
        }
        return count < LEAST_VALUES ? 0 : Stored.mean(sum, count);
    }
}

class BreathStats {
    static const KEY = "breathStats";

    var sessions as Number;
    var seconds as Number;
    var measured as Number; // sessions with a pulse at both ends
    var starts as Number;   // sums of these
    var ends as Number;

    function initialize() {
        var stored = Stored.read(KEY);
        sessions = Stored.number(stored, 0);
        seconds = Stored.number(stored, 1);
        measured = Stored.number(stored, 2);
        starts = Stored.number(stored, 3);
        ends = Stored.number(stored, 4);
    }

    function add(session as BreathSession) as Void {
        if (session.ms < BreathSession.LEAST_MS) {
            return;
        }
        sessions++;
        seconds += session.ms / 1000;
        var start = session.getStart();
        var end = session.getEnd();
        if (start > 0 && end > 0) {
            measured++;
            starts += start;
            ends += end;
        }
        Application.Storage.setValue(KEY, [sessions, seconds, measured, starts, ends] as Array<Application.PropertyValueType>);
    }
}

//! How many warnings there were on each of the last 30 days
module AlertStats {
    const KEY = "alertStats";
    const DAYS = 30;
    const SLOW_DOWN = 1;
    const HIGH_PULSE = 2;

    //! Day, slow down, high pulse, and again. Oldest first.
    function load() as Array<Number> {
        var stored = Stored.read(KEY);
        var first = HeartLog.today() - DAYS;
        var result = [] as Array<Number>;
        for (var i = 0; i + 2 < stored.size(); i += 3) {
            if (Stored.number(stored, i) > first) {
                for (var j = 0; j < 3; j++) {
                    result.add(Stored.number(stored, i + j));
                }
            }
        }
        return result;
    }

    function add(kind as Number) as Void {
        if (kind != Alert.SLOW_DOWN && kind != Alert.EASE_OFF && kind != Alert.REST) {
            return; // HELP belongs to a warning that was counted before
        }
        var list = load();
        var today = HeartLog.today();
        if (list.size() == 0 || list[list.size() - 3] != today) {
            list.add(today);
            list.add(0);
            list.add(0);
        }
        list[list.size() - 3 + (kind == Alert.SLOW_DOWN ? SLOW_DOWN : HIGH_PULSE)] += 1;
        if (list.size() > 3 * DAYS) {
            list = list.slice(3, null) as Array<Number>;
        }
        Application.Storage.setValue(KEY, list as Array<Application.PropertyValueType>);
    }

    //! what: SLOW_DOWN or HIGH_PULSE, in the last days including today
    function count(list as Array<Number>, what as Number, days as Number) as Number {
        var first = HeartLog.today() - days;
        var sum = 0;
        for (var i = 0; i < list.size(); i += 3) {
            sum += list[i] > first ? list[i + what] : 0;
        }
        return sum;
    }
}
