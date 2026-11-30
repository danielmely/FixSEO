// Scans a URL and scores it across the 4 SEO categories.
// Each check: { id, category, title, status: pass|warn|fail|info, points, max, detail }
import * as cheerio from "cheerio";
import dns from "node:dns/promises";
import net from "node:net";

const UA = "Mozilla/5.0 (compatible; FixSEOBot/1.0)";

export function normalizeUrl(input) {
  let u = String(input || "").trim();
  if (!u) throw new Error("Enter a website address");
  if (!/^https?:\/\//i.test(u)) u = "https://" + u;
  const url = new URL(u);
  if (!url.hostname.includes(".")) throw new Error("That doesn't look like a website address");
  return url;
}

function isPrivateIp(ip) {
  if (net.isIPv4(ip)) {
    const [a, b] = ip.split(".").map(Number);
    return a === 10 || a === 127 || a === 0 || (a === 169 && b === 254) ||
      (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168);
  }
  const l = ip.toLowerCase();
  return l === "::1" || l.startsWith("fc") || l.startsWith("fd") || l.startsWith("fe80");
}

// Block requests to private/internal addresses (SSRF protection).
async function assertPublic(url) {
  if (process.env.ALLOW_PRIVATE === "1") return;
  const addrs = await dns.lookup(url.hostname, { all: true });
  if (addrs.some((a) => isPrivateIp(a.address))) throw new Error("That address isn't allowed");
}

async function get(url, timeoutMs = 15000) {
  await assertPublic(url);
  const start = Date.now();
  const res = await fetch(url, {
    redirect: "follow",
    headers: { "user-agent": UA, accept: "text/html,*/*" },
    signal: AbortSignal.timeout(timeoutMs),
  });
  const text = await res.text();
  return { res, text, ms: Date.now() - start };
}

const existsCache = new Map(); // url -> {at, ok}; avoids re-checking robots/sitemap for every page of a site
async function exists(url) {
  const key = String(url);
  const hit = existsCache.get(key);
  if (hit && Date.now() - hit.at < 60000) return hit.ok;
  const ok = await existsUncached(url);
  existsCache.set(key, { at: Date.now(), ok });
  return ok;
}

// Fetch a small text file (e.g. sitemap.xml) from a public address; null on failure.
export async function getText(url) {
  try {
    await assertPublic(new URL(url));
    const r = await fetch(url, { headers: { "user-agent": UA }, signal: AbortSignal.timeout(8000) });
    return r.ok ? (await r.text()).slice(0, 500000) : null;
  } catch {
    return null;
  }
}

async function existsUncached(url) {
  try {
    await assertPublic(url);
    const r = await fetch(url, {
      headers: { "user-agent": UA },
      signal: AbortSignal.timeout(8000),
    });
    const body = r.ok ? (await r.text()).slice(0, 2000) : "";
    return r.ok && !/<html/i.test(body);
  } catch {
    return false;
  }
}

function check(category, id, title, ok, warn, max, detailPass, detailFail) {
  // ok=true → full points; warn=true → half; else 0
  const status = ok ? "pass" : warn ? "warn" : "fail";
  const points = ok ? max : warn ? Math.round(max / 2) : 0;
  return { id, category, title, status, points, max, detail: ok ? detailPass : detailFail };
}

function jsonLd($) {
  const out = [];
  $('script[type="application/ld+json"]').each((_, el) => {
    try {
      const j = JSON.parse($(el).contents().text());
      const arr = Array.isArray(j) ? j : j["@graph"] ? j["@graph"] : [j];
      out.push(...arr);
    } catch {}
  });
  return out;
}

const typeOf = (n) => [].concat(n?.["@type"] || []).map(String);

export async function analyze(input) {
  const url = normalizeUrl(input);
  const { res, text: html, ms } = await get(url);
  const finalUrl = new URL(res.url);
  const origin = finalUrl.origin;
  const $ = cheerio.load(html);

  const bodyText = $("body").clone().find("script,style,noscript").remove().end().find("p,div,li,h1,h2,h3,h4,h5,h6,br,td,a,span,section,article,footer,header").append(" ").end().text().replace(/\s+/g, " ").trim();
  const words = bodyText ? bodyText.split(" ").length : 0;
  const title = $("title").first().text().trim();
  const metaDesc = $('meta[name="description"]').attr("content")?.trim() || "";
  const h1s = $("h1").map((_, e) => $(e).text().trim()).get();
  const h2s = $("h2").length;
  const imgs = $("img").toArray();
  const imgsNoAlt = imgs.filter((i) => !($(i).attr("alt") || "").trim());
  const links = $("a[href]").toArray().map((a) => $(a).attr("href"));
  let internal = 0, external = 0;
  const externalHosts = new Set();
  const internalHrefs = [];
  for (const h of links) {
    try {
      const u = new URL(h, finalUrl);
      if (!/^https?:$/.test(u.protocol)) continue;
      if (u.hostname === finalUrl.hostname) { internal++; u.hash = ""; internalHrefs.push(u.href); }
      else { external++; externalHosts.add(u.hostname.replace(/^www\./, "")); }
    } catch {}
  }
  const ld = jsonLd($);
  const ldTypes = ld.flatMap(typeOf);
  const [robots, sitemap] = await Promise.all([
    exists(new URL("/robots.txt", origin)),
    exists(new URL("/sitemap.xml", origin)),
  ]);

  const checks = [];
  const C = "onpage";
  checks.push(check(C, "title", "Page title", title.length >= 30 && title.length <= 60, title.length > 0, 10,
    `Title is ${title.length} characters.`, !title ? "No <title> tag found." : `Title is ${title.length} characters; aim for 30–60.`));
  checks.push(check(C, "meta_description", "Meta description", metaDesc.length >= 70 && metaDesc.length <= 160, metaDesc.length > 0, 10,
    `Description is ${metaDesc.length} characters.`, !metaDesc ? "No meta description." : `Description is ${metaDesc.length} characters; aim for 70–160.`));
  checks.push(check(C, "h1", "Single H1 heading", h1s.length === 1, h1s.length > 1, 10,
    `H1: "${h1s[0]}"`, h1s.length === 0 ? "No H1 heading on the page." : `${h1s.length} H1 headings; use exactly one.`));
  checks.push(check(C, "subheadings", "Subheadings (H2)", h2s >= 2, h2s === 1, 5,
    `${h2s} H2 headings.`, `Only ${h2s} H2 heading(s); structure content with 2+.`));
  const altCov = imgs.length ? 1 - imgsNoAlt.length / imgs.length : 1;
  checks.push(check(C, "image_alt", "Image alt text", altCov === 1, altCov >= 0.7, 10,
    imgs.length ? "All images have alt text." : "No images found.", `${imgsNoAlt.length} of ${imgs.length} images are missing alt text.`));
  checks.push(check(C, "content_length", "Content length", words >= 300, words >= 150, 10,
    `About ${words} words.`, `Only about ${words} words; pages with 300+ words rank better.`));
  checks.push(check(C, "internal_links", "Internal links", internal >= 3, internal >= 1, 5,
    `${internal} internal links.`, `${internal} internal links; link to other pages on your site.`));
  const canonical = $('link[rel="canonical"]').attr("href");
  checks.push(check(C, "canonical", "Canonical tag", !!canonical, false, 5, "Canonical URL set.", "No canonical tag."));

  const T = "technical";
  checks.push(check(T, "https", "Secure (HTTPS)", finalUrl.protocol === "https:", false, 10, "Site uses HTTPS.", "Site is not served over HTTPS."));
  checks.push(check(T, "speed", "Server response time", ms < 1000, ms < 2500, 10, `Loaded in ${ms} ms.`, `Loaded in ${ms} ms; aim for under 1000 ms.`));
  checks.push(check(T, "viewport", "Mobile viewport", !!$('meta[name="viewport"]').attr("content"), false, 10, "Mobile viewport set.", "No viewport meta tag; page may not be mobile-friendly."));
  checks.push(check(T, "robots", "robots.txt", robots, false, 5, "robots.txt found.", "No robots.txt file."));
  checks.push(check(T, "sitemap", "XML sitemap", sitemap, false, 10, "sitemap.xml found.", "No sitemap.xml found."));
  const robotsMeta = ($('meta[name="robots"]').attr("content") || "").toLowerCase();
  checks.push(check(T, "noindex", "Indexable by Google", !robotsMeta.includes("noindex"), false, 10, "Page can be indexed.", "Page is set to noindex; Google will skip it."));
  checks.push(check(T, "structured_data", "Structured data (schema)", ld.length > 0, false, 5, `Found: ${ldTypes.join(", ") || "yes"}.`, "No JSON-LD structured data."));
  const mixed = $("[src^='http://'],link[href^='http://']").length;
  checks.push(check(T, "mixed_content", "No mixed content", finalUrl.protocol !== "https:" || mixed === 0, mixed < 3, 5, "No insecure resources.", `${mixed} resources load over http://.`));
  checks.push(check(T, "lang", "Language declared", !!$("html").attr("lang"), false, 5, "html lang attribute set.", "No lang attribute on <html>."));

  const O = "offpage";
  const og = ["og:title", "og:description", "og:image"].filter((p) => $(`meta[property="${p}"]`).attr("content"));
  checks.push(check(O, "open_graph", "Open Graph tags", og.length === 3, og.length > 0, 10, "Social share tags complete.", `Missing Open Graph tags (${3 - og.length} of 3).`));
  checks.push(check(O, "twitter_card", "Twitter/X card", !!$('meta[name="twitter:card"]').attr("content"), false, 5, "Twitter card set.", "No twitter:card tag."));
  const socials = ["facebook.com", "instagram.com", "linkedin.com", "youtube.com", "x.com", "twitter.com", "tiktok.com", "pinterest.com"]
    .filter((s) => [...externalHosts].some((h) => h.endsWith(s)));
  checks.push(check(O, "social_links", "Social profile links", socials.length >= 2, socials.length === 1, 10,
    `Links to: ${socials.join(", ")}.`, socials.length ? "Only one social profile linked." : "No links to social profiles."));
  const sameAs = ld.some((n) => n?.sameAs);
  checks.push(check(O, "same_as", "Profiles tied to schema", sameAs, false, 5, "Schema sameAs links present.", "No sameAs links in structured data."));
  checks.push(check(O, "outbound", "Links to trusted sources", externalHosts.size >= 2, externalHosts.size === 1, 5,
    `Links to ${externalHosts.size} other sites.`, "Few outbound links to other credible sites."));
  // Backlinks need a paid data source (Ahrefs/Moz/Semrush). Reported but not scored.
  checks.push({ id: "backlinks", category: O, title: "Backlinks", status: "info", points: 0, max: 0,
    detail: "Backlink counts need a paid data provider and aren't included in the score yet." });

  const L = "local";
  const bodyLower = bodyText.toLowerCase();
  const phone = /(\+?1[\s.-]?)?\(?\d{3}\)?[\s.-]\d{3}[\s.-]\d{4}/.test(bodyText);
  const hasLocalSchema = ldTypes.some((t) => /LocalBusiness|Plumber|Electrician|RoofingContractor|GeneralContractor|Store|Restaurant|HomeAndConstructionBusiness|ProfessionalService/.test(t));
  checks.push(check(L, "local_schema", "LocalBusiness schema", hasLocalSchema, ldTypes.includes("Organization"), 20,
    "LocalBusiness structured data found.", "No LocalBusiness structured data."));
  checks.push(check(L, "phone", "Phone number on page", phone, false, 10, "Phone number visible.", "No phone number found in page text."));
  checks.push(check(L, "tel_link", "Tap-to-call link", $("a[href^='tel:']").length > 0, false, 10, "tel: link present.", "No tap-to-call (tel:) link."));
  const addr = /\b\d{1,5}\s+[A-Za-z0-9.\s]{3,30}\s(st|street|ave|avenue|rd|road|blvd|boulevard|dr|drive|ln|lane|way|ct|court|hwy|highway)\b/i.test(bodyText) || ld.some((n) => n?.address);
  checks.push(check(L, "address", "Business address", addr, false, 15, "Address found.", "No street address found on the page."));
  const maps = $("iframe[src*='google.com/maps'],a[href*='google.com/maps'],a[href*='maps.app.goo.gl'],a[href*='g.page']").length > 0;
  checks.push(check(L, "maps", "Google Maps / profile link", maps, false, 10, "Maps or Google profile link found.", "No Google Maps embed or Business Profile link."));
  const hours = ld.some((n) => n?.openingHours || n?.openingHoursSpecification) || /\b(mon|monday)\b.{0,40}\d\s?(am|pm)/i.test(bodyText);
  checks.push(check(L, "hours", "Business hours", hours, false, 10, "Hours listed.", "No business hours found."));
  const reviews = ld.some((n) => n?.aggregateRating || n?.review) || /testimonial|reviews?\b/.test(bodyLower);
  checks.push(check(L, "reviews", "Reviews / testimonials", reviews, false, 10, "Reviews or testimonials present.", "No reviews or testimonials on the page."));
  const city = /\b(serving|service area|located in|proudly serving)\b/.test(bodyLower);
  checks.push(check(L, "service_area", "Service area mentioned", city, false, 15, "Service area mentioned.", "No service area or location wording found."));

  const categories = {};
  for (const cat of ["onpage", "technical", "offpage", "local"]) {
    const list = checks.filter((c) => c.category === cat);
    const max = list.reduce((s, c) => s + c.max, 0);
    const pts = list.reduce((s, c) => s + c.points, 0);
    categories[cat] = { score: max ? Math.round((pts / max) * 100) : 0 };
  }
  const overall = Math.round(Object.values(categories).reduce((s, c) => s + c.score, 0) / 4);

  // the page's existing head tags (so fixes can say exactly what to replace) and the full visible text
  // (used only to verify that generated code doesn't invent facts)
  const headTags = $('title,meta[name="description"],meta[name="viewport"],meta[name="robots"],link[rel="canonical"],meta[property^="og:"],meta[name^="twitter:"],script[type="application/ld+json"]')
    .toArray().map((e) => $.html(e)).join("\n").slice(0, 3500);
  const context = {
    headTags, factsText: bodyText.slice(0, 20000), htmlLang: $("html").attr("lang") || "",
    url: finalUrl.href, title, metaDesc, h1: h1s[0] || "", h1Count: h1s.length,
    snippet: bodyText.slice(0, 1500), imagesMissingAlt: imgsNoAlt.slice(0, 8).map((i) => $(i).attr("src") || ""),
    ldTypes, wordCount: words,
  };
  return { url: finalUrl.href, httpStatus: res.status, overall, categories, checks, context, internalHrefs };
}
