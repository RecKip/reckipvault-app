// RecKip — create a wallet pass for a business card.
//
// POST { "cardId": "<uuid>", "platform": "apple" | "google" }
//   apple  → { url }  short-lived link to a signed .pkpass (open it on iPhone/Mac to add)
//   google → { url }  https://pay.google.com/gp/v/save/<jwt>
//
// The caller's JWT is used to read the card, so RLS decides who may create a pass.
//
// Secrets (supabase secrets set ...):
//   APPLE_PASS_TYPE_ID, APPLE_TEAM_ID, APPLE_ORG_NAME,
//   APPLE_PASS_CERT_PEM, APPLE_PASS_KEY_PEM, [APPLE_PASS_KEY_PASSPHRASE], APPLE_WWDR_PEM
//   GOOGLE_ISSUER_ID, GOOGLE_SA_EMAIL, GOOGLE_SA_PRIVATE_KEY, [GOOGLE_ORIGINS=https://app.example.com]
import { createClient } from "npm:@supabase/supabase-js@2";
import {
  type AppleConfig,
  type BusinessCard,
  buildApplePass,
  buildGoogleClass,
  buildGoogleObject,
  type GoogleConfig,
  googleAccessToken,
  signGoogleSaveJwt,
} from "../_shared/wallet.ts";
import { DEFAULT_ICONS } from "../_shared/default_icons.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const env = (k: string) => Deno.env.get(k) ?? "";
// PEMs stored in secrets often have literal "\n"
const pem = (k: string) => env(k).replace(/\\n/g, "\n");

const admin = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Use POST" }, 405);

  let body: { cardId?: string; platform?: string };
  try {
    body = await req.json();
  } catch {
    return json({ error: "Invalid JSON" }, 400);
  }
  if (!body.cardId || !["apple", "google"].includes(body.platform ?? "")) {
    return json({ error: "Send cardId and platform (apple or google)" }, 400);
  }

  // Read the card as the caller (RLS applies).
  const asUser = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), {
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
  });
  const { data: card, error } = await asUser.from("business_cards").select("*").eq("id", body.cardId).maybeSingle();
  if (error) return json({ error: error.message }, 400);
  if (!card) return json({ error: "Card not found" }, 404);

  try {
    const logo = await loadLogo(card.logo_path);
    if (body.platform === "apple") return json({ url: await applePass(card as BusinessCard, logo) });
    return json({ url: await googlePass(card as BusinessCard, card.logo_path) });
  } catch (e) {
    console.error(e);
    return json({ error: e instanceof Error ? e.message : String(e) }, 500);
  }
});

async function loadLogo(path?: string | null): Promise<Uint8Array | null> {
  if (!path) return null;
  const { data } = await admin.storage.from("vault").download(path);
  return data ? new Uint8Array(await data.arrayBuffer()) : null;
}

async function applePass(card: BusinessCard, logo: Uint8Array | null): Promise<string> {
  const cfg: AppleConfig = {
    passTypeIdentifier: env("APPLE_PASS_TYPE_ID"),
    teamIdentifier: env("APPLE_TEAM_ID"),
    organizationName: env("APPLE_ORG_NAME") || "RecKip",
    signerCertPem: pem("APPLE_PASS_CERT_PEM"),
    signerKeyPem: pem("APPLE_PASS_KEY_PEM"),
    signerKeyPassphrase: env("APPLE_PASS_KEY_PASSPHRASE") || undefined,
    wwdrCertPem: pem("APPLE_WWDR_PEM"),
  };
  if (!cfg.passTypeIdentifier || !cfg.signerCertPem) throw new Error("Apple Wallet isn't configured on the server yet");

  const images: Record<string, Uint8Array> = { ...DEFAULT_ICONS };
  if (logo) {
    images["logo.png"] = logo; // Wallet scales it into the 160×50 logo slot
    images["logo@2x.png"] = logo;
  }
  const bytes = await buildApplePass(card, cfg, images);

  const path = `${card.profile_id}/cards/${card.id}.pkpass`;
  const up = await admin.storage.from("vault").upload(path, bytes, {
    contentType: "application/vnd.apple.pkpass",
    upsert: true,
  });
  if (up.error) throw up.error;
  const signed = await admin.storage.from("vault").createSignedUrl(path, 300);
  if (signed.error) throw signed.error;
  return signed.data.signedUrl;
}

async function googlePass(card: BusinessCard, logoPath?: string | null): Promise<string> {
  const cfg: GoogleConfig = {
    issuerId: env("GOOGLE_ISSUER_ID"),
    serviceAccountEmail: env("GOOGLE_SA_EMAIL"),
    privateKeyPem: pem("GOOGLE_SA_PRIVATE_KEY"),
  };
  if (!cfg.issuerId || !cfg.privateKeyPem) throw new Error("Google Wallet isn't configured on the server yet");

  // Google fetches the logo itself, so it needs a reachable URL (valid ~1 year).
  let logoUrl: string | undefined;
  if (logoPath) {
    const s = await admin.storage.from("vault").createSignedUrl(logoPath, 60 * 60 * 24 * 365);
    logoUrl = s.data?.signedUrl;
  }

  const token = await googleAccessToken(cfg);
  const api = "https://walletobjects.googleapis.com/walletobjects/v1";
  const headers = { Authorization: `Bearer ${token}`, "Content-Type": "application/json" };

  // Class: create once (409 = already exists).
  const cls = await fetch(`${api}/genericClass`, { method: "POST", headers, body: JSON.stringify(buildGoogleClass(cfg)) });
  if (!cls.ok && cls.status !== 409) throw new Error(`Google class: ${await cls.text()}`);

  // Object: create, or update it so saved passes refresh on the phone.
  const obj = buildGoogleObject(card, cfg, logoUrl);
  let res = await fetch(`${api}/genericObject`, { method: "POST", headers, body: JSON.stringify(obj) });
  if (res.status === 409) {
    res = await fetch(`${api}/genericObject/${encodeURIComponent(obj.id as string)}`, {
      method: "PUT",
      headers,
      body: JSON.stringify(obj),
    });
  }
  if (!res.ok) throw new Error(`Google object: ${await res.text()}`);

  const origins = env("GOOGLE_ORIGINS").split(",").map((s) => s.trim()).filter(Boolean);
  const jwt = await signGoogleSaveJwt(obj.id as string, cfg, origins);
  return `https://pay.google.com/gp/v/save/${jwt}`;
}
