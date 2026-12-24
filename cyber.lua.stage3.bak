-- Cyberpunk sidebar chrome for conky.conf (Conky 1.22.1, X11 output)
--
--   conky_cyber_pre   frame, rails and corner brackets, under the text
--   conky_cyber_post  phosphor bloom, scanlines, the odd glitch, over it
--   conky_hexstream   a line of drifting hex for the footer (${lua hexstream})
--
-- Everything here is placed from the window edges, never from the text, so
-- the layout in conky.conf can change without touching this file. Content
-- starts 50px in; the rails live in the 0-44px strip to its left.

require 'cairo'
require 'cairo_xlib'

local AMBER = {1.000, 0.690, 0.000}   -- FFB000, colour0
local HOT   = {1.000, 0.235, 0.431}   -- FF3C6E, colour1
local DIM   = {0.420, 0.263, 0.000}   -- 6B4300, colour2
local CYAN  = {0.000, 0.882, 1.000}   -- 00E1FF, colour3
local FONT  = 'JetBrains Mono NL'

-- Bloom passes: {downscale factor, strength}. Bigger factor, wider halo.
local BLOOM = { {3, 0.40}, {8, 0.35} }
local SCANLINE_ALPHA = 0.30           -- black line on every third row
local GLITCH_CHANCE  = 1 / 15         -- per update, roughly every 15 s

local function rgba(cr, c, a) cairo_set_source_rgba(cr, c[1], c[2], c[3], a or 1) end

local function surface()
    local cs = cairo_xlib_surface_create(conky_window.display,
        conky_window.drawable, conky_window.visual,
        conky_window.width, conky_window.height)
    return cs, cairo_create(cs)
end

local function num(s)
    return tonumber(conky_parse(s)) or 0
end

-- A vertical gauge on the left strip, filling upward. Segmented, so it reads
-- like an LED column rather than a bar.
local function gauge(cr, x, top, bottom, frac, colour, label)
    local seg, gap = 6, 2
    local n = math.floor((bottom - top) / (seg + gap))
    local lit = math.floor(n * math.max(0, math.min(1, frac)) + 0.5)
    for i = 0, n - 1 do
        local y = bottom - (i + 1) * (seg + gap) + gap
        if i < lit then
            -- Top three lit segments go hot when the gauge is above 85%
            local c = (frac > 0.85 and i >= lit - 3) and HOT or colour
            rgba(cr, c, 0.95)
        else
            rgba(cr, DIM, 0.35)
        end
        cairo_rectangle(cr, x, y, 5, seg)
        cairo_fill(cr)
    end
    cairo_select_font_face(cr, FONT, CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
    cairo_set_font_size(cr, 7)
    rgba(cr, colour, 0.9)
    cairo_move_to(cr, x, bottom + 10)
    cairo_show_text(cr, label)
end

function conky_cyber_pre()
    if conky_window == nil then return end
    local cs, cr = surface()
    local w, h = conky_window.width, conky_window.height
    local C = 22                                   -- chamfer size

    cairo_set_line_width(cr, 1)

    -- Outer frame: chamfered top-right and bottom-left
    rgba(cr, DIM, 0.9)
    cairo_move_to(cr, 0.5, 0.5)
    cairo_line_to(cr, w - C - 0.5, 0.5)
    cairo_line_to(cr, w - 0.5, C + 0.5)
    cairo_line_to(cr, w - 0.5, h - 0.5)
    cairo_line_to(cr, C + 0.5, h - 0.5)
    cairo_line_to(cr, 0.5, h - C - 0.5)
    cairo_close_path(cr)
    cairo_stroke(cr)

    -- Bright brackets on the two square corners, and a slash on each chamfer
    cairo_set_line_width(cr, 3)
    rgba(cr, AMBER)
    cairo_move_to(cr, 1.5, 40); cairo_line_to(cr, 1.5, 1.5); cairo_line_to(cr, 40, 1.5)
    cairo_move_to(cr, w - 1.5, h - 40); cairo_line_to(cr, w - 1.5, h - 1.5); cairo_line_to(cr, w - 40, h - 1.5)
    cairo_stroke(cr)
    cairo_set_line_width(cr, 2)
    rgba(cr, HOT)
    cairo_move_to(cr, w - C + 4, 3); cairo_line_to(cr, w - 3, C - 4)
    cairo_move_to(cr, 3, h - C + 4); cairo_line_to(cr, C - 4, h - 3)
    cairo_stroke(cr)

    -- Spine: a ruled line with ticks, between the gauges and the content
    local top, bottom = 60, h - 70
    cairo_set_line_width(cr, 1)
    rgba(cr, DIM, 0.9)
    cairo_move_to(cr, 40.5, top); cairo_line_to(cr, 40.5, bottom)
    cairo_stroke(cr)
    for y = top, bottom, 10 do
        local long = ((y - top) % 50 == 0)
        rgba(cr, long and AMBER or DIM, long and 0.8 or 0.7)
        cairo_move_to(cr, long and 35 or 38, y + 0.5)
        cairo_line_to(cr, 41, y + 0.5)
        cairo_stroke(cr)
    end

    -- Live gauges: CPU (amber) and memory (cyan)
    gauge(cr, 12, top, bottom, num('${cpu cpu0}') / 100, AMBER, 'C')
    gauge(cr, 24, top, bottom, num('${memperc}') / 100, CYAN, 'M')

    -- Vertical callsign up the left edge, above the gauges
    cairo_save(cr)
    cairo_select_font_face(cr, FONT, CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
    cairo_set_font_size(cr, 8)
    rgba(cr, HOT, 0.9)
    cairo_move_to(cr, 10, 54)
    cairo_rotate(cr, -math.pi / 2)
    cairo_show_text(cr, 'SYS//')
    cairo_restore(cr)

    -- Tag on the bottom edge: filled parallelogram, node name knocked out
    local tag = string.upper(conky_parse('${nodename}')) .. '//NODE-01'
    cairo_select_font_face(cr, FONT, CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
    cairo_set_font_size(cr, 9)
    local te = cairo_text_extents_t:create()
    cairo_text_extents(cr, tag, te)
    local tw = te.x_advance
    cairo_text_extents_t:destroy(te)
    local tx1, ty = w - 56 - tw - 20, h - 16
    rgba(cr, AMBER)
    cairo_move_to(cr, tx1 + 8, ty)
    cairo_line_to(cr, tx1 + tw + 28, ty)
    cairo_line_to(cr, tx1 + tw + 20, h)
    cairo_line_to(cr, tx1, h)
    cairo_close_path(cr)
    cairo_fill(cr)
    cairo_set_source_rgb(cr, 0, 0, 0)
    cairo_move_to(cr, tx1 + 14, h - 4)
    cairo_show_text(cr, tag)

    cairo_destroy(cr)
    cairo_surface_destroy(cs)
end

-- Copy the window into a small image and add it back up-scaled: the blur
-- from the scaling is the glow. Additive, so black stays black.
local function bloom(cr, cs, w, h)
    for _, pass in ipairs(BLOOM) do
        local f, strength = pass[1], pass[2]
        local sw, sh = math.ceil(w / f), math.ceil(h / f)
        local small = cairo_image_surface_create(CAIRO_FORMAT_RGB24, sw, sh)
        local sc = cairo_create(small)
        cairo_scale(sc, 1 / f, 1 / f)
        cairo_set_source_surface(sc, cs, 0, 0)
        cairo_paint(sc)
        cairo_destroy(sc)

        cairo_save(cr)
        cairo_scale(cr, f, f)
        cairo_set_source_surface(cr, small, 0, 0)
        cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_BILINEAR)
        cairo_set_operator(cr, CAIRO_OPERATOR_ADD)
        cairo_paint_with_alpha(cr, strength)
        cairo_restore(cr)
        cairo_surface_destroy(small)
    end
end

-- Tear a horizontal strip sideways and tint its ghost cyan
local function glitch(cr, cs, w, h)
    local y = math.random(60, h - 60)
    local sh = math.random(4, 18)
    local dx = math.random(-14, 14)
    local strip = cairo_image_surface_create(CAIRO_FORMAT_RGB24, w, sh)
    local sc = cairo_create(strip)
    cairo_set_source_surface(sc, cs, 0, -y)
    cairo_paint(sc)
    cairo_destroy(sc)

    cairo_save(cr)
    cairo_rectangle(cr, 44, y, w - 44, sh)
    cairo_clip(cr)
    cairo_set_source_rgb(cr, 0, 0, 0)
    cairo_paint(cr)
    cairo_set_source_surface(cr, strip, dx, y)
    cairo_paint(cr)
    cairo_set_operator(cr, CAIRO_OPERATOR_ADD)
    rgba(cr, CYAN, 0.25)
    cairo_mask_surface(cr, strip, -dx, y)
    cairo_restore(cr)
    cairo_surface_destroy(strip)
end

function conky_cyber_post()
    if conky_window == nil then return end
    local cs, cr = surface()
    local w, h = conky_window.width, conky_window.height

    bloom(cr, cs, w, h)
    if math.random() < GLITCH_CHANCE then glitch(cr, cs, w, h) end

    -- Scanlines
    cairo_set_source_rgba(cr, 0, 0, 0, SCANLINE_ALPHA)
    for y = 0, h, 3 do cairo_rectangle(cr, 0, y, w, 1) end
    cairo_fill(cr)

    cairo_destroy(cr)
    cairo_surface_destroy(cs)
end

-- Footer noise: 16 hex bytes that drift, a few changing each update
local bytes = {}
for i = 1, 16 do bytes[i] = math.random(0, 255) end
function conky_hexstream()
    for _ = 1, 3 do bytes[math.random(1, 16)] = math.random(0, 255) end
    local out = {}
    for i = 1, 16 do out[i] = string.format('%02X', bytes[i]) end
    return table.concat(out, ' ')
end
