import express from "express";
import cors from "cors";
import crypto from "node:crypto";
import { analyzeSite, compareScans } from "./site.js";
import { generateFix, Tracker } from "./fixes.js";
import { PLATFORMS } from "./platforms.js";
import { mountAuth } from "./auth.js";
import { topState, startTopSchedule } from "./top.js";

const app = express();
app.set("trust proxy", 1); // Railway sits behind a proxy; needed for per-user rate limits
app.use(cors());
mountAuth(app);   // /auth/apple, /sync, /account (has its own larger body limit)
app.use(express.json({ limit: "100kb" }));

// Keep recent scans in memory so /fix can reuse the page context.
const scans = new Map();
const TTL = 30 * 60 * 1000;
setInterval(() => {
  const now = Date.now();
  for (const [k, v] of scans) if (now - v.at > TTL) scans.delete(k);
}, 60 * 1000).unref();

// Basic per-IP rate limit (30 requests / 10 min).
const hits = new Map();
app.use((req, res, next) => {
  if (req.path.startsWith("/fix/status/")) return next();   // progress polling is cheap
  const ip = req.ip;
  const now = Date.now();
  const arr = (hits.get(ip) || []).filter((t) => now - t < 10 * 60 * 1000);
  if (arr.length >= 30) return res.status(429).json({ error: "Too many requests. Try again in a few minutes." });
  arr.push(now);
  hits.set(ip, arr);
  next();
});

app.use(express.static(new URL("./public", import.meta.url).pathname));
app.get("/health", (_, res) => res.json({ ok: true }));

// Top 50 sites by FixSEO score (scanned from the most-visited sites list, refreshed daily)
app.get("/top", (_, res) => res.json(topState));

const clampPages = (n) => Math.min(8, Math.max(1, Number(n) || 6));

function storeScan(result) {
  const scanId = crypto.randomUUID();
  scans.set(scanId, { at: Date.now(), result });
  const { contexts, ...publicResult } = result;
  return { scanId, ...publicResult };
}

app.post("/analyze", async (req, res) => {
  try {
    const result = await analyzeSite(req.body?.url, { maxPages: clampPages(req.body?.maxPages) });
    res.json(storeScan(result));
  } catch (e) {
    res.status(400).json({ error: e.message || "Couldn't scan that site" });
  }
});

// Compare your site against a competitor
app.post("/compare", async (req, res) => {
  try {
    const { urlA, urlB } = req.body || {};
    const [a, b] = await Promise.all([
      analyzeSite(urlA, { maxPages: 4 }),
      analyzeSite(urlB, { maxPages: 4 }),
    ]);
    res.json({ a: storeScan(a), b: storeScan(b), compare: compareScans(a, b) });
  } catch (e) {
    res.status(400).json({ error: e.message || "Couldn't compare those sites" });
  }
});

const fixCache = new Map();
const jobs = new Map();   // jobId -> { tracker, done, result, error }
setInterval(() => { for (const [k, j] of jobs) if (Date.now() - j.created > 15 * 60 * 1000) jobs.delete(k); }, 60000).unref();

// Starts a fix in the background and returns a job id to poll for REAL progress.
app.post("/fix/start", (req, res) => {
  const { scanId, checkId, pageUrl, lang, platform: plat } = req.body || {};
  const P = Object.hasOwn(PLATFORMS, plat) ? plat : "other";
  const scan = scans.get(scanId);
  if (!scan) return res.status(404).json({ error: "Scan expired. Run the scan again." });
  const check = scan.result.checks.find((c) => c.id === checkId);
  if (!check) return res.status(404).json({ error: "Unknown issue" });
  const target = pageUrl && scan.result.contexts[pageUrl] ? pageUrl : (check.failingPages?.[0] || scan.result.url);
  const ctx = scan.result.contexts[target] || scan.result.contexts[scan.result.url];
  const L = ["es", "fr"].includes(lang) ? lang : "en";
  const key = `${scanId}|${checkId}|${ctx.url}|${L}|${P}`;
  const id = crypto.randomUUID();
  const job = { created: Date.now(), tracker: new Tracker(), done: false };
  jobs.set(id, job);
  const cached = fixCache.get(key);
  if (cached) { job.done = true; job.tracker.finished = true; job.result = { ...cached, pageUrl: ctx.url }; }
  else generateFix(check, ctx, job.tracker, L, P).then((fix) => {
    if (fix.verified) fixCache.set(key, fix);
    job.result = { ...fix, pageUrl: ctx.url };
  }).catch((e) => { job.error = e.message || "Couldn't generate the fix"; })
    .finally(() => { job.done = true; job.tracker.finished = !job.error; });
  res.json({ jobId: id });
});

app.get("/fix/status/:id", (req, res) => {
  const job = jobs.get(req.params.id);
  if (!job) return res.status(404).json({ error: "This fix expired. Tap Fix again." });
  const snap = job.tracker.snapshot();
  res.json({ ...snap, done: job.done, error: job.error || null, result: job.done && !job.error ? job.result : null });
});
app.post("/fix", async (req, res) => {
  try {
    const { scanId, checkId, pageUrl } = req.body || {};
    const scan = scans.get(scanId);
    if (!scan) return res.status(404).json({ error: "Scan expired. Run the scan again." });
    const check = scan.result.checks.find((c) => c.id === checkId);
    if (!check) return res.status(404).json({ error: "Unknown issue" });
    // Fix the page you pick, otherwise the first page that has this problem
    const target = pageUrl && scan.result.contexts[pageUrl] ? pageUrl : (check.failingPages?.[0] || scan.result.url);
    const ctx = scan.result.contexts[target] || scan.result.contexts[scan.result.url];
    const key = `${scanId}|${checkId}|${ctx.url}`;
    let fix = fixCache.get(key);
    if (!fix) { fix = await generateFix(check, ctx); if (fix.verified) fixCache.set(key, fix); }
    res.json({ ...fix, pageUrl: ctx.url });
  } catch (e) {
    res.status(500).json({ error: e.message || "Couldn't generate the fix" });
  }
});

const port = process.env.PORT || 3000;
app.listen(port, () => {
  console.log(`FixSEO server listening on ${port}`);
  if (process.env.DISABLE_TOP !== "1") startTopSchedule();
});
