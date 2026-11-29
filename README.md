# Tom’s Time

A clock that counts from the sun and the tide instead of from midnight.

- **Outer ring, sun:** counts up from the last sunrise or sunset to the midpoint, then down to the next one.
- **Inner ring, tide:** does the same between high and low tide.

## How it works

- Static site, no build step: `index.html` plus `cities.json`.
- Sunrise and sunset are calculated in the browser from latitude and longitude.
- Tides come from the [Open-Meteo Marine API](https://open-meteo.com/en/docs/marine-weather-api) (hourly modelled sea level, metres from mean sea level). They are approximate near complex coastlines and are not for navigation.
- Current weather (Open-Meteo Forecast API) and surf (wave, swell and water temperature from the Marine API) show for the same location.
- Place search uses the Open-Meteo geocoding API, and falls back to the bundled list of cities with 50,000 or more people.
- Location comes from the device (needs HTTPS), a place search, or typed coordinates. It is remembered in the browser.

## Hosting

Any static host works. On Vercel, import the repo and leave the build settings empty. On GitHub Pages, serve from the `main` branch root.

Open-Meteo's free tier is for non-commercial use.
