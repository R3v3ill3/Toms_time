# Tom’s Time for Apple Watch

A watch-only app and three complications, sharing the web version's sun and tide logic. Needs Xcode 16 or later and watchOS 11 or later.

## Run it on your watch

1. Open `TomsTime.xcodeproj`.
2. In `Config/Signing.xcconfig`, fill in `DEVELOPMENT_TEAM`, and change `TT_BUNDLE_ID` if Apple says it is taken.
3. Choose the `TomsTimeWatch` scheme and your watch, then Run. Xcode registers the app IDs and app group itself.
4. Open the app once and allow location. Complications stay empty until it has a location.

## Set up the face

On a Modular Ultra face, touch and hold, tap Edit, and choose Tom’s Time for the large middle slot, then Sun counter and Tide counter for small slots. To share it, touch and hold the face and tap the share button.

## What is where

- `TomsTimeCore/`: sun times, tide fetching, counting and timelines. No UI. Test with `swift test`.
- `App/`: the app, three pages turned with the crown (dial, next tides, about).
- `Widgets/`: the complications. `Tom’s Time` is rectangular; `Sun counter` and `Tide counter` are circular, corner and inline.
- `Shared/`: the dial drawing and the saved place and tides, used by both.
- `.github/workflows/watch.yml` tests the logic on Linux and builds the app on a Mac at every push that touches it.

## Good to know

- Counters tick by themselves. The sun marker and water level move every 15 minutes, and at each turn.
- Complications use the place from the last time the app was open, so open it after travelling.
- Tides come from the site's `/api/tides`, on the same 5 km grid, so watches and browsers share cached answers and the TidesAtlas daily limit. Check that the Free Web plan covers a native app before giving it to other people.
- `web-reference.json` in the tests holds answers from the web page's own JavaScript. If the calculations in `index.html` change, update it and the Swift together.
