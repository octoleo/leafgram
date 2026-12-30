// Seal one private preview's publisher registration for its X25519 public key.
// Run in a protected environment. Only the envelope is suitable for transfer.
import {
  createCipheriv, createPublicKey, diffieHellman, generateKeyPairSync, hkdfSync, randomBytes,
} from 'node:crypto';
import { writeFileSync } from 'node:fs';

const context = Buffer.from('LeafGram Studio v1', 'ascii');

function registration(env) {
  const { LEAFGRAM_API_ID: id, LEAFGRAM_API_HASH: hash, LEAFGRAM_VAULT_KEY: vault = '' } = env;
  if (!/^[1-9][0-9]{0,9}$/.test(id) || Number(id) > 0x7fffffff ||
      !/^[0-9a-f]{32}$/i.test(hash) ||
      (vault !== '' && (!/^[0-9a-f]{64}$/i.test(vault) || /^0+$/.test(vault)))) {
    throw new Error('Invalid registration');
  }
  return Buffer.from([
    'LEAFGRAM_API_ID=' + id,
    'LEAFGRAM_API_HASH=' + hash.toLowerCase(),
    'LEAFGRAM_VAULT_KEY=' + vault.toLowerCase(),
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

let plaintext;
try {
  if (process.argv.length !== 3) throw new Error('Expected a new output filename');
  plaintext = registration(process.env);
  const envelope = seal(process.env.LEAFGRAM_STUDIO_PUBLIC_KEY, plaintext);
  writeFileSync(process.argv[2], envelope, { flag: 'wx', mode: 0o600 });
} catch {
  // A dependency error may include user input, so never print its details.
  console.error('Could not seal LeafGram configuration. Check the recipient, settings and output path.');
  process.exitCode = 1;
} finally {
  plaintext?.fill(0);
}
