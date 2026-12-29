import Toybox.Attention;
import Toybox.Lang;

//! The vibrations besides the heartbeat. They differ in length and count, not only in strength.
module Buzz {
    //! The user's choice for everything the app vibrates, except warnings about a high pulse
    var isOn as Boolean = true;

    function load() as Void {
        isOn = Settings.getNumber(Settings.BUZZING, 1) != Settings.OFF;
    }

    //! Each step is strength (0 to 100) and length in ms
    function play(steps as Array<Array<Number>>) as Void {
        if (isOn) {
            playAlways(steps);
        }
    }

    function playAlways(steps as Array<Array<Number>>) as Void {
        if (!(Attention has :vibrate)) {
            return;
        }
        var profiles = [] as Array<Attention.VibeProfile>;
        for (var i = 0; i < steps.size(); i++) {
            profiles.add(new Attention.VibeProfile(steps[i][0], steps[i][1]));
        }
        Attention.vibrate(profiles);
    }

    //! Silence in place of what is still playing
    function stop() as Void {
        playAlways([[0, 50]] as Array<Array<Number>>);
    }

    //! Three long buzzes, 2.2 s. A health warning, so also with buzzing off. It has its own setting.
    function alert() as Void {
        playAlways([[100, 600], [0, 200], [100, 600], [0, 200], [100, 600]] as Array<Array<Number>>);
    }

    //! "Ta-ta-ta-taa": a friend has sent a pulse, 0.6 s
    function message() as Void {
        play([[70, 60], [0, 70], [70, 60], [0, 70], [70, 60], [0, 70], [100, 210]] as Array<Array<Number>>);
    }

    //! One friendly buzz: good pace, time to move, paired
    function hint() as Void {
        play([[60, 300]] as Array<Array<Number>>);
    }

    function breatheIn() as Void {
        play([[30, 200]] as Array<Array<Number>>);
    }

    function breatheOut() as Void {
        play([[25, 80], [0, 100], [25, 80]] as Array<Array<Number>>);
    }
}
