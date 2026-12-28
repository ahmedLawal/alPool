import { sameAccountIdentity } from './oauth.js';
import { routingOverview } from './routing-report.js';
import { ACCOUNT_ORDER_VERSION, DEFAULT_ACCOUNT_ORDER, validAccountOrder } from './account-order.js';
import {
  CELL_VALUES, MOVE_ROWS, cellsFor, editTable, isNewInstall, newInstallMoveTable, readMoveTable,
} from './move-table.js';
import { CELL_LABEL, PROVIDER_LABEL, accountOrderText, readReportedSettings } from './routing-settings.js';
import { PIN_DURATIONS, pinEndTime } from './routing-panel.js';
import { safeText } from './pool-link.js';

const ROUTING_MODES = new Set([
  'balance',
  'prefer-claude',
  'prefer-zai',
  'prefer-kimi',
  'sticky',
]);
const PIN_DURATION_IDS = new Set(PIN_DURATIONS.map(d => d.id));

export class ControlError extends Error {
  constructor(message, status = 400, code = 'invalid_command') {
    super(message);
    this.name = 'ControlError';
    this.status = status;
    this.code = code;
  }
}

export class ControlService {
  constructor({
    accountManager,
    config,
    persistConfig,
    syncAccounts,
    checkForUpdates,
    syncUpstream = null,
    getUpstreamSyncStatus = () => null,
    getSelfUpdateStatus = () => null,
    getClientRouting = () => null,
    setClientRoute = null,
    getActivity = () => ({ activeCount: 0, sessionCount: 0, active: [], recent: [] }),
    requestRestart,
    requestStop,
    log = () => {},
  }) {
    this.am = accountManager;
    this.config = config;
    this.persistConfig = persistConfig;
    this.syncAccounts = syncAccounts;
    this.checkForUpdates = checkForUpdates;
    this.syncUpstream = syncUpstream;
    this.getUpstreamSyncStatus = getUpstreamSyncStatus;
    this.getSelfUpdateStatus = getSelfUpdateStatus;
    this.getActivity = getActivity;
    this.getClientRouting = getClientRouting;
    this.setClientRoute = setClientRoute;
    this.requestRestart = requestRestart;
    this.requestStop = requestStop;
    this.log = log;
  }

  snapshot() {
    const status = this.am.getStatus();
    const upstreamSync = this.getUpstreamSyncStatus?.() || {
      state: 'unknown',
      phase: null,
      checkedAt: null,
      lastSuccessAt: null,
      installedVersion: status.version?.current ?? null,
      installedRevision: status.version?.currentRevision ?? null,
      availableVersion: null,
      availableRevision: null,
      error: null,
    };
    const selfUpdate = this.getSelfUpdateStatus?.() || null;
    const clientRouting = this.getClientRouting();
    return {
      ...status,
      // Native UI uses effective cloud prices and tanks, not the local ledger.
      accounts: (status.accounts || []).map(row => {
        const a = this.am.accounts.find(a => a.name === row.name);
        if (!a) return row;
        const cloudWindow = win => {
          const t = this.am.capacityTank?.(a.index, win);
          return t ? { current: t.avg, latest: t.last ?? null, average: t.avg,
            samples: t.n ?? 0, lowerBound: Boolean(t.lowerBound), derived: false,
            source: 'cloud', fresh: true, usage: null } : null;
        };
        return { ...row, monthlyPriceUSD: this.am.monthlyPriceFor?.(a) ?? row.monthlyPriceUSD ?? null,
          capacity: row.remote ? { session: cloudWindow('ses'), weekly: cloudWindow('wk') } : row.capacity };
      }),
      routingDiagnostics: routingOverview(status.routingAnalytics),
      unusedCapacityNotices: this._unusedCapacityNotices(),
      pools: (status.pools || []).map(row => {
        const link = this.am.poolLinks?.find(l => l.name === row.name);
        const downTimes = [link?.probeDownAt, link?.downSince].filter(Number.isFinite);
        return {
          ...row,
          ok: row.ok && !link?.probeDown,
          health: link ? {
            probeDown: Boolean(link.probeDown),
            missedProbes: link.probeMisses ?? 0,
            failedStatusPolls: link.failStreak ?? 0,
            lastProbeAt: link.lastProbeOkAt ?? null,
            lastStatusAt: link.lastOkAt ?? null,
            downSince: downTimes.length ? Math.min(...downTimes) : null,
          } : null,
          callerWindows: link?.status?.callerWindows || {},
          routingDiagnostics: routingOverview(link?.status?.routingAnalytics),
          routingSettings: readReportedSettings(link?.status),
        };
      }),
      clientRouting,
      upstreamSync,
      selfUpdate,
      activity: this.getActivity(),
      control: {
        generatedAt: new Date().toISOString(),
        backendPid: process.pid,
        automaticUpdates: this._automaticUpdatesOn(),
        capabilities: {
          setClientRoute: Boolean(this.setClientRoute && clientRouting?.gateAvailable),
          setRoutingMode: true,
          setAccountOrder: true,
          setMoveTable: true,
          preferAccount: true,
          manageAccounts: true,
          setAccountCap: true,
          addAccounts: false,
          syncAccounts: true,
          manageUpdates: true,
          restart: true,
          stop: true,
        },
      },
    };
  }

  async execute(command) {
    if (!command || typeof command !== 'object' || Array.isArray(command)) {
      throw new ControlError('Command must be a JSON object.');
    }
    const type = String(command.type || '');
    const payload = command.payload && typeof command.payload === 'object'
      ? command.payload
      : {};

    switch (type) {
      case 'set-client-route':
        if (!['pool', 'direct'].includes(payload.mode)) throw new ControlError('Choose pool or direct.');
        if (!this.setClientRoute) throw new ControlError('Live switching is unavailable.', 503);
        try { await this.setClientRoute(payload.mode); }
        catch (error) { throw new ControlError(error.message, 503, 'gate_unavailable'); }
        return { ok: true, message: 'Route updated for rc-gate clients on their next request.' };
      case 'set-routing-mode':
        return this._setRoutingMode(payload.mode);
      case 'set-account-order':
        return this._setAccountOrder(payload);
      case 'set-move-table-cell':
        return this._setMoveTableCell(payload.from, payload.to, payload.value);
      case 'restore-move-table':
        return this._restoreMoveTable();
      case 'set-preferred-account':
        return this._setPreferredAccount(payload.name, payload.expiresAt ?? null, payload.durationId ?? null);
      case 'set-provider-fallback':
        return this._setProviderFallback(payload.provider, payload.policy);
      case 'set-account-enabled':
        return this._setAccountEnabled(payload.name, payload.enabled);
      case 'set-account-cap':
        return this._setAccountCap(payload.name, payload.capUtilization);
      case 'rename-account':
        return this._renameAccount(payload.name, payload.newName);
      case 'delete-account':
        return this._deleteAccount(payload.name);
      case 'set-automatic-updates':
        return this._setAutomaticUpdates(payload.enabled);
      case 'sync-accounts':
        return this._syncAccounts();
      case 'check-update':
        return this._checkUpdate();
      case 'sync-upstream':
        return this._syncUpstream();
      case 'restart':
        return this._deferLifecycle('Restart requested', this.requestRestart);
      case 'stop':
        return this._deferLifecycle('Graceful stop requested', this.requestStop);
      default:
        throw new ControlError(`Unknown control command: ${type || '(missing)'}`);
    }
  }

  _automaticUpdatesOn() {
    return this.config.updateCheck !== false
      && this.config.autoUpdate === true
      && this.config.autoApply === true;
  }

  _findAccount(name) {
    const index = this.am.accounts.findIndex(account => account.name === name);
    if (index < 0) throw new ControlError(`Account "${name}" was not found.`, 404, 'not_found');
    const account = this.am.accounts[index];
    if (account.remote || account.poolBenchedBy) throw new ControlError('Manage this account on its owning cloud pool.', 409, 'cloud_managed');
    return { account, index };
  }

  _configLocation(account) {
    if (account.accountUuid) {
      const index = this.config.accounts.findIndex(item => sameAccountIdentity(item, account));
      if (index >= 0) return { array: 'accounts', index };
    }
    const accountIndex = this.config.accounts.findIndex(item => item.name === account.name);
    if (accountIndex >= 0) return { array: 'accounts', index: accountIndex };
    const providerIndex = Array.isArray(this.config.providers)
      ? this.config.providers.findIndex(item => item.name === account.name)
      : -1;
    return providerIndex >= 0 ? { array: 'providers', index: providerIndex } : null;
  }

  // Describes one account edit so the persister changes only those fields on
  // disk instead of replacing the whole account list from memory, which would
  // overwrite unrelated edits made on disk since the pool last read the file.
  _accountChange(location, before, fields) {
    const after = fields ? this.config[location.array][location.index] : null;   // null fields = delete
    return { collection: location.array, before, after, fields: fields || [] };
  }

  async _setRoutingMode(mode) {
    if (!ROUTING_MODES.has(mode)) throw new ControlError(`Invalid routing mode: ${mode}`);
    await this.persistConfig(null, { scheduler: { routingMode: mode }, clearMoveTable: true });
    if (!this.am.setProviderRoutingMode(mode)) throw new ControlError(`Could not set routing mode: ${mode}`);
    delete this.am.scheduler.moveTable;
    this.config.scheduler = { ...(this.config.scheduler || {}), routingMode: mode };
    delete this.config.scheduler.crossProviderFallbackPolicy;
    delete this.config.scheduler.moveTable;
    return this._success(`Routing mode set to ${mode}`);
  }

  async _setAccountOrder(payload) {
    let order;
    if (payload?.reset === true) {
      order = {
        version: ACCOUNT_ORDER_VERSION,
        first: DEFAULT_ACCOUNT_ORDER.first,
        providers: [...DEFAULT_ACCOUNT_ORDER.providers],
      };
    } else {
      order = {
        version: ACCOUNT_ORDER_VERSION,
        first: payload?.first,
        providers: Array.isArray(payload?.providers) ? payload.providers : null,
        ...(payload?.zcode !== undefined && payload?.zcode !== null
          ? { zcode: Array.isArray(payload.zcode) ? payload.zcode : null }
          : {}),
      };
    }
    if (!validAccountOrder(order)) {
      throw new ControlError('Account order must specify a valid placement priority and all four providers.');
    }
    await this.persistConfig(null, { scheduler: { accountOrder: order } });
    this.am.scheduler = { ...(this.am.scheduler || {}), accountOrder: order };
    this.config.scheduler = { ...(this.config.scheduler || {}), accountOrder: order };
    return this._success(`Account order set to ${accountOrderText(order)}`);
  }

  async _setMoveTableCell(from, to, value) {
    if (!MOVE_ROWS.includes(from) || !MOVE_ROWS.includes(to) || from === to) {
      throw new ControlError('Choose two different providers for a move-over cell.');
    }
    if (!CELL_VALUES.includes(value)) {
      throw new ControlError(`Invalid move-over rule: ${value}`);
    }
    const table = editTable(this.am.scheduler || {}, from, to, value);
    await this.persistConfig(null, { scheduler: { moveTable: table } });
    this.am.scheduler = { ...(this.am.scheduler || {}), moveTable: table };
    this.config.scheduler = { ...(this.config.scheduler || {}), moveTable: table };
    return this._success(`${PROVIDER_LABEL[from]} → ${PROVIDER_LABEL[to]} set to ${CELL_LABEL[value]}`);
  }

  async _restoreMoveTable() {
    if (isNewInstall(this.am.scheduler)) {
      const table = newInstallMoveTable();
      const mode = table.from ?? 'sticky';
      await this.persistConfig(null, { scheduler: { routingMode: mode, moveTable: table } });
      this.am.setProviderRoutingMode?.(mode);
      this.am.scheduler.moveTable = table;
      this.config.scheduler = { ...(this.config.scheduler || {}), routingMode: mode, moveTable: table };
      return this._success('Routing restored to this install\'s default table');
    }
    const from = readMoveTable(this.am.scheduler)?.from;
    if (from && ROUTING_MODES.has(from) && from !== (this.am.scheduler?.routingMode || 'sticky')) {
      await this.persistConfig(null, { scheduler: { routingMode: from }, clearMoveTable: true });
      this.am.setProviderRoutingMode?.(from);
      delete this.am.scheduler.moveTable;
      this.config.scheduler = { ...(this.config.scheduler || {}), routingMode: from };
      delete this.config.scheduler.moveTable;
      return this._success(`Routing restored to ${from}`);
    }
    await this.persistConfig(null, { clearMoveTable: true });
    delete this.am.scheduler?.moveTable;
    if (this.config.scheduler) delete this.config.scheduler.moveTable;
    return this._success('Routing restored to preset rules');
  }

  async _setPreferredAccount(name, expiresAt = null, durationId = null) {
    if (name == null || name === '') {
      const routing = { ...this.config.routing, mode: 'automatic', preferredAccount: null };
      delete routing.pinExpiresAt;
      this.config.routing = routing;
      this.am.setRoutingMode('automatic');
      await this.persistConfig();
      return this._success('Automatic account selection enabled');
    }
    let resolvedExpiresAt = null;
    if (durationId != null && durationId !== '' && durationId !== 'forever') {
      if (!PIN_DURATION_IDS.has(durationId)) {
        throw new ControlError(`Invalid pin duration: ${durationId}`);
      }
      resolvedExpiresAt = pinEndTime(durationId);
    } else if (expiresAt != null) {
      if (typeof expiresAt !== 'number' || !Number.isFinite(expiresAt) || expiresAt <= Date.now()) {
        throw new ControlError('Pin expiration time must be a future timestamp.');
      }
      resolvedExpiresAt = expiresAt;
    }
    const { account } = this._findAccount(String(name));
    if (account.type === 'provider' || !account.enabled) {
      throw new ControlError(`Claude account "${name}" must be enabled before it can be preferred.`);
    }
    const routing = { ...this.config.routing, mode: 'preferred', preferredAccount: account.name };
    if (resolvedExpiresAt != null) routing.pinExpiresAt = resolvedExpiresAt;
    else delete routing.pinExpiresAt;
    this.config.routing = routing;
    if (!this.am.setRoutingMode('preferred', account.name, resolvedExpiresAt ?? undefined)) {
      throw new ControlError(`Could not prefer account "${name}".`);
    }
    await this.persistConfig();
    return this._success(`Routing now prefers "${account.name}" with automatic failover`);
  }

  _roomOn(family) {
    const fam = a => (a.type === 'provider' ? a.provider : a.provider === 'codex' ? 'codex' : 'claude');
    return (this.am.accounts || []).filter(a => {
      if (fam(a) !== family || a.enabled === false || a.poolBenchedBy) return false;
      if (a.exclusive || a.remoteAssignment?.exclusive) return false;
      if (a.inFlight > 0 || (a.remote && (a._remoteInflightCount || 0) > 0)) return false;
      try { return this.am._isAvailable?.(a, { peek: true }) === true; } catch { return false; }
    });
  }

  _unusedCapacityNotices() {
    const waiting = this.am.queueState?.waiting || [];
    if (!waiting.length) return [];
    const out = [];
    const table = cellsFor(this.am.scheduler || {});
    const couldUse = (to, ri = {}) => (ri.profile || 'claude') === 'all'
      && (!ri.onlyProvider || ri.onlyProvider === to) && !ri.largeContext && !ri.pinAccount
      && !(to === 'kimi' && ri.hasImage)
      && !this.am._requiresAnthropicThinkingIntegrity?.(ri);
    for (const to of ['zai', 'kimi']) {
      const n = waiting.filter(tk => couldUse(to, tk.requestInfo)).length;
      if (!n) continue;
      const room = this._roomOn(to);
      if (!room.length) continue;
      const label = PROVIDER_LABEL[to];
      const cloud = room.filter(a => a.remote).length;
      const idle = `${room.length} ${label} idle${cloud ? ` (${cloud} cloud)` : ''}`;
      if (table?.claude?.[to] === 'never') {
        out.push(`Claude → ${label} is Never: ${idle}, ${n} waiting.`);
        continue;
      }
      for (const link of this.am.poolLinks || []) {
        const r = readReportedSettings(link.status);
        const theirs = room.filter(a => a.remote?.link === link).length;
        if (!theirs) continue;
        const who = safeText(link.name);
        if (r?.mode?.value === 'custom') {
          if ((to === 'zai' ? r.moveTable?.cells?.claude?.zai : r.moveTable?.cells?.claude?.kimi) === 'never') {
            out.push(`${who} cloud: Claude → ${label} is Never, ${theirs} idle there (set on the cloud).`);
          }
          continue;
        }
        if (this.am.scheduler?.routingMode === 'sticky' && this.am._claudeFallbackFor?.(to) === 'never') {
          out.push(`${who} cloud: ${theirs} ${label} idle, barred here (edit the cloud's table).`);
          continue;
        }
        const theirKey = to === 'zai' ? r?.claudeToGlm : r?.claudeToKimi;
        if (r?.mode?.value === 'sticky' && !r.defaultTable && theirKey?.value === 'never') {
          out.push(`${who} cloud: Claude → ${label} is Never, ${theirs} idle there (set on the cloud).`);
        }
      }
    }
    return out;
  }

  async _setProviderFallback(provider, policy) {
    if (!['zai', 'kimi'].includes(provider)) throw new ControlError(`Invalid provider: ${provider}`);
    if (!['never', 'when-exhausted', 'always'].includes(policy)) throw new ControlError(`Invalid provider fallback policy: ${policy}`);
    await this.persistConfig(null, { providers: { [provider]: { claudeFallback: policy } } });
    if (this.am.setClaudeFallbackForProvider) {
      if (!this.am.setClaudeFallbackForProvider(provider, policy)) {
        throw new ControlError(`Could not set ${provider} fallback policy.`);
      }
    } else {
      const providers = { ...(this.am.scheduler.providers || {}) };
      providers[provider] = { ...(providers[provider] || {}), claudeFallback: policy };
      this.am.scheduler.providers = providers;
      this.am._peakCache = null;
    }
    this.config.scheduler = { ...(this.config.scheduler || {}) };
    this.config.scheduler.providers = { ...(this.config.scheduler.providers || {}) };
    this.config.scheduler.providers[provider] = {
      ...(this.config.scheduler.providers[provider] || {}),
      claudeFallback: policy,
    };
    return this._success(`${provider === 'zai' ? 'GLM' : 'Kimi'} fallback set to ${policy}`);
  }

  async _setAccountEnabled(name, enabled) {
    if (typeof enabled !== 'boolean') throw new ControlError('enabled must be a boolean.');
    const { account, index } = this._findAccount(String(name));
    const location = this._configLocation(account);
    const previous = account.enabled;
    const previousRouting = this.config.routing;
    const before = location ? { ...this.config[location.array][location.index] } : null;

    if (location?.array === 'accounts') {
      this.config.accounts[location.index].enabled = enabled;
    } else if (location?.array === 'providers') {
      this.config.providers[location.index].enabled = enabled;
    } else if (account.type !== 'provider') {
      throw new ControlError(`Account "${name}" is not backed by configuration.`);
    }
    if (!enabled && this.config.routing?.preferredAccount === account.name) {
      this.config.routing = { ...this.config.routing, mode: 'automatic', preferredAccount: null };
    }
    this.am.setAccountEnabled(index, enabled);
    try {
      if (location) await this.persistConfig(this._accountChange(location, before, ['enabled']));
    } catch (error) {
      this.am.setAccountEnabled(index, previous);
      if (location) this.config[location.array][location.index].enabled = previous;
      this.config.routing = previousRouting;
      throw error;
    }
    return this._success(`${enabled ? 'Enabled' : 'Disabled'} "${account.name}"`);
  }

  async _setAccountCap(name, value) {
    const { account } = this._findAccount(String(name));
    let cap = null;
    if (value != null) {
      if (typeof value !== 'number' || !Number.isFinite(value) || value <= 0 || value >= 1) {
        throw new ControlError('capUtilization must be a decimal greater than 0 and less than 1, or null to remove it.');
      }
      cap = value;
    }

    const location = this._configLocation(account);
    const previous = account.capUtilization ?? null;
    if (location) {
      const before = { ...this.config[location.array][location.index] };
      if (cap == null) delete this.config[location.array][location.index].capUtilization;
      else this.config[location.array][location.index].capUtilization = cap;
      try {
        await this.persistConfig(this._accountChange(location, before, ['capUtilization']));
      } catch (error) {
        if (previous == null) delete this.config[location.array][location.index].capUtilization;
        else this.config[location.array][location.index].capUtilization = previous;
        throw error;
      }
    }
    account.capUtilization = cap;
    return this._success(cap == null
      ? `Usage cap removed for "${account.name}"`
      : `Usage cap set to ${Math.round(cap * 100)}% for "${account.name}"`);
  }

  async _renameAccount(name, newName) {
    const next = String(newName || '').trim();
    if (!next) throw new ControlError('New account name cannot be empty.');
    const { account } = this._findAccount(String(name));
    if (this.am.accounts.some(candidate => candidate !== account && candidate.name === next)) {
      throw new ControlError(`An account named "${next}" already exists.`, 409, 'conflict');
    }
    const location = this._configLocation(account);
    if (!location) throw new ControlError(`Account "${name}" comes from a running session and cannot be renamed.`);
    const previousName = account.name;
    const before = { ...this.config[location.array][location.index] };
    this.config[location.array][location.index].name = next;
    if (this.config.routing?.preferredAccount === previousName) this.config.routing.preferredAccount = next;
    try {
      await this.persistConfig(this._accountChange(location, before, ['name']));
      account.name = next;
    } catch (error) {
      this.config[location.array][location.index].name = previousName;
      if (this.config.routing?.preferredAccount === next) this.config.routing.preferredAccount = previousName;
      throw error;
    }
    return this._success(`Renamed "${previousName}" to "${next}"`);
  }

  async _deleteAccount(name) {
    const { account, index } = this._findAccount(String(name));
    if (account.inFlight > 0) {
      throw new ControlError(`Cannot delete "${name}" while ${account.inFlight} request(s) are active.`, 409, 'account_busy');
    }
    const location = this._configLocation(account);
    if (!location) throw new ControlError(`Account "${name}" comes from a running session and cannot be deleted.`);
    const previousEnabled = account.enabled;
    const previousRouting = this.config.routing;
    this.am.setAccountEnabled(index, false);
    const [removed] = this.config[location.array].splice(location.index, 1);
    let removedOnDisk = false;
    if (this.config.routing?.preferredAccount === account.name) {
      this.config.routing = { ...this.config.routing, mode: 'automatic', preferredAccount: null };
    }
    try {
      await this.persistConfig(this._accountChange(location, { ...removed }, null));
      removedOnDisk = true;
      if (!this.am.removeAccount(index)) throw new ControlError(`Account "${name}" became active before deletion completed.`, 409, 'account_busy');
    } catch (error) {
      this.config[location.array].splice(location.index, 0, removed);
      this.config.routing = previousRouting;
      this.am.setAccountEnabled(index, previousEnabled);
      // Only put the entry back on disk if the removal actually reached it.
      if (removedOnDisk) {
        await this.persistConfig({ collection: location.array, before: null, after: { ...removed }, fields: [] }).catch(() => {});
      }
      throw error;
    }
    return this._success(`Deleted "${name}"`);
  }

  async _setAutomaticUpdates(enabled) {
    if (typeof enabled !== 'boolean') throw new ControlError('enabled must be a boolean.');
    const top = { updateCheck: true, autoUpdate: enabled, autoApply: enabled };
    await this.persistConfig(null, { top });
    Object.assign(this.config, top);
    return this._success(`Automatic updates ${enabled ? 'enabled' : 'disabled'}`);
  }

  async _syncAccounts() {
    if (!this.syncAccounts) throw new ControlError('Account sync is unavailable.', 503, 'unavailable');
    const added = await this.syncAccounts();
    return this._success(added > 0 ? `Loaded ${added} new account(s)` : 'Accounts and credentials refreshed');
  }

  async _checkUpdate() {
    if (!this.checkForUpdates) throw new ControlError('Update checks are unavailable.', 503, 'unavailable');
    await this.checkForUpdates();
    return this._success('Update check started');
  }

  async _syncUpstream() {
    if (!this.syncUpstream) throw new ControlError('Upstream sync is unavailable.', 503, 'unavailable');
    // Don't block the control socket on a merge+test that can take minutes.
    this.syncUpstream().catch(error => this.log(`Upstream sync failed: ${error?.message ?? error}`));
    return this._success('Upstream sync started');
  }

  _deferLifecycle(message, callback) {
    if (!callback) throw new ControlError(`${message} is unavailable.`, 503, 'unavailable');
    const timer = setTimeout(() => callback(), 100);
    timer.unref?.();
    return this._success(message);
  }

  _success(message) {
    this.log(message);
    return { ok: true, message };
  }
}
