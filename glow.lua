-- Amber CRT bloom for Conky 1.22.1 (X11 output)
--
-- Conky lays out the date in black (invisible on the black background) so the
-- window is sized correctly. This script then draws the visible date on top:
-- a stack of wide, faint amber strokes for the bloom, then the crisp text.

require 'cairo'
require 'cairo_xlib'

-- Keep these in step with conky.conf
local TEXT     = '${time %a %d %b %Y}'
local FONT     = 'JetBrains Mono NL'
local OFFSET   = 30          -- same as ${offset N} in conky.text
local COLOUR   = {1.0, 0.690, 0.0}    -- FFB000, P3 amber phosphor

-- Bloom: widest stroke first; each layer adds a little more light
local BLOOM_RADIUS = 16      -- px the glow reaches beyond the letters
local BLOOM_STEP   = 2       -- px between layers
local BLOOM_ALPHA  = 0.045   -- opacity of each layer

function conky_amber_bloom()
    if conky_window == nil then return end

    local text = conky_parse(TEXT)
    if text == nil or text == '' then return end

    local cs = cairo_xlib_surface_create(conky_window.display,
        conky_window.drawable, conky_window.visual,
        conky_window.width, conky_window.height)
    local cr = cairo_create(cs)

    cairo_select_font_face(cr, FONT, CAIRO_FONT_SLANT_NORMAL,
        CAIRO_FONT_WEIGHT_NORMAL)

    -- Match Conky's own font size by fitting the text to the width Conky
    -- reserved for it (same monospaced font, so widths scale exactly)
    local te = cairo_text_extents_t:create()
    cairo_set_font_size(cr, 100)
    cairo_text_extents(cr, text, te)
    local target_w = conky_window.text_width - OFFSET
    local size = 100 * target_w / te.x_advance
    cairo_text_extents_t:destroy(te)
    cairo_set_font_size(cr, size)

    local fe = cairo_font_extents_t:create()
    cairo_font_extents(cr, fe)
    local x = conky_window.text_start_x + OFFSET
    local y = conky_window.text_start_y + fe.ascent
    cairo_font_extents_t:destroy(fe)

    local r, g, b = COLOUR[1], COLOUR[2], COLOUR[3]

    -- Bloom layers
    cairo_move_to(cr, x, y)
    cairo_text_path(cr, text)
    cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND)
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND)
    for w = BLOOM_RADIUS * 2, BLOOM_STEP, -BLOOM_STEP do
        cairo_set_line_width(cr, w)
        cairo_set_source_rgba(cr, r, g, b, BLOOM_ALPHA)
        cairo_stroke_preserve(cr)
    end

    -- Crisp text on top
    cairo_set_source_rgba(cr, r, g, b, 1.0)
    cairo_fill(cr)

    cairo_destroy(cr)
    cairo_surface_destroy(cs)
end
