// src/pages/Recepcao.jsx

import { useEffect, useState } from 'react';
import axios from 'axios';
import '../flowork.css'; 

const API_URL = import.meta.env.VITE_API_BASE_URL; 

// Obtém a data de hoje no formato YYYY-MM-DD
const getTodayDateString = () => {
    // 🛑 ATENÇÃO: Usando a data atual simulada: 2025-10-28
    const today = new Date("2025-10-28T15:00:00-03:00"); 
    const year = today.getFullYear();
    const month = String(today.getMonth() + 1).padStart(2, '0');
    const day = String(today.getDate()).padStart(2, '0');
    return `${year}-${month}-${day}`;
};

function Recepcao() {
  const [eventosDeHoje, setEventosDeHoje] = useState([]);
  const [eventoSelecionado, setEventoSelecionado] = useState(null);
  const [convidados, setConvidados] = useState([]);
  
  const [loadingEventos, setLoadingEventos] = useState(true);
  const [loadingConvidados, setLoadingConvidados] = useState(false);
  
  const [errorEventos, setErrorEventos] = useState(null);
  const [errorConvidados, setErrorConvidados] = useState(null);

  const todayDate = getTodayDateString();

  // Efeito 1: Buscar e filtrar Eventos de HOJE
  useEffect(() => {
    setLoadingEventos(true);
    setErrorEventos(null);
    
    axios.get(`${API_URL}/eventos/`) 
      .then(res => {
        const eventosFiltrados = res.data.filter(e => e.data === todayDate);
        setEventosDeHoje(eventosFiltrados);
        
        // Se houver apenas 1 evento, seleciona-o automaticamente
        if (eventosFiltrados.length === 1) {
            setEventoSelecionado(eventosFiltrados[0]);
        }
      })
      .catch(err => {
        console.error("Erro ao buscar eventos de hoje:", err);
        setErrorEventos("Falha ao carregar eventos do dia.");
      })
      .finally(() => setLoadingEventos(false));
  }, [todayDate]); 

  // Efeito 2: Busca Convidados do evento selecionado
  useEffect(() => {
    if (!eventoSelecionado) {
      setConvidados([]);
      return;
    }
    
    setLoadingConvidados(true);
    setErrorConvidados(null);

    axios.get(`${API_URL}/convidados/`)
      .then(res => {
        if (res.data && Array.isArray(res.data)) {
          // Filtra convidados pelo ID do evento
          let listaDoEvento = res.data
              .filter(c => c.evento === eventoSelecionado.id)
              // 💡 NOVIDADE: Filtra para mostrar APENAS os NÃO PRESENTES inicialmente
              .filter(c => !c.presente); 
          
          listaDoEvento.sort((a, b) => a.nome.localeCompare(b.nome));

          setConvidados(listaDoEvento);
        } else {
            throw new Error("Resposta da API de convidados inválida.");
        }
      })
      .catch(err => {
        console.error("Erro ao buscar convidados:", err);
        setErrorConvidados("Erro ao carregar a lista de convidados.");
      })
      .finally(() => setLoadingConvidados(false));
      
  }, [eventoSelecionado]); 

  // Função para marcar a presença
  const marcarPresenca = (convidadoId) => {
    // 1. Inicia o loading ou desabilita o botão
    
    axios.patch(`${API_URL}/convidados/${convidadoId}/`, {
        presente: true,
        hora_chegada: new Date().toISOString() 
    })
    .then(response => {
        // 🚀 CORREÇÃO: Remove o convidado da lista APÓS a confirmação do Back-end.
        setConvidados(prevConvidados =>
            prevConvidados.filter(c => c.id !== convidadoId)
        );
    })
    .catch(err => {
        console.error("Erro ao marcar presença:", err);
        alert("Falha ao atualizar presença no Back-end.");
    });
  };

  // --- Renderização ---
  return (
    <div className="container">
      <h1 className="titulo">Recepção Flowork</h1>
      
      {/* 1. SELEÇÃO DO EVENTO */}
      {!eventoSelecionado && (
        <>
          <h2 className="subtitulo">Eventos de Hoje ({todayDate}):</h2>
          
          {loadingEventos ? (
            <p className="info">Carregando eventos...</p>
          ) : errorEventos ? (
            <p className="info error-message" style={{ color: 'red' }}>{errorEventos}</p>
          ) : eventosDeHoje.length > 0 ? (
            <ul className="lista">
              {eventosDeHoje.map(e => (
                <li key={e.id}>
                  <button 
                    onClick={() => setEventoSelecionado(e)} 
                    className="botao"
                    style={{ width: '100%', textAlign: 'left' }}
                  >
                    {e.nome} - {e.hora}
                  </button>
                </li>
              ))}
            </ul>
          ) : (
            <p className="info">Nenhum evento agendado para hoje.</p>
          )}
        </>
      )}

      {/* 2. LISTA DE CONVIDADOS */}
      {eventoSelecionado && (
        <div key={eventoSelecionado.id}>
          <h2 className="subtitulo">
            Convidados Pendentes: {eventoSelecionado.nome} 
            
            {eventosDeHoje.length > 1 && (
              <button 
                onClick={() => setEventoSelecionado(null)} 
                style={{ marginLeft: '20px', fontSize: '0.8em', padding: '5px 10px' }}
                className="botao-presenca inativo"
              >
                ↩ Mudar Evento
              </button>
            )}
          </h2>
          
          {loadingConvidados ? (
            <p className="info">Carregando lista de convidados...</p>
          ) : errorConvidados ? (
            <p className="info error-message" style={{ color: 'red' }}>{errorConvidados}</p>
          ) : convidados.length === 0 ? (
            <p className="info">Todos os convidados já foram registrados ou não há pendentes.</p>
          ) : (
            <div className="lista-recepcao">
              {convidados.map(c => (
                <div 
                  key={c.id} 
                  // Removendo a classe 'presente-marcado' pois o item some ao ser marcado
                  className="item-recepcao" 
                >
                  <span className="nome-convidado">
                    {c.nome}
                  </span>
                  
                  <button
                    onClick={() => marcarPresenca(c.id)}
                    className="botao-presenca inativo" // Sempre inativo, pois será removido
                  >
                    PRESENÇA
                  </button>
                </div>
              ))}
            </div>
          )}
        </div>
      )}
    </div>
  );
}

export default Recepcao;