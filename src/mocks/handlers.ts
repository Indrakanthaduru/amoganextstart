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
    { status: 401 },
  )
}

// ── Handlers ──────────────────────────────────────────────────────────────────

export const handlers = [
  // GET /nonexistent — explicit 404 (must precede /:table catch-all)
  http.get(`${POSTGREST_URL}/nonexistent`, () =>
    HttpResponse.json(
      {
        code: '42P01',
        message: 'relation "nonexistent" does not exist',
        details: null,
        hint: null,
      },
      { status: 404 },
    ),
  ),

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
      { status: 201 },
    )
  }),
]
