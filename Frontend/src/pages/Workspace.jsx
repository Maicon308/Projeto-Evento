import { useEffect, useState } from 'react'
import { api, errorMessage } from '../lib/api'
import Icon from '../components/Icon'
import EventForm from '../components/EventForm'

function today() {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: 'America/Sao_Paulo',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(new Date())
}
function dateLabel(date) {
  return new Date(`${date}T12:00:00`).toLocaleDateString('pt-BR', {
    day: '2-digit',
    month: 'short',
  })
}
function Pagination({ data, page, onChange, busy }) {
  return (
    <div className="pagination">
      <span>
        {data.count} resultado{data.count !== 1 && 's'} · Página {page}
      </span>
      <div>
        <button
          className="button small"
          disabled={!data.previous || busy}
          onClick={() => onChange(page - 1)}
        >
          Anterior
        </button>
        <button
          className="button small"
          disabled={!data.next || busy}
          onClick={() => onChange(page + 1)}
        >
          Próxima
        </button>
      </div>
    </div>
  )
}
const emptyPage = { count: 0, results: [], next: null, previous: null }

function Guests({ event, admin, onUpdated }) {
  const [data, setData] = useState(emptyPage)
  const [search, setSearch] = useState('')
  const [attendance, setAttendance] = useState('')
  const [page, setPage] = useState(1)
  const [revision, setRevision] = useState(0)
  const [loading, setLoading] = useState(true)
  const [busy, setBusy] = useState(null)
  const [error, setError] = useState('')
  const [message, setMessage] = useState('')
  useEffect(() => {
    const controller = new AbortController()
    setLoading(true)
    setError('')
    const timer = setTimeout(() => {
      const params = new URLSearchParams({
        evento: event.id,
        search,
        page,
        ...(attendance ? { presente: attendance } : {}),
      })
      api(`/convidados/?${params}`, { signal: controller.signal })
        .then(setData)
        .catch((err) => {
          if (err.name !== 'AbortError') setError(errorMessage(err))
        })
        .finally(() => {
          if (!controller.signal.aborted) setLoading(false)
        })
    }, 220)
    return () => {
      clearTimeout(timer)
      controller.abort()
    }
  }, [event.id, search, attendance, page, revision])
  function refresh() {
    setRevision((n) => n + 1)
    onUpdated()
  }
  async function checkIn(guest) {
    if (guest.presente && !window.confirm(`Desfazer a presença de ${guest.nome}?`)) return
    setBusy(guest.id)
    setError('')
    setMessage('')
    try {
      await api(`/convidados/${guest.id}/presenca/`, {
        method: 'POST',
        body: { presente: !guest.presente },
      })
      setMessage(guest.presente ? 'Presença desfeita.' : `Check-in de ${guest.nome} confirmado.`)
      refresh()
    } catch (err) {
      setError(errorMessage(err))
    } finally {
      setBusy(null)
    }
  }
  async function addGuest(e) {
    e.preventDefault()
    setBusy('new')
    setError('')
    setMessage('')
    const form = e.currentTarget
    try {
      await api('/convidados/', {
        method: 'POST',
        body: { nome: new FormData(form).get('nome'), evento: event.id },
      })
      form.reset()
      setMessage('Convidado adicionado.')
      setPage(1)
      refresh()
    } catch (err) {
      setError(errorMessage(err))
    } finally {
      setBusy(null)
    }
  }
  return (
    <section className="guest-panel panel" aria-labelledby="guests-title">
      <div className="panel-heading">
        <div>
          <p className="eyebrow">LISTA DE CONVIDADOS</p>
          <h2 id="guests-title">{event.nome}</h2>
          <p className="muted">
            {dateLabel(event.data)} · {event.local}
          </p>
        </div>
        <button
          className="icon-button"
          aria-label="Atualizar convidados"
          disabled={loading || busy !== null}
          onClick={refresh}
        >
          <Icon name="refresh" />
        </button>
      </div>
      {admin && (
        <form className="add-guest" onSubmit={addGuest}>
          <label className="sr-only" htmlFor="guest-name">
            Nome do novo convidado
          </label>
          <input
            id="guest-name"
            name="nome"
            placeholder="Nome do novo convidado"
            required
            maxLength={255}
            disabled={busy !== null}
          />
          <button className="button primary small" disabled={busy !== null}>
            <Icon name="plus" />
            Adicionar
          </button>
        </form>
      )}
      <div className="guest-filters">
        <label className="search-field">
          <Icon name="search" />
          <input
            aria-label="Buscar convidado"
            placeholder="Buscar por nome…"
            value={search}
            onChange={(e) => {
              setSearch(e.target.value)
              setPage(1)
            }}
          />
        </label>
        <select
          aria-label="Filtrar presença"
          value={attendance}
          onChange={(e) => {
            setAttendance(e.target.value)
            setPage(1)
          }}
        >
          <option value="">Todos</option>
          <option value="true">Presentes</option>
          <option value="false">Aguardando</option>
        </select>
      </div>
      {error && (
        <p className="notice error" role="alert">
          {error}
        </p>
      )}
      <p className="live-message" role="status">
        {message}
      </p>
      <div aria-busy={loading}>
        {loading ? (
          <div className="empty-state compact" role="status">
            Carregando convidados…
          </div>
        ) : data.results.length ? (
          <ul className="guest-list">
            {data.results.map((guest) => (
              <li key={guest.id}>
                <span className={`guest-avatar ${guest.presente ? 'arrived' : ''}`}>
                  {guest.nome.slice(0, 1).toUpperCase()}
                </span>
                <div className="guest-info">
                  <strong>{guest.nome}</strong>
                  <small>
                    {guest.presente
                      ? `Chegou às ${new Date(guest.hora_chegada).toLocaleTimeString('pt-BR', { timeZone: 'America/Sao_Paulo', hour: '2-digit', minute: '2-digit' })}`
                      : 'Aguardando chegada'}
                  </small>
                </div>
                <button
                  className={`button small ${guest.presente ? 'checked' : ''}`}
                  disabled={busy !== null}
                  onClick={() => checkIn(guest)}
                  aria-label={`${guest.presente ? 'Desfazer presença de' : 'Confirmar presença de'} ${guest.nome}`}
                >
                  {busy === guest.id ? (
                    'Salvando…'
                  ) : guest.presente ? (
                    <>
                      <Icon name="check" />
                      Presente
                    </>
                  ) : (
                    'Check-in'
                  )}
                </button>
              </li>
            ))}
          </ul>
        ) : (
          <div className="empty-state compact">
            <Icon name="users" />
            <h3>Nenhum convidado encontrado</h3>
            <p>
              {search || attendance
                ? 'Experimente ajustar os filtros.'
                : 'A lista de convidados aparecerá aqui.'}
            </p>
          </div>
        )}
      </div>
      <Pagination data={data} page={page} onChange={setPage} busy={loading} />
    </section>
  )
}

export default function Workspace({ mode }) {
  const admin = mode === 'admin'
  const [date, setDate] = useState(admin ? '' : today())
  const [search, setSearch] = useState('')
  const [page, setPage] = useState(1)
  const [data, setData] = useState(emptyPage)
  const [summary, setSummary] = useState(null)
  const [selected, setSelected] = useState(null)
  const [editing, setEditing] = useState(null)
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')
  const [message, setMessage] = useState('')
  const [revision, setRevision] = useState(0)
  useEffect(() => {
    const controller = new AbortController()
    setLoading(true)
    setError('')
    const timer = setTimeout(() => {
      const params = new URLSearchParams({ search, ...(date ? { data: date } : {}) })
      Promise.all([
        api(`/eventos/?${params}&page=${page}`, { signal: controller.signal }),
        api(`/eventos/resumo/?${params}`, { signal: controller.signal }),
      ])
        .then(([events, stats]) => {
          setData(events)
          setSummary(stats)
        })
        .catch((err) => {
          if (err.name !== 'AbortError') setError(errorMessage(err))
        })
        .finally(() => {
          if (!controller.signal.aborted) setLoading(false)
        })
    }, 220)
    return () => {
      clearTimeout(timer)
      controller.abort()
    }
  }, [date, search, page, revision])
  const refresh = () => setRevision((n) => n + 1)
  const percentage = summary?.convidados
    ? Math.round((summary.presentes / summary.convidados) * 100)
    : 0
  return (
    <main id="main" className="workspace">
      <div className="page-heading">
        <div>
          <p className="eyebrow">CADA ENCONTRO, UMA NOVA POSSIBILIDADE</p>
          <h1>{admin ? 'Seus eventos' : 'Tudo pronto para receber.'}</h1>
          <p className="muted">
            {admin
              ? 'Planeje encontros e acompanhe cada detalhe.'
              : 'Encontre o evento, receba seus convidados e faça acontecer.'}
          </p>
        </div>
        {admin ? (
          <button className="button primary" onClick={() => setEditing({})}>
            <Icon name="plus" />
            Novo evento
          </button>
        ) : (
          <span className="date-badge">
            <Icon name="calendar" />
            {new Date().toLocaleDateString('pt-BR', {
              timeZone: 'America/Sao_Paulo',
              day: 'numeric',
              month: 'long',
            })}
          </span>
        )}
      </div>
      <section className="stats-grid" aria-label="Resumo dos eventos filtrados">
        {[
          ['calendar', 'Eventos', summary?.eventos, 'Na seleção atual'],
          ['users', 'Convidados', summary?.convidados, 'Conexões para acontecer'],
          ['check', 'Check-ins', summary?.presentes, 'Presenças confirmadas'],
        ].map(([icon, label, value, hint]) => (
          <div className="stat-card" key={label}>
            <div className="stat-top">
              <span>{label}</span>
              <span className="stat-icon">
                <Icon name={icon} />
              </span>
            </div>
            <strong>{value ?? '—'}</strong>
            <small>{hint}</small>
          </div>
        ))}
        <div className="stat-card accent">
          <div className="stat-top">
            <span>Taxa de presença</span>
            <Icon name="spark" />
          </div>
          <strong>{summary ? `${percentage}%` : '—'}</strong>
          <progress value={percentage} max="100" aria-label="Taxa de presença" />
          <small>Dos convidados da seleção</small>
        </div>
      </section>
      <div className="section-heading">
        <div>
          <h2>{admin ? 'Agenda de eventos' : 'Eventos para receber'}</h2>
          <p className="muted">Selecione um evento para abrir a lista de convidados.</p>
        </div>
        <button className="button small" onClick={refresh} disabled={loading}>
          <Icon name="refresh" />
          Atualizar
        </button>
      </div>
      <div className="toolbar">
        <label className="search-field">
          <Icon name="search" />
          <input
            aria-label="Buscar eventos"
            placeholder="Buscar evento, local ou palestrante…"
            value={search}
            onChange={(e) => {
              setSearch(e.target.value)
              setPage(1)
              setSelected(null)
            }}
          />
        </label>
        <div className="date-filter">
          <label htmlFor="event-date">Data</label>
          <input
            id="event-date"
            type="date"
            value={date}
            onChange={(e) => {
              setDate(e.target.value)
              setPage(1)
              setSelected(null)
            }}
          />
          <button
            className="button small"
            onClick={() => {
              setDate(today())
              setPage(1)
              setSelected(null)
            }}
          >
            Hoje
          </button>
          {date && (
            <button
              className="icon-button"
              aria-label="Mostrar todas as datas"
              onClick={() => {
                setDate('')
                setPage(1)
                setSelected(null)
              }}
            >
              <Icon name="close" />
            </button>
          )}
        </div>
      </div>
      {error && (
        <p className="notice error" role="alert">
          {error}{' '}
          <button className="text-button" onClick={refresh}>
            Tentar novamente
          </button>
        </p>
      )}
      {message && (
        <p className="notice success" role="status">
          {message}
        </p>
      )}
      <div className={`content-grid ${selected ? 'with-guests' : ''}`}>
        <section aria-label="Eventos" aria-busy={loading}>
          {loading ? (
            <div className="empty-state panel" role="status">
              Carregando eventos…
            </div>
          ) : data.results.length ? (
            <div className="event-grid">
              {data.results.map((event) => (
                <article
                  className={`event-card ${selected?.id === event.id ? 'selected' : ''}`}
                  key={event.id}
                >
                  <div className="event-card-top">
                    <span className="event-date">
                      <Icon name="calendar" />
                      {dateLabel(event.data)} <span>{event.data.slice(0, 4)}</span>
                    </span>
                    <span className={`badge ${event.data === today() ? 'green' : ''}`}>
                      {event.data === today()
                        ? 'Hoje'
                        : event.data < today()
                          ? 'Realizado'
                          : 'Agendado'}
                    </span>
                  </div>
                  <h3>{event.nome}</h3>
                  <p className="event-meta">
                    <Icon name="pin" />
                    {event.local}
                  </p>
                  <p className="event-meta">
                    <Icon name="clock" />
                    {event.hora_inicio.slice(0, 5)} –{' '}
                    {event.hora_fim?.slice(0, 5) || 'Término não informado'}
                  </p>
                  {event.palestrante && <p className="speaker">Com {event.palestrante}</p>}
                  <div className="event-attendance">
                    <span>
                      <Icon name="users" />
                      {event.total_convidados} convidados
                    </span>
                    <strong>{event.total_presentes} presentes</strong>
                  </div>
                  <div className="event-actions">
                    <button
                      className="button event-open"
                      aria-pressed={selected?.id === event.id}
                      onClick={() => setSelected(event)}
                    >
                      Abrir recepção
                      <Icon name="arrow" />
                    </button>
                    {admin && (
                      <button
                        className="icon-button"
                        aria-label={`Editar ${event.nome}`}
                        onClick={() => setEditing(event)}
                      >
                        <Icon name="edit" />
                      </button>
                    )}
                  </div>
                </article>
              ))}
            </div>
          ) : (
            <div className="empty-state panel">
              <span className="empty-icon">
                <Icon name="calendar" />
              </span>
              <h3>Espaço para novos encontros</h3>
              <p>
                {search || date
                  ? 'Nenhum evento corresponde aos filtros selecionados.'
                  : 'Os eventos cadastrados aparecerão aqui.'}
              </p>
              {admin && (
                <button className="button primary" onClick={() => setEditing({})}>
                  <Icon name="plus" />
                  Criar evento
                </button>
              )}
            </div>
          )}
          <Pagination data={data} page={page} onChange={setPage} busy={loading} />
        </section>
        {selected && (
          <Guests key={selected.id} event={selected} admin={admin} onUpdated={refresh} />
        )}
      </div>
      {editing && (
        <EventForm
          event={editing}
          onClose={() => setEditing(null)}
          onSaved={() => {
            setEditing(null)
            setSelected(null)
            setPage(1)
            setMessage('Evento salvo com sucesso.')
            refresh()
          }}
        />
      )}
    </main>
  )
}
