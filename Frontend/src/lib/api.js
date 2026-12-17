let csrfToken = ''
const base = '/api'

export async function api(path, { body, signal, ...options } = {}) {
  let response
  try {
    response = await fetch(`${base}${path}`, {
      ...options,
      signal,
      credentials: 'same-origin',
      headers: {
        Accept: 'application/json',
        ...(body ? { 'Content-Type': 'application/json' } : {}),
        ...(csrfToken ? { 'X-CSRFToken': csrfToken } : {}),
      },
      ...(body ? { body: JSON.stringify(body) } : {}),
    })
  } catch (error) {
    if (error.name === 'AbortError') throw error
    throw new Error('Não foi possível conectar. Verifique sua conexão e tente novamente.')
  }
  const data = response.status === 204 ? null : await response.json().catch(() => null)
  if (!response.ok) {
    if (response.status === 403 && !path.startsWith('/auth/')) {
      const session = await api('/auth/session/').catch(() => null)
      if (session && !session.user) window.dispatchEvent(new Event('session-expired'))
    }
    const error = new Error(
      response.status === 429
        ? 'Muitas tentativas. Aguarde antes de tentar novamente.'
        : 'Não foi possível concluir a operação.',
    )
    error.fields = data
    error.status = response.status
    throw error
  }
  if (data?.csrfToken) csrfToken = data.csrfToken
  return data
}

export function errorMessage(error) {
  if (error.fields && typeof error.fields === 'object') {
    return Object.entries(error.fields)
      .map(
        ([key, value]) =>
          `${key === 'detail' || key === 'non_field_errors' ? '' : `${key}: `}${Array.isArray(value) ? value.join(' ') : value}`,
      )
      .join(' ')
  }
  return error.message
}
