// Exports the road network (centerlines, crown heights, intersections) for the Godot
// traffic system: godot/citylife/data/roads.json. Run: npx vite-node scripts/export-roads.ts
import { writeFileSync } from 'node:fs';
import { RoadNetwork, polyAt, profileAt } from '../src/roads/network';

const LIMIT_MPH: Record<string, number> = { hamilton: 25, main: 30, secondary: 25, campus: 20, lane: 15, alley: 10, highway: 55 };
const net = RoadNetwork.get();
const r2 = (v: number) => Math.round(v * 100) / 100;
const roads = net.roads.filter((r) => r.kind !== 'rail').map((r) => {
  const step = 5;
  const n = Math.max(2, Math.ceil(r.length / step) + 1);
  const pts: number[][] = [];
  for (let i = 0; i < n; i++) {
    const s = Math.min(r.length, (i * r.length) / (n - 1));
    const p = polyAt(r, s).p;
    pts.push([r2(p[0]), r2(profileAt(r, s)), r2(p[1]), r2(s)]);
  }
  return {
    id: r.id, name: r.name, kind: r.kind, lanes: r.sec.lanes, lane_w: r.sec.laneCm / 100,
    parking_w: r.sec.parkingCm / 100, half: r2(r.half), closed: r.closed,
    limit_mps: r2(LIMIT_MPH[r.kind] * 0.44704), length: r2(r.length), pts,
  };
});
const nodes = net.nodes.map((n) => ({
  id: n.id, x: r2(n.x), y: r2(n.y), z: r2(n.z), signal: n.signal,
  arms: n.arms.filter((a) => a.road.kind !== 'rail').map((a) => ({ road: a.road.id, s: r2(a.s) })),
}));
writeFileSync('godot/citylife/data/roads.json', JSON.stringify({ source: 'src/roads/network.ts', roads, nodes }));
console.log(`roads ${roads.length}, nodes ${nodes.length}`);
