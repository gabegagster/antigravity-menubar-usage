#!/usr/bin/env node
import { createRequire } from 'module';
import zlib from 'zlib';

const require = createRequire(import.meta.url);
const { chromium } = require('/home/mein-mac/.local/share/visual-verify/node_modules/playwright-core');

const CHARS = '0123456789:ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz–-·.()!% ';
const FONT = '400 25px "Liberation Sans", sans-serif';

async function main() {
  const browser = await chromium.launch({
    executablePath: '/usr/bin/chromium',
    args: ['--headless=new', '--no-sandbox'],
  });

  try {
    const page = await browser.newPage({ viewport: { width: 200, height: 100 } });
    const atlas = await page.evaluate(({ chars, font }) => {
      const size = 64;
      const drawX = 16;
      const baselineY = 46;
      const canvas = document.createElement('canvas');
      canvas.width = size;
      canvas.height = size;
      const ctx = canvas.getContext('2d', { willReadFrequently: true });

      const glyphs = {};
      let capTopOffset = null;
      let capBottomOffset = null;

      for (const ch of chars) {
        ctx.clearRect(0, 0, size, size);
        ctx.font = font;
        ctx.textBaseline = 'alphabetic';
        ctx.textAlign = 'left';
        ctx.fillStyle = '#ffffff';
        ctx.fillText(ch, drawX, baselineY);

        const metrics = ctx.measureText(ch);
        const advance = Math.round(metrics.width);
        const img = ctx.getImageData(0, 0, size, size).data;

        let minX = size, minY = size, maxX = -1, maxY = -1;
        for (let y = 0; y < size; y++) {
          for (let x = 0; x < size; x++) {
            const a = img[(y * size + x) * 4 + 3];
            if (a > 0) {
              if (x < minX) minX = x;
              if (y < minY) minY = y;
              if (x > maxX) maxX = x;
              if (y > maxY) maxY = y;
            }
          }
        }

        if (maxX < minX) {
          glyphs[ch] = [0, 0, 0, 0, advance, ''];
          continue;
        }

        const w = maxX - minX + 1;
        const h = maxY - minY + 1;
        const xOff = minX - drawX;
        const yOff = minY - baselineY; // negative = above baseline

        if (ch === '0' || ch === 'H' || ch === 'M') {
          if (capTopOffset === null || yOff < capTopOffset) capTopOffset = yOff;
          const bot = yOff + h;
          if (capBottomOffset === null || bot > capBottomOffset) capBottomOffset = bot;
        }

        const alphas = [];
        for (let y = minY; y <= maxY; y++) {
          for (let x = minX; x <= maxX; x++) {
            alphas.push(img[(y * size + x) * 4 + 3]);
          }
        }
        glyphs[ch] = [xOff, yOff, w, h, advance, alphas];
      }

      // Compute baseline offset so cap-height center lands at y = 18.0
      const capCenterFromBaseline = (capTopOffset + capBottomOffset) / 2;
      return {
        font,
        cap_top: capTopOffset,
        cap_bottom: capBottomOffset,
        cap_center: capCenterFromBaseline,
        glyphs,
      };
    }, { chars: CHARS, font: FONT });

    // Build compact binary alpha buffer and reference offsets
    const rawChunks = [];
    let offset = 0;
    const compactGlyphs = {};
    for (const [ch, val] of Object.entries(atlas.glyphs)) {
      const [xOff, yOff, w, h, advance, alphas] = val;
      if (w === 0 || h === 0) {
        compactGlyphs[ch] = [0, 0, 0, 0, advance, 0, 0];
        continue;
      }
      const buf = Buffer.from(alphas);
      rawChunks.push(buf);
      compactGlyphs[ch] = [xOff, yOff, w, h, advance, offset, buf.length];
      offset += buf.length;
    }

    const alphaBuf = Buffer.concat(rawChunks);
    const metaJson = Buffer.from(JSON.stringify({
      font: atlas.font,
      cap_center: atlas.cap_center,
      g: compactGlyphs,
    }), 'utf8');

    // Format: 4-byte BE meta len + metaJson + alphaBuf, zlib compressed (level 9)
    const lenBuf = Buffer.alloc(4);
    lenBuf.writeUInt32BE(metaJson.length, 0);
    const packed = Buffer.concat([lenBuf, metaJson, alphaBuf]);
    const compressed = zlib.deflateSync(packed, { level: 9 });
    const b64 = compressed.toString('base64');

    console.log(`Chars: ${CHARS.length}`);
    console.log(`Cap center from baseline: ${atlas.cap_center}`);
    console.log(`Packed size: ${packed.length} bytes -> zlib: ${compressed.length} bytes -> b64: ${b64.length} chars`);
    console.log('---BEGIN_GLYPH_ATLAS_B64---');
    console.log(b64);
    console.log('---END_GLYPH_ATLAS_B64---');
  } finally {
    await browser.close();
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
