# Utilidad BDI, roles estratégicos (:cooperativo, :oportunista, :rencoroso),
# gestión de deseos y actualización de confianza T_ij.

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

function actualizar_deseos!(ag::AgenteBDI, mapa::Dict{Int, Territorio})
    propios = [t for t in values(mapa) if t.dueno == ag.id]
    isempty(propios) && return

    n_terr = length(propios)
    tropas_propias = sum(t.tropas for t in propios)
    max_amenaza = 0
    for t in propios
        for id_vec in ADYACENCIA[t.id]
            vecino = mapa[id_vec]
            if vecino.dueno != 0 && vecino.dueno != ag.id && tiene_pacto_con(ag, vecino.dueno) === nothing
                max_amenaza = max(max_amenaza, vecino.tropas)
            end
        end
    end

    # Si solo controla un territorio y está en situación vulnerable, prioriza :supervivencia
    if n_terr == 1 && (tropas_propias <= 4 || max_amenaza > tropas_propias)
        ag.deseos = [:supervivencia, :control_territorial]
    else
        ag.deseos = [:control_territorial, :supervivencia]
    end
end

function calcular_utilidad_bdi(ag::AgenteBDI, orig::Territorio, dest::Territorio, mapa::Dict{Int, Territorio}; penalizacion_oportunista::Float64=-1.5)
    t_atacantes = orig.tropas - 1
    t_defensoras = dest.tropas
    victima_id = dest.dueno
    en_supervivencia = first(ag.deseos) == :supervivencia

    prob_victoria = t_atacantes / (t_atacantes + t_defensoras)
    ventaja_militar = (t_atacantes - t_defensoras) * 2.0
    bonus_nodo = dest.valor_estrategico * 3.0 + (victima_id == 0 ? 2.0 : 0.0)

    # Calcula la amenaza de los vecinos
    peso_riesgo_base = en_supervivencia ? 0.60 : 0.50
    amenaza_vecinos = 0.0
    for id_vec in ADYACENCIA[orig.id]
        vecino = mapa[id_vec]
        if id_vec != dest.id && vecino.dueno != 0 && vecino.dueno != ag.id
            factor_riesgo = tiene_pacto_con(ag, vecino.dueno) !== nothing ? 0.15 : peso_riesgo_base
            amenaza_vecinos += vecino.tropas * factor_riesgo
        end
    end

    modificador_diplomatico = 0.0
    if victima_id != 0
        pacto = tiene_pacto_con(ag, victima_id)
        if pacto !== nothing
            if ag.perfil == :cooperativo
                # Jugador leal: penalización muy grande por romper un pacto (nunca lo hará)
                modificador_diplomatico = -1000.0
            elseif ag.perfil == :oportunista
                # Traidor: penalización pequeña por romper un pacto; si le merece la pena, traicionará
                modificador_diplomatico = penalizacion_oportunista
            elseif ag.perfil == :rencoroso
                # Coopera mientras no haya sido atacado y mantenga confianza
                if ag.creencias.ataques_recibidos[victima_id] == 0 && ag.creencias.confianza[victima_id] >= 0.4
                    modificador_diplomatico = -1000.0
                else
                    modificador_diplomatico = 0.0
                end
            end
        else
            if objetivo_ataque_conjunto(ag, victima_id)
                modificador_diplomatico += 6.0
            end
            if ag.perfil == :rencoroso && (ag.creencias.confianza[victima_id] == 0.0 || ag.creencias.ataques_recibidos[victima_id] > 0)
                modificador_diplomatico += 4.0
            end
        end
    end

    return (prob_victoria * bonus_nodo) + ventaja_militar - amenaza_vecinos + modificador_diplomatico
end

function decidir_accion_bdi!(ag::AgenteBDI, mapa::Dict{Int, Territorio}, rng::AbstractRNG; penalizacion_oportunista::Float64=-1.5)
    opciones = acciones_posibles(ag, mapa)
    if isempty(opciones)
        ag.intencion_ataque = nothing
        return 0.0
    end

    if ag.perfil == :aleatorio
        ag.intencion_ataque = rand(rng) < 0.25 ? nothing : rand(rng, opciones)
        return 0.0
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
        return 0.0
    else
        mejor_u = first(ag.deseos) == :supervivencia ? 2.0 : 1.5
        mejor_op = nothing
        for (id_o, id_d) in opciones
            u = calcular_utilidad_bdi(ag, mapa[id_o], mapa[id_d], mapa; penalizacion_oportunista=penalizacion_oportunista)
            if u > mejor_u
                mejor_u = u
                mejor_op = (id_o, id_d)
            end
        end
        ag.intencion_ataque = mejor_op
        return mejor_op === nothing ? 0.0 : mejor_u
    end
end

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
