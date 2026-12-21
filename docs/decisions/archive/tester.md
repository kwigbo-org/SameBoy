# SameBoy decisions archive: the tester

Built decisions about `sameboy_tester`, the headless tester GB-SDK runs. The open and recent ones are in
[`../../DECISIONS.md`](../../DECISIONS.md).

### D-10: Build GB-SDK's two tester features (per-frame pictures, a `poke` script verb)?
- **Status:** built (#32, `develop` at `16dcfc2`, 2026-12-21)
- **Recommendation:** Yes, both, through a TAD at `docs/tads/tester-frame-screenshots.md` with GB-SDK as consumer, then the code as its steps in the same PR. They are a new interface another project builds on, so they need a TAD (`Tester/TAD.md` is the shipped profiling TAD, so it's frozen). The TAD's main choice: the tester's "frame" is a 139,810-tick slice, not a video frame (`Tester/main.c:1198`, 140,448 ticks a real frame). So pictures numbered by the tester's counter, as GB-SDK asks, would skip a picture about once every 220 frames, which looks like the flicker GB-SDK is testing for. My proposal: number the pictures by real video frame, and add that number to the trace beside the tester's frame, so a test can line them up. The rest is simple: rendering on through the requested range (today it's on only for the last frame), a white picture marked in the trace for an LCD-off frame, and `poke ADDR VALUE` applied where `press` is. GB-SDK's other Step 1 work isn't waiting on this.
- **GB-SDK agrees** (2026-12-19) to numbering by video frame, and asks that a script event's trace row show the video frame it applied in. The new trace column covers that: the trace writes a row per tester frame, and script events apply at that frame's end. GB-SDK doesn't need a tag, and will review the TAD as consumer.
- **Resolution:** Yes, both, as recommended (operator, 2026-12-19). Merged on GB-SDK's Step 3 CLEAN, under the operator's standing yes ("merge on GB-SDK's clean").
- **Built:** TAD Steps 0–2 in #32; the full panel CLEAN 4 of 4 at `0fe3a0d`; 23 checks in `Misc/tester/`. GB-SDK's Step 3, on the release build of `0fe3a0d`: its full check and goldens unchanged, and a smoke test of the flag, index, trace column and `poke` on a real ROM. Its own per-frame screenshot tests come with its album section art engine.
- **Source:** GB-SDK's notes, `../handoffs/SameBoy/done/2026-12-19-from-GB-SDK-per-frame-screenshots.md` (its D-6) and `../handoffs/SameBoy/done/2026-12-19-from-GB-SDK-video-frame-numbering-yes.md`, 2026-12-19
