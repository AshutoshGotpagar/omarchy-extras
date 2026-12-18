// YouTube picks a video format by asking the browser what it can play.
// Chromium here decodes video in software, where AV1 costs the most CPU
// (measured 2026-12-17, 1080p60: AV1 107%, VP9 77%, H.264 64% of one core).
// Answer "no" for AV1 only, so YouTube sends VP9 and keeps 1440p and 4K.
// Runs in the page's own world before YouTube's scripts, at document_start.
(() => {
  const isAv1 = (type) => /av01/i.test(type || "");

  for (const MS of [window.MediaSource, window.ManagedMediaSource]) {
    if (!MS || typeof MS.isTypeSupported !== "function") continue;
    const isTypeSupported = MS.isTypeSupported.bind(MS);
    MS.isTypeSupported = (type) => (isAv1(type) ? false : isTypeSupported(type));
  }

  const canPlayType = HTMLMediaElement.prototype.canPlayType;
  HTMLMediaElement.prototype.canPlayType = function (type) {
    return isAv1(type) ? "" : canPlayType.call(this, type);
  };

  const decodingInfo = navigator.mediaCapabilities?.decodingInfo?.bind(navigator.mediaCapabilities);
  if (decodingInfo) {
    navigator.mediaCapabilities.decodingInfo = (config) =>
      isAv1(config?.video?.contentType)
        ? Promise.resolve({ supported: false, smooth: false, powerEfficient: false })
        : decodingInfo(config);
  }
})();
