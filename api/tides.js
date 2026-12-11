// Vercel serverless function: high and low tides near a point.
// Keeps API keys on the server and caches hard, so the TidesAtlas Free Web plan
// (25 requests a day, reset at midnight UTC) is barely touched.
//
// How the calls stay low:
//   - One call fetches 14 days of highs and lows (the most TidesAtlas allows).
//   - Coordinates are snapped to a 0.05 degree grid (about 5 km), so nearby users share one answer.
//   - Vercel's CDN keeps each answer fresh for 7 days, then serves it while fetching a new one.
//   - A warm function instance also keeps answers in memory, which survives a CDN purge.
//   - "No tide data here" (a point on land) is cached for 7 days.
//   - After a 429 (quota used up) no more TidesAtlas calls are made until the next midnight UTC,
//     and that "unavailable" answer is cached until then too. The page falls back to Open-Meteo.
//   - Failures are sent as cacheable 200 or 404 answers: Vercel's CDN does not cache 5xx,
//     so a failing 502 used to send every visit straight through to TidesAtlas.
//
// Sources, tried in order:
//   1. TidesAtlas point model (FES2022 calculated at the exact coordinates)
//   2. TidesAtlas smart lookup (nearby calibrated station), only when the point is on land
//   3. Stormglass (nearest tide station), if STORMGLASS_API_KEY is set
//
// GET /api/tides?lat=-28.15&lng=153.50
// -> { kind: "point"|"station", provider, station: { name, distance }, extremes: [{ t: <ms>, h: <metres from mean sea level>, type: "high"|"low" }] }
// -> { unavailable: true, extremes: [] } when no source can answer right now (page uses its backup)
// -> 404 { error } when no source has tides for this spot

const DAY = 86400;
const GRID = 20; // 1/20 degree = 0.05 degrees
const FRESH = 7 * DAY; // seconds an answer is served as fresh
const DAYS = 14; // days of predictions per call, starting yesterday

class NoData extends Error {}
class Limited extends Error {}

// Per-instance memory. Not shared between instances or regions, but cuts repeat calls on a warm instance.
const memo = new Map(); // key -> { until: <ms>, status, body, swr }
let atlasBlockedUntil = 0; // ms; set after a 429 so this instance stops calling TidesAtlas

function nextUtcMidnight(now) {
  const d = new Date(now);
  return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + 1) + 60 * 1000;
}

function clean(list, timeKey, heightKey) {
  return (list || [])
    .map((d) => ({ t: Date.parse(d[timeKey]), h: d[heightKey], type: d.type }))
    .filter((d) => isFinite(d.t) && typeof d.h === "number" && (d.type === "high" || d.type === "low"))
    .sort((a, b) => a.t - b.t);
}

async function tidesAtlas(path, lat, lng, key) {
  const start = new Date(Date.now() - DAY * 1000).toISOString().slice(0, 10);
  const url = "https://tidesatlas.com/api/v1/" + path + "?lat=" + lat + "&lon=" + lng +
    "&date=" + start + "&days=" + DAYS + (path === "tides/point" ? "&datum=MSL" : "");
  const r = await fetch(url, { headers: { "X-API-Key": key, Accept: "application/json" } });
  console.log("tidesatlas", path, lat, lng, r.status, "remaining today:", r.headers.get("x-ratelimit-remaining"));
  if (r.status === 429) throw new Limited("tidesatlas " + path + " 429");
  if (r.status === 404 || r.status === 422) throw new NoData("tidesatlas " + path + " " + r.status);
  if (!r.ok) throw new Error("tidesatlas " + path + " " + r.status);
  const j = await r.json();
  const extremes = clean(j.extremes, "datetime", "height_m");
  if (extremes.length < 2) throw new NoData("tidesatlas " + path + " empty");
  if (path === "tides/point" || j.data_source === "fes2022") {
    return { kind: "point", provider: "TidesAtlas", station: { name: "", distance: null }, extremes };
  }
  const port = j.port;
  const name = typeof port === "string" ? port : (port && (port.name || port.slug)) || "";
  return { kind: "station", provider: "TidesAtlas", station: { name, distance: null }, extremes };
}

async function stormglass(lat, lng, key) {
  const now = Math.floor(Date.now() / 1000);
  const url = "https://api.stormglass.io/v2/tide/extremes/point?lat=" + lat + "&lng=" + lng +
    "&start=" + (now - DAY) + "&end=" + (now + (DAYS - 1) * DAY);
  const r = await fetch(url, { headers: { Authorization: key, Accept: "application/json" } });
  if (r.status === 402 || r.status === 429) throw new Limited("stormglass " + r.status);
  if (!r.ok) throw new Error("stormglass " + r.status);
  const j = await r.json();
  const extremes = clean(j.data, "time", "height");
  if (extremes.length < 2) throw new NoData("stormglass empty");
  const st = (j.meta && j.meta.station) || {};
  return {
    kind: "station", provider: "Stormglass",
    station: { name: st.name || "", distance: typeof st.distance === "number" ? st.distance : null },
    extremes,
  };
}

// Works out the answer for one snapped point: { status, body, maxAge (seconds), swr (seconds) }.
async function lookup(rLat, rLng, atlasKey, stormKey) {
  const now = Date.now();
  const errors = [];
  let limited = false;
  const found = (out) => ({ status: 200, body: out, maxAge: FRESH, swr: FRESH });

  if (atlasKey && now < atlasBlockedUntil) {
    limited = true;
    errors.push("tidesatlas daily limit reached earlier");
  } else if (atlasKey) {
    try {
      return found(await tidesAtlas("tides/point", rLat, rLng, atlasKey));
    } catch (e) {
      errors.push(String(e.message || e));
      if (e instanceof Limited) { limited = true; atlasBlockedUntil = nextUtcMidnight(now); }
      // The point model only says "no data" on land; then try the nearest calibrated station.
      if (e instanceof NoData) {
        try {
          return found(await tidesAtlas("tides", rLat, rLng, atlasKey));
        } catch (e2) {
          errors.push(String(e2.message || e2));
          if (e2 instanceof Limited) { limited = true; atlasBlockedUntil = nextUtcMidnight(now); }
        }
      }
    }
  }

  if (stormKey) {
    try {
      return found(await stormglass(rLat, rLng, stormKey));
    } catch (e) {
      errors.push(String(e.message || e));
      if (e instanceof Limited) limited = true;
    }
  }

  const noData = !limited && errors.length > 0 && errors.every((m) => / (404|422|empty)$/.test(m));
  if (noData) {
    return { status: 404, body: { error: "no tide data for this spot", tried: errors }, maxAge: FRESH, swr: 0 };
  }
  // Quota used up or a service is down. Answer 200 so the CDN caches it (it skips 5xx),
  // until the next quota reset if we were limited, otherwise for an hour.
  const until = limited ? Math.max(60, Math.ceil((nextUtcMidnight(now) - now) / 1000)) : 3600;
  return { status: 200, body: { unavailable: true, limited, extremes: [], tried: errors }, maxAge: until, swr: 0 };
}

module.exports = async (req, res) => {
  const lat = parseFloat(req.query.lat);
  const lng = parseFloat(req.query.lng);
  if (!isFinite(lat) || !isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) {
    res.setHeader("Cache-Control", "no-store");
    return res.status(400).json({ error: "lat and lng are required" });
  }
  const atlasKey = process.env.TIDESATLAS_API_KEY;
  const stormKey = process.env.STORMGLASS_API_KEY;
  if (!atlasKey && !stormKey) {
    res.setHeader("Cache-Control", "no-store");
    return res.status(500).json({ error: "no tide API key is set" });
  }

  // Snap to the 0.05 degree grid so nearby users share one cached answer.
  const rLat = (Math.round(lat * GRID) / GRID).toFixed(2);
  const rLng = (Math.round(lng * GRID) / GRID).toFixed(2);
  const key = rLat + "," + rLng;

  const now = Date.now();
  let hit = memo.get(key);
  if (!hit || hit.until <= now) {
    const out = await lookup(rLat, rLng, atlasKey, stormKey);
    hit = { until: now + out.maxAge * 1000, status: out.status, body: out.body, swr: out.swr };
    memo.set(key, hit);
    if (memo.size > 200) memo.delete(memo.keys().next().value);
  }

  const maxAge = Math.max(60, Math.floor((hit.until - now) / 1000));
  res.setHeader("Cache-Control", "public, max-age=0, s-maxage=" + maxAge +
    (hit.swr ? ", stale-while-revalidate=" + hit.swr : ""));
  return res.status(hit.status).json(hit.body);
};
