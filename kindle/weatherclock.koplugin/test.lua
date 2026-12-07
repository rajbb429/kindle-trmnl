-- Off-device checks for model.lua:  luajit kindle/weatherclock.koplugin/test.lua   (prints "ok")
local dir = (arg and arg[0] or ""):match("(.*/)") or "./"
local M = dofile(dir .. "model.lua")

local fails = 0
local function expect(got, want, what)
    if got ~= want then
        fails = fails + 1
        print(string.format("FAIL %s: got %q, want %q", what, tostring(got), tostring(want)))
    end
end

-- Open-Meteo forecast, shaped like the real JSON
local data = {
    utc_offset_seconds = 3600,
    current = { temperature_2m = 6.6, apparent_temperature = 3.2, relative_humidity_2m = 81,
        weather_code = 3, wind_speed_10m = 12.4, is_day = 1 },
    hourly = { time = {}, temperature_2m = {}, weather_code = {}, precipitation_probability = {} },
    daily = {
        time = { "2026-12-07", "2026-12-08", "2026-12-09", "2026-12-10", "2026-12-11", "2026-12-12" },
        weather_code = { 3, 61, 0, 71, 95, 2 },
        temperature_2m_max = { 8.4, 7, 5.5, -1.2, 3, 4 },
        temperature_2m_min = { 1.6, 2, -0.4, -6.5, 0, 1 },
        precipitation_probability_max = { 5, 80, 0, 60, 40, 10 },
        sunrise = { "2026-12-07T07:41", "", "", "", "", "" },
        sunset = { "2026-12-07T16:01", "", "", "", "", "" },
    },
}
for day = 7, 8 do
    for h = 0, 23 do
        local i = #data.hourly.time + 1
        data.hourly.time[i] = string.format("2026-12-%02dT%02d:00", day, h)
        data.hourly.temperature_2m[i] = h - 0.4
        data.hourly.weather_code[i] = 3
        data.hourly.precipitation_probability[i] = h * 3
    end
end

-- 13:20 UTC = 14:20 at +1h
local utc = os.time{ year = 2026, month = 12, day = 7, hour = 13, min = 20, sec = 0 }
-- os.time read that table as local time; shift it so it really is 13:20 UTC
local shift = os.time(os.date("!*t", utc)) - utc
utc = utc - shift
local t = M.now(utc, data.utc_offset_seconds)
expect(t.hour, 14, "local hour from UTC offset")

local v = M.view(data, t, { h24 = true, hours = 6, hour_step = 2, days = 5 })
expect(v.time, "14:20", "24h clock")
expect(v.date, "Monday, 7 December", "date")
expect(v.temp, "7°", "current temp rounds")
expect(v.cond, "Cloudy", "condition")
expect(v.details, "Feels 3°  ·  Wind 12 km/h  ·  Humidity 81%", "details")
expect(v.hilo, "High 8°   Low 2°", "today high/low")
expect(v.sun, "Sunrise 07:41   Sunset 16:01", "sun times")
expect(#v.hours, 6, "six hour slots")
expect(v.hours[1].label, "15:00", "first slot is the coming hour")
expect(v.hours[1].temp, "15°", "hour temp")
expect(v.hours[1].rain, "45%", "hour rain")
expect(v.hours[2].label, "17:00", "two-hour steps")
expect(v.hours[6].label, "01:00", "slots run past midnight")
expect(#v.days, 5, "five days")
expect(v.days[1].name, "Tue", "tomorrow's name")
expect(v.days[1].cond, "Light rain", "tomorrow's condition")
expect(v.days[1].rain, "80%", "tomorrow's rain")
expect(v.days[3].hilo, "-1° / -7°", "negative temps round")
expect(v.days[5].rain, "10%", "rain at 10% shows")

local v12 = M.view(data, t, { h24 = false })
expect(v12.time, "2:20", "12h clock")
expect(v12.ampm, "PM", "pm")
expect(v12.hours[1].label, "3 pm", "12h hour label")
expect(v12.sun, "Sunrise 7:41a   Sunset 4:01p", "12h sun times")

local early = M.view(nil, M.now(utc, nil), { h24 = true })
expect(early.temp, nil, "no weather before the first fetch")
expect(type(early.time), "string", "clock works without weather")

expect(M.deg(-0.4), "0°", "no minus zero")
expect(M.deg(nil), "–", "missing temp")
expect(M.describe(0, 0), "Clear night", "night")
expect(M.describe(999), "—", "unknown code")
expect(M.geocode_url("São Paulo"):match("name=(.*)$"), "S%C3%A3o%20Paulo", "url encoding")
expect(M.forecast_url({ lat = 1, lon = 2 }, "f"):find("temperature_unit=fahrenheit", 1, true) ~= nil, true, "fahrenheit")

local places = M.places({ results = {
    { name = "Vienna", admin1 = "Vienna", country = "Austria", latitude = 48.2, longitude = 16.37 },
    { name = "Vienna", admin1 = "Virginia", country = "United States", latitude = 38.9, longitude = -77.26 },
} })
expect(places[1].label, "Vienna, Austria", "place label skips repeated region")
expect(places[2].label, "Vienna, Virginia, United States", "place label")
expect(#M.places(nil), 0, "no results")

if fails == 0 then print("ok") else os.exit(1) end
