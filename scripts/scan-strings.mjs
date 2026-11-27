// Usage: node scan-strings.mjs <folder> <pattern>...  (case-insensitive, ASCII/UTF-8 and UTF-16LE)
// Prints "file: pattern" for each file with a hit and exits 1 if anything was found.
import { openSync, readSync, closeSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';

const [folder, ...patterns] = process.argv.slice(2);
const needles = patterns.flatMap(p => [Buffer.from(p.toLowerCase(), 'utf8'), Buffer.from(p.toLowerCase(), 'utf16le')].map(bytes => ({ p, bytes })));
const longest = Math.max(...needles.map(n => n.bytes.length));
const lower = buffer => { for (let i = 0; i < buffer.length; i++) { const c = buffer[i]; if (c >= 65 && c <= 90) buffer[i] = c + 32; } return buffer; };
let found = 0;

function scan(file) {
  const fd = openSync(file, 'r');
  const chunk = Buffer.alloc(16 * 1024 * 1024 + longest);
  let carry = 0, position = 0;
  try {
    for (;;) {
      const read = readSync(fd, chunk, carry, chunk.length - carry, position);
      if (read <= 0) return;
      position += read;
      const view = lower(chunk.subarray(0, carry + read));
      for (const { p, bytes } of needles) if (view.indexOf(bytes) >= 0) { console.log(`${file}: ${p}`); found++; return; }
      carry = Math.min(longest, view.length);
      view.copy(chunk, 0, view.length - carry);
    }
  } finally { closeSync(fd); }
}

(function walk(dir) {
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) walk(path); else scan(path);
  }
})(folder);
process.exit(found ? 1 : 0);
