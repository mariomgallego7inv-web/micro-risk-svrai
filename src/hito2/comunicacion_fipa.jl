# Protocolo de comunicación y negociación FIPA (:propose, :agree, :refuse)
# mediante paso real de mensajes a través de bandejas de entrada locales (inbox)
# y despacho múltiple por acto de habla (sin acceso a creencias privadas ajenas).

const PERFILES_SIN_COMUNICACION = (:aleatorio, :reactivo, :utilidad)

function enviar_mensaje!(destinatario::AgenteBDI, msg::MensajeFIPA, metricas::MetricasPartida)
    push!(destinatario.inbox, msg)
    metricas.mensajes[msg.acto] += 1
end

# Despacho múltiple por performativa FIPA (:propose, :agree, :refuse)
atender_mensaje!(ag::AgenteBDI, msg::MensajeFIPA, agentes::Vector{AgenteBDI}, mapa::Dict{Int, Territorio}, turno::Int, metricas::MetricasPartida; verbose::Bool=false) =
    atender_mensaje!(ag, Val(msg.acto), msg, agentes, mapa, turno, metricas; verbose=verbose)

function atender_mensaje!(receptor::AgenteBDI, ::Val{:propose}, msg::MensajeFIPA, agentes::Vector{AgenteBDI}, mapa::Dict{Int, Territorio}, turno::Int, metricas::MetricasPartida; verbose::Bool=false)
    emisor = agentes[msg.emisor]

    # Los perfiles de línea base no negocian: devuelven :refuse al emisor
    if receptor.perfil in PERFILES_SIN_COMUNICACION
        resp = MensajeFIPA(receptor.id, emisor.id, :refuse, msg.tipo_pacto, msg.objetivo, turno)
        enviar_mensaje!(emisor, resp, metricas)
        return
    end

    # El receptor solo consulta SUS propias creencias (no las del emisor)
    if !isempty(receptor.creencias.pactos_activos)
        resp = MensajeFIPA(receptor.id, emisor.id, :refuse, msg.tipo_pacto, msg.objetivo, turno)
        enviar_mensaje!(emisor, resp, metricas)
        verbose && println("   [FIPA] Ag.$(receptor.id) ($(receptor.perfil)) -> REFUSE a Ag.$(emisor.id) (Ya tengo pacto activo)")
        return
    end

    # En ataques conjuntos, verificar que el objetivo sigue vivo en el mapa y no es aliado propio
    if msg.tipo_pacto == :ataque_conjunto && (!esta_vivo(msg.objetivo, mapa) || tiene_pacto_con(receptor, msg.objetivo) !== nothing)
        resp = MensajeFIPA(receptor.id, emisor.id, :refuse, msg.tipo_pacto, msg.objetivo, turno)
        enviar_mensaje!(emisor, resp, metricas)
        verbose && println("   [FIPA] Ag.$(receptor.id) ($(receptor.perfil)) -> REFUSE a Ag.$(emisor.id) (Objetivo no válido)")
        return
    end

    conf = receptor.creencias.confianza[emisor.id]
    ataques_previos = receptor.creencias.ataques_recibidos[emisor.id]
    en_supervivencia = first(receptor.deseos) == :supervivencia

    aceptar = if receptor.perfil == :cooperativo
        umbral_coop = (en_supervivencia ? 0.35 : 0.45) + 0.10 * min(2, ataques_previos)
        conf >= umbral_coop
    elseif receptor.perfil == :rencoroso
        # Memoria del Dilema del Prisionero: si ya le atacó antes, no vuelve a pactar
        ataques_previos == 0 && conf >= 0.45
    elseif receptor.perfil == :oportunista
        conf >= 0.25
    else
        false
    end

    if aceptar
        # El receptor registra el acuerdo en SUS propias creencias y responde con :agree real
        nuevo_pacto = Pacto(emisor.id, receptor.id, msg.tipo_pacto, msg.objetivo, turno + 2)
        push!(receptor.creencias.pactos_activos, nuevo_pacto)
        resp = MensajeFIPA(receptor.id, emisor.id, :agree, msg.tipo_pacto, msg.objetivo, turno)
        enviar_mensaje!(emisor, resp, metricas)
        verbose && println("   [FIPA] Ag.$(receptor.id) ($(receptor.perfil)) -> AGREE a Ag.$(emisor.id) ($(msg.tipo_pacto), hasta turno $(turno + 2))")
    else
        resp = MensajeFIPA(receptor.id, emisor.id, :refuse, msg.tipo_pacto, msg.objetivo, turno)
        enviar_mensaje!(emisor, resp, metricas)
        verbose && println("   [FIPA] Ag.$(receptor.id) ($(receptor.perfil)) -> REFUSE a Ag.$(emisor.id) (Confianza=$(round(conf, digits=2)), Ataques=$(ataques_previos))")
    end
end

function atender_mensaje!(emisor_original::AgenteBDI, ::Val{:agree}, msg::MensajeFIPA, agentes::Vector{AgenteBDI}, mapa::Dict{Int, Territorio}, turno::Int, metricas::MetricasPartida; verbose::Bool=false)
    # Al recibir :agree en su propio inbox, el emisor registra el pacto en SUS propias creencias
    if isempty(emisor_original.creencias.pactos_activos)
        nuevo_pacto = Pacto(emisor_original.id, msg.emisor, msg.tipo_pacto, msg.objetivo, turno + 2)
        push!(emisor_original.creencias.pactos_activos, nuevo_pacto)
        metricas.pactos_acordados += 1
    end
end

function atender_mensaje!(emisor_original::AgenteBDI, ::Val{:refuse}, msg::MensajeFIPA, agentes::Vector{AgenteBDI}, mapa::Dict{Int, Territorio}, turno::Int, metricas::MetricasPartida; verbose::Bool=false)
    # El rechazo queda procesado en la bandeja local del emisor sin alterar pactos
    return nothing
end

function procesar_inbox!(ag::AgenteBDI, agentes::Vector{AgenteBDI}, mapa::Dict{Int, Territorio}, turno::Int, metricas::MetricasPartida; verbose::Bool=false)
    while !isempty(ag.inbox)
        msg = popfirst!(ag.inbox)
        atender_mensaje!(ag, msg, agentes, mapa, turno, metricas; verbose=verbose)
    end
end

function fase_negociacion!(agentes::Vector{AgenteBDI}, mapa::Dict{Int, Territorio}, turno::Int, metricas::MetricasPartida, rng::AbstractRNG; verbose::Bool=false)
    fuerza = [count(t -> t.dueno == i, values(mapa)) * 3 + sum(t.tropas for t in values(mapa) if t.dueno == i; init=0) for i in 1:3]
    lider = argmax(fuerza)

    for ag in shuffle(rng, agentes)
        if ag.perfil in PERFILES_SIN_COMUNICACION
            continue
        end
        esta_vivo(ag.id, mapa) || continue
        !isempty(ag.creencias.pactos_activos) && continue

        # Solo observa en el mapa qué otros agentes siguen vivos (sin leer sus creencias privadas)
        candidatos = [
            otro for otro in agentes
            if otro.id != ag.id && esta_vivo(otro.id, mapa)
        ]

        for otro in shuffle(rng, candidatos)
            conf = ag.creencias.confianza[otro.id]
            ataques_previos = ag.creencias.ataques_recibidos[otro.id]
            if ag.perfil == :rencoroso && ataques_previos > 0
                continue
            end

            umbral_propuesta = ag.perfil == :cooperativo ? 0.45 : (ag.perfil == :oportunista ? 0.30 : 0.40)
            if conf >= umbral_propuesta
                tercero = first([k for k in 1:3 if k != ag.id && k != otro.id])
                en_supervivencia = first(ag.deseos) == :supervivencia

                msg = nothing
                if esta_vivo(tercero, mapa) && lider == tercero && fuerza[tercero] > fuerza[ag.id] && ag.creencias.confianza[tercero] < 0.65
                    msg = MensajeFIPA(ag.id, otro.id, :propose, :ataque_conjunto, tercero, turno)
                    verbose && println("   [FIPA] Ag.$(ag.id) ($(ag.perfil)) -> PROPOSE a Ag.$(otro.id): :ataque_conjunto contra Ag.$(tercero)")
                elseif en_supervivencia || fuerza[ag.id] <= fuerza[otro.id] || ag.perfil in (:cooperativo, :oportunista)
                    msg = MensajeFIPA(ag.id, otro.id, :propose, :no_agresion, 0, turno)
                    verbose && println("   [FIPA] Ag.$(ag.id) ($(ag.perfil)) -> PROPOSE a Ag.$(otro.id): :no_agresion")
                end

                if msg !== nothing
                    enviar_mensaje!(otro, msg, metricas)
                    # El receptor procesa su inbox y deposita :agree o :refuse en el inbox del emisor
                    procesar_inbox!(otro, agentes, mapa, turno, metricas; verbose=verbose)
                    # El emisor procesa la respuesta recibida en su propio inbox
                    procesar_inbox!(ag, agentes, mapa, turno, metricas; verbose=verbose)
                    break
                end
            end
        end
    end
end
