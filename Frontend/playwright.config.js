import { defineConfig, devices } from '@playwright/test'
import process from 'node:process'

const python =
  process.env.E2E_PYTHON ||
  (process.platform === 'win32' ? '../.venv/Scripts/python.exe' : '../.venv/bin/python')
export default defineConfig({
  testDir: './e2e',
  fullyParallel: false,
  workers: 1,
  use: { baseURL: 'http://127.0.0.1:15731', trace: 'retain-on-failure' },
  projects: [{ name: 'chromium', use: { ...devices['Desktop Chrome'] } }],
  webServer: [
    {
      command: `"${python}" ../Backend/tests/e2e_server.py`,
      url: 'http://127.0.0.1:18765/api/health/',
      reuseExistingServer: false,
      timeout: 60000,
    },
    {
      command: 'npm run dev -- --port 15731 --strictPort',
      url: 'http://127.0.0.1:15731',
      reuseExistingServer: false,
      env: { API_PROXY_TARGET: 'http://127.0.0.1:18765' },
    },
  ],
})
