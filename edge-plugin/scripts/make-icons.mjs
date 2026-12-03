#!/usr/bin/env node
/* Generate the extension PNG icons with Node's zlib only (no image
 * dependencies). Blue rounded square, three white dictionary lines and a
 * red pitch-accent dot. Run: node scripts/make-icons.mjs */
import { deflateSync } from "node:zlib";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const outDir = path.join(path.resolve(here, ".."), "icons");
fs.mkdirSync(outDir, { recursive: true });

const BRAND = [47, 111, 237, 255];
const WHITE = [255, 255, 255, 255];
const DANGER = [198, 40, 40, 255];

function insideRoundedRect(x, y, left, top, right, bottom, radius) {
  if (x < left || x > right || y < top || y > bottom) return false;
  const cx = Math.min(Math.max(x, left + radius), right - radius);
  const cy = Math.min(Math.max(y, top + radius), bottom - radius);
  const dx = x - cx;
  const dy = y - cy;
  return dx * dx + dy * dy <= radius * radius;
}

function sample(x, y, size) {
  const margin = size * 0.055;
  const radius = size * 0.22;
  if (!insideRoundedRect(x, y, margin, margin, size - margin, size - margin, radius)) {
    return [0, 0, 0, 0];
  }
  const lineLeft = size * 0.27;
  const lineRight = size * 0.73;
  const thickness = size * 0.06;
  const centers = [0.42, 0.54, 0.66];
  for (const center of centers) {
    const cy = size * center;
    if (
      x >= lineLeft &&
      x <= lineRight &&
      y >= cy - thickness / 2 &&
      y <= cy + thickness / 2
    ) {
      return WHITE;
    }
  }
  const dotX = size * 0.735;
  const dotY = size * 0.35;
  const dotR = size * 0.068;
  const dx = x - dotX;
  const dy = y - dotY;
  if (dx * dx + dy * dy <= dotR * dotR) return DANGER;
  return BRAND;
}

function render(size, supersample = 4) {
  const hi = size * supersample;
  const out = Buffer.alloc(size * size * 4);
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      let r = 0;
      let g = 0;
      let b = 0;
      let a = 0;
      for (let sy = 0; sy < supersample; sy++) {
        for (let sx = 0; sx < supersample; sx++) {
          const px = (x * supersample + sx + 0.5) / supersample;
          const py = (y * supersample + sy + 0.5) / supersample;
          const color = sample(px, py, size);
          const alpha = color[3] / 255;
          r += color[0] * alpha;
          g += color[1] * alpha;
          b += color[2] * alpha;
          a += color[3];
        }
      }
      const count = supersample * supersample;
      const i = (y * size + x) * 4;
      const alpha = a / count;
      const scale = alpha > 0 ? 255 / alpha : 0;
      out[i] = Math.round((r / count) * scale);
      out[i + 1] = Math.round((g / count) * scale);
      out[i + 2] = Math.round((b / count) * scale);
      out[i + 3] = Math.round(alpha);
    }
  }
  return out;
}

const CRC_TABLE = (() => {
  const table = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) {
      c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    }
    table[n] = c >>> 0;
  }
  return table;
})();

function crc32(buffer) {
  let c = 0xffffffff;
  for (let i = 0; i < buffer.length; i++) {
    c = CRC_TABLE[(c ^ buffer[i]) & 0xff] ^ (c >>> 8);
  }
  return (c ^ 0xffffffff) >>> 0;
}

function chunk(type, data) {
  const name = Buffer.from(type, "ascii");
  const length = Buffer.alloc(4);
  length.writeUInt32BE(data.length, 0);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(Buffer.concat([name, data])), 0);
  return Buffer.concat([length, name, data, crc]);
}

function toPng(size, rgba) {
  const signature = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(size, 0);
  ihdr.writeUInt32BE(size, 4);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 6; // RGBA
  ihdr[10] = 0;
  ihdr[11] = 0;
  ihdr[12] = 0;
  const rows = Buffer.alloc(size * (size * 4 + 1));
  for (let y = 0; y < size; y++) {
    rows[y * (size * 4 + 1)] = 0;
    rgba.copy(rows, y * (size * 4 + 1) + 1, y * size * 4, (y + 1) * size * 4);
  }
  return Buffer.concat([
    signature,
    chunk("IHDR", ihdr),
    chunk("IDAT", deflateSync(rows, { level: 9 })),
    chunk("IEND", Buffer.alloc(0)),
  ]);
}

for (const size of [16, 32, 48, 128]) {
  const file = path.join(outDir, `icon${size}.png`);
  fs.writeFileSync(file, toPng(size, render(size)));
  console.log(`wrote ${path.relative(process.cwd(), file)}`);
}
