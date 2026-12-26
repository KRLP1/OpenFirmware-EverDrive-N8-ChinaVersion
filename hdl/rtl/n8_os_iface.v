`timescale 1ns/1ps
// n8_os_iface.v — Interfaz OS <-> FPGA del N8 (implementación propia, clean room).
// Comportamiento según docs/hardware-fpga.md, "Protocolo OS <-> FPGA".
//
// - Registros: $4400 = selección de registro (cualquier modo), $4401 = dato (solo modo OS).
// - mapper_id = 0xFF con mapper_hi = 0 => modo OS (menú). Escribir otro valor en el reg 131 arranca el juego.
// - Reg 141 (propio): bits 3-0 = mapper_hi (bits 8-11 del número de mapper NES 2.0), bits 7-4 = submapper. Queda
//   pendiente y pasa a mapper_hi/submapper cuando se escribe el reg 131 (así mapper_hi no saca a la interfaz del modo
//   OS antes de tiempo). Con el reset de vuelta al OS valen 0 igual que mapper_id vale $FF. Un OS que no lo escriba
//   (el v13 de fábrica) deja mapper_hi = 0 y submapper = 0.
// - Vigilancia de M2: si M2 deja de oscilar se apagan las memorias y, pasado el umbral,
//   se vuelve al modo OS (reset de la consola => menú). Reg 136 (CART_CFG) bit 0 = 1 (opción «RESET corto reinicia el
//   juego» del OS propio): un RESET corto solo reinicia el juego (como el cartucho original) y se vuelve al menú con
//   RESET mantenido (LONG_IDLE: ~2,75 s en la Famicom, ~5,5 s en la NES) o con tres resets seguidos, separados menos de
//   RAFAGA (5 s): la ráfaga que da el kit Lava RGB al mantener Select+A, o tres toques rápidos del botón. Un reset es un
//   tramo entero: empieza cuando M2 se para RESET_MIN seguidos y acaba cuando vuelve a correr CORRE_MIN seguidos (los
//   instantes en que la CPU corre con RESET pulsado no abren otro); una parada seguida de DOBLE (1 s) cuenta dos. El kit Lava
//   con el firmware 2.3 (medido el 14-12-2026) da un reset cada ~4,6 s: en la Famicom M2 se para 2,18 s de una pieza (dos
//   resets), en la NES solo ~6 ms al pulsar y ~6 ms al soltar (dos resets, a 2,42 s). Al menú: Select+A unos 5 s.
// - En modo OS también genera el mapa de memoria que usa el menú para cargar la ROM.
// Game Genie (reg 135) no implementado: las escrituras se ignoran.
// Reg 137 (propio): paso del volumen del sonido de expansión, 0-8 (4 = calibrado); ver audio_dac.v. Vale 4 al
// configurar la FPGA, así que un OS que no lo escriba (el v13 de fábrica) deja el volumen calibrado.
// Reg 144 (propio): save states (ss_motor.v); bit 0 = gancho del NMI activo. 0 al configurar y al volver al menú.
// Modo SS (ss_os, de ss_motor.v): el mapa de la CPU es el del OS y se aceptan los regs 128-130 (ventanas), nada más.
// ss_presta (motor v7): con la fuente puesta en la CHR-ROM del juego, el RESET corto también va al menú: si el juego se reiniciara,
// seguiría con esos gráficos cambiados.
// ss_al_os (fase 2, menú dentro del juego): vuelve al modo OS como el RESET largo; el OS entra luego por su vector de RESET.

module n8_os_iface (
    input  wire        clk,         // reloj del sistema (pin 17)
    input  wire        m2,          // M2 de la CPU (pin de reloj global)
    input  wire [14:0] cpu_a,
    input  wire [7:0]  cpu_d,
    input  wire        romsel_n,    // /ROMSEL
    input  wire        cpu_rw,
    input  wire        bios_off,    // desde el CPLD: 1 = el OS corre desde PRG-RAM
    input  wire [13:0] ppu_a,
    input  wire        ppu_wr_n,
    input  wire        ppu_rd_n,
    input  wire        ss_os,       // modo SS de los save states: el OS corre en mitad del juego
    input  wire        ss_al_os,    // save states: volver al menú del OS (como el RESET largo, sin parar M2)
    input  wire        ss_presta,   // save states: la CHR-ROM del juego lleva la fuente: un RESET, aunque sea corto, al menú

    // configuración para el juego
    output reg  [7:0]  mapper_id,   // bits 7-0 del mapper
    output reg  [3:0]  mapper_hi,   // bits 11-8 del mapper (NES 2.0; reg 141)
    output reg  [3:0]  submapper,   // submapper NES 2.0 (reg 141)
    output wire        os_mode,
    output reg  [7:0]  cfg,         // bit 0 = mirroring vertical, bit 7 = CHR-RAM
    output reg  [4:0]  prg_size,    // máscara para PRG A18..A14
    output reg  [5:0]  chr_size,    // máscara para CHR A18..A13
    output reg  [3:0]  vol_paso,    // volumen del sonido de expansión: 0-8, 4 = calibrado (reg 137)
    output reg  [7:0]  ss_cfg,      // save states (reg 144): bit 0 = gancho activo

    // estado de M2 / reset
    output wire        m2_ok,       // M2 alto y estable
    output reg         mem_off,     // M2 parado: deshabilitar memorias
    output reg         map_reset,   // reset del mapper (volver al menú)

    // mapa de memoria en modo OS (mismo formato que un mapper)
    output wire [18:10] prg_a,
    output wire        prg_rom_en,
    output wire        prg_ram_en,
    output wire        prg_wr,
    output wire [18:10] chr_a,
    output wire        chr_en,
    output wire        chr_wr,
    output wire        ciram_en,
    output wire        ciram_a10
);

    localparam R_PRG_BANK = 8'd128;
    localparam R_RAM_BANK = 8'd129;
    localparam R_CHR_BANK = 8'd130;
    localparam R_MAPPER   = 8'd131;
    localparam R_PRG_SIZE = 8'd132;
    localparam R_CHR_SIZE = 8'd133;
    localparam R_CFG      = 8'd134;
    localparam R_CART_CFG = 8'd136;
    localparam R_VOLUMEN  = 8'd137;
    localparam R_MAPPER_HI = 8'd141;
    localparam R_FILA_ROJA = 8'd142;
    localparam R_SS       = 8'd144;
    localparam R_FILA_INFO = 8'd143;   // fila de tiles del fondo que se sirve desde el banco chr_bank + 1 (color 3)   // fila de tiles del fondo que se sirve desde el banco de los sprites

    localparam SHORT_IDLE = 28'd128;          // ciclos de clk sin M2: hay reset (memorias apagadas)
    parameter  [27:0] LONG_IDLE = 28'd137500000;   // reset largo (al menú): 2,75 s de M2 parado a 50 MHz, que en la NES son
                                                   // unos 5,5 s de RESET pulsado (con el botón pulsado M2 solo está parado la
                                                   // mitad del tiempo, medido el 10-12-2026). Más que un reset del kit Lava 2.3
                                                   // (2,2 s): en la Famicom M2 se para entero y uno solo ya iba al menú
    parameter  [27:0] RAFAGA    = 28'd250000000;   // 5 s: un reset que empieza antes de esto tras acabar el anterior cuenta en
                                                   // la ráfaga (el Lava 2.3 deja ~2,3 s entre resets)
    parameter  [21:0] CORRE_MIN = 22'd2500000;     // 50 ms: M2 oscilando tanto seguido = el juego corre (el reset largo vuelve
                                                   // a contar); menos es un roce del botón o del CIC con RESET pulsado
    parameter  [27:0] RESET_MIN = 28'd150;         // 3 us: un reset cuenta para la ráfaga si M2 se para al menos esto seguido (justo
                                                   // por encima de SHORT_IDLE; los rebotes del botón quedan dentro del mismo reset,
                                                   // que dura hasta que M2 corre CORRE_MIN). En la NES el kit Lava 2.3 para M2 entre
                                                   // menos de 0,16 ms y ~6 ms al pulsar y al soltar el reset (medido el 14-12-2026):
                                                   // con 20 ms no contaba ninguno, con 3 ms solo a veces
    parameter  [27:0] DOBLE     = 28'd50000000;    // 1 s: una parada seguida tan larga cuenta como dos resets (pulsar y soltar),
                                                   // igual que en la NES: en la Famicom el Lava 2.3 para M2 2,18 s de una pieza

    assign os_mode = (mapper_id == 8'hFF) && (mapper_hi == 4'd0);

    // ---------------------------------------------------------------- registros
    reg [7:0] reg_sel;
    reg [3:0] hi_pend;      // reg 141: mapper_hi y submapper pendientes hasta el reg 131
    reg [3:0] sub_pend;
    reg [7:0] prg_bank;     // ventana de 2 KB en $4800
    reg [5:0] ram_bank;     // ventana de 8 KB en $6000
    reg [6:0] chr_bank;     // bancos de 4 KB
    reg [7:0] fila_info;    // reg 143: bits 4-0 = fila de tiles (0-29), bit 7 = 1 apagado (la línea de información, issue #16)
    reg [7:0] fila_roja;    // reg 142: bits 4-0 = fila de tiles (0-29), bit 6 = 1 también la fila siguiente, bit 7 = 1 apagado
    reg       long_reset;
    reg       m2_toggle;

    reg [3:0]  m2_hist;
    reg [2:0]  tog_sync;
    reg [27:0] idle;
    reg [27:0] hueco;       // ciclos de clk desde que acabó el último reset (se queda en RAFAGA)
    reg        en_reset;    // dentro de un reset (desde RESET_MIN parado hasta CORRE_MIN corriendo)
    reg        doble;       // en este reset ya se contó la parada larga (DOBLE)
    reg [1:0]  n_res;       // resets seguidos de la ráfaga
    reg        rafaga;      // el tercero: al menú
    reg [27:0] parado;      // ciclos con M2 parado desde la última vez que corrió CORRE_MIN seguidos (el reset largo)
    reg [21:0] corre;       // ciclos con M2 oscilando seguidos (se queda en CORRE_MIN)

    // valores tras la configuración de la FPGA
    initial begin
        mapper_id  = 8'hFF;
        mapper_hi  = 4'd0;
        submapper  = 4'd0;
        hi_pend    = 4'd0;
        sub_pend   = 4'd0;
        cfg        = 8'd0;
        prg_size   = 5'd0;
        chr_size   = 6'd0;
        vol_paso   = 4'd4;
        ss_cfg     = 8'd0;
        reg_sel    = 8'd0;
        prg_bank   = 8'd0;
        ram_bank   = 6'd0;
        chr_bank   = 7'd0;
        fila_roja  = 8'hFF;
        fila_info  = 8'hFF;
        long_reset = 1'b0;
        m2_toggle  = 1'b0;
        m2_hist    = 4'd0;
        tog_sync   = 3'd0;
        idle       = 28'd0;
        hueco      = RAFAGA;
        en_reset   = 1'b0;
        doble      = 1'b0;
        n_res      = 2'd0;
        rafaga     = 1'b0;
        parado     = 28'd0;
        corre      = 22'd0;
        mem_off    = 1'b0;
        map_reset  = 1'b0;
    end

    wire reg_win = romsel_n && (cpu_a[14:9] == 6'b100010);   // $4400-$45FF
    wire wr      = !cpu_rw;

    always @(negedge m2) begin
        m2_toggle <= ~m2_toggle;

        if (reg_win && wr && cpu_a[1:0] == 2'd0)
            reg_sel <= cpu_d;

        if (map_reset || ss_al_os) begin
            mapper_id <= 8'hFF;
            mapper_hi <= 4'd0;
            submapper <= 4'd0;
            hi_pend   <= 4'd0;
            sub_pend  <= 4'd0;
            fila_roja <= 8'hFF;
            fila_info <= 8'hFF;
            ss_cfg    <= 8'd0;
        end else if (reg_win && wr && cpu_a[1:0] == 2'd1 && ss_os && !os_mode) begin
            case (reg_sel)                                   // modo SS: solo las ventanas
                R_PRG_BANK: prg_bank <= cpu_d;
                R_RAM_BANK: ram_bank <= cpu_d[5:0];
                R_CHR_BANK: chr_bank <= cpu_d[6:0];
                default: ;
            endcase
        end else if (reg_win && wr && cpu_a[1:0] == 2'd1 && os_mode) begin
            case (reg_sel)
                R_PRG_BANK: prg_bank  <= cpu_d;
                R_RAM_BANK: ram_bank  <= cpu_d[5:0];
                R_CHR_BANK: chr_bank  <= cpu_d[6:0];
                R_MAPPER:   begin
                    mapper_id <= cpu_d;
                    mapper_hi <= hi_pend;
                    submapper <= sub_pend;
                end
                R_MAPPER_HI: begin hi_pend <= cpu_d[3:0]; sub_pend <= cpu_d[7:4]; end
                R_FILA_ROJA: fila_roja <= cpu_d;
                R_FILA_INFO: fila_info <= cpu_d;
                R_PRG_SIZE: prg_size  <= cpu_d[4:0];
                R_CHR_SIZE: begin chr_size <= cpu_d[5:0]; cfg[7] <= cpu_d[7]; end
                R_CFG:      cfg[6:0]  <= cpu_d[6:0];
                R_CART_CFG: long_reset <= cpu_d[0];
                R_VOLUMEN:  vol_paso  <= (cpu_d > 8'd8) ? 4'd4 : cpu_d[3:0];   // fuera de rango = calibrado
                R_SS:       ss_cfg    <= cpu_d;
                default: ;
            endcase
        end
    end

    // ---------------------------------------------------------------- vigilancia de M2
    assign m2_ok = m2 && (m2_hist == 4'b1111);

    always @(posedge clk) begin
        m2_hist  <= {m2_hist[2:0], m2};
        tog_sync <= {tog_sync[1:0], m2_toggle};

        if (tog_sync[2] != tog_sync[1]) begin
            idle      <= 28'd0;
            mem_off   <= 1'b0;
            map_reset <= 1'b0;
            rafaga    <= 1'b0;
        end else begin
            if (idle != LONG_IDLE) idle <= idle + 28'd1;
            if (idle >= SHORT_IDLE) mem_off <= 1'b1;
            if (idle == DOBLE && en_reset && !doble) begin   // parada larga: cuenta otra vez (como el soltar en la NES)
                doble <= 1'b1;
                if (n_res == 2'd2) begin
                    rafaga <= 1'b1;
                    n_res  <= 2'd0;
                end else
                    n_res <= n_res + 2'd1;
            end
            if (idle == RESET_MIN && !en_reset) begin    // empieza un reset de verdad (no un rebote): ¿sigue a otro de hace menos de RAFAGA?
                en_reset <= 1'b1;
                doble    <= 1'b0;
                if (hueco != RAFAGA && n_res == 2'd2) begin
                    rafaga <= 1'b1;
                    n_res  <= 2'd0;
                end else
                    n_res <= (hueco != RAFAGA) ? n_res + 2'd1 : 2'd1;
            end
            map_reset <= long_reset ? ((parado == LONG_IDLE && idle >= SHORT_IDLE) || rafaga || (ss_presta && idle >= SHORT_IDLE))
                                    : (idle >= SHORT_IDLE);
        end
        // el hueco entre resets: a cero al acabar uno (M2 vuelve a correr CORRE_MIN seguidos), y cuenta fuera de los resets
        if (en_reset && idle < SHORT_IDLE && corre == CORRE_MIN) begin
            en_reset <= 1'b0;
            hueco    <= 28'd0;
        end else if (!en_reset && idle < SHORT_IDLE && hueco != RAFAGA)
            hueco <= hueco + 28'd1;
        if (os_mode) n_res <= 2'd0;                  // en el menú no se cuenta: la ráfaga es solo de resets en el juego
        // el reset largo: el tiempo con M2 parado se acumula aunque M2 vuelva un momento (con RESET mantenido, el contacto
        // o el CIC dejan correr a la CPU unos instantes); solo vuelve a cero cuando M2 oscila CORRE_MIN seguidos
        if (idle >= SHORT_IDLE) begin
            corre <= 22'd0;
            if (parado != LONG_IDLE) parado <= parado + 28'd1;
        end else if (corre != CORRE_MIN)
            corre <= corre + 22'd1;
        else
            parado <= 28'd0;
        if (os_mode) parado <= 28'd0;               // (en el menú tampoco: lo que se acumuló no pasa al juego siguiente)
    end

    // ---------------------------------------------------------------- mapa en modo OS
    wire win_4800 = romsel_n && (cpu_a[14:11] == 4'b1001);   // $4800-$4FFF
    wire win_6000 = romsel_n && (cpu_a[14:13] == 2'b11);     // $6000-$7FFF
    wire win_8000 = !romsel_n;                               // $8000-$FFFF

    assign prg_a = win_8000 ? {4'b0011, cpu_a[14:10]} :
                   win_6000 ? {ram_bank, cpu_a[12:10]} :
                              {prg_bank, cpu_a[10]};

    assign prg_rom_en = win_4800 && m2;
    assign prg_ram_en = m2 && (win_6000 || (bios_off && win_8000));
    assign prg_wr     = wr && m2;

    // Fila roja: la PPU lee la nametable (A13 = 1, no la tabla de atributos) justo antes de los patrones de cada tile,
    // así que la fila de la última lectura de NT (A9-A5) es la del tile cuyo patrón se pide a continuación. Con /RD
    // bajo y estable 3 ciclos de clk (como mapper_mmc2) se guarda; el valor caduca a los 128 ciclos (2,56 us, más que
    // los ~1,1 us entre la lectura de NT y la del plano alto) para que, con la pantalla apagada o en VBlank, una
    // escritura por PPUDATA nunca vea la sustitución. Los patrones de sprites van con A12 = 1: no cambian.
    reg [2:0] rd_s;
    reg [4:0] nt_fila;
    reg [6:0] nt_vigente;
    initial begin rd_s = 3'b111; nt_fila = 5'd0; nt_vigente = 7'd0; end
    always @(posedge clk) begin
        rd_s <= {rd_s[1:0], ppu_rd_n};
        // Solo en el flanco de bajada de /RD (como read_event del MMC5): las líneas A0-A7 que ve la FPGA llevan la
        // dirección al principio de la lectura y luego el dato (el número de tile); muestrear durante toda la lectura
        // cogía el dato como fila (probado en la NES el 09-12: letras sueltas en rojo).
        if (rd_s[2:1] == 2'b10 && ppu_a[13] && ppu_a[9:6] != 4'b1111) begin
            nt_fila    <= ppu_a[9:5];
            nt_vigente <= 7'd127;
        end else if (nt_vigente != 7'd0)
            nt_vigente <= nt_vigente - 7'd1;
    end
    wire [4:0] fila_sig = fila_roja[4:0] + 5'd1;
    wire rojo = !fila_roja[7] && (nt_vigente != 7'd0) &&
                ((nt_fila == fila_roja[4:0]) || (fila_roja[6] && nt_fila == fila_sig));

    wire info = !fila_info[7] && (nt_vigente != 7'd0) && (nt_fila == fila_info[4:0]);

    wire [6:0] chr_bank_lo = chr_bank - 7'd1;
    wire [6:0] chr_bank_hi = chr_bank + 7'd1;
    // fondo de la fila roja: el banco de la tabla $1000 (la fuente roja); de la fila de información: el siguiente (la
    // fuente en el color 3, que el OS sube con REG_CHR + 1); el resto, el de la tabla $0000. La roja manda.
    assign chr_a     = {ppu_a[12] || (rojo && !ppu_a[13]) ? chr_bank :
                        (info && !ppu_a[13])              ? chr_bank_hi : chr_bank_lo, ppu_a[11:10]};
    assign chr_en    = !ppu_a[13];
    assign chr_wr    = !ppu_wr_n && !ppu_a[13];
    assign ciram_en  = ppu_a[13];
    assign ciram_a10 = 1'b0;

endmodule
