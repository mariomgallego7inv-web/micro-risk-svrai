# Protocolo de comunicación y negociación FIPA (:propose, :agree, :refuse).

function generar_propuestas!(agentes::Vector{AgenteBDI}, mapa::Dict{Int, Territorio}, turno::Int, metricas::MetricasPartida, rng::AbstractRNG; verbose::Bool=false)
    fuerza = [count(t -> t.dueno == i, values(mapa)) * 3 + sum(t.tropas for t in values(mapa) if t.dueno == i; init=0) for i in 1:3]
    lider = argmax(fuerza)

    for ag in shuffle(rng, agentes)
        if ag.perfil in (:aleatorio, :reactivo)
            continue
        end
        any(t -> t.dueno == ag.id, values(mapa)) || continue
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