// YouTube Accounts, page side (runs in YouTube's own JavaScript world).
// Switches YouTube's theme the way its Appearance menu does: the same signal
// on <ytd-app>, so the page restyles in place without reloading.
document.addEventListener("yta-set-theme", () => {
  const theme = document.documentElement.getAttribute("data-yta-theme"); // on | off | device
  const app = document.querySelector("ytd-app");
  if (!app || !/^(on|off|device)$/.test(theme)) return;
  app.dispatchEvent(
    new CustomEvent("yt-action", {
      bubbles: true,
      composed: true,
      detail: {
        actionName: "yt-signal-action-toggle-dark-theme-" + theme,
        optionalAction: false,
        args: [],
        returnValue: [],
      },
    })
  );
});
