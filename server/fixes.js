// Generates a fix for one check and VERIFIES it before it reaches the user:
//   1. Draft      - Claude writes the fix under strict rules (spec.js)
//   2. Validate   - our own code checks syntax, limits, safety rules and invented facts (validate.js)
//   3. Review     - a separate Claude pass hunts for anything that could break the site or mislead
// Problems found in step 2 or 3 are sent back for repair (up to 2 rounds). If it still can't pass,
// the code is WITHHELD and the user only gets safe, code-free guidance.
import { SPEC } from "./spec.js";
import { PLATFORMS } from "./platforms.js";
import { validateFix, findPlaceholders } from "./validate.js";

const MODEL = process.env.ANTHROPIC_MODEL || "claude-sonnet-5-5";
const BASE = process.env.ANTHROPIC_BASE_URL || "https://api.anthropic.com";
const DEADLINE_MS = 110000;
const MAX_REPAIRS = 2;

async function callClaude(prompt, { maxTokens = 3500, timeoutMs = 70000 } = {}) {
  if (!process.env.ANTHROPIC_API_KEY) throw new Error("Server is missing ANTHROPIC_API_KEY");
  const r = await fetch(`${BASE}/v1/messages`, {
    method: "POST",
    headers: { "x-api-key": process.env.ANTHROPIC_API_KEY, "anthropic-version": "2023-06-01", "content-type": "application/json" },
    body: JSON.stringify({ model: MODEL, max_tokens: maxTokens, messages: [{ role: "user", content: prompt }] }),
    signal: AbortSignal.timeout(timeoutMs),
  });
  if (!r.ok) throw new Error(`AI service error (${r.status})`);
  const data = await r.json();
  return data.content?.map((b) => b.text || "").join("") || "";
}

function extractJson(text) {
  const a = text.indexOf("{"), b = text.lastIndexOf("}");
  if (a < 0 || b <= a) return null;
  try { return JSON.parse(text.slice(a, b + 1)); } catch { return null; }
}

async function callJson(prompt, opts) {
  let text = await callClaude(prompt, opts);
  let j = extractJson(text);
  if (!j) {
    text = await callClaude(prompt + "\n\nYour previous answer was not valid JSON. Reply with ONLY the JSON object, no markdown fences, no commentary.", opts);
    j = extractJson(text);
  }
  if (!j) throw new Error("The AI returned an unreadable answer. Please try again.");
  return j;
}

const LANGS = { en: "English", es: "Spanish", fr: "French" };
const TX = {
  es: {
    v1: "Código válido: cada etiqueta está cerrada y cada atributo entre comillas",
    v2: "Nada inventado: sin teléfonos, correos, direcciones, enlaces ni valoraciones falsos",
    v3: "Revisión independiente: una segunda pasada buscó errores de sintaxis, conflictos con tus etiquetas actuales, datos inventados y ubicación incorrecta, y no encontró ninguno",
    backup: "Haz una copia de seguridad de tu sitio, o prueba esto en una copia de prueba, antes de cambiar nada. Si una página se ve mal después, deshaz el cambio.",
    replace: (n) => `Reemplaza cada elemento [REPLACE: ...] (${n}) con tus datos reales antes de publicar. No publiques los corchetes.`,
    withheld: "No pudimos verificar el código de esta solución con nuestro estándar de seguridad, así que no lo mostramos. La guía de abajo es segura de seguir manualmente.",
    nocode: "No se muestra código porque no pasó nuestras comprobaciones automáticas. Puedes intentarlo de nuevo en un momento.",
  },
  fr: {
    v1: "Code valide : chaque balise est fermée et chaque attribut est entre guillemets",
    v2: "Rien d'inventé : aucun faux numéro, e-mail, adresse, lien ou avis",
    v3: "Revue indépendante : une deuxième passe a cherché les erreurs de syntaxe, les conflits avec vos balises existantes, les données inventées et les mauvais emplacements, et n'en a trouvé aucun",
    backup: "Sauvegardez votre site, ou essayez d'abord sur une copie de test, avant de modifier quoi que ce soit. Si une page s'affiche mal ensuite, annulez la modification.",
    replace: (n) => `Remplacez chaque élément [REPLACE: ...] (${n}) par vos vraies informations avant de publier. Ne publiez pas les crochets.`,
    withheld: "Nous n'avons pas pu vérifier le code de ce correctif selon notre norme de sécurité, nous ne l'affichons donc pas. Les conseils ci-dessous peuvent être suivis manuellement en toute sécurité.",
    nocode: "Aucun code n'est affiché car il n'a pas passé nos vérifications automatiques. Vous pouvez réessayer dans un instant.",
  },
};

const SCHEMA = `{
 "summary": "one plain-English sentence on what this fixes and why",
 "whereToPut": "the exact location, e.g. 'Inside the <head> section of the page, just above </head>' (or 'not applicable' for steps-only fixes)",
 "language": "html | text | xml | none",
 "code": "the exact copy-and-paste snippet, or an empty string for steps-only fixes",
 "alternatives": ["optional plain-text alternatives (titles/descriptions only), otherwise []"],
 "steps": ["4 to 8 short steps (do NOT include numbers), written ONLY for the site type named in SITE TYPE. Each says exactly what to open, find, replace, paste and save, for a non-technical business owner"],
 "verify": ["2 to 4 ways to confirm the fix worked, e.g. view page source and search for it"],
 "warnings": ["anything the owner must watch out for"]
}`;

const RULES = `RULES (follow every one):
1. Use ONLY facts in PAGE FACTS. Never invent phone numbers, addresses, emails, prices, ratings, reviews, license numbers, years in business, awards or web addresses. Where a needed fact is unknown, write exactly [REPLACE: short description of what to fill in]. Use no other placeholder style.
2. The code must be complete and ready to paste: every tag closed, every attribute quoted, valid JSON (no comments, no trailing commas), no "..." and no sample or lorem text.
3. Never put several alternative versions inside "code". Alternatives go in "alternatives".
4. The steps must say clearly whether to REPLACE something that already exists (quote it from EXISTING HEAD TAGS when it is there) or ADD something new, so the page never ends up with duplicate tags.
5. Never output server configuration, redirect rules, or anything that could take a website offline.
6. Write the steps ONLY for the SITE TYPE given below. Never mention other platforms. Describe where to look in plain words and use phrases like "look for" when unsure; never invent exact menu names or buttons you are not sure exist. If this fix cannot be done on that site type, say so honestly in "warnings" and give the closest option.
7. Be accurate and honest. If something depends on the owner's setup, say so in "warnings".`;

function factsBlock(ctx) {
  return `PAGE FACTS
- Address of this page: ${ctx.url}
- Current title: ${ctx.title || "(none)"}
- Current meta description: ${ctx.metaDesc || "(none)"}
- Current H1: ${ctx.h1 || "(none)"} (${ctx.h1Count} H1 on page)
- Page language setting: ${ctx.htmlLang || "(none)"}
- Structured data types already on page: ${ctx.ldTypes.join(", ") || "none"}
- Images missing alt text: ${ctx.imagesMissingAlt.join(", ") || "none listed"}
- Visible text excerpt: ${ctx.snippet}

EXISTING HEAD TAGS ON THE PAGE
${ctx.headTags || "(none found)"}`;
}

function platformBlock(id) {
  const p = PLATFORMS[id] || PLATFORMS.other;
  return `SITE TYPE: ${p.name}\nGUIDANCE (general, not exact menu labels): ${p.hint}`;
}

function langRule(lang) {
  if (!lang || lang === "en") return "";
  return `LANGUAGE: Write "summary", "whereToPut", "steps", "verify", "warnings" and "alternatives" in ${LANGS[lang]}. Keep all code, HTML tags, attribute names, JSON keys and the literal word REPLACE in English; write the description inside [REPLACE: ...] in ${LANGS[lang]}.`;
}

const draftPrompt = (check, ctx, spec) => `You are a careful senior SEO engineer writing a fix for a small-business owner who is not technical. A mistake could break their website and their trust, so accuracy matters more than speed.

ISSUE: ${check.title}
WHAT WE FOUND: ${check.detail}
YOUR TASK: ${spec.task}
${spec.code ? "" : "This is a STEPS-ONLY fix: set code to an empty string and language to none."}

${factsBlock(ctx)}

${RULES}

${platformBlock(spec.platform)}

${langRule(spec.lang)}

Reply with ONLY a JSON object in this shape:
${SCHEMA}`;

const repairPrompt = (check, ctx, spec, prev, problems) => `${draftPrompt(check, ctx, spec)}

YOUR PREVIOUS ANSWER:
${JSON.stringify(prev)}

IT HAD THESE PROBLEMS, ALL OF WHICH MUST BE FIXED:
${problems.map((p, i) => `${i + 1}. ${p}`).join("\n")}

Write a corrected answer that fixes every problem and still follows every rule. Reply with ONLY the JSON object.`;

const reviewPrompt = (check, ctx, fix) => `You are a strict independent reviewer protecting a small-business owner from a broken website. Review the proposed fix below. Flag only REAL problems; if there are none, say ok.

Look for:
- Syntax errors or anything that could break the page when pasted (unclosed tags, bad quotes, invalid JSON).
- Duplicates or conflicts with EXISTING HEAD TAGS (for example adding a second title/description/canonical without telling the owner to replace the old one).
- Wrong placement (for example telling them to put head tags in the page body).
- Invented facts: phone numbers, addresses, emails, links, ratings, reviews, prices, years, claims that are not in PAGE FACTS and not marked [REPLACE: ...].
- Steps that are wrong, unsafe, skip an important step, or invent specific menu names or buttons that may not exist.
- Anything misleading or against Google's guidelines.

ISSUE: ${check.title}
${factsBlock(ctx)}

PROPOSED FIX (JSON):
${JSON.stringify(fix)}

Reply with ONLY JSON: {"ok": true|false, "problems": ["each real problem, specific and actionable"]}`;

function normalize(f) {
  const arr = (x) => (Array.isArray(x) ? x.map((s) => String(s).trim()).filter(Boolean) : []);
  let code = String(f.code || "").trim();
  code = code.replace(/^```[a-z]*\n?/i, "").replace(/\n?```$/, "").trim();
  return {
    summary: String(f.summary || "").trim(),
    whereToPut: String(f.whereToPut || f.where || "").trim(),
    language: String(f.language || "none"),
    code,
    alternatives: arr(f.alternatives),
    steps: arr(f.steps),
    verify: arr(f.verify),
    warnings: arr(f.warnings),
  };
}

// ---- Real progress tracking ----
// Expected duration of each kind of step is a rolling average of how long it ACTUALLY took on this server.
const avg = { draft: 14, review: 7, repair: 14 };
function learn(kind, secs) { avg[kind] = Math.round((avg[kind] * 0.7 + secs * 0.3) * 10) / 10; }

export class Tracker {
  constructor() { this.plan = ["draft", "review"]; this.i = 0; this.stepStart = Date.now(); this.doneSecs = 0; this.best = 0; this.label = "Writing your fix"; this.finished = false; }
  expected(kind) { return avg[kind]; }
  begin(kind, label) { this.label = label; this.stepStart = Date.now(); this.cur = kind; }
  end(kind) { const secs = (Date.now() - this.stepStart) / 1000; learn(kind, secs); this.doneSecs += secs; this.i++; }
  snapshot() {
    if (this.finished) return { percent: 100, etaSeconds: 0, label: "Done" };
    const total = this.plan.reduce((a, k) => a + this.expected(k), 0);
    const cur = this.plan[this.i];
    const inStep = Math.min((Date.now() - this.stepStart) / 1000, this.expected(cur) * 0.95);
    let done = this.plan.slice(0, this.i).reduce((a, k) => a + this.expected(k), 0) + inStep;
    let pct = Math.min(99, Math.round((done / total) * 100));
    this.best = Math.max(this.best, pct);
    const overrun = (Date.now() - this.stepStart) / 1000 > this.expected(cur);
    return { percent: this.best, etaSeconds: Math.max(overrun ? 3 : 1, Math.round(total - done)), label: this.label };
  }
}

export async function generateFix(check, ctx, tracker = new Tracker(), lang = "en", platform = "other") {
  if (!LANGS[lang]) lang = "en";
  if (!PLATFORMS[platform]) platform = "other";
  const tx = TX[lang];
  const spec = { ...(SPEC[check.id] || { code: false, task: "Explain exactly how to fix this issue, in steps only." }), lang, platform };
  const started = Date.now();
  const timeLeft = () => DEADLINE_MS - (Date.now() - started);

  tracker.begin("draft", "Writing your fix");
  let fix = normalize(await callJson(draftPrompt(check, ctx, spec)));
  tracker.end("draft");
  let verified = false, passed = [], problems = [], reviewed = false;

  for (let round = 0; round <= MAX_REPAIRS; round++) {
    if (timeLeft() < 15000) { problems = problems.length ? problems : ["Ran out of time while double-checking"]; break; }
    const v = validateFix(check.id, fix, ctx, ctx.url);
    passed = v.passed;
    problems = v.errors;
    if (v.ok) {
      tracker.label = "Double-checking for errors";
      tracker.begin("review", "Double-checking for errors");
      const review = await callJson(reviewPrompt(check, ctx, fix), { maxTokens: 1200, timeoutMs: Math.min(50000, timeLeft()) }).catch(() => null);
      tracker.end("review");
      reviewed = !!review;
      if (review && review.ok === true) { verified = true; problems = []; break; }
      problems = review?.problems?.length ? review.problems.map(String) : ["The independent review could not be completed"];
    }
    if (round === MAX_REPAIRS || timeLeft() < 40000) break;
    if (tracker.plan[tracker.i] === "review") tracker.plan.splice(tracker.i, 0, "repair");
    else tracker.plan.splice(tracker.i, 0, "repair", "review");
    tracker.begin("repair", "Fixing a problem we found");
    fix = normalize(await callJson(repairPrompt(check, ctx, spec, fix, problems), { timeoutMs: Math.min(70000, timeLeft()) }));
    tracker.end("repair");
  }

  const placeholders = findPlaceholders(fix.code);
  const warnings = [...fix.warnings];
  if (placeholders.length) warnings.unshift(tx ? tx.replace(placeholders.length) : `Replace every [REPLACE: ...] item (${placeholders.length}) with your real details before publishing. Do not publish the brackets.`);
  warnings.push(tx ? tx.backup : "Back up your site, or try this on a staging copy, before you change anything. If a page looks wrong afterwards, undo the change.");

  const base = { platform, checkId: check.id, title: check.title, pageUrl: ctx.url, language: fix.language, alternatives: fix.alternatives };

  if (verified) {
    return {
      ...base, verified: true,
      verification: tx ? [tx.v1, tx.v2, tx.v3] : [...passed, "Independent review: a second pass looked for syntax errors, conflicts with your existing tags, made-up facts and wrong placement, and found none"],
      problems: [], summary: fix.summary, where: fix.whereToPut, whereToPut: fix.whereToPut, code: fix.code,
      steps: fix.steps, platformSteps: [], verify: fix.verify, warnings, placeholders,
    };
  }
  // Could not verify: never show code that failed our checks.
  console.log(`Fix withheld for ${check.id} (${ctx.url}):`, problems.join(" | "), reviewed ? "(reviewed)" : "");
  return {
    ...base, verified: false, verification: [], problems,
    summary: tx ? tx.withheld : "We couldn't verify the code for this fix to our safety standard, so we aren't showing any code. The guidance below is safe to follow by hand.",
    where: "", whereToPut: "", code: "", alternatives: [],
    steps: fix.steps, platformSteps: [], verify: fix.verify,
    warnings: [tx ? tx.nocode : "No code is shown because it didn't pass our automatic checks. You can try again in a moment.", ...warnings.slice(placeholders.length ? 1 : 0)],
    placeholders: [],
  };
}
