/*
 * BarutAli Diagnostic Tool - Node.js agent
 *
 * While the API runs locally, sends Prisma and mssql queries to the SQL tab in
 * Delphi. Does nothing when the panel is closed. Disabled when
 * NODE_ENV=production or outside Windows. No extra packages are needed.
 *
 *   const diag = require('./diag-agent');
 *   diag.prisma(prisma, 'app');        // PrismaClient; log: [{emit:'event', level:'query'}, ...]
 *   diag.pool(reportPool, 'reports');  // mssql ConnectionPool
 */
const net = require('net');

const PIPE = '\\\\.\\pipe\\BarutAliDiagTool';
const RETRY_MS = 5000;
const MAX_TEXT = 32000;
const MAX_BUFFERED = 4 * 1024 * 1024;
const enabled = process.platform === 'win32' && process.env.NODE_ENV !== 'production';

let socket = null;
let ready = false;
let waiting = [];
let nextRetry = 0;

function connect() {
    if (socket || Date.now() < nextRetry) return;
    const s = net.connect(PIPE);
    socket = s;
    s.unref(); // API'nin kapanmasını engelleme
    s.on('connect', () => {
        ready = true;
        waiting.forEach(line => s.write(line));
        waiting = [];
    });
    s.on('error', () => {});
    s.on('close', () => {
        socket = null;
        ready = false;
        waiting = [];
        nextRetry = Date.now() + RETRY_MS;
    });
}

function cut(value) {
    const text = value === undefined || value === null ? '' : String(value);
    return text.length > MAX_TEXT ? text.slice(0, MAX_TEXT) + `\n... (truncated ${text.length})` : text;
}

function clock() {
    const d = new Date();
    const p = (n, l = 2) => String(n).padStart(l, '0');
    return `${p(d.getHours())}:${p(d.getMinutes())}:${p(d.getSeconds())}.${p(d.getMilliseconds(), 3)}`;
}

function sql(src, text, params, dur, rows, err) {
    if (!enabled) return;
    try {
        connect();
        if (!socket) return;
        const line = JSON.stringify({
            kind: 'sql', t: clock(), src, sql: cut(text), params: cut(params),
            dur: typeof dur === 'number' ? dur : -1,
            rows: typeof rows === 'number' ? rows : -1,
            err: cut(err)
        }) + '\n';
        if (!ready) {
            if (waiting.length < 1000) waiting.push(line);
        } else if (socket.writableLength < MAX_BUFFERED) {
            socket.write(line);
        }
    } catch (e) {
        // tanılama kodu API'yi asla düşürmemeli
    }
}

/* PrismaClient'ın 'query' ve 'error' olaylarını dinler */
function prisma(client, name = 'Prisma') {
    if (!enabled) return client;
    client.$on('query', e => sql(name, e.query, e.params, e.duration, -1, ''));
    client.$on('error', e => sql(name, '(query error)', '', -1, -1, e.message));
    return client;
}

function paramText(request) {
    return Object.values(request.parameters || {})
        .map(p => `${p.name} = ${p.value instanceof Date ? p.value.toISOString() : typeof p.value === 'string' ? `'${p.value}'` : p.value}`)
        .join('\n');
}

/* mssql havuzundan alınan isteklerin query, batch ve execute çağrılarını ölçer */
function pool(connectionPool, name = 'mssql') {
    if (!enabled) return connectionPool;
    const createRequest = connectionPool.request;
    connectionPool.request = function (...args) {
        const request = createRequest.apply(this, args);
        for (const method of ['query', 'batch', 'execute']) {
            const original = request[method];
            if (typeof original !== 'function') continue;
            request[method] = function (...callArgs) {
                const started = performance.now();
                const result = original.apply(this, callArgs);
                if (result && typeof result.then === 'function') {
                    const command = callArgs[0];
                    const text = Array.isArray(command) ? command.join('?') : command;
                    const params = paramText(this);
                    const elapsed = () => Math.round((performance.now() - started) * 10) / 10;
                    // ayrı zincir: dönen promise'e ve hata akışına dokunulmaz
                    result.then(
                        r => sql(name, text, params, elapsed(),
                            r && r.recordset ? r.recordset.length : r && r.rowsAffected ? r.rowsAffected.reduce((a, b) => a + b, 0) : -1, ''),
                        e => sql(name, text, params, elapsed(), -1, e && e.message || String(e))
                    );
                }
                return result;
            };
        }
        return request;
    };
    return connectionPool;
}

module.exports = {prisma, pool, sql};
