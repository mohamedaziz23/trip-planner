import { z } from 'zod';
import { geocode } from '../../lib/geo';
import { ApiError } from '../../lib/http';
import { completeJson } from '../../lib/llm';
import { CHECKLIST_CATEGORIES, ChecklistItemModel } from '../checklist/checklist.model';
import { EXPENSE_CATEGORIES } from '../expenses/expense.model';
import { PLACE_CATEGORIES, PlaceModel } from '../places/place.model';
import type { TripDoc } from './trip.model';

/** Longest stretch planned in one call: keeps the answer small enough for a free-tier model. */
const MAX_PLANNED_DAYS = 14;
const MAX_PLACES_PER_DAY = 4;
const MAX_CHECKLIST_ITEMS = 12;

export interface PlanPlace {
  name: string;
  category: (typeof PLACE_CATEGORIES)[number];
  address: string;
  lat: number;
  lng: number;
  durationMin: number;
  estimatedCost: number;
  notes: string;
}

export interface TripPlan {
  /** Itinerary: one entry per planned day, 1-based. */
  days: { day: number; places: PlanPlace[] }[];
  /** Planned spending per expense category, in the trip currency. */
  budgetPlan: Record<string, number>;
  /** Extra packing items specific to the destination (the standard list already exists). */
  checklist: { label: string; category: (typeof CHECKLIST_CATEGORIES)[number] }[];
  /** How many suggested places were dropped because their coordinates were not in the destination. */
  droppedPlaces: number;
}

// ---------------------------------------------------------------- what the model may answer
const rawPlace = z.object({
  name: z.string().trim().min(2).max(120),
  category: z.string().transform((s) => s.trim().toLowerCase()),
  address: z.string().trim().max(300).optional().default(''),
  lat: z.coerce.number().min(-90).max(90),
  lng: z.coerce.number().min(-180).max(180),
  durationMin: z.coerce.number().min(15).max(720).optional().default(90),
  estimatedCost: z.coerce.number().min(0).max(100_000).optional().default(0),
  notes: z.string().trim().max(400).optional().default(''),
});

const rawPlan = z.object({
  days: z.array(z.object({ day: z.coerce.number().int().min(1).max(365), places: z.array(z.unknown()).default([]) })).min(1),
  budget: z.record(z.string(), z.coerce.number().min(0)).default({}),
  checklist: z.array(z.unknown()).default([]),
});

// ---------------------------------------------------------------- geography check
interface Box {
  south: number;
  north: number;
  west: number;
  east: number;
}

/**
 * Bounding box of the destination, widened by ~0.3 degree (about 30 km) for suburbs and day trips.
 * Models are decent with famous landmarks but sometimes invent coordinates: a place outside the box
 * of the destination is dropped instead of showing a pin in the wrong country.
 */
async function destinationBox(query: string): Promise<Box | null> {
  const place = await geocode(query);
  if (!place?.box) return null;
  const b = place.box;
  return { south: b.south - 0.3, north: b.north + 0.3, west: b.west - 0.3, east: b.east + 0.3 };
}

const inside = (box: Box | null, lat: number, lng: number) =>
  !box || (lat >= box.south && lat <= box.north && lng >= box.west && lng <= box.east);

// ---------------------------------------------------------------- prompt
const day = (d: Date) => d.toISOString().slice(0, 10);

/** What the traveller asked for on top of the trip's own preferences. */
export interface PlanOptions {
  /** Free text from the traveller: themes, must-sees, things to avoid. Empty when not given. */
  keywords: string;
  /** Plan as if the itinerary were empty: existing places are neither listed nor filtered out. */
  fresh: boolean;
}

function systemPrompt(trip: TripDoc, days: number, existingPlaces: string[], existingChecklist: string[], keywords: string): string {
  const p = trip.preferences;
  const t = p?.travellers;
  return `You are the planning engine of a trip planner. Propose a realistic plan for ONE trip and answer with a single JSON object, nothing else.

TRIP
- Destination: ${trip.destination} (country code ${trip.country})
- Dates: ${day(trip.startDate)} to ${day(trip.endDate)}; plan days 1 to ${days}
- Budget: ${trip.budget > 0 ? `${trip.budget} ${trip.baseCurrency}` : `not set - estimate a reasonable total in ${trip.baseCurrency}`}
- Type: ${p?.tripType}; activities: ${(p?.activities ?? []).join(', ') || 'none given'}
- Stay: ${p?.accommodation}; transport to the destination: ${p?.transport}
- Travellers: ${t?.adults ?? 1} adult(s), ${t?.children ?? 0} child(ren), ${t?.infants ?? 0} infant(s)
- Special needs: ${(p?.specialNeeds ?? []).join(', ') || 'none'}
${keywords ? `- WHAT THE TRAVELLER ASKED FOR, in their own words (this matters more than the preferences above; honour it in every day of the plan): ${keywords}` : ''}
${existingPlaces.length ? `- Already in the itinerary (do not suggest again): ${existingPlaces.slice(0, 40).join('; ')}` : ''}
${existingChecklist.length ? `- Already in the packing list (do not repeat or rephrase): ${existingChecklist.slice(0, 80).join('; ')}` : ''}

RULES
- Places must be REAL, well-known and located in or very near the destination. Give accurate decimal latitude and longitude (6 decimals) of the place itself.
- 2 to ${MAX_PLACES_PER_DAY} places per day, in a sensible visiting order, geographically close within a day. Lighter days with children or infants. Match the activities and trip type.
- A place name is its usual name, in the local or international spelling (for example "Hagia Sophia").
- "category" is one of: ${PLACE_CATEGORIES.join(', ')}.
- "durationMin" is the time spent there in minutes; "estimatedCost" is the cost for the whole group in ${trip.baseCurrency} (0 when free).
- "budget" splits the total budget in ${trip.baseCurrency} over these categories only: ${EXPENSE_CATEGORIES.join(', ')}. The amounts add up to the total budget and are realistic for the destination, the stay and the number of travellers.
- "checklist" lists up to ${MAX_CHECKLIST_ITEMS} things to pack or prepare that are SPECIFIC to this destination and season (plug adapter, visa or entry document, local dress rules, weather gear, local currency, vaccines). No generic items such as "toothbrush". "category" is one of: ${CHECKLIST_CATEGORIES.join(', ')}.
- Write names, notes and labels in English.

JSON SHAPE
{"days":[{"day":1,"places":[{"name":"","category":"sight","address":"","lat":0,"lng":0,"durationMin":90,"estimatedCost":0,"notes":"one short tip"}]}],"budget":{"accommodation":0,"transport":0,"food":0,"activities":0,"shopping":0,"health":0,"other":0},"checklist":[{"label":"","category":"documents"}]}`;
}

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

// ---------------------------------------------------------------- main entry
/** Asks the model for a plan and returns it after validation. Nothing is saved here. */
export async function generateTripPlan(trip: TripDoc, opts: PlanOptions): Promise<TripPlan> {
  const tripDays = Math.max(1, Math.round((trip.endDate.getTime() - trip.startDate.getTime()) / 86_400_000) + 1);
  const days = Math.min(tripDays, MAX_PLANNED_DAYS);
  const [existing, existingItems, box] = await Promise.all([
    PlaceModel.find({ trip: trip._id }).select('name').lean(),
    ChecklistItemModel.find({ trip: trip._id }).select('label').lean(),
    destinationBox(`${trip.destination}, ${trip.country}`),
  ]);
  // "fresh" means the traveller is about to replace the itinerary, so what is in it now is irrelevant:
  // hiding it from the prompt is what lets a full trip be planned again instead of being all duplicates.
  const existingNames = opts.fresh ? [] : existing.map((p) => p.name);

  const answer = await completeJson(systemPrompt(trip, days, existingNames, existingItems.map((i) => i.label), opts.keywords), [
    {
      role: 'user',
      content: `Plan my trip to ${trip.destination} for ${days} day(s).${opts.keywords ? ` I want it to be about: ${opts.keywords}.` : ''}`,
    },
  ], { timeoutMs: 45_000 });
  const parsed = rawPlan.safeParse(parseJson(answer));
  if (!parsed.success) {
    console.warn('[plan] unexpected answer shape:', JSON.stringify(parsed.error.issues.slice(0, 3)), '| start of answer:', answer.slice(0, 200).replace(/\s+/g, ' '));
    throw new ApiError(502, 'The AI answered in an unexpected format, please try again');
  }

  // ---- itinerary
  const known = new Set(existingNames.map((n) => n.toLowerCase()));
  let dropped = 0;
  let duplicates = 0;
  const byDay = new Map<number, PlanPlace[]>();
  for (const d of parsed.data.days) {
    if (d.day > days) continue;
    const list = byDay.get(d.day) ?? [];
    for (const item of d.places) {
      if (list.length >= MAX_PLACES_PER_DAY) break;
      const place = rawPlace.safeParse(item);
      if (!place.success) continue;
      const v = place.data;
      if (known.has(v.name.toLowerCase())) {
        duplicates++;
        continue;
      }
      if (!inside(box, v.lat, v.lng)) {
        dropped++;
        continue;
      }
      known.add(v.name.toLowerCase());
      list.push({
        name: v.name,
        category: (PLACE_CATEGORIES as readonly string[]).includes(v.category) ? (v.category as PlanPlace['category']) : 'sight',
        address: v.address,
        lat: Math.round(v.lat * 1e6) / 1e6,
        lng: Math.round(v.lng * 1e6) / 1e6,
        durationMin: Math.round(v.durationMin),
        estimatedCost: Math.round(v.estimatedCost * 100) / 100,
        notes: v.notes,
      });
    }
    byDay.set(d.day, list);
  }
  const itinerary = [...byDay.entries()].sort((a, b) => a[0] - b[0]).map(([d, places]) => ({ day: d, places }));
  if (!itinerary.some((d) => d.places.length > 0)) {
    console.warn(`[plan] no usable place for "${trip.destination}" (${trip.country}): days in answer=${parsed.data.days.length}, dropped outside destination box=${dropped}, dropped as duplicates=${duplicates}, box=${JSON.stringify(box)}`);
    // A full itinerary is the usual cause: the model can only answer with the same famous places, and
    // every one of them is already planned. Say that, instead of blaming the AI for a plan it did give.
    if (duplicates > 0 && !opts.fresh) {
      throw new ApiError(
        409,
        'Everything the AI suggested is already in your itinerary. Choose "Replace the itinerary", or add a few keywords to point it somewhere new.',
      );
    }
    throw new ApiError(502, 'The AI could not find places for this destination, please try again');
  }

  // ---- budget: known categories only, scaled so that the total matches the trip budget
  const plan: Record<string, number> = {};
  for (const c of EXPENSE_CATEGORIES) {
    const v = parsed.data.budget[c];
    if (v !== undefined && v > 0) plan[c] = v;
  }
  const sum = Object.values(plan).reduce((s, v) => s + v, 0);
  if (sum > 0 && trip.budget > 0) {
    const k = trip.budget / sum;
    for (const c of Object.keys(plan)) plan[c] = Math.round(plan[c]! * k * 100) / 100;
  } else {
    for (const c of Object.keys(plan)) plan[c] = Math.round(plan[c]! * 100) / 100;
  }

  // ---- checklist: new labels only
  const labels = new Set(existingItems.map((i) => i.label.toLowerCase()));
  const checklist: TripPlan['checklist'] = [];
  for (const raw of parsed.data.checklist) {
    const item = z
      .object({ label: z.string().trim().min(2).max(120), category: z.string().transform((s) => s.trim().toLowerCase()).optional() })
      .safeParse(raw);
    if (!item.success || labels.has(item.data.label.toLowerCase())) continue;
    labels.add(item.data.label.toLowerCase());
    checklist.push({
      label: item.data.label,
      category: (CHECKLIST_CATEGORIES as readonly string[]).includes(item.data.category ?? '')
        ? (item.data.category as TripPlan['checklist'][number]['category'])
        : 'other',
    });
    if (checklist.length >= MAX_CHECKLIST_ITEMS) break;
  }

  return { days: itinerary, budgetPlan: plan, checklist, droppedPlaces: dropped };
}

const countPlaces = (plan: TripPlan) => plan.days.reduce((n, d) => n + d.places.length, 0);

/**
 * Free-tier models sometimes cut their answer short or return an unusable shape. One more try is cheap,
 * so retry once when the answer was unusable or has fewer than one place per planned day.
 * Quota and configuration errors (429, 503) are not retried.
 */
export async function generateTripPlanWithRetry(trip: TripDoc, opts: PlanOptions): Promise<TripPlan> {
  const days = Math.min(Math.max(1, Math.round((trip.endDate.getTime() - trip.startDate.getTime()) / 86_400_000) + 1), MAX_PLANNED_DAYS);
  let first: TripPlan | null = null;
  try {
    first = await generateTripPlan(trip, opts);
    if (countPlaces(first) >= days) return first;
  } catch (err) {
    if (!(err instanceof ApiError) || err.status !== 502) throw err;
  }
  try {
    const second = await generateTripPlan(trip, opts);
    return first && countPlaces(first) > countPlaces(second) ? first : second;
  } catch (err) {
    if (first) return first; // a thin plan is better than an error
    throw err;
  }
}
