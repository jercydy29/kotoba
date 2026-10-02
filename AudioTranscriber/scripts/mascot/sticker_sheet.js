// Builds the onboarding octopus PNGs from the "Kawaii Red Octopus Sticker Sheet".
// Each octopus is cut out of the sheet as drawn (its dark glow background removed);
// only the flashcards and speech bubbles are added here.
//   npm i sharp @resvg/resvg-js   (once, anywhere)
//   node sticker_sheet.js <sheet.png> <png-out-dir>
const sharp = require('sharp');
const { Resvg } = require('@resvg/resvg-js');
const fs = require('fs');
const path = require('path');

const [, , sheetPath, outDir] = process.argv;
const N = 960;
const INK = '#1A0A06';   // the sheet's outline color
const CARD = '#FBFAF7';
const BUBBLE_GRAY = '#E6E5E1';
const RED = '#C4372E';   // the sheet's octopus red
const LINE = 17;         // prop outline, about the octopus outline at these sizes

// Sheet order: top row left to right, then bottom row.
// 0 open eyes, 1 happy closed eyes + cheeks, 2 wink + open mouth,
// 3 closed eyes + open mouth, 4 open eyes + cheeks.

async function cutOut() {
  const { data, info } = await sharp(sheetPath).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
  const W = info.width, H = info.height;
  const red = new Uint8Array(W * H);
  for (let i = 0; i < W * H; i++) {
    const r = data[i * 4], g = data[i * 4 + 1];
    red[i] = r > 120 && r - g > 60 ? 1 : 0;   // body, cheeks and tongue
  }
  // Distance (in px, chessboard) to the nearest octopus-colored pixel, up to 24.
  const MAXD = 24, OUTLINE_MAX = 15;
  const dist = new Uint8Array(W * H).fill(MAXD);
  let frontier = [];
  for (let i = 0; i < W * H; i++) if (red[i]) { dist[i] = 0; frontier.push(i); }
  for (let d = 1; d < MAXD && frontier.length; d++) {
    const next = [];
    for (const i of frontier) {
      const x = i % W, y = (i / W) | 0;
      for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
        const nx = x + dx, ny = y + dy;
        if (nx < 0 || ny < 0 || nx >= W || ny >= H) continue;
        const j = ny * W + nx;
        if (dist[j] > d) { dist[j] = d; next.push(j); }
      }
    }
    frontier = next;
  }
  // Keep the fill, the dark outline and face hugging it; drop the glow and the black
  // background. The outline is far darker (r ~18) than the glow beside it (r 38+).
  const out = Buffer.alloc(W * H * 4);
  for (let i = 0; i < W * H; i++) {
    const r = data[i * 4];
    let a = 0;
    // The outline is about 13 px thick; past it is only glow or background.
    if (dist[i] <= 2) a = 1;
    else if (dist[i] <= OUTLINE_MAX) a = Math.min(1, Math.max(0, (34 - r) / 12), OUTLINE_MAX + 1 - dist[i]);
    if (a > 0 && dist[i] > 2) { out[i * 4] = 0x1A; out[i * 4 + 1] = 0x0A; out[i * 4 + 2] = 0x06; }
    else { out[i * 4] = data[i * 4]; out[i * 4 + 1] = data[i * 4 + 1]; out[i * 4 + 2] = data[i * 4 + 2]; }
    out[i * 4 + 3] = Math.round(a * 255);
  }
  // Split into the five octopuses by bounding boxes of the fill.
  const boxes = [];
  const seen = new Uint8Array(W * H);
  for (let s = 0; s < W * H; s++) {
    if (!red[s] || seen[s]) continue;
    let minX = W, minY = H, maxX = 0, maxY = 0, count = 0;
    const stack = [s]; seen[s] = 1;
    while (stack.length) {
      const i = stack.pop(); const x = i % W, y = (i / W) | 0; count++;
      if (x < minX) minX = x; if (x > maxX) maxX = x; if (y < minY) minY = y; if (y > maxY) maxY = y;
      for (const j of [i - 1, i + 1, i - W, i + W]) if (j >= 0 && j < W * H && red[j] && !seen[j]) { seen[j] = 1; stack.push(j); }
    }
    if (count > 20000) boxes.push({ minX, minY, maxX, maxY });
  }
  boxes.sort((a, b) => (Math.round(a.minY / 300) - Math.round(b.minY / 300)) || a.minX - b.minX);
  if (boxes.length !== 5) throw new Error(`expected 5 octopuses, found ${boxes.length}`);
  const pad = MAXD;
  return Promise.all(boxes.map(async b => {
    const left = b.minX - pad, top = b.minY - pad;
    const width = b.maxX - b.minX + 2 * pad, height = b.maxY - b.minY + 2 * pad;
    const png = await sharp(out, { raw: { width: W, height: H, channels: 4 } })
      .extract({ left, top, width, height }).png().toBuffer();
    // Head center: middle of the box, one head radius below the top of the fill.
    const headR = (b.maxX - b.minX) * 0.31;
    return { png, width, height, headX: (b.minX + b.maxX) / 2 - left, headY: b.minY + headR - top, span: b.maxX - b.minX };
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
  const o = await cutOut();
  // Full size, centered: the same spot for every page that shows the whole octopus.
  const full = (i) => place(o[i], 480, 352, 880);
  const wave = await full(4);
  await compose('octopus-wave', [wave]);
  // The sheet's two drawings differ slightly in the tentacles, so the blink frame is the
  // waving octopus with only its eyes swapped for the closed ones; the body never jumps.
  const closed = await sharp({ create: { width: N, height: N, channels: 4, background: { r: 0, g: 0, b: 0, alpha: 0 } } })
    .composite([await full(1)]).png().toBuffer();
  const eyeMask = svgLayer('<filter id="f"><feGaussianBlur stdDeviation="4"/></filter><g filter="url(#f)" fill="#fff">' +
    '<ellipse cx="357" cy="341" rx="60" ry="50"/><ellipse cx="604" cy="341" rx="60" ry="50"/></g>').input;
  const eyes = await sharp(closed).composite([{ input: eyeMask, blend: 'dest-in' }]).png().toBuffer();
  await compose('octopus-wave-blink', [wave, { input: eyes, left: 0, top: 0 }]);
  await compose('octopus-cheer', [await full(3)]);

  // Flashcards behind, at the spots where the app writes the words; the raised arms
  // hold their lower edges, and the head stays clear of the text.
  await compose('octopus-two-cards', [
    svgLayer(rrect(183, 272, 225, 285, 24, -3, CARD) + rrect(777, 272, 225, 285, 24, 2, CARD)),
    await place(o[0], 480, 470, 690),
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
