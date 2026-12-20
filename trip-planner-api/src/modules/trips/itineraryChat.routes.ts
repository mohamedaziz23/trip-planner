import { Router } from 'express';
import { z } from 'zod';
import { ApiError, send } from '../../lib/http';
import { aiEnabled } from '../../lib/llm';
import { body } from '../../lib/validate';
import { requireAuth } from '../../middleware/auth';
import { aiLimiter } from '../../middleware/rateLimit';
import { loadTripForMember } from '../../middleware/tripAccess';
import { PlaceModel } from '../places/place.model';
import { runItineraryTurn } from './itineraryChat.service';

const router = Router();

const chatBody = z.object({
  messages: z
    .array(z.object({ role: z.enum(['user', 'assistant']), content: z.string().trim().min(1).max(1000) }))
    .min(1)
    .max(24),
});

/**
 * One turn of the itinerary chat. Stateless: the client sends the conversation and gets back a
 * sentence plus PROPOSED changes. Nothing is saved here - the traveller confirms in the app and
 * the usual place endpoints do the writing, so the offline queue and last-write-wins still apply.
 */
router.post('/trips/:tripId/ai/itinerary-chat', requireAuth, aiLimiter, async (req, res) => {
  if (!aiEnabled) throw new ApiError(503, 'The AI assistant is not configured on this server');
  const trip = await loadTripForMember(req);
  const { messages } = body(req, chatBody);
  const places = await PlaceModel.find({ trip: trip._id }).select('name day startTime durationMin category lat lng').sort({ day: 1, order: 1 }).lean();
  send(
    res,
    await runItineraryTurn(
      trip,
      places.map((p) => ({
        id: p._id.toString(),
        name: p.name,
        day: p.day ?? null,
        startTime: p.startTime ?? null,
        durationMin: p.durationMin ?? 60,
        category: p.category ?? 'sight',
        lat: p.lat,
        lng: p.lng,
      })),
      messages,
    ),
  );
});

export default router;
