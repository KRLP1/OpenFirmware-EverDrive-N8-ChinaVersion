`timescale 1ns/1ps
// ss_motor.v — Motor de los save states (fases 1 y 2, docs/save-states-diseno.md). Implementación propia. GPL-3.0-or-later.
//
// Va en los RBF de juegos (macro N8_SS en n8_top.v). Con el reg 144 bit 0 = 1 (lo escribe el OS al lanzar un juego con
// la opción «Save states» y un mapper que la admite):
//
// 1. Gancho del NMI en cada fotograma. En la NES la FPGA no ve el dato del mando (fase 0), así que en cada NMI la CPU
//    pasa por un «sondeo» nuestro que lee el mando y decide. La lectura del vector ($FFFA/$FFFB) devuelve $4200: la
//    CPU salta a la M4K de este módulo, que la FPGA sirve en $4200-$43FF solo mientras dura el gancho (est = SONDEO).
//    El programa del sondeo lo escribe el OS en la M4K al lanzar el juego (os/src/ss.s); al acabar salta a ($FFFA),
//    esta vez sin gancho: la CPU entra en el NMI del juego, como si no hubiera pasado nada (~90 ciclos más tarde).
// 2. No rompe la lectura del mando del juego: espía el strobe ($4016 escrito) y cuenta las lecturas de $4016/$4017;
//    si el juego está a mitad de leer el mando (o con el strobe a 1), ese NMI va sin gancho. Sin mirar el DATO escrito:
//    en el N8 de NES el transceptor no deja pasar el bus de datos en $4000-$41FF (medido en la fase 0), así que cualquier
//    escritura en $4016 cuenta como un strobe y hasta las 8 lecturas siguientes no hay gancho (el strobe a 1, entre las
//    dos escrituras, queda dentro). Con el dato, en la NES el strobe parecía siempre a 1 y el gancho no se armaba nunca.
// 3. El sondeo escribe cada lectura del mando en $43F4: aquí se arma el byte (bit 0 | bit 1, A primero) y se compara
//    con las tres combinaciones (fase 2: las escribe el OS al lanzar en $43F9-$43FB; de fábrica Abajo+Start = guardar,
//    Arriba+Start = cargar, Arriba+Select = menú). Solo dispara el segundo fotograma seguido con la combinación (un fallo
//    de lectura de un fotograma no dispara; mantenerla pulsada tampoco repite). El sondeo lee la acción en $43F8.
// 4. Para guardar o cargar, el sondeo escribe $43F5: «modo SS» (ss_os). La CPU ve el mapa del OS (su imagen en la
//    PRG-RAM en $8000, la ventana $6000 con el reg 129, la de $4800 con el 128), el CPLD pasa al modo 11 (la SD) y los
//    regs 128-130 aceptan escrituras; el mapper del juego NO se resetea y la PPU sigue con el mapa del juego, salvo las
//    nametables, que se ven lineales ($2000-$27FF = las dos páginas de la CIRAM) para poder leerlas y escribirlas
//    enteras. $43F6 vuelve al mapa del juego (el programa de salida, en la M4K, escribe luego los registros del mapper y
//    salta a ($FFFA)).
// 5. Espías (solo con el juego corriendo, no en el sondeo ni en el modo SS): $2000, $2001, el registro t, x y w de
//    $2005/$2006 (como la PPU: $2002 leído pone w a 0) y las escrituras de la APU $4000-$4017 (en la M4K, $43C0-$43D7;
//    también en el modo OS, para que el OS compruebe si llegan: en el N8 de NES el dato de $4000-$41FF no llega y lo
//    espiado no vale).
// 6. Exportación de los registros del mapper (solo lectura): 16 bytes, 0-7 en $43E8-$43EF y 8-15 en $43D8-$43DF (map_exp,
//    de n8_top; esos ocho de la APU espiada, $4018-$401F, no valen nada).
// 7. Control del modo SS (fase 2, $43F7, solo en el modo SS; a 0 al salir): bit 0 = vista de la fuente (n8_top: la PPU
//    lee sus patrones del banco 127 de la CHR, la fuente del menú del OS: el menú y los mensajes dentro del juego), bit 7 =
//    al menú del OS (n8_os_iface vuelve al modo OS como con el RESET largo, sin parar M2).
//
// Mapa de $4200-$43FF (la M4K, 512 bytes; la CPU la lee en el sondeo, en el modo SS y en el modo OS):
//   $4200-$43BF  RAM: programas del sondeo y de salida y lo que el OS quiera (escritura en el modo OS, en el sondeo y
//                en el modo SS)
//   $43C0-$43DF  la APU espiada ($4000-$401F; solo valen $4000-$4017)
//   $43E0 t[7:0]  $43E1 t[14:8]  $43E2 bit 7 = w, bits 2-0 = x  $43E3 $2000  $43E4 $2001
//   $43E5 estado: bit 0 = modo SS, bits 2-1 = est, bit 3 = gancho armado, bit 4 = reg 144 bit 0
//   $43E6 versión del motor (2)  $43E7 $A5   $43E8-$43EF y $43D8-$43DF registros del mapper
//   $43F8 acción (0, 1 guardar, 2 cargar, 3 menú)
//   $43F0-$43F3 RAM (el sondeo guarda A, X, Y; el OS, S)
// Escrituras con efecto (además de la RAM): $43F4 una lectura del mando, $43F5 entrar en el modo SS, $43F6 salir,
// $43F7 control (modo SS), $43F9/$43FA/$43FB las combinaciones de guardar, cargar y menú.

module ss_motor (
    input  wire        clk,
    input  wire        m2,
    input  wire [14:0] cpu_a,
    input  wire [7:0]  cpu_d,
    input  wire        romsel_n,
    input  wire        cpu_rw,
    input  wire        os_mode,     // menú: el OS escribe la M4K; ningún gancho
    input  wire        mem_off,     // M2 parado (reset de la consola): todo a reposo
    input  wire [7:0]  ss_cfg,      // reg 144: bit 0 = gancho activo
    input  wire [127:0] map_exp,    // registros del mapper: byte i = $43E8 + i (8-15: $43D8 + i - 8)

    output reg         ss_os,       // modo SS: mapa de la CPU del OS y CPLD en 11
    output wire [7:0]  dout,
    output wire        drive,       // la FPGA conduce los 8 bits (n8_top lo filtra con M2 y R/W)
    output wire        vec_now,     // conduce el vector $FFFA/$FFFB (para los bancos de pruebas)
    output wire        ss_vista,    // modo SS con la vista de la fuente ($43F7 bit 0)
    output wire        ss_al_os     // al menú del OS ($43F7 bit 7)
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
    wire wr     = !cpu_rw;

    reg  [1:0]  est;
    reg         vhi;                // VECTOR: ya se leyó $FFFB (el byte alto del gancho)
    reg  [2:0]  vcnt;               // VECTOR: lecturas que no son del vector (DMA del DMC)
    reg         pend;               // el juego escribió $4016 (strobe) y aún no leyó los 8 bits de $4016
    reg  [3:0]  n16, n17;           // lecturas de $4016/$4017 desde el último strobe (se quedan en 8)
    reg  [7:0]  sh, pad_ant, accion;
    reg  [2:0]  nb;
    reg         igual;              // el mando de este sondeo es el mismo que el del anterior
    reg  [7:0]  r2000, r2001;
    reg  [14:0] t;
    reg  [2:0]  x;
    reg         w;

    initial begin
        est = REPOSO; ss_os = 1'b0; vhi = 1'b0; vcnt = 3'd0; pend = 1'b0; n16 = 4'd0; n17 = 4'd0;
        sh = 8'd0; pad_ant = 8'd0; accion = 8'd0; nb = 3'd0; igual = 1'b0;
        r2000 = 8'd0; r2001 = 8'd0; t = 15'd0; x = 3'd0; w = 1'b0;
    end

    wire juego  = !os_mode && !ss_os && est == REPOSO;    // el juego corre: espías y vigilancia del mando
    wire mando_ok = !pend && (n17 == 4'd0 || n17 == 4'd8);
    wire armado = ss_cfg[0] && !os_mode && !ss_os && mando_ok;
    wire [7:0] pad_nuevo = {sh[6:0], cpu_d[0] | cpu_d[1]};

    always @(negedge m2) begin
        if (mem_off || os_mode) begin
            est   <= REPOSO;
            ss_os <= 1'b0;
            ctl   <= 8'd0;
            pend <= 1'b0; n16 <= 4'd0; n17 <= 4'd0;
            accion <= 8'd0; nb <= 3'd0;
        end else begin
            // ---- el gancho
            case (est)
                REPOSO: if (armado && a_vec && cpu_rw && !cpu_a[0]) begin
                            est  <= VECTOR;
                            nb   <= 3'd0;
                            vhi  <= 1'b0;
                            vcnt <= 3'd0;
                        end
                // La lectura del vector puede repetirse y llevar en medio la lectura de la DMA del DMC (la CPU se para en
                // una lectura, la repite y la DMA lee la muestra): se sigue en VECTOR, sirviendo $FFFA y $FFFB, hasta la
                // primera lectura del sondeo ($4200). Una escritura, o 8 lecturas de otra cosa, es que no era el NMI.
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
            // ---- el mando del juego (fuera del sondeo)
            if (juego) begin
                if (a_4016 && wr) begin             // (sin mirar el dato: en la NES no llega)
                    pend   <= 1'b1;
                    n16    <= 4'd0;
                    n17    <= 4'd0;
                end else if (a_4016 && cpu_rw && n16 != 4'd8) begin
                    n16 <= n16 + 4'd1;
                    if (n16 == 4'd7) pend <= 1'b0;
                end else if (a_4017 && cpu_rw && n17 != 4'd8)
                    n17 <= n17 + 4'd1;
            end
            // ---- el sondeo y los mandos del OS
            if ((est == SONDEO || ss_os || (est == VECTOR && vhi)) && a_m4k && wr) case (cpu_a[8:0])
                9'h1F4: begin
                    sh <= pad_nuevo;
                    nb <= nb + 3'd1;
                    if (nb == 3'd7) begin
                        pad_ant <= pad_nuevo;
                        igual   <= pad_nuevo == pad_ant;
                        accion  <= (pad_nuevo != pad_ant || igual) ? 8'd0 :
                                   pad_nuevo == c_guardar ? 8'd1 :
                                   pad_nuevo == c_cargar  ? 8'd2 :
                                   pad_nuevo == c_menu    ? 8'd3 : 8'd0;
                    end
                end
                9'h1F5: ss_os <= 1'b1;
                9'h1F6: begin ss_os <= 1'b0; ctl <= 8'd0; end
                9'h1F7: if (ss_os) ctl <= cpu_d;
                default: ;
            endcase
            if (est == VECTOR) accion <= 8'd0;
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
                        else          t[7:0]  <= cpu_d;
                        w <= !w;
                    end
                    default: ;
                endcase
                else if (cpu_a[2:0] == 3'd2) w <= 1'b0;
            end
        end
    end

    // las combinaciones: en el modo OS (al lanzar), en el sondeo y en el modo SS; no vuelven a fábrica con el reset
    always @(negedge m2)
        if (!mem_off && a_m4k && wr && (os_mode || ss_os || est == SONDEO)) case (cpu_a[8:0])
            9'h1F9: c_guardar <= cpu_d;
            9'h1FA: c_cargar  <= cpu_d;
            9'h1FB: c_menu    <= cpu_d;
            default: ;
        endcase
    assign ss_vista = ss_os && ctl[0];
    assign ss_al_os = ss_os && ctl[7];

    // ------------------------------------------------------------ M4K (512 x 8, en el dominio de clk)
    // La escritura se toma en la bajada de M2 (dirección y dato) y se hace en la M4K 2-3 ciclos de clk después.
    wire we_cpu = a_m4k && wr && (os_mode || ss_os || est == SONDEO || (est == VECTOR && vhi));
    wire we_apu = (juego || os_mode) && a_apu && wr;
    reg  [8:0] wq_a;
    reg  [7:0] wq_d;
    reg        wq_t;
    initial begin wq_a = 9'd0; wq_d = 8'd0; wq_t = 1'b0; end
    always @(negedge m2) if (we_cpu || we_apu) begin
        wq_a <= we_apu ? {4'b1110, cpu_a[4:0]} : cpu_a[8:0];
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
            4'h5: reg_q = {3'd0, ss_cfg[0], armado, est, ss_os};
            4'h6: reg_q = 8'h02;
            4'h7: reg_q = 8'hA5;
            default: reg_q = map_exp[{cpu_a[2:0], 3'b000} +: 8];
        endcase
    end
    wire lee_exp2   = cpu_a[8:3] == 6'b111011;         // $43D8-$43DF: bytes 8-15 del mapper
    wire [7:0] exp2_q = map_exp[{1'b1, cpu_a[2:0], 3'b000} +: 8];
    wire lee_reg    = cpu_a[8:4] == 5'h1E;             // $43E0-$43EF
    wire lee_accion = cpu_a[8:0] == 9'h1F8;
    wire lee_m4k    = a_m4k && cpu_rw && (os_mode || ss_os || est == SONDEO || (est == VECTOR && vhi));
    wire vec_lo     = a_vec && cpu_rw && !cpu_a[0] && ((est == REPOSO && armado) || (est == VECTOR && !vhi));
    wire vec_hi     = est == VECTOR && a_vec && cpu_rw && cpu_a[0];
    assign vec_now = vec_lo || vec_hi;
    assign drive   = lee_m4k || vec_now;
    assign dout    = vec_lo ? 8'h00 : vec_hi ? SONDEO_HI : lee_accion ? accion : lee_reg ? reg_q :
                     lee_exp2 ? exp2_q : q;

endmodule
