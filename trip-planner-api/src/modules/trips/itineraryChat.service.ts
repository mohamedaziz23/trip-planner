import { z } from 'zod';
import { seasonOf } from '../../lib/countries';
import { geocode } from '../../lib/geo';
import { ApiError } from '../../lib/http';
import { completeJson, type LlmMessage } from '../../lib/llm';
import { PLACE_CATEGORIES } from '../places/place.model';
import type { TripDoc } from './trip.model';

/**
 * Talking to the itinerary: the traveller says what they want changed, the model answers with a
 * short sentence and a list of PROPOSED changes. Nothing is applied here and nothing is written -
 * the client shows the proposals, the traveller confirms, and only then do the normal offline-first
 * place writes run. A misread sentence can therefore never quietly rewrite a shared trip.
 */

const day = (d: Date) => d.toISOString().slice(0, 10);
const HHMM = /^([01]\d|2[0-3]):[0-5]\d$/;

/** A place of the trip as the chat needs to see it. */
export interface ChatPlace {
  id: string;
  name: string;
  day: number | null;
  startTime: string | null;
  durationMin: number;
  category: string;
  lat: number;
  lng: number;
}

export type ItineraryAction =
  | { type: 'add'; day: number | null; name: string; category: string; address: string; lat: number; lng: number; durationMin: number; estimatedCost: number; notes: string }
  | { type: 'move'; placeId: string; placeName: string; day: number | null }
  | { type: 'retime'; placeId: string; placeName: string; startTime: string | null; durationMin: number | null }
  | { type: 'remove'; placeId: string; placeName: string };

export interface ItineraryChatAnswer {
  /** One or two sentences for the traveller. */
  reply: string;
  /** What the model proposes doing; empty when it only answered a question. */
  actions: ItineraryAction[];
  /** Proposals dropped because they named a place or a day that does not exist. */
  dropped: number;
}

// ---------------------------------------------------------------- what the model may answer
const rawAction = z.object({
  type: z.string().trim().toLowerCase(),
  i: z.coerce.number().int().min(0).optional(),
  day: z.union([z.coerce.number().int().min(1).max(365), z.null()]).optional(),
  name: z.string().trim().max(120).optional(),
  category: z.string().trim().toLowerCase().optional(),
  address: z.string().trim().max(300).optional(),
  lat: z.coerce.number().min(-90).max(90).optional(),
  lng: z.coerce.number().min(-180).max(180).optional(),
  durationMin: z.coerce.number().min(0).max(1440).optional(),
  estimatedCost: z.coerce.number().min(0).max(100_000).optional(),
  startTime: z.union([z.string().trim(), z.null()]).optional(),
  notes: z.string().trim().max(400).optional(),
});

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
    throw new ApiError(502, 'The assistant answered in an unexpected format, please rephrase');
  }
}

function systemPrompt(trip: TripDoc, days: number, places: ChatPlace[]): string {
  const list = places.length
    ? places
        .map((p, i) => `${i}: ${p.name} - ${p.day ? `day ${p.day}` : 'no day yet'}${p.startTime ? ` at ${p.startTime}` : ''}, ${p.durationMin} min, ${p.category}`)
        .join('\n')
    : '(the itinerary is empty)';

  return `You are the itinerary assistant of a trip planner. The traveller tells you what to change; you answer with a short sentence and the exact changes to make. Answer with a single JSON object, nothing else.

TRIP
- Destination: ${trip.destination} (country code ${trip.country}); season there: ${seasonOf(trip.startDate, trip.country)}
- ${days} day(s), from ${day(trip.startDate)} to ${day(trip.endDate)}. Days are numbered 1 to ${days}.
- Costs in ${trip.baseCurrency}

CURRENT ITINERARY (refer to a place by its number in "i")
${list}

WHAT YOU MAY PROPOSE
- {"type":"move","i":<number>,"day":<1-${days} or null>} - put an existing place on another day (null = unschedule it).
- {"type":"retime","i":<number>,"startTime":"HH:MM" or null,"durationMin":<minutes>} - change when a place starts or how long it lasts.
- {"type":"remove","i":<number>} - take a place out of the itinerary.
- {"type":"add","day":<1-${days} or null>,"name":"","category":"","address":"","lat":0,"lng":0,"durationMin":60,"estimatedCost":0,"notes":""} - add a REAL place that exists at this destination, with accurate decimal latitude and longitude (6 decimals). "category" is one of: ${PLACE_CATEGORIES.join(', ')}.

RULES
- Only propose what the traveller actually asked for. Do not reorganise the rest of the trip.
- Refer to existing places ONLY by their number "i" from the list above. Never invent a number.
- If the traveller just asks a question ("what is on day 2?"), answer it in "reply" and return an empty "actions" list.
- If you cannot tell which place they mean, ask which one in "reply" and return no actions.
- "reply" is one or two short sentences, in English, saying what you are proposing. Do not repeat the JSON in it.

JSON SHAPE
{"reply":"","actions":[]}`;
}

/** Keeps the conversation small and starts it on a user turn, like the trip assistant does. */
function trim(history: LlmMessage[]): LlmMessage[] {
  const recent = history.slice(-12);
  while (recent.length && recent[0]!.role === 'assistant') recent.shift();
  return recent;
}

/**
 * One turn of the itinerary chat. Stateless: the client sends the conversation, the server
 * re-reads the real itinerary every time, so a proposal can only ever name a place that exists.
 */
export async function runItineraryTurn(trip: TripDoc, places: ChatPlace[], history: LlmMessage[]): Promise<ItineraryChatAnswer> {
  const days = Math.max(1, Math.round((trip.endDate.getTime() - trip.startDate.getTime()) / 86_400_000) + 1);
  const messages = trim(history);
  if (messages.length === 0) throw ApiError.badRequest('Say what you would like to change');

  const answer = await completeJson(systemPrompt(trip, days, places), messages, { timeoutMs: 40_000 });
  const parsed = parseJson(answer) as { reply?: unknown; actions?: unknown };
  const reply = typeof parsed.reply === 'string' ? parsed.reply.trim().slice(0, 600) : '';
  const rows = Array.isArray(parsed.actions) ? parsed.actions : [];

  // the destination box, so an added place cannot land in another country
  const home = await geocode(`${trip.destination}, ${trip.country}`);
  const box = home?.box ? { south: home.box.south - 0.3, north: home.box.north + 0.3, west: home.box.west - 0.3, east: home.box.east + 0.3 } : null;
  const inside = (lat: number, lng: number) => !box || (lat >= box.south && lat <= box.north && lng >= box.west && lng <= box.east);

  const actions: ItineraryAction[] = [];
  let dropped = 0;
  for (const row of rows.slice(0, 20)) {
    const a = rawAction.safeParse(row);
    if (!a.success) {
      dropped++;
      continue;
    }
    const v = a.data;
    const target = v.i === undefined ? undefined : places[v.i];

    if (v.type === 'add') {
      if (!v.name || v.lat === undefined || v.lng === undefined || !inside(v.lat, v.lng)) {
        dropped++;
        continue;
      }
      actions.push({
        type: 'add',
        day: v.day === undefined ? null : v.day,
        name: v.name,
        category: (PLACE_CATEGORIES as readonly string[]).includes(v.category ?? '') ? v.category! : 'sight',
        address: v.address ?? '',
        lat: Math.round(v.lat * 1e6) / 1e6,
        lng: Math.round(v.lng * 1e6) / 1e6,
        durationMin: Math.round(v.durationMin ?? 60),
        estimatedCost: Math.round((v.estimatedCost ?? 0) * 100) / 100,
        notes: v.notes ?? '',
      });
      continue;
    }

    // every other action needs an existing place
    if (!target) {
      dropped++;
      continue;
    }
    if (v.type === 'move') {
      const to = v.day === undefined ? null : v.day;
      if (to !== null && to > days) {
        dropped++;
        continue;
      }
      actions.push({ type: 'move', placeId: target.id, placeName: target.name, day: to });
    } else if (v.type === 'retime') {
      const startTime = typeof v.startTime === 'string' && HHMM.test(v.startTime) ? v.startTime : null;
      const durationMin = v.durationMin === undefined ? null : Math.round(v.durationMin);
      if (startTime === null && durationMin === null) {
        dropped++;
        continue;
      }
      actions.push({ type: 'retime', placeId: target.id, placeName: target.name, startTime, durationMin });
    } else if (v.type === 'remove') {
      actions.push({ type: 'remove', placeId: target.id, placeName: target.name });
    } else {
      dropped++;
    }
  }

  if (!reply && actions.length === 0) throw new ApiError(502, 'The assistant could not answer that, please rephrase');
  return { reply: reply || 'Here is what I would change.', actions, dropped };
}
