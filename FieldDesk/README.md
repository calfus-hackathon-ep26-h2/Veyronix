> Mobile · Technician experience, field evidence, photos and voice notes

# HoldMyScope (Flutter)

Every promise. Every penny. Every proof. This is a working mobile app with sample data and no backend yet.

## Run it

Built and tested with Flutter 3.50.1. iOS needs 15.0 or newer (the PDF viewer, pdfrx, requires it).

```bash
cd holdmyscope
flutter create . --org co.holdmyscope --project-name holdmyscope   # generates android/ ios/ web/ folders
flutter pub get
flutter run
```

Checks:

```bash
dart format .
flutter analyze
flutter test                                   # unit, widget and the end-to-end flow
flutter test integration_test -d <device>      # the same flow on a device or emulator
```

`flutter create .` only adds the platform folders. It keeps the existing `lib/` and `pubspec.yaml`.

## What's inside

Sign in with your phone number. The demo number is **+91 98200 11223** and every number gets the code **123456** (both screens have a link that fills them in). A new number sets up a profile and an organization, and can join the sample room with invite code **NW-2417**.

The bottom bar has five tabs, like the prototype: **Home, Chats, Holds, Meetings, Settings**. The app opens on Chats. Every tab has the same header: HoldMyScope overline, the tab title, the notification bell with its unread count, the Personal Assistant and your profile.

| Area | What it does |
|---|---|
| **Sign-in & onboarding** | Phone number → 6-digit SMS code → secure sign-in checklist, using OIDC authorization code + PKCE (S256, state check, single-use codes, 5 tries, 5-minute codes, 30 s resend). New numbers add a name, then create an organization or join by invite code. Session is kept in the device keychain, refreshed automatically, and wiped on sign-out. If it expires mid-task you confirm a new code without losing your place |
| **Home** | Recent workspaces, things that need your action, pending approvals, unread messages, upcoming deadlines, AI alerts, meetings, and the Personal Assistant |
| **Chats** | One group chat per contract room, WhatsApp style, with search. **New contract room** starts with the contract (required, any format: PDF, Word, photo of the signed pages, scan, up to 50 MB), then the other organization and its people, then name, type and hourly rate. Clauses and the client are read from PDF and text files on the device |
| **Workspace** | Overview (organizations, participants, invite), Chat, Contracts (several per workspace), Files, Meetings, Tasks, Approvals, Invoices, Activity (search), AI suggestions |
| **Group chat** | Realtime transport (WebSocket or on-device demo), replies, threads, photos and documents with previews, sent/delivered/read per person, typing, paging through history, search, edit (15 min, own messages) and delete (own, or any as admin) with history kept. Messages that are evidence for a hold are locked. Group Manager answers are drawn differently from people and list their evidence; scope checks link to the signed clause |
| **Contracts & documents** | Upload a PDF (text is extracted on the device into clauses, parties, responsibilities and deadlines, labelled as automatic extraction), PDF viewer, version history, word-level comparison between any two versions, clause pages with amendment diffs and related chat/tasks/holds, AI summary. Signed text and AI interpretation are always in separate, labelled boxes. Files can be shared with everyone, your organization only, or named people; signed originals are visible to every party and their access can't be changed |
| **AI assistants** | Group Manager (this workspace only, answers posted in the group) and Personal Assistant (your workspaces, private thread). Each answer is labelled with the assistant, links its evidence (clause, message, meeting, invoice, task, approval…) and takes thumbs up/down feedback with a reason. The two never share context: see `groupContext` / `personalContext` in `AppState` |
| **Tasks & approvals** | Status (to do, in progress, blocked, done), assignee, due date, linked clause, evidence, comments, history. Approval requests with approve/reject limited to the approving organization, an explicit confirmation dialog (tick-box for money or scope changes, reason required to reject), and full history. Notifications with deep links |
| **Meetings & calls** | LiveKit calls (token from your backend) or an on-device demo: pre-join screen with mic/camera, AI notes switch and consent, participant grid, connection quality, reconnection banner, an always-visible AI badge, live transcript and scope suggestions, post-call summary with decisions, action items (turn into tasks) and possible extra work (turn into holds) |
| **Holds** | Every hold across rooms, with a button to raise a new one |
| **Meetings** | Live group calls to join, start a video or audio call for a whole room (no one-to-one calls), upcoming and past meetings, schedule in any room |
| **Settings** | Profile, organizations and invitations, join with a code, bills and payments, SLA Clock, reminders, notifications (All / Unread), sign out |

### Connecting real services

Both are set at build time. Without them the app runs fully on the device.

```bash
flutter run \
  --dart-define=HMS_REALTIME_URL=wss://chat.example.com/v1/stream \
  --dart-define=HMS_API_URL=https://api.example.com
```

- **`HMS_REALTIME_URL`**: WebSocket for chat. The first frame is `{"type":"auth","token":"<access token>"}`; after that, one JSON event per frame (`message`, `ack`, `receipt`, `typing`, `edit`, `delete`; see `RtEvent.toJson` in `lib/core/realtime/realtime.dart`). Reconnects with backoff and resends what was queued offline.
- **`HMS_API_URL`**: the app calls `POST /v1/workspaces/{id}/calls/token` with `{"video": bool, "aiNotes": bool}` and the user's bearer token, and expects `{"url": "wss://…livekit…", "token": "<room token>"}`. The LiveKit API key and secret stay on the server. The Group Manager agent joins the room as a LiveKit agent participant; its transcription events and `hms.suggestion` data messages appear in the call.

The client checks permissions to keep the UI honest. The server must enforce them too.

### What is real and what is simulated

| Real (runs in the app today) | Simulated / not connected yet |
|---|---|
| PDF viewing and on-device text extraction of uploaded contracts | Sample signed PDFs are generated from the recorded text and labelled "demo copy" |
| Clause versions, word diffs, related records | AI answers come from a rule-based engine over the workspace data, not an LLM |
| Permission checks (documents, editing, approvals), scope checks | Without `HMS_REALTIME_URL`, other people's receipts, typing and replies are simulated |
| WebSocket client (tested against a local server) and LiveKit client code | LiveKit and the WebSocket have not been run against a production server |
| | Without `HMS_API_URL`, calls are a demo: no audio or video leaves the device |
| | Sign-in runs the full PKCE flow against `DemoAuthService`, an on-device provider: no SMS is sent. Point `AuthService` at a real OIDC provider to go live. Data is in memory and lost on restart |
| | Word, image and spreadsheet contracts are kept as the record, but their text is not read on the device (no OCR) |

## Brand rules in code

- `lib/theme/colors.dart`: Ink `#0F1B2D`, Paper `#F6F4EE`, Scope Orange `#FF6B2C` (fills, with ink text on them), Ember `#C2410C` (orange text on paper)
- `lib/theme/theme.dart`: Space Grotesk 700 for headlines, numbers and badges; Inter for body text (loaded through `google_fonts`)
- `VerdictBadge`: always a word plus an icon, never colour alone
- `Money` widget: money is the largest type on a screen
- Screens stay ink and paper. Orange marks the one action.

## Structure

```
lib/
  main.dart
  theme/        colors, typography, ThemeData
  models/       Contract, Hold, Invoice, Complaint, TimelineEvent…
  core/auth/    AuthService (demo IdP), SessionController, secure token store
  core/realtime WebSocket and demo chat transports
  core/calls/   CallSession: LiveKit and demo
  core/documents PDF text extraction
  data/         AppState (ChangeNotifier), sample data, contract text/diffs/extraction, AI engine
  utils/        ₹ formatting (Indian grouping), dates
  widgets/      logo/wordmark, cards, pills, buttons, SLA countdown
  screens/      every screen above
```

## Next steps when you add a backend

`AppState` is the only place that holds data. Replace `sample_data.dart` and the `judge()`/`ask()` methods with API calls (Aetherion agents, Memsy memory). The UI won't need to change.

## Tests

```bash
flutter test
```

`test/features_test.dart` covers AI context isolation, edit/delete rules, realtime receipts (fake transport) and the WebSocket client against a local server, versions and diffs, extraction, document permissions, approval authorization and the demo call. `test/workspace_test.dart` drives the screens.
