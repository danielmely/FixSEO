// Automatic checks run on every generated fix BEFORE it is shown to a user.
// Anything that fails here is sent back for repair; if it still can't pass, the code is withheld.
import { SPEC } from "./spec.js";

const VOID = new Set(["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"]);
const RAW = new Set(["script", "style"]);
const PLACEHOLDER = /\[REPLACE:[^\]\n]{2,80}\]/g;
const PH_TEST = /\[REPLACE:[^\]\n]{2,80}\]/;
const BAD_PLACEHOLDER = /\[(?!REPLACE:)[A-Z][A-Z0-9 _\-]{2,}\]|X{4,}|YOUR[_ -](?:PHONE|ADDRESS|BUSINESS|NAME|WEBSITE|URL|EMAIL)|lorem ipsum|\bTODO\b|example\.(?:com|org)|yourwebsite|yourdomain/i;

const ALLOWED_HOSTS = [
  "schema.org", "w3.org", "sitemaps.org", "google.com", "g.page", "goo.gl", "facebook.com", "instagram.com",
  "linkedin.com", "youtube.com", "x.com", "twitter.com", "tiktok.com", "pinterest.com", "nextdoor.com", "yelp.com",
];

const hostOf = (u) => { try { return new URL(u).hostname.replace(/^www\./, ""); } catch { return ""; } };

// ---------- markup (HTML / XML) well-formedness ----------
export function checkMarkup(src, { xml = false } = {}) {
  const errors = [];
  let s = src.replace(/<!--[\s\S]*?-->/g, "").replace(/<\?xml[\s\S]*?\?>/g, "");
  const stack = [];
  const re = /<(\/?)([a-zA-Z][\w:.-]*)([^<>]*?)(\/?)>/g;
  let last = 0, m;
  let rest = "";
  while ((m = re.exec(s))) {
    rest += s.slice(last, m.index);
    last = re.lastIndex;
    const [, closing, nameRaw, attrs, selfClose] = m;
    const name = xml ? nameRaw : nameRaw.toLowerCase();
    if (closing) {
      if (stack.length === 0) errors.push(`Unexpected closing tag </${name}>`);
      else if (stack[stack.length - 1] !== name) {
        errors.push(`Closing tag </${name}> doesn't match the open <${stack[stack.length - 1]}>`);
        const i = stack.lastIndexOf(name);
        if (i >= 0) stack.length = i; // recover
      } else stack.pop();
      continue;
    }
    // attributes must be well formed: name, name=value, name="value" or name='value'
    const left = attrs.replace(/\s+([^\s"'=<>\/]+)(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'=<>`]+))?/g, "").trim();
    if (left) errors.push(`Malformed attributes in <${name}> (check quotes): ${left.slice(0, 40)}`);
    if (!xml && VOID.has(name)) continue;
    if (selfClose) continue;
    if (!xml && RAW.has(name)) {
      // skip raw text until the matching close tag
      const close = new RegExp(`</${name}\\s*>`, "i");
      const rem = s.slice(last);
      const cm = close.exec(rem);
      if (!cm) { errors.push(`<${name}> is never closed`); break; }
      last += cm.index + cm[0].length;
      re.lastIndex = last;
      continue;
    }
    stack.push(name);
  }
  rest += s.slice(last);
  if (stack.length) errors.push(`Unclosed tag(s): ${stack.map((t) => `<${t}>`).join(", ")}`);
  if (/<\/?[a-zA-Z!]/.test(rest)) errors.push("A tag is incomplete (missing a closing >)");
  return errors;
}

function tags(code, name) {
  return [...code.matchAll(new RegExp(`<${name}\\b[^>]*>`, "gi"))].map((m) => m[0]);
}
function attr(tag, name) {
  const m = new RegExp(`\\b${name}\\s*=\\s*(?:"([^"]*)"|'([^']*)')`, "i").exec(tag);
  return m ? (m[1] ?? m[2]) : null;
}
function jsonLdBlocks(code) {
  return [...code.matchAll(/<script\b[^>]*type\s*=\s*["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script>/gi)].map((m) => m[1].trim());
}

// ---------- facts lint: nothing invented ----------
export function lintFacts(code, ctx, pageUrl) {
  const errors = [];
  const facts = ctx.factsText || "";
  const factDigits = facts.replace(/\D/g, "");
  const noUrls = code.replace(/https?:\/\/[^\s"'<>)]+/g, " ");

  // URLs
  const pageHost = hostOf(pageUrl || ctx.url);
  for (const u of code.matchAll(/https?:\/\/[^\s"'<>)\]]+/g)) {
    const h = hostOf(u[0].replace(PLACEHOLDER, "x"));
    if (!h) continue;
    const ok = h === pageHost || ALLOWED_HOSTS.some((a) => h === a || h.endsWith("." + a)) || facts.includes(h);
    if (!ok) errors.push(`Contains a web address we can't confirm is yours: ${h}`);
  }
  // phone-looking numbers
  for (const p of noUrls.replace(PLACEHOLDER, " ").matchAll(/\+?\(?\d{3}\)?[\s.-]?\d{3}[\s.-]?\d{4}/g)) {
    const d = p[0].replace(/\D/g, "");
    if (!factDigits.includes(d)) errors.push(`Contains a phone number that isn't on your page: ${p[0]}`);
  }
  // emails
  for (const e of code.replace(PLACEHOLDER, " ").matchAll(/[\w.+-]+@[\w-]+\.[\w.-]+/g)) {
    if (!facts.toLowerCase().includes(e[0].toLowerCase())) errors.push(`Contains an email address that isn't on your page: ${e[0]}`);
  }
  // invented ratings
  if (/"(?:ratingValue|reviewCount|ratingCount)"\s*:\s*"?\d/.test(code)) errors.push("Contains made-up review ratings or counts");
  // placeholders must use the [REPLACE: ...] style only
  if (BAD_PLACEHOLDER.test(code)) errors.push("Contains an unfinished placeholder or sample text (use [REPLACE: what to fill in] only)");
  if (/^\s*\.\.\.\s*$/m.test(code)) errors.push('Contains "..." where code is missing');
  return errors;
}

// ---------- per-check structural rules ----------
function structural(id, code, ctx, pageUrl, passed) {
  const errs = [];
  const pageHost = hostOf(pageUrl || ctx.url);
  const spec = SPEC[id] || {};
  const lang = spec.lang;

  if (lang === "html" && !["lang"].includes(id)) {
    const e = checkMarkup(code);
    if (e.length) errs.push(...e); else passed.push("Valid HTML: every tag is closed and every attribute is quoted");
  }

  const one = (arr, label) => { if (arr.length !== 1) errs.push(`Expected exactly one ${label}, found ${arr.length}`); return arr.length === 1; };

  switch (id) {
    case "title": {
      const t = [...code.matchAll(/<title[^>]*>([\s\S]*?)<\/title>/gi)];
      if (one(t, "<title> tag")) {
        const len = t[0][1].trim().length;
        if (len < 30 || len > 60) errs.push(`Title is ${len} characters (must be 30–60)`);
        else passed.push(`Title length is ${len} characters (Google shows about 60)`);
      }
      break;
    }
    case "meta_description": {
      const t = tags(code, "meta").filter((x) => /name\s*=\s*["']description["']/i.test(x));
      if (one(t, 'meta description tag')) {
        const len = (attr(t[0], "content") || "").length;
        if (len < 70 || len > 160) errs.push(`Description is ${len} characters (must be 70–160)`);
        else passed.push(`Description length is ${len} characters (target 70–160)`);
      }
      break;
    }
    case "h1": {
      if (one(tags(code, "h1"), "<h1> heading")) passed.push("Exactly one H1 heading");
      break;
    }
    case "subheadings": {
      if (tags(code, "h2").length < 2) errs.push("Needs at least two <h2> headings");
      else if (tags(code, "h1").length) errs.push("Subheading snippet must not contain an <h1>");
      else passed.push("Contains two or more H2 subheadings and no extra H1");
      break;
    }
    case "image_alt": {
      const imgs = tags(code, "img");
      if (!imgs.length) errs.push("No <img> tags provided");
      for (const i of imgs) {
        const alt = attr(i, "alt");
        if (!alt || !alt.trim()) errs.push("An image is missing alt text");
        else if (alt.length > 125) errs.push("Alt text is too long (keep under 125 characters)");
        if (!attr(i, "src")) errs.push("An image is missing its src");
      }
      if (!errs.length) passed.push(`Alt text present and under 125 characters on all ${imgs.length} image(s)`);
      break;
    }
    case "canonical": {
      const t = tags(code, "link").filter((x) => /rel\s*=\s*["']canonical["']/i.test(x));
      if (one(t, 'canonical link')) {
        const href = attr(t[0], "href") || "";
        if (!/^https:\/\//i.test(href)) errs.push("Canonical address must be a full https:// URL");
        else if (hostOf(href) !== pageHost) errs.push("Canonical address must be on your own domain");
        else passed.push("Canonical URL is a full address on your own domain");
      }
      break;
    }
    case "viewport": {
      const t = tags(code, "meta").filter((x) => /name\s*=\s*["']viewport["']/i.test(x));
      if (one(t, "viewport tag") && !/^width=device-width,\s*initial-scale=1(\.0)?$/i.test(attr(t[0], "content") || "")) errs.push('Viewport must be "width=device-width, initial-scale=1"');
      else if (t.length === 1) passed.push("Standard mobile viewport setting");
      break;
    }
    case "lang": {
      const m = /<html\b[^>]*\blang\s*=\s*"([^"]+)"[^>]*>/i.exec(code);
      if (!m || !/^[a-z]{2,3}(-[A-Za-z0-9]{2,8})*$/.test(m[1])) errs.push('Needs a valid <html lang="xx"> tag, such as lang="en"');
      else passed.push(`Valid language code "${m[1]}"`);
      break;
    }
    case "structured_data":
    case "local_schema":
    case "same_as":
    case "reviews": {
      const blocks = jsonLdBlocks(code);
      if (id !== "reviews" && !blocks.length) { errs.push("Needs a <script type=\"application/ld+json\"> block"); break; }
      for (const b of blocks) {
        let j;
        try { j = JSON.parse(b); } catch (e) { errs.push(`JSON-LD isn't valid JSON: ${e.message}`); continue; }
        const nodes = Array.isArray(j) ? j : j["@graph"] ? j["@graph"] : [j];
        if (!/^https?:\/\/schema\.org\/?$/.test(String(Array.isArray(j) ? nodes[0]?.["@context"] : j["@context"]))) errs.push('JSON-LD needs "@context": "https://schema.org"');
        for (const n of nodes) {
          if (!n["@type"]) errs.push('Every JSON-LD item needs an "@type"');
          if (id === "local_schema") {
            const types = [].concat(n["@type"] || []);
            if (!types.some((t) => /LocalBusiness|Plumber|Electrician|RoofingContractor|GeneralContractor|HomeAndConstructionBusiness|Store|Restaurant|ProfessionalService|HVACBusiness|Locksmith|MovingCompany|AutoRepair|Dentist|Attorney|RealEstateAgent/.test(t))) errs.push("LocalBusiness schema needs a local business @type");
            if (!n.name) errs.push('LocalBusiness schema needs a "name"');
            if (!n.address || typeof n.address !== "object") errs.push('LocalBusiness schema needs an "address" object');
            if (!n.telephone) errs.push('LocalBusiness schema needs a "telephone"');
          }
          if (id === "same_as" && !(Array.isArray(n.sameAs) && n.sameAs.length && n.sameAs.every((u) => typeof u === "string" && /^https:\/\//.test(u)))) errs.push('"sameAs" must be a list of https:// profile URLs');
        }
      }
      if (blocks.length && !errs.length) passed.push("Structured data parsed successfully as valid JSON-LD with the required fields");
      break;
    }
    case "open_graph": {
      const metas = tags(code, "meta");
      for (const p of ["og:title", "og:description", "og:image", "og:url", "og:type"]) {
        const f = metas.filter((x) => attr(x, "property") === p);
        if (f.length !== 1 || !(attr(f[0], "content") || "").trim()) errs.push(`Needs exactly one ${p} tag with content`);
      }
      if (!errs.length) passed.push("All five Open Graph tags present once each");
      break;
    }
    case "twitter_card": {
      const f = tags(code, "meta").filter((x) => attr(x, "name") === "twitter:card");
      if (f.length !== 1 || !/^(summary|summary_large_image)$/.test(attr(f[0], "content") || "")) errs.push('Needs one twitter:card tag set to "summary" or "summary_large_image"');
      else passed.push("Valid Twitter/X card tag");
      break;
    }
    case "tel_link": {
      const a = tags(code, "a").filter((x) => /href\s*=\s*["']tel:/i.test(x));
      if (!a.length) errs.push('Needs an <a href="tel:..."> link');
      for (const x of a) {
        const v = (attr(x, "href") || "").slice(4).replace(PLACEHOLDER, "");
        if (v && !/^\+?[\d\-().\s]*$/.test(v)) errs.push("Phone link must contain only digits");
      }
      if (!errs.length) passed.push("Phone link uses a valid tel: format");
      break;
    }
    case "maps": {
      const f = tags(code, "iframe");
      for (const i of f) {
        if (!/^https:\/\/www\.google\.com\/maps\//.test(attr(i, "src") || "")) errs.push("Map embed must come from https://www.google.com/maps/");
        if (!(attr(i, "title") || "").trim()) errs.push("Map embed needs a title attribute (for accessibility)");
      }
      if (f.length && !errs.length) passed.push("Map embed uses Google's official address and has a title");
      break;
    }
    case "robots": {
      const lines = code.split(/\r?\n/).map((l) => l.trim());
      let hasAgent = false;
      for (const l of lines) {
        if (!l || l.startsWith("#")) continue;
        if (!/^(User-agent|Allow|Disallow|Sitemap|Crawl-delay):\s*\S*/i.test(l)) { errs.push(`Not a valid robots.txt line: "${l.slice(0, 40)}"`); continue; }
        if (/^User-agent:/i.test(l)) hasAgent = true;
        if (/^Disallow:\s*\/\s*$/i.test(l)) errs.push('"Disallow: /" would hide your entire site from Google');
        if (/^Sitemap:/i.test(l) && !/^Sitemap:\s*https?:\/\//i.test(l)) errs.push("Sitemap line needs a full https:// address");
      }
      if (!hasAgent) errs.push("robots.txt needs a User-agent line");
      if (!errs.length) passed.push("Valid robots.txt lines, and it does not block your site");
      break;
    }
    case "sitemap": {
      const e = checkMarkup(code, { xml: true });
      if (e.length) errs.push(...e);
      else {
        if (!/<urlset\b[^>]*xmlns\s*=\s*"http:\/\/www\.sitemaps\.org\/schemas\/sitemap\/0\.9"/.test(code)) errs.push("Sitemap needs the standard <urlset xmlns=...> root");
        const locs = [...code.matchAll(/<loc>\s*([^<]*?)\s*<\/loc>/g)].map((m) => m[1]);
        if (!locs.length) errs.push("Sitemap needs at least one <loc>");
        for (const l of locs) {
          const l2 = l.replace(PLACEHOLDER, "x");
          if (!/^https:\/\//.test(l2) || (!PH_TEST.test(l) && hostOf(l2) !== pageHost)) errs.push(`Sitemap address must be a full https:// URL on your domain: ${l}`);
        }
        if (!errs.length) passed.push("Valid sitemap XML on your own domain");
      }
      break;
    }
    default: break;
  }
  return errs;
}

export function validateFix(checkId, fix, ctx, pageUrl) {
  const spec = SPEC[checkId] || { code: false };
  const errors = [];
  const passed = [];
  const code = fix.code || "";

  if (!spec.code) {
    if (code.trim()) errors.push("This fix must not include code (it is steps-only to keep your site safe)");
    else passed.push("Steps-only fix: nothing to paste, so nothing that can break your code");
    return { ok: errors.length === 0, errors, passed };
  }
  if (!code.trim()) errors.push("No code was provided");
  else {
    errors.push(...structural(checkId, code, ctx, pageUrl, passed));
    const f = lintFacts(code, ctx, pageUrl);
    errors.push(...f);
    if (!f.length) passed.push("Nothing invented: no made-up phone numbers, emails, addresses, links or ratings");
    const ph = [...code.matchAll(PLACEHOLDER)];
    if (ph.length) passed.push(`${new Set(ph.map((m) => m[0])).size} item(s) you must fill in are clearly marked`);
  }
  if (!Array.isArray(fix.steps) || fix.steps.length < 3) errors.push("Step-by-step guide must have at least 3 steps");
  if (!(fix.whereToPut||fix.where) || (fix.whereToPut||fix.where).length < 10) errors.push("Must say exactly where to put the code");
  return { ok: errors.length === 0, errors, passed };
}

export function findPlaceholders(code) {
  return [...new Set([...(code || "").matchAll(PLACEHOLDER)].map((m) => m[0]))];
}
