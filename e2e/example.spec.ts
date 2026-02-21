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
    await expect(page.locator('[data-testid="analytics-card"]')).toContainText(
      '$12,500',
    )

    // ── AI Chat (Vercel AI SDK v6 streaming) ───────────────────────────────
    await page.goto('/chat')
    await page.fill('[data-testid="chat-input"]', 'Analyze my revenue trends')
    await page.click('[data-testid="chat-send"]')

    // Wait for streaming response
    await expect(page.locator('[data-testid="ai-response"]')).toContainText(
      'Revenue',
      { timeout: 10_000 },
    )
  })
})
