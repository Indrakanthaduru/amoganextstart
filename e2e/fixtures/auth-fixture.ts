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
    // eslint-disable-next-line react-hooks/rules-of-hooks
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
