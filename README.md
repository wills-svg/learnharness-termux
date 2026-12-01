# LearnHarness — run it on this device (Termux, 32-bit ARM)

Everything needed to run the LearnHarness server locally, plus the provider
work (Nous free tier, free-pi OAuth, OpenCode Zen bridge) and the phone
touch/scroll fixes.

This repo holds the **patches and glue**; the LearnHarness source itself is a
separate checkout. `setup.sh` applies the glue to it.

```
scripts/     setup + build helpers (standalone patcher, plugin-loader repair)
server-overrides/  server modules this device needed (providers, OAuth)
providers/   generated catalogs + the free-only lists
shims/       browser shims Next needs under webpack
docs/        what broke and why
```

## Why this is not a normal `npm run dev`

| Constraint | Consequence |
|---|---|
| `armeabi-v7a` userspace, 64-bit kernel | Node must be **arm64-musl**, started through an extracted Alpine loader with seccomp-patched syscalls — see `docs/node64.md` |
| ~1.3–1.8 GB free RAM | `next build` runs with `--webpack`, `workerThreads`, type-check skipped |
| Native SWC / lightningcss / oxide have no armv7 build | arm64 copies are unpacked straight into `node_modules` |
| `/storage/emulated/0` (FUSE) rejects symlinks | the project must live under `$HOME` |
| musl has no `/etc/resolv.conf` here | the patched loader reads `/sdcard/r.conf` |

## Quick start

```sh
git clone <this repo> ~/lh-repo
# 1. LearnHarness source at ~/learnharness (or: LH=/path)
node64 --version || echo "install node64 first (docs/node64.md)"
# 2. apply the glue
bash ~/lh-repo/setup.sh
# 3. build + patch
cd ~/learnharness
NODE_OPTIONS="--max-old-space-size=2048" node64 node_modules/next/dist/bin/next build --webpack
sh scripts/patch-standalone.sh
# 4. run
cd .next/standalone
PORT=3777 HOSTNAME=127.0.0.1 LH_DATA_DIR=$HOME/learnharness/data node server.js
```

`LH_ROOT` points at read-only assets, `LH_DATA_DIR` at mutable records and
`LH_AUTH_FILE` at credentials — so a rebuild never erases saved keys.

## Providers

| id | endpoint | credential |
|---|---|---|
| `free-pi`, `free-pi-2` | `https://api.freepi.ai/v1` | **OAuth** (browser connect + confirm code) or pasted JWT |
| `nous` | `https://inference-api.nousresearch.com/v1` | **OAuth** (device code); access token refreshes automatically |
| `tokenmax` | `https://api.tknmax.com/v1` | API key |
| `fasfas` | `https://ai.coffeevps.com/v1` | API key (plain OpenAI lane only) |
| `numes` | `https://api.numes.ai/api/v1` | API key, **free models only** |
| `zen` | `http://127.0.0.1:8897/v1` | local bridge (see below) |

`nous` and `numes` are **free-only**: a model qualifies only if its id ends in
`:free` **and** every price field is exactly zero. Fail-closed — no price data
means no model, so a paid model can never be waived in.

Generate/refresh the catalogs: `node scripts/gen-pi-providers.mjs`.

## OpenCode Zen — the honest limitation

`zen` points at the local bridge on `127.0.0.1:8897`. It **cannot** be a
self-contained provider. Measured, same bridge code and same proxy lanes:

- bridge under **Bun** → HTTP 200
- same bridge under **Node** → HTTP 429 `FreeUsageLimitError`

Zen's free tier gates on Bun's TLS fingerprint. So the bridge (Bun + the WARP
egress lanes) has to be running for `zen` to work. Everything else in the
provider list is a plain HTTPS endpoint and needs nothing local.

## Phone UI

`docs/phone-ui.md` covers the injected `mobile.css` / `mobile.js` and the two
fixes that matter:

- **menus**: `computeMenuPlacement` clamps horizontally, so a fixed-width menu
  can no longer hang off a 392px screen
- **scroll**: the dock reserves a transcript floor below 760px (a quiz used to
  leave 5px of conversation), and scrollers get `touch-action: pan-y` +
  momentum

## OAuth

`/api/oauth/:provider` (`nous`, `free-pi`, `free-pi-2`):

- `GET` → status; `POST {action:"start"|"logout"}`.
- Starting returns the verification URL + confirm code; the UI opens it in the
  system browser and polls until the token lands.
- Tokens are written to `auth.json` (the same store the keys page uses) and
  mirrored into the env, so providers pick them up without a restart.
- Nous access tokens last ~1h; the refresh token renews them transparently
  (`src/server/nous-token.ts`).

## Security

No credentials in this repo. `providers/pi-providers.default.json` is
credential-free by construction (`authRef` env/file pointers only) — the
generator strips them and the build must keep it that way.
