// "Top Ranked": takes the most-visited sites on the internet (Tranco research list),
// scans each one with the FixSEO scorer, and ranks them by score. Refreshed every 24h.
import { analyze } from "./analyze.js";

const CANDIDATES = 200;   // sites scanned per refresh
const KEEP = 50;          // sites shown
const CONCURRENCY = 5;
const DAY = 24 * 60 * 60 * 1000;

// Fallback if the Tranco list can't be fetched.
const SEED = ["wikipedia.org","github.com","nytimes.com","bbc.com","cnn.com","medium.com","stackoverflow.com","mozilla.org",
  "apple.com","microsoft.com","amazon.com","ebay.com","etsy.com","walmart.com","target.com","bestbuy.com","homedepot.com","lowes.com",
  "shopify.com","wordpress.com","squarespace.com","wix.com","hubspot.com","salesforce.com","adobe.com","atlassian.com","slack.com",
  "zoom.us","dropbox.com","notion.so","canva.com","figma.com","stripe.com","paypal.com","nasa.gov","nih.gov","cdc.gov","who.int",
  "harvard.edu","mit.edu","stanford.edu","forbes.com","bloomberg.com","reuters.com","theguardian.com","washingtonpost.com","usatoday.com",
  "webmd.com","healthline.com","mayoclinic.org","imdb.com","spotify.com","netflix.com","twitch.tv","reddit.com","quora.com","yelp.com",
  "tripadvisor.com","booking.com","airbnb.com","expedia.com","zillow.com","realtor.com","indeed.com","glassdoor.com","linkedin.com",
  "udemy.com","coursera.org","khanacademy.org","duolingo.com","grammarly.com","semrush.com","moz.com","ahrefs.com","backlinko.com",
  "searchenginejournal.com","neilpatel.com","mailchimp.com","zendesk.com","intercom.com","digitalocean.com","cloudflare.com",
  "heroku.com","vercel.com","netlify.com","railway.app","nodejs.org","python.org","rust-lang.org","golang.org","php.net","w3.org"];

export const topState = { ready: false, running: false, updatedAt: null, scanned: 0, total: 0, source: "", sites: [] };

async function getDomains() {
  try {
    const meta = await (await fetch("https://tranco-list.eu/api/lists/date/latest", { signal: AbortSignal.timeout(15000) })).json();
    const id = meta.list_id;
    const csv = await (await fetch(`https://tranco-list.eu/download/${id}/${CANDIDATES}`, { signal: AbortSignal.timeout(30000) })).text();
    const rows = csv.trim().split("\n").map((l) => l.trim().split(",")).filter((r) => r[1]);
    if (rows.length > 20) return { source: "Tranco top sites", domains: rows.map((r) => ({ domain: r[1], trancoRank: Number(r[0]) })) };
  } catch (e) {
    console.log("Tranco fetch failed, using fallback list:", e.message);
  }
  return { source: "Built-in popular sites list", domains: SEED.map((d, i) => ({ domain: d, trancoRank: null })) };
}

const rankScore = (c) => Math.round((c.onpage.score + c.technical.score + c.offpage.score) / 3);

function publish(found, done) {
  const sorted = [...found]
    .sort((a, b) => b.score - a.score || (a.trancoRank ?? 1e9) - (b.trancoRank ?? 1e9))
    .slice(0, KEEP)
    .map((s, i) => ({ ...s, rank: i + 1 }));
  topState.sites = sorted;
  if (done) { topState.ready = true; topState.updatedAt = new Date().toISOString(); }
}

export async function refreshTop() {
  if (topState.running) return;
  topState.running = true;
  try {
    const { source, domains } = await getDomains();
    topState.source = source; topState.total = domains.length; topState.scanned = 0;
    const found = [];
    let i = 0;
    const worker = async () => {
      while (i < domains.length) {
        const d = domains[i++];
        try {
          const r = await analyze(d.domain);
          // skip error pages and non-page hosts (APIs, CDNs, etc.)
          if (r.httpStatus < 400 && r.context.title) {
            found.push({ domain: d.domain, trancoRank: d.trancoRank, url: r.url, score: rankScore(r.categories), overall: r.overall, categories: r.categories });
          }
        } catch { /* unreachable or blocked: skip */ }
        topState.scanned++;
        if (topState.scanned % 10 === 0) publish(found, false);
      }
    };
    await Promise.all(Array.from({ length: CONCURRENCY }, worker));
    publish(found, true);
    console.log(`Top list refreshed: ${found.length} sites scored`);
  } catch (e) {
    console.log("Top refresh failed:", e.message);
  } finally {
    topState.running = false;
  }
}

export function startTopSchedule() {
  setTimeout(refreshTop, 5000);
  setInterval(refreshTop, DAY).unref();
}
