// Generates the HarmonyOS launcher and startup icons and in-app marks.
// Run from simple_live_app with sharp available.

import { readFile, writeFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const sharp = require('sharp');

const toolDirectory = dirname(fileURLToPath(import.meta.url));
const appDirectory = resolve(toolDirectory, '..');
const masterDirectory = resolve(
  appDirectory,
  'design',
  'simplelive-brand-master',
);

const [squareMaster, roundedMaster] = await Promise.all([
  readFile(resolve(masterDirectory, 'simplelive-master-1024.svg')),
  readFile(resolve(masterDirectory, 'simplelive-rounded-transparent-1024.svg')),
]);

// Derive the dark in-app mark from the same artwork.
const darkRoundedMaster = Buffer.from(
  roundedMaster
    .toString('utf8')
    .replaceAll('#F8F5EF', '#211E2F')
    .replaceAll('#725EF1', '#897AF5')
    .replaceAll('#5D4BDD', '#7867F0')
    .replaceAll('#FF806D', '#FF9A88'),
);

async function writePng(source, size, target, { opaque = false } = {}) {
  let pipeline = sharp(source, { density: 384 }).resize(size, size, {
    fit: 'fill',
  });
  if (opaque) {
    pipeline = pipeline.flatten({ background: '#F8F5EF' });
  }
  await writeFile(
    resolve(appDirectory, target),
    await pipeline.png({ compressionLevel: 9, adaptiveFiltering: true }).toBuffer(),
  );
}

await writePng(
  squareMaster,
  1024,
  'ohos/entry/src/main/resources/base/media/icon.png',
  { opaque: true },
);
await writePng(
  roundedMaster,
  256,
  'ohos/entry/src/main/resources/base/media/start_window_icon.png',
);
await writePng(roundedMaster, 512, 'assets/images/logo.png');
await writePng(darkRoundedMaster, 512, 'assets/images/logo_dark.png');
