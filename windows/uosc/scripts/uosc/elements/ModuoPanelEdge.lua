-- 摩多 25：播放设置面板的那一圈边。
--   面板是摩多画的一张圆角卡片，mpv 的窗口在那一块挖了个圆角洞露出它（runner）。窗口区域按整像素算、没有抗锯齿，
--   圆角是一级级的台阶；这里沿洞边画一圈 1px 的边，盖住台阶、外沿有抗锯齿。
--   洞比卡片每边小 1px：边整条由这里画（摩多那边只画卡片的底色），直边上就是一条 1px 的边，不会和摩多画的叠成两条。
--   边的颜色是不透明的「#111415 上叠白 10%」，和卡片原本的边一样，不随底下的画面变。
-- runner 写 user-data/moduo/panel-rect = "左,上,右,下,圆角"（mpv 窗口的像素；面板关着时空），这里照着画。
local Element = require('elements/Element')

---@class ModuoPanelEdge : Element
local ModuoPanelEdge = class(Element)

local EDGE = '2C2C29'   -- rgb(41,44,44)：#111415 上叠白 10%（ASS 是 BGR）

function ModuoPanelEdge:new() return Class.new(self) --[[@as ModuoPanelEdge]] end
function ModuoPanelEdge:init()
	Element.init(self, 'moduo_panel_edge', {render_order = 18, ignores_curtain = true})
	self.rect = nil
	self:observe_mp_property('user-data/moduo/panel-rect', 'native', function(_, v)
		local l, t, r, b, radius = tostring(v or ''):match('^(-?%d+),(-?%d+),(-?%d+),(-?%d+),(%d+)$')
		self.rect = l and {tonumber(l), tonumber(t), tonumber(r), tonumber(b), tonumber(radius)} or nil
		request_render()
	end)
end

function ModuoPanelEdge:get_visibility() return 1 end

function ModuoPanelEdge:render()
	local rc = self.rect
	if not rc then return end
	local ass = assdraw.ass_new()
	-- 填充全透明，只要 1px 的描边：描边在洞边两侧各 1px，洞里那一半被窗口区域裁掉，看得见的是洞外 1px
	ass:rect(rc[1], rc[2], rc[3], rc[4], {
		color = EDGE, border = 1, border_color = EDGE, radius = rc[5], opacity = {primary = 0, border = 1},
	})
	return ass
end

return ModuoPanelEdge
