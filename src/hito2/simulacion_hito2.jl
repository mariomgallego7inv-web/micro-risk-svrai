using Random

# ==============================================================================
# 1. ESTRUCTURAS DEL ENTORNO, COMUNICACIÓN (FIPA) Y ARQUITECTURA BDI
# ==============================================================================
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
    dueno::Int                  # 0 = Neutral, 1..3 = ID del Agente
    tropas::Int
    valor_estrategico::Float64  # 1.0 base inicial, 2.0 territorio neutral
end

struct MensajeFIPA
    emisor::Int
    receptor::Int
    acto::Symbol                # :propose, :agree, :refuse
    tipo_pacto::Symbol          # :no_agresion, :ataque_conjunto
    objetivo::Int               # 0 si es :no_agresion, ID del 3er agente si es :ataque_conjunto
    turno::Int
end

struct Pacto
    agente_a::Int
    agente_b::Int
    tipo::Symbol                # :no_agresion, :ataque_conjunto
    objetivo::Int
    turno_fin::Int
end

mutable struct Creencias
    confianza::Dict{Int, Float64}           # T_ij in [0, 1] hacia cada vecino
    ataques_recibidos::Dict{Int, Int}       # Historial de agresiones sufridas por rival
    pactos_activos::Vector{Pacto}           # Acuerdos vigentes (máx. 1 por agente)
end

mutable struct AgenteBDI
    id::Int
    perfil::Symbol                          # :cooperativo, :oportunista, :rencoroso, :reactivo, :aleatorio
    creencias::Creencias
    deseos::Vector{Symbol}                  # [:control_territorial, :supervivencia]
    intencion_ataque::Union{Nothing, Tuple{Int, Int}}
    inbox::Vector{MensajeFIPA}
end

mutable struct MetricasPartida
    ganador_id::Int
    turnos::Int
    mensajes::Dict{Symbol, Int}             # Conteo de :propose, :agree, :refuse
    pactos_acordados::Int
    traiciones::Vector{Int}                 # Rupturas de pacto por agente [ag1, ag2, ag3]
    cumplimientos::Vector{Int}              # Turnos con pacto respetado por agente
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
    conf_inicial = perfil == :cooperativo ? 0.80 : (perfil == :oportunista ? 0.55 : 0.70)
    confianza = Dict(j => conf_inicial for j in vecinos)
    ataques = Dict(j => 0 for j in vecinos)
    creencias = Creencias(confianza, ataques, Pacto[])
    return AgenteBDI(id, perfil, creencias, [:control_territorial, :supervivencia], nothing, MensajeFIPA[])
end

# ==============================================================================
# 2. GESTIÓN DE PACTOS Y CREENCIAS
# ==============================================================================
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

# ==============================================================================
# 3. FASE DE NEGOCIACIÓN (Actos de habla FIPA: propose, agree, refuse)
# ==============================================================================
function generar_propuestas!(agentes::Vector{AgenteBDI}, mapa::Dict{Int, Territorio}, turno::Int, metricas::MetricasPartida, rng::AbstractRNG; verbose::Bool=false)
    fuerza = [count(t -> t.dueno == i, values(mapa)) * 3 + sum(t.tropas for t in values(mapa) if t.dueno == i; init=0) for i in 1:3]
    lider = argmax(fuerza)

    for ag in shuffle(rng, agentes)
        if ag.perfil in (:aleatorio, :reactivo)
            continue
        end
        any(t -> t.dueno == ag.id, values(mapa)) || continue
        # Máximo 1 pacto activo: si ya tiene aliado, no busca otro
        !isempty(ag.creencias.pactos_activos) && continue

        candidatos = [
            otro for otro in agentes
            if otro.id != ag.id &&
               any(t -> t.dueno == otro.id, values(mapa)) &&
               isempty(otro.creencias.pactos_activos)
        ]

        for otro in shuffle(rng, candidatos)
            conf = ag.creencias.confianza[otro.id]
            umbral_propuesta = ag.perfil == :cooperativo ? 0.45 : (ag.perfil == :oportunista ? 0.30 : 0.40)

            if conf >= umbral_propuesta
                tercero = first([k for k in 1:3 if k != ag.id && k != otro.id])
                if lider == tercero && fuerza[tercero] > fuerza[ag.id] && ag.creencias.confianza[tercero] < 0.65
                    msg = MensajeFIPA(ag.id, otro.id, :propose, :ataque_conjunto, tercero, turno)
                    push!(otro.inbox, msg)
                    metricas.mensajes[:propose] += 1
                    verbose && println("   [FIPA] Ag.$(ag.id) ($(ag.perfil)) -> PROPOSE a Ag.$(otro.id): :ataque_conjunto contra Ag.$(tercero)")
                    break
                elseif fuerza[ag.id] <= fuerza[otro.id] || ag.perfil in (:cooperativo, :oportunista)
                    msg = MensajeFIPA(ag.id, otro.id, :propose, :no_agresion, 0, turno)
                    push!(otro.inbox, msg)
                    metricas.mensajes[:propose] += 1
                    verbose && println("   [FIPA] Ag.$(ag.id) ($(ag.perfil)) -> PROPOSE a Ag.$(otro.id): :no_agresion")
                    break
                end
            end
        end
    end
end

function procesar_inbox!(agentes::Vector{AgenteBDI}, turno::Int, metricas::MetricasPartida; verbose::Bool=false)
    for receptor in agentes
        while !isempty(receptor.inbox)
            msg = popfirst!(receptor.inbox)
            msg.acto != :propose && continue
            emisor = agentes[msg.emisor]

            if receptor.perfil in (:aleatorio, :reactivo)
                metricas.mensajes[:refuse] += 1
                continue
            end

            # Restricción de máximo 1 pacto activo para ambas partes
            if !isempty(receptor.creencias.pactos_activos) || !isempty(emisor.creencias.pactos_activos)
                metricas.mensajes[:refuse] += 1
                verbose && println("   [FIPA] Ag.$(receptor.id) ($(receptor.perfil)) -> REFUSE a Ag.$(emisor.id) (Ya existe pacto activo)")
                continue
            end

            conf = receptor.creencias.confianza[emisor.id]
            aceptar = false

            if receptor.perfil == :cooperativo
                aceptar = (conf >= 0.45)
            elseif receptor.perfil == :rencoroso
                aceptar = (conf >= 0.45)
            elseif receptor.perfil == :oportunista
                aceptar = (conf >= 0.25)
            end

            if aceptar
                metricas.mensajes[:agree] += 1
                metricas.pactos_acordados += 1
                nuevo_pacto = Pacto(emisor.id, receptor.id, msg.tipo_pacto, msg.objetivo, turno + 2)
                push!(emisor.creencias.pactos_activos, nuevo_pacto)
                push!(receptor.creencias.pactos_activos, nuevo_pacto)
                verbose && println("   [FIPA] Ag.$(receptor.id) ($(receptor.perfil)) -> AGREE a Ag.$(emisor.id) ($(msg.tipo_pacto), hasta turno $(turno + 2))")
            else
                metricas.mensajes[:refuse] += 1
                verbose && println("   [FIPA] Ag.$(receptor.id) ($(receptor.perfil)) -> REFUSE a Ag.$(emisor.id) (Confianza=$(round(conf, digits=2)))")
            end
        end
    end
end

# ==============================================================================
# 4. FUNCIÓN DE UTILIDAD Y DECISIÓN BDI (Tema 2 + Tema 5)
# ==============================================================================
function acciones_posibles(ag::AgenteBDI, mapa::Dict{Int, Territorio})
    acciones = Tuple{Int, Int}[]
    for (id_orig, t_orig) in mapa
        if t_orig.dueno == ag.id && t_orig.tropas > 1
            for id_dest in ADYACENCIA[id_orig]
                if mapa[id_dest].dueno != ag.id
                    push!(acciones, (id_orig, id_dest))
                end
            end
        end
    end
    return acciones
end

function calcular_utilidad_bdi(ag::AgenteBDI, orig::Territorio, dest::Territorio, mapa::Dict{Int, Territorio})
    t_atacantes = orig.tropas - 1
    t_defensoras = dest.tropas
    victima_id = dest.dueno

    prob_victoria = t_atacantes / (t_atacantes + t_defensoras)
    ventaja_militar = (t_atacantes - t_defensoras) * 2.0
    bonus_nodo = dest.valor_estrategico * 3.0 + (victima_id == 0 ? 2.0 : 0.0)

    # Amenaza de vecinos externos
    amenaza_vecinos = 0.0
    for id_vec in ADYACENCIA[orig.id]
        vecino = mapa[id_vec]
        if id_vec != dest.id && vecino.dueno != 0 && vecino.dueno != ag.id
            factor_riesgo = tiene_pacto_con(ag, vecino.dueno) !== nothing ? 0.15 : 0.5
            amenaza_vecinos += vecino.tropas * factor_riesgo
        end
    end

    # Término de Teoría de Juegos y Roles (Tema 5)
    modificador_diplomatico = 0.0
    if victima_id != 0
        pacto = tiene_pacto_con(ag, victima_id)
        if pacto !== nothing
            if ag.perfil == :cooperativo
                modificador_diplomatico = -1000.0
            elseif ag.perfil == :oportunista
                # Sin freno moral: si el aliado tiene un nodo estratégico valioso, incentiva la traición
                modificador_diplomatico = dest.valor_estrategico >= 2.0 ? 1.5 : 0.0
            elseif ag.perfil == :rencoroso
                modificador_diplomatico = ag.creencias.confianza[victima_id] >= 0.4 ? -1000.0 : 0.0
            end
        else
            if objetivo_ataque_conjunto(ag, victima_id)
                modificador_diplomatico += 6.0
            end
            if ag.perfil == :rencoroso && ag.creencias.confianza[victima_id] == 0.0
                modificador_diplomatico += 4.0
            end
        end
    end

    return (prob_victoria * bonus_nodo) + ventaja_militar - amenaza_vecinos + modificador_diplomatico
end

function decidir_accion_bdi!(ag::AgenteBDI, mapa::Dict{Int, Territorio}, rng::AbstractRNG)
    opciones = acciones_posibles(ag, mapa)
    if isempty(opciones)
        ag.intencion_ataque = nothing
        return
    end

    if ag.perfil == :aleatorio
        ag.intencion_ataque = rand(rng) < 0.25 ? nothing : rand(rng, opciones)
    elseif ag.perfil == :reactivo
        mejor_op = nothing
        min_tropas = Inf
        for (id_o, id_d) in opciones
            if (mapa[id_o].tropas - 1) >= mapa[id_d].tropas && mapa[id_d].tropas < min_tropas
                min_tropas = mapa[id_d].tropas
                mejor_op = (id_o, id_d)
            end
        end
        ag.intencion_ataque = mejor_op
    else
        mejor_u = 1.5
        mejor_op = nothing
        for (id_o, id_d) in opciones
            u = calcular_utilidad_bdi(ag, mapa[id_o], mapa[id_d], mapa)
            if u > mejor_u
                mejor_u = u
                mejor_op = (id_o, id_d)
            end
        end
        ag.intencion_ataque = mejor_op
    end
end

# ==============================================================================
# 5. COMBATE Y ACTUALIZACIÓN DE CREENCIAS DE CONFIANZA
# ==============================================================================
function actualizar_confianza_tras_ataque!(atacante::AgenteBDI, victima::AgenteBDI, agentes::Vector{AgenteBDI}, metricas::MetricasPartida; verbose::Bool=false)
    pacto = tiene_pacto_con(atacante, victima.id)
    victima.creencias.ataques_recibidos[atacante.id] += 1

    if pacto !== nothing
        metricas.traiciones[atacante.id] += 1
        filter!(p -> p != pacto, atacante.creencias.pactos_activos)
        filter!(p -> p != pacto, victima.creencias.pactos_activos)

        victima.creencias.confianza[atacante.id] = 0.0
        for tercer in agentes
            if tercer.id != atacante.id && tercer.id != victima.id
                tercer.creencias.confianza[atacante.id] = max(0.0, tercer.creencias.confianza[atacante.id] - 0.25)
            end
        end
        verbose && println("   [¡TRAICIÓN!] Ag.$(atacante.id) ($(atacante.perfil)) rompe pacto con Ag.$(victima.id) ($(victima.perfil)). Confianza T_$(victima.id)$(atacante.id) -> 0.0")
    else
        if victima.perfil == :rencoroso
            victima.creencias.confianza[atacante.id] = 0.0
        else
            victima.creencias.confianza[atacante.id] = max(0.0, victima.creencias.confianza[atacante.id] - 0.35)
        end
    end
end

function resolver_combate!(orig::Territorio, dest::Territorio, rng::AbstractRNG; verbose::Bool=false)
    t_A = orig.tropas - 1
    t_D = dest.tropas
    prob_ganar = t_A / (t_A + t_D)
    tirada = rand(rng)

    orig.tropas = 1

    if tirada <= prob_ganar
        sobrevivientes = max(1, t_A - div(t_D, 2))
        verbose && println("   [Combate] Nodo $(orig.id) (Ag.$(orig.dueno), $(t_A) tr) -> Nodo $(dest.id) (Ag.$(dest.dueno), $(t_D) tr) | P=$(round(prob_ganar, digits=2)) => ¡GANA ATACANTE! (Quedan $(sobrevivientes) tr)")
        dest.dueno = orig.dueno
        dest.tropas = sobrevivientes
    else
        sobrevivientes = max(1, t_D - div(t_A, 2))
        verbose && println("   [Combate] Nodo $(orig.id) (Ag.$(orig.dueno), $(t_A) tr) -> Nodo $(dest.id) (Ag.$(dest.dueno), $(t_D) tr) | P=$(round(prob_ganar, digits=2)) => DEFIENDE NODO $(dest.id) (Quedan $(sobrevivientes) tr)")
        dest.tropas = sobrevivientes
    end
end

# ==============================================================================
# 6. BUCLE PRINCIPAL DE SIMULACIÓN (3 Fases por Turno)
# ==============================================================================
function simular_partida_bdi(perfiles::Vector{Symbol}; semilla::Int=42, max_ticks::Int=60, verbose::Bool=false)
    rng = MersenneTwister(semilla)
    mapa = inicializar_mapa()
    agentes = [crear_agente(i, perfiles[i]) for i in 1:3]
    metricas = MetricasPartida(0, max_ticks, Dict(:propose => 0, :agree => 0, :refuse => 0), 0, [0, 0, 0], [0, 0, 0])

    for turno in 1:max_ticks
        verbose && println("\n--- TURNO $(turno) ---")
        limpiar_pactos_caducados!(agentes, turno)

        # FASE 1: Refuerzo de territorios
        for t in values(mapa)
            if t.dueno != 0
                t.tropas += 1
            end
        end

        # FASE 2: Negociación (Protocolo FIPA)
        generar_propuestas!(agentes, mapa, turno, metricas, rng; verbose=verbose)
        procesar_inbox!(agentes, turno, metricas; verbose=verbose)

        # FASE 3: Acción (Intenciones y Combate)
        orden = shuffle(rng, [1, 2, 3])
        for id_ag in orden
            ag = agentes[id_ag]
            any(t -> t.dueno == ag.id, values(mapa)) || continue

            decidir_accion_bdi!(ag, mapa, rng)
            if ag.intencion_ataque !== nothing
                id_o, id_d = ag.intencion_ataque
                if mapa[id_o].dueno == ag.id && mapa[id_o].tropas > 1 && mapa[id_d].dueno != ag.id
                    victima_id = mapa[id_d].dueno
                    if victima_id != 0
                        actualizar_confianza_tras_ataque!(ag, agentes[victima_id], agentes, metricas; verbose=verbose)
                    end
                    resolver_combate!(mapa[id_o], mapa[id_d], rng; verbose=verbose)
                end
            else
                verbose && println("   [Acción] Ag.$(ag.id) ($(ag.perfil)) mantiene posición.")
            end
        end

        # Refuerzo positivo de confianza si se respetaron los pactos durante el turno
        for ag in agentes
            if !isempty(ag.creencias.pactos_activos)
                metricas.cumplimientos[ag.id] += 1
                for p in ag.creencias.pactos_activos
                    socio_id = p.agente_a == ag.id ? p.agente_b : p.agente_a
                    ag.creencias.confianza[socio_id] = min(1.0, ag.creencias.confianza[socio_id] + 0.05)
                end
            end
        end

        # Comprobar victoria total
        for id_ag in 1:3
            if all(t -> t.dueno == id_ag, values(mapa))
                metricas.ganador_id = id_ag
                metricas.turnos = turno
                verbose && println("\n¡VICTORIA TOTAL de Ag.$(id_ag) ($(agentes[id_ag].perfil)) en el turno $(turno)!")
                return metricas
            end
        end
    end

    puntos = [count(t -> t.dueno == i, values(mapa)) * 100 + sum(t.tropas for t in values(mapa) if t.dueno == i; init=0) for i in 1:3]
    metricas.ganador_id = argmax(puntos)
    metricas.turnos = max_ticks
    verbose && println("\nFin por límite de turnos ($(max_ticks)). Ganador por dominio: Ag.$(metricas.ganador_id) ($(agentes[metricas.ganador_id].perfil)).")
    return metricas
end

# ==============================================================================
# 7. EJECUCIÓN DE PRUEBA Y TORNEO ESCENARIO MIXTO (HITO 2)
# ==============================================================================
function main()
    println("==================================================================")
    println("DEMOSTRACIÓN HITO 2: NEGOCIACIÓN, CONFIANZA Y TRAICIÓN (Semilla=7)")
    println("Ag.1: :cooperativo | Ag.2: :oportunista | Ag.3: :rencoroso")
    println("==================================================================")
    simular_partida_bdi([:cooperativo, :oportunista, :rencoroso]; semilla=7, max_ticks=20, verbose=true)

    println("\n==================================================================")
    println("TORNEO MONTE CARLO ESCENARIO MIXTO BDI (300 Partidas)")
    println("==================================================================")
    n_partidas = 300
    perfiles = [:cooperativo, :oportunista, :rencoroso]
    victorias = Dict(p => 0 for p in perfiles)
    traiciones_totales = Dict(p => 0 for p in perfiles)
    cumplimientos_totales = Dict(p => 0 for p in perfiles)
    total_propose, total_agree, total_refuse, suma_turnos = 0, 0, 0, 0

    for s in 1:n_partidas
        perm = circshift(perfiles, s)
        m = simular_partida_bdi(perm; semilla=s, max_ticks=60, verbose=false)
        victorias[perm[m.ganador_id]] += 1
        suma_turnos += m.turnos
        total_propose += m.mensajes[:propose]
        total_agree += m.mensajes[:agree]
        total_refuse += m.mensajes[:refuse]
        for i in 1:3
            traiciones_totales[perm[i]] += m.traiciones[i]
            cumplimientos_totales[perm[i]] += m.cumplimientos[i]
        end
    end

    for p in perfiles
        porc = round((victorias[p] / n_partidas) * 100, digits=1)
        println(" - Perfil $(rpad(p, 12)): $(victorias[p]) victorias ($porc %) | Traiciones: $(traiciones_totales[p]) | Turnos pacto cumplido: $(cumplimientos_totales[p])")
    end
    println("\nEstadísticas de Comunicación (Media por partida):")
    println(" - PROPOSE: $(round(total_propose / n_partidas, digits=1)) | AGREE: $(round(total_agree / n_partidas, digits=1)) | REFUSE: $(round(total_refuse / n_partidas, digits=1))")
    println(" - Duración media: $(round(suma_turnos / n_partidas, digits=1)) turnos.")
end

main()