// A settings change made from a client (the native app, the terminal) must not undo
// what was written to the config file since the pool last read it (2026-11-27). The
// settings writer used to rebuild the whole account list from memory, so one routing
// change reverted a fresher token or removed an account enrolled moments earlier.
// Real worker, throwaway config, fake key, local stub upstream.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { spawn } from 'node:child_process';
import { mkdtemp, readFile, writeFile, rename, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { getFreePort, proxyRequest, sleep } from './fixtures/reload-pty-harness.js';

const cliPath = fileURLToPath(new URL('../src/index.js', import.meta.url));
const expiresAt = Date.now() + 3600_000;
const claude = { name: 'a1', type: 'oauth', accountUuid: 'u1', accessToken: 'stale-access', refreshToken: 'stale-grant', expiresAt };

function startUpstream() {
  const server = http.createServer((req, res) => {
    req.resume();
    req.on('end', () => { res.writeHead(200, { 'content-type': 'application/json' }); res.end('{"ok":true}'); });
  });
  return new Promise(r => server.listen(0, '127.0.0.1', () => r({ server, port: server.address().port })));
}

function control(port, command) {
  return new Promise((resolve, reject) => {
    const body = JSON.stringify(command);
    const req = http.request({ host: '127.0.0.1', port, path: '/maxpool/control', method: 'POST', agent: false,
      headers: { 'content-type': 'application/json', 'x-api-key': 'tc-test', 'content-length': Buffer.byteLength(body) } }, res => {
      let text = '';
      res.setEncoding('utf8');
      res.on('data', d => { text += d; });
      res.on('end', () => resolve({ status: res.statusCode, body: JSON.parse(text) }));
    });
    req.on('error', reject);
    req.end(body);
  });
}

test('a settings change from a client keeps a fresher token, a new account and an outside cap edit', { timeout: 60_000 }, async t => {
  const dir = await mkdtemp(join(tmpdir(), 'maxpool-control-settings-'));
  const upstream = await startUpstream();
  const port = await getFreePort();
  const configPath = join(dir, 'config.json');
  await writeFile(configPath, JSON.stringify({
    proxy: { host: '127.0.0.1', port, apiKey: 'tc-test' },
    upstream: `http://127.0.0.1:${upstream.port}`,
    updateCheck: true,
    // Account sync stays off for the whole test: the edits below must survive the save
    // itself, not a later re-read of the file.
    sync: { accountsIntervalMs: 600_000 },
    accounts: [claude],
    providers: [{ name: 'glm', provider: 'zai', authToken: 'stub', enabled: true }],
  }) + '\n');
  const env = { ...process.env, MAXPOOL_CONFIG: configPath, MAXPOOL_FORCE_SUPERVISOR: '1',
    MAXPOOL_DISABLE_SLEEP_GUARD: '1', MAXPOOL_DISABLE_QUOTA_PROBE: '1' };
  delete env.MAXPOOL_SERVER_WORKER;
  delete env.MAXPOOL_RELOAD_WORKER;
  const child = spawn(process.execPath, [cliPath, 'server'], { env, stdio: ['ignore', 'pipe', 'pipe'], detached: true });
  let out = '';
  child.stdout.on('data', d => { out += d; });
  child.stderr.on('data', d => { out += d; });
  t.after(async () => {
    try { process.kill(-child.pid, 'SIGKILL'); } catch { /* gone */ }
    await new Promise(r => { if (child.exitCode != null || child.signalCode != null) r(); else { child.once('exit', r); setTimeout(r, 3000).unref(); } });
    await new Promise(r => upstream.server.close(r));
    await rm(dir, { recursive: true, force: true });
  });

  const deadline = Date.now() + 30_000;
  let first = null;
  while (Date.now() < deadline && first?.status !== 200) { first = await proxyRequest(port); await sleep(100); }
  assert.ok(first?.status === 200 && first.worker, `precondition: the pool came up and served:\n${out}`);

  const read = async () => JSON.parse(await readFile(configPath, 'utf8'));
  const replaceDisk = async mutate => {
    const next = await read();
    await mutate(next);
    await writeFile(configPath + '.fixture', JSON.stringify(next));
    await rename(configPath + '.fixture', configPath);
  };

  // Written by someone else while the pool runs: a renewed grant, a second account, a cap set by hand.
  const fresher = { ...claude, accessToken: 'fresh-access', refreshToken: 'fresh-grant' };
  const added = { ...claude, name: 'a2', accountUuid: 'u2' };
  await replaceDisk(disk => {
    disk.accounts = [{ ...fresher, capUtilization: 0.25 }, added];
    disk.routing = { ...disk.routing, perPerson: { enabled: false } };
    disk.scheduler = { ...disk.scheduler, stickyBusyBudgetMs: 4321 };
  });

  const commands = [
    { type: 'set-routing-mode', payload: { mode: 'prefer-zai' } },
    { type: 'set-preferred-account', payload: { name: 'a1' } },
    { type: 'set-account-enabled', payload: { name: 'a1', enabled: false } },
    { type: 'set-account-enabled', payload: { name: 'a1', enabled: true } },
    { type: 'set-automatic-updates', payload: { enabled: false } },
  ];
  let enabledSoFar;
  for (const command of commands) {
    const reply = await control(port, command);
    assert.equal(reply.status, 200, `${command.type}: ${JSON.stringify(reply.body)}`);
    assert.equal(reply.body.ok, true, `${command.type}: ${JSON.stringify(reply.body)}`);
    const disk = await read();
    // Only the enable commands write `enabled`; the other commands leave the row exactly as written.
    const expectedFirst = command.type === 'set-account-enabled'
      ? { ...fresher, capUtilization: 0.25, enabled: command.payload.enabled }
      : { ...fresher, capUtilization: 0.25, ...(enabledSoFar === undefined ? {} : { enabled: enabledSoFar }) };
    if (command.type === 'set-account-enabled') enabledSoFar = command.payload.enabled;
    assert.deepEqual(disk.accounts[0], expectedFirst,
      `${command.type} reverted the fresher grant or the hand-set cap`);
    assert.deepEqual(disk.accounts[1], added, `${command.type} removed the account added on disk`);
    assert.equal(disk.routing.perPerson.enabled, false, 'the disk-side per-person switch is preserved');
    assert.equal(disk.scheduler.stickyBusyBudgetMs, 4321, 'the disk-side scheduler setting is preserved');
  }
  const final = await read();
  assert.equal(final.scheduler?.routingMode, 'prefer-zai', 'the routing change reached disk');
  assert.equal(final.autoUpdate, false, 'the update toggle reached disk');
});
