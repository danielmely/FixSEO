import express from "express";
import cors from "cors";
import crypto from "node:crypto";
import { analyze } from "./analyze.js";
import { generateFix } from "./fixes.js";
import { topState, startTopSchedule } from "./top.js";

const app = express();
app.set("trust proxy", 1); // Railway sits behind a proxy; needed for per-user rate limits
app.use(cors());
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

app.post("/analyze", async (req, res) => {
  try {
    const result = await analyze(req.body?.url);
    const scanId = crypto.randomUUID();
    scans.set(scanId, { at: Date.now(), result });
    const { context, ...publicResult } = result;
    res.json({ scanId, ...publicResult });
  } catch (e) {
    res.status(400).json({ error: e.message || "Couldn't scan that site" });
  }
});

app.post("/fix", async (req, res) => {
  try {
    const { scanId, checkId } = req.body || {};
    const scan = scans.get(scanId);
    if (!scan) return res.status(404).json({ error: "Scan expired. Run the scan again." });
    const check = scan.result.checks.find((c) => c.id === checkId);
    if (!check) return res.status(404).json({ error: "Unknown issue" });
    const fix = await generateFix(check, scan.result.context);
    res.json(fix);
  } catch (e) {
    res.status(500).json({ error: e.message || "Couldn't generate the fix" });
  }
});

const port = process.env.PORT || 3000;
app.listen(port, () => {
  console.log(`FixSEO server listening on ${port}`);
  if (process.env.DISABLE_TOP !== "1") startTopSchedule();
});
