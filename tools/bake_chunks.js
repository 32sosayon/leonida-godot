// Hornea los chunks del mapa de GTA SA a binarios que Godot carga al instante.
// uso: node tools/bake_chunks.js   (lee ./data o LEONIDA_DATA_DIR, escribe ./baked)
const fs = require('fs'), path = require('path');
const DATA = path.resolve(process.env.LEONIDA_DATA_DIR?.trim() || path.join(__dirname, '..', 'data'));
const OUT = path.join(__dirname, '..', 'baked');
if (!fs.existsSync(path.join(DATA, 'world_chunks'))) {
  console.error('No se encontró world_chunks en ' + DATA + '. Indica la carpeta extraída con LEONIDA_DATA_DIR.');
  process.exit(1);
}
fs.mkdirSync(OUT, { recursive: true });
const VEG = /bush|tree|palm|grass|plant|flower|weed|hedge|cactus|^sm_/;
const models = new Map();
function getModel(name) {
  if (models.has(name)) return models.get(name);
  let out = null; const p = path.join(DATA, 'models', name + '.json');
  if (fs.existsSync(p)) {
    try {
      const j = JSON.parse(fs.readFileSync(p, 'utf8')); const gs = [];
      for (const g of j.geometries || []) {
        const P = g.positions || []; if (!P.length) continue; const N = g.normals && g.normals.length === P.length ? Float32Array.from(g.normals) : null, U = g.uvs && g.uvs.length >= P.length / 3 * 2 ? Float32Array.from(g.uvs) : null;
        gs.push({ P: Float32Array.from(P), N, U, vc: P.length / 3, groups: (g.groups || []).map(gr => ({ tex: (gr.tex || '').toLowerCase(), idx: Uint32Array.from(gr.indices || []) })) });
      }
      if (gs.length) out = gs;
    } catch (e) { out = null; }
  }
  models.set(name, out); return out;
}
function rotate(q, x, y, z) { // q = [qx,qy,qz,qw]
  const [qx, qy, qz, qw] = q, tx = 2 * (qy * z - qz * y), ty = 2 * (qz * x - qx * z), tz = 2 * (qx * y - qy * x);
  return [x + qw * tx + (qy * tz - qz * ty), y + qw * ty + (qz * tx - qx * tz), z + qw * tz + (qx * ty - qy * tx)];
}
const files = fs.readdirSync(path.join(DATA, 'world_chunks')).filter(f => f.endsWith('.json')); let done = 0, totalBytes = 0; const index = [];
// pasada 1: ranking de texturas -> capas de Texture2DArray (paginas de 512). Solidas y follaje (doble cara) van separadas.
const FOLIAGE = /fence|wire|tree|palm|bush|leaf|plant|grate|branch|rail|veg|hedge|cactus|flower|weed|grass/;
const PAGE = 512, usage = new Map();
for (const f of files) { const pl = JSON.parse(fs.readFileSync(path.join(DATA, 'world_chunks', f), 'utf8')); for (const e of pl) { const n = String(e[0]); if (n.startsWith('lod') || n.startsWith('_lod')) continue; const m = getModel(n); if (!m) continue; for (const g of m) for (const gr of g.groups) usage.set(gr.tex, (usage.get(gr.tex) || 0) + gr.idx.length / 3); } }
const solidList = [...usage.keys()].filter(t => !FOLIAGE.test(t)).sort((a, b) => usage.get(b) - usage.get(a)), foliList = [...usage.keys()].filter(t => FOLIAGE.test(t)).sort((a, b) => usage.get(b) - usage.get(a));
const layerOf = new Map(); solidList.forEach((t, i) => layerOf.set(t, { cls: 0, page: Math.floor(i / PAGE), slot: i % PAGE })); foliList.forEach((t, i) => layerOf.set(t, { cls: 1, page: Math.floor(i / PAGE), slot: i % PAGE }));
fs.writeFileSync(path.join(OUT, 'textures.json'), JSON.stringify({ page: PAGE, solid: solidList, foliage: foliList })); console.log('texturas', solidList.length, 'solidas', foliList.length, 'follaje');
for (const f of files) {
  const key = f.replace(/^c_/, '').replace(/\.json$/, ''); const pl = JSON.parse(fs.readFileSync(path.join(DATA, 'world_chunks', f), 'utf8'));
  const byTex = new Map(), col = []; let objs = 0, tris = 0;
  for (const e of pl) {
    const name = String(e[0]); if (name.startsWith('lod') || name.startsWith('_lod')) continue; const m = getModel(name); if (!m) continue; objs++;
    let q = [-e[5], -e[7], e[6], e[8]]; const ql = Math.hypot(...q) || 1; q = q.map(v => v / ql); const solid = !VEG.test(name);
    for (const g of m) {
      const wp = new Float32Array(g.vc * 3), wn = new Float32Array(g.vc * 3);
      for (let i = 0; i < g.vc; i++) {
        const r = rotate(q, g.P[i * 3], g.P[i * 3 + 1], g.P[i * 3 + 2]); wp[i * 3] = r[0] + e[2]; wp[i * 3 + 1] = r[1] + e[3]; wp[i * 3 + 2] = r[2] + e[4];
        if (g.N) { const n = rotate(q, g.N[i * 3], g.N[i * 3 + 1], g.N[i * 3 + 2]); wn[i * 3] = n[0]; wn[i * 3 + 1] = n[1]; wn[i * 3 + 2] = n[2]; } else wn[i * 3 + 1] = 1;
      }
      for (const gr of g.groups) {
        const L = layerOf.get(gr.tex) || { cls: 0, page: 0, slot: 0 }; const kk = L.cls + '_' + L.page; let b = byTex.get(kk); if (!b) byTex.set(kk, b = { p: [], n: [], u: [], l: [], cls: L.cls, page: L.page });
        for (let t = 0; t + 2 < gr.idx.length; t += 3) {
          const a = gr.idx[t], bb = gr.idx[t + 1], c = gr.idx[t + 2]; if (a >= g.vc || bb >= g.vc || c >= g.vc) continue; tris++;
          for (const id of [a, c, bb]) { b.p.push(wp[id * 3], wp[id * 3 + 1], wp[id * 3 + 2]); b.n.push(wn[id * 3], wn[id * 3 + 1], wn[id * 3 + 2]); b.u.push(g.U ? g.U[id * 2] : 0, g.U ? g.U[id * 2 + 1] : 0); b.l.push(L.slot, 0); if (solid) col.push(wp[id * 3], wp[id * 3 + 1], wp[id * 3 + 2]); }
        }
      }
    }
  }
  const surfaces = [], bufs = []; let off = 0;
  for (const [kk, b] of byTex) { if (!b.p.length) continue; const vc = b.p.length / 3; surfaces.push({ cls: b.cls, page: b.page, vc, off }); const buf = Buffer.concat([Buffer.from(new Float32Array(b.p).buffer), Buffer.from(new Float32Array(b.n).buffer), Buffer.from(new Float32Array(b.u).buffer), Buffer.from(new Float32Array(b.l).buffer)]); bufs.push(buf); off += buf.length; }
  const colBuf = Buffer.from(new Float32Array(col).buffer); const meta = { surfaces, colOff: off, colVerts: col.length / 3, objs, tris };
  fs.writeFileSync(path.join(OUT, 'c_' + key + '.json'), JSON.stringify(meta)); fs.writeFileSync(path.join(OUT, 'c_' + key + '.bin'), Buffer.concat([...bufs, colBuf])); totalBytes += off + colBuf.length; index.push(key);
  if (++done % 20 === 0) console.log(done + '/' + files.length, (totalBytes / 1048576).toFixed(0) + 'MB', 'models', models.size);
}
fs.writeFileSync(path.join(OUT, 'index.json'), JSON.stringify(index)); console.log('LISTO', done, 'chunks', (totalBytes / 1048576).toFixed(0) + 'MB');
