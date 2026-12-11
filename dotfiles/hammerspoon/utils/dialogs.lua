----------------------------------------------------------
-- ✨ Dialog Utilities — Clean, centered, minimal chooser
----------------------------------------------------------
local M = {}

----------------------------------------------------------
-- Simple text prompt
----------------------------------------------------------
function M.prompt(title, subtitle, default)
  local _, text = hs.dialog.textPrompt(title, subtitle, default or "", "OK", "Cancel")
  return text
end

----------------------------------------------------------
-- Create emoji-based icon image via hs.canvas
----------------------------------------------------------
local function createEmojiImage(emoji, size)
  local canvas = hs.canvas.new({ x = 0, y = 0, w = size, h = size })
  canvas[1] = {
    type = "text",
    text = emoji,
    textSize = size * 0.8,
    textAlignment = "center",
    frame = { x = "0%", y = "-10%", w = "100%", h = "100%" },
  }
  local image = canvas:imageFromCanvas()
  canvas:delete()
  return image
end

----------------------------------------------------------
-- Spotlight-style chooser with emoji + dim backdrop
----------------------------------------------------------
function M.chooser(title, items, onChoose)
  local choices = {}

  for _, it in ipairs(items or {}) do
    local c = {}
    for k, v in pairs(it) do c[k] = v end -- preserve extra keys

    -- 🪄 text styling
    c.text = hs.styledtext.new(it.text or "", {
      font = { name = "SF Pro Display", size = 16, weight = "semibold" },
      color = { white = 1, alpha = 0.97 },
      paragraphStyle = { alignment = "left" },
    })

    if it.subText then
      c.subText = hs.styledtext.new(it.subText, {
        font = { name = "SF Pro Display", size = 12, weight = "regular" },
        color = { white = 0.65 },
        paragraphStyle = { alignment = "left" },
      })
    end

    -- 🗂️ emoji icon (default 📄 if not provided)
    local emoji = it.emoji or "📄"
    c.image = createEmojiImage(emoji, 48)

    table.insert(choices, c)
  end

  local chooser = hs.chooser.new(function(choice)
    if onChoose then onChoose(choice) end
  end)

  ----------------------------------------------------------
  -- 🖼️ Layout + styling
  ----------------------------------------------------------
  chooser:bgDark(true)
  chooser:width(32)                                   -- ~32% of screen width
  chooser:rows(math.min(#choices, 8))                 -- dynamic height
  chooser:choices(choices)
  chooser:searchSubText(false)
  chooser:placeholderText(title or "Choose")

  ----------------------------------------------------------
  -- 🌙 Dim overlay for focus
  ----------------------------------------------------------
  local screen = hs.screen.mainScreen():fullFrame()
  local dim = hs.drawing.rectangle(screen)
  dim:setFillColor({ white = 0, alpha = 0.25 })
  dim:setLevel(hs.drawing.windowLevels.modalPanel)
  dim:setBehavior(hs.drawing.windowBehaviors.canJoinAllSpaces)

  chooser:showCallback(function()
    dim:show()
    hs.sound.getByFile("/System/Library/Sounds/Pop.aiff"):play()
  end)

  local function clearDim()
    if dim then dim:delete() dim = nil end
  end

  chooser:hideCallback(clearDim)
  chooser:show()

  return chooser
end

return M