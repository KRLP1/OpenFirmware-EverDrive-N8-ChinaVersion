`timescale 1ns/1ps
// ss_motor.v — Motor de los save states (fases 1-3 y v5, docs/save-states-diseno.md). Implementación propia. GPL-3.0-or-later.
//
// Va en los RBF de juegos (macro N8_SS en n8_top.v). Con el reg 149 bit 0 = 1 (lo escribe el OS al lanzar un juego con
// la opción «Save states» y un mapper que la admite):
//
// 1. La lectura del mando (v5, 22-12-2026): el motor arma el byte con las 8 lecturas de $4016 del propio juego (bit 0 |
//    bit 1, A primero, en la bajada de M2). En la NES el dato solo llega a la FPGA con el CPLD en el modo 00 durante la
//    fase alta de M2 de esas lecturas (espia00; n8_top.v pone la condición del ciclo) y el bit 3 del reg 9 del CPLD (lo
//    pone el OS al lanzar); en la Famicom llega siempre. Medido en las dos consolas el 21-12-2026 (es lo que hace el
//    252.RBF del clon con el OS v13). El byte se compara con las tres combinaciones (las escribe el OS al lanzar en
//    $43F9-$43FB; de fábrica Abajo+Start = guardar, Arriba+Start = cargar, Arriba+Select = menú): solo dispara la segunda
//    lectura seguida con la combinación (un fallo de lectura no dispara; mantenerla pulsada tampoco repite).
//    Lecturas cortadas (issue 43): Egger Land (FDS) lee las direcciones solo hasta la primera pulsada (5-8 lecturas). Si al
//    llegar el strobe siguiente la lectura se quedó en 5-7 y la última dio 1, las que faltan cuentan como sin pulsar.
// 2. Gancho del NMI solo con una acción pendiente: la lectura del vector ($FFFA/$FFFB) devuelve $4200 y la CPU salta a
//    la M4K de este módulo, que la FPGA sirve en $4200-$43FF solo mientras dura el gancho (est = SONDEO). El programa del
//    gancho (lo escribe el OS al lanzar, os/src/ss.s) lee la acción en $43F8 y entra en el modo SS; sin acción (no
//    debería pasar) salta a ($FFFA) sin gancho. En los demás fotogramas el NMI del juego no se toca: ningún retraso.
//    (Hasta la v4 el gancho iba en cada NMI con un sondeo que leía el mando: 63-95 ciclos por fotograma, los temblores
//    de Battletoads y otros, issues #32, #34, #36.)
// 3. No rompe la lectura del mando del juego: espía el strobe ($4016 escrito, sin mirar el dato) y cuenta las lecturas
//    de $4016/$4017; si el juego está a mitad de leer el mando, ese NMI va sin gancho. A los 255 ciclos sin tocarlo ya no
//    está a mitad: hay strobes sin lecturas (Battletoads, al arrancar) y lecturas que se quedan en la cuarta, la de Start
//    (Metroid del FDS, en cada fotograma).
// 4. Para guardar o cargar, el programa del gancho escribe $43F5: «modo SS» (ss_os). La CPU ve el mapa del OS (su imagen en la
//    PRG-RAM en $8000, la ventana $6000 con el reg 129, la de $4800 con el 128), el CPLD pasa al modo 11 (la SD) y los
//    regs 128-130 aceptan escrituras; el mapper del juego NO se resetea y la PPU sigue con el mapa del juego, salvo las
//    nametables, que se ven lineales ($2000-$27FF = las dos páginas de la CIRAM) para poder leerlas y escribirlas
//    enteras. $43F6 vuelve al mapa del juego (el programa de salida, en la M4K, escribe luego los registros del mapper y
//    salta a ($FFFA)).
// 5. Espías (solo con el juego corriendo, no en el gancho ni en el modo SS): $2000, $2001, el registro t, x y w de
//    $2005/$2006 (como la PPU: $2002 leído pone w a 0) y las escrituras de la APU $4000-$4017 (en la M4K, $43C0-$43D7;
//    también en el modo OS, para que el OS compruebe si llegan: en el N8 de NES el dato de $4000-$41FF no llega y lo
//    espiado no vale).
// 6. Exportación de los registros del mapper (solo lectura): 16 bytes, 0-7 en $43E8-$43EF y 8-15 en $43D8-$43DF (map_exp,
//    de n8_top; esos ocho de la APU espiada, $4018-$401F, no valen nada).
// 7. Control del modo SS (fase 2, $43F7, solo en el modo SS; a 0 al salir): bit 0 = vista de la fuente (n8_top: la PPU
//    lee sus patrones del banco 127 de la CHR, la fuente del menú del OS: el menú y los mensajes dentro del juego), bits 2-1 =
//    el banco de 8 KiB de la CHR-RAM que se ve en $0000-$1FFF (fase 5d: los 32 KiB del mapper 30; 5e: 28, 96 y los 16 KiB del 13), bit 3 =
//    CHR prestada (v7): los juegos con 512 KiB de CHR-ROM ocupan el banco 127, así que el OS copia sus primeros 8 KiB, pone ahí
//    la fuente y los repone al salir; el bit deja escribir en la CHR-ROM y, mientras vale 1, cualquier RESET va al menú del OS
//    (que vuelve a cargar el juego), bit 7 = al menú del OS (n8_os_iface vuelve al modo OS como con el RESET largo, sin parar M2).
// 8. Fase 3: copia de la paleta en $42E0-$42FF (las escrituras del juego en $3F00-$3F1F por $2007, con el registro v
//    que siguen $2006 y $2007), por si la PPU no devuelve bien la paleta (revisión E de la Famicom, clónicas); y la
//    página de la última DMA de la OAM ($4014) en $43FC y bit 7 de $43FD = vista: el OS saca la OAM de la RAM en vez de
//    leer $2004, que antes de la PPU G no vale.
// 9. Fase 4a: copia de los registros de sonido de expansión que no se pueden leer (VRC6, VRC7): el mapper avisa con
//    snd_we/snd_i en cada escritura que su chip acepta y aquí se guarda el dato en $4200 + snd_i. Es solo escuchar el bus,
//    como los demás espías: la FPGA no conduce nada ni toca el NMI. Fase 4b: la copia son 144 bytes, $4230-$42BF (Namco
//    163, MMC5 y FDS, con sus registros que no se exportan; VRC6 y VRC7, en $4240-$427F).
// 10. Fase 4b: el programa previo. Un programa de la M4K puede salir del modo SS ($43F6), escribir en el mapper y volver a
//    entrar ($43F5): est sigue en SONDEO. En el gancho, fuera del modo SS, solo se puede escribir $4300-$43FF (el FDS tiene
//    registros en $42xx).
//
// Mapa de $4200-$43FF (la M4K, 512 bytes; la CPU la lee en el gancho, en el modo SS y en el modo OS):
//   $4200-$43BF  RAM: programas del gancho y de salida y lo que el OS quiera (escritura en el modo OS, en el gancho y
//                en el modo SS)
//   $43C0-$43DF  la APU espiada ($4000-$401F; solo valen $4000-$4017)
//   $43E0 t[7:0]  $43E1 t[14:8]  $43E2 bit 7 = w, bits 2-0 = x  $43E3 $2000  $43E4 $2001
//   $43E5 estado: bit 0 = modo SS, bits 2-1 = est, bit 3 = gancho armado, bit 4 = reg 149 bit 0
//   $43E6 versión del motor (7)  $43E7 $A5   $43E8-$43EF y $43D8-$43DF registros del mapper
//   $4230-$42BF los registros de sonido de expansión y otros del mapper (copia: el OS le pone los valores de encendido al
//   lanzar)
//   $42E0-$42FF la paleta del juego (copia: el OS la llena de $FF al lanzar)   $43FC página de la DMA de la OAM, $43FD bit 7
//   = la DMA se vio   $43E5 bits 6-5 = 11 (el espía, siempre desde la v5)
//   $43F8 acción (0, 1 guardar, 2 cargar, 3 menú)
//   $43F0-$43F3 RAM (el gancho guarda A, X, Y; el OS, S)
// Escrituras con efecto (además de la RAM): $43F5 entrar en el modo SS, $43F6 salir,
// $43F7 control (modo SS), $43F9/$43FA/$43FB las combinaciones de guardar, cargar y menú.

module ss_motor (
    input  wire        clk,
    input  wire        m2,
    input  wire [14:0] cpu_a,
    input  wire [7:0]  cpu_d,
    input  wire        romsel_n,
    input  wire        cpu_rw,
    input  wire        os_mode,     // menú: el OS escribe la M4K; ningún gancho
    input  wire        parada,      // RBF de ROM grandes: el modo OS de ahora es una parada del juego
    input  wire        mem_off,     // M2 parado (reset de la consola): todo a reposo
    input  wire [7:0]  ss_cfg,      // reg 149: bit 0 = save states activos (bit 1: sin uso desde la v5)
    input  wire [127:0] map_exp,    // registros del mapper: byte i = $43E8 + i (8-15: $43D8 + i - 8)
    input  wire        snd_we,      // fase 4a: el mapper escribe un registro de sonido en este ciclo (válido al bajar M2)
    input  wire [7:0]  snd_i,       //   su sitio en la copia ($4200 + snd_i; $30-$BF); el dato es cpu_d

    output reg         ss_os,       // modo SS: mapa de la CPU del OS y CPLD en 11
    output wire [7:0]  dout,
    output wire        drive,       // la FPGA conduce los 8 bits (n8_top lo filtra con M2 y R/W)
    output wire        vec_now,     // conduce el vector $FFFA/$FFFB (para los bancos de pruebas)
    output wire        ss_vista,    // modo SS con la vista de la fuente ($43F7 bit 0)
    output wire        ss_al_os,    // al menú del OS ($43F7 bit 7)
    output wire [1:0]  ss_chr_b,    // modo SS: banco de 8 KiB de la CHR-RAM que ve la PPU ($43F7 bits 2-1; mappers 30, 28, 96 y 13)
    output wire        ss_presta,   // modo SS: la CHR-ROM se puede escribir y un RESET va al menú ($43F7 bit 3)
    output wire        repon,       // un programa de la M4K escribe en el mapper (gancho, fuera del modo SS): fase 6a
    output wire        gancho,      // el NMI enganchado (vector, programa, modo SS y salida)
    output wire        espia00      // pedir el modo 00 del CPLD en las lecturas de $4016 (n8_top pone el ciclo)
);

    // Combinaciones (A B Select Start Arriba Abajo Izquierda Derecha, bit 7-0): de fábrica Abajo+Start, Arriba+Start y
    // Arriba+Select; el OS escribe las suyas al lanzar.
    reg  [7:0] c_guardar, c_cargar, c_menu;
    reg  [7:0] ctl;
    initial begin c_guardar = 8'h14; c_cargar = 8'h18; c_menu = 8'h28; ctl = 8'd0; end
    localparam [7:0] SONDEO_HI     = 8'h42;   // el vector del gancho: $4200
    localparam [1:0] REPOSO = 2'd0, VECTOR = 2'd1, SONDEO = 2'd2;

    // ------------------------------------------------------------ decodificación
    wire a_m4k  = romsel_n && cpu_a[14:9] == 6'b100001;                               // $4200-$43FF
    wire a_vec  = !romsel_n && cpu_a[14:1] == 14'h3FFD;                               // $FFFA/$FFFB
    wire a_4016 = romsel_n && cpu_a == 15'h4016;
    wire a_4017 = romsel_n && cpu_a == 15'h4017;
    wire a_apu  = romsel_n && cpu_a[14:5] == 10'b1000000000 && cpu_a[4:0] <= 5'h17;   // $4000-$4017
    wire a_ppu  = romsel_n && cpu_a[14:13] == 2'b01;                                  // $2000-$3FFF
    wire a_4014 = romsel_n && cpu_a == 15'h4014;
    wire wr     = !cpu_rw;

    reg  [1:0]  est;
    reg         vhi;                // VECTOR: ya se leyó $FFFB (el byte alto del gancho)
    reg  [2:0]  vcnt;               // VECTOR: lecturas que no son del vector (DMA del DMC)
    reg         pend;               // el juego escribió $4016 (strobe) y aún no leyó los 8 bits de $4016
    reg  [3:0]  n16, n17;           // lecturas de $4016/$4017 desde el último strobe (se quedan en 8)
    reg  [7:0]  calma;              // ciclos desde el último acceso del juego a $4016/$4017 (se queda en 255)
    reg  [7:0]  sh, pad_ant, accion;
    reg         igual;              // el byte del mando de esta lectura es el mismo que el de la anterior
    reg  [7:0]  r2000, r2001;
    reg  [14:0] t;
    reg  [2:0]  x;
    reg         w;
    reg  [13:0] v;                  // fase 3: el v de la PPU (para la copia de la paleta)
    reg  [7:0]  oam_pag, oam_cand;  // fase 3: la página de la DMA de la OAM
    reg         oam_ok, oam_dma, oam_st;

    initial begin
        est = REPOSO; ss_os = 1'b0; vhi = 1'b0; vcnt = 3'd0; pend = 1'b0; n16 = 4'd0; n17 = 4'd0; calma = 8'd0;
        sh = 8'd0; pad_ant = 8'd0; accion = 8'd0; igual = 1'b0;
        r2000 = 8'd0; r2001 = 8'd0; t = 15'd0; x = 3'd0; w = 1'b0;
        v = 14'd0; oam_pag = 8'd0; oam_cand = 8'd0; oam_ok = 1'b0; oam_dma = 1'b0; oam_st = 1'b0;
    end

    wire juego  = !os_mode && !ss_os && est == REPOSO;    // el juego corre: espías y lectura del mando
    // v5: el CPLD en el modo 00 en las lecturas de $4016 del juego (n8_top.v pone la condición del ciclo)
    assign espia00 = juego && !mem_off && ss_cfg[0];
    wire mando_ok = (&calma) || (!pend && (n16 == 4'd0 || n16 == 4'd8) && (n17 == 4'd0 || n17 == 4'd8));
    // solo se engancha el NMI con una acción pendiente (la armó la lectura del mando del propio juego)
    wire armado = ss_cfg[0] && !os_mode && !ss_os && mando_ok && accion != 8'd0;
    wire bit_mando = cpu_d[0] | cpu_d[1];
    wire [7:0] pad_juego = {sh[6:0], bit_mando};
    // la lectura cortada en una dirección pulsada: las 5-7 leídas, a la izquierda, y el resto a 0
    // (sin mirar pend: Egger Land lee después las 8 de $4017, que lo borran; el strobe pone n16 a 0, así que no se repite)
    wire       corta     = !n16[3] && n16[2] && n16[1:0] != 2'd0 && sh[0];
    wire [7:0] pad_corto = n16[1:0] == 2'd1 ? {sh[4:0], 3'd0} : n16[1:0] == 2'd2 ? {sh[5:0], 2'd0} : {sh[6:0], 1'b0};
    wire [7:0] pad_nuevo = a_4016 && wr ? pad_corto : pad_juego;    // el strobe cierra la cortada; si no, la octava
    // el byte del mando de 8 lecturas: la acción (dispara el segundo seguido igual; mantenerlo no repite)
    function [7:0] accion_de(input [7:0] p, input [7:0] ant, input ig);
        accion_de = (p != ant || ig) ? 8'd0 : p == c_guardar ? 8'd1 : p == c_cargar ? 8'd2 : p == c_menu ? 8'd3 : 8'd0;
    endfunction

    always @(negedge m2) begin
        if (mem_off || os_mode) begin
            est   <= REPOSO;
            ss_os <= 1'b0;
            ctl   <= 8'd0;
            pend <= 1'b0; n16 <= 4'd0; n17 <= 4'd0;
            accion <= 8'd0; oam_ok <= 1'b0; oam_dma <= 1'b0;
        end else begin
            // ---- el gancho
            case (est)
                REPOSO: if (armado && a_vec && cpu_rw && !cpu_a[0]) begin
                            est  <= VECTOR;
                            vhi  <= 1'b0;
                            vcnt <= 3'd0;
                        end
                // La lectura del vector puede repetirse y llevar en medio la lectura de la DMA del DMC (la CPU se para en
                // una lectura, la repite y la DMA lee la muestra): se sigue en VECTOR, sirviendo $FFFA y $FFFB, hasta la
                // primera lectura del programa del gancho ($4200). Una escritura, o 8 lecturas de otra cosa, es que no era
                // el NMI.
                VECTOR: if (a_m4k && vhi)                          est <= SONDEO;
                        else if (wr)                               est <= REPOSO;
                        else if (a_vec && cpu_a[0])                vhi <= 1'b1;
                        else if (!a_vec) begin
                            vcnt <= vcnt + 3'd1;
                            if (vcnt == 3'd7) est <= REPOSO;
                        end
                SONDEO: if (a_vec && cpu_rw && cpu_a[0] && !ss_os) est <= REPOSO; // el jmp ($FFFA) del final
                default: est <= REPOSO;
            endcase
            // ---- el mando del juego: el byte de sus 8 lecturas de $4016 (bit 0 | bit 1, A primero) y la acción
            if (juego) begin
                if (a_4016 || a_4017) calma <= 8'd0;
                else if (!(&calma))   calma <= calma + 8'd1;
                if (a_4016 && wr) begin             // (sin mirar el dato del strobe)
                    pend   <= 1'b1;
                    n16    <= 4'd0;
                    n17    <= 4'd0;
                end else if (a_4016 && cpu_rw && n16 != 4'd8) begin
                    n16 <= n16 + 4'd1;
                    sh  <= pad_juego;
                    if (n16 == 4'd7) pend <= 1'b0;
                end else if (a_4017 && cpu_rw && n17 != 4'd8) begin
                    n17 <= n17 + 4'd1;
                    if (n17 == 4'd7) pend <= 1'b0;
                end
                if (a_4016 && (wr ? corta : n16 == 4'd7)) begin
                    pad_ant <= pad_nuevo;
                    igual   <= pad_nuevo == pad_ant;
                    if (accion == 8'd0) accion <= accion_de(pad_nuevo, pad_ant, igual);
                end
            end
            // ---- el programa del gancho y el OS
            if ((est == SONDEO || ss_os || (est == VECTOR && vhi)) && a_m4k && wr) case (cpu_a[8:0])
                9'h1F5: ss_os <= 1'b1;
                9'h1F6: begin ss_os <= 1'b0; ctl <= 8'd0; accion <= 8'd0; end
                9'h1F7: if (ss_os) ctl <= cpu_d;
                default: ;
            endcase
            // ---- la DMA de la OAM: tras escribir $4014, la primera lectura de $xx00 seguida de la de $xx01 da la página
            if (juego && a_4014 && wr) begin
                oam_dma <= 1'b1;
                oam_st  <= 1'b0;
            end else if (oam_dma && cpu_rw) begin
                if (cpu_a[7:0] == 8'h00) begin
                    oam_cand <= {!romsel_n, cpu_a[14:8]};
                    oam_st   <= 1'b1;
                end else if (oam_st && cpu_a[7:0] == 8'h01 && oam_cand == {!romsel_n, cpu_a[14:8]}) begin
                    oam_pag <= oam_cand;
                    oam_ok  <= 1'b1;
                    oam_dma <= 1'b0;
                end else
                    oam_st <= 1'b0;
            end
            // ---- espías de la PPU (como la PPU: t, x, w)
            if (juego && a_ppu) begin
                if (wr) case (cpu_a[2:0])
                    3'd0: begin r2000 <= cpu_d; t[11:10] <= cpu_d[1:0]; end
                    3'd1: r2001 <= cpu_d;
                    3'd5: begin
                        if (!w) begin t[4:0] <= cpu_d[7:3]; x <= cpu_d[2:0]; end
                        else    begin t[9:5] <= cpu_d[7:3]; t[14:12] <= cpu_d[2:0]; end
                        w <= !w;
                    end
                    3'd6: begin
                        if (!w) begin t[13:8] <= cpu_d[5:0]; t[14] <= 1'b0; end
                        else    begin t[7:0]  <= cpu_d; v <= {t[13:8], cpu_d}; end
                        w <= !w;
                    end
                    3'd7: v <= v + (r2000[2] ? 14'd32 : 14'd1);
                    default: ;
                endcase
                else if (cpu_a[2:0] == 3'd2) w <= 1'b0;
                else if (cpu_a[2:0] == 3'd7) v <= v + (r2000[2] ? 14'd32 : 14'd1);
            end
        end
    end

    // las combinaciones: en el modo OS (al lanzar), en el gancho y en el modo SS; no vuelven a fábrica con el reset
    always @(negedge m2)
        if (!mem_off && a_m4k && wr && (os_mode || ss_os || est == SONDEO)) case (cpu_a[8:0])
            9'h1F9: c_guardar <= cpu_d;
            9'h1FA: c_cargar  <= cpu_d;
            9'h1FB: c_menu    <= cpu_d;
            default: ;
        endcase
    // Fase 6a: los registros que el juego no puede escribir (los cambia una lectura, el botón RESET...) los mappers los toman de
    // una escritura con esta señal. En el gancho nadie más escribe en $8000-$FFFF.
    assign repon    = est == SONDEO && !ss_os;
    assign gancho   = est != REPOSO;
    assign ss_vista = ss_os && ctl[0];
    assign ss_al_os = ss_os && ctl[7];
    assign ss_chr_b = ctl[2:1];
    // (sin ss_os: con M2 parado los dos siguen como estaban, y ctl solo se escribe en el modo SS y se borra al salir)
    assign ss_presta = ctl[3];

    // ------------------------------------------------------------ M4K (512 x 8, en el dominio de clk)
    // La escritura se toma en la bajada de M2 (dirección y dato) y se hace en la M4K 2-3 ciclos de clk después.
    wire we_cpu = a_m4k && wr && (os_mode || ss_os || (cpu_a[8] && (est == SONDEO || (est == VECTOR && vhi))));
    wire we_apu = (juego || (os_mode && !parada)) && a_apu && wr;
    // la copia de la paleta: $3F10/$3F14/$3F18/$3F1C son $3F00/$3F04/$3F08/$3F0C (como en la PPU)
    wire we_pal = juego && a_ppu && wr && cpu_a[2:0] == 3'd7 && v[13:8] == 6'h3F;
    wire [4:0] pal_i = {v[4] && v[1:0] != 2'b00, v[3:0]};
    wire we_snd = juego && snd_we;
    reg  [8:0] wq_a;
    reg  [7:0] wq_d;
    reg        wq_t;
    initial begin wq_a = 9'd0; wq_d = 8'd0; wq_t = 1'b0; end
    always @(negedge m2) if (we_cpu || we_apu || we_pal || we_snd) begin
        wq_a <= we_apu ? {4'b1110, cpu_a[4:0]} : we_pal ? {4'b0111, pal_i} : we_snd ? {1'b0, snd_i} : cpu_a[8:0];
        wq_d <= cpu_d;
        wq_t <= !wq_t;
    end

    reg [7:0] mem [0:511];
    reg [7:0] q;
    reg [2:0] wt_s;
    integer i;
    initial begin
        for (i = 0; i < 512; i = i + 1) mem[i] = 8'h00;
        q = 8'h00; wt_s = 3'd0;
    end
    always @(posedge clk) begin
        wt_s <= {wt_s[1:0], wq_t};
        if (wt_s[2] != wt_s[1]) mem[wq_a] <= wq_d;
        q <= mem[cpu_a[8:0]];
    end

    // ------------------------------------------------------------ lecturas
    reg [7:0] reg_q;
    always @(*) begin
        case (cpu_a[3:0])
            4'h0: reg_q = t[7:0];
            4'h1: reg_q = {1'b0, t[14:8]};
            4'h2: reg_q = {w, 4'd0, x};
            4'h3: reg_q = r2000;
            4'h4: reg_q = r2001;
            4'h5: reg_q = {3'b011, ss_cfg[0], armado, est, ss_os};     // (bits 6-5: el espía siempre, desde la v5)
            4'h6: reg_q = 8'h07;
            4'h7: reg_q = 8'hA5;
            default: reg_q = map_exp[{cpu_a[2:0], 3'b000} +: 8];
        endcase
    end
    wire lee_exp2   = cpu_a[8:3] == 6'b111011;         // $43D8-$43DF: bytes 8-15 del mapper
    wire [7:0] exp2_q = map_exp[{1'b1, cpu_a[2:0], 3'b000} +: 8];
    wire lee_reg    = cpu_a[8:4] == 5'h1E;             // $43E0-$43EF
    wire lee_accion = cpu_a[8:0] == 9'h1F8;
    wire lee_oam    = cpu_a[8:1] == 8'hFE;              // $43FC página, $43FD bit 7 = vista
    wire [7:0] oam_q = cpu_a[0] ? {oam_ok, 7'd0} : oam_pag;
    wire lee_m4k    = a_m4k && cpu_rw && (os_mode || ss_os || est == SONDEO || (est == VECTOR && vhi));
    wire vec_lo     = a_vec && cpu_rw && !cpu_a[0] && ((est == REPOSO && armado) || (est == VECTOR && !vhi));
    wire vec_hi     = est == VECTOR && a_vec && cpu_rw && cpu_a[0];
    assign vec_now = vec_lo || vec_hi;
    assign drive   = lee_m4k || vec_now;
    assign dout    = vec_lo ? 8'h00 : vec_hi ? SONDEO_HI :
                     lee_accion ? accion :
                     lee_reg ? reg_q : lee_exp2 ? exp2_q : lee_oam ? oam_q : q;

endmodule
