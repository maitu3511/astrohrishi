import type { SyntheticEvent } from "react";

/**
 * Every catalog photo that actually ships in /public/assets/products, keyed by the
 * numeric catalog id (or file name) stored in the database / built-in catalog.
 * Only files present on disk are listed here, so nothing ever 404s.
 */
const P = "/assets/products";

const LOCAL_IMAGES: Record<string, string> = {
  // 7 Chakra Crystal Tree
  "1000212756": `${P}/1000212756.jpg`,
  "1000212756.jpg": `${P}/1000212756.jpg`,
  "1000212756-a.jpg": `${P}/1000212756-a.jpg`,
  "1000212756-b.jpg": `${P}/1000212756-b.jpg`,

  // Ranga Dhatu Sarp Set
  "1000212762": `${P}/1000212762.jpg`,
  "1000212762.jpg": `${P}/1000212762.jpg`,
  "1000212762-a.jpg": `${P}/1000212762-a.jpg`,
  "1000212762-b.jpg": `${P}/1000212762-b.jpg`,

  // Moonstone Bracelet
  "1000212764": `${P}/1000212764.jpg`,
  "1000212764.jpg": `${P}/1000212764.jpg`,
  "1000212764-a.jpg": `${P}/1000212764-a.jpg`,
  "1000212764-b.jpg": `${P}/1000212764-b.jpg`,

  // Rose Quartz Bracelet (main file ships as the "-a" crop)
  "1000212766": `${P}/1000212766-a.jpg`,
  "1000212766.jpg": `${P}/1000212766-a.jpg`,
  "1000212766-a.jpg": `${P}/1000212766-a.jpg`,
  "1000212766-b.jpg": `${P}/1000212766-b.jpg`,

  // Pyrite Bracelet
  "1000212768": `${P}/1000212768.jpg`,
  "1000212768.jpg": `${P}/1000212768.jpg`,
  "1000212768-a.jpg": `${P}/1000212768-a.jpg`,
  "1000212768-b.jpg": `${P}/1000212768-b.jpg`,

  // Sunstone Bracelet
  "1000212775": `${P}/1000212775-a.jpg`,
  "1000212775.jpg": `${P}/1000212775-a.jpg`,
  "1000212775-a.jpg": `${P}/1000212775-a.jpg`,
  "1000212775 copy.jpg": `${P}/1000212775%20copy.jpg`,

  // Carnelian Bracelet
  "1000212777": `${P}/1000212777.jpg`,
  "1000212777.jpg": `${P}/1000212777.jpg`,
  "1000212777-a.jpg": `${P}/1000212777-a.jpg`,

  // Tiger Eye Bracelet
  "1000212779": `${P}/1000212779.jpg`,
  "1000212779.jpg": `${P}/1000212779.jpg`,
  "1000212779 copy.jpg": `${P}/1000212779.jpg`,
  "1000212779 copy 2.jpg": `${P}/1000212779%20copy%202.jpg`,

  // 7 Chakra Black Tourmaline Bracelet
  "1000212781": `${P}/1000212781-a.jpg`,
  "1000212781.jpg": `${P}/1000212781-a.jpg`,
  "1000212781-a.jpg": `${P}/1000212781-a.jpg`,

  // Dhanyog Bracelet
  "1000212783": `${P}/1000212783-a.jpg`,
  "1000212783.jpg": `${P}/1000212783-a.jpg`,
  "1000212783-a.jpg": `${P}/1000212783-a.jpg`,

  // Trishield Bracelet
  "trishield-1.jpg": `${P}/1000219125%20copy.jpg`,
  "trishield-2.jpg": `${P}/1000219125%20copy.jpg`,
  "trishield-3.jpg": `${P}/1000219125%20copy.jpg`,
  "trishield-4.jpg": `${P}/trishield-4.jpg`,
  "1000219125": `${P}/1000219125%20copy.jpg`,
  "1000219125.jpg": `${P}/1000219125%20copy.jpg`,
  "1000219125 copy.jpg": `${P}/1000219125%20copy.jpg`,
};

/**
 * Database rows store generic file names ("product-4.jpg") or IDs.
 */
const DB_ALIASES: Record<string, string> = {
  "product-1.jpg": "1000212756",
  "product-2.jpg": "1000212762",
  "product-3.jpg": "1000212764",
  "product-4.jpg": "1000212766",
  "product-5.jpg": "1000212768",
  "product-6.jpg": "1000212775",
  "product-7.jpg": "1000212777",
  "product-8.jpg": "1000212779",
  "product-9.jpg": "1000212781",
  "product-10.jpg": "1000212783",
  "trishield": "1000219125",
  "chakra-tree": "1000212756",
  "ranga-dhatu-sarp-set": "1000212762",
  "moonstone-bracelet": "1000212764",
  "rose-quartz-bracelet": "1000212766",
  "pyrite-bracelet": "1000212768",
  "sunstone-bracelet": "1000212775",
  "carnelian-bracelet": "1000212777",
  "tiger-eye-bracelet": "1000212779",
  "7-chakra-black-tourmaline-bracelet": "1000212781",
  "dhanyog-bracelet": "1000212783",
};

for (const [file, id] of Object.entries(DB_ALIASES)) {
  if (LOCAL_IMAGES[id]) {
    LOCAL_IMAGES[file] = LOCAL_IMAGES[id];
  }
}

export const placeholder = LOCAL_IMAGES["1000212756"];

/**
 * Resolves a stored image reference to a usable URL.
 * Accepts absolute URLs (admin-added products), legacy CDN paths, or catalog filenames.
 */
export const resolveImage = (ref?: string | null): string => {
  if (!ref) return placeholder;
  if (LOCAL_IMAGES[ref]) return LOCAL_IMAGES[ref];

  // If already a valid absolute web URL or Supabase storage public URL
  if (/^https?:\/\//i.test(ref)) {
    return ref;
  }
  if (ref.startsWith("data:") || ref.startsWith("blob:")) {
    return ref;
  }

  // Extract raw filename
  const rawFileName = ref.split("?")[0].split("/").pop() ?? "";
  const fileName = decodeURIComponent(rawFileName);

  if (LOCAL_IMAGES[fileName]) return LOCAL_IMAGES[fileName];
  if (LOCAL_IMAGES[rawFileName]) return LOCAL_IMAGES[rawFileName];

  // Match 6-10 digit catalog IDs inside path or filename
  const idMatch = fileName.match(/\d{6,10}/)?.[0];
  if (idMatch && LOCAL_IMAGES[idMatch]) {
    return LOCAL_IMAGES[idMatch];
  }

  // Match keyword aliases in filename/ref
  const lower = ref.toLowerCase();
  for (const [alias, id] of Object.entries(DB_ALIASES)) {
    if (lower.includes(alias.toLowerCase()) && LOCAL_IMAGES[id]) {
      return LOCAL_IMAGES[id];
    }
  }

  if (ref.startsWith("/assets/")) {
    return encodeURI(ref);
  }

  return placeholder;
};

/**
 * Extra photo angles that exist on disk, keyed by the numeric catalog id.
 */
const EXTRA_VIEWS: Record<string, string[]> = {
  "1000212756": [`${P}/1000212756-a.jpg`, `${P}/1000212756-b.jpg`],
  "1000212762": [`${P}/1000212762-a.jpg`, `${P}/1000212762-b.jpg`],
  "1000212764": [`${P}/1000212764-a.jpg`, `${P}/1000212764-b.jpg`],
  "1000212766": [`${P}/1000212766-b.jpg`],
  "1000212768": [`${P}/1000212768-a.jpg`, `${P}/1000212768-b.jpg`],
  "1000212775": [`${P}/1000212775%20copy.jpg`],
  "1000212777": [`${P}/1000212777-a.jpg`],
  "1000212779": [`${P}/1000212779%20copy%202.jpg`],
  "1000219125": [`${P}/trishield-4.jpg`],
};

/**
 * Attach as onError on any product <img> so a broken link quietly swaps in the
 * bundled placeholder photo instead of the browser's broken-image icon.
 */
export const handleImageError = (e: SyntheticEvent<HTMLImageElement>) => {
  const el = e.currentTarget;
  if (el.dataset.fallbackApplied === "1") return;
  el.dataset.fallbackApplied = "1";
  el.src = placeholder;
};

const catalogKey = (ref?: string | null) => {
  if (!ref) return null;
  const fileName = decodeURIComponent(ref.split("?")[0].split("/").pop() ?? "");
  return DB_ALIASES[fileName] ?? fileName.match(/\d{6,}/)?.[0] ?? null;
};

export const resolveImages = (product: {
  id?: string;
  image_url?: string | null;
  images?: string[] | null;
}): string[] => {
  const list = (product.images ?? []).filter(Boolean);
  const all = list.length ? list : product.image_url ? [product.image_url] : [];
  const resolved = Array.from(new Set(all.map(resolveImage)));
  const key = catalogKey(all[0] ?? product.image_url);
  for (const extra of (key && EXTRA_VIEWS[key]) || []) {
    if (!resolved.includes(extra)) resolved.push(extra);
  }
  return resolved.length ? resolved : [placeholder];
};
