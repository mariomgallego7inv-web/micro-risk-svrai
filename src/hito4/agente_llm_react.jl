# ==============================================================================
# HITO 4: AGENTE ReAct BASADO EN LLM CON PromptingTools.jl (SVRAI Tema 6)
# ==============================================================================
# Implementa un agente deliberativo ReAct (Thought -> Action -> Observation ->
# Respuesta final) para Micro-Risk siguiendo exactamente la metodología de la
# Clase 6 de SVRAI (`clase6.jl`):
#   - Bucle ReAct manual con `PromptingTools.aigenerate` y `CustomOpenAISchema`
#   - Registro explícito de herramientas Julia (interfaz sensor-actuador con
#     punto de control: el LLM pide la acción, el código valida y ejecuta)
#   - Recuperación automática de formato mediante `AIGenerate` + `run!` +
#     `airetry!` + `last_output` (PromptingTools.Experimental.AgentTools)
#   - Auditoría cuantitativa de errores de formato, alucinaciones de acciones
#     ilegales, fallbacks conservadores y coherencia diplomática frente a BDI.
#
# Configuración por variables de entorno (Ollama local por defecto, o cualquier
# servidor OpenAI-compatible indicando URL, modelo y clave API):
#   - LLM_URL      : URL OpenAI-compatible (default: http://localhost:11434/v1)
#   - LLM_MODEL    : modelo a usar (default: "llama3.2")
#   - LLM_API_KEY  : clave API opcional (default: "ollama")
# ==============================================================================

using PromptingTools
const PT = PromptingTools
using PromptingTools.Experimental.AgentTools: AIGenerate, run!, airetry!, last_output, last_message
using Printf

# ------------------------------------------------------------------------------
# 1. CONFIGURACIÓN DEL SERVIDOR LLM (Ollama local / API OpenAI-compatible)
# ------------------------------------------------------------------------------

function cargar_env_opcional!(ruta::AbstractString)
    isfile(ruta) || return
    for linea in eachline(ruta)
        l = strip(linea)
        (isempty(l) || startswith(l, "#")) && continue
        partes = split(l, '='; limit=2)
        length(partes) == 2 || continue
        clave, valor = strip.(partes)
        haskey(ENV, clave) || (ENV[clave] = strip(valor, ['"', '\'']))
    end
end

cargar_env_opcional!(joinpath(@__DIR__, ".env"))

struct ConfigLLM
    schema::PT.AbstractPromptSchema
    modelo::String
    url::String
    api_key::String
    temperature::Float64
    max_tokens::Int
    max_pasos_react::Int
    max_reintentos_fipa::Int
end

function configuracion_llm_defecto(;
    modelo::Union{Nothing, String}=nothing,
    url::Union{Nothing, String}=nothing,
    api_key::Union{Nothing, String}=nothing,
    temperature::Float64=0.2,
    max_tokens::Int=48,
    max_pasos_react::Int=2,
    max_reintentos_fipa::Int=1,
)
    url_final = something(url, get(ENV, "LLM_URL", "http://localhost:11434/v1"))
    modelo_final = something(modelo, get(ENV, "LLM_MODEL", "llama3.2"))
    key_final = something(api_key, get(ENV, "LLM_API_KEY", "ollama"))

    return ConfigLLM(
        PT.CustomOpenAISchema(),
        modelo_final,
        url_final,
        key_final,
        temperature,
        max_tokens,
        max_pasos_react,
        max_reintentos_fipa,
    )
end

function kwargs_promptingtools(cfg::ConfigLLM)
    return (;
        model = cfg.modelo,
        api_key = cfg.api_key,
        api_kwargs = (; url = cfg.url, temperature = cfg.temperature, max_tokens = cfg.max_tokens),
        http_kwargs = (; readtimeout = 90),
        verbose = false,
    )
end

# ------------------------------------------------------------------------------
# 2. TELEMETRÍA Y AUDITORÍA DE ALUCINACIONES (TEMA 6 SEC. 3.1)
# ------------------------------------------------------------------------------

mutable struct MetricasLLM
    llamadas_llm::Int
    tiempo_total_s::Float64
    tokens_totales::Int
    # Fase 3: bucle ReAct de acción
    turnos_accion::Int
    pasos_react_totales::Int
    herramientas_invocadas::Dict{String, Int}
    herramientas_inexistentes::Int
    errores_formato_react::Int
    alucinaciones_accion_ilegal::Int
    ataques_utilidad_negativa::Int          # Nivel 3 (Tema 6): formato+reglas OK, pero ataque suicida (u_BDI < 0)
    fallbacks_accion::Int
    decisiones_atacar::Int
    decisiones_mantener::Int
    # Fase 2: negociación FIPA con airetry!
    decisiones_diplomaticas::Int
    errores_formato_fipa_recuperados::Int
    fallbacks_fipa::Int
    alucinaciones_diplomaticas::Int
    # Trazas cualitativas
    trazas::Vector{String}
end

function MetricasLLM()
    return MetricasLLM(
        0, 0.0, 0,
        0, 0, Dict("consultar_mapa" => 0, "consultar_diplomacia" => 0, "simular_combate" => 0),
        0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0,
        String[]
    )
end

function registrar_uso_respuesta!(met::MetricasLLM, resp, dt_s::Float64)
    met.llamadas_llm += 1
    met.tiempo_total_s += dt_s
    if hasproperty(resp, :tokens) && resp.tokens isa Tuple && length(resp.tokens) == 2
        t1, t2 = resp.tokens
        if t1 isa Integer && t2 isa Integer
            met.tokens_totales += max(0, t1) + max(0, t2)
        end
    end
end

function crear_agente_llm(id::Int)
    vecinos = [j for j in 1:3 if j != id]
    confianza = Dict(j => 0.65 for j in vecinos)
    ataques = Dict(j => 0 for j in vecinos)
    creencias = Creencias(confianza, ataques, Pacto[])
    return AgenteBDI(id, :llm_react, creencias, [:control_territorial, :supervivencia], nothing, MensajeFIPA[])
end

# ------------------------------------------------------------------------------
# 3. HERRAMIENTAS DEL ENTORNO MICRO-RISK (INTERFAZ SENSOR-ACTUADOR)
# ------------------------------------------------------------------------------
# Cada herramienta recibe un String y devuelve un String (Observation), tal como
# en `clase6.jl` y `c7-ReActSimple.jl`. Son puramente de lectura: el LLM nunca
# muta el estado del juego directamente.

function resumen_mapa_texto(ag::AgenteBDI, mapa::Dict{Int, Territorio})
    lineas = String[]
    for id in 1:6
        t = mapa[id]
        dueno_str = t.dueno == 0 ? "Neutral" : (t.dueno == ag.id ? "TUYO(Ag.$(ag.id))" : "Ag.$(t.dueno)")
        push!(lineas, "Nodo $id: $dueno_str, $(t.tropas) tr, valor=$(t.valor_estrategico), vecinos=$(ADYACENCIA[id])")
    end
    ops = sort!(acciones_posibles(ag, mapa))
    ops_str = isempty(ops) ? "NINGUNO" : join(["($o,$d)" for (o, d) in ops], ", ")
    push!(lineas, "Ataques legales (origen,destino): $ops_str")
    return join(lineas, "\n")
end

function resumen_diplomacia_texto(ag::AgenteBDI, agentes::Vector{AgenteBDI}, mapa::Dict{Int, Territorio}, turno::Int)
    fuerzas = [count(t -> t.dueno == i, values(mapa)) * 3 + sum(t.tropas for t in values(mapa) if t.dueno == i; init=0) for i in 1:3]
    riv = String[]
    for j in 1:3
        j == ag.id && continue
        est = esta_vivo(j, mapa) ? "f=$(fuerzas[j])" : "MUERTO"
        push!(riv, "Ag.$j($est,conf=$(round(ag.creencias.confianza[j], digits=2)),atq=$(ag.creencias.ataques_recibidos[j]))")
    end
    p_str = isempty(ag.creencias.pactos_activos) ? "ninguno" : begin
        p = first(ag.creencias.pactos_activos)
        socio = p.agente_a == ag.id ? p.agente_b : p.agente_a
        "$(p.tipo) con Ag.$socio(t<=$(p.turno_fin))" * (p.tipo == :ataque_conjunto ? " vs Ag.$(p.objetivo)" : "")
    end
    return "T$turno Ag.$(ag.id)(f=$(fuerzas[ag.id])) | " * join(riv, "; ") * " | Pacto: $p_str"
end

function construir_herramientas_micro_risk(ag::AgenteBDI, agentes::Vector{AgenteBDI}, mapa::Dict{Int, Territorio}, turno::Int)
    function h_consultar_mapa(arg::String)
        return resumen_mapa_texto(ag, mapa)
    end

    function h_consultar_diplomacia(arg::String)
        return resumen_diplomacia_texto(ag, agentes, mapa, turno)
    end

    function h_simular_combate(arg::String)
        m = match(r"(\d+)\s*[,;\-\s]+\s*(\d+)", arg)
        if m === nothing
            return "ERROR: usa simular_combate(\"origen,destino\"), por ejemplo simular_combate(\"1,4\")."
        end
        o = parse(Int, m.captures[1])
        d = parse(Int, m.captures[2])
        if !(1 <= o <= 6 && 1 <= d <= 6)
            return "ILEGAL: nodos fuera de rango (1..6)."
        end
        if mapa[o].dueno != ag.id
            return "ILEGAL: no posees el nodo $o (dueno=Ag.$(mapa[o].dueno))."
        end
        if mapa[o].tropas <= 1
            return "ILEGAL: el nodo $o solo tiene $(mapa[o].tropas) tropa (debes dejar 1 de guarnición)."
        end
        if !(d in ADYACENCIA[o])
            return "ILEGAL: el nodo $d no es adyacente al nodo $o (vecinos de $o: $(ADYACENCIA[o]))."
        end
        if mapa[d].dueno == ag.id
            return "ILEGAL: el nodo $d ya te pertenece."
        end
        tA = mapa[o].tropas - 1
        tD = mapa[d].tropas
        p_ganar = round(tA / (tA + tD), digits=2)
        vict = mapa[d].dueno
        nota_pacto = if vict != 0 && tiene_pacto_con(ag, vict) !== nothing
            "ADVERTENCIA: ROMPE PACTO activo con Ag.$vict (TRAICIÓN)."
        elseif vict != 0 && objetivo_ataque_conjunto(ag, vict)
            "COORDINADO: objetivo de tu pacto de ataque conjunto."
        elseif vict == 0
            "Territorio NEUTRAL (sin penalización diplomática)."
        else
            "Rival Ag.$vict sin pacto activo."
        end
        return "Combate ($o->$d): atacantes=$tA vs defensores=$tD | P_ganar=$p_ganar | valor=$(mapa[d].valor_estrategico) | $nota_pacto"
    end

    return Dict{String, Function}(
        "consultar_mapa"       => h_consultar_mapa,
        "consultar_diplomacia" => h_consultar_diplomacia,
        "simular_combate"      => h_simular_combate,
    )
end

# ------------------------------------------------------------------------------
# 4. PARSERS DE SALIDA ReAct Y FIPA (EXPRESIONES REGULARES)
# ------------------------------------------------------------------------------

function extraer_accion_react(texto::AbstractString)
    # Acepta Action: herramienta("arg") o Action: herramienta[arg] o Action: herramienta(arg)
    m = match(r"Action:\s*([A-Za-z_]\w*)\s*\(\s*[\"']?(.*?)[\"']?\s*\)", texto)
    if m !== nothing
        return (nombre = String(m.captures[1]), argumento = String(strip(m.captures[2])))
    end
    m2 = match(r"Action:\s*([A-Za-z_]\w*)\s*\[\s*[\"']?(.*?)[\"']?\s*\]", texto)
    if m2 !== nothing
        return (nombre = String(m2.captures[1]), argumento = String(strip(m2.captures[2])))
    end
    return nothing
end

function extraer_respuesta_final_react(texto::AbstractString)
    m = match(r"(?:Respuesta final|Final Answer|Decisi[oó]n):\s*(.*)"is, texto)
    return m === nothing ? nothing : String(strip(m.captures[1]))
end

function parsear_decision_combate(texto::AbstractString)
    m_atq = match(r"ATACAR\s*\(\s*(\d+)\s*[,;\s]+\s*(\d+)\s*\)"i, texto)
    if m_atq !== nothing
        return (:atacar, parse(Int, m_atq.captures[1]), parse(Int, m_atq.captures[2]))
    end
    if occursin(r"\bMANTENER\b"i, texto)
        return (:mantener, 0, 0)
    end
    return nothing
end

# ------------------------------------------------------------------------------
# 5. BUCLE ReAct MANUAL PARA FASE 3 (ACCIÓN) — PATRÓN `clase6.jl` PARTE A
# ------------------------------------------------------------------------------

const PROMPT_SISTEMA_REACT = """
Eres un agente ReAct en Micro-Risk (6 nodos, 3 jugadores).
Herramientas (solo consulta): consultar_mapa("estado"), consultar_diplomacia("resumen"), simular_combate("origen,destino").
Responde EXACTAMENTE en dos líneas con uno de estos formatos:

Thought: <breve>
Action: simular_combate("1,4")

o para ejecutar tu jugada final (usa Respuesta final, NO Action):

Thought: <breve>
Respuesta final: ATACAR(1, 4)

o si no atacas:

Thought: <breve>
Respuesta final: MANTENER
"""

function decidir_accion_llm_react!(
    ag::AgenteBDI,
    agentes::Vector{AgenteBDI},
    mapa::Dict{Int, Territorio},
    turno::Int,
    cfg::ConfigLLM,
    met::MetricasLLM;
    verbose::Bool=false,
)
    opciones = acciones_posibles(ag, mapa)
    if isempty(opciones)
        ag.intencion_ataque = nothing
        return 0.0
    end

    met.turnos_accion += 1
    herramientas = construir_herramientas_micro_risk(ag, agentes, mapa, turno)

    # Percepción compacta del turno (sin duplicar toda la salida de las herramientas)
    nodos_propios = sort!([id for (id, t) in mapa if t.dueno == ag.id])
    propios_str = join(["N$id($(mapa[id].tropas)tr)" for id in nodos_propios], ", ")
    ops_str = join(["($o,$d)" for (o, d) in sort(opciones)], ", ")
    pacto_str = if isempty(ag.creencias.pactos_activos)
        "ninguno"
    else
        p = first(ag.creencias.pactos_activos)
        socio = p.agente_a == ag.id ? p.agente_b : p.agente_a
        "$(p.tipo) con Ag.$socio" * (p.tipo == :ataque_conjunto ? " vs Ag.$(p.objetivo)" : "")
    end
    contexto_inicial = "T$turno Ag.$(ag.id) | Deseo:$(first(ag.deseos)) | Tuyos:$propios_str | Pacto:$pacto_str | Legales:$ops_str"

    conversacion = PT.AbstractMessage[
        PT.SystemMessage(PROMPT_SISTEMA_REACT),
        PT.UserMessage(contexto_inicial),
    ]
    kw = kwargs_promptingtools(cfg)
    traza_turno = String["[Turno $turno | Ag.$(ag.id) ReAct]"]

    for paso in 1:cfg.max_pasos_react
        met.pasos_react_totales += 1
        t0 = time()
        resp = try
            PT.aigenerate(cfg.schema, conversacion; kw...)
        catch e
            verbose && println("   [LLM ERROR] Fallo de conexión/timeout en ReAct: $e")
            push!(traza_turno, "  Paso $paso ERROR_API: $e")
            break
        end
        dt = time() - t0
        registrar_uso_respuesta!(met, resp, dt)
        texto = String(strip(resp.content === nothing ? "" : string(resp.content)))
        push!(traza_turno, "  Paso $paso ($(round(dt, digits=1))s): " * replace(texto, "\n" => " | "))
        verbose && println("   [ReAct T$turno P$paso] " * replace(texto, "\n" => " | "))

        # 1) ¿Emitió una decisión final?
        final_txt = extraer_respuesta_final_react(texto)
        dec = final_txt !== nothing ? parsear_decision_combate(final_txt) : nothing
        accion_tmp = extraer_accion_react(texto)
        if dec === nothing && accion_tmp !== nothing && uppercase(accion_tmp.nombre) in ("ATACAR", "MANTENER")
            # Desviación de formato típica en modelos pequeños: usó Action: ATACAR(...) en lugar de Respuesta final:
            met.errores_formato_react += 1
            if paso == cfg.max_pasos_react
                dec = parsear_decision_combate(texto)
            else
                push!(traza_turno, "  !! ERROR_FORMATO_REACT (usó Action para decisión final)")
                push!(conversacion, PT.AIMessage(texto))
                push!(conversacion, PT.UserMessage("Observation: Formato incorrecto. Para atacar o mantener escribe 'Respuesta final: ATACAR(o, d)' o 'Respuesta final: MANTENER'."))
                continue
            end
        elseif dec === nothing && accion_tmp === nothing
            dec_directa = parsear_decision_combate(texto)
            if dec_directa !== nothing && paso == cfg.max_pasos_react
                met.errores_formato_react += 1
                dec = dec_directa
            end
        end

        if dec !== nothing
            tipo, o, d = dec
            if tipo == :mantener
                ag.intencion_ataque = nothing
                met.decisiones_mantener += 1
                push!(traza_turno, "  => EJECUTADO: MANTENER")
                push!(met.trazas, join(traza_turno, "\n"))
                return 0.0
            else
                # PUNTO DE CONTROL (Tema 6 Sec. 2.3): verificar legalidad estricta
                if (o, d) in opciones
                    ag.intencion_ataque = (o, d)
                    met.decisiones_atacar += 1
                    u_eq = calcular_utilidad_bdi(ag, mapa[o], mapa[d], mapa)
                    if u_eq < 0.0
                        met.ataques_utilidad_negativa += 1
                    end
                    marca_u = u_eq < 0.0 ? " [INCOHERENCIA_ESTRATEGICA u_BDI=$(round(u_eq, digits=2))]" : " [u_BDI_eq=$(round(u_eq, digits=2))]"
                    push!(traza_turno, "  => EJECUTADO: ATACAR($o, $d)$marca_u")
                    push!(met.trazas, join(traza_turno, "\n"))
                    return u_eq
                else
                    # ALUCINACIÓN DE ACCIÓN ILEGAL
                    met.alucinaciones_accion_ilegal += 1
                    obs = "ERROR: ATACAR($o, $d) es ILEGAL. Ataques legales válidos: $(join(["($a,$b)" for (a,b) in sort(opciones)], ", ")) o MANTENER."
                    push!(traza_turno, "  !! ALUCINACION_ILEGAL: ATACAR($o, $d)")
                    verbose && println("   [Guardrail] Alucinación ilegal detectada: ATACAR($o, $d)")
                    push!(conversacion, PT.AIMessage(texto))
                    push!(conversacion, PT.UserMessage("Observation: $obs"))
                    continue
                end
            end
        end

        # 2) ¿Invocó una herramienta ReAct?
        accion = extraer_accion_react(texto)
        push!(conversacion, PT.AIMessage(texto))
        if accion === nothing
            met.errores_formato_react += 1
            push!(traza_turno, "  !! ERROR_FORMATO_REACT")
            push!(conversacion, PT.UserMessage(
                "Formato no reconocido. Responde exactamente con:\nThought: ...\nAction: simular_combate(\"o,d\")\no bien:\nThought: ...\nRespuesta final: ATACAR(o, d) / MANTENER"
            ))
            continue
        end

        if !haskey(herramientas, accion.nombre)
            met.herramientas_inexistentes += 1
            push!(traza_turno, "  !! HERRAMIENTA_INEXISTENTE: $(accion.nombre)")
            push!(conversacion, PT.UserMessage(
                "Observation: la herramienta '$(accion.nombre)' no existe. Disponibles: consultar_mapa, consultar_diplomacia, simular_combate."
            ))
            continue
        end

        met.herramientas_invocadas[accion.nombre] = get(met.herramientas_invocadas, accion.nombre, 0) + 1
        obs = herramientas[accion.nombre](accion.argumento)
        push!(traza_turno, "  Observation($(accion.nombre)): " * replace(obs, "\n" => " ; "))
        verbose && println("   [Tool $(accion.nombre)(\"$(accion.argumento)\")] -> " * first(replace(obs, "\n" => " ; "), 120))
        aviso_final = paso == cfg.max_pasos_react - 1 ?
            " | Último paso: responde 'Respuesta final: ATACAR(o, d)' o 'Respuesta final: MANTENER'." : ""
        push!(conversacion, PT.UserMessage("Observation: $obs$aviso_final"))
    end

    # Fallback conservador (Tema 6 / Clase 7): si agota pasos sin decisión legal -> MANTENER
    met.fallbacks_accion += 1
    ag.intencion_ataque = nothing
    met.decisiones_mantener += 1
    push!(traza_turno, "  => FALLBACK_CONSERVADOR: MANTENER")
    push!(met.trazas, join(traza_turno, "\n"))
    return 0.0
end

# ------------------------------------------------------------------------------
# 6. NEGOCIACIÓN FIPA-ACL CON `airetry!` — PATRÓN `clase6.jl` PARTE B
# ------------------------------------------------------------------------------
# Demuestra el mecanismo oficial `AIGenerate` + `run!` + `airetry!` + `last_output`
# de PromptingTools.Experimental.AgentTools para garantizar formato FIPA estricto
# (y evidenciar que formato válido no impide incoherencia estratégica posterior).

function responder_propose_llm!(
    receptor::AgenteBDI,
    msg::MensajeFIPA,
    agentes::Vector{AgenteBDI},
    mapa::Dict{Int, Territorio},
    turno::Int,
    cfg::ConfigLLM,
    met::MetricasLLM;
    verbose::Bool=false,
)
    met.decisiones_diplomaticas += 1
    conf = round(receptor.creencias.confianza[msg.emisor], digits=2)
    atq = receptor.creencias.ataques_recibidos[msg.emisor]
    pacto_desc = msg.tipo_pacto == :ataque_conjunto ?
        "ATAQUE_CONJUNTO contra Ag.$(msg.objetivo)" : "NO_AGRESION"

    prompt = """
    Micro-Risk T$turno, eres Ag.$(receptor.id). Ag.$(msg.emisor) te envía PROPOSE: $pacto_desc (3 turnos).
    Tu confianza en Ag.$(msg.emisor)=$conf, ataques sufridos=$atq, deseo=$(first(receptor.deseos)).
    Responde EXACTAMENTE en 2 líneas:
    Thought: <breve>
    Decision: AGREE
    o
    Thought: <breve>
    Decision: REFUSE
    """

    kw = kwargs_promptingtools(cfg)
    t0 = time()
    reintentos_hechos = Ref(0)
    texto_final = ""
    exito_formato = false

    try
        llamada = AIGenerate(cfg.schema, prompt; kw...)
        run!(llamada)
        dt1 = time() - t0
        registrar_uso_respuesta!(met, last_message(llamada), dt1)

        condicion_ok(txt) = occursin(r"Decision:\s*(AGREE|REFUSE)\b"i, txt)
        if !condicion_ok(String(last_output(llamada)))
            t_retry = time()
            airetry!(
                llamada,
                "Formato inválido. Responde ÚNICAMENTE con 'Decision: AGREE' o 'Decision: REFUSE'.";
                max_retries = cfg.max_reintentos_fipa,
                retry_delay = 0,
                verbose = false,
                throw = false,
            ) do call
                reintentos_hechos[] += 1
                condicion_ok(String(last_output(call)))
            end
            dt2 = time() - t_retry
            met.llamadas_llm += max(1, reintentos_hechos[] - 1)
            met.tiempo_total_s += dt2
            if condicion_ok(String(last_output(llamada)))
                met.errores_formato_fipa_recuperados += 1
            end
        end
        texto_final = String(strip(last_output(llamada)))
        exito_formato = condicion_ok(texto_final)
    catch e
        verbose && println("   [LLM FIPA ERROR] $e -> fallback REFUSE")
        exito_formato = false
    end

    if !exito_formato
        met.fallbacks_fipa += 1
        push!(met.trazas, "[Turno $turno | FIPA Respuesta Ag.$(receptor.id) a Ag.$(msg.emisor)] FALLBACK -> REFUSE | raw=$(replace(texto_final, "\n" => " "))")
        return false
    end

    m = match(r"Decision:\s*(AGREE|REFUSE)\b"i, texto_final)
    acepta = uppercase(m.captures[1]) == "AGREE"
    push!(met.trazas, "[Turno $turno | FIPA Respuesta Ag.$(receptor.id) a Ag.$(msg.emisor) ($pacto_desc)] $(acepta ? "AGREE" : "REFUSE") (reintentos=$(reintentos_hechos[])) | " * replace(texto_final, "\n" => " | "))
    return acepta
end

function proponer_pacto_llm!(
    ag::AgenteBDI,
    agentes::Vector{AgenteBDI},
    mapa::Dict{Int, Territorio},
    turno::Int,
    cfg::ConfigLLM,
    met::MetricasLLM;
    verbose::Bool=false,
)
    vivos = [otro.id for otro in agentes if otro.id != ag.id && esta_vivo(otro.id, mapa)]
    isempty(vivos) && return nothing

    met.decisiones_diplomaticas += 1
    rivales_info = join([
        "Ag.$v(conf=$(round(ag.creencias.confianza[v], digits=2)),atq=$(ag.creencias.ataques_recibidos[v]))"
        for v in vivos
    ], ", ")
    ejemplo_rec = first(vivos)
    prompt = """
    Micro-Risk T$turno, eres Ag.$(ag.id) sin pacto. Rivales vivos: $rivales_info.
    ¿Propones pacto FIPA? Responde EXACTAMENTE en 2 líneas:
    Thought: <breve>
    Decision: PROPOSE($ejemplo_rec, NO_AGRESION)
    o Decision: PROPOSE(id_aliado, ATAQUE_CONJUNTO, id_objetivo)
    o Decision: NO_PROPONER
    """

    kw = kwargs_promptingtools(cfg)
    t0 = time()
    reintentos_hechos = Ref(0)
    texto_final = ""
    patron = r"(?:Decision|Propuesta):\s*(NO_PROPONER|PROPOSE\s*\(\s*(?:Ag\.)?\s*\d+\s*,\s*(?:NO_AGRESION|ATAQUE_CONJUNTO\s*,\s*(?:Ag\.)?\s*\d+)\s*\))"i
    exito_formato = false

    try
        llamada = AIGenerate(cfg.schema, prompt; kw...)
        run!(llamada)
        dt1 = time() - t0
        registrar_uso_respuesta!(met, last_message(llamada), dt1)

        if !occursin(patron, String(last_output(llamada)))
            t_retry = time()
            airetry!(
                llamada,
                "Formato inválido. Escribe SOLO 'Decision: PROPOSE($ejemplo_rec, NO_AGRESION)', 'Decision: PROPOSE(id, ATAQUE_CONJUNTO, obj)' o 'Decision: NO_PROPONER'.";
                max_retries = cfg.max_reintentos_fipa,
                retry_delay = 0,
                verbose = false,
                throw = false,
            ) do call
                reintentos_hechos[] += 1
                occursin(patron, String(last_output(call)))
            end
            dt2 = time() - t_retry
            met.llamadas_llm += max(1, reintentos_hechos[] - 1)
            met.tiempo_total_s += dt2
            if occursin(patron, String(last_output(llamada)))
                met.errores_formato_fipa_recuperados += 1
            end
        end
        texto_final = String(strip(last_output(llamada)))
        exito_formato = occursin(patron, texto_final)
    catch e
        verbose && println("   [LLM FIPA PROPOSE ERROR] $e -> NO_PROPONER")
        exito_formato = false
    end

    if !exito_formato
        met.fallbacks_fipa += 1
        push!(met.trazas, "[Turno $turno | FIPA Propuesta Ag.$(ag.id)] FALLBACK -> NO_PROPONER | raw=$(replace(texto_final, "\n" => " "))")
        return nothing
    end

    if occursin(r"(?:Decision|Propuesta):\s*NO_PROPONER\b"i, texto_final)
        push!(met.trazas, "[Turno $turno | FIPA Propuesta Ag.$(ag.id)] NO_PROPONER (reintentos=$(reintentos_hechos[]))")
        return nothing
    end

    m_conj = match(r"PROPOSE\s*\(\s*(?:Ag\.)?\s*(\d+)\s*,\s*ATAQUE_CONJUNTO\s*,\s*(?:Ag\.)?\s*(\d+)\s*\)"i, texto_final)
    if m_conj !== nothing
        rec = parse(Int, m_conj.captures[1])
        obj = parse(Int, m_conj.captures[2])
        # Validación formal: receptor y objetivo deben ser agentes vivos distintos entre sí y de ag.id
        if rec in vivos && obj in vivos && rec != obj
            push!(met.trazas, "[Turno $turno | FIPA Propuesta Ag.$(ag.id)] PROPOSE(Ag.$rec, ATAQUE_CONJUNTO, Ag.$obj)")
            return MensajeFIPA(ag.id, rec, :propose, :ataque_conjunto, obj, turno)
        else
            met.alucinaciones_diplomaticas += 1
            push!(met.trazas, "[Turno $turno | FIPA Propuesta Ag.$(ag.id)] !! ALUCINACION_DIPLOMATICA: PROPOSE($rec, ATAQUE_CONJUNTO, $obj)")
            verbose && println("   [Guardrail FIPA] Alucinación diplomática: PROPOSE($rec, ATAQUE_CONJUNTO, $obj)")
            return nothing
        end
    end

    m_noag = match(r"PROPOSE\s*\(\s*(?:Ag\.)?\s*(\d+)\s*,\s*NO_AGRESION\s*\)"i, texto_final)
    if m_noag !== nothing
        rec = parse(Int, m_noag.captures[1])
        if rec in vivos
            push!(met.trazas, "[Turno $turno | FIPA Propuesta Ag.$(ag.id)] PROPOSE(Ag.$rec, NO_AGRESION)")
            return MensajeFIPA(ag.id, rec, :propose, :no_agresion, 0, turno)
        else
            met.alucinaciones_diplomaticas += 1
            push!(met.trazas, "[Turno $turno | FIPA Propuesta Ag.$(ag.id)] !! ALUCINACION_DIPLOMATICA: PROPOSE($rec, NO_AGRESION)")
            verbose && println("   [Guardrail FIPA] Alucinación diplomática: PROPOSE($rec, NO_AGRESION)")
            return nothing
        end
    end

    met.fallbacks_fipa += 1
    return nothing
end
