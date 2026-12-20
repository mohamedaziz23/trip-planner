import { env } from '../config/env';

/** Where a destination is: its centre and the box OpenStreetMap gives for it. */
export interface GeoPlace {
  lat: number;
  lng: number;
  /** [south, north, west, east], as Nominatim returns it. */
  box: { south: number; north: number; west: number; east: number } | null;
  displayName: string;
}

const cache = new Map<string, GeoPlace | null>();

/**
 * Geocodes a free-text destination with OpenStreetMap Nominatim (keyless, one request per
 * destination thanks to the cache). Returns null when the service is unreachable or finds nothing:
 * callers decide whether that is fatal.
 *
 * Nominatim asks for a real User-Agent and at most one request per second, hence the cache.
 */
export async function geocode(query: string): Promise<GeoPlace | null> {
  const key = query.trim().toLowerCase();
  if (cache.has(key)) return cache.get(key)!;
  let place: GeoPlace | null = null;
  try {
    const res = await fetch(`${env.nominatimUrl}/search?format=json&limit=1&q=${encodeURIComponent(query)}`, {
      headers: { 'User-Agent': 'TripPlannerAcademicProject/1.0', 'Accept-Language': 'en' },
      signal: AbortSignal.timeout(8000),
    });
    if (res.ok) {
      const rows = (await res.json()) as { lat?: string; lon?: string; display_name?: string; boundingbox?: string[] }[];
      const row = rows[0];
      const lat = Number(row?.lat);
      const lng = Number(row?.lon);
      if (row && Number.isFinite(lat) && Number.isFinite(lng)) {
        const b = row.boundingbox?.map(Number);
        place = {
          lat,
          lng,
          box: b && b.length === 4 && b.every(Number.isFinite) ? { south: b[0]!, north: b[1]!, west: b[2]!, east: b[3]! } : null,
          displayName: row.display_name ?? query,
        };
      }
    }
  } catch {
    place = null; // offline or rate limited: the caller falls back
  }
  if (cache.size > 200) cache.clear();
  cache.set(key, place);
  return place;
}

/** Great-circle distance in km, for "how far from the centre" labels. */
export function distanceKm(aLat: number, aLng: number, bLat: number, bLng: number): number {
  const toRad = (d: number) => (d * Math.PI) / 180;
  const dLat = toRad(bLat - aLat);
  const dLng = toRad(bLng - aLng);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(aLat)) * Math.cos(toRad(bLat)) * Math.sin(dLng / 2) ** 2;
  return Math.round(2 * 6371 * Math.asin(Math.min(1, Math.sqrt(h))) * 10) / 10;
}
