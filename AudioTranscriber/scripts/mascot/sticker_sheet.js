// Builds the onboarding octopus PNGs from the sticker octopus frames in
// docs/design-reference/octopus-sticker/ (high-resolution redraws of the "Kawaii Red
// Octopus Sticker Sheet", one file per face, all sharing one body). The octopuses are
// used as they are; only the flashcards and speech bubbles are added here.
//   npm i sharp @resvg/resvg-js   (once, anywhere)
//   node sticker_sheet.js <frames-dir> <png-out-dir>
const sharp = require('sharp');
const { Resvg } = require('@resvg/resvg-js');
const fs = require('fs');
const path = require('path');

const [, , framesDir, outDir] = process.argv;
const N = 960;
const INK = '#1A0A06';   // the octopus outline color
const CARD = '#FBFAF7';
const BUBBLE_GRAY = '#E6E5E1';
const RED = '#C4372E';   // the octopus red
const LINE = 17;         // prop outline, about the octopus outline at these sizes

const FRAMES = ['octopus-1-open-eyes', 'octopus-2-closed-eyes-cheeks', 'octopus-3-wink-open-mouth',
  'octopus-4-closed-eyes-open-mouth', 'octopus-5-open-eyes-cheeks'];

// Loads each frame and measures its red fill, so every page places the octopus by
// the same body size and head position.
async function loadFrames() {
  return Promise.all(FRAMES.map(async name => {
    const file = path.join(framesDir, `${name}.png`);
    const { data, info } = await sharp(file).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
    let minX = info.width, minY = info.height, maxX = 0, maxY = 0;
    for (let y = 0; y < info.height; y++) for (let x = 0; x < info.width; x++) {
      const i = (y * info.width + x) * 4;
      if (data[i + 3] > 200 && data[i] > 120 && data[i] - data[i + 1] > 60) {
        if (x < minX) minX = x; if (x > maxX) maxX = x; if (y < minY) minY = y; if (y > maxY) maxY = y;
      }
    }
    const headR = (maxX - minX) * 0.31;
    return { png: await sharp(file).png().toBuffer(), width: info.width, height: info.height,
      headX: (minX + maxX) / 2, headY: minY + headR, span: maxX - minX };
  }));
}

// Places octopus `o` on a 960 canvas, its head center at (cx, cy), `span` px wide.
async function place(o, cx, cy, span) {
  const k = span / o.span;
  const w = Math.round(o.width * k), h = Math.round(o.height * k);
  const png = await sharp(o.png).resize(w, h, { kernel: 'lanczos3' }).png().toBuffer();
  let left = Math.round(cx - o.headX * k), top = Math.round(cy - o.headY * k);
  // Crop anything past the canvas (only empty padding should be there).
  const ex = { left: Math.max(0, -left), top: Math.max(0, -top) };
  const cw = Math.min(w - ex.left, N - Math.max(left, 0)), ch = Math.min(h - ex.top, N - Math.max(top, 0));
  const cropped = await sharp(png).extract({ left: ex.left, top: ex.top, width: cw, height: ch }).toBuffer();
  return { input: cropped, left: Math.max(left, 0), top: Math.max(top, 0) };
}

function svgLayer(body) {
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${N} ${N}" width="${N}" height="${N}">${body}</svg>`;
  return { input: Buffer.from(new Resvg(svg).render().asPng()), left: 0, top: 0 };
}

function rrect(cx, cy, w, h, r, rot, fill) {
  return `<rect x="${cx - w / 2}" y="${cy - h / 2}" width="${w}" height="${h}" rx="${r}" fill="${fill}" ` +
    `stroke="${INK}" stroke-width="${LINE}" stroke-linejoin="round" transform="rotate(${rot} ${cx} ${cy})"/>`;
}

async function compose(name, layers) {
  await sharp({ create: { width: N, height: N, channels: 4, background: { r: 0, g: 0, b: 0, alpha: 0 } } })
    .composite(layers).png().toFile(path.join(outDir, `${name}.png`));
  console.log('wrote', name);
}

(async () => {
  fs.mkdirSync(outDir, { recursive: true });
  const o = await loadFrames();
  // Full size, centered: the same spot for every page that shows the whole octopus.
  const full = (i) => place(o[i], 480, 352, 880);
  await compose('octopus-wave', [await full(4)]);
  await compose('octopus-wave-blink', [await full(1)]);
  await compose('octopus-cheer', [await full(3)]);

  // Flashcards behind, at the spots where the app writes the words; the raised arms
  // hold their lower edges, and the head stays clear of the text.
  await compose('octopus-two-cards', [
    svgLayer(rrect(183, 272, 225, 285, 24, -3, CARD) + rrect(777, 272, 225, 285, 24, 2, CARD)),
    await place(o[0], 480, 478, 660),
  ]);

  // Speech bubbles at the app's text spots: gray English, red arrow, off-white Japanese
  // whose tail points at the winking, talking octopus.
  await compose('octopus-translate', [
    await place(o[2], 286, 626, 520),
    svgLayer(
      rrect(720, 180, 420, 180, 40, 0, BUBBLE_GRAY) +
      `<path d="M702 292 L738 292 L738 312 L754 312 L720 346 L686 312 L702 312 Z" fill="${RED}" stroke="${INK}" stroke-width="8" stroke-linejoin="round"/>` +
      // The lower bubble, its bottom-left corner drawn out into a tail.
      `<path d="M550 355 H890 A40 40 0 0 1 930 395 V495 A40 40 0 0 1 890 535 H600 L428 518 L510 488 V395 A40 40 0 0 1 550 355 Z" ` +
      `fill="${CARD}" stroke="${INK}" stroke-width="${LINE}" stroke-linejoin="round"/>`),
  ]);
})();
