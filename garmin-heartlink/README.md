# Heart Link for Garmin Venu 4

A big pixel heart that beats with your pulse, on your watch and on your friend's.

![Main screens](preview-main.png)

- The heart beats and the watch vibrates "lub-dub" in time with your pulse.
- Swipe up to see both hearts side by side, each beating at its own speed.
- Tap the heart and your friend's watch says "SAM SENT YOU A HEART PULSE" and plays your heartbeat
  for 12 seconds. A tap there sends one back.
- All your friends see your pulse while your app is open. You choose whose heart you look at. If you
  like, they also get it about every 5 minutes while the app is closed.
- **Watch to watch by radio, without phone or internet**, when you are near each other. For long
  distance you can add a small server.
- Run together and see both heart rates and both paces. The run is saved to Garmin Connect as a normal activity.
- After a run see your results. **MY STATS** counts your runs, alone and together, your heart pulses,
  breathing and alerts.
- What you send to a friend is encrypted from watch to watch. Nobody in between can read it.
- See how your resting pulse changes over the weeks, get told when your pulse is too high, and
  breathe slowly with the heart.

**Status: the app has been built with Garmin's SDK 9.3.1 and started in Garmin's simulator, but not
tried on a real watch yet.** The run results and MY STATS are newer than that build. The biggest open question is the direct radio link: Garmin documents everything it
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
| Tap a heart | Send your pulse to the friend on the screen. "SAM FELT IT" means it arrived there. |
| Swipe up or down | One big heart, or both hearts. The watch remembers your choice. |
| Tap while a message shows | Send your pulse back to the friend in the message, whoever you are viewing |
| Back while a message shows | Close it. The heartbeat goes on. |
| Swipe left, or press and hold | Menu: start a run, what you feel, friends, my stats, breathe, alerts, sharing, my name |
| **START RUN** in the menu, or the start button (top right) | Start a run. Press the button again to pause and see your average pace, then go on, save or delete. |
| Back button or swipe right | Leave the app (not during a run) |

![Menus](preview-menus.png)

You are always the red heart. Each friend has an own color with a checkered edge: blue, yellow, purple,
orange, cyan, pink, white or gray. The watch picks a free one at random when you add the friend, and
it stays. Only you see these colors, and a friend may have another one on another watch. A green, still
heart with "--" means there is no current pulse. The app never makes one up. In a run the vibration is off
until you choose a pulse to feel, but a pulse a friend sends is always felt.

**When a friend sends a pulse** the watch taps "ta-ta-ta-taa", shows who it was for 6 seconds and
plays the heartbeat. This works on every screen of the app, and afterwards you are back where you
were. In a run it is shorter and your numbers stay visible. Several friends take turns, and only the
newest pulse of each one waits. A high pulse alert goes first. While Garmin's keyboard for your name
is open, the message waits until you are done.

The small sign at the top shows the way to the friend on the screen: radio waves = direct, phone = over the
internet, cross = no connection. The app chooses by itself.

| Message | Meaning |
|---|---|
| ADD A FRIEND | Tap the heart to do that |
| RUN NOT SAVED | The watch refused to save the run, so it is not in your statistics either |
| NOT SHARED | You have paused sharing with this friend, so a tap is not sent either |
| NO PULSE YET | No reading: from your sensor after a tap, else from your friend's |
| FRIEND IS AWAY | Not heard yet. Is the app open there? Give it up to a minute. |
| FRIEND LOST | Nothing heard for 15 seconds |
| SAM 5 MIN AGO | Sam's app is closed. The dark heart and the gray number are from then, not live. |
| WAITING: ABOUT 5 MIN | Your heart pulse waits until Sam's watch looks for it, at most 15 minutes |
| SAM GOT IT | It has arrived on Sam's watch. SAM FELT IT is said only if the app is open there. |
| NO RADIO | The watch gives the app no radio channel. The app keeps trying. |
| NO PHONE, NO CONNECTION | Only with a server: open Garmin Connect on the phone, check the address |
| CODE IN USE | Two other watches are using this friendship. After reinstalling, wait a minute. |

## Friends

- You can save up to 8 friends. **While your app is open, all of them see your pulse**, whoever you
  are viewing yourself. Nobody is told whom you view.
- The list shows everybody's live pulse, or "--" if there is none from the last 15 seconds. The check
  mark is the friend on your screen. Tap a name and **VIEW HEART** to look at somebody else.
- **MY PULSE** in the same menu pauses sharing with that friend, and resumes it. The list then says
  NOT SHARED. Your friend sees "--", just as if your sensor had no reading. You still see theirs.
- **REMOVE** deletes the key from your watch. From then on neither watch can read anything new from
  the other. Ask your friend to remove you too, so that their watch stops trying.
- A **live** pulse needs the app open on both watches, always. See the next part for closed apps.
- **Range:** not measured. Expect a few meters to a few tens of meters. Bodies block this radio, so
  on a run side by side is fine and far ahead is not.
- **More than three friends near you at once:** the watch listens to three at a time. The one you view
  always has a place, the others take turns, so in the list they show "--" now and then, and their
  taps may take up to half a minute. If the watch gives the app fewer channels, all friends take turns.

## Running

Swipe left and choose **START RUN**, or press the start button at the top right. Pace, time and distance
are shown only in a run. To end it press the start button, or choose **PAUSE RUN** in the menu, then
**SAVE RUN**. Your results follow, and a tap closes them.

Time on top, a small pace above each heart, the pulses, and the distance below. If no friend is there,
your own numbers get large.

- The pace is that of the last seconds, in steps of 5 seconds, per kilometer or per mile as set on
  your watch. It says "--" without GPS, when you stand, or slower than 20 minutes per kilometer.
- Your friends see your pace while you run, except those you do not share with. Time, distance and
  route are not sent to them.
- Do not leave the app or take the watch off during a run. Others report that this can end an app
  that is recording. If the watch puts Heart Link aside, it saves a run longer than a minute.
- Whether pulse and radio go on while the screen is dark has to be tried on your watch. Try a short
  run first.

## My stats

![Results and statistics](preview-stats.png)

Swipe left and choose **MY STATS**.

| Entry | What it shows |
|---|---|
| RUNS | Number of runs, runs together, distance, time, best pace, and a bar for each of the last 20 runs (light: together). Tap for the list, and there on a run for its results. |
| MY HEART | Resting pulse and fitness, [see below](#my-heart-alerts-and-breathing) |
| PULSES | Heart pulses sent, delivered and received. Swipe up for each friend: TO is sent, FROM is received. |
| BREATHE | Sessions, minutes, and your average pulse at the start and at the end |
| ALERTS | How often HIGH PULSE and SLOW DOWN appeared in the last 7 and 30 days |
| RESET STATS | Deletes all of this after asking. MY HEART, your friends and runs in Garmin Connect stay. |

How it counts:

- **Runs:** only saved ones, not deleted ones. If the watch ends the app in a run, a run longer than a
  minute is saved and counted. Pauses do not count in any time or average.
- **Together:** a friend's pulse *and* pace reached your watch for at least 5 minutes, or for half of a
  shorter run, but at least for one minute. A pace is only there if your friend has started a run
  too. Sitting with the app open does not count. Several friends can count in one run.
- A friend's averages are from the values that arrived, so they can differ from what your friend's own
  watch says.
- **Best pace:** the fastest average of a whole run of 1 km or more.
- **Delivered:** the friend's watch has confirmed it. A lost confirmation counts as not delivered.
- **Breathing:** from one minute on. Start and end are the averages of the first and last 15 seconds.
  The change is a measurement and says nothing about your health.
- "--" means that nothing was measured. The app never fills in a value.
- Counting begins with this version. Older runs are in Garmin Connect.

**If you remove a friend**, all totals stay, also the number of runs together. The name, the averages
in old runs and the row under PULSES are deleted. Old runs then say FRIEND.

## Sharing while the app is closed

![Sharing while closed](preview-closed.png)

This is off at first. Swipe left, choose **SHARING**, read the screen and tap to switch it on. Your
friend has to do the same for you to see theirs. It needs the [server](#far-apart-add-a-server) and
the phone nearby.

- About every 5 minutes, the shortest time Garmin allows, your watch sends the last pulse it has saved
  and looks for heart pulses from friends. **This is not live**, so friends see it dark, still and with its
  age. After 15 minutes it becomes "--".
- A heart pulse for you comes as a notification, "Sam sent you a heart pulse". You feel the heartbeat
  when you open the app within 15 minutes. Later it is gone.
- While you sleep (by the sleep times in your watch, else from 22 to 8) or use Do Not Disturb, there is no notification.
  The heart pulse waits until its 15 minutes are over. Your pulse is still sent.
- Choose **SHARING** again to switch it off. Then nothing is sent while the app is closed.
- It costs some battery, how much is not measured. With more than four friends it takes two requests.
- Differences of a few minutes between the clocks of your watches do not matter, except that the age is
  wrong by as much.

**Not tried on a real watch.** Others report that notifications of closed apps do not appear on some
Garmin watches. If so, you still feel the heart pulse when you open the app in time.

## My heart, alerts and breathing

![Heart screens](preview-health.png)

**MY STATS > MY HEART** shows Garmin's resting pulse for today and on average, six weeks as a chart, and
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

**If something changes in the `server` folder**, the host must install the new version too. App
and server have to fit together, otherwise the watch shows NO CONNECTION.

**If the watches cannot pair by radio**, both watches need the same long pair code in `pairCode` in
the same file: 16 to 64 letters, digits, - or _. The encryption is only as strong as this code, so
do not think one up yourself. Take a password that your iPhone suggests, and send it to your friend
in an encrypted chat. Never upload the file with the code in it, also not to GitHub.

## Good to know

- You do not feel your friend's heart live, beat for beat. The watch gets the heart rate and plays
  beats at that speed. A tap over the server also brings the last few real beats.
- Your own heartbeat may run a little behind the real one, and the vibration can disturb the sensor.
- If you feel nothing, check that vibration is on and Do Not Disturb is off on the watch.
- Vibrating all the time, the radio and GPS use more battery.
- All of you need the same version of the app. An older one does not understand a newer one.

## Privacy and security

**Only your friends' watches can read what you send**: your pulse, your pace in a run, your name, your
taps and their rhythm. Each friend has an own key and gets an own copy, so friends cannot read each other's either.
The app has no ads, no tracking and no account, and it writes no logs.

**What friends can find out about each other:** the app never tells them how many friends you have,
who they are, whom you view, or that you paused somebody.

- Your watch always sends by the same radio pattern, with random packets in empty places. Over the
  server a friend gets only the own message.
- Two of your friends who compare notes can find out that both know you: your radio number and your
  watch's server number are the same for all. A paused friend can guess, if "--" never ends.
- Your taps for others may make a friend's radio updates a little slower for some seconds. Seeing
  this takes special equipment or a changed app.

**Over the server** goes one small request every 2 to 3 seconds, or every 10 while no friend is
there. It holds 2 or 4 sealed packets, all of the same size, empty places filled with random ones. The
rhythm does not change when there is no pulse, during a run or when you tap. The server, the web host
and the Garmin Connect app on your phone, which passes it on, cannot open the packets. A changed,
swapped or old packet is refused by the watch, also after a restart. The server keeps the last packet
for each friend in memory, for under a minute, and writes nothing down. What it can still see or do:

- A random number for your watch and one for each friendship. They stay the same, so it can recognize
  you, but not by name.
- Which watches are friends of yours, because one request carries all of them, when they are active,
  and from which internet addresses. It sees only roughly how many friends you have (1 or 2, 3 or 4,
  5 to 8), but a place that never gets an answer is either empty or a friend who is never there.
- That all your friends are near you: then a request comes only every 20 seconds.
- When you start or stop using the app.
- Hold packets back or drop them. Your friend then sees "--". By lying about the time it could show
  a pulse as current that is up to one minute old, but not an older or a made up one.
- Your web host may keep its own connection logs.

**For closed apps** the server has a second mailbox, with other numbers and other keys.

- It holds the last sealed packet for each friend for up to 15 minutes, only in memory. The open app uses
  it too, also if you have the option off, but then without your pulse in it.
- With the option on, the server learns that your watch is on and near your phone all day, and from
  which internet addresses. With it off, it learns nothing while the app is closed.
- It cannot see whether a packet holds a pulse or a tap. It can hold a packet back, but the watch refuses
  everything older than 15 minutes and everything it has had before, also after a restart.

**By radio** the packets are encrypted too.

- The key of each friend is made while pairing. The 6 digit code makes sure that no device sits in
  between: it would have one try with a chance of 1 in a million. Somebody who listens to the
  pairing cannot read anything.
- A radio packet has only 8 bytes, so its check is shorter: a forged pulse has a chance of about 1 in
  a billion per packet.
- Others nearby can see *that* your watch is sending, recognize it again, and jam the radio.

**What goes to Garmin:** a run you save is a normal Garmin activity. Your own pulse, pace, time and route go
to *your* Garmin account when the watch syncs, as with every run, and who sees them there depends on
your Garmin privacy settings. Your friends' pulses and names are not in it. Garmin also has your resting
pulse and so on from the watch itself. The app sends neither these nor your location to anybody.

**What stays on the watch:** the keys, your friends' names, colors and last pulse, your
settings, one resting pulse per day, and everything under MY STATS: totals, your last 20 runs and
alerts by day. Of a friend's values in a run only the average pulse and pace are kept. None of this is
sent to friends or the server. Whoever has your unlocked watch can use the app, and your friend's watch of course shows your
pulse to whoever looks at it. If you remove a friend, the keys are deleted and nothing more is sent.

The methods are standard ones (AES-128, HMAC-SHA256, ECDH), but how this app puts them together has
not been reviewed by an expert.

## For developers

```bash
cd server && python3 -m unittest -v test_server   # server
cd test && npm install && npm test                # the watch code on up to nine simulated watches, about 2 minutes
cd test && python3 -m unittest -v test_model      # second model of the rules (needs cryptography)
python3 tools/preview.py                          # pictures and icons (needs Pillow, npm install)
monkeyc -f watch/monkey.jungle -d venu445mm -o watch/bin/heartlink.prg -y /path/to/key.der -w -l 2
```

`test/translate.js` turns the Monkey C source into JavaScript, `test/watch.js` plays the watch: radio
with lost packets, phone, storage, sensors, screen. For the background part
it loads only what is marked `(:background)`. This tests the real logic of the app, but against
a reading of Garmin's documentation. It is no replacement for Garmin's compiler, simulator and a watch.
