using Random

# ==============================================================================
# 1. DEFINICIÓN DEL ENTORNO (Grafo simétrico de 6 nodos)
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
    valor_estrategico::Float64  # Importancia del nodo (1.0 base, 2.0 expansión)
end

mutable struct AgenteMVP
    id::Int
    tipo::Symbol                # :aleatorio, :reactivo, :utilidad
    intencion_ataque::Union{Nothing, Tuple{Int, Int}}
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

# ==============================================================================
# 2. PERCEPCIÓN Y DECISIÓN
# ==============================================================================
function acciones_posibles(ag::AgenteMVP, mapa::Dict{Int, Territorio})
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

function calcular_utilidad(ag::AgenteMVP, orig::Territorio, dest::Territorio, mapa::Dict{Int, Territorio})
    t_atacantes = orig.tropas - 1
    t_defensoras = dest.tropas

    prob_victoria = t_atacantes / (t_atacantes + t_defensoras)
    ventaja_militar = (t_atacantes - t_defensoras) * 2.0
    bonus_nodo = dest.valor_estrategico * 3.0 + (dest.dueno == 0 ? 2.0 : 0.0)

    amenaza_vecinos = 0.0
    for id_vec in ADYACENCIA[orig.id]
        vecino = mapa[id_vec]
        if id_vec != dest.id && vecino.dueno != 0 && vecino.dueno != ag.id
            amenaza_vecinos += vecino.tropas * 0.5
        end
    end

    return (prob_victoria * bonus_nodo) + ventaja_militar - amenaza_vecinos
end

function decidir_accion!(ag::AgenteMVP, mapa::Dict{Int, Territorio}, rng::AbstractRNG)
    opciones = acciones_posibles(ag, mapa)
    if isempty(opciones)
        ag.intencion_ataque = nothing
        return
    end

    if ag.tipo == :aleatorio
        ag.intencion_ataque = rand(rng) < 0.25 ? nothing : rand(rng, opciones)

    elseif ag.tipo == :reactivo
        mejor_op = nothing
        min_tropas_enemigas = Inf
        for (id_o, id_d) in opciones
            t_ataque = mapa[id_o].tropas - 1
            t_defensa = mapa[id_d].tropas
            if t_ataque >= t_defensa && t_defensa < min_tropas_enemigas
                min_tropas_enemigas = t_defensa
                mejor_op = (id_o, id_d)
            end
        end
        ag.intencion_ataque = mejor_op

    elseif ag.tipo == :utilidad
        mejor_u = 1.5
        mejor_op = nothing
        for (id_o, id_d) in opciones
            u = calcular_utilidad(ag, mapa[id_o], mapa[id_d], mapa)
            if u > mejor_u
                mejor_u = u
                mejor_op = (id_o, id_d)
            end
        end
        ag.intencion_ataque = mejor_op
    end
end

# ==============================================================================
# 3. DINÁMICA DE TURNOS Y COMBATE
# ==============================================================================
function resolver_combate!(orig::Territorio, dest::Territorio, rng::AbstractRNG; verbose::Bool=false)
    t_A = orig.tropas - 1
    t_D = dest.tropas
    prob_ganar = t_A / (t_A + t_D)
    tirada = rand(rng)

    orig.tropas = 1

    if tirada <= prob_ganar
        sobrevivientes = max(1, t_A - div(t_D, 2))
        verbose && println("   [Combate] Nodo $(orig.id) (Ag.$(orig.dueno), $t_A tr) -> Nodo $(dest.id) (Ag.$(dest.dueno), $t_D tr) | P=$(round(prob_ganar, digits=2)), rand=$(round(tirada, digits=2)) => ¡GANA ATACANTE! (Quedan $sobrevivientes tr)")
        dest.dueno = orig.dueno
        dest.tropas = sobrevivientes
    else
        sobrevivientes = max(1, t_D - div(t_A, 2))
        verbose && println("   [Combate] Nodo $(orig.id) (Ag.$(orig.dueno), $t_A tr) -> Nodo $(dest.id) (Ag.$(dest.dueno), $t_D tr) | P=$(round(prob_ganar, digits=2)), rand=$(round(tirada, digits=2)) => DEFIENDE NODO $(dest.id) (Quedan $sobrevivientes tr)")
        dest.tropas = sobrevivientes
    end
end

function simular_partida_mvp(tipos_agentes::Vector{Symbol}; semilla::Int=42, max_ticks::Int=50, verbose::Bool=false)
    rng = MersenneTwister(semilla)
    mapa = inicializar_mapa()
    agentes = [AgenteMVP(i, tipos_agentes[i], nothing) for i in 1:3]

    for turno in 1:max_ticks
        verbose && println("\n--- TURNO $(turno) ---")

        # Fase 1: Refuerzo automático
        for t in values(mapa)
            if t.dueno != 0
                t.tropas += 1
            end
        end

        # Fase 3: Acción
        orden = shuffle(rng, [1, 2, 3])
        for id_ag in orden
            ag = agentes[id_ag]
            any(t -> t.dueno == ag.id, values(mapa)) || continue

            decidir_accion!(ag, mapa, rng)
            if ag.intencion_ataque !== nothing
                id_o, id_d = ag.intencion_ataque
                if mapa[id_o].dueno == ag.id && mapa[id_o].tropas > 1 && mapa[id_d].dueno != ag.id
                    resolver_combate!(mapa[id_o], mapa[id_d], rng; verbose=verbose)
                end
            else
                verbose && println("   [Acción] Agente $(ag.id) ($(ag.tipo)) decide mantener posición.")
            end
        end

        # Victoria total
        for id_ag in 1:3
            if all(t -> t.dueno == id_ag, values(mapa))
                # AQUÍ ESTABA LA TRAMPA: $(turno) entre paréntesis para que no lea la exclamación final
                verbose && println("\n¡VICTORIA TOTAL del Agente $id_ag ($(agentes[id_ag].tipo)) en el turno $(turno)!")
                return id_ag, turno
            end
        end
    end

    puntos = [count(t -> t.dueno == i, values(mapa)) * 100 + sum(t.tropas for t in values(mapa) if t.dueno == i; init=0) for i in 1:3]
    ganador = argmax(puntos)
    verbose && println("\nFin por límite de turnos ($max_ticks). Ganador por dominio: Agente $ganador ($(agentes[ganador].tipo)).")
    return ganador, max_ticks
end

# ==============================================================================
# 4. EJECUCIÓN Y TORNEO MONTE CARLO
# ==============================================================================
function main()
    println("==========================================================")
    println("DEMOSTRACIÓN DE 1 PARTIDA PASO A PASO (Semilla = 1)")
    println("Agente 1: :aleatorio | Agente 2: :reactivo | Agente 3: :utilidad")
    println("==========================================================")
    simular_partida_mvp([:aleatorio, :reactivo, :utilidad]; semilla=1, max_ticks=15, verbose=true)

    println("\n==========================================================")
    println("TORNEO MONTE CARLO HITO 1 (300 Partidas)")
    println("==========================================================")
    
    n_partidas = 300
    roles = [:aleatorio, :reactivo, :utilidad]
    victorias = Dict(:aleatorio => 0, :reactivo => 0, :utilidad => 0)
    suma_ticks = 0

    for s in 1:n_partidas
        perm = circshift(roles, s)
        ganador_id, t_partida = simular_partida_mvp(perm; semilla=s, max_ticks=60, verbose=false)
        rol_ganador = perm[ganador_id]
        victorias[rol_ganador] += 1
        suma_ticks += t_partida
    end

    for r in roles
        porc = round((victorias[r] / n_partidas) * 100, digits=1)
        println(" - Perfil $(rpad(r, 10)): $(victorias[r]) victorias ($porc %)")
    end
    println("Duración media de partida: $(round(suma_ticks / n_partidas, digits=1)) turnos.")
end

main()