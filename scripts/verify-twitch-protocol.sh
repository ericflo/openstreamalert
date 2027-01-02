#!/bin/sh
# Shared by the two Linux CI runners. The slim Node image has no curl.
set -eu
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
node --input-type=module - "$work/cli.tar.gz" <<'EOF'
import { createHash } from 'node:crypto'
import { writeFile } from 'node:fs/promises'

const response = await fetch('https://github.com/twitchdev/twitch-cli/releases/download/v1.1.24/twitch-cli_1.1.24_Linux_x86_64.tar.gz', {
  signal: AbortSignal.timeout(90000)
})
if (!response.ok || new URL(response.url).protocol !== 'https:') throw new Error('Twitch CLI download failed')
const data = new Uint8Array(await response.arrayBuffer())
if (createHash('sha256').update(data).digest('hex') !== '9cae4e9cd52e66fb4dda6b633b3276a4450a28a83dea7a4651a42a67372eed8f') {
  throw new Error('Unexpected Twitch CLI digest')
}
await writeFile(process.argv[2], data, { flag: 'wx' })
EOF
tar -xzf "$work/cli.tar.gz" --strip-components=1 -C "$work"
TWITCH_CLI_BIN="$work/twitch" npm run test:twitch-cli
