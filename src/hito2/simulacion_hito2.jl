# Simulación por turnos (3 fases) y torneo Monte Carlo mixto.

using Random

include("bdi_tipos.jl")
include("comunicacion_fipa.jl")
include("roles_utilidad.jl")

function simular_partida_bdi(perfiles::Vector{Symbol}; semilla::Int=42, max_ticks::Int=60, verbose::Bool=false, penalizacion_oportunista::Float64=-1.5)
    rng = MersenneTwister(semilla)
    mapa = inicializar_mapa()
    agentes = [crear_agente(i, perfiles[i]) for i in 1:3]
    metricas = MetricasPartida(
        0,
        max_ticks,
        [0, 0, 0],
        Dict(:propose => 0, :agree => 0, :refuse => 0),
        0,
        [0, 0, 0],
        [0, 0, 0],
        [0.0, 0.0, 0.0]
    )

    for turno in 1:max_ticks
        verbose && println("\n--- TURNO $(turno) ---")
        limpiar_pactos_caducados!(agentes, turno)

        # FASE 1: Refuerzo de territorios
        for t in values(mapa)
            if t.dueno != 0
                t.tropas += 1
            end
        end

        # Actualización de deseos BDI según estado actual del grafo
        for ag in agentes
            esta_vivo(ag.id, mapa) && actualizar_deseos!(ag, mapa)
        end

        # FASE 2: Negociación (Protocolo FIPA por bandejas de entrada locales)
        fase_negociacion!(agentes, mapa, turno, metricas, rng; verbose=verbose)

        # FASE 3: Acción (Intenciones y Combate)
        orden = shuffle(rng, [1, 2, 3])
        for id_ag in orden
            ag = agentes[id_ag]
            esta_vivo(ag.id, mapa) || continue

            actualizar_deseos!(ag, mapa)
            u_elegida = decidir_accion_bdi!(ag, mapa, rng; penalizacion_oportunista=penalizacion_oportunista)
            metricas.utilidad_acumulada[ag.id] += u_elegida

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
            if esta_vivo(ag.id, mapa) && !isempty(ag.creencias.pactos_activos)
                metricas.cumplimientos[ag.id] += 1
                for p in ag.creencias.pactos_activos
                    socio_id = p.agente_a == ag.id ? p.agente_b : p.agente_a
                    ag.creencias.confianza[socio_id] = min(1.0, ag.creencias.confianza[socio_id] + 0.05)
                end
            end
        end

        # Registro de supervivencia del turno
        for ag in agentes
            if esta_vivo(ag.id, mapa)
                metricas.turnos_supervivencia[ag.id] += 1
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
    supervivencia_total = Dict(p => 0 for p in perfiles)
    traiciones_totales = Dict(p => 0 for p in perfiles)
    cumplimientos_totales = Dict(p => 0 for p in perfiles)
    utilidad_total = Dict(p => 0.0 for p in perfiles)
    total_propose, total_agree, total_refuse, total_pactos, suma_turnos = 0, 0, 0, 0, 0

    for s in 1:n_partidas
        perm = circshift(perfiles, s)
        m = simular_partida_bdi(perm; semilla=s, max_ticks=60, verbose=false)
        victorias[perm[m.ganador_id]] += 1
        suma_turnos += m.turnos
        total_propose += m.mensajes[:propose]
        total_agree += m.mensajes[:agree]
        total_refuse += m.mensajes[:refuse]
        total_pactos += m.pactos_acordados
        for i in 1:3
            supervivencia_total[perm[i]] += m.turnos_supervivencia[i]
            traiciones_totales[perm[i]] += m.traiciones[i]
            cumplimientos_totales[perm[i]] += m.cumplimientos[i]
            utilidad_total[perm[i]] += m.utilidad_acumulada[i]
        end
    end

    for p in perfiles
        porc = round((victorias[p] / n_partidas) * 100, digits=1)
        surv = round(supervivencia_total[p] / n_partidas, digits=1)
        u_med = round(utilidad_total[p] / n_partidas, digits=1)
        println(" - Perfil $(rpad(p, 12)): $(victorias[p]) victorias ($porc %) | Superv. media: $(surv) t | Traiciones: $(traiciones_totales[p]) | Cumplimientos: $(cumplimientos_totales[p]) | Utilidad media: $(u_med)")
    end

    total_traiciones = sum(values(traiciones_totales))
    tasa_aceptacion = total_propose > 0 ? round((total_agree / total_propose) * 100, digits=1) : 0.0
    tasa_fidelidad = total_pactos > 0 ? round(((total_pactos - total_traiciones) / total_pactos) * 100, digits=1) : 0.0

    println("\nEstadísticas de Comunicación y Alianzas (Media por partida):")
    println(" - PROPOSE: $(round(total_propose / n_partidas, digits=1)) | AGREE: $(round(total_agree / n_partidas, digits=1)) | REFUSE: $(round(total_refuse / n_partidas, digits=1)) (Aceptación: $(tasa_aceptacion) %)")
    println(" - Pactos acordados: $(round(total_pactos / n_partidas, digits=1)) | Pactos sin traición: $(tasa_fidelidad) %")
    println(" - Duración media: $(round(suma_turnos / n_partidas, digits=1)) turnos.")
end

if !@isdefined(MODO_LIBRERIA)
    main()
end
