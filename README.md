# ARCADE-GAME-8086



\# SPACE RACE - Juego arcade para 8086



Juego para dos jugadores escrito en ensamblador 8086 (TASM). Usa el modo gráfico

CGA 320x200 con 4 colores, el teclado leído por INT 09h, el altavoz del PC y el

reloj del BIOS para medir los 60 segundos de cada partida.



Proyecto final de Arquitectura de Computadoras, basado en la serie

"8086 Assembly - Pong" (Programming Dimension).



\## Video



\[Enlace de YouTube](PEGAR\_ENLACE\_AQUI)



\## Requisitos



\- DOSBox 0.74 o superior, o emu8086.

\- TASM 4.x y TLINK (Turbo Assembler de Borland), o equivalentes compatibles.



\## Ensamblar y ejecutar



Desde la carpeta del proyecto, dentro de DOSBox:



```

tasm space.asm

tlink space.obj

space.exe

```



Si usas emu8086, abre `space.asm` y compílalo desde el menú de ensamblado.



\### Configuración recomendada de DOSBox



En `dosbox.conf`, sección `\[cpu]`:



```

cycles=max

```



Con un valor bajo el juego va lento y el tiempo de partida se nota irregular.



\## Controles



| Acción                   | Tecla                |

|--------------------------|----------------------|

| Jugador 1 sube / baja    | W / S                |

| Jugador 2 sube / baja    | Flecha arriba / abajo|

| Activar rival CPU (título) | C                  |

| Iniciar partida          | ENTER                |

| Volver al título         | ESC (durante la partida) |

| Reiniciar (pantalla final) | R                  |

| Salir                    | ESC (en el título o final) |



Ambos jugadores pueden moverse al mismo tiempo.



\## Reglas



\- Cada nave sube o baja en su lado de la pantalla para llegar a la línea de meta.

\- Llegar a la meta suma 1 punto y la nave reaparece abajo.

\- Si una nave choca con un obstáculo, desaparece unos segundos, explota y todos

&#x20; los obstáculos vuelven a su posición inicial.

\- Al llegar a 3 puntos, aparecen 4 obstáculos más y todos se mueven más rápido.

\- El jugador que va ganando recibe un bono de velocidad en sus obstáculos.

\- La partida dura 60 segundos. Gana quien tenga más puntos.



\## Modificaciones implementadas



\- \*\*Obstáculos con sprites:\*\* meteorito, misil, planeta y nave enemiga, cada uno

&#x20; con su propia matriz de 12x12 y su paleta.

\- \*\*Naves con sprite y paleta propia\*\* para cada jugador.

\- \*\*Tiempo real de 60 s\*\* con INT 1Ah. La línea central se encoge con el tiempo.

\- \*\*Entorno espacial:\*\* fondo de estrellas parpadeantes, Sol al centro, Tierra

&#x20; (lado J1) y Marte (lado J2).

\- \*\*Explosión de tres etapas\*\* al chocar, con barrido de sonido no bloqueante.

\- \*\*Dificultad adaptativa:\*\* bono de velocidad para el jugador que va ganando, y

&#x20; modo difícil al llegar a 3 puntos.

\- \*\*Rival CPU\*\* para el jugador 2, con detección de amenazas.

\- \*\*Sonido en el PC Speaker:\*\* punto, choque y barrido de explosión.

\- \*\*Pantallas de título y final\*\* con el ganador o empate.



\## Estructura del código



El archivo `space.asm` sigue esta organización:



1\. `.DATA`: constantes, variables, sprites, paletas y mensajes.

2\. `.CODE`:

&#x20;  - `MAIN`: bucle de estados (título, partida, final).

&#x20;  - Video y sincronización: `SET\_VIDEO\_04H`, `WAIT\_VSYNC`.

&#x20;  - Teclado: `KB\_HANDLER`, `INSTALL\_KB`, `RESTORE\_KB`.

&#x20;  - Sonido: `SND\_\*`, `START\_EXPLOSION\_SOUND`, `SOUND\_TICK`, `SOUND\_SCORE`.

&#x20;  - Pantallas: `SCREEN\_TITLE`, `SCREEN\_GAMEOVER`.

&#x20;  - Partida: `FRAME\_PLAYING`, `READ\_INPUTS`, `AI\_PLAYER`, `CHECK\_GOALS`,

&#x20;    `CHECK\_COLLISIONS`, `CHECK\_DIFFICULTY`.

&#x20;  - Obstáculos: `UPDATE\_ASTEROIDS`, `HIT\_ASTEROID`, `RESET\_OBSTACLES`.

&#x20;  - Gráficos: `PLOT\_PIXEL`, `PUT\_PIXEL`, `DRAW\_BOX`, `DRAW\_DISK`, `DRAW\_SPRITE`.

&#x20;  - Texto y utilidades: `PRINT\_AT`, `PRINT\_NUM`, `PAUSE\_FRAME`.



Cada rutina tiene una cabecera que indica su función, sus entradas y sus salidas.



\## Autores



\- \[Nombre del integrante 1]

\- \[Nombre del integrante 2]



Profesor: \[Nombre]. Escuela de Ciencias Matemáticas y Computacionales,

Universidad Yachay Tech.

