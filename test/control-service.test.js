import { test } from 'node:test';
import assert from 'node:assert/strict';
import { ControlError, ControlService } from '../src/control-service.js';

function fixture() {
  const accounts = [
    { name: 'claude', type: 'oauth', enabled: true, accountUuid: 'u1', capUtilization: null, inFlight: 0 },
    { name: 'glm', type: 'provider', provider: 'zai', enabled: true, capUtilization: null, inFlight: 0 },
  ];
  const am = {
    accounts,
    routingMode: 'automatic',
    preferredAccountName: null,
    scheduler: { routingMode: 'balance' },
    getStatus: () => ({ accounts: accounts.map(a => ({ ...a })), routing: { mode: am.routingMode } }),
    setProviderRoutingMode(mode) { this.scheduler.routingMode = mode; return true; },
    setRoutingMode(mode, name) { this.routingMode = mode; this.preferredAccountName = name || null; return true; },
    setAccountEnabled(index, enabled) { this.accounts[index].enabled = enabled; return true; },
    removeAccount(index) { this.accounts.splice(index, 1); return true; },
  };
  const config = {
    accounts: [{ name: 'claude', type: 'oauth', accountUuid: 'u1', enabled: true }],
    providers: [{ name: 'glm', provider: 'zai', enabled: true }],
    routing: { mode: 'automatic', preferredAccount: null },
    scheduler: { routingMode: 'balance', crossProviderFallbackPolicy: 'always' },
    updateCheck: true,
    autoUpdate: false,
    autoApply: false,
  };
  let saves = 0;
  const service = new ControlService({
    accountManager: am,
    config,
    persistConfig: async () => { saves++; },
    syncAccounts: async () => 2,
    getUpstreamSyncStatus: () => ({
      state: 'failed', phase: 'merge', checkedAt: '2026-08-19T09:00:00Z',
      lastSuccessAt: '2026-08-19T03:00:00Z', installedVersion: '1.6.1',
      installedRevision: '80d5ed4', availableVersion: '1.7.1',
      availableRevision: 'aac169c', error: 'The update could not be merged.',
    }),
    getSelfUpdateStatus: () => ({
      state: 'update-available', phase: null, checkedAt: '2026-11-06T09:00:00Z',
      updatedAt: '2026-11-05T22:14:00Z', runningVersion: '1.24.66',
      latestRevision: 'main@46bd61f', toRevision: 'f76a6ba', error: null,
      lastFailedAt: '2026-11-06T08:12:00Z', lastError: 'linked checkout has uncommitted changes',
    }),
    getActivity: () => ({
      activeCount: 1, sessionCount: 1,
      active: [{ id: '7', method: 'POST', path: '/v1/messages', account: 'glm' }],
      recent: [{ id: '1', message: 'POST /v1/messages → glm (200, 1.2s)' }],
    }),
  });
  return { service, am, config, saves: () => saves };
}

test('snapshot exposes safe control metadata', () => {
  const { service } = fixture();
  const snapshot = service.snapshot();
  assert.equal(snapshot.control.automaticUpdates, false);
  assert.equal(snapshot.control.capabilities.addAccounts, false);
  assert.equal(snapshot.control.capabilities.setAccountCap, true);
  assert.equal(typeof snapshot.control.backendPid, 'number');
  assert.equal(snapshot.upstreamSync.state, 'failed');
  assert.equal(snapshot.upstreamSync.installedVersion, '1.6.1');
  assert.equal(snapshot.upstreamSync.availableVersion, '1.7.1');
  assert.equal(snapshot.selfUpdate.state, 'update-available');
  assert.equal(snapshot.selfUpdate.lastError, 'linked checkout has uncommitted changes');
  assert.equal(snapshot.activity.activeCount, 1);
  assert.equal(snapshot.activity.recent.length, 1);
});

test('routing and account commands update runtime and persistent config', async () => {
  const { service, am, config, saves } = fixture();
  await service.execute({ type: 'set-routing-mode', payload: { mode: 'prefer-zai' } });
  assert.equal(am.scheduler.routingMode, 'prefer-zai');
  assert.equal(config.scheduler.routingMode, 'prefer-zai');
  assert.equal('crossProviderFallbackPolicy' in config.scheduler, false);

  await service.execute({ type: 'set-preferred-account', payload: { name: 'claude' } });
  assert.equal(am.preferredAccountName, 'claude');
  await service.execute({ type: 'set-account-enabled', payload: { name: 'claude', enabled: false } });
  assert.equal(am.accounts[0].enabled, false);
  assert.equal(config.routing.mode, 'automatic');
  assert.equal(saves(), 3);
});

test('rename and delete refuse transient or busy accounts', async () => {
  const { service, am } = fixture();
  await assert.rejects(
    service.execute({ type: 'rename-account', payload: { name: 'missing', newName: 'new' } }),
    error => error instanceof ControlError && error.status === 404,
  );
  am.accounts[0].inFlight = 1;
  await assert.rejects(
    service.execute({ type: 'delete-account', payload: { name: 'claude' } }),
    error => error.code === 'account_busy',
  );
});

test('automatic update command controls the complete update chain', async () => {
  const { service, config } = fixture();
  await service.execute({ type: 'set-automatic-updates', payload: { enabled: true } });
  assert.equal(config.updateCheck, true);
  assert.equal(config.autoUpdate, true);
  assert.equal(config.autoApply, true);
});

test('account cap command persists configured accounts and updates runtime state', async () => {
  const { service, am, config } = fixture();
  await service.execute({ type: 'set-account-cap', payload: { name: 'claude', capUtilization: 0.5 } });
  assert.equal(config.accounts[0].capUtilization, 0.5);
  assert.equal(am.accounts[0].capUtilization, 0.5);

  await service.execute({ type: 'set-account-cap', payload: { name: 'claude', capUtilization: null } });
  assert.equal('capUtilization' in config.accounts[0], false);
  assert.equal(am.accounts[0].capUtilization, null);

  await assert.rejects(
    service.execute({ type: 'set-account-cap', payload: { name: 'claude', capUtilization: 1 } }),
    error => error instanceof ControlError && error.code === 'invalid_command',
  );
});

test('native snapshot exposes effective cloud capacity and caller analytics without link credentials', () => {
  const { service, am } = fixture();
  am.accounts.push({ name: 'GLM cloud', index: 2, remote: { key: 'private-link-key' } });
  am.getStatus = () => ({ accounts: [{ name: 'GLM cloud', remote: true }], pools: [{ name: 'Team', ok: true }] });
  am.monthlyPriceFor = () => 15;
  am.capacityTank = () => ({ avg: 8_000_000, last: 7_000_000, n: 3 });
  am.poolLinks = [{ name: 'Team', key: 'private-link-key', status: { callerWindows: { Alex: { d7: { req: 12, tok: 2400 } } } } }];
  const s = service.snapshot();
  assert.equal(s.accounts[0].monthlyPriceUSD, 15);
  assert.equal(s.accounts[0].capacity.weekly.current, 8_000_000);
  assert.equal(s.pools[0].callerWindows.Alex.d7.req, 12);
  assert.ok(!JSON.stringify(s).includes('private-link-key'));
});

test('native live-route command validates mode and reports gate failures', async () => {
  const { service } = fixture();
  let mode;
  service.getClientRouting = () => ({ mode: 'pool', gateAvailable: true });
  service.setClientRoute = async value => { mode = value; };
  assert.equal(service.snapshot().control.capabilities.setClientRoute, true);
  await service.execute({ type: 'set-client-route', payload: { mode: 'pool' } });
  assert.equal(mode, 'pool');
  await assert.rejects(service.execute({ type: 'set-client-route', payload: { mode: 'other' } }), /Choose pool or direct/);
  service.setClientRoute = async () => { throw new Error('Gate unavailable'); };
  await assert.rejects(service.execute({ type: 'set-client-route', payload: { mode: 'direct' } }), error => error.status === 503);
});

test('native controls cannot mutate a cloud mirror or its guarded local copy', async () => {
  const { service, am } = fixture();
  am.accounts[0].remote = { linkName: 'Team' };
  await assert.rejects(service.execute({ type: 'set-account-enabled', payload: { name: 'claude', enabled: false } }), error => error.code === 'cloud_managed');
  delete am.accounts[0].remote;
  am.accounts[0].poolBenchedBy = 'cloud Claude';
  await assert.rejects(service.execute({ type: 'delete-account', payload: { name: 'claude' } }), error => error.code === 'cloud_managed');
  assert.equal(am.accounts[0].enabled, true);
});

test('native diagnostics distinguish dead probes from the last successful status poll', () => {
  const { service, am } = fixture();
  const report = {
    version: 1, asOf: 1_800_000_000_000,
    recent: { state: 'tight', requests: 30, queuedRequests: 4, pending: 2, capacityDenied: 1, observedMs: 900_000 },
    service: { '1h': { requests: 30, queuedRequests: 4, queuedWaitP95Ms: 3_000, capacityDenied: 'invalid', completeCoverage: false } },
    quotas: [{ name: 'glm', window: 'wk', cycles: [
      { resetAt: 1_799_000_000_000, unusedFraction: 0 },
      { resetAt: 1_799_999_000_000, unusedFraction: null },
    ] }],
  };
  am.getStatus = () => ({
    routingAnalytics: report,
    pools: [{ name: 'Team', ok: true, lastError: null }, { name: 'Legacy', ok: true }],
  });
  am.poolLinks = [
    { name: 'Team', probeDown: true, probeMisses: 3, lastProbeOkAt: 1_799_999_999_000,
      probeDownAt: 1_800_000_000_000, lastOkAt: 1_799_999_980_000,
      status: { routingAnalytics: { ...report, service: { '1h': { requests: 75 } } } } },
    { name: 'Legacy', status: {} },
  ];

  const snapshot = service.snapshot();
  const [team, legacy] = snapshot.pools;
  assert.equal(team.ok, false);
  assert.equal(team.health.lastStatusAt, 1_799_999_980_000);
  assert.equal(team.health.downSince, 1_800_000_000_000);
  assert.equal(team.health.missedProbes, 3);
  assert.equal(team.routingDiagnostics.service['1h'].requests, 75);
  assert.equal(snapshot.routingDiagnostics.service['1h'].queuedWaitP95Ms, 3_000);
  assert.equal(snapshot.routingDiagnostics.service['1h'].capacityDenied, undefined);
  assert.equal(snapshot.routingDiagnostics.recent.state, 'tight');
  assert.equal(snapshot.routingDiagnostics.quotaResets[0].unusedFraction, 0);
  assert.equal(legacy.routingDiagnostics, null);

  am.poolLinks[0].probeDown = false;
  am.poolLinks[0].probeDownAt = null;
  assert.equal(service.snapshot().pools[0].ok, true);
});

test('account order, move-over table, and timed pin commands validate and persist', async () => {
  const { service, am, config } = fixture();
  let lastPinExpiry = null;
  am.setRoutingMode = (mode, name, expiresAt) => {
    am.routingMode = mode;
    am.preferredAccountName = name || null;
    lastPinExpiry = expiresAt ?? null;
    return true;
  };

  await service.execute({
    type: 'set-account-order',
    payload: { first: 'cloud', providers: ['zai', 'claude', 'codex', 'kimi'] },
  });
  assert.equal(am.scheduler.accountOrder.first, 'cloud');
  assert.deepEqual(config.scheduler.accountOrder.providers, ['zai', 'claude', 'codex', 'kimi']);

  await service.execute({ type: 'set-account-order', payload: { reset: true } });
  assert.equal(am.scheduler.accountOrder.first, 'local');
  assert.deepEqual(am.scheduler.accountOrder.providers, ['claude', 'codex', 'zai', 'kimi']);

  await assert.rejects(
    service.execute({ type: 'set-account-order', payload: { first: 'mars', providers: ['claude'] } }),
    error => error instanceof ControlError && error.status === 400,
  );

  await service.execute({
    type: 'set-move-table-cell',
    payload: { from: 'claude', to: 'zai', value: 'never' },
  });
  assert.equal(am.scheduler.moveTable.cells.claude.zai, 'never');
  assert.equal(config.scheduler.moveTable.cells.claude.zai, 'never');

  await service.execute({ type: 'restore-move-table' });
  assert.equal('moveTable' in am.scheduler, false);
  assert.equal('moveTable' in config.scheduler, false);

  await service.execute({
    type: 'set-preferred-account',
    payload: { name: 'claude', durationId: '4h' },
  });
  assert.equal(am.preferredAccountName, 'claude');
  assert.ok(typeof lastPinExpiry === 'number' && lastPinExpiry > Date.now() + 3 * 3600_000);
  assert.equal(config.routing.pinExpiresAt, lastPinExpiry);

  await service.execute({ type: 'set-preferred-account', payload: { name: null } });
  assert.equal('pinExpiresAt' in config.routing, false);
});

test('snapshot exposes wait reasons and idle-provider warnings without mutating accounts', () => {
  const { service, am } = fixture();
  am.scheduler = {
    routingMode: 'sticky',
    moveTable: {
      version: 1,
      from: 'sticky',
      cells: {
        claude: { zai: 'never', kimi: 'never', codex: 'when-out' },
        zai: { claude: 'anytime', kimi: 'never', codex: 'when-out' },
        kimi: { claude: 'anytime', zai: 'never', codex: 'when-out' },
        codex: { claude: 'anytime', zai: 'never', kimi: 'never' },
      },
    },
  };
  am.queueState = { waiting: [{ requestInfo: { profile: 'all' } }] };
  am._isAvailable = (a, opts) => opts?.peek === true && a.provider === 'zai';
  am.getStatus = () => ({
    accounts: am.accounts,
    routingAnalytics: {
      version: 1,
      asOf: 1_800_000_000_000,
      recent: {
        state: 'tight', waitReasons: true, requests: 12, queuedRequests: 5,
        stickyWaited: 4, capacityWaited: 1, networkWaited: 0,
        stickyPending: 2, capacityPending: 1, pending: 3, oldestWaitMs: 4_000, observedMs: 900_000,
      },
      service: {
        '1h': { requests: 20, queuedRequests: 6, stickyWaited: 4, capacityWaited: 2, networkWaited: 0 },
      },
    },
  });

  const snap = service.snapshot();
  assert.equal(snap.routingDiagnostics.recent.waitReasons, true);
  assert.equal(snap.routingDiagnostics.recent.stickyWaited, 4);
  assert.equal(snap.routingDiagnostics.recent.capacityWaited, 1);
  assert.equal(snap.routingDiagnostics.service['1h'].stickyWaited, 4);
  assert.equal(snap.routingDiagnostics.service['1h'].capacityWaited, 2);
  assert.equal(snap.unusedCapacityNotices.length, 1);
  assert.match(snap.unusedCapacityNotices[0], /Claude → GLM is Never: 1 GLM idle, 1 waiting/);
});
