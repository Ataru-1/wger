import Toybox.Lang;
import Toybox.Sensor;
import Toybox.System;

//! My own heart: the rate once a second, plus beat-to-beat intervals where the watch provides them.
class PulseSensor {
    private const FRESH_MS = 6000;
    private const SEND_BEATS = 12;

    private var _hr as Number? = null;
    private var _hrAt as Number = 0;
    private var _recent as Array<Number> = [] as Array<Number>;
    private var _recentAt as Number = 0;
    private var _new as Array<Number> = [] as Array<Number>;

    function initialize() {
    }

    function start() as Void {
        Sensor.setEnabledSensors([Sensor.SENSOR_HEARTRATE] as Array<Sensor.SensorType>);
        Sensor.enableSensorEvents(method(:onSensor));
        try {
            Sensor.registerSensorDataListener(method(:onSensorData), {
                :period => 1,
                :heartBeatIntervals => { :enabled => true }
            });
        } catch (e) {
            // No beat-to-beat data here: the beats are made from the rate instead
        }
    }

    function stop() as Void {
        Sensor.unregisterSensorDataListener();
        Sensor.enableSensorEvents(null);
        Sensor.setEnabledSensors([] as Array<Sensor.SensorType>);
    }

    function onSensor(info as Sensor.Info) as Void {
        var hr = info.heartRate;
        if (hr != null && hr >= 25 && hr <= 250) {
            _hr = hr;
            _hrAt = System.getTimer();
        }
    }

    function onSensorData(data as Sensor.SensorData) as Void {
        var hrData = data.heartRateData;
        if (hrData == null) {
            return;
        }
        var intervals = hrData.heartBeatIntervals;
        var hr = getRate();
        if (intervals == null || hr == null) {
            return;
        }
        // Wrist sensors miss or double beats now and then: drop intervals far off the rate
        var expected = 60000 / hr;
        for (var i = 0; i < intervals.size(); i++) {
            var ms = intervals[i];
            if (ms > expected * 2 / 3 && ms < expected * 3 / 2 && ms >= 240 && ms <= 2400) {
                _new.add(ms);
                _recent.add(ms);
            }
        }
        if (_recent.size() > SEND_BEATS) {
            _recent = _recent.slice(_recent.size() - SEND_BEATS, null) as Array<Number>;
        }
        _recentAt = System.getTimer();
    }

    //! Beats per minute, or null when the sensor has had no reading for a few seconds
    function getRate() as Number? {
        if (System.getTimer() - _hrAt > FRESH_MS) {
            _hr = null;
            _recent = [] as Array<Number>;
        }
        return _hr;
    }

    //! Intervals measured since the last call
    function takeNew() as Array<Number> {
        var result = _new;
        _new = [] as Array<Number>;
        return result;
    }

    //! The last few intervals, to send along with a tap
    function getRecent() as Array<Number> {
        if (System.getTimer() - _recentAt > FRESH_MS) {
            _recent = [] as Array<Number>;
        }
        return _recent;
    }
}
