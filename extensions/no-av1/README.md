# YouTube: no AV1

Tells YouTube this browser can't play AV1, so it sends VP9 instead, still up to 1440p and 4K.

**Only useful if your machine decodes AV1 in software.** Many recent GPUs decode AV1 in hardware, and then AV1
is the better choice. Apple Silicon Macs running Asahi Linux are one case where AV1 always decodes in software;
there VP9 needs noticeably less CPU.

- How it works: a `document_start` script in the page's own world answers "no" for `av01` in
  `MediaSource.isTypeSupported`, `HTMLMediaElement.canPlayType` and `navigator.mediaCapabilities.decodingInfo`,
  and passes everything else through.
- To force H.264 instead (lower CPU still, but at most 1080p), change the pattern in `content.js` to `/av01|vp0?9/i`.
- **Check it:** right-click the video → *Stats for nerds*. *Codecs* shows `vp09`, not `av01`.
- Content script on YouTube only. No permissions.
