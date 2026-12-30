// Build one Telegram application module. GitHub wraps the module for
// transport to the publisher, never for a particular reader.
import {
  createCipheriv, createPublicKey, diffieHellman, generateKeyPairSync, hkdfSync, randomBytes,
} from 'node:crypto';
import { writeFileSync } from 'node:fs';

const context = Buffer.from('Papergram distribution v1', 'ascii');

// Allow a copied NAME=value line without evaluating shell syntax.
function setting(env, name) {
  let value = (env[name] ?? '').trim();
  if (value.startsWith(name + '=')) value = value.slice(name.length + 1).trim();
  if (value.length >= 2 && (value[0] === '"' || value[0] === "'") && value.at(-1) === value[0]) {
    value = value.slice(1, -1);
  }
  return value;
}

class ConfigurationError extends Error {}

function build(env) {
  const id = setting(env, 'PAPERGRAM_API_ID');
  const hash = setting(env, 'PAPERGRAM_API_HASH');
  if (!/^[1-9][0-9]{0,9}$/.test(id) || Number(id) > 0x7fffffff)
    throw new ConfigurationError('Expected a positive PAPERGRAM_API_ID.');
  if (!/^[0-9a-f]{32}$/i.test(hash))
    throw new ConfigurationError('Expected a 32-digit hexadecimal PAPERGRAM_API_HASH.');
  // The client needs both values to call auth.exportLoginToken. Neither
  // value protects account data. Users of the package can recover both.
  return Buffer.from('return {api_id = ' + id + ', api_hash = "' + hash.toLowerCase() + '", dc = 2}\n');
}

function seal(recipientHex, plaintext) {
  if (!/^[0-9a-f]{64}$/.test(recipientHex)) throw new Error('Invalid recipient');
  const recipient = Buffer.from(recipientHex, 'hex');
  const deviceKey = createPublicKey({
    format: 'jwk',
    key: { kty: 'OKP', crv: 'X25519', x: recipient.toString('base64url') },
  });
  const { privateKey, publicKey } = generateKeyPairSync('x25519');
  const sender = Buffer.from(publicKey.export({ format: 'jwk' }).x, 'base64url');
  const parties = Buffer.concat([sender, recipient]);
  const secret = diffieHellman({ privateKey, publicKey: deviceKey });
  let key;
  try {
    if (secret.every(byte => byte === 0)) throw new Error('Invalid shared secret');
    key = Buffer.from(hkdfSync('sha256', secret, context, parties, 32));
    const iv = randomBytes(12);
    const cipher = createCipheriv('aes-256-gcm', key, iv, { authTagLength: 16 });
    cipher.setAAD(Buffer.concat([context, parties]));
    return Buffer.concat([
      sender, iv, cipher.update(plaintext), cipher.final(), cipher.getAuthTag(),
    ]).toString('hex');
  } finally {
    secret.fill(0);
    key?.fill(0);
  }
}

let moduleBytes;
let stage = 'Check the output argument.';
try {
  const [mode, output] = process.argv.slice(2);
  if (process.argv.length !== 4 || !output || !['--sealed', '--release'].includes(mode))
    throw new ConfigurationError('Expected --sealed or --release and a new output file.');
  moduleBytes = build(process.env);
  stage = 'Check PAPERGRAM_STUDIO_PUBLIC_KEY and the X25519 runtime.';
  const data = mode === '--sealed' ? seal(process.env.PAPERGRAM_STUDIO_PUBLIC_KEY, moduleBytes) : moduleBytes;
  stage = 'Cannot create a new output file. Check runner permissions and filename conflicts.';
  writeFileSync(output, data, {flag: 'wx', mode: 0o600});
} catch (error) {
  console.error('Could not build Papergram.', error instanceof ConfigurationError ? error.message : stage);
  process.exitCode = 1;
} finally {
  moduleBytes?.fill(0);
}
