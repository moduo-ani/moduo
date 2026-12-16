-- 摩多 5：控制条那一行里的时间（「12:47 / 23:40」，当前时间亮、总长暗一点）。uosc 原来把时间写在进度条
-- 两头，摩多把它放进按钮行（进度条两头不再写，见 moduo.conf 的 timeline 设置）。
local Element = require('elements/Element')

---@class ModuoTime : Element
local ModuoTime = class(Element)

---@param props? ElementProps
function ModuoTime:new(props) return Class.new(self, props) --[[@as ModuoTime]] end
function ModuoTime:init(props)
	Element.init(self, 'moduo_time', props)
end

function ModuoTime:get_visibility()
	return Elements:maybe('timeline', 'get_is_hovered') and -1 or Element.get_visibility(self)
end

-- how many control units wide: one hour or longer needs room for the hours (Controls asks, see `ratio_fn`)
function ModuoTime:wanted_ratio()
	return (state.duration or 0) >= 3600 and 3.9 or 3.0
end

function ModuoTime:on_prop_time() request_render() end
function ModuoTime:on_prop_duration()
	Elements:maybe('controls', 'update_dimensions')
	request_render()
end

function ModuoTime:render()
	local visibility = self:get_visibility()
	if visibility <= 0 or not state.time then return end
	local ass = assdraw.ass_new()
	local h = self.by - self.ay
	local size = round(h * 0.36 * options.font_scale)
	local duration = state.duration or 0
	local now = format_time(state.time, duration)
	local total = duration > 0 and format_time(duration, duration) or '--:--'
	local text = now .. '{\\1a&H' .. string.format('%02X', opacity_to_alpha(visibility * 0.6)) .. '&} / ' .. total
	ass:txt(self.ax + round(h * 0.15), self.ay + h / 2, 4, text, {
		size = size, color = fg, border = options.text_border * state.scale, border_color = bg, opacity = visibility,
	})
	return ass
end

return ModuoTime
