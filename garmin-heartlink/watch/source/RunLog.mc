import Toybox.Application;
import Toybox.Lang;

//! A friend who ran with me. 0 = not known.
class LogFriend {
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
class LogRun {
    var day as Number;
    var seconds as Number; // without pauses
    var meters as Number;
    var rate as Number;
    var friends as Array<LogFriend> = [] as Array<LogFriend>;

    function initialize(date as Number, time as Number, distance as Number, averageRate as Number) {
        day = date;
        seconds = time;
        meters = distance;
        rate = averageRate;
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
        }
        for (var i = 0; i < links.size(); i++) {
            var friendRate = links[i].getRate();
            var pace = links[i].getPace();
            // A pace means that the friend's run mode is on. Sitting with the app open does not count.
            if (friendRate != null && pace != null) {
                var company = find(links[i].friend.logId());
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

    function finish(timerMs as Number, meters as Float?) as LogRun {
        var seconds = timerMs / 1000;
        var run = new LogRun(HeartLog.today(), seconds, meters == null ? 0 : (meters + 0.5).toNumber(), mean(_rates, _count));
        for (var i = 0; i < _company.size(); i++) {
            var company = _company[i];
            if (RunLog.isTogether(company.ms / 1000, seconds)) {
                run.friends.add(new LogFriend(company.id, mean(company.rates, company.count),
                    (company.count / company.speeds + 0.5).toNumber()));
            }
        }
        return run;
    }

    //! Rounded, 0 without values
    private function mean(sum as Number, count as Number) as Number {
        return count == 0 ? 0 : (2 * sum + count) / (2 * count);
    }
}

//! The last saved runs. They stay on this watch and are sent to nobody.
module RunLog {
    const KEY = "runLog";
    const MAX = 20;

    //! At least 5 minutes, or half of a shorter run, but not less than one minute
    function isTogether(seconds as Number, runSeconds as Number) as Boolean {
        return seconds >= 60 && (seconds >= 300 || 2 * seconds >= runSeconds);
    }

    //! Seconds for a kilometer. Null below 100 meters, and slower than 20 minutes for a kilometer.
    function averagePace(seconds as Float, meters as Float) as Float? {
        if (meters < 100) {
            return null;
        }
        var pace = seconds * 1000 / meters;
        return pace > 0 && pace <= 1200 ? pace : null;
    }

    //! Oldest first. Whatever cannot be read is left out.
    function load() as Array<LogRun> {
        var stored = Application.Storage.getValue(KEY);
        var runs = [] as Array<LogRun>;
        if (!(stored instanceof Array)) {
            return runs;
        }
        var list = stored as Array;
        for (var i = 0; i < list.size(); i++) {
            var item = list[i] as Object?;
            if (!(item instanceof Array)) {
                continue;
            }
            var fields = item as Array;
            if (fields.size() < 5) {
                continue;
            }
            var run = new LogRun(number(fields[0]), number(fields[1]), number(fields[2]), number(fields[3]));
            var friends = fields[4] as Object?;
            if (friends instanceof Array) {
                var values = friends as Array;
                for (var j = 0; j + 2 < values.size(); j += 3) {
                    var id = values[j] as Object?;
                    run.friends.add(new LogFriend(id instanceof String ? id as String : "", number(values[j + 1]), number(values[j + 2])));
                }
            }
            runs.add(run);
        }
        return runs;
    }

    function number(value as Object?) as Number {
        if (value instanceof Number) {
            return value > 0 ? value : 0;
        }
        return 0;
    }

    function add(run as LogRun) as Void {
        var runs = load();
        runs.add(run);
        save(runs.size() > MAX ? runs.slice(runs.size() - MAX, null) as Array<LogRun> : runs);
    }

    function save(runs as Array<LogRun>) as Void {
        var list = [] as Array<Application.PropertyValueType>;
        for (var i = 0; i < runs.size(); i++) {
            var run = runs[i];
            var friends = [] as Array<Application.PropertyValueType>;
            for (var j = 0; j < run.friends.size(); j++) {
                friends.add(run.friends[j].id);
                friends.add(run.friends[j].rate);
                friends.add(run.friends[j].pace);
            }
            list.add([run.day, run.seconds, run.meters, run.rate, friends] as Array<Application.PropertyValueType>);
        }
        Application.Storage.setValue(KEY, list as Array<Application.PropertyValueType>);
    }

    //! Runs with a removed friend stay, but do not say any more with whom
    function forgetStrangers() as Void {
        var known = Friends.load();
        var runs = load();
        var isChanged = false;
        for (var i = 0; i < runs.size(); i++) {
            var friends = runs[i].friends;
            for (var j = 0; j < friends.size(); j++) {
                if (friends[j].id.length() > 0 && find(known, friends[j].id) == null) {
                    friends[j] = new LogFriend("", 0, 0);
                    isChanged = true;
                }
            }
        }
        if (isChanged) {
            save(runs);
        }
    }

    //! Null: removed since
    function find(friends as Array<Friend>, logId as String) as Friend? {
        for (var i = 0; i < friends.size(); i++) {
            if (friends[i].logId().equals(logId)) {
                return friends[i];
            }
        }
        return null;
    }
}
