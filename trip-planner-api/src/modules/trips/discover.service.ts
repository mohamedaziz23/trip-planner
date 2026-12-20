import { z } from 'zod';
import { env } from '../../config/env';
import { seasonOf } from '../../lib/countries';
import { distanceKm, geocode } from '../../lib/geo';
import { ApiError } from '../../lib/http';
import { completeJson } from '../../lib/llm';
import { PLACE_CATEGORIES } from '../places/place.model';
import type { TripDoc } from './trip.model';

const day = (d: Date) => d.toISOString().slice(0, 10);

/** Longest stretch of day ideas in one call, like the AI plan. */
const MAX_IDEA_DAYS = 14;
const MAX_IDEAS_PER_DAY = 4;

/** Pulls the first JSON object out of a model answer that may be fenced or chatty. */
function parseJson(text: string): unknown {
  const cleaned = text.trim().replace(/^```(?:json)?\s*/i, '').replace(/\s*```$/, '');
  try {
    return JSON.parse(cleaned);
  } catch {
    const start = cleaned.indexOf('{');
    const end = cleaned.lastIndexOf('}');
    if (start >= 0 && end > start) {
      try {
        return JSON.parse(cleaned.slice(start, end + 1));
      } catch {
        // fall through
      }
    }
    throw new ApiError(502, 'The AI answered in an unexpected format, please try again');
  }
}

/**
 * The list a prompt asked for, whether the model wrapped it in the object it was shown
 * (`{"prices":[...]}`) or just answered with the bare array. Both are common and both are usable.
 */
function listUnder(value: unknown, key: string): unknown[] {
  if (Array.isArray(value)) return value;
  const inner = (value as Record<string, unknown> | null)?.[key];
  return Array.isArray(inner) ? inner : [];
}

const travellersOf = (trip: TripDoc) => {
  const t = trip.preferences?.travellers;
  return { adults: Math.max(1, t?.adults ?? 1), children: t?.children ?? 0, infants: t?.infants ?? 0 };
};

// ================================================================= flights
export interface FlightOption {
  airline: string;
  /** 0 = direct. */
  stops: number;
  /** Door-to-door flying time including stops, in minutes. */
  durationMin: number;
  /** Local times as "HH:MM", or empty when the model did not give one. */
  departTime: string;
  arriveTime: string;
  /** Estimated return-trip price per traveller, in the trip currency. */
  priceMin: number;
  priceMax: number;
  note: string;
}

export interface Airport {
  iata: string;
  name: string;
  city: string;
}

export interface FlightSuggestions {
  origin: Airport;
  destination: Airport;
  departDate: string;
  returnDate: string;
  travellers: { adults: number; children: number; infants: number };
  currency: string;
  options: FlightOption[];
  /** Where to actually book: these searches are pre-filled with the route and the dates. */
  links: { label: string; url: string }[];
  /** Always true here: prices come from a language model, not from an airline. */
  estimated: true;
}

const rawAirport = z.object({
  iata: z.string().trim().length(3).transform((s) => s.toUpperCase()),
  name: z.string().trim().max(120).optional().default(''),
  city: z.string().trim().max(120).optional().default(''),
});

const rawFlights = z.object({
  origin: rawAirport,
  destination: rawAirport,
  options: z.array(z.unknown()).default([]),
});

/**
 * A local time as "HH:MM". The prompt asks the model to leave it EMPTY rather than invent one, so
 * an empty string is a valid answer: anything that is not a time becomes empty instead of making
 * the whole flight invalid.
 */
const hhmm = z
  .string()
  .trim()
  .optional()
  .default('')
  .transform((v) => (/^\d{1,2}:\d{2}$/.test(v) ? v : ''));

const rawOption = z.object({
  airline: z.string().trim().min(2).max(60),
  stops: z.coerce.number().int().min(0).max(4).optional().default(0),
  durationMin: z.coerce.number().min(30).max(3000),
  departTime: hhmm,
  arriveTime: hhmm,
  priceMin: z.coerce.number().min(0).max(100_000),
  priceMax: z.coerce.number().min(0).max(100_000),
  note: z.string().trim().max(200).optional().default(''),
});

function flightPrompt(trip: TripDoc, origin: string): string {
  const t = travellersOf(trip);
  return `You are the flight-research assistant of a trip planner. Answer with a single JSON object, nothing else.

ROUTE
- From: ${origin}
- To: ${trip.destination} (country code ${trip.country})
- Outbound ${day(trip.startDate)}, return ${day(trip.endDate)}
- Travellers: ${t.adults} adult(s), ${t.children} child(ren), ${t.infants} infant(s)
- Prices in ${trip.baseCurrency}

RULES
- Pick the main commercial airport that actually serves each city and give its IATA code. If several serve the destination, pick the busiest for this route.
- Give 3 to 5 options that are REALISTIC for this route and season: airlines that genuinely fly it (direct ones first, then common one-stop connections through their hubs).
- "priceMin" and "priceMax" bound a typical RETURN fare for ONE adult in economy, in ${trip.baseCurrency}, for these dates booked a few weeks ahead. Be honest about the range; do not invent a suspiciously cheap fare.
- "durationMin" is the total travel time in minutes, layovers included. "stops" is 0 for a direct flight.
- "departTime" and "arriveTime" are typical local times as "HH:MM"; leave them empty rather than guessing wildly.
- "note" is one short, useful remark (hub of the connection, baggage not included, seasonal route...).
- If no airline realistically flies this route, return an empty "options" array.

JSON SHAPE
{"origin":{"iata":"","name":"","city":""},"destination":{"iata":"","name":"","city":""},"options":[{"airline":"","stops":0,"durationMin":0,"departTime":"","arriveTime":"","priceMin":0,"priceMax":0,"note":""}]}`;
}

/** Google Flights and Kayak searches pre-filled with the route and the dates. */
function bookingLinks(from: string, to: string, depart: string, back: string, adults: number): { label: string; url: string }[] {
  const q = encodeURIComponent(`Flights from ${from} to ${to} on ${depart} through ${back}`);
  return [
    { label: 'Google Flights', url: `https://www.google.com/travel/flights?q=${q}` },
    { label: 'Kayak', url: `https://www.kayak.com/flights/${from}-${to}/${depart}/${back}?adults=${adults}` },
    { label: 'Skyscanner', url: `https://www.skyscanner.net/transport/flights/${from.toLowerCase()}/${to.toLowerCase()}/${depart.replace(/-/g, '').slice(2)}/${back.replace(/-/g, '').slice(2)}/?adults=${adults}` },
  ];
}

/**
 * Flight ideas for a trip: a language model proposes airlines, times and a price range, and the
 * answer carries search links to the real booking sites. Nothing here is a bookable fare - the
 * client must show the estimate for what it is.
 */
export async function suggestFlights(trip: TripDoc, origin: string): Promise<FlightSuggestions> {
  const t = travellersOf(trip);
  const answer = await completeJson(flightPrompt(trip, origin), [
    { role: 'user', content: `Find flights from ${origin} to ${trip.destination} on ${day(trip.startDate)}, returning ${day(trip.endDate)}.` },
  ], { timeoutMs: 40_000 });
  const parsed = rawFlights.safeParse(parseJson(answer));
  if (!parsed.success) {
    console.warn('[discover] unexpected flight answer:', JSON.stringify(parsed.error.issues.slice(0, 3)), '|', answer.slice(0, 200).replace(/\s+/g, ' '));
    throw new ApiError(502, 'The AI answered in an unexpected format, please try again');
  }

  const options: FlightOption[] = [];
  for (const item of parsed.data.options) {
    const o = rawOption.safeParse(item);
    if (!o.success) continue;
    const min = Math.round(Math.min(o.data.priceMin, o.data.priceMax));
    const max = Math.round(Math.max(o.data.priceMin, o.data.priceMax));
    options.push({ ...o.data, priceMin: min, priceMax: max, durationMin: Math.round(o.data.durationMin) });
    if (options.length >= 6) break;
  }
  options.sort((a, b) => a.priceMin - b.priceMin || a.durationMin - b.durationMin);
  if (options.length === 0) {
    console.warn(`[discover] no usable flight ${origin} -> ${trip.destination}; raw options=${parsed.data.options.length} | answer: ${answer.slice(0, 400).replace(/\s+/g, ' ')}`);
  }

  const from = parsed.data.origin;
  const to = parsed.data.destination;
  return {
    origin: { iata: from.iata, name: from.name, city: from.city || origin },
    destination: { iata: to.iata, name: to.name, city: to.city || trip.destination },
    departDate: day(trip.startDate),
    returnDate: day(trip.endDate),
    travellers: t,
    currency: trip.baseCurrency,
    options,
    links: bookingLinks(from.iata, to.iata, day(trip.startDate), day(trip.endDate), t.adults),
    estimated: true,
  };
}

// ================================================================= hotels
/** Roughly what a night costs: the three bands a traveller can ask for. */
export const PRICE_BANDS = ['budget', 'mid', 'comfort'] as const;
export type PriceBand = (typeof PRICE_BANDS)[number];

export interface HotelSuggestion {
  id: string;
  name: string;
  /** hotel | hostel | guest_house | apartment | motel */
  kind: string;
  address: string;
  stars: number | null;
  website: string;
  phone: string;
  lat: number;
  lng: number;
  /** Distance from the centre of the destination, in km. */
  distanceKm: number;
  /**
   * Estimated price of one night for the whole party, in the trip currency, or null when it was
   * not estimated. OpenStreetMap has no prices: this comes from the AI and is labelled as such.
   */
  pricePerNight: number | null;
  /** Which band that price falls in, null when the stay was not priced. */
  band: PriceBand | null;
}

export interface HotelSuggestions {
  destination: { name: string; lat: number; lng: number };
  radiusKm: number;
  /** The trip's accommodation preference, when it narrowed the search. */
  preferred: string | null;
  /** The price band that was asked for, null when the traveller wanted everything. */
  band: PriceBand | null;
  /** True when the prices on the items were estimated by the AI rather than read from the data. */
  pricesEstimated: boolean;
  items: HotelSuggestion[];
  /** OpenStreetMap has no prices or availability: the client says so. */
  source: 'openstreetmap';
}

const TOURISM_KINDS = ['hotel', 'hostel', 'guest_house', 'apartment', 'motel'] as const;

/** Most stays sent to the AI for pricing in one call: keeps the prompt and the answer small. */
const MAX_PRICED_STAYS = 18;

/** Trip accommodation preference -> the OSM tourism values that match it. */
const PREFERRED_KINDS: Record<string, string[]> = {
  hotel: ['hotel', 'motel'],
  hostel: ['hostel'],
  apartment: ['apartment', 'guest_house'],
};

interface OverpassElement {
  type: string;
  id: number;
  lat?: number;
  lon?: number;
  center?: { lat: number; lon: number };
  tags?: Record<string, string>;
}

function addressOf(tags: Record<string, string>): string {
  const parts = [
    [tags['addr:housenumber'], tags['addr:street']].filter(Boolean).join(' '),
    tags['addr:postcode'],
    tags['addr:city'],
  ].filter((p) => p && p.trim());
  return parts.join(', ');
}

function starsOf(tags: Record<string, string>): number | null {
  const raw = Number.parseInt(tags.stars ?? '', 10);
  return Number.isFinite(raw) && raw >= 1 && raw <= 5 ? raw : null;
}

/** One place to stay, as either source gives it, before it is trimmed and ranked. */
interface RawStay {
  id: string;
  name: string;
  kind: string;
  address: string;
  stars: number | null;
  website: string;
  phone: string;
  lat: number;
  lng: number;
}

/** Places to stay from the Overpass API: a true radius search over every requested kind. */
async function staysFromOverpass(lat: number, lng: number, radiusKm: number, wanted: string[], limit: number): Promise<RawStay[]> {
  const filter = `["tourism"~"^(${wanted.join('|')})$"]["name"]`;
  const around = `(around:${Math.round(radiusKm * 1000)},${lat},${lng})`;
  const query = `[out:json][timeout:10];(node${filter}${around};way${filter}${around};);out center ${limit * 2};`;

  // Kept short on purpose: the public Overpass instances are often at capacity, and the traveller
  // waits for the ANSWER, not for this attempt. Giving up quickly hands over to Nominatim, which
  // has the same data, instead of making a healthy fallback feel like a broken feature.
  const res = await fetch(env.overpassUrl, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded', 'User-Agent': 'TripPlannerAcademicProject/1.0' },
    body: `data=${encodeURIComponent(query)}`,
    signal: AbortSignal.timeout(8_000),
  });
  if (!res.ok) throw new Error(`overpass answered ${res.status}`);
  // Overpass reports most failures with HTTP 200 and an "error" or "remark" field (a banned IP,
  // a timeout, a query it refused): without this check they would look like "no hotel here".
  const payload = (await res.json()) as { elements?: OverpassElement[]; error?: string; remark?: string };
  const complaint = payload.error ?? payload.remark;
  if (complaint) throw new Error(`overpass refused the query: ${complaint.slice(0, 160)}`);

  const stays: RawStay[] = [];
  for (const el of payload.elements ?? []) {
    const elLat = el.lat ?? el.center?.lat;
    const elLng = el.lon ?? el.center?.lon;
    const tags = el.tags ?? {};
    const name = (tags.name ?? '').trim();
    if (!name || elLat === undefined || elLng === undefined) continue;
    stays.push({
      id: `${el.type}/${el.id}`,
      name,
      kind: tags.tourism ?? 'hotel',
      address: addressOf(tags),
      stars: starsOf(tags),
      website: tags.website ?? tags['contact:website'] ?? '',
      phone: tags.phone ?? tags['contact:phone'] ?? '',
      lat: elLat,
      lng: elLng,
    });
  }
  return stays;
}

/**
 * The same OpenStreetMap data through Nominatim, used when Overpass will not answer. Nominatim
 * searches a rectangle rather than a circle and takes one term at a time, so the caller still
 * filters by distance; one request keeps us within its fair-use policy.
 */
async function staysFromNominatim(lat: number, lng: number, radiusKm: number, wanted: string[], limit: number): Promise<RawStay[]> {
  const dLat = radiusKm / 111;
  const dLng = radiusKm / Math.max(0.01, 111 * Math.cos((lat * Math.PI) / 180));
  const viewbox = `${lng - dLng},${lat + dLat},${lng + dLng},${lat - dLat}`;
  const term = (wanted[0] ?? 'hotel').replace('_', ' ');
  const url = `${env.nominatimUrl}/search?format=json&bounded=1&extratags=1&addressdetails=1`
    + `&limit=${Math.min(limit * 2, 50)}&viewbox=${viewbox}&q=${encodeURIComponent(term)}`;

  const res = await fetch(url, {
    headers: { 'User-Agent': 'TripPlannerAcademicProject/1.0', 'Accept-Language': 'en' },
    signal: AbortSignal.timeout(15_000),
  });
  if (!res.ok) throw new Error(`nominatim answered ${res.status}`);
  const rows = (await res.json()) as {
    osm_type?: string; osm_id?: number; name?: string; display_name?: string; type?: string;
    lat?: string; lon?: string; address?: Record<string, string>; extratags?: Record<string, string>;
  }[];

  const stays: RawStay[] = [];
  for (const row of rows) {
    const rowLat = Number(row.lat);
    const rowLng = Number(row.lon);
    const name = (row.name ?? row.display_name?.split(',')[0] ?? '').trim();
    const kind = row.type ?? 'hotel';
    if (!name || !Number.isFinite(rowLat) || !Number.isFinite(rowLng)) continue;
    if (!wanted.includes(kind)) continue; // the free-text search also returns streets and shops
    const tags = row.extratags ?? {};
    const addr = row.address ?? {};
    stays.push({
      id: `${row.osm_type ?? 'node'}/${row.osm_id ?? name}`,
      name,
      kind,
      address: addressOf({
        'addr:housenumber': addr.house_number ?? '',
        'addr:street': addr.road ?? '',
        'addr:postcode': addr.postcode ?? '',
        'addr:city': addr.city ?? addr.town ?? addr.village ?? '',
      }),
      stars: starsOf(tags),
      website: tags.website ?? tags['contact:website'] ?? '',
      phone: tags.phone ?? tags['contact:phone'] ?? '',
      lat: rowLat,
      lng: rowLng,
    });
  }
  return stays;
}

/** Nights the party sleeps at the destination: what a "price per night" is multiplied by. */
export const nightsOf = (trip: TripDoc) =>
  Math.max(1, Math.round((trip.endDate.getTime() - trip.startDate.getTime()) / 86_400_000));

const rawPrice = z.object({
  i: z.coerce.number().int().min(0),
  pricePerNight: z.coerce.number().min(0).max(100_000),
  band: z.string().trim().toLowerCase(),
});

/**
 * Asks the AI what a night costs at each of these real OpenStreetMap stays, and which band that
 * falls in. OSM has no prices at all, so this is the only way to answer "is it cheap?" - and like
 * the flight estimates, the client must show it as an estimate, never as a quoted rate.
 *
 * Stays the model does not price keep `pricePerNight: null` instead of being guessed at.
 */
async function estimatePrices(trip: TripDoc, stays: HotelSuggestion[]): Promise<void> {
  if (stays.length === 0) return;
  const t = travellersOf(trip);
  const list = stays.map((h, i) =>
    `${i}: ${h.name} (${h.kind}${h.stars ? `, ${h.stars} stars` : ''}${h.address ? `, ${h.address}` : ''}, ${h.distanceKm} km from the centre)`).join('\n');

  const system = `You price places to stay for a trip planner. Answer with a single JSON object, nothing else.

STAY
- Destination: ${trip.destination} (country code ${trip.country})
- Dates: ${day(trip.startDate)} to ${day(trip.endDate)} (${nightsOf(trip)} night(s)); season there: ${seasonOf(trip.startDate, trip.country)}
- Party: ${t.adults} adult(s), ${t.children} child(ren), ${t.infants} infant(s) - price the rooms they would actually need
- Currency: ${trip.baseCurrency}

RULES
- For EVERY numbered place below, estimate "pricePerNight": the typical cost of ONE night for the whole party, in ${trip.baseCurrency}, at this destination in this season. Use what you know of the place, its kind and its star rating; a hostel is far cheaper than a 5-star hotel.
- "band" is "budget", "mid" or "comfort", judged against the local market at this destination - not against a global average. A cheap night in Oslo is not a cheap night in Kuta.
- Return one entry per place, keeping its number in "i". Do not invent extra entries.

PLACES
${list}

JSON SHAPE
{"prices":[{"i":0,"pricePerNight":0,"band":"mid"}]}`;

  let answer: string;
  try {
    answer = await completeJson(system, [{ role: 'user', content: `Price these ${stays.length} places to stay in ${trip.destination}.` }], { timeoutMs: 40_000 });
  } catch (err) {
    console.warn('[discover] could not price the stays:', (err as Error).message);
    return; // a list without prices is still useful; the caller just cannot filter by band
  }
  const rows = listUnder(parseJson(answer), 'prices');
  if (rows.length === 0) {
    console.warn('[discover] unexpected price answer:', answer.slice(0, 160).replace(/\s+/g, ' '));
    return;
  }
  for (const row of rows) {
    const price = rawPrice.safeParse(row);
    if (!price.success) continue;
    const stay = stays[price.data.i];
    if (!stay) continue;
    stay.pricePerNight = Math.round(price.data.pricePerNight * 100) / 100;
    stay.band = (PRICE_BANDS as readonly string[]).includes(price.data.band) ? (price.data.band as PriceBand) : null;
  }
}

/**
 * Places to stay around the destination, from OpenStreetMap through the Overpass API (keyless,
 * like the map tiles and the routing). OSM has names, addresses and sometimes a website or a star
 * rating - never a price or an availability, so the client must not promise either.
 */
export async function findHotels(trip: TripDoc, opts: { radiusKm?: number; kind?: string; limit?: number; band?: PriceBand } = {}): Promise<HotelSuggestions> {
  const place = await geocode(`${trip.destination}, ${trip.country}`);
  if (!place) throw new ApiError(502, 'The destination could not be located right now, please try again');

  const radiusKm = Math.min(Math.max(opts.radiusKm ?? 5, 1), 30);
  const limit = Math.min(Math.max(opts.limit ?? 30, 1), 60);
  const preferred = opts.kind ?? trip.preferences?.accommodation ?? null;
  const wanted = (preferred && PREFERRED_KINDS[preferred]) || [...TOURISM_KINDS];
  // Overpass is the better source (radius search, every kind of stay at once) but the public
  // instances are often at capacity or refuse a busy IP. Nominatim carries the same OpenStreetMap
  // data and is far more reliable, so it takes over rather than leaving the traveller with nothing.
  let raw: RawStay[];
  try {
    raw = await staysFromOverpass(place.lat, place.lng, radiusKm, wanted, limit);
  } catch (err) {
    console.warn('[discover] overpass failed, falling back to nominatim:', (err as Error).message);
    raw = await staysFromNominatim(place.lat, place.lng, radiusKm, wanted, limit);
  }

  const seen = new Set<string>();
  const items: HotelSuggestion[] = [];
  for (const stay of raw) {
    const key = stay.name.toLowerCase();
    if (seen.has(key)) continue; // the same hotel mapped as both a node and a building
    seen.add(key);
    const distance = distanceKm(place.lat, place.lng, stay.lat, stay.lng);
    if (distance > radiusKm) continue; // a viewbox is a rectangle; the radius is what we promised
    items.push({
      id: stay.id,
      name: stay.name.slice(0, 120),
      kind: stay.kind,
      address: stay.address.slice(0, 200),
      stars: stay.stars,
      website: stay.website.slice(0, 300),
      phone: stay.phone.slice(0, 40),
      lat: Math.round(stay.lat * 1e6) / 1e6,
      lng: Math.round(stay.lng * 1e6) / 1e6,
      distanceKm: distance,
      pricePerNight: null,
      band: null,
    });
  }
  // the most complete entries first (stars, then a website or an address), then the closest
  const score = (h: HotelSuggestion) => (h.stars ? 2 : 0) + (h.website ? 1 : 0) + (h.address ? 1 : 0);
  items.sort((a, b) => score(b) - score(a) || a.distanceKm - b.distanceKm);

  let shown = items.slice(0, limit);
  if (opts.band) {
    // price a shortlist (one AI call), then keep what fits the band the traveller asked for
    shown = items.slice(0, Math.min(limit, MAX_PRICED_STAYS));
    await estimatePrices(trip, shown);
    const inBand = shown.filter((h) => h.band === opts.band);
    // never answer "nothing": when the band is empty, show the cheapest of what exists instead
    shown = inBand.length > 0 ? inBand : [...shown].sort((a, b) => (a.pricePerNight ?? Infinity) - (b.pricePerNight ?? Infinity)).slice(0, 8);
    shown.sort((a, b) => (a.pricePerNight ?? Infinity) - (b.pricePerNight ?? Infinity));
  }

  return {
    destination: { name: trip.destination, lat: place.lat, lng: place.lng },
    radiusKm,
    preferred: preferred && PREFERRED_KINDS[preferred] ? preferred : null,
    band: opts.band ?? null,
    // true only when prices actually came back: the AI can fail, and the client must not present
    // an unfiltered list as if it had been matched to the price level the traveller asked for
    pricesEstimated: shown.some((h) => h.pricePerNight !== null),
    items: shown,
    source: 'openstreetmap',
  };
}

// ================================================================= what to do, day by day
export interface DayIdea {
  name: string;
  category: (typeof PLACE_CATEGORIES)[number];
  address: string;
  lat: number;
  lng: number;
  durationMin: number;
  estimatedCost: number;
  /** morning | afternoon | evening */
  bestTime: string;
  notes: string;
}

export interface DayIdeas {
  day: number;
  /** The real calendar date of that day, as YYYY-MM-DD. */
  date: string;
  /** One line describing the shape of the day ("Old town and the waterfront"). */
  theme: string;
  items: DayIdea[];
}

export interface DayIdeasResult {
  days: DayIdeas[];
  currency: string;
  /** Suggestions dropped because their coordinates fell outside the destination. */
  dropped: number;
}

const BEST_TIMES = ['morning', 'afternoon', 'evening'];

const rawIdea = z.object({
  name: z.string().trim().min(2).max(120),
  category: z.string().transform((s) => s.trim().toLowerCase()),
  address: z.string().trim().max(300).optional().default(''),
  lat: z.coerce.number().min(-90).max(90),
  lng: z.coerce.number().min(-180).max(180),
  durationMin: z.coerce.number().min(15).max(720).optional().default(90),
  estimatedCost: z.coerce.number().min(0).max(100_000).optional().default(0),
  bestTime: z.string().trim().toLowerCase().optional().default('morning'),
  notes: z.string().trim().max(400).optional().default(''),
});

const rawIdeas = z.object({
  days: z
    .array(z.object({ day: z.coerce.number().int().min(1).max(365), theme: z.string().trim().max(120).optional().default(''), items: z.array(z.unknown()).default([]) }))
    .min(1),
});

function ideasPrompt(trip: TripDoc, days: number, known: string[]): string {
  const p = trip.preferences;
  const t = travellersOf(trip);
  return `You are the activity guide of a trip planner. Say what to do on each day of ONE trip and answer with a single JSON object, nothing else.

TRIP
- Destination: ${trip.destination} (country code ${trip.country})
- Dates: ${day(trip.startDate)} to ${day(trip.endDate)}; cover days 1 to ${days}. Season there: ${seasonOf(trip.startDate, trip.country)}
- Type: ${p?.tripType}; activities the travellers like: ${(p?.activities ?? []).join(', ') || 'none given'}
- Travellers: ${t.adults} adult(s), ${t.children} child(ren), ${t.infants} infant(s)
- Special needs: ${(p?.specialNeeds ?? []).join(', ') || 'none'}
- Costs in ${trip.baseCurrency}
${known.length ? `- Already in the itinerary (do not suggest again): ${known.slice(0, 40).join('; ')}` : ''}

RULES
- Every suggestion is a REAL, existing place in or very near ${trip.destination}, with accurate decimal latitude and longitude (6 decimals) of the place itself.
- 2 to ${MAX_IDEAS_PER_DAY} things to do per day, in a sensible order, close together within the day so the travellers do not cross the city twice.
- Give each day a short "theme" naming the area or the idea of the day.
- Vary the days: do not repeat the same kind of activity every day. Lighter days with children or infants, and match the season (indoor options in bad weather).
- "bestTime" is one of: ${BEST_TIMES.join(', ')}. "category" is one of: ${PLACE_CATEGORIES.join(', ')}.
- "durationMin" is the time spent there in minutes; "estimatedCost" is the cost for the whole group in ${trip.baseCurrency} (0 when free).
- "notes" is one short practical tip: when to go, what to book ahead, what it costs, what to avoid.
- Write everything in English.

JSON SHAPE
{"days":[{"day":1,"theme":"","items":[{"name":"","category":"sight","address":"","lat":0,"lng":0,"durationMin":90,"estimatedCost":0,"bestTime":"morning","notes":""}]}]}`;
}

/**
 * Day-by-day suggestions of what to do at the destination. Unlike the AI plan this only PROPOSES
 * and saves nothing: the client shows the ideas and the traveller adds the ones they like to the
 * itinerary through the usual offline-first place creation.
 */
export async function suggestDayIdeas(trip: TripDoc, knownPlaceNames: string[]): Promise<DayIdeasResult> {
  const tripDays = Math.max(1, Math.round((trip.endDate.getTime() - trip.startDate.getTime()) / 86_400_000) + 1);
  const days = Math.min(tripDays, MAX_IDEA_DAYS);
  const place = await geocode(`${trip.destination}, ${trip.country}`);
  // widen by ~0.3 degree (about 30 km) so suburbs and day trips still pass
  const box = place?.box ? { south: place.box.south - 0.3, north: place.box.north + 0.3, west: place.box.west - 0.3, east: place.box.east + 0.3 } : null;
  const inside = (lat: number, lng: number) => !box || (lat >= box.south && lat <= box.north && lng >= box.west && lng <= box.east);

  const answer = await completeJson(ideasPrompt(trip, days, knownPlaceNames), [
    { role: 'user', content: `What should we do each day in ${trip.destination} over ${days} day(s)?` },
  ], { timeoutMs: 45_000 });
  const parsed = rawIdeas.safeParse(parseJson(answer));
  if (!parsed.success) {
    console.warn('[discover] unexpected ideas answer:', JSON.stringify(parsed.error.issues.slice(0, 3)), '|', answer.slice(0, 200).replace(/\s+/g, ' '));
    throw new ApiError(502, 'The AI answered in an unexpected format, please try again');
  }

  const seen = new Set(knownPlaceNames.map((n) => n.toLowerCase()));
  let dropped = 0;
  const byDay = new Map<number, DayIdeas>();
  for (const d of parsed.data.days) {
    if (d.day > days) continue;
    const entry = byDay.get(d.day) ?? {
      day: d.day,
      date: day(new Date(trip.startDate.getTime() + (d.day - 1) * 86_400_000)),
      theme: d.theme,
      items: [],
    };
    for (const raw of d.items) {
      if (entry.items.length >= MAX_IDEAS_PER_DAY) break;
      const idea = rawIdea.safeParse(raw);
      if (!idea.success) continue;
      const v = idea.data;
      if (seen.has(v.name.toLowerCase())) continue;
      if (!inside(v.lat, v.lng)) {
        dropped++;
        continue;
      }
      seen.add(v.name.toLowerCase());
      entry.items.push({
        name: v.name,
        category: (PLACE_CATEGORIES as readonly string[]).includes(v.category) ? (v.category as DayIdea['category']) : 'sight',
        address: v.address,
        lat: Math.round(v.lat * 1e6) / 1e6,
        lng: Math.round(v.lng * 1e6) / 1e6,
        durationMin: Math.round(v.durationMin),
        estimatedCost: Math.round(v.estimatedCost * 100) / 100,
        bestTime: BEST_TIMES.includes(v.bestTime) ? v.bestTime : 'morning',
        notes: v.notes,
      });
    }
    byDay.set(d.day, entry);
  }
  const result = [...byDay.values()].filter((d) => d.items.length > 0).sort((a, b) => a.day - b.day);
  if (result.length === 0) {
    console.warn(`[discover] no usable idea for "${trip.destination}" (${trip.country}); dropped outside box=${dropped}`);
    throw new ApiError(502, 'The AI could not find things to do for this destination, please try again');
  }
  return { days: result, currency: trip.baseCurrency, dropped };
}

// ================================================================= a place to stay for each day
export interface DayStay {
  day: number;
  /** Calendar date of that day, as YYYY-MM-DD. */
  date: string;
  /** What that day is built around ("Seminyak and the beach"), from the places already planned. */
  area: string;
  /** Whether the itinerary had places that day, or the destination centre was used instead. */
  fromItinerary: boolean;
  stay: HotelSuggestion | null;
  /** One line on why this one: close to the day's places, fits the budget. */
  reason: string;
}

export interface DayStaysResult {
  days: DayStay[];
  band: PriceBand;
  currency: string;
  nights: number;
  /** Always true: the prices are AI estimates over OpenStreetMap places, not quoted rates. */
  pricesEstimated: true;
}

/** Days whose centres are closer than this share one search: a city trip must not re-search per day. */
const SAME_AREA_KM = 3;

const rawPick = z.object({
  day: z.coerce.number().int().min(1).max(365),
  i: z.coerce.number().int().min(0),
  reason: z.string().trim().max(240).optional().default(''),
});

/** Mean position of the places planned on a day. */
function centroid(points: { lat: number; lng: number }[]): { lat: number; lng: number } | null {
  if (points.length === 0) return null;
  const lat = points.reduce((s, p) => s + p.lat, 0) / points.length;
  const lng = points.reduce((s, p) => s + p.lng, 0) / points.length;
  return { lat, lng };
}

/**
 * Picks a place to stay for EVERY day of the trip, near what is planned that day and inside the
 * price band the traveller asked for. Days that stay in the same area share one search, so a city
 * trip does not suggest moving hotel every night - while a road trip gets a stay that follows it.
 *
 * Nothing is saved: the client adds the days it wants, each as a `hotel` place on that day.
 */
export async function suggestDayStays(
  trip: TripDoc,
  places: { name: string; lat: number; lng: number; day: number | null }[],
  band: PriceBand,
  radiusKm = 5,
): Promise<DayStaysResult> {
  const nights = nightsOf(trip);
  const days = Math.min(nights, MAX_IDEA_DAYS);
  const home = await geocode(`${trip.destination}, ${trip.country}`);
  if (!home) throw new ApiError(502, 'The destination could not be located right now, please try again');

  // ---- where each day happens: the places planned that day, or the destination centre
  const byDay = new Map<number, { name: string; lat: number; lng: number }[]>();
  for (const p of places) {
    if (p.day === null || p.day < 1 || p.day > days) continue;
    byDay.set(p.day, [...(byDay.get(p.day) ?? []), p]);
  }
  const anchors = Array.from({ length: days }, (_, k) => {
    const d = k + 1;
    const dayPlaces = byDay.get(d) ?? [];
    const c = centroid(dayPlaces);
    return {
      day: d,
      date: day(new Date(trip.startDate.getTime() + k * 86_400_000)),
      lat: c?.lat ?? home.lat,
      lng: c?.lng ?? home.lng,
      names: dayPlaces.map((p) => p.name),
      fromItinerary: dayPlaces.length > 0,
    };
  });

  // ---- one search per area, not per day
  const areas: { lat: number; lng: number; days: number[]; stays: HotelSuggestion[] }[] = [];
  for (const a of anchors) {
    const near = areas.find((ar) => distanceKm(ar.lat, ar.lng, a.lat, a.lng) <= SAME_AREA_KM);
    if (near) near.days.push(a.day);
    else areas.push({ lat: a.lat, lng: a.lng, days: [a.day], stays: [] });
  }

  const wanted = PREFERRED_KINDS[trip.preferences?.accommodation ?? ''] ?? [...TOURISM_KINDS];
  for (const [index, area] of areas.entries()) {
    // Nominatim asks for at most one request a second, and it is the fallback here
    if (index > 0) await new Promise((r) => setTimeout(r, 1100));
    let raw: RawStay[] = [];
    try {
      raw = await staysFromOverpass(area.lat, area.lng, radiusKm, wanted, 20);
    } catch {
      try {
        raw = await staysFromNominatim(area.lat, area.lng, radiusKm, wanted, 20);
      } catch (err) {
        console.warn('[discover] no stay source for an area:', (err as Error).message);
      }
    }
    const seen = new Set<string>();
    for (const stay of raw) {
      const key = stay.name.toLowerCase();
      if (seen.has(key)) continue;
      seen.add(key);
      area.stays.push({
        id: stay.id,
        name: stay.name.slice(0, 120),
        kind: stay.kind,
        address: stay.address.slice(0, 200),
        stars: stay.stars,
        website: stay.website.slice(0, 300),
        phone: stay.phone.slice(0, 40),
        lat: Math.round(stay.lat * 1e6) / 1e6,
        lng: Math.round(stay.lng * 1e6) / 1e6,
        distanceKm: distanceKm(area.lat, area.lng, stay.lat, stay.lng),
        pricePerNight: null,
        band: null,
      });
      if (area.stays.length >= 12) break;
    }
  }

  // ---- price everything once, then let the model pick per day
  const all = areas.flatMap((a) => a.stays);
  if (all.length === 0) throw new ApiError(502, 'No place to stay was found around this trip, please try a wider search');
  await estimatePrices(trip, all.slice(0, MAX_PRICED_STAYS * 2));

  const numbered = new Map<HotelSuggestion, number>();
  all.forEach((h, i) => numbered.set(h, i));
  const dayLines = anchors.map((a) => {
    const area = areas.find((ar) => ar.days.includes(a.day))!;
    const options = area.stays.map((h) => `${numbered.get(h)}: ${h.name} (${h.kind}${h.stars ? `, ${h.stars} stars` : ''}, ${h.distanceKm} km from that day's places`
      + `${h.pricePerNight !== null ? `, about ${h.pricePerNight} ${trip.baseCurrency} a night, ${h.band ?? 'unrated'}` : ''})`).join('; ');
    return `Day ${a.day} (${a.date}) - ${a.names.length ? `planned: ${a.names.slice(0, 6).join(', ')}` : 'nothing planned yet'}. Options: ${options || 'none'}`;
  }).join(String.fromCharCode(10));

  const system = `You choose where a traveller sleeps on each night of ONE trip. Answer with a single JSON object, nothing else.

TRIP
- Destination: ${trip.destination} (country code ${trip.country}); ${days} day(s) from ${day(trip.startDate)}
- Wanted price level: ${band} (judged locally, at this destination)
- Currency: ${trip.baseCurrency}

RULES
- Choose exactly ONE option for every day listed, by its number.
- Prefer a stay in the "${band}" band. If no option in that band exists for a day, take the closest one in price and say so in the reason.
- Favour a stay close to what is planned that day, so the traveller does not cross the city after dinner.
- KEEP THE SAME STAY on consecutive days unless the day's places are genuinely far away: changing hotel costs a morning. Only move when it clearly saves travel.
- "reason" is one short sentence: why this one for this day.

DAYS AND OPTIONS
${dayLines}

JSON SHAPE
{"picks":[{"day":1,"i":0,"reason":""}]}`;

  let picks = new Map<number, { stay: HotelSuggestion; reason: string }>();
  try {
    const answer = await completeJson(system, [{ role: 'user', content: `Choose where to sleep on each of the ${days} day(s) in ${trip.destination}.` }], { timeoutMs: 45_000 });
    const rows = listUnder(parseJson(answer), 'picks');
    if (rows.length === 0) console.warn('[discover] unexpected day-stay answer:', answer.slice(0, 160).replace(/\s+/g, ' '));
    for (const row of rows) {
      const pick = rawPick.safeParse(row);
      if (!pick.success) continue;
      const stay = all[pick.data.i];
      if (stay) picks.set(pick.data.day, { stay, reason: pick.data.reason });
    }
  } catch (err) {
    console.warn('[discover] could not choose stays per day:', (err as Error).message);
    picks = new Map();
  }

  // ---- a day the model skipped still gets the nearest stay of its area in the right band
  const result: DayStay[] = anchors.map((a) => {
    const chosen = picks.get(a.day);
    if (chosen) return { day: a.day, date: a.date, area: a.names.slice(0, 2).join(', '), fromItinerary: a.fromItinerary, stay: chosen.stay, reason: chosen.reason };
    const area = areas.find((ar) => ar.days.includes(a.day))!;
    const inBand = area.stays.filter((h) => h.band === band);
    const fallback = (inBand.length ? inBand : area.stays).sort((x, y) => x.distanceKm - y.distanceKm)[0] ?? null;
    return {
      day: a.day,
      date: a.date,
      area: a.names.slice(0, 2).join(', '),
      fromItinerary: a.fromItinerary,
      stay: fallback,
      reason: fallback ? 'Closest to that day’s places.' : '',
    };
  });

  return { days: result, band, currency: trip.baseCurrency, nights, pricesEstimated: true };
}
