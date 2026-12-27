// Rota çizgisi üzerinde metrik konum hesapları (küçük ölçekte eşdikdörtgen yaklaşım, Türkiye enlemlerinde < %0,5 hata).
// PostGIS'in ST_LineLocatePoint'i derece düzleminde oran verdiği için doğu-batı ve kuzey-güney
// parçalar farklı ölçeklenir; burada metre cinsinden hesaplıyoruz.

const R = 6371008.8;
const rad = Math.PI / 180;

export type Coord = [number, number]; // [lon, lat]

export class RouteLine {
  readonly coords: Coord[];
  /** coords[i]'ye kadar birikmiş mesafe (m). */
  readonly cum: number[];
  readonly length: number;
  private readonly kx: number;
  private readonly ky = R * rad;

  constructor(coords: Coord[]) {
    this.coords = coords;
    const midLat = coords[Math.floor(coords.length / 2)][1];
    this.kx = R * rad * Math.cos(midLat * rad);
    this.cum = [0];
    for (let i = 1; i < coords.length; i++) {
      this.cum.push(this.cum[i - 1] + this.dist(coords[i - 1], coords[i]));
    }
    this.length = this.cum[this.cum.length - 1];
  }

  private dist(a: Coord, b: Coord) {
    return Math.hypot((b[0] - a[0]) * this.kx, (b[1] - a[1]) * this.ky);
  }

  /** Noktanın rotaya en yakın izdüşümü: başlangıçtan uzaklık ve rotaya dik mesafe (m). */
  project(p: Coord): { alongM: number; offM: number } {
    let best = { alongM: 0, offM: Infinity };
    for (let i = 1; i < this.coords.length; i++) {
      const a = this.coords[i - 1], b = this.coords[i];
      const ax = 0, ay = 0;
      const bx = (b[0] - a[0]) * this.kx, by = (b[1] - a[1]) * this.ky;
      const px = (p[0] - a[0]) * this.kx, py = (p[1] - a[1]) * this.ky;
      const len2 = bx * bx + by * by;
      const t = len2 === 0 ? 0 : Math.max(0, Math.min(1, ((px - ax) * bx + (py - ay) * by) / len2));
      const off = Math.hypot(px - t * bx, py - t * by);
      if (off < best.offM) best = { alongM: this.cum[i - 1] + t * Math.sqrt(len2), offM: off };
    }
    return best;
  }

  /** Rota üzerinde verilen mesafedeki nokta ve o noktadaki gidiş yönü (derece, kuzeyden saat yönünde). */
  pointAt(alongM: number): { lat: number; lon: number; heading: number } {
    const s = Math.max(0, Math.min(this.length, alongM));
    let i = 1;
    while (i < this.cum.length - 1 && this.cum[i] < s) i++;
    const a = this.coords[i - 1], b = this.coords[i];
    const seg = this.cum[i] - this.cum[i - 1];
    const t = seg === 0 ? 0 : (s - this.cum[i - 1]) / seg;
    const heading = (Math.atan2((b[0] - a[0]) * this.kx, (b[1] - a[1]) * this.ky) / rad + 360) % 360;
    return { lon: a[0] + t * (b[0] - a[0]), lat: a[1] + t * (b[1] - a[1]), heading: Math.round(heading) };
  }
}
