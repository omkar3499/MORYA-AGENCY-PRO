# MORYA AGENCY PRO — Order Tracking Rules

## Required order lifecycle

Allowed forward-only transitions:

1. ORDER_PLACED
2. ORDER_CONFIRMED
3. PACKED
4. OUT_FOR_DELIVERY (home delivery) OR READY_FOR_PICKUP (shop pickup)
5. DELIVERED (home delivery) OR PICKED_UP (shop pickup)

Terminal states: DELIVERED and PICKED_UP.

## Non-negotiable invariants

- A status transition must be validated by the trusted backend, never only by the browser.
- Every transition must be atomic and append an immutable event to order_status_history with order ID, previous status, new status, actor, server timestamp, and optional note.
- Reject any transition that is not the next permitted transition for the order's fulfillment method.
- Once DELIVERED or PICKED_UP, reject every further status update, including reset, edit, replay, or duplicate completion.
- The client must read the current status from the backend. Refresh, logout, another device, or reopening the app must not change the status.
- Customer cancellation is permitted only while status is ORDER_PLACED and before admin confirmation. After confirmation, cancellation is disabled.
- Return/replacement is not supported under the currently selected business rule.
- Admin UI must not expose edit/reset controls for terminal orders. Backend must enforce this even if a client bypasses the UI.
- Use server-generated timestamps; do not trust timestamps supplied by the browser.
- Use idempotency protection so repeated delivery confirmation requests cannot create duplicate events.

## Fulfillment-specific completion

- Home delivery: OUT_FOR_DELIVERY -> DELIVERED.
- Shop pickup: READY_FOR_PICKUP -> PICKED_UP.

## Important implementation note

The current repository is a static GitHub Pages PWA demo. A static frontend alone cannot provide secure multi-device live tracking or enforce immutable order states. Production tracking requires an authenticated backend/database, role-based admin authorization, atomic transition validation, and realtime or polling updates. Until that backend is connected, any frontend tracking is only a demonstration and must not be represented as live production tracking.
