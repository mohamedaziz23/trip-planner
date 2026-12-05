import { Router } from 'express';
import { send } from '../../lib/http';
import { requireAuth } from '../../middleware/auth';
import { aiLimiter } from '../../middleware/rateLimit';
import { loadTripForMember } from '../../middleware/tripAccess';
import { aiEnabled } from '../../lib/llm';
import { ApiError } from '../../lib/http';
import { generateTripPlanWithRetry } from './plan.service';

const router = Router();

/**
 * AI plan for an existing trip: itinerary day by day, planned budget per category and destination-specific
 * packing items. It only PROPOSES (nothing is saved here): the client saves what it receives through the usual
 * place / checklist / trip endpoints, so everything stays editable and works with the offline queue.
 */
router.post('/trips/:tripId/ai/plan', requireAuth, aiLimiter, async (req, res) => {
  if (!aiEnabled) throw new ApiError(503, 'The AI assistant is not configured on this server');
  const trip = await loadTripForMember(req);
  send(res, await generateTripPlanWithRetry(trip));
});

export default router;
