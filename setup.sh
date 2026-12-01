#!/data/data/com.termux/files/usr/bin/bash
# LearnHarness on Termux (32-bit ARM) — one-shot setup.
#
# Why this exists: the device is armeabi-v7a userspace, but the kernel runs
# aarch64. Next.js needs a modern Node and native SWC/lightningcss/oxide
# binaries that have no armv7 build. The working recipe is an arm64 musl Node
# launched through an extracted Alpine loader, with seccomp-patched syscalls
# and native arm64 bindings dropped into node_modules.
#
# Idempotent: safe to re-run. Every step reports what it did.
set -euo pipefail

LH=${LH:-$HOME/learnharness}
MUSL=${MUSL:-$HOME/.opencode/musl}
N64=${N64:-$HOME/.local/share/n64}
HERE=$(cd "$(dirname "$0")" && pwd)

say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
ok()  { printf '   ok  %s\n' "$*"; }
warn() { printf '   !!  %s\n' "$*" >&2; }

say "0. environment"
uname -m; getprop ro.product.cpu.abilist 2>/dev/null || true
[ -d "$LH" ] || { warn "LearnHarness source not found at $LH (set LH=/path)"; exit 1; }
ok "source: $LH"

say "1. aarch64 musl loader + Node runtime"
if [ -x "$N64/node64" ] && [ -x "$MUSL/lib/ld-musl-aarch64.so.1" ]; then
	ok "already installed: $N64/node64"
else
	warn "missing $N64/node64 — run scripts/install-node64.sh first"
	warn "(it downloads node-v22 arm64-musl, applies the seccomp patches and"
	warn " sets the interpreter to $MUSL/lib/ld-musl-aarch64.so.1)"
	exit 1
fi
"$N64/node64" -e 'console.log("   node", process.version, process.arch)' 2>/dev/null || {
	warn "node64 does not run; check the loader in $MUSL/lib"; exit 1; }

say "2. DNS for musl"
# musl has no /etc/resolv.conf on Android. The patched loader reads
# /sdcard/r.conf; write it if absent (harmless to overwrite).
if [ ! -f /sdcard/r.conf ]; then
	printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > /sdcard/r.conf 2>/dev/null \
		&& ok "/sdcard/r.conf written" || warn "could not write /sdcard/r.conf"
else
	ok "/sdcard/r.conf present"
fi

say "3. project dependencies"
cd "$LH"
if [ -d node_modules ]; then ok "node_modules present"; else
	warn "node_modules missing — run: npm install --ignore-scripts"; exit 1
fi

say "4. native arm64 bindings"
# These ship as optional deps of Next/Tailwind but npm skips them on armv7.
install_pkg() { # name version dest
	local name=$1 ver=$2 dest=$3
	if [ -d "$dest" ]; then ok "$name"; return; fi
	local tmp; tmp=$(mktemp -d)
	(cd "$tmp" && npm pack "$name@$ver" --silent >/dev/null 2>&1 || true)
	local tgz; tgz=$(ls "$tmp"/*.tgz 2>/dev/null | head -1)
	[ -n "$tgz" ] || { warn "$name: download failed (skipped)"; rm -rf "$tmp"; return; }
	mkdir -p "$(dirname "$dest")"
	tar -xzf "$tgz" -C "$tmp"
	rm -rf "$dest"; mv "$tmp/package" "$dest"
	rm -rf "$tmp"; ok "$name -> ${dest#$LH/}"
}
install_pkg @next/swc-linux-arm64-musl 16.4.6    node_modules/@next/swc-linux-arm64-musl
install_pkg lightningcss-linux-arm64-musl 1.32.0 node_modules/lightningcss-linux-arm64-musl
install_pkg @tailwindcss/oxide-linux-arm64-musl 4.3.3 node_modules/@tailwindcss/oxide-linux-arm64-musl

say "5. repo patches (shims + server modules)"
# A patched file that differs from the repo copy is reported, never silently
# overwritten — these carry the provider/OAuth work.
for f in shims/node-crypto.ts; do
	[ -f "$f" ] || { mkdir -p "$(dirname "$f")"; cp "$HERE/$f" "$f"; ok "added $f"; }
done
for f in src/server/pi-providers.ts src/server/free-model.mjs src/server/nous-token.ts src/server/oauth-connections.ts; do
	if [ -f "$f" ]; then ok "present $f"; else
		cp "$HERE/server-overrides/$(basename "$f")" "$f" 2>/dev/null && ok "restored $f" || warn "missing $f"
	fi
done
[ -d app/api/oauth ] || { mkdir -p app/api/oauth/\[provider\]; cp "$HERE/server-overrides/api/oauth/provider-route.ts" "app/api/oauth/[provider]/route.ts"; ok "added /api/oauth route"; }

say "6. provider catalogs"
node scripts/gen-pi-providers.mjs 2>&1 | sed 's/^/   /' || warn "catalog generation failed (needs ~/.pi/agent/{auth,models}.json)"
[ -f pi-providers.default.json ] && ok "pi-providers.default.json ready"

say "7. build + standalone patch"
cat <<'EOF'
   Build with the native arm64 Node (type-check skipped: RAM):
     NODE_OPTIONS="--max-old-space-size=2048" \
       node64 node_modules/next/dist/bin/next build --webpack
   Then patch the traced output:
     sh scripts/patch-standalone.sh
   And run it:
     cd .next/standalone && PORT=3777 HOSTNAME=127.0.0.1 \
       LH_DATA_DIR=$HOME/learnharness/data node server.js
EOF

say "done"
