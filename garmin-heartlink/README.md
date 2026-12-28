# Heart Link for Garmin Venu 4

A big pixel heart that beats with your pulse, on your watch and on your friend's.

![Main screens](preview-main.png)

- The heart beats and the watch vibrates "lub-dub" in time with your pulse.
- Tap the heart and your friend's watch plays your heartbeat for 12 seconds.
- **Watch to watch by radio, without phone or internet**, when you are near each other. For long
  distance you can add a small server.
- Run together and see both heart rates. The run is saved to Garmin Connect as a normal activity.
- See how your resting pulse changes over the weeks, get told when your pulse is too high, and
  breathe slowly with the heart.

**Status: this app has not been compiled or tried on a real watch yet.** The first build may need
small fixes. The biggest open question is the direct radio link: Garmin documents everything it
needs, but nobody has confirmed it between two Venu 4. If it does not work, use the phone instead,
[see below](#far-apart-add-a-server).

(The pictures are drawn by the app's own code on a simulated watch. Garmin's own font and the place
of the menu rows will differ a little.)

## Setup

### 1. Build the app (once, on a computer)

1. Install [Visual Studio Code](https://code.visualstudio.com) and its extension **Monkey C** (by Garmin).
2. Install Garmin's [Connect IQ SDK Manager](https://developer.garmin.com/connect-iq/sdk/). In it,
   download the newest SDK and the devices **Venu 4 41mm** and **Venu 4 45mm**.
3. In VS Code open the folder `watch`. Press Ctrl+Shift+P (Mac: Cmd+Shift+P) and run
   **Monkey C: Generate a Developer Key**. Keep that file private, outside this folder.
4. Run **Monkey C: Build for Device** and choose the watch size. You get a `.prg` file. Both of you
   can use the same file if your watches have the same size.

### 2. Copy it to both watches

Connect the watch by USB and copy the `.prg` file into the folder `GARMIN/Apps`. On a Mac you need
a file transfer app for this, such as OpenMTP. Unplug and open **Heart Link** from the list of apps.

### 3. Add your friend (once)

![Adding a friend](preview-friends.png)

Sit next to each other with the app open on both watches.

1. Tap the heart on both. One picks **SHOW CODE**, the other **ENTER CODE**.
2. After some seconds a 6 digit code appears. Type it on the other watch.
3. The other watch says **CODE IS RIGHT**. Only then tap **YES** on the first one.

Your friend is now saved for good. The code is used once and is worth nothing afterwards. To appear
with your name, swipe left and choose **MY NAME**.

## Controls

| Do this | What happens |
|---|---|
| Tap the heart | Send your pulse. "FRIEND FELT IT" means it played there. |
| Swipe left, or press and hold | Menu: what you feel, friends, my heart, breathe, alerts, my name |
| Start button | Start a run. Press again to pause, then go on, save or delete. |
| Back button or swipe right | Leave the app (not during a run) |

![Menus](preview-menus.png)

You are the red heart. Your friend is the blue one with the checkered edge. A green, still heart
with "--" means there is no current pulse. The app never makes one up. In a run the vibration is off
until you choose a pulse to feel, but a pulse your friend sends is always felt.

The small sign at the top shows the way to your friend: radio waves = direct, phone = over the
internet, cross = no connection. The app chooses by itself.

| Message | Meaning |
|---|---|
| ADD A FRIEND, PICK A FRIEND | Tap the heart to do that |
| FRIEND IS AWAY | Not heard yet. Is the app open there? Give it up to a minute. |
| FRIEND LOST | Nothing heard for 15 seconds |
| NO RADIO | The watch gives the app no radio channel. The app keeps trying. |
| NO PHONE, NO CONNECTION | Only with a server: open Garmin Connect on the phone, check the address |
| CODE IN USE | Two other watches are using this friendship. After reinstalling, wait a minute. |

## Friends

- You can save several friends, but you share with **one at a time**, the one with the check mark.
- **REMOVE** deletes the key from your watch. From then on neither watch can read anything new from
  the other. Ask your friend to remove you too, so that their watch stops trying.
- Both of you need the app open, always. Garmin does not let it run in the background.
- **Range:** not measured. Expect a few meters to a few tens of meters. Bodies block this radio, so
  on a run side by side is fine and far ahead is not.

## My heart, alerts and breathing

![Heart screens](preview-health.png)

**MY HEART** shows Garmin's resting pulse for today and on average, six weeks as a chart, and
whether the last two weeks differ from the four before. It needs about three weeks of days on which
you opened the app, because Garmin gives apps no long history. Missing days stay empty. Tap for the
second page. A lower resting pulse often goes along with better fitness, but lower is not always
better, and sleep, stress or a cold change it too.

**High pulse.** If your pulse stays above your limit for about 25 seconds, the watch buzzes three
times, long:

- In a run: "SLOW DOWN", and "GOOD PACE!" when you are back below. The limit is the top of zone 4 of
  your own Garmin running zones, or 165 if the watch has none.
- Otherwise above 120: it suggests to sit down, and a tap starts slow breathing, 6 breaths a minute.

Change or switch off both under **ALERTS**. A wrist sensor sometimes counts your steps instead of
your pulse in a run. If the number looks wrong, tighten the strap or use a chest strap.

If your pulse is still high after 5 minutes of rest, the watch says:

> Your pulse is still high. Stop and rest. If you feel unwell, get medical help. Chest pain,
> fainting or trouble breathing? Call emergency services now.

**Sitting too long.** With the app open it reminds you to move, at most once an hour, and not at
night or in Do Not Disturb. Under **ALERTS > SIT TOO LONG** you can choose **ALWAYS** to be reminded
with the app closed too (not tested), or **OFF**. Garmin's own Move Alert does the same job.

**This is not a medical device.** It knows a number and a limit, nothing more. It does not know if
you are healthy, and no alert does not mean that all is well. The pulse alerts work only while the
app is open. For the rest of the day switch on Garmin's own **Abnormal Heart Rate Alerts** in the
watch settings.

## Far apart: add a server

You need this only to reach each other over a distance, or if the direct radio does not work.
Then each watch needs its phone nearby, with internet and Garmin Connect. Expect a delay of some
seconds, more on an iPhone with Garmin Connect in the background.

1. Put this folder in a GitHub repository of yours.
2. For example on [Render](https://render.com) (check their current free plan) choose
   **New > Web Service** and pick that repository. Root directory: `garmin-heartlink/server`.
   Language: Python 3. Build command: `true`. Start command: `python server.py`. Instances: 1.
3. Open the address you get, like `https://my-heart.onrender.com`. It should say "Heart Link relay
   is running".
4. Write that address between the tags of `serverUrl` in `watch/resources/settings/properties.xml`,
   build again and copy the app to both watches. Your friends stay saved.

The app then uses the direct link when you are near and the server otherwise. Free servers fall
asleep when unused, so the first connection can take a minute.

**If the watches cannot pair by radio**, also copy the long pair code from the server's page into
`pairCode` in the same file, the same code for both watches. Treat it like a password: send it
privately, and do not upload the file afterwards.

## Good to know

- You do not feel your friend's heart live, beat for beat. The watch gets the heart rate and plays
  beats at that speed. A tap over the server also brings the last few real beats.
- Your own heartbeat may run a little behind the real one, and the vibration can disturb the sensor.
- If you feel nothing, check that vibration is on and Do Not Disturb is off on the watch.
- Vibrating all the time, the radio and GPS use more battery.

## Privacy and security

- Your resting pulse, trend, limits and alerts never leave the watch. Your location is never sent.
- **By radio** go your pulse, taps and name, encrypted. Each friend has an own key, made while
  pairing (ECDH), and the 6 digit code makes sure that no device sits in between: it would have one
  try with a chance of 1 in a million. Somebody who listens to the pairing cannot read anything.
- Packets are encrypted with AES-128 and carry a counter, so old ones cannot be played again. The
  check tag is only 24 bits, because a packet has 8 bytes: a forged packet has a chance of 1 in
  16 million. That would take weeks of sending nonstop next to you, for one wrong number.
- Others nearby can see *that* your watch is sending and recognize it again, and they can jam the
  radio. Whoever gets hold of your unlocked watch can use it. The design is home-made and nobody
  has reviewed it, so do not use it for secrets.
- **By server** go your current pulse, name, a random watch id and a room code. The server can read
  these. It keeps only the newest values, in memory, for under a minute, and logs nothing. It never
  gets the radio key. Your web host may keep its own connection logs.

## For developers

```bash
cd server && python3 -m unittest -v test_server   # server
cd test && npm install && npm test                # the watch code on two simulated watches, ~2 min
cd test && python3 -m unittest -v test_model      # second model of the rules (needs cryptography)
python3 tools/preview.py                          # pictures and icons (needs Pillow, npm install)
monkeyc -f watch/monkey.jungle -d venu445mm -o watch/bin/heartlink.prg -y /path/to/key.der -w -l 2
```

`test/translate.js` turns the Monkey C source into JavaScript, `test/watch.js` plays the watch: radio
with lost packets, phone, storage, sensors, screen. This tests the real logic of the app, but against
a reading of Garmin's documentation. It is no replacement for Garmin's compiler, simulator and a watch.
