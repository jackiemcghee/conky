-- Cyberpunk dashboard for conky.conf (Conky 1.22.1, X11 output), 1920 x 900
--
-- conky.text is empty: everything is drawn here, in one post-draw hook.
--   1. sample()   read sensors once per update, push into history rings
--   2. panels     clock, KPI tiles, CPU, thermal, uplink, memory/storage,
--                 process table, netscan radar, syslog feed
--   3. chrome     window frame, bloom, scanlines, the odd glitch
--
-- Layout: fixed columns for a 1920px-wide window, rows sized to its height (see layout()).

require 'cairo'
require 'cairo_xlib'

----------------------------------------------------------------- settings --

local IFACE = 'wlp3s0'
local DISK  = 'nvme0n1'
local HIST_N = 240                 -- samples kept for graphs (one per update)
local LOG_EVERY = 5                -- seconds between journal reads
local SWEEP_PERIOD = 4             -- seconds per radar revolution

local C = {
    amber = {1.000, 0.690, 0.000},   -- FFB000
    pale  = {1.000, 0.824, 0.478},   -- FFD27A
    hot   = {1.000, 0.235, 0.431},   -- FF3C6E
    cyan  = {0.000, 0.882, 1.000},   -- 00E1FF
    dim   = {0.541, 0.353, 0.000},   -- 8A5A00
    faint = {0.420, 0.263, 0.000},   -- 6B4300
}
local FAM = {
    reg   = 'JetBrains Mono NL',
    thin  = 'JetBrains Mono NL Thin',
    xl    = 'JetBrains Mono NL ExtraLight',
    light = 'JetBrains Mono NL Light',
}

local BLOOM = { {3, 0.40}, {8, 0.35} }   -- {downscale, strength}
local SCANLINE_ALPHA = 0.28
local GLITCH_CHANCE  = 1 / 80          -- per fast frame: a burst every ~8 s

------------------------------------------------------------------ helpers --

local function col(cr, c, a) cairo_set_source_rgba(cr, c[1], c[2], c[3], a or 1) end

local function font(cr, face, size, bold)
    cairo_select_font_face(cr, FAM[face] or face, CAIRO_FONT_SLANT_NORMAL,
        bold and CAIRO_FONT_WEIGHT_BOLD or CAIRO_FONT_WEIGHT_NORMAL)
    cairo_set_font_size(cr, size)
end

local te = cairo_text_extents_t:create()
local function twidth(cr, s)
    cairo_text_extents(cr, s, te)
    return te.x_advance
end

-- Draw s with its baseline at y. align: nil/'left', 'right', 'center'.
-- Returns the x just past the text.
local function text(cr, s, x, y, face, size, c, a, align, bold)
    s = tostring(s)
    font(cr, face, size, bold)
    col(cr, c, a)
    local w = twidth(cr, s)
    if align == 'right' then x = x - w elseif align == 'center' then x = x - w / 2 end
    cairo_move_to(cr, x, y)
    cairo_show_text(cr, s)
    return x + w
end

-- Cut s down to fit max_w at the current font, with an ellipsis
local function fit(cr, s, max_w)
    if twidth(cr, s) <= max_w then return s end
    while #s > 1 and twidth(cr, s .. '…') > max_w do s = s:sub(1, -2) end
    return s .. '…'
end

local function P(s) return conky_parse(s) or '' end
local function N(s) return tonumber(P(s)) or 0 end

local function readf(path)
    local f = io.open(path)
    if not f then return nil end
    local s = f:read('*a')
    f:close()
    return s
end

local function sh(cmd)
    local f = io.popen(cmd)
    if not f then return '' end
    local s = f:read('*a')
    f:close()
    return s
end

local function human(bytes, per)
    local units = {'B', 'KiB', 'MiB', 'GiB', 'TiB'}
    local i = 1
    while bytes >= 1024 and i < #units do bytes = bytes / 1024; i = i + 1 end
    local s = (i == 1) and string.format('%.0f', bytes) or string.format('%.1f', bytes)
    return s .. ' ' .. units[i] .. (per and '/s' or '')
end

local function hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end
    return h
end

----------------------------------------------------------------- sampling --

local S = {}            -- latest readings
local hist = {}         -- name -> ring of numbers
local last = {}         -- previous counter values, for rates
local logs = {}
local conns = {}
local seconds = 0       -- slow frames drawn (data + panels, once a second)
local ticks = 0         -- fast frames drawn (animation, every update)
local HOST = sh('hostname -f'):gsub('%s+$', '')

local function push(name, v)
    local h = hist[name] or {}
    hist[name] = h
    h[#h + 1] = v
    if #h > HIST_N then table.remove(h, 1) end
    return h
end

local function rate(key, value, dt)
    local prev = last[key]
    last[key] = value
    if prev == nil or value < prev then return 0 end
    return (value - prev) / dt
end

local function read_logs()
    local raw = sh('journalctl -q -n 80 -o short --no-pager 2>/dev/null')
    local out = {}
    for line in raw:gmatch('[^\n]+') do
        -- "Dec 23 06:22:25 sushi ident[pid]: message"
        local t, ident, msg = line:match('^%a+ +%d+ (%d+:%d+:%d+) %S+ ([^:]+): (.*)$')
        if t then
            ident = ident:gsub('%[%d+%]$', '')
            local prev = out[#out]
            if prev and prev.ident == ident and prev.msg == msg then
                prev.n = prev.n + 1
                prev.t = t
            else
                out[#out + 1] = {t = t, ident = ident, msg = msg, n = 1}
            end
        end
    end
    logs = out
end

local function read_conns()
    local out = {}
    for _, file in ipairs({'/proc/net/tcp', '/proc/net/tcp6'}) do
        local raw = readf(file) or ''
        for rem, st in raw:gmatch('%s+%d+: %x+:%x+ (%x+:%x+) (%x%x)') do
            if st == '01' then
                local addr, port = rem:match('(%x+):(%x+)')
                local loop = addr == '0100007F' or addr == '00000000000000000000000001000000'
                    or addr:sub(-8) == '0100007F'
                out[#out + 1] = {key = addr, port = tonumber(port, 16), loop = loop}
            end
        end
    end
    conns = out
end

-- CPU busy % for the whole machine and each thread, from /proc/stat, over
-- the time since the last call. Done here rather than with ${cpu} so conky
-- doesn't recompute it on every 0.1 s tick.
local function read_cpu()
    local total, cores = 0, {}
    for name, rest in (readf('/proc/stat') or ''):gmatch('(cpu%d*) ([%d ]+)') do
        local f = {}
        for v in rest:gmatch('%d+') do f[#f + 1] = tonumber(v) end
        local all = 0
        for i = 1, 8 do all = all + (f[i] or 0) end
        local idle = f[4] + (f[5] or 0)
        local p = last['stat_' .. name]
        last['stat_' .. name] = {all, idle}
        local pct = 0
        if p and all > p[1] then pct = 100 * (1 - (idle - p[2]) / (all - p[1])) end
        if name == 'cpu' then total = pct else cores[tonumber(name:sub(4)) + 1] = pct end
    end
    return total, cores
end

-- Top 10 processes by CPU since the last call, top-style (100% = one
-- thread). One `cat` of every /proc/PID/stat, instead of conky's ${top}
-- rescanning the process table on every tick.
local CLK_TCK, PAGE = 100, 4096
local MEM_TOTAL = tonumber((readf('/proc/meminfo') or ''):match('MemTotal:%s+(%d+)')) or 1
local prev_ticks = {}
local function read_top(dt)
    local ticks, list = {}, {}
    for line in sh('cat /proc/[0-9]*/stat 2>/dev/null'):gmatch('[^\n]+') do
        local pid, name, rest = line:match('^(%d+) %((.*)%) %a (.*)$')
        if pid then
            local f = {}
            for v in rest:gmatch('%S+') do f[#f + 1] = v end
            -- rest starts at field 4 (ppid): utime 14, stime 15, rss 24
            local t = (tonumber(f[11]) or 0) + (tonumber(f[12]) or 0)
            ticks[pid] = t
            local p = prev_ticks[pid]
            list[#list + 1] = {
                pid = pid, name = name,
                cpu = p and (t - p) / CLK_TCK / dt * 100 or 0,
                mem = (tonumber(f[21]) or 0) * PAGE / 1024 / MEM_TOTAL * 100,
            }
        end
    end
    prev_ticks = ticks
    table.sort(list, function(a, b)
        if a.cpu ~= b.cpu then return a.cpu > b.cpu end
        return a.mem > b.mem
    end)
    local top = {}
    for i = 1, math.min(10, #list) do top[i] = list[i] end
    return top
end

local last_uptime
local function sample()
    local up = tonumber((readf('/proc/uptime') or ''):match('^[%d.]+')) or 0
    local dt = (last_uptime and up > last_uptime) and (up - last_uptime) or 1
    last_uptime = up

    S.cpu, S.cores = read_cpu()
    S.freq  = N('${freq_g}')
    S.load  = P('${loadavg}')
    S.procs = P('${processes}')
    S.run   = P('${running_processes}')
    S.threads = P('${threads}')

    S.t_cpu  = N('${hwmon k10temp temp 1}')
    S.t_gpu  = N('${hwmon amdgpu temp 1}')
    S.t_nvme = N('${hwmon nvme temp 1}')
    S.t_wifi = N('${hwmon iwlwifi_1 temp 1}')
    S.gpu_w  = N('${hwmon amdgpu power 1 0.000001 1}')
    S.gpu_mhz = N('${hwmon amdgpu freq 1 0.000001 0}')

    S.mem, S.mem_used, S.mem_max = N('${memperc}'), P('${mem}'), P('${memmax}')
    S.swap, S.swap_used, S.swap_max = N('${swapperc}'), P('${swap}'), P('${swapmax}')
    S.root, S.root_used, S.root_size = N('${fs_used_perc /}'), P('${fs_used /}'), P('${fs_size /}')
    S.efi, S.efi_used, S.efi_size = N('${fs_used_perc /boot/efi}'), P('${fs_used /boot/efi}'), P('${fs_size /boot/efi}')

    S.bat, S.bat_status, S.bat_time = N('${battery_percent BAT0}'),
        P('${battery_status BAT0}'), P('${battery_time BAT0}')

    S.ssid = P('${wireless_essid ' .. IFACE .. '}')
    S.sig  = N('${wireless_link_qual_perc ' .. IFACE .. '}')
    S.ip   = P('${addr ' .. IFACE .. '}')
    S.gw   = P('${gw_ip}')

    S.uptime = P('${uptime}')
    S.kernel = P('${kernel}')

    local base = '/sys/class/net/' .. IFACE .. '/statistics/'
    S.rx_total = tonumber(readf(base .. 'rx_bytes')) or 0
    S.tx_total = tonumber(readf(base .. 'tx_bytes')) or 0
    S.rx = rate('rx', S.rx_total, dt)
    S.tx = rate('tx', S.tx_total, dt)

    local ds = (readf('/proc/diskstats') or ''):match('%s' .. DISK .. ' ([%d ]+)')
    if ds then
        local f = {}
        for v in ds:gmatch('%d+') do f[#f + 1] = tonumber(v) end
        S.dr = rate('dr', f[3] * 512, dt)
        S.dw = rate('dw', f[7] * 512, dt)
    else
        S.dr, S.dw = 0, 0
    end

    S.top = read_top(dt)

    push('cpu', S.cpu); push('mem', S.mem); push('tcpu', S.t_cpu)
    push('rx', S.rx); push('tx', S.tx); push('dr', S.dr); push('dw', S.dw)
    push('bat', S.bat)

    if seconds % LOG_EVERY == 1 then read_logs() end
    read_conns()
end

--------------------------------------------------------------- primitives --

-- Panel frame with a chamfered top-right corner and a header.
-- Returns the content box.
local function panel(cr, x, y, w, h, title, sub)
    local ch = 14
    cairo_set_line_width(cr, 1)
    cairo_move_to(cr, x + 0.5, y + 0.5)
    cairo_line_to(cr, x + w - ch, y + 0.5)
    cairo_line_to(cr, x + w - 0.5, y + ch)
    cairo_line_to(cr, x + w - 0.5, y + h - 0.5)
    cairo_line_to(cr, x + 0.5, y + h - 0.5)
    cairo_close_path(cr)
    col(cr, C.amber, 0.035); cairo_fill_preserve(cr)
    col(cr, C.faint, 0.9); cairo_stroke(cr)

    -- brackets on top-left and bottom-right
    cairo_set_line_width(cr, 2)
    col(cr, C.amber)
    cairo_move_to(cr, x + 1, y + 14); cairo_line_to(cr, x + 1, y + 1); cairo_line_to(cr, x + 14, y + 1)
    cairo_move_to(cr, x + w - 1, y + h - 14); cairo_line_to(cr, x + w - 1, y + h - 1); cairo_line_to(cr, x + w - 14, y + h - 1)
    cairo_stroke(cr)

    if title then
        col(cr, C.hot)
        cairo_rectangle(cr, x + 10, y + 10, 3, 14)
        cairo_fill(cr)
        local tx = text(cr, title, x + 20, y + 22, 'reg', 12, C.amber, 1, nil, true)
        if sub and sub ~= '' then text(cr, sub, tx + 10, y + 22, 'reg', 9, C.dim) end
        cairo_set_line_width(cr, 1)
        col(cr, C.faint, 0.6)
        cairo_move_to(cr, x + 10, y + 31.5); cairo_line_to(cr, x + w - 18, y + 31.5)
        cairo_stroke(cr)
        return x + 12, y + 40, w - 24, h - 52
    end
    return x + 12, y + 12, w - 24, h - 24
end

-- Large reading at the right end of a panel header
local function header_value(cr, x, y, w, s, c)
    text(cr, s, x + w - 20, y + 23, 'reg', 13, c or C.pale, 1, 'right', true)
end

-- Horizontal segmented bar
local function hbar(cr, x, y, w, h, frac, c)
    local seg, gap = 5, 2
    local n = math.floor((w + gap) / (seg + gap))
    local lit = math.floor(n * math.max(0, math.min(1, frac)) + 0.5)
    for i = 0, n - 1 do
        if i < lit then
            col(cr, (frac > 0.85 and i >= lit - 4) and C.hot or c, 0.95)
        else
            col(cr, C.faint, 0.35)
        end
        cairo_rectangle(cr, x + i * (seg + gap), y, seg, h)
        cairo_fill(cr)
    end
end

-- Vertical segmented bar, filling upward
local function vbar(cr, x, y, w, h, frac, c)
    local seg, gap = 4, 2
    local n = math.floor((h + gap) / (seg + gap))
    local lit = math.floor(n * math.max(0, math.min(1, frac)) + 0.5)
    for i = 0, n - 1 do
        if i < lit then
            local cc = c
            if i >= n * 0.85 then cc = C.hot elseif i >= n * 0.6 then cc = C.pale end
            col(cr, cc, 0.95)
        else
            col(cr, C.faint, 0.3)
        end
        cairo_rectangle(cr, x, y + h - (i + 1) * (seg + gap) + gap, w, seg)
        cairo_fill(cr)
    end
end

local function maxof(data, floor)
    local m = floor or 1
    for _, v in ipairs(data or {}) do if v > m then m = v end end
    return m
end

-- Area graph of a history ring. dir = 1 grows up from the bottom edge,
-- dir = -1 grows down from the top edge (for mirrored pairs).
local function graph(cr, x, y, w, h, data, max, c, dir, grid)
    dir = dir or 1
    if grid ~= false then
        cairo_set_line_width(cr, 1)
        col(cr, C.faint, 0.3)
        for i = 1, 3 do
            local gy = math.floor(y + h * i / 4) + 0.5
            cairo_move_to(cr, x, gy); cairo_line_to(cr, x + w, gy)
        end
        for gx = x + w, x, -40 do
            cairo_move_to(cr, math.floor(gx) + 0.5, y); cairo_line_to(cr, math.floor(gx) + 0.5, y + h)
        end
        cairo_stroke(cr)
    end
    if not data or #data < 2 then return end

    local n = #data
    local step = w / (HIST_N - 1)
    local x0 = x + w - (n - 1) * step
    local base = dir == 1 and (y + h) or y
    local function py(v) return base - dir * math.min(1, v / max) * h end

    cairo_move_to(cr, x0, base)
    for i = 1, n do cairo_line_to(cr, x0 + (i - 1) * step, py(data[i])) end
    cairo_line_to(cr, x + w, base)
    cairo_close_path(cr)
    local pat = cairo_pattern_create_linear(0, base - dir * h, 0, base)
    cairo_pattern_add_color_stop_rgba(pat, 0, c[1], c[2], c[3], 0.45)
    cairo_pattern_add_color_stop_rgba(pat, 1, c[1], c[2], c[3], 0.03)
    cairo_set_source(cr, pat)
    cairo_fill(cr)
    cairo_pattern_destroy(pat)

    cairo_set_line_width(cr, 1.5)
    col(cr, c)
    cairo_move_to(cr, x0, py(data[1]))
    for i = 2, n do cairo_line_to(cr, x0 + (i - 1) * step, py(data[i])) end
    cairo_stroke(cr)

    cairo_arc(cr, x + w, py(data[n]), 3, 0, 2 * math.pi)
    cairo_fill(cr)
end

-- Ticked arc gauge, 270 degrees, opening at the bottom
local function arcgauge(cr, cx, cy, r, frac, c, value, unit, label)
    local a0, sweep, ticks = 0.75 * math.pi, 1.5 * math.pi, 48
    frac = math.max(0, math.min(1, frac))
    cairo_set_line_width(cr, 3)
    for i = 0, ticks - 1 do
        local f = i / (ticks - 1)
        local a = a0 + sweep * f
        if f <= frac then
            col(cr, f > 0.8 and C.hot or (f > 0.6 and C.pale or c), 0.95)
        else
            col(cr, C.faint, 0.35)
        end
        cairo_move_to(cr, cx + math.cos(a) * (r - 10), cy + math.sin(a) * (r - 10))
        cairo_line_to(cr, cx + math.cos(a) * r, cy + math.sin(a) * r)
        cairo_stroke(cr)
    end
    cairo_set_line_width(cr, 1)
    col(cr, C.faint, 0.7)
    cairo_arc(cr, cx, cy, r - 16, a0, a0 + sweep)
    cairo_stroke(cr)
    -- needle tip
    local a = a0 + sweep * frac
    col(cr, C.pale)
    cairo_arc(cr, cx + math.cos(a) * (r - 16), cy + math.sin(a) * (r - 16), 3, 0, 2 * math.pi)
    cairo_fill(cr)

    local vx = text(cr, value, cx - 6, cy + 10, 'thin', 34, C.pale, 1, 'center')
    text(cr, unit, vx + 2, cy - 6, 'reg', 11, C.dim)
    text(cr, label, cx, cy + r - 4, 'reg', 10, c, 1, 'center', true)
end

------------------------------------------------------------------- panels --

local function clock_panel(cr, x, y, w, h)
    local cx, cy = panel(cr, x, y, w, h)
    local ex = text(cr, P('${time %H:%M}'), cx + 6, cy + 88, 'thin', 104, C.pale)
    text(cr, P('${time :%S}'), ex + 2, cy + 88, 'light', 38, C.dim)
    text(cr, P('${time %a %d %b %Y}'), cx + 8, cy + 136, 'xl', 30, C.amber)

    -- hostname, then labelled uptime
    text(cr, HOST, cx + 318, cy + 112, 'xl', 17, C.amber)
    text(cr, 'Uptime ' .. S.uptime, cx + 318, cy + 136, 'xl', 17, C.amber)

    -- status column
    local sx = cx + 452
    local blink = (seconds % 2 == 0)
    text(cr, '●', sx, cy + 14, 'reg', 9, C.hot, blink and 1 or 0.25)
    text(cr, 'LINK ESTABLISHED', sx + 14, cy + 14, 'reg', 9, C.dim, 1, nil, true)
    text(cr, 'CYCLE  ' .. P('${time %Y.%j}'), sx, cy + 32, 'reg', 9, C.dim)
    text(cr, 'ZONE   ' .. P('${time %Z %z}'), sx, cy + 48, 'reg', 9, C.dim)
    text(cr, 'SECTOR ' .. P('${time %H}') .. '/24', sx, cy + 64, 'reg', 9, C.dim)
    text(cr, string.format('TICK   %06d', seconds), sx, cy + 80, 'reg', 9, C.dim)
end

local function tile(cr, x, y, w, h, label, value, unit, sub, data, max, c)
    local cx, cy, cw, ch = panel(cr, x, y, w, h)
    text(cr, label, cx + 2, cy + 10, 'reg', 10, C.dim, 1, nil, true)
    local vx = text(cr, value, cx, cy + 62, 'light', 46, c)
    text(cr, unit, vx + 4, cy + 62, 'reg', 15, C.dim)
    text(cr, sub, cx + 2, cy + 82, 'reg', 9, C.dim)
    graph(cr, cx, cy + 92, cw, ch - 92, data, max, c, 1, false)
end

local function tiles(cr, x, y, w, h)
    local n, g = 5, 12
    local tw = math.floor((w - g * (n - 1)) / n)
    local defs = {
        {'CPU LOAD', string.format('%.0f', S.cpu), '%',
            string.format('%.2f GHz · LOAD %s', S.freq, S.load:match('^%S+') or ''), hist.cpu, 100, C.amber},
        {'CORE TEMP', string.format('%.0f', S.t_cpu), '°C',
            'k10temp · Tctl', hist.tcpu, 100, S.t_cpu > 75 and C.hot or C.pale},
        {'MEMORY', string.format('%.0f', S.mem), '%',
            S.mem_used .. ' / ' .. S.mem_max, hist.mem, 100, C.cyan},
        {'DOWNLINK', human(S.rx):match('^(%S+)'), human(S.rx):match('%S+$') .. '/s',
            'UP ' .. human(S.tx, true), hist.rx, maxof(hist.rx, 1024) * 1.15, C.cyan},
        {'POWER', string.format('%.0f', S.bat), '%',
            'BAT0 · ' .. S.bat_status .. (S.bat_time ~= '' and (' · ' .. S.bat_time) or ''),
            hist.bat, 100, S.bat < 20 and C.hot or C.amber},
    }
    for i, d in ipairs(defs) do
        local tx = x + (i - 1) * (tw + g)
        local ww = (i == n) and (x + w - tx) or tw
        tile(cr, tx, y, ww, h, table.unpack(d))
    end
end

local function cpu_panel(cr, x, y, w, h)
    local cx, cy, cw, ch = panel(cr, x, y, w, h, 'CPU', 'RYZEN 7 5700U · ZEN2 · 8C/16T')
    header_value(cr, x, y, w, string.format('%.0f°C', S.t_cpu), S.t_cpu > 75 and C.hot or C.pale)

    local stats = {
        {'LOAD', string.format('%.0f%%', S.cpu)}, {'CLK', string.format('%.2fGHz', S.freq)},
        {'AVG', S.load}, {'TASKS', S.procs}, {'THREADS', S.threads}, {'RUN', S.run},
    }
    local sx = cx
    for _, s in ipairs(stats) do
        local lx = text(cr, s[1] .. ' ', sx, cy + 10, 'reg', 10, C.dim)
        sx = text(cr, s[2], lx, cy + 10, 'reg', 10, C.amber) + 18
    end

    graph(cr, cx, cy + 22, cw, 140, hist.cpu, 100, C.amber)
    text(cr, '100', cx + 4, cy + 34, 'reg', 8, C.faint)
    text(cr, string.format('−%ds', HIST_N), cx + 4, cy + 158, 'reg', 8, C.faint)

    -- per-thread equalizer
    local ey, eh = cy + 176, ch - 196
    local colw = cw / 16
    for i = 1, 16 do
        local bx = cx + (i - 1) * colw
        vbar(cr, bx + 6, ey, colw - 12, eh, S.cores[i] / 100, C.amber)
        text(cr, string.format('%02d', i - 1), bx + colw / 2, ey + eh + 14, 'reg', 8, C.dim, 1, 'center')
    end
end

local function thermal_panel(cr, x, y, w, h)
    local cx, cy, cw, ch = panel(cr, x, y, w, h, 'THERMAL', 'SENSOR ARRAY')
    local hot = math.max(S.t_cpu, S.t_gpu, S.t_nvme, S.t_wifi)
    header_value(cr, x, y, w, string.format('MAX %.0f°C', hot), hot > 75 and C.hot or C.pale)
    local g = {
        {S.t_cpu, 'CPU'}, {S.t_gpu, string.format('GPU %.1fW', S.gpu_w)},
        {S.t_nvme, 'NVME'}, {S.t_wifi, 'WIFI'},
    }
    local gw, gh = cw / 2, ch / 2
    for i, d in ipairs(g) do
        local gx = cx + ((i - 1) % 2) * gw + gw / 2
        local gy = cy + math.floor((i - 1) / 2) * gh + gh / 2 + 4
        arcgauge(cr, gx, gy, 62, d[1] / 100, C.amber, string.format('%.0f', d[1]), '°C', d[2])
    end
end

local function net_panel(cr, x, y, w, h)
    local cx, cy, cw, ch = panel(cr, x, y, w, h, 'UPLINK', S.ssid .. ' · ' .. IFACE)
    header_value(cr, x, y, w, string.format('SIG %.0f%%', S.sig), S.sig < 30 and C.hot or C.cyan)

    local stats = {
        {'ADDR', S.ip}, {'GW', S.gw},
        {'RX', human(S.rx_total)}, {'TX', human(S.tx_total)},
    }
    local sx = cx
    for _, s in ipairs(stats) do
        local lx = text(cr, s[1] .. ' ', sx, cy + 10, 'reg', 10, C.dim)
        sx = text(cr, s[2], lx, cy + 10, 'reg', 10, C.cyan) + 22
    end

    local gy, gh = cy + 22, ch - 46
    local half = gh / 2
    local rmax = maxof(hist.rx, 4096) * 1.15
    local tmax = maxof(hist.tx, 4096) * 1.15
    graph(cr, cx, gy, cw, half, hist.rx, rmax, C.cyan, 1)
    graph(cr, cx, gy + half, cw, half, hist.tx, tmax, C.hot, -1)
    cairo_set_line_width(cr, 1)
    col(cr, C.dim)
    cairo_move_to(cr, cx, math.floor(gy + half) + 0.5); cairo_line_to(cr, cx + cw, math.floor(gy + half) + 0.5)
    cairo_stroke(cr)

    text(cr, '▼ ' .. human(S.rx, true), cx + 6, gy + 22, 'light', 20, C.cyan)
    text(cr, 'PEAK ' .. human(rmax / 1.15, true), cx + 6, gy + 38, 'reg', 9, C.dim)
    text(cr, '▲ ' .. human(S.tx, true), cx + 6, gy + gh - 10, 'light', 20, C.hot)
    text(cr, 'PEAK ' .. human(tmax / 1.15, true), cx + 6, gy + gh - 34, 'reg', 9, C.dim)

    text(cr, string.format('TCP ESTABLISHED %d', #conns), cx, cy + ch - 4, 'reg', 9, C.dim)
    text(cr, 'WINDOW ' .. HIST_N .. 's', cx + cw, cy + ch - 4, 'reg', 9, C.dim, 1, 'right')
end

local function storage_panel(cr, x, y, w, h)
    local cx, cy, cw, ch = panel(cr, x, y, w, h, 'MEMORY', 'STORAGE · SAMSUNG 980')
    header_value(cr, x, y, w, string.format('NVME %.0f°C', S.t_nvme))
    local rows = {
        {'RAM',  S.mem / 100,  S.mem_used .. '/' .. S.mem_max, C.cyan},
        {'SWAP', S.swap / 100, S.swap_used .. '/' .. S.swap_max, C.cyan},
        {'ROOT', S.root / 100, S.root_used .. '/' .. S.root_size, C.amber},
        {'EFI',  S.efi / 100,  S.efi_used .. '/' .. S.efi_size, C.amber},
    }
    for i, r in ipairs(rows) do
        local ry = cy + (i - 1) * 24
        text(cr, r[1], cx, ry + 10, 'reg', 10, C.dim, 1, nil, true)
        hbar(cr, cx + 46, ry + 2, cw - 46 - 150, 9, r[2], r[4])
        text(cr, r[3], cx + cw, ry + 10, 'reg', 10, C.amber, 1, 'right')
    end

    local gy = cy + 102
    local gh = ch - 102
    local half = gh / 2
    local rmax = maxof(hist.dr, 65536) * 1.15
    local wmax = maxof(hist.dw, 65536) * 1.15
    graph(cr, cx, gy, cw, half, hist.dr, rmax, C.amber, 1)
    graph(cr, cx, gy + half, cw, half, hist.dw, wmax, C.hot, -1)
    text(cr, 'READ ' .. human(S.dr, true), cx + 6, gy + 16, 'reg', 10, C.amber)
    text(cr, 'WRITE ' .. human(S.dw, true), cx + 6, gy + gh - 8, 'reg', 10, C.hot)
end

local function proc_panel(cr, x, y, w, h)
    local cx, cy, cw, ch = panel(cr, x, y, w, h, 'PROCESS TABLE', S.procs .. ' TASKS · ' .. S.run .. ' ACTIVE')
    local colx = {pid = cx, name = cx + 70, bar = cx + cw - 250, cpu = cx + cw - 70, mem = cx + cw}
    text(cr, 'PID', colx.pid, cy + 8, 'reg', 8, C.faint, 1, nil, true)
    text(cr, 'NAME', colx.name, cy + 8, 'reg', 8, C.faint, 1, nil, true)
    text(cr, 'CPU%', colx.cpu, cy + 8, 'reg', 8, C.faint, 1, 'right', true)
    text(cr, 'MEM%', colx.mem, cy + 8, 'reg', 8, C.faint, 1, 'right', true)
    local top = math.max(1, S.top[1] and S.top[1].cpu or 1)
    for i, p in ipairs(S.top) do
        local ry = cy + 8 + i * 22
        local c = (i == 1) and C.pale or C.amber
        text(cr, p.pid, colx.pid, ry, 'reg', 11, C.dim)
        font(cr, 'reg', 11)
        text(cr, fit(cr, p.name, colx.bar - colx.name - 12), colx.name, ry, 'reg', 11, c)
        hbar(cr, colx.bar, ry - 8, 150, 7, p.cpu / top, C.amber)
        text(cr, string.format('%.2f', p.cpu), colx.cpu, ry, 'reg', 11, c, 1, 'right')
        text(cr, string.format('%.2f', p.mem), colx.mem, ry, 'reg', 11, C.cyan, 1, 'right')
    end
end

local RADAR                     -- radar geometry, set by radar_panel
local function radar_panel(cr, x, y, w, h)
    local cx, cy, cw, ch = panel(cr, x, y, w, h, 'NETSCAN', 'TCP')
    header_value(cr, x, y, w, tostring(#conns), C.cyan)
    local ox, oy = cx + cw / 2, cy + ch / 2
    local r = math.min(cw, ch) / 2 - 4

    cairo_set_line_width(cr, 1)
    col(cr, C.faint, 0.8)
    for i = 1, 4 do cairo_arc(cr, ox, oy, r * i / 4, 0, 2 * math.pi); cairo_new_sub_path(cr) end
    cairo_stroke(cr)
    col(cr, C.faint, 0.6)
    cairo_move_to(cr, ox - r, oy); cairo_line_to(cr, ox + r, oy)
    cairo_move_to(cr, ox, oy - r); cairo_line_to(cr, ox, oy + r)
    cairo_stroke(cr)

    RADAR = {ox = ox, oy = oy, r = r}
end

-- Drawn on every fast frame, over the cached panel. Angle comes from the
-- clock, so the speed is the same whatever the frame rate.
local function radar_sweep(cr, now)
    local R = RADAR
    if not R then return end
    local ox, oy, r = R.ox, R.oy, R.r
    local sweep = (now % SWEEP_PERIOD) / SWEEP_PERIOD * 2 * math.pi

    -- fading trail, 60 degrees long
    for i = 0, 19 do
        local a1 = sweep - i * math.pi / 60
        cairo_move_to(cr, ox, oy)
        cairo_arc(cr, ox, oy, r, a1 - math.pi / 60, a1)
        cairo_close_path(cr)
        col(cr, C.cyan, 0.26 * (1 - i / 20))
        cairo_fill(cr)
    end
    -- beam, with a soft halo since it misses the cached bloom
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND)
    for _, lw in ipairs({{7, 0.12}, {4, 0.2}, {1.5, 1}}) do
        cairo_set_line_width(cr, lw[1])
        col(cr, C.cyan, lw[2])
        cairo_move_to(cr, ox, oy)
        cairo_line_to(cr, ox + math.cos(sweep) * r, oy + math.sin(sweep) * r)
        cairo_stroke(cr)
    end

    -- one blip per connection: bearing from the remote address, range from
    -- its port. Brightest just after the beam passes.
    for _, c in ipairs(conns) do
        local a = (hash(c.key) % 3600) / 3600 * 2 * math.pi
        local d = r * (0.18 + 0.78 * ((c.port * 7919) % 1000) / 1000)
        local behind = (sweep - a) % (2 * math.pi)
        local glow = 1 - behind / (2 * math.pi) * 0.8
        local bx, by = ox + math.cos(a) * d, oy + math.sin(a) * d
        local c1 = c.loop and C.amber or C.cyan
        col(cr, c1, glow * 0.25)
        cairo_arc(cr, bx, by, c.loop and 5 or 7, 0, 2 * math.pi)
        cairo_fill(cr)
        col(cr, c1, glow)
        cairo_arc(cr, bx, by, c.loop and 2 or 3, 0, 2 * math.pi)
        cairo_fill(cr)
    end
end

local function log_panel(cr, x, y, w, h)
    local cx, cy, cw, ch = panel(cr, x, y, w, h, 'SYSLOG', 'JOURNAL · USER')
    local lh = 17
    local n = math.floor(ch / lh)
    local first = math.max(1, #logs - n + 1)
    font(cr, 'reg', 10)
    for i = first, #logs do
        local e = logs[i]
        local row = i - first
        local ry = cy + 8 + row * lh
        local age = (#logs - i) / n
        local a = 1 - age * 0.7
        local ex = text(cr, e.t, cx, ry, 'reg', 10, C.dim, a)
        font(cr, 'reg', 10)
        local id = fit(cr, e.ident, 110)
        ex = text(cr, id, ex + 8, ry, 'reg', 10, C.cyan, a)
        local suffix = e.n > 1 and ('×' .. e.n) or ''
        local sw = 0
        if suffix ~= '' then
            font(cr, 'reg', 10, true)
            sw = twidth(cr, suffix) + 6
            text(cr, suffix, cx + cw, ry, 'reg', 10, C.hot, a, 'right', true)
        end
        font(cr, 'reg', 10)
        text(cr, fit(cr, e.msg, cx + cw - sw - ex - 8), ex + 8, ry, 'reg', 10,
            (i == #logs) and C.pale or C.amber, a)
    end
end

------------------------------------------------------------------- chrome --

local hexbytes = {}
for i = 1, 24 do hexbytes[i] = math.random(0, 255) end
local function hexstream()
    for _ = 1, 4 do hexbytes[math.random(1, #hexbytes)] = math.random(0, 255) end
    local out = {}
    for i = 1, #hexbytes do out[i] = string.format('%02X', hexbytes[i]) end
    return table.concat(out, ' ')
end

local function frame(cr, w, h)
    cairo_set_line_width(cr, 1)
    col(cr, C.faint, 0.9)
    cairo_rectangle(cr, 3.5, 3.5, w - 7, h - 7)
    cairo_stroke(cr)
    -- bottom edge: hex noise on the left, node tag on the right
    text(cr, '> ' .. hexstream(), 20, h - 2, 'reg', 8, C.faint)
    text(cr, 'KERNEL ' .. S.kernel .. ' // DEBIAN 13 TRIXIE', w / 2, h - 2, 'reg', 8, C.faint, 1, 'center')
    local tag = string.upper(P('${nodename}')) .. '//NODE-01'
    font(cr, 'reg', 9, true)
    local tw = twidth(cr, tag)
    local x1 = w - 40 - tw - 28
    col(cr, C.amber)
    cairo_move_to(cr, x1 + 8, h - 13); cairo_line_to(cr, x1 + tw + 28, h - 13)
    cairo_line_to(cr, x1 + tw + 20, h); cairo_line_to(cr, x1, h)
    cairo_close_path(cr); cairo_fill(cr)
    text(cr, tag, x1 + 14, h - 3, 'reg', 9, {0, 0, 0}, 1, nil, true)
end

-- Copy the window down once, blur by scaling, add it back up: phosphor bloom
local function bloom(cr, cs, w, h)
    local src, sw, sh, scale = cs, w, h, 1
    local smalls = {}
    for _, pass in ipairs(BLOOM) do
        local f = pass[1]
        local nw, nh = math.ceil(w / f), math.ceil(h / f)
        local small = cairo_image_surface_create(CAIRO_FORMAT_RGB24, nw, nh)
        local sc = cairo_create(small)
        cairo_scale(sc, nw / sw, nh / sh)
        cairo_set_source_surface(sc, src, 0, 0)
        cairo_paint(sc)
        cairo_destroy(sc)
        smalls[#smalls + 1] = {small, f, pass[2]}
        src, sw, sh = small, nw, nh
    end
    for _, s in ipairs(smalls) do
        cairo_save(cr)
        cairo_scale(cr, s[2], s[2])
        cairo_set_source_surface(cr, s[1], 0, 0)
        cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_BILINEAR)
        cairo_set_operator(cr, CAIRO_OPERATOR_ADD)
        cairo_paint_with_alpha(cr, s[3])
        cairo_restore(cr)
        cairo_surface_destroy(s[1])
    end
end

-- Glitch: a burst lasting a few fast frames. Each frame tears 1-3 strips
-- sideways (copied from the cached layer, so nothing is read back from the
-- window) and washes them cyan.
local burst = 0
local function glitch(cr, cache, w, h)
    if burst == 0 then
        if math.random() < GLITCH_CHANCE then burst = math.random(2, 5) else return end
    end
    burst = burst - 1
    for _ = 1, math.random(1, 3) do
        local y = math.random(20, h - 40)
        local sh = math.random(3, 24)
        local dx = math.random(-28, 28)
        cairo_save(cr)
        cairo_rectangle(cr, 0, y, w, sh)
        cairo_clip(cr)
        cairo_set_source_rgb(cr, 0, 0, 0)
        cairo_paint(cr)
        cairo_set_source_surface(cr, cache, dx, 0)
        cairo_paint(cr)
        cairo_set_operator(cr, CAIRO_OPERATOR_ADD)
        col(cr, math.random() < 0.7 and C.cyan or C.hot, 0.14)
        cairo_paint(cr)
        cairo_restore(cr)
    end
end

-- Scanlines over the whole window. The radar circle is animated on the fast
-- layer, so the cached layer leaves it out (inside = false) and the fast
-- layer covers just the circle (inside = true), never darkening it twice.
local function scanlines(cr, w, h, inside)
    cairo_save(cr)
    if RADAR then
        local R = RADAR
        if inside then
            cairo_arc(cr, R.ox, R.oy, R.r + 8, 0, 2 * math.pi)
        else
            cairo_rectangle(cr, 0, 0, w, h)
            cairo_new_sub_path(cr)
            cairo_arc(cr, R.ox, R.oy, R.r + 8, 0, 2 * math.pi)
            cairo_set_fill_rule(cr, CAIRO_FILL_RULE_EVEN_ODD)
        end
        cairo_clip(cr)
        cairo_set_fill_rule(cr, CAIRO_FILL_RULE_WINDING)
    end
    cairo_set_source_rgba(cr, 0, 0, 0, SCANLINE_ALPHA)
    for y = 0, h, 3 do cairo_rectangle(cr, 0, y, w, 1) end
    cairo_fill(cr)
    cairo_restore(cr)
end

--------------------------------------------------------------------- main --

-- Grid: 14px outer padding, 12px gutters. Columns are fixed for a
-- 1920px-wide window; the middle and bottom rows share whatever height is
-- left after the 170px top row, 55/45.
local function layout(h)
    local pad, gap, top = 14, 12, 170
    local rest = h - 2 * pad - 2 * gap - top
    local mid = math.floor(rest * 0.55)
    local bot = rest - mid
    local y1 = pad + top + gap
    local y2 = y1 + mid + gap
    return {
        clock   = {14, pad, 620, top},
        tiles   = {646, pad, 1260, top},
        cpu     = {14, y1, 746, mid},
        thermal = {772, y1, 376, mid},
        net     = {1160, y1, 746, mid},
        storage = {14, y2, 506, bot},
        procs   = {532, y2, 616, bot},
        radar   = {1160, y2, 300, bot},
        log     = {1472, y2, 434, bot},
    }
end

-- The slow layer: panels, bloom and scanlines, drawn once a second into a
-- pixmap that lives on the X server, so pasting it each frame is a
-- server-side copy rather than 7 MB through the socket.
local cache, cache_w, cache_h
local last_second

local function draw_slow(w, h)
    seconds = seconds + 1
    local ok, err = pcall(sample)
    if not ok then print('dash.lua sample: ' .. tostring(err)) end

    local cr = cairo_create(cache)
    cairo_set_source_rgb(cr, 0, 0, 0)
    cairo_paint(cr)
    local ok2, err2 = pcall(function()
        local L = layout(h)
        clock_panel(cr, table.unpack(L.clock))
        tiles(cr, table.unpack(L.tiles))
        cpu_panel(cr, table.unpack(L.cpu))
        thermal_panel(cr, table.unpack(L.thermal))
        net_panel(cr, table.unpack(L.net))
        storage_panel(cr, table.unpack(L.storage))
        proc_panel(cr, table.unpack(L.procs))
        radar_panel(cr, table.unpack(L.radar))
        log_panel(cr, table.unpack(L.log))
        frame(cr, w, h)
        bloom(cr, cache, w, h)
        scanlines(cr, w, h, false)
    end)
    if not ok2 then print('dash.lua draw: ' .. tostring(err2)) end
    cairo_destroy(cr)
end

function conky_dash()
    if conky_window == nil then return end
    ticks = ticks + 1
    local w, h = conky_window.width, conky_window.height
    local cs = cairo_xlib_surface_create(conky_window.display,
        conky_window.drawable, conky_window.visual, w, h)

    if cache == nil or cache_w ~= w or cache_h ~= h then
        if cache then cairo_surface_destroy(cache) end
        cache = cairo_surface_create_similar(cs, CAIRO_CONTENT_COLOR, w, h)
        cache_w, cache_h, last_second = w, h, nil
    end
    local sec = os.time()
    if sec ~= last_second then
        last_second = sec
        draw_slow(w, h)
    end

    -- The fast layer: paste the cache, then animate on top
    local cr = cairo_create(cs)
    local ok, err = pcall(function()
        cairo_set_operator(cr, CAIRO_OPERATOR_SOURCE)
        cairo_set_source_surface(cr, cache, 0, 0)
        cairo_paint(cr)
        cairo_set_operator(cr, CAIRO_OPERATOR_OVER)

        local now = tonumber((readf('/proc/uptime') or ''):match('^[%d.]+')) or 0
        radar_sweep(cr, now)
        scanlines(cr, w, h, true)
        glitch(cr, cache, w, h)
    end)
    if not ok then print('dash.lua frame: ' .. tostring(err)) end
    cairo_destroy(cr)
    cairo_surface_destroy(cs)
end
