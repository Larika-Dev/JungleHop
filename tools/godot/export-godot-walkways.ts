// Pedestrian network for the Godot port: sidewalks on both sides of every street, curb-to-curb
// crossings at intersections and mid-block crosswalks, walking lines along lanes and alleys, park and
// quad paths, and a link from every building's front door to the nearest reachable walk node.
// NPCs route over this graph (godot/npc/npc_walkways.gd) instead of walking straight through buildings.
//
//   godot/data/walkways.json
//   {
//     nodes: [[x, y, z], ...]
//     edges: [[i, j, kind], ...]       kind 0 sidewalk/path, 1 street crossing, 2 lane/alley edge
//     doors: { buildingId: [nodeIndex, [x, y, z] door point] }
//   }
// Usage: npx vite-node tools/godot/export-godot-walkways.ts
import fs from 'node:fs';
import { roadPlan } from '../../src/roads/build';
import { polyAt, profileAt, CROSS_SLOPE, CURB_H, CURB_TOP, type Road } from '../../src/roads/network';
import { Terrain } from '../../src/terrain/terrain';
import { parks } from '../../src/vegetation/parks';

const T = Terrain.get();
const P = roadPlan();
const r2 = (v: number) => Math.round(v * 100) / 100;
const STEP = 6; // m between sidewalk nodes

// ------------------------------------------------------------------ buildings (oriented footprints)
type B = { id: string; x: number; z: number; y: number; c: number; s: number; w: number; d: number };
const BLD: B[] = JSON.parse(fs.readFileSync('godot/data/buildings.json', 'utf8')).buildings
  .filter((b: any) => b.valid !== false)
  .map((b: any) => ({
    id: b.id, x: b.transform.x, z: b.transform.z, y: b.transform.y, c: Math.cos(b.transform.rotY), s: Math.sin(b.transform.rotY),
    w: b.footprintCm[0] / 100, d: b.footprintCm[1] / 100,
  }));
const BH = new Map<number, B[]>();
const HK = (x: number, z: number) => Math.floor(x / 25) * 100003 + Math.floor(z / 25);
for (const b of BLD) {
  const r = Math.hypot(b.w, b.d) + 4;
  for (let x = b.x - r; x <= b.x + r + 25; x += 25) for (let z = b.z - r; z <= b.z + r + 25; z += 25) {
    const k = HK(x, z); let a = BH.get(k); if (!a) BH.set(k, (a = [])); if (!a.includes(b)) a.push(b);
  }
}
const toWorld = (b: B, lx: number, lz: number): [number, number] => [b.x + b.c * lx + b.s * lz, b.z - b.s * lx + b.c * lz];
const toLocal = (b: B, x: number, z: number): [number, number] => { const dx = x - b.x, dz = z - b.z; return [b.c * dx - b.s * dz, b.s * dx + b.c * dz]; };
function inBuilding(x: number, z: number, margin = 0.3, skip?: B): boolean {
  for (const b of BH.get(HK(x, z)) ?? []) {
    if (b === skip) continue;
    const [lx, lz] = toLocal(b, x, z);
    if (lx > -margin && lz > -margin && lx < b.w + margin && lz < b.d + margin) return true;
  }
  return false;
}
function segmentClear(ax: number, az: number, bx: number, bz: number, skip?: B): boolean {
  const L = Math.hypot(bx - ax, bz - az);
  const n = Math.max(2, Math.ceil(L / 0.75));
  for (let i = 1; i < n; i++) {
    const k = i / n;
    if (inBuilding(ax + (bx - ax) * k, az + (bz - az) * k, 0.2, skip)) return false;
  }
  return true;
}

// ------------------------------------------------------------------ graph
const nodes: [number, number, number][] = [];
const edges: [number, number, number][] = [];
const edgeSet = new Set<string>();
const GH = new Map<number, number[]>();
const GK = (x: number, z: number) => Math.floor(x / 8) * 100003 + Math.floor(z / 8);
function addNode(x: number, y: number, z: number): number {
  const i = nodes.length;
  nodes.push([r2(x), r2(y), r2(z)]);
  const k = GK(x, z); let a = GH.get(k); if (!a) GH.set(k, (a = [])); a.push(i);
  return i;
}
function addEdge(i: number, j: number, kind: number) {
  if (i === j) return;
  const key = i < j ? `${i},${j}` : `${j},${i}`;
  if (edgeSet.has(key)) return;
  edgeSet.add(key);
  edges.push([i, j, kind]);
}
function nearNodes(x: number, z: number, r: number): number[] {
  const out: number[] = [];
  for (let gx = Math.floor((x - r) / 8); gx <= Math.floor((x + r) / 8); gx++)
    for (let gz = Math.floor((z - r) / 8); gz <= Math.floor((z + r) / 8); gz++)
      for (const i of GH.get(gx * 100003 + gz) ?? []) if (Math.hypot(nodes[i][0] - x, nodes[i][2] - z) <= r) out.push(i);
  return out;
}

function walkY(r: Road, s: number, d: number) { return profileAt(r, s) - CROSS_SLOPE * r.half + CURB_H + CROSS_SLOPE * (Math.abs(d) - r.half - CURB_TOP); }
function laneY(r: Road, s: number, d: number) { return profileAt(r, s) - CROSS_SLOPE * Math.abs(d); }

// End points of each sidewalk run, grouped by intersection node, for the crossings.
type End = { node: number; road: Road; side: number; nodeId: number };
const ends = new Map<number, End[]>();
const midblockIdx: { road: Road; s: number; side: number; node: number }[] = [];

for (const r of P.net.roads) {
  if (r.kind === 'highway' || r.kind === 'rail') continue;
  const curb = r.sec.curb && r.sec.sidewalkCm > 0;
  for (const sp of r.spans) for (const side of [1, -1] as const) {
    const a = curb ? (side > 0 ? sp.l0 : sp.r0) : sp.s0;
    const b = curb ? (side > 0 ? sp.l1 : sp.r1) : sp.s1;
    if (b - a < 1) continue;
    const d = curb ? side * (r.half + CURB_TOP + (r.sec.sidewalkCm / 100) * 0.6) : side * Math.max(0.6, r.half - 0.7);
    const st = new Set<number>([a, b]);
    const n = Math.max(1, Math.round((b - a) / STEP));
    for (let i = 1; i < n; i++) st.add(a + ((b - a) * i) / n);
    const mids = P.midblock.filter((m) => m.road === r && m.side === side && m.s > a && m.s < b);
    for (const m of mids) st.add(m.s);
    const list = [...st].sort((p, q) => p - q);
    let prev = -1;
    for (const s of list) {
      const f = polyAt(r, s);
      const x = f.p[0] + f.n[0] * d, z = f.p[1] + f.n[1] * d;
      const y = curb ? walkY(r, s, d) : laneY(r, s, d);
      const idx = addNode(x, y, z);
      if (prev >= 0) addEdge(prev, idx, curb ? 0 : 2);
      prev = idx;
      if (mids.some((m) => m.s === s)) midblockIdx.push({ road: r, s, side, node: idx });
      if (s === a && sp.n0) (ends.get(sp.n0.id) ?? ends.set(sp.n0.id, []).get(sp.n0.id)!).push({ node: idx, road: r, side, nodeId: sp.n0.id });
      if (s === b && sp.n1) (ends.get(sp.n1.id) ?? ends.set(sp.n1.id, []).get(sp.n1.id)!).push({ node: idx, road: r, side, nodeId: sp.n1.id });
    }
  }
}

// mid-block crosswalks: join the two sides at the same station
for (const m of midblockIdx) {
  if (m.side !== 1) continue;
  const o = midblockIdx.find((k) => k.road === m.road && k.s === m.s && k.side === -1);
  if (o) addEdge(m.node, o.node, 1);
}

// intersections: corner links and curb-to-curb crossings, never diagonally through the middle
let crossings = 0;
for (const nd of P.net.nodes) {
  const list = ends.get(nd.id) ?? [];
  for (let i = 0; i < list.length; i++) for (let j = i + 1; j < list.length; j++) {
    const A = nodes[list[i].node], Bn = nodes[list[j].node];
    const L = Math.hypot(A[0] - Bn[0], A[2] - Bn[2]);
    const maxRow = Math.max(list[i].road.row, list[j].road.row);
    if (L > 2 * maxRow + 6) continue;
    // distance from the node centre to the segment
    const vx = Bn[0] - A[0], vz = Bn[2] - A[2];
    const t = Math.max(0, Math.min(1, ((nd.x - A[0]) * vx + (nd.z - A[2]) * vz) / (L * L || 1)));
    const cd = Math.hypot(A[0] + vx * t - nd.x, A[2] + vz * t - nd.z);
    const minHalf = Math.min(list[i].road.half, list[j].road.half);
    if (cd < Math.max(1.5, minHalf * 0.6)) continue;
    const mx = (A[0] + Bn[0]) / 2, mz = (A[2] + Bn[2]) / 2;
    const hit = T.net.query(mx, mz);
    const crossing = hit?.zone === 'asphalt' && L > 4;
    // a crossing runs straight over one street: both ends on that street, opposite curbs
    if (crossing && !nd.scramble && (list[i].road !== list[j].road || list[i].side === list[j].side || L > 2 * list[i].road.row + 2)) continue;
    if (crossing) crossings++;
    if (inBuilding(mx, mz)) continue;
    addEdge(list[i].node, list[j].node, crossing ? 1 : 0);
  }
}

// park and quad paths
const PK = parks();
let pathNodes = 0;
for (const p of PK.paths) {
  let prev = -1;
  for (let k = 0; k < p.pts.length; k++) {
    const [x0, z0] = p.pts[k];
    const pts: [number, number][] = [];
    if (k === 0) pts.push([x0, z0]);
    else {
      const [px, pz] = p.pts[k - 1];
      const L = Math.hypot(x0 - px, z0 - pz);
      const n = Math.max(1, Math.round(L / STEP));
      for (let i = 1; i <= n; i++) pts.push([px + ((x0 - px) * i) / n, pz + ((z0 - pz) * i) / n]);
    }
    for (const [x, z] of pts) {
      if (inBuilding(x, z, 0.2)) { prev = -1; continue; }
      const idx = addNode(x, T.surface(x, z), z);
      pathNodes++;
      if (prev >= 0) addEdge(prev, idx, 0);
      prev = idx;
    }
  }
}
// weld: any two nodes closer than 2.5 m that are not linked yet get an edge (path meets sidewalk,
// path crosses path), as long as the link stays out of buildings and off the asphalt
for (let i = 0; i < nodes.length; i++) {
  const [x, , z] = nodes[i];
  for (const j of nearNodes(x, z, 2.5)) {
    if (j <= i) continue;
    const mx = (x + nodes[j][0]) / 2, mz = (z + nodes[j][2]) / 2;
    if (T.net.query(mx, mz)?.zone === 'asphalt') continue;
    if (Math.abs(nodes[i][1] - nodes[j][1]) > 1.2) continue;
    addEdge(i, j, 0);
  }
}

// ------------------------------------------------------------------ components (keep the big ones)
const adj: number[][] = nodes.map(() => []);
for (const [i, j] of edges) { adj[i].push(j); adj[j].push(i); }
const comp = new Int32Array(nodes.length).fill(-1);
const compSize: number[] = [];
for (let s = 0; s < nodes.length; s++) {
  if (comp[s] >= 0) continue;
  const id = compSize.length; let n = 0; const st = [s]; comp[s] = id;
  while (st.length) { const u = st.pop()!; n++; for (const v of adj[u]) if (comp[v] < 0) { comp[v] = id; st.push(v); } }
  compSize.push(n);
}
// Bridge small islands to the nearest node of the main network when a clear straight link exists.
const main = compSize.indexOf(Math.max(...compSize));
for (let pass = 0; pass < 3; pass++) {
  for (let i = 0; i < nodes.length; i++) {
    if (comp[i] === main || compSize[comp[i]] < 1) continue;
    const [x, , z] = nodes[i];
    let best = -1, bd = 1e9;
    for (const j of nearNodes(x, z, 14)) {
      if (comp[j] !== main) continue;
      const d = Math.hypot(nodes[j][0] - x, nodes[j][2] - z);
      if (d < bd && segmentClear(x, z, nodes[j][0], nodes[j][2])) { bd = d; best = j; }
    }
    if (best >= 0) {
      const crossing = T.net.query((x + nodes[best][0]) / 2, (z + nodes[best][2]) / 2)?.zone === 'asphalt';
      addEdge(i, best, crossing ? 1 : 0);
      const old = comp[i];
      for (let k = 0; k < nodes.length; k++) if (comp[k] === old) comp[k] = main;
      compSize[main] += compSize[old]; compSize[old] = 0;
    }
  }
}

// ------------------------------------------------------------------ doors
const NB = JSON.parse(fs.readFileSync('godot/npc/data/npc_buildings.json', 'utf8')).buildings as any[];
const doors: Record<string, [number, number[]]> = {};
let linked = 0, far = 0, blocked = 0;
for (const nb of NB) {
  const b = BLD.find((q) => q.id === nb.id);
  const [dx, dy, dz] = nb.door as number[];
  const cands: [number, number][] = [];
  for (const j of nearNodes(dx, dz, 60)) cands.push([Math.hypot(nodes[j][0] - dx, nodes[j][2] - dz) + (comp[j] === main ? 0 : 40), j]);
  cands.sort((p, q) => p[0] - q[0]);
  let pick = -1;
  for (const [, j] of cands.slice(0, 24)) {
    if (segmentClear(dx, dz, nodes[j][0], nodes[j][2], b)) { pick = j; break; }
  }
  if (pick < 0 && cands.length) { pick = cands[0][1]; blocked++; }
  if (pick < 0) {
    // nothing within 60 m: make a node at the door and leave it on its own (NPCs keep straight lines there)
    far++;
    pick = addNode(dx, dy, dz);
  } else linked++;
  doors[nb.id] = [pick, [r2(dx), r2(dy), r2(dz)]];
}

const kinds = [0, 0, 0];
for (const e of edges) kinds[e[2]]++;
fs.writeFileSync('godot/data/walkways.json', JSON.stringify({ nodes, edges, doors }));
console.log(`walkways: ${nodes.length} nodes (${pathNodes} on park paths), ${edges.length} edges (sidewalk/path ${kinds[0]}, crossings ${kinds[1]}, lane ${kinds[2]})`);
console.log(`components: main ${compSize[main]} nodes, ${compSize.filter((n, i) => n > 0 && i !== main).length} islands; intersection crossings ${crossings}`);
console.log(`doors: ${linked} linked with a clear line, ${blocked} linked through a footprint, ${far} with no node within 60 m`);
