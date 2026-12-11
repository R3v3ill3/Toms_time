# Tom’s Time

A clock that counts from the sun and the tide instead of from midnight.

- **Sun counter:** the main readout and the app's shorthand for the time. It sits at the top and stays pinned while you scroll down or swipe across to other days.
- **Arc, sun:** counts up from the last sunrise or sunset to the midpoint, then down to the next one.
- **Water under the arc, tide:** the level sits between a low mark and a high mark, each labelled with its time and height, with an arrow showing whether the tide is rising or falling. The tide counter below still counts between high and low tide.

## How it works

- Static site, no build step: `index.html` plus `cities.json` and the icon files.
- Sunrise and sunset are calculated in the browser from latitude and longitude.
- Tides come through the serverless function `api/tides.js`, which keeps the API keys on the server. It tries, in order: [TidesAtlas](https://tidesatlas.com/) (FES2022 model calculated at the exact spot, or the nearest calibrated station if the spot is on land; needs `TIDESATLAS_API_KEY`), then [Stormglass](https://stormglass.io/) (nearest tide station; needs `STORMGLASS_API_KEY`, optional).
- TidesAtlas is on the Free Web plan: 25 requests a day for all users together, reset at midnight UTC, non-commercial use, and the source must be credited (a `tidesatlas-credit` paragraph under the tide counter, in the form TidesAtlas asks for, plus the footer). To stay well inside it: one call fetches 14 days of highs and lows; spots are snapped to a 0.05 degree grid (about 5 km) so nearby users share an answer; Vercel's CDN keeps each answer fresh for 7 days; each browser keeps its last good answer and skips the server while it still covers three days ahead; spots with no tides are cached for 7 days; and after a 429 the function stops calling TidesAtlas until the next midnight UTC. Each call is logged in the Vercel function logs with the requests left for the day.
- If that fails (no key, quota used up, or a host without functions such as GitHub Pages), tides fall back to the [Open-Meteo Marine API](https://open-meteo.com/en/docs/marine-weather-api), a coarse model that can be an hour or so out near complex coastlines. Neither source is for navigation.
- A weather strip above the dial shows the current conditions, feels-like, today's min and max, a one-line forecast and the next 15 hours in 3-hour steps. The current weather icon and temperature sit in the top corners of the dial, left and right of the arc. Alerts (thunderstorms, hail, strong or damaging gusts, heavy rain, snow, extreme heat, frost, extreme UV, fog, large surf) are worked out in the browser from the next 24 hours of forecast; they are not official warnings.
- Current weather (Open-Meteo Forecast API) and surf (wave, swell and water temperature from the Marine API) show for the same location.
- Place search uses the Open-Meteo geocoding API, and falls back to the bundled list of cities with 50,000 or more people.
- Location comes from the device (needs HTTPS), a place search, or typed coordinates. It is remembered in the browser.
- The location line shows a place name with the coordinates. A place picked from search keeps its own name. For the device's location or typed coordinates, the nearest named place comes from the [BigDataCloud](https://www.bigdatacloud.com/) reverse geocoding API, falling back to the closest bundled city.
- Themes: a small picker above the footer switches between Classic, Steampunk, Starship, Cartoon donut, Paper cutout and Sunset stripes. The choice is remembered in the browser, and each theme's fonts load only when it is chosen.
- Icons: `favicon.svg` and `favicon-32.png` for browser tabs, `apple-touch-icon.png` for the iPhone Home Screen, and `manifest.webmanifest` with `icon-192.png` and `icon-512.png` for Android.

## Hosting

Any static host works. On Vercel, import the repo and leave the build settings empty. On GitHub Pages, serve from the `main` branch root.

Open-Meteo's free tier is for non-commercial use.
