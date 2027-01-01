// Resizes the app icon for the web app's home-screen icons.
import puppeteer from 'puppeteer-core';
import fs from 'node:fs';
const exe = ['C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe', 'C:/Program Files/Google/Chrome/Application/chrome.exe'].find(p => fs.existsSync(p));
const src = 'data:image/png;base64,' + fs.readFileSync('../ios/ShotTimer/Assets.xcassets/AppIcon.appiconset/icon-1024.png').toString('base64');
const b = await puppeteer.launch({executablePath: exe, headless: true});
const p = await b.newPage();
for (const n of [180, 192, 512]) {
  await p.setViewport({width: n, height: n});
  await p.setContent(`<body style="margin:0"><img src="${src}" width="${n}" height="${n}" style="display:block"></body>`);
  await p.screenshot({path: `../web/icon-${n}.png`});
}
await b.close(); console.log('web icons ok');
