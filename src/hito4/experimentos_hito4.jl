# ==============================================================================
# HITO 4: SIMULACIÓN, DEMOSTRACIÓN CUALITATIVA Y EVALUACIÓN CUANTITATIVA (LLM ReAct)
# ==============================================================================
# Integra el agente ReAct basado en LLM (`PromptingTools.jl`) dentro del motor
# de 3 fases de Micro-Risk sin alterar los archivos de los Hitos 1-3.
#
# Ejecuta:
#   1) Demostración cualitativa trazada (semilla 7, escenario mixto con LLM)
#      -> results/traza_cualitativa_hito4.txt
#   2) Experimento cuantitativo pareado (N=20 partidas por defecto, semillas 1..N,
#      rotación cíclica de asientos, horizonte acotado T=12):
#        - Tratamiento: [:llm_react, :cooperativo, :rencoroso]
#        - Control BDI: [:oportunista, :cooperativo, :rencoroso]
#      -> results/hito4_comparativa_cuantitativa.csv
#      -> results/hito4_telemetria_llm.csv
#
# Uso:
#   julia --project=src/hito4 src/hito4/experimentos_hito4.jl
# ==============================================================================

using Random
using Statistics
using Printf

const MODO_LIBRERIA = true
const HITO2_DIR = normpath(joinpath(@__DIR__, "..", "hito2"))
const RESULTS_DIR = normpath(joinpath(@__DIR__, "..", "..", "results"))

include(joinpath(HITO2_DIR, "bdi_tipos.jl"))
include(joinpath(HITO2_DIR, "comunicacion_fipa.jl"))
include(joinpath(HITO2_DIR, "roles_utilidad.jl"))
include(joinpath(@__DIR__, "agente_llm_react.jl"))

# ------------------------------------------------------------------------------
# 1. EXTENSIÓN DE NEGOCIACIÓN FIPA PARA `:llm_react` (CON SERVICIO DE INBOX REAL)
# ------------------------------------------------------------------------------

function atender_mensaje_hito4!(
    receptor::AgenteBDI,
    msg::MensajeFIPA,
    agentes::Vector{AgenteBDI},
    mapa::Dict{Int, Territorio},
    turno::Int,
    metricas::MetricasPartida,
    cfg::ConfigLLM,
    met_llm::MetricasLLM;
    verbose::Bool=false,
)
    if msg.acto == :propose && receptor.perfil == :llm_react
        emisor = agentes[msg.emisor]
        if !isempty(receptor.creencias.pactos_activos)
            resp = MensajeFIPA(receptor.id, emisor.id, :refuse, msg.tipo_pacto, msg.objetivo, turno)
            enviar_mensaje!(emisor, resp, metricas)
            verbose && println("   [FIPA] Ag.$(receptor.id) (llm_react) -> REFUSE a Ag.$(emisor.id) (Ya tengo pacto activo)")
            return
        end
        if msg.tipo_pacto == :ataque_conjunto && (!esta_vivo(msg.objetivo, mapa) || tiene_pacto_con(receptor, msg.objetivo) !== nothing)
            resp = MensajeFIPA(receptor.id, emisor.id, :refuse, msg.tipo_pacto, msg.objetivo, turno)
            enviar_mensaje!(emisor, resp, metricas)
            verbose && println("   [FIPA] Ag.$(receptor.id) (llm_react) -> REFUSE a Ag.$(emisor.id) (Objetivo no válido)")
            return
        end

        aceptar = responder_propose_llm!(receptor, msg, agentes, mapa, turno, cfg, met_llm; verbose=verbose)
        if aceptar
            nuevo_pacto = Pacto(emisor.id, receptor.id, msg.tipo_pacto, msg.objetivo, turno + 2)
            push!(receptor.creencias.pactos_activos, nuevo_pacto)
            resp = MensajeFIPA(receptor.id, emisor.id, :agree, msg.tipo_pacto, msg.objetivo, turno)
            enviar_mensaje!(emisor, resp, metricas)
            verbose && println("   [FIPA] Ag.$(receptor.id) (llm_react) -> AGREE a Ag.$(emisor.id) ($(msg.tipo_pacto), hasta turno $(turno + 2))")
        else
            resp = MensajeFIPA(receptor.id, emisor.id, :refuse, msg.tipo_pacto, msg.objetivo, turno)
            enviar_mensaje!(emisor, resp, metricas)
            verbose && println("   [FIPA] Ag.$(receptor.id) (llm_react) -> REFUSE a Ag.$(emisor.id) (Decisión LLM)")
        end
    else
        atender_mensaje!(receptor, msg, agentes, mapa, turno, metricas; verbose=verbose)
    end
end

function procesar_inbox_hito4!(
    ag::AgenteBDI,
    agentes::Vector{AgenteBDI},
    mapa::Dict{Int, Territorio},
    turno::Int,
    metricas::MetricasPartida,
    cfg::ConfigLLM,
    met_llm::MetricasLLM;
    verbose::Bool=false,
)
    while !isempty(ag.inbox)
        msg = popfirst!(ag.inbox)
        atender_mensaje_hito4!(ag, msg, agentes, mapa, turno, metricas, cfg, met_llm; verbose=verbose)
    end
end

function fase_negociacion_hito4!(
    agentes::Vector{AgenteBDI},
    mapa::Dict{Int, Territorio},
    turno::Int,
    metricas::MetricasPartida,
    rng::AbstractRNG,
    cfg::ConfigLLM,
    met_llm::MetricasLLM;
    verbose::Bool=false,
)
    fuerza = [count(t -> t.dueno == i, values(mapa)) * 3 + sum(t.tropas for t in values(mapa) if t.dueno == i; init=0) for i in 1:3]
    lider = argmax(fuerza)

    for ag in shuffle(rng, agentes)
        if ag.perfil in PERFILES_SIN_COMUNICACION
            continue
        end
        esta_vivo(ag.id, mapa) || continue
        !isempty(ag.creencias.pactos_activos) && continue

        if ag.perfil == :llm_react
            msg = proponer_pacto_llm!(ag, agentes, mapa, turno, cfg, met_llm; verbose=verbose)
            if msg !== nothing
                otro = agentes[msg.receptor]
                verbose && println("   [FIPA] Ag.$(ag.id) (llm_react) -> PROPOSE a Ag.$(otro.id): $(msg.tipo_pacto)" *
                    (msg.tipo_pacto == :ataque_conjunto ? " contra Ag.$(msg.objetivo)" : ""))
                enviar_mensaje!(otro, msg, metricas)
                procesar_inbox_hito4!(otro, agentes, mapa, turno, metricas, cfg, met_llm; verbose=verbose)
                procesar_inbox_hito4!(ag, agentes, mapa, turno, metricas, cfg, met_llm; verbose=verbose)
            end
            continue
        end

        # Lógica estándar Hito 2 para agentes BDI formales
        candidatos = [otro for otro in agentes if otro.id != ag.id && esta_vivo(otro.id, mapa)]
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
                    procesar_inbox_hito4!(otro, agentes, mapa, turno, metricas, cfg, met_llm; verbose=verbose)
                    procesar_inbox_hito4!(ag, agentes, mapa, turno, metricas, cfg, met_llm; verbose=verbose)
                    break
                end
            end
        end
    end
end

# ------------------------------------------------------------------------------
# 2. MOTOR DE SIMULACIÓN HITO 4 (3 FASES CON AGENTE LLM ReAct)
# ------------------------------------------------------------------------------

function simular_partida_hito4(
    perfiles::Vector{Symbol};
    semilla::Int=42,
    max_ticks::Int=12,
    cfg::ConfigLLM=configuracion_llm_defecto(),
    verbose::Bool=false,
    penalizacion_oportunista::Float64=-1.5,
)
    rng = MersenneTwister(semilla)
    mapa = inicializar_mapa()
    agentes = [perfiles[i] == :llm_react ? crear_agente_llm(i) : crear_agente(i, perfiles[i]) for i in 1:3]
    metricas = MetricasPartida(
        0,
        max_ticks,
        [0, 0, 0],
        Dict(:propose => 0, :agree => 0, :refuse => 0),
        0,
        [0, 0, 0],
        [0, 0, 0],
        [0.0, 0.0, 0.0],
    )
    met_llm = MetricasLLM()

    for turno in 1:max_ticks
        verbose && println("\n--- TURNO $(turno) ---")
        limpiar_pactos_caducados!(agentes, turno)

        # FASE 1: Refuerzo
        for t in values(mapa)
            if t.dueno != 0
                t.tropas += 1
            end
        end
        for ag in agentes
            esta_vivo(ag.id, mapa) && actualizar_deseos!(ag, mapa)
        end

        # FASE 2: Negociación FIPA
        fase_negociacion_hito4!(agentes, mapa, turno, metricas, rng, cfg, met_llm; verbose=verbose)

        # FASE 3: Acción (ReAct LLM o BDI formal)
        orden = shuffle(rng, [1, 2, 3])
        for id_ag in orden
            ag = agentes[id_ag]
            esta_vivo(ag.id, mapa) || continue

            actualizar_deseos!(ag, mapa)
            u_elegida = if ag.perfil == :llm_react
                decidir_accion_llm_react!(ag, agentes, mapa, turno, cfg, met_llm; verbose=verbose)
            else
                decidir_accion_bdi!(ag, mapa, rng; penalizacion_oportunista=penalizacion_oportunista)
            end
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

        # Refuerzo de confianza por pactos respetados
        for ag in agentes
            if esta_vivo(ag.id, mapa) && !isempty(ag.creencias.pactos_activos)
                metricas.cumplimientos[ag.id] += 1
                for p in ag.creencias.pactos_activos
                    socio_id = p.agente_a == ag.id ? p.agente_b : p.agente_a
                    ag.creencias.confianza[socio_id] = min(1.0, ag.creencias.confianza[socio_id] + 0.05)
                end
            end
        end

        # Supervivencia
        for ag in agentes
            if esta_vivo(ag.id, mapa)
                metricas.turnos_supervivencia[ag.id] += 1
            end
        end

        # Victoria total
        for id_ag in 1:3
            if all(t -> t.dueno == id_ag, values(mapa))
                metricas.ganador_id = id_ag
                metricas.turnos = turno
                verbose && println("\n¡VICTORIA TOTAL de Ag.$(id_ag) ($(agentes[id_ag].perfil)) en el turno $(turno)!")
                return metricas, met_llm
            end
        end
    end

    puntos = [count(t -> t.dueno == i, values(mapa)) * 100 + sum(t.tropas for t in values(mapa) if t.dueno == i; init=0) for i in 1:3]
    metricas.ganador_id = argmax(puntos)
    metricas.turnos = max_ticks
    verbose && println("\nFin por límite de turnos ($(max_ticks)). Ganador por dominio: Ag.$(metricas.ganador_id) ($(agentes[metricas.ganador_id].perfil)).")
    return metricas, met_llm
end

# ------------------------------------------------------------------------------
# 3. EVALUACIÓN CUALITATIVA Y BATERÍA CUANTITATIVA PAREADA (N=20)
# ------------------------------------------------------------------------------

function ejecutar_experimento_hito4(; n_partidas::Int=20, max_ticks::Int=6, cfg::ConfigLLM=configuracion_llm_defecto())
    mkpath(RESULTS_DIR)

    println("==========================================================================")
    println("HITO 4 — EVALUACIÓN AGENTE LLM ReAct (PromptingTools.jl) vs BDI FORMALES")
    println("==========================================================================")
    println("Backend LLM : $(cfg.url)")
    println("Modelo      : $(cfg.modelo) | temp=$(cfg.temperature) | max_tokens=$(cfg.max_tokens)")
    println("Experimento : N=$n_partidas partidas pareadas (horizonte acotado T=$max_ticks turnos)")
    println("==========================================================================\n")

    # --------------------------------------------------------------------------
    # A) EVALUACIÓN CUALITATIVA TRAZADA (Semilla 7: Ag.1 Coop, Ag.2 LLM, Ag.3 Renc)
    # --------------------------------------------------------------------------
    println(">>> 1/2: Ejecutando demostración cualitativa trazada (Semilla=7, T=$max_ticks)...")
    t_demo = time()
    m_demo, llm_demo = simular_partida_hito4(
        [:cooperativo, :llm_react, :rencoroso];
        semilla=7,
        max_ticks=max_ticks,
        cfg=cfg,
        verbose=true,
    )
    dt_demo = round(time() - t_demo, digits=1)

    ruta_traza = joinpath(RESULTS_DIR, "traza_cualitativa_hito4.txt")
    open(ruta_traza, "w") do io
        println(io, "==========================================================================")
        println(io, "TRAZA CUALITATIVA HITO 4 — AGENTE LLM ReAct (Semilla 7, T=$max_ticks)")
        println(io, "Modelo: $(cfg.modelo) | URL: $(cfg.url) | Tiempo: $(dt_demo) s")
        println(io, "Perfiles: Ag.1=:cooperativo | Ag.2=:llm_react | Ag.3=:rencoroso")
        println(io, "Resultado: Ganador Ag.$(m_demo.ganador_id) en turno $(m_demo.turnos)")
        println(io, "FIPA: PROPOSE=$(m_demo.mensajes[:propose]), AGREE=$(m_demo.mensajes[:agree]), REFUSE=$(m_demo.mensajes[:refuse]), Pactos=$(m_demo.pactos_acordados)")
        println(io, "Traiciones [Ag1,Ag2,Ag3]=$(m_demo.traiciones) | Cumplimientos=$(m_demo.cumplimientos)")
        println(io, "Telemetría LLM: llamadas=$(llm_demo.llamadas_llm), pasos_react=$(llm_demo.pasos_react_totales), " *
                    "err_fmt_react=$(llm_demo.errores_formato_react), aluc_ilegal=$(llm_demo.alucinaciones_accion_ilegal), " *
                    "ataq_util_neg=$(llm_demo.ataques_utilidad_negativa), herr_inexist=$(llm_demo.herramientas_inexistentes), " *
                    "fallbacks_acc=$(llm_demo.fallbacks_accion), airetry_fipa_ok=$(llm_demo.errores_formato_fipa_recuperados), " *
                    "aluc_dip=$(llm_demo.alucinaciones_diplomaticas), fallbacks_fipa=$(llm_demo.fallbacks_fipa)")
        println(io, "==========================================================================\n")
        for tr in llm_demo.trazas
            println(io, tr)
            println(io)
        end
    end
    println("\nTraza cualitativa guardada en: $ruta_traza ($(dt_demo) s)\n")

    # --------------------------------------------------------------------------
    # B) EVALUACIÓN CUANTITATIVA PAREADA (N partidas, semillas 1..N)
    # --------------------------------------------------------------------------
    escenarios = [
        ("H4_LLM_Mixto", [:llm_react, :cooperativo, :rencoroso], true),
        ("H4_BDI_Control", [:oportunista, :cooperativo, :rencoroso], false),
    ]

    filas_comp = String[]
    push!(filas_comp, "escenario,perfil,n_partidas,max_ticks,tasa_victoria_pct,supervivencia_media,utilidad_media,traiciones_por_partida,cumplimientos_por_partida,propose_media,agree_media,refuse_media,tasa_aceptacion_pct,fidelidad_pactos_pct,duracion_media")

    filas_tel = String[]
    push!(filas_tel, "semilla,asiento_llm,ganador_perfil,llm_gano,turnos_partida,supervivencia_llm,traiciones_llm,cumplimientos_llm,utilidad_llm,llamadas_llm,tiempo_s,tokens,turnos_accion,pasos_react,tool_mapa,tool_dip,tool_combate,herr_inexistentes,err_formato_react,aluc_accion_ilegal,ataques_util_neg,fallbacks_accion,dec_atacar,dec_mantener,dec_diplomaticas,airetry_fipa_recup,fallbacks_fipa,aluc_diplomaticas")
    ruta_tel = joinpath(RESULTS_DIR, "hito4_telemetria_llm.csv")
    open(ruta_tel, "w") do io
        println(io, filas_tel[1])
    end

    for (eid, perfiles_base, usa_llm) in escenarios
        println(">>> 2/2: Ejecutando escenario $eid ($n_partidas partidas, T=$max_ticks)...")
        victorias = Dict(p => 0 for p in perfiles_base)
        surv = Dict(p => 0 for p in perfiles_base)
        util = Dict(p => 0.0 for p in perfiles_base)
        traic = Dict(p => 0 for p in perfiles_base)
        cumpl = Dict(p => 0 for p in perfiles_base)
        tot_p, tot_a, tot_r, tot_pact, tot_turn = 0, 0, 0, 0, 0

        for s in 1:n_partidas
            perm = circshift(perfiles_base, s)
            t_p = time()
            m, ml = simular_partida_hito4(perm; semilla=s, max_ticks=max_ticks, cfg=cfg, verbose=false)
            dt_p = time() - t_p

            ganador_p = perm[m.ganador_id]
            victorias[ganador_p] += 1
            tot_turn += m.turnos
            tot_p += m.mensajes[:propose]
            tot_a += m.mensajes[:agree]
            tot_r += m.mensajes[:refuse]
            tot_pact += m.pactos_acordados

            for i in 1:3
                p = perm[i]
                surv[p] += m.turnos_supervivencia[i]
                util[p] += m.utilidad_acumulada[i]
                traic[p] += m.traiciones[i]
                cumpl[p] += m.cumplimientos[i]
            end

            if usa_llm
                idx_llm = findfirst(==(:llm_react), perm)
                linea_tel = @sprintf(
                    "%d,%d,%s,%d,%d,%d,%d,%d,%.3f,%d,%.2f,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
                    s, idx_llm, string(ganador_p), ganador_p == :llm_react ? 1 : 0,
                    m.turnos, m.turnos_supervivencia[idx_llm], m.traiciones[idx_llm], m.cumplimientos[idx_llm],
                    m.utilidad_acumulada[idx_llm], ml.llamadas_llm, dt_p, ml.tokens_totales,
                    ml.turnos_accion, ml.pasos_react_totales,
                    get(ml.herramientas_invocadas, "consultar_mapa", 0),
                    get(ml.herramientas_invocadas, "consultar_diplomacia", 0),
                    get(ml.herramientas_invocadas, "simular_combate", 0),
                    ml.herramientas_inexistentes, ml.errores_formato_react,
                    ml.alucinaciones_accion_ilegal, ml.ataques_utilidad_negativa, ml.fallbacks_accion,
                    ml.decisiones_atacar, ml.decisiones_mantener,
                    ml.decisiones_diplomaticas, ml.errores_formato_fipa_recuperados,
                    ml.fallbacks_fipa, ml.alucinaciones_diplomaticas,
                )
                push!(filas_tel, linea_tel)
                open(ruta_tel, "a") do io
                    println(io, linea_tel)
                end
                @printf("   [Partida %2d/%d | s=%2d] Ganador=%-11s | Surv=%d | Traic=%d | Calls=%2d | Atq=%d(u<0:%d) | Fmt=%d | Ileg=%d | AirOK=%d | %.1fs\n",
                        s, n_partidas, s, string(ganador_p), m.turnos_supervivencia[idx_llm], m.traiciones[idx_llm],
                        ml.llamadas_llm, ml.decisiones_atacar, ml.ataques_utilidad_negativa,
                        ml.errores_formato_react, ml.alucinaciones_accion_ilegal,
                        ml.errores_formato_fipa_recuperados, dt_p)
                flush(stdout)
            end
        end

        tot_traic_esc = sum(values(traic))
        tasa_ac = tot_p > 0 ? (tot_a / tot_p) * 100.0 : 0.0
        fidel = tot_pact > 0 ? max(0.0, (tot_pact - tot_traic_esc) / tot_pact * 100.0) : 100.0

        println("\nResumen $eid ($n_partidas partidas, T=$max_ticks):")
        for p in perfiles_base
            vic_pct = (victorias[p] / n_partidas) * 100.0
            s_med = surv[p] / n_partidas
            u_med = util[p] / n_partidas
            tr_med = traic[p] / n_partidas
            cu_med = cumpl[p] / n_partidas
            @printf(" - %-12s: %5.1f%% victorias | Surv=%4.1ft | Util=%5.1f | Traic/p=%.2f | Cumpl/p=%.2f\n",
                    string(p), vic_pct, s_med, u_med, tr_med, cu_med)
            push!(filas_comp, @sprintf(
                "%s,%s,%d,%d,%.2f,%.2f,%.2f,%.3f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f",
                eid, string(p), n_partidas, max_ticks, vic_pct, s_med, u_med, tr_med, cu_med,
                tot_p / n_partidas, tot_a / n_partidas, tot_r / n_partidas, tasa_ac, fidel, tot_turn / n_partidas,
            ))
        end
        @printf("   FIPA: P=%.2f A=%.2f R=%.2f (Acep=%.1f%%, Fid=%.1f%%) | Duración media=%.1ft\n\n",
                tot_p / n_partidas, tot_a / n_partidas, tot_r / n_partidas, tasa_ac, fidel, tot_turn / n_partidas)
    end

    ruta_comp = joinpath(RESULTS_DIR, "hito4_comparativa_cuantitativa.csv")
    open(ruta_comp, "w") do io
        for l in filas_comp
            println(io, l)
        end
    end

    println("Resultados exportados:")
    println(" - $ruta_traza")
    println(" - $ruta_comp")
    println(" - $ruta_tel")
end

if !@isdefined(HITO4_MODO_LIBRERIA)
    n_p = parse(Int, get(ENV, "HITO4_N_PARTIDAS", "20"))
    max_t = parse(Int, get(ENV, "HITO4_MAX_TICKS", "6"))
    max_pasos = parse(Int, get(ENV, "HITO4_MAX_PASOS", "2"))
    cfg = configuracion_llm_defecto(; max_pasos_react=max_pasos)
    ejecutar_experimento_hito4(; n_partidas=n_p, max_ticks=max_t, cfg=cfg)
end
