/* ==========================================================================
   WorkBuddy Skin — theme writer
   --------------------------------------------------------------------------
   Ported from Codex Dream Skin's write-theme.mjs, retargeted to the WorkBuddy
   palette keys (bg / surface / accent / ...). Given an image file it copies it
   into the theme directory (as the recorded `image` name) and writes a
   theme.json whose `image` field the injector turns into a `--wb-art` backdrop.

   Pure Node, zero dependencies. No resizing is performed (Windows ships no
   built-in image tool); keep source images <= 12 MB. The injector passes the
   image to the renderer as a file:// URL (not a data URL — Chromium drops
   oversized inline custom properties) and still caps the file at 12 MB.
   ========================================================================== */
import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, "..");
const [mode, ...args] = process.argv.slice(2);

function valueFor(name, fallback = "") {
  const index = args.indexOf(`--${name}`);
  if (index < 0) return fallback;
  const value = args[index + 1];
  if (!value || value.startsWith("--")) throw new Error(`Missing value for --${name}`);
  return value;
}

function validateHex(value, name) {
  if (!/^#[0-9a-f]{6}$/i.test(value)) throw new Error(`${name} must be a six-digit hex color.`);
  return value.toLowerCase();
}

async function atomicWrite(file, value) {
  await fs.mkdir(path.dirname(file), { recursive: true, mode: 0o700 });
  const temporary = `${file}.${process.pid}.tmp`;
  try {
    await fs.writeFile(temporary, value, { mode: 0o600 });
    await fs.rename(temporary, file);
    await fs.chmod(file, 0o600);
  } finally {
    await fs.rm(temporary, { force: true }).catch(() => {});
  }
}

const outputDir = path.resolve(valueFor("output-dir", path.join(root, "assets", "themes", "aurora")));
const themePath = path.join(outputDir, "theme.json");

if (mode !== "custom") {
  throw new Error("Usage: write-theme.mjs custom --image <path> [--output-dir <dir>] [options]");
}

const image = valueFor("image", "");
if (!image) throw new Error("Pass --image <path-to-image>.");
const imageStat = await fs.stat(image);
if (!imageStat.isFile() || imageStat.size < 1) throw new Error("The image file is empty.");
if (imageStat.size > 12 * 1024 * 1024) {
  throw new Error("The image is larger than 12 MB. Choose a smaller or simpler image.");
}
const ext = path.extname(image).toLowerCase();
if (![".jpg", ".jpeg", ".png", ".webp", ".gif", ".avif"].includes(ext)) {
  throw new Error("Unsupported image type. Use JPG, PNG, WebP, GIF, or AVIF.");
}

await fs.mkdir(outputDir, { recursive: true, mode: 0o700 });
const safeBase = path.basename(image).replace(/[^\w.\-]/gu, "_") || `background${ext}`;
const imageName = safeBase;
// --image-url-dir <dir>: copy the image to this (Windows-local) directory and
// record its ABSOLUTE path in theme.json instead of the bare file name. Needed
// when the project itself lives on a UNC path (e.g. \\wsl.localhost from WSL):
// the renderer refuses to load file:// URLs with a non-empty host, so the art
// must come from a local drive. injector.mjs already accepts absolute paths.
const imageUrlDir = valueFor("image-url-dir", "");
const imageDir = imageUrlDir ? path.resolve(imageUrlDir) : outputDir;
const imageRef = imageUrlDir ? path.join(imageDir, imageName) : imageName;
await fs.mkdir(imageDir, { recursive: true, mode: 0o700 });
await fs.copyFile(image, path.join(imageDir, imageName));
await fs.chmod(path.join(imageDir, imageName), 0o600);

const name = valueFor("name", "WorkBuddy 图片主题").trim().slice(0, 80);
const tagline = valueFor("tagline", "把喜欢的画面变成工作台背景。").trim().slice(0, 160);
const quote = valueFor("quote", "WORK IN FLOW").trim().slice(0, 80);
const accent = validateHex(valueFor("accent", "#5b8cff"), "accent");
const accent2 = validateHex(valueFor("accent-2", "#7c5cff"), "accent-2");
const accent3 = validateHex(valueFor("accent-3", "#4ad6ff"), "accent-3");

const custom = {
  schemaVersion: 1,
  id: `custom-${Date.now()}`,
  name: name || "WorkBuddy 图片主题",
  brandSubtitle: "WB IMAGE THEME",
  statusText: "IMAGE THEME ONLINE",
  quote: quote || "WORK IN FLOW",
  image: imageRef,
  colors: {
    bg: "#0e1525",
    surface: "#141d30",
    "surface-2": "#1b2740",
    "surface-3": "#243457",
    border: "rgba(255, 255, 255, 0.09)",
    "border-strong": "rgba(255, 255, 255, 0.16)",
    text: "#e6ecf5",
    "text-dim": "rgba(230, 236, 245, 0.64)",
    "text-faint": "rgba(230, 236, 245, 0.38)",
    accent,
    "accent-2": accent2,
    "accent-3": accent3,
    "code-bg": "#0b1220",
    "code-text": "#c9d6e8",
    shadow: "rgba(0, 0, 0, 0.45)",
  },
};

await atomicWrite(themePath, `${JSON.stringify(custom, null, 2)}\n`);
console.log(`Saved image theme "${custom.name}" with image ${imageName}.`);
