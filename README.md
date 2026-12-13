# Micro-Risk (SVRAI)

Simulación multi-agente en **Julia** inspirada en *Risk* para analizar el surgimiento de coaliciones, la gestión dinámica de la confianza y el impacto de la traición bajo arquitectura deliberativa **BDI**, comunicación **FIPA-ACL** y **Teoría de Juegos**.

## Estructura del repositorio

```text
micro-risk-svrai/
├── docs/
│   └── memoria.tex             # Documentación formal en LaTeX (pendiente - Hito 3)
├── results/                    # Salidas experimentales (CSV y gráficas)
├── src/
│   ├── hito1/
│   │   └── microRisk_hito1.jl  # Entorno base y agentes sin comunicación
│   └── hito2/
│       ├── bdi_tipos.jl        # Creencias, Deseos, Intenciones, pactos y mensajes
│       ├── comunicacion_fipa.jl# Protocolo de negociación (:propose, :agree, :refuse)
│       ├── roles_utilidad.jl   # Utilidad BDI, perfiles estratégicos y confianza T_ij
│       └── simulacion_hito2.jl # Motor de turnos (3 fases) y torneo Monte Carlo mixto
├── .gitignore
└── README.md
```

## Estado actual
- **Hito 1 (MVP):** Grafo simétrico de 6 nodos, combate probabilístico $P \in [0,1]$, bucle de turnos y comparación de agentes `:aleatorio`, `:reactivo` y `:utilidad` mediante simulaciones Monte Carlo.
- **Hito 2 (Arquitectura BDI y Negociación):** Implementación modular de creencias subjetivas con matriz de confianza $T_{ij} \in [0,1]$, protocolo FIPA (`:propose`, `:agree`, `:refuse`), coaliciones dinámicas 2v1 (`:no_agresion` y `:ataque_conjunto`) y formalización de perfiles estratégicos (`:cooperativo`, `:oportunista`, `:rencoroso`).
- **Siguiente paso (Hito 3):** Batería de simulaciones Monte Carlo en escenarios homogéneos, mixtos y frente a línea base con exportación de métricas a CSV en `results/`.

## Ejecución del Hito 1
```bash
julia src/hito1/microRisk_hito1.jl
```

## Ejecución del Hito 2
```bash
julia src/hito2/simulacion_hito2.jl
```