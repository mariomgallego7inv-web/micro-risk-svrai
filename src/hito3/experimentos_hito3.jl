# ==============================================================================
# HITO 3: BATERÍA EXPERIMENTAL MONTE CARLO Y EXPORTACIÓN DE MÉTRICAS (CSV)
# ==============================================================================
# Ejecuta escenarios homogéneos, mixtos BDI, invasión (Dilema del Prisionero),
# comparativas contra líneas base y análisis de sensibilidad de la traición.
# Solo emplea librerías estándar de Julia (Random, Statistics, Printf).

using Random
using Statistics
using Printf

const MODO_LIBRERIA = true
include(joinpath(@__DIR__, "..", "hito2", "simulacion_hito2.jl"))

const RESULTS_DIR = normpath(joinpath(@__DIR__, "..", "..", "results"))

struct ConfigEscenario
    bloque::String
    id::String
    descripcion::String
    perfiles::Vector{Symbol}
    n_partidas::Int
end

function evaluar_escenario(cfg::ConfigEscenario; max_ticks::Int=60, penalizacion_oportunista::Float64=-1.5)
    perfiles_unicos = unique(cfg.perfiles)
    conteo_en_cfg = Dict(p => count(==(p), cfg.perfiles) for p in perfiles_unicos)

    victorias = Dict(p => 0 for p in perfiles_unicos)
    supervivencias = Dict(p => Float64[] for p in perfiles_unicos)
    traiciones = Dict(p => Float64[] for p in perfiles_unicos)
    cumplimientos = Dict(p => Float64[] for p in perfiles_unicos)
    utilidades = Dict(p => Float64[] for p in perfiles_unicos)

    duraciones = Float64[]
    victorias_totales = 0
    propose_vec = Float64[]
    agree_vec = Float64[]
    refuse_vec = Float64[]
    pactos_vec = Float64[]
    traiciones_partida_vec = Float64[]

    for s in 1:cfg.n_partidas
        # Rotación cíclica de asientos para eliminar cualquier sesgo de nodo inicial
        perm = circshift(cfg.perfiles, s)
        m = simular_partida_bdi(perm; semilla=s, max_ticks=max_ticks, verbose=false,
                                penalizacion_oportunista=penalizacion_oportunista)

        ganador_perfil = perm[m.ganador_id]
        victorias[ganador_perfil] += 1

        push!(duraciones, Float64(m.turnos))
        m.turnos < max_ticks && (victorias_totales += 1)
        push!(propose_vec, Float64(m.mensajes[:propose]))
        push!(agree_vec, Float64(m.mensajes[:agree]))
        push!(refuse_vec, Float64(m.mensajes[:refuse]))
        push!(pactos_vec, Float64(m.pactos_acordados))
        push!(traiciones_partida_vec, Float64(sum(m.traiciones)))

        for i in 1:3
            p = perm[i]
            push!(supervivencias[p], Float64(m.turnos_supervivencia[i]))
            push!(traiciones[p], Float64(m.traiciones[i]))
            push!(cumplimientos[p], Float64(m.cumplimientos[i]))
            push!(utilidades[p], m.utilidad_acumulada[i])
        end
    end

    total_propose = sum(propose_vec)
    total_agree = sum(agree_vec)
    total_pactos = sum(pactos_vec)
    total_traiciones = sum(traiciones_partida_vec)

    tasa_aceptacion = total_propose > 0 ? (total_agree / total_propose) * 100.0 : 0.0
    tasa_fidelidad = total_pactos > 0 ? max(0.0, (total_pactos - total_traiciones) / total_pactos) * 100.0 : 100.0

    resumen = (
        bloque = cfg.bloque,
        escenario = cfg.id,
        perfiles = join(string.(cfg.perfiles), "+"),
        n_partidas = cfg.n_partidas,
        duracion_media = mean(duraciones),
        duracion_std = std(duraciones),
        pct_victoria_total = (victorias_totales / cfg.n_partidas) * 100.0,
        propose_medio = mean(propose_vec),
        agree_medio = mean(agree_vec),
        refuse_medio = mean(refuse_vec),
        tasa_aceptacion_pct = tasa_aceptacion,
        pactos_medio = mean(pactos_vec),
        traiciones_medio = mean(traiciones_partida_vec),
        tasa_fidelidad_pct = tasa_fidelidad,
    )

    detalles = []
    for p in perfiles_unicos
        tasa_vic = (victorias[p] / cfg.n_partidas) * 100.0
        n_copias = conteo_en_cfg[p]
        push!(detalles, (
            bloque = cfg.bloque,
            escenario = cfg.id,
            perfil = string(p),
            n_agentes_perfil = n_copias,
            victorias = victorias[p],
            tasa_victoria_pct = tasa_vic,
            tasa_victoria_por_agente_pct = tasa_vic / n_copias,
            supervivencia_media = mean(supervivencias[p]),
            supervivencia_std = std(supervivencias[p]),
            traiciones_total = Int(sum(traiciones[p])),
            traiciones_media = mean(traiciones[p]),
            cumplimientos_media = mean(cumplimientos[p]),
            utilidad_media = mean(utilidades[p]),
            utilidad_std = std(utilidades[p]),
        ))
    end

    return resumen, detalles
end

function guardar_csv(ruta::String, cabeceras::Vector{String}, filas::Vector)
    open(ruta, "w") do io
        println(io, join(cabeceras, ","))
        for fila in filas
            vals = [v isa Float64 ? @sprintf("%.3f", v) : string(v) for v in fila]
            println(io, join(vals, ","))
        end
    end
end

function ejecutar_bateria_hito3(; n_partidas::Int=500, n_sensibilidad::Int=300, max_ticks::Int=60)
    mkpath(RESULTS_DIR)

    escenarios = [
        # BLOQUE A: Escenarios homogéneos (estabilidad interna de cada perfil)
        ConfigEscenario("A_Homogeneos", "H1_Cooperativos", "3x Cooperativo", [:cooperativo, :cooperativo, :cooperativo], n_partidas),
        ConfigEscenario("A_Homogeneos", "H2_Oportunistas", "3x Oportunista", [:oportunista, :oportunista, :oportunista], n_partidas),
        ConfigEscenario("A_Homogeneos", "H3_Rencorosos", "3x Rencoroso", [:rencoroso, :rencoroso, :rencoroso], n_partidas),
        ConfigEscenario("A_Homogeneos", "H4_Utilidad_Base", "3x Utilidad (sin FIPA)", [:utilidad, :utilidad, :utilidad], n_partidas),
        ConfigEscenario("A_Homogeneos", "H5_Reactivos", "3x Reactivo", [:reactivo, :reactivo, :reactivo], n_partidas),
        ConfigEscenario("A_Homogeneos", "H6_Aleatorios", "3x Aleatorio", [:aleatorio, :aleatorio, :aleatorio], n_partidas),

        # BLOQUE B: Escenario mixto BDI y torneos de invasión (Dilema del Prisionero)
        ConfigEscenario("B_Mixto_BDI", "M1_Mixto_BDI", "Cooperativo vs Oportunista vs Rencoroso", [:cooperativo, :oportunista, :rencoroso], n_partidas),
        ConfigEscenario("B_Mixto_BDI", "M2_Oport_vs_2Coop", "1 Oportunista vs 2 Cooperativos", [:oportunista, :cooperativo, :cooperativo], n_partidas),
        ConfigEscenario("B_Mixto_BDI", "M3_Oport_vs_2Renc", "1 Oportunista vs 2 Rencorosos", [:oportunista, :rencoroso, :rencoroso], n_partidas),
        ConfigEscenario("B_Mixto_BDI", "M4_Coop_vs_2Oport", "1 Cooperativo vs 2 Oportunistas", [:cooperativo, :oportunista, :oportunista], n_partidas),

        # BLOQUE C: Comparativa frente a líneas base y ablación de comunicación
        ConfigEscenario("C_LineaBase", "B1_LineaBase_Hito1", "Aleatorio vs Reactivo vs Utilidad", [:aleatorio, :reactivo, :utilidad], n_partidas),
        ConfigEscenario("C_LineaBase", "B2_Coop_vs_Base", "Cooperativo vs Reactivo vs Aleatorio", [:cooperativo, :reactivo, :aleatorio], n_partidas),
        ConfigEscenario("C_LineaBase", "B3_Oport_vs_Base", "Oportunista vs Reactivo vs Aleatorio", [:oportunista, :reactivo, :aleatorio], n_partidas),
        ConfigEscenario("C_LineaBase", "B4_Renc_vs_Base", "Rencoroso vs Reactivo vs Aleatorio", [:rencoroso, :reactivo, :aleatorio], n_partidas),
        ConfigEscenario("C_LineaBase", "B5_BDI_vs_Utilidad", "Cooperativo vs Rencoroso vs Utilidad", [:cooperativo, :rencoroso, :utilidad], n_partidas),
        ConfigEscenario("C_LineaBase", "B6_OportRenc_vs_Util", "Oportunista vs Rencoroso vs Utilidad", [:oportunista, :rencoroso, :utilidad], n_partidas),
    ]

    println("==========================================================================")
    println("HITO 3: EJECUCIÓN DE BATERÍA MONTE CARLO ($(n_partidas) partidas/escenario)")
    println("==========================================================================")

    filas_resumen = []
    filas_detalle = []

    for cfg in escenarios
        res, dets = evaluar_escenario(cfg; max_ticks=max_ticks)
        push!(filas_resumen, (
            res.bloque, res.escenario, res.perfiles, res.n_partidas,
            res.duracion_media, res.duracion_std, res.pct_victoria_total,
            res.propose_medio, res.agree_medio, res.refuse_medio,
            res.tasa_aceptacion_pct, res.pactos_medio, res.traiciones_medio,
            res.tasa_fidelidad_pct
        ))
        for d in dets
            push!(filas_detalle, (
                d.bloque, d.escenario, d.perfil, d.n_agentes_perfil, d.victorias,
                d.tasa_victoria_pct, d.tasa_victoria_por_agente_pct,
                d.supervivencia_media, d.supervivencia_std,
                d.traiciones_total, d.traiciones_media,
                d.cumplimientos_media, d.utilidad_media, d.utilidad_std
            ))
        end

        @printf("\n[%s] %-22s | Dur: %4.1f t | VicTotal: %5.1f%% | Msgs(P/A/R): %4.1f/%4.1f/%4.1f | Traic/p: %4.2f\n",
                res.bloque, res.escenario, res.duracion_media, res.pct_victoria_total,
                res.propose_medio, res.agree_medio, res.refuse_medio, res.traiciones_medio)
        for d in dets
            @printf("   - %-12s (x%d): Vic=%5.1f%% (xAg=%5.1f%%) | Surv=%4.1f t | Traic=%4d | Cump=%4.1f | Util=%5.1f\n",
                    d.perfil, d.n_agentes_perfil, d.tasa_victoria_pct, d.tasa_victoria_por_agente_pct,
                    d.supervivencia_media, d.traiciones_total, d.cumplimientos_media, d.utilidad_media)
        end
    end

    # BLOQUE D: Análisis de sensibilidad sobre la penalización por traición del :oportunista
    println("\n==========================================================================")
    println("BLOQUE D: SENSIBILIDAD PENALIZACIÓN OPORTUNISTA ($(n_sensibilidad) partidas/punto)")
    println("==========================================================================")
    penalizaciones = [0.0, -0.5, -1.5, -3.0, -6.0, -15.0]
    filas_sens = []

    for pen in penalizaciones
        cfg_s = ConfigEscenario("D_Sensibilidad", "S_pen_$(pen)", "Mixto BDI (pen=$pen)", [:cooperativo, :oportunista, :rencoroso], n_sensibilidad)
        res, dets = evaluar_escenario(cfg_s; max_ticks=max_ticks, penalizacion_oportunista=pen)
        d_map = Dict(d.perfil => d for d in dets)
        dc, do_, dr = d_map["cooperativo"], d_map["oportunista"], d_map["rencoroso"]

        push!(filas_sens, (
            pen, n_sensibilidad, res.duracion_media, res.pactos_medio, res.tasa_fidelidad_pct,
            dc.tasa_victoria_pct, do_.tasa_victoria_pct, dr.tasa_victoria_pct,
            dc.supervivencia_media, do_.supervivencia_media, dr.supervivencia_media,
            do_.traiciones_media, dc.utilidad_media, do_.utilidad_media, dr.utilidad_media
        ))
        @printf("   pen=%6.1f | Vic(C/O/R)=%4.1f%%/%4.1f%%/%4.1f%% | Surv(C/O/R)=%4.1f/%4.1f/%4.1f | TraicOport=%.2f/p | Fidel=%.1f%%\n",
                pen, dc.tasa_victoria_pct, do_.tasa_victoria_pct, dr.tasa_victoria_pct,
                dc.supervivencia_media, do_.supervivencia_media, dr.supervivencia_media,
                do_.traiciones_media, res.tasa_fidelidad_pct)
    end

    guardar_csv(
        joinpath(RESULTS_DIR, "resumen_escenarios.csv"),
        ["bloque", "escenario", "perfiles", "n_partidas", "duracion_media", "duracion_std",
         "pct_victoria_total", "propose_medio", "agree_medio", "refuse_medio",
         "tasa_aceptacion_pct", "pactos_medio", "traiciones_medio", "tasa_fidelidad_pct"],
        filas_resumen
    )

    guardar_csv(
        joinpath(RESULTS_DIR, "metricas_perfiles.csv"),
        ["bloque", "escenario", "perfil", "n_agentes_perfil", "victorias",
         "tasa_victoria_pct", "tasa_victoria_por_agente_pct",
         "supervivencia_media", "supervivencia_std",
         "traiciones_total", "traiciones_media",
         "cumplimientos_media", "utilidad_media", "utilidad_std"],
        filas_detalle
    )

    guardar_csv(
        joinpath(RESULTS_DIR, "sensibilidad_oportunista.csv"),
        ["penalizacion", "n_partidas", "duracion_media", "pactos_medio", "tasa_fidelidad_pct",
         "vic_coop_pct", "vic_oport_pct", "vic_renc_pct",
         "surv_coop", "surv_oport", "surv_renc",
         "traic_oport_media", "util_coop", "util_oport", "util_renc"],
        filas_sens
    )

    println("\nArchivos CSV exportados correctamente en: $(RESULTS_DIR)")
end

ejecutar_bateria_hito3()
