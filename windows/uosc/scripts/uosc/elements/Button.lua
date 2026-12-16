local Element = require('elements/Element')

---@alias ButtonProps {icon: string; on_click?: function; is_clickable?: boolean; anchor_id?: string; active?: boolean; badge?: string|number; foreground?: string; background?: string; tooltip?: string}

---@class Button : Element
local Button = class(Element)

---@param id string
---@param props ButtonProps
function Button:new(id, props) return Class.new(self, id, props) --[[@as Button]] end
---@param id string
---@param props ButtonProps
function Button:init(id, props)
	self.icon = props.icon
	self.active = props.active
	self.tooltip = props.tooltip
	self.badge = props.badge
	self.foreground = props.foreground or fg
	self.background = props.background or bg
	self.is_clickable = true
	---@type fun()|nil
	self.on_click = props.on_click
	Element.init(self, id, props)
end

function Button:on_coordinates()
	self.font_size = round((self.by - self.ay) * 0.7)
	-- 摩多 10：按钮 40 里图标 24（摩多 18：播放键也是 40，图标再按 moduo_icon_scale 调成一样大）
	if options.moduo then self.font_size = round((self.by - self.ay) * 0.6) end
end
function Button:handle_cursor_click()
	if not self.on_click or not self.is_clickable then return end
	-- We delay the callback to next tick, otherwise we are risking race
	-- conditions as we are in the middle of event dispatching.
	-- For example, handler might add a menu to the end of the element stack, and that
	-- than picks up this click event we are in right now, and instantly closes itself.
	mp.add_timeout(0.01, self.on_click)
end

function Button:render()
	local visibility = self:get_visibility()
	if visibility <= 0 then return end
	cursor:zone('primary_click', self, function() self:handle_cursor_click() end)

	local ass = assdraw.ass_new()
	local is_clickable = self.is_clickable and self.on_click ~= nil
	local is_hover = self.proximity_raw <= 0
	local foreground = self.active and self.background or self.foreground
	local background = self.active and self.foreground or self.background
	local background_opacity = self.active and 1 or config.opacity.controls

	if is_hover and is_clickable and background_opacity < 0.3 then background_opacity = 0.3 end

	-- 摩多 22：悬停白 10%、按下白 16%（稿子；uosc 原来悬停是白 30%）；打开了菜单的键是选中底色，不叠悬停
	if options.moduo and not self.active then
		local fill = 0
		if is_hover and is_clickable and not self.moduo_selected then
			local d, up = cursor.last_events.primary_down, cursor.last_events.primary_up
			local pressed = d and (not up or up.time < d.time)
			fill = pressed and 0.16 or 0.10
		end
		if fill > 0 then
			ass:rect(self.ax, self.ay, self.bx, self.by, {color = 'FFFFFF', radius = state.radius, opacity = visibility * fill})
		end
	-- Background
	elseif background_opacity > 0 then
		ass:rect(self.ax, self.ay, self.bx, self.by, {
			color = (self.active or not is_hover) and background or foreground,
			radius = state.radius,
			opacity = visibility * background_opacity,
		})
	end

	-- 摩多 20：打开了菜单的那个键用选中底色（白 12%）
	if self.moduo_selected then
		ass:rect(self.ax, self.ay, self.bx, self.by, {color = 'FFFFFF', radius = state.radius, opacity = visibility * 0.12})
	end

	-- Tooltip on hover（摩多 20：菜单开着时不出）
	if is_hover and self.tooltip and not self.disabled and not self.moduo_selected then ass:tooltip(self, self.tooltip) end   -- 摩多 6

	-- Badge
	local icon_clip
	if self.badge then
		local badge_font_size = self.font_size * 0.6
		local badge_opts = {size = badge_font_size, color = background, opacity = visibility}
		local badge_width = text_width(self.badge, badge_opts)
		local width, height = math.ceil(badge_width + (badge_font_size / 7) * 2), math.ceil(badge_font_size * 0.93)
		local bx, by = self.bx - 1, self.by - 1
		ass:rect(bx - width, by - height, bx, by, {
			color = foreground,
			radius = state.radius,
			opacity = visibility,
			border = self.active and 0 or 1,
			border_color = background,
		})
		ass:txt(bx - width / 2, by - height / 2, 5, self.badge, badge_opts)

		local clip_border = math.max(self.font_size / 20, 1)
		local clip_path = assdraw.ass_new()
		clip_path:round_rect_cw(
			math.floor((bx - width) - clip_border), math.floor((by - height) - clip_border), bx, by, 3
		)
		icon_clip = '\\iclip(' .. clip_path.scale .. ', ' .. clip_path.text .. ')'
	end

	-- Icon
	local x, y = round(self.ax + (self.bx - self.ax) / 2), round(self.ay + (self.by - self.ay) / 2)
	if self.text then
		-- 摩多 11：文字键（倍速「1.0×」，13 号；不是 1.0 时青色 #5BD6CC）
		ass:txt(x, y, 5, self.text, {
			size = round(13 * state.scale * options.font_scale), color = self.accent and 'CCD65B' or foreground,
			border = options.text_border * state.scale, border_color = background, opacity = visibility,
		})
		return ass
	end
	ass:icon(x, y, options.moduo and round(self.font_size * moduo_icon_scale(self.icon)) or self.font_size, self.icon, {
		color = foreground,
		border = self.active and 0 or options.text_border * state.scale,
		border_color = background,
		opacity = visibility * (self.disabled and 0.35 or 1),   -- 摩多 6：不可用时变暗
		clip = icon_clip,
	})

	return ass
end

return Button
