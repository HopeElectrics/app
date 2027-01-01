# Planner development

Work from the Planner audit baseline on `planner-lock-publish`. Push tested
checkpoints to GitHub. Production changes and deployments require approval.

## Existing Flutter entry points

`lib/ui/features/planner/planner_screen.dart` owns the calendar and toolbar.
`planner_data.dart` defines the REST client and appointment representation.
`planner_editor.dart`, `planner_timeline.dart`, and
`planner_appointment_menu.dart` implement the editor, timeline, and actions.
Reuse these components and the existing localization, company date/time,
calendar colors, and technician colors.

## Backend contract and planned integration

The backend owns company-scoped exclusive editing and permission checks.
Display the published schedule to viewers and persisted drafts to the editor.
Surface the lock, owner, unpublished changes, and publish summary in the
calendar toolbar. Gate every mutation affordance on backend-provided state.
Show confirmation independently of technician colors and localize new strings
in English and Romanian. Customer responses operate on published appointments.

## Progress and verification

The feature branch was created and pushed over SSH from the audit baseline.
The previous local documentation commit was unavailable in this checkout.
No Flutter feature changes or test results yet. Existing Planner coverage is
under `test/ui/features/planner`. CI pins Flutter 3.50.1.

Flutter 3.50.1 baseline verified with `flutter test test/ui/features/planner`
(15 tests passed). Calendar integration is pending the backend draft API.

The calendar toolbar now shows a padlock, editing owner, unpublished count,
and administrator recovery action. Publishing requires confirmation with a
net-change summary. Creation and appointment actions follow backend editing
state. Confirmation icons use independent status colors and calendar bar
colors keep their existing mapping. The Planner analyzer reported no issues
and all 15 existing Planner tests passed on Flutter 3.50.1.

Appointment details now show recent activity. While the Planner is visible,
the toolbar checks ownership and published activity every 20 seconds and
refreshes appointments when either changes. Final Planner verification
passed 16 tests, including the read-only, unlock and publish dialog flow.
Targeted analysis of the Planner source and tests reported no issues.

Publish and recovery now send the values from the confirmation dialog's
calendar snapshot. Release with the backend that checks these values.
The Planner workflow runs targeted analysis and tests on PRs into
`planner-audit`. Targeted local analysis and all 16 Planner tests passed.

Planner publish review shows confirmation conflicts and sends the explicit
keep-published-responses decision with the reviewed preview. The isolated
`whatsapp-planner-review` branch release must be paired with backend
checkpoint B. The focused Planner editor widget suite passed 3 tests.

The WhatsApp bot workspace opens from Settings → Account Management →
Integrations → WhatsApp. It displays the online contact inbox and bot activity.
Administrators also have credential settings and unmatched-message review.
These tenant-scoped operations use the existing authenticated API client
without persisting message bodies or access tokens on the device.

Planner appointment labels use the selected Invoice Ninja contact. The
contact phone editor stores the full international number in the native
phone field. Keep WhatsApp consent and reply status on the authenticated,
company-scoped WhatsApp API. A first inbound reply changes the indicator
only. Planner can schedule with or without the WhatsApp integration.
