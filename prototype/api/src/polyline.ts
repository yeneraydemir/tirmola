/** Valhalla'nın 6 basamaklı polyline biçimini [lon, lat] dizisine çevirir. */
export function decodePolyline6(str: string): [number, number][] {
  const out: [number, number][] = [];
  let index = 0, lat = 0, lon = 0;
  const next = () => {
    let result = 0, shift = 0, b: number;
    do { b = str.charCodeAt(index++) - 63; result |= (b & 0x1f) << shift; shift += 5; } while (b >= 0x20);
    return result & 1 ? ~(result >> 1) : result >> 1;
  };
  while (index < str.length) {
    lat += next(); lon += next();
    out.push([lon / 1e6, lat / 1e6]);
  }
  return out;
}

export function toWkt(coords: [number, number][]): string {
  return `SRID=4326;LINESTRING(${coords.map(([x, y]) => `${x} ${y}`).join(',')})`;
}
