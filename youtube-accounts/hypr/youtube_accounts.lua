-- YouTube account switcher (ASH-35). Design log: Linear doc on ASH-35.
--
-- Each YouTube account runs in its own Chromium profile and app window
-- (class chrome-youtube.com__-<Profile>). Together they should feel like one app:
--
--   * One account is "in the slot": a normal tiled window you can split with
--     other apps. The other accounts wait, already loaded, on a hidden special
--     workspace that is never shown.
--   * Waiting windows are kept at exactly the slot's size, and Hyprland keeps
--     sending them frame callbacks (render_unfocused), so Chromium keeps them
--     drawn at that size. A window in a hidden group tab can't do this:
--     Hyprland skips drawing it, so Chromium never redraws it after a resize.
--   * Switching swaps the waiting window into the slot in one step, with no
--     animation and without moving the mouse pointer.
--   * Closing the account in the slot closes all of them.
--
-- The helper (host/yt-accounts-host) calls
-- yta.switch() through `hyprctl eval`.

local HIDDEN = "special:youtube-accounts"
local CLASS = "chrome-youtube\\.com__-.*"

-- Every YouTube window opens on the hidden workspace, floating, so it never
-- splits the layout on its way in. yta decides on open whether to show it.
hl.window_rule({
  name = "youtube-accounts",
  match = { class = CLASS },
  workspace = HIDDEN .. " silent",
  float = true,
  render_unfocused = true,
})

yta = {}

local function addr(w)
  return "address:" .. w.address
end

local function is_youtube(w)
  return w ~= nil and w.class ~= nil and w.class:find("^chrome%-youtube%.com__%-") ~= nil
end

local function is_hidden(w)
  return w.workspace ~= nil and w.workspace.name == HIDDEN
end

local function youtube_windows()
  local list = {}
  for _, w in ipairs(hl.get_windows()) do
    if is_youtube(w) and w.mapped then
      table.insert(list, w)
    end
  end
  return list
end

-- The account window in the slot, if YouTube is open.
function yta.slot()
  for _, w in ipairs(youtube_windows()) do
    if not is_hidden(w) then
      return w
    end
  end
end

local function without_animation(windows, fn)
  for _, w in ipairs(windows) do
    hl.dispatch(hl.dsp.window.set_prop({ window = addr(w), prop = "no_anim", value = "1" }))
  end
  fn()
  local addresses = {}
  for _, w in ipairs(windows) do
    table.insert(addresses, addr(w))
  end
  hl.timer(function()
    for _, a in ipairs(addresses) do
      hl.dispatch(hl.dsp.window.set_prop({ window = a, prop = "no_anim", value = "unset" }))
    end
  end, { type = "oneshot", timeout = 150 })
end

-- A window that moves from floating into a tile keeps the size it had without
-- the border until something refreshes it (Hyprland 0.56), then shrinks by the
-- border a moment later. Refresh it right away so it lands at its final size.
local function refresh_border(w)
  hl.dispatch(hl.dsp.window.set_prop({ window = addr(w), prop = "border_size", value = "0" }))
  hl.dispatch(hl.dsp.window.set_prop({ window = addr(w), prop = "border_size", value = "unset" }))
end

local function same_size(a, b)
  return math.abs(a.size.x - b.size.x) < 1 and math.abs(a.size.y - b.size.y) < 1
end

-- Keep every waiting window the same size as the slot.
function yta.sync()
  local slot = yta.slot()
  if not slot or slot.fullscreen ~= 0 then
    return
  end
  for _, w in ipairs(youtube_windows()) do
    if is_hidden(w) and not same_size(w, slot) then
      hl.dispatch(hl.dsp.window.resize({ window = addr(w), x = slot.size.x, y = slot.size.y }))
    end
  end
end

-- Put a waiting window on screen as the slot (when no account is showing yet).
local function bring_in(w)
  local ws = hl.get_active_workspace()
  without_animation({ w }, function()
    if ws then
      hl.dispatch(hl.dsp.window.move({ window = addr(w), workspace = ws.name, follow = false }))
    end
    hl.dispatch(hl.dsp.window.float({ window = addr(w), action = "disable" }))
    refresh_border(w)
    hl.dispatch(hl.dsp.focus({ window = addr(w) }))
  end)
end

-- Show the account window with this address in the slot.
function yta.switch(address)
  local target
  for _, w in ipairs(youtube_windows()) do
    if w.address == address then
      target = w
    end
  end
  if not target or not is_hidden(target) then
    return
  end

  local slot = yta.slot()
  if not slot then
    bring_in(target)
    return
  end

  local cursor = hl.get_cursor_pos()
  local fullscreen = slot.fullscreen ~= 0
  local size_x, size_y = slot.size.x, slot.size.y
  without_animation({ slot, target }, function()
    if fullscreen then
      hl.dispatch(hl.dsp.window.fullscreen({ window = addr(slot), action = "unset" }))
    end
    if not same_size(target, slot) then
      hl.dispatch(hl.dsp.window.resize({ window = addr(target), x = slot.size.x, y = slot.size.y }))
    end
    -- Swapping exchanges the two windows' places, workspaces and floating state:
    -- the target takes the slot's tile, the old account goes to the hidden workspace.
    hl.dispatch(hl.dsp.window.swap({ window = addr(target), with = addr(slot) }))
    refresh_border(target)
    -- Becoming floating gives the old account its last floating size; keep it at
    -- the slot's size instead, so it's ready to come back without a redraw.
    if not fullscreen then
      refresh_border(slot)
      hl.dispatch(hl.dsp.window.resize({ window = addr(slot), x = size_x, y = size_y }))
    end
    hl.dispatch(hl.dsp.focus({ window = addr(target) }))
    if fullscreen then
      hl.dispatch(hl.dsp.window.fullscreen({ window = addr(target), action = "set" }))
    end
    -- Swap and focus both warp the pointer to the window's center; put it back.
    if cursor then
      hl.dispatch(hl.dsp.cursor.move({ x = cursor.x, y = cursor.y }))
    end
  end)
end

hl.on("window.open", function(w)
  if not is_youtube(w) then
    return
  end
  -- Opening an account that's already open (say, from the app launcher):
  -- close the duplicate and show the existing one.
  for _, other in ipairs(youtube_windows()) do
    if other.address ~= w.address and other.class == w.class then
      hl.dispatch(hl.dsp.window.close({ window = addr(w) }))
      if is_hidden(other) then
        yta.switch(other.address)
      else
        hl.dispatch(hl.dsp.focus({ window = addr(other) }))
      end
      return
    end
  end
  if not yta.slot() then
    -- First YouTube window: show it.
    bring_in(w)
  else
    -- Another account opening: it waits, at the slot's size, until the helper
    -- swaps it in (once its page has loaded, or straight away for sign-in).
    yta.sync()
  end
end)

-- Closing the account in the slot closes the whole app.
hl.on("window.close", function(closed)
  if not is_youtube(closed) or is_hidden(closed) then
    return
  end
  for _, w in ipairs(youtube_windows()) do
    if w.address ~= closed.address then
      hl.dispatch(hl.dsp.window.close({ window = addr(w) }))
    end
  end
end)

-- Hyprland has no resize event, so check sizes a few times a second.
-- It only dispatches when a waiting window's size is off.
hl.timer(function()
  yta.sync()
end, { type = "repeat", timeout = 200 })

-- Super + Shift + Y: bring YouTube forward if it's open, otherwise open it.
o.rebind("SUPER + SHIFT + Y", "YouTube", function()
  local slot = yta.slot()
  if slot then
    hl.dispatch(hl.dsp.focus({ window = addr(slot) }))
    return
  end
  local waiting = youtube_windows()[1]
  if waiting then
    bring_in(waiting)
  else
    -- yt-open copies in the newest extension settings, then opens the main account (install.sh fills in its path).
    hl.dispatch(hl.dsp.exec_cmd("@YT_OPEN@"))
  end
end)
