import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const sharp = require('sharp');

const toolDirectory = dirname(fileURLToPath(import.meta.url));
const appDirectory = resolve(toolDirectory, '..');
const sourceDirectory = resolve(
  appDirectory,
  'design',
  'simplelive-liquid-glass',
);
const outputDirectory = resolve(
  appDirectory,
  'design',
  'simplelive-brand-master',
);

const previewSource = await readFile(
  resolve(sourceDirectory, 'preview.svg'),
  'utf8',
);
const wordmarkSource = await readFile(
  resolve(sourceDirectory, 'layers', '08-simplelive-wordmark.svg'),
  'utf8',
);

function svgInnerMarkup(source) {
  return source
    .replace(/^\s*<svg\b[^>]*>/, '')
    .replace(/<\/svg>\s*$/, '')
    .trim();
}

const inlinedPreview = previewSource
  .replace(
    /<image\s+href="layers\/08-simplelive-wordmark\.svg"[^>]*\/>/,
    `<g id="simplelive-wordmark">\n${svgInnerMarkup(wordmarkSource)}\n  </g>`,
  )
  .replace(
    'SimpleLive Liquid Glass layered icon preview',
    'SimpleLive cross-platform master icon',
  );

const originalDefs = inlinedPreview.match(/<defs>[\s\S]*?<\/defs>/)?.[0];
if (!originalDefs) {
  throw new Error('The preview SVG does not contain a defs block.');
}

const originalBody = svgInnerMarkup(inlinedPreview)
  .replace(/\s*<title>[\s\S]*?<\/title>\s*/, '')
  .replace(originalDefs, '')
  .trim();
const foregroundBody = originalBody
  .replace(/<rect\s+width="1024"\s+height="1024"\s+fill="#F8F5EF"\s*\/?>/, '')
  .trim();

const roundedMaster = `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <title>SimpleLive rounded transparent master icon</title>
  ${originalDefs.replace(
    '</defs>',
    '  <clipPath id="simplelive-rounded-mask"><rect width="1024" height="1024" rx="224"/></clipPath>\n  </defs>',
  )}
  <g clip-path="url(#simplelive-rounded-mask)">
    ${originalBody}
  </g>
</svg>
`;

const masters = [
  ['simplelive-master-1024.svg', inlinedPreview],
  ['simplelive-rounded-transparent-1024.svg', roundedMaster],
];

await mkdir(outputDirectory, { recursive: true });

for (const [svgName, svgSource] of masters) {
  const svgPath = resolve(outputDirectory, svgName);
  const pngPath = svgPath.replace(/\.svg$/, '.png');
  await writeFile(svgPath, svgSource, 'utf8');
  await sharp(Buffer.from(svgSource))
    .resize(1024, 1024, { fit: 'fill' })
    .png({ compressionLevel: 9, adaptiveFiltering: true })
    .toFile(pngPath);
}

const roundedBuffer = Buffer.from(roundedMaster);

await sharp(roundedBuffer)
  .resize(256, 256)
  .png({ compressionLevel: 9, adaptiveFiltering: true })
  .toFile(resolve(appDirectory, 'assets', 'images', 'app_icon_simplelive.png'));
