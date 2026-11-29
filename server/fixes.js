// Generates copy/paste fixes for a failed check using the Claude API.
const MODEL = process.env.ANTHROPIC_MODEL || "claude-sonnet-5-5";

const GUIDE = {
  title: "Write 3 title tag options, 50-60 characters each, matching the page's real topic. Return as HTML <title> tags.",
  meta_description: "Write 2 meta description options, 130-155 characters each, with a clear call to action. Return as HTML <meta> tags.",
  h1: "Say which heading should be the single H1 and suggest wording. Give the corrected HTML.",
  subheadings: "Suggest 3-4 H2 headings that structure this page's content. Return HTML.",
  image_alt: "Write concise, descriptive alt text for each listed image (infer from filename). Return <img> alt attributes.",
  content_length: "Give an outline of 3-4 sections to add, with a short draft paragraph for each, relevant to this page's topic.",
  internal_links: "Suggest 3-5 internal links (anchor text + what page it should point to) that fit this site.",
  canonical: "Give the exact <link rel=\"canonical\"> tag for this page.",
  https: "Explain in plain steps how to enable HTTPS (free certificate via host or Let's Encrypt) and redirect http to https.",
  speed: "Give the 4-5 most likely fixes for slow response time (caching, image compression, CDN, hosting), in plain steps.",
  viewport: "Give the exact <meta name=\"viewport\"> tag and where to place it.",
  robots: "Give a safe starter robots.txt that references the sitemap.",
  sitemap: "Explain how to generate a sitemap.xml and give a minimal example for this site.",
  noindex: "Explain how to find and remove the noindex tag (meta tag or X-Robots-Tag header).",
  structured_data: "Write complete JSON-LD for this page (Organization or WebSite, using the facts known). Use placeholders in [BRACKETS] for unknown details.",
  mixed_content: "Explain how to find insecure http:// resources and change them to https://.",
  lang: "Give the corrected <html lang=\"en\"> tag.",
  open_graph: "Write the full set of Open Graph meta tags (og:title, og:description, og:image, og:url, og:type) for this page.",
  twitter_card: "Write the Twitter/X card meta tags for this page.",
  social_links: "Give HTML for a footer social-links block with placeholders for the profile URLs, plus which profiles to create first.",
  same_as: "Give a JSON-LD snippet with sameAs linking the business's social profiles (placeholders in [BRACKETS]).",
  outbound: "Suggest 3 types of authoritative sources worth linking to from this page and sample anchor text.",
  local_schema: "Write complete LocalBusiness JSON-LD (name, address, telephone, openingHours, areaServed, url) using known facts; placeholders in [BRACKETS] for unknowns.",
  phone: "Give HTML to show the phone number prominently in the header and footer.",
  tel_link: "Give the HTML for a tap-to-call link: <a href=\"tel:...\">.",
  address: "Give HTML for a footer address block with the schema.org microdata, placeholders in [BRACKETS].",
  maps: "Explain how to embed a Google Map and link the Google Business Profile, with the HTML iframe using placeholders.",
  hours: "Give an HTML hours block and the matching openingHoursSpecification JSON-LD with placeholders.",
  reviews: "Give HTML for a testimonials section plus AggregateRating JSON-LD guidance (only for real reviews), with placeholders.",
  service_area: "Write a short 'Areas we serve' paragraph and heading with placeholders for cities, plus where to place it.",
};

export async function generateFix(check, ctx) {
  if (!process.env.ANTHROPIC_API_KEY) throw new Error("Server is missing ANTHROPIC_API_KEY");
  const guide = GUIDE[check.id] || "Explain exactly how to fix this issue, with code if relevant.";

  const prompt = `You are an SEO expert helping a small business owner fix their website.

Issue: ${check.title}
Problem found: ${check.detail}
Task: ${guide}

Page facts:
- URL: ${ctx.url}
- Current title: ${ctx.title || "(none)"}
- Current meta description: ${ctx.metaDesc || "(none)"}
- Current H1: ${ctx.h1 || "(none)"}
- Schema types present: ${ctx.ldTypes.join(", ") || "none"}
- Images missing alt: ${ctx.imagesMissingAlt.join(", ") || "n/a"}
- Page text excerpt: ${ctx.snippet}

Never invent facts like phone numbers, addresses, or reviews. Use [PLACEHOLDERS] for anything unknown.

Respond with ONLY JSON, no markdown fences:
{"summary": "one plain-English sentence on why this matters",
 "steps": ["short step 1", "short step 2"],
 "code": "the exact copy/paste snippet, or empty string if none",
 "where": "where to paste it (e.g. 'inside <head>')"}`;

  const r = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: {
      "x-api-key": process.env.ANTHROPIC_API_KEY,
      "anthropic-version": "2023-06-01",
      "content-type": "application/json",
    },
    body: JSON.stringify({ model: MODEL, max_tokens: 1500, messages: [{ role: "user", content: prompt }] }),
    signal: AbortSignal.timeout(60000),
  });
  if (!r.ok) throw new Error(`AI service error (${r.status})`);
  const data = await r.json();
  const text = data.content?.map((b) => b.text || "").join("") || "";
  const json = text.slice(text.indexOf("{"), text.lastIndexOf("}") + 1);
  try {
    const f = JSON.parse(json);
    return { checkId: check.id, title: check.title, summary: f.summary || "", steps: f.steps || [], code: f.code || "", where: f.where || "" };
  } catch {
    return { checkId: check.id, title: check.title, summary: "", steps: [text.trim()], code: "", where: "" };
  }
}
