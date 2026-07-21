/* ==========================================================================
   WorkBuddy Skin — renderer injection shell
   --------------------------------------------------------------------------
   Runs INSIDE the WorkBuddy renderer process. Adapted from the Codex Dream
   Skin renderer-inject.js, renamed to the "wb-dream-skin" namespace.

   Three placeholders (the skin CSS, the theme JSON, and the version string)
   are filled by injector.mjs before evaluation. Do NOT spell out the literal
   placeholder token names anywhere in a comment, and do not include the
   two-character sequence that ends a CSS comment: the CSS payload contains
   that sequence, so injecting it into a comment would close the comment
   early and break the assembled script. Only the IIFE call at the very end
   of this file references the placeholders.
   ========================================================================== */
((cssText, themeConfig, artUrl, version) => {
  const STATE_KEY = "__WB_DREAM_SKIN_STATE__";
  const DISABLED_KEY = "__WB_DREAM_SKIN_DISABLED__";
  const STYLE_ID = "wb-dream-skin-style";
  const CHROME_ID = "wb-dream-skin-chrome";
  const ART_ID = "wb-dream-skin-art";
  const SHELL_ATTR = "data-wb-shell";
  const VERSION = version;
  const ART_URL = (typeof artUrl === "string" && artUrl) ? artUrl : "";
  const THEME = themeConfig && typeof themeConfig === "object" ? themeConfig : {};
  const THEME_VARIABLES = [
    "--wb-skin-name", "--wb-skin-tagline", "--wb-skin-status-text",
  ];
  window[DISABLED_KEY] = false;

  const previous = window[STATE_KEY];
  if (previous?.observer) previous.observer.disconnect();
  if (previous?.timer) clearInterval(previous.timer);
  if (previous?.scheduler?.timeout) clearTimeout(previous.scheduler.timeout);
  if (previous?.resizeHandler) window.removeEventListener("resize", previous.resizeHandler);
  if (previous?.mediaHandler && previous?.mediaQuery) {
    try { previous.mediaQuery.removeEventListener("change", previous.mediaHandler); } catch {}
  }

  const cssString = (value) => JSON.stringify(String(value ?? ""));

  const parseRgb = (value) => {
    if (!value || value === "transparent") return null;
    const m = String(value).match(/rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)/i);
    if (!m) return null;
    return { r: Number(m[1]), g: Number(m[2]), b: Number(m[3]) };
  };

  const luminance = ({ r, g, b }) => {
    const lin = [r, g, b].map((c) => {
      const x = c / 255;
      return x <= 0.03928 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4;
    });
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2];
  };

  // Detect WorkBuddy light vs dark shell for optional CSS branching.
  const detectShellMode = () => {
    const root = document.documentElement;
    const body = document.body;
    const cls = `${root.className || ""} ${body?.className || ""}`.toLowerCase();
    if (/\b(vs-dark|vscode-dark|dark)\b/.test(cls)) return "dark";
    if (/\b(vs|vscode-light|light)\b/.test(cls)) return "light";

    const dataTheme = (
      root.getAttribute("data-vscode-theme-kind") ||
      root.getAttribute("data-theme") ||
      root.getAttribute("data-color-mode") ||
      ""
    ).toLowerCase();
    if (dataTheme.includes("dark")) return "dark";
    if (dataTheme.includes("light")) return "light";

    try {
      const cs = getComputedStyle(root).colorScheme || "";
      if (cs.includes("dark") && !cs.includes("light")) return "dark";
      if (cs.includes("light") && !cs.includes("dark")) return "light";
    } catch {}

    try {
      if (window.matchMedia("(prefers-color-scheme: dark)").matches) return "dark";
    } catch {}
    return "dark";
  };

  // Push the theme palette (theme.json) into CSS custom properties. This is
  // the SINGLE SOURCE OF TRUTH for colors; aurora.css only consumes var(--wb-*).
  const applyTheme = (root) => {
    root.style.setProperty("--wb-skin-name", cssString(THEME.name || "WorkBuddy Aurora Skin"));
    root.style.setProperty("--wb-skin-tagline", cssString(THEME.brandSubtitle || "WB AURORA SKIN"));
    root.style.setProperty("--wb-skin-status-text", cssString(THEME.statusText || "AURORA SKIN ONLINE"));
    const colors = (THEME && typeof THEME.colors === "object" && THEME.colors) ? THEME.colors : {};
    for (const [key, value] of Object.entries(colors)) {
      if (value == null) continue;
      root.style.setProperty("--wb-" + key, String(value));
    }
  };

  const existingStyle = document.getElementById(STYLE_ID);
  if (existingStyle) {
    existingStyle.textContent = cssText;
    existingStyle.dataset.wbSkinVersion = VERSION;
  }

  const ensure = () => {
    if (window[DISABLED_KEY]) return;
    const root = document.documentElement;
    if (!root) return;
    const shell = detectShellMode();
    root.classList.add("wb-dream-skin");
    root.setAttribute(SHELL_ATTR, shell);
    applyTheme(root);
    /* The art is a real <img> (WorkBuddy's renderer does not paint file:
       URLs used as CSS backgrounds, though <img> loads them fine). The
       wb-has-art class lets CSS make the body/shells transparent. */
    root.classList.toggle("wb-has-art", !!ART_URL);

    let style = document.getElementById(STYLE_ID);
    if (!style) {
      style = document.createElement("style");
      style.id = STYLE_ID;
      (document.head || root).appendChild(style);
    }
    if (style.dataset.wbSkinVersion !== VERSION) {
      style.textContent = cssText;
      style.dataset.wbSkinVersion = VERSION;
    }

    if (!document.body) return;
    let art = document.getElementById(ART_ID);
    if (ART_URL) {
      if (!art || art.parentElement !== document.body) {
        art?.remove();
        art = document.createElement("img");
        art.id = ART_ID;
        art.setAttribute("aria-hidden", "true");
        document.body.insertBefore(art, document.body.firstChild);
      }
      if (art.getAttribute("src") !== ART_URL) art.src = ART_URL;
    } else {
      art?.remove();
    }
    let chrome = document.getElementById(CHROME_ID);
    if (!chrome || chrome.parentElement !== document.body) {
      chrome?.remove();
      chrome = document.createElement("div");
      chrome.id = CHROME_ID;
      chrome.setAttribute("aria-hidden", "true");
      chrome.innerHTML = `
        <div class="wb-dream-skin-frame"></div>
        <div class="wb-dream-skin-badge"><span class="dot"></span><span class="wb-dream-skin-status"></span></div>`;
      document.body.appendChild(chrome);
    }
    chrome.querySelector(".wb-dream-skin-status").textContent =
      THEME.statusText || "AURORA SKIN ONLINE";
    chrome.dataset.wbShell = shell;
  };

  const cleanup = () => {
    window[DISABLED_KEY] = true;
    document.documentElement?.classList.remove("wb-dream-skin");
    document.documentElement?.removeAttribute(SHELL_ATTR);
    if (ART_URL) document.documentElement?.style.removeProperty("--wb-art");
    document.documentElement?.classList.remove("wb-has-art");
    document.getElementById(ART_ID)?.remove();
    for (const name of THEME_VARIABLES) document.documentElement?.style.removeProperty(name);
    for (const [key] of Object.entries((THEME.colors) || {})) {
      document.documentElement?.style.removeProperty("--wb-" + key);
    }
    document.getElementById(STYLE_ID)?.remove();
    document.getElementById(CHROME_ID)?.remove();
    const state = window[STATE_KEY];
    state?.observer?.disconnect();
    if (state?.timer) clearInterval(state.timer);
    if (state?.scheduler?.timeout) clearTimeout(state.scheduler.timeout);
    if (state?.resizeHandler) window.removeEventListener("resize", state.resizeHandler);
    if (state?.mediaHandler && state?.mediaQuery) {
      try { state.mediaQuery.removeEventListener("change", state.mediaHandler); } catch {}
    }
    delete window[STATE_KEY];
    return true;
  };

  const scheduler = { timeout: null };
  const scheduleEnsure = () => {
    if (scheduler.timeout) clearTimeout(scheduler.timeout);
    scheduler.timeout = setTimeout(() => {
      scheduler.timeout = null;
      ensure();
    }, 180);
  };
  const observer = new MutationObserver(scheduleEnsure);
  observer.observe(document.documentElement, {
    childList: true,
    subtree: true,
    attributes: true,
    attributeFilter: ["class", "data-theme", "data-vscode-theme-kind", "data-color-mode", "style"],
  });
  const timer = setInterval(ensure, 4000);
  const resizeHandler = scheduleEnsure;
  window.addEventListener("resize", resizeHandler, { passive: true });

  let mediaQuery = null;
  let mediaHandler = null;
  try {
    mediaQuery = window.matchMedia("(prefers-color-scheme: dark)");
    mediaHandler = () => scheduleEnsure();
    mediaQuery.addEventListener("change", mediaHandler);
  } catch {}

  window[STATE_KEY] = {
    ensure,
    cleanup,
    observer,
    timer,
    scheduler,
    resizeHandler,
    mediaQuery,
    mediaHandler,
    version: VERSION,
    themeId: THEME.id || "aurora",
    detectShellMode,
  };
  ensure();
  return { installed: true, version: VERSION, themeId: THEME.id || "aurora", shell: detectShellMode() };
})(__WB_SKIN_CSS_JSON__, __WB_SKIN_THEME_JSON__, __WB_SKIN_ART_JSON__, __WB_SKIN_VERSION_JSON__)
