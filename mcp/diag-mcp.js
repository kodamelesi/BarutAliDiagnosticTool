#!/usr/bin/env node
/*
 * MCP server for the BarutAli Diagnostic Tool panel.
 *
 * Lets an AI assistant (Claude Code and other MCP clients) read what the panel
 * shows for the program being debugged in Delphi: CPU and memory, HTTP
 * requests, SQL queries, freezes with their code lines, exceptions, object
 * counts and measurements; and start or stop a measurement, count objects,
 * clear the panel or save the HTML report.
 *
 * The panel answers on a named pipe of this computer that only the same
 * Windows user can open. Nothing leaves the machine except through the
 * assistant that reads it: request and response bodies may hold business data.
 *
 * Register (Claude Code):
 *   claude mcp add barutali-diagnostic-tool -- node <path>\diag-mcp.js
 * Or let the script add itself to the agents of this user (Claude Code,
 * Cursor, Gemini CLI, Codex), and remove itself again:
 *   node diag-mcp.js --register
 *   node diag-mcp.js --unregister
 * No dependencies; Node.js 18 or newer.
 */
'use strict';
const net = require('net');
const fs = require('fs');
const os = require('os');
const path = require('path');
const readline = require('readline');

const PIPE_PREFIX = 'BarutAliDiagToolQuery-';
const SERVER_NAME = 'barutali-diagnostic-tool';
const SERVER_TITLE = 'BarutAli Diagnostic Tool';

// Icon of the server (MCP 2025-11-25, serverInfo.icons), embedded so that the
// script stays a single file: icons/app-icon.svg. "light" is drawn for a light
// background.
const ICON_SVG = ink => '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke-linecap="round" stroke-linejoin="round">' +
  '<rect x="1.5" y="2.5" width="21" height="19" rx="4" stroke="' + ink + '" stroke-width="1.6"/>' +
  '<path d="M3 12.5h4.5L10 7l4 11 2.5-5.5H21" stroke="#2FA860" stroke-width="1.9"/></svg>';
const icon = (ink, theme) => ({
  src: 'data:image/svg+xml;base64,' + Buffer.from(ICON_SVG(ink)).toString('base64'),
  mimeType: 'image/svg+xml', sizes: ['any'], theme,
});
const SERVER_ICONS = [icon('#171B22', 'light'), icon('#F1F3F5', 'dark')];
const TIMEOUT_MS = 15000;

const ide = { type: 'integer', description: 'Process id of the Delphi IDE to ask. Only needed when several IDEs have the panel open.' };
const limit = { type: 'integer', description: 'Maximum number of rows, newest first (default 50, at most 500).' };
const filter = { type: 'string', description: 'Only rows that contain this text (case-insensitive).' };

const TOOLS = [
  { name: 'diag_status', cmd: 'status',
    description: 'Overview of the Diagnostic Tool panel: whether a program is being monitored, its latest CPU, memory, handle, GDI, USER and thread values, totals of HTTP requests, SQL queries, freezes and exceptions since the last clear, and the slow and freeze limits. Call this first.',
    properties: { ide } },
  { name: 'diag_requests', cmd: 'requests',
    description: 'HTTP requests the monitored program made (Backend tab), newest first: id, time, method, url, status, duration and error. Bodies are not included; use diag_request for one request.',
    properties: { limit, filter, issues: { type: 'boolean', description: 'Only failed or slow requests.' }, ide } },
  { name: 'diag_request', cmd: 'request',
    description: 'One HTTP request with its request and response bodies. Secrets the agent recognises (tokens, passwords) arrive as ***; other business data is included.',
    properties: { id: { type: 'integer', description: 'id from diag_requests.' }, max_chars: { type: 'integer', description: 'Cut each body to this many characters (default 20000).' }, ide },
    required: ['id'] },
  { name: 'diag_queries', cmd: 'queries',
    description: 'SQL queries of the monitored program (SQL tab), newest first: id, time, duration, rows, repeat count, source and the first 300 characters of the statement.',
    properties: { limit, filter, issues: { type: 'boolean', description: 'Only failed, slow or repeated queries.' }, ide } },
  { name: 'diag_query', cmd: 'query',
    description: 'One SQL query with its full statement and parameters.',
    properties: { id: { type: 'integer', description: 'id from diag_queries.' }, max_chars: { type: 'integer' }, ide },
    required: ['id'] },
  { name: 'diag_events', cmd: 'events',
    description: 'Events tab, newest first: process start and end, freezes with their duration, exceptions, repeated queries, measurements. A freeze with code_lines has a call tree; read it with diag_event.',
    properties: { limit, filter, ide } },
  { name: 'diag_event', cmd: 'event',
    description: 'One event. For a freeze: what the program did meanwhile (busy or waiting, requests and queries) and the call tree of its own source lines with the time spent in each.',
    properties: { id: { type: 'integer', description: 'id from diag_events.' }, ide },
    required: ['id'] },
  { name: 'diag_errors', cmd: 'errors',
    description: 'Exceptions the debugger stopped on (Errors tab): class, message, count, source location and call stack.',
    properties: { limit, filter, ide } },
  { name: 'diag_memory', cmd: 'memory',
    description: 'Object counts by class (Memory tab), the classes that grew most first. Needs at least one count; start one with diag_count_objects. To find a leak: count, repeat the operation in the program, count again. "holders" is the result of the last diag_find_holders search, "creators" that of diag_find_creators.',
    properties: { limit, filter, issues: { type: 'boolean', description: 'Only classes that grew since the first count.' }, ide } },
  { name: 'diag_measurements', cmd: 'measurements',
    description: 'Finished measurements (duration, memory, handles, requests, queries, freezes and more) and the comparison of the two the panel currently compares.',
    properties: { ide } },
  { name: 'diag_measure', cmd: 'measure',
    description: 'Starts or stops a measurement. Start it, let the user perform the operation in the program, stop it, then read diag_measurements.',
    properties: { action: { type: 'string', enum: ['start', 'stop'] }, profile: { type: 'boolean', description: 'With start: whether the measurement is profiled. Changes the panel setting; omitted keeps it.' }, interval_ms: { type: 'integer', enum: [2, 5, 10, 20], description: 'With start: sampling interval of the profile. Changes the panel setting; omitted keeps it (10 by default).' }, other_threads: { type: 'boolean', description: 'With start: also sample the other threads of the program while they use the processor. Changes the panel setting; omitted keeps it.' }, ide },
    required: ['action'] },
  { name: 'diag_profile', cmd: 'profile',
    description: 'Where the time went during a measurement: a tree of the program\'s own source lines on the main thread, sampled every 10 ms while the measurement ran, with wall time and processor time per line (low processor time means the line was waiting). Works without a freeze. Run diag_measure start, let the user perform the operation, diag_measure stop, then read this until "resolving_lines" is false. Rows outside the program\'s own code carry the call chain that led there; other threads that were running are listed and can be read one by one; two measurements can be compared line by line.',
    properties: { measurement: { type: 'integer', description: 'Measurement number as diag_measurements lists it; the newest one when omitted.' }, thread: { type: 'integer', description: 'Index from "threads" of the reply: returns the tree of that thread instead of the main thread.' }, compare_with: { type: 'integer', description: 'Number of an older measurement: returns "changes" (time per source line in both, largest difference first) instead of the tree.' }, ide } },
  { name: 'diag_count_objects', cmd: 'count_objects',
    description: 'Counts the objects in the memory of the monitored program by class. Takes a few seconds; read diag_memory until "counting" is false.',
    properties: { ide } },
  { name: 'diag_find_holders', cmd: 'find_holders',
    description: 'Searches which classes hold the objects of one class (the "Who holds it?" button of the Memory tab): the way to see why objects that keep growing are not freed. Needs a count first. Read diag_memory until "searching_holders" is false; the result is its "holders" part.',
    properties: { class: { type: 'string', description: 'Class name as diag_memory lists it.' }, unit: { type: 'string', description: 'Unit of the class; only needed when several classes share the name.' }, ide },
    required: ['class'] },
  { name: 'diag_find_creators', cmd: 'find_creators',
    description: 'Shows which source lines create the objects of one class that stay alive (the "Who creates it?" button of the Memory tab). Two calls: the first starts watching the class (only objects created from then on are seen); after the user repeats the operation in the program, the second call with the same class reads the living ones. Then read diag_memory until "resolving_creators" is false; the result is its "creators" part. The program must be built with the DiagAgent.Alloc unit; needs a count first. Pass stop=true to end the watch.',
    properties: { class: { type: 'string', description: 'Class name as diag_memory lists it.' }, unit: { type: 'string', description: 'Unit of the class; only needed when several classes share the name.' }, stop: { type: 'boolean', description: 'Ends the watch.' }, ide } },
  { name: 'diag_clear', cmd: 'clear',
    description: 'Clears the panel: graphs, events, requests, queries, exceptions, object counts, and the measurements with their profiles; the totals in diag_status start again from zero. Ask the user before clearing data they may still want.',
    properties: { ide } },
  { name: 'diag_report', cmd: 'report',
    description: 'Saves the HTML report of everything in the panel and returns its path.',
    properties: { path: { type: 'string', description: 'Full path of the .html file; a file in the temp folder when omitted.' }, ide } },
];

/** Process ids of the IDEs whose panel is open. */
function panels() {
  let names = [];
  try { names = fs.readdirSync('\\\\.\\pipe\\'); } catch { /* no pipes */ }
  return names.filter(n => n.startsWith(PIPE_PREFIX))
    .map(n => Number(n.slice(PIPE_PREFIX.length))).filter(Number.isInteger);
}

/** Sends one request line to a panel and resolves with its reply. */
function ask(pid, request) {
  return new Promise((resolve, reject) => {
    const socket = net.connect('\\\\.\\pipe\\' + PIPE_PREFIX + pid);
    let data = '';
    const timer = setTimeout(() => { socket.destroy(); reject(new Error('The panel did not answer in time (the IDE may be busy or stopped at a breakpoint).')); }, TIMEOUT_MS);
    socket.setEncoding('utf8');
    socket.on('connect', () => socket.write(JSON.stringify(request) + '\n'));
    socket.on('data', chunk => {
      data += chunk;
      const end = data.indexOf('\n');
      if (end < 0) return;
      clearTimeout(timer);
      socket.end();
      try { resolve(JSON.parse(data.slice(0, end))); } catch (e) { reject(e); }
    });
    socket.on('error', e => { clearTimeout(timer); reject(new Error('Cannot reach the panel of IDE ' + pid + ': ' + e.message)); });
  });
}

async function choosePanel(wanted) {
  const found = panels();
  if (!found.length) throw new Error('The Diagnostic Tool panel is not open in any Delphi IDE. Ask the user to open it (Tools > BarutAli Diagnostic Tool) and to start debugging the program.');
  if (wanted) {
    if (!found.includes(wanted)) throw new Error('No panel is open in IDE ' + wanted + '. Open panels: ' + found.join(', '));
    return wanted;
  }
  if (found.length === 1) return found[0];
  // several IDEs: the one that monitors a program
  const states = await Promise.all(found.map(pid => ask(pid, { cmd: 'status' }).catch(() => null)));
  const watching = found.filter((pid, i) => states[i] && states[i].watching);
  if (watching.length === 1) return watching[0];
  const list = found.map((pid, i) => pid + (states[i] && states[i].watching ? ' (' + states[i].exe + ')' : ' (idle)')).join(', ');
  throw new Error('Several IDEs have the panel open; pass "ide" with one of: ' + list);
}

async function callTool(name, args) {
  const tool = TOOLS.find(t => t.name === name);
  if (!tool) throw new Error('Unknown tool: ' + name);
  const { ide: wanted, ...rest } = args || {};
  const pid = await choosePanel(wanted);
  const reply = await ask(pid, { cmd: tool.cmd, ...rest });
  if (reply && reply.error) throw new Error(reply.error);
  return reply;
}

function send(message) { process.stdout.write(JSON.stringify(message) + '\n'); }

async function handle(message) {
  const { id, method, params } = message;
  if (id === undefined) return; // notification
  try {
    if (method === 'initialize') {
      send({ jsonrpc: '2.0', id, result: {
        protocolVersion: (params && params.protocolVersion) || '2025-06-18',
        capabilities: { tools: {} },
        serverInfo: { name: SERVER_NAME, title: SERVER_TITLE, version: '1.5.0', icons: SERVER_ICONS },
        instructions: 'Reads the Diagnostic Tool panel of the Delphi IDE on this computer. The panel must be open and the program must run under the debugger. Start with diag_status. Lists return summaries; ask for one request, query or event by id to see its content.',
      } });
    } else if (method === 'ping') {
      send({ jsonrpc: '2.0', id, result: {} });
    } else if (method === 'tools/list') {
      send({ jsonrpc: '2.0', id, result: { tools: TOOLS.map(t => ({
        name: t.name, description: t.description,
        inputSchema: { type: 'object', properties: t.properties, required: t.required || [] },
      })) } });
    } else if (method === 'tools/call') {
      try {
        const reply = await callTool(params.name, params.arguments);
        send({ jsonrpc: '2.0', id, result: { content: [{ type: 'text', text: JSON.stringify(reply, null, 1) }] } });
      } catch (e) {
        send({ jsonrpc: '2.0', id, result: { isError: true, content: [{ type: 'text', text: e.message }] } });
      }
    } else {
      send({ jsonrpc: '2.0', id, error: { code: -32601, message: 'Method not found: ' + method } });
    }
  } catch (e) {
    send({ jsonrpc: '2.0', id, error: { code: -32603, message: e.message } });
  }
}

/* ---- Registration with AI agents: --register, --unregister ----
 * Adds this server to the user settings of the agents found on this computer,
 * or removes it again. Only the entry of this server is touched, and it is
 * only removed when it points to this very file. */

function agents(home) {
  const json = (name, dir, file, entry) => ({ name, dir: path.join(home, dir), file: path.join(home, file), kind: 'json', entry });
  const plain = script => ({ command: 'node', args: [script] });
  return [
    json('Claude Code', '.claude', '.claude.json', script => ({ type: 'stdio', command: 'node', args: [script], env: {} })),
    json('Cursor', '.cursor', path.join('.cursor', 'mcp.json'), plain),
    json('Gemini CLI', '.gemini', path.join('.gemini', 'settings.json'), plain),
    { name: 'Codex', dir: path.join(home, '.codex'), file: path.join(home, '.codex', 'config.toml'), kind: 'toml' },
  ];
}

const samePath = (a, b) => typeof a === 'string' && path.resolve(a).toLowerCase() === path.resolve(b).toLowerCase();

/** New text of a JSON settings file, or null when nothing changes. */
function editJson(text, agent, script, add) {
  const body = text.replace(/^\uFEFF/, '');
  const root = body.trim() ? JSON.parse(body) : {};
  if (!root || typeof root !== 'object' || Array.isArray(root)) throw new Error('unexpected content');
  const servers = root.mcpServers;
  if (servers !== undefined && (!servers || typeof servers !== 'object' || Array.isArray(servers))) throw new Error('unexpected "mcpServers"');
  const old = servers && servers[SERVER_NAME];
  if (add) {
    const entry = agent.entry(script);
    if (old && JSON.stringify(old) === JSON.stringify(entry)) return null;
    root.mcpServers = { ...servers, [SERVER_NAME]: entry };
  } else {
    if (!old || !Array.isArray(old.args) || !old.args.some(a => samePath(a, script))) return null;
    delete servers[SERVER_NAME];
  }
  const indent = (/^\{\r?\n([ \t]+)"/.exec(body) || [])[1] || '  ';
  const eol = body.includes('\r\n') ? '\r\n' : '\n';
  let out = JSON.stringify(root, null, indent);
  if (eol !== '\n') out = out.replace(/\n/g, eol);
  return (text !== body ? '\uFEFF' : '') + out + (!body.trim() || /\n\s*$/.test(body) ? eol : '');
}

/** New text of Codex's config.toml, or null when nothing changes. */
function editToml(text, script, add) {
  const eol = text.includes('\r\n') ? '\r\n' : '\n';
  const lines = text.split(/\r?\n/);
  const own = /^\s*\[\s*mcp_servers\s*\.\s*("?)([^"\].]+)\1\s*(\.[^\]]*)?\]/;
  const kept = [], mine = [];
  let inside = false;
  for (const line of lines) {
    if (/^\s*\[/.test(line)) { const m = own.exec(line); inside = !!m && m[2] === SERVER_NAME; }
    (inside ? mine : kept).push(line);
  }
  const block = ['[mcp_servers.' + SERVER_NAME + ']', 'command = "node"', 'args = [' + JSON.stringify(script) + ']'];
  if (add) {
    if (mine.join('\n').trim() === block.join('\n')) return null;
    while (kept.length && !kept[kept.length - 1].trim()) kept.pop();
    return kept.concat(kept.length ? [''] : [], block, ['']).join(eol);
  }
  const escaped = JSON.stringify(script).slice(1, -1).toLowerCase();
  const found = mine.join('\n').toLowerCase();
  if (!mine.length || !(found.includes(escaped) || found.includes(script.toLowerCase()))) return null;
  while (kept.length && !kept[kept.length - 1].trim()) kept.pop();
  return kept.length ? kept.concat(['']).join(eol) : '';
}

function register(add, home) {
  const script = path.resolve(__filename);
  let failed = false, any = false;
  for (const agent of agents(home)) {
    try {
      const exists = fs.existsSync(agent.file);
      if (!exists && !fs.existsSync(agent.dir)) { console.log(agent.name + ': not installed'); continue; }
      any = true;
      const text = exists ? fs.readFileSync(agent.file, 'utf8') : '';
      const next = !exists && !add ? null
        : agent.kind === 'toml' ? editToml(text, script, add) : editJson(text, agent, script, add);
      if (next === null) { console.log(agent.name + ': ' + (add ? 'already registered' : 'nothing to remove')); continue; }
      const temp = agent.file + '.' + process.pid + '.tmp';
      fs.writeFileSync(temp, next, 'utf8');
      fs.renameSync(temp, agent.file);
      console.log(agent.name + ': ' + (add ? 'registered' : 'removed') + ' (' + agent.file + ')');
    } catch (e) {
      failed = true;
      console.log(agent.name + ': FAILED, ' + agent.file + ' was not changed: ' + e.message);
    }
  }
  if (!any) console.log('No supported agent was found for this user.');
  process.exitCode = failed ? 1 : 0;
}

const argv = process.argv.slice(2);
if (argv.includes('--register') || argv.includes('--unregister')) {
  const at = argv.indexOf('--home'); // another user folder, for tests
  register(argv.includes('--register'), at >= 0 && argv[at + 1] ? argv[at + 1] : os.homedir());
} else {
  readline.createInterface({ input: process.stdin }).on('line', line => {
    if (!line.trim()) return;
    let message;
    try { message = JSON.parse(line); } catch { return; }
    handle(message);
  });
}
