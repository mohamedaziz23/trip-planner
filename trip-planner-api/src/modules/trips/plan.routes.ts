import { Router } from 'express';
import { z } from 'zod';
import { send } from '../../lib/http';
import { body } from '../../lib/validate';
import { requireAuth } from '../../middleware/auth';
import { aiLimiter } from '../../middleware/rateLimit';
import { loadTripForMember } from '../../middleware/tripAccess';
import { aiEnabled } from '../../lib/llm';
import { ApiError } from '../../lib/http';
import { generateTripPlanWithRetry } from './plan.service';

const router = Router();

/**
 * What the traveller asks for when planning. Both are optional, so the old body-less call still works.
 * `fresh` is what the client sends when it is about to REPLACE the itinerary: the plan is then made as
 * if the trip were empty, which is the only way to re-plan a trip that is already full.
 */
const planBody = z.object({
  keywords: z.string().trim().max(400).optional().default(''),
  fresh: z.coerce.boolean().optional().default(false),
});

/**
 * AI plan for an existing trip: itinerary day by day, planned budget per category and destination-specific
 * packing items. It only PROPOSES (nothing is saved here): the client saves what it receives through the usual
 * place / checklist / trip endpoints, so everything stays editable and works with the offline queue. Deleting
 * the places being replaced is the client's job too, for the same reason.
 */
router.post('/trips/:tripId/ai/plan', requireAuth, aiLimiter, async (req, res) => {
  if (!aiEnabled) throw new ApiError(503, 'The AI assistant is not configured on this server');
  const options = body(req, planBody);
  const trip = await loadTripForMember(req);
  send(res, await generateTripPlanWithRetry(trip, options));
});

export default router;
