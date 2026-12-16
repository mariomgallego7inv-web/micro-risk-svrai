# ==============================================================================
# HITO 4: GENERACIÓN DE GRÁFICA COMPARATIVA LLM ReAct vs BDI (SVG EN JULIA PURO)
# ==============================================================================
# Lee `results/hito4_comparativa_cuantitativa.csv` y
# `results/hito4_telemetria_llm.csv` y genera `results/fig5_evaluacion_llm_react.svg`
# con atributos inline 100% portables (mismo estilo visual que las figuras 1-4).
# ==============================================================================

using Printf

const RESULTS_DIR = normpath(joinpath(@__DIR__, "..", "..", "results"))
const FONT_FAM = "Arial, Helvetica, sans-serif"

const COLORES_H4 = Dict(
    "llm_react"   => "#0EA5E9",   # Azul cielo brillante para LLM ReAct
    "oportunista" => "#DC2626",   # Rojo
    "cooperativo" => "#2563EB",   # Azul
    "rencoroso"   => "#D97706",   # Ámbar
)

const ETIQUETAS_H4 = Dict(
    "llm_react"   => "LLM ReAct",
    "oportunista" => "Oportunista",
    "cooperativo" => "Cooperativo",
    "rencoroso"   => "Rencoroso",
)

function leer_csv_h4(ruta::String)
    lineas = readlines(ruta)
    cabeceras = strip.(split(lineas[1], ","))
    filas = Dict{String, String}[]
    for l in lineas[2:end]
        isempty(strip(l)) && continue
        partes = strip.(split(l, ","))
        push!(filas, Dict(cabeceras[i] => partes[i] for i in eachindex(cabeceras)))
    end
    return filas
end

function svg_header_h4(w::Int, h::Int, titulo::String, subtitulo::String)
    return """<svg xmlns="http://www.w3.org/2000/svg" width="$w" height="$h" viewBox="0 0 $w $h">
  <rect x="0" y="0" width="$w" height="$h" fill="#FFFFFF"/>
  <text x="$(div(w, 2))" y="30" text-anchor="middle" font-family="$FONT_FAM" font-size="18" font-weight="bold" fill="#0F172A">$titulo</text>
  <text x="$(div(w, 2))" y="49" text-anchor="middle" font-family="$FONT_FAM" font-size="12" fill="#475569">$subtitulo</text>
"""
end

function draw_axes_y_h4!(io::IO, x0::Float64, y0::Float64, pw::Float64, ph::Float64, ymax::Float64, nticks::Int, ylabel::String; suf::String="")
    println(io, """  <rect x="$x0" y="$y0" width="$pw" height="$ph" fill="#FAFAFA" stroke="#E2E8F0" stroke-width="1"/>""")
    for k in 0:nticks
        v = ymax * k / nticks
        yy = y0 + ph - (v / ymax) * ph
        if k > 0
            println(io, """  <line x1="$x0" y1="$(round(yy, digits=1))" x2="$(x0 + pw)" y2="$(round(yy, digits=1))" stroke="#E2E8F0" stroke-width="1" stroke-dasharray="3,3"/>""")
        end
        lbl = @sprintf("%.0f%s", v, suf)
        println(io, """  <text x="$(x0 - 8)" y="$(round(yy + 3.5, digits=1))" text-anchor="end" font-family="$FONT_FAM" font-size="10.5" fill="#475569">$lbl</text>""")
    end
    println(io, """  <line x1="$x0" y1="$y0" x2="$x0" y2="$(y0 + ph)" stroke="#334155" stroke-width="1.4"/>""")
    println(io, """  <line x1="$x0" y1="$(y0 + ph)" x2="$(x0 + pw)" y2="$(y0 + ph)" stroke="#334155" stroke-width="1.4"/>""")
    ymid = round(y0 + ph / 2, digits=1)
    xl = round(x0 - 44, digits=1)
    println(io, """  <text x="$xl" y="$ymid" text-anchor="middle" font-family="$FONT_FAM" font-size="11" fill="#334155" transform="rotate(-90, $xl, $ymid)">$ylabel</text>""")
end

function generar_fig5()
    comp = leer_csv_h4(joinpath(RESULTS_DIR, "hito4_comparativa_cuantitativa.csv"))
    tel  = leer_csv_h4(joinpath(RESULTS_DIR, "hito4_telemetria_llm.csv"))

    n_partidas = parse(Int, comp[1]["n_partidas"])
    max_ticks  = parse(Int, comp[1]["max_ticks"])

    # Agregación de telemetría LLM
    tot_llamadas    = sum(parse(Int, r["llamadas_llm"]) for r in tel)
    tot_turnos_acc  = sum(parse(Int, r["turnos_accion"]) for r in tel)
    tot_pasos_react = sum(parse(Int, r["pasos_react"]) for r in tel)
    tot_err_fmt     = sum(parse(Int, r["err_formato_react"]) for r in tel)
    tot_aluc_ilegal = sum(parse(Int, r["aluc_accion_ilegal"]) for r in tel)
    tot_ataq_uneg   = sum(parse(Int, r["ataques_util_neg"]) for r in tel)
    tot_dec_atacar  = sum(parse(Int, r["dec_atacar"]) for r in tel)
    tot_herr_inex   = sum(parse(Int, r["herr_inexistentes"]) for r in tel)
    tot_fb_acc      = sum(parse(Int, r["fallbacks_accion"]) for r in tel)
    tot_dec_dip     = sum(parse(Int, r["dec_diplomaticas"]) for r in tel)
    tot_airetry_ok  = sum(parse(Int, r["airetry_fipa_recup"]) for r in tel)
    tot_fb_fipa     = sum(parse(Int, r["fallbacks_fipa"]) for r in tel)
    tot_aluc_dip    = sum(parse(Int, r["aluc_diplomaticas"]) for r in tel)
    tot_traic_llm   = sum(parse(Int, r["traiciones_llm"]) for r in tel)
    tot_t_s         = sum(parse(Float64, r["tiempo_s"]) for r in tel)

    # Tasas porcentuales de fiabilidad/fallo LLM (BDI formal = 0.0% por construcción)
    pct_err_fmt_react = tot_pasos_react > 0 ? (tot_err_fmt / tot_pasos_react) * 100.0 : 0.0
    pct_aluc_ilegal   = tot_turnos_acc > 0 ? (tot_aluc_ilegal / tot_turnos_acc) * 100.0 : 0.0
    pct_ataq_uneg     = tot_dec_atacar > 0 ? (tot_ataq_uneg / tot_dec_atacar) * 100.0 : 0.0
    pct_airetry_fipa  = tot_dec_dip > 0 ? (tot_airetry_ok / tot_dec_dip) * 100.0 : 0.0
    pct_fallo_dip     = tot_dec_dip > 0 ? ((tot_aluc_dip + tot_fb_fipa) / tot_dec_dip) * 100.0 : 0.0

    W, H = 1080, 480
    io = IOBuffer()
    print(io, svg_header_h4(W, H,
        "Hito 4: Evaluación del Agente LLM ReAct (PromptingTools.jl) frente a BDI Formales",
        "Experimento pareado (N=$n_partidas partidas, semillas 1..$n_partidas, horizonte acotado T=$max_ticks turnos, rotación cíclica)"))

    # --------------------------------------------------------------------------
    # Panel A: Tasa de victoria (%) pareada — LLM+Coop+Renc vs Oport+Coop+Renc
    # --------------------------------------------------------------------------
    x0, y0, pw, ph = 75.0, 96.0, 430.0, 275.0
    println(io, """  <text x="$(x0 + pw/2)" y="79" text-anchor="middle" font-family="$FONT_FAM" font-size="13.5" font-weight="bold" fill="#1E293B">A) Tasa de victoria (%) en escenario mixto pareado</text>""")

    max_vic = maximum(parse(Float64, r["tasa_victoria_pct"]) for r in comp)
    ymax_a = max(60.0, ceil((max_vic + 10.0) / 10.0) * 10.0)
    draw_axes_y_h4!(io, x0, y0, pw, ph, ymax_a, 6, "Tasa de victoria (%)"; suf="%")

    # Línea de referencia 33.3%
    yref = round(y0 + ph - (33.33 / ymax_a) * ph, digits=1)
    println(io, """  <line x1="$x0" y1="$yref" x2="$(x0 + pw)" y2="$yref" stroke="#94A3B8" stroke-width="1.2" stroke-dasharray="6,4"/>""")
    println(io, """  <text x="$(x0 + 6)" y="$(yref - 5)" text-anchor="start" font-family="$FONT_FAM" font-size="9.5" fill="#475569">33.3%</text>""")

    grupos = [
        ("H4_LLM_Mixto",   "Tratamiento: LLM + C + R", ["llm_react", "cooperativo", "rencoroso"]),
        ("H4_BDI_Control", "Control BDI: O + C + R",   ["oportunista", "cooperativo", "rencoroso"]),
    ]

    gw = pw / length(grupos)
    bw = 42.0
    for (gi, (eid, elbl, plist)) in enumerate(grupos)
        gx = x0 + (gi - 0.5) * gw
        total_w = length(plist) * (bw + 10) - 10
        bx_start = gx - total_w / 2
        for (bi, p) in enumerate(plist)
            row = first(filter(r -> r["escenario"] == eid && r["perfil"] == p, comp))
            v = parse(Float64, row["tasa_victoria_pct"])
            surv = parse(Float64, row["supervivencia_media"])
            bh = (v / ymax_a) * ph
            bx = bx_start + (bi - 1) * (bw + 10)
            by = y0 + ph - bh
            col = COLORES_H4[p]
            println(io, """  <rect x="$(round(bx, digits=1))" y="$(round(by, digits=1))" width="$bw" height="$(round(bh, digits=1))" rx="3" fill="$col"/>""")
            println(io, """  <text x="$(round(bx + bw/2, digits=1))" y="$(round(by - 5, digits=1))" text-anchor="middle" font-family="$FONT_FAM" font-size="10.5" font-weight="bold" fill="#0F172A">$(@sprintf("%.0f%%", v))</text>""")
            if bh >= 24
                println(io, """  <text x="$(round(bx + bw/2, digits=1))" y="$(round(by + 15, digits=1))" text-anchor="middle" font-family="$FONT_FAM" font-size="9" fill="#FFFFFF">$(@sprintf("%.1ft", surv))</text>""")
            end
        end
        println(io, """  <text x="$(round(gx, digits=1))" y="$(y0 + ph + 19)" text-anchor="middle" font-family="$FONT_FAM" font-size="11" font-weight="bold" fill="#334155">$elbl</text>""")
    end

    # Leyenda Panel A
    leg_items = ["llm_react", "oportunista", "cooperativo", "rencoroso"]
    lx = x0 + 8
    ly = y0 + ph + 44
    for p in leg_items
        println(io, """  <rect x="$(round(lx, digits=1))" y="$(round(ly - 9, digits=1))" width="11" height="11" rx="2" fill="$(COLORES_H4[p])"/>""")
        println(io, """  <text x="$(round(lx + 15, digits=1))" y="$(round(ly, digits=1))" font-family="$FONT_FAM" font-size="10.5" fill="#334155">$(ETIQUETAS_H4[p])</text>""")
        lx += 108
    end

    # --------------------------------------------------------------------------
    # Panel B: Auditoría de Fiabilidad y Garantías Formales (LLM ReAct vs BDI=0%)
    # --------------------------------------------------------------------------
    x1, y1, pw1, ph1 = 585.0, 96.0, 455.0, 275.0
    println(io, """  <text x="$(x1 + pw1/2)" y="79" text-anchor="middle" font-family="$FONT_FAM" font-size="13.5" font-weight="bold" fill="#1E293B">B) Auditoría de fallos y alucinaciones del LLM (BDI formal = 0%)</text>""")

    categorias = [
        ("Error formato\nReAct (/paso)",        pct_err_fmt_react, "$tot_err_fmt/$tot_pasos_react", "#F59E0B"),
        ("Recuperado\nairetry! (FIPA)",         pct_airetry_fipa,  "$tot_airetry_ok/$tot_dec_dip", "#0EA5E9"),
        ("Acción ilegal\n(guardrail/turno)",    pct_aluc_ilegal,   "$tot_aluc_ilegal/$tot_turnos_acc", "#DC2626"),
        ("Ataque suicida\n(u_BDI&lt;0 /ataque)",   pct_ataq_uneg,     "$tot_ataq_uneg/$tot_dec_atacar", "#7C3AED"),
        ("Fallo/Aluc.\ndiplomática (FIPA)",     pct_fallo_dip,     "$(tot_aluc_dip + tot_fb_fipa)/$tot_dec_dip", "#E11D48"),
    ]

    max_pct = maximum(c[2] for c in categorias)
    ymax_b = max(30.0, ceil((max_pct + 8.0) / 10.0) * 10.0)
    draw_axes_y_h4!(io, x1, y1, pw1, ph1, ymax_b, 5, "Incidencia (%)"; suf="%")

    cw = pw1 / length(categorias)
    cbw = 46.0
    for (ci, (lbl, val, raw_cnt, col)) in enumerate(categorias)
        cx = x1 + (ci - 0.5) * cw
        bh = (val / ymax_b) * ph1
        bx = cx - cbw / 2
        by = y1 + ph1 - bh
        println(io, """  <rect x="$(round(bx, digits=1))" y="$(round(by, digits=1))" width="$cbw" height="$(round(max(2.0, bh), digits=1))" rx="3" fill="$col"/>""")
        println(io, """  <text x="$(round(cx, digits=1))" y="$(round(by - 15, digits=1))" text-anchor="middle" font-family="$FONT_FAM" font-size="10.5" font-weight="bold" fill="#0F172A">$(@sprintf("%.1f%%", val))</text>""")
        println(io, """  <text x="$(round(cx, digits=1))" y="$(round(by - 4, digits=1))" text-anchor="middle" font-family="$FONT_FAM" font-size="8.8" fill="#475569">($raw_cnt)</text>""")
        partes_lbl = split(lbl, "\n")
        for (li, pl) in enumerate(partes_lbl)
            println(io, """  <text x="$(round(cx, digits=1))" y="$(y1 + ph1 + 15 + (li - 1) * 13)" text-anchor="middle" font-family="$FONT_FAM" font-size="9.5" fill="#334155">$pl</text>""")
        end
    end

    # Recuadro resumen inferior derecho
    nota_y = y1 + ph1 + 48
    nota = @sprintf("N=%d: %d llamadas · %.1f s/p · %d aluc. ilegales · %d traiciones · BDI formal: 0%% fallos (&lt;0.001 s/p)",
                    n_partidas, tot_llamadas, tot_t_s / n_partidas, tot_aluc_ilegal, tot_traic_llm)
    println(io, """  <rect x="$(x1 - 12)" y="$(nota_y - 13)" width="$(pw1 + 24)" height="22" rx="4" fill="#F1F5F9" stroke="#CBD5E1" stroke-width="1"/>""")
    println(io, """  <text x="$(x1 + pw1/2)" y="$(nota_y + 1)" text-anchor="middle" font-family="$FONT_FAM" font-size="9.0" fill="#1E293B">$nota</text>""")

    print(io, "</svg>\n")

    ruta_svg = joinpath(RESULTS_DIR, "fig5_evaluacion_llm_react.svg")
    write(ruta_svg, String(take!(io)))
    println("Gráfica Hito 4 generada: $ruta_svg")
end

generar_fig5()
