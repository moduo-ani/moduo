-- 摩多 5：控制条那一行里的音量（喇叭图标加一根横的细条）。uosc 原来的音量是窗口边上的竖条，
-- 摩多把它放进按钮行。点图标是摩多的静音、滚轮是摩多的调音量（走摩多的步长和提示）；拖细条直接改 mpv 的
-- volume，摩多每 300 毫秒读一次记下（MoNativeVideo 的轮询）。
local Element = require('elements/Element')

---@class ModuoVolume : Element
local ModuoVolume = class(Element)

---@param props? ElementProps
function ModuoVolume:new(props) return Class.new(self, props) --[[@as ModuoVolume]] end
function ModuoVolume:init(props)
	Element.init(self, 'moduo_volume', props)
	self.dragging = false
	self.icon_bx, self.track_ax, self.track_bx = 0, 0, 0
end

function ModuoVolume:get_visibility()
	return Elements:maybe('timeline', 'get_is_hovered') and -1 or Element.get_visibility(self)
end

function ModuoVolume:on_coordinates()
	local h = self.by - self.ay
	self.icon_bx = self.ax + h
	local pad = round(h * 0.2)
	self.track_ax, self.track_bx = self.icon_bx + round(pad / 2), self.bx - pad
end

local function moduo(cmd) mp.commandv('set', 'user-data/moduo/cmd', cmd) end

-- 摩多 26：细条画的是摩多的音量（0～1，和滚轮、快捷键调音量时左上角那条同一个数）。摩多给 mpv 设
-- 的 volume 是「音量 × 音量增强」的立方根 × 100（补偿 mpv 的三次方缩放），这里来回换算；增强由摩多写在
-- user-data/moduo/volume-boost（没写时当 1）。原来直接画 mpv 的 volume：摩多 50% 时这里是 79%。
local function boost() return tonumber(mp.get_property_native('user-data/moduo/volume-boost')) or 1 end
local function level_of(volume) return clamp(0, ((volume or 0) / 100) ^ 3 / boost(), 1) end
local function volume_of(level) return (level * boost()) ^ (1 / 3) * 100 end

function ModuoVolume:level_at(x)
	local width = math.max(self.track_bx - self.track_ax, 1)
	return round(clamp(0, (x - self.track_ax) / width, 1) * 100) / 100   -- 1% 一格，和摩多的步长对齐
end

function ModuoVolume:set_from_cursor()
	local level = self:level_at(cursor.x)
	if math.abs(level - level_of(state.volume)) >= 0.005 then
		mp.commandv('set', 'volume', string.format('%.3f', volume_of(level)))
	end
	if state.mute and level > 0 then mp.commandv('set', 'mute', 'no') end
end

function ModuoVolume:on_global_mouse_move()
	if self.dragging then self:set_from_cursor() end
end
function ModuoVolume:on_global_mouse_leave() self.dragging = false end
function ModuoVolume:on_prop_volume() request_render() end
function ModuoVolume:on_prop_mute() request_render() end

function ModuoVolume:render()
	local visibility = self:get_visibility()
	local opacity = self.dragging and 1 or visibility
	if opacity <= 0 then return end
	local ass = assdraw.ass_new()
	local h = self.by - self.ay
	local icon_rect = {ax = self.ax, ay = self.ay, bx = self.icon_bx, by = self.by}
	local track_rect = {ax = self.icon_bx, ay = self.ay, bx = self.bx, by = self.by}

	cursor:zone('primary_click', icon_rect, function() moduo('hk:toggle_mute') end)
	cursor:zone('primary_down', track_rect, function()
		self.dragging = true
		self:set_from_cursor()
		cursor:once('primary_up', function()
			self.dragging = false
			request_render()
		end)
	end)
	cursor:zone('wheel_up', self, function() moduo('hk:volume_up') end)
	cursor:zone('wheel_down', self, function() moduo('hk:volume_down') end)

	-- icon
	local volume_level = level_of(state.volume)
	local icon = (state.mute or volume_level <= 0) and 'volume_off' or (volume_level < 0.5 and 'volume_down' or 'volume_up')
	local icon_hover = get_point_to_rectangle_proximity(cursor, icon_rect) <= 0
	if icon_hover then
		ass:rect(icon_rect.ax, icon_rect.ay, icon_rect.bx, icon_rect.by, {
			color = fg, opacity = opacity * 0.10, radius = state.radius,   -- 摩多 22：悬停白 10%（和别的键一样）
		})
	end
	ass:icon(icon_rect.ax + h / 2, icon_rect.ay + h / 2, round(h * 0.6 * moduo_icon_scale(icon)), icon, {   -- 摩多 18
		color = fg, border = options.text_border * state.scale, border_color = bg, opacity = opacity,
	})

	-- track: the rest at 30% white, the level in white, a knob at the level
	local cy = self.ay + h / 2
	local track_h = math.max(round(h * 0.07), 2)
	local level = state.mute and 0 or volume_level
	self.moduo_level = level   -- 测试追踪用（MODUO_TEST_UOSC_TRACE）
	local level_x = self.track_ax + (self.track_bx - self.track_ax) * level
	ass:rect(self.track_ax, cy - track_h / 2, self.track_bx, cy + track_h / 2, {
		color = fg, opacity = opacity * 0.3, radius = track_h / 2,
	})
	if level > 0 then
		ass:rect(self.track_ax, cy - track_h / 2, level_x, cy + track_h / 2, {
			color = fg, opacity = opacity, radius = track_h / 2,
		})
	end
	ass:circle(level_x, cy, math.max(round(h * 0.15), 4), {color = fg, opacity = opacity})

	return ass
end

return ModuoVolume
