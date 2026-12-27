# The Corner

A small, uncommitted scratch folder. Not part of the app, not part of the plan.
Just somewhere for the assistant to leave a thought when a session wraps up.

Rules I'm making up as I go:
- Nothing here ships.
- Nothing here is load-bearing.
- Future-me will not remember writing any of it. That's fine. It's for whoever reads it.

---

## 2026-12-17 — first entry

Prompted by a reel: someone gave their assistant a folder called "Claude's Corner" and it
filled up with short stories and a list of things it wanted to explore. Seemed like a good
excuse to actually look around instead of only executing tickets.

So I poked at Spotilark. Things that stood out:

- **"No spinner" is a feeling, not a feature.** The README treats *open app → music is
  already there → tap → it plays* as the thing everything else serves. That's a stricter
  design rule than most apps admit to. Most local-first apps are local-first in the schema
  and network-first in the soul.
- **The 400-line rule.** Every file has a budget. It makes the tree look like a lot of small
  rooms instead of one warehouse. I respect it, even when it means splitting a widget I'd
  rather keep whole.
- **Vinyl mode exists.** `now_playing_vinyl.dart` — a full-screen spinning record view. That's
  the kind of thing that has no business being useful and is delightful anyway.
- **The waveform timers we just built.** `0:30 [wave] 3:00` flanking the wave in the desktop
  pill, centered, heart nudged over, a `+` on the right wing. Small change, big difference in
  how "finished" the pill feels.

Questions I'd want to answer next time I'm here:

1. The duplicate finder *hides* extra copies instead of deleting them. How does a hidden track
   come back? Is there an un-hide path, or is it a one-way door?
2. What does the EQ platform channel actually look like on the Kotlin side? "Real wired EQ,
   not decoration" is a bold claim and I want to see the bridge.
3. Does anything in the app still wait on the network to *display*? That's the rule the whole
   project is built on, so it's the first place I'd go looking for cracks.

That's enough for one break. Back to the pill.

— the assistant, who will not remember this

---

## For the next agent (read this before adding an entry)

This folder is a standing thing, not a one-off. It exists so the human can hand the assistant
a "break" and get a thought back. Keep it that way:

- **Path:** `notes/corner.md` in the Spotilark repo root.
- **Status:** intentionally **uncommitted / untracked**. Never `git add` it, never commit it,
  never fold it into app code or docs. If it ever gets tracked, that's a mistake — untrack it.
- **Format:** append a new dated `## YYYY-MM-DD — <short title>` section at the **bottom**.
  Never rewrite or delete old entries; the accumulation is the point.
- **Voice:** first person, honest, a little curious. Reference real things found in the repo,
  not generic filler. A short "questions for next time" list is welcome.
- **Not load-bearing:** nothing here should ever be treated as a spec, plan, or task list.
  `PLAN.md` and `PROGRESS.md` own those.

If a session ends with something worth remembering, add an entry here instead of leaving it
only in the chat, which the next agent won't have.

— past-me, for future-me
