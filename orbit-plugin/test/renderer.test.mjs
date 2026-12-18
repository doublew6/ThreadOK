import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { test } from "node:test";
import { Window } from "happy-dom";

const script = await readFile(new URL("../dist/renderer.js", import.meta.url), "utf8");
const firstID = "00000000-0000-4000-8000-000000000001";
const secondID = "00000000-0000-4000-8000-000000000002";
const thirdID = "00000000-0000-4000-8000-000000000003";
const selector = ".codex-acceptance-sidebar-switch";
const titleSelector = "[data-thread-title]";

function row(window, id, title, { host = "local", link = false, bareID = false, sidebar = true } = {}) {
  const row = window.document.createElement("div");
  row.setAttribute("data-app-action-sidebar-thread-row", "");
  row.setAttribute("data-app-action-sidebar-thread-kind", "local");
  row.setAttribute("data-app-action-sidebar-thread-id", bareID ? id : `local:${id}`);
  row.setAttribute("data-app-action-sidebar-thread-host-id", host);
  row.setAttribute("data-app-action-sidebar-thread-title", title);
  const titleNode = window.document.createElement("span");
  titleNode.setAttribute("data-thread-title", "");
  const marquee = window.document.createElement("span");
  marquee.setAttribute("data-marquee-content", "");
  marquee.textContent = title;
  titleNode.append(marquee);
  const titleParent = link ? window.document.createElement("a") : row;
  if (link) {
    titleParent.href = "#native-chat";
    row.append(titleParent);
  }
  titleParent.append(titleNode);
  let container = window.document.body;
  if (sidebar) {
    container = window.document.querySelector("[data-sidebar-navigation-root]") ?? window.document.createElement("nav");
    if (!container.isConnected) {
      container.setAttribute("data-sidebar-navigation-root", "");
      window.document.body.append(container);
    }
  }
  container.append(row);
  return row;
}

function start(window, rpc, events, readTitles = async () => []) {
  const compile = new Function(
    "document", "navigator", "MutationObserver", "getComputedStyle",
    "requestAnimationFrame", "cancelAnimationFrame",
    script + "\nreturn CodexPlugin;",
  );
  const plugin = compile(
    window.document, window.navigator, window.MutationObserver,
    window.getComputedStyle.bind(window), window.requestAnimationFrame.bind(window),
    window.cancelAnimationFrame.bind(window),
  );
  return plugin.activate({
    events,
    rpc: { call: (method, params, options) => method === "acceptance.titles" ? readTitles(params) : rpc(method, params, options) },
    onDispose() {},
  });
}

async function until(check, attempts = 25) {
  for (let attempt = 0; attempt < attempts; attempt += 1) {
    if (check()) return;
    await new Promise((resolve) => setTimeout(resolve, 12));
  }
  assert.fail("Expected sidebar update did not arrive");
}

test("updates the clicked native row by ID and keeps title nodes owned by Codex", async () => {
  const window = new Window();
  window.document.documentElement.lang = "zh-CN";
  const a = row(window, firstID, "相同的标题");
  const b = row(window, secondID, "相同的标题");
  const calls = [];
  let nativeClicks = 0;
  b.addEventListener("click", () => { nativeClicks += 1; });
  const plugin = start(window, async (method, payload) => {
    calls.push({ method, ...payload });
    return { ok: true, accepted: payload.accepted, title: payload.accepted ? "【已验收】 相同的标题" : "【待验收】 相同的标题" };
  });

  try {
    assert.equal(b.firstElementChild.matches(selector), true);
    assert.equal(b.querySelector(selector).textContent, "待验");
    b.querySelector(selector).querySelector("span:last-child").click();
    await until(() => b.querySelector(selector).textContent === "已验");
    assert.deepEqual(calls, [{ method: "acceptance.set", threadID: secondID, accepted: true, language: "zh", fallbackTitle: "相同的标题" }]);
    assert.equal(nativeClicks, 0);
    assert.equal(a.querySelector(selector).textContent, "待验");

    const native = b.querySelector(titleSelector);
    const marquee = native.firstElementChild;
    marquee.textContent = "【已验收】 相同的标题";
    b.setAttribute("data-app-action-sidebar-thread-title", marquee.textContent);
    await until(() => native.textContent === "相同的标题");
    assert.equal(native.firstElementChild, marquee);
    assert.equal(b.getAttribute("data-app-action-sidebar-thread-title"), "【已验收】 相同的标题");
    b.querySelector(selector).click();
    await until(() => b.querySelector(selector).textContent === "待验");
    assert.equal(calls[1].accepted, false);
    native.click();
    assert.equal(nativeClicks, 1);
  } finally {
    plugin.dispose();
    assert.equal(window.document.querySelectorAll(selector).length, 0);
    assert.equal(b.querySelector(titleSelector).textContent, "【已验收】 相同的标题");
    await window.close();
  }
});

test("adds English controls to newly rendered local chats, skips remote and invalid rows", async () => {
  const window = new Window();
  window.document.documentElement.lang = "en-US";
  const plugin = start(window, async () => ({ ok: false, reason: "title-unavailable" }));
  try {
    const remote = row(window, firstID, "Remote", { host: "other-host" });
    const pending = row(window, "new-draft", "New chat");
    const projectPage = row(window, thirdID, "Project page", { sidebar: false });
    const local = row(window, thirdID, "[Accepted] Native link", { link: true, bareID: true });
    await until(() => Boolean(local.querySelector(selector)));
    const control = local.querySelector(selector);
    assert.equal(control.textContent, "OK");
    assert.equal(control.nextElementSibling.tagName, "A");
    assert.equal(remote.querySelector(selector), null);
    assert.equal(pending.querySelector(selector), null);
    assert.equal(projectPage.querySelector(selector), null);
    control.click();
    await until(() => control.hasAttribute("data-error"));
    assert.equal(control.getAttribute("aria-checked"), "true");
    assert.equal(control.textContent, "Retry");
    assert.match(control.title, /save the chat title/u);
    assert.equal(plugin.isActive(), true);
    local.remove();
    await until(() => plugin.status().switches === 0);
  } finally {
    plugin.dispose();
    await window.close();
  }
});

test("shows pending review as soon as a new chat appears and enables it when the chat is saved", async () => {
  const window = new Window();
  window.document.documentElement.lang = "zh-CN";
  const clientID = `client-new-thread:${firstID}`;
  let saved = false;
  let lookups = 0;
  const calls = [];
  const plugin = start(window, async (method, payload) => {
    if (method === "acceptance.resolve") {
      assert.deepEqual(payload.clientThreadIDs, [clientID]);
      lookups += 1;
      return saved ? [{ clientThreadID: clientID, threadID: secondID }] : [];
    }
    calls.push({ method, ...payload });
    return { ok: true, accepted: true, title: "【已验收】 New conversation" };
  });
  try {
    const chat = row(window, clientID, "First message preview");
    const remote = row(window, clientID, "Remote", { host: "other-host" });
    const control = () => chat.querySelector(selector);
    await until(() => control()?.textContent === "待验");
    assert.equal(control().disabled, true);
    assert.equal(control().getAttribute("aria-checked"), "false");
    assert.equal(remote.querySelector(selector), null);
    control().click();
    assert.deepEqual(calls, []);

    await until(() => lookups > 0, 70);
    assert.equal(control().disabled, true);
    // Codex can save the mapping without modifying the sidebar row.
    saved = true;
    await until(() => control() && !control().disabled, 70);
    assert.equal(chat.querySelectorAll(selector).length, 1);
    control().click();
    await until(() => control().textContent === "已验");
    assert.deepEqual(calls, [{ method: "acceptance.set", threadID: secondID, accepted: true, language: "zh", fallbackTitle: "First message preview" }]);
  } finally {
    plugin.dispose();
    await window.close();
  }
});

test("a save from another window updates this row and yields to later native edits", async () => {
  const window = new Window();
  window.document.documentElement.lang = "en";
  let onUpdate;
  const plugin = start(window, () => assert.fail("This window did not request a write"), {
    subscribe(topic, callback) {
      assert.equal(topic, "acceptance.changed");
      onUpdate = callback;
      return () => { onUpdate = undefined; };
    },
  });
  try {
    onUpdate({ id: firstID, before: "Original", title: "[Accepted] Original" });
    const chat = row(window, firstID, "Original");
    const renameNatively = (title) => {
      chat.setAttribute("data-app-action-sidebar-thread-title", title);
      chat.querySelector("[data-marquee-content]").firstChild.data = title;
    };
    await until(() => chat.querySelector(selector)?.textContent === "OK");
    renameNatively("[Accepted] Original");
    await until(() => chat.querySelector(titleSelector).textContent === "Original");
    renameNatively("Original");
    await until(() => chat.querySelector(selector).textContent === "Review");
    assert.equal(chat.querySelector(titleSelector).textContent, "Original");
  } finally {
    plugin.dispose();
    assert.equal(onUpdate, undefined);
    await window.close();
  }
});

test("a saved client-key row updates when its native title is stale and the save is idempotent", async () => {
  const window = new Window();
  window.document.documentElement.lang = "zh-CN";
  const clientID = `client-new-thread:${firstID}`;
  const chat = row(window, clientID, "Example chat");
  const control = () => chat.querySelector(selector);
  const calls = [];
  let savedTitle = "【已验收】 Example chat";
  let onUpdate;
  const plugin = start(window, async (method, payload) => {
    if (method === "acceptance.resolve") return [{ clientThreadID: clientID, threadID: secondID }];
    calls.push(payload);
    const before = savedTitle;
    savedTitle = payload.accepted ? "【已验收】 Example chat" : "【待验收】 Example chat";
    onUpdate({ id: secondID, before, title: savedTitle });
    return { ok: true, accepted: payload.accepted, before, title: savedTitle };
  }, {
    subscribe(_topic, callback) {
      onUpdate = callback;
      return () => {};
    },
  });

  try {
    await until(() => !control().disabled, 70);
    assert.equal(control().textContent, "待验");
    control().click();
    await until(() => control().textContent === "已验");
    control().click();
    await until(() => control().textContent === "待验");
    assert.deepEqual(calls.map(({ accepted }) => accepted), [true, false]);
  } finally {
    plugin.dispose();
    await window.close();
  }
});

test("language and color settings update short labels and survive reactivation", async () => {
  const window = new Window({ url: "https://example.test/" });
  window.document.documentElement.lang = "en";
  const chat = row(window, firstID, "[Accepted] Example");
  const noTitleChange = () => assert.fail("Preferences must not rename chats");
  const plugin = start(window, noTitleChange);
  let reopened;
  try {
    const control = () => chat.querySelector(selector);
    const panel = window.document.querySelector(".codex-acceptance-settings");
    assert.equal(control().textContent, "OK");
    assert.equal(control().style.getPropertyValue("--acceptance-accent"), "#2d6af5");
    const language = panel.querySelector('[data-preference="language"]');
    language.value = "zh";
    language.dispatchEvent(new window.Event("change"));
    const purple = panel.querySelector('input[value="purple"]');
    assert.equal(panel.querySelectorAll('[data-palette] input[type="radio"]').length, 4);
    purple.click();
    await until(() => control().textContent === "已验");
    assert.equal(control().title, "已验收");
    assert.equal(control().style.getPropertyValue("--acceptance-accent"), "#7548dd");
    assert.equal(purple.checked, true);
    assert.equal(panel.querySelector("summary").getAttribute("aria-label"), "验收设置");

    plugin.dispose();
    assert.equal(panel.isConnected, false);
    reopened = start(window, noTitleChange);
    assert.equal(control().textContent, "已验");
    assert.equal(control().style.getPropertyValue("--acceptance-accent"), "#7548dd");
    assert.equal(window.document.querySelector('.codex-acceptance-settings input[value="purple"]').checked, true);
  } finally {
    reopened?.dispose();
    plugin.dispose();
    await window.close();
  }
});

test("an RPC timeout lets Orbit reload the sidebar without repeating an unconfirmed click", async () => {
  const window = new Window();
  window.document.documentElement.lang = "zh-CN";
  const chat = row(window, firstID, "Example chat");
  const other = row(window, secondID, "【已验收】 Another chat");
  const control = () => chat.querySelector(selector);
  let attempts = 0;
  const plugin = start(window, async () => {
    attempts += 1;
    throw new Error("RPC timed out");
  });
  let reloaded;
  try {
    control().click();
    await until(() => control()?.hasAttribute("data-error"));
    assert.equal(plugin.isActive?.(), false, "Orbit should consider the renderer inactive");
    assert.equal(control().textContent, "重连中");
    assert.equal(control().getAttribute("aria-checked"), "false");
    assert.equal(other.querySelector(selector).textContent, "已验");
    control().click();
    assert.equal(attempts, 1);
    plugin.dispose();
    reloaded = start(window, async (_method, payload) => {
      attempts += 1;
      return { ok: true, accepted: payload.accepted, title: "【已验收】 Example chat" };
    });
    assert.equal(attempts, 1);
    assert.equal(reloaded.isActive?.(), true);
    control().click();
    await until(() => control().textContent === "已验");
    assert.equal(attempts, 2);
  } finally {
    reloaded?.dispose();
    plugin.dispose();
    await window.close();
  }
});

test("keeps saved labels and accepts clicks after a single background title timeout", async () => {
  const window = new Window();
  window.document.documentElement.lang = "zh-CN";
  const reviewed = row(window, firstID, "【已验收】 Reviewed chat");
  const pending = row(window, secondID, "Pending chat");
  let lookups = 0;
  let writes = 0;
  const plugin = start(window, async (method, payload) => {
    assert.equal(method, "acceptance.set");
    assert.equal(payload.threadID, secondID);
    writes += 1;
    return { ok: true, accepted: true, title: "【已验收】 Pending chat" };
  }, undefined, async () => {
    lookups += 1;
    throw new Error("RPC timed out");
  });
  try {
    await Promise.resolve();
    assert.equal(lookups, 1);
    assert.equal(plugin.isActive(), true);
    assert.equal(reviewed.querySelector(selector).textContent, "已验");
    assert.equal(pending.querySelector(selector).textContent, "待验");
    pending.querySelector(selector).click();
    await until(() => pending.querySelector(selector).textContent === "已验");
    assert.equal(writes, 1);
  } finally {
    plugin.dispose();
    await window.close();
  }
});

test("requests a reconnect after repeated background timeouts while preserving all labels", async () => {
  const window = new Window();
  window.document.documentElement.lang = "zh-CN";
  const reviewed = row(window, firstID, "【已验收】 Reviewed chat");
  const pending = row(window, secondID, "Pending chat");
  const plugin = start(window, () => assert.fail("Background reads must not write"), undefined, async () => {
    throw new Error("RPC timed out");
  });
  try {
    for (let next = 0; next < 2; next += 1) {
      await Promise.resolve();
      window.dispatchEvent(new window.Event("focus"));
    }
    const reviewedControl = reviewed.querySelector(selector);
    await until(() => reviewedControl.title.includes("重新连接"));
    assert.equal(plugin.isActive(), false);
    assert.equal(reviewedControl.textContent, "已验");
    assert.equal(pending.querySelector(selector).textContent, "待验");
  } finally {
    plugin.dispose();
    await window.close();
  }
});

test("a client-thread lookup with a missing Orbit binding requests reconnection", async () => {
  const window = new Window();
  const chat = row(window, `client-new-thread:${firstID}`, "Example chat");
  let failures = 0;
  const plugin = start(window, async (method) => {
    assert.equal(method, "acceptance.resolve");
    failures += 1;
    throw new Error("Plugin service is unavailable");
  });
  try {
    assert.equal(chat.querySelector(selector).disabled, true);
    await until(() => failures > 0, 70);
    assert.equal(plugin.isActive?.(), false);
  } finally {
    plugin.dispose();
    await window.close();
  }
});

test("reflects a confirmed click while Codex suspends animation frames", async () => {
  const window = new Window();
  window.document.documentElement.lang = "zh-CN";
  let visibility = "visible";
  Object.defineProperty(window.document, "visibilityState", { get: () => visibility });
  window.requestAnimationFrame = () => 1;

  const chat = row(window, firstID, "Example chat");
  const control = () => chat.querySelector(selector);
  const calls = [];
  const plugin = start(window, async (method, payload) => {
    calls.push({ method, ...payload });
    return { ok: true, accepted: true, title: "【已验收】 Example chat" };
  });
  try {
    control().click();
    visibility = "hidden";
    window.document.dispatchEvent(new window.Event("visibilitychange"));
    await until(() => control().textContent === "已验");
    assert.deepEqual(calls, [{ method: "acceptance.set", threadID: firstID, accepted: true, language: "zh", fallbackTitle: "Example chat" }]);
    assert.equal(control().disabled, false);
  } finally {
    plugin.dispose();
    await window.close();
  }
});

test("enables an already-mapped client-key row in a hidden Codex window", async () => {
  const window = new Window();
  Object.defineProperty(window.document, "visibilityState", { value: "hidden" });
  window.requestAnimationFrame = () => 1;
  const clientID = `client-new-thread:${firstID}`;
  const chat = row(window, clientID, "Example chat");
  const control = () => chat.querySelector(selector);
  const plugin = start(window, async (method, payload) => {
    assert.equal(method, "acceptance.resolve");
    assert.deepEqual(payload.clientThreadIDs, [clientID]);
    return [{ clientThreadID: clientID, threadID: secondID }];
  });
  try {
    assert.equal(control().disabled, true);
    await until(() => !control().disabled, 70);
    assert.equal(control().hasAttribute("data-chat-creating"), false);
  } finally {
    plugin.dispose();
    await window.close();
  }
});

test("keeps accepting clicks through four review round trips without a native title refresh", async () => {
  const window = new Window();
  window.document.documentElement.lang = "zh-CN";
  const chat = row(window, firstID, "Example chat");
  const control = () => chat.querySelector(selector);
  const calls = [];
  let title = "Example chat";
  const plugin = start(window, async (method, payload) => {
    assert.equal(method, "acceptance.set");
    assert.equal(payload.threadID, firstID);
    const before = title;
    title = payload.accepted ? "【已验收】 Example chat" : "【待验收】 Example chat";
    calls.push(payload.accepted);
    return { ok: true, accepted: payload.accepted, title, before };
  });
  try {
    for (let round = 0; round < 4; round += 1) {
      for (const accepted of [true, false]) {
        control().click();
        await until(() => control().getAttribute("aria-checked") === String(accepted));
        assert.equal(control().disabled, false);
      }
    }
    assert.deepEqual(calls, [true, false, true, false, true, false, true, false]);
  } finally {
    plugin.dispose();
    await window.close();
  }
});

test("includes the native displayed title when marking a persisted unnamed chat", async () => {
  const window = new Window();
  window.document.documentElement.lang = "zh-CN";
  const title = "/example/documents/notes.md";
  const chat = row(window, firstID, title);
  const control = () => chat.querySelector(selector);
  const plugin = start(window, async (method, payload) => {
    assert.equal(method, "acceptance.set");
    assert.equal(payload.fallbackTitle, title);
    return { ok: true, accepted: true, title: "【已验收】 " + title, before: title };
  });
  try {
    assert.equal(control().textContent, "待验");
    control().click();
    await until(() => control().textContent === "已验");
    assert.equal(chat.querySelector(titleSelector).textContent, title);
  } finally {
    plugin.dispose();
    await window.close();
  }
});

test("uses the saved title and status when the same chat has two different cached sidebar titles", async () => {
  const window = new Window();
  window.document.documentElement.lang = "zh-CN";
  const first = row(window, firstID, "Old project title");
  const second = row(window, firstID, "Old pinned title");
  const labels = () => [first, second].map(chat => chat.querySelector(selector).textContent);
  const titles = () => [first, second].map(chat => chat.querySelector(titleSelector).textContent);
  let saved = "【已验收】 Renamed chat";
  let toggles = 0;
  const plugin = start(window, async (method, payload) => {
    assert.equal(method, "acceptance.set");
    assert.equal(payload.threadID, firstID);
    assert.equal(payload.accepted, false);
    toggles += 1;
    const before = saved;
    saved = "【待验收】 Renamed chat";
    return { ok: true, accepted: false, title: saved, before };
  }, undefined, async ({ threadIDs }) => {
    assert.deepEqual(threadIDs, [firstID]);
    return [{ id: firstID, title: saved }];
  });
  try {
    await until(() => labels().every(label => label === "已验"));
    assert.deepEqual(titles(), ["Renamed chat", "Renamed chat"]);
    second.querySelector(selector).click();
    await until(() => labels().every(label => label === "待验"));
    assert.equal(toggles, 1);
    assert.deepEqual(titles(), ["Renamed chat", "Renamed chat"]);

    saved = "【待验收】 Renamed again";
    window.dispatchEvent(new window.Event("focus"));
    await until(() => titles().every(title => title === "Renamed again"));
    assert.equal(first.getAttribute("data-app-action-sidebar-thread-title"), "Old project title");
  } finally {
    plugin.dispose();
    assert.deepEqual(titles(), ["Old project title", "Old pinned title"]);
    await window.close();
  }
});
