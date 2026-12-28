#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUNNER_TEMP="${RUNNER_TEMP:-/home/runner/work/_temp}"
PLAYWRIGHT_RUNTIME="${HOME}/.local/share/omgithub-playwright"
if [[ -z "${DISPLAY:-}" && -r "$PLAYWRIGHT_RUNTIME/display" ]]; then
  DISPLAY=":$(<"$PLAYWRIGHT_RUNTIME/display")"
  export DISPLAY
fi
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to an output directory outside the source tree}"

run() { /usr/bin/time -p "$@"; }
run mkdir -p "$CAPTURE_DIR"

# Use the worker's configured browser/runtime and leave the application server untouched.
run node --input-type=module <<'JS'
import { createRequire } from 'node:module'
import { join } from 'node:path'
import { mkdirSync } from 'node:fs'

const output = process.env.CAPTURE_DIR
const url = process.env.CAPTURE_URL
const runtime = join(process.env.HOME, '.local/share/omgithub-playwright')
const require = createRequire(join(runtime, 'package.json'))
const { chromium } = require('playwright')
const config = require(join(runtime, 'linux.json'))
const infra = error => Object.assign(error instanceof Error ? error : new Error(String(error)), { exitCode: 75 })
let browser
let exitCode = 0
try {
  mkdirSync(output, { recursive: true })
  browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 }).catch(error => { throw infra(error) })
  for (const [name, width, height] of [['desktop', 1440, 900], ['mobile', 390, 844]]) {
    const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 }).catch(error => { throw infra(error) })
    page.setDefaultTimeout(15000)
    const pageErrors = []
    page.on('pageerror', error => pageErrors.push(error.message))
    let response
    try {
      response = await page.goto(url, { waitUntil: 'load', timeout: 45000 })
    } catch (error) {
      await page.close().catch(() => {})
      throw infra(error)
    }
    if (!response || !response.ok()) {
      const status = response?.status()
      await page.close().catch(() => {})
      const temporary = !status || [408, 429, 500, 502, 503, 504].includes(status)
      throw Object.assign(new Error(`Preview returned HTTP ${status ?? 'no response'}: ${url}`), { exitCode: temporary ? 75 : 1 })
    }
    try {
      await page.locator('.app').waitFor({ state: 'visible', timeout: 15000 })
      await page.locator('.story h3').waitFor({ state: 'visible' })
      await page.locator('.choice').first().waitFor({ state: 'visible' })
    } catch (error) {
      await page.close().catch(() => {})
      throw new Error(`Rendering defect at ${url}: expected visible game interface and choices (${error.message})`)
    }
    await page.waitForTimeout(300)
    if (pageErrors.length) {
      await page.close().catch(() => {})
      throw new Error(`JavaScript rendering error at ${url}: ${pageErrors.join('; ')}`)
    }
    try {
      await page.screenshot({ path: join(output, `final-${name}.png`), fullPage: false, timeout: 30000 })
    } catch (error) {
      await page.close().catch(() => {})
      throw infra(error)
    }
    await page.close()
    console.log(`Saved ${name} screenshot: ${join(output, `final-${name}.png`)}`)
  }
} catch (error) {
  console.error(error)
  exitCode = error.exitCode || 1
} finally {
  await browser?.close().catch(error => { console.error(error); exitCode ||= 75 })
}
process.exitCode = exitCode
JS
