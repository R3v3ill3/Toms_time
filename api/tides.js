// Vercel serverless function: high and low tides near a point.
// Keeps API keys on the server and lets Vercel's CDN cache each answer for 12 hours,
// so the free allowances (TidesAtlas 25 requests a day, Stormglass 10) are barely touched.
//
// Sources, tried in order:
//   1. TidesAtlas point model (FES2022 calculated at the exact coordinates)
//   2. TidesAtlas smart lookup (nearby calibrated station, else the model)
//   3. Stormglass (nearest tide station, which may be some distance away)
//
// GET /api/tides?lat=-8.68&lng=115.44
// -> { kind: "point"|"station", provider, station: { name, distance }, extremes: [{ t: <ms>, h: <metres from mean sea level>, type: "high"|"low" }] }

const DAY = 86400;

function clean(list, timeKey, heightKey) {
  return (list || [])
    .map((d) => ({ t: Date.parse(d[timeKey]), h: d[heightKey], type: d.type }))
    .filter((d) => isFinite(d.t) && typeof d.h === "number" && (d.type === "high" || d.type === "low"))
    .sort((a, b) => a.t - b.t);
}

async function tidesAtlas(path, lat, lng, key) {
  const start = new Date(Date.now() - DAY * 1000).toISOString().slice(0, 10);
  const url = "https://tidesatlas.com/api/v1/" + path + "?lat=" + lat + "&lon=" + lng +
    "&date=" + start + "&days=5" + (path === "tides/point" ? "&datum=MSL" : "");
  const r = await fetch(url, { headers: { "X-API-Key": key, Accept: "application/json" } });
  if (!r.ok) throw new Error("tidesatlas " + path + " " + r.status);
  const j = await r.json();
  const extremes = clean(j.extremes, "datetime", "height_m");
  if (extremes.length < 2) throw new Error("tidesatlas " + path + " empty");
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
    "&start=" + (now - DAY) + "&end=" + (now + 4 * DAY);
  const r = await fetch(url, { headers: { Authorization: key, Accept: "application/json" } });
  if (!r.ok) throw new Error("stormglass " + r.status);
  const j = await r.json();
  const extremes = clean(j.data, "time", "height");
  if (extremes.length < 2) throw new Error("stormglass empty");
  const st = (j.meta && j.meta.station) || {};
  return {
    kind: "station", provider: "Stormglass",
    station: { name: st.name || "", distance: typeof st.distance === "number" ? st.distance : null },
    extremes,
  };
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

  // Round to 0.02 degrees (about 2 km) so nearby users share one cached answer.
  const rLat = (Math.round(lat * 50) / 50).toFixed(2);
  const rLng = (Math.round(lng * 50) / 50).toFixed(2);

  const attempts = [];
  if (atlasKey) {
    attempts.push(() => tidesAtlas("tides/point", rLat, rLng, atlasKey));
    attempts.push(() => tidesAtlas("tides", rLat, rLng, atlasKey));
  }
  if (stormKey) attempts.push(() => stormglass(rLat, rLng, stormKey));

  const errors = [];
  for (const attempt of attempts) {
    try {
      const out = await attempt();
      // Fresh for 12 hours; after that, serve the old answer while fetching a new one in the background.
      res.setHeader("Cache-Control", "public, s-maxage=43200, stale-while-revalidate=43200");
      return res.status(200).json(Object.assign(out, { skipped: errors }));
    } catch (e) {
      errors.push(String(e && e.message || e));
    }
  }
  // Everything failed: remember that briefly so we don't hammer the services.
  res.setHeader("Cache-Control", "public, s-maxage=900");
  return res.status(502).json({ error: "no tide source answered", tried: errors });
};
