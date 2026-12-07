--[[--
Weather clock: everything that doesn't touch the screen.
Builds Open-Meteo URLs and turns their JSON into the strings the dashboard shows.
Plain Lua with no KOReader modules, so it can be tested off the device (see test.lua).
]]

local M = {}

-- WMO weather codes, as Open-Meteo reports them.
local CODES = {
    [0] = "Clear", [1] = "Mostly clear", [2] = "Partly cloudy", [3] = "Cloudy",
    [45] = "Fog", [48] = "Freezing fog",
    [51] = "Light drizzle", [53] = "Drizzle", [55] = "Heavy drizzle",
    [56] = "Freezing drizzle", [57] = "Freezing drizzle",
    [61] = "Light rain", [63] = "Rain", [65] = "Heavy rain",
    [66] = "Freezing rain", [67] = "Freezing rain",
    [71] = "Light snow", [73] = "Snow", [75] = "Heavy snow", [77] = "Snow grains",
    [80] = "Light showers", [81] = "Showers", [82] = "Heavy showers",
    [85] = "Snow showers", [86] = "Heavy snow showers",
    [95] = "Thunderstorm", [96] = "Thunderstorm, hail", [99] = "Thunderstorm, hail",
}

function M.describe(code, is_day)
    code = tonumber(code)
    local text = code and CODES[code] or "—"
    if is_day == 0 and (code == 0 or code == 1) then
        text = code == 0 and "Clear night" or "Mostly clear night"
    end
    return text
end

local function enc(s)
    return (tostring(s):gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

-- Plain http on purpose: older Kindle certificate stores can fail https, and nothing here is private.
function M.forecast_url(loc, units)
    local u = "http://api.open-meteo.com/v1/forecast?latitude=" .. loc.lat .. "&longitude=" .. loc.lon
        .. "&timezone=auto&forecast_days=6"
        .. "&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,is_day"
        .. "&hourly=temperature_2m,weather_code,precipitation_probability"
        .. "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"
    if units == "f" then
        u = u .. "&temperature_unit=fahrenheit&wind_speed_unit=mph"
    end
    return u
end

function M.geocode_url(name)
    return "http://geocoding-api.open-meteo.com/v1/search?count=6&language=en&format=json&name=" .. enc(name)
end

-- Geocoding results -> { {label=, name=, lat=, lon=}, ... }
function M.places(json)
    local out = {}
    for _, r in ipairs(json and json.results or {}) do
        local bits = { r.name }
        if r.admin1 and r.admin1 ~= r.name then table.insert(bits, r.admin1) end
        if r.country then table.insert(bits, r.country) end
        table.insert(out, { label = table.concat(bits, ", "), name = r.name, lat = r.latitude, lon = r.longitude })
    end
    return out
end

local function deg(v)
    v = tonumber(v)
    if not v then return "–" end
    -- round half away from zero (-6.5 -> -7), and never show "-0"
    local r = v < 0 and -math.floor(-v + 0.5) or math.floor(v + 0.5)
    if r == 0 then r = 0 end
    return string.format("%d°", r)
end
M.deg = deg

local DAYS = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
local MONTHS = { "January", "February", "March", "April", "May", "June", "July",
    "August", "September", "October", "November", "December" }

-- Day of week (1 = Sunday) for a calendar date, independent of the device's time zone.
local function wday(y, m, d)
    local t = { 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4 }
    if m < 3 then y = y - 1 end
    return (y + math.floor(y / 4) - math.floor(y / 100) + math.floor(y / 400) + t[m] + d) % 7 + 1
end

-- Local wall-clock time as a table. The Kindle's clock may run in UTC, so when the forecast has told us the
-- place's UTC offset we use that; before the first forecast we trust the device.
function M.now(utc_now, offset)
    if offset then
        return os.date("!*t", utc_now + offset)
    end
    return os.date("*t", utc_now)
end

function M.clock(t, h24)
    if h24 then
        return string.format("%02d:%02d", t.hour, t.min)
    end
    local h = t.hour % 12
    if h == 0 then h = 12 end
    return string.format("%d:%02d", h, t.min), t.hour < 12 and "AM" or "PM"
end

function M.datestr(t)
    return string.format("%s, %d %s", DAYS[wday(t.year, t.month, t.day)], t.day, MONTHS[t.month])
end

local function hm(iso, h24)
    -- "2026-12-07T07:41" -> "7:41" / "07:41"
    local h, m = tostring(iso or ""):match("T(%d+):(%d+)")
    if not h then return "–" end
    h, m = tonumber(h), tonumber(m)
    if h24 then return string.format("%02d:%02d", h, m) end
    local hh = h % 12
    if hh == 0 then hh = 12 end
    return string.format("%d:%02d", hh, m) .. (h < 12 and "a" or "p")
end

local function hour_label(iso, h24)
    local h = tonumber(tostring(iso or ""):match("T(%d+):"))
    if not h then return "–" end
    if h24 then return string.format("%02d:00", h) end
    local hh = h % 12
    if hh == 0 then hh = 12 end
    return hh .. (h < 12 and " am" or " pm")
end

--[[--
Everything the screen shows, as strings.
@param data   decoded Open-Meteo forecast (or nil before the first fetch)
@param t      local time table from M.now
@param opts   { h24 = bool, units = "c"|"f", hours = n, hour_step = n, days = n }
]]
function M.view(data, t, opts)
    opts = opts or {}
    local v = {}
    v.time, v.ampm = M.clock(t, opts.h24)
    v.date = M.datestr(t)
    if not data or not data.current then
        return v
    end

    local c = data.current
    v.temp = deg(c.temperature_2m)
    v.cond = M.describe(c.weather_code, c.is_day)
    local wind_unit = opts.units == "f" and "mph" or "km/h"
    local bits = { "Feels " .. deg(c.apparent_temperature) }
    if c.wind_speed_10m then table.insert(bits, string.format("Wind %d %s", math.floor(c.wind_speed_10m + 0.5), wind_unit)) end
    if c.relative_humidity_2m then table.insert(bits, string.format("Humidity %d%%", c.relative_humidity_2m)) end
    v.details = table.concat(bits, "  ·  ")

    local d = data.daily or {}
    local today = string.format("%04d-%02d-%02d", t.year, t.month, t.day)
    local first = 1
    for i, day in ipairs(d.time or {}) do
        if day == today then first = i break end
    end
    if d.temperature_2m_max then
        v.hilo = "High " .. deg(d.temperature_2m_max[first]) .. "   Low " .. deg(d.temperature_2m_min[first])
        v.sun = "Sunrise " .. hm(d.sunrise and d.sunrise[first], opts.h24)
            .. "   Sunset " .. hm(d.sunset and d.sunset[first], opts.h24)
    end

    -- Next hours, starting with the coming hour
    v.hours = {}
    local h = data.hourly or {}
    local key = string.format("%04d-%02d-%02dT%02d:00", t.year, t.month, t.day, t.hour)
    local start
    for i, iso in ipairs(h.time or {}) do
        if iso > key then start = i break end
    end
    if start then
        local step = opts.hour_step or 2
        for i = start, #h.time, step do
            if #v.hours >= (opts.hours or 6) then break end
            local rain = h.precipitation_probability and h.precipitation_probability[i]
            table.insert(v.hours, {
                label = hour_label(h.time[i], opts.h24),
                temp = deg(h.temperature_2m[i]),
                rain = rain and rain >= 10 and (rain .. "%") or "",
            })
        end
    end

    -- Next days, starting tomorrow
    v.days = {}
    for i = first + 1, #(d.time or {}) do
        if #v.days >= (opts.days or 5) then break end
        local y, m, dd = d.time[i]:match("(%d+)-(%d+)-(%d+)")
        local rain = d.precipitation_probability_max and d.precipitation_probability_max[i]
        table.insert(v.days, {
            name = y and DAYS[wday(tonumber(y), tonumber(m), tonumber(dd))]:sub(1, 3) or "–",
            cond = M.describe(d.weather_code[i]),
            hilo = deg(d.temperature_2m_max[i]) .. " / " .. deg(d.temperature_2m_min[i]),
            rain = rain and rain >= 10 and (rain .. "%") or "",
        })
    end
    return v
end

return M
