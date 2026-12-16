-- 摩多 9：进度条和底边进度细线。uosc 原来的时间轴
-- 是贴着底边、隐藏时收成细线的一整块；摩多的是按钮行上方的一条细轨道，控件隐藏时底边另有一条 2 高的细线。
-- 摩多模式下 uosc 原来的时间轴关掉（moduo.conf 的 disable_elements），换成这个。
--   热区高 20，轨道高 4（鼠标在热区里时 6），两头圆；未播放白 22%、已缓冲白 42%、已播放 #45CFC4；
--   章节处 2 宽的竖缺口（黑 60%）；鼠标在热区里时出滑块（直径 14）、竖线（1 × 14，白 80%）和标签「时间  段落」。
--   控件隐藏时：画面区域最下面 2 高，未播放白 22%、已播放青色，不画缓冲和刻度，不能点。
-- 摩多 27：悬停缩略图（thumbfast，见 来源.md）：悬停（没按着）时在标签上方出那个时间点的画面，细边、和标签同一条中线；
--   躲开右栏面板（moduo_free_right）；离开、按下拖动、控件藏起来时清掉。缩略图的位置写进 user-data/moduo/thumb。
local Element = require('elements/Element')

---@class ModuoSeekbar : Element
local ModuoSeekbar = class(Element)

local TEAL = 'C4CF45'      -- #45CFC4（uosc 的颜色写成 BGR）
local OSD_BG = '151411'    -- rgb(17,20,21)

function ModuoSeekbar:new() return Class.new(self) --[[@as ModuoSeekbar]] end
function ModuoSeekbar:init()
	Element.init(self, 'moduo_seekbar', {render_order = 5})
	self.pressed = false
	self.cached = {}
	self.has_thumbnail = false
	self:observe_mp_property('demuxer-cache-state', 'native', function(_, cache)
		local ranges = {}
		for _, r in ipairs(cache and cache['seekable-ranges'] or {}) do
			ranges[#ranges + 1] = {r['start'] or 0, r['end'] or 0}
		end
		self.cached = ranges
		request_render()
	end)
	self:update_dimensions()
end

-- 位置：控制条高 96，从上到下 留 12、进度条一行（20）、按钮行 56、底下留 8；左右内边距 24
function ModuoSeekbar:update_dimensions()
	local s = state.scale
	self.pad = round(24 * s)
	self.ax = self.pad
	self.bx = display.width - self.pad
	self.by = display.height - round((8 + 56) * s)
	self.ay = self.by - round(20 * s)
	self.track_ax, self.track_bx = self.ax, self.bx
end

function ModuoSeekbar:on_display() self:update_dimensions() end
function ModuoSeekbar:on_options() self:update_dimensions() end
function ModuoSeekbar:on_prop_time() request_render() end
function ModuoSeekbar:on_prop_duration() request_render() end
function ModuoSeekbar:on_prop_chapters() request_render() end

function ModuoSeekbar:t2x(t)
	local d = state.duration or 0
	if d <= 0 then return self.track_ax end
	return self.track_ax + (self.track_bx - self.track_ax) * clamp(0, t / d, 1)
end

function ModuoSeekbar:x2t(x)
	local w = math.max(self.track_bx - self.track_ax, 1)
	return (state.duration or 0) * clamp(0, (x - self.track_ax) / w, 1)
end

function ModuoSeekbar:seek(fast)
	if state.duration and state.duration > 0 then
		mp.commandv('seek', self:x2t(cursor.x), fast and 'absolute+keyframes' or 'absolute+exact')
	end
end

function ModuoSeekbar:on_global_mouse_move()
	if self.pressed then self:seek(true) end
end
function ModuoSeekbar:on_global_mouse_leave() self.pressed = false end

function ModuoSeekbar:clear_thumbnail()
	if self.has_thumbnail then
		mp.commandv('script-message-to', 'thumbfast', 'clear')
		self.has_thumbnail = false
		mp.set_property_native('user-data/moduo/thumb', 'none')
	end
end

function ModuoSeekbar:chapter_at(t)
	local found = nil
	for _, c in ipairs(state.chapters or {}) do
		if c.time <= t then found = c else break end
	end
	return found
end

-- 隐藏时贴着画面区域下沿的 2 高细线
function ModuoSeekbar:render_line(ass)
	local d = state.duration or 0
	if d <= 0 or not state.time then return end
	local h = math.max(round(2 * state.scale), 1)
	local by = display.height
	ass:rect(0, by - h, display.width, by, {color = 'FFFFFF', opacity = 0.22})
	local x = display.width * clamp(0, state.time / d, 1)
	if x > 0 then ass:rect(0, by - h, x, by, {color = TEAL, opacity = 1}) end
end

function ModuoSeekbar:render()
	if not state.duration or state.duration <= 0 or not state.time then
		self:clear_thumbnail()
		return
	end
	local visibility = self:get_visibility()
	-- 控件显没显示告诉摩多（摩多据此让字幕上移到 112、回到 40，MoSubtitleLift）
	local shown = visibility > 0 or self.pressed
	if shown ~= self.moduo_shown then
		self.moduo_shown = shown
		mp.set_property_native('user-data/moduo/controls-visible', shown)
	end
	local ass = assdraw.ass_new()
	if visibility <= 0 and not self.pressed then
		self:clear_thumbnail()
		self:render_line(ass)
		return ass
	end
	local opacity = self.pressed and 1 or visibility
	local s = state.scale

	-- 控制条那一段的压暗：从底边往上黑 82% 渐到透明，高 220（模糊的色块近似，和顶栏共用 TopBar.lua 的 moduo_scrim_rect）
	if moduo_scrim_rect then
		moduo_scrim_rect(ass, -round(60 * s), display.height - round(160 * s), display.width + round(60 * s),
			display.height + round(160 * s), opacity * 0.82, round(60 * s))
	end

	cursor:zone('primary_down', self, function()
		self.pressed = true
		self:seek(false)
		cursor:once('primary_up', function()
			self.pressed = false
			self:seek(false)
			request_render()
		end)
	end)

	local hovered = self.pressed or get_point_to_rectangle_proximity(cursor, self) <= 0
	local track_h = round((hovered and 6 or 4) * s)
	local cy = round((self.ay + self.by) / 2)
	local tay, tby = cy - track_h / 2, cy + track_h / 2
	local r = track_h / 2

	-- 未播放
	ass:rect(self.track_ax, tay, self.track_bx, tby, {color = 'FFFFFF', opacity = opacity * 0.22, radius = r})
	-- 已缓冲
	for _, range in ipairs(self.cached) do
		local ax, bx = self:t2x(range[1]), self:t2x(range[2])
		if bx - ax >= 1 then
			ass:rect(ax, tay, bx, tby, {color = 'FFFFFF', opacity = opacity * 0.20, radius = r})   -- 叠在 22% 上约 42%
		end
	end
	-- 已播放
	local px = self:t2x(state.time)
	if px > self.track_ax then
		ass:rect(self.track_ax, tay, px, tby, {color = TEAL, opacity = opacity, radius = r})
	end
	-- 章节缺口
	local gap = math.max(round(2 * s), 1)
	for _, c in ipairs(state.chapters or {}) do
		if c.time > 0.5 and c.time < state.duration - 0.5 then
			local x = round(self:t2x(c.time))
			ass:rect(x - gap / 2, tay, x + gap / 2, tby, {color = '000000', opacity = opacity * 0.6})
		end
	end

	local thumb_shown = false
	if hovered then
		-- 滑块
		ass:circle(px, cy, round(7 * s), {color = 'FFFFFF', opacity = opacity})
		-- 鼠标位置的竖线
		local mx = clamp(self.track_ax, cursor.x, self.track_bx)
		local lh = round(14 * s)
		ass:rect(mx - 0.5, cy - lh / 2, mx + 0.5, cy + lh / 2, {color = 'FFFFFF', opacity = opacity * 0.8})
		-- 标签「18:27  正片」：12 号，段落名白 72%，底 rgb(17,20,21) 86%，圆角 4，上下 2、左右 8，底边离轨道 30
		local t = self:x2t(mx)
		local size = round(12 * s * options.font_scale)
		local time_text = format_time(t, state.duration)
		local chapter = self:chapter_at(t)
		local chapter_text = chapter and chapter.title and chapter.title ~= '' and chapter.title or nil
		local opts = {size = size, color = 'FFFFFF', opacity = opacity}
		local w = text_width(time_text, opts)
		local cw = chapter_text and text_width(chapter_text, opts) or 0
		local inner = w + (chapter_text and round(6 * s) + cw or 0)
		local px8, py2 = round(8 * s), round(2 * s)
		local lby = tay - round(30 * s) + track_h
		local lay = lby - size - py2 * 2 - round(2 * s)
		local lw = inner + px8 * 2
		local lax = clamp(0, mx - inner / 2 - px8, moduo_free_right() - lw)   -- 摩多 19：不进面板
		-- 摩多 27：缩略图在标签上方 6，外面 1 宽的细边（白 16%）、圆角 4；标签留在缩略图的左右范围里（中线对齐，贴边时边对齐）
		local tw, th = thumbnail.width or 0, thumbnail.height or 0
		if not thumbnail.disabled and tw > 0 and th > 0 and not self.pressed then
			local border = math.max(1, round(1 * s))
			local tx = round(clamp(border, mx - tw / 2, moduo_free_right() - tw - border))
			local ty = round(lay - round(6 * s) - border - th)
			if ty - border >= 0 then
				ass:rect(tx - border, ty - border, tx + tw + border, ty + th + border, {
					color = OSD_BG, border = border, border_color = 'FFFFFF', radius = round(4 * s),
					opacity = {main = opacity * 0.86, border = opacity * 0.16},
				})
				local secs = (state.rebase_start_time == false and state.start_time) and (t - state.start_time) or t
				mp.commandv('script-message-to', 'thumbfast', 'thumb', secs, tx, ty)
				local where = string.format('%d,%d,%d,%d,%.2f', tx, ty, tw, th, secs)
				if where ~= self.thumb_where or not self.has_thumbnail then
					self.thumb_where = where
					mp.set_property_native('user-data/moduo/thumb', where)
				end
				self.has_thumbnail, thumb_shown = true, true
				if lw <= tw then lax = clamp(tx, lax, tx + tw - lw) end
			end
		end
		ass:rect(lax, lay, lax + lw, lby, {color = OSD_BG, opacity = opacity * 0.86, radius = round(4 * s)})
		local ty = (lay + lby) / 2
		ass:txt(lax + px8, ty, 4, time_text, opts)
		if chapter_text then
			ass:txt(lax + px8 + w + round(6 * s), ty, 4, ass_escape(chapter_text),
				{size = size, color = 'FFFFFF', opacity = opacity * 0.72})
		end
	end
	if not thumb_shown then self:clear_thumbnail() end
	return ass
end

return ModuoSeekbar
