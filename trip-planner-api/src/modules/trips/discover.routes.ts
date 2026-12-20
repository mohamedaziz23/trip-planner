import { Router } from 'express';
import { z } from 'zod';
import { ApiError, send } from '../../lib/http';
import { aiEnabled } from '../../lib/llm';
import { body, query } from '../../lib/validate';
import { requireAuth } from '../../middleware/auth';
import { aiLimiter, discoverLimiter } from '../../middleware/rateLimit';
import { loadTripForMember } from '../../middleware/tripAccess';
import { PlaceModel } from '../places/place.model';
import { PRICE_BANDS, findHotels, suggestDayIdeas, suggestDayStays, suggestFlights } from './discover.service';

const router = Router();

/**
 * Discover what surrounds a chosen destination: flights to get there, places to stay and what to
 * do day by day. Everything here only PROPOSES - nothing is saved - so the client can show the
 * suggestions and let the traveller add the ones they want through the usual endpoints.
 */

const flightBody = z.object({ origin: z.string().trim().min(2).max(120) });

/** Flight ideas from a departure city. AI estimates plus links to the real booking sites. */
router.post('/trips/:tripId/discover/flights', requireAuth, aiLimiter, async (req, res) => {
  if (!aiEnabled) throw new ApiError(503, 'The AI assistant is not configured on this server');
  const trip = await loadTripForMember(req);
  const { origin } = body(req, flightBody);
  send(res, await suggestFlights(trip, origin));
});

const hotelQuery = z.object({
  radiusKm: z.coerce.number().min(1).max(30).optional(),
  kind: z.enum(['hotel', 'hostel', 'apartment']).optional(),
  limit: z.coerce.number().int().min(1).max(60).optional(),
  // asking for a price level costs one AI call: OpenStreetMap itself has no prices
  band: z.enum(PRICE_BANDS).optional(),
});

/** Places to stay around the destination, from OpenStreetMap. No prices: OSM has none. */
router.get('/trips/:tripId/discover/hotels', requireAuth, discoverLimiter, async (req, res) => {
  const trip = await loadTripForMember(req);
  const opts = query(req, hotelQuery);
  if (opts.band && !aiEnabled) throw new ApiError(503, 'Prices need the AI, which is not configured on this server');
  send(res, await findHotels(trip, opts));
});

const dayStayBody = z.object({
  band: z.enum(PRICE_BANDS),
  radiusKm: z.coerce.number().min(1).max(30).optional(),
});

/**
 * A place to sleep for every day of the trip: near what is planned that day and in the price band
 * asked for. Prices are AI estimates over real OpenStreetMap places - never a quoted rate.
 */
router.post('/trips/:tripId/discover/stays-by-day', requireAuth, aiLimiter, async (req, res) => {
  if (!aiEnabled) throw new ApiError(503, 'The AI assistant is not configured on this server');
  const trip = await loadTripForMember(req);
  const { band, radiusKm } = body(req, dayStayBody);
  const places = await PlaceModel.find({ trip: trip._id }).select('name lat lng day').lean();
  send(res, await suggestDayStays(trip, places.map((p) => ({ name: p.name, lat: p.lat, lng: p.lng, day: p.day ?? null })), band, radiusKm));
});

/** What to do on each day of the trip. Proposals only; the client adds what the traveller picks. */
router.post('/trips/:tripId/discover/activities', requireAuth, aiLimiter, async (req, res) => {
  if (!aiEnabled) throw new ApiError(503, 'The AI assistant is not configured on this server');
  const trip = await loadTripForMember(req);
  const known = await PlaceModel.find({ trip: trip._id }).select('name').lean();
  send(res, await suggestDayIdeas(trip, known.map((p) => p.name)));
});

export default router;
