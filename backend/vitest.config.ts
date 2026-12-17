import { defineConfig } from 'vitest/config';

export default defineConfig({
  test: {
    include: ['tests/**/*.test.ts'],
    environment: 'node',
    // Alguns testes lançam processos (Node, sharp, PowerShell) e, com a suite toda em
    // paralelo numa máquina modesta, passam dos 5 s por omissão sem estarem errados.
    testTimeout: 20_000,
    coverage: {
      provider: 'v8',
      include: ['src/**/*.ts'],
      exclude: ['src/server.ts', 'src/cli/**', 'src/types/**'],
      reporter: ['text', 'html'],
    },
  },
});
