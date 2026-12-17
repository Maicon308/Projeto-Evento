import { useEffect, useState } from 'react'
import { BrowserRouter, Navigate, NavLink, Route, Routes } from 'react-router-dom'
import { api, errorMessage } from './lib/api'
import Workspace from './pages/Workspace'
import Icon from './components/Icon'
import './index.css'

function Login({ onLogin }) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  async function submit(event) {
    event.preventDefault()
    const form = new FormData(event.currentTarget)
    setBusy(true)
    setError('')
    try {
      const result = await api('/auth/login/', { method: 'POST', body: Object.fromEntries(form) })
      onLogin(result.user)
    } catch (err) {
      setError(errorMessage(err))
    } finally {
      setBusy(false)
    }
  }
  return (
    <main className="login-screen">
      <section className="login-story">
        <div className="brand">
          <span className="brand-mark">f</span> flowork<span className="brand-dot">.</span>
        </div>
        <div>
          <p className="eyebrow">ENCONTROS QUE ACONTECEM</p>
          <h1>
            Grandes eventos.
            <br />
            Uma recepção
            <br />
            <em>sem complicações.</em>
          </h1>
          <p>Da organização ao primeiro check-in, tudo em um só lugar.</p>
        </div>
        <span className="story-footer">Seu espaço. Suas conexões.</span>
      </section>
      <section className="login-panel">
        <form className="login-form" onSubmit={submit}>
          <span className="icon-tile">
            <Icon name="lock" />
          </span>
          <p className="eyebrow">BEM-VINDO DE VOLTA</p>
          <h2>Entre no seu espaço</h2>
          <p className="muted">Use sua conta para acessar os eventos.</p>
          <label>
            Usuário
            <input name="username" autoComplete="username" maxLength={150} required autoFocus />
          </label>
          <label>
            Senha
            <input
              name="password"
              type="password"
              autoComplete="current-password"
              maxLength={1024}
              required
            />
          </label>
          {error && (
            <p className="notice error" role="alert">
              {error}
            </p>
          )}
          <button className="button primary full" disabled={busy}>
            {busy ? 'Entrando…' : 'Entrar'}
            <Icon name="arrow" />
          </button>
          <p className="login-help">Precisa de acesso? Fale com a administração do espaço.</p>
        </form>
      </section>
    </main>
  )
}

function Application() {
  const [user, setUser] = useState(null)
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')
  const [loggingOut, setLoggingOut] = useState(false)
  useEffect(() => {
    let active = true
    api('/auth/session/')
      .then((result) => {
        if (active) setUser(result.user)
      })
      .catch((err) => {
        if (active) setError(errorMessage(err))
      })
      .finally(() => {
        if (active) setLoading(false)
      })
    const expired = () => setUser(null)
    window.addEventListener('session-expired', expired)
    return () => {
      active = false
      window.removeEventListener('session-expired', expired)
    }
  }, [])
  async function logout() {
    setLoggingOut(true)
    try {
      await api('/auth/logout/', { method: 'POST' })
      setUser(null)
    } catch (err) {
      setError(errorMessage(err))
    } finally {
      setLoggingOut(false)
    }
  }
  if (loading)
    return (
      <main className="boot" role="status">
        Preparando seu espaço…
      </main>
    )
  if (!user)
    return error ? (
      <main className="boot">
        <p role="alert">{error}</p>
        <button className="button" onClick={() => window.location.reload()}>
          Tentar novamente
        </button>
      </main>
    ) : (
      <Login onLogin={setUser} />
    )
  return (
    <div className="app-shell">
      <a className="skip-link" href="#main">
        Ir para o conteúdo
      </a>
      <aside className="sidebar">
        <NavLink to="/" className="brand" aria-label="Flowork início">
          <span className="brand-mark">f</span>flowork<span className="brand-dot">.</span>
        </NavLink>
        <div className="space-badge">
          <span className="space-icon">
            <Icon name="building" />
          </span>
          <div>
            <strong>Gestão de eventos</strong>
            <small>Seu espaço conectado</small>
          </div>
        </div>
        <p className="nav-label">WORKSPACE</p>
        <nav aria-label="Navegação principal">
          <NavLink to="/" end>
            <Icon name="check" />
            Recepção
            <span className="nav-indicator" />
          </NavLink>
          {user.is_staff && (
            <NavLink to="/admin">
              <Icon name="calendar" />
              Eventos
              <span className="nav-indicator" />
            </NavLink>
          )}
        </nav>
        <div className="sidebar-bottom">
          <div className="workspace-note">
            <Icon name="spark" />
            <strong>
              Boas conexões
              <br />
              começam aqui.
            </strong>
            <p>
              Cuide dos detalhes.
              <br />
              Aproveite os encontros.
            </p>
          </div>
          <div className="user-card">
            <span className="avatar">{user.username.slice(0, 2).toUpperCase()}</span>
            <div>
              <strong>{user.username}</strong>
              <small>{user.is_staff ? 'Administração' : 'Recepção'}</small>
            </div>
            <button
              className="icon-button"
              onClick={logout}
              disabled={loggingOut}
              aria-label="Sair da conta"
              title="Sair"
            >
              <Icon name="logout" />
            </button>
          </div>
        </div>
      </aside>
      <div className="main-column">
        <header className="topbar">
          <span>
            Workspace <span className="breadcrumb">/</span> <strong>Eventos</strong>
          </span>
          <span className="topbar-tag">
            <span className="status-dot" />
            Acesso autenticado
          </span>
        </header>
        {error && (
          <div className="notice error" role="alert">
            {error}
          </div>
        )}
        <Routes>
          <Route path="/" element={<Workspace key="reception" mode="reception" />} />
          <Route
            path="/admin"
            element={
              user.is_staff ? <Workspace key="admin" mode="admin" /> : <Navigate to="/" replace />
            }
          />
          <Route path="*" element={<Navigate to="/" replace />} />
        </Routes>
        <footer className="page-footer">
          Flowork · Gestão de eventos<span>Feito para conectar pessoas.</span>
        </footer>
      </div>
    </div>
  )
}

export default function App() {
  return (
    <BrowserRouter>
      <Application />
    </BrowserRouter>
  )
}
