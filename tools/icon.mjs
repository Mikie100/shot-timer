// Renders the 1024px app icon into the asset catalog.
import puppeteer from 'puppeteer-core';
import fs from 'node:fs';
const exe = ['C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe', 'C:/Program Files/Google/Chrome/Application/chrome.exe'].find(p => fs.existsSync(p));
const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
<rect width="1024" height="1024" fill="#ff5a00"/>
<rect x="452" y="118" width="120" height="70" rx="18" fill="#fff"/>
<rect x="492" y="170" width="40" height="60" fill="#fff"/>
<circle cx="512" cy="570" r="330" fill="none" stroke="#fff" stroke-width="64"/>
<circle cx="512" cy="570" r="150" fill="none" stroke="#fff" stroke-width="28"/>
<g stroke="#fff" stroke-width="28" stroke-linecap="round">
<line x1="512" y1="330" x2="512" y2="420"/><line x1="512" y1="720" x2="512" y2="810"/>
<line x1="272" y1="570" x2="362" y2="570"/><line x1="662" y1="570" x2="752" y2="570"/></g>
<circle cx="512" cy="570" r="30" fill="#fff"/>
<path d="M512 570 L512 280" stroke="#121416" stroke-width="0"/>
</svg>`;
const b = await puppeteer.launch({executablePath: exe, headless: true});
const p = await b.newPage();
await p.setViewport({width: 1024, height: 1024});
await p.setContent(`<body style="margin:0">${svg}</body>`);
await p.screenshot({path: '../ios/ShotTimer/Assets.xcassets/AppIcon.appiconset/icon-1024.png', omitBackground: false});
await b.close();
console.log('icon ok');
