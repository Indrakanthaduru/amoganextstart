import { defineConfig } from 'vitest/config'
import react from '@vitejs/plugin-react'
import path from 'path'

export default defineConfig({
  plugins: [react()],
  resolve: {
    alias: {
      '@': path.resolve(__dirname, './src'),
    },
  },
  test: {
    globals: true,
    environment: 'jsdom',
    setupFiles: ['./vitest.setup.ts'],
    globalSetup: './tests/global-setup.ts',
    include: ['**/*.{test,spec}.{js,mjs,cjs,ts,mts,cts,jsx,tsx}'],
    exclude: ['**/e2e/**', '**/.next/**', '**/node_modules/**'],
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
  },
})
