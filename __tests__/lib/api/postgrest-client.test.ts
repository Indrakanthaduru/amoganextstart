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
          { status: 500 },
        ),
      ),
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
