// Vercel serverless function: every venue Coopers lists as pouring Original Pale Ale on tap.
//
// The list comes from the venue finder on coopers.com.au ("Find our beers"), which is a Progus
// Store Locator widget. Its feed holds every stockist of every beer (about 12,000 venues, 6.6 MB),
// so this function keeps only the venues tagged "Original Pale Ale Draught" and trims each one to
// the few fields the page shows (about 200 KB). The page works out the nearest five itself, so
// nobody's location is sent here.
//
// Vercel's CDN keeps the answer for a day and serves the old one while it fetches a new one.
// If the feed cannot be read, the page falls back to the snapshot in pale-ale/venues.json.
//
// GET /api/pale-ale
// -> { fetched: <ISO time>, also: [<other Coopers beers on tap>], venues: [[name, street, suburb, state, postcode, phone, lat, lon, alsoMask], ...] }
//    alsoMask: bit i is set when the venue also pours also[i].
//
// To refresh the snapshot: node api/pale-ale.js > pale-ale/venues.json

const SHOP = "87fb75-ff.myshopify.com"; // Coopers' shop name in the locator
const BASE = "https://sl-front.proguscommerce.com/api";
const TAP = "original pale ale draught";
const ALSO = ["Sparkling Ale", "XPA", "Australian Lager", "Mild Ale 3.5%"]; // each has a "<name> Draught" tag
const DAY = 86400;

// Rough box around each state. A venue whose coordinates fall outside its own state was placed
// wrongly by the feed's geocoder (a few sit in Ireland or the USA), so it is left out.
const STATE_BOX = {
  NSW: [-37.6, -28.1, 140.9, 159.2], ACT: [-36.0, -35.1, 148.7, 149.5], VIC: [-39.3, -33.9, 140.9, 150.1],
  TAS: [-43.8, -39.4, 143.7, 148.6], QLD: [-29.3, -9.1, 137.9, 153.7], SA: [-38.2, -25.9, 128.9, 141.1],
  WA: [-35.3, -13.5, 112.8, 129.1], NT: [-26.1, -10.8, 128.9, 138.1]
};
const AREA_CODE = { NSW: "02", ACT: "02", VIC: "03", TAS: "03", QLD: "07", SA: "08", WA: "08", NT: "08" };

const UPPER = new Set(["RSL", "SLSC", "SLS", "AFL", "NRL", "CBD", "BBQ", "HQ", "TAB", "SA", "NSW", "VIC", "QLD", "WA", "NT", "TAS", "ACT", "USA", "UK", "NZ", "II", "III", "DBS", "MCG", "SCG"]);
const LOWER = new Set(["of", "the", "and", "on", "at", "in", "by", "for", "to"]);

// The feed is in capitals: "ROYAL FAMILY HOTEL - PORT ELLIOT" -> "Royal Family Hotel - Port Elliot".
// Small words stay lower case in names only: an address reads "157 The Esplanade".
function titleCase(s, isName) {
  let first = true;
  return String(s || "").trim().replace(/\s+/g, " ").replace(/[A-Za-z0-9][A-Za-z0-9'’.]*/g, (w) => {
    const bare = w.replace(/\./g, "");
    const wasFirst = first;
    first = false;
    if (UPPER.has(bare.toUpperCase())) return w.toUpperCase();
    const low = w.toLowerCase();
    if (isName && !wasFirst && LOWER.has(low)) return low;
    if (/^\d/.test(w)) return /^\d+(st|nd|rd|th)$/i.test(w) ? low : w.toUpperCase(); // "5th", but "12A"
    let out = low.charAt(0).toUpperCase() + low.slice(1);
    out = out.replace(/^(Mc|O['’]|D['’])([a-z])/, (m, p, c) => p + c.toUpperCase());
    return out;
  });
}

// Returns a number a phone can dial, or "" when the feed's number cannot be trusted.
// Many numbers come without an area code; the state gives it, apart from two NSW border towns.
function phone(raw, state, postcode) {
  const d = String(raw || "").replace(/\D/g, "");
  if (/^0[23478]\d{8}$/.test(d)) return d;
  if (/^1[38]00\d{6}$/.test(d) || /^13\d{4}$/.test(d)) return d;
  if (/^[2-9]\d{7}$/.test(d)) {
    let code = AREA_CODE[state];
    if (state === "NSW" && postcode === "2880") code = "08"; // Broken Hill
    if (state === "NSW" && /^248[5-6]$/.test(postcode) && d.startsWith("55")) code = "07"; // Tweed Heads
    if (state === "VIC" && d.startsWith("60")) code = "02"; // Wodonga shares Albury's numbers
    return code ? code + d : "";
  }
  return "";
}

function build(tags, locations, now) {
  const idOf = (name) => {
    const t = tags.find((x) => String(x.name || "").trim().toLowerCase() === name.toLowerCase());
    return t ? t.id : null;
  };
  const tap = idOf(TAP);
  if (tap == null) throw new Error("The feed has no \"Original Pale Ale Draught\" tag any more");
  const alsoIds = ALSO.map((n) => idOf(n + " Draught"));

  const venues = [];
  for (const x of locations) {
    let ids;
    try { ids = typeof x.tags === "string" ? JSON.parse(x.tags) : x.tags; } catch (e) { ids = null; }
    if (!Array.isArray(ids) || !ids.includes(tap)) continue;
    const lat = Number(x.lat), lon = Number(x.lon);
    const state = String(x.province || "").trim().toUpperCase();
    const box = STATE_BOX[state];
    if (!box || !(lat >= box[0] && lat <= box[1] && lon >= box[2] && lon <= box[3])) continue;
    const suburb = titleCase(x.city);
    let name = titleCase(x.name, true);
    if (!name || /export customers/i.test(name)) continue;
    // "Mt Henry Tavern - Como" in Como: the suburb is shown in the address anyway.
    if (suburb && name.toLowerCase().endsWith(" - " + suburb.toLowerCase())) name = name.slice(0, -suburb.length - 3);
    let street = titleCase(x.address);
    if (/^p\.? ?o\.? ?box/i.test(street)) street = ""; // a postal address is no help finding the bar
    const postcode = String(x.zipCode || "").trim();
    let mask = 0;
    alsoIds.forEach((id, i) => { if (id != null && ids.includes(id)) mask |= 1 << i; });
    venues.push([name, street, suburb, state, postcode, phone(x.phone, state, postcode),
      Math.round(lat * 1e5) / 1e5, Math.round(lon * 1e5) / 1e5, mask]);
  }
  if (venues.length < 100) throw new Error("Only " + venues.length + " venues found, so the feed has probably changed");
  venues.sort((a, b) => (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : a[6] - b[6])); // steady order, so snapshot diffs stay small
  return { fetched: new Date(now).toISOString(), also: ALSO, venues };
}

async function getJson(url) {
  const r = await fetch(url, { headers: { Accept: "application/json" }, signal: AbortSignal.timeout(25000) });
  if (!r.ok) throw new Error("HTTP " + r.status + " from " + new URL(url).pathname);
  return r.json();
}

async function load() {
  const q = "shop=" + encodeURIComponent(SHOP);
  const front = await getJson(BASE + "/front/data?" + q + "&lang=en");
  const tags = (front && front.tags) || [];
  if (!tags.length) throw new Error("The feed returned no beer tags");
  const locations = await getJson(BASE + "/locations?shopId=" + encodeURIComponent(tags[0].shopId) + "&" + q);
  if (!Array.isArray(locations)) throw new Error("The feed returned no venue list");
  return build(tags, locations, Date.now());
}

let memo = null; // { until: <ms>, body } - last good answer on this warm instance

module.exports = async (req, res) => {
  const now = Date.now();
  let body = memo && memo.until > now ? memo.body : null;
  if (!body) {
    try {
      body = await load();
      memo = { until: now + DAY * 1000, body };
    } catch (e) {
      console.error("pale-ale: " + e.message);
      if (memo) body = memo.body; // an old list beats none
    }
  }
  if (!body) {
    res.setHeader("Cache-Control", "no-store");
    res.status(502).json({ error: "The Coopers venue list could not be read just now." });
    return;
  }
  res.setHeader("Cache-Control", "public, max-age=3600, s-maxage=" + DAY + ", stale-while-revalidate=" + 7 * DAY);
  res.status(200).json(body);
};
module.exports.build = build;
module.exports.load = load;

if (require.main === module) {
  load().then(
    (body) => {
      process.stdout.write(JSON.stringify(body) + "\n");
      console.error(body.venues.length + " venues");
    },
    (e) => { console.error(e.message); process.exit(1); }
  );
}
