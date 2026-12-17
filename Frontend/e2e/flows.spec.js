import { test, expect } from '@playwright/test'

async function login(page, username = 'e2e-admin') {
  await page.goto('/')
  await page.getByLabel('Usuário', { exact: true }).fill(username)
  await page.getByLabel('Senha', { exact: true }).fill('E2e-only-password!52')
  await page.getByRole('button', { name: 'Entrar', exact: true }).click()
  await expect(page.getByRole('heading', { name: 'Tudo pronto para receber.' })).toBeVisible()
}

test('login, check-in, undo, refresh and logout', async ({ page }) => {
  await login(page)
  await expect(page.getByRole('heading', { name: 'Conexões que transformam' })).toBeVisible()
  await page.screenshot({ path: '../.artifacts/dashboard-desktop.png', fullPage: true })
  await page
    .getByRole('article')
    .filter({ hasText: 'Conexões que transformam' })
    .getByRole('button', { name: 'Abrir recepção' })
    .click()
  await page.getByRole('button', { name: 'Confirmar presença de Ana Lima' }).click()
  await expect(page.getByRole('button', { name: 'Desfazer presença de Ana Lima' })).toBeVisible()
  await page.reload()
  await page
    .getByRole('article')
    .filter({ hasText: 'Conexões que transformam' })
    .getByRole('button', { name: 'Abrir recepção' })
    .click()
  await expect(page.getByRole('button', { name: 'Desfazer presença de Ana Lima' })).toBeVisible()
  page.once('dialog', (dialog) => dialog.accept())
  await page.getByRole('button', { name: 'Desfazer presença de Ana Lima' }).click()
  await expect(page.getByRole('button', { name: 'Confirmar presença de Ana Lima' })).toBeVisible()
  await page.getByRole('button', { name: 'Sair da conta' }).click()
  await expect(page.getByRole('heading', { name: 'Entre no seu espaço' })).toBeVisible()
})

test('administrator creates event and guest, then edits event', async ({ page }) => {
  await login(page)
  await page.getByRole('link', { name: 'Eventos', exact: true }).click()
  await page.getByRole('button', { name: 'Novo evento' }).click()
  const modal = page.getByRole('dialog')
  await modal.getByLabel('Nome do evento').fill('Encontro de qualidade')
  await modal.getByLabel('Data', { exact: true }).fill('2027-01-22')
  await modal.getByLabel('Local', { exact: true }).fill('Sala de testes')
  await modal.getByRole('button', { name: 'Salvar evento' }).click()
  await expect(modal).not.toBeVisible()
  const card = page.getByRole('article').filter({ hasText: 'Encontro de qualidade' })
  await card.getByRole('button', { name: 'Abrir recepção' }).click()
  await page.getByLabel('Nome do novo convidado').fill('Pessoa de teste')
  await page.getByRole('button', { name: 'Adicionar', exact: true }).click()
  await expect(
    page.getByRole('button', { name: 'Confirmar presença de Pessoa de teste' }),
  ).toBeVisible()
  await card.getByRole('button', { name: 'Editar Encontro de qualidade' }).click()
  await page.getByRole('dialog').getByLabel('Nome do evento').fill('Encontro atualizado')
  await page.getByRole('dialog').getByRole('button', { name: 'Salvar evento' }).click()
  await expect(page.getByRole('heading', { name: 'Encontro atualizado' })).toBeVisible()
})

test('reception role cannot access administration and mobile fits', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 })
  await login(page, 'e2e-reception')
  await expect(page.getByRole('link', { name: 'Eventos', exact: true })).toHaveCount(0)
  await page.goto('/admin')
  await expect(page).toHaveURL('http://127.0.0.1:15731/')
  await expect(page.getByRole('heading', { name: 'Conexões que transformam' })).toBeVisible()
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(
    true,
  )
  await page.screenshot({ path: '../.artifacts/dashboard-mobile.png', fullPage: true })
})

test('login failure stays accessible and does not authenticate', async ({ page }) => {
  await page.goto('/')
  await page.getByLabel('Usuário', { exact: true }).fill('unknown')
  await page.getByLabel('Senha', { exact: true }).fill('wrong')
  await page.getByRole('button', { name: 'Entrar', exact: true }).click()
  await expect(page.getByRole('alert')).toContainText('inválidos')
  await page.screenshot({ path: '../.artifacts/login-desktop.png', fullPage: true })
})
