-- 摩多 16：屏幕提示（OSD）。画面区域左上，离顶 56、离左 24，控件藏着时也在
-- 原处；高 36，内边距左 12、右 16，圆角 8，底 rgb(17,20,21) 86%；图标 22 白，图标和字之间 8，字 14 白，附加的值
-- 白 72%；音量是图标加 96 × 3 的细条（轨道白 22%、填充白）再加「65%」。停 1.2 秒，新的直接替换旧的，出现、消失
-- 都立刻。摩多发：script-message-to uosc moduo-osd <JSON>，JSON 是 {icon, text, sub?, sub_time?, volume?}：
--   sub_time = true 时附加值是当前播放时间（跳转后），volume = 0～1 时画成音量的样子。
-- 「暂停」由这里自己看 pause 属性出（按下暂停时一闪）。JSON 里 hold = true 时一直显示，直到 clear = true 的那一条。
-- 按住快进键不再是临时倍速（按住就是连续跳），走 mpv 自己的按键自动重复，这里不接。
local Element = require('elements/Element')

---@class ModuoOsd : Element
local ModuoOsd = class(Element)

local OSD_BG = '151411'   -- rgb(17,20,21)

function ModuoOsd:new() return Class.new(self) --[[@as ModuoOsd]] end
function ModuoOsd:init()
	Element.init(self, 'moduo_osd', {render_order = 20, ignores_curtain = true})
	self.data = nil
	self.until_time = 0
	self.timer = mp.add_timeout(1.2, function() request_render() end)
	self.timer:kill()
	mp.register_script_message('moduo-osd', function(json)
		local data = utils.parse_json(json or '')
		if type(data) ~= 'table' then return end
		if data.clear then
			if self.data and self.data.hold then
				self.data = nil
				request_render()
			end
			return
		end
		self:show(data)
	end)
	self:observe_mp_property('pause', 'bool', function(_, paused)
		if paused and self.seen_pause ~= nil then self:show({icon = 'pause', text = '暂停'}) end
		self.seen_pause = paused
	end)
end

function ModuoOsd:show(data)
	self.data = data
	self.until_time = data.hold and math.huge or mp.get_time() + 1.2
	self.timer:kill()
	self.timer:resume()
	request_render()
end

function ModuoOsd:get_visibility() return 1 end

function ModuoOsd:render()
	local data = self.data
	if not data or mp.get_time() >= self.until_time then return end
	local s = state.scale
	local ass = assdraw.ass_new()
	local x, y, h = round(24 * s), round(56 * s), round(36 * s)
	local icon_size, text_size = round(22 * s), round(14 * s * options.font_scale)
	local cy = y + h / 2
	local text = tostring(data.text or '')
	local sub = data.sub_time and state.time and format_time(state.time, state.duration) or data.sub
	local opts = {size = text_size, color = 'FFFFFF', opacity = 1}
	local w = round(12 * s) + (data.icon and icon_size + round(8 * s) or 0)
	local text_w = text ~= '' and text_width(text, opts) or 0
	local bar_w = round(96 * s)
	if type(data.volume) == 'number' then
		w = w + bar_w + round(10 * s) + text_w
	else
		w = w + text_w
		if sub and sub ~= '' then w = w + round(10 * s) + text_width(sub, opts) end
	end
	w = w + round(16 * s)
	ass:rect(x, y, x + w, y + h, {color = OSD_BG, opacity = 0.86, radius = round(8 * s)})
	local cx = x + round(12 * s)
	if data.icon then
		ass:icon(cx + icon_size / 2, cy, icon_size, data.icon, {color = 'FFFFFF', opacity = 1})
		cx = cx + icon_size + round(8 * s)
	end
	if type(data.volume) == 'number' then
		local th = math.max(round(3 * s), 2)
		ass:rect(cx, cy - th / 2, cx + bar_w, cy + th / 2, {color = 'FFFFFF', opacity = 0.22, radius = th / 2})
		local level = clamp(0, data.volume, 1)
		if level > 0 then
			ass:rect(cx, cy - th / 2, cx + bar_w * level, cy + th / 2, {color = 'FFFFFF', opacity = 1, radius = th / 2})
		end
		cx = cx + bar_w + round(10 * s)
	end
	if text ~= '' then
		ass:txt(cx, cy, 4, ass_escape(text), opts)
		cx = cx + text_w
	end
	if type(data.volume) ~= 'number' and sub and sub ~= '' then
		ass:txt(cx + round(10 * s), cy, 4, ass_escape(sub), {size = text_size, color = 'FFFFFF', opacity = 0.72})
	end
	return ass
end

return ModuoOsd
