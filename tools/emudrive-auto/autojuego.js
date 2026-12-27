#!/usr/bin/env node
// autojuego.js PERFIL.json LUCHADOR SALIDA_DIR [--cuadros N] [--semilla S] — juega solo un juego de peleas en EmuDrive (sin ventana)
// y guarda un registro de bancos (.bancos.gz, formato de EmuDrive) por cada combate (par luchador-rival), con las
// «entidades» del combate en la cabecera (el nombre de cada luchador, como imagen) para que bancos_a_sc5.py agrupe las
// páginas por luchador. Lo propio de cada juego va en el PERFIL (arranque, selección, RAM de la vida, nombres, movimientos).
// GPL-3.0-or-later.
'use strict';
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const { Juego, BTN } = require('./lib');
const [, , perfilRuta, luchador, salida, ...resto] = process.argv;
const arg = (n, d) => { const i = resto.indexOf(n); return i >= 0 ? +resto[i + 1] : d; };
const P = JSON.parse(fs.readFileSync(perfilRuta, 'utf8'));
const dir0 = path.dirname(path.resolve(perfilRuta));
const CUADROS = arg('--cuadros', 40000);
let seed = arg('--semilla', 1) * 7919 + (+luchador) * 104729 + 12345;
const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff;
fs.mkdirSync(salida, { recursive: true });
const j = new Juego(P.rom, path.basename(P.rom));
const fb = j.n8.ppu.fb;

// ---- arranque y selección
for (const p of P.arranque) { if (p[0] === 'esperar') j.esperar(p[1]); else j.pulsa(p[0]); }
const S = P.seleccion, T = JSON.parse(fs.readFileSync(path.join(dir0, S.transiciones), 'utf8'));
const ruta = (a, b) => {                     // camino más corto entre dos casillas con las transiciones medidas
  if (a === b) return [];
  const prev = { [a]: null }, q = [a];
  while (q.length) { const c = q.shift(); for (const d of ['RIGHT', 'DOWN', 'LEFT', 'UP']) { const n = T[c + ',' + d]; if (n !== undefined && !(n in prev)) { prev[n] = [c, d]; q.push(n); } } }
  if (!(b in prev)) return null;
  const r = []; for (let c = b; prev[c]; c = prev[c][0]) r.unshift(prev[c][1]); return r;
};
let cur = j.ram(S.indice);
const camino = ruta(cur, +luchador);
if (!camino) { console.error('no se llega a la casilla', luchador, 'desde', cur); process.exit(2); }
for (const d of camino) j.pulsa(d, 3, 10);
j.esperar(10);
if (j.ram(S.indice) !== +luchador) { console.error('el cursor está en', j.ram(S.indice), 'y se pedía', luchador); process.exit(3); }
j.pulsa(S.confirmar, 4, 2);

// ---- el combate
const C = P.combate;
const color = C.barra.color;
const enCombate = () => {
  let az = 0; for (let x = C.barra.x0; x <= C.barra.x1; x++) if (fb[C.barra.y * 256 + x] === color) az++;
  const t = j.ram(C.temporizador); return az > C.barra.minimo && t > 0 && t <= 99;
};
const nombre = r => {                        // el texto (todo lo que no es el fondo) recortado: igual a la izquierda y a la derecha
  const [x0, y0, x1, y1] = r; let ax = 999, bx = -1, ay = 999, by = -1; const fondo = fb[y0 * 256 + x0];
  for (let y = y0; y < y1; y++) for (let x = x0; x < x1; x++) if (fb[y * 256 + x] !== fondo) { ax = Math.min(ax, x); bx = Math.max(bx, x); ay = Math.min(ay, y); by = Math.max(by, y); }
  if (bx < 0) return '';
  const h = crypto.createHash('md5');
  for (let y = ay; y <= by; y++) for (let x = ax; x <= bx; x++) h.update(fb[y * 256 + x] !== fondo ? '1' : '0');
  return h.digest('hex').slice(0, 8) + '.' + (bx - ax + 1) + 'x' + (by - ay + 1);
};
const bt = s => s.split('+').reduce((a, n) => a | (BTN[n] || 0), 0);
const movs = P.movimientos.map(m => m.map(x => { const [b, n] = x.split(':'); return [bt(b), n ? +n : 4]; }));
let cola = [];
const mueve = () => { if (!cola.length) { const m = movs[(rnd() * movs.length) | 0]; cola = m.map(x => [x[0], x[1]]).concat([[0, 4 + ((rnd() * 8) | 0)]]); } const e = cola[0]; if (--e[1] <= 0) cola.shift(); return e[0]; };

let estado = 'x', ini = j.cuadro, corte = j.cuadro, rondaIni = 0, finC = j.cuadro, clave = '', etiqueta = null, partidos = [], n = 0;
const guardar = (a, b, et) => {
  if (b - a < 300 || !et) return;
  const f = path.join(salida, `l${String(luchador).padStart(2, '0')}_c${String(++n).padStart(2, '0')}.bancos.gz`);
  fs.writeFileSync(f, j.tramo(a, b, { combate: et }));
  partidos.push(f);
};
let pendiente = null;                         // el combate que acaba de empezar: se decide a los 20 cuadros de su primera ronda
const fin = ini + CUADROS;
let atascado = false;
while (j.cuadro < fin) {
  if (j.cuadro - corte > 12000 && clave !== '') { atascado = true; break; }   // un combate no dura tanto: el juego se ha quedado en otra cosa
  const comb = enCombate();
  if (comb && estado === 'x') { estado = 'c'; rondaIni = j.cuadro; pendiente = j.cuadro + 20; }
  else if (!comb && estado === 'c') { estado = 'x'; finC = j.cuadro; }
  if (pendiente !== null && j.cuadro >= pendiente) {
    pendiente = null;
    const et = { p1_indice: +luchador, p1: nombre(C.nombre_propio), rival: nombre(C.nombre_rival) };
    const k = et.rival;                      // (el nombre propio lleva el icono de ronda ganada: solo cuenta el del rival)
    if (k !== clave) {                         // otro combate: el anterior acaba en el último «no combate» antes de este (la carga del nuevo es de este)
      const c = clave === '' ? corte : (rondaCorte > corte ? rondaCorte : j.cuadro - 20);
      guardar(corte, c, etiqueta); corte = c; clave = k; etiqueta = et;
      et.combate_ini = rondaIni - c;           // cuadro (dentro del tramo) en que empieza la primera ronda
    }
  }
  var rondaCorte = finC;                       // (la carga del próximo combate empieza al acabar la última ronda del actual)
  let pad;
  if (comb) {
    j.poner(C.vida_propia, 0);
    if (j.cuadro - rondaIni === C.ronda_max) j.poner(C.vida_rival, C.matar_rival);
    pad = mueve();
  } else pad = (j.cuadro % 120 < 4) ? BTN.START : mueve();
  j.paso(pad);
}
if (process.env.CAPTURA) j.captura(process.env.CAPTURA);
if (!atascado) guardar(corte, j.cuadro, etiqueta);
console.log(`luchador ${luchador}: ${partidos.length} combates, ${j.cuadro - ini} cuadros${atascado ? ' (atascado: el último combate se descarta)' : ''}`);
process.exit(atascado ? 4 : 0);
