// Seal the publisher registration for Studio and optionally a separate reader.
// Run in a protected environment. Only the envelopes are suitable for transfer.
import {
  createCipheriv, createPublicKey, diffieHellman, generateKeyPairSync, hkdfSync, randomBytes,
} from 'node:crypto';
import { rmSync, writeFileSync } from 'node:fs';

const context = Buffer.from('Papergram Studio v1', 'ascii');
const readerDomain = Buffer.from('Papergram reader vault v1', 'ascii');

// Accept the value, or the matching line from papergram.txt. Never evaluate
// assignments or strip characters from inside a credential.
function setting(env, name) {
  let value = (env[name] ?? '').trim();
  if (value.startsWith(name + '=')) value = value.slice(name.length + 1).trim();
  if (value.length >= 2 && (value[0] === '"' || value[0] === "'") && value.at(-1) === value[0]) {
    value = value.slice(1, -1);
  }
  return value;
}

class ConfigurationError extends Error {}

// Bind the local session key to this recipient, independently of the fresh
// key pair and nonce used for each delivery of the publisher registration.
function readerVault(root, recipient) {
  const master = Buffer.from(root, 'hex');
  let derived;
  try {
    derived = Buffer.from(hkdfSync('sha256', master, Buffer.from(recipient, 'hex'), readerDomain, 32));
    return derived.toString('hex');
  } finally {
    master.fill(0);
    derived?.fill(0);
  }
}

function registration(env, reader) {
  const id = setting(env, 'PAPERGRAM_API_ID');
  const hash = setting(env, 'PAPERGRAM_API_HASH');
  const vault = setting(env, 'PAPERGRAM_VAULT_KEY');
  const issues = [];
  if (!/^[1-9][0-9]{0,9}$/.test(id) || Number(id) > 0x7fffffff)
    issues.push('PAPERGRAM_API_ID must be a positive decimal Telegram app ID.');
  if (!/^[0-9a-f]{32}$/i.test(hash))
    issues.push('PAPERGRAM_API_HASH must be 32 hexadecimal characters.');
  if ((reader || env.PAPERGRAM_VAULT_KEY) && (!/^[0-9a-f]{64}$/i.test(vault) || /^0+$/.test(vault)))
    issues.push('PAPERGRAM_VAULT_KEY must be 64 random hexadecimal characters.');
  if (issues.length) throw new ConfigurationError(issues.join(' '));
  return Buffer.from([
    'PAPERGRAM_API_ID=' + id,
    'PAPERGRAM_API_HASH=' + hash.toLowerCase(),
    'PAPERGRAM_VAULT_KEY=' + (reader ? readerVault(vault, reader) : vault.toLowerCase()),
    '',
  ].join('\n'), 'ascii');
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

let plaintext, readerPlaintext;
let stage = 'Check the output argument.';
try {
  const [output, readerOutput] = process.argv.slice(2);
  const studio = process.env.PAPERGRAM_STUDIO_PUBLIC_KEY;
  const reader = process.env.PAPERGRAM_READER_PUBLIC_KEY;
  if (!output || process.argv.length > 4 || (reader && (!readerOutput || output === readerOutput)))
    throw new Error('Expected separate output filenames');
  if (reader && (!/^[0-9a-f]{62}[0-7][0-9a-f]$/.test(reader) || reader === studio))
    throw new ConfigurationError('PAPERGRAM_READER_PUBLIC_KEY must be a distinct X25519 public key.');
  stage = 'Check the publisher settings.';
  plaintext = registration(process.env);
  stage = 'Check PAPERGRAM_STUDIO_PUBLIC_KEY and the X25519 runtime.';
  const envelope = seal(studio, plaintext);
  let readerEnvelope;
  if (reader) {
    stage = 'Check PAPERGRAM_READER_PUBLIC_KEY and the X25519 runtime.';
    readerPlaintext = registration(process.env, reader);
    readerEnvelope = seal(reader, readerPlaintext);
  }
  stage = 'Cannot create a new output file. Check runner permissions and filename conflicts.';
  const options = { flag: 'wx', mode: 0o600 };
  writeFileSync(output, envelope, options);
  if (readerEnvelope) {
    try {
      writeFileSync(readerOutput, readerEnvelope, options);
    } catch (error) {
      rmSync(output);
      throw error;
    }
  }
} catch (error) {
  // Only developer-authored messages are safe to emit in a public job.
  console.error('Could not seal Papergram configuration.', error instanceof ConfigurationError ? error.message : stage);
  process.exitCode = 1;
} finally {
  plaintext?.fill(0);
  readerPlaintext?.fill(0);
}
