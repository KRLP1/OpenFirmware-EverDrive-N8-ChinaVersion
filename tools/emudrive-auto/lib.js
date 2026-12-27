// lib.js — manejar EmuDrive sin ventana: mando, RAM, capturas y medición de bancos. GPL-3.0-or-later.
'use strict';
const fs = require('fs'), zlib = require('zlib');
const SRC = process.env.EMUDRIVE_SRC || './src/';
const { N8 } = require(SRC + 'n8');
const { Medicion } = require(SRC + 'medir');
const P = require(SRC + 'paleta');
const PAL = P.NES;
const BTN = { A: 0x80, B: 0x40, SELECT: 0x20, START: 0x10, UP: 8, DOWN: 4, LEFT: 2, RIGHT: 1 };

function crc32(b) { let c, t = crc32.t; if (!t) { t = crc32.t = []; for (let n = 0; n < 256; n++) { c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1; t[n] = c >>> 0; } }
  c = 0xFFFFFFFF; for (let i = 0; i < b.length; i++) c = t[(c ^ b[i]) & 255] ^ (c >>> 8); return (c ^ 0xFFFFFFFF) >>> 0; }
function png(w, h, rgb) {
  const raw = Buffer.alloc((w * 3 + 1) * h);
  for (let y = 0; y < h; y++) { raw[y * (w * 3 + 1)] = 0; rgb.copy(raw, y * (w * 3 + 1) + 1, y * w * 3, (y + 1) * w * 3); }
  const ch = (t, d) => { const l = Buffer.alloc(4); l.writeUInt32BE(d.length); const td = Buffer.concat([Buffer.from(t), d]); const c = Buffer.alloc(4); c.writeUInt32BE(crc32(td)); return Buffer.concat([l, td, c]); };
  const ih = Buffer.alloc(13); ih.writeUInt32BE(w, 0); ih.writeUInt32BE(h, 4); ih[8] = 8; ih[9] = 2;
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), ch('IHDR', ih), ch('IDAT', zlib.deflateSync(raw)), ch('IEND', Buffer.alloc(0))]);
}

class Juego {
  constructor(rutaNes, nombre) {
    this.n8 = new N8();
    this.med = new Medicion(this.n8, fs.readFileSync(rutaNes), nombre || 'juego.nes', null);
    this.cuadro = 0;
    // cada cambio de la fila de bancos (cuadro, fila), para sacar tramos del registro con un corte en cualquier cuadro
    this.cambios = []; this.filaAnt = null;
    const fot = this.med.fotograma.bind(this.med);
    this.med.fotograma = () => {
      fot(); this.med.filas.length = 0;                      // (las filas las llevo yo, para no acumularlas dos veces)
      if (this.med.ultima !== this.filaAnt) { this.cambios.push([this.cuadro, this.med.ultima]); this.filaAnt = this.med.ultima; }
    };
  }
  // el registro de los cuadros [a, b) con la cabecera de Medicion y `extra` en la cabecera (formato .bancos de EmuDrive)
  tramo(a, b, extra = {}) {
    const m = this.med, filas = [];
    let i = this.cambios.length - 1; while (i > 0 && this.cambios[i][0] > a) i--;
    let fila = this.cambios[i][1], desde = a;
    for (let k = i + 1; k <= this.cambios.length; k++) {
      const fin = k < this.cambios.length ? Math.min(this.cambios[k][0], b) : b;
      if (fin > desde) filas.push((fin - desde) + ' ' + fila);
      if (k < this.cambios.length) { if (this.cambios[k][0] >= b) break; fila = this.cambios[k][1]; desde = this.cambios[k][0]; }
    }
    const cab = Object.assign({ emudrive: 'medir-bancos 1', rom: m.nombre, mapper: m.h.mapper, sub: m.h.sub, prg: m.h.prg, chr: m.h.chr,
      fotogramas: b - a, fps: this.n8.fps }, extra);
    return zlib.gzipSync(Buffer.from(JSON.stringify(cab) + '\n' + filas.join('\n') + '\n'));
  }
  // un cuadro con estos botones (lista o número) en el mando 1 (y el 2 si se da)
  paso(p1 = 0, p2 = 0) { this.n8.pads[0] = typeof p1 === 'number' ? p1 : this.bt(p1); this.n8.pads[1] = p2; this.n8.runFrame(); this.med.fotograma(); this.cuadro++; }
  bt(l) { return [].concat(l).reduce((a, n) => a | (BTN[n] || 0), 0); }
  esperar(n, p = 0) { for (let i = 0; i < n; i++) this.paso(p); }
  // pulsar `mant` cuadros y soltar `suelta`
  pulsa(b, mant = 4, suelta = 6) { this.esperar(mant, b); this.esperar(suelta, 0); }
  ram(a) { return this.n8.ram[a & 0x7FF]; }
  ramv() { return this.n8.ram; }
  poner(a, v) { this.n8.ram[a & 0x7FF] = v; }
  captura(ruta, x0 = 0, y0 = 0, w = 256, h = 240, k = 1) {
    const fb = this.n8.ppu.fb, W = w * k, H = h * k, o = Buffer.alloc(W * H * 3);
    for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
      const c = PAL[fb[(y0 + (y / k | 0)) * 256 + x0 + (x / k | 0)] & 63], i = (y * W + x) * 3; o[i] = c >> 16; o[i + 1] = (c >> 8) & 255; o[i + 2] = c & 255;
    }
    fs.writeFileSync(ruta, png(W, H, o));
  }
  guardar(ruta) { fs.writeFileSync(ruta, this.med.comprimido()); }
}
module.exports = { Juego, BTN };
