// Sign in with Apple + cloud sync of a user's saved data.
// Setup (Railway): set APPLE_AUDIENCE to your app's Bundle ID. Add a Volume mounted at /data and set DATA_DIR=/data,
// otherwise saved accounts are lost whenever the server redeploys.
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import express from "express";

const DATA_DIR = process.env.DATA_DIR || path.join(process.cwd(), "data");
const USERS_DIR = path.join(DATA_DIR, "users");
const JWKS_URL = process.env.APPLE_JWKS_URL || "https://appleid.apple.com/auth/keys";
const MAX_BYTES = 3 * 1024 * 1024;
const SESSION_DAYS = 180;

fs.mkdirSync(USERS_DIR, { recursive: true });

// ---- session secret (persisted next to the data so sessions survive restarts) ----
function loadSecret() {
  if (process.env.SESSION_SECRET) return process.env.SESSION_SECRET;
  const f = path.join(DATA_DIR, "session.key");
  try { return fs.readFileSync(f, "utf8"); } catch {}
  const s = crypto.randomBytes(32).toString("hex");
  try { fs.writeFileSync(f, s, { mode: 0o600 }); } catch {}
  return s;
}
const SECRET = loadSecret();

const b64u = (buf) => Buffer.from(buf).toString("base64url");
const sha = (s) => crypto.createHash("sha256").update(s).digest("hex");

export function makeSession(sub) {
  const body = b64u(JSON.stringify({ sub, exp: Date.now() + SESSION_DAYS * 86400000 }));
  const sig = crypto.createHmac("sha256", SECRET).update(body).digest("base64url");
  return `v1.${body}.${sig}`;
}

export function readSession(token) {
  const [v, body, sig] = String(token || "").split(".");
  if (v !== "v1" || !body || !sig) return null;
  const good = crypto.createHmac("sha256", SECRET).update(body).digest("base64url");
  const a = Buffer.from(sig), b = Buffer.from(good);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) return null;
  try {
    const p = JSON.parse(Buffer.from(body, "base64url").toString());
    return p.exp > Date.now() && p.sub ? p : null;
  } catch { return null; }
}

// ---- Apple identity token verification ----
let jwks = { at: 0, keys: [] };
async function getKeys(force = false) {
  if (!force && Date.now() - jwks.at < 3600000 && jwks.keys.length) return jwks.keys;
  const r = await fetch(JWKS_URL, { signal: AbortSignal.timeout(10000) });
  if (!r.ok) throw new Error("Couldn't reach Apple to verify your sign-in");
  jwks = { at: Date.now(), keys: (await r.json()).keys || [] };
  return jwks.keys;
}

export async function verifyAppleToken(idToken, rawNonce) {
  const parts = String(idToken || "").split(".");
  if (parts.length !== 3) throw new Error("Invalid sign-in token");
  const header = JSON.parse(Buffer.from(parts[0], "base64url").toString());
  const claims = JSON.parse(Buffer.from(parts[1], "base64url").toString());
  if (header.alg !== "RS256") throw new Error("Invalid sign-in token");

  let key = (await getKeys()).find((k) => k.kid === header.kid);
  if (!key) key = (await getKeys(true)).find((k) => k.kid === header.kid);   // Apple rotated keys
  if (!key) throw new Error("Invalid sign-in token");
  const ok = crypto.verify("RSA-SHA256", Buffer.from(`${parts[0]}.${parts[1]}`), crypto.createPublicKey({ key, format: "jwk" }), Buffer.from(parts[2], "base64url"));
  if (!ok) throw new Error("Invalid sign-in token");

  const audiences = (process.env.APPLE_AUDIENCE || "").split(",").map((s) => s.trim()).filter(Boolean);
  if (!audiences.length) throw new Error("Sign in isn't set up on the server yet (APPLE_AUDIENCE is missing)");
  if (claims.iss !== "https://appleid.apple.com") throw new Error("Invalid sign-in token");
  if (!audiences.includes(claims.aud)) throw new Error("This sign-in is for a different app");
  if (!claims.exp || claims.exp * 1000 < Date.now()) throw new Error("Sign-in expired. Please try again.");
  if (claims.nonce) {
    if (!rawNonce || (claims.nonce !== rawNonce && claims.nonce !== sha(rawNonce))) throw new Error("Sign-in could not be verified");
  }
  if (!claims.sub) throw new Error("Invalid sign-in token");
  return { sub: claims.sub, email: claims.email || null };
}

// ---- storage ----
const fileFor = (sub) => path.join(USERS_DIR, sha(sub) + ".json");
function loadUser(sub) { try { return JSON.parse(fs.readFileSync(fileFor(sub), "utf8")); } catch { return null; } }
function saveUser(sub, rec) {
  const f = fileFor(sub), tmp = f + ".tmp";
  fs.writeFileSync(tmp, JSON.stringify(rec), { mode: 0o600 });
  fs.renameSync(tmp, f);   // atomic: a crash never leaves a half-written file
}

// ---- routes ----
const hits = new Map();
function limited(req, res, next) {
  const now = Date.now();
  const arr = (hits.get(req.ip) || []).filter((t) => now - t < 10 * 60 * 1000);
  if (arr.length >= 40) return res.status(429).json({ error: "Too many requests. Try again in a few minutes." });
  arr.push(now); hits.set(req.ip, arr); next();
}

function requireUser(req, res, next) {
  const p = readSession((req.headers.authorization || "").replace(/^Bearer /, ""));
  if (!p) return res.status(401).json({ error: "Please sign in again." });
  req.sub = p.sub; next();
}

export function mountAuth(app) {
  const json = express.json({ limit: "3mb" });

  app.post("/auth/apple", limited, json, async (req, res) => {
    try {
      const { identityToken, nonce } = req.body || {};
      const { sub, email } = await verifyAppleToken(identityToken, nonce);
      let rec = loadUser(sub);
      if (!rec) { rec = { sub, email, createdAt: Date.now(), updatedAt: 0, data: null }; saveUser(sub, rec); }
      res.json({ session: makeSession(sub), hasData: !!rec.data, updatedAt: rec.updatedAt });
    } catch (e) {
      res.status(401).json({ error: e.message || "Sign-in failed" });
    }
  });

  app.get("/sync", limited, requireUser, (req, res) => {
    const rec = loadUser(req.sub);
    if (!rec) return res.status(404).json({ error: "Account not found" });
    res.json({ data: rec.data, updatedAt: rec.updatedAt });
  });

  app.put("/sync", limited, json, requireUser, (req, res) => {
    const rec = loadUser(req.sub);
    if (!rec) return res.status(404).json({ error: "Account not found" });
    const data = req.body?.data;
    if (!data || typeof data !== "object" || Array.isArray(data)) return res.status(400).json({ error: "Nothing to save" });
    if (Buffer.byteLength(JSON.stringify(data)) > MAX_BYTES) return res.status(413).json({ error: "Your saved data is too large to sync" });
    rec.data = data; rec.updatedAt = Date.now();
    saveUser(req.sub, rec);
    res.json({ updatedAt: rec.updatedAt });
  });

  // App Store rule: apps that create accounts must let people delete them.
  app.delete("/account", limited, requireUser, (req, res) => {
    try { fs.unlinkSync(fileFor(req.sub)); } catch {}
    res.json({ ok: true });
  });
}
