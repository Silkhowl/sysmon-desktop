-- clock.lua - Orologio analogico minimale (ore e minuti) + data DD-MM-AAAA
-- Disegnato via Cairo all'interno di Conky: zero processi esterni, minimo uso di risorse.

require 'cairo'
-- Conky >= 1.19/1.22 separa cairo_xlib in un modulo dedicato (libcairo_xlib.so)
pcall(require, 'cairo_xlib')

local function draw_clock_and_date(cr, w)
    local r  = 28
    local cx = w - 56
    local cy = 50

    local t = os.date("*t")
    local hours = t.hour % 12
    local mins  = t.min

    -- Angoli in radianti (0 = ore 12, senso orario)
    local min_angle  = (mins / 60.0) * 2.0 * math.pi
    local hour_angle = ((hours + mins / 60.0) / 12.0) * 2.0 * math.pi

    -- 1. Sfondo quadrante leggermente scuro
    cairo_arc(cr, cx, cy, r, 0, 2 * math.pi)
    cairo_set_source_rgba(cr, 0.05, 0.07, 0.10, 0.45)
    cairo_fill(cr)

    -- 2. Bordo esterno sottile (#8FA1B3)
    cairo_set_line_width(cr, 1.3)
    cairo_set_source_rgba(cr, 0.56, 0.63, 0.70, 0.85)
    cairo_arc(cr, cx, cy, r, 0, 2 * math.pi)
    cairo_stroke(cr)

    -- 3. Tacche delle 12 ore
    for i = 0, 11 do
        local a = (i / 12.0) * 2.0 * math.pi
        local inner = (i % 3 == 0) and (r - 5.5) or (r - 3.0)
        local outer = r - 1.5
        cairo_set_line_width(cr, (i % 3 == 0) and 1.5 or 0.9)
        cairo_set_source_rgba(cr, 0.86, 0.90, 0.95, (i % 3 == 0) and 0.9 or 0.55)
        cairo_move_to(cr, cx + inner * math.sin(a), cy - inner * math.cos(a))
        cairo_line_to(cr, cx + outer * math.sin(a), cy - outer * math.cos(a))
        cairo_stroke(cr)
    end

    cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND)

    -- 4. Lancetta delle ore (#DCE6F2)
    local h_len = r * 0.52
    cairo_set_line_width(cr, 2.4)
    cairo_set_source_rgba(cr, 0.86, 0.90, 0.95, 0.95)
    cairo_move_to(cr, cx, cy)
    cairo_line_to(cr, cx + h_len * math.sin(hour_angle), cy - h_len * math.cos(hour_angle))
    cairo_stroke(cr)

    -- 5. Lancetta dei minuti (#DCE6F2)
    local m_len = r * 0.76
    cairo_set_line_width(cr, 1.6)
    cairo_set_source_rgba(cr, 0.86, 0.90, 0.95, 0.95)
    cairo_move_to(cr, cx, cy)
    cairo_line_to(cr, cx + m_len * math.sin(min_angle), cy - m_len * math.cos(min_angle))
    cairo_stroke(cr)

    -- 6. Perno centrale
    cairo_arc(cr, cx, cy, 2.2, 0, 2 * math.pi)
    cairo_set_source_rgba(cr, 0.56, 0.63, 0.70, 1.0)
    cairo_fill(cr)

    -- 7. Data sotto l'orologio in formato DD-MM-AAAA
    local date_str = os.date("%d-%m-%Y")
    cairo_select_font_face(cr, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
    cairo_set_font_size(cr, 10)

    local tx = cx - 32
    if cairo_text_extents_t and cairo_text_extents_t.create then
        local ok, ext = pcall(function()
            local e = cairo_text_extents_t:create()
            cairo_text_extents(cr, date_str, e)
            return e
        end)
        if ok and ext then
            tx = cx - (ext.width / 2 + ext.x_bearing)
        end
    end
    local ty = cy + r + 14

    cairo_set_source_rgba(cr, 0.86, 0.90, 0.95, 0.95)
    cairo_move_to(cr, tx, ty)
    cairo_show_text(cr, date_str)
end

function conky_draw_clock()
    if conky_window == nil or conky_window.display == nil or conky_window.drawable == nil then
        return
    end
    if cairo_xlib_surface_create == nil then
        return
    end
    local cs = cairo_xlib_surface_create(
        conky_window.display,
        conky_window.drawable,
        conky_window.visual,
        conky_window.width,
        conky_window.height
    )
    local cr = cairo_create(cs)

    local updates = tonumber(conky_parse("${updates}")) or 0
    if updates >= 1 then
        draw_clock_and_date(cr, conky_window.width)
    end

    cairo_destroy(cr)
    cairo_surface_destroy(cs)
end
