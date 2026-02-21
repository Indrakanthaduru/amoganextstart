#!/bin/bash
set -e

# ─────────────────────────────────────────────────────────────────────────────
# scripts/setup-local-testing.sh
#
# One-time setup for local test infrastructure:
#   - Vitest  (unit tests) + MSW (PostgREST mocking)
#   - Playwright (E2E tests)
#
# Idempotent: safe to run multiple times.
# Usage: chmod +x scripts/setup-local-testing.sh && ./scripts/setup-local-testing.sh
# ─────────────────────────────────────────────────────────────────────────────

echo "🚀 Setting up local testing infrastructure..."
echo "══════════════════════════════════════════════"

# Guard: must run from project root
if [ ! -f "package.json" ]; then
  echo "❌  Error: package.json not found."
  echo "    Run this script from the project root."
  exit 1
fi

# ── Step 1: Directories ───────────────────────────────────────────────────────
echo ""
echo "📁 Step 1/5 · Creating directory structure..."
mkdir -p \
  tests \
  src/mocks \
  __tests__/lib/api \
  e2e/fixtures \
  e2e/test-results \
  scripts
echo "   ✅ Directories ready"

# ── Step 2: Install dependencies ─────────────────────────────────────────────
echo ""
echo "📦 Step 2/5 · Installing test dependencies..."

echo "   · Unit-test packages..."
pnpm add -D \
  vitest \
  @vitejs/plugin-react \
  @testing-library/react \
  @testing-library/user-event \
  @testing-library/dom \
  @testing-library/jest-dom \
  jsdom \
  vite-tsconfig-paths \
  msw \
  @mswjs/data \
  @vitest/coverage-v8 \
  @vitest/ui \
  eslint-plugin-testing-library

echo "   · E2E packages..."
pnpm add -D \
  @playwright/test \
  playwright

echo "   ✅ Dependencies installed"

# ── Step 3: Unit-test infrastructure ─────────────────────────────────────────
echo ""
echo "📝 Step 3/5 · Generating unit-test files..."

# 3.1 ── vitest.config.mts ────────────────────────────────────────────────────
echo "   · vitest.config.mts"
cat > vitest.config.mts << 'VITEST_CONFIG_EOF'
import { defineConfig } from 'vitest/config'
import react from '@vitejs/plugin-react'
import tsconfigPaths from 'vite-tsconfig-paths'

export default defineConfig({
  plugins: [react(), tsconfigPaths()],
  test: {
    environment: 'jsdom',
    setupFiles: ['./tests/setup.ts'],
    globalSetup: './tests/global-setup.ts',
    globals: true,
    coverage: {
      provider: 'v8',
      reporter: ['text', 'json', 'html'],
      thresholds: {
        statements: 80,
        branches: 75,
        functions: 85,
      },
      exclude: [
        '**/e2e/**',
        '**/.next/**',
        '**/node_modules/**',
        '**/tests/**',
        '**/src/mocks/**',
        '**/*.config.*',
      ],
    },
    reporters: process.env.CI ? ['junit', 'default'] : ['default'],
    outputFile: process.env.CI ? { junit: 'junit.xml' } : undefined,
    exclude: ['**/e2e/**', '**/.next/**', '**/node_modules/**'],
  },
})
VITEST_CONFIG_EOF

# 3.2 ── tests/setup.ts ───────────────────────────────────────────────────────
echo "   · tests/setup.ts"
cat > tests/setup.ts << 'TESTS_SETUP_EOF'
import '@testing-library/jest-dom'
import { cleanup } from '@testing-library/react'
import { afterEach, beforeAll, afterAll, vi } from 'vitest'
import { server } from '@/mocks/server'

// ── MSW server lifecycle ──────────────────────────────────────────────────────
beforeAll(() => server.listen({ onUnhandledRequest: 'warn' }))

afterEach(() => {
  cleanup()
  vi.resetAllMocks()
  server.resetHandlers()
})

afterAll(() => server.close())

// ── Mock: next-auth ───────────────────────────────────────────────────────────
vi.mock('next-auth', () => ({
  default: vi.fn(),
  getServerSession: vi.fn(() =>
    Promise.resolve({
      user: { id: 'test-user-id', email: 'test@morrai.com', name: 'Test User' },
      expires: new Date(Date.now() + 24 * 60 * 60 * 1000).toISOString(),
    })
  ),
}))

// ── Mock: @/auth (NextAuth v5 pattern) ────────────────────────────────────────
vi.mock('@/auth', () => ({
  auth: vi.fn(() =>
    Promise.resolve({
      user: { id: 'test-user-id', email: 'test@morrai.com', name: 'Test User' },
    })
  ),
  signIn: vi.fn(),
  signOut: vi.fn(),
}))

// ── Mock: next/navigation ─────────────────────────────────────────────────────
vi.mock('next/navigation', () => ({
  useRouter: () => ({
    push: vi.fn(),
    replace: vi.fn(),
    refresh: vi.fn(),
    back: vi.fn(),
    forward: vi.fn(),
    prefetch: vi.fn(),
  }),
  usePathname: () => '/',
  useSearchParams: () => new URLSearchParams(),
  redirect: vi.fn(),
  notFound: vi.fn(),
}))
TESTS_SETUP_EOF

# 3.3 ── tests/global-setup.ts ────────────────────────────────────────────────
echo "   · tests/global-setup.ts"
cat > tests/global-setup.ts << 'GLOBAL_SETUP_EOF'
/**
 * Vitest global setup — executes once before the entire test suite.
 * Provides PostgREST connection defaults so tests work without a real DB.
 */
export default async function globalSetup() {
  process.env.NEXT_PUBLIC_POSTGREST_URL ??= 'http://localhost:3001'
  process.env.POSTGREST_SERVICE_KEY ??= 'test-service-key'
  process.env.NEXTAUTH_SECRET ??= 'test-secret-for-vitest'
  process.env.NEXTAUTH_URL ??= 'http://localhost:3000'
}
GLOBAL_SETUP_EOF

# 3.4 ── src/mocks/handlers.ts ────────────────────────────────────────────────
echo "   · src/mocks/handlers.ts"
cat > src/mocks/handlers.ts << 'MSW_HANDLERS_EOF'
import { http, HttpResponse } from 'msw'

const POSTGREST_URL =
  process.env.NEXT_PUBLIC_POSTGREST_URL ?? 'http://localhost:3001'

// ── Helpers ───────────────────────────────────────────────────────────────────

function isValidJWT(request: Request): boolean {
  const auth = request.headers.get('Authorization') ?? ''
  if (!auth.startsWith('Bearer ')) return false
  const token = auth.slice(7)
  // In tests, any non-empty token passes except the explicit 'expired-token'
  return token.length > 0 && token !== 'expired-token'
}

function jwtExpiredResponse() {
  return HttpResponse.json(
    { code: 'PGRST116', message: 'JWT expired', details: null, hint: null },
    { status: 401 }
  )
}

// ── Handlers ──────────────────────────────────────────────────────────────────

export const handlers = [
  // GET /:table  — list resources with PostgREST-style pagination
  http.get(`${POSTGREST_URL}/:table`, ({ request, params }) => {
    if (!isValidJWT(request)) return jwtExpiredResponse()

    const url = new URL(request.url)
    const limit = Math.min(parseInt(url.searchParams.get('limit') ?? '10'), 100)
    const offset = parseInt(url.searchParams.get('offset') ?? '0')

    const rows = Array.from({ length: limit }, (_, i) => ({
      id: offset + i + 1,
      created_at: new Date().toISOString(),
      name: `${String(params.table)} item ${offset + i + 1}`,
    }))

    return HttpResponse.json(rows, {
      headers: {
        'Content-Type': 'application/json',
        'Content-Range': `${offset}-${offset + limit - 1}/100`,
      },
    })
  }),

  // POST /:table — create a resource
  http.post(`${POSTGREST_URL}/:table`, async ({ request }) => {
    if (!isValidJWT(request)) return jwtExpiredResponse()

    const body = (await request.json()) as Record<string, unknown>
    return HttpResponse.json(
      {
        ...body,
        id: Math.floor(Math.random() * 10_000) + 1,
        created_at: new Date().toISOString(),
      },
      { status: 201 }
    )
  }),

  // GET /nonexistent — explicit 404 error scenario
  http.get(`${POSTGREST_URL}/nonexistent`, () =>
    HttpResponse.json(
      {
        code: '42P01',
        message: 'relation "nonexistent" does not exist',
        details: null,
        hint: null,
      },
      { status: 404 }
    )
  ),
]
MSW_HANDLERS_EOF

# 3.5 ── src/mocks/server.ts ──────────────────────────────────────────────────
echo "   · src/mocks/server.ts"
cat > src/mocks/server.ts << 'MSW_SERVER_EOF'
import { setupServer } from 'msw/node'
import { handlers } from './handlers'

export const server = setupServer(...handlers)
MSW_SERVER_EOF

# 3.6 ── __tests__/lib/api/postgrest-client.test.ts ──────────────────────────
echo "   · __tests__/lib/api/postgrest-client.test.ts"
cat > __tests__/lib/api/postgrest-client.test.ts << 'UNIT_TEST_EOF'
/**
 * Sample PostgREST client tests.
 * Replace the raw fetch() calls with your actual @/lib/api/postgrest-client
 * imports once that module exists.
 */
import { describe, it, expect } from 'vitest'
import { server } from '@/mocks/server'
import { http, HttpResponse } from 'msw'

const BASE = process.env.NEXT_PUBLIC_POSTGREST_URL ?? 'http://localhost:3001'

// ── Helpers ───────────────────────────────────────────────────────────────────

const authedGet = (path: string, token = 'test-token') =>
  fetch(`${BASE}${path}`, {
    headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' },
  })

const authedPost = (path: string, body: unknown, token = 'test-token') =>
  fetch(`${BASE}${path}`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
      Accept: 'application/json',
    },
    body: JSON.stringify(body),
  })

// ── GET ───────────────────────────────────────────────────────────────────────

describe('PostgREST client – GET', () => {
  it('returns rows and Content-Range header with valid JWT', async () => {
    const res = await authedGet('/items')
    expect(res.status).toBe(200)
    const data = await res.json()
    expect(Array.isArray(data)).toBe(true)
    expect(res.headers.get('Content-Range')).toMatch(/^\d+-\d+\/\d+$/)
  })

  it('returns 401 PGRST116 for expired JWT', async () => {
    const res = await authedGet('/items', 'expired-token')
    expect(res.status).toBe(401)
    expect((await res.json()).code).toBe('PGRST116')
  })

  it('returns 401 when Authorization header is absent', async () => {
    const res = await fetch(`${BASE}/items`, {
      headers: { Accept: 'application/json' },
    })
    expect(res.status).toBe(401)
  })

  it('respects limit + offset query params', async () => {
    const res = await authedGet('/items?limit=3&offset=5')
    expect(res.status).toBe(200)
    const data = await res.json()
    expect(data).toHaveLength(3)
    expect(data[0].id).toBe(6) // offset(5) + 1
  })
})

// ── POST ──────────────────────────────────────────────────────────────────────

describe('PostgREST client – POST', () => {
  it('creates a resource and returns 201 with id', async () => {
    const res = await authedPost('/items', { name: 'New Item', value: 99 })
    expect(res.status).toBe(201)
    const created = await res.json()
    expect(created.name).toBe('New Item')
    expect(created.id).toBeTypeOf('number')
    expect(created.created_at).toBeDefined()
  })

  it('rejects POST without JWT', async () => {
    const res = await fetch(`${BASE}/items`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ name: 'Unauthorized' }),
    })
    expect(res.status).toBe(401)
  })
})

// ── Error scenarios ───────────────────────────────────────────────────────────

describe('PostgREST client – errors', () => {
  it('handles 500 via one-time MSW override', async () => {
    server.use(
      http.get(`${BASE}/items`, () =>
        HttpResponse.json(
          { code: 'PGRST000', message: 'Internal server error' },
          { status: 500 }
        )
      )
    )
    const res = await authedGet('/items')
    expect(res.status).toBe(500)
    expect((await res.json()).code).toBe('PGRST000')
  })

  it('returns 404 for nonexistent table', async () => {
    const res = await authedGet('/nonexistent')
    expect(res.status).toBe(404)
    expect((await res.json()).code).toBe('42P01')
  })
})
UNIT_TEST_EOF

echo "   ✅ Unit-test files generated"

# ── Step 4: E2E infrastructure ────────────────────────────────────────────────
echo ""
echo "🎭 Step 4/5 · Generating E2E files..."

# 4.1 ── playwright.config.ts ─────────────────────────────────────────────────
echo "   · playwright.config.ts"
cat > playwright.config.ts << 'PLAYWRIGHT_CONFIG_EOF'
import { defineConfig, devices } from '@playwright/test'

export default defineConfig({
  testDir: './e2e',
  outputDir: './e2e/test-results',
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 2 : 0,
  workers: process.env.CI ? 1 : undefined,
  reporter: process.env.CI
    ? [['html'], ['junit', { outputFile: 'e2e-junit.xml' }]]
    : [['html', { open: 'never' }]],
  use: {
    baseURL: 'http://localhost:3000',
    trace: 'on-first-retry',
    screenshot: 'only-on-failure',
  },
  projects: [
    {
      name: 'chromium',
      use: { ...devices['Desktop Chrome'] },
    },
    {
      name: 'firefox',
      use: { ...devices['Desktop Firefox'] },
    },
    {
      name: 'webkit',
      use: { ...devices['Desktop Safari'] },
    },
  ],
  webServer: {
    command: 'pnpm dev',
    url: 'http://localhost:3000',
    reuseExistingServer: !process.env.CI,
    timeout: 120_000,
  },
})
PLAYWRIGHT_CONFIG_EOF

# 4.2 ── e2e/example.spec.ts ──────────────────────────────────────────────────
echo "   · e2e/example.spec.ts"
cat > e2e/example.spec.ts << 'E2E_SPEC_EOF'
import { test, expect } from '@playwright/test'

test.describe('Critical user flow', () => {
  test('user can login → view analytics → chat with AI', async ({ page }) => {
    // ── Login ──────────────────────────────────────────────────────────────
    await page.goto('/login')
    await page.fill('[name="email"]', 'test@morrai.com')
    await page.fill('[name="password"]', 'TestPass123!')
    await page.click('button[type="submit"]')
    await expect(page).toHaveURL('/dashboard')

    // ── Analytics (PostgREST data) ─────────────────────────────────────────
    await expect(page.getByText('Revenue Impact')).toBeVisible()
    await expect(
      page.locator('[data-testid="analytics-card"]')
    ).toContainText('$12,500')

    // ── AI Chat (Vercel AI SDK v6 streaming) ───────────────────────────────
    await page.goto('/chat')
    await page.fill('[data-testid="chat-input"]', 'Analyze my revenue trends')
    await page.click('[data-testid="chat-send"]')

    // Wait for streaming response
    await expect(
      page.locator('[data-testid="ai-response"]')
    ).toContainText('Revenue', { timeout: 10_000 })
  })
})
E2E_SPEC_EOF

# 4.3 ── e2e/fixtures/auth-fixture.ts ─────────────────────────────────────────
echo "   · e2e/fixtures/auth-fixture.ts"
cat > e2e/fixtures/auth-fixture.ts << 'AUTH_FIXTURE_EOF'
import { test as base } from '@playwright/test'

type AuthFixtures = {
  loginAsMerchant: (email?: string) => Promise<void>
}

/**
 * Extended Playwright test with a `loginAsMerchant` fixture.
 *
 * Usage:
 *   import { test, expect } from '@/e2e/fixtures/auth-fixture'
 *
 *   test('my test', async ({ page, loginAsMerchant }) => {
 *     await loginAsMerchant()
 *     // page is now on /dashboard
 *   })
 */
export const test = base.extend<AuthFixtures>({
  loginAsMerchant: async ({ page }, use) => {
    await use(async (email = 'test@morrai.com') => {
      await page.goto('/login')
      await page.fill('[name="email"]', email)
      await page.fill('[name="password"]', 'TestPass123!')
      await page.click('button[type="submit"]')
      await page.waitForURL('/dashboard')
    })
  },
})

export { expect } from '@playwright/test'
AUTH_FIXTURE_EOF

echo "   ✅ E2E files generated"

# ── Step 5: Finalize configuration ────────────────────────────────────────────
echo ""
echo "⚙️  Step 5/5 · Finalizing configuration..."

# 5.1 ── Merge package.json scripts ───────────────────────────────────────────
echo "   · Merging package.json scripts..."
node - << 'PKG_UPDATE_EOF'
const fs = require('fs')
const path = require('path')

const pkgPath = path.resolve('package.json')
const pkg = JSON.parse(fs.readFileSync(pkgPath, 'utf8'))

const newScripts = {
  'test':            'vitest',
  'test:ui':         'vitest --ui',
  'test:coverage':   'vitest run --coverage',
  'test:ci':         'vitest run --coverage --reporter=junit --outputFile=junit.xml',
  'test:e2e':        'playwright test',
  'test:e2e:ui':     'playwright test --ui',
  'test:e2e:debug':  'playwright test --debug',
  'test:all':        'pnpm test:ci && pnpm test:e2e',
  'lint':            'eslint . --ext .ts,.tsx',
  'lint:fix':        'eslint . --ext .ts,.tsx --fix',
  'typecheck':       'tsc --noEmit --incremental',
}

pkg.scripts = { ...(pkg.scripts || {}), ...newScripts }
fs.writeFileSync(pkgPath, JSON.stringify(pkg, null, 2) + '\n')
console.log('   ✅ package.json scripts merged')
PKG_UPDATE_EOF

# 5.2 ── Update .gitignore ─────────────────────────────────────────────────────
echo "   · Updating .gitignore..."
touch .gitignore

GITIGNORE_ENTRIES=(
  "/junit.xml"
  "/e2e-junit.xml"
  ".vitest"
  "/e2e/test-results"
  "/e2e/.cache"
  "/playwright-report"
  "blob-report/"
)

for entry in "${GITIGNORE_ENTRIES[@]}"; do
  if ! grep -qF "$entry" .gitignore; then
    echo "$entry" >> .gitignore
    echo "     + $entry"
  fi
done
echo "   ✅ .gitignore updated"

# 5.3 ── Install Playwright browsers ──────────────────────────────────────────
echo ""
echo "   · Installing Playwright browsers (may take a few minutes)..."
pnpm exec playwright install --with-deps

# ── Done ──────────────────────────────────────────────────────────────────────
echo ""
echo "══════════════════════════════════════════════"
echo "✅  Local testing infrastructure is ready!"
echo ""
echo "  Unit tests (Vitest + MSW):"
echo "    pnpm test                    watch mode"
echo "    pnpm test:ui                 Vitest UI"
echo "    pnpm test:coverage           coverage report (≥80%)"
echo "    pnpm test:ci                 CI mode → junit.xml"
echo ""
echo "  Sample unit test:"
echo "    pnpm test __tests__/lib/api/postgrest-client.test.ts"
echo ""
echo "  E2E tests (Playwright):"
echo "    pnpm test:e2e                headless (all browsers)"
echo "    pnpm test:e2e:ui             interactive UI mode"
echo "    pnpm test:e2e:debug          step-through debugger"
echo ""
echo "  All tests:"
echo "    pnpm test:all                unit + E2E in sequence"
echo "══════════════════════════════════════════════"
