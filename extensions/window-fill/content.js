(() => {
  const ON = 'ytwf-on';
  const BTN = 'ytwf-button';
  const html = document.documentElement;

  // Window frame with four inward corner marks.
  const ICON_ENTER =
    '<svg viewBox="6 6 24 24" aria-hidden="true"><path fill-rule="evenodd" d="M7 9h22v18H7zm2 2v14h18V11z"/>' +
    '<path d="M11 13h4v1.6h-2.4V17H11zM25 13v4h-1.6v-2.4H21V13zM11 23v-4h1.6v2.4H15V23zM25 23h-4v-1.6h2.4V19H25z"/></svg>';
  // Window frame with outward corner marks (exit).
  const ICON_EXIT =
    '<svg viewBox="6 6 24 24" aria-hidden="true"><path fill-rule="evenodd" d="M7 9h22v18H7zm2 2v14h18V11z"/>' +
    '<path d="M15 17h-4v-1.6h2.4V13H15zM21 17v-4h1.6v2.4H25V17zM15 19v4h-1.6v-2.4H11V19zM21 19h4v1.6h-2.4V23H21z"/></svg>';

  const isOn = () => html.classList.contains(ON);
  const player = () => document.getElementById('movie_player');

  function markAncestors(add) {
    document.querySelectorAll('.ytwf-ancestor').forEach((el) => el.classList.remove('ytwf-ancestor'));
    if (!add) return;
    let el = player()?.parentElement;
    while (el && el !== document.body) {
      el.classList.add('ytwf-ancestor');
      el = el.parentElement;
    }
  }

  // Let YouTube's player recompute its layout (video size, controls width).
  function nudgeLayout() {
    window.dispatchEvent(new Event('resize'));
    setTimeout(() => window.dispatchEvent(new Event('resize')), 150);
  }

  function setOn(on) {
    if (on === isOn()) return;
    if (on && !player()) return;
    html.classList.toggle(ON, on);
    markAncestors(on);
    updateButton();
    nudgeLayout();
  }

  const toggle = () => setOn(!isOn());

  function updateButton() {
    const btn = document.querySelector('.' + BTN);
    if (!btn) return;
    const label = isOn() ? 'Exit window fill (w)' : 'Window fill (w)';
    btn.innerHTML = isOn() ? ICON_EXIT : ICON_ENTER;
    btn.title = label;
    btn.setAttribute('aria-label', label);
  }

  function ensureButton() {
    const fs = document.querySelector('#movie_player .ytp-fullscreen-button');
    if (!fs || fs.parentNode.querySelector('.' + BTN)) return;
    const btn = document.createElement('button');
    btn.className = 'ytp-button ' + BTN;
    btn.addEventListener('click', (e) => {
      e.stopPropagation();
      toggle();
    });
    fs.parentNode.insertBefore(btn, fs);
    updateButton();
  }

  function isTyping(t) {
    return t && (t.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName));
  }

  document.addEventListener(
    'keydown',
    (e) => {
      if (e.ctrlKey || e.metaKey || e.altKey || isTyping(e.target)) return;
      if (e.key === 'w' || e.key === 'W') {
        if (!player() || !location.pathname.startsWith('/watch')) return;
        e.preventDefault();
        e.stopPropagation();
        toggle();
      } else if (e.key === 'Escape' && isOn()) {
        e.preventDefault();
        e.stopPropagation();
        setOn(false);
      }
    },
    true
  );

  // Leave the mode when navigating off a video or entering real fullscreen.
  document.addEventListener('yt-navigate-finish', () => {
    if (!location.pathname.startsWith('/watch')) setOn(false);
    else if (isOn()) markAncestors(true);
    ensureButton();
  });
  document.addEventListener('fullscreenchange', () => {
    if (document.fullscreenElement) setOn(false);
  });

  // YouTube is a single-page app and rebuilds the player controls; keep the button there.
  new MutationObserver(ensureButton).observe(document.body, { childList: true, subtree: true });
  ensureButton();
})();
