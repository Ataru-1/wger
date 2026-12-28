# Heart Link for Garmin Venu 4

A big pixel heart that beats with your pulse, on your watch and on your friend's.

![Screens](preview.png)

(Drawn by a script. The fonts on the watch look a little different.)

- The heart beats and the watch vibrates "lub-dub" in time with your pulse.
- Tap the heart and your friend's watch plays your heartbeat for 12 seconds.
- Go for a run and see both heart rates live, with time and distance. The run is saved to Garmin
  Connect as a normal activity.

**Status: the watch app has not been compiled or tried on a watch yet.** Expect that the first
build may need small fixes. The server is tested.

## Controls

| Do this | What happens |
|---|---|
| Tap the heart | Send your pulse to your friend. "Friend felt it!" means it played there. |
| Swipe left, or press and hold | Choose what you feel: my pulse, friend's pulse, or off |
| Start button | Start a run. Press again to pause, then save, discard or resume. |
| Back button or swipe right | Leave the app (not during a run, so you cannot lose it by accident) |

Red is you, blue is your friend. A gray, still heart with "--" means there is no current pulse. The
app never makes one up. In a run, the vibration is off until you choose a pulse to feel, but a pulse
your friend sends is always felt.

## Setup

You do steps 1 to 3 once, for both watches.

### 1. Put the server online

The watches cannot talk to each other over the internet directly, so a small server passes the
messages. It needs Python 3.9 or newer, nothing else, and any host that gives you an `https://`
address. For example, on [Render](https://render.com) (check their current free plan):

1. Put this folder in a GitHub repository of yours.
2. On Render choose **New > Web Service** and pick that repository.
3. Root directory: `garmin-heartlink/server`. Language: Python 3. Build command: `true`.
   Start command: `python server.py`. Instances: 1.
4. Open the address you get, like `https://my-heart.onrender.com`. It should say "Heart Link relay
   is running" and show a **pair code**. Copy the code.

Free servers often fall asleep when unused. The app then shows "No connection" for about a minute
when you start it, and connects by itself.

### 2. Enter your address and pair code

Open `watch/resources/settings/properties.xml` in a text editor and fill in the three values between
the tags: server address, pair code, and your name.

Treat the pair code like a password: whoever has it can see your heart rate. Send it to your friend
privately and do not upload this file to a public place after filling it in.

### 3. Build the app

1. Install [Visual Studio Code](https://code.visualstudio.com) and its extension **Monkey C** (by Garmin).
2. Install Garmin's [Connect IQ SDK Manager](https://developer.garmin.com/connect-iq/sdk/). In it,
   download the newest SDK and the devices **Venu 4 41mm** and **Venu 4 45mm**.
3. In VS Code open the folder `watch`. Press Ctrl+Shift+P (Mac: Cmd+Shift+P) and run
   **Monkey C: Generate a Developer Key**. Keep that file private, outside this folder.
4. Run **Monkey C: Build for Device** and choose your watch size. You get a `.prg` file.
5. For your friend: change only `myName`, build again for their watch size, and send them that file.

### 4. Copy it to the watch

Connect the watch by USB and copy the `.prg` file into the folder `GARMIN/Apps` on the watch. On a
Mac you need a file transfer app for this, such as OpenMTP. Unplug, then open **Heart Link** from the
list of apps on the watch.

To change the address, code or name later, edit the file, build and copy again. The settings page in
the phone app works only for apps installed from the Connect IQ store. If you publish the app there,
leave the three values empty and let everybody fill them in on the phone.

### 5. Try it

Both open Heart Link with the phone nearby. After a few seconds you see your friend's name and pulse
under the heart. Tap it.

| Message | Meaning |
|---|---|
| Set up pairing | Address (must start with `https://`) or pair code (at least 16 characters) is missing |
| No phone | The phone is not connected. Open Garmin Connect on it. |
| No connection | Server or internet cannot be reached. The app keeps trying. |
| Check pair code | The server refuses the code or the name |
| Code in use | Two other watches use this code. After reinstalling the app, wait a minute. |
| Friend not here | Your friend does not have the app open |
| Friend lost | Nothing heard from your friend for 15 seconds |

## Good to know

- **Both of you need the app open**, and a phone nearby with internet. That is also true on a run.
- **There is a delay of a few seconds**, and more on an iPhone with Garmin Connect in the background.
- **You do not feel your friend's heart live, beat for beat.** The watch gets the heart rate, and with
  a tap also the times between the last few beats, and plays that rhythm.
- Your own heartbeat may also run a little behind your real one. Wrist sensors are not exact, and the
  vibration itself can disturb them.
- If you feel nothing, check that vibration is on and Do Not Disturb is off on the watch.
- Vibrating all the time and running GPS use more battery.
- **This is not a medical device.** Do not use it to judge anybody's health or safety.

## Privacy

While the app is open, it sends your heart rate, your name, a random watch id and the pair code to
your server. It does not send your location. The server keeps only the newest value, in memory,
forgets it within a minute after you close the app, and logs nothing. Your web host may keep its own
connection logs.

## For developers

```bash
cd server && python3 -m unittest -v test_server   # server tests
python3 server/server.py                          # run locally on port 8080 (or $PORT)
python3 tools/preview.py                          # redraw preview.png and the icons (needs Pillow)
monkeyc -f watch/monkey.jungle -d venu445mm -o watch/bin/heartlink.prg -y /path/to/key.der -w -l 2
```
