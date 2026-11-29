// Vercel serverless function: high and low tides near a point, from Stormglass.
// Keeps the API key on the server and lets Vercel's CDN cache each answer, so the
// free Stormglass allowance (10 requests a day) is spent about once per location per half day.
//
// GET /api/tides?lat=-8.70&lng=115.45
// -> { station: { name, distance }, extremes: [{ t: <ms>, h: <metres from mean sea level>, type: "high"|"low" }] }

const DAY = 86400;

module.exports = async (req, res) => {
  const lat = parseFloat(req.query.lat);
  const lng = parseFloat(req.query.lng);
  if (!isFinite(lat) || !isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) {
    res.setHeader("Cache-Control", "no-store");
    return res.status(400).json({ error: "lat and lng are required" });
  }

  const key = process.env.STORMGLASS_API_KEY;
  if (!key) {
    res.setHeader("Cache-Control", "no-store");
    return res.status(500).json({ error: "STORMGLASS_API_KEY is not set" });
  }

  // Round to 0.05 degrees (about 5 km) so nearby users share one cached answer.
  const rLat = (Math.round(lat * 20) / 20).toFixed(2);
  const rLng = (Math.round(lng * 20) / 20).toFixed(2);
  const now = Math.floor(Date.now() / 1000);
  const url = "https://api.stormglass.io/v2/tide/extremes/point?lat=" + rLat + "&lng=" + rLng +
    "&start=" + (now - DAY) + "&end=" + (now + 4 * DAY);

  try {
    const r = await fetch(url, { headers: { Authorization: key, Accept: "application/json" } });
    if (!r.ok) {
      // Quota used up or service trouble: remember the failure briefly so we don't hammer the API.
      res.setHeader("Cache-Control", "public, s-maxage=900");
      return res.status(r.status === 402 || r.status === 429 ? 429 : 502).json({ error: "tide service returned " + r.status });
    }
    const j = await r.json();
    const extremes = (j.data || [])
      .map((d) => ({ t: Date.parse(d.time), h: d.height, type: d.type }))
      .filter((d) => isFinite(d.t) && typeof d.h === "number" && (d.type === "high" || d.type === "low"))
      .sort((a, b) => a.t - b.t);
    if (extremes.length < 2) {
      res.setHeader("Cache-Control", "public, s-maxage=3600");
      return res.status(404).json({ error: "no tide data for this point" });
    }
    const st = (j.meta && j.meta.station) || {};
    // Fresh for 12 hours; after that, serve the old answer while fetching a new one in the background.
    res.setHeader("Cache-Control", "public, s-maxage=43200, stale-while-revalidate=43200");
    return res.status(200).json({
      station: { name: st.name || "", distance: typeof st.distance === "number" ? st.distance : null },
      extremes,
    });
  } catch (e) {
    res.setHeader("Cache-Control", "public, s-maxage=300");
    return res.status(502).json({ error: "tide service unreachable" });
  }
};
