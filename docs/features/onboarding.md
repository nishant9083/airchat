# Onboarding

`features/onboarding/welcome_page.dart`, route `/welcome`.

## The welcome flow

Until a display name is saved, the router sends every route to `/welcome`
(`welcomeRedirect` in `app/router.dart`); once one is saved, `/welcome`
goes home. Existing installs already have a name and never see it.

| Step | Shows | Notes |
|---|---|---|
| 1 | What AirChat is: no internet or account, end-to-end encrypted, same network needed | |
| 2 | Your name | Required, trimmed, at most 40 characters (`maxDisplayNameLength`); Enter or Continue saves it to `displayName` |
| 3 | Notifications | Only where the system asks (Android 13+, iOS, macOS). **Allow** shows the system prompt; **Not now** skips it |

Back (or the system back gesture) goes to the previous step.

Notification permission is no longer requested at every start: the welcome
flow asks once, after explaining why, and turning **Message notifications**
on in Settings asks again (`NotificationUtil.requestPermission`). On iOS and
macOS the plugin is initialised without requesting permissions for the same
reason.

The `userId` is still created at startup (see [storage](../data/storage.md)).

## Tests

`test/features/onboarding/welcome_page_test.dart`: the steps, name
validation, the notifications step only where needed, and the
accessibility guidelines. `test/app/router_test.dart`: the redirect.
