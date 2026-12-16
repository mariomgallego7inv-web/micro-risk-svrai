# Micro-Risk (SVRAI)

Simulación multi-agente en **Julia puro** inspirada en *Risk* para analizar el surgimiento de coaliciones, la gestión dinámica de la confianza y el impacto de la traición bajo arquitectura deliberativa **BDI + Utilidad**, comunicación **FIPA-ACL** y **Teoría de Juegos** (Dilema del Prisionero Iterado).

Trabajo final de la asignatura **Síntesis, Verificación y Razonamiento de Agentes Inteligentes (SVRAI 2026–27)** — MULCIA, Universidad de Sevilla.

## Estructura del repositorio

```text
micro-risk-svrai/
├── docs/
│   └── memoria.tex                              # Memoria formal completa en LaTeX (Hitos 1, 2, 3 y 4)
├── results/
│   ├── resumen_escenarios.csv                   # Métricas globales de los 16 escenarios (Bloques A-C)
│   ├── metricas_perfiles.csv                    # Métricas por perfil (victoria, supervivencia, utilidad, traiciones)
│   ├── sensibilidad_oportunista.csv             # Barrido de sensibilidad sobre penalización δ (Bloque D)
│   ├── hito4_comparativa_cuantitativa.csv       # Comparativa pareada LLM ReAct vs BDI Control (N=20, T=6)
│   ├── hito4_telemetria_llm.csv                 # Telemetría por partida (llamadas, tokens, airetry!, alucinaciones)
│   ├── traza_cualitativa_hito4.txt              # Traza cualitativa completa de la semilla 7 (Thought/Action/Obs)
│   ├── fig1_ablacion_y_lineas_base.{svg,png}    # BDI vs líneas base, ablación FIPA y escenario mixto
│   ├── fig2_dilema_prisionero_y_homogeneos.{svg,png} # Estabilidad homogénea e invasión 2v1
│   ├── fig3_comunicacion_y_alianzas.{svg,png}   # Coste comunicativo FIPA y fidelidad de acuerdos
│   ├── fig4_sensibilidad_traicion.{svg,png}     # Sensibilidad a la penalización por traición δ
│   └── fig5_evaluacion_llm_react.{svg,png}      # Hito 4: LLM ReAct vs BDI y auditoría de alucinaciones
├── src/
│   ├── hito1/
│   │   └── microRisk_hito1.jl                   # Entorno base y agentes sin comunicación (MVP)
│   ├── hito2/
│   │   ├── bdi_tipos.jl                         # Creencias, Deseos, Intenciones, pactos, mensajes y métricas
│   │   ├── comunicacion_fipa.jl                 # Protocolo FIPA (:propose, :agree, :refuse) por inbox y Val
│   │   ├── roles_utilidad.jl                    # Utilidad BDI, deseos dinámicos, roles y actualización de T_ij
│   │   └── simulacion_hito2.jl                  # Motor de turnos (3 fases) y torneo Monte Carlo mixto
│   ├── hito3/
│   │   ├── experimentos_hito3.jl                # Batería Monte Carlo (9.800 partidas) -> CSV en results/
│   │   └── generar_graficas.jl                  # Generador de gráficas vectoriales SVG (fig1..fig4) en Julia puro
│   └── hito4/
│       ├── Project.toml                         # Entorno aislado del Hito 4 (PromptingTools.jl)
│       ├── agente_llm_react.jl                  # Agente ReAct manual, 3 herramientas, airetry! y guardrail
│       ├── experimentos_hito4.jl                # Demostración cualitativa y lote pareado de 20 partidas LLM vs BDI
│       └── generar_grafica_hito4.jl             # Generador de fig5_evaluacion_llm_react.svg en Julia puro
├── .gitignore
└── README.md
```

## Estado del proyecto
- **Hito 1 (MVP):** Grafo simétrico de 6 nodos (octaedro), combate probabilístico $P \in [0,1]$, bucle de turnos y comparación de agentes `:aleatorio`, `:reactivo` y `:utilidad` mediante simulaciones Monte Carlo.
- **Hito 2 (Arquitectura BDI y Negociación):** Creencias subjetivas con matriz de confianza $T_{ij} \in [0,1]$ e historial de agresiones, deseos dinámicos (`:control_territorial` / `:supervivencia`), paso real de mensajes FIPA (`:propose`, `:agree`, `:refuse`) sin memoria compartida mediante despacho múltiple, coaliciones 2v1 (`:no_agresion` y `:ataque_conjunto`) y formalización de perfiles (`:cooperativo`, `:oportunista`, `:rencoroso`).
- **Hito 3 (Experimentación, Análisis y Memoria):** Batería experimental de **9.800 partidas** (escenarios homogéneos, mixto BDI, invasión 2v1, ablación frente a líneas base y sensibilidad de $\delta$), exportación de resultados a CSV, 4 gráficas comparativas en `results/` y memoria académica en `docs/memoria.tex`.
- **Hito 4 (Extensión Agente LLM ReAct — Tema 6):** Integración de un agente deliberativo `:llm_react` con `PromptingTools.jl` (`CustomOpenAISchema`, bucle ReAct manual `Thought -> Action -> Observation -> Respuesta final` con 3 herramientas de consulta, recuperación de formato FIPA mediante `airetry!` y guardrail de legalidad). Evaluado cualitativa y cuantitativamente en un lote pareado de **20 partidas** (`llama3.2` local) frente al control BDI formal, generando la Figura 5 y auditoría de alucinaciones en 3 niveles.

## Requisitos y reproducción

Los **Hitos 1–3** no requieren paquetes externos de Julia (solo librerías estándar `Random`, `Statistics` y `Printf`; probado en Julia 1.13.1). El **Hito 4** utiliza un entorno aislado en `src/hito4/Project.toml` con `PromptingTools.jl` y Ollama en local (`http://localhost:11434/v1`, modelo `llama3.2`), parametrizable para cualquier servidor compatible con OpenAI mediante `LLM_URL`, `LLM_MODEL` y `LLM_API_KEY`:

```bash
# Hito 1: demostración paso a paso y torneo línea base (300 partidas)
julia src/hito1/microRisk_hito1.jl

# Hito 2: traza diplomática (semilla 7) y torneo mixto BDI (300 partidas)
julia src/hito2/simulacion_hito2.jl

# Hito 3: batería experimental completa (9.800 partidas) -> genera CSVs en results/
julia src/hito3/experimentos_hito3.jl

# Hito 3: generación de las 4 gráficas vectoriales SVG en results/
julia src/hito3/generar_graficas.jl

# Hito 4: instalar dependencia en entorno aislado (solo la primera vez)
julia --project=src/hito4 -e 'using Pkg; Pkg.instantiate()'

# Hito 4: traza cualitativa (semilla 7) + lote pareado de 20 partidas LLM vs BDI
# (Variables opcionales: LLM_URL, LLM_MODEL, LLM_API_KEY, HITO4_N_PARTIDAS, HITO4_MAX_TICKS)
julia --project=src/hito4 src/hito4/experimentos_hito4.jl

# Hito 4: generación de la Figura 5 vectorial en results/
julia src/hito4/generar_grafica_hito4.jl
```

Para compilar la memoria final (`docs/memoria.tex`) en PDF, basta con subir el repositorio (o `docs/` junto a `results/*.png`) a **Overleaf** o compilar localmente con `pdflatex memoria.tex` desde `docs/`.
