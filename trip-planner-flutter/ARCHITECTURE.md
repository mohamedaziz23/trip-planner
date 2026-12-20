# Trip Planner - Flutter client: architecture

Flutter (Android, iOS, web) client of the **same Express API** as the PWA (`../trip-planner-api`). Same modules, same offline-first idea: every write goes to a local database first, then to a queue (outbox) replayed against the API.

## Stack

| Need | Package |
|---|---|
| UI | `material_ui` (Flutter 3.50 moved Material there: **never** import `package:flutter/material.dart`, it is deprecated) |
| State | `flutter_riverpod` 3 (`Notifier`, `AsyncNotifier`, `FutureProvider`, `StreamProvider`; no `StateProvider` / `StateNotifierProvider`) |
| Navigation | `go_router` 18 (`lib/core/router/app_router.dart`) |
| HTTP | `dio` (`ApiClient`) |
| Local database (offline) | `hive_ce` (JSON documents) |
| Session storage | `flutter_secure_storage` (refresh token) |
| Connectivity | `connectivity_plus` |
| Map | `flutter_map` + `latlong2` (OpenStreetMap tiles, no API key) |
| Charts | `fl_chart` |
| Media | `image_picker`, `geolocator`, `path_provider`, `open_filex`, `share_plus`, `url_launcher` |

## Layout

```
lib/
  main.dart, app.dart          startup (config, local DB, ProviderScope), MaterialApp.router, sync start
  core/
    config/app_config.dart     API base URL (default 10.0.2.2:4000 on Android emulator, localhost elsewhere)
    api/                       ApiClient (envelope, 401 -> refresh -> replay), ApiException/NetworkException, SessionStore
    auth/auth_controller.dart  authProvider (login, register, logout, restore), apiClientProvider
    db/local_db.dart           LocalDb: JSON docs per Entity + outbox + meta
    sync/sync_engine.dart      syncProvider: createDoc/updateDoc/deleteDoc, flushOutbox, pullTrip(s), rates
    data/data_providers.dart   live views of the local DB (tripsProvider, placesProvider...)
    models/                    AppUser, UserRef, Trip, TripMember, TripPreferences, Place, Expense, ChecklistItem, JournalEntry, DayRoute
    util/                      json readers, format helpers, constants (enums, countries, currencies), objectId()
    ui/                        theme, toast(), widgets (LoadingBlock, EmptyState, SectionCard, UserAvatar, confirmDialog, showFormSheet...)
    router/app_router.dart     all routes + auth redirect
  features/<module>/           one folder per module (screens + widgets of that module only)
```

## Offline-first data flow (the heart of the app)

Reading: UI -> `ref.watch(placesProvider(tripId))` (a `StreamProvider` over the local DB). Never call the API to display trip data.

Writing (places, expenses, checklist, journal, trip): through `ref.read(syncProvider.notifier)`:

```dart
final sync = ref.read(syncProvider.notifier);
final id = objectId();                                   // final id, generated on the device
await sync.createDoc(Entity.places, trip.id, {'_id': id, 'trip': trip.id, ...payload}, payload);
await sync.updateDoc(Entity.places, trip.id, place.id, {'day': 2, 'order': 0});
await sync.deleteDoc(Entity.places, trip.id, place.id);
```

- `createDoc(entity, tripId, localDoc, payload)`: `localDoc` is what the UI shows immediately (must contain `_id`, `trip`, and any display field such as a populated `author` / `paidBy`), `payload` is exactly what the API's POST accepts (the engine adds `_id`).
- `updateDoc(entity, tripId, id, changes, {localExtra})`: `changes` are the PATCH fields; `localExtra` is merged locally only.
- The outbox is replayed in order (on reconnect, every 15 s, on resume). A `409` keeps the server copy and shows a notice.
- `Entity` -> endpoint: `places`, `expenses`, `checklist`, `journal` live under `/trips/:tripId/<entity>`.
- Online-only actions (invite, share link, cover upload, forum, admin, AI, the Explore tab...) call `ref.read(apiClientProvider)` directly, disable themselves when `ref.watch(onlineProvider)` is false, and show `errorMessage(e)` through `toast(..., error: true)`.
- `features/discover/` (Explore tab) is the pure form of that rule: flights, places to stay and day-by-day ideas are facts about the outside world, not trip data, so they are read online into `FutureProvider.family` (kept for the session with `ref.keepAlive()`, since an AI call is slow and Overpass is a shared free service) and never written to the local DB. Only what the traveller picks becomes a place, through the usual `createDoc`.

Calling the API directly:

```dart
final api = ref.read(apiClientProvider);
final data = await api.get('/trips/$id/route', query: {'day': 1});      // returns the envelope `data`
final res = await api.request('POST', '/x', body: {...});                // returns ApiResult(data, message)
await api.post('/forum/posts', body: {...});  await api.patch(...);  await api.delete(...);
final urls = await api.uploadImages(files, folder: 'journal');            // List<String>
```

Errors: `ApiException` (status, message, `fieldError('email')`, `data`) or `NetworkException` (offline). `errorMessage(e)` gives a user-facing string. Public endpoints: pass `auth: false`; endpoints that behave differently for logged-in users but are readable by anyone (forum): `optionalAuth: true`.

## Two designs (web vs mobile)

`lib/core/ui/responsive.dart` decides: `isWebLayout(context)` = `kIsWeb && width >= 640` (Tailwind `sm`), `isDesktopLayout(context)` = `kIsWeb && width >= 1024` (`lg`). Browser = the old PWA layout (landing page, top bar `home/web_header.dart`, `PageContainer` max 1152, grids, centered dialogs through `showFormSheet`); Android/iOS = bottom navigation (`home/home_shell.dart`), full-screen pages, FABs, bottom sheets. Every screen has one data path and two layouts; never fork behaviour, only layout. Routes are nested (`/trips`, `/trips/new`, `/trips/:id`, `/forum/...`, `/profile`, `/admin`) inside one `StatefulShellRoute`, so the shell supplies the top bar (web) or bottom bar (mobile).

## Conventions

- Dates are UTC calendar days (`formatDate`, `toDateInput`, `parseDateInput`); trips/days use `tripDays`, `dayDate`.
- Colours/styles come from `core/ui/theme.dart` (`brand`, `brandLight`, `muted`, `line`, `danger`...). Use `Color.withValues(alpha: x)` (not `withOpacity`).
- Trip tabs (`ItineraryTab`, `BudgetTab`, `ChecklistTab`, `JournalTab`) receive `Trip trip` and are plain widgets inside a `TabBarView`; wrap in `Scaffold(backgroundColor: Colors.transparent, floatingActionButton: ...)` if a FAB is needed.
- Forms that need many fields open in `showFormSheet(context, title:, builder:)`.
- Responsive: phones first, but keep content centered with a max width (~720) for tablets / web.
- Accessibility: tooltips on icon buttons, `Semantics` labels where an icon is the only content.
- `flutter analyze lib/features/<module>` must report no errors or warnings.

## Running

```
flutter pub get
flutter run -d chrome --web-port 5000            # web (the API allows http://localhost:5000)
flutter run                                      # Android emulator (API at 10.0.2.2:4000)
flutter run --dart-define=API_URL=http://192.168.1.20:4000   # real phone on the same Wi-Fi
flutter build apk
```

The API URL can also be changed in the app (login screen, "Server").
