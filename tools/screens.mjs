// Renders simulated iPhone screenshots of the app with Edge/Chrome. No Mac or GitHub minutes needed.
// The native iOS bridge is stubbed so the page runs exactly as it does inside the app.
//   cd tools && node screens.mjs            -> ../screenshots/*.png
import puppeteer from 'puppeteer-core';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '..');
const out = path.join(root, 'screenshots');
fs.mkdirSync(out, {recursive: true});
const page_url = pathToFileURL(path.join(root, 'web', 'index.html')).href;
const browsers = ['C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe', 'C:/Program Files/Google/Chrome/Application/chrome.exe',
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', '/usr/bin/google-chrome'];
const exe = process.env.BROWSER || browsers.find(p => fs.existsSync(p));

// iPhone 16: 393x852 points, 59pt status bar area, 34pt home indicator area.
const W = 393, H = 852, TOP = 59, BOTTOM = 34;

const stub = `
  window.__plan = []; window.__micOk = true;
  const denied = 'Microphone access was declined. Turn it on in Settings > Shot Timer.';
  window.webkit = {messageHandlers: {timer: {postMessage(m) {
    const N = () => window.stNative;
    if (m.cmd === 'mic') setTimeout(() => N().mic(m.on && window.__micOk, m.on && !window.__micOk ? denied : ''), 20);
    if (m.cmd === 'arm') {
      N().mic(window.__micOk, window.__micOk ? '' : denied);
      const lead = (0.1 + m.delay) * 1000;
      setTimeout(() => N().beep(), lead);
      if (window.__micOk) window.__plan.forEach(t => setTimeout(() => { N().level(0.97); N().shot(t); }, lead + t * 1000));
    }
  }}}};
  setInterval(() => window.stNative && window.__micOk && window.stNative.level(0.04 + Math.random() * 0.1), 80);
`;

// Status bar + home indicator, drawn over the page like the real phone.
const chrome = dark => `
  (() => {
    const css = document.createElement('style');
    css.textContent = 'claude-header{padding-top:${TOP}px!important;min-height:${TOP + 40}px!important}nav{padding-bottom:${BOTTOM}px!important}body{padding-bottom:${80 + BOTTOM}px!important}'
      + '#sb{position:fixed;top:0;left:0;right:0;height:${TOP}px;display:flex;justify-content:space-between;align-items:center;padding:6px 34px 0 52px;font:600 17px -apple-system,Segoe UI,sans-serif;z-index:9;pointer-events:none;color:${dark ? '#fff' : '#000'}}'
      + '#sb svg{height:13px;margin-left:6px}#hi{position:fixed;bottom:8px;left:50%;width:134px;height:5px;margin-left:-67px;border-radius:3px;background:${dark ? '#fff' : '#000'};z-index:9}'
      + '#di{position:fixed;top:11px;left:50%;width:124px;height:36px;margin-left:-62px;border-radius:20px;background:#000;z-index:10}';
    document.head.append(css);
    const sb = document.createElement('div'); sb.id = 'sb';
    sb.innerHTML = '<span>9:41</span><span><svg viewBox="0 0 18 12"><rect x="0" y="8" width="3" height="4" rx="1" fill="currentColor"/><rect x="5" y="5.5" width="3" height="6.5" rx="1" fill="currentColor"/><rect x="10" y="3" width="3" height="9" rx="1" fill="currentColor"/><rect x="15" y="0" width="3" height="12" rx="1" fill="currentColor"/></svg><svg viewBox="0 0 27 13"><rect x=".5" y=".5" width="23" height="12" rx="3.5" fill="none" stroke="currentColor" opacity=".4"/><rect x="2" y="2" width="18" height="9" rx="2" fill="currentColor"/><rect x="25" y="4" width="2" height="5" rx="1" fill="currentColor" opacity=".4"/></svg></span>';
    const hi = document.createElement('div'); hi.id = 'hi';
    const di = document.createElement('div'); di.id = 'di';
    document.body.append(sb, hi, di);
  })();
`;

// Believable past strings for the History tab (sample data).
function seedHistory() {
  const day = (d, h, m) => new Date(2026, 11, d, h, m).getTime();
  const mk = (at, shots, drill) => ({at, delay: 2.6, par: drill ? [drill.par] : [], shots, ...(drill ? {drill} : {})});
  const D = (id, name, rounds, par) => ({id, name, rounds, par});
  return [
    mk(day(31, 10, 42), [1.18, 1.41, 1.63, 1.84, 2.06, 2.27], D('bill', 'Bill Drill', 6, 2.0)),
    mk(day(31, 10, 38), [1.24, 1.46, 1.69, 1.90, 2.11, 2.33], D('bill', 'Bill Drill', 6, 2.0)),
    mk(day(31, 10, 31), [1.36, 1.58, 2.11], D('moz', 'Mozambique', 3, 2.0)),
    mk(day(31, 10, 25), [1.41], D('draw', 'Draw to first shot', 1, 1.5)),
    mk(day(30, 15, 12), [2.05, 2.31, 2.94, 3.19, 3.82, 4.06, 6.41, 6.66, 7.28, 7.52, 8.15, 8.39], D('elpres', 'El Presidente', 12, 10.0)),
    mk(day(30, 15, 4), [1.52, 1.88, 3.91, 4.27, 4.60, 4.94], D('fast', 'F.A.S.T.', 6, 5.0)),
    mk(day(28, 9, 50), [0.98, 1.31, 1.62, 2.04, 2.37, 2.66, 2.97]),
  ];
}

const sleep = ms => new Promise(r => setTimeout(r, ms));

const browser = await puppeteer.launch({executablePath: exe, headless: true,
  args: ['--autoplay-policy=no-user-gesture-required', '--allow-file-access-from-files', '--hide-scrollbars']});

async function open(dark = false, micOk = true) {
  const page = await browser.newPage();
  await page.setViewport({width: W, height: H, deviceScaleFactor: 2, isMobile: true, hasTouch: true});
  await page.emulateMediaFeatures([{name: 'prefers-color-scheme', value: dark ? 'dark' : 'light'}]);
  await page.evaluateOnNewDocument(stub);
  await page.evaluateOnNewDocument(`window.__micOkInit = ${micOk}`);
  await page.goto(page_url);
  await page.evaluate((hist) => {
    localStorage.setItem('st.settings', JSON.stringify({random: false, dmin: 0.6, dmax: 0.6, auto: 2, sens: 62}));
    localStorage.setItem('st.history', JSON.stringify(hist));
  }, seedHistory());
  await page.reload();
  await page.evaluate(`window.__micOk = ${micOk}`);
  await page.evaluate(chrome(dark));
  await page.evaluate(() => document.fonts.ready);
  await sleep(300);
  return page;
}

const shots = [];
async function snap(page, name, caption) {
  await sleep(150);
  await page.screenshot({path: path.join(out, name + '.png')});
  shots.push({file: name + '.png', caption});
  console.log('saved', name);
}
const click = (page, sel) => page.$eval(sel, el => el.click());
const tab = (page, id) => click(page, '#n-' + id);
async function useDrill(page, id) { await tab(page, 'drills'); await click(page, `[data-use="${id}"]`); await sleep(100); }
async function runString(page, plan, {at} = {}) {
  await page.evaluate(p => { window.__plan = p; }, plan);
  await click(page, '#go');
  if (at) return;
  await page.waitForFunction(() => document.getElementById('go').textContent === 'Start', {timeout: 30000});
  await sleep(200);
}

let p = await open();

// 1. Ready, free shoot
await click(p, '#mic'); await sleep(300);
await snap(p, '01-timer-ready', 'Timer, ready. Free shoot mode with the mic on and the live level meter.');

// 2. Drills list
await tab(p, 'drills');
await snap(p, '02-drills', 'Drills tab: each preset lists rounds, par, distance, start position, target and what it trains.');
await p.evaluate(() => scrollTo(0, 1500));
await snap(p, '03-drills-more', 'More drills further down. Each has its own editable par.');

// 3. Bill Drill selected
await useDrill(p, 'bill');
await snap(p, '04-bill-ready', 'Bill Drill loaded on the timer: 6 rounds, par 2.00, 7 yd.');

// 4. Standby + live
const bill = [1.12, 1.33, 1.53, 1.72, 1.91, 2.10].map(x => +(x - 0.19).toFixed(2));
await runString(p, bill, {at: true});
await sleep(250);
await snap(p, '05-standby', 'Start pressed: standby during the random delay, before the beep.');
await sleep(0.7 * 1000 + 1.4 * 1000);
await snap(p, '06-live', 'Listening: shots come in live with the shot count against the drill.');
await p.waitForFunction(() => document.getElementById('go').textContent === 'Start', {timeout: 30000});
await sleep(200);
await snap(p, '07-bill-result', 'String done: stops on the 6th round. Pass, 0.09 under par. Fastest split in green; tap × to delete a false shot.');

// 5. El Presidente over par
await useDrill(p, 'elpres');
await runString(p, [2.21, 2.48, 3.12, 3.39, 4.02, 4.28, 6.71, 6.97, 7.61, 7.88, 8.53, 8.80].map(x => x + 1.7));
await snap(p, '08-elpres-result', 'El Presidente, 12 rounds: 0.50 over par. The long split is the reload.');

// 6. Mozambique
await useDrill(p, 'moz');
await runString(p, [1.29, 1.50, 1.98]);
await snap(p, '09-mozambique-result', 'Mozambique: two to the body, one to the head.');

// 7. History
await tab(p, 'hist');
await snap(p, '10-history', 'History: every string with pass/over tags, first shot, total and splits. Copy as CSV for a spreadsheet.');

// 8. Settings
await tab(p, 'set');
await snap(p, '11-settings', 'Settings: start delay, par beeps, stop at round count.');
await p.evaluate(() => scrollTo(0, 99999));
await snap(p, '12-settings-more', 'Settings: sensitivity, echo ignore, latency fix, auto stop, beep pitch and volume.');
await p.close();

// 9. Dark mode result
p = await open(true);
await click(p, '#mic'); await sleep(200);
await useDrill(p, 'fast');
await runString(p, [1.47, 1.79, 3.62, 3.88, 4.13, 4.41]);
await snap(p, '13-dark-fast', 'Dark mode (follows the phone). F.A.S.T. under its 5.00 par.');
await p.close();

// 10. Mic declined: tap mode
p = await open(false, false);
await click(p, '#mic'); await sleep(200);
await useDrill(p, 'pair');
await runString(p, [], {at: true});
await sleep(900);
await snap(p, '14-tap-mode', 'If microphone access is declined, the app says how to fix it and offers a big Tap = shot button.');
await p.close();

// 11. Privacy policy
p = await open();
await p.goto(page_url.replace('index.html', 'privacy.html'));
await p.evaluate(chrome(false));
await p.evaluate(() => { const c = document.createElement('style'); c.textContent = 'body{padding-top:59px!important}'; document.head.append(c); return document.fonts.ready; });
await snap(p, '15-privacy', 'Privacy policy, linked from Settings: no data collected, mic used on the phone only.');
await p.close();

await browser.close();
fs.writeFileSync(path.join(out, 'shots.json'), JSON.stringify(shots, null, 2));
console.log('done', shots.length);
