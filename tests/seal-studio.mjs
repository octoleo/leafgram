// Exercise the publisher CLI in isolated processes with synthetic values only.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import {
  createDecipheriv, createPublicKey, diffieHellman, generateKeyPairSync, hkdfSync,
} from 'node:crypto';
import { existsSync, mkdtempSync, readFileSync, rmSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const cli = fileURLToPath(new URL('../tools/seal-studio.mjs', import.meta.url));
const device = generateKeyPairSync('x25519');
const rawPublic = pair => pair.publicKey.export({ type: 'spki', format: 'der' }).subarray(-32);
const input = {
  PAPERGRAM_STUDIO_PUBLIC_KEY: rawPublic(device).toString('hex'),
  PAPERGRAM_API_ID: '1234567',
  PAPERGRAM_API_HASH: 'AbCd'.repeat(8),
  PAPERGRAM_VAULT_KEY: 'F2'.repeat(32),
};

// Decode raw X25519 keys via SPKI, independently of the publisher's JWK encoder.
function open(data, pair = device) {
  const sender = data.subarray(0, 32);
  const publicKey = createPublicKey({
    format: 'der', type: 'spki',
    key: Buffer.concat([Buffer.from('302a300506032b656e032100', 'hex'), sender]),
  });
  const secret = diffieHellman({ privateKey: pair.privateKey, publicKey });
  const parties = Buffer.concat([sender, rawPublic(pair)]);
  const label = Buffer.from('Papergram Studio v1');
  const key = hkdfSync('sha256', secret, label, parties, 32);
  const decipher = createDecipheriv('aes-256-gcm', key, data.subarray(32, 44));
  decipher.setAAD(Buffer.concat([label, parties]));
  decipher.setAuthTag(data.subarray(-16));
  return Buffer.concat([
    decipher.update(data.subarray(44, -16)), decipher.final(),
  ]).toString('ascii');
}

const dir = mkdtempSync(join(tmpdir(), 'papergram-seal-'));
let counter = 0;
function run(changes = {}, failure = '', output = join(dir, String(++counter))) {
  const env = { ...input, ...changes };
  const result = spawnSync(process.execPath, [cli, output], { env, encoding: 'utf8' });
  assert.equal(result.status, failure ? 1 : 0);
  assert.equal(result.stdout, '');
  if (failure) {
    assert.match(result.stderr, /^Could not seal Papergram configuration\.[^\n]+\n$/);
    assert.ok(result.stderr.includes(failure));
    for (const value of Object.values(env)) {
      if (value?.length > 6) assert.ok(!result.stderr.includes(value));
    }
    return output;
  }
  assert.equal(result.stderr, '');
  assert.equal(statSync(output).mode & 0o077, 0);
  const encoded = readFileSync(output, 'utf8');
  assert.match(encoded, /^(?:[a-f0-9]{2})+$/);
  return Buffer.from(encoded, 'hex');
}

try {
  const expected = 'PAPERGRAM_API_ID=1234567\nPAPERGRAM_API_HASH=' + 'abcd'.repeat(8) +
    '\nPAPERGRAM_VAULT_KEY=';
  const data = run();
  assert.equal(open(data), expected + 'f2'.repeat(32) + '\n');
  assert.equal(open(run({ PAPERGRAM_VAULT_KEY: undefined })), expected + '\n');
  assert.equal(open(run({ PAPERGRAM_VAULT_KEY: '' })), expected + '\n');
  assert.equal(open(run({
    PAPERGRAM_API_ID: '  "1234567"\r\n',
    PAPERGRAM_API_HASH: "PAPERGRAM_API_HASH='" + input.PAPERGRAM_API_HASH + "'\n",
    PAPERGRAM_VAULT_KEY: input.PAPERGRAM_VAULT_KEY + '\r\n',
  })), expected + 'f2'.repeat(32) + '\n');
  const second = run();
  assert.notDeepEqual(second.subarray(0, 32), data.subarray(0, 32));
  assert.notDeepEqual(second.subarray(32, 44), data.subarray(32, 44));
  assert.throws(() => open(data, generateKeyPairSync('x25519')));
  for (const offset of [0, 32, 44, data.length - 1]) {
    const modified = Buffer.from(data);
    modified[offset] ^= 1;
    assert.throws(() => open(modified));
  }
  for (const [name, invalid] of Object.entries({
    PAPERGRAM_API_ID: [undefined, '0', '001', '-1', '2147483648', '1\n2'],
    PAPERGRAM_API_HASH: [undefined, 'a'.repeat(31), 'G'.repeat(32), 'a'.repeat(16) + '\n' + 'b'.repeat(16)],
    PAPERGRAM_VAULT_KEY: ['a'.repeat(63), '0'.repeat(64), 'g'.repeat(64), '   ', '""'],
    PAPERGRAM_STUDIO_PUBLIC_KEY: [undefined, 'A'.repeat(64), 'a'.repeat(62), '0'.repeat(64)],
  })) {
    for (const value of invalid) {
      const filename = run({ [name]: value }, name);
      assert.equal(existsSync(filename), false);
    }
  }
  const first = join(dir, '1');
  run({}, 'output file', first);
  assert.equal(readFileSync(first, 'utf8'), data.toString('hex'));
  console.log('Studio publisher sealing, validation and authenticated decryption passed');
} finally {
  rmSync(dir, { recursive: true, force: true });
}
