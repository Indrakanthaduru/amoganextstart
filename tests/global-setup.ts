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
