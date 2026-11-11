// Writes one SVG "sheet" per icon and theme: the icon's animation from rest to hover as FRAMES poses side by side.
// Run by config/make-icons.py, which turns each sheet into a PNG strip for the app.
//
//   node config/icon-sheets.mjs <kubai-icons clone> <out dir> <frame px>
//
// The poses come from Kubai Icons' own code (renderSVG with a progress from 0, rest, to 1, hover), in the Soft variant, in each
// theme's colour. MIT licence, see config/kubai-icons-LICENSE.txt.
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const [, , kubai, outDir, px = '112'] = process.argv;
const FRAMES = 13;   // poses at progress 0, 1/12, ... 1. The app picks the nearest while it plays.
const config = JSON.parse(fs.readFileSync(new URL('./icons.json', import.meta.url), 'utf8'));

const { loadIcons } = await import(pathToFileURL(path.join(kubai, 'tools/registry.mjs')));
const { renderSVG } = await import(pathToFileURL(path.join(kubai, 'packages/core/src/render.js')));
const { icons } = await loadIcons();
const byName = new Map(icons.map((d) => [d.name, d]));

fs.mkdirSync(outDir, { recursive: true });

// One sheet per icon and colour. The neutral colours are for icons that sit on plain glass, where a theme colour would not show
// well: "inkLight" for dark mode, "inkDark" for light mode.
const jobs = [];
for (const [appName, kubaiName] of Object.entries(config.icons)) {
  for (const [theme, accent] of Object.entries(config.themes)) jobs.push({ appName, kubaiName, theme, accent });
}
for (const appName of config.neutral?.icons ?? []) {
  for (const [theme, accent] of Object.entries(config.neutral.themes)) jobs.push({ appName, kubaiName: config.icons[appName], theme, accent });
}

let n = 0;
for (const { appName, kubaiName, theme, accent } of jobs) {
  const def = byName.get(kubaiName);
  if (!def) throw new Error(`no Kubai icon called ${kubaiName}`);
  const parts = [];
  for (let i = 0; i < FRAMES; i++) {
    let svg = renderSVG(def, { accent: `#${accent}`, variant: 'soft', size: Number(px), progress: i / (FRAMES - 1), k: `f${i}` });
    // A neutral base leaves the line tones dim; where a sheet needs it, one derived colour is swapped for a lighter one.
    for (const [from, to] of Object.entries(config.neutral?.recolour?.[theme] ?? {})) svg = svg.replaceAll(from, to);
    // Each pose goes in its own nested <svg>, so the sheet is one document with unique ids per pose.
    parts.push(svg.replace('<svg ', `<svg x="${i * px}" y="0" `));
  }
  const sheet = `<svg xmlns="http://www.w3.org/2000/svg" width="${FRAMES * px}" height="${px}" viewBox="0 0 ${FRAMES * px} ${px}">${parts.join('')}</svg>`;
  fs.writeFileSync(path.join(outDir, `${appName}-${theme}.svg`), sheet);
  n++;
}
console.log(`wrote ${n} sheets`);
