# Binance Auto Verify (Android)

The app can press Binance's **Order Verified → Confirm** buttons by itself, so a
merchant does not have to keep a PC (and the Chrome extension) running.

It is built into the mobile app — no separate APK, no PC, no browser extension.

## How it works

```
Laravel chat bot queues the order            (binance.verify_queue, per company)
        │
        ▼
App: foreground service polls GET /internal/app/verify/queue every 20s
        │
        ▼
Opens  https://c2c.binance.com/en/fiatOrderDetail?orderNo=…  in the Binance app
        │
        ▼
AccessibilityService finds "Order Verified" → taps it → finds "Confirm" → taps
        │
        ▼
App posts POST /internal/app/verify/done  (or /fail with what it saw)
```

Nothing is tapped unless a job is queued **and** the current app is Binance.
The accessibility service ignores every other app.

## Setup (one phone per Binance account)

1. Install the app and log in to the shop normally (WebView session).
2. Open the green ⚡ button → **Binance Auto Verify**.
3. Turn on **Accessibility** for “Exchange Auto Verify”
   (Settings → Accessibility → Installed apps → Exchange Auto Verify).
4. Allow **background running** (battery optimisation off).
5. Tap **Start**.

The first time, Android also asks for notification permission (needed for the
ongoing “Watching for orders” notice).

The service restarts after a reboot as long as it was left on.

## Test without waiting for a real order

Open the same screen, paste an order number in **Test with one order** and tap
**Run test**. The activity log shows exactly what happened:

```
03-11 14:05:12 opened Binance order 2296…
03-11 14:05:14 pressed 'Order Verified' (2296…)
03-11 14:05:16 pressed 'Confirm' (2296…)
03-11 14:05:17 job 2296… -> ok (confirmed)
03-11 14:05:18 report done 2296… -> 200
```

If it fails, the log keeps the reason (`no-button`, `timeout-no-screen`,
`session expired (302)`, `Binance did not claim the order link`, …) and the app
posts the visible labels to `binance.verify_last_fail` so the selector can be
fixed remotely.

## Server endpoints

Authenticated with the normal web session cookie, scoped to the user's company:

| Method | Path | Purpose |
|---|---|---|
| GET | `/internal/app/verify/queue` | pending orders + heartbeat |
| POST | `/internal/app/verify/done` | remove from queue, log the click |
| POST | `/internal/app/verify/fail` | store reason + visible labels |

The old extension bridge (`/internal/verify-queue`, token `VERIFY_BRIDGE_TOKEN`)
still works and is unchanged.

## Notes and limits

- One phone can serve one Binance account (the app is logged in once).
- The phone must be online; polling is every 20 seconds.
- If Binance changes the button text, update the matchers in
  `native/VerifyAccessibilityService.kt.tpl` (`isOrderVerified`, `isConfirm`).
- The order link must be claimed by the Binance app. If Android opens a browser
  instead, the job fails loudly instead of silently clicking in the wrong app.
- Accessibility automation of a banking/trading app can violate Binance's terms;
  use it only on accounts you own and accept that risk.
