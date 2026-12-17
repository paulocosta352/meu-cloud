import { defineConfig } from 'vitest/config';

export default defineConfig({
  test: {
    include: ['tests/**/*.test.ts'],
    environment: 'node',
    // Some tests spawn processes (Node, sharp, PowerShell) and, with the whole suite running in
    // parallel on a modest machine, exceed the default 5 s without being wrong.
    testTimeout: 20_000,
    coverage: {
      provider: 'v8',
      include: ['src/**/*.ts'],
      exclude: ['src/server.ts', 'src/cli/**', 'src/types/**'],
      reporter: ['text', 'html'],
    },
  },
});
