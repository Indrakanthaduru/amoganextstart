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
    }),
  ),
}))

// ── Mock: @/auth (NextAuth v5 pattern) ────────────────────────────────────────
vi.mock('@/auth', () => ({
  auth: vi.fn(() =>
    Promise.resolve({
      user: { id: 'test-user-id', email: 'test@morrai.com', name: 'Test User' },
    }),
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
