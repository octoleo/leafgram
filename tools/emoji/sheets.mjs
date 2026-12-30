// Group the color variants that share a shape on a monochrome reader.
// Preserve Unicode's source order for sequences with an equal sort key.
import { execFileSync } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const [renderer, font, testFile, output] = process.argv.slice(2);
const side = 24;
const columns = 24;
const rows = 20;
const capacity = rows * columns;
const labels = new Set();
for (const line of readFileSync(testFile, 'utf8').split('\n')) {
    if (!line.includes('; fully-qualified')) continue;
    const hex = line.split(';')[0].trim().split(/\s+/);
    const raw = String.fromCodePoint(...hex.map(x => Number.parseInt(x, 16)));
    labels.add(raw.replace(/[\ufe0f\u{1f3fb}-\u{1f3ff}]/gu, ''));
}
const names = [...labels].sort((a, b) =>
    [...a].length - [...b].length || a.codePointAt(0) - b.codePointAt(0));
const masks = execFileSync(renderer, [font], {
    input: names.join('\n') + '\n', encoding: 'utf8', maxBuffer: 4 * 1024 * 1024,
}).slice(0, -1).split('\n');
if (masks.length !== names.length) throw Error('One mask required per input cluster');

const tiles = [];
const indices = new Map();
for (const [i, bits] of masks.entries()) {
    if (!bits) continue;
    if (bits.length !== side * side || /[^01]/.test(bits) || !bits.includes('1')) {
        throw Error('Invalid tile for ' + names[i]);
    }
    indices.set(names[i], tiles.length);
    tiles.push(bits);
}

// Feed binary PBM into ImageMagick. Only transparent paper and solid
// black ink remain, so Studio's image import needs no threshold tuning.
const assets = join(output, 'assets');
mkdirSync(assets);
for (let start = 0; start < tiles.length; start += capacity) {
    const width = columns * side, height = rows * side;
    const pixels = Buffer.alloc(width * height / 8);
    for (const [slot, bits] of tiles.slice(start, start + capacity).entries()) {
        const top = Math.floor(slot / columns) * side, left = (slot % columns) * side;
        for (let y = 0; y < side; ++y) {
            for (let x = 0; x < side; ++x) {
                const bit = (top + y) * width + left + x;
                if (bits[y * side + x] === '1') pixels[bit >> 3] |= 128 >> (bit % 8);
            }
        }
    }
    const path = join(assets, 'emoji_' + start / capacity + '.png');
    const header = Buffer.from('P4\n' + width + ' ' + height + '\n');
    execFileSync('convert', ['pbm:-', '-transparent', 'white', '-depth', '8', '-strip', 'PNG32:' + path],
        { input: Buffer.concat([header, pixels]) });
}

// Singles are arranged first for a small sorted range index. Store only
// multi-codepoint sequences as Lua hash keys.
const ranges = [], sequences = [];
for (const [name, id] of indices) {
    const code = name.codePointAt(0);
    const last = ranges.at(-1);
    if ([...name].length > 1) sequences.push([name, id]);
    else if (last && last[1] + 1 === code) last[1]++;
    else ranges.push([code, code, id]);
}

const aliases = {
    '🫱‍🫲': '🤝', '👨‍🤝‍👨': '👬', '👩‍🤝‍👩': '👭', '👩‍🤝‍👨': '👫',
    '🧑‍❤‍🧑': '💑', '🧑‍❤‍💋‍🧑': '💏', '🧑‍🧒': '👩‍👧', '🧑‍🧒‍🧒': '👩‍👧‍👦',
    '🧑‍🧑‍🧒': '👪', '🧑‍🧑‍🧒‍🧒': '👨‍👩‍👧‍👦', '🍄‍🟫': '🍄', '🍋‍🟩': '🍋',
};
for (const name of names) {
    const suffix = '\u200d➡';
    if (name.endsWith(suffix)) aliases[name] = name.slice(0, -suffix.length);
}
for (const [name, base] of Object.entries(aliases)) {
    if (indices.has(name)) continue;
    if (!indices.has(base)) throw Error('Missing base glyph for ' + name);
    sequences.push([name, indices.get(base)]);
}

const licenses = readFileSync(new URL('../../docs/emoji-licenses.txt', import.meta.url), 'utf8');
const [ofl] = licenses.split('\n\nThe code point and sequence lists');
if (!ofl.includes('SIL OPEN FONT LICENSE')) throw Error('Missing font license');
const lua = [
    '--[[', ofl.trim(), ']]', '',
    '-- Zero-based sprite indexes. Single code point ranges are sorted by Unicode.',
    'local ranges = {',
];
for (let i = 0; i < ranges.length; i += 3) {
    lua.push('    ' + ranges.slice(i, i + 3).map(([lo, hi, id]) =>
        '0x' + lo.toString(16) + ', 0x' + hi.toString(16) + ', ' + id + ',').join('  '));
}
lua.push('}', '', '-- Sequences use their canonical keys without presentation selectors or skin tones.',
    'local groups = {');
for (let i = 0; i < sequences.length; i += 4) {
    lua.push('    ' + sequences.slice(i, i + 4).map(([s, id]) => '["' + s + '"] = ' + id + ',').join(' '));
}
lua.push('}', '', 'return {ranges = ranges, groups = groups}', '');
writeFileSync(join(output, 'emoji_map.lua'), lua.join('\n'));
console.log(tiles.length, 'tiles,', ranges.length, 'ranges,', sequences.length, 'sequences');
