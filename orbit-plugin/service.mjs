import { spawn } from "node:child_process";
import { accessSync, constants, readdirSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { DatabaseSync } from "node:sqlite";
import { formatTitle, isClientThreadID, parseTitle, threadIDPattern } from "./title.mjs";

const localThreadMappingPrefix = "thread-client-id-v1:local%3A";
const stateDatabasePattern = /^state_(\d+)\.sqlite$/u;

export function readSavedTitles(threadIDs, env = process.env) {
  if (!Array.isArray(threadIDs) || threadIDs.length > 64 ||
      !threadIDs.every((id) => typeof id === "string" && threadIDPattern.test(id))) return null;
  if (!threadIDs.length) return [];
  const root = env.CODEX_SQLITE_HOME || env.CODEX_HOME || join(env.HOME || homedir(), ".codex");
  let db;
  try {
    const candidates = readdirSync(root).filter((file) => stateDatabasePattern.test(file));
    candidates.sort((first, second) => Number(second.match(stateDatabasePattern)[1]) - Number(first.match(stateDatabasePattern)[1]));
    if (!candidates.length) return null;
    // The desktop sidebar can cache older names, including different names for the same ID.
    db = new DatabaseSync(join(root, candidates[0]), { readOnly: true });
    const lookup = db.prepare("SELECT name FROM threads WHERE id = ?");
    return [...new Set(threadIDs.map((id) => id.toLowerCase()))].flatMap((id) => {
      const title = lookup.get(id)?.name;
      return typeof title === "string" && title.trim() ? [{ id, title }] : [];
    });
  } catch {
    return null;
  } finally {
    db?.close();
  }
}

export function resolveClientThreads(clientThreadIDs, env = process.env) {
  if (!Array.isArray(clientThreadIDs) || clientThreadIDs.length > 64 ||
      !clientThreadIDs.every(isClientThreadID)) return [];
  const root = env.CODEX_HOME || join(env.HOME || homedir(), ".codex");
  let db;
  try {
    db = new DatabaseSync(join(root, ".codex-global-state.sqlite"), { readOnly: true });
    const lookup = db.prepare(
      "SELECT DISTINCT key FROM settings WHERE key GLOB ? AND value = ? LIMIT 2",
    );
    return [...new Set(clientThreadIDs)].flatMap((clientThreadID) => {
      const matches = lookup.all(localThreadMappingPrefix + "*", JSON.stringify(clientThreadID));
      if (matches.length !== 1) return [];
      const threadID = matches[0].key.slice(localThreadMappingPrefix.length);
      return threadIDPattern.test(threadID) ? [{ clientThreadID, threadID: threadID.toLowerCase() }] : [];
    });
  } catch {
    return [];
  } finally {
    db?.close();
  }
}

function executablePath(env) {
  if (env.CODEX_ACCEPTANCE_CODEX_PATH) {
    return isExecutable(env.CODEX_ACCEPTANCE_CODEX_PATH) ? env.CODEX_ACCEPTANCE_CODEX_PATH : undefined;
  }
  const applications = ["/Applications", join(homedir(), "Applications")];
  const bundled = applications.flatMap((directory) =>
    ["ChatGPT.app", "Codex.app"].map((app) =>
      join(directory, app, "Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"),
    ),
  );
  const path = (env.PATH ?? "").split(":").filter(Boolean);
  return [...bundled, ...[...path, "/opt/homebrew/bin", "/usr/local/bin"].map((dir) => join(dir, "codex"))]
    .find(isExecutable);
}

function isExecutable(path) {
  try {
    accessSync(path, constants.X_OK);
    return true;
  } catch {
    return false;
  }
}

export async function setAcceptance(payload, { signal, env = process.env } = {}) {
  const { threadID, accepted, language, fallbackTitle } = payload ?? {};
  if (typeof threadID !== "string" || !threadIDPattern.test(threadID) ||
      typeof accepted !== "boolean" || !["zh", "en"].includes(language)) {
    return { ok: false, reason: "invalid-request" };
  }
  if (signal?.aborted) return { ok: false, reason: "unavailable" };
  const executable = executablePath(env);
  if (!executable) return { ok: false, reason: "codex-missing" };

  const server = spawn(executable, ["app-server", "--listen", "stdio://"], {
    cwd: homedir(),
    env,
    stdio: ["pipe", "pipe", "ignore"],
  });
  const exited = new Promise((resolve) => {
    server.once("exit", resolve);
    server.once("error", resolve);
  });
  const lines = createInterface({ input: server.stdout, crlfDelay: Infinity });
  let nextID = 0;
  let pending;
  let failed = false;

  function fail() {
    failed = true;
    pending?.reject(new Error("Codex App Server stopped responding"));
    pending = undefined;
  }

  const timeout = setTimeout(fail, 9_000);
  signal?.addEventListener("abort", fail, { once: true });
  server.on("error", fail);
  server.stdin.on("error", fail);
  server.stdout.on("error", fail);
  lines.on("close", fail);
  lines.on("line", (line) => {
    if (!pending) return;
    let message;
    try {
      message = JSON.parse(line);
    } catch {
      return;
    }
    if (!message || message.id !== pending.id) return;
    const received = pending;
    pending = undefined;
    if (message.error || !Object.hasOwn(message, "result")) {
      received.reject(new Error("Codex App Server rejected the operation"));
    } else {
      received.resolve(message.result);
    }
  });

  function request(method, params) {
    return new Promise((resolve, reject) => {
      if (failed) return reject(new Error("Codex App Server is closed"));
      const id = ++nextID;
      pending = { id, resolve, reject };
      server.stdin.write(JSON.stringify({ id, method, params }) + "\n");
    });
  }

  const lookup = { threadId: threadID, includeTurns: false };
  try {
    await request("initialize", { clientInfo: { name: "codex_acceptance_orbit", version: "0.1.0" } });
    server.stdin.write('{"method":"initialized"}\n');

    const current = (await request("thread/read", lookup))?.thread;
    if (current?.id?.toLowerCase() !== threadID.toLowerCase()) {
      return { ok: false, reason: "title-unavailable" };
    }
    // Some persisted chats only have a title derived by the desktop sidebar.
    const before = typeof current.name === "string" && current.name.trim()
      ? current.name
      : typeof fallbackTitle === "string" ? fallbackTitle.trim() : "";
    if (!before) {
      return { ok: false, reason: "title-unavailable" };
    }

    const title = formatTitle(before, accepted, language);
    if (current.name !== title) {
      await request("thread/name/set", { threadId: threadID, name: title });
      const updated = (await request("thread/read", lookup))?.thread;
      if (updated?.name !== title) return { ok: false, reason: "unconfirmed" };
    }
    return { ok: true, accepted: parseTitle(title).accepted, title, before };
  } catch {
    return { ok: false, reason: "unavailable" };
  } finally {
    clearTimeout(timeout);
    signal?.removeEventListener("abort", fail);
    lines.close();
    server.stdin.end();
    if (server.exitCode === null && server.signalCode === null) {
      server.kill();
      const forceExit = setTimeout(() => {
        if (server.exitCode === null && server.signalCode === null) server.kill("SIGKILL");
      }, 750);
      await exited;
      clearTimeout(forceExit);
    }
  }
}

export function activate(context) {
  const busy = new Set();
  context.rpc.handle("acceptance.resolve", (payload) => resolveClientThreads(payload?.clientThreadIDs));
  context.rpc.handle("acceptance.titles", (payload) => readSavedTitles(payload?.threadIDs));
  context.rpc.handle("acceptance.set", async (payload, request) => {
    const id = typeof payload?.threadID === "string" ? payload.threadID.toLowerCase() : undefined;
    if (busy.has(id)) return { ok: false, reason: "busy" };
    busy.add(id);
    try {
      const result = await setAcceptance(payload, { signal: request.signal });
      if (result.ok) context.events.publish("acceptance.changed", { id, before: result.before, title: result.title });
      return result;
    } finally {
      busy.delete(id);
    }
  });
}
