# YouTube Window Fill

Adds a button to the left of the player's fullscreen button. It makes the video fill the **window**
the way fullscreen fills the screen: the top bar, comments and sidebar disappear, and the window keeps its size.
YouTube's theater mode keeps the top bar and comments.

- **`w`** toggles it and **`Esc`** exits. It turns off by itself when you leave a video page or go fullscreen (`f`).
- Content script on YouTube only. No permissions.
- How it works: adds `ytwf-on` to `<html>`. The CSS pins `#movie_player` with `position: fixed; inset: 0`,
  hides the masthead, and turns off `transform` and `contain` on the player's ancestors.
  The script then fires a `resize` event so the player lays out its video and controls again.
