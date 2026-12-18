import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { mkdtemp, readdir, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { DatabaseSync } from "node:sqlite";
import { test } from "node:test";
import { readSavedTitles, resolveClientThreads, setAcceptance } from "../service.mjs";
import { formatTitle } from "../title.mjs";

test("title formatting preserves normal titles and handles legacy status prefixes", () => {
  assert.equal(formatTitle("【已验收】  缩进", false, "zh"), "【待验收】  缩进");
  assert.equal(formatTitle("[Pending review] Original", true, "en"), "[Accepted] Original");
  assert.equal(formatTitle("已验收 添加活动", false, "zh"), "【待验收】 添加活动");
  assert.equal(formatTitle("已验收任务列表", false, "zh"), "【待验收】 已验收任务列表");
  assert.equal(formatTitle("〖待验收〗 标题", true, "zh"), "【已验收】 标题");
});

test("rejects invalid identifiers and missing Codex paths without running a child", async () => {
  const env = { CODEX_ACCEPTANCE_CODEX_PATH: "/nonexistent-codex-acceptance-test" };
  const target = { threadID: "00000000-0000-4000-8000-000000000010", accepted: true, language: "en" };
  assert.deepEqual(await setAcceptance({ ...target, threadID: "remote:other" }, { env }), {
    ok: false, reason: "invalid-request",
  });
  assert.deepEqual(await setAcceptance(target, { env }), { ok: false, reason: "codex-missing" });
});

test("resolves only unambiguous persisted local client keys", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-acceptance-mapping-"));
  const db = new DatabaseSync(join(root, ".codex-global-state.sqlite"));
  const clientThreadID = "client-new-thread:00000000-0000-4000-8000-000000000010";
  const threadID = "00000000-0000-4000-8000-000000000011";
  const anotherID = "00000000-0000-4000-8000-000000000012";
  const env = { CODEX_HOME: root };
  try {
    db.exec("CREATE TABLE settings (scope TEXT, key TEXT, value TEXT)");
    const insert = db.prepare("INSERT INTO settings VALUES (?, ?, ?)");
    const alias = JSON.stringify(clientThreadID);
    insert.run("account-a", `thread-client-id-v1:remote%3A${anotherID}`, alias);
    assert.deepEqual(resolveClientThreads([clientThreadID], env), []);
    insert.run("account-a", `thread-client-id-v1:local%3A${threadID}`, alias);
    assert.deepEqual(resolveClientThreads([clientThreadID], env), [{ clientThreadID, threadID }]);
    insert.run("account-b", `thread-client-id-v1:local%3A${anotherID}`, alias);
    assert.deepEqual(resolveClientThreads([clientThreadID], env), []);
    assert.deepEqual(resolveClientThreads(["client-new-thread:invalid"], env), []);
  } finally {
    db.close();
    await rm(root, { recursive: true, force: true });
  }
});

test("reads titles in the latest Codex state database for just the requested chat IDs", async () => {
  const root = await mkdtemp(join(tmpdir(), "codex-acceptance-titles-"));
  const id = "00000000-0000-4000-8000-000000000010";
  const other = "00000000-0000-4000-8000-000000000011";
  const env = { CODEX_SQLITE_HOME: root };
  try {
    for (const [version, title] of [[9, "Old title"], [10, "【已验收】 Renamed chat"]]) {
      const db = new DatabaseSync(join(root, `state_${version}.sqlite`));
      try {
        db.exec("CREATE TABLE threads (id TEXT PRIMARY KEY, name TEXT)");
        const insert = db.prepare("INSERT INTO threads VALUES (?, ?)");
        insert.run(id, title);
        insert.run(other, "Another chat");
      } finally {
        db.close();
      }
    }
    assert.deepEqual(readSavedTitles([id, id], env), [{ id, title: "【已验收】 Renamed chat" }]);
    assert.equal(readSavedTitles(["not a thread ID"], env), null);
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});

test("persists both statuses through the real Codex CLI in a temporary home", {
  skip: !process.env.CODEX_ACCEPTANCE_TEST_CLI,
  timeout: 20_000,
}, async () => {
  const executable = process.env.CODEX_ACCEPTANCE_TEST_CLI;
  const root = await mkdtemp(join(tmpdir(), "codex-acceptance-orbit-"));
  const env = {
    CODEX_ACCEPTANCE_CODEX_PATH: executable,
    CODEX_HOME: root,
    CODEX_SQLITE_HOME: root,
    HOME: root,
    PATH: "/usr/bin:/bin",
  };

  try {
    const id = await withFixtureServer(executable, env, async (rpc) => {
      const result = await rpc("thread/start", { cwd: root });
      const thread = result.thread.id;
      await rpc("thread/name/set", { threadId: thread, name: "Example activity" });
      return thread;
    });
    let before = "Example activity";
    for (let round = 0; round < 4; round += 1) {
      for (const [accepted, language, title] of [
        [true, "zh", "【已验收】 Example activity"],
        [false, "en", "[Pending review] Example activity"],
      ]) {
        assert.deepEqual(await setAcceptance({ threadID: id, accepted, language }, { env }), {
          ok: true, accepted, title, before,
        });
        assert.deepEqual(readSavedTitles([id], env), [{ id, title }]);
        before = title;
      }
    }
    const request = { threadId: id, includeTurns: false };
    const final = await withFixtureServer(executable, env, (rpc) => rpc("thread/read", request));
    assert.equal(final.thread.name, "[Pending review] Example activity");
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});

test("accepts an unnamed persisted chat using its displayed title, then preserves a saved rename", {
  skip: !process.env.CODEX_ACCEPTANCE_TEST_CLI,
  timeout: 20_000,
}, async () => {
  const executable = process.env.CODEX_ACCEPTANCE_TEST_CLI;
  const root = await mkdtemp(join(tmpdir(), "codex-acceptance-unnamed-"));
  const env = {
    CODEX_ACCEPTANCE_CODEX_PATH: executable,
    CODEX_HOME: root,
    CODEX_SQLITE_HOME: root,
    HOME: root,
    PATH: "/usr/bin:/bin",
  };
  try {
    const id = await withFixtureServer(executable, env, async (rpc) => {
      const result = await rpc("thread/start", { cwd: root });
      await rpc("thread/name/set", { threadId: result.thread.id, name: "Seed title" });
      return result.thread.id;
    });
    // Keep the chat persisted but reproduce Codex's nullable name field.
    const file = (await readdir(root)).find(name => /^state_\d+\.sqlite$/u.test(name));
    assert.ok(file);
    const db = new DatabaseSync(join(root, file));
    try {
      db.prepare("UPDATE threads SET name = NULL WHERE id = ?").run(id);
    } finally {
      db.close();
    }
    const current = await withFixtureServer(executable, env, (rpc) =>
      rpc("thread/read", { threadId: id, includeTurns: false }),
    );
    assert.equal(current.thread.name ?? "", "");
    assert.deepEqual(await setAcceptance({ threadID: id, accepted: true, language: "zh" }, { env }), {
      ok: false, reason: "title-unavailable",
    });
    const fallbackTitle = "/example/documents/notes.md";
    assert.deepEqual(await setAcceptance({ threadID: id, accepted: true, language: "zh", fallbackTitle }, { env }), {
      ok: true, accepted: true, title: "【已验收】 /example/documents/notes.md", before: fallbackTitle,
    });
    assert.deepEqual(readSavedTitles([id], env), [{ id, title: "【已验收】 /example/documents/notes.md" }]);
    await withFixtureServer(executable, env, (rpc) =>
      rpc("thread/name/set", { threadId: id, name: "【已验收】 New title" }),
    );
    assert.deepEqual(await setAcceptance({ threadID: id, accepted: false, language: "zh", fallbackTitle }, { env }), {
      ok: true, accepted: false, title: "【待验收】 New title", before: "【已验收】 New title",
    });
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});

async function withFixtureServer(executable, env, run) {
  const server = spawn(executable, ["app-server", "--listen", "stdio://"], {
    env, stdio: ["pipe", "pipe", "ignore"],
  });
  const output = createInterface({ input: server.stdout });
  const next = output[Symbol.asyncIterator]();
  const closed = new Promise((resolve) => server.once("close", resolve));
  server.on("error", () => output.close());
  server.stdin.on("error", () => output.close());
  const timer = setTimeout(() => server.kill(), 5_000);
  let id = 0;

  async function rpc(method, params) {
    const requestID = ++id;
    server.stdin.write(JSON.stringify({ method, id: requestID, params }) + "\n");
    for (;;) {
      const line = await next.next();
      if (line.done) throw new Error("Fixture App Server exited");
      const message = JSON.parse(line.value);
      if (message.id !== requestID) continue;
      assert.equal(message.error, undefined);
      return message.result;
    }
  }

  try {
    await rpc("initialize", { clientInfo: { name: "acceptance_fixture", version: "0.1.0" } });
    server.stdin.write('{"method":"initialized"}\n');
    return await run(rpc);
  } finally {
    clearTimeout(timer);
    output.close();
    server.stdin.end();
    if (server.exitCode === null && server.signalCode === null) server.kill();
    await closed;
  }
}
