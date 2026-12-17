import { useEffect, useRef, useState } from 'react'
import { api, errorMessage } from '../lib/api'
import Icon from './Icon'

export default function EventForm({ event, onClose, onSaved }) {
  const dialog = useRef(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  useEffect(() => {
    dialog.current.showModal()
  }, [])
  async function submit(e) {
    e.preventDefault()
    setBusy(true)
    setError('')
    const data = Object.fromEntries(new FormData(e.currentTarget))
    try {
      await api(event.id ? `/eventos/${event.id}/` : '/eventos/', {
        method: event.id ? 'PATCH' : 'POST',
        body: data,
      })
      onSaved()
    } catch (err) {
      setError(errorMessage(err))
    } finally {
      setBusy(false)
    }
  }
  return (
    <dialog
      ref={dialog}
      className="modal"
      onCancel={(e) => {
        if (busy) e.preventDefault()
        else onClose()
      }}
      aria-labelledby="event-form-title"
    >
      <div className="modal-heading">
        <div>
          <p className="eyebrow">ORGANIZE SEU PRÓXIMO ENCONTRO</p>
          <h2 id="event-form-title">{event.id ? 'Editar evento' : 'Novo evento'}</h2>
        </div>
        <button className="icon-button" onClick={onClose} disabled={busy} aria-label="Fechar">
          <Icon name="close" />
        </button>
      </div>
      <form onSubmit={submit}>
        <fieldset disabled={busy}>
          <label>
            Nome do evento
            <input
              name="nome"
              defaultValue={event.nome || ''}
              placeholder="Ex.: Encontro de empreendedores"
              required
              maxLength={255}
              autoFocus
            />
          </label>
          <div className="form-grid">
            <label>
              Data
              <input type="date" name="data" defaultValue={event.data || ''} required />
            </label>
            <label>
              Local
              <input
                name="local"
                defaultValue={event.local || ''}
                placeholder="Ex.: Auditório principal"
                maxLength={255}
                required
              />
            </label>
          </div>
          <div className="form-grid">
            <label>
              Início
              <input
                type="time"
                name="hora_inicio"
                defaultValue={event.hora_inicio?.slice(0, 5) || '09:00'}
                required
              />
            </label>
            <label>
              Término
              <input
                type="time"
                name="hora_fim"
                defaultValue={event.hora_fim?.slice(0, 5) || '18:00'}
                required
              />
            </label>
          </div>
          <label>
            Palestrante <span className="muted">(opcional)</span>
            <input name="palestrante" defaultValue={event.palestrante || ''} maxLength={255} />
          </label>
          {error && (
            <p className="notice error" role="alert">
              {error}
            </p>
          )}
          <div className="form-actions">
            <button type="button" className="button" onClick={onClose}>
              Cancelar
            </button>
            <button className="button primary">{busy ? 'Salvando…' : 'Salvar evento'}</button>
          </div>
        </fieldset>
      </form>
    </dialog>
  )
}
