; ============================================================================
; SPACE RACE - 8086 (TASM / DOSBox / emu8086)
; Modo CGA 04h (320x200, 4 colores), paleta 1: negro, cian, magenta, blanco.
;
; Juego para dos jugadores. Cada nave sube o baja en su lado de la pantalla
; para llegar a la linea de meta superior. Los obstaculos (meteorito, misil,
; planeta y nave enemiga) cruzan la pantalla. Si una nave choca, desaparece un
; momento, explota y todos los obstaculos vuelven a su posicion inicial.
; Cuando un jugador llega a 3 puntos, aparecen 4 obstaculos mas y todos se
; mueven mas rapido.
; El jugador 2 puede ser humano o una CPU (tecla C en el titulo).
;
; Tiempo de partida: 60 segundos reales (INT 1Ah).
; Dificultad adaptativa: el jugador que va ganando recibe obstaculos mas rapidos.
; ============================================================================
.MODEL SMALL
.STACK 100h

.DATA
    ; ========================================================================
    ; ESTADOS Y CONTROL GENERAL
    ; ========================================================================
    STATE_TITLE     EQU 0               ; Pantalla de titulo
    STATE_PLAYING   EQU 1               ; Partida en curso
    STATE_GAMEOVER  EQU 2               ; Pantalla final con el ganador
    GAME_STATE      DB STATE_TITLE      ; Estado actual del programa
    EXIT_REQ        DB 0                ; 1 = salir del programa

    ; ========================================================================
    ; TECLADO (INT 09h). KEYS guarda 1 si la tecla esta presionada.
    ; ========================================================================
    KEYS            DB 128 DUP(0)       ; Un byte por scancode (0..7Fh)
    OLD_KB          DD 0                ; Vector original de INT 09h (offset y segmento)

    SC_ESC          EQU 01h             ; Scancodes de las teclas que usamos
    SC_R            EQU 13h
    SC_W            EQU 11h
    SC_S            EQU 1Fh
    SC_ENTER        EQU 1Ch
    SC_UP           EQU 48h             ; Flecha arriba
    SC_DOWN         EQU 50h             ; Flecha abajo
    SC_C            EQU 2Eh             ; Tecla C: activa o desactiva la CPU en el titulo

    ; ========================================================================
    ; GEOMETRIA DE LA PANTALLA (320x200)
    ; ========================================================================
    SCREEN_W        EQU 320
    SCREEN_H        EQU 200
    TOP_GOAL_Y      EQU 16              ; Fila de la linea de meta
    MIN_SHIP_Y      EQU 18              ; Si la nave llega a esta Y o menos, anota punto
    MAX_SHIP_Y      EQU 166             ; Y mas baja que puede tener una nave
    START_Y         EQU 166             ; Y donde reaparece una nave
    BOTTOM_Y        EQU 186             ; Base fija de la linea de tiempo

    ; ========================================================================
    ; ENTORNO: Sol al centro, Tierra (lado J1) y Marte (lado J2)
    ; ========================================================================
    SUN_X           EQU 160
    SUN_Y           EQU 100
    EARTH_X         EQU 18
    EARTH_Y         EQU 100
    EARTH_R         EQU 14
    MARS_X          EQU 302
    MARS_Y          EQU 100
    MARS_R          EQU 12

    ; ========================================================================
    ; ESTRELLAS DEL FONDO
    ; Cada estrella tiene X, Y y un color base. Parpadean usando FRAME_CNT.
    ; ========================================================================
    STAR_COUNT      EQU 40
    STAR_X          DW STAR_COUNT DUP(0)    ; Coordenada X de cada estrella
    STAR_Y          DW STAR_COUNT DUP(0)    ; Coordenada Y de cada estrella
    STAR_C          DW STAR_COUNT DUP(0)    ; Color base de cada estrella
    STAR_TONES      DW 1, 3, 2              ; Colores posibles: cian, blanco, magenta
    FRAME_CNT       DW 0                    ; Contador de frames (base del parpadeo)

    ; ========================================================================
    ; JUGADORES
    ; ========================================================================
    P1_X            DW 95                   ; Columna de la nave 1 (lado izquierdo)
    P1_Y            DW 166                  ; Fila de la nave 1
    P1_SCORE        DW 0
    P1_PEN          DW 0                    ; >0 = nave desaparecida (cuenta regresiva)

    P2_X            DW 215                  ; Columna de la nave 2 (lado derecho)
    P2_Y            DW 166
    P2_SCORE        DW 0
    P2_PEN          DW 0

    SHIP_W          EQU 12                  ; Tamano de la nave (igual al sprite)
    SHIP_H          EQU 12
    SHIP_STEP       EQU 3                   ; Pixeles que se mueve la nave por frame (humano)
    PENALTY_FRAMES  EQU 45                  ; Frames que la nave permanece desaparecida

    ; ========================================================================
    ; IA DEL JUGADOR 2 (rival CPU)
    ; AI_ON = 1 hace que la nave 2 la controle la CPU; 0 = la controla un humano.
    ; La IA es mas lenta que el humano (AI_STEP = 2 frente a 3) para equilibrar.
    ; ========================================================================
    AI_ON           DB 0                    ; 1 = J2 controlado por la CPU, 0 = humano
    AI_STEP         EQU 2                   ; Pixeles por frame de la IA
    AI_ZONE         EQU 24                  ; Distancia horizontal que la IA vigila
    AI_DANGER       EQU 14                  ; Distancia vertical que cuenta como amenaza

    MSG_AI_ON       DB 'C: RIVAL CPU = SI   $'
    MSG_AI_OFF      DB 'C: RIVAL CPU = NO   $'

    ; ========================================================================
    ; EXPLOSION: 3 etapas de anillo. Cada etapa dura EXP_STEP frames.
    ; ========================================================================
    EXP_STEP        EQU 15                  ; Frames por etapa (45 / 3)
    EXP_R           DW 4, 8, 12             ; Radio de cada etapa
    EXP_CLR         DW 3, 2, 1              ; Color de cada etapa: blanco, magenta, cian
    E_X             DW 0                    ; Centro X de la explosion (para DRAW_EXPLOSION)
    E_Y             DW 0                    ; Centro Y de la explosion

    ; ========================================================================
    ; SONIDO NO BLOQUEANTE
    ; El barrido de explosion avanza un paso por frame (ver SOUND_TICK).
    ; ========================================================================
    SND_DIV         DW 0                    ; Divisor actual del PIT (0 = apagado)
    SND_LEFT        DW 0                    ; Pasos que faltan del barrido

    ; ========================================================================
    ; TIEMPO REAL DE PARTIDA (INT 1Ah, 18.2 ticks por segundo)
    ; ========================================================================
    MATCH_TICKS     EQU 1092                ; 60 s x 18.2 ticks/s
    TIMER_X         EQU 159                 ; Columna de la linea central de tiempo
    TIMER_MAX_H     EQU 166                 ; Altura de la linea con tiempo completo
    MATCH_START     DW 0                    ; Tick del BIOS al empezar la partida
    MATCH_ELAPSED   DW 0                    ; Ticks transcurridos desde MATCH_START

    ; ========================================================================
    ; DIFICULTAD
    ; ========================================================================
    MAX_BONUS       EQU 3                   ; Maximo de px/frame extra para el que va ganando
    HARD_SCORE      EQU 3                   ; Puntaje que activa el modo dificil
    HARD_MODE       DW 0                    ; 0 = normal, 1 = dificil (ya activado)
    HARD_SPEED      DW 0                    ; px/frame extra para todos (0 normal, 2 dificil)

    ; ========================================================================
    ; OBSTACULOS
    ; Arrays paralelos: el indice i esta en AST_X[2i], AST_Y[2i], etc.
    ; BX y DI avanzan de 2 en 2 porque cada DW ocupa 2 bytes.
    ; Los 8 primeros estan activos desde el inicio. Los 4 ultimos (indices 8..11)
    ; empiezan inactivos y se activan al llegar a HARD_SCORE.
    ; OBS_LIMIT indica cuantos bytes del array estan en juego (16 o 24).
    ; AST_INIT_* guardan posicion y velocidad de inicio para el reinicio.
    ; ========================================================================
    AST_BASE        EQU 8                   ; Obstaculos al inicio
    AST_MAX         EQU 12                  ; Obstaculos en modo dificil
    OBS_LIMIT       DW AST_BASE*2           ; Bytes de arrays en juego (16 normal, 24 dificil)

    AST_X           DW 10,  260, 50,  220, 20,  280, 90,  190,   0,   0,   0,   0
    AST_INIT_X      DW 10,  260, 50,  220, 20,  280, 90,  190,   0,   0,   0,   0
    AST_Y           DW 32,   50, 68,   86, 104, 122, 138, 152,  76, 112, 148,  40
    AST_VX          DW 3,   -3,  2,   -3,  4,   -2,  3,   -4,   3,  -3,   2,  -4
    AST_INIT_VX     DW 3,   -3,  2,   -3,  4,   -2,  3,   -4,   3,  -3,   2,  -4
    AST_OWNER       DW 1,   2,   1,   2,   1,   2,   1,   2,    1,   2,   1,   2
    AST_W           DW 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12
    AST_H           EQU 12                  ; Alto (igual al sprite)
    AST_TYPE        DW 0,   1,   2,   3,   0,   1,   2,   3,    2,   3,   1,   0

    ; ========================================================================
    ; GENERADOR PSEUDOALEATORIO (LCG)
    ; ========================================================================
    RAND_SEED       DW 5A2Dh

    ; ========================================================================
    ; VARIABLES AUXILIARES DE DIBUJO
    ; ========================================================================
    RECT_X0         DW 0                    ; X inicial recortada (DRAW_BOX)
    RECT_XEND       DW 0                    ; X final exclusiva recortada
    RECT_Y0         DW 0                    ; Y inicial recortada
    RECT_YEND       DW 0                    ; Y final exclusiva recortada
    RECT_CLR        DW 0                    ; Color (solo se usa el byte bajo)
    BOX_X           DW 0                    ; Columna que recorre DRAW_BOX
    TEXT_CLR        DB 3                    ; Color del texto (3 = blanco)

    PIX_CLR         DB 0                    ; Color del pixel que escribe PLOT_PIXEL

    D_CX            DW 0                    ; Centro X del disco (DRAW_DISK)
    D_CY            DW 0                    ; Centro Y del disco
    D_R             DW 0                    ; Radio del disco
    D_R2            DW 0                    ; Radio al cuadrado (comparar sin raiz)
    D_CLR           DW 0                    ; Color fijo del disco
    D_DX            DW 0                    ; Desplazamiento X dentro del disco
    D_DY            DW 0                    ; Desplazamiento Y dentro del disco
    D_MODE          DW 0                    ; 0 = color fijo, 1 = patron Tierra, 2 = patron Marte

    SPR_X           DW 0                    ; X de destino del sprite (DRAW_SPRITE)
    SPR_Y           DW 0                    ; Y de destino
    SPR_SRC         DW 0                    ; Offset de la matriz de codigos
    SPR_PAL         DW 0                    ; Offset de la paleta
    SPR_ROW         DW 0                    ; Fila dentro del sprite (0..11)
    SPR_COL         DW 0                    ; Columna dentro del sprite (0..11)
    SPR_CLR         DB 0                    ; Color CGA del pixel actual

    ; ========================================================================
    ; SPRITES 12x12. Codigo 0 = transparente, el resto indexa la paleta.
    ; LABEL BYTE da nombre a los datos sin crear una etiqueta de codigo
    ; (con ':' TASM los trata como CS y no son accesibles desde DS).
    ; ========================================================================

    ; Nave de jugador. Codigos: 1 cuerpo, 2 sombra, 3 cabina, 4 llama.
    SPR_SHIP        LABEL BYTE
    DB 0,0,0,0,0,3,3,0,0,0,0,0
    DB 0,0,0,0,3,1,1,3,0,0,0,0
    DB 0,0,0,0,1,1,1,1,0,0,0,0
    DB 0,0,0,0,1,3,3,1,0,0,0,0
    DB 0,0,0,1,1,3,3,1,1,0,0,0
    DB 0,0,1,1,1,1,1,1,1,1,0,0
    DB 0,1,1,1,1,2,2,1,1,1,1,0
    DB 0,1,2,1,1,2,2,1,1,2,1,0
    DB 0,0,0,2,1,1,1,1,2,0,0,0
    DB 0,0,0,0,2,2,2,2,0,0,0,0
    DB 0,0,0,0,0,2,2,0,0,0,0,0
    DB 0,0,0,0,0,4,4,0,0,0,0,0

    ; Meteorito. Codigos: 1 roca, 2 sombra, 3 brillo.
    SPR_ROCK        LABEL BYTE
    DB 0,0,0,0,1,1,1,1,0,0,0,0
    DB 0,0,0,1,1,3,1,1,1,0,0,0
    DB 0,0,1,1,1,1,1,1,1,1,0,0
    DB 0,1,1,3,1,1,1,1,1,1,1,0
    DB 0,1,1,1,1,1,1,1,2,1,1,0
    DB 1,1,1,1,1,1,1,1,2,2,1,1
    DB 1,1,3,1,1,1,1,1,1,2,1,1
    DB 1,1,1,1,1,1,2,1,1,1,2,1
    DB 0,1,1,1,1,2,2,1,1,1,1,0
    DB 0,1,1,2,1,1,2,2,1,1,0,0
    DB 0,0,1,1,1,1,1,1,1,0,0,0
    DB 0,0,0,0,2,2,2,0,0,0,0,0

    ; Misil, punta a la derecha y llama a la izquierda.
    ; Codigos: 1 cuerpo, 2 punta y aletas, 3 llama.
    SPR_MISSILE     LABEL BYTE
    DB 0,0,0,0,0,0,0,0,0,0,0,0
    DB 0,0,0,0,0,0,0,0,0,0,0,0
    DB 0,0,0,0,0,0,0,0,0,0,0,0
    DB 0,0,2,2,1,0,0,0,0,0,0,0
    DB 0,0,0,1,1,1,1,1,1,0,0,0
    DB 3,3,1,1,1,1,1,1,1,1,2,0
    DB 3,3,1,1,1,1,1,1,1,1,2,0
    DB 0,0,0,1,1,1,1,1,1,0,0,0
    DB 0,0,2,2,1,0,0,0,0,0,0,0
    DB 0,0,0,0,0,0,0,0,0,0,0,0
    DB 0,0,0,0,0,0,0,0,0,0,0,0
    DB 0,0,0,0,0,0,0,0,0,0,0,0

    ; Planeta con anillo. Codigos: 1 superficie, 2 sombra, 3 anillo.
    SPR_PLANET      LABEL BYTE
    DB 0,0,0,0,1,1,1,1,0,0,0,0
    DB 0,0,1,1,1,1,1,1,2,2,0,0
    DB 0,1,1,1,1,1,1,1,2,2,2,0
    DB 0,1,1,1,1,1,1,1,1,2,2,0
    DB 1,1,1,1,1,1,1,1,1,1,2,2
    DB 3,3,3,3,3,3,3,3,3,3,3,3
    DB 2,1,1,1,1,1,1,1,1,1,1,2
    DB 0,2,1,1,1,1,1,1,1,1,2,0
    DB 0,2,2,1,1,1,1,1,1,2,2,0
    DB 0,0,2,2,1,1,1,1,2,2,0,0
    DB 0,0,0,0,2,2,2,2,0,0,0,0
    DB 0,0,0,0,0,0,0,0,0,0,0,0

    ; Nave enemiga (platillo). Codigos: 1 casco, 2 cupula, 3 luces, 4 borde.
    SPR_UFO         LABEL BYTE
    DB 0,0,0,0,2,2,2,2,0,0,0,0
    DB 0,0,0,2,2,2,2,2,2,0,0,0
    DB 0,0,1,1,1,1,1,1,1,1,0,0
    DB 0,1,1,1,1,1,1,1,1,1,1,0
    DB 4,4,4,4,4,4,4,4,4,4,4,4
    DB 0,3,0,3,0,3,3,0,3,0,3,0
    DB 0,0,4,4,4,4,4,4,4,4,0,0
    DB 0,0,0,0,0,0,0,0,0,0,0,0
    DB 0,0,0,0,0,0,0,0,0,0,0,0
    DB 0,0,0,0,0,0,0,0,0,0,0,0
    DB 0,0,0,0,0,0,0,0,0,0,0,0
    DB 0,0,0,0,0,0,0,0,0,0,0,0

    ; ========================================================================
    ; PALETAS: codigo del sprite (0..4) -> color CGA (0..3).
    ; Posicion 0 siempre es transparente.
    ; ========================================================================
    PAL_ROCK        DB 0, 1, 2, 3, 0
    PAL_MISSILE     DB 0, 3, 2, 1, 0
    PAL_PLANET      DB 0, 1, 2, 3, 0
    PAL_UFO         DB 0, 3, 1, 3, 2
    PAL_P1          DB 0, 1, 1, 3, 3        ; J1: cian
    PAL_P2          DB 0, 2, 2, 3, 3        ; J2: magenta

    ; Tablas de tipo -> sprite y tipo -> paleta (van despues de sus datos).
    SPR_TABLE       DW OFFSET SPR_ROCK, OFFSET SPR_MISSILE, OFFSET SPR_PLANET, OFFSET SPR_UFO
    PAL_TABLE       DW OFFSET PAL_ROCK, OFFSET PAL_MISSILE, OFFSET PAL_PLANET, OFFSET PAL_UFO

    ; ========================================================================
    ; TEXTOS (terminados en '$')
    ; ========================================================================
    MSG_TITLE1      DB 'SPACE RACE$'
    MSG_TITLE2      DB 'J1: W/S    J2: ARRIBA/ABAJO$'
    MSG_TITLE3      DB 'ESQUIVA LOS OBSTACULOS Y SUBE!$'
    MSG_TITLE4      DB 'PULSA ENTER PARA INICIAR$'
    MSG_OVER        DB 'GAME OVER$'
    MSG_WIN1        DB 'J1 GANA!$'
    MSG_WIN2        DB 'J2 GANA!$'
    MSG_DRAW        DB 'EMPATE!$'
    MSG_S1          DB 'PUNTOS J1: $'
    MSG_S2          DB 'PUNTOS J2: $'
    MSG_END         DB 'R: REINICIAR   ESC: SALIR$'
    LBL_J1          DB 'J1:$'
    LBL_J2          DB 'J2:$'
    LBL_TIME        DB 'TIEMPO:$'

.CODE

; ============================================================================
; PROGRAMA PRINCIPAL
; ============================================================================

; ----------------------------------------------------------------------------
; MAIN: inicializa el programa y ejecuta el bucle de estados.
; Idea: un bucle que despacha segun GAME_STATE (titulo, juego o final).
; ----------------------------------------------------------------------------
MAIN PROC
    MOV AX, @DATA           ; Carga el segmento de datos
    MOV DS, AX              ; DS apunta a nuestras variables

    CALL SET_VIDEO_04H      ; Modo CGA 320x200, 4 colores
    CALL INSTALL_KB         ; Pone nuestro manejador de teclado
    CALL INIT_STARS         ; Genera las estrellas una sola vez

MAIN_LOOP:
    CMP EXIT_REQ, 1         ; Se pidio salir?
    JNE CHK_S_TITLE
    JMP EXIT_PROG

CHK_S_TITLE:
    CMP GAME_STATE, STATE_TITLE
    JNE CHK_S_PLAY
    CALL SCREEN_TITLE
    JMP MAIN_LOOP

CHK_S_PLAY:
    CMP GAME_STATE, STATE_PLAYING
    JNE CHK_S_OVER
    CALL FRAME_PLAYING      ; Un frame de juego
    JMP MAIN_LOOP

CHK_S_OVER:
    CALL SCREEN_GAMEOVER
    JMP MAIN_LOOP

EXIT_PROG:
    CALL SND_SPEAKER_OFF    ; Apaga el altavoz por si quedo sonando
    CALL RESTORE_KB         ; Devuelve el teclado original
    CALL SET_VIDEO_03H      ; Regresa a modo texto
    MOV AX, 4C00h           ; Funcion 4Ch de INT 21h: terminar programa
    INT 21h
MAIN ENDP

; ============================================================================
; VIDEO Y SINCRONIZACION
; ============================================================================

; ----------------------------------------------------------------------------
; SET_VIDEO_04H: activa el modo CGA 320x200 con 4 colores y elige la paleta.
; Entrada: ninguna. Salida: modo 04h, fondo negro y paleta 1.
; Idea: la paleta 1 da cian, magenta y blanco, que son los colores del juego.
; ----------------------------------------------------------------------------
SET_VIDEO_04H PROC
    MOV AH, 00h             ; Funcion 00h de INT 10h: fijar modo de video
    MOV AL, 04h             ; Modo 04h: CGA 320x200, 4 colores
    INT 10h

    MOV AH, 0Bh             ; Funcion 0Bh: configurar paleta
    MOV BH, 00h             ; Subfuncion 00h: color de fondo
    MOV BL, 00h             ; Fondo negro
    INT 10h

    MOV AH, 0Bh
    MOV BH, 01h             ; Subfuncion 01h: seleccionar paleta
    MOV BL, 01h             ; Paleta 1: cian, magenta y blanco
    INT 10h
    RET
SET_VIDEO_04H ENDP

; ----------------------------------------------------------------------------
; SET_VIDEO_03H: regresa al modo texto 80x25 al salir.
; ----------------------------------------------------------------------------
SET_VIDEO_03H PROC
    MOV AH, 00h
    MOV AL, 03h             ; Modo 03h: texto 80x25
    INT 10h
    RET
SET_VIDEO_03H ENDP

; ----------------------------------------------------------------------------
; WAIT_VSYNC: espera el retrazo vertical para dibujar sin parpadeo.
; Entrada: ninguna. Salida: ninguna (AX y DX se conservan).
; Idea: el bit 3 del puerto 3DAh vale 1 durante el retrazo. Primero esperamos
;       a que termine un retrazo en curso y luego al siguiente, para empezar a
;       dibujar justo al inicio de un cuadro.
; ----------------------------------------------------------------------------
WAIT_VSYNC PROC
    PUSH AX                 ; Guarda los registros que usa
    PUSH DX
    MOV DX, 03DAh           ; Puerto de estado de video

WV_WAIT_END:
    IN  AL, DX              ; Lee el estado
    TEST AL, 08h            ; Bit 3 = retrazo activo?
    JNZ WV_WAIT_END         ; Si: esperar a que termine

WV_WAIT_START:
    IN  AL, DX
    TEST AL, 08h
    JZ  WV_WAIT_START       ; No: esperar a que empiece el siguiente retrazo

    POP DX
    POP AX
    RET
WAIT_VSYNC ENDP

; ============================================================================
; TECLADO POR HARDWARE (INT 09h)
; ============================================================================

; ----------------------------------------------------------------------------
; KB_HANDLER: nuestra rutina de interrupcion del teclado. Se ejecuta cada vez
; que se presiona o suelta una tecla y guarda su estado en KEYS.
; Idea: INT 16h entrega una sola tecla a la vez; leyendo el puerto 60h
;       sabemos cuantas teclas estan presionadas al mismo tiempo.
; ----------------------------------------------------------------------------
KB_HANDLER PROC FAR
    PUSH AX                 ; Guarda los registros que usa
    PUSH BX
    PUSH DS

    MOV AX, @DATA           ; Necesitamos DS para acceder a KEYS
    MOV DS, AX

    IN  AL, 60h             ; Lee el scancode de la tecla
    MOV BL, AL
    AND BL, 7Fh             ; Quita el bit 7: queda el numero de la tecla
    XOR BH, BH              ; BX = indice dentro de KEYS

    MOV AH, 1               ; Supone que se presiono
    TEST AL, 80h            ; Bit 7 = 1 significa que se solto
    JZ  KB_SET
    MOV AH, 0               ; Era una liberacion: estado 0
KB_SET:
    MOV KEYS[BX], AH        ; Guarda el estado de la tecla

    MOV AL, 20h             ; Fin de interrupcion (EOI) para el PIC
    OUT 20h, AL             ; Sin esto el PIC no atiende mas teclas

    POP DS
    POP BX
    POP AX
    IRET                    ; Regresa al programa interrumpido
KB_HANDLER ENDP

; ----------------------------------------------------------------------------
; INSTALL_KB: guarda el vector original de INT 09h y pone KB_HANDLER.
; Entrada: ninguna. Salida: INT 09h apunta a KB_HANDLER.
; ----------------------------------------------------------------------------
INSTALL_KB PROC
    PUSH ES
    MOV AX, 3509h           ; DOS: leer el vector de INT 09h
    INT 21h                 ; Devuelve ES:BX con el vector actual
    MOV WORD PTR OLD_KB, BX     ; Guarda el offset original
    MOV WORD PTR OLD_KB+2, ES   ; Guarda el segmento original

    PUSH DS
    MOV AX, SEG KB_HANDLER  ; Segmento de nuestra rutina
    MOV DS, AX
    MOV DX, OFFSET KB_HANDLER   ; Offset de nuestra rutina
    MOV AX, 2509h           ; DOS: poner nuevo vector de INT 09h
    INT 21h
    POP DS

    POP ES
    RET
INSTALL_KB ENDP

; ----------------------------------------------------------------------------
; RESTORE_KB: devuelve el vector original de INT 09h antes de salir.
; Si no se hace, el teclado queda apuntando a memoria que ya no es nuestra.
; ----------------------------------------------------------------------------
RESTORE_KB PROC
    PUSH DS
    LDS DX, OLD_KB          ; DS:DX = vector original guardado
    MOV AX, 2509h           ; DOS: restaurar el vector
    INT 21h
    POP DS
    RET
RESTORE_KB ENDP

; ============================================================================
; SONIDO (PC Speaker)
; Los efectos de explosion son no bloqueantes: SOUND_TICK los avanza un paso
; por frame, asi el juego no se detiene mientras suenan.
; ============================================================================

; ----------------------------------------------------------------------------
; SND_PROGRAM_PIT: carga el divisor SND_DIV en el canal 2 del PIT (8253).
; Idea: la frecuencia del altavoz es 1193182 / divisor. El divisor se envia
;       en dos bytes: primero el bajo y luego el alto.
; ----------------------------------------------------------------------------
SND_PROGRAM_PIT PROC
    MOV AL, 0B6h            ; Canal 2, onda cuadrada, escribir bajo y alto
    OUT 43h, AL             ; Puerto de control del PIT
    MOV AX, SND_DIV
    OUT 42h, AL             ; Byte bajo del divisor (canal 2)
    MOV AL, AH
    OUT 42h, AL             ; Byte alto del divisor
    RET
SND_PROGRAM_PIT ENDP

; ----------------------------------------------------------------------------
; SND_SPEAKER_ON: conecta el canal 2 al altavoz.
; Idea: el puerto 61h tiene dos bits: bit 0 = compuerta del canal 2 y bit 1 =
;       salida al altavoz. Hay que activar ambos.
; ----------------------------------------------------------------------------
SND_SPEAKER_ON PROC
    IN  AL, 61h             ; Lee el puerto de control del altavoz
    OR  AL, 03h             ; Activa bits 0 y 1 sin tocar los demas
    OUT 61h, AL
    RET
SND_SPEAKER_ON ENDP

; ----------------------------------------------------------------------------
; SND_SPEAKER_OFF: desconecta el altavoz (limpia bits 0 y 1).
; ----------------------------------------------------------------------------
SND_SPEAKER_OFF PROC
    IN  AL, 61h
    AND AL, 0FCh            ; Borra bits 0 y 1, conserva los demas
    OUT 61h, AL
    RET
SND_SPEAKER_OFF ENDP

; ----------------------------------------------------------------------------
; START_EXPLOSION_SOUND: prepara un barrido de 8 pasos y enciende el altavoz.
; Entrada: ninguna. Salida: SND_DIV y SND_LEFT preparados.
; Idea: no espera. SOUND_TICK avanza el barrido en cada frame del juego.
; ----------------------------------------------------------------------------
START_EXPLOSION_SOUND PROC
    MOV SND_DIV, 3000       ; Divisor inicial (tono agudo)
    MOV SND_LEFT, 8         ; Numero de pasos del barrido
    CALL SND_PROGRAM_PIT
    CALL SND_SPEAKER_ON
    RET
START_EXPLOSION_SOUND ENDP

; ----------------------------------------------------------------------------
; SOUND_TICK: avanza el barrido un paso. Se llama una vez por frame.
; Entrada: SND_LEFT. Salida: SND_DIV y SND_LEFT actualizados.
; Idea: cada paso SUMA al divisor, es decir, el tono baja como una explosion.
;       Al llegar al ultimo paso se apaga el altavoz.
; ----------------------------------------------------------------------------
SOUND_TICK PROC
    CMP SND_LEFT, 0         ; Hay barrido en curso?
    JE  ST_DONE             ; No: nada que hacer
    DEC SND_LEFT            ; Consume un paso
    CMP SND_LEFT, 0
    JE  ST_OFF              ; Era el ultimo paso: apagar
    MOV AX, SND_DIV
    ADD AX, 300             ; Divisor mayor = tono mas grave
    MOV SND_DIV, AX
    CALL SND_PROGRAM_PIT
    JMP ST_DONE
ST_OFF:
    CALL SND_SPEAKER_OFF    ; Silencia el altavoz al terminar
ST_DONE:
    RET
SOUND_TICK ENDP

; ----------------------------------------------------------------------------
; SOUND_SCORE: tono agudo corto al anotar punto.
; Excepcion documentada: dura solo ~80 ms, por eso es bloqueante.
; ----------------------------------------------------------------------------
SOUND_SCORE PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX

    MOV BX, 1400            ; Divisor del PIT (tono agudo)
    MOV AL, 0B6h            ; Canal 2, onda cuadrada
    OUT 43h, AL
    MOV AX, BX
    OUT 42h, AL
    MOV AL, AH
    OUT 42h, AL

    IN  AL, 61h             ; Enciende la compuerta y el altavoz
    OR  AL, 03h
    OUT 61h, AL

    MOV CX, 0001h           ; Espera ~80 ms (CX:DX en microsegundos)
    MOV DX, 3880h
    MOV AH, 86h             ; INT 15h, funcion 86h: esperar
    INT 15h

    IN  AL, 61h             ; Apaga el altavoz
    AND AL, 0FCh
    OUT 61h, AL

    POP DX
    POP CX
    POP BX
    POP AX
    RET
SOUND_SCORE ENDP

; ============================================================================
; PANTALLAS DE TITULO Y FINAL
; ============================================================================

; ----------------------------------------------------------------------------
; SCREEN_TITLE: muestra el titulo y espera ENTER (empezar) o ESC (salir).
; C activa o desactiva la CPU del jugador 2. Lee la tabla KEYS en lugar del
; buffer del BIOS.
; ----------------------------------------------------------------------------
SCREEN_TITLE PROC
    CALL CLEAR_SCREEN

    MOV DH, 5               ; Fila 5, columna 14
    MOV DL, 14
    MOV BX, OFFSET MSG_TITLE1
    CALL PRINT_AT

    MOV DH, 9
    MOV DL, 6
    MOV BX, OFFSET MSG_TITLE2
    CALL PRINT_AT

    MOV DH, 11
    MOV DL, 5
    MOV BX, OFFSET MSG_TITLE3
    CALL PRINT_AT

    MOV DH, 15
    MOV DL, 7
    MOV BX, OFFSET MSG_TITLE4
    CALL PRINT_AT

    CALL SHOW_AI_OPTION     ; Muestra si el rival CPU esta activo

ST_WAIT:
    CALL PAUSE_FRAME        ; Pausa corta para no saturar el procesador
    CMP KEYS[SC_C], 1       ; C: activa o desactiva la CPU
    JNE ST_NO_TOGGLE
    MOV KEYS[SC_C], 0       ; Consume la tecla para no alternar en bucle
    XOR AI_ON, 1            ; Invierte la opcion (0 -> 1 -> 0)
    CALL SHOW_AI_OPTION     ; Actualiza el texto en pantalla
ST_NO_TOGGLE:
    CMP KEYS[SC_ENTER], 1   ; ENTER inicia la partida
    JE  ST_START
    CMP KEYS[SC_ESC], 1     ; ESC sale del programa
    JE  ST_EXIT
    JMP ST_WAIT

ST_START:
    MOV KEYS[SC_ENTER], 0   ; Limpia la tecla para no pasarla a la siguiente pantalla
    CALL RESET_GAME
    MOV GAME_STATE, STATE_PLAYING
    RET

ST_EXIT:
    MOV KEYS[SC_ESC], 0
    MOV EXIT_REQ, 1
    RET
SCREEN_TITLE ENDP

; ----------------------------------------------------------------------------
; SCREEN_GAMEOVER: pantalla final con el ganador, los puntajes y opciones.
; Idea: compara los puntajes con signo (JG/JL). Si no es mayor ni menor, empate.
; ----------------------------------------------------------------------------
SCREEN_GAMEOVER PROC
    CALL CLEAR_SCREEN

    MOV DH, 5               ; Titulo "GAME OVER"
    MOV DL, 15
    MOV BX, OFFSET MSG_OVER
    CALL PRINT_AT

    ; --- Decide el ganador ---
    MOV AX, P1_SCORE
    CMP AX, P2_SCORE        ; Compara J1 contra J2
    JG  GO_WIN_P1           ; J1 tiene mas puntos
    JL  GO_WIN_P2           ; J2 tiene mas puntos
    MOV BX, OFFSET MSG_DRAW ; Puntajes iguales
    JMP GO_SHOW_WIN
GO_WIN_P1:
    MOV BX, OFFSET MSG_WIN1
    JMP GO_SHOW_WIN
GO_WIN_P2:
    MOV BX, OFFSET MSG_WIN2

GO_SHOW_WIN:
    MOV TEXT_CLR, 2         ; Magenta para resaltar el resultado
    MOV DH, 7
    MOV DL, 14
    CALL PRINT_AT
    MOV TEXT_CLR, 3         ; Regresa a blanco para el resto

    ; --- Puntajes finales ---
    MOV DH, 9
    MOV DL, 11
    MOV BX, OFFSET MSG_S1
    CALL PRINT_AT
    MOV AX, P1_SCORE
    CALL PRINT_NUM

    MOV DH, 11
    MOV DL, 11
    MOV BX, OFFSET MSG_S2
    CALL PRINT_AT
    MOV AX, P2_SCORE
    CALL PRINT_NUM

    ; --- Opciones ---
    MOV DH, 15
    MOV DL, 6
    MOV BX, OFFSET MSG_END
    CALL PRINT_AT

GO_WAIT:
    CALL PAUSE_FRAME        ; Pausa corta
    CMP KEYS[SC_R], 1       ; R reinicia la partida
    JE  GO_RESTART
    CMP KEYS[SC_ESC], 1     ; ESC sale
    JE  GO_EXIT
    JMP GO_WAIT

GO_RESTART:
    MOV KEYS[SC_R], 0       ; Limpia la tecla
    CALL RESET_GAME
    MOV GAME_STATE, STATE_PLAYING
    RET

GO_EXIT:
    MOV KEYS[SC_ESC], 0
    MOV EXIT_REQ, 1
    RET
SCREEN_GAMEOVER ENDP

; ============================================================================
; FRAME DE JUEGO
; ============================================================================

; ----------------------------------------------------------------------------
; FRAME_PLAYING: un frame completo de la partida.
; Orden: entrada, fisica, reglas, tiempo y, si sigue jugando, sonido y dibujo.
; ----------------------------------------------------------------------------
FRAME_PLAYING PROC
    CMP KEYS[SC_ESC], 1     ; ESC durante la partida: volver al titulo
    JNE FP_RUN
    MOV KEYS[SC_ESC], 0
    MOV GAME_STATE, STATE_TITLE
    RET

FP_RUN:
    INC FRAME_CNT           ; Avanza el parpadeo de las estrellas
    CALL READ_INPUTS        ; Mueve las naves (humanos o CPU para J2)
    CALL UPDATE_PENALTIES   ; Cuenta la desaparicion de las naves
    CALL UPDATE_ASTEROIDS   ; Mueve los obstaculos activos
    CALL CHECK_GOALS        ; Punto si una nave llego arriba
    CALL CHECK_DIFFICULTY   ; Activa el modo dificil al llegar a HARD_SCORE
    CALL CHECK_COLLISIONS   ; Choque nave contra obstaculo
    CALL UPDATE_CLOCK       ; Tiempo real: puede terminar la partida

    CMP GAME_STATE, STATE_PLAYING
    JNE FP_END              ; Si termino el tiempo, no dibujamos

    CALL SOUND_TICK         ; Avanza el barrido de sonido un paso
    CALL WAIT_VSYNC         ; Sincroniza con el retrazo antes de dibujar
    CALL DRAW_SCENE         ; Dibuja toda la escena
    CALL PAUSE_FRAME        ; Pausa para mantener la velocidad
FP_END:
    RET
FRAME_PLAYING ENDP

; ----------------------------------------------------------------------------
; READ_INPUTS: mueve las naves segun KEYS. W/S y las flechas pueden actuar
; a la vez porque cada tecla se consulta por separado. Si AI_ON = 1, la nave 2
; la mueve AI_PLAYER en lugar del teclado.
; ----------------------------------------------------------------------------
READ_INPUTS PROC
    ; --- Jugador 1: W sube, S baja ---
    CMP P1_PEN, 0           ; Nave 1 desaparecida: no se mueve
    JNE RI_P2
    CMP KEYS[SC_W], 1
    JNE RI_P1_DN
    MOV AX, P1_Y
    SUB AX, SHIP_STEP       ; Y menor = mas arriba
    CMP AX, MIN_SHIP_Y      ; Se pasa del limite superior?
    JGE RI_P1_SAVE_UP
    MOV AX, MIN_SHIP_Y      ; Lo fija en el limite
RI_P1_SAVE_UP:
    MOV P1_Y, AX

RI_P1_DN:
    CMP KEYS[SC_S], 1
    JNE RI_P2
    MOV AX, P1_Y
    ADD AX, SHIP_STEP       ; Y mayor = mas abajo
    CMP AX, MAX_SHIP_Y      ; Se pasa del limite inferior?
    JLE RI_P1_SAVE_DN
    MOV AX, MAX_SHIP_Y
RI_P1_SAVE_DN:
    MOV P1_Y, AX

    ; --- Jugador 2: CPU o humano ---
RI_P2:
    CMP P2_PEN, 0           ; Nave 2 desaparecida: no se mueve
    JNE RI_DONE
    CMP AI_ON, 1            ; Rival CPU activo?
    JNE RI_P2_HUMAN
    CALL AI_PLAYER          ; La IA decide el movimiento de J2
    JMP RI_DONE

RI_P2_HUMAN:
    CMP KEYS[SC_UP], 1      ; Flecha arriba: J2 sube
    JNE RI_P2_DN
    MOV AX, P2_Y
    SUB AX, SHIP_STEP
    CMP AX, MIN_SHIP_Y
    JGE RI_P2_SAVE_UP
    MOV AX, MIN_SHIP_Y
RI_P2_SAVE_UP:
    MOV P2_Y, AX

RI_P2_DN:
    CMP KEYS[SC_DOWN], 1    ; Flecha abajo: J2 baja
    JNE RI_DONE
    MOV AX, P2_Y
    ADD AX, SHIP_STEP
    CMP AX, MAX_SHIP_Y
    JLE RI_P2_SAVE_DN
    MOV AX, MAX_SHIP_Y
RI_P2_SAVE_DN:
    MOV P2_Y, AX

RI_DONE:
    RET
READ_INPUTS ENDP

; ----------------------------------------------------------------------------
; AI_PLAYER: mueve la nave 2 como si fuera un jugador.
; Idea: si hay un obstaculo cerca de su columna y a la misma altura, se aleja.
; Si no hay amenaza, sube hacia la meta. El movimiento tiene velocidad limitada
; (AI_STEP) y respeta los limites de la pista.
; Usa AX, BX, CX, DX y DI, y los conserva al salir.
; ----------------------------------------------------------------------------
AI_PLAYER PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH DI

    MOV DX, P2_Y
    ADD DX, 6               ; DX = centro Y de la nave 2
    MOV DI, 0               ; DI = indice*2 del obstaculo que revisamos

AI_SCAN:
    CMP DI, OBS_LIMIT       ; Ya revisamos todos los activos?
    JL  AI_CHECK
    JMP AI_GOAL             ; Sin amenazas: avanzar hacia la meta

AI_CHECK:
    ; --- El obstaculo esta dentro de la zona de peligro en X? ---
    MOV CX, P2_X
    SUB CX, AI_ZONE         ; Borde izquierdo de la zona
    MOV AX, AST_X[DI]
    ADD AX, AST_W[DI]       ; Borde derecho del obstaculo
    CMP AX, CX
    JLE AI_NEXT             ; Esta totalmente a la izquierda de la zona

    MOV AX, P2_X
    ADD AX, SHIP_W
    ADD AX, AI_ZONE         ; Borde derecho de la zona
    CMP AST_X[DI], AX
    JGE AI_NEXT             ; Esta totalmente a la derecha de la zona

    ; --- Esta a la misma altura? ---
    MOV BX, AST_Y[DI]
    ADD BX, 6               ; Centro Y del obstaculo
    MOV AX, DX
    SUB AX, BX              ; AX = centro nave - centro obstaculo (con signo)
    CMP AX, AI_DANGER
    JG  AI_NEXT             ; Nave muy abajo: no es amenaza
    CMP AX, -AI_DANGER
    JL  AI_NEXT             ; Nave muy arriba: no es amenaza

    ; --- Amenaza: alejarse en sentido contrario ---
    CMP AX, 0
    JL  AI_GO_UP            ; Nave arriba del obstaculo: subir
    JMP AI_GO_DOWN          ; Nave abajo del obstaculo: bajar

AI_NEXT:
    ADD DI, 2               ; Siguiente obstaculo
    JMP AI_SCAN

AI_GOAL:
AI_GO_UP:
    MOV AX, P2_Y
    SUB AX, AI_STEP         ; Y menor = mas arriba
    CMP AX, MIN_SHIP_Y
    JGE AIU_SAVE
    MOV AX, MIN_SHIP_Y      ; Limite superior
AIU_SAVE:
    MOV P2_Y, AX
    JMP AI_END

AI_GO_DOWN:
    MOV AX, P2_Y
    ADD AX, AI_STEP         ; Y mayor = mas abajo
    CMP AX, MAX_SHIP_Y
    JLE AID_SAVE
    MOV AX, MAX_SHIP_Y      ; Limite inferior
AID_SAVE:
    MOV P2_Y, AX

AI_END:
    POP DI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
AI_PLAYER ENDP

; ----------------------------------------------------------------------------
; SHOW_AI_OPTION: escribe en el titulo si el rival CPU esta activo.
; Entrada: AI_ON. Salida: texto en la fila 17.
; ----------------------------------------------------------------------------
SHOW_AI_OPTION PROC
    MOV DH, 17              ; Fila 17 del titulo
    MOV DL, 6
    CMP AI_ON, 1            ; Esta activa la CPU?
    JE  SAO_ON
    MOV BX, OFFSET MSG_AI_OFF
    JMP SAO_PRINT
SAO_ON:
    MOV BX, OFFSET MSG_AI_ON
SAO_PRINT:
    CALL PRINT_AT
    RET
SHOW_AI_OPTION ENDP

; ----------------------------------------------------------------------------
; UPDATE_PENALTIES: descuenta el tiempo de desaparicion. Al terminar, la nave
; reaparece en la base.
; ----------------------------------------------------------------------------
UPDATE_PENALTIES PROC
    CMP P1_PEN, 0
    JE  UP_P2
    DEC P1_PEN
    CMP P1_PEN, 0
    JNE UP_P2
    MOV P1_Y, START_Y       ; Termino: reaparece abajo

UP_P2:
    CMP P2_PEN, 0
    JE  UP_DONE
    DEC P2_PEN
    CMP P2_PEN, 0
    JNE UP_DONE
    MOV P2_Y, START_Y

UP_DONE:
    RET
UPDATE_PENALTIES ENDP

; ============================================================================
; DIFICULTAD ADAPTATIVA Y MOVIMIENTO DE OBSTACULOS
; ============================================================================

; ----------------------------------------------------------------------------
; NEXT_RAND: avanza el generador LCG: semilla = semilla*25173 + 13849.
; Salida: AX = nuevo valor de 16 bits. Conserva DX.
; ----------------------------------------------------------------------------
NEXT_RAND PROC
    PUSH DX
    MOV AX, RAND_SEED
    MOV DX, 25173
    MUL DX                  ; DX:AX = semilla*25173 (usamos AX)
    ADD AX, 13849           ; Suma la constante
    MOV RAND_SEED, AX       ; Guarda la nueva semilla
    POP DX
    RET
NEXT_RAND ENDP

; ----------------------------------------------------------------------------
; GET_BONUS: bono de velocidad para los obstaculos de un dueno.
; Entrada: AX = dueno (1 = J1, 2 = J2).
; Salida:  AX = 0..MAX_BONUS. Solo recibe bono el jugador que va ganando;
;          el bono es igual a su ventaja en puntos, con tope MAX_BONUS.
; Usa solo AX y DX.
; ----------------------------------------------------------------------------
GET_BONUS PROC
    MOV DX, P1_SCORE
    SUB DX, P2_SCORE        ; DX = ventaja de J1 (negativa si va perdiendo)
    CMP AX, 2
    JNE GB_CHECK
    NEG DX                  ; Si el dueno es J2, su ventaja es P2 - P1
GB_CHECK:
    CMP DX, 0
    JLE GB_ZERO             ; No va ganando: sin bono
    CMP DX, MAX_BONUS
    JLE GB_RET
    MOV DX, MAX_BONUS       ; Tope del bono
GB_RET:
    MOV AX, DX
    RET
GB_ZERO:
    MOV AX, 0
    RET
GET_BONUS ENDP

; ----------------------------------------------------------------------------
; TWEAK_AST_SPEED: cambia la velocidad base de un obstaculo que salio de la
; pantalla. Conserva el sentido y elige una magnitud entre 2 y 4 px/frame.
; Entrada: BX = indice*2. Salida: AST_VX[BX] actualizado.
; ----------------------------------------------------------------------------
TWEAK_AST_SPEED PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX

    MOV SI, BX              ; SI = indice*2
    MOV CX, AST_VX[SI]      ; CX conserva el sentido (+ derecha, - izquierda)

    CALL NEXT_RAND          ; AX = numero aleatorio
    XOR DX, DX
    MOV BX, 3
    DIV BX                  ; DX = resto: 0, 1 o 2
    ADD DX, 2               ; Velocidad entre 2 y 4 px/frame

    CMP CX, 0               ; Iba a la izquierda?
    JGE TAS_POS
    NEG DX                  ; Si: la velocidad tambien es negativa
TAS_POS:
    MOV AST_VX[SI], DX

    POP DX
    POP CX
    POP BX
    POP AX
    RET
TWEAK_AST_SPEED ENDP

; ----------------------------------------------------------------------------
; UPDATE_ASTEROIDS: mueve cada obstaculo activo con su velocidad base, el bono
; de su dueno y el extra del modo dificil (HARD_SPEED). AST_VX no cambia por
; esos extras; solo se suman en cada frame.
; Cuando salen por un borde, reaparecen del otro lado con velocidad nueva.
; ----------------------------------------------------------------------------
UPDATE_ASTEROIDS PROC
    PUSH AX
    PUSH BX
    PUSH CX
    MOV BX, 0

UA_LOOP:
    CMP BX, OBS_LIMIT       ; Ya recorrimos los obstaculos activos?
    JGE UA_DONE

    MOV AX, AST_OWNER[BX]   ; Dueno del obstaculo (1 o 2)
    CALL GET_BONUS          ; AX = bono de velocidad
    MOV CX, AX              ; CX = bono
    ADD CX, HARD_SPEED      ; Suma el extra del modo dificil
    MOV AX, AST_VX[BX]      ; AX = velocidad base con signo
    CMP AX, 0
    JGE UA_ADD_BONUS
    SUB AX, CX              ; Va a la izquierda: el extra la hace mas rapida
    JMP UA_MOVE
UA_ADD_BONUS:
    ADD AX, CX              ; Va a la derecha: el extra la hace mas rapida
UA_MOVE:
    ADD AST_X[BX], AX       ; Avanza con la velocidad ajustada

    MOV AX, AST_X[BX]
    CMP AX, SCREEN_W        ; Salio por la derecha?
    JLE UA_CHK_LEFT
    MOV CX, AST_W[BX]
    NEG CX
    MOV AST_X[BX], CX       ; Reaparece fuera del borde izquierdo
    CALL TWEAK_AST_SPEED
    JMP UA_NEXT

UA_CHK_LEFT:
    MOV CX, AST_W[BX]
    NEG CX
    CMP AX, CX              ; Salio por la izquierda?
    JGE UA_NEXT
    MOV AST_X[BX], SCREEN_W ; Reaparece fuera del borde derecho
    CALL TWEAK_AST_SPEED

UA_NEXT:
    ADD BX, 2
    JMP UA_LOOP

UA_DONE:
    POP CX
    POP BX
    POP AX
    RET
UPDATE_ASTEROIDS ENDP

; ----------------------------------------------------------------------------
; CHECK_DIFFICULTY: si alguno de los dos llega a HARD_SCORE por primera vez,
; activa el modo dificil: suma velocidad a todos los obstaculos y activa los
; obstaculos extra (indices 8..11).
; Un obstaculo extra entra por el borde segun su direccion: si va a la derecha
; empieza fuera del borde izquierdo, y si va a la izquierda, fuera del derecho.
; ----------------------------------------------------------------------------
CHECK_DIFFICULTY PROC
    CMP HARD_MODE, 0        ; Ya esta activado?
    JNE CD_DONE
    CMP P1_SCORE, HARD_SCORE
    JGE CD_ON               ; J1 llego a 3
    CMP P2_SCORE, HARD_SCORE
    JL  CD_DONE             ; Ninguno llego a 3: seguir igual

CD_ON:
    MOV HARD_MODE, 1        ; Marca el modo dificil (no se repite)
    MOV HARD_SPEED, 2       ; Todos los obstaculos van 2 px/frame mas rapido
    MOV OBS_LIMIT, AST_MAX*2    ; Ahora se mueven los 12 obstaculos

    MOV BX, AST_BASE*2      ; Empieza en el primer obstaculo extra
CD_LOOP:
    CMP BX, AST_MAX*2
    JGE CD_DONE
    CMP AST_VX[BX], 0       ; Hacia donde va?
    JG  CD_LEFT_START
    MOV AX, SCREEN_W        ; Va a la izquierda: entra por el borde derecho
    JMP CD_SET
CD_LEFT_START:
    MOV AX, AST_W[BX]       ; Va a la derecha: entra por el borde izquierdo
    NEG AX
CD_SET:
    MOV AST_X[BX], AX       ; Posicion activa
    MOV AST_INIT_X[BX], AX  ; Tambien la posicion de reinicio
    ADD BX, 2
    JMP CD_LOOP

CD_DONE:
    RET
CHECK_DIFFICULTY ENDP

; ----------------------------------------------------------------------------
; CHECK_GOALS: si una nave llega a la meta, suma punto, suena y reaparece abajo.
; (SOUND_SCORE es bloqueante porque dura solo ~80 ms.)
; ----------------------------------------------------------------------------
CHECK_GOALS PROC
    CMP P1_PEN, 0
    JNE CG_P2
    CMP P1_Y, MIN_SHIP_Y
    JG  CG_P2
    INC P1_SCORE
    MOV P1_Y, START_Y
    CALL SOUND_SCORE

CG_P2:
    CMP P2_PEN, 0
    JNE CG_DONE
    CMP P2_Y, MIN_SHIP_Y
    JG  CG_DONE
    INC P2_SCORE
    MOV P2_Y, START_Y
    CALL SOUND_SCORE

CG_DONE:
    RET
CHECK_GOALS ENDP

; ----------------------------------------------------------------------------
; CHECK_COLLISIONS: si una nave activa toca un obstaculo, desaparece, inicia
; la explosion y todos los obstaculos vuelven a su posicion inicial.
; ----------------------------------------------------------------------------
CHECK_COLLISIONS PROC
    CMP P1_PEN, 0
    JNE CC_P2
    MOV AX, P1_X
    MOV BX, P1_Y
    CALL SHIP_HIT_ANY       ; SI = 1 si choca con algo
    CMP SI, 1
    JNE CC_P2
    MOV P1_PEN, PENALTY_FRAMES  ; J1 desaparece durante la penalizacion
    CALL START_EXPLOSION_SOUND  ; Sonido de explosion (no bloquea)
    CALL RESET_OBSTACLES        ; Todos los obstaculos vuelven a su lugar

CC_P2:
    CMP P2_PEN, 0
    JNE CC_DONE
    MOV AX, P2_X
    MOV BX, P2_Y
    CALL SHIP_HIT_ANY
    CMP SI, 1
    JNE CC_DONE
    MOV P2_PEN, PENALTY_FRAMES  ; J2 desaparece durante la penalizacion
    CALL START_EXPLOSION_SOUND
    CALL RESET_OBSTACLES

CC_DONE:
    RET
CHECK_COLLISIONS ENDP

; ----------------------------------------------------------------------------
; SHIP_HIT_ANY: prueba una nave contra todos los obstaculos activos.
; Entrada: AX = X nave, BX = Y nave. Salida: SI = 1 si choca, 0 si no.
; ----------------------------------------------------------------------------
SHIP_HIT_ANY PROC
    PUSH DI
    MOV DI, 0

SHA_LOOP:
    CMP DI, OBS_LIMIT
    JGE SHA_NO
    MOV CX, SHIP_W
    MOV DX, SHIP_H
    CALL HIT_ASTEROID       ; SI = 1 si choca con el obstaculo DI
    CMP SI, 1
    JE  SHA_END             ; Ya hubo choque: salir con SI = 1
    ADD DI, 2
    JMP SHA_LOOP

SHA_NO:
    MOV SI, 0
SHA_END:
    POP DI
    RET
SHIP_HIT_ANY ENDP

; ----------------------------------------------------------------------------
; HIT_ASTEROID: prueba caja contra caja (AABB). Hay choque solo si los
; rectangulos se cruzan en X y en Y a la vez.
; Entrada: AX,BX = X,Y de la nave; CX,DX = ancho,alto; DI = indice*2.
; Salida: SI = 1 si chocan, 0 si no.
; ----------------------------------------------------------------------------
HIT_ASTEROID PROC
    PUSH BP

    MOV BP, AX              ; La nave esta a la izquierda del obstaculo?
    ADD BP, CX
    CMP BP, AST_X[DI]
    JLE HA_NO

    MOV BP, AST_X[DI]       ; La nave esta a la derecha del obstaculo?
    ADD BP, AST_W[DI]
    CMP AX, BP
    JGE HA_NO

    MOV BP, BX              ; La nave esta arriba del obstaculo?
    ADD BP, DX
    CMP BP, AST_Y[DI]
    JLE HA_NO

    MOV BP, AST_Y[DI]       ; La nave esta debajo del obstaculo?
    ADD BP, AST_H
    CMP BX, BP
    JGE HA_NO

    MOV SI, 1               ; Se cruzan en X y en Y
    JMP HA_END

HA_NO:
    MOV SI, 0
HA_END:
    POP BP
    RET
HIT_ASTEROID ENDP

; ----------------------------------------------------------------------------
; RESET_OBSTACLES: al chocar una nave, todos los obstaculos activos vuelven a
; su posicion y velocidad iniciales en el mismo frame. No toca puntajes ni tiempo.
; ----------------------------------------------------------------------------
RESET_OBSTACLES PROC
    PUSH AX
    PUSH BX

    MOV BX, 0
RO_LOOP:
    CMP BX, OBS_LIMIT       ; Ya recorrimos los activos?
    JGE RO_DONE
    MOV AX, AST_INIT_X[BX]  ; Posicion X inicial guardada
    MOV AST_X[BX], AX       ; La copia a la posicion activa
    MOV AX, AST_INIT_VX[BX] ; Velocidad inicial guardada
    MOV AST_VX[BX], AX      ; La copia a la velocidad activa
    ADD BX, 2
    JMP RO_LOOP

RO_DONE:
    POP BX
    POP AX
    RET
RESET_OBSTACLES ENDP

; ============================================================================
; TIEMPO Y REINICIO DE PARTIDA
; ============================================================================

; ----------------------------------------------------------------------------
; UPDATE_CLOCK: calcula los ticks transcurridos con INT 1Ah. Si llegan a
; MATCH_TICKS (60 s), cambia al estado de final de partida.
; Idea: la resta de 16 bits funciona aunque el contador haya dado la vuelta.
; ----------------------------------------------------------------------------
UPDATE_CLOCK PROC
    CALL GET_TICKS          ; DX = tick actual
    MOV AX, DX
    SUB AX, MATCH_START     ; Ticks desde el inicio de la partida
    MOV MATCH_ELAPSED, AX
    CMP AX, MATCH_TICKS
    JB  UC_RUN
    MOV GAME_STATE, STATE_GAMEOVER
UC_RUN:
    RET
UPDATE_CLOCK ENDP

; ----------------------------------------------------------------------------
; GET_TICKS: lee el contador del BIOS. Devuelve la parte baja en DX.
; ----------------------------------------------------------------------------
GET_TICKS PROC
    MOV AH, 00h
    INT 1Ah                 ; CX:DX = ticks desde medianoche
    RET
GET_TICKS ENDP

; ----------------------------------------------------------------------------
; GET_LEFT_TICKS: ticks que faltan para terminar la partida.
; Salida: AX = ticks restantes (0 si ya termino). Usa BX.
; ----------------------------------------------------------------------------
GET_LEFT_TICKS PROC
    MOV AX, 0
    MOV BX, MATCH_ELAPSED
    CMP BX, MATCH_TICKS
    JAE GLT_DONE
    MOV AX, MATCH_TICKS
    SUB AX, BX
GLT_DONE:
    RET
GET_LEFT_TICKS ENDP

; ----------------------------------------------------------------------------
; RESET_GAME: prepara una partida nueva. Puntajes, naves, obstaculos, dificultad,
; sonido y tiempo vuelven a su estado inicial. AI_ON no cambia: lo elige el
; jugador en el titulo.
; ----------------------------------------------------------------------------
RESET_GAME PROC
    PUSH AX
    PUSH BX

    MOV P1_Y, START_Y
    MOV P2_Y, START_Y
    MOV P1_SCORE, 0
    MOV P2_SCORE, 0
    MOV P1_PEN, 0
    MOV P2_PEN, 0
    MOV MATCH_ELAPSED, 0
    MOV SND_LEFT, 0         ; Cancela cualquier sonido a medias
    MOV HARD_MODE, 0        ; Vuelve al modo normal
    MOV HARD_SPEED, 0
    MOV OBS_LIMIT, AST_BASE*2   ; Solo se mueven los 8 obstaculos base

    MOV BX, 0               ; Restaura posiciones y velocidades iniciales
RG_AST_LOOP:
    CMP BX, AST_MAX*2
    JGE RG_AST_DONE
    MOV AX, AST_INIT_X[BX]
    MOV AST_X[BX], AX
    MOV AX, AST_INIT_VX[BX]
    MOV AST_VX[BX], AX
    ADD BX, 2
    JMP RG_AST_LOOP

RG_AST_DONE:
    CALL GET_TICKS
    MOV MATCH_START, DX     ; Tick de inicio de esta partida

    POP BX
    POP AX
    RET
RESET_GAME ENDP

; ============================================================================
; FONDO: estrellas, Tierra, Marte y Sol
; ============================================================================

; ----------------------------------------------------------------------------
; INIT_STARS: coloca las estrellas en posiciones y colores aleatorios.
; Se llama una sola vez al iniciar el programa.
; ----------------------------------------------------------------------------
INIT_STARS PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH DI

    MOV DI, 0               ; DI = indice*2
IS_LOOP:
    CMP DI, STAR_COUNT*2
    JL  IS_BODY
    JMP IS_DONE
IS_BODY:
    CALL NEXT_RAND          ; AX = numero aleatorio
    XOR DX, DX
    MOV CX, SCREEN_W
    DIV CX                  ; DX = X aleatoria en 0..319
    MOV STAR_X[DI], DX

    CALL NEXT_RAND
    XOR DX, DX
    MOV CX, SCREEN_H
    DIV CX                  ; DX = Y aleatoria en 0..199
    MOV STAR_Y[DI], DX

    CALL NEXT_RAND
    XOR DX, DX
    MOV CX, 3
    DIV CX                  ; DX = 0, 1 o 2
    MOV BX, DX
    SHL BX, 1               ; BX = indice*2 dentro de STAR_TONES
    MOV AX, STAR_TONES[BX]
    MOV STAR_C[DI], AX      ; Color base de la estrella

    ADD DI, 2
    JMP IS_LOOP

IS_DONE:
    POP DI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
INIT_STARS ENDP

; ----------------------------------------------------------------------------
; DRAW_STARS: dibuja cada estrella. En la fase oscura se apaga (color 0), asi
; parpadean. Cada estrella tiene su propia fase: FRAME_CNT + indice.
; ----------------------------------------------------------------------------
DRAW_STARS PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH SI
    PUSH DI

    MOV DI, 0               ; DI = indice*2
DST_LOOP:
    CMP DI, STAR_COUNT*2
    JL  DST_BODY
    JMP DST_DONE
DST_BODY:
    MOV AX, STAR_X[DI]      ; X de la estrella
    MOV BX, STAR_Y[DI]      ; Y de la estrella
    MOV SI, STAR_C[DI]      ; Color base

    MOV CX, FRAME_CNT       ; Fase de parpadeo, distinta por estrella
    ADD CX, DI
    TEST CX, 8              ; Bit 3 cambia cada 8 frames
    JZ  DST_DRAW
    MOV SI, 0               ; Fase apagada: pixel negro
DST_DRAW:
    CALL PUT_PIXEL
    ADD DI, 2
    JMP DST_LOOP

DST_DONE:
    POP DI
    POP SI
    POP CX
    POP BX
    POP AX
    RET
DRAW_STARS ENDP

; ----------------------------------------------------------------------------
; DRAW_PLANET_EARTH: Tierra del lado de J1 (patron cian y blanco).
; ----------------------------------------------------------------------------
DRAW_PLANET_EARTH PROC
    MOV AX, EARTH_X
    MOV BX, EARTH_Y
    MOV CX, EARTH_R
    MOV SI, 1               ; Color base (el patron lo sustituye)
    MOV D_MODE, 1           ; Patron de la Tierra
    CALL DRAW_DISK
    MOV D_MODE, 0           ; Vuelve al color fijo
    RET
DRAW_PLANET_EARTH ENDP

; ----------------------------------------------------------------------------
; DRAW_PLANET_MARS: Marte del lado de J2 (patron magenta y blanco).
; ----------------------------------------------------------------------------
DRAW_PLANET_MARS PROC
    MOV AX, MARS_X
    MOV BX, MARS_Y
    MOV CX, MARS_R
    MOV SI, 2               ; Color base (el patron lo sustituye)
    MOV D_MODE, 2           ; Patron de Marte
    CALL DRAW_DISK
    MOV D_MODE, 0
    RET
DRAW_PLANET_MARS ENDP

; ----------------------------------------------------------------------------
; DRAW_SUN: sol al centro. Halo magenta y nucleo blanco.
; ----------------------------------------------------------------------------
DRAW_SUN PROC
    MOV AX, SUN_X
    MOV BX, SUN_Y
    MOV CX, 14              ; Halo exterior
    MOV SI, 2               ; Magenta
    CALL DRAW_DISK
    MOV AX, SUN_X
    MOV BX, SUN_Y
    MOV CX, 9               ; Nucleo
    MOV SI, 3               ; Blanco
    CALL DRAW_DISK
    RET
DRAW_SUN ENDP

; ============================================================================
; EXPLOSION (3 etapas de anillo)
; ============================================================================

; ----------------------------------------------------------------------------
; DRAW_EXPLOSION: dibuja el anillo de la etapa actual de una explosion.
; Entrada: AX = centro X, BX = centro Y, CX = penalizacion restante
;          (0 = sin explosion).
; Idea: la etapa sale de cuantos frames han pasado desde el choque:
;       (PENALTY_FRAMES - CX) / EXP_STEP = 0, 1 o 2.
; ----------------------------------------------------------------------------
DRAW_EXPLOSION PROC
    CMP CX, 0               ; Sin penalizacion: no hay explosion
    JE  DE_END

    MOV E_X, AX             ; Guarda el centro (AX y BX se reusan abajo)
    MOV E_Y, BX

    MOV AX, PENALTY_FRAMES
    SUB AX, CX              ; AX = frames desde el choque
    XOR DX, DX
    MOV BX, EXP_STEP
    DIV BX                  ; AX = etapa 0, 1 o 2
    SHL AX, 1               ; Indice*2 para las tablas de DW
    MOV SI, AX
    MOV CX, EXP_R[SI]       ; Radio de la etapa
    MOV SI, EXP_CLR[SI]     ; Color de la etapa

    MOV AX, E_X             ; Restaura el centro
    MOV BX, E_Y
    CALL DRAW_DISK
DE_END:
    RET
DRAW_EXPLOSION ENDP

; ============================================================================
; PRIMITIVAS GRAFICAS CGA (modo 04h)
; ============================================================================

; ----------------------------------------------------------------------------
; PLOT_PIXEL: escribe un pixel CGA sin recorte.
; Entrada: AX = x (0..319), BX = y (0..199), DL = color (0..3).
; Formato CGA: 4 pixeles por byte, 2 bits cada uno, el mas a la izquierda en
;   los bits 7-6. Las filas pares estan en el banco 0000h y las impares en
;   2000h. Cada fila ocupa 80 bytes.
; Idea: borrar solo los 2 bits del pixel con AND y luego escribir con OR, para
;       no alterar los pixeles vecinos del mismo byte.
; Conserva todos los registros.
; ----------------------------------------------------------------------------
PLOT_PIXEL PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH DI
    PUSH SI
    PUSH ES

    MOV PIX_CLR, DL         ; Guarda el color (MUL cambia DX)
    MOV SI, BX              ; SI = y (conserva el bit de paridad)
    MOV CX, AX              ; CX = x

    MOV AX, BX              ; AX = y
    SHR AX, 1               ; y/2: numero de fila dentro de su banco
    MOV BX, 80
    MUL BX                  ; (y/2)*80 = bytes hasta esa fila
    MOV DI, AX

    MOV AX, CX              ; AX = x
    SHR AX, 1
    SHR AX, 1               ; x/4: byte dentro de la fila
    ADD DI, AX

    TEST SI, 1              ; Fila impar?
    JZ  PP_BANK0
    ADD DI, 2000h           ; Si: banco 1 (entrelazado CGA)
PP_BANK0:
    MOV AX, CX
    AND AX, 3               ; x mod 4: posicion del pixel dentro del byte
    MOV BX, 3
    SUB BX, AX              ; 3 - (x mod 4): el mas a la izquierda va primero
    SHL BX, 1               ; Desplazamiento en bits: 0, 2, 4 o 6
    MOV CX, BX              ; CL = desplazamiento para SHL

    MOV AL, 3               ; Mascara 11b
    SHL AL, CL
    NOT AL                  ; AL = mascara que borra solo ese pixel
    MOV AH, PIX_CLR         ; AH = color
    SHL AH, CL              ; AH = color en la posicion del pixel

    MOV BX, 0B800h          ; Segmento de video CGA
    MOV ES, BX
    AND ES:[DI], AL         ; Borra el pixel viejo, conserva los vecinos
    OR  ES:[DI], AH         ; Escribe el color nuevo

    POP ES
    POP SI
    POP DI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
PLOT_PIXEL ENDP

; ----------------------------------------------------------------------------
; PUT_PIXEL: escribe un pixel solo si cae dentro de la pantalla.
; Entrada: AX = x (puede ser negativa), BX = y, SI = color (0..3).
; Conserva todos los registros.
; ----------------------------------------------------------------------------
PUT_PIXEL PROC
    CMP AX, 0               ; Fuera de la pantalla? no dibujar
    JL  PP_SKIP
    CMP AX, SCREEN_W
    JGE PP_SKIP
    CMP BX, 0
    JL  PP_SKIP
    CMP BX, SCREEN_H
    JGE PP_SKIP

    PUSH AX
    MOV AX, SI              ; El color va en AL
    MOV DL, AL              ; PLOT_PIXEL recibe el color en DL
    POP AX
    CALL PLOT_PIXEL
    RET
PP_SKIP:
    RET
PUT_PIXEL ENDP

; ----------------------------------------------------------------------------
; DRAW_DISK: circulo relleno. Recorre el cuadro que lo contiene y pinta los
; pixeles con dx^2 + dy^2 <= r^2. Se compara contra r^2 para evitar la raiz.
; Entrada: AX = centro X, BX = centro Y, CX = radio, SI = color (0..3).
; D_MODE: 0 = color fijo, 1 = patron Tierra, 2 = patron Marte.
; ----------------------------------------------------------------------------
DRAW_DISK PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP

    MOV D_CX, AX            ; Guarda centro y radio
    MOV D_CY, BX
    MOV D_R, CX
    MOV D_CLR, SI

    MOV AX, CX              ; D_R2 = radio*radio
    MOV BX, CX
    IMUL BX
    MOV D_R2, AX

    MOV AX, CX              ; dy empieza en -radio
    NEG AX
    MOV D_DY, AX

DD_ROW:
    MOV AX, D_DY
    CMP AX, D_R             ; dy ya paso el radio positivo?
    JLE DD_ROW_BODY
    JMP DD_END
DD_ROW_BODY:
    MOV AX, D_R             ; dx empieza en -radio
    NEG AX
    MOV D_DX, AX

DD_COL:
    MOV AX, D_DX
    CMP AX, D_R             ; dx ya paso el radio positivo?
    JLE DD_COL_BODY
    JMP DD_NEXT_ROW
DD_COL_BODY:
    MOV AX, D_DX            ; AX = dx*dx
    MOV BX, AX
    IMUL BX
    MOV BX, AX              ; BX = dx^2
    MOV AX, D_DY            ; AX = dy*dy
    MOV CX, AX
    IMUL CX
    ADD AX, BX              ; AX = dx^2 + dy^2
    CMP AX, D_R2
    JLE DD_PLOT             ; Dentro del circulo: pintar
    JMP DD_NEXT_COL

DD_PLOT:
    CMP D_MODE, 0           ; Color fijo?
    JNE DD_PATTERN
    MOV SI, D_CLR
    JMP DD_DRAW
DD_PATTERN:
    CMP D_MODE, 1           ; Patron de la Tierra?
    JNE DD_MARS
    CALL EARTH_COLOR        ; AL = color segun dx, dy
    JMP DD_GOT_PAT
DD_MARS:
    CALL MARS_COLOR         ; AL = color segun dx, dy
DD_GOT_PAT:
    XOR AH, AH
    MOV SI, AX
DD_DRAW:
    MOV AX, D_CX            ; x = centro + dx
    ADD AX, D_DX
    MOV BX, D_CY            ; y = centro + dy
    ADD BX, D_DY
    CALL PUT_PIXEL

DD_NEXT_COL:
    INC D_DX
    JMP DD_COL

DD_NEXT_ROW:
    INC D_DY
    JMP DD_ROW

DD_END:
    POP BP
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_DISK ENDP

; ----------------------------------------------------------------------------
; EARTH_COLOR: oceano (cian) o continente (blanco) segun el bit 3 de
; (dx*3 + dy*5). Es un patron repetitivo que simula manchas.
; Salida: AL = 1 (cian) o 3 (blanco). Conserva BX y CX.
; ----------------------------------------------------------------------------
EARTH_COLOR PROC
    PUSH BX
    PUSH CX

    MOV AX, D_DX
    MOV BX, 3
    IMUL BX                 ; AX = dx*3
    MOV CX, AX
    MOV AX, D_DY
    MOV BX, 5
    IMUL BX                 ; AX = dy*5
    ADD AX, CX              ; AX = dx*3 + dy*5
    TEST AX, 8              ; Bit 3 define las manchas
    JZ  EC_OCEAN
    MOV AL, 3               ; Blanco: continente
    JMP EC_END
EC_OCEAN:
    MOV AL, 1               ; Cian: oceano
EC_END:
    POP CX
    POP BX
    RET
EARTH_COLOR ENDP

; ----------------------------------------------------------------------------
; MARS_COLOR: magenta o blanco segun el bit 2 de (dx*7 + dy*4).
; Salida: AL = 2 (magenta) o 3 (blanco). Conserva BX y CX.
; ----------------------------------------------------------------------------
MARS_COLOR PROC
    PUSH BX
    PUSH CX

    MOV AX, D_DX
    MOV BX, 7
    IMUL BX                 ; AX = dx*7
    MOV CX, AX
    MOV AX, D_DY
    MOV BX, 4
    IMUL BX                 ; AX = dy*4
    ADD AX, CX              ; AX = dx*7 + dy*4
    TEST AX, 4              ; Bit 2 define las zonas
    JZ  MC_DARK
    MOV AL, 3               ; Blanco: zona clara
    JMP MC_END
MC_DARK:
    MOV AL, 2               ; Magenta: zona oscura
MC_END:
    POP CX
    POP BX
    RET
MARS_COLOR ENDP

; ============================================================================
; DIBUJO DE LA ESCENA
; ============================================================================

; ----------------------------------------------------------------------------
; DRAW_SCENE: dibuja un frame completo en orden de fondo a frente:
; fondo, planetas, sol, meta, obstaculos, naves, explosiones, tiempo y HUD.
; Cada cosa que aparece despues tapa a la anterior.
; ----------------------------------------------------------------------------
DRAW_SCENE PROC
    CALL CLEAR_SCREEN       ; Fondo negro
    CALL DRAW_STARS         ; Estrellas parpadeantes
    CALL DRAW_PLANET_EARTH  ; Tierra del lado de J1
    CALL DRAW_PLANET_MARS   ; Marte del lado de J2
    CALL DRAW_SUN           ; Sol al centro

    ; --- Linea de meta superior ---
    MOV AX, 8
    MOV BX, TOP_GOAL_Y
    MOV CX, 304
    MOV DX, 2
    MOV SI, 3               ; Blanco
    CALL DRAW_BOX

    ; --- Obstaculos activos: cada uno con su sprite segun AST_TYPE ---
    MOV DI, 0               ; DI = indice*2
DS_AST:
    CMP DI, OBS_LIMIT
    JL  DS_AST_BODY
    JMP DS_SHIPS
DS_AST_BODY:
    MOV BX, AST_TYPE[DI]    ; Tipo del obstaculo (0..3)
    SHL BX, 1               ; Tipo*2 para las tablas de DW
    MOV SI, SPR_TABLE[BX]   ; Offset del sprite
    MOV DX, PAL_TABLE[BX]   ; Offset de la paleta
    MOV AX, AST_X[DI]       ; X (puede ser negativa)
    MOV BX, AST_Y[DI]       ; Y
    CALL DRAW_SPRITE
    ADD DI, 2
    JMP DS_AST

DS_SHIPS:
    ; --- Nave 1 (si no esta desaparecida) ---
    CMP P1_PEN, 0
    JNE DS_P2
    MOV AX, P1_X
    MOV BX, P1_Y
    MOV SI, OFFSET SPR_SHIP
    MOV DX, OFFSET PAL_P1
    CALL DRAW_SPRITE

DS_P2:
    ; --- Nave 2 (si no esta desaparecida) ---
    CMP P2_PEN, 0
    JNE DS_EXPL
    MOV AX, P2_X
    MOV BX, P2_Y
    MOV SI, OFFSET SPR_SHIP
    MOV DX, OFFSET PAL_P2
    CALL DRAW_SPRITE

DS_EXPL:
    ; --- Explosiones en el centro de cada nave (12x12, centro en +6) ---
    MOV AX, P1_X
    ADD AX, 6
    MOV BX, P1_Y
    ADD BX, 6
    MOV CX, P1_PEN          ; Penalizacion restante = etapa de la explosion
    CALL DRAW_EXPLOSION

    MOV AX, P2_X
    ADD AX, 6
    MOV BX, P2_Y
    ADD BX, 6
    MOV CX, P2_PEN
    CALL DRAW_EXPLOSION

    CALL DRAW_TIMER_LINE    ; Linea central que se encoge
    CALL DRAW_HUD           ; Marcadores y segundos restantes
    RET
DRAW_SCENE ENDP

; ----------------------------------------------------------------------------
; DRAW_SPRITE: dibuja una matriz de 12x12 con transparencia y paleta.
; Entrada: AX = X destino, BX = Y destino, SI = offset del sprite,
;          DX = offset de la paleta.
; Idea: el codigo de cada pixel indica el color en la paleta. El codigo 0 es
;       transparente y se salta, igual que los pixeles fuera de la pantalla.
; ----------------------------------------------------------------------------
DRAW_SPRITE PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI

    MOV SPR_X, AX           ; Guarda los argumentos en variables
    MOV SPR_Y, BX
    MOV SPR_SRC, SI
    MOV SPR_PAL, DX
    MOV SPR_ROW, 0

DSP_ROW:
    MOV SPR_COL, 0

DSP_COL:
    ; --- 1) Indice del pixel en la matriz: fila*12 + columna ---
    MOV AX, SPR_ROW
    MOV CX, 12
    MUL CX                  ; AX = fila*12
    ADD AX, SPR_COL         ; AX = indice del pixel
    MOV BX, AX
    MOV SI, SPR_SRC
    MOV AL, [SI+BX]         ; AL = codigo del pixel
    CMP AL, 0               ; 0 = transparente
    JNE DSP_HAVE
    JMP DSP_NEXT

DSP_HAVE:
    ; --- 2) Codigo -> color CGA usando la paleta ---
    XOR AH, AH
    MOV BX, AX              ; BX = codigo (0..4)
    MOV SI, SPR_PAL
    MOV AL, [SI+BX]         ; Color CGA (0..3)
    MOV SPR_CLR, AL

    ; --- 3) Recorte en X ---
    MOV BX, SPR_X
    ADD BX, SPR_COL
    CMP BX, 0
    JGE DSP_XA
    JMP DSP_NEXT
DSP_XA:
    CMP BX, SCREEN_W
    JL  DSP_YC
    JMP DSP_NEXT

    ; --- Recorte en Y ---
DSP_YC:
    MOV CX, SPR_Y
    ADD CX, SPR_ROW
    CMP CX, 0
    JGE DSP_YA
    JMP DSP_NEXT
DSP_YA:
    CMP CX, SCREEN_H
    JL  DSP_PUT
    JMP DSP_NEXT

    ; --- 4) Escribe el pixel con PLOT_PIXEL (x en AX, y en BX, color en DL) ---
DSP_PUT:
    MOV AX, BX              ; AX = x
    MOV BX, CX              ; BX = y
    MOV DL, SPR_CLR         ; DL = color
    CALL PLOT_PIXEL

DSP_NEXT:
    INC SPR_COL             ; Siguiente columna
    CMP SPR_COL, 12
    JGE DSP_ROW_NEXT
    JMP DSP_COL

DSP_ROW_NEXT:
    INC SPR_ROW             ; Siguiente fila
    CMP SPR_ROW, 12
    JGE DSP_DONE
    JMP DSP_ROW

DSP_DONE:
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_SPRITE ENDP

; ----------------------------------------------------------------------------
; DRAW_TIMER_LINE: linea blanca en el centro. Su altura es proporcional al
; tiempo restante y su base queda fija en BOTTOM_Y, asi se encoge hacia abajo.
; altura = ticks_restantes * 166 / 1092
; ----------------------------------------------------------------------------
DRAW_TIMER_LINE PROC
    CALL GET_LEFT_TICKS     ; AX = ticks restantes
    MOV BX, TIMER_MAX_H
    MUL BX                  ; DX:AX = restantes*166
    MOV BX, MATCH_TICKS
    DIV BX                  ; AX = altura actual (0..166)

    CMP AX, 0
    JLE TL_DONE

    MOV DX, AX              ; DX = alto de la linea
    MOV BX, BOTTOM_Y
    SUB BX, DX              ; Borde superior = base - alto
    MOV AX, TIMER_X
    MOV CX, 2               ; Ancho de 2 pixeles
    MOV SI, 3               ; Blanco
    CALL DRAW_BOX
TL_DONE:
    RET
DRAW_TIMER_LINE ENDP

; ----------------------------------------------------------------------------
; DRAW_HUD: J1 y puntaje a la izquierda, segundos al centro, J2 a la derecha.
; segundos = ticks_restantes * 10 / 182 (porque 182/10 = 18.2 ticks por seg).
; ----------------------------------------------------------------------------
DRAW_HUD PROC
    MOV DH, 0               ; Fila 0
    MOV DL, 2
    MOV BX, OFFSET LBL_J1
    CALL PRINT_AT
    MOV AX, P1_SCORE
    CALL PRINT_NUM

    MOV DH, 0
    MOV DL, 15
    MOV BX, OFFSET LBL_TIME
    CALL PRINT_AT
    CALL GET_LEFT_TICKS
    MOV BX, 10
    MUL BX
    MOV BX, 182
    DIV BX                  ; AX = segundos restantes
    CALL PRINT_NUM

    MOV DH, 0
    MOV DL, 30
    MOV BX, OFFSET LBL_J2
    CALL PRINT_AT
    MOV AX, P2_SCORE
    CALL PRINT_NUM
    RET
DRAW_HUD ENDP

; ----------------------------------------------------------------------------
; CLEAR_SCREEN: pone en negro los dos bancos CGA (8000 bytes cada uno).
; ----------------------------------------------------------------------------
CLEAR_SCREEN PROC
    PUSH AX
    PUSH CX
    PUSH DI
    PUSH ES

    MOV AX, 0B800h          ; Segmento de video CGA
    MOV ES, AX
    XOR DI, DI              ; Banco 0: filas pares
    MOV CX, 4000            ; 8000 bytes = 4000 palabras
    XOR AX, AX              ; Color 0 = negro
    CLD
    REP STOSW

    MOV DI, 2000h           ; Banco 1: filas impares
    MOV CX, 4000
    REP STOSW

    POP ES
    POP DI
    POP CX
    POP AX
    RET
CLEAR_SCREEN ENDP

; ----------------------------------------------------------------------------
; DRAW_BOX: rectangulo relleno recortado a la pantalla. Usa PLOT_PIXEL, asi
; que funciona en el formato CGA de 2 bits por pixel.
; Entrada: AX = x (puede ser negativa), BX = y, CX = ancho, DX = alto,
;          SI = color (0..3).
; ----------------------------------------------------------------------------
DRAW_BOX PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP
    PUSH ES

    MOV RECT_CLR, SI        ; Guarda el color (solo se usa el byte bajo)

    MOV RECT_X0, AX         ; Esquina izquierda sin recortar
    ADD AX, CX
    MOV RECT_XEND, AX       ; Esquina derecha (exclusiva)
    MOV RECT_Y0, BX         ; Esquina superior sin recortar
    ADD BX, DX
    MOV RECT_YEND, BX       ; Esquina inferior (exclusiva)

    CMP RECT_X0, 0          ; Recorte izquierdo
    JGE DB_CX1
    MOV RECT_X0, 0
DB_CX1:
    CMP RECT_XEND, SCREEN_W ; Recorte derecho
    JLE DB_CY0
    MOV RECT_XEND, SCREEN_W

DB_CY0:
    CMP RECT_Y0, 0          ; Recorte superior
    JGE DB_CY1
    MOV RECT_Y0, 0
DB_CY1:
    CMP RECT_YEND, SCREEN_H ; Recorte inferior
    JLE DB_CHECK
    MOV RECT_YEND, SCREEN_H

DB_CHECK:
    MOV AX, RECT_XEND
    CMP AX, RECT_X0
    JLE DB_END              ; Ancho vacio: no dibujar
    MOV AX, RECT_YEND
    CMP AX, RECT_Y0
    JLE DB_END              ; Alto vacio: no dibujar

    MOV BP, RECT_Y0         ; BP = fila actual (PLOT_PIXEL no lo modifica)

DB_ROW:
    CMP BP, RECT_YEND
    JGE DB_END

    MOV AX, RECT_X0         ; Cada fila empieza en la columna izquierda
    MOV BOX_X, AX

DB_COL:
    MOV AX, BOX_X
    CMP AX, RECT_XEND
    JGE DB_NEXT_ROW         ; Fin de la fila
    MOV BX, BP              ; BX = y
    MOV DL, BYTE PTR RECT_CLR   ; DL = color
    CALL PLOT_PIXEL         ; AX = x
    INC BOX_X
    JMP DB_COL

DB_NEXT_ROW:
    INC BP                  ; Siguiente fila
    JMP DB_ROW

DB_END:
    POP ES
    POP BP
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_BOX ENDP

; ============================================================================
; TEXTO (teletipo de la BIOS, que respeta el color en BL)
; ============================================================================

; ----------------------------------------------------------------------------
; PRINT_AT: imprime una cadena terminada en '$' en la fila DH y columna DL.
; Entrada: DH = fila, DL = columna, BX = offset de la cadena.
; ----------------------------------------------------------------------------
PRINT_AT PROC
    PUSH AX
    PUSH BX
    PUSH SI

    MOV SI, BX              ; Guarda el offset antes de usar BH
    MOV AH, 02h             ; Coloca el cursor en DH, DL
    MOV BH, 00h             ; Pagina 0
    INT 10h

PA_LOOP:
    MOV AL, [SI]            ; Caracter actual
    CMP AL, '$'             ; Fin de cadena?
    JE  PA_END
    MOV AH, 0Eh             ; Teletipo: imprime y avanza el cursor
    MOV BH, 00h
    MOV BL, TEXT_CLR        ; Color del texto
    INT 10h
    INC SI
    JMP PA_LOOP

PA_END:
    POP SI
    POP BX
    POP AX
    RET
PRINT_AT ENDP

; ----------------------------------------------------------------------------
; PRINT_NUM: imprime AX como numero decimal sin signo.
; Idea: dividir entre 10 guardando los restos en la pila; al sacarlos salen
;       en el orden correcto.
; ----------------------------------------------------------------------------
PRINT_NUM PROC
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX

    MOV CX, 0               ; Contador de digitos
    MOV BX, 10
PN_DIV:
    MOV DX, 0
    DIV BX                  ; AX = AX/10, DX = cifra menos significativa
    PUSH DX
    INC CX
    CMP AX, 0
    JNE PN_DIV

PN_OUT:
    POP AX                  ; Ultima cifra primero
    ADD AL, '0'             ; Convierte a caracter ASCII
    MOV AH, 0Eh             ; Teletipo con color
    MOV BH, 00h
    MOV BL, TEXT_CLR
    INT 10h
    LOOP PN_OUT

    POP DX
    POP CX
    POP BX
    POP AX
    RET
PRINT_NUM ENDP

; ----------------------------------------------------------------------------
; PAUSE_FRAME: pausa de ~50 ms (INT 15h, funcion 86h, en microsegundos).
; Fija el ritmo del juego.
; ----------------------------------------------------------------------------
PAUSE_FRAME PROC
    MOV CX, 0000h
    MOV DX, 0C350h          ; 50000 us
    MOV AH, 86h
    INT 15h
    RET
PAUSE_FRAME ENDP

END MAIN