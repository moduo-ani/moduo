-- 摩多 17：浮件和缓冲中。
--   右下角，离右 24；控件出来时在控制条上方 16（离底 112），藏着时离底 24；几个同时在时往上叠，间距 8。
--   跳过片头：高 40，内边距左 16、右 12，圆角 8，底 rgb(17,20,21) 86%、1px 白 10% 的边；「跳过片头」14 号、按键提示
--     「S」（高 18、左右 5、11 号、1px 白 30% 的边、圆角 4、字白 72%）、skip_next 24。
--   截图提示条：高 40，内边距左 16、右 6；「截图已保存」14 号加「打开」键（高 28、左右 12、圆角 6、白 10% 底、13 号）。
--   下一集卡：宽 340，内边距 12，圆角 12，底 94%；「下一集 · 8 秒后播放」12 号白 50%、集名 14 粗、按钮行（「立即播放」
--     白底黑字粗体、「取消」白 10% 底，高 28、左右 12、圆角 6、12 号，间距 6）；底边 2 高的倒计时条（白 22% 底、青色）。
--     缩略图（宽 128）没有（要另带程序生成，没定），卡片不留它的位置。
--   缓冲中：画面区域正中，内边距上下 16、左右 24，圆角 8，底 86%；转圈 28（白）、「正在缓冲」13 号白 72%，间距 12。
-- 摩多发：script-message-to uosc moduo-floats <JSON> {skip?: {text, key?}, next?: {title, name, progress}}（没有的就不画），
--         script-message-to uosc moduo-toast <JSON> {text, action?, command?}（停 4 秒）。
-- 按钮执行的都是摩多的命令（user-data/moduo/cmd float-skip / float-next-play / float-next-cancel / open-shot）。
local Element = require('elements/Element')

---@class ModuoFloat : Element
local ModuoFloat = class(Element)

local BG = '151411'
local TEAL = 'C4CF45'

function ModuoFloat:new() return Class.new(self) --[[@as ModuoFloat]] end
function ModuoFloat:init()
	Element.init(self, 'moduo_float', {render_order = 19, ignores_curtain = true})
	self.floats = {}
	self.toast = nil
	self.toast_until = 0
	self.toast_timer = mp.add_timeout(4, function() request_render() end)
	self.toast_timer:kill()
	self.buffering = false
	mp.register_script_message('moduo-floats', function(json)
		local data = utils.parse_json(json or '')
		self.floats = type(data) == 'table' and data or {}
		request_render()
	end)
	mp.register_script_message('moduo-toast', function(json)
		local data = utils.parse_json(json or '')
		if type(data) ~= 'table' then return end
		self.toast = data
		self.toast_until = mp.get_time() + 4
		self.toast_timer:kill()
		self.toast_timer:resume()
		request_render()
	end)
	self:observe_mp_property('paused-for-cache', 'bool', function(_, v)
		self.buffering = v == true
		request_render()
	end)
end

function ModuoFloat:get_visibility() return 1 end

local function moduo(cmd) return function() mp.commandv('set', 'user-data/moduo/cmd', cmd) end end

-- 一个按钮：返回右边界
local function pill(ass, ax, cy, text, opts, s)
	local size = round((opts.size or 12) * s * options.font_scale)
	local tw = text_width(text, {size = size, bold = opts.bold})
	local w, h = tw + round(24 * s), round(28 * s)
	local rect = {ax = ax, ay = cy - h / 2, bx = ax + w, by = cy + h / 2}
	local hover = get_point_to_rectangle_proximity(cursor, rect) <= 0
	ass:rect(rect.ax, rect.ay, rect.bx, rect.by, {
		color = 'FFFFFF', opacity = opts.solid and 1 or (hover and 0.16 or 0.10),
		radius = round(6 * s),
	})
	ass:txt(ax + w / 2, cy, 5, text, {
		size = size, bold = opts.bold, color = opts.solid and '000000' or 'FFFFFF', opacity = 1,
	})
	if opts.command then cursor:zone('primary_click', rect, moduo(opts.command)) end
	return rect.bx
end

function ModuoFloat:render()
	local s = state.scale
	local ass = assdraw.ass_new()
	local any = false

	-- 缓冲中：正中
	if self.buffering then
		any = true
		local size = round(13 * s * options.font_scale)
		local text = '正在缓冲'
		local tw = text_width(text, {size = size})
		local spin = round(28 * s)
		local w = math.max(tw, spin) + round(48 * s)
		local h = spin + round(12 * s) + size + round(32 * s)
		local cx, cy = display.width / 2, display.height / 2
		ass:rect(cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2, {color = BG, opacity = 0.86, radius = round(8 * s)})
		ass:spinner(cx, cy - h / 2 + round(16 * s) + spin / 2, spin, {color = 'FFFFFF', opacity = 1})
		ass:txt(cx, cy + h / 2 - round(16 * s) - size / 2, 5, text, {size = size, color = 'FFFFFF', opacity = 0.72})
	end

	-- 右下角往上叠
	local controls_shown = Elements.moduo_seekbar and Elements.moduo_seekbar.moduo_shown
	-- 摩多 19：面板开着时离面板左边 16（面板浮在画面上，进去会被盖住）
	local right = (display.moduo_avoid or 0) > 0 and moduo_free_right() - round(16 * s) or display.width - round(24 * s)
	local by = display.height - round((controls_shown and 112 or 24) * s)
	local gap = round(8 * s)

	local function box(w, h)
		local ax, ay = right - w, by - h
		ass:rect(ax, ay, right, by, {
			color = BG, opacity = {primary = 0.86, border = 0.10}, radius = round(8 * s), border = 1, border_color = 'FFFFFF',
		})
		return ax, ay
	end

	-- 截图提示条
	if self.toast and mp.get_time() < self.toast_until then
		any = true
		local size = round(14 * s * options.font_scale)
		local text = tostring(self.toast.text or '')
		local tw = text_width(text, {size = size})
		local action = self.toast.action
		local aw = action and (text_width(action, {size = round(13 * s * options.font_scale)}) + round(24 * s)) or 0
		local h = round(40 * s)
		local w = round(16 * s) + tw + (action and round(12 * s) + aw + round(6 * s) or round(16 * s))
		local ax, ay = box(w, h)
		ass:txt(ax + round(16 * s), ay + h / 2, 4, ass_escape(text), {size = size, color = 'FFFFFF', opacity = 1})
		if action then
			pill(ass, right - round(6 * s) - aw, ay + h / 2, action, {size = 13, command = self.toast.command}, s)
		end
		by = ay - gap
	end

	-- 下一集卡
	local next = self.floats.next
	if type(next) == 'table' then
		any = true
		local w, pad = round(340 * s), round(12 * s)
		local small, big = round(12 * s * options.font_scale), round(14 * s * options.font_scale)
		local h = pad * 2 + small + round(6 * s) + big + round(10 * s) + round(28 * s) + round(2 * s)
		local ax, ay = right - w, by - h
		ass:rect(ax, ay, right, by, {color = BG, opacity = {primary = 0.94, border = 0.10}, radius = round(12 * s), border = 1, border_color = 'FFFFFF'})
		local x, y = ax + pad, ay + pad
		ass:txt(x, y + small / 2, 4, ass_escape(tostring(next.title or '')), {size = small, color = 'FFFFFF', opacity = 0.5})
		y = y + small + round(6 * s)
		ass:txt(x, y + big / 2, 4, ass_escape(tostring(next.name or '')), {
			size = big, bold = true, color = 'FFFFFF', opacity = 1,
			clip = string.format('\\clip(%d,%d,%d,%d)', ax, ay, right - pad, by),
		})
		y = y + big + round(10 * s) + round(14 * s)
		local bx = pill(ass, x, y, '立即播放', {size = 12, bold = true, solid = true, command = 'float-next-play'}, s)
		pill(ass, bx + round(6 * s), y, '取消', {size = 12, command = 'float-next-cancel'}, s)
		-- 倒计时条
		local p = tonumber(next.progress)
		if p then
			local th = math.max(round(2 * s), 1)
			ass:rect(ax + round(12 * s), by - th - round(1 * s), right - round(12 * s), by - round(1 * s), {
				color = 'FFFFFF', opacity = 0.22,
			})
			local fx = ax + round(12 * s) + (w - round(24 * s)) * clamp(0, p, 1)
			ass:rect(ax + round(12 * s), by - th - round(1 * s), fx, by - round(1 * s), {color = TEAL, opacity = 1})
		end
		by = ay - gap
	end

	-- 跳过片头
	local skip = self.floats.skip
	if type(skip) == 'table' then
		any = true
		local size = round(14 * s * options.font_scale)
		local text = tostring(skip.text or '跳过片头')
		local key = skip.key and tostring(skip.key) or nil
		local tw = text_width(text, {size = size})
		local ks = round(11 * s * options.font_scale)
		local kw = key and (text_width(key, {size = ks}) + round(10 * s)) or 0
		local icon = round(24 * s)
		local h = round(40 * s)
		local w = round(16 * s) + tw + (key and round(8 * s) + kw or 0) + round(6 * s) + icon + round(12 * s)
		local ax, ay = box(w, h)
		local cy = ay + h / 2
		local rect = {ax = ax, ay = ay, bx = right, by = by}
		if get_point_to_rectangle_proximity(cursor, rect) <= 0 then
			ass:rect(ax, ay, right, by, {color = 'FFFFFF', opacity = 0.10, radius = round(8 * s)})
		end
		cursor:zone('primary_click', rect, moduo('float-skip'))
		local x = ax + round(16 * s)
		ass:txt(x, cy, 4, ass_escape(text), {size = size, color = 'FFFFFF', opacity = 1})
		x = x + tw + round(8 * s)
		if key then
			local kh = round(18 * s)
			ass:rect(x, cy - kh / 2, x + kw, cy + kh / 2, {
				color = BG, opacity = {primary = 0, border = 0.30}, radius = round(4 * s), border = 1, border_color = 'FFFFFF',
			})
			ass:txt(x + kw / 2, cy, 5, ass_escape(key), {size = ks, color = 'FFFFFF', opacity = 0.72})
			x = x + kw
		end
		ass:icon(x + round(6 * s) + icon / 2, cy, icon, 'skip_next', {color = 'FFFFFF', opacity = 1})
	end

	return any and ass or nil
end

return ModuoFloat
