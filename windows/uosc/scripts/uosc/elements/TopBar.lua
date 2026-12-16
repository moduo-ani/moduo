local Element = require('elements/Element')

---@alias TopBarButtonProps {icon: string; hover_fg?: string; hover_bg?: string; command: (fun():string)}

---@class TopBar : Element
local TopBar = class(Element)

function TopBar:new() return Class.new(self) --[[@as TopBar]] end
function TopBar:init()
	Element.init(self, 'top_bar', {render_order = 4})
	self.size = 0
	self.alt_title_size = 0
	self.chapter_size = 0
	self.titles_spacing = 1
	self.icon_size, self.font_size, self.title_by = 1, 1, 1
	self.show_alt_as_main = false
	self.main_title, self.alt_title = nil, nil
	---@type table<string, string|nil>
	self.render_titles = {}
	---@type {index: number; title: string}|nil
	self.current_chapter = nil

	local function maximized_command()
		if state.platform == 'windows' then
			mp.command(state.border
				and (state.fullscreen and 'set fullscreen no;cycle window-maximized' or 'cycle window-maximized')
				or 'set window-maximized no;cycle fullscreen')
		else
			mp.command(state.fullormaxed and 'set fullscreen no;set window-maximized no' or 'set window-maximized yes')
		end
	end

	local close = {icon = 'close', hover_bg = '2311e8', hover_fg = 'ffffff', command = function() mp.command('quit') end}
	local max = {icon = 'crop_square', command = maximized_command}
	local min = {icon = 'minimize', command = function() mp.command('cycle window-minimized') end}
	self.buttons = options.top_bar_controls == 'left' and {close, max, min} or {min, max, close}

	-- 摩多 3：顶栏是摩多的标题栏。左边返回、标题；右边的键分两种情况：
	--   平常：置顶、最小化、最大化 / 还原、关闭
	--   全屏（user-data/moduo/fullscreen）：只有退出全屏
	-- 摩多 25：播放面板键挪到控制条（截图和全屏之间的「播放设置」），顶栏不再有。
	-- 按下去都交给摩多执行（user-data/moduo/cmd，摩多轮询），不 quit、不动 mpv 自己的窗口。最大化、置顶的样子看
	-- 摩多写的 user-data/moduo/maximized、pinned；顶栏开关看 user-data/moduo/topbar。
	if options.moduo then
		local function moduo(cmd) return function() mp.commandv('set', 'user-data/moduo/cmd', cmd) end end
		-- 摩多 26：顶栏的返回键一次就回摩多（菜单、面板开着，下一集倒计时中也是）；Esc 还是一层层退。
		-- 菜单开着时在返回键上按下由菜单那边先发（moduo_back_press），松开时这里的单击就不再发第二次。
		self.moduo_back = {icon = 'arrow_back', command = function()
			if mp.get_time() - moduo_back_pressed_at < 1 then return end
			-- 返回就是要收起了，两栏、底部细线先藏（马上重画），摩多随后截收起那一帧时屏幕上已经
			-- 没有它们，截帧前不用再多等
			moduo_signal('back')
			moduo_hide_ui('back')
			mp.commandv('set', 'user-data/moduo/cmd', 'back-button')
		end}
		local pin = {icon = 'push_pin', command = moduo('hk:toggle_always_on_top'), moduo_on = function()
			return self.moduo_pinned
		end}
		local min = {icon = 'remove', command = moduo('minimize')}
		local max = {icon = 'crop_square', command = moduo('maximize'), moduo_max = true}
		local close = {icon = 'close', hover_bg = '2311e8', hover_fg = 'ffffff', command = moduo('close')}
		local exit_fs = {icon = 'fullscreen_exit', command = moduo('fullscreen')}
		self.moduo_maximized, self.moduo_pinned, self.moduo_on = false, false, true
		self.moduo_fullscreen, self.moduo_reserved = false, false
		local function pick()
			if self.moduo_fullscreen then
				self.buttons = {exit_fs}
			else
				self.buttons = {pin, min, max, close}
			end
			request_render()
		end
		pick()
		self:observe_mp_property('user-data/moduo/maximized', 'native', function(_, v)
			self.moduo_maximized = v == true or v == 'yes'
			request_render()
		end)
		self:observe_mp_property('user-data/moduo/pinned', 'native', function(_, v)
			self.moduo_pinned = v == true or v == 'yes'
			request_render()
		end)
		self:observe_mp_property('user-data/moduo/fullscreen', 'native', function(_, v)
			self.moduo_fullscreen = v == true or v == 'yes'
			pick()
		end)
		self:observe_mp_property('user-data/moduo/reserve-right', 'native', function(_, v)
			self.moduo_reserved = (tonumber(v) or 0) > 0
			pick()
		end)
		self:observe_mp_property('user-data/moduo/title-main', 'native', function(_, v)
			self.moduo_title_main = type(v) == 'string' and v or nil
			request_render()
		end)
		self:observe_mp_property('user-data/moduo/title-sub', 'native', function(_, v)
			self.moduo_title_sub = type(v) == 'string' and v or nil
			request_render()
		end)
		self:observe_mp_property('user-data/moduo/topbar', 'native', function(_, v)
			self.moduo_on = not (v == false or v == 'no')
			self:decide_enabled()
			self:update_dimensions()
			request_render()
		end)
	end

	self:register_observers()
	self:decide_enabled()
	self:update_dimensions()
end

---@return string|nil
local function expand_template(template)
	-- escape ASS, and strip newlines and trailing slashes and trim whitespace
	local tmp = mp.command_native({'expand-text', template}):gsub('\\n', ' '):gsub('[\\%s]+$', ''):gsub('^%s+', '')
	return tmp and tmp ~= '' and ass_escape(tmp) or nil
end

function TopBar:add_template_listener(template, callback)
	local props = get_expansion_props(template)
	for prop, _ in pairs(props) do
		self:observe_mp_property(prop, 'native', callback)
	end
	if not next(props) then callback() end
end

function TopBar:register_observers()
	-- Main title
	if #options.top_bar_title > 0 and options.top_bar_title ~= 'no' then
		if options.top_bar_title == 'yes' then
			local template = nil
			local function update_main_title()
				self.main_title = expand_template(template)
				self:update_render_titles()
			end
			local function remove_template_listener(callback) mp.unobserve_property(callback) end

			self:observe_mp_property('title', 'string', function(_, title)
				remove_template_listener(update_main_title)
				template = title
				if template then
					if template:sub(-6) == ' - mpv' then template = template:sub(1, -7) end
					self:add_template_listener(template, update_main_title)
				end
			end)
		elseif type(options.top_bar_title) == 'string' then
			self:add_template_listener(options.top_bar_title, function()
				self.main_title = expand_template(options.top_bar_title)
				self:update_render_titles()
			end)
		end
	end

	-- Alt title
	if #options.top_bar_alt_title > 0 and options.top_bar_alt_title ~= 'no' then
		self:add_template_listener(options.top_bar_alt_title, function()
			self.alt_title = expand_template(options.top_bar_alt_title)
			self:update_render_titles()
		end)
	end
end

function TopBar:decide_enabled()
	if options.moduo then   -- 摩多 3：摩多开关（全屏时也在）
		self.enabled = self.moduo_on ~= false
		return
	end
	if options.top_bar == 'no-border' then
		self.enabled = not state.border or state.title_bar == false or state.fullscreen
	else
		self.enabled = options.top_bar == 'always'
	end
	self.enabled = self.enabled and (options.top_bar_controls or options.top_bar_title ~= 'no' or state.has_playlist)
end

-- Set titles. Both have to be passed at the same time so that they can be normalized & deduplicated.
function TopBar:update_render_titles()
	local main, alt = self.main_title, self.alt_title

	if main == 'No file' then
		main = t('No file')
	end

	-- Fall back to alt title if main is empty
	if not main or main == '' then
		main, alt = alt, nil
	end

	-- Deduplicate the main and alt titles by checking if one completely
	-- contains the other, and using only the longer one.
	if main and alt and not self.show_alt_as_main then
		local longer_title, shorter_title
		if #main < #alt then
			longer_title, shorter_title = alt, main
		else
			longer_title, shorter_title = main, alt
		end

		local escaped_shorter_title = regexp_escape(shorter_title --[[@as string]])
		if string.match(longer_title --[[@as string]], escaped_shorter_title) then
			main, alt = longer_title, nil
		end
	end

	if self.show_alt_as_main and alt and alt ~= '' then
		main, alt = alt, nil
	end

	self.render_titles.main, self.render_titles.alt = main, alt
	self:update_dimensions()
	request_render()
end

function TopBar:select_current_chapter()
	local current_chapter_index = self.current_chapter and self.current_chapter.index
	local current_chapter
	if state.time and state.chapters then
		_, current_chapter = itable_find(state.chapters, function(c) return state.time >= c.time end, #state.chapters, 1)
	end
	local new_chapter_index = current_chapter and current_chapter.index
	if current_chapter_index ~= new_chapter_index then
		self.current_chapter = current_chapter
		if itable_has(config.top_bar_flash_on, 'chapter') then
			self:flash()
		end
		self:update_dimensions()
	end
end

function TopBar:update_dimensions()
	self.size = round(options.top_bar_size * state.scale)
	self.title_spacing = round(1 * state.scale)
	self.icon_size = round(self.size * 0.5)
	self.font_size = math.floor((self.size - (math.ceil(self.size * 0.25) * 2)) * options.font_scale)
	self.alt_title_size = round(self.font_size * 1.2)
	self.chapter_size = round(self.font_size * 1.1)
	local window_border_size = Elements:v('window_border', 'size', 0)
	local min_hitbox_height = self.size
	if self.render_titles.alt and options.top_bar_alt_title_place == 'below' then
		min_hitbox_height = min_hitbox_height + self.title_spacing + self.alt_title_size
	end
	if self.current_chapter then
		min_hitbox_height = min_hitbox_height + self.title_spacing + self.chapter_size
	end
	self.ax = window_border_size
	self.ay = window_border_size
	self.bx = display.width - window_border_size
	-- We extend the hitbox so that people with low proximity options can still click on chapter button
	self.by = math.max(self.size + window_border_size, min_hitbox_height - options.proximity_in)
	-- 摩多 4：顶栏在窗口里的像素高度（摩多只在这一条里把按住拖动交给自己的窗口）
	if options.moduo then
		mp.set_property_native('user-data/moduo/topbar-px', self.enabled and (self.size + window_border_size) or 0)
	end
end

function TopBar:toggle_title()
	if options.top_bar_alt_title_place ~= 'toggle' then return end
	self.show_alt_as_main = not self.show_alt_as_main
	self:update_render_titles()
end

function TopBar:on_prop_time()
	self:select_current_chapter()
end

function TopBar:on_prop_chapters()
	self:select_current_chapter()
end

function TopBar:on_prop_border()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:on_prop_title_bar()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:on_prop_fullscreen()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:on_prop_maximized()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:on_prop_has_playlist()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:on_display() self:update_dimensions() end

function TopBar:on_options()
	self:decide_enabled()
	self:update_dimensions()
end

function TopBar:render()
	if options.moduo then return self:render_moduo() end   -- 摩多 12
	local visibility = self:get_visibility()
	if visibility <= 0 then return end
	local ass = assdraw.ass_new()
	-- `by` might be artificially extended so people with low proximity options
	-- can still click on chapter button, so we can't use it for rendering.
	local ax, ay, bx, by = self.ax, self.ay, self.bx, self.ay + self.size
	local margin = math.floor((self.size - self.font_size) / 4)

	-- 摩多 3：返回键在最左边
	if self.moduo_back then
		local rect = {ax = ax, ay = ay, bx = ax + self.size, by = by}
		local is_hover = get_point_to_rectangle_proximity(cursor, rect) <= 0
		local bg_size = self.size - margin
		moduo_back_zones(rect, self.moduo_back.command)   -- press starts the grab, release on the key goes back
		ass:rect(rect.ax + margin, rect.ay + margin, rect.ax + bg_size, rect.ay + bg_size, {
			color = is_hover and fg or bg, opacity = visibility * (is_hover and 1 or config.opacity.controls),
			radius = state.radius,
		})
		ass:icon(rect.ax + margin / 2 + bg_size / 2, rect.ay + margin / 2 + bg_size / 2, bg_size * 0.5,
			self.moduo_back.icon, {
				color = is_hover and bg or fg, border_color = is_hover and fg or bg, opacity = visibility,
				border = options.text_border * state.scale,
			})
		ax = ax + self.size
	end

	-- Window controls
	if options.top_bar_controls then
		local is_left, button_ax = options.top_bar_controls == 'left', 0
		if is_left then
			button_ax = ax
			ax = self.size * #self.buttons
		else
			button_ax = bx - self.size * #self.buttons
			bx = button_ax
		end

		for _, button in ipairs(self.buttons) do
			local rect = {ax = button_ax, ay = ay, bx = button_ax + self.size, by = by}
			local is_hover = get_point_to_rectangle_proximity(cursor, rect) <= 0
			local opacity = is_hover and 1 or config.opacity.controls
			local button_fg = is_hover and (button.hover_fg or bg) or fg
			local button_bg = is_hover and (button.hover_bg or fg) or bg
			if button.moduo_on and button.moduo_on() and not is_hover then   -- 摩多 3：置顶、面板开着时亮着
				button_fg, button_bg, opacity = bg, fg, 1
			end

			cursor:zone('primary_click', rect, button.command)

			local bg_size = self.size - margin
			local bg_ax, bg_ay = rect.ax + (is_left and margin or 0), rect.ay + margin
			local bg_bx, bg_by = bg_ax + bg_size, bg_ay + bg_size

			ass:rect(bg_ax, bg_ay, bg_bx, bg_by, {
				color = button_bg, opacity = visibility * opacity, radius = state.radius,
			})

			local icon = (button.moduo_max and self.moduo_maximized) and 'filter_none' or button.icon   -- 摩多 3
			ass:icon(bg_ax + bg_size / 2, bg_ay + bg_size / 2, bg_size * 0.5, icon, {
				color = button_fg,
				border_color = button_bg,
				opacity = visibility,
				border = options.text_border * state.scale,
			})

			button_ax = button_ax + self.size
		end
	end

	-- Window title
	local main_title, alt_title = self.render_titles.main, self.render_titles.alt
	if main_title or state.has_playlist then
		local padding = round(self.font_size / 2)
		local left_aligned = options.top_bar_controls == 'left'
		local title_ax, title_bx, title_ay = ax + margin, bx - margin, self.ay + margin

		-- Playlist position
		if state.has_playlist then
			local text = state.playlist_pos .. '' .. state.playlist_count
			local formatted_text = '{\\b1}' .. state.playlist_pos .. '{\\b0\\fs' .. self.font_size * 0.9 .. '}/'
				.. state.playlist_count
			local opts = {size = self.font_size, wrap = 2, color = fgt, opacity = visibility}
			local rect_width = round(text_width(text, opts) + padding * 2)
			local ax = left_aligned and title_bx - rect_width or title_ax
			local rect = {
				ax = ax,
				ay = title_ay,
				bx = ax + rect_width,
				by = by - margin,
			}
			local opacity = get_point_to_rectangle_proximity(cursor, rect) <= 0
				and 1 or config.opacity.playlist_position
			if opacity > 0 then
				ass:rect(rect.ax, rect.ay, rect.bx, rect.by, {
					color = fg, opacity = visibility * opacity, radius = state.radius,
				})
			end
			ass:txt(rect.ax + (rect.bx - rect.ax) / 2, rect.ay + (rect.by - rect.ay) / 2, 5, formatted_text, opts)
			if left_aligned then title_bx = rect.ax - margin else title_ax = rect.bx + margin end

			-- Click action
			cursor:zone('primary_click', rect, function() mp.command('script-binding uosc/playlist') end)
		end

		-- Skip rendering titles if there's not enough horizontal space
		if title_bx - title_ax > self.font_size * 3 and options.top_bar_title ~= 'no' then
			-- Main title
			if main_title then
				local opts = {
					size = self.font_size,
					wrap = 2,
					color = bgt,
					opacity = visibility,
					border = options.text_border * state.scale,
					border_color = bg,
					clip = string.format('\\clip(%d, %d, %d, %d)', self.ax, ay, title_bx, by),
				}
				local rect_ideal_width = round(text_width(main_title, opts) + padding * 2)
				local rect_width = math.min(rect_ideal_width, title_bx - title_ax)
				local ax = left_aligned and title_bx - rect_width or title_ax
				local by = by - margin
				local title_rect = {ax = ax, ay = title_ay, bx = ax + rect_width, by = by}

				if options.top_bar_alt_title_place == 'toggle' then
					cursor:zone('primary_click', title_rect, function() self:toggle_title() end)
				end

				ass:rect(title_rect.ax, title_rect.ay, title_rect.bx, title_rect.by, {
					color = bg, opacity = visibility * config.opacity.title, radius = state.radius,
				})
				local align = left_aligned and rect_ideal_width == rect_width and 6 or 4
				local x = align == 6 and title_rect.bx - padding or ax + padding
				ass:txt(x, ay + (self.size / 2), align, main_title, opts)
				title_ay = by + self.title_spacing
			end

			-- Alt title
			if alt_title and options.top_bar_alt_title_place == 'below' then
				local by = title_ay + self.alt_title_size
				local opts = {
					size = round(self.alt_title_size * 0.77),
					wrap = 2,
					color = bgt,
					border = options.text_border * state.scale,
					border_color = bg,
					opacity = visibility,
				}
				local rect_ideal_width = round(text_width(alt_title, opts) + padding * 2)
				local rect_width = math.min(rect_ideal_width, title_bx - title_ax)
				local ax = left_aligned and title_bx - rect_width or title_ax
				local bx = ax + rect_width
				opts.clip = string.format('\\clip(%d, %d, %d, %d)', title_ax, title_ay, bx, by)
				ass:rect(ax, title_ay, bx, by, {
					color = bg, opacity = visibility * config.opacity.title, radius = state.radius,
				})
				local align = left_aligned and rect_ideal_width == rect_width and 6 or 4
				local x = align == 6 and bx - padding or ax + padding
				ass:txt(x, title_ay + self.alt_title_size / 2, align, alt_title, opts)
				title_ay = by + self.title_spacing
			end

			-- Current chapter
			if self.current_chapter then
				local padding_half = round(padding / 2)
				local prefix, postfix = left_aligned and '' or '└ ', left_aligned and ' ┘' or ''
				local text = prefix .. self.current_chapter.index .. ': ' .. self.current_chapter.title .. postfix
				local next_chapter = state.chapters[self.current_chapter.index + 1]
				local chapter_end = next_chapter and next_chapter.time or state.duration or 0
				local remaining_time = ((state.time or 0) - chapter_end) /
					(options.destination_time == 'time-remaining' and 1 or state.speed)
				local remaining_human = format_time(remaining_time, math.abs(remaining_time))
				local opts = {
					size = round(self.chapter_size * 0.77),
					italic = true,
					wrap = 2,
					color = bgt,
					border = options.text_border * state.scale,
					border_color = bg,
					opacity = visibility * 0.8,
				}
				local remaining_width = timestamp_width(remaining_human, opts)
				local remaining_box_width = remaining_width + padding_half * 2

				-- Title
				local max_bx = title_bx - remaining_box_width - self.title_spacing
				local rect_ideal_width = round(text_width(text, opts) + padding * 2)
				local rect_width = math.min(rect_ideal_width, max_bx - title_ax)
				local ax = left_aligned and title_bx - rect_width or title_ax
				local rect = {
					ax = ax,
					ay = title_ay,
					bx = ax + rect_width,
					by = title_ay + self.chapter_size,
				}
				opts.clip = string.format('\\clip(%d, %d, %d, %d)', title_ax, title_ay, rect.bx, rect.by)
				ass:rect(rect.ax, rect.ay, rect.bx, rect.by, {
					color = bg, opacity = visibility * config.opacity.title, radius = state.radius,
				})
				local align = left_aligned and rect_ideal_width == rect_width and 6 or 4
				local x = align == 6 and rect.bx - padding or rect.ax + padding
				ass:txt(x, rect.ay + self.chapter_size / 2, align, text, opts)

				-- Time
				local time_ax = left_aligned
					and rect.ax - self.title_spacing - remaining_box_width or rect.bx + self.title_spacing
				local time_bx = time_ax + remaining_box_width
				opts.clip = nil
				ass:rect(time_ax, rect.ay, time_bx, rect.by, {
					color = bg, opacity = visibility * config.opacity.title, radius = state.radius,
				})
				ass:txt(time_ax + padding_half, rect.ay + self.chapter_size / 2, 4, remaining_human, opts)

				-- Click action
				rect.bx = time_bx
				cursor:zone('primary_click', rect, function() mp.command('script-binding uosc/chapters') end)

				title_ay = rect.by + self.title_spacing
			end
		end
		self.title_by = title_ay - 1
	else
		self.title_by = ay
	end

	return ass
end

-- 摩多 12：顶栏。高 40，左内边距 8；顶上压暗（黑 70% 渐到透明，高 120，用模糊的色块
-- 近似）；返回键 32 × 32；离 8 是番名（14 粗，白）、隔 12「第 8 集 · 集名」（13，白 72%），放不下时末尾截掉；
-- 右边面板键、置顶键 32 × 32（间距 2），再右边窗口键各 46 × 40、图标 16、白 72%，悬停白 10% 底、白图标，关闭键
-- 悬停 #C42B1C 底；面板开着时面板键白 12% 底、窗口键不在这里（置顶键右边留 8）；全屏时没有窗口键和置顶键，
-- 面板键右边是退出全屏，再留 8。
local function moduo_scrim(ass, ax, ay, bx, by, opacity, blur)
	ass:new_event()
	ass:append('{\\pos(0,0)\\rDefault\\an7\\bord0\\shad0\\blur' .. blur .. '\\1c&H000000&' .. ass.opacity(nil, opacity) .. '}')
	ass:draw_start()
	ass:rect_cw(ax, ay, bx, by)
	ass:draw_stop()
end
moduo_scrim_rect = moduo_scrim   -- ModuoSeekbar 也用（控制条那一段的压暗）

function TopBar:render_moduo()
	local visibility = self:get_visibility()
	if visibility <= 0 then
		moduo_back_rect = nil
		return
	end
	local ass = assdraw.ass_new()
	local s = state.scale
	local h = round(40 * s)
	-- 摩多 18：顶栏的面板、置顶键和窗口键一样 46 × 40、直角，贴满顶栏高（原来 32 的圆角小键），图标 20；返回键 40 × 40
	-- 直角贴左上角，图标离左、离顶都是 10（左边距等于顶边距）
	local small = h
	local small_w = round(46 * s)
	local radius = 0
	local top = 0

	-- 压暗：黑 70% 渐到透明，高 120
	moduo_scrim(ass, -round(60 * s), -round(120 * s), display.width + round(60 * s), round(60 * s),
		visibility * 0.7, round(60 * s))

	local function small_button(ax, button, selected, width)
		width = width or small_w
		local rect = {ax = ax, ay = top, bx = ax + width, by = top + small}
		if button == self.moduo_back then moduo_back_rect = rect end
		local hover = get_point_to_rectangle_proximity(cursor, rect) <= 0
		if button == self.moduo_back then
			moduo_back_zones(rect, button.command)   -- press starts the grab, release on the key goes back
		else
			cursor:zone('primary_click', rect, button.command)
		end
		if selected or hover then
			ass:rect(rect.ax, rect.ay, rect.bx, rect.by, {
				color = 'FFFFFF', opacity = visibility * (selected and 0.12 or 0.10), radius = radius,
			})
		end
		if button.moduo_outline then
			-- 摩多 21：空心图标（置顶键没置顶时）。图标字体只有实心的，不另带字体：同一个字形
			-- 只画 1.5 的描边、填充透明。描边往外长，字号小一号让大小和实心的差不多。
			ass:icon(ax + width / 2, top + small / 2, round(18 * s), button.icon, {
				color = 'FFFFFF', border = math.max(1, 1.5 * s), border_color = 'FFFFFF',
				opacity = {primary = 0, border = visibility},
			})
		else
			ass:icon(ax + width / 2, top + small / 2, round(20 * s), button.icon, {color = 'FFFFFF', opacity = visibility})
		end
		return rect.bx
	end

	-- 左：返回、标题。摩多 18：返回键贴左边（左内边距 0），图标离左和离顶一样
	local x = 0
	if self.moduo_back then x = small_button(x, self.moduo_back, false, h) end
	x = x + round(8 * s)

	-- 右：从右往左排
	local bx = display.width
	local window_keys = not self.moduo_fullscreen
	if window_keys then
		local kw = round(46 * s)
		local keys = {
			{icon = 'close', close = true},
			{icon = self.moduo_maximized and 'filter_none' or 'crop_square'},
			{icon = 'remove'},
		}
		local by_icon = {}
		for _, b in ipairs(self.buttons) do by_icon[b.icon] = b end
		for _, key in ipairs(keys) do
			local source = by_icon[key.icon == 'filter_none' and 'crop_square' or key.icon]
			local rect = {ax = bx - kw, ay = 0, bx = bx, by = h}
			local hover = get_point_to_rectangle_proximity(cursor, rect) <= 0
			if source then cursor:zone('primary_click', rect, source.command) end
			if hover then
				ass:rect(rect.ax, rect.ay, rect.bx, rect.by, {
					color = key.close and '1C2BC4' or 'FFFFFF', opacity = visibility * (key.close and 1 or 0.10),
				})
			end
			ass:icon(rect.ax + kw / 2, h / 2, round(20 * s), key.icon, {   -- 摩多 18：窗口键图标 20（原来 16）
				color = 'FFFFFF', opacity = visibility * (hover and 1 or 0.72),
			})
			bx = rect.ax
		end
	end   -- 摩多 18：全屏时退出全屏键也贴右边（键都是 46 × 40 直角，原来右边留 8）
	-- 面板键、置顶键（全屏时：面板键、退出全屏）
	local smalls = {}
	for _, b in ipairs(self.buttons) do
		if b.icon == 'view_sidebar' or b.icon == 'push_pin' or b.icon == 'fullscreen_exit' then
			smalls[#smalls + 1] = b
		end
	end
	local gap = 0   -- 摩多 18：和窗口键一样挨着
	for i = #smalls, 1, -1 do
		local b = smalls[i]
		local ax = bx - small_w
		if b.icon == 'push_pin' then
			-- 摩多 21：置顶键不靠底色：置顶了是实心图钉，没置顶是空心的
			small_button(ax, {icon = b.icon, command = b.command, moduo_outline = not (b.moduo_on and b.moduo_on())}, false)
		else
			small_button(ax, b, b.moduo_on and b.moduo_on() or false)
		end
		bx = ax - gap
	end

	-- 标题：番名 18 粗白，隔 12「第 8 集 · 集名」14 白 72%，放不下时截掉（摩多 18：原来 14 / 13，调大了）
	local main = (self.moduo_title_main and self.moduo_title_main ~= '') and self.moduo_title_main
		or self.render_titles.main
	local sub = self.moduo_title_sub
	if main and bx - x > round(40 * s) then
		local clip = string.format('\\clip(%d,%d,%d,%d)', x, 0, bx - round(8 * s), h)
		local main_opts = {size = round(18 * s * options.font_scale), bold = true, color = 'FFFFFF',
			opacity = visibility, clip = clip, border = options.text_border * s, border_color = '000000'}
		ass:txt(x, h / 2, 4, ass_escape(main), main_opts)
		if sub and sub ~= '' then
			local mw = text_width(main, main_opts)
			ass:txt(x + mw + round(12 * s), h / 2, 4, ass_escape(sub), {
				size = round(14 * s * options.font_scale), color = 'FFFFFF', opacity = visibility * 0.72, clip = clip,
				border = options.text_border * s, border_color = '000000',
			})
		end
	end

	-- 拖窗口：标题那一段不放任何点击区（uosc 允许 mpv 拖，runner 交给宿主窗口）
	return ass
end

return TopBar
