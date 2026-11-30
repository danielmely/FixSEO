// Multi-page scanning: scans the homepage plus up to a few other pages and combines the results
// into one site score, with per-page scores and "which pages need this fix" details.
import { analyze, getText } from "./analyze.js";
import { INFO } from "./info.js";

// Checks about the business/site as a whole: passing on ANY page counts (e.g. the phone number
// only needs to be on the contact page). Everything else is averaged across pages.
const SITEWIDE = new Set([
  "https", "robots", "sitemap", "local_schema", "phone", "tel_link", "address", "maps", "hours",
  "reviews", "service_area", "social_links", "same_as", "outbound",
]);

const SKIP_EXT = /\.(jpe?g|png|gif|svg|webp|avif|pdf|zip|mp[34]|css|js|json|xml|ico|docx?|xlsx?|pptx?)$/i;
const SKIP_PATH = /(login|log-in|signin|sign-in|register|signup|cart|checkout|wp-admin|wp-login|logout|privacy|terms|cookie|account)/i;

const pathOf = (u) => { try { const x = new URL(u); return (x.pathname + x.search) || "/"; } catch { return u; } };
const sameSite = (a, b) => a.replace(/^www\./, "") === b.replace(/^www\./, "");

function clean(href, base) {
  try {
    const u = new URL(href, base);
    if (!/^https?:$/.test(u.protocol) || !sameSite(u.hostname, new URL(base).hostname)) return null;
    u.hash = ""; u.search = "";
    if (SKIP_EXT.test(u.pathname) || SKIP_PATH.test(u.pathname)) return null;
    let p = u.pathname.replace(/\/+$/, "");
    return u.origin + (p || "/");
  } catch { return null; }
}

async function discover(home, max) {
  const base = home.url;
  const homeKey = clean(base, base);
  const out = [];
  const seen = new Set([homeKey]);
  const add = (h) => { const c = clean(h, base); if (c && !seen.has(c)) { seen.add(c); out.push(c); } };
  // Links from the homepage first (these are usually the main navigation)...
  for (const h of home.internalHrefs || []) add(h);
  // ...then pages listed in the sitemap.
  if (out.length < max - 1) {
    const xml = await getText(new URL("/sitemap.xml", base).href);
    if (xml) for (const m of xml.matchAll(/<loc>\s*([^<\s]+)\s*<\/loc>/g)) add(m[1]);
  }
  return out.slice(0, Math.max(0, max - 1));
}

async function pool(items, size, fn) {
  const results = new Array(items.length);
  let i = 0;
  await Promise.all(Array.from({ length: Math.min(size, items.length) }, async () => {
    while (i < items.length) {
      const idx = i++;
      try { results[idx] = await fn(items[idx]); } catch { results[idx] = null; }
    }
  }));
  return results;
}

function category(checks) {
  const out = {};
  for (const cat of ["onpage", "technical", "offpage", "local"]) {
    const list = checks.filter((c) => c.category === cat);
    const max = list.reduce((s, c) => s + c.max, 0);
    const pts = list.reduce((s, c) => s + c.points, 0);
    out[cat] = { score: max ? Math.round((pts / max) * 100) : 0 };
  }
  return out;
}

export async function analyzeSite(input, { maxPages = 6 } = {}) {
  const home = await analyze(input);
  let pages = [home];
  if (maxPages > 1) {
    const urls = await discover(home, maxPages);
    const more = await pool(urls, 3, (u) => analyze(u));
    pages = pages.concat(more.filter((p) => p && p.httpStatus < 400 && p.context.title));
  }
  const n = pages.length;

  const checks = home.checks.map((hc) => {
    if (hc.max === 0) return { ...hc };                      // info-only checks
    const per = pages.map((p) => ({ page: p, c: p.checks.find((c) => c.id === hc.id) })).filter((x) => x.c);
    if (n === 1) return { ...hc, failingPages: hc.status === "pass" ? [] : [home.url] };

    let points, status, detail;
    const failing = per.filter((x) => x.c.status !== "pass");
    if (SITEWIDE.has(hc.id)) {
      const best = per.reduce((a, b) => (b.c.points > a.c.points ? b : a));
      points = best.c.points;
      status = best.c.status;
      detail = best.c.detail + (status === "pass" && best.page !== home ? ` (found on ${pathOf(best.page.url)})` : "");
      return { ...hc, points, status, detail, failingPages: status === "pass" ? [] : [home.url] };
    }
    points = Math.round(per.reduce((s, x) => s + x.c.points, 0) / per.length);
    const ratio = hc.max ? points / hc.max : 1;
    status = failing.length === 0 ? "pass" : ratio <= 0.01 ? "fail" : "warn";
    if (failing.length === 0) {
      detail = `All ${per.length} pages pass.`;
    } else {
      const paths = failing.map((x) => pathOf(x.page.url));
      const shown = paths.slice(0, 3).join(", ") + (paths.length > 3 ? ` +${paths.length - 3} more` : "");
      detail = `${failing[0].c.detail} (${failing.length} of ${per.length} pages: ${shown})`;
    }
    return { ...hc, points, status, detail, failingPages: failing.map((x) => x.page.url) };
  });

  // attach the plain-English "what it is / why it matters" text to every check
  for (const c of checks) Object.assign(c, INFO[c.id] || {});

  const categories = category(checks);
  const overall = Math.round(Object.values(categories).reduce((s, c) => s + c.score, 0) / 4);
  return {
    url: home.url,
    httpStatus: home.httpStatus,
    overall,
    categories,
    checks,
    pagesScanned: n,
    pages: pages.map((p) => ({ url: p.url, path: pathOf(p.url), overall: p.overall, categories: p.categories })),
    contexts: Object.fromEntries(pages.map((p) => [p.url, p.context])),
  };
}

// Compare two scans (you vs. a competitor): which checks they win, which you win.
export function compareScans(a, b) {
  const frac = (c) => (c.max ? c.points / c.max : 1);
  const behind = [], ahead = [];
  for (const ca of a.checks) {
    if (ca.max === 0) continue;
    const cb = b.checks.find((c) => c.id === ca.id);
    if (!cb) continue;
    const d = frac(cb) - frac(ca);
    const row = { id: ca.id, category: ca.category, title: ca.title, you: ca.status, them: cb.status, youDetail: ca.detail, themDetail: cb.detail, weight: Math.round(Math.abs(d) * ca.max) };
    if (d > 0.2) behind.push(row);
    else if (d < -0.2) ahead.push(row);
  }
  behind.sort((x, y) => y.weight - x.weight);
  ahead.sort((x, y) => y.weight - x.weight);
  const diff = {};
  for (const k of ["onpage", "technical", "offpage", "local"]) diff[k] = a.categories[k].score - b.categories[k].score;
  return { overallDiff: a.overall - b.overall, categoryDiff: diff, behind, ahead };
}
