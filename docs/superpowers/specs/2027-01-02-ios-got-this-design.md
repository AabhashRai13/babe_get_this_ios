# Got This on iOS: design

**Date:** 2027-01-02 · **Status:** approved 2027-01-02 · **Branch:** `feature/got-this`, from `development`

## What and why

Android shipped Got This on 2026-11-13. iOS left it out of v1. This brings both halves to iOS:

1. **"Bought 3 days ago"**: a quiet line under an unticked item that was bought recently, so nobody buys it twice.
2. **"Running low"**: a "Usually bought around now" row of things the person buys regularly, plus at most one
   notification a week.

Both come from one purchase history, built from ticks. Both must be finished by 2027-01-03.

**The behaviour is Android's.** Its approved spec, `docs/superpowers/specs/2026-11-09-got-this-design.md` in the
Android repo at `main` (4f5953f), is the source for every rule, number, id, server call and edge case, and is not
repeated here. D1–D21 and I1–I7 below mean that spec's. This document holds only what differs on iOS and why.
Use Android's `main`, not `feat/got-this`: commit 50ccd4e fixed several things after that branch.

## What people see

An unticked item, in its card:

```
 ( )  Milk
      Bought 3 days ago  ⌄        tap: Remove from list / Don't remind me about this
      Qty 2   Dairy & Eggs
```

Under the progress card of every list, and under the title of an empty one:

```
 Usually bought around now                                   x   (Not now: hides it for 24 h)
 [+ Eggs] [+ Milk] [+ Bread] [+ Bananas] [+ Rice] [+ Coffee] [+3]
 Get a weekly heads-up                       (only until iOS has been asked for permission)
```

The notification, at 18:00 on the evening before the usual shopping day:

```
 Running low?
 Eggs, milk and bread are usually bought around now.
```

Settings gains a **Got This** section for everyone, guests included: *Bought-recently hints* (on), *Running-low
reminders* (on), and *Clear purchase history*, which moves here from Privacy.

## What iOS already has

- The server side is complete: migration 006 is in this repo, and no new migration is needed.
- The server has been turning iOS ticks into purchases since 006 (its "old app" path). A signed-in person gets
  their existing history on the first sync after updating. Guests start from the items ticked on their phone.
- "Clear purchase history", the privacy manifest entry and the `daysAgo` / `errorDays` buckets exist.

## Approaches considered

| Approach | Trade-off |
|---|---|
| **A. Port Android's design: history on the phone, judged on the phone (chosen)** | Works offline and for guests, and both phones agree. The most code, but the rules and their tests already exist to port. |
| B. Read purchases from the server and judge them live | Much less code, but nothing for guests or offline, and an untick could not undo a purchase. |
| C. Have the server judge and push notifications | The best-timed notification, but needs APNs, a server job and new server code, and breaks D5. |

## Where iOS differs

| # | Decision | Why |
|---|---|---|
| IOS-1 | **The weekly notification is scheduled ahead, not decided at 18:00.** The app plans the next 7 evenings from the history and hands iOS one local notification. It re-plans after every sync, on going to the background, after Clear, and when a switch, the permission or the account changes. | iOS has no dependable daily job: background refresh runs when iOS likes, and never after the app is swiped away. A scheduled notification arrives on time. |
| IOS-2 | **The week is claimed when the notification is scheduled.** The phone remembers the weeks it won and lost. Re-planning within a week it won needs no new claim. Going to the background uses only weeks already won. | The claim needs the network, which is not there at 18:00. Another phone on the account stays silent, as D16 asks. |
| IOS-3 | **Nothing is planned more than 7 days ahead.** | The plan can go stale: if a partner buys the eggs and this phone is not opened, it still says eggs. A short horizon keeps that rare. |
| IOS-4 | **No permission sheet of our own.** "Get a weekly heads-up" opens the system prompt directly and disappears once answered. A refusal is handled by the Settings row, which opens the system settings. | The button already says what it is for. iOS asks only once, so a second in-app offer would lead nowhere. |
| IOS-5 | **Clear purchase history is sent even while the `got_this` switch is off.** | The button works today without the switch. Deleting one's data must not depend on a feature flag. |
| IOS-6 | **Feature flags are new on iOS and minimal**: `got_this` and `got_this_holdout` from `feature_flags`, fetched at launch, and again on each foreground until one fetch succeeds. Dev uses fixed values (`got_this` on, holdout off). | Same kill switch as Android. The local database has no `feature_flags` table, as it was made by hand in production. |
| IOS-7 | **Six of Android's nine events**: hint shown, hint outcome, usuals shown, usual added, prediction scored, reminder opened. Reminder posted, its follow-up and the weekly summary are left out. | Those three come from Android's daily job. iOS cannot know that a notification was delivered. |
| IOS-8 | **No PIN-lock rule.** | iOS has no list lock. |
| IOS-9 | **The list a tapped notification opens is chosen at the tap**, not when scheduling. With no lists, the create-list dialog opens. | It may be days later, and the most recently edited list may have changed. |

## Accepted limits

- A phone not opened for over 7 days gets no notification.
- A notification can name something a partner bought after this phone last synced (IOS-3).
- A week this phone claimed and then had nothing to say in stays silent on the account's other phones.
- Turning `got_this` off does not withdraw a notification already scheduled until the app is next opened.
- Items ticked before the update have no tick time on the phone, so unticking them keeps the purchase.

## Not in this work

Background refresh to re-check a planned notification, server push, Plus, shopping reminders (Android's other
missing feature), PIN lock.

## Before release (owner)

1. Confirm production has migration 006 and a `feature_flags` row `got_this = true`. Without the row, iOS shows nothing.
2. Check that the published privacy policy's purchase-history section covers iOS.
3. Two-phone check, an iPhone and an Android phone: tick on one, hint on the other; untick within a minute and the
   hint goes; clear on one and only that person's hints go; one weekly notification between two phones.
