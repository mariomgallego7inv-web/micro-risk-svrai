# Micro-Risk (SVRAI)

Simulación multi-agente en **Julia puro** inspirada en *Risk* para analizar el surgimiento de coaliciones, la gestión dinámica de la confianza y el impacto de la traición bajo arquitectura deliberativa **BDI + Utilidad**, comunicación **FIPA-ACL** y **Teoría de Juegos** (Dilema del Prisionero Iterado).

Trabajo final de la asignatura **Síntesis, Verificación y Razonamiento de Agentes Inteligentes (SVRAI 2026–27)** — MULCIA, Universidad de Sevilla.

## Estructura del repositorio

```text
micro-risk-svrai/
├── docs/
│   └── memoria.tex                              # Memoria formal completa en LaTeX (Hitos 1, 2 y 3)
├── results/
│   ├── resumen_escenarios.csv                   # Métricas globales de los 16 escenarios (Bloques A-C)
│   ├── metricas_perfiles.csv                    # Métricas por perfil (victoria, supervivencia, utilidad, traiciones)
│   ├── sensibilidad_oportunista.csv             # Barrido de sensibilidad sobre penalización δ (Bloque D)
│   ├── fig1_ablacion_y_lineas_base.{svg,png}    # BDI vs líneas base, ablación FIPA y escenario mixto
│   ├── fig2_dilema_prisionero_y_homogeneos.{svg,png} # Estabilidad homogénea e invasión 2v1
│   ├── fig3_comunicacion_y_alianzas.{svg,png}   # Coste comunicativo FIPA y fidelidad de acuerdos
│   └── fig4_sensibilidad_traicion.{svg,png}     # Sensibilidad a la penalización por traición δ
├── src/
│   ├── hito1/
│   │   └── microRisk_hito1.jl                   # Entorno base y agentes sin comunicación (MVP)
│   ├── hito2/
│   │   ├── bdi_tipos.jl                         # Creencias, Deseos, Intenciones, pactos, mensajes y métricas
│   │   ├── comunicacion_fipa.jl                 # Protocolo FIPA (:propose, :agree, :refuse) por inbox y Val
│   │   ├── roles_utilidad.jl                    # Utilidad BDI, deseos dinámicos, roles y actualización de T_ij
│   │   └── simulacion_hito2.jl                  # Motor de turnos (3 fases) y torneo Monte Carlo mixto
│   └── hito3/
│       ├── experimentos_hito3.jl                # Batería Monte Carlo (9.800 partidas) -> CSV en results/
│       └── generar_graficas.jl                  # Generador de gráficas vectoriales SVG en Julia puro
├── .gitignore
└── README.md
```

## Estado del proyecto
- **Hito 1 (MVP):** Grafo simétrico de 6 nodos (octaedro), combate probabilístico $P \in [0,1]$, bucle de turnos y comparación de agentes `:aleatorio`, `:reactivo` y `:utilidad` mediante simulaciones Monte Carlo.
- **Hito 2 (Arquitectura BDI y Negociación):** Creencias subjetivas con matriz de confianza $T_{ij} \in [0,1]$ e historial de agresiones, deseos dinámicos (`:control_territorial` / `:supervivencia`), paso real de mensajes FIPA (`:propose`, `:agree`, `:refuse`) sin memoria compartida mediante despacho múltiple, coaliciones 2v1 (`:no_agresion` y `:ataque_conjunto`) y formalización de perfiles (`:cooperativo`, `:oportunista`, `:rencoroso`).
- **Hito 3 (Experimentación, Análisis y Memoria):** Batería experimental de **9.800 partidas** (escenarios homogéneos, mixto BDI, invasión 2v1, ablación frente a líneas base y sensibilidad de $\delta$), exportación de resultados a CSV, 4 gráficas comparativas en `results/` y memoria académica en `docs/memoria.tex`.

## Requisitos y reproducción

No se requieren paquetes externos de Julia (solo librerías estándar `Random`, `Statistics` y `Printf`; probado en Julia 1.13.1):

```bash
# Hito 1: demostración paso a paso y torneo línea base (300 partidas)
julia src/hito1/microRisk_hito1.jl

# Hito 2: traza diplomática (semilla 7) y torneo mixto BDI (300 partidas)
julia src/hito2/simulacion_hito2.jl

# Hito 3: batería experimental completa (9.800 partidas) -> genera CSVs en results/
julia src/hito3/experimentos_hito3.jl

# Hito 3: generación de las 4 gráficas vectoriales SVG en results/
julia src/hito3/generar_graficas.jl
```

Para compilar la memoria final (`docs/memoria.tex`) en PDF, basta con subir el repositorio (o `docs/` junto a `results/*.png`) a **Overleaf** o compilar localmente con `pdflatex memoria.tex` desde `docs/`.
