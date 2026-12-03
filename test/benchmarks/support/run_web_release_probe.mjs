// Node 22+ and Chrome. Each invocation starts a fresh browser profile.
import { execFileSync, spawn } from 'node:child_process';
import { once } from 'node:events';
import { createReadStream } from 'node:fs';
import { mkdtemp, readFile, rm, stat } from 'node:fs/promises';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { extname, join, resolve, sep } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';

const [, , directory, scenario = 'kind=grid&size=full&format=png'] = process.argv;
if (!directory) throw new Error('Usage: node run_web_release_probe.mjs BUILD_WEB QUERY');
const root = resolve(directory);
const chrome = process.env.CHROME_EXECUTABLE ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const profile = await mkdtemp(join(tmpdir(), 'picraft-chrome-release-'));
const prefix = '[export-web-release] ';
const mime = new Map([
  ['.html', 'text/html'], ['.js', 'text/javascript'], ['.mjs', 'text/javascript'],
  ['.wasm', 'application/wasm'], ['.json', 'application/json'], ['.png', 'image/png'],
]);
const server = createServer(async (request, response) => {
  try {
    const { pathname } = new URL(request.url, 'http://127.0.0.1');
    const source = resolve(root, `.${decodeURIComponent(pathname === '/' ? '/index.html' : pathname)}`);
    if (!source.startsWith(root + sep) || !(await stat(source)).isFile()) {
      throw new Error('Missing file');
    }
    response.writeHead(200, { 'content-type': mime.get(extname(source)) ?? 'application/octet-stream' });
    createReadStream(source).pipe(response);
  } catch {
    response.writeHead(404).end();
  }
});
server.listen(0, '127.0.0.1');
await once(server, 'listening');

const browser = spawn(chrome, [
  '--headless', '--no-first-run', '--no-default-browser-check',
  '--disable-background-networking', '--remote-debugging-port=0',
  `--user-data-dir=${profile}`, 'about:blank',
], { stdio: ['ignore', 'ignore', 'inherit'] });
const childExited = once(browser, 'exit');
const intervalMs = 100;
const measurements = [];
let sampling;
let socket;
try {
  const { port, browserPath } = await debuggingEndpoint();
  const browserConnection = await openSocket(`ws://127.0.0.1:${port}${browserPath}`);
  let browserProcessInfo;
  try {
    browserProcessInfo = (await browserConnection.call('SystemInfo.getProcessInfo')).processInfo;
  } finally {
    browserConnection.close();
  }
  const pages = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json();
  const page = pages.find(({ type }) => type === 'page');
  if (!page) throw new Error('No Chrome page target');
  socket = await openSocket(page.webSocketDebuggerUrl);
  await socket.call('Runtime.enable');
  await socket.call('Page.enable');
  const url = `http://127.0.0.1:${server.address().port}/?${scenario}`;
  const phases = new Map();
  let setupFinishedAt;
  const complete = Promise.withResolvers();
  socket.onEvent = ({ method, params }) => {
    if (method === 'Runtime.exceptionThrown') {
      const details = params.exceptionDetails;
      complete.reject(new Error(details.exception?.description ?? details.text));
    }
    if (method !== 'Runtime.consoleAPICalled') return;
    const message = params.args[0]?.value;
    if (typeof message !== 'string' || !message.startsWith(prefix)) return;
    console.log(message);
    const record = JSON.parse(message.slice(prefix.length));
    const now = performance.now();
    if (record.event === 'ready') setupFinishedAt = now;
    if (record.event === 'phase_start') phases.set(record.phase, [now]);
    if (record.event === 'phase') phases.get(record.phase).push(now);
    if (record.event === 'done') complete.resolve();
    if (record.event === 'error') complete.reject(new Error(record.error));
  };
  const deadline = setTimeout(() => complete.reject(new Error('Web probe timed out')), 360_000);
  const closeListener = () => complete.reject(new Error('Chrome closed during the benchmark'));
  browser.once('exit', closeListener);
  const sample = () => {
    try {
      const rss = browserRss(browser.pid);
      if (rss > 0) measurements.push([performance.now(), rss]);
    } catch (error) {
      clearInterval(sampling);
      complete.reject(error);
    }
  };
  sampling = setInterval(sample, intervalMs);
  sample();
  try {
    await socket.call('Page.navigate', { url });
    await complete.promise;
    sample();
  } finally {
    clearTimeout(deadline);
    browser.off('exit', closeListener);
  }
  if (measurements.length === 0 || setupFinishedAt == null) throw new Error('No browser RSS samples');
  const afterSetup = measurements.filter(([time]) => time >= setupFinishedAt);
  const peak = (samples) => samples.reduce((max, [, rss]) => Math.max(max, rss), 0);
  console.log(prefix + JSON.stringify({
    event: 'process_rss',
    sampled_peak_kib: peak(afterSetup),
    including_setup_peak_kib: peak(measurements),
    sample_count: afterSetup.length,
    nominal_interval_ms: intervalMs,
    maximum_gap_ms: Math.round(measurements.reduce((max, [time], i) =>
      i === 0 ? max : Math.max(max, time - measurements[i - 1][0]), 0)),
    stage_samples: Object.fromEntries([...phases.entries()].map(([phase, [start, end]]) => {
      const samples = measurements.filter(([time]) => time >= start && time <= end);
      return [phase, { peak_kib: samples.length ? peak(samples) : null, count: samples.length }];
    })),
    browser_processes_at_start: browserProcessInfo.map(({ id, type }) => ({ id, type })),
  }));
} finally {
  clearInterval(sampling);
  socket?.close();
  server.close();
  browser.kill();
  try {
    await childExited;
  } finally {
    // This path was created by mkdtemp for this invocation only.
    await rm(profile, { recursive: true, force: true });
  }
}

async function debuggingEndpoint() {
  for (let i = 0; i < 100; i++) {
    if (browser.exitCode != null) throw new Error(`Chrome exited: ${browser.exitCode}`);
    try {
      const [port, browserPath] = (await readFile(join(profile, 'DevToolsActivePort'), 'utf8')).trim().split('\n');
      if (port && browserPath) return { port, browserPath };
    } catch (error) {
      if (error.code !== 'ENOENT') throw error;
    }
    await delay(100);
  }
  throw new Error('Chrome debug port not ready');
}

async function openSocket(url) {
  const ws = new WebSocket(url);
  const opened = Promise.withResolvers();
  const pending = new Map();
  let id = 0;
  const connection = {
    async call(method, params) {
      const sequence = ++id;
      const response = Promise.withResolvers();
      pending.set(sequence, response);
      ws.send(JSON.stringify({ id: sequence, method, params }));
      return response.promise;
    },
    close: () => ws.close(),
    onEvent: () => {},
  };
  ws.addEventListener('open', opened.resolve, { once: true });
  ws.addEventListener('error', () => opened.reject(new Error('Chrome debugging connection failed')), { once: true });
  ws.addEventListener('close', () => {
    for (const response of pending.values()) response.reject(new Error('Debugger closed'));
  });
  ws.addEventListener('message', ({ data }) => {
    const message = JSON.parse(data);
    if (!message.id) return connection.onEvent(message);
    const response = pending.get(message.id);
    pending.delete(message.id);
    if (message.error) response.reject(new Error(message.error.message));
    else response.resolve(message.result);
  });
  await opened.promise;
  return connection;
}

function browserRss(browserPid) {
  const output = execFileSync('ps', ['-axo', 'pid=,ppid=,rss='], { encoding: 'utf8' });
  let total = 0;
  const relatives = new Set([browserPid]);
  const rows = output.trim().split('\n').map((line) => line.trim().split(/\s+/).map(Number));
  let previousSize;
  do {
    previousSize = relatives.size;
    for (const [pid, parent] of rows) {
      if (relatives.has(parent)) relatives.add(pid);
    }
  } while (previousSize !== relatives.size);
  for (const [pid, , rss] of rows) {
    if (relatives.has(pid)) total += rss;
  }
  return total;
}
