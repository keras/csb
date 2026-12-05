#!/bin/bash
# Needs network access. Installs a throwaway Node and Playwright, downloads
# every browser with plain `install` (no --with-deps, so the image's own
# dependencies are what's being tested) and launches each one headless.
set -euo pipefail

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"

case "$(uname -m)" in
    x86_64) arch=x64 ;;
    aarch64) arch=arm64 ;;
    *) echo "unsupported architecture $(uname -m)" >&2; exit 1 ;;
esac

base=https://nodejs.org/dist/latest-v24.x
tarball=$(curl -fsSL "$base/SHASUMS256.txt" | awk -v s="-linux-${arch}.tar.xz" \
    'index($2, "node-v") == 1 && substr($2, length($2) - length(s) + 1) == s { print $2; exit }')
curl -fsSL "$base/$tarball" | tar -xJ --strip-components=1 -C "$work" --one-top-level=node
export PATH="$work/node/bin:$PATH"

# Keep this test's browsers out of the sandbox's persistent cache.
export PLAYWRIGHT_BROWSERS_PATH="$work/browsers"

npm init -y >/dev/null
npm install playwright >/dev/null
npx playwright install chromium firefox webkit

cat > check.js <<'EOF'
const { chromium, firefox, webkit } = require('playwright');
(async () => {
  for (const type of [chromium, firefox, webkit]) {
    const browser = await type.launch();
    const page = await browser.newPage();
    await page.setContent('<p id="x">ok</p>');
    const text = await page.textContent('#x');
    await browser.close();
    if (text !== 'ok') throw new Error(`${type.name()}: got ${text}`);
    console.log(`${type.name()}: ok`);
  }
})().catch((e) => { console.error(e); process.exit(1); });
EOF
node check.js
