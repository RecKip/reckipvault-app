// RecKip — Wallet pass builders (pure functions, no I/O).
//  • buildVCard          → vCard 3.0 text (also used for the QR code)
//  • buildApplePass      → signed .pkpass (zip) for Apple Wallet
//  • buildGoogleObject   → Google Wallet GenericObject JSON
//  • signGoogleSaveJwt   → "Add to Google Wallet" JWT
import forge from "npm:node-forge@1.3.1";
import { zipSync } from "npm:fflate@0.8.2";
import { importPKCS8, SignJWT } from "npm:jose@5.9.6";

export interface BusinessCard {
  id: string;
  profile_id: string;
  label: string;
  full_name: string;
  job_title?: string | null;
  company?: string | null;
  department?: string | null;
  phone?: string | null;
  mobile?: string | null;
  email?: string | null;
  website?: string | null;
  address?: string | null;
  linkedin?: string | null;
  tagline?: string | null;
  theme_color: string;
  text_color: string;
  pass_serial: string;
}

const has = (v?: string | null): v is string => !!v && v.trim().length > 0;

// ---------------------------------------------------------------- vCard
function esc(v: string): string {
  return v.replace(/\\/g, "\\\\").replace(/\n/g, "\\n").replace(/([,;])/g, "\\$1");
}

export function buildVCard(c: BusinessCard): string {
  const parts = c.full_name.trim().split(/\s+/);
  const last = parts.length > 1 ? parts[parts.length - 1] : "";
  const first = parts.length > 1 ? parts.slice(0, -1).join(" ") : parts[0];
  const lines = [
    "BEGIN:VCARD",
    "VERSION:3.0",
    `N:${esc(last)};${esc(first)};;;`,
    `FN:${esc(c.full_name.trim())}`,
  ];
  if (has(c.company)) lines.push(`ORG:${esc(c.company)}${has(c.department) ? ";" + esc(c.department) : ""}`);
  if (has(c.job_title)) lines.push(`TITLE:${esc(c.job_title)}`);
  if (has(c.mobile)) lines.push(`TEL;TYPE=CELL:${c.mobile.trim()}`);
  if (has(c.phone)) lines.push(`TEL;TYPE=WORK,VOICE:${c.phone.trim()}`);
  if (has(c.email)) lines.push(`EMAIL;TYPE=INTERNET,WORK:${c.email.trim()}`);
  if (has(c.website)) lines.push(`URL:${c.website.trim()}`);
  if (has(c.linkedin)) lines.push(`X-SOCIALPROFILE;TYPE=linkedin:${c.linkedin.trim()}`);
  if (has(c.address)) lines.push(`ADR;TYPE=WORK:;;${esc(c.address.trim())};;;;`);
  lines.push("END:VCARD");
  return lines.join("\r\n");
}

// ---------------------------------------------------------------- Apple
export interface AppleConfig {
  passTypeIdentifier: string; // pass.com.integrow.reckip.card
  teamIdentifier: string; // 10-char Apple team id
  organizationName: string; // shown on the lock screen
  signerCertPem: string; // Pass Type ID certificate (PEM)
  signerKeyPem: string; // its private key (PEM)
  signerKeyPassphrase?: string;
  wwdrCertPem: string; // Apple WWDR G4 intermediate (PEM)
}

export interface PassImages {
  [fileName: string]: Uint8Array; // icon.png (required), icon@2x.png, logo.png, logo@2x.png, thumbnail.png...
}

function rgb(hex: string): string {
  const h = hex.replace("#", "");
  const n = parseInt(h.length === 3 ? h.split("").map((x) => x + x).join("") : h.slice(0, 6), 16);
  return `rgb(${(n >> 16) & 255}, ${(n >> 8) & 255}, ${n & 255})`;
}

export function buildApplePassJson(c: BusinessCard, cfg: AppleConfig): Record<string, unknown> {
  const field = (key: string, label: string, value?: string | null, extra: Record<string, unknown> = {}) =>
    has(value) ? [{ key, label, value: value.trim(), ...extra }] : [];

  return {
    formatVersion: 1,
    passTypeIdentifier: cfg.passTypeIdentifier,
    teamIdentifier: cfg.teamIdentifier,
    organizationName: cfg.organizationName,
    serialNumber: c.pass_serial,
    description: `Business card — ${c.full_name}`,
    logoText: has(c.company) ? c.company : c.full_name,
    backgroundColor: rgb(c.theme_color),
    foregroundColor: rgb(c.text_color),
    labelColor: rgb(c.text_color),
    sharingProhibited: false,
    generic: {
      headerFields: field("label", "CARD", c.label),
      primaryFields: [{ key: "name", label: has(c.job_title) ? c.job_title : "", value: c.full_name.trim() }],
      secondaryFields: [
        ...field("mobile", "MOBILE", c.mobile),
        ...field("email", "EMAIL", c.email),
      ],
      auxiliaryFields: [
        ...field("company", "COMPANY", c.company),
        ...field("phone", "PHONE", c.phone),
      ],
      backFields: [
        ...field("b_title", "Title", c.job_title),
        ...field("b_company", "Company", [c.company, c.department].filter(has).join(" — ")),
        ...field("b_mobile", "Mobile", c.mobile),
        ...field("b_phone", "Phone", c.phone),
        ...field("b_email", "Email", c.email),
        ...field("b_web", "Website", c.website),
        ...field("b_linkedin", "LinkedIn", c.linkedin),
        ...field("b_address", "Address", c.address),
        ...field("b_tagline", "About", c.tagline),
      ],
    },
    barcodes: [{
      format: "PKBarcodeFormatQR",
      message: buildVCard(c),
      messageEncoding: "utf-8",
      altText: "Scan to save contact",
    }],
  };
}

async function sha1Hex(data: Uint8Array): Promise<string> {
  const d = new Uint8Array(await crypto.subtle.digest("SHA-1", data));
  return Array.from(d).map((b) => b.toString(16).padStart(2, "0")).join("");
}

function signManifest(manifest: Uint8Array, cfg: AppleConfig): Uint8Array {
  const cert = forge.pki.certificateFromPem(cfg.signerCertPem);
  const wwdr = forge.pki.certificateFromPem(cfg.wwdrCertPem);
  const key = cfg.signerKeyPassphrase
    ? forge.pki.decryptRsaPrivateKey(cfg.signerKeyPem, cfg.signerKeyPassphrase)
    : forge.pki.privateKeyFromPem(cfg.signerKeyPem);
  if (!key) throw new Error("Could not read the Apple pass signing key (wrong passphrase?)");

  const p7 = forge.pkcs7.createSignedData();
  p7.content = forge.util.createBuffer(new TextDecoder().decode(manifest), "utf8");
  p7.addCertificate(cert);
  p7.addCertificate(wwdr);
  p7.addSigner({
    key,
    certificate: cert,
    digestAlgorithm: forge.pki.oids.sha256,
    authenticatedAttributes: [
      { type: forge.pki.oids.contentType, value: forge.pki.oids.data },
      { type: forge.pki.oids.messageDigest },
      { type: forge.pki.oids.signingTime, value: new Date() as unknown as string },
    ],
  });
  p7.sign({ detached: true });
  const der = forge.asn1.toDer(p7.toAsn1()).getBytes();
  return Uint8Array.from(der, (ch: string) => ch.charCodeAt(0));
}

/** Returns the bytes of a signed .pkpass file. */
export async function buildApplePass(c: BusinessCard, cfg: AppleConfig, images: PassImages): Promise<Uint8Array> {
  if (!images["icon.png"]) throw new Error("icon.png is required for Apple Wallet passes");
  const enc = new TextEncoder();
  const files: Record<string, Uint8Array> = {
    "pass.json": enc.encode(JSON.stringify(buildApplePassJson(c, cfg))),
    ...images,
  };
  const manifestObj: Record<string, string> = {};
  for (const [name, bytes] of Object.entries(files)) manifestObj[name] = await sha1Hex(bytes);
  const manifest = enc.encode(JSON.stringify(manifestObj));
  files["manifest.json"] = manifest;
  files["signature"] = signManifest(manifest, cfg);
  return zipSync(files, { level: 6 });
}

// ---------------------------------------------------------------- Google
export interface GoogleConfig {
  issuerId: string; // from the Google Pay & Wallet console
  serviceAccountEmail: string;
  privateKeyPem: string; // service account private_key (PKCS#8)
  classSuffix?: string; // default "reckip_business_card"
}

export function googleClassId(cfg: GoogleConfig): string {
  return `${cfg.issuerId}.${cfg.classSuffix ?? "reckip_business_card"}`;
}

export function googleObjectId(c: BusinessCard, cfg: GoogleConfig): string {
  return `${cfg.issuerId}.${c.pass_serial.replace(/[^\w.-]/g, "_")}`;
}

const lv = (value: string) => ({ defaultValue: { language: "en-US", value } });

export function buildGoogleObject(c: BusinessCard, cfg: GoogleConfig, logoUrl?: string): Record<string, unknown> {
  const text = (id: string, header: string, body?: string | null) => (has(body) ? [{ id, header, body: body.trim() }] : []);
  const uris = [
    ...(has(c.mobile) ? [{ id: "mobile", uri: `tel:${c.mobile.replace(/\s/g, "")}`, description: "Call mobile" }] : []),
    ...(has(c.phone) ? [{ id: "phone", uri: `tel:${c.phone.replace(/\s/g, "")}`, description: "Call office" }] : []),
    ...(has(c.email) ? [{ id: "email", uri: `mailto:${c.email.trim()}`, description: "Email" }] : []),
    ...(has(c.website) ? [{ id: "web", uri: c.website.startsWith("http") ? c.website : `https://${c.website}`, description: "Website" }] : []),
    ...(has(c.linkedin) ? [{ id: "linkedin", uri: c.linkedin.startsWith("http") ? c.linkedin : `https://${c.linkedin}`, description: "LinkedIn" }] : []),
  ];
  const obj: Record<string, unknown> = {
    id: googleObjectId(c, cfg),
    classId: googleClassId(cfg),
    state: "ACTIVE",
    cardTitle: lv(has(c.company) ? c.company : "Business card"),
    header: lv(c.full_name.trim()),
    hexBackgroundColor: c.theme_color,
    textModulesData: [
      ...text("mobile", "Mobile", c.mobile),
      ...text("phone", "Phone", c.phone),
      ...text("email", "Email", c.email),
      ...text("web", "Website", c.website),
      ...text("address", "Address", c.address),
      ...text("about", "About", c.tagline),
    ],
    linksModuleData: { uris },
    barcode: { type: "QR_CODE", value: buildVCard(c), alternateText: "Scan to save contact" },
  };
  if (has(c.job_title)) obj.subheader = lv(c.job_title);
  if (logoUrl) obj.logo = { sourceUri: { uri: logoUrl }, contentDescription: lv(has(c.company) ? c.company : c.full_name) };
  return obj;
}

export function buildGoogleClass(cfg: GoogleConfig): Record<string, unknown> {
  return { id: googleClassId(cfg), multipleDevicesAndHoldersAllowedStatus: "MULTIPLE_HOLDERS" };
}

/** Short "Add to Google Wallet" JWT that references an already-created object. */
export async function signGoogleSaveJwt(objectId: string, cfg: GoogleConfig, origins: string[] = []): Promise<string> {
  const key = await importPKCS8(cfg.privateKeyPem, "RS256");
  return await new SignJWT({
    aud: "google",
    typ: "savetowallet",
    origins,
    payload: { genericObjects: [{ id: objectId }] },
  })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(cfg.serviceAccountEmail)
    .setIssuedAt()
    .sign(key);
}

/** OAuth access token for the Wallet REST API, from the service account. */
export async function googleAccessToken(cfg: GoogleConfig): Promise<string> {
  const key = await importPKCS8(cfg.privateKeyPem, "RS256");
  const assertion = await new SignJWT({ scope: "https://www.googleapis.com/auth/wallet_object.issuer" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(cfg.serviceAccountEmail)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt()
    .setExpirationTime("1h")
    .sign(key);
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
  });
  if (!res.ok) throw new Error(`Google auth failed: ${await res.text()}`);
  return (await res.json()).access_token as string;
}
