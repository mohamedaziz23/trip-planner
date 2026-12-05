import { Router } from 'express';
import { z } from 'zod';
import { withTransaction } from '../../config/db';
import { ApiError, created, paginated, send } from '../../lib/http';
import { assertNotStale } from '../../lib/sync';
import { imageUpload, storeImage } from '../../lib/upload';
import { assertObjectId, body, clientUpdatedAt, escapeRegex, listQuery, objectId, query, toSort } from '../../lib/validate';
import { currentUser, requireAuth } from '../../middleware/auth';
import { sendMail } from '../../lib/mailer';
import { exportMailLimiter, inviteLimiter } from '../../middleware/rateLimit';
import { isOwner, loadTripForMember, loadTripForOwner } from '../../middleware/tripAccess';
import { UserModel } from '../users/user.model';
import { PlaceModel } from '../places/place.model';
import { EXPENSE_CATEGORIES, ExpenseModel } from '../expenses/expense.model';
import { ChecklistItemModel } from '../checklist/checklist.model';
import { JournalEntryModel } from '../journal/journal.model';
import { syncChecklist } from '../checklist/generator';
import { ACCOMMODATIONS, ACTIVITIES, SPECIAL_NEEDS, TRANSPORTS, TRIP_TYPES, TripModel, type TripDoc } from './trip.model';
import { TripInvitationModel } from './invitation.model';
import { sendTripInvitation } from './invitation.service';
import { TRIP_POPULATE, deleteTripCascade } from './trip.service';
import { PassThrough } from 'node:stream';
import { exportFilename, renderTripPdf } from '../users/export.service';

const router = Router();

const preferencesSchema = z.object({
  tripType: z.enum(TRIP_TYPES),
  activities: z.array(z.enum(ACTIVITIES)).default([]),
  accommodation: z.enum(ACCOMMODATIONS),
  transport: z.enum(TRANSPORTS),
  travellers: z.object({
    adults: z.number().int().min(0).max(50),
    children: z.number().int().min(0).max(50),
    infants: z.number().int().min(0).max(50),
  }),
  specialNeeds: z.array(z.enum(SPECIAL_NEEDS)).default([]),
});

const tripFields = {
  title: z.string().trim().min(2).max(120),
  destination: z.string().trim().min(2).max(120),
  country: z.string().length(2).toUpperCase(),
  startDate: z.coerce.date(),
  endDate: z.coerce.date(),
  budget: z.number().min(0).max(10_000_000),
  baseCurrency: z.string().length(3).toUpperCase(),
  preferences: preferencesSchema,
  // planned spending per expense category (from the AI plan)
  budgetPlan: z.partialRecord(z.enum(EXPENSE_CATEGORIES), z.number().min(0).max(10_000_000)).optional(),
};

const createSchema = z
  .object({ _id: objectId.optional(), ...tripFields, budget: tripFields.budget.default(0) })
  .refine((t) => t.endDate >= t.startDate, { message: 'End date must be on or after the start date', path: ['endDate'] });

const updateSchema = z
  .object({ ...tripFields, clientUpdatedAt })
  .partial()
  .refine((t) => !t.startDate || !t.endDate || t.endDate >= t.startDate, {
    message: 'End date must be on or after the start date',
    path: ['endDate'],
  });

async function ownerHomeCountry(trip: TripDoc) {
  const owner = await UserModel.findById(trip.owner).select('homeCountry').lean();
  return owner?.homeCountry ?? null;
}

async function tripJson(trip: TripDoc) {
  await trip.populate(TRIP_POPULATE);
  return trip.toJSON();
}

// ---------------------------------------------------------------- authenticated
router.use('/trips', requireAuth);

router.get('/trips', async (req, res) => {
  const { page, limit, q, sort } = query(req, listQuery);
  const filter: Record<string, unknown> = { 'members.user': currentUser(req).id };
  if (q) {
    const rx = new RegExp(escapeRegex(q), 'i');
    filter.$or = [{ title: rx }, { destination: rx }];
  }
  const [items, total] = await Promise.all([
    TripModel.find(filter)
      .sort(toSort(sort, ['startDate', 'createdAt', 'updatedAt', 'title'], { startDate: -1 }))
      .skip((page - 1) * limit)
      .limit(limit)
      .populate(TRIP_POPULATE),
    TripModel.countDocuments(filter),
  ]);
  send(res, paginated(items.map((t) => t.toJSON()), page, limit, total));
});

router.post('/trips', async (req, res) => {
  const input = body(req, createSchema);
  const userId = currentUser(req).id;

  // Idempotent replay from the offline queue: the client chose the id.
  if (input._id) {
    const existing = await TripModel.findById(input._id);
    if (existing) {
      if (!existing.members.some((m) => m.user.toString() === userId)) throw ApiError.conflict('Id already in use');
      return send(res, await tripJson(existing), 'Trip already exists');
    }
  }

  const me = await UserModel.findById(userId).select('homeCountry');
  const trip = await withTransaction(async (session) => {
    const doc = new TripModel({ ...input, owner: userId, members: [{ user: userId, role: 'owner' }] });
    await doc.save(session ? { session } : {});
    await syncChecklist(doc, me?.homeCountry, session);
    return doc;
  });
  created(res, await tripJson(trip), 'Trip created and checklist generated');
});

router.get('/trips/:tripId', async (req, res) => {
  const trip = await loadTripForMember(req);
  send(res, await tripJson(trip));
});

/** Trip plus all its children in one response - used to make a trip readable offline. */
router.get('/trips/:tripId/full', async (req, res) => {
  const trip = await loadTripForMember(req);
  const [places, expenses, checklist, journal] = await Promise.all([
    PlaceModel.find({ trip: trip._id }).sort({ day: 1, order: 1 }).lean(),
    ExpenseModel.find({ trip: trip._id }).sort({ date: -1 }).populate('paidBy', 'name').lean(),
    ChecklistItemModel.find({ trip: trip._id }).sort({ category: 1, label: 1 }).lean(),
    JournalEntryModel.find({ trip: trip._id }).sort({ date: -1 }).populate('author', 'name avatarUrl').lean(),
  ]);
  send(res, { trip: await tripJson(trip), places, expenses, checklist, journal });
});

router.patch('/trips/:tripId', async (req, res) => {
  const trip = await loadTripForMember(req);
  const { clientUpdatedAt: at, ...input } = body(req, updateSchema);
  assertNotStale(trip, at);

  const start = input.startDate ?? trip.startDate;
  const end = input.endDate ?? trip.endDate;
  if (end < start) throw ApiError.badRequest('End date must be on or after the start date', [
    { path: 'endDate', message: 'End date must be on or after the start date' },
  ]);

  const affectsChecklist = Boolean(input.preferences || input.startDate || input.endDate || input.country);
  trip.set(input);
  await trip.save();
  let checklist = null;
  if (affectsChecklist) checklist = await syncChecklist(trip, await ownerHomeCountry(trip));
  send(res, { ...(await tripJson(trip)), checklistSync: checklist && { added: checklist.added, updated: checklist.updated, removed: checklist.removed } }, 'Trip updated');
});

router.delete('/trips/:tripId', async (req, res) => {
  const trip = await loadTripForOwner(req);
  await withTransaction((session) => deleteTripCascade(trip._id, session));
  send(res, { _id: trip._id }, 'Trip and all its content deleted');
});

router.post('/trips/:tripId/cover', imageUpload.single('cover'), async (req, res) => {
  const trip = await loadTripForMember(req);
  if (!req.file) throw ApiError.badRequest('An image file named "cover" is required');
  trip.coverUrl = await storeImage(req.file, 'covers');
  await trip.save();
  send(res, await tripJson(trip), 'Cover updated');
});

// ---------------------------------------------------------------- members
/**
 * Owner invites someone by email. An existing account joins right away; an
 * email with no account gets an invitation link to sign up and join.
 */
router.post('/trips/:tripId/members', inviteLimiter, async (req, res) => {
  const trip = await loadTripForOwner(req);
  const { email } = body(req, z.object({ email: z.email().toLowerCase() }));
  const invitee = await UserModel.findOne({ email }).select('_id isActive');
  if (invitee && !invitee.isActive) throw ApiError.conflict('This account has been deactivated');
  if (!invitee) {
    await sendTripInvitation(trip, currentUser(req).id, email);
    return send(res, await tripJson(trip), `No account uses ${email} yet - an invitation email was sent`);
  }
  if (trip.members.some((m) => m.user.toString() === invitee._id.toString())) {
    throw ApiError.conflict('This person is already a participant');
  }
  trip.members.push({ user: invitee._id, role: 'editor', joinedAt: new Date() });
  await trip.save();
  await TripInvitationModel.deleteOne({ trip: trip._id, email });
  send(res, await tripJson(trip), 'Participant added');
});

/** Owner removes a participant, or a participant leaves the trip. */
router.delete('/trips/:tripId/members/:userId', async (req, res) => {
  const trip = await loadTripForMember(req);
  const me = currentUser(req).id;
  const target = assertObjectId(req.params.userId as string, 'user');
  if (target !== me && !isOwner(trip, me)) throw ApiError.forbidden('Only the trip owner can remove participants');
  if (target === trip.owner.toString()) throw ApiError.badRequest('The owner cannot leave their own trip - delete it instead');
  trip.members = trip.members.filter((m) => m.user.toString() !== target) as typeof trip.members;
  await trip.save();
  send(res, await tripJson(trip), target === me ? 'You left the trip' : 'Participant removed');
});

// ---------------------------------------------------------------- export by email
// (share links and the PDF download live in users/sharing.routes.ts)

/** Renders the itinerary PDF into memory so it can be attached to an email. */
async function renderPdfBuffer(trip: TripDoc, places: Parameters<typeof renderTripPdf>[1]): Promise<Buffer> {
  const sink = new PassThrough();
  const chunks: Buffer[] = [];
  sink.on('data', (chunk: Buffer) => chunks.push(chunk));
  const ended = new Promise<void>((resolve, reject) => {
    sink.on('end', resolve);
    sink.on('error', reject);
  });
  await renderTripPdf(trip, places, sink, { publicView: false });
  await ended;
  return Buffer.concat(chunks);
}

/** Emails the itinerary PDF to the logged-in user's own address (never to anyone else). */
router.post('/trips/:tripId/export/email', exportMailLimiter, async (req, res) => {
  const trip = await loadTripForMember(req);
  const me = await UserModel.findById(currentUser(req).id).select('name email').lean();
  if (!me) throw ApiError.unauthorized();
  const places = await PlaceModel.find({ trip: trip._id }).sort({ day: 1, order: 1 }).lean();
  await trip.populate(TRIP_POPULATE);
  const pdf = await renderPdfBuffer(trip, places);
  const text = [
    `Hello ${me.name},`,
    ``,
    `Here is the itinerary of "${trip.title}" (${trip.destination}, ${trip.startDate.toISOString().slice(0, 10)} to ${trip.endDate.toISOString().slice(0, 10)}) as a PDF, as you requested.`,
    ``,
    `Trip Planner`,
  ].join('\n');
  try {
    await sendMail(me.email, `Your itinerary: ${trip.title}`, text, [{ filename: exportFilename(trip), content: pdf, contentType: 'application/pdf' }]);
  } catch (err) {
    console.error('[export] email could not be sent', err);
    throw new ApiError(502, 'The email could not be sent - the PDF can still be downloaded');
  }
  send(res, { sentTo: me.email }, `PDF sent to ${me.email}`);
});

export default router;
