# ==============================================================================
# HITO 3: GENERACIÓN DE GRÁFICAS VECTORIALES (SVG) EN JULIA PURO
# ==============================================================================
# Lee los archivos CSV generados por `experimentos_hito3.jl` en `results/`
# y produce 4 figuras comparativas vectoriales con atributos inline (100%
# portables entre navegadores, Inkscape, PyMuPDF y LaTeX) sin dependencias externas.

using Printf

const RESULTS_DIR = normpath(joinpath(@__DIR__, "..", "..", "results"))

const COLORES_PERFIL = Dict(
    "cooperativo" => "#2563EB",
    "oportunista" => "#DC2626",
    "rencoroso"   => "#D97706",
    "utilidad"    => "#7C3AED",
    "reactivo"    => "#059669",
    "aleatorio"   => "#64748B",
)

const ETIQUETA_PERFIL = Dict(
    "cooperativo" => "Cooperativo",
    "oportunista" => "Oportunista",
    "rencoroso"   => "Rencoroso",
    "utilidad"    => "Utilidad (sin FIPA)",
    "reactivo"    => "Reactivo",
    "aleatorio"   => "Aleatorio",
)

const FONT_FAM = "Arial, Helvetica, sans-serif"

function leer_csv(ruta::String)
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

function svg_header(w::Int, h::Int, titulo::String, subtitulo::String)
    return """<svg xmlns="http://www.w3.org/2000/svg" width="$w" height="$h" viewBox="0 0 $w $h">
  <rect x="0" y="0" width="$w" height="$h" fill="#FFFFFF"/>
  <text x="$(div(w, 2))" y="30" text-anchor="middle" font-family="$FONT_FAM" font-size="18" font-weight="bold" fill="#0F172A">$titulo</text>
  <text x="$(div(w, 2))" y="49" text-anchor="middle" font-family="$FONT_FAM" font-size="12" fill="#475569">$subtitulo</text>
"""
end

svg_footer() = "</svg>\n"

function draw_axes_y!(io::IO, x0::Float64, y0::Float64, pw::Float64, ph::Float64, ymax::Float64, nticks::Int, ylabel::String; suf::String="")
    println(io, """  <rect x="$x0" y="$y0" width="$pw" height="$ph" fill="#FAFAFA" stroke="#E2E8F0" stroke-width="1"/>""")
    for k in 0:nticks
        v = ymax * k / nticks
        yy = y0 + ph - (v / ymax) * ph
        if k > 0
            println(io, """  <line x1="$x0" y1="$(round(yy, digits=1))" x2="$(x0 + pw)" y2="$(round(yy, digits=1))" stroke="#E2E8F0" stroke-width="1" stroke-dasharray="3,3"/>""")
        end
        lbl = ymax <= 1.0 ? @sprintf("%.2f%s", v, suf) : @sprintf("%.0f%s", v, suf)
        println(io, """  <text x="$(x0 - 8)" y="$(round(yy + 3.5, digits=1))" text-anchor="end" font-family="$FONT_FAM" font-size="10.5" fill="#475569">$lbl</text>""")
    end
    println(io, """  <line x1="$x0" y1="$y0" x2="$x0" y2="$(y0 + ph)" stroke="#334155" stroke-width="1.4"/>""")
    println(io, """  <line x1="$x0" y1="$(y0 + ph)" x2="$(x0 + pw)" y2="$(y0 + ph)" stroke="#334155" stroke-width="1.4"/>""")
    ymid = round(y0 + ph / 2, digits=1)
    xl = round(x0 - 44, digits=1)
    println(io, """  <text x="$xl" y="$ymid" text-anchor="middle" font-family="$FONT_FAM" font-size="11" fill="#334155" transform="rotate(-90, $xl, $ymid)">$ylabel</text>""")
end

# ==============================================================================
# FIGURA 1: Ablación de comunicación / Líneas base + Escenario Mixto BDI
# ==============================================================================
function generar_fig1(detalles)
    W, H = 1060, 470
    io = IOBuffer()
    print(io, svg_header(W, H,
        "Rendimiento de Perfiles BDI frente a Líneas Base y en Escenario Mixto",
        "Resultados Monte Carlo (500 partidas por escenario, rotación cíclica de nodos iniciales)"))

    # --- Panel A: Comparativa contra líneas base y ablación de comunicación ---
    x0, y0, pw, ph = 75.0, 95.0, 535.0, 275.0
    println(io, """  <text x="$(x0 + pw/2)" y="78" text-anchor="middle" font-family="$FONT_FAM" font-size="13.5" font-weight="bold" fill="#1E293B">A) Tasa de victoria (%): BDI con FIPA vs. líneas base (sin comunicación)</text>""")
    draw_axes_y!(io, x0, y0, pw, ph, 65.0, 5, "Tasa de victoria (%)"; suf="%")

    esc_list = [
        ("B1_LineaBase_Hito1",   "B1: Base Hito 1", ["aleatorio", "reactivo", "utilidad"]),
        ("B2_Coop_vs_Base",      "B2: Coop vs Base", ["cooperativo", "reactivo", "aleatorio"]),
        ("B4_Renc_vs_Base",      "B4: Renc vs Base", ["rencoroso", "reactivo", "aleatorio"]),
        ("B5_BDI_vs_Utilidad",   "B5: C+R vs Util",  ["cooperativo", "rencoroso", "utilidad"]),
        ("B6_OportRenc_vs_Util", "B6: O+R vs Util",  ["oportunista", "rencoroso", "utilidad"]),
    ]

    # Línea de referencia aleatoria 33.3%
    yref = round(y0 + ph - (33.33 / 65.0) * ph, digits=1)
    println(io, """  <line x1="$x0" y1="$yref" x2="$(x0 + pw)" y2="$yref" stroke="#94A3B8" stroke-width="1.2" stroke-dasharray="6,4"/>""")

    gw = pw / length(esc_list)
    bw = 23.0
    for (gi, (eid, elbl, plist)) in enumerate(esc_list)
        gx = x0 + (gi - 0.5) * gw
        total_w = length(plist) * (bw + 4) - 4
        bx_start = gx - total_w / 2
        for (bi, p) in enumerate(plist)
            row = first(filter(r -> r["escenario"] == eid && r["perfil"] == p, detalles))
            v = parse(Float64, row["tasa_victoria_pct"])
            bh = (v / 65.0) * ph
            bx = bx_start + (bi - 1) * (bw + 4)
            by = y0 + ph - bh
            col = COLORES_PERFIL[p]
            println(io, """  <rect x="$(round(bx, digits=1))" y="$(round(by, digits=1))" width="$bw" height="$(round(bh, digits=1))" rx="2" fill="$col"/>""")
            println(io, """  <text x="$(round(bx + bw/2, digits=1))" y="$(round(by - 4, digits=1))" text-anchor="middle" font-family="$FONT_FAM" font-size="9.5" font-weight="bold" fill="#0F172A">$(@sprintf("%.1f", v))</text>""")
        end
        println(io, """  <text x="$(round(gx, digits=1))" y="$(y0 + ph + 18)" text-anchor="middle" font-family="$FONT_FAM" font-size="10.5" fill="#334155">$elbl</text>""")
    end
    println(io, """  <text x="$(x0 + 6)" y="$(yref - 5)" text-anchor="start" font-family="$FONT_FAM" font-size="9.5" fill="#475569">33.3%</text>""")

    # --- Panel B: Escenario Mixto BDI (M1) ---
    x1, y1, pw1, ph1 = 690.0, 95.0, 330.0, 275.0
    println(io, """  <text x="$(x1 + pw1/2)" y="78" text-anchor="middle" font-family="$FONT_FAM" font-size="13.5" font-weight="bold" fill="#1E293B">B) Escenario Mixto BDI (M1: C vs O vs R)</text>""")
    draw_axes_y!(io, x1, y1, pw1, ph1, 50.0, 5, "Valor (%, turnos o utilidad)")

    m1_perfiles = ["cooperativo", "oportunista", "rencoroso"]
    m1_metricas = [
        ("tasa_victoria_pct", "Victoria (%)"),
        ("supervivencia_media", "Superviv. (t)"),
        ("utilidad_media", "Utilidad med."),
    ]
    gw1 = pw1 / length(m1_metricas)
    bw1 = 24.0
    for (gi, (colkey, mlbl)) in enumerate(m1_metricas)
        gx = x1 + (gi - 0.5) * gw1
        total_w = 3 * (bw1 + 4) - 4
        bx_start = gx - total_w / 2
        for (bi, p) in enumerate(m1_perfiles)
            row = first(filter(r -> r["escenario"] == "M1_Mixto_BDI" && r["perfil"] == p, detalles))
            v = parse(Float64, row[colkey])
            bh = (v / 50.0) * ph1
            bx = bx_start + (bi - 1) * (bw1 + 4)
            by = y1 + ph1 - bh
            col = COLORES_PERFIL[p]
            println(io, """  <rect x="$(round(bx, digits=1))" y="$(round(by, digits=1))" width="$bw1" height="$(round(bh, digits=1))" rx="2" fill="$col"/>""")
            println(io, """  <text x="$(round(bx + bw1/2, digits=1))" y="$(round(by - 4, digits=1))" text-anchor="middle" font-family="$FONT_FAM" font-size="9.5" font-weight="bold" fill="#0F172A">$(@sprintf("%.1f", v))</text>""")
        end
        println(io, """  <text x="$(round(gx, digits=1))" y="$(y1 + ph1 + 18)" text-anchor="middle" font-family="$FONT_FAM" font-size="10.5" fill="#334155">$mlbl</text>""")
    end

    # Leyenda inferior común
    ley_orden = ["cooperativo", "oportunista", "rencoroso", "utilidad", "reactivo", "aleatorio"]
    lx = 110.0
    ly = 432.0
    for p in ley_orden
        col = COLORES_PERFIL[p]
        lbl = ETIQUETA_PERFIL[p]
        println(io, """  <rect x="$lx" y="$(ly - 10)" width="13" height="13" rx="2" fill="$col"/>""")
        println(io, """  <text x="$(lx + 18)" y="$(ly + 1)" font-family="$FONT_FAM" font-size="11" fill="#1E293B">$lbl</text>""")
        lx += length(lbl) * 6.8 + 46.0
    end

    print(io, svg_footer())
    write(joinpath(RESULTS_DIR, "fig1_ablacion_y_lineas_base.svg"), String(take!(io)))
end

# ==============================================================================
# FIGURA 2: Escenarios Homogéneos y Dinámica de Invasión (Dilema del Prisionero)
# ==============================================================================
function generar_fig2(resumen, detalles)
    W, H = 1060, 460
    io = IOBuffer()
    print(io, svg_header(W, H,
        "Estabilidad en Escenarios Homogéneos y Castigo Reputacional en Invasión 2v1",
        "Duración media, supervivencia media y efecto del perfil rencoroso sobre el oportunista (500 partidas/escenario)"))

    # --- Panel A: Escenarios homogéneos ---
    x0, y0, pw, ph = 75.0, 95.0, 465.0, 270.0
    println(io, """  <text x="$(x0 + pw/2)" y="78" text-anchor="middle" font-family="$FONT_FAM" font-size="13.5" font-weight="bold" fill="#1E293B">A) Escenarios homogéneos (3x): duración y supervivencia media</text>""")
    draw_axes_y!(io, x0, y0, pw, ph, 65.0, 5, "Turnos (máx. 60)")

    hom_list = [
        ("H1_Cooperativos",  "cooperativo", "3x Coop"),
        ("H3_Rencorosos",    "rencoroso",   "3x Renc"),
        ("H2_Oportunistas",  "oportunista", "3x Oport"),
        ("H4_Utilidad_Base", "utilidad",    "3x Util"),
        ("H5_Reactivos",     "reactivo",    "3x React"),
        ("H6_Aleatorios",    "aleatorio",   "3x Aleat"),
    ]
    gw = pw / length(hom_list)
    bw = 23.0
    for (gi, (eid, p, elbl)) in enumerate(hom_list)
        rrow = first(filter(r -> r["escenario"] == eid, resumen))
        drow = first(filter(r -> r["escenario"] == eid && r["perfil"] == p, detalles))
        dur = parse(Float64, rrow["duracion_media"])
        surv = parse(Float64, drow["supervivencia_media"])
        gx = x0 + (gi - 0.5) * gw

        bh1 = (dur / 65.0) * ph
        bx1 = gx - bw - 2.0
        by1 = y0 + ph - bh1
        println(io, """  <rect x="$(round(bx1, digits=1))" y="$(round(by1, digits=1))" width="$bw" height="$(round(bh1, digits=1))" rx="2" fill="#94A3B8"/>""")
        println(io, """  <text x="$(round(bx1 + bw/2, digits=1))" y="$(round(by1 - 4, digits=1))" text-anchor="middle" font-family="$FONT_FAM" font-size="9.5" font-weight="bold" fill="#334155">$(@sprintf("%.1f", dur))</text>""")

        bh2 = (surv / 65.0) * ph
        bx2 = gx + 2.0
        by2 = y0 + ph - bh2
        col = COLORES_PERFIL[p]
        println(io, """  <rect x="$(round(bx2, digits=1))" y="$(round(by2, digits=1))" width="$bw" height="$(round(bh2, digits=1))" rx="2" fill="$col"/>""")
        println(io, """  <text x="$(round(bx2 + bw/2, digits=1))" y="$(round(by2 - 4, digits=1))" text-anchor="middle" font-family="$FONT_FAM" font-size="9.5" font-weight="bold" fill="#0F172A">$(@sprintf("%.1f", surv))</text>""")

        println(io, """  <text x="$(round(gx, digits=1))" y="$(y0 + ph + 18)" text-anchor="middle" font-family="$FONT_FAM" font-size="10.5" fill="#334155">$elbl</text>""")
    end
    println(io, """  <rect x="$(x0 + 55)" y="410" width="12" height="12" rx="2" fill="#94A3B8"/>""")
    println(io, """  <text x="$(x0 + 72)" y="420" font-family="$FONT_FAM" font-size="11" fill="#1E293B">Duración media de partida</text>""")
    println(io, """  <rect x="$(x0 + 235)" y="410" width="12" height="12" rx="2" fill="#2563EB"/>""")
    println(io, """  <text x="$(x0 + 252)" y="420" font-family="$FONT_FAM" font-size="11" fill="#1E293B">Supervivencia media (color = perfil)</text>""")

    # --- Panel B: Invasión 2v1 ---
    x1, y1, pw1, ph1 = 620.0, 95.0, 400.0, 270.0
    println(io, """  <text x="$(x1 + pw1/2)" y="78" text-anchor="middle" font-family="$FONT_FAM" font-size="13.5" font-weight="bold" fill="#1E293B">B) Invasión estratégica: supervivencia media por perfil</text>""")
    draw_axes_y!(io, x1, y1, pw1, ph1, 55.0, 5, "Supervivencia media (turnos)")

    inv_list = [
        ("M1_Mixto_BDI",      "M1: C+O+R",   ["cooperativo", "oportunista", "rencoroso"]),
        ("M2_Oport_vs_2Coop", "M2: O vs 2C", ["cooperativo", "oportunista"]),
        ("M3_Oport_vs_2Renc", "M3: O vs 2R", ["rencoroso", "oportunista"]),
        ("M4_Coop_vs_2Oport", "M4: C vs 2O", ["cooperativo", "oportunista"]),
    ]
    gw1 = pw1 / length(inv_list)
    bw1 = 24.0
    for (gi, (eid, elbl, plist)) in enumerate(inv_list)
        gx = x1 + (gi - 0.5) * gw1
        total_w = length(plist) * (bw1 + 5) - 5
        bx_start = gx - total_w / 2
        for (bi, p) in enumerate(plist)
            drow = first(filter(r -> r["escenario"] == eid && r["perfil"] == p, detalles))
            surv = parse(Float64, drow["supervivencia_media"])
            bh = (surv / 55.0) * ph1
            bx = bx_start + (bi - 1) * (bw1 + 5)
            by = y1 + ph1 - bh
            col = COLORES_PERFIL[p]
            println(io, """  <rect x="$(round(bx, digits=1))" y="$(round(by, digits=1))" width="$bw1" height="$(round(bh, digits=1))" rx="2" fill="$col"/>""")
            println(io, """  <text x="$(round(bx + bw1/2, digits=1))" y="$(round(by - 4, digits=1))" text-anchor="middle" font-family="$FONT_FAM" font-size="9.5" font-weight="bold" fill="#0F172A">$(@sprintf("%.1f", surv))</text>""")
        end
        println(io, """  <text x="$(round(gx, digits=1))" y="$(y1 + ph1 + 18)" text-anchor="middle" font-family="$FONT_FAM" font-size="10.5" fill="#334155">$elbl</text>""")
    end
    lx = x1 + 42.0
    for p in ["cooperativo", "oportunista", "rencoroso"]
        println(io, """  <rect x="$lx" y="410" width="12" height="12" rx="2" fill="$(COLORES_PERFIL[p])"/>""")
        println(io, """  <text x="$(lx + 17)" y="420" font-family="$FONT_FAM" font-size="11" fill="#1E293B">$(ETIQUETA_PERFIL[p])</text>""")
        lx += 115.0
    end

    print(io, svg_footer())
    write(joinpath(RESULTS_DIR, "fig2_dilema_prisionero_y_homogeneos.svg"), String(take!(io)))
end

# ==============================================================================
# FIGURA 3: Coste Comunicativo (FIPA) y Eficacia / Fidelidad de Alianzas
# ==============================================================================
function generar_fig3(resumen)
    W, H = 1060, 460
    io = IOBuffer()
    print(io, svg_header(W, H,
        "Coste Comunicativo FIPA-ACL y Eficacia de las Alianzas",
        "Media por partida de mensajes PROPOSE = AGREE + REFUSE, tasa de aceptación y fidelidad de pactos"))

    escs = [
        ("H1_Cooperativos",      "H1:3C"),
        ("H3_Rencorosos",        "H3:3R"),
        ("H2_Oportunistas",      "H2:3O"),
        ("M1_Mixto_BDI",         "M1:Mix"),
        ("M2_Oport_vs_2Coop",    "M2:O2C"),
        ("M3_Oport_vs_2Renc",    "M3:O2R"),
        ("M4_Coop_vs_2Oport",    "M4:C2O"),
        ("B5_BDI_vs_Utilidad",   "B5:CRU"),
        ("B6_OportRenc_vs_Util", "B6:ORU"),
    ]

    # --- Panel A: Barras apiladas AGREE + REFUSE (= PROPOSE) ---
    x0, y0, pw, ph = 72.0, 95.0, 485.0, 270.0
    println(io, """  <text x="$(x0 + pw/2)" y="78" text-anchor="middle" font-family="$FONT_FAM" font-size="13.5" font-weight="bold" fill="#1E293B">A) Volumen de mensajes por partida (AGREE + REFUSE = PROPOSE)</text>""")
    draw_axes_y!(io, x0, y0, pw, ph, 45.0, 5, "Mensajes / partida")

    gw = pw / length(escs)
    bw = 30.0
    for (gi, (eid, elbl)) in enumerate(escs)
        rrow = first(filter(r -> r["escenario"] == eid, resumen))
        ag = parse(Float64, rrow["agree_medio"])
        rf = parse(Float64, rrow["refuse_medio"])
        pr = ag + rf
        gx = x0 + (gi - 0.5) * gw
        bx = gx - bw / 2

        h_ag = (ag / 45.0) * ph
        h_rf = (rf / 45.0) * ph
        y_ag = y0 + ph - h_ag
        y_rf = y_ag - h_rf

        println(io, """  <rect x="$(round(bx, digits=1))" y="$(round(y_ag, digits=1))" width="$bw" height="$(round(h_ag, digits=1))" fill="#10B981"/>""")
        println(io, """  <rect x="$(round(bx, digits=1))" y="$(round(y_rf, digits=1))" width="$bw" height="$(round(h_rf, digits=1))" fill="#F87171"/>""")
        println(io, """  <text x="$(round(gx, digits=1))" y="$(round(y_rf - 4, digits=1))" text-anchor="middle" font-family="$FONT_FAM" font-size="9.5" font-weight="bold" fill="#0F172A">$(@sprintf("%.1f", pr))</text>""")
        println(io, """  <text x="$(round(gx, digits=1))" y="$(y0 + ph + 18)" text-anchor="middle" font-family="$FONT_FAM" font-size="10" fill="#334155">$elbl</text>""")
    end
    println(io, """  <rect x="$(x0 + 85)" y="410" width="12" height="12" rx="2" fill="#10B981"/>""")
    println(io, """  <text x="$(x0 + 102)" y="420" font-family="$FONT_FAM" font-size="11" fill="#1E293B">AGREE (pactos acordados)</text>""")
    println(io, """  <rect x="$(x0 + 275)" y="410" width="12" height="12" rx="2" fill="#F87171"/>""")
    println(io, """  <text x="$(x0 + 292)" y="420" font-family="$FONT_FAM" font-size="11" fill="#1E293B">REFUSE (rechazos)</text>""")

    # --- Panel B: Tasa de aceptación (%) vs Tasa de fidelidad (%) ---
    x1, y1, pw1, ph1 = 630.0, 95.0, 395.0, 270.0
    println(io, """  <text x="$(x1 + pw1/2)" y="78" text-anchor="middle" font-family="$FONT_FAM" font-size="13.5" font-weight="bold" fill="#1E293B">B) Tasa de aceptación (%) y fidelidad de acuerdos (%)</text>""")
    draw_axes_y!(io, x1, y1, pw1, ph1, 100.0, 5, "Porcentaje (%)"; suf="%")

    gw1 = pw1 / length(escs)
    bw1 = 15.0
    for (gi, (eid, elbl)) in enumerate(escs)
        rrow = first(filter(r -> r["escenario"] == eid, resumen))
        acc = parse(Float64, rrow["tasa_aceptacion_pct"])
        fid = parse(Float64, rrow["tasa_fidelidad_pct"])
        gx = x1 + (gi - 0.5) * gw1

        h1 = (acc / 100.0) * ph1
        h2 = (fid / 100.0) * ph1
        bx1 = gx - bw1 - 1.0
        bx2 = gx + 1.0
        println(io, """  <rect x="$(round(bx1, digits=1))" y="$(round(y1 + ph1 - h1, digits=1))" width="$bw1" height="$(round(h1, digits=1))" rx="1.5" fill="#3B82F6"/>""")
        println(io, """  <rect x="$(round(bx2, digits=1))" y="$(round(y1 + ph1 - h2, digits=1))" width="$bw1" height="$(round(h2, digits=1))" rx="1.5" fill="#0F766E"/>""")
        println(io, """  <text x="$(round(gx, digits=1))" y="$(y1 + ph1 + 18)" text-anchor="middle" font-family="$FONT_FAM" font-size="10" fill="#334155">$elbl</text>""")
    end
    println(io, """  <rect x="$(x1 + 25)" y="410" width="12" height="12" rx="2" fill="#3B82F6"/>""")
    println(io, """  <text x="$(x1 + 42)" y="420" font-family="$FONT_FAM" font-size="11" fill="#1E293B">Tasa aceptación (AGREE/PROPOSE)</text>""")
    println(io, """  <rect x="$(x1 + 245)" y="410" width="12" height="12" rx="2" fill="#0F766E"/>""")
    println(io, """  <text x="$(x1 + 262)" y="420" font-family="$FONT_FAM" font-size="11" fill="#1E293B">Pactos sin traición</text>""")

    print(io, svg_footer())
    write(joinpath(RESULTS_DIR, "fig3_comunicacion_y_alianzas.svg"), String(take!(io)))
end

# ==============================================================================
# FIGURA 4: Análisis de Sensibilidad sobre la Penalización por Traición
# ==============================================================================
function generar_fig4(sens)
    W, H = 1060, 465
    io = IOBuffer()
    print(io, svg_header(W, H,
        "Análisis de Sensibilidad: Penalización por Traición del Perfil Oportunista",
        "Efecto del coste de ruptura de pacto δ ∈ [0.0, -15.0] en escenario mixto BDI (300 partidas/punto)"))

    pens = [parse(Float64, r["penalizacion"]) for r in sens]
    n = length(pens)
    xlbls = [@sprintf("%.1f", p) for p in pens]

    # --- Panel A: Supervivencia media y traiciones/partida ---
    x0, y0, pw, ph = 75.0, 95.0, 425.0, 265.0
    println(io, """  <text x="$(x0 + pw/2)" y="78" text-anchor="middle" font-family="$FONT_FAM" font-size="13.5" font-weight="bold" fill="#1E293B">A) Supervivencia media (turnos) y traiciones/partida</text>""")
    draw_axes_y!(io, x0, y0, pw, ph, 50.0, 5, "Supervivencia media (turnos)")

    xs = [x0 + 32.0 + (i - 1) * (pw - 64.0) / (n - 1) for i in 1:n]
    for (i, lbl) in enumerate(xlbls)
        println(io, """  <text x="$(round(xs[i], digits=1))" y="$(y0 + ph + 18)" text-anchor="middle" font-family="$FONT_FAM" font-size="10.5" fill="#334155">$lbl</text>""")
    end
    println(io, """  <text x="$(x0 + pw/2)" y="$(y0 + ph + 38)" text-anchor="middle" font-family="$FONT_FAM" font-size="11" fill="#334155">Penalización por romper pacto (δ)</text>""")

    # Barras suaves de fondo para traiciones/partida (escala visual 0..0.60 -> 0..55% de altura)
    for i in 1:n
        tr = parse(Float64, sens[i]["traic_oport_media"])
        bh = (tr / 0.60) * ph * 0.52
        bx = xs[i] - 13.0
        by = y0 + ph - bh
        println(io, """  <rect x="$(round(bx, digits=1))" y="$(round(by, digits=1))" width="26" height="$(round(bh, digits=1))" fill="#FCA5A5" opacity="0.65"/>""")
        println(io, """  <text x="$(round(xs[i], digits=1))" y="$(round(by - 4, digits=1))" text-anchor="middle" font-family="$FONT_FAM" font-size="9.5" font-weight="bold" fill="#991B1B">$(@sprintf("%.2f", tr))</text>""")
    end

    # Líneas de supervivencia
    for (colkey, p) in [("surv_coop", "cooperativo"), ("surv_oport", "oportunista"), ("surv_renc", "rencoroso")]
        vals = [parse(Float64, r[colkey]) for r in sens]
        pts = join([@sprintf("%.1f,%.1f", xs[i], y0 + ph - (vals[i] / 50.0) * ph) for i in 1:n], " ")
        col = COLORES_PERFIL[p]
        println(io, """  <polyline fill="none" stroke="$col" stroke-width="2.6" points="$pts"/>""")
        for i in 1:n
            yy = y0 + ph - (vals[i] / 50.0) * ph
            println(io, """  <circle cx="$(round(xs[i], digits=1))" cy="$(round(yy, digits=1))" r="4.2" fill="$col" stroke="#FFFFFF" stroke-width="1.3"/>""")
        end
    end

    # --- Panel B: Tasa de victoria (%) según penalización δ ---
    x1, y1, pw1, ph1 = 595.0, 95.0, 425.0, 265.0
    println(io, """  <text x="$(x1 + pw1/2)" y="78" text-anchor="middle" font-family="$FONT_FAM" font-size="13.5" font-weight="bold" fill="#1E293B">B) Tasa de victoria (%) de los tres perfiles BDI</text>""")
    draw_axes_y!(io, x1, y1, pw1, ph1, 50.0, 5, "Tasa de victoria (%)"; suf="%")

    yref = round(y1 + ph1 - (33.33 / 50.0) * ph1, digits=1)
    println(io, """  <line x1="$x1" y1="$yref" x2="$(x1 + pw1)" y2="$yref" stroke="#94A3B8" stroke-width="1.2" stroke-dasharray="6,4"/>""")
    println(io, """  <text x="$(x1 + pw1 - 6)" y="$(yref - 5)" text-anchor="end" font-family="$FONT_FAM" font-size="9.5" fill="#64748B">33.3%</text>""")

    xs1 = [x1 + 32.0 + (i - 1) * (pw1 - 64.0) / (n - 1) for i in 1:n]
    for (i, lbl) in enumerate(xlbls)
        println(io, """  <text x="$(round(xs1[i], digits=1))" y="$(y1 + ph1 + 18)" text-anchor="middle" font-family="$FONT_FAM" font-size="10.5" fill="#334155">$lbl</text>""")
    end
    println(io, """  <text x="$(x1 + pw1/2)" y="$(y1 + ph1 + 38)" text-anchor="middle" font-family="$FONT_FAM" font-size="11" fill="#334155">Penalización por romper pacto (δ)</text>""")

    for (colkey, p) in [("vic_coop_pct", "cooperativo"), ("vic_oport_pct", "oportunista"), ("vic_renc_pct", "rencoroso")]
        vals = [parse(Float64, r[colkey]) for r in sens]
        pts = join([@sprintf("%.1f,%.1f", xs1[i], y1 + ph1 - (vals[i] / 50.0) * ph1) for i in 1:n], " ")
        col = COLORES_PERFIL[p]
        println(io, """  <polyline fill="none" stroke="$col" stroke-width="2.6" points="$pts"/>""")
        for i in 1:n
            yy = y1 + ph1 - (vals[i] / 50.0) * ph1
            println(io, """  <circle cx="$(round(xs1[i], digits=1))" cy="$(round(yy, digits=1))" r="4.2" fill="$col" stroke="#FFFFFF" stroke-width="1.3"/>""")
            if p == "oportunista"
                dy = i <= 4 ? 17.0 : -10.0
                println(io, """  <text x="$(round(xs1[i], digits=1))" y="$(round(yy + dy, digits=1))" text-anchor="middle" font-family="$FONT_FAM" font-size="10" font-weight="bold" fill="$col">$(@sprintf("%.1f%%", vals[i]))</text>""")
            end
        end
    end

    # Leyenda inferior común
    lx = 185.0
    ly = 435.0
    for p in ["cooperativo", "oportunista", "rencoroso"]
        col = COLORES_PERFIL[p]
        println(io, """  <line x1="$lx" y1="$(ly - 4)" x2="$(lx + 18)" y2="$(ly - 4)" stroke="$col" stroke-width="3"/>""")
        println(io, """  <circle cx="$(lx + 9)" cy="$(ly - 4)" r="3.5" fill="$col"/>""")
        println(io, """  <text x="$(lx + 24)" y="$ly" font-family="$FONT_FAM" font-size="11" fill="#1E293B">$(ETIQUETA_PERFIL[p])</text>""")
        lx += 145.0
    end
    println(io, """  <rect x="$lx" y="$(ly - 11)" width="14" height="12" fill="#FCA5A5" opacity="0.75"/>""")
    println(io, """  <text x="$(lx + 20)" y="$ly" font-family="$FONT_FAM" font-size="11" fill="#1E293B">Traiciones / partida (Panel A)</text>""")

    print(io, svg_footer())
    write(joinpath(RESULTS_DIR, "fig4_sensibilidad_traicion.svg"), String(take!(io)))
end

function main()
    resumen  = leer_csv(joinpath(RESULTS_DIR, "resumen_escenarios.csv"))
    detalles = leer_csv(joinpath(RESULTS_DIR, "metricas_perfiles.csv"))
    sens     = leer_csv(joinpath(RESULTS_DIR, "sensibilidad_oportunista.csv"))

    generar_fig1(detalles)
    generar_fig2(resumen, detalles)
    generar_fig3(resumen)
    generar_fig4(sens)
    println("Gráficas SVG generadas correctamente en: $(RESULTS_DIR)")
end

main()
