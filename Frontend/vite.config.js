import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'
import process from 'node:process'

// https://vite.dev/config/
export default defineConfig({
  plugins: [react()],
  server: {
    host: '127.0.0.1',
    port: 5187,
    strictPort: true,
    proxy: {
      '/api': process.env.API_PROXY_TARGET || 'http://127.0.0.1:8766',
      '/admin/': process.env.API_PROXY_TARGET || 'http://127.0.0.1:8766',
      '/static/': process.env.API_PROXY_TARGET || 'http://127.0.0.1:8766',
    },
  },
})
