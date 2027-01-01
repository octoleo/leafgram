// Only public origins belong in the package. The strict ASCII alphabet also
// keeps these values safe in generated Lua and single-line GitHub outputs.
function origin(name, raw) {
  const value = raw.replace(/\/$/, '');
  if (value.length <= 120 && /^https:\/\/(?:[a-z\d](?:[a-z\d-]{0,61}[a-z\d])?\.)+[a-z]{2,63}$/.test(value)) {
    return value;
  }
  throw new Error(name + ' must be a lowercase HTTPS origin of at most 120 characters.');
}

function configuration({PAPERGRAM_PHONE_URL: phone, PAPERGRAM_RELAY_URL: relay}) {
  if (!phone && !relay) return {};
  if (!phone) throw new Error('PAPERGRAM_RELAY_URL requires PAPERGRAM_PHONE_URL.');
  const url = origin('PAPERGRAM_PHONE_URL', phone);
  return {url, relay: relay ? origin('PAPERGRAM_RELAY_URL', relay) : url};
}

try {
  const {url, relay} = configuration(process.env);
  if (process.argv.length === 2) {
    console.log(url ? `return {url = "${url}", relay = "${relay}"}` : 'return {}');
  } else if (process.argv.length === 3 && process.argv[2] === '--github-output') {
    if (url) console.log(`url=${url}\nrelay=${relay}`);
  } else {
    throw new Error('Expected no arguments or --github-output.');
  }
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
