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
// Reg 149 (propio): save states (ss_motor.v); bit 0 = gancho del NMI activo. 0 al configurar y al volver al menú; en una
// parada de los RBF de ROM grandes se conserva: el juego sigue después. En los demás RBF vale también el 144, el de antes.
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
    input  wire        ss_gan,      // save states: el NMI enganchado (desde la lectura del vector): ninguna parada
    input  wire        ss_rep,      // save states: el programa de salida (gancho, fuera del modo SS)
    output wire        parada,      // una parada pendiente: lo que escribe el OS en la APU no es del juego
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
    output wire        ciram_a10,

    // vuelta suave al OS (prueba F0 del multijuego, 112.RBF)
    input  wire        vs_on,       // 1 = el juego puede pedir la vuelta (solo el mapper de la prueba)
    output wire        vs_doe,      // la FPGA conduce el bus de datos de la CPU (lectura de ROM, o la ventana $5FF8)
    output wire [7:0]  vs_dout,

    // multijuego (112.RBF): ROMs de más de 512 KiB de PRG por trozos de 512 KiB
    input  wire        mj_rbf,      // 1 = este RBF lleva el multijuego (la ventana $5FF8-$5FFF en el modo OS)
    input  wire        mj_on,       // 1 = el mapper del juego es uno de los del multijuego
    input  wire [5:0]  mj_hi,       // trozo de 512 KiB al que va la lectura de $8000-$FFFF (lo calcula el mapper)
    input  wire        mj_ext,      // 111.RBF: el juego puede pedir un trozo desde la RAM ($5FF1-$5FF3)
    input  wire [5:0]  mj_hi8000,   // 111.RBF: trozo de $8000 con los registros del momento (el de la petición)
    input  wire        mj_6c,       // 111.RBF: la vuelta por JMP ($6C6C) (vale aunque la falta caiga en el relleno del RTS)

    // caché de bancos (117.RBF, MMC5 de hasta 1 MiB + 1 MiB; mapper_mmc5.v con CACHE = 2, docs/cache-bancos.md)
    input  wire        mj_cache,    // 1 = el RBF de la caché: la parada la da c_miss
    input  wire        c_ram,       // 113.RBF: la falta que deja una escritura hecha desde la RAM vuelve a la RAM
    input  wire        c_ram5,      // 115.RBF: también cuentan como escritura de banco las de $5000-$5FFF
    input  wire        c_gan,       // 115.RBF (1.3.0.66): el gancho de $5FF4 y c_info (ver más abajo)
    input  wire        c_vj,        // 118.RBF (1.3.0.67): los vectores por $5FF8 y los registros del OneBus (ver más abajo)
    output reg         c_lado,      // 118: la tabla que escribe el OS (reg 148): 0 PRG, 1 CHR
    input  wire [7:0]  c_info,      // 115 y 118: lo que lee el OS en $5FFC en una parada
    input  wire        c_op,        // 117.RBF: la parada, solo al empezar una instrucción (ver más abajo)
    input  wire        c_miss_a,    // 113.RBF: la ventana de esta dirección tiene su página fuera
    input  wire        c_miss,      // un registro de banco en uso apunta a una página que no está en la SRAM
    input  wire [7:0]  c_req,       // esa página (bit 7 = CHR)
    input  wire [7:0]  c_ref,       // bits de uso del byte cpu_a[3:0] (ventana $5FE0-$5FEB del modo OS)
    output reg  [7:0]  c_wa,        // escritura de la tabla: regs 145 (índice) y 146 (dato; el índice avanza)
    output reg  [7:0]  c_wd,
    output reg         c_wtog,
    output reg         c_clrtog     // reg 147: borrar los bits de uso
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
    localparam R_C_IDX     = 8'd145;   // caché (117.RBF): índice de la tabla
    localparam R_C_VAL     = 8'd146;   // caché: dato de la tabla (bit 7 = cargada, bits 5-0 = hueco); el índice avanza
    localparam R_C_LADO    = 8'd148;   // 118: la tabla de la caché que se escribe (bit 0: 0 PRG, 1 CHR)
    localparam R_C_REF     = 8'd147;   // caché: borrar los bits de uso
    localparam R_MJ_TROZO  = 8'd144;   // multijuego (112.RBF): trozo de 512 KiB cargado en la SRAM PRG; borra lo pendiente
    localparam R_SS_VIEJO  = 8'd144;   // save states en los RBF sin paradas: el mismo que R_SS
    localparam R_SS        = 8'd149;   // save states: bit 0 = gancho activo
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

    // ---------------------------------------------------------------- vuelta suave (112.RBF)
    // El juego escribe en $5FF0 y vuelve al OS sin pulsar RESET (lo mismo que hace map_reset, sin parar M2):
    //   $5A: vuelta inmediata al acabar la escritura. El código que escribe tiene que estar en la RAM de la CPU y
    //        hacer él mismo JMP ($FFFC): el vector ya sale de la PRG-RAM del OS.
    //   $A5: vuelta con salto. La escritura puede estar en la ROM del juego: las tres lecturas siguientes de
    //        $8000-$FFFF (el opcode y los dos bytes que la CPU busca después) las contesta la FPGA con
    //        JMP ($FFFC) = $6C $FC $FF, y al acabar la tercera se vuelve al modo OS. La CPU lee el vector de la
    //        PRG-RAM del OS y entra por `reset` con en_juego = 1 (arranque VUELTA).
    // Con NMI o IRQ justo después de la escritura la secuencia no es esa: la ROM de prueba las tiene apagadas.
    //
    // Multijuego (112.RBF). El OS carga un trozo de 512 KiB de la PRG (reg 144 = su número) y el mapper dice en mj_hi a
    // qué trozo va cada lectura de $8000-$FFFF. Si va a otro (mj_falta), esa lectura ya es el $6C del JMP ($FFFC):
    // la FPGA guarda su dirección (por donde seguía el juego), el trozo pedido y la última escritura en $8000-$FFFF
    // (la que eligió el banco), y vuelve al OS con lo pendiente marcado. El OS lo lee en $5FF8-$5FFF (modo OS):
    //   $5FF8 = $4D ('M') si hay un trozo pendiente; si no, $00
    //   $5FF9 = trozo pedido          $5FFA/$5FFB = dirección de la última escritura (bit 15 = 1)
    //   $5FFC = su dato               $5FFD/$5FFE = dirección por la que seguía el juego (bit 15 = 1)
    //   $5FFF = trozo cargado (reg 144)
    // Carga el trozo, escribe el reg 144 (borra lo pendiente), pasa al juego, repite la escritura y salta a esa dirección.
    // Con RESET (map_reset) no queda nada pendiente: el OS vuelve a su menú.
    //
    // 111.RBF (COOLBOY, mj_ext): trozos de 6 bits y la petición desde la RAM. Un lanzador que copia datos de la ROM
    // desde la RAM (las lecturas de datos no pueden volver al OS) pide antes el trozo de $8000: escribe en $5FF2/$5FF3
    // la dirección por la que seguir (en la RAM) y luego cualquier valor en $5FF1. La FPGA pasa al modo OS en esa misma
    // escritura (el lanzador sigue con JMP ($FFFC), que ya lee el vector del OS) con el trozo de $8000 pedido. En la
    // ventana, $5FF9 bit 7 = 1 (petición desde la RAM) y $5FFD/$5FFE = esa dirección tal cual (bit 15 = 0).
    reg [1:0] vs_st;
    reg [5:0] mj_trozo;
    reg [7:0] mj_pedido;
    reg [7:0] c_idx;
    reg [7:0] ppu_ctrl_j;      // 117: el último PPUCTRL que escribió el juego (el OS lo devuelve: NMI encendida)
    reg [7:0] ppu_mask_j;      // 117: el último PPUMASK que escribió el juego (el OS lo devuelve: la pantalla encendida)
    reg       mj_pend, mj_vuelta, mj_pet;
    // 113 (c_ram): un lanzador que corre en la RAM elige el banco y lee datos de la ROM; si su página falta, la parada no
    // puede caer en esas lecturas (son datos, no opcodes). Si a la escritura de banco que deja la falta le sigue una
    // lectura de la RAM (el opcode siguiente está en la RAM), la FPGA apunta esa dirección (c_rpc) y la página (c_rpag)
    // y no para todavía (c_rm). Para en la primera lectura de la ROM que sigue a una escritura que no es de la pila (es
    // un opcode: la escritura es el último ciclo de su instrucción) o en una lectura de una ventana sin su página (su
    // dato sería basura de todos modos), con $5FFD/$5FFE = c_rpc tal cual (bit 15 = 0): el OS carga la página y vuelve
    // a la RAM, que repite lo que hizo con la página ya buena. Esa parada puede caer en un dato y no en un opcode: con
    // c_esp, el $FC y el $FF solo van si las lecturas siguientes son las del JMP ($FFFC) (dirección + 1, + 2); si no, se
    // anula (c_abort) y la CPU sigue (con basura, que ya lo era).
    reg       c_ult_rw, c_ult_w, c_rm, c_esp;
    reg [14:0] c_rpc, c_ea;
    reg       g_on, c_suc, c_vd;       // 115 (c_gan): ver más abajo
    reg [7:0] mj_info;
    reg       j_v;                     // 118 (c_vj)
    reg [1:0] c_vb;
    reg [7:0] c_rpag;
    reg [14:0] mj_wa, mj_pc;
    reg [7:0] mj_wd;
    initial begin
        c_idx = 8'd0; c_wa = 8'd0; c_wd = 8'd0; c_wtog = 1'b0; c_clrtog = 1'b0; ppu_ctrl_j = 8'd0; ppu_mask_j = 8'd0;
        vs_st = 2'd0; mj_trozo = 6'd0; mj_pedido = 8'd0; mj_pend = 1'b0; mj_vuelta = 1'b0; mj_pet = 1'b0;
        mj_wa = 15'd0; mj_pc = 15'd0; mj_wd = 8'd0;
        c_ult_rw = 1'b0; c_ult_w = 1'b0; c_rm = 1'b0; c_rpc = 15'd0; c_rpag = 8'd0; c_esp = 1'b0; c_ea = 15'd0;
        g_on = 1'b0; mj_info = 8'd0; c_suc = 1'b0; c_vd = 1'b0; j_v = 1'b0; c_vb = 2'd0; c_lado = 1'b0;
    end
    // Save states en los RBF con paradas. En el gancho y en el modo SS no hay ninguna (mj_j): lo que lee la CPU es de la M4K o
    // del OS. Al cargar un estado, los registros del mapper quedan repuestos pero sus páginas pueden no estar en la SRAM: el
    // jmp ($FFFA) del programa de salida leería el vector de otra página. Si falta algo, la FPGA da ahí $8000 (`reset` del OS)
    // y pasa al modo OS con lo que falta pendiente (x_on) y la vuelta a $5FF8, donde sirve JMP ($FFFA): el NMI del juego
    // empieza con todo cargado. El OS ve en $5FF4-$5FF6 lo que sigue faltando (en vivo) y carga todo en una parada.
    wire mj_j = mj_on && !ss_gan;
    reg  x_on, x_st;
    initial begin x_on = 1'b0; x_st = 1'b0; end
    wire x_vec   = mj_on && !os_mode && !ss_os && !romsel_n && cpu_rw && (cpu_a[14:1] == 14'h3FFD) && (ss_rep || x_on);
    wire x_falta = mj_cache ? c_miss : (mj_hi != mj_trozo);
    wire x_doe   = x_vec && (cpu_a[0] ? x_st : x_falta);
    wire x_ret   = x_vec && cpu_a[0] && x_st;
    assign parada = mj_pend;
    wire vs_win  = vs_on && !os_mode && romsel_n && wr && (cpu_a == 15'h5FF0);
    wire vs_lee  = (vs_st != 2'd0) && !romsel_n && cpu_rw && (!c_esp || cpu_a == c_ea + 15'd1);
    // 117: la parada va en la primera lectura de la ROM tras la escritura del registro de banco (la del opcode que sigue),
    // salvo las de los vectores ($FFFA-$FFFF: la NMI o la IRQ que entra antes; la parada llega al opcode del manejador)
    wire vector  = (cpu_a[14:3] == 12'hFFF) && (cpu_a[2:1] != 2'b00);
    wire c_abort;
    // 111.RBF (mj_6c, desde la 1.3.0.57): la vuelta no es $6C/$FC/$FF en tres lecturas seguidas (si la primera es el
    // relleno de un RTS, la CPU no ejecuta ese $6C y todo va a destiempo: registro MJLOG.TXT de la consola, PruebaCB3).
    // La FPGA da $6C en la lectura del ROM del trozo que falta y en cada lectura siguiente de la dirección + 1 (hasta
    // cuatro): sea la primera un opcode (JMP ($6C6C): opcode y dos operandos, tres $6C) o el relleno del RTS (cuatro),
    // la CPU acaba leyendo el puntero en $6C6C/$6C6D, donde la FPGA da $8000 (el arranque del OS, `reset`) y pasa al
    // modo OS en la lectura de $6C6D. La vuelta: la primera dirección, + 1 si fueron cuatro (la del relleno no cuenta).
    // Cualquier otra lectura o escritura en medio anula la parada (era una lectura de datos: la CPU sigue con $6C).
    reg        j_on, j_pt;
    reg [2:0]  j_n;
    reg [15:0] j_ult, j_a0;
    reg [5:0]  j_ped;
    reg [7:0]  j_inf, j_req;                                // 115: c_info y c_req al parar
    initial begin j_on = 1'b0; j_pt = 1'b0; j_n = 3'd0; j_ult = 16'd0; j_a0 = 16'd0; j_ped = 6'd0; j_inf = 8'd0; j_req = 8'd0; end
    wire [15:0] a16 = {!romsel_n, cpu_a};
    wire j_c   = mj_6c || c_gan;
    wire j_fk  = c_rm ? ((c_ult_w && c_miss) || c_miss_a || c_vd) : c_miss;
    wire j_ini = j_c && mj_j && !os_mode && !romsel_n && cpu_rw && !j_on && !x_vec && (c_gan ? (j_fk && !vector) : (mj_hi != mj_trozo));
    wire j_sig = j_c && j_on && !j_pt && cpu_rw && (a16 == j_ult + 16'd1) && (j_n != 3'd4);
    wire j_plo = j_c && j_on && !j_pt && cpu_rw && romsel_n && (cpu_a == 15'h6C6C) && (j_n == 3'd3 || j_n == 3'd4);
    wire j_phi = j_c && j_on && j_pt && cpu_rw && romsel_n && (cpu_a == 15'h6C6D);
    wire j_doe = j_ini || j_sig || j_plo || j_phi;
    wire [7:0] j_dout = j_plo ? 8'h00 : j_phi ? 8'h80 : 8'h6C;
    // 117.RBF (c_op, desde la 1.3.0.63): con la ExRAM en modo 1 la falta la da un tile del fondo, en cualquier ciclo de la
    // CPU, y un $6C en un operando o en un dato la pierde (Mega Man 7 se quedaba parado con la fuente del OS de fondo).
    // La parada solo empieza en una lectura que es un opcode seguro (de la ROM o de la WRAM, $6000-$FFFF, o de la ExRAM,
    // $5C00-$5FFF: Super Mario All-Stars cambia los bancos desde $5C00 al pasar de un juego a otro):
    //   - la que sigue a una escritura que no es de la pila (la escritura es el último ciclo de su instrucción; ni la de
    //     $2004, que puede ser del DMA de los sprites);
    //   - la que sigue a leer un vector ($FFFA/B, $FFFC/D, $FFFE/F): el primer opcode del manejador;
    //   - el destino de un salto desde la RAM (r_ope, más abajo);
    //   - la primera tras volver del OS (el JMP del trozo de la pila, en la RAM);
    //   - la repetición de una de esas (el relleno de una interrupción o la CPU parada por un DMA).
    // Es la vuelta por JMP ($6C6C) del 111, con las lecturas repetidas por el DMA del DMC a su valor: k_n = 1 opcode dado,
    // 2 y 3 los operandos, 4 y 5 el puntero ($00, $80: `reset` del OS). Con k_n = 1 una escritura es la pila de una
    // interrupción (o el DMA de los sprites): el opcode no se ejecutó y la parada espera al siguiente opcode seguro.
    // c_miss es del reloj clk: se mira una vez por ciclo, 40 ns después de subir M2 (c_dec, c_rq), y ya no cambia en él.
    reg        k_op, k_rep, k_vta, k_vec, c_dec;
    reg [2:0]  k_n;
    reg [15:0] k_opa, k_ult, k_a0;
    reg [7:0]  c_rq, k_ped;
    initial begin
        k_op = 1'b0; k_rep = 1'b0; k_vta = 1'b0; k_vec = 1'b0; c_dec = 1'b0; k_n = 3'd0;
        k_opa = 16'd0; k_ult = 16'd0; k_a0 = 16'd0; c_rq = 8'd0; k_ped = 8'd0;
    end
    // 117.RBF, desde la 1.3.0.74: y el destino de un JMP, JSR o RTS que se ejecuta en la RAM ($0000-$07FF). Super Mario Bros.
    // Crossover cambia de banco (STA $5115) desde una rutina en la página de la pila y entra en el banco nuevo con JSR, o
    // vuelve con RTS: ninguna lectura de la ROM seguía a una escritura, la parada llegaba tarde y el juego ejecutaba lo que
    // hubiera en el hueco. La FPGA ve los datos de la RAM en el bus: r_h1/r_h2 son los dos últimos bytes leídos de la RAM
    // (r_ad: seguidos); las lecturas repetidas de un DMA del DMC y la suya ($C000-$FFFF tras una repetida) no cuentan.
    // En la NES el transceptor no deja ver esos datos (como los del mando): JSR, RTS y RTI se reconocen solo por las
    // direcciones y el sentido, igual en las dos consolas (registro de la NES del 29-12-2026, Crossover con Mario):
    //   JSR en P: P, P+1, lectura de la pila en S, escrituras en S y S-1, P+2; la lectura siguiente es el opcode.
    //   RTS: P, P+1, lecturas en S, S+1, S+2, relleno en X; el opcode, en X+1.   RTI: igual y S+3; la siguiente es el opcode.
    // El JSR no necesita saber el puntero de la pila: ninguna otra instrucción lee en S y escribe en S y en S-1. En el RTS, S tiene
    // que ser el puntero (r_sp): sin eso, un salto dentro del código de la página de la pila parecería un RTS. A r_sp lo fijan dos
    // escrituras en ciclos seguidos hacia abajo (JSR, NMI, IRQ), lo bajan las que caen en él (PHA, PHP) y lo suben las lecturas
    // seguidas desde él. Una escritura en otra dirección de la página es de una variable y no cuenta: Crossover hace STA $0145
    // justo antes del JSR (la 1.3.0.113 la tomaba por la pila y perdía el salto). Tras un TXS no se sabe hasta el siguiente JSR.
    // El JMP ($4C, bajo, alto) no se distingue así de una lectura absoluta de datos: sigue por los datos (solo Famicom).
    reg  [12:0] r_h1a, r_pa;
    reg  [7:0]  r_h1, r_h2;
    reg  [15:0] r_ua, r_dst;
    reg         r_ad, r_h1v, r_go, r_rts, r_rep, r_vio, r_cual, r_pl, r_ps, r_wv;
    reg  [7:0]  r_sp, r_wp;
    reg  [1:0]  r_st;
    initial begin
        r_h1a = 13'd0; r_pa = 13'd0; r_h1 = 8'd0; r_h2 = 8'd0; r_ua = 16'd0; r_dst = 16'd0;
        r_ad = 1'b0; r_h1v = 1'b0; r_go = 1'b0; r_rts = 1'b0; r_rep = 1'b0; r_st = 2'd0;
        r_cual = 1'b0; r_sp = 8'd0; r_vio = 1'b0; r_pl = 1'b0; r_ps = 1'b0; r_wv = 1'b0; r_wp = 8'd0;
    end
    wire r_ram = romsel_n && cpu_rw && (cpu_a[14:13] == 2'b00);
    wire r_pil = romsel_n && (cpu_a[14:8] == 7'h01);
    wire r_sig = r_h1v && (cpu_a[12:0] == r_h1a + 13'd1);            // con r_ram: la que sigue a la última
    wire r_dma = (cpu_rw && a16 == r_ua) || (r_rep && cpu_rw && a16[15:14] == 2'b11);   // repetida, o la del DMC
    wire r_psp = r_pil && (cpu_a[7:0] == r_sp);                       // la pila, en el puntero
    wire r_baj = r_pil && r_wv && (cpu_a[7:0] == r_wp);               // escritura justo debajo de la del ciclo anterior
    wire r_ope = r_go && (r_cual ? !r_dma : a16 == r_dst);
    wire k_zona = !romsel_n || (cpu_a[14:13] == 2'b11) || (cpu_a[14:10] == 5'b10111);
    wire k_seg  = c_op && mj_j && !os_mode && cpu_rw && k_zona && !(!romsel_n && vector) &&
                  (k_op || (k_rep && a16 == k_opa) || k_vta || r_ope);
    wire k_ini  = k_seg && c_dec && (k_n == 3'd0);
    wire k_mis  = c_op && cpu_rw && (k_n >= 3'd1) && (k_n <= 3'd3) && (a16 == k_ult);
    wire k_sig  = c_op && cpu_rw && (k_n == 3'd1 || k_n == 3'd2) && (a16 == k_ult + 16'd1);
    wire k_plo  = c_op && cpu_rw && (k_n == 3'd3 || k_n == 3'd4) && (a16 == 16'h6C6C);
    wire k_phi  = c_op && cpu_rw && (k_n == 3'd4) && (a16 == 16'h6C6D);
    wire k_phr  = c_op && cpu_rw && (k_n == 3'd5) && (a16 == 16'h6C6D);
    wire k_doe  = k_ini || k_mis || k_sig || k_plo || k_phi || k_phr;
    wire [7:0] k_dout = k_plo ? 8'h00 : (k_phi || k_phr) ? 8'h80 : 8'h6C;
    // 115.RBF (c_gan, desde la 1.3.0.66): el gancho de los lanzadores. El lanzador de un multijuego FK23C que copia los
    // gráficos con un bucle en la RAM no ejecuta ningún opcode de la ROM entre elegir el banco y leer: no había dónde parar
    // y copiaba basura. El OS cambia en su espera del VBlank (LDA $2002 / BPL) por JSR $5FF4: si no falta nada, la FPGA
    // sirve ahí LDA $2002 / RTS ($AD $02 $20 $60); si falta la página de alguna ventana, JMP ($FFFC) y la vuelta es a
    // $5FF4, que tras la carga ya sirve lo otro. c_dec: c_miss mirado una vez por ciclo.
    //
    // Y la parada del 115 es la del 111 ($6C hasta cuatro veces, el puntero $6C6C y `reset` en $8000: j_*): un lanzador que
    // vuelve con RTS de la RAM a la ROM hace antes una lectura de relleno, y con $6C $FC $FF todo iba a destiempo. La
    // vuelta es a la dirección de la ROM en la que paró. Solo es a la RAM (c_rpc, desde la primera falta) si el lanzador ha
    // leído ya algo de una ventana sin su página (c_suc). Un JMP ($FFFC) desde la RAM lee el vector: si su página falta, la
    // FPGA da $8000 y para en ese opcode (c_vd), con la vuelta a c_rpc. Con c_rm la parada pide lo que falta en ese momento,
    // no lo primero que faltó (los bancos de en medio no se usan), y si ya no falta nada, y no hay c_suc, se olvida.
    wire c_vec = c_gan && mj_j && !os_mode && !romsel_n && cpu_rw && vector && (c_rm || c_vj) && c_miss_a && !j_on && !x_vec;
    // 118.RBF (c_vj, 1.3.0.67): un vector ($FFFA-$FFFF) cuya página falta se lee como $8000 y la parada, en ese opcode,
    // vuelve a $5FF8, donde la FPGA sirve JMP (vector): la CPU sigue como si lo leyera entonces, con sus registros y su
    // pila (repetir el lanzador desde la primera falta, como hacía el 115 hasta la 1.3.0.68, no vale: el del OneBus es un bucle
    // con X y el del «6-in-1 Rockman» borra la RAM, con sus propios datos, antes de saltar).
    wire v_lee = (c_vj || x_on) && mj_j && !os_mode && romsel_n && cpu_rw && (cpu_a[14:2] == 13'h17FE);   // $5FF8-$5FFB
    wire [7:0] v_dout = (cpu_a[1:0] == 2'd0) ? 8'h6C : (cpu_a[1:0] == 2'd1) ? {5'b11111, c_vb, 1'b0} : 8'hFF;
    wire g_lee = c_gan && mj_j && !os_mode && romsel_n && cpu_rw && (cpu_a[14:2] == 13'h17FD);   // $5FF4-$5FF7
    wire g_ini = g_lee && (cpu_a[1:0] == 2'd0) && c_dec;
    wire g_fin = g_lee && (cpu_a[1:0] == 2'd2) && g_on;
    wire [7:0] g_dout = (cpu_a[1:0] == 2'd0) ? (c_dec ? 8'h6C : 8'hAD) : (cpu_a[1:0] == 2'd1) ? (g_on ? 8'hFC : 8'h02) :
                        (cpu_a[1:0] == 2'd2) ? (g_on ? 8'hFF : 8'h20) : 8'h60;
    wire mj_falta = !x_vec && !mj_6c && !c_gan && !c_op && mj_j && !os_mode && !romsel_n && cpu_rw && (vs_st == 2'd0 || c_abort) &&
                    (mj_cache ? (c_rm ? (c_ult_w || c_miss_a) : (c_miss && !vector)) : (mj_hi != mj_trozo));
    assign c_abort = c_esp && vs_st[1] && !vs_lee;   // (la lectura que anula puede ser ya otra parada)
    wire c_rm_ini = c_ram && mj_j && !os_mode && !c_rm && c_ult_rw && c_miss && romsel_n && cpu_rw &&
                    (cpu_a[14:13] == 2'b00);
    wire mj_pide = mj_ext && mj_j && !os_mode && romsel_n && wr && (cpu_a == 15'h5FF1);
    wire mj_dir  = mj_ext && mj_j && !os_mode && romsel_n && wr && (cpu_a[14:1] == 14'h2FF9);   // $5FF2/$5FF3
    wire vs_ret  = (vs_win && cpu_d == 8'h5A) || (vs_lee && vs_st == 2'd3) || mj_pide || j_phi || k_phi || g_fin || x_ret;
    wire mj_ven  = mj_rbf && os_mode && romsel_n && cpu_rw && (cpu_a[14:3] == 12'hBFF);   // $5FF8-$5FFF
    wire ss_ven  = mj_rbf && os_mode && romsel_n && cpu_rw && (cpu_a[14:3] == 12'hBFE);   // $5FF0-$5FF7
    reg [7:0] ss_dato;
    always @(*) case (cpu_a[2:0])
        3'd0: ss_dato = ppu_ctrl_j;             // PPUCTRL y PPUMASK del juego (en todos los RBF con paradas)
        3'd1: ss_dato = ppu_mask_j;
        3'd4: ss_dato = {c_miss, 7'd0};         // lo que falta ahora mismo
        3'd5: ss_dato = c_req;
        3'd6: ss_dato = c_info;
        3'd7: ss_dato = {x_on, 6'd0, ss_cfg[0]}; // bit 7: la parada es de la salida de un save state
        default: ss_dato = 8'd0;
    endcase
    wire c_ven   = mj_cache && os_mode && romsel_n && cpu_rw && (cpu_a[14:4] == 11'h5FE);  // $5FE0-$5FEF: bits de uso
    reg [7:0] mj_dato;
    always @(*) begin
        case (cpu_a[2:0])
            3'd0: mj_dato = mj_pend ? 8'h4D : 8'h00;
            3'd1: mj_dato = mj_cache ? mj_pedido : {mj_pet, 1'b0, mj_pedido[5:0]};
            3'd2: mj_dato = mj_cache ? ppu_ctrl_j : mj_wa[7:0];
            3'd3: mj_dato = mj_cache ? ppu_mask_j : {1'b1, mj_wa[14:8]};
            3'd4: mj_dato = c_gan ? mj_info : mj_wd;
            3'd5: mj_dato = mj_pc[7:0];
            3'd6: mj_dato = {!mj_pet, mj_pc[14:8]};
            default: mj_dato = {2'd0, mj_trozo};
        endcase
    end
    assign vs_doe  = vs_lee || mj_falta || mj_ven || c_ven || j_doe || k_doe || g_lee || c_vec || v_lee || ss_ven || x_doe;
    assign vs_dout = x_doe ? (cpu_a[0] ? 8'h80 : 8'h00) : ss_ven ? ss_dato : mj_ven ? mj_dato : c_ven ? c_ref : j_doe ? j_dout : k_doe ? k_dout : g_lee ? g_dout : c_vec ? (cpu_a[0] ? 8'h80 : 8'h00) : v_lee ? v_dout :
                     (mj_falta || vs_st == 2'd1) ? 8'h6C : (vs_st == 2'd2) ? 8'hFC : 8'hFF;

    always @(negedge m2) begin
        m2_toggle <= ~m2_toggle;
        if (map_reset || os_mode)
            j_on <= 1'b0;
        else if (j_ini) begin
            j_on <= 1'b1; j_pt <= 1'b0; j_n <= 3'd1; j_ult <= a16; j_a0 <= a16; j_ped <= mj_hi; j_inf <= c_info; j_req <= c_req; j_v <= c_vj && c_vd;
        end else if (j_sig) begin
            j_n <= j_n + 3'd1; j_ult <= a16;
        end else if (j_plo)
            j_pt <= 1'b1;
        else if (j_phi)
            j_on <= 1'b0;                                   // (y vs_ret: modo OS)
        else if (j_on)
            j_on <= 1'b0;                                   // otra cosa: era una lectura de datos

        // 117: ¿la lectura siguiente es un opcode seguro?
        k_vec <= cpu_rw && !romsel_n && vector && !cpu_a[0];
        k_op  <= !os_mode && ((wr && !(romsel_n && cpu_a[14:8] == 7'h01) &&
                                     !(romsel_n && cpu_a[14:13] == 2'b01 && cpu_a[2:0] == 3'd4)) ||
                              (k_vec && cpu_rw && !romsel_n && vector && cpu_a[0]));
        k_vta <= os_mode || (k_vta && !(cpu_rw && k_zona));
        k_rep <= k_seg;
        // ¿el destino de un salto desde la RAM?
        if (!c_op || os_mode) begin
            r_st <= 2'd0; r_go <= 1'b0; r_ad <= 1'b0; r_h1v <= 1'b0; r_rep <= 1'b0; r_vio <= 1'b0; r_pl <= 1'b0; r_wv <= 1'b0;
        end else if (!cpu_rw) begin
            r_rep <= 1'b0; r_go <= 1'b0; r_ua <= 16'h4000;                 // (una escritura: nada que repetir)
            r_st  <= (r_st == 2'd1 && r_pil && a16 == r_ua) ? 2'd2 : (r_st == 2'd2 && !r_rts && r_baj) ? 2'd3 : 2'd0;
            r_rts <= 1'b0; r_vio <= 1'b0; r_pl <= 1'b0;
            r_wv <= r_pil; r_wp <= cpu_a[7:0] - 8'd1;
            if (r_psp || r_baj) r_sp <= cpu_a[7:0] - 8'd1;
        end else if (r_dma) begin                                          // repetidas, la del DMC y una repetida más
            r_wv  <= 1'b0;
            r_vio <= (a16 != r_ua);
            r_rep <= (a16 == r_ua) && !r_vio;
        end else begin
            r_vio <= 1'b0; r_wv <= 1'b0;
            r_pl  <= r_psp || (r_pl && r_pil && r_sig);
            if (r_pl && r_pil && r_sig) r_sp <= cpu_a[7:0];
            r_rep <= 1'b0; r_go <= 1'b0; r_ua <= a16;
            if (r_ram) begin
                r_h1a <= cpu_a[12:0]; r_h1 <= cpu_d; r_h2 <= r_h1; r_ad <= r_sig; r_h1v <= 1'b1;
            end else begin
                r_h1v <= 1'b0; r_ad <= 1'b0;
            end
            r_st <= 2'd0;
            r_cual <= 1'b0;
            if (r_st == 2'd3 && !r_rts) begin
                r_go <= r_ram && cpu_a[12:0] == r_pa; r_cual <= 1'b1;     // JSR
            end else if (r_st == 2'd1 && r_ps && r_ram && r_sig) begin
                r_rts <= 1'b1; r_st <= 2'd2;
            end else if (r_st == 2'd2 && r_rts && r_ram && r_sig)
                r_st <= 2'd3;
            else if (r_st == 2'd3) begin
                r_go <= 1'b1; r_dst <= a16 + 16'd1;                       // RTS (tras el relleno)
                r_cual <= r_ram && r_sig;                                 // RTI
            end else if (r_ram && r_sig && r_ad && r_h2 == 8'h4C) begin
                r_go <= 1'b1; r_dst <= {cpu_d, r_h1};                     // JMP
            end else if (r_ram && r_pil && r_ad) begin
                r_st <= 2'd1; r_ps <= r_psp; r_rts <= 1'b0; r_pa <= r_h1a + 13'd1;
            end
        end
        if (k_seg) k_opa <= a16;
        if (map_reset)
            k_n <= 3'd0;
        else if (k_ini) begin
            k_n <= 3'd1; k_ult <= a16; k_a0 <= a16; k_ped <= c_rq;
        end else if (k_sig) begin
            k_n <= k_n + 3'd1; k_ult <= a16;
        end else if (k_plo)
            k_n <= 3'd4;
        else if (k_phi)
            k_n <= 3'd5;                                    // (y vs_ret: modo OS)
        else if ((k_n == 3'd1 && wr) || (k_n == 3'd5 && a16 == 16'h8000))
            k_n <= 3'd0;

        if (reg_win && wr && cpu_a[1:0] == 2'd0)
            reg_sel <= cpu_d;

        if (map_reset || vs_ret)
            vs_st <= 2'd0;
        else if (vs_win && cpu_d == 8'hA5)
            vs_st <= 2'd1;
        else if (mj_falta)
            vs_st <= 2'd2;                                  // el $6C ya se ha servido en esta lectura
        else if (vs_lee)
            vs_st <= vs_st + 2'd1;
        else if (c_abort)
            vs_st <= 2'd0;                                  // 113: era un dato, no el JMP ($FFFC)
        if (map_reset || vs_ret)
            c_esp <= 1'b0;
        else if (mj_falta) begin
            c_esp <= c_rm;
            c_ea  <= cpu_a;
        end else if (c_abort)
            c_esp <= 1'b0;
        else if (vs_lee)
            c_ea  <= cpu_a;

        if (mj_rbf && !os_mode && !c_rm && romsel_n && wr && cpu_a[14:13] == 2'b01 && cpu_a[2:0] == 3'd0)
            ppu_ctrl_j <= cpu_d;                            // 117: PPUCTRL del juego (el 113: el de la RAM, si c_rm)
        if (mj_rbf && !os_mode && !c_rm && romsel_n && wr && cpu_a[14:13] == 2'b01 && cpu_a[2:0] == 3'd1)
            ppu_mask_j <= cpu_d;                            // 117: PPUMASK del juego
        c_ult_rw <= mj_j && !os_mode && wr &&              // 113: este ciclo, escritura de banco
                    (!romsel_n || (c_ram5 && cpu_a[14:12] == 3'b101) ||
                     (c_vj && !c_ram5 && (cpu_a[14:4] == 11'h410 || cpu_a[14:4] == 11'h201)));   // 115: y los registros $5xxx del FK23C
        c_ult_w  <= wr && !(romsel_n && cpu_a[14:8] == 7'h01);   // escritura que no es de la pila
        g_on <= g_ini || (g_on && g_lee && cpu_a[1:0] == 2'd1);
        c_vd <= c_vec;
        if (c_vec) c_vb <= cpu_a[2:1];
        if (x_vec) begin
            c_vb <= 2'b01;                                  // $FFFA
            if (!cpu_a[0]) x_st <= x_falta;
            else           x_on <= x_st;                    // (leído el vector bueno, se acabó)
        end
        if (map_reset || ss_al_os) x_on <= 1'b0;
        if (map_reset || os_mode || !c_gan)
            c_suc <= 1'b0;
        else if ((c_vec && !c_vj) || (c_rm && j_on && !(j_sig || j_plo || j_phi)))
            c_suc <= 1'b1;                                  // la lectura con $6C (o el vector) era un dato
        if (map_reset || os_mode || ss_os || (c_gan && c_rm && !c_miss && !c_suc))
            c_rm <= 1'b0;
        else if (c_rm_ini) begin
            c_rm   <= 1'b1;
            c_rpc  <= cpu_a;
            c_rpag <= c_req;
        end
        if (reg_win && wr && cpu_a[1:0] == 2'd1 && os_mode) begin
            if (reg_sel == R_C_IDX) c_idx <= cpu_d;
            if (reg_sel == R_C_VAL) begin c_wa <= c_idx; c_wd <= cpu_d; c_wtog <= ~c_wtog; c_idx <= c_idx + 8'd1; end
            if (reg_sel == R_C_REF) c_clrtog <= ~c_clrtog;
            if (reg_sel == R_C_LADO) c_lado <= cpu_d[0];
        end
        if (mj_on && !os_mode && !ss_os && !romsel_n && wr) begin     // la última escritura en $8000-$FFFF del juego
            mj_wa <= cpu_a;
            mj_wd <= cpu_d;
        end
        if (mj_dir) begin                                   // 111: dirección de vuelta de la petición desde la RAM
            if (cpu_a[0]) mj_pc[14:8] <= cpu_d[6:0];
            else          mj_pc[7:0]  <= cpu_d;
        end
        if (map_reset) begin
            mj_pend   <= 1'b0;
            mj_vuelta <= 1'b0;
            mj_pet    <= 1'b0;
        end else if (mj_falta) begin
            mj_pc     <= c_rm ? c_rpc : cpu_a;
            mj_pedido <= c_rm ? c_rpag : mj_cache ? c_req : {2'd0, mj_hi};
            mj_vuelta <= 1'b1;
            mj_pet    <= c_rm;
        end else if (j_phi) begin                           // 111: la vuelta por $6C6C
            mj_pc     <= j_v ? 15'h5FF8 : (c_gan && c_suc) ? c_rpc : (j_n == 3'd4) ? j_a0[14:0] + 15'd1 : j_a0[14:0];
            mj_pedido <= c_gan ? j_req : {2'd0, j_ped};
            mj_info   <= j_inf;
            mj_pend   <= 1'b1;
            mj_vuelta <= 1'b0;
            mj_pet    <= j_v || (c_gan && c_suc);
        end else if (x_ret) begin                           // la salida de un save state
            mj_pc     <= 15'h5FF8;
            mj_pedido <= mj_cache ? c_req : {2'd0, mj_hi};
            mj_info   <= c_info;
            mj_pend   <= 1'b1;
            mj_vuelta <= 1'b0;
            mj_pet    <= 1'b1;
        end else if (k_phi) begin                           // 117: igual; un opcode de la WRAM, tal cual (bit 15 = 0)
            mj_pc     <= k_a0[14:0];
            mj_pedido <= k_ped;
            mj_pend   <= 1'b1;
            mj_vuelta <= 1'b0;
            mj_pet    <= !k_a0[15];
        end else if (g_ini) begin                           // 115: el gancho; la vuelta, a $5FF4 tal cual (bit 15 = 0)
            mj_pc     <= 15'h5FF4;
            mj_pedido <= c_req;
            mj_info   <= c_info;
            mj_vuelta <= 1'b1;
            mj_pet    <= 1'b1;
        end else if (mj_pide) begin                         // 111: petición desde la RAM, vuelta al OS ya
            mj_pedido <= {2'd0, mj_hi8000};
            mj_pend   <= 1'b1;
            mj_vuelta <= 1'b0;
            mj_pet    <= 1'b1;
        end else if (vs_ret) begin
            mj_pend   <= mj_vuelta;
            mj_vuelta <= 1'b0;
        end else if (c_abort) begin
            mj_vuelta <= 1'b0;
        end else if (reg_win && wr && cpu_a[1:0] == 2'd1 && os_mode && reg_sel == R_MJ_TROZO) begin
            mj_trozo  <= cpu_d[5:0];
            mj_pend   <= 1'b0;
        end

        if (map_reset || vs_ret || ss_al_os) begin
            mapper_id <= 8'hFF;
            mapper_hi <= 4'd0;
            submapper <= 4'd0;
            hi_pend   <= 4'd0;
            sub_pend  <= 4'd0;
            fila_roja <= 8'hFF;
            fila_info <= 8'hFF;
            if (map_reset || ss_al_os) ss_cfg <= 8'd0;       // (en una parada, no)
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
                R_SS_VIEJO: if (!mj_rbf) ss_cfg <= cpu_d;
                default: ;
            endcase
        end
    end

    // ---------------------------------------------------------------- vigilancia de M2
    assign m2_ok = m2 && (m2_hist == 4'b1111);

    always @(posedge clk) begin
        m2_hist  <= {m2_hist[2:0], m2};
        if (m2_hist[2:0] == 3'b011) begin c_dec <= c_miss; c_rq <= c_req; end   // 117: la decisión de este ciclo
        else if (m2_hist[1:0] == 2'b00) c_dec <= 1'b0;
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
