# Bea · Know before you go

Bea is a walking navigation prototype built for CS 175 at UC Riverside. It helps students compare routes after dark using sample information about lighting, foot traffic, open businesses, and community reports. The demo also shows how a walker can check in and how Bea would alert a trusted contact.

## Run the Mac app

The Mac app supports Apple silicon Macs running macOS 13 or later. To build it from the source code, install the Xcode Command Line Tools and Python 3.9 or newer. Open Terminal in the project folder and run these commands.

```sh
./macos/build-app.sh
open Bea.app
```

Choose **Investor Demo** to use the route planner, walking simulation, and reports. This mode works offline with the campus illustration. Select **Use live GPS** to show walking routes and estimated travel times from Apple Maps. Apple Maps needs an internet connection. Allow location access if you want Bea to display your approximate position. Select **Back to demo map** to return to the illustration and stop location updates.

The **Live GPS** tab opens a full window map. Choose **Use my location** to show your position and get directions to a nearby destination. Choose **Preview UCR route** to show a campus route without sharing your position.

## Run in a browser

The browser version uses the campus illustration. From the project folder, run the launcher. It creates a Python environment and installs Flask if needed.

```sh
./Run\ Bea.command
```

The launcher opens your browser at [http://127.0.0.1:5175](http://127.0.0.1:5175). If that port is already in use, choose a different one with this command.

```sh
BEA_PORT=5176 ./Run\ Bea.command
```

Keep Terminal open while you use Bea. Press **Control+C** in Terminal to stop it.

## Try the demo

1. Use the reset icon beside **Demo mode** and confirm **Reset demo**. Bea starts at **11:02 PM** with **UCR Science Labs** as the starting point and **Canyon Crest Bus Stop** as the destination.
2. Compare **University Avenue**, **Library Walk**, and **Campus Shortcut**. The route cards show sample scores based on conditions along the path. The departure time picker lets you see how those scores change during the day. Choose **University Village · Off campus** to try a route beyond campus.
3. Select **Campus Shortcut** and click **Start walk**. Keep **In flagged zones**, choose a trusted contact, and decide whether to include your last demo location in the preview. Click **Begin walk**, then **Play demo walk**. Watch the simulated walker pause when Bea asks if they are okay.
4. Use the control that simulates a missed check in. Click **View trusted contact message** to see what the contact would receive. The preview includes a link to the simulated location when location sharing is on. **I feel unsafe** also creates a preview message.
5. Click **I’ve arrived**, then open **Reports** and choose **Try the outage verification example**. Submit the report. The third independent report flags the stretch, lowers the University Avenue score, and makes **Library Walk** the recommended route.
6. Use **Verify demo school email** to try the sample student verification process. Open **Campus view** to see anonymous counts and filter reports by verification status or streetlight outages.

Bea saves demo walks and reports in SQLite. **Reset demo** restores the sample reports and clears the current walk and demo verification session. The Mac can display your live position during a session. Bea uses sample condition scores and simulates school verification, messages, and emergency calls.

## Where the code lives

1. **Web interface.** The route planner, active walk, and reports screens are in `bea/templates/index.html`. The `bea/static/` folder contains JavaScript and styles for those screens, the illustrated map, and both preview windows.
2. **Flask API.** The routes in `bea/__init__.py` handle requests from the interface and connect them to the Python engine.
3. **Routing and walk logic.** The engine in `bea/engine.py` ranks routes, processes report evidence, runs the walking simulation, and creates demo alerts.
4. **Data and storage.** The campus graph and sample reports are in `bea/data/campus.py`. The SQLite code in `bea/data/repository.py` stores reports and walk state.
5. **Mac app.** The `macos/` folder contains the window, the Apple Maps views, campus coordinates, and the build script. `macos/App.swift` opens the local Flask app and passes route selections to the native map.
6. **Tests.** The integration tests in `tests/test_demo.py` cover route rankings, report verification, playback, alerts, and location sharing.

## Run the tests

Run the following commands from the project folder.

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
.venv/bin/python -m unittest discover -s tests -v
```
