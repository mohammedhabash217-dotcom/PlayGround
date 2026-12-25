#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to an output directory outside the project}"

/usr/bin/time -p mkdir -p "$CAPTURE_DIR"
/usr/bin/time -p node --input-type=module <<'NODE'
import { createRequire } from 'node:module'
import { readFileSync, mkdirSync } from 'node:fs'
import { join, resolve } from 'node:path'

const url = process.env.CAPTURE_URL
const output = resolve(process.env.CAPTURE_DIR)
const runtime = join(process.env.HOME, '.local/share/omgithub-playwright')
const require = createRequire(join(runtime, 'package.json'))
const { chromium } = require('playwright')
const config = JSON.parse(readFileSync(join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json'), 'utf8'))
if (process.platform === 'linux') process.env.DISPLAY ||= ':' + readFileSync(join(runtime, 'display'), 'utf8').trim()
mkdirSync(output, { recursive: true })

let browser
let exitCode = 0
const infrastructureFailure = error => {
  const message = String(error?.message || error)
  return error?.name === 'TimeoutError' || /browser.*(closed|disconnected|launch)|target.*closed|navigation.*(failed|timeout)|net::ERR_|socket hang up|ECONNRESET|ENOTFOUND|EAI_AGAIN|ERR_CONNECTION|ERR_TUNNEL/i.test(message)
}
try {
  browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 }).catch(error => {
    throw Object.assign(error, { temporary: true })
  })
  for (const [name, width, height] of [['desktop', 1280, 800], ['mobile', 390, 844]]) {
    const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 })
    page.setDefaultTimeout(30000)
    const pageErrors = []
    const httpErrors = []
    page.on('pageerror', error => pageErrors.push(error.message))
    page.on('response', response => {
      if (response.status() >= 400 && new URL(response.url()).origin === new URL(url).origin) {
        httpErrors.push(`${response.status()} ${response.url()}`)
      }
    })
    const response = await page.goto(url, { waitUntil: 'load', timeout: 45000 }).catch(error => {
      throw Object.assign(error, { temporary: true })
    })
    if (!response?.ok()) {
      const status = response?.status()
      throw Object.assign(new Error(`Preview navigation returned HTTP ${status ?? 'no response'} for ${url}`), {
        temporary: !status || [408, 425, 429, 500, 502, 503, 504].includes(status)
      })
    }
    await page.locator('body').waitFor({ state: 'visible' })
    await page.evaluate(async () => {
      if (document.fonts?.ready) await document.fonts.ready
      await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))
    })
    const rendered = await page.evaluate(() => {
      const body = document.body
      if (!body || body.getBoundingClientRect().width === 0 || body.getBoundingClientRect().height === 0) return false
      const text = (body.innerText || '').trim()
      const visual = [...body.querySelectorAll('canvas,svg,img,video,[role="img"]')].some(node => {
        const box = node.getBoundingClientRect()
        return box.width > 0 && box.height > 0
      })
      return text.length > 0 || visual
    })
    if (!rendered) throw new Error(`Rendering defect: ${name} view has no visible text or visual content.`)
    if (pageErrors.length || httpErrors.length) {
      throw new Error(`Rendering defect in ${name} view: ${[...pageErrors, ...httpErrors].join('; ')}`)
    }
    await page.waitForTimeout(700)
    await page.screenshot({ path: join(output, `final-${name}.png`), fullPage: false, timeout: 30000 }).catch(error => {
      if (infrastructureFailure(error) || !browser.isConnected()) throw Object.assign(error, { temporary: true })
      throw error
    })
    await page.close()
    console.log(`Saved ${name} screenshot: ${join(output, `final-${name}.png`)}`)
  }
} catch (error) {
  console.error(error)
  exitCode = error.temporary || infrastructureFailure(error) ? 75 : 1
} finally {
  if (browser) {
    await browser.close().catch(error => {
      console.error(`Browser cleanup failed: ${error.message}`)
      if (!exitCode) exitCode = 75
    })
  }
}
process.exitCode = exitCode
NODE
