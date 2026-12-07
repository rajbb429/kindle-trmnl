--[[--
Weather clock for KOReader: a full-screen desk clock with the weather, fetched by the Kindle itself.
No server or computer needed. Tools > Weather clock.

Tap the screen to update the weather now; hold to close it.
]]

local Blitbuffer = require("ffi/blitbuffer")
local ButtonDialog = require("ui/widget/buttondialog")
local CenterContainer = require("ui/widget/container/centercontainer")
local DataStorage = require("datastorage")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local LuaSettings = require("luasettings")
local NetworkMgr = require("ui/network/manager")
local RightContainer = require("ui/widget/container/rightcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")
local Screen = Device.screen

local function plugin_dir()
    local src = debug.getinfo(1, "S").source:match("^@(.+)$")
    return src and src:match("(.*/)") or "./"
end
local Model = dofile(plugin_dir() .. "model.lua")

local WEATHER_EVERY = 30 * 60   -- seconds between weather updates
local FULL_REFRESH_EVERY = 60   -- minutes between flashing refreshes, to clear e-ink ghosting

local WeatherClock = WidgetContainer:extend{
    name = "weatherclock",
    is_doc_only = false,
}

function WeatherClock:init()
    self.store = LuaSettings:open(DataStorage:getSettingsDir() .. "/weatherclock.lua")
    self.loc = self.store:readSetting("location")          -- { name, lat, lon }
    self.units = self.store:readSetting("units") or "c"
    self.h24 = self.store:readSetting("h24") ~= false
    self.autostart = self.store:readSetting("autostart") == true
    self.data = self.store:readSetting("last_data")        -- last forecast, shown at once on start
    self.fetched_at = self.store:readSetting("fetched_at")
    self.ticks = 0

    self.tick_task = function() self:tick() end
    self.weather_task = function() self:fetch() end

    self.ui.menu:registerToMainMenu(self)
    if self.autostart and not self.ui.document then
        UIManager:scheduleIn(2, function() self:start() end)
    end
end

function WeatherClock:save()
    self.store:saveSetting("location", self.loc)
    self.store:saveSetting("units", self.units)
    self.store:saveSetting("h24", self.h24)
    self.store:saveSetting("autostart", self.autostart)
    self.store:saveSetting("last_data", self.data)
    self.store:saveSetting("fetched_at", self.fetched_at)
    self.store:flush()
end

function WeatherClock:onFlushSettings()
    self:save()
end

local function toast(text, timeout)
    UIManager:show(InfoMessage:new{ text = text, timeout = timeout or 3 })
end

--------------------------------------------------------------------------------
-- Network
--------------------------------------------------------------------------------

-- GET a URL and decode its JSON. Returns table or nil, reason.
local function get_json(url)
    local http = require("socket.http")
    local JSON = require("json")
    local socketutil = require("socketutil")
    local body = {}
    socketutil:set_timeout(socketutil.LARGE_BLOCK_TIMEOUT, socketutil.LARGE_TOTAL_TIMEOUT)
    local ok, code = http.request{ url = url, method = "GET", sink = socketutil.table_sink(body),
        headers = { ["User-Agent"] = "koreader-weatherclock/1.0" } }
    socketutil:reset_timeout()
    if ok ~= 1 then return nil, tostring(code) end
    if code ~= 200 then return nil, "HTTP " .. tostring(code) end
    local fine, json = pcall(JSON.decode, table.concat(body))
    if not fine or type(json) ~= "table" then return nil, "bad reply" end
    return json
end

-- Run cb once Wi-Fi is up. On a Kindle, switch the radio on and let the Kindle rejoin its saved network
-- (KOReader's own scan right after waking often finds nothing and gives up).
function WeatherClock:whenOnline(cb)
    if not Device:isKindle() then
        return NetworkMgr:runWhenConnected(cb)
    end
    local function connected()
        local f = io.popen("lipc-get-prop com.lab126.wifid cmState 2>/dev/null")
        local st = f and f:read("*l") or ""
        if f then f:close() end
        return st == "CONNECTED"
    end
    if connected() then
        self.wifi_was_on = true
        return cb()
    end
    self.wifi_was_on = false
    local enable = "lipc-set-prop com.lab126.cmd wirelessEnable 1; lipc-set-prop com.lab126.wifid enable 1"
    os.execute(enable .. " >/dev/null 2>&1")
    local tries = 0
    local function poll()
        tries = tries + 1
        if connected() then
            UIManager:scheduleIn(2, cb)  -- give the network stack a moment
            return
        end
        if tries % 15 == 0 then os.execute(enable .. " >/dev/null 2>&1") end
        if tries >= 60 then
            logger.warn("WeatherClock: Wi-Fi did not connect")
            self.last_error = _("No Wi-Fi")
            self:redraw()
            return
        end
        UIManager:scheduleIn(1, poll)
    end
    UIManager:scheduleIn(1, poll)
end

function WeatherClock:fetch()
    UIManager:unschedule(self.weather_task)
    if self.running then
        -- booked first, so a failed Wi-Fi connection still retries
        UIManager:scheduleIn(WEATHER_EVERY, self.weather_task)
    end
    if not self.loc then return end
    self:whenOnline(function()
        local json, err = get_json(Model.forecast_url(self.loc, self.units))
        if json and json.current then
            self.data = json
            self.fetched_at = os.time()
            self.last_error = nil
            self:save()
        else
            logger.warn("WeatherClock: forecast failed:", err)
            self.last_error = _("Weather update failed")
        end
        -- Leave Wi-Fi as we found it: off between updates saves a lot of battery.
        if Device:isKindle() and not self.wifi_was_on then
            UIManager:scheduleIn(1, function() NetworkMgr:turnOffWifi() end)
        end
        self:redraw("full")
    end)
end

--------------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------------

local function face(px, bold)
    -- Font:getFace scales sizes for the screen's DPI; we lay out in real pixels, so undo that.
    local scale = Screen:scaleBySize(1000) / 1000
    return Font:getFace(bold and "NotoSans-Bold.ttf" or "NotoSans-Regular.ttf", math.max(8, math.floor(px / scale)))
end

local function text(str, px, opts)
    opts = opts or {}
    return TextWidget:new{
        text = str or "",
        face = face(px, opts.bold),
        max_width = opts.max_width and math.floor(opts.max_width),
        fgcolor = opts.grey and Blitbuffer.COLOR_DARK_GRAY or Blitbuffer.COLOR_BLACK,
    }
end

local function cell(widget, w, align)
    local C = align == "right" and RightContainer or align == "center" and CenterContainer or LeftContainer
    return C:new{ dimen = Geom:new{ w = w, h = widget:getSize().h }, widget }
end

local function row(left, right, w)
    local lw, rw = left:getSize().w, right and right:getSize().w or 0
    return HorizontalGroup:new{ align = "center", left, HorizontalSpan:new{ width = math.max(0, w - lw - rw) }, right }
end

function WeatherClock:layout()
    local W, H = Screen:getWidth(), Screen:getHeight()
    local u = W / 100                      -- 1% of the screen width
    local pad = math.floor(5 * u)
    local inner = W - 2 * pad
    local offset = self.data and self.data.utc_offset_seconds
    local t = Model.now(os.time(), offset)
    local v = Model.view(self.data, t, { h24 = self.h24, units = self.units, hours = 6, hour_step = 2, days = 5 })

    local rule = function()
        return LineWidget:new{ dimen = Geom:new{ w = inner, h = math.max(2, math.floor(0.3 * u)) } }
    end
    local gap = function(n) return VerticalSpan:new{ width = math.floor(n * u) } end

    local batt = ""
    if Device:hasBattery() then
        batt = Device:getPowerDevice():getCapacity() .. "%"
    end
    local place = self.loc and self.loc.name or _("No location set")

    local vg = VerticalGroup:new{ align = "center" }
    local add = function(w) table.insert(vg, w) end

    add(gap(4))
    add(row(text(place, 4 * u, { max_width = inner * 0.75 }), text(batt, 4 * u, { grey = true }), inner))
    add(gap(3))

    -- Clock
    local clock = text(v.time, 30 * u, { bold = true })
    if v.ampm then
        add(HorizontalGroup:new{ align = "center", clock, HorizontalSpan:new{ width = 2 * u }, text(v.ampm, 6 * u) })
    else
        add(clock)
    end
    add(text(v.date, 5.5 * u))
    add(gap(5))
    add(rule())
    add(gap(4))

    if not self.loc then
        add(text(_("Set your location:"), 5 * u))
        add(gap(2))
        add(text(_("Hold to close, then Tools > Weather clock > Location"), 3.5 * u, { max_width = inner }))
    elseif not v.temp then
        add(text(self.last_error or _("Getting the weather..."), 5 * u))
    else
        -- Now
        local big = text(v.temp, 22 * u, { bold = true })
        local right = VerticalGroup:new{ align = "left",
            text(v.cond, 6 * u, { max_width = inner - big:getSize().w - 6 * u }),
            gap(1),
            text(v.hilo or "", 4.5 * u),
        }
        add(HorizontalGroup:new{ align = "center", big, HorizontalSpan:new{ width = 6 * u }, right })
        add(gap(2))
        add(text(v.details, 3.8 * u, { grey = true, max_width = inner }))
        if v.sun then add(gap(1)) add(text(v.sun, 3.8 * u, { grey = true, max_width = inner })) end
        add(gap(4))
        add(rule())
        add(gap(3))

        -- Next hours
        if #v.hours > 0 then
            local cw = math.floor(inner / #v.hours)
            local hrow = HorizontalGroup:new{ align = "top" }
            for _, h in ipairs(v.hours) do
                table.insert(hrow, CenterContainer:new{
                    dimen = Geom:new{ w = cw, h = 17 * u },
                    VerticalGroup:new{ align = "center",
                        text(h.label, 3.5 * u, { grey = true }),
                        gap(1),
                        text(h.temp, 6 * u, { bold = true }),
                        gap(0.5),
                        text(h.rain, 3.3 * u, { grey = true }),
                    },
                })
            end
            add(hrow)
            add(gap(2))
            add(rule())
            add(gap(3))
        end

        -- Next days
        for _, d in ipairs(v.days) do
            add(HorizontalGroup:new{ align = "center",
                cell(text(d.name, 5 * u, { bold = true }), math.floor(inner * 0.17)),
                cell(text(d.cond, 4.5 * u, { max_width = inner * 0.43 }), math.floor(inner * 0.45)),
                cell(text(d.rain, 4 * u, { grey = true }), math.floor(inner * 0.12), "right"),
                cell(text(d.hilo, 5 * u), math.floor(inner * 0.26), "right"),
            })
            add(gap(2.2))
        end
    end

    -- Footer pinned to the bottom
    local foot
    if self.fetched_at then
        local ft = Model.now(self.fetched_at, offset)
        foot = _("Updated ") .. (Model.clock(ft, true))
        if self.last_error then foot = foot .. "  ·  " .. self.last_error end
    else
        foot = self.last_error or ""
    end
    foot = foot .. "  ·  " .. _("tap: update  ·  hold: close")
    local footer = text(foot, 3.2 * u, { grey = true, max_width = inner })
    local used = vg:getSize().h
    local fill = H - used - footer:getSize().h - pad
    if fill > 0 then add(VerticalSpan:new{ width = fill }) end
    add(footer)

    return FrameContainer:new{
        width = W, height = H, padding = 0, margin = 0, bordersize = 0,
        background = Blitbuffer.COLOR_WHITE,
        CenterContainer:new{ dimen = Geom:new{ w = W, h = H }, vg },
    }
end

function WeatherClock:redraw(mode)
    if not self.widget then return end
    self.widget[1] = self:layout()
    UIManager:setDirty(self.widget, mode or "ui")
end

-- Called on every minute boundary while the clock is showing.
function WeatherClock:tick()
    UIManager:unschedule(self.tick_task)
    if not self.running then return end
    self.ticks = self.ticks + 1
    self:redraw(self.ticks % FULL_REFRESH_EVERY == 0 and "full" or "ui")
    local secs = os.date("*t").sec
    UIManager:scheduleIn(60 - secs + 1, self.tick_task)
end

--------------------------------------------------------------------------------
-- Start / stop
--------------------------------------------------------------------------------

function WeatherClock:setAwake(on)
    local ok, PluginShare = pcall(require, "pluginshare")
    if ok and PluginShare then
        PluginShare.pause_auto_suspend = on
        PluginShare.keepalive = on
    end
    pcall(function()
        if on and not self.standby_prevented then
            UIManager:preventStandby(); self.standby_prevented = true
        elseif not on and self.standby_prevented then
            UIManager:allowStandby(); self.standby_prevented = false
        end
    end)
    if Device:isKindle() then
        os.execute("lipc-set-prop com.lab126.powerd preventScreenSaver " .. (on and "1" or "0") .. " >/dev/null 2>&1")
    end
end

function WeatherClock:start()
    if self.running then return end
    self.running = true
    self.ticks = 0
    local W, H = Screen:getWidth(), Screen:getHeight()
    local everywhere = Geom:new{ x = 0, y = 0, w = W, h = H }
    self.widget = InputContainer:new{
        dimen = everywhere,
        covers_fullscreen = true,
        ges_events = {
            TapUpdate = { GestureRange:new{ ges = "tap", range = everywhere } },
            HoldClose = { GestureRange:new{ ges = "hold", range = everywhere } },
        },
        self:layout(),
    }
    self.widget.onTapUpdate = function()
        toast(_("Updating the weather..."), 2)
        self:fetch()
        return true
    end
    self.widget.onHoldClose = function()
        self:stop()
        return true
    end
    if Device:hasKeys() then
        self.widget.key_events = { Close = { { "Back" } } }
        self.widget.onClose = self.widget.onHoldClose
    end
    UIManager:show(self.widget, "full")
    self:setAwake(true)

    local stale = not self.fetched_at or os.time() - self.fetched_at > WEATHER_EVERY
    if stale then
        self:fetch()
    else
        UIManager:scheduleIn(WEATHER_EVERY - (os.time() - self.fetched_at), self.weather_task)
    end
    UIManager:scheduleIn(60 - os.date("*t").sec + 1, self.tick_task)
end

function WeatherClock:stop()
    if not self.running then return end
    self.running = false
    UIManager:unschedule(self.tick_task)
    UIManager:unschedule(self.weather_task)
    self:setAwake(false)
    if self.widget then
        UIManager:close(self.widget, "full")
        self.widget = nil
    end
end

function WeatherClock:onSuspend()
    if self.running then
        UIManager:unschedule(self.tick_task)
        UIManager:unschedule(self.weather_task)
    end
end

function WeatherClock:onResume()
    if self.running then
        self:setAwake(true)
        self:redraw("full")
        self:fetch()
        UIManager:scheduleIn(60 - os.date("*t").sec + 1, self.tick_task)
    end
end

function WeatherClock:onCloseWidget()
    self:stop()
end

--------------------------------------------------------------------------------
-- Menu
--------------------------------------------------------------------------------

function WeatherClock:askLocation()
    local dialog
    dialog = InputDialog:new{
        title = _("Your town or city"),
        input = self.loc and self.loc.name or "",
        buttons = {{
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Search"), is_enter_default = true, callback = function()
                local name = dialog:getInputText()
                UIManager:close(dialog)
                if name and name:match("%S") then self:searchLocation(name) end
            end },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function WeatherClock:searchLocation(name)
    toast(_("Searching..."), 2)
    self:whenOnline(function()
        local json, err = get_json(Model.geocode_url(name))
        local places = Model.places(json)
        if #places == 0 then
            toast(json and _("No place found with that name.") or (_("Search failed: ") .. tostring(err)))
            return
        end
        local dlg
        local buttons = {}
        for _, p in ipairs(places) do
            table.insert(buttons, {{ text = p.label, callback = function()
                UIManager:close(dlg)
                self.loc = { name = p.name, lat = p.lat, lon = p.lon }
                self.data, self.fetched_at = nil, nil
                self:save()
                toast(_("Location set to ") .. p.label)
                if self.running then self:fetch() end
            end }})
        end
        dlg = ButtonDialog:new{ title = _("Which one?"), buttons = buttons }
        UIManager:show(dlg)
    end)
end

function WeatherClock:addToMainMenu(menu_items)
    menu_items.weatherclock = {
        text = _("Weather clock"),
        sorting_hint = "tools",
        sub_item_table = {
            {
                text = _("Show weather clock"),
                callback = function() self:start() end,
            },
            {
                text_func = function()
                    return _("Location: ") .. (self.loc and self.loc.name or _("not set"))
                end,
                keep_menu_open = true,
                callback = function() self:askLocation() end,
            },
            {
                text = _("Temperature in °F"),
                checked_func = function() return self.units == "f" end,
                callback = function()
                    self.units = self.units == "f" and "c" or "f"
                    self.data, self.fetched_at = nil, nil
                    self:save()
                end,
            },
            {
                text = _("24-hour clock"),
                checked_func = function() return self.h24 end,
                callback = function() self.h24 = not self.h24; self:save() end,
            },
            {
                text = _("Show when KOReader opens"),
                checked_func = function() return self.autostart end,
                callback = function() self.autostart = not self.autostart; self:save() end,
            },
        },
    }
end

return WeatherClock
