# Bea · Know before you go

Bea is a local investor demo of after-dark walking around UC Riverside. The investor scenario uses an illustrative campus map, route conditions, and contacts. Contact alerts and the emergency-call preview run entirely inside the demo. Once Flask and its dependencies are installed, the demo works offline.

## Open the Mac app

From a source checkout, build the Mac demo with `./macos/build-app.sh`, then double-click `Bea.app` in Finder. The build targets Apple silicon Macs running macOS 13 or later and bundles the Python runtime and Flask.

- **Investor Demo** opens the offline UCR scenario. Click **Use live GPS** in the upper-right corner or under the campus illustration. The Apple map takes the place of the illustration and stays open through Plan walk, Active walk, and Reports. In **Plan walk**, choose the starting point, destination, and route card. The live map draws the selected walking path using Apple Maps directions through campus waypoints. The map shows the route and estimated walking time. If macOS prompts you, allow location access to see your position marker. Walking directions between two campus locations work without location permission. Click **Back to demo map** to restore the campus illustration and stop location updates.
- The **Live GPS** tab is a full-window map. It uses macOS Location Services for your approximate position and Apple MapKit for walking directions. It uses no API key. Click **Use my location** and allow access, then enter a nearby destination. Click **Preview UCR route** to show an Apple Maps walking route without granting access to your location. Live directions require an internet connection. macOS can estimate a Mac’s position from nearby Wi-Fi networks.

Desktop demo state is stored at `~/Library/Application Support/Bea/bea.sqlite3`. The app requests location when you choose **Use live GPS** or **Use my location**. Live location updates are displayed in the app and are omitted from the demo database. The Apple map and walking directions require internet access. The displayed Apple Maps route uses real campus locations. Bea’s route scores, check-ins, and contact alerts use the simulated walk.

## Run in a browser

Open `Run Bea.command` in Finder and keep its Terminal window open. The first launch uses Python 3.9 or newer to install Flask if needed, then opens [http://127.0.0.1:5175](http://127.0.0.1:5175) in your default browser. This launcher opens the offline investor demo.

If that port is already in use, run `BEA_PORT=5176 ./Run\ Bea.command` from this folder. Press Ctrl+C in the Terminal window to stop it.

## Investor walkthrough

1. If presenting at UCR, connect to Wi-Fi, open **Investor Demo**, and click **Use live GPS** to show your approximate position on the Apple map while using the demo controls. You can run the entire walkthrough with the live map closed.
2. Use the reset icon next to the **Demo mode** badge and confirm **Reset demo** before presenting. Bea opens at **11:02 PM** with **UCR Science Labs** as the start and **Canyon Crest Bus Stop** as the destination.
3. Compare **University Avenue** (11 min) with **Campus Shortcut** (8 min). Select each route to see its score, lighting, foot traffic, open businesses, and flagged stretches. **Back to demo map** shows the illustrated route paths. You can also change the departure time. With the live map open, choose a different route card to redraw the Apple Maps path and update its walking time.
4. To animate the walk on Apple Maps, choose **Use live GPS**, then select **Campus Shortcut**. Choose **Poor lighting** or **Sidewalk obstruction** in the live map panel. Click **Start walk**, keep **In flagged zones**, then click **Begin walk** and **Play demo walk**. The simulated walker moves along the real route and pauses at the check-in. Click **I’m okay** and play again to continue, or use **Simulate missed check-in** to show the sample alert to Maria.
5. Open **Reports**. The **Campus Walkway** streetlight outage starts at two reports. Click **Report a concern** and submit using the preselected location, category, and demo reporter. The third independent report verifies the concern. Go back to **Plan walk** and compare the shortcut’s updated score and flagged stretches.

The walk advances on a timer while the page is open. **Play demo walk** speeds up the timer, and **Pause demo playback** returns it to normal speed. Map pins for the walker and hazard are simulated. Changing the displayed hazard lets you show either example, and the selected walk’s check-in mode controls when Bea prompts you. Walks and reports persist in SQLite across reloads. **Reset demo** restores the original scenario.

## Project structure

| Layer | Location | Responsibility |
| --- | --- | --- |
| Interface | `bea/__init__.py`, `bea/templates/`, `bea/static/` | Flask endpoints, screens, and interactive map |
| Engine | `bea/engine.py` | Route ranking, condition scoring, report verification, check-ins, and alert simulation |
| Data | `bea/data/` | Sample campus data and SQLite persistence |
| macOS shell | `macos/` | Native window and location view, embedded Flask launcher, and app build script |
| Integration tests | `tests/test_demo.py` | Route, report, persistence, check-in, alert, and reset flows |

From this folder, run the automated tests with

```sh
.venv/bin/python -m unittest discover -s tests -v
```

## Rebuild the Mac app

On an Apple silicon Mac with the Xcode Command Line Tools and Python 3.9 or newer installed, run `./macos/build-app.sh` from this folder. The build downloads Flask and PyInstaller, bundles the local server, and ad-hoc signs `Bea.app` for a local demo.
