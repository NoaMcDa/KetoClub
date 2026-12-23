#!/usr/bin/env node
/* Makes every icon and native splash file from the one drawing of the
   Komeet mark, assets/icon/komeet_mark.svg (issues #66, #869). A manual-run
   generator, not part of `flutter pub get` or CI: run it only when the mark
   or its colours change, and look at the result.

   Needs Node with Playwright and its Chromium, and Flutter on the PATH.

   Usage, from the repository root: node tool/generate_brand_assets.cjs

   1. Draws the source images:
        assets/icon/icon.png             1024x1024, opaque. The iOS and web
                                         icons and the old Android icon.
        assets/icon/icon_foreground.png  1024x1024, clear. Android's adaptive
                                         icon, over `adaptive_icon_background`.
        assets/splash/branding_*.png     1024x1024, clear. The native splash,
                                         light and dark.
   2. Runs flutter_launcher_icons and flutter_native_splash (pubspec.yaml).
   3. Redraws what those two cannot get right by shrinking one image:
        - icons of 64px and less, from the drawing made for that size;
        - the maskable web icons, whose safe zone is a circle four fifths
          of the icon wide;
        - the favicon at 16px and at 32px.

   The colours are the owner's chosen palette: AppTokens' comet and glow on
   the theme's ground, and on an icon an amber comet on night blue. */
'use strict';

const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');

const ROOT = path.dirname(__dirname);
const SVG = fs.readFileSync(
  path.join(ROOT, 'assets/icon/komeet_mark.svg'),
  'utf8',
);

const NIGHT_BLUE = '#264A86'; // AppTokens.lightComet, lightBg's comet.
// On an icon the eye is a hole: the ground shows through it.
const ICON = { body: '#F0AE45', streak: '#FAF7F0', eye: NIGHT_BLUE };
const LIGHT = { body: NIGHT_BLUE, streak: '#E29F36', eye: '#E29F36' };
const DARK = { body: '#8FB2EE', streak: '#EFB656', eye: '#EFB656' };

/** The drawing made for an image [size] pixels wide. */
const drawingFor = (size) =>
  size <= 16 ? 'tiny' : size <= 64 ? 'small' : 'large';

/** How much of an icon's width the mark's own square takes. */
const SCALE = { tiny: 0.98, small: 0.92, large: 0.86 };

async function render(page, file, size, options) {
  const { colors, ground, drawing = drawingFor(size) } = options;
  const { scale = SCALE[drawing] } = options;
  const inset = 50 * (1 - scale);
  await page.setViewportSize({ width: size, height: size });
  await page.setContent(`<!DOCTYPE html><style>
    html, body { margin: 0; background: ${ground ?? 'transparent'}; }
    #defs { display: none; }
    #mark { display: block; overflow: visible; --body: ${colors.body};
      --streak: ${colors.streak}; --eye: ${colors.eye}; }
    </style><div id="defs">${SVG}</div>
    <svg id="mark" width="${size}" height="${size}" viewBox="0 0 100 100"
      ><use href="#${drawing}" x="${inset}" y="${inset}"
      width="${100 * scale}" height="${100 * scale}"/></svg>`);
  const out = path.join(ROOT, file);
  await page.screenshot({ path: out, omitBackground: !ground });
  console.log(`drew ${file} (${size}px, ${drawing})`);
}

/** The width of the PNG at [file], from its header. */
const widthOf = (file) =>
  fs.readFileSync(path.join(ROOT, file)).readUInt32BE(16);

async function main() {
  const browser = await chromium.launch();
  try {
    await drawAll(await browser.newPage());
  } finally {
    await browser.close();
  }
}

async function drawAll(page) {
  const icon = { colors: ICON, ground: NIGHT_BLUE };

  await render(page, 'assets/icon/icon.png', 1024, icon);
  // Android insets this image and cuts it to a circle or a squircle.
  await render(page, 'assets/icon/icon_foreground.png', 1024, {
    colors: ICON,
    scale: 0.7,
  });
  // Android 12 shows the middle two thirds of the splash image, in a circle.
  for (const [name, colors] of [
    ['light', LIGHT],
    ['dark', DARK],
  ]) {
    await render(page, `assets/splash/branding_${name}.png`, 1024, {
      colors,
      scale: 0.48,
    });
  }

  for (const command of [
    'flutter_launcher_icons',
    'flutter_native_splash:create',
  ]) {
    execFileSync('dart', ['run', command], { cwd: ROOT, stdio: 'inherit' });
  }

  const ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
  const res = 'android/app/src/main/res';
  const generated = [
    ...fs
      .readdirSync(path.join(ROOT, ios))
      .filter((name) => name.endsWith('.png'))
      .map((name) => `${ios}/${name}`),
    ...fs
      .readdirSync(path.join(ROOT, res))
      .filter((name) => name.startsWith('mipmap-'))
      .map((name) => `${res}/${name}/launcher_icon.png`)
      .filter((name) => fs.existsSync(path.join(ROOT, name))),
  ];
  for (const file of generated) {
    const size = widthOf(file);
    if (size <= 64) await render(page, file, size, icon);
  }
  for (const size of [192, 512]) {
    await render(page, `web/icons/Icon-maskable-${size}.png`, size, {
      ...icon,
      scale: 0.7,
    });
  }
  await render(page, 'web/favicon.png', 16, icon);
  await render(page, 'web/icons/favicon-32.png', 32, icon);
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
