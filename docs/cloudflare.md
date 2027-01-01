# Deploy Papergram phone sign-in

Papergram owns the phone page, encrypted pairing protocol, Cloudflare Worker and release workflow. LuaGram remains the Telegram library. Configure **octoleo/papergram** once. A build without either URL keeps reader-only sign-in.

## 1. Prepare Cloudflare

1. In **Workers & Pages**, select the target account. Copy the [account ID](https://developers.cloudflare.com/fundamentals/account/find-account-and-zone-ids/) and check its [workers.dev subdomain](https://developers.cloudflare.com/workers/configuration/routing/workers-dev/).
2. Create a **Worker** named **papergram-pair** using the basic Hello World template. Keep its public HTTPS endpoint enabled. Skip the Cloudflare Git integration. GitHub Actions will replace this initial script. If this Worker name is already taken in your account, confirm it belongs to Papergram first.
3. Under **Account API Tokens**, [create an account token](https://developers.cloudflare.com/fundamentals/api/get-started/account-owned-tokens/) for **Specified Workers**. Choose **papergram-pair** and **Editor**. Copy the token directly to the GitHub environment secret below. Set an expiry and schedule rotation.

Creating the blank Worker lets CI use [per-Worker permissions](https://developers.cloudflare.com/workers/authorization/workers/) from the start. To have CI create it instead, use a short-lived **Workers product Admin** token scoped to that account for the first run. Replace it with a per-Worker **Editor** token as soon as the Worker exists and revoke the bootstrap token. The workflow manages no DNS, routes, account billing or other Workers.

The Free plan supports the [SQLite-backed Durable Object](https://developers.cloudflare.com/durable-objects/platform/pricing/) in the [Wrangler configuration](../phone/relay/wrangler.jsonc). The first deployment creates the class and binding. There is no database, KV namespace or signing secret to provision. Check that the two [rate limit namespace IDs](https://developers.cloudflare.com/workers/runtime-apis/bindings/rate-limit/) in that file are unused by your other Workers. If needed, assign two unique numeric IDs before deployment.

## 2. Configure GitHub

In [repository environments](https://github.com/octoleo/papergram/settings/environments), create **papergram-cloudflare**. Restrict deployments to the **main** branch. Add a required reviewer if releases should wait for approval. Add the token under **Environment secrets**. In [Actions variables](https://github.com/octoleo/papergram/settings/variables/actions), set the two public repository variables.

| Location | Name | Value |
| --- | --- | --- |
| Environment secret in `papergram-cloudflare` | `CLOUDFLARE_API_TOKEN` | Scoped Cloudflare token |
| Repository variable | `CLOUDFLARE_ACCOUNT_ID` | The 32 hexadecimal characters of your account ID |
| Repository variable | `PAPERGRAM_PHONE_URL` | The exact public Worker origin, for example `https://papergram-pair.octoleo.workers.dev` if the account subdomain is `octoleo` |

Leave `PAPERGRAM_RELAY_URL` unset for a single deployment. Origins must use lowercase HTTPS, a DNS hostname and at most 120 characters. Omit ports, paths, query parameters and fragments. The helper URL appears in a QR code, so verify the spelling and ownership carefully.

Keep the existing `papergram-studio` environment and its Telegram registration and delivery settings unchanged. The Cloudflare job never receives those secrets. The token is used only by Wrangler during the deployment step. Do not place Telegram credentials in Cloudflare or in the phone bundle.

## 3. Deploy and deliver the reader build

1. Once the change is on `main`, open [Test and package Papergram](https://github.com/octoleo/papergram/actions/workflows/reader.yml). Select **Run workflow**, choose **main**, then run it. Changing a GitHub variable or secret alone does not trigger a build.
2. Wait for reader tests, phone and relay tests, cross-language checks, a local Worker smoke test and a Wrangler dry run. Pull requests stop after these checks. They never use the deployment environments.
3. **Deploy Papergram pairing** checks the rebuilt assets against the tested digest and publishes the assets, relay and Durable Object migrations. It checks the configured relay’s `/health` response and compares the public entry page, JavaScript, CSS and WebAssembly with the build. A real Telegram scan on a physical device is a separate acceptance test.
4. Use the resulting **papergram-distribution** artifact in the [existing Studio delivery process](development.md). It expires after one day. The package includes the public origins in `phone_config.lua`. Rebuild and distribute again after changing either origin. Existing readers retain the addresses in their installed build.
5. On both X4 Classic and X4 Pro, choose **Sign in → Sign in with phone**. Use a dedicated test account. Verify the phone origin, pairing confirmation, Telegram approval, 2FA, restart, revocation and standalone fallback before submitting to the store. Never attach pairing QRs, login codes, WebSocket payloads or Telegram sessions to issue reports.

Later pushes to `main` that change `phone/`, `tools/phone-config.mjs` or the workflow automatically update Cloudflare after testing. Reader-only updates reuse the deployment. A manual run on current `main` always republishes when configured. Deployment failures block the matching distribution job.

## Hosting and trust

The relay receives encrypted application messages and connection metadata. Your phone executes the helper code and must trust its publisher. A party that can replace that code could access sensitive data before encryption. Protect repository write access, branch reviews, the deployment environment and the Cloudflare account accordingly.

For production, Cloudflare recommends a [custom domain](https://developers.cloudflare.com/workers/configuration/routing/custom-domains/). Attach it to the Worker in Cloudflare before entering the origin in GitHub. The workflow leaves custom domain management to the account owner. Serve the page and WebSocket route without browser challenges, Access redirects, injected analytics, HTML rewriting or proxy caching. Test the actual readers. Cloudflare enforces a browser integrity check on `workers.dev` that may affect embedded clients.

To isolate the helper publisher, set `PAPERGRAM_PHONE_URL` to an independently managed static origin and set repository variable `PAPERGRAM_RELAY_URL` to the Worker origin. On the independent host’s trusted build system, set those two variables to the same values, check out the audited revision and run `npm ci --ignore-scripts` and `npm run build` inside `phone/` with Node 24. Publish `phone/dist/` at the static site root and apply its `_headers` rules on the host. Do this before running the workflow. The Worker accepts only the configured browser origin. Independent hosting separates deploy privileges. It cannot guarantee that the static publisher serves honest code.

## Free plan and abuse controls

Check [Workers limits](https://developers.cloudflare.com/workers/platform/limits/) and [Durable Object pricing](https://developers.cloudflare.com/durable-objects/platform/pricing/) before rollout. At review, Free includes 100,000 Worker requests, 100,000 Durable Object requests and 13,000 GB-seconds of object duration per day. Count every WebSocket connection and reconnection, plus object messages and expiry alarms. Incoming messages have a 20:1 billing adjustment. Metrics show the actual number of messages. Other applications on the same account also consume allowances, including SQLite row quotas.

Rooms expire after 180 seconds. If 500 rooms each stayed active throughout that period, duration alone would use 500 × 180 × 0.128 = 11,520 GB-seconds. WebSocket hibernation reduces inactive time. Monitor actual daily usage before scaling.

At each Cloudflare location, the default limits are 24 upgrade attempts per source IP and 300 total per minute. These [approximate limits](https://developers.cloudflare.com/workers/runtime-apis/bindings/rate-limit/) protect room creation. Rejected requests can still consume Worker quota. Devices behind a shared public IP compete for the same allowance. Review aggregate 429 rates before changing the limits in `phone/relay/wrangler.jsonc`.

## Operations and rollback

- **Deployment skipped** — Check the repository variable `PAPERGRAM_PHONE_URL`, the selected branch and the workflow summary. Only the original repository deploys from `main`.
- **Authentication or authorization errors** — Verify the account ID, Worker name, token expiry, selected Worker scope and GitHub environment. A token with Editor permissions cannot create a missing Worker.
- **Health check failure** — Verify TLS, the public URLs, the Worker’s `/health` response (`ok` true, `protocol` 1), and an unmodified helper page at the root. An expired approval or an older commit needs a fresh run on current `main`.
- **Connection failures** — Check WebSocket access, exact browser origin, rate limits, daily request quotas and Durable Object duration. Rate limiting is local to Cloudflare locations. Monitor aggregate counts and avoid payload logging. If the relay is unavailable, use **Use reader only**. Saved accounts connect directly to Telegram.
- **Recovery** — A failed check after deployment may leave the new version serving traffic. Revert the faulty change on `main` through review and run the workflow. Retain applied migration history and use a forward fix for incompatible schema changes. For a suspected compromise, disable public access, rotate the token, audit the served files and notify affected users to review Telegram **Settings → Devices**. Removing both URL variables and rebuilding disables phone sign-in in new packages only.
