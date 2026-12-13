# Estructuras BDI (Creencias, Deseos, Intenciones), entorno y tipos FIPA.
const ADYACENCIA = Dict(
    1 => [2, 3, 4, 6],
    2 => [1, 3, 4, 5],
    3 => [1, 2, 5, 6],
    4 => [1, 2, 5, 6],
    5 => [2, 3, 4, 6],
    6 => [1, 3, 4, 5]
)

mutable struct Territorio
    id::Int
    dueno::Int                  
    tropas::Int
    valor_estrategico::Float64  
end

struct MensajeFIPA
    emisor::Int
    receptor::Int
    acto::Symbol                # propose, agree, refuse
    tipo_pacto::Symbol          # no_agresion, ataque_conjunto
    objetivo::Int               # 0 si es no_agresion, ID del 3er agente si es ataque_conjunto
    turno::Int
end

struct Pacto
    agente_a::Int
    agente_b::Int
    tipo::Symbol                # no_agresion, ataque_conjunto
    objetivo::Int
    turno_fin::Int
end

mutable struct Creencias
    confianza::Dict{Int, Float64}           # T_ij [0, 1] hacia cada vecino
    ataques_recibidos::Dict{Int, Int}       # Historial de agresiones sufridas por rival
    pactos_activos::Vector{Pacto}           # Acuerdos vigentes (máx. 1 por agente)
end

mutable struct AgenteBDI
    id::Int
    perfil::Symbol                          # cooperativo, oportunista, rencoroso, utilidad, reactivo, aleatorio
    creencias::Creencias
    deseos::Vector{Symbol}                  # Prioridad dinámica entre :control_territorial y :supervivencia
    intencion_ataque::Union{Nothing, Tuple{Int, Int}}
    inbox::Vector{MensajeFIPA}
end

mutable struct MetricasPartida
    ganador_id::Int
    turnos::Int
    turnos_supervivencia::Vector{Int}       # Turnos completos sobrevividos por agente [ag1, ag2, ag3]
    mensajes::Dict{Symbol, Int}             # Conteo de propose, agree, refuse
    pactos_acordados::Int
    traiciones::Vector{Int}                 # Rupturas de pacto por agente [ag1, ag2, ag3]
    cumplimientos::Vector{Int}              # Turnos con pacto respetado por agente
    utilidad_acumulada::Vector{Float64}     # Utilidad total obtenida por agente [ag1, ag2, ag3]
end

function inicializar_mapa()
    mapa = Dict{Int, Territorio}()
    for i in 1:3
        mapa[i] = Territorio(i, i, 5, 1.0)
    end
    for i in 4:6
        mapa[i] = Territorio(i, 0, 2, 2.0)
    end
    return mapa
end

function crear_agente(id::Int, perfil::Symbol)
    vecinos = [j for j in 1:3 if j != id]
    conf_inicial = if perfil == :cooperativo
        0.80
    elseif perfil == :oportunista
        0.55
    elseif perfil == :rencoroso
        0.70
    else
        0.0
    end
    confianza = Dict(j => conf_inicial for j in vecinos)
    ataques = Dict(j => 0 for j in vecinos)
    creencias = Creencias(confianza, ataques, Pacto[])
    return AgenteBDI(id, perfil, creencias, [:control_territorial, :supervivencia], nothing, MensajeFIPA[])
end

esta_vivo(ag_id::Int, mapa::Dict{Int, Territorio}) = any(t -> t.dueno == ag_id, values(mapa))

function tiene_pacto_con(ag::AgenteBDI, otro_id::Int)
    for p in ag.creencias.pactos_activos
        if (p.agente_a == ag.id && p.agente_b == otro_id) || (p.agente_b == ag.id && p.agente_a == otro_id)
            return p
        end
    end
    return nothing
end

function objetivo_ataque_conjunto(ag::AgenteBDI, victima_id::Int)
    for p in ag.creencias.pactos_activos
        if p.tipo == :ataque_conjunto && p.objetivo == victima_id
            return true
        end
    end
    return false
end

function limpiar_pactos_caducados!(agentes::Vector{AgenteBDI}, turno_actual::Int)
    for ag in agentes
        filter!(p -> p.turno_fin >= turno_actual, ag.creencias.pactos_activos)
    end
end