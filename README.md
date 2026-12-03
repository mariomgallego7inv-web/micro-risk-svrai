# Micro-Risk (SVRAI)

Simulación multi-agente en **Julia** inspirada en *Risk* para analizar cooperación, confianza y traición bajo arquitectura **BDI** y **Teoría de Juegos**.

## Estado actual
- **Hito 1 (MVP):** Grafo simétrico de 6 nodos, combate probabilístico $P \in [0,1]$, bucle de turnos y comparación de agentes `:aleatorio`, `:reactivo` y `:utilidad` mediante simulaciones Monte Carlo.
- **Siguiente paso (Hito 2):** Creencias (incluyendo matriz de confianza), actos de habla inspirados en FIPA (`propose`, `agree`, `refuse`) y roles estratégicos (*Cooperativo*, *Oportunista*, *Rencoroso*).

## Ejecución del Hito 1
```bash
julia src/mvp_hito1.jl