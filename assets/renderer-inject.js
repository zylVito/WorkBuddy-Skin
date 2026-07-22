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
  const ART_VARIABLES = [
    "--wb-art-filter", "--wb-art-position", "--wb-glass-blur",
  ];
  const DECO_CLASS = "wb-dream-skin-deco";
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
    /* Optional art treatment (theme.json "art" object). Set-or-remove so a
       hot-switched theme that omits a field falls back to the CSS default
       instead of inheriting the previous theme's value. */
    const art = (THEME && typeof THEME.art === "object" && THEME.art) ? THEME.art : {};
    const setOrRemove = (name, value) => {
      if (value == null || value === "") root.style.removeProperty(name);
      else root.style.setProperty(name, String(value));
    };
    setOrRemove("--wb-art-filter", art.filter);
    setOrRemove("--wb-art-position", art.position);
    setOrRemove("--wb-glass-blur", art.glassBlur);
  };

  const existingStyle = document.getElementById(STYLE_ID);
  if (existingStyle) {
    existingStyle.textContent = cssText;
    existingStyle.dataset.wbSkinVersion = VERSION;
  }

  /* Theme-declared sticker images (decorations), rendered inside the chrome
     overlay (fixed, pointer-events:none). ensure() runs on every DOM mutation
     batch, so re-render only when the declaration signature changes. */
  const renderDecorations = (chrome) => {
    const list = Array.isArray(THEME.decorations) ? THEME.decorations : [];
    const signature = JSON.stringify(list);
    if (chrome.dataset.wbDecoSignature === signature) return;
    chrome.dataset.wbDecoSignature = signature;
    for (const el of chrome.querySelectorAll("." + DECO_CLASS)) el.remove();
    for (const deco of list) {
      if (!deco || typeof deco.image !== "string" || !deco.image) continue;
      const img = document.createElement("img");
      img.className = DECO_CLASS;
      img.alt = "";
      img.src = deco.image;
      const position = typeof deco.position === "string" ? deco.position : "bottom-right";
      const offset = Array.isArray(deco.offset) ? deco.offset : [16, 16];
      const ox = Number(offset[0]) || 0;
      const oy = Number(offset[1]) || 0;
      const style = img.style;
      style.position = "absolute";
      if (position.includes("left")) style.left = `${ox}px`; else style.right = `${ox}px`;
      if (position.includes("top")) style.top = `${oy}px`; else style.bottom = `${oy}px`;
      style.width = `${Number(deco.width) || 120}px`;
      style.height = "auto";
      if (deco.opacity != null) style.opacity = String(deco.opacity);
      if (deco.rotate != null) style.transform = `rotate(${Number(deco.rotate) || 0}deg)`;
      chrome.appendChild(img);
    }
  };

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
    /* Home layout has gridViewItem panels (they get the single glass layer);
       chat layout does not (outer shells take over via :not(.wb-art-grid)). */
    root.classList.toggle("wb-art-grid",
      !!ART_URL && !!document.querySelector('[class*="gridViewItem"]'));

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
      /* The stylesheet owns this element's look; drop any stale inline styles
         (a previous payload version or live tweak may have left some). */
      art.removeAttribute("style");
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
    renderDecorations(chrome);
  };

  const cleanup = () => {
    window[DISABLED_KEY] = true;
    document.documentElement?.classList.remove("wb-dream-skin");
    document.documentElement?.removeAttribute(SHELL_ATTR);
    if (ART_URL) document.documentElement?.style.removeProperty("--wb-art");
    document.documentElement?.classList.remove("wb-has-art");
    document.documentElement?.classList.remove("wb-art-grid");
    document.getElementById(ART_ID)?.remove();
    for (const name of THEME_VARIABLES) document.documentElement?.style.removeProperty(name);
    for (const name of ART_VARIABLES) document.documentElement?.style.removeProperty(name);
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
