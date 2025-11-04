// src/pages/Admin.jsx

import { useEffect, useState } from 'react';
import axios from 'axios';
import '../flowork.css'; 

// URL base da API configurada nas variáveis de ambiente
// Certifique-se de que esta variável está configurada em seu arquivo .env
const API_URL = import.meta.env.VITE_API_BASE_URL; 

// Estado inicial para o formulário de evento. 
// ATENÇÃO: Se o seu modelo Django Evento tiver campos obrigatórios como 'ativo', 
// 'descricao' ou uma 'ForeignKey', eles DEVEM ser adicionados aqui.
const INITIAL_EVENTO_FORM_STATE = {
    nome: '',
    data: '', 
    local: '',
    hora_inicio: '09:00',
    hora_fim: '18:00',
    // Exemplo de campo obrigatório no Django: ativo: true,
};

function Admin() {
    const [eventos, setEventos] = useState([]);
    const [eventoSelecionado, setEventoSelecionado] = useState(null);
    const [convidados, setConvidados] = useState(null); 
    
    // Estados do Formulário
    const [modoEdicao, setModoEdicao] = useState(false);
    const [formEvento, setFormEvento] = useState({ ...INITIAL_EVENTO_FORM_STATE });
    
    // Estado para Erros de Validação do Back-end (400 Bad Request)
    const [errosDeValidacao, setErrosDeValidacao] = useState({}); 

    // Estados de Carregamento/Erro
    const [loadingEventos, setLoadingEventos] = useState(false);
    const [loadingConvidados, setLoadingConvidados] = useState(false);
    const [errorEventos, setErrorEventos] = useState(null);
    const [errorConvidados, setErrorConvidados] = useState(null); 

    // --- Efeitos de Busca de Dados ---

    // Efeito 1: Busca Inicial de TODOS os Eventos
    useEffect(() => {
        setLoadingEventos(true);
        axios.get(`${API_URL}/eventos/`) 
            .then(res => {
                // Ordenação segura por data
                const sortedEvents = res.data.sort((a, b) => {
                    if (!a.data || !b.data) return 0;
                    return new Date(a.data) - new Date(b.data);
                });
                setEventos(sortedEvents);
                setErrorEventos(null);
            })
            .catch(err => {
                console.error("Erro ao buscar eventos:", err);
                setErrorEventos("Erro ao carregar eventos do Back-end.");
            })
            .finally(() => setLoadingEventos(false));
    }, []); 

    // Efeito 2: Busca e Filtra Convidados
    useEffect(() => {
        if (!eventoSelecionado) {
            setConvidados(null); 
            setErrorConvidados(null); 
            return;
        }
        
        setLoadingConvidados(true);
        setErrorConvidados(null);

        const fetchConvidadosData = async () => {
            const currentEventoId = eventoSelecionado.id;
            
            try {
                const res = await axios.get(`${API_URL}/convidados/`);
                if (res.data && Array.isArray(res.data)) {
                    const listaFiltrada = res.data.filter(c => c.evento === currentEventoId);
                    setConvidados(listaFiltrada);
                } else {
                    throw new Error("Resposta da API de convidados inválida.");
                }
            } catch (err) {
                console.error("Erro na busca de convidados:", err);
                setErrorConvidados(`Falha ao carregar convidados. Verifique a API.`);
                setConvidados([]);
            } finally {
                setLoadingConvidados(false);
            }
        };

        fetchConvidadosData();
    }, [eventoSelecionado]); 

    // --- Funções de Gestão de Eventos ---

    const handleInputChange = (e) => {
        const { name, value } = e.target;
        setFormEvento(prev => ({ ...prev, [name]: value }));
        
        // Limpa o erro do campo ao digitar
        if (errosDeValidacao[name]) {
             setErrosDeValidacao(prev => {
                const newState = { ...prev };
                delete newState[name];
                return newState;
            });
        }
    };

    const iniciarEdicao = (evento) => {
        setFormEvento({ ...evento }); 
        setModoEdicao(true);
        setErrosDeValidacao({});
        setEventoSelecionado(null); 
    };

    const iniciarCriacao = () => {
        setFormEvento({ ...INITIAL_EVENTO_FORM_STATE }); 
        setModoEdicao(true); 
        setErrosDeValidacao({});
        setEventoSelecionado(null); 
    };

    const cancelarEdicao = () => {
        setModoEdicao(false);
        setFormEvento({ ...INITIAL_EVENTO_FORM_STATE });
        setErrosDeValidacao({});
    };

    const selecionarEvento = (evento) => {
        if (modoEdicao) cancelarEdicao(); 
        
        setEventoSelecionado({ ...evento }); 
        setConvidados(null); 
        setErrorConvidados(null);
    };

    const handleSubmitEvento = (e) => {
        e.preventDefault();
        
        setErrosDeValidacao({}); 

        const isEdicao = !!formEvento.id;
        const url = isEdicao 
            ? `${API_URL}/eventos/${formEvento.id}/` 
            : `${API_URL}/eventos/`;
        const metodo = isEdicao ? 'patch' : 'post'; 
        
        let dadosParaEnviar = { ...formEvento }; 

        // CRÍTICO: Se for criação (POST), remove o 'id' para que o Back-end gere.
        if (!isEdicao) {
            delete dadosParaEnviar.id;
        }

        // Limpeza de dados nulos/indefinidos para evitar erro 400 'This field is required.'
        Object.keys(dadosParaEnviar).forEach(key => {
            if (dadosParaEnviar[key] === null || dadosParaEnviar[key] === undefined) {
                delete dadosParaEnviar[key];
            }
        });

        console.log(`Tentando ${isEdicao ? 'EDITAR' : 'CRIAR'} em ${url}. Dados:`, dadosParaEnviar);

        axios({
            method: metodo,
            url: url,
            data: dadosParaEnviar 
        })
        .then(response => {
            const eventoSalvo = response.data;
            
            setEventos(prev => {
                const updatedList = isEdicao 
                    ? prev.map(e => e.id === eventoSalvo.id ? eventoSalvo : e)
                    : [...prev, eventoSalvo];
                return updatedList.sort((a, b) => {
                    if (!a.data || !b.data) return 0;
                    return new Date(a.data) - new Date(b.data);
                });
            });
            
            setEventoSelecionado(eventoSalvo); 
            cancelarEdicao();
            alert("Evento salvo com sucesso!");
        })
        .catch(error => {
            console.error("ERRO COMPLETO DA API:", error);
            
            if (error.response && error.response.status === 400) {
                const errosRecebidos = error.response.data;
                setErrosDeValidacao(errosRecebidos);

                // Geração de mensagem de erro detalhada a partir do DRF
                let mensagemErro = "Falha de validação! Verifique os campos em vermelho.";
                if (typeof errosRecebidos === 'object') {
                    const primeiraChave = Object.keys(errosRecebidos)[0];
                    const primeiroErro = errosRecebidos[primeiraChave];
                    
                    if (Array.isArray(primeiroErro) && primeiroErro.length > 0) {
                         mensagemErro = `[${primeiraChave.toUpperCase()}]: ${primeiroErro[0]}`;
                    }
                }
                alert(`ERRO DE VALIDAÇÃO (Código 400): ${mensagemErro}`);

            } else if (error.response) {
                 alert(`Erro na comunicação com o servidor (${error.response.status}): ${error.response.statusText}. Verifique o console.`);
            } else {
                 alert(`Erro de Rede: O servidor pode estar fora do ar. Verifique o console.`);
            }
        });
    };

    // --- Renderização do Formulário de Eventos ---
    
    const renderFormularioEvento = () => (
        <div className="form-container" style={{ border: '1px solid #ddd', padding: '20px', borderRadius: '8px', marginBottom: '20px' }}>
            <h3 className="subtitulo">{formEvento.id ? 'Editar Evento' : 'Novo Evento'}</h3>
            <form onSubmit={handleSubmitEvento}>
                
                {/* Campo Nome */}
                <div className="form-group">
                    <label>Nome:</label>
                    <input type="text" name="nome" value={formEvento.nome} onChange={handleInputChange} required style={{ width: '100%' }} />
                    {errosDeValidacao.nome && <p className="error-message">{errosDeValidacao.nome[0]}</p>}
                </div>
                
                {/* Campo Data */}
                <div className="form-group">
                    <label>Data:</label>
                    <input type="date" name="data" value={formEvento.data} onChange={handleInputChange} required style={{ width: '100%' }} />
                    {errosDeValidacao.data && <p className="error-message">{errosDeValidacao.data[0]}</p>}
                </div>
                
                {/* Campo Local/Sala (Conflito) */}
                <div className="form-group">
                    <label>Local/Sala:</label>
                    <input type="text" name="local" value={formEvento.local} onChange={handleInputChange} required style={{ width: '100%' }} />
                    {errosDeValidacao.local && (
                        <p className="error-message" style={{ fontWeight: 'bold' }}>
                            {errosDeValidacao.local[0]}
                        </p>
                    )}
                </div>

                {/* Horários */}
                <div style={{ display: 'flex', gap: '20px' }}>
                    <div className="form-group flex-item">
                        <label>Início:</label>
                        <input type="time" name="hora_inicio" value={formEvento.hora_inicio} onChange={handleInputChange} required style={{ width: '100%' }} />
                        {errosDeValidacao.hora_inicio && <p className="error-message">{errosDeValidacao.hora_inicio[0]}</p>}
                    </div>
                    <div className="form-group flex-item">
                        <label>Fim:</label>
                        <input type="time" name="hora_fim" value={formEvento.hora_fim} onChange={handleInputChange} required style={{ width: '100%' }} />
                         {errosDeValidacao.hora_fim && <p className="error-message">{errosDeValidacao.hora_fim[0]}</p>}
                    </div>
                </div>
                
                {/* Botões de Ação */}
                <div style={{ marginTop: '20px' }}>
                    <button type="submit" className="botao ativo" style={{ marginRight: '10px' }}>
                        {formEvento.id ? 'Salvar Alterações' : 'Criar Evento'}
                    </button>
                    <button type="button" onClick={cancelarEdicao} className="botao inativo">
                        Cancelar
                    </button>
                </div>
                
                {/* Erros gerais (non_field_errors do DRF) */}
                {errosDeValidacao.non_field_errors && (
                    <p className="error-message" style={{ marginTop: '10px', fontWeight: 'bold' }}>
                        {errosDeValidacao.non_field_errors[0]}
                    </p>
                )}
            </form>
        </div>
    );


    // --- Renderização Principal ---

    return (
        <div className="container">
            <h1 className="titulo">Administração Flowork</h1>
            
            {/* -------------------- GESTÃO DE EVENTOS (Botão Novo Evento) -------------------- */}
            <div style={{ marginBottom: '20px', display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <h2 className="subtitulo">Eventos Disponíveis</h2>
                <button onClick={iniciarCriacao} className="botao ativo" disabled={modoEdicao}> 
                    + Novo Evento
                </button>
            </div>
            
            {errorEventos && <p className="info error-message" style={{ color: 'red' }}>{errorEventos}</p>}

            {/* Renderiza o Formulário quando estiver em modo de edição ou criação */}
            {modoEdicao && renderFormularioEvento()}
            
            {/* -------------------- LISTA DE EVENTOS -------------------- */}
            {/* Só mostra a lista se NÃO estiver em modo de edição */}
            {!modoEdicao && (
                <>
                    {loadingEventos ? (
                        <p className="info">Carregando eventos...</p>
                    ) : eventos.length > 0 ? (
                        <ul className="lista">
                            {eventos.map(e => (
                                <li key={e.id} style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '5px' }}>
                                    <button 
                                        onClick={() => selecionarEvento(e)} 
                                        className={`botao ${eventoSelecionado?.id === e.id ? 'active' : ''}`}
                                        style={{ flexGrow: 1, textAlign: 'left', marginRight: '10px' }}
                                    >
                                        {e.nome} - {e.local} ({e.data} {e.hora_inicio} às {e.hora_fim})
                                    </button>
                                    <button 
                                        onClick={() => iniciarEdicao(e)} 
                                        className="botao inativo"
                                        style={{ width: '80px', fontSize: '0.9em' }}
                                    >
                                        Editar
                                    </button>
                                </li>
                            ))}
                        </ul>
                    ) : (
                        <p className="info">Nenhum evento cadastrado no Back-end.</p>
                    )}
                </>
            )}

            {/* -------------------- VISUALIZAÇÃO DE CONVIDADOS -------------------- */}
            {eventoSelecionado && !modoEdicao && ( 
                <>
                    <h2 className="subtitulo" style={{ marginTop: '40px' }}>
                        Convidados do Evento: {eventoSelecionado.nome}
                    </h2>
                    
                    {loadingConvidados ? (
                        <p className="info">Carregando convidados...</p>
                    ) : errorConvidados ? (
                        <p className="info error-message" style={{ color: 'red' }}>{errorConvidados}</p>
                    ) : convidados === null ? (
                        null 
                    ) : convidados.length > 0 ? (
                        <> 
                            <div className="info">
                                Total de Convidados: **{convidados.length}** (Presentes: **{convidados.filter(c => c.presente).length}**)
                            </div>
                            <div className="grid">
                                {convidados.map(c => (
                                    <div key={c.id} className={`card ${c.presente ? 'presente' : 'ausente'}`}>
                                        <strong>{c.nome}</strong>
                                        <p>Status: **{c.presente ? 'Presente ✅' : 'Não Chegou ❌'}**</p>
                                        {c.presente && c.hora_chegada && (
                                            <small>Chegou às **{new Date(c.hora_chegada).toLocaleTimeString('pt-BR')}**</small>
                                        )}
                                    </div>
                                ))}
                            </div>
                        </>
                    ) : (
                        <p className="info">Nenhum convidado encontrado para o evento **{eventoSelecionado.nome}**.</p>
                    )}
                </>
            )}
        </div>
    );
}

export default Admin;