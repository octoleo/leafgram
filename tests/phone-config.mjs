import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {test} from 'node:test';

const phone = 'https://papergram-pair.example.workers.dev';
const relay = 'https://relay.example.org';

function run(url, target, ...args) {
  return spawnSync(process.execPath, ['tools/phone-config.mjs', ...args], {
    encoding: 'utf8',
    env: {PAPERGRAM_PHONE_URL: url, PAPERGRAM_RELAY_URL: target, PAPERGRAM_API_HASH: 'never-ship'},
  });
}

test('disabled builds have no helper and no delivery target', () => {
  assert.equal(run().stdout, 'return {}\n');
  assert.equal(run('', '', '--github-output').stdout, '');
  assert.equal(run('', relay).status, 1);
});

test('only the two public origins reach Lua and deployment', () => {
  assert.equal(run(phone, '').stdout, `return {url = "${phone}", relay = "${phone}"}\n`);
  assert.equal(run(phone + '/', relay).stdout, `return {url = "${phone}", relay = "${relay}"}\n`);
  assert.equal(run(phone, relay + '/', '--github-output').stdout, `url=${phone}\nrelay=${relay}\n`);
  assert.equal(run(phone, '', '--github-output').stdout, `url=${phone}\nrelay=${phone}\n`);
});

test('invalid origins cannot inject code, replace outputs or accidentally leak secrets', () => {
  for (const value of [
    'http://example.org', 'https://localhost', 'https://127.0.0.1', 'https://user:pass@example.org',
    'https://-foo.example.org', 'https://foo-.example.org', 'https://bad..example',
    'https://' + 'a'.repeat(64) + '.example', 'https://' + 'abc.'.repeat(30) + 'example',
    phone + '/path', phone + '//', phone + ':443', phone + '?token=secret', phone + '#frag',
    phone + '\nrelay=' + relay, phone + '";error("unsafe")', ' ' + phone,
  ]) {
    for (const result of [run(value), run(phone, value, '--github-output')]) {
      assert.equal(result.status, 1);
      assert.equal(result.stdout, '');
      assert.ok(!result.stderr.includes(value));
    }
  }
});
