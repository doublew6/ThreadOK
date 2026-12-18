import { isClientThreadID, labelFor, parseTitle, threadIDPattern } from "./title.mjs";

const rowSelector = "[data-app-action-sidebar-thread-row]";
const sidebarSelector = "[data-sidebar-navigation-root]";
const sidebarRowSelector = `${sidebarSelector} ${rowSelector}`;
const titleSelector = "[data-thread-title]";
const rowID = "data-app-action-sidebar-thread-id";
const rowKind = "data-app-action-sidebar-thread-kind";
const rowHost = "data-app-action-sidebar-thread-host-id";
const rowTitle = "data-app-action-sidebar-thread-title";
const buttonClass = "codex-acceptance-sidebar-switch";
const feedbackClass = "codex-acceptance-sidebar-feedback";

const storageKey = "codex-acceptance.preferences.v1";
const colors = {
  blue: ["#2d6af5", "蓝色", "Blue"],
  purple: ["#7548dd", "紫色", "Purple"],
  teal: ["#087f75", "青绿", "Teal"],
  orange: ["#a9510c", "橙色", "Orange"],
};

const styles = `
.${buttonClass} {
  appearance: none;
  display: inline-flex;
  flex: none;
  align-self: center;
  align-items: center;
  justify-content: center;
  box-sizing: border-box;
  margin-inline-end: 5px;
  padding: 1px 5px;
  min-width: 30px;
  min-height: 20px;
  border: 1px solid var(--acceptance-accent);
  border-radius: 5px;
  background: color-mix(in srgb, var(--acceptance-accent) 10%, transparent);
  color: inherit;
  font: inherit;
  font-size: 11px;
  font-weight: 650;
  line-height: 1.2;
  white-space: nowrap;
  cursor: pointer;
}
.${buttonClass}:hover { background: color-mix(in srgb, var(--acceptance-accent) 23%, transparent); }
.${buttonClass}[aria-checked="true"] { background: var(--acceptance-accent); color: #fff; }
.${buttonClass}[aria-checked="true"]:hover { filter: brightness(1.13); }
.${buttonClass}:focus-visible { outline: 1px solid currentColor; outline-offset: 1px; }
.${buttonClass}:disabled { cursor: default; opacity: .6; }
.${buttonClass}[data-chat-creating] { opacity: 1; }
.${buttonClass}[data-error] { border-style: dashed; }
.codex-acceptance-settings { position: relative; flex: none; margin-inline: 8px; color: inherit; }
.codex-acceptance-settings summary {
  display: grid;
  place-items: center;
  margin-inline-start: auto;
  width: 24px;
  height: 22px;
  border-radius: 6px;
  cursor: pointer;
  list-style: none;
}
.codex-acceptance-settings summary::-webkit-details-marker { display: none; }
.codex-acceptance-settings summary:hover,
.codex-acceptance-settings[open] summary { background: color-mix(in srgb, currentColor 12%, transparent); }
.codex-acceptance-settings [data-options] {
  position: absolute;
  z-index: 40;
  inset-block-start: calc(100% + 2px);
  inset-inline-end: 0;
  width: 208px;
  max-width: 100%;
  box-sizing: border-box;
  padding: 12px;
  border: 1px solid color-mix(in srgb, currentColor 18%, transparent);
  border-radius: 10px;
  background: var(--color-token-main-surface-primary, Canvas);
  box-shadow: 0 3px 14px #0004;
  font-size: 12px;
}
.codex-acceptance-settings [data-language] {
  display: grid;
  grid-template-columns: minmax(0, 1fr) auto;
  align-items: center;
  gap: 8px;
}
.codex-acceptance-settings select {
  max-width: 115px;
  min-height: 27px;
  padding-inline: 6px;
  border: 1px solid color-mix(in srgb, currentColor 16%, transparent);
  border-radius: 6px;
  font: inherit;
  color: inherit;
  background: var(--color-token-main-surface-primary, Canvas);
}
.codex-acceptance-settings fieldset {
  min-inline-size: 0;
  margin: 10px 0 0;
  padding: 10px 0 0;
  border: 0;
  border-top: 1px solid color-mix(in srgb, currentColor 13%, transparent);
}
.codex-acceptance-settings [data-color-caption] { display: block; margin-block-end: 8px; font-weight: 550; }
.codex-acceptance-settings [data-palette] {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(min(82px, 100%), 1fr));
  gap: 8px;
}
.codex-acceptance-settings [data-color-option] {
  position: relative;
  display: grid;
  grid-template-columns: 10px 1fr 10px;
  align-items: center;
  gap: 5px;
  min-height: 30px;
  padding-inline: 6px;
  border: 1px solid color-mix(in srgb, currentColor 13%, transparent);
  border-radius: 6px;
  white-space: nowrap;
  cursor: pointer;
}
.codex-acceptance-settings [data-color-option] input {
  position: absolute;
  width: 1px;
  height: 1px;
  margin: 0;
  clip-path: inset(50%);
}
.codex-acceptance-settings [data-swatch] {
  width: 10px;
  height: 10px;
  border-radius: 50%;
  background: var(--acceptance-swatch);
}
.codex-acceptance-settings [data-color-check] { visibility: hidden; font-size: 11px; }
.codex-acceptance-settings [data-color-option]:hover {
  background: color-mix(in srgb, currentColor 7%, transparent);
}
.codex-acceptance-settings [data-color-option]:has(input:checked) {
  border-color: var(--acceptance-swatch);
  background: color-mix(in srgb, var(--acceptance-swatch) 13%, transparent);
}
.codex-acceptance-settings input:checked ~ [data-color-check] { visibility: visible; }
.codex-acceptance-settings [data-color-option]:has(input:focus-visible) {
  outline: 1px solid currentColor;
  outline-offset: 2px;
}
.${feedbackClass} {
  position: absolute; width: 1px; height: 1px; padding: 0;
  overflow: hidden; clip-path: inset(50%); white-space: nowrap;
}
`;

function normalizePreferences(value) {
  return {
    language: ["auto", "zh", "en"].includes(value?.language) ? value.language : "auto",
    color: typeof value?.color === "string" && Object.hasOwn(colors, value.color) ? value.color : "blue",
  };
}

function loadPreferences(config) {
  try {
    const saved = JSON.parse(document.defaultView.localStorage.getItem(storageKey));
    return normalizePreferences({ ...config, ...saved });
  } catch {
    return normalizePreferences(config);
  }
}

function languageFor(preferences) {
  if (preferences.language !== "auto") return preferences.language;
  return (document.documentElement.lang || navigator.language || "en").toLowerCase().startsWith("zh") ? "zh" : "en";
}

function shortLabel(accepted, language) {
  if (language === "zh") return accepted ? "已验" : "待验";
  return accepted ? "OK" : "Review";
}

function createSettings(root, save) {
  const element = document.createElement("details");
  element.className = "codex-acceptance-settings";
  const trigger = document.createElement("summary");
  trigger.textContent = "⚙\uFE0E";
  const panel = document.createElement("div");
  panel.dataset.options = "";
  const languageField = document.createElement("label");
  languageField.dataset.language = "";
  const languageCaption = document.createElement("span");
  const languageSelect = document.createElement("select");
  languageSelect.dataset.preference = "language";
  for (const key of ["auto", "zh", "en"]) {
    const option = document.createElement("option");
    option.value = key;
    languageSelect.append(option);
  }
  languageSelect.addEventListener("change", () => save({ language: languageSelect.value }));
  languageField.append(languageCaption, languageSelect);

  const colorField = document.createElement("fieldset");
  const colorCaption = document.createElement("span");
  colorCaption.dataset.colorCaption = "";
  colorCaption.id = "codex-acceptance-color-caption";
  colorField.setAttribute("aria-labelledby", colorCaption.id);
  const palette = document.createElement("div");
  palette.dataset.palette = "";
  const colorOptions = Object.entries(colors).map(([key, [accent, zh, en]]) => {
    const tile = document.createElement("label");
    tile.dataset.colorOption = "";
    tile.style.setProperty("--acceptance-swatch", accent);
    const input = document.createElement("input");
    input.type = "radio";
    input.name = "codex-acceptance-color";
    input.value = key;
    input.addEventListener("change", () => save({ color: key }));
    const swatch = document.createElement("span");
    swatch.dataset.swatch = "";
    swatch.setAttribute("aria-hidden", "true");
    const caption = document.createElement("span");
    const check = document.createElement("span");
    check.dataset.colorCheck = "";
    check.textContent = "✓";
    check.setAttribute("aria-hidden", "true");
    tile.append(input, swatch, caption, check);
    palette.append(tile);
    return { input, caption, zh, en };
  });
  colorField.append(colorCaption, palette);
  panel.append(languageField, colorField);
  element.append(trigger, panel);
  element.addEventListener("keydown", (event) => {
    if (event.key !== "Escape" || !element.open) return;
    event.stopPropagation();
    element.open = false;
    trigger.focus();
  });
  root.prepend(element);
  return {
    element,
    render(preferences, language) {
      const zh = language === "zh";
      trigger.title = zh ? "验收设置" : "Acceptance settings";
      trigger.setAttribute("aria-label", trigger.title);
      languageCaption.textContent = zh ? "语言" : "Language";
      colorCaption.textContent = zh ? "标签颜色" : "Label color";
      const [auto, chinese, english] = languageSelect.options;
      auto.text = zh ? "跟随 Codex" : "Follow Codex";
      chinese.text = "中文";
      english.text = "English";
      languageSelect.value = preferences.language;
      for (const option of colorOptions) {
        option.caption.textContent = zh ? option.zh : option.en;
        option.input.checked = option.input.value === preferences.color;
      }
    },
  };
}

function errorMessage(reason, language) {
  if (reason === "reconnecting") {
    return language === "zh" ? "正在重新连接 ThreadOK，稍后再试。" : "Reconnecting ThreadOK. Try again in a moment.";
  }
  if (reason === "title-unavailable") {
    return language === "zh" ? "等 Codex 保存标题后再试。" : "Wait for Codex to save the chat title.";
  }
  if (reason === "codex-missing") {
    return language === "zh" ? "找不到 Codex CLI。" : "Codex CLI was not found.";
  }
  return language === "zh" ? "暂时无法切换验收，请重试。" : "Could not update acceptance. Try again.";
}

function rowTarget(row, resolvedThreads) {
  const key = row.getAttribute(rowID);
  const identifier = key?.replace(/^local:/u, "");
  const host = row.getAttribute(rowHost);
  if (!row.closest(sidebarSelector) || row.getAttribute(rowKind) !== "local" ||
      (host !== "" && host !== "local" && host !== null) ||
      !identifier) return null;
  const isSaved = threadIDPattern.test(identifier);
  const clientThreadID = isClientThreadID(identifier) ? identifier : null;
  if (!isSaved && !clientThreadID) return null;
  const nativeTitle = row.querySelector(titleSelector);
  if (!nativeTitle) return null;

  const interactive = nativeTitle.closest("a,button");
  const anchor = interactive && row.contains(interactive) ? interactive : nativeTitle;
  if (!anchor.parentElement || !row.contains(anchor.parentElement)) return null;
  const raw = row.getAttribute(rowTitle)?.trim() || nativeTitle.textContent?.trim();
  if (!raw) return null;
  const id = isSaved ? identifier.toLowerCase() : resolvedThreads.get(clientThreadID) ?? null;
  return { id, clientThreadID, nativeTitle, anchor, raw };
}

function setAttribute(element, attribute, value) {
  if (element.getAttribute(attribute) !== value) element.setAttribute(attribute, value);
}

export function activate(context) {
  const rows = new Map();
  const resolvedThreads = new Map();
  const busy = new Set();
  const confirming = new Map();
  const savedTitles = new Map();
  const failures = new Map();
  const expires = new Map();
  const style = document.createElement("style");
  style.textContent = styles;
  document.head.append(style);

  const feedback = document.createElement("span");
  feedback.className = feedbackClass;
  feedback.setAttribute("role", "status");
  (document.body ?? document.documentElement).append(feedback);

  let frame = null;
  let scanScheduled = false;
  let creationTimer;
  let lookupInFlight = false;
  let titleIDs = [];
  let titleLookupInFlight = false;
  let disposed = false;
  let connectionLost = false;
  let backgroundTimeouts = 0;
  let preferences = loadPreferences(context.config);
  let settings;
  let settingsKey;

  function onStorage(event) {
    if (event.key !== storageKey) return;
    preferences = loadPreferences(context.config);
    schedule();
  }

  function closeSettings(event) {
    const element = settings?.element;
    if (element?.open && !element.contains(event.target)) element.open = false;
  }

  document.defaultView.addEventListener("storage", onStorage);
  document.defaultView.addEventListener("focus", refreshSavedTitles);
  document.addEventListener("pointerdown", closeSettings, true);
  document.addEventListener("visibilitychange", onVisibilityChange);

  function renderSettings() {
    const root = document.querySelector(sidebarSelector);
    if (!settings || settings.element.parentElement !== root) {
      settings?.element.remove();
      settingsKey = undefined;
      settings = root ? createSettings(root, (patch) => {
        preferences = normalizePreferences({ ...preferences, ...patch });
        try {
          document.defaultView.localStorage.setItem(storageKey, JSON.stringify(preferences));
        } catch {
          announce(languageFor(preferences) === "zh" ? "设置仅在本次使用中生效。" : "Settings apply to this session only.");
        }
        schedule();
      }) : undefined;
    }
    const language = languageFor(preferences);
    const key = [preferences.language, preferences.color, language].join("/");
    if (settings && settingsKey !== key) {
      settings.render(preferences, language);
      settingsKey = key;
    }
  }

  function restore(row, entry) {
    const text = entry.presentation;
    if (text && row.getAttribute(rowTitle)?.trim() === text.raw &&
        entry.title.contains(text.node) && text.node.data === text.visible) text.node.data = text.raw;
    entry.presentation = undefined;
  }

  function remove(row, entry) {
    entry.button.remove();
    restore(row, entry);
    rows.delete(row);
  }

  function liveTitle(target) {
    const saved = savedTitles.get(target.id);
    if (saved !== undefined) return saved;
    const recent = confirming.get(target.id);
    if (!recent) return target.raw;
    if (recent.after === target.raw) {
      recent.acknowledged.add(target.nativeTitle);
      return target.raw;
    }
    if (recent.stale.has(target.raw) && !recent.acknowledged.has(target.nativeTitle)) return recent.after;
    confirming.delete(target.id);
    return target.raw;
  }

  function render(row, target) {
    let entry = rows.get(row);
    if (entry && (entry.id !== target.id || entry.clientThreadID !== target.clientThreadID ||
        entry.title !== target.nativeTitle || !entry.button.isConnected)) {
      remove(row, entry);
      entry = null;
    }
    if (!entry) {
      const button = document.createElement("button");
      button.type = "button";
      button.className = buttonClass;
      button.setAttribute("role", "switch");
      const label = document.createElement("span");
      label.setAttribute("aria-hidden", "true");
      button.append(label);
      for (const type of ["pointerdown", "mousedown", "pointerup", "dblclick"]) {
        button.addEventListener(type, (event) => event.stopPropagation());
      }
      button.addEventListener("keydown", (event) => {
        if (event.key === "Enter" || event.key === " ") event.stopPropagation();
      });
      button.addEventListener("click", (event) => {
        event.preventDefault();
        event.stopPropagation();
        void toggle(row, target.id);
      });
      target.anchor.before(button);
      entry = { id: target.id, clientThreadID: target.clientThreadID, title: target.nativeTitle, button, label };
      rows.set(row, entry);
    }
    if (entry.button.nextElementSibling !== target.anchor) target.anchor.before(entry.button);

    const title = liveTitle(target);
    const language = languageFor(preferences);
    const creating = target.id === null;
    const { original, accepted } = creating ? { original: title, accepted: false } : parseTitle(title);
    const error = failures.get(target.id);
    const action = language === "zh" ? "验收状态" : "Acceptance status";
    const label = error === "reconnecting"
      ? (language === "zh" ? "重连中" : "Connecting")
      : error ? (language === "zh" ? "重试" : "Retry") : shortLabel(accepted, language);
    const accent = colors[preferences.color][0];
    if (entry.button.style.getPropertyValue("--acceptance-accent") !== accent) {
      entry.button.style.setProperty("--acceptance-accent", accent);
    }
    setAttribute(entry.button, "aria-checked", String(accepted));
    setAttribute(entry.button, "aria-label", `${action} · ${original || title}`);
    const hint = error || connectionLost ? errorMessage(error ?? "reconnecting", language) : creating
      ? (language === "zh" ? "会话创建后可切换验收状态。" : "You can change the review status once this chat is created.")
      : labelFor(accepted, language);
    if (entry.button.title !== hint) entry.button.title = hint;
    const disabled = creating || busy.has(target.id);
    if (entry.button.disabled !== disabled) entry.button.disabled = disabled;
    entry.button.toggleAttribute("data-chat-creating", creating);
    entry.button.toggleAttribute("data-error", Boolean(error));
    if (entry.label.textContent !== label) entry.label.textContent = label;

    const visible = original;
    const previous = entry.presentation;
    if (previous?.raw === target.raw && entry.title.contains(previous.node) && previous.node.data === visible) return;
    restore(row, entry);
    if (!creating && visible && visible !== target.raw && row.hasAttribute(rowTitle)) {
      // Keep Codex's title wrapper and hover marquee. Only change a text
      // node that exactly matches the stored title, and restore it on unload.
      const walker = document.createTreeWalker(entry.title, document.defaultView.NodeFilter.SHOW_TEXT);
      for (let node = walker.nextNode(); node; node = walker.nextNode()) {
        if (node.data !== target.raw) continue;
        entry.presentation = { node, raw: target.raw, visible };
        node.data = visible;
        break;
      }
    }
  }

  function scan() {
    frame = null;
    scanScheduled = false;
    if (disposed) return;
    renderSettings();
    for (const [row, entry] of rows) {
      if (!row.isConnected || !row.matches(sidebarRowSelector)) remove(row, entry);
    }
    for (const row of document.querySelectorAll(sidebarRowSelector)) {
      const target = rowTarget(row, resolvedThreads);
      const previous = rows.get(row);
      if (target) render(row, target);
      else if (previous) remove(row, previous);
    }
    checkCreatingRows();
    const available = [...new Set([...rows.values()].map(({ id }) => id).filter(Boolean))].sort();
    if (available.length !== titleIDs.length || available.some((id, index) => id !== titleIDs[index])) {
      titleIDs = available;
      for (const id of savedTitles.keys()) {
        if (!available.includes(id)) savedTitles.delete(id);
      }
      void refreshSavedTitles();
    }
  }

  async function refreshSavedTitles() {
    if (disposed || connectionLost || titleLookupInFlight || !titleIDs.length) return;
    titleLookupInFlight = true;
    const ids = titleIDs;
    try {
      for (let index = 0; index < ids.length && !disposed; index += 32) {
        const batch = ids.slice(index, index + 32);
        const earlierSaves = new Map(batch.map((id) => [id, confirming.get(id)]));
        const reply = await context.rpc.call(
          "acceptance.titles", { threadIDs: batch },
          { signal: context.signal, timeoutMs: 3000 },
        );
        backgroundTimeouts = 0;
        if (disposed || !Array.isArray(reply)) break;
        const titles = new Map(reply.filter((item) => typeof item?.title === "string").map(({ id, title }) => [id, title]));
        for (const id of batch) {
          if (!titleIDs.includes(id) || busy.has(id) || earlierSaves.get(id) !== confirming.get(id)) continue;
          const title = titles.get(id);
          if (title === savedTitles.get(id)) continue;
          if (title === undefined) savedTitles.delete(id);
          else savedTitles.set(id, title);
          schedule();
        }
      }
    } catch (error) {
      if (!disposed) checkConnectionError(error, { background: true });
    } finally {
      titleLookupInFlight = false;
    }
  }

  function checkCreatingRows() {
    if (disposed || connectionLost || lookupInFlight || creationTimer !== undefined) return;
    const pending = new Set([...rows.values()]
      .filter(({ id, clientThreadID }) => id === null && !resolvedThreads.has(clientThreadID))
      .map(({ clientThreadID }) => clientThreadID));
    if (!pending.size) return;
    lookupInFlight = true;
    void resolveCreatingRows(pending);
  }

  async function resolveCreatingRows(pending) {
    // The native row may keep its original client key and title after saving.
    try {
      const matches = await context.rpc.call(
        "acceptance.resolve", { clientThreadIDs: [...pending].slice(0, 64) },
        { signal: context.signal, timeoutMs: 3000 },
      );
      backgroundTimeouts = 0;
      if (disposed || !Array.isArray(matches)) return;
      for (const match of matches) {
        if (!pending.has(match?.clientThreadID) || typeof match.threadID !== "string" ||
            !threadIDPattern.test(match.threadID)) continue;
        resolvedThreads.set(match.clientThreadID, match.threadID);
        schedule();
      }
    } catch (error) {
      if (!disposed) checkConnectionError(error, { background: true });
    } finally {
      lookupInFlight = false;
      if (!disposed && !connectionLost) {
        creationTimer = setTimeout(() => {
          creationTimer = undefined;
          checkCreatingRows();
        }, 300);
      }
    }
  }

  function schedule() {
    if (disposed || scanScheduled) return;
    scanScheduled = true;
    if (document.visibilityState === "hidden") queueMicrotask(scan);
    else frame = requestAnimationFrame(scan);
  }

  function onVisibilityChange() {
    // A queued animation frame may never run after the window becomes hidden.
    if (document.visibilityState !== "hidden" || frame === null) return;
    cancelAnimationFrame(frame);
    frame = null;
    queueMicrotask(scan);
  }

  function announce(text) {
    feedback.textContent = text;
  }

  function checkConnectionError(error, { background = false } = {}) {
    // Orbit 0.5.4 reports these failures when the renderer cannot reach its service.
    if (background && error?.message === "RPC timed out" && ++backgroundTimeouts < 3) {
      return "unavailable";
    }
    if (error?.message === "RPC timed out" || error?.message === "Plugin service is unavailable") {
      connectionLost = true;
      schedule();
      return "reconnecting";
    }
    return "unavailable";
  }

  function reflectSavedTitle(id, before, after, sidebarBefore = before) {
    if (savedTitles.has(id)) savedTitles.set(id, after);
    const previous = confirming.get(id);
    const sameSave = previous?.after === after;
    const stale = new Set(sameSave || previous?.after === before ? previous.stale : []);
    stale.add(before);
    // A client-key row can keep its original title even after Codex has saved a newer one.
    stale.add(sidebarBefore);
    // Keep a bounded set of possible native snapshots after rapid toggles.
    while (stale.size > 4) stale.delete(stale.values().next().value);
    confirming.set(id, { stale, after, acknowledged: sameSave ? previous.acknowledged : new WeakSet() });
  }

  const unsubscribe = context.events?.subscribe("acceptance.changed", (update) => {
    if (disposed || typeof update?.id !== "string" || !threadIDPattern.test(update.id) ||
        typeof update.before !== "string" || typeof update.title !== "string") return;
    reflectSavedTitle(update.id, update.before, update.title);
    schedule();
  });

  async function toggle(row, id) {
    const target = rowTarget(row, resolvedThreads);
    if (disposed || !id || !target || target.id !== id || busy.has(id)) return;
    const language = languageFor(preferences);
    if (connectionLost) {
      failures.set(id, "reconnecting");
      announce(errorMessage("reconnecting", language));
      schedule();
      return;
    }
    const before = liveTitle(target);
    const accepted = !parseTitle(before).accepted;
    busy.add(id);
    failures.delete(id);
    schedule();

    try {
      const result = await context.rpc.call(
        "acceptance.set", { threadID: id, accepted, language, fallbackTitle: target.raw },
        { signal: context.signal, timeoutMs: 11_000 },
      );
      if (disposed) return;
      backgroundTimeouts = 0;
      if (result?.ok && result.accepted === accepted && typeof result.title === "string") {
        const savedBefore = typeof result.before === "string" ? result.before : target.raw;
        reflectSavedTitle(id, savedBefore, result.title, target.raw);
        announce(labelFor(accepted, language));
      } else {
        const reason = result?.reason ?? "unavailable";
        failures.set(id, reason);
        announce(errorMessage(reason, language));
      }
    } catch (error) {
      if (!disposed) {
        const reason = checkConnectionError(error);
        failures.set(id, reason);
        announce(errorMessage(reason, language));
      }
    } finally {
      busy.delete(id);
      if (!disposed) {
        clearTimeout(expires.get(id));
        expires.delete(id);
        if (failures.has(id)) {
          expires.set(id, setTimeout(() => {
            failures.delete(id);
            expires.delete(id);
            schedule();
          }, 15_000));
        }
        schedule();
      }
    }
  }

  function affectsSidebar(record) {
    const element = record.target.nodeType === 1 ? record.target : record.target.parentElement;
    if (element?.closest?.(rowSelector)) return true;
    if (record.type === "attributes") {
      return record.attributeName === rowSelector.slice(1, -1) ||
        record.attributeName === sidebarSelector.slice(1, -1) ||
        (record.target === document.documentElement && record.attributeName === "lang");
    }
    return [...record.addedNodes, ...record.removedNodes].some((node) =>
      node.nodeType === 1 && (node.matches(rowSelector) || node.querySelector(rowSelector)),
    );
  }

  const observer = new MutationObserver((records) => {
    if (records.some(affectsSidebar)) schedule();
  });
  observer.observe(document.documentElement, {
    subtree: true, childList: true, characterData: true, attributes: true,
    attributeFilter: [rowID, rowKind, rowHost, rowTitle, "data-app-action-sidebar-thread-row", "data-sidebar-navigation-root", "data-thread-title", "lang"],
  });
  scan();
  const titlePoll = setInterval(refreshSavedTitles, 5000);

  function dispose() {
    if (disposed) return;
    disposed = true;
    observer.disconnect();
    document.defaultView.removeEventListener("storage", onStorage);
    document.defaultView.removeEventListener("focus", refreshSavedTitles);
    document.removeEventListener("pointerdown", closeSettings, true);
    document.removeEventListener("visibilitychange", onVisibilityChange);
    settings?.element.remove();
    unsubscribe?.();
    if (frame !== null) cancelAnimationFrame(frame);
    clearTimeout(creationTimer);
    clearInterval(titlePoll);
    for (const timer of expires.values()) clearTimeout(timer);
    for (const [row, entry] of rows) remove(row, entry);
    style.remove();
    feedback.remove();
  }

  context.onDispose(dispose);
  return {
    dispose,
    // Orbit replaces an inactive renderer with a fresh service connection.
    isActive: () => !disposed && !connectionLost,
    status: () => ({
      switches: rows.size,
      waitingForThreadID: [...rows.values()].filter(({ id }) => id === null).length,
    }),
  };
}
