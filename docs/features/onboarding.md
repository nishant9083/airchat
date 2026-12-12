# Onboarding

## Display name prompt

`features/onboarding/display_name_prompt.dart`

On first launch (or while no `displayName` is stored) the home screen shows a
dialog asking for a name. It is saved to settings and used in discovery
packets and messages.

Nothing else happens on first launch apart from creating the `userId`
(see [storage](../data/storage.md)).

## Planned (M3)

A proper first-run flow: name and avatar, explanations before each
permission prompt, and a "why can't I see anyone?" helper (different
network, client isolation on the router, firewall).
