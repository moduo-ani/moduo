-- 摩多 20：从底栏按钮弹出的菜单（截图选项、倍速、字幕、音轨）和右键菜单。不用 uosc 自己的 Menu：那个开着时压暗画面、
-- 藏起控件，样子也改不到这一种。
-- 摩多 26：播放设置面板照 P-03 字幕菜单的样子，菜单跟着统一成同一种卡片，
-- 取代「弹出菜单三种」的第一种（#202527 底、圆角 8、阴影、行高 32）。
--   外观：底 #111415 不透明，1px 白 10% 的边，圆角 12，内边距 6；没有阴影，画面不压暗。
--   宽度：截图选项、倍速 200，音轨 300，字幕 320，其他 264。
--   位置：从按钮上方弹出，底边离控制条顶 8，左右对着按钮，离画面边至少 24。放不下（行多）时上沿停在顶栏下面 8，
--         里面滚轮滚动。
--   标题行（title；右键菜单没有）：左边菜单名 13 粗；右边这个菜单的总开关（head_toggle + head_command，字幕菜单的
--         「显示」）或一句提示（head_hint，12 号 #7C8588）。内边距上 6、左右 8、下 8。
--   行：高 36，左右内边距 8，圆角 6；字 13 号 #ECEFEF；有第二行的（sub，轨道）按内容撑高，上下 6，第二行 12 号
--       #7C8588；左边 20 宽一格放图标（20，#A7AFB1）或当前项的对勾，和字之间 8；当前项的对勾和字都是 #5BD6CC；
--       悬停白 10%；右边的当前值（hint）13 号 #A7AFB1；有下一级的末尾 chevron_right 16；开关（toggle）36 × 20 圆头。
--       分隔线（separator，画在这一行下面）高 1、白 8%、左右缩进 8、上下各 6。
--   开着时：顶栏、控制条一直显示；打开它的那个键用选中底色（白 12%）；点菜单外面只关菜单（不暂停、不点到别的键）；
--         Esc 关菜单（不离开播放器）；上下键挑一行（从当前项开始），回车选。选了一行就执行它的命令（摩多的
--         user-data/moduo/cmd）并关上。
-- 摩多发：script-message-to uosc moduo-menu <JSON> {type, items: [{title, value, hint?, sub?, icon?, active?,
--         toggle?, separator?}]}；同一种菜单开着时再发一次就是换内容（位置不变）。moduo-menu-close 关上。
-- 右键菜单（moduo-context，宽 264）出在鼠标处，放不下往里挪；它里面带 submenu 的行（字幕、音轨、倍速、画面比例）
-- 选了以后，摩多发来的那一级菜单出在原处（那一行的位置），不跑到底栏按钮上方。disabled 的行灰掉（白 28%）、点不了。
-- 开着的是哪一种写进 user-data/moduo/menu（关着时空），测试看它。
local Element = require('elements/Element')

---@class ModuoMenu : Element
local ModuoMenu = class(Element)

local BG = '151411'          -- #111415
local TEXT = 'EFEFEC'        -- #ECEFEF
local TERTIARY = '88857C'    -- #7C8588
local SECONDARY = 'B1AFA7'   -- #A7AFB1
local ACCENT_TEXT = 'CCD65B' -- #5BD6CC
local ACCENT = 'C4CF45'      -- #45CFC4

local WIDTHS = {['moduo-screenshot'] = 200, ['moduo-speed'] = 200, ['moduo-audio'] = 300, ['moduo-subtitles'] = 320,
	['moduo-context'] = 264, ['moduo-aspect'] = 200}

-- 打开这一种菜单的那个底栏键
local OPENERS = {
	['moduo-speed'] = function(e) return e.name == 'moduo_speed' end,
	['moduo-screenshot'] = function(e) return e.name == 'moduo_shot_more' end,
	['moduo-subtitles'] = function(e) return e.icon == 'subtitles' end,
	['moduo-audio'] = function(e) return e.icon == 'graphic_eq' end,
}

function ModuoMenu:new(child) return Class.new(self, child) --[[@as ModuoMenu]] end
function ModuoMenu:init(child)
	-- 摩多 26：右键菜单的下一级是同一种菜单的另一个实例（在一级上面一层画），由一级管开关
	if child then
		Element.init(self, 'moduo_submenu', {render_order = 22, ignores_curtain = true})
		self.is_child, self.menu, self.scroll = true, nil, 0
		return
	end
	Element.init(self, 'moduo_menu', {render_order = 21, ignores_curtain = true})
	self.menu = nil
	self.scroll = 0
	self.closed_type, self.closed_at = nil, 0
	mp.register_script_message('moduo-menu', function(json)
		local data = utils.parse_json(json or '')
		if type(data) ~= 'table' or type(data.items) ~= 'table' then return end
		self:open(data)
	end)
	mp.register_script_message('moduo-menu-close', function() self:close() end)
end

function ModuoMenu:get_visibility() return 1 end

local function opener_of(type)
	local pick = OPENERS[type]
	local controls = Elements.controls
	if not pick or not controls or not controls.layout then return nil end
	for _, control in ipairs(controls.layout) do
		local e = control.element
		if e and not control.hide and pick(e) then return e end
	end
	return nil
end

function ModuoMenu:open(data)
	-- 点菜单外面关上时正好点在打开它的键上：键的命令绕摩多一圈又把它打开。刚关上的同一种不再打开。
	-- 右键菜单不算（没有打开它的键）：以前刚关上、刚选完一项的 0.8 秒里右键没反应。
	if not self.menu and data.type ~= 'moduo-context' and data.type == self.closed_type
		and mp.get_time() - self.closed_at < 0.8 then return end
	local same = self.menu and self.menu.type == data.type
	if self.menu and not same then self:close() end
	self.menu = data
	if not same then
		self.scroll = 0
		-- 出在哪：右键菜单在鼠标处；右键菜单里选的下一级在那一行的位置；其他从打开它的底栏键上方
		self.at = nil
		if data.type == 'moduo-context' then
			self.at = {x = cursor.x, y = cursor.y}
		elseif self.next_at and mp.get_time() < self.next_at.until_time then
			self.at = {x = self.next_at.x, y = self.next_at.y}
		end
		self.next_at = nil
		self.opener = (not self.at) and opener_of(data.type) or nil
		if self.opener then self.opener.moduo_selected = true end
		mp.add_forced_key_binding('ESC', 'moduo-menu-esc', function() self:close() end)
		self.key_index = nil
		for i, item in ipairs(data.items) do
			if item.active then self.key_index = i end
		end
		-- 键盘挑的是哪一级：→ 展开下一级以后是下一级，← 收起回到一级
		local function target()
			local c = self.child_el
			if self.key_child and c and c.menu then return c end
			return self
		end
		local function move(d)
			local t = target()
			local n = #t.menu.items
			if n == 0 then return end
			t.key_index = ((t.key_index or (d > 0 and 0 or 1)) - 1 + d) % n + 1
			t.key_moved, t.key_used = true, true
			request_render()
		end
		local function enter()
			local t = target()
			local item = t.key_used and t.key_index and t.menu.items[t.key_index]
			if item then t:select(item, t.rows_at and t.rows_at[t.key_index]) end
		end
		if data.type == 'moduo-context' then
			mp.add_forced_key_binding('RIGHT', 'moduo-menu-right', function()
				local item = not self.key_child and self.key_index and self.menu.items[self.key_index]
				if item and item.children then
					self:open_child(self.key_index)
					local c = self.child_el
					c.key_index, c.key_used, c.key_moved = 1, true, true
					self.key_child = true
					request_render()
				end
			end)
			mp.add_forced_key_binding('LEFT', 'moduo-menu-left', function()
				if self.key_child then self:close_child() end
			end)
		end
		mp.add_forced_key_binding('UP', 'moduo-menu-up', function() move(-1) end, {repeatable = true})
		mp.add_forced_key_binding('DOWN', 'moduo-menu-down', function() move(1) end, {repeatable = true})
		mp.add_forced_key_binding('ENTER', 'moduo-menu-enter', enter)
		mp.add_forced_key_binding('KP_ENTER', 'moduo-menu-kpenter', enter)
		moduo_pin_controls('menu', true)
		mp.set_property_native('user-data/moduo/menu', data.type or 'menu')
		-- 测试用：环境变量 MODUO_UOSC_MENU_SHOTS 是一个目录时，每次打开菜单 0.6 秒后存一张 mpv 窗口的截图
		local shots = os.getenv('MODUO_UOSC_MENU_SHOTS')
		if shots and shots ~= '' then
			local name = shots .. '/menu-' .. tostring(data.type or 'menu') .. '.png'
			mp.add_timeout(0.6, function() mp.commandv('screenshot-to-file', name, 'window') end)
		end
	end
	request_render()
end

function ModuoMenu:close()
	if not self.menu then return end
	self.closed_type, self.closed_at = self.menu.type, mp.get_time()
	self.menu = nil
	if self.opener then self.opener.moduo_selected = nil end
	self.opener = nil
	self:close_child()
	for _, name in ipairs({'moduo-menu-esc', 'moduo-menu-up', 'moduo-menu-down', 'moduo-menu-enter', 'moduo-menu-kpenter',
		'moduo-menu-right', 'moduo-menu-left'}) do
		mp.remove_key_binding(name)
	end
	self.key_index, self.key_moved, self.key_used, self.rows_at = nil, nil, nil, nil
	moduo_pin_controls('menu', false)
	mp.set_property_native('user-data/moduo/menu', '')
	request_render()
end

function ModuoMenu:select(item, row)
	if item.disabled then return end
	-- 下一级里选了一项：执行它，两级一起收起
	if self.is_child then
		local parent = self.parent
		if parent then parent:close() end
		if item.value and item.value ~= '' and item.value ~= 'ignore' then mp.command(item.value) end
		return
	end
	-- 右键菜单里带下一级的行：点它立刻在旁边展开（不关一级）
	if item.children then
		for i, it in ipairs(self.menu.items) do
			if it == item then self:open_child(i) end
		end
		return
	end
	-- 下一级菜单：摩多一会儿发过来，出在这一行的位置
	if item.submenu and row then self.next_at = {x = row.ax, y = row.ay, until_time = mp.get_time() + 1.5} end
	self:close()
	if item.value and item.value ~= '' and item.value ~= 'ignore' then mp.command(item.value) end
end

-- 摩多 26：右键菜单的下一级。光标在带 › 的行上停 150 毫秒，下一级
-- 在这一行右边展开（离一级 4，第一行和这一行对齐；右边放不下就往左，下面放不下就往上挪），一级留着。斜着往下一级移的
-- 时候，只要还在「光标、下一级靠这边的上角、下角」的三角里，下一级不换不收。在别的带 › 的行上停够 300 毫秒才换，停在
-- 没有下一级的行上 300 毫秒后收起。→ 展开、← 收起；在下一级里选了一项两级一起收。
function ModuoMenu:open_child(index)
	local item = self.menu and self.menu.items[index]
	local row = self.rows_at and self.rows_at[index]
	if not item or not item.children or not row or not self.rect then return end
	self.child_el = self.child_el or ModuoMenu:new(true)
	local c = self.child_el
	c.parent = self
	c.menu = {type = item.children_type or 'moduo-child', items = item.children}
	c.scroll, c.key_index, c.key_used, c.key_moved, c.rows_at = 0, nil, nil, nil, nil
	local s = state.scale
	local w = round((WIDTHS[c.menu.type] or 264) * s)
	local gap, pad = round(4 * s), round(6 * s)
	local x = self.rect.bx + gap
	if x + w > moduo_free_right() - round(24 * s) then x = self.rect.ax - gap - w end
	c.at = {x = x, y = row.ay - pad}
	self.child_row = index
	-- 测试看它：开着的下一级是哪一种（关着时空）；MODUO_UOSC_MENU_SHOTS 时 0.5 秒后存一张截图
	mp.set_property_native('user-data/moduo/submenu', c.menu.type .. (x < self.rect.ax and ' left' or ' right'))
	local shots = os.getenv('MODUO_UOSC_MENU_SHOTS')
	if shots and shots ~= '' then
		local name = shots .. '/submenu-' .. tostring(c.menu.type) .. '.png'
		mp.add_timeout(0.5, function() mp.commandv('screenshot-to-file', name, 'window') end)
	end
	self.tri_anchor = cursor.x < math.huge and {x = cursor.x, y = cursor.y} or nil
	request_render()
end

function ModuoMenu:close_child()
	local c = self.child_el
	local was_open = c and c.menu
	if c then c.menu, c.rect = nil, nil end
	self.child_row, self.tri_anchor, self.key_child = nil, nil, nil
	if was_open then mp.set_property_native('user-data/moduo/submenu', '') end
	request_render()
end

local function in_triangle(p, a, b, c)
	local function side(p1, p2, p3) return (p1.x - p3.x) * (p2.y - p3.y) - (p2.x - p3.x) * (p1.y - p3.y) end
	local d1, d2, d3 = side(p, a, b), side(p, b, c), side(p, c, a)
	local neg = d1 < 0 or d2 < 0 or d3 < 0
	local pos = d1 > 0 or d2 > 0 or d3 > 0
	return not (neg and pos)
end

-- 一级每次画完调：hovered 是光标下（不是键盘挑）的那一行
function ModuoMenu:cascade(hovered)
	local now = mp.get_time()
	local c = self.child_el
	local open = c and c.menu and c.rect
	if open and get_point_to_rectangle_proximity(cursor, c.rect) <= 0 then
		self.hover_row, self.hover_since = nil, nil
		return
	end
	-- 斜着往下一级移：这一下比上一下更靠近下一级、而且在「上一个位置、下一级靠这边的上角、下角」的三角里，就先不换
	-- 不收（最多 0.5 秒）。往回移、停住不动都不算，照常换或收。
	local last = self.tri_anchor
	if cursor.x < math.huge then self.tri_anchor = {x = cursor.x, y = cursor.y} end
	if open and hovered ~= self.child_row and last and cursor.x < math.huge then
		local right = c.rect.ax > self.rect.ax
		local ex = right and c.rect.ax or c.rect.bx
		local toward = right and cursor.x > last.x or (not right and cursor.x < last.x)
		self.tri_since = self.tri_since or now
		if toward and now - self.tri_since < 0.5
			and in_triangle(cursor, last, {x = ex, y = c.rect.ay}, {x = ex, y = c.rect.by}) then
			self.hover_row, self.hover_since = nil, nil
			mp.add_timeout(0.1, request_render)
			return
		end
	else
		self.tri_since = nil
	end
	if hovered ~= self.hover_row then
		self.hover_row, self.hover_since = hovered, now
		if hovered then
			mp.add_timeout(0.16, request_render)
			mp.add_timeout(0.31, request_render)
		end
	end
	if not hovered then return end
	local item = self.menu.items[hovered]
	local dwell = now - (self.hover_since or now)
	if item.children and not item.disabled then
		if self.child_row ~= hovered and dwell >= (open and 0.3 or 0.15) then
			self:open_child(hovered)
			self.key_child = nil
		end
	elseif open and dwell >= 0.3 then
		self:close_child()
	end
end

-- 一行的高度（含它下面的分隔线）
local function row_height(item, s)
	local h = round(36 * s)
	if item.sub and item.sub ~= '' then
		h = math.max(h, round(6 * s) * 2 + round(13 * s * options.font_scale * 1.35) + round(12 * s * options.font_scale * 1.3))
	end
	return h, (item.separator and round(13 * s) or 0)
end

-- 标题行的高度（没有标题时 0）：上 6、一行（13 号字，有开关时按开关的 20 高）、下 8
local function head_height(menu, s)
	if not menu.title or menu.title == '' then return 0 end
	return round(6 * s) + math.max(round(13 * s * options.font_scale * 1.35), round(20 * s)) + round(8 * s)
end

function ModuoMenu:render()
	local menu = self.menu
	if not menu then return end
	local s = state.scale
	local ass = assdraw.ass_new()
	local items = menu.items
	local pad = round(6 * s)
	local w = round((WIDTHS[menu.type] or 264) * s)
	local head = head_height(menu, s)   -- 标题行不滚动

	-- 内容总高
	local content = 0
	for _, item in ipairs(items) do
		local h, sep = row_height(item, s)
		content = content + h + sep
	end
	local top_limit = round(48 * s)
	local free = moduo_free_right()
	local margin = round(24 * s)
	local ax, ay, by, h
	if self.at then
		-- 鼠标处（右键）或原处（下一级）：左上角对着那一点，下面放不下就放到那一点上面，再不行贴着上下边
		local bottom_limit = display.height - round(8 * s)
		h = math.min(content + pad * 2 + head, bottom_limit - top_limit)
		ax = round(clamp(margin, self.at.x, math.max(margin, free - margin - w)))
		ay = self.at.y
		if self.is_child then
			ay = math.min(ay, bottom_limit - h)   -- 下一级：下面放不下就整体往上挪（离窗口底至少 8）
		elseif ay + h > bottom_limit then
			ay = self.at.y - h
		end
		ay = round(clamp(top_limit, ay, bottom_limit - h))
		by = ay + h
	else
		by = display.height - round(96 * s) - round(8 * s)
		h = math.min(content + pad * 2 + head, by - top_limit)
		ay = by - h
		local cx = self.opener and (self.opener.ax + self.opener.bx) / 2 or (cursor.x > 0 and cursor.x or free / 2)
		ax = round(clamp(margin, cx - w / 2, math.max(margin, free - margin - w)))
	end
	local max_scroll = math.max(0, content + pad * 2 + head - h)
	self.scroll = clamp(0, self.scroll, max_scroll)
	local bx = ax + w
	local rect = {ax = ax, ay = ay, bx = bx, by = by}
	self.rect = rect

	-- 下一级不管点外面、返回键（一级管，两级一起收）
	if not self.is_child then
		-- 点外面：只关菜单（挡住底下的键和画面）；菜单里按下不关
		cursor:zone('primary_down', display, function() self:close() end)
		-- 菜单外面右键：关上，在这里弹右键菜单（和系统的右键菜单一样；以前这一下只关菜单，要再右键一次）
		cursor:zone('secondary_down', display, function()
			self:close()
			mp.commandv('set', 'user-data/moduo/cmd', 'context-menu')
		end)
	end
	cursor:zone('primary_down', rect, function() end)
	cursor:zone('secondary_down', rect, function() end)
	-- 顶栏的返回键：关菜单，同时回摩多（不用点两次）
	if moduo_back_rect and not self.is_child then cursor:zone('primary_down', moduo_back_rect, function()
		self:close()
		moduo_back_press()
	end) end
	cursor:zone('wheel_down', rect, function()
		self.scroll = clamp(0, self.scroll + round(40 * s), max_scroll)
		request_render()
	end)
	cursor:zone('wheel_up', rect, function()
		self.scroll = clamp(0, self.scroll - round(40 * s), max_scroll)
		request_render()
	end)

	-- 底、边（没有阴影）
	local radius = round(12 * s)
	ass:rect(ax, ay, bx, by, {
		color = BG, opacity = {primary = 1, border = 0.10}, radius = radius, border = 1, border_color = 'FFFFFF',
	})

	local text_size = round(13 * s * options.font_scale)
	local small_size = round(12 * s * options.font_scale)
	local icon_size = round(20 * s)
	-- 标题行：菜单名 13 粗；右边总开关或提示
	if head > 0 then
		local hx = ax + pad + round(8 * s)
		local hcy = ay + pad + round(6 * s) + (head - round(6 * s) - round(8 * s)) / 2
		ass:txt(hx, hcy, 4, ass_escape(tostring(menu.title)), {size = text_size, bold = true, color = TEXT, opacity = 1})
		local hr = bx - pad - round(8 * s)
		if menu.head_toggle ~= nil then
			local tw, th = round(36 * s), round(20 * s)
			local on = menu.head_toggle == true
			ass:rect(hr - tw, hcy - th / 2, hr, hcy + th / 2, {
				color = on and ACCENT or 'FFFFFF', opacity = on and 1 or 0.24, radius = th / 2,
			})
			local kr = round(8 * s)
			local kx = on and (hr - round(2 * s) - kr) or (hr - tw + round(2 * s) + kr)
			ass:circle(kx, hcy, kr, {color = on and '1F2104' or '161512', opacity = 1})
			-- 点开关：执行它的命令（摩多切换后把菜单发回来换上新状态），菜单不关
			if menu.head_command then
				local zone = {ax = hr - tw - round(4 * s), ay = ay + pad, bx = hr + round(4 * s), by = ay + pad + head}
				cursor:zone('primary_click', zone, function()
					menu.head_toggle = not on
					request_render()
					mp.command(menu.head_command)
				end)
			end
		elseif menu.head_hint and menu.head_hint ~= '' then
			ass:txt(hr, hcy, 6, ass_escape(tostring(menu.head_hint)), {size = small_size, color = TERTIARY, opacity = 1})
		end
	end

	local clip = string.format('\\clip(%d,%d,%d,%d)', ax, ay + pad + head, bx, by - pad)
	local y = ay + pad + head - self.scroll
	local hovered_index = nil
	for index, item in ipairs(items) do
		local rh, sep = row_height(item, s)
		local row = {ax = ax + pad, ay = y, bx = bx - pad, by = y + rh}
		self.rows_at = self.rows_at or {}
		self.rows_at[index] = row   -- 键盘回车选下一级时用（下一级出在这一行的位置）
		-- 键盘挑到的这一行：滚进来
		if self.key_moved and index == self.key_index then
			self.key_moved = nil
			if row.ay < ay + pad + head then
				self.scroll = self.scroll - (ay + pad + head - row.ay)
				request_render()
			elseif row.by > by - pad then
				self.scroll = self.scroll + (row.by - (by - pad))
				request_render()
			end
		end
		if row.by > ay and row.ay < by then
			local visible = {ax = row.ax, ay = math.max(row.ay, ay + pad + head), bx = row.bx, by = math.min(row.by, by - pad)}
			local hover = visible.by > visible.ay and get_point_to_rectangle_proximity(cursor, visible) <= 0
			if hover and not item.disabled then hovered_index = index end
			if self.key_used then hover = index == self.key_index end
			if self.child_row == index then hover = true end   -- 下一级开着的那一行保持选中底
			if item.disabled then hover = false end   -- 按过上下键以后照键盘挑的那一行
			if hover then
				ass:rect(row.ax, row.ay, row.bx, row.by, {color = 'FFFFFF', opacity = 0.10, radius = round(6 * s), clip = clip})
			end
			if item.stepper then hover = false end   -- 加减行：只有键能点，整行不变色、不关菜单
			if visible.by > visible.ay and not item.disabled and not item.stepper then
				cursor:zone('primary_click', visible, function() self:select(item, row) end)
			end
			local fade = item.disabled and 0.28 or 1   -- 点不了的行：白 28%
			local x = row.ax + round(8 * s)
			local cy = (row.ay + row.by) / 2
			-- 左边一格：对勾或图标
			if item.active then
				ass:icon(x + icon_size / 2, cy, icon_size, 'check', {color = ACCENT_TEXT, opacity = 1, clip = clip})
			elseif item.icon then
				ass:icon(x + icon_size / 2, cy, icon_size, item.icon, {
					color = item.disabled and 'FFFFFF' or SECONDARY, opacity = fade, clip = clip,
				})
			end
			x = x + icon_size + round(8 * s)
			-- 右边：下一级的箭头、开关或当前值
			local right = row.bx - round(8 * s)
			if item.submenu then
				local chev = round(16 * s)
				ass:icon(right - chev / 2, cy, chev, 'chevron_right', {color = TERTIARY, opacity = 1, clip = clip})
				right = right - chev - round(4 * s)
			end
			if item.stepper then
				-- 摩多 26（字幕延迟）：减键、值、加键，键 28 × 28；点值归零；菜单不关（摩多改完发回新值）
				local k = round(28 * s)
				local st = item.stepper
				local value = tostring(st.value or '')
				local vw = text_width(value, {size = text_size}) + round(16 * s)
				local plus_x = right - k
				local value_x = plus_x - vw
				local minus_x = value_x - k
				for _, key in ipairs({{minus_x, st.minus, 'remove'}, {plus_x, st.plus, 'add'}}) do
					local kr = {ax = key[1], ay = cy - k / 2, bx = key[1] + k, by = cy + k / 2}
					local key_hover = not item.disabled and get_point_to_rectangle_proximity(cursor, kr) <= 0
					if key_hover then
						ass:rect(kr.ax, kr.ay, kr.bx, kr.by, {color = 'FFFFFF', opacity = 0.10, radius = round(6 * s), clip = clip})
					end
					ass:icon(kr.ax + k / 2, cy, round(18 * s), key[3], {
						color = item.disabled and 'FFFFFF' or TEXT, opacity = fade, clip = clip,
					})
					if not item.disabled and key[2] then
						cursor:zone('primary_click', kr, function() mp.command(key[2]) end)
					end
				end
				ass:txt(value_x + vw / 2, cy, 5, ass_escape(value), {
					size = text_size, color = item.disabled and 'FFFFFF' or SECONDARY, opacity = fade, clip = clip,
				})
				if not item.disabled and st.reset then
					cursor:zone('primary_click', {ax = value_x, ay = cy - k / 2, bx = plus_x, by = cy + k / 2},
						function() mp.command(st.reset) end)
				end
				right = minus_x - round(8 * s)
			elseif item.toggle ~= nil then
				local tw, th = round(36 * s), round(20 * s)
				local on = item.toggle == true
				ass:rect(right - tw, cy - th / 2, right, cy + th / 2, {
					color = on and ACCENT or 'FFFFFF', opacity = on and 1 or 0.24, radius = th / 2, clip = clip,
				})
				local kr = round(8 * s)
				local kx = on and (right - round(2 * s) - kr) or (right - tw + round(2 * s) + kr)
				ass:circle(kx, cy, kr, {color = on and '1F2104' or '161512', opacity = 1, clip = clip})
				right = right - tw - round(8 * s)
			elseif item.hint and item.hint ~= '' then
				local hint = tostring(item.hint)
				ass:txt(right, cy, 6, ass_escape(hint), {size = text_size, color = SECONDARY, opacity = fade, clip = clip})
				right = right - text_width(hint, {size = text_size}) - round(8 * s)
			end
			local text_clip = string.format('\\clip(%d,%d,%d,%d)', x, math.max(row.ay, ay + pad + head), math.max(x, right),
				math.min(row.by, by - pad))
			local title = ass_escape(tostring(item.title or ''))
			local title_color = item.active and ACCENT_TEXT or TEXT   -- 当前项的字也是青色（P-03）
			if item.sub and item.sub ~= '' then
				local line1 = row.ay + round(6 * s) + round(text_size * 1.35) / 2
				local line2 = row.by - round(6 * s) - round(small_size * 1.3) / 2
				ass:txt(x, line1, 4, title, {size = text_size, color = title_color, opacity = 1, clip = text_clip})
				ass:txt(x, line2, 4, ass_escape(tostring(item.sub)), {
					size = small_size, color = TERTIARY, opacity = 1, clip = text_clip,
				})
			else
				ass:txt(x, cy, 4, title, {
					size = text_size, color = item.disabled and 'FFFFFF' or title_color, opacity = fade, clip = text_clip,
				})
			end
			if sep > 0 then
				local ly = row.by + round(6 * s)
				ass:rect(row.ax + round(8 * s), ly, row.bx - round(8 * s), ly + math.max(1, round(1 * s)), {
					color = 'FFFFFF', opacity = 0.08, clip = clip,
				})
			end
		end
		y = y + rh + sep
	end
	if not self.is_child and menu.type == 'moduo-context' then self:cascade(hovered_index) end
	return ass
end

return ModuoMenu
